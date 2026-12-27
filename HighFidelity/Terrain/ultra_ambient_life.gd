class_name UltraAmbientLife
extends Node3D

## Phase 6 Change 6.3: Subtle Toggleable Ambient World Life (Ultra Desktop Only)
##   - Moving vehicles on adjacent OSM roads (>25m from playable golf surfaces)
##   - Infrequent golf carts on distant cart paths (never glitch-looping back in view after disappearing)
##   - Occasional distant NPC golfer groups putting on greens, teeing off, & playing fairways across
##     other holes with subtle infrequent distance-attenuated shot sounds
##   - Soaring biome birds high overhead + gentle dusk shoreline insects
## Strictly non-blocking (zero StaticBody3D/physics) and 100% toggleable via Settings.

const NODE_NAME := "UltraAmbientLife"

const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")
const UltraCourseEnhancerGD = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const CourseDetailEnhancerGD = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")
const UltraCoursePropsGD = preload("res://HighFidelity/Terrain/ultra_course_props.gd")
const UltraLightingGlobalsGD = preload("res://HighFidelity/Lighting/ultra_lighting_globals.gd")
const MobilePerformanceGD = preload("res://Utils/mobile_performance.gd")

const MAX_AMBIENT_CARTS: int = 2
const CART_HIDE_DISTANCE_M: float = 36.0
const CART_MIN_PATH_LEN_PREF_M: float = 240.0
const CART_MIN_PATH_LEN_FALLBACK_M: float = 110.0
const CART_MIN_DRIVE_BEFORE_RETIRE_M: float = 360.0
const CART_MIN_SPATIAL_SEP_M: float = 320.0
const CART_RESPAWN_HOLE_SHIFT_M: float = 120.0
const CART_RESPAWN_CAM_DIST_M: float = 135.0
const CART_RESPAWN_COOLDOWN_S: float = 55.0

const NPC_ACTIVE_HOLE_HIDE_M: float = 20.0
const NPC_UPDATE_RANGE_M: float = 650.0
const GOLFER_VISUAL_SCALE: float = 1.35
const NPC_MIN_SFX_INTERVAL_S: float = 28.0
const NPC_SWING_SFX_MIN_M: float = 55.0
const NPC_SWING_SFX_MAX_M: float = 280.0
const NPC_PUTT_SFX_MAX_M: float = 105.0

const GOLFER_VARIANTS: Array[String] = [
	"res://UltraAssets/ambient/golfer_male_a.glb",
	"res://UltraAssets/ambient/golfer_male_b.glb",
]

var _scene_root: Node = null
var _height_info: Dictionary = {}
var _road_agents: Array[Dictionary] = []
var _cart_agents: Array[Dictionary] = []
var _npc_groups: Array[Dictionary] = []
var _birds: Array[Dictionary] = []
var _insect_mmi: MultiMeshInstance3D = null
var _insect_centers: Array[Vector3] = []
var _elapsed: float = 0.0
var _enabled_by_setting: bool = true

var _sfx_shot_3d: AudioStreamPlayer3D = null
var _sfx_drive_stream: AudioStream = null
var _sfx_iron_stream: AudioStream = null
var _sfx_putt_stream: AudioStream = null
var _next_ambient_sfx_time: float = 8.0
var _rng := RandomNumberGenerator.new()


static func apply(scene_root: Node, enabled: bool) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return
	var existing := scene_root.get_node_or_null(NODE_NAME) as Node3D
	if not enabled:
		if existing != null:
			existing.visible = false
			existing.set_process(false)
		return

	if not _is_setting_enabled():
		if existing != null:
			existing.visible = false
			existing.set_process(false)
		return

	if existing == null:
		var inst := load("res://HighFidelity/Terrain/ultra_ambient_life.gd").new() as Node3D
		inst.name = NODE_NAME
		inst.add_to_group("ultra_only_nodes")
		scene_root.add_child(inst)
		inst.setup(scene_root)
	else:
		existing.visible = true
		existing.set_process(_is_setting_enabled())


static func _is_setting_enabled() -> bool:
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if "ultra_ambient_life_enabled" in rs and rs.ultra_ambient_life_enabled != null:
				return bool(rs.ultra_ambient_life_enabled.value)
	return true


func setup(scene_root: Node) -> void:
	_scene_root = scene_root
	_rng.seed = int(Time.get_ticks_usec()) ^ int(scene_root.get_instance_id())
	_height_info = UltraCourseEnhancerGD.get_cached_terrain_height_lookup(scene_root)
	var excl_polys := UltraCourseEnhancerGD._collect_excluded_course_polygons(scene_root)
	var excl_grid := UltraCourseEnhancerGD._build_excluded_polys_grid(excl_polys, 32.0)

	_connect_setting_listener()
	_enabled_by_setting = _is_setting_enabled()
	_setup_ambient_audio()

	_spawn_road_vehicles(scene_root, excl_polys, excl_grid)
	_spawn_distant_golf_carts(scene_root)
	_spawn_npc_golfer_groups(scene_root)
	_spawn_soaring_birds(scene_root)
	_spawn_dusk_insects(scene_root)

	set_process(_enabled_by_setting)
	visible = _enabled_by_setting


func _connect_setting_listener() -> void:
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null and "ultra_ambient_life_enabled" in gs.range_settings:
			var s = gs.range_settings.ultra_ambient_life_enabled
			if s != null and s.has_signal("setting_changed") and not s.setting_changed.is_connected(_on_ambient_setting_changed):
				s.setting_changed.connect(_on_ambient_setting_changed)


func _on_ambient_setting_changed(val) -> void:
	_enabled_by_setting = bool(val)
	visible = _enabled_by_setting
	set_process(_enabled_by_setting)


func _setup_ambient_audio() -> void:
	if ResourceLoader.exists("res://assets/audio/sfx/golf_tee_shot.wav"):
		_sfx_drive_stream = load("res://assets/audio/sfx/golf_tee_shot.wav") as AudioStream
	if ResourceLoader.exists("res://assets/audio/sfx/ball_hit_drive.ogg"):
		_sfx_iron_stream = load("res://assets/audio/sfx/ball_hit_drive.ogg") as AudioStream
	elif _sfx_drive_stream != null:
		_sfx_iron_stream = _sfx_drive_stream
	if ResourceLoader.exists("res://assets/audio/sfx/ball_hit_putt.ogg"):
		_sfx_putt_stream = load("res://assets/audio/sfx/ball_hit_putt.ogg") as AudioStream

	_sfx_shot_3d = AudioStreamPlayer3D.new()
	_sfx_shot_3d.name = "AmbientGolferSfx3D"
	_sfx_shot_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_sfx_shot_3d.unit_size = 14.0
	_sfx_shot_3d.max_distance = NPC_SWING_SFX_MAX_M
	_sfx_shot_3d.volume_db = -17.0
	_sfx_shot_3d.max_db = -8.0
	add_child(_sfx_shot_3d)


