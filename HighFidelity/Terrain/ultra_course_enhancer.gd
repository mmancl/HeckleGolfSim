extends RefCounted
class_name UltraCourseEnhancer

## UltraCourseEnhancer
## Builds Ultra-exclusive course features (hidden on Low/Medium/High; zero impact on lower presets):
##   1. `ultra_rough_map` (384x384 RGB8):
##        R = Medium-Height Grass zone weight (4.2m .. 13.5m outside mown corridors)
##        G = Deep Native Fescue zone weight (11.5m+ & steep unmown tee/fairway ridges)
##        B = Soft tree-canopy forest-floor AO & pine-duff mask
##   2. `UltraWildflowersAndCrests`: Static GPU-chunked hillside wildflower & ridge fescue accents
##      (visible in aerial follow-cams and mid-ground with 0.00ms per-frame CPU overhead)
##   3. `UltraDistantMountains`: 360-degree sculpted 3D alpine limestone peaks with snow couloirs
##      and drifting low valley mist bands framing the distant horizon (1,150m - 2,600m).

const UltraFidelityGrassScript = preload("res://HighFidelity/Foliage/ultra_fidelity_grass.gd")
const UltraTreeMeshLibraryScript = preload("res://HighFidelity/Foliage/ultra_tree_mesh_library.gd")
const HighFidelityLightingScript = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")


## Returns a cached terrain height lookup Dictionary for `scene_root` so all Ultra enhancers
## share a single mesh scan instead of rebuilding a 500k-1M vertex grid 8+ times during course load.
static func get_cached_terrain_height_lookup(scene_root: Node, force_rebuild: bool = false) -> Dictionary:
	if scene_root == null:
		return CourseDetailEnhancer._build_terrain_height_lookup(scene_root)
	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	var terrain_id := terrain.get_instance_id() if terrain != null else 0
	var mesh_id := terrain.mesh.get_instance_id() if (terrain != null and terrain.mesh != null) else 0
	if not force_rebuild and scene_root.has_meta("_ultra_height_lookup_cache"):
		var cached = scene_root.get_meta("_ultra_height_lookup_cache")
		if cached is Dictionary and int(cached.get("terrain_id", -1)) == terrain_id and int(cached.get("mesh_id", -1)) == mesh_id:
			var info_d = cached.get("info")
			if info_d is Dictionary and not (info_d as Dictionary).is_empty():
				return info_d as Dictionary
	var built := CourseDetailEnhancer._build_terrain_height_lookup(scene_root)
	scene_root.set_meta("_ultra_height_lookup_cache", {
		"terrain_id": terrain_id,
		"mesh_id": mesh_id,
		"info": built
	})
	return built


## Builds an Ultra-only R8 water proximity map (`ultra_shoreline_map`) seeded from water polygons
## with a 1.0-4.5m soft chamfer-distance falloff so `terrain_splat_ultra.gdshader` renders
## damp dark earth and marsh shoreline transitions without modifying `splat_map`.
static func ensure_ultra_shoreline_map(scene_root: Node, terrain_node: MeshInstance3D = null) -> Texture2D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	var terrain := terrain_node
	if terrain == null:
		terrain = CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		return null

	if terrain.has_meta("ultra_shoreline_map"):
		var cached := terrain.get_meta("ultra_shoreline_map") as Texture2D
		if cached != null:
			return cached
	if bool(terrain.get_meta("ultra_shoreline_checked", false)):
		return null

	var shore_tex := _build_ultra_shoreline_map(scene_root, terrain)
	if shore_tex != null:
		terrain.set_meta("ultra_shoreline_map", shore_tex)
	else:
		terrain.set_meta("ultra_shoreline_checked", true)
	return shore_tex


static func _collect_water_polygons(scene_root: Node) -> Array[PackedVector2Array]:
	var water_polys: Array[PackedVector2Array] = []
	if scene_root == null:
		return water_polys
	if scene_root.has_meta("ultra_override_water_polygons"):
		var raw_w = scene_root.get_meta("ultra_override_water_polygons")
		if raw_w is Array:
			for wp in (raw_w as Array):
				if wp is PackedVector2Array and (wp as PackedVector2Array).size() >= 3:
					water_polys.append(wp as PackedVector2Array)
		if not water_polys.is_empty():
			return water_polys

	for child in scene_root.find_children("*", "CollisionObject3D", true, false):
		var cname := child.name.to_lower()
		var is_wat: bool = bool(child.get_meta("is_water", false)) or cname.begins_with("water") or cname.contains("water")
		if not is_wat:
			continue
		var child_xform: Transform3D = (child as Node3D).global_transform if child.is_inside_tree() else (child as Node3D).transform
		var poly := PackedVector2Array()
		for meta_key in ["water_points", "boundary_polygon"]:
			if child.has_meta(meta_key):
				var p_meta = child.get_meta(meta_key)
				if p_meta is PackedVector2Array and (p_meta as PackedVector2Array).size() >= 3:
					for pt in (p_meta as PackedVector2Array):
						var wp := child_xform * Vector3(pt.x, 0.0, pt.y)
						poly.append(Vector2(wp.x, wp.z))
					break
				elif p_meta is Array and (p_meta as Array).size() >= 3:
					for pt in (p_meta as Array):
						if pt is Vector2:
							var wp := child_xform * Vector3((pt as Vector2).x, 0.0, (pt as Vector2).y)
							poly.append(Vector2(wp.x, wp.z))
					if poly.size() >= 3:
						break
		if poly.size() < 3:
			for sub in child.get_children():
				if sub is CollisionPolygon3D and (sub as CollisionPolygon3D).polygon.size() >= 3:
					var cp := sub as CollisionPolygon3D
					for pt in cp.polygon:
						var wp := child_xform * (cp.transform * Vector3(pt.x, 0.0, pt.y))
						poly.append(Vector2(wp.x, wp.z))
					break
				elif sub is CollisionShape3D and (sub as CollisionShape3D).shape != null:
					var cs := sub as CollisionShape3D
					var cs_xform := child_xform * cs.transform
					if cs.shape is ConcavePolygonShape3D:
						var faces := (cs.shape as ConcavePolygonShape3D).get_faces()
						var boundary := CourseDetailEnhancer._extract_boundary_polygon_from_faces(faces, cs_xform)
						if boundary.size() >= 3:
							poly = boundary
							break
					elif cs.shape is ConvexPolygonShape3D:
						var wpts := PackedVector2Array()
						for pt in (cs.shape as ConvexPolygonShape3D).points:
							var wp := cs_xform * pt
							wpts.append(Vector2(wp.x, wp.z))
						if wpts.size() >= 3:
							var hull := Geometry2D.convex_hull(wpts)
							if hull.size() > 3 and hull[hull.size() - 1].is_equal_approx(hull[0]):
								hull.remove_at(hull.size() - 1)
							if hull.size() >= 3:
								poly = hull
								break
		if poly.size() >= 3:
			water_polys.append(poly)

	if water_polys.is_empty():
		for child in scene_root.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
				continue
			var lname := mi.name.to_lower()
			if not (lname.begins_with("water") or bool(mi.get_meta("is_water", false))):
				continue
			var mi_xform: Transform3D = mi.global_transform if mi.is_inside_tree() else mi.transform
			var faces := mi.mesh.get_faces()
			var boundary := CourseDetailEnhancer._extract_boundary_polygon_from_faces(faces, mi_xform)
			if boundary.size() >= 3:
				water_polys.append(boundary)
			else:
				var arrays := mi.mesh.surface_get_arrays(0)
				if arrays.size() > Mesh.ARRAY_VERTEX:
					var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					if verts.size() >= 3:
						var wpts := PackedVector2Array()
						for v in verts:
							var wp := mi_xform * v
							wpts.append(Vector2(wp.x, wp.z))
						var hull := Geometry2D.convex_hull(wpts)
						if hull.size() > 3 and hull[hull.size() - 1].is_equal_approx(hull[0]):
							hull.remove_at(hull.size() - 1)
						if hull.size() >= 3:
							water_polys.append(hull)
	return water_polys


static func _build_ultra_shoreline_map(scene_root: Node, terrain: MeshInstance3D) -> ImageTexture:
	var water_polys := _collect_water_polygons(scene_root)
	if water_polys.is_empty():
		return null

	var aabb := terrain.mesh.get_aabb()
	var t_gx: float = terrain.global_position.x if terrain.is_inside_tree() else terrain.position.x
	var t_gz: float = terrain.global_position.z if terrain.is_inside_tree() else terrain.position.z
	var min_x: float = t_gx + aabb.position.x
	var max_x: float = t_gx + aabb.position.x + aabb.size.x
	var min_z: float = t_gz + aabb.position.z
	var max_z: float = t_gz + aabb.position.z + aabb.size.z
	var width: float = maxf(max_x - min_x, 1.0)
	var depth: float = maxf(max_z - min_z, 1.0)

	var tex_size: int = 384
	var total_cells: int = tex_size * tex_size
	var dist_water := PackedFloat32Array()
	dist_water.resize(total_cells)
	dist_water.fill(99999.0)

	var inv_w: float = float(tex_size - 1) / width
	var inv_d: float = float(tex_size - 1) / depth
	var step_x: float = width / float(tex_size - 1)
	var step_z: float = depth / float(tex_size - 1)
	var seeded := false

	for poly in water_polys:
		var tri_indices := Geometry2D.triangulate_polygon(poly)
		for i in range(0, tri_indices.size() - 2, 3):
			CourseDetailEnhancer._seed_triangle_on_dist_grid(
				dist_water, tex_size, min_x, min_z, step_x, step_z, inv_w, inv_d,
				poly[tri_indices[i]], poly[tri_indices[i + 1]], poly[tri_indices[i + 2]]
			)
			seeded = true
		var pn := poly.size()
		for i in range(pn):
			var p0 := poly[i]
			var p1 := poly[(i + 1) % pn]
			var seg_steps := maxi(1, int(ceil(p0.distance_to(p1) / maxf(minf(step_x, step_z) * 0.5, 0.4))))
			for s in range(seg_steps + 1):
				var p := p0.lerp(p1, float(s) / float(seg_steps))
				var gx := clampi(int(round((p.x - min_x) * inv_w)), 0, tex_size - 1)
				var gz := clampi(int(round((p.y - min_z) * inv_d)), 0, tex_size - 1)
				dist_water[gz * tex_size + gx] = 0.0
				seeded = true

	if not seeded:
		return null

	_chamfer_distance_2d(dist_water, tex_size, step_x, step_z)

	var pixels := PackedByteArray()
	pixels.resize(total_cells)
	for idx in range(total_cells):
		var d: float = dist_water[idx]
		var shore_w := 0.0
		if d <= 0.0:
			shore_w = 1.0
		elif d < 1.2:
			shore_w = lerpf(1.0, 0.62, d / 1.2)
		elif d < 4.5:
			var t := (d - 1.2) / 3.3
			shore_w = 0.62 * (1.0 - t * t * (3.0 - 2.0 * t))
		pixels[idx] = int(clampf(round(shore_w * 255.0), 0.0, 255.0))

	var img := Image.create_from_data(tex_size, tex_size, false, Image.FORMAT_R8, pixels)
	terrain.set_meta("ultra_shoreline_image", img)
	scene_root.set_meta("ultra_shoreline_image", img)
	return ImageTexture.create_from_image(img)


static func ensure_ultra_rough_zones_map(scene_root: Node, terrain_node: MeshInstance3D = null) -> Texture2D:
	if scene_root == null:
		return null
	var terrain := terrain_node
	if terrain == null:
		terrain = CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		return null

	var ultra_tex: Texture2D = null
	if terrain.has_meta("ultra_rough_map"):
		ultra_tex = terrain.get_meta("ultra_rough_map") as Texture2D
	if ultra_tex == null:
		ultra_tex = _build_ultra_rough_zones_map(scene_root, terrain)
		if ultra_tex != null:
			terrain.set_meta("ultra_rough_map", ultra_tex)
	return ultra_tex


static func _build_ultra_rough_zones_map(scene_root: Node, terrain: MeshInstance3D) -> ImageTexture:
	var aabb := terrain.mesh.get_aabb()
	var t_gx: float = terrain.global_position.x if terrain.is_inside_tree() else terrain.position.x
	var t_gz: float = terrain.global_position.z if terrain.is_inside_tree() else terrain.position.z
	var min_x: float = t_gx + aabb.position.x
	var max_x: float = t_gx + aabb.position.x + aabb.size.x
	var min_z: float = t_gz + aabb.position.z
	var max_z: float = t_gz + aabb.position.z + aabb.size.z
	var width: float = maxf(max_x - min_x, 1.0)
	var depth: float = maxf(max_z - min_z, 1.0)

	var tex_size: int = 320
	var total_cells: int = tex_size * tex_size
	var dist_fg := PackedFloat32Array()
	dist_fg.resize(total_cells)
	dist_fg.fill(99999.0)

	var dist_tee_path := PackedFloat32Array()
	dist_tee_path.resize(total_cells)
	dist_tee_path.fill(99999.0)

	var inv_w: float = float(tex_size - 1) / width
	var inv_d: float = float(tex_size - 1) / depth
	var step_x: float = width / float(tex_size - 1)
	var step_z: float = depth / float(tex_size - 1)

	var seeded_fg := false
	var seeded_tp := false

	# 1. Seed fairways & greens from splat_map
	var splat_tex: Texture2D = null
	var base_m: Material = terrain.mesh.surface_get_material(0)
	if base_m == null:
		base_m = terrain.material_override
	if base_m is ShaderMaterial:
		splat_tex = (base_m as ShaderMaterial).get_shader_parameter("splat_map") as Texture2D
	if splat_tex == null and terrain.has_meta("orig_splat_map"):
		splat_tex = terrain.get_meta("orig_splat_map") as Texture2D

	if splat_tex != null:
		var simg := splat_tex.get_image()
		if simg != null:
			if simg.is_compressed():
				simg = simg.duplicate()
				simg.decompress()
			var sw := simg.get_width()
			var sh := simg.get_height()
			for gz_idx in range(tex_size):
				var sy := clampi(int(round(float(gz_idx) / float(tex_size - 1) * float(sh - 1))), 0, sh - 1)
				var row_off := gz_idx * tex_size
				for gx_idx in range(tex_size):
					var sx := clampi(int(round(float(gx_idx) / float(tex_size - 1) * float(sw - 1))), 0, sw - 1)
					var c := simg.get_pixel(sx, sy)
					if c.r > 0.42 or c.g > 0.48:
						dist_fg[row_off + gx_idx] = 0.0
						seeded_fg = true

	# 2. Seed tees, fairways, greens, buildings, and driving ranges from collision objects
	for child in scene_root.find_children("*", "CollisionObject3D", true, false):
		var cname := child.name.to_lower()
		var st: int = int(child.get_meta("surface_type", -1))
		var is_wat: bool = bool(child.get_meta("is_water", false)) or cname.begins_with("water") or cname.contains("water")
		var is_sand: bool = (bool(child.get_meta("is_sand", false)) or st == 5 or cname.begins_with("bunker") or cname.contains("bunker")) and not is_wat
		if is_wat or is_sand:
			continue
		var is_bld: bool = bool(child.get_meta("is_building", false)) or cname.begins_with("clubhouse_") or cname.begins_with("building_") or cname.begins_with("house_")
		var is_green: bool = cname.begins_with("green_static") or cname.contains("green") or st == 4
		var is_tee: bool = (cname.begins_with("tee_static") or cname.contains("tee")) and not is_green
		var is_fairway: bool = (cname.begins_with("fairway_static") or cname.contains("fairway") or (st == 0 and not is_tee)) and not is_green and not is_tee
		if not is_green and not is_fairway and not is_tee and not is_bld:
			continue

		var child_xform: Transform3D = child.global_transform if child.is_inside_tree() else (child as Node3D).transform
		var poly := PackedVector2Array()
		if child.has_meta("boundary_polygon"):
			var p_meta = child.get_meta("boundary_polygon")
			if p_meta is PackedVector2Array:
				for pt in p_meta:
					var wp := child_xform * Vector3(pt.x, 0.0, pt.y)
					poly.append(Vector2(wp.x, wp.z))
		if poly.size() >= 3:
			var tri_indices := Geometry2D.triangulate_polygon(poly)
			for i in range(0, tri_indices.size() - 2, 3):
				var a := poly[tri_indices[i]]
				var b := poly[tri_indices[i + 1]]
				var c := poly[tri_indices[i + 2]]
				if is_tee or is_bld:
					CourseDetailEnhancer._seed_triangle_on_dist_grid(dist_tee_path, tex_size, min_x, min_z, step_x, step_z, inv_w, inv_d, a, b, c)
					seeded_tp = true
				else:
					CourseDetailEnhancer._seed_triangle_on_dist_grid(dist_fg, tex_size, min_x, min_z, step_x, step_z, inv_w, inv_d, a, b, c)
					seeded_fg = true

	# 3. Seed cart paths & roads into dist_tee_path
	var polylines: Array = []
	if scene_root.has_meta("cart_path_polylines"):
		polylines.append_array(scene_root.get_meta("cart_path_polylines"))
	if scene_root.has_meta("road_polylines"):
		polylines.append_array(scene_root.get_meta("road_polylines"))
	for path in polylines:
		if path is PackedVector2Array and path.size() >= 2:
			var pts: PackedVector2Array = path
			for i in range(pts.size() - 1):
				var p0 := pts[i]
				var p1 := pts[i + 1]
				var steps := maxi(1, int(ceil(p0.distance_to(p1) / 1.5)))
				for s in range(steps + 1):
					var p := p0.lerp(p1, float(s) / float(steps))
					var gx := clampi(int(round((p.x - min_x) * inv_w)), 0, tex_size - 1)
					var gz := clampi(int(round((p.y - min_z) * inv_d)), 0, tex_size - 1)
					dist_tee_path[gz * tex_size + gx] = 0.0
					seeded_tp = true

	if seeded_fg:
		_chamfer_distance_2d(dist_fg, tex_size, step_x, step_z)
	if seeded_tp:
		_chamfer_distance_2d(dist_tee_path, tex_size, step_x, step_z)

	# 4. Stamp radial tree-canopy & root-collar AO footprints (3.8m radius) so even isolated edge trees
	# receive rich leaf litter / pine duff and grounded contact shadows instead of bare grass
	var canopy_ao := PackedFloat32Array()
	canopy_ao.resize(total_cells)
	canopy_ao.fill(0.0)
	var stamp_rad_m := 3.8
	var stamp_rx := maxi(1, int(ceil(stamp_rad_m / maxf(step_x, 0.35))))
	var stamp_rz := maxi(1, int(ceil(stamp_rad_m / maxf(step_z, 0.35))))
	var stamp_tree_footprint := func(wx_t: float, wz_t: float) -> void:
		var cgx := int(round((wx_t - min_x) * inv_w))
		var cgz := int(round((wz_t - min_z) * inv_d))
		var x0 := maxi(0, cgx - stamp_rx)
		var x1 := mini(tex_size - 1, cgx + stamp_rx)
		var z0 := maxi(0, cgz - stamp_rz)
		var z1 := mini(tex_size - 1, cgz + stamp_rz)
		for sz in range(z0, z1 + 1):
			var dz := (min_z + float(sz) * step_z) - wz_t
			var row_off_s := sz * tex_size
			for sx in range(x0, x1 + 1):
				var dx := (min_x + float(sx) * step_x) - wx_t
				var dist_n := sqrt(dx * dx + dz * dz) / stamp_rad_m
				if dist_n < 1.0:
					var falloff := (1.0 - dist_n) * (1.0 - dist_n)
					var w_val := 0.88 * falloff
					var sidx := row_off_s + sx
					canopy_ao[sidx] = clampf(maxf(canopy_ao[sidx], w_val) + w_val * 0.22, 0.0, 1.0)

	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_container != null:
		for ch in mm_container.get_children():
			if ch is MultiMeshInstance3D and ch.name.to_lower().begins_with("treechunk"):
				var mm := (ch as MultiMeshInstance3D).multimesh
				if mm != null:
					var vis_cnt := mm.instance_count
					for i in range(vis_cnt):
						var pos := mm.get_instance_transform(i).origin
						stamp_tree_footprint.call(pos.x, pos.z)
	else:
		for child in scene_root.find_children("Tree_*", "Node3D", true, false):
			var p := (child as Node3D).position
			stamp_tree_footprint.call(p.x, p.z)

	var blur_rad := maxi(1, int(round(1.8 / maxf(step_x, 0.5))))
	canopy_ao = _box_blur_grid(canopy_ao, tex_size, blur_rad)

	# 5. Terrain slope lookup for steep tee/fairway ridge fescue promotion (Silvertip 13:35)
	var height_info := get_cached_terrain_height_lookup(scene_root)

	var pixels := PackedByteArray()
	pixels.resize(total_cells * 3)
	for gz in range(tex_size):
		var wz := min_z + float(gz) * step_z
		var row_off := gz * tex_size
		for gx in range(tex_size):
			var idx := row_off + gx
			var wx := min_x + float(gx) * step_x
			var dfg: float = dist_fg[idx]
			var dtp: float = dist_tee_path[idx]

			# Keep neat 1.45m mown collar around tees/cart paths and 1.15m around fairways/greens
			if dtp < 1.45 or dfg < 1.15:
				pixels[idx * 3 + 0] = 0
				pixels[idx * 3 + 1] = 0
				pixels[idx * 3 + 2] = int(clampf(round(canopy_ao[idx] * 255.0), 0.0, 255.0))
				continue

			# Sample local slope gradient
			var h_l := CourseDetailEnhancer._sample_height(wx - 2.0, wz, height_info, 0.0)
			var h_r := CourseDetailEnhancer._sample_height(wx + 2.0, wz, height_info, 0.0)
			var h_d := CourseDetailEnhancer._sample_height(wx, wz - 2.0, height_info, 0.0)
			var h_u := CourseDetailEnhancer._sample_height(wx, wz + 2.0, height_info, 0.0)
			var slope := sqrt(pow((h_r - h_l) * 0.25, 2.0) + pow((h_u - h_d) * 0.25, 2.0))

			# Effective mown distance with sweeping organic drift noise so fescue frames tee carries cleanly
			var d_mown := minf(dfg, maxf(dtp * 2.35, 0.0))
			var drift_n := (sin(wx * 0.055 + wz * 0.041) * cos(wx * 0.033 - wz * 0.062)) * 2.1
			var steep_bonus := smoothstep(0.14, 0.32, slope) * 6.5 * smoothstep(1.8, 3.8, minf(dfg, dtp))
			var d_eff := maxf(d_mown + steep_bonus + drift_n * smoothstep(2.0, 5.0, d_mown), 0.0)

			var med_w := smoothstep(2.0, 5.8, d_eff) * smoothstep(1.4, 2.6, dtp)
			var deep_w := smoothstep(4.6, 11.8, d_eff) * smoothstep(2.0, 3.6, dtp)

			pixels[idx * 3 + 0] = int(clampf(round(med_w * 255.0), 0.0, 255.0))
			pixels[idx * 3 + 1] = int(clampf(round(deep_w * 255.0), 0.0, 255.0))
			pixels[idx * 3 + 2] = int(clampf(round(clampf(canopy_ao[idx] * 1.35, 0.0, 1.0) * 255.0), 0.0, 255.0))

	var img := Image.create_from_data(tex_size, tex_size, false, Image.FORMAT_RGB8, pixels)
	terrain.set_meta("ultra_rough_image", img)
	if scene_root != null:
		scene_root.set_meta("ultra_rough_image", img)
	return ImageTexture.create_from_image(img)


static func _chamfer_distance_2d(dist_grid: PackedFloat32Array, tex_size: int, step_x: float, step_z: float) -> void:
	var d_diag := sqrt(step_x * step_x + step_z * step_z)
	for gz in range(tex_size):
		var row_off := gz * tex_size
		for gx in range(tex_size):
			var best: float = dist_grid[row_off + gx]
			if best <= 0.0:
				continue
			if gx > 0:
				best = minf(best, dist_grid[row_off + gx - 1] + step_x)
			if gz > 0:
				var prev_row := (gz - 1) * tex_size
				best = minf(best, dist_grid[prev_row + gx] + step_z)
				if gx > 0:
					best = minf(best, dist_grid[prev_row + gx - 1] + d_diag)
				if gx + 1 < tex_size:
					best = minf(best, dist_grid[prev_row + gx + 1] + d_diag)
			dist_grid[row_off + gx] = best

	for gz in range(tex_size - 1, -1, -1):
		var row_off := gz * tex_size
		for gx in range(tex_size - 1, -1, -1):
			var best: float = dist_grid[row_off + gx]
			if best <= 0.0:
				continue
			if gx + 1 < tex_size:
				best = minf(best, dist_grid[row_off + gx + 1] + step_x)
			if gz + 1 < tex_size:
				var next_row := (gz + 1) * tex_size
				best = minf(best, dist_grid[next_row + gx] + step_z)
				if gx + 1 < tex_size:
					best = minf(best, dist_grid[next_row + gx + 1] + d_diag)
				if gx > 0:
					best = minf(best, dist_grid[next_row + gx - 1] + d_diag)
			dist_grid[row_off + gx] = best


