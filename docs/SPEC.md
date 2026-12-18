# SPEC.md — Forest Hamlet 2.5D Isometric Pixel RPG Vertical Slice

> **Single Source of Truth (Architecture Decision Record)**
> Every script, scene, shader, asset pipeline tool, and automated test in this repository MUST obey this specification.

---

## 1. Locked Technical Decisions (ADR)

| Dimension | Locked Choice | Rationale (First Principles) |
|---|---|---|
| **Engine Target** | Godot 4.7.1 / 4.8 Standard (GDScript 2.0, strict typing) | Runs natively on local `4.7.1.stable` with matching `web_nothreads_release.zip` and opens seamlessly in `4.8.stable`. |
| **Renderer** | **`gl_compatibility` (WebGL 2)** locked from Day 0 | Desktop F5 matches WebGL 2 1:1. Avoids Forward+-only traps (no native 3D DOF, no HDR Glow dependence). |
| **Visual Pipeline** | **Pixel Barista 2.5D Isometric Layered Architecture** | 640x360 logical viewport (`2:1` isometric, `32.0 ortho-px/m`, `57px` character scale in `64x64` cells). Zero gray-box mismatch. |
| **Occlusion Contract** | **Pixel Barista V2.0 Depth Map (`actor_depth_occlude.gdshader`)** | Lossless Nearest PNG, no mipmaps. `A > 0.5` occluder, `D = R*510 + (B>0.5 ? 1 : 0)`, `G = 0.0` hard wall / `0.5` canopy X-ray / `1.0` ankle foliage. |
| **Navigation Contract** | **Pixel Barista V2.0 Walk SDF (`SceneLayers25D`)** | Lossless Nearest PNG: `R = SDF@128` (`R>=128` walkable, `0.5px` precision), `G = elev_z * 4`, `B = surface_id`. Gradient-normal wall sliding. |
| **Water Contract** | **Stepped 3/7/9 FPS Pixel Water (`pixel_water_25d.gdshader`)** | Driven strictly by `water_map.r` archetype mask (0px dry-land bleed). |
| **Character Format** | **`iso8` 8-direction Sprite Sheet (`512x512`, `64x64` cells, 8 cols x 8 rows)** | Row order locked: `0=N, 1=NE, 2=E, 3=SE, 4=S, 5=NW, 6=W, 7=SW`. Symmetrical design for MVP; replace 1:1 with `nb3-pixel-character-craft` output. |
| **Data Layer** | **Typed Godot `Resource` (`.tres`)** — NO raw JSON dictionaries in gameplay | `UnitData`, `SkillData`, `ItemData`, `EncounterData`. Compile-time and test-time schema safety. |
| **Dialogue System** | **Godot Dialogue Manager (`addons/dialogue_manager`)** | Plain-text `.dialogue` scripts are LLM/Git-friendly and 100% WebGL 2 compatible. |
| **Camera System** | **Phantom Camera 2D (`addons/phantom_camera`)** | Integer-snapped smooth follow, world bounds, battle zoom/shake. |
| **Combat Architecture** | **Pure `RefCounted` `BattleEngine` + Event Stream** | Zero `Node` / `SceneTree` dependency in rules/damage/AI. 100% headless unit-tested via GUT. |
| **Web Export** | **Single-threaded WebGL 2 (`thread_support=false`)** | Zero `SharedArrayBuffer` / COOP / COEP requirement. Web audio uses low-latency `Sample` mode + click-to-start overlay. |

---

## 2. Core Vertical Slice Scope (MVP)

- **World Scene (`scenes/world/town.tscn`)**: *Mossbrook Hamlet* (640x360 2:1 isometric village square with timber inn, arched stone bridge over a flowing creek, lantern posts, overhanging maple canopy for X-Ray occlusion demo, 2 NPCs + 1 roaming/guard Boss trigger).
- **Characters**:
  - Hero: `Aria` (Blade Dancer — Basic Strike, Azure Slash, Guard Stance, Healing Tonic).
  - NPC 1: `Elder Rowan` (Town lore + full HP/MP rest).
  - NPC 2 / Boss Trigger: `Ironhorn Sentinel` (Dialogue choice -> initiates turn-based battle).
- **Battle Scene (`scenes/battle/battle_stage.tscn`)**: Turn-based RPG state machine (`INIT -> PLAYER_TURN -> RESOLVE_PLAYER -> ENEMY_TURN -> RESOLVE_ENEMY -> VICTORY / DEFEAT`), with Tween lunge, `CPUParticles2D` slash/spell VFX, 50ms hitstop, shader hit-flash, camera shake, floating damage numbers, and clean return to town preserving player position.
- **Debug & QoL Hotkeys**:
  - `WASD` / Arrow Keys / Left Click: 8-direction isometric movement (`Shift` to sprint)
  - `E` / `Enter` / `Space`: Interact with nearby NPC & advance dialogue
  - `L`: Cycle Pixel Barista V2.0 Layer Inspector (Off -> Walk SDF -> Depth+XRay -> Water SDF)
  - `1`: Jump to Town Exploration
  - `2`: Jump directly into Boss Battle
  - `3`: Full Heal Party (Debug)
  - `4`: Toggle WebGL2 Tilt-Shift / Warm Atmosphere Overlay
  - `M`: Toggle Mute
  - `H`: Toggle Controls Help Overlay

---

## 3. Strict Coding & Verification Standards

1. **Strict GDScript 2.0**: Every function parameter, return value, and local variable uses explicit types (`:=` or `: Type`). Zero hardcoded magic node paths in cross-scene communication (use `EventBus` autoload and `@export` / `%UniqueName`).
2. **Texture Import Invariants**: Every pixel texture in `godot_project/assets/` MUST have `compress/mode=0` (Lossless), `mipmaps/generate=false`, and `CanvasItem` default texture filter set to `Nearest`.
3. **Mandatory 4-Gate Verification (`scripts/verify.ps1`)**:
   - Gate 1: `gdlint` static analysis
   - Gate 2: `godot --headless --import` (zero errors)
   - Gate 3: `godot --headless --editor --quit-after 2` full script parse & autoload verification (fails on any `SCRIPT ERROR:` / `Parse Error:`)
   - Gate 4: `GUT` headless unit test suite (data integrity, `BattleEngine` state transitions, damage/MP/item/victory/defeat edge cases, Walk SDF contract)
4. **Asset Replacement Contract (Phase 3 Upgrade Path)**:
   - Replacing the starter 640x360 hamlet with Nano Banana 3 art requires ONLY dropping the `nb3-pixel-scene-craft` outputs (`clean_plate.png`, `walk_sdf.png`, `depth_v2.png`, `water_sdf.png`) into `godot_project/assets/world/mossbrook/` and `nb3-pixel-character-craft` `512x512` sheets into `godot_project/assets/sprites/`. Zero gameplay code changes required.

---

## 4. State Flow

```text
[Click-to-Start Overlay (Web Audio Unlock)]
                   |
                   v
       [Town Exploration (2.5D)] <-----------------------+
            |             |                              |
   (Interact NPC 1)  (Interact Boss / Key 2)             |
            v             v                              |
   [Dialogue Manager]  [Dialogue Choice]                 |
     (Lore / Heal)        |-- "Not yet" -----------------+
                          |-- "Challenge!"               |
                                 v                       |
                    [Battle Stage (Turn-Based)]          |
                                 |                       |
                    (Victory / Defeat / Retreat) --------+
```
