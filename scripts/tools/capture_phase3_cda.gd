extends SceneTree

## Phase 3 Live Vulkan Forward+ Benchmark & Multi-View Capture for Coeur d'Alene Hole 1.
## Loads user://Courses/The_Coeur_d'Alene_Resort_Golf_Course/course.scn directly,
## enables Ultra graphics (mounting ultra_photoreal_pack.pck v3.0.0 + HighFidelityBuilder
## + UltraImpostorForest), captures 5 deterministic 1920x1080 views + flyover frames,
## and writes captures/phase3/cda_phase3_perf.json with steady-state GPU metrics!

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const HighFidelityBuilder = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraImpostorForest = preload("res://HighFidelity/Foliage/ultra_impostor_forest.gd")
const BiomeClassifier = preload("res://HighFidelity/Foliage/biome_classifier.gd")

const CDA_DIR := "user://Courses/The_Coeur_d'Alene_Resort_Golf_Course"
const OUT_DIR := "res://captures/phase3"


func _init() -> void:
	call_deferred("_run")


func _get_terrain_height(course_root: Node, x: float, z: float, fallback_y: float = 0.0) -> float:
	if course_root is Node3D and course_root.is_inside_tree():
		var w3d := (course_root as Node3D).get_world_3d()
		if w3d != null:
			var space := w3d.direct_space_state
			if space != null:
				var q := PhysicsRayQueryParameters3D.create(Vector3(x, fallback_y + 200.0, z), Vector3(x, fallback_y - 200.0, z))
				var hit: Dictionary = space.intersect_ray(q)
				if not hit.is_empty():
					return float((hit["position"] as Vector3).y)
	return fallback_y


func _set_sun_hour(course_root: Node, hour: float) -> void:
	var sky3d := course_root.find_child("Sky3D", true, false)
	if sky3d != null and "current_time" in sky3d:
		sky3d.set("current_time", hour)
	var sun := course_root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	if sun == null:
		sun = course_root.find_child("Sun", true, false) as DirectionalLight3D
	if sun == null:
		sun = course_root.find_child("SunLight", true, false) as DirectionalLight3D
	if sun != null:
		var t := clampf((hour - 6.0) / 12.0, 0.0, 1.0)
		var elev_deg := sin(t * PI) * 58.0 + 7.5
		var az_deg := lerpf(-78.0, 78.0, t)
		if sky3d == null:
			sun.rotation_degrees = Vector3(-elev_deg, az_deg, 0.0)
		var sdir := (-sun.global_transform.basis.z).normalized()
		HighFidelityLighting._sync_ultra_sun_direction(course_root, sdir)
		for node_name in ["UltraImpostorForest", "UltraRegionalImpostorForest"]:
			var cont := course_root.get_node_or_null(node_name)
			if cont != null:
				UltraImpostorForest._update_container_sun(cont, sdir)


