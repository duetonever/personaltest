"""
generate_glade_world.py — Procedural 640x360 Pixel Barista V2.0 Generator for
"Morning Cascade Glade" (Milestone C3 3rd map + waterfall shrine battle backdrop).

Outputs into godot_project/assets/world/glade/:
  - clean_plate.png   (640x360 lossless warm storybook-ink pixel art, 0 pure black)
  - walk_sdf.png      (R=SDF, G=elevation, B=surface_id, single connected component)
  - depth_v2.png      (G=0 hard cliffs/pillars, G=128 Witchbrook X-Ray overhanging canopy)
  - water_sdf.png     (R=water mask, G=fast waterfall foam, B=calm pool shimmer)
  - battle_cascade.png (640x360 dedicated waterfall shrine battle backdrop)
  - scene_meta.json   (verified walkable coordinates for spawn, portal, patrol, boss & props)
"""
from __future__ import annotations

from collections import deque
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image, ImageDraw

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import import_nb3_scene as base_imp  # Reuse Felzenszwalb 2D EDT

REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = REPO_ROOT / "godot_project" / "assets" / "world" / "glade"

W, H = 640, 360
INK = (43, 29, 32)  # #2b1d20 warm storybook ink (zero pure black)


def _poly_mask(pts: list[tuple[int, int]]) -> np.ndarray:
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return np.array(m) > 0


def _ellipse_mask(box: tuple[int, int, int, int]) -> np.ndarray:
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).ellipse(box, fill=255)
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


def _draw_canopy_cluster(
    draw: ImageDraw.ImageDraw,
    cx: int,
    cy: int,
    rx: int,
    ry: int,
    dark: tuple[int, int, int],
    mid: tuple[int, int, int],
    hi: tuple[int, int, int],
) -> None:
    draw.ellipse((cx - rx - 2, cy - ry - 2, cx + rx + 2, cy + ry + 2), fill=INK)
    draw.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=dark)
    draw.ellipse((cx - int(rx * 0.85), cy - int(ry * 0.9), cx + int(rx * 0.72), cy + int(ry * 0.55)), fill=mid)
    draw.ellipse((cx - int(rx * 0.55), cy - int(ry * 0.78), cx + int(rx * 0.35), cy - int(ry * 0.05)), fill=hi)


