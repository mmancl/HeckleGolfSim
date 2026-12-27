extends RefCounted
class_name TreeClearanceValidator

## Phase 3 Change 3.4:
##   1. Runtime / Regression Mandatory Playable-Surface Zero-Tree Clearance Validator
##      (tees +6.0m, 12-degree forward launch sightline 0-35m, greens +4.0m, fairways/bunkers/
##      water/cart paths +2.0m) that works on BOTH newly built and already-saved courses.
##   2. Persistent Per-Course Quick Tree-Removal Override store (inspired by ShotForge &
##      Muni Golf's praised builder workflow), allowing players in Free Camera to click and
##      hide/prune any stray tree cleanly without touching course.scn.

const TEE_BUFFER_M := 6.0
const TEE_SIGHTLINE_RANGE_M := 35.0
const TEE_SIGHTLINE_TOTAL_DEG := 12.0
const GREEN_BUFFER_M := 4.0
const FAIRWAY_BUFFER_M := 2.0
const BUNKER_BUFFER_M := 2.0
const WATER_BUFFER_M := 2.0
const CART_PATH_BUFFER_M := 2.0

const OVERRIDES_FILENAME := "tree_overrides.json"
const OVERRIDES_DIR := "user://tree_overrides"

const BiomeClassifierScript := preload("res://HighFidelity/Foliage/biome_classifier.gd")


static func _pt_in_poly(pt: Vector2, poly: PackedVector2Array) -> bool:
	var n := poly.size()
	if n < 3:
		return false
	var inside := false
	var j := n - 1
	for i in range(n):
		var pi := poly[i]
		var pj := poly[j]
		if ((pi.y > pt.y) != (pj.y > pt.y)) and (pt.x < (pj.x - pi.x) * (pt.y - pi.y) / (pj.y - pi.y + 1e-9) + pi.x):
			inside = not inside
		j = i
	return inside


static func _dist_to_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 1e-8:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _dist_to_poly(pt: Vector2, poly: PackedVector2Array) -> float:
	var n := poly.size()
	var best := INF
	for i in range(n):
		var d := _dist_to_seg(pt, poly[i], poly[(i + 1) % n])
		if d < best:
			best = d
	return best


static func _is_inside_or_near(pt: Vector2, poly: PackedVector2Array, buf_m: float) -> bool:
	if poly.size() < 3:
		return false
	if _pt_in_poly(pt, poly):
		return true
	return buf_m > 0.0 and _dist_to_poly(pt, poly) < buf_m


