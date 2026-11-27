--!nonstrict
local Harness = require("./harness")
local LockLogic = require("../src/shared/Util/LockLogic")

local NOW = 100000
local EXPIRY = 300
local ME = "token-me"

local function defaults()
	return { Coins = 0 }
end

local function decide(old)
	return LockLogic.Decide(old, ME, NOW, EXPIRY, "job-me", defaults)
end

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("LockLogic.Decide", function()
		it("no record: acquires with a brand-new default profile and our lock", function()
			local decision, record = decide(nil)
			expect(decision).to.equal("acquire")
			expect(record.Data.Coins).to.equal(0)
			expect(record.Lock.Token).to.equal(ME)
			expect(record.Lock.JobId).to.equal("job-me")
			expect(record.Lock.Time).to.equal(NOW)
		end)

		it("unlocked existing record: acquires and keeps Data", function()
			local old = { Data = { Coins = 42 } }
			local decision, record = decide(old)
			expect(decision).to.equal("acquire")
			expect(record.Data).to.equal(old.Data)
			expect(record.Data.Coins).to.equal(42)
			expect(record.Lock.Token).to.equal(ME)
		end)

		it("own token: re-acquires and refreshes the timestamp", function()
			local old =
				{ Data = { Coins = 7 }, Lock = { JobId = "job-me", Token = ME, Time = NOW - 10 } }
			local decision, record = decide(old)
			expect(decision).to.equal("acquire")
			expect(record.Data.Coins).to.equal(7)
			expect(record.Lock.Time).to.equal(NOW)
		end)

		it("foreign live lock: locked, no record to write", function()
			local old = {
				Data = { Coins = 5 },
				Lock = { JobId = "job-x", Token = "other", Time = NOW - 10 },
			}
			local decision, record = decide(old)
			expect(decision).to.equal("locked")
			expect(record).to.equal(nil)
		end)

		it(
			"foreign lock: one second before expiry is locked, exactly at expiry is acquirable",
			function()
				local almost = {
					Data = {},
					Lock = { JobId = "x", Token = "other", Time = NOW - (EXPIRY - 1) },
				}
				local atExpiry =
					{ Data = {}, Lock = { JobId = "x", Token = "other", Time = NOW - EXPIRY } }
				expect((decide(almost))).to.equal("locked")
				expect((decide(atExpiry))).to.equal("acquire")
			end
		)

		it("foreign expired lock: takes over, replaces the lock, preserves Data", function()
			local old = {
				Data = { Coins = 42 },
				Lock = { JobId = "job-x", Token = "other", Time = NOW - 1000 },
			}
			local decision, record = decide(old)
			expect(decision).to.equal("acquire")
			expect(record.Data.Coins).to.equal(42)
			expect(record.Lock.Token).to.equal(ME)
			expect(record.Lock.JobId).to.equal("job-me")
			expect(record.Lock.Time).to.equal(NOW)
		end)

		it("malformed records are corrupt: never acquired, never written", function()
			local inputs = {
				"junk",
				5,
				true,
				{},
				{ Lock = { Token = "t", Time = NOW } },
				{ Data = "not a table" },
			}
			for _, bad in inputs do
				local decision, record = decide(bad)
				expect(decision).to.equal("corrupt")
				expect(record).to.equal(nil)
			end
		end)

		it("malformed Lock field is treated as stale (cannot block a player forever)", function()
			local noTime = { Data = { Coins = 9 }, Lock = { Token = "other" } }
			local notTable = { Data = { Coins = 9 }, Lock = "oops" }
			for _, old in { noTime, notTable } do
				local decision, record = decide(old)
				expect(decision).to.equal("acquire")
				expect(record.Data.Coins).to.equal(9)
				expect(record.Lock.Token).to.equal(ME)
			end
		end)

		it("never mutates the old record", function()
			local lock = { JobId = "job-x", Token = "other", Time = NOW - 1000 }
			local old = { Data = { Coins = 1 }, Lock = lock }
			local _, record = decide(old)
			expect(old.Lock).to.equal(lock)
			expect(lock.Token).to.equal("other")
			expect(record).never.to.equal(old)
		end)
	end)
end
