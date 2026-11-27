--!strict
-- ShopController: modal shop (Upgrades / Cosmetics tabs).
-- Costs shown here are DISPLAY ONLY (computed from ShopConfig). The server decides every purchase,
-- and the UI never assumes success: it only changes when the server replies ok == true and then
-- sends a fresh DataUpdated snapshot.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net") :: ModuleScript)
local ConfigFolder = Shared:WaitForChild("Config")
local ShopConfig = require(ConfigFolder:WaitForChild("ShopConfig") :: ModuleScript) :: any

local ControllersFolder = script.Parent :: Instance
local ClientRoot = ControllersFolder.Parent :: Instance
local UIFolder = ClientRoot:WaitForChild("UI")
local UtilFolder = ClientRoot:WaitForChild("Util")
local Theme = require(UIFolder:WaitForChild("Theme") :: ModuleScript)
local Layout = require(UIFolder:WaitForChild("Layout") :: ModuleScript)
local Button = require(UIFolder:WaitForChild("Button") :: ModuleScript)
local Modal = require(UIFolder:WaitForChild("Modal") :: ModuleScript)
local SafeInvoke = require(UtilFolder:WaitForChild("SafeInvoke") :: ModuleScript)
local ErrorMessages = require(UtilFolder:WaitForChild("ErrorMessages") :: ModuleScript)
local Format = require(UtilFolder:WaitForChild("Format") :: ModuleScript)

local DataController = require(ControllersFolder:WaitForChild("DataController") :: ModuleScript)
local NotifyController = require(ControllersFolder:WaitForChild("NotifyController") :: ModuleScript)

local REQUEST_TIMEOUT = 8 -- seconds
local ROW_HEIGHT = 80 -- px (list rows; contents inside are scale-based)
local TAB_HEIGHT = 48 -- px
local FOOTER_HEIGHT = 30 -- px

local UPGRADE_ORDER = { "Speed", "Jump" }
local UPGRADE_TITLES: { [string]: string } = { Speed = "Swift Boots", Jump = "Spring Heels" }
local UPGRADE_STAT: { [string]: string } = { Speed = "walk speed", Jump = "jump power" }

type Row = {
	kind: string, -- "upgrade" | "cosmetic"
	key: string, -- "Speed" | "Jump" | cosmetic name
	nameLabel: TextLabel,
	descLabel: TextLabel,
	button: any,
}

local ShopController = {}

local modal: any = nil
local rows: { Row } = {}
local tabButtons: { [string]: any } = {}
local pages: { [string]: ScrollingFrame } = {}
local balanceLabel: TextLabel? = nil
local dataConnection: any = nil
local purchaseRemote: RemoteFunction? = nil
local equipRemote: RemoteFunction? = nil
local busy = false
local stopped = false

---------------------------------------------------------------------------------------------------
-- Display helpers (read-only math for labels)
---------------------------------------------------------------------------------------------------

local function nextUpgradeCost(def: any, level: number): number
	return math.floor(def.BaseCost * def.CostMultiplier ^ level) -- display only
end

local function sortedCosmetics(): { string }
	local names: { string } = {}
	for name in ShopConfig.Cosmetics do
		table.insert(names, name)
	end
	table.sort(names, function(a: string, b: string)
		local ca: number = ShopConfig.Cosmetics[a].Cost
		local cb: number = ShopConfig.Cosmetics[b].Cost
		if ca ~= cb then
			return ca < cb
		end
		return a < b
	end)
	return names
end

-- Contract v1.3 #4: stored data uses bare cosmetic names; strip a "Cosmetic_" prefix defensively when reading.
local function bareName(name: any): string?
	if type(name) ~= "string" then
		return nil
	end
	return (string.gsub(name, "^Cosmetic_", ""))
end

local function isOwned(data: any, name: string): boolean
	return data.OwnedCosmetics[name] == true or data.OwnedCosmetics["Cosmetic_" .. name] == true
end

---------------------------------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------------------------------

