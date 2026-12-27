#!/usr/bin/env python3
"""Downloads and packs 24 genuine real-world 4K CC0 1.0 (Public Domain, GPLv2-safe)
photo-scanned PBR golf ground material sets from Poly Haven and ambientCG into
UltraAssets/materials/<surface_id>/ + UltraAssets/manifest.json.

Every output surface contains:
  - albedo.png  (4096x4096 RGB sRGB, unmodified authentic photography)
  - normal.png  (4096x4096 RGB OpenGL tangent-space +Y normal)
  - orm.png     (4096x4096 RGB linear packed: R=AO, G=Roughness floored for anti-glare, B=Height)
Plus Godot VRAM-compressed mipmapped .import files (BC7/BC5 via --import).

Caching raw downloads under UltraAssets/_raw_cache/ makes re-packing instant.

Usage:
  python scripts/tools/fetch_cc0_ultra_pack.py [--size 4096] [--only green_bentgrass,bunker_silica_white]
Requires: numpy, Pillow
"""
import argparse
import io
import json
import os
import sys
import time
import urllib.request
import zipfile
from typing import Dict, List, Optional, Tuple

import numpy as np
from PIL import Image

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_ROOT = os.path.join(REPO, "UltraAssets")
MAT_ROOT = os.path.join(OUT_ROOT, "materials")
CACHE_DIR = os.path.join(OUT_ROOT, "_raw_cache")

USER_AGENT = "HeckleGolfSim/0.211 (CC0 Asset Fetcher)"

