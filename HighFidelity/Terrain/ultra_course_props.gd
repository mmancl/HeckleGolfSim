class_name UltraCourseProps
extends RefCounted

## Phase 6 Change 6.2: Complete Golf Course Storytelling Prop Catalog (Ultra Desktop Only)
##   - Biome-matched tee markers, hole tee signs with runtime CanvasTexture info plaques,
##     ball washers, benches, trash bins, divot mix boxes
##   - 100/150/200yd fairway yardage plates & stakes, sprinkler heads, red/yellow hazard stakes, bunker rakes
##   - Timber/stone bridges across water crossings + granite/timber waterfront bulkheads
##   - Clubhouse courtyard golf carts, patio sets, putting clock, stone planters
##   - Embroidered numbered flag texture upgrade on Ultra

const PROPS_NODE_NAME := "UltraCourseProps"

const BiomeClassifierGD = preload("res://HighFidelity/Foliage/biome_classifier.gd")
const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")
const UltraCourseEnhancerGD = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const CourseDetailEnhancerGD = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")

static var _sign_texture_cache: Dictionary = {}
static var _flag_emblem_cache: Dictionary = {}


static func apply(scene_root: Node, enabled: bool, preserve_emblems_when_disabled: bool = false) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return

	if not enabled:
		var existing := scene_root.get_node_or_null(PROPS_NODE_NAME) as Node3D
		if existing != null:
			existing.visible = false
		if not preserve_emblems_when_disabled:
			_set_ultra_flag_emblems(scene_root, false)
		return

	ensure_props(scene_root)
	var node := scene_root.get_node_or_null(PROPS_NODE_NAME) as Node3D
	if node != null:
		node.visible = true
	_set_ultra_flag_emblems(scene_root, true)


