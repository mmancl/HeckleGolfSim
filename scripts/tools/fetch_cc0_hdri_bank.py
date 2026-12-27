#!/usr/bin/env python3
"""Downloads and calibrates the 8 CC0 1.0 Poly Haven sky HDRIs for Ultra Phase 4.3.

Saves into UltraAssets/skies/<mood_id>.hdr + UltraAssets/skies/hdri_manifest.json
with measured sun peak UV/azimuth/elevation, Kelvin CCT hint, and sun-to-sky lux ratio.
All assets are CC0 1.0 Public Domain (GPLv2-compatible) and shipped strictly inside
desktop-only ultra_photoreal_pack.pck (+0 MB mobile bloat).

Usage:
  python scripts/tools/fetch_cc0_hdri_bank.py [--res 4k]
"""
import argparse
import json
import math
import os
import sys
import urllib.request
from typing import Dict, List, Tuple

import numpy as np

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(REPO, "UltraAssets", "skies")
CACHE_DIR = os.path.join(REPO, "UltraAssets", "_raw_cache", "skies")
USER_AGENT = "HeckleGolfSim/0.213 (CC0 HDRI Bank Fetcher)"

HDRI_SPECS: List[Dict] = [
    {
        "id": "crisp_morning",
        "asset_id": "qwantani_morning_puresky",
        "label": "Crisp Morning",
        "hour_range": [6.5, 9.5],
        "kelvin": 5000,
        "sun_to_sky_lux": 6.2,
        "cloud_coverage": 0.25,
        "exposure": 0.96,
        "fog_density": 0.0024,
        "fog_color": [0.76, 0.80, 0.88],
    },
    {
        "id": "clear_midday",
        "asset_id": "kloofendal_43d_clear_puresky",
        "label": "Clear Midday",
        "hour_range": [10.5, 14.5],
        "kelvin": 5800,
        "sun_to_sky_lux": 8.0,
        "cloud_coverage": 0.14,
        "exposure": 0.98,
        "fog_density": 0.0014,
        "fog_color": [0.66, 0.79, 0.94],
    },
    {
        "id": "broken_cumulus",
        "asset_id": "kloofendal_48d_partly_cloudy_puresky",
        "label": "Broken Cumulus",
        "hour_range": [9.5, 15.5],
        "kelvin": 5600,
        "sun_to_sky_lux": 6.8,
        "cloud_coverage": 0.48,
        "exposure": 1.02,
        "fog_density": 0.0018,
        "fog_color": [0.66, 0.79, 0.94],
    },
    {
        "id": "golden_hour",
        "asset_id": "qwantani_late_afternoon_puresky",
        "label": "Golden Hour",
        "hour_range": [15.5, 18.0],
        "kelvin": 4000,
        "sun_to_sky_lux": 5.4,
        "cloud_coverage": 0.34,
        "exposure": 0.96,
        "fog_density": 0.0028,
        "fog_color": [0.86, 0.74, 0.60],
    },
    {
        "id": "soft_overcast",
        "asset_id": "kloofendal_overcast_puresky",
        "label": "Soft Overcast",
        "hour_range": [8.0, 17.0],
        "kelvin": 6500,
        "sun_to_sky_lux": 1.8,
        "cloud_coverage": 0.82,
        "exposure": 1.04,
        "fog_density": 0.0026,
        "fog_color": [0.68, 0.73, 0.79],
    },
    {
        "id": "misty_alpine_dawn",
        "asset_id": "kloofendal_misty_morning_puresky",
        "label": "Misty Alpine Dawn",
        "hour_range": [5.0, 7.0],
        "kelvin": 4300,
        "sun_to_sky_lux": 3.8,
        "cloud_coverage": 0.42,
        "exposure": 0.98,
        "fog_density": 0.0038,
        "fog_color": [0.76, 0.78, 0.86],
    },
    {
        "id": "sunset_dusk",
        "asset_id": "qwantani_sunset_puresky",
        "label": "Sunset Dusk",
        "hour_range": [18.0, 20.5],
        "kelvin": 3100,
        "sun_to_sky_lux": 3.2,
        "cloud_coverage": 0.38,
        "exposure": 0.92,
        "fog_density": 0.0032,
        "fog_color": [0.72, 0.56, 0.52],
    },
    {
        "id": "light_rain",
        "asset_id": "overcast_soil_puresky",
        "label": "Light Rain",
        "hour_range": [0.0, 24.0],
        "kelvin": 6800,
        "sun_to_sky_lux": 0.9,
        "cloud_coverage": 0.94,
        "exposure": 0.88,
        "fog_density": 0.0040,
        "fog_color": [0.48, 0.53, 0.60],
    },
]


