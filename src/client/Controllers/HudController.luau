--!strict
-- HudController: coin counter (count-up), "+N" popup, upgrade levels, menu buttons, and local coin
-- pickup detection.
--
-- PICKUP DETECTION (performance justification):
--   Coins are registered into a spatial hash grid (cell size = pickup radius) when they gain the
--   "Coin" tag (this also covers StreamingEnabled stream-in) and removed when they lose it / stream out.
--   A 0.1s timer looks only at the 27 grid cells around the player's HumanoidRootPart, so cost per tick is
--   O(coins within ~1.5 pickup radii), independent of total coin count, at 10 Hz instead of 60 Hz.
--   Touched was rejected: it needs physical contact (radius 14 does not match), and it fires for every
--   floor/wall contact on the root part, which is noisier than a bounded grid scan.
--   The client sends ONLY the CoinId string, and only within COIN_PICKUP_RADIUS - 6 (contract v1.3); the server
--   re-validates distance, cooldown, Island 2 access and value. Coins on Island 2 are not fired below the unlock hint.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net") :: ModuleScript)
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig") :: ModuleScript)
local ShopConfig = require(ConfigFolder:WaitForChild("ShopConfig") :: ModuleScript)

local ControllersFolder = script.Parent :: Instance
local ClientRoot = ControllersFolder.Parent :: Instance
local UIFolder = ClientRoot:WaitForChild("UI")
local UtilFolder = ClientRoot:WaitForChild("Util")
local Theme = require(UIFolder:WaitForChild("Theme") :: ModuleScript)
local Layout = require(UIFolder:WaitForChild("Layout") :: ModuleScript)
local Button = require(UIFolder:WaitForChild("Button") :: ModuleScript)
local Format = require(UtilFolder:WaitForChild("Format") :: ModuleScript)

local DataController = require(ControllersFolder:WaitForChild("DataController") :: ModuleScript)
local ShopController = require(ControllersFolder:WaitForChild("ShopController") :: ModuleScript)
local LeaderboardController =
	require(ControllersFolder:WaitForChild("LeaderboardController") :: ModuleScript)
local DailyRewardController =
	require(ControllersFolder:WaitForChild("DailyRewardController") :: ModuleScript)

local SCAN_INTERVAL = 0.1 -- seconds
local PER_COIN_DEBOUNCE = 0.5 -- seconds
local TRIGGER_MARGIN = 6 -- contract v1.3: fire only within COIN_PICKUP_RADIUS - 6
local CONFIRM_TIMEOUT = 2 -- seconds to wait for CoinState(collected=true) before showing the coin again
local RETRY_BACKOFF = 3 -- seconds before re-firing an unconfirmed coin (avoids server strike limits)
local COUNT_UP_SECONDS = 0.6
local MAX_POPUPS = 5

local CELL_SIZE: number = GameConfig.COIN_PICKUP_RADIUS
local TRIGGER_RADIUS: number = math.max(1, CELL_SIZE - TRIGGER_MARGIN)
local COIN_ID_MAX: number = GameConfig.COIN_ID_MAX_LENGTH
local ISLAND_2_UNLOCK: number = GameConfig.ISLAND_2_UNLOCK_COINS

type CoinEntry = {
	part: BasePart,
	id: string,
	lastFire: number,
	hidden: boolean,
	cellKey: string,
	savedValues: { [Instance]: any },
	respawnThread: thread?,
	pendingThread: thread?,
	requiresIsland2: boolean,
}

type HudUi = {
	gui: ScreenGui,
	pill: Frame,
	coinLabel: TextLabel,
	upgradeLabel: TextLabel,
}

local player = Players.LocalPlayer

local HudController = {}

local ui: HudUi? = nil
local stopped = false
local running = false
local scanThread: thread? = nil
local collectEvent: RemoteEvent? = nil

local entriesByPart: { [Instance]: CoinEntry } = {}
local entriesById: { [string]: CoinEntry } = {}
local grid: { [string]: { [Instance]: CoinEntry } } = {}
local hiddenUntil: { [string]: number } = {} -- coinId -> os.clock() deadline (survives stream out/in)

local connections: { RBXScriptConnection } = {}
local dataConnection: any = nil
local displayValue: NumberValue? = nil
local countTween: Tween? = nil
local popups: { TextLabel } = {}
local menuButtons: { any } = {}

