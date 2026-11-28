-- Treasure Rush: lighting, atmosphere, post effects, water. Idempotent (find-or-create).
-- CONFIG ------------------------------------------------------------
local FILL_OCEAN = true     -- true = fill water terrain around the islands
local FILL_ISLANDS = true   -- true = fill grass cylinders for Island 1 and Island 2
-- END CONFIG --------------------------------------------------------

local Lighting = game:GetService("Lighting")
local CHS = game:GetService("ChangeHistoryService")
CHS:SetWaypoint("Before lighting")

local function ensure(parent, className, name)
	local obj = parent:FindFirstChild(name)
	if obj and obj.ClassName ~= className then
		obj:Destroy()
		obj = nil
	end
	if not obj then
		obj = Instance.new(className)
		obj.Name = name
		obj.Parent = parent
	end
	return obj
end

Lighting.ClockTime = 14.5
Lighting.Brightness = 3
Lighting.GlobalShadows = true
Lighting.Ambient = Color3.fromRGB(70, 80, 95)
Lighting.OutdoorAmbient = Color3.fromRGB(120, 130, 150)
Lighting.ExposureCompensation = 0.1
Lighting.EnvironmentDiffuseScale = 1
Lighting.EnvironmentSpecularScale = 1

local atmo = ensure(Lighting, "Atmosphere", "TR_Atmosphere")
atmo.Density = 0.3
atmo.Offset = 0.25
atmo.Color = Color3.fromRGB(190, 210, 235)
atmo.Decay = Color3.fromRGB(106, 112, 125)
atmo.Glare = 0.2
atmo.Haze = 1.2

local cc = ensure(Lighting, "ColorCorrectionEffect", "TR_ColorCorrection")
cc.Brightness = 0.02
cc.Contrast = 0.12
cc.Saturation = 0.2
cc.TintColor = Color3.fromRGB(255, 248, 235)

local bloom = ensure(Lighting, "BloomEffect", "TR_Bloom")
bloom.Intensity = 0.6
bloom.Size = 24
bloom.Threshold = 1.8

local rays = ensure(Lighting, "SunRaysEffect", "TR_SunRays")
rays.Intensity = 0.15
rays.Spread = 0.6

local sky = ensure(Lighting, "Sky", "TR_Sky")
sky.CelestialBodiesShown = true
sky.StarCount = 0
sky.SunAngularSize = 14

local terrain = workspace.Terrain
terrain.WaterColor = Color3.fromRGB(40, 150, 170)
terrain.WaterTransparency = 0.85
terrain.WaterReflectance = 0.6
terrain.WaterWaveSize = 0.25
terrain.WaterWaveSpeed = 12

if FILL_ISLANDS then
	terrain:FillCylinder(CFrame.new(0, 6, 0), 12, 50, Enum.Material.Grass)
	terrain:FillCylinder(CFrame.new(0, 6, -190), 12, 50, Enum.Material.Grass)
end
if FILL_OCEAN then
	terrain:FillBlock(CFrame.new(0, -20, -100), Vector3.new(800, 40, 700), Enum.Material.Water)
end

CHS:SetWaypoint("After lighting")
print("[Lighting] applied. Reminder: set Lighting.Technology (Future/ShadowMap) manually in Properties.")
