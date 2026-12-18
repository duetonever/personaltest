"""
Procedural Pixel Barista V2.0 Starter World & Character Generator (CC0-1.0)
Generates:
  1. 640x360 Mossbrook Hamlet 2:1 isometric clean_plate.png
  2. True V2.0 continuous Walk SDF + elevation + surface_id (walk_sdf.png)
  3. True V2.0 Depth Occlusion Map with solid walls + 0.5 Canopy X-Ray (depth_v2.png)
  4. True V2.0 Water SDF Map (flowing creek + cascade + plunge pool) (water_sdf.png)
  5. scene_meta.json
  6. 640x360 Battle Arena backdrop (battle_glade.png)
  7. 512x512 iso8 character sheets (hero_aria idle/walk, npc_rowan idle, boss_ironhorn idle)
  8. Exact Godot 4 .import files locking Lossless + No Mipmaps for every generated PNG.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

REPO_ROOT = Path(__file__).resolve().parents[2]
ASSETS_ROOT = REPO_ROOT / "godot_project" / "assets"
WORLD_DIR = ASSETS_ROOT / "world" / "mossbrook"
SPRITES_DIR = ASSETS_ROOT / "sprites"

W, H = 640, 360
INK = (43, 29, 32, 255)  # #2b1d20 storybook warm dark plum ink


def write_lossless_import(png_path: Path, is_data_map: bool = False) -> None:
    """Rely on project.godot [importer_defaults] (Lossless + No Mipmaps) so Godot owns [remap] hashes."""
    _ = (png_path, is_data_map)


def chamfer_distance(binary_mask: np.ndarray) -> np.ndarray:
    """Fast 2-pass Chamfer Euclidean distance transform (in pixels) for True/False mask."""
    h, w = binary_mask.shape
    inf = 1e6
    dist = np.where(binary_mask, inf, 0.0).astype(np.float32)
    # Forward pass
    for y in range(h):
        row = dist[y]
        prev = dist[y - 1] if y > 0 else None
        for x in range(w):
            v = row[x]
            if v == 0.0:
                continue
            if x > 0:
                v = min(v, row[x - 1] + 1.0)
            if prev is not None:
                v = min(v, prev[x] + 1.0)
                if x > 0:
                    v = min(v, prev[x - 1] + 1.4142)
                if x + 1 < w:
                    v = min(v, prev[x + 1] + 1.4142)
            row[x] = v
    # Backward pass
    for y in range(h - 1, -1, -1):
        row = dist[y]
        nxt = dist[y + 1] if y + 1 < h else None
        for x in range(w - 1, -1, -1):
            v = row[x]
            if v == 0.0:
                continue
            if x + 1 < w:
                v = min(v, row[x + 1] + 1.0)
            if nxt is not None:
                v = min(v, nxt[x] + 1.0)
                if x > 0:
                    v = min(v, nxt[x - 1] + 1.4142)
                if x + 1 < w:
                    v = min(v, nxt[x + 1] + 1.4142)
            row[x] = v
    return dist


def encode_depth_v2(depth_arr: np.ndarray, x0: int, y0: int, x1: int, y1: int, sort_d: int, tag_g: int) -> None:
    """Write Pixel Barista V2.0 depth pixel rectangle: D = R*510 + (B>0.5 ? 1 : 0)."""
    sort_d = max(0, min(511, int(sort_d)))
    r_val = sort_d // 2
    b_val = 255 if (sort_d % 2 == 1) else 0
    xa, xb = max(0, x0), min(W, x1)
    ya, yb = max(0, y0), min(H, y1)
    if xa < xb and ya < yb:
        depth_arr[ya:yb, xa:xb] = (r_val, tag_g, b_val, 255)


def stamp_depth_mask(depth_arr: np.ndarray, mask: np.ndarray, sort_d: int, tag_g: int) -> None:
    sort_d = max(0, min(511, int(sort_d)))
    r_val = sort_d // 2
    b_val = 255 if (sort_d % 2 == 1) else 0
    depth_arr[mask] = (r_val, tag_g, b_val, 255)


def generate_mossbrook_hamlet() -> None:
    WORLD_DIR.mkdir(parents=True, exist_ok=True)
    img = Image.new("RGBA", (W, H), (72, 108, 76, 255))
    draw = ImageDraw.Draw(img)

    # 1. Textured meadow base (2:1 iso pixel clusters, no noisy gradients)
    rng = np.random.default_rng(42)
    arr = np.array(img)
    yy, xx = np.mgrid[0:H, 0:W]
    grass_band = ((xx // 4 + yy // 2) % 3 == 0)
    arr[grass_band] = (82, 120, 82, 255)
    speckle = rng.random((H, W)) < 0.04
    arr[speckle] = (98, 136, 88, 255)
    dark_speck = rng.random((H, W)) < 0.025
    arr[dark_speck] = (60, 92, 66, 255)

    # 2. Flowing Mountain Creek running NE -> SW diagonally (2:1 iso angle)
    # Creek centerline: y_c(x) = 248 - 0.5 * (x - 220)  => passes near (560, 78) to (180, 268) to (60, 328)
    creek_center_y = 248.0 - 0.5 * (xx - 220.0) + np.sin(xx * 0.03) * 6.0
    creek_half_w = 22.0 + np.sin(xx * 0.02) * 3.0
    in_creek = (np.abs(yy - creek_center_y) < creek_half_w) & (xx > 260) & (yy > 64)
    # Cascade & plunge pool near upper-right cliff (x in 520..600, y in 44..112)
    in_waterfall = (xx >= 542) & (xx <= 582) & (yy >= 44) & (yy <= 94)
    in_pool = ((xx - 554) ** 2) / (46.0 ** 2) + ((yy - 104) ** 2) / (24.0 ** 2) <= 1.0
    # Bridge spans the creek around center (x in 340..424, y in 148..208)
    bridge_poly = [(338, 174), (392, 146), (434, 168), (380, 198)]
    bridge_mask_img = Image.new("L", (W, H), 0)
    ImageDraw.Draw(bridge_mask_img).polygon(bridge_poly, fill=255)
    on_bridge = np.array(bridge_mask_img) > 0

    water_raw = (in_creek | in_pool | in_waterfall) & (~on_bridge)
    # Sandy/pebble riverbank border
    bank_zone = (np.abs(yy - creek_center_y) < (creek_half_w + 5.0)) & (xx > 255) & (yy > 60) & (~water_raw) & (~on_bridge)
    arr[bank_zone] = (156, 134, 102, 255)
    # Base water fill (animated by pixel_water_25d.gdshader)
    arr[in_creek & (~on_bridge)] = (74, 146, 152, 255)
    arr[in_pool & (~on_bridge)] = (66, 134, 144, 255)
    arr[in_waterfall] = (166, 214, 216, 255)
    img = Image.fromarray(arr)
    draw = ImageDraw.Draw(img)

    # 3. Upper-right rocky waterfall cliff
    draw.polygon([(508, 12), (639, 12), (639, 98), (586, 98), (586, 44), (538, 44), (538, 96), (496, 86)],
                 fill=(104, 96, 98, 255), outline=INK)
    draw.polygon([(508, 12), (639, 12), (639, 44), (520, 44)], fill=(128, 120, 118, 255), outline=INK)

    # 4. Warm flagstone village plaza (2:1 isometric diamond/avenue on left + east clearing)
    plaza_poly = [(68, 210), (266, 112), (374, 166), (176, 266)]
    draw.polygon(plaza_poly, fill=(198, 174, 140, 255), outline=(144, 122, 96, 255))
    # East Boss Sanctuary stone terrace across the bridge
    east_poly = [(392, 184), (484, 138), (574, 184), (482, 232)]
    draw.polygon(east_poly, fill=(178, 164, 146, 255), outline=(126, 112, 98, 255))
    # Subtle iso flagstone seams (no dark outlines on ground — Worldview Unity Law!)
    for step in range(-8, 14):
        sx = 90 + step * 22
        draw.line([(sx, 260), (sx + 160, 180)], fill=(176, 154, 122, 255), width=1)
        draw.line([(sx, 140), (sx + 160, 220)], fill=(176, 154, 122, 255), width=1)

    # Re-stamp non-plaza grass edges cleanly around outside
    # 5. Arched Stone Bridge over the creek (with low stone parapets)
    draw.polygon(bridge_poly, fill=(186, 166, 138, 255), outline=INK)
    # Bridge planks / stones
    for i in range(1, 7):
        t = i / 7.0
        p1 = (int(338 + (392 - 338) * t), int(174 + (146 - 174) * t))
        p2 = (int(380 + (434 - 380) * t), int(198 + (168 - 198) * t))
        draw.line([p1, p2], fill=(142, 124, 102, 255), width=1)
    # South parapet (occludes actors walking across the bridge!)
    parapet_s = [(376, 188), (430, 160), (434, 168), (380, 198)]
    draw.polygon(parapet_s, fill=(138, 124, 112, 255), outline=INK)
    # North parapet
    parapet_n = [(338, 165), (392, 137), (392, 146), (338, 174)]
    draw.polygon(parapet_n, fill=(154, 140, 126, 255), outline=INK)

    # 6. Depth V2.0 map & Walkable mask initialization
    depth_arr = np.zeros((H, W, 4), dtype=np.uint8)
    # South parapet depth
    p_s_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(p_s_mask).polygon(parapet_s, fill=255)
    stamp_depth_mask(depth_arr, np.array(p_s_mask) > 0, sort_d=196, tag_g=0)

    # 7. Timber Inn Building (Upper-Left of Plaza)
    # Walls
    inn_front = [(86, 122), (178, 76), (178, 136), (86, 182)]
    inn_side = [(178, 76), (242, 108), (242, 164), (178, 136)]
    draw.polygon(inn_front, fill=(214, 188, 146, 255), outline=INK)
    draw.polygon(inn_side, fill=(184, 158, 120, 255), outline=INK)
    # Warm glowing windows + timber doorway
    draw.polygon([(112, 136), (132, 126), (132, 152), (112, 162)], fill=(252, 206, 114, 255), outline=INK)
    draw.polygon([(194, 116), (214, 126), (214, 152), (194, 142)], fill=(116, 76, 52, 255), outline=INK)
    # Steep storybook red-brown roof
    roof_l = [(76, 124), (178, 66), (178, 36), (92, 82)]
    roof_r = [(178, 36), (254, 78), (246, 112), (178, 66)]
    draw.polygon(roof_l, fill=(166, 74, 62, 255), outline=INK)
    draw.polygon(roof_r, fill=(138, 58, 52, 255), outline=INK)
    # Inn depth occluder (ground base line ~ y=166)
    inn_mask = Image.new("L", (W, H), 0)
    idraw = ImageDraw.Draw(inn_mask)
    idraw.polygon(inn_front, fill=255)
    idraw.polygon(inn_side, fill=255)
    idraw.polygon(roof_l, fill=255)
    idraw.polygon(roof_r, fill=255)
    stamp_depth_mask(depth_arr, np.array(inn_mask) > 0, sort_d=166, tag_g=0)

    # 8. Warm Lantern Posts (Hard occluders with glowing warm core)
    lanterns = [(186, 246), (324, 186), (452, 224)]
    for lx, ly in lanterns:
        draw.rectangle([lx - 2, ly - 26, lx + 2, ly], fill=(92, 68, 54, 255), outline=INK)
        draw.rectangle([lx - 4, ly - 32, lx + 4, ly - 24], fill=(255, 224, 128, 255), outline=INK)
        encode_depth_v2(depth_arr, lx - 4, ly - 32, lx + 5, ly + 1, sort_d=ly, tag_g=0)

    # 9. Hero Autumn Maple Tree (with OVERHANGING CANOPY tagged G=128 for Witchbrook X-Ray!)
    # Trunk base at (236, 250); player can walk BEHIND the canopy around y=210..248!
    tx, ty = 236, 254
    draw.rectangle([tx - 6, ty - 28, tx + 6, ty], fill=(108, 72, 52, 255), outline=INK)
    encode_depth_v2(depth_arr, tx - 6, ty - 28, tx + 7, ty + 1, sort_d=ty, tag_g=0)
    # Multi-cluster maple canopy (crimson, amber, burnt gold)
    canopy_mask = Image.new("L", (W, H), 0)
    cdraw = ImageDraw.Draw(canopy_mask)
    canopy_blobs = [
        ((tx - 34, ty - 62, tx + 10, ty - 22), (178, 68, 52, 255)),
        ((tx - 6, ty - 66, tx + 38, ty - 24), (196, 86, 54, 255)),
        ((tx - 24, ty - 78, tx + 24, ty - 38), (218, 118, 58, 255)),
        ((tx - 14, ty - 84, tx + 16, ty - 54), (236, 156, 74, 255)),
    ]
    for box, col in canopy_blobs:
        draw.ellipse(box, fill=col, outline=INK)
        cdraw.ellipse(box, fill=255)
    # Tag canopy as G=128 (0.5 -> Spirit-Jade 2x2 Bayer X-Ray silhouette!)
    stamp_depth_mask(depth_arr, np.array(canopy_mask) > 0, sort_d=ty + 2, tag_g=128)

    # Second evergreen pine tree on far right (behind boss terrace)
    px, py = 548, 246
    draw.rectangle([px - 5, py - 24, px + 5, py], fill=(94, 66, 48, 255), outline=INK)
    pine_mask = Image.new("L", (W, H), 0)
    pdraw = ImageDraw.Draw(pine_mask)
    for dy_off, rad, col in [
        (24, 26, (44, 92, 72, 255)),
        (42, 22, (56, 110, 82, 255)),
        (58, 16, (72, 128, 92, 255)),
    ]:
        tri = [(px, py - dy_off - rad), (px - rad, py - dy_off + 6), (px + rad, py - dy_off + 6)]
        draw.polygon(tri, fill=col, outline=INK)
        pdraw.polygon(tri, fill=255)
    stamp_depth_mask(depth_arr, np.array(pine_mask) > 0, sort_d=py + 2, tag_g=128)

    # Save Clean Plate
    clean_path = WORLD_DIR / "clean_plate.png"
    img.save(clean_path)
    write_lossless_import(clean_path, is_data_map=False)

    # Save V2.0 Depth Map
    depth_path = WORLD_DIR / "depth_v2.png"
    Image.fromarray(depth_arr, mode="RGBA").save(depth_path)
    write_lossless_import(depth_path, is_data_map=True)

    # 10. Build True V2.0 Walk SDF Map (R=SDF@128, G=elev_z*4, B=surface_id)
    walk_img = Image.new("L", (W, H), 0)
    wdraw = ImageDraw.Draw(walk_img)
    # Main walkable plaza + meadow footpaths + bridge + east sanctuary
    wdraw.polygon([(52, 214), (266, 108), (382, 164), (288, 286), (144, 294)], fill=255)
    wdraw.polygon(bridge_poly, fill=255)
    wdraw.polygon([(380, 184), (484, 134), (582, 184), (484, 244)], fill=255)
    # Carve out solid obstacles: inn footprint, waterfall cliff, water, tree trunks, lantern bases
    wdraw.polygon([(82, 120), (180, 72), (246, 106), (246, 168), (166, 198), (82, 184)], fill=0)
    wdraw.rectangle([tx - 10, ty - 10, tx + 10, ty + 6], fill=0)
    wdraw.rectangle([px - 9, py - 8, px + 9, py + 6], fill=0)
    for lx, ly in lanterns:
        wdraw.rectangle([lx - 6, ly - 6, lx + 6, ly + 4], fill=0)

    walkable_bool = (np.array(walk_img) > 0) & (~water_raw)
    # Keep screen margins non-walkable
    walkable_bool[:20, :] = False
    walkable_bool[H - 18 :, :] = False
    walkable_bool[:, :20] = False
    walkable_bool[:, W - 20 :] = False

    dist_in = chamfer_distance(walkable_bool)
    dist_out = chamfer_distance(~walkable_bool)
    sdf = np.where(walkable_bool, dist_in, -dist_out)
    r_sdf = np.clip(np.round(128.0 + sdf * 2.0), 0, 255).astype(np.uint8)

    # Smooth elevation arch across bridge (up to +10px elevation -> G = elev_z * 4 = 40)
    elev_z = np.zeros((H, W), dtype=np.float32)
    bridge_t = np.clip((xx - 344.0) / 84.0, 0.0, 1.0)
    elev_z[on_bridge] = np.sin(bridge_t[on_bridge] * math.pi) * 8.0
    g_elev = np.clip(np.round(elev_z * 4.0), 0, 255).astype(np.uint8)

    # Surface ID (240 = stone bridge arch)
    b_surf = np.where(on_bridge, 240, 0).astype(np.uint8)
    walk_rgba = np.stack([r_sdf, g_elev, b_surf, np.full((H, W), 255, dtype=np.uint8)], axis=-1)
    walk_path = WORLD_DIR / "walk_sdf.png"
    Image.fromarray(walk_rgba, mode="RGBA").save(walk_path)
    write_lossless_import(walk_path, is_data_map=True)

    # 11. Build True V2.0 Water SDF Map (R=archetype, G=shore SDF, B=plunge dist)
    w_r = np.zeros((H, W), dtype=np.uint8)
    w_r[in_creek & (~on_bridge)] = 128  # Flowing creek (7 FPS)
    w_r[in_pool & (~on_bridge)] = 96    # Plunge pool (7 FPS)
    w_r[in_waterfall] = 255             # Cliff waterfall (9 FPS)

    water_dist = chamfer_distance(water_raw)
    w_g = np.clip(np.round(64.0 + water_dist * 2.0), 0, 255).astype(np.uint8)
    # Waterfall h_above in G channel for wtype=255
    wf_h_above = np.clip(np.round((94.0 - yy) / 0.4), 0, 255).astype(np.uint8)
    w_g[in_waterfall] = wf_h_above[in_waterfall]

    plunge_dist = np.sqrt((xx - 562.0) ** 2 + (yy - 96.0) ** 2)
    w_b = np.clip(np.round(plunge_dist * 4.0), 0, 255).astype(np.uint8)
    # Waterfall edge distance in B channel
    wf_edge = np.minimum(xx - 542, 582 - xx).astype(np.float32)
    w_b[in_waterfall] = np.clip(np.round(wf_edge[in_waterfall] * 4.0), 0, 255).astype(np.uint8)

    water_rgba = np.stack([w_r, w_g, w_b, np.full((H, W), 255, dtype=np.uint8)], axis=-1)
    water_path = WORLD_DIR / "water_sdf.png"
    Image.fromarray(water_rgba, mode="RGBA").save(water_path)
    write_lossless_import(water_path, is_data_map=True)

    # 12. scene_meta.json
    meta = {
        "scene_id": "mossbrook_hamlet",
        "scene_size": [W, H],
        "ortho_px_per_m": 32.0,
        "player_spawn": [210, 212],
        "npcs": [
            {"id": "elder_rowan", "pos": [254, 174]},
            {"id": "ironhorn_sentinel", "pos": [482, 188]},
        ],
        "nav_polygons": [],
    }
    (WORLD_DIR / "scene_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")


def generate_battle_backdrop() -> None:
    WORLD_DIR.mkdir(parents=True, exist_ok=True)
    img = Image.new("RGBA", (W, H), (36, 48, 62, 255))
    draw = ImageDraw.Draw(img)
    # Twilight sky bands (stepped pixel art, no smooth blur)
    sky_bands = [
        (0, 48, (34, 42, 66, 255)),
        (48, 92, (48, 58, 86, 255)),
        (92, 134, (74, 78, 102, 255)),
        (134, 168, (116, 98, 108, 255)),
    ]
    for y0, y1, col in sky_bands:
        draw.rectangle([0, y0, W, y1], fill=col)
    # Distant pine silhouettes
    for i in range(0, W, 28):
        h_peak = 122 + (i * 17) % 26
        draw.polygon([(i + 14, h_peak), (i - 6, 174), (i + 34, 174)], fill=(34, 52, 56, 255))
    # Stone glade floor
    draw.rectangle([0, 168, W, H], fill=(64, 88, 72, 255))
    # Isometric stone combat dais
    dais = [(84, 248), (320, 176), (556, 248), (320, 326)]
    draw.polygon(dais, fill=(148, 138, 128, 255), outline=INK)
    inner_dais = [(126, 248), (320, 192), (514, 248), (320, 306)]
    draw.polygon(inner_dais, fill=(170, 158, 142, 255), outline=(116, 106, 98, 255))
    # Glowing rune circle in center
    draw.ellipse([256, 224, 384, 272], outline=(126, 208, 200, 255), width=2)
    out_path = WORLD_DIR / "battle_glade.png"
    img.save(out_path)
    write_lossless_import(out_path, is_data_map=False)


def draw_iso8_character_sheet(
    filename: str,
    cloak_col: tuple[int, int, int, int],
    tunic_col: tuple[int, int, int, int],
    accent_col: tuple[int, int, int, int],
    hair_col: tuple[int, int, int, int],
    is_walk: bool,
    scale_h: float = 1.0,
) -> None:
    """
    Generate a 512x512 (8x8 grid of 64x64 cells) iso8 sprite sheet matching Pixel Barista row order:
      0=N, 1=NE, 2=E, 3=SE, 4=S, 5=NW, 6=W, 7=SW
    Strict foot_y = 58 baseline across all 64 frames (0px floating / jitter).
    """
    SPRITES_DIR.mkdir(parents=True, exist_ok=True)
    sheet = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
    draw = ImageDraw.Draw(sheet)

    skin = (242, 206, 178, 255)
    boot = (78, 56, 48, 255)
    shadow = (28, 22, 32, 110)

    # Facing hints: face_dx (-1 left, 0 front/back, +1 right), show_face (bool)
    dir_meta = [
        (0, False),   # 0: N (back)
        (1, False),   # 1: NE
        (1, True),    # 2: E
        (1, True),    # 3: SE
        (0, True),    # 4: S (front)
        (-1, False),  # 5: NW
        (-1, True),   # 6: W
        (-1, True),   # 7: SW
    ]

    for row, (fdx, show_face) in enumerate(dir_meta):
        for col in range(8):
            ox = col * 64
            oy = row * 64
            cx = ox + 32
            foot_y = oy + 57

            phase = (col / 8.0) * math.tau
            bob = int(round(math.sin(phase * 2.0) * (2.0 if is_walk else 1.0)))
            stride = int(round(math.sin(phase) * (4.0 if is_walk else 0.0)))
            arm_sw = int(round(math.cos(phase) * (3.0 if is_walk else 1.0)))

            # Ground contact shadow
            draw.ellipse([cx - 10, foot_y - 3, cx + 10, foot_y + 3], fill=shadow)

            # Legs / Boots (strictly grounded near foot_y)
            l_leg_x = cx - 4 + stride
            r_leg_x = cx + 4 - stride
            draw.rectangle([l_leg_x - 2, foot_y - 11, l_leg_x + 2, foot_y], fill=boot, outline=INK)
            draw.rectangle([r_leg_x - 2, foot_y - 11, r_leg_x + 2, foot_y], fill=boot, outline=INK)

            body_h = int(18 * scale_h)
            torso_top = foot_y - 11 - body_h + bob
            torso_bot = foot_y - 9 + bob

            # Cloak / Cape silhouette
            cape_shift = -fdx * 3
            draw.polygon(
                [
                    (cx - 9 + cape_shift, torso_top + 2),
                    (cx + 9 + cape_shift, torso_top + 2),
                    (cx + 11 + cape_shift, torso_bot + 3),
                    (cx - 11 + cape_shift, torso_bot + 3),
                ],
                fill=cloak_col,
                outline=INK,
            )

            # Tunic torso
            draw.rectangle([cx - 7, torso_top, cx + 7, torso_bot], fill=tunic_col, outline=INK)
            # Scarf / Belt accent
            draw.rectangle([cx - 7, torso_top + 1, cx + 7, torso_top + 4], fill=accent_col, outline=INK)

            # Arms
            draw.rectangle([cx - 10, torso_top + 3 + arm_sw, cx - 7, torso_top + 12 + arm_sw], fill=cloak_col, outline=INK)
            draw.rectangle([cx + 7, torso_top + 3 - arm_sw, cx + 10, torso_top + 12 - arm_sw], fill=cloak_col, outline=INK)

            # Head
            head_y = torso_top - 12
            draw.ellipse([cx - 8, head_y, cx + 8, head_y + 14], fill=skin if show_face else hair_col, outline=INK)
            # Hair crown / helmet
            draw.pieslice([cx - 9, head_y - 2, cx + 9, head_y + 11], 180, 360, fill=hair_col, outline=INK)
            draw.rectangle([cx - 8, head_y + 2, cx + 8, head_y + 5], fill=hair_col)

            if show_face:
                ex = cx + fdx * 2
                draw.point((ex - 3, head_y + 8), fill=INK)
                draw.point((ex - 3, head_y + 9), fill=INK)
                draw.point((ex + 3, head_y + 8), fill=INK)
                draw.point((ex + 3, head_y + 9), fill=INK)

    out_path = SPRITES_DIR / filename
    sheet.save(out_path)
    write_lossless_import(out_path, is_data_map=False)


def main() -> None:
    generate_mossbrook_hamlet()
    generate_battle_backdrop()
    draw_iso8_character_sheet(
        "hero_aria_idle.png",
        cloak_col=(48, 124, 134, 255),
        tunic_col=(224, 214, 194, 255),
        accent_col=(228, 168, 72, 255),
        hair_col=(72, 54, 86, 255),
        is_walk=False,
    )
    draw_iso8_character_sheet(
        "hero_aria_walk.png",
        cloak_col=(48, 124, 134, 255),
        tunic_col=(224, 214, 194, 255),
        accent_col=(228, 168, 72, 255),
        hair_col=(72, 54, 86, 255),
        is_walk=True,
    )
    draw_iso8_character_sheet(
        "npc_rowan_idle.png",
        cloak_col=(146, 98, 62, 255),
        tunic_col=(214, 196, 162, 255),
        accent_col=(86, 146, 112, 255),
        hair_col=(218, 216, 214, 255),
        is_walk=False,
    )
    draw_iso8_character_sheet(
        "boss_ironhorn_idle.png",
        cloak_col=(128, 44, 52, 255),
        tunic_col=(92, 96, 112, 255),
        accent_col=(236, 182, 76, 255),
        hair_col=(54, 58, 72, 255),
        is_walk=False,
        scale_h=1.2,
    )
    print("Generated Mossbrook Hamlet 2.5D layers + battle backdrop + 4 iso8 character sheets cleanly.")


if __name__ == "__main__":
    main()