static func _box_blur_grid(src: PackedFloat32Array, n: int, radius: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(n * n)
	var out := PackedFloat32Array()
	out.resize(n * n)
	var inv := 1.0 / float(radius * 2 + 1)
	for z in range(n):
		var ro := z * n
		for x in range(n):
			var acc := 0.0
			for dx in range(-radius, radius + 1):
				acc += src[ro + clampi(x + dx, 0, n - 1)]
			tmp[ro + x] = acc * inv
	for z in range(n):
		var ro := z * n
		for x in range(n):
			var acc := 0.0
			for dz in range(-radius, radius + 1):
				acc += tmp[clampi(z + dz, 0, n - 1) * n + x]
			out[ro + x] = acc * inv
	return out


## Builds static spatial-chunked hillside wildflower & fescue crest MultiMeshes (0ms per-frame CPU cost)
static func ensure_ultra_wildflowers_and_crests(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	var bc_wf = load("res://HighFidelity/Foliage/biome_classifier.gd")
	if bc_wf != null and str(bc_wf.detect_course_biome(scene_root)) == bc_wf.DESERT_CANYON:
		return null
	var existing := scene_root.get_node_or_null("UltraWildflowersAndCrests") as Node3D
	if existing != null:
		return existing

	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null:
		return null
	ensure_ultra_rough_zones_map(scene_root, terrain)
	var uimg: Image = terrain.get_meta("ultra_rough_image") as Image if terrain.has_meta("ultra_rough_image") else null
	if uimg == null:
		return null

	var splat_tex: Texture2D = null
	var base_m: Material = terrain.mesh.surface_get_material(0)
	if base_m == null:
		base_m = terrain.material_override
	if base_m is ShaderMaterial:
		splat_tex = (base_m as ShaderMaterial).get_shader_parameter("splat_map") as Texture2D
	if splat_tex == null and terrain.has_meta("orig_splat_map"):
		splat_tex = terrain.get_meta("orig_splat_map") as Texture2D
	var simg: Image = splat_tex.get_image() if splat_tex != null else null
	if simg != null and simg.is_compressed():
		simg = simg.duplicate()
		simg.decompress()

	var height_info := get_cached_terrain_height_lookup(scene_root)
	var min_x: float = height_info.get("min_x", -300.0)
	var max_x: float = height_info.get("max_x", 300.0)
	var min_z: float = height_info.get("min_z", -300.0)
	var max_z: float = height_info.get("max_z", 300.0)
	var size_x := maxf(max_x - min_x, 1.0)
	var size_z := maxf(max_z - min_z, 1.0)

	var shader := load("res://Courses/Environments/shaders/grass_blades_ultra.gdshader") as Shader
	if shader == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("root_color", Color(0.12, 0.17, 0.06))
	mat.set_shader_parameter("mid_color", Color(0.28, 0.36, 0.14))
	mat.set_shader_parameter("tip_color", Color(0.46, 0.45, 0.20))
	mat.set_shader_parameter("straw_tip_color", Color(0.62, 0.53, 0.27))
	mat.set_shader_parameter("straw_patch_influence", 0.88)
	mat.set_shader_parameter("dry_tip_amount", 0.62)
	mat.set_shader_parameter("wind_strength", 0.030)
	mat.set_shader_parameter("fade_start_distance", 95.0)
	mat.set_shader_parameter("max_render_distance", 145.0)
	mat.set_shader_parameter("seed_stalk_probability", 0.28)
	mat.set_shader_parameter("wildflower_probability", 0.05)
	if ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_macro_lut.png"):
		mat.set_shader_parameter("noise_macro_lut", load("res://Courses/Environments/ultra/luts/noise_macro_lut.png"))
	if splat_tex != null:
		mat.set_shader_parameter("use_splat_mask", true)
		mat.set_shader_parameter("mask_allow_fairway", false)
		mat.set_shader_parameter("splat_map", splat_tex)
		mat.set_shader_parameter("terrain_min_xz", Vector2(min_x, min_z))
		mat.set_shader_parameter("terrain_size_xz", Vector2(size_x, size_z))

	var accent_mesh := UltraFidelityGrassScript.create_ultra_tussock_mesh(16, 0.55, 0.26, 0.50, 0.013, 0.18, 2, 2)
	accent_mesh.surface_set_material(0, mat)

	var container := Node3D.new()
	container.name = "UltraWildflowersAndCrests"
	container.visible = false

	var chunk_size := 160.0
	var buckets: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 8401330

	# Sample natural hillside colonies across the course with a capped budget (~6,500 static instances total)
	var step := maxf(3.6, sqrt((size_x * size_z) / 9500.0))
	var uw := uimg.get_width() - 1
	var uh := uimg.get_height() - 1
	var sw := (simg.get_width() - 1) if simg != null else 0
	var sh := (simg.get_height() - 1) if simg != null else 0

	var path_exclusion := build_path_exclusion_index(scene_root, 1.0, 1.30)
	var z := min_z + 8.0
	while z < max_z - 8.0:
		var x := min_x + 8.0
		while x < max_x - 8.0:
			var wx := x + rng.randf_range(-step * 0.45, step * 0.45)
			var wz := z + rng.randf_range(-step * 0.45, step * 0.45)
			var ux := clampi(int((wx - min_x) / size_x * float(uw)), 0, uw)
			var uz := clampi(int((wz - min_z) / size_z * float(uh)), 0, uh)
			var zc := uimg.get_pixel(ux, uz)
			if (zc.r > 0.32 or zc.g > 0.28) and zc.b < 0.65:
				var allow := not is_point_on_path_or_road(wx, wz, path_exclusion)
				if allow and simg != null:
					var sx := clampi(int((wx - min_x) / size_x * float(sw)), 0, sw)
					var sz := clampi(int((wz - min_z) / size_z * float(sh)), 0, sh)
					var sc := simg.get_pixel(sx, sz)
					if sc.b > 0.40 or sc.r > 0.42 or sc.g > 0.68:
						allow = false
				# Cluster organically so hillside tufts & wildflowers form natural drifts
				var colony := sin(wx * 0.14 + wz * 0.11) * cos(wx * 0.07 - wz * 0.16)
				if allow and colony > -0.18:
					var wy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
					var rep_lake_y: float = float(scene_root.get_meta("repaired_lake_surface_y", -99999.0))
					if rep_lake_y > -9000.0 and wy <= rep_lake_y + 0.18:
						x += step
						continue
					var cx := int(floor((wx - min_x) / chunk_size))
					var cz := int(floor((wz - min_z) / chunk_size))
					var ckey := Vector2i(cx, cz)
					if not buckets.has(ckey):
						buckets[ckey] = []
					var s := lerpf(0.70, 1.18, clampf(zc.g * 0.8 + zc.r * 0.4, 0.0, 1.0)) * rng.randf_range(0.85, 1.18)
					var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s, s)), Vector3(wx, wy - 0.01, wz))
					buckets[ckey].append(xf)
			x += step
		z += step

	var c_idx := 0
	for ckey in buckets.keys():
		var xforms: Array = buckets[ckey]
		if xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = accent_mesh
		mm.instance_count = xforms.size()
		for i in range(xforms.size()):
			mm.set_instance_transform(i, xforms[i])
			mm.set_instance_custom_data(i, Color(rng.randf_range(0.92, 1.08), rng.randf_range(0.93, 1.06), rng.randf_range(0.90, 1.04), rng.randf_range(0.05, 0.99)))
		var mmi := MultiMeshInstance3D.new()
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mmi.name = "UltraCrestChunk_%d" % c_idx
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 155.0
		mmi.visibility_range_end_margin = 28.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		container.add_child(mmi)
		if persist_for_save:
			mmi.owner = scene_root
		c_idx += 1

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


