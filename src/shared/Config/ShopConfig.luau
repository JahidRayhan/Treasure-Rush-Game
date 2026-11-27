--!strict

--[[
	Cost for next level = math.floor(BaseCost * CostMultiplier ^ currentLevel)
	StatPerLevel: Speed = walkspeed added per level, Jump = jumppower added per level.
	Item ids: "Upgrade_Speed", "Upgrade_Jump", "Cosmetic_<name>"
	Data stores the BARE cosmetic name ("RedTrail"), not "Cosmetic_RedTrail".
]]

export type UpgradeConfig = {
	MaxLevel: number,
	BaseCost: number,
	CostMultiplier: number,
	StatPerLevel: number,
}

export type CosmeticConfig = {
	Cost: number,
}

export type ShopConfig = {
	Upgrades: { [string]: UpgradeConfig },
	Cosmetics: { [string]: CosmeticConfig },
}

local ShopConfig: ShopConfig = table.freeze({
	Upgrades = table.freeze({
		Speed = table.freeze({
			MaxLevel = 5,
			BaseCost = 50,
			CostMultiplier = 1.8,
			StatPerLevel = 2,
		}),
		Jump = table.freeze({
			MaxLevel = 5,
			BaseCost = 60,
			CostMultiplier = 1.8,
			StatPerLevel = 5,
		}),
	}),
	Cosmetics = table.freeze({
		RedTrail = table.freeze({ Cost = 150 }),
		GoldTrail = table.freeze({ Cost = 400 }),
		PirateHat = table.freeze({ Cost = 300 }),
		Crown = table.freeze({ Cost = 1000 }),
	}),
})

return ShopConfig
