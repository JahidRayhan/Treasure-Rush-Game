# Architecture

```mermaid
flowchart LR
    subgraph Client["Client (StarterPlayerScripts.Client)"]
        CB["init.client.luau<br/>bootstrap"]
        CC["Controllers<br/>Data, Hud, Shop, DailyReward,<br/>Leaderboard, Notify"]
        UI["UI components"]
        CB --> CC --> UI
    end

    subgraph Shared["Shared (ReplicatedStorage.Shared)"]
        NET["Net.luau<br/>remote registry"]
        TYPES["Types.luau"]
        CFG["Config/<br/>Game, Shop, Reward"]
        UTIL["Util/ (pure, no require)<br/>DataSchema, StreakMath, LockLogic,<br/>Retry, ShopMath, WeightedRoll,<br/>CoinValidation"]
        REM[("ReplicatedStorage.Remotes<br/>RemoteEvent / RemoteFunction")]
        NET --- REM
    end

    subgraph Server["Server (ServerScriptService.Server)"]
        SB["init.server.luau<br/>bootstrap"]
        SV["Services<br/>PlayerData, Coin, Chest, Shop,<br/>DailyReward, Leaderboard,<br/>World, Cosmetic"]
        SEC["Security<br/>RateLimiter, Validators"]
        SB --> SV
        SV --> SEC
    end

    DS[("DataStore")]

    CC -- "requests (C->S)" --> NET
    NET -- "creates / serves" --> SV
    SV -- "DataUpdated, Notify, CoinState (S->C)" --> NET
    NET --> CC
    SV <--> |"load / autosave<br/>(PlayerDataService only)"| DS
    CC -.-> TYPES
    SV -.-> TYPES
    CC -.-> CFG
    SV -.-> CFG
    SV -.-> UTIL
```

## Lifecycle

1. Server bootstrap requires each Service, calls `Init` on all, then `Start` on all.
2. Client bootstrap does the same for Controllers.
3. Only `PlayerDataService` touches the player DataStore. Every other service mutates data through `PlayerDataService.Update`.

## Persistence

**Owner:** `PlayerDataService` (server). Pure logic lives in `shared/Util/DataSchema`, `StreakMath`, `LockLogic` and `Retry`.

**Storage.** One DataStore (`GameConfig.PLAYER_DATASTORE_NAME`), key `Player_<UserId>`.
The stored record is `{ Data = PlayerData, Lock = { JobId, Token, Time }? }`. Locks live in the wrapper, so clients never see them.

**Load pipeline.** `acquire lock (UpdateAsync, decided by pure LockLogic.Decide) -> Migrate -> Merge defaults -> Validate(limits) -> Loaded`.
`LockLogic.Decide(old, token, now, expiry)` returns `"acquire" | "locked" | "corrupt"` plus the new record. It is the only place a brand-new profile (defaults) is created, and only when UpdateAsync reports no record.
Any failing step kicks the player and releases only our lock.

**Purity.** `shared/Util/*` contain no `require()` and touch no services at load time. Config is injected: `DataSchema.Validate/Mutate` take `limits = { MaxSpeedLevel, MaxJumpLevel }` built from `ShopConfig.Upgrades.*.MaxLevel`; `StreakMath` takes `RewardConfig.Daily`. `Types.PlayerData` is canonical; `DataSchema.PlayerData` must match it.

**Session states.** `Loading -> Loaded -> Closing -> Closed`, or `Loading -> Failed`.
`Update` works only in `Loaded`. `Get` stays readable in `Closing`, so other services can take a final read during PlayerRemoving regardless of handler order.

**Write path.** Every DataStore call goes through `Retry.Run` (pcall + exponential backoff from `GameConfig`).
Writes are `UpdateAsync` transforms that check our lock token and cancel if the token is gone.
Autosave runs every `AUTOSAVE_INTERVAL` per player with a random initial offset, and refreshes the lock timestamp.
Saves per session are serialised by `SaveBusy`. Playtime is added inside `saveSession` via `DataSchema.Mutate`.

**Update(player, fn).** `DataSchema.Mutate`: snapshot, pcall fn, validate, roll back in place on error or invalid data.
Then sync `leaderstats.Coins` and schedule one replication at end of frame (`task.defer`).

**Client bootstrap.** The client fires `RequestData` (C->S, rate limited) after connecting its `DataUpdated` handler. The server calls `Replicate` if the player is loaded.

**Shutdown.** `BindToClose` closes all sessions in parallel against a shared deadline of `BINDTOCLOSE_MAX_SECONDS` (< 30 s).

**Leaderboard.** `LeaderboardService` writes `TotalCoinsCollected` to the OrderedDataStore with a monotonic `UpdateAsync`.
It sweeps once per `LEADERBOARD_WRITE_INTERVAL_SECONDS` and also writes on leave, falling back to the last remembered total if the session is already gone.
It caches the top-N every `LEADERBOARD_REFRESH_SECONDS` and serves `GetLeaderboard` from the cache only.

## Daily reward

`DailyRewardService` handles `ClaimDailyReward`. The sequence is: rate limit, loaded check, then a single `PlayerDataService.Update` whose callback calls `StreakMath.Evaluate(data.Daily, os.time(), RewardConfig.Daily)` and applies the result.
Day number is `floor(os.time()/86400)` (UTC).
One claim per day. A missed day resets the streak to 1. Reward is `BaseCoins + PerStreakDay * (min(streak, StreakCap) - 1)`.
Reward coins are added to `Coins` and `TotalCoinsCollected`.

## Gameplay services

All gameplay remotes follow one pipeline (see `docs/security.md`): rate limit, data loaded, argument check, registry lookup, server-measured distance, then ONE `Update` that re-checks and mutates.

- **CoinService:** registry built from the `Coin` tag; per-player respawn timers; `CoinState` (S->C) tells clients when to hide/show a coin.
- **ChestService:** registry from the `Chest` tag; cooldowns stored in `data.ChestCooldowns`; rewards rolled with injectable `WeightedRoll`.
- **ShopService:** `PurchaseItem` / `EquipItem`; writes Humanoid WalkSpeed / JumpPower and the `EquippedCosmetic` character attribute.
- **WorldService:** checkpoints, kill bricks, moving platforms, and the Island 2 gate (per-player collision groups `IslandGate` / `IslandUnlocked`).

<!-- W4: add a "Client architecture" section here. -->
