--!strict
-- Pure weighted selection. The RNG is injected: () -> number in [0, 1).
-- No require() calls, no Roblox services (addendum 1.1 rule 7).

export type Entry = { weight: number, [string]: any }
export type RNG = () -> number

local WeightedRoll = {}

local function validWeight(w: any): boolean
	return type(w) == "number" and w == w and w > 0 and w < math.huge
end

function WeightedRoll.totalWeight(entries: { Entry }): number
	local total = 0
	for _, entry in ipairs(entries) do
		if validWeight(entry.weight) then
			total += entry.weight
		end
	end
	return total
end

-- Returns nil for an empty table or when no entry has a positive finite weight.
function WeightedRoll.roll(entries: { Entry }, rng: RNG): Entry?
	local total = WeightedRoll.totalWeight(entries)
	if total <= 0 then
		return nil
	end

	local r = rng()
	if type(r) ~= "number" or r ~= r or r < 0 then
		r = 0
	elseif r >= 1 then
		r = 1 - 2 ^ -53
	end

	local target = r * total
	local cumulative = 0
	local lastValid: Entry? = nil
	for _, entry in ipairs(entries) do
		if validWeight(entry.weight) then
			cumulative += entry.weight
			lastValid = entry
			if target < cumulative then
				return entry
			end
		end
	end
	return lastValid -- float-rounding safety net
end

return WeightedRoll
