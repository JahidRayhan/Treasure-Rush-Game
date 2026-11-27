--!nonstrict
local Harness = require("./harness")
local StreakMath = require("../src/shared/Util/StreakMath")

local DAY = 86400
local CFG = { BaseCoins = 50, PerStreakDay = 25, StreakCap = 7 }
local D = 20000 -- an arbitrary UTC day number

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("DayNumber", function()
		it("flips exactly at UTC midnight", function()
			expect(StreakMath.DayNumber(0)).to.equal(0)
			expect(StreakMath.DayNumber(DAY - 1)).to.equal(0)
			expect(StreakMath.DayNumber(DAY)).to.equal(1)
			expect(StreakMath.DayNumber(2 * DAY - 1)).to.equal(1)
			expect(StreakMath.DayNumber(2 * DAY)).to.equal(2)
		end)
	end)

	describe("RewardForStreak", function()
		it("base, increments, and cap", function()
			expect(StreakMath.RewardForStreak(1, CFG)).to.equal(50)
			expect(StreakMath.RewardForStreak(2, CFG)).to.equal(75)
			expect(StreakMath.RewardForStreak(7, CFG)).to.equal(200)
			expect(StreakMath.RewardForStreak(8, CFG)).to.equal(200)
			expect(StreakMath.RewardForStreak(1000, CFG)).to.equal(200)
		end)

		it("clamps nonsense streaks up to 1", function()
			expect(StreakMath.RewardForStreak(0, CFG)).to.equal(50)
			expect(StreakMath.RewardForStreak(-4, CFG)).to.equal(50)
		end)

		it("uses the injected config, not hidden constants", function()
			local other = { BaseCoins = 10, PerStreakDay = 5, StreakCap = 3 }
			expect(StreakMath.RewardForStreak(1, other)).to.equal(10)
			expect(StreakMath.RewardForStreak(3, other)).to.equal(20)
			expect(StreakMath.RewardForStreak(9, other)).to.equal(20)
		end)
	end)

	describe("Evaluate", function()
		it("first ever claim starts streak 1", function()
			local e = StreakMath.Evaluate({ LastClaimDay = 0, Streak = 0 }, D * DAY + 100, CFG)
			expect(e.CanClaim).to.equal(true)
			expect(e.Streak).to.equal(1)
			expect(e.Reward).to.equal(50)
			expect(e.Day).to.equal(D)
		end)

		it("same day: cannot claim again, including 23:59:59", function()
			local daily = { LastClaimDay = D, Streak = 3 }
			local e1 = StreakMath.Evaluate(daily, D * DAY, CFG)
			local e2 = StreakMath.Evaluate(daily, D * DAY + DAY - 1, CFG)
			for _, e in { e1, e2 } do
				expect(e.CanClaim).to.equal(false)
				expect(e.Reason).to.equal("COOLDOWN")
				expect(e.Reward).to.equal(0)
				expect(e.Streak).to.equal(3)
			end
		end)

		it("next day: streak increments, and the UTC midnight boundary is exact", function()
			local daily = { LastClaimDay = D, Streak = 3 }
			local before = StreakMath.Evaluate(daily, (D + 1) * DAY - 1, CFG)
			local at = StreakMath.Evaluate(daily, (D + 1) * DAY, CFG)
			expect(before.CanClaim).to.equal(false)
			expect(at.CanClaim).to.equal(true)
			expect(at.Streak).to.equal(4)
			expect(at.Reward).to.equal(125)
		end)

		it("missed a day: streak resets to 1", function()
			local e = StreakMath.Evaluate({ LastClaimDay = D, Streak = 6 }, (D + 2) * DAY, CFG)
			expect(e.CanClaim).to.equal(true)
			expect(e.Streak).to.equal(1)
			expect(e.Reward).to.equal(50)
		end)

		it("cap: reward stops growing at the cap while the streak keeps counting", function()
			local atCap = StreakMath.Evaluate({ LastClaimDay = D, Streak = 6 }, (D + 1) * DAY, CFG)
			expect(atCap.Streak).to.equal(7)
			expect(atCap.Reward).to.equal(200)
			local past = StreakMath.Evaluate({ LastClaimDay = D, Streak = 10 }, (D + 1) * DAY, CFG)
			expect(past.Streak).to.equal(11)
			expect(past.Reward).to.equal(200)
		end)

		it("clock moved backwards: stored day in the future blocks claims", function()
			local e = StreakMath.Evaluate({ LastClaimDay = D + 5, Streak = 2 }, D * DAY, CFG)
			expect(e.CanClaim).to.equal(false)
			expect(e.Reason).to.equal("COOLDOWN")
		end)

		it("treats a negative stored streak as 0 and never mutates input", function()
			local daily = { LastClaimDay = D, Streak = -5 }
			local e = StreakMath.Evaluate(daily, (D + 1) * DAY, CFG)
			expect(e.Streak).to.equal(1)
			expect(daily.LastClaimDay).to.equal(D)
			expect(daily.Streak).to.equal(-5)
		end)
	end)
end
