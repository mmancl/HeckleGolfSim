class_name UltraSurroundingsEnhancer
extends RefCounted

## Phase 6 Change 6.1: Contextual Course Surroundings
##   - Biome-matched 3D Hero Clubhouse (.glb) aligned to OSM / legacy clubhouse footprints
##   - Paved OSM parking lots + fallback Resort Arrival Parking + MultiMesh parked cars
##   - Distant hillside / residential building silhouettes on RegionalDemSkirt when missing in cached .scn

const HERO_CLUBHOUSE_NODE := "UltraHeroClubhouses"
const PARKING_LOTS_NODE := "UltraParkingLots"
const HILLTOP_BUILDINGS_NODE := "UltraHilltopBuildings"
const NEIGHBORHOOD_INFILL_NODE := "UltraNeighborhoodInfill"

const BiomeClassifierGD = preload("res://HighFidelity/Foliage/biome_classifier.gd")
const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")
const UltraCourseEnhancerGD = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const CourseDetailEnhancerGD = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")
const UltraCoursePropsGD = preload("res://HighFidelity/Terrain/ultra_course_props.gd")

const BIOME_CLUBHOUSE_GLB := {
	BiomeClassifierGD.TEMPERATE_PARKLAND: "res://UltraAssets/architecture/clubhouses/clubhouse_georgian.glb",
	BiomeClassifierGD.PNW_ALPINE: "res://UltraAssets/architecture/clubhouses/clubhouse_modern_cedar.glb",
	BiomeClassifierGD.COASTAL_LINKS: "res://UltraAssets/architecture/clubhouses/clubhouse_stone_tudor.glb",
	BiomeClassifierGD.DESERT_CANYON: "res://UltraAssets/architecture/clubhouses/clubhouse_desert_adobe.glb",
	BiomeClassifierGD.SOUTHEAST_SUBTROPICAL: "res://UltraAssets/architecture/clubhouses/clubhouse_coastal_shingle.glb",
	BiomeClassifierGD.BOREAL_NORDIC: "res://UltraAssets/architecture/clubhouses/clubhouse_timber_lodge.glb",
}


static func apply(scene_root: Node, enabled: bool) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return

	if not enabled:
		_set_group_visible(scene_root, false)
		_restore_legacy_clubhouses(scene_root)
		_restore_suppressed_trees(scene_root)
		return

	ensure_hero_clubhouses(scene_root)
	ensure_parking_lots(scene_root)
	ensure_hilltop_buildings(scene_root)
	ensure_neighborhood_infill(scene_root)
	_set_group_visible(scene_root, true)


static func _set_group_visible(scene_root: Node, vis: bool) -> void:
	for n_name in [HERO_CLUBHOUSE_NODE, PARKING_LOTS_NODE, HILLTOP_BUILDINGS_NODE, NEIGHBORHOOD_INFILL_NODE]:
		var node := scene_root.get_node_or_null(n_name) as Node3D
		if node != null:
			node.visible = vis
	if vis:
		_hide_legacy_clubhouses(scene_root)


static func _hide_legacy_clubhouses(scene_root: Node) -> void:
	var clubs := _collect_legacy_clubhouse_nodes(scene_root)
	for node in clubs:
		if node is MeshInstance3D:
			node.set_meta("ultra_replaced_by_hero", true)
			node.visible = false
		for child in node.get_children():
			if child is MeshInstance3D:
				child.set_meta("ultra_replaced_by_hero", true)
				child.visible = false


static func _restore_legacy_clubhouses(scene_root: Node) -> void:
	for child in scene_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi != null and bool(mi.get_meta("ultra_replaced_by_hero", false)):
			mi.visible = true
			mi.set_meta("ultra_replaced_by_hero", false)


static func _is_inside_hero_clubhouse(n: Node) -> bool:
	var walk := n
	while walk != null:
		if walk.name == HERO_CLUBHOUSE_NODE or walk.is_in_group("ultra_hero_clubhouse"):
			return true
		walk = walk.get_parent()
	return false


