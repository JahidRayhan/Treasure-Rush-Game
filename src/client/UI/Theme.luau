--!strict
-- Single source of truth for the pirate palette, fonts and motion.
local Theme = {
	Colors = {
		Backdrop = Color3.fromRGB(10, 8, 6),
		Panel = Color3.fromRGB(52, 36, 24),
		PanelDark = Color3.fromRGB(36, 25, 17),
		Wood = Color3.fromRGB(96, 66, 40),
		WoodLight = Color3.fromRGB(128, 90, 56),
		Gold = Color3.fromRGB(240, 188, 56),
		GoldDark = Color3.fromRGB(176, 124, 24),
		Ink = Color3.fromRGB(38, 26, 16),
		Text = Color3.fromRGB(250, 241, 220),
		TextDim = Color3.fromRGB(190, 170, 140),
		Danger = Color3.fromRGB(176, 52, 44),
		Success = Color3.fromRGB(64, 156, 96),
		Info = Color3.fromRGB(52, 128, 168),
		Disabled = Color3.fromRGB(86, 76, 66),
		DisabledText = Color3.fromRGB(150, 140, 126),
	},
	Fonts = {
		Title = Enum.Font.Fondamento,
		Body = Enum.Font.GothamMedium,
		Bold = Enum.Font.GothamBold,
	},
	CornerRadius = 10, -- px
	MinTouch = 44, -- px, minimum touch target
	TitleBarHeight = 52, -- px
	Tween = {
		Fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		Medium = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		Pop = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	},
}

Theme.Kinds = {
	info = { Color = Theme.Colors.Info, Glyph = "i" },
	success = { Color = Theme.Colors.Success, Glyph = "OK" },
	error = { Color = Theme.Colors.Danger, Glyph = "!" },
} :: { [string]: { Color: Color3, Glyph: string } }

return Theme
