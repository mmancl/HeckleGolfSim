extends SceneTree

## Targeted unit tests for Phase 2 — 4K PBR Material Pack, Packed Noise LUTs,
## Anti-Glare Anisotropic Turf BRDF, Mower-Lay RG8 Field, Height-Interlocked Blending,
## Stochastic Hex-Tiling, 8-step POM, and Stripped Non-Physical Shader Hacks.

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const MowerLayGenerator = preload("res://HighFidelity/Terrain/mower_lay_generator.gd")
const MobilePerformance = preload("res://Utils/mobile_performance.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING PHASE 2 MATERIALS & SHADERS UNIT TESTS       ")
	print("=======================================================")

	_test_noise_luts()
	_test_shader_cleanup_and_features()
	_test_mower_lay_csharp_and_gdscript()
	_test_ultra_pack_material_loading()

	if _failures.is_empty():
		print("\nALL PHASE 2 MATERIAL TESTS PASSED!")
		quit(0)
	else:
		print("\nPHASE 2 MATERIAL TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _test_noise_luts() -> void:
	print("\n--- TEST 1: Packed seamless noise & derivative LUTs ---")
	for lut in [
		"res://Courses/Environments/ultra/luts/noise_macro_lut.png",
		"res://Courses/Environments/ultra/luts/noise_detail_lut.png",
		"res://Courses/Environments/ultra/luts/hex_noise_lut.png",
	]:
		_check(ResourceLoader.exists(lut), "LUT must exist: " + lut)
		var tex := load(lut) as Texture2D
		_check(tex != null and tex.get_width() >= 256, "LUT must load cleanly: " + lut)
	print("  PASS: Packed noise LUTs verified.")


func _strip_glsl_comments(code: String) -> String:
	var out := PackedStringArray()
	for line in code.split("\n"):
		var idx := line.find("//")
		out.append(line.substr(0, idx) if idx >= 0 else line)
	return "\n".join(out)


func _test_shader_cleanup_and_features() -> void:
	print("\n--- TEST 2: Ultra shaders compile cleanly with zero fake hacks ---")
	var shader_paths := [
		"res://Courses/Environments/shaders/terrain_splat_ultra.gdshader",
		"res://Courses/Environments/shaders/foliage_ultra.gdshader",
		"res://Courses/Environments/shaders/bunker_lip_ultra.gdshader",
		"res://Courses/Environments/shaders/bunker_ultra.gdshader",
		"res://Courses/Environments/shaders/cart_path_ultra.gdshader",
		"res://Courses/Environments/shaders/grass_blades_ultra.gdshader",
		"res://Courses/Environments/shaders/trunk_ultra.gdshader",
		"res://Courses/Environments/shaders/reeds_ultra.gdshader",
	]
	for sp in shader_paths:
		var sh := load(sp) as Shader
		_check(sh != null, "Shader must compile cleanly: " + sp)

	var t_src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader")
	# Change 2.1: dead PBR uniforms wired, height-interlocked blend, hex-tiling, packed LUTs
	for token in [
		"ao_rough", "ao_green", "ao_fairway", "ao_bunker", "ao_mulch",
		"roughness_tex_rough", "roughness_tex_green", "roughness_tex_fairway",
		"height_rough", "height_green", "height_fairway", "height_bunker", "height_mulch",
		"has_orm_pack", "sample_orm(", "sample_hex_hist(", "height_blend_contrast",
		"noise_macro_lut", "noise_detail_lut", "hex_noise_lut",
		"mower_lay_field", "apply_pom_8step(", "BACKLIGHT",
	]:
		_check(t_src.contains(token), "terrain_splat_ultra.gdshader missing required Phase 2 token: " + token)

	# Change 2.1 & 2.2: no gnoise, cloud_shade, relief_factor, bank_darkening, or fake additive translucency
	var frag_idx := t_src.find("void fragment()")
	var t_frag := _strip_glsl_comments(t_src.substr(frag_idx) if frag_idx >= 0 else t_src)
	for banned in ["gnoise(", "cloud_shade", "relief_factor", "bank_darkening", "grass_translucency", "aerial_haze_color"]:
		_check(not t_frag.contains(banned), "terrain_splat_ultra.gdshader fragment() must NOT contain banned hack: " + banned)

	var f_src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/foliage_ultra.gdshader")
	var f_frag := _strip_glsl_comments(f_src.substr(f_src.find("void fragment()")))
	for banned in ["gnoise(", "cloud_shade", "sun_tint", "aerial_haze_color"]:
		_check(not f_frag.contains(banned), "foliage_ultra.gdshader fragment() must NOT contain banned hack: " + banned)
	_check(f_src.contains("ALPHA_ANTIALIASING_EDGE"), "foliage_ultra.gdshader must preserve ALPHA_ANTIALIASING_EDGE")
	_check(f_src.contains("BACKLIGHT"), "foliage_ultra.gdshader must preserve BACKLIGHT SSS")

	for sp_name in ["bunker_ultra.gdshader", "cart_path_ultra.gdshader", "trunk_ultra.gdshader", "reeds_ultra.gdshader", "grass_blades_ultra.gdshader"]:
		var src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/" + sp_name)
		var fr := _strip_glsl_comments(src.substr(src.find("void fragment()")))
		_check(not fr.contains("cloud_shade"), sp_name + " fragment() must NOT bake cloud_shade")
		_check(not fr.contains("aerial_haze_color"), sp_name + " fragment() must NOT double-fog with aerial_haze_color")
		_check(not fr.contains("gnoise("), sp_name + " fragment() must NOT call analytic gnoise()")

	# Change 2.4: anti-glare roughness floors & specular clamp
	_check(t_src.contains("0.72), 0.72, 0.88") and t_src.contains("0.78), 0.78, 0.94") and t_src.contains("0.86), 0.86, 0.98"),
		"terrain_splat_ultra.gdshader must enforce anti-glare roughness floors (0.72 green / 0.78 fairway / 0.86 rough)")
	_check(t_src.contains("0.22)"), "terrain_splat_ultra.gdshader must clamp specular <= 0.22")

	# Verify bind_ultra_noise_luts sets LUT uniforms cleanly
	var tm := ShaderMaterial.new()
	tm.shader = load("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader") as Shader
	MobilePerformance.bind_ultra_noise_luts(tm)
	_check(tm.get_shader_parameter("noise_macro_lut") != null, "bind_ultra_noise_luts must bind noise_macro_lut")
	_check(tm.get_shader_parameter("noise_detail_lut") != null, "bind_ultra_noise_luts must bind noise_detail_lut")
	_check(tm.get_shader_parameter("hex_noise_lut") != null, "bind_ultra_noise_luts must bind hex_noise_lut")
	print("  PASS: All 8 Ultra shaders cleaned and verified.")


func _test_mower_lay_csharp_and_gdscript() -> void:
	print("\n--- TEST 3: C# & GDScript 1024x1024 RG8 Mower-Lay Direction Field ---")
	var loader_script = load("res://Courses/OsmMapLoader.cs")
	_check(loader_script != null, "OsmMapLoader.cs must load cleanly")
	if loader_script != null:
		var loader = loader_script.new()
		var res: Dictionary = loader.call("VerifyPhase2MowerLay")
		print("  VerifyPhase2MowerLay: ", res)
		_check(bool(res.get("ok", false)), "C# MowerLayFieldBuilder must produce alternating signed stripe directions")
		loader.free()

	# Also verify GDScript runtime fallback baker for cached Phase 1 courses
	var sz := 64
	var img_a := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_b := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img_a.fill(Color(0.75, 0.75, 0.0, 0.0)) # Inside green & fairway SDF
	img_b.fill(Color(0.0, 0.0, 0.0, 0.0))
	var out_rg := MowerLayGenerator.bake_from_sdf_images(img_a, img_b, Vector4(-20, -20, 40, 40), Vector2(0, -1), sz)
	_check(out_rg != null and out_rg.get_format() == Image.FORMAT_RG8, "MowerLayGenerator must emit Image.FORMAT_RG8")
	var found_pos := false
	var found_neg := false
	for x in range(sz):
		var c := out_rg.get_pixel(x, sz / 2)
		var lx := c.r * 2.0 - 1.0
		var ly := c.g * 2.0 - 1.0
		if lx > 0.3 or ly > 0.3:
			found_pos = true
		if lx < -0.3 or ly < -0.3:
			found_neg = true
	_check(found_pos and found_neg, "MowerLayGenerator must alternate + and - blade-lean passes across green")
	print("  PASS: C# and GDScript RG8 mower-lay generators verified.")


func _test_ultra_pack_material_loading() -> void:
	print("\n--- TEST 4: UltraPhotorealPackManager 12-surface 4K PBR loading ---")
	UltraPackManager.reset_runtime_state_for_tests()
	UltraPackManager.set_override_pack_path_for_tests("user://dlc/__nonexistent_phase2_test__.pck")
	_check(UltraPackManager.load_pbr_material_set("green_bentgrass").is_empty(),
		"Unmounted pack must return empty dict (clean High fallback)")
	UltraPackManager.reset_runtime_state_for_tests()

	var pck_path := ProjectSettings.globalize_path("user://dlc/ultra_photoreal_pack.pck")
	if not FileAccess.file_exists(pck_path):
		print("  SKIP mounted pack check (no local ultra_photoreal_pack.pck built yet)")
		return

	_check(UltraPackManager.mount_pack(pck_path), "Local ultra_photoreal_pack.pck must mount cleanly")
	var manifest := UltraPackManager.get_material_manifest()
	print("  Mounted manifest surface count: %d" % manifest.size())
	_check(manifest.size() == 24, "Pack manifest must include all 24 CC0 golf PBR surfaces, got %d" % manifest.size())
	var full_manifest := UltraPackManager.get_mounted_manifest()
	_check(str(full_manifest.get("license", "")).contains("CC0"), "Pack manifest must declare CC0-1.0 license")
	for sid in [
		"green_bentgrass", "collar_fringe", "fairway_ryegrass", "rough_bluegrass",
		"native_fescue", "sparse_links_turf", "deep_meadow_grass",
		"bunker_silica_white", "bunker_links_tan", "bunker_desert_buff",
		"pine_straw_duff", "pine_sandy_duff", "hardwood_leaf_litter", "bunker_lip_loam",
		"wet_pond_silt", "river_pebbles", "riprap_cliff_rock", "mossy_limestone",
		"desert_red_hardpan", "desert_rocky_soil",
		"cart_path_concrete", "cart_path_gravel", "asphalt_granite_path", "clubhouse_brick_paver",
	]:
		var entry := UltraPackManager.load_pbr_material_set(sid)
		_check(not entry.is_empty(), "Pack surface must load cleanly: " + sid)
		if not entry.is_empty():
			var alb := entry["albedo"] as Texture2D
			var nrm := entry["normal"] as Texture2D
			var orm := entry["orm"] as Texture2D
			_check(alb != null and alb.get_width() >= 2048, sid + " albedo must be high-res")
			_check(nrm != null and nrm.get_width() >= 2048, sid + " normal must be high-res")
			_check(orm != null and orm.get_width() >= 2048, sid + " orm must be high-res")
			_check(float(entry["tile_size_m"]) >= 1.0 and float(entry["tile_size_m"]) <= 5.0, sid + " tile_size_m must be realistic")
			_check(str(entry["provenance"]).begins_with("cc0_1_0_photoscanned:"), sid + " must record CC0 provenance")
	print("  PASS: All 24 4K CC0 PBR pack surfaces loaded & verified.")