# Authoritative 24-surface biome-aware golf PBR library (100% CC0 1.0 Public Domain)
CC0_SPECS: List[Dict] = [
    # --- Turf (Cool, Warm, Links, Rough, Meadow) ---
    {"id": "green_bentgrass",      "source": "ambientcg", "asset_id": "Grass005", "name": "Championship Creeping Bentgrass Green (CC0)", "biome": "core",     "role": "green",              "tile_size_m": 1.5,  "roughness_floor": 0.72, "pom_depth": 0.004},
    {"id": "collar_fringe",        "source": "ambientcg", "asset_id": "Grass004", "name": "Mown Collar / Fringe Turf (CC0)",             "biome": "core",     "role": "collar",             "tile_size_m": 1.8,  "roughness_floor": 0.82, "pom_depth": 0.008},
    {"id": "fairway_ryegrass",     "source": "ambientcg", "asset_id": "Grass001", "name": "Ryegrass / Bermuda Fairway (CC0)",            "biome": "core",     "role": "fairway",            "tile_size_m": 2.0,  "roughness_floor": 0.78, "pom_depth": 0.010},
    {"id": "rough_bluegrass",      "source": "polyhaven", "asset_id": "leafy_grass",         "name": "Kentucky Bluegrass / Parkland Rough (CC0)",   "biome": "parkland", "role": "rough",       "tile_size_m": 2.0,  "roughness_floor": 0.86, "pom_depth": 0.022},
    {"id": "native_fescue",        "source": "polyhaven", "asset_id": "grass_ground",        "name": "Native Fescue & Dormant Thatch Turf (CC0)",   "biome": "links",    "role": "fescue",      "tile_size_m": 2.51, "roughness_floor": 0.86, "pom_depth": 0.032},
    {"id": "sparse_links_turf",    "source": "polyhaven", "asset_id": "sparse_grass",        "name": "Sparse Links / Arid Grass & Roots (CC0)",     "biome": "desert",   "role": "sparse_turf", "tile_size_m": 2.0,  "roughness_floor": 0.86, "pom_depth": 0.028},
    {"id": "deep_meadow_grass",    "source": "ambientcg", "asset_id": "Grass008",            "name": "Deep Meadow / Heavy Rough Variant (CC0)",     "biome": "parkland", "role": "rough_alt",   "tile_size_m": 2.2,  "roughness_floor": 0.86, "pom_depth": 0.024},
    # --- Bunker Sands (Tour White, Links Tan, Desert Buff) ---
    {"id": "bunker_silica_white",  "source": "ambientcg", "asset_id": "Ground093A",          "name": "Tour Cream Silica Bunker Sand (CC0)",         "biome": "core",     "role": "bunker",       "tile_size_m": 1.8,  "roughness_floor": 0.86, "pom_depth": 0.026},
    {"id": "bunker_links_tan",     "source": "polyhaven", "asset_id": "sand_03",             "name": "Links Tan Coastal Bunker Sand (CC0)",         "biome": "links",    "role": "bunker_links", "tile_size_m": 2.0,  "roughness_floor": 0.86, "pom_depth": 0.028},
    {"id": "bunker_desert_buff",   "source": "ambientcg", "asset_id": "Ground097",           "name": "Desert / Canyon Warm Buff Sand (CC0)",        "biome": "desert",   "role": "bunker_desert","tile_size_m": 2.0,  "roughness_floor": 0.86, "pom_depth": 0.028},
    # --- Forest Floors & Soils ---
    {"id": "pine_straw_duff",      "source": "polyhaven", "asset_id": "forrest_ground_03",   "name": "Eastern Pine Straw & Forest Duff (CC0)",      "biome": "alpine",   "role": "mulch",        "tile_size_m": 2.0,  "roughness_floor": 0.90, "pom_depth": 0.042},
    {"id": "pine_sandy_duff",      "source": "polyhaven", "asset_id": "forrest_sand_01",     "name": "Sandhills Pine Needles on Sand (CC0)",        "biome": "links",    "role": "mulch_sandy",  "tile_size_m": 2.0,  "roughness_floor": 0.90, "pom_depth": 0.038},
    {"id": "hardwood_leaf_litter", "source": "polyhaven", "asset_id": "dry_decay_leaves",    "name": "Deciduous Hardwood Leaf Litter (CC0)",        "biome": "parkland", "role": "leaf_litter",  "tile_size_m": 2.0,  "roughness_floor": 0.90, "pom_depth": 0.042},
    {"id": "bunker_lip_loam",      "source": "polyhaven", "asset_id": "excavated_soil_wall", "name": "Exposed Bunker-Lip Loam & Soil (CC0)",        "biome": "core",     "role": "soil_lip",     "tile_size_m": 2.0,  "roughness_floor": 0.90, "pom_depth": 0.036},
    # --- Shorelines & Rocks ---
    {"id": "wet_pond_silt",        "source": "polyhaven", "asset_id": "damp_beach_sand_02",  "name": "Wet Pond-Bank Silt & Sediment (CC0)",         "biome": "core",     "role": "shoreline",    "tile_size_m": 1.87, "roughness_floor": 0.58, "pom_depth": 0.028},
    {"id": "river_pebbles",        "source": "polyhaven", "asset_id": "ganges_river_pebbles","name": "Shoreline Rounded River Pebbles (CC0)",       "biome": "alpine",   "role": "pebbles",      "tile_size_m": 2.16, "roughness_floor": 0.78, "pom_depth": 0.045},
    {"id": "riprap_cliff_rock",    "source": "polyhaven", "asset_id": "cliff_side",          "name": "Riprap Armour & Rugged Cliff Rock (CC0)",     "biome": "alpine",   "role": "rock",         "tile_size_m": 1.83, "roughness_floor": 0.88, "pom_depth": 0.050},
    {"id": "mossy_limestone",      "source": "polyhaven", "asset_id": "rock_pitted_mossy",   "name": "Woodland Mossy Limestone Rock (CC0)",         "biome": "parkland", "role": "rock_mossy",   "tile_size_m": 1.5,  "roughness_floor": 0.88, "pom_depth": 0.045},
    {"id": "desert_red_hardpan",   "source": "polyhaven", "asset_id": "cracked_red_ground",  "name": "Desert Canyon Red Clay Hardpan (CC0)",        "biome": "desert",   "role": "desert_clay",  "tile_size_m": 2.0,  "roughness_floor": 0.90, "pom_depth": 0.036},
    {"id": "desert_rocky_soil",    "source": "polyhaven", "asset_id": "dry_ground_rocks",    "name": "Desert Arid Rocky Soil & Scrub Base (CC0)",   "biome": "desert",   "role": "desert_soil",  "tile_size_m": 4.0,  "roughness_floor": 0.90, "pom_depth": 0.040},
    # --- Cart Paths, Roads & Architecture Aprons ---
    {"id": "cart_path_concrete",   "source": "polyhaven", "asset_id": "brushed_concrete",    "name": "Broom-Finished Concrete Cart Path (CC0)",     "biome": "core",     "role": "cart_path_concrete", "tile_size_m": 2.5, "roughness_floor": 0.84, "pom_depth": 0.022},
    {"id": "cart_path_gravel",     "source": "polyhaven", "asset_id": "gravel_stones",       "name": "Crushed Limestone Gravel Cart Path (CC0)",    "biome": "core",     "role": "cart_path_gravel",   "tile_size_m": 2.0, "roughness_floor": 0.88, "pom_depth": 0.034},
    {"id": "asphalt_granite_path", "source": "polyhaven", "asset_id": "asphalt_02",          "name": "Weathered Cracked Asphalt Road / Path (CC0)", "biome": "core",     "role": "cart_path_asphalt",  "tile_size_m": 3.0, "roughness_floor": 0.82, "pom_depth": 0.022},
    {"id": "clubhouse_brick_paver","source": "polyhaven", "asset_id": "brick_pavement",      "name": "Clubhouse Apron Brick Pavers (CC0)",          "biome": "clubhouse","role": "paver_brick",        "tile_size_m": 2.0, "roughness_floor": 0.84, "pom_depth": 0.030},
]


