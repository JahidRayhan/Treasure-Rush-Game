--!nonstrict
local Harness = require("./harness")
local WeightedRoll = require("../src/shared/Util/WeightedRoll")

local function constRng(v)
	return function()
		return v
	end
end

-- Seeded LCG (no Roblox `Random` under Lune). Returns [0, 1).
local function seeded(seed)
	local state = seed % 4294967296
	return function()
		state = (state * 1664525 + 1013904223) % 4294967296
		return state / 4294967296
	end
end

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("WeightedRoll.roll", function()
		it("returns nil for an empty table", function()
			expect(WeightedRoll.roll({}, constRng(0.5))).to.equal(nil)
		end)
		it("returns nil when every weight is zero or invalid", function()
			local entries =
				{ { weight = 0 }, { weight = -5 }, { weight = 0 / 0 }, { weight = math.huge } }
			expect(WeightedRoll.roll(entries, constRng(0.5))).to.equal(nil)
		end)
		it("never picks zero-weight entries", function()
			local entries = { { weight = 0, id = "zero" }, { weight = 1, id = "one" } }
			local rng = seeded(7)
			local zeroPicks = 0
			for _ = 1, 1000 do
				if WeightedRoll.roll(entries, rng).id == "zero" then
					zeroPicks += 1
				end
			end
			expect(zeroPicks).to.equal(0)
		end)
		it("maps rng values to entries deterministically", function()
			local entries = { { weight = 70, id = "a" }, { weight = 30, id = "b" } }
			expect(WeightedRoll.roll(entries, constRng(0)).id).to.equal("a")
			expect(WeightedRoll.roll(entries, constRng(0.6999)).id).to.equal("a")
			expect(WeightedRoll.roll(entries, constRng(0.7)).id).to.equal("b")
			expect(WeightedRoll.roll(entries, constRng(0.999999)).id).to.equal("b")
		end)
		it("clamps out-of-range and invalid rng output", function()
			local entries = { { weight = 1, id = "a" }, { weight = 1, id = "b" } }
			expect(WeightedRoll.roll(entries, constRng(1)).id).to.equal("b")
			expect(WeightedRoll.roll(entries, constRng(5)).id).to.equal("b")
			expect(WeightedRoll.roll(entries, constRng(-1)).id).to.equal("a")
			expect(WeightedRoll.roll(entries, constRng(0 / 0)).id).to.equal("a")
		end)
		it("matches the weights with a seeded RNG", function()
			local entries =
				{ { weight = 70, id = "a" }, { weight = 25, id = "b" }, { weight = 5, id = "c" } }
			local rng = seeded(12345)
			local counts = { a = 0, b = 0, c = 0 }
			local n = 100000
			for _ = 1, n do
				local e = WeightedRoll.roll(entries, rng)
				counts[e.id] += 1
			end
			expect(math.abs(counts.a / n - 0.70) < 0.01).to.equal(true)
			expect(math.abs(counts.b / n - 0.25) < 0.01).to.equal(true)
			expect(math.abs(counts.c / n - 0.05) < 0.01).to.equal(true)
		end)
		it("is reproducible for the same seed", function()
			local entries =
				{ { weight = 1, id = "a" }, { weight = 1, id = "b" }, { weight = 1, id = "c" } }
			local function run()
				local rng = seeded(99)
				local out = {}
				for i = 1, 50 do
					out[i] = WeightedRoll.roll(entries, rng).id
				end
				return table.concat(out)
			end
			expect(run()).to.equal(run())
		end)
	end)
end
