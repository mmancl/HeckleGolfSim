extends Node3D
class_name UltraFidelityGrass

## UltraFidelityGrass
## Cinema-realistic multi-height GPU-instanced 3D grass, native fescue, seed stalks,
## alpine wildflowers, and ball-lie visibility beacon for Ultra graphics mode:
##   1A. Hero Foreground Rough Ring (0 - 9.5m): Dense fine tapered (4.4 - 7.8cm) blades
##   1B. Regular Rough Mid Ring (8.5 - 26m): Short (4.2 - 7.4cm) dark forest-emerald blades
##   2. Medium-Height Rough + Wildflowers (0 - 42m): Clumped (12 - 24cm) warm olive tufts + yellow/white blossoms
##   3. Deep Native Fescue Near (0 - 27m): Dense tall (28 - 62cm) arching ribbons + seed panicles
##   4. Deep Native Fescue Silhouette Far (24.5 - 74m): Lightweight horizon/hillside silhouette tussocks
##   5. Resting Ball-Lie Halo: Soft warm amber ground glow when ball is nestled in tall rough
## Zero CPU MultiMesh rebuilds occur while the ball is in flight or rolling.

const HERO_ROUGH_COUNT: int = 2400
const HERO_ROUGH_RADIUS: float = 9.5
const REG_ROUGH_COUNT: int = 1800
const REG_ROUGH_INNER_RADIUS: float = 8.5
const REG_ROUGH_OUTER_RADIUS: float = 26.0
const MED_ROUGH_COUNT: int = 1800
const NEAR_FESCUE_RADIUS: float = 27.0
const NEAR_FESCUE_CELL: float = 0.54
const FAR_FESCUE_RADIUS: float = 74.0
const FAR_FESCUE_CELL: float = 1.95
## Static per-hole far-fescue corridor (tee/ball -> hole, up to ~350 yds / 330 m)
## Built once per hole so long grass is already rendered downrange before the ball is hit or lands.
const CORRIDOR_MAX_LENGTH: float = 330.0
const CORRIDOR_MIN_LENGTH: float = 120.0
const CORRIDOR_BACK_MARGIN: float = 25.0
const CORRIDOR_HALF_WIDTH: float = 70.0
const CORRIDOR_CELL: float = 2.40
const CORRIDOR_MAX_INSTANCES: int = 9200

var _scene_root: Node = null
var _terrain_mesh_inst: MeshInstance3D = null
var _hero_mmi: MultiMeshInstance3D = null
var _reg_mmi: MultiMeshInstance3D = null
var _med_mmi: MultiMeshInstance3D = null
var _fescue_near_mmi: MultiMeshInstance3D = null
var _fescue_far_mmi: MultiMeshInstance3D = null
var _fescue_corridor_mmi: MultiMeshInstance3D = null
var _ball_halo_mesh: MeshInstance3D = null

var _corridor_origin: Vector2 = Vector2(99999.0, 99999.0)
var _corridor_fwd: Vector2 = Vector2(0.0, -1.0)
var _corridor_len: float = 0.0
var _corridor_hole_key: Vector3 = Vector3(99999.0, 99999.0, 99999.0)
var _corridor_built: bool = false

var _terrain_min_xz: Vector2 = Vector2(-500.0, -500.0)
var _terrain_size_xz: Vector2 = Vector2(1000.0, 1000.0)
var _splat_tex: Texture2D = null
var _splat_img: Image = null
var _ultra_rough_tex: Texture2D = null
var _terrain_ao_tex: Texture2D = null
var _ultra_zone_img: Image = null
var _height_info: Dictionary = {}
var _bunker_polys: Array = []
var _water_polys: Array = []
var _cart_path_segments: Array = []
var _cart_path_grid: Dictionary = {}
var _path_exclusion_idx: Dictionary = {}
var _uce_script = null
const CART_PATH_GRID_CELL: float = 25.0

var _is_driving_range: bool = false
var _is_putting_minigame: bool = false
var _is_course_scene: bool = false
var _is_desert_course: bool = false
var _tracked_ball: Node3D = null
var _was_ball_moving: bool = false
var _cached_player: Node = null
var _last_anchor_pos: Vector3 = Vector3(99999.0, 99999.0, 99999.0)
var _freecam_cooldown: float = 0.0
var _fescue_enabled: bool = true


func setup(scene_root: Node) -> void:
	_scene_root = scene_root
	if _scene_root == null:
		_cleanup_grass_nodes()
		return

	_is_driving_range = MobilePerformance.is_driving_range_node(_scene_root)
	_is_putting_minigame = MobilePerformance.is_putting_minigame_node(_scene_root)
	_is_course_scene = MobilePerformance.is_ultra_course_scene(_scene_root)
	_is_desert_course = false
	if ResourceLoader.exists("res://HighFidelity/Foliage/biome_classifier.gd"):
		var bc = load("res://HighFidelity/Foliage/biome_classifier.gd")
		if bc != null and bc.has_method("detect_course_biome"):
			_is_desert_course = (str(bc.detect_course_biome(_scene_root)) == bc.DESERT_CANYON)
	var suppress_grass := _is_grass_suppressed()
	if suppress_grass:
		_fescue_enabled = false
		_cleanup_grass_nodes()
		return

	_fescue_enabled = (not _is_desert_course) and MobilePerformance.is_ultra_fescue_enabled_for_quality(_scene_root, "Ultra")
	_discover_terrain_and_hazards()
	if _hero_mmi == null:
		_build_hero_rough_multimesh()
	if _reg_mmi == null:
		_build_regular_rough_multimesh()
	if _fescue_enabled:
		if _med_mmi == null:
			_build_medium_rough_multimesh()
		if _fescue_near_mmi == null:
			_build_deep_fescue_near_multimesh()
		if _fescue_far_mmi == null:
			_build_deep_fescue_far_multimesh()
		if _fescue_corridor_mmi == null:
			_build_hole_corridor_fescue_multimesh()
		if _ball_halo_mesh == null:
			_build_ball_lie_halo()
	if is_inside_tree():
		_refresh_anchor(true)


func _ready() -> void:
	if _scene_root != null and not _is_grass_suppressed():
		_refresh_anchor(true)


func _exit_tree() -> void:
	_cleanup_grass_nodes()


func _is_grass_suppressed() -> bool:
	if _scene_root == null:
		return true
	if _is_driving_range or _is_putting_minigame or not _is_course_scene or not MobilePerformance.is_ultra_course_scene(_scene_root):
		return true
	var p := str(_scene_root.scene_file_path).to_lower()
	var n := str(_scene_root.name).to_lower()
	for kw in ["chipping", "closest_to_pin", "closesttopin", "loft_control", "loftcontrol", "shape_practice", "shapepractice", "training_arena", "trainingarena", "training"]:
		if p.contains(kw) or n.contains(kw):
			return true
	return false


func _set_all_grass_visible(vis: bool) -> void:
	for mmi in [_hero_mmi, _reg_mmi, _med_mmi, _fescue_near_mmi, _fescue_far_mmi, _fescue_corridor_mmi]:
		if mmi != null:
			mmi.visible = vis
	if _ball_halo_mesh != null and not vis:
		_ball_halo_mesh.visible = false


func _cleanup_grass_nodes() -> void:
	for node in [_hero_mmi, _reg_mmi, _med_mmi, _fescue_near_mmi, _fescue_far_mmi, _fescue_corridor_mmi, _ball_halo_mesh]:
		if node != null and is_instance_valid(node):
			node.visible = false
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.queue_free()
	_hero_mmi = null
	_reg_mmi = null
	_med_mmi = null
	_fescue_near_mmi = null
	_fescue_far_mmi = null
	_fescue_corridor_mmi = null
	_ball_halo_mesh = null
	_corridor_built = false