static func _collect_legacy_clubhouse_nodes(scene_root: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var seen := {}
	for n in scene_root.find_children("*clubhouse*", "Node3D", true, false):
		var n3 := n as Node3D
		if n3 != null and not _is_inside_hero_clubhouse(n3) and not seen.has(n3.get_instance_id()):
			seen[n3.get_instance_id()] = true
			out.append(n3)
	var tree := scene_root.get_tree() if scene_root.is_inside_tree() else null
	if tree != null:
		for n in tree.get_nodes_in_group("clubhouses"):
			var n3 := n as Node3D
			if n3 != null and scene_root.is_ancestor_of(n3) and not _is_inside_hero_clubhouse(n3) and not seen.has(n3.get_instance_id()):
				seen[n3.get_instance_id()] = true
				out.append(n3)
	return out


static func _get_clubhouse_footprints(scene_root: Node, height_info: Dictionary) -> Array[Dictionary]:
	var footprints: Array[Dictionary] = []
	if scene_root.has_meta("clubhouse_footprints"):
		var raw_meta = scene_root.get_meta("clubhouse_footprints")
		if raw_meta is Array:
			for item in raw_meta:
				if item is Dictionary:
					footprints.append(item)
	if not footprints.is_empty():
		return footprints

	# Legacy saved .scn fallback: inspect legacy clubhouse MeshInstance3D geometry
	var mesh_nodes: Array[MeshInstance3D] = []
	for cnode in _collect_legacy_clubhouse_nodes(scene_root):
		if cnode is MeshInstance3D and not mesh_nodes.has(cnode):
			mesh_nodes.append(cnode as MeshInstance3D)
		for child in cnode.get_children():
			if child is MeshInstance3D and not mesh_nodes.has(child):
				mesh_nodes.append(child as MeshInstance3D)

	for mi in mesh_nodes:
		if mi.mesh == null:
			continue
		var aabb := mi.mesh.get_aabb()
		if aabb.size.x < 4.0 or aabb.size.z < 4.0:
			continue
		var gpos := mi.global_position if mi.is_inside_tree() else mi.position
		var cx := gpos.x + aabb.position.x + aabb.size.x * 0.5
		var cz := gpos.z + aabb.position.z + aabb.size.z * 0.5
		var hu := maxf(8.0, aabb.size.x * 0.5)
		var hv := maxf(6.0, aabb.size.z * 0.5)
		var axis_u := Vector2(1.0, 0.0)
		var axis_v := Vector2(0.0, 1.0)
		if hv > hu:
			var tmp := hu
			hu = hv
			hv = tmp
			axis_u = Vector2(0.0, 1.0)
			axis_v = Vector2(-1.0, 0.0)
		var gy := CourseDetailEnhancerGD._sample_height(cx, cz, height_info, gpos.y)
		footprints.append({
			"center": Vector2(cx, cz),
			"obb_center": Vector2(cx, cz),
			"axis_u": axis_u,
			"axis_v": axis_v,
			"half_u": hu,
			"half_v": hv,
			"base_y": gy,
		})
	return footprints


static func ensure_hero_clubhouses(scene_root: Node) -> Node3D:
	var existing := scene_root.get_node_or_null(HERO_CLUBHOUSE_NODE) as Node3D
	if existing != null:
		_hide_legacy_clubhouses(scene_root)
		return existing

	var container := Node3D.new()
	container.name = HERO_CLUBHOUSE_NODE
	container.add_to_group("ultra_only_nodes")
	scene_root.add_child(container)

	var height_info := UltraCourseEnhancerGD.get_cached_terrain_height_lookup(scene_root)
	var footprints := _get_clubhouse_footprints(scene_root, height_info)
	if footprints.is_empty():
		return container

	var biome_id := BiomeClassifierGD.detect_course_biome(scene_root)
	var glb_path := str(BIOME_CLUBHOUSE_GLB.get(biome_id, BIOME_CLUBHOUSE_GLB[BiomeClassifierGD.TEMPERATE_PARKLAND]))
	var hole1_tee := _find_hole1_tee_pos2(scene_root)

	for idx in range(footprints.size()):
		var fp: Dictionary = footprints[idx]
		var center: Vector2 = fp.get("obb_center", fp.get("center", Vector2.ZERO))
		var axis_u: Vector2 = (fp.get("axis_u", Vector2(1.0, 0.0)) as Vector2).normalized()
		var axis_v: Vector2 = (fp.get("axis_v", Vector2(0.0, 1.0)) as Vector2).normalized()
		var half_u := maxf(8.0, float(fp.get("half_u", 16.0)))
		var half_v := maxf(6.0, float(fp.get("half_v", 11.0)))

		# Orient veranda/main frontage (+Z of GLB asset) toward Hole 1 tee / course side when known
		if hole1_tee != Vector2.ZERO and (hole1_tee - center).dot(axis_v) < 0.0:
			axis_v = -axis_v
			axis_u = -axis_u

		var base_y := CourseDetailEnhancerGD._sample_height(center.x, center.y, height_info, float(fp.get("base_y", 0.0)))
		var corner_offsets := [
			Vector2(-half_u * 0.7, -half_v * 0.7),
			Vector2(half_u * 0.7, -half_v * 0.7),
			Vector2(-half_u * 0.7, half_v * 0.7),
			Vector2(half_u * 0.7, half_v * 0.7),
		]
		var min_corner_y := base_y
		for co in corner_offsets:
			var wx: float = center.x + axis_u.x * co.x + axis_v.x * co.y
			var wz: float = center.y + axis_u.y * co.x + axis_v.y * co.y
			min_corner_y = minf(min_corner_y, CourseDetailEnhancerGD._sample_height(wx, wz, height_info, base_y))

		var club_instance := UltraPackManagerGD.load_glb_scene(glb_path)
		if club_instance == null:
			continue

		club_instance.name = "HeroClubhouse_%d" % idx
		club_instance.add_to_group("ultra_hero_clubhouse")
		club_instance.set_meta("biome", biome_id)
		club_instance.set_meta("is_building", true)

		# Measure normalized model AABB to fit OSM footprint cleanly without grotesque vertical stretch
		var model_aabb := _compute_hierarchy_aabb(club_instance)
		var model_w := maxf(1.0, model_aabb.size.x)
		var model_d := maxf(1.0, model_aabb.size.z)
		var sx := clampf((half_u * 2.08) / model_w, 0.85, 1.38)
		var sz := clampf((half_v * 2.08) / model_d, 0.85, 1.38)
		var sy := clampf((sx + sz) * 0.5, 0.92, 1.18)

		var basis := Basis(
			Vector3(axis_u.x * sx, 0.0, axis_u.y * sx),
			Vector3(0.0, sy, 0.0),
			Vector3(axis_v.x * sz, 0.0, axis_v.y * sz)
		)
		# GLB local y=0 is ground sill with a -4.5m stone skirt below; never lift by model_bottom or wings float
		var anchor_y := maxf(base_y - 0.12, min_corner_y + 0.16)
		club_instance.transform = Transform3D(basis, Vector3(center.x, anchor_y, center.y))

		# Enhance materials with crisp sky reflections and warm veranda dusk lighting
		_polish_glb_architecture_materials(club_instance)
		container.add_child(club_instance)

		# Recessed retaining skirt underneath widest terrain slopes without raising above sill
		var plinth := _build_plinth_mesh(center, axis_u, axis_v, half_u * 1.01, half_v * 1.01, min_corner_y - 4.5, minf(anchor_y, min_corner_y + 0.12))
		if plinth != null:
			plinth.name = "HeroClubhousePlinth_%d" % idx
			container.add_child(plinth)

		_suppress_trees_in_ob_box(scene_root, center, axis_u, axis_v, half_u + 8.5, half_v + 8.5)

		# Warm dusk veranda accent light (non-shadow-casting for negligible GPU cost)
		var porch_pos := Vector3(center.x + axis_v.x * (half_v + 1.5), base_y + 3.2 * sy, center.y + axis_v.y * (half_v + 1.5))
		var veranda_light := OmniLight3D.new()
		veranda_light.name = "ClubhouseVerandaGlow_%d" % idx
		veranda_light.position = porch_pos
		veranda_light.light_color = Color(1.0, 0.82, 0.56)
		veranda_light.light_energy = 1.65
		veranda_light.omni_range = 18.0
		veranda_light.omni_attenuation = 1.4
		veranda_light.shadow_enabled = false
		container.add_child(veranda_light)

		# Exterior architectural ReflectionProbe for terrace glass & brass trim
		var rprobe := ReflectionProbe.new()
		rprobe.name = "ClubhouseReflectionProbe_%d" % idx
		rprobe.position = Vector3(center.x, base_y + 4.5, center.y)
		rprobe.size = Vector3(maxf(32.0, half_u * 2.8), 18.0, maxf(28.0, half_v * 2.8))
		rprobe.update_mode = ReflectionProbe.UPDATE_ONCE
		rprobe.intensity = 0.78
		rprobe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		container.add_child(rprobe)

	_hide_legacy_clubhouses(scene_root)
	return container


static func ensure_parking_lots(scene_root: Node) -> Node3D:
	var existing := scene_root.get_node_or_null(PARKING_LOTS_NODE) as Node3D
	if existing != null:
		return existing

	var container := Node3D.new()
	container.name = PARKING_LOTS_NODE
	container.add_to_group("ultra_only_nodes")
	scene_root.add_child(container)

	var height_info := UltraCourseEnhancerGD.get_cached_terrain_height_lookup(scene_root)
	var lots: Array[Dictionary] = []
	if scene_root.has_meta("parking_polygons"):
		var raw_lots = scene_root.get_meta("parking_polygons")
		if raw_lots is Array:
			for item in raw_lots:
				if item is Dictionary:
					lots.append(item)

	# Cached course fallback (e.g. legacy CDA course.scn with 0 OSM parking ways):
	# synthesize a clean Resort Arrival Parking Lot on the arrival side of the clubhouse
	var synthesized_lots: Array[Dictionary] = []
	if lots.is_empty():
		var club_fps := _get_clubhouse_footprints(scene_root, height_info)
		if not club_fps.is_empty():
			var synth := _synthesize_resort_parking_lot(scene_root, club_fps[0], height_info)
			if not synth.is_empty():
				lots.append(synth)
				synthesized_lots.append(synth)

	if lots.is_empty():
		return container

	# Render paved asphalt + painted stall lines + curb geometry for synthesized lots
	if not synthesized_lots.is_empty():
		var lot_mesh := _build_synthesized_parking_mesh(synthesized_lots, height_info)
		if lot_mesh != null:
			container.add_child(lot_mesh)
	_mask_parking_lots_in_terrain(scene_root, lots)

	# Pooled MultiMesh parked cars across both OSM and synthesized parking lots
	for lot in lots:
		_suppress_trees_in_ob_box(
			scene_root,
			lot.get("center", Vector2.ZERO),
			(lot.get("axis_u", Vector2(1.0, 0.0)) as Vector2).normalized(),
			(lot.get("axis_v", Vector2(0.0, 1.0)) as Vector2).normalized(),
			float(lot.get("half_u", 16.0)) + 2.8,
			float(lot.get("half_v", 10.0)) + 2.8
		)
	var stall_transforms: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 6102026

	for lot in lots:
		var c: Vector2 = lot.get("center", Vector2.ZERO)
		var au: Vector2 = (lot.get("axis_u", Vector2(1.0, 0.0)) as Vector2).normalized()
		var av: Vector2 = (lot.get("axis_v", Vector2(0.0, 1.0)) as Vector2).normalized()
		var hu := float(lot.get("half_u", 16.0))
		var hv := float(lot.get("half_v", 10.0))
		var poly: PackedVector2Array = lot.get("points", PackedVector2Array())

		var long_h := maxf(hu, hv)
		var short_h := minf(hu, hv)
		var long_a := au if hu >= hv else av
		var short_a := av if hu >= hv else au

		var row_step := 11.2
		var row_pos := -short_h + 3.2
		while row_pos <= short_h - 3.2:
			var u_pos := -long_h + 3.0
			while u_pos <= long_h - 3.0:
				var stall_c := c + long_a * u_pos + short_a * row_pos
				var inside := poly.size() < 3 or Geometry2D.is_point_in_polygon(stall_c, poly)
				if inside and rng.randf() < 0.56:
					var gy := CourseDetailEnhancerGD._sample_height(stall_c.x, stall_c.y, height_info, float(lot.get("center_y", 0.0))) + 0.22
					var dir_sign := 1.0 if (int(round(row_pos * 0.25)) % 2 == 0) else -1.0
					if rng.randf() < 0.22:
						dir_sign = -dir_sign
					var fwd := short_a * dir_sign
					var jitter_ang := rng.randf_range(-0.045, 0.045)
					fwd = fwd.rotated(jitter_ang).normalized()
					var right := Vector2(fwd.y, -fwd.x)
					var basis := Basis(
						Vector3(right.x, 0.0, right.y),
						Vector3.UP,
						Vector3(fwd.x, 0.0, fwd.y)
					)
					stall_transforms.append(Transform3D(basis, Vector3(stall_c.x, gy, stall_c.y)))
				u_pos += 2.85
			row_pos += row_step

	if not stall_transforms.is_empty():
		var sedan_mesh := UltraPackManagerGD.load_glb_mesh("res://UltraAssets/vehicles/car_sedan.glb")
		var suv_mesh := UltraPackManagerGD.load_glb_mesh("res://UltraAssets/vehicles/car_suv.glb")
		var sedan_xforms: Array[Transform3D] = []
		var suv_xforms: Array[Transform3D] = []
		var sedan_cols: PackedColorArray = PackedColorArray()
		var suv_cols: PackedColorArray = PackedColorArray()
		var car_palette: Array[Color] = [
			Color(0.06, 0.065, 0.075), # Jet Black
			Color(0.22, 0.24, 0.27),   # Deep Charcoal Metallic
			Color(0.68, 0.70, 0.74),   # Titanium Silver
			Color(0.08, 0.16, 0.30),   # Midnight Navy Blue
			Color(0.09, 0.21, 0.14),   # British Racing Green
			Color(0.42, 0.09, 0.12),   # Crimson Burgundy Pearl
			Color(0.52, 0.45, 0.36),   # Bronze Metallic
			Color(0.86, 0.87, 0.89),   # Pearl White
			Color(0.18, 0.26, 0.35),   # Steel Slate
		]
		for i in range(stall_transforms.size()):
			var col: Color = car_palette[rng.randi() % car_palette.size()]
			if i % 2 == 0 or suv_mesh == null:
				sedan_xforms.append(stall_transforms[i])
				sedan_cols.append(col)
			else:
				suv_xforms.append(stall_transforms[i])
				suv_cols.append(col)
		if sedan_mesh != null and not sedan_xforms.is_empty():
			container.add_child(_make_vehicle_multimesh("ParkedSedans", sedan_mesh, sedan_xforms, 420.0, sedan_cols))
		if suv_mesh != null and not suv_xforms.is_empty():
			container.add_child(_make_vehicle_multimesh("ParkedSUVs", suv_mesh, suv_xforms, 420.0, suv_cols))

	container.set_meta("lot_count", lots.size())
	container.set_meta("parked_car_count", stall_transforms.size())
	return container


static func ensure_hilltop_buildings(scene_root: Node) -> Node3D:
	var existing := scene_root.get_node_or_null(HILLTOP_BUILDINGS_NODE) as Node3D
	if existing != null:
		return existing

	var container := Node3D.new()
	container.name = HILLTOP_BUILDINGS_NODE
	container.add_to_group("ultra_only_nodes")
	scene_root.add_child(container)

	# If OSM already built >= 16 distant hilltop buildings, keep them rather than duplicating
	var existing_hilltop := 0
	var tree := scene_root.get_tree() if scene_root.is_inside_tree() else null
	if tree != null:
		existing_hilltop = tree.get_nodes_in_group("hilltop_buildings").size()
	if existing_hilltop >= 16:
		return container

	var reg_dem := scene_root.find_child("RegionalDemSkirt", true, false) as MeshInstance3D
	if reg_dem == null or reg_dem.mesh == null:
		return container

	var dem_info := _build_regional_dem_sampler(reg_dem)
	if dem_info.is_empty():
		return container

	var bounds := _estimate_course_bounds_2d(scene_root)
	var center: Vector2 = bounds["center"]
	var half_span: float = bounds["radius"]
	var excl_polys := UltraCourseEnhancerGD._collect_excluded_course_polygons(scene_root)
	var excl_grid := UltraCourseEnhancerGD._build_excluded_polys_grid(excl_polys, 40.0)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 948271

	var placed := 0
	var wall_colors := [
		Color(0.36, 0.33, 0.28),
		Color(0.24, 0.16, 0.10),
		Color(0.22, 0.09, 0.065),
		Color(0.28, 0.26, 0.23),
	]
	var roof_colors := [
		Color(0.032, 0.035, 0.042),
		Color(0.055, 0.040, 0.030),
		Color(0.045, 0.050, 0.058),
	]
	var avg_course_y := float(dem_info.get("avg_inner_y", 0.0))

	# Deterministic foothill clusters along surrounding slopes (420m..1850m from course perimeter)
	for attempt in range(420):
		if placed >= 52:
			break
		var ang := (float(attempt) / 420.0) * TAU + rng.randf_range(-0.08, 0.08)
		var dist := half_span + rng.randf_range(160.0, 1450.0)
		var wx := center.x + cos(ang) * dist
		var wz := center.y + sin(ang) * dist
		if UltraCourseEnhancerGD._point_in_excluded_polys(Vector2(wx, wz), excl_polys, excl_grid):
			continue

		var sample := _sample_dem_height_and_slope(wx, wz, dem_info)
		if not bool(sample.get("valid", false)):
			continue
		var gy := float(sample["y"])
		var slope := float(sample["slope"])
		# Avoid deep lake flats (below avg course level - 3.5m) and sheer cliffs (slope > 0.48)
		if gy < avg_course_y - 3.5 or slope > 0.48:
			continue

		var hw := rng.randf_range(5.2, 10.2)
		var hd := rng.randf_range(4.0, 7.2)
		var wh := rng.randf_range(4.2, 7.2)
		var rh := rng.randf_range(1.8, 3.3)
		var yaw := ang + rng.randf_range(-0.55, 0.55)
		var ax_u := Vector2(cos(yaw), sin(yaw))
		var ax_v := Vector2(-ax_u.y, ax_u.x)

		var w_col: Color = wall_colors[placed % wall_colors.size()]
		var r_col: Color = roof_colors[placed % roof_colors.size()]
		var w_mat := 6 if (placed % 4 == 0 or placed % 4 == 3) else (5 if placed % 4 == 1 else 3)
		var r_mat := 1 if placed % 2 == 0 else 2
		var ctr := Vector2(wx, wz)

		# Stone walkout foundation + main massing + hip roof
		_emit_box_uv2(st, ctr, ax_u, ax_v, hw + 0.14, hd + 0.14, gy - 5.2, gy + 0.75, Color(0.14, 0.13, 0.11), 4)
		_emit_box_uv2(st, ctr, ax_u, ax_v, hw, hd, gy + 0.75, gy + wh, w_col, w_mat)
		_emit_hip_roof_uv2(st, ctr, ax_u, ax_v, hw + 0.55, hd + 0.55, gy + wh, gy + wh + rh, r_col, r_mat)

		# Secondary intersecting L-wing / garage & porch mass for realistic architectural silhouette
		var side_s := 1.0 if (placed % 2 == 0) else -1.0
		var wing_c := ctr + ax_u * (hw * 0.42 * side_s) + ax_v * (hd * 0.65)
		var wing_hw := hw * 0.52
		var wing_hd := hd * 0.56
		var wing_h := wh * rng.randf_range(0.68, 0.88)
		_emit_box_uv2(st, wing_c, ax_u, ax_v, wing_hw, wing_hd, gy - 4.5, gy + wing_h, w_col.darkened(0.06), w_mat)
		_emit_hip_roof_uv2(st, wing_c, ax_u, ax_v, wing_hw + 0.45, wing_hd + 0.45, gy + wing_h, gy + wing_h + rh * 0.72, r_col, r_mat)

		# Stone hearth chimney stack + upper & ground floor parallax window glazing bands
		var chim_c := ctr - ax_u * (hw * 0.58 * side_s)
		_emit_box_uv2(st, chim_c, ax_u, ax_v, 0.72, 0.68, gy + wh * 0.5, gy + wh + rh * 0.95 + 0.9, Color(0.15, 0.14, 0.12), 4)
		_emit_box_uv2(st, ctr, ax_u, ax_v, hw + 0.05, hd + 0.05, gy + 1.15, gy + 2.55, Color(0.02, 0.034, 0.048), 9)
		if wh >= 5.2:
			_emit_box_uv2(st, ctr, ax_u, ax_v, hw + 0.05, hd + 0.05, gy + 3.45, gy + wh - 0.55, Color(0.02, 0.034, 0.048), 9)
		placed += 1

	if placed == 0:
		return container

	var mesh := st.commit()
	if mesh != null and mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.name = "HilltopBuildingsSynthesized"
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 3600.0
		mi.visibility_range_end_margin = 300.0
		mi.add_to_group("buildings")
		mi.add_to_group("hilltop_buildings")
		mi.set_meta("is_building", true)
		mi.set_meta("is_hilltop_building", true)
		var sm := MobilePerformance.get_ultra_building_material()
		if sm != null:
			mi.material_override = sm
			mi.set_instance_shader_parameter("inst_bld_kind", 4.0)
		else:
			var shader := load("res://Courses/Environments/shaders/building_ultra.gdshader") as Shader
			if shader != null:
				var fallback_sm := ShaderMaterial.new()
				fallback_sm.shader = shader
				mi.material_override = fallback_sm
				mi.set_instance_shader_parameter("inst_bld_kind", 4.0)
		container.add_child(mi)

	container.set_meta("synthesized_hilltop_count", placed)
	return container


static func ensure_neighborhood_infill(scene_root: Node) -> Node3D:
	var existing := scene_root.get_node_or_null(NEIGHBORHOOD_INFILL_NODE) as Node3D
	if existing != null:
		return existing

	var container := Node3D.new()
	container.name = NEIGHBORHOOD_INFILL_NODE
	container.add_to_group("ultra_only_nodes")
	scene_root.add_child(container)

	var road_entries := _collect_neighborhood_road_polylines(scene_root)
	if road_entries.is_empty():
		container.set_meta("infill_house_count", 0)
		return container

	var height_info := UltraCourseEnhancerGD.get_cached_terrain_height_lookup(scene_root)
	var has_height_data := bool(height_info.get("is_regular_grid", false)) or bool(height_info.get("is_tri_grid", false)) or not (height_info.get("grid", {}) as Dictionary).is_empty()
	if not has_height_data:
		container.set_meta("infill_house_count", 0)
		return container

	var t_min_x := float(height_info.get("min_x", -1500.0))
	var t_max_x := float(height_info.get("max_x", 1500.0))
	var t_min_z := float(height_info.get("min_z", -1500.0))
	var t_max_z := float(height_info.get("max_z", 1500.0))

	var excl_polys := UltraCourseEnhancerGD._collect_excluded_course_polygons(scene_root)
	var excl_grid := UltraCourseEnhancerGD._build_excluded_polys_grid(excl_polys, 40.0)
	var occupied_centers := _collect_existing_building_centers(scene_root)
	var cart_paths: Array[PackedVector2Array] = []
	if scene_root.has_meta("cart_path_polylines"):
		var raw_cp = scene_root.get_meta("cart_path_polylines")
		if raw_cp is Array:
			for cp in raw_cp:
				if cp is PackedVector2Array and (cp as PackedVector2Array).size() >= 2:
					cart_paths.append(cp)

	var hole_lines: Array[PackedVector2Array] = []
	if scene_root.has_meta("hole_paths"):
		var raw_hp = scene_root.get_meta("hole_paths")
		if raw_hp is Array:
			for hp in raw_hp:
				if hp is PackedVector2Array and (hp as PackedVector2Array).size() >= 2:
					hole_lines.append(hp as PackedVector2Array)
				elif hp is Array and (hp as Array).size() >= 2:
					var h_pts := PackedVector2Array()
					for p_it in (hp as Array):
						if p_it is Vector2:
							h_pts.append(p_it as Vector2)
						elif p_it is Array and (p_it as Array).size() >= 2:
							h_pts.append(Vector2(float(p_it[0]), float(p_it[1])))
					if h_pts.size() >= 2:
						hole_lines.append(h_pts)
	var holes_info: Dictionary = UltraCoursePropsGD._load_course_holes_info(scene_root)
	if holes_info.is_empty() and scene_root.has_meta("hole_info_override") and scene_root.get_meta("hole_info_override") is Dictionary:
		holes_info = scene_root.get_meta("hole_info_override") as Dictionary
	for h_key in holes_info.keys():
		var h_dict: Dictionary = holes_info.get(h_key, {})
		if not (h_dict is Dictionary):
			continue
		var h_pts2 := PackedVector2Array()
		var hp_raw = h_dict.get("Hole Path", h_dict.get("HolePath", []))
		if hp_raw is Array:
			for p_raw in (hp_raw as Array):
				if p_raw is Array and (p_raw as Array).size() >= 2:
					h_pts2.append(Vector2(float(p_raw[0]), float(p_raw[1])))
		if h_pts2.size() >= 2:
			hole_lines.append(h_pts2)
		var tb_raw = h_dict.get("Tee Boxes", h_dict.get("TeeBoxes", {}))
		var hl_raw = h_dict.get("Hole Location", h_dict.get("HoleLocation", []))
		if hl_raw is Array and (hl_raw as Array).size() >= 2 and tb_raw is Dictionary:
			var gp2 := Vector2(float(hl_raw[0]), float(hl_raw[1]))
			for tb_v in (tb_raw as Dictionary).values():
				if tb_v is Array and (tb_v as Array).size() >= 2:
					var tp2 := Vector2(float(tb_v[0]), float(tb_v[1]))
					if tp2.distance_to(gp2) > 10.0:
						hole_lines.append(PackedVector2Array([tp2, gp2]))

	var course_boundaries: Array[PackedVector2Array] = []
	if scene_root.has_meta("course_boundary_polygons"):
		var raw_cb = scene_root.get_meta("course_boundary_polygons")
		if raw_cb is Array:
			for cb in (raw_cb as Array):
				if cb is PackedVector2Array and (cb as PackedVector2Array).size() >= 3:
					course_boundaries.append(cb as PackedVector2Array)

	var parking_polys: Array[PackedVector2Array] = []
	if scene_root.has_meta("parking_polygons"):
		var raw_pk = scene_root.get_meta("parking_polygons")
		if raw_pk is Array:
			for pk in (raw_pk as Array):
				if pk is Dictionary and pk.get("points") is PackedVector2Array:
					var pkp: PackedVector2Array = pk.get("points")
					if pkp.size() >= 3:
						parking_polys.append(pkp)

	var water_polys := _collect_water_polygons_2d(scene_root)
	var sat_img: Image = null
	var cdir := BiomeClassifierGD.resolve_course_dir(scene_root)
	if not cdir.is_empty():
		var sat_path := cdir.path_join("satellite.png")
		if FileAccess.file_exists(sat_path):
			sat_img = Image.load_from_file(sat_path)

	var all_road_pts: Array[PackedVector2Array] = []
	for re in road_entries:
		all_road_pts.append(re["pts"] as PackedVector2Array)

	# Build dangling road endpoints so dead-end suburban streets also receive cul-de-sac end houses
	var dangling_ends: Array[Dictionary] = []
	for r_idx in range(road_entries.size()):
		var re: Dictionary = road_entries[r_idx]
		if not bool(re.get("eligible", true)):
			continue
		var pts: PackedVector2Array = re["pts"]
		if pts.size() < 2:
			continue
		for end_i in [0, 1]:
			var tip := pts[0] if end_i == 0 else pts[pts.size() - 1]
			var prev := pts[1] if end_i == 0 else pts[pts.size() - 2]
			var out_dir := tip - prev
			if out_dir.length_squared() < 0.25:
				continue
			out_dir = out_dir.normalized()
			var near_other := false
			for o_idx in range(all_road_pts.size()):
				if o_idx == r_idx:
					continue
				if _min_dist_to_polyline(tip, all_road_pts[o_idx]) < 16.0:
					near_other = true
					break
			if near_other:
				continue
			var near_golf := false
			for cb in course_boundaries:
				if Geometry2D.is_point_in_polygon(tip, cb) or _min_dist_to_polygon_edge(tip, cb) < 75.0:
					near_golf = true
					break
			if not near_golf:
				for hl in hole_lines:
					if _min_dist_to_polyline(tip, hl) < 90.0:
						near_golf = true
						break
			if not near_golf:
				for ep in excl_polys:
					if str(ep.get("kind", "")) in ["green", "fairway", "tee", "bunker", "driving_range"]:
						var pl: PackedVector2Array = ep.get("poly", PackedVector2Array())
						if pl.size() >= 3 and (Geometry2D.is_point_in_polygon(tip, pl) or _min_dist_to_polygon_edge(tip, pl) < 90.0):
							near_golf = true
							break
			if not near_golf:
				for cart_p in cart_paths:
					if _min_dist_to_polyline(tip, cart_p) < 55.0:
						near_golf = true
						break
			if not near_golf:
				dangling_ends.append({"tip": tip, "dir": out_dir})

	var placed_boxes: Array[Dictionary] = []
	var infill_rects: Array[Rect2] = []
	var wall_colors := [
		Color(0.36, 0.33, 0.28),
		Color(0.24, 0.16, 0.10),
		Color(0.22, 0.09, 0.065),
		Color(0.28, 0.26, 0.23),
	]
	var roof_colors := [
		Color(0.032, 0.035, 0.042),
		Color(0.055, 0.040, 0.030),
		Color(0.045, 0.050, 0.058),
	]

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var max_infill := clampi(road_entries.size() * 8, 600, 950)
	var rep_lake_y: float = float(scene_root.get_meta("repaired_lake_surface_y", -99999.0))

	var try_place_lot := func(lot_pos: Vector2, front_dir: Vector2) -> void:
		if placed_boxes.size() >= max_infill:
			return
		var fdir := front_dir.normalized()
		if fdir.length_squared() < 0.01:
			return
		var av := -fdir
		var au := Vector2(av.y, -av.x)
		var h_val := absi(int(round(lot_pos.x * 31.0)) * 73856093 ^ int(round(lot_pos.y * 31.0)) * 19349663)
		var hw := 5.2 + float(h_val & 0xFF) / 255.0 * 2.4
		var hd := 4.4 + float((h_val >> 8) & 0xFF) / 255.0 * 1.8

		if lot_pos.x < t_min_x + 14.0 or lot_pos.x > t_max_x - 14.0 or \
		   lot_pos.y < t_min_z + 14.0 or lot_pos.y > t_max_z - 14.0:
			return

		for oc in occupied_centers:
			if (oc as Vector2).distance_squared_to(lot_pos) < 324.0: # 18m
				return

		var check_pts := [
			lot_pos,
			lot_pos - au * (hw + 2.5) - av * (hd + 2.5),
			lot_pos + au * (hw + 2.5) - av * (hd + 2.5),
			lot_pos + au * (hw + 2.5) + av * (hd + 2.5),
			lot_pos - au * (hw + 2.5) + av * (hd + 2.5)
		]
		for cp in check_pts:
			if UltraCourseEnhancerGD._point_in_excluded_polys(cp, excl_polys, excl_grid):
				return

		# Strictly forbid placing synthetic infill houses on or close to the golf course (only genuine OSM houses belong there)
		for cb in course_boundaries:
			if Geometry2D.is_point_in_polygon(lot_pos, cb) or _min_dist_to_polygon_edge(lot_pos, cb) < 45.0:
				return

		var golf_corridor_dirs: Array[Vector2] = []
		for hl in hole_lines:
			var best_hd := 1e12
			var best_hp := Vector2.ZERO
			for hi in range(hl.size() - 1):
				var cp_h := Geometry2D.get_closest_point_to_segment(lot_pos, hl[hi], hl[hi + 1])
				var dh := lot_pos.distance_to(cp_h)
				if dh < best_hd:
					best_hd = dh
					best_hp = cp_h
			if best_hd < 60.0:
				return
			if best_hd < 125.0 and best_hd > 0.5:
				golf_corridor_dirs.append((best_hp - lot_pos).normalized())

		for ep in excl_polys:
			var kind: String = str(ep.get("kind", "other"))
			var is_golf_surface := kind in ["green", "fairway", "tee", "bunker", "driving_range"]
			var aabb: Rect2 = ep.get("aabb", Rect2())
			var min_margin := 60.0 if is_golf_surface else (42.0 if kind == "clubhouse" else (14.0 if kind == "building" else 16.0))
			if aabb.size != Vector2.ZERO and not aabb.grow(maxf(min_margin, 125.0 if is_golf_surface else 0.0)).has_point(lot_pos):
				continue
			var poly: PackedVector2Array = ep.get("poly", PackedVector2Array())
			if poly.size() < 3:
				continue
			if Geometry2D.is_point_in_polygon(lot_pos, poly):
				return
			var dp := _min_dist_to_polygon_edge(lot_pos, poly)
			if dp < min_margin:
				return
			if is_golf_surface and dp < 125.0 and dp > 0.5:
				var c_p := aabb.get_center() if aabb.size != Vector2.ZERO else poly[0]
				golf_corridor_dirs.append((c_p - lot_pos).normalized())

		for gi in range(golf_corridor_dirs.size()):
			for gj in range(gi + 1, golf_corridor_dirs.size()):
				if golf_corridor_dirs[gi].dot(golf_corridor_dirs[gj]) < -0.20:
					return

		for pkp in parking_polys:
			if Geometry2D.is_point_in_polygon(lot_pos, pkp) or _min_dist_to_polygon_edge(lot_pos, pkp) < 35.0:
				return

		for wp in water_polys:
			if wp.size() >= 3 and (Geometry2D.is_point_in_polygon(lot_pos, wp) or _min_dist_to_polygon_edge(lot_pos, wp) < 16.0):
				return

		for rp in all_road_pts:
			if _min_dist_to_polyline(lot_pos, rp) < 10.5:
				return

		for cart_p in cart_paths:
			if _min_dist_to_polyline(lot_pos, cart_p) < 42.0:
				return

		if sat_img != null and not sat_img.is_empty():
			var span_x := t_max_x - t_min_x
			var span_z := t_max_z - t_min_z
			if span_x > 1.0 and span_z > 1.0:
				var px := clampi(int(((lot_pos.x - t_min_x) / span_x) * float(sat_img.get_width())), 0, sat_img.get_width() - 1)
				var py := clampi(int(((lot_pos.y - t_min_z) / span_z) * float(sat_img.get_height())), 0, sat_img.get_height() - 1)
				var sc := sat_img.get_pixel(px, py)
				if sc.b > sc.r * 1.08 and sc.b > sc.g * 0.96:
					return

		var gy := CourseDetailEnhancerGD._sample_height(lot_pos.x, lot_pos.y, height_info, 0.0)
		var h0 := CourseDetailEnhancerGD._sample_height(lot_pos.x + au.x * 5.5, lot_pos.y + au.y * 5.5, height_info, gy)
		var h1 := CourseDetailEnhancerGD._sample_height(lot_pos.x - au.x * 5.5, lot_pos.y - au.y * 5.5, height_info, gy)
		var h2 := CourseDetailEnhancerGD._sample_height(lot_pos.x + av.x * 5.5, lot_pos.y + av.y * 5.5, height_info, gy)
		var h3 := CourseDetailEnhancerGD._sample_height(lot_pos.x - av.x * 5.5, lot_pos.y - av.y * 5.5, height_info, gy)
		var min_h := minf(gy, minf(minf(h0, h1), minf(h2, h3)))
		var max_h := maxf(gy, maxf(maxf(h0, h1), maxf(h2, h3)))
		if max_h - min_h > 3.8:
			return
		if rep_lake_y > -9000.0 and min_h <= rep_lake_y + 0.65:
			return

		var idx := placed_boxes.size()
		var wh := 4.0 + float((h_val >> 16) & 0x3F) / 63.0 * 2.1
		var rh := 1.7 + float((h_val >> 22) & 0x1F) / 31.0 * 1.2
		var w_col: Color = wall_colors[idx % wall_colors.size()]
		var r_col: Color = roof_colors[idx % roof_colors.size()]
		var w_mat := 6 if (idx % 4 == 0 or idx % 4 == 3) else (5 if idx % 4 == 1 else 3)
		var r_mat := 1 if idx % 2 == 0 else 2

		_emit_box_uv2(st, lot_pos, au, av, hw + 0.14, hd + 0.14, gy - 3.5, gy + 0.65, Color(0.14, 0.13, 0.11), 4)
		_emit_box_uv2(st, lot_pos, au, av, hw, hd, gy + 0.65, gy + wh, w_col, w_mat)
		_emit_hip_roof_uv2(st, lot_pos, au, av, hw + 0.50, hd + 0.50, gy + wh, gy + wh + rh, r_col, r_mat)

		var side_s := 1.0 if (idx % 2 == 0) else -1.0
		var wing_c := lot_pos + au * (hw * 0.42 * side_s) + av * (hd * 0.62)
		var wing_hw := hw * 0.50
		var wing_hd := hd * 0.52
		var wing_h := wh * 0.78
		_emit_box_uv2(st, wing_c, au, av, wing_hw, wing_hd, gy - 3.0, gy + wing_h, w_col.darkened(0.06), w_mat)
		_emit_hip_roof_uv2(st, wing_c, au, av, wing_hw + 0.42, wing_hd + 0.42, gy + wing_h, gy + wing_h + rh * 0.72, r_col, r_mat)
		_emit_box_uv2(st, lot_pos, au, av, hw + 0.05, hd + 0.05, gy + 1.10, gy + 2.45, Color(0.02, 0.034, 0.048), 9)

		occupied_centers.append(lot_pos)
		placed_boxes.append({"center": lot_pos, "au": au, "av": av, "hu": hw + 2.8, "hv": hd + 3.2})
		var ext := Vector2(absf(au.x) * (hw + 3.0) + absf(av.x) * (hd + 3.5), absf(au.y) * (hw + 3.0) + absf(av.y) * (hd + 3.5))
		infill_rects.append(Rect2(lot_pos - ext, ext * 2.0))

	# Prioritize dead-end streets / cul-de-sacs first, then interleave all eligible roads in 2 passes
	# so every quadrant fills evenly before reaching max_infill.
	for ep in dangling_ends:
		if placed_boxes.size() >= max_infill:
			break
		var tip: Vector2 = ep["tip"]
		var odir: Vector2 = ep["dir"]
		var pdir := Vector2(-odir.y, odir.x)
		try_place_lot.call(tip + odir * 18.0, -odir)
		try_place_lot.call(tip + (odir * 0.72 + pdir * 0.69) * 18.0, -(odir * 0.72 + pdir * 0.69))
		try_place_lot.call(tip + (odir * 0.72 - pdir * 0.69) * 18.0, -(odir * 0.72 - pdir * 0.69))

	for pass_idx in range(2):
		if placed_boxes.size() >= max_infill:
			break
		var phase_offset := 12.0 if pass_idx == 0 else 34.0
		var lot_step := 44.0
		for re in road_entries:
			if placed_boxes.size() >= max_infill:
				break
			if not bool(re.get("eligible", true)):
				continue
			var pts: PackedVector2Array = re["pts"]
			if pts.size() < 2:
				continue
			var total_len := 0.0
			for i in range(pts.size() - 1):
				total_len += pts[i].distance_to(pts[i + 1])
			if total_len < 20.0:
				continue

			var next_d := phase_offset
			var accum := 0.0
			for i in range(pts.size() - 1):
				if placed_boxes.size() >= max_infill:
					break
				var a := pts[i]
				var b := pts[i + 1]
				var seg := b - a
				var seg_len := seg.length()
				if seg_len < 0.5:
					continue
				var fwd := seg / seg_len
				var perp := Vector2(-fwd.y, fwd.x)
				while next_d <= accum + seg_len and next_d <= total_len - 8.0 and placed_boxes.size() < max_infill:
					var lt := (next_d - accum) / seg_len
					var bp := a + seg * lt
					try_place_lot.call(bp + perp * 16.0, -perp)
					try_place_lot.call(bp - perp * 16.0, perp)
					next_d += lot_step
				accum += seg_len

	container.set_meta("infill_house_count", placed_boxes.size())
	container.set_meta("infill_house_rects", infill_rects)
	if placed_boxes.is_empty():
		return container

	var mesh := st.commit()
	if mesh != null and mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.name = "NeighborhoodInfillHouses"
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = 1800.0
		mi.visibility_range_end_margin = 160.0
		mi.add_to_group("buildings")
		mi.set_meta("is_building", true)
		var sm := MobilePerformance.get_ultra_building_material()
		if sm != null:
			mi.material_override = sm
			mi.set_instance_shader_parameter("inst_bld_kind", 2.0)
		else:
			var shader := load("res://Courses/Environments/shaders/building_ultra.gdshader") as Shader
			if shader != null:
				var fallback_sm := ShaderMaterial.new()
				fallback_sm.shader = shader
				mi.material_override = fallback_sm
				mi.set_instance_shader_parameter("inst_bld_kind", 2.0)
		container.add_child(mi)

	_suppress_trees_in_ob_boxes(scene_root, placed_boxes)
	return container


static func _collect_neighborhood_road_polylines(scene_root: Node) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if scene_root == null:
		return entries

	var excluded_road_polys: Array[PackedVector2Array] = []
	var eligible_road_polys: Array[PackedVector2Array] = []
	for ch in scene_root.get_children():
		if not (ch is StaticBody3D):
			continue
		var sb := ch as StaticBody3D
		if not bool(sb.get_meta("is_road", false)) and not sb.name.to_lower().begins_with("road_static"):
			continue
		var ht := str(sb.get_meta("highway_type", "")).to_lower()
		var extracted := _extract_centerline_from_road_body(sb)
		if extracted.size() < 2:
			continue
		var road_len := 0.0
		for ri in range(extracted.size() - 1):
			road_len += extracted[ri].distance_to(extracted[ri + 1])
		var is_major_hwy := ht in ["motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link"]
		var is_service_drive := (ht == "service")
		var is_path := ht in ["footway", "cycleway", "path", "steps", "bridleway", "track"]
		var eligible_type := not is_major_hwy and not is_service_drive and not is_path
		if not eligible_type:
			excluded_road_polys.append(extracted)
		else:
			eligible_road_polys.append(extracted)
			entries.append({"pts": extracted, "eligible": true})

	if scene_root.has_meta("road_polylines"):
		var raw = scene_root.get_meta("road_polylines")
		if raw is Array:
			entries.clear()
			for poly in raw:
				if not (poly is PackedVector2Array) or (poly as PackedVector2Array).size() < 2:
					continue
				var pts := poly as PackedVector2Array
				var p_len := 0.0
				for pi in range(pts.size() - 1):
					p_len += pts[pi].distance_to(pts[pi + 1])
				var p25 := pts[clampi(pts.size() / 4, 0, pts.size() - 1)]
				var mid := pts[pts.size() / 2]
				var p75 := pts[clampi((pts.size() * 3) / 4, 0, pts.size() - 1)]
				var matches_elig := false
				for ep_pts in eligible_road_polys:
					if _min_dist_to_polyline(mid, ep_pts) < 6.0:
						matches_elig = true
						break
				var is_excluded_hwy := false
				if not matches_elig or p_len < 22.0:
					for ex_pts in excluded_road_polys:
						if _min_dist_to_polyline(p25, ex_pts) < 9.0 and _min_dist_to_polyline(p75, ex_pts) < 9.0:
							is_excluded_hwy = true
							break
				entries.append({"pts": pts, "eligible": not is_excluded_hwy})
	return entries


static func _extract_centerline_from_road_body(sb: StaticBody3D) -> PackedVector2Array:
	var out := PackedVector2Array()
	if sb == null:
		return out
	for ch in sb.get_children():
		var mi := ch as MeshInstance3D
		if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var arrays := mi.mesh.surface_get_arrays(0)
		if arrays.size() <= Mesh.ARRAY_TEX_UV:
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		if verts.size() != uvs.size() or verts.is_empty():
			continue
		var pairs: Array = []
		for i in range(verts.size()):
			if absf(uvs[i].x) < 0.05:
				pairs.append([uvs[i].y, Vector2(verts[i].x, verts[i].z)])
		if pairs.size() >= 2:
			pairs.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
			for pair in pairs:
				var pt: Vector2 = pair[1]
				if out.is_empty() or out[out.size() - 1].distance_squared_to(pt) > 1.0:
					out.append(pt)
			break
	return out


static func _collect_existing_building_centers(scene_root: Node) -> Array[Vector2]:
	var centers: Array[Vector2] = []
	if scene_root == null:
		return centers
	if scene_root.has_meta("building_polygons"):
		var raw = scene_root.get_meta("building_polygons")
		if raw is Array:
			for poly in raw:
				if poly is PackedVector2Array and (poly as PackedVector2Array).size() >= 3:
					var pa := poly as PackedVector2Array
					var s := Vector2.ZERO
					for pt in pa:
						s += pt
					centers.append(s / float(pa.size()))
	for ch in scene_root.get_children():
		var ln := ch.name.to_lower()
		if ch.is_in_group("buildings") or bool(ch.get_meta("is_building", false)) or \
		   ln.begins_with("building_") or ln.begins_with("house_") or ln.begins_with("clubhouse_"):
			var mi := ch as MeshInstance3D
			if mi == null:
				mi = ch.find_child("*", true, false) as MeshInstance3D
			if mi != null and mi.mesh != null:
				var ab := mi.mesh.get_aabb()
				var gp := mi.global_position if mi.is_inside_tree() else mi.position
				var c := ab.get_center() + gp
				centers.append(Vector2(c.x, c.z))
	return centers


static func _collect_water_polygons_2d(scene_root: Node) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	if scene_root == null:
		return out
	for ch in scene_root.find_children("*", "StaticBody3D", true, false):
		var sb := ch as StaticBody3D
		if sb == null:
			continue
		if not bool(sb.get_meta("is_water", false)) and not sb.name.to_lower().begins_with("water_static"):
			continue
		var wp = sb.get_meta("water_points", PackedVector2Array())
		if wp is PackedVector2Array and (wp as PackedVector2Array).size() >= 3:
			out.append(wp as PackedVector2Array)
	return out


static func _min_dist_to_polyline(pt: Vector2, poly: PackedVector2Array) -> float:
	var best := 1e12
	for i in range(poly.size() - 1):
		var c := Geometry2D.get_closest_point_to_segment(pt, poly[i], poly[i + 1])
		var d := pt.distance_to(c)
		if d < best:
			best = d
	return best


static func _min_dist_to_polygon_edge(pt: Vector2, poly: PackedVector2Array) -> float:
	var n := poly.size()
	if n < 3:
		return 1e12
	var best := 1e12
	for i in range(n):
		var c := Geometry2D.get_closest_point_to_segment(pt, poly[i], poly[(i + 1) % n])
		var d := pt.distance_to(c)
		if d < best:
			best = d
	return best


static func _suppress_trees_in_ob_boxes(scene_root: Node, boxes: Array[Dictionary]) -> void:
	if scene_root == null or boxes.is_empty():
		return
	var saved: Array = scene_root.get_meta("_ultra_suppressed_trees", []) if scene_root.has_meta("_ultra_suppressed_trees") else []
	for mmi_n in scene_root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := mmi_n as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		var ln := mmi.name.to_lower()
		var pn := mmi.get_parent().name.to_lower() if mmi.get_parent() != null else ""
		if not (ln.contains("tree") or ln.contains("bush") or ln.contains("shrub") or ln.contains("hedge") or ln.contains("foliage") or pn.contains("foliage") or pn.contains("trees") or mmi.is_in_group("trees")):
			continue
		var mm := mmi.multimesh
		var gx := mmi.global_transform if mmi.is_inside_tree() else mmi.transform
		for i in range(mm.instance_count):
			var xf := mm.get_instance_transform(i)
			if xf.basis.get_scale().length_squared() < 0.0001:
				continue
			var wp := gx * xf.origin
			for bx in boxes:
				var c: Vector2 = bx["center"]
				var au: Vector2 = bx["au"]
				var av: Vector2 = bx["av"]
				var hu := float(bx["hu"])
				var hv := float(bx["hv"])
				var d := Vector2(wp.x - c.x, wp.z - c.y)
				if absf(d.dot(au)) <= hu and absf(d.dot(av)) <= hv:
					saved.append({"mmi": mmi, "idx": i, "xf": xf})
					mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), xf.origin))
					break
	scene_root.set_meta("_ultra_suppressed_trees", saved)


