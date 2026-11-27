--!nonstrict
-- Panel: framed container with a title bar and a Body frame for content.
local Theme = require(script.Parent.Theme)
local Layout = require(script.Parent.Layout)

local Panel = {}
Panel.__index = Panel

function Panel.new(props)
	local self = setmetatable({}, Panel)

	local frame = Instance.new("Frame")
	frame.Name = props.Name or "Panel"
	frame.BackgroundColor3 = Theme.Colors.Panel
	frame.BorderSizePixel = 0
	frame.AnchorPoint = props.AnchorPoint or Vector2.zero
	frame.Position = props.Position or UDim2.new()
	frame.Size = props.Size or UDim2.fromScale(0.9, 0.8)
	frame.Parent = props.Parent
	Layout.Corner(frame, 14)
	Layout.Stroke(frame, Theme.Colors.Gold, 2)
	Layout.Constrain(
		frame,
		props.MinSize or Vector2.new(280, 240),
		props.MaxSize or Vector2.new(520, 600)
	)
	self.Instance = frame

	local titleBar = Instance.new("Frame")
	titleBar.Name = "TitleBar"
	titleBar.BackgroundTransparency = 1
	titleBar.Size = UDim2.new(1, 0, 0, Theme.TitleBarHeight)
	titleBar.Parent = frame
	self.TitleBar = titleBar

	local line = Instance.new("Frame")
	line.Name = "Divider"
	line.BackgroundColor3 = Theme.Colors.GoldDark
	line.BorderSizePixel = 0
	line.AnchorPoint = Vector2.new(0, 1)
	line.Position = UDim2.fromScale(0.03, 1)
	line.Size = UDim2.new(0.94, 0, 0, 2)
	line.Parent = titleBar

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromScale(0.04, 0)
	title.Size = UDim2.fromScale(0.7, 1)
	title.Font = Theme.Fonts.Title
	title.Text = props.Title or ""
	title.TextColor3 = Theme.Colors.Gold
	title.TextScaled = true
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = titleBar
	Layout.TextLimit(title, 14, 30)
	local titlePad = Instance.new("UIPadding")
	titlePad.PaddingTop = UDim.new(0.18, 0)
	titlePad.PaddingBottom = UDim.new(0.18, 0)
	titlePad.Parent = title
	self.TitleLabel = title

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(0, Theme.TitleBarHeight + 4)
	body.Size = UDim2.new(1, 0, 1, -(Theme.TitleBarHeight + 4))
	body.Parent = frame
	Layout.Padding(body, 10)
	self.Body = body

	return self
end

function Panel:SetTitle(text)
	self.TitleLabel.Text = text
end

function Panel:Destroy()
	if self.Instance then
		self.Instance:Destroy()
		self.Instance = nil
	end
end

return Panel
