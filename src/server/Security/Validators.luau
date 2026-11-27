--!strict

--[[
	Pure input validators. Never trust a client value: every remote handler must
	validate its argument with these BEFORE touching game state.
]]

local Validators = {}

local function isFinite(v: unknown): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Length is measured in bytes (#v), which is the conservative choice for abuse limits.
function Validators.IsString(v: unknown, minLen: number, maxLen: number): boolean
	if type(v) ~= "string" then
		return false
	end
	local length = #v
	return length >= minLen and length <= maxLen
end

function Validators.IsFiniteNumber(v: unknown): boolean
	return isFinite(v)
end

-- Bounds are inclusive. Rejects NaN, +-inf and non-integers.
function Validators.IsIntegerInRange(v: unknown, min: number, max: number): boolean
	if type(v) ~= "number" or not isFinite(v) then
		return false
	end
	return v % 1 == 0 and v >= min and v <= max
end

-- nil if the character is missing, has no live Humanoid, or has no HumanoidRootPart.
function Validators.GetCharacterRoot(player: Player): BasePart?
	local character = player.Character
	if character == nil then
		return nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid == nil or humanoid.Health <= 0 then
		return nil
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- Computed from components so it also works on plain tables in headless tests.
function Validators.DistanceBetween(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dy = a.Y - b.Y
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

return Validators