func set_fescue_enabled(enabled: bool) -> void:
	var suppress_grass := _is_grass_suppressed()
	if suppress_grass or _is_desert_course:
		_fescue_enabled = false
		if suppress_grass:
			_set_all_grass_visible(false)
		else:
			for mmi in [_med_mmi, _fescue_near_mmi, _fescue_far_mmi, _fescue_corridor_mmi]:
				if mmi != null:
					mmi.visible = false
		return
	if _fescue_enabled == enabled:
		return
	_fescue_enabled = enabled
	if enabled:
		if _med_mmi == null:
			_build_medium_rough_multimesh()
		if _fescue_near_mmi == null:
			_build_deep_fescue_near_multimesh()
		if _fescue_far_mmi == null:
			_build_deep_fescue_far_multimesh()
		if _fescue_corridor_mmi == null:
			_build_hole_corridor_fescue_multimesh()
		if _ball_halo_mesh == null:
			_build_ball_lie_halo()
	if _hero_mmi != null:
		_hero_mmi.visible = true
	if _reg_mmi != null:
		_reg_mmi.visible = true
	if _med_mmi != null:
		_med_mmi.visible = enabled
	if _fescue_near_mmi != null:
		_fescue_near_mmi.visible = enabled
	if _fescue_far_mmi != null:
		_fescue_far_mmi.visible = enabled
	if _fescue_corridor_mmi != null:
		_fescue_corridor_mmi.visible = enabled
	if _ball_halo_mesh != null and not enabled:
		_ball_halo_mesh.visible = false
	_refresh_anchor(true)


func _process(delta: float) -> void:
	if _is_grass_suppressed():
		return

	var ball_moving := _is_ball_moving()
	if _was_ball_moving and not ball_moving:
		_was_ball_moving = false
		_refresh_anchor(true)
		return
	_was_ball_moving = ball_moving

	# Never rebuild MultiMesh buffers while the ball is in flight or rolling
	if ball_moving:
		if _ball_halo_mesh != null:
			_ball_halo_mesh.visible = false
		return

	_freecam_cooldown = maxf(0.0, _freecam_cooldown - delta)
	if _freecam_cooldown <= 0.0:
		var anchor := _get_active_anchor()
		if anchor.distance_squared_to(_last_anchor_pos) > 12.25: # > 3.5m movement (e.g. FreeCam or hole change)
			_freecam_cooldown = 0.16
			_refresh_anchor(false)


func _is_ball_moving() -> bool:
	var b := _find_ball()
	if b == null:
		return false
	if b.get("state") != null and int(b.get("state")) != 0:
		return true
	if b is CharacterBody3D and (b as CharacterBody3D).velocity.length_squared() > 0.05:
		return true
	return false


func _get_active_anchor() -> Vector3:
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null and vp.get_camera_3d() != null:
			var cam := vp.get_camera_3d()
			if cam.name == "FreeCamera3D":
				return cam.global_position
	var ball := _find_ball()
	if ball != null:
		return ball.global_position
	if is_inside_tree():
		var vp := get_viewport()
		if vp != null and vp.get_camera_3d() != null:
			return vp.get_camera_3d().global_position
	return Vector3.ZERO


func _on_ball_rest() -> void:
	_refresh_anchor(true)


