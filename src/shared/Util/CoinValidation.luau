--!strict
-- Pure coin pickup check. Order: distance sanity -> range -> cooldown.
-- No require() calls, no Roblox services.

export type CooldownState = { now: number, availableAt: number? }
export type Reason = "OK" | "INVALID_DISTANCE" | "TOO_FAR" | "COOLDOWN"

local CoinValidation = {}

local function isFiniteNonNegative(n: any): boolean
	return type(n) == "number" and n == n and n >= 0 and n < math.huge
end

function CoinValidation.validate(distance: number, radius: number, cooldown: CooldownState): Reason
	if not isFiniteNonNegative(distance) or not isFiniteNonNegative(radius) then
		return "INVALID_DISTANCE"
	end
	if distance > radius then
		return "TOO_FAR"
	end
	local availableAt = cooldown.availableAt
	if availableAt ~= nil and cooldown.now < availableAt then
		return "COOLDOWN"
	end
	return "OK"
end

return CoinValidation
