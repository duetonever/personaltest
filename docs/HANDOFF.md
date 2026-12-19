# HANDOFF.md — Mossbrook Hamlet Stage C (C1 + C2) Complete & Next-Window Continuation Plan

> **Last Verified**: 2026-12-19 | **Repo**: `E:\project\personaltest` (`https://github.com/duetonever/personaltest`, branch `main`)
> **Engine**: Godot `4.7.1.stable` (`gl_compatibility` / WebGL 2 locked; forward-compatible with `4.8.stable`)

---

## 1. Current Verified State (Stages 0–3 + Stage A + Stage B + Stage C [C1 + C2] Complete)

All automated CI gates and live Chrome WebGL 2 E2E checks are **100% GREEN**:
- **Gate 1 (`gdlint 4.8.0`)**: **29/29** GDScript files, **0 issues**
- **Gate 2 (`godot --headless --import`)**: **0 errors** (all world plates & character sheets locked `Lossless`, `mipmaps/generate=false`, `Nearest` filter; `fusion-pixel-12px-proportional-zh_hans.ttf` locked crisp pixel import `antialiasing=0`, `hinting=0`, `subpixel_positioning=0`)
- **Gate 3 (`validate_project.gd`)**: **51/51** project resources loaded (`VALIDATION_OK`)
- **Gate 4 (`GUT 9.6.1`)**: **38/38** tests, **894/894** assertions passed:
  - `tests/test_battle_engine.gd`: 17/17 (2vN speed turn order, Shield/Break, BP Boost, AoE `Glacial Nova` multi-Break, target switch, dead-enemy skip, party heal, dual-hero defeat, Boss P2 telegraph)
  - `tests/test_localization_and_stage_c.gd`: 5/5 (100% `en` + `zh` translation coverage across all 90+ `strings.csv` keys & dialogue IDs, `GameState` locale switch + `Maple Charm`/`Frost Ring` equipment bonuses, `SaveManager` v2 persistence & v1 backward compatibility, `Follower25D` breadcrumb trailing, `PartyHUD` QuickBar & contextual `ActionButton`)
  - `tests/test_save_manager.gd`: 3/3 (JSON save/load round-trip, corrupt/missing file resilience, economy/pickups, AudioManager no-op safety)
  - `tests/test_world_contract.gd`: 13/13 (Town + Inn Walk SDF, V2.0 Depth X-Ray, Water SDF, Town↔Inn portals, Maple Cache anti-double-claim, Start Overlay `Continue`/`New Game`, all `mossbrook.dialogue` cues)
- **Single-Threaded WebGL 2 Build (`web/dist/`)**: `index.pck` = **9.40 MB** (includes native CJK+Latin pixel font), `index.wasm` = **37.68 MB**, `index.js` = **0.27 MB**, `index.html` = **0.01 MB** — total **47.36 MB** (zero COOP/COEP headers required)
- **Live Chrome WebGL 2 E2E**: **0 console errors, 0 console warnings, 0 WebGL exceptions** (`OpenGL ES 3.0 / WebGL 2.0 Chromium`, Emscripten 4.0.20 single-threaded) — verified live `1280×720` rendering, Start Overlay `EN ↔ 中文` toggle (`2.935%` UI pixel diff), Start → Mossbrook Hamlet transition, and in-game HUD/locale toggle.

---

## 2. Architecture & File Ownership Map (For Next Window)

