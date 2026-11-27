--!nonstrict
local Harness = require("./harness")
local DataSchema = require("../src/shared/Util/DataSchema")

local LIMITS = { MaxSpeedLevel = 5, MaxJumpLevel = 5 }

local function deepEqual(a, b)
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("Defaults / Validate", function()
		it("defaults are valid", function()
			local ok = DataSchema.Validate(DataSchema.Defaults(), LIMITS)
			expect(ok).to.equal(true)
		end)

		it("rejects bad values", function()
			local function bad(mutator)
				local d = DataSchema.Defaults()
				mutator(d)
				local ok = DataSchema.Validate(d, LIMITS)
				expect(ok).to.equal(false)
			end
			bad(function(d)
				d.Coins = -1
			end)
			bad(function(d)
				d.Coins = 0 / 0
			end)
			bad(function(d)
				d.Coins = math.huge
			end)
			bad(function(d)
				d.Coins = "5"
			end)
			bad(function(d)
				d.Upgrades.Speed = 99
			end)
			bad(function(d)
				d.Upgrades.Jump = 1.5
			end)
			bad(function(d)
				d.OwnedCosmetics = { Crown = "yes" }
			end)
			bad(function(d)
				d.ChestCooldowns = { a = "x" }
			end)
			bad(function(d)
				d.EquippedCosmetic = 5
			end)
			bad(function(d)
				d.Daily = nil
			end)
			bad(function(d)
				d.Stats.Deaths = -3
			end)
		end)

		it("uses the injected limits for upgrade levels", function()
			local d = DataSchema.Defaults()
			d.Upgrades.Speed = 6
			expect(DataSchema.Validate(d, { MaxSpeedLevel = 5, MaxJumpLevel = 5 })).to.equal(false)
			expect(DataSchema.Validate(d, { MaxSpeedLevel = 6, MaxJumpLevel = 5 })).to.equal(true)
			d.Upgrades.Speed = 0
			d.Upgrades.Jump = 6
			expect(DataSchema.Validate(d, { MaxSpeedLevel = 5, MaxJumpLevel = 5 })).to.equal(false)
			expect(DataSchema.Validate(d, { MaxSpeedLevel = 5, MaxJumpLevel = 6 })).to.equal(true)
		end)
	end)

	describe("Merge", function()
		it("fills missing top-level and nested fields", function()
			local merged = DataSchema.Merge({ Version = 1, Coins = 10, Upgrades = { Speed = 2 } })
			expect(merged.Coins).to.equal(10)
			expect(merged.Upgrades.Speed).to.equal(2)
			expect(merged.Upgrades.Jump).to.equal(0)
			expect(merged.Stats.Deaths).to.equal(0)
			expect(merged.Daily.Streak).to.equal(0)
			expect(merged.TotalCoinsCollected).to.equal(0)
			expect(DataSchema.Validate(merged, LIMITS)).to.equal(true)
		end)

		it("never overwrites existing values and keeps map keys and unknown fields", function()
			local merged = DataSchema.Merge({
				Version = 1,
				Coins = 99,
				TotalCoinsCollected = 500,
				OwnedCosmetics = { Crown = true },
				ChestCooldowns = { c1 = 123 },
				EquippedCosmetic = "Crown",
				FutureField = { x = 1 },
			})
			expect(merged.Coins).to.equal(99)
			expect(merged.TotalCoinsCollected).to.equal(500)
			expect(merged.OwnedCosmetics.Crown).to.equal(true)
			expect(merged.ChestCooldowns.c1).to.equal(123)
			expect(merged.EquippedCosmetic).to.equal("Crown")
			expect(merged.FutureField.x).to.equal(1)
		end)

		it("does not mutate its input and returns an independent copy", function()
			local input = { Version = 1, Upgrades = { Speed = 1 } }
			local merged = DataSchema.Merge(input)
			expect(input.Coins).to.equal(nil)
			expect(input.Upgrades.Jump).to.equal(nil)
			merged.Upgrades.Speed = 5
			expect(input.Upgrades.Speed).to.equal(1)
		end)

		it("does not invent EquippedCosmetic", function()
			expect(DataSchema.Merge({ Version = 1 }).EquippedCosmetic).to.equal(nil)
		end)
	end)

	describe("Migrate", function()
		it("is a no-op copy at the current version", function()
			local input = DataSchema.Defaults()
			local out, err = DataSchema.Migrate(input)
			expect(err).to.equal(nil)
			expect(deepEqual(out, input)).to.equal(true)
			expect(out).never.to.equal(input)
		end)

		it("stub v1 -> v2 adds Settings, bumps Version, leaves input untouched", function()
			local v1 = DataSchema.Defaults()
			v1.Coins = 77
			local v2, err = DataSchema.Migrate(v1, 2)
			expect(err).to.equal(nil)
			expect(v2.Version).to.equal(2)
			expect(v2.Settings.MusicEnabled).to.equal(true)
			expect(v2.Coins).to.equal(77)
			expect(v1.Version).to.equal(1)
			expect(v1.Settings).to.equal(nil)
		end)

		it("treats a missing Version as 1", function()
			local out = DataSchema.Migrate({ Coins = 3 }, 2)
			expect(out.Version).to.equal(2)
		end)

		it("refuses data from a newer version", function()
			local out, err = DataSchema.Migrate({ Version = 3 })
			expect(out).to.equal(nil)
			expect(err).to.equal("FUTURE_VERSION")
		end)

		it("reports missing, throwing and mis-versioned migrations", function()
			local _, e1 = DataSchema.Migrate({ Version = 1 }, 2, {})
			expect(e1).to.equal("MISSING_MIGRATION")
			local _, e2 = DataSchema.Migrate({ Version = 1 }, 2, {
				[1] = function()
					error("x")
				end,
			})
			expect(e2).to.equal("MIGRATION_FAILED")
			local _, e3 = DataSchema.Migrate({ Version = 1 }, 2, {
				[1] = function(d)
					return d
				end,
			})
			expect(e3).to.equal("MIGRATION_BAD_VERSION")
		end)

		it("rejects non-tables and bad versions", function()
			expect(select(2, DataSchema.Migrate(nil))).to.equal("NOT_A_TABLE")
			expect(select(2, DataSchema.Migrate({ Version = "1" }))).to.equal("BAD_VERSION")
			expect(select(2, DataSchema.Migrate({ Version = 1.5 }))).to.equal("BAD_VERSION")
		end)
	end)

	describe("Mutate (Update rollback)", function()
		it("applies a successful mutation", function()
			local data = DataSchema.Defaults()
			local ok = DataSchema.Mutate(data, function(d)
				d.Coins += 10
			end, LIMITS)
			expect(ok).to.equal(true)
			expect(data.Coins).to.equal(10)
		end)

		it("rolls back a THROWING fn, including partial writes, keeping table identity", function()
			local data = DataSchema.Defaults()
			data.Coins = 50
			data.OwnedCosmetics.Crown = true
			local before = DataSchema.DeepCopy(data)
			local reference = data

			local ok, err = DataSchema.Mutate(data, function(d)
				d.Coins = 9999
				d.Upgrades.Speed = 3
				d.OwnedCosmetics.Crown = nil
				d.NewJunk = true
				error("kaboom")
			end, LIMITS)

			expect(ok).to.equal(false)
			expect(string.find(err, "kaboom", 1, true) ~= nil).to.equal(true)
			expect(data).to.equal(reference)
			expect(deepEqual(data, before)).to.equal(true)
		end)

		it("rolls back a fn that leaves invalid data", function()
			local data = DataSchema.Defaults()
			data.Coins = 5
			local before = DataSchema.DeepCopy(data)
			local ok = DataSchema.Mutate(data, function(d)
				d.Coins = -100
			end, LIMITS)
			expect(ok).to.equal(false)
			expect(deepEqual(data, before)).to.equal(true)
		end)

		it("rolls back an upgrade level beyond the injected limit", function()
			local data = DataSchema.Defaults()
			local before = DataSchema.DeepCopy(data)
			local ok = DataSchema.Mutate(data, function(d)
				d.Upgrades.Speed = 6
			end, LIMITS)
			expect(ok).to.equal(false)
			expect(deepEqual(data, before)).to.equal(true)
		end)
	end)
end
