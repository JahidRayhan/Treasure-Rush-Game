--!strict
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local GameConfig = require(Shared.Config.GameConfig)
local ShopMath = require(Shared.Util.ShopMath)
local RateLimiter = require(script.Parent.Parent.Security.RateLimiter)
local Validators = require(script.Parent.Parent.Security.Validators)
local PlayerDataService = require(script.Parent.PlayerDataService)

local ShopConfig = (require(Shared.Config.ShopConfig) :: any) :: ShopMath.ShopConfigView

local MAX_ITEM_ID_LENGTH = 64

local ShopService = {}

local purchaseLimiter: any
local equipLimiter: any

local function failPurchase(code: Types.ErrorCode): Types.PurchaseItemResponse
	return { ok = false, error = code }
end

local function failEquip(code: Types.ErrorCode): Types.EquipItemResponse
	return { ok = false, error = code }
end

-- Update returns false if not Loaded OR if fn errored / produced invalid data (rolled back).
local function failedUpdateCode(player: Player): Types.ErrorCode
	if PlayerDataService.IsLoaded(player) then
		return "INTERNAL"
	end
	return "NOT_LOADED"
end

-- Applies Speed/Jump and the EquippedCosmetic attribute to the player's current character.
-- Reads data.Upgrades live (not a snapshot). That is safe because nothing in this function yields
-- between the read and the Humanoid write, so no other Update can interleave. Only ShopService
-- writes WalkSpeed/JumpPower (addendum 1.3 #8).
local function applyToCharacter(player: Player, character: Model)
	local data = PlayerDataService.Get(player)
	if data == nil then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		local speed = ShopConfig.Upgrades.Speed
		local jump = ShopConfig.Upgrades.Jump
		humanoid.UseJumpPower = true
		humanoid.WalkSpeed = ShopMath.statValue(
			GameConfig.DEFAULT_WALKSPEED,
			data.Upgrades.Speed,
			speed.StatPerLevel,
			speed.MaxLevel
		)
		humanoid.JumpPower = ShopMath.statValue(
			GameConfig.DEFAULT_JUMPPOWER,
			data.Upgrades.Jump,
			jump.StatPerLevel,
			jump.MaxLevel
		)
	end
	local equipped = data.EquippedCosmetic
	if equipped ~= nil and data.OwnedCosmetics[equipped] ~= true then
		equipped = nil -- never expose an unowned cosmetic
	end
	character:SetAttribute("EquippedCosmetic", equipped)
end

local function applyToCurrentCharacter(player: Player)
	local character = player.Character
	if character ~= nil then
		applyToCharacter(player, character)
	end
end

local function purchase(player: Player, itemIdArg: unknown): Types.PurchaseItemResponse
	-- RateLimiter contract: only call Check for players still in the game.
	if player.Parent == nil then
		return failPurchase("NOT_LOADED")
	end
	if not purchaseLimiter:Check(player) then
		return failPurchase("RATE_LIMITED")
	end
	if not PlayerDataService.IsLoaded(player) then
		return failPurchase("NOT_LOADED")
	end
	if not Validators.IsString(itemIdArg, 1, MAX_ITEM_ID_LENGTH) then
		return failPurchase("INVALID_ARGUMENT")
	end
	local itemId = itemIdArg :: string

	-- Check + deduct + grant inside ONE Update call. Data is re-read inside the closure, so
	-- two concurrent calls are serialized: the second sees the first's result.
	-- `box` is read only if Update returned true (a rolled-back callback may have written to it).
	local box: { result: ShopMath.PurchaseResult? } = { result = nil }
	local updated = PlayerDataService.Update(player, function(data: Types.PlayerData)
		local result = ShopMath.validatePurchase({
			itemId = itemId,
			coins = data.Coins,
			upgrades = data.Upgrades :: any,
			ownedCosmetics = data.OwnedCosmetics,
		}, ShopConfig)
		box.result = result
		if not result.ok then
			return
		end
		if data.Coins - result.cost < 0 then -- belt and braces; validatePurchase already guarantees this
			box.result = { ok = false, error = "INSUFFICIENT_COINS" }
			return
		end
		if result.kind == "Upgrade" then
			local upgrades: any = data.Upgrades
			upgrades[result.name] += 1
		else
			data.OwnedCosmetics[result.name] = true
		end
		data.Coins -= result.cost
	end)

	if not updated then
		return failPurchase(failedUpdateCode(player))
	end
	local result = box.result
	if result == nil then
		return failPurchase("INTERNAL")
	end
	if not result.ok then
		return failPurchase(result.error)
	end
	if result.kind == "Upgrade" then
		applyToCurrentCharacter(player)
	end
	return { ok = true }
end

local function equip(player: Player, itemIdArg: unknown): Types.EquipItemResponse
	if player.Parent == nil then
		return failEquip("NOT_LOADED")
	end
	if not equipLimiter:Check(player) then
		return failEquip("RATE_LIMITED")
	end
	if not PlayerDataService.IsLoaded(player) then
		return failEquip("NOT_LOADED")
	end

	local cosmeticName: string? = nil -- nil = unequip
	if itemIdArg ~= nil then
		if not Validators.IsString(itemIdArg, 1, MAX_ITEM_ID_LENGTH) then
			return failEquip("INVALID_ARGUMENT")
		end
		local kind, name = ShopMath.parseItemId(itemIdArg :: string)
		if kind ~= "Cosmetic" or name == nil then
			return failEquip("INVALID_ARGUMENT")
		end
		if ShopConfig.Cosmetics[name] == nil then
			return failEquip("NOT_FOUND")
		end
		cosmeticName = name
	end

	local box: { error: Types.ErrorCode? } = { error = nil }
	local updated = PlayerDataService.Update(player, function(data: Types.PlayerData)
		if cosmeticName ~= nil and data.OwnedCosmetics[cosmeticName] ~= true then
			box.error = "LOCKED" -- not owned
			return
		end
		data.EquippedCosmetic = cosmeticName
	end)
	if not updated then
		return failEquip(failedUpdateCode(player))
	end
	if box.error ~= nil then
		return failEquip(box.error)
	end
	applyToCurrentCharacter(player)
	return { ok = true }
end

local function guarded(fn: (Player, unknown) -> any, onError: () -> any): (Player, unknown) -> any
	return function(player: Player, arg: unknown): any
		local ok, result = pcall(fn, player, arg)
		if ok then
			return result
		end
		warn("[ShopService] handler error: " .. tostring(result))
		return onError()
	end
end

local function hookPlayer(player: Player)
	local function onCharacter(character: Model)
		task.spawn(function()
			if PlayerDataService.WaitForData(player) == nil or character.Parent == nil then
				return
			end
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid == nil or character.Parent == nil then
				return
			end
			applyToCharacter(player, character)
		end)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character ~= nil then
		onCharacter(player.Character)
	end
end

function ShopService:Init()
	purchaseLimiter = RateLimiter.new(
		GameConfig.RATE_LIMITS.PurchaseItem[1],
		GameConfig.RATE_LIMITS.PurchaseItem[2]
	)
	equipLimiter =
		RateLimiter.new(GameConfig.RATE_LIMITS.EquipItem[1], GameConfig.RATE_LIMITS.EquipItem[2])
	Net.Function("PurchaseItem").OnServerInvoke = guarded(purchase, function()
		return failPurchase("INTERNAL")
	end)
	Net.Function("EquipItem").OnServerInvoke = guarded(equip, function()
		return failEquip("INTERNAL")
	end)
end

function ShopService:Start()
	Players.PlayerAdded:Connect(hookPlayer)
	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayer(player)
	end
end

return ShopService
