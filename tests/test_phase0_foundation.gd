extends SceneTree

## Targeted unit tests for Phase 0 — Engine Hygiene, FSR 2.2, Physical Camera,
## 33x33x33 Broadcast Golf AgX 3D LUT, Projector Calibration & UltraPhotorealPackManager.

const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _run() -> void:
	print("=======================================================")
	print("  RUNNING PHASE 0 FOUNDATION TARGETED UNIT TESTS       ")
	print("=======================================================")

	_test_fsr2_presets_and_taa_removal()
	await _test_physical_camera_and_restore()
	_test_broadcast_3d_lut_chlorophyll_and_projector()
	_test_ultra_pack_manager_lifecycle()
	_test_range_settings_phase0_keys()
	_test_project_and_export_guardrails()

	if _failures.is_empty():
		print("\nALL PHASE 0 FOUNDATION TESTS PASSED!")
		quit(0)
	else:
		print("\nPHASE 0 FOUNDATION TESTS FAILED (%d failures):" % _failures.size())
		for f in _failures:
			print("  - " + f)
		quit(1)


func _test_fsr2_presets_and_taa_removal() -> void:
	print("\n--- TEST 1: FSR 2.2 presets & grass TAA toggle removal ---")
	_check(is_equal_approx(HighFidelityLighting.get_fsr_scale_for_mode("Native AA"), 1.0), "Native AA scale must be 1.0")
	_check(is_equal_approx(HighFidelityLighting.get_fsr_scale_for_mode("Quality"), 0.77), "Quality scale must be 0.77")
	_check(is_equal_approx(HighFidelityLighting.get_fsr_scale_for_mode("Balanced"), 0.67), "Balanced scale must be 0.67")
	_check(is_equal_approx(HighFidelityLighting.get_fsr_scale_for_mode("Performance"), 0.59), "Performance scale must be 0.59")

	HighFidelityLighting.apply_fsr2_to_viewport(root, "Balanced", 0.34)
	_check(root.use_taa == false, "FSR2 must keep use_taa = false")
	_check(root.msaa_3d == Viewport.MSAA_DISABLED, "FSR2 must disable msaa_3d")
	_check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2, "Viewport scaling_3d_mode must be SCALING_3D_MODE_FSR2")
	_check(is_equal_approx(root.scaling_3d_scale, 0.67), "Balanced FSR2 must set scaling_3d_scale = 0.67")
	if "fsr_sharpness" in root:
		_check(is_equal_approx(root.fsr_sharpness, 0.34), "FSR2 sharpness must be applied")

	var grass_src := FileAccess.get_file_as_string("res://HighFidelity/Foliage/ultra_fidelity_grass.gd")
	_check(not grass_src.contains("use_taa"), "ultra_fidelity_grass.gd must NOT mutate viewport.use_taa on ball launch")
	print("  PASS: FSR 2.2 presets and TAA-pop removal verified.")


