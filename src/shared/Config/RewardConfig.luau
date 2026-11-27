--!strict

--[[
	Chest tiers are weighted tables. An entry has `weight` and EITHER `coins`
	OR `cosmetic`. Tier1 is the contract's example. Tier2 and Tier3 are the
	values approved in the W1 review.

	Daily rewards (approved formula, implemented by DailyRewardService, W2):
		coins = BaseCoins + PerStreakDay * (min(streak, StreakCap) - 1)
	so day 1 pays 50 and day 7 or later pays 200.
	Streak rules: claiming on LastClaimDay + 1 increments the streak, a gap
	resets it to 1, and a second claim on the same day returns "COOLDOWN".
	This file holds only the numbers below; the formula and streak rules
	live in shared/Util/StreakMath.

	DuplicateCosmeticRefundFraction: a duplicate cosmetic from a chest pays
	floor(shopCost * fraction) coins.
]]

export type RewardEntry = {
	weight: number,
	coins: number?,
	cosmetic: string?,
}

export type DailyRewardConfig = {
	BaseCoins: number,
	PerStreakDay: number,
	StreakCap: number,
}

export type RewardConfig = {
	ChestTiers: { [string]: { RewardEntry } },
	Daily: DailyRewardConfig,
	DuplicateCosmeticRefundFraction: number,
}

local function freezeEntries(entries: { RewardEntry }): { RewardEntry }
	for _, entry in entries do
		table.freeze(entry)
	end
	return table.freeze(entries)
end

local RewardConfig: RewardConfig = table.freeze({
	ChestTiers = table.freeze({
		Tier1 = freezeEntries({
			{ weight = 70, coins = 25 },
			{ weight = 25, coins = 60 },
			{ weight = 5, cosmetic = "RedTrail" },
		}),
		Tier2 = freezeEntries({
			{ weight = 60, coins = 75 },
			{ weight = 30, coins = 150 },
			{ weight = 10, cosmetic = "PirateHat" },
		}),
		Tier3 = freezeEntries({
			{ weight = 50, coins = 200 },
			{ weight = 35, coins = 400 },
			{ weight = 10, cosmetic = "GoldTrail" },
			{ weight = 5, cosmetic = "Crown" },
		}),
	}),
	Daily = table.freeze({
		BaseCoins = 50,
		PerStreakDay = 25,
		StreakCap = 7,
	}),
	DuplicateCosmeticRefundFraction = 0.5,
})

return RewardConfig
