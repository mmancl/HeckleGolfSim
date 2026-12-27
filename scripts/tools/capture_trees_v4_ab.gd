extends SceneTree

## Side-by-side Live Vulkan A/B Benchmark & Visual Capture for Track A:
## Classic (v3) vs Hyperreal (v4) on The Coeur d'Alene Resort Golf Course.
##
## Run twice (clean isolated VRAM/frame telemetry):
##   godot.exe --path . --script res://scripts/tools/capture_trees_v4_ab.gd -- --tier v4
##   godot.exe --path . --script res://scripts/tools/capture_trees_v4_ab.gd -- --tier v3

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const HighFidelityBuilder = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraImpostorForest = preload("res://HighFidelity/Foliage/ultra_impostor_forest.gd")

const CDA_DIR := "user://courses/The_Coeur_d'Alene_Resort_Golf_Course"
const OUT_DIR := "res://captures/trees_v4_ab"

var _tier := "v3"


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


func _save_shot(vp: SubViewport, cam: Camera3D, out_path: String, pos: Vector3, look: Vector3, settle_frames: int = 8) -> void:
	cam.global_position = pos
	cam.look_at_from_position(pos, look, Vector3.UP)
	cam.make_current()
	for _i in range(settle_frames):
		await process_frame
	var img := vp.get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(out_path)
		print("[TreesV4AB][%s] Saved %s (cam=%s)" % [_tier, out_path.get_file(), str(cam.global_position.snapped(Vector3(0.1, 0.1, 0.1)))])


