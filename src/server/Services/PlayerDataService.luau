--!strict
-- PlayerDataService: owns persistence, session locking, autosave, replication.
-- Every DataStore call in this file goes through datastoreCall() -> Retry.Run -> pcall.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local ShopConfig = require(Shared.Config.ShopConfig)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local DataSchema = require(Shared.Util.DataSchema)
local LockLogic = require(Shared.Util.LockLogic)
local Retry = require(Shared.Util.Retry)
local RateLimiter = require(script.Parent.Parent.Security.RateLimiter)

export type PlayerData = Types.PlayerData

type State = "Loading" | "Loaded" | "Failed" | "Closing" | "Closed"

type Session = {
	Player: Player,
	Key: string,
	Token: string, -- unique per load; lock ownership is decided by this, not by JobId
	State: State,
	Data: PlayerData?,
	HasLock: boolean,
	LockLost: boolean,
	Left: boolean,
	Finished: boolean,
	SaveBusy: boolean,
	ReplicatePending: boolean,
	LastPlaytimeTick: number,
	Waiters: { thread },
	Leaderstat: IntValue?,
}

local MSG_LOCKED =
	"Your data is still in use by another server. Please wait a few minutes and rejoin."
local MSG_LOAD_FAILED =
	"We couldn't load your data safely, so you were removed to protect your progress. Please rejoin."
local MSG_LOCK_LOST = "Your session was taken over by another server. Please rejoin."

local SESSION_ID: string = if game.JobId ~= ""
	then game.JobId
	else ("studio-" .. HttpService:GenerateGUID(false))

-- Validation limits are injected into the pure DataSchema from ShopConfig.
local LIMITS: DataSchema.Limits = {
	MaxSpeedLevel = ShopConfig.Upgrades.Speed.MaxLevel,
	MaxJumpLevel = ShopConfig.Upgrades.Jump.MaxLevel,
}

local PlayerDataService = {}

local sessions: { [Player]: Session } = {}
local store: DataStore? = nil
local dataUpdatedEvent: RemoteEvent? = nil
local requestDataEvent: RemoteEvent? = nil
local requestLimiter: any = nil

----------------------------------------------------------------------
-- Loaded signal (supports both Loaded.Connect(fn) and Loaded:Connect(fn))
----------------------------------------------------------------------
local loadedHandlers: { (Player, PlayerData) -> () } = {}
local Loaded = {}
function Loaded.Connect(selfOrFn: any, maybeFn: any?): { Disconnect: () -> () }
	local fn = if type(selfOrFn) == "function" then selfOrFn else maybeFn
	assert(type(fn) == "function", "Loaded:Connect expects a function")
	table.insert(loadedHandlers, fn)
	return {
		Disconnect = function()
			local index = table.find(loadedHandlers, fn)
			if index then
				table.remove(loadedHandlers, index)
			end
		end,
	}
end
PlayerDataService.Loaded = Loaded

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------
local function datastoreCall(label: string, deadline: number?, fn: () -> any): (boolean, any)
	return Retry.Run(label, fn, {
		Attempts = GameConfig.DATASTORE_RETRIES,
		BaseBackoff = GameConfig.DATASTORE_BASE_BACKOFF,
		Deadline = deadline,
	})
end

local function resolveWaiters(session: Session)
	local waiters = session.Waiters
	session.Waiters = {}
	for _, thread in waiters do
		task.spawn(thread)
	end
end

local function sendSnapshot(session: Session)
	session.ReplicatePending = false
	local data = session.Data
	local event = dataUpdatedEvent
	if data ~= nil and event ~= nil and session.Player.Parent ~= nil then
		event:FireClient(session.Player, data)
	end
end

-- Debounce: any number of Updates in one frame produce one snapshot at end of that frame.
local function scheduleReplicate(session: Session)
	if session.ReplicatePending then
		return
	end
	session.ReplicatePending = true
	task.defer(function()
		if session.ReplicatePending then
			sendSnapshot(session)
		end
	end)
end

