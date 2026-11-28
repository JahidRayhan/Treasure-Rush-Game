# Treasure Rush: W5 (technical artist / level designer) deliverables

Contract: base + addenda v1.1, v1.2, v1.3. Unzip into the repo root (merges into `TreasureRush/`).

## Contents
| Path | What |
|---|---|
| `assets/blender/tr_common.py` | Shared helpers: palette, flat-color material, geometry, origin/transform, tri report, export |
| `assets/blender/treasure_chest.py` `coin.py` `palm_tree.py` `rock.py` `platform.py` | One script per asset (tris: chest 72, coin 92, palm 232-272 by seed, rock 100, platform 66) |
| `assets/blender/export_all.py` `scale_test.py` | Export everything to `assets/exports/`; scale check (do this first) |
| `docs/world-building.md` | Import guide, layout, lighting, performance, validation steps |
| `docs/studio-scripts/*.luau` | Command Bar scripts: `scatter_coins`, `tag_world`, `mesh_setup`, `lighting`, `validate_world` |
| `src/server/Services/CosmeticService.luau` | Trails and hats from the character attribute `EquippedCosmetic` |

## Order of use
1. Blender: run `scale_test.py`, check it measures 4x4x4 in Studio, then run `export_all.py`.
2. Studio: follow `docs/world-building.md` sections 2-6.
3. Run `validate_world.luau` and send the Output window text back.

## What changed for v1.3
- `RequiresIsland2 = true` is set automatically on Island 2 coins, chests and checkpoints (by Z < -140) and checked by the validator.
- IslandGate: parts are forced Anchored + CanCollide = true; no script here sets any CollisionGroup. Validator flags non-solid gate parts or a hand-set group.
- Cosmetic attribute uses the bare name (`RedTrail`). A `Cosmetic_` prefix is still tolerated on read.
- Not affected: CoinState, client coin firing, new GameConfig keys, error mapping, income rules, WalkSpeed/JumpPower (CosmeticService touches none of them).

## Contract change requests (still open)
1. Who writes the live `EquippedCosmetic` attribute on equip/unequip? Proposed: ShopService's `EquipItem` handler calls `character:SetAttribute("EquippedCosmetic", name)` (bare name, or nil to unequip). Without it, a mid-life equip shows only after respawn.
2. Please allow the extra attribute `ScatterGroup:string` on Coin parts (editor tooling only; game code ignores it).
3. Please state that Checkpoint `Order` is unique across the whole world (1-7).
4. Balance: `ISLAND_2_UNLOCK_COINS = 500` vs about 400 first-lap coins (300 from coins + about 100 from two Tier 1 chests). Raise Island 1 coin Value to 15, or accept a second lap.
5. `Types.PlayerData` must export `EquippedCosmetic: string?`.
6. The character-part collision group `IslandUnlocked` must be applied to characters (including respawns). Cosmetic parts are CanCollide = false so they don't matter for the gate.

## What was and was not verified
Verified here (by running them):
- All Python files compile. The geometry was run against a stubbed `bpy`: triangle counts match the limits, every closed shell is watertight with outward winding, bases sit at Z = 0. This caught and fixed a real winding bug in the chest lid.
- All Luau files compile (`luau-compile`). `scatter_coins`, `tag_world` and `validate_world` were run against a mock Roblox environment: re-runs create no duplicate ids/tags, `RequiresIsland2` lands only on Island 2 items, the gate is made solid, and the validator catches seeded errors.

NOT verified (cannot run Blender or Studio here):
- Real Blender 4.x: palette PNG colors (`img.pixels` then `save()` may look washed out; compare `palette.png` with the hex values), `BYTE_COLOR` vertex colors, `mat.use_nodes` warnings on newest versions, FBX export operator arguments.
- Real Studio: the mock does not model `Selection`, Command Bar multi-line paste (if only the first line runs, paste into a temporary Script in ServerScriptService and Run), importer dialog wording, lid pivot import, `Instance.new("Sky")` default textures (set faces manually if the sky is black).
- `CosmeticService` was compile-checked only; it needs `PlayerDataService` and `Shared.Types` from the other workers.
- FBX scale (1 unit = 1 stud) is unconfirmed: run `scale_test.py` first.
- GLB export path is untested. Optional assets (dock_plank, barrel, crate) are not delivered.
