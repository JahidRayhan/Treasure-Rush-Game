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

## Client architecture

> Append this section to `docs/architecture.md`.

**Layout** (`src/client`, mapped to `StarterPlayerScripts.Client`)

- `Controllers/` DataController, NotifyController, HudController, ShopController, DailyRewardController, LeaderboardController, ChestController. Each returns `{ Init, Start, Stop }`.
- `UI/` Theme, Layout, Button, Panel, Modal, Toast. All built with `Instance.new`; no Studio-built GUI.
- `Util/` Signal, SafeInvoke, ErrorMessages, Format (client-only helpers; not controllers, so the bootstrap does not treat them as such).

**Lifecycle rules**: `Init` never yields and never calls other controllers. All remote lookups (`Net.Event/Function` may yield until the server creates them) and all GUI creation happen in `Start`, inside `task.spawn` where a yield is possible. `Stop` disconnects every connection and destroys every instance the controller created.

**Data flow**: after connecting its `DataUpdated` handler the client fires `RequestData` once (contract v1.2), so the first snapshot cannot be missed. Server `DataUpdated` -> DataController (validates shape, deep-freezes a copy) -> `Changed(new, old)` -> Hud / Shop / Daily / Chest. Controllers never keep their own copy of player state, and never mutate it.

**Trust boundary**: the client sends only ID strings or nothing (`RequestData`, `ClaimDailyReward`, `GetLeaderboard` take no arguments) (`CoinId`, `ChestId`, `Upgrade_*`, `Cosmetic_*`) or no argument at all. Costs and the daily-claimable flag are display hints. No client code computes, sends or trusts an amount; HUD `+N` is the difference between two server snapshots, and reward popups render the server reply verbatim.

**Remote calls**: `GetLeaderboard` has no `ok` field, so it uses `SafeInvoke.CallWithoutOk` (success = no `error`); every `RemoteFunction` goes through `SafeInvoke.Call` (pcall + 8s timeout + normalisation). The UI only reports success when the reply has `ok == true`. All error codes map to messages in `Util/ErrorMessages.luau` (single table).

**Coin pickup**: coins are indexed in a spatial hash (cell = pickup radius) as the `Coin` tag is added/removed (works with StreamingEnabled). A 0.1 s timer checks the 27 neighbouring cells only. The client fires only within `COIN_PICKUP_RADIUS - 6`, never for Island 2 coins below the unlock hint, with a 0.5 s per-coin debounce. It hides the coin via `LocalTransparencyModifier`; if no `CoinState{collected=true}` arrives within 2 s it shows the coin again and backs off 3 s before retrying (protects the server strike limit). `CoinState` drives respawn (`respawnIn`, falling back to `COIN_RESPAWN_SECONDS`). Cosmetic names in data are bare; item ids sent to the server are `Cosmetic_<Name>`.

**Layout system**: Scale-based sizes with `UISizeConstraint` caps, `UIAspectRatioConstraint` on round icons, `UITextSizeConstraint` on scaled text, `UIListLayout` for stacks. GUIs use `ScreenInsets.CoreUISafe` (modal backdrop uses `None` so the dim covers the notch). Chrome heights (title bar 52 px, tabs 48 px, list rows 40-80 px) are in pixels so touch targets stay at or above 44 px.

| Viewport | Adaptation |
|---|---|
| 360x640 portrait | Panels 92% x 86% of screen; toasts 90% wide; HUD pill 150 px min; menu column at right-middle |
| 1920x1080 | Panels cap at 520x620 px, centred; toasts cap 420 px; HUD caps 260 px |
| Tablet | Same caps; panel stays centred; nothing stretches past its max size |
