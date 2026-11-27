--!strict

--[[
	Per-player sliding-window rate limiter.

	local limiter = RateLimiter.new(3, 5)      -- 3 calls per 5 seconds
	if not limiter:Check(player) then return { ok = false, error = "RATE_LIMITED" } end

	- Only ALLOWED calls are recorded, so spamming while limited does not extend the lockout.
	- Memory per player is bounded by maxCalls timestamps.
	- State is dropped on Players.PlayerRemoving (or the injected signal).
	- `options.clock` and `options.removingSignal` exist so the class is testable
	  without Roblox (see tests/RateLimiter.spec.luau). Production code passes neither.
	- Only call Check for players still in the game (player.Parent ~= nil).
]]

export type Clock = () -> number

export type ConnectionLike = {
	Disconnect: (any) -> (),
}

export type SignalLike = {
	Connect: (any, (Player) -> ()) -> ConnectionLike,
}

export type Options = {
	clock: Clock?,
	removingSignal: SignalLike?,
}

type Impl = {
	_maxCalls: number,
	_perSeconds: number,
	_clock: Clock,
	_history: { [Player]: { number } },
	_connection: ConnectionLike?,
}

local RateLimiter = {}
RateLimiter.__index = RateLimiter

export type RateLimiter = typeof(setmetatable({} :: Impl, RateLimiter))

-- Resolved lazily so this module can be required outside Roblox (unit tests).
local function getPlayerRemoving(): SignalLike
	local Players = game:GetService("Players")
	return Players.PlayerRemoving :: any
end

function RateLimiter.new(maxCalls: number, perSeconds: number, options: Options?): RateLimiter
	if type(maxCalls) ~= "number" or maxCalls < 1 or maxCalls % 1 ~= 0 then
		error("RateLimiter.new: maxCalls must be a positive integer", 2)
	end
	if
		type(perSeconds) ~= "number"
		or perSeconds ~= perSeconds
		or perSeconds <= 0
		or perSeconds == math.huge
	then
		error("RateLimiter.new: perSeconds must be a positive finite number", 2)
	end

	local resolved: Options = options or {}

	local limiter = setmetatable(
		{
			_maxCalls = maxCalls,
			_perSeconds = perSeconds,
			_clock = resolved.clock or os.clock,
			_history = {},
			_connection = nil,
		} :: Impl,
		RateLimiter
	)

	local signal: SignalLike = resolved.removingSignal or getPlayerRemoving()
	limiter._connection = signal:Connect(function(player: Player)
		limiter:Remove(player)
	end)

	return limiter
end

function RateLimiter.Check(self: RateLimiter, player: Player): boolean
	local now = self._clock()

	local history = self._history[player]
	if history == nil then
		history = {}
		self._history[player] = history
	end

	local windowStart = now - self._perSeconds
	while #history > 0 and history[1] <= windowStart do
		table.remove(history, 1)
	end

	if #history >= self._maxCalls then
		return false
	end

	table.insert(history, now)
	return true
end

function RateLimiter.Remove(self: RateLimiter, player: Player)
	self._history[player] = nil
end

function RateLimiter.GetTrackedCount(self: RateLimiter): number
	local count = 0
	for _ in self._history do
		count += 1
	end
	return count
end

function RateLimiter.Destroy(self: RateLimiter)
	local connection = self._connection
	if connection ~= nil then
		connection:Disconnect()
		self._connection = nil
	end
	table.clear(self._history)
end

return RateLimiter
