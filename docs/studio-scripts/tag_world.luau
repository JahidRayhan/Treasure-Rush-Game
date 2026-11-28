-- Treasure Rush: tag selected objects. Idempotent (existing ids/orders kept unless OVERWRITE).
-- Contract v1.3: Chests and Checkpoints on Island 2 get RequiresIsland2 = true.
-- IslandGate parts are made solid + anchored; this script NEVER sets CollisionGroup (server owns it).
-- CONFIG ------------------------------------------------------------
local MODE = "Chest"         -- "Chest" | "Checkpoint" | "KillBrick" | "MovingPlatform" | "IslandGate"
local TIER = 1               -- Chest
local START_ORDER = 1        -- Checkpoint: first selected (by Name) gets this (unique across the WHOLE world)
local DISTANCE = 16          -- MovingPlatform
local SPEED = 8
local AXIS = "X"             -- "X" | "Y" | "Z"
local REQUIRES_ISLAND2 = nil -- Chest/Checkpoint: nil = auto (true when Z < ISLAND2_MAX_Z) | true | false
local ISLAND2_MAX_Z = -140   -- Island 2 starts north of this Z (bridge ends at -138)
local OVERWRITE = false      -- true = replace existing attribute values
-- END CONFIG --------------------------------------------------------

local CS = game:GetService("CollectionService")
local Selection = game:GetService("Selection")
local CHS = game:GetService("ChangeHistoryService")
CHS:SetWaypoint("Before tag " .. MODE)

local sel = Selection:Get()
table.sort(sel, function(a, b)
	return a.Name < b.Name
end)

local tagged, skipped, island2 = 0, 0, 0

local function setAttr(inst, name, value)
	if OVERWRITE or inst:GetAttribute(name) == nil then
		inst:SetAttribute(name, value)
	end
end

local function applyIsland2(inst, z)
	local want = REQUIRES_ISLAND2
	if want == nil then
		want = z < ISLAND2_MAX_Z
	end
	if want then
		inst:SetAttribute("RequiresIsland2", true)
		island2 += 1
	elseif OVERWRITE then
		inst:SetAttribute("RequiresIsland2", nil)
	end
end

-- ChestService (and ChestController) require Model.PrimaryPart; chests without one are skipped.
local function ensurePrimaryPart(model)
	if model.PrimaryPart ~= nil then
		return
	end
	local body = model:FindFirstChild("TR_Chest_Body", true)
	if body == nil or not body:IsA("BasePart") then
		body = model:FindFirstChildWhichIsA("BasePart", true)
	end
	if body ~= nil then
		model.PrimaryPart = body
	else
		warn("[Tag] chest has no BasePart to use as PrimaryPart: " .. model:GetFullName())
	end
end

local function anchorAll(inst)
	if inst:IsA("BasePart") then
		inst.Anchored = true
	end
	for _, d in inst:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
end

if MODE == "Chest" then
	assert(TIER >= 1 and TIER <= 3 and TIER % 1 == 0, "TIER must be 1, 2 or 3")
	local used = {}
	for _, c in CS:GetTagged("Chest") do
		local id = c:GetAttribute("ChestId")
		if typeof(id) == "string" then
			used[id] = true
		end
	end
	local n = 1
	local function nextId()
		while true do
			local id = string.format("CH_%02d", n)
			n += 1
			if not used[id] then
				used[id] = true
				return id
			end
		end
	end
	for _, inst in sel do
		if inst:IsA("Model") then
			CS:AddTag(inst, "Chest")
			if typeof(inst:GetAttribute("ChestId")) ~= "string" then
				inst:SetAttribute("ChestId", nextId())
			end
			setAttr(inst, "Tier", TIER)
			applyIsland2(inst, inst:GetPivot().Position.Z)
			ensurePrimaryPart(inst)
			inst.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
			anchorAll(inst)
			tagged += 1
		else
			warn("[Tag] skipped (Chest must be a Model; select the part and press Ctrl+G): " .. inst:GetFullName())
			skipped += 1
		end
	end
elseif MODE == "Checkpoint" then
	for i, inst in sel do
		if inst:IsA("BasePart") then
			CS:AddTag(inst, "Checkpoint")
			setAttr(inst, "Order", START_ORDER + i - 1)
			applyIsland2(inst, inst.Position.Z)
			inst.Anchored = true
			inst.CanTouch = true
			tagged += 1
		else
			warn("[Tag] skipped (Checkpoint must be a Part): " .. inst:GetFullName())
			skipped += 1
		end
	end
elseif MODE == "KillBrick" then
	for _, inst in sel do
		if inst:IsA("BasePart") then
			CS:AddTag(inst, "KillBrick")
			inst.Anchored = true
			inst.CanTouch = true
			tagged += 1
		else
			warn("[Tag] skipped (KillBrick must be a Part): " .. inst:GetFullName())
			skipped += 1
		end
	end
elseif MODE == "MovingPlatform" then
	assert(AXIS == "X" or AXIS == "Y" or AXIS == "Z", "AXIS must be X, Y or Z")
	for _, inst in sel do
		if inst:IsA("BasePart") then
			CS:AddTag(inst, "MovingPlatform")
			setAttr(inst, "Distance", DISTANCE)
			setAttr(inst, "Speed", SPEED)
			setAttr(inst, "Axis", AXIS)
			inst.Anchored = true
			tagged += 1
		else
			warn("[Tag] skipped (MovingPlatform must be a Part): " .. inst:GetFullName())
			skipped += 1
		end
	end
elseif MODE == "IslandGate" then
	-- Contract v1.3 #5: gate parts must be solid, anchored, CanCollide = true.
	-- The SERVER applies the "IslandGate" collision group at runtime. Do NOT set CollisionGroup here.
	local function solidify(p: BasePart)
		p.Anchored = true
		p.CanCollide = true
		if p.CollisionGroup ~= "Default" then
			warn("[Tag] " .. p:GetFullName() .. " has CollisionGroup '" .. p.CollisionGroup
				.. "'. Reset it to Default; only the server may set gate collision groups.")
		end
	end
	for _, inst in sel do
		if inst:IsA("BasePart") or inst:IsA("Model") then
			CS:AddTag(inst, "IslandGate")
			if inst:IsA("BasePart") then
				solidify(inst)
			end
			for _, d in inst:GetDescendants() do
				if d:IsA("BasePart") then
					solidify(d)
				end
			end
			if inst:IsA("Model") then
				inst.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
			end
			tagged += 1
		else
			skipped += 1
		end
	end
else
	error("Unknown MODE: " .. tostring(MODE))
end

CHS:SetWaypoint("After tag " .. MODE)
print(string.format("[Tag] %s: tagged %d, skipped %d, RequiresIsland2 on %d. World now has %d '%s'-tagged instances.",
	MODE, tagged, skipped, island2, #CS:GetTagged(MODE), MODE))
