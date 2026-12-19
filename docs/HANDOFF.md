# HANDOFF.md — Mossbrook Hamlet Stage C (C1 + C2 + C3) Complete & Next-Window Continuation Plan

> **Last Verified**: 2026-12-19 | **Repo**: `E:\project\personaltest` (`https://github.com/duetonever/personaltest`, branch `main`)
> **Engine**: Godot `4.7.1.stable` (`gl_compatibility` / WebGL 2 locked; forward-compatible with `4.8.stable`)

---

## 1. Current Verified State (Stages 0–3 + Stage A + Stage B + Full Stage C [C1 + C2 + C3] Complete)

All automated CI gates and live Chrome WebGL 2 E2E checks are **100% GREEN**:
- **Gate 1 (`gdlint 4.8.0`)**: **32/32** GDScript files, **0 issues**
- **Gate 2 (`godot --headless --import`)**: **0 errors** (all world plates for `mossbrook`, `inn`, `glade` & character sheets locked `Lossless`, `mipmaps/generate=false`, `Nearest` filter; `fusion-pixel-12px-proportional-zh_hans.ttf` locked crisp pixel import `antialiasing=0`, `hinting=0`, `subpixel_positioning=0`)
- **Gate 3 (`validate_project.gd`)**: **59/59** project resources loaded (`VALIDATION_OK`)
- **Gate 4 (`GUT 9.6.1`)**: **42/42** tests, **1,081/1,081** assertions passed:
  - `tests/test_battle_engine.gd`: 17/17 (2vN speed turn order, Shield/Break, BP Boost, AoE `Glacial Nova` multi-Break, target switch, dead-enemy skip, party heal, dual-hero defeat, Boss P2 telegraph)
  - `tests/test_localization_and_stage_c.gd`: 5/5 (100% `en` + `zh` translation coverage, `Fusion Pixel 12px` font binding, Hearth Inn equipment bonuses, `Follower25D`, `PartyHUD` QuickBar & contextual `ActionButton`)
  - `tests/test_milestone_c3.gd`: 4/4 (`Prop25D` auto `z_index` / V2.0 depth binding / `ContactShadow`, `town.tscn` `GladeTrailPortal` + `glade.tscn` 3rd map Walk SDF / Depth V2 / Water SDF / `KaelFollower`, `Cascade Warden` 4-Shield 2nd Boss & `Glade Patrol` encounter + `SaveManager` `"glade"` persistence, C3 `en`/`zh` localization)
  - `tests/test_save_manager.gd`: 3/3 (JSON save/load round-trip, corrupt/missing file resilience, economy/pickups, AudioManager no-op safety)
  - `tests/test_world_contract.gd`: 13/13 (Town + Inn Walk SDF, V2.0 Depth X-Ray, Water SDF, Town↔Inn portals, Maple Cache anti-double-claim, Start Overlay `Continue`/`New Game`, all `mossbrook.dialogue` cues)
- **Single-Threaded WebGL 2 Build (`web/dist/`)**: `index.pck` = **9.62 MB**, `index.wasm` = **37.68 MB**, `index.js` = **0.27 MB**, `index.html` = **0.01 MB** — total **47.58 MB** (zero COOP/COEP headers required)
- **Live Chrome WebGL 2 E2E**: **0 console errors, 0 console warnings, 0 WebGL exceptions** (`OpenGL ES 3.0 / WebGL 2.0 Chromium`, Emscripten 4.0.20 single-threaded).

---

## 2. Architecture & File Ownership Map (For Next Window)

### Core & Autoloads (`godot_project/project.godot`)
- `EventBus` (`core/autoload/event_bus.gd`): `dialogue_requested/started/ended`, `battle_requested/finished`, `scene_change_requested(scene_id, spawn_pos)`, `party_status_changed`, `save_completed`, `toast_requested`, `atmosphere_toggled`, `mute_toggled`, `help_toggled`, `locale_changed(locale)`, `context_action_changed(visible, label_key)`.
- `GameState` (`core/autoload/game_state.gd`): Dual-hero party (`hero_aria`, `hero_kael`), `party_hp`/`party_mp`, `gold`, `tonic_count`, `owned_accessories` (`maple_charm` +5 ATK / 35G, `frost_ring` +10 Max MP / 40G), `current_locale` (`en` / `zh`), `boss_defeated`, `glade_patrol_cleared`, `cascade_boss_defeated`, `opened_pickups`, `current_scene_id` (`"town"` | `"inn"` | `"glade"`), `start_boss_battle(encounter_id)`, `apply_party_battle_result(..., victory_flag)`.
- `SaveManager` (`core/autoload/save_manager.gd`): `SAVE_VERSION = 2` (persists `owned_accessories`, `locale`, `glade_patrol_cleared`, `cascade_boss_defeated`, `current_scene_id` including `"glade"`, backward-compatible with v1 saves) to `user://save_slot_1.json` (auto-backed by IndexedDB in WebGL 2).
- `AudioManager` (`core/autoload/audio_manager.gd`): Crossfading looping BGM (`bgm_town.ogg`, `bgm_battle.ogg`) + 7 WebGL 2 `Sample`-safe SFX.
- `BattleEngine` (`core/battle/battle_engine.gd`, `battle_combatant.gd`, `battle_event.gd`): Pure `RefCounted` `2vN` turn-based engine (zero `SceneTree` coupling), with `apply_party_bonuses()`.

