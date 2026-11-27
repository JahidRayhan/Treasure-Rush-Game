--!strict
-- Retry.Run: runs fn inside pcall, retrying with exponential backoff.
-- Pure helper: wait, clock and log are injectable. Defaults (task.wait, os.clock, warn)
-- are resolved lazily inside Run, so nothing global is touched at load time.

export type Options = {
	Attempts: number,
	BaseBackoff: number,
	Deadline: number?, -- absolute clock() value; never sleep past it
	Wait: ((number) -> any)?,
	Clock: (() -> number)?,
	Log: ((string) -> ())?,
}

local Retry = {}

function Retry.Run(label: string, fn: () -> any, options: Options): (boolean, any)
	local wait = options.Wait or task.wait
	local clock = options.Clock or os.clock
	local log = options.Log or warn
	local lastError: any = nil

	for attempt = 1, options.Attempts do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastError = result
		if attempt < options.Attempts then
			local delay = options.BaseBackoff * 2 ^ (attempt - 1)
			if options.Deadline ~= nil and clock() + delay >= options.Deadline then
				break
			end
			wait(delay)
		end
	end

	log(string.format("[Retry:%s] giving up: %s", label, tostring(lastError)))
	return false, lastError
end

return Retry
