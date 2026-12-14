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

	var path_exclusion := build_path_exclusion_index(scene_root, 0.95, 1.20)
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
	if scene_root == null:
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
		var h_info := CourseDetailEnhancer._build_terrain_height_lookup(scene_root)
		c_min_x = h_info.get("min_x", -300.0)
		c_max_x = h_info.get("max_x", 300.0)
		c_min_z = h_info.get("min_z", -300.0)
		c_max_z = h_info.get("max_z", 300.0)
		center = Vector3((c_min_x + c_max_x) * 0.5, 0.0, (c_min_z + c_max_z) * 0.5)
		base_y = float(h_info.get("avg_edge_y", 0.0)) - 10.0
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
	return 0.0 if is_nan(h) else h * 820.0


static var _mtn_noise: FastNoiseLite = null


static func _create_alpine_mountain_ring_mesh(r_in: float, r_out: float) -> ArrayMesh:
	# Dense grid (~22m x ~21m cells) so ridgelines read as smooth sculpted rock, not long facets
	var ang_steps := 432
	var rad_steps := 72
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
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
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

		var y_out := CourseDetailEnhancer._sample_height(p_out.x, p_out.y, height_info, 0.0) + 0.008
		var y_crest := CourseDetailEnhancer._sample_height(p_crest.x, p_crest.y, height_info, 0.0) + 0.155
		var y_bevel := CourseDetailEnhancer._sample_height(p_bevel.x, p_bevel.y, height_info, 0.0) + 0.052
		var y_sand := CourseDetailEnhancer._sample_height(p_sand.x, p_sand.y, height_info, 0.0) + 0.014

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
			var gy := CourseDetailEnhancer._sample_height(gp2.x, gp2.y, height_info, y_crest) + 0.142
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


# ============================================================================
# 5. ULTRA 3D ROCK OUTCROPS, HORIZON SKIRT & POND REEDS / WATER STYLING
# ============================================================================

static var _ultra_rock_meshes: Array[ArrayMesh] = []
static var _ultra_skirt_mat: StandardMaterial3D = null
static var _ultra_reed_mat: ShaderMaterial = null


static func ensure_ultra_rock_outcrops(scene_root: Node, persist_for_save: bool = false) -> Node3D:
	if scene_root == null or MobilePerformance.is_driving_range_node(scene_root):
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

	var height_info := CourseDetailEnhancer._build_terrain_height_lookup(scene_root)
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

	var z := min_z + 10.0
	while z < max_z - 10.0 and (xforms_0.size() + xforms_1.size()) < 300:
		var x := min_x + 10.0
		while x < max_x - 10.0 and (xforms_0.size() + xforms_1.size()) < 300:
			var wx := x + rng.randf_range(-step * 0.4, step * 0.4)
			var wz := z + rng.randf_range(-step * 0.4, step * 0.4)
			var ux := clampi(int((wx - min_x) / size_x * float(uw)), 0, uw)
			var uz := clampi(int((wz - min_z) / size_z * float(uh)), 0, uh)
			var zc := uimg.get_pixel(ux, uz)

			# Place rock outcrops on steep rough banks or deep forest-edge rough
			if zc.g > 0.25 or zc.b > 0.35:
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
					if slope > 0.24 or (zc.b > 0.45 and cluster_hash > 0.52):
						var wy := CourseDetailEnhancer._sample_height(wx, wz, height_info, 0.0)
						var cluster_n := rng.randi_range(1, 3)
						for ci in range(cluster_n):
							if (xforms_0.size() + xforms_1.size()) >= 300:
								break
							var ox := wx + rng.randf_range(-1.6, 1.6)
							var oz := wz + rng.randf_range(-1.6, 1.6)
							var oy := CourseDetailEnhancer._sample_height(ox, oz, height_info, wy) - 0.12
							var sx_sc := rng.randf_range(0.65, 1.85)
							var sy_sc := sx_sc * rng.randf_range(0.50, 0.88)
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
	var skirt := scene_root.get_node_or_null("HorizonSkirt") as MeshInstance3D
	if skirt == null:
		return
	if not skirt.has_meta("orig_ultra_skirt_mat_saved"):
		skirt.set_meta("orig_ultra_skirt_mat_saved", true)
		skirt.set_meta("orig_ultra_skirt_mat", skirt.material_override)
	if enabled:
		if _ultra_skirt_mat == null:
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color(0.29, 0.34, 0.21)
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


