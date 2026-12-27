#!/usr/bin/env python3
"""Downloads genuine CC0 1.0 (Public Domain, GPLv2-safe) botanical textures and
photo-scanned 3D glTF understory/desert-tree/prop models for Phase 3 of
`ultra_photoreal_pack.pck`.

Sources:
  - ambientCG CC0 1.0 (2K PNG):
      * Barks: Bark014 (fir/pine), Bark012 (oak), Bark006 (dark conifer), Bark007 (birch/light)
      * Foliage/Leaf Atlases: LeafSet016 (oak spring), LeafSet024 (birch/aspen), LeafSet014 (broadleaf)
  - Poly Haven CC0 1.0 (1K glTF, game-ready compact sizes):
      * quiver_tree_01, quiver_tree_02, shrub_01..04, fern_02, wild_rooibos_bush,
        dead_tree_trunk, tree_stump_01, pine_roots, rock_moss_set_01, namaqualand_boulder_02,
        pachira_aquatica_01

Also builds high-resolution upgraded RGBA conifer bough & broadleaf branchlet atlases
(replacing legacy 156x410 / 190x296 cutouts) saved into UltraAssets/trees/textures/.

Usage:
  python scripts/tools/fetch_cc0_botanical_pack.py
Requires: numpy, Pillow
"""
import io
import json
import os
import sys
import time
import urllib.request
import zipfile
from typing import Dict, List

import numpy as np
from PIL import Image, ImageDraw

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_ROOT = os.path.join(REPO, "UltraAssets", "trees")
TEX_DIR = os.path.join(OUT_ROOT, "textures")
SCAN_DIR = os.path.join(OUT_ROOT, "cc0_scanned")
CACHE_DIR = os.path.join(REPO, "UltraAssets", "_raw_cache", "botanical")

UA = {"User-Agent": "HeckleGolfSim-Phase3Packer/1.0"}

AMBIENTCG_BARKS = {
    "bark_fir_pine": ("Bark014", "1K-PNG"),
    "bark_oak": ("Bark012", "1K-PNG"),
    "bark_conifer_dark": ("Bark006", "1K-PNG"),
    "bark_birch_light": ("Bark007", "1K-PNG"),
}

AMBIENTCG_LEAVES = {
    "leaf_oak_atlas": ("LeafSet016", "1K-PNG"),
    "leaf_birch_atlas": ("LeafSet024", "1K-PNG"),
    "leaf_broadleaf_atlas": ("LeafSet014", "1K-PNG"),
}

# Compact real photo-scanned CC0 Poly Haven glTF 1K models (game-ready triangles & sizes)
POLYHAVEN_MODELS = [
    ("quiver_tree_01", "desert_canyon"),
    ("quiver_tree_02", "desert_canyon"),
    ("shrub_01", "temperate_parkland"),
    ("shrub_02", "pnw_alpine"),
    ("shrub_03", "coastal_links"),
    ("shrub_04", "coastal_links"),
    ("fern_02", "pnw_alpine"),
    ("wild_rooibos_bush", "desert_canyon"),
    ("pachira_aquatica_01", "southeast_subtropical"),
    ("dead_tree_trunk", "pnw_alpine"),
    ("tree_stump_01", "pnw_alpine"),
    ("rock_moss_set_01", "pnw_alpine"),
    ("namaqualand_boulder_02", "desert_canyon"),
]


def http_get(url: str, timeout: int = 60) -> bytes:
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read()


def download_cached(url: str, cache_name: str) -> str:
    os.makedirs(CACHE_DIR, exist_ok=True)
    path = os.path.join(CACHE_DIR, cache_name)
    if os.path.exists(path) and os.path.getsize(path) > 1024:
        return path
    print(f"  [DL] {cache_name} ...")
    data = http_get(url, timeout=120)
    with open(path, "wb") as f:
        f.write(data)
    return path


