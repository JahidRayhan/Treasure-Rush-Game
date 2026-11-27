--!strict

--[[
	Minimal TestEZ-style harness (describe / it / beforeEach / expect) that runs
	under Lune with no Roblox dependency. Supported matchers:
		expect(v).to.equal(x)         expect(v).never.to.equal(x)
		expect(v).to.be.ok()          expect(v).never.to.be.ok()
		expect(fn).to.throw()         expect(fn).never.to.throw()
]]

export type Summary = {
	passed: number,
	failed: number,
	failures: { string },
}

export type Context = {
	describe: (name: string, body: () -> ()) -> (),
	it: (name: string, body: () -> ()) -> (),
	beforeEach: (hook: () -> ()) -> (),
	expect: (value: any) -> any,
	summary: Summary,
}

local Harness = {}

local function makeMatchers(value: any, negate: boolean): any
	local prefix = if negate then "not " else ""

	local function verify(passed: boolean, message: string)
		if passed == negate then
			error(message, 3)
		end
	end

	local be = {
		ok = function()
			local message = "expected " .. tostring(value) .. " to " .. prefix .. "be ok"
			verify(value ~= nil and value ~= false, message)
		end,
	}

	return {
		be = be,
		equal = function(expected: any)
			local got, want = tostring(value), tostring(expected)
			local message = "expected " .. got .. " to " .. prefix .. "equal " .. want
			verify(value == expected, message)
		end,
		throw = function()
			local ok = pcall(value)
			verify(not ok, "expected function to " .. prefix .. "throw")
		end,
	}
end

function Harness.expect(value: any): any
	return {
		to = makeMatchers(value, false),
		never = { to = makeMatchers(value, true) },
	}
end

function Harness.new(): Context
	local nameStack: { string } = {}
	local hookStack: { { () -> () } } = { {} }
	local summary: Summary = { passed = 0, failed = 0, failures = {} }

	local function describe(name: string, body: () -> ())
		table.insert(nameStack, name)
		table.insert(hookStack, {})
		body()
		table.remove(hookStack)
		table.remove(nameStack)
	end

	local function beforeEach(hook: () -> ())
		table.insert(hookStack[#hookStack], hook)
	end

	local function it(name: string, body: () -> ())
		local label = table.concat(nameStack, " > ")
		if label ~= "" then
			label ..= " > "
		end
		label ..= name

		local ok, err = pcall(function()
			for _, hooks in hookStack do
				for _, hook in hooks do
					hook()
				end
			end
			body()
		end)

		if ok then
			summary.passed += 1
			print("  PASS " .. label)
		else
			summary.failed += 1
			table.insert(summary.failures, label .. ": " .. tostring(err))
			print("  FAIL " .. label .. ": " .. tostring(err))
		end
	end

	return {
		describe = describe,
		it = it,
		beforeEach = beforeEach,
		expect = Harness.expect,
		summary = summary,
	}
end

return Harness
