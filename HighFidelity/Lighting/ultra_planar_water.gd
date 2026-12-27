extends Node
class_name UltraPlanarWater

## UltraPlanarWater (Phase 4.4)
## Half-resolution Planar Reflection SubViewport Camera replacing the slow 48-step SSR loop
## in water_ultra.gdshader. Uses a positive-determinant mirrored Camera3D + exact refl_view_proj
## matrix + world-Y planar clip uniform (ultra_planar_clip_active / ultra_water_clip_y /
## ultra_refl_cam_pos) so underwater terrain never occludes the reflection of tall overhanging trees,
## clubhouses, bridges, clouds, and distant hills.

const NODE_NAME := "UltraPlanarWater"
const WATER_RENDER_LAYER_BIT := 1 << 19  # Layer 20: excluded from reflection camera to avoid recursion
const TURF_RENDER_LAYER_BIT := 1 << 18   # Layer 19: skip microscopic GPU turf blades inside half-res lake reflections
const REFLECTION_EXCLUDE_LAYER_BIT := 1 << 17  # Layer 18: exclude fine scatter & distant regional impostors from planar reflection
const MAX_REFL_WIDTH := 960
const MAX_REFL_HEIGHT := 540
const MAX_REFLECTION_DIST_M := 1600.0
const FAST_MOTION_POS_DELTA := 0.14
const FAST_MOTION_FWD_DELTA := 0.014

var _course_root: Node = null
var _water_meshes: Array[MeshInstance3D] = []
var _water_mats: Array[ShaderMaterial] = []
var _orig_layers: Dictionary = {}
var _water_surface_y_cache: Dictionary = {}
var _refl_vp: SubViewport = null
var _refl_cam: Camera3D = null
var _refl_env: Environment = null
var _refl_env_src_id: int = 0
var _refl_compositor: Compositor = null
var _active_water_y: float = 0.0
var _is_rendering_reflection: bool = false
var _reflection_enabled: bool = true
var _cadence_multiplier: int = 1
var _frame_counter: int = 0
var _last_refl_cam_pos: Vector3 = Vector3(99999.0, 99999.0, 99999.0)
var _last_refl_cam_fwd: Vector3 = Vector3(0.0, 0.0, -1.0)


func setup(course_root: Node) -> void:
	_course_root = course_root
	_reflection_enabled = is_planar_water_requested()
	_collect_water_nodes(course_root)
	if _water_meshes.is_empty():
		set_process(false)
		return
	_ensure_reflection_viewport()
	set_process(true)
	_update_reflection(true)


static func is_planar_water_requested() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if rs.settings.has("ultra_planar_water_enabled"):
				return bool(rs.settings["ultra_planar_water_enabled"].value)
	return true


static func mark_reflection_excluded(root_node: Node, excluded: bool) -> void:
	if root_node == null or not is_instance_valid(root_node):
		return
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is VisualInstance3D:
			var vi := cur as VisualInstance3D
			if excluded:
				if not vi.has_meta("phase7_orig_layers"):
					vi.set_meta("phase7_orig_layers", vi.layers)
				vi.layers = REFLECTION_EXCLUDE_LAYER_BIT
			elif vi.has_meta("phase7_orig_layers"):
				vi.layers = int(vi.get_meta("phase7_orig_layers"))
				vi.remove_meta("phase7_orig_layers")
		for ch in cur.get_children():
			stack.append(ch)


func set_reflection_enabled(enabled: bool) -> void:
	if _reflection_enabled == enabled:
		return
	_reflection_enabled = enabled
	if _refl_vp != null and is_instance_valid(_refl_vp):
		_update_reflection(true)


func set_cadence_multiplier(mult: int) -> void:
	_cadence_multiplier = clampi(mult, 1, 6)


func refresh_water_nodes(course_root: Node) -> void:
	_course_root = course_root
	_collect_water_nodes(course_root)
	if not _water_meshes.is_empty():
		_ensure_reflection_viewport()
		set_process(true)
		_update_reflection()
	else:
		set_process(false)
		UltraLightingGlobals.set_planar_clip_state(false, 0.0, Vector3(0.0, -10000.0, 0.0))