func _process(delta: float) -> void:
	if not _enabled_by_setting:
		return
	_elapsed += delta

	var cam := _get_active_camera()
	var cam_pos := cam.global_position if cam != null else Vector3(1e6, 0.0, 1e6)

	# 1. Animate road vehicles smoothly along road corridors with full terrain pitch/slope conforming
	for ag in _road_agents:
		var pts: PackedVector2Array = ag["pts"]
		var total_len: float = ag["len"]
		if total_len < 10.0:
			continue
		var t: float = float(ag["t"]) + (float(ag["speed"]) * delta) / total_len * float(ag["dir"])
		if t >= 1.0:
			t = 1.0
			ag["dir"] = -1.0
		elif t <= 0.0:
			t = 0.0
			ag["dir"] = 1.0
		ag["t"] = t
		var pose := _sample_polyline_pose(pts, t, float(ag["dir"]))
		var node: Node3D = ag["node"]
		var p2: Vector2 = pose["pos"]
		var fwd2: Vector2 = pose["fwd"]
		var gy := CourseDetailEnhancerGD._sample_height(p2.x, p2.y, _height_info, 0.0) + 0.04
		var p_ahead := p2 + fwd2 * 1.4
		var gy_ahead := CourseDetailEnhancerGD._sample_height(p_ahead.x, p_ahead.y, _height_info, gy - 0.04) + 0.04
		var fwd3 := Vector3(fwd2.x * 1.4, gy_ahead - gy, fwd2.y * 1.4).normalized()
		var right3 := fwd3.cross(Vector3.UP).normalized()
		if right3.length_squared() < 0.01:
			right3 = Vector3(fwd2.y, 0.0, -fwd2.x)
		var up3 := right3.cross(fwd3).normalized()
		node.transform = Transform3D(Basis(-right3, up3, fwd3), Vector3(p2.x, gy, p2.y))

	# 2. Animate sparse golf carts; once a cart leaves or hides near the golfer it never loops back in view
	_update_golf_carts(delta, cam, cam_pos)

	# 3. Animate occasional distant NPC golfer groups on greens, tee boxes, and fairways
	_update_npc_golfer_groups(delta, cam_pos)

	# 4. Animate soaring birds high overhead with slow banking turns
	for bag in _birds:
		var node: Node3D = bag["node"]
		var center: Vector3 = bag["center"]
		var radius: float = bag["radius"]
		var omega: float = bag["omega"]
		var ang: float = _elapsed * omega + float(bag["phase"])
		var px := center.x + cos(ang) * radius
		var pz := center.z + sin(ang) * radius
		var py := center.y + sin(_elapsed * 0.45 + float(bag["phase"])) * 2.2
		var dir2 := Vector2(-sin(ang), cos(ang)).normalized()
		node.position = Vector3(px, py, pz)
		node.rotation = Vector3(0.04 * sin(_elapsed * 1.4), atan2(dir2.x, dir2.y), 0.16)

	# 5. Subtle dusk shoreline insects
	if _insect_mmi != null and _insect_mmi.multimesh != null:
		var dusk := UltraLightingGlobalsGD.get_dusk_factor()
		_insect_mmi.visible = (dusk > 0.15)
		if _insect_mmi.visible:
			var mm := _insect_mmi.multimesh
			for i in range(_insect_centers.size()):
				var c := _insect_centers[i]
				var fi := float(i)
				var off := Vector3(
					sin(_elapsed * 1.8 + fi * 1.7) * 0.65,
					0.35 + sin(_elapsed * 2.4 + fi * 2.3) * 0.28,
					cos(_elapsed * 1.6 + fi * 1.3) * 0.65
				)
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, c + off))


func _update_golf_carts(delta: float, cam: Camera3D, cam_pos: Vector3) -> void:
	for cag in _cart_agents:
		var node: Node3D = cag["node"]
		var pts: PackedVector2Array = cag["pts"]
		var total_len: float = float(cag["len"])
		if total_len < 10.0:
			continue

		if bool(cag.get("retired", false)):
			node.visible = false
			if _elapsed < float(cag.get("cooldown_until", 0.0)):
				continue
			var anchor: Vector3 = cag.get("retired_cam_anchor", Vector3.ZERO)
			if cam_pos.distance_to(anchor) < CART_RESPAWN_HOLE_SHIFT_M:
				continue
			# Player moved to another hole: re-enable only from a distant end completely outside camera view
			var spawn_t := 0.06 if float(cag["dir"]) > 0.0 else 0.94
			var pose_r := _sample_polyline_pose(pts, spawn_t, float(cag["dir"]))
			var rp2: Vector2 = pose_r["pos"]
			var rgy := CourseDetailEnhancerGD._sample_height(rp2.x, rp2.y, _height_info, 0.0) + 0.02
			var rp3 := Vector3(rp2.x, rgy, rp2.y)
			if cam_pos.distance_to(rp3) <= CART_RESPAWN_CAM_DIST_M:
				continue
			if cam != null and _is_pos_in_cam_frustum(cam, rp3):
				continue
			cag["t"] = spawn_t
			cag["retired"] = false
			cag["was_visible"] = false
			cag["traveled_m"] = 0.0

		var prev_t := float(cag["t"])
		var step_m := float(cag["speed"]) * delta
		var t: float = prev_t + (step_m / total_len) * float(cag["dir"])
		var hit_end := (t >= 1.0 or t <= 0.0)
		var is_loop := bool(cag.get("is_loop", false))
		if hit_end and is_loop:
			t = fmod(t + 1.0, 1.0)
			hit_end = false
		else:
			t = clampf(t, 0.0, 1.0)
		cag["t"] = t
		cag["traveled_m"] = float(cag.get("traveled_m", 0.0)) + step_m

		var pose := _sample_polyline_pose(pts, t, float(cag["dir"]))
		var p2: Vector2 = pose["pos"]
		var gy := CourseDetailEnhancerGD._sample_height(p2.x, p2.y, _height_info, 0.0) + 0.02
		var cart_world_pos := Vector3(p2.x, gy, p2.y)
		var dist_cam := Vector2(p2.x - cam_pos.x, p2.y - cam_pos.z).length()

		if hit_end:
			var traveled := float(cag.get("traveled_m", 0.0))
			var in_close_view := (cam != null and _is_pos_in_cam_frustum(cam, cart_world_pos) and dist_cam < 260.0)
			if traveled < CART_MIN_DRIVE_BEFORE_RETIRE_M or (in_close_view and traveled < 680.0):
				cag["dir"] = -float(cag["dir"])
			elif bool(cag.get("was_visible", false)) or dist_cam < CART_RESPAWN_CAM_DIST_M:
				_retire_cart(cag, node, cam_pos)
				continue
			else:
				cag["dir"] = -float(cag["dir"])

		if dist_cam <= CART_HIDE_DISTANCE_M:
			_retire_cart(cag, node, cam_pos)
			continue

		node.visible = true
		if dist_cam < 320.0 and (cam == null or _is_pos_in_cam_frustum(cam, cart_world_pos)):
			cag["was_visible"] = true
		var fwd2: Vector2 = pose["fwd"]
		var p_ahead := p2 + fwd2 * 0.9
		var gy_ahead := CourseDetailEnhancerGD._sample_height(p_ahead.x, p_ahead.y, _height_info, gy - 0.02) + 0.02
		var fwd3 := Vector3(fwd2.x * 0.9, gy_ahead - gy, fwd2.y * 0.9).normalized()
		var right3 := fwd3.cross(Vector3.UP).normalized()
		if right3.length_squared() < 0.01:
			right3 = Vector3(fwd2.y, 0.0, -fwd2.x)
		var up3 := right3.cross(fwd3).normalized()
		node.transform = Transform3D(Basis(-right3, up3, fwd3), Vector3(p2.x, gy, p2.y))


func _retire_cart(cag: Dictionary, node: Node3D, cam_pos: Vector3) -> void:
	node.visible = false
	cag["retired"] = true
	cag["was_visible"] = false
	cag["retired_cam_anchor"] = cam_pos
	cag["cooldown_until"] = _elapsed + CART_RESPAWN_COOLDOWN_S
	cag["dir"] = -float(cag["dir"])


