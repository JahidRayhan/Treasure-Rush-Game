# Treasure Rush: Blender export, Studio import, world build

Contract version: v1.3 (reviewed against the W1-3 server zip and the W4 client zip). Scripts referenced here live in `docs/studio-scripts/`. Paste each into
**View > Command Bar** and press Enter. Edit the CONFIG block at the top first.
Each script is idempotent and ends with a printed summary.

## 0. Blender -> FBX (do once)
1. Open Blender 4.x. Click the **Scripting** workspace tab.
2. In the Text editor header: **Text > Open...** and pick `assets/blender/export_all.py`.
   (Opening via the menu lets the script find `tr_common.py` next to it.)
3. Click **Run Script** (play icon) or hover the editor and press **Alt+P**.
4. Read the console (**Window > Toggle System Console** on Windows; the terminal on Mac/Linux):
   each asset prints its triangle count. Files appear in `assets/exports/`.
   `assets/textures/palette.png` is written automatically.
5. Headless alternative: `blender --background --python assets/blender/export_all.py`.

**Format: FBX.** Studio's 3D Importer reads FBX most reliably and keeps separate
objects (chest body and lid) as separate MeshParts. glTF is accepted by newer
importers but I could not verify its behaviour, so switch `FORMAT = "GLB"` in
`export_all.py` only if you need it.

**Export settings used** (set in `tr_common.export`): Selected Objects on,
Object Types = Mesh only, Apply Modifiers on, Forward = -Z, Up = Y, Apply Unit
Scale on, Apply Scalings = FBX Units Scale, Scale = 1.0, Smoothing = Face,
Add Leaf Bones off, Bake Animation off, Embed Textures off.

## 1. Scale test (do this BEFORE importing everything)
1. Run `assets/blender/scale_test.py` the same way as above. It writes `assets/exports/scale_test.fbx`.
2. In Studio open **View > Asset Manager**, click **Bulk Import**, choose `scale_test.fbx`,
   accept the defaults and import.
3. Select the imported MeshPart and read **Size** in Properties.
   - 4, 4, 4: correct, continue.
   - About 14.3 (= 4 / 0.28): set `EXPORT_SCALE = 0.28` in `tr_common.py`, re-export, retest.
   - About 400: set `EXPORT_SCALE = 0.01`, re-export, retest.
4. Delete the test cube.

## 2. Import meshes
1. **View > Asset Manager > Bulk Import** (Home > Import 3D works too; same dialog).
2. Select all `.fbx` in `assets/exports/` and click Open.
3. In the 3D Importer dialog: tick **Import as Model**, leave Upload on, click **Import**.
4. Imported items land in the Workspace. The chest arrives as a Model containing
   `TR_Chest_Body` and `TR_Chest_Lid`.
5. Select everything you imported, open `mesh_setup.luau`, set CONFIG, run it:
   - Rocks, platforms: `FIDELITY = "Hull"`.
   - Chest, coin, palm: `FIDELITY = "Box"`.
   Run once per group. The script also anchors, disables CanTouch and turns CastShadow off.
   It never sets CollisionGroup.
6. Group each asset: select it, **Ctrl+G**, rename (`Chest_T1`, `Palm_01`, ...).
   Chest: select the Model, then in Properties set **PrimaryPart** = `TR_Chest_Body`. `tag_world.luau` does this for you if it is empty; ChestService and the client's ChestController both skip or mis-anchor chests that have no PrimaryPart.
7. Check the lid pivot: select `TR_Chest_Lid` and open the pivot editor (**Model tab > Pivot**;
   the button name varies by Studio version). The pivot should sit at the back-bottom edge. If not, drag it there.
   CFrame fallback: rotate about the point (0, 1.1, 1.4) in the lid's local space (studs).
   The client animates this lid (`src/client/Util/ChestLid.luau`, called by ChestController after the server confirms
   an open). It uses the lid's pivot if the import kept it, otherwise the lid's bottom back edge (+Z). The part must be
   named `TR_Chest_Lid`. If the lid swings open toward the wrong side, select the chest **Model** and add the attribute
   `LidHingeSide` (String) = `-Z`. The lid is only animated for the player who opened the chest.

