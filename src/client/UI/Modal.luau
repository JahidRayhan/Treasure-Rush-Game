--!nonstrict
-- Modal: dimmed backdrop (full screen, ignores insets) + Panel (inside safe area). One modal open at a time.
local TweenService = game:GetService("TweenService")
local Theme = require(script.Parent.Theme)
local Layout = require(script.Parent.Layout)
local Panel = require(script.Parent.Panel)
local Button = require(script.Parent.Button)

local Modal = {}
Modal.__index = Modal
Modal._current = nil

function Modal.new(props)
	local self = setmetatable({}, Modal)
	self.IsOpen = false
	self._token = 0
	self._props = props

	local backdropGui = Layout.GetGui("ModalBackdrop", 50, Enum.ScreenInsets.None)
	local contentGui = Layout.GetGui("ModalContent", 51, Enum.ScreenInsets.CoreUISafeInsets)

	local backdrop = Instance.new("TextButton")
	backdrop.Name = (props.Name or "Modal") .. "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Theme.Colors.Backdrop
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.AutoButtonColor = false
	backdrop.Text = ""
	backdrop.Visible = false
	backdrop.Parent = backdropGui
	self._backdrop = backdrop

	self._panel = Panel.new({
		Name = props.Name or "ModalPanel",
		Parent = contentGui,
		Title = props.Title,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = props.Size or UDim2.fromScale(0.92, 0.86),
		MaxSize = props.MaxSize,
		MinSize = props.MinSize,
	})
	self._panel.Instance.Visible = false
	self.Body = self._panel.Body

	local scale = Instance.new("UIScale")
	scale.Scale = 0.9
	scale.Parent = self._panel.Instance
	self._scale = scale

	self._closeButton = Button.new({
		Name = "Close",
		Parent = self._panel.TitleBar,
		Text = "X",
		Variant = "danger",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(Theme.MinTouch, Theme.MinTouch),
		OnClick = function()
			self:Close()
		end,
	})

	self._backdropConn = backdrop.Activated:Connect(function()
		if props.CloseOnBackdrop ~= false then
			self:Close()
		end
	end)
	return self
end

function Modal.CloseCurrent()
	if Modal._current then
		Modal._current:Close()
	end
end

function Modal:SetTitle(text)
	self._panel:SetTitle(text)
end

function Modal:Open()
	if self.IsOpen then
		return
	end
	if Modal._current and Modal._current ~= self then
		Modal._current:Close()
	end
	Modal._current = self
	self.IsOpen = true
	self._token += 1
	self._backdrop.Visible = true
	self._panel.Instance.Visible = true
	self._scale.Scale = 0.9
	TweenService:Create(self._backdrop, Theme.Tween.Medium, { BackgroundTransparency = 0.45 })
		:Play()
	TweenService:Create(self._scale, Theme.Tween.Pop, { Scale = 1 }):Play()
	if self._props.OnOpen then
		self._props.OnOpen()
	end
end

function Modal:Close()
	if not self.IsOpen then
		return
	end
	self.IsOpen = false
	if Modal._current == self then
		Modal._current = nil
	end
	self._token += 1
	local token = self._token
	TweenService:Create(self._backdrop, Theme.Tween.Medium, { BackgroundTransparency = 1 }):Play()
	TweenService:Create(self._scale, Theme.Tween.Medium, { Scale = 0.9 }):Play()
	task.delay(Theme.Tween.Medium.Time, function()
		if self._token == token and not self.IsOpen and self._backdrop.Parent then
			self._backdrop.Visible = false
			self._panel.Instance.Visible = false
		end
	end)
	if self._props.OnClose then
		self._props.OnClose()
	end
end

function Modal:Destroy()
	self.IsOpen = false
	if Modal._current == self then
		Modal._current = nil
	end
	self._token += 1
	if self._backdropConn then
		self._backdropConn:Disconnect()
	end
	if self._closeButton then
		self._closeButton:Destroy()
	end
	self._panel:Destroy()
	self._backdrop:Destroy()
end

return Modal
