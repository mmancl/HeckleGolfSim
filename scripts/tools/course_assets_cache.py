#!/usr/bin/env python3
"""
Compact offline course asset caching ("HGCA" v1) for HeckleGolfSim.

Encodes and decodes `<slug>.assets` sidecars alongside `<slug>.json.gz`,
containing:
  1. Compressed terrain elevation grid (128x128, quantized uint16 row-delta + gzip-9, ~12 KB)
  2. Compressed aerial / satellite imagery (512x512 WebP Q65 + exact geographic extent, ~58 KB)

The binary layout matches `Courses/CachedCourseAssets.cs` byte-for-byte.
"""

import concurrent.futures
import gzip
import io
import json
import math
import os
import ssl
import struct
import time
import urllib.error
import urllib.request
from typing import Callable, Optional

try:
    from PIL import Image
    HAS_PIL = True
except ImportError:
    HAS_PIL = False

MAGIC = b"HGCA"
FORMAT_VERSION = 1
FLAG_HAS_ELEVATION = 1
FLAG_HAS_AERIAL = 2

IMAGE_FORMAT_WEBP = 1
IMAGE_FORMAT_JPEG = 2
IMAGE_FORMAT_PNG = 3

DEFAULT_ELEV_WIDTH = 128
DEFAULT_ELEV_HEIGHT = 128
DEFAULT_ELEV_SCALE_METERS = 0.10  # 10 cm precision, 0..6553.5 m relief
DEFAULT_AERIAL_SIZE = 512
DEFAULT_AERIAL_WEBP_QUALITY = 65

USER_AGENT = "HeckleGolfSim-OsmSync/1.0"


def _get_ssl_context():
    try:
        import certifi
        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        return ssl.create_default_context()


def detect_image_format(image_bytes: bytes) -> int:
    if not image_bytes or len(image_bytes) < 12:
        return 0
    if image_bytes[:4] == b"RIFF" and image_bytes[8:12] == b"WEBP":
        return IMAGE_FORMAT_WEBP
    if image_bytes[:2] == b"\xff\xd8":
        return IMAGE_FORMAT_JPEG
    if image_bytes[:4] == b"\x89PNG":
        return IMAGE_FORMAT_PNG
    return 0


def encode_elevation_section(
    width: int,
    height: int,
    left_lon: float,
    right_lon: float,
    top_lat: float,
    bottom_lat: float,
    heights: list,
    scale_meters: float = DEFAULT_ELEV_SCALE_METERS,
) -> bytes:
    if scale_meters <= 0.0:
        scale_meters = DEFAULT_ELEV_SCALE_METERS

    valid = [h for h in heights if math.isfinite(h)]
    if valid:
        min_h = float(min(valid))
        max_h = float(max(valid))
    else:
        min_h = 0.0
        max_h = 0.0

    span = max_h - min_h
    if span > 65535.0 * scale_meters:
        scale_meters = span / 65535.0

    inv_scale = 1.0 / scale_meters
    header = struct.pack(
        "<HHddddff",
        int(width),
        int(height),
        float(left_lon),
        float(right_lon),
        float(top_lat),
        float(bottom_lat),
        float(min_h),
        float(scale_meters),
    )

    deltas = []
    for y in range(height):
        row_off = y * width
        prev = 0
        for x in range(width):
            h = heights[row_off + x]
            if not math.isfinite(h):
                h = min_h
            qi = int(round((h - min_h) * inv_scale))
            if qi < 0:
                qi = 0
            elif qi > 65535:
                qi = 65535
            diff = (qi - prev) & 0xFFFF
            if diff >= 32768:
                diff -= 65536
            deltas.append(diff)
            prev = qi

    raw = header + struct.pack(f"<{len(deltas)}h", *deltas)
    return gzip.compress(raw, compresslevel=9)


