-- Treasure Rush world validation (contract v1.3). Prints a report; copy the Output window back to the orchestrator.
-- CONFIG
local ISLAND2_MAX_Z = -140   -- anything north of this Z is Island 2 (bridge ends at -138)
local PART_BUDGET = 3000

local CS = game:GetService("CollectionService")
local issues, infos = {}, {}
local function issue(m) table.insert(issues, m) end
local function info(m) table.insert(infos, m) end

local function dupes(map, label)
	for id, list in map do
		if #list > 1 then
			issue(string.format("Duplicate %s '%s' on %d objects: %s", label, tostring(id), #list, table.concat(list, " | ")))
		end
	end
end

local function zOf(inst: Instance): number?
	if inst:IsA("BasePart") then
		return inst.Position.Z
	elseif inst:IsA("Model") then
		return inst:GetPivot().Position.Z
	end
	return nil
end

-- Island 2 rule (v1.3 #5): Coin/Chest/Checkpoint on Island 2 must have RequiresIsland2 == true,
-- and nothing on Island 1 should have it.
local islandCount = { coins = { 0, 0 }, chests = { 0, 0 }, cps = { 0, 0 } } -- {island1, island2}
local function checkIsland(inst: Instance, label: string, bucket: { number })
	local z = zOf(inst)
	if z == nil then
		return
	end
	local flag = inst:GetAttribute("RequiresIsland2")
	local onIsland2 = z < ISLAND2_MAX_Z
	bucket[onIsland2 and 2 or 1] += 1
	if flag ~= nil and flag ~= true then
		issue(label .. " RequiresIsland2 must be boolean true (or absent): " .. inst:GetFullName())
	elseif onIsland2 and flag ~= true then
		issue(label .. " on Island 2 (Z=" .. string.format("%.0f", z) .. ") is missing RequiresIsland2 = true: " .. inst:GetFullName())
	elseif (not onIsland2) and flag == true then
		issue(label .. " on Island 1 (Z=" .. string.format("%.0f", z) .. ") has RequiresIsland2 = true: " .. inst:GetFullName())
	end
end

-- Coins
local coins = CS:GetTagged("Coin")
local ids = {}
for _, c in coins do
	if not c:IsA("BasePart") then
		issue("Coin is not a Part: " .. c:GetFullName())
	end
	local id = c:GetAttribute("CoinId")
	if typeof(id) ~= "string" or id == "" then
		issue("Coin missing CoinId: " .. c:GetFullName())
	else
		ids[id] = ids[id] or {}
		table.insert(ids[id], c:GetFullName())
	end
	local v = c:GetAttribute("Value")
	if typeof(v) ~= "number" or v % 1 ~= 0 or v < 1 or v > 1000000 then
		issue("Coin Value must be an integer 1..1,000,000 (CoinService skips it otherwise): " .. c:GetFullName())
	end
	checkIsland(c, "Coin", islandCount.coins)
end
dupes(ids, "CoinId")

-- Chests
local chests = CS:GetTagged("Chest")
local cids, tiers = {}, { 0, 0, 0 }
for _, c in chests do
	if not c:IsA("Model") then
		issue("Chest is not a Model: " .. c:GetFullName())
	end
	if c:IsA("Model") and c.PrimaryPart == nil then
		issue("Chest has no PrimaryPart (ChestService skips it): " .. c:GetFullName())
	end
	local id = c:GetAttribute("ChestId")
	if typeof(id) ~= "string" or id == "" then
		issue("Chest missing ChestId: " .. c:GetFullName())
	else
		cids[id] = cids[id] or {}
		table.insert(cids[id], c:GetFullName())
	end
	local t = c:GetAttribute("Tier")
	if typeof(t) ~= "number" or t % 1 ~= 0 or t < 1 or t > 3 then
		issue("Chest missing/invalid Tier (1-3): " .. c:GetFullName())
	else
		tiers[t] += 1
	end
	checkIsland(c, "Chest", islandCount.chests)
end
dupes(cids, "ChestId")

-- Checkpoints (Order is unique across the whole world)
local cps = CS:GetTagged("Checkpoint")
local orders = {}
for _, c in cps do
	if not c:IsA("BasePart") then
		issue("Checkpoint is not a Part: " .. c:GetFullName())
	end
	local o = c:GetAttribute("Order")
	if typeof(o) ~= "number" then
		issue("Checkpoint missing Order: " .. c:GetFullName())
	else
		orders[o] = orders[o] or {}
		table.insert(orders[o], c:GetFullName())
	end
	checkIsland(c, "Checkpoint", islandCount.cps)
end
dupes(orders, "Checkpoint Order")

-- Moving platforms
local mps = CS:GetTagged("MovingPlatform")
for _, p in mps do
	if not p:IsA("BasePart") then
		issue("MovingPlatform is not a Part: " .. p:GetFullName())
	end
	local d, s, a = p:GetAttribute("Distance"), p:GetAttribute("Speed"), p:GetAttribute("Axis")
	if typeof(d) ~= "number" or typeof(s) ~= "number" or d <= 0 or s <= 0 or (a ~= "X" and a ~= "Y" and a ~= "Z") then
		issue("MovingPlatform needs Distance > 0, Speed > 0, Axis X|Y|Z: " .. p:GetFullName())
	end
end

-- Kill bricks
local kbs = CS:GetTagged("KillBrick")
for _, k in kbs do
	if not k:IsA("BasePart") then
		issue("KillBrick is not a Part: " .. k:GetFullName())
	end
end
local suspects = { "kill", "lava", "spike", "death", "hazard", "deadly" }
local partCount = 0
for _, d in workspace:GetDescendants() do
	if d:IsA("BasePart") and d ~= workspace.Terrain then
		partCount += 1
		if not CS:HasTag(d, "KillBrick") then
			local lower = string.lower(d.Name)
			for _, w in suspects do
				if string.find(lower, w, 1, true) then
					issue("Possible untagged kill brick (name matches '" .. w .. "'): " .. d:GetFullName())
					break
				end
			end
		end
	end
end

-- Island gate (v1.3 #5): every gate part solid, anchored, CanCollide, and no hand-set CollisionGroup
local gates = CS:GetTagged("IslandGate")
if #gates == 0 then
	issue("No IslandGate tagged")
end
local gateParts = 0
for _, g in gates do
	local parts = {}
	if g:IsA("BasePart") then
		table.insert(parts, g)
	end
	for _, d in g:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
		end
	end
	if #parts == 0 then
		issue("IslandGate contains no parts: " .. g:GetFullName())
	end
	for _, p in parts do
		gateParts += 1
		if not p.Anchored then
			issue("IslandGate part not Anchored: " .. p:GetFullName())
		end
		if not p.CanCollide then
			issue("IslandGate part has CanCollide = false: " .. p:GetFullName())
		end
		if p.CollisionGroup ~= "Default" then
			issue("IslandGate part has CollisionGroup '" .. p.CollisionGroup .. "' set in edit mode; only the server may set it: " .. p:GetFullName())
		end
	end
end

local function plan(label: string, b: { number }, want1: number, want2: number): string
	local ok = b[1] == want1 and b[2] == want2
	return string.format("%s I1=%d/I2=%d (plan %d/%d %s)", label, b[1], b[2], want1, want2, ok and "OK" or "DIFFERS")
end

info(string.format("Coins: %d | Chests: %d (T1=%d T2=%d T3=%d, plan 2/2/1)", #coins, #chests, tiers[1], tiers[2], tiers[3]))
info(plan("Coins", islandCount.coins, 30, 40))
info(plan("Chests", islandCount.chests, 2, 3))
info(plan("Checkpoints", islandCount.cps, 3, 4))
info(string.format("MovingPlatforms: %d (plan 4) | KillBricks: %d | IslandGates: %d (%d parts)", #mps, #kbs, #gates, gateParts))
info(string.format("Total BaseParts in Workspace (excl. Terrain): %d (budget %d)", partCount, PART_BUDGET))
if partCount > PART_BUDGET then
	issue("Part count over budget: " .. partCount)
end

print("===== Treasure Rush world validation =====")
for _, m in infos do
	print(m)
end
for _, m in issues do
	warn("ISSUE: " .. m)
end
print(string.format("RESULT: %s (%d issues)", #issues == 0 and "PASS" or "FAIL", #issues))
