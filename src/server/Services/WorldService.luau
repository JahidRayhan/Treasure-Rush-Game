--!strict
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local GameConfig = require(Shared.Config.GameConfig)
local Validators = require(script.Parent.Parent.Security.Validators)
local PlayerDataService = require(script.Parent.PlayerDataService)

local KILL_DEBOUNCE: number = GameConfig.KILLBRICK_DEBOUNCE_SECONDS
local CHECKPOINT_TOUCH_SLACK = 15 -- studs beyond the part's half-diagonal
local GATE_GROUP = "IslandGate"
local UNLOCKED_GROUP = "IslandUnlocked"

type CheckpointEntry = { part: BasePart, order: number, requiresIsland2: boolean }
type PlatformEntry = { origin: CFrame, axis: Vector3, distance: number, speed: number }

local WorldService = {}

local checkpoints: { [BasePart]: CheckpointEntry } = {}
local playerCheckpoint: { [Player]: CheckpointEntry } = {}
local lastKill: { [Player]: number } = {}
local platforms: { [BasePart]: PlatformEntry } = {}
local unlockedPlayers: { [Player]: boolean } = {}
local firstSeenUnlocked: { [Player]: boolean } = {} -- state when the player's data was first seen
local notifyRemote: RemoteEvent
local characterConns: { [Player]: RBXScriptConnection } = {}
local trackedConns: { [Instance]: { RBXScriptConnection } } = {}

