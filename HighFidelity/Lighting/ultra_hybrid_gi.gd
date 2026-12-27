extends Node
class_name UltraHybridGI

## UltraHybridGI (Phase 4.2)
## Hybrid Global Illumination for Ultra desktop graphics:
##   1. Precomputed Canopy Sky-Visibility & Bent-Normal Map (1024x1024 RGBA8, cached per course slug)
##      Rasterizes 3D tree crown volumes into a 2.5D horizon-aperture & bent-normal texture.
##   2. Per-Hole Sliding VoxelGI (SUBDIV_128, baked deferred on hole transition) for turf/sand bounce.
##   3. Auto-Placed Per-Hole ReflectionProbe Network (4 box-projected UPDATE_ONCE probes).
##   4. Optional "Ultra+ SDFGI" toggle (4 cascades, min_cell_size=0.4m, y_scale=50%).

const CANOPY_MAP_RES := 1024
const CANOPY_BAKE_RES := 192
const NODE_NAME := "UltraHybridGI"

var _course_root: Node = null
var _canopy_tex: ImageTexture = null
var _canopy_bounds: Vector4 = Vector4(0.0, 0.0, 1.0, 1.0)
var _voxel_gi: VoxelGI = null
var _probes_root: Node3D = null
var _active_hole_key: String = ""
var _last_probe_refresh_sun: Vector3 = Vector3.ZERO
var _sdfgi_active: bool = false
var _voxel_fade_tween: Tween = null


static func is_sdfgi_requested() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if rs.settings.has("ultra_sdfgi_enabled"):
				return bool(rs.settings["ultra_sdfgi_enabled"].value)
	return false


static func apply_sdfgi_to_environment(env: Environment, enabled: bool) -> void:
	if env == null:
		return
	if enabled:
		env.sdfgi_enabled = true
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.4
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_50_PERCENT
		env.sdfgi_use_occlusion = true
		env.sdfgi_read_sky_light = true
		env.sdfgi_bounce_feedback = 0.55
		env.sdfgi_energy = 0.85
		env.sdfgi_normal_bias = 1.1
		env.sdfgi_probe_bias = 1.1
	else:
		env.sdfgi_enabled = false


func setup(course_root: Node, force_rebuild_canopy: bool = false) -> void:
	_course_root = course_root
	if _course_root == null or not is_instance_valid(_course_root):
		return

	_sdfgi_active = is_sdfgi_requested()
	build_or_load_canopy_gi(_course_root, force_rebuild_canopy)
	setup_for_active_hole(_course_root, _sdfgi_active)


func teardown() -> void:
	if _voxel_fade_tween != null and is_instance_valid(_voxel_fade_tween):
		_voxel_fade_tween.kill()
		_voxel_fade_tween = null
	if _voxel_gi != null and is_instance_valid(_voxel_gi):
		_voxel_gi.queue_free()
		_voxel_gi = null
	if _probes_root != null and is_instance_valid(_probes_root):
		_probes_root.queue_free()
		_probes_root = null
	UltraLightingGlobals.set_canopy_gi(null, Vector4(0.0, 0.0, 1.0, 1.0), false)
	if _course_root != null and is_instance_valid(_course_root):
		UltraLightingGlobals.bind_lighting_textures_to_scene(_course_root)


func set_voxel_gi_enabled(enabled: bool) -> void:
	if _voxel_gi != null and is_instance_valid(_voxel_gi):
		_voxel_gi.visible = enabled and (not _sdfgi_active)
		if _voxel_gi.data != null:
			_voxel_gi.data.energy = 0.58 if (enabled and not _sdfgi_active) else 0.0


func is_voxel_gi_enabled() -> bool:
	return _voxel_gi != null and is_instance_valid(_voxel_gi) and _voxel_gi.visible


func set_sdfgi_mode(enabled: bool) -> void:
	_sdfgi_active = enabled
	var vgi_req := is_voxel_gi_requested()
	if _voxel_gi != null and is_instance_valid(_voxel_gi):
		_voxel_gi.visible = (not enabled) and vgi_req
		if _voxel_gi.data != null:
			_voxel_gi.data.energy = 0.0 if (enabled or not vgi_req) else 0.58


static func is_voxel_gi_requested() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if rs.settings.has("ultra_voxel_gi_enabled"):
				return bool(rs.settings["ultra_voxel_gi_enabled"].value)
	return true