## Builds a 360-degree distant 3D Alpine Mountain Range + Low Valley Mist ring (Silvertip 13:35 & 13:57)
static func ensure_ultra_mountain_backdrop(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	# Phase 1: Real 20-30km RegionalDemSkirt replaces synthetic AlpineMountainRing when present
	var reg_skirt := scene_root.find_child("RegionalDemSkirt", true, false) as Node3D
	if reg_skirt != null:
		var old_mtn := scene_root.find_child("UltraDistantMountains", true, false) as Node3D
		if old_mtn != null:
			old_mtn.visible = false
		return null
	var existing := scene_root.get_node_or_null("UltraDistantMountains") as Node3D
	if existing != null:
		return existing

	var center := Vector3.ZERO
	var base_y := 0.0
	var inner_r := 950.0
	var c_min_x := -300.0
	var c_max_x := 300.0
	var c_min_z := -300.0
	var c_max_z := 300.0
	var is_range := MobilePerformance.is_driving_range_node(scene_root)
	if not is_range:
		var h_info := get_cached_terrain_height_lookup(scene_root)
		c_min_x = h_info.get("min_x", -300.0)
		c_max_x = h_info.get("max_x", 300.0)
		c_min_z = h_info.get("min_z", -300.0)
		c_max_z = h_info.get("max_z", 300.0)
		center = Vector3((c_min_x + c_max_x) * 0.5, 0.0, (c_min_z + c_max_z) * 0.5)
		var avg_edge_y := float(h_info.get("avg_edge_y", 0.0))
		var min_terrain_y := float(h_info.get("min_y", avg_edge_y))
		base_y = minf(avg_edge_y, min_terrain_y) - 45.0
		var half_span := maxf(c_max_x - c_min_x, c_max_z - c_min_z) * 0.5
		inner_r = maxf(950.0, half_span + 380.0)
	else:
		center = Vector3(140.0, -10.0, 0.0)
		base_y = -10.0
		inner_r = 880.0

	var container := Node3D.new()
	container.name = "UltraDistantMountains"
	container.position = Vector3(center.x, base_y, center.z)
	container.visible = false

	# 1. Sculpted Smooth-Indexed Multi-Octave Ridged Forested Mountain Ridge Ring
	var mtn_mesh := _create_alpine_mountain_ring_mesh(inner_r, inner_r + 1550.0)
	var mtn_shader := load("res://Courses/Environments/shaders/ultra_alpine_mountains.gdshader") as Shader
	var mtn_mat := ShaderMaterial.new()
	mtn_mat.shader = mtn_shader
	mtn_mesh.surface_set_material(0, mtn_mat)

	var mtn_mi := MeshInstance3D.new()
	mtn_mi.name = "AlpineMountainRing"
	mtn_mi.mesh = mtn_mesh
	mtn_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mtn_mi.extra_cull_margin = 3500.0
	container.add_child(mtn_mi)
	if persist_for_save:
		mtn_mi.owner = scene_root

	# 2. Layered Translucent Valley & Mid-Peak Mist Rings
	var mist_shader := load("res://Courses/Environments/shaders/ultra_valley_mist.gdshader") as Shader
	var mist_mat := ShaderMaterial.new()
	mist_mat.shader = mist_shader

	var mist_mesh := _create_valley_mist_ring_mesh(inner_r * 0.93, 95.0, 360.0)
	mist_mesh.surface_set_material(0, mist_mat)

	var mist_mi := MeshInstance3D.new()
	mist_mi.name = "ValleyMistRing"
	mist_mi.mesh = mist_mesh
	mist_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mist_mi.extra_cull_margin = 3000.0
	container.add_child(mist_mi)
	if persist_for_save:
		mist_mi.owner = scene_root

	var upper_mist_mesh := _create_valley_mist_ring_mesh(inner_r * 1.12, 220.0, 520.0)
	upper_mist_mesh.surface_set_material(0, mist_mat)
	var upper_mist_mi := MeshInstance3D.new()
	upper_mist_mi.name = "UpperPeakMistRing"
	upper_mist_mi.mesh = upper_mist_mesh
	upper_mist_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	upper_mist_mi.extra_cull_margin = 3200.0
	container.add_child(upper_mist_mi)
	if persist_for_save:
		upper_mist_mi.owner = scene_root

	# 3. Continuous 360-degree Perimeter Forest Ring across HorizonSkirt (eliminates bare flat table gaps!)
	if not is_range:
		var raw_edge_y: float = base_y + 10.0
		_add_perimeter_forest_rings(container, scene_root, c_min_x, c_max_x, c_min_z, c_max_z, center, base_y, raw_edge_y, persist_for_save)

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


static func _add_perimeter_forest_rings(
	container: Node3D,
	scene_root: Node,
	min_x: float,
	max_x: float,
	min_z: float,
	max_z: float,
	center: Vector3,
	base_y: float,
	raw_edge_y: float,
	persist_for_save: bool
) -> void:
	var pine_mesh := UltraTreeMeshLibraryScript.get_ultra_tree_mesh_for_chunk("PerimeterPine", null, 0)
	var oak_mesh := UltraTreeMeshLibraryScript.get_ultra_tree_mesh_for_chunk("PerimeterOak", null, 2)
	if pine_mesh == null and oak_mesh == null:
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = 2026360
	var pine_xforms: Array[Transform3D] = []
	var pine_customs: Array[Color] = []
	var oak_xforms: Array[Transform3D] = []
	var oak_customs: Array[Color] = []

	# Walk 4 concentric 360-degree rings evenly along all 4 sides so zero horizon gaps remain
	var ring_bands := [18.0, 55.0, 115.0, 200.0]
	var ring_spacings := [24.0, 28.0, 34.0, 42.0]
	for bi in range(ring_bands.size()):
		var band_d: float = ring_bands[bi]
		var spacing: float = ring_spacings[bi]
		var r_min_x := min_x - band_d
		var r_max_x := max_x + band_d
		var r_min_z := min_z - band_d
		var r_max_z := max_z + band_d
		var span_x := maxf(r_max_x - r_min_x, 10.0)
		var span_z := maxf(r_max_z - r_min_z, 10.0)
		var perim := 2.0 * (span_x + span_z)
		var steps := maxi(16, int(round(perim / spacing)))
		for si in range(steps):
			var dist_along := (float(si) / float(steps)) * perim
			var bx := 0.0
			var bz := 0.0
			var out_dir := Vector2.ZERO
			if dist_along < span_x:
				bx = r_min_x + dist_along
				bz = r_min_z
				out_dir = Vector2(0.0, -1.0)
			elif dist_along < span_x + span_z:
				bx = r_max_x
				bz = r_min_z + (dist_along - span_x)
				out_dir = Vector2(1.0, 0.0)
			elif dist_along < 2.0 * span_x + span_z:
				bx = r_max_x - (dist_along - span_x - span_z)
				bz = r_max_z
				out_dir = Vector2(0.0, 1.0)
			else:
				bx = r_min_x
				bz = r_max_z - (dist_along - 2.0 * span_x - span_z)
				out_dir = Vector2(-1.0, 0.0)

			var wx := bx + out_dir.x * rng.randf_range(-10.0, 18.0) + (1.0 - absf(out_dir.x)) * rng.randf_range(-spacing * 0.35, spacing * 0.35)
			var wz := bz + out_dir.y * rng.randf_range(-10.0, 18.0) + (1.0 - absf(out_dir.y)) * rng.randf_range(-spacing * 0.35, spacing * 0.35)
			var d_actual := maxf(maxf(min_x - wx, wx - max_x), maxf(min_z - wz, wz - max_z))
			if d_actual < 10.0:
				continue

			# Match HorizonSkirt rolling elevation curve
			var y_mid := raw_edge_y + sin(wx * 0.012 + wz * 0.015) * 4.5 + 1.5
			var y_out := raw_edge_y + sin(wx * 0.008 - wz * 0.011) * 9.0 + 5.0
			var wy: float
			if d_actual <= 160.0:
				wy = lerpf(raw_edge_y - 0.35, y_mid, d_actual / 160.0)
			else:
				wy = lerpf(y_mid, y_out, clampf((d_actual - 160.0) / 290.0, 0.0, 1.0))

			var local_pos := Vector3(wx - center.x, (wy - 0.25) - base_y, wz - center.z)
			var s := rng.randf_range(0.95, 1.58)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * rng.randf_range(0.92, 1.25), s)), local_pos)
			var cust := Color(rng.randf_range(0.88, 1.08), rng.randf_range(0.92, 1.06), rng.randf_range(0.86, 1.04), rng.randf_range(0.05, 0.99))
			if rng.randf() < 0.65 and pine_mesh != null:
				if pine_xforms.size() < 1100:
					pine_xforms.append(xf)
					pine_customs.append(cust)
			elif oak_mesh != null and oak_xforms.size() < 650:
				oak_xforms.append(xf)
				oak_customs.append(cust)

	for ring_cfg in [
		["PerimeterForestRing_0", pine_mesh, pine_xforms, pine_customs],
		["PerimeterForestRing_1", oak_mesh, oak_xforms, oak_customs],
	]:
		var r_name: String = ring_cfg[0]
		var r_mesh: ArrayMesh = ring_cfg[1]
		var r_xforms: Array = ring_cfg[2]
		var r_customs: Array = ring_cfg[3]
		if r_mesh == null or r_xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = r_mesh
		mm.instance_count = r_xforms.size()
		for i in range(r_xforms.size()):
			mm.set_instance_transform(i, r_xforms[i])
			mm.set_instance_custom_data(i, r_customs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = r_name
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 1400.0
		mmi.visibility_range_end_margin = 80.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.extra_cull_margin = 600.0
		container.add_child(mmi)
		if persist_for_save:
			mmi.owner = scene_root


static func _ridged_mtn_height(ang: float, radial_t: float, _seed_off: float) -> float:
	if radial_t <= 0.02 or radial_t >= 0.98:
		return 0.0
	var s_env := maxf(sin(clampf(radial_t, 0.0, 1.0) * PI), 0.0)
	var env := pow(s_env, 0.65)

	# Continuous connected 360-degree mountain range using FastNoiseLite ridged multifractal
	if _mtn_noise == null:
		_mtn_noise = FastNoiseLite.new()
		_mtn_noise.seed = 13301400
		_mtn_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_mtn_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
		_mtn_noise.fractal_octaves = 5
		_mtn_noise.fractal_lacunarity = 2.15
		_mtn_noise.fractal_gain = 0.50
		_mtn_noise.frequency = 0.22

	var nx := cos(ang) * (4.2 + radial_t * 2.8)
	var nz := sin(ang) * (4.2 + radial_t * 2.8)
	var ridged := maxf(clampf(_mtn_noise.get_noise_2d(nx, nz) * 0.5 + 0.5, 0.0, 1.0), 0.0)
	var sub_ridge := maxf(clampf(_mtn_noise.get_noise_2d(nx * 2.3 + 11.7, nz * 2.3 - 7.3) * 0.5 + 0.5, 0.0, 1.0), 0.0)
	var massif_mod := 0.58 + 0.42 * clampf(sin(ang * 2.0 + 0.6) * 0.5 + cos(ang * 3.0 - 1.1) * 0.5 + 0.5, 0.22, 1.0)
	var h := (ridged * sqrt(ridged) * 0.76 + sub_ridge * 0.24) * env * massif_mod
	return 0.0 if is_nan(h) else h * 560.0


static var _mtn_noise: FastNoiseLite = null


static func _create_alpine_mountain_ring_mesh(r_in: float, r_out: float) -> ArrayMesh:
	# Dense grid (~22m x ~21m cells) with an inner plunging skirt (ri == 0) so deep valley views never reveal a gap underneath
	var ang_steps := 432
	var rad_steps := 73
	var cols := ang_steps + 1
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize((rad_steps + 1) * cols)
	uvs.resize((rad_steps + 1) * cols)

	for ri in range(rad_steps + 1):
		var is_skirt := (ri == 0)
		var rt := 0.0 if is_skirt else float(ri - 1) / float(rad_steps - 1)
		var r := r_in * 0.96 if is_skirt else lerpf(r_in, r_out, rt)
		for ai in range(cols):
			var ang := (float(ai % ang_steps) / float(ang_steps)) * TAU
			var y_val := -180.0 if is_skirt else (_ridged_mtn_height(ang, rt, 3.14) - 14.0)
			var idx := ri * cols + ai
			verts[idx] = Vector3(cos(ang) * r, y_val, sin(ang) * r)
			uvs[idx] = Vector2(float(ai) / float(ang_steps), rt)

	# Smooth vertex normals across the entire mountain grid (zero polygonal facet seams!)
	var norms := PackedVector3Array()
	norms.resize(verts.size())
	for ri in range(rad_steps + 1):
		var r_prev := maxi(ri - 1, 0)
		var r_next := mini(ri + 1, rad_steps)
		for ai in range(cols):
			var a_prev := (ai - 1 + ang_steps) % ang_steps
			var a_next := (ai + 1) % ang_steps
			var dx := verts[ri * cols + a_next] - verts[ri * cols + a_prev]
			var dr := verts[r_next * cols + (ai % ang_steps)] - verts[r_prev * cols + (ai % ang_steps)]
			var n := dr.cross(dx).normalized()
			if n.y < 0.0:
				n = -n
			norms[ri * cols + ai] = n

	var indices := PackedInt32Array()
	indices.resize(rad_steps * ang_steps * 6)
	var k := 0
	for ri in range(rad_steps):
		for ai in range(ang_steps):
			var i00 := ri * cols + ai
			var i10 := (ri + 1) * cols + ai
			var i01 := ri * cols + ai + 1
			var i11 := (ri + 1) * cols + ai + 1
			indices[k + 0] = i00
			indices[k + 1] = i01
			indices[k + 2] = i10
			indices[k + 3] = i10
			indices[k + 4] = i01
			indices[k + 5] = i11
			k += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _create_valley_mist_ring_mesh(radius: float, y_bot: float, y_top: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 72
	for i in range(segs):
		var a0 := (float(i) / float(segs)) * TAU
		var a1 := (float(i + 1) / float(segs)) * TAU
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		var r0 := radius + sin(a0 * 5.0) * 45.0
		var r1 := radius + sin(a1 * 5.0) * 45.0

		var b0 := Vector3(cos(a0) * r0, y_bot, sin(a0) * r0)
		var b1 := Vector3(cos(a1) * r1, y_bot, sin(a1) * r1)
		var t0 := Vector3(cos(a0) * (r0 + 35.0), y_top, sin(a0) * (r0 + 35.0))
		var t1 := Vector3(cos(a1) * (r1 + 35.0), y_top, sin(a1) * (r1 + 35.0))

		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(b0)
		st.set_uv(Vector2(u1, 0.0)); st.add_vertex(b1)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(t1)

		st.set_uv(Vector2(u0, 0.0)); st.add_vertex(b0)
		st.set_uv(Vector2(u1, 1.0)); st.add_vertex(t1)
		st.set_uv(Vector2(u0, 1.0)); st.add_vertex(t0)
	return st.commit()


# ============================================================================
# 4. ULTRA RECESSED ROUNDED BUNKERS + OVERHANGING 3D LIP GRASS (GSPro 10:05-10:12)
# ============================================================================

static func _collect_bunker_polygons(scene_root: Node) -> Array[PackedVector2Array]:
	var polygons: Array[PackedVector2Array] = []
	if scene_root == null:
		return polygons
	if scene_root.has_meta("ultra_override_bunker_polygons"):
		var raw_b = scene_root.get_meta("ultra_override_bunker_polygons")
		if raw_b is Array:
			for bp in (raw_b as Array):
				if bp is PackedVector2Array and (bp as PackedVector2Array).size() >= 3:
					polygons.append(bp as PackedVector2Array)
		if not polygons.is_empty():
			return polygons
	var terrain_cb := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain_cb != null and terrain_cb.has_meta("carved_bunker_polys"):
		var raw_cb = terrain_cb.get_meta("carved_bunker_polys")
		if raw_cb is Array:
			for bp in (raw_cb as Array):
				if bp is PackedVector2Array and (bp as PackedVector2Array).size() >= 3:
					polygons.append(bp as PackedVector2Array)
		if not polygons.is_empty():
			return polygons
	var hf_bunkers := scene_root.get_node_or_null("HighFidelityBunkers")
	if hf_bunkers != null:
		for ch in hf_bunkers.get_children():
			if ch.has_meta("boundary_polygon"):
				var bp = ch.get_meta("boundary_polygon")
				if bp is PackedVector2Array and (bp as PackedVector2Array).size() >= 4:
					polygons.append(bp as PackedVector2Array)
	if polygons.is_empty():
		for child in scene_root.find_children("*", "CollisionObject3D", true, false):
			var cname := child.name.to_lower()
			var is_bunk := (cname.begins_with("bunker") or cname.contains("bunker") or bool(child.get_meta("is_sand", false)) or int(child.get_meta("surface_type", -1)) == 5) and not bool(child.get_meta("is_water", false)) and not cname.contains("terrain") and not cname.contains("rough")
			if not is_bunk:
				continue
			var xform: Transform3D = child.global_transform if child.is_inside_tree() else (child as Node3D).transform
			if child.has_meta("boundary_polygon"):
				var bp = child.get_meta("boundary_polygon")
				if bp is PackedVector2Array and (bp as PackedVector2Array).size() >= 4:
					var wpoly := PackedVector2Array()
					for pt in bp:
						var wp := xform * Vector3(pt.x, 0.0, pt.y)
						wpoly.append(Vector2(wp.x, wp.z))
					polygons.append(wpoly)
					continue
			for sub in child.get_children():
				if sub is CollisionPolygon3D and (sub as CollisionPolygon3D).polygon.size() >= 3:
					var cp := sub as CollisionPolygon3D
					var wpoly := PackedVector2Array()
					for pt in cp.polygon:
						var wp := xform * (cp.transform * Vector3(pt.x, 0.0, pt.y))
						wpoly.append(Vector2(wp.x, wp.z))
					polygons.append(wpoly)
				elif sub is CollisionShape3D and (sub as CollisionShape3D).shape != null:
					var cs := sub as CollisionShape3D
					if cs.shape is ConcavePolygonShape3D:
						var faces := (cs.shape as ConcavePolygonShape3D).get_faces()
						var boundary := CourseDetailEnhancer._extract_boundary_polygon_from_faces(faces, xform * cs.transform)
						if boundary.size() >= 4:
							polygons.append(boundary)
						else:
							var wpts := PackedVector2Array()
							for f in faces:
								var wp := xform * (cs.transform * f)
								wpts.append(Vector2(wp.x, wp.z))
							if wpts.size() >= 4:
								var hull := Geometry2D.convex_hull(wpts)
								if hull.size() > 3 and hull[hull.size() - 1].is_equal_approx(hull[0]):
									hull.remove_at(hull.size() - 1)
								if hull.size() >= 4:
									polygons.append(hull)
					elif cs.shape is ConvexPolygonShape3D:
						var wpts := PackedVector2Array()
						for p in (cs.shape as ConvexPolygonShape3D).points:
							var wp := xform * (cs.transform * p)
							wpts.append(Vector2(wp.x, wp.z))
						if wpts.size() >= 4:
							var hull := Geometry2D.convex_hull(wpts)
							if hull.size() > 3 and hull[hull.size() - 1].is_equal_approx(hull[0]):
								hull.remove_at(hull.size() - 1)
							if hull.size() >= 4:
								polygons.append(hull)
	return polygons


static func ensure_ultra_bunkers(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	# Phase 1: True terrain-carved 3D concave bunkers + BunkerLipStrips eliminate floating sticker meshes
	var terrain_ub := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain_ub != null and bool(terrain_ub.get_meta("carved_bunkers_v2", false)):
		var old_ub := scene_root.get_node_or_null("UltraBunkers") as Node3D
		if old_ub != null:
			old_ub.visible = false
		return null
	var existing := scene_root.get_node_or_null("UltraBunkers") as Node3D
	if existing != null and existing.get_child_count() > 0:
		return existing
	if existing != null:
		existing.queue_free()

	var polygons := _collect_bunker_polygons(scene_root)
	if polygons.is_empty():
		return null

	# Smooth sharp 2m-grid bunker rim angles on UnifiedTerrain at runtime so ground mounds roll organically
	_smooth_terrain_around_bunkers(scene_root, polygons)
	var height_info := get_cached_terrain_height_lookup(scene_root)
	var bunker_mat := _create_ultra_bunker_material(scene_root)

	var container := Node3D.new()
	container.name = "UltraBunkers"
	container.visible = false

	var lip_transforms: Array[Transform3D] = []
	var lip_customs: Array[Color] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 10051012

	var built_idx := 0
	for raw_poly in polygons:
		var smooth_poly := _chaikin_smooth_closed_polygon(raw_poly, 4)
		if smooth_poly.size() < 6:
			continue
		# Ensure CCW orientation in XZ so inward normals (-e.y, e.x) always point into the bunker
		if _signed_area_2d(smooth_poly) < 0.0:
			smooth_poly.reverse()

		var b_mesh := _create_ultra_bunker_mesh(smooth_poly, height_info, lip_transforms, lip_customs, rng)
		if b_mesh == null:
			continue
		b_mesh.surface_set_material(0, bunker_mat)

		var mi := MeshInstance3D.new()
		mi.name = "UltraBunker_%d" % built_idx
		mi.mesh = b_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = 440.0
		mi.visibility_range_end_margin = 30.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		container.add_child(mi)
		if persist_for_save:
			mi.owner = scene_root
		built_idx += 1

	container.set_meta("_lip_transforms", lip_transforms)
	container.set_meta("_lip_customs", lip_customs)
	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


## Builds node `UltraBunkerLipGrass` (Ultra-only): a MultiMesh ring of leaning overhanging
## rough/fescue tufts hugging bunker rim polygons so bunkers have authentic shaggy turf lips.
static func ensure_ultra_bunker_lip_grass(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	var existing := scene_root.get_node_or_null("UltraBunkerLipGrass") as Node3D
	if existing != null:
		return existing

	var lip_transforms: Array[Transform3D] = []
	var lip_customs: Array[Color] = []

	var ultra_bunkers := scene_root.get_node_or_null("UltraBunkers") as Node3D
	if ultra_bunkers != null and ultra_bunkers.has_meta("_lip_transforms") and ultra_bunkers.has_meta("_lip_customs"):
		var cached_xf = ultra_bunkers.get_meta("_lip_transforms")
		var cached_cu = ultra_bunkers.get_meta("_lip_customs")
		if cached_xf is Array and cached_cu is Array:
			for xf in cached_xf:
				lip_transforms.append(xf)
			for cu in cached_cu:
				lip_customs.append(cu)

	if lip_transforms.is_empty():
		var polygons := _collect_bunker_polygons(scene_root)
		if polygons.is_empty():
			return null
		var filter_aabbs: Array[Rect2] = []
		for rp in polygons:
			if rp.size() < 3:
				continue
			var mn := rp[0]
			var mx := rp[0]
			for pt in rp:
				mn.x = minf(mn.x, pt.x); mn.y = minf(mn.y, pt.y)
				mx.x = maxf(mx.x, pt.x); mx.y = maxf(mx.y, pt.y)
			filter_aabbs.append(Rect2(mn - Vector2(4.0, 4.0), (mx - mn) + Vector2(8.0, 8.0)))
		var base_hi := get_cached_terrain_height_lookup(scene_root)
		var tri_hi := CourseDetailEnhancer._build_terrain_triangle_lookup(scene_root, filter_aabbs, base_hi)
		var sdf_ctx := _load_bunker_lip_sdf_context(scene_root)
		var rng := RandomNumberGenerator.new()
		rng.seed = 10051012
		for raw_poly in polygons:
			var smooth_poly := _build_smooth_sdf_bunker_contour(raw_poly, sdf_ctx)
			var n := smooth_poly.size()
			if n < 6:
				continue
			for i in range(n):
				var prev := smooth_poly[(i - 1 + n) % n]
				var p := smooth_poly[i]
				var next := smooth_poly[(i + 1) % n]
				var e1 := (p - prev).normalized()
				var e2 := (next - p).normalized()
				var idir := (Vector2(-e1.y, e1.x) + Vector2(-e2.y, e2.x)).normalized()
				if idir.length_squared() < 0.0001:
					idir = Vector2(-e1.y, e1.x)
				var edge_len := p.distance_to(next)
				var tuft_steps := maxi(1, int(floor(edge_len / 0.28)))
				if edge_len < 0.28 and (i % 2) != 0:
					continue
				for ts in range(tuft_steps):
					var frac := (float(ts) + rng.randf_range(0.15, 0.85)) / float(tuft_steps)
					# Root cleanly on the outer rolled shoulder (0.12..0.30m outside lip crest), zero floating!
					var gp2 := p.lerp(next, frac) - idir * rng.randf_range(0.12, 0.30)
					var gy := CourseDetailEnhancer._sample_height(gp2.x, gp2.y, tri_hi, 0.0) - 0.01
					var lean_axis := Vector3(-idir.y, 0.0, idir.x).normalized()
					var lean_basis := Basis(lean_axis, rng.randf_range(0.18, 0.34)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
					var sc := rng.randf_range(0.80, 1.15)
					lip_transforms.append(Transform3D(lean_basis.scaled(Vector3(sc, sc * rng.randf_range(0.75, 1.05), sc)), Vector3(gp2.x, gy, gp2.y)))
					lip_customs.append(Color(rng.randf_range(0.92, 1.06), rng.randf_range(0.94, 1.05), rng.randf_range(0.88, 1.02), rng.randf_range(0.05, 0.99)))

	if lip_transforms.is_empty():
		return null

	var g_shader := load("res://Courses/Environments/shaders/grass_blades_ultra.gdshader") as Shader
	var tuft_mesh: ArrayMesh = UltraFidelityGrassScript.create_ultra_tussock_mesh(24, 0.30, 0.13, 0.26, 0.013, 0.125, 0, 0)
	if g_shader == null or tuft_mesh == null:
		return null

	var g_mat := ShaderMaterial.new()
	g_mat.shader = g_shader
	g_mat.set_shader_parameter("root_color", Color(0.10, 0.175, 0.06))
	g_mat.set_shader_parameter("mid_color", Color(0.175, 0.275, 0.10))
	g_mat.set_shader_parameter("tip_color", Color(0.26, 0.34, 0.13))
	g_mat.set_shader_parameter("straw_tip_color", Color(0.42, 0.38, 0.19))
	g_mat.set_shader_parameter("straw_patch_influence", 0.30)
	g_mat.set_shader_parameter("dry_tip_amount", 0.24)
	g_mat.set_shader_parameter("backlight_color", Color(0.36, 0.54, 0.18))
	g_mat.set_shader_parameter("backlight_strength", 0.52)
	g_mat.set_shader_parameter("wind_strength", 0.018)
	g_mat.set_shader_parameter("fade_start_distance", 85.0)
	g_mat.set_shader_parameter("max_render_distance", 135.0)
	g_mat.set_shader_parameter("seed_stalk_probability", 0.0)
	g_mat.set_shader_parameter("wildflower_probability", 0.0)
	if ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_macro_lut.png"):
		g_mat.set_shader_parameter("noise_macro_lut", load("res://Courses/Environments/ultra/luts/noise_macro_lut.png"))
	g_mat.set_shader_parameter("use_splat_mask", false)
	g_mat.set_shader_parameter("sun_direction", _find_sun_direction(scene_root))
	tuft_mesh.surface_set_material(0, g_mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = tuft_mesh
	mm.instance_count = lip_transforms.size()
	for i in range(lip_transforms.size()):
		mm.set_instance_transform(i, lip_transforms[i])
		mm.set_instance_custom_data(i, lip_customs[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "UltraBunkerLipGrass"
	mmi.visible = false
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 140.0
	mmi.visibility_range_end_margin = 18.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	scene_root.add_child(mmi)
	if persist_for_save:
		mmi.owner = scene_root
	return mmi


static func _create_ultra_bunker_material(scene_root: Node = null) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://Courses/Environments/shaders/bunker_ultra.gdshader") as Shader
	var sand_t := "res://Courses/Textures/sand_albedo.png"
	var sand_n := "res://Courses/Textures/sand_normal.png"
	var rough_t := "res://Courses/Textures/grass_rough_albedo.png"
	var rough_n := "res://Courses/Textures/grass_rough_normal.png"
	if ResourceLoader.exists(sand_t):
		mat.set_shader_parameter("tex_sand", load(sand_t))
	if ResourceLoader.exists(sand_n):
		mat.set_shader_parameter("normal_sand", load(sand_n))
	if ResourceLoader.exists(rough_t):
		mat.set_shader_parameter("tex_rough", load(rough_t))
	if ResourceLoader.exists(rough_n):
		mat.set_shader_parameter("normal_rough", load(rough_n))
	MobilePerformance.bind_ultra_noise_luts(mat)
	var use_v2 := MobilePerformance.is_hyperreal_turf_sand_requested()
	var sand_tint := MobilePerformance._get_biome_sand_tint(scene_root)
	mat.set_shader_parameter("hyperreal_turf_v2", 1.0 if use_v2 else 0.0)
	mat.set_shader_parameter("biome_sand_tint", sand_tint)
	if not MobilePerformance.is_mobile():
		var pack_sand: Dictionary = {}
		if use_v2:
			pack_sand = MobilePerformance._load_v2_sand_set()
		if pack_sand.is_empty():
			var pack_script = load("res://Utils/DLC/ultra_pack_manager.gd")
			if pack_script != null and bool(pack_script.is_pack_mounted()):
				pack_sand = pack_script.load_pbr_material_set("bunker_silica_white")
		if not pack_sand.is_empty():
			mat.set_shader_parameter("tex_sand", pack_sand["albedo"])
			mat.set_shader_parameter("normal_sand", pack_sand["normal"])
			mat.set_shader_parameter("orm_sand", pack_sand["orm"])
			mat.set_shader_parameter("has_orm_sand", true)
			mat.set_shader_parameter("pom_depth_sand", float(pack_sand["pom_depth"]))
	return mat


static func _resample_closed_polygon_uniform(poly: PackedVector2Array, step_m: float, min_pts: int = 24, max_pts: int = 640) -> PackedVector2Array:
	var n := poly.size()
	if n < 3:
		return poly
	var cum := PackedFloat32Array()
	cum.resize(n + 1)
	cum[0] = 0.0
	for i in range(n):
		cum[i + 1] = cum[i] + poly[i].distance_to(poly[(i + 1) % n])
	var total := cum[n]
	if total < 0.5:
		return poly
	var count := clampi(int(round(total / maxf(step_m, 0.15))), min_pts, max_pts)
	var out := PackedVector2Array()
	out.resize(count)
	var seg := 0
	for i in range(count):
		var target := (float(i) / float(count)) * total
		while seg < n - 1 and cum[seg + 1] < target:
			seg += 1
		var seg_len := maxf(cum[seg + 1] - cum[seg], 1e-6)
		var t := clampf((target - cum[seg]) / seg_len, 0.0, 1.0)
		out[i] = poly[seg].lerp(poly[(seg + 1) % n], t)
	return out


static func _taubin_smooth_closed_polygon(poly: PackedVector2Array, iterations: int = 8, lam: float = 0.45, mu: float = -0.47) -> PackedVector2Array:
	var n := poly.size()
	if n < 4:
		return poly
	var cur := poly.duplicate()
	var tmp := PackedVector2Array()
	tmp.resize(n)
	for _it in range(iterations):
		for phase in [lam, mu]:
			var k: float = float(phase)
			for i in range(n):
				var p_prev := cur[(i - 1 + n) % n]
				var p_cur := cur[i]
				var p_next := cur[(i + 1) % n]
				var avg := (p_prev + p_next) * 0.5
				tmp[i] = p_cur + (avg - p_cur) * k
			var swap := cur
			cur = tmp
			tmp = swap
	return cur


static func _load_bunker_lip_sdf_context(scene_root: Node) -> Dictionary:
	var ctx := { "valid": false }
	if scene_root == null:
		return ctx
	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null:
		return ctx
	var sm := terrain.material_override as ShaderMaterial
	if sm == null and terrain.mesh.get_surface_count() > 0:
		sm = terrain.mesh.surface_get_material(0) as ShaderMaterial
	if sm == null:
		return ctx
	var sa_tex := sm.get_shader_parameter("sdf_agronomy_a") as Texture2D
	if sa_tex == null:
		return ctx
	var sa_img := sa_tex.get_image()
	if sa_img == null or sa_img.is_empty():
		return ctx
	if sa_img.is_compressed():
		sa_img = sa_img.duplicate()
		sa_img.decompress()
	var aabb := terrain.mesh.get_aabb()
	var xf := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
	ctx["valid"] = true
	ctx["sa_img"] = sa_img
	ctx["min_x"] = xf.origin.x + aabb.position.x
	ctx["min_z"] = xf.origin.z + aabb.position.z
	ctx["size_x"] = maxf(aabb.size.x, 1.0)
	ctx["size_z"] = maxf(aabb.size.z, 1.0)
	var cb = sm.get_shader_parameter("sdf_clipmap_bounds")
	var sc_tex := sm.get_shader_parameter("sdf_clipmap_a") as Texture2D
	if cb is Vector4 and sc_tex != null and (cb as Vector4).z > 1.0:
		var sc_img := sc_tex.get_image()
		if sc_img != null and not sc_img.is_empty():
			if sc_img.is_compressed():
				sc_img = sc_img.duplicate()
				sc_img.decompress()
			ctx["sc_img"] = sc_img
			ctx["clip_bounds"] = cb as Vector4
	return ctx


static func _sample_sdf_bunk_m(wx: float, wz: float, ctx: Dictionary) -> float:
	if not bool(ctx.get("valid", false)):
		return 0.0
	if ctx.has("sc_img") and ctx.has("clip_bounds"):
		var cb: Vector4 = ctx["clip_bounds"]
		var cuv_x := (wx - cb.x) / maxf(cb.z, 1.0)
		var cuv_z := (wz - cb.y) / maxf(cb.w, 1.0)
		if cuv_x > 0.02 and cuv_x < 0.98 and cuv_z > 0.02 and cuv_z < 0.98:
			var sc: Image = ctx["sc_img"]
			var fx := cuv_x * float(sc.get_width() - 1)
			var fz := cuv_z * float(sc.get_height() - 1)
			var x0 := clampi(int(floor(fx)), 0, sc.get_width() - 2)
			var z0 := clampi(int(floor(fz)), 0, sc.get_height() - 2)
			var tx := fx - float(x0)
			var tz := fz - float(z0)
			var b00 := sc.get_pixel(x0, z0).b
			var b10 := sc.get_pixel(x0 + 1, z0).b
			var b01 := sc.get_pixel(x0, z0 + 1).b
			var b11 := sc.get_pixel(x0 + 1, z0 + 1).b
			return (lerpf(lerpf(b00, b10, tx), lerpf(b01, b11, tx), tz) - 0.5) * 8.0
	var sa: Image = ctx["sa_img"]
	var u := clampf((wx - float(ctx["min_x"])) / float(ctx["size_x"]), 0.0, 1.0)
	var v := clampf((wz - float(ctx["min_z"])) / float(ctx["size_z"]), 0.0, 1.0)
	var fx2 := u * float(sa.get_width() - 1)
	var fz2 := v * float(sa.get_height() - 1)
	var sx0 := clampi(int(floor(fx2)), 0, sa.get_width() - 2)
	var sz0 := clampi(int(floor(fz2)), 0, sa.get_height() - 2)
	var stx := fx2 - float(sx0)
	var stz := fz2 - float(sz0)
	var s00 := sa.get_pixel(sx0, sz0).b
	var s10 := sa.get_pixel(sx0 + 1, sz0).b
	var s01 := sa.get_pixel(sx0, sz0 + 1).b
	var s11 := sa.get_pixel(sx0 + 1, sz0 + 1).b
	return (lerpf(lerpf(s00, s10, stx), lerpf(s01, s11, stx), stz) - 0.5) * 8.0


static func _snap_contour_to_sdf_zero(pts: PackedVector2Array, orig_pts: PackedVector2Array, ctx: Dictionary, iters: int, gain: float, max_total_disp: float) -> PackedVector2Array:
	if not bool(ctx.get("valid", false)):
		return pts
	var out := pts.duplicate()
	var eps := 0.25
	for _it in range(iters):
		for i in range(out.size()):
			var p := out[i]
			var sd := _sample_sdf_bunk_m(p.x, p.y, ctx)
			if absf(sd) < 0.015:
				continue
			var gx := _sample_sdf_bunk_m(p.x + eps, p.y, ctx) - _sample_sdf_bunk_m(p.x - eps, p.y, ctx)
			var gz := _sample_sdf_bunk_m(p.x, p.y + eps, ctx) - _sample_sdf_bunk_m(p.x, p.y - eps, ctx)
			var grad := Vector2(gx, gz)
			var glen := grad.length()
			if glen < 0.05:
				continue
			var step := clampf(-sd * gain, -0.25, 0.25)
			var cand := p + (grad / glen) * step
			var delta := cand - orig_pts[i]
			if delta.length() > max_total_disp:
				cand = orig_pts[i] + delta.normalized() * max_total_disp
			out[i] = cand
	return out


static func _build_smooth_sdf_bunker_contour(raw_poly: PackedVector2Array, sdf_ctx: Dictionary) -> PackedVector2Array:
	var work := raw_poly.duplicate()
	if _signed_area_2d(work) < 0.0:
		work.reverse()
	var resampled := _resample_closed_polygon_uniform(work, 0.30, 24, 640)
	if resampled.size() < 4:
		return resampled
	var orig := resampled.duplicate()
	var snapped := _snap_contour_to_sdf_zero(resampled, orig, sdf_ctx, 4, 0.65, 0.90)
	var smoothed := _taubin_smooth_closed_polygon(snapped, 8, 0.45, -0.47)
	snapped = _snap_contour_to_sdf_zero(smoothed, orig, sdf_ctx, 1, 0.35, 0.90)
	smoothed = _taubin_smooth_closed_polygon(snapped, 2, 0.45, -0.47)
	if _signed_area_2d(smoothed) < 0.0:
		smoothed.reverse()
	return smoothed


static func _collect_green_centers_2d(scene_root: Node) -> Array[Vector2]:
	var greens: Array[Vector2] = []
	if scene_root == null:
		return greens
	var course_dir := str(scene_root.get_meta("course_dir", ""))
	if not course_dir.is_empty():
		var jpath := course_dir.path_join("course.json")
		if FileAccess.file_exists(jpath):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(jpath))
			if parsed is Dictionary and (parsed as Dictionary).has("Hole Info"):
				var hi: Dictionary = (parsed as Dictionary)["Hole Info"]
				for hk in hi.keys():
					var hd = hi[hk]
					if hd is Dictionary and (hd as Dictionary).has("Hole Location"):
						var hl = (hd as Dictionary)["Hole Location"]
						if hl is Array and (hl as Array).size() >= 2:
							greens.append(Vector2(float(hl[0]), float(hl[1])))
	return greens


static func _build_smooth_bunker_lip_mesh_6ring(smooth: PackedVector2Array, tri_hi: Dictionary, green_centers: Array[Vector2], lip_mat: Material) -> ArrayMesh:
	var n := smooth.size()
	if n < 6:
		return null
	var centroid := Vector2.ZERO
	for p in smooth:
		centroid += p
	centroid /= float(n)

	var min_green_d := INF
	var flash_dir := Vector2(0.0, -1.0)
	for gc in green_centers:
		var d := centroid.distance_to(gc)
		if d < min_green_d:
			min_green_d = d
			flash_dir = (gc - centroid).normalized()
	var is_greenside := min_green_d < 42.0

	var in_dirs := PackedVector2Array()
	in_dirs.resize(n)
	var kappa := PackedFloat32Array()
	kappa.resize(n)
	for i in range(n):
		var prev := smooth[(i - 1 + n) % n]
		var curr := smooth[i]
		var next := smooth[(i + 1) % n]
		var e1_raw := curr - prev
		var e2_raw := next - curr
		var l1 := maxf(e1_raw.length(), 1e-4)
		var l2 := maxf(e2_raw.length(), 1e-4)
		var e1 := e1_raw / l1
		var e2 := e2_raw / l2
		var n_avg := Vector2(-e1.y - e2.y, e1.x + e2.x)
		in_dirs[i] = n_avg.normalized() if n_avg.length_squared() > 1e-4 else Vector2(-e1.y, e1.x)
		var cross_z := e1.x * e2.y - e1.y * e2.x
		var dot_e := clampf(e1.dot(e2), -1.0, 1.0)
		kappa[i] = atan2(cross_z, dot_e) / maxf((l1 + l2) * 0.5, 0.15)
	for _pass in range(2):
		var ns := PackedVector2Array()
		ns.resize(n)
		for i in range(n):
			var v := in_dirs[(i - 1 + n) % n] + in_dirs[i] * 2.0 + in_dirs[(i + 1) % n]
			ns[i] = v.normalized() if v.length_squared() > 1e-4 else in_dirs[i]
		in_dirs = ns

	const RINGS := 6
	var ring_cols: Array[Color] = [
		Color(1.00, 0.00, 0.00, 1.0), # 0: outer turf skirt
		Color(0.96, 0.04, 0.00, 1.0), # 1: outer rolled shoulder
		Color(0.86, 0.14, 0.00, 1.0), # 2: rounded brow crest
		Color(0.55, 0.38, 0.07, 1.0), # 3: rounded bullnose nose
		Color(0.10, 0.42, 0.48, 1.0), # 4: sloped sand-loam transition
		Color(0.00, 0.06, 0.94, 1.0), # 5: sand anchor skirt
	]

	var ring_pts: Array = []
	var ring_ty: Array = []
	var y_edges := PackedFloat32Array()
	y_edges.resize(n)
	for _r in range(RINGS):
		var vp := PackedVector3Array(); vp.resize(n); ring_pts.append(vp)
		var tp := PackedFloat32Array(); tp.resize(n); ring_ty.append(tp)

	for i in range(n):
		var curr := smooth[i]
		var idir := in_dirs[i]
		var abs_k := maxf(absf(kappa[i]), 0.15)
		var max_off := 0.42 / abs_k
		var flash_side := clampf((curr - centroid).normalized().dot(flash_dir) * 0.5 + 0.5, 0.0, 1.0)
		var lip_ramp := clampf((flash_side - 0.10) / 0.28, 0.0, 1.0)
		lip_ramp = lip_ramp * lip_ramp * (3.0 - 2.0 * lip_ramp)
		var brow := lerpf(0.042, 0.095 if is_greenside else 0.078, lip_ramp)

		var p0 := curr - idir * minf(0.44, max_off)
		var p1 := curr - idir * minf(0.16, max_off)
		var p2 := curr + idir * minf(0.03, max_off)
		var p3 := curr + idir * minf(0.11, max_off)
		var p4 := curr + idir * minf(0.19, max_off)
		var p5 := curr + idir * minf(0.36, max_off)
		var p2_arr: Array[Vector2] = [p0, p1, p2, p3, p4, p5]

		var y_edge := CourseDetailEnhancer._sample_height(curr.x, curr.y, tri_hi, 0.0)
		y_edges[i] = y_edge
		var tys := PackedFloat32Array(); tys.resize(RINGS)
		for r in range(RINGS):
			tys[r] = CourseDetailEnhancer._sample_height(p2_arr[r].x, p2_arr[r].y, tri_hi, y_edge)
			var ty_arr: PackedFloat32Array = ring_ty[r]
			ty_arr[i] = tys[r]
			ring_ty[r] = ty_arr

		var y2 := maxf(y_edge, tys[2]) + brow
		var ys: Array[float] = [
			tys[0] - 0.015,
			tys[1] + brow * 0.42,
			y2,
			maxf(tys[3] + 0.015, y2 - brow * 0.55),
			tys[4] + 0.008,
			tys[5] - 0.110,
		]
		for r in range(RINGS):
			var rp_arr: PackedVector3Array = ring_pts[r]
			rp_arr[i] = Vector3(p2_arr[r].x, ys[r], p2_arr[r].y)
			ring_pts[r] = rp_arr

	# 5-pass closed-loop vertical Gaussian smoothing across all rings
	for _pass in range(5):
		for r in range(RINGS):
			var arr_r: PackedVector3Array = ring_pts[r]
			var ys := PackedFloat32Array(); ys.resize(n)
			for i in range(n):
				ys[i] = (arr_r[(i - 1 + n) % n].y + arr_r[i].y * 2.0 + arr_r[(i + 1) % n].y) * 0.25
			for i in range(n):
				var v := arr_r[i]
				arr_r[i] = Vector3(v.x, ys[i], v.z)
			ring_pts[r] = arr_r

	# Enforce guaranteed above-terrain clearance on rolled brow/nose rings
	for i in range(n):
		var a1: PackedVector3Array = ring_pts[1]
		var a2: PackedVector3Array = ring_pts[2]
		var a3: PackedVector3Array = ring_pts[3]
		var ty1 := (ring_ty[1] as PackedFloat32Array)[i]
		var ty2 := (ring_ty[2] as PackedFloat32Array)[i]
		var ty3 := (ring_ty[3] as PackedFloat32Array)[i]
		a1[i] = Vector3(a1[i].x, maxf(a1[i].y, ty1 + 0.014), a1[i].z)
		a2[i] = Vector3(a2[i].x, maxf(a2[i].y, maxf(y_edges[i], ty2) + 0.036), a2[i].z)
		a3[i] = Vector3(a3[i].x, maxf(a3[i].y, ty3 + 0.010), a3[i].z)
		ring_pts[1] = a1; ring_pts[2] = a2; ring_pts[3] = a3

	# 2 final gentle vertical smoothing passes + crest floor guard
	for _pass in range(2):
		for r in range(RINGS):
			var arr_r: PackedVector3Array = ring_pts[r]
			var ys := PackedFloat32Array(); ys.resize(n)
			for i in range(n):
				ys[i] = (arr_r[(i - 1 + n) % n].y + arr_r[i].y * 2.0 + arr_r[(i + 1) % n].y) * 0.25
			for i in range(n):
				var v := arr_r[i]
				arr_r[i] = Vector3(v.x, ys[i], v.z)
			ring_pts[r] = arr_r
	for i in range(n):
		var a2: PackedVector3Array = ring_pts[2]
		var ty2 := (ring_ty[2] as PackedFloat32Array)[i]
		a2[i] = Vector3(a2[i].x, maxf(a2[i].y, maxf(y_edges[i], ty2) + 0.028), a2[i].z)
		ring_pts[2] = a2

	var total_v := n * RINGS
	var verts := PackedVector3Array(); verts.resize(total_v)
	var norms := PackedVector3Array(); norms.resize(total_v)
	var cols := PackedColorArray(); cols.resize(total_v)
	for i in range(n):
		var base := i * RINGS
		for r in range(RINGS):
			verts[base + r] = (ring_pts[r] as PackedVector3Array)[i]
			norms[base + r] = Vector3.ZERO
			cols[base + r] = ring_cols[r]

	var indices := PackedInt32Array()
	indices.resize(n * (RINGS - 1) * 6)
	var wi := 0
	for i in range(n):
		var ni := (i + 1) % n
		var a0 := i * RINGS
		var b0 := ni * RINGS
		for r in range(RINGS - 1):
			var a := a0 + r
			var b := b0 + r
			var c := a0 + r + 1
			var d := b0 + r + 1
			indices[wi + 0] = a; indices[wi + 1] = c; indices[wi + 2] = b
			indices[wi + 3] = b; indices[wi + 4] = c; indices[wi + 5] = d
			wi += 6
			var n1 := (verts[c] - verts[a]).cross(verts[b] - verts[a])
			var n2 := (verts[c] - verts[b]).cross(verts[d] - verts[b])
			norms[a] += n1; norms[c] += n1; norms[b] += n1
			norms[b] += n2; norms[c] += n2; norms[d] += n2

	for k in range(total_v):
		var nl := norms[k].length()
		norms[k] = (norms[k] / nl) if nl > 1e-6 else Vector3.UP

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if lip_mat != null:
		mesh.surface_set_material(0, lip_mat)
	return mesh


## Runtime upgrade for saved BunkerLipStrips meshes: rebuilds smooth 360° SDF-locked
## 6-ring Taubin-smoothed rolled-sod lips for Hyperreal (v2), caching original v1 meshes
## so toggling back to Classic (v1) restores them cleanly.
static func upgrade_bunker_lip_strips_v2(scene_root: Node, use_v2: bool) -> void:
	if scene_root == null:
		return
	var lips := scene_root.find_child("BunkerLipStrips", true, false) as Node3D
	if lips == null or lips.get_child_count() == 0:
		return

	if not use_v2:
		if not bool(lips.get_meta("v2_lips_active", false)):
			return
		for ch in lips.get_children():
			var mi := ch as MeshInstance3D
			if mi != null and mi.has_meta("orig_v1_lip_mesh"):
				var orig_m = mi.get_meta("orig_v1_lip_mesh")
				if orig_m is Mesh:
					mi.mesh = orig_m as Mesh
		lips.set_meta("v2_lips_active", false)
		return

	if bool(lips.get_meta("v2_lips_active", false)):
		return

	var polygons := _collect_bunker_polygons(scene_root)
	if polygons.is_empty():
		return

	var lip_children: Array[MeshInstance3D] = []
	var shared_mat: Material = null
	for ch in lips.get_children():
		var mi := ch as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		if not mi.has_meta("orig_v1_lip_mesh"):
			mi.set_meta("orig_v1_lip_mesh", mi.mesh)
		if shared_mat == null:
			shared_mat = mi.material_override if mi.material_override != null else mi.mesh.surface_get_material(0)
		lip_children.append(mi)
	if lip_children.is_empty():
		return

	var filter_aabbs: Array[Rect2] = []
	for rp in polygons:
		if rp.size() < 3:
			continue
		var mn := rp[0]; var mx := rp[0]
		for pt in rp:
			mn.x = minf(mn.x, pt.x); mn.y = minf(mn.y, pt.y)
			mx.x = maxf(mx.x, pt.x); mx.y = maxf(mx.y, pt.y)
		filter_aabbs.append(Rect2(mn - Vector2(5.0, 5.0), (mx - mn) + Vector2(10.0, 10.0)))

	var base_hi := get_cached_terrain_height_lookup(scene_root)
	var tri_hi := CourseDetailEnhancer._build_terrain_triangle_lookup(scene_root, filter_aabbs, base_hi)
	var sdf_ctx := _load_bunker_lip_sdf_context(scene_root)
	var green_centers := _collect_green_centers_2d(scene_root)

	var child_centers: Array[Vector2] = []
	for mi in lip_children:
		var bb := (mi.get_meta("orig_v1_lip_mesh") as Mesh).get_aabb()
		var c3 := (mi.global_transform if mi.is_inside_tree() else mi.transform) * (bb.position + bb.size * 0.5)
		child_centers.append(Vector2(c3.x, c3.z))
	var child_used := PackedByteArray(); child_used.resize(lip_children.size()); child_used.fill(0)

	var upgraded := 0
	for raw_poly in polygons:
		if raw_poly.size() < 3:
			continue
		var smooth := _build_smooth_sdf_bunker_contour(raw_poly, sdf_ctx)
		if smooth.size() < 6:
			continue
		var pc := Vector2.ZERO
		for pt in smooth:
			pc += pt
		pc /= float(smooth.size())

		var best_idx := -1
		var best_d := INF
		for ci in range(lip_children.size()):
			if child_used[ci] != 0:
				continue
			var d := pc.distance_to(child_centers[ci])
			if d < best_d:
				best_d = d
				best_idx = ci
		if best_idx < 0:
			continue
		child_used[best_idx] = 1

		var smooth_mesh := _build_smooth_bunker_lip_mesh_6ring(smooth, tri_hi, green_centers, shared_mat)
		if smooth_mesh != null:
			lip_children[best_idx].mesh = smooth_mesh
			lip_children[best_idx].material_override = null
			upgraded += 1

	if upgraded > 0:
		lips.set_meta("v2_lips_active", true)


static func _signed_area_2d(poly: PackedVector2Array) -> float:
	var area := 0.0
	var n := poly.size()
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	return area * 0.5


static func _chaikin_smooth_closed_polygon(poly: PackedVector2Array, iterations: int) -> PackedVector2Array:
	var cur := PackedVector2Array()
	# First remove consecutive duplicate or near-zero vertices
	for i in range(poly.size()):
		var p := poly[i]
		if cur.is_empty() or p.distance_squared_to(cur[cur.size() - 1]) > 0.04:
			cur.append(p)
	if cur.size() >= 2 and cur[0].distance_squared_to(cur[cur.size() - 1]) < 0.04:
		cur.remove_at(cur.size() - 1)
	if cur.size() < 4:
		return cur

	for _it in range(iterations):
		var next := PackedVector2Array()
		var n := cur.size()
		for i in range(n):
			var p0 := cur[i]
			var p1 := cur[(i + 1) % n]
			var d := p0.distance_to(p1)
			if d < 0.22:
				next.append(p0)
			else:
				next.append(p0.lerp(p1, 0.25))
				next.append(p0.lerp(p1, 0.75))
		cur = next
		if cur.size() > 360:
			break

	# Two gentle Laplacian corner-rounding passes eliminate any residual sharp polygon angles
	for _lp in range(2):
		var n := cur.size()
		if n < 6:
			break
		var smoothed := PackedVector2Array()
		smoothed.resize(n)
		for i in range(n):
			var prev := cur[(i - 1 + n) % n]
			var curr := cur[i]
			var nxt := cur[(i + 1) % n]
			smoothed[i] = curr.lerp((prev + nxt) * 0.5, 0.36)
		cur = smoothed
	return cur


static func _create_ultra_bunker_mesh(
	poly: PackedVector2Array,
	height_info: Dictionary,
	lip_transforms: Array[Transform3D],
	lip_customs: Array[Color],
	rng: RandomNumberGenerator
) -> ArrayMesh:
	var n := poly.size()
	if n < 6:
		return null

	var in_dirs := PackedVector2Array()
	in_dirs.resize(n)
	for i in range(n):
		var prev := poly[(i - 1 + n) % n]
		var curr := poly[i]
		var next := poly[(i + 1) % n]
		var e1 := (curr - prev).normalized()
		var e2 := (next - curr).normalized()
		var n1 := Vector2(-e1.y, e1.x)
		var n2 := Vector2(-e2.y, e2.x)
		var s := n1 + n2
		in_dirs[i] = s.normalized() if s.length_squared() > 0.0001 else n1

	# Smooth inward normals across neighboring vertices so offset rings flow organically without kinks
	for _np in range(3):
		var next_dirs := PackedVector2Array()
		next_dirs.resize(n)
		for i in range(n):
			var d_avg := in_dirs[(i - 1 + n) % n] + in_dirs[i] * 2.0 + in_dirs[(i + 1) % n]
			next_dirs[i] = d_avg.normalized() if d_avg.length_squared() > 0.0001 else in_dirs[i]
		in_dirs = next_dirs

	# 6-ring smooth rolling grass berm -> rounded brow -> gentle curved lip -> concave sand basin
	var r_outer := PackedVector3Array()
	var r_berm := PackedVector3Array()
	var r_crest := PackedVector3Array()
	var r_lip_top := PackedVector3Array()
	var r_lip_bot := PackedVector3Array()
	var r_sand := PackedVector3Array()
	var sand_poly_2d := PackedVector2Array()
	r_outer.resize(n)
	r_berm.resize(n)
	r_crest.resize(n)
	r_lip_top.resize(n)
	r_lip_bot.resize(n)
	r_sand.resize(n)
	sand_poly_2d.resize(n)

	var centroid := Vector2.ZERO
	for p in poly:
		centroid += p
	centroid /= float(n)

	for i in range(n):
		var p := poly[i]
		var idir := in_dirs[i]
		var dist_c := (centroid - p).length()
		var safe_in := clampf(dist_c * 0.28, 0.26, 0.92)

		# Organic low-frequency mounding height variation so grass swells roll naturally (never a rigid uniform curb)
		var mound_wave := sin(p.x * 0.19 + p.y * 0.13) * 0.55 + cos(p.x * 0.11 - p.y * 0.23) * 0.45
		var mound_scale := clampf(0.76 + mound_wave * 0.28, 0.48, 1.12)

		var p_outer := p - idir * 2.15
		var p_berm := p - idir * 0.92
		var p_crest := p - idir * 0.14
		var p_lip_top := p + idir * (safe_in * 0.26)
		var p_lip_bot := p + idir * (safe_in * 0.62)
		var p_sand := p + idir * safe_in

		if not Geometry2D.is_point_in_polygon(p_sand, poly):
			p_sand = p.lerp(centroid, 0.20)
			p_lip_bot = p.lerp(p_sand, 0.62)
			p_lip_top = p.lerp(p_sand, 0.26)

		var y_outer := CourseDetailEnhancer._sample_height(p_outer.x, p_outer.y, height_info, 0.0) + 0.008
		var y_berm := CourseDetailEnhancer._sample_height(p_berm.x, p_berm.y, height_info, 0.0) + 0.088 * mound_scale
		var y_crest := CourseDetailEnhancer._sample_height(p_crest.x, p_crest.y, height_info, 0.0) + 0.125 * mound_scale
		var y_lip_top := CourseDetailEnhancer._sample_height(p_lip_top.x, p_lip_top.y, height_info, 0.0) + 0.085 * mound_scale
		var y_lip_bot := CourseDetailEnhancer._sample_height(p_lip_bot.x, p_lip_bot.y, height_info, 0.0) + 0.062
		var y_sand := CourseDetailEnhancer._sample_height(p_sand.x, p_sand.y, height_info, 0.0) + 0.055

		r_outer[i] = Vector3(p_outer.x, y_outer, p_outer.y)
		r_berm[i] = Vector3(p_berm.x, y_berm, p_berm.y)
		r_crest[i] = Vector3(p_crest.x, y_crest, p_crest.y)
		r_lip_top[i] = Vector3(p_lip_top.x, y_lip_top, p_lip_top.y)
		r_lip_bot[i] = Vector3(p_lip_bot.x, y_lip_bot, p_lip_bot.y)
		r_sand[i] = Vector3(p_sand.x, y_sand, p_sand.y)
		sand_poly_2d[i] = p_sand

		# Soft overhanging 3D grass tufts tucked along the smooth rounded brow every ~0.24m
		var edge_len := p.distance_to(poly[(i + 1) % n])
		var tuft_steps := maxi(1, int(floor(edge_len / 0.24)))
		for ts in range(tuft_steps):
			var frac := (float(ts) + rng.randf_range(0.12, 0.88)) / float(tuft_steps)
			var gp2 := p.lerp(poly[(i + 1) % n], frac) - idir * rng.randf_range(0.04, 0.24)
			var gy := CourseDetailEnhancer._sample_height(gp2.x, gp2.y, height_info, y_crest) + 0.105 * mound_scale
			var lean_axis := Vector3(-idir.y, 0.0, idir.x).normalized()
			var lean_basis := Basis(lean_axis, rng.randf_range(0.10, 0.24)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			var sc := rng.randf_range(0.82, 1.18)
			lip_transforms.append(Transform3D(lean_basis.scaled(Vector3(sc, sc * rng.randf_range(0.78, 1.08), sc)), Vector3(gp2.x, gy, gp2.y)))
			lip_customs.append(Color(rng.randf_range(0.92, 1.06), rng.randf_range(0.94, 1.05), rng.randf_range(0.88, 1.02), rng.randf_range(0.05, 0.99)))

	# Smooth perimeter ring elevations along the loop so rolling bunker shoulders never ripple or kink
	for _ys in range(3):
		for ring in [r_berm, r_crest, r_lip_top, r_lip_bot, r_sand]:
			var ys := PackedFloat32Array()
			ys.resize(n)
			for i in range(n):
				ys[i] = (ring[(i - 1 + n) % n].y + ring[i].y * 2.0 + ring[(i + 1) % n].y) * 0.25
			for i in range(n):
				ring[i].y = ys[i]

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_outer   := Color(0.0, 0.0, 1.0, 0.0)   # Seamless feathered outer rough skirt
	var c_berm    := Color(0.0, 0.02, 0.98, 0.85) # Soft rolling grass mound shoulder
	var c_crest   := Color(0.0, 0.10, 0.90, 1.0) # Rounded overhanging turf brow
	var c_lip_top := Color(0.18, 0.42, 0.40, 1.0) # Gentle curved turf-to-lip rollover
	var c_lip_bot := Color(0.76, 0.24, 0.0, 1.0)  # Soft concave sand fillet
	var c_sand    := Color(1.0, 0.0, 0.0, 1.0)    # Smooth concave silica sand bowl

	for i in range(n):
		var ni := (i + 1) % n
		_add_bunker_quad(st, r_outer[i], r_outer[ni], r_berm[ni], r_berm[i], c_outer, c_outer, c_berm, c_berm)
		_add_bunker_quad(st, r_berm[i], r_berm[ni], r_crest[ni], r_crest[i], c_berm, c_berm, c_crest, c_crest)
		_add_bunker_quad(st, r_crest[i], r_crest[ni], r_lip_top[ni], r_lip_top[i], c_crest, c_crest, c_lip_top, c_lip_top)
		_add_bunker_quad(st, r_lip_top[i], r_lip_top[ni], r_lip_bot[ni], r_lip_bot[i], c_lip_top, c_lip_top, c_lip_bot, c_lip_bot)
		_add_bunker_quad(st, r_lip_bot[i], r_lip_bot[ni], r_sand[ni], r_sand[i], c_lip_bot, c_lip_bot, c_sand, c_sand)

	# Uniformly subdivided ground-conforming sand basin interior (depth=3 -> ~1.2m tris, ZERO T-junctions & zero poke-through!)
	var tri_idx := Geometry2D.triangulate_polygon(sand_poly_2d)
	for k in range(0, tri_idx.size() - 2, 3):
		var a := r_sand[tri_idx[k]]
		var b := r_sand[tri_idx[k + 1]]
		var c := r_sand[tri_idx[k + 2]]
		_add_subdivided_sand_tri(st, a, b, c, c_sand, height_info, 3)

	# CRITICAL: index shared vertices BEFORE generating normals so every ring, berm, and sand bowl has silky-smooth interpolated normals!
	st.index()
	st.generate_normals()
	return st.commit()


static func _smooth_terrain_around_bunkers(scene_root: Node, polygons: Array[PackedVector2Array]) -> void:
	if scene_root == null or polygons.is_empty():
		return
	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or not (terrain.mesh is ArrayMesh) or terrain.mesh.get_surface_count() == 0:
		return
	if bool(terrain.get_meta("ultra_bunkers_terrain_smoothed", false)):
		return

	var am := terrain.mesh as ArrayMesh
	var arrays := am.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return
	var verts: PackedVector3Array = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	var num_verts := verts.size()
	if num_verts < 9:
		return

	var z0 := verts[0].z
	var cols := 0
	for i in range(1, num_verts):
		if absf(verts[i].z - z0) > 0.001:
			cols = i
			break
	if cols < 3 or (num_verts % cols) != 0:
		return
	var rows := num_verts / cols

	var t_xform := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
	var bunker_aabbs: Array[Rect2] = []
	for poly in polygons:
		if poly.size() < 3:
			continue
		var min_p := poly[0]
		var max_p := poly[0]
		for pt in poly:
			min_p.x = minf(min_p.x, pt.x); min_p.y = minf(min_p.y, pt.y)
			max_p.x = maxf(max_p.x, pt.x); max_p.y = maxf(max_p.y, pt.y)
		bunker_aabbs.append(Rect2(min_p - Vector2(5.5, 5.5), (max_p - min_p) + Vector2(11.0, 11.0)))
	if bunker_aabbs.is_empty():
		return

	# Collect active terrain vertex indices inside or within 5.5m of any bunker using grid bounds
	var active_indices := PackedInt32Array()
	var active_weights := PackedFloat32Array()
	var interior_depress := PackedFloat32Array()

	var p00 := t_xform * verts[0]
	var p10 := t_xform * verts[cols - 1]
	var p01 := t_xform * verts[(rows - 1) * cols]
	var g_span_x := p10.x - p00.x
	var g_span_z := p01.z - p00.z
	var use_fast_bounds := (absf(g_span_x) > 1.0 and absf(g_span_z) > 1.0)
	if use_fast_bounds:
		var visited_verts := PackedByteArray()
		visited_verts.resize(num_verts)
		visited_verts.fill(0)
		var cell_bunkers: Dictionary = {}
		for b_idx in range(bunker_aabbs.size()):
			var ab := bunker_aabbs[b_idx]
			var u0 := (ab.position.x - p00.x) / g_span_x
			var u1 := (ab.position.x + ab.size.x - p00.x) / g_span_x
			var v0 := (ab.position.y - p00.z) / g_span_z
			var v1 := (ab.position.y + ab.size.y - p00.z) / g_span_z
			var c_lo := clampi(int(floor(minf(u0, u1) * float(cols - 1))) - 1, 1, cols - 2)
			var c_hi := clampi(int(ceil(maxf(u0, u1) * float(cols - 1))) + 1, 1, cols - 2)
			var r_lo := clampi(int(floor(minf(v0, v1) * float(rows - 1))) - 1, 1, rows - 2)
			var r_hi := clampi(int(ceil(maxf(v0, v1) * float(rows - 1))) + 1, 1, rows - 2)
			for r in range(r_lo, r_hi + 1):
				var row_off := r * cols
				for c in range(c_lo, c_hi + 1):
					var idx := row_off + c
					if cell_bunkers.has(idx):
						(cell_bunkers[idx] as Array).append(b_idx)
					else:
						cell_bunkers[idx] = [b_idx]
		for idx_v in cell_bunkers.keys():
			var idx := int(idx_v)
			if visited_verts[idx] != 0:
				continue
			visited_verts[idx] = 1
			var wv := t_xform * verts[idx]
			var p2 := Vector2(wv.x, wv.z)
			var min_dist := 999.0
			var inside_bunk := false
			var inside_edge_dist := 0.0
			for b_idx in (cell_bunkers[idx] as Array):
				var poly := polygons[int(b_idx)]
				if poly.size() < 3 or not bunker_aabbs[int(b_idx)].has_point(p2):
					continue
				if Geometry2D.is_point_in_polygon(p2, poly):
					inside_bunk = true
					inside_edge_dist = maxf(inside_edge_dist, CourseDetailEnhancer._edge_distance_to_polygon_2d(p2, poly))
					min_dist = 0.0
					break
				min_dist = minf(min_dist, CourseDetailEnhancer._edge_distance_to_polygon_2d(p2, poly))
			if inside_bunk or min_dist < 5.0:
				var w := 1.0 if inside_bunk else clampf(1.0 - (min_dist / 5.0), 0.0, 1.0)
				w = w * w * (3.0 - 2.0 * w)
				active_indices.append(idx)
				active_weights.append(w)
				interior_depress.append(clampf(inside_edge_dist / 1.6, 0.0, 1.0) * 0.10 if inside_bunk else 0.0)
	else:
		for r in range(1, rows - 1):
			for c in range(1, cols - 1):
				var idx := r * cols + c
				var wv := t_xform * verts[idx]
				var p2 := Vector2(wv.x, wv.z)
				var in_any := false
				for ab in bunker_aabbs:
					if ab.has_point(p2):
						in_any = true
						break
				if not in_any:
					continue
				var min_dist := 999.0
				var inside_bunk := false
				var inside_edge_dist := 0.0
				for b_idx in range(polygons.size()):
					var poly := polygons[b_idx]
					if poly.size() < 3 or not bunker_aabbs[b_idx].has_point(p2):
						continue
					if Geometry2D.is_point_in_polygon(p2, poly):
						inside_bunk = true
						inside_edge_dist = maxf(inside_edge_dist, CourseDetailEnhancer._edge_distance_to_polygon_2d(p2, poly))
						min_dist = 0.0
						break
					min_dist = minf(min_dist, CourseDetailEnhancer._edge_distance_to_polygon_2d(p2, poly))
				if inside_bunk or min_dist < 5.0:
					var w := 1.0 if inside_bunk else clampf(1.0 - (min_dist / 5.0), 0.0, 1.0)
					w = w * w * (3.0 - 2.0 * w)
					active_indices.append(idx)
					active_weights.append(w)
					# Gently tuck interior terrain slightly beneath UltraBunker's smooth sand dish so terrain never pokes through
					interior_depress.append(clampf(inside_edge_dist / 1.6, 0.0, 1.0) * 0.10 if inside_bunk else 0.0)

	if active_indices.is_empty():
		terrain.set_meta("ultra_bunkers_terrain_smoothed", true)
		return

	# 4 passes of 3x3 Gaussian height smoothing eliminate sharp 2m-grid cliffs & polygon corners!
	for _pass in range(4):
		var new_y := PackedFloat32Array()
		new_y.resize(active_indices.size())
		for k in range(active_indices.size()):
			var idx := active_indices[k]
			var r := idx / cols
			var c := idx % cols
			var avg := (
				verts[(r - 1) * cols + (c - 1)].y * 1.0 + verts[(r - 1) * cols + c].y * 2.0 + verts[(r - 1) * cols + (c + 1)].y * 1.0 +
				verts[r * cols + (c - 1)].y * 2.0       + verts[idx].y * 4.0                 + verts[r * cols + (c + 1)].y * 2.0 +
				verts[(r + 1) * cols + (c - 1)].y * 1.0 + verts[(r + 1) * cols + c].y * 2.0 + verts[(r + 1) * cols + (c + 1)].y * 1.0
			) / 16.0
			new_y[k] = lerpf(verts[idx].y, avg, active_weights[k] * 0.85)
		for k in range(active_indices.size()):
			verts[active_indices[k]].y = new_y[k]

	# Apply gentle interior clearance after smoothing so UltraBunker's sand floor stays 100% clean above UnifiedTerrain
	for k in range(active_indices.size()):
		if interior_depress[k] > 0.0:
			verts[active_indices[k]].y -= interior_depress[k]

	# Recompute smooth terrain normals for all smoothed vertices & their 1-ring neighbors
	var norms := PackedVector3Array()
	if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] != null and (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == num_verts:
		norms = (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate()
	else:
		norms.resize(num_verts)
		norms.fill(Vector3.UP)

	var dirty := PackedByteArray()
	dirty.resize(num_verts)
	dirty.fill(0)
	var dirty_indices := PackedInt32Array()
	for idx in active_indices:
		var r := idx / cols
		var c := idx % cols
		for dr in range(-1, 2):
			for dc in range(-1, 2):
				var nr := clampi(r + dr, 0, rows - 1)
				var nc := clampi(c + dc, 0, cols - 1)
				var nidx := nr * cols + nc
				if dirty[nidx] == 0:
					dirty[nidx] = 1
					dirty_indices.append(nidx)

	for idx in dirty_indices:
		var r := idx / cols
		var c := idx % cols
		var v_l := verts[r * cols + maxi(0, c - 1)]
		var v_r := verts[r * cols + mini(cols - 1, c + 1)]
		var v_d := verts[maxi(0, r - 1) * cols + c]
		var v_u := verts[mini(rows - 1, r + 1) * cols + c]
		var n := (v_u - v_d).cross(v_r - v_l)
		if n.length_squared() > 1e-8:
			norms[idx] = n.normalized()

	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	var old_mat := am.surface_get_material(0)
	var new_mesh := ArrayMesh.new()
	new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if old_mat != null:
		new_mesh.surface_set_material(0, old_mat)
	terrain.mesh = new_mesh
	terrain.set_meta("ultra_bunkers_terrain_smoothed", true)
	if scene_root.has_meta("_ultra_height_lookup_cache"):
		var cached_hl = scene_root.get_meta("_ultra_height_lookup_cache")
		if cached_hl is Dictionary and int(cached_hl.get("terrain_id", -1)) == terrain.get_instance_id():
			var info_d = cached_hl.get("info")
			if info_d is Dictionary and bool((info_d as Dictionary).get("is_regular_grid", false)):
				var h_arr = (info_d as Dictionary).get("height_array")
				if h_arr is PackedFloat32Array and (h_arr as PackedFloat32Array).size() == num_verts:
					for idx in active_indices:
						(h_arr as PackedFloat32Array)[idx] = (t_xform * verts[idx]).y
					cached_hl["mesh_id"] = new_mesh.get_instance_id()
				else:
					scene_root.remove_meta("_ultra_height_lookup_cache")
			else:
				scene_root.remove_meta("_ultra_height_lookup_cache")


static func _add_subdivided_sand_tri(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3,
	col: Color,
	height_info: Dictionary,
	depth: int
) -> void:
	# Uniform subdivision on ALL 3 edges guarantees zero T-junctions & seamless terrain conformance
	if depth > 0:
		var ab := (a + b) * 0.5
		var bc := (b + c) * 0.5
		var ca := (c + a) * 0.5
		ab.y = CourseDetailEnhancer._sample_height(ab.x, ab.z, height_info, ab.y) + 0.075
		bc.y = CourseDetailEnhancer._sample_height(bc.x, bc.z, height_info, bc.y) + 0.075
		ca.y = CourseDetailEnhancer._sample_height(ca.x, ca.z, height_info, ca.y) + 0.075
		_add_subdivided_sand_tri(st, a, ab, ca, col, height_info, depth - 1)
		_add_subdivided_sand_tri(st, ab, b, bc, col, height_info, depth - 1)
		_add_subdivided_sand_tri(st, ca, bc, c, col, height_info, depth - 1)
		_add_subdivided_sand_tri(st, ab, bc, ca, col, height_info, depth - 1)
		return
	var fn := (b - a).cross(c - a)
	if fn.y < 0.0:
		var tmp := b
		b = c
		c = tmp
	st.set_color(col); st.add_vertex(a)
	st.set_color(col); st.add_vertex(b)
	st.set_color(col); st.add_vertex(c)


static func _add_bunker_quad(
	st: SurfaceTool,
	a: Vector3, b: Vector3, c: Vector3, d: Vector3,
	ca: Color, cb: Color, cc: Color, cd: Color
) -> void:
	var n1 := (b - a).cross(c - a)
	if n1.y >= 0.0:
		st.set_color(ca); st.add_vertex(a)
		st.set_color(cb); st.add_vertex(b)
		st.set_color(cc); st.add_vertex(c)
		st.set_color(ca); st.add_vertex(a)
		st.set_color(cc); st.add_vertex(c)
		st.set_color(cd); st.add_vertex(d)
	else:
		st.set_color(ca); st.add_vertex(a)
		st.set_color(cc); st.add_vertex(c)
		st.set_color(cb); st.add_vertex(b)
		st.set_color(ca); st.add_vertex(a)
		st.set_color(cd); st.add_vertex(d)
		st.set_color(cc); st.add_vertex(c)


# ============================================================================
# 5. ULTRA 3D ROCK OUTCROPS, HORIZON SKIRT & POND REEDS / WATER STYLING
# ============================================================================

static var _ultra_rock_meshes: Array[ArrayMesh] = []
static var _ultra_skirt_mat: Material = null
static var _ultra_reed_mat: ShaderMaterial = null
static var _ultra_water_shader: Shader = null


static func ensure_ultra_rock_outcrops(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	var existing := scene_root.get_node_or_null("UltraRockOutcrops") as Node3D
	if existing != null:
		return existing

	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null:
		return null
	ensure_ultra_rough_zones_map(scene_root, terrain)
	var uimg: Image = terrain.get_meta("ultra_rough_image") as Image if terrain.has_meta("ultra_rough_image") else null
	if uimg == null:
		return null

	var splat_tex: Texture2D = null
	var base_m: Material = terrain.mesh.surface_get_material(0)
	if base_m == null:
		base_m = terrain.material_override
	if base_m is ShaderMaterial:
		splat_tex = (base_m as ShaderMaterial).get_shader_parameter("splat_map") as Texture2D
	if splat_tex == null and terrain.has_meta("orig_splat_map"):
		splat_tex = terrain.get_meta("orig_splat_map") as Texture2D
	var simg: Image = splat_tex.get_image() if splat_tex != null else null
	if simg != null and simg.is_compressed():
		simg = simg.duplicate()
		simg.decompress()

	var height_info := get_cached_terrain_height_lookup(scene_root)
	var min_x: float = height_info.get("min_x", -300.0)
	var max_x: float = height_info.get("max_x", 300.0)
	var min_z: float = height_info.get("min_z", -300.0)
	var max_z: float = height_info.get("max_z", 300.0)
	var size_x := maxf(max_x - min_x, 1.0)
	var size_z := maxf(max_z - min_z, 1.0)

	var cart_segs: Array = []
	if scene_root.has_meta("cart_path_polylines"):
		for raw_line in scene_root.get_meta("cart_path_polylines"):
			if raw_line is PackedVector2Array and raw_line.size() >= 2:
				for i in range(raw_line.size() - 1):
					cart_segs.append([raw_line[i], raw_line[i + 1]])

	if _ultra_rock_meshes.is_empty():
		var rock_mat := _create_ultra_rock_material()
		var boulder_m := _create_rock_outcrop_mesh(7701, false)
		boulder_m.surface_set_material(0, rock_mat)
		var slab_m := _create_rock_outcrop_mesh(7702, true)
		slab_m.surface_set_material(0, rock_mat)
		_ultra_rock_meshes = [boulder_m, slab_m]

	var xforms_0: Array[Transform3D] = []
	var xforms_1: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 909177

	var step := maxf(7.5, sqrt((size_x * size_z) / 2800.0))
	var uw := uimg.get_width() - 1
	var uh := uimg.get_height() - 1
	var sw := (simg.get_width() - 1) if simg != null else 0
	var sh := (simg.get_height() - 1) if simg != null else 0

	var is_desert_rock := false
	if ResourceLoader.exists("res://HighFidelity/Foliage/biome_classifier.gd"):
		var bc_rk = load("res://HighFidelity/Foliage/biome_classifier.gd")
		if bc_rk != null and str(bc_rk.detect_course_biome(scene_root)) == bc_rk.DESERT_CANYON:
			is_desert_rock = true

	var z := min_z + 10.0
	while z < max_z - 10.0 and (xforms_0.size() + xforms_1.size()) < 340:
		var x := min_x + 10.0
		while x < max_x - 10.0 and (xforms_0.size() + xforms_1.size()) < 340:
			var wx := x + rng.randf_range(-step * 0.4, step * 0.4)
			var wz := z + rng.randf_range(-step * 0.4, step * 0.4)
			var ux := clampi(int((wx - min_x) / size_x * float(uw)), 0, uw)
			var uz := clampi(int((wz - min_z) / size_z * float(uh)), 0, uh)
			var zc := uimg.get_pixel(ux, uz)

			# Place rock outcrops on steep rough banks, forest edges, or open desert rocky washes
			if zc.g > 0.25 or zc.b > 0.35 or (is_desert_rock and zc.r > 0.15):
				var allow := true
				if simg != null:
					var sx := clampi(int((wx - min_x) / size_x * float(sw)), 0, sw)
					var sz := clampi(int((wz - min_z) / size_z * float(sh)), 0, sh)
					var sc := simg.get_pixel(sx, sz)
					if sc.r > 0.15 or sc.g > 0.25 or sc.b > 0.15:
						allow = false
				if allow and not cart_segs.is_empty():
					var p2 := Vector2(wx, wz)
					for seg in cart_segs:
						var cp := Geometry2D.get_closest_point_to_segment(p2, seg[0], seg[1])
						if p2.distance_squared_to(cp) < 16.0: # 4.0m clearance from cart paths
							allow = false
							break

				if allow:
					var h_l := CourseDetailEnhancer._sample_height(wx - 2.0, wz, height_info, 0.0)
					var h_r := CourseDetailEnhancer._sample_height(wx + 2.0, wz, height_info, 0.0)
					var h_d := CourseDetailEnhancer._sample_height(wx, wz - 2.0, height_info, 0.0)
					var h_u := CourseDetailEnhancer._sample_height(wx, wz + 2.0, height_info, 0.0)
					var slope := sqrt(pow((h_r - h_l) * 0.25, 2.0) + pow((h_u - h_d) * 0.25, 2.0))
					var cluster_hash := sin(wx * 0.19 + wz * 0.13) * cos(wx * 0.11 - wz * 0.23)
					var desert_wash_rock := is_desert_rock and (slope > 0.11 or cluster_hash > 0.62)
					if slope > 0.24 or desert_wash_rock or (zc.b > 0.45 and cluster_hash > 0.52):
						var wy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
						var cluster_n := rng.randi_range(1, 3)
						for ci in range(cluster_n):
							if (xforms_0.size() + xforms_1.size()) >= 340:
								break
							var ox := wx + rng.randf_range(-1.6, 1.6)
							var oz := wz + rng.randf_range(-1.6, 1.6)
							var oy := CourseDetailEnhancer._sample_height(ox, oz, height_info, wy) - 0.12
							var sx_sc := rng.randf_range(0.45, 1.25) if is_desert_rock else rng.randf_range(0.65, 1.85)
							var sy_sc := sx_sc * rng.randf_range(0.45, 0.80) if is_desert_rock else sx_sc * rng.randf_range(0.50, 0.88)
							var sz_sc := sx_sc * rng.randf_range(0.70, 1.25)
							var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sx_sc, sy_sc, sz_sc)), Vector3(ox, oy, oz))
							if (ci + int(wx)) % 2 == 0:
								xforms_0.append(xf)
							else:
								xforms_1.append(xf)
			x += step
		z += step

	var container := Node3D.new()
	container.name = "UltraRockOutcrops"
	container.visible = false

	var sets := [[_ultra_rock_meshes[0], xforms_0, "RockOutcropBoulders"], [_ultra_rock_meshes[1], xforms_1, "RockOutcropSlabs"]]
	for s_entry in sets:
		var r_mesh: ArrayMesh = s_entry[0]
		var r_xforms: Array = s_entry[1]
		var r_name: String = s_entry[2]
		if r_xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = r_mesh
		mm.instance_count = r_xforms.size()
		for i in range(r_xforms.size()):
			mm.set_instance_transform(i, r_xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = r_name
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.visibility_range_end = 360.0
		mmi.visibility_range_end_margin = 35.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		container.add_child(mmi)
		if persist_for_save:
			mmi.owner = scene_root

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


static func _create_ultra_rock_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	mat.albedo_color = Color(0.84, 0.81, 0.76)
	mat.roughness = 0.92
	mat.metallic_specular = 0.08
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.42, 0.42, 0.42)
	if ResourceLoader.exists("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_albedo.png"):
		mat.albedo_texture = load("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_albedo.png") as Texture2D
	if ResourceLoader.exists("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_normal-ogl.png"):
		mat.normal_enabled = true
		mat.normal_texture = load("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_normal-ogl.png") as Texture2D
		mat.normal_scale = 1.15
	if ResourceLoader.exists("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_roughness.png"):
		mat.roughness_texture = load("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_roughness.png") as Texture2D
	if ResourceLoader.exists("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_ao.png"):
		mat.ao_enabled = true
		mat.ao_texture = load("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_ao.png") as Texture2D
	return mat


static func _create_rock_outcrop_mesh(seed_val: int, is_slab: bool) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	noise.fractal_octaves = 3
	noise.frequency = 1.45

	var sphere := SphereMesh.new()
	sphere.radius = 0.85
	sphere.height = 1.15 if is_slab else 1.40
	sphere.radial_segments = 14
	sphere.rings = 8

	var arrays := sphere.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in range(verts.size()):
		var v := verts[i]
		var n := noise.get_noise_3d(v.x * 1.4, v.y * 1.8, v.z * 1.4)
		var disp := 1.0 + n * 0.42
		v *= disp
		if is_slab:
			v.x *= 1.35
			v.y *= 0.68
		# Flatten and sink base 0.35m below ground so boulders sit firmly anchored
		if v.y < -0.20:
			v.y = lerpf(v.y, -0.38, 0.55)
		verts[i] = v
	arrays[Mesh.ARRAY_VERTEX] = verts

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for k in range(0, indices.size() - 2, 3):
		var a := verts[indices[k]]
		var b := verts[indices[k + 1]]
		var c := verts[indices[k + 2]]
		var fn := (b - a).cross(c - a).normalized()
		st.set_normal(fn); st.set_uv(Vector2(a.x, a.z)); st.add_vertex(a)
		st.set_normal(fn); st.set_uv(Vector2(b.x, b.z)); st.add_vertex(b)
		st.set_normal(fn); st.set_uv(Vector2(c.x, c.z)); st.add_vertex(c)
	return st.commit()


static func apply_ultra_horizon_skirt(scene_root: Node, enabled: bool) -> void:
	if scene_root == null:
		return
	var reg_skirt := scene_root.find_child("RegionalDemSkirt", true, false) as Node3D
	var skirt := scene_root.find_child("HorizonSkirt", true, false) as MeshInstance3D
	if reg_skirt != null:
		reg_skirt.visible = true
		if skirt != null:
			skirt.visible = false
		return
	if skirt == null:
		return
	if not skirt.has_meta("orig_ultra_skirt_mat_saved"):
		skirt.set_meta("orig_ultra_skirt_mat_saved", true)
		skirt.set_meta("orig_ultra_skirt_mat", skirt.material_override)
	if enabled:
		if _ultra_skirt_mat == null:
			if ResourceLoader.exists("res://Courses/Environments/shaders/horizon_skirt_ultra.gdshader"):
				var hsm := ShaderMaterial.new()
				hsm.shader = load("res://Courses/Environments/shaders/horizon_skirt_ultra.gdshader") as Shader
				if ResourceLoader.exists("res://Courses/Environments/high/grass_rough_albedo.png"):
					hsm.set_shader_parameter("tex_ground", load("res://Courses/Environments/high/grass_rough_albedo.png") as Texture2D)
				elif ResourceLoader.exists("res://Courses/Environments/grass-rough/albedo.png"):
					hsm.set_shader_parameter("tex_ground", load("res://Courses/Environments/grass-rough/albedo.png") as Texture2D)
				_ultra_skirt_mat = hsm
			else:
				var sm := StandardMaterial3D.new()
				sm.albedo_color = Color(0.24, 0.30, 0.17)
				sm.roughness = 0.96
				sm.metallic_specular = 0.02
				sm.uv1_triplanar = true
				sm.uv1_scale = Vector3(0.06, 0.06, 0.06)
				if ResourceLoader.exists("res://Courses/Environments/high/grass_rough_albedo.png"):
					sm.albedo_texture = load("res://Courses/Environments/high/grass_rough_albedo.png") as Texture2D
				elif ResourceLoader.exists("res://Courses/Environments/grass-rough/albedo.png"):
					sm.albedo_texture = load("res://Courses/Environments/grass-rough/albedo.png") as Texture2D
				_ultra_skirt_mat = sm
		skirt.material_override = _ultra_skirt_mat
	else:
		skirt.material_override = skirt.get_meta("orig_ultra_skirt_mat") as Material


static func _find_sun_direction(scene_root: Node) -> Vector3:
	if scene_root != null:
		var sun_node := scene_root.find_child("SunLight", true, false) as DirectionalLight3D
		if sun_node == null:
			for nd in scene_root.find_children("*", "DirectionalLight3D", true, false):
				sun_node = nd as DirectionalLight3D
				if sun_node != null:
					break
		if sun_node != null:
			return -(sun_node.global_transform.basis.z if sun_node.is_inside_tree() else sun_node.transform.basis.z).normalized()
	return Vector3(-0.45, -0.75, -0.45).normalized()


static func _get_splat_data(terrain: MeshInstance3D) -> Dictionary:
	var splat_tex: Texture2D = null
	if terrain != null and terrain.mesh != null and terrain.mesh.get_surface_count() > 0:
		var base_m: Material = terrain.mesh.surface_get_material(0)
		if base_m == null:
			base_m = terrain.material_override
		if base_m is ShaderMaterial:
			splat_tex = (base_m as ShaderMaterial).get_shader_parameter("splat_map") as Texture2D
		if splat_tex == null and terrain.has_meta("orig_splat_map"):
			splat_tex = terrain.get_meta("orig_splat_map") as Texture2D
	var simg: Image = splat_tex.get_image() if splat_tex != null else null
	if simg != null and simg.is_compressed():
		simg = simg.duplicate()
		simg.decompress()
	return { "tex": splat_tex, "img": simg }


static func _collect_excluded_course_polygons(scene_root: Node) -> Array[Dictionary]:
	if scene_root != null and scene_root.has_meta("_ultra_excluded_polys_cache"):
		var cached = scene_root.get_meta("_ultra_excluded_polys_cache")
		if cached is Array:
			var out_c: Array[Dictionary] = []
			for e in cached:
				if e is Dictionary:
					out_c.append(e as Dictionary)
			return out_c
	var polys: Array[Dictionary] = []
	if scene_root == null:
		return polys
	for child in scene_root.find_children("*", "CollisionObject3D", true, false):
		var cname := child.name.to_lower()
		var st: int = int(child.get_meta("surface_type", -1))
		var is_wat: bool = bool(child.get_meta("is_water", false)) or cname.begins_with("water") or cname.contains("water")
		var is_sand: bool = bool(child.get_meta("is_sand", false)) or st == 5 or cname.begins_with("bunker") or cname.contains("bunker")
		var is_clubhouse: bool = cname.begins_with("clubhouse_")
		var is_bld: bool = (not is_clubhouse) and (bool(child.get_meta("is_building", false)) or cname.begins_with("building_") or cname.begins_with("house_"))
		var is_green: bool = cname.begins_with("green_static") or cname.contains("green") or st == 4
		var is_tee: bool = cname.begins_with("tee_static") or cname.contains("tee")
		var is_fairway: bool = cname.begins_with("fairway_static") or cname.contains("fairway") or st == 0
		if not (is_wat or is_sand or is_clubhouse or is_bld or is_green or is_tee or is_fairway):
			continue
		var child_xform: Transform3D = (child as Node3D).global_transform if child.is_inside_tree() else (child as Node3D).transform
		var poly := PackedVector2Array()
		var poly_is_world := false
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
					var cp := sub as CollisionPolygon3D
					for pt in cp.polygon:
						var wp := child_xform * (cp.transform * Vector3(pt.x, 0.0, pt.y))
						poly.append(Vector2(wp.x, wp.z))
					poly_is_world = true
					break
		if poly.size() < 3:
			for sub in child.get_children():
				if sub is CollisionShape3D and (sub as CollisionShape3D).shape != null:
					var cs := sub as CollisionShape3D
					var cs_xform := child_xform * cs.transform
					if cs.shape is ConcavePolygonShape3D:
						var faces := (cs.shape as ConcavePolygonShape3D).get_faces()
						var boundary := CourseDetailEnhancer._extract_boundary_polygon_from_faces(faces, cs_xform)
						if boundary.size() >= 3:
							poly = boundary
							poly_is_world = true
							break
						elif faces.size() >= 3:
							var wpts := PackedVector2Array()
							for fv in faces:
								var wp := cs_xform * fv
								wpts.append(Vector2(wp.x, wp.z))
							var hull := Geometry2D.convex_hull(wpts)
							if hull.size() > 3 and hull[hull.size() - 1].is_equal_approx(hull[0]):
								hull.remove_at(hull.size() - 1)
							if hull.size() >= 3:
								poly = hull
								poly_is_world = true
								break
					elif cs.shape is ConvexPolygonShape3D:
						var cpts := PackedVector2Array()
						for cpv in (cs.shape as ConvexPolygonShape3D).points:
							var wp := cs_xform * cpv
							cpts.append(Vector2(wp.x, wp.z))
						if cpts.size() >= 3:
							var chull := Geometry2D.convex_hull(cpts)
							if chull.size() > 3 and chull[chull.size() - 1].is_equal_approx(chull[0]):
								chull.remove_at(chull.size() - 1)
							if chull.size() >= 3:
								poly = chull
								poly_is_world = true
								break
					elif cs.shape is BoxShape3D:
						var hs := (cs.shape as BoxShape3D).size * 0.5
						var bpts := PackedVector2Array()
						for sx_s in [-1.0, 1.0]:
							for sz_s in [-1.0, 1.0]:
								var wp := cs_xform * Vector3(sx_s * hs.x, 0.0, sz_s * hs.z)
								bpts.append(Vector2(wp.x, wp.z))
						var bhull := Geometry2D.convex_hull(bpts)
						if bhull.size() > 3 and bhull[bhull.size() - 1].is_equal_approx(bhull[0]):
							bhull.remove_at(bhull.size() - 1)
						if bhull.size() >= 3:
							poly = bhull
							poly_is_world = true
							break
					elif cs.shape is CylinderShape3D:
						var cr := (cs.shape as CylinderShape3D).radius
						var cyl_pts := PackedVector2Array()
						for ci in range(8):
							var ang := float(ci) / 8.0 * TAU
							var wp := cs_xform * Vector3(cos(ang) * cr, 0.0, sin(ang) * cr)
							cyl_pts.append(Vector2(wp.x, wp.z))
						if cyl_pts.size() >= 3:
							poly = cyl_pts
							poly_is_world = true
							break
		if poly.size() < 3:
			continue
		var kind := "other"
		if is_wat:
			kind = "water"
		elif is_sand:
			kind = "sand"
		elif is_clubhouse:
			kind = "clubhouse"
		elif is_bld:
			kind = "building"
		elif is_green:
			kind = "green"
		elif is_tee:
			kind = "tee"
		elif is_fairway:
			kind = "fairway"
		var wpoly := PackedVector2Array()
		var min_p := Vector2(99999.0, 99999.0)
		var max_p := Vector2(-99999.0, -99999.0)
		for pt in poly:
			var p2 := pt if poly_is_world else Vector2((child_xform * Vector3(pt.x, 0.0, pt.y)).x, (child_xform * Vector3(pt.x, 0.0, pt.y)).z)
			wpoly.append(p2)
			min_p.x = minf(min_p.x, p2.x)
			min_p.y = minf(min_p.y, p2.y)
			max_p.x = maxf(max_p.x, p2.x)
			max_p.y = maxf(max_p.y, p2.y)
		polys.append({ "poly": wpoly, "aabb": Rect2(min_p, max_p - min_p), "kind": kind })
	if scene_root.has_meta("driving_range_polygons"):
		var raw_dr = scene_root.get_meta("driving_range_polygons")
		if raw_dr is Array:
			for dr in (raw_dr as Array):
				if dr is PackedVector2Array and (dr as PackedVector2Array).size() >= 3:
					var dp := dr as PackedVector2Array
					var dmin := dp[0]
					var dmax := dp[0]
					for p in dp:
						dmin.x = minf(dmin.x, p.x); dmin.y = minf(dmin.y, p.y)
						dmax.x = maxf(dmax.x, p.x); dmax.y = maxf(dmax.y, p.y)
					polys.append({ "poly": dp, "aabb": Rect2(dmin, dmax - dmin), "kind": "driving_range" })
	scene_root.set_meta("_ultra_excluded_polys_cache", polys)
	return polys


static func _build_excluded_polys_grid(excluded_polys: Array[Dictionary], cell_size: float = 32.0) -> Dictionary:
	var grid: Dictionary = {}
	var inv_cell := 1.0 / cell_size
	for entry in excluded_polys:
		var aabb: Rect2 = entry["aabb"]
		var gx0 := int(floor(aabb.position.x * inv_cell))
		var gx1 := int(floor((aabb.position.x + aabb.size.x) * inv_cell))
		var gz0 := int(floor(aabb.position.y * inv_cell))
		var gz1 := int(floor((aabb.position.y + aabb.size.y) * inv_cell))
		for gx in range(gx0, gx1 + 1):
			for gz in range(gz0, gz1 + 1):
				var key := Vector2i(gx, gz)
				if not grid.has(key):
					grid[key] = []
				(grid[key] as Array).append(entry)
	return { "grid": grid, "inv_cell": inv_cell }


static func _point_in_excluded_polys(pt: Vector2, excluded_polys: Array[Dictionary], excluded_grid: Dictionary = {}) -> bool:
	if not excluded_grid.is_empty():
		var inv_cell: float = float(excluded_grid.get("inv_cell", 1.0 / 32.0))
		var grid: Dictionary = excluded_grid.get("grid", {})
		var cell := Vector2i(int(floor(pt.x * inv_cell)), int(floor(pt.y * inv_cell)))
		if not grid.has(cell):
			return false
		for entry in (grid[cell] as Array):
			var aabb: Rect2 = entry["aabb"]
			if not aabb.has_point(pt):
				continue
			if Geometry2D.is_point_in_polygon(pt, entry["poly"]):
				return true
		return false
	for entry in excluded_polys:
		var aabb: Rect2 = entry["aabb"]
		if not aabb.has_point(pt):
			continue
		if Geometry2D.is_point_in_polygon(pt, entry["poly"]):
			return true
	return false


static func _is_point_clear_of_course_surfaces(
	wx: float,
	wz: float,
	min_x: float,
	min_z: float,
	size_x: float,
	size_z: float,
	simg: Image,
	sw: int,
	sh: int,
	path_exclusion: Dictionary,
	excluded_polys: Array[Dictionary],
	excluded_grid: Dictionary = {}
) -> bool:
	if is_point_on_path_or_road(wx, wz, path_exclusion):
		return false
	if _point_in_excluded_polys(Vector2(wx, wz), excluded_polys, excluded_grid):
		return false
	if simg != null:
		var sx := clampi(int((wx - min_x) / size_x * float(sw)), 0, sw)
		var sz := clampi(int((wz - min_z) / size_z * float(sh)), 0, sh)
		var sc := simg.get_pixel(sx, sz)
		if sc.r > 0.08 or sc.g > 0.15 or sc.b > 0.10:
			return false
	return true


## Builds node `UltraForestUnderstory` (Ultra-only): low woodland shrubs and edge saplings
## tucked along tree stands and inner perimeter edges, strictly excluding fairways, greens,
## tees, bunkers, water, and cart paths.
static func ensure_ultra_forest_understory(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	var bc_fu = load("res://HighFidelity/Foliage/biome_classifier.gd")
	if bc_fu != null and str(bc_fu.detect_course_biome(scene_root)) == bc_fu.DESERT_CANYON:
		return null
	var existing := scene_root.get_node_or_null("UltraForestUnderstory") as Node3D
	if existing != null:
		return existing

	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null:
		return null
	ensure_ultra_rough_zones_map(scene_root, terrain)
	var uimg: Image = terrain.get_meta("ultra_rough_image") as Image if terrain.has_meta("ultra_rough_image") else null
	if uimg == null:
		return null

	var splat_data := _get_splat_data(terrain)
	var simg: Image = splat_data["img"] as Image
	var sw := (simg.get_width() - 1) if simg != null else 0
	var sh := (simg.get_height() - 1) if simg != null else 0
	var uw := uimg.get_width() - 1
	var uh := uimg.get_height() - 1

	var height_info := get_cached_terrain_height_lookup(scene_root)
	var min_x: float = height_info.get("min_x", -300.0)
	var max_x: float = height_info.get("max_x", 300.0)
	var min_z: float = height_info.get("min_z", -300.0)
	var max_z: float = height_info.get("max_z", 300.0)
	var size_x := maxf(max_x - min_x, 1.0)
	var size_z := maxf(max_z - min_z, 1.0)

	var path_exclusion := build_path_exclusion_index(scene_root, 1.0, 1.30)
	var excluded_polys := _collect_excluded_course_polygons(scene_root)
	var excluded_grid := _build_excluded_polys_grid(excluded_polys)
	var sun_dir := _find_sun_direction(scene_root)

	var shrub_mesh := UltraTreeMeshLibraryScript.get_bush_mesh(null, 0, "Ultra")
	var sapling_mesh := UltraTreeMeshLibraryScript.get_bush_mesh(null, 1, "Ultra")
	var fern_mesh := UltraTreeMeshLibraryScript.get_bush_mesh(null, 2, "Ultra")
	if shrub_mesh == null and sapling_mesh == null and fern_mesh == null:
		return null
	for m_item in [shrub_mesh, sapling_mesh, fern_mesh]:
		var m := m_item as ArrayMesh
		if m == null:
			continue
		for s_idx in range(m.get_surface_count()):
			var sm: Material = m.surface_get_material(s_idx)
			if sm is ShaderMaterial:
				(sm as ShaderMaterial).set_shader_parameter("sun_direction", sun_dir)

	var tree_positions: Array[Vector2] = []
	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_container != null:
		for ch in mm_container.get_children():
			if ch is MultiMeshInstance3D and ch.name.to_lower().begins_with("treechunk"):
				var mm := (ch as MultiMeshInstance3D).multimesh
				if mm != null:
					for i in range(mm.instance_count):
						var o := mm.get_instance_transform(i).origin
						tree_positions.append(Vector2(o.x, o.z))
	else:
		for ch in scene_root.find_children("Tree_*", "Node3D", true, false):
			var p := (ch as Node3D).position
			tree_positions.append(Vector2(p.x, p.z))

	var shrub_xforms: Array[Transform3D] = []
	var shrub_customs: Array[Color] = []
	var sapling_xforms: Array[Transform3D] = []
	var sapling_customs: Array[Color] = []
	var fern_xforms: Array[Transform3D] = []
	var fern_customs: Array[Color] = []
	var occupied: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 41802026
	var rep_lake_y: float = float(scene_root.get_meta("repaired_lake_surface_y", -99999.0))

	var add_candidate := func(wx: float, wz: float, is_edge: bool, is_trunk_base: bool = false) -> void:
		if wx < min_x + 2.5 or wx > max_x - 2.5 or wz < min_z + 2.5 or wz > max_z - 2.5:
			return
		var cell_scale := 0.65 if is_trunk_base else 0.42
		var cell := Vector2i(int(floor(wx * cell_scale)), int(floor(wz * cell_scale)))
		if occupied.has(cell):
			return
		var ux := clampi(int((wx - min_x) / size_x * float(uw)), 0, uw)
		var uz := clampi(int((wz - min_z) / size_z * float(uh)), 0, uh)
		var zc := uimg.get_pixel(ux, uz)
		# Allow undergrowth in rough zones OR directly beneath tree canopies (zc.b > 0.14)
		if zc.r <= 0.04 and zc.g <= 0.04 and zc.b <= 0.14:
			return
		if not _is_point_clear_of_course_surfaces(wx, wz, min_x, min_z, size_x, size_z, simg, sw, sh, path_exclusion, excluded_polys, excluded_grid):
			return
		var wy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
		if rep_lake_y > -9000.0 and wy <= rep_lake_y + 0.35:
			return
		occupied[cell] = true
		if is_trunk_base and fern_mesh != null and fern_xforms.size() < 900:
			var sc_f := rng.randf_range(0.40, 0.74)
			var xf_f := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc_f * rng.randf_range(1.05, 1.35), sc_f * rng.randf_range(0.50, 0.76), sc_f * rng.randf_range(1.05, 1.35))), Vector3(wx, wy - 0.05, wz))
			var tint_f := Color(rng.randf_range(0.68, 0.84), rng.randf_range(0.76, 0.90), rng.randf_range(0.60, 0.74), rng.randf_range(0.08, 0.84))
			fern_xforms.append(xf_f)
			fern_customs.append(tint_f)
			return
		var spawn_sapling := (is_edge or zc.b < 0.46) and rng.randf() < 0.32 and sapling_mesh != null
		if spawn_sapling:
			if sapling_xforms.size() >= 340:
				return
			var sx := rng.randf_range(0.95, 1.42)
			var sy := rng.randf_range(1.30, 1.95)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sx, sy, sx)), Vector3(wx, wy - 0.06, wz))
			var tint := Color(rng.randf_range(0.76, 0.92), rng.randf_range(0.84, 0.98), rng.randf_range(0.66, 0.80), rng.randf_range(0.08, 0.84))
			sapling_xforms.append(xf)
			sapling_customs.append(tint)
		elif shrub_mesh != null and shrub_xforms.size() < 950:
			var sc := rng.randf_range(0.68, 1.24)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc * rng.randf_range(0.95, 1.25), sc * rng.randf_range(0.70, 1.00), sc * rng.randf_range(0.95, 1.25))), Vector3(wx, wy - 0.06, wz))
			var tint := Color(rng.randf_range(0.66, 0.82), rng.randf_range(0.74, 0.88), rng.randf_range(0.58, 0.74), rng.randf_range(0.08, 0.84))
			shrub_xforms.append(xf)
			shrub_customs.append(tint)

	# 1. Tuck low ferns right around tree trunk bases (0.85m..2.4m) + woodland shrubs around tree stands (2.2m..5.8m)
	for tp in tree_positions:
		if shrub_xforms.size() >= 950 and sapling_xforms.size() >= 340 and fern_xforms.size() >= 900:
			break
		var base_cnt := rng.randi_range(1, 2)
		for _b in range(base_cnt):
			var b_ang := rng.randf_range(0.0, TAU)
			var b_rad := rng.randf_range(0.85, 2.35)
			add_candidate.call(tp.x + cos(b_ang) * b_rad, tp.y + sin(b_ang) * b_rad, false, true)
		var count := rng.randi_range(1, 2)
		for _k in range(count):
			var ang := rng.randf_range(0.0, TAU)
			var rad := rng.randf_range(2.2, 5.8)
			add_candidate.call(tp.x + cos(ang) * rad, tp.y + sin(ang) * rad, false, false)

	# 2. Inner perimeter edges along woodland borders
	var edge_step := maxf(10.0, (size_x + size_z) / 140.0)
	var perim := 2.0 * (size_x + size_z)
	var p_steps := maxi(16, int(round(perim / edge_step)))
	for si in range(p_steps):
		if shrub_xforms.size() >= 950 and sapling_xforms.size() >= 340:
			break
		var d := (float(si) / float(p_steps)) * perim
		var bx := min_x
		var bz := min_z
		var in_dir := Vector2.ZERO
		if d < size_x:
			bx = min_x + d
			bz = min_z
			in_dir = Vector2(0.0, 1.0)
		elif d < size_x + size_z:
			bx = max_x
			bz = min_z + (d - size_x)
			in_dir = Vector2(-1.0, 0.0)
		elif d < 2.0 * size_x + size_z:
			bx = max_x - (d - size_x - size_z)
			bz = max_z
			in_dir = Vector2(0.0, -1.0)
		else:
			bx = min_x
			bz = max_z - (d - 2.0 * size_x - size_z)
			in_dir = Vector2(1.0, 0.0)
		var inset := rng.randf_range(5.0, 24.0)
		var jitter := rng.randf_range(-edge_step * 0.35, edge_step * 0.35)
		var wx := bx + in_dir.x * inset + (1.0 - absf(in_dir.x)) * jitter
		var wz := bz + in_dir.y * inset + (1.0 - absf(in_dir.y)) * jitter
		add_candidate.call(wx, wz, true, false)

	var container := Node3D.new()
	container.name = "UltraForestUnderstory"
	container.visible = false

	for cfg in [
		["UnderstoryShrubs", shrub_mesh, shrub_xforms, shrub_customs],
		["UnderstoryEdgeSaplings", sapling_mesh, sapling_xforms, sapling_customs],
		["UnderstoryBaseFerns", fern_mesh, fern_xforms, fern_customs],
	]:
		var c_name: String = cfg[0]
		var c_mesh: ArrayMesh = cfg[1]
		var c_xforms: Array = cfg[2]
		var c_customs: Array = cfg[3]
		if c_mesh == null or c_xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = c_mesh
		mm.instance_count = c_xforms.size()
		for i in range(c_xforms.size()):
			mm.set_instance_transform(i, c_xforms[i])
			mm.set_instance_custom_data(i, c_customs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = c_name
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 240.0
		mmi.visibility_range_end_margin = 35.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		container.add_child(mmi)
		if persist_for_save:
			mmi.owner = scene_root

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


## Builds node `UltraBankFlora` (Ultra-only): taller bank sedge, broadleaf weed, and wildflower
## clusters placed along steep rough banks and pond margins, never on playable surfaces or paths.
static func ensure_ultra_bank_flora(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return null
	var existing := scene_root.get_node_or_null("UltraBankFlora") as Node3D
	if existing != null:
		return existing

	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null:
		return null
	ensure_ultra_rough_zones_map(scene_root, terrain)
	ensure_ultra_shoreline_map(scene_root, terrain)

	var uimg: Image = terrain.get_meta("ultra_rough_image") as Image if terrain.has_meta("ultra_rough_image") else null
	if uimg == null:
		return null
	var sh_img: Image = terrain.get_meta("ultra_shoreline_image") as Image if terrain.has_meta("ultra_shoreline_image") else null

	var splat_data := _get_splat_data(terrain)
	var splat_tex: Texture2D = splat_data["tex"] as Texture2D
	var simg: Image = splat_data["img"] as Image
	var sw := (simg.get_width() - 1) if simg != null else 0
	var sh := (simg.get_height() - 1) if simg != null else 0
	var uw := uimg.get_width() - 1
	var uh := uimg.get_height() - 1
	var shw := (sh_img.get_width() - 1) if sh_img != null else 0
	var shh := (sh_img.get_height() - 1) if sh_img != null else 0

	var height_info := get_cached_terrain_height_lookup(scene_root)
	var min_x: float = height_info.get("min_x", -300.0)
	var max_x: float = height_info.get("max_x", 300.0)
	var min_z: float = height_info.get("min_z", -300.0)
	var max_z: float = height_info.get("max_z", 300.0)
	var size_x := maxf(max_x - min_x, 1.0)
	var size_z := maxf(max_z - min_z, 1.0)

	var g_shader := load("res://Courses/Environments/shaders/grass_blades_ultra.gdshader") as Shader
	var bank_mesh := UltraFidelityGrassScript.create_ultra_tussock_mesh(20, 0.72, 0.34, 0.68, 0.015, 0.20, 3, 3)
	if g_shader == null or bank_mesh == null:
		return null

	var mat := ShaderMaterial.new()
	mat.shader = g_shader
	mat.set_shader_parameter("root_color", Color(0.10, 0.17, 0.06))
	mat.set_shader_parameter("mid_color", Color(0.24, 0.36, 0.13))
	mat.set_shader_parameter("tip_color", Color(0.42, 0.46, 0.18))
	mat.set_shader_parameter("straw_tip_color", Color(0.60, 0.52, 0.26))
	mat.set_shader_parameter("straw_patch_influence", 0.72)
	mat.set_shader_parameter("dry_tip_amount", 0.48)
	mat.set_shader_parameter("wind_strength", 0.032)
	mat.set_shader_parameter("fade_start_distance", 65.0)
	mat.set_shader_parameter("max_render_distance", 105.0)
	mat.set_shader_parameter("seed_stalk_probability", 0.36)
	mat.set_shader_parameter("wildflower_probability", 0.24)
	mat.set_shader_parameter("sun_direction", _find_sun_direction(scene_root))
	MobilePerformance.bind_ultra_noise_luts(mat)
	if splat_tex != null:
		mat.set_shader_parameter("use_splat_mask", true)
		mat.set_shader_parameter("mask_allow_fairway", false)
		mat.set_shader_parameter("splat_map", splat_tex)
		mat.set_shader_parameter("terrain_min_xz", Vector2(min_x, min_z))
		mat.set_shader_parameter("terrain_size_xz", Vector2(size_x, size_z))
	bank_mesh.surface_set_material(0, mat)

	var path_exclusion := build_path_exclusion_index(scene_root, 1.0, 1.30)
	var excluded_polys := _collect_excluded_course_polygons(scene_root)
	var excluded_grid := _build_excluded_polys_grid(excluded_polys)
	var chunk_size := 160.0
	var buckets: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 73092026
	var total_placed := 0
	var bc_bf = load("res://HighFidelity/Foliage/biome_classifier.gd")
	var is_desert_bf: bool = (bc_bf != null and str(bc_bf.detect_course_biome(scene_root)) == bc_bf.DESERT_CANYON)
	var step := maxf(2.4, sqrt((size_x * size_z) / 14000.0))

	var z := min_z + 4.0
	while z < max_z - 4.0 and total_placed < 4500:
		var x := min_x + 4.0
		while x < max_x - 4.0 and total_placed < 4500:
			var wx := x + rng.randf_range(-step * 0.45, step * 0.45)
			var wz := z + rng.randf_range(-step * 0.45, step * 0.45)
			var ux := clampi(int((wx - min_x) / size_x * float(uw)), 0, uw)
			var uz := clampi(int((wz - min_z) / size_z * float(uh)), 0, uh)
			var zc := uimg.get_pixel(ux, uz)
			if (zc.r > 0.02 or zc.g > 0.02) and zc.b < 0.72:
				var shore_val := 0.0
				if sh_img != null:
					var shx := clampi(int((wx - min_x) / size_x * float(shw)), 0, shw)
					var shz := clampi(int((wz - min_z) / size_z * float(shh)), 0, shh)
					shore_val = sh_img.get_pixel(shx, shz).r
				var near_pond := (shore_val >= 0.10 and shore_val <= 0.80)
				var steep_bank := false
				if (not is_desert_bf) and (not near_pond) and (zc.r > 0.18 or zc.g > 0.15):
					var h_l := CourseDetailEnhancer._sample_height(wx - 1.5, wz, height_info, 0.0)
					var h_r := CourseDetailEnhancer._sample_height(wx + 1.5, wz, height_info, 0.0)
					var h_d := CourseDetailEnhancer._sample_height(wx, wz - 1.5, height_info, 0.0)
					var h_u := CourseDetailEnhancer._sample_height(wx, wz + 1.5, height_info, 0.0)
					var slope := sqrt(pow((h_r - h_l) / 3.0, 2.0) + pow((h_u - h_d) / 3.0, 2.0))
					steep_bank = (slope >= 0.18)

				if (near_pond or steep_bank) and _is_point_clear_of_course_surfaces(wx, wz, min_x, min_z, size_x, size_z, simg, sw, sh, path_exclusion, excluded_polys, excluded_grid):
					var colony := sin(wx * 0.17 - wz * 0.12) * cos(wx * 0.09 + wz * 0.15)
					if colony > -0.22:
						var wy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
						var rep_lake_y: float = float(scene_root.get_meta("repaired_lake_surface_y", -99999.0))
						if rep_lake_y > -9000.0 and wy <= rep_lake_y + 0.18:
							x += step
							continue
						var ckey := Vector2i(int(floor((wx - min_x) / chunk_size)), int(floor((wz - min_z) / chunk_size)))
						if not buckets.has(ckey):
							buckets[ckey] = []
						var s := rng.randf_range(0.78, 1.24) * (1.08 if near_pond else 1.0)
						var xf := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s * rng.randf_range(0.90, 1.20), s)), Vector3(wx, wy - 0.015, wz))
						buckets[ckey].append(xf)
						total_placed += 1
			x += step
		z += step

	var container := Node3D.new()
	container.name = "UltraBankFlora"
	container.visible = false

	var c_idx := 0
	for ckey in buckets.keys():
		var xforms: Array = buckets[ckey]
		if xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = bank_mesh
		mm.instance_count = xforms.size()
		for i in range(xforms.size()):
			mm.set_instance_transform(i, xforms[i])
			mm.set_instance_custom_data(i, Color(rng.randf_range(0.90, 1.08), rng.randf_range(0.92, 1.07), rng.randf_range(0.86, 1.03), rng.randf_range(0.05, 0.99)))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "UltraBankFloraChunk_%d" % c_idx
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 112.0
		mmi.visibility_range_end_margin = 20.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		container.add_child(mmi)
		if persist_for_save:
			mmi.owner = scene_root
		c_idx += 1

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


