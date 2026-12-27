#!/usr/bin/env python3
"""Builds clean, UV-mapped, multi-material PBR glTF 2.0 (.glb) assets for Phase 6 of
Heckle Golf Sim's Photorealistic Ultra overhaul.

Outputs under res://UltraAssets/:
  - architecture/clubhouses/*.glb (6 regional hero clubhouse archetypes)
  - props/*.glb (17 golf course storytelling props)
  - vehicles/*.glb (car_sedan.glb, car_suv.glb)
  - ambient/*.glb (bird_soaring.glb)
  - range/*.glb (4 Flagship Driving Range architectural & hitting bay assets)
  - phase6_manifest.json (inventory + triangle counts + bounding boxes)

All textures are embedded inside the .glb files (BaseColor, Tangent Normal,
and glTF ORM MetallicRoughness+AO), sampling CC0 photo-scanned textures from
UltraAssets/materials/ when present with procedural CC0 fallbacks.
"""

import io
import json
import math
import os
import struct
from typing import Dict, List, Optional, Tuple, Union

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ULTRA_ROOT = os.path.join(REPO, "UltraAssets")
MAT_SRC_ROOT = os.path.join(ULTRA_ROOT, "materials")
FLAG_EMBLEM_DIR = os.path.join(ULTRA_ROOT, "props", "flag_emblems")


# ---------------------------------------------------------------------------
# Procedural & CC0-Sampled Texture Generators (256x256 / 512x512 embedded PNG)
# ---------------------------------------------------------------------------

def _load_cc0_sample(mat_name: str, channel: str, size: int = 512) -> Optional[Image.Image]:
    path = os.path.join(MAT_SRC_ROOT, mat_name, f"{channel}.png")
    if os.path.exists(path):
        try:
            im = Image.open(path)
            if im.mode != "RGB":
                im = im.convert("RGB")
            if im.size != (size, size):
                return im.resize((size, size), Image.Resampling.LANCZOS)
            return im
        except Exception:
            pass
    return None