# ---------------------------------------------------------------------------
# Internal geometry & sampling helpers
# ---------------------------------------------------------------------------

static func _synthesize_resort_parking_lot(scene_root: Node, club_fp: Dictionary, height_info: Dictionary) -> Dictionary:
	var c: Vector2 = club_fp.get("obb_center", club_fp.get("center", Vector2.ZERO))
	var au: Vector2 = (club_fp.get("axis_u", Vector2(1.0, 0.0)) as Vector2).normalized()
	var av: Vector2 = (club_fp.get("axis_v", Vector2(0.0, 1.0)) as Vector2).normalized()
	var hu := float(club_fp.get("half_u", 16.0))
	var hv := float(club_fp.get("half_v", 11.0))

	var hole1_tee := _find_hole1_tee_pos2(scene_root)
	if hole1_tee != Vector2.ZERO and (hole1_tee - c).dot(av) < 0.0:
		av = -av
		au = -au

	var terrain := _find_course_terrain(scene_root)
	var splat_data := UltraCourseEnhancerGD._get_splat_data(terrain)
	var simg: Image = splat_data.get("img", null) as Image
	var sw: int = simg.get_width() if simg != null else 0
	var sh: int = simg.get_height() if simg != null else 0
	var t_min_x := -400.0
	var t_min_z := -400.0
	var t_sx := 800.0
	var t_sz := 800.0
	if terrain != null and terrain.mesh != null:
		var ta := terrain.mesh.get_aabb()
		var txf := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
		t_min_x = txf.origin.x + ta.position.x
		t_min_z = txf.origin.z + ta.position.z
		t_sx = maxf(ta.size.x, 1.0)
		t_sz = maxf(ta.size.z, 1.0)
	var path_excl := UltraCourseEnhancerGD.build_path_exclusion_index(scene_root, 1.6, 1.6)
	var poly_excl := UltraCourseEnhancerGD._collect_excluded_course_polygons(scene_root)
	var poly_grid := UltraCourseEnhancerGD._build_excluded_polys_grid(poly_excl, 32.0)

	# Candidate arrival-side offsets behind / flanking the clubhouse (opposite the golf course)
	var candidates := [
		{"off": -av * (hv + 22.0), "hu": 17.5, "hv": 10.5},
		{"off": -av * (hv + 20.0) + au * (hu + 18.0), "hu": 15.0, "hv": 9.5},
		{"off": -av * (hv + 20.0) - au * (hu + 18.0), "hu": 15.0, "hv": 9.5},
		{"off": au * (hu + 24.0), "hu": 14.0, "hv": 9.5},
		{"off": -au * (hu + 24.0), "hu": 14.0, "hv": 9.5},
	]

	var best_lot: Dictionary = {}
	var best_relief: float = INF
	for cand in candidates:
		var cand_off: Vector2 = cand["off"]
		var cand_c: Vector2 = c + cand_off
		var lot_hu := float(cand["hu"])
		var lot_hv := float(cand["hv"])
		var clear := true
		var min_y := INF
		var max_y := -INF
		for su: float in [-0.85, 0.0, 0.85]:
			if not clear:
				break
			for sv: float in [-0.85, 0.0, 0.85]:
				var pt: Vector2 = cand_c + au * (lot_hu * su) + av * (lot_hv * sv)
				if not UltraCourseEnhancerGD._is_point_clear_of_course_surfaces(pt.x, pt.y, t_min_x, t_min_z, t_sx, t_sz, simg, sw, sh, path_excl, poly_excl, poly_grid):
					clear = false
					break
				var sy_p := CourseDetailEnhancerGD._sample_height(pt.x, pt.y, height_info, float(club_fp.get("base_y", 0.0)))
				min_y = minf(min_y, sy_p)
				max_y = maxf(max_y, sy_p)
		if clear:
			var relief := max_y - min_y
			if relief < best_relief:
				best_relief = relief
				var poly := PackedVector2Array([
					cand_c - au * lot_hu - av * lot_hv,
					cand_c + au * lot_hu - av * lot_hv,
					cand_c + au * lot_hu + av * lot_hv,
					cand_c - au * lot_hu + av * lot_hv,
				])
				best_lot = {
					"points": poly,
					"center": cand_c,
					"center_y": CourseDetailEnhancerGD._sample_height(cand_c.x, cand_c.y, height_info, float(club_fp.get("base_y", 0.0))),
					"relief": relief,
					"axis_u": au,
					"axis_v": av,
					"half_u": lot_hu,
					"half_v": lot_hv,
				}
	return best_lot