static func ensure_props(scene_root: Node) -> Node3D:
	var existing := scene_root.get_node_or_null(PROPS_NODE_NAME) as Node3D
	if existing != null:
		return existing

	var root := Node3D.new()
	root.name = PROPS_NODE_NAME
	root.add_to_group("ultra_only_nodes")
	scene_root.add_child(root)

	var biome_id := BiomeClassifierGD.detect_course_biome(scene_root)
	var height_info := UltraCourseEnhancerGD.get_cached_terrain_height_lookup(scene_root)
	var terrain := _find_course_terrain(scene_root)
	var splat_data := UltraCourseEnhancerGD._get_splat_data(terrain)
	var path_excl := UltraCourseEnhancerGD.build_path_exclusion_index(scene_root, 0.9, 1.2)
	var water_polys := UltraCourseEnhancerGD._collect_water_polygons(scene_root)
	var bunker_polys := UltraCourseEnhancerGD._collect_bunker_polygons(scene_root)
	var holes_info := _load_course_holes_info(scene_root)
	var course_title := _resolve_course_title(scene_root)

	var mm_buckets: Dictionary = {}
	var sign_count := 0

	# 1. Per-hole Tee Storytelling Cluster (Tee Sign Plaque, Bench, Ball Washer, Trash Bin — keeping
	#    TeeboxMarkers' native colored spherical ball markers and single sand divot bucket untouched!)
	#    plus Fairway Yardage Plates (100/150/200 yd) & Sprinkler Heads
	var hole_keys := holes_info.keys()
	hole_keys.sort_custom(func(a, b): return str(a).to_int() < str(b).to_int())

	for hk in hole_keys:
		var hole_num_str := str(maxi(1, str(hk).to_int())) if str(hk).to_int() > 0 else str(hk)
		var h: Dictionary = holes_info[hk]
		var par := int(h.get("Par", 4))
		var hpath: Array = h.get("Hole Path", [])
		var hloc: Array = h.get("Hole Location", [])
		var tboxes: Dictionary = h.get("Tee Boxes", {})

		var green_pt := Vector2.ZERO
		if hloc.size() >= 2:
			green_pt = Vector2(float(hloc[0]), float(hloc[1]))
		elif hpath.size() >= 2:
			var lp = hpath[hpath.size() - 1]
			if lp is Array and lp.size() >= 2:
				green_pt = Vector2(float(lp[0]), float(lp[1]))

		var back_tee := _pick_primary_tee_point(tboxes, hpath)
		if back_tee == Vector2.ZERO or green_pt == Vector2.ZERO:
			continue

		var fwd := (green_pt - back_tee)
		var total_dist_m := fwd.length()
		if total_dist_m < 35.0:
			continue
		fwd = fwd / total_dist_m
		var right := Vector2(fwd.y, -fwd.x)
		var yards_total := int(round(total_dist_m * 1.09361))

		# Preserving TeeboxMarkers' authentic colored sphere ball markers on every tee deck

		# Tee sign with runtime CanvasTexture / painted yardage graphic tucked beside tee deck & facing toward tee box
		var sign_pos := back_tee + fwd * 0.4 + right * 3.8
		if _is_point_over_water(sign_pos, water_polys) or UltraCourseEnhancerGD.is_point_on_path_or_road(sign_pos.x, sign_pos.y, path_excl):
			sign_pos = back_tee + fwd * 0.4 - right * 3.8
		if not _is_point_over_water(sign_pos, water_polys):
			var sy := CourseDetailEnhancerGD._sample_height(sign_pos.x, sign_pos.y, height_info, 0.0)
			var sign_node := _spawn_tee_sign_node(course_title, hole_num_str, par, yards_total, hpath, biome_id)
			if sign_node != null:
				var sign_to_tee := (back_tee - sign_pos).normalized()
				sign_node.transform = _make_xform(sign_pos, sign_to_tee, sy - 0.02, Vector3.ONE)
				root.add_child(sign_node)
				sign_count += 1

		# Tee amenity furniture (bench, ball washer, divot mix box, trash receptacle) placed beside tee ahead of any rear path
		# All +Z-front models face inward toward the tee box so seated spectators watch the shot cleanly with zero overlaps
		var amenity_specs := [
			{"glb": "res://UltraAssets/props/tee_bench.glb", "back": 2.1, "lat": 4.2, "alt_back": 0.8},
			{"glb": "res://UltraAssets/props/ball_washer.glb", "back": 0.8, "lat": -3.9, "alt_back": -0.6},
			{"glb": "res://UltraAssets/props/trash_bin.glb", "back": 2.4, "lat": 6.1, "alt_back": 0.8},
		]
		for spec in amenity_specs:
			var ap := back_tee - fwd * float(spec["back"]) + right * float(spec["lat"])
			if _is_point_over_water(ap, water_polys) or UltraCourseEnhancerGD.is_point_on_path_or_road(ap.x, ap.y, path_excl):
				ap = back_tee - fwd * float(spec["alt_back"]) + right * float(spec["lat"])
			if _is_point_over_water(ap, water_polys) or UltraCourseEnhancerGD.is_point_on_path_or_road(ap.x, ap.y, path_excl):
				ap = back_tee - fwd * float(spec["alt_back"]) - right * float(spec["lat"])
			if not _is_point_over_water(ap, water_polys) and not UltraCourseEnhancerGD.is_point_on_path_or_road(ap.x, ap.y, path_excl):
				var ay := CourseDetailEnhancerGD._sample_height(ap.x, ap.y, height_info, 0.0)
				var to_tee := (back_tee - ap).normalized()
				_push_bucket_xform(mm_buckets, str(spec["glb"]), _make_xform(ap, to_tee, ay - 0.015, Vector3.ONE))

		# Fairway 100 / 150 / 200 yd engraved granite plates & brass-cap sprinkler heads along hole corridor
		for yds_out in [100, 150, 200]:
			var m_out := float(yds_out) / 1.09361
			if m_out >= total_dist_m - 25.0:
				continue
			var plate_pt := green_pt - fwd * m_out
			if _is_point_over_water(plate_pt, water_polys) or _is_point_in_bunkers(plate_pt, bunker_polys):
				continue
			if _is_fairway_splat(plate_pt, terrain, splat_data):
				var py := CourseDetailEnhancerGD._sample_height(plate_pt.x, plate_pt.y, height_info, 0.0)
				_push_bucket_xform(mm_buckets, "res://UltraAssets/props/yardage_plate.glb", _make_xform(plate_pt, fwd, py + 0.008, Vector3.ONE))
				# Flush sprinkler head offset beside fairway spine
				var sp_pt := plate_pt + right * 7.5
				if not _is_point_over_water(sp_pt, water_polys) and _is_fairway_splat(sp_pt, terrain, splat_data):
					var spy := CourseDetailEnhancerGD._sample_height(sp_pt.x, sp_pt.y, height_info, 0.0)
					_push_bucket_xform(mm_buckets, "res://UltraAssets/props/sprinkler_head.glb", _make_xform(sp_pt, fwd, spy + 0.005, Vector3.ONE))

		# Rough edge 150 yd barber-pole stake on par 4/5 holes
		if par >= 4 and total_dist_m > 195.0:
			var m150 := 150.0 / 1.09361
			var stake_base := green_pt - fwd * m150
			for side_s: float in [-1.0, 1.0]:
				var candidate := stake_base + right * (17.5 * side_s)
				if not _is_point_over_water(candidate, water_polys) and not _is_point_in_bunkers(candidate, bunker_polys):
					if not _is_fairway_splat(candidate, terrain, splat_data):
						var sy2 := CourseDetailEnhancerGD._sample_height(candidate.x, candidate.y, height_info, 0.0)
						_push_bucket_xform(mm_buckets, "res://UltraAssets/props/yardage_stake.glb", _make_xform(candidate, fwd, sy2 - 0.02, Vector3.ONE))
						break

	# 2. Bunker Rakes tucked cleanly beside bunker perimeter lips (2 per bunker max)
	var max_bunkers := mini(bunker_polys.size(), 64)
	for bi in range(max_bunkers):
		var bpoly := bunker_polys[bi]
		if bpoly.size() < 4:
			continue
		var bc := Vector2.ZERO
		for pt in bpoly:
			bc += pt
		bc /= float(bpoly.size())
		var idx1 := 0
		var idx2 := int(bpoly.size() / 2)
		for ri in [idx1, idx2]:
			var ep := bpoly[ri]
			var out_d := (ep - bc).normalized()
			if out_d.length_squared() < 0.01:
				out_d = Vector2(1.0, 0.0)
			var rp := ep + out_d * 0.85
			if _is_point_over_water(rp, water_polys) or _is_point_in_bunkers(rp, bunker_polys):
				continue
			var ry := CourseDetailEnhancerGD._sample_height(rp.x, rp.y, height_info, 0.0)
			var tang := Vector2(-out_d.y, out_d.x)
			_push_bucket_xform(mm_buckets, "res://UltraAssets/props/bunker_rake.glb", _make_xform(rp, tang, ry + 0.015, Vector3.ONE))

	# 3. Red / Yellow Hazard Stakes tracing shoreline perimeters
	var hazard_count := 0
	for wpoly in water_polys:
		if wpoly.size() < 4 or hazard_count >= 160:
			continue
		var wc := Vector2.ZERO
		for pt in wpoly:
			wc += pt
		wc /= float(wpoly.size())
		var accum_d := 0.0
		for i in range(wpoly.size()):
			var a := wpoly[i]
			var b := wpoly[(i + 1) % wpoly.size()]
			accum_d += a.distance_to(b)
			if accum_d >= 26.0:
				accum_d = 0.0
				var out_w := (a - wc).normalized()
				var hp := a + out_w * 0.65
				if not _is_point_over_water(hp, water_polys) and not UltraCourseEnhancerGD.is_point_on_path_or_road(hp.x, hp.y, path_excl):
					var hy := CourseDetailEnhancerGD._sample_height(hp.x, hp.y, height_info, 0.0)
					_push_bucket_xform(mm_buckets, "res://UltraAssets/props/hazard_stake.glb", _make_xform(hp, out_w, hy - 0.02, Vector3.ONE))
					hazard_count += 1
					if hazard_count >= 160:
						break

	# 4. Clubhouse Courtyard Arrival Furniture (Golf Carts, Patio Sets, Putting Clock, Stone Planters)
	_populate_clubhouse_courtyard_props(scene_root, mm_buckets, height_info, terrain, splat_data, path_excl, water_polys, biome_id)

	# Commit all pooled prop buckets into MultiMeshInstance3D nodes
	for glb_path in mm_buckets.keys():
		var xforms: Array = mm_buckets[glb_path]
		if xforms.is_empty():
			continue
		var mmi := _create_prop_multimesh(str(glb_path), xforms)
		if mmi != null:
			root.add_child(mmi)

	# 5. Cart-Path Water Crossings: Timber/Stone Bridges & Waterfront Retaining Bulkheads
	_build_water_bridges_and_bulkheads(scene_root, root, water_polys, height_info, biome_id)

	root.set_meta("sign_count", sign_count)
	root.set_meta("prop_bucket_count", mm_buckets.size())
	return root


