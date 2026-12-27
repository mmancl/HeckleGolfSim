extends SceneTree

## Side-by-side Live Vulkan A/B Benchmark & Visual Capture for Hyperreal Grass & Sand (v2)
## vs Classic (v1) on The Coeur d'Alene Resort Golf Course.
##
## Samples single-viewport steady-state frame time & VRAM FIRST (on `root`, before spawning
## the isolated capture SubViewport), then renders 8 pixel-identical HUD-free views through
## a dedicated 1920x1080 SubViewport sharing `course_root.get_world_3d()`.
##
## Run twice:
##   godot.exe --path . --script res://scripts/tools/capture_turf_sand_ab.gd -- --tier v2
##   godot.exe --path . --script res://scripts/tools/capture_turf_sand_ab.gd -- --tier v1

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const HighFidelityBuilder = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraImpostorForest = preload("res://HighFidelity/Foliage/ultra_impostor_forest.gd")
const MobilePerformance = preload("res://Utils/mobile_performance.gd")

const CDA_DIR := "user://courses/The_Coeur_d'Alene_Resort_Golf_Course"
const OUT_DIR := "res://captures/turf_sand_v2_ab"

var _tier := "v2"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--tier" and i + 1 < args.size():
			_tier = str(args[i + 1]).strip_edges().to_lower()
			i += 2
		else:
			i += 1
	call_deferred("_run")


func _get_terrain_height(course_root: Node, x: float, z: float, fallback_y: float = 0.0) -> float:
	if course_root is Node3D and course_root.is_inside_tree():
		var w3d := (course_root as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, fallback_y + 220.0, z), Vector3(x, fallback_y - 220.0, z))
			var hit: Dictionary = w3d.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				return float((hit["position"] as Vector3).y)
	return fallback_y


func _set_sun_hour(course_root: Node, hour: float) -> void:
	var sky3d := course_root.find_child("Sky3D", true, false)
	if sky3d != null and "current_time" in sky3d:
		sky3d.set("current_time", hour)
	var sun := course_root.find_child("SunLight", true, false) as DirectionalLight3D
	if sun == null:
		sun = course_root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	if sun != null:
		var sdir := (-sun.global_transform.basis.z).normalized()
		HighFidelityLighting._sync_ultra_sun_direction(course_root, sdir)
		for node_name in ["UltraImpostorForest", "UltraRegionalImpostorForest"]:
			var cont := course_root.get_node_or_null(node_name)
			if cont != null:
				UltraImpostorForest._update_container_sun(cont, sdir)


func _read_hole_points(parsed: Dictionary, hole_key: String) -> Dictionary:
	var h: Dictionary = parsed.get("Hole Info", {}).get(hole_key, {})
	if h.is_empty():
		var num := str(int(hole_key.replace("Hole ", "")))
		h = parsed.get("Hole Info", {}).get(num, {})
	var tee := Vector3.ZERO
	var mid := Vector3(0, 0, -160)
	var green := Vector3(0, 0, -340)
	var tb: Dictionary = h.get("Tee Boxes", {})
	for k in ["Blue", "White", "Gold", "Black", "Red"]:
		if tb.has(k):
			var arr: Array = tb[k]
			tee = Vector3(float(arr[0]), 0.0, float(arr[1]))
			break
	var hpath: Array = h.get("Hole Path", [])
	if hpath.size() >= 2:
		var p_mid: Array = hpath[hpath.size() / 2]
		mid = Vector3(float(p_mid[0]), 0.0, float(p_mid[1]))
		var p_end: Array = hpath[hpath.size() - 1]
		green = Vector3(float(p_end[0]), 0.0, float(p_end[1]))
	var hl: Array = h.get("Hole Location", [])
	if hl.size() >= 2:
		green = Vector3(float(hl[0]), 0.0, float(hl[1]))
	var fwd := (mid - tee)
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1.0 else Vector3(0, 0, -1)
	return {"tee": tee, "mid": mid, "green": green, "fwd": fwd}


