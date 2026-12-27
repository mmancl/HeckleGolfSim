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
const GPUComputeTurfScript = preload("res://HighFidelity/Foliage/gpu_compute_turf.gd")
const DivotAndTurfFXScript = preload("res://HighFidelity/Terrain/divot_and_turf_fx.gd")
const CourseDetailEnhancerScript = preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")
const UltraCourseEnhancerScript = preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const UltraImpostorForestScript = preload("res://HighFidelity/Foliage/ultra_impostor_forest.gd")
const UltraSurroundingsEnhancerScript = preload("res://HighFidelity/Terrain/ultra_surroundings_enhancer.gd")
const UltraCoursePropsScript = preload("res://HighFidelity/Terrain/ultra_course_props.gd")
const UltraAmbientLifeScript = preload("res://HighFidelity/Terrain/ultra_ambient_life.gd")
const UltraFlagshipRangeScript = preload("res://HighFidelity/Range/ultra_flagship_range.gd")
const UltraPracticeEnhancerScript = preload("res://HighFidelity/Range/ultra_practice_enhancer.gd")
const UltraAdaptiveDensityScript = preload("res://HighFidelity/Core/ultra_adaptive_density.gd")
const HighFidelityShaderPrewarmerScript = preload("res://HighFidelity/Core/high_fidelity_shader_prewarmer.gd")
const REFLECTION_EXCLUDED_SCATTER_NODES := [
	"UltraBunkerLipGrass",
	"UltraWildflowersAndCrests",
	"UltraBankFlora",
	"UltraForestUnderstory",
	"UltraRockOutcrops",
	"ThickRoughBushes",
	"DesertRoughFlora",
	"UltraAmbientLife",
]


static func _is_practice_or_minigame_scene(scene_root: Node) -> bool:
	if scene_root == null:
		return false
	if MobilePerformance.is_putting_minigame_node(scene_root):
		return true
	var p := str(scene_root.scene_file_path).to_lower()
	var n := str(scene_root.name).to_lower()
	for kw in ["chipping", "closest_to_pin", "closesttopin", "loft_control", "loftcontrol", "shape_practice", "shapepractice", "training_arena", "trainingarena", "putting"]:
		if p.contains(kw) or n.contains(kw):
			return true
	return false

var overlay_node: CanvasLayer = null
var grass_node: Node3D = null
var divot_fx_node: Node3D = null
var cloud_shadow_mgr: UltraCloudShadowManager = null
var hybrid_gi_node: UltraHybridGI = null
var planar_water_node: UltraPlanarWater = null
var adaptive_density_node: Node = null
var active_mode: String = "High"


func _has_other_builder_in_tree() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		for node in (ml as SceneTree).root.find_children("HighFidelityBuilder", "Node", true, false):
			if node != self and is_instance_valid(node) and not node.is_queued_for_deletion():
				return true
	return false


