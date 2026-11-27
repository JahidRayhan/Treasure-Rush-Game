# Security

## Threat model

### Persistence

| Threat | Mitigation |
|---|---|
| Item or coin duplication by joining two servers | Session lock via `UpdateAsync` (atomic per key). Only the holder of the lock token can write. A server that loses its lock cannot overwrite the new owner and kicks the player. |
| Progress wipe after a DataStore outage | Defaults are never written over unloaded data. Failed load after retries kicks the player. Only a confirmed "no record" creates a new profile. |
| Crashed server leaves a permanent lock | Lock expires after `SESSION_LOCK_EXPIRY_SECONDS` (5 min). Autosave refreshes the timestamp, so live sessions never expire. |
| Corrupt or unexpected data | Migrate, then Merge, then Validate on load. Failure means kick without writing. Data from a newer schema version is refused (`FUTURE_VERSION`). |
| Buggy service code corrupts state | `Update` validates after every mutation and rolls back on a throw or an invalid result. |
| Stale write from an old server | Lock token check inside the transform. Leaderboard writes are monotonic. |
| Data loss on shutdown | Parallel `BindToClose` with a shared deadline. Per-save retries respect the deadline. |
| Lock decision logic wrong or untested | Extracted into pure `LockLogic.Decide`; specs cover no record, own token, foreign live, foreign expired (with boundary), malformed record, and malformed lock. |
| Client spams `RequestData` | Rate limited via `RATE_LIMITS.RequestData`; takes no arguments; replies only to the caller and only when loaded. |
| Rate-limited leaderboard call looks like an empty board | Returns `error = "RATE_LIMITED"` so the client can tell them apart. |
| Privacy requests | `UpdateAsync` passes the UserId, so records are discoverable for deletion. |

Residual risk: a DataStore outage longer than the lock expiry can let another server take over. The old server then fails its next save with `lost`, kicks the player, and writes nothing.

### Daily reward

- The remote takes no client values. The day is computed from server `os.time()` and the stored `Daily` table.
- Rate-limited via `RATE_LIMITS.ClaimDailyReward`.
- Check and grant happen inside one non-yielding `Update` callback, so concurrent invocations cannot double-claim.
- A stored `LastClaimDay` in the future (clock anomaly) is treated as already claimed.
- Reward config is passed in (`RewardConfig.Daily`); the pure module reads no config or clock.
- Errors are only from the fixed set (`RATE_LIMITED`, `NOT_LOADED`, `COOLDOWN`, `INTERNAL`).

### Gameplay services

All gameplay remotes follow one pipeline: rate limit -> data loaded -> argument type/length ->
entity lookup in a server-built registry -> character alive -> server-measured distance ->
cooldown/ownership/funds -> ONE `PlayerDataService.Update` call that re-checks and mutates.
The client sends only an identifying string. Every number (reward, price, distance, time,
level) comes from server config, server registries or server data. Handlers are wrapped in
`pcall`; function remotes return a code from the fixed error set, event remotes drop silently.

`RateLimiter:Check` is only ever called for players still in the game (`player.Parent ~= nil`);
handlers return before it otherwise, so a disconnecting client cannot recreate limiter state.

| Service | Remotes | State kept |
|---|---|---|
| CoinService | `CollectCoin` (C->S event), `CoinState` (S->C event) | coin registry (from tags), per-player `collectedUntil` + strike log, cleared on leave |
| ChestService | `OpenChest` (function) | chest registry; cooldowns live in `data.ChestCooldowns` |
| ShopService | `PurchaseItem`, `EquipItem` (functions) | none; Humanoid stats derived from data |
| WorldService | none (tag-driven; `Notify` S->C on island unlock) | per-player checkpoint, unlock flag, collision group |

Race safety: `Update` callbacks never yield and run on live data inside a `pcall`. If a callback
errors or leaves data invalid (negative coins, level out of range, wrong types), `PlayerDataService`
rolls the change back and `Update` returns `false`. Therefore "check + deduct + grant" inside one
callback is atomic, a second concurrent call re-reads `data` in its own callback and sees the
first call's result, and results are passed out through an upvalue that is only read when `Update`
returned `true`. Callers map a `false` to `NOT_LOADED` if the session is no longer Loaded, otherwise
`INTERNAL`. All coin income (coins, chests, daily reward) counts toward `TotalCoinsCollected`.

Coin pickup margin: the client fires `CollectCoin` only within `COIN_PICKUP_RADIUS - 6` of a coin,
while the server still accepts up to `COIN_PICKUP_RADIUS`, measured from the server's replicated
root position. The 6-stud margin absorbs the ~100-200 ms replication lag of fast players. The server
radius is never widened to compensate, and the client's local hiding of a coin has no authority
(it re-shows the coin after 2 s without a confirming `CoinState`).

### Per-remote table

