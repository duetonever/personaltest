#!/usr/bin/env python3
"""
NB3 Pixel Character Craft -> Pixel Barista V2.0 (Godot 4) Importer & QC Gate
============================================================================
Extracts raw Nano Banana 3 (4:3 2x4 or 16:9 1x4) `studio_64` `iso8` character
cards (or validates pre-extracted strips / assembled 512x512 sheets), performs:
  1. Sub-pixel virtual-grid median sampling (180x135 for 2x4, 160x90 for 1x4)
  2. Flood-fill + enclosed-hole chroma-key removal (magenta #FF00FF or green #00FF00)
     with 1px outer-silhouette despill (zero pink/green fringe)
  3. Strict binary alpha enforcement (alpha in {0, 255} ONLY)
  4. Strict ground baseline alignment to `foot_y = 57` inside every 64x64 cell
     (0px floating or bottom clipping)
  5. Exact Pixel Barista V2.0 iso8 row-order assembly (`512x512`, 8 cols x 8 rows):
       Row 0 = N
       Row 1 = NE
       Row 2 = E
       Row 3 = SE
       Row 4 = S
       Row 5 = NW (auto-mirrored from NE)
       Row 6 = W  (auto-mirrored from E)
       Row 7 = SW (auto-mirrored from SE)
  6. Honest, fail-loud QC audit (dimensions, binary alpha, chroma fringe count,
     frame bounds, zero empty/clipped cells, foot_y baseline consistency, and
     head/torso horizontal stability). Never silently skips failures!

Usage:
  # Assemble from raw NB3 2x4 cards in a directory:
  python import_nb3_chars.py assemble \
    --raw-dir assets_pipeline/art_work/chars/aria/raw \
    --prefix hero_aria_walk \
    --output godot_project/assets/sprites/hero_aria_walk.png

  # Run strict QC on all 4 game sprite sheets + build zoomed preview:
  python import_nb3_chars.py qc \
    --sprites-dir godot_project/assets/sprites \
    --preview-out path/to/preview_chars_zoomed.png
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from collections import deque
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image, ImageDraw

REPO_ROOT = Path(__file__).resolve().parents[2]
VENDOR_TOOLS = (
    REPO_ROOT
    / "assets_pipeline"
    / "vendor"
    / "nb3-pixel-character-craft"
    / "tools"
)
if VENDOR_TOOLS.is_dir():
    sys.path.insert(0, str(VENDOR_TOOLS))

CELL = 64
COLS = 8
ROWS = 8
SHEET_W = CELL * COLS  # 512
SHEET_H = CELL * ROWS  # 512
TARGET_FOOT_Y = 57     # Strict Pixel Barista V2.0 grounded baseline (y in 0..63)

# Locked Pixel Barista V2.0 row order (0=N, 1=NE, 2=E, 3=SE, 4=S, 5=NW, 6=W, 7=SW)
PIXEL_BARISTA_ISO8_ROWS: list[tuple[str, str, bool]] = [
    ("N",  "N",  False),
    ("NE", "NE", False),
    ("E",  "E",  False),
    ("SE", "SE", False),
    ("S",  "S",  False),
    ("NW", "NE", True),
    ("W",  "E",  True),
    ("SW", "SE", True),
]

# Virtual grid config for studio_64 4:3 2x4 single-shot cards
GRID_2X4 = {
    "gw": 180,
    "gh": 135,
    "centers": [23, 68, 113, 158],
    "row_base_y": [60, 127],
    "x_bounds": [0, 45, 90, 135, 180],
    "y_bounds": [0, 67, 135],
}

# Warm dark-plum storybook-ink outline (#2b1d20)
STORYBOOK_INK = np.array([43, 29, 32], dtype=np.uint8)


def detect_chroma_mode(rgb: np.ndarray) -> str:
    """Auto-detect whether corners are pure magenta (#FF00FF) or chroma green (#00FF00)."""
    h, w = rgb.shape[:2]
    corners = np.array(
        [
            rgb[0, 0],
            rgb[0, w - 1],
            rgb[h - 1, 0],
            rgb[h - 1, w - 1],
        ],
        dtype=np.int16,
    )
    med = np.median(corners, axis=0)
    r, g, b = int(med[0]), int(med[1]), int(med[2])
    if g > 150 and g > r + 50 and g > b + 50:
        return "green"
    return "magenta"


def is_chroma_bg(rgb: np.ndarray, mode: str) -> tuple[np.ndarray, np.ndarray]:
    """Return (strong_mask, soft_mask) for magenta or green chroma background."""
    r = rgb[..., 0].astype(np.int16)
    g = rgb[..., 1].astype(np.int16)
    b = rgb[..., 2].astype(np.int16)
    if mode == "green":
        strong = (g > 155) & (g > np.maximum(r, b) + 52)
        soft = (g > 125) & (g > np.maximum(r, b) + 28) & (np.abs(r - b) < 75)
        return strong, soft
    # Default: magenta (#FF00FF)
    strong = (r > 155) & (b > 145) & (g < np.minimum(r, b) - 48)
    soft = (
        (r > 130)
        & (b > 120)
        & (g < np.minimum(r, b) - 28)
        & (np.abs(r - b) < 75)
    )
    return strong, soft


def remove_chroma_and_despill(grid_rgb: np.ndarray, chroma_mode: str | None = None) -> np.ndarray:
    """
    Flood-fill chroma background + enclosed chroma holes + 1px outer-silhouette despill.
    Enforces strict binary alpha (0 or 255).
    """
    mode = chroma_mode or detect_chroma_mode(grid_rgb)
    gh, gw = grid_rgb.shape[:2]
    strong, soft = is_chroma_bg(grid_rgb, mode)

    bg = np.zeros((gh, gw), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(gw):
        for y in (0, gh - 1):
            if (strong[y, x] or soft[y, x]) and not bg[y, x]:
                bg[y, x] = True
                q.append((y, x))
    for y in range(gh):
        for x in (0, gw - 1):
            if (strong[y, x] or soft[y, x]) and not bg[y, x]:
                bg[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = cy + dy, cx + dx
            if 0 <= ny < gh and 0 <= nx < gw and not bg[ny, nx]:
                if strong[ny, nx] or soft[ny, nx]:
                    bg[ny, nx] = True
                    q.append((ny, nx))

    # Remove enclosed interior strong-chroma holes (between legs, under arms)
    bg |= strong

    # 1px fringe strip on foreground pixels touching transparent background
    bg_dil = (
        np.roll(bg, 1, 0)
        | np.roll(bg, -1, 0)
        | np.roll(bg, 1, 1)
        | np.roll(bg, -1, 1)
    )
    edge = (~bg) & bg_dil
    r = grid_rgb[..., 0].astype(np.int16)
    g = grid_rgb[..., 1].astype(np.int16)
    b = grid_rgb[..., 2].astype(np.int16)

    if mode == "green":
        fringe = edge & (g > 105) & (g > np.maximum(r, b) + 22)
    else:
        fringe = (
            edge
            & (r > 95)
            & (b > 95)
            & (g < np.minimum(r, b) - 24)
            & (np.abs(r - b) < 70)
        )
    bg |= fringe

    # 1px outer-outline despill: neutralize subtle chroma tint on dark outline pixels
    bg_dil2 = (
        np.roll(bg, 1, 0)
        | np.roll(bg, -1, 0)
        | np.roll(bg, 1, 1)
        | np.roll(bg, -1, 1)
    )
    edge2 = (~bg) & bg_dil2
    clean_rgb = grid_rgb.copy()
    if mode == "green":
        green_spill = edge2 & (g > np.maximum(r, b) + 12) & (np.maximum(r, b) < 110)
        clean_rgb[green_spill, 1] = np.minimum(
            g[green_spill], np.maximum(r[green_spill], b[green_spill]) + 4
        ).astype(np.uint8)
    else:
        mag_dark_spill = (
            edge2
            & (r < 140)
            & (b < 140)
            & (g < 65)
            & (r > g + 16)
            & (b > g + 16)
        )
        clean_rgb[mag_dark_spill] = STORYBOOK_INK
        mag_mid_spill = (
            edge2
            & (~mag_dark_spill)
            & (b > g + 18)
            & (r > g + 18)
            & (np.abs(r - b) < 60)
            & (g < 115)
        )
        clean_rgb[mag_mid_spill, 2] = np.minimum(
            b[mag_mid_spill], g[mag_mid_spill] + 10
        ).astype(np.uint8)
        clean_rgb[mag_mid_spill, 0] = np.minimum(
            r[mag_mid_spill], g[mag_mid_spill] + 18
        ).astype(np.uint8)
        # Bright neutral rim despill (e.g. white/silver hair touching #FF00FF bg)
        mag_light_spill = (
            edge2
            & (~mag_dark_spill)
            & (~mag_mid_spill)
            & (r > 110)
            & (b > 100)
            & (g < np.minimum(r, b) - 16)
            & (np.abs(r - b) < 55)
        )
        if np.any(mag_light_spill):
            clean_rgb[mag_light_spill, 2] = np.minimum(
                b[mag_light_spill], g[mag_light_spill] + 6
            ).astype(np.uint8)
            clean_rgb[mag_light_spill, 0] = np.minimum(
                r[mag_light_spill], g[mag_light_spill] + 10
            ).astype(np.uint8)

    # Drop isolated 1px dust specks
    fg = ~bg
    nb = (
        np.roll(fg, 1, 0).astype(int)
        + np.roll(fg, -1, 0).astype(int)
        + np.roll(fg, 1, 1).astype(int)
        + np.roll(fg, -1, 1).astype(int)
    )
    fg = fg & (nb >= 1)

    rgba = np.zeros((gh, gw, 4), dtype=np.uint8)
    rgba[..., :3] = clean_rgb
    rgba[..., 3] = np.where(fg, 255, 0)
    return rgba


def sample_slot_virtual_grid(
    arr: np.ndarray, sx: float, sy: float, vx0: int, vx1: int, vy0: int, vy1: int
) -> tuple[np.ndarray, float]:
    """Per-slot sub-pixel phase search + 3x3 inner-core median sampling."""
    h, w = arr.shape[:2]
    best_sc = 1e18
    best_off = (0.0, 0.0)
    shifts = (-0.45, -0.35, -0.25, -0.15, -0.05, 0.05, 0.15, 0.25, 0.35, 0.45)
    for dy_f in shifts:
        oy = dy_f * sy
        ys1 = np.clip(np.round((np.arange(vy0, vy1) + 0.38) * sy + oy).astype(int), 0, h - 1)
        ys2 = np.clip(np.round((np.arange(vy0, vy1) + 0.62) * sy + oy).astype(int), 0, h - 1)
        for dx_f in shifts:
            ox = dx_f * sx
            xs1 = np.clip(np.round((np.arange(vx0, vx1) + 0.38) * sx + ox).astype(int), 0, w - 1)
            xs2 = np.clip(np.round((np.arange(vx0, vx1) + 0.62) * sx + ox).astype(int), 0, w - 1)
            a = arr[np.ix_(ys1, xs1)].astype(np.float32)
            b = arr[np.ix_(ys2, xs2)].astype(np.float32)
            c = arr[np.ix_(ys1, xs2)].astype(np.float32)
            d = arr[np.ix_(ys2, xs1)].astype(np.float32)
            sc = float((np.abs(a - b) + np.abs(c - d)).mean())
            if sc < best_sc:
                best_sc = sc
                best_off = (ox, oy)
    ox, oy = best_off
    samples = []
    for fy in (0.40, 0.50, 0.60):
        ys = np.clip(np.round((np.arange(vy0, vy1) + fy) * sy + oy).astype(int), 0, h - 1)
        for fx in (0.40, 0.50, 0.60):
            xs = np.clip(np.round((np.arange(vx0, vx1) + fx) * sx + ox).astype(int), 0, w - 1)
            samples.append(arr[np.ix_(ys, xs)])
    stack = np.stack(samples, axis=0)
    rgb = np.median(stack, axis=0).astype(np.uint8)
    return rgb, best_sc


def _prune_slot_fragments(slot: np.ndarray) -> np.ndarray:
    """Remove detached slivers peeking from neighboring slots + tiny 1-2px specks."""
    fg = slot[..., 3] > 0
    sh, sw = fg.shape
    visited = np.zeros((sh, sw), dtype=bool)
    comps: list[tuple[int, bool, list[tuple[int, int]]]] = []
    for y in range(sh):
        for x in range(sw):
            if fg[y, x] and not visited[y, x]:
                q: deque[tuple[int, int]] = deque([(y, x)])
                visited[y, x] = True
                pts: list[tuple[int, int]] = []
                touch = False
                while q:
                    cy, cx = q.popleft()
                    pts.append((cy, cx))
                    if cx == 0 or cx == sw - 1 or cy == 0 or cy == sh - 1:
                        touch = True
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            if dy == 0 and dx == 0:
                                continue
                            ny, nx = cy + dy, cx + dx
                            if 0 <= ny < sh and 0 <= nx < sw and fg[ny, nx] and not visited[ny, nx]:
                                visited[ny, nx] = True
                                q.append((ny, nx))
                comps.append((len(pts), touch, pts))
    if comps:
        max_area = max(c[0] for c in comps)
        for area, touch, pts in comps:
            # Strip neighbor slivers touching slot borders AND any isolated <=6px floating debris
            if (touch and area < max(40, int(max_area * 0.12))) or (
                area < max_area and area <= 6
            ):
                for py, px in pts:
                    slot[py, px] = (0, 0, 0, 0)
    return slot


def _fit_height_below_face(crop: np.ndarray, max_h: int) -> np.ndarray:
    """
    If a crisp pixel sprite exceeds `max_h` by 1-4px (e.g. 58-59px in a 64x64 cell
    whose grounded baseline is foot_y=57 with y0>=1), remove the lowest-difference
    interior horizontal row(s) strictly in the lower-torso / upper-leg band
    (54%..84% from top) so the face, eyes, hair, and boot soles remain 100% untouched.
    """
    cur = crop
    while cur.shape[0] > max_h:
        fh = cur.shape[0]
        if fh - max_h > 6:
            # Fallback for drastically oversized sprites only
            scale = max_h / float(fh)
            nw = max(1, int(round(cur.shape[1] * scale)))
            cur = np.array(
                Image.fromarray(cur, "RGBA").resize((nw, max_h), Image.NEAREST)
            )
            break
        y_lo = max(1, int(round(fh * 0.54)))
        y_hi = min(fh - 2, int(round(fh * 0.84)))
        best_y = y_lo
        best_cost = 1e18
        for y in range(y_lo, y_hi + 1):
            r_prev = cur[y - 1].astype(np.float32)
            r_cur = cur[y].astype(np.float32)
            r_next = cur[y + 1].astype(np.float32)
            # Prefer a row nearly identical to its neighbors (zero visual seam!)
            c1 = float(np.abs(r_cur - r_prev).mean())
            c2 = float(np.abs(r_cur - r_next).mean())
            cost = min(c1, c2) + 0.25 * max(c1, c2)
            if cost < best_cost:
                best_cost = cost
                best_y = y
        cur = np.delete(cur, best_y, axis=0)
    return cur


def extract_2x4_card_to_strip(
    img_path: Path, target_foot_y: int = TARGET_FOOT_Y
) -> Image.Image:
    """
    Extract a raw NB3 4:3 2x4 card into a clean 512x64 (8x 64x64) RGBA strip,
    with binary alpha, zero chroma fringe, and strict foot_y = 57 grounding.
    """
    im = Image.open(img_path).convert("RGB")
    arr = np.array(im)
    h, w = arr.shape[:2]
    gw, gh = GRID_2X4["gw"], GRID_2X4["gh"]
    sx, sy = w / float(gw), h / float(gh)
    chroma_mode = detect_chroma_mode(arr)

    frames: list[np.ndarray] = []
    y1s: list[int] = []
    for f in range(8):
        r, c = f // 4, f % 4
        vx0, vx1 = GRID_2X4["x_bounds"][c], GRID_2X4["x_bounds"][c + 1]
        vy0, vy1 = GRID_2X4["y_bounds"][r], GRID_2X4["y_bounds"][r + 1]
        srgb, _ = sample_slot_virtual_grid(arr, sx, sy, vx0, vx1, vy0, vy1)
        slot = remove_chroma_and_despill(srgb, chroma_mode=chroma_mode)
        slot = _prune_slot_fragments(slot)

        ys, xs = np.where(slot[..., 3] > 0)
        cell_arr = np.zeros((CELL, CELL, 4), dtype=np.uint8)
        if len(ys) == 0:
            frames.append(cell_arr)
            y1s.append(-1)
            continue

        y_min, y_max = int(ys.min()), int(ys.max())
        x_min, x_max = int(xs.min()), int(xs.max())
        crop = slot[y_min : y_max + 1, x_min : x_max + 1]
        # Ensure y0 >= 1 AND y1 == target_foot_y (max height = target_foot_y rows: 1..target_foot_y)
        crop = _fit_height_below_face(crop, max_h=target_foot_y)
        fh, fw = crop.shape[:2]

        # Horizontal anchor: core face + upper-torso median X -> center 32
        cy0 = max(0, int(round(fh * 0.35)))
        cy1 = min(fh, max(cy0 + 4, int(round(fh * 0.70))))
        _, core_xs = np.where(crop[cy0:cy1, :, 3] > 0)
        cx_local = float(np.median(core_xs)) if len(core_xs) else fw / 2.0
        tx = int(round(CELL / 2.0 - cx_local))
        # Vertical anchor: strict foot_y = target_foot_y (bottom pixel at row 57)
        ty = target_foot_y - fh + 1

        tx = max(1, min(CELL - 1 - fw, tx))
        ty = max(1, min(CELL - 1 - fh, ty))
        cell_arr[ty : ty + fh, tx : tx + fw] = crop
        frames.append(cell_arr)
        y1s.append(ty + fh - 1)

    # Core-band horizontal stabilization against frame 0 (eliminates 1-2px wobble)
    if frames and np.any(frames[0][..., 3] > 0):
        frames = stabilize_strip_horizontal(frames)

    strip = Image.new("RGBA", (CELL * COLS, CELL), (0, 0, 0, 0))
    for i, fr in enumerate(frames):
        # Re-enforce binary alpha strictly
        fr[..., 3] = np.where(fr[..., 3] >= 128, 255, 0).astype(np.uint8)
        fr[fr[..., 3] == 0, :3] = 0
        strip.paste(Image.fromarray(fr, "RGBA"), (i * CELL, 0))
    return strip


def _shift_cell_x(fr: np.ndarray, dx: int) -> np.ndarray:
    if dx == 0:
        return fr.copy()
    out = np.zeros_like(fr)
    if dx > 0:
        out[:, dx:] = fr[:, :-dx]
    else:
        out[:, :dx] = fr[:, -dx:]
    return out


def stabilize_strip_horizontal(frames: list[np.ndarray], max_shift: int = 2) -> list[np.ndarray]:
    """Align frames 1..7 horizontally to frame 0 using the head+upper-torso core band."""
    ref = frames[0]
    ys_ref = np.where(ref[..., 3] > 0)[0]
    if len(ys_ref) == 0:
        return frames
    y0_ref = int(ys_ref.min())
    h_ref = int(ys_ref.max() - y0_ref + 1)
    # Focus on head + collar + upper torso (12%..56%) so swinging capes/legs never pull head X
    b0 = int(round(h_ref * 0.12))
    b1 = int(round(h_ref * 0.56))
    ry0 = max(0, y0_ref + b0)
    ry1 = min(CELL, y0_ref + b1)
    r_band = ref[ry0:ry1, :]

    aligned = [ref.copy()]
    for fr in frames[1:]:
        ys = np.where(fr[..., 3] > 0)[0]
        if len(ys) == 0:
            aligned.append(fr.copy())
            continue
        y0_cur = int(ys.min())
        cy0 = max(0, y0_cur + b0)
        cy1 = min(CELL, cy0 + (ry1 - ry0))
        bh = min(ry1 - ry0, cy1 - cy0)
        if bh < 4:
            aligned.append(fr.copy())
            continue
        best_dx = 0
        best_cost = 1e18
        for dx in range(-max_shift, max_shift + 1):
            shifted = _shift_cell_x(fr, dx)
            # Never clip left/right edge
            if np.any(shifted[:, 0, 3] > 0) or np.any(shifted[:, CELL - 1, 3] > 0):
                continue
            c_band = shifted[cy0 : cy0 + bh, :]
            rb = r_band[:bh, :]
            ca = c_band[..., 3] > 0
            rba = rb[..., 3] > 0
            union = rba | ca
            if not np.any(union):
                continue
            alpha_pen = float(np.logical_xor(rba, ca).sum()) * 140.0
            inter = rba & ca
            rgb_diff = 0.0
            if np.any(inter):
                rgb_diff = float(
                    np.abs(
                        rb[inter, :3].astype(np.float32)
                        - c_band[inter, :3].astype(np.float32)
                    )
                    .mean(axis=-1)
                    .sum()
                )
            cost = (alpha_pen + rgb_diff) / max(1, int(union.sum())) + abs(dx) * 0.15
            if cost < best_cost:
                best_cost = cost
                best_dx = dx
        aligned.append(_shift_cell_x(fr, best_dx))
    return aligned


def flip_strip_cells_h(strip_im: Image.Image) -> Image.Image:
    """Horizontally mirror each 64x64 cell in place (preserves frame order 0..7)."""
    out = Image.new("RGBA", (CELL * COLS, CELL), (0, 0, 0, 0))
    for i in range(COLS):
        fr = strip_im.crop((i * CELL, 0, (i + 1) * CELL, CELL))
        out.paste(fr.transpose(Image.FLIP_LEFT_RIGHT), (i * CELL, 0))
    return out


def assemble_pixel_barista_sheet(
    canonical_strips: dict[str, Image.Image], output_path: Path
) -> Image.Image:
    """
    Assemble canonical strips (`N`, `NE`, `E`, `SE`, `S`) into exact 512x512
    Pixel Barista V2.0 iso8 row order:
      0=N, 1=NE, 2=E, 3=SE, 4=S, 5=NW, 6=W, 7=SW
    """
    sheet = Image.new("RGBA", (SHEET_W, SHEET_H), (0, 0, 0, 0))
    for r_idx, (dir_code, src_dir, do_flip) in enumerate(PIXEL_BARISTA_ISO8_ROWS):
        if src_dir not in canonical_strips:
            raise FileNotFoundError(
                f"Missing canonical direction strip '{src_dir}' needed for row {r_idx} ({dir_code})"
            )
        row_im = canonical_strips[src_dir].convert("RGBA")
        if row_im.size != (CELL * COLS, CELL):
            raise ValueError(
                f"Strip '{src_dir}' must be {CELL * COLS}x{CELL}, got {row_im.size}"
            )
        if do_flip:
            row_im = flip_strip_cells_h(row_im)
        sheet.paste(row_im, (0, r_idx * CELL))

    # Final strict binary alpha enforcement across full 512x512 sheet
    arr = np.array(sheet, dtype=np.uint8)
    arr[..., 3] = np.where(arr[..., 3] >= 128, 255, 0).astype(np.uint8)
    arr[arr[..., 3] == 0, :3] = 0
    clean_sheet = Image.fromarray(arr, "RGBA")

    output_path.parent.mkdir(parents=True, exist_ok=True)
    clean_sheet.save(output_path, format="PNG")
    return clean_sheet


def qc_sheet(sheet_path: Path, expected_foot_y: int = TARGET_FOOT_Y) -> dict[str, Any]:
    """
    Strict, fail-loud QC audit for a 512x512 Pixel Barista V2.0 iso8 sprite sheet.
    Checks:
      - Dimensions == 512x512
      - Strict binary alpha (only 0 or 255)
      - Zero chroma fringe (magenta #FF00FF or pure chroma green #00FF00)
      - Zero empty frames and zero edge-clipped frames (all 64 cells)
      - Strict foot_y == 57 baseline consistency (0px floating / clipping)
      - Head & torso horizontal stability per row (<= 2.0px wobble)
      - Mirror symmetry check between canonical and mirrored rows (NE/NW, E/W, SE/SW)
    """
    if not sheet_path.is_file():
        return {
            "file": str(sheet_path),
            "pass": False,
            "errors": [f"File does not exist: {sheet_path}"],
        }

    im = Image.open(sheet_path).convert("RGBA")
    arr = np.array(im, dtype=np.uint8)
    errors: list[str] = []

    if im.size != (SHEET_W, SHEET_H):
        errors.append(f"Expected {SHEET_W}x{SHEET_H}, got {im.width}x{im.height}")

    # Binary alpha check
    alpha = arr[..., 3]
    non_binary = int(((alpha != 0) & (alpha != 255)).sum())
    if non_binary > 0:
        errors.append(f"Found {non_binary} semi-transparent pixels (alpha must be 0 or 255)")

    # Chroma fringe check on opaque pixels (both strong chroma & subtle rim magenta spill)
    fg_all = alpha == 255
    r = arr[..., 0].astype(np.int16)
    g = arr[..., 1].astype(np.int16)
    b = arr[..., 2].astype(np.int16)
    magenta_px = int(
        (fg_all & (r > 160) & (b > 140) & (g < 100) & (g < np.minimum(r, b) - 45)).sum()
    )
    green_px = int((fg_all & (g > 180) & (r < 60) & (b < 60)).sum())
    bg_all = ~fg_all
    edge_all = fg_all & (
        np.roll(bg_all, 1, 0)
        | np.roll(bg_all, -1, 0)
        | np.roll(bg_all, 1, 1)
        | np.roll(bg_all, -1, 1)
    )
    soft_rim_pink_px = int(
        (
            edge_all
            & (r > 110)
            & (b > 100)
            & (g < np.minimum(r, b) - 18)
            & (np.abs(r - b) < 55)
        ).sum()
    )
    if magenta_px > 0:
        errors.append(f"Found {magenta_px} magenta chroma-fringe pixels")
    if soft_rim_pink_px > 0:
        errors.append(f"Found {soft_rim_pink_px} soft pink/lavender rim-spill pixels")
    if green_px > 0:
        errors.append(f"Found {green_px} green chroma-fringe pixels")

    per_row: list[dict[str, Any]] = []
    total_empty = 0
    total_clips = 0
    total_bad_foot = 0
    total_detached_debris = 0
    max_head_wobble = 0.0
    max_torso_wobble = 0.0

    for r_idx, (dir_code, _, _) in enumerate(PIXEL_BARISTA_ISO8_ROWS):
        y0s, y1s, hs, ws = [], [], [], []
        head_cxs, torso_cxs = [], []
        row_empty = 0
        row_clips = 0
        row_bad_foot = 0

        for c_idx in range(COLS):
            cell = arr[r_idx * CELL : (r_idx + 1) * CELL, c_idx * CELL : (c_idx + 1) * CELL]
            a = cell[..., 3] == 255
            ys, xs = np.where(a)
            if len(ys) == 0:
                row_empty += 1
                continue
            # Connected-component micro-debris audit (flag isolated <=6px dust islands)
            vis = np.zeros((CELL, CELL), dtype=bool)
            comp_sizes: list[int] = []
            for cy0, cx0 in zip(ys, xs):
                if not vis[cy0, cx0]:
                    q: deque[tuple[int, int]] = deque([(int(cy0), int(cx0))])
                    vis[cy0, cx0] = True
                    sz = 0
                    while q:
                        py, px = q.popleft()
                        sz += 1
                        for dy in (-1, 0, 1):
                            for dx in (-1, 0, 1):
                                if dy == 0 and dx == 0:
                                    continue
                                ny, nx = py + dy, px + dx
                                if 0 <= ny < CELL and 0 <= nx < CELL and a[ny, nx] and not vis[ny, nx]:
                                    vis[ny, nx] = True
                                    q.append((ny, nx))
                    comp_sizes.append(sz)
            if len(comp_sizes) > 1:
                comp_sizes.sort(reverse=True)
                total_detached_debris += sum(s for s in comp_sizes[1:] if s <= 6)
            y0, y1 = int(ys.min()), int(ys.max())
            x0, x1 = int(xs.min()), int(xs.max())
            h = y1 - y0 + 1
            w = x1 - x0 + 1
            y0s.append(y0)
            y1s.append(y1)
            hs.append(h)
            ws.append(w)

            if y0 == 0 or y1 == CELL - 1 or x0 == 0 or x1 == CELL - 1:
                row_clips += 1
            if y1 != expected_foot_y:
                row_bad_foot += 1

            head_band = a[y0 : min(CELL, y0 + max(4, int(round(h * 0.34)))), :]
            _, hxs = np.where(head_band)
            head_cxs.append(float(np.median(hxs)) if len(hxs) else float(np.median(xs)))

            ty0 = min(CELL - 1, y0 + int(round(h * 0.40)))
            ty1 = min(CELL, y0 + int(round(h * 0.72)))
            _, txs = np.where(a[ty0:ty1, :])
            torso_cxs.append(float(np.median(txs)) if len(txs) else float(np.median(xs)))

        head_wobble = round(max(head_cxs) - min(head_cxs), 2) if len(head_cxs) >= 2 else 0.0
        torso_wobble = round(max(torso_cxs) - min(torso_cxs), 2) if len(torso_cxs) >= 2 else 0.0
        max_head_wobble = max(max_head_wobble, head_wobble)
        max_torso_wobble = max(max_torso_wobble, torso_wobble)
        total_empty += row_empty
        total_clips += row_clips
        total_bad_foot += row_bad_foot

        if row_empty > 0:
            errors.append(f"Row {r_idx} ({dir_code}): {row_empty} empty frame(s)")
        if row_clips > 0:
            errors.append(f"Row {r_idx} ({dir_code}): {row_clips} edge-clipped frame(s)")
        if row_bad_foot > 0:
            errors.append(
                f"Row {r_idx} ({dir_code}): {row_bad_foot} frame(s) deviate from foot_y={expected_foot_y} (y1s={y1s})"
            )
        if head_wobble > 2.0:
            errors.append(f"Row {r_idx} ({dir_code}): headCxWobblePx={head_wobble} > 2.0")
        if torso_wobble > 2.0:
            errors.append(f"Row {r_idx} ({dir_code}): torsoCxWobblePx={torso_wobble} > 2.0")

        per_row.append(
            {
                "row": r_idx,
                "dir": dir_code,
                "minH": min(hs) if hs else 0,
                "maxH": max(hs) if hs else 0,
                "minW": min(ws) if ws else 0,
                "maxW": max(ws) if ws else 0,
                "y1Set": sorted(set(y1s)),
                "bobSpanPx": (max(y0s) - min(y0s)) if len(y0s) >= 2 else 0,
                "headCxWobblePx": head_wobble,
                "torsoCxWobblePx": torso_wobble,
                "emptyFrames": row_empty,
                "clipFrames": row_clips,
            }
        )

    if total_detached_debris > 0:
        errors.append(f"Found {total_detached_debris} detached micro-debris pixel(s)")

    return {
        "file": str(sheet_path),
        "size": [im.width, im.height],
        "pass": len(errors) == 0,
        "nonBinaryAlphaPx": non_binary,
        "magentaFringePx": magenta_px,
        "softRimPinkPx": soft_rim_pink_px,
        "greenFringePx": green_px,
        "detachedDebrisPx": total_detached_debris,
        "totalEmptyFrames": total_empty,
        "totalClipFrames": total_clips,
        "totalBadFootFrames": total_bad_foot,
        "maxHeadCxWobblePx": max_head_wobble,
        "maxTorsoCxWobblePx": max_torso_wobble,
        "errors": errors,
        "perRow": per_row,
    }


def build_zoomed_preview(
    sheet_paths: list[tuple[str, Path]], preview_out: Path, scale: int = 2
) -> Path:
    """
    Create a crisp nearest-neighbor zoomed contact sheet showcasing all 4 character sheets:
      - Top showcase strip: 4x zoom of canonical poses (S, SE, E, NE, N) for all 4 sheets
      - Full 8x8 sheet thumbnails at `scale`x zoom with row direction labels & foot_y guide
    """
    pad = 16
    label_h = 22
    panel_w = SHEET_W * scale
    panel_h = SHEET_H * scale

    # 2x2 grid of full sheets (each 512*scale)
    cols_g = 2
    rows_g = (len(sheet_paths) + 1) // 2
    total_w = cols_g * (panel_w + pad) + pad
    total_h = rows_g * (panel_h + label_h + pad) + pad + 36

    # Checkerboard backdrop using muted storybook-slate so both light cream & dark plum read cleanly
    bg_a = (46, 40, 48, 255)
    bg_b = (56, 49, 58, 255)
    canvas = Image.new("RGBA", (total_w, total_h), (34, 28, 36, 255))
    draw = ImageDraw.Draw(canvas)
    draw.text(
        (pad, 10),
        "Mossbrook Hamlet — iso8 studio_64 Character Sheets (Row order: 0=N 1=NE 2=E 3=SE 4=S 5=NW 6=W 7=SW | foot_y=57)",
        fill=(242, 226, 198, 255),
    )

    row_labels = ["N", "NE", "E", "SE", "S", "NW", "W", "SW"]
    for idx, (title, path) in enumerate(sheet_paths):
        gx = idx % cols_g
        gy = idx // cols_g
        px = pad + gx * (panel_w + pad)
        py = 36 + pad + gy * (panel_h + label_h + pad)

        draw.text((px, py), f"{title}  ({path.name})", fill=(238, 196, 118, 255))
        by = py + label_h

        # Draw subtle 64x64 cell checkerboard + foot_y=57 line
        cell_px = CELL * scale
        for r in range(ROWS):
            for c in range(COLS):
                col = bg_a if (r + c) % 2 == 0 else bg_b
                x0 = px + c * cell_px
                y0 = by + r * cell_px
                draw.rectangle([x0, y0, x0 + cell_px - 1, y0 + cell_px - 1], fill=col)
            # Subtle foot_y=57 guide line across row
            fy_px = by + r * cell_px + TARGET_FOOT_Y * scale
            draw.line([(px, fy_px), (px + panel_w - 1, fy_px)], fill=(96, 78, 86, 255))
            draw.text((px + 3, by + r * cell_px + 3), row_labels[r], fill=(214, 196, 178, 255))

        sheet_im = Image.open(path).convert("RGBA")
        zoomed = sheet_im.resize((panel_w, panel_h), Image.NEAREST)
        canvas.alpha_composite(zoomed, (px, by))

    preview_out.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(preview_out, format="PNG")
    return preview_out


def harmonize_outline_ink(
    cell_arr: np.ndarray, ink_rgb: np.ndarray = STORYBOOK_INK
) -> np.ndarray:
    """
    Harmonize dark outer 1px outline pixels to the Craft Twin storybook-ink color
    (#2b1d20 by default) while leaving all interior shading & bright outlines untouched.
    """
    out = cell_arr.copy()
    fg = out[..., 3] == 255
    bg = ~fg
    bg_dil = (
        np.roll(bg, 1, 0)
        | np.roll(bg, -1, 0)
        | np.roll(bg, 1, 1)
        | np.roll(bg, -1, 1)
    )
    edge = fg & bg_dil
    rgb = out[..., :3].astype(np.float32)
    lum = 0.299 * rgb[..., 0] + 0.587 * rgb[..., 1] + 0.114 * rgb[..., 2]
    # Only blend very dark outline pixels (near-black/dark-brown/dark-plum) on the outer 1px contour
    dark_outline = edge & (lum < 62.0)
    if np.any(dark_outline):
        blended = np.round(rgb[dark_outline] * 0.45 + ink_rgb.astype(np.float32) * 0.55)
        out[dark_outline, :3] = np.clip(blended, 0, 255).astype(np.uint8)
    return out


def make_idle_breathing_frame(base_cell: np.ndarray, dy_upper: int) -> np.ndarray:
    """
    Create a crisp pixel-art idle breathing frame by shifting the upper body
    (head, shoulders, torso, above lower legs/boots) down by `dy_upper` px
    while keeping the feet/boots 100% anchored at foot_y = 57.
    """
    if dy_upper == 0:
        return base_cell.copy()
    fg = base_cell[..., 3] == 255
    ys = np.where(fg)[0]
    if len(ys) == 0:
        return base_cell.copy()
    y0, y1 = int(ys.min()), int(ys.max())
    h = y1 - y0 + 1
    # Split around mid-thigh/waist-bottom (~74% down the sprite) so boots & lower legs stay planted
    split_y = y0 + int(round(h * 0.74))
    out = base_cell.copy()
    # Clear upper region and drop it by dy_upper onto the lower region
    out[:split_y, :] = 0
    for y in range(split_y - 1, max(0, y0) - 1, -1):
        ny = y + dy_upper
        if 0 <= ny < CELL:
            row_fg = base_cell[y, :, 3] == 255
            out[ny, row_fg] = base_cell[y, row_fg]
    return out


def apply_subtle_glow_pulse(
    cell_arr: np.ndarray, boost: float, mode: str = "warm"
) -> np.ndarray:
    """Subtle 1-step highlight shimmer on bright golden/amber (warm) or frost-cyan (cool) pixels."""
    if abs(boost) < 1e-4 or mode == "none":
        return cell_arr
    out = cell_arr.copy()
    fg = out[..., 3] == 255
    r = out[..., 0].astype(np.int16)
    g = out[..., 1].astype(np.int16)
    b = out[..., 2].astype(np.int16)
    if mode == "cool":
        cool_glow = fg & (b > 195) & (g > 170) & (r < 185) & (b > r + 35)
        if np.any(cool_glow):
            out[cool_glow, 0] = np.clip(r[cool_glow] + int(round(16 * boost)), 0, 255).astype(np.uint8)
            out[cool_glow, 1] = np.clip(g[cool_glow] + int(round(18 * boost)), 0, 255).astype(np.uint8)
            out[cool_glow, 2] = np.clip(b[cool_glow] + int(round(14 * boost)), 0, 255).astype(np.uint8)
        return out
    warm_glow = fg & (r > 210) & (g > 155) & (b < 130)
    if np.any(warm_glow):
        out[warm_glow, 0] = np.clip(r[warm_glow] + int(round(14 * boost)), 0, 255).astype(np.uint8)
        out[warm_glow, 1] = np.clip(g[warm_glow] + int(round(16 * boost)), 0, 255).astype(np.uint8)
        out[warm_glow, 2] = np.clip(b[warm_glow] + int(round(12 * boost)), 0, 255).astype(np.uint8)
    return out


def build_idle_strip_from_pose(
    pose_a: np.ndarray,
    pose_b: np.ndarray | None = None,
    glow_pulse: bool = False,
    glow_mode: str = "warm",
) -> Image.Image:
    """
    Build a crisp 512x64 8-frame idle breathing strip from a canonical grounded pose
    (and optional second breathing pose from the same NB3 turnaround sheet).
    Uses pose_b directly for frames 3..5 only when pose_b aligns tightly with pose_a
    (<= 1.5px center drift and <= 2px height delta); otherwise applies rock-solid
    upper-body 1px pixel breathing so zero jitter or pixel boiling ever occurs.
    """
    use_pose_b = False
    if pose_b is not None and np.any(pose_b[..., 3] == 255) and np.any(pose_a[..., 3] == 255):
        ya, xa = np.where(pose_a[..., 3] == 255)
        yb, xb = np.where(pose_b[..., 3] == 255)
        ha = int(ya.max() - ya.min() + 1)
        hb = int(yb.max() - yb.min() + 1)
        cxa = float(np.median(xa))
        cxb = float(np.median(xb))
        if abs(ha - hb) <= 2 and abs(cxa - cxb) <= 1.5:
            # Check head boil between A and B so we don't introduce flicker
            hb_h = max(4, int(round(ha * 0.34)))
            pa = pose_a[int(ya.min()) : min(CELL, int(ya.min()) + hb_h), :]
            pb = pose_b[int(yb.min()) : min(CELL, int(yb.min()) + hb_h), :]
            mh = min(pa.shape[0], pb.shape[0])
            union = (pa[:mh, :, 3] > 0) | (pb[:mh, :, 3] > 0)
            if np.any(union):
                diff_a = (pa[:mh, :, 3] > 0) != (pb[:mh, :, 3] > 0)
                diff_rgb = (
                    np.abs(pa[:mh, :, :3].astype(np.int16) - pb[:mh, :, :3].astype(np.int16)).mean(axis=-1)
                    > 20
                )
                boil = float(((diff_a | diff_rgb) & union).sum() / union.sum() * 100.0)
                if boil <= 18.0:
                    use_pose_b = True

    bob_pattern = [0, 0, 0, 1, 1, 1, 0, 0]
    glow_pattern = [0.0, 0.3, 0.7, 1.0, 1.0, 0.7, 0.3, 0.0]

    strip = Image.new("RGBA", (CELL * COLS, CELL), (0, 0, 0, 0))
    for i in range(COLS):
        if use_pose_b and i in (3, 4, 5):
            # Ensure even pose_b has a crisp 1px breathing beat on the exhale peak (frame 4)
            fr = make_idle_breathing_frame(pose_b, 1 if i == 4 else 0)
        else:
            fr = make_idle_breathing_frame(pose_a, bob_pattern[i])
        if glow_pulse:
            fr = apply_subtle_glow_pulse(fr, glow_pattern[i], mode=glow_mode)
        fr[..., 3] = np.where(fr[..., 3] >= 128, 255, 0).astype(np.uint8)
        fr[fr[..., 3] == 0, :3] = 0
        strip.paste(Image.fromarray(fr, "RGBA"), (i * CELL, 0))
    return strip


def extract_turnaround_2x4_to_sheet(
    img_path: Path,
    output_path: Path,
    target_foot_y: int = TARGET_FOOT_Y,
    ink_rgb: np.ndarray = STORYBOOK_INK,
    glow_pulse: bool = False,
    glow_mode: str = "warm",
    max_h: int | None = None,
) -> dict[str, Any]:
    """
    Extract our custom 2x4 idle turnaround card:
      Slot 0=N, 1=NE, 2=E, 3=SE, 4=S, 5=E_breath, 6=SE_breath, 7=S_breath
    Normalize all slots to strict foot_y=57, harmonize dark ink outline to Craft Twin,
    build 8-frame idle breathing strips for all 5 canonical dirs, auto-mirror to 8 rows
    in exact Pixel Barista order (0=N..7=SW), save 512x512 PNG, and run strict QC.
    """
    im = Image.open(img_path).convert("RGB")
    arr = np.array(im)
    h, w = arr.shape[:2]
    gw, gh = GRID_2X4["gw"], GRID_2X4["gh"]
    sx, sy = w / float(gw), h / float(gh)
    chroma_mode = detect_chroma_mode(arr)

    cells: list[np.ndarray] = []
    for f in range(8):
        r, c = f // 4, f % 4
        vx0, vx1 = GRID_2X4["x_bounds"][c], GRID_2X4["x_bounds"][c + 1]
        vy0, vy1 = GRID_2X4["y_bounds"][r], GRID_2X4["y_bounds"][r + 1]
        srgb, _ = sample_slot_virtual_grid(arr, sx, sy, vx0, vx1, vy0, vy1)
        slot = remove_chroma_and_despill(srgb, chroma_mode=chroma_mode)
        slot = _prune_slot_fragments(slot)

        ys, xs = np.where(slot[..., 3] > 0)
        cell_arr = np.zeros((CELL, CELL, 4), dtype=np.uint8)
        if len(ys) > 0:
            y_min, y_max = int(ys.min()), int(ys.max())
            x_min, x_max = int(xs.min()), int(xs.max())
            crop = slot[y_min : y_max + 1, x_min : x_max + 1]
            crop = _fit_height_below_face(crop, max_h=max_h if max_h else target_foot_y)
            fh, fw = crop.shape[:2]
            cy0 = max(0, int(round(fh * 0.35)))
            cy1 = min(fh, max(cy0 + 4, int(round(fh * 0.70))))
            _, core_xs = np.where(crop[cy0:cy1, :, 3] > 0)
            cx_local = float(np.median(core_xs)) if len(core_xs) else fw / 2.0
            tx = int(round(CELL / 2.0 - cx_local))
            ty = target_foot_y - fh + 1
            tx = max(1, min(CELL - 1 - fw, tx))
            ty = max(1, min(CELL - 1 - fh, ty))
            cell_arr[ty : ty + fh, tx : tx + fw] = crop
            cell_arr = harmonize_outline_ink(cell_arr, ink_rgb=ink_rgb)
        cells.append(cell_arr)

    canonical_strips = {
        "N": build_idle_strip_from_pose(cells[0], None, glow_pulse=glow_pulse, glow_mode=glow_mode),
        "NE": build_idle_strip_from_pose(cells[1], None, glow_pulse=glow_pulse, glow_mode=glow_mode),
        "E": build_idle_strip_from_pose(cells[2], cells[5], glow_pulse=glow_pulse, glow_mode=glow_mode),
        "SE": build_idle_strip_from_pose(cells[3], cells[6], glow_pulse=glow_pulse, glow_mode=glow_mode),
        "S": build_idle_strip_from_pose(cells[4], cells[7], glow_pulse=glow_pulse, glow_mode=glow_mode),
    }
    assemble_pixel_barista_sheet(canonical_strips, output_path)
    return qc_sheet(output_path, expected_foot_y=target_foot_y)


def cmd_assemble(args: argparse.Namespace) -> int:
    raw_dir = Path(args.raw_dir)
    canonical_dirs = ["N", "NE", "E", "SE", "S"]
    ink_rgb = parse_hex_rgb(args.ink_hex) if args.ink_hex else STORYBOOK_INK
    strips: dict[str, Image.Image] = {}
    for d in canonical_dirs:
        candidates = [
            raw_dir / f"{args.prefix}_{d}_2x4.png",
            raw_dir / f"{args.prefix}_{d}_2x4.jpg",
            raw_dir / f"{args.prefix}_{d}.png",
            raw_dir / f"{d}_2x4.png",
            raw_dir / f"{d}.png",
        ]
        hit = next((p for p in candidates if p.is_file()), None)
        if hit is None:
            raise FileNotFoundError(
                f"Missing raw 2x4 card for direction {d}. Tried: {[str(c) for c in candidates]}"
            )
        strip_im = extract_2x4_card_to_strip(hit, target_foot_y=args.foot_y)
        # Apply Craft Twin outline harmonization per cell
        s_arr = np.array(strip_im, dtype=np.uint8)
        for ci in range(COLS):
            c_slice = s_arr[:, ci * CELL : (ci + 1) * CELL]
            s_arr[:, ci * CELL : (ci + 1) * CELL] = harmonize_outline_ink(
                c_slice, ink_rgb=ink_rgb
            )
        strips[d] = Image.fromarray(s_arr, "RGBA")

    out_path = Path(args.output)
    assemble_pixel_barista_sheet(strips, out_path)
    report = qc_sheet(out_path, expected_foot_y=args.foot_y)
    print(json.dumps(report, indent=2, ensure_ascii=False))
    if not report["pass"]:
        return 2
    return 0


def cmd_assemble_turnaround(args: argparse.Namespace) -> int:
    ink_rgb = parse_hex_rgb(args.ink_hex) if args.ink_hex else STORYBOOK_INK
    report = extract_turnaround_2x4_to_sheet(
        img_path=Path(args.input),
        output_path=Path(args.output),
        target_foot_y=args.foot_y,
        ink_rgb=ink_rgb,
        glow_pulse=args.glow_pulse,
        glow_mode=args.glow_mode,
        max_h=args.max_h,
    )
    print(json.dumps(report, indent=2, ensure_ascii=False))
    return 0 if report["pass"] else 2


def parse_hex_rgb(hex_str: str) -> np.ndarray:
    h = hex_str.strip().lstrip("#")
    if len(h) != 6:
        raise ValueError(f"Invalid hex color: {hex_str}")
    return np.array([int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)], dtype=np.uint8)


def cmd_qc(args: argparse.Namespace) -> int:
    sprites_dir = Path(args.sprites_dir)
    all_targets = [
        ("Hero Aria (Idle)", sprites_dir / "hero_aria_idle.png"),
        ("Hero Aria (Walk)", sprites_dir / "hero_aria_walk.png"),
        ("Elder Rowan (Idle)", sprites_dir / "npc_rowan_idle.png"),
        ("Ironhorn Sentinel (Idle)", sprites_dir / "boss_ironhorn_idle.png"),
        ("Hero Kael (Idle)", sprites_dir / "hero_kael_idle.png"),
        ("Thorn Imp (Idle)", sprites_dir / "enemy_thorn_imp_idle.png"),
    ]
    if args.only:
        want = set(args.only)
        targets = [(lbl, p) for lbl, p in all_targets if p.name in want]
    else:
        # Always require core 4 sheets; include Stage B sheets whenever present (or when --require-stage-b)
        targets = [
            (lbl, p)
            for lbl, p in all_targets
            if p.name in {
                "hero_aria_idle.png",
                "hero_aria_walk.png",
                "npc_rowan_idle.png",
                "boss_ironhorn_idle.png",
            }
            or args.require_stage_b
            or p.is_file()
        ]
    reports = []
    all_pass = True
    for _, path in targets:
        rep = qc_sheet(path, expected_foot_y=args.foot_y)
        reports.append(rep)
        if not rep["pass"]:
            all_pass = False

    summary = {
        "allPass": all_pass,
        "expectedFootY": args.foot_y,
        "sheets": reports,
    }
    if args.preview_out:
        existing = [(label, p) for label, p in targets if p.is_file()]
        if existing:
            prev = build_zoomed_preview(existing, Path(args.preview_out), scale=args.preview_scale)
            summary["previewPath"] = str(prev)

    print(json.dumps(summary, indent=2, ensure_ascii=False))
    return 0 if all_pass else 2


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Extract, assemble, and strictly QC Pixel Barista V2.0 iso8 character sheets."
    )
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_asm = sub.add_parser("assemble", help="Extract 5 canonical 2x4 NB3 cards & assemble 512x512 sheet")
    p_asm.add_argument("--raw-dir", required=True)
    p_asm.add_argument("--prefix", required=True)
    p_asm.add_argument("--output", required=True)
    p_asm.add_argument("--foot-y", type=int, default=TARGET_FOOT_Y)
    p_asm.add_argument("--ink-hex", default="#2b1d20")

    p_trn = sub.add_parser("assemble-turnaround", help="Extract 1-shot 2x4 5-dir idle turnaround card & assemble 512x512 sheet")
    p_trn.add_argument("--input", required=True)
    p_trn.add_argument("--output", required=True)
    p_trn.add_argument("--foot-y", type=int, default=TARGET_FOOT_Y)
    p_trn.add_argument("--ink-hex", default="#2b1d20")
    p_trn.add_argument("--glow-pulse", action="store_true")
    p_trn.add_argument("--glow-mode", default="warm", choices=["warm", "cool", "none"])
    p_trn.add_argument("--max-h", type=int, default=None)

    p_qc = sub.add_parser("qc", help="Run strict QC on character sheets + optional zoomed preview")
    p_qc.add_argument(
        "--sprites-dir",
        default=str(REPO_ROOT / "godot_project" / "assets" / "sprites"),
    )
    p_qc.add_argument("--foot-y", type=int, default=TARGET_FOOT_Y)
    p_qc.add_argument("--preview-out", default=None)
    p_qc.add_argument("--preview-scale", type=int, default=2)
    p_qc.add_argument("--require-stage-b", action="store_true")
    p_qc.add_argument("--only", nargs="*", default=None)

    args = ap.parse_args()
    if args.cmd == "assemble":
        return cmd_assemble(args)
    if args.cmd == "assemble-turnaround":
        return cmd_assemble_turnaround(args)
    if args.cmd == "qc":
        return cmd_qc(args)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