func teardown() -> void:
	set_process(false)
	UltraLightingGlobals.set_planar_clip_state(false, 0.0, Vector3(0.0, -10000.0, 0.0))
	for sm in _water_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("has_planar_reflection", false)
	for mi in _water_meshes:
		if is_instance_valid(mi):
			var mid := mi.get_instance_id()
			if _orig_layers.has(mid):
				mi.layers = int(_orig_layers[mid])
	_orig_layers.clear()
	_water_meshes.clear()
	_water_mats.clear()
	if _refl_vp != null and is_instance_valid(_refl_vp):
		_refl_vp.queue_free()
		_refl_vp = null
		_refl_cam = null
	_refl_env = null
	_refl_compositor = null
	_refl_env_src_id = 0


func get_reflection_camera() -> Camera3D:
	return _refl_cam


func get_reflection_viewport() -> SubViewport:
	return _refl_vp


func is_active() -> bool:
	return _is_rendering_reflection


func get_active_water_y() -> float:
	return _active_water_y


func _collect_water_nodes(course_root: Node) -> void:
	_water_meshes.clear()
	_water_mats.clear()
	if course_root == null:
		return
	for child in course_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var lname := mi.name.to_lower()
		var is_water_meta := bool(mi.get_meta("is_water", false))
		var surf_mat := mi.mesh.surface_get_material(0)
		var eff_mat := mi.material_override if mi.material_override != null else surf_mat
		var has_water_shader := false
		if eff_mat is ShaderMaterial and (eff_mat as ShaderMaterial).shader != null:
			var spath := (eff_mat as ShaderMaterial).shader.resource_path.to_lower()
			has_water_shader = spath.contains("water")
		# Never capture structural props like WaterBridgesAndBulkheads unless they carry water meta or a water shader
		if is_water_meta or (lname.begins_with("water") and (has_water_shader or lname == "water" or lname == "water_ultrarecovered")):
			var mid := mi.get_instance_id()
			if not _orig_layers.has(mid):
				_orig_layers[mid] = mi.layers
			# Place water solely on Layer 20 so reflection camera skips it (main camera sees all 20 layers!)
			mi.layers = WATER_RENDER_LAYER_BIT
			_water_meshes.append(mi)
			if eff_mat is ShaderMaterial:
				_water_mats.append(eff_mat as ShaderMaterial)


func _ensure_reflection_viewport() -> void:
	if _refl_vp != null and is_instance_valid(_refl_vp):
		return
	var main_vp := get_viewport()
	if main_vp == null:
		return

	_refl_vp = SubViewport.new()
	_refl_vp.name = "PlanarReflectionViewport"
	_refl_vp.own_world_3d = false
	_refl_vp.world_3d = main_vp.world_3d
	_refl_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_refl_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_refl_vp.transparent_bg = false
	_refl_vp.use_taa = false
	_refl_vp.msaa_3d = Viewport.MSAA_DISABLED
	_refl_vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	_refl_vp.scaling_3d_scale = 1.0
	_refl_vp.mesh_lod_threshold = 1.0
	_refl_vp.positional_shadow_atlas_size = 0
	_refl_vp.gui_disable_input = true
	_refl_vp.audio_listener_enable_2d = false
	_refl_vp.audio_listener_enable_3d = false
	_refl_vp.size = _compute_half_res(main_vp)
	add_child(_refl_vp)

	_refl_compositor = Compositor.new()
	_refl_cam = Camera3D.new()
	_refl_cam.name = "PlanarReflectionCamera"
	# Render terrain/fairway contours, clubhouses/bridges, hero trees & sky while excluding water, GPU turf & fine scatter
	_refl_cam.cull_mask = 0xFFFFF & (~WATER_RENDER_LAYER_BIT) & (~TURF_RENDER_LAYER_BIT) & (~REFLECTION_EXCLUDE_LAYER_BIT)
	_refl_cam.compositor = _refl_compositor
	_refl_cam.current = true
	_refl_vp.add_child(_refl_cam)


static func _compute_half_res(main_vp: Viewport) -> Vector2i:
	var vis := main_vp.get_visible_rect().size
	var w := clampi(int(vis.x * 0.5), 256, MAX_REFL_WIDTH)
	var h := clampi(int(vis.y * 0.5), 144, MAX_REFL_HEIGHT)
	return Vector2i(w, h)


static func compute_mirrored_camera_transform(main_xf: Transform3D, water_y: float) -> Transform3D:
	# Exact right-handed reflection across horizontal plane y = water_y with POSITIVE determinant (+1),
	# preventing reversed backface culling in Vulkan while preserving exact ray projection!
	var pos := main_xf.origin
	var refl_pos := Vector3(pos.x, 2.0 * water_y - pos.y, pos.z)
	var fwd := -main_xf.basis.z
	var refl_fwd := Vector3(fwd.x, -fwd.y, fwd.z)
	if refl_fwd.length_squared() < 1e-6:
		refl_fwd = Vector3(0.0, 0.0, -1.0)
	else:
		refl_fwd = refl_fwd.normalized()
	var up_hint := Vector3.UP if absf(refl_fwd.y) < 0.98 else Vector3.BACK
	var refl_basis := Basis.looking_at(refl_fwd, up_hint)
	return Transform3D(refl_basis, refl_pos)