## 3. Materials
The meshes use ONE material and a 256x16 palette texture. Every face's UV is parked
on a single color cell, so there is no texture memory cost per asset.
1. Asset Manager > Bulk Import > pick `assets/textures/palette.png`. It uploads as an Image.
2. Right-click the image in Asset Manager > **Copy Asset ID**.
3. Open `mesh_setup.luau`, set `TEXTURE_ID = "rbxassetid://<id>"`, select all meshes, run.
   This sets `MeshPart.TextureID`.
4. Optional (PBR route): add a **SurfaceAppearance** child to a MeshPart and set its
   **ColorMap** to the same id. Use this only if you later add normal/roughness maps.
5. Vertex colors are exported too, but do not depend on them. Studio's handling of
   FBX vertex colors changes between versions; the palette texture always works.
6. To recolor an asset later, edit the hex values in `PALETTE` (tr_common.py), re-run, re-export, re-upload `palette.png`.

## 4. Command Bar scripts
| Script | Purpose |
|---|---|
| `scatter_coins.luau` | Creates Coin parts (`C_001`...) in a ring or along a path; sets `RequiresIsland2` automatically on Island 2 |
| `tag_world.luau` | Tags/attributes for Chest, Checkpoint, KillBrick, MovingPlatform, IslandGate |
| `mesh_setup.luau` | CollisionFidelity, anchoring, shadows, palette texture on selected meshes |
| `lighting.luau` | Lighting, atmosphere, post effects, water (and optional ocean/island terrain) |
| `validate_world.luau` | World report; send me the output |

**Island 2 flag (contract v1.3).** Every Coin, Chest and Checkpoint on Island 2 must carry the
boolean attribute `RequiresIsland2 = true`; the server rejects them for players below
`ISLAND_2_UNLOCK_COINS`. Both `scatter_coins.luau` and `tag_world.luau` set it automatically for
anything north of `ISLAND2_MAX_Z = -140` (the bridge ends at -138). Set `REQUIRES_ISLAND2 = true/false`
in the CONFIG to force it. If you move the islands, change `ISLAND2_MAX_Z` in all three scripts
(`scatter_coins`, `tag_world`, `validate_world`).

How to use `scatter_coins.luau`:
1. Create small marker Parts named `P1`, `P2`, ... (Anchored, CanCollide off) where the path should go.
2. Select them, set `MODE = "path"`, `COUNT`, `VALUE`, `GROUP` (unique per set), run.
3. Re-running with the same GROUP replaces that group's coins; ids are reused, never duplicated.
4. For a ring: select ONE marker at the center, `MODE = "ring"`, set `RADIUS`.
5. Optional: put a MeshPart named `CoinTemplate` in ServerStorage (the Blender coin,
   stood upright) and it is cloned instead of the built-in cylinder.

How to use `tag_world.luau`: select the parts/models, set `MODE`, run.
Chests need a Model selected; Checkpoints are ordered by Name (name them `CP1`, `CP2`, ...).
Checkpoint `Order` is unique across the whole world: for Island 2 run it with `START_ORDER = 4`.
Existing ids/orders/tiers are kept unless `OVERWRITE = true`.

## 5. Layout: two islands
Axes: +X east, +Z south, -Z north (progress direction). Y is up. Sea level Y = 0.
Island tops at Y = 12. Positions are (x, y, z) in studs; all "ground" Y values are surface height.

### Spawn plan
- SpawnLocation (neutral, 8x1x8, Anchored): `(0, 12.5, 42)` on Island 1's south shore.
- Players respawn at the highest-Order checkpoint they touched (WorldService responsibility).
- Island 1 base terrain: cylinder radius 50 centered `(0, 6, 0)`; Island 2: radius 50 centered `(0, 6, -190)`.
  Create with the terrain lines in `lighting.luau` (FILL_ISLANDS = true).