static func _build_synthesized_parking_mesh(lots: Array[Dictionary], height_info: Dictionary) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var asphalt_col := Color(0.09, 0.095, 0.105)
	var curb_col := Color(0.68, 0.67, 0.63)
	var stripe_col := Color(0.92, 0.89, 0.80)

	for lot in lots:
		var c: Vector2 = lot["center"]
		var au: Vector2 = lot["axis_u"]
		var av: Vector2 = lot["axis_v"]
		var hu := float(lot["half_u"])
		var hv := float(lot["half_v"])
		var gy := CourseDetailEnhancerGD._sample_height(c.x, c.y, height_info, float(lot.get("center_y", 0.0)))

		# Subdivide pad 6x4 so deck hugs gentle grade cleanly + solid curb skirting
		var cols := 6
		var rows := 4
		for rx in range(cols):
			var u0 := -hu + (float(rx) / float(cols)) * (hu * 2.0)
			var u1 := -hu + (float(rx + 1) / float(cols)) * (hu * 2.0)
			for rz in range(rows):
				var v0 := -hv + (float(rz) / float(rows)) * (hv * 2.0)
				var v1 := -hv + (float(rz + 1) / float(rows)) * (hv * 2.0)
				var p00 := c + au * u0 + av * v0
				var p10 := c + au * u1 + av * v0
				var p11 := c + au * u1 + av * v1
				var p01 := c + au * u0 + av * v1
				var y00 := CourseDetailEnhancerGD._sample_height(p00.x, p00.y, height_info, gy) + 0.21
				var y10 := CourseDetailEnhancerGD._sample_height(p10.x, p10.y, height_info, gy) + 0.21
				var y11 := CourseDetailEnhancerGD._sample_height(p11.x, p11.y, height_info, gy) + 0.21
				var y01 := CourseDetailEnhancerGD._sample_height(p01.x, p01.y, height_info, gy) + 0.21
				_add_quad_col(st, Vector3(p00.x, y00, p00.y), Vector3(p10.x, y10, p10.y), Vector3(p11.x, y11, p11.y), Vector3(p01.x, y01, p01.y), asphalt_col, Vector3.UP)

		# Perimeter concrete curb ring + skirt down into terrain
		var base_min := gy - 1.5
		_emit_box_uv2(st, c - av * (hv + 0.14), au, av, hu + 0.25, 0.16, base_min, gy + 0.26, curb_col, 4)
		_emit_box_uv2(st, c + av * (hv + 0.14), au, av, hu + 0.25, 0.16, base_min, gy + 0.26, curb_col, 4)
		_emit_box_uv2(st, c - au * (hu + 0.14), au, av, 0.16, hv + 0.25, base_min, gy + 0.26, curb_col, 4)
		_emit_box_uv2(st, c + au * (hu + 0.14), au, av, 0.16, hv + 0.25, base_min, gy + 0.26, curb_col, 4)

		# White parking stall stripes
		var row_v := -hv + 3.2
		while row_v <= hv - 3.2:
			var u_s := -hu + 1.6
			while u_s <= hu - 1.6:
				var sa := c + au * u_s + av * (row_v - 2.4)
				var sb := c + au * u_s + av * (row_v + 2.4)
				var ya := CourseDetailEnhancerGD._sample_height(sa.x, sa.y, height_info, gy) + 0.232
				var yb := CourseDetailEnhancerGD._sample_height(sb.x, sb.y, height_info, gy) + 0.232
				var pw := au * 0.065
				_add_quad_col(st, Vector3(sa.x - pw.x, ya, sa.y - pw.y), Vector3(sa.x + pw.x, ya, sa.y + pw.y), Vector3(sb.x + pw.x, yb, sb.y + pw.y), Vector3(sb.x - pw.x, yb, sb.y - pw.y), stripe_col, Vector3.UP)
				u_s += 2.85
			row_v += 11.2

	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.name = "SynthesizedParkingLots_Mesh"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("is_parking_lot", true)
	mi.add_to_group("parking_lots")
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.94
	mat.metallic = 0.0
	mat.metallic_specular = 0.06
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	return mi


