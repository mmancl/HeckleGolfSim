class_name UltraPracticeEnhancer
extends RefCounted

## Phase 6 Change 6.4: Ultra Photoreal Enhancement for Practice & Minigames
##   Supports: PuttingPractice, Chipping, ClosestToPin, LoftControl, ShapePractice, TrainingArena
##   - Replaces 2D MountainBackdrop with 3D mountain ridges + volumetric sky/GI/ReflectionProbe
##   - Synthesizes accurate practice sdf_agronomy_a / sdf_agronomy_b exclusion masks so
##     GPUComputeTurf never pokes blades into putting greens, target greens, mats, bunkers, or ponds
##   - Upgrades Chipping WaterPlane to planar-reflective water_ultra.gdshader
##   - Stages biome-appropriate peripheral storytelling props (putting clock, benches, rakes)

const NODE_NAME := "UltraPracticeEnhancer"

const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")
const BiomeClassifierGD = preload("res://HighFidelity/Foliage/biome_classifier.gd")


static func apply(scene_root: Node, enabled: bool) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return

	if not enabled:
		var existing := scene_root.get_node_or_null(NODE_NAME) as Node3D
		if existing != null:
			existing.visible = false
		_set_legacy_backdrop_visible(scene_root, true)
		_restore_practice_water(scene_root)
		scene_root.remove_meta("ultra_practice_sdf_a")
		scene_root.remove_meta("ultra_practice_sdf_b")
		return

	ensure_practice_enhancement(scene_root)
	var node := scene_root.get_node_or_null(NODE_NAME) as Node3D
	if node != null:
		node.visible = true
	_set_legacy_backdrop_visible(scene_root, false)


static func ensure_practice_enhancement(scene_root: Node) -> Node3D:
	var existing := scene_root.get_node_or_null(NODE_NAME) as Node3D
	if existing != null:
		_bake_practice_sdf_masks(scene_root)
		_upgrade_practice_water(scene_root)
		return existing

	var root := Node3D.new()
	root.name = NODE_NAME
	root.add_to_group("ultra_only_nodes")
	scene_root.add_child(root)

	if not scene_root.has_meta("course_biome"):
		scene_root.set_meta("course_biome", BiomeClassifierGD.TEMPERATE_PARKLAND)

	_bake_practice_sdf_masks(scene_root)
	_upgrade_practice_water(scene_root)
	_add_practice_reflection_probe(scene_root, root)
	_add_practice_storytelling_props(scene_root, root)
	return root


static func find_practice_terrain_mesh(scene_root: Node) -> MeshInstance3D:
	if scene_root == null:
		return null
	for tname in ["UnifiedTerrain", "DynamicGround", "RangeFairwayGround", "GroundTurfMesh", "PuttingRoughMesh", "RoughGround", "TeeRoughTurf", "Terrain", "TerrainMesh"]:
		var m := scene_root.find_child(tname, true, false) as MeshInstance3D
		if m != null and m.mesh != null and m.mesh.get_surface_count() > 0:
			return m
	return null