func _spawn_road_vehicles(scene_root: Node, excl_polys: Array[Dictionary], excl_grid: Dictionary) -> void:
	var raw_roads: Array = []
	if scene_root.has_meta("road_polylines"):
		var rm = scene_root.get_meta("road_polylines")
		if rm is Array:
			raw_roads = rm
	else:
		# Fallback extract road centerlines from road_Mesh_* nodes if metadata wasn't cached
		for ch in scene_root.find_children("road_Mesh_*", "MeshInstance3D", true, false):
			var mi := ch as MeshInstance3D
			if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				var arrays := mi.mesh.surface_get_arrays(0)
				if arrays.size() > Mesh.ARRAY_VERTEX:
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					if verts.size() >= 4:
						var cpts := PackedVector2Array()
						for k in range(0, verts.size() - 1, 2):
							cpts.append(Vector2((verts[k].x + verts[k + 1].x) * 0.5, (verts[k].z + verts[k + 1].z) * 0.5))
						if cpts.size() >= 2:
							raw_roads.append(cpts)

	if raw_roads.is_empty():
		return

	# Extract safe contiguous drivable road stretches (trimming only isolated points inside greens/tees/fairways, not discarding entire roads)
	var valid_roads: Array[Dictionary] = []
	for poly_raw in raw_roads:
		var pts := _to_packed_vec2(poly_raw)
		if pts.size() < 2:
			continue
		var cur_run := PackedVector2Array()
		for i in range(pts.size()):
			var pt := pts[i]
			if not _is_near_excluded(pt, excl_polys, excl_grid, 10.0):
				cur_run.append(pt)
			else:
				if cur_run.size() >= 2:
					var l_seg := _polyline_length(cur_run)
					if l_seg >= 36.0:
						valid_roads.append({"pts": cur_run, "len": l_seg})
				cur_run = PackedVector2Array()
		if cur_run.size() >= 2:
			var l_tail := _polyline_length(cur_run)
			if l_tail >= 36.0:
				valid_roads.append({"pts": cur_run, "len": l_tail})

	if valid_roads.is_empty():
		return

	# Prioritize longer main thoroughfare segments first while keeping spatial spread across the whole map
	valid_roads.sort_custom(func(a, b): return float(a["len"]) > float(b["len"]))

	var car_paths := ["res://UltraAssets/vehicles/car_sedan.glb", "res://UltraAssets/vehicles/car_suv.glb"]
	var road_palette: Array[Color] = [
		Color(0.12, 0.21, 0.36), # Deep Navy Blue
		Color(0.76, 0.78, 0.81), # Sterling Silver
		Color(0.14, 0.27, 0.19), # British Racing Green
		Color(0.46, 0.12, 0.15), # Burgundy Pearl
		Color(0.88, 0.89, 0.90), # Alpinist White
		Color(0.15, 0.16, 0.18), # Obsidian Charcoal
		Color(0.42, 0.44, 0.47), # Slate Grey Metallic
	]
	var max_cars := mini(18, maxi(8, valid_roads.size()))
	for i in range(max_cars):
		var rd_idx := (i * maxi(1, int(valid_roads.size() / maxi(1, max_cars)))) % valid_roads.size()
		if valid_roads.size() <= max_cars:
			rd_idx = i % valid_roads.size()
		var rd := valid_roads[rd_idx]
		var car_node := UltraPackManagerGD.load_glb_scene(car_paths[i % car_paths.size()])
		if car_node == null:
			continue
		_tint_vehicle_paint(car_node, road_palette[i % road_palette.size()])
		car_node.name = "AmbientRoadVehicle_%d" % i
		add_child(car_node)
		var pts: PackedVector2Array = rd["pts"]
		var t0 := fmod(0.12 + float(i) * 0.29, 0.82)
		var dir_s := 1.0 if i % 2 == 0 else -1.0
		var pose0 := _sample_polyline_pose(pts, t0, dir_s)
		var p2 := pose0["pos"] as Vector2
		var fwd2 := pose0["fwd"] as Vector2
		var gy := CourseDetailEnhancerGD._sample_height(p2.x, p2.y, _height_info, 0.0) + 0.04
		var right := Vector2(fwd2.y, -fwd2.x)
		car_node.transform = Transform3D(Basis(Vector3(right.x, 0.0, right.y), Vector3.UP, Vector3(fwd2.x, 0.0, fwd2.y)), Vector3(p2.x, gy, p2.y))
		_road_agents.append({
			"node": car_node,
			"pts": pts,
			"len": rd["len"],
			"t": t0,
			"dir": dir_s,
			"speed": 10.5 + float(i % 5) * 1.4,
		})


func _spawn_distant_golf_carts(scene_root: Node) -> void:
	if not scene_root.has_meta("cart_path_polylines"):
		return
	var raw = scene_root.get_meta("cart_path_polylines")
	if not (raw is Array):
		return

	var chained_raw := _chain_cart_path_polylines(raw)
	var pref_paths: Array[Dictionary] = []
	var fallback_paths: Array[Dictionary] = []
	for pts in chained_raw:
		if pts.size() < 2:
			continue
		var length := _polyline_length(pts)
		var mid := _sample_polyline_pose(pts, 0.5, 1.0)["pos"] as Vector2
		var is_loop := pts[0].distance_to(pts[pts.size() - 1]) < 24.0
		if length >= CART_MIN_PATH_LEN_PREF_M:
			pref_paths.append({"pts": pts, "len": length, "mid": mid, "is_loop": is_loop})
		elif length >= CART_MIN_PATH_LEN_FALLBACK_M:
			fallback_paths.append({"pts": pts, "len": length, "mid": mid, "is_loop": is_loop})

	# Fallback for short isolated cart paths in compact courses
	if pref_paths.is_empty() and fallback_paths.is_empty():
		for pts_short in chained_raw:
			if pts_short.size() < 2:
				continue
			var l_s := _polyline_length(pts_short)
			if l_s >= 48.0:
				fallback_paths.append({
					"pts": pts_short,
					"len": l_s,
					"mid": _sample_polyline_pose(pts_short, 0.5, 1.0)["pos"] as Vector2,
					"is_loop": pts_short[0].distance_to(pts_short[pts_short.size() - 1]) < 24.0
				})

	pref_paths.sort_custom(func(a, b): return float(a["len"]) > float(b["len"]))
	fallback_paths.sort_custom(func(a, b): return float(a["len"]) > float(b["len"]))
	var candidates: Array[Dictionary] = pref_paths if not pref_paths.is_empty() else fallback_paths
	if candidates.is_empty():
		return

	var chosen: Array[Dictionary] = []
	for cand in candidates:
		var c_mid := cand["mid"] as Vector2
		var far_enough := true
		for ex in chosen:
			if c_mid.distance_to(ex["mid"] as Vector2) < CART_MIN_SPATIAL_SEP_M:
				far_enough = false
				break
		if far_enough:
			chosen.append(cand)
			if chosen.size() >= MAX_AMBIENT_CARTS:
				break
	if chosen.is_empty():
		chosen.append(candidates[0])

	for i in range(chosen.size()):
		var cp := chosen[i]
		var cart_node := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/golf_cart.glb")
		if cart_node == null:
			continue
		cart_node.name = "AmbientGolfCart_%d" % i
		add_child(cart_node)
		var pts: PackedVector2Array = cp["pts"]
		var dir_s := 1.0 if i % 2 == 0 else -1.0
		var t0 := fmod(0.05 + float(i) * 0.08, 0.24)
		if dir_s < 0.0:
			t0 = 1.0 - t0
		var p2 := _sample_polyline_pose(pts, t0, dir_s)["pos"] as Vector2
		var gy := CourseDetailEnhancerGD._sample_height(p2.x, p2.y, _height_info, 0.0) + 0.02
		cart_node.position = Vector3(p2.x, gy, p2.y)
		cart_node.visible = true
		_cart_agents.append({
			"node": cart_node,
			"pts": pts,
			"len": cp["len"],
			"t": t0,
			"dir": dir_s,
			"speed": 4.2 + float(i % 4) * 0.35,
			"retired": false,
			"retired_cam_anchor": Vector3.ZERO,
			"was_visible": false,
			"cooldown_until": 0.0,
			"traveled_m": 0.0,
			"is_loop": bool(cp.get("is_loop", false)),
		})