func _set_terrain_hole_context(course_root: Node, tee_pos: Vector3, fwd: Vector3) -> void:
	var mdir := Vector2(fwd.x, fwd.z).normalized()
	for tname in ["UnifiedTerrain", "Terrain", "TerrainMesh"]:
		var tn := course_root.find_child(tname, true, false) as MeshInstance3D
		if tn == null:
			continue
		var mats: Array[ShaderMaterial] = []
		if tn.material_override is ShaderMaterial:
			mats.append(tn.material_override as ShaderMaterial)
		if tn.get_surface_override_material(0) is ShaderMaterial:
			mats.append(tn.get_surface_override_material(0) as ShaderMaterial)
		if tn.mesh != null and tn.mesh.get_surface_count() > 0 and tn.mesh.surface_get_material(0) is ShaderMaterial:
			mats.append(tn.mesh.surface_get_material(0) as ShaderMaterial)
		for m in mats:
			m.set_shader_parameter("hole_mow_direction", mdir)
			m.set_shader_parameter("active_tee_pos", tee_pos)


func _find_bunker_and_edge_targets(course_root: Node, h1_tee: Vector3, h1_fwd: Vector3) -> Dictionary:
	# Default fallback coordinates (overridden by live SDF / BunkerLipStrips scan)
	var right_v := Vector3(-h1_fwd.z, 0.0, h1_fwd.x)
	var bunk_pos: Vector3 = h1_tee + h1_fwd * 42.0 + right_v * 18.0
	var bunk_found := false

	# Prefer the nearest BunkerLipStrip visible ahead of Hole 1 tee
	var lips := course_root.find_child("BunkerLipStrips", true, false) as Node3D
	var best_d := INF
	if lips != null:
		for ch in lips.get_children():
			if not (ch is MeshInstance3D) or (ch as MeshInstance3D).mesh == null:
				continue
			var mi := ch as MeshInstance3D
			var aabb := mi.mesh.get_aabb()
			var wp: Vector3 = mi.global_transform * (aabb.position + aabb.size * 0.5)
			var to_b := wp - h1_tee
			to_b.y = 0.0
			var d := to_b.length()
			if d > 12.0 and d < 140.0 and to_b.normalized().dot(h1_fwd) > 0.35 and d < best_d:
				best_d = d
				bunk_pos = wp
				bunk_found = true

	var fw_edge_pos: Vector3 = h1_tee + h1_fwd * 28.0 + right_v * 10.0
	var deep_rough_pos: Vector3 = h1_tee + h1_fwd * 32.0 - right_v * 20.0
	return {
		"bunker": bunk_pos,
		"bunker_found": bunk_found,
		"fairway_edge": fw_edge_pos,
		"deep_rough": deep_rough_pos,
	}


func _save_shot(vp: SubViewport, cam: Camera3D, out_path: String, pos: Vector3, look: Vector3, settle_frames: int = 8) -> void:
	cam.global_position = pos
	cam.look_at_from_position(pos, look, Vector3.UP)
	cam.make_current()
	for _i in range(settle_frames):
		await process_frame
	var img := vp.get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(out_path)
		print("[TurfSandAB][%s] Saved %s (cam=%s)" % [_tier, out_path.get_file(), str(cam.global_position.snapped(Vector3(0.1, 0.1, 0.1)))])


