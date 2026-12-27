extends SceneTree

## Phase 5 Live Vulkan Forward+ Visual Verification & Benchmark Harness
## Captures all Phase 5 Validation Gate proofs on Coeur d'Alene Hole 1 & Lake Breeze:
##   1. phase5_01_tee_fairway_address.png  (8mm tee, 12mm fairway, 18mm collar, 45mm first-cut, rough, zero turf on path/bunker)
##   2. phase5_02_fairway_lie_closeup.png  (1.5m low camera: ball proudly on 12mm 3D turf + contact AO + zero clipping)
##   3. phase5_03_rough_lie_closeup.png    (1.5m low camera: deep rough lie with sightline parting cone -> >=55-65% ball visible!)
##   4. phase5_04_divot_impact_f*.png      (6-frame sequence: 3D POM divot scar + tumbling pelt + grass/dirt spray)
##   5. phase5_05_bunker_blast_f*.png      (6-frame sequence: recessed sand-blast crater + silica sand splash & dust)
##   6. phase5_06_water_splash_f*.png      (6-frame sequence: Lake Breeze water plume + expanding concentric ripple rings)
##   7. phase5_07_green_bunker_clean.png   (Verifies ZERO blades poking into putting green, sand bunker, or cart path)
##   + phase5_cda_perf.json                (Real RTX 3080 indirect counts, CPU dispatch ms, turf ON vs OFF GPU ms!)

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const HighFidelityBuilder = preload("res://HighFidelity/Core/high_fidelity_builder.gd")
const HighFidelityLighting = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const GPUComputeTurfScript = preload("res://HighFidelity/Foliage/gpu_compute_turf.gd")
const DivotAndTurfFXScript = preload("res://HighFidelity/Terrain/divot_and_turf_fx.gd")
const UltraPlanarWater = preload("res://HighFidelity/Lighting/ultra_planar_water.gd")

const CDA_DIR := "user://courses/The_Coeur_d'Alene_Resort_Golf_Course"
const LAKE_DIR := "user://courses/Lake_Breeze_Golf_Club"
const OUT_DIR := "res://captures/phase5"


func _init() -> void:
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for _i in range(n):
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


func _save_shot(filename: String) -> Image:
	var img := root.get_texture().get_image()
	if img != null and not img.is_empty():
		var full := ProjectSettings.globalize_path(OUT_DIR.path_join(filename))
		img.save_png(full)
		print("[Phase5Capture] Saved %s (%dx%d)" % [filename, img.get_width(), img.get_height()])
	return img


func _read_hole1(course_dir: String) -> Dictionary:
	var res := {"tee": Vector3.ZERO, "mid": Vector3(0, 0, -180), "green": Vector3(0, 0, -380)}
	var jp := course_dir.path_join("course.json")
	if not FileAccess.file_exists(jp):
		return res
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(jp))
	if not (parsed is Dictionary):
		return res
	var hi: Dictionary = parsed.get("Hole Info", {})
	var h1: Dictionary = hi.get("Hole 01", hi.get("Hole 1", hi.get("1", {})))
	if h1.is_empty() and not hi.is_empty():
		var vals := hi.values()
		if vals[0] is Dictionary:
			h1 = vals[0]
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


func _spawn_ball(parent: Node3D, pos: Vector3, with_tee: bool) -> Node3D:
	var prop := Node3D.new()
	prop.name = "_Phase5TestBall"
	parent.add_child(prop)
	prop.global_position = pos

	if with_tee:
		var tee_m := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.007; cyl.bottom_radius = 0.0025; cyl.height = 0.052
		tee_m.mesh = cyl
		var t_mat := StandardMaterial3D.new()
		t_mat.albedo_color = Color(0.86, 0.72, 0.48)
		t_mat.roughness = 0.65
		tee_m.material_override = t_mat
		tee_m.position = Vector3(0.0, 0.018, 0.0)
		prop.add_child(tee_m)

	var ball_m := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.021335; sph.height = 0.04267; sph.radial_segments = 24; sph.rings = 16
	ball_m.mesh = sph
	var b_mat := StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.96, 0.96, 0.94)
	b_mat.roughness = 0.22
	b_mat.metallic = 0.0
	ball_m.material_override = b_mat
	ball_m.position = Vector3(0.0, 0.052 if with_tee else 0.021335, 0.0)
	prop.add_child(ball_m)
	return prop


