#!/usr/bin/env python3
"""Hyperreal v2 — Seamless Groomed Tour Golf-Bunker Silica Sand PBR Baker (Blender 4.5 LTS).

Generates a mathematically periodic (100% seamless on all 4 edges) 2048x2048 PBR texture set
representing a 2.0 m x 2.0 m patch of hand-raked championship Tour silica bunker sand:
  - albedo.png : sRGB warm Tour champagne-ivory silica sand (~0.78-0.88 sRGB avg),
                 multi-scale quartz grain variation, sparse pale-quartz/buff/dark-mineral
                 specks, and subtle recessed furrow darkening (~4-7%).
  - normal.png : Linear OpenGL tangent-space normal map (+X right, +Y up, +Z out; neutral
                 (0.5, 0.5, 1.0)) derived via periodic np.roll central finite differences of
                 the physical heightfield (rake furrows + pass berms + multi-scale quartz grain).
  - orm.png    : Linear packed ORM:
                   R = Cavity / furrow ambient occlusion [0.62..1.0]
                   G = Physically matte silica sand roughness [0.87..0.96]
                   B = Normalized combined furrow + grain height [0.0..1.0] for 8-step POM

All periodic harmonics use strictly integer cycle counts over [0, 2*pi), all noise fields use
periodic 2D FFT spectral synthesis, and all micro-pebble/mineral stamps use circular FFT
convolution — guaranteeing exact toroidal seamless wrap with zero seam artifacts.

Usage:
  blender --background --python scripts/tools/blender/bake_raked_sand_pbr.py -- \
      --out UltraAssets/materials_v2/bunker_raked_silica --res 2048
"""

import argparse
import math
import os
import struct
import sys
import time
import zlib

import numpy as np

try:
    import bpy
except ImportError:
    bpy = None


def parse_args():
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []
    parser = argparse.ArgumentParser(description="Bake seamless groomed raked silica sand PBR set.")
    parser.add_argument(
        "--out",
        default="UltraAssets/materials_v2/bunker_raked_silica",
        help="Output directory for albedo.png, normal.png, orm.png",
    )
    parser.add_argument("--res", type=int, default=2048, help="Square texture resolution (default: 2048)")
    parser.add_argument("--patch-meters", type=float, default=2.0, help="Physical patch size in meters (default: 2.0)")
    parser.add_argument("--seed", type=int, default=20260417, help="Deterministic RNG seed")
    parser.add_argument("--passes", type=int, default=12, help="Number of tiled rake passes across patch (default: 12)")
    parser.add_argument("--tines-per-pass", type=int, default=4, help="Fine tine ridges per rake pass (default: 4)")
    return parser.parse_args(argv)


# ---------------------------------------------------------------------------
# Pure-Python Lossless 8-bit RGB PNG Writer (zero color-management distortion)
# ---------------------------------------------------------------------------
def _png_chunk(chunk_type: bytes, data: bytes) -> bytes:
    crc = zlib.crc32(chunk_type)
    crc = zlib.crc32(data, crc) & 0xFFFFFFFF
    return struct.pack(">I", len(data)) + chunk_type + data + struct.pack(">I", crc)


def write_rgb_png(filepath: str, rgb_u8: np.ndarray, mark_srgb: bool = False, compress_level: int = 6) -> None:
    """Write a clean 8-bit RGB PNG using vectorized PNG Sub filter (filter type 1).

    For linear data maps (normal.png, orm.png), mark_srgb=False omits sRGB/gAMA chunks so
    Godot and viewers treat the bytes strictly as linear raw channels without gamma shifts.
    For albedo.png, mark_srgb=True writes a standard sRGB chunk (perceptual intent 0).
    """
    assert rgb_u8.ndim == 3 and rgb_u8.shape[2] == 3 and rgb_u8.dtype == np.uint8
    h, w, _ = rgb_u8.shape

    # Vectorized PNG Sub filter (bpp = 3): Sub(x) = Raw(x) - Raw(x - 3) mod 256
    sub = np.empty_like(rgb_u8)
    sub[:, 0, :] = rgb_u8[:, 0, :]
    sub[:, 1:, :] = np.subtract(
        rgb_u8[:, 1:, :].astype(np.int16),
        rgb_u8[:, :-1, :].astype(np.int16),
    ) & 0xFF

    scanlines = np.empty((h, 1 + w * 3), dtype=np.uint8)
    scanlines[:, 0] = 1  # Filter type 1 = Sub
    scanlines[:, 1:] = sub.reshape(h, w * 3)

    compressed = zlib.compress(scanlines.tobytes(), level=compress_level)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)  # 8-bit, color_type=2 (RGB)
    chunks = [b"\x89PNG\r\n\x1a\n", _png_chunk(b"IHDR", ihdr)]
    if mark_srgb:
        chunks.append(_png_chunk(b"sRGB", b"\x00"))  # Rendering intent 0: Perceptual
    chunks.append(_png_chunk(b"IDAT", compressed))
    chunks.append(_png_chunk(b"IEND", b""))

    with open(filepath, "wb") as f:
        f.writelines(chunks)


