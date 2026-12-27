extends SceneTree

## Phase 4 Live Vulkan Forward+ Multi-View Validation & Benchmark Harness
## Captures all 5 Phase 4 Validation Gate proofs across Coeur d'Alene Hole 1 & Lake Breeze:
##   1. phase4_01_ball_bunker_closeup.png   (Contact shadows under ball, tee peg & overhanging bunker lip)
##   2. phase4_02_forest_canopy_shadow.png  (Canopy bent-normal GI + dappled shade vs sunlit fairway)
##   3. phase4_03_low_sun_7am.png           (7:00 AM anti-glare + Mie volumetric fog shafts + long 620m shadows)
##   4. phase4_04_midday_tee_clouds.png     (Midday broadcast daylight + volumetric clouds + shadow patches)
##   5. phase4_05_rain_wetness.png          (Rain wetness darkening, puddle ripples, moody overcast HDRI)
##   6. phase4_06_lake_breeze_water.png     (Half-res planar water reflection, shoreline wetness, caustics)
##   7. phase4_07_clouds_timelapse_f*.png   (Animated frames demonstrating drifting clouds + synced ground shadows)
##   + phase4_cda_perf.json                 (Steady-state GPU/frame telemetry on RTX 3080 Laptop GPU)

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const HighFidelityBuilder = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraLightingGlobals = preload("res://HighFidelity/Lighting/ultra_lighting_globals.gd")
const UltraCloudShadowManager = preload("res://HighFidelity/Lighting/ultra_cloud_shadow_manager.gd")
const UltraHybridGI = preload("res://HighFidelity/Lighting/ultra_hybrid_gi.gd")
const UltraPlanarWater = preload("res://HighFidelity/Lighting/ultra_planar_water.gd")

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
			sun.light_energy = 0.48
			sun.light_color = Color(0.84, 0.88, 0.94)
		elif hour < 7.8:
			sun.light_energy = 2.05
			sun.light_color = Color(1.0, 0.80, 0.56)
		elif hour > 16.2:
			sun.light_energy = 1.95
			sun.light_color = Color(1.0, 0.72, 0.48)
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
		print("[Phase4Capture] Saved %s (%dx%d)" % [filename, img.get_width(), img.get_height()])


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


