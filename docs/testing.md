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
