--!strict

--[[
	Shared types. Consumers: local Types = require(ReplicatedStorage.Shared.Types)
	then use Types.PlayerData, Types.OpenChestResponse, etc.
]]

export type ErrorCode =
	"RATE_LIMITED"
	| "INVALID_ARGUMENT"
	| "NOT_FOUND"
	| "TOO_FAR"
	| "COOLDOWN"
	| "INSUFFICIENT_COINS"
	| "ALREADY_OWNED"
	| "MAX_LEVEL"
	| "LOCKED"
	| "NOT_LOADED"
	| "INTERNAL"

export type PlayerData = {
	Version: number,
	Coins: number, -- spendable
	TotalCoinsCollected: number, -- lifetime, never decreases
	Upgrades: { Speed: number, Jump: number }, -- levels 0..5
	OwnedCosmetics: { [string]: boolean },
	EquippedCosmetic: string?,
	ChestCooldowns: { [string]: number }, -- chestId -> unix time of last open
	Daily: { LastClaimDay: number, Streak: number }, -- LastClaimDay = floor(os.time() / 86400)
	Stats: { ChestsOpened: number, Deaths: number, PlaytimeSeconds: number },
}

export type RemoteName =
	"CollectCoin"
	| "OpenChest"
	| "PurchaseItem"
	| "EquipItem"
	| "ClaimDailyReward"
	| "GetLeaderboard"
	| "RequestData"
	| "CoinState"
	| "DataUpdated"
	| "Notify"

-- CollectCoin: Event C->S (coinId: string). No response.
export type CollectCoinArgs = string

-- CoinState: Event S->C. Visual only; the server never reads client coin state.
export type CoinStatePayload = {
	coinId: string,
	collected: boolean,
	respawnIn: number?,
}

-- OpenChest: Function C->S (chestId: string)
export type ChestReward = { Coins: number?, Cosmetic: string? }
export type OpenChestResponse = {
	ok: boolean,
	reward: ChestReward?,
	error: ErrorCode?,
}

-- PurchaseItem: Function C->S (itemId: string)
export type PurchaseItemResponse = {
	ok: boolean,
	error: ErrorCode?,
}

-- EquipItem: Function C->S (itemId: string?)  (nil = unequip)
export type EquipItemResponse = {
	ok: boolean,
	error: ErrorCode?,
}

-- ClaimDailyReward: Function C->S ()
export type ClaimDailyRewardResponse = {
	ok: boolean,
	coins: number?,
	streak: number?,
	error: ErrorCode?,
}

-- GetLeaderboard: Function C->S ()
export type LeaderboardEntry = {
	UserId: number,
	Name: string,
	Coins: number,
}
export type GetLeaderboardResponse = {
	top: { LeaderboardEntry },
	myRank: number?,
	error: ErrorCode?,
}

-- RequestData: Event C->S (no arguments). Server replies by firing DataUpdated.
-- No payload type needed.

-- DataUpdated: Event S->C (full snapshot; client treats as read-only)
export type DataUpdatedPayload = PlayerData

-- Notify: Event S->C
export type NotifyKind = "info" | "success" | "error"
export type NotifyPayload = {
	kind: NotifyKind,
	message: string,
}

return {}