local function syncCoins(session: Session)
	local stat, data = session.Leaderstat, session.Data
	if stat ~= nil and data ~= nil then
		stat.Value = math.floor(data.Coins)
	end
end

local function createLeaderstats(session: Session)
	local data = session.Data
	if data == nil then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Value = math.floor(data.Coins)
	coins.Parent = folder
	folder.Parent = session.Player
	session.Leaderstat = coins
end

----------------------------------------------------------------------
-- DataStore operations (record shape: { Data = PlayerData, Lock = {JobId, Token, Time}? })
----------------------------------------------------------------------

-- Atomically claims the lock. UpdateAsync serialises concurrent transforms on one key,
-- and the decision itself is the pure, unit-tested LockLogic.Decide.
-- outcome: "acquire" | "locked" | "corrupt" | "error"
local function tryAcquire(session: Session): (string, any)
	local ds = store
	if ds == nil then
		return "error", nil
	end
	local outcome = "error"
	local acquired: any = nil

	local ok = datastoreCall("lock-acquire", nil, function()
		return ds:UpdateAsync(session.Key, function(old: any)
			outcome = "error"
			acquired = nil
			local decision, record = LockLogic.Decide(
				old,
				session.Token,
				os.time(),
				GameConfig.SESSION_LOCK_EXPIRY_SECONDS,
				SESSION_ID,
				DataSchema.Defaults
			)
			outcome = decision
			if decision ~= "acquire" or record == nil then
				return nil -- cancel: locked by someone else, or a record we don't understand
			end
			acquired = record.Data
			return record, { session.Player.UserId }
		end)
	end)

	if not ok then
		return "error", nil
	end
	if outcome == "acquire" then
		return outcome, DataSchema.DeepCopy(acquired)
	end
	return outcome, nil
end

-- Clears only OUR lock; keeps Data untouched. Used when a load is abandoned/failed.
local function releaseLockOnly(session: Session)
	local ds = store
	if ds == nil then
		return
	end
	local ok = datastoreCall("lock-release", nil, function()
		return ds:UpdateAsync(session.Key, function(old: any)
			if
				type(old) == "table"
				and type(old.Lock) == "table"
				and old.Lock.Token == session.Token
			then
				old.Lock = nil
				return old, { session.Player.UserId }
			end
			return nil
		end)
	end)
	if ok then
		session.HasLock = false
	end
end

-- Writes the in-memory snapshot, but ONLY if our lock token is still on the record.
-- release=true also clears the lock (save-and-leave). Returns true if written.
local function saveSession(session: Session, release: boolean, deadline: number?): boolean
	local ds = store
	if ds == nil or session.Data == nil or not session.HasLock or session.LockLost then
		return false -- nothing loaded / no lock => never write
	end
	while session.SaveBusy do
		task.wait()
	end
	local data = session.Data
	if data == nil or session.LockLost then
		return false
	end
	session.SaveBusy = true

	-- Playtime goes through DataSchema.Mutate like every other change: snapshot, pcall,
	-- validate, rollback. Synchronous (no yield), so it is atomic w.r.t. Update callbacks.
	local now = os.time()
	local elapsed = math.max(0, now - session.LastPlaytimeTick)
	session.LastPlaytimeTick = now
	DataSchema.Mutate(data, function(d)
		d.Stats.PlaytimeSeconds += elapsed
	end, LIMITS)
	local snapshot = DataSchema.DeepCopy(data) -- decoupled from live data during retries

	local outcome = "error"
	local ok = datastoreCall("save", deadline, function()
		return ds:UpdateAsync(session.Key, function(old: any)
			outcome = "lost"
			if
				type(old) ~= "table"
				or type(old.Lock) ~= "table"
				or old.Lock.Token ~= session.Token
			then
				return nil -- lock was taken over: DO NOT overwrite the new owner's data
			end
			outcome = "saved"
			local lock = if release
				then nil
				else { JobId = SESSION_ID, Token = session.Token, Time = os.time() }
			return { Data = snapshot, Lock = lock }, { session.Player.UserId }
		end)
	end)

	session.SaveBusy = false

	if ok and outcome == "saved" then
		if release then
			session.HasLock = false
		end
		return true
	end
	if ok and outcome == "lost" then
		session.LockLost = true
		warn(("[PlayerDataService] lock lost for %s; refusing further writes"):format(session.Key))
		if session.Player.Parent ~= nil then
			session.Player:Kick(MSG_LOCK_LOST)
		end
	end
	return false
