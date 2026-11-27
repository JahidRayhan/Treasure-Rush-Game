# Testing

## Approach

Tests run headlessly under [Lune](https://lune-org.github.io/docs), a standalone
Luau runtime, so CI needs no Roblox Studio.

- `tests/harness.luau` is a minimal TestEZ-style harness (`describe`, `it`, `beforeEach`, `expect`).
- `tests/run.luau` registers every spec, runs it and exits non-zero on any failure.
- Specs are `tests/*.spec.luau`. Each returns `function(context)` and pulls `describe`/`it`/`expect` from `context`.
- Specs `require` modules by relative path (`../src/...`).

## Writing testable modules

Code under test must not touch Roblox services at module load time. Resolve
them lazily (see `getPlayerRemoving` in `RateLimiter.luau`) and inject
dependencies (clock, signals, config) through parameters. Modules in
`src/shared/Util` contain no `require()` calls at all. Use plain-table fakes
for `Player` and `Character`.

## TestEZ is not wired up

`wally.toml` lists `roblox/testez@0.4.1` as an optional dev dependency only.
**Nothing uses it today.**

- `tests/` and `Packages/` are not mapped into the place by `default.project.json`.
- There is no in-Studio test runner script.
- CI does not run `wally install`.

Running specs in Studio through TestEZ would need all three of those added first.
Until then the only supported way to run tests is Lune. TestEZ was chosen over
Jest-Lua because our harness mirrors its API, so specs would port across with
little rewriting if someone wires it up later.

## Running

```bash
lune run tests/run.luau
```

## Current specs

RateLimiter, Validators, Retry, DataSchema, StreakMath, LockLogic, ShopMath,
WeightedRoll, CoinValidation.

## Adding a spec

1. Create `tests/Thing.spec.luau` returning `function(context: Harness.Context)`.
2. Add `{ name = "Thing", spec = require("./Thing.spec") }` to `specs` in `tests/run.luau`.

## Out of scope for headless tests

Anything that needs real Instances (DataStore, character physics, remotes) must
be verified in Studio. Each worker lists those checks in their handoff.

## UI test checklist

> Append this section to `docs/testing.md`. Nothing here was run in Studio by the author.

**Devices (Studio Device Emulator)**: iPhone SE 360x640 (portrait + landscape), iPhone 14 Pro Max (notch + safe area), a 10-inch tablet (portrait + landscape), 1920x1080 desktop, and one gamepad session.

**Per device and orientation, verify**
- [ ] HUD: coin pill, upgrade line and right-middle menu are readable, do not overlap the Roblox top bar, thumbstick, jump button or chat.
- [ ] Every button is at least 44x44 px (select it, check AbsoluteSize in the Properties panel).
- [ ] Shop, Leaderboard and Daily panels fit on screen, scroll when needed, and the X button is reachable.
- [ ] Modal backdrop dims the full screen, including the notch area; tapping it closes the modal.
- [ ] No text is clipped at 360 px wide; text stops growing on 1920 px.

**Scenarios**
0. Join and confirm the HUD fills in without any other action (RequestData round trip); rejoin 5 times fast and confirm no errors from the 2-per-5s limit.
1. Join with a new profile: HUD shows 0 coins, Speed 0/5, Jump 0/5; Daily popup appears about 2 s after data arrives.
2. Join with `LastClaimDay` = today (ServerStorage test profile): no popup; Daily button shows "Claimed".
3. Walk into a coin: it hides immediately, `+N` appears, counter counts up, the coin reappears after the respawn time.
4. Stand next to a coin the server rejects (use a debug stub that never answers): the coin reappears after 2 s and is re-fired at most every ~3.5 s, with no strike-limit hits. Coins with `RequiresIsland2` are not fired below the unlock, and an Island 2 chest prompt reads "Locked".
5. Walk away from coins until they stream out, then return within 30 s: the collected coin is still hidden.
6. Shop: unaffordable items disabled, max level shows MAX, buying updates balance only after the server replies, double-tapping Buy sends one request.
7. Shop error paths (use a debug server stub): trigger each of RATE_LIMITED, INSUFFICIENT_COINS, ALREADY_OWNED, MAX_LEVEL, NOT_LOADED, INTERNAL and a hung reply (expect TIMEOUT toast after 8 s and re-enabled buttons).
8. Daily: claim succeeds once and shows the awarded coins (day 1 = 50, day 7 = 200 per config) and streak; a second claim gets a COOLDOWN toast; with `LastClaimDay` 2+ days old the popup says the streak ended. Check `+N` appears on the HUD and the leaderboard total rises.
9. Leaderboard: opens and loads (a reply with `error = "RATE_LIMITED"` shows the friendly message, not an empty board); Refresh disabled for 10 s with a countdown; spamming it shows a friendly RATE_LIMITED message, never an error dump.
10. Chest: prompt appears at close range, text shows "Ready in M:SS" while on cooldown, success shows the reward card, TOO_FAR and COOLDOWN show toasts.
11. Toasts: fire 6 notifications quickly; only 3 are visible, the rest queue, none overlap the top bar.
12. Respawn / reset character with a modal open: UI persists (ResetOnSpawn = false) and still works.
13. Input: mouse hover/click, touch tap, gamepad (select a button, press A).
