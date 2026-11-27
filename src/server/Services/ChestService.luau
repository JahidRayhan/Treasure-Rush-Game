--!strict
local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Types = require(Shared.Types)
local GameConfig = require(Shared.Config.GameConfig)
local WeightedRoll = require(Shared.Util.WeightedRoll)
local ShopMath = require(Shared.Util.ShopMath)
local RateLimiter = require(script.Parent.Parent.Security.RateLimiter)
local Validators = require(script.Parent.Parent.Security.Validators)
local PlayerDataService = require(script.Parent.PlayerDataService)

-- Shapes from addendum 1.1 #3 and 1.3 #3.
type RewardConfigView = {
	ChestTiers: { [string]: { WeightedRoll.Entry } },
	DuplicateCosmeticRefundFraction: number,
}
type ShopConfigCosmetics = { Cosmetics: { [string]: { Cost: number } } }
local RewardConfig = (require(Shared.Config.RewardConfig) :: any) :: RewardConfigView
local ShopConfig = (require(Shared.Config.ShopConfig) :: any) :: ShopConfigCosmetics

local MAX_ID_LENGTH: number = GameConfig.CHEST_ID_MAX_LENGTH

type Reward = { Coins: number?, Cosmetic: string? }
type ChestEntry = { model: Model, tier: number, requiresIsland2: boolean }

local ChestService = {}

local chests: { [string]: ChestEntry } = {}
local limiter: any
local rng: WeightedRoll.RNG = function()
	return math.random()
end

local function fail(code: Types.ErrorCode): Types.OpenChestResponse
	return { ok = false, error = code }
end

-- Duplicate cosmetic from a chest pays floor(shopCost * DuplicateCosmeticRefundFraction) coins.
local function duplicateCoins(cosmetic: string): number
	local def = ShopConfig.Cosmetics[cosmetic]
	if def == nil then
		return 0
	end
	return ShopMath.duplicateRefund(def.Cost, RewardConfig.DuplicateCosmeticRefundFraction)
end

local function register(instance: Instance)
	if not instance:IsA("Model") then
		warn(
			("[ChestService] %s tagged Chest but is not a Model; skipped"):format(
				instance:GetFullName()
			)
		)
		return
	end
	local id = instance:GetAttribute("ChestId")
	local tier = instance:GetAttribute("Tier")
	if
		not Validators.IsString(id, 1, MAX_ID_LENGTH) or not Validators.IsIntegerInRange(tier, 1, 3)
	then
		warn(("[ChestService] %s has invalid ChestId/Tier; skipped"):format(instance:GetFullName()))
		return
	end
	if instance.PrimaryPart == nil then
		warn(("[ChestService] %s has no PrimaryPart; skipped"):format(instance:GetFullName()))
		return
	end
	local chestId = id :: string
	if chests[chestId] ~= nil then
		warn(("[ChestService] duplicate ChestId '%s'; skipped"):format(chestId))
		return
	end
	chests[chestId] = {
		model = instance,
		tier = tier :: number,
		requiresIsland2 = instance:GetAttribute("RequiresIsland2") == true,
	}
end

local function unregister(instance: Instance)
	for id, entry in pairs(chests) do
		if entry.model == instance then
			chests[id] = nil
			return
		end
	end
end