# ---------------------------------------------------------------------------
# Periodic 2D FFT Noise, Gaussian Blur & Circular Stamp Convolution
# ---------------------------------------------------------------------------
def build_freq_grids(res: int):
    """Return integer frequency grids (ky, kx) and radial frequency r for rfft2."""
    ky = np.fft.fftfreq(res, d=1.0 / res).astype(np.float32)[:, None]  # [-res/2 .. res/2-1]
    kx = np.fft.rfftfreq(res, d=1.0 / res).astype(np.float32)[None, :]  # [0 .. res/2]
    kr = np.sqrt(kx * kx + ky * ky)
    return ky, kx, kr


def periodic_bandpass_noise(
    rng: np.random.Generator,
    res: int,
    kr: np.ndarray,
    f_min: float,
    f_max: float,
    beta: float = 1.5,
    kx: np.ndarray = None,
    ky: np.ndarray = None,
    aniso_u: float = 1.0,
    aniso_v: float = 1.0,
) -> np.ndarray:
    """Synthesize zero-mean unit-std strictly periodic 2D noise in [f_min, f_max] cycles/tile."""
    white = rng.standard_normal((res, res), dtype=np.float32)
    spec = np.fft.rfft2(white)

    if aniso_u != 1.0 or aniso_v != 1.0:
        eff_r = np.sqrt((kx * aniso_u) ** 2 + (ky * aniso_v) ** 2)
    else:
        eff_r = kr

    # Smooth cosine-tapered bandpass envelope to prevent spatial ringing
    low_edge = np.clip((eff_r - f_min * 0.65) / max(f_min * 0.55, 1e-4), 0.0, 1.0)
    low_pass = 0.5 - 0.5 * np.cos(np.pi * low_edge)
    high_edge = np.clip((f_max * 1.15 - eff_r) / max(f_max * 0.35, 1e-4), 0.0, 1.0)
    high_pass = 0.5 - 0.5 * np.cos(np.pi * high_edge)

    weight = (low_pass * high_pass) / np.power(np.maximum(eff_r, 0.75), beta)
    weight[0, 0] = 0.0  # Zero DC

    field = np.fft.irfft2(spec * weight, s=(res, res)).astype(np.float32)
    std = float(field.std())
    if std > 1e-8:
        field /= std
    return field


def periodic_gaussian_blur(field: np.ndarray, sigma_px: float, kr: np.ndarray, res: int) -> np.ndarray:
    """Exact circular Gaussian blur via 2D rfft2 (100% seamless across tile edges)."""
    # In cycles/tile frequency f, Gaussian transfer function is exp(-2 * pi^2 * sigma_uv^2 * f^2)
    sigma_uv = sigma_px / float(res)
    kernel_f = np.exp(-2.0 * (math.pi * sigma_uv) ** 2 * (kr * kr)).astype(np.float32)
    return np.fft.irfft2(np.fft.rfft2(field) * kernel_f, s=(res, res)).astype(np.float32)


def periodic_scatter_domes(
    rng: np.random.Generator,
    res: int,
    count: int,
    radius_px: float,
    kr: np.ndarray,
    amp_min: float = 0.45,
    amp_max: float = 1.0,
    weight_map: np.ndarray = None,
    sharpness: float = 1.6,
) -> np.ndarray:
    """Scatter `count` rounded periodic micro-pebbles/grains via exact circular FFT convolution."""
    impulses = np.zeros((res, res), dtype=np.float32)
    ys = rng.integers(0, res, size=count)
    xs = rng.integers(0, res, size=count)
    amps = rng.uniform(amp_min, amp_max, size=count).astype(np.float32)

    if weight_map is not None:
        # Modulate probability / height by local weight (e.g. slightly richer in furrow troughs)
        local_w = weight_map[ys, xs]
        keep = rng.random(count) < np.clip(local_w, 0.05, 1.0)
        ys = ys[keep]
        xs = xs[keep]
        amps = amps[keep]

    # Use maximum-like accumulation via np.maximum.at so overlapping impulses don't spike
    np.maximum.at(impulses, (ys, xs), amps)

    # Compact rounded dome kernel centered at (0, 0) with toroidal wrap for FFT convolution
    r_int = max(2, int(math.ceil(radius_px * 1.5)))
    kern = np.zeros((res, res), dtype=np.float32)
    dy_idx = np.arange(-r_int, r_int + 1)
    dx_idx = np.arange(-r_int, r_int + 1)
    gy, gx = np.meshgrid(dy_idx, dx_idx, indexing="ij")
    dist = np.sqrt(gx * gx + gy * gy) / max(radius_px, 0.5)
    dome = np.clip(1.0 - dist * dist, 0.0, 1.0) ** sharpness
    kern[gy % res, gx % res] = dome.astype(np.float32)

    conv = np.fft.irfft2(np.fft.rfft2(impulses) * np.fft.rfft2(kern), s=(res, res)).astype(np.float32)
    return np.clip(conv, 0.0, 1.35)