func _discover_terrain_and_hazards() -> void:
	if _scene_root == null:
		return
	for tname in ["UnifiedTerrain", "DynamicGround", "RoughGround", "Terrain", "TerrainMesh"]:
		_terrain_mesh_inst = _scene_root.find_child(tname, true, false) as MeshInstance3D
		if _terrain_mesh_inst != null:
			break

	if _terrain_mesh_inst != null and _terrain_mesh_inst.mesh != null:
		var aabb := _terrain_mesh_inst.mesh.get_aabb()
		var gx := _terrain_mesh_inst.global_position.x if _terrain_mesh_inst.is_inside_tree() else _terrain_mesh_inst.position.x
		var gz := _terrain_mesh_inst.global_position.z if _terrain_mesh_inst.is_inside_tree() else _terrain_mesh_inst.position.z
		_terrain_min_xz = Vector2(gx + aabb.position.x, gz + aabb.position.z)
		_terrain_size_xz = Vector2(maxf(aabb.size.x, 1.0), maxf(aabb.size.z, 1.0))

		_splat_tex = null
		_ultra_rough_tex = null
		_terrain_ao_tex = null

		var surf_mat: Material = _terrain_mesh_inst.mesh.surface_get_material(0) if _terrain_mesh_inst.mesh.get_surface_count() > 0 else null
		var mat: Material = _terrain_mesh_inst.material_override if _terrain_mesh_inst.material_override != null else surf_mat
		if mat is ShaderMaterial:
			var sm := mat as ShaderMaterial
			_splat_tex = sm.get_shader_parameter("splat_map")
			_ultra_rough_tex = sm.get_shader_parameter("ultra_rough_map") as Texture2D
			_terrain_ao_tex = sm.get_shader_parameter("terrain_ao_map") as Texture2D
		if surf_mat is ShaderMaterial and surf_mat != mat:
			var ssm := surf_mat as ShaderMaterial
			if _splat_tex == null:
				_splat_tex = ssm.get_shader_parameter("splat_map")
			if _ultra_rough_tex == null:
				_ultra_rough_tex = ssm.get_shader_parameter("ultra_rough_map") as Texture2D
			if _terrain_ao_tex == null:
				_terrain_ao_tex = ssm.get_shader_parameter("terrain_ao_map") as Texture2D
		if _splat_tex == null and _terrain_mesh_inst.has_meta("orig_splat_map"):
			_splat_tex = _terrain_mesh_inst.get_meta("orig_splat_map")
		if _terrain_ao_tex == null and _terrain_mesh_inst.has_meta("terrain_ao_map"):
			_terrain_ao_tex = _terrain_mesh_inst.get_meta("terrain_ao_map") as Texture2D
		if _terrain_ao_tex == null and _terrain_mesh_inst.has_meta("orig_ao_map"):
			_terrain_ao_tex = _terrain_mesh_inst.get_meta("orig_ao_map") as Texture2D

		_splat_img = null
		if _splat_tex != null:
			var img := _splat_tex.get_image()
			if img != null:
				if img.is_compressed():
					img = img.duplicate()
					img.decompress()
				_splat_img = img

		var ensured_ultra_tex := CourseDetailEnhancer.ensure_ultra_rough_zones_map(_scene_root, _terrain_mesh_inst)
		if _ultra_rough_tex == null:
			_ultra_rough_tex = ensured_ultra_tex
		if _ultra_rough_tex == null and _terrain_mesh_inst.has_meta("ultra_rough_map"):
			_ultra_rough_tex = _terrain_mesh_inst.get_meta("ultra_rough_map") as Texture2D
		if _terrain_mesh_inst.has_meta("ultra_rough_image"):
			_ultra_zone_img = _terrain_mesh_inst.get_meta("ultra_rough_image") as Image

	# Reuse HighFidelityGrass hazard discovery via scene collision polygons & cart paths
	_bunker_polys.clear()
	_water_polys.clear()
	for child in _scene_root.find_children("*", "CollisionObject3D", true, false):
		var cname := child.name.to_lower()
		var st: int = int(child.get_meta("surface_type", -1))
		var is_sand: bool = bool(child.get_meta("is_sand", false))
		var is_wat: bool = bool(child.get_meta("is_water", false)) or cname.begins_with("water") or cname.contains("water")
		if is_sand or st == 5 or cname.begins_with("bunker") or cname.contains("bunker") or is_wat:
			var poly := PackedVector2Array()
			for meta_key in ["water_points", "boundary_polygon"]:
				if child.has_meta(meta_key):
					var p_meta = child.get_meta(meta_key)
					if p_meta is PackedVector2Array:
						poly = p_meta
					elif p_meta is Array:
						for pt in p_meta:
							if pt is Vector2:
								poly.append(pt)
					if poly.size() >= 3:
						break
			if poly.size() < 3:
				for sub in child.get_children():
					if sub is CollisionPolygon3D and (sub as CollisionPolygon3D).polygon.size() >= 3:
						poly = (sub as CollisionPolygon3D).polygon
						break
			if poly.size() >= 3:
				var child_xform: Transform3D = (child as Node3D).global_transform if (child as Node3D).is_inside_tree() else (child as Node3D).transform
				var world_poly := PackedVector2Array()
				var min_p := Vector2(99999.0, 99999.0)
				var max_p := Vector2(-99999.0, -99999.0)
				for pt in poly:
					var wp := child_xform * Vector3(pt.x, 0.0, pt.y)
					var p2 := Vector2(wp.x, wp.z)
					world_poly.append(p2)
					min_p.x = minf(min_p.x, p2.x)
					min_p.y = minf(min_p.y, p2.y)
					max_p.x = maxf(max_p.x, p2.x)
					max_p.y = maxf(max_p.y, p2.y)
				var entry := {"poly": world_poly, "aabb": Rect2(min_p, max_p - min_p)}
				if is_wat and not is_sand:
					_water_polys.append(entry)
				else:
					_bunker_polys.append(entry)

	_cart_path_segments.clear()
	_cart_path_grid.clear()
	_path_exclusion_idx.clear()
	_uce_script = load("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
	if _uce_script != null:
		_path_exclusion_idx = _uce_script.build_path_exclusion_index(_scene_root, 1.0, 1.30)
		_cart_path_segments = _path_exclusion_idx.get("segments", [])
		_cart_path_grid = _path_exclusion_idx.get("grid", {})


func _create_ultra_grass_material(params: Dictionary) -> ShaderMaterial:
	var shader := load("res://Courses/Environments/shaders/grass_blades_ultra.gdshader") as Shader
	if shader == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for k in params.keys():
		mat.set_shader_parameter(k, params[k])
	if MobilePerformance.get_effective_wind_speed_mph() <= 0.01:
		mat.set_shader_parameter("wind_strength", 0.0)
		mat.set_shader_parameter("wind_speed", 0.0)
	mat.set_shader_parameter("terrain_min_xz", _terrain_min_xz)
	mat.set_shader_parameter("terrain_size_xz", _terrain_size_xz)
	mat.set_shader_parameter("sun_direction", _find_sun_direction())
	if ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_macro_lut.png"):
		mat.set_shader_parameter("noise_macro_lut", load("res://Courses/Environments/ultra/luts/noise_macro_lut.png"))
	if _splat_tex != null and not _is_driving_range:
		mat.set_shader_parameter("use_splat_mask", true)
		mat.set_shader_parameter("splat_map", _splat_tex)
	if _ultra_rough_tex != null:
		mat.set_shader_parameter("has_ultra_rough_map", true)
		mat.set_shader_parameter("ultra_rough_map", _ultra_rough_tex)
	else:
		mat.set_shader_parameter("has_ultra_rough_map", false)
	if _terrain_ao_tex != null:
		mat.set_shader_parameter("has_terrain_ao_map", true)
		mat.set_shader_parameter("terrain_ao_map", _terrain_ao_tex)
	else:
		mat.set_shader_parameter("has_terrain_ao_map", false)
	return mat


func _build_hero_rough_multimesh() -> void:
	var mat := _create_ultra_grass_material({
		"root_color": Color(0.115, 0.22, 0.075),
		"mid_color": Color(0.19, 0.32, 0.11),
		"tip_color": Color(0.28, 0.41, 0.14),
		"straw_tip_color": Color(0.36, 0.39, 0.16),
		"straw_patch_influence": 0.16,
		"dry_tip_amount": 0.10,
		"backlight_color": Color(0.24, 0.40, 0.16),
		"backlight_strength": 0.46,
		"wind_strength": 0.017,
		"fade_start_distance": 7.5,
		"max_render_distance": 10.5,
		"seed_stalk_probability": 0.0,
		"wildflower_probability": 0.0,
		"mask_allow_fairway": false,
	})
	if mat == null:
		return
	var mesh := create_ultra_tussock_mesh(26, 0.21, 0.044, 0.078, 0.0072, 0.045, 0, 0)
	mesh.surface_set_material(0, mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = HERO_ROUGH_COUNT
	_zero_init_multimesh(mm)

	_hero_mmi = MultiMeshInstance3D.new()
	_hero_mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_hero_mmi.name = "UltraHeroRoughMMI"
	_hero_mmi.top_level = true
	_hero_mmi.multimesh = mm
	_hero_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hero_mmi.extra_cull_margin = 30.0
	add_child(_hero_mmi)


func _build_regular_rough_multimesh() -> void:
	var mat := _create_ultra_grass_material({
		"root_color": Color(0.12, 0.23, 0.08),
		"mid_color": Color(0.19, 0.32, 0.11),
		"tip_color": Color(0.27, 0.40, 0.135),
		"straw_tip_color": Color(0.35, 0.38, 0.155),
		"straw_patch_influence": 0.16,
		"dry_tip_amount": 0.10,
		"backlight_color": Color(0.24, 0.40, 0.16),
		"backlight_strength": 0.46,
		"wind_strength": 0.016,
		"fade_start_distance": 18.0,
		"max_render_distance": 27.0,
		"seed_stalk_probability": 0.0,
		"wildflower_probability": 0.0,
		"mask_allow_fairway": false,
	})
	if mat == null:
		return
	var mesh := create_ultra_tussock_mesh(18, 0.24, 0.042, 0.074, 0.010, 0.038, 0, 0)
	mesh.surface_set_material(0, mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = REG_ROUGH_COUNT
	_zero_init_multimesh(mm)

	_reg_mmi = MultiMeshInstance3D.new()
	_reg_mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_reg_mmi.name = "UltraRegularRoughMMI"
	_reg_mmi.top_level = true
	_reg_mmi.multimesh = mm
	_reg_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reg_mmi.extra_cull_margin = 80.0
	add_child(_reg_mmi)


func _build_medium_rough_multimesh() -> void:
	var mat := _create_ultra_grass_material({
		"root_color": Color(0.11, 0.20, 0.075),
		"mid_color": Color(0.195, 0.30, 0.11),
		"tip_color": Color(0.285, 0.35, 0.14),
		"straw_tip_color": Color(0.39, 0.37, 0.18),
		"straw_patch_influence": 0.48,
		"dry_tip_amount": 0.28,
		"backlight_color": Color(0.26, 0.39, 0.17),
		"backlight_strength": 0.50,
		"wind_strength": 0.024,
		"fade_start_distance": 26.0,
		"max_render_distance": 42.0,
		"seed_stalk_probability": 0.12,
		"wildflower_probability": 0.04,
		"mask_allow_fairway": false,
	})
	if mat == null:
		return
	var mesh := create_ultra_tussock_mesh(34, 0.34, 0.12, 0.24, 0.011, 0.13, 1, 1)
	mesh.surface_set_material(0, mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = MED_ROUGH_COUNT
	_zero_init_multimesh(mm)

	_med_mmi = MultiMeshInstance3D.new()
	_med_mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_med_mmi.name = "UltraMediumRoughMMI"
	_med_mmi.top_level = true
	_med_mmi.multimesh = mm
	_med_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_med_mmi.extra_cull_margin = 100.0
	add_child(_med_mmi)


func _build_deep_fescue_near_multimesh() -> void:
	var mat := _create_ultra_grass_material({
		"root_color": Color(0.09, 0.135, 0.055),
		"mid_color": Color(0.195, 0.25, 0.105),
		"tip_color": Color(0.34, 0.31, 0.15),
		"straw_tip_color": Color(0.46, 0.39, 0.20),
		"panicle_color": Color(0.54, 0.46, 0.26),
		"straw_patch_influence": 0.85,
		"dry_tip_amount": 0.65,
		"backlight_color": Color(0.34, 0.39, 0.19),
		"backlight_strength": 0.58,
		"wind_strength": 0.034,
		"fade_start_distance": 20.0,
		"max_render_distance": 28.5,
		"seed_stalk_probability": 0.36,
		"wildflower_probability": 0.03,
		"mask_allow_fairway": false,
	})
	if mat == null:
		return
	var mesh := create_ultra_tussock_mesh(50, 0.40, 0.28, 0.62, 0.011, 0.28, 2, 1)
	mesh.surface_set_material(0, mat)

	var side := int(NEAR_FESCUE_RADIUS * 2.0 / NEAR_FESCUE_CELL)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = side * side
	_zero_init_multimesh(mm)

	_fescue_near_mmi = MultiMeshInstance3D.new()
	_fescue_near_mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_fescue_near_mmi.name = "UltraDeepFescueNearMMI"
	_fescue_near_mmi.top_level = true
	_fescue_near_mmi.multimesh = mm
	_fescue_near_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fescue_near_mmi.extra_cull_margin = 120.0
	add_child(_fescue_near_mmi)


func _build_deep_fescue_far_multimesh() -> void:
	var mat := _create_ultra_grass_material({
		"root_color": Color(0.095, 0.14, 0.06),
		"mid_color": Color(0.20, 0.255, 0.105),
		"tip_color": Color(0.35, 0.32, 0.15),
		"straw_tip_color": Color(0.47, 0.40, 0.20),
		"panicle_color": Color(0.54, 0.46, 0.26),
		"straw_patch_influence": 0.85,
		"dry_tip_amount": 0.65,
		"backlight_color": Color(0.33, 0.38, 0.19),
		"backlight_strength": 0.54,
		"wind_strength": 0.034,
		"fade_start_distance": 50.0,
		"max_render_distance": 76.0,
		"seed_stalk_probability": 0.28,
		"wildflower_probability": 0.03,
		"mask_allow_fairway": false,
	})
	if mat == null:
		return
	var mesh := create_ultra_tussock_mesh(22, 0.78, 0.29, 0.62, 0.0155, 0.29, 1, 1)
	mesh.surface_set_material(0, mat)

	var side := int(FAR_FESCUE_RADIUS * 2.0 / FAR_FESCUE_CELL)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = side * side
	_zero_init_multimesh(mm)

	_fescue_far_mmi = MultiMeshInstance3D.new()
	_fescue_far_mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_fescue_far_mmi.name = "UltraDeepFescueFarMMI"
	_fescue_far_mmi.top_level = true
	_fescue_far_mmi.multimesh = mm
	_fescue_far_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fescue_far_mmi.extra_cull_margin = 160.0
	add_child(_fescue_far_mmi)


func _build_hole_corridor_fescue_multimesh() -> void:
	var mat := _create_ultra_grass_material({
		"root_color": Color(0.095, 0.14, 0.06),
		"mid_color": Color(0.20, 0.255, 0.105),
		"tip_color": Color(0.35, 0.32, 0.15),
		"straw_tip_color": Color(0.47, 0.40, 0.20),
		"panicle_color": Color(0.54, 0.46, 0.26),
		"straw_patch_influence": 0.85,
		"dry_tip_amount": 0.65,
		"backlight_color": Color(0.33, 0.38, 0.19),
		"backlight_strength": 0.50,
		"wind_strength": 0.032,
		"fade_start_distance": 290.0,
		"max_render_distance": 365.0,
		"seed_stalk_probability": 0.22,
		"wildflower_probability": 0.0,
		"mask_allow_fairway": false,
	})
	if mat == null:
		return
	var mesh := create_ultra_tussock_mesh(12, 0.92, 0.30, 0.64, 0.019, 0.32, 1, 0)
	mesh.surface_set_material(0, mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = CORRIDOR_MAX_INSTANCES
	_zero_init_multimesh(mm)

	_fescue_corridor_mmi = MultiMeshInstance3D.new()
	_fescue_corridor_mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_fescue_corridor_mmi.name = "UltraHoleCorridorFescueMMI"
	_fescue_corridor_mmi.top_level = true
	_fescue_corridor_mmi.multimesh = mm
	_fescue_corridor_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fescue_corridor_mmi.extra_cull_margin = 400.0
	add_child(_fescue_corridor_mmi)


static func _zero_init_multimesh(mm: MultiMesh) -> void:
	if mm == null:
		return
	var stride := 12
	if mm.use_colors:
		stride += 4
	if mm.use_custom_data:
		stride += 4
	var buf := PackedFloat32Array()
	buf.resize(mm.instance_count * stride)
	mm.buffer = buf
	mm.visible_instance_count = 0


func _build_ball_lie_halo() -> void:
	var qm := QuadMesh.new()
	qm.size = Vector2(0.52, 0.52)
	qm.orientation = PlaneMesh.FACE_Y

	var sh := load("res://Courses/Environments/shaders/ultra_ball_halo.gdshader") as Shader
	var sm := ShaderMaterial.new()
	sm.shader = sh
	qm.material = sm

	_ball_halo_mesh = MeshInstance3D.new()
	_ball_halo_mesh.name = "UltraBallLieHalo"
	_ball_halo_mesh.top_level = true
	_ball_halo_mesh.mesh = qm
	_ball_halo_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball_halo_mesh.visible = false
	add_child(_ball_halo_mesh)


func _refresh_anchor(force: bool) -> void:
	if not is_inside_tree() or _is_grass_suppressed():
		return

	var ball := _find_ball()
	if ball != null and _tracked_ball != ball:
		if _tracked_ball != null and is_instance_valid(_tracked_ball) and _tracked_ball.is_connected("rest", _on_ball_rest):
			_tracked_ball.disconnect("rest", _on_ball_rest)
		_tracked_ball = ball
		if ball.has_signal("rest") and not ball.is_connected("rest", _on_ball_rest):
			ball.connect("rest", _on_ball_rest)

	var anchor := _get_active_anchor()
	if not force and anchor.distance_squared_to(_last_anchor_pos) < 2.25:
		_update_ball_halo()
		return
	_last_anchor_pos = anchor

	_update_terrain_tee_and_mow_uniforms(anchor)

	if _ultra_zone_img == null and _terrain_mesh_inst != null:
		CourseDetailEnhancer.ensure_ultra_rough_zones_map(_scene_root, _terrain_mesh_inst)
		if _terrain_mesh_inst.has_meta("ultra_rough_image"):
			_ultra_zone_img = _terrain_mesh_inst.get_meta("ultra_rough_image") as Image

	var max_r := FAR_FESCUE_RADIUS + 4.0
	var anchor_rect := Rect2(anchor.x - max_r, anchor.z - max_r, max_r * 2.0, max_r * 2.0)
	var nearby_bunkers: Array = []
	for b in _bunker_polys:
		if anchor_rect.intersects(b["aabb"]):
			nearby_bunkers.append(b)
	var nearby_water: Array = []
	for w in _water_polys:
		if anchor_rect.intersects(w["aabb"]):
			nearby_water.append(w)
	var nearby_paths: Array = []
	for cp in _cart_path_segments:
		if anchor_rect.intersects(cp["aabb"]):
			nearby_paths.append(cp)

	# Build fast coarse height & slope lattice (2.5m step across 116m x 116m)
	var lat_step := 2.5
	var lat_half := FAR_FESCUE_RADIUS + 3.0
	var lat_n := int(ceil(lat_half * 2.0 / lat_step)) + 2
	var ox := snappedf(anchor.x, 2.0) - lat_half
	var oz := snappedf(anchor.z, 2.0) - lat_half
	var heights := PackedFloat32Array()
	heights.resize(lat_n * lat_n)
	for iz in range(lat_n):
		var wz := oz + float(iz) * lat_step
		for ix in range(lat_n):
			var wx := ox + float(ix) * lat_step
			heights[iz * lat_n + ix] = _sample_ground_y(wx, wz, anchor.y)

	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
	var grid_center := Vector3(snappedf(anchor.x, 2.0), anchor.y, snappedf(anchor.z, 2.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(floor(grid_center.x * 0.5)) * 73856093 ^ int(floor(grid_center.z * 0.5)) * 19349663

	# 1A. Hero Foreground Rough Ring (0 - 9.5m)
	if _hero_mmi != null and _hero_mmi.multimesh != null:
		_hero_mmi.multimesh.visible_instance_count = HERO_ROUGH_COUNT
		_populate_rough_ring(
			_hero_mmi.multimesh, HERO_ROUGH_COUNT, 0.0, HERO_ROUGH_RADIUS, 0.84, 1.20,
			grid_center, rng, ox, oz, lat_step, lat_n, heights,
			nearby_bunkers, nearby_paths, nearby_water, hidden
		)

	# 1B. Regular Rough Mid Ring (8.5 - 26m)
	if _reg_mmi != null and _reg_mmi.multimesh != null:
		_reg_mmi.multimesh.visible_instance_count = REG_ROUGH_COUNT
		_populate_rough_ring(
			_reg_mmi.multimesh, REG_ROUGH_COUNT, REG_ROUGH_INNER_RADIUS, REG_ROUGH_OUTER_RADIUS, 0.85, 1.25,
			grid_center, rng, ox, oz, lat_step, lat_n, heights,
			nearby_bunkers, nearby_paths, nearby_water, hidden
		)

	# 2. Medium-Height Rough + Wildflowers (0 - 42m)
	if _fescue_enabled and _med_mmi != null and _med_mmi.multimesh != null:
		var mm := _med_mmi.multimesh
		mm.visible_instance_count = MED_ROUGH_COUNT
		for i in range(MED_ROUGH_COUNT):
			var r := sqrt(rng.randf()) * 42.0
			var theta := rng.randf_range(0.0, TAU)
			var wx := grid_center.x + cos(theta) * r
			var wz := grid_center.z + sin(theta) * r
			var zones := _sample_ultra_zones(wx, wz)
			# Medium rough belt: active where zones.r > 0.16 and tapering as deep fescue (zones.g) dominates
			if zones.r < 0.16 or zones.g > 0.82 or _is_excluded_turf(wx, wz, true, nearby_bunkers, nearby_paths, nearby_water):
				mm.set_instance_transform(i, hidden)
				continue
			var wy := _bilerp_height(wx, wz, ox, oz, lat_step, lat_n, heights)
			var slope_lean := _sample_downslope_tilt(wx, wz, ox, oz, lat_step, lat_n, heights, 0.28)
			var h_scale := lerpf(0.72, 1.22, clampf(zones.r, 0.0, 1.0)) * rng.randf_range(0.86, 1.18)
			var xz_scale := rng.randf_range(0.88, 1.16)
			var basis := (slope_lean * Basis(Vector3.UP, rng.randf_range(0.0, TAU))).scaled(Vector3(xz_scale, h_scale, xz_scale))
			mm.set_instance_transform(i, Transform3D(basis, Vector3(wx, wy - 0.008, wz)))
			mm.set_instance_custom_data(i, Color(rng.randf_range(0.92, 1.08), rng.randf_range(0.94, 1.06), rng.randf_range(0.88, 1.04), rng.randf_range(0.05, 0.99)))

	# 3. Deep Native Fescue Near Ring (0 - 20.5m, world-locked cell grid)
	if _fescue_enabled and _fescue_near_mmi != null and _fescue_near_mmi.multimesh != null:
		_populate_fescue_grid(
			_fescue_near_mmi.multimesh, anchor, NEAR_FESCUE_RADIUS, 0.0, NEAR_FESCUE_CELL,
			ox, oz, lat_step, lat_n, heights, nearby_bunkers, nearby_paths, nearby_water
		)

	# 4. Deep Native Fescue Far Silhouette Ring (18.5 - 54m, world-locked cell grid)
	if _fescue_enabled and _fescue_far_mmi != null and _fescue_far_mmi.multimesh != null:
		_populate_fescue_grid(
			_fescue_far_mmi.multimesh, anchor, FAR_FESCUE_RADIUS, NEAR_FESCUE_RADIUS - 2.5, FAR_FESCUE_CELL,
			ox, oz, lat_step, lat_n, heights, nearby_bunkers, nearby_paths, nearby_water
		)

	# 5. Static Per-Hole Far-Fescue Corridor (tee/ball -> hole, up to ~350 yds)
	# Built once per hole so long grass is already visible downrange before the ball is hit or lands.
	if _fescue_enabled and _fescue_corridor_mmi != null and _fescue_corridor_mmi.multimesh != null:
		_refresh_hole_corridor_if_needed(anchor)

	_update_ball_halo()


func _populate_rough_ring(
	mm: MultiMesh,
	count: int,
	inner_r: float,
	outer_r: float,
	scale_min: float,
	scale_max: float,
	grid_center: Vector3,
	rng: RandomNumberGenerator,
	ox: float,
	oz: float,
	lat_step: float,
	lat_n: int,
	heights: PackedFloat32Array,
	nearby_bunkers: Array,
	nearby_paths: Array,
	nearby_water: Array,
	hidden: Transform3D
) -> void:
	var inner_r2 := inner_r * inner_r
	var outer_r2 := outer_r * outer_r
	for i in range(count):
		var r := sqrt(lerpf(inner_r2, outer_r2, rng.randf()))
		var theta := rng.randf_range(0.0, TAU)
		var wx := grid_center.x + cos(theta) * r
		var wz := grid_center.z + sin(theta) * r
		var zones := _sample_ultra_zones(wx, wz)
		if (_is_desert_course and zones.r > 0.14) or zones.g > 0.55 or _is_excluded_turf(wx, wz, true, nearby_bunkers, nearby_paths, nearby_water):
			mm.set_instance_transform(i, hidden)
			continue
		var wy := _bilerp_height(wx, wz, ox, oz, lat_step, lat_n, heights)
		var s := rng.randf_range(scale_min, scale_max) * (1.0 - zones.g * 0.35)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s, s))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(wx, wy, wz)))
		mm.set_instance_custom_data(i, Color(rng.randf_range(0.90, 1.06), rng.randf_range(0.94, 1.06), rng.randf_range(0.90, 1.04), rng.randf_range(0.05, 0.99)))


func _populate_fescue_grid(
	mm: MultiMesh,
	anchor: Vector3,
	outer_r: float,
	inner_r: float,
	cell: float,
	ox: float,
	oz: float,
	lat_step: float,
	lat_n: int,
	heights: PackedFloat32Array,
	nearby_bunkers: Array,
	nearby_paths: Array,
	nearby_water: Array
) -> void:
	var side := int(outer_r * 2.0 / cell)
	var half := side / 2
	var cx := int(round(anchor.x / cell))
	var cz := int(round(anchor.z / cell))
	var outer_r2 := outer_r * outer_r
	var inner_r2 := inner_r * inner_r
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
	var total_slots := mm.instance_count
	var idx := 0

	for iz in range(side):
		var gz := cz - half + iz
		for ix in range(side):
			if idx >= total_slots:
				break
			var gx := cx - half + ix
			var wx := (float(gx) + _cell_hash(gx, gz, 1.0)) * cell
			var wz := (float(gz) + _cell_hash(gz, gx, 2.0)) * cell
			var dx := wx - anchor.x
			var dz := wz - anchor.z
			var d2 := dx * dx + dz * dz
			if d2 > outer_r2 or d2 < inner_r2:
				mm.set_instance_transform(idx, hidden)
				idx += 1
				continue

			var zones := _sample_ultra_zones(wx, wz)
			var canopy_shade := zones.b
			var slope_grad := _sample_slope_magnitude(wx, wz, ox, oz, lat_step, lat_n, heights)
			var eff_deep := (zones.g + zones.r * 0.22 + smoothstep(0.18, 0.36, slope_grad) * 0.28 * zones.r) * (1.0 - canopy_shade * 0.55)
			var edge_jit := (_cell_hash(gx, gz, 9.0) - 0.5) * 0.18
			if eff_deep + edge_jit < 0.12 or _is_excluded_turf(wx, wz, true, nearby_bunkers, nearby_paths, nearby_water):
				mm.set_instance_transform(idx, hidden)
				idx += 1
				continue

			var wy := _bilerp_height(wx, wz, ox, oz, lat_step, lat_n, heights)
			var slope_lean := _sample_downslope_tilt(wx, wz, ox, oz, lat_step, lat_n, heights, 0.36)
			var stature := clampf((eff_deep - 0.08) / 0.62, 0.48, 1.18) * (0.86 + _cell_hash(gx, gz, 3.0) * 0.32)
			var xz_s := 0.90 + _cell_hash(gx, gz, 4.0) * 0.28
			var rot_y := _cell_hash(gx, gz, 5.0) * TAU
			var basis := (slope_lean * Basis(Vector3.UP, rot_y)).scaled(Vector3(xz_s, stature, xz_s))
			mm.set_instance_transform(idx, Transform3D(basis, Vector3(wx, wy - 0.015, wz)))
			mm.set_instance_custom_data(idx, Color(
				0.92 + _cell_hash(gx, gz, 6.0) * 0.16,
				0.93 + _cell_hash(gx, gz, 7.0) * 0.14,
				0.90 + _cell_hash(gx, gz, 8.0) * 0.14,
				0.05 + _cell_hash(gx, gz, 10.0) * 0.94
			))
			idx += 1

	mm.visible_instance_count = idx
	while idx < total_slots:
		mm.set_instance_transform(idx, hidden)
		idx += 1


func _get_hole_corridor_endpoints(anchor: Vector3) -> Dictionary:
	var start_pos := anchor
	var has_hole := false
	var hole_pos := anchor
	if _scene_root != null:
		if "hole_position" in _scene_root:
			var hp = _scene_root.get("hole_position")
			if hp is Vector3:
				hole_pos = hp
				has_hole = true
		if "_hole_start_position" in _scene_root:
			var tp = _scene_root.get("_hole_start_position")
			if tp is Vector3 and anchor.distance_to(tp) < 35.0:
				start_pos = tp
	return {
		"has_hole": has_hole,
		"start": start_pos,
		"hole": hole_pos,
	}


func _needs_corridor_rebuild(anchor: Vector3, hole_pos: Vector3) -> bool:
	if not _corridor_built:
		return true
	if hole_pos.distance_squared_to(_corridor_hole_key) > 4.0:
		return true
	var rel := Vector2(anchor.x, anchor.z) - _corridor_origin
	var along := rel.dot(_corridor_fwd)
	var right := Vector2(-_corridor_fwd.y, _corridor_fwd.x)
	var lateral := absf(rel.dot(right))
	if along < -(CORRIDOR_BACK_MARGIN - 8.0) or along > (_corridor_len - 80.0):
		return true
	if lateral > (CORRIDOR_HALF_WIDTH - 22.0):
		return true
	return false


func _refresh_hole_corridor_if_needed(anchor: Vector3) -> void:
	if _fescue_corridor_mmi == null or _fescue_corridor_mmi.multimesh == null:
		return
	var ep := _get_hole_corridor_endpoints(anchor)
	if not bool(ep["has_hole"]):
		_fescue_corridor_mmi.multimesh.visible_instance_count = 0
		return
	var start_pos: Vector3 = ep["start"]
	var hole_pos: Vector3 = ep["hole"]
	if not _needs_corridor_rebuild(anchor, hole_pos):
		return

	var delta2d := Vector2(hole_pos.x - start_pos.x, hole_pos.z - start_pos.z)
	var dist_to_hole := delta2d.length()
	if dist_to_hole < 1.0:
		return

	var fwd := delta2d / dist_to_hole
	var right := Vector2(-fwd.y, fwd.x)
	var fwd_len := clampf(dist_to_hole + 50.0, CORRIDOR_MIN_LENGTH, CORRIDOR_MAX_LENGTH)
	var origin2d := Vector2(start_pos.x, start_pos.z)

	_corridor_origin = origin2d
	_corridor_fwd = fwd
	_corridor_len = fwd_len
	_corridor_hole_key = hole_pos
	_corridor_built = true

	# Compute world-space AABB of the oriented corridor to pre-filter hazard polygons once
	var c0 := origin2d - fwd * CORRIDOR_BACK_MARGIN - right * CORRIDOR_HALF_WIDTH
	var c1 := origin2d - fwd * CORRIDOR_BACK_MARGIN + right * CORRIDOR_HALF_WIDTH
	var c2 := origin2d + fwd * fwd_len - right * CORRIDOR_HALF_WIDTH
	var c3 := origin2d + fwd * fwd_len + right * CORRIDOR_HALF_WIDTH
	var min_x := minf(minf(c0.x, c1.x), minf(c2.x, c3.x)) - 4.0
	var max_x := maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x)) + 4.0
	var min_z := minf(minf(c0.y, c1.y), minf(c2.y, c3.y)) - 4.0
	var max_z := maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y)) + 4.0
	var corr_rect := Rect2(min_x, min_z, max_x - min_x, max_z - min_z)

	var corr_bunkers: Array = []
	for b in _bunker_polys:
		if corr_rect.intersects(b["aabb"]):
			corr_bunkers.append(b)
	var corr_water: Array = []
	for w in _water_polys:
		if corr_rect.intersects(w["aabb"]):
			corr_water.append(w)
	var corr_paths: Array = []
	for cp in _cart_path_segments:
		if corr_rect.intersects(cp["aabb"]):
			corr_paths.append(cp)

	var mm := _fescue_corridor_mmi.multimesh
	var total_slots := mm.instance_count
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
	var idx := 0

	var u_steps := int((fwd_len + CORRIDOR_BACK_MARGIN) / CORRIDOR_CELL)
	var v_steps := int((CORRIDOR_HALF_WIDTH * 2.0) / CORRIDOR_CELL)

	for iu in range(u_steps):
		if idx >= total_slots:
			break
		var u_base := -CORRIDOR_BACK_MARGIN + float(iu) * CORRIDOR_CELL
		for iv in range(v_steps):
			if idx >= total_slots:
				break
			var v_base := -CORRIDOR_HALF_WIDTH + float(iv) * CORRIDOR_CELL
			var base_pt := origin2d + fwd * u_base + right * v_base
			var gx := int(floor(base_pt.x / CORRIDOR_CELL))
			var gz := int(floor(base_pt.y / CORRIDOR_CELL))
			var jx := (_cell_hash(gx, gz, 1.0) - 0.5) * CORRIDOR_CELL * 0.85
			var jz := (_cell_hash(gz, gx, 2.0) - 0.5) * CORRIDOR_CELL * 0.85
			var wx := base_pt.x + jx
			var wz := base_pt.y + jz

			var zones := _sample_ultra_zones(wx, wz)
			var canopy_shade := zones.b
			var eff_deep := (zones.g + zones.r * 0.24) * (1.0 - canopy_shade * 0.55)
			var edge_jit := (_cell_hash(gx, gz, 9.0) - 0.5) * 0.16
			if eff_deep + edge_jit < 0.13 or _is_excluded_turf(wx, wz, true, corr_bunkers, corr_paths, corr_water):
				continue

			var wy := _sample_ground_y(wx, wz, anchor.y)
			var stature := clampf((eff_deep - 0.08) / 0.62, 0.52, 1.18) * (0.86 + _cell_hash(gx, gz, 3.0) * 0.30)
			var xz_s := 0.95 + _cell_hash(gx, gz, 4.0) * 0.30
			var rot_y := _cell_hash(gx, gz, 5.0) * TAU
			var basis := Basis(Vector3.UP, rot_y).scaled(Vector3(xz_s, stature, xz_s))
			mm.set_instance_transform(idx, Transform3D(basis, Vector3(wx, wy - 0.02, wz)))
			mm.set_instance_custom_data(idx, Color(
				0.92 + _cell_hash(gx, gz, 6.0) * 0.16,
				0.93 + _cell_hash(gx, gz, 7.0) * 0.14,
				0.90 + _cell_hash(gx, gz, 8.0) * 0.14,
				0.05 + _cell_hash(gx, gz, 10.0) * 0.94
			))
			idx += 1

	mm.visible_instance_count = idx
	while idx < total_slots:
		mm.set_instance_transform(idx, hidden)
		idx += 1