local function openChest(player: Player, chestIdArg: unknown): Types.OpenChestResponse
	-- RateLimiter contract: only call Check for players still in the game.
	if player.Parent == nil then
		return fail("NOT_LOADED")
	end
	if not limiter:Check(player) then
		return fail("RATE_LIMITED")
	end
	if not PlayerDataService.IsLoaded(player) then
		return fail("NOT_LOADED")
	end
	if not Validators.IsString(chestIdArg, 1, MAX_ID_LENGTH) then
		return fail("INVALID_ARGUMENT")
	end
	local chestId = chestIdArg :: string
	local chest = chests[chestId]
	if chest == nil then
		return fail("NOT_FOUND")
	end
	local primary = chest.model.PrimaryPart
	if primary == nil then
		return fail("INTERNAL")
	end
	local root = Validators.GetCharacterRoot(player)
	if root == nil then
		return fail("TOO_FAR") -- dead/missing character: no dedicated code in the fixed set
	end
	local distance = Validators.DistanceBetween(root.Position, primary.Position)
	if not (distance <= GameConfig.CHEST_OPEN_RADIUS) then -- also rejects NaN
		return fail("TOO_FAR")
	end

	local tierTable = RewardConfig.ChestTiers["Tier" .. tostring(chest.tier)]
	if tierTable == nil then
		return fail("INTERNAL")
	end

	-- Cooldown check, roll and all mutation happen inside ONE Update call (no yield inside).
	-- Results leave the callback through `box`; they are read ONLY if Update returned true.
	local box: { error: Types.ErrorCode?, reward: Reward? } = { error = nil, reward = nil }
	local updated = PlayerDataService.Update(player, function(data: Types.PlayerData)
		if
			chest.requiresIsland2
			and data.TotalCoinsCollected < GameConfig.ISLAND_2_UNLOCK_COINS
		then
			box.error = "LOCKED"
			return
		end
		local now = os.time()
		local last = data.ChestCooldowns[chestId]
		if last ~= nil and now - last < GameConfig.CHEST_COOLDOWN_SECONDS then
			box.error = "COOLDOWN"
			return
		end

		local picked = WeightedRoll.roll(tierTable, rng)
		if picked == nil then
			box.error = "INTERNAL"
			return
		end

		local reward: Reward = {}
		local coinsGained = 0
		if type(picked.coins) == "number" and picked.coins > 0 and picked.coins < math.huge then
			coinsGained = math.floor(picked.coins)
			reward.Coins = coinsGained
		elseif
			type(picked.cosmetic) == "string" and ShopConfig.Cosmetics[picked.cosmetic] ~= nil
		then
			local cosmetic = picked.cosmetic :: string
			if data.OwnedCosmetics[cosmetic] == true then
				coinsGained = duplicateCoins(cosmetic)
				reward.Coins = coinsGained
			else
				data.OwnedCosmetics[cosmetic] = true
				reward.Cosmetic = cosmetic
			end
		else
			box.error = "INTERNAL" -- malformed config entry; nothing mutated yet
			return
		end

		data.ChestCooldowns[chestId] = now
		data.Stats.ChestsOpened += 1
		if coinsGained > 0 then
			data.Coins += coinsGained
			data.TotalCoinsCollected += coinsGained -- all coin income counts (addendum 1.3 #6)
		end
		box.reward = reward
	end)

	if not updated then
		return fail(if PlayerDataService.IsLoaded(player) then "INTERNAL" else "NOT_LOADED")
	end
	if box.error ~= nil then
		return fail(box.error)
	end
	return { ok = true, reward = box.reward }
end

-- Test hook. The RNG runs inside an Update callback, so it must be pure and must not yield.
function ChestService:SetRng(newRng: WeightedRoll.RNG)
	rng = newRng
end

function ChestService:Init()
	limiter =
		RateLimiter.new(GameConfig.RATE_LIMITS.OpenChest[1], GameConfig.RATE_LIMITS.OpenChest[2])
	Net.Function("OpenChest").OnServerInvoke = function(player: Player, chestId: unknown): any
		local ok, result = pcall(openChest, player, chestId)
		if ok then
			return result
		end
		warn("[ChestService] OpenChest error: " .. tostring(result))
		return fail("INTERNAL")
	end
end

function ChestService:Start()
	for _, instance in ipairs(CollectionService:GetTagged("Chest")) do
		register(instance)
	end
	CollectionService:GetInstanceAddedSignal("Chest"):Connect(register)
	CollectionService:GetInstanceRemovedSignal("Chest"):Connect(unregister)
end

return ChestService