func _sync_reflection_environment(main_vp: Viewport) -> void:
	if _refl_cam == null or _course_root == null:
		return
	var src_env: Environment = null
	var we := _course_root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if we == null:
		we = _course_root.find_child("Sky3D", true, false) as WorldEnvironment
	if we != null:
		src_env = we.environment
	elif main_vp.world_3d != null:
		src_env = main_vp.world_3d.environment
	var src_id := src_env.get_instance_id() if src_env != null else -1
	if _refl_env == null or _refl_env_src_id != src_id:
		_refl_env_src_id = src_id
		_refl_env = src_env.duplicate() as Environment if src_env != null else Environment.new()
		_refl_env.ssil_enabled = false
		_refl_env.ssr_enabled = false
		_refl_env.ssao_enabled = false
		_refl_env.sdfgi_enabled = false
		_refl_env.glow_enabled = false
		_refl_env.volumetric_fog_enabled = false
	_refl_cam.environment = _refl_env


func _process(_delta: float) -> void:
	_update_reflection(false)


func _update_reflection(force_update: bool = false) -> void:
	if _course_root == null or not is_instance_valid(_course_root) or _refl_vp == null or _refl_cam == null:
		return
	var main_vp := get_viewport()
	if main_vp == null:
		return
	var main_cam := main_vp.get_camera_3d()
	if main_cam == null or not main_cam.is_inside_tree():
		return

	# Ensure main camera includes Water (Layer 20) & Reflection-Excluded detail (Layer 18)
	var req_mask := WATER_RENDER_LAYER_BIT | REFLECTION_EXCLUDE_LAYER_BIT
	if (main_cam.cull_mask & req_mask) != req_mask:
		main_cam.cull_mask |= req_mask

	if not _reflection_enabled:
		_is_rendering_reflection = false
		_refl_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		UltraLightingGlobals.set_planar_clip_state(false, 0.0, Vector3(0.0, -10000.0, 0.0))
		for sm in _water_mats:
			if is_instance_valid(sm):
				sm.set_shader_parameter("has_planar_reflection", false)
		return

	# Resize half-res viewport if main window resized
	var desired := _compute_half_res(main_vp)
	if _refl_vp.size != desired:
		_refl_vp.size = desired

	# Keep shared World3D & lightweight reflection Environment synchronized
	if _refl_vp.world_3d != main_vp.world_3d:
		_refl_vp.world_3d = main_vp.world_3d
	_sync_reflection_environment(main_vp)

	# Pick the dominant visible water body closest to camera & in frustum
	var frustum := main_cam.get_frustum()
	var best_score := -1.0
	var best_y := 0.0
	var nearest_dist := MAX_REFLECTION_DIST_M
	var any_visible := false
	for mi in _water_meshes:
		if not is_instance_valid(mi) or not mi.is_visible_in_tree():
			continue
		var aabb := mi.global_transform * mi.mesh.get_aabb()
		var plane_y := _get_dominant_water_surface_y(mi, main_cam.global_position)
		if main_cam.global_position.y <= plane_y + 0.18:
			continue
		if not _aabb_intersects_frustum(aabb, frustum):
			continue
		var closest_pt := main_cam.global_position.clamp(aabb.position, aabb.end)
		var dist := main_cam.global_position.distance_to(closest_pt)
		if dist > MAX_REFLECTION_DIST_M:
			continue
		nearest_dist = minf(nearest_dist, dist)
		var area_est := maxf(aabb.size.x * aabb.size.z, 1.0)
		var score := area_est / maxf(dist * dist, 16.0)
		if score > best_score:
			best_score = score
			best_y = plane_y
			any_visible = true

	if not any_visible or RenderingServer.get_rendering_device() == null:
		_is_rendering_reflection = false
		_refl_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		UltraLightingGlobals.set_planar_clip_state(false, 0.0, Vector3(0.0, -10000.0, 0.0))
		for sm in _water_mats:
			if is_instance_valid(sm):
				sm.set_shader_parameter("has_planar_reflection", false)
		return

	_frame_counter += 1
	var cam_pos := main_cam.global_position
	var cam_fwd := -main_cam.global_transform.basis.z
	var pos_delta := cam_pos.distance_to(_last_refl_cam_pos)
	var fwd_delta := cam_fwd.distance_to(_last_refl_cam_fwd)
	var fast_motion := (pos_delta > FAST_MOTION_POS_DELTA) or (fwd_delta > FAST_MOTION_FWD_DELTA)
	var base_interval := 1 if nearest_dist < 450.0 else 2
	var eff_interval := maxi(1, base_interval * _cadence_multiplier)
	var should_render_now := force_update or (not _is_rendering_reflection) or fast_motion or ((_frame_counter % eff_interval) == 0)

	_is_rendering_reflection = true
	if not should_render_now:
		_refl_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return

	_last_refl_cam_pos = cam_pos
	_last_refl_cam_fwd = cam_fwd
	_active_water_y = best_y
	var refl_xf := compute_mirrored_camera_transform(main_cam.global_transform, best_y)
	_refl_cam.global_transform = refl_xf
	_refl_cam.fov = main_cam.fov
	_refl_cam.keep_aspect = main_cam.keep_aspect
	_refl_cam.near = main_cam.near
	_refl_cam.far = minf(main_cam.far, 16000.0)
	_refl_cam.projection = main_cam.projection
	_refl_cam.attributes = main_cam.attributes

	_refl_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	var refl_view := Projection(refl_xf.affine_inverse())
	var refl_proj := _refl_cam.get_camera_projection()
	var refl_vp_mat := refl_proj * refl_view
	var refl_tex := _refl_vp.get_texture()

	UltraLightingGlobals.set_planar_clip_state(true, best_y, refl_xf.origin)
	UltraLightingGlobals.set_planar_reflection_state(true, refl_tex, refl_vp_mat, best_y)

	for sm in _water_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("planar_refl_tex", refl_tex)
			sm.set_shader_parameter("refl_view_proj", refl_vp_mat)
			sm.set_shader_parameter("planar_water_y", best_y)
			sm.set_shader_parameter("has_planar_reflection", true)


