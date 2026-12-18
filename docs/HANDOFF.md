# HANDOFF.md — Project State, Verification Evidence & Next Steps

## 1. Current Status (Vertical Slice Complete & Verified)
- **Repository Root**: `E:\project\personaltest` (remote: `https://github.com/duetonever/personaltest`)
- **Engine Verified**: Godot `4.7.1.stable` (`gl_compatibility` / WebGL 2 locked; forward-compatible with `4.8.stable`)
- **Architecture**: Pixel Barista V2.0 2.5D Isometric Layered World + Typed `Resource` Data + Godot Dialogue Manager + Phantom Camera 2D + Pure `RefCounted` `BattleEngine` + GUT Headless Unit Testing.

### Verified Gates (`scripts\verify.ps1`)
- **Gate 1 (`gdlint`)**: 18 GDScript files — 0 issues
- **Gate 2 (`godot --headless --import`)**: Clean import with `[importer_defaults]` locking Lossless + No Mipmaps
- **Gate 3 (`validate_project.gd`)**: 33 project resources (`.gd`, `.tscn`, `.tres`, `.gdshader`) loaded with 0 errors
- **Gate 4 (`GUT 9.6.1`)**: 2 test suites, 10/10 tests passing, 43/43 assertions passing (0.41s)

---

## 2. How to Run Locally (Desktop F5 & Browser WebGL 2)

### Desktop (Godot Editor)
1. Open `E:\project\personaltest\godot_project\project.godot` in Godot 4.7.1 / 4.8.
2. Press **F5** (Main scene: `res://scenes/main.tscn`).
3. Click or press any key on the Start Overlay to unlock Web/Desktop audio.

### WebGL 2 Single-Threaded Browser Preview
```powershell
Set-Location E:\project\personaltest
.\scripts\build_web.ps1
python -m http.server 8000 --bind 127.0.0.1 --directory web\dist
```
Open `http://127.0.0.1:8000` in your browser.

---

## 3. Visual & Gameplay Regression Checklist (F5 & Browser)
- [ ] **Start Overlay**: Clicking or pressing a key plays the UI chime and enters Mossbrook Hamlet cleanly.
- [ ] **2.5D Walk SDF & Bridge Elevation**: Move with `WASD` / Arrows / Left Click (`Shift` to sprint). Verify smooth wall sliding along plaza edges and slight vertical lift when crossing the arched stone bridge.
- [ ] **Pixel Barista V2.0 Depth + Canopy X-Ray**: Walk behind the autumn maple tree (`x≈236, y≈230`) — Aria renders with the 2×2 Bayer spirit-jade X-Ray silhouette behind the canopy, while solid walls/lanterns fully occlude her.
- [ ] **Stepped 7/9 FPS Pixel Water**: Verify creek ripples and cliff waterfall animate at stepped framerates with 0px bleed onto dry flagstones.
- [ ] **Layer Inspector (`L` key)**: Cycle Off → Walk SDF → Depth+XRay → Water SDF.
- [ ] **NPC Dialogue (`E` / `Enter`)**:
  - Talk to **Elder Rowan** by the inn → test "Rest by the inn hearth" healing.
  - Cross the bridge and talk to **Ironhorn Sentinel** → choose "Draw blade and challenge the Sentinel!" to enter turn-based combat.
- [ ] **Turn-Based Combat**: Test Blade Strike, Azure Tempest (8 MP), Aegis Guard (+6 MP & damage reduction), Maple Tonic, Retreat, and Victory return to town (Elder Rowan dialogue updates after victory!).
- [ ] **Debug & QoL Keys**: `1` Town, `2` Boss Battle, `3` Full Heal, `4` Toggle WebGL 2 Tilt-Shift Atmosphere, `M` Mute, `H` Controls Help.

---

## 4. Phase 3 Art Upgrade Path (Zero Code Changes!)
When replacing the procedural CC0 starter hamlet & sprites with **Nano Banana 3** outputs:
1. Run `nb3-pixel-scene-craft` (Mode A, 640×360, 9 tiles @ 5.25×) + `pixel-water-and-25d-layers` to produce:
   - `clean_plate.png`
   - `walk_sdf.png`
   - `depth_v2.png`
   - `water_sdf.png`
   Drop them into `godot_project/assets/world/mossbrook/`.
2. Crop a 5.25× Craft Twin patch from `clean_plate.png` and run `nb3-pixel-character-craft` (`iso8`, 512×512, 8×8 grid of 64×64 cells, row order `N, NE, E, SE, S, NW, W, SW`) to replace:
   - `godot_project/assets/sprites/hero_aria_idle.png` & `hero_aria_walk.png`
   - `godot_project/assets/sprites/npc_rowan_idle.png`
   - `godot_project/assets/sprites/boss_ironhorn_idle.png`
3. Re-run `.\scripts\verify.ps1` and `.\scripts\build_web.ps1`.
