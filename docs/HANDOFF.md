# HANDOFF.md — Mossbrook Hamlet Stage A + B Complete & Next-Window Continuation Plan

> **Last Verified**: 2026-12-19 | **Repo**: `E:\project\personaltest` (`https://github.com/duetonever/personaltest`, branch `main`)
> **Engine**: Godot `4.7.1.stable` (`gl_compatibility` / WebGL 2 locked; forward-compatible with `4.8.stable`)

---

## 1. Current Verified State (Stages 0–3 + Stage A + Stage B Complete)

All automated CI gates and live Chrome WebGL 2 E2E checks are **100% GREEN**:
- **Gate 1 (`gdlint 4.8.0`)**: **27/27** GDScript files, **0 issues**
- **Gate 2 (`godot --headless --import`)**: **0 errors** (all world plates & character sheets locked `Lossless`, `mipmaps/generate=false`, `Nearest` filter)
- **Gate 3 (`validate_project.gd`)**: **49/49** project resources loaded (`VALIDATION_OK`)
- **Gate 4 (`GUT 9.6.1`)**: **33/33** tests, **268/268** assertions passed:
  - `tests/test_battle_engine.gd`: 17/17 (2vN speed turn order, Shield/Break, BP Boost, AoE `Glacial Nova` multi-Break, target switch, dead-enemy skip, party heal, dual-hero defeat, Boss P2 telegraph)
  - `tests/test_save_manager.gd`: 3/3 (JSON save/load round-trip, corrupt/missing file resilience, economy/pickups, AudioManager no-op safety)
  - `tests/test_world_contract.gd`: 13/13 (Town + Inn Walk SDF, V2.0 Depth X-Ray, Water SDF, Town↔Inn portals, Maple Cache anti-double-claim, Start Overlay `Continue`/`New Game`, all 6 `mossbrook.dialogue` cues)
- **Single-Threaded WebGL 2 Build (`web/dist/`)**: `index.pck` = **2.41 MB**, `index.wasm` = 37.68 MB, `index.js` = 0.27 MB, `index.html` = 0.01 MB (zero COOP/COEP headers required)
- **Live Chrome WebGL 2 E2E**: **0 console errors, 0 WebGL exceptions** — verified `PixelifySans-Regular.ttf` crisp pixel font, Town↔Inn portal, Innkeeper Tonic shop (`50G -> 25G`), behind-table & chandelier X-Ray occlusion, Bed Rest + IndexedDB Save → Reload → `Continue` restore, and full `2vN` Battle Stage victory (`+80G`).

---

## 2. Architecture & File Ownership Map (For Next Window)

### Core & Autoloads (`godot_project/project.godot`)
- `EventBus` (`core/autoload/event_bus.gd`): `dialogue_requested/started/ended`, `battle_requested/finished`, `scene_change_requested(scene_id, spawn_pos)`, `party_status_changed`, `save_completed`, `toast_requested`, `atmosphere_toggled`, `mute_toggled`, `help_toggled`.
- `GameState` (`core/autoload/game_state.gd`): Dual-hero party (`hero_aria`, `hero_kael`), `party_hp`/`party_mp`, `gold`, `tonic_count`, `boss_defeated`, `opened_pickups`, `current_scene_id`, `player_town_pos/dir`, `buy_tonic(25)`, `heal_party()`, `reset_new_game()`, `apply_party_battle_result()`.
- `SaveManager` (`core/autoload/save_manager.gd`): Persists JSON state to `user://save_slot_1.json` (auto-backed by IndexedDB in WebGL 2).
- `AudioManager` (`core/autoload/audio_manager.gd`): Crossfading looping BGM (`bgm_town.ogg`, `bgm_battle.ogg`) + 7 WebGL 2 `Sample`-safe SFX (`sfx_ui`, `sfx_step`, `sfx_blip`, `sfx_hit`, `sfx_heal`, `sfx_break`, `sfx_victory`).
- `BattleEngine` (`core/battle/battle_engine.gd`, `battle_combatant.gd`, `battle_event.gd`): Pure `RefCounted` `2vN` turn-based engine (zero `SceneTree` coupling).

### Scenes & Dialogue
- `scenes/main.tscn` / `main.gd`: Root coordinator (`town` / `inn` / `battle` fade transitions, Start Overlay `Continue` / `New Game`, `[F5]` Quick Save, `1/2/3/4/M/H` hotkeys).
- `scenes/world/town.tscn` & `scenes/world/inn.tscn`: Pixel Barista V2.0 `SceneLayers25D` maps with `WorldPortal25D` doorway portals, `PartyHudUI` (`scenes/ui/party_hud.tscn`), ambient particles, additive lantern/hearth halos, and `PhantomCamera2D`.
- `scenes/entities/`: `player_25d.gd`, `npc_actor_25d.gd`, `world_pickup_25d.gd`, `world_portal_25d.gd` (all grounded with V2.0 depth-occluded contact shadows).
- `scenes/battle/`: `battle_stage.tscn`, `battle_stage.gd`, `battle_vfx_helper.gd` (`2vN` Turn Order Bar, `[T]` target reticle, dual hero cards, `[B]` Boost, staggered zero-overlap popups).
- `dialogue/mossbrook.dialogue`: 6 cues (`elder_rowan`, `ironhorn_sentinel`, `maple_cache_found`, `maple_cache_empty`, `innkeeper_shop`, `inn_bed_rest`).

