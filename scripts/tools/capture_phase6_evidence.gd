extends SceneTree

## Phase 6 Automated Visual Verification & Performance Evidence Capture
## Captures real Vulkan Forward+ screenshots & GPU frame metrics across:
##   1. CDA Course: Hero Clubhouse + Parking Lots & Parked Cars + Hole 1 Props + Water Seam + Twilight Windows
##   2. Flagship 3D Driving Range: Covered Timber Bays (Midday & Twilight), Open Grass Tee Deck, 135yd Pond & Target Greens
##   3. Practice & Minigames Unlocked Ultra: PuttingPractice, Chipping, ClosestToPin, LoftControl, ShapePractice, TrainingArena
##   4. Broadcast Cinema Camera & Catmull-Rom Shot Tracer + Landing Ring

const OUT_DIR := "res://captures"
const CDA_DIR := "user://courses/The_Coeur_d'Alene_Resort_Golf_Course"
const LAKE_DIR := "user://courses/Lake_Breeze_Golf_Club"

const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")
const HighFidelityBuilderGD = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLightingGD = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const UltraLightingGlobalsGD = preload("res://HighFidelity/Lighting/ultra_lighting_globals.gd")
const UltraFlagshipRangeGD = preload("res://HighFidelity/Range/ultra_flagship_range.gd")
const CourseDetailEnhancerGD = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")
const BallTrailScript = preload("res://Player/ball_trail.gd")


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _save_shot(filename: String) -> void:
	for n in root.find_children("*Settings*", "Node", true, false):
		if n is CanvasItem and (n.name.contains("RangeSettings") or n.name.contains("SettingsHub") or n.name.contains("SettingsMenu")):
			(n as CanvasItem).visible = false
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img != null:
		img.save_png(ProjectSettings.globalize_path(OUT_DIR.path_join(filename)))


func _look_from(cam: Camera3D, pos: Vector3, target: Vector3, fov_deg: float = 54.0) -> void:
	cam.global_position = pos
	cam.fov = fov_deg
	var dir := target - pos
	if dir.length_squared() > 0.01:
		cam.look_at(target, Vector3.UP)


func _disable_background_probes() -> void:
	for nm in ["LaunchMonitorManager", "BluetoothManager", "CameraManager", "TCPManager", "MusicManager", "PoseDetectionBridge", "PuttingCameraService"]:
		var n := root.get_node_or_null(nm)
		if n != null:
			n.set_process(false)
			n.set_physics_process(false)
			if n.has_method("stop_all"):
				n.call("stop_all")
			if n.has_method("stop"):
				n.call("stop")


func _unlock_free_camera(scene: Node, cam: Camera3D) -> void:
	for ph in scene.find_children("*", "PhantomCameraHost", true, false):
		ph.set_process(false)
		ph.set_physics_process(false)
		if ph.get_parent() != null:
			ph.queue_free()
	for pc in scene.find_children("*", "PhantomCamera3D", true, false):
		pc.set_process(false)
		pc.set_physics_process(false)
		pc.set("follow_mode", 0)
		pc.set("look_at_mode", 0)
	if cam != null:
		cam.far = 6500.0
		cam.make_current()


func _sample_y(course_root: Node, x: float, z: float, fb: float = 0.0) -> float:
	var lu := CourseDetailEnhancerGD._build_terrain_height_lookup(course_root)
	return CourseDetailEnhancerGD._sample_height(x, z, lu, fb)


func _measure_avg_ms(frames: int = 18) -> Dictionary:
	var rid := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	await _wait_frames(6)
	var cpu_sum := 0.0
	var gpu_sum := 0.0
	var dt_sum := 0.0
	var t0 := Time.get_ticks_usec()
	for _i in range(frames):
		await process_frame
		cpu_sum += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	dt_sum = float(Time.get_ticks_usec() - t0) / 1000.0
	return {
		"frames": frames,
		"avg_cpu_ms": snappedf(cpu_sum / float(frames), 0.01),
		"avg_gpu_ms": snappedf(gpu_sum / float(frames), 0.01),
		"avg_wall_ms": snappedf(dt_sum / float(frames), 0.01),
	}


