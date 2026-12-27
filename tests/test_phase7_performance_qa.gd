extends SceneTree

## Targeted Phase 7 QA & Performance Verification Suite
## Validates:
##  1. Phase 7 Ultra sub-toggles registration, live config helpers, and GlobalSettings round-trip
##  2. UltraAdaptiveDensity hysteresis & deterministic level transitions (Level 0..3 & disable reset)
##  3. HighFidelityShaderPrewarmer execution & cleanup + desktop shader_baker & mobile exclude_filter audit
##  4. UltraPlanarWater layer-18 exclusion helper & toggle parity
##  5. Multi-tier switching (Low -> Medium -> High -> Ultra -> Low) without stale builders/errors
##  6. Launch-monitor hit_ball -> GolfBall FLIGHT + BallTrail visual response latency (< 100 ms)
##  7. Built real courses load & playable-surface zero-tree clearance integrity audit

const HighFidelityBuilderGD = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLightingGD = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const AdaptiveDensityGD = preload("res://HighFidelity/Core/ultra_adaptive_density.gd")
const PrewarmerGD = preload("res://HighFidelity/Core/high_fidelity_shader_prewarmer.gd")
const TreeClearanceGD = preload("res://HighFidelity/Foliage/tree_clearance_validator.gd")

const BUILT_REAL_COURSES := [
	"The_Coeur_d'Alene_Resort_Golf_Course",
	"Mid_Vallee_Golf_Course",
	"Hilly_Haven_Golf_Course",
	"Bandon_Dunes_Golf_Resort_(Bandon_Trails)",
	"We-Ko-Pa_Golf_Club_(Saguaro_Course)",
	"Devil's_Golf_Course",
	"Lake_Breeze_Golf_Club",
	"Buffalo_Ridge_Springs_Golf_Course",
	"Reid_Municipal_Golf_Course",
	"Westridge_Golf_Course",
]

var _failures: Array[String] = []
var _passes: int = 0


func _init() -> void:
	call_deferred("_run")


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
	else:
		_failures.append(msg)
		push_error("[Phase7Test] FAIL: %s" % msg)


func _run() -> void:
	_test_settings_and_sub_toggles()
	_test_adaptive_density_convergence()
	_test_export_presets_audit()
	_test_planar_water_exclusion_helper()
	await _test_prewarmer_and_tier_parity()
	await _test_launch_monitor_visual_latency()
	await _test_built_courses_clearance_and_load()

	print("[Phase7Test] Summary: passed=%d failed=%d" % [_passes, _failures.size()])
	if not _failures.is_empty():
		for f in _failures:
			print("[Phase7Test] FAILURE: ", f)
		quit(1)
		return
	print("[Phase7Test] ALL TESTS PASSED")
	quit(0)


func _test_settings_and_sub_toggles() -> void:
	var gs := root.get_node_or_null("GlobalSettings")
	_assert(gs != null and gs.get("range_settings") != null, "GlobalSettings.range_settings missing")
	if gs == null or gs.get("range_settings") == null:
		return
	var rs = gs.range_settings
	var required_keys := [
		"ultra_volumetric_clouds_enabled",
		"ultra_planar_water_enabled",
		"ultra_grass_density",
		"ultra_contact_shadows_enabled",
		"ultra_voxel_gi_enabled",
		"ultra_adaptive_density_enabled",
	]
	for k in required_keys:
		_assert(rs.settings.has(k), "Missing RangeSettings key: %s" % k)

	var orig_dens: String = str(rs.settings["ultra_grass_density"].value)
	rs.settings["ultra_grass_density"].set_value("Balanced")
	var cfg_bal: Dictionary = HighFidelityLightingGD.get_grass_density_config()
	_assert(absf(float(cfg_bal.get("scale", 0.0)) - 0.65) < 0.01 and bool(cfg_bal.get("visible", false)), "Balanced grass scale expected 0.65")

	rs.settings["ultra_grass_density"].set_value("Low")
	var cfg_low: Dictionary = HighFidelityLightingGD.get_grass_density_config()
	_assert(absf(float(cfg_low.get("scale", 0.0)) - 0.35) < 0.01 and bool(cfg_low.get("visible", false)), "Low grass scale expected 0.35")

	rs.settings["ultra_grass_density"].set_value("Off")
	var cfg_off: Dictionary = HighFidelityLightingGD.get_grass_density_config()
	_assert(absf(float(cfg_off.get("scale", 1.0)) - 0.0) < 0.01 and not bool(cfg_off.get("visible", true)), "Off grass density expected visible=false")

	rs.settings["ultra_grass_density"].set_value(orig_dens)