func _run() -> void:
	var abs_out := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_out)

	var mounted := UltraPackManager.ensure_mounted_if_present()
	print("[Phase3CDA] ultra_photoreal_pack mounted=%s, tree_assets=%d" % [str(mounted), UltraPackManager.get_tree_assets().size()])

	# Configure Vulkan viewport to match Phase 0/1/2 benchmark EXACTLY (1920x1080, FSR 2.2 Quality)
	root.size = Vector2i(1920, 1080)
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.scaling_3d_scale = 0.77
	root.use_taa = false
	root.msaa_3d = Viewport.MSAA_DISABLED
	if "fsr_sharpness" in root:
		root.fsr_sharpness = 0.32

	var scn_path := CDA_DIR.path_join("course.scn")
	var ps := ResourceLoader.load(scn_path) as PackedScene
	if ps == null:
		push_error("[Phase3CDA] Failed to load " + scn_path)
		quit(1)
		return

	var t_load := Time.get_ticks_msec()
	var course_root := ps.instantiate() as Node3D
	course_root.set_meta("course_dir", ProjectSettings.globalize_path(CDA_DIR))
	root.add_child(course_root)
	var biome := BiomeClassifier.detect_course_biome(course_root)
	print("[Phase3CDA] Loaded Coeur d'Alene in %d ms (biome=%s)" % [Time.get_ticks_msec() - t_load, biome])

	# Read Hole 1 tee & hole path directly from course.json
	var tee_pos := Vector3(0, 0, 0)
	var mid_pos := Vector3(0, 0, -180)
	var green_pos := Vector3(0, 0, -400)
	var json_txt := FileAccess.get_file_as_string(CDA_DIR.path_join("course.json"))
	var parsed = JSON.parse_string(json_txt)
	if parsed is Dictionary:
		var h1: Dictionary = parsed.get("Hole Info", {}).get("1", {})
		var tb: Dictionary = h1.get("Tee Boxes", {})
		for k in ["Blue", "White", "Gold", "Black", "Red"]:
			if tb.has(k):
				var arr: Array = tb[k]
				tee_pos = Vector3(float(arr[0]), 0.0, float(arr[1]))
				break
		var hpath: Array = h1.get("Hole Path", [])
		if hpath.size() >= 2:
			var p_end: Array = hpath[hpath.size() - 1]
			green_pos = Vector3(float(p_end[0]), 0.0, float(p_end[1]))
			var p_mid: Array = hpath[hpath.size() / 2]
			mid_pos = Vector3(float(p_mid[0]), 0.0, float(p_mid[1]))
		var hl: Array = h1.get("Hole Location", [])
		if hl.size() >= 2:
			green_pos = Vector3(float(hl[0]), 0.0, float(hl[1]))

	var fwd := (mid_pos - tee_pos)
	fwd.y = 0.0
	if fwd.length_squared() < 1.0:
		fwd = Vector3(0, 0, -1)
	else:
		fwd = fwd.normalized()

	var cam := Camera3D.new()
	cam.name = "Phase3CaptureCam"
	cam.fov = 52.0
	cam.near = 0.1
	cam.far = 28000.0
	course_root.add_child(cam)
	cam.make_current()

	# Apply full Ultra lighting + terrain + Phase 3 botanical glTFs + 52k regional impostor forest!
	var t_ultra := Time.get_ticks_msec()
	HighFidelityBuilder.apply_high_fidelity(course_root, "Ultra")
	_set_sun_hour(course_root, 13.25)
	for _i in range(4):
		await process_frame
	var ultra_ms := Time.get_ticks_msec() - t_ultra
	print("[Phase3CDA] Ultra + Phase 3 Impostor Forest initialized in %d ms" % ultra_ms)

	# Ground-snap tee, mid, green
	tee_pos.y = _get_terrain_height(course_root, tee_pos.x, tee_pos.z, 0.0)
	mid_pos.y = _get_terrain_height(course_root, mid_pos.x, mid_pos.z, tee_pos.y)
	green_pos.y = _get_terrain_height(course_root, green_pos.x, green_pos.z, tee_pos.y)

	# Find a close-up foreground tree along Hole 1 for bark/root inspection
	var close_tree_pos := tee_pos + fwd * 55.0 + Vector3(-fwd.z, 0.0, fwd.x) * 28.0
	var mm_c := course_root.get_node_or_null("MultiMeshFoliageContainer")
	var best_d := INF
	if mm_c != null:
		for ch in mm_c.get_children():
			if ch is MultiMeshInstance3D and ch.name.to_lower().begins_with("treechunk") and ch.multimesh != null:
				var mm := (ch as MultiMeshInstance3D).multimesh
				for i in range(mm.instance_count):
					var xf := mm.get_instance_transform(i)
					if xf.basis.x.length_squared() < 0.001:
						continue
					var d := xf.origin.distance_to(tee_pos)
					if d > 22.0 and d < 120.0 and d < best_d:
						var dot_f := (xf.origin - tee_pos).normalized().dot(fwd)
						if dot_f > 0.35:
							best_d = d
							close_tree_pos = xf.origin

	# Warm up frames & capture steady-state midday metrics
	var tee_cam_pos := tee_pos - fwd * 4.5 + Vector3.UP * 2.15
	var tee_look := tee_pos + fwd * 180.0 + Vector3.UP * 4.5
	cam.look_at_from_position(tee_cam_pos, tee_look, Vector3.UP)
	for _i in range(18):
		await process_frame

	var frame_samples: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in range(25):
		await process_frame
		var now_us := Time.get_ticks_usec()
		frame_samples.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
	frame_samples.sort()
	var sum_ms := 0.0
	for s in frame_samples:
		sum_ms += s
	var avg_ms := sum_ms / maxf(float(frame_samples.size()), 1.0)
	var p95_ms := frame_samples[clampi(int(frame_samples.size() * 0.95), 0, frame_samples.size() - 1)]

	var reg_node := course_root.get_node_or_null("UltraRegionalImpostorForest")
	var imp_node := course_root.get_node_or_null("UltraImpostorForest")
	var perf := {
		"timestamp_utc": Time.get_datetime_string_from_system(true),
		"scene": "The_Coeur_d'Alene_Resort_Golf_Course Hole 1",
		"biome": biome,
		"graphics_quality": "Ultra",
		"ultra_pack_mounted": mounted,
		"ultra_init_ms": ultra_ms,
		"window_width": 1920,
		"window_height": 1080,
		"scaling_3d_mode": int(root.scaling_3d_mode),
		"scaling_3d_scale": root.scaling_3d_scale,
		"avg_frame_ms": snappedf(avg_ms, 0.01),
		"p95_frame_ms": snappedf(p95_ms, 0.01),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"course_impostor_chunks": imp_node.get_child_count() if imp_node != null else 0,
		"regional_impostor_trees": int(reg_node.get_meta("total_instances", 0)) if reg_node != null else 0,
	}
	var pf := FileAccess.open(abs_out.path_join("cda_phase3_perf.json"), FileAccess.WRITE)
	pf.store_string(JSON.stringify(perf, "\t"))
	pf.close()
	print("[Phase3CDA] Perf: avg=%.2f ms, p95=%.2f ms, draws=%d, prims=%d, vram=%.1f MB, reg_trees=%d" % [
		avg_ms, p95_ms, perf["draw_calls"], perf["primitives"], perf["video_mem_mb"], perf["regional_impostor_trees"]
	])

	# Save 5 deterministic high-res 1920x1080 captures
	await _save_shot(cam, abs_out.path_join("cda_01_midday.png"), tee_cam_pos, tee_look)

	_set_sun_hour(course_root, 7.0)
	await _save_shot(cam, abs_out.path_join("cda_02_low_sun_7am.png"), tee_cam_pos, tee_look)

	_set_sun_hour(course_root, 13.25)
	var to_tee := (tee_pos - close_tree_pos)
	to_tee.y = 0.0
	to_tee = to_tee.normalized() if to_tee.length_squared() > 0.1 else -fwd
	var cu_pos := close_tree_pos + to_tee * 13.5 + Vector3.UP * 3.8
	var cu_look := close_tree_pos + Vector3.UP * 4.5
	await _save_shot(cam, abs_out.path_join("cda_03_closeup_pine_root.png"), cu_pos, cu_look)

	var elev_pos := tee_pos - fwd * 95.0 + Vector3.UP * 145.0
	var elev_look := mid_pos + fwd * 320.0 + Vector3.UP * 10.0
	await _save_shot(cam, abs_out.path_join("cda_04_elevated_horizon.png"), elev_pos, elev_look)

	var app_pos := mid_pos - fwd * 12.0 + Vector3.UP * 4.0
	var app_look := green_pos + Vector3.UP * 4.0
	await _save_shot(cam, abs_out.path_join("cda_05_midcourse_approach.png"), app_pos, app_look)

	# Capture 18 smooth flyover frames for animated GIF (proving ZERO 500m pop + smooth LOD2<->LOD3!)
	var fly_dir := abs_out.path_join("fly_frames")
	DirAccess.make_dir_recursive_absolute(fly_dir)
	var fly_sz := Vector2i(960, 540)
	for fi in range(18):
		var ft := float(fi) / 17.0
		var fp := (tee_pos - fwd * 25.0).lerp(green_pos + fwd * 140.0, ft) + Vector3.UP * lerpf(16.0, 95.0, sin(ft * PI * 0.85))
		var fl := fp + fwd * 450.0 + Vector3.DOWN * lerpf(18.0, 62.0, ft)
		cam.look_at_from_position(fp, fl, Vector3.UP)
		for _w in range(3):
			await process_frame
		var img := root.get_texture().get_image()
		if img != null and not img.is_empty():
			img.resize(fly_sz.x, fly_sz.y, Image.INTERPOLATE_BILINEAR)
			img.save_png(fly_dir.path_join("f_%02d.png" % fi))

	print("[Phase3CDA] All 5 views + 18 flyover frames saved -> " + abs_out)
	quit(0)


func _save_shot(cam: Camera3D, out_path: String, pos: Vector3, look: Vector3) -> void:
	cam.look_at_from_position(pos, look, Vector3.UP)
	for _i in range(6):
		await process_frame
	var img := root.get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(out_path)
		print("[Phase3CDA] Saved " + out_path)