def decode_elevation_section(gz_bytes: bytes) -> Optional[dict]:
    try:
        raw = gzip.decompress(gz_bytes)
    except Exception:
        return None
    if len(raw) < 44:
        return None

    width, height, left_lon, right_lon, top_lat, bottom_lat, min_h, scale = struct.unpack_from(
        "<HHddddff", raw, 0
    )
    if width <= 0 or height <= 0 or width > 4096 or height > 4096:
        return None
    count = width * height
    if len(raw) < 44 + count * 2:
        return None

    deltas = struct.unpack_from(f"<{count}h", raw, 44)
    heights = [0.0] * count
    for y in range(height):
        row_off = y * width
        prev = 0
        for x in range(width):
            q = (prev + deltas[row_off + x]) & 0xFFFF
            heights[row_off + x] = min_h + q * scale
            prev = q

    return {
        "width": width,
        "height": height,
        "left_lon": left_lon,
        "right_lon": right_lon,
        "top_lat": top_lat,
        "bottom_lat": bottom_lat,
        "heights": heights,
    }


def encode_course_assets(
    elevation: Optional[dict] = None,
    aerial: Optional[dict] = None,
    scale_meters: float = DEFAULT_ELEV_SCALE_METERS,
) -> bytes:
    flags = 0
    has_elev = (
        elevation is not None
        and elevation.get("width", 0) > 0
        and elevation.get("height", 0) > 0
        and len(elevation.get("heights", [])) == elevation["width"] * elevation["height"]
    )
    has_aerial = (
        aerial is not None
        and len(aerial.get("image_bytes", b"")) > 0
        and aerial.get("lon_max", 0.0) > aerial.get("lon_min", 0.0)
        and aerial.get("lat_max", 0.0) > aerial.get("lat_min", 0.0)
    )

    if has_elev:
        flags |= FLAG_HAS_ELEVATION
    if has_aerial:
        flags |= FLAG_HAS_AERIAL

    buf = io.BytesIO()
    buf.write(MAGIC)
    buf.write(struct.pack("<HH", FORMAT_VERSION, flags))

    if has_elev and elevation is not None:
        gz_elev = encode_elevation_section(
            elevation["width"],
            elevation["height"],
            elevation["left_lon"],
            elevation["right_lon"],
            elevation["top_lat"],
            elevation["bottom_lat"],
            elevation["heights"],
            scale_meters=scale_meters,
        )
        buf.write(struct.pack("<I", len(gz_elev)))
        buf.write(gz_elev)

    if has_aerial and aerial is not None:
        img_bytes = aerial["image_bytes"]
        fmt = aerial.get("image_format") or detect_image_format(img_bytes)
        buf.write(
            struct.pack(
                "<ddddBI",
                float(aerial["lon_min"]),
                float(aerial["lat_min"]),
                float(aerial["lon_max"]),
                float(aerial["lat_max"]),
                int(fmt),
                len(img_bytes),
            )
        )
        buf.write(img_bytes)

    return buf.getvalue()


def decode_course_assets(raw_bytes: bytes) -> Optional[dict]:
    if not raw_bytes or len(raw_bytes) < 8:
        return None
    if raw_bytes[:4] != MAGIC:
        return None
    version, flags = struct.unpack_from("<HH", raw_bytes, 4)
    if version != FORMAT_VERSION:
        return None

    pos = 8
    elevation = None
    aerial = None

    if flags & FLAG_HAS_ELEVATION:
        if pos + 4 > len(raw_bytes):
            return None
        (elev_len,) = struct.unpack_from("<I", raw_bytes, pos)
        pos += 4
        if elev_len == 0 or pos + elev_len > len(raw_bytes):
            return None
        elevation = decode_elevation_section(raw_bytes[pos : pos + elev_len])
        pos += elev_len

    if flags & FLAG_HAS_AERIAL:
        if pos + 37 > len(raw_bytes):
            return None
        lon_min, lat_min, lon_max, lat_max, fmt, img_len = struct.unpack_from("<ddddBI", raw_bytes, pos)
        pos += 37
        if img_len == 0 or pos + img_len > len(raw_bytes):
            return None
        img_bytes = raw_bytes[pos : pos + img_len]
        if fmt == 0:
            fmt = detect_image_format(img_bytes)
        if lon_max > lon_min and lat_max > lat_min:
            aerial = {
                "lon_min": lon_min,
                "lat_min": lat_min,
                "lon_max": lon_max,
                "lat_max": lat_max,
                "image_format": fmt,
                "image_bytes": img_bytes,
            }

    return {"elevation": elevation, "aerial": aerial}


