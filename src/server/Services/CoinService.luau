--!strict
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local GameConfig = require(Shared.Config.GameConfig)
local CoinValidation = require(Shared.Util.CoinValidation)
local RateLimiter = require(script.Parent.Parent.Security.RateLimiter)
local Validators = require(script.Parent.Parent.Security.Validators)
local PlayerDataService = require(script.Parent.PlayerDataService)
local Types = require(Shared.Types)

local MAX_ID_LENGTH: number = GameConfig.COIN_ID_MAX_LENGTH
local STRIKE_LIMIT: number = GameConfig.COIN_STRIKE_LIMIT
local STRIKE_WINDOW: number = GameConfig.COIN_STRIKE_WINDOW_SECONDS
local MAX_COIN_VALUE = 1_000_000

type CoinEntry = { part: BasePart, value: number, requiresIsland2: boolean }
type PlayerState = { collectedUntil: { [string]: number }, strikes: { number } }

local CoinService = {}

local coins: { [string]: CoinEntry } = {}
local states: { [Player]: PlayerState } = {}
local limiter: any
local collectRemote: RemoteEvent
local stateRemote: RemoteEvent

local function register(instance: Instance)
	if not instance:IsA("BasePart") then
		warn(
			("[CoinService] %s is tagged Coin but is not a BasePart; skipped"):format(
				instance:GetFullName()
			)
		)
		return
	end
	local id = instance:GetAttribute("CoinId")
	local value = instance:GetAttribute("Value")
	if not Validators.IsString(id, 1, MAX_ID_LENGTH) then
		warn(("[CoinService] %s has invalid CoinId; skipped"):format(instance:GetFullName()))
		return
	end
	if not Validators.IsIntegerInRange(value, 1, MAX_COIN_VALUE) then
		warn(("[CoinService] %s has invalid Value; skipped"):format(instance:GetFullName()))
		return
	end
	local coinId = id :: string
	if coins[coinId] ~= nil then
		warn(
			("[CoinService] duplicate CoinId '%s' on %s; skipped"):format(
				coinId,
				instance:GetFullName()
			)
		)
		return
	end
	coins[coinId] = {
		part = instance,
		value = value :: number,
		requiresIsland2 = instance:GetAttribute("RequiresIsland2") == true,
	}
end

local function unregister(instance: Instance)
	for id, entry in pairs(coins) do
		if entry.part == instance then
			coins[id] = nil
			return
		end
	end
end

local function addStrike(player: Player, state: PlayerState)
	local now = os.clock()
	table.insert(state.strikes, now)
	while #state.strikes > 0 and now - state.strikes[1] > STRIKE_WINDOW do
		table.remove(state.strikes, 1)
	end
	if #state.strikes >= STRIKE_LIMIT then
		warn(("[CoinService] kicking %s (%d strikes)"):format(player.Name, #state.strikes))
		player:Kick("Kicked for suspicious network activity.")
	end
end

local function fireState(player: Player, payload: Types.CoinStatePayload)
	if player.Parent ~= nil then
		stateRemote:FireClient(player, payload)
	end
end

local function handleCollect(player: Player, coinIdArg: unknown)
	-- RateLimiter contract: only call Check for players still in the game.
	if player.Parent == nil then
		return
	end
	local state = states[player]
	if state == nil then
		return
	end
	-- 1. rate limit
	if not limiter:Check(player) then
		addStrike(player, state)
		return
	end
	-- 2. data loaded (no strike: legitimate early clients)
	if not PlayerDataService.IsLoaded(player) then
		return
	end
	-- 3. argument: string within length limit
	if not Validators.IsString(coinIdArg, 1, MAX_ID_LENGTH) then
		addStrike(player, state)
		return
	end
	local coinId = coinIdArg :: string
	-- 4. coin exists
	local coin = coins[coinId]
	if coin == nil then
		addStrike(player, state)
		return
	end
	-- 5. character alive (no strike: death races are normal)
	local root = Validators.GetCharacterRoot(player)
	if root == nil then
		return
	end

	-- 6 + 7. distance, then per-player cooldown (pure function)
	local now = os.time()
	local distance = Validators.DistanceBetween(root.Position, coin.part.Position)
	local reason = CoinValidation.validate(distance, GameConfig.COIN_PICKUP_RADIUS, {
		now = now,
		availableAt = state.collectedUntil[coinId],
	})
	if reason == "TOO_FAR" or reason == "INVALID_DISTANCE" then
		addStrike(player, state)
		return
	elseif reason ~= "OK" then
		return -- COOLDOWN: silent drop, no strike (rate limit already bounds spam)
	end

	-- Mark BEFORE Update so a re-entrant call can never double-collect; roll back on failure.
	local respawn: number = GameConfig.COIN_RESPAWN_SECONDS
	local availableAt = now + respawn
	state.collectedUntil[coinId] = availableAt
	local value = coin.value
	local lockedOut = false
	-- Check-then-mutate happens inside fn (addendum 1.2 #4). fn never yields.
	local updated = PlayerDataService.Update(player, function(d: Types.PlayerData)
		if coin.requiresIsland2 and d.TotalCoinsCollected < GameConfig.ISLAND_2_UNLOCK_COINS then
			lockedOut = true
			return
		end
		d.Coins += value
		d.TotalCoinsCollected += value
	end)
	if not updated or lockedOut then
		state.collectedUntil[coinId] = nil
		if updated and lockedOut then
			addStrike(player, state) -- fired a locked-island coin: not reachable by honest play
		end
		return
	end

	fireState(player, { coinId = coinId, collected = true, respawnIn = respawn })
	task.delay(respawn, function()
		local s = states[player]
		if s ~= nil and s.collectedUntil[coinId] == availableAt then
			s.collectedUntil[coinId] = nil
			fireState(player, { coinId = coinId, collected = false })
		end
	end)
end

function CoinService:Init()
	limiter = RateLimiter.new(
		GameConfig.RATE_LIMITS.CollectCoin[1],
		GameConfig.RATE_LIMITS.CollectCoin[2]
	)
	collectRemote = Net.Event("CollectCoin")
	stateRemote = Net.Event("CoinState")
end

function CoinService:Start()
	local function onPlayerAdded(player: Player)
		states[player] = { collectedUntil = {}, strikes = {} }
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in ipairs(Players:GetPlayers()) do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)

	for _, instance in ipairs(CollectionService:GetTagged("Coin")) do
		register(instance)
	end
	CollectionService:GetInstanceAddedSignal("Coin"):Connect(register)
	CollectionService:GetInstanceRemovedSignal("Coin"):Connect(unregister)

	collectRemote.OnServerEvent:Connect(function(player: Player, coinId: unknown)
		local ok, err = pcall(handleCollect, player, coinId)
		if not ok then
			warn("[CoinService] CollectCoin handler error: " .. tostring(err))
		end
	end)
end

return CoinService