func _spawn_npc_golfer_groups(scene_root: Node) -> void:
	if MobilePerformanceGD.is_driving_range_node(scene_root) or MobilePerformanceGD.is_putting_minigame_node(scene_root):
		return
	var holes_info := _resolve_npc_holes_info(scene_root)
	if holes_info.size() < 2:
		return

	var hole_keys := holes_info.keys()
	hole_keys.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)

	var water_polys := UltraCourseEnhancerGD._collect_water_polygons(scene_root)
	var bunker_polys := UltraCourseEnhancerGD._collect_bunker_polygons(scene_root)
	var path_excl := UltraCourseEnhancerGD.build_path_exclusion_index(scene_root, 0.8, 1.0)

	# Place 1 NPC golfer group on every hole (active hole automatically hides while you play it)
	# at a randomized location on the hole (tee box, fairway, or putting green).
	var all_roles: Array[String] = ["green_putting", "tee_box", "fairway"]
	for g_idx in range(hole_keys.size()):
		var hk = hole_keys[g_idx]
		var h_dict: Dictionary = holes_info.get(hk, {})
		if h_dict.is_empty():
			continue
		var hole_num := maxi(1, str(hk).to_int()) if str(hk).to_int() > 0 else (g_idx + 1)
		var start_r := _rng.randi_range(0, all_roles.size() - 1)
		var role_order: Array[String] = []
		for off in range(all_roles.size()):
			role_order.append(all_roles[(start_r + off) % all_roles.size()])
		_build_single_npc_group(scene_root, g_idx, hk, hole_num, h_dict, role_order[0], water_polys, bunker_polys, path_excl, role_order)


func _build_single_npc_group(
	_scene_root: Node,
	g_idx: int,
	hole_id: Variant,
	hole_num: int,
	h_dict: Dictionary,
	primary_role: String,
	water_polys: Array,
	bunker_polys: Array,
	path_excl: Dictionary,
	fallback_roles: Array[String] = []
) -> void:
	var hpath: Array = h_dict.get("Hole Path", h_dict.get("HolePath", []))
	var hloc: Array = h_dict.get("Hole Location", h_dict.get("HoleLocation", []))
	var tboxes: Dictionary = h_dict.get("Tee Boxes", h_dict.get("TeeBoxes", {}))

	var green_pt := Vector2.ZERO
	if hloc.size() >= 2:
		green_pt = Vector2(float(hloc[0]), float(hloc[1]))
	elif not hpath.is_empty():
		var lp = hpath[hpath.size() - 1]
		if lp is Array and lp.size() >= 2:
			green_pt = Vector2(float(lp[0]), float(lp[1]))
	var tee_pt := UltraCoursePropsGD._pick_primary_tee_point(tboxes, hpath)
	if green_pt == Vector2.ZERO or tee_pt == Vector2.ZERO or tee_pt.distance_to(green_pt) < 40.0:
		return

	var hole_fwd := (green_pt - tee_pt).normalized()
	var hole_right := Vector2(hole_fwd.y, -hole_fwd.x)
	var role_candidates: Array[String] = fallback_roles if not fallback_roles.is_empty() else [primary_role]
	var chosen_role := primary_role
	var center_pt := Vector2.ZERO
	var aim_dir2 := hole_fwd
	var count := 2
	var found_safe := false

	for cand_role in role_candidates:
		var cand_center := green_pt
		var cand_aim := hole_fwd
		var cand_count := 2
		var cand_offsets: Array[Vector2] = [Vector2.ZERO]
		if cand_role == "green_putting":
			var putt_from_dir := -hole_fwd.rotated(_rng.randf_range(-0.65, 0.65))
			var putt_dist := _rng.randf_range(3.0, 4.8)
			cand_center = green_pt + putt_from_dir * putt_dist
			cand_aim = (green_pt - cand_center).normalized()
			cand_count = 2 if (g_idx % 2 == 0) else 3
			cand_offsets = [Vector2.ZERO, hole_right * 1.4, -hole_right * 1.4, -hole_fwd * 1.8]
		elif cand_role == "tee_box":
			cand_center = tee_pt + hole_right * _rng.randf_range(-0.8, 0.8)
			cand_aim = hole_fwd
			cand_count = 2
			cand_offsets = [Vector2.ZERO, hole_right * 2.0, -hole_right * 2.0, hole_fwd * 2.2, -hole_fwd * 1.8]
		else:
			var fw_t := _rng.randf_range(0.28, 0.72)
			cand_center = _sample_hole_path_2d(hpath, tee_pt, green_pt, fw_t)
			cand_aim = (green_pt - cand_center).normalized()
			cand_count = 2 if (g_idx % 2 == 1) else 3
			cand_offsets = [Vector2.ZERO, hole_right * 3.5, -hole_right * 3.5, hole_fwd * 8.0, -hole_fwd * 8.0]

		for off in cand_offsets:
			var test_pt := cand_center + off
			if not _is_spot_unsafe(test_pt, water_polys, bunker_polys, path_excl):
				chosen_role = cand_role
				center_pt = test_pt
				aim_dir2 = (green_pt - center_pt).normalized() if cand_role != "tee_box" else hole_fwd
				count = cand_count
				found_safe = true
				break
		if found_safe:
			break

	if not found_safe:
		return

	var role := chosen_role

	var group_root := Node3D.new()
	group_root.name = "AmbientGolferGroup_%s_%d" % [role, hole_num]
	add_child(group_root)

	var cy := CourseDetailEnhancerGD._sample_height(center_pt.x, center_pt.y, _height_info, 0.0)
	var group_world_pos := Vector3(center_pt.x, cy, center_pt.y)
	var striker_basis := _make_golfer_target_basis(aim_dir2)
	var aim_right2 := Vector2(aim_dir2.y, -aim_dir2.x)

	var members: Array[Dictionary] = []
	for mi in range(count):
		var var_path := GOLFER_VARIANTS[(g_idx + mi) % GOLFER_VARIANTS.size()]
		var gnode := UltraPackManagerGD.load_glb_scene(var_path)
		if gnode == null:
			continue
		_tint_golfer_materials(gnode, g_idx * 5 + mi)
		_set_golfer_visibility_range(gnode, 750.0)
		group_root.add_child(gnode)

		var is_striker := (mi == 0)
		var g2 := center_pt
		var face_basis := striker_basis
		if is_striker:
			# Step slightly back from the ball along body -Z so clubface squares onto center_pt ball
			var body_z := striker_basis.z
			g2 = center_pt - Vector2(body_z.x, body_z.z) * (0.44 * GOLFER_VISUAL_SCALE)
		else:
			var lat_off := 3.4 if mi == 1 else -3.8
			var back_off := -2.8 if role != "green_putting" else -2.0
			g2 = center_pt + aim_dir2 * back_off + aim_right2 * lat_off
			if _is_spot_unsafe(g2, water_polys, bunker_polys, path_excl):
				gnode.queue_free()
				continue
			var watch_dir := (center_pt - g2).normalized()
			face_basis = _make_spectator_facing_basis(watch_dir)

		var gy := _sample_surface_ground_y(g2, 0.22, cy)
		gnode.global_transform = Transform3D(face_basis.scaled(Vector3.ONE * GOLFER_VISUAL_SCALE), Vector3(g2.x, gy, g2.y))
		_configure_golfer_mode(gnode, is_striker, role == "green_putting")

		members.append({
			"node": gnode,
			"torso": gnode.find_child("PivotTorso", true, false) as Node3D,
			"head": gnode.find_child("PivotHead", true, false) as Node3D,
			"swing_arms": gnode.find_child("PivotSwingArms", true, false) as Node3D,
			"is_striker": is_striker,
			"phase_off": _rng.randf_range(0.0, TAU),
		})

	if members.is_empty():
		group_root.queue_free()
		return

	# Place 1 grounded stand bag politely clear of play (side of tee box or off the green collar)
	var bag_pos2 := center_pt + aim_right2 * (4.1 if role == "tee_box" else 8.2) - aim_dir2 * (1.8 if role == "tee_box" else 3.5)
	if not _is_spot_unsafe(bag_pos2, water_polys, bunker_polys, path_excl):
		var bag_node := UltraPackManagerGD.load_glb_scene("res://UltraAssets/range/range_bag_stand_clubs.glb")
		if bag_node != null:
			bag_node.name = "NpcStandBag_%d" % hole_num
			_set_golfer_visibility_range(bag_node, 550.0)
			group_root.add_child(bag_node)
			var by := _sample_surface_ground_y(bag_pos2, 0.16, cy)
			bag_node.global_transform = Transform3D(_make_spectator_facing_basis(-aim_right2).scaled(Vector3.ONE * 1.18), Vector3(bag_pos2.x, by, bag_pos2.y))

	# Small crisp golf ball for the active striker
	var ball_mi := MeshInstance3D.new()
	ball_mi.name = "NpcBall_%d" % hole_num
	var b_sphere := SphereMesh.new()
	b_sphere.radius = 0.024
	b_sphere.height = 0.048
	b_sphere.radial_segments = 8
	b_sphere.rings = 4
	var b_mat := StandardMaterial3D.new()
	b_mat.albedo_color = Color(0.97, 0.97, 0.95)
	b_mat.roughness = 0.30
	b_sphere.material = b_mat
	ball_mi.mesh = b_sphere
	ball_mi.visibility_range_end = 260.0
	group_root.add_child(ball_mi)
	var ball_y0 := _sample_surface_ground_y(center_pt, 0.04, cy) + 0.025
	var ball_rest := Vector3(center_pt.x, ball_y0, center_pt.y)
	ball_mi.global_position = ball_rest

	var cycle_dur := _rng.randf_range(34.0, 52.0) if role == "green_putting" else _rng.randf_range(44.0, 68.0)
	_npc_groups.append({
		"root": group_root,
		"hole_id": str(hole_id),
		"hole_num": hole_num,
		"role": role,
		"pos": group_world_pos,
		"pin_pos": Vector3(green_pt.x, CourseDetailEnhancerGD._sample_height(green_pt.x, green_pt.y, _height_info, cy) + 0.025, green_pt.y),
		"ball": ball_mi,
		"ball_rest": ball_rest,
		"aim_dir": Vector3(aim_dir2.x, 0.0, aim_dir2.y).normalized(),
		"members": members,
		"cycle_t": _rng.randf_range(4.0, cycle_dur * 0.72),
		"cycle_dur": cycle_dur,
		"hit_triggered": false,
	})