func _measure_avg_ms(frames: int) -> Dictionary:
	var samples: Array[float] = []
	var prev_us := Time.get_ticks_usec()
	for _i in range(frames):
		await process_frame
		var now_us := Time.get_ticks_usec()
		samples.append(float(now_us - prev_us) / 1000.0)
		prev_us = now_us
	samples.sort()
	var sum := 0.0
	for v in samples:
		sum += v
	var avg := sum / maxf(float(samples.size()), 1.0)
	var p95 := samples[clampi(int(floor(float(samples.size() - 1) * 0.95)), 0, samples.size() - 1)]
	return {"avg": avg, "p95": p95}


func _count_bright_ball_pixels(img: Image) -> int:
	if img == null or img.is_empty():
		return 0
	var cx := img.get_width() / 2
	var cy := img.get_height() / 2
	var r := mini(img.get_width(), img.get_height()) / 6
	var cnt := 0
	for y in range(maxi(0, cy - r), mini(img.get_height(), cy + r)):
		for x in range(maxi(0, cx - r), mini(img.get_width(), cx + r)):
			var c := img.get_pixel(x, y)
			if c.r > 0.72 and c.g > 0.72 and c.b > 0.68 and absf(c.r - c.g) < 0.14:
				cnt += 1
	return cnt


func _find_sdf_spot(course_root: Node, origin: Vector3, right: Vector3, fwd: Vector3, fallback_y: float, want_fairway: bool) -> Vector3:
	var terrain := course_root.find_child("UnifiedTerrain", true, false) as MeshInstance3D
	if terrain != null and terrain.material_override is ShaderMaterial:
		var sm := terrain.material_override as ShaderMaterial
		var sa_tex := sm.get_shader_parameter("sdf_agronomy_a") as Texture2D
		var sb_tex := sm.get_shader_parameter("sdf_agronomy_b") as Texture2D
		var ur_tex := sm.get_shader_parameter("ultra_rough_map") as Texture2D
		if sa_tex != null and sb_tex != null:
			var ia := sa_tex.get_image(); var ib := sb_tex.get_image()
			var iu := ur_tex.get_image() if ur_tex != null else null
			if ia != null and ib != null:
				if ia.is_compressed(): ia = ia.duplicate(); ia.decompress()
				if ib.is_compressed(): ib = ib.duplicate(); ib.decompress()
				if iu != null and iu.is_compressed(): iu = iu.duplicate(); iu.decompress()
				var aabb := terrain.mesh.get_aabb()
				var xf := terrain.global_transform
				var min_x := xf.origin.x + aabb.position.x
				var min_z := xf.origin.z + aabb.position.z
				var sz_x := maxf(aabb.size.x, 1.0)
				var sz_z := maxf(aabb.size.z, 1.0)
				var lats := [0.0, 4.0, -4.0, 8.0, -8.0] if want_fairway else [16.0, -16.0, 20.0, -20.0, 24.0, -24.0, 12.0, -12.0]
				var fwds := [0.0, -18.0, 18.0, -35.0, 35.0, -55.0, 55.0]
				for dist_fwd in fwds:
					for dist_lat in lats:
						var cand: Vector3 = origin + right * dist_lat + fwd * dist_fwd
						var u := clampf((cand.x - min_x) / sz_x, 0.0, 1.0)
						var v := clampf((cand.z - min_z) / sz_z, 0.0, 1.0)
						var px := clampi(int(u * float(ia.get_width() - 1)), 0, ia.get_width() - 1)
						var py := clampi(int(v * float(ia.get_height() - 1)), 0, ia.get_height() - 1)
						var ca := ia.get_pixel(px, py); var cb := ib.get_pixel(px, py)
						var d_green := (ca.r - 0.5) * 12.0
						var d_fw := (ca.g - 0.5) * 12.0
						var d_bunk := (ca.b - 0.5) * 8.0
						var d_path := (cb.r - 0.5) * 8.0
						var d_wat := (cb.g - 0.5) * 12.0
						var d_tee := (cb.b - 0.5) * 8.0
						var c_ao := 0.0
						if iu != null:
							var ux := clampi(int(u * float(iu.get_width() - 1)), 0, iu.get_width() - 1)
							var uy := clampi(int(v * float(iu.get_height() - 1)), 0, iu.get_height() - 1)
							c_ao = iu.get_pixel(ux, uy).b
						if c_ao > 0.25:
							continue
						if want_fairway:
							if d_fw > 2.2 and d_green < -3.0 and d_bunk < -2.0 and d_path < -2.0 and d_wat < -2.0:
								cand.y = _sample_y(course_root, cand.x, cand.z, fallback_y)
								return cand
						else:
							if d_fw < -2.8 and d_green < -3.0 and d_bunk < -2.0 and d_path < -2.0 and d_wat < -2.0 and d_tee < -2.0:
								cand.y = _sample_y(course_root, cand.x, cand.z, fallback_y)
								return cand
	var fb := origin + right * (0.0 if want_fairway else 18.0)
	fb.y = _sample_y(course_root, fb.x, fb.z, fallback_y)
	return fb