static func _to_poly2(raw: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if raw is Array:
		for p in raw:
			if p is Array and p.size() >= 2:
				out.append(Vector2(float(p[0]), float(p[1])))
	return out


static func _poly_bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var min_x := poly[0].x
	var max_x := poly[0].x
	var min_y := poly[0].y
	var max_y := poly[0].y
	for p in poly:
		if p.x < min_x: min_x = p.x
		if p.x > max_x: max_x = p.x
		if p.y < min_y: min_y = p.y
		if p.y > max_y: max_y = p.y
	return Rect2(min_x, min_y, max_x - min_x, max_y - min_y)


static func _collect_mesh_surface_polys(scene_root: Node, prefixes: Array) -> Array[PackedVector2Array]:
	var polys: Array[PackedVector2Array] = []
	for child in scene_root.get_children():
		var lname := child.name.to_lower()
		var matched := false
		for pref in prefixes:
			if lname.begins_with(pref):
				matched = true
				break
		if not matched:
			continue
		var mi := child as MeshInstance3D
		if mi == null:
			mi = child.find_child("*", true, false) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var aabb := mi.mesh.get_aabb()
		var xf := mi.global_transform if mi.is_inside_tree() else mi.transform
		var c0 := xf * Vector3(aabb.position.x, 0.0, aabb.position.z)
		var c1 := xf * Vector3(aabb.end.x, 0.0, aabb.position.z)
		var c2 := xf * Vector3(aabb.end.x, 0.0, aabb.end.z)
		var c3 := xf * Vector3(aabb.position.x, 0.0, aabb.end.z)
		# Extract convex hull of 2D XZ mesh vertices for tight playable-surface accuracy
		var pts2 := PackedVector2Array()
		if mi.mesh.get_surface_count() > 0:
			var arr := mi.mesh.surface_get_arrays(0)
			if arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var step := maxi(1, verts.size() / 96)
				for i in range(0, verts.size(), step):
					var wv := xf * verts[i]
					pts2.append(Vector2(wv.x, wv.z))
		if pts2.size() >= 3:
			var hull := Geometry2D.convex_hull(pts2)
			if hull.size() >= 4:
				hull.resize(hull.size() - 1)
			if hull.size() >= 3:
				polys.append(hull)
				continue
		polys.append(PackedVector2Array([Vector2(c0.x, c0.z), Vector2(c1.x, c1.z), Vector2(c2.x, c2.z), Vector2(c3.x, c3.z)]))
	return polys


static func build_clearance_context(scene_root: Node, course_json_override: Dictionary = {}) -> Dictionary:
	var ctx := {
		"tees": [],
		"tee_rects": [],
		"tee_points": [],
		"sightlines": [],
		"greens": [],
		"green_rects": [],
		"fairways": [],
		"fairway_rects": [],
		"bunkers": [],
		"bunker_rects": [],
		"water": [],
		"water_rects": [],
		"cart_paths": [],
		"cart_rects": [],
	}

	var parsed: Dictionary = course_json_override
	if parsed.is_empty() and scene_root != null:
		var cdir := BiomeClassifierScript.resolve_course_dir(scene_root)
		if not cdir.is_empty():
			var jp := cdir.path_join("course.json")
			if FileAccess.file_exists(jp):
				var p = JSON.parse_string(FileAccess.get_file_as_string(jp))
				if p is Dictionary:
					parsed = p

	var cinfo: Dictionary = parsed.get("Course Info", {}) if parsed.get("Course Info") is Dictionary else {}
	var hinfo: Dictionary = parsed.get("Hole Info", {}) if parsed.get("Hole Info") is Dictionary else {}

	var cos_half := cos(deg_to_rad(TEE_SIGHTLINE_TOTAL_DEG * 0.5))

	for hkey in hinfo.keys():
		var h = hinfo[hkey]
		if not (h is Dictionary):
			continue
		var path_pts: Array[Vector2] = []
		var raw_path = h.get("Hole Path", h.get("HolePath", []))
		if raw_path is Array:
			for pp in raw_path:
				if pp is Array and pp.size() >= 2:
					path_pts.append(Vector2(float(pp[0]), float(pp[1])))
		var target_pt := path_pts[1] if path_pts.size() >= 2 else (path_pts[0] if not path_pts.is_empty() else Vector2.ZERO)
		var raw_hl = h.get("Hole Location", h.get("HoleLocation", []))
		if path_pts.size() < 2 and raw_hl is Array and raw_hl.size() >= 2:
			target_pt = Vector2(float(raw_hl[0]), float(raw_hl[1]))

		var tees = h.get("Tee Boxes", h.get("TeeBoxes", {}))
		if tees is Dictionary:
			for tk in tees.keys():
				var tv = tees[tk]
				if tv is Array and tv.size() >= 2:
					var tp := Vector2(float(tv[0]), float(tv[1]))
					ctx["tee_points"].append(tp)
					if target_pt != Vector2.ZERO and tp.distance_to(target_pt) > 5.0:
						var dir := (target_pt - tp).normalized()
						ctx["sightlines"].append({
							"origin": tp,
							"dir": dir,
							"range": TEE_SIGHTLINE_RANGE_M,
							"cos_half": cos_half,
						})

	var raw_cp = cinfo.get("Cart Paths", [])
	if raw_cp is Array:
		for cp in raw_cp:
			var p2 := _to_poly2(cp)
			if p2.size() >= 2:
				ctx["cart_paths"].append(p2)
				ctx["cart_rects"].append(_poly_bounds(p2).grow(CART_PATH_BUFFER_M + 1.0))

	if scene_root != null:
		for k_cfg in [
			["tees", "tee_rects", ["teebox", "tee_"], TEE_BUFFER_M],
			["greens", "green_rects", ["green_"], GREEN_BUFFER_M],
			["fairways", "fairway_rects", ["fairway_"], FAIRWAY_BUFFER_M],
			["bunkers", "bunker_rects", ["bunker_"], BUNKER_BUFFER_M],
			["water", "water_rects", ["water_"], WATER_BUFFER_M],
		]:
			var polys := _collect_mesh_surface_polys(scene_root, k_cfg[2])
			for poly in polys:
				ctx[k_cfg[0]].append(poly)
				ctx[k_cfg[1]].append(_poly_bounds(poly).grow(float(k_cfg[3]) + 1.0))

		# Also read explicit polygon arrays stored in course_root metadata (e.g., synthetic tests)
		if scene_root.has_meta("cart_path_polylines"):
			var mpl = scene_root.get_meta("cart_path_polylines")
			if mpl is Array and ctx["cart_paths"].is_empty():
				for pl in mpl:
					if pl is PackedVector2Array and pl.size() >= 2:
						ctx["cart_paths"].append(pl)
						ctx["cart_rects"].append(_poly_bounds(pl).grow(CART_PATH_BUFFER_M + 1.0))

	return ctx


static func check_violation(pt: Vector2, ctx: Dictionary) -> String:
	var tee_polys: Array = ctx.get("tees", [])
	var tee_rects: Array = ctx.get("tee_rects", [])
	for i in range(tee_polys.size()):
		if (tee_rects[i] as Rect2).has_point(pt) and _is_inside_or_near(pt, tee_polys[i], TEE_BUFFER_M):
			return "tee_box"

	var tee_pts: Array = ctx.get("tee_points", [])
	var tee_buf_sq := TEE_BUFFER_M * TEE_BUFFER_M
	for tp in tee_pts:
		if pt.distance_squared_to(tp) < tee_buf_sq:
			return "tee_point"

	var sightlines: Array = ctx.get("sightlines", [])
	for cone in sightlines:
		var orig: Vector2 = cone["origin"]
		var dir: Vector2 = cone["dir"]
		var rng: float = float(cone["range"])
		var rel := pt - orig
		var d2 := rel.length_squared()
		if d2 < 0.0001:
			return "tee_sightline"
		if d2 <= rng * rng:
			var dist := sqrt(d2)
			if rel.dot(dir) / dist >= float(cone["cos_half"]):
				return "tee_sightline"
			var proj := rel.dot(dir)
			if proj >= 0.0 and proj <= 12.0 and pt.distance_squared_to(orig + dir * proj) <= 6.25:
				return "tee_sightline"

	var checks := [
		["greens", "green_rects", GREEN_BUFFER_M, "green"],
		["fairways", "fairway_rects", FAIRWAY_BUFFER_M, "fairway"],
		["bunkers", "bunker_rects", BUNKER_BUFFER_M, "bunker"],
		["water", "water_rects", WATER_BUFFER_M, "water"],
	]
	for ck in checks:
		var polys: Array = ctx.get(ck[0], [])
		var rects: Array = ctx.get(ck[1], [])
		var buf: float = float(ck[2])
		for i in range(polys.size()):
			if (rects[i] as Rect2).has_point(pt) and _is_inside_or_near(pt, polys[i], buf):
				return str(ck[3])

	var cps: Array = ctx.get("cart_paths", [])
	var cprects: Array = ctx.get("cart_rects", [])
	for i in range(cps.size()):
		if not (cprects[i] as Rect2).has_point(pt):
			continue
		var cp: PackedVector2Array = cps[i]
		for si in range(cp.size() - 1):
			if _dist_to_seg(pt, cp[si], cp[si + 1]) < CART_PATH_BUFFER_M:
				return "cart_path"

	return ""


static func audit_and_prune_scene_trees(scene_root: Node, do_prune: bool = true) -> Dictionary:
	var report := {
		"total_trees": 0,
		"violations_found": 0,
		"pruned": 0,
		"by_reason": {},
	}
	if scene_root == null:
		return report
	var ctx := build_clearance_context(scene_root)
	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_container == null:
		return report

	for child in mm_container.get_children():
		if not (child is MultiMeshInstance3D):
			continue
		var mmi := child as MultiMeshInstance3D
		if not mmi.name.to_lower().begins_with("treechunk") or mmi.multimesh == null:
			continue
		var mm := mmi.multimesh
		for i in range(mm.instance_count):
			var xf := mm.get_instance_transform(i)
			if xf.basis.x.length_squared() < 1e-6:
				continue
			report["total_trees"] = int(report["total_trees"]) + 1
			var pt := Vector2(xf.origin.x, xf.origin.z)
			var reason := check_violation(pt, ctx)
			if not reason.is_empty():
				report["violations_found"] = int(report["violations_found"]) + 1
				var by_r: Dictionary = report["by_reason"]
				by_r[reason] = int(by_r.get(reason, 0)) + 1
				if do_prune:
					_hide_tree_instance_and_colliders(mm_container, mm, i, xf.origin)
					report["pruned"] = int(report["pruned"]) + 1
	return report


static func _hide_tree_instance_and_colliders(mm_container: Node, mm: MultiMesh, idx: int, world_pos: Vector3) -> void:
	# Zero-scale hides the instance immediately across LOD0-3 and impostors with zero buffer re-alloc
	var hidden := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(world_pos.x, -9999.0, world_pos.z))
	mm.set_instance_transform(idx, hidden)
	if mm_container == null:
		return
	var r2 := 2.2 * 2.2
	for col_container_name in ["StaticTreeTrunksBody", "CanopyCollisionArea", "TreeTrunksBody", "FoliageCanopyArea"]:
		var body := mm_container.get_node_or_null(col_container_name)
		if body == null:
			continue
		for cs in body.get_children():
			if cs is CollisionShape3D:
				var c3 := cs as CollisionShape3D
				var dx := c3.position.x - world_pos.x
				var dz := c3.position.z - world_pos.z
				if dx * dx + dz * dz <= r2:
					c3.disabled = true