func _test_adaptive_density_convergence() -> void:
	var gov := AdaptiveDensityGD.new()
	root.add_child(gov)
	gov.setup(null, true, 1.0)
	_assert(gov.is_adaptive_enabled() and gov.get_current_level() == 0, "AdaptiveDensity should start active at level 0")
	_assert(absf(gov.get_effective_turf_scale() - 1.0) < 0.001, "Level 0 turf scale must be 1.0")

	for _i in range(6):
		gov.evaluate_sample(20.5)
	_assert(gov.get_current_level() == 3, "Sustained 20.5 ms pressure should step AdaptiveDensity to Level 3 (got %d)" % gov.get_current_level())
	_assert(gov.get_effective_turf_scale() <= 0.30, "Level 3 turf scale should be <= 0.30")
	_assert(gov.get_effective_planar_cadence_multiplier() >= 4, "Level 3 planar cadence multiplier should be >= 4")

	for _i in range(14):
		gov.evaluate_sample(10.0)
	_assert(gov.get_current_level() == 0, "Sustained 10.0 ms headroom should recover back to Level 0 (got %d)" % gov.get_current_level())

	gov.evaluate_sample(22.0)
	gov.set_enabled(false)
	_assert(not gov.is_adaptive_enabled() and gov.get_current_level() == 0 and absf(gov.get_effective_turf_scale() - 1.0) < 0.001, "Disabling AdaptiveDensity must reset level and restore 1.0x")
	gov.queue_free()


func _test_export_presets_audit() -> void:
	var txt := FileAccess.get_file_as_string("res://export_presets.cfg")
	_assert(not txt.is_empty(), "Failed to read export_presets.cfg")
	var baker_true_count := txt.count("shader_baker/enabled=true")
	_assert(baker_true_count == 3, "Expected shader_baker/enabled=true on Linux, Windows Desktop & macOS presets (found %d)" % baker_true_count)
	_assert(txt.contains("exclude_filter=\"Courses/Environments/ultra_assets/*,UltraAssets/*,*.elev_ultra,*.regional_dem\""), "Mobile exclude_filter must remain intact")


func _test_planar_water_exclusion_helper() -> void:
	var holder := Node3D.new()
	var mi := MeshInstance3D.new()
	mi.layers = 1
	holder.add_child(mi)
	root.add_child(holder)

	UltraPlanarWater.mark_reflection_excluded(holder, true)
	_assert(mi.layers == UltraPlanarWater.REFLECTION_EXCLUDE_LAYER_BIT, "Reflection-excluded node must move strictly to Layer 18")
	UltraPlanarWater.mark_reflection_excluded(holder, false)
	_assert(mi.layers == 1, "Restoring reflection exclusion must revert original layer bitmask")
	holder.queue_free()


func _test_prewarmer_and_tier_parity() -> void:
	var gs := root.get_node_or_null("GlobalSettings")
	var orig_q: String = str(gs.range_settings.graphics_quality.value)

	var scene := Node3D.new()
	scene.name = "SyntheticTierParityScene"
	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	terrain.mesh = pm
	scene.add_child(terrain)
	var cam := Camera3D.new()
	scene.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.name = "SunLight"
	scene.add_child(sun)
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	var env := Environment.new()
	env.sky = Sky.new()
	we.environment = env
	scene.add_child(we)
	root.add_child(scene)

	var prew := PrewarmerGD.warm_up_scene_async(scene, true)
	_assert(prew != null, "ShaderPrewarmer should instantiate on scene")
	for _i in range(6):
		await process_frame
	_assert(PrewarmerGD.is_scene_warmed(scene), "ShaderPrewarmer should mark scene warmed cleanly")
	_assert(prew == null or int(prew.call("get_warmed_material_count")) >= 5, "ShaderPrewarmer must cover core Ultra shaders & BallTrail")

	for tier in ["Low", "Medium", "High", "Ultra", "Low"]:
		gs.range_settings.graphics_quality.set_value(tier)
		MobilePerformance.apply_graphics_quality(scene, tier)
		await process_frame
		if tier == "Low" or tier == "Medium":
			_assert(scene.get_node_or_null("HighFidelityBuilder") == null, "Tier %s must not keep HighFidelityBuilder active" % tier)
		else:
			_assert(scene.get_node_or_null("HighFidelityBuilder") != null, "Tier %s must attach HighFidelityBuilder" % tier)

	HighFidelityBuilderGD.remove_high_fidelity(scene)
	scene.queue_free()
	await process_frame
	gs.range_settings.graphics_quality.set_value(orig_q)


