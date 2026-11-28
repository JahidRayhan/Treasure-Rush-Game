-- Treasure Rush: scatter coins. Idempotent per GROUP.
-- Contract v1.3: any coin on Island 2 gets RequiresIsland2 = true (auto-detected by Z, or forced).
-- CONFIG ------------------------------------------------------------
local MODE = "path"            -- "ring" (select 1 marker or set CENTER) | "path" (select P1,P2,... markers)
local COUNT = 30
local RADIUS = 20              -- ring only
local VALUE = 15              -- Island 1 = 15, Island 2 = 25 (see docs/world-building.md section 5)
local GROUP = "I1_RingA"       -- unique per set; re-running the same GROUP replaces it
local HEIGHT_ABOVE_GROUND = 3
local SNAP_TO_GROUND = true
local SEED = 1
local CENTER = nil             -- e.g. Vector3.new(0, 12, 28); nil = first selected part, else origin
local REQUIRES_ISLAND2 = nil   -- nil = auto (true when coin Z < ISLAND2_MAX_Z) | true | false (force)
local ISLAND2_MAX_Z = -140     -- Island 2 starts north of this Z (bridge ends at -138)
-- END CONFIG --------------------------------------------------------

local CS = game:GetService("CollectionService")
local Selection = game:GetService("Selection")
local CHS = game:GetService("ChangeHistoryService")
local ServerStorage = game:GetService("ServerStorage")

CHS:SetWaypoint("Before scatter " .. GROUP)

local folder = workspace:FindFirstChild("Coins")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "Coins"
	folder.Parent = workspace
end

local markers = {}
for _, inst in Selection:Get() do
	if inst:IsA("BasePart") then
		table.insert(markers, inst)
	end
end
table.sort(markers, function(a, b)
	return a.Name < b.Name
end)

-- positions
local positions = {}
if MODE == "ring" then
	local c = CENTER or (markers[1] and markers[1].Position) or Vector3.zero
	for i = 0, COUNT - 1 do
		local a = 2 * math.pi * i / COUNT
		table.insert(positions, c + Vector3.new(math.cos(a) * RADIUS, 0, math.sin(a) * RADIUS))
	end
elseif MODE == "path" then
	assert(#markers >= 2, "path mode: select at least 2 marker parts (P1, P2, ...)")
	local lens, total = {}, 0
	for i = 1, #markers - 1 do
		local d = (markers[i + 1].Position - markers[i].Position).Magnitude
		lens[i] = d
		total += d
	end
	local step = total / math.max(COUNT - 1, 1)
	for i = 0, COUNT - 1 do
		local dist, acc = i * step, 0
		for s = 1, #lens do
			if dist <= acc + lens[s] or s == #lens then
				local a = math.clamp((dist - acc) / math.max(lens[s], 1e-6), 0, 1)
				table.insert(positions, markers[s].Position:Lerp(markers[s + 1].Position, a))
				break
			end
			acc += lens[s]
		end
	end
else
	error("MODE must be 'ring' or 'path'")
end

-- remove this group's old coins, collect other ids
local used = {}
for _, inst in CS:GetTagged("Coin") do
	if inst:GetAttribute("ScatterGroup") == GROUP then
		inst:Destroy()
	else
		local id = inst:GetAttribute("CoinId")
		if typeof(id) == "string" then
			used[id] = true
		end
	end
end

local nextN = 1
local function nextId()
	while true do
		local id = string.format("C_%03d", nextN)
		nextN += 1
		if not used[id] then
			used[id] = true
			return id
		end
	end
end

local rp = RaycastParams.new()
rp.FilterType = Enum.RaycastFilterType.Exclude
local ignore = { folder }
for _, m in markers do
	table.insert(ignore, m)
end
rp.FilterDescendantsInstances = ignore

local rng = Random.new(SEED)
local template = ServerStorage:FindFirstChild("CoinTemplate")
local created, island2, firstId, lastId = 0, 0, nil, nil
for _, pos in positions do
	local p = pos
	if SNAP_TO_GROUND then
		local hit = workspace:Raycast(pos + Vector3.new(0, 100, 0), Vector3.new(0, -300, 0), rp)
		if hit then
			p = Vector3.new(pos.X, hit.Position.Y, pos.Z)
		end
	end
	p += Vector3.new(0, HEIGHT_ABOVE_GROUND, 0)
	local yaw = rng:NextNumber(0, 2 * math.pi)

	local coin: BasePart
	if template and template:IsA("BasePart") then
		coin = template:Clone()
		coin.CFrame = CFrame.new(p) * CFrame.Angles(0, yaw, 0) * (template.CFrame - template.CFrame.Position)
	else
		local part = Instance.new("Part")
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(0.4, 3, 3)
		part.Material = Enum.Material.Neon
		part.Color = Color3.fromRGB(255, 200, 30)
		part.CFrame = CFrame.new(p) * CFrame.Angles(0, yaw, 0)
		coin = part
	end
	coin.Name = "Coin"
	coin.Anchored = true
	coin.CanCollide = false
	coin.CanTouch = false
	coin.CanQuery = false
	coin.CastShadow = false
	local id = nextId()
	coin:SetAttribute("CoinId", id)
	coin:SetAttribute("Value", VALUE)
	coin:SetAttribute("ScatterGroup", GROUP)
	local needs = REQUIRES_ISLAND2
	if needs == nil then
		needs = p.Z < ISLAND2_MAX_Z
	end
	if needs then
		coin:SetAttribute("RequiresIsland2", true)
		island2 += 1
	else
		coin:SetAttribute("RequiresIsland2", nil) -- a cloned template must not carry a stale flag
	end
	CS:AddTag(coin, "Coin")
	coin.Parent = folder
	created += 1
	firstId = firstId or id
	lastId = id
end

CHS:SetWaypoint("After scatter " .. GROUP)
print(string.format("[Scatter] GROUP '%s': %d coins (%s .. %s), Value %d, RequiresIsland2 on %d. Total Coin-tagged in world: %d",
	GROUP, created, tostring(firstId), tostring(lastId), VALUE, island2, #CS:GetTagged("Coin")))