### Island 1: tutorial and easy collection
| Item | Count | Placement |
|---|---|---|
| Coins (Value 15) | 30 | Ring A: 10 coins, center `(0,12,28)`, radius 10 (GROUP `I1_RingA`). Path B: 12 coins `(-10,12,10)` -> `(-30,12,-10)` -> `(-30,12,-30)` (GROUP `I1_PathB`). Path C: 8 coins `(10,12,-10)` -> `(30,12,-25)` (GROUP `I1_PathC`) |
| Checkpoints | 3 | CP1 Order 1 `(0,12.5,32)`; CP2 Order 2 `(0,12.5,-20)`; CP3 Order 3 `(0,12.5,-46)` |
| Chests Tier 1 | 2 | CH_01 `(-32,12,-32)` (end of Path B); CH_02 `(32,12,-27)` (end of Path C) |
| Kill-brick section 1 | 3 bricks | 8x1x6 red Neon bricks at `(-12,12.5,-8)`, `(0,12.5,-8)`, `(12,12.5,-8)` (4-stud gaps to jump through) |
| Kill-brick section 2 | 2 bricks | 14x1x6 at `(-6,12.5,-36)` and 14x1x6 at `(10,12.5,-40)` (staggered, jump between) |
| Moving platform 1 | 1 | Platform mesh placed at its START position `(-30,12,-48)`: Axis X, Distance 16, Speed 8. WorldService moves it from where you put it to +Distance along the axis and back (not centered), so it travels x = -30 to -14 |
| Decor | any | Palms/rocks, e.g. 10 palms on the rim, 6 rocks. CastShadow off |

### Bridge and gate
- The gap between the islands runs from z = -50 to z = -140, so the bridge is 90 studs long.
- Bridge: a row of 3x0.5x12 planks from `(0,12,-52)` to `(0,12,-138)`, Anchored.
- IslandGate: a wall Part (14x10x2) at `(0,17,-60)` blocking the bridge start. Tag it with
  `tag_world.luau`, `MODE = "IslandGate"`. The script makes every gate part **Anchored and CanCollide = true**.