### Core & Autoloads (`godot_project/project.godot`)
- `EventBus` (`core/autoload/event_bus.gd`): `dialogue_requested/started/ended`, `battle_requested/finished`, `scene_change_requested(scene_id, spawn_pos)`, `party_status_changed`, `save_completed`, `toast_requested`, `atmosphere_toggled`, `mute_toggled`, `help_toggled`, `locale_changed(locale)`, `context_action_changed(visible, label_key)`.
- `GameState` (`core/autoload/game_state.gd`): Dual-hero party (`hero_aria`, `hero_kael`), `party_hp`/`party_mp`, `gold`, `tonic_count`, `owned_accessories` (`maple_charm` +5 ATK / 35G, `frost_ring` +10 Max MP / 40G), `locale` (`en` / `zh`), `boss_defeated`, `opened_pickups`, `current_scene_id`, `player_town_pos/dir`, `buy_tonic(25)`, `buy_accessory()`, `heal_party()`, `set_locale()`, `reset_new_game()`, `apply_party_battle_result()`.
- `SaveManager` (`core/autoload/save_manager.gd`): `SAVE_VERSION = 2` (persists `owned_accessories` & `locale` alongside v1 fields, backward-compatible with v1 saves) to `user://save_slot_1.json` (auto-backed by IndexedDB in WebGL 2).
- `AudioManager` (`core/autoload/audio_manager.gd`): Crossfading looping BGM (`bgm_town.ogg`, `bgm_battle.ogg`) + 7 WebGL 2 `Sample`-safe SFX (`sfx_ui`, `sfx_step`, `sfx_blip`, `sfx_hit`, `sfx_heal`, `sfx_break`, `sfx_victory`).
- `BattleEngine` (`core/battle/battle_engine.gd`, `battle_combatant.gd`, `battle_event.gd`): Pure `RefCounted` `2vN` turn-based engine (zero `SceneTree` coupling), with `apply_party_bonuses()` applying `Maple Charm` (+5 ATK) and `Frost Ring` (+10 Max MP) at battle setup.

### Localization & Typography
- `godot_project/localization/strings.csv` (+ generated `.en.translation` & `.zh.translation` registered in `project.godot`): 90+ keys covering UI, HUD, Help, Toasts, Skills, Battle Log, Accessories, and `DLG_*` dialogue lines.
- `godot_project/assets/fonts/fusion-pixel-12px-proportional-zh_hans.ttf` (`v2026.11.10`, SIL OFL-1.1, reproducible via `assets_pipeline/scripts/fetch_cjk_pixel_font.py`) bound as 12px default font in `assets/ui/storybook_theme.tres`.

### Scenes & Dialogue
- `scenes/main.tscn` / `main.gd`: Root coordinator (`town` / `inn` / `battle` fade transitions, Start Overlay `Continue` / `New Game` / `[EN / 中文]` toggle, `[F5]` Quick Save, `1/2/3/4/M/H` hotkeys).
- `scenes/world/town.tscn` & `scenes/world/inn.tscn`: Pixel Barista V2.0 `SceneLayers25D` maps with `WorldPortal25D` doorway portals, `Follower25D` (Kael trailing Aria via breadcrumb ring buffer with V2.0 depth/X-Ray occlusion), `PartyHudUI` (`scenes/ui/party_hud.tscn` with top-right `Save`/`Mute`/`中文`/`Help` `QuickBar` + bottom-right contextual `ActionButton`), ambient particles, additive lantern/hearth halos, and `PhantomCamera2D`.
- `scenes/entities/`: `player_25d.gd` (keyboard + tap-to-walk), `follower_25d.gd` (Kael follower), `npc_actor_25d.gd`, `world_pickup_25d.gd`, `world_portal_25d.gd` (all grounded with V2.0 depth-occluded contact shadows).
- `scenes/battle/`: `battle_stage.tscn`, `battle_stage.gd`, `battle_vfx_helper.gd` (`2vN` Turn Order Bar, `[T]` target reticle + 38px touch tap-to-target with pulse highlight, enlarged touch hitboxes on touch devices, dual hero cards, `[B]` Boost, staggered zero-overlap popups).
- `dialogue/mossbrook.dialogue`: Localized cues (`elder_rowan`, `ironhorn_sentinel`, `maple_cache_found`, `maple_cache_empty`, `innkeeper_shop` with Tonic + `Maple Charm` + `Frost Ring`, `inn_bed_rest`) with `[ID:DLG_*]` keys.

