#!/usr/bin/env python3
"""Builds the 12-surface 4K Golf PBR Material Library for `ultra_photoreal_pack.pck`
(Phase 2 Change 2.3).

Outputs under UltraAssets/materials/<surface_id>/:
  - albedo.png  (4096x4096 RGB sRGB, physically calibrated linear reflectance 0.03-0.82)
  - normal.png  (4096x4096 RGB OpenGL tangent-space normal)
  - orm.png     (4096x4096 RGB linear packed: R=AO, G=Roughness, B=Height)
Plus UltraAssets/manifest.json containing exact physical `tile_size_m`,
`roughness_floor`, `provenance`, and Fab/Megascans override metadata.

Supports two workflows:
  1. Offline GPLv2-safe procedural 4K baseline (`--source procedural`, default)
  2. External scanned drop-in ingest (`--ingest-dir <path>`), e.g., user-downloaded
     Quixel Megascans (Fab Standard License) or Poly Haven / ambientCG CC0 4K sets:
       <ingest_dir>/<surface_id>/{albedo,normal,ao,roughness,height}.{png,jpg,exr,tif}
     Any missing surface slot falls back cleanly to the procedural generator.

Usage:
  python scripts/tools/build_ultra_material_pack.py [--size 4096] [--only green_bentgrass,bunker_silica_white]
  python scripts/tools/build_ultra_material_pack.py --ingest-dir D:/Megascans4K --size 4096

Requires: numpy, Pillow, scipy
"""
import argparse
import hashlib
import json
import math
import os
import sys
import time
from typing import Dict, List, Optional, Tuple

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_ROOT = os.path.join(REPO, "UltraAssets")
MAT_ROOT = os.path.join(OUT_ROOT, "materials")

# Authoritative 12-surface golf agronomy PBR specification
SURFACE_SPECS: List[Dict] = [
    {"id": "green_bentgrass", "name": "Championship Creeping Bentgrass Green (3mm)", "tile_size_m": 1.5, "roughness_floor": 0.72, "role": "green", "pom_depth": 0.004},
    {"id": "collar_fringe", "name": "Mown Collar / Fringe Turf (10mm)", "tile_size_m": 1.8, "roughness_floor": 0.82, "role": "collar", "pom_depth": 0.008},
    {"id": "fairway_ryegrass", "name": "Ryegrass / Bermuda Fairway (13mm)", "tile_size_m": 2.2, "roughness_floor": 0.78, "role": "fairway", "pom_depth": 0.010},
    {"id": "rough_bluegrass", "name": "Kentucky Bluegrass First-Cut & Rough (50mm)", "tile_size_m": 2.6, "roughness_floor": 0.86, "role": "rough", "pom_depth": 0.022},
    {"id": "native_fescue", "name": "Native Fescue / Links Heather / Dormant Straw", "tile_size_m": 3.2, "roughness_floor": 0.86, "role": "fescue", "pom_depth": 0.032},
    {"id": "bunker_silica_white", "name": "Tour White Crushed Silica Bunker Sand", "tile_size_m": 1.8, "roughness_floor": 0.86, "role": "bunker", "pom_depth": 0.035},
    {"id": "bunker_links_tan", "name": "Links Tan Pot-Bunker Sand & Revetted Sod", "tile_size_m": 2.0, "roughness_floor": 0.86, "role": "bunker_links", "pom_depth": 0.038},
    {"id": "pine_straw_duff", "name": "Eastern Pine Straw & Aged Bark Forest Duff", "tile_size_m": 2.4, "roughness_floor": 0.90, "role": "mulch", "pom_depth": 0.042},
    {"id": "bunker_lip_loam", "name": "Exposed Bunker-Lip Loam & Root-Bound Soil", "tile_size_m": 1.6, "roughness_floor": 0.90, "role": "soil_lip", "pom_depth": 0.036},
    {"id": "pond_bank_riprap", "name": "Wet Pond-Bank Silt, Pebbles & Riprap Stone", "tile_size_m": 2.6, "roughness_floor": 0.62, "role": "shoreline", "pom_depth": 0.045},
    {"id": "cart_path_concrete", "name": "Broom-Finished Concrete Cart Path", "tile_size_m": 3.6, "roughness_floor": 0.84, "role": "cart_path_concrete", "pom_depth": 0.024},
    {"id": "asphalt_granite_path", "name": "Weathered Asphalt Road & Crushed Granite", "tile_size_m": 3.0, "roughness_floor": 0.82, "role": "cart_path_asphalt", "pom_depth": 0.022},
]