func _run() -> void:
	print("=== PHASE 6 VISUAL EVIDENCE CAPTURE START ===")
	root.size = Vector2i(1600, 900)
	root.gui_disable_input = true
	_disable_background_probes()
	UltraPackManagerGD.ensure_mounted_if_present()

	var part := "all"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			part = arg.substr(7).to_lower()
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--part="):
			part = arg.substr(7).to_lower()

	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null:
		gs.range_settings.graphics_quality.set_value("Ultra")
		gs.range_settings.ultra_ambient_life_enabled.set_value(true)
		gs.range_settings.range_covered_bay_enabled.set_value(false)
		if "putting_camera_enabled" in gs.range_settings:
			gs.range_settings.putting_camera_enabled.set_value(false)

	var report := {}

	# -----------------------------------------------------------------------
	# PART 1: CDA Course (Hero Clubhouse, Parking+Cars, Hole 1 Props, Twilight Windows)
	# -----------------------------------------------------------------------
	var cda_scn_path := CDA_DIR.path_join("course.scn")
	print("[Phase6Capture] Checking CDA path: ", cda_scn_path, " exists=", FileAccess.file_exists(cda_scn_path))
	# Look up exact path of CDA and run only requested part
	if part in ["all", "courses", "cda"] and FileAccess.file_exists(cda_scn_path):
		var ps := ResourceLoader.load(cda_scn_path) as PackedScene
		var cda := ps.instantiate() as Node3D
		cda.set_meta("course_dir", ProjectSettings.globalize_path(CDA_DIR))
		root.add_child(cda)
		current_scene = cda
		print("[Phase6Capture] CDA added to tree, applying Ultra...")
		await _wait_frames(3)
		HighFidelityBuilderGD.apply_high_fidelity(cda, "Ultra")
		await _wait_frames(18)
		print("[Phase6Capture] CDA Ultra applied! club=", cda.find_child("HeroClubhouse_0", true, false), " park=", cda.get_node_or_null("UltraParkingLots"))

		var cam := Camera3D.new()
		cda.add_child(cam)
		_unlock_free_camera(cda, cam)

		# Frame 1A: Hero Clubhouse + Courtyard Furniture (and adjacent Parking)
		var club := cda.find_child("HeroClubhouse_0", true, false) as Node3D
		var park := cda.get_node_or_null("UltraParkingLots") as Node3D
		var club_fwd := Vector3(0.0, 0.0, 1.0)
		var club_side := Vector3(1.0, 0.0, 0.0)
		if club != null:
			var cp := club.global_position
			var cf := club.global_transform.basis.z * Vector3(1.0, 0.0, 1.0)
			if cf.length_squared() > 0.01:
				club_fwd = cf.normalized()
			club_side = Vector3(-club_fwd.z, 0.0, club_fwd.x)
			var park_c := cp
			if park != null and park.get_child_count() > 0:
				for psub in park.find_children("*", "MultiMeshInstance3D", true, false):
					var mmi := psub as MultiMeshInstance3D
					if mmi != null and mmi.multimesh != null and mmi.multimesh.instance_count > 0:
						park_c = mmi.multimesh.get_instance_transform(0).origin
						break
			# Compute average parked car center across sedans & SUVs
			var park_sum := Vector3.ZERO
			var park_n := 0
			if park != null:
				for psub in park.find_children("*", "MultiMeshInstance3D", true, false):
					var mmi := psub as MultiMeshInstance3D
					if mmi != null and mmi.multimesh != null:
						for mi_i in range(mmi.multimesh.instance_count):
							var xo := mmi.multimesh.get_instance_transform(mi_i).origin
							if xo != Vector3.ZERO:
								park_sum += xo
								park_n += 1
			if park_n > 0:
				park_c = park_sum / float(park_n)
			print("[Phase6Capture] CDA HeroClubhouse pos=", cp, " park_c=", park_c, " n_cars=", park_n, " fwd=", club_fwd)
			# Stand cleanly outside parking lot & Clubhouse footprint (88m from cp) looking across cars toward full Hero Clubhouse
			var to_park := Vector3(park_c.x - cp.x, 0.0, park_c.z - cp.z)
			var out_dir := to_park.normalized() if to_park.length() > 5.0 else club_fwd
			var out_side := Vector3(-out_dir.z, 0.0, out_dir.x)
			var cam_dist := maxf(76.0, to_park.length() + 28.0)
			_look_from(cam, cp + out_dir * cam_dist + out_side * 22.0 + Vector3(0.0, 20.0, 0.0), cp.lerp(park_c, 0.35) + Vector3(0.0, 5.2, 0.0), 54.0)
			await _wait_frames(14)
			await _save_shot("phase6_cda_clubhouse_parking.png")

			# Close-up hero view across sculpted multi-colored parked cars toward clubhouse facade & windows
			_look_from(cam, park_c + out_dir * 14.5 + out_side * 10.5 + Vector3(0.0, 4.4, 0.0), park_c.lerp(cp, 0.42) + Vector3(0.0, 2.8, 0.0), 50.0)
			await _wait_frames(10)
			await _save_shot("phase6_cda_cars_clubhouse_closeup.png")

		# Frame 1B: Hole 1 Tee Sign + Tee-Facing Bench & Amenities + Down-Hole View
		var tee1_pos := Vector3.ZERO
		var fw1_pos := Vector3(0.0, 0.0, 145.0)
		var green1_pos := Vector3(0.0, 0.0, 180.0)
		var jpath := CDA_DIR.path_join("course.json")
		if FileAccess.file_exists(jpath):
			var pj = JSON.parse_string(FileAccess.get_file_as_string(jpath))
			if pj is Dictionary and pj.has("Hole Info") and pj["Hole Info"] is Dictionary:
				var hi: Dictionary = pj["Hole Info"]
				var hkeys := hi.keys()
				hkeys.sort_custom(func(a, b): return str(a).to_int() < str(b).to_int())
				var h1_key := ""
				for k in ["1", "Hole 01", "Hole 1", "01"]:
					if hi.has(k):
						h1_key = k
						break
				if h1_key.is_empty() and not hkeys.is_empty():
					h1_key = str(hkeys[0])
				if not h1_key.is_empty():
					var h1: Dictionary = hi[h1_key]
					var tboxes: Dictionary = h1.get("Tee Boxes", {})
					var hp: Array = h1.get("Hole Path", [])
					var tpt := Vector2.ZERO
					for tk in ["Black", "Championship", "Gold", "Blue", "White", "Red"]:
						if tboxes.has(tk) and tboxes[tk] is Array and (tboxes[tk] as Array).size() >= 2:
							tpt = Vector2(float(tboxes[tk][0]), float(tboxes[tk][1]))
							break
					if tpt == Vector2.ZERO and hp.size() >= 1:
						tpt = Vector2(float(hp[0][0]), float(hp[0][1]))
					tee1_pos = Vector3(tpt.x, _sample_y(cda, tpt.x, tpt.y), tpt.y)
					if hp.size() >= 2:
						var w1 = hp[1]
						fw1_pos = Vector3(float(w1[0]), _sample_y(cda, float(w1[0]), float(w1[1])), float(w1[1]))
						var lp = hp[hp.size() - 1]
						green1_pos = Vector3(float(lp[0]), _sample_y(cda, float(lp[0]), float(lp[1])), float(lp[1]))
		var dir_h1 := fw1_pos - tee1_pos
		if dir_h1.length_squared() < 1.0:
			dir_h1 = green1_pos - tee1_pos
		dir_h1 = Vector3(dir_h1.x, 0.0, dir_h1.z).normalized()
		var right_h1 := Vector3(-dir_h1.z, 0.0, dir_h1.x)
		# Frame Hole 1 from behind-left looking across tee markers, inward-facing cedar bench, TeeSign_Hole_1 & fairway beyond
		_look_from(cam, tee1_pos - dir_h1 * 6.5 - right_h1 * 4.2 + Vector3(0.0, 2.55, 0.0), tee1_pos + dir_h1 * 3.0 + right_h1 * 2.4 + Vector3(0.0, 0.75, 0.0), 62.0)
		await _wait_frames(12)
		await _save_shot("phase6_cda_hole1_tee_props.png")

		# Frame 1C: Broadcast Shot Tracer Catmull-Rom + Landing Ring cleanly down Hole 1 fairway
		var trail := BallTrailScript.new()
		cda.add_child(trail)
		trail.start_trail(tee1_pos + Vector3(0.0, 0.12, 0.0))
		var fw_dist := clampf(tee1_pos.distance_to(fw1_pos), 95.0, 155.0)
		var land_pos := tee1_pos + dir_h1 * fw_dist
		land_pos.y = _sample_y(cda, land_pos.x, land_pos.z) + 0.08
		for step_i in range(1, 24):
			var u := float(step_i) / 23.0
			var pt := tee1_pos.lerp(land_pos, u) + Vector3(0.0, sin(u * PI) * 24.0, 0.0)
			trail.update_trail(pt)
		trail.finalize_trail()
		_look_from(cam, tee1_pos - dir_h1 * 12.0 + right_h1 * 3.5 + Vector3(0.0, 6.5, 0.0), tee1_pos.lerp(land_pos, 0.62) + Vector3(0.0, 7.5, 0.0), 50.0)
		await _wait_frames(10)
		await _save_shot("phase6_cda_shot_tracer.png")
		trail.queue_free()

		# Frame 1D: Twilight Windows Glow & Clubhouse Veranda Glow (cleanly outside 60m building footprint)
		var sun := cda.find_child("SunLight", true, false) as DirectionalLight3D
		if sun != null:
			sun.rotation_degrees = Vector3(-4.5, 42.0, 0.0)
			UltraLightingGlobalsGD.set_dusk_factor(0.92)
			if club != null:
				_look_from(cam, club.global_position + club_fwd * 66.0 + club_side * 22.0 + Vector3(0.0, 13.5, 0.0), club.global_position + Vector3(0.0, 5.5, 0.0), 52.0)
				await _wait_frames(12)
				await _save_shot("phase6_cda_twilight_clubhouse.png")
			UltraLightingGlobalsGD.set_dusk_factor(0.0)

		# Frame 1E: Measure CDA perf
		_look_from(cam, tee1_pos - dir_h1 * 7.5 + Vector3(0.0, 3.2, 0.0), tee1_pos + dir_h1 * 65.0, 54.0)
		report["cda_ultra_perf"] = await _measure_avg_ms(20)

		HighFidelityBuilderGD.remove_high_fidelity(cda)
		await _wait_frames(2)
		cda.queue_free()
		await _wait_frames(6)

	# -----------------------------------------------------------------------
	# PART 2: Lake Breeze Water Planar Reflection Border Check
	# -----------------------------------------------------------------------
	var lake_scn := LAKE_DIR.path_join("course.scn")
	if part in ["all", "courses", "lake"] and FileAccess.file_exists(lake_scn):
		var lps := ResourceLoader.load(lake_scn) as PackedScene
		var lake := lps.instantiate() as Node3D
		lake.set_meta("course_dir", ProjectSettings.globalize_path(LAKE_DIR))
		root.add_child(lake)
		current_scene = lake
		await _wait_frames(3)
		HighFidelityBuilderGD.apply_high_fidelity(lake, "Ultra")
		await _wait_frames(14)
		var lcam := Camera3D.new()
		lcam.far = 5000.0
		lake.add_child(lcam)
		_unlock_free_camera(lake, lcam)
		var wm := lake.find_child("*water*", true, false) as MeshInstance3D
		if wm != null and wm.mesh != null:
			var a := wm.mesh.get_aabb()
			var wc := wm.global_position + a.position + a.size * 0.5
			_look_from(lcam, wc + Vector3(0.0, 14.0, 28.0), wc + Vector3(0.0, 0.0, -18.0), 58.0)
			await _wait_frames(12)
			await _save_shot("phase6_lake_water_seamless.png")
		HighFidelityBuilderGD.remove_high_fidelity(lake)
		await _wait_frames(2)
		lake.queue_free()
		await _wait_frames(6)

	# -----------------------------------------------------------------------
	# PART 3: Flagship 3D Driving Range (Midday Covered, Twilight Covered, Open Deck, 135yd Pond)
	# -----------------------------------------------------------------------
	var rps := ResourceLoader.load("res://Courses/Range/range.tscn") as PackedScene
	if part in ["all", "range"] and rps != null:
		var range_scn := rps.instantiate() as Node3D
		root.add_child(range_scn)
		current_scene = range_scn
		await _wait_frames(5)
		HighFidelityBuilderGD.apply_high_fidelity(range_scn, "Ultra")
		await _wait_frames(18)

		var rcam := Camera3D.new()
		range_scn.add_child(rcam)
		_unlock_free_camera(range_scn, rcam)
		print("[Phase6Capture] Range bays hidden? ", range_scn.get_node_or_null("DrivingRangeBaySetup").visible if range_scn.has_node("DrivingRangeBaySetup") else "missing", " UltraFlagshipRange=", range_scn.get_node_or_null("UltraFlagshipRange"))

		# Midday Default Open-Air Championship Grass Tee Deck View (divots, torn chunks, tee-facing bench, distance signage)
		_look_from(rcam, Vector3(-3.3, 2.25, 2.2), Vector3(105.0, 1.2, -0.5), 60.0)
		await _wait_frames(14)
		await _save_shot("phase6_range_open_deck.png")
		report["range_ultra_perf"] = await _measure_avg_ms(20)

		# Close-up of open tee deck divot strips, torn sod chunks, cedar benches facing tee line & ball washers
		_look_from(rcam, Vector3(-2.6, 1.72, -3.1), Vector3(1.8, 0.22, 0.9), 54.0)
		await _wait_frames(10)
		await _save_shot("phase6_range_open_divots_benches.png")

		# Tight close-up of upgraded smooth Tour golf bags, scrolled tee bench, ball washer + folded towel & divot caddy
		_look_from(rcam, Vector3(3.1, 1.38, -0.8), Vector3(-0.45, 0.68, -3.0), 46.0)
		await _wait_frames(10)
		await _save_shot("phase6_range_props_closeup.png")

		# Close-up of staggered 125-yard target flag (pennant shape, wrapped mast sleeve, ripstop weave & 125 emblem)
		var pin125 := range_scn.find_child("RangeTargetPin_125yd", true, false) as Node3D
		if pin125 != null:
			var fl125 := pin125.get_node_or_null("Flag") as Node3D
			var fly125 := Vector3(fl125.global_transform.basis.x.x, 0.0, fl125.global_transform.basis.x.z).normalized() if fl125 != null else Vector3.RIGHT
			var face125 := Vector3(fl125.global_transform.basis.z.x, 0.0, fl125.global_transform.basis.z.z).normalized() if fl125 != null else Vector3.BACK
			var p125_c := (fl125.global_position if fl125 != null else pin125.global_position + Vector3(0.0, 2.13, 0.0)) + fly125 * 0.27
			_look_from(rcam, p125_c + face125 * 1.45 + fly125 * 0.12 + Vector3(0.0, 0.05, 0.0), p125_c, 34.0)
			await _wait_frames(8)
			await _save_shot("phase6_range_flag125_closeup.png")

		# 135yd Planar Pond + Target Greens, Readable Yardage Boards & Bunkers Mid-Range Overview
		_look_from(rcam, Vector3(88.0, 16.0, 46.0), Vector3(150.0, 0.5, -2.0), 52.0)
		await _wait_frames(12)
		await _save_shot("phase6_range_pond_targets.png")

		# Optional Covered Timber Bay Check (Day + Twilight)
		if gs != null and gs.get("range_settings") != null:
			gs.range_settings.range_covered_bay_enabled.set_value(true)
		UltraFlagshipRangeGD.sync_bay_mode(range_scn)
		_look_from(rcam, Vector3(-4.4, 2.35, 1.8), Vector3(110.0, 1.8, -1.5), 58.0)
		await _wait_frames(10)
		await _save_shot("phase6_range_covered_midday.png")

		var rsun := range_scn.find_child("SunLight", true, false) as DirectionalLight3D
		if rsun != null:
			rsun.rotation_degrees = Vector3(-4.0, 22.0, 0.0)
			UltraLightingGlobalsGD.set_dusk_factor(0.90)
			var env_n := range_scn.find_child("Sky3D", true, false)
			if env_n == null:
				env_n = range_scn.find_child("WorldEnvironment", true, false)
			if env_n is WorldEnvironment and (env_n as WorldEnvironment).environment != null:
				(env_n as WorldEnvironment).environment.ambient_light_energy = 0.22
			_look_from(rcam, Vector3(-5.8, 2.25, 3.2), Vector3(38.0, 1.2, -1.0), 58.0)
			await _wait_frames(12)
			await _save_shot("phase6_range_covered_twilight.png")
			UltraLightingGlobalsGD.set_dusk_factor(0.0)
		if rsun != null:
			rsun.rotation_degrees = Vector3(-42.0, 25.0, 0.0)
		if gs != null and gs.get("range_settings") != null:
			gs.range_settings.range_covered_bay_enabled.set_value(false)
		UltraFlagshipRangeGD.sync_bay_mode(range_scn)

		HighFidelityBuilderGD.remove_high_fidelity(range_scn)
		await _wait_frames(2)
		range_scn.queue_free()
		await _wait_frames(6)

	# -----------------------------------------------------------------------
	# PART 4: All 5 Minigames + Training Arena Unlocked Ultra Visual Captures
	# -----------------------------------------------------------------------
	var practice_specs := [
		{"path": "res://Courses/Minigames/PuttingPractice/putting_practice.tscn", "out": "phase6_putting_ultra.png", "pos": Vector3(-13.5, 3.8, 12.5), "look": Vector3(0.0, 0.2, 0.0)},
		{"path": "res://Courses/Minigames/Chipping/chipping.tscn", "out": "phase6_chipping_ultra.png", "pos": Vector3(-6.5, 5.2, 12.0), "look": Vector3(24.0, 0.2, 0.0)},
		{"path": "res://Courses/Minigames/ClosestToPin/closest_to_pin.tscn", "out": "phase6_closest_ultra.png", "pos": Vector3(-4.2, 2.35, 1.8), "look": Vector3(85.0, 1.2, 0.0)},
		{"path": "res://Courses/Minigames/LoftControl/loft_control.tscn", "out": "phase6_loft_ultra.png", "pos": Vector3(-5.5, 3.2, 3.5), "look": Vector3(45.0, 2.5, 0.0)},
		{"path": "res://Courses/Minigames/ShapePractice/shape_practice.tscn", "out": "phase6_shape_ultra.png", "pos": Vector3(-6.0, 3.8, 4.5), "look": Vector3(120.0, 1.5, 0.0)},
		{"path": "res://Courses/Training/training_arena.tscn", "out": "phase6_training_ultra.png", "pos": Vector3(-5.5, 3.2, 4.0), "look": Vector3(110.0, 1.5, 0.0)},
	]
	if part in ["all", "practice"]:
		for spec in practice_specs:
			var pps := ResourceLoader.load(str(spec["path"])) as PackedScene
			if pps == null:
				continue
			var scn := pps.instantiate() as Node3D
			root.add_child(scn)
			current_scene = scn
			await _wait_frames(5)
			HighFidelityBuilderGD.apply_high_fidelity(scn, "Ultra")
			await _wait_frames(14)
			var pcam := Camera3D.new()
			scn.add_child(pcam)
			_unlock_free_camera(scn, pcam)
			_look_from(pcam, spec["pos"] as Vector3, spec["look"] as Vector3, 56.0)
			await _wait_frames(12)
			await _save_shot(str(spec["out"]))
			HighFidelityBuilderGD.remove_high_fidelity(scn)
			await _wait_frames(2)
			scn.queue_free()
			await _wait_frames(6)

	var report_path := ProjectSettings.globalize_path(OUT_DIR.path_join("phase6_perf_report.json"))
	var merged_report := {}
	if FileAccess.file_exists(report_path):
		var prev = JSON.parse_string(FileAccess.get_file_as_string(report_path))
		if prev is Dictionary:
			merged_report = prev
	for k in report.keys():
		merged_report[k] = report[k]
	var pf := FileAccess.open(report_path, FileAccess.WRITE)
	if pf != null:
		pf.store_string(JSON.stringify(merged_report, "  "))
		pf.close()
	for fn in ["phase6_cda_clubhouse_parking.png", "phase6_range_covered_midday.png", "phase6_putting_ultra.png"]:
		print("[Phase6Capture] Saved ", fn, " exists=", FileAccess.file_exists(OUT_DIR.path_join(fn)))

	print("=== PHASE 6 CAPTURE COMPLETE ===", JSON.stringify(report))
	quit(0)