static func _populate_clubhouse_courtyard_props(
	scene_root: Node,
	mm_buckets: Dictionary,
	height_info: Dictionary,
	terrain: MeshInstance3D,
	splat_data: Dictionary,
	path_excl: Dictionary,
	water_polys: Array[PackedVector2Array],
	biome_id: String
) -> void:
	var c_fp := _resolve_primary_clubhouse_fp(scene_root, height_info)
	if c_fp.is_empty():
		return
	var c: Vector2 = c_fp.get("obb_center", c_fp.get("center", Vector2.ZERO))
	var au: Vector2 = (c_fp.get("axis_u", Vector2(1.0, 0.0)) as Vector2).normalized()
	var av: Vector2 = (c_fp.get("axis_v", Vector2(0.0, 1.0)) as Vector2).normalized()
	var hu := float(c_fp.get("half_u", 16.0))
	var hv := float(c_fp.get("half_v", 11.0))

	# Stone planters flanking clubhouse entrance / veranda apron
	for side_s: float in [-1.0, 1.0]:
		var pp := c + av * (hv + 2.2) + au * (hu * 0.45 * side_s)
		if not _is_point_over_water(pp, water_polys):
			var py := CourseDetailEnhancerGD._sample_height(pp.x, pp.y, height_info, 0.0)
			_push_bucket_xform(mm_buckets, "res://UltraAssets/props/stone_planter.glb", _make_xform(pp, av, py - 0.02, Vector3.ONE))

	# Putting clock centered near practice putting/patio overlook
	var clk_p := c + av * (hv + 5.8) - au * (hu * 0.35)
	if not _is_point_over_water(clk_p, water_polys) and not _is_fairway_splat(clk_p, terrain, splat_data):
		var cy := CourseDetailEnhancerGD._sample_height(clk_p.x, clk_p.y, height_info, 0.0)
		_push_bucket_xform(mm_buckets, "res://UltraAssets/props/putting_clock.glb", _make_xform(clk_p, av, cy - 0.02, Vector3.ONE))

	# Terrace patio table + umbrella sets
	for ti in range(3):
		var tp := c + av * (hv + 3.4) + au * ((float(ti) - 1.0) * 5.2)
		if not _is_point_over_water(tp, water_polys) and not _is_fairway_splat(tp, terrain, splat_data):
			var ty := CourseDetailEnhancerGD._sample_height(tp.x, tp.y, height_info, 0.0)
			_push_bucket_xform(mm_buckets, "res://UltraAssets/props/patio_set.glb", _make_xform(tp, av, ty - 0.02, Vector3.ONE))

	# Golf cart fleet staging row along lateral clubhouse apron
	for ci in range(5):
		var cp := c + au * (hu + 4.8) + av * ((float(ci) - 2.0) * 2.8)
		if not _is_point_over_water(cp, water_polys) and not UltraCourseEnhancerGD.is_point_on_path_or_road(cp.x, cp.y, path_excl):
			if not _is_fairway_splat(cp, terrain, splat_data):
				var cry := CourseDetailEnhancerGD._sample_height(cp.x, cp.y, height_info, 0.0)
				_push_bucket_xform(mm_buckets, "res://UltraAssets/props/golf_cart.glb", _make_xform(cp, au, cry + 0.01, Vector3.ONE))


