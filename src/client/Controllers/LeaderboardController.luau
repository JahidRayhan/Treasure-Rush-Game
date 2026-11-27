--!strict
-- LeaderboardController: top-N panel + own rank. Refresh has a 10s client-side cooldown (UX only;
-- the server rate limiter is the real gate and RATE_LIMITED is handled gracefully).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
local Button = require(UIFolder:WaitForChild("Button") :: ModuleScript)
local Modal = require(UIFolder:WaitForChild("Modal") :: ModuleScript)
local SafeInvoke = require(UtilFolder:WaitForChild("SafeInvoke") :: ModuleScript)
local ErrorMessages = require(UtilFolder:WaitForChild("ErrorMessages") :: ModuleScript)
local Format = require(UtilFolder:WaitForChild("Format") :: ModuleScript)

local REQUEST_TIMEOUT = 8
local CLIENT_COOLDOWN = 10 -- seconds
local ROW_HEIGHT = 40 -- px
local FOOTER_HEIGHT = 52 -- px

local ROW_LIMIT: number = GameConfig.LEADERBOARD_SIZE
local localPlayer = Players.LocalPlayer

type RowUi = { frame: Frame, rank: TextLabel, name: TextLabel, coins: TextLabel }

local LeaderboardController = {}

local modal: any = nil
local rowUis: { RowUi } = {}
local statusLabel: TextLabel? = nil
local rankLabel: TextLabel? = nil
local refreshButton: any = nil
local remote: RemoteFunction? = nil
local fetching = false
local stopped = false
local cooldownEndsAt = 0
local lastFetchAt = -math.huge
local tickerRunning = false
local tickerThread: thread? = nil

local function setStatus(text: string?)
	local label = statusLabel
	if label then
		label.Visible = text ~= nil
		label.Text = text or ""
	end
end

local function updateRefreshButton()
	if not refreshButton then
		return
	end
	local remaining = cooldownEndsAt - os.clock()
	if remaining > 0 then
		refreshButton:SetText("Wait " .. math.ceil(remaining) .. "s")
		refreshButton:SetEnabled(false)
	else
		refreshButton:SetText("Refresh")
		refreshButton:SetEnabled(not fetching)
	end
end

local function startTicker()
	if tickerRunning then
		return
	end
	tickerRunning = true
	tickerThread = task.spawn(function()
		while not stopped and os.clock() < cooldownEndsAt do
			updateRefreshButton()
			task.wait(0.25)
		end
		tickerRunning = false
		if not stopped then
			updateRefreshButton()
		end
	end)
end

local function render(data: { [string]: any })
	local top = data.top
	if type(top) ~= "table" then
		setStatus("No leaderboard data yet.")
		return
	end
	local shown = 0
	for _, entry in top do
		if shown >= ROW_LIMIT then
			break
		end
		if
			type(entry) == "table"
			and type(entry.UserId) == "number"
			and type(entry.Name) == "string"
			and type(entry.Coins) == "number"
		then
			shown += 1
			local ui = rowUis[shown]
			if ui then
				ui.frame.Visible = true
				ui.frame.BackgroundColor3 = if entry.UserId == localPlayer.UserId
					then Theme.Colors.Wood
					else Theme.Colors.PanelDark
				ui.rank.Text = "#" .. shown
				ui.name.Text = entry.Name
				ui.coins.Text = Format.Number(entry.Coins)
			end
		end
	end
	for index = shown + 1, #rowUis do
		rowUis[index].frame.Visible = false
	end
	setStatus(if shown == 0 then "No pirates ranked yet." else nil)

	local label = rankLabel
	if label then
		label.Text = if type(data.myRank) == "number"
			then ("Your rank: #" .. Format.Number(data.myRank))
			else "Your rank: unranked"
	end
end

local function fetch()
	if fetching or stopped then
		return
	end
	if os.clock() < cooldownEndsAt then
		return
	end
	local r = remote
	if not r then
		setStatus("Connecting to the server...")
		return
	end
	fetching = true
	lastFetchAt = os.clock()
	cooldownEndsAt = os.clock() + CLIENT_COOLDOWN
	setStatus("Loading...")
	startTicker()
	updateRefreshButton()

	local response = SafeInvoke.CallWithoutOk(r, REQUEST_TIMEOUT) -- GetLeaderboard has no ok field (v1.2)
	fetching = false
	if stopped then
		return
	end
	if response.ok == true and response.data then
		render(response.data)
	elseif response.error == "RATE_LIMITED" then
		setStatus("Easy there! The ranks were checked a moment ago. Try again shortly.")
	else
		setStatus(ErrorMessages.Get(response.error))
	end
	updateRefreshButton()
end

