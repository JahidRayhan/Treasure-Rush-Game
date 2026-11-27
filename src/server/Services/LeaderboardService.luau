--!strict
-- LeaderboardService: OrderedDataStore "TotalCoins", cached top-N, GetLeaderboard remote.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local Retry = require(Shared.Util.Retry)
local RateLimiter = require(script.Parent.Parent.Security.RateLimiter)
local PlayerDataService = require(script.Parent.PlayerDataService)

type Entry = { UserId: number, Name: string, Coins: number }

local LeaderboardService = {}

local limits = GameConfig.RATE_LIMITS.GetLeaderboard
local limiter = RateLimiter.new(limits[1], limits[2])

local orderedStore: OrderedDataStore? = nil
local remote: RemoteFunction? = nil
local cachedTop: { Entry } = {}
local nameCache: { [number]: string } = {}
local lastWritten: { [number]: number } = {}
local lastKnownTotal: { [number]: number } = {} -- fallback for the final write on shutdown/leave
local writing: { [number]: boolean } = {}
local pendingWrites = 0

local function storeCall(label: string, deadline: number?, fn: () -> any): (boolean, any)
	return Retry.Run(label, fn, {
		Attempts = GameConfig.DATASTORE_RETRIES,
		BaseBackoff = GameConfig.DATASTORE_BASE_BACKOFF,
		Deadline = deadline,
	})
end

local function resolveName(userId: number): string
	local cached = nameCache[userId]
	if cached ~= nil then
		return cached
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and type(name) == "string" then
		nameCache[userId] = name
		return name
	end
	return "Unknown" -- not cached, so the next refresh tries again
end

-- Monotonic write: never lowers a stored score (a late write from an old server can't regress it).
local function writeScore(userId: number, total: number, deadline: number?): boolean
	local ds = orderedStore
	if ds == nil then
		return false
	end
	local ok = storeCall("leaderboard-write", deadline, function()
		return ds:UpdateAsync(tostring(userId), function(old: any)
			if type(old) == "number" and old >= total then
				return nil
			end
			return total
		end)
	end)
	return ok
end

-- Remembers the player's TotalCoinsCollected synchronously (before any yield), then writes it.
-- If PlayerDataService has already removed the session (BindToClose callbacks run concurrently,
-- so Get() may be nil), the last remembered value is used instead.
local function flush(player: Player, deadline: number?)
	local userId = player.UserId
	local data = PlayerDataService.Get(player)
	if data ~= nil then
		lastKnownTotal[userId] = math.floor(data.TotalCoinsCollected)
	end
	local total = lastKnownTotal[userId]
	if total == nil then
		return -- never saw this player's data: nothing trustworthy to write
	end
	if lastWritten[userId] == total or writing[userId] then
		return
	end
	writing[userId] = true
	pendingWrites += 1
	if writeScore(userId, total, deadline) then
		lastWritten[userId] = total
	end
	writing[userId] = nil
	pendingWrites -= 1
end

local function refreshTop()
	local ds = orderedStore
	if ds == nil then
		return
	end
	local ok, pages = storeCall("leaderboard-read", nil, function()
		return ds:GetSortedAsync(false, GameConfig.LEADERBOARD_SIZE)
	end)
	if not ok then
		return -- keep serving the previous cache
	end
	local okPage, page = pcall(function()
		return (pages :: DataStorePages):GetCurrentPage()
	end)
	if not okPage then
		return
	end
	local top: { Entry } = {}
	for _, item in page :: any do
		local userId = tonumber(item.key)
		local coins = item.value
		if userId ~= nil and type(coins) == "number" then
			table.insert(top, { UserId = userId, Name = resolveName(userId), Coins = coins })
		end
	end
	cachedTop = top
end

local function handleGetLeaderboard(player: Player): Types.GetLeaderboardResponse
	if player.Parent == nil then
		return { top = {}, error = "NOT_LOADED" } -- RateLimiter.Check only for players still in game
	end
	if not limiter:Check(player) then
		return { top = {}, error = "RATE_LIMITED" }
	end
	local top = table.clone(cachedTop)
	local myRank: number? = nil
	for index, entry in top do
		if entry.UserId == player.UserId then
			myRank = index
			break
		end
	end
	return { top = top, myRank = myRank } -- myRank nil when outside the cached top list
end

function LeaderboardService:Init()
	local ok, ds = pcall(function()
		return DataStoreService:GetOrderedDataStore(GameConfig.LEADERBOARD_DATASTORE_NAME)
	end)
	orderedStore = if ok then ds else nil
	remote = Net.Function("GetLeaderboard")
end

function LeaderboardService:Start()
	local fn = remote
	if fn ~= nil then
		fn.OnServerInvoke = handleGetLeaderboard
	end

	-- Remember each player's total as soon as their data loads.
	PlayerDataService.Loaded.Connect(function(player, data)
		lastKnownTotal[player.UserId] = math.floor(data.TotalCoinsCollected)
	end)

	task.spawn(function()
		while true do
			refreshTop()
			task.wait(GameConfig.LEADERBOARD_REFRESH_SECONDS)
		end
	end)

	-- One sweep per interval => each player is written at most once per interval.
	-- flush() also refreshes lastKnownTotal for every player on each sweep.
	task.spawn(function()
		while true do
			task.wait(GameConfig.LEADERBOARD_WRITE_INTERVAL_SECONDS)
			for _, player in Players:GetPlayers() do
				task.spawn(flush, player, nil)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		task.spawn(function()
			flush(player, nil) -- final write on leave
			lastWritten[player.UserId] = nil
			lastKnownTotal[player.UserId] = nil
		end)
	end)

	game:BindToClose(function()
		local deadline = os.clock() + GameConfig.BINDTOCLOSE_MAX_SECONDS
		for _, player in Players:GetPlayers() do
			task.spawn(flush, player, deadline)
		end
		while pendingWrites > 0 and os.clock() < deadline do
			task.wait()
		end
	end)
end

return LeaderboardService
