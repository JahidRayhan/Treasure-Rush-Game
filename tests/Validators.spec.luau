--!strict

local Harness = require("./harness")
local Validators = require("../src/server/Security/Validators")

local NAN = math.huge - math.huge

local function makeCharacter(health: number?, hasRoot: boolean): any
	local root = {
		IsA = function(_self: any, className: string): boolean
			return className == "BasePart"
		end,
	}
	local humanoid = if health ~= nil then { Health = health } else nil
	return {
		FindFirstChildOfClass = function(_self: any, className: string): any
			if className == "Humanoid" then
				return humanoid
			end
			return nil
		end,
		FindFirstChild = function(_self: any, name: string): any
			if name == "HumanoidRootPart" and hasRoot then
				return root
			end
			return nil
		end,
		root = root,
	}
end

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("Validators", function()
		describe("IsString", function()
			it("accepts strings within bounds (inclusive)", function()
				expect(Validators.IsString("abc", 1, 3)).to.equal(true)
				expect(Validators.IsString("", 0, 3)).to.equal(true)
			end)

			it("rejects out-of-bounds and non-strings", function()
				expect(Validators.IsString("", 1, 3)).to.equal(false)
				expect(Validators.IsString("abcd", 1, 3)).to.equal(false)
				expect(Validators.IsString(5, 0, 10)).to.equal(false)
				expect(Validators.IsString(nil, 0, 10)).to.equal(false)
				expect(Validators.IsString({}, 0, 10)).to.equal(false)
			end)
		end)

		describe("IsFiniteNumber", function()
			it("accepts ordinary numbers", function()
				expect(Validators.IsFiniteNumber(0)).to.equal(true)
				expect(Validators.IsFiniteNumber(-12.5)).to.equal(true)
			end)

			it("rejects NaN, infinities and non-numbers", function()
				expect(Validators.IsFiniteNumber(NAN)).to.equal(false)
				expect(Validators.IsFiniteNumber(math.huge)).to.equal(false)
				expect(Validators.IsFiniteNumber(-math.huge)).to.equal(false)
				expect(Validators.IsFiniteNumber("5")).to.equal(false)
				expect(Validators.IsFiniteNumber(nil)).to.equal(false)
			end)
		end)

		describe("IsIntegerInRange", function()
			it("accepts integers including both bounds", function()
				expect(Validators.IsIntegerInRange(0, 0, 5)).to.equal(true)
				expect(Validators.IsIntegerInRange(5, 0, 5)).to.equal(true)
				expect(Validators.IsIntegerInRange(3, 0, 5)).to.equal(true)
			end)

			it("rejects out of range, fractions, NaN, inf, non-numbers", function()
				expect(Validators.IsIntegerInRange(-1, 0, 5)).to.equal(false)
				expect(Validators.IsIntegerInRange(6, 0, 5)).to.equal(false)
				expect(Validators.IsIntegerInRange(2.5, 0, 5)).to.equal(false)
				expect(Validators.IsIntegerInRange(NAN, 0, 5)).to.equal(false)
				expect(Validators.IsIntegerInRange(math.huge, 0, math.huge)).to.equal(false)
				expect(Validators.IsIntegerInRange("2", 0, 5)).to.equal(false)
			end)
		end)

		describe("DistanceBetween", function()
			it("computes Euclidean distance", function()
				local a: any = { X = 0, Y = 0, Z = 0 }
				local b: any = { X = 3, Y = 4, Z = 0 }
				expect(Validators.DistanceBetween(a, b)).to.equal(5)
			end)

			it("is symmetric and zero for identical points", function()
				local a: any = { X = 1, Y = 2, Z = 3 }
				local b: any = { X = 4, Y = 6, Z = 3 }
				expect(Validators.DistanceBetween(a, b)).to.equal(Validators.DistanceBetween(b, a))
				expect(Validators.DistanceBetween(a, a)).to.equal(0)
			end)
		end)

		describe("GetCharacterRoot", function()
			it("returns nil when the player has no character", function()
				local player: any = { Character = nil }
				expect(Validators.GetCharacterRoot(player)).to.equal(nil)
			end)

			it("returns nil when the humanoid is missing or dead", function()
				local noHumanoid: any = { Character = makeCharacter(nil, true) }
				local dead: any = { Character = makeCharacter(0, true) }
				expect(Validators.GetCharacterRoot(noHumanoid)).to.equal(nil)
				expect(Validators.GetCharacterRoot(dead)).to.equal(nil)
			end)

			it("returns nil when HumanoidRootPart is missing", function()
				local player: any = { Character = makeCharacter(100, false) }
				expect(Validators.GetCharacterRoot(player)).to.equal(nil)
			end)

			it("returns the root part for a live character", function()
				local character = makeCharacter(100, true)
				local player: any = { Character = character }
				expect(Validators.GetCharacterRoot(player)).to.equal(character.root)
			end)
		end)
	end)
end
