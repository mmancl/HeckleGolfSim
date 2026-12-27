extends SceneTree

## Phase 7 Visual Shootout & Multi-Biome Capture Harness
## Renders Vulkan Forward+ 1600x900 verification frames across:
##   1. Settings UI -> Graphics & Projector tab showing Phase 7 Ultra sub-toggles & Adaptive Density
##   2. Coeur d'Alene Hole 1 (Midday, 7 AM Golden Sun, Low Tier Comparison) + Lake Planar Reflection
##   3. Multi-biome built real courses (Parkland Hilly Haven, Sonoran We-Ko-Pa, Water-Carry Lake Breeze)
##   4. Flagship 3D Driving Range Ultra
## Writes objective GPU/wall metrics to res://captures/phase7_shootout_metrics.json.

const OUT_DIR := "res://captures"
const HighFidelityBuilderGD = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLightingGD = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraLightingGlobalsGD = preload("res://HighFidelity/Lighting/ultra_lighting_globals.gd")
const UltraHybridGIGD = preload("res://HighFidelity/Lighting/ultra_hybrid_gi.gd")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _disable_background_probes() -> void:
	for nm in ["PoseDetectionBridge", "PuttingCameraService", "CloudSync"]:
		var n := root.get_node_or_null(nm)
		if n != null:
			n.propagate_call("set_process", [false])
			n.propagate_call("set_physics_process", [false])
	var lmm := root.get_node_or_null("LaunchMonitorManager")
	if lmm != null:
		if lmm.has_method("stop_scan"):
			lmm.call("stop_scan")
		for ch in lmm.get_children():
			ch.propagate_call("set_process", [false])
			if ch is Timer:
				(ch as Timer).stop()