func _update_ball_halo() -> void:
	if _ball_halo_mesh == null or not _fescue_enabled:
		return
	var ball := _find_ball()
	if ball == null or _is_ball_moving():
		_ball_halo_mesh.visible = false
		return
	var bp := ball.global_position
	if _is_excluded_turf(bp.x, bp.z, true, null, null, null):
		_ball_halo_mesh.visible = false
		return
	var zones := _sample_ultra_zones(bp.x, bp.z)
	if zones.g >= 0.24 or zones.r >= 0.42:
		var gy := _sample_ground_y(bp.x, bp.z, bp.y)
		_ball_halo_mesh.global_position = Vector3(bp.x, maxf(gy, bp.y - 0.02) + 0.04, bp.z)
		_ball_halo_mesh.visible = true
	else:
		_ball_halo_mesh.visible = false


func _sample_ultra_zones(wx: float, wz: float) -> Color:
	if _ultra_zone_img != null and _terrain_size_xz.x > 1.0 and _terrain_size_xz.y > 1.0:
		var px := clampi(int((wx - _terrain_min_xz.x) / _terrain_size_xz.x * float(_ultra_zone_img.get_width() - 1)), 0, _ultra_zone_img.get_width() - 1)
		var pz := clampi(int((wz - _terrain_min_xz.y) / _terrain_size_xz.y * float(_ultra_zone_img.get_height() - 1)), 0, _ultra_zone_img.get_height() - 1)
		return _ultra_zone_img.get_pixel(px, pz)
	return Color(0.0, 0.0, 0.0, 1.0)