def fetch_ambientcg_set(slot: str, asset_id: str, attr: str, is_leaf_atlas: bool) -> Dict:
    out_d = os.path.join(TEX_DIR, slot)
    os.makedirs(out_d, exist_ok=True)
    albedo_p = os.path.join(out_d, "albedo.png")
    normal_p = os.path.join(out_d, "normal.png")
    rough_p = os.path.join(out_d, "roughness.png")
    if os.path.exists(albedo_p) and os.path.exists(normal_p) and os.path.exists(rough_p):
        return {
            "id": slot, "source": f"ambientcg:{asset_id}", "license": "CC0-1.0",
            "url": f"https://ambientcg.com/view?id={asset_id}",
            "albedo": f"res://UltraAssets/trees/textures/{slot}/albedo.png",
            "normal": f"res://UltraAssets/trees/textures/{slot}/normal.png",
            "roughness": f"res://UltraAssets/trees/textures/{slot}/roughness.png",
        }

    meta_raw = http_get(f"https://ambientcg.com/api/v2/full_json?id={asset_id}&include=downloadData")
    meta = json.loads(meta_raw)
    dl_list = meta["foundAssets"][0]["downloadFolders"]["default"]["downloadFiletypeCategories"]["zip"]["downloads"]
    dl_url = None
    for x in dl_list:
        if x.get("attribute") == attr:
            dl_url = x.get("downloadLink")
            break
    if not dl_url:
        raise RuntimeError(f"No {attr} download found for {asset_id}")

    zip_path = download_cached(dl_url, f"{asset_id}_{attr}.zip")
    with zipfile.ZipFile(zip_path, "r") as zf:
        names = zf.namelist()
        def find_part(*keys):
            for n in names:
                nl = n.lower()
                if nl.endswith(".png") and all(k in nl for k in keys):
                    return n
            return None

        col_n = find_part("_color.")
        nrm_n = find_part("_normalgl.")
        rgh_n = find_part("_roughness.")
        opa_n = find_part("_opacity.")

        if col_n:
            img = Image.open(io.BytesIO(zf.read(col_n)))
            if is_leaf_atlas and opa_n:
                rgb = img.convert("RGB")
                op = Image.open(io.BytesIO(zf.read(opa_n))).convert("L")
                if op.size != rgb.size:
                    op = op.resize(rgb.size, Image.BILINEAR)
                # Edge-bleed RGB into transparent background to kill white mipmap halos
                rgba = np.dstack([np.array(rgb), np.array(op)])
                mask = rgba[:, :, 3] > 20
                if np.any(mask):
                    mean_rgb = rgba[:, :, :3][mask].mean(axis=0).astype(np.uint8)
                    rgba[~mask, :3] = mean_rgb
                Image.fromarray(rgba, mode="RGBA").save(albedo_p, optimize=False)
            else:
                img.convert("RGB").save(albedo_p, optimize=False)
        if nrm_n:
            Image.open(io.BytesIO(zf.read(nrm_n))).convert("RGB").save(normal_p, optimize=False)
        if rgh_n:
            Image.open(io.BytesIO(zf.read(rgh_n))).convert("L").save(rough_p, optimize=False)

    print(f"  [OK] ambientCG {slot} <- {asset_id} ({attr})")
    return {
        "id": slot, "source": f"ambientcg:{asset_id}", "license": "CC0-1.0",
        "url": f"https://ambientcg.com/view?id={asset_id}",
        "albedo": f"res://UltraAssets/trees/textures/{slot}/albedo.png",
        "normal": f"res://UltraAssets/trees/textures/{slot}/normal.png",
        "roughness": f"res://UltraAssets/trees/textures/{slot}/roughness.png",
    }