def http_get(url: str, timeout: int = 60) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def http_json(url: str) -> dict:
    return json.loads(http_get(url, timeout=30).decode("utf-8"))


def download_cached(url: str, local_path: str) -> str:
    if os.path.exists(local_path) and os.path.getsize(local_path) > 1024:
        return local_path
    os.makedirs(os.path.dirname(local_path), exist_ok=True)
    data = http_get(url, timeout=180)
    tmp = local_path + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, local_path)
    return local_path


def load_rgb(path: str, size: int) -> np.ndarray:
    im = Image.open(path).convert("RGB")
    if im.size != (size, size):
        im = im.resize((size, size), Image.Resampling.LANCZOS)
    return np.asarray(im, dtype=np.uint8)


def load_gray(path: Optional[str], size: int, default_val: int) -> np.ndarray:
    if not path or not os.path.exists(path):
        return np.full((size, size), default_val, dtype=np.uint8)
    im = Image.open(path).convert("L")
    if im.size != (size, size):
        im = im.resize((size, size), Image.Resampling.LANCZOS)
    return np.asarray(im, dtype=np.uint8)


def fetch_polyhaven(asset_id: str, size: int, r_floor: float) -> Tuple[np.ndarray, np.ndarray, np.ndarray, str]:
    files = http_json(f"https://api.polyhaven.com/files/{asset_id}")
    raw_dir = os.path.join(CACHE_DIR, "polyhaven", asset_id)

    def pick_map(candidates: Tuple[str, ...], prefer_fmt: Tuple[str, ...] = ("jpg", "png")) -> Optional[str]:
        for key in candidates:
            node = files.get(key)
            if not isinstance(node, dict):
                continue
            res_key = "4k" if "4k" in node else ("2k" if "2k" in node else None)
            if not res_key:
                continue
            for fmt in prefer_fmt:
                if fmt in node[res_key]:
                    url = node[res_key][fmt]["url"]
                    ext = fmt
                    return download_cached(url, os.path.join(raw_dir, f"{key}_{res_key}.{ext}"))
        return None

    alb_p = pick_map(("Diffuse", "diff", "Color"), ("jpg", "png"))
    nrm_p = pick_map(("nor_gl", "Normal"), ("png", "jpg"))
    ao_p = pick_map(("AO", "ao"), ("jpg", "png"))
    rgh_p = pick_map(("Rough", "rough"), ("jpg", "png"))
    hgt_p = pick_map(("Displacement", "disp", "Bump"), ("png", "jpg"))

    if not alb_p or not nrm_p:
        raise RuntimeError(f"Poly Haven {asset_id} missing Diffuse or nor_gl map")

    alb = load_rgb(alb_p, size)
    nrm = load_rgb(nrm_p, size)
    ao = load_gray(ao_p, size, 255)
    rgh = load_gray(rgh_p, size, int(round(max(r_floor, 0.85) * 255.0)))
    hgt = load_gray(hgt_p, size, 128)
    # Apply physical anti-glare roughness floor directly into packed ORM green channel!
    floor_u8 = int(round(r_floor * 255.0))
    rgh = np.maximum(rgh, floor_u8)

    orm = np.stack([ao, rgh, hgt], axis=-1)
    return alb, nrm, orm, f"https://polyhaven.com/a/{asset_id}"