---------------------------------------------------------------------------------------------------
-- Coin visuals (client-only; the server stays authoritative)
---------------------------------------------------------------------------------------------------

local function applyHidden(entry: CoinEntry, hidden: boolean)
	if entry.hidden == hidden then
		return
	end
	entry.hidden = hidden
	local function visit(inst: Instance)
		local obj: any = inst
		if inst:IsA("BasePart") then
			-- LocalTransparencyModifier is client-only and is not clobbered by server Transparency changes.
			obj.LocalTransparencyModifier = if hidden then 1 else 0
		elseif inst:IsA("Decal") then
			if hidden then
				entry.savedValues[inst] = obj.Transparency
				obj.Transparency = 1
			else
				local original = entry.savedValues[inst]
				if original ~= nil then
					obj.Transparency = original
				end
			end
		elseif
			inst:IsA("ParticleEmitter")
			or inst:IsA("Beam")
			or inst:IsA("Trail")
			or inst:IsA("Light")
		then
			if hidden then
				entry.savedValues[inst] = obj.Enabled
				obj.Enabled = false
			else
				local original = entry.savedValues[inst]
				if original ~= nil then
					obj.Enabled = original
				end
			end
		end
	end
	visit(entry.part)
	for _, descendant in entry.part:GetDescendants() do
		visit(descendant)
	end
	if not hidden then
		table.clear(entry.savedValues)
	end
end

local function scheduleRestore(entry: CoinEntry, seconds: number)
	if entry.respawnThread then
		pcall(task.cancel, entry.respawnThread)
	end
	entry.respawnThread = task.delay(seconds, function()
		entry.respawnThread = nil
		hiddenUntil[entry.id] = nil
		if entriesByPart[entry.part] == entry then
			applyHidden(entry, false)
		end
	end)
end

---------------------------------------------------------------------------------------------------
-- Spatial hash grid
---------------------------------------------------------------------------------------------------

local function cellCoords(position: Vector3): (number, number, number)
	return math.floor(position.X / CELL_SIZE),
		math.floor(position.Y / CELL_SIZE),
		math.floor(position.Z / CELL_SIZE)
end

local function makeKey(cx: number, cy: number, cz: number): string
	return cx .. "," .. cy .. "," .. cz
end

local function registerCoin(instance: Instance)
	if not instance:IsA("BasePart") or entriesByPart[instance] then
		return
	end
	local id = instance:GetAttribute("CoinId")
	if type(id) ~= "string" or id == "" or #id > COIN_ID_MAX then
		warn("[HudController] Coin without a valid CoinId attribute: " .. instance:GetFullName())
		return
	end
	local cx, cy, cz = cellCoords(instance.Position)
	local key = makeKey(cx, cy, cz)
	local entry: CoinEntry = {
		part = instance,
		id = id,
		lastFire = 0,
		hidden = false,
		cellKey = key,
		savedValues = {},
		respawnThread = nil,
		pendingThread = nil,
		requiresIsland2 = instance:GetAttribute("RequiresIsland2") == true,
	}
	entriesByPart[instance] = entry
	entriesById[id] = entry
	local bucket = grid[key]
	if not bucket then
		bucket = {}
		grid[key] = bucket
	end
	bucket[instance] = entry

	-- Coin collected recently and then streamed back in: keep it hidden for the remaining respawn time.
	local deadline = hiddenUntil[id]
	if deadline then
		local remaining = deadline - os.clock()
		if remaining > 0 then
			applyHidden(entry, true)
			scheduleRestore(entry, remaining)
		else
			hiddenUntil[id] = nil
		end
	end
end

local function unregisterCoin(instance: Instance)
	local entry = entriesByPart[instance]
	if not entry then
		return
	end
	if entry.respawnThread then
		pcall(task.cancel, entry.respawnThread)
		entry.respawnThread = nil
	end
	if entry.pendingThread then
		pcall(task.cancel, entry.pendingThread)
		entry.pendingThread = nil
	end
	local bucket = grid[entry.cellKey]
	if bucket then
		bucket[instance] = nil
		if next(bucket) == nil then
			grid[entry.cellKey] = nil
		end
	end
	entriesByPart[instance] = nil
	if entriesById[entry.id] == entry then
		entriesById[entry.id] = nil
	end
