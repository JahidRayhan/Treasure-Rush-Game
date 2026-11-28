-- Treasure Rush: set up selected MeshParts (or MeshParts inside selected Models). Idempotent.
-- Does not touch CollisionGroup (server-owned for gate and character parts, contract v1.3).
-- CONFIG ------------------------------------------------------------
local FIDELITY = "Box"       -- "Box" (decor) | "Hull" (rocks, platforms) | "Default" | "Precise"
local ANCHORED = true
local CAN_COLLIDE = true     -- false for pure decor/coins
local CAN_TOUCH = false
local CAST_SHADOW = false    -- false for small decor
local TEXTURE_ID = ""        -- "rbxassetid://123456" (palette.png) or "" to leave unchanged
-- END CONFIG --------------------------------------------------------

local Selection = game:GetService("Selection")
local CHS = game:GetService("ChangeHistoryService")
local map = {
	Box = Enum.CollisionFidelity.Box,
	Hull = Enum.CollisionFidelity.Hull,
	Default = Enum.CollisionFidelity.Default,
	Precise = Enum.CollisionFidelity.PreciseConvexDecomposition,
}
local fid = map[FIDELITY]
assert(fid, "FIDELITY must be Box, Hull, Default or Precise")

CHS:SetWaypoint("Before mesh setup")
local n = 0
local function setup(p)
	p.CollisionFidelity = fid
	p.Anchored = ANCHORED
	p.CanCollide = CAN_COLLIDE
	p.CanTouch = CAN_TOUCH
	p.CastShadow = CAST_SHADOW
	if TEXTURE_ID ~= "" then
		p.TextureID = TEXTURE_ID
	end
	n += 1
end

for _, inst in Selection:Get() do
	if inst:IsA("MeshPart") then
		setup(inst)
	end
	for _, d in inst:GetDescendants() do
		if d:IsA("MeshPart") then
			setup(d)
		end
	end
end
CHS:SetWaypoint("After mesh setup")
print(string.format("[MeshSetup] updated %d MeshParts (fidelity=%s, anchored=%s, texture=%s)",
	n, FIDELITY, tostring(ANCHORED), TEXTURE_ID ~= "" and "set" or "unchanged"))