func _run() -> void:
	var abs_out := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_out)

	# Disable optional camera/BLE servers for clean isolated capture
	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null:
		if gs.get("golfer_cam_settings") != null and gs.golfer_cam_settings.settings.has("golfer_cam_enabled"):
			gs.golfer_cam_settings.settings["golfer_cam_enabled"].value = false
		if gs.get("range_settings") != null and gs.range_settings.settings.has("ultra_tree_tier"):
			gs.range_settings.settings["ultra_tree_tier"].value = "Hyperreal (v4)" if _tier == "v4" else "Classic (v3)"

	var mounted := UltraPackManager.ensure_mounted_if_present()
	print("[TreesV4AB] tier=%s, ultra_pack=%s, v3_assets=%d, v4_assets=%d, req_v4=%s" % [
		_tier, str(mounted), UltraPackManager.get_tree_assets().size(), UltraPackManager.get_tree_assets_v4().size(), str(UltraPackManager.is_hyperreal_trees_requested())
	])

	root.size = Vector2i(1920, 1080)
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.scaling_3d_scale = 0.77
	root.use_taa = false
	root.msaa_3d = Viewport.MSAA_DISABLED
	if "fsr_sharpness" in root:
		root.fsr_sharpness = 0.32

	var ps := ResourceLoader.load(CDA_DIR.path_join("course.scn")) as PackedScene
	if ps == null:
		printerr("[TreesV4AB] Failed to load Coeur d'Alene course.scn")
		quit(1)
		return

	var course_root := ps.instantiate() as Node3D
	course_root.set_meta("course_dir", ProjectSettings.globalize_path(CDA_DIR))
	root.add_child(course_root)
	for _i in range(4):
		await process_frame

	HighFidelityBuilder.apply_high_fidelity(course_root, "Ultra")
	_set_sun_hour(course_root, 13.25)
	for _i in range(6):
		await process_frame

	# Dedicated isolated capture SubViewport sharing course_root's World3D:
	# 100% immune to range.gd / tee_shot_view.gd cameras & HUD overlays!
	var vp := SubViewport.new()
	vp.name = "TreesV4ABViewport"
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
	cam.name = "TreesV4ABCam"
	cam.fov = 52.0
	cam.near = 0.1
	cam.far = 28000.0
	vp.add_child(cam)
	cam.make_current()

	var parsed: Dictionary = {}
	var raw_json := FileAccess.get_file_as_string(CDA_DIR.path_join("course.json"))
	var p = JSON.parse_string(raw_json)
	if p is Dictionary:
		parsed = p

	var h1 := _read_hole_points(parsed, "Hole 01")
	var h2 := _read_hole_points(parsed, "Hole 02")
	var h3 := _read_hole_points(parsed, "Hole 03")
	for hd in [h1, h2, h3]:
		hd["tee"] = Vector3(hd["tee"].x, _get_terrain_height(course_root, hd["tee"].x, hd["tee"].z, 0.0), hd["tee"].z)
		hd["mid"] = Vector3(hd["mid"].x, _get_terrain_height(course_root, hd["mid"].x, hd["mid"].z, hd["tee"].y), hd["mid"].z)
		hd["green"] = Vector3(hd["green"].x, _get_terrain_height(course_root, hd["green"].x, hd["green"].z, hd["tee"].y), hd["green"].z)

	# Pick hero target tree once (saved by v4 run, reused verbatim by v3 run for pixel-exact comparison!)
	var target_file := abs_out.path_join("hero_tree_target.json")
	var h1_tee: Vector3 = h1["tee"]
	var h1_fwd: Vector3 = h1["fwd"]
	var h2_tee: Vector3 = h2["tee"]
	var h2_fwd: Vector3 = h2["fwd"]
	var h3_tee: Vector3 = h3["tee"]
	var h3_fwd: Vector3 = h3["fwd"]
	var close_tree: Vector3 = h1_tee + h1_fwd * 52.0 + Vector3(-h1_fwd.z, 0.0, h1_fwd.x) * 26.0
	var close_asset := ""
	var mm_c := course_root.get_node_or_null("MultiMeshFoliageContainer")
	var v4_chunks := 0
	var v3_chunks := 0
	var best_d := INF
	if mm_c != null:
		for ch in mm_c.get_children():
			if not (ch is MultiMeshInstance3D) or not ch.name.to_lower().begins_with("treechunk"):
				continue
			var mmi := ch as MultiMeshInstance3D
			var tr := str(mmi.get_meta("phase3_tree_tier", "v3"))
			if tr == "v4": v4_chunks += 1
			else: v3_chunks += 1
			if mmi.multimesh == null:
				continue
			if _tier == "v4" and tr != "v4":
				continue
			var aid := str(mmi.get_meta("phase3_asset_id", ""))
			# Prefer Ponderosa Pine / Douglas Fir foreground tree for close-up inspection
			if _tier == "v4" and not (aid.contains("ponderosa") or aid.contains("douglas")):
				continue
			for ii in range(mmi.multimesh.instance_count):
				var xf := mmi.multimesh.get_instance_transform(ii)
				if xf.basis.x.length_squared() < 0.001:
					continue
				var wp: Vector3 = mmi.global_transform * xf.origin
				var d: float = wp.distance_to(h1_tee)
				if d > 20.0 and d < 120.0 and d < best_d:
					var dot_f: float = (wp - h1_tee).normalized().dot(h1_fwd)
					if dot_f > 0.25:
						best_d = d
						close_tree = wp
						close_asset = aid

	if _tier == "v4":
		var tf := FileAccess.open(target_file, FileAccess.WRITE)
		if tf != null:
			tf.store_string(JSON.stringify({"x": close_tree.x, "y": close_tree.y, "z": close_tree.z, "asset": close_asset}))
			tf.close()
	elif FileAccess.file_exists(target_file):
		var tp = JSON.parse_string(FileAccess.get_file_as_string(target_file))
		if tp is Dictionary:
			close_tree = Vector3(float(tp.get("x", close_tree.x)), float(tp.get("y", close_tree.y)), float(tp.get("z", close_tree.z)))
			close_asset = str(tp.get("asset", close_asset))

	close_tree.y = _get_terrain_height(course_root, close_tree.x, close_tree.z, close_tree.y)

	# Warm up Hole 1 tee and sample steady-state Vulkan frame metrics
	var h1_cam: Vector3 = h1_tee - h1_fwd * 4.5 + Vector3.UP * 2.4
	var h1_look: Vector3 = h1_tee + h1_fwd * 180.0 + Vector3.UP * 5.0
	cam.look_at_from_position(h1_cam, h1_look, Vector3.UP)
	cam.make_current()
	for _i in range(18):
		await process_frame

	var samples: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in range(25):
		await process_frame
		var now_us := Time.get_ticks_usec()
		samples.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
	samples.sort()
	var sum_ms := 0.0
	for s in samples: sum_ms += s
	var avg_ms := sum_ms / maxf(float(samples.size()), 1.0)
	var p95_ms := samples[clampi(int(samples.size() * 0.95), 0, samples.size() - 1)]

	var imp_node := course_root.get_node_or_null("UltraImpostorForest")
	var reg_node := course_root.get_node_or_null("UltraRegionalImpostorForest")
	var lod2_nodes := 0
	var imp_nodes := 0
	if imp_node != null:
		for ch in imp_node.get_children():
			if ch.name.begins_with("LOD2_"): lod2_nodes += 1
			elif ch.name.begins_with("Impostor_"): imp_nodes += 1

	var metrics := {
		"tier": _tier,
		"avg_frame_ms": snappedf(avg_ms, 0.01),
		"p95_frame_ms": snappedf(p95_ms, 0.01),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"v4_chunks": v4_chunks,
		"v3_chunks": v3_chunks,
		"lod2_nodes": lod2_nodes,
		"imp_nodes": imp_nodes,
		"reg_trees": int(reg_node.get_meta("total_instances", 0)) if reg_node != null else 0,
		"hero_tree_asset": close_asset,
	}
	var mf := FileAccess.open(abs_out.path_join("%s_metrics.json" % _tier), FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(metrics, "\t"))
		mf.close()
	print("[TreesV4AB][%s] avg=%.2fms p95=%.2fms draws=%d prims=%d vram=%.1fMB tex=%.1fMB v4_ch=%d v3_ch=%d lod2=%d" % [
		_tier, avg_ms, p95_ms, metrics["draw_calls"], metrics["primitives"], metrics["video_mem_mb"], metrics["texture_mem_mb"], v4_chunks, v3_chunks, lod2_nodes
	])

	# Save identical multi-hole & multi-distance LOD shots (pure SubViewport -> zero HUD!)
	await _save_shot(vp, cam, abs_out.path_join("%s_hole_01_tee.png" % _tier), h1_cam, h1_look, 6)
	await _save_shot(vp, cam, abs_out.path_join("%s_hole_02_tee.png" % _tier), h2_tee - h2_fwd * 4.5 + Vector3.UP * 2.4, h2_tee + h2_fwd * 180.0 + Vector3.UP * 5.0, 6)
	await _save_shot(vp, cam, abs_out.path_join("%s_hole_03_tee.png" % _tier), h3_tee - h3_fwd * 4.5 + Vector3.UP * 2.4, h3_tee + h3_fwd * 180.0 + Vector3.UP * 5.0, 6)

	# Close-up ladder on hero tree: 8m (bark/twigs), 18m (full crown), 40m (LOD0), 150m (LOD1), 350m (LOD2->Impostor)
	var to_tee: Vector3 = (h1_tee - close_tree)
	to_tee.y = 0.0
	to_tee = to_tee.normalized() if to_tee.length_squared() > 0.1 else -h1_fwd
	await _save_shot(vp, cam, abs_out.path_join("%s_closeup_8m.png" % _tier), close_tree + to_tee * 8.5 + Vector3.UP * 3.2, close_tree + Vector3.UP * 5.8, 6)
	await _save_shot(vp, cam, abs_out.path_join("%s_closeup_18m.png" % _tier), close_tree + to_tee * 18.0 + Vector3.UP * 4.5, close_tree + Vector3.UP * 9.5, 6)
	await _save_shot(vp, cam, abs_out.path_join("%s_mid_40m.png" % _tier), close_tree + to_tee * 40.0 + Vector3.UP * 9.0, close_tree + Vector3.UP * 9.5, 6)
	await _save_shot(vp, cam, abs_out.path_join("%s_mid_150m.png" % _tier), close_tree + to_tee * 150.0 + Vector3.UP * 28.0, close_tree + Vector3.UP * 9.5, 6)
	await _save_shot(vp, cam, abs_out.path_join("%s_far_350m.png" % _tier), close_tree + to_tee * 350.0 + Vector3.UP * 62.0, close_tree + Vector3.UP * 9.5, 6)

	print("[TreesV4AB][%s] COMPLETE" % _tier)
	quit(0)