static func _mask_parking_lots_in_terrain(scene_root: Node, lots: Array[Dictionary]) -> void:
	if scene_root == null or lots.is_empty():
		return
	var terrain: MeshInstance3D = null
	for tname in ["UnifiedTerrain", "RoughGround", "Terrain", "TerrainMesh"]:
		terrain = scene_root.find_child(tname, true, false) as MeshInstance3D
		if terrain != null:
			break
	if terrain == null or terrain.mesh == null:
		return
	var sm := terrain.material_override as ShaderMaterial
	if sm == null and terrain.mesh.get_surface_count() > 0:
		sm = terrain.mesh.surface_get_material(0) as ShaderMaterial
	if sm == null:
		return

	var aabb := terrain.mesh.get_aabb()
	var xf := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
	var min_x := xf.origin.x + aabb.position.x
	var min_z := xf.origin.z + aabb.position.z
	var size_x := maxf(aabb.size.x, 1.0)
	var size_z := maxf(aabb.size.z, 1.0)

	var stamp_on_sdf_b := func(tex_param: String, bounds_min_x: float, bounds_min_z: float, bounds_w: float, bounds_d: float) -> void:
		var tex := sm.get_shader_parameter(tex_param) as ImageTexture
		if tex == null:
			return
		var img := tex.get_image()
		if img == null or img.is_empty():
			return
		if img.is_compressed():
			img.decompress()
		var tw := img.get_width()
		var th := img.get_height()
		var changed := false
		for lot in lots:
			var c: Vector2 = lot.get("center", Vector2.ZERO)
			var au: Vector2 = (lot.get("axis_u", Vector2(1.0, 0.0)) as Vector2).normalized()
			var av: Vector2 = (lot.get("axis_v", Vector2(0.0, 1.0)) as Vector2).normalized()
			var hu := float(lot.get("half_u", 16.0)) + 0.35
			var hv := float(lot.get("half_v", 10.0)) + 0.35
			var rad := sqrt(hu * hu + hv * hv)
			var px0 := clampi(int(floor(((c.x - rad - bounds_min_x) / bounds_w) * float(tw))), 0, tw - 1)
			var px1 := clampi(int(ceil(((c.x + rad - bounds_min_x) / bounds_w) * float(tw))), 0, tw - 1)
			var py0 := clampi(int(floor(((c.y - rad - bounds_min_z) / bounds_d) * float(th))), 0, th - 1)
			var py1 := clampi(int(ceil(((c.y + rad - bounds_min_z) / bounds_d) * float(th))), 0, th - 1)
			for py in range(py0, py1 + 1):
				var wz := bounds_min_z + ((float(py) + 0.5) / float(th)) * bounds_d
				for px in range(px0, px1 + 1):
					var wx := bounds_min_x + ((float(px) + 0.5) / float(tw)) * bounds_w
					var d := Vector2(wx, wz) - c
					if absf(d.dot(au)) <= hu and absf(d.dot(av)) <= hv:
						var old_c := img.get_pixel(px, py)
						img.set_pixel(px, py, Color(1.0, old_c.g, old_c.b, old_c.a))
						changed = true
		if changed:
			tex.update(img)

	stamp_on_sdf_b.call("sdf_agronomy_b", min_x, min_z, size_x, size_z)
	var cb = sm.get_shader_parameter("sdf_clipmap_bounds")
	if cb is Vector4 and (cb as Vector4).z > 1.0:
		var v4 := cb as Vector4
		stamp_on_sdf_b.call("sdf_clipmap_b", v4.x, v4.y, v4.z, v4.w)


