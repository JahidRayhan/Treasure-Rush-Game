--!strict
-- DataSchema: pure logic for player data (defaults, merge, migrate, validate, safe mutate).
-- No require(), no Roblox services. Config values arrive as parameters (see Limits).

-- IMPORTANT: this type must stay structurally identical to Types.PlayerData
-- (src/shared/Types.luau), which is the canonical definition. If the schema changes,
-- change BOTH files together (and Defaults, Validate and a migration step).
export type PlayerData = {
	Version: number,
	Coins: number,
	TotalCoinsCollected: number,
	Upgrades: { Speed: number, Jump: number },
	OwnedCosmetics: { [string]: boolean },
	EquippedCosmetic: string?,
	ChestCooldowns: { [string]: number },
	Daily: { LastClaimDay: number, Streak: number },
	Stats: { ChestsOpened: number, Deaths: number, PlaytimeSeconds: number },
}

-- Injected from ShopConfig.Upgrades.*.MaxLevel by the caller.
export type Limits = { MaxSpeedLevel: number, MaxJumpLevel: number }

local CURRENT_VERSION = 1

local DataSchema = {}
DataSchema.CURRENT_VERSION = CURRENT_VERSION

function DataSchema.DeepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value do
		copy[k] = DataSchema.DeepCopy(v)
	end
	return copy
end

function DataSchema.Defaults(): PlayerData
	return {
		Version = CURRENT_VERSION,
		Coins = 0,
		TotalCoinsCollected = 0,
		Upgrades = { Speed = 0, Jump = 0 },
		OwnedCosmetics = {},
		EquippedCosmetic = nil,
		ChestCooldowns = {},
		Daily = { LastClaimDay = 0, Streak = 0 },
		Stats = { ChestsOpened = 0, Deaths = 0, PlaytimeSeconds = 0 },
	}
end

local function fill(target: { [any]: any }, defaults: { [any]: any })
	for key, defaultValue in defaults do
		local current = target[key]
		if current == nil then
			target[key] = DataSchema.DeepCopy(defaultValue)
		elseif type(current) == "table" and type(defaultValue) == "table" then
			fill(current, defaultValue)
		end
	end
end

-- Returns a NEW table: a deep copy of `data` with missing fields filled from defaults.
-- Existing values (and unknown extra keys) are always preserved; nothing is overwritten.
function DataSchema.Merge(data: any, defaults: any?): any
	local merged = DataSchema.DeepCopy(data)
	fill(merged, (defaults or DataSchema.Defaults()) :: any)
	return merged
end

----------------------------------------------------------------------
-- Migrations. Key N = function migrating a version-N table to N+1.
-- The v1 -> v2 entry is an EXAMPLE STUB. It is inactive while CURRENT_VERSION = 1.
-- To ship v2: bump CURRENT_VERSION, update PlayerData/Defaults/Validate, keep the step.
----------------------------------------------------------------------
local function migrateV1ToV2(old: any): any
	local new = DataSchema.DeepCopy(old)
	new.Version = 2
	if new.Settings == nil then
		new.Settings = { MusicEnabled = true }
	end
	return new
end

DataSchema.Migrations = { [1] = migrateV1ToV2 } :: { [number]: (any) -> any }

-- Returns (migratedCopy, nil) or (nil, reasonCode). Never mutates input.
function DataSchema.Migrate(
	data: any,
	target: number?,
	migrations: { [number]: (any) -> any }?
): (any?, string?)
	if type(data) ~= "table" then
		return nil, "NOT_A_TABLE"
	end
	local goal = target or CURRENT_VERSION
	local steps = migrations or DataSchema.Migrations
	local current = DataSchema.DeepCopy(data)

	local version = current.Version
	if version == nil then
		version = 1
	end
	if type(version) ~= "number" or version ~= math.floor(version) or version < 1 then
		return nil, "BAD_VERSION"
	end
	if version > goal then
		return nil, "FUTURE_VERSION" -- data written by a newer server; refuse to load/downgrade
	end

	while version < goal do
		local step = steps[version]
		if step == nil then
			return nil, "MISSING_MIGRATION"
		end
		local ok, result = pcall(step, current)
		if not ok or type(result) ~= "table" then
			return nil, "MIGRATION_FAILED"
		end
		if result.Version ~= version + 1 then
			return nil, "MIGRATION_BAD_VERSION"
		end
		current = result
		version = result.Version
	end

	current.Version = version
	return current, nil
end

----------------------------------------------------------------------
-- Validation
----------------------------------------------------------------------
local function isNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isNonNegative(v: any): boolean
	return isNumber(v) and v >= 0
end

local function isLevel(v: any, max: number): boolean
	return isNumber(v) and v >= 0 and v <= max and v == math.floor(v)
end

local function isMap(t: any, valueType: string): boolean
	if type(t) ~= "table" then
		return false
	end
	for k, v in t do
		if type(k) ~= "string" or type(v) ~= valueType then
			return false
		end
	end
	return true
end

function DataSchema.Validate(data: any, limits: Limits): (boolean, string?)
	if type(data) ~= "table" then
		return false, "not a table"
	end
	if not isNumber(data.Version) then
		return false, "Version"
	end
	if not isNonNegative(data.Coins) then
		return false, "Coins"
	end
	if not isNonNegative(data.TotalCoinsCollected) then
		return false, "TotalCoinsCollected"
	end
	local upgrades = data.Upgrades
	if type(upgrades) ~= "table" then
		return false, "Upgrades"
	end
	if not isLevel(upgrades.Speed, limits.MaxSpeedLevel) then
		return false, "Upgrades.Speed"
	end
	if not isLevel(upgrades.Jump, limits.MaxJumpLevel) then
		return false, "Upgrades.Jump"
	end
	if not isMap(data.OwnedCosmetics, "boolean") then
		return false, "OwnedCosmetics"
	end
	if data.EquippedCosmetic ~= nil and type(data.EquippedCosmetic) ~= "string" then
		return false, "EquippedCosmetic"
	end
	if not isMap(data.ChestCooldowns, "number") then
		return false, "ChestCooldowns"
	end
	local daily = data.Daily
	if
		type(daily) ~= "table"
		or not isNonNegative(daily.LastClaimDay)
		or not isNonNegative(daily.Streak)
	then
		return false, "Daily"
	end
	local stats = data.Stats
	if
		type(stats) ~= "table"
		or not isNonNegative(stats.ChestsOpened)
		or not isNonNegative(stats.Deaths)
		or not isNonNegative(stats.PlaytimeSeconds)
	then
		return false, "Stats"
	end
	return true, nil
end

----------------------------------------------------------------------
-- Transactional mutation with rollback
----------------------------------------------------------------------
local function restoreInPlace(target: { [any]: any }, snapshot: { [any]: any })
	for key in target do
		target[key] = nil
	end
	for key, value in snapshot do
		target[key] = value
	end
end

-- Runs fn(data) inside pcall. If fn errors OR leaves data invalid, `data` is restored
-- IN PLACE (same table identity) from a deep copy taken before the call.
-- fn must not yield (a yield would break atomicity and cannot be detected here).
function DataSchema.Mutate(
	data: PlayerData,
	fn: (PlayerData) -> (),
	limits: Limits
): (boolean, string?)
	local snapshot = DataSchema.DeepCopy(data)
	local ok, err = pcall(fn, data)
	if ok then
		local valid, reason = DataSchema.Validate(data, limits)
		if valid then
			return true, nil
		end
		err = "validation failed: " .. tostring(reason)
	end
	restoreInPlace(data :: any, snapshot)
	return false, tostring(err)
end

return DataSchema
