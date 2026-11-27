--!strict
-- LockLogic: the pure decision inside PlayerDataService's lock-acquire transform.
-- No require(), no Roblox services, never mutates its input.
--
-- Record shape: { Data = table, Lock = { JobId: string, Token: string, Time: number }? }

export type Lock = { JobId: string, Token: string, Time: number }
export type Decision = "acquire" | "locked" | "corrupt"

local LockLogic = {}

-- Decide(old, token, now, expirySeconds) -> (decision, newRecord?)
--   old == nil              -> "acquire" with a brand-new record (the ONLY place a new profile
--                              is created; UpdateAsync passes nil only when no record exists)
--   old not a record        -> "corrupt" (caller must cancel and never write)
--   foreign, unexpired lock -> "locked"  (caller must cancel)
--   own, absent, expired,
--   or malformed lock       -> "acquire" with the same Data and our lock stamped on
--
-- The optional jobId / makeDefaults are used only to build a new record. newRecord is a new
-- table; old and old.Data are never modified.
function LockLogic.Decide(
	old: any,
	token: string,
	now: number,
	expirySeconds: number,
	jobId: string?,
	makeDefaults: (() -> any)?
): (Decision, any?)
	local newLock: Lock = { JobId = jobId or "", Token = token, Time = now }

	if old == nil then
		local data: any = if makeDefaults ~= nil then makeDefaults() else {}
		return "acquire", { Data = data, Lock = newLock }
	end

	if type(old) ~= "table" or type(old.Data) ~= "table" then
		return "corrupt", nil
	end

	local lock = old.Lock
	if
		type(lock) == "table"
		and type(lock.Time) == "number"
		and lock.Token ~= token
		and now - lock.Time < expirySeconds
	then
		return "locked", nil
	end
	-- A malformed Lock (not a table / no numeric Time) is treated as stale so a bad lock field
	-- can never block a player forever. Data is still preserved untouched.

	local record = table.clone(old)
	record.Lock = newLock
	return "acquire", record
end

return LockLogic
