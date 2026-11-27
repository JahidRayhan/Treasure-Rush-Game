--!nonstrict
local Harness = require("./harness")
local CoinValidation = require("../src/shared/Util/CoinValidation")

local function state(now, availableAt)
	return { now = now, availableAt = availableAt }
end

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("CoinValidation.validate", function()
		it("OK when in range and no cooldown", function()
			expect(CoinValidation.validate(5, 14, state(100, nil))).to.equal("OK")
		end)
		it("OK exactly at the radius", function()
			expect(CoinValidation.validate(14, 14, state(100, nil))).to.equal("OK")
		end)
		it("TOO_FAR just beyond the radius", function()
			expect(CoinValidation.validate(14.001, 14, state(100, nil))).to.equal("TOO_FAR")
			expect(CoinValidation.validate(500, 14, state(100, nil))).to.equal("TOO_FAR")
		end)
		it("COOLDOWN while now < availableAt", function()
			expect(CoinValidation.validate(1, 14, state(100, 130))).to.equal("COOLDOWN")
			expect(CoinValidation.validate(1, 14, state(129, 130))).to.equal("COOLDOWN")
		end)
		it("OK once now >= availableAt", function()
			expect(CoinValidation.validate(1, 14, state(130, 130))).to.equal("OK")
			expect(CoinValidation.validate(1, 14, state(200, 130))).to.equal("OK")
		end)
		it("distance is checked before cooldown", function()
			expect(CoinValidation.validate(99, 14, state(100, 130))).to.equal("TOO_FAR")
		end)
		it("INVALID_DISTANCE for NaN, infinity, negative or non-numbers", function()
			expect(CoinValidation.validate(0 / 0, 14, state(1, nil))).to.equal("INVALID_DISTANCE")
			expect(CoinValidation.validate(math.huge, 14, state(1, nil))).to.equal(
				"INVALID_DISTANCE"
			)
			expect(CoinValidation.validate(-1, 14, state(1, nil))).to.equal("INVALID_DISTANCE")
			expect(CoinValidation.validate("5", 14, state(1, nil))).to.equal("INVALID_DISTANCE")
			expect(CoinValidation.validate(5, 0 / 0, state(1, nil))).to.equal("INVALID_DISTANCE")
			expect(CoinValidation.validate(5, -3, state(1, nil))).to.equal("INVALID_DISTANCE")
		end)
	end)
end