def fetch_ambientcg(asset_id: str, size: int, r_floor: float) -> Tuple[np.ndarray, np.ndarray, np.ndarray, str]:
    raw_dir = os.path.join(CACHE_DIR, "ambientcg", asset_id)
    zip_path = os.path.join(raw_dir, f"{asset_id}_4K-JPG.zip")
    if not (os.path.exists(zip_path) and os.path.getsize(zip_path) > 10000):
        meta = http_json(f"https://ambientcg.com/api/v2/full_json?id={asset_id}&include=downloadData")
        assets = meta.get("foundAssets", [])
        if not assets:
            raise RuntimeError(f"ambientCG asset not found: {asset_id}")
        downloads = assets[0].get("downloadFolders", {}).get("default", {}).get("downloadFiletypeCategories", {}).get("zip", {}).get("downloads", [])
        dl_url = None
        for pref in ("4K-JPG", "4K-PNG", "2K-JPG"):
            for d in downloads:
                if d.get("attribute") == pref:
                    dl_url = d.get("downloadLink")
                    zip_path = os.path.join(raw_dir, f"{asset_id}_{pref}.zip")
                    break
            if dl_url:
                break
        if not dl_url:
            raise RuntimeError(f"No 4K/2K zip for ambientCG {asset_id}")
        download_cached(dl_url, zip_path)

    with zipfile.ZipFile(zip_path, "r") as zf:
        names = zf.namelist()

        def extract_match(tokens: Tuple[str, ...]) -> Optional[str]:
            for tok in tokens:
                for n in names:
                    low = n.lower()
                    if tok in low and low.endswith((".jpg", ".png")):
                        out_p = os.path.join(raw_dir, os.path.basename(n))
                        if not os.path.exists(out_p):
                            with zf.open(n) as src, open(out_p, "wb") as dst:
                                dst.write(src.read())
                        return out_p
            return None

        alb_p = extract_match(("_color.", "albedo"))
        nrm_p = extract_match(("_normalgl.", "_normal."))
        ao_p = extract_match(("_ambientocclusion.", "_ao."))
        rgh_p = extract_match(("_roughness.",))
        hgt_p = extract_match(("_displacement.", "_height."))

    if not alb_p or not nrm_p:
        raise RuntimeError(f"ambientCG {asset_id} zip missing Color or NormalGL")

    alb = load_rgb(alb_p, size)
    nrm = load_rgb(nrm_p, size)
    ao = load_gray(ao_p, size, 255)
    rgh = load_gray(rgh_p, size, int(round(max(r_floor, 0.85) * 255.0)))
    hgt = load_gray(hgt_p, size, 128)
    rgh = np.maximum(rgh, int(round(r_floor * 255.0)))

    orm = np.stack([ao, rgh, hgt], axis=-1)
    return alb, nrm, orm, f"https://ambientcg.com/view?id={asset_id}"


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
    ap.add_argument("--version", type=str, default="2.1.0")
    args = ap.parse_args()

    only_set = {s.strip() for s in args.only.split(",") if s.strip()}
    os.makedirs(MAT_ROOT, exist_ok=True)
    os.makedirs(CACHE_DIR, exist_ok=True)

    manifest_path = os.path.join(OUT_ROOT, "manifest.json")
    manifest_surfaces: Dict[str, Dict] = {}
    if only_set and os.path.exists(manifest_path):
        try:
            old = json.load(open(manifest_path, "r", encoding="utf-8"))
            if isinstance(old.get("surfaces"), dict):
                manifest_surfaces.update(old["surfaces"])
        except Exception:
            pass

    t_all = time.time()
    errors = []
    for spec in CC0_SPECS:
        sid = spec["id"]
        if only_set and sid not in only_set:
            continue
        t0 = time.time()
        try:
            if spec["source"] == "polyhaven":
                alb, nrm, orm, url = fetch_polyhaven(spec["asset_id"], args.size, spec["roughness_floor"])
            else:
                alb, nrm, orm, url = fetch_ambientcg(spec["asset_id"], args.size, spec["roughness_floor"])

            out_dir = os.path.join(MAT_ROOT, sid)
            os.makedirs(out_dir, exist_ok=True)
            alb_p = os.path.join(out_dir, "albedo.png")
            nrm_p = os.path.join(out_dir, "normal.png")
            orm_p = os.path.join(out_dir, "orm.png")
            Image.fromarray(alb, "RGB").save(alb_p, compress_level=2)
            Image.fromarray(nrm, "RGB").save(nrm_p, compress_level=2)
            Image.fromarray(orm, "RGB").save(orm_p, compress_level=2)

            write_godot_import(alb_p, f"res://UltraAssets/materials/{sid}/albedo.png", is_normal=False)
            write_godot_import(nrm_p, f"res://UltraAssets/materials/{sid}/normal.png", is_normal=True)
            write_godot_import(orm_p, f"res://UltraAssets/materials/{sid}/orm.png", is_normal=False)

            manifest_surfaces[sid] = {
                "name": spec["name"],
                "biome": spec["biome"],
                "role": spec["role"],
                "resolution": args.size,
                "tile_size_m": spec["tile_size_m"],
                "roughness_floor": spec["roughness_floor"],
                "pom_depth": spec["pom_depth"],
                "albedo": f"res://UltraAssets/materials/{sid}/albedo.png",
                "normal": f"res://UltraAssets/materials/{sid}/normal.png",
                "orm": f"res://UltraAssets/materials/{sid}/orm.png",
                "provenance": f"cc0_1_0_photoscanned:{spec['source']}:{spec['asset_id']}",
                "license": "CC0-1.0",
                "source_url": url,
            }
            mb = (os.path.getsize(alb_p) + os.path.getsize(nrm_p) + os.path.getsize(orm_p)) / (1024.0 * 1024.0)
            print(f"  OK [{sid:22s}] {spec['source']}:{spec['asset_id']:20s} ({mb:5.1f} MB, {time.time()-t0:4.1f}s)")
        except Exception as e:
            errors.append((sid, str(e)))
            print(f"  ERR [{sid}] {e}")

    manifest = {
        "schema_version": 2,
        "version": args.version,
        "package_name": "ultra_photoreal_pack.pck",
        "material_resolution": args.size,
        "orm_packing": {"r": "ao", "g": "roughness", "b": "height"},
        "provenance": "cc0_1_0_photoscanned",
        "license": "CC0-1.0 (Public Domain, GPLv2-compatible)",
        "megascans_override_ready": True,
        "surface_count": len(manifest_surfaces),
        "surfaces": manifest_surfaces,
    }
    with open(manifest_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2)
    print(f"Finished: {len(manifest_surfaces)}/{len(CC0_SPECS)} surfaces packed in {time.time()-t_all:.1f}s (errors={len(errors)})")
    if errors:
        sys.exit(1)


if __name__ == "__main__":
    main()