static func _make_vehicle_multimesh(
	node_name: String, mesh: Mesh, xforms: Array[Transform3D], vis_end: float, colors: PackedColorArray = PackedColorArray()
) -> MultiMeshInstance3D:
	var work_mesh := mesh.duplicate() as Mesh
	var use_tint := not colors.is_empty() and colors.size() == xforms.size()
	if use_tint and work_mesh != null:
		for s in range(work_mesh.get_surface_count()):
			var surf_mat := work_mesh.surface_get_material(s)
			if surf_mat is StandardMaterial3D:
				var sname := str(surf_mat.resource_name).to_lower()
				if sname.contains("paint"):
					var dup_mat := (surf_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					dup_mat.vertex_color_use_as_albedo = true
					work_mesh.surface_set_material(s, dup_mat)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = use_tint
	mm.mesh = work_mesh if work_mesh != null else mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		if use_tint:
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.visibility_range_end = vis_end
	mmi.visibility_range_end_margin = 40.0
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mmi


static func _build_plinth_mesh(c: Vector2, au: Vector2, av: Vector2, hu: float, hv: float, bottom_y: float, top_y: float) -> MeshInstance3D:
	if top_y <= bottom_y + 0.05:
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit_box_uv2(st, c, au, av, hu, hv, bottom_y, top_y, Color(0.36, 0.34, 0.31), 4)
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var sm := MobilePerformance.get_ultra_building_material()
	if sm != null:
		mi.material_override = sm
		mi.set_instance_shader_parameter("inst_bld_kind", 3.0)
	else:
		var shader := load("res://Courses/Environments/shaders/building_ultra.gdshader") as Shader
		if shader != null:
			var fallback_sm := ShaderMaterial.new()
			fallback_sm.shader = shader
			mi.material_override = fallback_sm
			mi.set_instance_shader_parameter("inst_bld_kind", 3.0)
	return mi


static func _polish_glb_architecture_materials(root: Node) -> void:
	var bld_shader := load("res://Courses/Environments/shaders/building_ultra.gdshader") as Shader
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.mesh.surface_get_material(s)
			if mat is StandardMaterial3D:
				var std := mat as StandardMaterial3D
				var sname := (str(std.resource_name) + " " + str(mi.name)).to_lower()
				if sname.contains("glass") or sname.contains("window"):
					if bld_shader != null:
						var sm := ShaderMaterial.new()
						sm.shader = bld_shader
						sm.set_shader_parameter("override_mat_id", 9)
						mi.set_surface_override_material(s, sm)
						mi.set_instance_shader_parameter("inst_bld_kind", 3.0)
					else:
						std.metallic = 0.35
						std.roughness = 0.06
						std.emission_enabled = false
				else:
					std.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


static func _compute_hierarchy_aabb(node: Node3D) -> AABB:
	var combined := AABB()
	var has_any := false
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var aabb := mi.mesh.get_aabb()
		if not has_any:
			combined = aabb
			has_any = true
		else:
			combined = combined.merge(aabb)
	if not has_any:
		return AABB(Vector3(-12.0, 0.0, -8.0), Vector3(24.0, 9.0, 16.0))
	return combined


static func _find_hole1_tee_pos2(scene_root: Node) -> Vector2:
	if scene_root.has_meta("hole_paths"):
		var hp = scene_root.get_meta("hole_paths")
		if hp is Array and not hp.is_empty():
			var h0 = hp[0]
			if (h0 is PackedVector2Array or h0 is Array) and h0.size() >= 1:
				var pt = h0[0]
				if pt is Vector2:
					return pt
	return Vector2.ZERO


static func _find_course_terrain(scene_root: Node) -> MeshInstance3D:
	for nm in ["UnifiedTerrain", "RoughGround", "Terrain", "TerrainMesh"]:
		var m := scene_root.find_child(nm, true, false) as MeshInstance3D
		if m != null:
			return m
	return null


static func _estimate_course_bounds_2d(scene_root: Node) -> Dictionary:
	var terrain := _find_course_terrain(scene_root)
	if terrain != null and terrain.mesh != null:
		var aabb := terrain.mesh.get_aabb()
		var gx := terrain.global_position.x
		var gz := terrain.global_position.z
		var cx := gx + aabb.position.x + aabb.size.x * 0.5
		var cz := gz + aabb.position.z + aabb.size.z * 0.5
		var rad := maxf(250.0, maxf(aabb.size.x, aabb.size.z) * 0.5)
		return {"center": Vector2(cx, cz), "radius": rad}
	return {"center": Vector2.ZERO, "radius": 450.0}


static func _build_regional_dem_sampler(reg_dem: MeshInstance3D) -> Dictionary:
	if reg_dem == null or reg_dem.mesh == null or reg_dem.mesh.get_surface_count() == 0:
		return {}
	var arrays := reg_dem.mesh.surface_get_arrays(0)
	if arrays.size() <= Mesh.ARRAY_VERTEX:
		return {}
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if verts.is_empty():
		return {}
	var cell := 120.0
	var grid := {}
	var sum_y := 0.0
	var inner_cnt := 0
	var gpos := reg_dem.global_position
	for i in range(verts.size()):
		var v := verts[i] + gpos
		var key := Vector2i(int(floor(v.x / cell)), int(floor(v.z / cell)))
		if not grid.has(key):
			grid[key] = [v.y, 1]
		else:
			var cur: Array = grid[key]
			cur[0] = float(cur[0]) + v.y
			cur[1] = int(cur[1]) + 1
		if i < 320:
			sum_y += v.y
			inner_cnt += 1
	return {
		"cell": cell,
		"grid": grid,
		"avg_inner_y": (sum_y / float(maxi(1, inner_cnt))),
	}


static func _sample_dem_height_and_slope(wx: float, wz: float, info: Dictionary) -> Dictionary:
	var cell := float(info.get("cell", 120.0))
	var grid: Dictionary = info.get("grid", {})
	var ix := int(floor(wx / cell))
	var iz := int(floor(wz / cell))
	var best_y := 0.0
	var found := false
	for r in range(3):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var key := Vector2i(ix + dx, iz + dz)
				if grid.has(key):
					var entry: Array = grid[key]
					best_y = float(entry[0]) / float(maxi(1, int(entry[1])))
					found = true
					break
			if found:
				break
		if found:
			break
	if not found:
		return {"valid": false, "y": 0.0, "slope": 1.0}

	var hy_x := best_y
	var hy_z := best_y
	var kx := Vector2i(ix + 1, iz)
	var kz := Vector2i(ix, iz + 1)
	if grid.has(kx):
		var ex: Array = grid[kx]
		hy_x = float(ex[0]) / float(maxi(1, int(ex[1])))
	if grid.has(kz):
		var ez: Array = grid[kz]
		hy_z = float(ez[0]) / float(maxi(1, int(ez[1])))
	var slope := sqrt(pow((hy_x - best_y) / cell, 2.0) + pow((hy_z - best_y) / cell, 2.0))
	return {"valid": true, "y": best_y, "slope": slope}


static func _emit_box_uv2(st: SurfaceTool, c: Vector2, au: Vector2, av: Vector2, hu: float, hv: float, y0: float, y1: float, col: Color, mat_id: int) -> void:
	var p0 := c - au * hu - av * hv
	var p1 := c + au * hu - av * hv
	var p2 := c + au * hu + av * hv
	var p3 := c - au * hu + av * hv
	var b0 := Vector3(p0.x, y0, p0.y)
	var b1 := Vector3(p1.x, y0, p1.y)
	var b2 := Vector3(p2.x, y0, p2.y)
	var b3 := Vector3(p3.x, y0, p3.y)
	var t0 := Vector3(p0.x, y1, p0.y)
	var t1 := Vector3(p1.x, y1, p1.y)
	var t2 := Vector3(p2.x, y1, p2.y)
	var t3 := Vector3(p3.x, y1, p3.y)
	var uv2 := Vector2(float(mat_id) / 16.0, 0.0)
	_add_quad_uv2(st, b0, b1, t1, t0, col, uv2, Vector3(-av.x, 0.0, -av.y))
	_add_quad_uv2(st, b1, b2, t2, t1, col.darkened(0.05), uv2, Vector3(au.x, 0.0, au.y))
	_add_quad_uv2(st, b2, b3, t3, t2, col, uv2, Vector3(av.x, 0.0, av.y))
	_add_quad_uv2(st, b3, b0, t0, t3, col.darkened(0.05), uv2, Vector3(-au.x, 0.0, -au.y))


static func _emit_hip_roof_uv2(st: SurfaceTool, c: Vector2, au: Vector2, av: Vector2, hu: float, hv: float, eave_y: float, ridge_y: float, col: Color, mat_id: int) -> void:
	var p0 := c - au * hu - av * hv
	var p1 := c + au * hu - av * hv
	var p2 := c + au * hu + av * hv
	var p3 := c - au * hu + av * hv
	var rh := maxf(0.5, hu - hv * 0.65)
	var rl := Vector3(c.x - au.x * rh, ridge_y, c.y - au.y * rh)
	var rr := Vector3(c.x + au.x * rh, ridge_y, c.y + au.y * rh)
	var e0 := Vector3(p0.x, eave_y, p0.y)
	var e1 := Vector3(p1.x, eave_y, p1.y)
	var e2 := Vector3(p2.x, eave_y, p2.y)
	var e3 := Vector3(p3.x, eave_y, p3.y)
	var uv2 := Vector2(float(mat_id) / 16.0, 0.0)
	_add_quad_uv2(st, e0, e1, rr, rl, col, uv2, (e1 - e0).cross(rl - e0).normalized())
	_add_quad_uv2(st, e2, e3, rl, rr, col.darkened(0.08), uv2, (e3 - e2).cross(rr - e2).normalized())
	_add_tri_uv2(st, e3, rl, e0, col.darkened(0.04), uv2)
	_add_tri_uv2(st, e1, rr, e2, col.darkened(0.04), uv2)


static func _add_quad_uv2(st: SurfaceTool, bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3, col: Color, uv2: Vector2, norm: Vector3) -> void:
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(bl)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(tl)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(tr)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(bl)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(tr)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(br)


static func _suppress_trees_in_ob_box(scene_root: Node, center: Vector2, au: Vector2, av: Vector2, half_u: float, half_v: float) -> void:
	if scene_root == null:
		return
	var saved: Array = scene_root.get_meta("_ultra_suppressed_trees", []) if scene_root.has_meta("_ultra_suppressed_trees") else []
	for mmi_n in scene_root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := mmi_n as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			continue
		var ln := mmi.name.to_lower()
		var pn := mmi.get_parent().name.to_lower() if mmi.get_parent() != null else ""
		if not (ln.contains("tree") or ln.contains("bush") or ln.contains("shrub") or ln.contains("hedge") or ln.contains("foliage") or pn.contains("foliage") or pn.contains("trees") or mmi.is_in_group("trees")):
			continue
		var mm := mmi.multimesh
		var gx := mmi.global_transform if mmi.is_inside_tree() else mmi.transform
		for i in range(mm.instance_count):
			var xf := mm.get_instance_transform(i)
			if xf.basis.get_scale().length_squared() < 0.0001:
				continue
			var wp := gx * xf.origin
			var d := Vector2(wp.x - center.x, wp.z - center.y)
			if absf(d.dot(au)) <= half_u and absf(d.dot(av)) <= half_v:
				saved.append({"mmi": mmi, "idx": i, "xf": xf})
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), xf.origin))
	scene_root.set_meta("_ultra_suppressed_trees", saved)