# ---------------------------------------------------------------------------
# Fast vectorized seamless noise & PBR math helpers
# ---------------------------------------------------------------------------
def fft_fbm(size: int, beta: float, seed: int, f_min: float = 1.0, f_max: float = -1.0, sx: float = 1.0, sy: float = 1.0) -> np.ndarray:
    """Seamless 1/f^beta noise in [0, 1] with optional anisotropy (sx, sy)."""
    rng = np.random.default_rng(seed)
    white = rng.standard_normal((size, size)).astype(np.float32)
    fy = np.fft.fftfreq(size).astype(np.float32)[:, None] * size * sy
    fx = np.fft.rfftfreq(size).astype(np.float32)[None, :] * size * sx
    freq = np.sqrt(fx * fx + fy * fy)
    filt = np.where(freq >= f_min, 1.0 / np.maximum(freq, 1.0) ** beta, 0.0).astype(np.float32)
    if f_max > 0.0:
        filt *= (freq <= f_max).astype(np.float32)
    spec = np.fft.rfft2(white) * filt
    spec[0, 0] = 0.0
    n = np.fft.irfft2(spec, s=(size, size)).astype(np.float32)
    std = float(np.std(n))
    return np.clip(0.5 + n / max(std * 4.6, 1e-6), 0.0, 1.0)


def blur_wrap(arr: np.ndarray, sigma: float) -> np.ndarray:
    return gaussian_filter(arr.astype(np.float32), sigma=sigma, mode="wrap")


def norm01(arr: np.ndarray, p_lo: float = 1.0, p_hi: float = 99.0) -> np.ndarray:
    lo = float(np.percentile(arr, p_lo))
    hi = float(np.percentile(arr, p_hi))
    return np.clip((arr - lo) / max(hi - lo, 1e-6), 0.0, 1.0).astype(np.float32)


def normal_from_height(h: np.ndarray, strength: float) -> np.ndarray:
    """OpenGL tangent-space normal RGB in [0, 1]."""
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * (0.5 * strength)
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * (0.5 * strength)
    inv_len = 1.0 / np.sqrt(dx * dx + dy * dy + 1.0)
    nx = -dx * inv_len
    ny = dy * inv_len  # +Y up OpenGL convention
    nz = inv_len
    out = np.empty((h.shape[0], h.shape[1], 3), dtype=np.float32)
    out[..., 0] = nx * 0.5 + 0.5
    out[..., 1] = ny * 0.5 + 0.5
    out[..., 2] = nz * 0.5 + 0.5
    return out


def mix_rgb(c0: Tuple[float, float, float], c1: Tuple[float, float, float], t: np.ndarray) -> np.ndarray:
    t3 = np.clip(t, 0.0, 1.0)[..., None]
    a = np.array(c0, dtype=np.float32)[None, None, :]
    b = np.array(c1, dtype=np.float32)[None, None, :]
    return a * (1.0 - t3) + b * t3


def to_u8(arr: np.ndarray) -> np.ndarray:
    return np.clip(arr * 255.0 + 0.5, 0.0, 255.0).astype(np.uint8)


def pack_orm(ao: np.ndarray, rough: np.ndarray, height: np.ndarray) -> np.ndarray:
    out = np.empty((ao.shape[0], ao.shape[1], 3), dtype=np.float32)
    out[..., 0] = np.clip(ao, 0.0, 1.0)
    out[..., 1] = np.clip(rough, 0.0, 1.0)
    out[..., 2] = np.clip(height, 0.0, 1.0)
    return out