static func apply_ultra_water_and_reeds(scene_root: Node, enabled: bool) -> void:
	if scene_root == null:
		return
	var reeds := scene_root.get_node_or_null("ShorelineReedsMultiMesh") as MultiMeshInstance3D
	if reeds != null:
		if not reeds.has_meta("orig_ultra_reed_mat_saved"):
			reeds.set_meta("orig_ultra_reed_mat_saved", true)
			reeds.set_meta("orig_ultra_reed_mat", reeds.material_override)
		if enabled:
			if _ultra_reed_mat == null and ResourceLoader.exists("res://Courses/Environments/shaders/grass_blades_high.gdshader"):
				var rm := ShaderMaterial.new()
				rm.shader = load("res://Courses/Environments/shaders/grass_blades_high.gdshader") as Shader
				rm.set_shader_parameter("root_color", Color(0.11, 0.19, 0.08))
				rm.set_shader_parameter("tip_color", Color(0.28, 0.36, 0.16))
				rm.set_shader_parameter("dry_tip_color", Color(0.56, 0.46, 0.27))
				rm.set_shader_parameter("dry_tip_ratio", 0.58)
				rm.set_shader_parameter("head_ratio", 0.36)
				rm.set_shader_parameter("head_color", Color(0.28, 0.16, 0.09))
				rm.set_shader_parameter("wind_strength", 0.07)
				rm.set_shader_parameter("max_render_distance", 650.0)
				rm.set_shader_parameter("fade_start_distance", 500.0)
				_ultra_reed_mat = rm
			if _ultra_reed_mat != null:
				reeds.material_override = _ultra_reed_mat
		else:
			reeds.material_override = reeds.get_meta("orig_ultra_reed_mat") as Material

	for child in scene_root.get_children():
		if child is MeshInstance3D and child.name.to_lower().begins_with("water"):
			var mi := child as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() > 0:
				var mat := mi.mesh.surface_get_material(0)
				if mat is ShaderMaterial:
					var sm := mat as ShaderMaterial
					if not mi.has_meta("orig_ultra_water_saved"):
						mi.set_meta("orig_ultra_water_saved", true)
						mi.set_meta("orig_water_shallow", sm.get_shader_parameter("shallow_color"))
						mi.set_meta("orig_water_deep", sm.get_shader_parameter("deep_color"))
						mi.set_meta("orig_water_rough", sm.get_shader_parameter("roughness"))
						mi.set_meta("orig_water_height", sm.get_shader_parameter("height_scale"))
					if enabled:
						sm.set_shader_parameter("shallow_color", Color(0.07, 0.14, 0.10))
						sm.set_shader_parameter("deep_color", Color(0.015, 0.045, 0.048))
						sm.set_shader_parameter("roughness", 0.025)
						sm.set_shader_parameter("height_scale", 0.014)
					else:
						if mi.get_meta("orig_water_shallow") != null:
							sm.set_shader_parameter("shallow_color", mi.get_meta("orig_water_shallow"))
						if mi.get_meta("orig_water_deep") != null:
							sm.set_shader_parameter("deep_color", mi.get_meta("orig_water_deep"))
						if mi.get_meta("orig_water_rough") != null:
							sm.set_shader_parameter("roughness", mi.get_meta("orig_water_rough"))
						if mi.get_meta("orig_water_height") != null:
							sm.set_shader_parameter("height_scale", mi.get_meta("orig_water_height"))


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

	return { "segments": segments, "tris": tris, "grid": grid, "cell_size": CELL_SIZE }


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