def build_glade_clean_plate(rng: np.random.Generator) -> Image.Image:
    img = Image.new("RGB", (W, H), (56, 78, 62))
    draw = ImageDraw.Draw(img)

    # 1. Sunlit morning mist sky & distant terraced ridge
    for y in range(0, 128):
        t = y / 127.0
        col = (
            int(164 + (214 - 164) * t),
            int(214 + (236 - 214) * t),
            int(208 + (214 - 208) * t),
        )
        draw.line([(0, y), (W, y)], fill=col)

    # Distant forest hills
    draw.polygon([(0, 128), (0, 74), (110, 56), (220, 82), (340, 48), (470, 70), (640, 52), (640, 128)], fill=(78, 118, 96))
    draw.polygon([(0, 134), (0, 96), (140, 78), (270, 98), (410, 72), (550, 92), (640, 80), (640, 134)], fill=(62, 98, 78))

    # 2. Lush sunlit emerald meadow floor
    draw.rectangle((0, 126, W, H), fill=(86, 132, 74))
    arr = np.array(img, dtype=np.int16)
    # Subtle pixel grass dither texture
    noise = rng.integers(-6, 7, size=(H, W, 1))
    grass_band = np.zeros((H, W, 1), dtype=np.int16)
    grass_band[126:, :, :] = 1
    arr = np.clip(arr + noise * grass_band, 28, 250).astype(np.uint8)
    img = Image.fromarray(arr, mode="RGB")
    draw = ImageDraw.Draw(img)

    # 3. Northern Mossy Cliff Face flanking the Waterfall
    draw.polygon([(0, 62), (242, 62), (254, 146), (168, 166), (0, 152)], fill=(96, 98, 92), outline=INK)
    draw.polygon([(388, 62), (640, 62), (640, 156), (472, 166), (378, 146)], fill=(96, 98, 92), outline=INK)
    # Cliff striations & mossy overhang caps
    for cx0, cx1 in ((12, 236), (394, 628)):
        for sy in range(74, 146, 16):
            draw.line([(cx0, sy), (cx1, sy + 4)], fill=(74, 78, 76), width=2)
        draw.rectangle((cx0 - 6, 56, cx1 + 6, 74), fill=(76, 124, 68), outline=INK)
        draw.rectangle((cx0, 60, cx1, 68), fill=(112, 162, 84))

    # 4. Multi-tier Morning Cascade Waterfall (x=248..384, y=62..182) & Crystal Pool
    draw.rectangle((248, 62, 384, 178), fill=(78, 178, 206), outline=INK)
    # Vertical rushing foam streaks
    for fx in range(258, 378, 12):
        draw.rectangle((fx, 66, fx + 4, 174), fill=(154, 224, 238))
    for fx in range(264, 372, 18):
        draw.rectangle((fx, 78, fx + 2, 168), fill=(224, 248, 252))
    # Crystal plunge pool & winding creek outlet south
    draw.ellipse((214, 142, 422, 246), fill=(58, 152, 182), outline=INK)
    draw.ellipse((224, 150, 410, 236), fill=(74, 176, 204))
    # Southern outflow creek
    draw.polygon([(274, 234), (354, 234), (336, 360), (242, 360)], fill=(64, 162, 192), outline=INK)
    # Waterfall base mist foam
    draw.ellipse((242, 156, 390, 186), fill=(214, 244, 248))

    # 5. Warm Flagstone Trail: West Trailhead -> Crossing Bridge -> East Shrine Dais
    # West entry clearing (x=52..246, y=184..274)
    draw.polygon(
        [(36, 206), (164, 178), (244, 202), (244, 266), (138, 294), (36, 276)],
        fill=(198, 178, 142),
        outline=INK,
    )
    draw.polygon(
        [(46, 212), (162, 186), (236, 208), (236, 260), (140, 286), (46, 270)],
        fill=(214, 194, 156),
    )

    # Stone Footbridge across the southern pool narrows (x=232..392, y=224..268)
    draw.rectangle((230, 222, 396, 270), fill=(142, 134, 128), outline=INK)
    draw.rectangle((234, 226, 392, 266), fill=(182, 172, 156))
    for bx in range(248, 390, 18):
        draw.line([(bx, 226), (bx, 266)], fill=(128, 118, 110), width=1)
    # Bridge low stone parapets
    draw.rectangle((232, 218, 394, 225), fill=(122, 116, 112), outline=INK)
    draw.rectangle((232, 267, 394, 274), fill=(116, 108, 106), outline=INK)

    # East Sanctuary Terrace & Waterfall Shrine Dais (x=388..594, y=166..292)
    draw.polygon(
        [(388, 196), (476, 164), (584, 192), (596, 256), (518, 294), (388, 272)],
        fill=(192, 176, 144),
        outline=INK,
    )
    draw.polygon(
        [(396, 202), (476, 172), (574, 198), (586, 252), (516, 286), (396, 266)],
        fill=(210, 194, 162),
    )
    # Circular carved stone dais at shrine terrace center (cx=506, cy=218)
    draw.ellipse((456, 182, 558, 248), fill=(166, 172, 168), outline=INK)
    draw.ellipse((464, 188, 550, 242), fill=(196, 204, 198))
    draw.ellipse((478, 198, 536, 232), fill=(154, 198, 204), outline=(92, 128, 136))

    # Flagstone accents
    for sx, sy in ((92, 232), (138, 224), (176, 238), (426, 236), (452, 254), (542, 258)):
        draw.rectangle((sx - 8, sy - 4, sx + 8, sy + 4), outline=(168, 150, 122))

    # 6. Framing Autumn Maple & Pine Canopies (some overhang for Witchbrook X-Ray!)
    # Northwest maple tree overhanging west meadow
    _draw_canopy_cluster(draw, 84, 146, 52, 34, (146, 56, 42), (194, 82, 48), (228, 132, 62))
    # Southwest foreground canopy (overhangs bottom-left path for X-Ray test)
    _draw_canopy_cluster(draw, 118, 308, 62, 34, (54, 96, 58), (78, 132, 72), (120, 168, 86))
    # Northeast maple & pine behind shrine dais
    _draw_canopy_cluster(draw, 588, 138, 56, 36, (146, 56, 42), (196, 86, 48), (232, 138, 66))
    # Southeast foreground canopy
    _draw_canopy_cluster(draw, 564, 316, 68, 36, (50, 88, 56), (74, 126, 70), (114, 162, 84))

    return img


