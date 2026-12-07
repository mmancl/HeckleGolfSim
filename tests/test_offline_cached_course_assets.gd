extends SceneTree

# Targeted test for offline cached course assets (HGCA v1 elevation + WebP aerial)

func _init() -> void:
	print("\n=======================================================")
	print("STARTING TEST: Offline Cached Course Assets (HGCA v1)")
	print("=======================================================")

	var loader_script = load("res://Courses/OsmMapLoader.cs")
	assert(loader_script != null, "OsmMapLoader.cs must load")
	var loader = loader_script.new()
	assert(loader != null, "OsmMapLoader instance must be created")

	# 1. C# encode/decode round-trip & compression test
	print("\n--- Test 1: C# CachedCourseAssets 128x128 elevation + WebP aerial round-trip ---")
	var rt: Dictionary = loader.call("VerifyCachedAssetsRoundTrip", 128, 128)
	print("  Round-trip result: ", rt)
	assert(rt.get("has_elevation", false) == true, "Decoded assets must contain elevation")
	assert(rt.get("has_aerial", false) == true, "Decoded assets must contain aerial imagery")
	assert(rt.get("aerial_decoded_ok", false) == true, "WebP aerial image must decode cleanly")
	var max_err: float = float(rt.get("max_elev_error_m", 999.0))
	assert(max_err >= 0.0 and max_err <= 0.055, "Elevation quantization error must be <= 0.055m, got: %f" % max_err)
	var encoded_bytes: int = int(rt.get("encoded_bytes", 999999))
	var raw_elev_bytes: int = int(rt.get("raw_elev_bytes", 1))
	assert(encoded_bytes < raw_elev_bytes / 3, "Compressed assets (%d B) should be < 1/3 of raw float32 elevation (%d B)" % [encoded_bytes, raw_elev_bytes])
	print("  PASS: Compressed %d B -> %d B, max elevation error = %.4f m." % [raw_elev_bytes, encoded_bytes, max_err])

	# 2. Cross-language interoperability: verify Python-encoded .assets loads in C# OsmMapLoader
	print("\n--- Test 2: Cross-language Python -> C# .assets loading ---")
	var test_slug = "unit_test_offline_cached_assets_course"
	var cache_dir = ProjectSettings.globalize_path("user://cached_geometry")
	DirAccess.make_dir_recursive_absolute(cache_dir)
	var asset_path = cache_dir.path_join(test_slug + ".assets")

	var py_code = (
		"import sys, os; "
		+ "sys.path.insert(0, os.path.abspath('scripts/tools')); "
		+ "import course_assets_cache as cac; "
		+ "elev = {'width': 16, 'height': 16, 'left_lon': -121.96, 'right_lon': -121.93, 'top_lat': 36.58, 'bottom_lat': 36.56, 'heights': [50.0 + i * 0.25 for i in range(256)]}; "
		+ "aerial = {'lon_min': -121.96, 'lat_min': 36.56, 'lon_max': -121.93, 'lat_max': 36.58, 'image_format': cac.IMAGE_FORMAT_WEBP, 'image_bytes': b'RIFF\\x24\\x00\\x00\\x00WEBPVP8 ' + b'\\x00' * 32}; "
		+ "open(r'" + asset_path + "', 'wb').write(cac.encode_course_assets(elev, aerial))"
	)
	var output = []
	var py_exit = OS.execute("python", ["-c", py_code], output, true)
	assert(py_exit == 0, "Python HGCA encoder failed: %s" % str(output))

	var inspected: Dictionary = loader.call("InspectCachedAssetsForCourse", "Unit Test Offline Cached Assets Course", 36.57, -121.945)
	print("  Inspected Python-generated .assets in C#: ", inspected)
	assert(inspected.get("found", false) == true, "C# OsmMapLoader must discover Python-generated .assets file")
	assert(inspected.get("has_elevation", false) == true, "C# must decode Python-encoded elevation")
	assert(inspected.get("has_aerial", false) == true, "C# must decode Python-encoded aerial")
	assert(int(inspected.get("elev_width", 0)) == 16, "Elevation width should be 16")
	assert(int(inspected.get("elev_height", 0)) == 16, "Elevation height should be 16")
	assert(int(inspected.get("aerial_format", 0)) == 1, "Aerial format should be WebP (1)")
	print("  PASS: Python-encoded .assets decoded cleanly by C# OsmMapLoader!")

	# Cleanup temporary test file
	if FileAccess.file_exists("user://cached_geometry/" + test_slug + ".assets"):
		DirAccess.remove_absolute(asset_path)

	loader.free()
	print("\nALL OFFLINE CACHED COURSE ASSETS TESTS PASSED!")
	quit(0)