# ============================================================================
# Quick Tree-Removal Override Persistence (per course slug)
# ============================================================================

static func get_course_slug(scene_root: Node) -> String:
	if scene_root == null:
		return "unknown_course"
	var cdir := BiomeClassifierScript.resolve_course_dir(scene_root)
	if not cdir.is_empty():
		var leaf := cdir.get_file()
		if not leaf.is_empty() and leaf != "Courses":
			return leaf.validate_filename().to_lower()
	return str(scene_root.name).validate_filename().to_lower()


static func get_overrides_path(course_slug: String) -> String:
	var safe := course_slug.validate_filename().to_lower()
	if safe.is_empty():
		safe = "unknown_course"
	return OVERRIDES_DIR.path_join(safe + ".json")


static func load_overrides(course_slug: String) -> Array:
	var path := get_overrides_path(course_slug)
	if not FileAccess.file_exists(path):
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary and parsed.get("removed_trees") is Array:
		return parsed["removed_trees"] as Array
	return []


static func save_overrides(course_slug: String, entries: Array) -> Error:
	var abs_dir := ProjectSettings.globalize_path(OVERRIDES_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
	var path := get_overrides_path(course_slug)
	var payload := {
		"course_slug": course_slug,
		"version": 1,
		"removed_trees": entries,
	}
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa == null:
		return FileAccess.get_open_error()
	fa.store_string(JSON.stringify(payload, "\t"))
	fa.close()
	return OK


static func prune_nearest_tree(scene_root: Node, target_pos: Vector3, max_radius_m: float = 10.0) -> Dictionary:
	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer") if scene_root != null else null
	if mm_container == null:
		return {"ok": false}
	var best_mmi: MultiMeshInstance3D = null
	var best_idx := -1
	var best_pos := Vector3.ZERO
	var best_d2 := max_radius_m * max_radius_m

	for child in mm_container.get_children():
		if not (child is MultiMeshInstance3D):
			continue
		var mmi := child as MultiMeshInstance3D
		if not mmi.name.to_lower().begins_with("treechunk") or mmi.multimesh == null:
			continue
		var mm := mmi.multimesh
		for i in range(mm.instance_count):
			var xf := mm.get_instance_transform(i)
			if xf.basis.x.length_squared() < 1e-6:
				continue
			var dx := xf.origin.x - target_pos.x
			var dz := xf.origin.z - target_pos.z
			var d2 := dx * dx + dz * dz
			if d2 < best_d2:
				best_d2 = d2
				best_mmi = mmi
				best_idx = i
				best_pos = xf.origin

	if best_mmi == null or best_idx < 0:
		return {"ok": false}

	var saved_xf := best_mmi.multimesh.get_instance_transform(best_idx)
	_hide_tree_instance_and_colliders(mm_container, best_mmi.multimesh, best_idx, best_pos)
	var slug := get_course_slug(scene_root)
	var entries := load_overrides(slug)
	var rec := {"x": best_pos.x, "y": best_pos.y, "z": best_pos.z, "radius": 2.5}
	entries.append(rec)
	save_overrides(slug, entries)
	return {"ok": true, "mmi": best_mmi, "idx": best_idx, "orig_xf": saved_xf, "pos": best_pos, "slug": slug}


static func apply_saved_overrides(scene_root: Node) -> int:
	if scene_root == null:
		return 0
	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_container == null:
		return 0
	var slug := get_course_slug(scene_root)
	var entries := load_overrides(slug)
	if entries.is_empty():
		return 0

	var hidden_count := 0
	for child in mm_container.get_children():
		if not (child is MultiMeshInstance3D):
			continue
		var mmi := child as MultiMeshInstance3D
		if not mmi.name.to_lower().begins_with("treechunk") or mmi.multimesh == null:
			continue
		var mm := mmi.multimesh
		for i in range(mm.instance_count):
			var xf := mm.get_instance_transform(i)
			if xf.basis.x.length_squared() < 1e-6:
				continue
			for rec in entries:
				if not (rec is Dictionary):
					continue
				var rx := float(rec.get("x", 0.0))
				var rz := float(rec.get("z", 0.0))
				var rad := float(rec.get("radius", 2.5))
				var dx := xf.origin.x - rx
				var dz := xf.origin.z - rz
				if dx * dx + dz * dz <= rad * rad:
					_hide_tree_instance_and_colliders(mm_container, mm, i, xf.origin)
					hidden_count += 1
					break
	return hidden_count


static func undo_last_override(scene_root: Node, undo_record: Dictionary) -> bool:
	if undo_record.is_empty() or not bool(undo_record.get("ok", false)):
		return false
	var mmi: MultiMeshInstance3D = undo_record.get("mmi", null)
	var idx: int = int(undo_record.get("idx", -1))
	var orig_xf: Transform3D = undo_record.get("orig_xf", Transform3D.IDENTITY)
	var slug: String = str(undo_record.get("slug", get_course_slug(scene_root)))
	if mmi != null and is_instance_valid(mmi) and mmi.multimesh != null and idx >= 0 and idx < mmi.multimesh.instance_count:
		mmi.multimesh.set_instance_transform(idx, orig_xf)
	var entries := load_overrides(slug)
	if not entries.is_empty():
		entries.pop_back()
		save_overrides(slug, entries)
	return true


static func clear_overrides(course_slug: String) -> void:
	var path := get_overrides_path(course_slug)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