def build_glade_layers(rng: np.random.Generator) -> tuple[Image.Image, np.ndarray, np.ndarray, np.ndarray, dict]:
    clean_img = build_glade_clean_plate(rng)

    # 1. Walkable Floor Mask
    walk_img = Image.new("L", (W, H), 0)
    wdraw = ImageDraw.Draw(walk_img)
    # West meadow + trailhead
    wdraw.polygon([(46, 204), (164, 180), (242, 202), (242, 266), (138, 290), (46, 274)], fill=255)
    # Stone bridge across cascade outlet
    wdraw.rectangle((228, 228, 398, 264), fill=255)
    # East sanctuary terrace & shrine dais
    wdraw.polygon([(388, 198), (476, 170), (576, 196), (584, 254), (516, 288), (388, 268)], fill=255)

    walkable_bool = np.array(walk_img) > 0
    walkable_bool[:24, :] = False
    walkable_bool[H - 20 :, :] = False
    walkable_bool[:, :24] = False
    walkable_bool[:, W - 24 :] = False

    spawn_pt = (92, 236)
    walkable_bool = _largest_component_containing(walkable_bool, spawn_pt)

    dist_in = base_imp.edt_2d(~walkable_bool)
    dist_out = base_imp.edt_2d(walkable_bool)
    sdf = np.where(walkable_bool, dist_in, -dist_out)
    r_sdf = np.clip(np.round(128.0 + sdf * 2.0), 0, 255).astype(np.uint8)

    # Subtle elevation on bridge (+14px) and shrine dais (+8px)
    bridge_mask = np.zeros((H, W), dtype=bool)
    bridge_mask[224:270, 236:390] = True
    dais_mask = _ellipse_mask((456, 182, 558, 248))
    g_elev = np.where(walkable_bool & bridge_mask, 14, np.where(walkable_bool & dais_mask, 8, 0)).astype(np.uint8)

    # Surface IDs: 80 = stone bridge, 120 = shrine dais, 160 = flagstone meadow
    b_surf = np.where(
        walkable_bool & bridge_mask,
        80,
        np.where(walkable_bool & dais_mask, 120, np.where(walkable_bool, 160, 0)),
    ).astype(np.uint8)
    walk_rgba = np.stack([r_sdf, g_elev, b_surf, np.full((H, W), 255, dtype=np.uint8)], axis=-1)

    # 2. V2.0 Depth Occlusion Map
    depth_arr = np.zeros((H, W, 4), dtype=np.uint8)
    # Hard cliffs behind floor (G=0)
    _stamp_depth(depth_arr, _poly_mask([(0, 56), (252, 56), (254, 152), (0, 158)]), sort_d=154, tag_g=0)
    _stamp_depth(depth_arr, _poly_mask([(384, 56), (640, 56), (640, 158), (378, 152)]), sort_d=154, tag_g=0)
    # Witchbrook X-Ray overhanging foreground canopies (G=128)
    _stamp_depth(depth_arr, _ellipse_mask((56, 272, 180, 344)), sort_d=314, tag_g=128)
    _stamp_depth(depth_arr, _ellipse_mask((496, 278, 632, 354)), sort_d=322, tag_g=128)
    # Bridge south parapet rail slightly in front of actor feet when crossing (G=0)
    parapet = np.zeros((H, W), dtype=bool)
    parapet[267:275, 232:394] = True
    _stamp_depth(depth_arr, parapet, sort_d=276, tag_g=0)

    # 3. Animated Water SDF (R=water mask, G=fast waterfall foam, B=calm pool shimmer)
    water_arr = np.zeros((H, W, 4), dtype=np.uint8)
    falls_mask = np.zeros((H, W), dtype=bool)
    falls_mask[62:178, 248:384] = True
    pool_mask = _ellipse_mask((214, 142, 422, 246))
    outlet_mask = _poly_mask([(274, 234), (354, 234), (336, 360), (242, 360)])
    # Exclude stone bridge deck from water mask so bridge stays dry!
    water_bool = (falls_mask | pool_mask | outlet_mask) & (~bridge_mask)
    water_arr[water_bool, 0] = 255
    water_arr[falls_mask, 1] = 255
    water_arr[(pool_mask | outlet_mask) & (~falls_mask) & (~bridge_mask), 2] = 255
    water_arr[:, :, 3] = 255

    meta = {
        "scene_id": "morning_cascade_glade",
        "scene_size": [W, H],
        "ortho_px_per_m": 32.0,
        "player_spawn": [92, 236],
        "town_portal": [64, 236],
        "roaming_imp_pos": [196, 232],
        "roaming_imp_waypoints": [[162, 224], [218, 246]],
        "boss_pos": [506, 218],
        "shrine_pos": [506, 184],
        "props": [
            {"id": "WestLantern", "preset": "stone_lantern", "pos": [132, 198]},
            {"id": "BridgeLantern", "preset": "stone_lantern", "pos": [408, 206]},
            {"id": "WaterfallShrine", "preset": "waterfall_shrine", "pos": [506, 182]},
            {"id": "CrystalCairn", "preset": "crystal_cairn", "pos": [448, 268]},
        ],
    }
    return clean_img, walk_rgba, depth_arr, water_arr, meta


