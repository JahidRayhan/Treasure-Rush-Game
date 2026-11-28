--!strict
-- ChestController: client-side ProximityPrompts for Models tagged "Chest", OpenChest invoke, reward animation.
--
-- Why client-side prompts: the prompt is only a UI affordance (per-player text such as "Ready in 2:10", no
-- server replication cost, no Touched/trigger spam). Authority is unchanged: OpenChest is re-validated by the
-- server (distance, cooldown, data). A server-side prompt would let ChestService skip the remote entirely, which is
-- arguably leaner, but the contract defines the OpenChest RemoteFunction, so we code against it.
-- Recommendation for the world builder: set Chest models to ModelStreamingMode = Atomic.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net") :: ModuleScript)
local ConfigFolder = Shared:WaitForChild("Config")
local GameConfig = require(ConfigFolder:WaitForChild("GameConfig") :: ModuleScript)

local ControllersFolder = script.Parent :: Instance
local ClientRoot = ControllersFolder.Parent :: Instance
local UIFolder = ClientRoot:WaitForChild("UI")
local UtilFolder = ClientRoot:WaitForChild("Util")
local Theme = require(UIFolder:WaitForChild("Theme") :: ModuleScript)
local Layout = require(UIFolder:WaitForChild("Layout") :: ModuleScript)
local SafeInvoke = require(UtilFolder:WaitForChild("SafeInvoke") :: ModuleScript)
local ErrorMessages = require(UtilFolder:WaitForChild("ErrorMessages") :: ModuleScript)
local Format = require(UtilFolder:WaitForChild("Format") :: ModuleScript)
local ChestLid = require(UtilFolder:WaitForChild("ChestLid") :: ModuleScript)

local DataController = require(ControllersFolder:WaitForChild("DataController") :: ModuleScript)
local NotifyController = require(ControllersFolder:WaitForChild("NotifyController") :: ModuleScript)

local REQUEST_TIMEOUT = 8
local PROMPT_DISTANCE_MARGIN = 2 -- studs; prompt appears slightly inside the server radius
local CHEST_ID_MAX: number = GameConfig.CHEST_ID_MAX_LENGTH
local ISLAND_2_UNLOCK: number = GameConfig.ISLAND_2_UNLOCK_COINS
local REWARD_HOLD_SECONDS = 2.6
local SPARKLE_COUNT = 8

type ChestEntry = {
	model: Model,
	id: string,
	prompt: ProximityPrompt?,
	connections: { RBXScriptConnection },
}

local ChestController = {}

local chests: { [Instance]: ChestEntry } = {}
local inFlight: { [string]: boolean } = {}
local tagConnections: { RBXScriptConnection } = {}
local openRemote: RemoteFunction? = nil
local rewardGroup: CanvasGroup? = nil
local rewardThread: thread? = nil
local sparkles: { Frame } = {}
local stopped = false

---------------------------------------------------------------------------------------------------
-- Reward animation (shows ONLY what the server returned)
---------------------------------------------------------------------------------------------------

local function clearReward()
	if rewardThread then
		pcall(task.cancel, rewardThread)
		rewardThread = nil
	end
	if rewardGroup then
		rewardGroup:Destroy()
		rewardGroup = nil
	end
	for _, s in sparkles do
		s:Destroy()
	end
	table.clear(sparkles)
end

local function describeReward(reward: any): string
	local lines: { string } = {}
	if type(reward) == "table" then
		if type(reward.Coins) == "number" then
			table.insert(lines, "+" .. Format.Number(reward.Coins) .. " Coins")
		end
		if type(reward.Cosmetic) == "string" then
			table.insert(lines, "New item: " .. Format.PrettyName(reward.Cosmetic))
		end
	end
	if #lines == 0 then
		return "Chest opened!"
	end
	return table.concat(lines, "\n")
end