func _is_excluded_turf(wx: float, wz: float, exclude_fairway: bool, nearby_bunkers, nearby_paths, nearby_water) -> bool:
	if _is_on_cart_path(wx, wz, nearby_paths):
		return true
	if _splat_img != null and _terrain_size_xz.x > 1.0 and _terrain_size_xz.y > 1.0:
		var px := clampi(int((wx - _terrain_min_xz.x) / _terrain_size_xz.x * float(_splat_img.get_width() - 1)), 0, _splat_img.get_width() - 1)
		var pz := clampi(int((wz - _terrain_min_xz.y) / _terrain_size_xz.y * float(_splat_img.get_height() - 1)), 0, _splat_img.get_height() - 1)
		var c := _splat_img.get_pixel(px, pz)
		if c.b > 0.44 or c.r > 0.46 or (exclude_fairway and c.g > 0.72):
			return true
	var pt := Vector2(wx, wz)
	var b_list: Array = nearby_bunkers if nearby_bunkers != null else _bunker_polys
	for b in b_list:
		var aabb: Rect2 = b["aabb"]
		if aabb.has_point(pt) and Geometry2D.is_point_in_polygon(pt, b["poly"]):
			return true
	var w_list: Array = nearby_water if nearby_water != null else _water_polys
	for w in w_list:
		var aabb: Rect2 = w["aabb"]
		if pt.x >= aabb.position.x - 0.3 and pt.x <= aabb.end.x + 0.3 and pt.y >= aabb.position.y - 0.3 and pt.y <= aabb.end.y + 0.3:
			if Geometry2D.is_point_in_polygon(pt, w["poly"]):
				return true
	return false