func _update_npc_golfer_groups(delta: float, cam_pos: Vector3) -> void:
	if _npc_groups.is_empty():
		return
	var active_hole_num := _get_active_hole_number()
	var player_ball_pos := _get_active_player_ball_pos()
	var suppress_sfx := _is_player_shot_or_modal_active()

	for grp in _npc_groups:
		var groot: Node3D = grp["root"]
		var gpos: Vector3 = grp["pos"]
		var dist_cam := gpos.distance_to(cam_pos)
		var same_hole := (active_hole_num > 0 and int(grp["hole_num"]) == active_hole_num)
		var too_close := (dist_cam < NPC_ACTIVE_HOLE_HIDE_M) or (player_ball_pos.distance_to(gpos) < NPC_ACTIVE_HOLE_HIDE_M)

		if same_hole or too_close:
			groot.visible = false
			continue

		groot.visible = true
		if dist_cam > NPC_UPDATE_RANGE_M:
			continue

		var ct: float = float(grp["cycle_t"]) + delta
		var cdur: float = float(grp["cycle_dur"])
		if ct >= cdur:
			ct = fmod(ct, cdur)
			grp["hit_triggered"] = false
		grp["cycle_t"] = ct

		var is_putt := (str(grp["role"]) == "green_putting")
		# Swing happens near end of cycle (last ~6 seconds of long relaxed routine)
		var act_start := cdur - 6.2
		var t_act := ct - act_start
		_animate_npc_group(grp, t_act, is_putt, dist_cam, suppress_sfx)


