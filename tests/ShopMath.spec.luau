--!nonstrict
local Harness = require("./harness")
local ShopMath = require("../src/shared/Util/ShopMath")

local config = {
	Upgrades = {
		Speed = { MaxLevel = 5, BaseCost = 50, CostMultiplier = 1.8, StatPerLevel = 2 },
		Jump = { MaxLevel = 5, BaseCost = 60, CostMultiplier = 1.8, StatPerLevel = 5 },
	},
	Cosmetics = { RedTrail = { Cost = 150 }, Crown = { Cost = 1000 } },
}

local function input(itemId, coins, speed, owned)
	return {
		itemId = itemId,
		coins = coins,
		upgrades = { Speed = speed or 0, Jump = 0 },
		ownedCosmetics = owned or {},
	}
end

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("ShopMath.nextLevelCost", function()
		it("follows floor(Base * Mult ^ level)", function()
			local expected = { 50, 90, 162, 291, 524 }
			for level = 0, 4 do
				expect(ShopMath.nextLevelCost(config.Upgrades.Speed, level)).to.equal(
					expected[level + 1]
				)
			end
		end)
		it("is strictly increasing across all levels", function()
			local prev = -1
			for level = 0, config.Upgrades.Jump.MaxLevel - 1 do
				local c = ShopMath.nextLevelCost(config.Upgrades.Jump, level)
				expect(c ~= nil and c > prev).to.equal(true)
				prev = c
			end
		end)
		it("returns nil at and above max level", function()
			expect(ShopMath.nextLevelCost(config.Upgrades.Speed, 5)).to.equal(nil)
			expect(ShopMath.nextLevelCost(config.Upgrades.Speed, 6)).to.equal(nil)
		end)
		it("returns nil for invalid levels", function()
			expect(ShopMath.nextLevelCost(config.Upgrades.Speed, -1)).to.equal(nil)
			expect(ShopMath.nextLevelCost(config.Upgrades.Speed, 0.5)).to.equal(nil)
			expect(ShopMath.nextLevelCost(config.Upgrades.Speed, 0 / 0)).to.equal(nil)
		end)
	end)

	describe("ShopMath.canAfford", function()
		it("accepts an exact balance", function()
			expect(ShopMath.canAfford(50, 50)).to.equal(true)
		end)
		it("rejects a short balance", function()
			expect(ShopMath.canAfford(49, 50)).to.equal(false)
		end)
		it("rejects negative cost, NaN and infinite coins", function()
			expect(ShopMath.canAfford(100, -1)).to.equal(false)
			expect(ShopMath.canAfford(0 / 0, 10)).to.equal(false)
			expect(ShopMath.canAfford(math.huge, 10)).to.equal(false)
		end)
	end)

	describe("ShopMath.statValue", function()
		it("computes base + level * perLevel", function()
			expect(ShopMath.statValue(16, 0, 2, 5)).to.equal(16)
			expect(ShopMath.statValue(16, 3, 2, 5)).to.equal(22)
		end)
		it("clamps the level to 0..max", function()
			expect(ShopMath.statValue(16, 99, 2, 5)).to.equal(26)
			expect(ShopMath.statValue(16, -4, 2, 5)).to.equal(16)
			expect(ShopMath.statValue(16, 0 / 0, 2, 5)).to.equal(16)
		end)
	end)

	describe("ShopMath.validatePurchase", function()
		it("ok for an affordable upgrade", function()
			local r = ShopMath.validatePurchase(input("Upgrade_Speed", 50, 0), config)
			expect(r.ok).to.equal(true)
			expect(r.cost).to.equal(50)
			expect(r.kind).to.equal("Upgrade")
			expect(r.name).to.equal("Speed")
		end)
		it("ok for an affordable cosmetic", function()
			local r = ShopMath.validatePurchase(input("Cosmetic_RedTrail", 150), config)
			expect(r.ok).to.equal(true)
			expect(r.cost).to.equal(150)
			expect(r.kind).to.equal("Cosmetic")
		end)
		it("INVALID_ARGUMENT for malformed ids", function()
			local ids = {
				"",
				"Speed",
				"Upgrade_",
				"Upgrade_Sp eed",
				"Weapon_Sword",
				"Upgrade__Speed",
				"Upgrade_Speed_x",
			}
			for _, id in ipairs(ids) do
				local r = ShopMath.validatePurchase(input(id, 9999), config)
				expect(r.ok).to.equal(false)
				expect(r.error).to.equal("INVALID_ARGUMENT")
			end
		end)
		it("NOT_FOUND for unknown upgrade or cosmetic", function()
			expect(ShopMath.validatePurchase(input("Upgrade_Fly", 9999), config).error).to.equal(
				"NOT_FOUND"
			)
			expect(ShopMath.validatePurchase(input("Cosmetic_Nope", 9999), config).error).to.equal(
				"NOT_FOUND"
			)
		end)
		it("MAX_LEVEL at the cap", function()
			expect(ShopMath.validatePurchase(input("Upgrade_Speed", 99999, 5), config).error).to.equal(
				"MAX_LEVEL"
			)
		end)
		it("ALREADY_OWNED for a duplicate cosmetic", function()
			local r = ShopMath.validatePurchase(
				input("Cosmetic_Crown", 99999, 0, { Crown = true }),
				config
			)
			expect(r.error).to.equal("ALREADY_OWNED")
		end)
		it("INSUFFICIENT_COINS when short", function()
			expect(ShopMath.validatePurchase(input("Upgrade_Speed", 49, 0), config).error).to.equal(
				"INSUFFICIENT_COINS"
			)
			expect(ShopMath.validatePurchase(input("Cosmetic_Crown", 999), config).error).to.equal(
				"INSUFFICIENT_COINS"
			)
		end)
		it("INTERNAL when the stored level is not a number", function()
			local bad = input("Upgrade_Speed", 100)
			bad.upgrades.Speed = "x"
			expect(ShopMath.validatePurchase(bad, config).error).to.equal("INTERNAL")
		end)
		it("INTERNAL when the stored level is invalid but below max", function()
			expect(ShopMath.validatePurchase(input("Upgrade_Speed", 999, -1), config).error).to.equal(
				"INTERNAL"
			)
		end)
		it("never returns ok with a cost above the balance", function()
			local violations = 0
			for coins = 0, 600, 7 do
				for level = 0, 5 do
					local r =
						ShopMath.validatePurchase(input("Upgrade_Speed", coins, level), config)
					if r.ok and r.cost > coins then
						violations += 1
					end
				end
			end
			expect(violations).to.equal(0)
		end)
	end)

	describe("ShopMath.duplicateRefund", function()
		it("is floor(cost * fraction)", function()
			expect(ShopMath.duplicateRefund(150, 0.5)).to.equal(75)
			expect(ShopMath.duplicateRefund(1000, 0.5)).to.equal(500)
			expect(ShopMath.duplicateRefund(301, 0.5)).to.equal(150)
		end)
		it("clamps the fraction to at most 1", function()
			expect(ShopMath.duplicateRefund(100, 2)).to.equal(100)
		end)
		it("returns 0 for invalid inputs", function()
			expect(ShopMath.duplicateRefund(150, -1)).to.equal(0)
			expect(ShopMath.duplicateRefund(150, 0 / 0)).to.equal(0)
			expect(ShopMath.duplicateRefund(150, math.huge)).to.equal(0)
			expect(ShopMath.duplicateRefund(-5, 0.5)).to.equal(0)
		end)
	end)
end
