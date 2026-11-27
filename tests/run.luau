--!strict

--[[
	Headless test entry point:  lune run tests/run.luau
	Register new spec files in `specs` below. Each spec returns function(context).
]]

local process = require("@lune/process")

local Harness = require("./harness")

local specs: { { name: string, spec: (Harness.Context) -> () } } = {
	{ name = "RateLimiter", spec = require("./RateLimiter.spec") },
	{ name = "Validators", spec = require("./Validators.spec") },
	{ name = "Retry", spec = require("./Retry.spec") },
	{ name = "DataSchema", spec = require("./DataSchema.spec") },
	{ name = "StreakMath", spec = require("./StreakMath.spec") },
	{ name = "LockLogic", spec = require("./LockLogic.spec") },
	{ name = "ShopMath", spec = require("./ShopMath.spec") },
	{ name = "WeightedRoll", spec = require("./WeightedRoll.spec") },
	{ name = "CoinValidation", spec = require("./CoinValidation.spec") },
}

local context = Harness.new()
local summary = context.summary

for _, entry in specs do
	print(entry.name)
	local ok, err = pcall(entry.spec, context)
	if not ok then
		summary.failed += 1
		table.insert(summary.failures, entry.name .. " crashed: " .. tostring(err))
		print("  CRASH " .. tostring(err))
	end
end

print(string.format("\n%d passed, %d failed", summary.passed, summary.failed))
if summary.failed > 0 then
	for _, failure in summary.failures do
		print("  - " .. failure)
	end
	process.exit(1)
end