func _exit_tree() -> void:
	if not _has_other_builder_in_tree():
		HighFidelityLightingScript.cleanup_static_resources(get_parent())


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

	if MobilePerformance.is_driving_range_node(root) or _is_practice_or_minigame_scene(root) or root.has_meta("hole_paths"):
		return root

	# If root is a wrapper (e.g. CourseManager containing the loaded course scene as a child),
	# resolve down to the actual course scene holding UnifiedTerrain / MultiMeshFoliageContainer
	# so HighFidelityBuilder, Ultra* nodes, and course metadata live on the same root.
	if root.get_node_or_null("UnifiedTerrain") == null and root.get_node_or_null("MultiMeshFoliageContainer") == null:
		for child in root.get_children():
			if child is Node3D and child.name != "TreesFolder":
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
	var is_range := MobilePerformance.is_driving_range_node(scene_root)
	var is_practice := (not is_range) and _is_practice_or_minigame_scene(scene_root)
	var show_ultra_fescue := is_ultra_course and MobilePerformance.is_ultra_fescue_enabled_for_quality(scene_root, "Ultra")
	var show_ultra_mtn := is_ultra_course and MobilePerformance.is_ultra_mountain_scenery_enabled_for_quality(scene_root, "Ultra")
	if is_ultra_course:
		if is_range:
			UltraFlagshipRangeScript.apply(scene_root, true)
			UltraPracticeEnhancerScript.apply(scene_root, false)
			UltraSurroundingsEnhancerScript.apply(scene_root, false)
			UltraCoursePropsScript.apply(scene_root, false, true)
			UltraAmbientLifeScript.apply(scene_root, false)
		elif is_practice:
			UltraPracticeEnhancerScript.apply(scene_root, true)
			UltraFlagshipRangeScript.apply(scene_root, false)
			UltraSurroundingsEnhancerScript.apply(scene_root, false)
			UltraCoursePropsScript.apply(scene_root, false, true)
			UltraAmbientLifeScript.apply(scene_root, false)
		else:
			UltraFlagshipRangeScript.apply(scene_root, false)
			UltraPracticeEnhancerScript.apply(scene_root, false)
		UltraCourseEnhancerScript.ensure_unwatered_lake_and_dike_repair(scene_root, true)
		UltraCourseEnhancerScript.ensure_ultra_shoreline_map(scene_root)
		if not is_range and not is_practice:
			UltraCourseEnhancerScript.ensure_ultra_bunkers(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_bunker_lip_grass(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_rock_outcrops(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_forest_understory(scene_root, false)
		UltraCourseEnhancerScript.ensure_ultra_bank_flora(scene_root, false)
		if not is_range and not is_practice:
			UltraSurroundingsEnhancerScript.apply(scene_root, true)
			UltraCoursePropsScript.apply(scene_root, true)
			UltraAmbientLifeScript.apply(scene_root, true)
	else:
		UltraFlagshipRangeScript.apply(scene_root, false)
		UltraPracticeEnhancerScript.apply(scene_root, false)
		UltraSurroundingsEnhancerScript.apply(scene_root, false)
		UltraCoursePropsScript.apply(scene_root, false)
		UltraAmbientLifeScript.apply(scene_root, false)
	if not is_range and not is_practice:
		UltraCourseEnhancerScript.ensure_desert_rough_flora(scene_root, true, false, active_mode)
		_sync_reflection_layer_exclusions(scene_root, true)
	UltraCourseEnhancerScript.apply_ultra_horizon_skirt(scene_root, is_ultra_course)
	if not is_ultra_course:
		UltraCourseEnhancerScript.ensure_unwatered_lake_and_dike_repair(scene_root, false)
	UltraCourseEnhancerScript.apply_ultra_water_and_reeds(scene_root, is_ultra_course)
	if show_ultra_fescue and not is_range:
		UltraCourseEnhancerScript.ensure_ultra_wildflowers_and_crests(scene_root, false)
	if show_ultra_mtn:
		UltraCourseEnhancerScript.ensure_ultra_mountain_backdrop(scene_root, false)
	# Phase 3: Pre-baked botanical 3D glTF LODs + 2.5km-12km hemi-octahedral impostor forests + playable clearance
	if is_ultra_course:
		UltraImpostorForestScript.apply_ultra_trees_and_impostors(scene_root, true)
	else:
		UltraImpostorForestScript.apply_ultra_trees_and_impostors(scene_root, false)
	# Phase 4: Contact Shadows + Volumetric Clouds + Cloud Shadow Map + Hybrid GI + Planar Reflection Water
	_apply_ultra_phase4_lighting(scene_root, is_ultra_course)
	return {
		"is_ultra_course": is_ultra_course,
		"show_ultra_fescue": show_ultra_fescue,
		"show_ultra_mtn": show_ultra_mtn,
	}


func _apply_ultra_phase4_lighting(scene_root: Node, enabled: bool) -> void:
	if not enabled:
		if cloud_shadow_mgr != null and is_instance_valid(cloud_shadow_mgr):
			cloud_shadow_mgr.teardown()
			cloud_shadow_mgr.queue_free()
			cloud_shadow_mgr = null
		if hybrid_gi_node != null and is_instance_valid(hybrid_gi_node):
			hybrid_gi_node.teardown()
			hybrid_gi_node.queue_free()
			hybrid_gi_node = null
		if planar_water_node != null and is_instance_valid(planar_water_node):
			planar_water_node.teardown()
			planar_water_node.queue_free()
			planar_water_node = null
		UltraLightingGlobals.reset_globals_for_non_ultra()
		return

	var fx := HighFidelityLightingScript.get_active_ultra_compositor_effects()
	if cloud_shadow_mgr == null or not is_instance_valid(cloud_shadow_mgr):
		cloud_shadow_mgr = UltraCloudShadowManager.new()
		cloud_shadow_mgr.name = UltraCloudShadowManager.NODE_NAME
		add_child(cloud_shadow_mgr)
	cloud_shadow_mgr.setup(scene_root, fx.get("clouds"), fx.get("contact_shadows"))

	if hybrid_gi_node == null or not is_instance_valid(hybrid_gi_node):
		hybrid_gi_node = UltraHybridGI.new()
		hybrid_gi_node.name = UltraHybridGI.NODE_NAME
		add_child(hybrid_gi_node)
	hybrid_gi_node.setup(scene_root, false)

	if planar_water_node == null or not is_instance_valid(planar_water_node):
		planar_water_node = UltraPlanarWater.new()
		planar_water_node.name = UltraPlanarWater.NODE_NAME
		add_child(planar_water_node)
	planar_water_node.setup(scene_root)
	UltraLightingGlobals.bind_lighting_textures_to_scene(scene_root)
	_sync_reflection_layer_exclusions(scene_root, true)


static func _sync_reflection_layer_exclusions(scene_root: Node, exclude: bool) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return
	for node_name in REFLECTION_EXCLUDED_SCATTER_NODES:
		var direct := scene_root.get_node_or_null(node_name)
		if direct != null:
			UltraPlanarWater.mark_reflection_excluded(direct, exclude)
		for found in scene_root.find_children(node_name, "Node3D", true, false):
			UltraPlanarWater.mark_reflection_excluded(found, exclude)


func _rebuild_adaptive_density(is_ultra_course: bool) -> void:
	var grass_cfg: Dictionary = HighFidelityLightingScript.get_grass_density_config()
	var base_scale := float(grass_cfg.get("scale", 1.0))
	var adaptive_on := is_ultra_course and bool(HighFidelityLightingScript.get_ultra_setting("ultra_adaptive_density_enabled", false))
	if not is_ultra_course:
		if adaptive_density_node != null and is_instance_valid(adaptive_density_node):
			adaptive_density_node.call("set_enabled", false)
			adaptive_density_node.queue_free()
			adaptive_density_node = null
		return
	if adaptive_density_node == null or not is_instance_valid(adaptive_density_node):
		adaptive_density_node = UltraAdaptiveDensityScript.new()
		adaptive_density_node.name = UltraAdaptiveDensityScript.NODE_NAME
		add_child(adaptive_density_node)
	adaptive_density_node.call("setup", self, adaptive_on, base_scale)


func apply_live_sub_toggles(scene_root: Node) -> void:
	var target_root := _resolve_course_root(scene_root) if scene_root != null else get_parent()
	if target_root == null or not is_instance_valid(target_root):
		return
	var is_ultra := (active_mode == "Ultra")
	var is_ultra_course := is_ultra and MobilePerformance.is_ultra_course_scene(target_root)
	HighFidelityLightingScript.sync_compositor_sub_toggles()
	if cloud_shadow_mgr != null and is_instance_valid(cloud_shadow_mgr):
		cloud_shadow_mgr._sync_weather_and_sun(true)
	if hybrid_gi_node != null and is_instance_valid(hybrid_gi_node):
		hybrid_gi_node.set_sdfgi_mode(UltraHybridGI.is_sdfgi_requested())
		hybrid_gi_node.set_voxel_gi_enabled(UltraHybridGI.is_voxel_gi_requested())
	if planar_water_node != null and is_instance_valid(planar_water_node):
		planar_water_node.set_reflection_enabled(UltraPlanarWater.is_planar_water_requested())
	var grass_cfg: Dictionary = HighFidelityLightingScript.get_grass_density_config()
	if grass_node != null and is_instance_valid(grass_node):
		if grass_node.has_method("set_turf_visible"):
			grass_node.call("set_turf_visible", bool(grass_cfg.get("visible", true)))
		if grass_node.has_method("set_density_scale"):
			grass_node.call("set_density_scale", float(grass_cfg.get("scale", 1.0)))
	if is_ultra_course and not MobilePerformance.is_driving_range_node(target_root) and not _is_practice_or_minigame_scene(target_root):
		var ambient_on := bool(HighFidelityLightingScript.get_ultra_setting("ultra_ambient_life_enabled", true))
		UltraAmbientLifeScript.apply(target_root, ambient_on)
		_sync_reflection_layer_exclusions(target_root, true)
	_rebuild_adaptive_density(is_ultra_course)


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
	var skip_details := MobilePerformance.is_driving_range_node(scene_root) or _is_practice_or_minigame_scene(scene_root)
	if not skip_details and not details_baked and (reeds == null or bunkers == null):
		CourseDetailEnhancerScript.enhance_course_scene(scene_root, false)
	if not skip_details:
		CourseDetailEnhancerScript.prune_shoreline_reeds_on_playable_surfaces(scene_root)

	var ultra_state := _apply_ultra_course_enhancers(scene_root, is_ultra)
	var is_ultra_course: bool = bool(ultra_state["is_ultra_course"])
	var show_ultra_fescue: bool = bool(ultra_state["show_ultra_fescue"])
	var show_ultra_mtn: bool = bool(ultra_state["show_ultra_mtn"])

	_set_detail_nodes_visible(scene_root, true, show_ultra_fescue, show_ultra_mtn, is_ultra_course)

	_rebuild_grass_for_mode(scene_root, is_ultra, show_ultra_fescue)
	_rebuild_divot_fx(scene_root, is_ultra_course)
	_rebuild_adaptive_density(is_ultra_course)
	apply_live_sub_toggles(scene_root)
	HighFidelityShaderPrewarmerScript.warm_up_scene_async(scene_root, false)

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

	var skip_details_ref := MobilePerformance.is_driving_range_node(scene_root) or _is_practice_or_minigame_scene(scene_root)
	if not skip_details_ref and not bool(scene_root.get_meta("course_details_baked", false)) and scene_root.get_node_or_null("HighFidelityBunkers") == null and scene_root.get_node_or_null("ShorelineReedsMultiMesh") == null:
		CourseDetailEnhancerScript.enhance_course_scene(scene_root, false)

	var ultra_state := _apply_ultra_course_enhancers(scene_root, is_ultra)
	var is_ultra_course: bool = bool(ultra_state["is_ultra_course"])
	var show_ultra_fescue: bool = bool(ultra_state["show_ultra_fescue"])
	var show_ultra_mtn: bool = bool(ultra_state["show_ultra_mtn"])

	_set_detail_nodes_visible(scene_root, true, show_ultra_fescue, show_ultra_mtn, is_ultra_course)

	if prev_mode != active_mode or grass_node == null:
		_rebuild_grass_for_mode(scene_root, is_ultra, show_ultra_fescue)
	else:
		if is_ultra and not is_ultra_course:
			if grass_node != null:
				grass_node.queue_free()
				grass_node = null
		else:
			if is_ultra and grass_node.has_method("set_fescue_enabled"):
				grass_node.call("set_fescue_enabled", show_ultra_fescue)
			elif grass_node.has_method("_refresh_anchor"):
				grass_node.call("_refresh_anchor", true)
	_rebuild_divot_fx(scene_root, is_ultra_course)
	_rebuild_adaptive_density(is_ultra_course)
	apply_live_sub_toggles(scene_root)
	HighFidelityShaderPrewarmerScript.warm_up_scene_async(scene_root, false)


func _rebuild_grass_for_mode(scene_root: Node, is_ultra: bool, show_ultra_fescue: bool) -> void:
	if grass_node != null:
		if grass_node.get_parent() != null:
			grass_node.get_parent().remove_child(grass_node)
		grass_node.queue_free()
		grass_node = null

	var is_range := MobilePerformance.is_driving_range_node(scene_root)
	if not is_ultra and (is_range or MobilePerformance.is_putting_minigame_node(scene_root)):
		return

	if is_ultra:
		if not MobilePerformance.is_ultra_course_scene(scene_root):
			return
		# Phase 5.1: Prefer GPU compute indirect multi-cut turf (0.0 ms CPU scatter loops!)
		# Fall back to CPU UltraFidelityGrass only if RenderingDevice is unavailable (e.g. headless/GL).
		if GPUComputeTurfScript.is_supported():
			var gpu_turf := GPUComputeTurfScript.new() as Node3D
			gpu_turf.name = GPUComputeTurfScript.NODE_NAME
			add_child(gpu_turf)
			if bool(gpu_turf.call("setup", scene_root)):
				gpu_turf.call("set_fescue_enabled", show_ultra_fescue)
				grass_node = gpu_turf
				return
			remove_child(gpu_turf)
			gpu_turf.queue_free()
		if is_range or _is_practice_or_minigame_scene(scene_root):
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


func _rebuild_divot_fx(scene_root: Node, enabled: bool) -> void:
	if not enabled:
		if divot_fx_node != null and is_instance_valid(divot_fx_node):
			if divot_fx_node.has_method("teardown"):
				divot_fx_node.call("teardown")
			if divot_fx_node.get_parent() != null:
				divot_fx_node.get_parent().remove_child(divot_fx_node)
			divot_fx_node.queue_free()
			divot_fx_node = null
		return
	if divot_fx_node == null or not is_instance_valid(divot_fx_node):
		divot_fx_node = DivotAndTurfFXScript.new() as Node3D
		divot_fx_node.name = DivotAndTurfFXScript.NODE_NAME
		add_child(divot_fx_node)
		divot_fx_node.call("setup", scene_root)


func teardown(scene_root: Node) -> void:
	if scene_root != null and is_instance_valid(scene_root):
		var pw_node := scene_root.get_node_or_null(HighFidelityShaderPrewarmerScript.NODE_NAME)
		if pw_node != null and is_instance_valid(pw_node):
			if pw_node.has_method("teardown"):
				pw_node.call("teardown")
			pw_node.queue_free()
	_sync_reflection_layer_exclusions(scene_root, false)
	_rebuild_adaptive_density(false)
	_rebuild_divot_fx(scene_root, false)
	_apply_ultra_phase4_lighting(scene_root, false)
	HighFidelityLightingScript.remove(scene_root)
	if not _has_other_builder_in_tree():
		HighFidelityLightingScript.cleanup_static_resources(scene_root)
	UltraFlagshipRangeScript.apply(scene_root, false)
	UltraPracticeEnhancerScript.apply(scene_root, false)
	UltraSurroundingsEnhancerScript.apply(scene_root, false)
	UltraCoursePropsScript.apply(scene_root, false)
	UltraAmbientLifeScript.apply(scene_root, false)
	UltraCourseEnhancerScript.apply_ultra_horizon_skirt(scene_root, false)
	UltraCourseEnhancerScript.ensure_unwatered_lake_and_dike_repair(scene_root, false)
	UltraCourseEnhancerScript.apply_ultra_water_and_reeds(scene_root, false)
	UltraImpostorForestScript.apply_ultra_trees_and_impostors(scene_root, false)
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
		(um as Node3D).visible = vis and show_ultra_mtn and (scene_root.find_child("RegionalDemSkirt", true, false) == null)
	var direct_reg := scene_root.find_child("RegionalDemSkirt", true, false) as Node3D
	if direct_reg != null:
		direct_reg.visible = vis
	var direct_lips := scene_root.find_child("BunkerLipStrips", true, false) as Node3D
	if direct_lips != null:
		direct_lips.visible = vis
	for u_name in ["UltraRockOutcrops", "UltraForestUnderstory", "UltraBunkerLipGrass", "UltraBankFlora", "UltraHeroClubhouses", "UltraParkingLots", "UltraHilltopBuildings", "UltraNeighborhoodInfill", "UltraCourseProps", "UltraAmbientLife", "UltraFlagshipRange", "UltraPracticeEnhancer"]:
		for un in scene_root.find_children(u_name, "Node3D", true, false):
			(un as Node3D).visible = vis and show_ultra_bunkers
		var direct_un := scene_root.get_node_or_null(u_name) as Node3D
		if direct_un != null:
			direct_un.visible = vis and show_ultra_bunkers

	for tname in ["UnifiedTerrain", "DynamicGround", "RangeFairwayGround", "GroundTurfMesh", "PuttingRoughMesh", "RoughGround", "TeeRoughTurf", "Terrain", "TerrainMesh"]:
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