func _save_png(filename: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img != null:
		img.save_png(ProjectSettings.globalize_path(OUT_DIR.path_join(filename)))


func _unlock_cam(scene: Node, cam: Camera3D) -> void:
	for ph in scene.find_children("*", "PhantomCameraHost", true, false):
		ph.set_process(false)
		ph.queue_free()
	for pc in scene.find_children("*", "PhantomCamera3D", true, false):
		pc.set_process(false)
	cam.far = 28000.0
	cam.fov = 52.0
	cam.make_current()


func _measure_perf(frames: int = 24) -> Dictionary:
	var rid := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	await _wait_frames(6)
	var gpu_sum := 0.0
	var cpu_sum := 0.0
	var t0 := Time.get_ticks_usec()
	for _i in range(frames):
		await process_frame
		gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu_sum += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var wall_ms := float(Time.get_ticks_usec() - t0) / (float(frames) * 1000.0)
	return {
		"wall_ms": snappedf(wall_ms, 0.01),
		"gpu_ms": snappedf(gpu_sum / float(frames), 0.01),
		"cpu_rs_ms": snappedf(cpu_sum / float(frames), 0.01),
		"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"prims": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"vram_gb": snappedf(float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1073741824.0, 0.01),
	}


func _capture_settings_ui() -> void:
	var ps := ResourceLoader.load("res://UI/Settings/RangeSettings/range_settings.tscn") as PackedScene
	if ps == null:
		return
	var ui := ps.instantiate()
	root.add_child(ui)
	await _wait_frames(6)
	for btn in ui.find_children("*", "Button", true, false):
		if btn is Button and (btn as Button).text.contains("Graphics"):
			(btn as Button).emit_signal("pressed")
			break
	await _wait_frames(4)
	# Scroll down slightly inside Graphics & Projector scroll container so Phase 7 toggles are centered
	for sc in ui.find_children("*", "ScrollContainer", true, false):
		var s := sc as ScrollContainer
		if s != null and s.is_visible_in_tree():
			s.scroll_vertical = 220
	await _wait_frames(6)
	await _save_png("phase7_settings_graphics_ultra.png")
	ui.queue_free()
	await _wait_frames(4)


func _load_course_cam(course_name: String) -> Dictionary:
	var cdir := "user://courses/%s" % course_name
	var ps := ResourceLoader.load(cdir.path_join("course.scn")) as PackedScene
	if ps == null:
		return {}
	var inst := ps.instantiate() as Node3D
	inst.set_meta("course_dir", ProjectSettings.globalize_path(cdir))
	root.add_child(inst)
	current_scene = inst
	await _wait_frames(4)
	HighFidelityBuilderGD.apply_high_fidelity(inst, "Ultra")
	await _wait_frames(18)

	var cam := Camera3D.new()
	inst.add_child(cam)
	_unlock_cam(inst, cam)
	var anchors := UltraHybridGIGD._read_hole_anchor_points(inst, 1)
	var tee: Vector3 = anchors["tee"]
	var mid: Vector3 = anchors["mid"]
	var dir_xz := Vector3(mid.x - tee.x, 0.0, mid.z - tee.z)
	if dir_xz.length_squared() < 1.0:
		dir_xz = Vector3(0.0, 0.0, -1.0)
	else:
		dir_xz = dir_xz.normalized()
	return {"scene": inst, "cam": cam, "tee": tee, "mid": mid, "dir": dir_xz}


func _run() -> void:
	root.size = Vector2i(1600, 900)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_disable_background_probes()

	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null:
		gs.range_settings.graphics_quality.set_value("Ultra")
		gs.range_settings.fsr_mode.set_value("Quality")

	var report := {}

	# 1. Settings UI -> Graphics & Projector Phase 7 sub-toggles
	await _capture_settings_ui()

	# 2. Coeur d'Alene Hole 1 (Midday, 7 AM Golden Sun, Lake Reflection, Low Tier Comparison)
	var cda_ctx := await _load_course_cam("The_Coeur_d'Alene_Resort_Golf_Course")
	if not cda_ctx.is_empty():
		var cda: Node3D = cda_ctx["scene"]
		var cam: Camera3D = cda_ctx["cam"]
		var tee: Vector3 = cda_ctx["tee"]
		var dir: Vector3 = cda_ctx["dir"]
		cam.global_position = tee - dir * 7.5 + Vector3(0.0, 2.8, 0.0)
		cam.look_at(tee + dir * 95.0 + Vector3(0.0, 2.0, 0.0), Vector3.UP)
		await _wait_frames(12)
		report["cda_midday_ultra"] = await _measure_perf(24)
		await _save_png("phase7_cda_midday_hole1.png")

		# 7 AM Low Sun Golden Hour shot
		var sun := cda.find_child("SunLight", true, false) as DirectionalLight3D
		if sun != null:
			var orig_rot := sun.rotation_degrees
			sun.rotation_degrees = Vector3(-12.0, 48.0, 0.0)
			HighFidelityLightingGD.sync_ultra_sky_for_weather(cda, false, 7.0)
			await _wait_frames(14)
			await _save_png("phase7_cda_7am_golden.png")
			sun.rotation_degrees = orig_rot
			HighFidelityLightingGD.sync_ultra_sky_for_weather(cda, false, 13.25)

		# Lake Reflection View (closest water body)
		var hfb := cda.get_node_or_null("HighFidelityBuilder")
		var pw = hfb.get("planar_water_node") if hfb != null else null
		if pw != null and pw.get("_water_meshes") != null and not (pw.get("_water_meshes") as Array).is_empty():
			var wmi: MeshInstance3D = (pw.get("_water_meshes") as Array)[0]
			var waabb := wmi.global_transform * wmi.mesh.get_aabb()
			var wc := waabb.get_center()
			cam.global_position = Vector3(wc.x + 120.0, waabb.end.y + 11.0, tee.z - 60.0)
			cam.look_at(Vector3(wc.x - 40.0, waabb.end.y + 1.0, tee.z - 220.0), Vector3.UP)
			await _wait_frames(12)
			report["cda_lake_planar"] = await _measure_perf(24)
			await _save_png("phase7_cda_lake_planar.png")

		# Low Tier comparison on Hole 1
		cam.global_position = tee - dir * 7.5 + Vector3(0.0, 2.8, 0.0)
		cam.look_at(tee + dir * 95.0 + Vector3(0.0, 2.0, 0.0), Vector3.UP)
		gs.range_settings.graphics_quality.set_value("Low")
		MobilePerformance.apply_graphics_quality(cda, "Low")
		await _wait_frames(10)
		report["cda_midday_low"] = await _measure_perf(24)
		await _save_png("phase7_cda_low_tier.png")

		gs.range_settings.graphics_quality.set_value("Ultra")
		HighFidelityBuilderGD.remove_high_fidelity(cda)
		cda.queue_free()
		await _wait_frames(6)

	# 3. Parkland / Sonoran Desert / Water-Carry Biomes
	var biome_courses := {
		"parkland_hilly_haven": "Hilly_Haven_Golf_Course",
		"desert_wekopa": "We-Ko-Pa_Golf_Club_(Saguaro_Course)",
		"water_lake_breeze": "Lake_Breeze_Golf_Club",
	}
	for key in biome_courses.keys():
		var ctx := await _load_course_cam(str(biome_courses[key]))
		if not ctx.is_empty():
			var cinst: Node3D = ctx["scene"]
			var cam: Camera3D = ctx["cam"]
			var tee: Vector3 = ctx["tee"]
			var dir: Vector3 = ctx["dir"]
			cam.global_position = tee - dir * 8.0 + Vector3(0.0, 3.2, 0.0)
			cam.look_at(tee + dir * 105.0 + Vector3(0.0, 2.5, 0.0), Vector3.UP)
			await _wait_frames(14)
			report[key] = await _measure_perf(20)
			await _save_png("phase7_%s.png" % key)
			HighFidelityBuilderGD.remove_high_fidelity(cinst)
			cinst.queue_free()
			await _wait_frames(6)

	# 4. Flagship 3D Driving Range
	var rps := ResourceLoader.load("res://Courses/Range/range.tscn") as PackedScene
	if rps != null:
		var range_scn := rps.instantiate() as Node3D
		root.add_child(range_scn)
		current_scene = range_scn
		await _wait_frames(4)
		HighFidelityBuilderGD.apply_high_fidelity(range_scn, "Ultra")
		await _wait_frames(14)
		var rcam := Camera3D.new()
		range_scn.add_child(rcam)
		_unlock_cam(range_scn, rcam)
		rcam.global_position = Vector3(-3.3, 2.25, 2.2)
		rcam.look_at(Vector3(105.0, 1.2, -0.5), Vector3.UP)
		await _wait_frames(12)
		report["range_ultra"] = await _measure_perf(24)
		await _save_png("phase7_range_ultra.png")
		HighFidelityBuilderGD.remove_high_fidelity(range_scn)
		range_scn.queue_free()
		await _wait_frames(4)

	var jf := FileAccess.open(ProjectSettings.globalize_path(OUT_DIR.path_join("phase7_shootout_metrics.json")), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(report, "\t"))
		jf.close()
	print("[Phase7Shootout] Captured all evidence! Metrics=", JSON.stringify(report))
	quit(0)
