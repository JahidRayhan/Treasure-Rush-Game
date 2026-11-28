# Treasure Rush: W5 (technical artist / level designer) deliverables

Contract: base + addenda v1.1, v1.2, v1.3. Unzip into the repo root (merges into `TreasureRush/`).
This file lives in `docs/` so it does not replace the repo's root `README.md`.

## Contents
| Path | What |
|---|---|
| `assets/blender/tr_common.py` | Shared helpers: palette, flat-color material, geometry, origin/transform, tri report, export |
| `assets/blender/treasure_chest.py` `coin.py` `palm_tree.py` `rock.py` `platform.py` | One script per asset (tris: chest 72, coin 92, palm 232-272 by seed, rock 100, platform 66) |
| `assets/blender/export_all.py` `scale_test.py` | Export everything to `assets/exports/`; scale check (do this first) |
| `docs/world-building.md` | Import guide, layout, lighting, performance, validation steps |
| `docs/studio-scripts/*.luau` | Command Bar scripts: `scatter_coins`, `tag_world`, `mesh_setup`, `lighting`, `validate_world` |
| `src/client/Util/ChestLid.luau` + patched `src/client/Controllers/ChestController.luau` | Chest lid open/close animation (2-line change to W4's controller; `docs/patches/ChestController-lid.patch`) |
| `src/server/Services/CosmeticService.luau` | Trails and hats from the character attribute `EquippedCosmetic` (replaces the 71-byte stub) |

## Order of use
1. Blender: run `scale_test.py`, check it measures 4x4x4 in Studio, then run `export_all.py`.
2. Studio: follow `docs/world-building.md` sections 2-6.
3. Run `validate_world.luau` and send the Output window text back.

## Compatibility with the W1-3 server zip and W4 client zip
Checked by reading their code, not by running the game.
- **File overlap:** only `src/server/Services/CosmeticService.luau` (my file replaces the stub on purpose). Everything else is additive; the `.gitkeep` files are identical.
- **Bootstrap:** CosmeticService returns `{ Init, Start }` as a direct child of `Services/`, so `init.server.luau` loads it.
- **Tags and attributes:** `Coin`, `Chest`, `Checkpoint`, `KillBrick`, `MovingPlatform`, `IslandGate` and `CoinId`, `Value`, `ChestId`, `Tier`, `Order`, `Distance`, `Speed`, `Axis`, `RequiresIsland2` match what CoinService, ChestService, WorldService, HudController and ChestController read.
- **Constraints the server enforces, now enforced by my scripts too:** coin Value is an integer 1..1,000,000; chests need a PrimaryPart (`tag_world` sets it, validator checks it); moving platforms need Distance > 0 and Speed > 0.
- **CI:** `stylua --check src tests` passes on my file with the pinned StyLua 2.1.0 and your `stylua.toml` (my first version would have failed; fixed). My Luau studio scripts are in `docs/`, outside the `src`/`tests` lint scope. Selene was NOT run (it could not generate its Roblox std here); the file has no unused locals or globals that I know of.
- **Collision groups:** WorldService assigns `IslandGate` to gate parts and `IslandUnlocked` to character parts (including accessories added later). My scripts never set a group.
- **Single writer:** ShopService writes `EquippedCosmetic`; CosmeticService only reads it.

## Decisions applied from review
- Island 1 coin Value is **15** (about 515 on a full lap with 2 Tier 1 chests; unlock stays 500). Island 2 stays 25.
- `ScatterGroup:string` on Coin parts approved (editor tooling only).
- Checkpoint `Order` is unique across the world (1-7) approved.
- Contract change requests 1, 5 and 6 are closed (ShopService, `Types.PlayerData` and WorldService already do it).

## What was and was not verified
Verified here (by running them):
- All Python files compile. The geometry was run against a stubbed `bpy`: triangle counts match the limits, closed shells are watertight with outward winding, bases sit at Z = 0. This caught and fixed a real winding bug in the chest lid.
- All Luau files compile. `scatter_coins`, `tag_world` and `validate_world` were run against a mock Roblox environment: re-runs create no duplicate ids/tags, `RequiresIsland2` lands only on Island 2 items, chests get a PrimaryPart, the gate is made solid, and the validator catches seeded errors.
- `stylua --check` passes on `CosmeticService.luau`.

NOT verified (cannot run Blender or Studio here):
- Real Blender 4.x: palette PNG colors (compare `palette.png` with the hex values), `BYTE_COLOR` vertex colors, `mat.use_nodes` warnings on newest versions, FBX export arguments.
- Real Studio: Command Bar multi-line paste (if only the first line runs, paste into a temporary Script in ServerScriptService and Run), importer dialog wording, lid pivot import, `Instance.new("Sky")` default textures.
- `CosmeticService` against the real game (compile and format only), and Selene.
- FBX scale (1 unit = 1 stud): run `scale_test.py` first. GLB export is untested. Optional dock_plank, barrel and crate are not delivered.
- The lid animation (`ChestLid`) is compile- and format-checked and its rotation direction was verified numerically, but it has not run in Studio. It is local to the opener (other players do not see it). To show it to everyone, ChestService could set a `LastOpenedAt` attribute on the chest model after a successful open and clients could animate on that change; that is a W3 change and is not included.
