--!strict

local Harness = require("./harness")
local RateLimiter = require("../src/server/Security/RateLimiter")

local function makePlayer(userId: number): any
	return { UserId = userId }
end

local function makeEnvironment()
	local state = { now = 0 }
	local handlers: { (any) -> () } = {}
	local disconnected = false

	local removingSignal = {
		Connect = function(_self: any, handler: (any) -> ())
			table.insert(handlers, handler)
			return {
				Disconnect = function()
					disconnected = true
				end,
			}
		end,
	}

	return {
		state = state,
		options = {
			clock = function(): number
				return state.now
			end,
			removingSignal = removingSignal,
		},
		fireRemoving = function(player: any)
			for _, handler in handlers do
				handler(player)
			end
		end,
		isDisconnected = function(): boolean
			return disconnected
		end,
	}
end

return function(context: Harness.Context)
	local describe, it, expect = context.describe, context.it, context.expect

	describe("RateLimiter", function()
		describe("within limit", function()
			it("allows exactly maxCalls calls in one window", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(3, 5, env.options)
				local player = makePlayer(1)
				expect(limiter:Check(player)).to.equal(true)
				expect(limiter:Check(player)).to.equal(true)
				expect(limiter:Check(player)).to.equal(true)
			end)
		end)

		describe("exceeding limit", function()
			it("rejects the call after maxCalls", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(3, 5, env.options)
				local player = makePlayer(1)
				for _ = 1, 3 do
					limiter:Check(player)
				end
				expect(limiter:Check(player)).to.equal(false)
				expect(limiter:Check(player)).to.equal(false)
			end)

			it("does not extend the lockout when spamming while limited", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(3, 5, env.options)
				local player = makePlayer(1)
				for _ = 1, 3 do
					limiter:Check(player)
				end
				for second = 1, 4 do
					env.state.now = second
					expect(limiter:Check(player)).to.equal(false)
				end
				env.state.now = 5
				expect(limiter:Check(player)).to.equal(true)
			end)
		end)

		describe("window reset", function()
			it("allows calls again once the window has elapsed", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(3, 5, env.options)
				local player = makePlayer(1)
				for _ = 1, 3 do
					limiter:Check(player)
				end
				env.state.now = 4.9
				expect(limiter:Check(player)).to.equal(false)
				env.state.now = 5
				expect(limiter:Check(player)).to.equal(true)
			end)

			it("slides: old calls expire individually", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(3, 5, env.options)
				local player = makePlayer(1)
				for _, at in { 0, 2, 4 } do
					env.state.now = at
					expect(limiter:Check(player)).to.equal(true)
				end
				env.state.now = 4.5
				expect(limiter:Check(player)).to.equal(false)
				env.state.now = 5
				expect(limiter:Check(player)).to.equal(true)
				env.state.now = 5.1
				expect(limiter:Check(player)).to.equal(false)
				env.state.now = 7
				expect(limiter:Check(player)).to.equal(true)
			end)
		end)

		describe("multiple players", function()
			it("isolates players from each other", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(2, 10, env.options)
				local alice = makePlayer(1)
				local bob = makePlayer(2)
				expect(limiter:Check(alice)).to.equal(true)
				expect(limiter:Check(alice)).to.equal(true)
				expect(limiter:Check(alice)).to.equal(false)
				expect(limiter:Check(bob)).to.equal(true)
				expect(limiter:Check(bob)).to.equal(true)
				expect(limiter:Check(bob)).to.equal(false)
			end)
		end)

		describe("cleanup on leave", function()
			it("drops player state when the removing signal fires", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(1, 60, env.options)
				local alice = makePlayer(1)
				local bob = makePlayer(2)
				limiter:Check(alice)
				limiter:Check(bob)
				expect(limiter:GetTrackedCount()).to.equal(2)

				env.fireRemoving(alice)
				expect(limiter:GetTrackedCount()).to.equal(1)

				-- A fresh Player object (rejoin) starts with a full quota.
				expect(limiter:Check(makePlayer(1))).to.equal(true)
			end)

			it("Destroy disconnects the signal and clears state", function()
				local env = makeEnvironment()
				local limiter = RateLimiter.new(1, 60, env.options)
				limiter:Check(makePlayer(1))
				limiter:Destroy()
				expect(env.isDisconnected()).to.equal(true)
				expect(limiter:GetTrackedCount()).to.equal(0)
			end)
		end)

		describe("constructor validation", function()
			it("rejects invalid maxCalls and perSeconds", function()
				local env = makeEnvironment()
				expect(function()
					RateLimiter.new(0, 5, env.options)
				end).to.throw()
				expect(function()
					RateLimiter.new(1.5, 5, env.options)
				end).to.throw()
				expect(function()
					RateLimiter.new(3, 0, env.options)
				end).to.throw()
				expect(function()
					RateLimiter.new(3, math.huge, env.options)
				end).to.throw()
			end)
		end)
	end)
end
