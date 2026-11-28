--!strict
-- CosmeticService: attaches trails/hats based on the character attribute "EquippedCosmetic".
--
-- ShopService is the ONLY writer of that attribute (bare name, e.g. "RedTrail", or nil), on spawn
-- and after every equip/unequip. This service only reads it, so it needs no PlayerDataService,
-- Net or config. It reacts to the attribute changing, which covers equip, unequip and respawn.
--
-- Contract notes (addendum 1.3):
--  * #5: never sets CollisionGroup. WorldService assigns character parts (and parts added later,
--    such as accessories) to the right group. Cosmetic parts are CanCollide = false anyway.
--  * #8: never touches Humanoid WalkSpeed or JumpPower.

local Players = game:GetService("Players")

local ATTRIBUTE = "EquippedCosmetic"
local MARKER = "TRCosmetic" -- attribute put on everything this service creates
local WAIT_SECONDS = 10

local CosmeticService = {}

local watchers: { [Model]: { RBXScriptConnection } } = {}

local TRAILS: { [string]: { color: ColorSequence, light: number } } = {
	RedTrail = {
		color = ColorSequence.new(Color3.fromRGB(255, 60, 60), Color3.fromRGB(120, 0, 0)),
		light = 0.3,
	},
	GoldTrail = {
		color = ColorSequence.new(Color3.fromRGB(255, 220, 80), Color3.fromRGB(255, 160, 0)),
		light = 1,
	},
}

local GOLD = Color3.fromRGB(255, 200, 30)
local GOLD_LIGHT = Color3.fromRGB(255, 220, 90)
local BLACK = Color3.fromRGB(25, 25, 30)
local BLACK_LIGHT = Color3.fromRGB(35, 35, 42)
local WHITE = Color3.fromRGB(235, 235, 235)

local function mark(inst: Instance)
	inst:SetAttribute(MARKER, true)
end

local function normalize(value: unknown): string?
	if typeof(value) ~= "string" then
		return nil
	end
	local name = string.gsub(value, "^Cosmetic_", "") -- tolerated on read; nothing should write it
	if name == "" then
		return nil
	end
	return name
end

local function clear(character: Model)
	local doomed: { Instance } = {}
	for _, d in character:GetDescendants() do
		if d:GetAttribute(MARKER) == true then
			table.insert(doomed, d)
		end
	end
	for _, d in doomed do
		d:Destroy()
	end
end

local function makePart(size: Vector3, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = material
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

local function addPiece(handle: Part, accessory: Accessory, piece: Part, offset: Vector3)
	local weld = Instance.new("Weld")
	weld.Part0 = handle
	weld.Part1 = piece
	weld.C0 = CFrame.new(offset)
	weld.Parent = handle
	piece.Parent = accessory
end

local function buildHat(name: string): Accessory
	local accessory = Instance.new("Accessory")
	accessory.Name = name
	accessory.AccessoryType = Enum.AccessoryType.Hat
	local metal = Enum.Material.Metal
	local fabric = Enum.Material.Fabric
	local handle: Part
	if name == "Crown" then
		handle = makePart(Vector3.new(1.5, 0.45, 1.5), GOLD, metal)
		handle.Name = "Handle"
		handle.Parent = accessory
		for _, sx in { -0.55, 0.55 } do
			for _, sz in { -0.55, 0.55 } do
				local spike = makePart(Vector3.new(0.3, 0.45, 0.3), GOLD_LIGHT, metal)
				addPiece(handle, accessory, spike, Vector3.new(sx, 0.4, sz))
			end
		end
	else -- PirateHat
		handle = makePart(Vector3.new(2.4, 0.25, 2.4), BLACK, fabric)
		handle.Name = "Handle"
		handle.Parent = accessory
		local top = makePart(Vector3.new(1.7, 0.8, 1.7), BLACK_LIGHT, fabric)
		addPiece(handle, accessory, top, Vector3.new(0, 0.5, 0))
		local badge = makePart(Vector3.new(0.5, 0.5, 0.1), WHITE, Enum.Material.SmoothPlastic)
		addPiece(handle, accessory, badge, Vector3.new(0, 0.5, -0.86))
	end
	local att = Instance.new("Attachment")
	att.Name = "HatAttachment"
	att.Position = Vector3.new(0, -0.1, 0)
	att.Parent = handle
	mark(accessory)
	return accessory
end

local function attachTrail(root: BasePart, name: string)
	local style = TRAILS[name]
	local a0 = Instance.new("Attachment")
	a0.Name = "TRTrailTop"
	a0.Position = Vector3.new(0, 1, 0)
	local a1 = Instance.new("Attachment")
	a1.Name = "TRTrailBottom"
	a1.Position = Vector3.new(0, -2, 0)
	local trail = Instance.new("Trail")
	trail.Name = "TRTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Color = style.color
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Lifetime = 0.7
	trail.LightEmission = style.light
	trail.FaceCamera = true
	mark(a0)
	mark(a1)
	mark(trail)
	a0.Parent = root
	a1.Parent = root
	trail.Parent = root
end

-- Clears anything this service made, then builds whatever the attribute asks for. No yields.
local function apply(character: Model)
	clear(character)
	local name = normalize(character:GetAttribute(ATTRIBUTE))
	if name == nil then
		return
	end
	if TRAILS[name] ~= nil then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root ~= nil and root:IsA("BasePart") then
			attachTrail(root, name)
		end
	elseif name == "PirateHat" or name == "Crown" then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid ~= nil then
			humanoid:AddAccessory(buildHat(name))
		end
	end
end

-- The attribute can be set before the character has finished loading, so wait for the parts
-- the cosmetics attach to. apply() is idempotent, so overlapping calls are harmless.
local function applyWhenReady(character: Model)
	task.spawn(function()
		if character:WaitForChild("Humanoid", WAIT_SECONDS) == nil then
			return
		end
		if character:WaitForChild("HumanoidRootPart", WAIT_SECONDS) == nil then
			return
		end
		if character.Parent ~= nil then
			apply(character)
		end
	end)
end

local function disconnectWatchers(character: Model)
	local list = watchers[character]
	if list ~= nil then
		for _, c in list do
			c:Disconnect()
		end
		watchers[character] = nil
	end
end

local function onCharacter(character: Model)
	disconnectWatchers(character)
	watchers[character] = {
		character:GetAttributeChangedSignal(ATTRIBUTE):Connect(function()
			applyWhenReady(character)
		end),
		character.Destroying:Connect(function()
			disconnectWatchers(character)
		end),
	}
	applyWhenReady(character) -- covers an attribute that was already set when we connected
end

local function onPlayer(player: Player)
	player.CharacterAdded:Connect(onCharacter)
	if player.Character ~= nil then
		onCharacter(player.Character)
	end
end

function CosmeticService:Init(): ()
	table.clear(watchers)
end

function CosmeticService:Start(): ()
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player)
		local character = player.Character
		if character ~= nil then
			disconnectWatchers(character)
			clear(character)
		end
	end)
end

return CosmeticService