- How the gate opens (contract v1.3 #5): the server puts every part inside an IslandGate object into the
  `IslandGate` collision group and puts unlocked players' characters into `IslandUnlocked`, which does not
  collide with it. So the gate stays solid in the world and unlocked players walk through it.
  **Never set a CollisionGroup on gate or character parts yourself**, and never make the gate Transparent-only
  with CanCollide off; `validate_world.luau` flags both.
- Make the gate wide enough that nobody can reach Island 2 around it (the bridge is 12 wide, the gate 14),
  and keep the kill floor under the bridge.
- Coin balance (reviewed): Island 1 coins are **Value 15**, so 30 coins = 450. A Tier 1 chest pays about 33 coins on
  average (0.7 x 25 + 0.25 x 60; the 5% cosmetic roll pays no coins), so two chests add about 65. A full lap is about
  515, which clears `ISLAND_2_UNLOCK_COINS = 500`. Chest coins and daily rewards also count toward TotalCoinsCollected
  (v1.3 #6), and coins respawn every 30 seconds, so a missed coin costs only a few seconds.

### Island 2: harder obstacles
Island 2 landing is `z = -140`. Island 2 coins use **Value 25** (set `VALUE = 25` in `scatter_coins.luau` for the `I2_*` groups). The course climbs north with floating platforms
(use the Blender platform mesh, spaced about 22 studs apart; scale a few to 60% for harder jumps).
Everything below needs `RequiresIsland2 = true`; the scripts set it automatically because Z < -140.
| Item | Count | Placement |
|---|---|---|
| Coins (Value 25) | 40 | 4 clusters of 10: `I2_A` ring `(0,12,-155)` r 8; `I2_B` path along first platforms; `I2_C` path over MP2/MP3; `I2_D` ring around the final chest `(0,45,-240)` r 10 |
| Checkpoints | 4 | CP4 Order 4 `(0,12.5,-145)`; CP5 Order 5 `(0,22.5,-170)`; CP6 Order 6 `(0,32.5,-195)`; CP7 Order 7 `(0,42.5,-225)` |
| Chests | 3 | Tier 2: CH_03 `(-28,22.5,-170)`; CH_04 `(28,32.5,-195)`; Tier 3: CH_05 `(0,45,-240)` |
| Moving platforms | 3 | MP2 `(0,22,-158)` Axis X, Distance 20, Speed 10; MP3 `(0,22,-182)` Axis Y, Distance 12, Speed 6; MP4 `(0,32,-210)` Axis Z, Distance 24, Speed 12 |
| Kill bricks | 3 | One across each of the three jump sequences (narrower than Island 1) |

Checkpoint Order values are unique across the whole world (1-3 Island 1, 4-7 Island 2).
CP4 sits at z = -145, past the landing line, so it needs `RequiresIsland2` too (the script handles it).

### Difficulty curve
1. Spawn ring and Path B/C are free coins (no danger): teaches collecting.
2. Kill-brick section 1 has wide gaps, so a first death costs almost nothing (CP1/CP2 close by).
3. Section 2 is staggered and needs a timed jump; MP1 introduces moving platforms with a safe fall (water).
4. The bridge is a long, risk-free walk after the gate; it sets up the harder island.
5. Island 2: MP2 (side-to-side), MP3 (vertical timing), MP4 (long run) in increasing speed;
   checkpoints every 30 studs of climb so failure is cheap but the final chest is earned.

## 6. Lighting, atmosphere, water
1. Open `lighting.luau`, leave defaults, run it. Run again any time (find-or-create, no duplicates).
2. Select **Lighting** in Explorer and set **Technology** to **Future** (or ShadowMap on weak devices) in Properties.
   (Scripts cannot change this property.)
3. Water terrain: set `FILL_OCEAN = true` and `FILL_ISLANDS = true` in the script and run it, or by hand:
   **Home > Terrain Editor > Create > Generate**: set Position (0,-20,-100), Size (800,40,700), Material Water; Generate.
4. Kill floor: add a Part 800x1x700 at `(0,-3,-100)`, Anchored, CanCollide off, transparent,
   run `tag_world.luau` with MODE = "KillBrick". It replaces fall damage and resets players who fall off.

## 7. Performance
- Part budget: aim for <= 3,000 BaseParts total (check with `validate_world.luau`);
  <= 1,200 per island. Coins (70) and chests (5 x ~3 parts) are negligible.
- StreamingEnabled: ON (Workspace). Set StreamingTargetRadius 512 (default) and keep StreamingMinRadius at 64.
  Effects for gameplay:
  - The server always has every Coin/Chest, so server-side validation is unaffected.
  - On the client, coins and chests may not exist yet. Controllers must use
    `CollectionService:GetInstanceAddedSignal("Coin")` and `GetInstanceRemovedSignal`, never a one-time `GetTagged`.
    The server's CoinState events (v1.3) are visual only; a coin that has not streamed in simply isn't shown.
  - Chest Models: set `ModelStreamingMode = Atomic` (done by `tag_world.luau`) so a chest never appears half-built.
  - IslandGate: `ModelStreamingMode = Persistent` if it is a Model (done by `tag_world.luau`) so it is always present.
- Anchor everything static. Leave CanCollide off on coins and decor. Leave CanTouch off
  except on KillBricks, Checkpoints (if touch-activated) and spawn pads.
- CastShadow off for coins, small rocks, palms and anything under ~3 studs (`mesh_setup.luau`).
- Collision: Box for decor/chest/coin/palm, Hull for rocks and platforms. Never Precise.

## 8. Cosmetics
`src/server/Services/CosmeticService.luau` replaces the empty stub in the server zip and is loaded by the bootstrap
as a direct child of `Services/`. ShopService is the only writer of the character attribute `EquippedCosmetic`
(bare name: "RedTrail", "GoldTrail", "PirateHat", "Crown", or nil); it sets it on every spawn and after every
equip/unequip. CosmeticService only reads that attribute, attaches the trail or hat, and rebuilds or removes it when
the attribute changes, so unequip and respawn both clean up. It never sets CollisionGroup (WorldService does),
WalkSpeed or JumpPower. Hats are placeholder blocks; swap for Blender meshes later by editing `buildHat`.

## 9. Validate
1. Run `validate_world.luau` from the Command Bar.
2. Copy everything printed in the **Output** window (View > Output) and send it back.
   The report checks: duplicate or missing CoinIds, coins without Value, chests without Tier or ChestId,
   duplicate checkpoint Order, untagged kill bricks (by name), `RequiresIsland2` on every Island 2
   Coin/Chest/Checkpoint (and not on Island 1), gate parts solid/anchored with no hand-set CollisionGroup,
   per-island counts against the plan, and the total part count.
