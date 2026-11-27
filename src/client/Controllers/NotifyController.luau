--!strict
-- NotifyController: toast queue (max 3 visible) fed by the server's Notify event and by local controllers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net") :: ModuleScript)

local ClientRoot = (script.Parent :: Instance).Parent :: Instance
local UIFolder = ClientRoot:WaitForChild("UI")
local Layout = require(UIFolder:WaitForChild("Layout") :: ModuleScript)
local Toast = require(UIFolder:WaitForChild("Toast") :: ModuleScript)

local MAX_VISIBLE = 3
local MAX_QUEUE = 20
local DISPLAY_SECONDS = 3.5
local MAX_MESSAGE_CHARS = 160

local VALID_KINDS: { [string]: boolean } = { info = true, success = true, error = true }

type Notice = { kind: string, message: string }
type ActiveToast = { toast: any, message: string, timer: thread?, dismissed: boolean }

local NotifyController = {}

local queue: { Notice } = {}
local active: { ActiveToast } = {}
local container: Frame? = nil
local remoteConnection: RBXScriptConnection? = nil
local stopped = false

local dismiss: (entry: ActiveToast) -> ()

local function showNext()
	local parent = container
	if not parent then
		return
	end
	while #active < MAX_VISIBLE and #queue > 0 do
		local notice = table.remove(queue, 1) :: Notice
		local duplicate = false
		for _, existing in active do
			if existing.message == notice.message then
				duplicate = true
				break
			end
		end
		if not duplicate then
			local entry: ActiveToast =
				{ toast = nil :: any, message = notice.message, timer = nil, dismissed = false }
			entry.toast = Toast.new({
				Parent = parent,
				Kind = notice.kind,
				Message = notice.message,
				OnDismiss = function()
					dismiss(entry)
				end,
			})
			table.insert(active, entry)
			entry.timer = task.delay(DISPLAY_SECONDS, function()
				entry.timer = nil
				dismiss(entry)
			end)
			entry.toast:FadeIn()
		end
	end
end

dismiss = function(entry: ActiveToast)
	if entry.dismissed then
		return
	end
	entry.dismissed = true
	if entry.timer then
		task.cancel(entry.timer)
		entry.timer = nil
	end
	entry.toast:FadeOut(function()
		local index = table.find(active, entry)
		if index then
			table.remove(active, index)
		end
		if not stopped then
			showNext()
		end
	end)
end

-- Public: any controller may call this (kind: "info" | "success" | "error").
function NotifyController.Push(kind: string, message: string)
	if type(message) ~= "string" or message == "" then
		return
	end
	local length = utf8.len(message)
	if length == nil then
		return -- invalid UTF-8
	end
	if length > MAX_MESSAGE_CHARS then
		local cut = utf8.offset(message, MAX_MESSAGE_CHARS + 1)
		if cut then
			message = string.sub(message, 1, cut - 1)
		end
	end
	if not VALID_KINDS[kind] then
		kind = "info"
	end
	if #queue >= MAX_QUEUE then
		table.remove(queue, 1)
	end
	table.insert(queue, { kind = kind, message = message })
	showNext()
end

function NotifyController.Init()
	stopped = false
	table.clear(queue)
end

function NotifyController.Start()
	local gui = Layout.GetGui("Toast", 100, Enum.ScreenInsets.CoreUISafeInsets)
	local frame = Instance.new("Frame")
	frame.Name = "ToastContainer"
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.fromScale(0.5, 0.02)
	frame.Size = UDim2.fromScale(0.9, 0.36)
	frame.Parent = gui
	Layout.Constrain(frame, nil, Vector2.new(420, 220))
	Layout.List(frame, 6)
	container = frame
	showNext()

	task.spawn(function()
		local event = Net.Event("Notify") :: RemoteEvent
		if stopped then
			return
		end
		remoteConnection = event.OnClientEvent:Connect(function(payload: any)
			if type(payload) ~= "table" then
				return
			end
			if type(payload.kind) ~= "string" or type(payload.message) ~= "string" then
				return
			end
			NotifyController.Push(payload.kind, payload.message)
		end)
	end)
end

function NotifyController.Stop()
	stopped = true
	if remoteConnection then
		remoteConnection:Disconnect()
		remoteConnection = nil
	end
	for _, entry in active do
		if entry.timer then
			task.cancel(entry.timer)
		end
		entry.dismissed = true
		entry.toast:Destroy()
	end
	table.clear(active)
	table.clear(queue)
	if container then
		container:Destroy()
		container = nil
	end
end

return NotifyController
