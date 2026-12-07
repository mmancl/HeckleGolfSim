import gzip
import json
import math
import os
import sys
import tempfile
import unittest
from unittest import mock

TOOLS_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "scripts", "tools"))
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

import course_assets_cache as cac


class TestCourseAssetsCache(unittest.TestCase):
    def test_encode_decode_roundtrip_and_compression(self):
        w, h = 128, 128
        heights = [
            120.5 + 22.0 * math.sin(x * 0.08) + 11.5 * math.cos(y * 0.09)
            for y in range(h)
            for x in range(w)
        ]
        elev_in = {
            "width": w,
            "height": h,
            "left_lon": -121.96,
            "right_lon": -121.93,
            "top_lat": 36.58,
            "bottom_lat": 36.56,
            "heights": heights,
        }
        # Minimal fake WebP header (RIFF....WEBP)
        fake_webp = b"RIFF\x24\x00\x00\x00WEBPVP8 " + (b"\x01\x02\x03\x04" * 16)
        aerial_in = {
            "lon_min": -121.965,
            "lat_min": 36.555,
            "lon_max": -121.925,
            "lat_max": 36.585,
            "image_format": cac.IMAGE_FORMAT_WEBP,
            "image_bytes": fake_webp,
        }

        encoded = cac.encode_course_assets(elevation=elev_in, aerial=aerial_in)
        self.assertTrue(encoded.startswith(b"HGCA"))

        # Raw float32 elevation alone is 64 KB; compressed container should be much smaller
        raw_elev_bytes = w * h * 4
        self.assertLess(len(encoded), raw_elev_bytes // 3)

        decoded = cac.decode_course_assets(encoded)
        self.assertIsNotNone(decoded)
        self.assertIsNotNone(decoded["elevation"])
        self.assertIsNotNone(decoded["aerial"])

        dec_e = decoded["elevation"]
        self.assertEqual(dec_e["width"], w)
        self.assertEqual(dec_e["height"], h)
        self.assertAlmostEqual(dec_e["left_lon"], elev_in["left_lon"], places=6)
        self.assertAlmostEqual(dec_e["top_lat"], elev_in["top_lat"], places=6)

        max_err = max(abs(a - b) for a, b in zip(heights, dec_e["heights"]))
        self.assertLessEqual(max_err, 0.055)  # <= half of 10cm step

        dec_a = decoded["aerial"]
        self.assertEqual(dec_a["image_format"], cac.IMAGE_FORMAT_WEBP)
        self.assertEqual(dec_a["image_bytes"], fake_webp)
        self.assertAlmostEqual(dec_a["lon_min"], aerial_in["lon_min"], places=6)
        self.assertAlmostEqual(dec_a["lat_max"], aerial_in["lat_max"], places=6)

    def test_compute_bbox_and_square_satellite_bbox(self):
        osm = {
            "elements": [
                {"type": "node", "id": 1, "lat": 36.565, "lon": -121.950},
                {"type": "node", "id": 2, "lat": 36.572, "lon": -121.940},
                {"type": "way", "id": 10, "nodes": [1, 2], "tags": {"golf": "fairway"}},
            ]
        }
        bbox = cac.compute_course_bbox_from_osm_json(osm)
        self.assertIsNotNone(bbox)
        self.assertLess(bbox["lat_min"], 36.565)
        self.assertGreater(bbox["lat_max"], 36.572)
        sat = cac.get_square_satellite_bbox(bbox)
        w_m = (sat["lon_max"] - sat["lon_min"]) * bbox["meters_per_lon"]
        h_m = (sat["lat_max"] - sat["lat_min"]) * bbox["meters_per_lat"]
        self.assertAlmostEqual(w_m, h_m, delta=1.0)

    def test_enforce_max_cached_courses_and_orphan_cleanup(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache_dir = os.path.join(tmp, "cache")
            os.makedirs(cache_dir)
            catalog_path = os.path.join(tmp, "catalog.json")

            courses = [
                {"name": "Pebble Beach Golf Links", "is_pga_tour": True, "rating": 5.0, "hole_count": 18},
                {"name": "Top Rated Club", "is_pga_tour": False, "rating": 4.8, "hole_count": 18},
                {"name": "Local 9 Hole", "is_pga_tour": False, "rating": 3.0, "hole_count": 9},
                {"name": "Unrated Course", "is_pga_tour": False, "rating": 0.0, "hole_count": 9},
            ]
            with open(catalog_path, "w", encoding="utf-8") as fh:
                json.dump(courses, fh)

            def slugify(name):
                return "".join(ch if ch.isalnum() else "_" for ch in name.lower()).strip("_")

            def priority(c):
                return (not bool(c.get("is_pga_tour")), -float(c.get("rating", 0.0)), 0 if c.get("hole_count") == 18 else 1, c.get("name", ""))

            for c in courses:
                s = slugify(c["name"])
                with gzip.open(os.path.join(cache_dir, f"{s}.json.gz"), "wb") as f:
                    f.write(b"{}")
                with open(os.path.join(cache_dir, f"{s}.assets"), "wb") as f:
                    f.write(b"HGCA\x01\x00\x00\x00")

            # Add an orphan .assets file
            with open(os.path.join(cache_dir, "orphan_course.assets"), "wb") as f:
                f.write(b"HGCA\x01\x00\x00\x00")

            stats = cac.enforce_max_cached_courses(
                cache_dir=cache_dir,
                catalog_path=catalog_path,
                max_total_courses=2,
                slugify_fn=slugify,
                priority_fn=priority,
                log_fn=None,
            )
            self.assertEqual(stats["kept"], 2)
            self.assertEqual(stats["pruned_courses"], 2)
            self.assertEqual(stats["pruned_orphans"], 1)

            remaining = sorted(os.listdir(cache_dir))
            self.assertIn("pebble_beach_golf_links.json.gz", remaining)
            self.assertIn("pebble_beach_golf_links.assets", remaining)
            self.assertIn("top_rated_club.json.gz", remaining)
            self.assertIn("top_rated_club.assets", remaining)
            self.assertNotIn("local_9_hole.json.gz", remaining)
            self.assertNotIn("local_9_hole.assets", remaining)
            self.assertNotIn("orphan_course.assets", remaining)

    def test_populate_cached_assets_skips_existing(self):
        with tempfile.TemporaryDirectory() as tmp:
            gz_path = os.path.join(tmp, "sample_course.json.gz")
            osm = {
                "version": 0.6,
                "supplemented_roads_buildings": True,
                "elements": [
                    {"type": "node", "id": 1, "lat": 36.565, "lon": -121.950},
                    {"type": "node", "id": 2, "lat": 36.572, "lon": -121.940},
                    {"type": "way", "id": 10, "nodes": [1, 2], "tags": {"golf": "fairway"}},
                ],
            }
            with gzip.open(gz_path, "wt", encoding="utf-8") as fh:
                json.dump(osm, fh)

            fake_elev = {
                "width": 16,
                "height": 16,
                "left_lon": -121.96,
                "right_lon": -121.93,
                "top_lat": 36.58,
                "bottom_lat": 36.56,
                "heights": [10.0 + i * 0.1 for i in range(256)],
            }
            fake_aerial = {
                "lon_min": -121.96,
                "lat_min": 36.56,
                "lon_max": -121.93,
                "lat_max": 36.58,
                "image_format": cac.IMAGE_FORMAT_WEBP,
                "image_bytes": b"RIFF\x24\x00\x00\x00WEBPVP8 " + (b"\xaa" * 64),
            }

            with mock.patch.object(cac, "fetch_course_elevation", return_value=fake_elev) as m_elev, \
                 mock.patch.object(cac, "fetch_course_aerial", return_value=fake_aerial) as m_aer:
                res1 = cac.populate_cached_assets_for_directory(tmp, max_workers=1, skip_existing=True, log_fn=None)
                self.assertEqual(res1["downloaded"], 1)
                self.assertEqual(res1["skipped"], 0)
                self.assertEqual(m_elev.call_count, 1)
                self.assertEqual(m_aer.call_count, 1)

                # Second run with skip_existing=True should skip without calling network
                res2 = cac.populate_cached_assets_for_directory(tmp, max_workers=1, skip_existing=True, log_fn=None)
                self.assertEqual(res2["downloaded"], 0)
                self.assertEqual(res2["skipped"], 1)
                self.assertEqual(m_elev.call_count, 1)
                self.assertEqual(m_aer.call_count, 1)


if __name__ == "__main__":
    unittest.main()