static func _restore_suppressed_trees(scene_root: Node) -> void:
	if scene_root == null or not scene_root.has_meta("_ultra_suppressed_trees"):
		return
	var saved = scene_root.get_meta("_ultra_suppressed_trees")
	if saved is Array:
		for item in saved:
			if item is Dictionary:
				var mmi := item.get("mmi", null) as MultiMeshInstance3D
				var idx := int(item.get("idx", -1))
				if mmi != null and is_instance_valid(mmi) and mmi.multimesh != null and idx >= 0 and idx < mmi.multimesh.instance_count:
					mmi.multimesh.set_instance_transform(idx, item["xf"] as Transform3D)
	scene_root.remove_meta("_ultra_suppressed_trees")


static func _add_tri_uv2(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, uv2: Vector2) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-6:
		return
	if n.y < 0.0:
		var tmp := b
		b = c
		c = tmp
		n = -n
	n = n.normalized()
	st.set_color(col); st.set_uv2(uv2); st.set_normal(n); st.add_vertex(a)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(n); st.add_vertex(b)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(n); st.add_vertex(c)


static func _add_quad_col(st: SurfaceTool, bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3, col: Color, norm: Vector3) -> void:
	var uv2 := Vector2.ZERO
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(bl)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(tl)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(tr)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(bl)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(tr)
	st.set_color(col); st.set_uv2(uv2); st.set_normal(norm); st.add_vertex(br)