| Remote | Malicious client attempt | Mitigation |
|---|---|---|
| `CollectCoin(coinId)` | Spam at 100/s | `RateLimiter` 10/s; excess drops silently and adds a strike |
| | Non-string, table, nil, huge string | `Validators.IsString(v,1,64)` before any use; strike |
| | Nonexistent or guessed id | Lookup in server registry; strike |
| | Far-away coin | Server-measured `HumanoidRootPart` distance <= `COIN_PICKUP_RADIUS` (pure `CoinValidation`); strike |
| | Re-collect before respawn | Per-player server timestamp; dropped. Marked before `Update`, rolled back if `Update` fails |
| | Claim a value or amount | Value comes from the server registry, never the client |
| | Locked-island coin | Optional `RequiresIsland2` checked against server data inside `Update`; strike |
| | Sustained abuse | >= 50 strikes in 60 s (configurable) -> `Kick` |
| `CoinState` (S->C) | Client spoofs it to hide or show coins | Server-to-client only, visual only, payload is `Types.CoinStatePayload`; server never reads client coin state |
| `OpenChest(chestId)` | Spam, bad types, unknown id | Rate limit 3/5 s; `INVALID_ARGUMENT`; `NOT_FOUND` |
| | Open from afar | Distance from `PrimaryPart` <= `CHEST_OPEN_RADIUS`; else `TOO_FAR` |
| | Bypass cooldown with parallel calls | Cooldown read and written inside one `Update` using `os.time` |
| | Choose or predict reward | Roll is server-side from `RewardConfig.ChestTiers`, RNG never exposed, tier from the server attribute |
| | Farm a duplicate cosmetic | Duplicate converts to `floor(shopCost * DuplicateCosmeticRefundFraction)` coins inside the same `Update` |
| `PurchaseItem(itemId)` | Malformed or unknown id | Strict parse `^(Upgrade\|Cosmetic)_%w+$` then config lookup; `INVALID_ARGUMENT` / `NOT_FOUND` |
| | Negative coins, overspend | `ShopMath.canAfford` inside `Update`, a second `Coins - cost < 0` guard, plus W2's rollback validation |
| | Exceed max level / duplicate cosmetic | `MAX_LEVEL` / `ALREADY_OWNED` evaluated against live data inside `Update` |
| | Concurrent double-spend | Single check-and-deduct `Update`, no yields |
| | Choose price | Cost is computed from config and server level only |
| `EquipItem(itemId?)` | Equip an unowned cosmetic | Ownership checked inside `Update`; `LOCKED` |
| | Non-cosmetic ids or non-strings | `INVALID_ARGUMENT`; `NOT_FOUND` for unknown cosmetics |
| | Forge the Character attribute | Attribute is only ever written by the server |
| `ClaimDailyReward()` | Spam, double-claim | Owned by DailyRewardService (rate limit 2/10 s, `LastClaimDay` from `os.time` inside `Update`) |
| `GetLeaderboard()` | Spam, scrape | Owned by LeaderboardService (rate limit 2/10 s; rate-limited calls return `{ top = {}, error = "RATE_LIMITED" }`, no data leaks on rejection; cached top-N only; `myRank` is the caller's own) |
| `RequestData()` | Spam to force repeated snapshots | Owned by PlayerDataService: `RATE_LIMITS.RequestData` = 2 per 5 s. Reply goes only to the caller via `DataUpdated` and contains only their own data |
| `DataUpdated` (S->C) | Client edits its replica | Read-only snapshot; server never reads client data |
| `Notify` (S->C) | Spoofed notices | Display-only, no gameplay effect |

World (no remotes): checkpoint touches require physical plausibility and a valid `Order`
(highest wins); Island 2 checkpoints respect `RequiresIsland2`. Kill bricks are debounced
per player. Moving platforms are server-driven from validated attributes. The island gate
membership is derived from `TotalCoinsCollected` on the server, never from client input. Gate parts must
be solid, anchored and CanCollide (the server warns otherwise), and only WorldService sets CollisionGroup
on gate and character parts. The "Island 2 unlocked" notification fires only when the state flips during
the session, not on join.

## Remote validation rules

Every handler validates its argument with `Validators` before touching state. Function remotes
return only codes from the fixed set; event remotes drop silently.

## Rate limits

`GameConfig.RATE_LIMITS` holds `{ calls, seconds }` per remote. `RateLimiter:Check(player)` must only
be called for players still in the game (`player.Parent ~= nil`). A call made after `PlayerRemoving`
has fired would re-create that player's entry and leak it.

## Known limitations

- Distance is measured against client-replicated position; a teleporting exploit can collect coins near wherever it teleports. A speed/teleport monitor is a separate task.
- Physics-owning exploiters can bypass the physical island gate. The economy is protected by `RequiresIsland2` checks, but only if the world builder sets that attribute.
- Coin respawn state is memory-only; rejoining resets coin availability.

## Reviewing checklist

- Does every remote handler check rate limit, data loaded, and argument type before anything else?
- Is every check-then-mutate inside one non-yielding `Update` callback?
- Are results read only if `Update` returned `true`?
- Does any code write a number received from the client into player data?
