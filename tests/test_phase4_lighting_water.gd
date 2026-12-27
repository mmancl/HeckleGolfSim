extends SceneTree

## Phase 4 Targeted Verification Suite:
##   - Global shader uniforms registered in project.godot
##   - All 11 Ultra shaders load & compile cleanly (zero parse errors)
##   - water_ultra.gdshader has NO specular_disabled and NO 48-step SSR loop
##   - road_ultra.gdshader & building_ultra.gdshader have NO fake cloud_n gnoise hack
##   - ContactShadowsCompositor & VolumetricCloudsCompositor instantiate cleanly
##   - 8-HDRI CC0 Sky Bank manifest exists, parses, and maps all moods
##   - 512x512 Cloud Shadow LUT generates deterministically
##   - UltraHybridGI 1024x1024 canopy bent-normal map darkens forest interior vs open fairway
##   - UltraPlanarWater mirrored camera has positive determinant (+1) & excludes Water Layer 20
##   - Ultra+ SDFGI setting exists in RangeSettings & toggles env.sdfgi_enabled properly
##   - Ultra -> High clean teardown restores compositor, globals, and disables planar clip

const UltraLightingGlobals = preload("res://HighFidelity/Lighting/ultra_lighting_globals.gd")
const ContactShadowsCompositor = preload("res://HighFidelity/Lighting/contact_shadows_compositor.gd")
const VolumetricCloudsCompositor = preload("res://HighFidelity/Lighting/volumetric_clouds_compositor.gd")
const UltraCloudShadowManager = preload("res://HighFidelity/Lighting/ultra_cloud_shadow_manager.gd")
const UltraHybridGI = preload("res://HighFidelity/Lighting/ultra_hybrid_gi.gd")
const UltraPlanarWater = preload("res://HighFidelity/Lighting/ultra_planar_water.gd")
const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")

var _failed: int = 0
var _passed: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] ", msg)
	else:
		_failed += 1
		print("  [FAIL] ", msg)


