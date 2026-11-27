--!strict

--[[
	Remote registry shared by client and server.

	Server: Net.Event / Net.Function create the instance under
	ReplicatedStorage.Remotes on first call (never twice) and return it.
	This never yields, so it is safe to call inside Init().

	Client: Net.Event / Net.Function WAIT for the instance. This YIELDS, so
	call them from Start() (or a task.spawn), never from Init().
	If the remote has not appeared after WAIT_TIMEOUT_SECONDS a single warning
	is logged for that name, then the call keeps waiting (the declared return
	type is a real remote, so we never return nil).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local REMOTES_FOLDER_NAME = "Remotes"
local WAIT_TIMEOUT_SECONDS = 10

local isServer = RunService:IsServer()

local remoteCache: { [string]: Instance } = {}
local warnedKeys: { [string]: boolean } = {}

local Net = {}

local function warnOnce(key: string, message: string)
	if warnedKeys[key] then
		return
	end
	warnedKeys[key] = true
	warn("[Net] " .. message)
end

local function assertValidName(name: string)
	if type(name) ~= "string" or name == "" then
		error("Net: remote name must be a non-empty string", 3)
	end
end

local function assertClass(instance: Instance, className: string, name: string)
	if instance.ClassName ~= className then
		error(
			`Net: remote "{name}" exists as {instance.ClassName} but {className} was requested`,
			3
		)
	end
end

local function getServerFolder(): Folder
	local existing = ReplicatedStorage:FindFirstChild(REMOTES_FOLDER_NAME)
	if existing ~= nil then
		if existing:IsA("Folder") then
			return existing
		end
		error("Net: ReplicatedStorage." .. REMOTES_FOLDER_NAME .. " must be a Folder", 3)
	end

	local folder = Instance.new("Folder")
	folder.Name = REMOTES_FOLDER_NAME
	folder.Parent = ReplicatedStorage
	return folder
end

local function createServerRemote(className: string, name: string, folder: Folder): Instance
	local remote: Instance
	if className == "RemoteEvent" then
		remote = Instance.new("RemoteEvent")
	else
		remote = Instance.new("RemoteFunction")
	end
	remote.Name = name
	remote.Parent = folder
	return remote
end

local function getRemote(className: string, name: string): Instance
	assertValidName(name)

	local cached = remoteCache[name]
	if cached ~= nil then
		assertClass(cached, className, name)
		return cached
	end

	local remote: Instance
	if isServer then
		local folder = getServerFolder()
		local existing = folder:FindFirstChild(name)
		if existing ~= nil then
			assertClass(existing, className, name)
			remote = existing
		else
			remote = createServerRemote(className, name, folder)
		end
	else
		local folder = ReplicatedStorage:WaitForChild(REMOTES_FOLDER_NAME, WAIT_TIMEOUT_SECONDS)
		if folder == nil then
			warnOnce(
				"folder",
				`ReplicatedStorage.{REMOTES_FOLDER_NAME} not found after {WAIT_TIMEOUT_SECONDS}s; still waiting`
			)
			folder = ReplicatedStorage:WaitForChild(REMOTES_FOLDER_NAME)
		end

		local found = folder:WaitForChild(name, WAIT_TIMEOUT_SECONDS)
		if found == nil then
			warnOnce(
				"remote:" .. name,
				`remote "{name}" not found after {WAIT_TIMEOUT_SECONDS}s; still waiting`
			)
			found = folder:WaitForChild(name)
		end
		assertClass(found, className, name)

		-- Another thread may have resolved the same name while we yielded.
		local raced = remoteCache[name]
		if raced ~= nil then
			return raced
		end
		remote = found
	end

	remoteCache[name] = remote
	return remote
end

function Net.Event(name: string): RemoteEvent
	return getRemote("RemoteEvent", name) :: RemoteEvent
end

function Net.Function(name: string): RemoteFunction
	return getRemote("RemoteFunction", name) :: RemoteFunction
end

return Net