def _hash_noise(w: int, h: int, seed: int, scale: float = 12.0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    gw = max(4, int(w / scale))
    gh = max(4, int(h / scale))
    grid = rng.uniform(0.0, 1.0, (gh, gw)).astype(np.float32)
    im = Image.fromarray((grid * 255.0).astype(np.uint8), mode="L").resize((w, h), Image.Resampling.BICUBIC)
    return np.asarray(im, dtype=np.float32) / 255.0


def _height_to_normal_png(height: np.ndarray, strength: float = 2.5) -> bytes:
    h, w = height.shape
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    gy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5 * strength
    nx = -gx
    ny = -gy
    nz = np.ones_like(height)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    rgb = np.stack([
        np.clip((nx * inv_len) * 0.5 + 0.5, 0.0, 1.0),
        np.clip((ny * inv_len) * 0.5 + 0.5, 0.0, 1.0),
        np.clip((nz * inv_len) * 0.5 + 0.5, 0.0, 1.0),
    ], axis=-1)
    buf = io.BytesIO()
    Image.fromarray((rgb * 255.0).astype(np.uint8), mode="RGB").save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def _img_to_png_bytes(img: Image.Image) -> bytes:
    buf = io.BytesIO()
    img.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def _make_orm_png(ao: np.ndarray, rough: np.ndarray, metal: np.ndarray) -> bytes:
    rgb = np.stack([
        np.clip(ao, 0.0, 1.0),
        np.clip(rough, 0.04, 1.0),
        np.clip(metal, 0.0, 1.0),
    ], axis=-1)
    return _img_to_png_bytes(Image.fromarray((rgb * 255.0).astype(np.uint8), mode="RGB"))


def _make_solid_pbr_tex(
    base_rgb: Tuple[float, float, float],
    rough_val: float,
    metal_val: float = 0.0,
    grain: float = 0.04,
    seed: int = 101,
    size: int = 128,
    plank_rows: int = 0,
    tile_cols: int = 0,
    cc0_mat: str = "",
    preserve_tint: bool = False,
) -> Dict[str, bytes]:
    if cc0_mat:
        cc_alb = _load_cc0_sample(cc0_mat, "albedo", size)
        cc_nrm = _load_cc0_sample(cc0_mat, "normal", size)
        cc_orm = _load_cc0_sample(cc0_mat, "orm", size)
        if cc_alb is not None and cc_nrm is not None and cc_orm is not None:
            arr = np.asarray(cc_alb, dtype=np.float32) / 255.0
            tint = np.array(base_rgb, dtype=np.float32).reshape(1, 1, 3)
            if preserve_tint:
                # Extract pure photographic micro-luma modulation so saturated pigments (hunter green, leather, teak) stay exact
                luma = (arr[:, :, 0] * 0.299 + arr[:, :, 1] * 0.587 + arr[:, :, 2] * 0.114)
                luma_mean = max(float(luma.mean()), 0.12)
                detail = np.clip(luma / luma_mean, 0.72, 1.28)[:, :, None]
                tinted = np.clip(tint * detail, 0.0, 1.0)
            else:
                mean_c = np.maximum(arr.mean(axis=(0, 1), keepdims=True), 0.14)
                recolored = np.clip(arr * np.clip(tint / mean_c, 0.55, 1.65), 0.0, 1.0)
                tinted = np.clip(recolored * 0.48 + arr * 0.52, 0.0, 1.0)
            orm_arr = np.asarray(cc_orm, dtype=np.float32) / 255.0
            orm_fixed = np.stack([
                np.maximum(orm_arr[:, :, 0], 0.45),
                np.clip(orm_arr[:, :, 1] * 0.55 + rough_val * 0.45, 0.08, 0.96),
                np.full((size, size), metal_val, dtype=np.float32),
            ], axis=-1)
            return {
                "albedo": _img_to_png_bytes(Image.fromarray((tinted * 255.0).astype(np.uint8), mode="RGB")),
                "normal": _img_to_png_bytes(cc_nrm),
                "orm": _img_to_png_bytes(Image.fromarray((orm_fixed * 255.0).astype(np.uint8), mode="RGB")),
            }

    n1 = _hash_noise(size, size, seed, 6.0)
    n2 = _hash_noise(size, size, seed + 17, 2.5)
    n = (n1 * 0.65 + n2 * 0.35) - 0.5
    h = 0.5 + n * 0.4
    ao = np.ones((size, size), dtype=np.float32)

    if plank_rows > 0:
        yy = np.linspace(0.0, float(plank_rows), size, endpoint=False)[:, None]
        row_id = np.floor(yy)
        row_f = yy - row_id
        seam = np.clip(np.minimum(row_f, 1.0 - row_f) * 14.0, 0.0, 1.0)
        row_jit = ((np.sin(row_id * 19.3 + seed) * 0.5 + 0.5) - 0.5) * 0.14
        streak = _hash_noise(size, size, seed + 53, 18.0)
        # Anisotropic horizontal grain
        streak_row = np.repeat(streak[:, ::4], 4, axis=1)[:, :size]
        n = n * 0.45 + (streak_row - 0.5) * 0.55 + row_jit
        h = (0.35 + row_f * 0.45) * seam + n * 0.15
        ao = np.broadcast_to(0.68 + 0.32 * seam, (size, size)).copy()

    if tile_cols > 0 and plank_rows > 0:
        yy = np.linspace(0.0, float(plank_rows), size, endpoint=False)[:, None]
        row_id = np.floor(yy)
        xx = np.linspace(0.0, float(tile_cols), size, endpoint=False)[None, :] + (row_id % 2.0) * 0.5
        col_f = xx - np.floor(xx)
        seam_x = np.clip(np.minimum(col_f, 1.0 - col_f) * 12.0, 0.0, 1.0)
        ao = np.minimum(ao, np.broadcast_to(0.72 + 0.28 * seam_x, (size, size)))
        h = h * (0.8 + 0.2 * seam_x)

    base = np.array(base_rgb, dtype=np.float32).reshape(1, 1, 3)
    alb = np.clip(base * (1.0 + n[:, :, None] * grain * 2.0) * (0.78 + 0.22 * ao[:, :, None]), 0.0, 1.0)
    r_map = np.clip(rough_val + n * 0.08 + (1.0 - ao) * 0.18, 0.04, 0.99)
    m_map = np.full((size, size), metal_val, dtype=np.float32)

    return {
        "albedo": _img_to_png_bytes(Image.fromarray((alb * 255.0).astype(np.uint8), mode="RGB")),
        "normal": _height_to_normal_png(h, 2.8 if plank_rows > 0 else 1.4),
        "orm": _make_orm_png(ao, r_map, m_map),
    }


def _make_window_glass_tex(size: int = 256, warm_lit: bool = True) -> Dict[str, bytes]:
    img = Image.new("RGB", (size, size), (24, 38, 52))
    dr = ImageDraw.Draw(img)
    # Sky gradient reflection inside pane
    for y in range(size):
        t = y / max(1, size - 1)
        if warm_lit and y > size * 0.45:
            r = int(42 + 65 * (1.0 - t))
            g = int(52 + 50 * (1.0 - t))
            b = int(58 + 30 * (1.0 - t))
        else:
            r = int(38 + 40 * (1.0 - t))
            g = int(58 + 54 * (1.0 - t))
            b = int(82 + 62 * (1.0 - t))
        dr.line([(0, y), (size, y)], fill=(r, g, b))
    # Brushed mullion grid
    mull_col = (58, 62, 68)
    bw = max(4, size // 32)
    for frac in (0.0, 0.5, 1.0):
        px = int(frac * (size - bw))
        dr.rectangle([px, 0, px + bw, size], fill=mull_col)
    for frac in (0.0, 0.34, 0.68, 1.0):
        py = int(frac * (size - bw))
        dr.rectangle([0, py, size, py + bw], fill=mull_col)

    arr = np.asarray(img, dtype=np.float32) / 255.0
    is_mull = (np.abs(arr[:, :, 0] - arr[:, :, 2]) < 0.05) & (arr[:, :, 0] > 0.19) & (arr[:, :, 0] < 0.30)
    rough = np.where(is_mull, 0.42, 0.06).astype(np.float32)
    metal = np.where(is_mull, 0.55, 0.15).astype(np.float32)
    ao = np.where(is_mull, 0.85, 1.0).astype(np.float32)
    h = np.where(is_mull, 0.8, 0.2).astype(np.float32)
    return {
        "albedo": _img_to_png_bytes(img),
        "normal": _height_to_normal_png(h, 2.0),
        "orm": _make_orm_png(ao, rough, metal),
    }


def _make_clock_dial_tex(size: int = 256) -> Dict[str, bytes]:
    img = Image.new("RGB", (size, size), (236, 232, 218))
    dr = ImageDraw.Draw(img)
    cx, cy = size // 2, size // 2
    r = int(size * 0.44)
    dr.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(35, 32, 28), width=4)
    for i in range(12):
        ang = i * math.tau / 12.0 - math.pi * 0.5
        x0 = cx + math.cos(ang) * (r * 0.78)
        y0 = cy + math.sin(ang) * (r * 0.78)
        x1 = cx + math.cos(ang) * (r * 0.94)
        y1 = cy + math.sin(ang) * (r * 0.94)
        dr.line([(x0, y0), (x1, y1)], fill=(25, 25, 28), width=5)
    # Hands at 10:10
    dr.line([(cx, cy), (cx - r * 0.45, cy - r * 0.28)], fill=(20, 20, 24), width=6)
    dr.line([(cx, cy), (cx + r * 0.62, cy - r * 0.34)], fill=(20, 20, 24), width=4)
    h = np.ones((size, size), dtype=np.float32) * 0.5
    return {
        "albedo": _img_to_png_bytes(img),
        "normal": _height_to_normal_png(h, 0.5),
        "orm": _make_orm_png(np.ones_like(h), np.full_like(h, 0.32), np.zeros_like(h)),
    }


def _make_range_mat_tex(size: int = 256) -> Dict[str, bytes]:
    n1 = _hash_noise(size, size, 901, 2.0)
    n2 = _hash_noise(size, size, 902, 5.0)
    xx, yy = np.meshgrid(np.linspace(-1.0, 1.0, size), np.linspace(-1.0, 1.0, size))
    scuff = np.exp(-((xx - 0.32) ** 2 / 0.08 + (yy ** 2) / 0.14))
    base = np.array([0.14, 0.36, 0.15], dtype=np.float32).reshape(1, 1, 3)
    weave = (np.sin(xx * 85.0) * np.sin(yy * 85.0)) * 0.04
    alb = base * (0.90 + 0.20 * n1[:, :, None] + 0.08 * (n2[:, :, None] - 0.5) + weave[:, :, None])
    # Subtle paler/worn brush zone near hitting area + subtle white alignment line
    alb = alb * (1.0 - scuff[:, :, None] * 0.18) + scuff[:, :, None] * np.array([0.08, 0.12, 0.06], dtype=np.float32).reshape(1, 1, 3)
    stripe = (np.abs(yy - 0.55) < 0.015) & (np.abs(xx) < 0.72)
    alb[stripe] = np.array([0.78, 0.80, 0.76], dtype=np.float32)
    alb = np.clip(alb, 0.0, 1.0)
    h = 0.5 + (n1 - 0.5) * 0.35 - scuff * 0.12
    rough = np.clip(0.84 + (n2 - 0.5) * 0.08 + scuff * 0.06, 0.72, 0.96)
    return {
        "albedo": _img_to_png_bytes(Image.fromarray((alb * 255.0).astype(np.uint8), mode="RGB")),
        "normal": _height_to_normal_png(h, 2.2),
        "orm": _make_orm_png(0.85 + 0.15 * n1, rough, np.zeros_like(h)),
    }


def _make_woven_nylon_tex(base_rgb: Tuple[float, float, float], rough_val: float = 0.58, seed: int = 511, size: int = 256) -> Dict[str, bytes]:
    """Ballistic nylon / Cordura woven basketweave PBR texture preserving true base_rgb pigment."""
    yy, xx = np.meshgrid(np.linspace(0.0, 48.0, size, endpoint=False), np.linspace(0.0, 48.0, size, endpoint=False))
    warp = np.sin(xx * math.pi)
    weft = np.sin(yy * math.pi)
    cell = ((np.floor(xx) + np.floor(yy)) % 2) * 2.0 - 1.0
    weave_h = 0.5 + 0.22 * (warp * np.maximum(cell, 0.0) + weft * np.maximum(-cell, 0.0))
    grain = (_hash_noise(size, size, seed, 3.5) - 0.5) * 0.12
    h = np.clip(weave_h + grain, 0.0, 1.0)
    ao = np.clip(0.76 + 0.24 * weave_h, 0.68, 1.0)
    base = np.array(base_rgb, dtype=np.float32).reshape(1, 1, 3)
    alb = np.clip(base * (0.86 + 0.26 * weave_h[:, :, None] + grain[:, :, None] * 0.5), 0.0, 1.0)
    rough = np.clip(rough_val + (1.0 - weave_h) * 0.16 + grain * 0.25, 0.34, 0.94)
    return {
        "albedo": _img_to_png_bytes(Image.fromarray((alb * 255.0).astype(np.uint8), mode="RGB")),
        "normal": _height_to_normal_png(h, 2.2),
        "orm": _make_orm_png(ao, rough, np.zeros_like(h)),
    }


def _make_pebble_leather_tex(base_rgb: Tuple[float, float, float], rough_val: float = 0.44, seed: int = 521, size: int = 256) -> Dict[str, bytes]:
    """Fine pebble-grain full-grain saddle leather PBR texture."""
    n1 = _hash_noise(size, size, seed, 2.2)
    n2 = _hash_noise(size, size, seed + 31, 6.0)
    pebble = np.clip(1.0 - np.abs(n1 - 0.5) * 2.6, 0.0, 1.0)
    h = np.clip(pebble * 0.68 + n2 * 0.32, 0.0, 1.0)
    ao = np.clip(0.74 + 0.26 * pebble, 0.66, 1.0)
    base = np.array(base_rgb, dtype=np.float32).reshape(1, 1, 3)
    alb = np.clip(base * (0.84 + 0.24 * h[:, :, None]), 0.0, 1.0)
    rough = np.clip(rough_val + (1.0 - pebble) * 0.18, 0.28, 0.85)
    return {
        "albedo": _img_to_png_bytes(Image.fromarray((alb * 255.0).astype(np.uint8), mode="RGB")),
        "normal": _height_to_normal_png(h, 2.6),
        "orm": _make_orm_png(ao, rough, np.zeros_like(h)),
    }


def _make_terry_towel_tex(base_rgb: Tuple[float, float, float] = (0.93, 0.92, 0.89), size: int = 256) -> Dict[str, bytes]:
    """Waffle / micro-terry woven golf towel PBR texture with club border stripes."""
    yy, xx = np.meshgrid(np.linspace(0.0, 28.0, size, endpoint=False), np.linspace(0.0, 28.0, size, endpoint=False))
    waffle = (np.cos(xx * math.tau) * np.cos(yy * math.tau)) * 0.5 + 0.5
    fuzz = _hash_noise(size, size, 533, 2.0) * 0.28
    h = np.clip(waffle * 0.72 + fuzz, 0.0, 1.0)
    ao = np.clip(0.72 + 0.28 * waffle, 0.65, 1.0)
    v_norm = np.linspace(0.0, 1.0, size, dtype=np.float32)[:, None]
    stripe_mask = ((v_norm > 0.76) & (v_norm < 0.83)) | ((v_norm > 0.86) & (v_norm < 0.885))
    base = np.array(base_rgb, dtype=np.float32).reshape(1, 1, 3)
    alb_base = np.where(stripe_mask[:, :, None], np.array([0.09, 0.23, 0.14], dtype=np.float32).reshape(1, 1, 3), base)
    alb = np.clip(alb_base * (0.88 + 0.16 * h[:, :, None]), 0.0, 1.0)
    rough = np.clip(0.84 + (1.0 - waffle) * 0.12, 0.74, 0.98)
    return {
        "albedo": _img_to_png_bytes(Image.fromarray((alb * 255.0).astype(np.uint8), mode="RGB")),
        "normal": _height_to_normal_png(h, 2.8),
        "orm": _make_orm_png(ao, rough, np.zeros_like(h)),
    }


def _make_sand_seed_mix_tex(size: int = 256) -> Dict[str, bytes]:
    """Dry silica topdressing sand blended with perennial ryegrass seed specks."""
    fine = _hash_noise(size, size, 541, 1.5)
    seed_n = _hash_noise(size, size, 547, 2.2)
    alb = np.empty((size, size, 3), dtype=np.float32)
    alb[:, :, 0] = 0.74 + (fine - 0.5) * 0.12
    alb[:, :, 1] = 0.66 + (fine - 0.5) * 0.11
    alb[:, :, 2] = 0.48 + (fine - 0.5) * 0.10
    is_seed = seed_n > 0.83
    alb[is_seed] = np.array([0.16, 0.34, 0.14], dtype=np.float32)
    h = np.clip(0.45 + (fine - 0.5) * 0.4 + is_seed.astype(np.float32) * 0.16, 0.0, 1.0)
    return {
        "albedo": _img_to_png_bytes(Image.fromarray((np.clip(alb, 0.0, 1.0) * 255.0).astype(np.uint8), mode="RGB")),
        "normal": _height_to_normal_png(h, 2.6),
        "orm": _make_orm_png(0.84 + 0.16 * h, np.full_like(h, 0.94), np.zeros_like(h)),
    }


def _make_golf_ball_dimple_tex(size: int = 128) -> Dict[str, bytes]:
    """Glossy dimpled white urethane golf ball plunger texture."""
    yy, xx = np.meshgrid(np.linspace(0.0, 10.0, size, endpoint=False), np.linspace(0.0, 5.0, size, endpoint=False))
    fx = (xx - np.floor(xx)) - 0.5
    fy = (yy - np.floor(yy)) - 0.5
    d2 = fx * fx + fy * fy
    dimp = np.clip(1.0 - np.exp(-d2 * 14.0), 0.0, 1.0)
    h = np.clip(0.35 + dimp * 0.65, 0.0, 1.0)
    ao = np.clip(0.82 + 0.18 * dimp, 0.75, 1.0)
    alb = np.full((size, size, 3), 0.95, dtype=np.float32) * (0.94 + 0.06 * h[:, :, None])
    rough = np.clip(0.16 + (1.0 - dimp) * 0.14, 0.12, 0.38)
    return {
        "albedo": _img_to_png_bytes(Image.fromarray((alb * 255.0).astype(np.uint8), mode="RGB")),
        "normal": _height_to_normal_png(h, 3.2),
        "orm": _make_orm_png(ao, rough, np.zeros_like(h)),
    }


def _find_bold_font_path() -> Optional[str]:
    for cand in [
        os.path.join(REPO, "addons", "phantom_camera", "fonts", "Nunito-Black.ttf"),
        os.path.join(REPO, "assets", "fonts", "PlusJakartaSans-Bold.ttf"),
        os.path.join(REPO, "assets", "fonts", "BarlowCondensed-ExtraBold.ttf"),
    ]:
        if os.path.exists(cand):
            return cand
    return None


def bake_flag_emblems() -> int:
    """Renders crisp 512x384 anti-aliased embroidered tournament flag numeral badges for 1..18 + range yardages."""
    os.makedirs(FLAG_EMBLEM_DIR, exist_ok=True)
    font_path = _find_bold_font_path()
    labels = [str(n) for n in range(1, 19)] + ["50", "75", "100", "125", "150", "175", "200", "225", "250", "275"]
    w, h = 512, 384
    count = 0
    for lbl in labels:
        im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        dr = ImageDraw.Draw(im)
        cx, cy = 286, 192
        rad = 112
        # Subtle embroidered navy/charcoal & woven cream-gold circular tournament crest behind number
        dr.ellipse([cx - rad - 5, cy - rad - 5, cx + rad + 5, cy + rad + 5], fill=(20, 26, 34, 224), outline=(232, 200, 118, 252), width=7)
        dr.ellipse([cx - rad + 8, cy - rad + 8, cx + rad - 8, cy + rad - 8], outline=(245, 242, 232, 130), width=2)
        fsize = 132 if len(lbl) == 1 else (114 if len(lbl) == 2 else 82)
        font = ImageFont.truetype(font_path, fsize) if font_path else ImageFont.load_default()
        bbox = dr.textbbox((0, 0), lbl, font=font)
        tw = bbox[2] - bbox[0]
        th = bbox[3] - bbox[1]
        tx = cx - tw * 0.5 - bbox[0]
        ty = cy - th * 0.5 - bbox[1] - 2
        dr.text((tx + 2, ty + 3), lbl, font=font, fill=(10, 12, 16, 185))
        dr.text((tx, ty), lbl, font=font, fill=(252, 249, 238, 252))
        im.save(os.path.join(FLAG_EMBLEM_DIR, f"flag_num_{lbl}.png"), format="PNG", optimize=True)
        count += 1
    return count


# ---------------------------------------------------------------------------
# Lightweight Binary GLB 2.0 Mesh Builder
# ---------------------------------------------------------------------------

class GlbBuilder:
    def __init__(self, name: str, translation: Tuple[float, float, float] = (0.0, 0.0, 0.0)):
        self.name = name
        self.translation = tuple(float(v) for v in translation)
        self.materials: List[Dict] = []
        self.mat_map: Dict[str, int] = {}
        self.prims: Dict[int, Dict[str, List]] = {}
        self.children: List["GlbBuilder"] = []
        self._shared_root: Optional["GlbBuilder"] = None

    def add_child_node(self, name: str, translation: Tuple[float, float, float] = (0.0, 0.0, 0.0)) -> "GlbBuilder":
        root_b = self._shared_root if self._shared_root is not None else self
        child = GlbBuilder(name, translation)
        child._shared_root = root_b
        root_b.children.append(child) if self is root_b else self.children.append(child)
        return child

    def add_material(
        self,
        key: str,
        textures: Dict[str, bytes],
        base_factor: Tuple[float, float, float, float] = (1.0, 1.0, 1.0, 1.0),
        metallic: float = 0.0,
        roughness: float = 1.0,
        double_sided: bool = False,
        emissive_factor: Tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> int:
        root_b = self._shared_root if self._shared_root is not None else self
        if key in root_b.mat_map:
            idx = root_b.mat_map[key]
        else:
            idx = len(root_b.materials)
            root_b.mat_map[key] = idx
            root_b.materials.append({
                "key": key,
                "textures": textures,
                "base_factor": base_factor,
                "metallic": metallic,
                "roughness": roughness,
                "double_sided": double_sided,
                "emissive_factor": emissive_factor,
            })
        if idx not in self.prims:
            self.prims[idx] = {"pos": [], "nrm": [], "uv": [], "idx": []}
        return idx

    def _get_prim(self, mat_idx: int) -> Dict[str, List]:
        if mat_idx not in self.prims:
            self.prims[mat_idx] = {"pos": [], "nrm": [], "uv": [], "idx": []}
        return self.prims[mat_idx]

    def add_tri(
        self,
        mat_idx: int,
        p0: Tuple[float, float, float],
        p1: Tuple[float, float, float],
        p2: Tuple[float, float, float],
        uv0: Tuple[float, float],
        uv1: Tuple[float, float],
        uv2: Tuple[float, float],
    ) -> None:
        v0 = np.array(p0, dtype=np.float32)
        v1 = np.array(p1, dtype=np.float32)
        v2 = np.array(p2, dtype=np.float32)
        n = np.cross(v1 - v0, v2 - v0)
        ln = float(np.linalg.norm(n))
        if ln < 1e-8:
            return
        n = n / ln
        pr = self._get_prim(mat_idx)
        base = len(pr["pos"])
        pr["pos"].extend([v0, v1, v2])
        pr["nrm"].extend([n, n, n])
        pr["uv"].extend([uv0, uv1, uv2])
        pr["idx"].extend([base, base + 1, base + 2])

    def add_quad(
        self,
        mat_idx: int,
        p0: Tuple[float, float, float],
        p1: Tuple[float, float, float],
        p2: Tuple[float, float, float],
        p3: Tuple[float, float, float],
        uv_scale: Tuple[float, float] = (1.0, 1.0),
    ) -> None:
        self.add_tri(mat_idx, p0, p1, p2, (0.0, 0.0), (uv_scale[0], 0.0), (uv_scale[0], uv_scale[1]))
        self.add_tri(mat_idx, p0, p2, p3, (0.0, 0.0), (uv_scale[0], uv_scale[1]), (0.0, uv_scale[1]))

    def add_smooth_grid(
        self,
        mat_idx: int,
        pts: np.ndarray,
        uvs: np.ndarray,
        flip: bool = False,
        uv_scale: Tuple[float, float] = (1.0, 1.0),
        wrap_j: bool = False,
    ) -> None:
        """Adds an (M, N, 3) parametric surface grid with angle/area-weighted smooth vertex normals."""
        m, n, _ = pts.shape
        if m < 2 or n < 2:
            return
        pr = self._get_prim(mat_idx)
        base = len(pr["pos"])
        nrm_acc = np.zeros((m, n, 3), dtype=np.float32)
        tris: List[Tuple[int, int, int, int, int, int]] = []
        for i in range(m - 1):
            for j in range(n - 1):
                q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                if flip:
                    q = [q[0], q[3], q[2], q[1]]
                for a, b, c in ((q[0], q[1], q[2]), (q[0], q[2], q[3])):
                    va, vb, vc = pts[a], pts[b], pts[c]
                    fn = np.cross(vb - va, vc - va)
                    fl = float(np.linalg.norm(fn))
                    if fl > 1e-10:
                        nrm_acc[a] += fn
                        nrm_acc[b] += fn
                        nrm_acc[c] += fn
                        tris.append((a[0], a[1], b[0], b[1], c[0], c[1]))
        if wrap_j and n >= 3:
            seam_sum = nrm_acc[:, 0] + nrm_acc[:, n - 1]
            nrm_acc[:, 0] = seam_sum
            nrm_acc[:, n - 1] = seam_sum
        for i in range(m):
            for j in range(n):
                nn = nrm_acc[i, j]
                ln = float(np.linalg.norm(nn))
                if ln > 1e-8:
                    nn = nn / ln
                else:
                    nn = np.array([0.0, 1.0, 0.0], dtype=np.float32)
                pr["pos"].append(pts[i, j].astype(np.float32))
                pr["nrm"].append(nn.astype(np.float32))
                pr["uv"].append((float(uvs[i, j, 0] * uv_scale[0]), float(uvs[i, j, 1] * uv_scale[1])))
        for i0, j0, i1, j1, i2, j2 in tris:
            pr["idx"].extend([base + i0 * n + j0, base + i1 * n + j1, base + i2 * n + j2])

    def add_sculpted_wheel(
        self,
        m_tire: int,
        m_rim: int,
        m_chrome: int,
        m_brake: int,
        cx: float,
        cy: float,
        cz: float,
        outer_r: float,
        width: float,
        is_left: bool,
        segs: int = 24,
    ) -> None:
        """Builds a smooth-profiled automotive tire, dished rim lip, recessed brake disc, and 10-spoke alloy wheel."""
        rim_r = outer_r * 0.64
        hub_r = outer_r * 0.16
        hw = width * 0.5
        out_dir = 1.0 if is_left else -1.0
        # Smooth toroidal tire cross-section profile around x: inner bead -> sidewall -> tread shoulder -> outer sidewall -> bead
        prof = [
            (-hw * 0.80, rim_r),
            (-hw * 0.98, rim_r + (outer_r - rim_r) * 0.35),
            (-hw * 0.94, outer_r * 0.96),
            (-hw * 0.72, outer_r),
            (0.0, outer_r * 1.006),
            (hw * 0.72, outer_r),
            (hw * 0.94, outer_r * 0.96),
            (hw * 0.98, rim_r + (outer_r - rim_r) * 0.35),
            (hw * 0.80, rim_r),
        ]
        m = segs + 1
        n = len(prof)
        pts = np.zeros((m, n, 3), dtype=np.float32)
        uvs = np.zeros((m, n, 2), dtype=np.float32)
        for i in range(m):
            ang = (i / segs) * math.tau
            ca, sa = math.cos(ang), math.sin(ang)
            for j, (ox, rr) in enumerate(prof):
                pts[i, j] = [cx + ox, cy + ca * rr, cz + sa * rr]
                uvs[i, j] = [i / segs * 4.0, j / (n - 1)]
        self.add_smooth_grid(m_tire, pts, uvs, flip=False)
        # Inner brake backing rotor & drum barrel
        self.add_cylinder(m_brake, cx, cy, cz, rim_r * 0.97, rim_r * 0.97, hw * 1.56, segs, axis="x", cap_ends=True)
        # Outer metallic rim lip ring & recessed center cap
        rim_prof = [
            (out_dir * hw * 0.82, rim_r * 1.02),
            (out_dir * hw * 0.86, rim_r * 0.88),
            (out_dir * hw * 0.48, rim_r * 0.80),
            (out_dir * hw * 0.42, hub_r * 1.05),
            (out_dir * hw * 0.74, hub_r),
        ]
        r_pts = np.zeros((m, len(rim_prof), 3), dtype=np.float32)
        r_uvs = np.zeros((m, len(rim_prof), 2), dtype=np.float32)
        for i in range(m):
            ang = (i / segs) * math.tau
            ca, sa = math.cos(ang), math.sin(ang)
            for j, (ox, rr) in enumerate(rim_prof):
                r_pts[i, j] = [cx + ox, cy + ca * rr, cz + sa * rr]
                r_uvs[i, j] = [i / segs, j / (len(rim_prof) - 1)]
        self.add_smooth_grid(m_rim, r_pts, r_uvs, flip=is_left)
        # 10 metallic alloy spokes + center lug cap
        spoke_x = cx + out_dir * hw * 0.64
        for s_i in range(10):
            sa = (s_i / 10.0) * math.tau
            ca, sn = math.cos(sa), math.sin(sa)
            sr = (hub_r + rim_r * 0.86) * 0.5
            sy, sz = cy + ca * sr, cz + sn * sr
            dy = -sn * 0.015
            dz = ca * 0.015
            y0, z0 = cy + ca * hub_r * 0.8, cz + sn * hub_r * 0.8
            y1, z1 = cy + ca * rim_r * 0.90, cz + sn * rim_r * 0.90
            fx = spoke_x + out_dir * 0.012
            if is_left:
                self.add_quad(m_chrome, (fx, y0 - dy, z0 - dz), (fx, y0 + dy, z0 + dz), (spoke_x - out_dir * 0.01, y1 + dy * 1.4, z1 + dz * 1.4), (spoke_x - out_dir * 0.01, y1 - dy * 1.4, z1 - dz * 1.4))
            else:
                self.add_quad(m_chrome, (fx, y0 + dy, z0 + dz), (fx, y0 - dy, z0 - dz), (spoke_x - out_dir * 0.01, y1 - dy * 1.4, z1 - dz * 1.4), (spoke_x - out_dir * 0.01, y1 + dy * 1.4, z1 + dz * 1.4))
        self.add_cylinder(m_chrome, cx + out_dir * hw * 0.72, cy, cz, hub_r * 0.95, hub_r * 0.85, 0.05, 12, axis="x")

    def add_box(
        self,
        mat_idx: int,
        cx: float,
        cy: float,
        cz: float,
        sx: float,
        sy: float,
        sz: float,
        uv_tile: float = 1.0,
        rot_y: float = 0.0,
        rot_z: float = 0.0,
        rot_x: float = 0.0,
    ) -> None:
        hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
        cx_rot = math.cos(rot_x)
        sx_rot = math.sin(rot_x)
        cy_rot = math.cos(rot_y)
        sy_rot = math.sin(rot_y)
        cz_rot = math.cos(rot_z)
        sz_rot = math.sin(rot_z)

        def xf(lx: float, ly: float, lz: float) -> Tuple[float, float, float]:
            # Z roll, X pitch, then Y yaw
            rx = lx * cz_rot - ly * sz_rot
            ry0 = lx * sz_rot + ly * cz_rot
            ry = ry0 * cx_rot - lz * sx_rot
            rz = ry0 * sx_rot + lz * cx_rot
            wx = rx * cy_rot + rz * sy_rot
            wz = -rx * sy_rot + rz * cy_rot
            return (cx + wx, cy + ry, cz + wz)

        c000 = xf(-hx, -hy, -hz)
        c100 = xf(hx, -hy, -hz)
        c110 = xf(hx, hy, -hz)
        c010 = xf(-hx, hy, -hz)
        c001 = xf(-hx, -hy, hz)
        c101 = xf(hx, -hy, hz)
        c111 = xf(hx, hy, hz)
        c011 = xf(-hx, hy, hz)

        # +Z, -Z, +X, -X, +Y, -Y (CCW outward)
        self.add_quad(mat_idx, c001, c101, c111, c011, (sx * uv_tile, sy * uv_tile))
        self.add_quad(mat_idx, c100, c000, c010, c110, (sx * uv_tile, sy * uv_tile))
        self.add_quad(mat_idx, c101, c100, c110, c111, (sz * uv_tile, sy * uv_tile))
        self.add_quad(mat_idx, c000, c001, c011, c010, (sz * uv_tile, sy * uv_tile))
        self.add_quad(mat_idx, c011, c111, c110, c010, (sx * uv_tile, sz * uv_tile))
        self.add_quad(mat_idx, c000, c100, c101, c001, (sx * uv_tile, sz * uv_tile))

    def add_cylinder(
        self,
        mat_idx: int,
        cx: float,
        cy: float,
        cz: float,
        r_bot: float,
        r_top: float,
        height: float,
        segs: int = 24,
        axis: str = "y",
        cap_ends: bool = True,
        rot_x: float = 0.0,
        rot_y: float = 0.0,
        rot_z: float = 0.0,
    ) -> None:
        hy = height * 0.5
        cxr, sxr = math.cos(rot_x), math.sin(rot_x)
        cyr, syr = math.cos(rot_y), math.sin(rot_y)
        czr, szr = math.cos(rot_z), math.sin(rot_z)

        def pt(ang: float, r: float, h_off: float) -> Tuple[float, float, float]:
            a = math.cos(ang) * r
            b = math.sin(ang) * r
            if axis == "x":
                lx, ly, lz = h_off, a, b
            elif axis == "z":
                lx, ly, lz = a, b, h_off
            else:
                lx, ly, lz = a, h_off, b
            rx = lx * czr - ly * szr
            ry0 = lx * szr + ly * czr
            ry = ry0 * cxr - lz * sxr
            rz0 = ry0 * sxr + lz * cxr
            wx = rx * cyr + rz0 * syr
            wz = -rx * syr + rz0 * cyr
            return (cx + wx, cy + ry, cz + wz)

        segs = max(6, segs)
        pts = np.zeros((2, segs + 1, 3), dtype=np.float32)
        uvs = np.zeros((2, segs + 1, 2), dtype=np.float32)
        for j in range(segs + 1):
            ang = (j / segs) * math.tau
            pts[0, j] = pt(ang, r_bot, -hy)
            pts[1, j] = pt(ang, r_top, hy)
            uvs[0, j] = [j / segs, 0.0]
            uvs[1, j] = [j / segs, 1.0]
        self.add_smooth_grid(mat_idx, pts, uvs, flip=(axis != "y"), wrap_j=True)

        if cap_ends:
            c_top = pt(0.0, 0.0, hy)
            c_bot = pt(0.0, 0.0, -hy)
            for i in range(segs):
                a0 = (i / segs) * math.tau
                a1 = ((i + 1) / segs) * math.tau
                p00 = pt(a0, r_bot, -hy)
                p10 = pt(a1, r_bot, -hy)
                p11 = pt(a1, r_top, hy)
                p01 = pt(a0, r_top, hy)
                uv0 = (0.5 + 0.5 * math.cos(a0), 0.5 + 0.5 * math.sin(a0))
                uv1 = (0.5 + 0.5 * math.cos(a1), 0.5 + 0.5 * math.sin(a1))
                if axis == "y":
                    self.add_tri(mat_idx, c_top, p11, p01, (0.5, 0.5), uv1, uv0)
                    self.add_tri(mat_idx, c_bot, p00, p10, (0.5, 0.5), uv0, uv1)
                else:
                    self.add_tri(mat_idx, c_top, p01, p11, (0.5, 0.5), uv0, uv1)
                    self.add_tri(mat_idx, c_bot, p10, p00, (0.5, 0.5), uv1, uv0)

    def add_sphere(
        self,
        mat_idx: int,
        cx: float,
        cy: float,
        cz: float,
        rx: float,
        ry: float,
        rz: float,
        rings: int = 14,
        segs: int = 24,
    ) -> None:
        rings = max(6, rings)
        segs = max(8, segs)
        pts = np.zeros((rings + 1, segs + 1, 3), dtype=np.float32)
        uvs = np.zeros((rings + 1, segs + 1, 2), dtype=np.float32)
        for ri in range(rings + 1):
            t = (ri / rings) * math.pi - math.pi * 0.5
            ct, st_v = math.cos(t), math.sin(t)
            for si in range(segs + 1):
                ph = (si / segs) * math.tau
                pts[ri, si] = (cx + ct * math.cos(ph) * rx, cy + st_v * ry, cz + ct * math.sin(ph) * rz)
                uvs[ri, si] = [si / segs, ri / rings]
        self.add_smooth_grid(mat_idx, pts, uvs, flip=False, wrap_j=True)

    def add_lathe(
        self,
        mat_idx: int,
        profile: List[Tuple[float, float]],
        cx: float = 0.0,
        cy: float = 0.0,
        cz: float = 0.0,
        segs: int = 28,
        axis: str = "y",
        rot_x: float = 0.0,
        rot_y: float = 0.0,
        rot_z: float = 0.0,
        cap_bot: bool = False,
        cap_top: bool = False,
        uv_scale: Tuple[float, float] = (1.0, 1.0),
    ) -> None:
        """Builds a smooth revolved surface from a list of (radius, axial_coord) rings."""
        if len(profile) < 2:
            return
        cxr, sxr = math.cos(rot_x), math.sin(rot_x)
        cyr, syr = math.cos(rot_y), math.sin(rot_y)
        czr, szr = math.cos(rot_z), math.sin(rot_z)

        def xf_pt(ang: float, r: float, h_val: float) -> Tuple[float, float, float]:
            a = math.cos(ang) * r
            b = math.sin(ang) * r
            if axis == "x":
                lx, ly, lz = h_val, a, b
            elif axis == "z":
                lx, ly, lz = a, b, h_val
            else:
                lx, ly, lz = a, h_val, b
            rx = lx * czr - ly * szr
            ry0 = lx * szr + ly * czr
            ry = ry0 * cxr - lz * sxr
            rz0 = ry0 * sxr + lz * cxr
            wx = rx * cyr + rz0 * syr
            wz = -rx * syr + rz0 * cyr
            return (cx + wx, cy + ry, cz + wz)

        segs = max(8, segs)
        m = len(profile)
        pts = np.zeros((m, segs + 1, 3), dtype=np.float32)
        uvs = np.zeros((m, segs + 1, 2), dtype=np.float32)
        for i, (r, h_v) in enumerate(profile):
            for j in range(segs + 1):
                ang = (j / segs) * math.tau
                pts[i, j] = xf_pt(ang, max(0.0, r), h_v)
                uvs[i, j] = [j / segs, i / max(1, m - 1)]
        self.add_smooth_grid(mat_idx, pts, uvs, flip=(axis != "y"), uv_scale=uv_scale, wrap_j=True)

        if cap_bot and profile[0][0] > 0.0005:
            r0, h0 = profile[0]
            c0 = xf_pt(0.0, 0.0, h0)
            for j in range(segs):
                a0 = (j / segs) * math.tau
                a1 = ((j + 1) / segs) * math.tau
                p0, p1 = xf_pt(a0, r0, h0), xf_pt(a1, r0, h0)
                u0 = (0.5 + 0.5 * math.cos(a0), 0.5 + 0.5 * math.sin(a0))
                u1 = (0.5 + 0.5 * math.cos(a1), 0.5 + 0.5 * math.sin(a1))
                if axis == "y":
                    self.add_tri(mat_idx, c0, p0, p1, (0.5, 0.5), u0, u1)
                else:
                    self.add_tri(mat_idx, c0, p1, p0, (0.5, 0.5), u1, u0)
        if cap_top and profile[-1][0] > 0.0005:
            rt, ht = profile[-1]
            ct = xf_pt(0.0, 0.0, ht)
            for j in range(segs):
                a0 = (j / segs) * math.tau
                a1 = ((j + 1) / segs) * math.tau
                p0, p1 = xf_pt(a0, rt, ht), xf_pt(a1, rt, ht)
                u0 = (0.5 + 0.5 * math.cos(a0), 0.5 + 0.5 * math.sin(a0))
                u1 = (0.5 + 0.5 * math.cos(a1), 0.5 + 0.5 * math.sin(a1))
                if axis == "y":
                    self.add_tri(mat_idx, ct, p1, p0, (0.5, 0.5), u1, u0)
                else:
                    self.add_tri(mat_idx, ct, p0, p1, (0.5, 0.5), u0, u1)

    def add_beveled_box(
        self,
        mat_idx: int,
        cx: float,
        cy: float,
        cz: float,
        sx: float,
        sy: float,
        sz: float,
        bevel: float = 0.006,
        uv_tile: float = 1.0,
        rot_y: float = 0.0,
        rot_z: float = 0.0,
        rot_x: float = 0.0,
    ) -> None:
        """Builds a solid box with rounded/chamfered corners & smooth edge bevels so highlights catch softly."""
        bv = min(bevel, min(sx, sy, sz) * 0.24)
        if bv <= 0.0005:
            self.add_box(mat_idx, cx, cy, cz, sx, sy, sz, uv_tile, rot_y, rot_z, rot_x)
            return
        hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
        ix, iy, iz = hx - bv, hy - bv, hz - bv
        cx_r, sx_r = math.cos(rot_x), math.sin(rot_x)
        cy_r, sy_r = math.cos(rot_y), math.sin(rot_y)
        cz_r, sz_r = math.cos(rot_z), math.sin(rot_z)

        def xf(lx: float, ly: float, lz: float) -> Tuple[float, float, float]:
            rx = lx * cz_r - ly * sz_r
            ry0 = lx * sz_r + ly * cz_r
            ry = ry0 * cx_r - lz * sx_r
            rz = ry0 * sx_r + lz * cx_r
            wx = rx * cy_r + rz * sy_r
            wz = -rx * sy_r + rz * cy_r
            return (cx + wx, cy + ry, cz + wz)

        # Build an 8-ring x 9-angle smooth super-ellipsoid capsule along Y with inner flat extents
        y_levels = [(-hy, 0.0), (-iy, 1.0), (0.0, 1.0), (iy, 1.0), (hy, 0.0)]
        pts = np.zeros((len(y_levels), 9, 3), dtype=np.float32)
        uvs = np.zeros((len(y_levels), 9, 2), dtype=np.float32)
        ring_base = [
            (-ix, -hz), (ix, -hz),
            (hx, -iz), (hx, iz),
            (ix, hz), (-ix, hz),
            (-hx, iz), (-hx, -iz),
            (-ix, -hz),
        ]
        for row_i, (yv, sc) in enumerate(y_levels):
            for col_j, (bx0, bz0) in enumerate(ring_base):
                px_l = bx0 * (1.0 if sc > 0.5 else (ix / max(1e-5, hx) if abs(bx0) > ix + 1e-5 else 1.0))
                pz_l = bz0 * (1.0 if sc > 0.5 else (iz / max(1e-5, hz) if abs(bz0) > iz + 1e-5 else 1.0))
                pts[row_i, col_j] = xf(px_l, yv, pz_l)
                uvs[row_i, col_j] = [col_j * 0.25 * sx * uv_tile, (yv + hy) * uv_tile]
        self.add_smooth_grid(mat_idx, pts, uvs, flip=False, wrap_j=True)
        # Top and bottom crisp flat inset caps
        self.add_quad(mat_idx, xf(-ix, hy, iz), xf(ix, hy, iz), xf(ix, hy, -iz), xf(-ix, hy, -iz), (sx * uv_tile, sz * uv_tile))
        self.add_quad(mat_idx, xf(-ix, -hy, -iz), xf(ix, -hy, -iz), xf(ix, -hy, iz), xf(-ix, -hy, iz), (sx * uv_tile, sz * uv_tile))

    def add_tube_curve(
        self,
        mat_idx: int,
        pts_list: List[Tuple[float, float, float]],
        radii: Union[float, List[float]],
        segs: int = 12,
        cap_ends: bool = True,
        uv_scale: Tuple[float, float] = (1.0, 1.0),
    ) -> None:
        """Sweeps a smooth circular cross-section along a 3D polyline using parallel-transport frames."""
        m = len(pts_list)
        if m < 2:
            return
        r_list = [float(radii)] * m if isinstance(radii, (int, float)) else [float(r) for r in radii]
        spine = [np.array(p, dtype=np.float32) for p in pts_list]
        segs = max(6, segs)
        pts = np.zeros((m, segs + 1, 3), dtype=np.float32)
        uvs = np.zeros((m, segs + 1, 2), dtype=np.float32)

        t_prev = spine[1] - spine[0]
        tl = float(np.linalg.norm(t_prev))
        t_prev = t_prev / max(tl, 1e-6)
        up = np.array([0.0, 1.0, 0.0], dtype=np.float32) if abs(t_prev[1]) < 0.92 else np.array([1.0, 0.0, 0.0], dtype=np.float32)
        n_vec = np.cross(t_prev, up)
        n_vec /= max(float(np.linalg.norm(n_vec)), 1e-6)
        b_vec = np.cross(n_vec, t_prev)
        b_vec /= max(float(np.linalg.norm(b_vec)), 1e-6)

        acc_len = 0.0
        for i in range(m):
            if i == 0:
                t_cur = t_prev
            elif i == m - 1:
                t_cur = spine[-1] - spine[-2]
            else:
                t_cur = spine[i + 1] - spine[i - 1]
            t_cur = t_cur / max(float(np.linalg.norm(t_cur)), 1e-6)
            if i > 0:
                acc_len += float(np.linalg.norm(spine[i] - spine[i - 1]))
                n_vec = n_vec - t_cur * float(np.dot(n_vec, t_cur))
                nl = float(np.linalg.norm(n_vec))
                if nl < 1e-5:
                    up2 = np.array([0.0, 1.0, 0.0], dtype=np.float32) if abs(t_cur[1]) < 0.92 else np.array([1.0, 0.0, 0.0], dtype=np.float32)
                    n_vec = np.cross(t_cur, up2)
                    nl = max(float(np.linalg.norm(n_vec)), 1e-6)
                n_vec /= nl
                b_vec = np.cross(n_vec, t_cur)
                b_vec /= max(float(np.linalg.norm(b_vec)), 1e-6)
            r_cur = r_list[min(i, len(r_list) - 1)]
            for j in range(segs + 1):
                ang = (j / segs) * math.tau
                pts[i, j] = spine[i] + (n_vec * math.cos(ang) + b_vec * math.sin(ang)) * r_cur
                uvs[i, j] = [j / segs, acc_len]
        self.add_smooth_grid(mat_idx, pts, uvs, flip=False, uv_scale=uv_scale, wrap_j=True)

        if cap_ends:
            for j in range(segs):
                self.add_tri(mat_idx, tuple(spine[0]), tuple(pts[0, j]), tuple(pts[0, j + 1]), (0.5, 0.5), (0.0, 0.0), (1.0, 0.0))
                self.add_tri(mat_idx, tuple(spine[-1]), tuple(pts[-1, j + 1]), tuple(pts[-1, j]), (0.5, 0.5), (1.0, 0.0), (0.0, 0.0))

    def add_draped_cloth(
        self,
        mat_idx: int,
        anchor: Tuple[float, float, float],
        width: float,
        length: float,
        wave_amp: float = 0.015,
        hang_tilt: float = 0.08,
        yaw: float = 0.0,
        rows: int = 12,
        cols: int = 12,
        double_layer: bool = True,
    ) -> None:
        """Creates naturally pleated hanging cloth/towel folds hanging downward from a ring/hook."""
        cy_r, sy_r = math.cos(yaw), math.sin(yaw)
        ax, ay, az = anchor
        for side_s, flip_s in ((1.0, False), (-1.0, True)) if double_layer else ((1.0, False),):
            pts = np.zeros((rows, cols, 3), dtype=np.float32)
            uvs = np.zeros((rows, cols, 2), dtype=np.float32)
            for i in range(rows):
                v = i / max(1, rows - 1)
                ly = -v * length
                fold_scale = math.sin(min(1.0, v * 1.4) * math.pi * 0.5)
                cur_w = width * (0.36 + 0.64 * math.sin(min(1.0, v * 2.2) * math.pi * 0.5))
                out_hang = math.sin(v * math.pi) * hang_tilt * 0.35 + v * hang_tilt * 0.25
                for j in range(cols):
                    u = j / max(1, cols - 1)
                    lx = (u - 0.5) * cur_w
                    pleat = math.sin(u * math.pi * 4.5 + v * 1.2) * wave_amp * fold_scale
                    lz = out_hang + pleat + side_s * 0.0025
                    wx = lx * cy_r + lz * sy_r
                    wz = -lx * sy_r + lz * cy_r
                    pts[i, j] = (ax + wx, ay + ly, az + wz)
                    uvs[i, j] = [u, v]
            self.add_smooth_grid(mat_idx, pts, uvs, flip=flip_s)

    def add_pitched_roof(
        self,
        roof_mat: int,
        gable_mat: int,
        cx: float,
        eave_y: float,
        cz: float,
        half_x: float,
        half_z: float,
        ridge_h: float,
        overhang: float = 0.65,
        hipped: bool = True,
        uv_tile: float = 0.35,
    ) -> None:
        rx = half_x + overhang
        rz = half_z + overhang
        e0 = (cx - rx, eave_y, cz + rz)
        e1 = (cx + rx, eave_y, cz + rz)
        e2 = (cx + rx, eave_y, cz - rz)
        e3 = (cx - rx, eave_y, cz - rz)
        ridge_hx = max(0.6, rx - rz * 0.72) if hipped else rx
        rl = (cx - ridge_hx, eave_y + ridge_h, cz)
        rr = (cx + ridge_hx, eave_y + ridge_h, cz)

        self.add_quad(roof_mat, e0, e1, rr, rl, (rx * 2.0 * uv_tile, rz * uv_tile))
        self.add_quad(roof_mat, e2, e3, rl, rr, (rx * 2.0 * uv_tile, rz * uv_tile))
        if hipped:
            self.add_tri(roof_mat, e3, e0, rl, (0.0, 0.0), (rz * uv_tile, 0.0), (rz * 0.5 * uv_tile, ridge_h * uv_tile))
            self.add_tri(roof_mat, e1, e2, rr, (0.0, 0.0), (rz * uv_tile, 0.0), (rz * 0.5 * uv_tile, ridge_h * uv_tile))
        else:
            # Gable vertical walls + overhanging rakes
            g0 = (cx - half_x, eave_y, cz + half_z)
            g1 = (cx + half_x, eave_y, cz + half_z)
            g2 = (cx + half_x, eave_y, cz - half_z)
            g3 = (cx - half_x, eave_y, cz - half_z)
            gl = (cx - half_x, eave_y + ridge_h, cz)
            gr = (cx + half_x, eave_y + ridge_h, cz)
            self.add_tri(gable_mat, g3, g0, gl, (0.0, 0.0), (half_z * 2.0 * uv_tile, 0.0), (half_z * uv_tile, ridge_h * uv_tile))
            self.add_tri(gable_mat, g1, g2, gr, (0.0, 0.0), (half_z * 2.0 * uv_tile, 0.0), (half_z * uv_tile, ridge_h * uv_tile))
            # Underside fascia cap for gable overhang
            self.add_tri(gable_mat, rl, e0, e3, (0.0, 1.0), (0.0, 0.0), (1.0, 0.0))
            self.add_tri(gable_mat, rr, e2, e1, (0.0, 1.0), (0.0, 0.0), (1.0, 0.0))

    def add_anatomical_loft(
        self,
        mat_idx: int,
        rings: List[Tuple[float, float, float, float, float, float]],
        segs: int = 16,
        cap_bot: bool = False,
        cap_top: bool = False,
        uv_scale: Tuple[float, float] = (1.0, 1.0),
    ) -> None:
        """Lofts a smooth elliptical anatomical cross-section along [(cx, cy, cz, rx, rz, pitch_x), ...]."""
        m = len(rings)
        if m < 2:
            return
        segs = max(8, segs)
        pts = np.zeros((m, segs + 1, 3), dtype=np.float32)
        uvs = np.zeros((m, segs + 1, 2), dtype=np.float32)
        for i, ring in enumerate(rings):
            cx, cy, cz, rx, rz = ring[0], ring[1], ring[2], max(0.002, ring[3]), max(0.002, ring[4])
            px = ring[5] if len(ring) > 5 else 0.0
            cpx, spx = math.cos(px), math.sin(px)
            for j in range(segs + 1):
                ang = (j / segs) * math.tau
                lx = math.cos(ang) * rx
                lz0 = math.sin(ang) * rz
                ly = -lz0 * spx
                lz = lz0 * cpx
                pts[i, j] = (cx + lx, cy + ly, cz + lz)
                uvs[i, j] = [j / segs, i / max(1, m - 1)]
        self.add_smooth_grid(mat_idx, pts, uvs, flip=False, uv_scale=uv_scale, wrap_j=True)
        if cap_bot and rings[0][3] > 0.003:
            c0 = (rings[0][0], rings[0][1], rings[0][2])
            for j in range(segs):
                self.add_tri(mat_idx, c0, tuple(pts[0, j]), tuple(pts[0, j + 1]), (0.5, 0.5), (0.0, 0.0), (1.0, 0.0))
        if cap_top and rings[-1][3] > 0.003:
            ct = (rings[-1][0], rings[-1][1], rings[-1][2])
            for j in range(segs):
                self.add_tri(mat_idx, ct, tuple(pts[-1, j + 1]), tuple(pts[-1, j]), (0.5, 0.5), (1.0, 0.0), (0.0, 0.0))

    def export_glb(self, out_path: str) -> Tuple[int, int]:
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        bin_chunks: List[bytes] = []
        buffer_views: List[Dict] = []
        accessors: List[Dict] = []
        images: List[Dict] = []
        textures: List[Dict] = []
        gltf_mats: List[Dict] = []
        gltf_meshes: List[Dict] = []
        gltf_nodes: List[Dict] = []
        total_tris = 0

        def append_bin(data: bytes) -> Tuple[int, int]:
            offset = sum(len(c) for c in bin_chunks)
            pad = (-len(data)) % 4
            bin_chunks.append(data + (b"\x00" * pad))
            return offset, len(data)

        def add_png_tex(png_bytes: bytes) -> int:
            off, ln = append_bin(png_bytes)
            bv_idx = len(buffer_views)
            buffer_views.append({"buffer": 0, "byteOffset": off, "byteLength": ln})
            im_idx = len(images)
            images.append({"bufferView": bv_idx, "mimeType": "image/png"})
            tex_idx = len(textures)
            textures.append({"sampler": 0, "source": im_idx})
            return tex_idx

        def add_vec_accessor(arr: np.ndarray, acc_type: str, target: int, min_v=None, max_v=None) -> int:
            raw = arr.tobytes()
            off, ln = append_bin(raw)
            bv = len(buffer_views)
            buffer_views.append({"buffer": 0, "byteOffset": off, "byteLength": ln, "target": target})
            acc = len(accessors)
            d = {
                "bufferView": bv,
                "componentType": 5126 if arr.dtype == np.float32 else 5125,
                "count": int(arr.shape[0]),
                "type": acc_type,
            }
            if min_v is not None and max_v is not None:
                d["min"] = [float(x) for x in min_v]
                d["max"] = [float(x) for x in max_v]
            accessors.append(d)
            return acc

        def _collect_used_mats(node: "GlbBuilder", used_set: set) -> None:
            for m_i, pr in node.prims.items():
                if pr["idx"]:
                    used_set.add(m_i)
            for ch in node.children:
                _collect_used_mats(ch, used_set)

        used_mats: set = set()
        _collect_used_mats(self, used_mats)
        active_mat_remap: Dict[int, int] = {}
        for m_idx, m in enumerate(self.materials):
            if m_idx not in used_mats:
                continue
            new_m_idx = len(gltf_mats)
            active_mat_remap[m_idx] = new_m_idx
            tx = m["textures"]
            alb_t = add_png_tex(tx["albedo"])
            nrm_t = add_png_tex(tx["normal"])
            orm_t = add_png_tex(tx["orm"])
            mat_def = {
                "name": m["key"],
                "doubleSided": bool(m["double_sided"]),
                "pbrMetallicRoughness": {
                    "baseColorFactor": list(m["base_factor"]),
                    "baseColorTexture": {"index": alb_t},
                    "metallicFactor": float(m["metallic"]),
                    "roughnessFactor": float(m["roughness"]),
                    "metallicRoughnessTexture": {"index": orm_t},
                },
                "normalTexture": {"index": nrm_t, "scale": 1.0},
                "occlusionTexture": {"index": orm_t, "strength": 0.7},
            }
            ef = m["emissive_factor"]
            if ef[0] > 0.001 or ef[1] > 0.001 or ef[2] > 0.001:
                mat_def["emissiveFactor"] = list(ef)
            gltf_mats.append(mat_def)

        def _emit_node(node: "GlbBuilder") -> int:
            nonlocal total_tris
            node_prims: List[Dict] = []
            for m_idx, pr in sorted(node.prims.items()):
                if not pr["idx"] or m_idx not in active_mat_remap:
                    continue
                pos_arr = np.asarray(pr["pos"], dtype=np.float32)
                nrm_arr = np.asarray(pr["nrm"], dtype=np.float32)
                uv_arr = np.asarray(pr["uv"], dtype=np.float32)
                idx_arr = np.asarray(pr["idx"], dtype=np.uint32)
                total_tris += len(idx_arr) // 3
                p_min = pos_arr.min(axis=0).tolist()
                p_max = pos_arr.max(axis=0).tolist()
                node_prims.append({
                    "attributes": {
                        "POSITION": add_vec_accessor(pos_arr, "VEC3", 34962, p_min, p_max),
                        "NORMAL": add_vec_accessor(nrm_arr, "VEC3", 34962),
                        "TEXCOORD_0": add_vec_accessor(uv_arr, "VEC2", 34962),
                    },
                    "indices": add_vec_accessor(idx_arr, "SCALAR", 34963),
                    "material": active_mat_remap[m_idx],
                })
            node_idx = len(gltf_nodes)
            nd: Dict = {"name": node.name}
            if abs(node.translation[0]) > 1e-6 or abs(node.translation[1]) > 1e-6 or abs(node.translation[2]) > 1e-6:
                nd["translation"] = [float(node.translation[0]), float(node.translation[1]), float(node.translation[2])]
            if node_prims:
                mesh_idx = len(gltf_meshes)
                gltf_meshes.append({"name": node.name + "_Mesh", "primitives": node_prims})
                nd["mesh"] = mesh_idx
            gltf_nodes.append(nd)
            child_indices: List[int] = []
            for ch in node.children:
                child_indices.append(_emit_node(ch))
            if child_indices:
                nd["children"] = child_indices
            return node_idx

        root_node_idx = _emit_node(self)

        bin_blob = b"".join(bin_chunks)
        gltf = {
            "asset": {"version": "2.0", "generator": "HeckleGolfSim-Phase6-Builder"},
            "scene": 0,
            "scenes": [{"nodes": [root_node_idx]}],
            "nodes": gltf_nodes,
            "meshes": gltf_meshes,
            "materials": gltf_mats,
            "textures": textures,
            "images": images,
            "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
            "buffers": [{"byteLength": len(bin_blob)}],
            "bufferViews": buffer_views,
            "accessors": accessors,
        }
        json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
        json_pad = (-len(json_bytes)) % 4
        json_bytes += b" " * json_pad

        total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_blob)
        with open(out_path, "wb") as f:
            f.write(struct.pack("<III", 0x46546C67, 2, total_len))
            f.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
            f.write(json_bytes)
            f.write(struct.pack("<II", len(bin_blob), 0x004E4942))
            f.write(bin_blob)

        return total_tris, os.path.getsize(out_path)


# ---------------------------------------------------------------------------
# Clubhouse Archetypes (6 Regional Hero Clubhouses)
# ---------------------------------------------------------------------------

def _add_recessed_window(
    b: GlbBuilder,
    trim_mat: int,
    glass_mat: int,
    dark_mat: int,
    cx: float,
    cy: float,
    cz: float,
    w: float,
    h: float,
    facing: str = "+z",
    panes_x: int = 2,
    panes_y: int = 2,
) -> None:
    """Adds a deeply framed multi-pane 3D architectural window with casing, sill, transom header & mullions."""
    rot_y = {"+z": 0.0, "-z": math.pi, "+x": math.pi * 0.5, "-x": -math.pi * 0.5}.get(facing, 0.0)
    ca, sa = math.cos(rot_y), math.sin(rot_y)

    def place(m: int, lx: float, ly: float, lz: float, sx: float, sy: float, sz: float, uv: float = 0.5) -> None:
        wx = cx + lx * ca + lz * sa
        wz = cz - lx * sa + lz * ca
        b.add_box(m, wx, cy + ly, wz, sx, sy, sz, uv, rot_y=rot_y)

    # Exterior jamb casing & top pediment header + protruding sloped sill
    frame_t = 0.11
    place(trim_mat, -w * 0.5 - frame_t * 0.35, 0.0, 0.05, frame_t, h + frame_t * 1.4, 0.14)
    place(trim_mat, w * 0.5 + frame_t * 0.35, 0.0, 0.05, frame_t, h + frame_t * 1.4, 0.14)
    place(trim_mat, 0.0, h * 0.5 + frame_t * 0.5, 0.07, w + frame_t * 2.2, frame_t * 1.35, 0.18)
    place(trim_mat, 0.0, -h * 0.5 - 0.06, 0.09, w + frame_t * 2.4, 0.13, 0.22)
    # Recessed sky-reflective architectural glass pane
    place(glass_mat, 0.0, 0.0, 0.015, w, h, 0.04, 0.45)
    # Interior dark architectural mullions splitting panes cleanly
    for px_i in range(1, panes_x):
        mx = -w * 0.5 + w * (px_i / panes_x)
        place(dark_mat, mx, 0.0, 0.045, 0.055, h, 0.05)
    for py_i in range(1, panes_y):
        my = -h * 0.5 + h * (py_i / panes_y)
        place(dark_mat, 0.0, my, 0.045, w, 0.055, 0.05)


def _add_clubhouse_common_details(
    b: GlbBuilder,
    wall_mat: int,
    stone_mat: int,
    roof_mat: int,
    trim_mat: int,
    glass_mat: int,
    copper_mat: int,
    wood_mat: int,
    wing_w: float,
    main_w: float,
    main_d: float,
    floors: int,
    hipped: bool,
    with_cupola: bool,
    flat_adobe: bool = False,
) -> None:
    floor_h = 3.45
    wall_h = floors * floor_h
    plinth_top = 0.65
    dark_trim = trim_mat

    # Clean terrain-anchor stone skirt below sill (-4.5m .. +0.65m) + cut-stone watertable cap
    b.add_box(stone_mat, 0.0, (-4.5 + plinth_top) * 0.5, 0.0, main_w + 0.36, 4.5 + plinth_top, main_d + 0.36, 0.45)
    b.add_box(trim_mat, 0.0, plinth_top + 0.07, 0.0, main_w + 0.46, 0.14, main_d + 0.46, 0.6)
    # Lower stone wainscot band on ground level (y=0.72..1.75m) then full-story cladding above
    wain_h = 1.75
    b.add_box(stone_mat, 0.0, (plinth_top + wain_h) * 0.5, 0.0, main_w + 0.12, wain_h - plinth_top, main_d + 0.12, 0.48)
    b.add_box(trim_mat, 0.0, wain_h + 0.05, 0.0, main_w + 0.22, 0.10, main_d + 0.22, 0.6)
    b.add_box(wall_mat, 0.0, (wain_h + wall_h) * 0.5, 0.0, main_w, wall_h - wain_h, main_d, 0.52)

    # Central Projecting Resort Lodge Great-Room Gable (+Z fairway frontage)
    prow_w = main_w * 0.42
    prow_d = 2.6
    prow_z = main_d * 0.5 + prow_d * 0.45
    b.add_box(stone_mat, 0.0, (plinth_top + wain_h) * 0.5, prow_z, prow_w + 0.14, wain_h - plinth_top, prow_d, 0.48)
    b.add_box(wall_mat, 0.0, (wain_h + wall_h) * 0.5, prow_z, prow_w, wall_h - wain_h, prow_d, 0.52)
    # Cathedral glass prow bay + heavy-timber A-frame king-post truss on main gable
    for gx_o in (-prow_w * 0.27, 0.0, prow_w * 0.27):
        _add_recessed_window(b, trim_mat, glass_mat, dark_trim, gx_o, wain_h + 2.35, prow_z + prow_d * 0.5, prow_w * 0.22, wall_h - wain_h - 0.65, "+z", 2, 3)
    if not flat_adobe:
        prow_ridge = max(2.2, prow_w * 0.34)
        # Projecting cross-gable roof spanning Z toward course
        px_h = prow_w * 0.5 + 0.65
        pz_f = prow_z + prow_d * 0.5 + 1.05
        pz_b = prow_z - prow_d * 0.5 - 0.4
        pk_f = (0.0, wall_h + prow_ridge, pz_f)
        pk_b = (0.0, wall_h + prow_ridge, pz_b)
        b.add_quad(roof_mat, (-px_h, wall_h, pz_f), (0.0, wall_h + prow_ridge, pz_f), (0.0, wall_h + prow_ridge, pz_b), (-px_h, wall_h, pz_b), (3.5, 4.5))
        b.add_quad(roof_mat, (0.0, wall_h + prow_ridge, pz_f), (px_h, wall_h, pz_f), (px_h, wall_h, pz_b), (0.0, wall_h + prow_ridge, pz_b), (3.5, 4.5))
        # Gable infill triangle & exposed timber king-post truss
        fz = prow_z + prow_d * 0.5
        b.add_tri(wall_mat, (-prow_w * 0.5, wall_h, fz), (prow_w * 0.5, wall_h, fz), (0.0, wall_h + prow_ridge - 0.15, fz), (0.0, 0.0), (2.2, 0.0), (1.1, 1.2))
        b.add_box(wood_mat, 0.0, wall_h + 0.14, pz_f - 0.22, prow_w + 0.55, 0.24, 0.22, 0.6)
        b.add_box(wood_mat, 0.0, wall_h + prow_ridge * 0.5, pz_f - 0.22, 0.22, prow_ridge * 0.92, 0.22, 0.6)
        for sign in (-1.0, 1.0):
            b.add_box(wood_mat, sign * px_h * 0.5, wall_h + prow_ridge * 0.5, pz_f - 0.12, px_h * 1.18, 0.22, 0.22, 0.6, rot_z=sign * -math.atan2(prow_ridge, px_h))

    # Symmetrical flanking resort wings (Pro Shop & Grill Room)
    if wing_w > 0.5:
        wing_h = wall_h * 0.78
        wing_d = main_d * 0.80
        for sign in (-1.0, 1.0):
            wx = sign * (main_w * 0.5 + wing_w * 0.45)
            b.add_box(stone_mat, wx, (-3.5 + wain_h * 0.85) * 0.5, 0.0, wing_w + 0.22, 3.5 + wain_h * 0.85, wing_d + 0.22, 0.45)
            b.add_box(trim_mat, wx, wain_h * 0.85 + 0.05, 0.0, wing_w + 0.30, 0.10, wing_d + 0.30, 0.6)
            b.add_box(wall_mat, wx, (wain_h * 0.85 + wing_h) * 0.5, 0.0, wing_w, wing_h - wain_h * 0.85, wing_d, 0.52)
            _add_recessed_window(b, trim_mat, glass_mat, dark_trim, wx + sign * 0.3, wain_h * 0.85 + 1.45, wing_d * 0.5, min(2.2, wing_w * 0.58), 1.95, "+z", 2, 2)
            _add_recessed_window(b, trim_mat, glass_mat, dark_trim, wx + sign * 0.3, wain_h * 0.85 + 1.45, -wing_d * 0.5, min(2.2, wing_w * 0.58), 1.95, "-z", 2, 2)
            if flat_adobe:
                b.add_box(trim_mat, wx, wing_h + 0.22, 0.0, wing_w + 0.32, 0.48, wing_d + 0.32, 0.5)
            else:
                b.add_pitched_roof(roof_mat, wall_mat, wx, wing_h, 0.0, wing_w * 0.5, wing_d * 0.5, 2.25, 0.68, hipped, uv_tile=0.45)

    # Corner stone/timber pilasters & fascia bands
    b.add_box(trim_mat, 0.0, wall_h - 0.10, 0.0, main_w + 0.32, 0.32, main_d + 0.32, 0.6)
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            b.add_box(trim_mat, sx * (main_w * 0.5 - 0.06), (wain_h + wall_h) * 0.5, sz * (main_d * 0.5 - 0.06), 0.28, wall_h - wain_h, 0.28, 0.6)

    # Recessed framed windows flanking prow & arrival facade
    for f in range(floors):
        wy = plinth_top + 1.65 + f * floor_h
        for x_frac in (-0.37, -0.25, 0.25, 0.37):
            wx = main_w * x_frac
            _add_recessed_window(b, trim_mat, glass_mat, dark_trim, wx, wy, main_d * 0.5, 1.55, 1.90, "+z", 2, 2)
        for i in range(4):
            wx = -main_w * 0.36 + (main_w * 0.72) * (i / 3.0)
            _add_recessed_window(b, trim_mat, glass_mat, dark_trim, wx, wy, -main_d * 0.5, 1.55, 1.90, "-z", 2, 2)

    # Side facade recessed windows
    for x_sign in (-1.0, 1.0):
        fx = x_sign * (main_w * 0.5)
        for f in range(floors):
            wy = plinth_top + 1.65 + f * floor_h
            for z_off in (-main_d * 0.26, main_d * 0.26):
                _add_recessed_window(b, trim_mat, glass_mat, dark_trim, fx, wy, z_off, 1.45, 1.85, "+x" if x_sign > 0 else "-x", 2, 2)

    # Main roof + exposed rafter tails + rooftop dormers + tapered stone hearth chimney + cupola
    if flat_adobe:
        parapet_y = wall_h + 0.55
        b.add_box(wall_mat, 0.0, wall_h + 0.25, 0.0, main_w + 0.22, 0.75, main_d + 0.22, 0.5)
        b.add_box(trim_mat, 0.0, parapet_y + 0.06, 0.0, main_w + 0.36, 0.16, main_d + 0.36, 0.5)
        for vx in np.linspace(-main_w * 0.42, main_w * 0.42, 10):
            b.add_cylinder(wood_mat, float(vx), wall_h - 0.52, main_d * 0.5 + 0.28, 0.11, 0.11, 0.7, 8, axis="z")
            b.add_cylinder(wood_mat, float(vx), wall_h - 0.52, -main_d * 0.5 - 0.28, 0.11, 0.11, 0.7, 8, axis="z")
    else:
        ridge_h = max(2.8, min(main_w, main_d) * 0.40)
        b.add_pitched_roof(roof_mat, wall_mat, 0.0, wall_h, 0.0, main_w * 0.5, main_d * 0.5, ridge_h, 0.92, hipped, uv_tile=0.45)
        # Exposed timber rafter tails along front and rear eaves
        for rx_r in np.linspace(-main_w * 0.48, main_w * 0.48, 12):
            for sz_e in (-1.0, 1.0):
                b.add_box(wood_mat, float(rx_r), wall_h - 0.12, sz_e * (main_d * 0.5 + 0.42), 0.12, 0.16, 0.85, 0.5)
        # Tapered stone hearth chimney stack + cap
        b.add_box(stone_mat, main_w * 0.31, wall_h + ridge_h * 0.4 + 0.2, -main_d * 0.18, 1.35, ridge_h * 0.9 + 1.2, 1.25, 0.45)
        b.add_box(stone_mat, main_w * 0.31, wall_h + ridge_h * 0.85 + 0.65, -main_d * 0.18, 1.05, ridge_h * 0.65 + 1.4, 0.98, 0.45)
        b.add_box(trim_mat, main_w * 0.31, wall_h + ridge_h + 1.35, -main_d * 0.18, 1.22, 0.18, 1.14, 0.5)
        # Flanking dormer gables overlooking veranda
        for dx_d in (-main_w * 0.28, main_w * 0.28):
            dz_d = main_d * 0.28
            dy_d = wall_h + ridge_h * 0.38
            b.add_box(wall_mat, dx_d, dy_d + 0.45, dz_d, 1.85, 1.25, 1.8, 0.55)
            _add_recessed_window(b, trim_mat, glass_mat, dark_trim, dx_d, dy_d + 0.50, dz_d + 0.90, 1.15, 0.88, "+z", 2, 1)
            b.add_pitched_roof(roof_mat, wall_mat, dx_d, dy_d + 1.08, dz_d, 0.95, 0.95, 0.75, 0.26, False, uv_tile=0.5)
        if with_cupola:
            cup_y = wall_h + ridge_h - 0.32
            b.add_box(trim_mat, 0.0, cup_y + 0.95, 0.0, 2.3, 2.1, 2.3, 0.5)
            for sdir in ("+z", "-z", "+x", "-x"):
                ax_o = 1.16 if sdir[0] == "+" else -1.16
                if "z" in sdir:
                    _add_recessed_window(b, trim_mat, glass_mat, dark_trim, 0.0, cup_y + 1.0, ax_o, 1.45, 1.15, sdir, 2, 2)
                else:
                    _add_recessed_window(b, trim_mat, glass_mat, dark_trim, ax_o, cup_y + 1.0, 0.0, 1.45, 1.15, sdir, 2, 2)
            b.add_pitched_roof(copper_mat, trim_mat, 0.0, cup_y + 2.0, 0.0, 1.15, 1.15, 1.50, 0.30, True)
            b.add_cylinder(copper_mat, 0.0, cup_y + 3.90, 0.0, 0.05, 0.02, 1.25, 8)

    # Course-facing (+Z) Covered Veranda Deck + Stone Masonry Piers + Tapered Timber Columns + Grand Staircase
    ver_w = main_w * 0.94
    ver_d = 4.5
    ver_z = main_d * 0.5 + ver_d * 0.5
    b.add_box(stone_mat, 0.0, (-3.5 + plinth_top) * 0.5, ver_z, ver_w + 0.2, 3.5 + plinth_top, ver_d, 0.45)
    b.add_box(trim_mat, 0.0, plinth_top + 0.04, ver_z, ver_w + 0.32, 0.10, ver_d + 0.16, 0.55)
    porch_y = 3.35
    b.add_box(wood_mat, 0.0, porch_y + 0.12, ver_z - 0.35, ver_w + 0.32, 0.26, ver_d - 0.35, 0.55)
    b.add_pitched_roof(roof_mat, wood_mat, 0.0, porch_y + 0.25, ver_z - 0.35, ver_w * 0.5, (ver_d - 0.35) * 0.5, 1.12, 0.32, True, uv_tile=0.45)
    col_n = 6
    for i in range(col_n):
        cx = -ver_w * 0.46 + (ver_w * 0.92) * (i / (col_n - 1))
        cz = main_d * 0.5 + ver_d - 0.72
        # Stone base craftsman pier + stone cap + tapered cedar post
        b.add_box(stone_mat, cx, plinth_top + 0.55, cz, 0.62, 1.12, 0.62, 0.55)
        b.add_box(trim_mat, cx, plinth_top + 1.14, cz, 0.70, 0.10, 0.70, 0.6)
        b.add_box(wood_mat, cx, (plinth_top + 1.18 + porch_y) * 0.5, cz, 0.28, porch_y - plinth_top - 1.14, 0.28, 0.6)
    # Grand front limestone staircase leading from lawn up onto terrace (center opening)
    stair_w = 5.4
    for step_i in range(4):
        sy = plinth_top - step_i * 0.16
        sz = main_d * 0.5 + ver_d + 0.35 + step_i * 0.42
        b.add_box(trim_mat, 0.0, sy * 0.5, sz, stair_w, sy + 0.4, 0.46, 0.55)
    # Timber veranda railing (leaving central 5.4m staircase opening clear!)
    for rx in (-ver_w * 0.31, ver_w * 0.31):
        rail_w = ver_w * 0.30
        rz = main_d * 0.5 + ver_d - 0.72
        b.add_box(wood_mat, rx, plinth_top + 0.92, rz, rail_w, 0.09, 0.12, 0.6)
        b.add_box(wood_mat, rx, plinth_top + 0.22, rz, rail_w, 0.07, 0.09, 0.6)
        for bal in np.linspace(rx - rail_w * 0.46, rx + rail_w * 0.46, 7):
            b.add_box(trim_mat, float(bal), plinth_top + 0.56, rz, 0.05, 0.64, 0.05, 0.6)

    # Arrival Portico (-Z drive-up drop-off) with stone stairs, mahogany double entry doors, transom glass & porte-cochere
    az = -main_d * 0.5
    b.add_box(stone_mat, 0.0, (-4.5 + plinth_top) * 0.5, az - 1.75, 6.8, 4.5 + plinth_top, 3.6, 0.45)
    b.add_box(trim_mat, 0.0, plinth_top + 0.05, az - 1.75, 7.0, 0.12, 3.8, 0.55)
    b.add_box(wood_mat, 0.0, 3.55, az - 1.75, 7.2, 0.28, 3.9, 0.55)
    b.add_pitched_roof(roof_mat, wood_mat, 0.0, 3.70, az - 1.75, 3.5, 1.9, 1.85, 0.42, False, uv_tile=0.45)
    # Recessed grand arrival mahogany double doors & glazed transom under portico
    b.add_box(trim_mat, 0.0, plinth_top + 1.55, az - 0.04, 3.1, 3.05, 0.18, 0.55)
    b.add_box(wood_mat, -0.68, plinth_top + 1.15, az - 0.10, 1.24, 2.20, 0.10, 0.55)
    b.add_box(wood_mat, 0.68, plinth_top + 1.15, az - 0.10, 1.24, 2.20, 0.10, 0.55)
    b.add_box(glass_mat, 0.0, plinth_top + 2.55, az - 0.09, 2.55, 0.56, 0.08, 0.45)
    for step_i in range(4):
        sy = plinth_top - step_i * 0.16
        sz = az - 3.65 - step_i * 0.42
        b.add_box(trim_mat, 0.0, sy * 0.5, sz, 4.8, sy + 0.45, 0.46, 0.55)
    for sx in (-2.9, 2.9):
        b.add_box(stone_mat, sx, plinth_top + 0.55, az - 3.15, 0.66, 1.14, 0.66, 0.55)
        b.add_box(trim_mat, sx, plinth_top + 1.15, az - 3.15, 0.74, 0.10, 0.74, 0.6)
        b.add_box(wood_mat, sx, 2.35, az - 3.15, 0.28, 2.35, 0.28, 0.6)


def build_clubhouses() -> List[Dict]:
    out = []
    specs = [
        ("clubhouse_georgian", "temperate_parkland", (0.72, 0.36, 0.26), (0.68, 0.65, 0.59), (0.20, 0.22, 0.25), (0.86, 0.84, 0.79), (0.20, 0.40, 0.32), (0.56, 0.38, 0.22), 5.0, 17.0, 11.0, 2, True, True, False, "arch_brick_wall", "arch_stone_wall", "arch_roof_slates"),
        ("clubhouse_modern_cedar", "pnw_alpine", (0.78, 0.58, 0.38), (0.66, 0.62, 0.56), (0.22, 0.23, 0.26), (0.34, 0.32, 0.29), (0.28, 0.30, 0.32), (0.66, 0.46, 0.27), 5.2, 18.0, 11.2, 2, False, False, False, "arch_wood_siding", "arch_stone_wall", "arch_roof_slates"),
        ("clubhouse_stone_tudor", "coastal_links", (0.72, 0.68, 0.60), (0.58, 0.55, 0.49), (0.22, 0.23, 0.26), (0.36, 0.27, 0.19), (0.24, 0.36, 0.30), (0.48, 0.32, 0.20), 4.6, 16.5, 10.4, 2, False, False, False, "arch_stucco", "arch_stone_wall", "arch_roof_slates"),
        ("clubhouse_desert_adobe", "desert_canyon", (0.80, 0.66, 0.50), (0.68, 0.54, 0.40), (0.64, 0.32, 0.20), (0.68, 0.56, 0.44), (0.44, 0.34, 0.26), (0.48, 0.33, 0.21), 4.8, 17.0, 10.8, 1, True, False, True, "arch_stucco", "arch_stone_wall", "arch_clay_roof"),
        ("clubhouse_coastal_shingle", "southeast_subtropical", (0.76, 0.76, 0.72), (0.66, 0.63, 0.57), (0.24, 0.34, 0.32), (0.90, 0.89, 0.86), (0.24, 0.42, 0.35), (0.58, 0.42, 0.26), 4.8, 16.8, 10.8, 2, True, True, False, "arch_wood_siding", "arch_stone_wall", "arch_roof_slates"),
        ("clubhouse_timber_lodge", "boreal_nordic", (0.70, 0.50, 0.31), (0.62, 0.59, 0.55), (0.20, 0.22, 0.24), (0.42, 0.30, 0.18), (0.24, 0.28, 0.26), (0.56, 0.38, 0.22), 5.0, 17.6, 11.2, 2, False, False, False, "arch_wood_siding", "arch_stone_wall", "arch_roof_slates"),
    ]
    glass_tx = _make_window_glass_tex(256, warm_lit=False)
    for (cid, biome, wall_c, stone_c, roof_c, trim_c, cop_c, wood_c, ww, mw, md, fl, hip, cup, adobe, wall_cc0, stone_cc0, roof_cc0) in specs:
        b = GlbBuilder(cid)
        m_wall = b.add_material("wall", _make_solid_pbr_tex(wall_c, 0.72, 0.0, 0.07, 11, 512, plank_rows=14 if not adobe else 0, cc0_mat=wall_cc0))
        m_stone = b.add_material("stone", _make_solid_pbr_tex(stone_c, 0.84, 0.0, 0.09, 22, 512, plank_rows=8, tile_cols=4, cc0_mat=stone_cc0))
        m_roof = b.add_material("roof", _make_solid_pbr_tex(roof_c, 0.76, 0.08 if cid in ("clubhouse_coastal_shingle", "clubhouse_timber_lodge") else 0.0, 0.06, 33, 512, plank_rows=16, tile_cols=10, cc0_mat=roof_cc0))
        m_trim = b.add_material("trim", _make_solid_pbr_tex(trim_c, 0.52, 0.04, 0.03, 44, 256, cc0_mat="arch_stucco" if trim_c[0] > 0.7 else ""))
        m_glass = b.add_material("glass", glass_tx, metallic=0.22, roughness=0.04)
        m_cop = b.add_material("copper", _make_solid_pbr_tex(cop_c, 0.40, 0.65, 0.05, 55, 256))
        m_wood = b.add_material("wood", _make_solid_pbr_tex(wood_c, 0.68, 0.0, 0.08, 66, 512, plank_rows=10, cc0_mat="arch_oak_planks"))
        _add_clubhouse_common_details(b, m_wall, m_stone, m_roof, m_trim, m_glass, m_cop, m_wood, ww, mw, md, fl, hip, cup, flat_adobe=adobe)
        path = os.path.join(ULTRA_ROOT, "architecture", "clubhouses", f"{cid}.glb")
        tris, sz = b.export_glb(path)
        out.append({"id": cid, "biome": biome, "path": f"res://UltraAssets/architecture/clubhouses/{cid}.glb", "tris": tris, "bytes": sz})
    return out


# ---------------------------------------------------------------------------
# Course Storytelling Props (17 PBR Props)
# ---------------------------------------------------------------------------

def build_props() -> List[Dict]:
    out = []
    pdir = os.path.join(ULTRA_ROOT, "props")

    def save(name: str, b: GlbBuilder) -> None:
        tris, sz = b.export_glb(os.path.join(pdir, f"{name}.glb"))
        out.append({"id": name, "path": f"res://UltraAssets/props/{name}.glb", "tris": tris, "bytes": sz})

    tx_wood = _make_solid_pbr_tex((0.52, 0.34, 0.19), 0.56, 0.0, 0.07, 201, 256, plank_rows=14, cc0_mat="arch_oak_planks", preserve_tint=True)
    tx_dark_wood = _make_solid_pbr_tex((0.32, 0.21, 0.12), 0.62, 0.0, 0.08, 202, 256, plank_rows=12, cc0_mat="arch_wood_siding", preserve_tint=True)
    tx_stone = _make_solid_pbr_tex((0.54, 0.52, 0.48), 0.84, 0.0, 0.09, 203, 256, cc0_mat="arch_stone_wall")
    tx_bronze = _make_solid_pbr_tex((0.64, 0.48, 0.22), 0.28, 0.90, 0.03, 204, 128)
    tx_metal = _make_solid_pbr_tex((0.13, 0.14, 0.16), 0.32, 0.82, 0.025, 205, 128)
    tx_green = _make_solid_pbr_tex((0.08, 0.25, 0.13), 0.36, 0.08, 0.03, 206, 256)
    tx_cream = _make_solid_pbr_tex((0.88, 0.86, 0.80), 0.46, 0.0, 0.03, 207, 128)
    tx_white = _make_solid_pbr_tex((0.93, 0.93, 0.91), 0.44, 0.0, 0.03, 208, 128)
    tx_red = _make_solid_pbr_tex((0.72, 0.16, 0.14), 0.44, 0.0, 0.03, 209, 128)
    tx_towel_w = _make_terry_towel_tex((0.92, 0.91, 0.88), 256)
    tx_ball_w = _make_golf_ball_dimple_tex(128)

    # 1-3. Biome Tee Markers (handcrafted beveled wood, stone, bronze)
    b = GlbBuilder("tee_marker_wood")
    mw = b.add_material("wood", tx_wood); mb = b.add_material("bronze", tx_bronze, metallic=0.88, roughness=0.28); mm = b.add_material("metal", tx_metal, metallic=0.86, roughness=0.34)
    b.add_beveled_box(mw, 0.0, 0.056, 0.0, 0.165, 0.072, 0.090, bevel=0.009)
    b.add_beveled_box(mb, 0.0, 0.094, 0.0, 0.112, 0.012, 0.058, bevel=0.003)
    b.add_cylinder(mm, -0.046, -0.03, 0.0, 0.005, 0.007, 0.12, 14)
    b.add_cylinder(mm, 0.046, -0.03, 0.0, 0.005, 0.007, 0.12, 14)
    save("tee_marker_wood", b)

    b = GlbBuilder("tee_marker_stone")
    ms = b.add_material("stone", tx_stone); mb = b.add_material("bronze", tx_bronze, metallic=0.88, roughness=0.28)
    b.add_beveled_box(ms, 0.0, 0.046, 0.0, 0.175, 0.108, 0.112, bevel=0.014)
    b.add_beveled_box(mb, 0.0, 0.101, 0.0, 0.104, 0.010, 0.062, bevel=0.002)
    save("tee_marker_stone", b)

    b = GlbBuilder("tee_marker_bronze")
    mb = b.add_material("bronze", tx_bronze, metallic=0.90, roughness=0.26); mm = b.add_material("metal", tx_metal, metallic=0.88, roughness=0.30)
    b.add_sphere(mb, 0.0, 0.068, 0.0, 0.062, 0.058, 0.062, 14, 24)
    b.add_lathe(mm, [(0.042, 0.0), (0.042, 0.012), (0.026, 0.024), (0.022, 0.038)], 0.0, 0.0, 0.0, 24, cap_bot=True)
    b.add_cylinder(mm, 0.0, -0.04, 0.0, 0.004, 0.008, 0.09, 12)
    save("tee_marker_bronze", b)

    # 4. Tee Sign Post
    b = GlbBuilder("tee_sign_post")
    mw = b.add_material("wood", tx_dark_wood); mb = b.add_material("bronze", tx_bronze, metallic=0.86, roughness=0.30); ms = b.add_material("stone", tx_stone)
    b.add_beveled_box(ms, 0.0, -0.04, 0.0, 0.24, 0.22, 0.24, bevel=0.016)
    b.add_beveled_box(mw, 0.0, 0.56, 0.0, 0.115, 1.12, 0.115, bevel=0.010)
    b.add_beveled_box(mw, 0.0, 1.06, 0.04, 0.62, 0.44, 0.056, bevel=0.010)
    b.add_beveled_box(mb, 0.0, 1.06, 0.06, 0.56, 0.38, 0.02, bevel=0.004)
    b.add_pitched_roof(mb, mw, 0.0, 1.28, 0.04, 0.32, 0.06, 0.12, 0.05, False)
    save("tee_sign_post", b)

    # 5. Classic Par-Aide Cast-Aluminum Pedestal Country Club Ball Washer + Short-Stroke Golf-Ball Plunger & Striped Club Towel
    b = GlbBuilder("ball_washer")
    mg = b.add_material("green_enamel", tx_green, metallic=0.14, roughness=0.30)
    mm = b.add_material("cast_iron", tx_metal, metallic=0.84, roughness=0.38)
    mc = b.add_material("chrome", _make_solid_pbr_tex((0.86, 0.88, 0.90), 0.16, 0.95, 0.015, 212, 128), metallic=0.95, roughness=0.16)
    mb = b.add_material("brass", tx_bronze, metallic=0.90, roughness=0.24)
    mtow = b.add_material("towel", tx_towel_w, metallic=0.0, roughness=0.88, double_sided=True)
    mball = b.add_material("golf_ball", tx_ball_w, metallic=0.0, roughness=0.24)
    # Compact bolted cast-iron floor flange collar + steel pipe pedestal
    b.add_lathe(mm, [
        (0.095, -0.02), (0.095, 0.010), (0.078, 0.022), (0.052, 0.042),
        (0.036, 0.068), (0.026, 0.096),
    ], 0.0, 0.0, 0.0, segs=24, cap_bot=True, cap_top=True)
    b.add_cylinder(mg, 0.0, 0.49, 0.0, 0.021, 0.021, 0.82, 24)
    # Cast aluminum under-tank mounting socket collar
    b.add_lathe(mm, [(0.028, 0.86), (0.042, 0.885), (0.044, 0.915), (0.034, 0.935)], 0.0, 0.0, 0.0, segs=24, cap_bot=True, cap_top=True)
    # Compact Par-Aide squat elliptical clamshell wash tank (lower tub + machined cast flange rim + domed hinged cap)
    tank_pts = [
        (0.030, 0.925), (0.074, 0.940), (0.094, 0.972), (0.098, 1.022),
        (0.096, 1.045), (0.105, 1.054), (0.097, 1.064), (0.088, 1.092),
        (0.064, 1.114), (0.028, 1.122),
    ]
    pts_tank = np.zeros((len(tank_pts), 33, 3), dtype=np.float32)
    uvs_tank = np.zeros((len(tank_pts), 33, 2), dtype=np.float32)
    for ti, (tr_v, ty_v) in enumerate(tank_pts):
        for tj in range(33):
            ang_t = (tj / 32.0) * math.tau
            pts_tank[ti, tj] = (math.cos(ang_t) * tr_v * 0.96, ty_v, math.sin(ang_t) * tr_v * 1.14)
            uvs_tank[ti, tj] = [tj / 32.0, ti / max(1, len(tank_pts) - 1)]
    b.add_smooth_grid(mg, pts_tank, uvs_tank, flip=False, wrap_j=True)
    # Front oval brass nameplate + stainless hex bottom drain plug + upper dark ball-port grommet bezel
    b.add_beveled_box(mb, 0.0, 0.992, 0.110, 0.072, 0.032, 0.010, bevel=0.003)
    b.add_cylinder(mc, 0.068, 0.945, 0.065, 0.010, 0.010, 0.020, 12, axis="x")
    b.add_cylinder(mm, 0.0, 1.078, 0.084, 0.024, 0.024, 0.020, 18, axis="z", rot_x=-0.35)
    # Black rubber top guide grommet + compact short-stroke chrome plunger shaft + standard golf-ball knob
    b.add_lathe(mm, [(0.021, 1.120), (0.021, 1.131), (0.015, 1.138)], 0.0, 0.0, 0.0, segs=20, cap_top=True)
    b.add_cylinder(mc, 0.0, 1.158, 0.0, 0.0072, 0.0072, 0.052, 16)
    b.add_sphere(mball, 0.0, 1.196, 0.0, 0.023, 0.023, 0.023, rings=14, segs=24)
    # Post clamp collar + cast brass J-hook holding softly pleated white micro-terry towel
    b.add_cylinder(mm, 0.0, 0.805, 0.0, 0.026, 0.026, 0.034, 18)
    b.add_tube_curve(mb, [(-0.022, 0.805, 0.0), (-0.082, 0.800, 0.0), (-0.110, 0.812, 0.0), (-0.114, 0.834, 0.0)], [0.007, 0.006, 0.006, 0.0075], segs=10)
    b.add_cylinder(mb, -0.102, 0.795, 0.0, 0.011, 0.011, 0.006, 16, axis="z")
    b.add_draped_cloth(mtow, (-0.102, 0.793, 0.0), width=0.135, length=0.35, wave_amp=0.013, hang_tilt=0.022, yaw=math.pi * 0.5, rows=14, cols=14)
    save("ball_washer", b)

    # 6. Classic Country-Club Scrolled Cast-Iron & Contoured Beveled Teak Tee Bench
    b = GlbBuilder("tee_bench")
    mw = b.add_material("teak", tx_wood); mm = b.add_material("iron", tx_metal, metallic=0.84, roughness=0.34); mb = b.add_material("brass", tx_bronze, metallic=0.90, roughness=0.26)
    for sx in (-0.68, 0.68):
        # Swept cast-iron S-scroll rear stanchion + front leg + scrolled armrest + flanged foot pads
        b.add_tube_curve(mm, [
            (sx, 0.01, -0.22), (sx, 0.22, -0.20), (sx, 0.41, -0.18),
            (sx, 0.60, -0.23), (sx, 0.82, -0.29),
        ], [0.028, 0.022, 0.022, 0.020, 0.018], segs=12)
        b.add_tube_curve(mm, [
            (sx, 0.01, 0.19), (sx, 0.22, 0.18), (sx, 0.41, 0.17),
            (sx, 0.56, 0.16), (sx, 0.61, 0.08), (sx, 0.60, -0.18),
        ], [0.026, 0.021, 0.020, 0.018, 0.019, 0.018], segs=12)
        b.add_cylinder(mm, sx, 0.008, -0.22, 0.042, 0.036, 0.016, 16)
        b.add_cylinder(mm, sx, 0.008, 0.19, 0.042, 0.036, 0.016, 16)
        b.add_beveled_box(mm, sx, 0.39, -0.01, 0.034, 0.032, 0.40, bevel=0.005)
        b.add_beveled_box(mw, sx, 0.618, 0.01, 0.056, 0.026, 0.34, bevel=0.007)
    # Rear cross tie-rod + center support strap
    b.add_cylinder(mm, 0.0, 0.36, -0.17, 0.012, 0.012, 1.36, 12, axis="x")
    # 5 contoured cambered beveled teak seat slats
    for sy_off, sz_s, rx_s in [(0.425, 0.165, 0.12), (0.436, 0.088, 0.04), (0.438, 0.008, 0.0), (0.434, -0.072, -0.03), (0.430, -0.150, -0.05)]:
        b.add_beveled_box(mw, 0.0, sy_off, sz_s, 1.62, 0.034, 0.068, bevel=0.008, rot_x=rx_s)
    # 3 arched beveled teak backrest slats with satin brass bolt heads
    for by_b, bz_b, rx_b in [(0.60, -0.215, -0.18), (0.71, -0.242, -0.20), (0.81, -0.272, -0.22)]:
        b.add_beveled_box(mw, 0.0, by_b, bz_b, 1.62, 0.076, 0.028, bevel=0.007, rot_x=rx_b)
        for bx_bolt in (-0.68, 0.68):
            b.add_sphere(mb, bx_bolt, by_b, bz_b + 0.014, 0.008, 0.008, 0.006, 6, 10)
    save("tee_bench", b)

    # 7. Trash Bin
    b = GlbBuilder("trash_bin")
    mw = b.add_material("wood", tx_dark_wood); mm = b.add_material("metal", tx_metal)
    b.add_cylinder(mm, 0.0, 0.34, 0.0, 0.22, 0.24, 0.76, 24)
    for i in range(14):
        ang = i * math.tau / 14.0
        b.add_beveled_box(mw, math.cos(ang) * 0.245, 0.36, math.sin(ang) * 0.245, 0.07, 0.66, 0.028, bevel=0.005, rot_y=-ang)
    b.add_lathe(mm, [(0.26, 0.70), (0.255, 0.74), (0.16, 0.81), (0.14, 0.825)], 0.0, 0.0, 0.0, segs=24, cap_top=True)
    save("trash_bin", b)

    # 8. Open-Hopper Hooded Cedar Divot Sand & Seed Mix Caddy + Stainless Scoop & Enameled Companion Bucket
    b = GlbBuilder("divot_box")
    mg = b.add_material("green", tx_green, metallic=0.10, roughness=0.36)
    mw = b.add_material("wood", tx_dark_wood)
    mw_light = b.add_material("oak", tx_wood)
    mb = b.add_material("bronze", tx_bronze, metallic=0.90, roughness=0.26)
    mm = b.add_material("metal", tx_metal, metallic=0.84, roughness=0.38)
    tx_stainless = _make_solid_pbr_tex((0.80, 0.82, 0.84), 0.22, 0.94, 0.02, 210, 128)
    ms_pail = b.add_material("pail", tx_stainless, metallic=0.94, roughness=0.20)
    tx_sand_mix = _make_sand_seed_mix_tex(256)
    m_sand = b.add_material("sand_mix", tx_sand_mix)
    # 4 Slim chamfered cedar corner legs raising bin cleanly above turf + pyramid post tops
    for sx in (-0.165, 0.165):
        for sz in (-0.115, 0.115):
            b.add_beveled_box(mw, sx, 0.155, sz, 0.036, 0.32, 0.036, bevel=0.005)
    # Dark anodized galvanized inner hopper box + horizontal oiled-cedar boards (unified warm cedar, no zebra stripes!)
    b.add_beveled_box(mm, 0.0, 0.185, 0.0, 0.305, 0.225, 0.205, bevel=0.006)
    for r_i, sy_slat in enumerate(np.linspace(0.088, 0.278, 5)):
        slat_m = mw_light if r_i != 2 else mg
        for sz in (-0.110, 0.110):
            b.add_beveled_box(slat_m, 0.0, float(sy_slat), sz, 0.312, 0.036, 0.016, bevel=0.004)
        for sx in (-0.160, 0.160):
            b.add_beveled_box(slat_m, sx, float(sy_slat), 0.0, 0.016, 0.036, 0.205, bevel=0.004)
    # Sculpted real sand & grass-seed mix mound visibly filling the open hopper top + stainless scoop handle!
    pts_s = np.zeros((7, 7, 3), dtype=np.float32)
    uvs_s = np.zeros((7, 7, 2), dtype=np.float32)
    for si in range(7):
        vs = si / 6.0
        zs = -0.095 + vs * 0.190
        for sj in range(7):
            us = sj / 6.0
            xs = -0.142 + us * 0.284
            dome = math.sin(us * math.pi) * math.sin(vs * math.pi)
            ys = 0.278 + 0.038 * dome + 0.006 * math.sin(us * 9.0 + vs * 7.0) * dome
            pts_s[si, sj] = (xs, ys, zs)
            uvs_s[si, sj] = [us * 1.4, vs * 1.4]
    b.add_smooth_grid(m_sand, pts_s, uvs_s, flip=False)
    # Propped hinged beveled cedar & hunter-green overhang lid (~25 deg raised cleanly at back hinge so sand is visible!)
    b.add_beveled_box(mw_light, 0.0, 0.365, -0.005, 0.38, 0.022, 0.27, bevel=0.005, rot_x=-0.38)
    b.add_beveled_box(mg, 0.0, 0.376, -0.005, 0.32, 0.012, 0.21, bevel=0.004, rot_x=-0.38)
    for hx in (-0.10, 0.10):
        b.add_beveled_box(mb, hx, 0.312, -0.118, 0.034, 0.016, 0.038, bevel=0.003)
    # Tucked brushed stainless-steel scoop resting right inside the sand pile + bronze handle & plaque
    b.add_lathe(ms_pail, [(0.022, -0.028), (0.020, 0.026), (0.009, 0.042), (0.0065, 0.110)], 0.055, 0.305, 0.045, segs=18, rot_z=-0.65, rot_x=0.35, cap_bot=True, cap_top=True)
    b.add_beveled_box(mb, 0.0, 0.184, 0.120, 0.140, 0.046, 0.008, bevel=0.002)
    for sx in (-0.170, 0.170):
        sgn = 1.0 if sx > 0 else -1.0
        b.add_tube_curve(mm, [
            (sx, 0.205, -0.045), (sx + sgn * 0.018, 0.195, -0.038),
            (sx + sgn * 0.022, 0.185, 0.0),
            (sx + sgn * 0.018, 0.195, 0.038), (sx, 0.205, 0.045),
        ], 0.0055, segs=10)
    # Cleanly spaced companion enameled hunter-green range sand bucket with rolled stainless rim & bail (zero leg overlap!)
    bx_pail = 0.360
    b.add_lathe(mg, [
        (0.068, 0.0), (0.072, 0.012), (0.071, 0.018),
        (0.084, 0.105), (0.096, 0.190),
    ], bx_pail, 0.0, 0.0, segs=32, cap_bot=True)
    b.add_lathe(ms_pail, [(0.095, 0.188), (0.104, 0.196), (0.098, 0.205), (0.090, 0.200)], bx_pail, 0.0, 0.0, segs=32)
    b.add_lathe(m_sand, [(0.091, 0.168), (0.056, 0.184), (0.012, 0.192)], bx_pail, 0.0, 0.0, segs=24, cap_top=True)
    b.add_tube_curve(mm, [
        (bx_pail, 0.185, -0.100), (bx_pail - 0.010, 0.248, -0.082), (bx_pail - 0.015, 0.275, -0.042),
        (bx_pail - 0.015, 0.275, 0.042), (bx_pail - 0.010, 0.248, 0.082), (bx_pail, 0.185, 0.100),
    ], 0.0038, segs=10)
    b.add_lathe(mw_light, [
        (0.005, -0.040), (0.011, -0.032), (0.013, 0.0), (0.011, 0.032), (0.005, 0.040),
    ], bx_pail - 0.015, 0.275, 0.0, segs=16, axis="z", cap_bot=True, cap_top=True)
    save("divot_box", b)

    # 9. Yardage Plate (flush fairway marker)
    b = GlbBuilder("yardage_plate")
    ms = b.add_material("stone", tx_stone); mb = b.add_material("bronze", tx_bronze)
    b.add_cylinder(ms, 0.0, 0.005, 0.0, 0.22, 0.20, 0.03, 18)
    b.add_cylinder(mb, 0.0, 0.022, 0.0, 0.15, 0.14, 0.012, 18)
    save("yardage_plate", b)

    # 10. Yardage Stake
    b = GlbBuilder("yardage_stake")
    mw = b.add_material("white", tx_white); mb = b.add_material("black", tx_metal)
    b.add_cylinder(mw, 0.0, 0.36, 0.0, 0.032, 0.028, 0.88, 10)
    b.add_cylinder(mb, 0.0, 0.65, 0.0, 0.031, 0.031, 0.12, 10)
    save("yardage_stake", b)

    # 11. Hazard Stake (white base, tinted per instance color!)
    b = GlbBuilder("hazard_stake")
    mw = b.add_material("white", tx_white)
    b.add_box(mw, 0.0, 0.28, 0.0, 0.042, 0.72, 0.042, rot_z=0.14)
    save("hazard_stake", b)

    # 12. Bunker Rake (resting flat beside bunker lip)
    b = GlbBuilder("bunker_rake")
    mw = b.add_material("wood", tx_wood); mm = b.add_material("green", tx_green)
    b.add_cylinder(mw, 0.0, 0.024, 0.0, 0.015, 0.013, 1.38, 10, axis="z")
    b.add_box(mm, 0.0, 0.028, 0.70, 0.38, 0.028, 0.045)
    for tx_off in np.linspace(-0.16, 0.16, 11):
        b.add_cylinder(mm, float(tx_off), 0.008, 0.70, 0.005, 0.003, 0.055, 6)
    save("bunker_rake", b)

    # 13. Flush Fairway Sprinkler Head
    b = GlbBuilder("sprinkler_head")
    mm = b.add_material("metal", tx_metal); mb = b.add_material("bronze", tx_bronze)
    b.add_cylinder(mm, 0.0, 0.004, 0.0, 0.11, 0.11, 0.024, 16)
    b.add_cylinder(mb, 0.0, 0.018, 0.0, 0.055, 0.050, 0.008, 14)
    save("sprinkler_head", b)

    # 14. Patio Umbrella Set
    b = GlbBuilder("patio_set")
    mm = b.add_material("metal", tx_metal); mw = b.add_material("wood", tx_wood); mc = b.add_material("cream", tx_cream)
    b.add_cylinder(mm, 0.0, 0.36, 0.0, 0.045, 0.045, 0.72, 10)
    b.add_cylinder(mw, 0.0, 0.74, 0.0, 0.62, 0.62, 0.045, 16)
    b.add_cylinder(mm, 0.0, 1.55, 0.0, 0.022, 0.022, 1.75, 8)
    b.add_pitched_roof(mc, mc, 0.0, 2.08, 0.0, 1.15, 1.15, 0.44, 0.0, True)
    for ang in (0.0, math.pi * 0.5, math.pi, math.pi * 1.5):
        cx, cz = math.cos(ang) * 0.92, math.sin(ang) * 0.92
        b.add_box(mm, cx, 0.44, cz, 0.42, 0.04, 0.42)
        b.add_box(mm, cx, 0.22, cz, 0.34, 0.44, 0.34)
    save("patio_set", b)

    # 15. Putting Clock
    b = GlbBuilder("putting_clock")
    mm = b.add_material("metal", tx_metal); mb = b.add_material("bronze", tx_bronze); md = b.add_material("dial", _make_clock_dial_tex(256))
    b.add_cylinder(mm, 0.0, 0.06, 0.0, 0.26, 0.18, 0.20, 14)
    b.add_cylinder(mm, 0.0, 1.05, 0.0, 0.075, 0.055, 1.90, 12)
    b.add_cylinder(mb, 0.0, 2.25, 0.0, 0.36, 0.36, 0.22, 20, axis="z")
    b.add_cylinder(md, 0.0, 2.25, 0.0, 0.30, 0.30, 0.24, 20, axis="z")
    save("putting_clock", b)

    # 16. Stone Planter
    b = GlbBuilder("stone_planter")
    ms = b.add_material("stone", tx_stone); md = b.add_material("soil", _make_solid_pbr_tex((0.18, 0.13, 0.09), 0.94, 0.0, 0.10, 216, 128))
    mf = b.add_material("flora", _make_solid_pbr_tex((0.20, 0.38, 0.16), 0.85, 0.0, 0.12, 217, 128))
    b.add_box(ms, 0.0, 0.22, 0.0, 1.15, 0.56, 1.15)
    b.add_box(md, 0.0, 0.46, 0.0, 0.96, 0.10, 0.96)
    b.add_sphere(mf, 0.0, 0.68, 0.0, 0.46, 0.32, 0.46, 6, 10)
    save("stone_planter", b)

    # 17. Golf Cart (sculpted smooth cowl, canopy, leather seats, wheels)
    b = GlbBuilder("golf_cart")
    mc = b.add_material("paint", _make_solid_pbr_tex((0.92, 0.90, 0.84), 0.24, 0.18, 0.02, 220, 128))
    mm = b.add_material("trim", tx_metal, metallic=0.65, roughness=0.42)
    mrim = b.add_material("alloy", _make_solid_pbr_tex((0.82, 0.84, 0.86), 0.22, 0.88, 0.01, 222, 128), metallic=0.88, roughness=0.22)
    mtire = b.add_material("tire", _make_solid_pbr_tex((0.10, 0.10, 0.11), 0.84, 0.0, 0.03, 223, 128), metallic=0.0, roughness=0.84)
    mseat = b.add_material("seat", _make_solid_pbr_tex((0.68, 0.56, 0.39), 0.64, 0.0, 0.04, 221, 128))
    mglass = b.add_material("glass", _make_window_glass_tex(128, False), metallic=0.18, roughness=0.04)
    # Sculpted curved lower chassis + rounded front cowl
    b.add_box(mm, 0.0, 0.24, 0.0, 1.12, 0.12, 2.26)
    z_cart = [-1.14, -1.04, -0.78, -0.52, -0.15, 0.35, 0.88, 1.10]
    w_cart = [0.46, 0.54, 0.58, 0.58, 0.56, 0.58, 0.58, 0.52]
    y_bot  = [0.30, 0.26, 0.26, 0.24, 0.24, 0.26, 0.28, 0.32]
    y_top  = [0.56, 0.72, 0.82, 0.78, 0.44, 0.58, 0.64, 0.56]
    pts_c = np.zeros((len(z_cart), 5, 3), dtype=np.float32)
    uvs_c = np.zeros((len(z_cart), 5, 2), dtype=np.float32)
    for i in range(len(z_cart)):
        ww, zc, yb, yt = w_cart[i], z_cart[i], y_bot[i], y_top[i]
        ym = (yb + yt) * 0.52
        ring = [(-ww * 0.92, yb, zc), (-ww, ym, zc), (0.0, yt + (0.03 if i < 4 else 0.0), zc), (ww, ym, zc), (ww * 0.92, yb, zc)]
        for j, p in enumerate(ring):
            pts_c[i, j] = p
            uvs_c[i, j] = [i / len(z_cart), j / 4.0]
    b.add_smooth_grid(mc, pts_c, uvs_c, flip=False)
    # Contoured bolster seats + backrest + armrests
    b.add_box(mseat, 0.0, 0.66, 0.05, 1.02, 0.14, 0.52)
    b.add_box(mseat, 0.0, 0.72, -0.14, 1.00, 0.08, 0.16)
    b.add_box(mseat, 0.0, 0.98, 0.30, 0.98, 0.40, 0.11)
    # Curved roof canopy + 4 slim steel roof struts + tilted windshield
    b.add_box(mc, 0.0, 1.74, 0.06, 1.18, 0.07, 1.66)
    b.add_box(mm, 0.0, 1.70, 0.06, 1.21, 0.04, 1.70)
    for sx in (-0.52, 0.52):
        b.add_cylinder(mm, sx, 1.22, -0.58, 0.017, 0.017, 1.04, 8)
        b.add_cylinder(mm, sx, 1.20, 0.84, 0.017, 0.017, 1.08, 8)
    b.add_box(mglass, 0.0, 1.28, -0.58, 0.98, 0.72, 0.025)
    # 4 Sculpted turf tires + silver hubs
    for wx in (-0.54, 0.54):
        for wz in (-0.78, 0.76):
            b.add_sculpted_wheel(mtire, mrim, mrim, mm, wx, 0.22, wz, 0.22, 0.16, wx > 0, segs=18)
    save("golf_cart", b)

    return out


# ---------------------------------------------------------------------------
# Vehicles & Ambient Life
# ---------------------------------------------------------------------------

def _car_arch_lift(z: float, wz_front: float, wz_rear: float, arch_r: float, wheel_cy: float, sill_y: float) -> float:
    lift = 0.0
    for wz in (wz_front, wz_rear):
        dz = abs(z - wz)
        if dz < arch_r:
            arch_y = wheel_cy + math.sqrt(max(0.0, arch_r * arch_r - dz * dz))
            lift = max(lift, max(0.0, arch_y - sill_y))
    return lift


def _build_sculpted_car(is_suv: bool, vdir: str) -> Dict:
    name = "car_suv" if is_suv else "car_sedan"
    b = GlbBuilder(name)

    tx_paint = _make_solid_pbr_tex((0.94, 0.94, 0.95), 0.16, 0.56, 0.015, 301, 128)
    tx_tire = _make_solid_pbr_tex((0.10, 0.10, 0.11), 0.84, 0.02, 0.04, 302, 128)
    tx_rim = _make_solid_pbr_tex((0.80, 0.82, 0.85), 0.18, 0.90, 0.01, 303, 128)
    tx_chrome = _make_solid_pbr_tex((0.88, 0.90, 0.92), 0.12, 0.96, 0.01, 304, 64)
    tx_trim = _make_solid_pbr_tex((0.13, 0.14, 0.16), 0.58, 0.12, 0.02, 305, 128)
    tx_head = _make_solid_pbr_tex((0.95, 0.97, 1.00), 0.08, 0.10, 0.01, 306, 64)
    tx_tail = _make_solid_pbr_tex((0.78, 0.08, 0.08), 0.18, 0.10, 0.01, 307, 64)
    tx_glass = _make_solid_pbr_tex((0.018, 0.024, 0.032), 0.05, 0.04, 0.01, 308, 128)

    mp = b.add_material("paint", tx_paint, metallic=0.18, roughness=0.22)
    mt = b.add_material("tire", tx_tire, metallic=0.02, roughness=0.88)
    mr = b.add_material("alloy_rim", tx_rim, metallic=0.88, roughness=0.20)
    mc = b.add_material("chrome", tx_chrome, metallic=0.95, roughness=0.14)
    mk = b.add_material("trim_black", tx_trim, metallic=0.08, roughness=0.64)
    mh = b.add_material("headlight", tx_head, metallic=0.10, roughness=0.08, emissive_factor=(0.45, 0.48, 0.52))
    ml = b.add_material("taillight", tx_tail, metallic=0.10, roughness=0.16, emissive_factor=(0.35, 0.03, 0.03))
    mg = b.add_material("glass", tx_glass, metallic=0.04, roughness=0.05)

    # Smooth longitudinal profile stations (+Z forward)
    if is_suv:
        half_w_base = 0.94
        wheel_r, wheel_w = 0.37, 0.25
        wz_f, wz_r = 1.44, -1.44
        stations = [
            # z, hw, sill_y, hip_y, deck_y, cab_w, roof_y
            (-2.34, 0.80, 0.32, 0.78, 0.98, 0.72, 1.02),
            (-2.14, 0.90, 0.27, 0.95, 1.04, 0.76, 1.50),
            (-1.82, 0.94, 0.25, 0.98, 1.05, 0.76, 1.62),
            (-1.44, 0.96, 0.24, 1.00, 1.06, 0.76, 1.65),
            (-0.75, 0.94, 0.23, 0.99, 1.06, 0.76, 1.66),
            ( 0.05, 0.94, 0.23, 0.99, 1.05, 0.76, 1.65),
            ( 0.55, 0.94, 0.24, 0.98, 1.04, 0.75, 1.58),
            ( 1.02, 0.95, 0.25, 0.96, 1.02, 0.82, 1.04),
            ( 1.44, 0.96, 0.25, 0.92, 0.98, 0.80, 1.00),
            ( 1.92, 0.91, 0.26, 0.84, 0.90, 0.72, 0.92),
            ( 2.24, 0.82, 0.28, 0.70, 0.78, 0.62, 0.80),
            ( 2.34, 0.68, 0.34, 0.56, 0.64, 0.48, 0.66),
        ]
        cab_range = (1, 7)
    else:
        half_w_base = 0.90
        wheel_r, wheel_w = 0.33, 0.23
        wz_f, wz_r = 1.40, -1.36
        stations = [
            (-2.32, 0.74, 0.28, 0.74, 0.92, 0.66, 0.94),
            (-2.14, 0.86, 0.22, 0.89, 0.96, 0.72, 0.98),
            (-1.76, 0.90, 0.20, 0.93, 0.98, 0.74, 1.18),
            (-1.36, 0.92, 0.19, 0.94, 0.99, 0.72, 1.35),
            (-0.75, 0.90, 0.18, 0.93, 0.98, 0.72, 1.41),
            (-0.10, 0.90, 0.18, 0.92, 0.97, 0.72, 1.42),
            ( 0.38, 0.90, 0.19, 0.90, 0.96, 0.72, 1.34),
            ( 0.86, 0.91, 0.20, 0.88, 0.94, 0.78, 0.97),
            ( 1.40, 0.92, 0.20, 0.84, 0.90, 0.76, 0.92),
            ( 1.88, 0.88, 0.21, 0.76, 0.82, 0.68, 0.84),
            ( 2.20, 0.78, 0.23, 0.64, 0.70, 0.56, 0.72),
            ( 2.30, 0.64, 0.28, 0.52, 0.58, 0.44, 0.60),
        ]
        cab_range = (2, 7)

    arch_r = wheel_r + 0.09
    wheel_cy = wheel_r
    # Parametric outer lower body loft (sill -> mid-flare -> shoulder -> top hood/beltline -> deck crown)
    m_st = len(stations)
    n_ring = 9
    pts_b = np.zeros((m_st, n_ring, 3), dtype=np.float32)
    uvs_b = np.zeros((m_st, n_ring, 2), dtype=np.float32)
    for i, (z, hw, sy, hy, dy, cw, ry) in enumerate(stations):
        lift = _car_arch_lift(z, wz_f, wz_r, arch_r, wheel_cy, sy)
        s_eff = sy + lift
        flare = min(0.05, lift * 0.25)
        ym = (s_eff + hy) * 0.52
        ring = [
            (-(hw * 0.88 + flare * 0.4), s_eff, z),
            (-(hw + flare), ym, z),
            (-(hw * 0.95), hy, z),
            (-(cw + 0.06), dy, z),
            (0.0, dy + 0.04, z),
            ((cw + 0.06), dy, z),
            ((hw * 0.95), hy, z),
            ((hw + flare), ym, z),
            ((hw * 0.88 + flare * 0.4), s_eff, z),
        ]
        for j, pt in enumerate(ring):
            pts_b[i, j] = pt
            uvs_b[i, j] = [i / (m_st - 1), j / (n_ring - 1)]
    b.add_smooth_grid(mp, pts_b, uvs_b, flip=False)

    # Solid closed Rear Fascia + Front Nose End-Caps + Matte-Black Bumper Valances (zero open shell edges!)
    z_r0, hw_r0, sy_r0, hy_r0, dy_r0, cw_r0, _ = stations[0]
    z_f0, hw_f0, sy_f0, hy_f0, dy_f0, cw_f0, _ = stations[-1]
    b.add_box(mp, 0.0, (sy_r0 + dy_r0) * 0.5, z_r0 + 0.02, hw_r0 * 1.88, (dy_r0 - sy_r0), 0.14)
    b.add_box(mk, 0.0, sy_r0 + 0.05, z_r0 - 0.01, hw_r0 * 1.72, 0.18, 0.14)
    b.add_box(mc, 0.0, (sy_r0 + hy_r0) * 0.50, z_r0 - 0.04, 0.42, 0.16, 0.03)
    b.add_box(mp, 0.0, (sy_f0 + dy_f0) * 0.5, z_f0 - 0.02, hw_f0 * 1.84, (dy_f0 - sy_f0) * 0.92, 0.14)

    # Dark flat chassis belly, side rocker sills & wheel-well liners behind wheels
    b.add_box(mk, 0.0, wheel_cy + 0.04, 0.0, (half_w_base - 0.16) * 2.0, 0.22, 4.10)
    for sx in (-1.0, 1.0):
        b.add_box(mk, sx * (half_w_base * 0.88), 0.22, 0.0, 0.12, 0.09, 2.15)
        for wz in (wz_f, wz_r):
            b.add_cylinder(mk, sx * (half_w_base - 0.14), wheel_cy + 0.04, wz, arch_r * 0.96, arch_r * 0.96, 0.30, 16, axis="x")

    # Smooth Greenhouse / Cabin Roof & Dark Tinted Privacy Glass Loft + Painted A/C Pillars + Black B-Pillar
    cs0, cs1 = cab_range
    c_sts = stations[cs0:cs1 + 1]
    pts_g = np.zeros((len(c_sts), 7, 3), dtype=np.float32)
    uvs_g = np.zeros((len(c_sts), 7, 2), dtype=np.float32)
    pts_r = np.zeros((len(c_sts), 5, 3), dtype=np.float32)
    uvs_r = np.zeros((len(c_sts), 5, 2), dtype=np.float32)
    for i, (z, hw, sy, hy, dy, cw, ry) in enumerate(c_sts):
        rw = cw * 0.80
        my = (dy + ry) * 0.55
        mw = (cw + rw) * 0.5
        g_ring = [
            (-cw * 1.01, dy - 0.01, z),
            (-mw * 0.98, my, z),
            (-rw * 0.96, ry - 0.04, z),
            (0.0, ry - 0.02, z),
            (rw * 0.96, ry - 0.04, z),
            (mw * 0.98, my, z),
            (cw * 1.01, dy - 0.01, z),
        ]
        r_ring = [
            (-rw * 1.02, ry - 0.04, z),
            (-rw * 0.55, ry + 0.015, z),
            (0.0, ry + 0.03, z),
            (rw * 0.55, ry + 0.015, z),
            (rw * 1.02, ry - 0.04, z),
        ]
        for j, pt in enumerate(g_ring):
            pts_g[i, j] = pt
            uvs_g[i, j] = [i / max(1, len(c_sts) - 1), j / 6.0]
        for j, pt in enumerate(r_ring):
            pts_r[i, j] = pt
            uvs_r[i, j] = [i / max(1, len(c_sts) - 1), j / 4.0]
    b.add_smooth_grid(mg, pts_g, uvs_g, flip=False)
    b.add_smooth_grid(mp, pts_r, uvs_r, flip=False)
    # Flush contoured A/B/C pillars tracing exact glass-dome inward tumblehome + chrome beltline
    fz0, _, _, _, dy_w, cw_w, ry_w = c_sts[-2]
    fz1, _, _, _, dy_w1, cw_w1, ry_w1 = c_sts[-1]
    rz0, _, _, _, dy_b0, cw_b0, ry_b0 = c_sts[0]
    rz1, _, _, _, dy_b1, cw_b1, ry_b1 = c_sts[1]
    c_mid = c_sts[len(c_sts) // 2]
    mz_mid, _, _, _, dy_m, cw_m, ry_m = c_mid
    for sx in (-1.0, 1.0):
        # Smooth contoured A-pillar hugging windshield tumblehome from cowl to roof corner
        b.add_tube_curve(mp, [
            (sx * cw_w1 * 0.94, dy_w1 - 0.01, fz1 - 0.03),
            (sx * (cw_w1 * 0.45 + cw_w * 0.44), (dy_w1 + ry_w) * 0.51, (fz0 + fz1) * 0.5),
            (sx * cw_w * 0.79, ry_w - 0.025, fz0),
        ], 0.034, segs=10)
        # Smooth contoured C-pillar hugging rear window tumblehome
        b.add_tube_curve(mp, [
            (sx * cw_b0 * 0.94, dy_b0, rz0 + 0.04),
            (sx * (cw_b0 * 0.45 + cw_b1 * 0.44), (dy_b0 + ry_b1) * 0.51, (rz0 + rz1) * 0.5),
            (sx * cw_b1 * 0.79, ry_b1 - 0.025, rz1),
        ], 0.042 if is_suv else 0.036, segs=10)
        # Contoured matte-black B-pillar divider tucked smoothly inside the side glass curve
        b.add_tube_curve(mk, [
            (sx * cw_m * 0.96, dy_m, mz_mid),
            (sx * cw_m * 0.88, (dy_m + ry_m) * 0.52, mz_mid),
            (sx * cw_m * 0.79, ry_m - 0.03, mz_mid),
        ], 0.026, segs=8)
        b.add_cylinder(mc, sx * cw_m * 0.98, dy_m - 0.01, -0.50 if is_suv else -0.42, 0.014, 0.014, 2.15, 8, axis="z")

    # Front nose grille frame + lower splitter + flush headlights + wing mirrors + rear taillights & exhausts
    fz_nose = stations[-1][0]
    bz_rear = stations[0][0]
    b.add_beveled_box(mk, 0.0, 0.44, fz_nose - 0.01, 0.78, 0.20, 0.08, bevel=0.018)
    b.add_beveled_box(mc, 0.0, 0.55, fz_nose + 0.005, 0.82, 0.026, 0.07, bevel=0.008)
    b.add_beveled_box(mc, 0.0, 0.34, fz_nose + 0.005, 0.82, 0.026, 0.07, bevel=0.008)
    b.add_beveled_box(mk, 0.0, 0.23, fz_nose - 0.02, 1.12, 0.045, 0.12, bevel=0.012)
    for sx in (-1.0, 1.0):
        # Flush angled LED headlights (tucked neatly into tapered front fascia)
        b.add_beveled_box(mh, sx * 0.52, 0.62, fz_nose - 0.14, 0.24, 0.075, 0.14, bevel=0.016, rot_y=sx * 0.28)
        # Rear wrap-around crimson LED taillights
        b.add_beveled_box(ml, sx * 0.58, 0.82 if not is_suv else 0.94, bz_rear + 0.07, 0.28, 0.075, 0.12, bevel=0.015, rot_y=sx * -0.20)
        # Sculpted wing mirror housing
        mz_mir = 0.66 if not is_suv else 0.70
        my_mir = 0.96 if not is_suv else 1.12
        b.add_tube_curve(mk, [(sx * (half_w_base * 0.94), my_mir - 0.02, mz_mir), (sx * (half_w_base + 0.08), my_mir, mz_mir - 0.01)], 0.020, segs=8)
        b.add_beveled_box(mp, sx * (half_w_base + 0.11), my_mir + 0.01, mz_mir - 0.02, 0.14, 0.075, 0.095, bevel=0.020)
        # Chrome exhaust tips
        b.add_cylinder(mc, sx * 0.52, 0.24, bz_rear - 0.02, 0.048, 0.048, 0.14, 12, axis="z")
        # 10-Spoke Machined Alloy Wheels inside fender arches
        for wz in (wz_f, wz_r):
            b.add_sculpted_wheel(mt, mr, mc, mk, sx * (half_w_base - 0.12), wheel_cy, wz, wheel_r, wheel_w, sx > 0, segs=22)

    if is_suv:
        # Matte-black roof rails + painted shark-fin antenna
        for sx in (-0.64, 0.64):
            b.add_box(mk, sx, 1.69, -0.65, 0.05, 0.05, 2.15)
        b.add_box(mp, 0.0, 1.69, -1.65, 0.04, 0.07, 0.18)
    else:
        b.add_box(mp, 0.0, 1.45, -1.10, 0.04, 0.06, 0.16)

    out_path = os.path.join(vdir, f"{name}.glb")
    tris, sz = b.export_glb(out_path)
    return {"id": name, "path": f"res://UltraAssets/vehicles/{name}.glb", "tris": tris, "bytes": sz}


def _build_sculpted_golfer(variant: int, adir: str) -> Dict:
    """Builds a smooth anatomical articulated 3D golfer with hierarchical torso, head, swing arms/clubs & idle arms."""
    name = "golfer_male_a" if variant == 0 else "golfer_male_b"
    is_shorts = (variant == 1)
    b = GlbBuilder(name)

    tx_skin = _make_solid_pbr_tex((0.95, 0.95, 0.95), 0.68, 0.0, 0.02, 501 + variant * 10, 128)
    tx_hair = _make_solid_pbr_tex((0.18, 0.13, 0.09), 0.84, 0.0, 0.08, 502 + variant * 10, 128)
    tx_polo = _make_solid_pbr_tex((0.95, 0.95, 0.95), 0.86, 0.0, 0.05, 503 + variant * 10, 128)
    tx_pants = _make_solid_pbr_tex((0.95, 0.95, 0.95), 0.88, 0.0, 0.04, 504 + variant * 10, 128)
    tx_cap = _make_solid_pbr_tex((0.95, 0.95, 0.95), 0.84, 0.0, 0.04, 505 + variant * 10, 128)
    tx_shoe = _make_solid_pbr_tex((0.94, 0.94, 0.93), 0.42, 0.0, 0.02, 506, 128)
    tx_leather = _make_solid_pbr_tex((0.14, 0.10, 0.08), 0.54, 0.0, 0.03, 507, 128)
    tx_glove = _make_solid_pbr_tex((0.95, 0.95, 0.94), 0.72, 0.0, 0.02, 508, 128)
    tx_steel = _make_solid_pbr_tex((0.78, 0.80, 0.83), 0.18, 0.92, 0.01, 509, 128)
    tx_grip = _make_solid_pbr_tex((0.12, 0.12, 0.13), 0.88, 0.0, 0.04, 510, 128)

    m_skin = b.add_material("skin", tx_skin, base_factor=(0.76, 0.56, 0.44, 1.0))
    m_hair = b.add_material("hair", tx_hair)
    m_polo = b.add_material("polo", tx_polo, base_factor=(0.15, 0.30, 0.46, 1.0))
    m_pants = b.add_material("pants", tx_pants, base_factor=(0.68, 0.62, 0.50, 1.0))
    m_cap = b.add_material("cap", tx_cap, base_factor=(0.92, 0.92, 0.90, 1.0))
    m_shoe = b.add_material("shoes", tx_shoe)
    m_leather = b.add_material("leather", tx_leather)
    m_glove = b.add_material("glove", tx_glove)
    m_steel = b.add_material("club_metal", tx_steel, metallic=0.92, roughness=0.20)
    m_grip = b.add_material("club_grip", tx_grip)

    # 1. Grounded Sculpted Shoes + Athletic Lower Stance (Root mesh so load_glb_mesh always gets valid hero geometry)
    for sx in (-1.0, 1.0):
        stance_x = sx * 0.170
        hip_x = sx * 0.095
        # Shoe sole & sculpted sneaker/golf-shoe upper (ankle y=0.075, toe +Z)
        b.add_anatomical_loft(m_leather, [
            (stance_x, 0.000, 0.040, 0.046, 0.118, 0.0),
            (stance_x, 0.018, 0.042, 0.048, 0.120, 0.0),
        ], segs=16, cap_bot=True, cap_top=True)
        b.add_anatomical_loft(m_shoe, [
            (stance_x, 0.018, 0.042, 0.047, 0.116, 0.0),
            (stance_x, 0.044, 0.038, 0.044, 0.102, 0.0),
            (stance_x, 0.074, 0.008, 0.040, 0.056, 0.0),
            (stance_x, 0.088, -0.006, 0.038, 0.045, 0.0),
        ], segs=16, cap_bot=False, cap_top=True)
        # Calf / Ankle -> Knee -> Thigh -> Hip blend
        if is_shorts:
            b.add_anatomical_loft(m_skin, [
                (stance_x, 0.082, -0.004, 0.037, 0.040, 0.0),
                (stance_x * 0.96, 0.250, -0.002, 0.049, 0.054, 0.0),
                (stance_x * 0.92, 0.420, 0.020, 0.052, 0.054, 0.0),
                (stance_x * 0.90, 0.500, 0.026, 0.056, 0.058, 0.0),
            ], segs=14, cap_bot=False, cap_top=True)
            b.add_anatomical_loft(m_pants, [
                (stance_x * 0.90, 0.465, 0.022, 0.074, 0.076, 0.0),
                (stance_x * 0.80, 0.620, 0.016, 0.080, 0.082, 0.0),
                (hip_x, 0.820, 0.004, 0.084, 0.088, 0.0),
                (hip_x * 0.88, 0.920, 0.000, 0.082, 0.086, 0.0),
            ], segs=16, cap_bot=True, cap_top=False)
        else:
            b.add_anatomical_loft(m_pants, [
                (stance_x, 0.076, 0.002, 0.054, 0.062, 0.0),
                (stance_x * 0.96, 0.240, 0.004, 0.062, 0.068, 0.0),
                (stance_x * 0.92, 0.470, 0.028, 0.068, 0.072, 0.0),
                (stance_x * 0.82, 0.670, 0.018, 0.079, 0.084, 0.0),
                (hip_x, 0.840, 0.004, 0.084, 0.089, 0.0),
                (hip_x * 0.88, 0.920, 0.000, 0.082, 0.086, 0.0),
            ], segs=16, cap_bot=True, cap_top=False)

    # Smooth Pelvis + Stitched Belt & Buckle
    b.add_anatomical_loft(m_pants, [
        (0.0, 0.795, -0.002, 0.148, 0.094, 0.0),
        (0.0, 0.870, 0.000, 0.162, 0.104, 0.0),
        (0.0, 0.955, 0.000, 0.156, 0.098, 0.0),
    ], segs=20, cap_bot=True, cap_top=True)
    b.add_anatomical_loft(m_leather, [
        (0.0, 0.922, 0.000, 0.160, 0.102, 0.0),
        (0.0, 0.952, 0.000, 0.159, 0.101, 0.0),
    ], segs=20, cap_bot=False, cap_top=False)
    b.add_beveled_box(m_steel, 0.0, 0.937, 0.102, 0.044, 0.032, 0.014, bevel=0.004)

    # 2. PivotTorso (origin at waist y=0.945 for natural hip/spine tilt and shoulder coil)
    torso = b.add_child_node("PivotTorso", (0.0, 0.945, 0.0))
    torso.add_anatomical_loft(m_polo, [
        (0.0, -0.010, 0.000, 0.150, 0.094, 0.0),
        (0.0,  0.110, 0.002, 0.144, 0.092, 0.0),
        (0.0,  0.240, 0.008, 0.166, 0.106, 0.0),
        (0.0,  0.355, 0.010, 0.194, 0.112, 0.0),
        (0.0,  0.425, 0.008, 0.198, 0.100, 0.0),
        (0.0,  0.455, 0.006, 0.112, 0.078, 0.0),
        (0.0,  0.468, 0.008, 0.068, 0.064, 0.0),
    ], segs=22, cap_bot=True, cap_top=True)
    # Tailored shirt collar & short deltoid sleeves
    torso.add_anatomical_loft(m_polo, [
        (0.0, 0.448, 0.008, 0.076, 0.072, 0.0),
        (0.0, 0.486, 0.006, 0.064, 0.062, 0.0),
    ], segs=18, cap_bot=False, cap_top=True)
    if variant == 1:
        # Quarter-zip placket accent
        torso.add_beveled_box(m_steel, 0.0, 0.405, 0.108, 0.014, 0.115, 0.010, bevel=0.003)
    for sx in (-1.0, 1.0):
        # Rounded deltoid shoulder caps on torso (sleeves live on PivotSwingArms / PivotIdleArms so they articulate cleanly!)
        torso.add_sphere(m_polo, sx * 0.182, 0.378, 0.010, 0.066, 0.062, 0.062, 6, 10)

    # 3. PivotHead (neck + sculpted face/jaw/cranium + hair + tour cap or visor)
    head = torso.add_child_node("PivotHead", (0.0, 0.468, 0.008))
    head.add_anatomical_loft(m_skin, [
        (0.0, -0.010, 0.000, 0.053, 0.050, 0.0),
        (0.0,  0.058, 0.006, 0.048, 0.046, 0.0),
        (0.0,  0.088, 0.018, 0.056, 0.068, 0.0),
        (0.0,  0.145, 0.022, 0.074, 0.088, 0.0),
        (0.0,  0.205, 0.014, 0.078, 0.094, 0.0),
        (0.0,  0.258, 0.006, 0.068, 0.082, 0.0),
        (0.0,  0.288, 0.002, 0.036, 0.044, 0.0),
    ], segs=20, cap_bot=True, cap_top=True)
    # Subtle nose bridge & ears
    head.add_sphere(m_skin, 0.0, 0.156, 0.104, 0.013, 0.022, 0.018, 6, 8)
    for sx in (-1.0, 1.0):
        head.add_sphere(m_skin, sx * 0.076, 0.156, 0.010, 0.012, 0.024, 0.016, 5, 8)
    # Back/side hair wrap
    head.add_anatomical_loft(m_hair, [
        (0.0, 0.125, -0.012, 0.072, 0.080, 0.0),
        (0.0, 0.188, -0.006, 0.081, 0.092, 0.0),
        (0.0, 0.256, 0.002, 0.070, 0.084, 0.0),
        (0.0, 0.292, 0.002, 0.034, 0.042, 0.0),
    ], segs=18, cap_bot=False, cap_top=True)
    # Golf Cap dome (variant 0) or Sporty Visor band (variant 1) + curved tour brim
    if variant == 0:
        head.add_anatomical_loft(m_cap, [
            (0.0, 0.194, 0.010, 0.085, 0.101, -0.06),
            (0.0, 0.246, 0.006, 0.079, 0.093, -0.06),
            (0.0, 0.288, 0.002, 0.046, 0.055, -0.06),
            (0.0, 0.298, 0.000, 0.010, 0.010, -0.06),
        ], segs=20, cap_bot=False, cap_top=True)
    else:
        head.add_anatomical_loft(m_cap, [
            (0.0, 0.188, 0.014, 0.087, 0.103, -0.06),
            (0.0, 0.232, 0.010, 0.085, 0.100, -0.06),
        ], segs=20, cap_bot=True, cap_top=True)
    # Curved tour cap brim (+Z forward)
    pts_brim = np.zeros((5, 7, 3), dtype=np.float32)
    uvs_brim = np.zeros((5, 7, 2), dtype=np.float32)
    for bi in range(5):
        ub = bi / 4.0
        bz = 0.084 + ub * 0.104
        by_drop = 0.194 - ub * 0.016 - (ub * ub) * 0.010
        bw = 0.080 * (1.0 - 0.34 * (ub * ub))
        for bj in range(7):
            vb = (bj / 6.0) * 2.0 - 1.0
            bx = vb * bw
            arch = (1.0 - vb * vb) * 0.018 * (0.35 + 0.65 * ub)
            pts_brim[bi, bj] = (bx, by_drop + arch, bz - (vb * vb) * 0.022)
            uvs_brim[bi, bj] = [ub, bj / 6.0]
    head.add_smooth_grid(m_cap, pts_brim, uvs_brim, flip=False)

    # 4. PivotSwingArms (articulated polo sleeves -> forearms -> gloved grip + ClubFull & ClubPutt)
    swing = torso.add_child_node("PivotSwingArms", (0.0, 0.382, 0.012))
    grip_pt = (0.0, -0.345, 0.235)
    for sx in (-1.0, 1.0):
        # Articulated polo short sleeve moving seamlessly with arm coil
        swing.add_tube_curve(m_polo, [
            (sx * 0.175, 0.010, 0.000),
            (sx * 0.205, -0.050, 0.025),
            (sx * 0.192, -0.105, 0.050),
        ], [0.064, 0.062, 0.055], segs=12, cap_ends=True)
        # Upper arm -> flexed elbow -> forearm -> wrist at grip
        swing.add_tube_curve(m_skin, [
            (sx * 0.192, -0.088, 0.042),
            (sx * 0.165, -0.195, 0.105),
            (sx * 0.065, -0.305, 0.200),
            (sx * 0.014, grip_pt[1], grip_pt[2]),
        ], [0.046, 0.041, 0.034, 0.027], segs=10, cap_ends=True)
    swing.add_sphere(m_glove, 0.012, grip_pt[1], grip_pt[2], 0.028, 0.030, 0.030, 6, 10)
    swing.add_sphere(m_skin, -0.010, grip_pt[1] - 0.022, grip_pt[2] + 0.010, 0.027, 0.028, 0.029, 6, 10)

    # ClubFull (Driver/Iron reaching ball position ~+0.44m in front of feet)
    club_full = swing.add_child_node("ClubFull", (0.0, grip_pt[1], grip_pt[2]))
    club_full.add_cylinder(m_grip, 0.0, -0.11, 0.02, 0.013, 0.016, 0.26, 10, rot_x=0.18)
    club_full.add_tube_curve(m_steel, [
        (0.0, 0.02, -0.01),
        (0.0, -0.45, 0.090),
        (-0.01, -0.92, 0.185),
    ], [0.009, 0.0065, 0.0055], segs=8, cap_ends=True)
    club_full.add_beveled_box(m_steel, 0.018, -0.935, 0.195, 0.088, 0.048, 0.052, bevel=0.012, rot_y=0.18)

    # ClubPutt (Putter reaching putting ball position)
    club_putt = swing.add_child_node("ClubPutt", (0.0, grip_pt[1], grip_pt[2]))
    club_putt.add_cylinder(m_grip, 0.0, -0.10, 0.01, 0.013, 0.015, 0.24, 10, rot_x=0.12)
    club_putt.add_tube_curve(m_steel, [
        (0.0, 0.02, -0.005),
        (0.0, -0.42, 0.052),
        (0.0, -0.82, 0.105),
    ], [0.008, 0.006, 0.0055], segs=8, cap_ends=True)
    club_putt.add_beveled_box(m_steel, 0.018, -0.835, 0.108, 0.095, 0.024, 0.034, bevel=0.006)

    # 5. PivotIdleArms (relaxed polo sleeves + spectator arms down beside thighs/hips for non-swinging group partners)
    idle = torso.add_child_node("PivotIdleArms", (0.0, 0.375, 0.006))
    for sx in (-1.0, 1.0):
        idle.add_tube_curve(m_polo, [
            (sx * 0.175, 0.010, 0.002),
            (sx * 0.212, -0.045, 0.008),
            (sx * 0.218, -0.105, 0.015),
        ], [0.064, 0.061, 0.054], segs=12, cap_ends=True)
        fwd_hand = 0.095 if (variant == 1 and sx > 0) else 0.045
        idle.add_tube_curve(m_skin, [
            (sx * 0.214, -0.090, 0.012),
            (sx * 0.214, -0.220, 0.022),
            (sx * 0.195, -0.375, fwd_hand),
            (sx * 0.175, -0.455, fwd_hand + 0.015),
        ], [0.046, 0.040, 0.033, 0.026], segs=10, cap_ends=True)
        idle.add_sphere(m_skin, sx * 0.172, -0.470, fwd_hand + 0.018, 0.024, 0.030, 0.024, 5, 8)
    if variant == 1:
        # Casual wedge resting in right hand on the turf beside partner
        idle.add_tube_curve(m_steel, [
            (0.172, -0.460, 0.112),
            (0.172, -0.880, 0.118),
            (0.172, -1.295, 0.122),
        ], [0.013, 0.0065, 0.0055], segs=8, cap_ends=True)
        idle.add_beveled_box(m_steel, 0.145, -1.305, 0.124, 0.072, 0.038, 0.020, bevel=0.005)

    out_path = os.path.join(adir, f"{name}.glb")
    tris, sz = b.export_glb(out_path)
    return {"id": name, "path": f"res://UltraAssets/ambient/{name}.glb", "tris": tris, "bytes": sz}


def build_vehicles_and_ambient() -> List[Dict]:
    out = []
    vdir = os.path.join(ULTRA_ROOT, "vehicles")
    adir = os.path.join(ULTRA_ROOT, "ambient")

    out.append(_build_sculpted_car(False, vdir))
    out.append(_build_sculpted_car(True, vdir))

    # Soaring Bird (+Z flight dir)
    b = GlbBuilder("bird_soaring")
    mb = b.add_material("feather", _make_solid_pbr_tex((0.26, 0.24, 0.22), 0.78, 0.0, 0.08, 305, 128), double_sided=True)
    b.add_sphere(mb, 0.0, 0.0, 0.0, 0.08, 0.07, 0.32, 6, 10)
    for sx in (-1.0, 1.0):
        b.add_quad(mb, (sx * 0.04, 0.02, 0.10), (sx * 0.42, 0.07, 0.04), (sx * 0.42, 0.06, -0.14), (sx * 0.04, 0.01, -0.14))
        b.add_tri(mb, (sx * 0.42, 0.07, 0.04), (sx * 0.85, 0.03, -0.08), (sx * 0.42, 0.06, -0.14), (0.0, 0.0), (1.0, 0.0), (0.0, 1.0))
    b.add_tri(mb, (-0.08, 0.01, -0.26), (0.08, 0.01, -0.26), (0.0, 0.01, -0.44), (0.0, 0.0), (1.0, 0.0), (0.5, 1.0))
    tris, sz = b.export_glb(os.path.join(adir, "bird_soaring.glb"))
    out.append({"id": "bird_soaring", "path": "res://UltraAssets/ambient/bird_soaring.glb", "tris": tris, "bytes": sz})

    out.append(_build_sculpted_golfer(0, adir))
    out.append(_build_sculpted_golfer(1, adir))

    return out


# ---------------------------------------------------------------------------
# Flagship Driving Range Kit
# ---------------------------------------------------------------------------

def build_range_assets() -> List[Dict]:
    out = []
    rdir = os.path.join(ULTRA_ROOT, "range")

    tx_cedar = _make_solid_pbr_tex((0.46, 0.29, 0.16), 0.66, 0.0, 0.09, 401, 256, plank_rows=14)
    tx_steel = _make_solid_pbr_tex((0.15, 0.16, 0.18), 0.38, 0.82, 0.03, 402, 128)
    tx_roof = _make_solid_pbr_tex((0.14, 0.15, 0.17), 0.46, 0.42, 0.04, 403, 128, plank_rows=8)
    tx_rubber = _make_solid_pbr_tex((0.10, 0.10, 0.11), 0.84, 0.0, 0.03, 404, 128)
    tx_granite = _make_solid_pbr_tex((0.42, 0.43, 0.44), 0.80, 0.0, 0.10, 405, 256, cc0_mat="mossy_limestone")
    tx_bronze = _make_solid_pbr_tex((0.64, 0.48, 0.22), 0.32, 0.88, 0.04, 406, 128)
    tx_led = _make_solid_pbr_tex((1.0, 0.90, 0.72), 0.20, 0.0, 0.0, 407, 64)
    tx_mat = _make_range_mat_tex(256)

    # 1. Heavy-Timber Cedar & Matte-Steel Architectural Bay Canopy Module (+X downrange, Z = [-1.7..+1.7])
    b = GlbBuilder("range_timber_bay")
    m_ced = b.add_material("cedar", tx_cedar)
    m_stl = b.add_material("steel", tx_steel, metallic=0.82, roughness=0.38)
    m_rf = b.add_material("roof", tx_roof, metallic=0.40, roughness=0.46)
    m_led = b.add_material("led_strip", tx_led, emissive_factor=(0.95, 0.78, 0.52))
    # Rear steel I-columns on bay flanks (far behind golfer at x=-2.75m, z=+/-1.7m, zero swing obstruction)
    for sz in (-1.70, 1.70):
        b.add_box(m_stl, -2.75, 1.85, sz, 0.20, 3.85, 0.20)
        b.add_box(m_stl, -2.75, 0.08, sz, 0.34, 0.18, 0.34)
        # Overhead cantilevered cedar glulam beam extending from x=-2.95 to x=+1.55 at y=3.35..3.85m
        b.add_box(m_ced, -0.70, 3.55, sz, 4.50, 0.36, 0.16, rot_z=0.07)
        # Steel knee brace behind golfer (x=-2.75..-2.05)
        b.add_box(m_stl, -2.35, 3.05, sz, 0.95, 0.10, 0.10, rot_z=0.68)
    # Rear header beam + cedar soffit slats + standing seam dark metal roof canopy
    b.add_box(m_stl, -2.75, 3.25, 0.0, 0.22, 0.28, 3.40)
    b.add_box(m_rf, -0.70, 3.76, 0.0, 4.75, 0.10, 3.50, rot_z=0.07)
    for sx_slat in np.linspace(-2.55, 1.15, 11):
        slat_y = 3.40 + (float(sx_slat) + 0.70) * 0.07
        b.add_box(m_ced, float(sx_slat), slat_y, 0.0, 0.14, 0.07, 3.28)
    # Warm recessed bay LED light bar
    b.add_box(m_led, -0.95, 3.34, 0.0, 0.10, 0.03, 2.20)
    # Low cedar & matte-steel acoustic privacy divider at z = -1.70 (x=-2.35..+0.75, height=0.95m, sloped nose)
    b.add_box(m_stl, -0.80, 0.04, -1.70, 3.10, 0.08, 0.22)
    b.add_box(m_ced, -1.15, 0.52, -1.70, 2.10, 0.88, 0.14)
    b.add_box(m_stl, -1.15, 0.98, -1.70, 2.18, 0.05, 0.18)
    b.add_box(m_stl, 0.30, 0.32, -1.70, 0.95, 0.48, 0.16, rot_z=-0.38)
    tris, sz = b.export_glb(os.path.join(rdir, "range_timber_bay.glb"))
    out.append({"id": "range_timber_bay", "path": "res://UltraAssets/range/range_timber_bay.glb", "tris": tris, "bytes": sz})

    # 2. Hitting Mat (ball sits at x=0, z=0)
    b = GlbBuilder("range_hitting_mat")
    m_rub = b.add_material("rubber", tx_rubber)
    m_mat = b.add_material("turf_mat", tx_mat)
    m_tee = b.add_material("tee", _make_solid_pbr_tex((0.88, 0.72, 0.16), 0.55, 0.0, 0.02, 410, 64))
    b.add_box(m_rub, -0.40, 0.009, 0.0, 1.74, 0.018, 1.44)
    b.add_box(m_mat, -0.40, 0.020, 0.0, 1.66, 0.008, 1.36)
    b.add_cylinder(m_tee, 0.0, 0.024, 0.0, 0.022, 0.018, 0.010, 12)
    tris, sz = b.export_glb(os.path.join(rdir, "range_hitting_mat.glb"))
    out.append({"id": "range_hitting_mat", "path": "res://UltraAssets/range/range_hitting_mat.glb", "tris": tris, "bytes": sz})

    # 3. Photorealistic Tour Stand Golf Bag & Graduated 10-Club Set (smooth sculpted body, contoured pockets, carbon legs, forged irons)
    b = GlbBuilder("range_bag_stand_clubs")
    m_stl = b.add_material("steel", tx_steel, metallic=0.72, roughness=0.34)
    m_bag = b.add_material("bag", _make_woven_nylon_tex((0.08, 0.22, 0.13), 0.56, 412, 256))
    m_bag_dark = b.add_material("bag_charcoal", _make_woven_nylon_tex((0.11, 0.12, 0.14), 0.64, 413, 256))
    m_leather = b.add_material("bag_leather", _make_pebble_leather_tex((0.44, 0.24, 0.11), 0.42, 414, 256))
    m_cuff = b.add_material("bag_cuff", _make_woven_nylon_tex((0.13, 0.13, 0.15), 0.84, 415, 128))
    m_towel = b.add_material("towel", _make_terry_towel_tex((0.92, 0.91, 0.88), 256), double_sided=True)
    m_chrome = b.add_material("chrome", _make_solid_pbr_tex((0.84, 0.86, 0.89), 0.18, 0.95, 0.015, 416, 128), metallic=0.95, roughness=0.18)
    m_graphite = b.add_material("graphite", _make_solid_pbr_tex((0.09, 0.10, 0.12), 0.30, 0.48, 0.02, 417, 64), metallic=0.45, roughness=0.32)
    m_cover_navy = b.add_material("headcover_navy", _make_pebble_leather_tex((0.10, 0.15, 0.26), 0.48, 418, 256))
    m_cover_knit = b.add_material("headcover_cream", _make_woven_nylon_tex((0.86, 0.84, 0.78), 0.78, 419, 128))
    m_align = b.add_material("align_stick", _make_solid_pbr_tex((0.90, 0.34, 0.10), 0.36, 0.05, 0.01, 420, 64))

    # Negative rot_z leans top of bag + clubs TOWARD +X so the center of gravity rests stably OVER the kickstand legs!
    bag_tilt = -0.25
    def bag_pt(lx: float, ly: float, lz: float) -> Tuple[float, float, float]:
        ca, sa = math.cos(bag_tilt), math.sin(bag_tilt)
        return (-0.12 + lx * ca - ly * sa, 0.015 + lx * sa + ly * ca, lz)

    # Molded rubber stand base cup with angled rocker sole + carbon tripod legs planted stably forward (+X) under lean!
    b.add_lathe(m_cuff, [
        (0.112, 0.0), (0.122, 0.012), (0.125, 0.045), (0.118, 0.078), (0.114, 0.085),
    ], -0.12, 0.0, 0.0, segs=28, rot_z=bag_tilt * 0.55, cap_bot=True)
    hx_hinge, hy_hinge, _ = bag_pt(0.145, 0.72, 0.0)
    b.add_beveled_box(m_stl, hx_hinge, hy_hinge, 0.0, 0.046, 0.036, 0.135, bevel=0.008, rot_z=bag_tilt)
    for leg_sz in (-1.0, 1.0):
        foot_x = hx_hinge + 0.245
        foot_z = leg_sz * 0.235
        foot_y = 0.014
        sx_0, sy_0, sz_0 = hx_hinge + 0.012, hy_hinge - 0.008, leg_sz * 0.055
        mid_x = (sx_0 + foot_x) * 0.52
        mid_y = (sy_0 + foot_y) * 0.50 + 0.015
        mid_z = (sz_0 + foot_z) * 0.52
        b.add_tube_curve(m_graphite, [(sx_0, sy_0, sz_0), (mid_x, mid_y, mid_z), (foot_x, foot_y, foot_z)], [0.009, 0.0085, 0.0095], segs=12)
        b.add_lathe(m_cuff, [(0.022, 0.0), (0.018, 0.014), (0.012, 0.026)], foot_x, 0.0, foot_z, segs=16, cap_bot=True)

    # Smooth 28-segment elliptical ergonomic Tour Stand Bag body (hunter green ballistic nylon + smooth seam wrap)
    bag_profile = [
        (0.075, 0.116, 0.102),
        (0.160, 0.128, 0.112),
        (0.300, 0.138, 0.118),
        (0.450, 0.132, 0.115),
        (0.600, 0.138, 0.120),
        (0.730, 0.146, 0.126),
        (0.830, 0.151, 0.130),
        (0.865, 0.152, 0.131),
    ]
    n_rad = 29
    pts_bag = np.zeros((len(bag_profile), n_rad, 3), dtype=np.float32)
    uvs_bag = np.zeros((len(bag_profile), n_rad, 2), dtype=np.float32)
    for row_i, (ly, rx_b, rz_b) in enumerate(bag_profile):
        for col_j in range(n_rad):
            ang = (col_j / (n_rad - 1)) * math.tau
            px_l = math.cos(ang) * rx_b
            pz_l = math.sin(ang) * rz_b
            pts_bag[row_i, col_j] = bag_pt(px_l, ly, pz_l)
            uvs_bag[row_i, col_j] = [col_j / (n_rad - 1), row_i / (len(bag_profile) - 1)]
    b.add_smooth_grid(m_bag, pts_bag, uvs_bag, flip=False, wrap_j=True)

    # Sculpted cognac leather collar ring + padded charcoal velour 6-way top cuff & recessed interior shadow well
    cuff_prof = [(0.145, 0.825), (0.156, 0.840), (0.156, 0.868), (0.142, 0.875)]
    pts_cuff = np.zeros((len(cuff_prof), n_rad, 3), dtype=np.float32)
    uvs_cuff = np.zeros((len(cuff_prof), n_rad, 2), dtype=np.float32)
    for ri_c, (cr, ly_c) in enumerate(cuff_prof):
        for cj in range(n_rad):
            ang = (cj / (n_rad - 1)) * math.tau
            pts_cuff[ri_c, cj] = bag_pt(math.cos(ang) * cr, ly_c, math.sin(ang) * cr * 0.87)
            uvs_cuff[ri_c, cj] = [cj / (n_rad - 1), ri_c / 3.0]
    b.add_smooth_grid(m_leather, pts_cuff, uvs_cuff, flip=False, wrap_j=True)

    vel_prof = [(0.142, 0.865), (0.158, 0.880), (0.158, 0.902), (0.132, 0.908), (0.118, 0.880)]
    pts_vel = np.zeros((len(vel_prof), n_rad, 3), dtype=np.float32)
    uvs_vel = np.zeros((len(vel_prof), n_rad, 2), dtype=np.float32)
    for ri_v, (vr, ly_v) in enumerate(vel_prof):
        for cj in range(n_rad):
            ang = (cj / (n_rad - 1)) * math.tau
            pts_vel[ri_v, cj] = bag_pt(math.cos(ang) * vr, ly_v, math.sin(ang) * vr * 0.87)
            uvs_vel[ri_v, cj] = [cj / (n_rad - 1), ri_v / 4.0]
    b.add_smooth_grid(m_cuff, pts_vel, uvs_vel, flip=False, wrap_j=True)
    cx_w, cy_w, cz_w = bag_pt(0.0, 0.870, 0.0)
    cx_div, cy_div, cz_div = bag_pt(0.0, 0.892, 0.0)
    b.add_cylinder(m_bag_dark, cx_w, cy_w, cz_w, 0.125, 0.125, 0.014, 24, rot_z=bag_tilt)
    b.add_beveled_box(m_cuff, cx_div, cy_div, cz_div, 0.014, 0.022, 0.22, bevel=0.004, rot_z=bag_tilt)
    b.add_beveled_box(m_cuff, cx_div, cy_div, cz_div, 0.24, 0.022, 0.014, bevel=0.004, rot_z=bag_tilt)

    # Contoured wrap-around gusset pockets (sculpted lofted shells hugging bag profile instead of brick cubes!)
    def add_contoured_pocket(mat_p: int, ang_center: float, ang_span: float, y0: float, y1: float, bulge: float, zip_mat: Optional[int] = None) -> None:
        m_y = 6
        n_a = 9
        pts_p = np.zeros((m_y, n_a, 3), dtype=np.float32)
        uvs_p = np.zeros((m_y, n_a, 2), dtype=np.float32)
        for ii in range(m_y):
            v = ii / (m_y - 1)
            ly = y0 + (y1 - y0) * v
            t_r = min(1.0, max(0.0, (ly - 0.08) / 0.78))
            rx_base = 0.124 + 0.025 * t_r
            rz_base = 0.110 + 0.020 * t_r
            ev_y = math.sin(v * math.pi)
            for jj in range(n_a):
                u = jj / (n_a - 1)
                eu = math.sin(u * math.pi)
                ang = ang_center + (u - 0.5) * ang_span
                b_off = bulge * math.pow(max(0.0, ev_y), 0.45) * math.pow(max(0.0, eu), 0.55)
                pts_p[ii, jj] = bag_pt(math.cos(ang) * (rx_base + b_off), ly, math.sin(ang) * (rz_base + b_off))
                uvs_p[ii, jj] = [u, v]
        b.add_smooth_grid(mat_p, pts_p, uvs_p, flip=False)
        if zip_mat is not None:
            pts_z = [(float(pts_p[k, n_a // 2, 0]), float(pts_p[k, n_a // 2, 1]), float(pts_p[k, n_a // 2, 2])) for k in range(1, m_y - 1)]
            b.add_tube_curve(zip_mat, pts_z, 0.0038, segs=8)

    # Front contoured ball pocket (-X spine face, ang=pi) & magnetic upper valuables pocket
    add_contoured_pocket(m_bag, math.pi, 1.35, 0.13, 0.43, 0.048, m_leather)
    add_contoured_pocket(m_bag_dark, math.pi, 1.15, 0.45, 0.67, 0.038, m_chrome)
    # Full-length sculpted side garment & cooler pockets
    add_contoured_pocket(m_bag, math.pi * 0.52, 1.28, 0.16, 0.72, 0.042, m_chrome)
    add_contoured_pocket(m_bag, -math.pi * 0.52, 1.28, 0.16, 0.72, 0.042, m_chrome)

    # Curved padded cognac carry handle + contoured ergonomic shoulder carry strap
    h0 = bag_pt(-0.140, 0.66, 0.0)
    h1 = bag_pt(-0.185, 0.56, 0.0)
    h2 = bag_pt(-0.185, 0.42, 0.0)
    h3 = bag_pt(-0.136, 0.34, 0.0)
    b.add_tube_curve(m_leather, [h0, h1, h2, h3], [0.011, 0.015, 0.015, 0.011], segs=12)

    # Brass carabiner towel ring + draped pleated white waffle microfiber towel
    tr_x, tr_y, tr_z = bag_pt(-0.02, 0.72, -0.148)
    b.add_cylinder(m_chrome, tr_x, tr_y, tr_z, 0.016, 0.016, 0.006, 16, axis="z")
    b.add_draped_cloth(m_towel, (tr_x, tr_y - 0.01, tr_z - 0.008), width=0.14, length=0.33, wave_amp=0.013, hang_tilt=0.032, yaw=0.0, rows=12, cols=12)

    # 2 Sleek orange & white Tour alignment sticks
    for al_i in range(2):
        ax, ay, az = bag_pt(0.055, 0.94, 0.072 + al_i * 0.018)
        b.add_cylinder(m_align if al_i == 0 else m_towel, ax, ay, az, 0.0042, 0.0042, 0.34, 12, rot_z=bag_tilt + 0.04)

    # Graduated Fan of Realistic Golf Clubs: Tapered Shafts, Grips, Sculpted 460cc Driver, Knit Covers, Thin Tapered Forged Irons & Blade Putter
    def add_club(lx: float, lz: float, shaft_len: float, splay_z: float, splay_x: float, kind: str) -> None:
        bx, by, bz = bag_pt(lx, 0.85, lz)
        tz = bag_tilt + splay_z
        tx = splay_x
        dir_x = -math.sin(tz)
        dir_y = math.cos(tz) * math.cos(tx)
        dir_z = math.sin(tx)
        sh_m = m_graphite if kind in ("driver", "wood", "hybrid") else m_chrome
        # Stepped smooth cylindrical shaft + black hosel ferrule + peeking grip top wrap
        b.add_cylinder(sh_m, bx + dir_x * shaft_len * 0.5, by + dir_y * shaft_len * 0.5, bz + dir_z * shaft_len * 0.5, 0.0052, 0.0040, shaft_len, 14, rot_z=tz, rot_x=tx)
        b.add_lathe(m_cuff, [(0.0115, -0.025), (0.0105, 0.035), (0.007, 0.048)], bx + dir_x * 0.025, by + dir_y * 0.025, bz + dir_z * 0.025, 16, rot_z=tz, rot_x=tx, cap_top=True)
        hx, hy, hz = bx + dir_x * shaft_len, by + dir_y * shaft_len, bz + dir_z * shaft_len
        b.add_cylinder(m_cuff, hx - dir_x * 0.014, hy - dir_y * 0.014, hz - dir_z * 0.014, 0.0068, 0.0058, 0.022, 12, rot_z=tz, rot_x=tx)
        if kind == "driver":
            # Sculpted aerodynamic teardrop 460cc matte carbon/titanium driver head + polished curved face
            b.add_sphere(m_graphite, hx + 0.024, hy + 0.006, hz + 0.028, 0.048, 0.028, 0.056, rings=12, segs=22)
            b.add_beveled_box(m_chrome, hx + 0.030, hy + 0.005, hz + 0.054, 0.078, 0.042, 0.009, bevel=0.003, rot_y=0.22, rot_x=-0.16)
        elif kind in ("wood", "hybrid"):
            cov_m = m_cover_navy if kind == "wood" else m_leather
            b.add_lathe(cov_m, [
                (0.014, -0.075), (0.017, -0.040), (0.022, 0.0), (0.036, 0.035), (0.038, 0.068), (0.022, 0.088),
            ], hx, hy + 0.005, hz, segs=22, rot_z=tz + 0.14, rot_x=tx, cap_top=True)
            # Signature stitched cream stripe band & rounded knit barrel tip
            b.add_lathe(m_cover_knit, [(0.037, 0.028), (0.039, 0.044)], hx, hy + 0.005, hz, segs=22, rot_z=tz + 0.14, rot_x=tx)
            b.add_sphere(cov_m, hx - math.sin(tz + 0.14) * 0.085, hy + math.cos(tz + 0.14) * 0.085, hz + 0.008, 0.034, 0.032, 0.038, 10, 18)
        elif kind == "putter":
            b.add_beveled_box(m_stl, hx + 0.014, hy + 0.008, hz + 0.032, 0.024, 0.020, 0.092, bevel=0.004, rot_y=0.24)
            b.add_beveled_box(m_chrome, hx + 0.022, hy + 0.016, hz + 0.032, 0.004, 0.004, 0.042, bevel=0.001, rot_y=0.24)
        else:
            # Realistic forged steel cavity-back iron/wedge head: cylindrical hosel -> tapered thin topline -> muscular sole!
            b.add_cylinder(m_chrome, hx, hy + 0.008, hz, 0.0058, 0.0050, 0.026, 12, rot_z=tz, rot_x=tx)
            # Sculpted lofted iron blade mesh (6x4 grid tapering top edge -> rounded toe -> cushioned sole)
            pts_bl = np.zeros((4, 5, 3), dtype=np.float32)
            uvs_bl = np.zeros((4, 5, 2), dtype=np.float32)
            cy_r, sy_r = math.cos(0.24), math.sin(0.24)
            for bi in range(4):  # heel -> rounded toe (along local Z_bl)
                u_l = bi / 3.0
                z_bl = 0.005 + u_l * 0.068
                h_bl = 0.024 + math.sin(u_l * math.pi * 0.65) * 0.022
                thick = 0.011 * (1.0 - 0.35 * u_l)
                for bj in range(5):  # wrap around thickness & vertical blade height
                    ang_b = (bj / 4.0) * math.tau
                    dx_bl = math.sin(ang_b) * (thick * 0.5)
                    dy_bl = -math.cos(ang_b) * (h_bl * 0.5) + u_l * 0.006
                    wx = dx_bl * cy_r + z_bl * sy_r
                    wz = -dx_bl * sy_r + z_bl * cy_r
                    pts_bl[bi, bj] = (hx + wx + 0.004, hy + dy_bl + 0.016, hz + wz)
                    uvs_bl[bi, bj] = [u_l, bj / 4.0]
            b.add_smooth_grid(m_chrome, pts_bl, uvs_bl, flip=False, wrap_j=True)
            b.add_sphere(m_chrome, hx + 0.022, hy + 0.022, hz + 0.068, 0.006, 0.018, 0.008, 6, 10)

    add_club(-0.04, -0.05, 0.42, -0.10, -0.08, "driver")
    add_club(-0.02,  0.04, 0.38, -0.06,  0.07, "wood")
    add_club( 0.04, -0.06, 0.34,  0.02, -0.10, "hybrid")
    for idx_i, (ix, iz, ilen, sz_s, sx_s) in enumerate([
        (-0.05,  0.02, 0.31, -0.12,  0.02),
        ( 0.01,  0.06, 0.28, -0.04,  0.10),
        ( 0.06,  0.02, 0.26,  0.05,  0.05),
        ( 0.05, -0.02, 0.24,  0.08, -0.04),
        (-0.01, -0.08, 0.22, -0.02, -0.12),
        ( 0.02,  0.08, 0.20,  0.04,  0.13),
    ]):
        add_club(ix, iz, ilen, sz_s, sx_s, "iron")
    add_club(-0.06, -0.01, 0.19, -0.14, 0.00, "putter")
    tris, sz = b.export_glb(os.path.join(rdir, "range_bag_stand_clubs.glb"))
    out.append({"id": "range_bag_stand_clubs", "path": "res://UltraAssets/range/range_bag_stand_clubs.glb", "tris": tris, "bytes": sz})

    # 4. Carved Granite Yardage Monument
    b = GlbBuilder("range_yardage_monument")
    m_gr = b.add_material("granite", tx_granite)
    m_br = b.add_material("bronze", tx_bronze, metallic=0.88, roughness=0.32)
    b.add_beveled_box(m_gr, 0.0, -0.08, 0.0, 0.96, 0.28, 0.62, bevel=0.02)
    b.add_beveled_box(m_gr, 0.0, 0.36, 0.0, 0.78, 0.72, 0.44, bevel=0.02)
    b.add_beveled_box(m_gr, 0.0, 0.74, 0.0, 0.84, 0.10, 0.50, bevel=0.015)
    b.add_beveled_box(m_br, -0.22, 0.42, 0.0, 0.04, 0.44, 0.34, bevel=0.006)
    tris, sz = b.export_glb(os.path.join(rdir, "range_yardage_monument.glb"))
    out.append({"id": "range_yardage_monument", "path": "res://UltraAssets/range/range_yardage_monument.glb", "tris": tris, "bytes": sz})

    # 5. Realistic Organic Torn Sod / Earth Divot Pelt (curled grass flap over dark root soil clod)
    b = GlbBuilder("range_divot_chunk")
    tx_soil = _make_solid_pbr_tex((0.13, 0.085, 0.052), 0.96, 0.0, 0.14, 421, 256, cc0_mat="bunker_lip_loam")
    tx_turf = _make_solid_pbr_tex((0.18, 0.34, 0.10), 0.88, 0.0, 0.12, 422, 256, cc0_mat="fairway_ryegrass")
    m_soil = b.add_material("soil", tx_soil)
    m_turf = b.add_material("turf", tx_turf)
    b.add_sphere(m_soil, 0.0, 0.006, 0.0, 0.054, 0.012, 0.032, rings=6, segs=12)
    b.add_sphere(m_turf, -0.008, 0.014, 0.002, 0.048, 0.008, 0.028, rings=6, segs=12)
    b.add_sphere(m_soil, 0.050, 0.005, -0.016, 0.022, 0.008, 0.016, rings=5, segs=10)
    tris, sz = b.export_glb(os.path.join(rdir, "range_divot_chunk.glb"))
    out.append({"id": "range_divot_chunk", "path": "res://UltraAssets/range/range_divot_chunk.glb", "tris": tris, "bytes": sz})

    return out


def main() -> None:
    emblem_n = bake_flag_emblems()
    clubhouses = build_clubhouses()
    props = build_props()
    vehicles = build_vehicles_and_ambient()
    rng_assets = build_range_assets()

    manifest = {
        "schema_version": 1,
        "phase": 6,
        "flag_emblems": emblem_n,
        "clubhouses": clubhouses,
        "props": props,
        "vehicles_and_ambient": vehicles,
        "range": rng_assets,
    }
    m_path = os.path.join(ULTRA_ROOT, "phase6_manifest.json")
    with open(m_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)

    all_items = clubhouses + props + vehicles + rng_assets
    total_mb = sum(x["bytes"] for x in all_items) / (1024.0 * 1024.0)
    print(f"[Phase6Assets] Built {len(all_items)} PBR .glb assets ({total_mb:.2f} MB total) -> {m_path}")
    for item in all_items:
        print(f"  - {item['id']}: {item['tris']} tris, {item['bytes']/1024.0:.1f} KB")


if __name__ == "__main__":
    main()
