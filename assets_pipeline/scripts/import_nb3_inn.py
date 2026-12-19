"""
import_nb3_inn.py — Nano Banana 3 -> Pixel Barista V2.0 640x360 Mossbrook Hearth Inn Importer.

Downsamples high-res 16:9 Nano Banana interior artwork (`nb3_inn_clean_plate_raw.png`)
into crisp 640x360 storybook-ink pixel art (`#2b1d20` ink, 0 pure black), aligns
continuous V2.0 `walk_sdf.png` and `depth_v2.png` (hard `G=0` walls/counter/table/bed +
`G=128` Witchbrook X-Ray overhead ceiling rafter & wrought-iron chandelier), updates
`scene_meta.json`, and renders 2x QA overlays + before/after comparison boards.

Usage:
  E:\\project\\personaltest\\.venv\\Scripts\\python.exe assets_pipeline/scripts/import_nb3_inn.py ^
    --raw assets_pipeline/art_work/inn/nb3_inn_clean_plate_raw.png
"""
from __future__ import annotations

import argparse
from collections import deque
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageDraw

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import import_nb3_scene as base_imp  # Reuse crash-proof Felzenszwalb EDT & median downsampler

REPO_ROOT = Path(__file__).resolve().parents[2]
ART_INN_DIR = REPO_ROOT / "assets_pipeline" / "art_work" / "inn"
WORLD_INN_DIR = REPO_ROOT / "godot_project" / "assets" / "world" / "inn"

W, H = 640, 360


def _poly_mask(pts: list[tuple[int, int]]) -> np.ndarray:
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return np.array(m) > 0


def _stamp_depth(depth_arr: np.ndarray, mask: np.ndarray, sort_d: int, tag_g: int) -> None:
    sort_d = max(0, min(511, int(sort_d)))
    r_val = sort_d // 2
    b_val = 255 if (sort_d % 2 == 1) else 0
    depth_arr[mask] = (r_val, tag_g, b_val, 255)


def _largest_component_containing(mask: np.ndarray, seed: tuple[int, int]) -> np.ndarray:
    h, w = mask.shape
    sx, sy = seed
    if not mask[sy, sx]:
        return mask
    out = np.zeros_like(mask)
    q: deque[tuple[int, int]] = deque([(sx, sy)])
    out[sy, sx] = True
    while q:
        cx, cy = q.popleft()
        for nx, ny in ((cx - 1, cy), (cx + 1, cy), (cx, cy - 1), (cx, cy + 1)):
            if 0 <= nx < w and 0 <= ny < h and mask[ny, nx] and not out[ny, nx]:
                out[ny, nx] = True
                q.append((nx, ny))
    return out