func _animate_npc_group(grp: Dictionary, t_act: float, is_putt: bool, dist_cam: float, suppress_sfx: bool) -> void:
	var ball_mi := grp.get("ball") as MeshInstance3D
	var ball_rest: Vector3 = grp["ball_rest"]
	var pin_pos: Vector3 = grp["pin_pos"]
	var aim_dir: Vector3 = grp["aim_dir"]

	# Swing timings
	var impact_t := 2.40 if is_putt else 2.25
	var arm_z := 0.0
	var torso_y := 0.0
	var torso_x := 0.36 if is_putt else 0.30
	var head_y := 0.0

	if t_act < 0.0:
		# Calm address / green-reading / pre-shot routine
		var idle_phase := (_elapsed * 0.65) + float(grp["hole_num"])
		torso_x = (0.34 if is_putt else 0.24) + sin(idle_phase) * 0.015
		arm_z = sin(idle_phase * 1.4) * 0.03
		head_y = maxf(0.0, sin(idle_phase * 0.5)) * (0.45 if is_putt else 0.25)
		if ball_mi != null:
			ball_mi.visible = true
			ball_mi.global_position = ball_rest
	elif t_act < impact_t:
		if is_putt:
			# 0.0..1.4s steady, 1.4..2.2s gentle pendulum backstroke, 2.2..2.4s smooth forward stroke to impact
			var back_end := 1.4
			if t_act >= back_end:
				var u := (t_act - back_end) / (impact_t - back_end)
				if u < 0.72:
					var bu := _smooth01(u / 0.72)
					arm_z = -0.32 * bu
				else:
					var fu := (u - 0.72) / 0.28
					arm_z = lerpf(-0.32, 0.0, fu * fu)
		else:
			# 0.0..1.1s settle, 1.1..2.05s shoulder coil backswing, 2.05..2.25s crisp downswing
			if t_act >= 1.1:
				var u := (t_act - 1.1) / (impact_t - 1.1)
				if u < 0.80:
					var bu := _smooth01(u / 0.80)
					arm_z = -1.32 * bu
					torso_y = -0.58 * bu
					head_y = 0.22 * bu
				else:
					var du := (u - 0.80) / 0.20
					var eased := du * du
					arm_z = lerpf(-1.32, 0.0, eased)
					torso_y = lerpf(-0.58, 0.08, eased)
		if ball_mi != null:
			ball_mi.visible = true
			ball_mi.global_position = ball_rest
	else:
		# Trigger distant faint audio at impact once per cycle
		if not bool(grp.get("hit_triggered", false)):
			grp["hit_triggered"] = true
			if not suppress_sfx:
				_try_play_distant_npc_sound(ball_rest, dist_cam, is_putt)

		var post_t := t_act - impact_t
		if is_putt:
			var f_u := minf(1.0, post_t / 0.42)
			arm_z = lerpf(0.0, 0.34, _smooth01(f_u)) * (1.0 - _smooth01((post_t - 1.6) / 1.0) if post_t > 1.6 else 1.0)
			head_y = 0.48 * _smooth01(minf(1.0, post_t / 0.55))
			if ball_mi != null:
				if post_t < 2.6:
					var roll_u := _smooth01(post_t / 2.3)
					var bp := ball_rest.lerp(pin_pos, roll_u * 0.94)
					bp.y = CourseDetailEnhancerGD._sample_height(bp.x, bp.z, _height_info, ball_rest.y) + 0.025
					ball_mi.visible = true
					ball_mi.global_position = bp
				else:
					ball_mi.visible = false
		else:
			var follow_u := minf(1.0, post_t / 0.38)
			var decay_u := _smooth01((post_t - 2.2) / 1.2) if post_t > 2.2 else 0.0
			arm_z = lerpf(0.0, 1.78, _smooth01(follow_u)) * (1.0 - decay_u)
			torso_y = lerpf(0.08, 0.88, _smooth01(follow_u)) * (1.0 - decay_u)
			head_y = 0.55 * _smooth01(follow_u) * (1.0 - decay_u)
			torso_x = lerpf(0.30, 0.14, _smooth01(follow_u))
			if ball_mi != null:
				if post_t < 2.4:
					var u_b := post_t / 2.4
					var horiz := post_t * 34.0
					var vert := post_t * 16.0 - 0.5 * 9.81 * post_t * post_t
					ball_mi.visible = (vert >= -0.2)
					ball_mi.global_position = ball_rest + aim_dir * horiz + Vector3(0.0, vert, 0.0)
				else:
					ball_mi.visible = false

	var members: Array = grp.get("members", [])
	for m in members:
		var torso: Node3D = m.get("torso")
		var head: Node3D = m.get("head")
		var arms: Node3D = m.get("swing_arms")
		if bool(m.get("is_striker", false)):
			if torso != null:
				torso.rotation = Vector3(torso_x, torso_y, 0.0)
			if head != null:
				head.rotation = Vector3(0.18 if t_act < impact_t else -0.04, head_y, 0.0)
			if arms != null:
				arms.rotation = Vector3(0.0, -0.22 * clampf(-arm_z / 1.32, 0.0, 1.0), arm_z)
		else:
			var p_off := float(m.get("phase_off", 0.0))
			if torso != null:
				torso.rotation = Vector3(0.05 + sin(_elapsed * 0.5 + p_off) * 0.015, 0.0, 0.0)
			if head != null:
				var watch_yaw := clampf(sin(_elapsed * 0.4 + p_off) * 0.18, -0.28, 0.28)
				head.rotation = Vector3(0.06, watch_yaw, 0.0)


func _try_play_distant_npc_sound(world_pos: Vector3, dist_cam: float, is_putt: bool) -> void:
	if _sfx_shot_3d == null or not is_instance_valid(_sfx_shot_3d):
		return
	if _elapsed < _next_ambient_sfx_time:
		return
	if dist_cam < NPC_SWING_SFX_MIN_M:
		return
	if is_putt:
		if dist_cam > NPC_PUTT_SFX_MAX_M or _sfx_putt_stream == null:
			return
		_sfx_shot_3d.stream = _sfx_putt_stream
		_sfx_shot_3d.volume_db = -26.0
		_sfx_shot_3d.max_distance = NPC_PUTT_SFX_MAX_M + 10.0
	else:
		if dist_cam > NPC_SWING_SFX_MAX_M:
			return
		var clip := _sfx_drive_stream if (_rng.randi() % 2 == 0 and _sfx_drive_stream != null) else _sfx_iron_stream
		if clip == null:
			return
		_sfx_shot_3d.stream = clip
		_sfx_shot_3d.volume_db = -17.0
		_sfx_shot_3d.max_distance = NPC_SWING_SFX_MAX_M

	_sfx_shot_3d.global_position = world_pos
	_sfx_shot_3d.pitch_scale = _rng.randf_range(0.88, 1.04)
	_sfx_shot_3d.play()
	_next_ambient_sfx_time = _elapsed + NPC_MIN_SFX_INTERVAL_S + _rng.randf_range(4.0, 18.0)


func _spawn_soaring_birds(scene_root: Node) -> void:
	var center := Vector2.ZERO
	var radius := 180.0
	var terrain := scene_root.find_child("UnifiedTerrain", true, false) as MeshInstance3D
	if terrain == null:
		terrain = scene_root.find_child("RoughGround", true, false) as MeshInstance3D
	if terrain != null and terrain.mesh != null:
		var a := terrain.mesh.get_aabb()
		center = Vector2(terrain.global_position.x + a.position.x + a.size.x * 0.5, terrain.global_position.z + a.position.z + a.size.z * 0.5)
		radius = maxf(95.0, minf(a.size.x, a.size.z) * 0.28)

	var base_y := CourseDetailEnhancerGD._sample_height(center.x, center.y, _height_info, 0.0)
	for i in range(6):
		var bird := UltraPackManagerGD.load_glb_scene("res://UltraAssets/ambient/bird_soaring.glb")
		if bird == null:
			break
		bird.name = "AmbientBird_%d" % i
		bird.scale = Vector3.ONE * 1.15
		add_child(bird)
		var ring_off := Vector2(cos(float(i) * 1.9), sin(float(i) * 1.9)) * (radius * 0.45)
		_birds.append({
			"node": bird,
			"center": Vector3(center.x + ring_off.x, base_y + 42.0 + float(i) * 5.5, center.y + ring_off.y),
			"radius": 28.0 + float(i % 3) * 14.0,
			"omega": 0.14 + float(i % 2) * 0.05,
			"phase": float(i) * 1.1,
		})