def compute_course_bbox_from_osm_json(osm_data: dict, margin_meters: float = 150.0) -> Optional[dict]:
    elements = osm_data.get("elements", [])
    nodes = {}
    for el in elements:
        if el.get("type") == "node" and "lat" in el and "lon" in el:
            nodes[el["id"]] = (float(el["lat"]), float(el["lon"]))
    if not nodes:
        return None

    golf_lats = []
    golf_lons = []
    for el in elements:
        if el.get("type") == "way":
            tags = el.get("tags") or {}
            if "golf" in tags or tags.get("leisure") == "golf_course":
                for nid in el.get("nodes", []):
                    coord = nodes.get(nid)
                    if coord:
                        golf_lats.append(coord[0])
                        golf_lons.append(coord[1])

    if not golf_lats:
        golf_lats = [c[0] for c in nodes.values()]
        golf_lons = [c[1] for c in nodes.values()]

    lat_min = min(golf_lats)
    lat_max = max(golf_lats)
    lon_min = min(golf_lons)
    lon_max = max(golf_lons)
    ref_lat = (lat_min + lat_max) * 0.5
    ref_lon = (lon_min + lon_max) * 0.5
    meters_per_lat = 111320.0
    meters_per_lon = max(1.0, 111320.0 * math.cos(math.radians(ref_lat)))

    dlat = margin_meters / meters_per_lat
    dlon = margin_meters / meters_per_lon
    return {
        "lat_min": lat_min - dlat,
        "lat_max": lat_max + dlat,
        "lon_min": lon_min - dlon,
        "lon_max": lon_max + dlon,
        "ref_lat": ref_lat,
        "ref_lon": ref_lon,
        "meters_per_lat": meters_per_lat,
        "meters_per_lon": meters_per_lon,
    }


def get_square_satellite_bbox(bbox: dict) -> dict:
    """Match OsmMapLoader.GetSatelliteBBoxForAspectRatio(..., 1.0)."""
    width_m = (bbox["lon_max"] - bbox["lon_min"]) * bbox["meters_per_lon"]
    height_m = (bbox["lat_max"] - bbox["lat_min"]) * bbox["meters_per_lat"]
    center_lon = (bbox["lon_min"] + bbox["lon_max"]) * 0.5
    center_lat = (bbox["lat_min"] + bbox["lat_max"]) * 0.5
    side_m = max(width_m, height_m, 200.0)
    half_lon = (side_m * 0.5) / bbox["meters_per_lon"]
    half_lat = (side_m * 0.5) / bbox["meters_per_lat"]
    return {
        "lon_min": center_lon - half_lon,
        "lon_max": center_lon + half_lon,
        "lat_min": center_lat - half_lat,
        "lat_max": center_lat + half_lat,
    }


def _lon_to_tile_x(lon: float, z: int) -> int:
    return int(math.floor((lon + 180.0) / 360.0 * (1 << z)))


def _lat_to_tile_y(lat: float, z: int) -> int:
    r = math.radians(lat)
    return int(math.floor((1.0 - math.log(math.tan(r) + 1.0 / math.cos(r)) / math.pi) / 2.0 * (1 << z)))


def _tile_x_to_lon(x: int, z: int) -> float:
    return x / float(1 << z) * 360.0 - 180.0


