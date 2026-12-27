extends SceneTree

## Targeted unit tests for Hyperreal Grass & Sand (v2) upgrade:
##   - Default tier is 'Hyperreal (v2)' with 'Classic (v1)' fallback support
##   - Baked 2K raked silica sand PBR set exists & uses VRAM compression + mipmaps
##   - All upgraded shaders load & expose hyperreal_turf_v2 / biome_sand_tint
##   - Multi-hole MowerLayGenerator computes distinct per-hole stripe orientations
##   - GPUComputeTurf tuft meshes carry ARRAY_COLOR metadata without extra vertices

const RangeSettingsScript = preload("res://Utils/Settings/range_settings.gd")
const MobilePerformance = preload("res://Utils/mobile_performance.gd")
const MowerLayGenerator = preload("res://HighFidelity/Terrain/mower_lay_generator.gd")
const GPUComputeTurfScript = preload("res://HighFidelity/Foliage/gpu_compute_turf.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING HYPERREAL TURF & SAND (V2) TESTS             ")
	print("=======================================================")

	# 1. Settings & fallback default
	var rs = RangeSettingsScript.new()
	_check(rs.settings.has("ultra_turf_sand_tier"), "RangeSettings must register ultra_turf_sand_tier")
	_check(str(rs.settings["ultra_turf_sand_tier"].value) == "Hyperreal (v2)", "Default ultra_turf_sand_tier must be 'Hyperreal (v2)'")
	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null and gs.range_settings.settings.has("ultra_turf_sand_tier"):
		var prev_sup := bool(gs.suppress_save)
		var prev_val := str(gs.range_settings.settings["ultra_turf_sand_tier"].value)
		gs.suppress_save = true
		gs.range_settings.settings["ultra_turf_sand_tier"].value = "Hyperreal (v2)"
		_check(MobilePerformance.is_hyperreal_turf_sand_requested(), "is_hyperreal_turf_sand_requested() must be true for 'Hyperreal (v2)'")
		gs.range_settings.settings["ultra_turf_sand_tier"].value = "Classic (v1)"
		_check(not MobilePerformance.is_hyperreal_turf_sand_requested(), "is_hyperreal_turf_sand_requested() must be false for 'Classic (v1)'")
		gs.range_settings.settings["ultra_turf_sand_tier"].value = prev_val
		gs.suppress_save = prev_sup
	else:
		_check(MobilePerformance.is_hyperreal_turf_sand_requested(), "Default is_hyperreal_turf_sand_requested() must be true")

	# 2. Baked 2K raked silica sand PBR set + VRAM-compressed import params
	var sand_dir := "res://UltraAssets/materials_v2/bunker_raked_silica"
	for fn in ["albedo.png", "normal.png", "orm.png"]:
		var full := sand_dir.path_join(fn)
		_check(FileAccess.file_exists(full), "Missing baked sand texture: " + full)
		var imp := full + ".import"
		_check(FileAccess.file_exists(imp), "Missing .import sidecar: " + imp)
		if FileAccess.file_exists(imp):
			var txt := FileAccess.get_file_as_string(imp)
			_check(txt.contains("compress/mode=2"), fn + " must use VRAM compression (compress/mode=2)")
			_check(txt.contains("mipmaps/generate=true"), fn + " must enable mipmaps (mipmaps/generate=true)")
			if fn == "normal.png":
				_check(txt.contains("compress/normal_map=1"), "normal.png must set compress/normal_map=1")
	var sand_set: Dictionary = MobilePerformance._load_v2_sand_set()
	_check(sand_set.get("albedo") is Texture2D and sand_set.get("normal") is Texture2D and sand_set.get("orm") is Texture2D, "MobilePerformance._load_v2_sand_set() must return all 3 textures")

	# 3. Shaders compile & expose v2 controls
	for sp in [
		"res://Courses/Environments/shaders/terrain_splat_ultra.gdshader",
		"res://Courses/Environments/shaders/bunker_ultra.gdshader",
		"res://Courses/Environments/shaders/bunker_lip_ultra.gdshader",
		"res://HighFidelity/Foliage/shaders/turf_gpu_blades.gdshader",
	]:
		var sh := load(sp) as Shader
		_check(sh != null and not sh.code.is_empty(), "Shader must load: " + sp)
		_check(sh != null and sh.code.contains("hyperreal_turf_v2"), "Shader must expose hyperreal_turf_v2: " + sp)
		if sp.contains("terrain_splat_ultra") or sp.contains("bunker_"):
			_check(sh != null and sh.code.contains("biome_sand_tint"), "Shader must expose biome_sand_tint: " + sp)

	# 4. Multi-hole MowerLayGenerator produces distinct orientations for orthogonal holes
	var sz := 128
	var img_a := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_b := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img_a.fill(Color(0.0, 0.90, 0.0, 0.0)) # Deep inside fairway interior (+4.8m, past 3.2m collar!)
	img_b.fill(Color(0.0, 0.0, 0.0, 0.0))
	var holes := [
		[Vector2(-35, 25), Vector2(-35, -25)], # Vertical (north)
		[Vector2(10, 0), Vector2(55, 0)],      # Horizontal (east)
	]
	var out_rg: Image = MowerLayGenerator.bake_multi_hole_from_sdf_images(img_a, img_b, Vector4(-60, -40, 120, 80), holes, sz)
	_check(out_rg != null and out_rg.get_format() == Image.FORMAT_RG8, "Multi-hole mower lay must emit RG8 image")
	if out_rg != null:
		var c_vert := out_rg.get_pixel(26, sz / 2)   # Near hole 1 (x=-35)
		var c_horiz := out_rg.get_pixel(98, sz / 2)  # Near hole 2 (x=+32)
		var v_vert := Vector2(c_vert.r * 2.0 - 1.0, c_vert.g * 2.0 - 1.0)
		var v_horiz := Vector2(c_horiz.r * 2.0 - 1.0, c_horiz.g * 2.0 - 1.0)
		_check(absf(v_vert.y) > 0.25 and absf(v_horiz.x) > 0.25, "Multi-hole mower lay must align stripes per hole (got vert=%s horiz=%s)" % [str(v_vert), str(v_horiz)])

	# 5. GPUComputeTurf tuft meshes preserve vertex counts & carry ARRAY_COLOR metadata
	var turf = GPUComputeTurfScript.new()
	var m0: ArrayMesh = turf.call("_build_curved_tuft_mesh", 5, 2, 0.026, 0.009, 101)
	var arr0 := m0.surface_get_arrays(0)
	_check((arr0[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == 25, "LOD0 tuft must keep exactly 25 verts")
	_check(arr0[Mesh.ARRAY_COLOR] is PackedColorArray and (arr0[Mesh.ARRAY_COLOR] as PackedColorArray).size() == 25, "LOD0 tuft must carry 25 ARRAY_COLOR metadata entries")
	var cols0 := arr0[Mesh.ARRAY_COLOR] as PackedColorArray
	_check(cols0[0].g > 0.5 and cols0[cols0.size() - 1].g < 0.5, "Tuft blade 0 must be flagged as seed-stalk candidate (COLOR.g)")
	turf.free()

	# 6. Smooth 360° bunker lip upgrade & opaque shader invariant
	var uce_script = load("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
	_check(uce_script != null and uce_script.has_method("upgrade_bunker_lip_strips_v2"), "UltraCourseEnhancer must expose upgrade_bunker_lip_strips_v2")
	if uce_script != null:
		var test_sq := PackedVector2Array([
			Vector2(10, 10), Vector2(15, 10), Vector2(20, 10), Vector2(20, 15),
			Vector2(20, 20), Vector2(15, 20), Vector2(10, 20), Vector2(10, 15),
		])
		var empty_greens: Array[Vector2] = []
		var test_mesh: ArrayMesh = uce_script.call("_build_smooth_bunker_lip_mesh_6ring", test_sq, {}, empty_greens, null)
		_check(test_mesh != null and test_mesh.get_aabb().size.x > 8.0 and test_mesh.get_aabb().size.z > 8.0, "Smooth 6-ring bunker lip mesh must preserve world XZ footprint (got %s)" % str(test_mesh.get_aabb() if test_mesh else AABB()))
		if test_mesh != null:
			var t_norms: PackedVector3Array = test_mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
			_check(t_norms.size() == 48 and t_norms[2].y > 0.25, "Smooth 6-ring bunker lip brow normals must point upward (+Y), got %s" % str(t_norms[2] if t_norms.size() > 2 else Vector3.ZERO))
	var lip_sh := load("res://Courses/Environments/shaders/bunker_lip_ultra.gdshader") as Shader
	_check(lip_sh != null and lip_sh.code.contains("depth_draw_opaque") and not lip_sh.code.contains("blend_mix"), "bunker_lip_ultra.gdshader must render opaque without blend_mix")

	# 7. Classic v3 trees manifest untouched
	_check(FileAccess.file_exists("res://UltraAssets/trees/tree_manifest.json"), "Classic v3 tree manifest must remain untouched")

	if _failures.is_empty():
		print("\nALL HYPERREAL TURF & SAND (V2) TESTS PASSED!")
		quit(0)
	else:
		print("\nHYPERREAL TURF & SAND (V2) TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)
