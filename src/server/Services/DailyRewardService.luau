--!strict
-- DailyRewardService: ClaimDailyReward. Server time only; no client-supplied values used.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local RewardConfig = require(Shared.Config.RewardConfig)
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local StreakMath = require(Shared.Util.StreakMath)
local RateLimiter = require(script.Parent.Parent.Security.RateLimiter)
local PlayerDataService = require(script.Parent.PlayerDataService)

local DailyRewardService = {}

local limits = GameConfig.RATE_LIMITS.ClaimDailyReward -- {calls, seconds}
local limiter = RateLimiter.new(limits[1], limits[2])

local claimRemote: RemoteFunction? = nil
local notifyEvent: RemoteEvent? = nil

local function handleClaim(player: Player): Types.ClaimDailyRewardResponse
	if player.Parent == nil then
		return { ok = false, error = "NOT_LOADED" } -- RateLimiter.Check only for players still in game
	end
	if not limiter:Check(player) then
		return { ok = false, error = "RATE_LIMITED" }
	end
	if not PlayerDataService.IsLoaded(player) then
		return { ok = false, error = "NOT_LOADED" }
	end

	local now = os.time() -- UTC epoch; the ONLY time source
	-- Result travels out of the callback through a table field (strict-mode friendly upvalue).
	local box: { Evaluation: StreakMath.Evaluation? } = { Evaluation = nil }

	-- Evaluate INSIDE the Update callback: it runs synchronously on live data, so the
	-- check and the mutation are atomic (no yield between them => no double claim).
	local updated = PlayerDataService.Update(player, function(data)
		local result = StreakMath.Evaluate(data.Daily, now, RewardConfig.Daily)
		box.Evaluation = result
		if not result.CanClaim then
			return
		end
		data.Daily.LastClaimDay = result.Day
		data.Daily.Streak = result.Streak
		data.Coins += result.Reward
		data.TotalCoinsCollected += result.Reward
	end)

	local evaluation = box.Evaluation
	if not updated or evaluation == nil then
		return {
			ok = false,
			error = if PlayerDataService.IsLoaded(player) then "INTERNAL" else "NOT_LOADED",
		}
	end
	if not evaluation.CanClaim then
		return { ok = false, error = "COOLDOWN" }
	end

	if notifyEvent ~= nil then
		notifyEvent:FireClient(player, {
			kind = "success",
			message = string.format(
				"Daily reward: +%d coins (day %d streak)",
				evaluation.Reward,
				evaluation.Streak
			),
		})
	end
	return { ok = true, coins = evaluation.Reward, streak = evaluation.Streak }
end

function DailyRewardService:Init()
	claimRemote = Net.Function("ClaimDailyReward")
	notifyEvent = Net.Event("Notify")
end

function DailyRewardService:Start()
	local remote = claimRemote
	if remote == nil then
		return
	end
	remote.OnServerInvoke = function(player: Player): Types.ClaimDailyRewardResponse
		local ok, result = pcall(handleClaim, player) -- extra client args are ignored
		if ok then
			return result
		end
		warn("[DailyRewardService] " .. tostring(result))
		return { ok = false, error = "INTERNAL" }
	end
end

return DailyRewardService