def turf_fiber_layers(
    size: int,
    seed: int,
    clump_beta: float,
    blade_sx: float,
    blade_sy: float,
    blade_fmin: float,
    dark_srgb: Tuple[float, float, float],
    mid_srgb: Tuple[float, float, float],
    tip_srgb: Tuple[float, float, float],
    dry_srgb: Tuple[float, float, float],
    dry_amount: float,
    rough_lo: float,
    rough_hi: float,
    normal_strength: float,
    verticut_freq: int = 0,
    num_strokes: int = 0,
    stroke_len_px: Tuple[int, int] = (8, 22),
    stroke_w_px: int = 2,
) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Synthesizes seamless high-frequency turf fiber albedo/normal/ORM."""
    macro = fft_fbm(size, 1.45, seed + 1, f_min=2.0, f_max=28.0)
    clumps = fft_fbm(size, clump_beta, seed + 2, f_min=8.0, f_max=160.0)
    # Two orthogonal/angled directional fiber fields for natural intertwined blades
    f_a = fft_fbm(size, 0.90, seed + 3, f_min=blade_fmin, f_max=size * 0.45, sx=blade_sx, sy=blade_sy)
    f_b = fft_fbm(size, 0.92, seed + 4, f_min=blade_fmin * 0.9, f_max=size * 0.45, sx=blade_sy * 0.85, sy=blade_sx * 1.15)
    f_micro = fft_fbm(size, 0.65, seed + 5, f_min=size * 0.08, f_max=size * 0.48)

    # Combine fiber peaks sharply so individual blades read distinctly at 1-2m close-up
    blade_h = np.clip(np.maximum(f_a, f_b) * 0.62 + clumps * 0.24 + f_micro * 0.14, 0.0, 1.0)
    blade_h = norm01(blade_h, 2.0, 98.0)

    if verticut_freq > 0:
        xx = np.linspace(0.0, 2.0 * np.pi * verticut_freq, size, endpoint=False, dtype=np.float32)[None, :]
        vc = (0.5 + 0.5 * np.sin(xx + (macro - 0.5) * 0.35))
        blade_h = np.clip(blade_h - (1.0 - vc) * 0.09, 0.0, 1.0)

    # Optional crisp wrapped blade strokes for close-up macro turf (rough, collar, fescue)
    if num_strokes > 0:
        h_canvas = Image.fromarray(to_u8(blade_h), "L")
        draw = ImageDraw.Draw(h_canvas)
        rng = np.random.default_rng(seed + 99)
        xs = rng.integers(0, size, size=num_strokes)
        ys = rng.integers(0, size, size=num_strokes)
        angs = rng.uniform(0.0, 2.0 * np.pi, size=num_strokes)
        lens = rng.uniform(stroke_len_px[0], stroke_len_px[1], size=num_strokes)
        vals = rng.integers(145, 255, size=num_strokes)
        # Draw directly with wrap duplication near borders
        for i in range(num_strokes):
            x0, y0 = int(xs[i]), int(ys[i])
            dx = math.cos(float(angs[i])) * float(lens[i])
            dy = math.sin(float(angs[i])) * float(lens[i])
            x1, y1 = int(x0 + dx), int(y0 + dy)
            v = int(vals[i])
            draw.line((x0, y0, x1, y1), fill=v, width=stroke_w_px)
            if x0 < 32 or x1 < 0:
                draw.line((x0 + size, y0, x1 + size, y1), fill=v, width=stroke_w_px)
            elif x0 > size - 32 or x1 >= size:
                draw.line((x0 - size, y0, x1 - size, y1), fill=v, width=stroke_w_px)
            if y0 < 32 or y1 < 0:
                draw.line((x0, y0 + size, x1, y1 + size), fill=v, width=stroke_w_px)
            elif y0 > size - 32 or y1 >= size:
                draw.line((x0, y0 - size, x1, y1 - size), fill=v, width=stroke_w_px)
        stroke_h = np.asarray(h_canvas, dtype=np.float32) / 255.0
        blade_h = np.clip(blade_h * 0.42 + stroke_h * 0.58, 0.0, 1.0)

    # Calibrated chlorophyll albedo (deep thatch cavities -> olive mid -> muted sunlit tips -> dry flecks)
    t_mid = np.clip(blade_h * 1.35, 0.0, 1.0)
    t_tip = np.clip((blade_h - 0.52) / 0.46, 0.0, 1.0)
    alb = mix_rgb(dark_srgb, mid_srgb, t_mid)
    alb = alb * (1.0 - t_tip[..., None]) + np.array(tip_srgb, dtype=np.float32)[None, None, :] * t_tip[..., None]

    # Subtle moisture / dry straw variation
    dry_mask = np.clip((macro - (0.72 - dry_amount * 0.40)) / 0.28, 0.0, 1.0) * np.clip((blade_h - 0.30) / 0.55, 0.0, 1.0)
    dry_mask *= dry_amount
    alb = alb * (1.0 - dry_mask[..., None]) + np.array(dry_srgb, dtype=np.float32)[None, None, :] * dry_mask[..., None]

    # Subtle organic macro variation (no tiling glare)
    alb *= (0.93 + 0.14 * macro)[..., None]
    alb = np.clip(alb, 0.0, 1.0)

    ao = np.clip(0.46 + 0.54 * (blade_h ** 0.85), 0.35, 1.0)
    rough = np.clip(rough_hi - (rough_hi - rough_lo) * (blade_h ** 1.15) - 0.02 * dry_mask, rough_lo, 0.99)
    norm = normal_from_height(blade_h, normal_strength)
    return alb, norm, pack_orm(ao, rough, blade_h)


# ---------------------------------------------------------------------------
# All 12 Golf Surface Generators
# ---------------------------------------------------------------------------
def gen_surface(surface_id: str, size: int) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    if surface_id == "green_bentgrass":
        return turf_fiber_layers(
            size, 3001, clump_beta=1.10, blade_sx=2.2, blade_sy=0.85, blade_fmin=42.0,
            dark_srgb=(0.11, 0.20, 0.065), mid_srgb=(0.20, 0.34, 0.115), tip_srgb=(0.28, 0.42, 0.155),
            dry_srgb=(0.36, 0.39, 0.18), dry_amount=0.14,
            rough_lo=0.72, rough_hi=0.90, normal_strength=2.4, verticut_freq=24,
        )
    if surface_id == "collar_fringe":
        return turf_fiber_layers(
            size, 3011, clump_beta=1.15, blade_sx=1.8, blade_sy=0.95, blade_fmin=30.0,
            dark_srgb=(0.09, 0.17, 0.055), mid_srgb=(0.17, 0.30, 0.098), tip_srgb=(0.24, 0.37, 0.13),
            dry_srgb=(0.34, 0.36, 0.16), dry_amount=0.18,
            rough_lo=0.82, rough_hi=0.95, normal_strength=3.2,
            num_strokes=max(16000, (size * size) // 220), stroke_len_px=(6, 14), stroke_w_px=max(1, size // 1800),
        )
    if surface_id == "fairway_ryegrass":
        return turf_fiber_layers(
            size, 3021, clump_beta=1.18, blade_sx=2.5, blade_sy=0.80, blade_fmin=28.0,
            dark_srgb=(0.105, 0.19, 0.06), mid_srgb=(0.21, 0.34, 0.11), tip_srgb=(0.30, 0.43, 0.15),
            dry_srgb=(0.38, 0.39, 0.18), dry_amount=0.20,
            rough_lo=0.78, rough_hi=0.93, normal_strength=3.0,
            num_strokes=max(18000, (size * size) // 200), stroke_len_px=(7, 16), stroke_w_px=max(1, size // 1800),
        )
    if surface_id == "rough_bluegrass":
        return turf_fiber_layers(
            size, 3031, clump_beta=1.28, blade_sx=1.6, blade_sy=1.05, blade_fmin=14.0,
            dark_srgb=(0.075, 0.145, 0.048), mid_srgb=(0.145, 0.255, 0.088), tip_srgb=(0.24, 0.34, 0.125),
            dry_srgb=(0.40, 0.35, 0.17), dry_amount=0.32,
            rough_lo=0.86, rough_hi=0.98, normal_strength=4.8,
            num_strokes=max(32000, (size * size) // 120), stroke_len_px=(14, 34), stroke_w_px=max(2, size // 1200),
        )
    if surface_id == "native_fescue":
        return turf_fiber_layers(
            size, 3041, clump_beta=1.32, blade_sx=2.8, blade_sy=0.65, blade_fmin=10.0,
            dark_srgb=(0.16, 0.14, 0.075), mid_srgb=(0.27, 0.28, 0.13), tip_srgb=(0.47, 0.41, 0.21),
            dry_srgb=(0.56, 0.48, 0.26), dry_amount=0.74,
            rough_lo=0.86, rough_hi=0.98, normal_strength=5.4,
            num_strokes=max(42000, (size * size) // 95), stroke_len_px=(22, 56), stroke_w_px=max(2, size // 1100),
        )
    if surface_id in ("bunker_silica_white", "bunker_links_tan"):
        is_white = surface_id == "bunker_silica_white"
        seed = 3051 if is_white else 3061
        macro = fft_fbm(size, 1.50, seed, f_min=2.0, f_max=18.0)
        mid = fft_fbm(size, 1.05, seed + 1, f_min=16.0, f_max=140.0)
        grain = fft_fbm(size, 0.40, seed + 2, f_min=size * 0.18, f_max=size * 0.49)
        rng = np.random.default_rng(seed + 3)
        sparkle = rng.random((size, size), dtype=np.float32)

        # Groomed physical sand rake furrows (~4 cm spacing across 1.8m -> ~44 teeth/tile!)
        ridges = 44 if is_white else 30
        yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / float(size)
        # Subtle real-world rake curve (NOT wavy zebra stripes!)
        warp = (macro - 0.5) * 0.008 + (mid - 0.5) * 0.0022
        phase = (xx * ridges + warp * ridges) * (2.0 * np.pi)
        rake = 0.5 + 0.5 * np.sin(phase)
        rake = np.power(rake, 0.88 if is_white else 1.10)
        h = np.clip(rake * 0.58 + mid * 0.20 + grain * 0.22, 0.0, 1.0)
        if is_white:
            c_trough = (0.71, 0.66, 0.56)
            c_crest = (0.81, 0.77, 0.67)
            speck = ((sparkle > 0.968).astype(np.float32) - (sparkle < 0.015).astype(np.float32) * 0.5) * 0.07
        else:
            c_trough = (0.54, 0.45, 0.33)
            c_crest = (0.66, 0.57, 0.42)
            speck = ((sparkle > 0.945).astype(np.float32) * -0.08 + (sparkle < 0.02).astype(np.float32) * 0.05)
        alb = mix_rgb(c_trough, c_crest, h * 0.75 + macro * 0.25)
        alb = np.clip(alb + speck[..., None] + (grain - 0.5)[..., None] * 0.055, 0.0, 1.0)
        ao = np.clip(0.76 + 0.24 * rake, 0.68, 1.0)
        rough = np.clip(0.95 - 0.07 * rake - 0.02 * (sparkle > 0.97).astype(np.float32), 0.86, 0.99)
        norm = normal_from_height(h, 5.4 if is_white else 4.8)
        return alb, norm, pack_orm(ao, rough, h)

    if surface_id == "pine_straw_duff":
        seed = 3071
        humus = fft_fbm(size, 1.35, seed, f_min=3.0, f_max=64.0)
        chips = fft_fbm(size, 0.95, seed + 1, f_min=20.0, f_max=220.0)
        h_base = np.clip(humus * 0.48 + chips * 0.52, 0.0, 1.0)
        alb_im = Image.fromarray(to_u8(mix_rgb((0.12, 0.08, 0.048), (0.24, 0.16, 0.095), h_base)), "RGB")
        h_im = Image.fromarray(to_u8(h_base * 0.55), "L")
        d_alb = ImageDraw.Draw(alb_im)
        d_h = ImageDraw.Draw(h_im)
        rng = np.random.default_rng(seed + 5)
        n_needles = max(48000, (size * size) // 75)
        xs = rng.integers(0, size, size=n_needles)
        ys = rng.integers(0, size, size=n_needles)
        angs = rng.uniform(0.0, 2.0 * np.pi, size=n_needles)
        lens = rng.uniform(size * 0.012, size * 0.042, size=n_needles)
        tones = rng.random(n_needles)
        w_n = max(1, size // 1400)
        for i in range(n_needles):
            x0, y0 = int(xs[i]), int(ys[i])
            x1 = int(x0 + math.cos(float(angs[i])) * float(lens[i]))
            y1 = int(y0 + math.sin(float(angs[i])) * float(lens[i]))
            t = float(tones[i])
            col = (int(62 + 92 * t), int(38 + 56 * t), int(20 + 28 * t))
            hv = int(120 + 130 * t)
            d_alb.line((x0, y0, x1, y1), fill=col, width=w_n)
            d_h.line((x0, y0, x1, y1), fill=hv, width=w_n)
            ox = size if min(x0, x1) < 0 else (-size if max(x0, x1) >= size else 0)
            oy = size if min(y0, y1) < 0 else (-size if max(y0, y1) >= size else 0)
            if ox != 0:
                d_alb.line((x0 + ox, y0, x1 + ox, y1), fill=col, width=w_n)
                d_h.line((x0 + ox, y0, x1 + ox, y1), fill=hv, width=w_n)
            if oy != 0:
                d_alb.line((x0, y0 + oy, x1, y1 + oy), fill=col, width=w_n)
                d_h.line((x0, y0 + oy, x1, y1 + oy), fill=hv, width=w_n)
        alb = np.asarray(alb_im, dtype=np.float32) / 255.0
        h = np.asarray(h_im, dtype=np.float32) / 255.0
        ao = np.clip(0.38 + 0.62 * h, 0.30, 1.0)
        rough = np.clip(0.98 - 0.08 * h, 0.90, 0.99)
        norm = normal_from_height(h, 5.5)
        return alb, norm, pack_orm(ao, rough, h)

    if surface_id == "bunker_lip_loam":
        seed = 3081
        strata = fft_fbm(size, 1.40, seed, f_min=2.0, f_max=56.0, sx=0.45, sy=2.8)
        clods = fft_fbm(size, 1.15, seed + 1, f_min=10.0, f_max=220.0)
        grit = fft_fbm(size, 0.55, seed + 2, f_min=size * 0.08, f_max=size * 0.48)
        h = norm01(strata * 0.40 + clods * 0.42 + grit * 0.18, 1.0, 99.0)
        alb = mix_rgb((0.10, 0.072, 0.048), (0.27, 0.195, 0.130), h)
        # Organic curved multi-segment exposed root tendrils embedded into cloddy humus
        h_im = Image.fromarray(to_u8(h), "L")
        a_im = Image.fromarray(to_u8(alb), "RGB")
        dh = ImageDraw.Draw(h_im)
        da = ImageDraw.Draw(a_im)
        rng = np.random.default_rng(seed + 9)
        n_roots = max(4200, int(size * 1.1))
        for _ in range(n_roots):
            pts = []
            cx = float(rng.integers(0, size))
            cy = float(rng.integers(0, size))
            segs = int(rng.integers(3, 7))
            step_y = float(rng.uniform(size * 0.008, size * 0.022))
            pts.append((cx, cy))
            for _s in range(segs):
                cx += float(rng.uniform(-step_y * 0.65, step_y * 0.65))
                cy += step_y * float(rng.uniform(0.7, 1.3))
                pts.append((cx, cy))
            t = float(rng.random())
            rcol = (int(68 + 52 * t), int(50 + 40 * t), int(32 + 26 * t))
            rh = int(175 + 65 * t)
            rw = max(1, int(size // 2200) if t < 0.7 else int(size // 1300))
            da.line(pts, fill=rcol, width=rw, joint="curve")
            dh.line(pts, fill=rh, width=rw, joint="curve")
        alb = np.asarray(a_im, dtype=np.float32) / 255.0
        alb *= (0.86 + 0.28 * clods)[..., None]
        # Subtle fine mineral sand dust specks mixed in loam
        sand_fleck = (grit > 0.78).astype(np.float32) * 0.22
        alb = np.clip(alb + sand_fleck[..., None] * np.array([0.42, 0.35, 0.24], dtype=np.float32), 0.0, 1.0)
        h = np.asarray(h_im, dtype=np.float32) / 255.0
        ao = np.clip(0.38 + 0.62 * h, 0.32, 1.0)
        rough = np.clip(0.98 - 0.07 * h, 0.90, 0.99)
        norm = normal_from_height(h, 6.4)
        return alb, norm, pack_orm(ao, rough, h)

    if surface_id == "pond_bank_riprap":
        seed = 3091
        # Seamless Voronoi stone cobble field (real dome height, crevice grout, moss/silt mottling!)
        n_cells = 144
        rng = np.random.default_rng(seed)
        pts = rng.random((n_cells, 2), dtype=np.float32)
        cell_tone = rng.uniform(0.28, 0.72, size=n_cells).astype(np.float32)
        cell_warm = rng.uniform(-0.04, 0.05, size=n_cells).astype(np.float32)
        cell_h_off = rng.uniform(0.65, 1.00, size=n_cells).astype(np.float32)

        # Compute exact periodic Voronoi at 1024 then bicubic-upsample + add crisp 4K rock micro-detail
        v_sz = min(size, 512)
        yy, xx = np.mgrid[0:v_sz, 0:v_sz].astype(np.float32) / float(v_sz)
        f1 = np.full((v_sz, v_sz), 1e9, dtype=np.float32)
        f2 = np.full((v_sz, v_sz), 1e9, dtype=np.float32)
        cid = np.zeros((v_sz, v_sz), dtype=np.int32)
        for idx in range(n_cells):
            dx = np.abs(xx - pts[idx, 0])
            dx = np.minimum(dx, 1.0 - dx)
            dy = np.abs(yy - pts[idx, 1])
            dy = np.minimum(dy, 1.0 - dy)
            d = np.sqrt(dx * dx + dy * dy)
            swap = d < f1
            f2 = np.where(swap, f1, np.minimum(f2, d))
            f1 = np.where(swap, d, f1)
            cid = np.where(swap, idx, cid)

        edge_lo = np.clip((f2 - f1) / 0.022, 0.0, 1.0)
        dome_lo = np.power(edge_lo, 0.42) * np.clip(1.0 - f1 * 5.2, 0.25, 1.0) * cell_h_off[cid]
        tone_lo = cell_tone[cid]
        warm_lo = cell_warm[cid]

        # Upsample cleanly to target 4K size & multiply crisp 4K granite/silt grain
        dome = np.asarray(Image.fromarray(to_u8(dome_lo), "L").resize((size, size), Image.Resampling.BICUBIC), dtype=np.float32) / 255.0
        edge = np.asarray(Image.fromarray(to_u8(edge_lo), "L").resize((size, size), Image.Resampling.BICUBIC), dtype=np.float32) / 255.0
        tone = np.asarray(Image.fromarray(to_u8(tone_lo), "L").resize((size, size), Image.Resampling.NEAREST), dtype=np.float32) / 255.0
        warm = np.asarray(Image.fromarray(to_u8(np.clip(warm_lo * 5.0 + 0.5, 0.0, 1.0)), "L").resize((size, size), Image.Resampling.NEAREST), dtype=np.float32) / 255.0 - 0.5

        rock_micro = fft_fbm(size, 0.95, seed + 2, f_min=16.0, f_max=size * 0.46)
        silt_grit = fft_fbm(size, 1.25, seed + 3, f_min=4.0, f_max=140.0)
        stone_mask = np.clip((edge - 0.14) / 0.24, 0.0, 1.0)

        h = np.clip(stone_mask * (0.28 + dome * 0.62 + (rock_micro - 0.5) * 0.18) + (1.0 - stone_mask) * (0.14 * silt_grit), 0.0, 1.0)
        silt_col = mix_rgb((0.10, 0.09, 0.072), (0.20, 0.175, 0.135), silt_grit)
        # Mossy wet tint right inside damp crevices
        moss_col = np.array((0.12, 0.15, 0.085), dtype=np.float32)[None, None, :]
        moss_w = np.clip((1.0 - stone_mask) * (silt_grit - 0.45) * 1.4, 0.0, 0.55)[..., None]
        silt_col = silt_col * (1.0 - moss_w) + moss_col * moss_w

        stone_v = np.clip(tone * 0.72 + rock_micro * 0.34, 0.0, 1.0)
        stone_col = np.stack([
            stone_v * 0.58 + warm * 0.06,
            stone_v * 0.56 + warm * 0.02,
            stone_v * 0.52 - warm * 0.04,
        ], axis=-1)
        # Slight damp rim darkening at stone bases
        stone_col *= (0.72 + 0.34 * np.clip(dome, 0.0, 1.0))[..., None]
        alb = np.clip(silt_col * (1.0 - stone_mask[..., None]) + stone_col * stone_mask[..., None], 0.0, 1.0)
        ao = np.clip(0.32 + 0.68 * h, 0.28, 1.0)
        # Wet silt crevices lower roughness (0.62 floor); weathered stone tops matte (0.86-0.93)
        rough = np.clip(0.62 + 0.29 * stone_mask + (0.5 - rock_micro) * 0.06, 0.62, 0.96)
        norm = normal_from_height(h, 7.6)
        return alb, norm, pack_orm(ao, rough, h)

    if surface_id == "cart_path_concrete":
        seed = 3101
        macro = fft_fbm(size, 1.45, seed, f_min=2.0, f_max=22.0)
        pores = fft_fbm(size, 0.65, seed + 1, f_min=28.0, f_max=size * 0.45)
        broom = fft_fbm(size, 0.85, seed + 2, f_min=24.0, f_max=size * 0.48, sx=0.22, sy=4.2)
        h = np.clip(macro * 0.20 + pores * 0.35 + broom * 0.45, 0.0, 1.0)

        # Two expansion-joint slabs across the 3.6m tile (1.8m joint spacing!)
        yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / float(size)
        d_joint = np.minimum(np.abs(yy - 0.0), np.minimum(np.abs(yy - 0.5), np.abs(yy - 1.0)))
        joint_w = 0.0045
        joint_mask = np.clip(1.0 - d_joint / joint_w, 0.0, 1.0) ** 1.4
        h = np.clip(h - joint_mask * 0.55, 0.0, 1.0)

        # Subtle cart tire-wear tracks & moss staining inside joints
        tire = np.exp(-((xx - 0.26) / 0.08) ** 2) + np.exp(-((xx - 0.74) / 0.08) ** 2)
        alb = mix_rgb((0.46, 0.445, 0.415), (0.64, 0.62, 0.58), macro * 0.45 + broom * 0.35 + pores * 0.20)
        alb *= (1.0 - 0.09 * tire)[..., None]
        moss = np.clip(joint_mask * (0.4 + 0.6 * macro), 0.0, 1.0)
        alb = alb * (1.0 - moss[..., None] * 0.65) + np.array((0.18, 0.20, 0.13), dtype=np.float32)[None, None, :] * (moss[..., None] * 0.65)
        ao = np.clip(0.95 - 0.52 * joint_mask - 0.06 * (1.0 - pores), 0.35, 1.0)
        rough = np.clip(0.94 - 0.07 * tire - 0.03 * macro, 0.84, 0.98)
        norm = normal_from_height(h, 4.4)
        return alb, norm, pack_orm(ao, rough, h)

    if surface_id == "asphalt_granite_path":
        seed = 3111
        macro = fft_fbm(size, 1.40, seed, f_min=2.0, f_max=28.0)
        agg = fft_fbm(size, 0.52, seed + 1, f_min=size * 0.06, f_max=size * 0.49)
        chips = np.power(norm01(agg, 5.0, 95.0), 1.4)
        h = np.clip(macro * 0.22 + chips * 0.78, 0.0, 1.0)
        # Weathered charcoal-grey asphalt binder studded with crushed granite aggregate specks
        alb = mix_rgb((0.14, 0.14, 0.145), (0.31, 0.305, 0.295), chips * 0.78 + macro * 0.22)
        dust = np.clip((macro - 0.55) / 0.40, 0.0, 1.0) * 0.22
        alb = alb * (1.0 - dust[..., None]) + np.array((0.40, 0.36, 0.30), dtype=np.float32)[None, None, :] * dust[..., None]
        ao = np.clip(0.55 + 0.45 * chips, 0.45, 1.0)
        rough = np.clip(0.95 - 0.12 * chips - 0.03 * macro, 0.82, 0.98)
        norm = normal_from_height(h, 5.2)
        return alb, norm, pack_orm(ao, rough, h)

    raise ValueError(f"Unknown surface_id: {surface_id}")


# ---------------------------------------------------------------------------
# External scan ingest (Megascans / Fab / Poly Haven / ambientCG drop-in)
# ---------------------------------------------------------------------------
def _find_channel_file(folder: str, candidates: Tuple[str, ...]) -> Optional[str]:
    if not os.path.isdir(folder):
        return None
    files = sorted(os.listdir(folder))
    for cand in candidates:
        for fn in files:
            low = fn.lower()
            if cand in low and low.endswith((".png", ".jpg", ".jpeg", ".tif", ".tiff", ".webp")):
                return os.path.join(folder, fn)
    return None


def try_ingest_external(ingest_dir: str, surface_id: str, size: int) -> Optional[Tuple[np.ndarray, np.ndarray, np.ndarray, str]]:
    folder = os.path.join(ingest_dir, surface_id)
    if not os.path.isdir(folder):
        return None
    alb_p = _find_channel_file(folder, ("albedo", "basecolor", "base_color", "color", "diff"))
    nrm_p = _find_channel_file(folder, ("normal-ogl", "normal_gl", "normal", "nrm"))
    if not alb_p or not nrm_p:
        return None
    ao_p = _find_channel_file(folder, ("ao", "ambientocclusion", "occlusion"))
    rgh_p = _find_channel_file(folder, ("roughness", "rough", "rgh"))
    hgt_p = _find_channel_file(folder, ("height", "displacement", "disp"))

    alb = np.asarray(Image.open(alb_p).convert("RGB").resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0
    norm = np.asarray(Image.open(nrm_p).convert("RGB").resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0
    ao = np.asarray(Image.open(ao_p).convert("L").resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0 if ao_p else np.ones((size, size), dtype=np.float32)
    rgh = np.asarray(Image.open(rgh_p).convert("L").resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0 if rgh_p else np.full((size, size), 0.85, dtype=np.float32)
    hgt = np.asarray(Image.open(hgt_p).convert("L").resize((size, size), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0 if hgt_p else np.full((size, size), 0.5, dtype=np.float32)
    return alb, norm, pack_orm(ao, rgh, hgt), f"ingested:{os.path.basename(alb_p)}"


def write_godot_import(png_path: str, res_path: str, is_normal: bool) -> None:
    n_flag = 1 if is_normal else 0
    imp = (
        "[remap]\n\n"
        "importer=\"texture\"\n"
        "type=\"CompressedTexture2D\"\n\n"
        "[deps]\n\n"
        f"source_file=\"{res_path}\"\n\n"
        "[params]\n\n"
        "compress/mode=2\n"
        "compress/high_quality=false\n"
        "compress/lossy_quality=0.8\n"
        "compress/uastc_level=0\n"
        "compress/rdo_quality_loss=0.0\n"
        "compress/hdr_compression=1\n"
        f"compress/normal_map={n_flag}\n"
        "compress/channel_pack=0\n"
        "mipmaps/generate=true\n"
        "mipmaps/limit=-1\n"
        "roughness/mode=0\n"
        "roughness/src_normal=\"\"\n"
        "process/fix_alpha_border=true\n"
        "process/premult_alpha=false\n"
        "process/normal_map_invert_y=false\n"
        "process/hdr_as_srgb=false\n"
        "process/hdr_clamp_exposure=false\n"
        "process/size_limit=0\n"
        "detect_3d/compress_to=0\n"
    )
    with open(png_path + ".import", "w", encoding="utf-8", newline="\n") as f:
        f.write(imp)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=4096)
    ap.add_argument("--only", type=str, default="")
    ap.add_argument("--ingest-dir", type=str, default="")
    ap.add_argument("--out-root", type=str, default=OUT_ROOT)
    ap.add_argument("--version", type=str, default="2.0.0")
    ap.add_argument("--manifest-only", action="store_true")
    args = ap.parse_args()

    only_set = {s.strip() for s in args.only.split(",") if s.strip()}
    mat_root = os.path.join(args.out_root, "materials")
    os.makedirs(mat_root, exist_ok=True)

    manifest_path = os.path.join(args.out_root, "manifest.json")
    manifest_surfaces: Dict[str, Dict] = {}
    if os.path.exists(manifest_path):
        try:
            existing = json.load(open(manifest_path, "r", encoding="utf-8"))
            if isinstance(existing.get("surfaces"), dict):
                manifest_surfaces.update(existing["surfaces"])
        except Exception:
            pass

    t_all = time.time()
    for spec in SURFACE_SPECS:
        sid = spec["id"]
        out_dir = os.path.join(mat_root, sid)
        alb_path = os.path.join(out_dir, "albedo.png")
        nrm_path = os.path.join(out_dir, "normal.png")
        orm_path = os.path.join(out_dir, "orm.png")

        if args.manifest_only:
            if not (os.path.exists(alb_path) and os.path.exists(nrm_path) and os.path.exists(orm_path)):
                continue
            prov = manifest_surfaces.get(sid, {}).get("provenance", "procedural_4k_baseline")
        else:
            if only_set and sid not in only_set:
                continue
            t0 = time.time()
            os.makedirs(out_dir, exist_ok=True)

            ingested = try_ingest_external(args.ingest_dir, sid, args.size) if args.ingest_dir else None
            if ingested is not None:
                alb, norm, orm, prov = ingested
            else:
                alb, norm, orm = gen_surface(sid, args.size)
                prov = "procedural_4k_baseline"

            Image.fromarray(to_u8(alb), "RGB").save(alb_path, compress_level=3)
            Image.fromarray(to_u8(norm), "RGB").save(nrm_path, compress_level=3)
            Image.fromarray(to_u8(orm), "RGB").save(orm_path, compress_level=3)

            write_godot_import(alb_path, f"res://UltraAssets/materials/{sid}/albedo.png", is_normal=False)
            write_godot_import(nrm_path, f"res://UltraAssets/materials/{sid}/normal.png", is_normal=True)
            write_godot_import(orm_path, f"res://UltraAssets/materials/{sid}/orm.png", is_normal=False)

            mb = (os.path.getsize(alb_path) + os.path.getsize(nrm_path) + os.path.getsize(orm_path)) / (1024.0 * 1024.0)
            print(f"  [{sid}] {args.size}x{args.size} {prov} ({mb:.1f} MB PNGs, {time.time() - t0:.1f}s)")

        manifest_surfaces[sid] = {
            "name": spec["name"],
            "role": spec["role"],
            "resolution": args.size,
            "tile_size_m": spec["tile_size_m"],
            "roughness_floor": spec["roughness_floor"],
            "pom_depth": spec["pom_depth"],
            "albedo": f"res://UltraAssets/materials/{sid}/albedo.png",
            "normal": f"res://UltraAssets/materials/{sid}/normal.png",
            "orm": f"res://UltraAssets/materials/{sid}/orm.png",
            "provenance": prov,
        }

    manifest = {
        "schema_version": 2,
        "version": args.version,
        "package_name": "ultra_photoreal_pack.pck",
        "material_resolution": args.size,
        "orm_packing": {"r": "ao", "g": "roughness", "b": "height"},
        "provenance": "mixed_external_and_procedural" if args.ingest_dir else "procedural_4k_baseline",
        "megascans_override_ready": True,
        "surface_count": len(manifest_surfaces),
        "surfaces": manifest_surfaces,
    }
    with open(manifest_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2)
    print(f"Done: {len(manifest_surfaces)} surfaces written to {args.out_root} in {time.time() - t_all:.1f}s")


if __name__ == "__main__":
    main()