func get_canopy_texture() -> ImageTexture:
	return _canopy_tex


func get_canopy_bounds() -> Vector4:
	return _canopy_bounds


func get_probe_count() -> int:
	if _probes_root == null or not is_instance_valid(_probes_root):
		return 0
	return _probes_root.get_child_count()


func has_voxel_gi() -> bool:
	return _voxel_gi != null and is_instance_valid(_voxel_gi)


func refresh_probes_if_needed(sun_dir: Vector3, force: bool = false) -> void:
	if _probes_root == null or not is_instance_valid(_probes_root):
		return
	if not force and _last_probe_refresh_sun.length_squared() > 0.01 and _last_probe_refresh_sun.dot(sun_dir.normalized()) > 0.96:
		return
	_last_probe_refresh_sun = sun_dir.normalized()
	for child in _probes_root.get_children():
		if child is ReflectionProbe:
			var p := child as ReflectionProbe
			p.update_mode = ReflectionProbe.UPDATE_ONCE


# ============================================================================
# 1. Precomputed 1024x1024 RGBA8 Canopy Sky-Visibility & Bent-Normal Map
# ============================================================================

static func _get_course_slug(course_root: Node) -> String:
	var cdir := str(course_root.get_meta("course_dir", ""))
	if not cdir.is_empty():
		return cdir.replace("\\", "/").trim_suffix("/").get_file()
	return str(course_root.name).validate_filename()


static func _get_cache_paths(course_root: Node) -> Dictionary:
	var slug := _get_course_slug(course_root)
	var dir := "user://courses/%s" % slug
	return {
		"dir": dir,
		"png": dir.path_join("canopy_gi_1024.png"),
		"meta": dir.path_join("canopy_gi_1024.json"),
	}


static func _extract_tree_crowns(course_root: Node) -> Array[Vector4]:
	# Returns Array of Vector4(world_x, world_z, crown_radius_m, crown_top_rel_height_m)
	var crowns: Array[Vector4] = []
	var stack: Array[Node] = [course_root]
	var max_crowns := 18000
	while not stack.is_empty() and crowns.size() < max_crowns:
		var node: Node = stack.pop_back()
		if node is MultiMeshInstance3D:
			var mmi := node as MultiMeshInstance3D
			var lname := mmi.name.to_lower()
			var is_tree_mm := (
				lname.contains("tree") or lname.contains("pine") or lname.contains("fir")
				or lname.contains("oak") or lname.contains("maple") or lname.contains("birch")
				or lname.contains("aspen") or lname.contains("spruce") or lname.contains("palm")
				or lname.contains("cypress") or lname.contains("willow") or lname.contains("lod0")
				or lname.contains("lod1") or lname.contains("canopy") or lname.contains("forest")
			)
			# Skip huge distant regional impostor clouds (> 5000 instances) & tiny grass/reeds/flowers
			if is_tree_mm and not lname.contains("regional") and not lname.contains("grass") \
				and not lname.contains("reed") and not lname.contains("flower") \
				and not lname.contains("fern") and not lname.contains("duff") \
				and not lname.contains("bark") and not lname.contains("trunk"):
				var mm := mmi.multimesh
				if mm != null and mm.mesh != null and mm.instance_count > 0:
					var mesh_aabb := mm.mesh.get_aabb()
					var base_h := maxf(mesh_aabb.size.y, 2.0)
					var base_r := maxf(maxf(mesh_aabb.size.x, mesh_aabb.size.z) * 0.44, 1.8)
					if base_h >= 2.8:
						var parent_xf := mmi.global_transform
						var cnt := mini(mm.instance_count, max_crowns - crowns.size())
						# Deduplicate LOD0/LOD1 pairs by only sampling visible LOD0/LOD1 trees
						for i in range(cnt):
							var xf := parent_xf * mm.get_instance_transform(i)
							var sc_y := xf.basis.y.length()
							var sc_xz := maxf(xf.basis.x.length(), xf.basis.z.length())
							var h := clampf(base_h * sc_y, 3.0, 46.0)
							var r := clampf(base_r * sc_xz, 1.8, 12.5)
							crowns.append(Vector4(xf.origin.x, xf.origin.z, r, h))
		for child in node.get_children():
			stack.append(child)
	return crowns