def build_inn_layers(clean_rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray, dict]:
    """
    Build Pixel Barista V2.0 `walk_sdf.png` and `depth_v2.png` for Mossbrook Hearth Inn.
    """
    yy, xx = np.mgrid[0:H, 0:W]
    r = clean_rgb[:, :, 0].astype(np.float32)
    g = clean_rgb[:, :, 1].astype(np.float32)
    b = clean_rgb[:, :, 2].astype(np.float32)

    # 1. Walkable Interior Floor Diamond (aligned to exact painted baseboards in grid_audit_inn.png!)
    walk_img = Image.new("L", (W, H), 0)
    wdraw = ImageDraw.Draw(walk_img)
    # Exact painted oak floor diamond: N=(320,114), E=(540,224), S=(320,334), W=(102,224)
    wdraw.polygon([(320, 114), (540, 224), (320, 334), (102, 224)], fill=255)
    # Protruding wooden exit doorway threshold step at bottom-left (covers exit=(176,272))
    wdraw.polygon([(134, 260), (206, 224), (242, 246), (174, 286)], fill=255)

    # Carve out solid furniture & hearth footprints matching exact painted bases:
    # - Stone fireplace hearth base on NW wall (x=126..204, y=166..218)
    wdraw.polygon([(122, 198), (196, 162), (208, 174), (144, 218)], fill=0)
    # - Oak tavern counter footprint (x=224..320, y=144..206; leaves (248,202) open in front!)
    wdraw.polygon([(224, 178), (298, 142), (322, 154), (254, 196), (224, 194)], fill=0)
    # - Center-right oak dining table + benches footprint (x=358..448, y=194..260)
    #   Leaves wide walkable corridor BEHIND table (y~162..192) AND IN FRONT (y~262..312)!
    wdraw.polygon([(358, 232), (378, 212), (414, 194), (448, 220), (446, 240), (406, 262), (358, 242)], fill=0)
    # - Far-right cozy timber resting bed footprint (x=456..536, y=184..242; leaves (476,196) open beside bed!)
    wdraw.polygon([(456, 208), (488, 194), (536, 218), (492, 244), (456, 226)], fill=0)

    walkable_bool = np.array(walk_img) > 0
    walkable_bool[:20, :] = False
    walkable_bool[H - 18 :, :] = False
    walkable_bool[:, :20] = False
    walkable_bool[:, W - 20 :] = False

    # Guarantee single connected walkable floor anchored at player spawn (196, 260)
    walkable_bool = _largest_component_containing(walkable_bool, (196, 260))

    dist_in = base_imp.edt_2d(~walkable_bool)
    dist_out = base_imp.edt_2d(walkable_bool)
    sdf = np.where(walkable_bool, dist_in, -dist_out)
    r_sdf = np.clip(np.round(128.0 + sdf * 2.0), 0, 255).astype(np.uint8)
    g_elev = np.zeros((H, W), dtype=np.uint8)
    # Surface ID: 40 = warm timber oak floorboards, 120 = woven welcome rug
    rug_mask = _poly_mask([(154, 254), (206, 228), (244, 247), (192, 273)])
    b_surf = np.where(walkable_bool & rug_mask, 120, np.where(walkable_bool, 40, 0)).astype(np.uint8)
    walk_rgba = np.stack([r_sdf, g_elev, b_surf, np.full((H, W), 255, dtype=np.uint8)], axis=-1)

    # 2. V2.0 Depth Occlusion Map
    depth_arr = np.zeros((H, W, 4), dtype=np.uint8)

    # 2a. Back cutaway walls & stone hearth chimney (hard solid G=0 behind floor)
    nw_wall = _poly_mask([(88, 142), (320, 26), (320, 114), (96, 224), (88, 220)])
    ne_wall = _poly_mask([(320, 26), (552, 142), (544, 224), (320, 114)])
    _stamp_depth(depth_arr, nw_wall, sort_d=132, tag_g=0)
    _stamp_depth(depth_arr, ne_wall, sort_d=132, tag_g=0)

    hearth_mask = _poly_mask([(126, 134), (192, 100), (208, 108), (208, 182), (192, 176), (126, 214)])
    _stamp_depth(depth_arr, hearth_mask, sort_d=186, tag_g=0)

    # 2b. Oak Tavern Counter (hard solid G=0, sort_d=194 -> occludes Innkeeper at y=170, Aria stands in front at y=202!)
    counter_mask = _poly_mask([(224, 176), (298, 140), (322, 152), (322, 170), (248, 206), (224, 194)])
    _stamp_depth(depth_arr, counter_mask, sort_d=194, tag_g=0)

    # 2c. Far-Right Timber Resting Bed (exact painted bed bounds x=454..536, y=176..244, sort_d=238)
    bed_mask = _poly_mask([(454, 204), (504, 178), (536, 194), (536, 220), (492, 244), (454, 226)])
    _stamp_depth(depth_arr, bed_mask, sort_d=238, tag_g=0)

    # 2d. Center-Right Oak Dining Table & Benches (KEY 2.5D OCCLUSION DEMO! Hard solid G=0, sort_d=254)
    # Aria walking behind at y=172..194 is occluded behind the oak table; walking in front at y=262+ renders cleanly in front!
    table_mask = _poly_mask([
        (378, 206), (414, 190), (428, 196), (448, 220), (446, 240), (406, 262), (358, 242), (358, 228),
    ])
    _stamp_depth(depth_arr, table_mask, sort_d=254, tag_g=0)

    # 2e. Overhead Cutaway Ceiling Rafter Beam + Hanging Wrought-Iron Candle Chandelier (G=128 Witchbrook X-Ray!)
    beam_poly = _poly_mask([(222, 76), (238, 69), (430, 165), (414, 184), (222, 88)])
    # Artwork-aware chandelier extraction strictly outside counter_mask so tavern counter stays 100% hard G=0!
    chand_ring_roi = (xx >= 298) & (xx <= 352) & (yy >= 164) & (yy <= 210)
    chand_chain_roi = (xx >= 318) & (xx <= 332) & (yy >= 132) & (yy <= 172)
    chand_roi = (chand_ring_roi | chand_chain_roi) & (~counter_mask)
    is_dark_iron = (r < 118.0) & (g < 102.0) & (b < 104.0)
    is_candle_flame = (r > 205.0) & (g > 175.0) & (b > 95.0)
    is_chand_px = chand_roi & (is_dark_iron | is_candle_flame)
    is_chand_px = base_imp._close3(is_chand_px, iters=1) & chand_roi
    overhead_xray = beam_poly | is_chand_px
    # Keep sort_d=268 so walking across the center tavern floor (y=190..265) triggers 2x2 Bayer X-Ray!
    _stamp_depth(depth_arr, overhead_xray, sort_d=268, tag_g=128)

    stats = verify_inn_contracts(walk_rgba, depth_arr)
    return walk_rgba, depth_arr, stats


