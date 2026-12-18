# Mossbrook Hamlet — Godot 4 + Pixel Barista 2.5D Isometric Pixel RPG Vertical Slice

An actionable, verification-gated 2.5D isometric turn-based RPG vertical slice built on **Godot 4 (`gl_compatibility` / WebGL 2)** and the **Pixel Barista V2.0** layered pixel-art architecture.

## Highlights
- **Pixel Barista V2.0 2.5D Pipeline**: 640×360 2:1 isometric world with continuous Walk SDF wall-sliding, bridge elevation, V2.0 Depth Occlusion + Witchbrook 2×2 Bayer Canopy X-Ray silhouette (`actor_depth_occlude.gdshader`), and 3/7/9 FPS stepped pixel water (`pixel_water_25d.gdshader`).
- **Battle-Tested High-Star Godot Addons**:
  - `Dialogue Manager` (`nathanhoad/godot_dialogue_manager`) for branching `.dialogue` NPC conversations
  - `Phantom Camera` (`ramokz/phantom-camera`) for smooth bounded camera follow
  - `GUT` (`bitwes/Gut`) + `gdlint` (`Scony/godot-gdscript-toolkit`) for 4-gate automated CI/local verification
- **Pure-Logic `BattleEngine`**: Zero `SceneTree` coupling — 100% deterministic turn-based rules verified headlessly in < 0.5s, driving a WebGL 2-safe presentation stage (Tween lunges, `CPUParticles2D`, hitstop, hit-flash shader, camera shake, floating damage numbers).
- **Single-Threaded WebGL 2 Ready**: Locked to `gl_compatibility`, `thread_support=false` (zero COOP/COEP headers required), low-latency `Sample` WAV audio, and a click-to-start AudioContext unlock gate.

## Quick Start (Windows PowerShell)
```powershell
# 1. Check environment
.\scripts\doctor.ps1

# 2. Run 4-gate verification (gdlint + headless import + full resource load + GUT unit tests)
.\scripts\verify.ps1

# 3. Export single-threaded WebGL 2 release bundle
.\scripts\build_web.ps1

# 4. Serve locally in browser
python -m http.server 8000 --bind 127.0.0.1 --directory web\dist
```

See [docs/SPEC.md](docs/SPEC.md) for the locked Architecture Decision Record and [docs/HANDOFF.md](docs/HANDOFF.md) for the regression checklist and Nano Banana 3 art swap guide.
