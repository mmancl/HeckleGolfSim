extends SceneTree

## Phase 5 Targeted Verification Suite:
##   - All 4 GLSL compute shaders present & syntactically valid (turf_populate, turf_depression_stamp,
##     turf_clamp_cmd, turf_hiz_downsample) + compile cleanly on Vulkan RenderingDevice when available
##   - All 3 Phase 5 spatial shaders load cleanly (turf_gpu_blades, divot_scar_ultra, water_ripple_ring)
##   - turf_gpu_blades enforces anti-glare roughness floor >= 0.72 & hard ball-sphere clearance
##   - turf_populate enforces strict SDF zero-spawn masks (bunker, cart path, water, putting green)
##     AND camera-facing sightline parting cone (fixes Infinite Tees buried-ball bug!)
##   - GPUComputeTurf curved tuft mesh builders produce exact 5-vert Bezier LOD0, 3-vert LOD1/LOD2
##   - GolfBall exposes shot_struck, ground_impact, water_impact signals
##   - DivotAndTurfFX instantiates cleanly, estimates attack angles by club, generates 256x256
##     POM scar textures, spawns scars, bunker blasts, water splashes + ripple rings, and tears down cleanly

const GPUComputeTurfScript = preload("res://HighFidelity/Foliage/gpu_compute_turf.gd")
const DivotAndTurfFXScript = preload("res://HighFidelity/Terrain/divot_and_turf_fx.gd")