static func _compute_course_playable_bounds(course_root: Node) -> Rect2:
	var min_x := 1e9
	var min_z := 1e9
	var max_x := -1e9
	var max_z := -1e9
	for tname in ["UnifiedTerrain", "Terrain", "TerrainMesh"]:
		var terrain := course_root.find_child(tname, true, false) as MeshInstance3D
		if terrain != null and terrain.mesh != null:
			var aabb := terrain.global_transform * terrain.mesh.get_aabb()
			min_x = aabb.position.x
			min_z = aabb.position.z
			max_x = aabb.end.x
			max_z = aabb.end.z
			break
	if min_x > max_x:
		return Rect2(-500.0, -500.0, 1000.0, 1000.0)
	# Clamp crazy oversized terrain skirts to keep texel density sharp (~1.5-3m per bake texel)
	var cx := 0.5 * (min_x + max_x)
	var cz := 0.5 * (min_z + max_z)
	var sx := clampf(max_x - min_x, 120.0, 1800.0)
	var sz := clampf(max_z - min_z, 120.0, 1800.0)
	return Rect2(cx - sx * 0.5, cz - sz * 0.5, sx, sz)


static func bake_canopy_gi_image(crowns: Array[Vector4], bounds_rect: Rect2, bake_res: int = CANOPY_BAKE_RES, out_res: int = CANOPY_MAP_RES) -> Image:
	var n := maxi(bake_res, 64)
	var sx := maxf(bounds_rect.size.x, 10.0)
	var sz := maxf(bounds_rect.size.y, 10.0)
	var step_x := sx / float(n)
	var step_z := sz / float(n)
	var inv_step_x := 1.0 / step_x
	var inv_step_z := 1.0 / step_z

	# 2.5D canopy top heightfield & soft interior optical density grid
	var canopy_h := PackedFloat32Array()
	canopy_h.resize(n * n)
	var canopy_d := PackedFloat32Array()
	canopy_d.resize(n * n)

	for c in crowns:
		var cx := c.x
		var cz := c.y
		var rad := c.z
		var h := c.w
		var gx0 := int(floor((cx - rad - bounds_rect.position.x) * inv_step_x))
		var gx1 := int(ceil((cx + rad - bounds_rect.position.x) * inv_step_x))
		var gz0 := int(floor((cz - rad - bounds_rect.position.y) * inv_step_z))
		var gz1 := int(ceil((cz + rad - bounds_rect.position.y) * inv_step_z))
		if gx1 < 0 or gx0 >= n or gz1 < 0 or gz0 >= n:
			continue
		gx0 = clampi(gx0, 0, n - 1)
		gx1 = clampi(gx1, 0, n - 1)
		gz0 = clampi(gz0, 0, n - 1)
		gz1 = clampi(gz1, 0, n - 1)
		var inv_r2 := 1.0 / maxf(rad * rad, 0.25)
		for gz in range(gz0, gz1 + 1):
			var wz := bounds_rect.position.y + (float(gz) + 0.5) * step_z
			var dz := wz - cz
			var row := gz * n
			for gx in range(gx0, gx1 + 1):
				var wx := bounds_rect.position.x + (float(gx) + 0.5) * step_x
				var dx := wx - cx
				var d2 := (dx * dx + dz * dz) * inv_r2
				if d2 >= 1.0:
					continue
				var dome := sqrt(maxf(0.0, 1.0 - d2))
				var ch := h * (0.55 + 0.45 * dome)
				var idx := row + gx
				if ch > canopy_h[idx]:
					canopy_h[idx] = ch
				canopy_d[idx] = minf(1.0, canopy_d[idx] + dome * 0.72)

	# 8-direction horizon-aperture march -> Sky Visibility (A) + Bent Normal (RGB)
	var dirs: Array[Vector2] = [
		Vector2(1.0, 0.0), Vector2(0.7071, 0.7071),
		Vector2(0.0, 1.0), Vector2(-0.7071, 0.7071),
		Vector2(-1.0, 0.0), Vector2(-0.7071, -0.7071),
		Vector2(0.0, -1.0), Vector2(0.7071, -0.7071),
	]
	var radii_m: PackedFloat32Array = PackedFloat32Array([4.0, 10.0, 18.0, 28.0])
	var avg_step := 0.5 * (step_x + step_z)

	var raw := PackedByteArray()
	raw.resize(n * n * 4)

	for gz in range(n):
		var row := gz * n
		for gx in range(n):
			var idx := row + gx
			var self_d := canopy_d[idx]
			var bent_x := 0.0
			var bent_y := 0.0
			var bent_z := 0.0
			var open_sum := 0.0

			for d_idx in range(8):
				var dv: Vector2 = dirs[d_idx]
				var max_sin_h := 0.0
				for r_m in radii_m:
					var s_off := r_m / avg_step
					var sx_i := clampi(int(round(float(gx) + dv.x * s_off)), 0, n - 1)
					var sz_i := clampi(int(round(float(gz) + dv.y * s_off)), 0, n - 1)
					var oh := canopy_h[sz_i * n + sx_i]
					if oh > 0.5:
						var sin_h := oh / sqrt(oh * oh + r_m * r_m)
						if sin_h > max_sin_h:
							max_sin_h = sin_h
				var open_dir := clampf(1.0 - max_sin_h * 0.85, 0.08, 1.0)
				open_sum += open_dir
				# Steer bent normal toward open sky aperture along direction dv
				var tilt := open_dir * 0.65
				bent_x += dv.x * tilt
				bent_z += dv.y * tilt
				bent_y += open_dir

			var sky_vis := (open_sum / 8.0) * lerpf(1.0, 0.34, clampf(self_d, 0.0, 1.0))
			sky_vis = clampf(sky_vis, 0.08, 1.0)

			var bvec := Vector3(bent_x, maxf(bent_y, 0.35), bent_z).normalized()
			var b_off := idx * 4
			raw[b_off + 0] = int(clampf((bvec.x * 0.5 + 0.5) * 255.0, 0.0, 255.0))
			raw[b_off + 1] = int(clampf((bvec.y * 0.5 + 0.5) * 255.0, 0.0, 255.0))
			raw[b_off + 2] = int(clampf((bvec.z * 0.5 + 0.5) * 255.0, 0.0, 255.0))
			raw[b_off + 3] = int(clampf(sky_vis * 255.0, 0.0, 255.0))

	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, raw)
	if out_res > n:
		img.resize(out_res, out_res, Image.INTERPOLATE_CUBIC)
	return img


