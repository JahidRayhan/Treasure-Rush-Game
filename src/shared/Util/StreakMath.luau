--!strict
-- StreakMath: pure daily-reward math. No require(), no clock reads.
-- The server passes os.time() and RewardConfig.Daily in.

export type DailyConfig = { BaseCoins: number, PerStreakDay: number, StreakCap: number }
export type Daily = { LastClaimDay: number, Streak: number }
export type Evaluation = {
	CanClaim: boolean,
	Day: number, -- today's UTC day number
	Streak: number, -- streak AFTER a successful claim (unchanged if !CanClaim)
	Reward: number, -- coins to grant (0 if !CanClaim)
	Reason: string?, -- "COOLDOWN" when !CanClaim
}

local StreakMath = {}
-- Fixed by the contract: LastClaimDay = floor(os.time() / 86400). Not a tuning value.
StreakMath.SECONDS_PER_DAY = 86400

function StreakMath.DayNumber(unixTime: number): number
	return math.floor(unixTime / StreakMath.SECONDS_PER_DAY)
end

-- Streak 1 = BaseCoins; each further streak day adds PerStreakDay; the streak is capped at
-- StreakCap for REWARD purposes (the stored streak counter itself keeps counting).
function StreakMath.RewardForStreak(streak: number, config: DailyConfig): number
	local effective = math.clamp(math.floor(streak), 1, config.StreakCap)
	return config.BaseCoins + config.PerStreakDay * (effective - 1)
end

function StreakMath.NextStreak(daily: Daily, today: number): number
	if daily.LastClaimDay == today - 1 then
		return math.max(daily.Streak, 0) + 1
	end
	return 1 -- first ever claim, or a day was missed
end

function StreakMath.Evaluate(daily: Daily, unixTime: number, config: DailyConfig): Evaluation
	local today = StreakMath.DayNumber(unixTime)
	-- ">=" also blocks claims if the stored day is in the future (clock skew / rollback).
	if daily.LastClaimDay >= today then
		return {
			CanClaim = false,
			Day = today,
			Streak = daily.Streak,
			Reward = 0,
			Reason = "COOLDOWN",
		}
	end
	local streak = StreakMath.NextStreak(daily, today)
	return {
		CanClaim = true,
		Day = today,
		Streak = streak,
		Reward = StreakMath.RewardForStreak(streak, config),
		Reason = nil,
	}
end

return StreakMath