def verify_inn_contracts(walk_rgba: np.ndarray, depth_arr: np.ndarray) -> dict:
    """Assert every Mossbrook Hearth Inn V2.0 contract & anchor."""
    def walk_sdf_at(x: int, y: int) -> float:
        return (float(walk_rgba[y, x, 0]) - 128.0) * 0.5

    assert walk_rgba.shape == (H, W, 4)
    assert depth_arr.shape == (H, W, 4)

    r_vals = walk_rgba[:, :, 0]
    assert np.any((r_vals >= 4) & (r_vals <= 124)) and np.any((r_vals >= 132) & (r_vals <= 251)), "Not continuous SDF!"

    # All player-reachable anchors MUST be walkable in the single connected main floor!
    assert walk_sdf_at(196, 260) >= 1.6, f"Spawn (196,260) blocked: sdf={walk_sdf_at(196,260)}"
    assert walk_sdf_at(176, 272) >= 0.5, f"Exit portal (176,272) too far: sdf={walk_sdf_at(176,272)}"
    assert walk_sdf_at(248, 202) >= 1.6, f"Counter interact (248,202) blocked: sdf={walk_sdf_at(248,202)}"
    assert walk_sdf_at(476, 196) >= 1.6, f"Bed interact (476,196) blocked: sdf={walk_sdf_at(476,196)}"
    # Behind-table & in-front-of-table paths must BOTH be walkable!
    assert walk_sdf_at(388, 182) >= 1.6, f"Behind-table aisle (388,182) blocked: sdf={walk_sdf_at(388,182)}"
    assert walk_sdf_at(404, 274) >= 1.6, f"Front-of-table aisle (404,274) blocked: sdf={walk_sdf_at(404,274)}"
    # Solid obstacles must NOT be walkable
    assert walk_sdf_at(404, 232) < 0.0, f"Dining table center (404,232) walkable: sdf={walk_sdf_at(404,232)}"
    assert walk_sdf_at(268, 170) < 0.0, f"Counter body (268,170) walkable: sdf={walk_sdf_at(268,170)}"
    assert walk_sdf_at(40, 40) < 0.0, f"Exterior void (40,40) walkable"

    # Depth V2.0 contracts: dining table hard G=0, overhead chandelier/beam X-ray G=128
    c_tbl = depth_arr[232, 404]
    assert c_tbl[3] > 128 and c_tbl[1] == 0, f"Dining table (404,232) not hard occluder: {c_tbl}"
    c_beam = depth_arr[120, 300]
    assert c_beam[3] > 128 and 115 <= c_beam[1] <= 140, f"Overhead beam (300,120) not G=128 X-Ray: {c_beam}"

    return {
        "walkable_px": int(np.sum(walk_rgba[:, :, 0] >= 128)),
        "spawn_sdf": round(walk_sdf_at(196, 260), 2),
        "exit_sdf": round(walk_sdf_at(176, 272), 2),
        "counter_interact_sdf": round(walk_sdf_at(248, 202), 2),
        "behind_table_sdf": round(walk_sdf_at(388, 182), 2),
        "bed_sdf": round(walk_sdf_at(476, 196), 2),
        "xray_overhead_px": int(np.sum((depth_arr[:, :, 3] > 128) & (depth_arr[:, :, 1] == 128))),
        "solid_occluder_px": int(np.sum((depth_arr[:, :, 3] > 128) & (depth_arr[:, :, 1] == 0))),
        "all_inn_contracts_passed": True,
    }