func _is_on_cart_path(wx: float, wz: float, _nearby_segments = null) -> bool:
	if _uce_script != null and not _path_exclusion_idx.is_empty():
		return _uce_script.is_point_on_path_or_road(wx, wz, _path_exclusion_idx)
	return false


static func _bilerp_height(wx: float, wz: float, ox: float, oz: float, step: float, n: int, heights: PackedFloat32Array) -> float:
	var fx := clampf((wx - ox) / step, 0.0, float(n - 2))
	var fz := clampf((wz - oz) / step, 0.0, float(n - 2))
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	return lerpf(
		lerpf(heights[iz * n + ix], heights[iz * n + ix + 1], tx),
		lerpf(heights[(iz + 1) * n + ix], heights[(iz + 1) * n + ix + 1], tx),
		tz
	)


static func _sample_slope_magnitude(wx: float, wz: float, ox: float, oz: float, step: float, n: int, heights: PackedFloat32Array) -> float:
	var h_l := _bilerp_height(wx - 1.2, wz, ox, oz, step, n, heights)
	var h_r := _bilerp_height(wx + 1.2, wz, ox, oz, step, n, heights)
	var h_d := _bilerp_height(wx, wz - 1.2, ox, oz, step, n, heights)
	var h_u := _bilerp_height(wx, wz + 1.2, ox, oz, step, n, heights)
	var gx := (h_r - h_l) / 2.4
	var gz := (h_u - h_d) / 2.4
	return sqrt(gx * gx + gz * gz)


