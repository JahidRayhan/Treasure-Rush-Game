--!strict
-- DailyRewardController: join popup + manual reopen. The "claimable" check is a HINT derived from
-- DataUpdated; the server decides. No reward amount is computed or shown from client-side math.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net") :: ModuleScript)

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

local DataController = require(ControllersFolder:WaitForChild("DataController") :: ModuleScript)
local NotifyController = require(ControllersFolder:WaitForChild("NotifyController") :: ModuleScript)

local REQUEST_TIMEOUT = 8
local AUTO_PROMPT_DELAY = 2 -- seconds after first data, so the player sees the world first
local SECONDS_PER_DAY = 86400

local DailyRewardController = {}

local modal: any = nil
local streakLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local claimButton: any = nil
local claimRemote: RemoteFunction? = nil
local dataConnection: any = nil
local autoPrompted = false
local claimedThisSession = false
local busy = false
local stopped = false
local statusOverride: string? = nil

-- Hint only. workspace:GetServerTimeNow() is the server-synced unix clock, so it matches os.time() on the server.
local function claimableHint(data: any): boolean
	local today = math.floor(workspace:GetServerTimeNow() / SECONDS_PER_DAY)
	return data.Daily.LastClaimDay < today
end

local function refresh()
	if not modal then
		return
	end
	local data: any = DataController.Get()
	local streak = streakLabel
	local status = statusLabel
	if not data or not streak or not status then
		if claimButton then
			claimButton:SetEnabled(false)
		end
		return
	end
	streak.Text = string.format(
		"Current streak: %d day%s",
		data.Daily.Streak,
		if data.Daily.Streak == 1 then "" else "s"
	)
	-- Hint of contract v1.2 rule 5: a gap of more than one day resets the streak to 1 on the next claim.
	local today = math.floor(workspace:GetServerTimeNow() / SECONDS_PER_DAY)
	local streakWillReset = data.Daily.Streak > 0
		and today - data.Daily.LastClaimDay > 1
		and not claimedThisSession

	local claimable = claimableHint(data) and not claimedThisSession
	if statusOverride then
		status.Text = statusOverride
	elseif claimable and streakWillReset then
		status.Text = "Your streak ended. Claim to start a new one!"
	elseif claimable then
		status.Text = "Your daily treasure is waiting!"
	else
		status.Text = "Come back tomorrow for more treasure."
	end
	claimButton:SetText(if claimable then "Claim" else "Claimed")
	claimButton:SetVariant(if claimable then "primary" else "secondary")
	claimButton:SetEnabled(claimable and not busy)
end

local function onClaim()
	if busy then
		return
	end
	local remote = claimRemote
	if not remote then
		NotifyController.Push("info", "Connecting to the server... try again in a moment.")
		return
	end
	busy = true
	statusOverride = "Claiming..."
	refresh()
	local response = SafeInvoke.Call(remote, REQUEST_TIMEOUT)
	busy = false
	if stopped then
		return
	end
	if response.ok == true then
		claimedThisSession = true
		-- v1.2: `coins` is the amount AWARDED (server value, shown verbatim; the client computes nothing).
		local awarded = if response.data and type(response.data.coins) == "number"
			then response.data.coins
			else nil
		local streak = if response.data and type(response.data.streak) == "number"
			then response.data.streak
			else nil
		local parts = { "Reward claimed!" }
		if awarded then
			table.insert(parts, "+" .. Format.Number(awarded) .. " coins")
		end
		if streak then
			table.insert(parts, string.format("Streak: %d", streak))
		end
		statusOverride = table.concat(parts, "  ")
		NotifyController.Push("success", "Daily reward claimed!")
	else
		statusOverride = nil
		NotifyController.Push("error", ErrorMessages.Get(response.error))
	end
	refresh()
end

local function ensureUi()
	if modal then
		return
	end
	modal = Modal.new({
		Name = "DailyReward",
		Title = "Daily Treasure",
		Size = UDim2.fromScale(0.9, 0.55),
		MinSize = Vector2.new(280, 260),
		MaxSize = Vector2.new(420, 360),
		OnOpen = function()
			statusOverride = nil
			refresh()
		end,
	})
	local body: Frame = modal.Body

	local streak = Instance.new("TextLabel")
	streak.Name = "Streak"
	streak.BackgroundTransparency = 1
	streak.Size = UDim2.fromScale(1, 0.28)
	streak.Font = Theme.Fonts.Title
	streak.TextColor3 = Theme.Colors.Gold
	streak.TextScaled = true
	streak.Text = ""
	streak.Parent = body
	Layout.TextLimit(streak, 14, 30)
	streakLabel = streak

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.BackgroundTransparency = 1
	status.Position = UDim2.fromScale(0, 0.32)
	status.Size = UDim2.fromScale(1, 0.26)
	status.Font = Theme.Fonts.Body
	status.TextColor3 = Theme.Colors.Text
	status.TextScaled = true
	status.TextWrapped = true
	status.Text = ""
	status.Parent = body
	Layout.TextLimit(status, 11, 20)
	statusLabel = status

	claimButton = Button.new({
		Name = "Claim",
		Parent = body,
		Text = "Claim",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromScale(0.6, 0.26),
		OnClick = onClaim,
		MaxTextSize = 24,
	})
end

function DailyRewardController.Open()
	ensureUi()
	modal:Open()
end

function DailyRewardController.Close()
	if modal then
		modal:Close()
	end
end

function DailyRewardController.Toggle()
	if modal and modal.IsOpen then
		modal:Close()
	else
		DailyRewardController.Open()
	end
end

local function maybeAutoPrompt()
	if autoPrompted then
		return
	end
	local data: any = DataController.Get()
	if not data then
		return
	end
	autoPrompted = true -- evaluated once per session
	if claimableHint(data) then
		task.delay(AUTO_PROMPT_DELAY, function()
			if not stopped then
				DailyRewardController.Open()
			end
		end)
	end
end

function DailyRewardController.Init()
	stopped = false
	autoPrompted = false
	claimedThisSession = false
end

function DailyRewardController.Start()
	maybeAutoPrompt()
	dataConnection = DataController.Changed:Connect(function()
		maybeAutoPrompt()
		if modal and modal.IsOpen then
			refresh()
		end
	end)
	task.spawn(function()
		local remote = Net.Function("ClaimDailyReward") :: RemoteFunction
		if stopped then
			return
		end
		claimRemote = remote
	end)
end

function DailyRewardController.Stop()
	stopped = true
	if dataConnection then
		dataConnection:Disconnect()
		dataConnection = nil
	end
	if claimButton then
		claimButton:Destroy()
		claimButton = nil
	end
	if modal then
		modal:Destroy()
		modal = nil
	end
end

return DailyRewardController