static func _build_water_bridges_and_bulkheads(
	scene_root: Node,
	root: Node3D,
	water_polys: Array[PackedVector2Array],
	height_info: Dictionary,
	biome_id: String
) -> void:
	if water_polys.is_empty():
		return

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri_count := 0

	var is_stone_bridge := (biome_id == BiomeClassifierGD.COASTAL_LINKS or biome_id == BiomeClassifierGD.DESERT_CANYON)
	var deck_col := Color(0.36, 0.25, 0.16) if not is_stone_bridge else Color(0.56, 0.53, 0.48)
	var rail_col := Color(0.28, 0.19, 0.12) if not is_stone_bridge else Color(0.46, 0.44, 0.40)

	# Inspect cart path polylines for stretches spanning over water polygons
	if scene_root.has_meta("cart_path_polylines"):
		var raw_paths = scene_root.get_meta("cart_path_polylines")
		if raw_paths is Array:
			var bridges_built := 0
			for raw_p in raw_paths:
				if bridges_built >= 12:
					break
				if not (raw_p is Array or raw_p is PackedVector2Array) or raw_p.size() < 2:
					continue
				for i in range(raw_p.size() - 1):
					var p0: Vector2 = raw_p[i]
					var p1: Vector2 = raw_p[i + 1]
					var mid := (p0 + p1) * 0.5
					var seg_len := p0.distance_to(p1)
					if seg_len < 3.0 or seg_len > 36.0:
						continue
					if _is_point_over_water(mid, water_polys):
						var fwd := (p1 - p0) / seg_len
						var right := Vector2(fwd.y, -fwd.x)
						var base_y := CourseDetailEnhancerGD._sample_height(mid.x, mid.y, height_info, 0.0) + 0.55
						_emit_arched_bridge_segment(st, p0, p1, fwd, right, base_y, 1.38, deck_col, rail_col)
						bridges_built += 1
						tri_count += 24

	# Build granite/timber waterfront retaining bulkheads near clubhouse shoreline edges
	var c_fp := _resolve_primary_clubhouse_fp(scene_root, height_info)
	if not c_fp.is_empty():
		var club_c: Vector2 = c_fp.get("obb_center", c_fp.get("center", Vector2.ZERO))
		for wp in water_polys:
			if wp.size() < 6:
				continue
			for i in range(wp.size()):
				var a := wp[i]
				var b := wp[(i + 1) % wp.size()]
				if a.distance_to(club_c) > 135.0:
					continue
				var seg := b - a
				var sl := seg.length()
				if sl < 1.5 or sl > 25.0:
					continue
				var ya := CourseDetailEnhancerGD._sample_height(a.x, a.y, height_info, 0.0)
				var yb := CourseDetailEnhancerGD._sample_height(b.x, b.y, height_info, 0.0)
				var d := seg / sl
				var side := Vector2(d.y, -d.x) * 0.24
				var wall_col := Color(0.32, 0.31, 0.29) if is_stone_bridge else Color(0.24, 0.17, 0.11)
				var top_col := Color(0.45, 0.43, 0.40) if is_stone_bridge else Color(0.34, 0.24, 0.16)
				_emit_beam_segment(st, a, b, side, minf(ya, yb) - 0.85, maxf(ya, yb) + 0.22, wall_col, top_col)
				tri_count += 8

	if tri_count > 0:
		var mesh := st.commit()
		if mesh != null and mesh.get_surface_count() > 0:
			var mi := MeshInstance3D.new()
			mi.name = "WaterBridgesAndBulkheads"
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.roughness = 0.82
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mi.material_override = mat
			root.add_child(mi)


static func _emit_arched_bridge_segment(
	st: SurfaceTool, p0: Vector2, p1: Vector2, fwd: Vector2, right: Vector2,
	base_y: float, half_w: float, deck_col: Color, rail_col: Color
) -> void:
	var segs := 5
	for s in range(segs):
		var t0 := float(s) / float(segs)
		var t1 := float(s + 1) / float(segs)
		var a2 := p0.lerp(p1, t0)
		var b2 := p0.lerp(p1, t1)
		var arch0 := sin(t0 * PI) * 0.42
		var arch1 := sin(t1 * PI) * 0.42
		var ya := base_y + arch0
		var yb := base_y + arch1
		var rvec := right * half_w
		var al := Vector3(a2.x - rvec.x, ya, a2.y - rvec.y)
		var ar := Vector3(a2.x + rvec.x, ya, a2.y + rvec.y)
		var bl := Vector3(b2.x - rvec.x, yb, b2.y - rvec.y)
		var br := Vector3(b2.x + rvec.x, yb, b2.y + rvec.y)
		_add_col_quad(st, al, ar, br, bl, deck_col, Vector3.UP)
		# Side curbs & top handrails
		for sgn: float in [-1.0, 1.0]:
			var rp_off := right * (half_w * sgn)
			var ra := a2 + rp_off
			var rb := b2 + rp_off
			_emit_beam_segment(st, ra, rb, right * 0.06, ya + 0.82, ya + 0.92, rail_col, rail_col)
			# Vertical post at start of segment
			_emit_beam_segment(st, ra - fwd * 0.05, ra + fwd * 0.05, right * 0.06, ya - 1.4, ya + 0.96, rail_col.darkened(0.15), rail_col)