static func _sample_downslope_tilt(wx: float, wz: float, ox: float, oz: float, step: float, n: int, heights: PackedFloat32Array, strength: float) -> Basis:
	var h_l := _bilerp_height(wx - 1.2, wz, ox, oz, step, n, heights)
	var h_r := _bilerp_height(wx + 1.2, wz, ox, oz, step, n, heights)
	var h_d := _bilerp_height(wx, wz - 1.2, ox, oz, step, n, heights)
	var h_u := _bilerp_height(wx, wz + 1.2, ox, oz, step, n, heights)
	var down_x := -(h_r - h_l) / 2.4
	var down_z := -(h_u - h_d) / 2.4
	var mag := sqrt(down_x * down_x + down_z * down_z)
	if mag < 0.04:
		return Basis.IDENTITY
	var tilt_angle := clampf(mag * strength, 0.0, 0.28)
	var axis := Vector3(-down_z, 0.0, down_x).normalized()
	return Basis(axis, tilt_angle)


func _sample_ground_y(wx: float, wz: float, fallback_y: float) -> float:
	if _height_info.is_empty() and _scene_root != null:
		if _scene_root.has_meta("terrain_height_lookup"):
			_height_info = _scene_root.get_meta("terrain_height_lookup")
		if _height_info.is_empty():
			if _uce_script != null and _uce_script.has_method("get_cached_terrain_height_lookup"):
				_height_info = _uce_script.get_cached_terrain_height_lookup(_scene_root)
			else:
				_height_info = CourseDetailEnhancer._build_terrain_height_lookup(_scene_root)
	if not _height_info.is_empty():
		return CourseDetailEnhancer._sample_height(wx, wz, _height_info, fallback_y)
	if _scene_root != null and _scene_root.has_method("get_height"):
		return _scene_root.get_height(wx, wz)
	return fallback_y


func _find_ball() -> Node3D:
	if _scene_root != null:
		if _cached_player == null or not is_instance_valid(_cached_player):
			_cached_player = _scene_root.find_child("Player", true, false)
		if _cached_player != null:
			var b = _cached_player.get("ball")
			if b is Node3D and is_instance_valid(b):
				return b as Node3D
	if is_inside_tree():
		for b in get_tree().get_nodes_in_group("golf_ball"):
			if b is Node3D and is_instance_valid(b):
				return b as Node3D
		var cp = get_tree().root.find_child("CoursePlay", true, false)
		if cp != null and cp.get("active_ball") is Node3D and is_instance_valid(cp.get("active_ball")):
			return cp.get("active_ball") as Node3D
	return null


func _find_sun_direction() -> Vector3:
	if _scene_root == null:
		return Vector3(-0.45, -0.75, -0.45).normalized()
	var sun_node: DirectionalLight3D = _scene_root.find_child("SunLight", true, false) as DirectionalLight3D
	if sun_node == null:
		for node in _scene_root.find_children("*", "DirectionalLight3D", true, false):
			sun_node = node as DirectionalLight3D
			if sun_node != null:
				break
	if sun_node != null:
		if sun_node.is_inside_tree():
			return -sun_node.global_transform.basis.z.normalized()
		return -sun_node.transform.basis.z.normalized()
	return Vector3(-0.45, -0.75, -0.45).normalized()


func _sync_grass_sun_direction() -> void:
	var sun_dir := _find_sun_direction()
	for mmi: MultiMeshInstance3D in [_hero_mmi, _reg_mmi, _med_mmi, _fescue_near_mmi, _fescue_far_mmi, _fescue_corridor_mmi]:
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var mesh: Mesh = mmi.multimesh.mesh
		if mesh.get_surface_count() > 0:
			var sm := mesh.surface_get_material(0) as ShaderMaterial
			if sm != null:
				sm.set_shader_parameter("sun_direction", sun_dir)


func _update_terrain_tee_and_mow_uniforms(anchor: Vector3) -> void:
	_sync_grass_sun_direction()
	if _terrain_mesh_inst == null:
		return
	var mat: Material = _terrain_mesh_inst.material_override
	if mat == null and _terrain_mesh_inst.mesh != null and _terrain_mesh_inst.mesh.get_surface_count() > 0:
		mat = _terrain_mesh_inst.mesh.surface_get_material(0)
	if not (mat is ShaderMaterial):
		return
	var sm := mat as ShaderMaterial
	if "_hole_start_position" in _scene_root:
		var tee_pos: Vector3 = _scene_root.get("_hole_start_position")
		sm.set_shader_parameter("active_tee_pos", tee_pos)
		if "hole_position" in _scene_root:
			var pin_pos: Vector3 = _scene_root.get("hole_position")
			var dir2d := Vector2(pin_pos.x - tee_pos.x, pin_pos.z - tee_pos.z)
			if dir2d.length_squared() > 1.0:
				sm.set_shader_parameter("hole_mow_direction", dir2d.normalized())
	else:
		sm.set_shader_parameter("active_tee_pos", anchor)


static func _cell_hash(a: int, b: int, salt: float) -> float:
	return fposmod(sin(float(a) * 12.9898 + float(b) * 78.233 + salt) * 43758.5453, 1.0)


