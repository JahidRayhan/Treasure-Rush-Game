--!strict
-- DataController: the ONLY place that listens to DataUpdated. Holds a deep-frozen copy of the
-- latest server snapshot. All other controllers read state through Get() / Changed.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net") :: ModuleScript)
local Types = require(Shared.Types) -- contract v1.1: types come from Shared.Types

local ClientRoot = (script.Parent :: Instance).Parent :: Instance
local Signal = require(ClientRoot:WaitForChild("Util"):WaitForChild("Signal") :: ModuleScript)

export type Connection = { Connected: boolean, Disconnect: (self: Connection) -> () }
export type SignalLike = {
	Connect: (self: SignalLike, fn: (...any) -> ()) -> Connection,
	Once: (self: SignalLike, fn: (...any) -> ()) -> Connection,
}

export type ClientData = Types.PlayerData

local changedSignal = Signal.new()

local DataController = {
	Changed = changedSignal :: SignalLike,
}

local current: ClientData? = nil
local remoteConnection: RBXScriptConnection? = nil
local stopped = false

local function deepFreezeCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for k, v in value do
		copy[k] = deepFreezeCopy(v)
	end
	return table.freeze(copy)
end

local function isFiniteNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Defensive shape check. The server is trusted, but a malformed snapshot must never crash the UI.
local function sanitize(raw: any): ClientData?
	if type(raw) ~= "table" then
		return nil
	end
	if not isFiniteNumber(raw.Coins) or not isFiniteNumber(raw.TotalCoinsCollected) then
		return nil
	end
	if
		type(raw.Upgrades) ~= "table"
		or type(raw.Daily) ~= "table"
		or type(raw.Stats) ~= "table"
	then
		return nil
	end
	if type(raw.OwnedCosmetics) ~= "table" or type(raw.ChestCooldowns) ~= "table" then
		return nil
	end
	if not isFiniteNumber(raw.Upgrades.Speed) or not isFiniteNumber(raw.Upgrades.Jump) then
		return nil
	end
	if not isFiniteNumber(raw.Daily.LastClaimDay) or not isFiniteNumber(raw.Daily.Streak) then
		return nil
	end
	return deepFreezeCopy(raw) :: ClientData
end

function DataController.Get(): ClientData?
	return current
end

function DataController.IsReady(): boolean
	return current ~= nil
end

function DataController.Init()
	stopped = false
	current = nil
end

function DataController.Start()
	-- Net.Event may yield until the server creates the remote, so never block the bootstrap.
	task.spawn(function()
		local event = Net.Event("DataUpdated") :: RemoteEvent
		if stopped then
			return
		end
		remoteConnection = event.OnClientEvent:Connect(function(state: any)
			local clean = sanitize(state)
			if not clean then
				warn("[DataController] Ignored malformed DataUpdated snapshot")
				return
			end
			local old = current
			current = clean
			changedSignal:Fire(clean, old)
		end)
		-- Contract v1.2: ask for a snapshot only AFTER the handler is connected (server limit: 2 per 5 s).
		local requestData = Net.Event("RequestData") :: RemoteEvent
		if not stopped then
			requestData:FireServer()
		end
	end)
end

function DataController.Stop()
	stopped = true
	if remoteConnection then
		remoteConnection:Disconnect()
		remoteConnection = nil
	end
	local signal: any = changedSignal
	signal:DisconnectAll()
	current = nil
end

return DataController
