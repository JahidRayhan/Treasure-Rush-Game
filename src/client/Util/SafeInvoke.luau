--!strict
-- Every RemoteFunction call from the client goes through here: pcall + timeout, and the
-- reply is normalised so callers can only see ok == true when the server said exactly that.
export type Response = {
	ok: boolean,
	error: string?,
	data: { [string]: any }?,
}

local TIMEOUT_SENTINEL = {}

local SafeInvoke = {}

-- Returns (callSucceeded, resultOrSentinel). Never throws, never hangs longer than timeoutSeconds.
local function run(remote: RemoteFunction, timeoutSeconds: number, args: any): (boolean, any)
	local caller = coroutine.running()
	local finished = false
	local waiting = false
	local callOk = false
	local callResult: any = nil

	local function finish(ok: boolean, result: any)
		if finished then
			return
		end
		finished = true
		callOk = ok
		callResult = result
		if waiting then
			task.spawn(caller)
		end
	end

	task.spawn(function()
		local ok, result = pcall(function()
			return remote:InvokeServer(table.unpack(args, 1, args.n))
		end)
		finish(ok, result)
	end)

	local timeoutThread = task.delay(timeoutSeconds, function()
		finish(false, TIMEOUT_SENTINEL)
	end)

	if not finished then
		waiting = true
		coroutine.yield()
	end
	pcall(task.cancel, timeoutThread)
	return callOk, callResult
end

local function failure(callResult: any): Response
	local code = if callResult == TIMEOUT_SENTINEL then "TIMEOUT" else "CLIENT_ERROR"
	return { ok = false, error = code, data = nil }
end

-- For remotes whose reply carries `ok: boolean` (all except GetLeaderboard).
function SafeInvoke.Call(remote: RemoteFunction, timeoutSeconds: number, ...: any): Response
	local callOk, callResult = run(remote, timeoutSeconds, table.pack(...))
	if not callOk or type(callResult) ~= "table" then
		return failure(callResult)
	end
	local ok = callResult.ok == true
	local errorCode: string? = nil
	if type(callResult.error) == "string" then
		errorCode = callResult.error
	elseif not ok then
		errorCode = "INTERNAL"
	end
	return { ok = ok, error = errorCode, data = callResult }
end

-- For GetLeaderboard (contract v1.2): no `ok` field; success means `error` is absent.
function SafeInvoke.CallWithoutOk(
	remote: RemoteFunction,
	timeoutSeconds: number,
	...: any
): Response
	local callOk, callResult = run(remote, timeoutSeconds, table.pack(...))
	if not callOk or type(callResult) ~= "table" then
		return failure(callResult)
	end
	if type(callResult.error) == "string" then
		return { ok = false, error = callResult.error, data = callResult }
	end
	return { ok = true, error = nil, data = callResult }
end

return SafeInvoke
