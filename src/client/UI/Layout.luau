--!nonstrict
-- Shared GUI helpers. ScreenGuis use ScreenInsets.CoreUISafe so content stays out of the
-- Roblox top bar, notches and home-indicator areas (this is the GuiService safe-inset mechanism).
local Players = game:GetService("Players")
local Theme = require(script.Parent.Theme)

local Layout = {}
local guis = {}

function Layout.GetGui(name, displayOrder, insets)
	local existing = guis[name]
	if existing and existing.Parent then
		return existing
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = displayOrder or 1
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ScreenInsets = insets or Enum.ScreenInsets.CoreUISafeInsets
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	guis[name] = gui
	return gui
end

function Layout.DestroyAll()
	for name, gui in guis do
		gui:Destroy()
		guis[name] = nil
	end
end

function Layout.Corner(inst, px)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, px or Theme.CornerRadius)
	corner.Parent = inst
	return corner
end

function Layout.Stroke(inst, color, thickness)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Theme.Colors.GoldDark
	stroke.Thickness = thickness or 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = inst
	return stroke
end

function Layout.Constrain(inst, minSize, maxSize)
	local c = Instance.new("UISizeConstraint")
	if minSize then
		c.MinSize = minSize
	end
	if maxSize then
		c.MaxSize = maxSize
	end
	c.Parent = inst
	return c
end

function Layout.TextLimit(label, minSize, maxSize)
	local c = Instance.new("UITextSizeConstraint")
	c.MinTextSize = minSize
	c.MaxTextSize = maxSize
	c.Parent = label
	return c
end

function Layout.Aspect(inst, ratio)
	local c = Instance.new("UIAspectRatioConstraint")
	c.AspectRatio = ratio
	c.Parent = inst
	return c
end

function Layout.Padding(inst, px)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.Parent = inst
	return p
end

function Layout.List(parent, paddingPx, direction)
	local l = Instance.new("UIListLayout")
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Padding = UDim.new(0, paddingPx or 6)
	l.FillDirection = direction or Enum.FillDirection.Vertical
	l.Parent = parent
	return l
end

return Layout