static func _emit_beam_segment(
	st: SurfaceTool, a2: Vector2, b2: Vector2, side: Vector2,
	y_bot: float, y_top: float, wall_col: Color, top_col: Color
) -> void:
	var a0 := Vector3(a2.x - side.x, y_bot, a2.y - side.y)
	var a1 := Vector3(a2.x + side.x, y_bot, a2.y + side.y)
	var b0 := Vector3(b2.x - side.x, y_bot, b2.y - side.y)
	var b1 := Vector3(b2.x + side.x, y_bot, b2.y + side.y)
	var ta0 := Vector3(a0.x, y_top, a0.z)
	var ta1 := Vector3(a1.x, y_top, a1.z)
	var tb0 := Vector3(b0.x, y_top, b0.z)
	var tb1 := Vector3(b1.x, y_top, b1.z)
	_add_col_quad(st, ta0, ta1, tb1, tb0, top_col, Vector3.UP)
	var sn := Vector3(side.x, 0.0, side.y).normalized()
	_add_col_quad(st, a1, b1, tb1, ta1, wall_col, sn)
	_add_col_quad(st, b0, a0, ta0, tb0, wall_col, -sn)


static func _add_col_quad(st: SurfaceTool, bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3, col: Color, n: Vector3) -> void:
	st.set_color(col); st.set_normal(n); st.add_vertex(bl)
	st.set_color(col); st.set_normal(n); st.add_vertex(tl)
	st.set_color(col); st.set_normal(n); st.add_vertex(tr)
	st.set_color(col); st.set_normal(n); st.add_vertex(bl)
	st.set_color(col); st.set_normal(n); st.add_vertex(tr)
	st.set_color(col); st.set_normal(n); st.add_vertex(br)


# ---------------------------------------------------------------------------
# Runtime Tee Sign Plaque & Numbered Flag Emblem Textures
# ---------------------------------------------------------------------------

static func _spawn_tee_sign_node(course_title: String, hole_num: String, par: int, yards: int, hpath: Array, biome_id: String) -> Node3D:
	var post := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/tee_sign_post.glb")
	if post == null:
		return null
	post.name = "TeeSign_Hole_%s" % hole_num
	var plaque_tex := _get_or_create_tee_sign_texture(course_title, hole_num, par, yards, hpath)
	var plaque := MeshInstance3D.new()
	plaque.name = "PlaqueFace"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.46, 0.34)
	plaque.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = plaque_tex
	mat.roughness = 0.28
	mat.metallic = 0.12
	plaque.material_override = mat
	plaque.position = Vector3(0.0, 1.08, 0.048)
	plaque.rotation_degrees = Vector3(-28.0, 0.0, 0.0)
	post.add_child(plaque)
	return post


static func _get_or_create_tee_sign_texture(course_title: String, hole_num: String, par: int, yards: int, hpath: Array) -> ImageTexture:
	var key := "%s_%s_%d_%d" % [course_title.left(12), hole_num, par, yards]
	if _sign_texture_cache.has(key):
		return _sign_texture_cache[key] as ImageTexture

	var w := 256
	var h := 192
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.08, 0.15, 0.10, 1.0))
	# Gold outer plaque border
	for y in range(h):
		for x in range(w):
			if x < 6 or x >= w - 6 or y < 6 or y >= h - 6:
				img.set_pixel(x, y, Color(0.78, 0.64, 0.26, 1.0))
			elif y > 50 and y < 54:
				img.set_pixel(x, y, Color(0.72, 0.60, 0.24, 1.0))

	# Draw stylized mini fairway line & green circle in lower right quadrant
	var gp_x := 195
	var gp_y := 86
	for y in range(62, 174):
		for x in range(132, 240):
			var d_green := Vector2(x - gp_x, y - gp_y).length()
			var d_tee := Vector2(x - 165, y - 160).length()
			if d_green < 14.0:
				img.set_pixel(x, y, Color(0.28, 0.68, 0.30, 1.0))
			elif d_tee < 6.0:
				img.set_pixel(x, y, Color(0.92, 0.90, 0.80, 1.0))

	# Stamp clean crisp hole numeral blocks on left side (readable up close)
	_stamp_text_bitmap(img, "HOLE " + hole_num, 18, 16, 3, Color(0.96, 0.86, 0.52, 1.0))
	_stamp_text_bitmap(img, "PAR %d  %d YDS" % [par, yards], 18, 66, 2, Color(0.94, 0.94, 0.92, 1.0))
	_stamp_text_bitmap(img, course_title.to_upper().left(16), 18, 146, 1, Color(0.74, 0.80, 0.72, 1.0))

	var tex := ImageTexture.create_from_image(img)
	_sign_texture_cache[key] = tex
	return tex


