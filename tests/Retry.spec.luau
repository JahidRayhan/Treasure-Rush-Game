--!nonstrict
local Harness = require("./harness")
local Retry = require("../src/shared/Util/Retry")

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	-- Fully injected: no task.wait, no real clock, no warn. The clock is frozen at 0,
	-- so only the planned delays count against a deadline.
	local function options(extra)
		local delays = {}
		local logs = {}
		local opts = {
			Attempts = 5,
			BaseBackoff = 1,
			Wait = function(seconds)
				table.insert(delays, seconds)
				return seconds
			end,
			Clock = function()
				return 0
			end,
			Log = function(message)
				table.insert(logs, message)
			end,
		}
		for k, v in extra or {} do
			opts[k] = v
		end
		return opts, delays, logs
	end

	describe("Retry.Run", function()
		it("returns immediately on success without waiting or logging", function()
			local opts, delays, logs = options()
			local ok, result = Retry.Run("t", function()
				return 42
			end, opts)
			expect(ok).to.equal(true)
			expect(result).to.equal(42)
			expect(#delays).to.equal(0)
			expect(#logs).to.equal(0)
		end)

		it("retries thrown errors and eventually succeeds without logging", function()
			local opts, delays, logs = options()
			local calls = 0
			local ok = Retry.Run("t", function()
				calls += 1
				if calls < 3 then
					error("boom")
				end
				return "fine"
			end, opts)
			expect(ok).to.equal(true)
			expect(calls).to.equal(3)
			expect(delays[1]).to.equal(1)
			expect(delays[2]).to.equal(2)
			expect(#logs).to.equal(0)
		end)

		it("gives up after Attempts with exponential delays 1,2,4,8", function()
			local opts, delays = options()
			local calls = 0
			local ok = Retry.Run("t", function()
				calls += 1
				error("always")
			end, opts)
			expect(ok).to.equal(false)
			expect(calls).to.equal(5)
			expect(#delays).to.equal(4)
			expect(delays[1]).to.equal(1)
			expect(delays[2]).to.equal(2)
			expect(delays[3]).to.equal(4)
			expect(delays[4]).to.equal(8)
		end)

		it("stops early instead of sleeping past the deadline", function()
			local opts, delays = options({ Deadline = 2.5 })
			local calls = 0
			local ok = Retry.Run("t", function()
				calls += 1
				error("always")
			end, opts)
			expect(ok).to.equal(false)
			expect(calls).to.equal(3) -- waits 1 and 2 fit; the next 4s sleep would pass the deadline
			expect(#delays).to.equal(2)
		end)

		it("logs the final failure exactly once, with label and error", function()
			local opts, _, logs = options()
			Retry.Run("my-label", function()
				error("always")
			end, opts)
			expect(#logs).to.equal(1)
			expect(string.find(logs[1], "my-label", 1, true) ~= nil).to.equal(true)
			expect(string.find(logs[1], "always", 1, true) ~= nil).to.equal(true)
		end)

		it("logs exactly once when a deadline cuts the retries short", function()
			local opts, _, logs = options({ Deadline = 2.5 })
			Retry.Run("t", function()
				error("always")
			end, opts)
			expect(#logs).to.equal(1)
		end)

		it("returns the last error value on failure", function()
			local opts = options()
			local ok, err = Retry.Run("t", function()
				error("last", 0)
			end, opts)
			expect(ok).to.equal(false)
			expect(err).to.equal("last")
		end)
	end)
end