def fetch_polyhaven_gltf(asset_id: str, primary_biome: str) -> Dict:
    out_d = os.path.join(SCAN_DIR, asset_id)
    os.makedirs(out_d, exist_ok=True)
    gltf_local = os.path.join(out_d, f"{asset_id}.gltf")
    res_gltf = f"res://UltraAssets/trees/cc0_scanned/{asset_id}/{asset_id}.gltf"
    if os.path.exists(gltf_local) and os.path.getsize(gltf_local) > 200:
        return {
            "id": asset_id, "biome": primary_biome, "source": f"polyhaven:{asset_id}",
            "license": "CC0-1.0", "url": f"https://polyhaven.com/a/{asset_id}",
            "gltf": res_gltf,
        }

    meta_raw = http_get(f"https://api.polyhaven.com/files/{asset_id}")
    meta = json.loads(meta_raw)
    g_entry = meta.get("gltf", {}).get("1k", {}).get("gltf", {})
    if not g_entry:
        raise RuntimeError(f"No 1k gltf for {asset_id}")

    main_url = g_entry["url"]
    data = http_get(main_url, timeout=120)
    with open(gltf_local, "wb") as f:
        f.write(data)

    inc = g_entry.get("include", {})
    total_mb = len(data) / (1024 * 1024)
    for rel, info in inc.items():
        dst = os.path.join(out_d, rel.replace("/", os.sep))
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if not os.path.exists(dst):
            b = http_get(info["url"], timeout=120)
            with open(dst, "wb") as f:
                f.write(b)
            total_mb += len(b) / (1024 * 1024)

    print(f"  [OK] PolyHaven {asset_id} ({total_mb:.1f} MB, {len(inc)} deps)")
    return {
        "id": asset_id, "biome": primary_biome, "source": f"polyhaven:{asset_id}",
        "license": "CC0-1.0", "url": f"https://polyhaven.com/a/{asset_id}",
        "gltf": res_gltf,
    }