def _tile_y_to_lat(y: int, z: int) -> float:
    n = math.pi - 2.0 * math.pi * y / float(1 << z)
    return math.degrees(math.atan(0.5 * (math.exp(n) - math.exp(-n))))


def _http_get_bytes(url: str, timeout: float = 15.0, retries: int = 2) -> Optional[bytes]:
    ctx = _get_ssl_context()
    for attempt in range(retries + 1):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=timeout, context=ctx) as resp:
                if resp.status == 200:
                    return resp.read()
        except urllib.error.HTTPError as e:
            if e.code in (429, 500, 502, 503, 504) and attempt < retries:
                time.sleep(0.75 * (attempt + 1))
                continue
            return None
        except Exception:
            if attempt < retries:
                time.sleep(0.5 * (attempt + 1))
                continue
            return None
    return None


def _is_valid_elevation_grid(heights: list) -> bool:
    if not heights:
        return False
    valid = [h for h in heights if math.isfinite(h) and -500.0 <= h <= 9000.0]
    if len(valid) < len(heights) * 0.5:
        return False
    return (max(valid) - min(valid)) >= 0.5


def _fetch_usgs_elevation(bbox: dict, width: int, height: int) -> Optional[dict]:
    bbox_str = f"{bbox['lon_min']:.7f},{bbox['lat_min']:.7f},{bbox['lon_max']:.7f},{bbox['lat_max']:.7f}"
    url = (
        f"https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
        f"?bbox={bbox_str}&bboxSR=4326&size={width},{height}&imageSR=3857&format=bip&pixelType=F32&f=image"
    )
    raw = _http_get_bytes(url, timeout=15.0, retries=1)
    expected = width * height * 4
    if not raw or len(raw) < expected:
        return None
    heights = list(struct.unpack(f"<{width * height}f", raw[:expected]))
    if not _is_valid_elevation_grid(heights):
        return None
    return {
        "width": width,
        "height": height,
        "left_lon": bbox["lon_min"],
        "right_lon": bbox["lon_max"],
        "top_lat": bbox["lat_max"],
        "bottom_lat": bbox["lat_min"],
        "heights": heights,
    }


