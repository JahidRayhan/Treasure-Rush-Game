--!strict

--[[
	Server bootstrap.
	1. Require every ModuleScript directly under Services.
	2. Init all (synchronous; Init must not yield or call other services).
	3. Start all (each in its own thread so a yielding Start cannot block the others).
	Every step is wrapped in xpcall; a bad module is logged by name and skipped.
]]

local LOG_PREFIX = "[TreasureRush/Server]"

type Entry = {
	name: string,
	module: any,
	initialized: boolean,
}

local function traceHandler(err: any): string
	return debug.traceback(tostring(err), 2)
end

local function isLifecycle(value: any): boolean
	return type(value) == "table"
		and type(value.Init) == "function"
		and type(value.Start) == "function"
end

local function loadModules(folderName: string): { Entry }
	local entries: { Entry } = {}

	local folder = script:FindFirstChild(folderName)
	if folder == nil then
		warn(`{LOG_PREFIX} folder "{folderName}" not found, nothing to load`)
		return entries
	end

	local children = folder:GetChildren()
	table.sort(children, function(a: Instance, b: Instance): boolean
		return a.Name < b.Name
	end)

	for _, child in children do
		if not child:IsA("ModuleScript") then
			continue
		end

		local requireOk, result = xpcall(require, traceHandler, child)
		if not requireOk then
			warn(`{LOG_PREFIX} require failed for {child.Name}:\n{result}`)
		elseif not isLifecycle(result) then
			warn(`{LOG_PREFIX} {child.Name} skipped: must return a table with Init and Start`)
		else
			table.insert(entries, { name = child.Name, module = result, initialized = false })
		end
	end

	return entries
end

local function logSummary(phase: string, okNames: { string }, failedNames: { string })
	local message = `{LOG_PREFIX} {phase}: {#okNames} ok, {#failedNames} failed`
	if #okNames > 0 then
		message ..= ` | ok: {table.concat(okNames, ", ")}`
	end
	if #failedNames > 0 then
		warn(message .. ` | FAILED: {table.concat(failedNames, ", ")}`)
	else
		print(message)
	end
end

local function removeValue(list: { string }, value: string)
	local index = table.find(list, value)
	if index ~= nil then
		table.remove(list, index)
	end
end

local entries = loadModules("Services")

-- Phase 1: Init
local initOk: { string } = {}
local initFailed: { string } = {}
for _, entry in entries do
	local ok, err = xpcall(entry.module.Init, traceHandler, entry.module)
	if ok then
		entry.initialized = true
		table.insert(initOk, entry.name)
	else
		table.insert(initFailed, entry.name)
		warn(`{LOG_PREFIX} Init failed for {entry.name}:\n{err}`)
	end
end
logSummary("Init", initOk, initFailed)

-- Phase 2: Start (only modules whose Init succeeded)
local startOk: { string } = {}
local startFailed: { string } = {}
local startPending: { string } = {}
for _, entry in entries do
	if entry.initialized then
		table.insert(startPending, entry.name)
		task.spawn(function()
			local ok, err = xpcall(entry.module.Start, traceHandler, entry.module)
			removeValue(startPending, entry.name)
			if ok then
				table.insert(startOk, entry.name)
				print(`{LOG_PREFIX} Start finished for {entry.name}`)
			else
				table.insert(startFailed, entry.name)
				warn(`{LOG_PREFIX} Start failed for {entry.name}:\n{err}`)
			end
		end)
	end
end
logSummary("Start", startOk, startFailed)
if #startPending > 0 then
	print(`{LOG_PREFIX} Start still running (yielding): {table.concat(startPending, ", ")}`)
end