end

local function getRoot(): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function collect(entry: CoinEntry, now: number)
	local event = collectEvent
	if not event then
		return
	end
	entry.lastFire = now
	event:FireServer(entry.id) -- ONLY the CoinId string
	applyHidden(entry, true)
	-- Contract v1.3: hide optimistically, but show the coin again if the server does not confirm in time.
	if entry.pendingThread then
		pcall(task.cancel, entry.pendingThread)
	end
	entry.pendingThread = task.delay(CONFIRM_TIMEOUT, function()
		entry.pendingThread = nil
		if entriesByPart[entry.part] == entry and entry.hidden and hiddenUntil[entry.id] == nil then
			applyHidden(entry, false)
			entry.lastFire = os.clock() + RETRY_BACKOFF - PER_COIN_DEBOUNCE
		end
	end)
end

-- CoinState handler (visual only; the server never reads client coin state).
local function applyCoinState(coinId: string, collected: boolean, respawnIn: number?)
	local entry = entriesById[coinId]
	if collected then
		local seconds: number = respawnIn or GameConfig.COIN_RESPAWN_SECONDS
		hiddenUntil[coinId] = os.clock() + seconds
		if entry then
			if entry.pendingThread then
				pcall(task.cancel, entry.pendingThread)
				entry.pendingThread = nil
			end
			applyHidden(entry, true)
			scheduleRestore(entry, seconds)
		end
	else
		hiddenUntil[coinId] = nil
		if entry then
			if entry.pendingThread then
				pcall(task.cancel, entry.pendingThread)
				entry.pendingThread = nil
			end
			if entry.respawnThread then
				pcall(task.cancel, entry.respawnThread)
				entry.respawnThread = nil
			end
			applyHidden(entry, false)
		end
	end
end

local function scan()
	local root = getRoot()
	if not root then
		return
	end
	local data: any = DataController.Get()
	if not data then
		return -- no snapshot yet: cannot tell whether Island 2 is unlocked, so do not fire
	end
	local island2Unlocked = data.TotalCoinsCollected >= ISLAND_2_UNLOCK -- hint only; the server decides
	local position = root.Position
	local cx, cy, cz = cellCoords(position)
	local now = os.clock()
	for dx = -1, 1 do
		for dy = -1, 1 do
			for dz = -1, 1 do
				local bucket = grid[makeKey(cx + dx, cy + dy, cz + dz)]
				if bucket then
					for _, entry in bucket do
						if
							not entry.hidden
							and (island2Unlocked or not entry.requiresIsland2)
							and now - entry.lastFire >= PER_COIN_DEBOUNCE
							and (entry.part.Position - position).Magnitude <= TRIGGER_RADIUS
						then
							collect(entry, now)
						end
					end
				end
			end
		end
	end
end

local function startCoinTracking(event: RemoteEvent)
	collectEvent = event
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal("Coin"):Connect(registerCoin)
	)
	table.insert(
		connections,
		CollectionService:GetInstanceRemovedSignal("Coin"):Connect(unregisterCoin)
	)
	for _, instance in CollectionService:GetTagged("Coin") do
		registerCoin(instance)
	end

	running = true
	scanThread = task.spawn(function()
		while running do
			task.wait(SCAN_INTERVAL)
			if not running then
				break
			end
			local ok, err = pcall(scan)
			if not ok then
				warn("[HudController] scan error: " .. tostring(err))
			end
		end
	end)
end

---------------------------------------------------------------------------------------------------
-- HUD UI
---------------------------------------------------------------------------------------------------