static func sync_pin_flag_emblem(pin_or_flag: Node, label: String, enabled: bool) -> void:
	if pin_or_flag == null or not is_instance_valid(pin_or_flag):
		return
	var mi := pin_or_flag as MeshInstance3D
	if mi == null or not (mi.has_meta("is_golf_flag") or (mi.get_script() != null and str(mi.get_script().resource_path).ends_with("golf_flag.gd"))):
		mi = pin_or_flag.get_node_or_null("Flag") as MeshInstance3D
	if mi == null or not (mi.material_override is ShaderMaterial):
		return
	var clean_lbl := str(label).strip_edges()
	if clean_lbl.is_empty():
		clean_lbl = "1"
	mi.set_meta("hole_number", clean_lbl)
	var sm := mi.material_override as ShaderMaterial
	if enabled:
		sm.set_shader_parameter("emblem_texture", _get_or_create_flag_emblem(clean_lbl))
		sm.set_shader_parameter("use_emblem", true)
	else:
		sm.set_shader_parameter("use_emblem", false)


static func _resolve_scene_active_hole_label(scene_root: Node, fallback_idx: int) -> String:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var mp = (ml as SceneTree).root.get_node_or_null("MultiplayerManager")
		if mp != null and mp.get("players") != null and not (mp.get("players") as Array).is_empty():
			var h_idx := int(mp.get("current_hole_index"))
			var h_ids = mp.get("hole_ids")
			if h_ids is Array and h_idx >= 0 and h_idx < (h_ids as Array).size():
				var hid := str((h_ids as Array)[h_idx])
				if hid.to_int() > 0:
					return str(hid.to_int())
			return str(maxi(1, h_idx + 1))
	if scene_root != null:
		if "current_hole_id" in scene_root:
			var chid := str(scene_root.get("current_hole_id"))
			if chid.to_int() > 0:
				return str(chid.to_int())
		if "current_hole_name" in scene_root:
			var chname := str(scene_root.get("current_hole_name"))
			if chname.to_int() > 0:
				return str(chname.to_int())
		if "current_practice_hole_index" in scene_root:
			var pidx := int(scene_root.get("current_practice_hole_index"))
			if pidx >= 0:
				return str(pidx + 1)
	return str(maxi(1, fallback_idx))


static func _set_ultra_flag_emblems(scene_root: Node, enabled: bool) -> void:
	var flag_idx := 0
	for child in scene_root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		if not (mi.has_meta("is_golf_flag") or (mi.get_script() != null and str(mi.get_script().resource_path).ends_with("golf_flag.gd"))):
			continue
		flag_idx += 1
		var label := ""
		if mi.has_meta("hole_number"):
			label = str(mi.get_meta("hole_number")).strip_edges()
		elif mi.get_parent() != null and str(mi.get_parent().name) == "FlagPin":
			label = _resolve_scene_active_hole_label(scene_root, flag_idx)
		else:
			label = str(flag_idx)
		sync_pin_flag_emblem(mi, label, enabled)