local function refresh()
	if not modal then
		return
	end
	local data: any = DataController.Get()
	local label = balanceLabel
	if label then
		label.Text = if data then ("Coins: " .. Format.Number(data.Coins)) else "Loading..."
	end

	for _, row in rows do
		if not data then
			row.button:SetEnabled(false)
			row.button:SetText("...")
		elseif row.kind == "upgrade" then
			local def = ShopConfig.Upgrades[row.key]
			local level: number = data.Upgrades[row.key] or 0
			local maxLevel: number = def.MaxLevel
			row.nameLabel.Text = UPGRADE_TITLES[row.key] or row.key
			row.descLabel.Text = string.format(
				"Lv %d/%d  +%d %s per level",
				level,
				maxLevel,
				def.StatPerLevel,
				UPGRADE_STAT[row.key] or ""
			)
			if level >= maxLevel then
				row.button:SetVariant("secondary")
				row.button:SetText("MAX")
				row.button:SetEnabled(false)
			else
				local cost = nextUpgradeCost(def, level)
				row.button:SetText(Format.Number(cost))
				local affordable = data.Coins >= cost and not busy
				row.button:SetVariant("primary")
				row.button:SetEnabled(affordable)
			end
		else
			local def = ShopConfig.Cosmetics[row.key]
			local owned = isOwned(data, row.key)
			local equipped = bareName(data.EquippedCosmetic) == row.key
			row.nameLabel.Text = Format.PrettyName(row.key)
			if owned then
				row.descLabel.Text = if equipped then "Equipped" else "Owned"
				row.button:SetVariant(if equipped then "secondary" else "success")
				row.button:SetText(if equipped then "Unequip" else "Equip")
				row.button:SetEnabled(not busy)
			else
				row.descLabel.Text = "Cosmetic"
				row.button:SetText(Format.Number(def.Cost))
				row.button:SetVariant("primary")
				row.button:SetEnabled(data.Coins >= def.Cost and not busy)
			end
		end
	end
end

---------------------------------------------------------------------------------------------------
-- Server calls
---------------------------------------------------------------------------------------------------

local function runRequest(remote: RemoteFunction?, itemId: string?, successMessage: string)
	if busy then
		return
	end
	if not remote then
		NotifyController.Push("info", "Connecting to the server... try again in a moment.")
		return
	end
	busy = true
	refresh()
	local response = SafeInvoke.Call(remote, REQUEST_TIMEOUT, itemId)
	busy = false
	if stopped then
		return
	end
	if response.ok == true then
		NotifyController.Push("success", successMessage)
	else
		NotifyController.Push("error", ErrorMessages.Get(response.error))
	end
	refresh() -- state itself only changes via DataUpdated
end

local function onUpgradeClicked(key: string)
	runRequest(purchaseRemote, "Upgrade_" .. key, "Upgrade purchased!")
end