local function buildUi(): HudUi
	local gui = Layout.GetGui("Hud", 10, Enum.ScreenInsets.CoreUISafeInsets) :: ScreenGui

	-- Top-left stack: coin pill + upgrade levels
	local topLeft = Instance.new("Frame")
	topLeft.Name = "TopLeft"
	topLeft.BackgroundTransparency = 1
	topLeft.Position = UDim2.fromScale(0.02, 0.02)
	topLeft.Size = UDim2.fromScale(0.32, 0.16)
	topLeft.Parent = gui
	Layout.Constrain(topLeft, Vector2.new(150, 80), Vector2.new(260, 110))
	Layout.List(topLeft, 4)

	local pill = Instance.new("Frame")
	pill.Name = "CoinPill"
	pill.BackgroundColor3 = Theme.Colors.PanelDark
	pill.BorderSizePixel = 0
	pill.Size = UDim2.fromScale(1, 0.6)
	pill.LayoutOrder = 1
	pill.Parent = topLeft
	Layout.Corner(pill, 12)
	Layout.Stroke(pill, Theme.Colors.Gold, 2)

	local icon = Instance.new("Frame")
	icon.Name = "CoinIcon"
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.fromScale(0.04, 0.5)
	icon.Size = UDim2.fromScale(0.2, 0.7)
	icon.BackgroundColor3 = Theme.Colors.Gold
	icon.BorderSizePixel = 0
	icon.Parent = pill
	Layout.Corner(icon, 100)
	Layout.Stroke(icon, Theme.Colors.GoldDark, 2)
	Layout.Aspect(icon, 1)

	local coinLabel = Instance.new("TextLabel")
	coinLabel.Name = "Amount"
	coinLabel.BackgroundTransparency = 1
	coinLabel.Position = UDim2.fromScale(0.3, 0)
	coinLabel.Size = UDim2.fromScale(0.66, 1)
	coinLabel.Font = Theme.Fonts.Bold
	coinLabel.Text = "0"
	coinLabel.TextColor3 = Theme.Colors.Gold
	coinLabel.TextScaled = true
	coinLabel.TextXAlignment = Enum.TextXAlignment.Left
	coinLabel.Parent = pill
	Layout.TextLimit(coinLabel, 12, 26)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.15, 0)
	pad.PaddingBottom = UDim.new(0.15, 0)
	pad.Parent = coinLabel

	local upgradeLabel = Instance.new("TextLabel")
	upgradeLabel.Name = "Upgrades"
	upgradeLabel.BackgroundTransparency = 1
	upgradeLabel.Size = UDim2.fromScale(1, 0.32)
	upgradeLabel.LayoutOrder = 2
	upgradeLabel.Font = Theme.Fonts.Bold
	upgradeLabel.Text = ""
	upgradeLabel.TextColor3 = Theme.Colors.Text
	upgradeLabel.TextStrokeTransparency = 0.5
	upgradeLabel.TextScaled = true
	upgradeLabel.TextXAlignment = Enum.TextXAlignment.Left
	upgradeLabel.Parent = topLeft
	Layout.TextLimit(upgradeLabel, 10, 16)

	-- Right-middle menu: Shop / Ranks / Daily
	local menu = Instance.new("Frame")
	menu.Name = "Menu"
	menu.BackgroundTransparency = 1
	menu.AnchorPoint = Vector2.new(1, 0.5)
	menu.Position = UDim2.fromScale(0.98, 0.5)
	menu.Size = UDim2.fromScale(0.16, 0.36)
	menu.Parent = gui
	Layout.Constrain(menu, Vector2.new(64, 150), Vector2.new(120, 220))
	Layout.List(menu, 6)

	local entries = {
		{
			"Shop",
			function()
				ShopController.Toggle()
			end,
		},
		{
			"Ranks",
			function()
				LeaderboardController.Toggle()
			end,
		},
		{
			"Daily",
			function()
				DailyRewardController.Toggle()
			end,
		},
	}
	for index, def in entries do
		local b = Button.new({
			Name = def[1] .. "Button",
			Parent = menu,
			Text = def[1],
			Variant = if index == 1 then "primary" else "secondary",
			Size = UDim2.fromScale(1, 0.3),
			LayoutOrder = index,
			OnClick = def[2],
			MaxTextSize = 18,
		})
		table.insert(menuButtons, b)
	end

	return { gui = gui, pill = pill, coinLabel = coinLabel, upgradeLabel = upgradeLabel }
end

local function setCoinsDisplay(target: number, animate: boolean)
	local value = displayValue
	local hud = ui
	if not value or not hud then
		return
	end
	if countTween then
		countTween:Cancel()
		countTween = nil
	end
	if animate and target > value.Value then
		local tween = TweenService:Create(
			value,
			TweenInfo.new(COUNT_UP_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Value = target }
		)
		countTween = tween
		tween:Play()
	else
		value.Value = target
		hud.coinLabel.Text = Format.Number(target)
	end
end