func build_or_load_canopy_gi(course_root: Node, force_rebuild: bool = false) -> void:
	var bounds := _compute_course_playable_bounds(course_root)
	_canopy_bounds = Vector4(bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y)

	var cache := _get_cache_paths(course_root)
	var img: Image = null
	if not force_rebuild and FileAccess.file_exists(str(cache["png"])) and FileAccess.file_exists(str(cache["meta"])):
		var meta_raw := FileAccess.get_file_as_string(str(cache["meta"]))
		var meta = JSON.parse_string(meta_raw)
		if meta is Dictionary and meta.has("bounds"):
			var b: Array = meta["bounds"]
			if b.size() == 4:
				var cached_b := Vector4(float(b[0]), float(b[1]), float(b[2]), float(b[3]))
				if cached_b.distance_to(_canopy_bounds) < 5.0:
					img = Image.load_from_file(ProjectSettings.globalize_path(str(cache["png"])))

	if img == null or img.is_empty():
		var crowns := _extract_tree_crowns(course_root)
		img = bake_canopy_gi_image(crowns, bounds, CANOPY_BAKE_RES, CANOPY_MAP_RES)
		if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(str(cache["dir"]))):
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(str(cache["dir"])))
		img.save_png(ProjectSettings.globalize_path(str(cache["png"])))
		var mf := FileAccess.open(str(cache["meta"]), FileAccess.WRITE)
		if mf != null:
			mf.store_string(JSON.stringify({
				"bounds": [_canopy_bounds.x, _canopy_bounds.y, _canopy_bounds.z, _canopy_bounds.w],
				"crown_count": crowns.size(),
				"resolution": CANOPY_MAP_RES,
			}, "\t"))
			mf.close()

	_canopy_tex = ImageTexture.create_from_image(img)
	UltraLightingGlobals.set_canopy_gi(_canopy_tex, _canopy_bounds, true)
	UltraLightingGlobals.bind_lighting_textures_to_scene(course_root)


# ============================================================================
# 2. Per-Hole Sliding VoxelGI + 3. Auto-Placed ReflectionProbe Network
# ============================================================================

