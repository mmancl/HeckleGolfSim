extends SceneTree

## Focused Phase 4 Capture:
##   Mode "--part=cda"  -> Volumetric clouds + shadow time-lapse (6 frames), midday, rain wetness, bunker lip close-up, telemetry
##   Mode "--part=lake" -> Lake Breeze Golf Club waterfront planar reflection close-up (overhanging trees, sky, shoreline wetness, caustics)

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const HighFidelityBuilder = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraLightingGlobals = preload("res://HighFidelity/Lighting/ultra_lighting_globals.gd")
const UltraCloudShadowManager = preload("res://HighFidelity/Lighting/ultra_cloud_shadow_manager.gd")
const UltraPlanarWater = preload("res://HighFidelity/Lighting/ultra_planar_water.gd")
const UltraHybridGI = preload("res://HighFidelity/Lighting/ultra_hybrid_gi.gd")

const CDA_DIR := "user://Courses/The_Coeur_d'Alene_Resort_Golf_Course"
const LAKE_DIR := "user://Courses/Lake_Breeze_Golf_Club"
const OUT_DIR := "res://captures/phase4"


func _init() -> void:
	call_deferred("_run")


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await process_frame


func _sample_y(course_root: Node, x: float, z: float, fallback_y: float = 0.0) -> float:
	if course_root is Node3D and course_root.is_inside_tree():
		var w3d := (course_root as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, fallback_y + 220.0, z), Vector3(x, fallback_y - 220.0, z))
			var hit := w3d.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				return float((hit["position"] as Vector3).y)
	return fallback_y


func _set_sun_hour(course_root: Node, hour: float, is_rain: bool = false, cov: float = -1.0) -> void:
	var tod := course_root.find_child("TimeOfDay", true, false)
	if tod != null and "total_hours" in tod:
		tod.set("total_hours", hour)
		if tod.has_method("_update_celestial_coords"):
			tod.call("_update_celestial_coords")
	var sun := course_root.find_child("SunLight", true, false) as DirectionalLight3D
	if sun == null:
		sun = course_root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	if sun != null:
		if is_rain:
			sun.light_energy = 0.52
			sun.light_color = Color(0.84, 0.88, 0.94)
		elif hour < 7.8:
			sun.light_energy = 2.05
			sun.light_color = Color(1.0, 0.80, 0.56)
		else:
			sun.light_energy = 2.15
			sun.light_color = Color(1.0, 0.96, 0.88)
		var sdir := (-sun.global_transform.basis.z).normalized()
		HighFidelityLighting._sync_ultra_sun_direction(course_root, sdir)
		HighFidelityLighting.sync_ultra_sky_for_weather(course_root, clampf(hour / 13.25, 0.0, 1.0), is_rain, hour)
	var csm := course_root.find_child(UltraCloudShadowManager.NODE_NAME, true, false) as UltraCloudShadowManager
	if csm != null:
		csm.set_weather_state(hour, is_rain, cov, true)


func _save_shot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img != null and not img.is_empty():
		var full := ProjectSettings.globalize_path(OUT_DIR.path_join(filename))
		img.save_png(full)
		print("[Phase4Verify] Saved %s (%dx%d)" % [filename, img.get_width(), img.get_height()])


func _hide_hud_overlays(node: Node) -> void:
	for child in node.find_children("*", "CanvasLayer", true, false):
		(child as CanvasLayer).visible = false


func _read_hole1(course_dir: String) -> Dictionary:
	var res := {"tee": Vector3.ZERO, "mid": Vector3(0, 0, -180), "green": Vector3(0, 0, -380)}
	var jp := course_dir.path_join("course.json")
	if not FileAccess.file_exists(jp):
		return res
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(jp))
	if not (parsed is Dictionary):
		return res
	var h1: Dictionary = parsed.get("Hole Info", {}).get("1", {})
	var tb: Dictionary = h1.get("Tee Boxes", {})
	for k in ["Blue", "White", "Gold", "Black", "Red"]:
		if tb.has(k):
			var a: Array = tb[k]
			res["tee"] = Vector3(float(a[0]), 0.0, float(a[1]))
			break
	var hp: Array = h1.get("Hole Path", [])
	if hp.size() >= 2:
		var pm: Array = hp[hp.size() / 2]
		res["mid"] = Vector3(float(pm[0]), 0.0, float(pm[1]))
		var pe: Array = hp[hp.size() - 1]
		res["green"] = Vector3(float(pe[0]), 0.0, float(pe[1]))
	var hl: Array = h1.get("Hole Location", [])
	if hl.size() >= 2:
		res["green"] = Vector3(float(hl[0]), 0.0, float(hl[1]))
	return res


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	UltraPackManager.ensure_mounted_if_present()

	var part := "cda"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			part = arg.substr(7)
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--part="):
			part = arg.substr(7)

	root.size = Vector2i(1920, 1080)
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.scaling_3d_scale = 0.77
	root.use_taa = false
	root.msaa_3d = Viewport.MSAA_DISABLED
	if "fsr_sharpness" in root:
		root.fsr_sharpness = 0.32

	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null and gs.range_settings.settings.has("graphics_quality"):
		gs.range_settings.settings["graphics_quality"].value = "Ultra"

	if part == "lake":
		await _run_lake()
	else:
		await _run_cda()
	quit(0)