local function onCosmeticClicked(name: string)
	local data: any = DataController.Get()
	if not data then
		return
	end
	if not isOwned(data, name) then
		runRequest(purchaseRemote, "Cosmetic_" .. name, "Cosmetic purchased!")
	elseif bareName(data.EquippedCosmetic) == name then
		runRequest(equipRemote, nil, "Cosmetic removed.") -- nil = unequip (see CONTRACT CHANGE REQUEST #3)
	else
		runRequest(equipRemote, "Cosmetic_" .. name, "Cosmetic equipped!")
	end
end

---------------------------------------------------------------------------------------------------
-- UI construction (lazy, first Open)
---------------------------------------------------------------------------------------------------

local function createCard(
	parent: Instance,
	order: number,
	onClick: () -> ()
): (TextLabel, TextLabel, any)
	local card = Instance.new("Frame")
	card.Name = "Card"
	card.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	card.BackgroundColor3 = Theme.Colors.PanelDark
	card.BorderSizePixel = 0
	card.LayoutOrder = order
	card.Parent = parent
	Layout.Corner(card)

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.BackgroundTransparency = 1
	nameLabel.Position = UDim2.fromScale(0.04, 0.08)
	nameLabel.Size = UDim2.fromScale(0.5, 0.4)
	nameLabel.Font = Theme.Fonts.Title
	nameLabel.TextColor3 = Theme.Colors.Gold
	nameLabel.TextScaled = true
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.Text = ""
	nameLabel.Parent = card
	Layout.TextLimit(nameLabel, 12, 22)

	local descLabel = Instance.new("TextLabel")
	descLabel.Name = "Desc"
	descLabel.BackgroundTransparency = 1
	descLabel.Position = UDim2.fromScale(0.04, 0.52)
	descLabel.Size = UDim2.fromScale(0.5, 0.36)
	descLabel.Font = Theme.Fonts.Body
	descLabel.TextColor3 = Theme.Colors.TextDim
	descLabel.TextScaled = true
	descLabel.TextXAlignment = Enum.TextXAlignment.Left
	descLabel.Text = ""
	descLabel.Parent = card
	Layout.TextLimit(descLabel, 9, 15)

	local button = Button.new({
		Name = "Action",
		Parent = card,
		Text = "...",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(0.97, 0.5),
		Size = UDim2.fromScale(0.38, 0.7),
		OnClick = onClick,
		MaxTextSize = 20,
	})
	return nameLabel, descLabel, button
end

local function createPage(parent: Instance, name: string): ScrollingFrame
	local page = Instance.new("ScrollingFrame")
	page.Name = name
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.Position = UDim2.fromOffset(0, TAB_HEIGHT + 8)
	page.Size = UDim2.new(1, 0, 1, -(TAB_HEIGHT + 8 + FOOTER_HEIGHT))
	page.CanvasSize = UDim2.new()
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.ScrollBarThickness = 6
	page.ScrollingDirection = Enum.ScrollingDirection.Y
	page.Visible = false
	page.Parent = parent
	Layout.List(page, 8)
	return page
end

local function showTab(name: string)
	for pageName, page in pages do
		page.Visible = pageName == name
	end
	for tabName, tabButton in tabButtons do
		tabButton:SetVariant(if tabName == name then "primary" else "secondary")
	end
end

local function ensureUi()
	if modal then
		return
	end
	modal = Modal.new({
		Name = "Shop",
		Title = "Treasure Shop",
		Size = UDim2.fromScale(0.92, 0.86),
		MaxSize = Vector2.new(520, 620),
		OnOpen = function()
			refresh()
		end,
	})
	local body: Frame = modal.Body

	local tabBar = Instance.new("Frame")
	tabBar.Name = "Tabs"
	tabBar.BackgroundTransparency = 1
	tabBar.Size = UDim2.new(1, 0, 0, TAB_HEIGHT)
	tabBar.Parent = body

	tabButtons.Upgrades = Button.new({
		Name = "UpgradesTab",
		Parent = tabBar,
		Text = "Upgrades",
		Size = UDim2.fromScale(0.49, 1),
		Position = UDim2.fromScale(0, 0),
		OnClick = function()
			showTab("Upgrades")
		end,
	})
	tabButtons.Cosmetics = Button.new({
		Name = "CosmeticsTab",
		Parent = tabBar,
		Text = "Cosmetics",
		Size = UDim2.fromScale(0.49, 1),
		Position = UDim2.fromScale(0.51, 0),
		OnClick = function()
			showTab("Cosmetics")
		end,
	})

	pages.Upgrades = createPage(body, "UpgradesPage")
	pages.Cosmetics = createPage(body, "CosmeticsPage")

	for index, key in UPGRADE_ORDER do
		local nameLabel, descLabel, button = createCard(pages.Upgrades, index, function()
			onUpgradeClicked(key)
		end)
		table.insert(rows, {
			kind = "upgrade",
			key = key,
			nameLabel = nameLabel,
			descLabel = descLabel,
			button = button,
		})
	end
	for index, name in sortedCosmetics() do
		local nameLabel, descLabel, button = createCard(pages.Cosmetics, index, function()
			onCosmeticClicked(name)
		end)
		table.insert(rows, {
			kind = "cosmetic",
			key = name,
			nameLabel = nameLabel,
			descLabel = descLabel,
			button = button,
		})
	end

	local footer = Instance.new("TextLabel")
	footer.Name = "Balance"
	footer.BackgroundTransparency = 1
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.fromScale(0, 1)
	footer.Size = UDim2.new(1, 0, 0, FOOTER_HEIGHT)
	footer.Font = Theme.Fonts.Bold
	footer.TextColor3 = Theme.Colors.Gold
	footer.TextScaled = true
	footer.TextXAlignment = Enum.TextXAlignment.Right
	footer.Text = ""
	footer.Parent = body
	Layout.TextLimit(footer, 10, 18)
	balanceLabel = footer

	showTab("Upgrades")
end

---------------------------------------------------------------------------------------------------
-- Public API / lifecycle
---------------------------------------------------------------------------------------------------

function ShopController.Open()
	ensureUi()
	modal:Open()
end

function ShopController.Close()
	if modal then
		modal:Close()
	end
end

function ShopController.IsOpen(): boolean
	return modal ~= nil and modal.IsOpen == true
end

function ShopController.Toggle()
	if ShopController.IsOpen() then
		ShopController.Close()
	else
		ShopController.Open()
	end
end

function ShopController.Init()
	stopped = false
	busy = false
end

function ShopController.Start()
	dataConnection = DataController.Changed:Connect(function()
		if ShopController.IsOpen() then
			refresh()
		end
	end)
	task.spawn(function()
		local purchase = Net.Function("PurchaseItem") :: RemoteFunction
		local equip = Net.Function("EquipItem") :: RemoteFunction
		if stopped then
			return
		end
		purchaseRemote = purchase
		equipRemote = equip
	end)
end

function ShopController.Stop()
	stopped = true
	if dataConnection then
		dataConnection:Disconnect()
		dataConnection = nil
	end
	for _, row in rows do
		row.button:Destroy()
	end
	table.clear(rows)
	for _, b in tabButtons do
		b:Destroy()
	end
	table.clear(tabButtons)
	table.clear(pages)
	if modal then
		modal:Destroy()
		modal = nil
	end
end

return ShopController