static func _bake_practice_sdf_masks(scene_root: Node) -> void:
	var terrain := find_practice_terrain_mesh(scene_root)
	if terrain == null or terrain.mesh == null:
		return
	var aabb := terrain.mesh.get_aabb()
	var xf := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
	var min_x := xf.origin.x + aabb.position.x
	var min_z := xf.origin.z + aabb.position.z
	var size_x := maxf(20.0, aabb.size.x)
	var size_z := maxf(20.0, aabb.size.z)

	# Collect exclusion circles/boxes from scene's actual greens, bunkers, mats, bays, walls & water
	var green_rects: Array[Rect2] = []
	var bunker_rects: Array[Rect2] = []
	var block_rects: Array[Rect2] = []
	var fairway_rects: Array[Rect2] = []

	for mi in scene_root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m == null or m == terrain or m.mesh == null:
			continue
		var ln := m.name.to_lower()
		var ga := _world_aabb_xz(m)
		if ga.size.x < 0.2 or ga.size.y < 0.2:
			continue
		if ln.contains("puttinggreen") or ln.contains("targetgreenturf") or (m.get_parent() != null and m.get_parent().name.to_lower().begins_with("targetgreen")):
			green_rects.append(ga)
		elif ln.contains("sandtrap") or ln.contains("bunker"):
			bunker_rects.append(ga)
		elif ln.contains("teemat") or ln.contains("teebox") or ln.contains("waterplane") or ln.contains("lakebed") \
				or ln.contains("wall") or ln.contains("plinth") or ln.contains("kiosk") or ln.contains("bay"):
			block_rects.append(ga.grow(0.45))

	# On TrainingArena / ClosestToPin / LoftControl / ShapePractice keep bay zone (x = -12..+4, |z| <= 16) blade-free
	var mode_hint := (str(scene_root.scene_file_path) + " " + str(scene_root.name)).to_lower()
	if mode_hint.contains("closest") or mode_hint.contains("loft") or mode_hint.contains("shape") or mode_hint.contains("training"):
		block_rects.append(Rect2(-12.0, -16.0, 15.0, 32.0))
		fairway_rects.append(Rect2(6.0, -24.0, maxf(140.0, size_x * 0.55), 48.0))
	elif mode_hint.contains("putting"):
		# PuttingPractice PuttingGreenMesh might use PlaneMesh inside PuttingGreen StaticBody3D
		if green_rects.is_empty():
			green_rects.append(Rect2(-16.0, -16.0, 32.0, 32.0))

	var n := 160
	var ba := PackedByteArray(); ba.resize(n * n * 4)
	var bb := PackedByteArray(); bb.resize(n * n * 4)

	for py in range(n):
		var wz := min_z + (float(py) / float(n - 1)) * size_z
		for px in range(n):
			var wx := min_x + (float(px) / float(n - 1)) * size_x
			var pt := Vector2(wx, wz)

			var sd_green := -12.0
			for gr in green_rects:
				if gr.grow(12.0).has_point(pt):
					sd_green = maxf(sd_green, _signed_dist_rect(pt, gr))
			var sd_bunk := -8.0
			for br in bunker_rects:
				if br.grow(8.0).has_point(pt):
					sd_bunk = maxf(sd_bunk, _signed_dist_rect(pt, br))
			var sd_block := -8.0
			for kr in block_rects:
				if kr.grow(8.0).has_point(pt):
					sd_block = maxf(sd_block, _signed_dist_rect(pt, kr))
			var sd_fairway := -12.0
			for fr in fairway_rects:
				if fr.grow(12.0).has_point(pt):
					sd_fairway = maxf(sd_fairway, _signed_dist_rect(pt, fr))

			var bi := (py * n + px) * 4
			ba[bi + 0] = int(round(clampf(sd_green / 12.0 + 0.5, 0.0, 1.0) * 255.0))
			ba[bi + 1] = int(round(clampf(sd_fairway / 12.0 + 0.5, 0.0, 1.0) * 255.0))
			ba[bi + 2] = int(round(clampf(sd_bunk / 8.0 + 0.5, 0.0, 1.0) * 255.0))
			ba[bi + 3] = 0
			bb[bi + 0] = int(round(clampf(sd_block / 8.0 + 0.5, 0.0, 1.0) * 255.0))
			bb[bi + 1] = 0
			bb[bi + 2] = 0
			bb[bi + 3] = 46

	var img_a := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, ba)
	var img_b := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bb)
	scene_root.set_meta("ultra_practice_sdf_a", ImageTexture.create_from_image(img_a))
	scene_root.set_meta("ultra_practice_sdf_b", ImageTexture.create_from_image(img_b))