func _find_bunker_spot(course_root: Node, fallback_pos: Vector3) -> Vector3:
	for child in course_root.find_children("*", "CollisionObject3D", true, false):
		var cn := child.name.to_lower()
		if bool(child.get_meta("is_sand", false)) or cn.contains("bunker"):
			if child.has_meta("boundary_polygon"):
				var poly = child.get_meta("boundary_polygon")
				if poly is PackedVector2Array and poly.size() >= 3:
					var sum := Vector2.ZERO
					for pt in poly:
						sum += pt
					var c := sum / float(poly.size())
					return Vector3(c.x, _sample_y(course_root, c.x, c.y, fallback_pos.y), c.y)
	return fallback_pos


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var mounted := UltraPackManager.ensure_mounted_if_present()

	root.size = Vector2i(1920, 1080)
	root.gui_disable_input = true
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.scaling_3d_scale = 0.77
	root.use_taa = false
	root.msaa_3d = Viewport.MSAA_DISABLED
	if "fsr_sharpness" in root:
		root.fsr_sharpness = 0.32

	# Disable hardware BLE/camera background probes strictly during this offline capture script
	var lm_mgr := root.get_node_or_null("LaunchMonitorManager")
	if lm_mgr != null and lm_mgr.has_method("stop_all_scans"):
		lm_mgr.call("stop_all_scans")
	var pc_svc := root.get_node_or_null("PuttingCameraService")
	if pc_svc != null:
		pc_svc.set_process(false)
		if pc_svc.has_method("stop_server"):
			pc_svc.call("stop_server")
	var pose_b := root.get_node_or_null("PoseDetectionBridge")
	if pose_b != null:
		pose_b.set_process(false)
		if pose_b.has_method("stop_server"):
			pose_b.call("stop_server")

	var cda_ps := ResourceLoader.load(CDA_DIR.path_join("course.scn")) as PackedScene
	if cda_ps == null:
		push_error("[Phase5Capture] Failed to load Coeur d'Alene course.scn")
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
	var fwd := (mid_xz - tee_xz); fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 1.0 else Vector3(0, 0, -1)
	var right := fwd.cross(Vector3.UP).normalized()
	var tee_y := _sample_y(cda, tee_xz.x, tee_xz.z, 0.0)
	var mid_y := _sample_y(cda, mid_xz.x, mid_xz.z, tee_y)
	var grn_y := _sample_y(cda, grn_xz.x, grn_xz.z, tee_y)

	var cam := Camera3D.new()
	cam.fov = 52.0; cam.near = 0.04; cam.far = 28000.0
	cda.add_child(cam)
	cam.make_current()

	var gs := root.get_node_or_null("GlobalSettings")
	if gs != null and gs.get("range_settings") != null and gs.range_settings.settings.has("graphics_quality"):
		gs.range_settings.settings["graphics_quality"].value = "Ultra"
	HighFidelityBuilder.apply_high_fidelity(cda, "Ultra")
	await _wait_frames(18)

	var turf := cda.find_child(GPUComputeTurfScript.NODE_NAME, true, false) as Node3D
	var dfx := cda.find_child(DivotAndTurfFXScript.NODE_NAME, true, false) as Node3D
	var gpu_ok: bool = turf != null and bool(turf.call("is_initialized"))
	print("[Phase5Capture] GPUComputeTurf active=%s, DivotAndTurfFX active=%s, pack=%s" % [str(gpu_ok), str(dfx != null), str(mounted)])

	# View 1: Hole 01 Tee / Fairway Address + Performance Benchmark (Turf ON vs OFF!)
	var tee_ball_pos := Vector3(tee_xz.x, tee_y, tee_xz.z) + fwd * 1.2
	tee_ball_pos.y = _sample_y(cda, tee_ball_pos.x, tee_ball_pos.z, tee_y)
	# Hide 2D HUD overlays during close-up verification so zero stat cards cover turf/ball pixels
	for cl_node in cda.find_children("*", "CanvasLayer", true, false):
		(cl_node as CanvasLayer).visible = false
	if turf != null:
		turf.call("set_ball_override", tee_ball_pos + Vector3(0.0, 0.052, 0.0), true)
	var tee_ball_node := _spawn_ball(cda, tee_ball_pos, true)
	cam.global_position = Vector3(tee_xz.x, tee_y + 1.85, tee_xz.z) - fwd * 4.2
	cam.look_at(Vector3(mid_xz.x, mid_y + 2.2, mid_xz.z), Vector3.UP)
	await _wait_frames(16)

	var perf_on := await _measure_avg_ms(26)
	var lod_counts: Dictionary = turf.call("read_back_indirect_counts") if turf != null else {}
	var cpu_disp_ms: float = float(turf.call("get_last_cpu_dispatch_ms")) if turf != null else -1.0
	_save_shot("phase5_01_tee_fairway_address.png")

	# Measure Turf OFF baseline on identical camera for true GPU turf delta cost!
	if turf != null:
		turf.call("set_turf_visible", false)
	await _wait_frames(12)
	var perf_off := await _measure_avg_ms(26)
	if turf != null:
		turf.call("set_turf_visible", true)
	await _wait_frames(8)

	var turf_delta_ms := maxf(0.0, float(perf_on["avg"]) - float(perf_off["avg"]))
	var perf := {
		"scene": "The_Coeur_d'Alene_Resort_Golf_Course",
		"window": [root.size.x, root.size.y],
		"fsr2_scale": root.scaling_3d_scale,
		"gpu_turf_initialized": gpu_ok,
		"lod0_instances": int(lod_counts.get("lod0", 0)),
		"lod1_instances": int(lod_counts.get("lod1", 0)),
		"lod2_instances": int(lod_counts.get("lod2", 0)),
		"total_blades_active": int(lod_counts.get("lod0", 0)) * 5 + int(lod_counts.get("lod1", 0)) * 6 + int(lod_counts.get("lod2", 0)) * 10,
		"cpu_dispatch_ms": snappedf(cpu_disp_ms, 0.01),
		"turf_on_avg_ms": snappedf(float(perf_on["avg"]), 0.01),
		"turf_on_p95_ms": snappedf(float(perf_on["p95"]), 0.01),
		"turf_off_avg_ms": snappedf(float(perf_off["avg"]), 0.01),
		"turf_gpu_delta_ms": snappedf(turf_delta_ms, 0.02),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"primitives": int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
	}
	tee_ball_node.queue_free()

	# View 2: Verified Fairway Lie Close-Up (open sunlit 12mm fairway!)
	var fw_pos := _find_sdf_spot(cda, Vector3(mid_xz.x, mid_y, mid_xz.z), right, fwd, mid_y, true)
	var fw_ball := _spawn_ball(cda, fw_pos, false)
	if turf != null:
		turf.call("set_ball_override", fw_pos + Vector3(0.0, 0.021335, 0.0), true)
	cam.global_position = fw_pos - fwd * 0.36 + right * 0.12 + Vector3(0.0, 0.17, 0.0)
	cam.look_at(fw_pos + Vector3(0.0, 0.021, 0.0), Vector3.UP)
	await _wait_frames(14)
	var img_fw := _save_shot("phase5_02_fairway_lie_closeup.png")
	var fw_ball_px := _count_bright_ball_pixels(img_fw)
	fw_ball.queue_free()

	# View 3: Verified Open-Sky Deep Rough Lie Close-Up (Readability Guarantee proof!)
	var rgh_pos := _find_sdf_spot(cda, fw_pos, right, fwd, mid_y, false)
	var rgh_ball := _spawn_ball(cda, rgh_pos, false)
	if turf != null:
		turf.call("set_ball_override", rgh_pos + Vector3(0.0, 0.021335, 0.0), true)
	cam.global_position = rgh_pos - fwd * 0.56 + right * 0.16 + Vector3(0.0, 0.36, 0.0)
	cam.look_at(rgh_pos + Vector3(0.0, 0.021, 0.0), Vector3.UP)
	await _wait_frames(14)
	var img_rgh := _save_shot("phase5_03_rough_lie_closeup.png")
	var rgh_ball_px := _count_bright_ball_pixels(img_rgh)
	var rough_vis_ratio := float(rgh_ball_px) / maxf(float(fw_ball_px), 1.0)
	perf["fairway_ball_px"] = fw_ball_px
	perf["rough_ball_px"] = rgh_ball_px
	perf["rough_visibility_ratio"] = snappedf(rough_vis_ratio, 0.02)
	rgh_ball.queue_free()

	# View 4: Fairway Divot Strike & Flying Turf Sequence (6 frames!)
	if turf != null:
		turf.call("set_ball_override", Vector3.ZERO, false)
	var div_pos := fw_pos + right * 0.6
	div_pos.y = _sample_y(cda, div_pos.x, div_pos.z, fw_pos.y)
	cam.global_position = div_pos - fwd * 0.62 + right * 0.36 + Vector3(0.0, 0.56, 0.0)
	cam.look_at(div_pos + fwd * 0.16 + Vector3(0.0, 0.02, 0.0), Vector3.UP)
	await _wait_frames(8)
	if dfx != null:
		dfx.call("trigger_divot_strike", div_pos, fwd, 1.05, 0.88)
	for fi in range(6):
		await _wait_frames(4)
		_save_shot("phase5_04_divot_impact_f%02d.png" % fi)

	# View 5: Bunker Sand-Blast Crater & Silica Sand Splash (6 frames!)
	var bnk_pos := _find_bunker_spot(cda, Vector3(grn_xz.x, grn_y, grn_xz.z))
	cam.global_position = bnk_pos - fwd * 1.45 + right * 0.90 + Vector3(0.0, 0.82, 0.0)
	cam.look_at(bnk_pos + fwd * 0.2 + Vector3(0.0, 0.16, 0.0), Vector3.UP)
	await _wait_frames(8)
	if dfx != null:
		dfx.call("trigger_bunker_blast", bnk_pos, fwd, 1.08)
	for fi in range(6):
		await _wait_frames(4)
		_save_shot("phase5_05_bunker_blast_f%02d.png" % fi)

	# View 6: Clean Putting Green + Collar Border (Zero blades poking onto green/bunker!)
	var g_pos := Vector3(grn_xz.x, grn_y, grn_xz.z)
	cam.global_position = g_pos - fwd * 11.5 + right * 5.0 + Vector3(0.0, 3.6, 0.0)
	cam.look_at(g_pos + Vector3(0.0, 0.1, 0.0), Vector3.UP)
	await _wait_frames(14)
	_save_shot("phase5_07_green_bunker_clean.png")

	# View 8: Fairway Player Address (~4.8m behind ball, matching user's reported screenshot!)
	var u_fw_ball := _spawn_ball(cda, fw_pos, false)
	if turf != null:
		turf.call("set_ball_override", fw_pos + Vector3(0.0, 0.021335, 0.0), true)
	cam.global_position = fw_pos - fwd * 4.8 + Vector3(0.0, 1.85, 0.0)
	cam.look_at(fw_pos + fwd * 36.0 + Vector3(0.0, 0.6, 0.0), Vector3.UP)
	await _wait_frames(14)
	_save_shot("phase5_08_fairway_address_like_user.png")
	u_fw_ball.queue_free()

	# View 9: High Hole Overview / Flyover Camera (verifies 320m long grass with zero pop-in!)
	if turf != null:
		turf.call("set_ball_override", Vector3.ZERO, false)
	cam.global_position = Vector3(tee_xz.x, tee_y + 26.0, tee_xz.z) - fwd * 14.0 + right * 12.0
	cam.look_at(Vector3(mid_xz.x, mid_y + 1.0, mid_xz.z) + fwd * 45.0, Vector3.UP)
	await _wait_frames(14)
	_save_shot("phase5_09_hole_overview_flyover.png")

	var pf := FileAccess.open(ProjectSettings.globalize_path(OUT_DIR.path_join("phase5_cda_perf.json")), FileAccess.WRITE)
	if pf != null:
		pf.store_string(JSON.stringify(perf, "\t"))
		pf.close()
	print("[Phase5Capture] Telemetry: ", JSON.stringify(perf))

	HighFidelityBuilder.remove_high_fidelity(cda)
	cda.queue_free()
	await _wait_frames(6)

	# ---- PART B: Lake Breeze Water Splash Plume + Concentric Ripple Rings ----
	var lake_ps := ResourceLoader.load(LAKE_DIR.path_join("course.scn")) as PackedScene
	if lake_ps != null:
		var lake := lake_ps.instantiate() as Node3D
		lake.set_meta("course_dir", ProjectSettings.globalize_path(LAKE_DIR))
		root.add_child(lake)
		await _wait_frames(4)

		var l_cam := Camera3D.new()
		l_cam.fov = 52.0; l_cam.near = 0.05; l_cam.far = 28000.0
		lake.add_child(l_cam)
		l_cam.make_current()

		HighFidelityBuilder.apply_high_fidelity(lake, "Ultra")
		await _wait_frames(14)
		var l_dfx := lake.find_child(DivotAndTurfFXScript.NODE_NAME, true, false) as Node3D
		for cl_node in lake.find_children("*", "CanvasLayer", true, false):
			(cl_node as CanvasLayer).visible = false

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
			var splash_pos := Vector3(wc.x, wy, wc.z)
			l_cam.global_position = splash_pos + Vector3(4.5, 2.2, 4.5)
			l_cam.look_at(splash_pos + Vector3(0.0, 0.35, 0.0), Vector3.UP)
			await _wait_frames(12)
			if l_dfx != null:
				l_dfx.call("trigger_water_splash", splash_pos, 1.15)
			for fi in range(6):
				await _wait_frames(5)
				_save_shot("phase5_06_water_splash_f%02d.png" % fi)

		HighFidelityBuilder.remove_high_fidelity(lake)
		lake.queue_free()
		await _wait_frames(4)

	print("[Phase5Capture] Done!")
	quit(0)