### Art, Audio, Font & CI Pipeline
- **World Plates (640×360 lossless)**: `assets/world/mossbrook/{clean_plate,walk_sdf,depth_v2,water_sdf,battle_glade}.png` + `assets/world/inn/{clean_plate,walk_sdf,depth_v2}.png` (reproducible via `assets_pipeline/scripts/import_nb3_scene.py` and `import_nb3_inn.py`).
- **Character Sheets (512×512 `iso8`, `foot_y=57`, 384/384 QC pass)**: `hero_aria_idle`, `hero_aria_walk`, `hero_kael_idle`, `npc_rowan_idle`, `boss_ironhorn_idle`, `enemy_thorn_imp_idle` (pipeline: `assets_pipeline/scripts/import_nb3_chars.py`).
- **UI & Audio**: `assets/fonts/PixelifySans-Regular.ttf` (OFL-1.1) + `assets/ui/storybook_theme.tres`; `assets/audio/` (9 files, 725.5 KB total, generator: `assets_pipeline/scripts/generate_starter_audio.py`).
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

## 4. Next-Window Roadmap (Stage C — Polish, Localization, Mobile & Content Expansion)

Pick up cleanly from commit `HEAD` in the next window in this priority order:

### Milestone C1 — Bilingual Localization (ZH/EN) & Native 10px/12px CJK Pixel Font
1. **Visual Polish Note from Stage A+B Live E2E**: `PixelifySans-Regular.ttf` renders cleanly at 12px+, but looks slightly tight on small 9–10px HP/MP digits inside the 640×360 viewport. Replace or pair it with a true native `10px`/`12px` grid-aligned OFL/CC0 CJK+Latin pixel font (e.g., `Fusion Pixel 12px` or `Ark Pixel 12px` proportional/monospaced) in `godot_project/assets/fonts/` so both small digits and Chinese/English text render razor-sharp with zero tofu boxes.
2. Add `godot_project/localization/strings.csv` + Godot `TranslationServer` toggle (`[EN / 中文]` button on Start Overlay & Pause/Help menu) + Chinese translations for `mossbrook.dialogue`, HUD labels, skill names/descriptions, and battle log templates.
3. Add GUT tests verifying every UI key exists in both `en` and `zh` locales.

### Milestone C2 — Mobile / Touch Browser UX + Full-Loop Game Feel
1. Detect touch/mobile viewports (`DisplayServer.is_touchscreen_available()`) in `Town`/`Inn`/`BattleStage`:
   - Exploration: tap-to-walk (already supported!) + tappable `[Talk]` / `[Enter]` / `[Rest]` floating button near bottom-right when in interact range + tappable `Help` / `Save` / `Mute` icons.
   - Battle: slightly enlarged touch hitboxes and tap-enemy-to-target highlight feedback.
2. Add **Kael's walking follower** in Town/Inn (trailing Aria smoothly along a breadcrumb ring buffer with V2.0 depth occlusion!) or **Equipment / Accessory Shop** at Hearth Inn (e.g., *Maple Charm +5 ATK*, *Frost Ring +10 MP* persisted in `SaveManager`).

### Milestone C3 — 3rd Map ("Morning Cascade Glade") + Reusable 2.5D Prop Prefabs
1. Package reusable 2.5D prop nodes (`scenes/world/prop_25d.gd`) that auto-compute `z_index` & V2.0 depth occlusion from `foot_y`, leveraging `nb3-pixel-scene-craft`'s CC0 assets.
2. Add a north/east trail portal from Mossbrook Hamlet to a 3rd 640×360 map (*Morning Cascade Glade* with a waterfall shrine, roaming random/visible enemy encounter, and second Boss encounter).

---

## 5. Copy-Paste Kickoff Prompt for Next Window

```text
请先阅读 E:\project\personaltest\docs\SPEC.md 和 E:\project\personaltest\docs\HANDOFF.md，运行 `E:\project\personaltest\scripts\doctor.ps1` 和 `verify.ps1` 确认当前 33/33 GUT 基线全绿，然后按 HANDOFF.md 的「Stage C」路线图推进（优先完成 Milestone C1 中英双语本地化与 CJK 像素字体 + Milestone C2 移动端触控适配与 Kael 探索跟随/装备商店）。继续严格遵守 gl_compatibility 锁定、4 层 verify.ps1 门控与实机 WebGL 2 浏览器验收。
```