def render_inn_qa_overlay(clean_rgb: np.ndarray, walk_rgba: np.ndarray, depth_arr: np.ndarray, out_path: Path) -> None:
    vis = clean_rgb.astype(np.float32).copy()
    walkable = walk_rgba[:, :, 0] >= 128
    dist_in = (walk_rgba[:, :, 0].astype(np.float32) - 128.0) * 0.5
    walk_border = walkable & (dist_in < 1.5)

    vis[walkable, 1] = np.minimum(255, vis[walkable, 1] * 0.86 + 30)
    vis[walk_border] = [110, 255, 160]

    xray = (depth_arr[:, :, 3] > 128) & (depth_arr[:, :, 1] == 128)
    solid = (depth_arr[:, :, 3] > 128) & (depth_arr[:, :, 1] == 0)
    vis[xray] = vis[xray] * 0.50 + np.array([30, 145, 165])
    vis[solid] = vis[solid] * 0.62 + np.array([120, 25, 25])

    out_img = Image.fromarray(np.clip(vis, 0, 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(out_img)
    for (ax, ay), col in [
        ((196, 260), (255, 255, 60)),   # Spawn
        ((176, 272), (120, 255, 160)),  # Exit portal
        ((258, 170), (120, 255, 255)),  # Innkeeper
        ((248, 202), (255, 220, 100)),  # Counter interact
        ((476, 196), (255, 160, 220)),  # Bed interact
        ((168, 174), (255, 140, 40)),   # Hearth
        ((388, 192), (160, 255, 120)),  # Behind-table test point
    ]:
        draw.line([(ax - 4, ay), (ax + 4, ay)], fill=col, width=1)
        draw.line([(ax, ay - 4), (ax, ay + 4)], fill=col, width=1)

    out_img.resize((W * 2, H * 2), Image.Resampling.NEAREST).save(out_path)


def main() -> None:
    parser = argparse.ArgumentParser(description="Import Nano Banana 640x360 Mossbrook Hearth Inn interior.")
    parser.add_argument("--raw", type=Path, required=True, help="Path to raw NB3 inn interior render")
    parser.add_argument("--quantize", type=int, default=128, help="Palette size (0 to disable)")
    parser.add_argument("--mode", choices=["median", "box"], default="median")
    parser.add_argument("--preview-out", type=Path, default=ART_INN_DIR / "inn_comparison.png")
    args = parser.parse_args()

    WORLD_INN_DIR.mkdir(parents=True, exist_ok=True)
    ART_INN_DIR.mkdir(parents=True, exist_ok=True)

    clean_img = base_imp.downsample_to_640x360(args.raw, quantize_colors=args.quantize, mode=args.mode)
    clean_rgb = np.array(clean_img, dtype=np.uint8)

    walk_rgba, depth_arr, stats = build_inn_layers(clean_rgb)
    stats["pure_black_clean_px"] = int(np.sum(np.all(clean_rgb == 0, axis=2)))

    clean_img.save(WORLD_INN_DIR / "clean_plate.png")
    Image.fromarray(walk_rgba, mode="RGBA").save(WORLD_INN_DIR / "walk_sdf.png")
    Image.fromarray(depth_arr, mode="RGBA").save(WORLD_INN_DIR / "depth_v2.png")

    meta = {
        "scene_id": "mossbrook_hearth_inn",
        "scene_size": [W, H],
        "ortho_px_per_m": 32.0,
        "player_spawn": [196, 260],
        "exit_portal": [176, 272],
        "innkeeper_pos": [258, 170],
        "counter_interact_pos": [248, 202],
        "bed_pos": [476, 196],
        "hearth_pos": [168, 174],
        "chandelier_center": [324, 194],
        "table_center": [406, 232],
        "nav_polygons": [],
    }
    (WORLD_INN_DIR / "scene_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")

    qa_path = ART_INN_DIR / "qa_inn_layers_overlay.png"
    render_inn_qa_overlay(clean_rgb, walk_rgba, depth_arr, qa_path)

    # Save side-by-side layout guide vs upgraded NB3 interior + QA overlay
    guide_640 = ART_INN_DIR / "guide_inn_clean_plate_640.png"
    g_im = Image.open(guide_640).convert("RGB") if guide_640.exists() else clean_img
    pad, hdr = 12, 24
    sheet = Image.new("RGB", (W * 2 + pad * 3, H + hdr + pad * 2), (24, 19, 24))
    draw = ImageDraw.Draw(sheet)
    draw.text((pad + 4, pad + 4), "LAYOUT GUIDE: Mossbrook Hearth Inn (640x360)", fill=(242, 232, 212))
    sheet.paste(g_im, (pad, pad + hdr))
    draw.text((pad * 2 + W + 4, pad + 4), "UPGRADED NB3: Mossbrook Hearth Inn (640x360)", fill=(242, 232, 212))
    sheet.paste(clean_img, (pad * 2 + W, pad + hdr))
    args.preview_out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(args.preview_out)

    (ART_INN_DIR / "import_inn_report.json").write_text(json.dumps(stats, indent=2), encoding="utf-8")
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
