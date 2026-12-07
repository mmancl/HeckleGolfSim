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


static func apply_high_fidelity(scene_root: Node, quality: String = "High") -> Node3D:
	if scene_root == null or not is_supported():
		return null

	# Never attach HighFidelityBuilder directly to the SceneTree root Window (/root);
	# otherwise grass/lighting would persist across scene transitions (e.g. Course -> Driving Range).
	if scene_root is Window:
		var tree := scene_root.get_tree() if scene_root.is_inside_tree() else null
		var active_scene: Node = tree.current_scene if tree != null else null
		if active_scene == null or not is_instance_valid(active_scene):
			var sm := scene_root.get_node_or_null("SceneManager")
			if sm != null and sm.get("current_scene") is Node and is_instance_valid(sm.get("current_scene")):
				active_scene = sm.get("current_scene") as Node
		if scene_root.get_node_or_null("HighFidelityBuilder") != null:
			remove_high_fidelity(scene_root)
		if active_scene != null and active_scene != scene_root and is_instance_valid(active_scene):
			scene_root = active_scene
		else:
			return null

	var target_mode := "Ultra" if quality == "Ultra" else "High"
	var existing = scene_root.get_node_or_null("HighFidelityBuilder")
	if existing != null:
		if existing.has_method("refresh"):
			existing.refresh(scene_root, target_mode)
		return existing

	var script = load("res://HighFidelity/Core/high_fidelity_builder.gd") as GDScript
	var builder = script.new() as Node3D
	builder.name = "HighFidelityBuilder"
	scene_root.add_child(builder)
	builder.call("setup", scene_root, target_mode)
	return builder


static func remove_high_fidelity(scene_root: Node) -> void:
	if scene_root == null:
		return

	var existing = scene_root.get_node_or_null("HighFidelityBuilder")
	if existing != null:
		if existing.has_method("teardown"):
			existing.call("teardown", scene_root)
		scene_root.remove_child(existing)
		existing.queue_free()
	else:
		HighFidelityLightingScript.remove(scene_root)
	_set_detail_nodes_visible(scene_root, false, false, false)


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

	var show_ultra_fescue := is_ultra and MobilePerformance.is_ultra_fescue_enabled_for_quality(scene_root, "Ultra")
	var show_ultra_mtn := is_ultra and MobilePerformance.is_ultra_mountain_scenery_enabled_for_quality(scene_root, "Ultra")
	if is_ultra:
		UltraCourseEnhancerScript.ensure_ultra_bunkers(scene_root, false)
	if show_ultra_fescue:
		UltraCourseEnhancerScript.ensure_ultra_wildflowers_and_crests(scene_root, false)
	if show_ultra_mtn:
		UltraCourseEnhancerScript.ensure_ultra_mountain_backdrop(scene_root, false)

	_set_detail_nodes_visible(scene_root, true, show_ultra_fescue, show_ultra_mtn, is_ultra)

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

	var show_ultra_fescue := is_ultra and MobilePerformance.is_ultra_fescue_enabled_for_quality(scene_root, "Ultra")
	var show_ultra_mtn := is_ultra and MobilePerformance.is_ultra_mountain_scenery_enabled_for_quality(scene_root, "Ultra")
	if is_ultra:
		UltraCourseEnhancerScript.ensure_ultra_bunkers(scene_root, false)
	if show_ultra_fescue:
		UltraCourseEnhancerScript.ensure_ultra_wildflowers_and_crests(scene_root, false)
	if show_ultra_mtn:
		UltraCourseEnhancerScript.ensure_ultra_mountain_backdrop(scene_root, false)

	_set_detail_nodes_visible(scene_root, true, show_ultra_fescue, show_ultra_mtn, is_ultra)

	if prev_mode != active_mode or grass_node == null:
		_rebuild_grass_for_mode(scene_root, is_ultra, show_ultra_fescue)
	else:
		var is_range := MobilePerformance.is_driving_range_node(scene_root)
		if is_range:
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
	_set_detail_nodes_visible(scene_root, false, false, false)
	if grass_node != null:
		grass_node.queue_free()
		grass_node = null
	if overlay_node != null:
		overlay_node.queue_free()
		overlay_node = null


static func _set_detail_nodes_visible(scene_root: Node, vis: bool, show_ultra_fescue: bool = false, show_ultra_mtn: bool = false, show_ultra_bunkers: bool = false) -> void:
	if scene_root == null:
		return
	var ultra_bunkers := scene_root.get_node_or_null("UltraBunkers") as Node3D
	var has_ultra_bunkers := (ultra_bunkers != null and ultra_bunkers.get_child_count() > 0)
	if ultra_bunkers != null:
		ultra_bunkers.visible = vis and show_ultra_bunkers and has_ultra_bunkers
	var bunkers := scene_root.get_node_or_null("HighFidelityBunkers") as Node3D
	if bunkers != null:
		bunkers.visible = vis and not (show_ultra_bunkers and has_ultra_bunkers)
	var reeds := scene_root.get_node_or_null("ShorelineReedsMultiMesh") as Node3D
	if reeds != null:
		var is_low := false
		var main_loop = Engine.get_main_loop()
		if main_loop is SceneTree and (main_loop as SceneTree).root != null:
			var gs = (main_loop as SceneTree).root.get_node_or_null("GlobalSettings")
			if gs != null and gs.has_method("get_graphics_quality"):
				is_low = (gs.get_graphics_quality() == "Low")
		reeds.visible = not is_low
	var thick_grass := scene_root.get_node_or_null("ThickRoughGrassMultiMesh") as Node3D
	if thick_grass != null:
		thick_grass.visible = false
	var thick_bushes := scene_root.get_node_or_null("ThickRoughBushes") as Node3D
	if thick_bushes != null:
		thick_bushes.visible = vis

	var ultra_crests := scene_root.get_node_or_null("UltraWildflowersAndCrests") as Node3D
	if ultra_crests != null:
		ultra_crests.visible = vis and show_ultra_fescue
	var ultra_mtns := scene_root.get_node_or_null("UltraDistantMountains") as Node3D
	if ultra_mtns != null:
		ultra_mtns.visible = vis and show_ultra_mtn

	for child in scene_root.get_children():
		if child is Node3D and child.name.begins_with("ThickRoughGrass"):
			child.visible = false
		elif child is Node3D and (child.name.begins_with("ThickRough_") or child.name.begins_with("ThickRoughBush")):
			child.visible = vis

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
