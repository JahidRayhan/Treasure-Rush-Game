--!nonstrict
-- Button: mouse + touch + gamepad via Activated. Min size 44px. Hover/press feedback.
local TweenService = game:GetService("TweenService")
local Theme = require(script.Parent.Theme)
local Layout = require(script.Parent.Layout)

local Button = {}
Button.__index = Button

local function palette(variant, enabled)
	if not enabled then
		return Theme.Colors.Disabled, Theme.Colors.DisabledText
	end
	if variant == "primary" then
		return Theme.Colors.Gold, Theme.Colors.Ink
	elseif variant == "danger" then
		return Theme.Colors.Danger, Theme.Colors.Text
	elseif variant == "success" then
		return Theme.Colors.Success, Theme.Colors.Text
	end
	return Theme.Colors.WoodLight, Theme.Colors.Text -- "secondary"
end

function Button.new(props)
	local self = setmetatable({}, Button)
	self._variant = props.Variant or "primary"
	self._enabled = true
	self._onClick = props.OnClick
	self._connections = {}

	local btn = Instance.new("TextButton")
	btn.Name = props.Name or "Button"
	btn.AutoButtonColor = false
	btn.BorderSizePixel = 0
	btn.Font = Theme.Fonts.Bold
	btn.TextScaled = true
	btn.Text = props.Text or ""
	btn.Size = props.Size or UDim2.fromScale(0.3, 0.1)
	btn.Position = props.Position or UDim2.new()
	btn.AnchorPoint = props.AnchorPoint or Vector2.zero
	btn.LayoutOrder = props.LayoutOrder or 0
	btn.Parent = props.Parent
	self.Instance = btn

	Layout.Corner(btn)
	Layout.Constrain(btn, Vector2.new(Theme.MinTouch, Theme.MinTouch), nil)
	Layout.TextLimit(btn, 10, props.MaxTextSize or 22)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.08, 0)
	pad.PaddingRight = UDim.new(0.08, 0)
	pad.PaddingTop = UDim.new(0.18, 0)
	pad.PaddingBottom = UDim.new(0.18, 0)
	pad.Parent = btn

	self:_applyColors()

	table.insert(
		self._connections,
		btn.Activated:Connect(function()
			if self._enabled and self._onClick then
				self._onClick()
			end
		end)
	)
	table.insert(
		self._connections,
		btn.MouseEnter:Connect(function()
			if self._enabled then
				self:_tween(self._rest:Lerp(Color3.new(1, 1, 1), 0.15))
			end
		end)
	)
	table.insert(
		self._connections,
		btn.MouseLeave:Connect(function()
			self:_tween(self._rest)
		end)
	)
	table.insert(
		self._connections,
		btn.MouseButton1Down:Connect(function()
			if self._enabled then
				self:_tween(self._rest:Lerp(Color3.new(0, 0, 0), 0.2))
			end
		end)
	)
	table.insert(
		self._connections,
		btn.MouseButton1Up:Connect(function()
			self:_tween(self._rest)
		end)
	)
	return self
end

function Button:_tween(color)
	if self.Instance and self.Instance.Parent then
		TweenService:Create(self.Instance, Theme.Tween.Fast, { BackgroundColor3 = color }):Play()
	end
end

function Button:_applyColors()
	local bg, text = palette(self._variant, self._enabled)
	self._rest = bg
	self.Instance.BackgroundColor3 = bg
	self.Instance.TextColor3 = text
end

function Button:SetEnabled(enabled)
	if self._enabled == enabled then
		return
	end
	self._enabled = enabled
	self:_applyColors()
end

function Button:SetVariant(variant)
	self._variant = variant
	self:_applyColors()
end

function Button:SetText(text)
	self.Instance.Text = text
end

function Button:Destroy()
	for _, c in self._connections do
		c:Disconnect()
	end
	table.clear(self._connections)
	if self.Instance then
		self.Instance:Destroy()
		self.Instance = nil
	end
end

return Button