static func _get_or_create_flag_emblem(label: String) -> ImageTexture:
	if _flag_emblem_cache.has(label):
		return _flag_emblem_cache[label] as ImageTexture

	var res_path := "res://UltraAssets/props/flag_emblems/flag_num_%s.png" % label
	if ResourceLoader.exists(res_path):
		var loaded := load(res_path) as Texture2D
		if loaded is ImageTexture:
			_flag_emblem_cache[label] = loaded
			return loaded as ImageTexture
		elif loaded != null:
			var lim := loaded.get_image()
			if lim != null and not lim.is_empty():
				var itex := ImageTexture.create_from_image(lim)
				_flag_emblem_cache[label] = itex
				return itex
	var global_p := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(global_p):
		var disk_img := Image.load_from_file(global_p)
		if disk_img != null and not disk_img.is_empty():
			var dtex := ImageTexture.create_from_image(disk_img)
			_flag_emblem_cache[label] = dtex
			return dtex

	var img := Image.create(256, 192, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	# Fallback crisp embroidered circular badge + high-res stamped numeral
	var cx := 143.0
	var cy := 96.0
	var rad := 56.0
	for y in range(192):
		for x in range(256):
			var d := Vector2(float(x) - cx, float(y) - cy).length()
			if d <= rad + 3.0 and d >= rad - 3.0:
				img.set_pixel(x, y, Color(0.92, 0.83, 0.57, 0.94))
			elif d < rad - 3.0:
				img.set_pixel(x, y, Color(0.09, 0.11, 0.14, 0.68))
	var scale := 10 if label.length() <= 1 else (8 if label.length() <= 2 else 6)
	var tw := label.length() * 6 * scale
	var ox := clampi(int(cx - tw * 0.5), 24, 232)
	var oy := int(cy - (7 * scale) * 0.5)
	_stamp_text_bitmap(img, label, ox + 2, oy + 2, scale, Color(0.05, 0.05, 0.07, 0.72))
	_stamp_text_bitmap(img, label, ox, oy, scale, Color(0.99, 0.98, 0.94, 0.98))
	var tex := ImageTexture.create_from_image(img)
	_flag_emblem_cache[label] = tex
	return tex


# Minimal crisp 5x7 ASCII glyph bitmap stamper for zero-dependency procedural signage
const _GLYPHS := {
	"0": [0x3E, 0x51, 0x49, 0x45, 0x3E], "1": [0x00, 0x42, 0x7F, 0x40, 0x00],
	"2": [0x42, 0x61, 0x51, 0x49, 0x46], "3": [0x21, 0x41, 0x45, 0x4B, 0x31],
	"4": [0x18, 0x14, 0x12, 0x7F, 0x10], "5": [0x27, 0x45, 0x45, 0x45, 0x39],
	"6": [0x3C, 0x4A, 0x49, 0x49, 0x30], "7": [0x01, 0x71, 0x09, 0x05, 0x03],
	"8": [0x36, 0x49, 0x49, 0x49, 0x36], "9": [0x06, 0x49, 0x49, 0x29, 0x1E],
	"A": [0x7E, 0x11, 0x11, 0x11, 0x7E], "B": [0x7F, 0x49, 0x49, 0x49, 0x36],
	"C": [0x3E, 0x41, 0x41, 0x41, 0x22], "D": [0x7F, 0x41, 0x41, 0x22, 0x1C],
	"E": [0x7F, 0x49, 0x49, 0x49, 0x41], "F": [0x7F, 0x09, 0x09, 0x09, 0x01],
	"G": [0x3E, 0x41, 0x49, 0x49, 0x7A], "H": [0x7F, 0x08, 0x08, 0x08, 0x7F],
	"I": [0x00, 0x41, 0x7F, 0x41, 0x00], "J": [0x20, 0x40, 0x41, 0x3F, 0x01],
	"K": [0x7F, 0x08, 0x14, 0x22, 0x41], "L": [0x7F, 0x40, 0x40, 0x40, 0x40],
	"M": [0x7F, 0x02, 0x0C, 0x02, 0x7F], "N": [0x7F, 0x04, 0x08, 0x10, 0x7F],
	"O": [0x3E, 0x41, 0x41, 0x41, 0x3E], "P": [0x7F, 0x09, 0x09, 0x09, 0x06],
	"Q": [0x3E, 0x41, 0x51, 0x21, 0x5E], "R": [0x7F, 0x09, 0x19, 0x29, 0x46],
	"S": [0x46, 0x49, 0x49, 0x49, 0x31], "T": [0x01, 0x01, 0x7F, 0x01, 0x01],
	"U": [0x3F, 0x40, 0x40, 0x40, 0x3F], "V": [0x1F, 0x20, 0x40, 0x20, 0x1F],
	"W": [0x3F, 0x40, 0x38, 0x40, 0x3F], "X": [0x63, 0x14, 0x08, 0x14, 0x63],
	"Y": [0x07, 0x08, 0x70, 0x08, 0x07], "Z": [0x61, 0x51, 0x49, 0x45, 0x43],
	"-": [0x08, 0x08, 0x08, 0x08, 0x08], ".": [0x00, 0x60, 0x60, 0x00, 0x00],
	"'": [0x00, 0x05, 0x03, 0x00, 0x00], " ": [0x00, 0x00, 0x00, 0x00, 0x00],
}


static func _stamp_text_bitmap(img: Image, text: String, ox: int, oy: int, px_scale: int, col: Color) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	var cur_x := ox
	for ch_idx in range(text.length()):
		var ch := text[ch_idx].to_upper()
		var cols: Array = _GLYPHS.get(ch, _GLYPHS[" "])
		for gx in range(5):
			var mask := int(cols[gx])
			for gy in range(7):
				if (mask & (1 << gy)) != 0:
					for sy in range(px_scale):
						for sx in range(px_scale):
							var px := cur_x + gx * px_scale + sx
							var py := oy + gy * px_scale + sy
							if px >= 0 and px < iw and py >= 0 and py < ih:
								img.set_pixel(px, py, col)
		cur_x += 6 * px_scale


# ---------------------------------------------------------------------------
# Data loading & spatial utility helpers
# ---------------------------------------------------------------------------

static func _select_biome_tee_marker_glb(biome_id: String) -> String:
	match biome_id:
		BiomeClassifierGD.COASTAL_LINKS, BiomeClassifierGD.DESERT_CANYON:
			return "res://UltraAssets/props/tee_marker_stone.glb"
		BiomeClassifierGD.SOUTHEAST_SUBTROPICAL:
			return "res://UltraAssets/props/tee_marker_bronze.glb"
		_:
			return "res://UltraAssets/props/tee_marker_wood.glb"


static func _push_bucket_xform(buckets: Dictionary, glb_path: String, xform: Transform3D) -> void:
	if not buckets.has(glb_path):
		buckets[glb_path] = []
	(buckets[glb_path] as Array).append(xform)


static func _make_xform(pos2: Vector2, fwd2: Vector2, y: float, scale_v: Vector3) -> Transform3D:
	var f := fwd2.normalized()
	if f.length_squared() < 0.001:
		f = Vector2(0.0, 1.0)
	var r := Vector2(f.y, -f.x)
	var b := Basis(
		Vector3(r.x * scale_v.x, 0.0, r.y * scale_v.x),
		Vector3(0.0, scale_v.y, 0.0),
		Vector3(f.x * scale_v.z, 0.0, f.y * scale_v.z)
	)
	return Transform3D(b, Vector3(pos2.x, y, pos2.y))


static func _create_prop_multimesh(glb_path: String, xforms: Array) -> MultiMeshInstance3D:
	var mesh := UltraPackManagerGD.load_glb_mesh(glb_path)
	if mesh == null:
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i] as Transform3D)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "PropMM_" + glb_path.get_file().get_basename()
	mmi.multimesh = mm
	mmi.visibility_range_end = 260.0
	mmi.visibility_range_end_margin = 30.0
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mmi


