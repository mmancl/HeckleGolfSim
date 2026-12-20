#!/usr/bin/env python3
"""Photographic botanical texture pipeline for Ultra-only tree foliage.

Builds crisp 1024x1024 mipmapped RGBA branchlets, vein-detailed tangent-space
normal maps, and waxy-leaf/matte-twig roughness maps strictly inside
Courses/Environments/ultra/:
  - branchlet_oak_ultra.png (+ _normal_ultra, _roughness_ultra)
  - branchlet_birch_ultra.png (+ _normal_ultra, _roughness_ultra)
  - branchlet_maple_ultra.png (+ _normal_ultra, _roughness_ultra)
  - pine_bough_normal_ultra.png & pine_bough_roughness_ultra.png

Also writes/updates Godot 4 .import files with mipmaps/generate=true and BPTC/VRAM
compression while preserving existing UIDs.
Requires: numpy, Pillow
"""
import os
import numpy as np
from PIL import Image, ImageFilter

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ULTRA_DIR = os.path.join(REPO, "Courses", "Environments", "ultra")
SOURCES_DIR = os.path.join(REPO, "scripts", "tools", "foliage_sources")
TARGET_SIZE = 1024


def to_u8(a):
    return np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)


def normal_from_height(h, strength):
    """OpenGL tangent-space normal map (+Y up) from a height field in [0, 1]."""
    dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 0.5 * strength
    nz = np.ones_like(h)
    ln = np.sqrt(dx * dx + dy * dy + nz * nz)
    n = np.stack([-dx / ln, dy / ln, nz / ln], axis=-1)
    return Image.fromarray(to_u8(n * 0.5 + 0.5), "RGB")