func _run_cda() -> void:
	var ps := ResourceLoader.load(CDA_DIR.path_join("course.scn")) as PackedScene
	if ps == null:
		push_error("[Phase4Verify] Missing CDA course.scn")
		return
	var cda := ps.instantiate() as Node3D
	cda.set_meta("course_dir", ProjectSettings.globalize_path(CDA_DIR))
	root.add_child(cda)
	await _wait_frames(3)
	_hide_hud_overlays(cda)

	var h1 := _read_hole1(CDA_DIR)
	var tee_xz: Vector3 = h1["tee"]
	var mid_xz: Vector3 = h1["mid"]
	var grn_xz: Vector3 = h1["green"]
	var fwd := (mid_xz - tee_xz)
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1.0 else Vector3(0, 0, -1)
	var right := fwd.cross(Vector3.UP).normalized()
	var tee_y := _sample_y(cda, tee_xz.x, tee_xz.z, 0.0)
	var mid_y := _sample_y(cda, mid_xz.x, mid_xz.z, tee_y)
	var grn_y := _sample_y(cda, grn_xz.x, grn_xz.z, tee_y)

	var cam := Camera3D.new()
	cam.fov = 52.0
	cam.near = 0.05
	cam.far = 28000.0
	cda.add_child(cam)
	cam.make_current()

	HighFidelityBuilder.apply_high_fidelity(cda, "Ultra")
	await _wait_frames(18)

	var csm := cda.find_child(UltraCloudShadowManager.NODE_NAME, true, false) as UltraCloudShadowManager
	var hgi := cda.find_child(UltraHybridGI.NODE_NAME, true, false) as UltraHybridGI

	# 1. Midday Tee Box on pure clear_midday HDRI + sculpted 50/50 3D Volumetric Clouds + Cloud Shadows!
	_set_sun_hour(cda, 13.25, false, 0.42)
	cam.global_position = Vector3(tee_xz.x, tee_y + 2.4, tee_xz.z) - fwd * 5.0
	cam.look_at(Vector3(mid_xz.x, mid_y + 6.5, mid_xz.z), Vector3.UP)
	if csm != null:
		csm.set_wind_offset_override(Vector2(0.05, 0.04))
	await _wait_frames(16)
	_save_shot("phase4_04_midday_tee_clouds.png")

	# Measure clean steady-state telemetry
	var frame_ms: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in range(20):
		await process_frame
		var now_us := Time.get_ticks_usec()
		frame_ms.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
	frame_ms.sort()
	var avg_ms := 0.0
	for v in frame_ms:
		avg_ms += v
	avg_ms /= maxf(float(frame_ms.size()), 1.0)
	var p95_ms := frame_ms[clampi(int(floor(float(frame_ms.size() - 1) * 0.95)), 0, frame_ms.size() - 1)]
	var perf := {
		"scene": "The_Coeur_d'Alene_Resort_Golf_Course",
		"graphics_quality": "Ultra",
		"window": [root.size.x, root.size.y],
		"fsr2_scale": root.scaling_3d_scale,
		"avg_frame_ms": snappedf(avg_ms, 0.01),
		"p95_frame_ms": snappedf(p95_ms, 0.01),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"probe_count": hgi.get_probe_count() if hgi != null else 0,
		"has_voxel_gi": hgi.has_voxel_gi() if hgi != null else false,
	}
	var pf := FileAccess.open(ProjectSettings.globalize_path(OUT_DIR.path_join("phase4_cda_perf.json")), FileAccess.WRITE)
	if pf != null:
		pf.store_string(JSON.stringify(perf, "\t"))
		pf.close()
	print("[Phase4Verify] CDA Telemetry: ", JSON.stringify(perf))

	# 2. 6-frame Volumetric Cloud + Ground Cloud Shadow Time-Lapse
	for fi in range(6):
		if csm != null:
			csm.set_wind_offset_override(Vector2(0.05 + float(fi) * 0.085, 0.04 + float(fi) * 0.052))
		await _wait_frames(8)
		_save_shot("phase4_07_clouds_f%02d.png" % fi)

	# 3. Clean Rain Wetness Capture (moody overcast HDRI + darkened sand/turf/wet sheen)
	_set_sun_hour(cda, 11.5, true, 0.90)
	cam.global_position = Vector3(tee_xz.x, tee_y + 2.4, tee_xz.z) - fwd * 5.0
	cam.look_at(Vector3(mid_xz.x, mid_y + 4.5, mid_xz.z), Vector3.UP)
	await _wait_frames(18)
	_save_shot("phase4_05_rain_wetness.png")

	# 4. Bunker Lip Close-Up (target the exact Hole 1 green-side bunker visible right of the red flag in midday view!)
	_set_sun_hour(cda, 13.25, false, 0.42)
	var flag_node := cda.find_child("FlagPin", true, false) as Node3D
	var pin_pos := flag_node.global_position if flag_node != null else Vector3(grn_xz.x, grn_y, grn_xz.z)
	# Frame right alongside Hole 1 green-side bunker looking directly into the carved sand depression & lip
	cam.global_position = pin_pos + right * 20.0 - fwd * 18.0 + Vector3(0.0, 2.2, 0.0)
	cam.look_at(pin_pos + right * 14.0 - fwd * 2.0 + Vector3(0.0, 0.2, 0.0), Vector3.UP)
	await _wait_frames(14)
	_save_shot("phase4_08_bunker_lip_closeup.png")

	HighFidelityBuilder.remove_high_fidelity(cda)
	cda.queue_free()
	await _wait_frames(3)


