#!/usr/bin/env python3
"""Generates compact, seamless packed RGBA8 noise & derivative LUT textures
used by Heckle Golf Sim's Ultra shaders (Phase 2 Change 2.1).

Replaces 20-40+ per-pixel analytic gnoise() / finite-difference calls with
1-tap cached GPU texture lookups. All textures are synthesized from scratch
(GPLv2-safe, deterministic seeds, exact wrap periodicity).

Outputs under Courses/Environments/ultra/luts/:
  - noise_macro_lut.png  (512x512 RGBA8): R=macro_fbm, G=mid_fbm, B=dR/dx, A=dR/dz
  - noise_detail_lut.png (512x512 RGBA8): R=clump_fbm, G=micro_grain, B=dR/dx, A=dR/dz
  - hex_noise_lut.png    (256x256 RGBA8): R=warp_a, G=warp_b, B=cellular_ridge, A=micro_hash

Note: Alpha channel is clamped to [1, 254] so Godot's process/fix_alpha_border=true
never alters RGB values at troughs while keeping audit_texture_imports.ps1 green.

Usage:
  python scripts/tools/generate_ultra_noise_luts.py
Requires: numpy, Pillow
"""
import os
import numpy as np
from PIL import Image

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO, "Courses", "Environments", "ultra", "luts")


def periodic_band_noise(size: int, f_min: float, f_max: float, beta: float, seed: int) -> np.ndarray:
    """Seamless band-limited 1/f^beta noise normalized to [0, 1] with balanced contrast."""
    rng = np.random.default_rng(seed)
    white = rng.standard_normal((size, size)).astype(np.float64)
    # Use integer cycle frequencies so FFT output tiles with exact C-infinity continuity
    fy = np.fft.fftfreq(size)[:, None] * size
    fx = np.fft.fftfreq(size)[None, :] * size
    freq = np.sqrt(fx * fx + fy * fy)

    mask = (freq >= f_min) & (freq <= f_max)
    # Soft cosine roll-off at upper cutoff to avoid ringing
    t_hi = np.clip((freq - (f_max * 0.72)) / max(f_max * 0.28, 1e-6), 0.0, 1.0)
    t_lo = np.clip(((f_min * 1.35) - freq) / max(f_min * 0.35, 1e-6), 0.0, 1.0)
    roll = np.where(mask, (0.5 + 0.5 * np.cos(np.pi * t_hi)) * (0.5 + 0.5 * np.cos(np.pi * t_lo)), 0.0)

    denom = np.maximum(freq, 1.0) ** beta
    spec = np.fft.fft2(white) * (roll / denom)
    spec[0, 0] = 0.0
    n = np.real(np.fft.ifft2(spec))
    # Map +/- 2.6 sigma to [0, 1] for rich uniform histogram
    std = float(np.std(n))
    n = np.clip(0.5 + n / max(std * 4.8, 1e-8), 0.0, 1.0)
    return n.astype(np.float32)


