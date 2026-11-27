--!nonstrict
-- Toast: one notification card. Queueing / max-visible logic lives in NotifyController.
local TweenService = game:GetService("TweenService")
local Theme = require(script.Parent.Theme)
local Layout = require(script.Parent.Layout)

local Toast = {}
Toast.__index = Toast

function Toast.new(props)
	local self = setmetatable({}, Toast)
	local kind = Theme.Kinds[props.Kind] or Theme.Kinds.info
	self._destroyed = false

	local group = Instance.new("CanvasGroup")
	group.Name = "Toast"
	group.BackgroundColor3 = Theme.Colors.PanelDark
	group.BorderSizePixel = 0
	group.GroupTransparency = 1
	group.Size = UDim2.fromScale(1, 0.28) -- relative to the toast container
	group.Parent = props.Parent
	Layout.Corner(group)
	Layout.Stroke(group, kind.Color, 2)
	Layout.Constrain(group, Vector2.new(0, Theme.MinTouch), Vector2.new(math.huge, 64))
	self.Instance = group

	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.fromScale(0.03, 0.5)
	icon.Size = UDim2.fromScale(0.12, 0.7)
	icon.BackgroundColor3 = kind.Color
	icon.BorderSizePixel = 0
	icon.Parent = group
	Layout.Corner(icon, 100)
	Layout.Aspect(icon, 1)

	local glyph = Instance.new("TextLabel")
	glyph.BackgroundTransparency = 1
	glyph.Size = UDim2.fromScale(1, 1)
	glyph.Font = Theme.Fonts.Bold
	glyph.Text = kind.Glyph
	glyph.TextColor3 = Theme.Colors.Text
	glyph.TextScaled = true
	glyph.Parent = icon
	Layout.TextLimit(glyph, 8, 22)
	local gp = Instance.new("UIPadding")
	gp.PaddingLeft = UDim.new(0.2, 0)
	gp.PaddingRight = UDim.new(0.2, 0)
	gp.PaddingTop = UDim.new(0.2, 0)
	gp.PaddingBottom = UDim.new(0.2, 0)
	gp.Parent = glyph

	local label = Instance.new("TextLabel")
	label.Name = "Message"
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0.18, 0)
	label.Size = UDim2.fromScale(0.78, 1)
	label.Font = Theme.Fonts.Body
	label.Text = props.Message or ""
	label.TextColor3 = Theme.Colors.Text
	label.TextScaled = true
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = group
	Layout.TextLimit(label, 10, 18)
	local lp = Instance.new("UIPadding")
	lp.PaddingTop = UDim.new(0.1, 0)
	lp.PaddingBottom = UDim.new(0.1, 0)
	lp.Parent = label

	-- Tap / click anywhere to dismiss early.
	local hit = Instance.new("TextButton")
	hit.BackgroundTransparency = 1
	hit.Text = ""
	hit.Size = UDim2.fromScale(1, 1)
	hit.ZIndex = 5
	hit.Parent = group
	self._conn = hit.Activated:Connect(function()
		if props.OnDismiss then
			props.OnDismiss()
		end
	end)
	return self
end

function Toast:FadeIn()
	TweenService:Create(self.Instance, Theme.Tween.Medium, { GroupTransparency = 0 }):Play()
end

function Toast:FadeOut(callback)
	if self._destroyed then
		return
	end
	local tween = TweenService:Create(self.Instance, Theme.Tween.Medium, { GroupTransparency = 1 })
	tween.Completed:Once(function()
		self:Destroy()
		if callback then
			callback()
		end
	end)
	tween:Play()
end

function Toast:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	if self._conn then
		self._conn:Disconnect()
	end
	self.Instance:Destroy()
end

return Toast