local function spawnPopup(delta: number)
	local hud = ui
	if not hud or #popups >= MAX_POPUPS then
		return
	end
	local label = Instance.new("TextLabel")
	label.Name = "Popup"
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.fromScale(1.03, 0.5)
	label.Size = UDim2.fromScale(0.6, 0.7)
	label.Font = Theme.Fonts.Bold
	label.Text = "+" .. Format.Number(delta)
	label.TextColor3 = Theme.Colors.Gold
	label.TextStrokeTransparency = 0.4
	label.TextScaled = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = hud.pill
	Layout.TextLimit(label, 12, 24)
	table.insert(popups, label)

	local tween = TweenService:Create(
		label,
		TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Position = UDim2.fromScale(1.03, -0.4),
			TextTransparency = 1,
			TextStrokeTransparency = 1,
		}
	)
	tween.Completed:Once(function()
		local index = table.find(popups, label)
		if index then
			table.remove(popups, index)
		end
		label:Destroy()
	end)
	tween:Play()
end

local function renderData(newData: any, oldData: any)
	local hud = ui
	if not hud then
		return
	end
	local coins: number = newData.Coins
	if oldData then
		local delta = coins - (oldData.Coins :: number)
		setCoinsDisplay(coins, delta > 0)
		if delta > 0 then
			spawnPopup(delta) -- display-only: difference between two server snapshots
		end
	else
		setCoinsDisplay(coins, false)
	end

	local speedMax: number = (ShopConfig :: any).Upgrades.Speed.MaxLevel
	local jumpMax: number = (ShopConfig :: any).Upgrades.Jump.MaxLevel
	hud.upgradeLabel.Text = string.format(
		"Speed %d/%d   Jump %d/%d",
		newData.Upgrades.Speed,
		speedMax,
		newData.Upgrades.Jump,
		jumpMax
	)
end

---------------------------------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------------------------------

function HudController.Init()
	stopped = false
end

function HudController.Start()
	local hud = buildUi()
	ui = hud

	local value = Instance.new("NumberValue")
	displayValue = value
	table.insert(
		connections,
		value.Changed:Connect(function(v: number)
			hud.coinLabel.Text = Format.Number(v)
		end)
	)

	local data = DataController.Get()
	if data then
		renderData(data, nil)
	end
	dataConnection = DataController.Changed:Connect(function(newData: any, oldData: any)
		renderData(newData, oldData)
	end)

	task.spawn(function()
		local event = Net.Event("CollectCoin") :: RemoteEvent
		if stopped then
			return
		end
		startCoinTracking(event)
		local stateEvent = Net.Event("CoinState") :: RemoteEvent
		if stopped then
			return
		end
		table.insert(
			connections,
			stateEvent.OnClientEvent:Connect(function(payload: any)
				if type(payload) ~= "table" then
					return
				end
				local coinId, collected, respawnIn =
					payload.coinId, payload.collected, payload.respawnIn
				if type(coinId) ~= "string" or type(collected) ~= "boolean" then
					return
				end
				if
					respawnIn ~= nil
					and (
						type(respawnIn) ~= "number"
						or respawnIn ~= respawnIn
						or respawnIn < 0
						or respawnIn > 3600
					)
				then
					respawnIn = nil
				end
				applyCoinState(coinId, collected, respawnIn)
			end)
		)
	end)
end

function HudController.Stop()
	stopped = true
	running = false
	if scanThread then
		pcall(task.cancel, scanThread)
		scanThread = nil
	end
	for _, c in connections do
		c:Disconnect()
	end
	table.clear(connections)
	if dataConnection then
		dataConnection:Disconnect()
		dataConnection = nil
	end
	if countTween then
		countTween:Cancel()
		countTween = nil
	end
	for _, entry in entriesByPart do
		if entry.respawnThread then
			pcall(task.cancel, entry.respawnThread)
		end
		if entry.pendingThread then
			pcall(task.cancel, entry.pendingThread)
		end
		applyHidden(entry, false)
	end
	table.clear(entriesByPart)
	table.clear(entriesById)
	table.clear(grid)
	for _, b in menuButtons do
		b:Destroy()
	end
	table.clear(menuButtons)
	if displayValue then
		displayValue:Destroy()
		displayValue = nil
	end
	if ui then
		ui.gui:Destroy()
		ui = nil
	end
end

return HudController