func _spawn_golf_ball_and_tee(parent: Node3D, pos: Vector3) -> Node3D:
	var prop := Node3D.new()
	prop.name = "_Phase4BallAndTee"
	parent.add_child(prop)
	prop.global_position = pos

	var tee_m := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.008
	cyl.bottom_radius = 0.003
	cyl.height = 0.055
	tee_m.mesh = cyl
	var t_mat := StandardMaterial3D.new()
	t_mat.albedo_color = Color(0.86, 0.72, 0.48)
	t_mat.roughness = 0.65
	tee_m.material_override = t_mat
	tee_m.position = Vector3(0.0, 0.025, 0.0)
	prop.add_child(tee_m)

	var ball_m := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.02135
	sph.height = 0.0427
	ball_m.mesh = sph
	var b_mat := StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.95, 0.95, 0.93)
	b_mat.roughness = 0.22
	b_mat.metallic = 0.0
	ball_m.material_override = b_mat
	ball_m.position = Vector3(0.0, 0.072, 0.0)
	prop.add_child(ball_m)

	return prop


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var mounted := UltraPackManager.ensure_mounted_if_present()
	print("[Phase4Capture] ultra_photoreal_pack mounted=%s, hdri_moods=%s" % [str(mounted), str(UltraLightingGlobals.get_available_hdri_moods())])

	# Match Phase 0-3 benchmark resolution & AA (1920x1080, FSR 2.2 Quality)
	root.size = Vector2i(1920, 1080)
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.scaling_3d_scale = 0.77
	root.use_taa = false
	root.msaa_3d = Viewport.MSAA_DISABLED
	if "fsr_sharpness" in root:
		root.fsr_sharpness = 0.32

	# ---- PART A: Coeur d'Alene Hole 1 ----
	var cda_ps := ResourceLoader.load(CDA_DIR.path_join("course.scn")) as PackedScene
	if cda_ps == null:
		push_error("[Phase4Capture] Failed to load Coeur d'Alene course.scn")
		quit(1)
		return
	var cda := cda_ps.instantiate() as Node3D
	cda.set_meta("course_dir", ProjectSettings.globalize_path(CDA_DIR))
	root.add_child(cda)
	await _wait_frames(3)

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

	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null and gs.range_settings.settings.has("graphics_quality"):
		gs.range_settings.settings["graphics_quality"].value = "Ultra"
	HighFidelityBuilder.apply_high_fidelity(cda, "Ultra")
	await _wait_frames(18)

	var fx := HighFidelityLighting.get_active_ultra_compositor_effects()
	var cs_ok: bool = fx.get("contact_shadows") != null and (fx["contact_shadows"] as ContactShadowsCompositor).is_initialized()
	var vc_ok: bool = fx.get("clouds") != null and (fx["clouds"] as VolumetricCloudsCompositor).is_initialized()
	var hgi := cda.find_child(UltraHybridGI.NODE_NAME, true, false) as UltraHybridGI
	var csm := cda.find_child(UltraCloudShadowManager.NODE_NAME, true, false) as UltraCloudShadowManager
	print("[Phase4Capture] ContactShadows init=%s, VolumetricClouds init=%s, Probes=%d, VoxelGI=%s" % [
		str(cs_ok), str(vc_ok), hgi.get_probe_count() if hgi != null else 0, str(hgi.has_voxel_gi() if hgi != null else false)
	])

	# View 1: Midday Tee Box Address + Volumetric Clouds + Cloud Shadows + Telemetry
	_set_sun_hour(cda, 13.25, false, 0.48)
	if csm != null:
		csm.set_wind_offset_override(Vector2(0.12, 0.08))
	cam.global_position = Vector3(tee_xz.x, tee_y + 2.2, tee_xz.z) - fwd * 5.0
	cam.look_at(Vector3(mid_xz.x, mid_y + 4.5, mid_xz.z), Vector3.UP)
	await _wait_frames(16)

	var frame_ms: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in range(28):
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
		"contact_shadows_init": cs_ok,
		"volumetric_clouds_init": vc_ok,
		"hdri_moods": UltraLightingGlobals.get_available_hdri_moods().size(),
		"probe_count": hgi.get_probe_count() if hgi != null else 0,
		"has_voxel_gi": hgi.has_voxel_gi() if hgi != null else false,
		"ultra_pack_mounted": mounted,
	}
	var pf := FileAccess.open(ProjectSettings.globalize_path(OUT_DIR.path_join("phase4_cda_perf.json")), FileAccess.WRITE)
	if pf != null:
		pf.store_string(JSON.stringify(perf, "\t"))
		pf.close()
	print("[Phase4Capture] Telemetry: ", JSON.stringify(perf))

	_save_shot("phase4_04_midday_tee_clouds.png")

	# Animated Cloud & Cloud-Shadow Time-Lapse Frames (6 frames drifting clouds + ground shadows!)
	for fi in range(6):
		if csm != null:
			csm.set_wind_offset_override(Vector2(0.12 + float(fi) * 0.065, 0.08 + float(fi) * 0.042))
		await _wait_frames(8)
		_save_shot("phase4_07_clouds_f%02d.png" % fi)

	# View 2: Ball & Tee Peg Close-Up (sub-centimeter contact shadow proof!)
	var ball_pos := Vector3(tee_xz.x, tee_y, tee_xz.z) + fwd * 1.4
	var b_y := _sample_y(cda, ball_pos.x, ball_pos.z, tee_y)
	ball_pos.y = b_y
	var ball_prop := _spawn_golf_ball_and_tee(cda, ball_pos)
	cam.global_position = ball_pos - fwd * 0.62 + right * 0.34 + Vector3(0.0, 0.24, 0.0)
	cam.look_at(ball_pos + Vector3(0.0, 0.045, 0.0), Vector3.UP)
	if csm != null:
		csm.set_wind_offset_override(Vector2(0.12, 0.08))
	await _wait_frames(12)
	_save_shot("phase4_01_ball_bunker_closeup.png")
	ball_prop.queue_free()

	# View 3: 7:00 AM Low-Sun Morning Stress Test (anti-glare + Mie sun shafts + 620m shadows)
	_set_sun_hour(cda, 7.0, false, 0.34)
	cam.global_position = Vector3(mid_xz.x, mid_y + 3.2, mid_xz.z) - fwd * 16.0
	cam.look_at(Vector3(grn_xz.x, grn_y + 2.0, grn_xz.z), Vector3.UP)
	await _wait_frames(16)
	_save_shot("phase4_03_low_sun_7am.png")

	# View 4: Forest Canopy Edge Shadow View (bent-normal GI vs sunlit fairway!)
	_set_sun_hour(cda, 13.25, false, 0.28)
	cam.global_position = Vector3(mid_xz.x, mid_y + 3.5, mid_xz.z) + right * 26.0
	cam.look_at(Vector3(mid_xz.x, mid_y + 1.0, mid_xz.z) - right * 14.0 + fwd * 18.0, Vector3.UP)
	await _wait_frames(14)
	_save_shot("phase4_02_forest_canopy_shadow.png")

	# View 5: Rain Wetness & Moody Overcast HDRI (cart paths / turf / overcast clouds)
	_set_sun_hour(cda, 11.5, true, 0.90)
	cam.global_position = Vector3(tee_xz.x, tee_y + 3.2, tee_xz.z) - fwd * 9.0
	cam.look_at(Vector3(mid_xz.x, mid_y + 2.2, mid_xz.z), Vector3.UP)
	await _wait_frames(16)
	_save_shot("phase4_05_rain_wetness.png")

	HighFidelityBuilder.remove_high_fidelity(cda)
	cda.queue_free()
	await _wait_frames(6)

	# ---- PART B: Lake Breeze Waterfront Planar Reflection Capture ----
	var lake_ps := ResourceLoader.load(LAKE_DIR.path_join("course.scn")) as PackedScene
	if lake_ps != null:
		var lake := lake_ps.instantiate() as Node3D
		lake.set_meta("course_dir", ProjectSettings.globalize_path(LAKE_DIR))
		root.add_child(lake)
		await _wait_frames(4)

		var l_cam := Camera3D.new()
		l_cam.fov = 52.0
		l_cam.near = 0.05
		l_cam.far = 28000.0
		lake.add_child(l_cam)
		l_cam.make_current()

		HighFidelityBuilder.apply_high_fidelity(lake, "Ultra")
		await _wait_frames(14)
		_set_sun_hour(lake, 13.25, false, 0.44)

		# Find largest visible water body on Lake Breeze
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
			l_cam.global_position = Vector3(wc.x + wa.size.x * 0.45, wy + 5.2, wc.z + wa.size.z * 0.45)
			l_cam.look_at(Vector3(wc.x - wa.size.x * 0.15, wy + 1.8, wc.z - wa.size.z * 0.15), Vector3.UP)
			await _wait_frames(18)
			var upw := lake.find_child(UltraPlanarWater.NODE_NAME, true, false) as UltraPlanarWater
			print("[Phase4Capture] Lake Breeze planar water active=%s water_y=%.2f area=%.0f" % [
				str(upw.is_active() if upw != null else false), wy, best_area
			])
			_save_shot("phase4_06_lake_breeze_water.png")

		HighFidelityBuilder.remove_high_fidelity(lake)
		lake.queue_free()
		await _wait_frames(4)
	else:
		print("[Phase4Capture] Lake Breeze course.scn not found, skipping waterfront view")

	print("[Phase4Capture] Done!")
	quit(0)
