--!strict
-- ChestLid: opens the separate lid mesh ("TR_Chest_Lid") of a chest model, holds, then closes it.
--
-- Visual only and local to this client. Called by ChestController after the SERVER said the open
-- succeeded; nothing here is trusted by, or sent to, the server. Other players do not see it.
--
-- Hinge: if the importer kept the lid's hinge pivot (PivotOffset is not ~zero), that pivot is used.
-- Otherwise the hinge is the lid's bottom edge on the +Z side (back of the chest). If the lid opens
-- toward the wrong side, set the attribute LidHingeSide = "-Z" on the chest Model in Studio.
-- The hinge line must run along the chest's width (X axis of the lid), which the Blender export keeps.

local TweenService = game:GetService("TweenService")

local LID_NAME = "TR_Chest_Lid"
local OPEN_ANGLE = math.rad(65)
local OPEN_SECONDS = 0.35
local HOLD_SECONDS = 2.6
local CLOSE_SECONDS = 0.45
local PIVOT_USED_MIN = 0.25 -- studs: a pivot closer to the lid's center than this counts as "not set"

local ChestLid = {}

local busy: { [Model]: boolean } = {}

local function findLid(model: Model): BasePart?
	local lid = model:FindFirstChild(LID_NAME, true)
	if lid ~= nil and lid:IsA("BasePart") then
		return lid
	end
	return nil
end

local function hingeFrame(model: Model, lid: BasePart): CFrame
	if lid.PivotOffset.Position.Magnitude > PIVOT_USED_MIN then
		return lid:GetPivot()
	end
	local side = if model:GetAttribute("LidHingeSide") == "-Z" then -1 else 1
	return lid.CFrame * CFrame.new(0, -lid.Size.Y / 2, side * lid.Size.Z / 2)
end

-- Tweens a NumberValue and rebuilds the lid CFrame from it each step, so the lid swings on an arc
-- around the hinge instead of sliding along a straight line between the two poses.
local function swing(
	lid: BasePart,
	hinge: CFrame,
	rel: CFrame,
	from: number,
	to: number,
	seconds: number
)
	local value = Instance.new("NumberValue")
	value.Value = from
	local conn = value.Changed:Connect(function(angle: number)
		if lid.Parent ~= nil then
			lid.CFrame = hinge * CFrame.Angles(angle, 0, 0) * rel
		end
	end)
	TweenService:Create(
		value,
		TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Value = to }
	):Play()
	task.wait(seconds)
	conn:Disconnect()
	value:Destroy()
	if lid.Parent ~= nil then
		lid.CFrame = hinge * CFrame.Angles(to, 0, 0) * rel -- land exactly on the target pose
	end
end

function ChestLid.Open(model: Model)
	if busy[model] then
		return
	end
	local lid = findLid(model)
	if lid == nil then
		return -- chest without a separate lid: nothing to animate
	end
	busy[model] = true

	local hinge = hingeFrame(model, lid)
	local rel = hinge:ToObjectSpace(lid.CFrame)
	-- A lid whose body lies on the -Z side of the hinge lifts with a positive rotation about X.
	local sign = if hinge:PointToObjectSpace(lid.Position).Z < 0 then 1 else -1
	local angle = sign * OPEN_ANGLE

	task.spawn(function()
		swing(lid, hinge, rel, 0, angle, OPEN_SECONDS)
		task.wait(HOLD_SECONDS)
		swing(lid, hinge, rel, angle, 0, CLOSE_SECONDS)
		busy[model] = nil
	end)
end

return ChestLid