local function ensureUi()
	if modal then
		return
	end
	modal = Modal.new({
		Name = "Leaderboard",
		Title = "Top Pirates",
		Size = UDim2.fromScale(0.92, 0.86),
		MaxSize = Vector2.new(520, 620),
		OnOpen = function()
			updateRefreshButton()
			if os.clock() - lastFetchAt >= CLIENT_COOLDOWN then
				task.spawn(fetch)
			end
		end,
	})
	local body: Frame = modal.Body

	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.Size = UDim2.new(1, 0, 1, -(FOOTER_HEIGHT + 8))
	list.CanvasSize = UDim2.new()
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.ScrollBarThickness = 6
	list.Parent = body
	Layout.List(list, 4)

	for index = 1, ROW_LIMIT do
		local frame = Instance.new("Frame")
		frame.Name = "Row" .. index
		frame.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
		frame.BackgroundColor3 = Theme.Colors.PanelDark
		frame.BorderSizePixel = 0
		frame.LayoutOrder = index
		frame.Visible = false
		frame.Parent = list
		Layout.Corner(frame, 8)

		local function makeLabel(
			name: string,
			x: number,
			w: number,
			align: Enum.TextXAlignment,
			color: Color3
		): TextLabel
			local l = Instance.new("TextLabel")
			l.Name = name
			l.BackgroundTransparency = 1
			l.Position = UDim2.fromScale(x, 0)
			l.Size = UDim2.fromScale(w, 1)
			l.Font = Theme.Fonts.Bold
			l.TextColor3 = color
			l.TextScaled = true
			l.TextXAlignment = align
			l.Text = ""
			l.Parent = frame
			Layout.TextLimit(l, 10, 18)
			local p = Instance.new("UIPadding")
			p.PaddingTop = UDim.new(0.2, 0)
			p.PaddingBottom = UDim.new(0.2, 0)
			p.Parent = l
			return l
		end
		table.insert(rowUis, {
			frame = frame,
			rank = makeLabel("Rank", 0.03, 0.14, Enum.TextXAlignment.Left, Theme.Colors.Gold),
			name = makeLabel("Name", 0.18, 0.5, Enum.TextXAlignment.Left, Theme.Colors.Text),
			coins = makeLabel("Coins", 0.7, 0.27, Enum.TextXAlignment.Right, Theme.Colors.Gold),
		})
	end

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.BackgroundTransparency = 1
	status.AnchorPoint = Vector2.new(0.5, 0.5)
	status.Position = UDim2.fromScale(0.5, 0.4)
	status.Size = UDim2.fromScale(0.9, 0.2)
	status.Font = Theme.Fonts.Body
	status.TextColor3 = Theme.Colors.TextDim
	status.TextScaled = true
	status.TextWrapped = true
	status.Text = ""
	status.Visible = false
	status.ZIndex = 3
	status.Parent = list
	Layout.TextLimit(status, 11, 20)
	statusLabel = status

	local footer = Instance.new("Frame")
	footer.Name = "Footer"
	footer.BackgroundTransparency = 1
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.fromScale(0, 1)
	footer.Size = UDim2.new(1, 0, 0, FOOTER_HEIGHT)
	footer.Parent = body

	local rank = Instance.new("TextLabel")
	rank.Name = "MyRank"
	rank.BackgroundTransparency = 1
	rank.Size = UDim2.fromScale(0.55, 1)
	rank.Font = Theme.Fonts.Bold
	rank.TextColor3 = Theme.Colors.Text
	rank.TextScaled = true
	rank.TextXAlignment = Enum.TextXAlignment.Left
	rank.Text = ""
	rank.Parent = footer
	Layout.TextLimit(rank, 10, 20)
	rankLabel = rank

	refreshButton = Button.new({
		Name = "Refresh",
		Parent = footer,
		Text = "Refresh",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromScale(0.4, 1),
		OnClick = function()
			task.spawn(fetch)
		end,
		MaxTextSize = 20,
	})
end

function LeaderboardController.Open()
	ensureUi()
	modal:Open()
end

function LeaderboardController.Close()
	if modal then
		modal:Close()
	end
end

function LeaderboardController.Toggle()
	if modal and modal.IsOpen then
		modal:Close()
	else
		LeaderboardController.Open()
	end
end

function LeaderboardController.Init()
	stopped = false
	fetching = false
end

function LeaderboardController.Start()
	task.spawn(function()
		local fn = Net.Function("GetLeaderboard") :: RemoteFunction
		if stopped then
			return
		end
		remote = fn
	end)
end

function LeaderboardController.Stop()
	stopped = true
	if tickerThread then
		pcall(task.cancel, tickerThread)
		tickerThread = nil
	end
	tickerRunning = false
	if refreshButton then
		refreshButton:Destroy()
		refreshButton = nil
	end
	table.clear(rowUis)
	if modal then
		modal:Destroy()
		modal = nil
	end
end

return LeaderboardController