def build_battle_backdrop(rng: np.random.Generator) -> Image.Image:
    """Dedicated 640x360 battle stage backdrop overlooking the sunlit waterfall & shrine."""
    img = Image.new("RGB", (W, H), (58, 86, 74))
    draw = ImageDraw.Draw(img)

    # Morning sky gradient
    for y in range(0, 175):
        t = y / 174.0
        col = (
            int(156 + (222 - 156) * t),
            int(210 + (242 - 210) * t),
            int(214 + (222 - 214) * t),
        )
        draw.line([(0, y), (W, y)], fill=col)

    # Distant cliff & roaring waterfall centerpiece
    draw.polygon([(0, 188), (0, 92), (210, 82), (242, 188)], fill=(86, 96, 92), outline=INK)
    draw.polygon([(398, 188), (420, 80), (640, 90), (640, 188)], fill=(86, 96, 92), outline=INK)
    draw.rectangle((236, 72, 404, 194), fill=(76, 182, 212), outline=INK)
    for fx in range(248, 396, 14):
        draw.rectangle((fx, 76, fx + 5, 190), fill=(176, 236, 246))
    draw.ellipse((202, 172, 438, 214), fill=(214, 246, 250))

    # Sunlit battle terrace floor
    draw.rectangle((0, 192, W, H), fill=(84, 128, 76))
    draw.ellipse((56, 206, 584, 344), fill=(186, 178, 152), outline=INK)
    draw.ellipse((74, 214, 566, 334), fill=(204, 196, 168))
    draw.ellipse((140, 232, 500, 314), fill=(172, 188, 178), outline=(112, 134, 126))

    # Framing autumn foliage silhouettes
    _draw_canopy_cluster(draw, 54, 118, 64, 42, (142, 54, 42), (188, 82, 48), (226, 134, 62))
    _draw_canopy_cluster(draw, 588, 118, 64, 42, (142, 54, 42), (188, 82, 48), (226, 134, 62))

    arr = np.array(img, dtype=np.int16)
    noise = rng.integers(-4, 5, size=(H, W, 1))
    arr = np.clip(arr + noise, 28, 250).astype(np.uint8)
    return Image.fromarray(arr, mode="RGB")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(20261219)
    clean_img, walk_rgba, depth_arr, water_arr, meta = build_glade_layers(rng)
    battle_img = build_battle_backdrop(rng)

    clean_img.save(OUT_DIR / "clean_plate.png", optimize=True)
    Image.fromarray(walk_rgba, mode="RGBA").save(OUT_DIR / "walk_sdf.png", optimize=True)
    Image.fromarray(depth_arr, mode="RGBA").save(OUT_DIR / "depth_v2.png", optimize=True)
    Image.fromarray(water_arr, mode="RGBA").save(OUT_DIR / "water_sdf.png", optimize=True)
    battle_img.save(OUT_DIR / "battle_cascade.png", optimize=True)
    (OUT_DIR / "scene_meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")

    # Sanity verification of all key landmarks in walk_sdf
    r_walk = walk_rgba[:, :, 0]
    for label, pt in (
        ("player_spawn", meta["player_spawn"]),
        ("town_portal", meta["town_portal"]),
        ("roaming_imp_pos", meta["roaming_imp_pos"]),
        ("boss_pos", meta["boss_pos"]),
    ):
        px, py = pt
        assert int(r_walk[py, px]) >= 128, f"{label} {pt} is NOT walkable (R={r_walk[py, px]})!"
    print(f"GLADE_ASSETS_OK: Wrote 6 files to {OUT_DIR}")


if __name__ == "__main__":
    main()