### Localization & Typography
- `godot_project/localization/strings.csv` (+ `.en.translation` & `.zh.translation` registered in `project.godot`): 110+ keys covering UI, HUD, Help, Toasts, Skills (`Tidal Surge` included), Battle Log, Accessories, and all `DLG_*` dialogue lines.
- `godot_project/assets/fonts/fusion-pixel-12px-proportional-zh_hans.ttf` (`v2026.11.10`, SIL OFL-1.1, `assets_pipeline/scripts/fetch_cjk_pixel_font.py`) bound as 12px default font in `assets/ui/storybook_theme.tres`.

### Scenes, Prefabs & Encounters
- `scenes/main.tscn` / `main.gd`: Root coordinator (`town` ↔ `inn` ↔ `glade` ↔ `battle` fade transitions, Start Overlay `Continue` / `New Game` / `[EN / 中文]`, `[F5]` Quick Save, `1/2/3/4/M/H` hotkeys).
- `scenes/world/prop_25d.gd`: Reusable `Prop25D` prefab (auto `z_index` from `foot_y`, V2.0 depth occlusion shader, grounded `ContactShadow`, optional WebGL 2-safe additive glow, custom `Texture2D` or procedural presets: `stone_lantern`, `waterfall_shrine`, `crystal_cairn`, `maple_boulder`).
- `scenes/world/town.tscn`, `inn.tscn`, `glade.tscn`: Pixel Barista V2.0 `SceneLayers25D` maps with `WorldPortal25D` doorways/trails, `Follower25D` (Kael), `PartyHudUI` (mobile `QuickBar` + contextual `ActionButton`), ambient particles, additive glows, and `PhantomCamera2D`.
- `data/encounters/`: `ironhorn_duel.tres` (Town Boss, 80G), `glade_imp_patrol.tres` (Glade roaming patrol, 45G), `cascade_warden_trial.tres` (Morning Cascade Glade 2nd Boss `boss_cascade_warden.tres` with 4 Shields & `tidal_surge.tres`, 120G).
- `dialogue/mossbrook.dialogue`: Localized cues (`elder_rowan`, `ironhorn_sentinel`, `maple_cache_found/empty`, `innkeeper_shop`, `inn_bed_rest`, `glade_patrol_imp`, `cascade_warden`).

### Art, Audio & CI Pipeline
- **World Plates (640×360 lossless)**: `assets/world/mossbrook/`, `assets/world/inn/`, and `assets/world/glade/{clean_plate,walk_sdf,depth_v2,water_sdf,battle_cascade}.png` (reproducible via `assets_pipeline/scripts/generate_glade_world.py`).
- **Character Sheets (512×512 `iso8`, `foot_y=57`, 384/384 QC pass)**: `hero_aria_idle/walk`, `hero_kael_idle`, `npc_rowan_idle`, `boss_ironhorn_idle`, `enemy_thorn_imp_idle`.
- **CI & GitHub Pages**: `.github/workflows/ci-and-pages.yml` (auto-runs `gdlint` + `--import` + `validate_project.gd` + GUT + WebGL 2 build + `deploy-pages@v4` on push to `main`).

---

## 3. Essential Commands (Windows PowerShell)

```powershell
Set-Location E:\project\personaltest

# Check environment (auto-detects Godot 4.8 -> 4.7.1 + E:\project\_godot_templates)
.\scripts\doctor.ps1

# Mandatory 4-Gate Verification (run after EVERY code/asset edit)
.\scripts\verify.ps1

# Build & validate single-threaded WebGL 2 release bundle
.\scripts\build_web.ps1

# Push local commits to GitHub (triggers CI & GitHub Pages)
git push origin main
```

---

## 4. Next-Window Roadmap (Stage D — Audio Polish, Dedicated Boss Art & Progression Loop)

- [x] **Stage C (C1 + C2 + C3)**: Bilingual ZH/EN + `Fusion Pixel 12px`, Mobile Touch UX, Kael `Follower25D`, Hearth Inn Equipment Shop, `Prop25D` prefabs, and 3rd Map "Morning Cascade Glade" + 2nd Boss (`Cascade Warden`).
- [ ] **Milestone D1 — Dedicated Glade BGM & Cascade Warden Custom Sprite**: Add a calm waterfall-shrine BGM track (`bgm_glade.ogg`) and a bespoke 512×512 `iso8` sprite sheet for `Cascade Warden`.
- [ ] **Milestone D2 — Quest Log / Objective Tracker & XP/Leveling**: Add a compact bilingual Quest Banner (Town Boss → Inn Gear → Cascade Warden) and post-battle XP/Level-up growth persisted in `SaveManager`.

---

## 5. Copy-Paste Kickoff Prompt for Next Window

```text
请先阅读 E:\project\personaltest\docs\SPEC.md 和 E:\project\personaltest\docs\HANDOFF.md，运行 `E:\project\personaltest\scripts\doctor.ps1` 和 `verify.ps1` 确认当前 42/42 GUT 基线全绿，然后按 HANDOFF.md 的「Stage D」路线图推进（优先完成 Milestone D1 晨瀑林地专属 BGM 与 Cascade Warden 独立精灵图 + Milestone D2 双语任务追踪栏与战后经验升级系统）。继续严格遵守 gl_compatibility 锁定、4 层 verify.ps1 门控与实机 WebGL 2 浏览器验收。
```