## Builds a slender, curved 3D fescue/rough tussock mesh with optional wispy tall seed stalks
## (panicle plumes) and 5-petal alpine wildflower clusters encoded in vertex COLOR.r:
##   - COLOR.r = 0.0   : 3-segment curved narrow grass ribbon tapering to needle tip
##   - COLOR.r = 0.40  : Tall slender seed stalk culm
##   - COLOR.r = 0.70  : Feathery wheat/amber seed panicle head
##   - COLOR.r = 0.92  : Alpine wildflower stem (COLOR.b = 0.2) & star blossom head (COLOR.b = 0.8)
static func create_ultra_tussock_mesh(
	blade_count: int,
	radius: float,
	min_h: float,
	max_h: float,
	blade_width: float,
	outward_lean: float,
	seed_stalk_candidates: int = 2,
	wildflower_candidates: int = 1
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261201 + blade_count * 131 + seed_stalk_candidates * 17

	# 1. Irregular clumped sub-tuft centers inside the tussock so grass grows in organic bunches
	var sub_centers: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(radius * 0.42, 0.0, radius * 0.18),
		Vector3(-radius * 0.36, 0.0, radius * 0.32),
		Vector3(radius * 0.12, 0.0, -radius * 0.40),
	]

	for i in range(blade_count):
		var sc: Vector3 = sub_centers[i % sub_centers.size()]
		var angle := float(i) * (TAU / float(maxi(blade_count, 1))) + rng.randf_range(-0.38, 0.38)
		var jitter_r := sqrt(rng.randf()) * (radius * 0.68)
		var base := sc + Vector3(cos(angle) * jitter_r, -0.02, sin(angle) * jitter_r)

		# 3-Tier Interlocking Tussock Stature:
		#   - 38% Basal spreading sod cushion (wide arch concealing ground triangles + dark crevices)
		#   - 38% Sweeping mid-canopy curved fescue blades
		#   - 24% Tall graceful golden-tipped crown ribbons
		var tier_frac := float(i) / float(maxi(blade_count, 1))
		var h: float
		var lean: float
		var w: float
		var tip_droop := 1.0
		if tier_frac < 0.38:
			h = lerpf(min_h * 0.45, min_h * 0.85, rng.randf())
			lean = outward_lean * rng.randf_range(1.15, 1.85)
			w = blade_width * rng.randf_range(1.12, 1.38)
			tip_droop = 0.62
		elif tier_frac < 0.76:
			h = lerpf(min_h * 0.85, lerpf(min_h, max_h, 0.68), rng.randf())
			lean = outward_lean * rng.randf_range(0.85, 1.45)
			w = blade_width * rng.randf_range(0.95, 1.20)
			tip_droop = 0.88
		else:
			h = lerpf(lerpf(min_h, max_h, 0.62), max_h, rng.randf())
			lean = outward_lean * rng.randf_range(0.75, 1.30)
			w = blade_width * rng.randf_range(0.80, 1.04)
			tip_droop = 0.96

		var yaw := angle + rng.randf_range(-0.65, 0.65)
		var fwd := Vector3(cos(yaw), 0.0, sin(yaw))
		var right := Vector3(-fwd.z, 0.0, fwd.x) * (w * 0.5)

		# Fast 2-segment curved blade (3 triangles = 40% fewer vertices than 3-segment, identical smooth arch!)
		var p0 := base
		var p1 := base + Vector3(0.0, h * 0.58, 0.0) + fwd * (lean * 0.44)
		var p2 := base + Vector3(0.0, h * tip_droop, 0.0) + fwd * lean

		var vcol := Color(0.0, tier_frac, rng.randf(), 1.0)
		var n0 := (Vector3.UP * 0.80 - fwd * 0.22).normalized()
		_add_quad_seg(st, p0, p1, right, right * 0.68, 1.0, 0.45, n0, Vector3.UP, vcol)

		st.set_color(vcol); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.16, 0.45)); st.add_vertex(p1 - right * 0.68)
		st.set_color(vcol); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.84, 0.45)); st.add_vertex(p1 + right * 0.68)
		st.set_color(vcol); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.50, 0.0));  st.add_vertex(p2)

	# 2. Delicate Wispy Tall Seed Stalks & Thin Panicles (5-8mm wide, warm golden-tan)
	for s_idx in range(seed_stalk_candidates):
		var s_ang := float(s_idx) * (TAU / float(maxi(seed_stalk_candidates, 1))) + rng.randf_range(0.15, 0.85)
		var s_dist := rng.randf_range(0.03, radius * 0.55)
		var s_base := Vector3(cos(s_ang) * s_dist, -0.02, sin(s_ang) * s_dist)
		var s_fwd := Vector3(cos(s_ang), 0.0, sin(s_ang))
		var s_right := Vector3(-s_fwd.z, 0.0, s_fwd.x)
		var stalk_h := max_h * rng.randf_range(1.18, 1.35)
		var stalk_lean := outward_lean * rng.randf_range(0.85, 1.35)
		var sid := float(s_idx + 1) / float(seed_stalk_candidates + 1)

		var sp0 := s_base
		var sp1 := s_base + Vector3(0.0, stalk_h * 0.72, 0.0) + s_fwd * (stalk_lean * 0.62)
		var sp2 := s_base + Vector3(0.0, stalk_h, 0.0) + s_fwd * stalk_lean

		var culm_col := Color(0.40, sid, rng.randf(), 1.0)
		var cw := 0.0025
		_add_quad_seg(st, sp0, sp1, s_right * cw, s_right * (cw * 0.75), 1.0, 0.28, Vector3.UP, Vector3.UP, culm_col)

		# Delicate narrow 5mm feathery panicle head (never wide white feathers!)
		var pw := 0.0055
		var pr := s_right * pw
		var c_bot := Color(0.70, sid, 0.05, 1.0)
		var c_top := Color(0.70, sid, 0.95, 1.0)
		st.set_color(c_bot); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.28)); st.add_vertex(sp1 - pr)
		st.set_color(c_bot); st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 0.28)); st.add_vertex(sp1 + pr)
		st.set_color(c_top); st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 0.0));  st.add_vertex(sp2 + pr * 0.45)

		st.set_color(c_bot); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.28)); st.add_vertex(sp1 - pr)
		st.set_color(c_top); st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 0.0));  st.add_vertex(sp2 + pr * 0.45)
		st.set_color(c_top); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.0));  st.add_vertex(sp2 - pr * 0.45)

	# 3. Alpine Wildflower Stem + Blossom Clusters (buttercup yellow / alpine white in shader)
	for f_idx in range(wildflower_candidates):
		var f_ang := rng.randf_range(0.0, TAU)
		var f_dist := rng.randf_range(0.04, radius * 0.70)
		var f_base := Vector3(cos(f_ang) * f_dist, -0.015, sin(f_ang) * f_dist)
		var fid := float(f_idx + 1) / float(wildflower_candidates + 1)
		var fh := lerpf(min_h, max_h, 0.78) * rng.randf_range(0.88, 1.12)

		# Small cluster of 3 blossoms per wildflower plant
		for sub_b in range(3):
			var ba := f_ang + float(sub_b) * 2.1
			var boff := Vector3(cos(ba) * 0.032, fh * rng.randf_range(0.88, 1.06), sin(ba) * 0.032)
			var head_pos := f_base + boff
			var stem_col := Color(0.92, fid, 0.20, 1.0)
			var sr := Vector3(-sin(ba), 0.0, cos(ba)) * 0.0035
			_add_quad_seg(st, f_base, head_pos, sr, sr * 0.8, 1.0, 0.15, Vector3.UP, Vector3.UP, stem_col)

			# Slightly tilted upward blossom face (2.8 - 3.8cm across)
			var b_rad := rng.randf_range(0.015, 0.021)
			var bx := Vector3(cos(ba), 0.12, sin(ba)).normalized() * b_rad
			var bz := Vector3(-sin(ba), 0.10, cos(ba)).normalized() * b_rad
			var pet_col := Color(0.92, fid, 0.85, 1.0)
			st.set_color(pet_col); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(head_pos - bx - bz)
			st.set_color(pet_col); st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(head_pos + bx - bz)
			st.set_color(pet_col); st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(head_pos + bx + bz)

			st.set_color(pet_col); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(head_pos - bx - bz)
			st.set_color(pet_col); st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(head_pos + bx + bz)
			st.set_color(pet_col); st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(head_pos - bx + bz)

	return st.commit()


static func _add_quad_seg(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	r_a: Vector3,
	r_b: Vector3,
	uv_ya: float,
	uv_yb: float,
	n_a: Vector3,
	n_b: Vector3,
	col: Color
) -> void:
	st.set_color(col); st.set_normal(n_a); st.set_uv(Vector2(0.0, uv_ya)); st.add_vertex(a - r_a)
	st.set_color(col); st.set_normal(n_a); st.set_uv(Vector2(1.0, uv_ya)); st.add_vertex(a + r_a)
	st.set_color(col); st.set_normal(n_b); st.set_uv(Vector2(0.88, uv_yb)); st.add_vertex(b + r_b)

	st.set_color(col); st.set_normal(n_a); st.set_uv(Vector2(0.0, uv_ya)); st.add_vertex(a - r_a)
	st.set_color(col); st.set_normal(n_b); st.set_uv(Vector2(0.88, uv_yb)); st.add_vertex(b + r_b)
	st.set_color(col); st.set_normal(n_b); st.set_uv(Vector2(0.12, uv_yb)); st.add_vertex(b - r_b)