local function showReward(reward: any)
	clearReward()
	-- selene: allow(incorrect_standard_library_use)
	local gui = Layout.GetGui("Reward", 60, Enum.ScreenInsets.CoreUISafe)

	local group = Instance.new("CanvasGroup")
	group.Name = "RewardCard"
	group.AnchorPoint = Vector2.new(0.5, 0.5)
	group.Position = UDim2.fromScale(0.5, 0.4)
	group.Size = UDim2.fromScale(0.7, 0.24)
	group.BackgroundColor3 = Theme.Colors.Panel
	group.BorderSizePixel = 0
	group.GroupTransparency = 1
	group.Parent = gui
	Layout.Corner(group, 14)
	Layout.Stroke(group, Theme.Colors.Gold, 3)
	Layout.Constrain(group, Vector2.new(240, 100), Vector2.new(380, 160))
	rewardGroup = group

	local scale = Instance.new("UIScale")
	scale.Scale = 0.6
	scale.Parent = group

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromScale(0, 0.06)
	title.Size = UDim2.fromScale(1, 0.34)
	title.Font = Theme.Fonts.Title
	title.Text = "Treasure!"
	title.TextColor3 = Theme.Colors.Gold
	title.TextScaled = true
	title.Parent = group
	Layout.TextLimit(title, 14, 30)

	local detail = Instance.new("TextLabel")
	detail.BackgroundTransparency = 1
	detail.Position = UDim2.fromScale(0.05, 0.42)
	detail.Size = UDim2.fromScale(0.9, 0.5)
	detail.Font = Theme.Fonts.Bold
	detail.Text = describeReward(reward)
	detail.TextColor3 = Theme.Colors.Text
	detail.TextScaled = true
	detail.TextWrapped = true
	detail.Parent = group
	Layout.TextLimit(detail, 12, 24)

	-- Small gold burst behind the card
	for i = 1, SPARKLE_COUNT do
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.4)
		dot.Size = UDim2.fromScale(0.025, 0.025)
		dot.BackgroundColor3 = Theme.Colors.Gold
		dot.BorderSizePixel = 0
		dot.Parent = gui
		Layout.Corner(dot, 100)
		Layout.Aspect(dot, 1)
		table.insert(sparkles, dot)
		local angle = (i / SPARKLE_COUNT) * math.pi * 2
		TweenService
			:Create(dot, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.fromScale(
					0.5 + math.cos(angle) * 0.22,
					0.4 + math.sin(angle) * 0.14
				),
				BackgroundTransparency = 1,
			})
			:Play()
	end

	TweenService:Create(group, Theme.Tween.Medium, { GroupTransparency = 0 }):Play()
	TweenService:Create(scale, Theme.Tween.Pop, { Scale = 1 }):Play()

	rewardThread = task.delay(REWARD_HOLD_SECONDS, function()
		rewardThread = nil
		if stopped or rewardGroup ~= group then
			return
		end
		local fade = TweenService:Create(group, Theme.Tween.Medium, { GroupTransparency = 1 })
		fade.Completed:Once(function()
			if rewardGroup == group then
				clearReward()
			end
		end)
		fade:Play()
	end)
end

---------------------------------------------------------------------------------------------------
-- Prompts
---------------------------------------------------------------------------------------------------

local function cooldownRemainingHint(chestId: string): number
	local data: any = DataController.Get()
	if not data then
		return 0
	end
	local last = data.ChestCooldowns[chestId]
	if type(last) ~= "number" then
		return 0
	end
	local cooldown: number = GameConfig.CHEST_COOLDOWN_SECONDS
	return (last + cooldown) - workspace:GetServerTimeNow()
end

local function updatePromptText(entry: ChestEntry)
	local prompt = entry.prompt
	if not prompt then
		return
	end
	local data: any = DataController.Get()
	if
		entry.model:GetAttribute("RequiresIsland2") == true
		and data
		and data.TotalCoinsCollected < ISLAND_2_UNLOCK
	then
		prompt.ActionText = "Locked" -- hint; still triggerable, the server answers LOCKED
		return
	end
	local remaining = cooldownRemainingHint(entry.id)
	prompt.ActionText = if remaining > 0
		then ("Ready in " .. Format.Duration(remaining))
		else "Open"
end