static func _load_course_holes_info(scene_root: Node) -> Dictionary:
	var cdir := BiomeClassifierGD.resolve_course_dir(scene_root)
	if not cdir.is_empty():
		var jpath := cdir.path_join("course.json")
		if FileAccess.file_exists(jpath):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(jpath))
			if parsed is Dictionary and parsed.has("Hole Info") and parsed["Hole Info"] is Dictionary:
				return parsed["Hole Info"] as Dictionary

	# Fallback using MultiplayerManager if loaded dynamically
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var mm := (ml as SceneTree).root.get_node_or_null("MultiplayerManager")
		if mm != null and mm.get("hole_info") is Dictionary:
			return mm.get("hole_info") as Dictionary
	return {}


static func _resolve_course_title(scene_root: Node) -> String:
	var cdir := BiomeClassifierGD.resolve_course_dir(scene_root)
	if not cdir.is_empty():
		var jpath := cdir.path_join("course.json")
		if FileAccess.file_exists(jpath):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(jpath))
			if parsed is Dictionary and parsed.has("Title"):
				return str(parsed["Title"])
	return str(scene_root.name)


static func _pick_primary_tee_point(tboxes: Dictionary, hpath: Array) -> Vector2:
	for k in ["Black", "Gold", "Championship", "Blue", "White", "Red"]:
		if tboxes.has(k) and tboxes[k] is Array and (tboxes[k] as Array).size() >= 2:
			return Vector2(float(tboxes[k][0]), float(tboxes[k][1]))
	for k in tboxes.keys():
		if tboxes[k] is Array and (tboxes[k] as Array).size() >= 2:
			return Vector2(float(tboxes[k][0]), float(tboxes[k][1]))
	if not hpath.is_empty() and hpath[0] is Array and (hpath[0] as Array).size() >= 2:
		return Vector2(float(hpath[0][0]), float(hpath[0][1]))
	return Vector2.ZERO


static func _resolve_primary_clubhouse_fp(scene_root: Node, height_info: Dictionary) -> Dictionary:
	if scene_root.has_meta("clubhouse_footprints"):
		var raw = scene_root.get_meta("clubhouse_footprints")
		if raw is Array and not raw.is_empty() and raw[0] is Dictionary:
			return raw[0] as Dictionary
	for node in scene_root.find_children("*clubhouse*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null and mi.mesh != null:
			var a := mi.mesh.get_aabb()
			var p := mi.global_position
			var c := Vector2(p.x + a.position.x + a.size.x * 0.5, p.z + a.position.z + a.size.z * 0.5)
			return {
				"center": c,
				"obb_center": c,
				"axis_u": Vector2(1.0, 0.0),
				"axis_v": Vector2(0.0, 1.0),
				"half_u": maxf(8.0, a.size.x * 0.5),
				"half_v": maxf(6.0, a.size.z * 0.5),
				"base_y": CourseDetailEnhancerGD._sample_height(c.x, c.y, height_info, p.y),
			}
	return {}


static func _is_point_over_water(p: Vector2, water_polys: Array[PackedVector2Array]) -> bool:
	for wp in water_polys:
		if wp.size() >= 3 and Geometry2D.is_point_in_polygon(p, wp):
			return true
	return false


static func _is_point_in_bunkers(p: Vector2, bunker_polys: Array[PackedVector2Array]) -> bool:
	for bp in bunker_polys:
		if bp.size() >= 3 and Geometry2D.is_point_in_polygon(p, bp):
			return true
	return false


static func _is_fairway_splat(p: Vector2, terrain: MeshInstance3D, splat_data: Dictionary) -> bool:
	if splat_data.is_empty():
		return false
	var img: Image = splat_data.get("img", null)
	if img == null:
		return false
	var min_x := float(splat_data.get("min_x", 0.0))
	var max_x := float(splat_data.get("max_x", 1.0))
	var min_z := float(splat_data.get("min_z", 0.0))
	var max_z := float(splat_data.get("max_z", 1.0))
	var u := clampf((p.x - min_x) / maxf(1.0, max_x - min_x), 0.0, 1.0)
	var v := clampf((p.y - min_z) / maxf(1.0, max_z - min_z), 0.0, 1.0)
	var px := mini(img.get_width() - 1, maxi(0, int(u * float(img.get_width() - 1))))
	var py := mini(img.get_height() - 1, maxi(0, int(v * float(img.get_height() - 1))))
	var col := img.get_pixel(px, py)
	# Splat channels: R=fairway, G=green, B=tee/semi-rough, A=rough/sand
	return col.r > 0.45 and col.g < 0.35


static func _find_course_terrain(scene_root: Node) -> MeshInstance3D:
	for nm in ["UnifiedTerrain", "RoughGround", "Terrain", "TerrainMesh"]:
		var m := scene_root.find_child(nm, true, false) as MeshInstance3D
		if m != null:
			return m
	return null