### Art, Audio & CI Pipeline
- **World Plates (640×360 lossless)**: `assets/world/mossbrook/{clean_plate,walk_sdf,depth_v2,water_sdf,battle_glade}.png` + `assets/world/inn/{clean_plate,walk_sdf,depth_v2}.png` (reproducible via `assets_pipeline/scripts/import_nb3_scene.py` and `import_nb3_inn.py`).
- **Character Sheets (512×512 `iso8`, `foot_y=57`, 384/384 QC pass)**: `hero_aria_idle`, `hero_aria_walk`, `hero_kael_idle`, `npc_rowan_idle`, `boss_ironhorn_idle`, `enemy_thorn_imp_idle` (pipeline: `assets_pipeline/scripts/import_nb3_chars.py`).
- **Audio & Credits**: `assets/audio/` (9 files, 725.5 KB total, generator: `assets_pipeline/scripts/generate_starter_audio.py`); `CREDITS.md` updated with Fusion Pixel Font OFL-1.1 attribution.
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

# Serve locally in browser
python -m http.server 8000 --bind 127.0.0.1 --directory web\dist
```

> **One-Time GitHub Pages Toggle**: In GitHub repo `duetonever/personaltest` → **Settings → Pages → Build and deployment → Source**, choose **GitHub Actions**. After that, every push to `main` publishes the live playable WebGL 2 build automatically at `https://duetonever.github.io/personaltest/`.

---

## 4. Next-Window Roadmap (Stage C — Remaining Milestone C3)

### Completed in Stage C
- [x] **Milestone C1**: Bilingual Localization (`en`/`zh`) via `strings.csv` + `TranslationServer` + `[EN / 中文]` toggles + native `Fusion Pixel 12px Proportional zh_hans` (OFL-1.1) font + GUT locale coverage tests.
- [x] **Milestone C2**: Mobile/touch browser UX (tap-to-walk, contextual `ActionButton`, `QuickBar`, enlarged battle touch hitboxes & tap-to-target highlight) + **Kael `Follower25D`** in Town & Inn + **Hearth Inn Equipment Shop** (`Maple Charm` +5 ATK / `Frost Ring` +10 Max MP) persisted in `SaveManager` v2 and applied in `BattleEngine`.

### Next Up: Milestone C3 — 3rd Map ("Morning Cascade Glade") + Reusable 2.5D Prop Prefabs
1. **Reusable 2.5D Prop Prefabs (`scenes/world/prop_25d.gd`)**:
   - Package reusable 2.5D prop nodes that auto-compute `z_index`, V2.0 depth occlusion, and grounded contact shadows from `foot_y`, leveraging `nb3-pixel-scene-craft` CC0 assets.
2. **3rd 640×360 Map ("Morning Cascade Glade", `scenes/world/glade.tscn` / `glade.gd`)**:
   - Add a north/east trail `WorldPortal25D` from Mossbrook Hamlet to *Morning Cascade Glade* (clean plate + Walk SDF + V2.0 Depth + Water SDF for the waterfall shrine).
   - Add a roaming/visible enemy encounter and a **second Boss encounter** (with bilingual `en`/`zh` dialogue, skills, and battle log entries + GUT contract tests).
   - Support `Follower25D` (Kael), mobile touch controls, and `SaveManager` persistence in the new map.

---

## 5. Copy-Paste Kickoff Prompt for Next Window

```text
请先阅读 E:\project\personaltest\docs\SPEC.md 和 E:\project\personaltest\docs\HANDOFF.md，运行 `E:\project\personaltest\scripts\doctor.ps1` 和 `verify.ps1` 确认当前 38/38 GUT 基线全绿，然后按 HANDOFF.md 的「Milestone C3」路线图推进（封装可复用的 `prop_25d.gd` 2.5D 景物预制件 + 新增第 3 张 640×360 地图「Morning Cascade Glade」含瀑布神龛、巡逻敌怪与第二场 Boss 战，并同步中英双语文本与 GUT 契约测试）。继续严格遵守 gl_compatibility 锁定、4 层 verify.ps1 门控与实机 WebGL 2 浏览器验收。
```
