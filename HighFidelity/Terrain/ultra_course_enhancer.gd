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

	# 4. Splat tree positions into canopy_ao buffer & smooth with separable 2-pass blur
	var canopy_ao := PackedFloat32Array()
	canopy_ao.resize(total_cells)
	canopy_ao.fill(0.0)
	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_container != null:
		for ch in mm_container.get_children():
			if ch is MultiMeshInstance3D and ch.name.to_lower().begins_with("treechunk"):
				var mm := (ch as MultiMeshInstance3D).multimesh
				if mm != null:
					var vis_cnt := mm.instance_count
					for i in range(vis_cnt):
						var pos := mm.get_instance_transform(i).origin
						var gx := int(round((pos.x - min_x) * inv_w))
						var gz := int(round((pos.z - min_z) * inv_d))
						if gx >= 0 and gx < tex_size and gz >= 0 and gz < tex_size:
							canopy_ao[gz * tex_size + gx] = minf(1.4, canopy_ao[gz * tex_size + gx] + 0.55)
	else:
		for child in scene_root.find_children("Tree_*", "Node3D", true, false):
			var p := (child as Node3D).position
			var gx := int(round((p.x - min_x) * inv_w))
			var gz := int(round((p.z - min_z) * inv_d))
			if gx >= 0 and gx < tex_size and gz >= 0 and gz < tex_size:
				canopy_ao[gz * tex_size + gx] = minf(1.4, canopy_ao[gz * tex_size + gx] + 0.55)

	var blur_rad := maxi(2, int(round(5.0 / maxf(step_x, 0.5))))
	canopy_ao = _box_blur_grid(canopy_ao, tex_size, blur_rad)
	canopy_ao = _box_blur_grid(canopy_ao, tex_size, blur_rad)

	# 5. Terrain slope lookup for steep tee/fairway ridge fescue promotion (Silvertip 13:35)
	var height_info := CourseDetailEnhancer._build_terrain_height_lookup(scene_root)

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

			# Keep 2.0m mown collar around tees and cart paths
			if dtp < 1.8 or dfg < 1.2:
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

			# Effective mown distance:
			#   - Fairway/Green -> Regular Rough (1.5m .. 4.5m) -> Medium Grass (4.5m .. 12.5m) -> Deep Fescue (12.5m+)
			#   - Cart paths only trim a neat 1.8m .. 3.4m verge rather than suppressing hillside fescue
			var d_mown := minf(dfg, maxf(dtp * 3.8, 0.0))
			var steep_bonus := smoothstep(0.16, 0.34, slope) * 7.5 * smoothstep(2.2, 4.5, minf(dfg, dtp))
			var d_eff := d_mown + steep_bonus

			var med_w := smoothstep(3.8, 9.5, d_eff) * smoothstep(1.6, 3.0, dtp)
			var deep_w := smoothstep(11.5, 21.5, d_eff) * smoothstep(2.2, 4.0, dtp)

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
	if scene_root == null or MobilePerformance.is_driving_range_node(scene_root):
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

	var height_info := CourseDetailEnhancer._build_terrain_height_lookup(scene_root)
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
	mat.set_shader_parameter("root_color", Color(0.10, 0.17, 0.06))
	mat.set_shader_parameter("mid_color", Color(0.28, 0.42, 0.15))
	mat.set_shader_parameter("tip_color", Color(0.44, 0.50, 0.21))
	mat.set_shader_parameter("straw_tip_color", Color(0.58, 0.50, 0.25))
	mat.set_shader_parameter("straw_patch_influence", 0.86)
	mat.set_shader_parameter("dry_tip_amount", 0.58)
	mat.set_shader_parameter("wind_strength", 0.030)
	mat.set_shader_parameter("fade_start_distance", 65.0)
	mat.set_shader_parameter("max_render_distance", 100.0)
	mat.set_shader_parameter("seed_stalk_probability", 0.15)
	mat.set_shader_parameter("wildflower_probability", 0.42)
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
				var allow := true
				if simg != null:
					var sx := clampi(int((wx - min_x) / size_x * float(sw)), 0, sw)
					var sz := clampi(int((wz - min_z) / size_z * float(sh)), 0, sh)
					var sc := simg.get_pixel(sx, sz)
					if sc.b > 0.40 or sc.r > 0.42 or sc.g > 0.68:
						allow = false
				# Cluster organically so hillside tufts & wildflowers form natural drifts
				var colony := sin(wx * 0.14 + wz * 0.11) * cos(wx * 0.07 - wz * 0.16)
				if allow and colony > -0.18:
					var wy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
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
		mmi.visibility_range_end = 115.0
		mmi.visibility_range_end_margin = 24.0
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
	if scene_root == null:
		return null
	var existing := scene_root.get_node_or_null("UltraDistantMountains") as Node3D
	if existing != null:
		return existing

	var center := Vector3.ZERO
	var base_y := 0.0
	var inner_r := 950.0
	if not MobilePerformance.is_driving_range_node(scene_root):
		var h_info := CourseDetailEnhancer._build_terrain_height_lookup(scene_root)
		var min_x: float = h_info.get("min_x", -300.0)
		var max_x: float = h_info.get("max_x", 300.0)
		var min_z: float = h_info.get("min_z", -300.0)
		var max_z: float = h_info.get("max_z", 300.0)
		center = Vector3((min_x + max_x) * 0.5, 0.0, (min_z + max_z) * 0.5)
		base_y = float(h_info.get("avg_edge_y", 0.0)) - 10.0
		var half_span := maxf(max_x - min_x, max_z - min_z) * 0.5
		inner_r = maxf(950.0, half_span + 380.0)
	else:
		center = Vector3(140.0, -10.0, 0.0)
		base_y = -10.0
		inner_r = 880.0

	var container := Node3D.new()
	container.name = "UltraDistantMountains"
	container.position = Vector3(center.x, base_y, center.z)
	container.visible = false

	# 1. Sculpted Smooth-Indexed Multi-Octave Ridged FBM Canadian Rockies Ring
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

	# 2. Layered Translucent Valley & Mid-Peak Mist Rings (Silvertip 13:35 & 13:55)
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

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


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
	return 0.0 if is_nan(h) else h * 820.0