static func _upgrade_practice_water(scene_root: Node) -> void:
	for child in scene_root.find_children("WaterPlane", "Node3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			for sub in child.get_children():
				if sub is MeshInstance3D:
					mi = sub as MeshInstance3D
					break
		if mi == null:
			continue
		mi.set_meta("is_water", true)
		if not mi.has_meta("legacy_water_material") and mi.material_override != null:
			mi.set_meta("legacy_water_material", mi.material_override)
		var shader := load("res://Courses/Environments/shaders/water_ultra.gdshader") as Shader
		if shader != null and not (mi.material_override is ShaderMaterial and (mi.material_override as ShaderMaterial).shader == shader):
			var wm := ShaderMaterial.new()
			wm.shader = shader
			mi.material_override = wm


static func _restore_practice_water(scene_root: Node) -> void:
	for child in scene_root.find_children("WaterPlane", "Node3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			for sub in child.get_children():
				if sub is MeshInstance3D:
					mi = sub as MeshInstance3D
					break
		if mi != null and mi.has_meta("legacy_water_material"):
			mi.material_override = mi.get_meta("legacy_water_material") as Material


static func _add_practice_reflection_probe(scene_root: Node, root: Node3D) -> void:
	var rp := ReflectionProbe.new()
	rp.name = "PracticeReflectionProbe"
	rp.position = Vector3(10.0, 6.0, 0.0)
	rp.size = Vector3(80.0, 24.0, 80.0)
	rp.update_mode = ReflectionProbe.UPDATE_ONCE
	rp.intensity = 0.70
	rp.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	root.add_child(rp)


static func _add_practice_storytelling_props(scene_root: Node, root: Node3D) -> void:
	var hint := (str(scene_root.scene_file_path) + " " + str(scene_root.name)).to_lower()
	if hint.contains("putting"):
		var clk := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/putting_clock.glb")
		if clk != null:
			clk.position = Vector3(0.0, 0.0, -21.5)
			root.add_child(clk)
		var bench := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/tee_bench.glb")
		if bench != null:
			bench.position = Vector3(-9.5, 0.0, -18.5)
			bench.rotation_degrees = Vector3(0.0, 25.0, 0.0)
			root.add_child(bench)
	elif hint.contains("chipping"):
		for i in range(2):
			var bench := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/tee_bench.glb")
			if bench != null:
				bench.position = Vector3(-3.8, 0.0, -5.2 if i == 0 else 5.2)
				bench.rotation_degrees = Vector3(0.0, 90.0, 0.0)
				root.add_child(bench)
			var bag := UltraPackManagerGD.load_glb_scene("res://UltraAssets/range/range_bag_stand_clubs.glb")
			if bag != null:
				bag.position = Vector3(-1.8, 0.0, 2.8 if i == 0 else -2.8)
				root.add_child(bag)


static func _set_legacy_backdrop_visible(scene_root: Node, vis: bool) -> void:
	for nm in ["MountainBackdrop"]:
		var mb := scene_root.get_node_or_null(nm) as Node3D
		if mb != null:
			mb.visible = vis


static func _world_aabb_xz(mi: MeshInstance3D) -> Rect2:
	var a := mi.mesh.get_aabb()
	var xf := mi.global_transform if mi.is_inside_tree() else mi.transform
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	for sx in [0.0, 1.0]:
		for sy in [0.0, 1.0]:
			for sz in [0.0, 1.0]:
				var corner := a.position + Vector3(a.size.x * sx, a.size.y * sy, a.size.z * sz)
				var w := xf * corner
				if w.x < min_x: min_x = w.x
				if w.x > max_x: max_x = w.x
				if w.z < min_z: min_z = w.z
				if w.z > max_z: max_z = w.z
	return Rect2(min_x, min_z, maxf(0.1, max_x - min_x), maxf(0.1, max_z - min_z))


static func _signed_dist_rect(p: Vector2, r: Rect2) -> float:
	var center := r.position + r.size * 0.5
	var half := r.size * 0.5
	var q := Vector2(absf(p.x - center.x), absf(p.y - center.y)) - half
	if q.x <= 0.0 and q.y <= 0.0:
		return -maxf(q.x, q.y)
	var out := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0))
	return -out.length()