end

----------------------------------------------------------------------
-- Session lifecycle
----------------------------------------------------------------------
local function closeSession(session: Session, deadline: number?)
	if session.State ~= "Loaded" then
		return
	end
	session.State = "Closing" -- from here Update() is refused; Get() still readable
	saveSession(session, true, deadline)
	session.State = "Closed"
	session.Finished = true
	if sessions[session.Player] == session then
		sessions[session.Player] = nil
	end
end

local function failLoad(session: Session, reason: string, message: string, tryRelease: boolean)
	warn(("[PlayerDataService] load failed for %s: %s"):format(session.Key, reason))
	session.State = "Failed"
	resolveWaiters(session)
	if session.Player.Parent ~= nil then
		session.Player:Kick(message)
	end
	if session.Left and sessions[session.Player] == session then
		sessions[session.Player] = nil
	end
	if tryRelease then
		releaseLockOnly(session) -- token-guarded, never writes data
	end
	session.Finished = true
end

local function startAutosave(session: Session)
	task.spawn(function()
		task.wait(math.random() * GameConfig.AUTOSAVE_INTERVAL) -- stagger across players
		while session.State == "Loaded" and not session.LockLost do
			saveSession(session, false, nil)
			task.wait(GameConfig.AUTOSAVE_INTERVAL)
		end
	end)
end

local function loadSession(session: Session)
	local deadline = os.clock() + GameConfig.SESSION_LOCK_WAIT_SECONDS
	local outcome = "error"
	local raw: any = nil

	while true do
		if session.Left then
			break
		end
		outcome, raw = tryAcquire(session)
		if outcome ~= "locked" or os.clock() >= deadline then
			break
		end
		task.wait(GameConfig.SESSION_LOCK_POLL_SECONDS)
	end
	if outcome == "acquire" then
		session.HasLock = true
	end

	if session.Left then -- player left mid-load: undo our lock, keep their data untouched
		if session.HasLock then
			releaseLockOnly(session)
		end
		session.State = "Closed"
		session.Finished = true
		sessions[session.Player] = nil
		resolveWaiters(session)
		return
	end
	if outcome == "locked" then
		return failLoad(session, "locked by another session", MSG_LOCKED, false)
	end
	if outcome ~= "acquire" then
		-- "corrupt": never touch the record. "error": we may have written our lock; release it.
		return failLoad(session, outcome, MSG_LOAD_FAILED, outcome == "error")
	end

	local migrated, migrateErr = DataSchema.Migrate(raw)
	if migrated == nil then
		return failLoad(session, "migrate: " .. tostring(migrateErr), MSG_LOAD_FAILED, true)
	end
	local merged = DataSchema.Merge(migrated)
	local valid, validateErr = DataSchema.Validate(merged, LIMITS)
	if not valid then
		return failLoad(session, "validate: " .. tostring(validateErr), MSG_LOAD_FAILED, true)
	end

	session.Data = merged :: any
	session.State = "Loaded"
	session.LastPlaytimeTick = os.time()
	createLeaderstats(session)
	sendSnapshot(session)
	resolveWaiters(session)
	local loadedData = session.Data :: PlayerData
	for _, handler in table.clone(loadedHandlers) do
		task.spawn(handler, session.Player, loadedData)
	end
	startAutosave(session)
end

local function onPlayerAdded(player: Player)
	if sessions[player] ~= nil then
		return
	end
	local session: Session = {
		Player = player,
		Key = "Player_" .. player.UserId,
		Token = HttpService:GenerateGUID(false),
		State = "Loading",
		Data = nil,
		HasLock = false,
		LockLost = false,
		Left = false,
		Finished = false,
		SaveBusy = false,
		ReplicatePending = false,
		LastPlaytimeTick = os.time(),
		Waiters = {},
		Leaderstat = nil,
	}
	sessions[player] = session
	loadSession(session)