# ---------------------------------------------------------------------------
# Groomed Raked Silica Sand Generator
# ---------------------------------------------------------------------------
def generate_raked_sand_maps(res: int, patch_m: float, seed: int, n_passes: int, tines_per_pass: int):
    t0 = time.perf_counter()
    rng = np.random.default_rng(seed)

    ky, kx, kr = build_freq_grids(res)

    # Strictly periodic [0, 1) coordinates (endpoint=False so index res-1 wraps smoothly to 0)
    u = (np.arange(res, dtype=np.float64) / float(res))[None, :]  # (1, res), left -> right
    v = (np.arange(res, dtype=np.float64) / float(res))[:, None]  # (res, 1), top -> bottom
    two_pi = 2.0 * math.pi

    print(f"[RakedSand] Synthesizing {res}x{res} ({patch_m:.2f} m patch, {n_passes} passes x {tines_per_pass} tines)...")

    # -----------------------------------------------------------------------
    # 1. Soft Hand-Raked Periodic Micro-Warp (strictly integer harmonics)
    #    Grooves run horizontally along U; gentle periodic sin/cos micro-warp
    #    meanders the rake stroke naturally as it travels horizontally.
    # -----------------------------------------------------------------------
    warp_v = np.zeros((res, res), dtype=np.float64)
    # (ku, kv, amplitude_in_uv, phase)
    # 0.005 UV on a 2.0 m patch = 1.0 cm gentle hand-raked meander
    warp_terms = [
        (1,  0, 0.0048, 0.42),
        (2,  0, 0.0024, 2.18),
        (3,  0, 0.0010, 4.75),
        (4,  0, 0.0005, 1.05),
        (1,  1, 0.0022, 1.32),
        (2, -1, 0.0016, 3.88),
        (1,  2, 0.0014, 5.14),
        (3, -2, 0.0008, 0.92),
        (2,  2, 0.0006, 2.65),
        (0,  1, 0.0026, 1.72),
        (0,  2, 0.0015, 4.28),
        (0,  3, 0.0008, 0.61),
    ]
    for ku, kv, amp, ph in warp_terms:
        warp_v += amp * np.sin(two_pi * (ku * u + kv * v) + ph)

    # Very subtle organic slump jitter along ridge flanks (~1.4 mm max)
    slump_jitter = periodic_bandpass_noise(rng, res, kr, f_min=8.0, f_max=34.0, beta=1.4)
    warp_v += (0.00075 * slump_jitter).astype(np.float64)

    v_warped = v + warp_v

    # -----------------------------------------------------------------------
    # 2. Groomed Rake Pass & Fine Tine Furrow Geometry (physical meters)
    # -----------------------------------------------------------------------
    n_tines = n_passes * tines_per_pass
    phi_pass = two_pi * float(n_passes) * v_warped
    phi_tine = two_pi * float(n_tines) * v_warped

    # Asymmetric sculpted sand angle-of-repose cross-section (NOT a plain sine bar):
    # Rounded-triangular sand ridges (~30 deg repose flanks) + gently concave slumped U-troughs
    tine_asym = (
        0.55 * np.sin(two_pi * (u + 2.0 * v) + 0.7)
        + 0.45 * np.cos(two_pi * (2.0 * u - v) + 2.3)
    )
    # Primary crest/trough + 2nd harmonic (slightly crisper ridge peak / broader trough)
    # + 3rd harmonic (triangular repose flanks) + subtle organic flank lean
    tine_shape = (
        np.cos(phi_tine)
        + 0.11 * np.cos(2.0 * phi_tine)
        + 0.095 * np.cos(3.0 * phi_tine)
        + 0.045 * tine_asym * np.sin(2.0 * phi_tine)
    )
    # Normalize tine_shape cleanly to roughly [-0.5, +0.5]
    tine_shape = (tine_shape / 2.24).astype(np.float32)

    # Inter-pass ridge height & pressure variation (12 distinct passes, cyclic smooth blend)
    # Smoothly interpolate a deterministic 12-element per-pass table using raised-cosine edges
    # so pass 11 wraps seamlessly into pass 0 with zero seam or discontinuity.
    pass_coord = (float(n_passes) * v_warped) % float(n_passes)
    pass_idx = np.floor(pass_coord).astype(np.int32) % n_passes
    pass_next = (pass_idx + 1) % n_passes
    pass_frac = pass_coord - np.floor(pass_coord)
    # Hold steady across middle 70% of each pass, smooth raised-cosine blend over edge 30%
    blend_t = np.clip((pass_frac - 0.70) / 0.30, 0.0, 1.0)
    blend_w = (0.5 - 0.5 * np.cos(math.pi * blend_t)).astype(np.float32)

    pass_depth_tbl = np.array(
        [1.06, 0.92, 1.12, 0.95, 0.88, 1.09, 0.97, 1.14, 0.91, 1.04, 0.93, 1.01], dtype=np.float32
    )
    pass_elev_tbl = np.array(
        [0.45, -0.55, 0.65, -0.25, -0.60, 0.50, 0.15, -0.45, 0.55, -0.35, 0.25, -0.35], dtype=np.float32
    )
    if n_passes != len(pass_depth_tbl):
        pass_depth_tbl = rng.uniform(0.88, 1.14, size=n_passes).astype(np.float32)
        pass_elev_tbl = rng.uniform(-0.6, 0.6, size=n_passes).astype(np.float32)
        pass_elev_tbl -= pass_elev_tbl.mean()

    pass_depth_per = pass_depth_tbl[pass_idx] * (1.0 - blend_w) + pass_depth_tbl[pass_next] * blend_w
    pass_elev_per = pass_elev_tbl[pass_idx] * (1.0 - blend_w) + pass_elev_tbl[pass_next] * blend_w

    # Smooth along-stroke (U) modulation of per-pass height and hand pressure
    pass_elev_var = (
        0.72 * pass_elev_per
        + 0.22 * np.sin(two_pi * (u + 2.0 * v_warped) + 1.3).astype(np.float32)
        + 0.16 * np.sin(two_pi * (2.0 * u - 3.0 * v_warped) + 4.1).astype(np.float32)
    )

    # Per-pass & along-stroke rake pressure modulation (subtle hand pressure shifts along U)
    pressure_mod = pass_depth_per.copy()
    pressure_modes = [
        (1, 0, 0.065, 1.1),
        (2, 0, 0.048, 3.7),
        (1, 3, 0.050, 4.6),
        (2, -4, 0.042, 1.9),
        # Individual tine depth variation inside passes (periodic integer harmonics)
        (1, 7, 0.048, 0.3),
        (2, 11, 0.042, 2.2),
        (1, -17, 0.036, 4.4),
        (2, 19, 0.032, 1.4),
    ]
    for ku, kv, amp, ph in pressure_modes:
        pressure_mod += (amp * np.sin(two_pi * (ku * u + kv * v_warped) + ph)).astype(np.float32)

    # Soft medium sand-slumping pockets slightly soften groove depth locally
    slump_pockets = periodic_bandpass_noise(rng, res, kr, f_min=10.0, f_max=42.0, beta=1.35)
    pressure_mod *= np.clip(1.0 + 0.080 * slump_pockets, 0.74, 1.24)
    pressure_mod = np.clip(pressure_mod, 0.70, 1.28)

    # Distinct pass-overlap push-bead between adjacent 4-tine rake passes (12 cycles across V)
    # Centered on the pass boundary ridge (cos(phi_pass) == 1) with subtle adjacent pull-edge dip
    pass_edge_peak = (0.5 + 0.5 * np.cos(phi_pass)).astype(np.float32)
    pass_edge_berm = (pass_edge_peak ** 3.8) - 0.28 * (np.sin(phi_pass).astype(np.float32) * (pass_edge_peak ** 1.6))
    berm_var = np.clip(0.82 + 0.32 * pass_elev_var, 0.45, 1.35)

    # Physical furrow height (meters):
    # ~13.2 mm nominal tine furrow peak-to-trough, ~3.4 mm pass overlap berm, ~1.05 mm inter-pass drift
    h_tines_m = 0.0132 * tine_shape * pressure_mod
    h_pass_berm_m = 0.0034 * pass_edge_berm * berm_var
    h_pass_offset_m = 0.00105 * pass_elev_var
    h_rake_m = h_tines_m + h_pass_berm_m + h_pass_offset_m

    # Normalized local furrow factor [0=trough, 1=ridge crest] for albedo shading, AO, & gravity sorting
    furrow_01 = np.clip(0.5 + (h_tines_m + 0.52 * h_pass_berm_m) / 0.0148, 0.0, 1.0)

    # -----------------------------------------------------------------------
    # 3. Multi-Scale Wind-Drift, Slumping, Drag Marks & Sub-cm Quartz Grains
    # -----------------------------------------------------------------------
    # Gentle tile-friendly wind-drift undulation (subtle enough to avoid tiling blotches in POM)
    n_macro = periodic_bandpass_noise(rng, res, kr, f_min=1.0, f_max=5.5, beta=1.7)
    h_macro_m = 0.00095 * n_macro  # ~±2.2 mm gentle broad swell

    # Medium sand settling & grain-avalanche lumps (wavelengths 5 cm .. 25 cm)
    n_medium = periodic_bandpass_noise(rng, res, kr, f_min=7.0, f_max=36.0, beta=1.45)
    h_medium_m = 0.00072 * n_medium

    # Fine anisotropic tine-drag micro-striations stretched along U (rake pull direction)
    # Low ku (stretched along U), higher kv (fine striations across V)
    n_drag = periodic_bandpass_noise(
        rng, res, kr, f_min=24.0, f_max=190.0, beta=1.15, kx=kx, ky=ky, aniso_u=4.8, aniso_v=0.85
    )
    # Slightly stronger drag marks along trough bottoms and lower slopes
    h_drag_m = 0.00040 * n_drag * (1.18 - 0.35 * furrow_01)

    # Coarse silica grain clusters (wavelengths ~6 mm .. 22 mm)
    n_grain_coarse = periodic_bandpass_noise(rng, res, kr, f_min=85.0, f_max=280.0, beta=1.15)
    h_grain_coarse_m = 0.00034 * n_grain_coarse

    # Sub-centimeter individual quartz sand grain texture (wavelengths ~2.3 mm .. 7.5 mm)
    n_grain_fine = periodic_bandpass_noise(rng, res, kr, f_min=260.0, f_max=820.0, beta=0.72)
    # High-frequency crystalline grit (1.5 mm .. 3.0 mm)
    n_grain_micro = periodic_bandpass_noise(rng, res, kr, f_min=620.0, f_max=980.0, beta=0.32)

    # Periodic scattered micro-grains & quartz micro-pebbles (exact toroidal wrap)
    trough_bias = 1.15 - 0.55 * furrow_01  # Gravity settles slightly more pebbles in troughs
    # Dense tiny 1.3 mm crystalline sand grains
    grains_tiny = periodic_scatter_domes(rng, res, count=240000, radius_px=1.35, kr=kr, amp_min=0.35, amp_max=1.0, sharpness=1.55)
    # Medium 2.4 mm sub-angular quartz granules
    grains_med = periodic_scatter_domes(
        rng, res, count=32000, radius_px=2.35, kr=kr, amp_min=0.40, amp_max=1.0, weight_map=trough_bias, sharpness=1.45
    )
    # Sparse 3.8 mm rounded silica/feldspar micro-pebbles
    pebbles_small = periodic_scatter_domes(
        rng, res, count=2800, radius_px=3.8, kr=kr, amp_min=0.45, amp_max=1.0, weight_map=trough_bias * 0.9, sharpness=1.35
    )

    h_grain_m = (
        0.00031 * n_grain_fine
        + 0.00018 * n_grain_micro
        + 0.00040 * (grains_tiny - float(grains_tiny.mean()))
        + 0.00064 * grains_med
        + 0.00135 * pebbles_small
    )

    # Combined physical heightfield (meters)
    H_m = (h_rake_m + h_macro_m + h_medium_m + h_drag_m + h_grain_coarse_m + h_grain_m).astype(np.float32)

    # -----------------------------------------------------------------------
    # 4. OpenGL Tangent-Space Normal Map via Periodic np.roll Central Diffs
    #    +X = right (+col), +Y = up (-row), +Z = out of surface
    # -----------------------------------------------------------------------
    dx = patch_m / float(res)
    dy = patch_m / float(res)

    dh_dx = (np.roll(H_m, -1, axis=1) - np.roll(H_m, 1, axis=1)) / (2.0 * dx)
    # In top-down array H_m[row, col], row-1 is UP (+Y in OpenGL normal map):
    # np.roll(H_m, 1, axis=0) shifts row-1 into row, so (H[row-1] - H[row+1])/(2*dy) = dh/dy_up
    dh_dy_up = (np.roll(H_m, 1, axis=0) - np.roll(H_m, -1, axis=0)) / (2.0 * dy)

    nx = -dh_dx
    ny = -dh_dy_up
    nz = np.ones_like(H_m)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    nx *= inv_len
    ny *= inv_len
    nz *= inv_len

    normal_f = np.stack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5], axis=-1)
    normal_u8 = np.clip(np.rint(normal_f * 255.0), 0.0, 255.0).astype(np.uint8)

    # -----------------------------------------------------------------------
    # 5. ORM Map: R = Cavity/Furrow AO [0.62..1.0], G = Roughness [0.87..0.96],
    #             B = Normalized Height [0.0..1.0] for 8-step POM
    # -----------------------------------------------------------------------
    # Multi-scale periodic FFT horizon cavity occlusion
    blur_micro = periodic_gaussian_blur(H_m, sigma_px=2.5, kr=kr, res=res)
    blur_tine = periodic_gaussian_blur(H_m, sigma_px=15.0, kr=kr, res=res)
    blur_pass = periodic_gaussian_blur(H_m, sigma_px=44.0, kr=kr, res=res)

    # Positive cavity where local height sits below surrounding neighborhood
    cav_micro = np.clip((blur_micro - H_m) / 0.0012, 0.0, 1.0)
    cav_tine = np.clip((blur_tine - H_m) / 0.0082, 0.0, 1.0)
    cav_pass = np.clip((blur_pass - H_m) / 0.0110, 0.0, 1.0)

    # Combine physical furrow trough occlusion + multi-scale horizon cavity + grain crevice AO
    trough_depth = np.power(1.0 - furrow_01, 1.30)
    occ = 0.48 * trough_depth + 0.30 * cav_tine + 0.14 * cav_pass + 0.16 * cav_micro
    ao = np.clip(1.0 - 0.40 * occ, 0.62, 1.0).astype(np.float32)

    # Mineral speck masks (shared between albedo and roughness for physical coherence!)
    speck_bright_raw = periodic_scatter_domes(rng, res, count=65000, radius_px=1.25, kr=kr, amp_min=0.45, amp_max=1.0, sharpness=1.6)
    speck_buff_raw = periodic_scatter_domes(rng, res, count=72000, radius_px=1.45, kr=kr, amp_min=0.40, amp_max=1.0, sharpness=1.5)
    speck_dark_raw = periodic_scatter_domes(
        rng, res, count=14500, radius_px=1.20, kr=kr, amp_min=0.45, amp_max=1.0, weight_map=trough_bias, sharpness=1.7
    )

    speck_bright = np.clip(speck_bright_raw, 0.0, 1.0)
    speck_buff = np.clip(speck_buff_raw, 0.0, 1.0)
    speck_dark = np.clip(speck_dark_raw, 0.0, 1.0)

    # Physically matte silica sand roughness strictly in [0.87 .. 0.96]
    # Troughs have fluffier slumped loose sand (~0.94-0.96); ridge crests & crystalline quartz slightly lower (~0.87-0.90)
    roughness = (
        0.916
        + 0.026 * (1.0 - furrow_01)
        - 0.014 * furrow_01
        + 0.009 * np.clip(n_grain_coarse, -1.5, 1.5)
        + 0.008 * np.clip(n_grain_fine, -1.5, 1.5)
        - 0.022 * speck_bright
        - 0.014 * np.clip(pebbles_small, 0.0, 1.0)
        + 0.012 * speck_buff
        + 0.014 * speck_dark
    )
    roughness = np.clip(roughness, 0.87, 0.96).astype(np.float32)

    # Height for 8-step POM normalized cleanly to [0.0 .. 1.0] (1.0 = highest crest, 0.0 = deepest trough)
    h_lo = float(np.percentile(H_m, 0.12))
    h_hi = float(np.percentile(H_m, 99.88))
    height_01 = np.clip((H_m - h_lo) / max(h_hi - h_lo, 1e-6), 0.0, 1.0).astype(np.float32)

    orm_f = np.stack([ao, roughness, height_01], axis=-1)
    orm_u8 = np.clip(np.rint(orm_f * 255.0), 0.0, 255.0).astype(np.uint8)

    # -----------------------------------------------------------------------
    # 6. Albedo Map (sRGB): Warm Tour Champagne-Ivory Silica Sand (~0.78-0.88 avg)
    # -----------------------------------------------------------------------
    # Base warm champagne-ivory silica sand (sRGB): bright, clean, subtly warm (never orange/chalky)
    col_ivory = np.array([0.908, 0.875, 0.802], dtype=np.float32)
    col_champagne = np.array([0.862, 0.820, 0.735], dtype=np.float32)

    # Tile-friendly subtle mineral tone drift + medium clumping tone shift
    n_tone_macro = periodic_bandpass_noise(rng, res, kr, f_min=1.0, f_max=6.0, beta=1.6)
    n_tone_med = periodic_bandpass_noise(rng, res, kr, f_min=10.0, f_max=48.0, beta=1.35)
    tone_mix = np.clip(0.54 + 0.11 * n_tone_macro + 0.11 * n_tone_med + 0.10 * furrow_01, 0.0, 1.0)

    albedo = col_champagne[None, None, :] * (1.0 - tone_mix[:, :, None]) + col_ivory[None, None, :] * tone_mix[:, :, None]

    # Subtle recessed furrow trough darkening (~5.5% darker in troughs, slight warm bounce hue shift)
    trough_inv = 1.0 - furrow_01
    groove_mult_r = 1.0 - 0.052 * trough_inv
    groove_mult_g = 1.0 - 0.058 * trough_inv
    groove_mult_b = 1.0 - 0.070 * trough_inv
    albedo[:, :, 0] *= groove_mult_r
    albedo[:, :, 1] *= groove_mult_g
    albedo[:, :, 2] *= groove_mult_b

    # Subtle dry ridge-crown lightness + fine sand grain luminance variation
    grain_luma = (
        1.0
        + 0.015 * np.clip(n_grain_coarse, -2.0, 2.0)
        + 0.020 * np.clip(n_grain_fine, -2.2, 2.2)
        + 0.014 * np.clip(n_grain_micro, -2.0, 2.0)
        + 0.013 * (grains_tiny - float(grains_tiny.mean()))
        - 0.014 * cav_micro
    )
    albedo *= grain_luma[:, :, None]

    # Warm-vs-pale tint on scattered medium grains & micro-pebbles (aligned with 3D pebble bumps!)
    pebble_tone = periodic_bandpass_noise(rng, res, kr, f_min=60.0, f_max=220.0, beta=1.0)
    pebble_is_pale = np.clip(0.5 + 0.45 * pebble_tone, 0.0, 1.0)
    pebble_col = (
        np.array([0.798, 0.734, 0.628], dtype=np.float32)[None, None, :] * (1.0 - pebble_is_pale[:, :, None])
        + np.array([0.948, 0.926, 0.874], dtype=np.float32)[None, None, :] * pebble_is_pale[:, :, None]
    )
    pebble_mask = np.clip(pebbles_small * 0.84 + grains_med * 0.26, 0.0, 0.86)[:, :, None]
    albedo = albedo * (1.0 - pebble_mask) + pebble_col * pebble_mask

    # Scattered mineral specks: pale-cream crystalline quartz, warm-buff feldspar, sparse dark-quartz
    col_pale_quartz = np.array([0.958, 0.940, 0.892], dtype=np.float32)
    col_warm_buff = np.array([0.785, 0.714, 0.602], dtype=np.float32)
    col_dark_quartz = np.array([0.455, 0.422, 0.378], dtype=np.float32)

    m_pale = (speck_bright * 0.58)[:, :, None]
    m_buff = (speck_buff * 0.50)[:, :, None]
    m_dark = (speck_dark * 0.56)[:, :, None]

    albedo = albedo * (1.0 - m_pale) + col_pale_quartz[None, None, :] * m_pale
    albedo = albedo * (1.0 - m_buff) + col_warm_buff[None, None, :] * m_buff
    albedo = albedo * (1.0 - m_dark) + col_dark_quartz[None, None, :] * m_dark

    albedo = np.clip(albedo, 0.0, 1.0).astype(np.float32)
    albedo_u8 = np.clip(np.rint(albedo * 255.0), 0.0, 255.0).astype(np.uint8)

    elapsed = time.perf_counter() - t0
    print(f"[RakedSand] Synthesis complete in {elapsed:.2f}s.")
    return albedo_u8, normal_u8, orm_u8, H_m