def _fetch_s3_terrarium_elevation(bbox: dict, width: int, height: int) -> Optional[dict]:
    if not HAS_PIL:
        return None

    # Zoom 13 or 14 keeps tile count small (1-4 tiles) with ~10-20 m terrain resolution
    z = 14
    min_tx = _lon_to_tile_x(bbox["lon_min"], z)
    max_tx = _lon_to_tile_x(bbox["lon_max"], z)
    min_ty = _lat_to_tile_y(bbox["lat_max"], z)
    max_ty = _lat_to_tile_y(bbox["lat_min"], z)
    if (max_tx - min_tx + 1) > 4 or (max_ty - min_ty + 1) > 4:
        z = 13
        min_tx = _lon_to_tile_x(bbox["lon_min"], z)
        max_tx = _lon_to_tile_x(bbox["lon_max"], z)
        min_ty = _lat_to_tile_y(bbox["lat_max"], z)
        max_ty = _lat_to_tile_y(bbox["lat_min"], z)

    nx = max_tx - min_tx + 1
    ny = max_ty - min_ty + 1
    if nx > 6 or ny > 6:
        return None

    full_w = nx * 256
    full_h = ny * 256
    mosaic = Image.new("RGB", (full_w, full_h))
    any_tile = False

    for ty in range(min_ty, max_ty + 1):
        for tx in range(min_tx, max_tx + 1):
            url = f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{tx}/{ty}.png"
            png_bytes = _http_get_bytes(url, timeout=12.0, retries=1)
            if not png_bytes:
                continue
            try:
                tile_img = Image.open(io.BytesIO(png_bytes)).convert("RGB")
                mosaic.paste(tile_img, ((tx - min_tx) * 256, (ty - min_ty) * 256))
                any_tile = True
            except Exception:
                continue

    if not any_tile:
        return None

    left_lon = _tile_x_to_lon(min_tx, z)
    right_lon = _tile_x_to_lon(max_tx + 1, z)
    top_lat = _tile_y_to_lat(min_ty, z)
    bottom_lat = _tile_y_to_lat(max_ty + 1, z)

    # Crop mosaic to course bbox and resample to target width x height
    u0 = max(0.0, min(1.0, (bbox["lon_min"] - left_lon) / max(1e-9, right_lon - left_lon)))
    u1 = max(0.0, min(1.0, (bbox["lon_max"] - left_lon) / max(1e-9, right_lon - left_lon)))
    v0 = max(0.0, min(1.0, (top_lat - bbox["lat_max"]) / max(1e-9, top_lat - bottom_lat)))
    v1 = max(0.0, min(1.0, (top_lat - bbox["lat_min"]) / max(1e-9, top_lat - bottom_lat)))
    if u1 <= u0 or v1 <= v0:
        return None

    crop_box = (
        int(math.floor(u0 * full_w)),
        int(math.floor(v0 * full_h)),
        max(int(math.ceil(u1 * full_w)), int(math.floor(u0 * full_w)) + 1),
        max(int(math.ceil(v1 * full_h)), int(math.floor(v0 * full_h)) + 1),
    )
    cropped = mosaic.crop(crop_box).resize((width, height), Image.BILINEAR)
    pixels = cropped.getdata()
    heights = [(r * 256.0 + g + b / 256.0) - 32768.0 for (r, g, b) in pixels]
    if not _is_valid_elevation_grid(heights):
        return None

    return {
        "width": width,
        "height": height,
        "left_lon": bbox["lon_min"],
        "right_lon": bbox["lon_max"],
        "top_lat": bbox["lat_max"],
        "bottom_lat": bbox["lat_min"],
        "heights": heights,
    }


def fetch_course_elevation(
    bbox: dict,
    width: int = DEFAULT_ELEV_WIDTH,
    height: int = DEFAULT_ELEV_HEIGHT,
) -> Optional[dict]:
    # Try USGS 3DEP first for US bounds, then S3 Terrarium globally
    in_us = 18.0 <= bbox["ref_lat"] <= 72.0 and -170.0 <= bbox["ref_lon"] <= -65.0
    if in_us:
        elev = _fetch_usgs_elevation(bbox, width, height)
        if elev is not None:
            return elev
    return _fetch_s3_terrarium_elevation(bbox, width, height)


def fetch_course_aerial(
    sat_bbox: dict,
    size: int = DEFAULT_AERIAL_SIZE,
    webp_quality: int = DEFAULT_AERIAL_WEBP_QUALITY,
) -> Optional[dict]:
    bbox_param = f"{sat_bbox['lon_min']!r},{sat_bbox['lat_min']!r},{sat_bbox['lon_max']!r},{sat_bbox['lat_max']!r}"
    req_format = "png" if HAS_PIL else "jpg"
    meta_url = (
        f"https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/export"
        f"?bbox={bbox_param}&bboxSR=4326&imageSR=4326&size={size},{size}"
        f"&adjustAspectRatio=false&f=json&format={req_format}"
    )
    meta_bytes = _http_get_bytes(meta_url, timeout=15.0, retries=2)
    if not meta_bytes:
        return None

    try:
        meta = json.loads(meta_bytes.decode("utf-8"))
        href = meta.get("href", "")
        extent = meta.get("extent") or {}
        sr = extent.get("spatialReference") or {}
        wkid = int(sr.get("wkid", 0))
        if not href or wkid not in (4326, 4269):
            return None
        lon_min = float(extent["xmin"])
        lat_min = float(extent["ymin"])
        lon_max = float(extent["xmax"])
        lat_max = float(extent["ymax"])
        if lon_max <= lon_min or lat_max <= lat_min:
            return None
    except Exception:
        return None

    if href.startswith("/"):
        href = "https://services.arcgisonline.com" + href
    img_raw = _http_get_bytes(href, timeout=20.0, retries=2)
    if not img_raw:
        return None

    if HAS_PIL:
        try:
            im = Image.open(io.BytesIO(img_raw)).convert("RGB")
            if im.width != size or im.height != size:
                im = im.resize((size, size), Image.LANCZOS)
            out = io.BytesIO()
            im.save(out, format="WEBP", quality=webp_quality, method=6)
            img_bytes = out.getvalue()
            fmt = IMAGE_FORMAT_WEBP
        except Exception:
            img_bytes = img_raw
            fmt = detect_image_format(img_raw)
    else:
        img_bytes = img_raw
        fmt = detect_image_format(img_raw)

    return {
        "lon_min": lon_min,
        "lat_min": lat_min,
        "lon_max": lon_max,
        "lat_max": lat_max,
        "image_format": fmt,
        "image_bytes": img_bytes,
    }