func _get_dominant_water_surface_y(mi: MeshInstance3D, cam_pos: Vector3) -> float:
	var mid := mi.get_instance_id()
	if not _water_surface_y_cache.has(mid):
		var samples: Array[Vector3] = []
		var arrs := mi.mesh.surface_get_arrays(0) if mi.mesh.get_surface_count() > 0 else []
		if arrs.size() > Mesh.ARRAY_VERTEX and arrs[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
			var step := maxi(1, verts.size() / 96)
			var xf := mi.global_transform
			for i in range(0, verts.size(), step):
				samples.append(xf * verts[i])
		_water_surface_y_cache[mid] = samples
	var pts: Array = _water_surface_y_cache[mid]
	if pts.is_empty():
		var aabb := mi.global_transform * mi.mesh.get_aabb()
		return aabb.end.y
	# Pick the actual water vertex Y nearest horizontally to camera (handles multi-elevation lakes cleanly!)
	var best_d2 := 1e18
	var best_y := (pts[0] as Vector3).y
	for p_var in pts:
		var p := p_var as Vector3
		var dx := p.x - cam_pos.x
		var dz := p.z - cam_pos.z
		var d2 := dx * dx + dz * dz
		if d2 < best_d2:
			best_d2 = d2
			best_y = p.y
	return best_y


func _aabb_intersects_frustum(aabb: AABB, frustum: Array[Plane]) -> bool:
	for plane in frustum:
		# Find positive vertex along plane normal (Godot frustum normals point outward)
		var px := aabb.end.x if plane.normal.x >= 0.0 else aabb.position.x
		var py := aabb.end.y if plane.normal.y >= 0.0 else aabb.position.y
		var pz := aabb.end.z if plane.normal.z >= 0.0 else aabb.position.z
		if plane.distance_to(Vector3(px, py, pz)) > 0.0:
			# Godot Plane.distance_to > 0 means outside for outward-pointing frustum planes?
			# Actually Godot Camera3D.get_frustum() normals point OUTWARD, so if the MOST-NEGATIVE vertex is > 0, it's outside!
			var nx := aabb.position.x if plane.normal.x >= 0.0 else aabb.end.x
			var ny := aabb.position.y if plane.normal.y >= 0.0 else aabb.end.y
			var nz := aabb.position.z if plane.normal.z >= 0.0 else aabb.end.z
			if plane.distance_to(Vector3(nx, ny, nz)) > 0.0:
				return false
	return true