end

local function onPlayerRemoving(player: Player)
	local session = sessions[player]
	if session == nil then
		return
	end
	session.Left = true
	resolveWaiters(session)
	if session.State == "Loaded" then
		closeSession(session, nil)
	elseif session.State == "Failed" then
		sessions[player] = nil
	end
	-- "Loading": loadSession owns cleanup. "Closing": another thread is already saving.
end

local function onShutdown()
	local deadline = os.clock() + GameConfig.BINDTOCLOSE_MAX_SECONDS
	local pending = 0
	for _, session in table.clone(sessions) do
		pending += 1
		task.spawn(function() -- all players in parallel
			if session.State == "Loaded" then
				closeSession(session, deadline)
			elseif session.State == "Loading" or session.State == "Closing" then
				session.Left = true
				while not session.Finished and os.clock() < deadline do
					task.wait()
				end
			end
			pending -= 1
		end)
	end
	while pending > 0 and os.clock() < deadline do
		task.wait()
	end
end

----------------------------------------------------------------------
-- Public API (contract)
----------------------------------------------------------------------
function PlayerDataService.IsLoaded(player: Player): boolean
	local session = sessions[player]
	return session ~= nil and session.State == "Loaded"
end

-- Returns live data (read-only for callers) while Loaded or Closing; nil otherwise.
function PlayerDataService.Get(player: Player): PlayerData?
	local session = sessions[player]
	if session ~= nil and (session.State == "Loaded" or session.State == "Closing") then
		return session.Data
	end
	return nil
end

function PlayerDataService.WaitForData(player: Player): PlayerData?
	while player.Parent ~= nil do
		local session = sessions[player]
		if session == nil then
			task.wait()
		elseif session.Left then
			return nil
		elseif session.State == "Loaded" then
			return session.Data
		elseif session.State ~= "Loading" then
			return nil
		else
			table.insert(session.Waiters, coroutine.running())
			coroutine.yield()
		end
	end
	return nil
end

-- Transactional: fn runs in pcall on live data; on error or invalid result, rolled back.
-- fn must not yield. Returns false if not loaded or if fn failed (and was rolled back).
function PlayerDataService.Update(player: Player, fn: (PlayerData) -> ()): boolean
	local session = sessions[player]
	if session == nil or session.State ~= "Loaded" or session.Data == nil then
		return false
	end
	local ok, err = DataSchema.Mutate(session.Data :: any, fn :: any, LIMITS)
	if not ok then
		warn(
			("[PlayerDataService] Update rolled back for %s: %s"):format(session.Key, tostring(err))
		)
		return false
	end
	syncCoins(session)
	scheduleReplicate(session)
	return true
end

function PlayerDataService.Replicate(player: Player)
	local session = sessions[player]
	if session ~= nil and session.State == "Loaded" then
		sendSnapshot(session)
	end
end

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
function PlayerDataService:Init()
	local ok, ds = pcall(function()
		return DataStoreService:GetDataStore(GameConfig.PLAYER_DATASTORE_NAME)
	end)
	store = if ok then ds else nil -- nil store => every load fails safely (kick), never defaults
	dataUpdatedEvent = Net.Event("DataUpdated")
	requestDataEvent = Net.Event("RequestData")
	local limits = GameConfig.RATE_LIMITS.RequestData -- {calls, seconds}
	requestLimiter = RateLimiter.new(limits[1], limits[2])
end

function PlayerDataService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	-- Client fires RequestData once after connecting its DataUpdated handler.
	-- No arguments are read; if the player is not loaded yet, the post-load snapshot covers it.
	local requestEvent = requestDataEvent
	if requestEvent ~= nil then
		requestEvent.OnServerEvent:Connect(function(player: Player)
			if player.Parent == nil or not requestLimiter:Check(player) then
				return
			end
			if PlayerDataService.IsLoaded(player) then
				PlayerDataService.Replicate(player)
			end
		end)
	end

	game:BindToClose(onShutdown)
end

return PlayerDataService
