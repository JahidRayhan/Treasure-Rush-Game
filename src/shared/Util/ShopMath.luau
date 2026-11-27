--!strict
-- Pure shop logic. No Roblox services, no data mutation, no require().

export type UpgradeDef = {
	MaxLevel: number,
	BaseCost: number,
	CostMultiplier: number,
	StatPerLevel: number,
}
export type CosmeticDef = { Cost: number }
export type ShopConfigView = {
	Upgrades: { [string]: UpgradeDef },
	Cosmetics: { [string]: CosmeticDef },
}
export type ErrorCode =
	"INVALID_ARGUMENT"
	| "NOT_FOUND"
	| "MAX_LEVEL"
	| "ALREADY_OWNED"
	| "INSUFFICIENT_COINS"
	| "INTERNAL"
export type PurchaseInput = {
	itemId: string,
	coins: number,
	upgrades: { [string]: number },
	ownedCosmetics: { [string]: boolean },
}
export type PurchaseResult =
	{ ok: true, kind: "Upgrade" | "Cosmetic", name: string, cost: number }
	| { ok: false, error: ErrorCode }

local ShopMath = {}

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n > -math.huge and n < math.huge
end

-- "Upgrade_Speed" -> "Upgrade", "Speed"; anything else -> nil, nil
function ShopMath.parseItemId(itemId: string): (string?, string?)
	if type(itemId) ~= "string" then
		return nil, nil
	end
	local kind, name = string.match(itemId, "^(%a+)_(%w+)$")
	if kind ~= "Upgrade" and kind ~= "Cosmetic" then
		return nil, nil
	end
	return kind, name
end

-- Cost to go from currentLevel to currentLevel+1; nil at/after max level or on a bad level.
function ShopMath.nextLevelCost(def: UpgradeDef, currentLevel: number): number?
	if
		not isFinite(currentLevel)
		or currentLevel < 0
		or currentLevel ~= math.floor(currentLevel)
	then
		return nil
	end
	if currentLevel >= def.MaxLevel then
		return nil
	end
	return math.floor(def.BaseCost * def.CostMultiplier ^ currentLevel)
end

function ShopMath.canAfford(coins: number, cost: number): boolean
	return isFinite(coins) and isFinite(cost) and cost >= 0 and coins >= cost
end

-- base + level * perLevel, with the level clamped to 0..maxLevel
function ShopMath.statValue(base: number, level: number, perLevel: number, maxLevel: number): number
	local lv = if isFinite(level) then math.clamp(math.floor(level), 0, maxLevel) else 0
	return base + lv * perLevel
end

function ShopMath.validatePurchase(input: PurchaseInput, config: ShopConfigView): PurchaseResult
	local kind, name = ShopMath.parseItemId(input.itemId)
	if kind == nil or name == nil then
		return { ok = false, error = "INVALID_ARGUMENT" }
	end

	local cost: number
	if kind == "Upgrade" then
		local def = config.Upgrades[name]
		if def == nil then
			return { ok = false, error = "NOT_FOUND" }
		end
		local level = input.upgrades[name]
		if type(level) ~= "number" then
			return { ok = false, error = "INTERNAL" }
		end
		local nextCost = ShopMath.nextLevelCost(def, level)
		if nextCost == nil then
			if isFinite(level) and level >= def.MaxLevel then
				return { ok = false, error = "MAX_LEVEL" }
			end
			return { ok = false, error = "INTERNAL" }
		end
		cost = nextCost
	else
		local def = config.Cosmetics[name]
		if def == nil then
			return { ok = false, error = "NOT_FOUND" }
		end
		if input.ownedCosmetics[name] == true then
			return { ok = false, error = "ALREADY_OWNED" }
		end
		cost = def.Cost
	end

	if not ShopMath.canAfford(input.coins, cost) then
		return { ok = false, error = "INSUFFICIENT_COINS" }
	end
	return { ok = true, kind = kind :: "Upgrade" | "Cosmetic", name = name, cost = cost }
end

-- Coins paid for a duplicate cosmetic from a chest: floor(cost * fraction), fraction clamped to 0..1.
function ShopMath.duplicateRefund(cost: number, fraction: number): number
	if not isFinite(cost) or not isFinite(fraction) or cost < 0 or fraction < 0 then
		return 0
	end
	return math.floor(cost * math.min(fraction, 1))
end

return ShopMath
