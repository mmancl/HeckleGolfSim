extends SceneTree

## Targeted validation for Phase 1 of the Ultra Photorealism Upgrade:
## 1. MobilePerformance.is_ultra_course_scene() gating (courses vs Range & minigames/training)
## 2. HighFidelityLighting Ultra AgX calibration, optical bloom, 256x1 1D filmic LUT, aerial haze
## 3. Course-only Skydome & TimeOfDay overrides (untouched on Range / minigames)
## 4. Clean snapshot/restore when switching Ultra -> High and Ultra -> Remove
## 5. WeatherLightingController.refresh_cached_day_lighting() preserves Ultra exposure/LUT/sun energy

const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const WeatherLightingController = preload("res://Courses/Range/weather_lighting_controller.gd")


class MockSkydome extends Node:
	var fog_visible: bool = true
	var ground_color: Color = Color(0.3, 0.3, 0.3)
	var clouds_coverage: float = 0.25
	var clouds_thickness: float = 0.5
	var clouds_intensity: float = 2.0
	var clouds_cumulus_visible: bool = true
	var clouds_cumulus_coverage: float = 0.42
	var clouds_cumulus_thickness: float = 0.024
	var clouds_cumulus_absorption: float = 2.0
	var clouds_cumulus_intensity: float = 0.6
	var clouds_cumulus_size: float = 0.5
	var clouds_cumulus_day_color: Color = Color(0.82, 0.87, 1.0)
	var clouds_cumulus_horizon_light_color: Color = Color(0.98, 0.43, 0.15)
	var atm_day_tint: Color = Color(0.8, 0.9, 1.0)
	var atm_horizon_light_tint: Color = Color(0.9, 0.8, 0.7)
	var atm_mie: float = 0.1
	var atm_turbidity: float = 0.01
	var atm_sun_mie_intensity: float = 1.0

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING ULTRA PHASE 1 LIGHTING & GATING TESTS        ")
	print("=======================================================")

	await _test_is_ultra_course_scene()
	await _test_ultra_lighting_lut_and_sky_on_course()
	await _test_ultra_non_course_sky_isolation()
	await _test_weather_controller_integration()
	await _test_ultra_hdri_mood_sky_tuning()

	if _failures.is_empty():
		print("\nALL ULTRA PHASE 1 TESTS PASSED!")
		quit(0)
	else:
		print("\nULTRA PHASE 1 TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _test_is_ultra_course_scene() -> void:
	print("\n--- TEST 1: MobilePerformance.is_ultra_course_scene() ---")
	_check(not MobilePerformance.is_ultra_course_scene(null), "null must return false")

	var course := Node3D.new()
	course.name = "SampleCourse"
	_check(MobilePerformance.is_ultra_course_scene(course), "Course node must return true")
	course.free()

	var range_node := Node3D.new()
	range_node.name = "Range"
	_check(MobilePerformance.is_ultra_course_scene(range_node), "Phase 6: Driving Range must return true")
	range_node.free()

	var putting := Node3D.new()
	putting.name = "PuttingPractice"
	_check(MobilePerformance.is_ultra_course_scene(putting), "Phase 6: PuttingPractice must return true")
	putting.free()

	for excluded_name in [
		"MainMenu",
		"SettingsMenu",
		"CourseSelector",
		"CareerHub",
		"MiniGamesMenu",
		"TrainingMenu"
	]:
		var u := Control.new()
		u.name = excluded_name
		_check(not MobilePerformance.is_ultra_course_scene(u), "Excluded UI scene '%s' must return false" % excluded_name)
		u.free()

	for unlocked_name in [
		"ChippingPractice",
		"ClosestToPin",
		"closest_to_pin",
		"LoftControl",
		"loft_control",
		"ShapePractice",
		"shape_practice",
		"TrainingArena",
		"training_arena",
		"Training"
	]:
		var n := Node3D.new()
		n.name = unlocked_name
		_check(MobilePerformance.is_ultra_course_scene(n), "Phase 6 unlocked practice scene '%s' must return true" % unlocked_name)
		n.free()

	print("  PASS: is_ultra_course_scene gating verified.")


func _create_sky_rig(root_name: String) -> Dictionary:
	var scene := Node3D.new()
	scene.name = root_name

	var sky3d := WorldEnvironment.new()
	sky3d.name = "Sky3D"
	var env := Environment.new()
	env.sky = Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://addons/sky_3d/shaders/SkyMaterial.gdshader") as Shader
	env.sky.sky_material = sky_mat
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.0
	env.glow_enabled = false
	env.glow_intensity = 0.7
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.0
	env.fog_light_color = Color(0.5, 0.55, 0.6)
	env.fog_light_energy = 0.9
	env.fog_sun_scatter = 0.05
	env.adjustment_enabled = false
	env.adjustment_color_correction = null
	sky3d.environment = env

	var sun := DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.light_energy = 1.2
	sky3d.add_child(sun)

	var tod := Node.new()
	tod.name = "TimeOfDay"
	tod.set_script(load("res://addons/sky_3d/src/TimeOfDay.gd"))
	tod.set("latitude", 36.0)
	tod.set("month", 6)
	sky3d.add_child(tod)

	var skydome := MockSkydome.new()
	skydome.name = "Skydome"
	sky3d.add_child(skydome)

	scene.add_child(sky3d)
	return {"scene": scene, "env": env, "sun": sun, "tod": tod, "skydome": skydome}


func _test_ultra_lighting_lut_and_sky_on_course() -> void:
	print("\n--- TEST 2: Ultra calibration, 1D LUT, Skydome, and Ultra -> High -> Remove restore ---")
	var rig := _create_sky_rig("TestCourseUltra")
	var scene: Node3D = rig["scene"]
	var env: Environment = rig["env"]
	var sun: DirectionalLight3D = rig["sun"]
	var tod: Node = rig["tod"]
	var skydome: Node = rig["skydome"]

	root.add_child(scene)
	await process_frame

	var orig_sky_mat := env.sky.sky_material
	HighFidelityLighting.apply_ultra(scene)

	# AgX & dynamic range
	_check(sun.light_energy >= 2.049, "Ultra sun light_energy must be >= 2.05 (got %.3f)" % sun.light_energy)
	_check(is_equal_approx(env.tonemap_exposure, 0.98), "Ultra tonemap_exposure must be 0.98")
	_check(is_equal_approx(env.tonemap_white, 6.2), "Ultra tonemap_white must be 6.2")
	_check(is_equal_approx(env.ambient_light_energy, 0.34), "Ultra ambient_light_energy must be 0.34")
	_check(is_equal_approx(env.ambient_light_sky_contribution, 0.84), "Ultra ambient_light_sky_contribution must be 0.84")
	var expect_msaa := HighFidelityLighting.is_msaa_mode(HighFidelityLighting.get_configured_fsr_mode())
	if "use_taa" in root:
		_check(root.use_taa == false, "Course Ultra mode must keep use_taa = false")
	if "scaling_3d_mode" in root:
		var expected_mode := Viewport.SCALING_3D_MODE_BILINEAR if expect_msaa else Viewport.SCALING_3D_MODE_FSR2
		_check(root.scaling_3d_mode == expected_mode, "Course Ultra mode scaling_3d_mode must match configured fsr_mode")
	if "msaa_3d" in root:
		var expected_msaa := Viewport.MSAA_4X if expect_msaa else Viewport.MSAA_DISABLED
		_check(root.msaa_3d == expected_msaa, "Course Ultra mode msaa_3d must match configured fsr_mode")
	# Explicitly verify both Off (4x MSAA) and FSR 2.2 presets
	HighFidelityLighting.apply_fsr2_to_viewport(root, "Off (4x MSAA)")
	if "msaa_3d" in root and "scaling_3d_mode" in root:
		_check(root.msaa_3d == Viewport.MSAA_4X and root.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR, "Off (4x MSAA) must set MSAA_4X and bilinear 1.0x")
	HighFidelityLighting.apply_fsr2_to_viewport(root, "Quality")
	if "msaa_3d" in root and "scaling_3d_mode" in root:
		_check(root.msaa_3d == Viewport.MSAA_DISABLED and root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2, "Quality preset must disable MSAA and enable FSR 2.2")
	HighFidelityLighting.apply_fsr2_to_viewport(root)
	_check(env.sky.sky_material != orig_sky_mat, "Course Ultra mode must apply photographic HDRI sky material")
	var sky_sm := env.sky.sky_material as ShaderMaterial
	if sky_sm != null:
		var expected_sun := -sun.global_transform.basis.z.normalized()
		var expected_rot := HighFidelityLighting.get_ultra_hdri_rotation_rad(expected_sun)
		var actual_rot := float(sky_sm.get_shader_parameter("rotation_rad"))
		_check(is_equal_approx(actual_rot, expected_rot), "Ultra HDRI sky rotation_rad must match get_ultra_hdri_rotation_rad(sun_dir)")

	# Optical bloom
	_check(env.glow_enabled, "Ultra glow_enabled must be true")
	_check(is_equal_approx(env.glow_intensity, 0.06), "Ultra glow_intensity must be 0.06")
	_check(is_equal_approx(env.glow_bloom, 0.0), "Ultra glow_bloom must be 0.0 to prevent sun-facing whiteout fog")
	_check(is_equal_approx(env.glow_hdr_threshold, 3.0), "Ultra glow_hdr_threshold must be 3.0")

	# 33x33x33 Broadcast Golf AgX 3D LUT
	_check(env.adjustment_enabled, "Ultra adjustment_enabled must be true")
	_check(is_equal_approx(env.adjustment_saturation, 1.06), "Ultra adjustment_saturation must be 1.06")
	var lut := env.adjustment_color_correction as ImageTexture3D
	_check(lut != null, "Ultra adjustment_color_correction must be an ImageTexture3D")
	if lut != null:
		_check(lut.get_width() == 33 and lut.get_height() == 33 and lut.get_depth() == 33, "3D LUT must be 33x33x33")
		var slices: Array[Image] = lut.get_data()
		var p_black: Color = slices[0].get_pixel(0, 0) if slices.size() == 33 else HighFidelityLighting.evaluate_broadcast_lut_color(Color(0.0, 0.0, 0.0, 1.0))
		var p_shadow: Color = slices[4].get_pixel(4, 4) if slices.size() == 33 else HighFidelityLighting.evaluate_broadcast_lut_color(Color(4.0 / 32.0, 4.0 / 32.0, 4.0 / 32.0, 1.0))
		var p_mid: Color = slices[16].get_pixel(16, 16) if slices.size() == 33 else HighFidelityLighting.evaluate_broadcast_lut_color(Color(0.5, 0.5, 0.5, 1.0))
		var p_white: Color = slices[32].get_pixel(32, 32) if slices.size() == 33 else HighFidelityLighting.evaluate_broadcast_lut_color(Color(1.0, 1.0, 1.0, 1.0))
		_check(p_black.r <= 0.01 and p_black.g <= 0.01 and p_black.b <= 0.01, "LUT black point must stay anchored near 0")
		_check(p_shadow.b > p_shadow.r, "LUT shadow pixel must have subtle cool tint (b > r)")
		_check(p_shadow.g < (4.0 / 32.0), "LUT shadow toe must deepen shadows slightly")
		_check(p_mid.g > 0.45 and p_mid.g < 0.55, "LUT midtone must stay balanced")
		_check(p_white.r >= 0.99 and p_white.g >= 0.99 and p_white.b >= 0.99, "LUT white point must reach ~1.0 cleanly")

	# Aerial depth haze (restrained so sun-facing holes never wash out into white fog!)
	_check(is_equal_approx(env.fog_aerial_perspective, 0.14), "Ultra fog_aerial_perspective must be 0.14")
	_check(env.fog_sun_scatter <= 0.05, "Ultra fog_sun_scatter must stay <= 0.05 to avoid sun-facing whiteout glare")

	# Course-only Skydome & TimeOfDay overrides
	_check(is_equal_approx(float(tod.get("latitude")), 48.5), "Course TimeOfDay latitude must be 48.5 on Ultra")
	_check(float(skydome.get("clouds_cumulus_absorption")) >= 3.0, "Course cumulus absorption must be upgraded on Ultra")
	_check(float(skydome.get("clouds_cumulus_thickness")) >= 0.06, "Course cumulus thickness must be upgraded on Ultra")

	# Switch Ultra -> High: verify NO Ultra leakage
	HighFidelityLighting.apply(scene)
	if "use_taa" in root:
		_check(root.use_taa == false, "High mode must keep use_taa = false")
	if "scaling_3d_mode" in root:
		var high_expected_mode := Viewport.SCALING_3D_MODE_BILINEAR if expect_msaa else Viewport.SCALING_3D_MODE_FSR2
		_check(root.scaling_3d_mode == high_expected_mode, "High mode scaling_3d_mode must match configured fsr_mode")
	_check(env.sky.sky_material == orig_sky_mat, "High mode must restore original Sky3D sky_material")
	_check(env.adjustment_color_correction == null, "High mode must clear Ultra 1D LUT")
	_check(env.adjustment_enabled == false, "High mode must restore adjustment_enabled = false")
	_check(is_equal_approx(env.glow_intensity, 0.15), "High mode must restore glow_intensity = 0.15")
	_check(is_equal_approx(env.glow_bloom, 0.0), "High mode must restore glow_bloom = 0.0")
	_check(is_equal_approx(env.glow_hdr_threshold, 1.0), "High mode must restore glow_hdr_threshold = 1.0")
	_check(is_equal_approx(env.tonemap_exposure, 1.02), "High mode must set tonemap_exposure = 1.02")
	_check(is_equal_approx(env.tonemap_white, 6.0), "High mode must set tonemap_white = 6.0")
	_check(is_equal_approx(env.fog_sun_scatter, 0.15), "High mode must set fog_sun_scatter = 0.15")
	_check(is_equal_approx(sun.light_energy, 1.45), "High mode must not inherit Ultra sun energy")
	_check(is_equal_approx(float(tod.get("latitude")), 36.0), "High mode must restore TimeOfDay latitude")
	_check(is_equal_approx(float(skydome.get("clouds_cumulus_absorption")), 2.0), "High mode must restore Skydome absorption")

	# Switch back to Ultra, then Remove -> verify full original restore
	HighFidelityLighting.apply_ultra(scene)
	_check(env.adjustment_color_correction != null, "Re-applying Ultra must re-attach 1D LUT")
	HighFidelityLighting.remove(scene)
	_check(env.sky.sky_material == orig_sky_mat, "Remove must restore original Sky3D sky_material")
	_check(env.adjustment_color_correction == null, "Remove must restore adjustment_color_correction = null")
	_check(is_equal_approx(env.glow_intensity, 0.7), "Remove must restore original glow_intensity = 0.7")
	_check(is_equal_approx(env.glow_hdr_threshold, 1.0), "Remove must restore original glow_hdr_threshold = 1.0")
	_check(env.fog_light_color.is_equal_approx(Color(0.5, 0.55, 0.6)), "Remove must restore original fog_light_color")
	_check(is_equal_approx(env.fog_light_energy, 0.9), "Remove must restore original fog_light_energy")
	_check(is_equal_approx(env.fog_sun_scatter, 0.05), "Remove must restore original fog_sun_scatter")
	_check(is_equal_approx(sun.light_energy, 1.2), "Remove must restore original sun light_energy = 1.2 (got %.4f)" % sun.light_energy)

	scene.queue_free()
	await process_frame
	print("  PASS: Ultra lighting, 1D LUT, sky contrast, and Ultra->High->Remove restoration verified.")


func _test_ultra_non_course_sky_isolation() -> void:
	print("\n--- TEST 3: Non-course UI menu scenes skip Skydome/TimeOfDay Ultra overrides ---")
	var rig := _create_sky_rig("MainMenu")
	var scene: Node3D = rig["scene"]
	var env: Environment = rig["env"]
	var tod: Node = rig["tod"]
	var skydome: Node = rig["skydome"]

	root.add_child(scene)
	await process_frame

	var orig_sky_mat := env.sky.sky_material
	HighFidelityLighting.apply_ultra(scene)

	_check(is_equal_approx(float(tod.get("latitude")), 36.0), "Non-course scene must keep original TimeOfDay latitude")
	_check(int(tod.get("month")) == 6, "Non-course scene must keep original TimeOfDay month")
	_check(is_equal_approx(float(skydome.get("clouds_cumulus_coverage")), 0.42), "Non-course scene must keep original Skydome coverage")
	_check(is_equal_approx(float(skydome.get("clouds_cumulus_absorption")), 2.0), "Non-course scene must keep original Skydome absorption")
	_check(env.sky.sky_material == orig_sky_mat, "Non-course scene must keep original Sky3D sky_material")
	if "use_taa" in root:
		_check(root.use_taa == false, "Non-course scene must keep use_taa = false")
	_check(is_equal_approx(env.tonemap_exposure, 0.98), "Non-course scene still receives safe Ultra Environment calibration")

	HighFidelityLighting.remove(scene)
	scene.queue_free()
	await process_frame
	print("  PASS: Non-course Skydome/TimeOfDay isolation verified.")


func _test_weather_controller_integration() -> void:
	print("\n--- TEST 4: WeatherLightingController.refresh_cached_day_lighting() interaction ---")
	var rig := _create_sky_rig("TestCourseWeather")
	var scene: Node3D = rig["scene"]
	var env: Environment = rig["env"]
	var sun: DirectionalLight3D = rig["sun"]

	var wlc := WeatherLightingController.new()
	wlc.name = "WeatherLightingController"
	wlc._course_root = scene
	wlc._current_time_ratio = 1.0
	wlc._is_rain = false
	scene.add_child(wlc)

	root.add_child(scene)
	await process_frame

	var orig_sky_mat := env.sky.sky_material
	HighFidelityLighting.apply_ultra(scene)
	_check(sun.light_energy >= 2.049, "Sun light_energy must stay >= 2.05 after refresh_cached_day_lighting()")
	_check(is_equal_approx(env.tonemap_exposure, 0.98), "tonemap_exposure must stay 0.98 after refresh_cached_day_lighting()")
	_check(is_equal_approx(env.ambient_light_energy, 0.34), "ambient_light_energy must stay 0.34 after refresh_cached_day_lighting()")
	_check(env.adjustment_color_correction != null, "1D LUT must remain assigned after refresh_cached_day_lighting()")
	_check(env.sky.sky_material != orig_sky_mat, "Daytime course Ultra must keep HDRI sky active")

	# Rain switches to calibrated light_rain HDRI sky (Phase 4.3 8-HDRI bank); night falls back to Sky3D sky_material
	HighFidelityLighting.sync_ultra_sky_for_weather(scene, 1.0, true)
	_check(env.sky.sky_material != orig_sky_mat and HighFidelityLighting._active_hdri_mood == "light_rain", "Rain mode must activate calibrated light_rain HDRI sky")
	HighFidelityLighting.sync_ultra_sky_for_weather(scene, 0.2, false)
	_check(env.sky.sky_material == orig_sky_mat, "Night/twilight mode must restore Sky3D sky_material")
	HighFidelityLighting.sync_ultra_sky_for_weather(scene, 1.0, false)
	_check(env.sky.sky_material != orig_sky_mat, "Daytime clear weather must re-apply Ultra HDRI sky_material")

	HighFidelityLighting.remove(scene)
	scene.queue_free()
	await process_frame
	print("  PASS: WeatherLightingController refresh interaction verified.")


func _test_ultra_hdri_mood_sky_tuning() -> void:
	print("\n--- TEST 5: Ultra HDRI mood sky blue richness calibration ---")
	var midday := HighFidelityLighting._get_ultra_hdri_mood_sky_tuning("clear_midday")
	_check(float(midday["clear_sky_richness"]) >= 1.0, "clear_midday must apply full Rayleigh sky richness")
	_check(float(midday["haze_blue_fill"]) >= 0.75, "clear_midday must replace white horizon washout with sky blue")
	_check(float(midday["sky_brightness_scale"]) < 1.0, "clear_midday must keep visible sky exposure below highlight clip")

	var cumulus := HighFidelityLighting._get_ultra_hdri_mood_sky_tuning("broken_cumulus")
	_check(float(cumulus["clear_sky_richness"]) > 0.7, "broken_cumulus must apply rich sky blue grading")
	_check(float(cumulus["haze_blue_fill"]) < float(midday["haze_blue_fill"]), "broken_cumulus must preserve white HDRI cloud tops")

	for neutral_mood in ["soft_overcast", "light_rain", "sunset_dusk"]:
		var m := HighFidelityLighting._get_ultra_hdri_mood_sky_tuning(neutral_mood)
		_check(is_zero_approx(float(m["clear_sky_richness"])), "%s must keep clear_sky_richness = 0.0" % neutral_mood)
		_check(is_equal_approx(float(m["sky_brightness_scale"]), 1.0), "%s must keep sky_brightness_scale = 1.0" % neutral_mood)

	var mat := HighFidelityLighting._get_ultra_hdri_sky_material(Vector3(-0.45, -0.75, -0.45).normalized(), "clear_midday")
	_check(mat != null, "clear_midday ShaderMaterial must be created")
	if mat != null:
		_check(float(mat.get_shader_parameter("clear_sky_richness")) >= 1.0, "Material clear_sky_richness must match clear_midday tuning")
		_check(float(mat.get_shader_parameter("haze_blue_fill")) >= 0.75, "Material haze_blue_fill must match clear_midday tuning")
		_check(float(mat.get_shader_parameter("sky_brightness_scale")) < 1.0, "Material sky_brightness_scale must match clear_midday tuning")
	print("  PASS: Ultra HDRI mood sky richness calibration verified.")