static var _mtn_noise: FastNoiseLite = null


static func _create_alpine_mountain_ring_mesh(r_in: float, r_out: float) -> ArrayMesh:
	var ang_steps := 288
	var rad_steps := 32
	var cols := ang_steps + 1
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize((rad_steps + 1) * cols)
	uvs.resize((rad_steps + 1) * cols)

	for ri in range(rad_steps + 1):
		var rt := float(ri) / float(rad_steps)
		var r := lerpf(r_in, r_out, rt)
		for ai in range(cols):
			var ang := (float(ai % ang_steps) / float(ang_steps)) * TAU
			var h := _ridged_mtn_height(ang, rt, 3.14)
			var idx := ri * cols + ai
			verts[idx] = Vector3(cos(ang) * r, h - 14.0, sin(ang) * r)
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

static func ensure_ultra_bunkers(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or MobilePerformance.is_driving_range_node(scene_root):
		return null
	var existing := scene_root.get_node_or_null("UltraBunkers") as Node3D
	if existing != null and existing.get_child_count() > 0:
		return existing
	if existing != null:
		existing.queue_free()

	var polygons: Array[PackedVector2Array] = []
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
			# Fallback for existing downloaded courses where bunker polygons live on CollisionShape3D / CollisionPolygon3D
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

	if polygons.is_empty():
		return null

	var height_info := CourseDetailEnhancer._build_terrain_height_lookup(scene_root)
	var bunker_mat := _create_ultra_bunker_material()

	var container := Node3D.new()
	container.name = "UltraBunkers"
	container.visible = false

	var lip_transforms: Array[Transform3D] = []
	var lip_customs: Array[Color] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 10051012

	var built_idx := 0
	for raw_poly in polygons:
		var smooth_poly := _chaikin_smooth_closed_polygon(raw_poly, 3)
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
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 440.0
		mi.visibility_range_end_margin = 30.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		container.add_child(mi)
		if persist_for_save:
			mi.owner = scene_root
		built_idx += 1

	# Dense overhanging 3D rough grass tufts perched along every bunker's outer turf crest (GSPro 10:09!)
	if not lip_transforms.is_empty() and ResourceLoader.exists("res://HighFidelity/Foliage/ultra_fidelity_grass.gd"):
		var ufg_script = load("res://HighFidelity/Foliage/ultra_fidelity_grass.gd")
		var tuft_mesh: ArrayMesh = ufg_script.create_ultra_tussock_mesh(24, 0.28, 0.125, 0.245, 0.013, 0.115, 0, 0)
		var g_shader := load("res://Courses/Environments/shaders/grass_blades_ultra.gdshader") as Shader
		if g_shader != null and tuft_mesh != null:
			var g_mat := ShaderMaterial.new()
			g_mat.shader = g_shader
			g_mat.set_shader_parameter("root_color", Color(0.13, 0.19, 0.07))
			g_mat.set_shader_parameter("mid_color", Color(0.24, 0.34, 0.13))
			g_mat.set_shader_parameter("tip_color", Color(0.36, 0.44, 0.17))
			g_mat.set_shader_parameter("straw_tip_color", Color(0.49, 0.49, 0.23))
			g_mat.set_shader_parameter("straw_patch_influence", 0.25)
			g_mat.set_shader_parameter("dry_tip_amount", 0.18)
			g_mat.set_shader_parameter("backlight_color", Color(0.36, 0.54, 0.18))
			g_mat.set_shader_parameter("backlight_strength", 0.72)
			g_mat.set_shader_parameter("wind_strength", 0.018)
			g_mat.set_shader_parameter("fade_start_distance", 34.0)
			g_mat.set_shader_parameter("max_render_distance", 58.0)
			g_mat.set_shader_parameter("seed_stalk_probability", 0.0)
			g_mat.set_shader_parameter("wildflower_probability", 0.0)
			g_mat.set_shader_parameter("use_splat_mask", false)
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
			mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 62.0
			mmi.visibility_range_end_margin = 10.0
			container.add_child(mmi)
			if persist_for_save:
				mmi.owner = scene_root

	scene_root.add_child(container)
	if persist_for_save:
		container.owner = scene_root
	return container


static func _create_ultra_bunker_material() -> ShaderMaterial:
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
	return mat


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
			if d < 0.28:
				next.append(p0)
			else:
				next.append(p0.lerp(p1, 0.25))
				next.append(p0.lerp(p1, 0.75))
		cur = next
		if cur.size() > 320:
			break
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

	# Compute safe inward inset per vertex so narrow bunker fingers never self-intersect
	var r_outer := PackedVector3Array()
	var r_crest := PackedVector3Array()
	var r_bevel := PackedVector3Array()
	var r_sand := PackedVector3Array()
	var sand_poly_2d := PackedVector2Array()
	r_outer.resize(n)
	r_crest.resize(n)
	r_bevel.resize(n)
	r_sand.resize(n)
	sand_poly_2d.resize(n)

	var centroid := Vector2.ZERO
	for p in poly:
		centroid += p
	centroid /= float(n)

	for i in range(n):
		var p := poly[i]
		var idir := in_dirs[i]
		var to_c := centroid - p
		var dist_c := to_c.length()
		var safe_in := clampf(dist_c * 0.18, 0.12, 0.34)
		var p_out := p - idir * 0.85
		var p_crest := p + idir * 0.02
		var p_bevel := p + idir * clampf(safe_in * 0.44, 0.07, 0.16)
		var p_sand := p + idir * safe_in
		if not Geometry2D.is_point_in_polygon(p_sand, poly):
			p_sand = p.lerp(centroid, 0.15)
			p_bevel = p.lerp(p_sand, 0.45)

		var y_out := CourseDetailEnhancer._sample_height(p_out.x, p_out.y, height_info, 0.0) + 0.010
		var y_crest := CourseDetailEnhancer._sample_height(p_crest.x, p_crest.y, height_info, 0.0) + 0.064
		var y_bevel := CourseDetailEnhancer._sample_height(p_bevel.x, p_bevel.y, height_info, 0.0) + 0.032
		var y_sand := CourseDetailEnhancer._sample_height(p_sand.x, p_sand.y, height_info, 0.0) + 0.020

		r_outer[i] = Vector3(p_out.x, y_out, p_out.y)
		r_crest[i] = Vector3(p_crest.x, y_crest, p_crest.y)
		r_bevel[i] = Vector3(p_bevel.x, y_bevel, p_bevel.y)
		r_sand[i] = Vector3(p_sand.x, y_sand, p_sand.y)
		sand_poly_2d[i] = p_sand

		# Spawn dense overhanging 3D grass tufts along the smoothed outer crest every ~0.26m
		var edge_len := p.distance_to(poly[(i + 1) % n])
		var tuft_steps := maxi(1, int(floor(edge_len / 0.26)))
		for ts in range(tuft_steps):
			var frac := (float(ts) + rng.randf_range(0.1, 0.9)) / float(tuft_steps)
			var gp2 := p.lerp(poly[(i + 1) % n], frac) - idir * rng.randf_range(-0.04, 0.18)
			var gy := CourseDetailEnhancer._sample_height(gp2.x, gp2.y, height_info, y_crest) + 0.058
			# Slight inward lean over the recessed bunker lip (GSPro 10:09 overhanging turf!)
			var lean_axis := Vector3(-idir.y, 0.0, idir.x).normalized()
			var lean_basis := Basis(lean_axis, rng.randf_range(0.14, 0.30)) * Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			var sc := rng.randf_range(0.90, 1.32)
			lip_transforms.append(Transform3D(lean_basis.scaled(Vector3(sc, sc * rng.randf_range(0.85, 1.20), sc)), Vector3(gp2.x, gy, gp2.y)))
			lip_customs.append(Color(rng.randf_range(0.92, 1.08), rng.randf_range(0.94, 1.06), rng.randf_range(0.88, 1.04), rng.randf_range(0.05, 0.99)))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var c_outer := Color(0.0, 0.0, 1.0, 0.0) # Feathered outer turf edge
	var c_crest := Color(0.0, 0.18, 0.82, 1.0) # Overhanging rough grass crest
	var c_bevel := Color(0.18, 0.82, 0.0, 1.0) # Recessed steep earth bevel lip
	var c_sand  := Color(1.0, 0.0, 0.0, 1.0)   # Smooth silica sand basin

	for i in range(n):
		var ni := (i + 1) % n
		# Band 1: Outer turf collar -> raised overhanging crest
		_add_bunker_quad(st, r_outer[i], r_outer[ni], r_crest[ni], r_crest[i], c_outer, c_outer, c_crest, c_crest)
		# Band 2: Overhanging crest -> steep earth bevel
		_add_bunker_quad(st, r_crest[i], r_crest[ni], r_bevel[ni], r_bevel[i], c_crest, c_crest, c_bevel, c_bevel)
		# Band 3: Earth bevel -> sand basin perimeter
		_add_bunker_quad(st, r_bevel[i], r_bevel[ni], r_sand[ni], r_sand[i], c_bevel, c_bevel, c_sand, c_sand)

	# Solid triangulated silica sand basin interior (concave dish covering the entire bunker floor!)
	var tri_idx := Geometry2D.triangulate_polygon(sand_poly_2d)
	for k in range(0, tri_idx.size() - 2, 3):
		var a := r_sand[tri_idx[k]]
		var b := r_sand[tri_idx[k + 1]]
		var c := r_sand[tri_idx[k + 2]]
		# Ensure upward-facing winding (+Y normal)
		var fn := (b - a).cross(c - a)
		if fn.y < 0.0:
			var tmp := b
			b = c
			c = tmp
		st.set_color(c_sand); st.add_vertex(a)
		st.set_color(c_sand); st.add_vertex(b)
		st.set_color(c_sand); st.add_vertex(c)

	st.generate_normals()
	return st.commit()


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