# ---------------------------------------------------------------------------
# Quantitative Verification (Pixel Stats, Seam Continuity, Polarity, Blender Readback)
# ---------------------------------------------------------------------------
def verify_and_report(out_dir: str, maps: dict, H_m: np.ndarray, patch_m: float):
    print("\n=== Quantitative Verification ===")
    res = H_m.shape[0]
    for name, arr_u8 in maps.items():
        path = os.path.join(out_dir, f"{name}.png")
        size_bytes = os.path.getsize(path)
        arr_f = arr_u8.astype(np.float64) / 255.0
        mins = arr_f.min(axis=(0, 1))
        means = arr_f.mean(axis=(0, 1))
        maxs = arr_f.max(axis=(0, 1))
        overall_mean = float(arr_f.mean())

        # Seam wrap check: compare edge-wrap diff vs interior 1-px neighbor diff
        lr_seam = float(np.abs(arr_f[:, 0, :] - arr_f[:, -1, :]).mean())
        lr_interior = float(np.abs(arr_f[:, 1:, :] - arr_f[:, :-1, :]).mean())
        tb_seam = float(np.abs(arr_f[0, :, :] - arr_f[-1, :, :]).mean())
        tb_interior = float(np.abs(arr_f[1:, :, :] - arr_f[:-1, :, :]).mean())

        print(f"[{name}.png] {res}x{res} RGB | {size_bytes:,} bytes ({size_bytes / (1024*1024):.2f} MB)")
        print(
            f"  min  = ({mins[0]:.4f}, {mins[1]:.4f}, {mins[2]:.4f}) | "
            f"mean = ({means[0]:.4f}, {means[1]:.4f}, {means[2]:.4f}) [avg {overall_mean:.4f}] | "
            f"max  = ({maxs[0]:.4f}, {maxs[1]:.4f}, {maxs[2]:.4f})"
        )
        print(
            f"  seam LR diff = {lr_seam:.6f} (interior 1px = {lr_interior:.6f}, ratio = {lr_seam / max(lr_interior, 1e-9):.3f}) | "
            f"TB diff = {tb_seam:.6f} (interior 1px = {tb_interior:.6f}, ratio = {tb_seam / max(tb_interior, 1e-9):.3f})"
        )

        # Verify bit-exact readback inside Blender (zero gamma corruption check)
        if bpy is not None:
            im = bpy.data.images.load(os.path.abspath(path), check_existing=False)
            im.colorspace_settings.name = "Non-Color"
            w, h = im.size
            buf = np.empty(w * h * 4, dtype=np.float32)
            im.pixels.foreach_get(buf)
            # Blender stores images bottom-to-top -> flip vertically to match top-down PNG array
            loaded_rgb = np.flipud(buf.reshape(h, w, 4)[:, :, :3])
            max_err = float(np.abs(loaded_rgb - arr_f).max())
            bpy.data.images.remove(im)
            print(f"  Blender Non-Color readback max abs error = {max_err:.6f} ({'EXACT' if max_err < 0.002 else 'MISMATCH!'})")

    # Verify OpenGL normal polarity directly against H_m
    norm_f = (maps["normal"].astype(np.float64) / 255.0) * 2.0 - 1.0
    dx = patch_m / float(res)
    dh_dx = (np.roll(H_m, -1, axis=1) - np.roll(H_m, 1, axis=1)) / (2.0 * dx)
    dh_dy_up = (np.roll(H_m, 1, axis=0) - np.roll(H_m, -1, axis=0)) / (2.0 * dx)
    corr_x = float(np.corrcoef(norm_f[::2, ::2, 0].ravel(), dh_dx[::2, ::2].ravel())[0, 1])
    corr_y = float(np.corrcoef(norm_f[::2, ::2, 1].ravel(), dh_dy_up[::2, ::2].ravel())[0, 1])
    h_span_mm = float((H_m.max() - H_m.min()) * 1000.0)
    print(f"[Geometry] Heightfield total peak-to-trough = {h_span_mm:.2f} mm")
    print(f"[Normal Polarity] corr(nx, dh/dx) = {corr_x:.4f}, corr(ny, dh/dy_up) = {corr_y:.4f} (expected ~ -1.0 for OpenGL +X right, +Y up)")


def main():
    args = parse_args()
    out_dir = os.path.abspath(args.out)
    os.makedirs(out_dir, exist_ok=True)

    albedo_u8, normal_u8, orm_u8, H_m = generate_raked_sand_maps(
        res=args.res,
        patch_m=args.patch_meters,
        seed=args.seed,
        n_passes=args.passes,
        tines_per_pass=args.tines_per_pass,
    )

    t_save = time.perf_counter()
    write_rgb_png(os.path.join(out_dir, "albedo.png"), albedo_u8, mark_srgb=True)
    write_rgb_png(os.path.join(out_dir, "normal.png"), normal_u8, mark_srgb=False)
    write_rgb_png(os.path.join(out_dir, "orm.png"), orm_u8, mark_srgb=False)
    print(f"[RakedSand] Wrote 3 PNGs to {out_dir} in {time.perf_counter() - t_save:.2f}s.")

    verify_and_report(
        out_dir,
        {"albedo": albedo_u8, "normal": normal_u8, "orm": orm_u8},
        H_m,
        args.patch_meters,
    )


if __name__ == "__main__":
    main()