static func _read_hole_anchor_points(course_root: Node, hole_num: int = 1) -> Dictionary:
	var tee := Vector3(0, 0, 0)
	var mid := Vector3(0, 0, -160)
	var green := Vector3(0, 0, -320)
	var found := false

	var cdir := str(course_root.get_meta("course_dir", ""))
	if not cdir.is_empty():
		var jpath := cdir.path_join("course.json")
		if FileAccess.file_exists(jpath):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(jpath))
			if parsed is Dictionary:
				var hdict: Dictionary = parsed.get("Hole Info", {}).get(str(hole_num), {})
				if not hdict.is_empty():
					var tb: Dictionary = hdict.get("Tee Boxes", {})
					for k in ["Blue", "White", "Gold", "Black", "Red"]:
						if tb.has(k):
							var a: Array = tb[k]
							if a.size() >= 2:
								tee = Vector3(float(a[0]), 0.0, float(a[1]))
								found = true
								break
					var hp: Array = hdict.get("Hole Path", [])
					if hp.size() >= 2:
						var pm: Array = hp[hp.size() / 2]
						mid = Vector3(float(pm[0]), 0.0, float(pm[1]))
						var pe: Array = hp[hp.size() - 1]
						green = Vector3(float(pe[0]), 0.0, float(pe[1]))
					var hl: Array = hdict.get("Hole Location", [])
					if hl.size() >= 2:
						green = Vector3(float(hl[0]), 0.0, float(hl[1]))

	if not found:
		var bounds := _compute_course_playable_bounds(course_root)
		var c := bounds.get_center()
		tee = Vector3(c.x, 0.0, c.y + bounds.size.y * 0.16)
		mid = Vector3(c.x, 0.0, c.y)
		green = Vector3(c.x, 0.0, c.y - bounds.size.y * 0.16)

	tee.y = _sample_ground_y(course_root, tee.x, tee.z, 0.0)
	mid.y = _sample_ground_y(course_root, mid.x, mid.z, tee.y)
	green.y = _sample_ground_y(course_root, green.x, green.z, tee.y)
	return {"tee": tee, "mid": mid, "green": green}


static func _sample_ground_y(course_root: Node, x: float, z: float, fallback_y: float) -> float:
	if course_root is Node3D and course_root.is_inside_tree():
		var w3d := (course_root as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, fallback_y + 220.0, z), Vector3(x, fallback_y - 220.0, z))
			var hit := w3d.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				return float((hit["position"] as Vector3).y)
	return fallback_y


static func _find_nearest_water_center(course_root: Node, target: Vector3, max_dist: float = 240.0) -> Dictionary:
	var best_pos := Vector3.ZERO
	var best_dist := max_dist
	var found := false
	for child in course_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var lname := mi.name.to_lower()
		if lname.begins_with("water") or bool(mi.get_meta("is_water", false)):
			var aabb := mi.global_transform * mi.mesh.get_aabb()
			var c := aabb.get_center()
			var d := Vector2(c.x - target.x, c.z - target.z).length()
			if d < best_dist:
				best_dist = d
				best_pos = Vector3(c.x, aabb.end.y, c.z)
				found = true
	return {"found": found, "pos": best_pos}


