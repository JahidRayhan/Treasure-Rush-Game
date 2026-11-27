# Treasure Rush

A multiplayer Roblox treasure-collecting game: collect coins, open chests, buy
upgrades and cosmetics, claim daily rewards and climb the leaderboard.
This repository is Rojo-managed Luau source; the world (Workspace/Lighting) is
authored in Studio.

## Prerequisites

Install [Rokit](https://github.com/rojo-rbx/rokit), then from the repo root:

```bash
rokit install        # installs rojo, wally, selene, stylua, lune at pinned versions
```

## Build with Rojo

```bash
rojo build -o TreasureRush.rbxl   # produce a place file
rojo serve                        # live-sync into an open Studio place (Rojo plugin)
```

`Workspace` and `Lighting` are mapped empty with `$ignoreUnknownInstances`, so
Rojo never deletes the world builder's work during live sync.

## Run tests

Tests run headlessly under [Lune](https://lune-org.github.io/docs); no Studio needed.

```bash
lune run tests/run.luau
```

Details in `docs/testing.md`.

## Lint and format

```bash
stylua src tests                 # format (CI runs `stylua --check src tests`)
selene generate-roblox-std       # once, generates roblox.yml (git-ignored)
selene src
```

## Layout

| Path | Maps to |
|------|---------|
| `src/shared` | `ReplicatedStorage.Shared` |
| `src/server` | `ServerScriptService.Server` |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` |
| `tests` | not shipped in the place; run by Lune |

See `docs/architecture.md`, `docs/testing.md`, `docs/security.md`.

## Conventions

- Every Service/Controller returns `{ Init, Start }`. `Init` must not yield or call other modules. `Start` may.
- On the client, `Net.Event` / `Net.Function` yield: call them in `Start`.
- On the server, call `Net.Event` / `Net.Function` in `Init` so remotes exist before clients connect.
- `--!strict` everywhere except UI modules and specs. No globals, no `wait()`.