func _spawn_dusk_insects(scene_root: Node) -> void:
	var water_polys := UltraCourseEnhancerGD._collect_water_polygons(scene_root)
	if water_polys.is_empty():
		return
	for wp in water_polys:
		if wp.size() < 4:
			continue
		for k in range(0, wp.size(), maxi(1, int(wp.size() / 6))):
			if _insect_centers.size() >= 36:
				break
			var p := wp[k]
			var py := CourseDetailEnhancerGD._sample_height(p.x, p.y, _height_info, 0.0) + 0.65
			_insect_centers.append(Vector3(p.x, py, p.y))
		if _insect_centers.size() >= 36:
			break

	if _insect_centers.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var quad := QuadMesh.new()
	quad.size = Vector2(0.05, 0.05)
	mm.mesh = quad
	mm.instance_count = _insect_centers.size()
	for i in range(_insect_centers.size()):
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, _insect_centers[i]))

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(1.0, 0.88, 0.45, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.mesh.surface_set_material(0, mat)

	_insect_mmi = MultiMeshInstance3D.new()
	_insect_mmi.name = "DuskShorelineInsects"
	_insect_mmi.multimesh = mm
	_insect_mmi.visibility_range_end = 90.0
	_insect_mmi.visible = (UltraLightingGlobalsGD.get_dusk_factor() > 0.15)
	add_child(_insect_mmi)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

static func _smooth01(x: float) -> float:
	var c := clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


static func _make_golfer_target_basis(aim_dir2: Vector2) -> Basis:
	var tx := Vector3(aim_dir2.x, 0.0, aim_dir2.y).normalized()
	if tx.length_squared() < 0.01:
		tx = Vector3.RIGHT
	var tz := tx.cross(Vector3.UP).normalized()
	return Basis(tx, Vector3.UP, tz).orthonormalized()


static func _make_spectator_facing_basis(fwd_dir2: Vector2) -> Basis:
	var tz := Vector3(fwd_dir2.x, 0.0, fwd_dir2.y).normalized()
	if tz.length_squared() < 0.01:
		tz = Vector3.BACK
	var tx := Vector3.UP.cross(tz).normalized()
	return Basis(tx, Vector3.UP, tz).orthonormalized()


static func _configure_golfer_mode(gnode: Node3D, is_striker: bool, is_putt: bool) -> void:
	var swing_arms := gnode.find_child("PivotSwingArms", true, false) as Node3D
	var idle_arms := gnode.find_child("PivotIdleArms", true, false) as Node3D
	var club_full := gnode.find_child("ClubFull", true, false) as Node3D
	var club_putt := gnode.find_child("ClubPutt", true, false) as Node3D
	if swing_arms != null:
		swing_arms.visible = is_striker
	if idle_arms != null:
		idle_arms.visible = not is_striker
	if club_full != null:
		club_full.visible = is_striker and not is_putt
	if club_putt != null:
		club_putt.visible = is_striker and is_putt


static func _set_golfer_visibility_range(root_n: Node3D, end_m: float) -> void:
	var meshes: Array = root_n.find_children("*", "MeshInstance3D", true, false)
	if root_n is MeshInstance3D:
		meshes.append(root_n)
	for ch in meshes:
		var mi := ch as MeshInstance3D
		if mi != null:
			mi.visibility_range_end = end_m
			mi.visibility_range_end_margin = 45.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


static func _tint_golfer_materials(gnode: Node3D, seed_idx: int) -> void:
	var polo_colors: Array[Color] = [
		Color(0.11, 0.21, 0.38),
		Color(0.14, 0.31, 0.20),
		Color(0.46, 0.13, 0.16),
		Color(0.26, 0.48, 0.68),
		Color(0.91, 0.90, 0.86),
		Color(0.22, 0.24, 0.28),
		Color(0.82, 0.44, 0.22),
	]
	var pant_colors: Array[Color] = [
		Color(0.68, 0.60, 0.48),
		Color(0.76, 0.73, 0.66),
		Color(0.21, 0.22, 0.25),
		Color(0.14, 0.19, 0.30),
	]
	var cap_colors: Array[Color] = [
		Color(0.93, 0.92, 0.89),
		Color(0.13, 0.20, 0.33),
		Color(0.16, 0.28, 0.19),
		Color(0.74, 0.71, 0.64),
	]
	var skin_colors: Array[Color] = [
		Color(0.82, 0.64, 0.52),
		Color(0.73, 0.53, 0.40),
		Color(0.60, 0.41, 0.30),
		Color(0.40, 0.26, 0.18),
	]
	var palette := {
		"polo": polo_colors[seed_idx % polo_colors.size()],
		"pants": pant_colors[(seed_idx * 3) % pant_colors.size()],
		"cap": cap_colors[(seed_idx * 5) % cap_colors.size()],
		"skin": skin_colors[(seed_idx * 7) % skin_colors.size()],
	}
	var meshes: Array = gnode.find_children("*", "MeshInstance3D", true, false)
	if gnode is MeshInstance3D:
		meshes.append(gnode)
	for ch in meshes:
		var mi := ch as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s)
			if not (mat is StandardMaterial3D):
				continue
			var mname := str(mat.resource_name).to_lower()
			for k in palette.keys():
				if mname == k:
					var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup.albedo_color = palette[k]
					mi.set_surface_override_material(s, dup)
					break


func _resolve_npc_holes_info(scene_root: Node) -> Dictionary:
	if scene_root.has_meta("hole_info_override") and scene_root.get_meta("hole_info_override") is Dictionary:
		return scene_root.get_meta("hole_info_override") as Dictionary
	return UltraCoursePropsGD._load_course_holes_info(scene_root)


static func _sample_hole_path_2d(hpath: Array, tee_pt: Vector2, green_pt: Vector2, u: float) -> Vector2:
	var pts := PackedVector2Array()
	for p in hpath:
		if p is Array and (p as Array).size() >= 2:
			pts.append(Vector2(float(p[0]), float(p[1])))
		elif p is Vector2:
			pts.append(p as Vector2)
	if pts.size() >= 2 and _polyline_length(pts) >= 1.0:
		return _sample_polyline_pose(pts, clampf(u, 0.0, 1.0), 1.0)["pos"] as Vector2
	return tee_pt.lerp(green_pt, clampf(u, 0.0, 1.0))


static func _is_spot_unsafe(pt: Vector2, water_polys: Array, bunker_polys: Array, path_excl: Dictionary) -> bool:
	if UltraCourseEnhancerGD.is_point_on_path_or_road(pt.x, pt.y, path_excl):
		return true
	for wp in water_polys:
		if wp is PackedVector2Array and Geometry2D.is_point_in_polygon(pt, wp as PackedVector2Array):
			return true
	for bp in bunker_polys:
		if bp is PackedVector2Array and Geometry2D.is_point_in_polygon(pt, bp as PackedVector2Array):
			return true
	return false


func _get_active_hole_number() -> int:
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var mp := (ml as SceneTree).root.get_node_or_null("MultiplayerManager")
		if mp != null and mp.get("hole_ids") is Array:
			var hids: Array = mp.get("hole_ids")
			var hi := int(mp.get("current_hole_index"))
			if hi >= 0 and hi < hids.size():
				var parsed := str(hids[hi]).to_int()
				return parsed if parsed > 0 else (hi + 1)
	if _scene_root != null and is_instance_valid(_scene_root) and "current_hole_id" in _scene_root:
		var cid := str(_scene_root.get("current_hole_id")).to_int()
		if cid > 0:
			return cid
	if _scene_root != null and is_instance_valid(_scene_root) and "current_practice_hole_index" in _scene_root:
		return maxi(1, int(_scene_root.get("current_practice_hole_index")) + 1)
	return 0


func _get_active_player_ball_pos() -> Vector3:
	if _scene_root != null and is_instance_valid(_scene_root):
		var player := _scene_root.get_node_or_null("Player")
		if player != null and player.get("ball") is Node3D:
			return (player.get("ball") as Node3D).global_position
	return Vector3(1e6, 0.0, 1e6)


func _is_player_shot_or_modal_active() -> bool:
	if _scene_root != null and is_instance_valid(_scene_root):
		var player := _scene_root.get_node_or_null("Player")
		if player != null and player.get("ball") != null:
			var ball = player.get("ball")
			if "state" in ball and int(ball.get("state")) != 0:
				return true
		var cp := _scene_root.get_node_or_null("MultiplayerController")
		if cp != null and cp.get("hud_scorecard") is CanvasItem and (cp.get("hud_scorecard") as CanvasItem).visible:
			return true
	return false


static func _to_packed_vec2(raw) -> PackedVector2Array:
	var out := PackedVector2Array()
	if raw is PackedVector2Array:
		return raw as PackedVector2Array
	if raw is Array:
		for p in raw:
			if p is Vector2:
				out.append(p as Vector2)
	return out