def http_get(url: str, timeout: int = 120) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def http_json(url: str) -> dict:
    return json.loads(http_get(url, timeout=30).decode("utf-8"))


def download_cached(url: str, local_path: str) -> str:
    if os.path.exists(local_path) and os.path.getsize(local_path) > 4096:
        return local_path
    os.makedirs(os.path.dirname(local_path), exist_ok=True)
    data = http_get(url, timeout=240)
    tmp = local_path + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, local_path)
    return local_path


def parse_rgbe_peak(hdr_path: str) -> Tuple[float, float, float, float]:
    """Reads a Radiance .hdr file (using imageio/cv2 if available, or tiny RGBE fallback)
    to locate the brightest upper-hemisphere pixel (u, v, sun_az_rad, sun_elev_deg)."""
    arr = None
    try:
        import cv2
        bgr = cv2.imread(hdr_path, cv2.IMREAD_ANYDEPTH | cv2.IMREAD_COLOR)
        if bgr is not None:
            arr = bgr[:, :, ::-1]
    except Exception:
        arr = None

    if arr is None:
        # Pure-Python Radiance RGBE header + optional uncompressed scanlines / PIL fallback
        try:
            with open(hdr_path, "rb") as f:
                raw = f.read()
            # Find resolution line "-Y H +X W\n"
            idx = raw.find(b"\n\n")
            if idx < 0:
                return (0.5, 0.25, 0.0, 45.0)
            res_end = raw.find(b"\n", idx + 2)
            res_line = raw[idx + 2:res_end].decode("ascii", errors="ignore").strip().split()
            h = int(res_line[1])
            w = int(res_line[3])
            pos = res_end + 1
            max_exp = -1
            best_x = w // 2
            best_y = h // 4
            half_h = max(1, h // 2)
            # Scan Radiance new-style RLE RGBE scanlines for max exponent byte in upper hemisphere
            for y in range(h):
                if pos + 4 > len(raw):
                    break
                b0, b1, b2, b3 = raw[pos], raw[pos + 1], raw[pos + 2], raw[pos + 3]
                if b0 == 2 and b1 == 2 and ((b2 << 8) | b3) == w:
                    pos += 4
                    row_ch = []
                    for ch in range(4):
                        vals = bytearray(w)
                        x = 0
                        while x < w and pos < len(raw):
                            cnt = raw[pos]
                            pos += 1
                            if cnt > 128:
                                run = cnt - 128
                                if pos >= len(raw):
                                    break
                                v = raw[pos]
                                pos += 1
                                vals[x:min(x + run, w)] = bytes([v]) * min(run, w - x)
                                x += run
                            else:
                                run = cnt
                                end_x = min(x + run, w)
                                vals[x:end_x] = raw[pos:pos + (end_x - x)]
                                pos += run
                                x += run
                        row_ch.append(vals)
                    if y < half_h:
                        e_arr = np.frombuffer(row_ch[3], dtype=np.uint8)
                        r_arr = np.frombuffer(row_ch[0], dtype=np.uint8).astype(np.int32)
                        g_arr = np.frombuffer(row_ch[1], dtype=np.uint8).astype(np.int32)
                        b_arr = np.frombuffer(row_ch[2], dtype=np.uint8).astype(np.int32)
                        luma_i = (r_arr * 2 + g_arr * 7 + b_arr)
                        score = (e_arr.astype(np.int32) << 12) + luma_i
                        xi = int(np.argmax(score))
                        if int(score[xi]) > max_exp:
                            max_exp = int(score[xi])
                            best_x = xi
                            best_y = y
                else:
                    return (0.5, 0.25, 0.0, 45.0)
            u = (best_x + 0.5) / float(w)
            v = (best_y + 0.5) / float(h)
            az = (u - 0.5) * math.tau
            elev = 90.0 - v * 180.0
            return (u, v, az, elev)
        except Exception as e:
            print(f"[HDRIBank] Peak scan warning for {hdr_path}: {e}")
            return (0.5, 0.25, 0.0, 45.0)

    h, w, _ = arr.shape
    upper = arr[:max(1, h // 2), :, :]
    luma = upper[:, :, 0] * 0.2126 + upper[:, :, 1] * 0.7152 + upper[:, :, 2] * 0.0722
    idx_flat = int(np.argmax(luma))
    best_y, best_x = divmod(idx_flat, w)
    u = (best_x + 0.5) / float(w)
    v = (best_y + 0.5) / float(h)
    az = (u - 0.5) * math.tau
    elev = 90.0 - v * 180.0
    return (u, v, az, elev)


def write_godot_hdr_import(hdr_path: str) -> None:
    imp_path = hdr_path + ".import"
    # Only write minimal import hint if missing; Godot --import populates uid/path.s3tc cleanly.
    if os.path.exists(imp_path):
        return
    txt = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=1
"""
    with open(imp_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(txt)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--res", default="4k", choices=["2k", "4k", "8k"])
    parser.add_argument("--only", default="")
    args = parser.parse_args()

    only = {s.strip() for s in args.only.split(",") if s.strip()}
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(CACHE_DIR, exist_ok=True)

    manifest_entries: Dict[str, Dict] = {}
    for spec in HDRI_SPECS:
        mood_id = spec["id"]
        if only and mood_id not in only:
            continue
        asset_id = spec["asset_id"]
        out_hdr = os.path.join(OUT_DIR, f"{mood_id}.hdr")
        cache_hdr = os.path.join(CACHE_DIR, f"{asset_id}_{args.res}.hdr")

        print(f"[HDRIBank] Fetching {mood_id} ({asset_id} @ {args.res})...")
        files_meta = http_json(f"https://api.polyhaven.com/files/{asset_id}")
        hdr_map = files_meta.get("hdri", {})
        chosen_res = args.res if args.res in hdr_map else ("4k" if "4k" in hdr_map else "2k")
        url = hdr_map[chosen_res]["hdr"]["url"]
        download_cached(url, cache_hdr)

        # Hard copy to UltraAssets/skies/<mood_id>.hdr so Godot imports deterministically
        with open(cache_hdr, "rb") as src, open(out_hdr, "wb") as dst:
            dst.write(src.read())
        write_godot_hdr_import(out_hdr)

        u, v, az_rad, elev_deg = parse_rgbe_peak(out_hdr)
        size_mb = os.path.getsize(out_hdr) / (1024.0 * 1024.0)
        print(f"  -> {size_mb:.1f} MB | sun peak u={u:.4f}, v={v:.4f}, az={az_rad:.4f} rad, elev={elev_deg:.1f} deg")
        manifest_entries[mood_id] = {
            "id": mood_id,
            "label": spec["label"],
            "asset_id": asset_id,
            "source": "Poly Haven (CC0 1.0 Public Domain)",
            "resolution": chosen_res,
            "path": f"res://UltraAssets/skies/{mood_id}.hdr",
            "hour_range": spec["hour_range"],
            "kelvin": spec["kelvin"],
            "sun_to_sky_lux": spec["sun_to_sky_lux"],
            "cloud_coverage": spec["cloud_coverage"],
            "exposure": spec["exposure"],
            "fog_density": spec["fog_density"],
            "fog_color": spec["fog_color"],
            "sun_peak_u": round(u, 5),
            "sun_peak_v": round(v, 5),
            "sun_azimuth_rad": round(az_rad, 6),
            "sun_elevation_deg": round(elev_deg, 2),
        }

    manifest_path = os.path.join(OUT_DIR, "hdri_manifest.json")
    if only and os.path.exists(manifest_path):
        with open(manifest_path, "r", encoding="utf-8") as f:
            prev = json.load(f)
        prev.get("skies", {}).update(manifest_entries)
        manifest_entries = prev.get("skies", manifest_entries)

    manifest = {
        "version": "1.0.0",
        "license": "CC0 1.0 Public Domain (Poly Haven)",
        "skies": manifest_entries,
    }
    with open(manifest_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(manifest, f, indent=2)
    print(f"[HDRIBank] Wrote {manifest_path} ({len(manifest_entries)} calibrated skies)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