func setup_for_active_hole(course_root: Node, sdfgi_enabled: bool = false, hole_num: int = 1) -> void:
	_sdfgi_active = sdfgi_enabled
	var hole_key := "%s#%d" % [_get_course_slug(course_root), hole_num]
	if hole_key == _active_hole_key and _probes_root != null and is_instance_valid(_probes_root):
		set_sdfgi_mode(sdfgi_enabled)
		return
	_active_hole_key = hole_key

	var anchors := _read_hole_anchor_points(course_root, hole_num)
	var tee: Vector3 = anchors["tee"]
	var mid: Vector3 = anchors["mid"]
	var green: Vector3 = anchors["green"]
	var water_info := _find_nearest_water_center(course_root, mid, 260.0)

	# 1. Per-Hole Sliding VoxelGI (bounds cover tee -> green + 50m side margin, <= 240m cap for crisp 128^3 cells)
	var min_pt := Vector3(minf(tee.x, minf(mid.x, green.x)), minf(tee.y, minf(mid.y, green.y)), minf(tee.z, minf(mid.z, green.z)))
	var max_pt := Vector3(maxf(tee.x, maxf(mid.x, green.x)), maxf(tee.y, maxf(mid.y, green.y)), maxf(tee.z, maxf(mid.z, green.z)))
	var gi_center := (min_pt + max_pt) * 0.5 + Vector3(0.0, 14.0, 0.0)
	var gi_size := Vector3(
		clampf(max_pt.x - min_pt.x + 90.0, 90.0, 260.0),
		clampf(max_pt.y - min_pt.y + 42.0, 38.0, 72.0),
		clampf(max_pt.z - min_pt.z + 90.0, 90.0, 260.0)
	)

	if _voxel_gi == null or not is_instance_valid(_voxel_gi):
		_voxel_gi = VoxelGI.new()
		_voxel_gi.name = "HoleVoxelGI"
		_voxel_gi.subdiv = VoxelGI.SUBDIV_128
		add_child(_voxel_gi)

	_voxel_gi.global_position = gi_center
	_voxel_gi.size = gi_size
	var vdata := VoxelGIData.new()
	vdata.dynamic_range = 2.0
	vdata.propagation = 0.56
	vdata.energy = 0.0 if sdfgi_enabled else 0.52
	vdata.bias = 1.4
	vdata.normal_bias = 0.65
	vdata.interior = false
	vdata.use_two_bounces = true
	var vgi_req := is_voxel_gi_requested()
	_voxel_gi.data = vdata
	_voxel_gi.visible = (not sdfgi_enabled) and vgi_req

	# Bake deferred only on active Forward+ rendering devices (never blocks headless tests!)
	if RenderingServer.get_rendering_device() != null and (not sdfgi_enabled) and vgi_req:
		call_deferred("_deferred_bake_voxel_gi")

	# 2. Auto-Placed Per-Hole ReflectionProbe Network (4 probes)
	if _probes_root != null and is_instance_valid(_probes_root):
		_probes_root.queue_free()
	_probes_root = Node3D.new()
	_probes_root.name = "HoleReflectionProbes"
	add_child(_probes_root)

	var approach := mid.lerp(green, 0.52)
	approach.y = _sample_ground_y(course_root, approach.x, approach.z, mid.y)
	var probe_specs: Array[Dictionary] = [
		{"name": "ProbeTee", "pos": tee + Vector3(0.0, 2.8, 0.0), "size": Vector3(44.0, 28.0, 44.0), "max_dist": 140.0},
		{"name": "ProbeMidFairway", "pos": mid + Vector3(0.0, 4.0, 0.0), "size": Vector3(72.0, 36.0, 72.0), "max_dist": 180.0},
		{"name": "ProbeWaterOrApproach", "pos": ((water_info["pos"] as Vector3) + Vector3(0.0, 2.2, 0.0)) if bool(water_info["found"]) else (approach + Vector3(0.0, 3.6, 0.0)), "size": Vector3(84.0, 34.0, 84.0) if bool(water_info["found"]) else Vector3(60.0, 32.0, 60.0), "max_dist": 200.0},
		{"name": "ProbeGreen", "pos": green + Vector3(0.0, 3.2, 0.0), "size": Vector3(52.0, 30.0, 52.0), "max_dist": 160.0},
	]

	for ps in probe_specs:
		var rp := ReflectionProbe.new()
		rp.name = str(ps["name"])
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		rp.box_projection = true
		rp.enable_shadows = true
		rp.intensity = 0.85
		rp.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		rp.max_distance = float(ps["max_dist"])
		rp.size = ps["size"] as Vector3
		rp.origin_offset = Vector3(0.0, 0.8, 0.0)
		_probes_root.add_child(rp)
		rp.global_position = ps["pos"] as Vector3


func _deferred_bake_voxel_gi() -> void:
	if _voxel_gi == null or not is_instance_valid(_voxel_gi) or not _voxel_gi.is_inside_tree():
		return
	if _sdfgi_active or _course_root == null or not is_instance_valid(_course_root):
		return
	# Bake strictly from non-degenerate terrain/building meshes (avoids basis det==0 warnings from empty/degenerate helpers)
	var terrain := _course_root.find_child("UnifiedTerrain", true, false) as Node3D
	var bake_target: Node = terrain if terrain != null else _course_root
	_voxel_gi.bake(bake_target, false)
	if _voxel_gi.data != null:
		_voxel_gi.data.energy = 0.0
		if _voxel_fade_tween != null and is_instance_valid(_voxel_fade_tween):
			_voxel_fade_tween.kill()
		_voxel_fade_tween = create_tween()
		_voxel_fade_tween.tween_property(_voxel_gi.data, "energy", 0.56, 0.45)