func _run_lake() -> void:
	var ps := ResourceLoader.load(LAKE_DIR.path_join("course.scn")) as PackedScene
	if ps == null:
		push_error("[Phase4Verify] Missing Lake Breeze course.scn")
		return
	var lake := ps.instantiate() as Node3D
	lake.set_meta("course_dir", ProjectSettings.globalize_path(LAKE_DIR))
	root.add_child(lake)
	await _wait_frames(3)
	_hide_hud_overlays(lake)

	var cam := Camera3D.new()
	cam.fov = 52.0
	cam.near = 0.05
	cam.far = 28000.0
	lake.add_child(cam)
	cam.make_current()

	HighFidelityBuilder.apply_high_fidelity(lake, "Ultra")
	await _wait_frames(14)
	_set_sun_hour(lake, 13.25, false, 0.44)

	# Locate largest water body & frame shoreline + overhanging trees + open lake reflection
	var best_water: MeshInstance3D = null
	var best_area := 0.0
	for child in lake.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi != null and mi.mesh != null and (mi.name.to_lower().begins_with("water") or bool(mi.get_meta("is_water", false))):
			var aabb := mi.global_transform * mi.mesh.get_aabb()
			var area := aabb.size.x * aabb.size.z
			if area > best_area:
				best_area = area
				best_water = mi

	if best_water != null:
		var wa := best_water.global_transform * best_water.mesh.get_aabb()
		var wc := wa.get_center()
		var wy := wa.end.y
		var edge_x := wa.position.x + wa.size.x * 0.22
		var edge_z := wa.end.z + 18.0
		var ground_y := _sample_y(lake, edge_x, edge_z, wy + 2.0)
		cam.global_position = Vector3(edge_x, maxf(ground_y + 2.6, wy + 3.2), edge_z)
		cam.look_at(Vector3(wc.x, wy + 1.5, wa.position.z + wa.size.z * 0.28), Vector3.UP)
		await _wait_frames(22)
		var upw := lake.find_child(UltraPlanarWater.NODE_NAME, true, false) as UltraPlanarWater
		print("[Phase4Verify] Lake Breeze planar water active=%s water_y=%.2f area=%.0f cam=%s" % [
			str(upw.is_active() if upw != null else false), wy, best_area, str(cam.global_position)
		])
		_save_shot("phase4_06_lake_breeze_water.png")

		# Second waterfront angle closer to shoreline edge (checks wet bank + refraction + caustics!)
		cam.global_position = Vector3(wc.x, wy + 1.8, wa.end.z + 4.0)
		cam.look_at(Vector3(wc.x, wy - 0.1, wa.end.z - 14.0), Vector3.UP)
		await _wait_frames(14)
		_save_shot("phase4_09_shoreline_caustics.png")
	else:
		print("[Phase4Verify] No water mesh found on Lake Breeze!")

	HighFidelityBuilder.remove_high_fidelity(lake)
	lake.queue_free()
	await _wait_frames(3)