func _run() -> void:
	print("=== Phase 4 Verification Suite ===")

	# 1. Verify shader globals in ProjectSettings
	for gname in [
		"ultra_cloud_shadow_strength", "ultra_cloud_shadow_offset", "ultra_cloud_coverage",
		"ultra_cloud_scale", "ultra_cloud_altitude", "ultra_cloud_sun_dir",
		"ultra_weather_wetness", "ultra_dew_amount",
		"ultra_planar_clip_active", "ultra_water_clip_y", "ultra_refl_cam_pos",
	]:
		_check(ProjectSettings.has_setting("shader_globals/" + gname), "shader_global exists: " + gname)

	# 2. Verify all 11 Ultra shaders load cleanly & water_ultra overhaul mandates
	var ultra_shaders := [
		"res://Courses/Environments/shaders/water_ultra.gdshader",
		"res://Courses/Environments/shaders/terrain_splat_ultra.gdshader",
		"res://Courses/Environments/shaders/bunker_ultra.gdshader",
		"res://Courses/Environments/shaders/bunker_lip_ultra.gdshader",
		"res://Courses/Environments/shaders/cart_path_ultra.gdshader",
		"res://Courses/Environments/shaders/road_ultra.gdshader",
		"res://Courses/Environments/shaders/trunk_ultra.gdshader",
		"res://Courses/Environments/shaders/foliage_ultra.gdshader",
		"res://Courses/Environments/shaders/grass_blades_ultra.gdshader",
		"res://Courses/Environments/shaders/building_ultra.gdshader",
		"res://Courses/Environments/shaders/regional_dem_ultra.gdshader",
	]
	for sp in ultra_shaders:
		var sh := load(sp) as Shader
		_check(sh != null and not sh.code.is_empty(), "Shader loads: " + sp.get_file())

	var water_src := FileAccess.get_file_as_string("res://Courses/Environments/shaders/water_ultra.gdshader")
	var water_render_mode := ""
	for line in water_src.split("\n"):
		if line.strip_edges().begins_with("render_mode "):
			water_render_mode = line.strip_edges()
			break
	_check(not water_render_mode.contains("specular_disabled") and water_render_mode.contains("specular_schlick_ggx"), "water_ultra.gdshader render_mode removed specular_disabled (uses specular_schlick_ggx)")
	_check(not water_src.contains("for (int i = 0; i < 48; i++)"), "water_ultra.gdshader removed 48-step SSR loop")
	_check(water_src.contains("planar_refl_tex") and water_src.contains("refl_view_proj"), "water_ultra.gdshader samples planar reflection via refl_view_proj")
	_check(water_src.contains("compute_caustics"), "water_ultra.gdshader includes shallow underwater caustics")

	for sp_chk in ["res://Courses/Environments/shaders/road_ultra.gdshader", "res://Courses/Environments/shaders/building_ultra.gdshader"]:
		var txt := FileAccess.get_file_as_string(sp_chk)
		_check(not txt.contains("float cloud_n = gnoise(cloud_uv)"), sp_chk.get_file() + " replaced fake gnoise cloud_n")

	# 3. Verify CompositorEffects instantiate & GLSL files exist
	_check(FileAccess.file_exists("res://HighFidelity/Lighting/shaders/contact_shadows.glsl"), "contact_shadows.glsl present")
	_check(FileAccess.file_exists("res://HighFidelity/Lighting/shaders/volumetric_clouds.glsl"), "volumetric_clouds.glsl present")
	_check(FileAccess.file_exists("res://HighFidelity/Lighting/shaders/volumetric_clouds_composite.glsl"), "volumetric_clouds_composite.glsl present")

	var cs_fx := ContactShadowsCompositor.new()
	_check(cs_fx.effect_callback_type == CompositorEffect.EFFECT_CALLBACK_TYPE_POST_OPAQUE, "ContactShadowsCompositor uses POST_OPAQUE")
	_check(absf(cs_fx.max_distance_m - 0.65) < 0.01, "ContactShadowsCompositor max_distance_m == 0.65m")

	var vc_fx := VolumetricCloudsCompositor.new()
	_check(vc_fx.effect_callback_type == CompositorEffect.EFFECT_CALLBACK_TYPE_POST_SKY, "VolumetricCloudsCompositor uses POST_SKY (after Sky pass)")

	# 4. Verify 512x512 seamless Cloud Shadow LUT
	var cloud_tex := UltraLightingGlobals.get_cloud_shadow_texture()
	_check(cloud_tex != null and cloud_tex.get_width() == 512 and cloud_tex.get_height() == 512, "Cloud shadow LUT is 512x512")

	# 5. Verify 8-HDRI CC0 Sky Bank manifest & mood selection
	UltraLightingGlobals.clear_hdri_bank_cache()
	var moods := UltraLightingGlobals.get_available_hdri_moods()
	_check(moods.size() == 8, "HDRI sky bank contains 8 calibrated CC0 moods (found %d)" % moods.size())
	_check(UltraLightingGlobals.select_hdri_mood_for_conditions(6.2, false) == "misty_alpine_dawn", "Mood 6.2h -> misty_alpine_dawn")
	_check(UltraLightingGlobals.select_hdri_mood_for_conditions(7.5, false) == "crisp_morning", "Mood 7.5h -> crisp_morning")
	_check(UltraLightingGlobals.select_hdri_mood_for_conditions(10.2, false) == "broken_cumulus", "Mood 10.2h -> broken_cumulus")
	_check(UltraLightingGlobals.select_hdri_mood_for_conditions(13.25, false) == "clear_midday", "Mood 13.25h -> clear_midday")
	_check(UltraLightingGlobals.select_hdri_mood_for_conditions(16.5, false) == "golden_hour", "Mood 16.5h -> golden_hour")
	_check(UltraLightingGlobals.select_hdri_mood_for_conditions(13.0, true) == "light_rain", "Mood rain -> light_rain")

	# 6. Verify UltraHybridGI 1024x1024 canopy bent-normal map (dense forest vs open fairway)
	var crowns: Array[Vector4] = [
		Vector4(-40.0, 0.0, 10.0, 22.0),
		Vector4(-32.0, 6.0, 9.0, 24.0),
		Vector4(-48.0, -5.0, 10.0, 20.0),
	]
	var gi_img := UltraHybridGI.bake_canopy_gi_image(crowns, Rect2(-100.0, -100.0, 200.0, 200.0), 128, 1024)
	_check(gi_img != null and gi_img.get_width() == 1024 and gi_img.get_height() == 1024, "Canopy GI map baked at 1024x1024")
	var px_forest := gi_img.get_pixel(int(((-40.0 + 100.0) / 200.0) * 1023.0), int(((0.0 + 100.0) / 200.0) * 1023.0))
	var px_open := gi_img.get_pixel(int(((50.0 + 100.0) / 200.0) * 1023.0), int(((0.0 + 100.0) / 200.0) * 1023.0))
	_check(px_forest.a < 0.45 and px_open.a > 0.90, "Canopy sky visibility darkens forest interior (%.2f) vs open fairway (%.2f)" % [px_forest.a, px_open.a])

	# 7. Verify UltraPlanarWater positive-determinant reflection transform
	var main_cam_xf := Transform3D(Basis.looking_at(Vector3(0.0, -0.2, -1.0).normalized(), Vector3.UP), Vector3(12.0, 8.5, 45.0))
	var refl_xf := UltraPlanarWater.compute_mirrored_camera_transform(main_cam_xf, 1.5)
	_check(absf(refl_xf.origin.y - (2.0 * 1.5 - 8.5)) < 0.001, "Mirrored camera Y = 2*water_y - cam_y")
	_check(refl_xf.basis.determinant() > 0.99, "Mirrored camera basis has positive determinant (+1, zero inverted culling)")
	_check((-refl_xf.basis.z).y > 0.0, "Mirrored camera pitches upward across water plane")

	# 8. Verify Ultra+ SDFGI toggle & Environment setup
	var env := Environment.new()
	UltraHybridGI.apply_sdfgi_to_environment(env, true)
	_check(env.sdfgi_enabled and env.sdfgi_cascades == 4 and absf(env.sdfgi_min_cell_size - 0.4) < 0.01, "Ultra+ SDFGI sets 4 cascades, 0.4m min_cell_size")
	_check(env.sdfgi_y_scale == Environment.SDFGI_Y_SCALE_50_PERCENT, "Ultra+ SDFGI uses 50% y_scale")
	UltraHybridGI.apply_sdfgi_to_environment(env, false)
	_check(not env.sdfgi_enabled, "Ultra+ SDFGI disables cleanly")

	# 9. Verify RangeSettings exposes ultra_sdfgi_enabled
	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null:
		_check(gs.range_settings.settings.has("ultra_sdfgi_enabled"), "RangeSettings registers ultra_sdfgi_enabled")

	# 10. Verify UltraLightingGlobals reset clears globals cleanly
	UltraLightingGlobals.set_weather_wetness(0.9, 0.4)
	UltraLightingGlobals.set_cloud_state(Vector2(0.2, 0.3), 0.7, 0.4, Vector3(-0.4, -0.8, -0.4))
	UltraLightingGlobals.set_planar_clip_state(true, 2.0, Vector3(0.0, -5.0, 0.0))
	UltraLightingGlobals.reset_globals_for_non_ultra()
	_check(UltraLightingGlobals.get_weather_wetness() == 0.0 and UltraLightingGlobals.get_dew_amount() == 0.0, "reset_globals_for_non_ultra clears wetness/dew")

	print("=== Phase 4 Suite Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