def periodic_worley_ridge(size: int, num_pts: int, seed: int) -> np.ndarray:
    """Seamless cellular F2-F1 ridge noise in [0, 1] (0 = crevice, 1 = dome)."""
    rng = np.random.default_rng(seed)
    pts = rng.random((num_pts, 2), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / float(size)

    f1 = np.full((size, size), 1e9, dtype=np.float32)
    f2 = np.full((size, size), 1e9, dtype=np.float32)
    for px, py in pts:
        dx = np.abs(xx - px)
        dx = np.minimum(dx, 1.0 - dx)
        dy = np.abs(yy - py)
        dy = np.minimum(dy, 1.0 - dy)
        d = np.sqrt(dx * dx + dy * dy)
        swap = d < f1
        f2 = np.where(swap, f1, np.minimum(f2, d))
        f1 = np.where(swap, d, f1)

    ridge = f2 - f1
    ridge = np.clip(ridge / max(float(np.percentile(ridge, 98)), 1e-5), 0.0, 1.0)
    return ridge.astype(np.float32)


def periodic_gradient_pair(field: np.ndarray, gain: float) -> tuple[np.ndarray, np.ndarray]:
    """Central-difference tileable derivatives encoded around 0.5 in [0, 1]."""
    gx = (np.roll(field, -1, axis=1) - np.roll(field, 1, axis=1)) * 0.5 * gain
    gz = (np.roll(field, -1, axis=0) - np.roll(field, 1, axis=0)) * 0.5 * gain
    return np.clip(0.5 + gx, 0.0, 1.0), np.clip(0.5 + gz, 0.0, 1.0)


def pack_rgba8(r: np.ndarray, g: np.ndarray, b: np.ndarray, a: np.ndarray) -> Image.Image:
    out = np.empty((r.shape[0], r.shape[1], 4), dtype=np.uint8)
    out[..., 0] = np.clip(r * 255.0 + 0.5, 0, 255).astype(np.uint8)
    out[..., 1] = np.clip(g * 255.0 + 0.5, 0, 255).astype(np.uint8)
    out[..., 2] = np.clip(b * 255.0 + 0.5, 0, 255).astype(np.uint8)
    # Clamp alpha to [1, 254] so Godot fix_alpha_border never modifies RGB
    out[..., 3] = np.clip(a * 255.0 + 0.5, 1, 254).astype(np.uint8)
    return Image.fromarray(out, mode="RGBA")


def write_lut_and_import(img: Image.Image, filename: str) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, filename)
    img.save(path, optimize=True)
    res_src = "res://Courses/Environments/ultra/luts/" + filename
    imp = (
        "[remap]\n\n"
        "importer=\"texture\"\n"
        "type=\"CompressedTexture2D\"\n\n"
        "[deps]\n\n"
        f"source_file=\"{res_src}\"\n\n"
        "[params]\n\n"
        "compress/mode=2\n"
        "compress/high_quality=false\n"
        "compress/lossy_quality=0.8\n"
        "compress/uastc_level=0\n"
        "compress/rdo_quality_loss=0.0\n"
        "compress/hdr_compression=1\n"
        "compress/normal_map=0\n"
        "compress/channel_pack=0\n"
        "mipmaps/generate=true\n"
        "mipmaps/limit=-1\n"
        "roughness/mode=0\n"
        "roughness/src_normal=\"\"\n"
        "process/channel_remap/red=0\n"
        "process/channel_remap/green=1\n"
        "process/channel_remap/blue=2\n"
        "process/channel_remap/alpha=3\n"
        "process/fix_alpha_border=true\n"
        "process/premult_alpha=false\n"
        "process/normal_map_invert_y=false\n"
        "process/hdr_as_srgb=false\n"
        "process/hdr_clamp_exposure=false\n"
        "process/size_limit=0\n"
        "detect_3d/compress_to=0\n"
    )
    with open(path + ".import", "w", encoding="utf-8", newline="\n") as f:
        f.write(imp)
    kb = os.path.getsize(path) / 1024.0
    print(f"Wrote {filename} ({img.size[0]}x{img.size[1]}, {kb:.1f} KB) + .import")


def main() -> None:
    # 1. Macro noise + smooth gradient LUT (512x512)
    macro_r = periodic_band_noise(512, 2.0, 22.0, 1.35, seed=2101)
    macro_g = periodic_band_noise(512, 6.0, 48.0, 1.25, seed=2102)
    m_gx, m_gz = periodic_gradient_pair(macro_r, gain=18.0)
    write_lut_and_import(pack_rgba8(macro_r, macro_g, m_gx, m_gz), "noise_macro_lut.png")

    # 2. Detail clump / micro-grain + gradient LUT (512x512)
    det_r = periodic_band_noise(512, 10.0, 96.0, 1.15, seed=2201)
    det_g = periodic_band_noise(512, 28.0, 220.0, 0.85, seed=2202)
    d_gx, d_gz = periodic_gradient_pair(det_r, gain=6.5)
    write_lut_and_import(pack_rgba8(det_r, det_g, d_gx, d_gz), "noise_detail_lut.png")

    # 3. Hex stochastic warp + cellular ridge + micro sparkle hash LUT (256x256)
    hex_r = periodic_band_noise(256, 2.0, 14.0, 1.30, seed=2301)
    hex_g = periodic_band_noise(256, 2.0, 14.0, 1.30, seed=2302)
    hex_b = periodic_worley_ridge(256, num_pts=96, seed=2303)
    rng = np.random.default_rng(2304)
    hex_a = rng.random((256, 256), dtype=np.float32)
    write_lut_and_import(pack_rgba8(hex_r, hex_g, hex_b, hex_a), "hex_noise_lut.png")


if __name__ == "__main__":
    main()