func _test_physical_camera_and_restore() -> void:
	print("\n--- TEST 2: CameraAttributesPhysical attach & clean restore ---")
	var scene := Node3D.new()
	scene.name = "TestPhase0Course"
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.sky = Sky.new()
	we.environment = env
	var orig_cam_attr := CameraAttributesPractical.new()
	we.camera_attributes = orig_cam_attr
	scene.add_child(we)
	var cam := Camera3D.new()
	var orig_c3d_attr := CameraAttributesPractical.new()
	cam.attributes = orig_c3d_attr
	scene.add_child(cam)
	root.add_child(scene)
	await process_frame

	HighFidelityLighting.apply_ultra(scene)
	_check(we.camera_attributes is CameraAttributesPhysical, "Ultra must apply CameraAttributesPhysical to WorldEnvironment")
	_check(cam.attributes is CameraAttributesPhysical, "Ultra must apply CameraAttributesPhysical to Camera3D")
	var cap := we.camera_attributes as CameraAttributesPhysical
	if cap != null:
		_check(cap.frustum_focal_length >= 35.0 and cap.frustum_focal_length <= 50.0, "Broadcast lens focal length must be 35-50mm")
		_check(is_equal_approx(cap.exposure_aperture, 5.6), "Broadcast aperture must be f/5.6")
		_check(cap.auto_exposure_enabled == true, "Auto exposure must be enabled on CameraAttributesPhysical")
		_check(cap.frustum_far >= 4500.0, "Far plane must stay >= 4500m for alpine horizon")

	HighFidelityLighting.apply(scene)
	_check(we.camera_attributes == orig_cam_attr, "High mode must restore original WorldEnvironment camera_attributes")
	_check(cam.attributes == orig_c3d_attr, "High mode must restore original Camera3D attributes")

	HighFidelityLighting.apply_ultra(scene)
	HighFidelityLighting.remove(scene)
	_check(we.camera_attributes == orig_cam_attr, "Remove must restore original WorldEnvironment camera_attributes")
	_check(cam.attributes == orig_c3d_attr, "Remove must restore original Camera3D attributes")
	_check(root.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR, "Remove must restore BILINEAR scaling mode")
	_check(is_equal_approx(root.scaling_3d_scale, 1.0), "Remove must restore scaling_3d_scale = 1.0")

	scene.queue_free()
	await process_frame
	print("  PASS: Physical camera attach and clean restore verified.")


func _test_broadcast_3d_lut_chlorophyll_and_projector() -> void:
	print("\n--- TEST 3: 33x33x33 Broadcast Golf AgX 3D LUT & Projector Calibration ---")
	var lut := HighFidelityLighting.get_ultra_broadcast_lut_3d(0.0, 1.0, 1.0)
	_check(lut != null, "Broadcast 3D LUT must build cleanly")
	if lut == null:
		return
	_check(lut.get_width() == 33 and lut.get_height() == 33 and lut.get_depth() == 33, "3D LUT must be 33x33x33")
	var slices: Array[Image] = lut.get_data()

	# Pure neon lime-green input (~115 deg HSV: R=0.125, G=0.875, B=0.0625 -> idx (4, 28, 2))
	var lime_in := Color(4.0 / 32.0, 28.0 / 32.0, 2.0 / 32.0, 1.0)
	var lime_out: Color = slices[2].get_pixel(4, 28) if slices.size() == 33 else HighFidelityLighting.evaluate_broadcast_lut_color(lime_in)
	var hsv_in := HighFidelityLighting._rgb_to_hsv(lime_in)
	var hsv_out := HighFidelityLighting._rgb_to_hsv(lime_out)
	_check(hsv_out.x < hsv_in.x, "Chlorophyll calibration must shift neon lime hue (~%.1f) toward olive-emerald (~%.1f)" % [hsv_in.x, hsv_out.x])
	_check(hsv_out.y < hsv_in.y, "Chlorophyll calibration must gently tame neon green saturation (%.3f -> %.3f)" % [hsv_in.y, hsv_out.y])

	# Sky blue must remain essentially unchanged in hue (idx (12, 20, 30))
	var sky_in := Color(12.0 / 32.0, 20.0 / 32.0, 30.0 / 32.0, 1.0)
	var sky_out: Color = slices[30].get_pixel(12, 20) if slices.size() == 33 else HighFidelityLighting.evaluate_broadcast_lut_color(sky_in)
	var sky_hsv_in := HighFidelityLighting._rgb_to_hsv(sky_in)
	var sky_hsv_out := HighFidelityLighting._rgb_to_hsv(sky_out)
	_check(absf(sky_hsv_out.x - sky_hsv_in.x) < 4.0, "Sky blue hue must remain preserved (%.1f vs %.1f)" % [sky_hsv_in.x, sky_hsv_out.x])

	# Projector black lift must raise black point safely
	var proj_lut := HighFidelityLighting.get_ultra_broadcast_lut_3d(0.08, 1.12, 1.0)
	_check(proj_lut != null and proj_lut.get_width() == 33, "Projector 3D LUT must build cleanly")
	var proj_slices: Array[Image] = proj_lut.get_data() if proj_lut != null else []
	var proj_black: Color = proj_slices[0].get_pixel(0, 0) if proj_slices.size() == 33 else HighFidelityLighting.evaluate_broadcast_lut_color(Color.BLACK, 0.08, 1.12, 1.0)
	_check(proj_black.r > 0.06 and proj_black.g > 0.06 and proj_black.b > 0.06, "Projector black lift must raise shadow floor")
	print("  PASS: Broadcast 3D LUT chlorophyll calibration and projector curve verified.")