static func _chain_cart_path_polylines(raw_paths: Array) -> Array[PackedVector2Array]:
	var segs: Array[PackedVector2Array] = []
	for p_raw in raw_paths:
		var pts := _to_packed_vec2(p_raw)
		if pts.size() >= 2 and _polyline_length(pts) >= 4.0:
			segs.append(pts)
	if segs.size() <= 1:
		return segs

	var used := PackedByteArray()
	used.resize(segs.size())
	var chains: Array[PackedVector2Array] = []
	const SNAP_M := 16.0
	const MAX_CHAIN_LEN_M := 1800.0

	for i in range(segs.size()):
		if used[i] != 0:
			continue
		used[i] = 1
		var cur := Array(segs[i])
		var cur_len := _polyline_length(segs[i])
		var grew := true
		while grew and cur_len < MAX_CHAIN_LEN_M:
			grew = false
			var tail: Vector2 = cur[cur.size() - 1]
			var tail_dir: Vector2 = (cur[cur.size() - 1] - cur[cur.size() - 2]).normalized()
			var best_idx := -1
			var best_rev := false
			var best_score := 1e9
			for j in range(segs.size()):
				if used[j] != 0:
					continue
				var cand := segs[j]
				var cl := _polyline_length(cand)
				if cur_len + cl > MAX_CHAIN_LEN_M + 200.0:
					continue
				var d_start := tail.distance_to(cand[0])
				if d_start <= SNAP_M:
					var cand_dir := (cand[1] - cand[0]).normalized()
					if tail_dir.dot(cand_dir) >= 0.10 and d_start < best_score:
						best_score = d_start
						best_idx = j
						best_rev = false
				var d_end := tail.distance_to(cand[cand.size() - 1])
				if d_end <= SNAP_M:
					var cand_dir_r := (cand[cand.size() - 2] - cand[cand.size() - 1]).normalized()
					if tail_dir.dot(cand_dir_r) >= 0.10 and d_end < best_score:
						best_score = d_end
						best_idx = j
						best_rev = true
			if best_idx >= 0:
				used[best_idx] = 1
				var add_p := segs[best_idx]
				cur_len += _polyline_length(add_p)
				if best_rev:
					for k in range(add_p.size() - 1, -1, -1):
						if (cur[cur.size() - 1] as Vector2).distance_to(add_p[k]) > 0.5:
							cur.append(add_p[k])
				else:
					for k in range(add_p.size()):
						if (cur[cur.size() - 1] as Vector2).distance_to(add_p[k]) > 0.5:
							cur.append(add_p[k])
				grew = true
		var grew_head := true
		while grew_head and cur_len < MAX_CHAIN_LEN_M:
			grew_head = false
			var head: Vector2 = cur[0]
			var head_in_dir: Vector2 = (cur[0] - cur[1]).normalized()
			var best_hi := -1
			var best_hrev := false
			var best_hscore := 1e9
			for j in range(segs.size()):
				if used[j] != 0:
					continue
				var cand := segs[j]
				var cl := _polyline_length(cand)
				if cur_len + cl > MAX_CHAIN_LEN_M + 200.0:
					continue
				var d_end := head.distance_to(cand[cand.size() - 1])
				if d_end <= SNAP_M:
					var cand_back_dir := (cand[cand.size() - 2] - cand[cand.size() - 1]).normalized()
					if head_in_dir.dot(cand_back_dir) >= 0.10 and d_end < best_hscore:
						best_hscore = d_end
						best_hi = j
						best_hrev = false
				var d_start := head.distance_to(cand[0])
				if d_start <= SNAP_M:
					var cand_fwd_dir := (cand[1] - cand[0]).normalized()
					if head_in_dir.dot(cand_fwd_dir) >= 0.10 and d_start < best_hscore:
						best_hscore = d_start
						best_hi = j
						best_hrev = true
			if best_hi >= 0:
				used[best_hi] = 1
				var add_hp := segs[best_hi]
				cur_len += _polyline_length(add_hp)
				var prep: Array = []
				if best_hrev:
					for k in range(add_hp.size() - 1, -1, -1):
						if prep.is_empty() or (prep[prep.size() - 1] as Vector2).distance_to(add_hp[k]) > 0.5:
							prep.append(add_hp[k])
				else:
					for k in range(add_hp.size()):
						if prep.is_empty() or (prep[prep.size() - 1] as Vector2).distance_to(add_hp[k]) > 0.5:
							prep.append(add_hp[k])
				for ci in range(cur.size()):
					if prep.is_empty() or (prep[prep.size() - 1] as Vector2).distance_to(cur[ci]) > 0.5:
						prep.append(cur[ci])
				cur = prep
				grew_head = true
		chains.append(PackedVector2Array(cur))
	return chains


static func _polyline_length(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(pts.size() - 1):
		s += pts[i].distance_to(pts[i + 1])
	return s


static func _sample_polyline_pose(pts: PackedVector2Array, t: float, dir_sign: float) -> Dictionary:
	var total := _polyline_length(pts)
	var target := clampf(t, 0.0, 1.0) * total
	var acc := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var sl := a.distance_to(b)
		if acc + sl >= target or i == pts.size() - 2:
			var local_t := clampf((target - acc) / maxf(0.001, sl), 0.0, 1.0)
			var pos := a.lerp(b, local_t)
			var fwd := (b - a).normalized() * (1.0 if dir_sign >= 0.0 else -1.0)
			return {"pos": pos, "fwd": fwd}
		acc += sl
	return {"pos": pts[0], "fwd": Vector2(0.0, 1.0)}


static func _is_near_excluded(pt: Vector2, excl_polys: Array[Dictionary], excl_grid: Dictionary, margin: float) -> bool:
	if UltraCourseEnhancerGD._point_in_excluded_polys(pt, excl_polys, excl_grid):
		return true
	for ang in [0.0, 1.5708, 3.1416, 4.7124]:
		var sp := pt + Vector2(cos(ang), sin(ang)) * margin
		if UltraCourseEnhancerGD._point_in_excluded_polys(sp, excl_polys, excl_grid):
			return true
	return false


static func _tint_vehicle_paint(car_root: Node3D, paint_color: Color) -> void:
	if car_root == null:
		return
	for child in car_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s)
			if mat is StandardMaterial3D and str(mat.resource_name).to_lower().contains("paint"):
				var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				dup.albedo_color = paint_color
				mi.set_surface_override_material(s, dup)


func _get_active_camera() -> Camera3D:
	var vp := get_viewport()
	if vp != null:
		return vp.get_camera_3d()
	return null


static func _is_pos_in_cam_frustum(cam: Camera3D, pos: Vector3) -> bool:
	if cam == null:
		return false
	if cam.has_method("is_position_in_frustum"):
		return bool(cam.is_position_in_frustum(pos))
	var fwd := -cam.global_transform.basis.z
	return fwd.dot((pos - cam.global_position).normalized()) > 0.25


func _sample_surface_ground_y(pt2: Vector2, half_span: float, fallback_y: float) -> float:
	var h := CourseDetailEnhancerGD._sample_height(pt2.x, pt2.y, _height_info, fallback_y)
	if half_span > 0.05:
		for off in [Vector2(half_span, 0.0), Vector2(-half_span, 0.0), Vector2(0.0, half_span), Vector2(0.0, -half_span)]:
			h = maxf(h, CourseDetailEnhancerGD._sample_height(pt2.x + off.x, pt2.y + off.y, _height_info, h))
	if is_inside_tree() and get_world_3d() != null:
		var dss := get_world_3d().direct_space_state
		if dss != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(pt2.x, h + 4.0, pt2.y), Vector3(pt2.x, h - 4.0, pt2.y))
			q.collision_mask = 1
			var hit := dss.intersect_ray(q)
			if not hit.is_empty() and hit.has("position"):
				h = maxf(h, (hit["position"] as Vector3).y)
	return h + 0.008