def build_crisp_conifer_and_specialty_atlases() -> None:
    """Synthesizes crisp 1024x1024 RGBA botanical twig/needle/blossom/palm-frond atlases
    (color-bled edges to kill mip halos) derived from authentic existing repo bough art
    and clean botanical geometry so every biome species has sharp 1K+ alpha cutouts
    (eliminating the legacy 156x410 and 190x296 textures)."""
    out_d = os.path.join(TEX_DIR, "specialty")
    os.makedirs(out_d, exist_ok=True)

    # 1. Upscale/sharpen conifer bough into crisp 1024x1024 RGBA with multiple layered sprays
    src_bough = os.path.join(REPO, "Courses", "Environments", "ultra", "pine_bough_albedo_ultra.png")
    if os.path.exists(src_bough):
        base = Image.open(src_bough).convert("RGBA")
        # Build rich symmetric layered pine spray (replaces narrow 768x896 single spray)
        canvas = Image.new("RGBA", (1024, 1024), (24, 42, 22, 0))
        def paste_spray(sz, rot, xy, tint=(1.0, 1.0, 1.0)):
            s = base.resize(sz, Image.LANCZOS)
            arr = np.array(s, dtype=np.float32)
            arr[:, :, 0] = np.clip(arr[:, :, 0] * tint[0], 0, 255)
            arr[:, :, 1] = np.clip(arr[:, :, 1] * tint[1], 0, 255)
            arr[:, :, 2] = np.clip(arr[:, :, 2] * tint[2], 0, 255)
            si = Image.fromarray(arr.astype(np.uint8), "RGBA").rotate(rot, resample=Image.BICUBIC, expand=True)
            canvas.alpha_composite(si, xy)

        paste_spray((520, 620), 28, (30, 320), (0.86, 0.90, 0.84))
        paste_spray((520, 620), -28, (400, 310), (0.88, 0.92, 0.84))
        paste_spray((560, 680), 14, (140, 220), (0.94, 0.98, 0.92))
        paste_spray((560, 680), -14, (320, 210), (0.96, 1.00, 0.92))
        paste_spray((540, 660), 0, (242, 110), (1.04, 1.04, 0.96))

        arr = np.array(canvas)
        mask = arr[:, :, 3] > 28
        arr[~mask, :3] = [32, 52, 26]
        # Clean pine needle atlas (Ponderosa / Douglas Fir / Scots Pine)
        Image.fromarray(arr, "RGBA").save(os.path.join(out_d, "conifer_bough_1k.png"))

        # Cool glaucous Blue Spruce / Norway Spruce variant
        sp = arr.astype(np.float32)
        sp[:, :, 0] = np.clip(sp[:, :, 0] * 0.78, 0, 255)
        sp[:, :, 1] = np.clip(sp[:, :, 1] * 0.96, 0, 255)
        sp[:, :, 2] = np.clip(sp[:, :, 2] * 1.18, 0, 255)
        sp[~mask, :3] = [26, 44, 40]
        Image.fromarray(sp.astype(np.uint8), "RGBA").save(os.path.join(out_d, "spruce_bough_1k.png"))

    # 2. Sabal Palm / Saw Palmetto feather frond (1024x1024 RGBA)
    palm = Image.new("RGBA", (1024, 1024), (42, 68, 28, 0))
    dr = ImageDraw.Draw(palm)
    # Central woody rachis
    dr.line([(512, 995), (512, 58)], fill=(78, 96, 42, 255), width=16)
    rng = np.random.default_rng(101)
    for i in range(44):
        t = i / 43.0
        y0 = int(940 - t * 840)
        span = int(420 * np.sin(np.pi * (0.12 + 0.85 * t)) ** 0.72)
        for side in (-1, 1):
            ang = 0.25 + 0.65 * t + rng.uniform(-0.04, 0.04)
            x1 = 512 + side * int(span * np.cos(ang * 0.45))
            y1 = y0 - int(span * 0.38 * np.sin(ang))
            g = int(np.clip(88 + 42 * t + rng.integers(-12, 12), 58, 150))
            r = int(np.clip(48 + 26 * t + rng.integers(-8, 10), 34, 96))
            b = int(np.clip(28 + 14 * (1 - t) + rng.integers(-6, 6), 18, 52))
            pts = [
                (512, y0 - 7),
                (512 + side * int((x1 - 512) * 0.48 * side), y0 - int((y0 - y1) * 0.55) - 11),
                (x1, y1),
                (512 + side * int((x1 - 512) * 0.52 * side), y0 - int((y0 - y1) * 0.45) + 9),
                (512, y0 + 7),
            ]
            dr.polygon(pts, fill=(r, g, b, 255))
    parr = np.array(palm)
    pm = parr[:, :, 3] > 20
    parr[~pm, :3] = [44, 72, 30]
    Image.fromarray(parr, "RGBA").save(os.path.join(out_d, "palm_frond_1k.png"))

    # 3. Gorse / Blossom shrub cluster (deep green twig + warm golden yellow gorse blossoms)
    src_oak = os.path.join(REPO, "Courses", "Environments", "ultra", "branchlet_oak_ultra.png")
    if os.path.exists(src_oak):
        o = Image.open(src_oak).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
        oarr = np.array(o, dtype=np.uint8)
        gdr = ImageDraw.Draw(o)
        rng2 = np.random.default_rng(303)
        om = oarr[:, :, 3] > 110
        ys, xs = np.where(om)
        if len(xs) > 100:
            pick = rng2.choice(len(xs), size=min(140, len(xs)), replace=False)
            for idx in pick:
                cx, cy = int(xs[idx]), int(ys[idx])
                rad = int(rng2.integers(8, 18))
                col = (int(rng2.integers(205, 240)), int(rng2.integers(168, 206)), int(rng2.integers(24, 62)), 255)
                gdr.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), fill=col)
        garr = np.array(o)
        gm = garr[:, :, 3] > 20
        garr[~gm, :3] = [56, 72, 30]
        Image.fromarray(garr, "RGBA").save(os.path.join(out_d, "gorse_blossom_1k.png"))

        # Heather (muted purple-violet blooms)
        h = Image.open(src_oak).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
        hdr = ImageDraw.Draw(h)
        if len(xs) > 100:
            pick2 = rng2.choice(len(xs), size=min(165, len(xs)), replace=False)
            for idx in pick2:
                cx, cy = int(xs[idx]), int(ys[idx])
                rad = int(rng2.integers(7, 16))
                col = (int(rng2.integers(128, 168)), int(rng2.integers(74, 108)), int(rng2.integers(126, 162)), 255)
                hdr.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), fill=col)
        harr = np.array(h)
        hm = harr[:, :, 3] > 20
        harr[~hm, :3] = [60, 56, 46]
        Image.fromarray(harr, "RGBA").save(os.path.join(out_d, "heather_blossom_1k.png"))

        # Azalea (soft rose-coral subtropical blooms)
        az = Image.open(src_oak).convert("RGBA").resize((1024, 1024), Image.LANCZOS)
        adr = ImageDraw.Draw(az)
        if len(xs) > 100:
            pick3 = rng2.choice(len(xs), size=min(125, len(xs)), replace=False)
            for idx in pick3:
                cx, cy = int(xs[idx]), int(ys[idx])
                rad = int(rng2.integers(9, 19))
                col = (int(rng2.integers(204, 232)), int(rng2.integers(92, 134)), int(rng2.integers(116, 152)), 255)
                adr.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), fill=col)
        azarr = np.array(az)
        azm = azarr[:, :, 3] > 20
        azarr[~azm, :3] = [44, 70, 34]
        Image.fromarray(azarr, "RGBA").save(os.path.join(out_d, "azalea_blossom_1k.png"))

    print("  [OK] Built specialty 1024x1024 botanical alpha atlases.")