def write_ultra_import(filename, is_normal=False):
    path = os.path.join(ULTRA_DIR, filename)
    imp_path = path + ".import"
    normal_flag = 1 if is_normal else 0
    src = "res://Courses/Environments/ultra/" + filename
    uid_line = ""
    if os.path.exists(imp_path):
        with open(imp_path, "r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                if line.startswith("uid="):
                    uid_line = line.strip() + "\n"
                    break
    content = (
        "[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n"
        + uid_line
        + "\n[deps]\n\nsource_file=\"%s\"\n\n[params]\n\n"
        "compress/mode=2\ncompress/high_quality=false\ncompress/lossy_quality=0.8\n"
        "compress/uastc_level=0\ncompress/rdo_quality_loss=0.0\ncompress/hdr_compression=1\n"
        "compress/normal_map=%d\ncompress/channel_pack=0\nmipmaps/generate=true\nmipmaps/limit=-1\n"
        "roughness/mode=0\nroughness/src_normal=\"\"\n"
        "process/channel_remap/red=0\nprocess/channel_remap/green=1\n"
        "process/channel_remap/blue=2\nprocess/channel_remap/alpha=3\n"
        "process/fix_alpha_border=true\nprocess/premult_alpha=false\n"
        "process/normal_map_invert_y=false\nprocess/hdr_as_srgb=false\n"
        "process/hdr_clamp_exposure=false\nprocess/size_limit=0\ndetect_3d/compress_to=0\n"
    ) % (src, normal_flag)
    with open(imp_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(content)


def dilate_rgb_into_transparent(rgb_u8, valid_mask, passes=24):
    """Multi-pass RGB color bleed into transparent pixels so mipmaps never bleed white halos."""
    filled = rgb_u8.astype(np.float32).copy()
    mask = valid_mask.copy()
    for _ in range(passes):
        for dy, dx in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
            shifted_m = np.roll(np.roll(mask, dy, axis=0), dx, axis=1)
            shifted_c = np.roll(np.roll(filled, dy, axis=0), dx, axis=1)
            need = (~mask) & shifted_m
            filled[need] = shifted_c[need]
            mask |= need
    return np.clip(filled, 0, 255).astype(np.uint8)


def process_white_bg_botanical_specimen(
    src_filename,
    dst_stem,
    rgb_mul=(0.96, 0.99, 0.93),
    normal_strength=1.85,
    base_leaf_roughness=0.62,
):
    """Keys a pure-white-background botanical sprig photograph into a halo-free 1024x1024 RGBA branchlet + PBR maps."""
    src_path = os.path.join(SOURCES_DIR, src_filename)
    if not os.path.exists(src_path):
        raise FileNotFoundError(f"Missing botanical specimen: {src_path}")

    img = Image.open(src_path).convert("RGB")
    if img.size != (TARGET_SIZE, TARGET_SIZE):
        img = img.resize((TARGET_SIZE, TARGET_SIZE), Image.Resampling.LANCZOS)

    rgb = np.asarray(img, dtype=np.float32) / 255.0

    # Perceptual foreground matte from distance-to-white + chroma saturation
    c_max = rgb.max(axis=2)
    c_min = rgb.min(axis=2)
    sat = c_max - c_min
    white_dist = np.sqrt(
        (1.0 - rgb[:, :, 0]) ** 2
        + (1.0 - rgb[:, :, 1]) ** 2
        + (1.0 - rgb[:, :, 2]) ** 2
    )
    # Combining chroma + distance from white cleanly separates bright sunlit yellow-green tips & pale twigs
    fg_score = np.maximum(white_dist, sat * 1.45)
    alpha = np.clip((fg_score - 0.085) / (0.23 - 0.085), 0.0, 1.0)
    # Crisp up solid interior while preserving smooth 1-2px anti-aliased silhouettes
    alpha = np.where(alpha > 0.78, 1.0, alpha)
    alpha = np.where(alpha < 0.04, 0.0, alpha)

    # Un-premultiply edge pixels against pure white background to eliminate pale fringes completely
    safe_a = np.maximum(alpha, 0.12)[:, :, None]
    dehalo_rgb = np.where(
        (alpha[:, :, None] > 0.04) & (alpha[:, :, None] < 0.99),
        np.clip((rgb - (1.0 - alpha[:, :, None]) * 1.0) / safe_a, 0.0, 1.0),
        rgb,
    )

    # Shift sprig down if needed so stem base meets bottom edge (v = 1.0) cleanly
    ys_opaque = np.where(alpha > 0.5)[0]
    if ys_opaque.size > 0:
        shift_down = (TARGET_SIZE - 1) - int(ys_opaque.max())
        if shift_down > 0:
            shifted_rgb = np.ones_like(dehalo_rgb)
            shifted_a = np.zeros_like(alpha)
            shifted_rgb[shift_down:, :, :] = dehalo_rgb[:-shift_down, :, :]
            shifted_a[shift_down:, :] = alpha[:-shift_down, :]
            dehalo_rgb = shifted_rgb
            alpha = shifted_a

    # Preserve authentic photographic chlorophyll & subtle sunlit leaf contrast
    luma_raw = dehalo_rgb[:, :, 0] * 0.25 + dehalo_rgb[:, :, 1] * 0.62 + dehalo_rgb[:, :, 2] * 0.13
    contrast_gain = np.clip(0.96 + (luma_raw - 0.40) * 0.18, 0.84, 1.12)[:, :, None]
    rgb_cal = np.clip(
        dehalo_rgb * np.array(rgb_mul, dtype=np.float32)[None, None, :] * contrast_gain,
        0.0,
        1.0,
    )
    rgb_u8 = to_u8(rgb_cal)
    alpha_u8 = to_u8(alpha)

    # Dilate true interior leaf/twig RGB outwards into transparent regions (prevents mipmap white bleed)
    valid_mask = alpha > 0.65
    filled_rgb = dilate_rgb_into_transparent(rgb_u8, valid_mask, passes=24)
    albedo_out = Image.fromarray(np.dstack([filled_rgb, alpha_u8]), mode="RGBA")

    # Multi-scale botanical normal map: combines crisp leaf midrib/vein detail + gentle leaf cupping
    luma_cal = (
        filled_rgb[:, :, 0].astype(np.float32) * 0.25
        + filled_rgb[:, :, 1].astype(np.float32) * 0.62
        + filled_rgb[:, :, 2].astype(np.float32) * 0.13
    ) / 255.0
    sil_f = alpha_u8.astype(np.float32) / 255.0

    # Broad leaf cupping from blurred silhouette + luma
    cup_raw = np.clip((luma_cal * 0.55 + sil_f * 0.45) * np.clip(sil_f * 1.35, 0.0, 1.0), 0.0, 1.0)
    cup_smooth = (
        np.asarray(
            Image.fromarray(to_u8(cup_raw), "L").filter(ImageFilter.GaussianBlur(2.2)),
            dtype=np.float32,
        )
        / 255.0
    )
    # Crisp vein micro-relief (high-pass around 1.0px Gaussian)
    luma_fine = (
        np.asarray(
            Image.fromarray(to_u8(luma_cal), "L").filter(ImageFilter.GaussianBlur(0.7)),
            dtype=np.float32,
        )
        / 255.0
    )
    luma_broad = (
        np.asarray(
            Image.fromarray(to_u8(luma_cal), "L").filter(ImageFilter.GaussianBlur(3.2)),
            dtype=np.float32,
        )
        / 255.0
    )
    vein_detail = (luma_fine - luma_broad) * sil_f
    h_combined = np.clip(cup_smooth * 0.72 + (0.5 + vein_detail * 2.4) * 0.28, 0.0, 1.0)
    normal_out = normal_from_height(h_combined, normal_strength)

    # PBR Roughness map: waxy cuticle on leaf blades (~0.56-0.70), matte bark on woody twigs (~0.90-0.94)
    rf = filled_rgb.astype(np.float32) / 255.0
    leaf_green = np.clip((rf[:, :, 1] - rf[:, :, 0] * 0.80) * 5.0, 0.0, 1.0)
    twig_mask = 1.0 - leaf_green
    # Veins are slightly rougher than glossy cuticle panels
    vein_rough_bump = np.clip(-vein_detail * 1.6, 0.0, 0.10)
    rgh = (
        (base_leaf_roughness + 0.06 - np.clip(luma_cal - 0.28, 0.0, 0.42) * 0.22 + vein_rough_bump)
        * (1.0 - twig_mask)
        + 0.92 * twig_mask
    )
    rgh_blur = (
        np.asarray(
            Image.fromarray(to_u8(np.clip(rgh, 0.52, 0.94)), "L").filter(ImageFilter.GaussianBlur(0.6)),
            dtype=np.float32,
        )
        / 255.0
    )
    rough_out = Image.fromarray(to_u8(np.clip(rgh_blur, 0.52, 0.94)), "L")

    os.makedirs(ULTRA_DIR, exist_ok=True)
    albedo_name = dst_stem + ".png"
    normal_name = dst_stem.replace("_ultra", "_normal_ultra") + ".png"
    rough_name = dst_stem.replace("_ultra", "_roughness_ultra") + ".png"

    albedo_out.save(os.path.join(ULTRA_DIR, albedo_name), optimize=True)
    normal_out.save(os.path.join(ULTRA_DIR, normal_name), optimize=True)
    rough_out.save(os.path.join(ULTRA_DIR, rough_name), optimize=True)

    write_ultra_import(albedo_name, is_normal=False)
    write_ultra_import(normal_name, is_normal=True)
    write_ultra_import(rough_name, is_normal=False)

    op_pct = (alpha_u8 > 128).mean() * 100.0
    semi_pct = ((alpha_u8 > 10) & (alpha_u8 <= 128)).mean() * 100.0
    print(f"Generated {albedo_name} ({TARGET_SIZE}x{TARGET_SIZE}): opaque={op_pct:.1f}%, semi={semi_pct:.1f}%")


def generate_pine_maps_from_albedo():
    """Derives crisp needle-ridge normal & roughness maps from pine_bough_albedo_ultra.png."""
    src_path = os.path.join(ULTRA_DIR, "pine_bough_albedo_ultra.png")
    if not os.path.exists(src_path):
        print("WARNING: pine_bough_albedo_ultra.png missing, skipping pine maps")
        return
    img = Image.open(src_path).convert("RGBA")
    arr = np.asarray(img, dtype=np.float32) / 255.0
    rgb = arr[:, :, :3]
    alpha = arr[:, :, 3]
    luma = rgb[:, :, 0] * 0.25 + rgb[:, :, 1] * 0.62 + rgb[:, :, 2] * 0.13
    h = np.clip((luma * 0.72 + alpha * 0.28) * alpha, 0.0, 1.0)
    h_smooth = (
        np.asarray(
            Image.fromarray(to_u8(h), "L").filter(ImageFilter.GaussianBlur(1.0)),
            dtype=np.float32,
        )
        / 255.0
    )
    normal_out = normal_from_height(h_smooth, 1.65)

    # Matte needles (~0.76-0.86), woody brown twigs (~0.94)
    green_dom = np.clip((rgb[:, :, 1] - rgb[:, :, 0] * 0.88) * 5.0, 0.0, 1.0)
    rgh = 0.94 - green_dom * 0.12 - np.clip(luma - 0.3, 0.0, 0.4) * 0.08
    rough_out = Image.fromarray(to_u8(np.clip(rgh, 0.74, 0.95)), "L")

    normal_out.save(os.path.join(ULTRA_DIR, "pine_bough_normal_ultra.png"), optimize=True)
    rough_out.save(os.path.join(ULTRA_DIR, "pine_bough_roughness_ultra.png"), optimize=True)
    write_ultra_import("pine_bough_normal_ultra.png", is_normal=True)
    write_ultra_import("pine_bough_roughness_ultra.png", is_normal=False)
    write_ultra_import("pine_bough_albedo_ultra.png", is_normal=False)
    print(f"Generated pine_bough normal/roughness @ {img.size[0]}x{img.size[1]}")


if __name__ == "__main__":
    process_white_bg_botanical_specimen(
        src_filename="branchlet_oak_src.jpg",
        dst_stem="branchlet_oak_ultra",
        rgb_mul=(0.95, 0.98, 0.91),
        normal_strength=1.90,
        base_leaf_roughness=0.60,
    )
    process_white_bg_botanical_specimen(
        src_filename="branchlet_birch_src.jpg",
        dst_stem="branchlet_birch_ultra",
        rgb_mul=(0.96, 1.00, 0.92),
        normal_strength=1.75,
        base_leaf_roughness=0.58,
    )
    process_white_bg_botanical_specimen(
        src_filename="branchlet_maple_src.jpg",
        dst_stem="branchlet_maple_ultra",
        rgb_mul=(0.96, 0.99, 0.92),
        normal_strength=1.90,
        base_leaf_roughness=0.60,
    )
    generate_pine_maps_from_albedo()