def _process_single_course_assets(
    gz_path: str,
    skip_existing: bool = True,
    elev_size: int = DEFAULT_ELEV_WIDTH,
    aerial_size: int = DEFAULT_AERIAL_SIZE,
    webp_quality: int = DEFAULT_AERIAL_WEBP_QUALITY,
) -> tuple:
    assets_path = gz_path[:-len(".json.gz")] + ".assets"
    if skip_existing and os.path.exists(assets_path) and os.path.getsize(assets_path) > 64:
        return ("skipped", os.path.getsize(assets_path))

    try:
        with gzip.open(gz_path, "rt", encoding="utf-8") as fh:
            osm_data = json.load(fh)
    except Exception:
        return ("failed", 0)

    bbox = compute_course_bbox_from_osm_json(osm_data)
    if bbox is None:
        return ("failed", 0)

    sat_bbox = get_square_satellite_bbox(bbox)
    elevation = fetch_course_elevation(bbox, width=elev_size, height=elev_size)
    aerial = fetch_course_aerial(sat_bbox, size=aerial_size, webp_quality=webp_quality)

    if elevation is None and aerial is None:
        return ("failed", 0)

    encoded = encode_course_assets(elevation=elevation, aerial=aerial)
    tmp_path = assets_path + ".tmp"
    with open(tmp_path, "wb") as out_f:
        out_f.write(encoded)
    os.replace(tmp_path, assets_path)
    return ("downloaded", len(encoded))


def populate_cached_assets_for_directory(
    cache_dir: str,
    max_workers: int = 6,
    skip_existing: bool = True,
    elev_size: int = DEFAULT_ELEV_WIDTH,
    aerial_size: int = DEFAULT_AERIAL_SIZE,
    webp_quality: int = DEFAULT_AERIAL_WEBP_QUALITY,
    log_fn: Optional[Callable[[str], None]] = print,
) -> dict:
    if not os.path.isdir(cache_dir):
        return {"total": 0, "downloaded": 0, "skipped": 0, "failed": 0, "total_bytes": 0}

    gz_files = sorted(
        os.path.join(cache_dir, f)
        for f in os.listdir(cache_dir)
        if f.endswith(".json.gz")
    )
    total = len(gz_files)
    if total == 0:
        return {"total": 0, "downloaded": 0, "skipped": 0, "failed": 0, "total_bytes": 0}

    if log_fn:
        log_fn(
            f"Fetching compressed elevation ({elev_size}x{elev_size}) & aerial ({aerial_size}x{aerial_size} WebP Q{webp_quality}) "
            f"for {total} cached courses (workers={max_workers}, skip_existing={skip_existing})..."
        )
        if not HAS_PIL:
            log_fn("Warning: Pillow (PIL) not installed; WebP compression and S3 Terrarium fallback disabled. Install 'Pillow' for best compression.")

    downloaded = 0
    skipped = 0
    failed = 0
    total_bytes = 0
    completed = 0
    start_t = time.time()

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, max_workers)) as pool:
        futures = {
            pool.submit(
                _process_single_course_assets,
                gz_path,
                skip_existing,
                elev_size,
                aerial_size,
                webp_quality,
            ): gz_path
            for gz_path in gz_files
        }
        for fut in concurrent.futures.as_completed(futures):
            status, nbytes = fut.result()
            completed += 1
            total_bytes += nbytes
            if status == "downloaded":
                downloaded += 1
            elif status == "skipped":
                skipped += 1
            else:
                failed += 1

            if log_fn and (completed % 100 == 0 or completed == total):
                elapsed = max(0.1, time.time() - start_t)
                rate = completed / elapsed
                log_fn(
                    f"  Assets progress: {completed}/{total} "
                    f"(downloaded={downloaded}, skipped={skipped}, failed={failed}, "
                    f"size={total_bytes / (1024 * 1024):.1f} MB, {rate:.1f} courses/s)"
                )

    return {
        "total": total,
        "downloaded": downloaded,
        "skipped": skipped,
        "failed": failed,
        "total_bytes": total_bytes,
    }