func _run() -> void:
	var abs_out := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_out)

	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null:
		gs.suppress_save = true
		if gs.get("golfer_cam_settings") != null and gs.golfer_cam_settings.settings.has("golfer_cam_enabled"):
			gs.golfer_cam_settings.settings["golfer_cam_enabled"].value = false
		if gs.get("range_settings") != null:
			if gs.range_settings.settings.has("graphics_quality"):
				gs.range_settings.settings["graphics_quality"].value = "Ultra"
			if gs.range_settings.settings.has("ultra_turf_sand_tier"):
				gs.range_settings.settings["ultra_turf_sand_tier"].value = "Hyperreal (v2)" if _tier == "v2" else "Classic (v1)"
			if gs.range_settings.settings.has("ultra_tree_tier"):
				gs.range_settings.settings["ultra_tree_tier"].value = "Hyperreal (v4)"

	var mounted := UltraPackManager.ensure_mounted_if_present()
	print("[TurfSandAB] tier=%s, ultra_pack=%s" % [_tier, str(mounted)])

	root.size = Vector2i(1920, 1080)
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.scaling_3d_scale = 0.77
	root.use_taa = false
	root.msaa_3d = Viewport.MSAA_DISABLED
	if "fsr_sharpness" in root:
		root.fsr_sharpness = 0.32

	var ps := ResourceLoader.load(CDA_DIR.path_join("course.scn")) as PackedScene
	if ps == null:
		printerr("[TurfSandAB] Failed to load Coeur d'Alene course.scn")
		quit(1)
		return

	var course_root := ps.instantiate() as Node3D
	course_root.set_meta("course_dir", ProjectSettings.globalize_path(CDA_DIR))
	root.add_child(course_root)
	for _i in range(4):
		await process_frame

	MobilePerformance.apply_graphics_quality(course_root, "Ultra")
	HighFidelityBuilder.apply_high_fidelity(course_root, "Ultra")
	var ut_node := course_root.find_child("UnifiedTerrain", true, false) as MeshInstance3D
	if ut_node != null and ut_node.material_override is ShaderMaterial:
		var ut_m := ut_node.material_override as ShaderMaterial
		print("[TurfSandAB][%s] terrain_shader=%s hyperreal_turf_v2=%s" % [
			_tier,
			ut_m.shader.resource_path if ut_m.shader != null else "null",
			str(ut_m.get_shader_parameter("hyperreal_turf_v2")),
		])
	_set_sun_hour(course_root, 13.25)
	for _i in range(18):
		await process_frame

	# Clean single-viewport steady-state metrics BEFORE creating the capture SubViewport
	var samples: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in range(30):
		await process_frame
		var now_us := Time.get_ticks_usec()
		samples.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
	samples.sort()
	var sum_ms := 0.0
	for s in samples:
		sum_ms += s
	var avg_ms := sum_ms / maxf(float(samples.size()), 1.0)
	var p95_ms := samples[clampi(int(samples.size() * 0.95), 0, samples.size() - 1)]

	var metrics := {
		"tier": _tier,
		"avg_frame_ms": snappedf(avg_ms, 0.01),
		"p95_frame_ms": snappedf(p95_ms, 0.01),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
	}
	var mf := FileAccess.open(abs_out.path_join("%s_metrics.json" % _tier), FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(metrics, "\t"))
		mf.close()
	print("[TurfSandAB][%s] SINGLE-VP avg=%.2fms p95=%.2fms draws=%d prims=%d vram=%.1fMB tex=%.1fMB" % [
		_tier, avg_ms, p95_ms, metrics["draw_calls"], metrics["primitives"], metrics["video_mem_mb"], metrics["texture_mem_mb"]
	])

	var parsed: Dictionary = {}
	var raw_json := FileAccess.get_file_as_string(CDA_DIR.path_join("course.json"))
	var p = JSON.parse_string(raw_json)
	if p is Dictionary:
		parsed = p

	var h1 := _read_hole_points(parsed, "Hole 01")
	var h2 := _read_hole_points(parsed, "Hole 02")
	var h3 := _read_hole_points(parsed, "Hole 03")
	for hd in [h1, h2, h3]:
		var t0: Vector3 = hd["tee"]
		var m0: Vector3 = hd["mid"]
		var g0: Vector3 = hd["green"]
		hd["tee"] = Vector3(t0.x, _get_terrain_height(course_root, t0.x, t0.z, 0.0), t0.z)
		hd["mid"] = Vector3(m0.x, _get_terrain_height(course_root, m0.x, m0.z, hd["tee"].y), m0.z)
		hd["green"] = Vector3(g0.x, _get_terrain_height(course_root, g0.x, g0.z, hd["tee"].y), g0.z)

	var h1_tee: Vector3 = h1["tee"]
	var h1_fwd: Vector3 = h1["fwd"]
	var h2_tee: Vector3 = h2["tee"]
	var h2_fwd: Vector3 = h2["fwd"]
	var h3_tee: Vector3 = h3["tee"]
	var h3_fwd: Vector3 = h3["fwd"]

	var targets := _find_bunker_and_edge_targets(course_root, h1_tee, h1_fwd)
	var bunk_p: Vector3 = targets["bunker"]
	bunk_p.y = _get_terrain_height(course_root, bunk_p.x, bunk_p.z, h1_tee.y)
	var fw_edge_p: Vector3 = targets["fairway_edge"]
	fw_edge_p.y = _get_terrain_height(course_root, fw_edge_p.x, fw_edge_p.z, h1_tee.y)
	var deep_r_p: Vector3 = targets["deep_rough"]
	deep_r_p.y = _get_terrain_height(course_root, deep_r_p.x, deep_r_p.z, h1_tee.y)
	print("[TurfSandAB][%s] bunker_found=%s pos=%s" % [_tier, str(targets["bunker_found"]), str(bunk_p.snapped(Vector3(0.1, 0.1, 0.1)))])

	# Dedicated isolated capture SubViewport sharing course_root's World3D (HUD-free, camera-locked!)
	var vp := SubViewport.new()
	vp.name = "TurfSandABViewport"
	vp.size = Vector2i(1920, 1080)
	vp.world_3d = course_root.get_world_3d()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	vp.scaling_3d_scale = 0.77
	vp.use_taa = false
	vp.msaa_3d = Viewport.MSAA_DISABLED
	if "fsr_sharpness" in vp:
		vp.fsr_sharpness = 0.32
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var cam := Camera3D.new()
	cam.name = "TurfSandABCam"
	cam.fov = 52.0
	cam.near = 0.1
	cam.far = 28000.0
	vp.add_child(cam)
	cam.make_current()

	# Hole tees with accurate per-hole mow direction & active tee position
	_set_terrain_hole_context(course_root, h1_tee, h1_fwd)
	await _save_shot(vp, cam, abs_out.path_join("%s_hole_01_tee.png" % _tier), h1_tee - h1_fwd * 4.5 + Vector3.UP * 2.4, h1_tee + h1_fwd * 180.0 + Vector3.UP * 5.0, 8)

	_set_terrain_hole_context(course_root, h2_tee, h2_fwd)
	await _save_shot(vp, cam, abs_out.path_join("%s_hole_02_tee.png" % _tier), h2_tee - h2_fwd * 4.5 + Vector3.UP * 2.4, h2_tee + h2_fwd * 180.0 + Vector3.UP * 5.0, 8)

	_set_terrain_hole_context(course_root, h3_tee, h3_fwd)
	await _save_shot(vp, cam, abs_out.path_join("%s_hole_03_tee.png" % _tier), h3_tee - h3_fwd * 4.5 + Vector3.UP * 2.4, h3_tee + h3_fwd * 180.0 + Vector3.UP * 5.0, 8)

	# Close-up shots back on Hole 1
	_set_terrain_hole_context(course_root, h1_tee, h1_fwd)
	var to_tee_b: Vector3 = (h1_tee - bunk_p)
	to_tee_b.y = 0.0
	to_tee_b = to_tee_b.normalized() if to_tee_b.length_squared() > 0.1 else -h1_fwd
	await _save_shot(vp, cam, abs_out.path_join("%s_bunker_closeup_5m.png" % _tier), bunk_p + to_tee_b * 7.5 + Vector3.UP * 3.8, bunk_p + Vector3.UP * -0.1, 8)

	# Tight 4m fairway-to-rough seam (check weed-free fairway, height-interlocking, zero stipple dots)
	await _save_shot(vp, cam, abs_out.path_join("%s_fairway_edge_4m.png" % _tier), fw_edge_p - h1_fwd * 4.8 + Vector3.UP * 1.9, fw_edge_p + h1_fwd * 3.5 + Vector3.UP * 0.05, 8)

	# Tight 6m deep rough / native fescue shot (check Phase 3 golden seed-stalks & straw wisps)
	await _save_shot(vp, cam, abs_out.path_join("%s_deep_rough_6m.png" % _tier), deep_r_p - h1_fwd * 5.2 + Vector3.UP * 1.6, deep_r_p + h1_fwd * 3.5 + Vector3.UP * 0.15, 8)

	# Mid & far overview checks (check mowing stripes & raked bunkers with zero moiré!)
	var right_h1 := Vector3(-h1_fwd.z, 0.0, h1_fwd.x)
	await _save_shot(vp, cam, abs_out.path_join("%s_overview_150m.png" % _tier), h1_tee - h1_fwd * 45.0 + right_h1 * 55.0 + Vector3.UP * 58.0, h1_tee + h1_fwd * 120.0, 8)
	await _save_shot(vp, cam, abs_out.path_join("%s_overview_350m.png" % _tier), h1_tee - h1_fwd * 95.0 + right_h1 * 120.0 + Vector3.UP * 115.0, h1_tee + h1_fwd * 160.0, 8)

	print("[TurfSandAB][%s] COMPLETE" % _tier)
	quit(0)