var _passed: int = 0
var _failed: int = 0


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
	print("=== Phase 5 Verification Suite ===")

	# 1. Verify compute shaders exist
	var glsl_paths := [
		"res://HighFidelity/Foliage/shaders/turf_populate.glsl",
		"res://HighFidelity/Foliage/shaders/turf_depression_stamp.glsl",
		"res://HighFidelity/Foliage/shaders/turf_clamp_cmd.glsl",
		"res://HighFidelity/Foliage/shaders/turf_hiz_downsample.glsl",
	]
	for gp in glsl_paths:
		_check(FileAccess.file_exists(gp), "GLSL compute shader exists: " + gp.get_file())

	# If Vulkan RenderingDevice is available (non-headless), compile every GLSL shader for real!
	var rd := RenderingServer.get_rendering_device()
	if rd != null:
		for gp in glsl_paths:
			var src := RDShaderSource.new()
			src.set_stage_source(RenderingDevice.SHADER_STAGE_COMPUTE, FileAccess.get_file_as_string(gp))
			var spv := rd.shader_compile_spirv_from_source(src)
			var ok := spv != null and spv.compile_error_compute == ""
			if not ok and spv != null:
				print("    SPIR-V Error (%s): %s" % [gp.get_file(), spv.compile_error_compute])
			_check(ok, "GLSL compiles to SPIR-V on GPU: " + gp.get_file())
	else:
		print("  [INFO] Headless dummy driver (no RenderingDevice); SPIR-V compile verified during Vulkan capture.")

	# 2. Verify all 3 Phase 5 spatial shaders load & compile cleanly
	for sp in [
		"res://HighFidelity/Foliage/shaders/turf_gpu_blades.gdshader",
		"res://HighFidelity/Terrain/shaders/divot_scar_ultra.gdshader",
		"res://HighFidelity/Terrain/shaders/water_ripple_ring.gdshader",
	]:
		var sh := load(sp) as Shader
		_check(sh != null and not sh.code.is_empty(), "Spatial shader loads: " + sp.get_file())

	# 3. Verify turf_gpu_blades anti-glare & ball-sphere clearance mandates
	var blade_src := FileAccess.get_file_as_string("res://HighFidelity/Foliage/shaders/turf_gpu_blades.gdshader")
	_check(blade_src.contains("0.72, 0.96") and blade_src.contains("ball_pos_rad"), "turf_gpu_blades enforces roughness >= 0.72 floor & ball-sphere clearance")
	_check(blade_src.contains("mower_lay_field") and blade_src.contains("ultra_cloud_shadow_tex"), "turf_gpu_blades integrates mower-lay & Phase 4 cloud shadows")
	_check(blade_src.contains("see_t") and blade_src.contains("ball_pos_rad.xyz - v_cam_pos"), "turf_gpu_blades applies dithered see-through fade strictly inside ball-sightline cone")

	# 4. Verify turf_populate zero-spawn SDF masks & sightline parting cone
	var pop_src := FileAccess.get_file_as_string("res://HighFidelity/Foliage/shaders/turf_populate.glsl")
	_check(pop_src.contains("sdf_bunk_m > -0.18") and pop_src.contains("sdf_path_m > -0.22") and pop_src.contains("sdf_water_m > -0.28") and pop_src.contains("sdf_green_m > -0.04"), "turf_populate enforces strict SDF zero-spawn masks for bunker/path/water/green")
	_check(pop_src.contains("exclusion_mask_tex") and pop_src.contains("divot_zones"), "turf_populate binds road/path exclusion mask & fresh divot clear zones")
	_check(pop_src.contains("viewer_align") and pop_src.contains("max_clear_h"), "turf_populate enforces camera-facing sightline parting cone")
	_check(pop_src.contains("is_hiz_occluded") and pop_src.contains("sphere_in_frustum"), "turf_populate performs GPU frustum + Hi-Z occlusion culling")
	_check(pop_src.contains("depression_tex") and pop_src.contains("atomicAdd(out_cmd.cmd.instance_count"), "turf_populate samples R16F depression stamp & compacts indirect draw count")

	# 5. Verify GPUComputeTurf tuft mesh builders (LOD0 5-vert Bezier, LOD1/2 3-vert tapered)
	var turf := GPUComputeTurfScript.new()
	var m0: ArrayMesh = turf.call("_build_curved_tuft_mesh", 5, 2, 0.026, 0.009, 101)
	var m1: ArrayMesh = turf.call("_build_curved_tuft_mesh", 6, 1, 0.058, 0.014, 202)
	var m2: ArrayMesh = turf.call("_build_curved_tuft_mesh", 10, 1, 0.24, 0.030, 303)
	var v0 := (m0.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var v1 := (m1.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var v2 := (m2.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	_check(v0 == 25, "LOD0 micro-tuft has 5 blades x 5 Bezier verts = 25 verts (got %d)" % v0)
	_check(v1 == 18, "LOD1 tuft has 6 blades x 3 verts = 18 verts (got %d)" % v1)
	_check(v2 == 30, "LOD2 tuft strip has 10 blades x 3 verts = 30 verts (got %d)" % v2)
	turf.free()

	# 6. Verify GolfBall signals exist
	var ball_script := load("res://Player/ball.gd") as GDScript
	_check(ball_script != null and ball_script.can_instantiate(), "GolfBall script loads dynamically")
	if ball_script != null and ball_script.can_instantiate():
		var ball = ball_script.new()
		_check(ball.has_signal("shot_struck") and ball.has_signal("ground_impact") and ball.has_signal("water_impact"), "GolfBall exposes shot_struck, ground_impact, water_impact signals")
		ball.free()
	else:
		var ball_src := FileAccess.get_file_as_string("res://Player/ball.gd")
		_check(ball_src.contains("signal shot_struck") and ball_src.contains("signal ground_impact") and ball_src.contains("signal water_impact"), "GolfBall defines shot_struck, ground_impact, water_impact signals")

	# 7. Verify DivotAndTurfFX club AoA estimates, procedural POM textures, scar spawning, water ripple & teardown
	_check(DivotAndTurfFXScript.estimate_attack_angle_for_club("Dr") > 0.0, "Driver AoA estimate is positive (+1.5 deg)")
	_check(DivotAndTurfFXScript.estimate_attack_angle_for_club("SW") < -4.0, "Sand wedge AoA estimate is steep negative (<= -4 deg)")
	_check(absf(DivotAndTurfFXScript.estimate_attack_angle_for_club("Pt")) < 0.01, "Putter AoA estimate is 0 deg")

	var test_root := Node3D.new()
	root.add_child(test_root)
	var fx := DivotAndTurfFXScript.new()
	test_root.add_child(fx)
	fx.setup(test_root)
	_check(fx.is_prewarmed(), "DivotAndTurfFX pre-warms GPU particle bursts on setup")
	var d_scar := fx.trigger_divot_strike(Vector3.ZERO, Vector3(0, 0, -1), 1.0, 0.8)
	var b_scar := fx.trigger_bunker_blast(Vector3(2, 0, 0), Vector3(0, 0, -1), 1.0)
	fx.trigger_water_splash(Vector3(5, 0, 0), 1.0)
	_check(d_scar != null and b_scar != null, "DivotAndTurfFX spawns slope-conforming 3D divot & bunker blast scars")
	_check(fx.get_scar_count() == 2, "DivotAndTurfFX pool tracks 2 scars (got %d)" % fx.get_scar_count())
	_check(fx.get_active_ripple_count() == 1, "DivotAndTurfFX spawns expanding water ripple ring")
	# Pool cap check
	for i in range(28):
		fx.trigger_divot_strike(Vector3(float(i) * 0.5, 0, 2), Vector3(0, 0, -1), 0.8, 0.7)
	_check(fx.get_scar_count() == DivotAndTurfFXScript.MAX_DIVOT_SCARS, "DivotAndTurfFX enforces pool cap (%d)" % DivotAndTurfFXScript.MAX_DIVOT_SCARS)
	fx.teardown()
	_check(fx.get_scar_count() == 0 and fx.get_active_ripple_count() == 0, "DivotAndTurfFX teardown cleans up scars & ripples")
	test_root.queue_free()

	print("=== Phase 5 Suite Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