def enforce_max_cached_courses(
    cache_dir: str,
    catalog_path: str,
    max_total_courses: int,
    slugify_fn: Callable[[str], str],
    priority_fn: Callable[[dict], tuple],
    log_fn: Optional[Callable[[str], None]] = print,
) -> dict:
    """Enforce a global cap on cached courses by keeping highest-priority courses and pruning excess + orphan .assets."""
    if not os.path.isdir(cache_dir):
        return {"kept": 0, "pruned_courses": 0, "pruned_orphans": 0}

    gz_slugs = sorted(
        f[:-len(".json.gz")]
        for f in os.listdir(cache_dir)
        if f.endswith(".json.gz")
    )

    pruned_courses = 0
    if max_total_courses > 0 and len(gz_slugs) > max_total_courses:
        catalog_by_slug = {}
        if catalog_path and os.path.exists(catalog_path):
            try:
                with open(catalog_path, "r", encoding="utf-8") as fh:
                    for entry in json.load(fh):
                        s = slugify_fn(entry.get("name", ""))
                        if s:
                            prev = catalog_by_slug.get(s)
                            if prev is None or priority_fn(entry) < priority_fn(prev):
                                catalog_by_slug[s] = entry
            except Exception:
                pass

        def _slug_sort_key(slug: str):
            meta = catalog_by_slug.get(slug)
            if meta is not None:
                return (0, priority_fn(meta), slug)
            return (1, (True, 0.0, 2, 0, slug), slug)

        ranked = sorted(gz_slugs, key=_slug_sort_key)
        keep_set = set(ranked[:max_total_courses])
        remove_list = ranked[max_total_courses:]

        for slug in remove_list:
            for ext in (".json.gz", ".assets"):
                p = os.path.join(cache_dir, slug + ext)
                if os.path.exists(p):
                    try:
                        os.remove(p)
                    except OSError:
                        pass
            pruned_courses += 1

        if log_fn:
            log_fn(
                f"Enforced global cache cap ({max_total_courses}): kept {len(keep_set)} highest-priority courses, "
                f"pruned {pruned_courses} excess courses."
            )
    else:
        keep_set = set(gz_slugs)

    # Clean up any orphan .assets files whose .json.gz does not exist
    pruned_orphans = 0
    for f in os.listdir(cache_dir):
        if f.endswith(".assets"):
            slug = f[:-len(".assets")]
            if slug not in keep_set:
                try:
                    os.remove(os.path.join(cache_dir, f))
                    pruned_orphans += 1
                except OSError:
                    pass

    return {"kept": len(keep_set), "pruned_courses": pruned_courses, "pruned_orphans": pruned_orphans}