-- Read-only check. Get is valid while a session is Loaded or Closing (addendum 1.2 #3).
local function isIsland2Unlocked(player: Player): boolean
	local data = PlayerDataService.Get(player)
	return data ~= nil and data.TotalCoinsCollected >= GameConfig.ISLAND_2_UNLOCK_COINS
end

local function playerFromHit(hit: Instance): (Player?, Humanoid?)
	local model = hit:FindFirstAncestorOfClass("Model")
	if model == nil then
		return nil, nil
	end
	local player = Players:GetPlayerFromCharacter(model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if player == nil or humanoid == nil or humanoid.Health <= 0 then
		return nil, nil
	end
	return player, humanoid
end

local function track(instance: Instance, conn: RBXScriptConnection)
	local list = trackedConns[instance]
	if list == nil then
		list = {}
		trackedConns[instance] = list
	end
	table.insert(list :: { RBXScriptConnection }, conn)
end

local function untrack(instance: Instance)
	local list = trackedConns[instance]
	if list ~= nil then
		for _, c in ipairs(list) do
			c:Disconnect()
		end
		trackedConns[instance] = nil
	end
end

local function bindTag(tag: string, onAdded: (Instance) -> (), onRemoved: (Instance) -> ())
	for _, inst in ipairs(CollectionService:GetTagged(tag)) do
		onAdded(inst)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(onAdded)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(onRemoved)
end

----------------------------------------------------------------- Checkpoints
local function addCheckpoint(instance: Instance)
	if not instance:IsA("BasePart") then
		warn(
			("[WorldService] Checkpoint %s is not a BasePart; skipped"):format(
				instance:GetFullName()
			)
		)
		return
	end
	local order = instance:GetAttribute("Order")
	if not Validators.IsFiniteNumber(order) then
		warn(
			("[WorldService] Checkpoint %s has invalid Order; skipped"):format(
				instance:GetFullName()
			)
		)
		return
	end
	local entry: CheckpointEntry = {
		part = instance,
		order = order :: number,
		requiresIsland2 = instance:GetAttribute("RequiresIsland2") == true,
	}
	checkpoints[instance] = entry
	track(
		instance,
		instance.Touched:Connect(function(hit)
			local player = playerFromHit(hit)
			if player == nil or not PlayerDataService.IsLoaded(player) then
				return
			end
			-- touch must be physically plausible
			local root = Validators.GetCharacterRoot(player)
			if root == nil then
				return
			end
			local maxDist = instance.Size.Magnitude / 2 + CHECKPOINT_TOUCH_SLACK
			if Validators.DistanceBetween(root.Position, instance.Position) > maxDist then
				return
			end
			if entry.requiresIsland2 and not isIsland2Unlocked(player) then
				return
			end
			local current = playerCheckpoint[player]
			if current ~= nil and current.order >= entry.order then
				return
			end
			playerCheckpoint[player] = entry
		end)
	)
end

local function removeCheckpoint(instance: Instance)
	untrack(instance)
	if instance:IsA("BasePart") then
		checkpoints[instance] = nil
	end
end

local function respawnAtCheckpoint(player: Player, character: Model)
	local cp = playerCheckpoint[player]
	if cp == nil or cp.part.Parent == nil then
		return
	end
	if cp.requiresIsland2 and not isIsland2Unlocked(player) then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if root == nil or character.Parent == nil then
		return
	end
	character:PivotTo(cp.part.CFrame * CFrame.new(0, cp.part.Size.Y / 2 + 3, 0))
end

----------------------------------------------------------------- Kill bricks
local function addKillBrick(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	track(
		instance,
		instance.Touched:Connect(function(hit)
			local player, humanoid = playerFromHit(hit)
			if player == nil or humanoid == nil then
				return
			end
			local now = os.clock()
			if now - (lastKill[player] or -math.huge) < KILL_DEBOUNCE then
				return
			end
			lastKill[player] = now
			humanoid.Health = 0 -- Deaths is counted once, in the Humanoid.Died hook below
		end)
	)
end

----------------------------------------------------------------- Moving platforms
local AXES: { [string]: Vector3 } = { X = Vector3.xAxis, Y = Vector3.yAxis, Z = Vector3.zAxis }

local function addPlatform(instance: Instance)
	if not instance:IsA("BasePart") then
		warn(
			("[WorldService] MovingPlatform %s is not a BasePart; skipped"):format(
				instance:GetFullName()
			)
		)
		return
	end
	local distance = instance:GetAttribute("Distance")
	local speed = instance:GetAttribute("Speed")
	local axisName = instance:GetAttribute("Axis")
	if
		not Validators.IsFiniteNumber(distance)
		or not Validators.IsFiniteNumber(speed)
		or (distance :: number) <= 0
		or (speed :: number) <= 0
		or type(axisName) ~= "string"
		or AXES[axisName] == nil
	then
		warn(
			("[WorldService] MovingPlatform %s has invalid Distance/Speed/Axis; skipped"):format(
				instance:GetFullName()
			)
		)
		return
	end
	instance.Anchored = true
	platforms[instance] = {
		origin = instance.CFrame,
		axis = AXES[axisName],
		distance = distance :: number,
		speed = speed :: number,
	}
end

local function removePlatform(instance: Instance)
	if instance:IsA("BasePart") then
		platforms[instance] = nil
	end
end

local function stepPlatforms()
	local t = workspace:GetServerTimeNow()
	for part, p in pairs(platforms) do
		local period = p.distance * 2
		local phase = (t * p.speed) % period
		local offset = if phase < p.distance then phase else period - phase
		part.CFrame = p.origin + p.axis * offset
	end
end

----------------------------------------------------------------- Island gate (per-player collision group)
local function ensureGroup(name: string)
	if not PhysicsService:IsCollisionGroupRegistered(name) then
		PhysicsService:RegisterCollisionGroup(name)
	end
end

local function setCharacterGroup(character: Model, group: string)
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("BasePart") then
			d.CollisionGroup = group
		end
	end
end

local function applyGateGroup(player: Player, character: Model)
	local group = if unlockedPlayers[player] then UNLOCKED_GROUP else "Default"
	setCharacterGroup(character, group)
	local old = characterConns[player]
	if old ~= nil then
		old:Disconnect()
	end
	-- accessories / tools added later inherit the player's current group
	characterConns[player] = character.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then
			d.CollisionGroup = if unlockedPlayers[player] then UNLOCKED_GROUP else "Default"
		end
	end)
end

-- Gate parts must be solid, anchored and CanCollide (addendum 1.3 #5); only this module sets groups.
local function markGatePart(part: BasePart)
	part.CollisionGroup = GATE_GROUP
	if not part.Anchored or not part.CanCollide then
		warn(
			("[WorldService] IslandGate part %s must be Anchored and CanCollide"):format(
				part:GetFullName()
			)
		)
	end
end

local function addGate(instance: Instance)
	local count = 0
	if instance:IsA("BasePart") then
		markGatePart(instance)
		count += 1
	end
	for _, d in ipairs(instance:GetDescendants()) do
		if d:IsA("BasePart") then
			markGatePart(d)
			count += 1
		end
	end
	if count == 0 then
		warn(("[WorldService] IslandGate %s contains no BaseParts"):format(instance:GetFullName()))
	end
end

-- Called when data loads and once per second. The first time a player is seen at or above the
-- threshold they get the unlocked collision group. The notification fires ONLY if they were
-- below the threshold when first seen, i.e. the state flipped during this session (not on join).
local function refreshUnlock(player: Player)
	if unlockedPlayers[player] or player.Parent == nil then
		return
	end
	local data = PlayerDataService.Get(player)
	if data == nil then
		return
	end
	local unlocked = data.TotalCoinsCollected >= GameConfig.ISLAND_2_UNLOCK_COINS
	if firstSeenUnlocked[player] == nil then
		firstSeenUnlocked[player] = unlocked
	end
	if not unlocked then
		return
	end
	unlockedPlayers[player] = true
	local character = player.Character
	if character ~= nil then
		setCharacterGroup(character, UNLOCKED_GROUP)
	end
	if firstSeenUnlocked[player] == false then
		local payload: Types.NotifyPayload = { kind = "success", message = "Island 2 unlocked!" }
		notifyRemote:FireClient(player, payload)
	end
end

----------------------------------------------------------------- Characters
local function onCharacterAdded(player: Player, character: Model)
	applyGateGroup(player, character)
	task.spawn(function()
		respawnAtCheckpoint(player, character)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid ~= nil and humanoid:IsA("Humanoid") then
			humanoid.Died:Once(function()
				PlayerDataService.Update(player, function(data: Types.PlayerData)
					data.Stats.Deaths += 1
				end)
			end)
		end
	end)
end

local function hookPlayer(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character ~= nil then
		onCharacterAdded(player, player.Character)
	end
end

function WorldService:Init()
	ensureGroup(GATE_GROUP)
	ensureGroup(UNLOCKED_GROUP)
	PhysicsService:CollisionGroupSetCollidable(UNLOCKED_GROUP, GATE_GROUP, false)
	notifyRemote = Net.Event("Notify")
end

function WorldService:Start()
	Players.PlayerAdded:Connect(hookPlayer)
	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		playerCheckpoint[player] = nil
		lastKill[player] = nil
		unlockedPlayers[player] = nil
		firstSeenUnlocked[player] = nil
		local c = characterConns[player]
		if c ~= nil then
			c:Disconnect()
			characterConns[player] = nil
		end
	end)

	bindTag("Checkpoint", addCheckpoint, removeCheckpoint)
	bindTag("KillBrick", addKillBrick, untrack)
	bindTag("MovingPlatform", addPlatform, removePlatform)
	bindTag("IslandGate", addGate, function() end)

	RunService.Heartbeat:Connect(stepPlatforms)

	-- Server-side unlock detection. TotalCoinsCollected never decreases, so one-way.
	-- All income (coins, chests, daily reward) counts toward it (addendum 1.3 #6).
	PlayerDataService.Loaded:Connect(function(player: Player)
		refreshUnlock(player)
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in ipairs(Players:GetPlayers()) do
				refreshUnlock(player)
			end
		end
	end)
end

return WorldService
