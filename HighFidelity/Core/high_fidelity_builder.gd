extends Node3D
class_name HighFidelityBuilder

## HighFidelityBuilder
## Master coordinator for High and Ultra desktop graphics.
## - High: Original HighFidelityLighting + HighFidelityGrass (100% preserved)
## - Ultra: Cinema-realistic 8K lighting, UltraFidelityGrass (multi-height rough/fescue + seed stalks + wildflowers + ball halo),
##          static hillside wildflower/crest chunks, and distant 3D alpine mountain peaks + valley mist.

const HighFidelityLightingScript = preload("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
const HighFidelityOverlayScript = preload("res://HighFidelity/Core/high_fidelity_overlay.gd")
const HighFidelityGrassScript = preload("res://HighFidelity/Foliage/high_fidelity_grass.gd")
const UltraFidelityGrassScript = preload("res://HighFidelity/Foliage/ultra_fidelity_grass.gd")
const CourseDetailEnhancerScript = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")
const UltraCourseEnhancerScript = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")

var overlay_node: CanvasLayer = null
var grass_node: Node3D = null
var active_mode: String = "High"


static func is_supported() -> bool:
	return not MobilePerformance.is_mobile()


static func _resolve_course_root(scene_root: Node) -> Node:
	if scene_root == null:
		return null
	var root := scene_root
	if root is Window:
		var tree := root.get_tree() if root.is_inside_tree() else null
		var active_scene: Node = tree.current_scene if tree != null else null
		if active_scene == null or not is_instance_valid(active_scene):
			var sm := root.get_node_or_null("SceneManager")
			if sm != null and sm.get("current_scene") is Node and is_instance_valid(sm.get("current_scene")):
				active_scene = sm.get("current_scene") as Node
		if active_scene != null and active_scene != root and is_instance_valid(active_scene):
			root = active_scene
		else:
			return null

	# If root is a wrapper (e.g. CourseManager containing the loaded course scene as a child),
	# resolve down to the actual course scene holding UnifiedTerrain / MultiMeshFoliageContainer
	# so HighFidelityBuilder, Ultra* nodes, and course metadata live on the same root.
	if root.get_node_or_null("UnifiedTerrain") == null and root.get_node_or_null("MultiMeshFoliageContainer") == null:
		for child in root.get_children():
			if child is Node3D:
				if child.get_node_or_null("UnifiedTerrain") != null \
					or child.get_node_or_null("MultiMeshFoliageContainer") != null \
					or child.get_node_or_null("HighFidelityBuilder") != null \
					or child.has_meta("cart_path_polylines") \
					or child.has_meta("course_details_baked"):
					return child
		var terrain := root.find_child("UnifiedTerrain", true, false)
		if terrain != null and terrain.get_parent() != null and terrain.get_parent() != root:
			return terrain.get_parent()
	return root


static func apply_high_fidelity(scene_root: Node, quality: String = "High") -> Node3D:
	if scene_root == null or not is_supported():
		return null

	# Never attach HighFidelityBuilder directly to the SceneTree root Window (/root);
	# resolve to the actual course/range scene so toggling quality never duplicates builders.
	if scene_root is Window and scene_root.get_node_or_null("HighFidelityBuilder") != null:
		remove_high_fidelity(scene_root)
	var target_root := _resolve_course_root(scene_root)
	if target_root == null or not is_instance_valid(target_root):
		return null

	var target_mode := "Ultra" if quality == "Ultra" else "High"

	# Clean up any stray HighFidelityBuilder attached to an ancestor/wrapper (e.g. CourseManager)
	var search_root := scene_root
	if search_root is Window:
		search_root = target_root.get_parent() if target_root.get_parent() != null else target_root
	var all_builders := search_root.find_children("HighFidelityBuilder", "Node", true, false)
	for b in all_builders:
		if is_instance_valid(b) and b.get_parent() != target_root:
			if b.has_method("teardown"):
				b.call("teardown", b.get_parent())
			if b.get_parent() != null:
				b.get_parent().remove_child(b)
			b.queue_free()

	var existing = target_root.get_node_or_null("HighFidelityBuilder")
	if existing != null:
		if existing.has_method("refresh"):
			existing.refresh(target_root, target_mode)
		return existing

	var script = load("res://HighFidelity/Core/high_fidelity_builder.gd") as GDScript
	var builder = script.new() as Node3D
	builder.name = "HighFidelityBuilder"
	target_root.add_child(builder)
	builder.call("setup", target_root, target_mode)
	return builder


static func remove_high_fidelity(scene_root: Node) -> void:
	if scene_root == null:
		return

	var roots_to_clean: Array[Node] = [scene_root]
	var resolved := _resolve_course_root(scene_root)
	if resolved != null and not roots_to_clean.has(resolved):
		roots_to_clean.append(resolved)

	var found_any := false
	for r in roots_to_clean:
		if r == null or not is_instance_valid(r):
			continue
		var builders: Array[Node] = []
		var direct = r.get_node_or_null("HighFidelityBuilder")
		if direct != null:
			builders.append(direct)
		for b in r.find_children("HighFidelityBuilder", "Node", true, false):
			if not builders.has(b):
				builders.append(b)
		for b in builders:
			if not is_instance_valid(b):
				continue
			found_any = true
			var parent := b.get_parent()
			if b.has_method("teardown"):
				b.call("teardown", parent if parent != null else r)
			if parent != null:
				parent.remove_child(b)
			b.queue_free()

	if not found_any:
		HighFidelityLightingScript.remove(resolved if resolved != null else scene_root)
	for r in roots_to_clean:
		if r != null and is_instance_valid(r):
			_set_detail_nodes_visible(r, false, false, false)


func _apply_ultra_course_enhancers(scene_root: Node, is_ultra: bool) -> Dictionary:
	var is_ultra_course := is_ultra and MobilePerformance.is_ultra_course_scene(scene_root)
	var show_ultra_fescue := is_ultra_course and MobilePerformance.is_ultra_fescue_enabled_for_quality(scene_root, "Ultra")
	var show_ultra_mtn := is_ultra_course and MobilePerformance.is_ultra_mountain_scenery_enabled_for_quality(scene_root, "Ultra")
	if is_ultra_course:
		UltraCourseEnhancerScript.ensure_ultra_shoreline_map(scene_root)
		UltraCourseEnhancerScript.ensure_ultra_bunkers(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_bunker_lip_grass(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_rock_outcrops(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_forest_understory(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_bank_flora(scene_root, false)
	UltraCourseEnhancerScript.apply_ultra_horizon_skirt(scene_root, is_ultra_course)
	UltraCourseEnhancerScript.apply_ultra_water_and_reeds(scene_root, is_ultra_course)
	if show_ultra_fescue:
		UltraCourseEnhancerScript.ensure_ultra_wildflowers_and_crests(scene_root, false)
	if show_ultra_mtn:
		UltraCourseEnhancerScript.ensure_ultra_mountain_backdrop(scene_root, false)
	return {
		"is_ultra_course": is_ultra_course,
		"show_ultra_fescue": show_ultra_fescue,
		"show_ultra_mtn": show_ultra_mtn,
	}


func setup(scene_root: Node, mode: String = "High") -> void:
	active_mode = mode
	var is_ultra := (active_mode == "Ultra")

	if is_ultra:
		HighFidelityLightingScript.apply_ultra(scene_root)
	else:
		HighFidelityLightingScript.apply(scene_root)

	var reeds := scene_root.get_node_or_null("ShorelineReedsMultiMesh")
	var bunkers := scene_root.get_node_or_null("HighFidelityBunkers")
	var details_baked := bool(scene_root.get_meta("course_details_baked", false))
	if not details_baked and (reeds == null or bunkers == null):
		CourseDetailEnhancerScript.enhance_course_scene(scene_root, false)
	CourseDetailEnhancerScript.prune_shoreline_reeds_on_playable_surfaces(scene_root)

	var ultra_state := _apply_ultra_course_enhancers(scene_root, is_ultra)
	var is_ultra_course: bool = bool(ultra_state["is_ultra_course"])
	var show_ultra_fescue: bool = bool(ultra_state["show_ultra_fescue"])
	var show_ultra_mtn: bool = bool(ultra_state["show_ultra_mtn"])

	_set_detail_nodes_visible(scene_root, true, show_ultra_fescue, show_ultra_mtn, is_ultra_course)

	_rebuild_grass_for_mode(scene_root, is_ultra, show_ultra_fescue)

	if overlay_node == null:
		overlay_node = HighFidelityOverlayScript.new()
		add_child(overlay_node)


func refresh(scene_root: Node, mode: String = "High") -> void:
	var prev_mode := active_mode
	active_mode = mode
	var is_ultra := (active_mode == "Ultra")

	if is_ultra:
		HighFidelityLightingScript.apply_ultra(scene_root)
	else:
		HighFidelityLightingScript.apply(scene_root)

	if not bool(scene_root.get_meta("course_details_baked", false)) and scene_root.get_node_or_null("HighFidelityBunkers") == null and scene_root.get_node_or_null("ShorelineReedsMultiMesh") == null:
		CourseDetailEnhancerScript.enhance_course_scene(scene_root, false)

	var ultra_state := _apply_ultra_course_enhancers(scene_root, is_ultra)
	var is_ultra_course: bool = bool(ultra_state["is_ultra_course"])
	var show_ultra_fescue: bool = bool(ultra_state["show_ultra_fescue"])
	var show_ultra_mtn: bool = bool(ultra_state["show_ultra_mtn"])

	_set_detail_nodes_visible(scene_root, true, show_ultra_fescue, show_ultra_mtn, is_ultra_course)

	if prev_mode != active_mode or grass_node == null:
		_rebuild_grass_for_mode(scene_root, is_ultra, show_ultra_fescue)
	else:
		var is_range := MobilePerformance.is_driving_range_node(scene_root)
		if is_range or (is_ultra and not is_ultra_course):
			if grass_node != null:
				grass_node.queue_free()
				grass_node = null
		else:
			if is_ultra and grass_node.has_method("set_fescue_enabled"):
				grass_node.call("set_fescue_enabled", show_ultra_fescue)
			elif grass_node.has_method("_refresh_anchor"):
				grass_node.call("_refresh_anchor", true)


func _rebuild_grass_for_mode(scene_root: Node, is_ultra: bool, show_ultra_fescue: bool) -> void:
	if grass_node != null:
		if grass_node.get_parent() != null:
			grass_node.get_parent().remove_child(grass_node)
		grass_node.queue_free()
		grass_node = null

	var is_range := MobilePerformance.is_driving_range_node(scene_root)
	if is_range:
		return

	if is_ultra:
		if not MobilePerformance.is_ultra_course_scene(scene_root):
			return
		grass_node = UltraFidelityGrassScript.new()
		grass_node.name = "UltraFidelityGrass"
		add_child(grass_node)
		grass_node.setup(scene_root)
		grass_node.set_fescue_enabled(show_ultra_fescue)
	else:
		grass_node = HighFidelityGrassScript.new()
		grass_node.name = "HighFidelityGrass"
		add_child(grass_node)
		grass_node.setup(scene_root)


func teardown(scene_root: Node) -> void:
	HighFidelityLightingScript.remove(scene_root)
	UltraCourseEnhancerScript.apply_ultra_horizon_skirt(scene_root, false)
	UltraCourseEnhancerScript.apply_ultra_water_and_reeds(scene_root, false)
	_set_detail_nodes_visible(scene_root, false, false, false, false)
	if grass_node != null:
		grass_node.queue_free()
		grass_node = null
	if overlay_node != null:
		overlay_node.queue_free()
		overlay_node = null


static func _set_detail_nodes_visible(scene_root: Node, vis: bool, show_ultra_fescue: bool = false, show_ultra_mtn: bool = false, show_ultra_bunkers: bool = false) -> void:
	if scene_root == null:
		return
	var ultra_bunkers_list := scene_root.find_children("UltraBunkers", "Node3D", true, false)
	var direct_ub := scene_root.get_node_or_null("UltraBunkers") as Node3D
	if direct_ub != null and not ultra_bunkers_list.has(direct_ub):
		ultra_bunkers_list.append(direct_ub)
	var has_ultra_bunkers := false
	for ub in ultra_bunkers_list:
		var ub3 := ub as Node3D
		if ub3.get_child_count() > 0:
			has_ultra_bunkers = true
		ub3.visible = vis and show_ultra_bunkers and ub3.get_child_count() > 0

	var hf_bunkers_list := scene_root.find_children("HighFidelityBunkers", "Node3D", true, false)
	var direct_hb := scene_root.get_node_or_null("HighFidelityBunkers") as Node3D
	if direct_hb != null and not hf_bunkers_list.has(direct_hb):
		hf_bunkers_list.append(direct_hb)
	for hb in hf_bunkers_list:
		(hb as Node3D).visible = vis and not (show_ultra_bunkers and has_ultra_bunkers)

	var is_low := false
	var main_loop = Engine.get_main_loop()
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		var gs = (main_loop as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.has_method("get_graphics_quality"):
			is_low = (gs.get_graphics_quality() == "Low")
	for rd in scene_root.find_children("ShorelineReedsMultiMesh", "Node3D", true, false):
		(rd as Node3D).visible = not is_low
	var direct_reeds := scene_root.get_node_or_null("ShorelineReedsMultiMesh") as Node3D
	if direct_reeds != null:
		direct_reeds.visible = not is_low

	for tg in scene_root.find_children("ThickRoughGrass*", "Node3D", true, false):
		(tg as Node3D).visible = false
	for tb in scene_root.find_children("ThickRoughBush*", "Node3D", true, false):
		(tb as Node3D).visible = vis
	for tr_n in scene_root.find_children("ThickRough_*", "Node3D", true, false):
		(tr_n as Node3D).visible = vis

	for uc in scene_root.find_children("UltraWildflowersAndCrests", "Node3D", true, false):
		(uc as Node3D).visible = vis and show_ultra_fescue
	for um in scene_root.find_children("UltraDistantMountains", "Node3D", true, false):
		(um as Node3D).visible = vis and show_ultra_mtn
	for u_name in ["UltraRockOutcrops", "UltraForestUnderstory", "UltraBunkerLipGrass", "UltraBankFlora"]:
		for un in scene_root.find_children(u_name, "Node3D", true, false):
			(un as Node3D).visible = vis and show_ultra_bunkers
		var direct_un := scene_root.get_node_or_null(u_name) as Node3D
		if direct_un != null:
			direct_un.visible = vis and show_ultra_bunkers

	for tname in ["UnifiedTerrain", "DynamicGround", "RoughGround", "Terrain", "TerrainMesh"]:
		var terrain := scene_root.find_child(tname, true, false) as MeshInstance3D
		if terrain != null:
			var mats: Array[ShaderMaterial] = []
			if terrain.material_override is ShaderMaterial:
				mats.append(terrain.material_override as ShaderMaterial)
			if terrain.get_surface_override_material(0) is ShaderMaterial:
				mats.append(terrain.get_surface_override_material(0) as ShaderMaterial)
			if terrain.mesh != null and terrain.mesh.get_surface_count() > 0 and terrain.mesh.surface_get_material(0) is ShaderMaterial:
				mats.append(terrain.mesh.surface_get_material(0) as ShaderMaterial)
			for m in mats:
				m.set_shader_parameter("has_deep_rough_map", vis)