func _test_ultra_pack_manager_lifecycle() -> void:
	print("\n--- TEST 4: UltraPhotorealPackManager status, SHA-256 & fallback ---")
	UltraPackManager.reset_runtime_state_for_tests()
	var missing_path := "user://dlc/__nonexistent_phase0_test__.pck"
	UltraPackManager.set_override_pack_path_for_tests(missing_path)
	_check(not UltraPackManager.is_pack_installed(), "Missing pack must report not installed")
	_check(not UltraPackManager.is_pack_mounted(), "Missing pack must report not mounted")
	_check(UltraPackManager.get_effective_asset_tier("Ultra") == "High", "Unmounted Ultra v2 assets must fall back to High")
	_check(UltraPackManager.get_effective_asset_tier("Medium") == "Medium", "Medium tier must stay Medium")

	var tmp_file := ProjectSettings.globalize_path("user://dlc/__phase0_hash_test__.bin")
	DirAccess.make_dir_recursive_absolute(tmp_file.get_base_dir())
	var f := FileAccess.open(tmp_file, FileAccess.WRITE)
	f.store_string("heckle-phase0-checksum")
	f.close()
	var real_hash := FileAccess.get_sha256(tmp_file)
	_check(UltraPackManager.verify_sha256(tmp_file, real_hash), "Matching SHA-256 must verify true")
	_check(not UltraPackManager.verify_sha256(tmp_file, "0000deadbeef"), "Mismatched SHA-256 must verify false")
	DirAccess.remove_absolute(tmp_file)

	var bad_mount := UltraPackManager.mount_pack(missing_path)
	_check(not bad_mount, "Mounting missing pack must return false")
	UltraPackManager.reset_runtime_state_for_tests()
	print("  PASS: UltraPhotorealPackManager lifecycle verified.")


func _test_range_settings_phase0_keys() -> void:
	print("\n--- TEST 5: RangeSettings Phase 0 FSR & Projector keys ---")
	var rs := RangeSettings.new()
	for k in ["fsr_mode", "fsr_sharpness", "projector_mode_enabled", "projector_black_lift", "projector_gamma", "projector_contrast"]:
		_check(rs.settings.has(k), "RangeSettings must expose '%s'" % k)
	_check(str(rs.fsr_mode.value) == "Off (4x MSAA)", "fsr_mode must default to Off (4x MSAA)")
	_check(bool(rs.projector_mode_enabled.value) == false, "projector_mode_enabled must default to false")
	print("  PASS: RangeSettings keys verified.")


func _test_project_and_export_guardrails() -> void:
	print("\n--- TEST 6: project.godot & export_presets.cfg guardrails ---")
	var proj := FileAccess.get_file_as_string("res://project.godot")
	_check(proj.contains('renderer/rendering_method.macos="forward_plus"'), "macOS renderer must be unlocked to forward_plus")
	_check(proj.contains("textures/default_filters/anisotropic_filtering_level=4"), "Desktop anisotropy must be set to 4 (16x)")
	_check(proj.contains("anti_aliasing/quality/use_debanding=true"), "Debanding must be enabled")

	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	_check(presets.count('exclude_filter="Courses/Environments/ultra_assets/*,UltraAssets/*"') >= 2,
		"Both Android and iOS export presets must exclude ultra_assets/* and UltraAssets/*")
	print("  PASS: project.godot & export_presets.cfg guardrails verified.")