local function onTriggered(entry: ChestEntry)
	local chestId = entry.id
	if inFlight[chestId] then
		return
	end
	local remote = openRemote
	if not remote then
		NotifyController.Push("info", "Connecting to the server... try again in a moment.")
		return
	end
	inFlight[chestId] = true
	local response = SafeInvoke.Call(remote, REQUEST_TIMEOUT, chestId) -- ONLY the ChestId string
	inFlight[chestId] = nil
	if stopped then
		return
	end
	if response.ok == true then
		local reward = if response.data then response.data.reward else nil
		ChestLid.Open(entry.model) -- visual only, after the server confirmed
		showReward(reward)
	else
		NotifyController.Push("error", ErrorMessages.Get(response.error)) -- includes COOLDOWN and TOO_FAR
		updatePromptText(entry)
	end
end

local function findAnchorPart(model: Model): BasePart?
	if model.PrimaryPart then
		return model.PrimaryPart
	end
	return model:FindFirstChildWhichIsA("BasePart", true)
end

local function attachPrompt(entry: ChestEntry, part: BasePart)
	if entry.prompt then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ChestPrompt"
	prompt.ObjectText = "Treasure Chest"
	prompt.ActionText = "Open"
	prompt.HoldDuration = 0.5
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.RequiresLineOfSight = false
	prompt.ClickablePrompt = true -- tappable on touch
	local radius: number = GameConfig.CHEST_OPEN_RADIUS
	prompt.MaxActivationDistance = math.max(4, radius - PROMPT_DISTANCE_MARGIN)
	prompt.Parent = part
	entry.prompt = prompt

	table.insert(
		entry.connections,
		prompt.Triggered:Connect(function()
			task.spawn(onTriggered, entry)
		end)
	)
	table.insert(
		entry.connections,
		prompt.PromptShown:Connect(function()
			updatePromptText(entry)
		end)
	)
end

local function registerChest(instance: Instance)
	if not instance:IsA("Model") or chests[instance] then
		return
	end
	local id = instance:GetAttribute("ChestId")
	if type(id) ~= "string" or id == "" or #id > CHEST_ID_MAX then
		warn("[ChestController] Chest without valid ChestId attribute: " .. instance:GetFullName())
		return
	end
	local entry: ChestEntry = { model = instance, id = id, prompt = nil, connections = {} }
	chests[instance] = entry

	local part = findAnchorPart(instance)
	if part then
		attachPrompt(entry, part)
	else
		-- Partially streamed model: wait for the first BasePart to arrive.
		local conn: RBXScriptConnection? = nil
		conn = instance.DescendantAdded:Connect(function(descendant: Instance)
			if descendant:IsA("BasePart") then
				attachPrompt(entry, descendant)
				if conn then
					conn:Disconnect()
				end
			end
		end)
		table.insert(entry.connections, conn :: RBXScriptConnection)
	end
end

local function unregisterChest(instance: Instance)
	local entry = chests[instance]
	if not entry then
		return
	end
	for _, c in entry.connections do
		c:Disconnect()
	end
	if entry.prompt then
		entry.prompt:Destroy()
	end
	chests[instance] = nil
	inFlight[entry.id] = nil
end

---------------------------------------------------------------------------------------------------
-- Lifecycle
---------------------------------------------------------------------------------------------------

function ChestController.Init()
	stopped = false
end

function ChestController.Start()
	table.insert(
		tagConnections,
		CollectionService:GetInstanceAddedSignal("Chest"):Connect(registerChest)
	)
	table.insert(
		tagConnections,
		CollectionService:GetInstanceRemovedSignal("Chest"):Connect(unregisterChest)
	)
	for _, instance in CollectionService:GetTagged("Chest") do
		registerChest(instance)
	end
	task.spawn(function()
		local fn = Net.Function("OpenChest") :: RemoteFunction
		if stopped then
			return
		end
		openRemote = fn
	end)
end

function ChestController.Stop()
	stopped = true
	for _, c in tagConnections do
		c:Disconnect()
	end
	table.clear(tagConnections)
	for instance in chests do
		unregisterChest(instance)
	end
	clearReward()
end

return ChestController
