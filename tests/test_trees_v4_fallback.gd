extends SceneTree

## Targeted unit tests for Hyperreal Trees (v4) side-by-side architecture:
##   - Default tier remains Classic (v3) untouched
##   - UltraPackManager v4 manifest, variant lookup, LOD0/1/2 mesh & 16x16 impostor loading
##   - Shaders foliage_ultra_v4.gdshader & trunk_ultra_v4.gdshader compile/load cleanly
##   - Automatic per-species fallback to Classic (v3) for non-v4 species (e.g., blue_spruce)
##   - Classic (v3) assets remain completely intact and unmodified

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const RangeSettingsScript = preload("res://Utils/Settings/range_settings.gd")
const FOLIAGE_V4_SHADER := "res://Courses/Environments/shaders/foliage_ultra_v4.gdshader"
const TRUNK_V4_SHADER := "res://Courses/Environments/shaders/trunk_ultra_v4.gdshader"
const FOLIAGE_V3_SHADER := "res://Courses/Environments/shaders/foliage_ultra.gdshader"
const TRUNK_V3_SHADER := "res://Courses/Environments/shaders/trunk_ultra.gdshader"

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING HYPERREAL TREES (V4) & FALLBACK TESTS        ")
	print("=======================================================")

	# 1. Default setting stays Classic (v3)
	var rs = RangeSettingsScript.new()
	_check(rs.settings.has("ultra_tree_tier"), "RangeSettings must register ultra_tree_tier")
	_check(str(rs.settings["ultra_tree_tier"].value) == "Classic (v3)", "Default ultra_tree_tier must be 'Classic (v3)'")
	_check(not UltraPackManager.is_hyperreal_trees_requested(), "Default is_hyperreal_trees_requested() must be false")

	# 2. Both v3 fallback and v4 shaders exist & load cleanly
	for sp in [FOLIAGE_V3_SHADER, TRUNK_V3_SHADER, FOLIAGE_V4_SHADER, TRUNK_V4_SHADER]:
		var sh := load(sp) as Shader
		_check(sh != null and not sh.code.is_empty(), "Shader failed to load: %s" % sp)

	# 3. Classic v3 manifest remains intact
	_check(FileAccess.file_exists("res://UltraAssets/trees/tree_manifest.json"), "Classic v3 manifest must remain intact")
	var v3_raw = JSON.parse_string(FileAccess.get_file_as_string("res://UltraAssets/trees/tree_manifest.json"))
	_check(v3_raw is Dictionary and int(v3_raw.get("asset_count", 0)) >= 36, "Classic v3 manifest must still have 36 assets")

	# 4. Hyperreal v4 manifest & vertical slice assets (3 flagship PNW species, 8 variants)
	UltraPackManager.reset_runtime_state_for_tests()
	var v4_assets := UltraPackManager.get_tree_assets_v4()
	_check(v4_assets.size() >= 8, "Expected >= 8 v4 vertical slice assets, got %d" % v4_assets.size())

	for sp in ["ponderosa_pine", "douglas_fir", "quaking_aspen"]:
		_check(UltraPackManager.has_tree_v4_for_species(sp), "v4 manifest missing species: %s" % sp)
		var vars := UltraPackManager.get_tree_v4_variants_for_species(sp)
		_check(vars.size() >= 2, "Expected >= 2 v4 silhouettes for %s, got %d" % [sp, vars.size()])
		var sample_id := vars[0]
		var m0 := UltraPackManager.load_tree_v4_lod_mesh(sample_id, 0)
		var m1 := UltraPackManager.load_tree_v4_lod_mesh(sample_id, 1)
		var m2 := UltraPackManager.load_tree_v4_lod_mesh(sample_id, 2)
		_check(m0 != null and m0.get_surface_count() >= 2, "%s LOD0 must load with trunk+foliage surfaces" % sample_id)
		_check(m1 != null and m1.get_surface_count() >= 2, "%s LOD1 must load with trunk+foliage surfaces" % sample_id)
		_check(m2 != null and m2.get_surface_count() >= 2, "%s LOD2 must load with trunk+foliage surfaces" % sample_id)
		if m0 != null:
			var found_fol := false
			var found_col := false
			for s in range(m0.get_surface_count()):
				var sn := str(m0.surface_get_name(s)).to_lower()
				if sn.contains("foliage"):
					found_fol = true
				var arr := m0.surface_get_arrays(s)
				if arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] is PackedColorArray:
					var cols := arr[Mesh.ARRAY_COLOR] as PackedColorArray
					if cols.size() > 0:
						found_col = true
			_check(found_fol, "%s LOD0 missing 'foliage' surface" % sample_id)
			_check(found_col, "%s LOD0 missing baked COLOR_0 AO/wind vertex attribute" % sample_id)
		var imp := UltraPackManager.load_tree_v4_impostor_data(sample_id)
		_check(not imp.is_empty(), "%s missing baked v4 impostor data" % sample_id)
		_check(int(imp.get("frames", 0)) == 16, "%s impostor frames expected 16, got %s" % [sample_id, str(imp.get("frames", 0))])
		_check(imp.get("albedo") is Texture2D and imp.get("normal") is Texture2D, "%s impostor textures failed to load" % sample_id)

	# 5. Per-species automatic fallback check (non-v4 species returns empty -> falls back to Classic v3)
	_check(not UltraPackManager.has_tree_v4_for_species("blue_spruce"), "blue_spruce should fall back to Classic v3 in Track A")
	_check(UltraPackManager.get_tree_v4_variants_for_species("blue_spruce").is_empty(), "blue_spruce v4 variant list should be empty")

	# 6. All v4 shared foliage & bark texture paths exist on disk
	for aid in v4_assets.keys():
		var spec: Dictionary = v4_assets[aid]
		var ftex: Dictionary = spec.get("foliage_textures", {})
		var btex: Dictionary = spec.get("bark_textures", {})
		for k in ["albedo", "normal", "roughness", "thickness", "ao"]:
			_check(FileAccess.file_exists(str(ftex.get(k, ""))), "%s missing foliage %s" % [aid, k])
		for k in ["albedo", "normal", "height", "roughness"]:
			_check(FileAccess.file_exists(str(btex.get(k, ""))), "%s missing bark %s" % [aid, k])

	if _failures.is_empty():
		print("\nALL HYPERREAL V4 & FALLBACK TESTS PASSED!")
		quit(0)
	else:
		print("\nHYPERREAL V4 TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)