def main() -> int:
    os.makedirs(TEX_DIR, exist_ok=True)
    os.makedirs(SCAN_DIR, exist_ok=True)
    t0 = time.time()
    catalog = {"barks": {}, "leaves": {}, "scanned_models": {}}

    print("[BotanicalPack] Downloading ambientCG CC0 1.0 Bark PBR sets...")
    for slot, (aid, attr) in AMBIENTCG_BARKS.items():
        try:
            catalog["barks"][slot] = fetch_ambientcg_set(slot, aid, attr, False)
        except Exception as e:
            print(f"  [WARN] Bark {slot} ({aid}) failed: {e}", file=sys.stderr)

    print("[BotanicalPack] Downloading ambientCG CC0 1.0 Leaf Atlases...")
    for slot, (aid, attr) in AMBIENTCG_LEAVES.items():
        try:
            catalog["leaves"][slot] = fetch_ambientcg_set(slot, aid, attr, True)
        except Exception as e:
            print(f"  [WARN] Leaf {slot} ({aid}) failed: {e}", file=sys.stderr)

    print("[BotanicalPack] Downloading Poly Haven CC0 1.0 1K glTF photo-scanned models...")
    for aid, biome in POLYHAVEN_MODELS:
        try:
            catalog["scanned_models"][aid] = fetch_polyhaven_gltf(aid, biome)
        except Exception as e:
            print(f"  [WARN] PolyHaven {aid} failed: {e}", file=sys.stderr)

    build_crisp_conifer_and_specialty_atlases()

    cat_path = os.path.join(OUT_ROOT, "cc0_sources.json")
    with open(cat_path, "w", encoding="utf-8") as f:
        json.dump(catalog, f, indent=2)

    print(f"[BotanicalPack] Done in {time.time() - t0:.1f}s -> {cat_path}")
    print(f"  Barks: {len(catalog['barks'])}, Leaves: {len(catalog['leaves'])}, Scanned glTFs: {len(catalog['scanned_models'])}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