static func _create_water_noise_texture(seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = seed_val
	n.frequency = freq
	n.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 128
	tex.height = 128
	tex.seamless = true
	tex.as_normal_map = as_normal
	if as_normal:
		tex.bump_strength = 4.5
	tex.noise = n
	return tex


static func _extract_collision_poly_and_y(obj: CollisionObject3D) -> Dictionary:
	var xf: Transform3D = obj.global_transform if obj.is_inside_tree() else obj.transform
	var poly := PackedVector2Array()
	var sum_y := 0.0
	var y_cnt := 0
	for meta_k in ["boundary_polygon", "water_points"]:
		if obj.has_meta(meta_k):
			var mv = obj.get_meta(meta_k)
			if mv is PackedVector2Array and (mv as PackedVector2Array).size() >= 3:
				for p in (mv as PackedVector2Array):
					var wp := xf * Vector3(p.x, 0.0, p.y)
					poly.append(Vector2(wp.x, wp.z))
	for sub in obj.get_children():
		if sub is CollisionPolygon3D and (sub as CollisionPolygon3D).polygon.size() >= 3:
			var cp := sub as CollisionPolygon3D
			if poly.is_empty():
				for p in cp.polygon:
					var wp := xf * (cp.transform * Vector3(p.x, 0.0, p.y))
					poly.append(Vector2(wp.x, wp.z))
		elif sub is CollisionShape3D and (sub as CollisionShape3D).shape != null:
			var cs := sub as CollisionShape3D
			var cxf := xf * cs.transform
			if cs.shape is ConcavePolygonShape3D:
				var faces := (cs.shape as ConcavePolygonShape3D).get_faces()
				for fi in range(faces.size()):
					var wv := cxf * faces[fi]
					sum_y += wv.y
					y_cnt += 1
				if poly.is_empty() and faces.size() >= 3:
					poly = CourseDetailEnhancer._extract_boundary_polygon_from_faces(faces, cxf)
			elif cs.shape is BoxShape3D:
				var hs := (cs.shape as BoxShape3D).size * 0.5
				sum_y += cxf.origin.y - hs.y
				y_cnt += 1
				if poly.is_empty():
					var corners: Array[Vector3] = [Vector3(-hs.x, 0.0, -hs.z), Vector3(hs.x, 0.0, -hs.z), Vector3(hs.x, 0.0, hs.z), Vector3(-hs.x, 0.0, hs.z)]
					for corner in corners:
						var wp: Vector3 = cxf * corner
						poly.append(Vector2(wp.x, wp.z))
	var r := Rect2()
	if poly.size() >= 3:
		r = Rect2(poly[0], Vector2.ZERO)
		for p in poly:
			r = r.expand(p)
	var avg_y := (sum_y / float(y_cnt)) if y_cnt > 0 else xf.origin.y
	return {"poly": poly, "aabb": r, "avg_y": avg_y, "has_y": (y_cnt > 0 or absf(xf.origin.y) > 0.01)}


## Repairs already-saved course scenes where an open-boundary lake (e.g. Lake Coeur d'Alene)
## lost its water mesh and left an artificial closing-chord dike ridge across a dry carved basin.
static func ensure_unwatered_lake_and_dike_repair(scene_root: Node, enabled: bool) -> void:
	if scene_root == null:
		return
	var existing := scene_root.get_node_or_null("water_UltraRecovered") as MeshInstance3D
	var existing_sb := scene_root.get_node_or_null("water_Static_UltraRecovered") as StaticBody3D
	var reg_skirt_restore := scene_root.find_child("RegionalDemSkirt", true, false) as MeshInstance3D
	if not enabled:
		if existing != null:
			existing.visible = false
		if existing_sb != null:
			existing_sb.collision_layer = 0
			existing_sb.set_meta("is_water", false)
		if reg_skirt_restore != null and reg_skirt_restore.has_meta("_ultra_orig_skirt_mesh"):
			var om = reg_skirt_restore.get_meta("_ultra_orig_skirt_mesh")
			if om is Mesh:
				reg_skirt_restore.mesh = om
				reg_skirt_restore.remove_meta("_ultra_orig_skirt_mesh")
		var ts_off := scene_root.find_child("TerrainStatic", true, false) as StaticBody3D
		if ts_off != null and ts_off.has_meta("_ultra_orig_terrain_faces"):
			var of = ts_off.get_meta("_ultra_orig_terrain_faces")
			if of is PackedVector3Array:
				for sub in ts_off.get_children():
					if sub is CollisionShape3D and (sub as CollisionShape3D).shape is ConcavePolygonShape3D:
						((sub as CollisionShape3D).shape as ConcavePolygonShape3D).set_faces(of as PackedVector3Array)
		scene_root.remove_meta("_ultra_excluded_polys_cache")
		return
	if existing != null:
		existing.visible = true
		if existing_sb != null:
			existing_sb.collision_layer = 1
			existing_sb.set_meta("is_water", true)
		var ts_re := scene_root.find_child("TerrainStatic", true, false) as StaticBody3D
		if ts_re != null and ts_re.has_meta("_ultra_repaired_terrain_faces"):
			var rf = ts_re.get_meta("_ultra_repaired_terrain_faces")
			if rf is PackedVector3Array:
				for sub in ts_re.get_children():
					if sub is CollisionShape3D and (sub as CollisionShape3D).shape is ConcavePolygonShape3D:
						((sub as CollisionShape3D).shape as ConcavePolygonShape3D).set_faces(rf as PackedVector3Array)
		scene_root.remove_meta("_ultra_excluded_polys_cache")
		return

	var existing_water := _collect_water_polygons(scene_root)
	if not existing_water.is_empty():
		return

	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null or terrain.mesh.get_surface_count() == 0:
		return

	var sat_img: Image = null
	var candidate_dirs: Array[String] = []
	if not scene_root.scene_file_path.is_empty():
		candidate_dirs.append(scene_root.scene_file_path.get_base_dir())
	var hg_file := String(terrain.get_meta("terrain_height_grid_file", ""))
	if not hg_file.is_empty() and hg_file.is_absolute_path():
		candidate_dirs.append(hg_file.get_base_dir())
	var reg_skirt := scene_root.find_child("RegionalDemSkirt", true, false)
	if reg_skirt != null:
		var af := String(reg_skirt.get_meta("regional_aerial_file", ""))
		if not af.is_empty() and af.is_absolute_path():
			candidate_dirs.append(af.get_base_dir())
	if scene_root.has_meta("course_dir"):
		candidate_dirs.append(String(scene_root.get_meta("course_dir", "")))
	if not scene_root.name.is_empty():
		candidate_dirs.append("user://courses/" + String(scene_root.name))
	for d in candidate_dirs:
		if d.is_empty():
			continue
		var sat_p := d.path_join("satellite.png")
		if FileAccess.file_exists(sat_p):
			var img := Image.new()
			if img.load(sat_p) == OK and not img.is_empty():
				sat_img = img
				break
	if sat_img == null:
		return

	var height_info := get_cached_terrain_height_lookup(scene_root)
	var t_aabb := terrain.mesh.get_aabb()
	var t_gx: float = terrain.global_position.x if terrain.is_inside_tree() else terrain.position.x
	var t_gz: float = terrain.global_position.z if terrain.is_inside_tree() else terrain.position.z
	var min_x: float = t_gx + t_aabb.position.x
	var min_z: float = t_gz + t_aabb.position.z
	var max_x: float = min_x + t_aabb.size.x
	var max_z: float = min_z + t_aabb.size.z
	var size_x: float = maxf(max_x - min_x, 1.0)
	var size_z: float = maxf(max_z - min_z, 1.0)
	var min_ter_y: float = t_aabb.position.y

	var keep_dry_polys: Array[Dictionary] = []
	var sunken_play_polys: Array[Dictionary] = []
	var min_mainland_play_y := 9999.0

	for ch in scene_root.find_children("*", "CollisionObject3D", true, false):
		var co := ch as CollisionObject3D
		if co == null:
			continue
		var nm := String(co.name).to_lower()
		var is_play := nm.begins_with("green_") or nm.begins_with("fairway_") or nm.begins_with("tee_") or nm.begins_with("bunker_")
		var is_road_or_bld := nm.begins_with("road_") or nm.begins_with("house_") or nm.begins_with("building_") or nm.begins_with("clubhouse_") or nm.begins_with("cartpath_") or nm.begins_with("cartbridge_")
		if not is_play and not is_road_or_bld:
			continue
		var extracted := _extract_collision_poly_and_y(co)
		var poly: PackedVector2Array = extracted["poly"]
		var rect: Rect2 = extracted["aabb"]
		if poly.size() < 3:
			continue
		var pad := 14.0 if is_play else 8.0
		var entry := {"poly": poly, "aabb": rect, "aabb_pad": rect.grow(pad), "pad": pad, "is_play": is_play, "avg_y": float(extracted["avg_y"]), "has_y": bool(extracted["has_y"])}
		keep_dry_polys.append(entry)

	const MASK_N := 256
	var mask_step_x := size_x / float(MASK_N - 1)
	var mask_step_z := size_z / float(MASK_N - 1)
	var inv_mx := float(MASK_N - 1) / size_x
	var inv_mz := float(MASK_N - 1) / size_z

	var sat_blue_grid := PackedFloat32Array()
	sat_blue_grid.resize(MASK_N * MASK_N)
	var sw := sat_img.get_width()
	var sh := sat_img.get_height()
	for mz in range(MASK_N):
		var uz := clampi(int(float(mz) / float(MASK_N - 1) * float(sh - 1)), 0, sh - 1)
		var row_off := mz * MASK_N
		for mx in range(MASK_N):
			var ux := clampi(int(float(mx) / float(MASK_N - 1) * float(sw - 1)), 0, sw - 1)
			var hits := 0
			for dz in [-1, 0, 1]:
				var pz := clampi(uz + dz, 0, sh - 1)
				for dx in [-1, 0, 1]:
					var px_x := clampi(ux + dx, 0, sw - 1)
					var c := sat_img.get_pixel(px_x, pz)
					if c.b > c.r + 0.045 and c.b > c.g * 0.88 and c.get_luminance() < 0.36:
						hits += 1
			sat_blue_grid[row_off + mx] = float(hits) / 9.0

	var dry_mask_grid := PackedByteArray()
	dry_mask_grid.resize(MASK_N * MASK_N)
	dry_mask_grid.fill(0)
	for d_entry in keep_dry_polys:
		var pl: PackedVector2Array = d_entry["poly"]
		var pad: float = float(d_entry["pad"])
		var r_p: Rect2 = (d_entry["aabb"] as Rect2).grow(pad + 2.0)
		var ix0 := clampi(int(floor((r_p.position.x - min_x) * inv_mx)), 0, MASK_N - 1)
		var ix1 := clampi(int(ceil((r_p.end.x - min_x) * inv_mx)), 0, MASK_N - 1)
		var iz0 := clampi(int(floor((r_p.position.y - min_z) * inv_mz)), 0, MASK_N - 1)
		var iz1 := clampi(int(ceil((r_p.end.y - min_z) * inv_mz)), 0, MASK_N - 1)
		var pad_sq := pad * pad
		for mz in range(iz0, iz1 + 1):
			var wz := min_z + float(mz) * mask_step_z
			var row_off := mz * MASK_N
			for mx in range(ix0, ix1 + 1):
				if dry_mask_grid[row_off + mx] != 0:
					continue
				var wx := min_x + float(mx) * mask_step_x
				var pt := Vector2(wx, wz)
				if Geometry2D.is_point_in_polygon(pt, pl):
					dry_mask_grid[row_off + mx] = 1
					continue
				for k in range(pl.size()):
					var cp := Geometry2D.get_closest_point_to_segment(pt, pl[k], pl[(k + 1) % pl.size()])
					if pt.distance_squared_to(cp) < pad_sq:
						dry_mask_grid[row_off + mx] = 1
						break

	var sample_sat_blue := func(wx: float, wz: float) -> float:
		var ix := clampi(int(round((wx - min_x) * inv_mx)), 0, MASK_N - 1)
		var iz := clampi(int(round((wz - min_z) * inv_mz)), 0, MASK_N - 1)
		return sat_blue_grid[iz * MASK_N + ix]

	for k_entry in keep_dry_polys:
		if not bool(k_entry["is_play"]) or not bool(k_entry["has_y"]):
			continue
		var py := float(k_entry["avg_y"])
		var cen := (k_entry["aabb"] as Rect2).get_center()
		var ter_cen_y := CourseDetailEnhancer._sample_height(cen.x, cen.y, height_info, py)
		var in_lake_blue: bool = float(sample_sat_blue.call(cen.x, cen.y)) >= 0.35
		if py < -4.5 and (py > ter_cen_y + 0.4 or in_lake_blue or py <= min_ter_y + 3.6):
			sunken_play_polys.append(k_entry)
		else:
			min_mainland_play_y = minf(min_mainland_play_y, py)

	var is_near_dry_zone := func(wx: float, wz: float, extra_pad: float) -> bool:
		var ix := clampi(int(round((wx - min_x) * inv_mx)), 0, MASK_N - 1)
		var iz := clampi(int(round((wz - min_z) * inv_mz)), 0, MASK_N - 1)
		if extra_pad < 0.0:
			var px_pt := Vector2(wx, wz)
			for d_entry in keep_dry_polys:
				var r_s: Rect2 = (d_entry["aabb"] as Rect2).grow(maxf(0.0, float(d_entry["pad"]) + extra_pad))
				if r_s.has_point(px_pt):
					if Geometry2D.is_point_in_polygon(px_pt, d_entry["poly"] as PackedVector2Array):
						return true
			return false
		return dry_mask_grid[iz * MASK_N + ix] != 0

	var gn := 120
	var blue_low_count := 0
	var total_cells := gn * gn
	var shelf_bins := {}
	for gz in range(gn):
		var wz := lerpf(min_z, max_z, (float(gz) + 0.5) / float(gn))
		for gx in range(gn):
			var wx := lerpf(min_x, max_x, (float(gx) + 0.5) / float(gn))
			if sample_sat_blue.call(wx, wz) < 0.55:
				continue
			var hy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
			if hy > min_ter_y + 4.8:
				continue
			if is_near_dry_zone.call(wx, wz, 2.0):
				continue
			blue_low_count += 1
			if hy >= min_ter_y + 0.9:
				var hy_n := CourseDetailEnhancer._sample_height(wx + 8.0, wz, height_info, hy)
				var hy_s := CourseDetailEnhancer._sample_height(wx, wz + 8.0, height_info, hy)
				if absf(hy_n - hy) < 0.25 and absf(hy_s - hy) < 0.25:
					var bk := int(round(hy * 4.0))
					shelf_bins[bk] = int(shelf_bins.get(bk, 0)) + 1

	if blue_low_count < int(float(total_cells) * 0.06):
		return

	var best_bk := 0
	var best_cnt := 0
	for bk in shelf_bins.keys():
		var c: int = int(shelf_bins[bk])
		if c > best_cnt:
			best_cnt = c
			best_bk = int(bk)
	var shelf_y := float(best_bk) * 0.25 if best_cnt > 12 else (min_ter_y + 2.1)
	var lake_y := shelf_y - 0.22
	if min_mainland_play_y < 9000.0:
		lake_y = minf(lake_y, min_mainland_play_y - 1.25)
	for sp in sunken_play_polys:
		lake_y = minf(lake_y, float(sp["avg_y"]) - 0.20)

	scene_root.set_meta("repaired_lake_surface_y", lake_y)
	var bed_y := lake_y - 1.30

	# Flatten closing-chord dike ridge and outer shelf under lake level in mesh & cached grid
	var arr := terrain.mesh.surface_get_arrays(0)
	var orig_mat := terrain.mesh.surface_get_material(0)
	var verts := arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var norms := arr[Mesh.ARRAY_NORMAL] as PackedVector3Array if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var has_norms := norms.size() == verts.size()
	var changed_verts := false
	for vi in range(verts.size()):
		var v := verts[vi]
		var wx := v.x + t_gx
		var wz := v.z + t_gz
		var in_sunken := false
		for sp in sunken_play_polys:
			var r_s: Rect2 = (sp["aabb"] as Rect2).grow(4.5)
			if r_s.has_point(Vector2(wx, wz)):
				var pl: PackedVector2Array = sp["poly"]
				var pt := Vector2(wx, wz)
				if Geometry2D.is_point_in_polygon(pt, pl):
					var tgt_isl := float(sp["avg_y"]) - 0.04
					if v.y < tgt_isl:
						verts[vi] = Vector3(v.x, tgt_isl, v.z)
						if has_norms:
							norms[vi] = Vector3.UP
						changed_verts = true
					in_sunken = true
					break
				for k in range(pl.size()):
					var cp := Geometry2D.get_closest_point_to_segment(pt, pl[k], pl[(k + 1) % pl.size()])
					var d := pt.distance_to(cp)
					if d < 4.5:
						var w_i := 1.0 - smoothstep(0.5, 4.5, d)
						var tgt_edge := lerpf(bed_y, float(sp["avg_y"]) - 0.04, w_i)
						if absf(v.y - tgt_edge) > 0.02:
							verts[vi] = Vector3(v.x, tgt_edge, v.z)
							if has_norms:
								norms[vi] = norms[vi].lerp(Vector3.UP, 0.7).normalized()
							changed_verts = true
						in_sunken = true
						break
		if in_sunken:
			continue
		if v.y > lake_y + 2.80:
			continue
		var bf: float = sample_sat_blue.call(wx, wz)
		if bf < 0.40:
			continue
		if is_near_dry_zone.call(wx, wz, 0.0):
			continue
		var w_b := clampf((bf - 0.35) / 0.45, 0.0, 1.0)
		var target_y := lerpf(v.y, bed_y, w_b)
		if target_y < v.y - 0.01:
			verts[vi] = Vector3(v.x, target_y, v.z)
			if has_norms:
				norms[vi] = norms[vi].lerp(Vector3.UP, w_b).normalized()
			changed_verts = true

	if changed_verts:
		arr[Mesh.ARRAY_VERTEX] = verts
		if has_norms:
			arr[Mesh.ARRAY_NORMAL] = norms
		var new_mesh := ArrayMesh.new()
		new_mesh.add_surface_from_arrays(Mesh.PrimitiveType.PRIMITIVE_TRIANGLES, arr)
		if orig_mat != null:
			new_mesh.surface_set_material(0, orig_mat)
		terrain.mesh = new_mesh
		terrain.set_meta("ultra_dike_repaired", true)

		var ts := scene_root.find_child("TerrainStatic", true, false) as StaticBody3D
		if ts != null:
			var new_faces := new_mesh.get_faces()
			if not terrain.transform.is_equal_approx(ts.transform):
				var rel_xf := ts.transform.affine_inverse() * terrain.transform
				var xf_faces := PackedVector3Array()
				xf_faces.resize(new_faces.size())
				for fi in range(new_faces.size()):
					xf_faces[fi] = rel_xf * new_faces[fi]
				new_faces = xf_faces
			for sub in ts.get_children():
				if sub is CollisionShape3D and (sub as CollisionShape3D).shape is ConcavePolygonShape3D:
					var conc := (sub as CollisionShape3D).shape as ConcavePolygonShape3D
					if not ts.has_meta("_ultra_orig_terrain_faces"):
						ts.set_meta("_ultra_orig_terrain_faces", conc.get_faces())
					ts.set_meta("_ultra_repaired_terrain_faces", new_faces)
					conc.set_faces(new_faces)

		if bool(height_info.get("is_regular_grid", false)):
			var h_arr_v = height_info.get("height_array", null)
			if h_arr_v is PackedFloat32Array:
				var h_arr := (h_arr_v as PackedFloat32Array).duplicate()
				var cols := int(height_info.get("cols", 0))
				var rows := int(height_info.get("rows", 0))
				var g_min_x := float(height_info.get("grid_min_x", min_x))
				var g_max_x := float(height_info.get("grid_max_x", max_x))
				var g_min_z := float(height_info.get("grid_min_z", min_z))
				var g_max_z := float(height_info.get("grid_max_z", max_z))
				if cols >= 2 and rows >= 2 and h_arr.size() == cols * rows:
					for rz in range(rows):
						var wz := lerpf(g_min_z, g_max_z, float(rz) / float(rows - 1))
						for rx in range(cols):
							var idx := rz * cols + rx
							var hy := h_arr[idx]
							var wx := lerpf(g_min_x, g_max_x, float(rx) / float(cols - 1))
							var handled := false
							for sp in sunken_play_polys:
								if (sp["aabb"] as Rect2).grow(4.5).has_point(Vector2(wx, wz)):
									var pl: PackedVector2Array = sp["poly"]
									var pt := Vector2(wx, wz)
									if Geometry2D.is_point_in_polygon(pt, pl):
										h_arr[idx] = maxf(hy, float(sp["avg_y"]) - 0.04)
										handled = true
										break
							if handled or hy > lake_y + 2.80:
								continue
							var bf: float = sample_sat_blue.call(wx, wz)
							if bf >= 0.40 and not is_near_dry_zone.call(wx, wz, 0.0):
								var w_b := clampf((bf - 0.35) / 0.45, 0.0, 1.0)
								var tgt := lerpf(hy, bed_y, w_b)
								if tgt < hy:
									h_arr[idx] = tgt
					height_info["height_array"] = h_arr
					height_info["mesh_id"] = terrain.mesh.get_instance_id()
					scene_root.set_meta("_ultra_height_lookup_cache", {
						"terrain_id": terrain.get_instance_id(),
						"mesh_id": terrain.mesh.get_instance_id(),
						"info": height_info
					})

	# Build a continuous water sheet covering the repaired lake basin, plus smooth feathering into RegionalDemSkirt on lake-exiting borders
	var wgrid := 176
	var wcell_x := size_x / float(wgrid)
	var wcell_z := size_z / float(wgrid)
	var wmask := PackedByteArray()
	wmask.resize((wgrid + 1) * (wgrid + 1))
	for gz in range(wgrid + 1):
		var wz := min_z + float(gz) * wcell_z
		for gx in range(wgrid + 1):
			var wx := min_x + float(gx) * wcell_x
			var hy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
			if hy <= lake_y + 0.45 and sample_sat_blue.call(wx, wz) >= 0.30 and not is_near_dry_zone.call(wx, wz, -6.0):
				wmask[gz * (wgrid + 1) + gx] = 1

	var reg_skirt_mi := reg_skirt as MeshInstance3D
	var border_has_water := func(cx: float, cz: float) -> bool:
		var gx_b := clampi(int(round((cx - min_x) / maxf(wcell_x, 0.01))), 0, wgrid)
		var gz_b := clampi(int(round((cz - min_z) / maxf(wcell_z, 0.01))), 0, wgrid)
		for dz_b in [-1, 0, 1]:
			var tz := clampi(gz_b + dz_b, 0, wgrid)
			for dx_b in [-1, 0, 1]:
				var tx := clampi(gx_b + dx_b, 0, wgrid)
				if wmask[tz * (wgrid + 1) + tx] != 0:
					return true
		return false

	if reg_skirt_mi != null and reg_skirt_mi.mesh != null and reg_skirt_mi.mesh.get_surface_count() > 0:
		var s_mesh := reg_skirt_mi.mesh
		var s_arr := s_mesh.surface_get_arrays(0)
		var s_mat := s_mesh.surface_get_material(0)
		var s_verts := s_arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var s_xf := reg_skirt_mi.transform
		var s_inv := s_xf.affine_inverse()
		var s_changed := false
		for svi in range(s_verts.size()):
			var wv := s_xf * s_verts[svi]
			if wv.y > lake_y + 0.55:
				continue
			var cx := clampf(wv.x, min_x, max_x)
			var cz := clampf(wv.z, min_z, max_z)
			var d_out := Vector2(wv.x - cx, wv.z - cz).length()
			if d_out > 380.0:
				continue
			if not border_has_water.call(cx, cz):
				continue
			if is_near_dry_zone.call(cx, cz, 0.0):
				continue
			var feather_t := smoothstep(140.0, 380.0, d_out)
			var target_sy := lerpf(bed_y, wv.y, feather_t)
			if target_sy < wv.y - 0.02:
				var lv := s_inv * Vector3(wv.x, target_sy, wv.z)
				s_verts[svi] = lv
				s_changed = true
		if s_changed:
			if not reg_skirt_mi.has_meta("_ultra_orig_skirt_mesh"):
				reg_skirt_mi.set_meta("_ultra_orig_skirt_mesh", s_mesh)
			s_arr[Mesh.ARRAY_VERTEX] = s_verts
			var new_smesh := ArrayMesh.new()
			new_smesh.add_surface_from_arrays(Mesh.PrimitiveType.PRIMITIVE_TRIANGLES, s_arr)
			if s_mat != null:
				new_smesh.surface_set_material(0, s_mat)
			reg_skirt_mi.mesh = new_smesh

	var wst := SurfaceTool.new()
	wst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad_count := [0]
	var add_water_quad := func(ax0: float, ax1: float, az0: float, az1: float, au0: float, au1: float, av0: float, av1: float) -> void:
		var p00 := Vector3(ax0, lake_y, az0)
		var p10 := Vector3(ax1, lake_y, az0)
		var p01 := Vector3(ax0, lake_y, az1)
		var p11 := Vector3(ax1, lake_y, az1)
		wst.set_normal(Vector3.UP); wst.set_uv(Vector2(au0, av0)); wst.add_vertex(p00)
		wst.set_normal(Vector3.UP); wst.set_uv(Vector2(au1, av0)); wst.add_vertex(p10)
		wst.set_normal(Vector3.UP); wst.set_uv(Vector2(au1, av1)); wst.add_vertex(p11)
		wst.set_normal(Vector3.UP); wst.set_uv(Vector2(au0, av0)); wst.add_vertex(p00)
		wst.set_normal(Vector3.UP); wst.set_uv(Vector2(au1, av1)); wst.add_vertex(p11)
		wst.set_normal(Vector3.UP); wst.set_uv(Vector2(au0, av1)); wst.add_vertex(p01)
		quad_count[0] += 1

	var quad_filled := PackedByteArray()
	quad_filled.resize(wgrid * wgrid)
	for gz in range(wgrid):
		var wz0 := min_z + float(gz) * wcell_z
		var wz1 := wz0 + wcell_z
		for gx in range(wgrid):
			var i00 := gz * (wgrid + 1) + gx
			var i10 := i00 + 1
			var i01 := (gz + 1) * (wgrid + 1) + gx
			var i11 := i01 + 1
			if (wmask[i00] + wmask[i10] + wmask[i01] + wmask[i11]) == 0:
				continue
			quad_filled[gz * wgrid + gx] = 1
			var wx0 := min_x + float(gx) * wcell_x
			var wx1 := wx0 + wcell_x
			var u0 := float(gx) / float(wgrid) * 28.0
			var u1 := float(gx + 1) / float(wgrid) * 28.0
			var v0 := float(gz) / float(wgrid) * 28.0
			var v1 := float(gz + 1) / float(wgrid) * 28.0
			add_water_quad.call(wx0, wx1, wz0, wz1, u0, u1, v0, v1)

	if reg_skirt_mi != null:
		var apron_rings := [0.0, 80.0, 175.0, 280.0, 400.0]
		for ring_i in range(apron_rings.size() - 1):
			var d0: float = apron_rings[ring_i]
			var d1: float = apron_rings[ring_i + 1]
			for gx in range(wgrid):
				var ax0 := min_x + float(gx) * wcell_x
				var ax1 := ax0 + wcell_x
				var u0 := float(gx) / float(wgrid) * 28.0
				var u1 := float(gx + 1) / float(wgrid) * 28.0
				if wmask[gx] != 0 and wmask[gx + 1] != 0:
					add_water_quad.call(ax0, ax1, min_z - d1, min_z - d0, u0, u1, -d1 / size_z * 28.0, -d0 / size_z * 28.0)
				if wmask[wgrid * (wgrid + 1) + gx] != 0 and wmask[wgrid * (wgrid + 1) + gx + 1] != 0:
					add_water_quad.call(ax0, ax1, max_z + d0, max_z + d1, u0, u1, 28.0 + d0 / size_z * 28.0, 28.0 + d1 / size_z * 28.0)
			for gz in range(wgrid):
				var az0 := min_z + float(gz) * wcell_z
				var az1 := az0 + wcell_z
				var v0 := float(gz) / float(wgrid) * 28.0
				var v1 := float(gz + 1) / float(wgrid) * 28.0
				if wmask[gz * (wgrid + 1)] != 0 and wmask[(gz + 1) * (wgrid + 1)] != 0:
					add_water_quad.call(min_x - d1, min_x - d0, az0, az1, -d1 / size_x * 28.0, -d0 / size_x * 28.0, v0, v1)
				if wmask[gz * (wgrid + 1) + wgrid] != 0 and wmask[(gz + 1) * (wgrid + 1) + wgrid] != 0:
					add_water_quad.call(max_x + d0, max_x + d1, az0, az1, 28.0 + d0 / size_x * 28.0, 28.0 + d1 / size_x * 28.0, v0, v1)
		for cx_side in [0, 1]:
			for cz_side in [0, 1]:
				var c_idx := (0 if cz_side == 0 else wgrid) * (wgrid + 1) + (0 if cx_side == 0 else wgrid)
				if wmask[c_idx] == 0:
					continue
				for r_x in range(apron_rings.size() - 1):
					var dx0: float = apron_rings[r_x]
					var dx1: float = apron_rings[r_x + 1]
					var qx0 := (min_x - dx1) if cx_side == 0 else (max_x + dx0)
					var qx1 := (min_x - dx0) if cx_side == 0 else (max_x + dx1)
					for r_z in range(apron_rings.size() - 1):
						var dz0: float = apron_rings[r_z]
						var dz1: float = apron_rings[r_z + 1]
						var qz0 := (min_z - dz1) if cz_side == 0 else (max_z + dz0)
						var qz1 := (min_z - dz0) if cz_side == 0 else (max_z + dz1)
						add_water_quad.call(qx0, qx1, qz0, qz1, 0.0, 1.0, 0.0, 1.0)

	if quad_count[0] == 0:
		return

	var wmesh := wst.commit()
	if wmesh == null or wmesh.get_surface_count() == 0:
		return
	if ResourceLoader.exists("res://Courses/Environments/shaders/water_shader.gdshader"):
		var smat := ShaderMaterial.new()
		smat.shader = load("res://Courses/Environments/shaders/water_shader.gdshader") as Shader
		smat.set_shader_parameter("shallow_color", Color(0.12, 0.23, 0.18))
		smat.set_shader_parameter("deep_color", Color(0.03, 0.09, 0.11))
		smat.set_shader_parameter("absorbance", 2.6)
		smat.set_shader_parameter("depth_fade_distance", 1.2)
		smat.set_shader_parameter("roughness", 0.04)
		smat.set_shader_parameter("foam_amount", 0.12)
		smat.set_shader_parameter("foam_color", Color(0.68, 0.74, 0.70))
		smat.set_shader_parameter("wave_texture", _create_water_noise_texture(101, 0.045, false))
		smat.set_shader_parameter("normal1", _create_water_noise_texture(202, 0.06, true))
		smat.set_shader_parameter("normal2", _create_water_noise_texture(303, 0.08, true))
		smat.set_shader_parameter("wave_speed", 0.015)
		smat.set_shader_parameter("wave_scale", 12.0)
		smat.set_shader_parameter("height_scale", 0.025)
		wmesh.surface_set_material(0, smat)

	var wmi := MeshInstance3D.new()
	wmi.name = "water_UltraRecovered"
	wmi.mesh = wmesh
	wmi.set_meta("is_water", true)
	wmi.set_meta("ultra_recovered_water", true)
	wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene_root.add_child(wmi)

	# Build Layer-1 physics collider + shoreline contour rings so balls entering the recovered lake trigger water hazards
	var dir_edges := {}
	for gz_e in range(wgrid):
		for gx_e in range(wgrid):
			if quad_filled[gz_e * wgrid + gx_e] == 0:
				continue
			if gz_e == 0 or quad_filled[(gz_e - 1) * wgrid + gx_e] == 0:
				var k0 := Vector2i(gx_e, gz_e)
				if not dir_edges.has(k0): dir_edges[k0] = []
				(dir_edges[k0] as Array).append(Vector2i(gx_e + 1, gz_e))
			if gx_e == wgrid - 1 or quad_filled[gz_e * wgrid + gx_e + 1] == 0:
				var k1 := Vector2i(gx_e + 1, gz_e)
				if not dir_edges.has(k1): dir_edges[k1] = []
				(dir_edges[k1] as Array).append(Vector2i(gx_e + 1, gz_e + 1))
			if gz_e == wgrid - 1 or quad_filled[(gz_e + 1) * wgrid + gx_e] == 0:
				var k2 := Vector2i(gx_e + 1, gz_e + 1)
				if not dir_edges.has(k2): dir_edges[k2] = []
				(dir_edges[k2] as Array).append(Vector2i(gx_e, gz_e + 1))
			if gx_e == 0 or quad_filled[gz_e * wgrid + gx_e - 1] == 0:
				var k3 := Vector2i(gx_e, gz_e + 1)
				if not dir_edges.has(k3): dir_edges[k3] = []
				(dir_edges[k3] as Array).append(Vector2i(gx_e, gz_e))

	var water_rings: Array = []
	var main_water_ring := PackedVector2Array()
	while not dir_edges.is_empty():
		var start_k: Vector2i = dir_edges.keys()[0]
		var next_arr: Array = dir_edges[start_k]
		if next_arr.is_empty():
			dir_edges.erase(start_k)
			continue
		var nxt: Vector2i = next_arr.pop_back()
		if next_arr.is_empty():
			dir_edges.erase(start_k)
		var ring_pts := PackedVector2Array([
			Vector2(min_x + float(start_k.x) * wcell_x, min_z + float(start_k.y) * wcell_z),
			Vector2(min_x + float(nxt.x) * wcell_x, min_z + float(nxt.y) * wcell_z),
		])
		var guard := wgrid * wgrid + 16
		var cur_k := nxt
		while cur_k != start_k and guard > 0 and dir_edges.has(cur_k):
			guard -= 1
			var cand_arr: Array = dir_edges[cur_k]
			if cand_arr.is_empty():
				dir_edges.erase(cur_k)
				break
			var nxt2: Vector2i = cand_arr.pop_back()
			if cand_arr.is_empty():
				dir_edges.erase(cur_k)
			var wpt := Vector2(min_x + float(nxt2.x) * wcell_x, min_z + float(nxt2.y) * wcell_z)
			if ring_pts.size() >= 2:
				var prev_d := (ring_pts[ring_pts.size() - 1] - ring_pts[ring_pts.size() - 2]).normalized()
				var cur_d := (wpt - ring_pts[ring_pts.size() - 1]).normalized()
				if prev_d.dot(cur_d) > 0.999:
					ring_pts[ring_pts.size() - 1] = wpt
				else:
					ring_pts.append(wpt)
			else:
				ring_pts.append(wpt)
			cur_k = nxt2
		if ring_pts.size() >= 4 and ring_pts[ring_pts.size() - 1].is_equal_approx(ring_pts[0]):
			ring_pts.remove_at(ring_pts.size() - 1)
		if ring_pts.size() >= 3:
			water_rings.append(ring_pts)
			if ring_pts.size() > main_water_ring.size():
				main_water_ring = ring_pts

	var wsb := StaticBody3D.new()
	wsb.name = "water_Static_UltraRecovered"
	wsb.collision_layer = 1
	wsb.collision_mask = 0
	wsb.set_meta("surface_type", 2)
	wsb.set_meta("is_water", true)
	wsb.set_meta("ultra_recovered_water", true)
	if main_water_ring.size() >= 3:
		wsb.set_meta("water_points", main_water_ring)
	if not water_rings.is_empty():
		wsb.set_meta("water_rings", water_rings)
	var wcshape := CollisionShape3D.new()
	wcshape.name = "WaterCollisionShape"
	var wconcave := ConcavePolygonShape3D.new()
	wconcave.backface_collision = true
	wconcave.set_faces(wmesh.get_faces())
	wcshape.shape = wconcave
	wsb.add_child(wcshape)
	scene_root.add_child(wsb)
	scene_root.remove_meta("_ultra_excluded_polys_cache")

	# Prune pre-baked foliage (e.g., ThickRoughBushes / TreeChunk) that originally baked over un-watered lakebed
	for mm_node in scene_root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := mm_node as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.instance_count <= 0:
			continue
		var mname := String(mmi.name).to_lower()
		if mname.begins_with("shorelinereeds") or mname.begins_with("ultra"):
			continue
		if not (mname.contains("bush") or mname.contains("shrub") or mname.contains("fern") or mname.contains("treechunk")):
			continue
		var mm := mmi.multimesh
		var mxf := mmi.global_transform if mmi.is_inside_tree() else mmi.transform
		var icnt := mm.instance_count
		var stride := (12 if mm.transform_format == MultiMesh.TRANSFORM_3D else 8) + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
		var buf := mm.buffer
		var has_buf := (mm.transform_format == MultiMesh.TRANSFORM_3D and icnt > 0 and buf.size() == icnt * stride)
		var keep_idx: Array[int] = []
		var pruned := false
		for ii in range(icnt):
			var local_org: Vector3 = Vector3(buf[ii * stride + 3], buf[ii * stride + 7], buf[ii * stride + 11]) if has_buf else mm.get_instance_transform(ii).origin
			var wp := mxf * local_org
			var rep_gy := CourseDetailEnhancer._sample_height(wp.x, wp.z, height_info, wp.y)
			var is_submerged := (rep_gy <= lake_y + 0.22) or (wp.y <= lake_y + 0.25)
			if is_submerged and not is_near_dry_zone.call(wp.x, wp.z, -2.0):
				pruned = true
			else:
				keep_idx.append(ii)
		if pruned:
			var new_mm := MultiMesh.new()
			new_mm.transform_format = mm.transform_format
			new_mm.use_colors = mm.use_colors
			new_mm.use_custom_data = mm.use_custom_data
			new_mm.mesh = mm.mesh
			new_mm.instance_count = keep_idx.size()
			if has_buf:
				var new_buf := PackedFloat32Array()
				new_buf.resize(keep_idx.size() * stride)
				for ni in range(keep_idx.size()):
					var oi := keep_idx[ni]
					var src_off := oi * stride
					var dst_off := ni * stride
					for k in range(stride):
						new_buf[dst_off + k] = buf[src_off + k]
				new_mm.buffer = new_buf
			else:
				for ni in range(keep_idx.size()):
					var oi := keep_idx[ni]
					new_mm.set_instance_transform(ni, mm.get_instance_transform(oi))
					if mm.use_colors:
						new_mm.set_instance_color(ni, mm.get_instance_color(oi))
					if mm.use_custom_data:
						new_mm.set_instance_custom_data(ni, mm.get_instance_custom_data(oi))
			mmi.multimesh = new_mm


static func apply_ultra_water_and_reeds(scene_root: Node, enabled: bool) -> void:
	if scene_root == null:
		return
	var reed_nodes: Array[MultiMeshInstance3D] = []
	var root_reeds := scene_root.get_node_or_null("ShorelineReedsMultiMesh") as MultiMeshInstance3D
	if root_reeds != null:
		reed_nodes.append(root_reeds)
	for child in scene_root.find_children("*ShorelineReeds*", "MultiMeshInstance3D", true, false):
		var rm_node := child as MultiMeshInstance3D
		if rm_node != null and not reed_nodes.has(rm_node):
			reed_nodes.append(rm_node)

	for reeds in reed_nodes:
		if not reeds.has_meta("orig_ultra_reed_mat_saved"):
			reeds.set_meta("orig_ultra_reed_mat_saved", true)
			reeds.set_meta("orig_ultra_reed_mat", reeds.material_override)
		if enabled:
			if _ultra_reed_mat == null and ResourceLoader.exists("res://Courses/Environments/shaders/reeds_ultra.gdshader"):
				var rm := ShaderMaterial.new()
				rm.shader = load("res://Courses/Environments/shaders/reeds_ultra.gdshader") as Shader
				rm.set_shader_parameter("root_color", Color(0.11, 0.17, 0.07))
				rm.set_shader_parameter("tip_color", Color(0.34, 0.46, 0.17))
				rm.set_shader_parameter("dry_tip_color", Color(0.58, 0.50, 0.27))
				rm.set_shader_parameter("dry_tip_ratio", 0.62)
				rm.set_shader_parameter("head_ratio", 0.34)
				rm.set_shader_parameter("head_color", Color(0.30, 0.17, 0.09))
				rm.set_shader_parameter("head_fuzz_color", Color(0.66, 0.55, 0.38))
				rm.set_shader_parameter("sheath_color", Color(0.24, 0.28, 0.14))
				rm.set_shader_parameter("roughness", 0.76)
				rm.set_shader_parameter("specular", 0.04)
				rm.set_shader_parameter("backlight_color", Color(0.46, 0.64, 0.20))
				rm.set_shader_parameter("backlight_strength", 0.74)
				rm.set_shader_parameter("wind_strength", 0.085)
				rm.set_shader_parameter("max_render_distance", 650.0)
				rm.set_shader_parameter("fade_start_distance", 500.0)
				MobilePerformance.bind_ultra_noise_luts(rm)
				_ultra_reed_mat = rm
			if _ultra_reed_mat != null:
				reeds.material_override = _ultra_reed_mat
		else:
			reeds.material_override = reeds.get_meta("orig_ultra_reed_mat") as Material

	if enabled and _ultra_water_shader == null and ResourceLoader.exists("res://Courses/Environments/shaders/water_ultra.gdshader"):
		_ultra_water_shader = load("res://Courses/Environments/shaders/water_ultra.gdshader") as Shader

	var sun_dir := _find_sun_direction(scene_root)
	# Sync sky zenith & horizon colors from active Ultra lighting palette
	var sky_zenith := Color(0.24, 0.48, 0.82)
	var sky_horizon := Color(0.60, 0.76, 0.92)
	var sky_rot := HighFidelityLightingScript.get_ultra_hdri_rotation_rad(sun_dir)
	var sky_pano := HighFidelityLightingScript._get_ultra_hdri_sky_texture()
	for we in scene_root.find_children("*", "WorldEnvironment", true, false):
		var world_env := we as WorldEnvironment
		if world_env != null and world_env.environment != null:
			if world_env.environment.fog_light_color != Color.BLACK:
				sky_horizon = world_env.environment.fog_light_color
			var skydome := world_env.get_node_or_null("Skydome")
			if skydome != null and "atm_day_tint" in skydome:
				var day_tint: Color = skydome.get("atm_day_tint")
				sky_zenith = Color(day_tint.r * 0.43, day_tint.g * 0.57, day_tint.b * 0.71)
			break

	var water_nodes: Array[Node] = []
	for child in scene_root.find_children("*", "MeshInstance3D", true, false):
		var lname := child.name.to_lower()
		if lname.begins_with("water") or bool(child.get_meta("is_water", false)):
			water_nodes.append(child)

	for child in water_nodes:
		var mi := child as MeshInstance3D
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var mat := mi.material_override as ShaderMaterial
			if mat == null:
				mat = mi.mesh.surface_get_material(0) as ShaderMaterial
			if mat is ShaderMaterial:
				var sm := mat as ShaderMaterial
				if not mi.has_meta("orig_ultra_water_saved"):
					mi.set_meta("orig_ultra_water_saved", true)
					mi.set_meta("orig_water_shader", sm.shader)
					mi.set_meta("orig_water_shallow", sm.get_shader_parameter("shallow_color"))
					mi.set_meta("orig_water_deep", sm.get_shader_parameter("deep_color"))
					mi.set_meta("orig_water_rough", sm.get_shader_parameter("roughness"))
					mi.set_meta("orig_water_height", sm.get_shader_parameter("height_scale"))
					mi.set_meta("orig_water_zenith", sm.get_shader_parameter("sky_zenith_color"))
					mi.set_meta("orig_water_horizon", sm.get_shader_parameter("sky_horizon_color"))
					mi.set_meta("orig_water_ripple", sm.get_shader_parameter("ripple_strength"))
					mi.set_meta("orig_water_has_sky_pano", sm.get_shader_parameter("has_sky_panorama"))
				if enabled:
					if _ultra_water_shader != null:
						sm.shader = _ultra_water_shader
					sm.set_shader_parameter("shallow_color", Color(0.055, 0.095, 0.075))
					sm.set_shader_parameter("deep_color", Color(0.015, 0.038, 0.048))
					sm.set_shader_parameter("bank_ambient_color", Color(0.040, 0.068, 0.045))
					sm.set_shader_parameter("roughness", 0.032)
					sm.set_shader_parameter("height_scale", 0.016)
					sm.set_shader_parameter("sun_direction", sun_dir)
					sm.set_shader_parameter("sky_zenith_color", sky_zenith)
					sm.set_shader_parameter("sky_horizon_color", sky_horizon)
					sm.set_shader_parameter("planar_reflection_strength", 0.96)
					sm.set_shader_parameter("ripple_strength", 1.0)
					UltraLightingGlobals.bind_lighting_textures_to_material(sm)
					if sky_pano != null:
						sm.set_shader_parameter("sky_panorama", sky_pano)
						sm.set_shader_parameter("has_sky_panorama", true)
						sm.set_shader_parameter("sky_rotation_rad", sky_rot)
						sm.set_shader_parameter("sky_exposure", 1.02)
					else:
						sm.set_shader_parameter("has_sky_panorama", false)
				else:
					if mi.has_meta("orig_water_shader"):
						var orig_sh := mi.get_meta("orig_water_shader") as Shader
						if orig_sh != null:
							sm.shader = orig_sh
					if mi.has_meta("orig_water_shallow"):
						sm.set_shader_parameter("shallow_color", mi.get_meta("orig_water_shallow"))
					if mi.has_meta("orig_water_deep"):
						sm.set_shader_parameter("deep_color", mi.get_meta("orig_water_deep"))
					if mi.has_meta("orig_water_rough"):
						sm.set_shader_parameter("roughness", mi.get_meta("orig_water_rough"))
					if mi.has_meta("orig_water_height"):
						sm.set_shader_parameter("height_scale", mi.get_meta("orig_water_height"))
					if mi.has_meta("orig_water_zenith"):
						sm.set_shader_parameter("sky_zenith_color", mi.get_meta("orig_water_zenith"))
					if mi.has_meta("orig_water_horizon"):
						sm.set_shader_parameter("sky_horizon_color", mi.get_meta("orig_water_horizon"))
					if mi.has_meta("orig_water_ripple"):
						sm.set_shader_parameter("ripple_strength", mi.get_meta("orig_water_ripple"))
					if mi.has_meta("orig_water_has_sky_pano"):
						var orig_has_sky = mi.get_meta("orig_water_has_sky_pano")
						sm.set_shader_parameter("has_sky_panorama", orig_has_sky if orig_has_sky is bool else false)
					else:
						sm.set_shader_parameter("has_sky_panorama", false)


## Builds a fast 2D spatial hash index covering ALL cart path, cart bridge, and road
## polylines AND actual world-space mesh triangles so no 3D grass or wildflowers can ever
## spawn on or overhang paved/gravel paths and roadways.
static func build_path_exclusion_index(scene_root: Node, cart_margin: float = 0.85, road_margin: float = 1.15) -> Dictionary:
	const CELL_SIZE := 25.0
	var inv_cell := 1.0 / CELL_SIZE
	var segments: Array = []
	var tris: Array = []
	var grid: Dictionary = {}
	if scene_root == null:
		return { "segments": segments, "tris": tris, "grid": grid, "cell_size": CELL_SIZE }

	var cache_key := "%.3f_%.3f" % [cart_margin, road_margin]
	if scene_root.has_meta("_ultra_path_exclusion_cache"):
		var cache_map = scene_root.get_meta("_ultra_path_exclusion_cache")
		if cache_map is Dictionary and (cache_map as Dictionary).has(cache_key):
			return (cache_map as Dictionary)[cache_key] as Dictionary

	# 1. Collect polyline metadata from scene_root and any direct/nested course child
	var meta_hosts: Array[Node] = [scene_root]
	for child in scene_root.get_children():
		if child is Node3D and (child.has_meta("cart_path_polylines") or child.has_meta("road_polylines")):
			meta_hosts.append(child)
	for host in meta_hosts:
		for meta_key_cfg in [["cart_path_polylines", 1.35 + cart_margin], ["road_polylines", 4.2 + road_margin]]:
			var m_key: String = meta_key_cfg[0]
			var m_rad: float = float(meta_key_cfg[1])
			if not host.has_meta(m_key):
				continue
			var meta_lines = host.get_meta(m_key)
			if not (meta_lines is Array):
				continue
			for raw_line in meta_lines:
				if not ((raw_line is PackedVector2Array or raw_line is Array) and raw_line.size() >= 2):
					continue
				var pts := PackedVector2Array()
				for p in raw_line:
					if p is Vector2:
						pts.append(p)
					elif p is Vector3:
						pts.append(Vector2(p.x, p.z))
				for i in range(pts.size() - 1):
					var a: Vector2 = pts[i]
					var b: Vector2 = pts[i + 1]
					var seg := {
						"kind": 0,
						"a": a,
						"b": b,
						"radius": m_rad,
						"radius_sq": m_rad * m_rad,
						"aabb": Rect2(minf(a.x, b.x) - m_rad, minf(a.y, b.y) - m_rad, absf(b.x - a.x) + m_rad * 2.0, absf(b.y - a.y) + m_rad * 2.0)
					}
					segments.append(seg)
					_insert_exclusion_item(grid, seg, inv_cell)

	# 2. ALWAYS scan all actual cart path, cart bridge, and road MeshInstance3D triangles in world space
	for nd in scene_root.find_children("*", "MeshInstance3D", true, false):
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var rn := mi.name.to_lower()
		var pn := mi.get_parent().name.to_lower() if mi.get_parent() != null else ""
		var is_cart := rn.contains("cartpath") or rn.contains("cart_path") or rn.contains("cartbridge") or rn.contains("cart_bridge") \
			or pn.contains("cartpath") or pn.contains("cart_path") or mi.is_in_group("cart_paths")
		var is_road := (not is_cart) and (mi.is_in_group("roads") or rn.begins_with("road_") or rn == "roads" or pn.begins_with("road_") or pn == "roads")
		if not is_cart and not is_road:
			continue
		var margin := cart_margin if is_cart else road_margin
		var margin_sq := margin * margin
		var xform: Transform3D = mi.global_transform if mi.is_inside_tree() else mi.transform
		for s_idx in range(mi.mesh.get_surface_count()):
			var arrays := mi.mesh.surface_get_arrays(s_idx)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if verts.size() < 3:
				continue
			var indices = arrays[Mesh.ARRAY_INDEX]
			var has_idx: bool = (indices is PackedInt32Array and (indices as PackedInt32Array).size() >= 3)
			var tri_count: int = ((indices as PackedInt32Array).size() / 3) if has_idx else (verts.size() / 3)
			for t in range(tri_count):
				var i0: int = (indices as PackedInt32Array)[t * 3] if has_idx else (t * 3)
				var i1: int = (indices as PackedInt32Array)[t * 3 + 1] if has_idx else (t * 3 + 1)
				var i2: int = (indices as PackedInt32Array)[t * 3 + 2] if has_idx else (t * 3 + 2)
				if i0 >= verts.size() or i1 >= verts.size() or i2 >= verts.size():
					continue
				var w0 := xform * verts[i0]
				var w1 := xform * verts[i1]
				var w2 := xform * verts[i2]
				var a := Vector2(w0.x, w0.z)
				var b := Vector2(w1.x, w1.z)
				var c := Vector2(w2.x, w2.z)
				var min_x := minf(a.x, minf(b.x, c.x)) - margin
				var max_x := maxf(a.x, maxf(b.x, c.x)) + margin
				var min_y := minf(a.y, minf(b.y, c.y)) - margin
				var max_y := maxf(a.y, maxf(b.y, c.y)) + margin
				var tri_entry := {
					"kind": 1,
					"a": a,
					"b": b,
					"c": c,
					"margin_sq": margin_sq,
					"aabb": Rect2(min_x, min_y, max_x - min_x, max_y - min_y)
				}
				tris.append(tri_entry)
				_insert_exclusion_item(grid, tri_entry, inv_cell)

	var result := { "segments": segments, "tris": tris, "grid": grid, "cell_size": CELL_SIZE }
	var cache_out: Dictionary = scene_root.get_meta("_ultra_path_exclusion_cache") if scene_root.has_meta("_ultra_path_exclusion_cache") else {}
	cache_out[cache_key] = result
	scene_root.set_meta("_ultra_path_exclusion_cache", cache_out)
	return result


static func _insert_exclusion_item(grid: Dictionary, item: Dictionary, inv_cell: float) -> void:
	var aabb: Rect2 = item["aabb"]
	var min_gx := int(floor(aabb.position.x * inv_cell))
	var max_gx := int(floor(aabb.end.x * inv_cell))
	var min_gy := int(floor(aabb.position.y * inv_cell))
	var max_gy := int(floor(aabb.end.y * inv_cell))
	for gy in range(min_gy, max_gy + 1):
		for gx in range(min_gx, max_gx + 1):
			var key := Vector2i(gx, gy)
			if not grid.has(key):
				grid[key] = [item]
			else:
				grid[key].append(item)


static func _point_in_triangle_2d(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	var d1 := (p.x - b.x) * (a.y - b.y) - (a.x - b.x) * (p.y - b.y)
	var d2 := (p.x - c.x) * (b.y - c.y) - (b.x - c.x) * (p.y - c.y)
	var d3 := (p.x - a.x) * (c.y - a.y) - (c.x - a.x) * (p.y - a.y)
	var has_neg := (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
	var has_pos := (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
	return not (has_neg and has_pos)


static func is_point_on_path_or_road(wx: float, wz: float, exclusion_idx: Dictionary) -> bool:
	if exclusion_idx.is_empty():
		return false
	var grid: Dictionary = exclusion_idx.get("grid", {})
	if grid.is_empty():
		return false
	var cell_size: float = float(exclusion_idx.get("cell_size", 25.0))
	var key := Vector2i(int(floor(wx / cell_size)), int(floor(wz / cell_size)))
	if not grid.has(key):
		return false
	var pt := Vector2(wx, wz)
	var items: Array = grid[key]
	for item in items:
		var aabb: Rect2 = item["aabb"]
		if not aabb.has_point(pt):
			continue
		if int(item["kind"]) == 0:
			var closest := Geometry2D.get_closest_point_to_segment(pt, item["a"], item["b"])
			if pt.distance_squared_to(closest) <= float(item["radius_sq"]):
				return true
		else:
			var a: Vector2 = item["a"]
			var b: Vector2 = item["b"]
			var c: Vector2 = item["c"]
			if _point_in_triangle_2d(pt, a, b, c):
				return true
			var m_sq: float = float(item["margin_sq"])
			if pt.distance_squared_to(Geometry2D.get_closest_point_to_segment(pt, a, b)) <= m_sq:
				return true
			if pt.distance_squared_to(Geometry2D.get_closest_point_to_segment(pt, b, c)) <= m_sq:
				return true
			if pt.distance_squared_to(Geometry2D.get_closest_point_to_segment(pt, c, a)) <= m_sq:
				return true
	return false


static func _apply_desert_rough_flora_tier(container: Node3D, enabled: bool, quality_tier: String) -> void:
	if container == null:
		return
	var is_low := (quality_tier == "Low") or (not enabled)
	container.visible = not is_low
	if is_low:
		return
	var ratio := 1.0
	if quality_tier == "Medium":
		ratio = 0.45
	elif quality_tier == "High":
		ratio = 0.78
	for ch in container.get_children():
		if not (ch is MultiMeshInstance3D):
			continue
		var mmi := ch as MultiMeshInstance3D
		if mmi.multimesh == null:
			continue
		var max_cnt: int = int(mmi.get_meta("tier_max_count", mmi.multimesh.instance_count))
		if ratio >= 0.99:
			mmi.multimesh.visible_instance_count = -1
		else:
			mmi.multimesh.visible_instance_count = clampi(int(round(float(max_cnt) * ratio)), 1, mmi.multimesh.instance_count)


static func _read_mm_origin(mm: MultiMesh, buf: PackedFloat32Array, stride: int, idx: int) -> Vector3:
	if buf.size() >= (idx + 1) * stride:
		var bi := idx * stride
		return Vector3(buf[bi + 3], buf[bi + 7], buf[bi + 11])
	return mm.get_instance_transform(idx).origin


static func _is_desert_splat_clear(wx: float, wz: float, min_x: float, min_z: float, size_x: float, size_z: float, simg: Image, sw: int, sh: int, buf_m: float) -> bool:
	if simg == null or sw <= 0 or sh <= 0:
		return true
	var offsets := [
		Vector2(0.0, 0.0),
		Vector2(buf_m, 0.0),
		Vector2(-buf_m, 0.0),
		Vector2(0.0, buf_m),
		Vector2(0.0, -buf_m),
	]
	for off in offsets:
		var sx := clampi(int(((wx + (off as Vector2).x) - min_x) / size_x * float(sw)), 0, sw)
		var sz := clampi(int(((wz + (off as Vector2).y) - min_z) / size_z * float(sh)), 0, sh)
		var sc := simg.get_pixel(sx, sz)
		if sc.r > 0.08 or sc.g > 0.14 or sc.b > 0.10:
			return false
	return true


static func _load_desert_flora_mesh(asset_id: String, target_h: float, xz_mul: float, sun_dir: Vector3, upm_script, uif_script) -> ArrayMesh:
	if upm_script == null or not upm_script.ensure_mounted_if_present():
		return null
	var raw_mesh: ArrayMesh = upm_script.load_tree_lod_mesh(asset_id, 0)
	if raw_mesh == null:
		return null
	var aabb := raw_mesh.get_aabb()
	var vis_h := aabb.end.y if aabb.end.y > 0.25 else aabb.size.y
	if vis_h < 0.1:
		vis_h = 1.0
	var s_y := clampf(target_h / vis_h, 0.10, 1.50)
	var s_vec := Vector3(s_y * xz_mul, s_y, s_y * xz_mul)
	if uif_script != null:
		return uif_script._upgrade_glb_mesh_to_ultra_shaders(raw_mesh, asset_id, false, sun_dir, s_vec)
	return raw_mesh


static func _load_fallback_desert_bush_mesh(variant_idx: int) -> ArrayMesh:
	var bp := "res://addons/shapespark-low-poly-exterior-plants/meshes/bush-0%d-mesh.tscn" % ((variant_idx % 3) + 1)
	if not ResourceLoader.exists(bp):
		return null
	var ps := load(bp) as PackedScene
	if ps == null:
		return null
	var inst := ps.instantiate()
	if inst == null:
		return null
	var mi := inst as MeshInstance3D
	if mi == null:
		for c in inst.get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
				mi = c as MeshInstance3D
				break
	var out: ArrayMesh = null
	if mi != null and mi.mesh != null:
		var dup := mi.mesh.duplicate()
		if dup is ArrayMesh:
			out = dup as ArrayMesh
		if out != null:
			var aabb := out.get_aabb()
			var sy := 0.90 / maxf(aabb.size.y, 0.25)
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.50, 0.52, 0.36)
			mat.roughness = 0.88
			mat.metallic_specular = 0.06
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			var scaled_out := ArrayMesh.new()
			for s in range(out.get_surface_count()):
				var arr := out.surface_get_arrays(s)
				if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
					var verts := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
					for vi in range(verts.size()):
						var v := verts[vi]
						verts[vi] = Vector3(v.x * sy * 1.15, (v.y - aabb.position.y) * sy, v.z * sy * 1.15)
					arr[Mesh.ARRAY_VERTEX] = verts
				scaled_out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				scaled_out.surface_set_material(s, mat)
			out = scaled_out
	inst.free()
	return out


## Populates open Sonoran desert rough with signature saguaros, cholla cacti, agave/yucca rosettes,
## and muted sage/creosote scrub bushes so desert courses look richly textured while staying open.
static func ensure_desert_rough_flora(scene_root: Node, enabled: bool = true, persist_for_save: bool = false, quality_tier: String = "Ultra") -> Node3D:
	if scene_root == null:
		return null
	var existing := scene_root.get_node_or_null("DesertRoughFlora") as Node3D
	if not enabled:
		if existing != null:
			_apply_desert_rough_flora_tier(existing, false, quality_tier)
		return existing

	if not ResourceLoader.exists("res://HighFidelity/Foliage/biome_classifier.gd"):
		return null
	var bc_script = load("res://HighFidelity/Foliage/biome_classifier.gd")
	if bc_script == null or str(bc_script.detect_course_biome(scene_root)) != bc_script.DESERT_CANYON:
		return null

	if existing != null:
		_apply_desert_rough_flora_tier(existing, true, quality_tier)
		return existing

	var terrain := CourseDetailEnhancer._find_terrain_mesh_instance(scene_root)
	if terrain == null or terrain.mesh == null:
		return null

	var height_info := get_cached_terrain_height_lookup(scene_root)
	var min_x: float = height_info.get("min_x", -300.0)
	var max_x: float = height_info.get("max_x", 300.0)
	var min_z: float = height_info.get("min_z", -300.0)
	var max_z: float = height_info.get("max_z", 300.0)
	var size_x := maxf(max_x - min_x, 1.0)
	var size_z := maxf(max_z - min_z, 1.0)

	var splat_data := _get_splat_data(terrain)
	var simg: Image = splat_data["img"] as Image
	var sw := (simg.get_width() - 1) if simg != null else 0
	var sh := (simg.get_height() - 1) if simg != null else 0

	var path_exclusion := build_path_exclusion_index(scene_root, 1.35, 1.85)
	var excluded_polys := _collect_excluded_course_polygons(scene_root)
	# Also guard parking lots and driving ranges from cactus/scrub placement
	for child in scene_root.find_children("*", "CollisionObject3D", true, false):
		var cn := child.name.to_lower()
		if not (cn.contains("parking") or cn.contains("drivingrange") or cn.contains("range_")):
			continue
		var xf_c: Transform3D = (child as Node3D).global_transform if child.is_inside_tree() else (child as Node3D).transform
		for sub in child.get_children():
			if sub is CollisionPolygon3D and (sub as CollisionPolygon3D).polygon.size() >= 3:
				var cp := sub as CollisionPolygon3D
				var wpoly := PackedVector2Array()
				var r := Rect2()
				for pt in cp.polygon:
					var wp := xf_c * (cp.transform * Vector3(pt.x, 0.0, pt.y))
					var p2 := Vector2(wp.x, wp.z)
					wpoly.append(p2)
					r = Rect2(p2, Vector2.ZERO) if wpoly.size() == 1 else r.expand(p2)
				excluded_polys.append({ "poly": wpoly, "aabb": r.grow(1.5) })
				break
	var excluded_grid := _build_excluded_polys_grid(excluded_polys)

	var clearance_ctx: Dictionary = {}
	if ResourceLoader.exists("res://HighFidelity/Foliage/tree_clearance_validator.gd"):
		var tcv_script = load("res://HighFidelity/Foliage/tree_clearance_validator.gd")
		if tcv_script != null:
			clearance_ctx = tcv_script.build_clearance_context(scene_root)

	# Build a fast 40m corridor grid from fairways, greens, tees, bunkers, and cart paths
	var corridor_cells: Dictionary = {}
	var mark_rect_corridor := func(r: Rect2) -> void:
		var exp_r := r.grow(72.0)
		var x0 := int(floor(exp_r.position.x / 40.0))
		var x1 := int(floor((exp_r.position.x + exp_r.size.x) / 40.0))
		var z0 := int(floor(exp_r.position.y / 40.0))
		var z1 := int(floor((exp_r.position.y + exp_r.size.y) / 40.0))
		for gx in range(x0, x1 + 1):
			for gz in range(z0, z1 + 1):
				corridor_cells[Vector2i(gx, gz)] = true
	for r_key in ["fairway_rects", "green_rects", "tee_rects", "bunker_rects", "cart_rects"]:
		for rc in clearance_ctx.get(r_key, []):
			if rc is Rect2:
				mark_rect_corridor.call(rc as Rect2)

	# Index existing TreeChunk trunk cells so cacti and bushes never overlap tree trunks
	var tree_cells: Dictionary = {}
	var mmc := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mmc != null:
		for ch in mmc.get_children():
			if ch is MultiMeshInstance3D and ch.name.to_lower().begins_with("treechunk") and ch.multimesh != null:
				var tmm := (ch as MultiMeshInstance3D).multimesh
				var tbuf := tmm.buffer
				var tstride := 12 + (4 if tmm.use_colors else 0) + (4 if tmm.use_custom_data else 0)
				for ti in range(tmm.instance_count):
					var to := _read_mm_origin(tmm, tbuf, tstride, ti)
					tree_cells[Vector2i(int(floor(to.x / 3.5)), int(floor(to.z / 3.5)))] = true

	var tcv_check = load("res://HighFidelity/Foliage/tree_clearance_validator.gd") if ResourceLoader.exists("res://HighFidelity/Foliage/tree_clearance_validator.gd") else null
	var rep_lake_y: float = float(scene_root.get_meta("repaired_lake_surface_y", -99999.0))
	var area_ha := (size_x * size_z) / 10000.0

	var saguaro_cap := clampi(int(round(area_ha * 3.8)), 160, 750)
	var cholla_cap := clampi(int(round(area_ha * 10.0)), 400, 2200)
	var agave_cap := clampi(int(round(area_ha * 11.5)), 450, 2600)
	var bush_cap := clampi(int(round(area_ha * 18.0)), 800, 4200)

	var sag0_xforms: Array[Transform3D] = []
	var sag1_xforms: Array[Transform3D] = []
	var cholla_xforms: Array[Transform3D] = []
	var agave_xforms: Array[Transform3D] = []
	var bush0_xforms: Array[Transform3D] = []
	var bush0_customs: Array[Color] = []
	var bush1_xforms: Array[Transform3D] = []
	var bush1_customs: Array[Color] = []

	var occupied_sag: Dictionary = {}
	var occupied_island: Dictionary = {}
	var occupied_micro: Dictionary = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260405

	var desert_tints := [
		Color(0.84, 0.88, 0.62, 1.0), # Sunlit arid creosote olive
		Color(0.76, 0.82, 0.56, 1.0), # Sagebrush silvery-green
		Color(0.92, 0.86, 0.62, 1.0), # Warm brittlebush gold-sage
		Color(0.70, 0.76, 0.52, 1.0), # Muted desert scrub
	]

	var point_clear := func(wx: float, wz: float, extra_splat_buf: float, check_tree_gap: bool) -> float:
		if wx < min_x + 6.0 or wx > max_x - 6.0 or wz < min_z + 6.0 or wz > max_z - 6.0:
			return -99999.0
		if check_tree_gap:
			var tc := Vector2i(int(floor(wx / 3.5)), int(floor(wz / 3.5)))
			if tree_cells.has(tc):
				return -99999.0
		if not _is_desert_splat_clear(wx, wz, min_x, min_z, size_x, size_z, simg, sw, sh, extra_splat_buf):
			return -99999.0
		if not _is_point_clear_of_course_surfaces(wx, wz, min_x, min_z, size_x, size_z, simg, sw, sh, path_exclusion, excluded_polys, excluded_grid):
			return -99999.0
		if tcv_check != null and not clearance_ctx.is_empty():
			if tcv_check.check_violation(Vector2(wx, wz), clearance_ctx) != "":
				return -99999.0
		var wy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
		if rep_lake_y > -9000.0 and wy <= rep_lake_y + 0.35:
			return -99999.0
		return wy

	var add_bush := func(wx: float, wz: float, wy: float, sc_base: float) -> void:
		var rot := rng.randf_range(0.0, TAU)
		var b_sc := Vector3(sc_base * rng.randf_range(0.95, 1.28), sc_base * rng.randf_range(0.72, 1.05), sc_base * rng.randf_range(0.95, 1.28))
		var xf := Transform3D(Basis(Vector3.UP, rot).scaled(b_sc), Vector3(wx, wy - 0.04, wz))
		var tint: Color = desert_tints[rng.randi() % desert_tints.size()]
		tint.a = rng.randf_range(0.08, 0.92)
		if (bush0_xforms.size() + bush1_xforms.size()) % 2 == 0:
			bush0_xforms.append(xf)
			bush0_customs.append(tint)
		else:
			bush1_xforms.append(xf)
			bush1_customs.append(tint)

	var place_desert_site := func(wx: float, wz: float, in_corr: bool) -> void:
		var patch := sin(wx * 0.045) * cos(wz * 0.041) + 0.5 * sin((wx - wz) * 0.022)
		if not in_corr and patch < -0.35:
			return
		var accept_p := lerpf(0.28, 0.72, clampf((patch + 1.0) * 0.5, 0.0, 1.0)) if in_corr else 0.42
		if rng.randf() > accept_p:
			return

		var wy: float = point_clear.call(wx, wz, 1.8, true)
		if wy < -90000.0:
			return

		# Specimen Saguaro Cacti (~2.4..4.25m tall) on clear desert rough & ridges
		if (sag0_xforms.size() + sag1_xforms.size()) < saguaro_cap and patch > -0.45:
			var scell := Vector2i(int(floor(wx / 13.0)), int(floor(wz / 13.0)))
			var sag_p := 0.28 if in_corr else 0.16
			if not occupied_sag.has(scell) and rng.randf() < sag_p:
				# Extra outer fairway/green buffer so tall saguaros frame holes without crowding aprons
				if _is_desert_splat_clear(wx, wz, min_x, min_z, size_x, size_z, simg, sw, sh, 3.2):
					occupied_sag[scell] = true
					var s_sc := rng.randf_range(0.78, 1.18)
					var tilt_x := rng.randf_range(-0.045, 0.045)
					var tilt_z := rng.randf_range(-0.045, 0.045)
					var bas := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).rotated(Vector3.RIGHT, tilt_x).rotated(Vector3.FORWARD, tilt_z).scaled(Vector3(s_sc, s_sc, s_sc))
					var s_xf := Transform3D(bas, Vector3(wx, wy - 0.05, wz))
					if sag0_xforms.size() <= sag1_xforms.size():
						sag0_xforms.append(s_xf)
					else:
						sag1_xforms.append(s_xf)

		# Desert Scrub Island + Agave / Cholla flanking clusters
		var icell := Vector2i(int(floor(wx / 4.8)), int(floor(wz / 4.8)))
		if not occupied_island.has(icell) and ((bush0_xforms.size() + bush1_xforms.size()) < bush_cap or cholla_xforms.size() < cholla_cap or agave_xforms.size() < agave_cap):
			occupied_island[icell] = true
			var mcell := Vector2i(int(floor(wx / 1.8)), int(floor(wz / 1.8)))
			occupied_micro[mcell] = true
			var roll := rng.randf()
			if roll < 0.56 and (bush0_xforms.size() + bush1_xforms.size()) < bush_cap:
				add_bush.call(wx, wz, wy, rng.randf_range(0.75, 1.32))
			elif roll < 0.80 and cholla_xforms.size() < cholla_cap:
				var c_sc := rng.randf_range(0.80, 1.38)
				cholla_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(c_sc, c_sc, c_sc)), Vector3(wx, wy - 0.04, wz)))
			elif agave_xforms.size() < agave_cap:
				var a_sc := rng.randf_range(0.80, 1.40)
				agave_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(a_sc, a_sc, a_sc)), Vector3(wx, wy - 0.03, wz)))

			# Spawn 1..2 companion desert bushes/cacti/agaves around the island center (keeps budget spread evenly across all holes!)
			var comp_n := rng.randi_range(1, 2) if (in_corr and patch > -0.20) else 1
			for _ci in range(comp_n):
				var ang := rng.randf_range(0.0, TAU)
				var rad := rng.randf_range(1.4, 3.6)
				var cx := wx + cos(ang) * rad
				var cz := wz + sin(ang) * rad
				var cmcell := Vector2i(int(floor(cx / 1.8)), int(floor(cz / 1.8)))
				if occupied_micro.has(cmcell):
					continue
				var cy: float = point_clear.call(cx, cz, 1.5, false)
				if cy < -90000.0:
					continue
				occupied_micro[cmcell] = true
				var c_roll := rng.randf()
				if c_roll < 0.36 and agave_xforms.size() < agave_cap:
					var a_sc2 := rng.randf_range(0.78, 1.35)
					agave_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(a_sc2, a_sc2, a_sc2)), Vector3(cx, cy - 0.03, cz)))
				elif c_roll < 0.68 and cholla_xforms.size() < cholla_cap:
					var c_sc2 := rng.randf_range(0.78, 1.32)
					cholla_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(c_sc2, c_sc2, c_sc2)), Vector3(cx, cy - 0.04, cz)))
				elif (bush0_xforms.size() + bush1_xforms.size()) < bush_cap:
					add_bush.call(cx, cz, cy, rng.randf_range(0.65, 1.22))

	# Per-site stratified sampling across EVERY corridor cell & outer cell so caps never exhaust in one region
	var corr_step := 9.0
	var outer_step := 15.0
	var corr_sites: Array[Vector2] = []
	var outer_sites: Array[Vector2] = []
	var gz_f := min_z + 8.0
	while gz_f < max_z - 8.0:
		var gx_f := min_x + 8.0
		while gx_f < max_x - 8.0:
			var ckey := Vector2i(int(floor(gx_f / 40.0)), int(floor(gz_f / 40.0)))
			if corridor_cells.is_empty() or corridor_cells.has(ckey):
				corr_sites.append(Vector2(gx_f, gz_f))
			else:
				var ok_int := int(floor(gx_f / outer_step)) + int(floor(gz_f / outer_step))
				if ok_int % 2 == 0:
					outer_sites.append(Vector2(gx_f, gz_f))
			gx_f += corr_step
		gz_f += corr_step

	for site_arr in [corr_sites, outer_sites]:
		var n_sites: int = (site_arr as Array).size()
		for i in range(n_sites - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp: Vector2 = site_arr[i]
			site_arr[i] = site_arr[j]
			site_arr[j] = tmp

	for s_pt in corr_sites:
		if (sag0_xforms.size() + sag1_xforms.size()) >= saguaro_cap and cholla_xforms.size() >= cholla_cap and agave_xforms.size() >= agave_cap and (bush0_xforms.size() + bush1_xforms.size()) >= bush_cap:
			break
		var sx: float = s_pt.x + rng.randf_range(-3.2, 3.2)
		var sz: float = s_pt.y + rng.randf_range(-3.2, 3.2)
		place_desert_site.call(sx, sz, true)

	for s_pt in outer_sites:
		if (sag0_xforms.size() + sag1_xforms.size()) >= saguaro_cap and cholla_xforms.size() >= cholla_cap and agave_xforms.size() >= agave_cap and (bush0_xforms.size() + bush1_xforms.size()) >= bush_cap:
			break
		var ox: float = s_pt.x + rng.randf_range(-5.0, 5.0)
		var oz: float = s_pt.y + rng.randf_range(-5.0, 5.0)
		place_desert_site.call(ox, oz, false)

	var total_placed := sag0_xforms.size() + sag1_xforms.size() + cholla_xforms.size() + agave_xforms.size() + bush0_xforms.size() + bush1_xforms.size()
	if total_placed == 0:
		return null

	var sun_dir := _find_sun_direction(scene_root)
	var upm_script = load("res://Utils/DLC/ultra_pack_manager.gd") if ResourceLoader.exists("res://Utils/DLC/ultra_pack_manager.gd") else null
	var uif_script = load("res://HighFidelity/Foliage/ultra_impostor_forest.gd") if ResourceLoader.exists("res://HighFidelity/Foliage/ultra_impostor_forest.gd") else null

	var mesh_sag0 := _load_desert_flora_mesh("saguaro_cactus_v0", 3.10, 0.62, sun_dir, upm_script, uif_script)
	var mesh_sag1 := _load_desert_flora_mesh("saguaro_cactus_v1", 3.65, 0.62, sun_dir, upm_script, uif_script)
	if mesh_sag1 == null:
		mesh_sag1 = mesh_sag0
	var mesh_cholla := _load_desert_flora_mesh("cholla_cactus_v0", 1.18, 0.94, sun_dir, upm_script, uif_script)
	var mesh_agave := _load_desert_flora_mesh("yucca_agave_v0", 0.54, 0.88, sun_dir, upm_script, uif_script)
	var mesh_bush0 := UltraTreeMeshLibraryScript.get_bush_mesh(null, 0, quality_tier)
	if mesh_bush0 == null:
		mesh_bush0 = _load_fallback_desert_bush_mesh(0)
	else:
		mesh_bush0 = _update_sun_on_bush_copy(mesh_bush0, sun_dir)
	var mesh_bush1 := _load_desert_flora_mesh("gorse_bush_v0", 1.05, 1.12, sun_dir, upm_script, uif_script)
	if mesh_bush1 == null:
		mesh_bush1 = _load_fallback_desert_bush_mesh(1) if mesh_bush0 == null else mesh_bush0

	var container := Node3D.new()
	container.name = "DesertRoughFlora"

	var entries := [
		["DesertSaguaro0", mesh_sag0, sag0_xforms, [], 900.0, true],
		["DesertSaguaro1", mesh_sag1, sag1_xforms, [], 900.0, true],
		["DesertChollaCacti", mesh_cholla, cholla_xforms, [], 380.0, false],
		["DesertYuccaAgave", mesh_agave, agave_xforms, [], 280.0, false],
		["DesertCreosoteBush", mesh_bush0, bush0_xforms, bush0_customs, 380.0, false],
		["DesertSageScrub", mesh_bush1, bush1_xforms, bush1_customs, 380.0, false],
	]

	for entry in entries:
		var e_name: String = str(entry[0])
		var e_mesh: ArrayMesh = entry[1] as ArrayMesh
		var e_xforms: Array = entry[2]
		var e_customs: Array = entry[3]
		var e_vis_end: float = float(entry[4])
		var e_shadow: bool = bool(entry[5])
		if e_mesh == null or e_xforms.is_empty():
			continue

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = not e_customs.is_empty()
		mm.mesh = e_mesh
		mm.instance_count = e_xforms.size()
		var stride := 12 + (4 if mm.use_custom_data else 0)
		var buf := PackedFloat32Array()
		buf.resize(e_xforms.size() * stride)
		for i in range(e_xforms.size()):
			var xf: Transform3D = e_xforms[i]
			var bi := i * stride
			buf[bi + 0] = xf.basis.x.x; buf[bi + 1] = xf.basis.y.x; buf[bi + 2] = xf.basis.z.x; buf[bi + 3] = xf.origin.x
			buf[bi + 4] = xf.basis.x.y; buf[bi + 5] = xf.basis.y.y; buf[bi + 6] = xf.basis.z.y; buf[bi + 7] = xf.origin.y
			buf[bi + 8] = xf.basis.x.z; buf[bi + 9] = xf.basis.y.z; buf[bi + 10] = xf.basis.z.z; buf[bi + 11] = xf.origin.z
			mm.set_instance_transform(i, xf)
			if mm.use_custom_data and i < e_customs.size():
				var c: Color = e_customs[i]
				buf[bi + 12] = c.r; buf[bi + 13] = c.g; buf[bi + 14] = c.b; buf[bi + 15] = c.a
				mm.set_instance_custom_data(i, c)
		mm.buffer = buf

		var mmi := MultiMeshInstance3D.new()
		mmi.name = e_name
		mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (e_shadow and quality_tier == "Ultra") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = e_vis_end
		mmi.visibility_range_end_margin = minf(e_vis_end * 0.14, 65.0)
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mmi.set_meta("tier_max_count", e_xforms.size())
		container.add_child(mmi)
		if persist_for_save:
			mmi.owner = scene_root

	if container.get_child_count() == 0:
		container.free()
		return null

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	_apply_desert_rough_flora_tier(container, enabled, quality_tier)
	print("[DesertFlora] Populated %s: saguaros=%d, cholla=%d, agave=%d, bushes=%d" % [
		scene_root.name,
		sag0_xforms.size() + sag1_xforms.size(),
		cholla_xforms.size(),
		agave_xforms.size(),
		bush0_xforms.size() + bush1_xforms.size(),
	])
	return container


static func _update_sun_on_bush_copy(src: ArrayMesh, sun_dir: Vector3) -> ArrayMesh:
	if src == null:
		return null
	for s_idx in range(src.get_surface_count()):
		var sm := src.surface_get_material(s_idx)
		if sm is ShaderMaterial:
			(sm as ShaderMaterial).set_shader_parameter("sun_direction", sun_dir)
	return src