func _test_launch_monitor_visual_latency() -> void:
	var ps := ResourceLoader.load("res://Courses/Range/range.tscn") as PackedScene
	_assert(ps != null, "Failed to load res://Courses/Range/range.tscn")
	if ps == null:
		return
	var range_scene := ps.instantiate() as Node3D
	root.add_child(range_scene)
	current_scene = range_scene
	for _i in range(4):
		await process_frame

	var player := range_scene.get_node_or_null("Player")
	var lmm := root.get_node_or_null("LaunchMonitorManager")
	_assert(player != null and player.get("ball") != null and lmm != null, "Range Player/Ball/LaunchMonitorManager must initialize cleanly")
	if player != null and player.get("ball") != null and lmm != null:
		var shot := {
			"BallSpeed": 142.0,
			"LaunchAngle": 13.8,
			"HorizontalAngle": 0.4,
			"BackSpin": 2900.0,
			"SideSpin": -140.0,
			"TotalSpin": 2905.0,
			"ClubSpeed": 98.5,
			"AttackAngle": -2.1,
		}
		var t0 := Time.get_ticks_usec()
		lmm.emit_signal("hit_ball", shot)
		var ball_node = player.get("ball")
		var latency_ms := (Time.get_ticks_usec() - t0) / 1000.0
		var in_flight := int(ball_node.get("state")) != 0
		var has_tracer := player.get("current_tracer") != null
		await physics_frame
		await process_frame
		var frame_latency_ms := (Time.get_ticks_usec() - t0) / 1000.0
		print("[Phase7Test] LaunchMonitor->Flight latency=%.2f ms (1st frame=%.2f ms), state=%s, tracer=%s" % [
			latency_ms, frame_latency_ms, str(in_flight), str(has_tracer)
		])
		_assert(in_flight, "Ball must enter FLIGHT state on LaunchMonitorManager.hit_ball")
		_assert(has_tracer, "BallTrail tracer must initialize immediately on LaunchMonitorManager.hit_ball")
		_assert(frame_latency_ms < 100.0, "Launch-monitor-to-ball-flight visual latency %.2f ms exceeded 100 ms target" % frame_latency_ms)

	range_scene.queue_free()
	await process_frame


func _test_built_courses_clearance_and_load() -> void:
	var courses_checked := 0
	var clearance_total_violations := 0
	for course_name in BUILT_REAL_COURSES:
		var cdir := "user://courses/%s" % course_name
		var cscn := cdir.path_join("course.scn")
		var cjson := cdir.path_join("course.json")
		if not FileAccess.file_exists(cscn) or not FileAccess.file_exists(cjson):
			continue
		var ps := ResourceLoader.load(cscn) as PackedScene
		_assert(ps != null, "Failed to load built course.scn: %s" % course_name)
		if ps == null:
			continue
		var cinst := ps.instantiate() as Node3D
		cinst.set_meta("course_dir", ProjectSettings.globalize_path(cdir))
		var terrain := cinst.find_child("UnifiedTerrain", true, false)
		_assert(terrain != null, "%s missing UnifiedTerrain" % course_name)
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(cjson))
		_assert(parsed is Dictionary and parsed.has("Hole Info"), "%s missing valid Hole Info in course.json" % course_name)
		if TreeClearanceGD != null and cinst.get_node_or_null("MultiMeshFoliageContainer") != null:
			var cl_res: Dictionary = TreeClearanceGD.audit_and_prune_scene_trees(cinst, false)
			var viol := int(cl_res.get("violations_found", 0))
			clearance_total_violations += viol
			print("[Phase7Test] Course QA: %s total_trees=%d clearance_violations=%d" % [
				course_name, int(cl_res.get("total_trees", 0)), viol
			])
			_assert(viol == 0, "%s had %d tree clearance violations on tee/green/fairway" % [course_name, viol])
		cinst.free()
		courses_checked += 1
	print("[Phase7Test] Built real courses audited=%d total_clearance_violations=%d" % [courses_checked, clearance_total_violations])
	_assert(courses_checked >= 6, "Expected at least 6 built real courses for QA audit (found %d)" % courses_checked)
