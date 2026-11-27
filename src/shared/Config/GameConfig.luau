--!strict

-- All gameplay numbers live here. RATE_LIMITS entries are { calls, seconds }.

export type RateLimit = { number }

export type GameConfig = {
	COIN_PICKUP_RADIUS: number,
	COIN_RESPAWN_SECONDS: number,
	COIN_ID_MAX_LENGTH: number,
	COIN_STRIKE_LIMIT: number,
	COIN_STRIKE_WINDOW_SECONDS: number,
	CHEST_COOLDOWN_SECONDS: number,
	CHEST_OPEN_RADIUS: number,
	CHEST_ID_MAX_LENGTH: number,
	KILLBRICK_DEBOUNCE_SECONDS: number,
	ISLAND_2_UNLOCK_COINS: number,
	AUTOSAVE_INTERVAL: number,
	DATASTORE_RETRIES: number,
	DATASTORE_BASE_BACKOFF: number,
	PLAYER_DATASTORE_NAME: string,
	LEADERBOARD_DATASTORE_NAME: string,
	SESSION_LOCK_EXPIRY_SECONDS: number,
	SESSION_LOCK_WAIT_SECONDS: number,
	SESSION_LOCK_POLL_SECONDS: number,
	BINDTOCLOSE_MAX_SECONDS: number,
	LEADERBOARD_REFRESH_SECONDS: number,
	LEADERBOARD_SIZE: number,
	LEADERBOARD_WRITE_INTERVAL_SECONDS: number,
	DEFAULT_WALKSPEED: number,
	DEFAULT_JUMPPOWER: number,
	RATE_LIMITS: {
		CollectCoin: RateLimit,
		OpenChest: RateLimit,
		PurchaseItem: RateLimit,
		EquipItem: RateLimit,
		ClaimDailyReward: RateLimit,
		GetLeaderboard: RateLimit,
		RequestData: RateLimit,
	},
}

local GameConfig: GameConfig = table.freeze({
	COIN_PICKUP_RADIUS = 14,
	COIN_RESPAWN_SECONDS = 30,
	COIN_ID_MAX_LENGTH = 64,
	COIN_STRIKE_LIMIT = 50,
	COIN_STRIKE_WINDOW_SECONDS = 60,

	CHEST_COOLDOWN_SECONDS = 300,
	CHEST_OPEN_RADIUS = 16,
	CHEST_ID_MAX_LENGTH = 64,

	KILLBRICK_DEBOUNCE_SECONDS = 1,

	ISLAND_2_UNLOCK_COINS = 500,

	AUTOSAVE_INTERVAL = 60,
	DATASTORE_RETRIES = 5,
	DATASTORE_BASE_BACKOFF = 1,

	PLAYER_DATASTORE_NAME = "PlayerData",
	LEADERBOARD_DATASTORE_NAME = "TotalCoins",
	SESSION_LOCK_EXPIRY_SECONDS = 300,
	SESSION_LOCK_WAIT_SECONDS = 20,
	SESSION_LOCK_POLL_SECONDS = 2,
	BINDTOCLOSE_MAX_SECONDS = 25,

	LEADERBOARD_REFRESH_SECONDS = 60,
	LEADERBOARD_SIZE = 10,
	LEADERBOARD_WRITE_INTERVAL_SECONDS = 60,

	DEFAULT_WALKSPEED = 16,
	DEFAULT_JUMPPOWER = 50,

	RATE_LIMITS = table.freeze({
		CollectCoin = table.freeze({ 10, 1 }),
		OpenChest = table.freeze({ 3, 5 }),
		PurchaseItem = table.freeze({ 5, 5 }),
		EquipItem = table.freeze({ 5, 5 }),
		ClaimDailyReward = table.freeze({ 2, 10 }),
		GetLeaderboard = table.freeze({ 2, 10 }),
		RequestData = table.freeze({ 2, 5 }),
	}),
})

return GameConfig
