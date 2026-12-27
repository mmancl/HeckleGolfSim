class_name MobilePerformance

## Returns physical RAM in gigabytes, or -1.0 if unavailable
static func get_system_ram_gb() -> float:
	var mem = OS.get_memory_info()
	if mem.has("physical") and mem["physical"] > 0:
		return float(mem["physical"]) / (1024.0 * 1024.0 * 1024.0)
	return -1.0

## Returns the hardware-recommended default graphics quality ("Low", "Medium", or "High")
## Systems with < 8GB RAM or running mobile OS default to "Low", 8-15GB defaults to "Medium", >= 15GB defaults to "High".
static func get_default_graphics_quality() -> String:
	if is_mobile():
		return "Low"
	var ram_gb = get_system_ram_gb()
	if ram_gb > 0.0 and ram_gb < 7.5: # 8GB systems often report ~7.7-7.9 GB
		return "Low"
	elif ram_gb > 0.0 and ram_gb < 15.0:
		return "Medium"
	return "High"


## Returns structured recommended hardware and visual summary for a graphics quality preset.
static func get_graphics_quality_hardware_info(quality: String) -> Dictionary:
	match quality:
		"Low":
			return {
				"quality": "Low",
				"title": "Low (Fast Stylized)",
				"visuals": "Stylized stippled turf, simplified foliage, and fast 2-split shadows (no SSAO or 3D grass).",
				"cpu": "Dual/Quad-core CPU (Intel i3 / Ryzen 3 / Apple M1 / mid-range mobile)",
				"gpu": "Integrated graphics (Intel UHD / Iris, Radeon Vega) or mobile GPU",
				"ram": "4–8 GB RAM",
				"target": "60+ FPS on laptops, mini-PCs, tablets & phones",
				"short_hw": "Integrated GPU or Mobile • 4–8 GB RAM • Best for laptops, tablets & phones"
			}
		"Medium":
			return {
				"quality": "Medium",
				"title": "Medium (Balanced PBR)",
				"visuals": "Full PBR terrain splatting, standard foliage & shoreline reeds, 4-split soft shadows, and desktop SSAO.",
				"cpu": "Quad-core CPU (Intel i5 / Ryzen 5 / Apple M1+ / flagship mobile)",
				"gpu": "GTX 1050 Ti / GTX 1650 / RX 570, modern iGPU (Iris Xe / Radeon 780M), or flagship mobile",
				"ram": "8–16 GB RAM (2–4 GB VRAM)",
				"target": "60 FPS at 1080p on mainstream PCs & high-end mobile",
				"short_hw": "GTX 1650 / RX 570 / modern iGPU • 8–16 GB RAM • 1080p mainstream PC & flagship mobile"
			}
		"Ultra":
			return {
				"quality": "Ultra",
				"title": "Ultra (Cinema Realistic)",
				"visuals": "5-tier fescue & wildflowers, alpha-to-coverage trees, 4x MSAA, 4K soft shadows, cloud shadows, and 3D alpine peaks.",
				"cpu": "6–8 core modern CPU (Intel i7-11700 / Ryzen 7 5800X+)",
				"gpu": "RTX 3070 / RTX 4060 Ti / RX 6800 / RX 7700 XT or better",
				"ram": "16–32 GB RAM (8 GB+ VRAM)",
				"target": "60 FPS at 1440p–4K on high-end sim PCs (Desktop only)",
				"short_hw": "RTX 3070 / RX 6800+ • 16–32 GB RAM (8 GB+ VRAM) • 1440p–4K high-end sim PC"
			}
		_:
			return {
				"quality": "High",
				"title": "High (Photorealistic)",
				"visuals": "Photorealistic micro-blade turf, 3D swaying trees & MultiMesh grass, 4x MSAA, 4K soft shadows, and atmospheric lighting.",
				"cpu": "6-core+ CPU (Intel i5-10400 / Ryzen 5 3600 / Apple M2 Pro+)",
				"gpu": "RTX 2060 / RTX 3060 / GTX 1660 Super / RX 6600 or better",
				"ram": "16 GB+ RAM (6 GB+ VRAM)",
				"target": "60 FPS at 1080p–1440p on gaming PCs (Desktop only)",
				"short_hw": "RTX 2060 / RX 6600+ • 16 GB+ RAM (6 GB+ VRAM) • 1080p–1440p gaming PC"
			}


## Returns a multi-line tooltip string describing a graphics quality preset and its recommended hardware.
static func get_graphics_quality_tooltip(quality: String, include_cycle_hint: bool = false) -> String:
	var info := get_graphics_quality_hardware_info(quality)
	var lines: Array[String] = [
		"Graphics Quality: %s" % info["title"],
		info["visuals"],
		"",
		"Recommended Hardware:",
		"  GPU: %s" % info["gpu"],
		"  CPU: %s" % info["cpu"],
		"  Memory: %s" % info["ram"],
		"  Target: %s" % info["target"]
	]
	if include_cycle_hint:
		lines.append("")
		lines.append("Click to cycle graphics quality.")
	return "\n".join(lines)


## Returns a concise all-tiers hardware recommendations tooltip (ideal for an info icon next to Graphics Quality).
static func get_all_graphics_quality_recommendations_tooltip(mobile_only: bool = false) -> String:
	var tiers: Array[String] = ["Low", "Medium"]
	if not mobile_only:
		tiers = ["Low", "Medium", "High", "Ultra"]
	var lines: Array[String] = ["Recommended Hardware by Graphics Quality:"]
	for tier in tiers:
		var info := get_graphics_quality_hardware_info(tier)
		lines.append("• %s: %s" % [info["title"], info["short_hw"]])
	var rec_default := get_default_graphics_quality()
	lines.append("")
	lines.append("Suggested starting preset for this device: %s" % rec_default)
	return "\n".join(lines)

## Returns true if running on mobile operating systems (Android or iOS) or mobile feature profile
static func is_mobile() -> bool:
	var os_name = OS.get_name()
	return os_name == "Android" or os_name == "iOS" or OS.has_feature("mobile")

## Call this after Sky3D / WorldEnvironment is set up and in the scene tree
static func optimize_sky3d(sky3d: Node) -> void:
	if not is_mobile() or sky3d == null:
		return
	
	# Disable expensive cloud layers
	if "clouds_enabled" in sky3d:
		sky3d.clouds_enabled = false
	
	# Disable atmospheric fog post-process
	if "fog_enabled" in sky3d:
		sky3d.fog_enabled = false
	
	# Set sky to only re-render when parameters change (prevents per-frame radiance recomputation)
	if "environment" in sky3d and sky3d.environment != null:
		sky3d.environment.ssao_enabled = false
		if sky3d.environment.sky != null:
			sky3d.environment.sky.process_mode = Sky.PROCESS_MODE_REALTIME
			sky3d.environment.sky.radiance_size = Sky.RADIANCE_SIZE_128

	# Reduce shadow quality on SunLight
	var sun: DirectionalLight3D = null
	if "sun" in sky3d and sky3d.sun != null:
		sun = sky3d.sun
	elif sky3d.has_node("SunLight"):
		sun = sky3d.get_node("SunLight") as DirectionalLight3D

	if sun != null:
		optimize_sun_light(sun)

## Optimize DirectionalLight3D shadows for mobile
static func optimize_sun_light(sun: DirectionalLight3D) -> void:
	if not is_mobile() or sun == null:
		return
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 200.0
	sun.directional_shadow_blend_splits = false

## Optimizes any 3D scene (DirectionalLights, Sky, WorldEnvironment) for mobile
static func optimize_scene(scene_root: Node) -> void:
	if not is_mobile() or scene_root == null:
		return
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is DirectionalLight3D:
			optimize_sun_light(n)
		elif n is WorldEnvironment and n.environment != null:
			optimize_environment(n.environment)
		elif n is MeshInstance3D:
			var n_lower = n.name.to_lower()
			if n_lower.contains("ground") or n_lower.contains("terrain") or n_lower.contains("fairway") or n_lower.contains("green") or n_lower.contains("fringe") or n_lower.contains("rough"):
				n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for child in n.get_children():
			stack.append(child)

## Optimize generic Environment for mobile
static func optimize_environment(env: Environment) -> void:
	if not is_mobile() or env == null:
		return
	env.ssao_enabled = false
	if env.sky != null:
		env.sky.process_mode = Sky.PROCESS_MODE_REALTIME
		env.sky.radiance_size = Sky.RADIANCE_SIZE_128


static func has_ultra_photoreal_pack() -> bool:
	if is_mobile():
		return false
	var pack_script = load("res://Utils/DLC/ultra_pack_manager.gd")
	if pack_script == null:
		return false
	return bool(pack_script.is_pack_mounted())


## Call this once at game startup (e.g., in SceneManager)
static func apply_global_render_settings(tree: SceneTree = null) -> void:
	if not is_mobile():
		var pack_script = load("res://Utils/DLC/ultra_pack_manager.gd")
		if pack_script != null:
			pack_script.ensure_mounted_if_present()
		return
	
	# Allow mobile displays to render at their native refresh rate (60/90/120Hz)
	# Physics interpolation smoothly bridges 60Hz physics across arbitrary display refresh rates.
	
	# Reduce soft shadow quality project-wide
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_LOW
	)
	
	# Reduce 3D render resolution if root viewport is accessible
	if tree != null and tree.root != null:
		tree.root.scaling_3d_scale = 0.8
		tree.root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR

## Helpers for Parallax Turf shaders
static func get_parallax_layers() -> int:
	return 1 if is_mobile() else 16

static func get_parallax_depth_scale() -> float:
	return 0.0 if is_mobile() else 0.12

static func is_driving_range_node(node: Node) -> bool:
	if node == null:
		return false
	if "is_driving_range" in node and bool(node.get("is_driving_range")):
		return true
	if node.has_meta("is_driving_range") and bool(node.get_meta("is_driving_range")):
		return true
	var n_name := node.name.to_lower()
	var f_path := str(node.scene_file_path).to_lower() if "scene_file_path" in node else ""
	if n_name == "range" or f_path.ends_with("range/range.tscn") or f_path.ends_with("range.tscn") or f_path.ends_with("range.scn"):
		if not node.has_node("CoursePlay"):
			return true

	# Walk ancestors (excluding Window/root) so child subtrees like DrivingRangeTrees inherit range status
	var anc := node.get_parent()
	while anc != null and not (anc is Window) and anc.name.to_lower() != "root":
		if "is_driving_range" in anc and bool(anc.get("is_driving_range")):
			return true
		if anc.has_meta("is_driving_range") and bool(anc.get_meta("is_driving_range")):
			return true
		var anc_name := anc.name.to_lower()
		var anc_path := str(anc.scene_file_path).to_lower() if "scene_file_path" in anc else ""
		if anc_name == "range" or anc_path.ends_with("range/range.tscn") or anc_path.ends_with("range.tscn") or anc_path.ends_with("range.scn"):
			if not anc.has_node("CoursePlay"):
				return true
		anc = anc.get_parent()

	# Check children or active scene tree if node is /root or Window
	if node is Window or n_name == "root":
		var tree := node.get_tree() if node.is_inside_tree() else null
		if tree != null and tree.current_scene != null and tree.current_scene != node:
			if is_driving_range_node(tree.current_scene):
				return true
		var range_child := node.find_child("Range", true, false)
		if range_child != null and is_driving_range_node(range_child):
			return true

	var ml = Engine.get_main_loop()
	if ml is SceneTree:
		var gs = ml.root.get_node_or_null("GlobalSettings")
		if gs != null and gs.has_method("is_driving_range_scene") and gs.is_driving_range_scene():
			return true

	return false

static func is_putting_minigame_node(node: Node) -> bool:
	if node == null:
		return false
	var n_name := node.name.to_lower()
	var f_path := str(node.scene_file_path).to_lower() if "scene_file_path" in node else ""
	if n_name == "puttingpractice" or f_path.ends_with("putting_practice.tscn"):
		return true

	if node is Window or n_name == "root":
		var tree := node.get_tree() if node.is_inside_tree() else null
		if tree != null and tree.current_scene != null and tree.current_scene != node:
			if is_putting_minigame_node(tree.current_scene):
				return true
		var putting_child := node.find_child("PuttingPractice", true, false)
		if putting_child != null and is_putting_minigame_node(putting_child):
			return true

	var ml = Engine.get_main_loop()
	if ml is SceneTree:
		var gs = ml.root.get_node_or_null("GlobalSettings")
		if gs != null and "is_putting_minigame" in gs and bool(gs.get("is_putting_minigame")):
			return true

	return false


static func is_ultra_course_scene(scene_root: Node) -> bool:
	if scene_root == null or not is_instance_valid(scene_root):
		return false
	var n_name := scene_root.name.to_lower()
	if scene_root is Window or n_name == "root":
		var tree := scene_root.get_tree() if scene_root.is_inside_tree() else null
		if tree != null and tree.current_scene != null and tree.current_scene != scene_root:
			return is_ultra_course_scene(tree.current_scene)
		return false
	if not (scene_root is Node3D):
		return false
	var f_path := str(scene_root.scene_file_path).to_lower() if "scene_file_path" in scene_root else ""
	for menu_token in [
		"main_menu",
		"mainmenu",
		"settings",
		"course_selector",
		"courseselector",
		"career_hub",
		"careerhub",
		"leaderboards",
		"multiplayer_menu",
		"minigames_menu",
		"training_menu",
	]:
		if n_name.contains(menu_token) or f_path.contains(menu_token):
			return false
	return true

## Applies chosen graphics quality ("Low", "Medium", or "High") dynamically to any loaded 3D scene.
## - Low: Fast stylized stippled turf, cartoon foliage, orthogonal low shadows.
## - Medium: Balanced full PBR terrain splatting, standard foliage, and 4-split cascaded shadows (the previous High).
## - High: Photorealistic terrain splatting (macro color variegation, micro blade detail, organic bunker lips, anisotropic mowing stripes), 3D translucent swaying trees, high-resolution soft shadows, and atmospheric lighting.
static func apply_graphics_quality(scene_root: Node, quality: String) -> void:
	if scene_root == null:
		return
	
	if quality != "Low" and quality != "Medium" and quality != "High" and quality != "Ultra":
		quality = "High"

	if is_mobile() and (quality == "High" or quality == "Ultra"):
		quality = "Medium"

	var is_low = quality == "Low"
	var is_med = quality == "Medium"
	var is_high = quality == "High"
	var is_ultra = quality == "Ultra"

	_apply_surrounding_features_visibility(scene_root, quality)
	_apply_cart_paths_visibility(scene_root, quality)

	# Ensure existing saved roads (and adaptive cart paths / bunker lips) sit flush on exact UnifiedTerrain triangles,
	# and reroute any cart paths cutting through tee boxes on saved courses.
	if ResourceLoader.exists("res://HighFidelity/Terrain/course_detail_enhancer.gd"):
		var cde = load("res://HighFidelity/Terrain/course_detail_enhancer.gd")
		if cde != null:
			if cde.has_method("clear_cart_paths_from_tee_boxes"):
				cde.clear_cart_paths_from_tee_boxes(scene_root)
			if cde.has_method("conform_course_elements_to_terrain"):
				cde.conform_course_elements_to_terrain(scene_root)

	# Convert any unbatched course Tree_*, Bush_*, and Rock_* nodes into MultiMesh chunks
	var ptg_script = null
	if ResourceLoader.exists("res://HighFidelity/Foliage/procedural_tree_generator.gd"):
		ptg_script = load("res://HighFidelity/Foliage/procedural_tree_generator.gd")
		if ptg_script != null:
			ptg_script.convert_scene_foliage_to_multimesh(scene_root, false)

	_apply_desert_course_tree_thinning_and_scale(scene_root, is_ultra)

	var ultra_tree_lib_script = null
	if (is_ultra or is_high) and ResourceLoader.exists("res://HighFidelity/Foliage/ultra_tree_mesh_library.gd"):
		ultra_tree_lib_script = load("res://HighFidelity/Foliage/ultra_tree_mesh_library.gd")

	var phase3_trees_will_replace := false
	if is_ultra and not is_mobile() and is_ultra_course_scene(scene_root) and ResourceLoader.exists("res://Utils/DLC/ultra_pack_manager.gd"):
		var upm = load("res://Utils/DLC/ultra_pack_manager.gd")
		if upm != null and upm.ensure_mounted_if_present() and not upm.get_tree_assets().is_empty():
			phase3_trees_will_replace = true

	var stack: Array[Node] = [scene_root]

	var stipple_shader: Shader = null
	var water_low_shader: Shader = null

	if is_low:
		if ResourceLoader.exists("res://Courses/Environments/shaders/terrain_stipple.gdshader"):
			stipple_shader = load("res://Courses/Environments/shaders/terrain_stipple.gdshader") as Shader
		if ResourceLoader.exists("res://Courses/Environments/shaders/water_low.gdshader"):
			water_low_shader = load("res://Courses/Environments/shaders/water_low.gdshader") as Shader

	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D:
			var n_lower = n.name.to_lower()

			# 1. Terrain Mesh (e.g. UnifiedTerrain on golf courses)
			var is_terrain = n.name == "UnifiedTerrain" or n_lower.contains("terrain")
			if not is_terrain:
				if n.material_override is ShaderMaterial and (n.material_override as ShaderMaterial).shader != null:
					var s_path = (n.material_override as ShaderMaterial).shader.resource_path
					if s_path.contains("terrain_splat") or s_path.contains("terrain_stipple"):
						is_terrain = true
				if not is_terrain and n.mesh != null and n.mesh.get_surface_count() > 0:
					var sm = n.mesh.surface_get_material(0)
					if sm is ShaderMaterial and sm.shader != null:
						var s_path = sm.shader.resource_path
						if s_path.contains("terrain_splat") or s_path.contains("terrain_stipple"):
							is_terrain = true

			if is_terrain:
				# Cache original parameters into metadata so they are never lost across repeated toggles
				if not n.has_meta("orig_splat_map"):
					var orig_splat = null
					var orig_ao = null
					var orig_sun = null
					var base_m = n.get_surface_override_material(0)
					if base_m == null and n.mesh != null and n.mesh.get_surface_count() > 0:
						base_m = n.mesh.surface_get_material(0)
					if base_m == null and n.material_override is ShaderMaterial:
						base_m = n.material_override
					if base_m is ShaderMaterial:
						orig_splat = base_m.get_shader_parameter("splat_map")
						orig_ao = base_m.get_shader_parameter("terrain_ao_map")
						orig_sun = base_m.get_shader_parameter("sun_direction")
					if orig_splat != null:
						n.set_meta("orig_splat_map", orig_splat)
					if orig_ao != null:
						n.set_meta("orig_ao_map", orig_ao)
					if orig_sun != null:
						n.set_meta("orig_sun_direction", orig_sun)

				var base_m: Material = null
				if n.mesh != null and n.mesh.get_surface_count() > 0:
					base_m = n.mesh.surface_get_material(0)
				if base_m == null:
					base_m = n.get_surface_override_material(0)
				if base_m == null and n.material_override is ShaderMaterial:
					base_m = n.material_override

				if is_low and stipple_shader != null:
					var splat_map = n.get_meta("orig_splat_map") if n.has_meta("orig_splat_map") else null
					var ao_map = n.get_meta("orig_ao_map") if n.has_meta("orig_ao_map") else null
					var sun_dir = n.get_meta("orig_sun_direction") if n.has_meta("orig_sun_direction") else null

					if splat_map == null and base_m is ShaderMaterial:
						splat_map = (base_m as ShaderMaterial).get_shader_parameter("splat_map")
						ao_map = (base_m as ShaderMaterial).get_shader_parameter("terrain_ao_map")
						sun_dir = (base_m as ShaderMaterial).get_shader_parameter("sun_direction")

					if splat_map != null:
						var stipple_mat = ShaderMaterial.new()
						stipple_mat.shader = stipple_shader
						stipple_mat.set_shader_parameter("splat_map", splat_map)
						if ao_map != null:
							stipple_mat.set_shader_parameter("terrain_ao_map", ao_map)
						if sun_dir != null:
							stipple_mat.set_shader_parameter("sun_direction", sun_dir)
						if n.has_meta("active_hole_pos"):
							stipple_mat.set_shader_parameter("active_hole_pos", n.get_meta("active_hole_pos"))
						if n.has_meta("active_hole_radius"):
							stipple_mat.set_shader_parameter("active_hole_radius", n.get_meta("active_hole_radius"))
						stipple_mat.set_shader_parameter("desert_biome_weight", _get_desert_biome_weight(scene_root, n))
						n.material_override = stipple_mat
					_set_terrain_has_deep_rough_map(n, false)
				elif is_med:
					var med_desert_w := _get_desert_biome_weight(scene_root, n)
					if med_desert_w > 0.01 and base_m is ShaderMaterial:
						var med_mat := (base_m as ShaderMaterial).duplicate() as ShaderMaterial
						med_mat.set_shader_parameter("desert_biome_weight", med_desert_w)
						n.material_override = med_mat
					else:
						n.material_override = null
					# Thick rough texture only exists and renders in High/Ultra graphic setting
					_set_terrain_has_deep_rough_map(n, false)
				elif is_ultra:
					var ultra_terrain = _create_ultra_terrain_material(base_m as ShaderMaterial, n, scene_root)
					if ultra_terrain != null:
						n.material_override = ultra_terrain
					else:
						n.material_override = _create_realistic_terrain_material(base_m as ShaderMaterial, n, scene_root)
					var deep_map_u: Texture2D = null
					if ResourceLoader.exists("res://HighFidelity/Terrain/course_detail_enhancer.gd"):
						var cde_u = load("res://HighFidelity/Terrain/course_detail_enhancer.gd")
						if cde_u != null:
							if cde_u.has_method("ensure_deep_rough_map"):
								deep_map_u = cde_u.ensure_deep_rough_map(scene_root, n)
							if cde_u.has_method("ensure_ultra_rough_zones_map") and n.material_override is ShaderMaterial:
								var u_tex: Texture2D = cde_u.ensure_ultra_rough_zones_map(scene_root, n)
								if u_tex != null:
									(n.material_override as ShaderMaterial).set_shader_parameter("ultra_rough_map", u_tex)
									(n.material_override as ShaderMaterial).set_shader_parameter("has_ultra_rough_map", true)
								(n.material_override as ShaderMaterial).set_shader_parameter("enable_ultra_fescue_wildflowers", is_ultra_fescue_enabled_for_quality(scene_root, "Ultra"))
					_set_terrain_has_deep_rough_map(n, true, deep_map_u)
				else:
					var realistic_terrain = _create_realistic_terrain_material(base_m as ShaderMaterial, n, scene_root)
					if realistic_terrain != null:
						n.material_override = realistic_terrain
					else:
						n.material_override = null
					var deep_map: Texture2D = null
					if ResourceLoader.exists("res://HighFidelity/Terrain/course_detail_enhancer.gd"):
						var cde = load("res://HighFidelity/Terrain/course_detail_enhancer.gd")
						if cde != null and cde.has_method("ensure_deep_rough_map"):
							deep_map = cde.ensure_deep_rough_map(scene_root, n)
					_set_terrain_has_deep_rough_map(n, true, deep_map)

			# 2. Driving Range Ground Mesh
			elif n.name == "DynamicGround" or (n_lower == "ground" and not is_terrain):
				if is_low:
					var low_turf := StandardMaterial3D.new()
					low_turf.albedo_color = Color(0.24, 0.54, 0.20)
					low_turf.roughness = 0.95
					low_turf.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					n.material_override = low_turf
				elif is_med or is_mobile():
					var base_m = n.mesh.surface_get_material(0) if (n.mesh != null and n.mesh.get_surface_count() > 0) else null
					if base_m is ShaderMaterial:
						n.material_override = null
					else:
						n.material_override = _create_high_quality_range_turf()
				elif is_ultra:
					n.material_override = _create_ultra_range_turf()
				else:
					n.material_override = _create_realistic_range_turf()

			# 3. Water Meshes
			elif n_lower.contains("water"):
				if is_low and water_low_shader != null:
					var w_mat = ShaderMaterial.new()
					w_mat.shader = water_low_shader
					n.material_override = w_mat
				else:
					n.material_override = null

			# 3B. Ultra Cart Paths, Roads & Architectural Buildings (Zero impact on Low/Med/High!)
			elif n_lower.begins_with("cartpath_") or bool(n.get_meta("is_cart_path", false)) or n.is_in_group("cart_paths"):
				if not n.has_meta("orig_ultra_mat_saved"):
					n.set_meta("orig_ultra_mat_saved", true)
					n.set_meta("orig_ultra_mat_override", n.material_override)
				if is_ultra:
					var path_style: int = int(n.get_meta("ultra_path_style", scene_root.get_meta("ultra_path_style", 0)))
					var cp_u := _get_ultra_cart_path_material(path_style)
					if cp_u != null:
						n.material_override = cp_u
				else:
					n.material_override = n.get_meta("orig_ultra_mat_override") as Material

			elif n_lower.begins_with("road_") or bool(n.get_meta("is_road", false)) or n.is_in_group("roads") or (n.get_parent() != null and (n.get_parent().is_in_group("roads") or n.get_parent().name.to_lower().begins_with("road_"))):
				if not n.has_meta("orig_ultra_mat_saved"):
					n.set_meta("orig_ultra_mat_saved", true)
					n.set_meta("orig_ultra_mat_override", n.material_override)
				if is_ultra:
					var orig_road_m: Material = n.get_meta("orig_ultra_mat_override") as Material
					if orig_road_m == null and n.mesh != null and n.mesh.get_surface_count() > 0:
						orig_road_m = n.mesh.surface_get_material(0)
					var rd_u := _create_ultra_road_material(orig_road_m)
					if rd_u != null:
						n.material_override = rd_u
				else:
					n.material_override = n.get_meta("orig_ultra_mat_override") as Material

			elif n.is_in_group("buildings") or n.is_in_group("hilltop_buildings") or bool(n.get_meta("is_building", false)) or bool(n.get_meta("is_hilltop_building", false)) or n_lower.begins_with("clubhouse_") or n_lower.begins_with("house_") or n_lower.begins_with("building_") or n_lower.begins_with("business_") or n_lower.begins_with("commercial_") or n_lower.begins_with("hilltopbuilding"):
				if not n.has_meta("orig_ultra_mat_saved"):
					n.set_meta("orig_ultra_mat_saved", true)
					n.set_meta("orig_ultra_mat_override", n.material_override)
				if is_ultra:
					var bld_u := _get_ultra_building_material()
					if bld_u != null:
						n.material_override = bld_u
						_apply_ultra_building_instance_params(n)
				else:
					n.material_override = n.get_meta("orig_ultra_mat_override") as Material

			# 4. Individual Foliage / Tree Meshes (e.g. Driving Range trees)
			var is_foliage = false
			var parent_name = n.get_parent().name.to_lower() if n.get_parent() != null else ""
			var is_bush = n_lower.contains("bush") or parent_name.contains("bush") or n_lower.contains("shrub") or n_lower.contains("hedge")
			if n_lower.contains("tree") or parent_name.contains("tree") or is_bush or n_lower.contains("plant"):
				is_foliage = true
			elif n.mesh != null and n.mesh.get_surface_count() > 0:
				for s in range(n.mesh.get_surface_count()):
					var sm = n.mesh.surface_get_material(s)
					if sm != null and sm.resource_path.contains("shapespark-low-poly-exterior-plants"):
						is_foliage = true
						break

			if is_foliage and n.mesh != null:
				if is_bush:
					if is_low:
						n.visible = false
					elif is_med:
						n.visible = (n.get_index() % 2 == 0)
					else:
						n.visible = true
				else:
					var tier := 0
					if n.has_meta("foliage_tier"):
						tier = int(n.get_meta("foliage_tier"))
					else:
						tier = n.get_index() % 3
						n.set_meta("foliage_tier", tier)
					if is_low:
						n.visible = (tier == 0)
					elif is_med:
						n.visible = (tier <= 1)
					elif is_high:
						n.visible = (tier <= 2)
					else:
						n.visible = true

				var p_node: Node = n.get_parent()
				if p_node is CollisionObject3D:
					for p_col in p_node.get_children():
						if p_col is CollisionShape3D:
							p_col.disabled = not n.visible
						elif p_col is Area3D:
							for area_col in p_col.get_children():
								if area_col is CollisionShape3D:
									area_col.disabled = not n.visible

				if n.material_override != null:
					n.material_override = null
				if is_ultra:
					n.visibility_range_end = 300.0 if is_bush else 620.0
				else:
					n.visibility_range_end = (140.0 if is_bush else 200.0) if is_low else ((200.0 if is_bush else 340.0) if is_med else (280.0 if is_bush else 550.0))
				n.visibility_range_end_margin = 40.0 if is_ultra else 20.0
				n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				if is_bush:
					n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if not is_ultra and not is_high and n.has_meta("orig_ultra_src_mesh"):
					var src_mesh: Mesh = n.get_meta("orig_ultra_src_mesh") as Mesh
					if src_mesh != null and n.mesh != src_mesh:
						n.mesh = src_mesh
						for so in range(n.get_surface_override_material_count()):
							n.set_surface_override_material(so, null)
				if not n.has_meta("orig_surface_mats"):
					var orig_mats: Array = []
					for s in range(n.mesh.get_surface_count()):
						var over_m = n.get_surface_override_material(s)
						orig_mats.append(over_m if over_m != null else n.mesh.surface_get_material(s))
					n.set_meta("orig_surface_mats", orig_mats)
				var cached_n_mats: Array = n.get_meta("orig_surface_mats")
				var used_cosmo_tree_mesh := false
				var is_hedge: bool = n_lower.contains("hedge") or str(parent_name).contains("hedge")
				if (is_ultra or is_high) and not is_hedge and ResourceLoader.exists("res://HighFidelity/Foliage/ultra_tree_mesh_library.gd"):
					if not n.has_meta("orig_ultra_src_mesh"):
						n.set_meta("orig_ultra_src_mesh", n.mesh)
					var src_m: Mesh = n.get_meta("orig_ultra_src_mesh") as Mesh
					var u_lib = load("res://HighFidelity/Foliage/ultra_tree_mesh_library.gd")
					if u_lib != null and src_m != null:
						var sig: String = (n.name + " " + str(parent_name) + " " + src_m.resource_path + " " + src_m.resource_name).to_lower()
						if src_m.get_surface_count() > 0 and src_m.surface_get_material(0) != null:
							sig += " " + src_m.surface_get_material(0).resource_path.to_lower()
						if src_m.get_surface_count() > 1 and src_m.surface_get_material(1) != null:
							sig += " " + src_m.surface_get_material(1).resource_path.to_lower()
						var hint := "IndividualOak"
						if sig.contains("willow"):
							hint = "IndividualWillow"
						elif sig.contains("birch"):
							hint = "IndividualBirch"
						elif sig.contains("pine") or sig.contains("tree-03") or sig.contains("branch-2"):
							hint = "IndividualPine"
						var tier_str := "Ultra" if is_ultra else "High"
						var u_mesh: ArrayMesh = u_lib.get_bush_mesh(src_m, n.get_index(), tier_str) if is_bush else u_lib.get_tree_mesh_for_chunk(hint, src_m, n.get_index(), tier_str)
						if u_mesh != null:
							n.mesh = u_mesh
							for so in range(n.get_surface_override_material_count()):
								n.set_surface_override_material(so, null)
							n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if is_bush else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
							used_cosmo_tree_mesh = true
				if not used_cosmo_tree_mesh:
					for s in range(n.mesh.get_surface_count()):
						var orig_m: Material = cached_n_mats[s] if s < cached_n_mats.size() else n.mesh.surface_get_material(s)
						var s_name = ""
						if n.mesh is ArrayMesh:
							s_name = (n.mesh as ArrayMesh).surface_get_name(s)
						if is_low:
							var low_m = _get_low_tree_material(orig_m, s_name, s)
							if low_m != null:
								n.set_surface_override_material(s, low_m)
						elif is_med:
							n.set_surface_override_material(s, orig_m)
						elif is_ultra:
							var ultra_m = _get_ultra_tree_material(orig_m, s_name, s)
							n.set_surface_override_material(s, ultra_m if ultra_m != null else orig_m)
						else:
							var high_m = _get_realistic_tree_material(orig_m, s_name, s)
							if high_m != null:
								n.set_surface_override_material(s, high_m)
							else:
								n.set_surface_override_material(s, orig_m)

		# 5. Spatial MultiMesh Foliage Chunks (TreeChunk_*, BushChunk_*, RockChunk_*, ShorelineReedsMultiMesh)
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			var m_name := mmi.name.to_lower()
			if m_name.begins_with("shorelinereeds"):
				mmi.visible = is_water_grass_enabled_for_quality(scene_root, quality)
				if mmi.visible and mmi.multimesh != null and mmi.multimesh.mesh is ArrayMesh:
					if not mmi.has_meta("reeds_version") or int(mmi.get_meta("reeds_version")) < 4:
						if ResourceLoader.exists("res://HighFidelity/Foliage/procedural_tree_generator.gd"):
							var ptg = load("res://HighFidelity/Foliage/procedural_tree_generator.gd")
							if ptg != null and ptg.has_method("create_shoreline_reed_cluster_mesh"):
								mmi.multimesh.mesh = ptg.create_shoreline_reed_cluster_mesh()
								mmi.set_meta("reeds_version", 4)
			var is_tree_chunk := m_name.begins_with("treechunk")
			var is_bush_chunk := m_name.begins_with("bushchunk") or m_name.begins_with("thickroughbush")
			var is_rock_chunk := m_name.begins_with("rockchunk")
			if (is_tree_chunk or is_bush_chunk or is_rock_chunk) and mmi.multimesh != null and mmi.multimesh.mesh != null:
				if is_tree_chunk:
					if ptg_script != null:
						if ptg_script.has_method("upgrade_tree_chunk_mesh_in_place"):
							ptg_script.upgrade_tree_chunk_mesh_in_place(mmi, mmi.get_index())
						if ptg_script.has_method("ensure_chunk_tiers"):
							ptg_script.ensure_chunk_tiers(scene_root, mmi)

					var low_cnt: int = mmi.get_meta("tier_low_count") if mmi.has_meta("tier_low_count") else maxi(1, int(mmi.multimesh.instance_count * 0.35))
					var med_cnt: int = mmi.get_meta("tier_med_count") if mmi.has_meta("tier_med_count") else maxi(low_cnt, int(mmi.multimesh.instance_count * 0.70))
					var high_cnt: int = mmi.get_meta("tier_high_count") if mmi.has_meta("tier_high_count") else mmi.multimesh.instance_count

					if is_low:
						mmi.multimesh.visible_instance_count = mini(low_cnt, mmi.multimesh.instance_count)
					elif is_med:
						mmi.multimesh.visible_instance_count = mini(med_cnt, mmi.multimesh.instance_count)
					elif is_high:
						mmi.multimesh.visible_instance_count = -1 if high_cnt >= mmi.multimesh.instance_count else mini(high_cnt, mmi.multimesh.instance_count)
					else:
						mmi.multimesh.visible_instance_count = -1

					mmi.visibility_range_end = 190.0 if is_low else (330.0 if is_med else (680.0 if is_ultra else 560.0))
					mmi.visibility_range_end_margin = 80.0 if is_ultra else 30.0
					mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if is_ultra else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

					# Per-instance organic scale (±12%) and slight natural lean (±2.2°) variation on Ultra
					if is_ultra:
						if mmi.has_meta("desert_non_ultra_scale_applied"):
							var db_xforms: Array = mmi.get_meta("desert_base_xforms", [])
							var mm_db := mmi.multimesh
							var stride_db := _multimesh_stride(mm_db)
							var buf_db := mm_db.buffer
							var has_buf_db := buf_db.size() >= mm_db.instance_count * stride_db
							for ti in range(mini(db_xforms.size(), mm_db.instance_count)):
								if has_buf_db:
									_multimesh_write_xf(buf_db, stride_db, ti, db_xforms[ti])
								else:
									mm_db.set_instance_transform(ti, db_xforms[ti])
							if has_buf_db:
								mm_db.buffer = buf_db
							mmi.remove_meta("desert_non_ultra_scale_applied")
						if not mmi.has_meta("ultra_tree_variation_applied"):
							var mm_t := mmi.multimesh
							var stride_t := _multimesh_stride(mm_t)
							var buf_t := mm_t.buffer
							var has_buf_t := buf_t.size() >= mm_t.instance_count * stride_t
							var orig_xforms: Array[Transform3D] = []
							orig_xforms.resize(mm_t.instance_count)
							for ti in range(mm_t.instance_count):
								var xf := _multimesh_read_xf(mm_t, buf_t, stride_t, ti)
								orig_xforms[ti] = xf
								var h_s := fposmod(sin(xf.origin.x * 12.9898 + xf.origin.z * 78.233 + float(ti) * 1.37) * 43758.5453, 1.0)
								var h_r := fposmod(sin(xf.origin.x * 41.13 + xf.origin.z * 23.71 + float(ti) * 2.19) * 24634.6345, 1.0)
								var h_t := fposmod(sin(xf.origin.x * 17.77 - xf.origin.z * 59.31 + float(ti) * 3.11) * 19283.7465, 1.0)
								var s_xz := lerpf(0.88, 1.13, h_s)
								var s_y := lerpf(0.87, 1.15, h_r)
								var lean_ang := lerpf(-0.038, 0.038, h_t)
								var lean_axis := Vector3(cos(h_r * TAU), 0.0, sin(h_r * TAU)).normalized()
								var var_basis := Basis(lean_axis, lean_ang) * Basis(Vector3.UP, h_r * TAU) * Basis.from_scale(Vector3(s_xz, s_y, s_xz))
								var new_xf := Transform3D(xf.basis * var_basis, xf.origin)
								if has_buf_t:
									_multimesh_write_xf(buf_t, stride_t, ti, new_xf)
								else:
									mm_t.set_instance_transform(ti, new_xf)
							if has_buf_t:
								mm_t.buffer = buf_t
							mmi.set_meta("orig_ultra_tree_xforms", orig_xforms)
							mmi.set_meta("ultra_tree_variation_applied", true)
					else:
						if mmi.has_meta("ultra_tree_variation_applied"):
							var orig_xforms: Array = mmi.get_meta("orig_ultra_tree_xforms", [])
							var mm_t := mmi.multimesh
							var stride_t := _multimesh_stride(mm_t)
							var buf_t := mm_t.buffer
							var has_buf_t := buf_t.size() >= mm_t.instance_count * stride_t
							for ti in range(mini(orig_xforms.size(), mm_t.instance_count)):
								if has_buf_t:
									_multimesh_write_xf(buf_t, stride_t, ti, orig_xforms[ti])
								else:
									mm_t.set_instance_transform(ti, orig_xforms[ti])
							if has_buf_t:
								mm_t.buffer = buf_t
							mmi.remove_meta("ultra_tree_variation_applied")
						if _get_desert_biome_weight(scene_root) > 0.5 and not mmi.has_meta("desert_non_ultra_scale_applied"):
							var mm_d := mmi.multimesh
							var stride_d := _multimesh_stride(mm_d)
							var buf_d := mm_d.buffer
							var has_buf_d := buf_d.size() >= mm_d.instance_count * stride_d
							var db_orig: Array[Transform3D] = []
							db_orig.resize(mm_d.instance_count)
							for ti in range(mm_d.instance_count):
								var xf := _multimesh_read_xf(mm_d, buf_d, stride_d, ti)
								db_orig[ti] = xf
								var s_d := 0.56 if xf.basis.y.length() > 0.7 else 1.0
								var new_xf := Transform3D(xf.basis.scaled(Vector3(s_d, s_d, s_d)), xf.origin)
								if has_buf_d:
									_multimesh_write_xf(buf_d, stride_d, ti, new_xf)
								else:
									mm_d.set_instance_transform(ti, new_xf)
							if has_buf_d:
								mm_d.buffer = buf_d
							mmi.set_meta("desert_base_xforms", db_orig)
							mmi.set_meta("desert_non_ultra_scale_applied", true)
				elif is_bush_chunk:
					var show_bushes := is_bushes_enabled_for_quality(scene_root, quality)
					if not show_bushes:
						mmi.visible = false
						if mmi.multimesh != null and mmi.multimesh.instance_count > 0:
							mmi.multimesh.visible_instance_count = 0
					elif is_low:
						mmi.visible = true
						var low_bush_cnt: int = mmi.get_meta("tier_low_count") if mmi.has_meta("tier_low_count") else maxi(1, int(mmi.multimesh.instance_count * 0.25))
						mmi.multimesh.visible_instance_count = mini(low_bush_cnt, mmi.multimesh.instance_count)
						mmi.visibility_range_end = 150.0
						mmi.visibility_range_end_margin = 15.0
						mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					elif is_med:
						mmi.visible = true
						var med_bush_cnt: int = mmi.get_meta("tier_med_count") if mmi.has_meta("tier_med_count") else maxi(1, int(mmi.multimesh.instance_count * 0.5))
						mmi.multimesh.visible_instance_count = mini(med_bush_cnt, mmi.multimesh.instance_count)
						mmi.visibility_range_end = 190.0
						mmi.visibility_range_end_margin = 20.0
						mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					else:
						mmi.visible = true
						mmi.multimesh.visible_instance_count = -1
						mmi.visibility_range_end = 360.0 if is_ultra else 270.0
						mmi.visibility_range_end_margin = 30.0 if is_ultra else 20.0
						mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				else:
					mmi.visibility_range_end = 130.0 if is_low else (200.0 if is_med else (380.0 if is_ultra else 290.0))
					mmi.visibility_range_end_margin = 20.0
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

				if is_tree_chunk or is_bush_chunk:
					if not mmi.has_meta("orig_std_tree_mesh"):
						mmi.set_meta("orig_std_tree_mesh", mmi.multimesh.mesh)
					var std_mesh: Mesh = mmi.get_meta("orig_std_tree_mesh") as Mesh
					if not mmi.has_meta("orig_surface_mats") and std_mesh != null:
						var orig_mats: Array = []
						for s in range(std_mesh.get_surface_count()):
							orig_mats.append(std_mesh.surface_get_material(s))
						mmi.set_meta("orig_surface_mats", orig_mats)

					var used_cosmo_mesh := false
					if is_ultra and is_tree_chunk and mmi.has_meta("phase3_ultra_mesh"):
						var p3_mesh := mmi.get_meta("phase3_ultra_mesh") as Mesh
						if p3_mesh != null:
							mmi.multimesh.mesh = p3_mesh
							used_cosmo_mesh = true
					elif is_tree_chunk and phase3_trees_will_replace:
						# UltraImpostorForest will immediately replace TreeChunk_* with Phase 3 glTF trees;
						# skip building redundant Cosmo procedural meshes on the initial Ultra pass.
						used_cosmo_mesh = true
					elif (is_ultra or is_high) and ultra_tree_lib_script != null:
						var tier_str := "Ultra" if is_ultra else "High"
						var u_mesh: ArrayMesh = ultra_tree_lib_script.get_tree_mesh_for_chunk(mmi.name, std_mesh, mmi.get_index(), tier_str) if is_tree_chunk else ultra_tree_lib_script.get_bush_mesh(std_mesh, mmi.get_index(), tier_str)
						if u_mesh != null:
							mmi.multimesh.mesh = u_mesh
							used_cosmo_mesh = true

					if not used_cosmo_mesh:
						if std_mesh != null and mmi.multimesh.mesh != std_mesh:
							mmi.multimesh.mesh = std_mesh
						var mesh := mmi.multimesh.mesh
						if mesh == null:
							continue
						var cached_mats: Array = mmi.get_meta("orig_surface_mats") if mmi.has_meta("orig_surface_mats") else []
						for s in range(mesh.get_surface_count()):
							var orig_m: Material = cached_mats[s] if s < cached_mats.size() else mesh.surface_get_material(s)
							var s_name := ""
							if mesh is ArrayMesh:
								s_name = (mesh as ArrayMesh).surface_get_name(s)
							if is_low:
								var low_m = _get_low_tree_material(orig_m, s_name, s)
								if low_m != null:
									mesh.surface_set_material(s, low_m)
							elif is_med:
								if orig_m != null:
									mesh.surface_set_material(s, orig_m)
							elif is_ultra:
								var ultra_m = _get_ultra_tree_material(orig_m, s_name, s)
								var target_m = ultra_m if ultra_m != null else orig_m
								if target_m != null:
									mesh.surface_set_material(s, target_m)
							else:
								var high_m = _get_realistic_tree_material(orig_m, s_name, s)
								var target_high = high_m if high_m != null else orig_m
								if target_high != null:
									mesh.surface_set_material(s, target_high)

		elif n is DirectionalLight3D:
			if is_low:
				n.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				n.directional_shadow_max_distance = 180.0
				n.directional_shadow_blend_splits = false
				n.directional_shadow_split_1 = 0.15
				n.shadow_bias = 0.04
				n.shadow_normal_bias = 2.0
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			elif is_med:
				n.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if is_mobile() else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				n.directional_shadow_max_distance = 240.0 if is_mobile() else 420.0
				n.directional_shadow_blend_splits = true
				n.directional_shadow_split_1 = 0.045
				n.directional_shadow_split_2 = 0.14
				n.directional_shadow_split_3 = 0.38
				n.shadow_bias = 0.03
				n.shadow_normal_bias = 2.0
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
			elif is_ultra:
				n.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				n.directional_shadow_max_distance = 540.0
				n.directional_shadow_blend_splits = true
				n.directional_shadow_split_1 = 0.022
				n.directional_shadow_split_2 = 0.088
				n.directional_shadow_split_3 = 0.28
				n.directional_shadow_fade_start = 0.9
				n.shadow_bias = 0.014
				n.shadow_normal_bias = 1.15
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
			else:
				n.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				n.directional_shadow_max_distance = 550.0
				n.directional_shadow_blend_splits = true
				n.directional_shadow_split_1 = 0.025
				n.directional_shadow_split_2 = 0.10
				n.directional_shadow_split_3 = 0.32
				n.shadow_bias = 0.018
				n.shadow_normal_bias = 1.6
				RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)

		elif n is WorldEnvironment and n.environment != null:
			if n.environment.sky != null:
				var want_inc: bool = (is_high or is_ultra)
				if want_inc:
					n.environment.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
					n.environment.sky.radiance_size = Sky.RADIANCE_SIZE_512 if is_ultra else Sky.RADIANCE_SIZE_256
				else:
					n.environment.sky.radiance_size = Sky.RADIANCE_SIZE_256
					n.environment.sky.process_mode = Sky.PROCESS_MODE_REALTIME
			if is_low:
				n.environment.ssao_enabled = false
				n.environment.ssil_enabled = false
				n.environment.ssr_enabled = false
				n.environment.glow_enabled = false
				n.environment.fog_enabled = false
			elif is_med:
				n.environment.ssao_enabled = not is_mobile()
				n.environment.ssil_enabled = false
				n.environment.ssao_radius = 1.8
				n.environment.ssao_intensity = 1.0
				n.environment.ssr_enabled = false
				n.environment.glow_enabled = true
				n.environment.fog_enabled = false
			elif is_ultra:
				n.environment.ssao_enabled = true
				n.environment.ssao_radius = 1.25
				n.environment.ssao_intensity = 1.12
				n.environment.ssao_power = 1.35
				n.environment.ssao_detail = 0.65
				n.environment.ssao_horizon = 0.06
				n.environment.ssao_light_affect = 0.08
				n.environment.ssil_enabled = true
				n.environment.ssil_radius = 4.5
				n.environment.ssil_intensity = 1.15
				n.environment.glow_enabled = true
				n.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
				n.environment.ambient_light_sky_contribution = 0.78
				n.environment.ambient_light_energy = 0.44
				n.environment.ambient_light_color = Color(0.68, 0.82, 0.98)
				if ClassDB.class_has_enum("Environment", "ToneMapper") and "TONE_MAPPER_AGX" in ClassDB.class_get_enum_constants("Environment", "ToneMapper"):
					n.environment.tonemap_mode = 3 as Environment.ToneMapper
				else:
					n.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
				n.environment.tonemap_white = 7.2
				n.environment.tonemap_exposure = 1.12
				n.environment.adjustment_enabled = true
				n.environment.adjustment_contrast = 1.02
				n.environment.adjustment_saturation = 1.02
				n.environment.adjustment_brightness = 1.00
			else:
				n.environment.ssao_enabled = true
				n.environment.ssil_enabled = false
				n.environment.ssao_radius = 1.35
				n.environment.ssao_intensity = 1.15
				n.environment.ssao_power = 1.45
				n.environment.ssao_detail = 0.55
				n.environment.ssao_horizon = 0.06
				n.environment.glow_enabled = true
				n.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
				n.environment.ambient_light_sky_contribution = 0.52
				n.environment.ambient_light_energy = 0.46
				n.environment.ambient_light_color = Color(0.68, 0.80, 0.94)
				n.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
				n.environment.tonemap_white = 6.0
				n.environment.tonemap_exposure = 1.02

		elif n.name == "ConsolidatedFoliageCollision" or n.name == "ConsolidatedCanopyArea":
			_apply_tier_collision_shapes(n, is_low, is_med, is_high)

		for child in n.get_children():
			stack.append(child)

	if (is_high or is_ultra) and not is_mobile():
		if ResourceLoader.exists("res://HighFidelity/Core/high_fidelity_builder.gd"):
			var builder_script = load("res://HighFidelity/Core/high_fidelity_builder.gd")
			if builder_script != null:
				if scene_root.is_inside_tree():
					var t := scene_root.get_tree()
					if t != null and t.root != null and scene_root != t.root and t.root.get_node_or_null("HighFidelityBuilder") != null:
						builder_script.remove_high_fidelity(t.root)
				builder_script.apply_high_fidelity(scene_root, quality)
	else:
		if ResourceLoader.exists("res://HighFidelity/Core/high_fidelity_builder.gd"):
			var builder_script = load("res://HighFidelity/Core/high_fidelity_builder.gd")
			if builder_script != null:
				builder_script.remove_high_fidelity(scene_root)
		# Ensure thick rough bushes and meshes are hidden on Low and Medium
		_hide_thick_rough_nodes(scene_root)
		if ResourceLoader.exists("res://HighFidelity/Terrain/ultra_course_enhancer.gd"):
			var uce_df = load("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
			if uce_df != null and uce_df.has_method("ensure_desert_rough_flora"):
				if is_med and not is_driving_range_node(scene_root) and _get_desert_biome_weight(scene_root) > 0.5:
					uce_df.ensure_desert_rough_flora(scene_root, true, false, quality)
				else:
					uce_df.ensure_desert_rough_flora(scene_root, false, false, quality)

	if _get_desert_biome_weight(scene_root) > 0.5:
		_apply_desert_bush_tint(scene_root)

	if not is_ultra:
		_hide_ultra_only_nodes(scene_root)

	_apply_deep_rough_blades(scene_root, is_med)

	# Update teebox markers vibrancy if present in scene
	if ResourceLoader.exists("res://Courses/Range/teebox_marker_builder.gd"):
		var tmb = load("res://Courses/Range/teebox_marker_builder.gd")
		if tmb != null and tmb.has_method("apply_graphics_quality_to_markers"):
			tmb.apply_graphics_quality_to_markers(scene_root, is_low, quality)

	# Update 3D golf flags realism and wind waving if present in scene
	if ResourceLoader.exists("res://Courses/Range/flag_builder.gd"):
		var fb = load("res://Courses/Range/flag_builder.gd")
		if fb != null and fb.has_method("apply_graphics_quality_to_flags"):
			fb.apply_graphics_quality_to_flags(scene_root, quality)

	# Ensure grass/reeds around water hazards are hidden on Low quality
	_apply_shoreline_reeds_visibility(scene_root, not is_low)
	scene_root.set_meta("applied_graphics_quality", quality)



static var _low_tree_materials: Dictionary = {}

static func _apply_tier_collision_shapes(container: Node, is_low: bool, is_med: bool, is_high: bool = false) -> void:
	for col in container.get_children():
		if col is CollisionShape3D and col.has_meta("foliage_tier"):
			var tier: int = col.get_meta("foliage_tier")
			if is_low:
				col.disabled = (tier > 0)
			elif is_med:
				col.disabled = (tier > 1)
			elif is_high:
				col.disabled = (tier > 2)
			else:
				col.disabled = false


static func _hide_ultra_only_nodes(scene_root: Node) -> void:
	if scene_root == null:
		return
	for n_name in ["UltraWildflowersAndCrests", "UltraDistantMountains", "UltraBunkers", "UltraRockOutcrops", "UltraForestUnderstory", "UltraBunkerLipGrass", "UltraBankFlora", "UltraImpostorForest", "UltraRegionalImpostorForest", "UltraHeroClubhouses", "UltraParkingLots", "UltraHilltopBuildings", "UltraNeighborhoodInfill", "UltraCourseProps", "UltraAmbientLife", "UltraFlagshipRange", "UltraPracticeEnhancer"]:
		var found := scene_root.find_children(n_name, "Node3D", true, false)
		for nd in found:
			(nd as Node3D).visible = false
		var direct := scene_root.get_node_or_null(n_name) as Node3D
		if direct != null:
			direct.visible = false
	if ResourceLoader.exists("res://HighFidelity/Terrain/ultra_course_enhancer.gd"):
		var uce = load("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
		if uce != null:
			uce.apply_ultra_horizon_skirt(scene_root, false)
			uce.apply_ultra_water_and_reeds(scene_root, false)


static var _ultra_cart_path_mat: ShaderMaterial = null
static var _ultra_cart_path_mats: Dictionary = {}
static var _ultra_building_mat: ShaderMaterial = null
static var _ultra_road_shader: Shader = null


static func _get_ultra_cart_path_material(path_style: int = 0) -> ShaderMaterial:
	var clamped_style := clampi(path_style, 0, 2)
	if clamped_style == 0 and _ultra_cart_path_mat != null:
		return _ultra_cart_path_mat
	if _ultra_cart_path_mats.has(clamped_style):
		return _ultra_cart_path_mats[clamped_style] as ShaderMaterial
	if ResourceLoader.exists("res://Courses/Environments/shaders/cart_path_ultra.gdshader"):
		var mat := ShaderMaterial.new()
		mat.shader = load("res://Courses/Environments/shaders/cart_path_ultra.gdshader") as Shader
		if ResourceLoader.exists("res://Courses/Textures/sand_albedo.png"):
			mat.set_shader_parameter("tex_sand", load("res://Courses/Textures/sand_albedo.png"))
		if ResourceLoader.exists("res://Courses/Textures/sand_normal.png"):
			mat.set_shader_parameter("normal_sand", load("res://Courses/Textures/sand_normal.png"))
		bind_ultra_noise_luts(mat)
		var pack_script = load("res://Utils/DLC/ultra_pack_manager.gd") if not is_mobile() else null
		if pack_script != null and bool(pack_script.is_pack_mounted()):
			var conc: Dictionary = pack_script.load_pbr_material_set("cart_path_concrete")
			if not conc.is_empty():
				mat.set_shader_parameter("tex_concrete", conc["albedo"])
				mat.set_shader_parameter("normal_concrete", conc["normal"])
				mat.set_shader_parameter("orm_concrete", conc["orm"])
				mat.set_shader_parameter("has_concrete_pack", true)
			var asp: Dictionary = pack_script.load_pbr_material_set("asphalt_granite_path")
			if not asp.is_empty():
				mat.set_shader_parameter("tex_asphalt", asp["albedo"])
				mat.set_shader_parameter("normal_asphalt", asp["normal"])
				mat.set_shader_parameter("orm_asphalt", asp["orm"])
				mat.set_shader_parameter("has_asphalt_pack", true)
			var grv: Dictionary = pack_script.load_pbr_material_set("cart_path_gravel")
			if not grv.is_empty():
				mat.set_shader_parameter("tex_sand", grv["albedo"])
				mat.set_shader_parameter("normal_sand", grv["normal"])
		mat.set_shader_parameter("path_style", clamped_style)
		_ultra_cart_path_mats[clamped_style] = mat
		if clamped_style == 0:
			_ultra_cart_path_mat = mat
		return mat
	return null


static func get_ultra_building_material() -> ShaderMaterial:
	return _get_ultra_building_material()


static func _get_ultra_building_material() -> ShaderMaterial:
	if _ultra_building_mat != null:
		return _ultra_building_mat
	if ResourceLoader.exists("res://Courses/Environments/shaders/building_ultra.gdshader"):
		var mat := ShaderMaterial.new()
		mat.shader = load("res://Courses/Environments/shaders/building_ultra.gdshader") as Shader
		if not is_mobile():
			var arch_slots := {
				"brick": "res://UltraAssets/materials/arch_brick_wall",
				"stone": "res://UltraAssets/materials/arch_stone_wall",
				"siding": "res://UltraAssets/materials/arch_wood_siding",
				"stucco": "res://UltraAssets/materials/arch_stucco",
				"roof": "res://UltraAssets/materials/arch_roof_slates",
				"clay_roof": "res://UltraAssets/materials/arch_clay_roof",
				"concrete": "res://UltraAssets/materials/cart_path_concrete",
			}
			var loaded_slots := 0
			for slot in arch_slots.keys():
				var base_dir: String = arch_slots[slot]
				var alb_p := base_dir + "/albedo.png"
				var nrm_p := base_dir + "/normal.png"
				var orm_p := base_dir + "/orm.png"
				if ResourceLoader.exists(alb_p) and ResourceLoader.exists(nrm_p) and ResourceLoader.exists(orm_p):
					var alb_t := load(alb_p) as Texture2D
					var nrm_t := load(nrm_p) as Texture2D
					var orm_t := load(orm_p) as Texture2D
					if alb_t != null and nrm_t != null and orm_t != null:
						mat.set_shader_parameter("tex_" + slot, alb_t)
						mat.set_shader_parameter("normal_" + slot, nrm_t)
						mat.set_shader_parameter("orm_" + slot, orm_t)
						loaded_slots += 1
			mat.set_shader_parameter("has_arch_pack", loaded_slots >= 5)
		_ultra_building_mat = mat
	return _ultra_building_mat


static func _apply_ultra_building_instance_params(mi: MeshInstance3D) -> void:
	if mi == null:
		return
	var n_lower := mi.name.to_lower()
	var parent := mi.get_parent()
	var btype := str(mi.get_meta("building_type", parent.get_meta("building_type", "") if parent != null else "")).to_lower()
	var kind := 0.0
	if mi.is_in_group("clubhouses") or (parent != null and parent.is_in_group("clubhouses")) or n_lower.begins_with("clubhouse_") or btype == "clubhouse":
		kind = 3.0
	elif mi.is_in_group("hilltop_buildings") or bool(mi.get_meta("is_hilltop_building", false)):
		kind = 4.0
	elif mi.is_in_group("houses") or (parent != null and parent.is_in_group("houses")) or n_lower.begins_with("house_") or btype == "house":
		kind = 1.0
	elif mi.is_in_group("business_buildings") or (parent != null and parent.is_in_group("business_buildings")) or n_lower.begins_with("building_") or n_lower.begins_with("business_") or n_lower.begins_with("commercial_") or btype == "building":
		kind = 2.0

	var w_center := mi.global_position if mi.is_inside_tree() else mi.position
	var b_size := Vector3(12.0, 6.0, 12.0)
	if mi.mesh != null:
		var aabb := mi.mesh.get_aabb()
		var xf := mi.global_transform if mi.is_inside_tree() else mi.transform
		w_center = xf * (aabb.position + aabb.size * 0.5)
		b_size = Vector3(maxf(aabb.size.x, 1.0), maxf(aabb.size.y, 1.0), maxf(aabb.size.z, 1.0))

	var seed_raw := sin(w_center.x * 12.9898 + w_center.z * 78.233 + b_size.x * 37.719 + b_size.z * 17.13) * 43758.5453
	var bld_seed := fposmod(absf(seed_raw), 1.0)
	mi.set_instance_shader_parameter("inst_bld_seed", bld_seed)
	mi.set_instance_shader_parameter("inst_bld_kind", kind)
	mi.set_instance_shader_parameter("inst_bld_center", w_center)
	mi.set_instance_shader_parameter("inst_bld_size", b_size)


static func _create_ultra_road_material(orig_mat: Material) -> ShaderMaterial:
	if _ultra_road_shader == null and ResourceLoader.exists("res://Courses/Environments/shaders/road_ultra.gdshader"):
		_ultra_road_shader = load("res://Courses/Environments/shaders/road_ultra.gdshader") as Shader
	if _ultra_road_shader == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = _ultra_road_shader
	if orig_mat is ShaderMaterial:
		var sm := orig_mat as ShaderMaterial
		for k in ["road_half_width", "edge_line_offset", "line_width", "dash_length", "dash_gap", "double_yellow"]:
			var v = sm.get_shader_parameter(k)
			if v != null:
				mat.set_shader_parameter(k, v)
	return mat

static func _apply_shoreline_reeds_visibility(scene_root: Node, visible: bool) -> void:
	if scene_root == null:
		return
	var root_reeds := scene_root.get_node_or_null("ShorelineReedsMultiMesh") as Node3D
	if root_reeds != null:
		root_reeds.visible = visible
	for child in scene_root.find_children("*ShorelineReeds*", "Node3D", true, false):
		(child as Node3D).visible = visible

## Thick rough real 3D grass blades only exist in High graphic setting (via HighFidelityBuilder).
## On Medium, Low, or mobile, thick rough blade nodes must not exist.
static func _apply_deep_rough_blades(scene_root: Node, _is_med: bool) -> void:
	const NODE_NAME := "DeepRoughGrassMedium"
	for existing in scene_root.find_children(NODE_NAME, "Node", true, false):
		if existing.get_parent() != null:
			existing.get_parent().remove_child(existing)
		existing.queue_free()
	var direct := scene_root.get_node_or_null(NODE_NAME)
	if direct != null:
		scene_root.remove_child(direct)
		direct.queue_free()


static func _hide_thick_rough_nodes(scene_root: Node) -> void:
	if scene_root == null:
		return
	for n in scene_root.find_children("ThickRough*", "Node3D", true, false):
		(n as Node3D).visible = false
	for child in scene_root.get_children():
		if child is Node3D and (child.name.begins_with("ThickRough_") or child.name.begins_with("ThickRoughBush")):
			child.visible = false


static func _set_terrain_has_deep_rough_map(n: MeshInstance3D, enabled: bool, deep_tex: Texture2D = null) -> void:
	if n == null:
		return
	var mats: Array[ShaderMaterial] = []
	if n.material_override is ShaderMaterial:
		mats.append(n.material_override as ShaderMaterial)
	if n.mesh != null:
		for s in range(n.mesh.get_surface_count()):
			var som = n.get_surface_override_material(s)
			if som is ShaderMaterial and not mats.has(som):
				mats.append(som as ShaderMaterial)
			var sm = n.mesh.surface_get_material(s)
			if sm is ShaderMaterial and not mats.has(sm):
				mats.append(sm as ShaderMaterial)
	for m in mats:
		if deep_tex != null:
			m.set_shader_parameter("deep_rough_map", deep_tex)
		elif n.has_meta("deep_rough_map"):
			m.set_shader_parameter("deep_rough_map", n.get_meta("deep_rough_map"))
		m.set_shader_parameter("has_deep_rough_map", enabled)

static var _low_tree_textures: Dictionary = {}
static var _foliage_low_shader: Shader = null
static var _trunk_low_shader: Shader = null

static func _get_low_tree_material(orig_mat: Material, surface_name: String, surface_idx: int = 0) -> Material:
	var s_lower = surface_name.to_lower()
	var orig_path = ""
	var albedo_tex: Texture2D = null

	if orig_mat != null:
		orig_path = orig_mat.resource_path.to_lower()
		if orig_mat is BaseMaterial3D:
			albedo_tex = (orig_mat as BaseMaterial3D).albedo_texture
		elif orig_mat is ShaderMaterial:
			var tex = (orig_mat as ShaderMaterial).get_shader_parameter("texture_albedo")
			if tex is Texture2D:
				albedo_tex = tex

	var tex_path = albedo_tex.resource_path.to_lower() if albedo_tex != null else ""
	var is_trunk = (surface_idx == 0) or s_lower.contains("trunk") or s_lower.contains("bark") or tex_path.contains("bark")
	if tex_path.contains("branch") or tex_path.contains("leaf") or tex_path.contains("clover") or tex_path.contains("shrub") or tex_path.contains("hedge"):
		is_trunk = false

	var cache_key = "%d_%s_%s_%s" % [surface_idx, s_lower, orig_path, tex_path]
	if _low_tree_materials.has(cache_key):
		return _low_tree_materials[cache_key]

	if _foliage_low_shader == null and ResourceLoader.exists("res://Courses/Environments/shaders/foliage_low.gdshader"):
		_foliage_low_shader = load("res://Courses/Environments/shaders/foliage_low.gdshader") as Shader
	if _trunk_low_shader == null and ResourceLoader.exists("res://Courses/Environments/shaders/trunk_low.gdshader"):
		_trunk_low_shader = load("res://Courses/Environments/shaders/trunk_low.gdshader") as Shader

	var combined_sig = (s_lower + " " + orig_path + " " + tex_path).to_lower()

	if is_trunk:
		# Trunk: clean stylized wood tone with 2-step cel shading, zero photographic noise
		var wood_color := Color(0.36, 0.24, 0.15)
		var wood_shadow := Color(0.23, 0.14, 0.09)

		if combined_sig.contains("birch"):
			wood_color = Color(0.86, 0.84, 0.80)
			wood_shadow = Color(0.66, 0.63, 0.58)
		elif combined_sig.contains("pine"):
			wood_color = Color(0.44, 0.27, 0.16)
			wood_shadow = Color(0.28, 0.16, 0.10)
		elif combined_sig.contains("willow"):
			wood_color = Color(0.40, 0.32, 0.22)
			wood_shadow = Color(0.26, 0.20, 0.13)

		if _trunk_low_shader != null:
			var sm = ShaderMaterial.new()
			sm.shader = _trunk_low_shader
			sm.set_shader_parameter("wood_color", wood_color)
			sm.set_shader_parameter("wood_shadow_color", wood_shadow)
			_low_tree_materials[cache_key] = sm
			return sm
		else:
			var low_m = StandardMaterial3D.new()
			low_m.albedo_color = wood_color
			low_m.roughness = 1.0
			low_m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			low_m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
			_low_tree_materials[cache_key] = low_m
			return low_m
	else:
		# Foliage / Leaves: stylized cartoon leaf cutout with 3-tone cel posterization
		var foliage_color := Color(0.28, 0.62, 0.24) # Rich parkland summer green

		if combined_sig.contains("autumn-gold") or combined_sig.contains("gold"):
			foliage_color = Color(0.95, 0.72, 0.16)
		elif combined_sig.contains("autumn-red") or combined_sig.contains("red"):
			foliage_color = Color(0.85, 0.22, 0.14)
		elif combined_sig.contains("blossom"):
			foliage_color = Color(0.98, 0.78, 0.85)
		elif combined_sig.contains("pine") or combined_sig.contains("branch-2"):
			foliage_color = Color(0.18, 0.38, 0.20)
		elif combined_sig.contains("birch") or combined_sig.contains("branch-1"):
			foliage_color = Color(0.40, 0.72, 0.25)
		elif combined_sig.contains("willow"):
			foliage_color = Color(0.48, 0.68, 0.22)

		if albedo_tex == null:
			if ResourceLoader.exists("res://addons/shapespark-low-poly-exterior-plants/textures/branch-01.png"):
				albedo_tex = load("res://addons/shapespark-low-poly-exterior-plants/textures/branch-01.png") as Texture2D

		if _foliage_low_shader != null:
			var sm = ShaderMaterial.new()
			sm.shader = _foliage_low_shader
			sm.set_shader_parameter("albedo_color", foliage_color)
			if albedo_tex != null:
				sm.set_shader_parameter("texture_albedo", albedo_tex)
			_low_tree_materials[cache_key] = sm
			return sm
		else:
			var low_m = StandardMaterial3D.new()
			if albedo_tex != null:
				low_m.albedo_texture = albedo_tex
			low_m.albedo_color = foliage_color
			low_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			low_m.alpha_scissor_threshold = 0.45
			low_m.cull_mode = BaseMaterial3D.CULL_DISABLED
			low_m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
			low_m.roughness = 1.0
			low_m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			_low_tree_materials[cache_key] = low_m
			return low_m


static func _create_high_quality_range_turf() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if ResourceLoader.exists("res://Courses/Environments/shaders/driving_range_turf.gdshader"):
		mat.shader = load("res://Courses/Environments/shaders/driving_range_turf.gdshader") as Shader
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/albedo.png"):
			mat.set_shader_parameter("tex_fairway", load("res://Courses/Environments/grass-fairway/albedo.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/normal.png"):
			mat.set_shader_parameter("normal_fairway", load("res://Courses/Environments/grass-fairway/normal.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/ao.png"):
			mat.set_shader_parameter("ao_fairway", load("res://Courses/Environments/grass-fairway/ao.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/roughness.png"):
			mat.set_shader_parameter("roughness_fairway", load("res://Courses/Environments/grass-fairway/roughness.png"))

		if ResourceLoader.exists("res://Courses/Environments/grass-rough/albedo.png"):
			mat.set_shader_parameter("tex_rough", load("res://Courses/Environments/grass-rough/albedo.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-rough/normal.png"):
			mat.set_shader_parameter("normal_rough", load("res://Courses/Environments/grass-rough/normal.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-rough/ao.png"):
			mat.set_shader_parameter("ao_rough", load("res://Courses/Environments/grass-rough/ao.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-rough/roughness.png"):
			mat.set_shader_parameter("roughness_rough", load("res://Courses/Environments/grass-rough/roughness.png"))

		mat.set_shader_parameter("corridor_half_width", 26.0)
		mat.set_shader_parameter("blend_margin", 0.85)
		mat.set_shader_parameter("tee_start_x", -12.0)
		mat.set_shader_parameter("tee_blend_x", 4.0)
		mat.set_shader_parameter("max_range_dist", 320.04)
		mat.set_shader_parameter("uv_scale_fairway", 0.12)
		mat.set_shader_parameter("uv_scale_rough", 0.08)
		mat.set_shader_parameter("normal_depth", 0.65)
		mat.set_shader_parameter("stripe_strength", 0.70)
	return mat


static func _create_realistic_range_turf() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if ResourceLoader.exists("res://Courses/Environments/shaders/driving_range_turf_realistic.gdshader"):
		mat.shader = load("res://Courses/Environments/shaders/driving_range_turf_realistic.gdshader") as Shader
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/albedo.png"):
			mat.set_shader_parameter("tex_fairway", load("res://Courses/Environments/grass-fairway/albedo.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/normal.png"):
			mat.set_shader_parameter("normal_fairway", load("res://Courses/Environments/grass-fairway/normal.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/ao.png"):
			mat.set_shader_parameter("ao_fairway", load("res://Courses/Environments/grass-fairway/ao.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-fairway/roughness.png"):
			mat.set_shader_parameter("roughness_fairway", load("res://Courses/Environments/grass-fairway/roughness.png"))

		if ResourceLoader.exists("res://Courses/Environments/grass-rough/albedo.png"):
			mat.set_shader_parameter("tex_rough", load("res://Courses/Environments/grass-rough/albedo.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-rough/normal.png"):
			mat.set_shader_parameter("normal_rough", load("res://Courses/Environments/grass-rough/normal.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-rough/ao.png"):
			mat.set_shader_parameter("ao_rough", load("res://Courses/Environments/grass-rough/ao.png"))
		if ResourceLoader.exists("res://Courses/Environments/grass-rough/roughness.png"):
			mat.set_shader_parameter("roughness_rough", load("res://Courses/Environments/grass-rough/roughness.png"))

		mat.set_shader_parameter("corridor_half_width", 26.0)
		mat.set_shader_parameter("blend_margin", 0.85)
		mat.set_shader_parameter("tee_start_x", -12.0)
		mat.set_shader_parameter("tee_blend_x", 4.0)
		mat.set_shader_parameter("max_range_dist", 320.04)
		mat.set_shader_parameter("uv_scale_fairway", 0.12)
		mat.set_shader_parameter("uv_scale_rough", 0.08)
		mat.set_shader_parameter("normal_depth", 0.95)
		mat.set_shader_parameter("stripe_strength", 0.70)
	elif ResourceLoader.exists("res://Courses/Environments/shaders/driving_range_turf.gdshader"):
		return _create_high_quality_range_turf()
	return mat


static func _create_ultra_range_turf() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	if ResourceLoader.exists("res://Courses/Environments/shaders/driving_range_turf_ultra.gdshader"):
		mat.shader = load("res://Courses/Environments/shaders/driving_range_turf_ultra.gdshader") as Shader
		var high_dir := "res://Courses/Environments/high/"
		if ResourceLoader.exists(high_dir + "grass_fairway_albedo.png"):
			mat.set_shader_parameter("tex_fairway", load(high_dir + "grass_fairway_albedo.png"))
		elif ResourceLoader.exists("res://Courses/Environments/grass-fairway/albedo.png"):
			mat.set_shader_parameter("tex_fairway", load("res://Courses/Environments/grass-fairway/albedo.png"))
		if ResourceLoader.exists(high_dir + "grass_fairway_normal.png"):
			mat.set_shader_parameter("normal_fairway", load(high_dir + "grass_fairway_normal.png"))
		elif ResourceLoader.exists("res://Courses/Environments/grass-fairway/normal.png"):
			mat.set_shader_parameter("normal_fairway", load("res://Courses/Environments/grass-fairway/normal.png"))

		if ResourceLoader.exists(high_dir + "grass_rough_albedo.png"):
			mat.set_shader_parameter("tex_rough", load(high_dir + "grass_rough_albedo.png"))
		elif ResourceLoader.exists("res://Courses/Environments/grass-rough/albedo.png"):
			mat.set_shader_parameter("tex_rough", load("res://Courses/Environments/grass-rough/albedo.png"))
		if ResourceLoader.exists(high_dir + "grass_rough_normal.png"):
			mat.set_shader_parameter("normal_rough", load(high_dir + "grass_rough_normal.png"))
		elif ResourceLoader.exists("res://Courses/Environments/grass-rough/normal.png"):
			mat.set_shader_parameter("normal_rough", load("res://Courses/Environments/grass-rough/normal.png"))
		return mat
	return _create_realistic_range_turf()


static var _ultra_terrain_shader: Shader = null
static var _ultra_lut_macro: Texture2D = null
static var _ultra_lut_detail: Texture2D = null
static var _ultra_lut_hex: Texture2D = null


static func bind_ultra_noise_luts(mat: ShaderMaterial) -> void:
	if mat == null:
		return
	if _ultra_lut_macro == null and ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_macro_lut.png"):
		_ultra_lut_macro = load("res://Courses/Environments/ultra/luts/noise_macro_lut.png") as Texture2D
	if _ultra_lut_detail == null and ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_detail_lut.png"):
		_ultra_lut_detail = load("res://Courses/Environments/ultra/luts/noise_detail_lut.png") as Texture2D
	if _ultra_lut_hex == null and ResourceLoader.exists("res://Courses/Environments/ultra/luts/hex_noise_lut.png"):
		_ultra_lut_hex = load("res://Courses/Environments/ultra/luts/hex_noise_lut.png") as Texture2D
	if _ultra_lut_macro != null:
		mat.set_shader_parameter("noise_macro_lut", _ultra_lut_macro)
	if _ultra_lut_detail != null:
		mat.set_shader_parameter("noise_detail_lut", _ultra_lut_detail)
	if _ultra_lut_hex != null:
		mat.set_shader_parameter("noise_hex_lut", _ultra_lut_hex)
		mat.set_shader_parameter("hex_noise_lut", _ultra_lut_hex)


static var _v2_sand_set_cache: Dictionary = {}


static func is_hyperreal_turf_sand_requested() -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if rs.settings.has("ultra_turf_sand_tier"):
				var val := str(rs.settings["ultra_turf_sand_tier"].value).to_lower()
				if val.contains("v1") or val.contains("classic"):
					return false
				return true
	return true


static func _load_v2_texture(res_path: String) -> Texture2D:
	if res_path.is_empty():
		return null
	if ResourceLoader.exists(res_path):
		var loaded := load(res_path) as Texture2D
		if loaded != null:
			return loaded
	var file_path := res_path
	if not FileAccess.file_exists(file_path):
		file_path = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(file_path):
		var img := Image.load_from_file(file_path)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


static func _load_v2_sand_set() -> Dictionary:
	if not _v2_sand_set_cache.is_empty():
		return _v2_sand_set_cache
	var base := "res://UltraAssets/materials_v2/bunker_raked_silica/"
	var alb := _load_v2_texture(base + "albedo.png")
	var nrm := _load_v2_texture(base + "normal.png")
	var orm := _load_v2_texture(base + "orm.png")
	if alb == null or nrm == null or orm == null:
		return {}
	_v2_sand_set_cache = {
		"albedo": alb,
		"normal": nrm,
		"orm": orm,
		"tile_size_m": 2.0,
		"pom_depth": 0.030,
	}
	return _v2_sand_set_cache


static func _multimesh_stride(mm: MultiMesh) -> int:
	return 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)


static func _multimesh_read_xf(mm: MultiMesh, buf: PackedFloat32Array, stride: int, idx: int) -> Transform3D:
	if buf.size() >= (idx + 1) * stride and stride >= 12:
		var bi := idx * stride
		var b := Basis(
			Vector3(buf[bi + 0], buf[bi + 4], buf[bi + 8]),
			Vector3(buf[bi + 1], buf[bi + 5], buf[bi + 9]),
			Vector3(buf[bi + 2], buf[bi + 6], buf[bi + 10])
		)
		return Transform3D(b, Vector3(buf[bi + 3], buf[bi + 7], buf[bi + 11]))
	return mm.get_instance_transform(idx)


static func _multimesh_write_xf(buf: PackedFloat32Array, stride: int, idx: int, xf: Transform3D) -> void:
	var bi := idx * stride
	buf[bi + 0] = xf.basis.x.x; buf[bi + 1] = xf.basis.y.x; buf[bi + 2] = xf.basis.z.x; buf[bi + 3] = xf.origin.x
	buf[bi + 4] = xf.basis.x.y; buf[bi + 5] = xf.basis.y.y; buf[bi + 6] = xf.basis.z.y; buf[bi + 7] = xf.origin.y
	buf[bi + 8] = xf.basis.x.z; buf[bi + 9] = xf.basis.y.z; buf[bi + 10] = xf.basis.z.z; buf[bi + 11] = xf.origin.z


static func _apply_desert_bush_tint(scene_root: Node) -> void:
	if scene_root == null:
		return
	var trb := scene_root.get_node_or_null("ThickRoughBushes")
	if trb == null or bool(trb.get_meta("desert_bush_tinted_v1", false)):
		return
	for ch in trb.get_children():
		if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).multimesh != null:
			var m := (ch as MultiMeshInstance3D).multimesh.mesh
			if m == null:
				continue
			for s in range(m.get_surface_count()):
				var sm := m.surface_get_material(s)
				if sm is StandardMaterial3D and not bool(sm.get_meta("desert_tinted", false)):
					var dm := sm.duplicate() as StandardMaterial3D
					var ac := dm.albedo_color
					dm.albedo_color = Color(clampf(ac.r * 0.72, 0.0, 1.0), clampf(ac.g * 0.68, 0.0, 1.0), clampf(ac.b * 0.44, 0.0, 1.0), ac.a)
					dm.set_meta("desert_tinted", true)
					m.surface_set_material(s, dm)
	trb.set_meta("desert_bush_tinted_v1", true)


static func _apply_desert_course_tree_thinning_and_scale(scene_root: Node, _is_ultra: bool) -> void:
	if scene_root == null or _get_desert_biome_weight(scene_root) <= 0.5:
		return
	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_container == null or bool(mm_container.get_meta("desert_trees_thinned_v1", false)):
		return

	var raw_tree_total := 0
	for child in mm_container.get_children():
		if child is MultiMeshInstance3D and child.name.to_lower().begins_with("treechunk") and (child as MultiMeshInstance3D).multimesh != null:
			if not child.name.to_lower().contains("willow"):
				raw_tree_total += (child as MultiMeshInstance3D).multimesh.instance_count
	if raw_tree_total <= 2600:
		mm_container.set_meta("desert_trees_thinned_v1", true)
		return

	var kept_cells := {}
	var thinned_any := false
	for child in mm_container.get_children():
		if not (child is MultiMeshInstance3D):
			continue
		var mmi := child as MultiMeshInstance3D
		if not mmi.name.to_lower().begins_with("treechunk") or mmi.multimesh == null or mmi.multimesh.instance_count <= 0:
			continue
		if mmi.name.to_lower().contains("willow"):
			continue
		var mm := mmi.multimesh
		var stride := _multimesh_stride(mm)
		var buf := mm.buffer
		var has_buf := buf.size() >= mm.instance_count * stride
		var kept_indices: Array[int] = []
		for ti in range(mm.instance_count):
			var xf := _multimesh_read_xf(mm, buf, stride, ti)
			var cell := Vector2i(int(floor(xf.origin.x / 24.0)), int(floor(xf.origin.z / 24.0)))
			var h := fposmod(sin(xf.origin.x * 12.9898 + xf.origin.z * 78.233) * 43758.5453, 1.0)
			if not kept_cells.has(cell) and h < 0.36:
				kept_cells[cell] = true
				kept_indices.append(ti)

		if kept_indices.size() == mm.instance_count:
			continue
		thinned_any = true
		if kept_indices.is_empty():
			mm.instance_count = 0
			mmi.visible = false
		else:
			if has_buf:
				var new_buf := PackedFloat32Array()
				new_buf.resize(kept_indices.size() * stride)
				for ki in range(kept_indices.size()):
					var src_off := kept_indices[ki] * stride
					var dst_off := ki * stride
					for fi in range(stride):
						new_buf[dst_off + fi] = buf[src_off + fi]
				mm.instance_count = kept_indices.size()
				mm.buffer = new_buf
			else:
				var kept_xforms: Array[Transform3D] = []
				var kept_colors: Array[Color] = []
				var kept_customs: Array[Color] = []
				for ti in kept_indices:
					kept_xforms.append(mm.get_instance_transform(ti))
					if mm.use_colors: kept_colors.append(mm.get_instance_color(ti))
					if mm.use_custom_data: kept_customs.append(mm.get_instance_custom_data(ti))
				mm.instance_count = kept_xforms.size()
				for ki in range(kept_xforms.size()):
					mm.set_instance_transform(ki, kept_xforms[ki])
					if mm.use_colors: mm.set_instance_color(ki, kept_colors[ki])
					if mm.use_custom_data: mm.set_instance_custom_data(ki, kept_customs[ki])
			mmi.visible = true

	mm_container.set_meta("desert_trees_thinned_v1", true)
	if thinned_any and ResourceLoader.exists("res://HighFidelity/Foliage/procedural_tree_generator.gd"):
		var col_body := scene_root.get_node_or_null("ConsolidatedFoliageCollision")
		if col_body != null:
			col_body.set_meta("trunk_collision_version", 0)
		var ptg = load("res://HighFidelity/Foliage/procedural_tree_generator.gd")
		if ptg != null and ptg.has_method("sync_consolidated_foliage_collision"):
			ptg.sync_consolidated_foliage_collision(scene_root, mm_container, false)


static func _get_desert_biome_weight(scene_root: Node, n: Node = null) -> float:
	var target := scene_root if scene_root != null else n
	while target != null and not target.has_meta("course_biome") and target.scene_file_path == "" and target.get_parent() != null and not (target.get_parent() is Window):
		target = target.get_parent()
	if target != null and ResourceLoader.exists("res://HighFidelity/Foliage/biome_classifier.gd"):
		var bc = load("res://HighFidelity/Foliage/biome_classifier.gd")
		if bc != null and bc.has_method("detect_course_biome"):
			if str(bc.detect_course_biome(target)) == "desert_canyon":
				return 1.0
	return 0.0


static func _get_biome_sand_tint(scene_root: Node) -> Color:
	var biome_id := "pnw_alpine"
	if scene_root != null and ResourceLoader.exists("res://HighFidelity/Foliage/biome_classifier.gd"):
		var bc = load("res://HighFidelity/Foliage/biome_classifier.gd")
		if bc != null and bc.has_method("detect_course_biome"):
			biome_id = str(bc.detect_course_biome(scene_root))
	match biome_id:
		"coastal_links":
			return Color(0.92, 0.85, 0.72)
		"desert_canyon":
			return Color(0.95, 0.82, 0.66)
		"boreal_nordic":
			return Color(0.96, 0.96, 0.94)
		_:
			return Color(1.00, 0.97, 0.91)


static func _bind_ultra_pbr_pack(mat: ShaderMaterial, scene_root: Node) -> void:
	if mat == null or is_mobile():
		return
	var use_v2 := is_hyperreal_turf_sand_requested()
	var sand_tint := _get_biome_sand_tint(scene_root)
	var desert_w := _get_desert_biome_weight(scene_root)
	mat.set_shader_parameter("hyperreal_turf_v2", 1.0 if use_v2 else 0.0)
	mat.set_shader_parameter("biome_sand_tint", sand_tint)
	mat.set_shader_parameter("desert_biome_weight", desert_w)

	var pack_script = load("res://Utils/DLC/ultra_pack_manager.gd")
	var pack_mounted := false
	if pack_script != null:
		pack_script.ensure_mounted_if_present()
		pack_mounted = bool(pack_script.is_pack_mounted())
	if not pack_mounted:
		mat.set_shader_parameter("has_orm_pack", false)
		mat.set_shader_parameter("has_collar_pack", false)
		mat.set_shader_parameter("has_fescue_pack", false)
		mat.set_shader_parameter("has_shoreline_pack", false)
	else:
		var core_map := {
			"green": "green_bentgrass",
			"fairway": "green_bentgrass" if use_v2 else "fairway_ryegrass",
			"rough": "deep_meadow_grass" if use_v2 else "collar_fringe",
			"bunker": "bunker_silica_white",
			"mulch": "pine_straw_duff",
		}
		var core_loaded := 0
		for slot in core_map.keys():
			var pset: Dictionary = {}
			if slot == "bunker" and use_v2:
				pset = _load_v2_sand_set()
			if pset.is_empty():
				pset = pack_script.load_pbr_material_set(core_map[slot])
			if pset.is_empty() and slot == "rough" and use_v2:
				pset = pack_script.load_pbr_material_set("collar_fringe")
			if pset.is_empty():
				continue
			mat.set_shader_parameter("tex_" + slot, pset["albedo"])
			mat.set_shader_parameter("normal_" + slot, pset["normal"])
			mat.set_shader_parameter("orm_" + slot, pset["orm"])
			var tile_m := maxf(float(pset["tile_size_m"]), 0.5)
			if slot == "fairway" and use_v2:
				mat.set_shader_parameter("uv_scale_fairway", clampf(1.0 / 2.1, 0.05, 1.0))
			else:
				mat.set_shader_parameter("uv_scale_" + slot, clampf(1.0 / tile_m, 0.05, 1.0))
			if slot == "bunker":
				mat.set_shader_parameter("pom_depth_bunker", float(pset["pom_depth"]))
			elif slot == "mulch":
				mat.set_shader_parameter("pom_depth_mulch", float(pset["pom_depth"]))
			core_loaded += 1
		mat.set_shader_parameter("has_orm_pack", core_loaded >= 4)

		for extra in [
			["collar", "collar_fringe"],
			["fescue", "native_fescue"],
			["shoreline", "wet_pond_silt"],
		]:
			var slot: String = extra[0]
			var sid: String = extra[1]
			var ep: Dictionary = pack_script.load_pbr_material_set(sid)
			if not ep.is_empty():
				mat.set_shader_parameter("tex_" + slot, ep["albedo"])
				mat.set_shader_parameter("normal_" + slot, ep["normal"])
				mat.set_shader_parameter("orm_" + slot, ep["orm"])
				mat.set_shader_parameter("uv_scale_" + slot, clampf(1.0 / maxf(float(ep["tile_size_m"]), 0.5), 0.05, 1.0))
				mat.set_shader_parameter("has_%s_pack" % slot, true)
			else:
				mat.set_shader_parameter("has_%s_pack" % slot, false)

		var rock_p: Dictionary = pack_script.load_pbr_material_set("riprap_cliff_rock")
		if not rock_p.is_empty():
			mat.set_shader_parameter("tex_rock", rock_p["albedo"])
			mat.set_shader_parameter("normal_rock", rock_p["normal"])
			mat.set_shader_parameter("has_rock_tex", true)

	# Upgrade any Phase 1 BunkerLipStrips in the scene with smooth 360° SDF-locked v2 geometry, LUTs & 4K PBR
	if scene_root != null:
		if ResourceLoader.exists("res://HighFidelity/Terrain/ultra_course_enhancer.gd"):
			var uce_lip = load("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
			if uce_lip != null and uce_lip.has_method("upgrade_bunker_lip_strips_v2"):
				uce_lip.call("upgrade_bunker_lip_strips_v2", scene_root, use_v2)
		var loam: Dictionary = pack_script.load_pbr_material_set("bunker_lip_loam") if pack_mounted else {}
		var turf: Dictionary = pack_script.load_pbr_material_set("deep_meadow_grass" if use_v2 else "collar_fringe") if pack_mounted else {}
		var lips_root := scene_root.get_node_or_null("BunkerLipStrips")
		if lips_root != null:
			for ch in lips_root.get_children():
				var mi := ch as MeshInstance3D
				if mi == null or mi.mesh == null or mi.mesh.get_surface_count() == 0:
					continue
				var lm := (mi.material_override if mi.material_override is ShaderMaterial else mi.mesh.surface_get_material(0)) as ShaderMaterial
				if lm == null or lm.shader == null or not lm.shader.resource_path.ends_with("bunker_lip_ultra.gdshader"):
					continue
				bind_ultra_noise_luts(lm)
				lm.set_shader_parameter("hyperreal_turf_v2", 1.0 if use_v2 else 0.0)
				lm.set_shader_parameter("biome_sand_tint", sand_tint)
				if not loam.is_empty():
					lm.set_shader_parameter("tex_soil", loam["albedo"])
					lm.set_shader_parameter("normal_soil", loam["normal"])
					lm.set_shader_parameter("orm_soil", loam["orm"])
					lm.set_shader_parameter("has_orm_soil", true)
					lm.set_shader_parameter("pom_depth_soil", float(loam["pom_depth"]))
				if not turf.is_empty():
					lm.set_shader_parameter("tex_turf", turf["albedo"])
					lm.set_shader_parameter("normal_turf", turf["normal"])

static func _create_ultra_terrain_material(base_m: ShaderMaterial, n: MeshInstance3D = null, scene_root: Node = null) -> ShaderMaterial:
	if _ultra_terrain_shader == null and ResourceLoader.exists("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader"):
		_ultra_terrain_shader = load("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader") as Shader
	if _ultra_terrain_shader == null:
		return _create_realistic_terrain_material(base_m, n, scene_root)

	var base_copy := _create_realistic_terrain_material(base_m, n, scene_root)
	var mat := ShaderMaterial.new()
	mat.shader = _ultra_terrain_shader
	var desert_w := _get_desert_biome_weight(scene_root, n)
	mat.set_shader_parameter("desert_biome_weight", desert_w)
	if desert_w > 0.5 and ResourceLoader.exists("res://HighFidelity/Foliage/biome_classifier.gd"):
		var bc_u = load("res://HighFidelity/Foliage/biome_classifier.gd")
		if bc_u != null and bc_u.has_method("get_profile"):
			var dbp: Dictionary = bc_u.get_profile("desert_canyon")
			if dbp.has("dem_forest_dark"):
				mat.set_shader_parameter("edge_forest_dark", dbp["dem_forest_dark"])
				mat.set_shader_parameter("edge_forest_mid", dbp["dem_forest_mid"])
				mat.set_shader_parameter("edge_meadow_col", dbp["dem_meadow"])
	if base_copy != null:
		var transfer_keys := [
			"splat_map", "terrain_ao_map", "deep_rough_map", "has_deep_rough_map",
			"tex_rough", "tex_green", "tex_fairway", "tex_bunker", "tex_mulch",
			"normal_rough", "normal_green", "normal_fairway", "normal_bunker", "normal_mulch",
			"ao_rough", "ao_green", "ao_fairway", "ao_bunker", "ao_mulch",
			"roughness_tex_rough", "roughness_tex_green", "roughness_tex_fairway", "roughness_tex_bunker", "roughness_tex_mulch",
			"height_rough", "height_green", "height_fairway", "height_bunker", "height_mulch",
			"uv_scale_rough", "uv_scale_green", "uv_scale_fairway", "uv_scale_bunker", "uv_scale_mulch",
			"roughness_rough", "roughness_green", "roughness_fairway", "roughness_bunker", "roughness_mulch",
			"sun_direction", "active_hole_pos", "active_hole_radius"
		]
		for k in transfer_keys:
			var v = base_copy.get_shader_parameter(k)
			if v != null:
				mat.set_shader_parameter(k, v)
	if n != null and n.has_meta("ultra_rough_map"):
		mat.set_shader_parameter("ultra_rough_map", n.get_meta("ultra_rough_map"))
		mat.set_shader_parameter("has_ultra_rough_map", true)
	var shoreline_tex: Texture2D = null
	if n != null and n.has_meta("ultra_shoreline_map"):
		shoreline_tex = n.get_meta("ultra_shoreline_map") as Texture2D
	if shoreline_tex == null and n != null and scene_root != null and is_ultra_course_scene(scene_root):
		if ResourceLoader.exists("res://HighFidelity/Terrain/ultra_course_enhancer.gd"):
			var uce = load("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
			if uce != null and uce.has_method("ensure_ultra_shoreline_map"):
				shoreline_tex = uce.ensure_ultra_shoreline_map(scene_root, n)
	if shoreline_tex != null:
		mat.set_shader_parameter("ultra_shoreline_map", shoreline_tex)
		mat.set_shader_parameter("has_ultra_shoreline_map", true)
	else:
		mat.set_shader_parameter("has_ultra_shoreline_map", false)
	if ResourceLoader.exists("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_albedo.png"):
		mat.set_shader_parameter("tex_rock", load("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_albedo.png"))
		mat.set_shader_parameter("has_rock_tex", true)
	if ResourceLoader.exists("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_normal-ogl.png"):
		mat.set_shader_parameter("normal_rock", load("res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_normal-ogl.png"))
	mat.set_shader_parameter("enable_ultra_fescue_wildflowers", is_ultra_fescue_enabled_for_quality(scene_root, "Ultra"))
	bind_ultra_noise_luts(mat)
	_bind_ultra_pbr_pack(mat, scene_root)
	_bind_phase1_sdf_sidecars(mat, n, scene_root)
	if n != null and n.has_meta("preserve_ultra_sdf"):
		var preserve_keys := [
			"has_sdf_agronomy", "sdf_agronomy_a", "sdf_agronomy_b",
			"course_edge_bounds", "has_regional_edge_blend", "hole_mow_direction",
			"has_range_markings", "range_numbers_tex", "range_numbers_bounds",
		]
		for k in preserve_keys:
			var pv = base_m.get_shader_parameter(k) if base_m != null else null
			if pv != null:
				n.set_meta("ultra_" + k, pv)
			elif n.has_meta("ultra_" + k):
				pv = n.get_meta("ultra_" + k)
			if pv != null:
				mat.set_shader_parameter(k, pv)
	return mat


static func _load_sidecar_image_texture(node: MeshInstance3D, scene_root: Node, meta_key: String, cache_key: String, generate_mips: bool = false) -> Texture2D:
	if node == null or not node.has_meta(meta_key):
		return null
	if node.has_meta(cache_key):
		var cached := node.get_meta(cache_key) as Texture2D
		if cached != null:
			return cached
	var rel_file := str(node.get_meta(meta_key))
	if rel_file == "":
		return null
	var base_dir := ""
	if node.has_meta("course_dir_path"):
		base_dir = str(node.get_meta("course_dir_path"))
	if base_dir == "":
		var walk: Node = node
		while walk != null:
			if walk.scene_file_path != "" and (walk.scene_file_path.ends_with(".scn") or walk.scene_file_path.ends_with("course.tscn")):
				base_dir = walk.scene_file_path.get_base_dir()
				break
			walk = walk.get_parent()
	if base_dir == "" and node.owner != null and node.owner.scene_file_path != "":
		base_dir = node.owner.scene_file_path.get_base_dir()
	if base_dir == "" and scene_root != null and scene_root.scene_file_path != "":
		base_dir = scene_root.scene_file_path.get_base_dir()
	if base_dir == "":
		return null
	var full_path := ProjectSettings.globalize_path(base_dir.path_join(rel_file))
	if not FileAccess.file_exists(full_path):
		return null
	var img := Image.load_from_file(full_path)
	if img == null or img.is_empty():
		return null
	if generate_mips:
		img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	node.set_meta(cache_key, tex)
	return tex


static func _bind_phase1_sdf_sidecars(mat: ShaderMaterial, n: MeshInstance3D, scene_root: Node) -> void:
	if mat == null or n == null:
		return
	var sdf_a := _load_sidecar_image_texture(n, scene_root, "sdf_agronomy_a_file", "_sdf_a_tex_cache", false)
	var sdf_b := _load_sidecar_image_texture(n, scene_root, "sdf_agronomy_b_file", "_sdf_b_tex_cache", false)
	if sdf_a != null and sdf_b != null:
		mat.set_shader_parameter("sdf_agronomy_a", sdf_a)
		mat.set_shader_parameter("sdf_agronomy_b", sdf_b)
		mat.set_shader_parameter("has_sdf_agronomy", true)
	else:
		mat.set_shader_parameter("has_sdf_agronomy", false)

	var clip_a := _load_sidecar_image_texture(n, scene_root, "sdf_clipmap_a_file", "_sdf_clip_a_tex_cache", false)
	var clip_b := _load_sidecar_image_texture(n, scene_root, "sdf_clipmap_b_file", "_sdf_clip_b_tex_cache", false)
	if clip_a != null and clip_b != null and n.has_meta("sdf_clipmap_bounds"):
		var b: Variant = n.get_meta("sdf_clipmap_bounds")
		if b is Vector4:
			var bv: Vector4 = b
			mat.set_shader_parameter("sdf_clipmap_a", clip_a)
			mat.set_shader_parameter("sdf_clipmap_b", clip_b)
			mat.set_shader_parameter("sdf_clipmap_bounds", bv)
			mat.set_shader_parameter("has_sdf_clipmap", true)
		else:
			mat.set_shader_parameter("has_sdf_clipmap", false)
	else:
		mat.set_shader_parameter("has_sdf_clipmap", false)

	var macro_tex := _load_sidecar_image_texture(n, scene_root, "aerial_macro_tint_file", "_aerial_macro_tex_cache", true)
	if macro_tex != null:
		mat.set_shader_parameter("aerial_macro_tint", macro_tex)
		mat.set_shader_parameter("has_aerial_macro_tint", true)
	else:
		mat.set_shader_parameter("has_aerial_macro_tint", false)

	# Phase 2 Change 2.4: Per-hole 1024x1024 RG8 Mower-Lay Direction Field (sidecar or cached-course fallback)
	var mower_tex := _load_sidecar_image_texture(n, scene_root, "mower_lay_clipmap_file", "_mower_lay_tex_cache", true)
	var mower_bounds: Variant = n.get_meta("mower_lay_clipmap_bounds") if n.has_meta("mower_lay_clipmap_bounds") else (n.get_meta("sdf_clipmap_bounds") if n.has_meta("sdf_clipmap_bounds") else null)
	if mower_tex == null and clip_a != null and clip_b != null and mower_bounds is Vector4:
		var base_dir := ""
		if n.has_meta("course_dir_path"):
			base_dir = str(n.get_meta("course_dir_path"))
		if base_dir == "":
			var walk: Node = n
			while walk != null:
				if walk.scene_file_path != "" and (walk.scene_file_path.ends_with(".scn") or walk.scene_file_path.ends_with("course.tscn")):
					base_dir = walk.scene_file_path.get_base_dir()
					break
				walk = walk.get_parent()
		if base_dir != "" and ResourceLoader.exists("res://HighFidelity/Terrain/mower_lay_generator.gd"):
			var ml_gen = load("res://HighFidelity/Terrain/mower_lay_generator.gd")
			if ml_gen != null:
				mower_tex = ml_gen.ensure_clipmap_mower_lay(base_dir, mower_bounds as Vector4, clip_a, clip_b)
				if mower_tex != null:
					n.set_meta("_mower_lay_tex_cache", mower_tex)
	if mower_tex != null and mower_bounds is Vector4:
		mat.set_shader_parameter("mower_lay_field", mower_tex)
		mat.set_shader_parameter("mower_lay_bounds", mower_bounds as Vector4)
		mat.set_shader_parameter("has_mower_lay_field", true)
	else:
		mat.set_shader_parameter("has_mower_lay_field", false)


static var _realistic_terrain_shader: Shader = null

static func _create_realistic_terrain_material(base_m: ShaderMaterial, n: MeshInstance3D = null, scene_root: Node = null) -> ShaderMaterial:
	if _realistic_terrain_shader == null:
		if ResourceLoader.exists("res://Courses/Environments/shaders/terrain_splat_realistic.gdshader"):
			_realistic_terrain_shader = load("res://Courses/Environments/shaders/terrain_splat_realistic.gdshader") as Shader
	
	if _realistic_terrain_shader == null:
		return null
		
	var mat = ShaderMaterial.new()
	mat.shader = _realistic_terrain_shader
	mat.set_shader_parameter("desert_biome_weight", _get_desert_biome_weight(scene_root, n))
	
	# Transfer parameters from base_m
	if base_m != null:
		var params = [
			"splat_map", "terrain_ao_map", "deep_rough_map", "has_deep_rough_map",
			"tex_rough", "tex_green", "tex_fairway", "tex_bunker", "tex_mulch",
			"normal_rough", "normal_green", "normal_fairway", "normal_bunker", "normal_mulch",
			"ao_rough", "ao_green", "ao_fairway", "ao_bunker", "ao_mulch",
			"roughness_tex_rough", "roughness_tex_green", "roughness_tex_fairway", "roughness_tex_bunker", "roughness_tex_mulch",
			"height_rough", "height_green", "height_fairway", "height_bunker", "height_mulch",
			"uv_scale_rough", "uv_scale_green", "uv_scale_fairway", "uv_scale_bunker", "uv_scale_mulch",
			"roughness_rough", "roughness_green", "roughness_fairway", "roughness_bunker", "roughness_mulch",
			"normal_depth", "sun_direction", "slope_shading_strength", "height_blend_contrast",
			"active_hole_pos", "active_hole_radius"
		]
		for p in params:
			var val = base_m.get_shader_parameter(p)
			if val != null:
				mat.set_shader_parameter(p, val)
	
	# Fallback for splat_map from metadata if base_m didn't have it
	if n != null and mat.get_shader_parameter("splat_map") == null:
		if n.has_meta("orig_splat_map"):
			mat.set_shader_parameter("splat_map", n.get_meta("orig_splat_map"))
		if n.has_meta("orig_ao_map"):
			mat.set_shader_parameter("terrain_ao_map", n.get_meta("orig_ao_map"))
		if n.has_meta("orig_sun_direction"):
			mat.set_shader_parameter("sun_direction", n.get_meta("orig_sun_direction"))
	if n != null and n.has_meta("deep_rough_map"):
		mat.set_shader_parameter("deep_rough_map", n.get_meta("deep_rough_map"))
		mat.set_shader_parameter("has_deep_rough_map", true)
	if n != null and n.has_meta("active_hole_pos"):
		mat.set_shader_parameter("active_hole_pos", n.get_meta("active_hole_pos"))
	if n != null and n.has_meta("active_hole_radius"):
		mat.set_shader_parameter("active_hole_radius", n.get_meta("active_hole_radius"))
			
	# Fallback texture defaults if not set
	if mat.get_shader_parameter("tex_rough") == null and ResourceLoader.exists("res://Courses/Environments/grass-rough/albedo.png"):
		mat.set_shader_parameter("tex_rough", load("res://Courses/Environments/grass-rough/albedo.png"))
	if mat.get_shader_parameter("tex_green") == null and ResourceLoader.exists("res://Courses/Environments/grass-green/albedo.png"):
		mat.set_shader_parameter("tex_green", load("res://Courses/Environments/grass-green/albedo.png"))
	if mat.get_shader_parameter("tex_fairway") == null and ResourceLoader.exists("res://Courses/Environments/grass-fairway/albedo.png"):
		mat.set_shader_parameter("tex_fairway", load("res://Courses/Environments/grass-fairway/albedo.png"))
	if mat.get_shader_parameter("tex_bunker") == null and ResourceLoader.exists("res://Courses/Environments/sand-bunker/albedo.png"):
		mat.set_shader_parameter("tex_bunker", load("res://Courses/Environments/sand-bunker/albedo.png"))
	if mat.get_shader_parameter("tex_mulch") == null and ResourceLoader.exists("res://Courses/Environments/tree-bark/albedo.png"):
		mat.set_shader_parameter("tex_mulch", load("res://Courses/Environments/tree-bark/albedo.png"))

	if mat.get_shader_parameter("normal_rough") == null and ResourceLoader.exists("res://Courses/Environments/grass-rough/normal.png"):
		mat.set_shader_parameter("normal_rough", load("res://Courses/Environments/grass-rough/normal.png"))
	if mat.get_shader_parameter("normal_green") == null and ResourceLoader.exists("res://Courses/Environments/grass-green/normal.png"):
		mat.set_shader_parameter("normal_green", load("res://Courses/Environments/grass-green/normal.png"))
	if mat.get_shader_parameter("normal_fairway") == null and ResourceLoader.exists("res://Courses/Environments/grass-fairway/normal.png"):
		mat.set_shader_parameter("normal_fairway", load("res://Courses/Environments/grass-fairway/normal.png"))
	if mat.get_shader_parameter("normal_bunker") == null and ResourceLoader.exists("res://Courses/Environments/sand-bunker/normal.png"):
		mat.set_shader_parameter("normal_bunker", load("res://Courses/Environments/sand-bunker/normal.png"))

	if mat.get_shader_parameter("height_rough") == null and ResourceLoader.exists("res://Courses/Environments/grass-rough/height.png"):
		mat.set_shader_parameter("height_rough", load("res://Courses/Environments/grass-rough/height.png"))
	if mat.get_shader_parameter("height_green") == null and ResourceLoader.exists("res://Courses/Environments/grass-green/height.png"):
		mat.set_shader_parameter("height_green", load("res://Courses/Environments/grass-green/height.png"))
	if mat.get_shader_parameter("height_fairway") == null and ResourceLoader.exists("res://Courses/Environments/grass-fairway/height.png"):
		mat.set_shader_parameter("height_fairway", load("res://Courses/Environments/grass-fairway/height.png"))
	if mat.get_shader_parameter("height_bunker") == null and ResourceLoader.exists("res://Courses/Environments/sand-bunker/height.png"):
		mat.set_shader_parameter("height_bunker", load("res://Courses/Environments/sand-bunker/height.png"))

	# High-graphics 2048px procedural grass textures override the original low-res images
	var high_dir := "res://Courses/Environments/high/"
	for kind in ["rough", "green", "fairway"]:
		var a_path: String = high_dir + "grass_%s_albedo.png" % kind
		var n_path: String = high_dir + "grass_%s_normal.png" % kind
		var r_path: String = high_dir + "grass_%s_roughness.png" % kind
		if ResourceLoader.exists(a_path):
			mat.set_shader_parameter("tex_" + kind, load(a_path))
		if ResourceLoader.exists(n_path):
			mat.set_shader_parameter("normal_" + kind, load(n_path))
		if ResourceLoader.exists(r_path):
			mat.set_shader_parameter("roughness_tex_" + kind, load(r_path))

	return mat


static var _realistic_tree_materials: Dictionary = {}
static var _realistic_bark_materials: Dictionary = {}

static func _get_realistic_tree_material(orig_mat: Material, surface_name: String, surface_idx: int = 0) -> Material:
	var s_lower = surface_name.to_lower()
	var is_trunk = (surface_idx == 0) or s_lower.contains("trunk") or s_lower.contains("bark")
	if orig_mat != null and (orig_mat is BaseMaterial3D or orig_mat is StandardMaterial3D):
		var base_m = orig_mat as BaseMaterial3D
		if base_m.albedo_texture != null:
			var path_lower = base_m.albedo_texture.resource_path.to_lower()
			if path_lower.contains("bark"):
				is_trunk = true
			elif path_lower.contains("branch") or path_lower.contains("leaf") or path_lower.contains("clover") or path_lower.contains("shrub") or path_lower.contains("hedge"):
				is_trunk = false
				
	if is_trunk:
		return _get_realistic_bark_material(orig_mat)
	else:
		return _get_realistic_foliage_material(orig_mat, surface_name, surface_idx)


static func _get_realistic_bark_material(orig_mat: Material) -> Material:
	var cache_key = "bark"
	if orig_mat != null and not orig_mat.resource_path.is_empty():
		cache_key += "_" + orig_mat.resource_path
	if _realistic_bark_materials.has(cache_key):
		return _realistic_bark_materials[cache_key]

	var mat = StandardMaterial3D.new()
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
	mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	mat.metallic_specular = 0.04
	mat.roughness = 0.94
	
	# Albedo texture
	var is_species_bark: bool = false
	if orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
		mat.albedo_texture = (orig_mat as BaseMaterial3D).albedo_texture
		var tex_path_l: String = str(mat.albedo_texture.resource_path).to_lower()
		if tex_path_l.contains("birch") or tex_path_l.contains("pine") or tex_path_l.contains("willow"):
			is_species_bark = true
	elif ResourceLoader.exists("res://addons/shapespark-low-poly-exterior-plants/textures/bark.jpg"):
		mat.albedo_texture = load("res://addons/shapespark-low-poly-exterior-plants/textures/bark.jpg") as Texture2D
	
	# High-detail Bark Normal & Roughness maps
	if ResourceLoader.exists("res://Courses/Environments/tree-bark/normal.png"):
		mat.normal_enabled = true
		mat.normal_texture = load("res://Courses/Environments/tree-bark/normal.png") as Texture2D
		mat.normal_scale = 1.15
	if ResourceLoader.exists("res://Courses/Environments/tree-bark/roughness.png"):
		mat.roughness_texture = load("res://Courses/Environments/tree-bark/roughness.png") as Texture2D
	
	mat.uv1_scale = Vector3(1.0, 1.0, 1.0)

	# Keep the authentic photographic bark albedo (bark.jpg / willow-bark.jpg / pine-bark.jpg / birch-bark.jpg)
	# and pair it with high-resolution normal & roughness maps for crisp 3D bark micro-relief.
	var bark_dir := "res://Courses/Environments/high/"
	if ResourceLoader.exists(bark_dir + "bark_normal.png"):
		mat.normal_enabled = true
		mat.normal_texture = load(bark_dir + "bark_normal.png") as Texture2D
		mat.normal_scale = 0.70 if is_species_bark else 0.90
	if ResourceLoader.exists(bark_dir + "bark_roughness.png"):
		mat.roughness_texture = load(bark_dir + "bark_roughness.png") as Texture2D
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_realistic_bark_materials[cache_key] = mat
	return mat


static var _wind_listener_connected: bool = false

static func get_effective_wind_speed_mph() -> float:
	var main_loop = Engine.get_main_loop()
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		var gs = (main_loop as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null:
			if gs.has_method("is_wind_enabled") and not bool(gs.is_wind_enabled()):
				return 0.0
			if "current_wind_speed_mph" in gs:
				return maxf(float(gs.current_wind_speed_mph), 0.0)
	return 0.0

static func register_ultra_foliage_material(cache_key: String, mat: ShaderMaterial) -> void:
	if mat != null:
		_ultra_tree_materials[cache_key] = mat
		_ensure_wind_listener()

static func get_foliage_wind_params(speed_mph: float) -> Dictionary:
	if speed_mph <= 0.01:
		return {
			"strength": 0.0,
			"speed": 0.0,
			"flutter": 0.0,
			"flutter_spd": 0.0
		}
	var strength := 0.035
	var speed := 0.75
	var flutter := 0.003
	var flutter_spd := 3.0

	if speed_mph <= 6.0:
		# ~6 MPH or less: Gentle subtle breeze scaled cleanly down to 0
		var t = clampf(speed_mph / 6.0, 0.0, 1.0)
		strength = lerpf(0.0, 0.030, t)
		speed = lerpf(0.35, 0.72, t)
		flutter = lerpf(0.0, 0.0025, t)
		flutter_spd = 2.6
	elif speed_mph <= 12.0:
		# 6-12 MPH: Sway a bit more than <=6
		var t = clampf((speed_mph - 6.0) / 6.0, 0.0, 1.0)
		strength = lerpf(0.040, 0.068, t)
		speed = lerpf(0.85, 1.18, t)
		flutter = lerpf(0.0035, 0.0065, t)
		flutter_spd = 3.6
	else:
		# 13+ MPH: Sway more than 6-12
		var t = clampf((speed_mph - 12.0) / 13.0, 0.0, 1.0)
		strength = lerpf(0.075, 0.115, t)
		speed = lerpf(1.25, 1.65, t)
		flutter = lerpf(0.007, 0.012, t)
		flutter_spd = 4.8

	return {
		"strength": strength,
		"speed": speed,
		"flutter": flutter,
		"flutter_spd": flutter_spd
	}

static func update_wind_on_foliage(speed_mph: float, direction_rad: float = 0.0) -> void:
	var params = get_foliage_wind_params(speed_mph)
	var dir_2d = Vector2(cos(direction_rad), sin(direction_rad))
	if dir_2d.length_squared() < 0.01:
		dir_2d = Vector2(0.85, 0.52).normalized()
	for mat in _realistic_tree_materials.values():
		if mat is ShaderMaterial:
			mat.set_shader_parameter("wind_strength", params["strength"])
			mat.set_shader_parameter("wind_speed", params["speed"])
			mat.set_shader_parameter("leaf_flutter_strength", params["flutter"])
			mat.set_shader_parameter("leaf_flutter_speed", params["flutter_spd"])
			mat.set_shader_parameter("wind_direction", dir_2d)
	for umat in _ultra_tree_materials.values():
		if umat is ShaderMaterial:
			umat.set_shader_parameter("wind_strength", params["strength"])
			umat.set_shader_parameter("wind_speed", params["speed"])
			umat.set_shader_parameter("leaf_flutter_strength", params["flutter"] * 0.85)
			umat.set_shader_parameter("leaf_flutter_speed", params["flutter_spd"])
			umat.set_shader_parameter("wind_direction", dir_2d)

static func _ensure_wind_listener() -> void:
	if _wind_listener_connected:
		return
	var main_loop = Engine.get_main_loop()
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		var gs = (main_loop as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.has_signal("wind_changed"):
			gs.wind_changed.connect(func(speed_mph, dir_rad):
				update_wind_on_foliage(speed_mph, dir_rad)
			)
			_wind_listener_connected = true


static func _get_realistic_foliage_material(orig_mat: Material, surface_name: String, surface_idx: int) -> Material:
	var cache_key = "%d_%s" % [surface_idx, surface_name]
	if orig_mat != null and not orig_mat.resource_path.is_empty():
		cache_key += "_" + orig_mat.resource_path
	if _realistic_tree_materials.has(cache_key):
		return _realistic_tree_materials[cache_key]

	var mat = ShaderMaterial.new()
	if ResourceLoader.exists("res://Courses/Environments/shaders/foliage_realistic.gdshader"):
		mat.shader = load("res://Courses/Environments/shaders/foliage_realistic.gdshader") as Shader

	# Extract albedo texture from original material
	var albedo_tex: Texture2D = null
	if orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
		albedo_tex = (orig_mat as BaseMaterial3D).albedo_texture
	elif orig_mat is ShaderMaterial:
		albedo_tex = (orig_mat as ShaderMaterial).get_shader_parameter("texture_albedo")
	
	if albedo_tex != null:
		mat.set_shader_parameter("texture_albedo", albedo_tex)
	
	# Normal & roughness maps for realistic foliage depth
	if ResourceLoader.exists("res://Courses/Environments/tree-foliage/normal.png"):
		mat.set_shader_parameter("texture_normal", load("res://Courses/Environments/tree-foliage/normal.png"))
	if ResourceLoader.exists("res://Courses/Environments/tree-foliage/roughness.png"):
		mat.set_shader_parameter("texture_roughness", load("res://Courses/Environments/tree-foliage/roughness.png"))

	# Keep native branch textures crisp without blurry 85% detail overlay
	if ResourceLoader.exists("res://Courses/Environments/high/leaf_albedo.png"):
		mat.set_shader_parameter("leaf_detail_albedo", load("res://Courses/Environments/high/leaf_albedo.png"))
		mat.set_shader_parameter("use_leaf_detail", false)
		if ResourceLoader.exists("res://Courses/Environments/high/leaf_normal.png"):
			mat.set_shader_parameter("leaf_detail_normal", load("res://Courses/Environments/high/leaf_normal.png"))
			mat.set_shader_parameter("use_leaf_detail_normal", false)

	mat.set_shader_parameter("backlight_color", Color(0.20, 0.32, 0.08))
	mat.set_shader_parameter("backlight_strength", 0.30)
	mat.set_shader_parameter("canopy_depth_ao", 0.45)
	mat.set_shader_parameter("spherical_normal_blend", 0.82)
	mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
	mat.set_shader_parameter("roughness", 0.85)
	mat.set_shader_parameter("specular", 0.08)

	_ensure_wind_listener()

	var cur_mph := get_effective_wind_speed_mph()
	var cur_rad := 0.0
	var main_loop = Engine.get_main_loop()
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		var gs = (main_loop as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and "current_wind_direction_rad" in gs:
			cur_rad = float(gs.current_wind_direction_rad)

	var wind_params = get_foliage_wind_params(cur_mph)
	var dir_2d = Vector2(cos(cur_rad), sin(cur_rad))
	if dir_2d.length_squared() < 0.01:
		dir_2d = Vector2(0.85, 0.52).normalized()

	mat.set_shader_parameter("wind_speed", wind_params["speed"])
	mat.set_shader_parameter("wind_strength", wind_params["strength"])
	mat.set_shader_parameter("leaf_flutter_speed", wind_params["flutter_spd"])
	mat.set_shader_parameter("leaf_flutter_strength", 0.0)
	mat.set_shader_parameter("wind_direction", dir_2d)

	_realistic_tree_materials[cache_key] = mat
	return mat


static var _ultra_tree_materials: Dictionary = {}

static func _get_ultra_tree_material(orig_mat: Material, surface_name: String, surface_idx: int = 0) -> Material:
	var s_lower := surface_name.to_lower()
	var is_trunk := (surface_idx == 0) or s_lower.contains("trunk") or s_lower.contains("bark")
	var tex_path_lower := ""
	if orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
		tex_path_lower = (orig_mat as BaseMaterial3D).albedo_texture.resource_path.to_lower()
		if tex_path_lower.contains("bark"):
			is_trunk = true
		elif tex_path_lower.contains("branch") or tex_path_lower.contains("leaf") or tex_path_lower.contains("clover") or tex_path_lower.contains("shrub") or tex_path_lower.contains("hedge"):
			is_trunk = false
	if is_trunk:
		return _get_realistic_bark_material(orig_mat)

	var cache_key := "ultra_%d_%s" % [surface_idx, surface_name]
	if orig_mat != null and not orig_mat.resource_path.is_empty():
		cache_key += "_" + orig_mat.resource_path
	if not tex_path_lower.is_empty():
		cache_key += "_" + tex_path_lower
	if _ultra_tree_materials.has(cache_key):
		return _ultra_tree_materials[cache_key]

	if not ResourceLoader.exists("res://Courses/Environments/shaders/foliage_ultra.gdshader"):
		return _get_realistic_foliage_material(orig_mat, surface_name, surface_idx)

	var mat := ShaderMaterial.new()
	mat.shader = load("res://Courses/Environments/shaders/foliage_ultra.gdshader") as Shader

	var albedo_tex: Texture2D = null
	if orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
		albedo_tex = (orig_mat as BaseMaterial3D).albedo_texture
	elif orig_mat is ShaderMaterial:
		albedo_tex = (orig_mat as ShaderMaterial).get_shader_parameter("texture_albedo")
	if albedo_tex != null:
		mat.set_shader_parameter("texture_albedo", albedo_tex)

	mat.set_shader_parameter("use_normal_texture", false)
	mat.set_shader_parameter("use_roughness_texture", false)

	var sig := (s_lower + " " + (orig_mat.resource_path.to_lower() if orig_mat != null else "") + " " + tex_path_lower)
	var conifer_flag := 1.0 if (sig.contains("pine") or sig.contains("spruce") or sig.contains("fir") or sig.contains("branch-2") or sig.contains("tree-03")) else 0.0
	mat.set_shader_parameter("is_conifer", conifer_flag)
	mat.set_shader_parameter("use_vertex_canopy_ao", false)
	mat.set_shader_parameter("sun_direction", Vector3(-0.45, -0.75, -0.45).normalized())
	mat.set_shader_parameter("backlight_color", Color(0.32, 0.52, 0.17) if conifer_flag > 0.5 else Color(0.48, 0.70, 0.17))
	mat.set_shader_parameter("backlight_strength", 0.56 if conifer_flag > 0.5 else 0.82)
	mat.set_shader_parameter("canopy_depth_ao", 0.62)
	bind_ultra_noise_luts(mat)
	mat.set_shader_parameter("sun_top_boost", 0.28)
	mat.set_shader_parameter("spherical_normal_blend", 0.65)
	mat.set_shader_parameter("alpha_scissor_threshold", 0.42 if conifer_flag > 0.5 else 0.40)
	mat.set_shader_parameter("alpha_antialiasing_edge", 0.28 if conifer_flag > 0.5 else 0.32)
	mat.set_shader_parameter("roughness", 0.84 if conifer_flag > 0.5 else 0.72)
	mat.set_shader_parameter("specular", 0.04 if conifer_flag > 0.5 else 0.055)

	_ensure_wind_listener()
	var cur_mph := get_effective_wind_speed_mph()
	var cur_rad := 0.0
	var main_loop = Engine.get_main_loop()
	if main_loop is SceneTree and (main_loop as SceneTree).root != null:
		var gs = (main_loop as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and "current_wind_direction_rad" in gs:
			cur_rad = float(gs.current_wind_direction_rad)
	var wind_params = get_foliage_wind_params(cur_mph)
	var dir_2d = Vector2(cos(cur_rad), sin(cur_rad))
	if dir_2d.length_squared() < 0.01:
		dir_2d = Vector2(0.85, 0.52).normalized()

	mat.set_shader_parameter("wind_speed", wind_params["speed"])
	mat.set_shader_parameter("wind_strength", wind_params["strength"])
	mat.set_shader_parameter("leaf_flutter_speed", wind_params["flutter_spd"])
	mat.set_shader_parameter("leaf_flutter_strength", 0.0)
	mat.set_shader_parameter("wind_direction", dir_2d)

	_ultra_tree_materials[cache_key] = mat
	return mat


static var _is_reloading_graphics: bool = false

## Displays an animated loading spinner wheel overlay and applies graphics quality cleanly across the scene tree.
## Guarantees visual feedback: menu closes first, popup shows that graphics are changing, then reload is triggered.
static func apply_graphics_quality_with_spinner(tree: SceneTree, quality: String) -> void:
	if tree == null or tree.root == null:
		return
	if _is_reloading_graphics:
		return
	_is_reloading_graphics = true
	
	# Step 1: Wait 1 frame so Godot draws the closed settings menu off-screen first
	await tree.process_frame
	
	# Step 2: Show popup indicator that graphics are changing
	var overlay = CanvasLayer.new()
	overlay.layer = 150
	overlay.name = "GraphicsReloadOverlay"
	
	var bg = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.02, 0.04, 0.06, 0.75)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(bg)
	
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	
	var panel = PanelContainer.new()
	var p_style = StyleBoxFlat.new()
	p_style.bg_color = Color(0.08, 0.12, 0.16, 0.95)
	p_style.border_color = Color(0.28, 0.75, 0.50, 0.8)
	p_style.border_width_left = 2
	p_style.border_width_right = 2
	p_style.border_width_top = 2
	p_style.border_width_bottom = 2
	p_style.corner_radius_top_left = 16
	p_style.corner_radius_top_right = 16
	p_style.corner_radius_bottom_left = 16
	p_style.corner_radius_bottom_right = 16
	p_style.content_margin_left = 36
	p_style.content_margin_right = 36
	p_style.content_margin_top = 26
	p_style.content_margin_bottom = 26
	panel.add_theme_stylebox_override("panel", p_style)
	center.add_child(panel)
	
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vbox)
	
	var spinner_script = load("res://UI/LoadingSpinner.gd")
	if spinner_script != null:
		var spinner = spinner_script.new()
		spinner.custom_minimum_size = Vector2(72, 72)
		spinner.radius = 26.0
		spinner.thickness = 5.0
		spinner.color = Color(0.28, 0.82, 0.52, 1.0)
		spinner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		vbox.add_child(spinner)
	
	var title_lbl = Label.new()
	title_lbl.text = "Applying Graphics Settings..."
	title_lbl.add_theme_font_size_override("font_size", 22)
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_lbl)
	
	var desc_lbl = Label.new()
	var mode_name = "Low (Fast Stylized)"
	if quality == "Medium":
		mode_name = "Medium (Balanced PBR)"
	elif quality == "High":
		mode_name = "High (Photorealistic)"
	elif quality == "Ultra":
		mode_name = "Ultra (Cinema Realistic)"
	desc_lbl.text = "Switching to %s mode" % mode_name
	desc_lbl.add_theme_font_size_override("font_size", 16)
	desc_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.80))
	desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(desc_lbl)
	
	tree.root.add_child(overlay)
	
	# Yield 2 frames so Godot renders the spinner overlay on screen before shader recompilation
	await tree.process_frame
	await tree.process_frame
	
	# Step 3: Trigger the graphics reload while the user sees the popup indicator
	# Apply to the active scene (not tree.root) so HighFidelityBuilder/grass never persists across scene changes.
	var target_root: Node = tree.current_scene
	if target_root == null or not is_instance_valid(target_root):
		var sm := tree.root.get_node_or_null("SceneManager")
		if sm != null and sm.get("current_scene") is Node and is_instance_valid(sm.get("current_scene")):
			target_root = sm.get("current_scene") as Node
	if target_root == null or not is_instance_valid(target_root):
		target_root = tree.root
	elif tree.root.get_node_or_null("HighFidelityBuilder") != null:
		if ResourceLoader.exists("res://HighFidelity/Core/high_fidelity_builder.gd"):
			var b_script = load("res://HighFidelity/Core/high_fidelity_builder.gd")
			if b_script != null:
				b_script.remove_high_fidelity(tree.root)
	apply_graphics_quality(target_root, quality)
	
	# Hold for a moment so the reload feels intentional and visually finished
	await tree.create_timer(0.35).timeout
	
	if is_instance_valid(overlay):
		var tween = tree.create_tween()
		if tween != null:
			tween.tween_property(bg, "modulate:a", 0.0, 0.2)
			tween.parallel().tween_property(panel, "modulate:a", 0.0, 0.2)
			await tween.finished
		if is_instance_valid(overlay):
			overlay.queue_free()
	
	_is_reloading_graphics = false


## Retrieves the saved or embedded course graphic settings from scene metadata or course.json.
static func get_course_graphic_settings(scene_root: Node) -> Dictionary:
	if scene_root == null:
		return {}
	if scene_root.has_meta("graphic_settings"):
		var m = scene_root.get_meta("graphic_settings")
		if m is Dictionary:
			return m
	if scene_root.owner != null and scene_root.owner.has_meta("graphic_settings"):
		var m = scene_root.owner.get_meta("graphic_settings")
		if m is Dictionary:
			return m
	var p = scene_root.get_parent()
	while p != null:
		if p.has_meta("graphic_settings"):
			var m = p.get_meta("graphic_settings")
			if m is Dictionary:
				return m
		p = p.get_parent()
	for ch in scene_root.get_children():
		if ch != null and ch.has_meta("graphic_settings"):
			var m = ch.get_meta("graphic_settings")
			if m is Dictionary:
				return m
	var scene_path := scene_root.scene_file_path
	if scene_path == "" and scene_root.owner != null:
		scene_path = scene_root.owner.scene_file_path
	if scene_path != "":
		var json_path := scene_path.get_base_dir().path_join("course.json")
		if FileAccess.file_exists(json_path):
			var fa := FileAccess.open(json_path, FileAccess.READ)
			if fa != null:
				var parsed = JSON.parse_string(fa.get_as_text())
				if parsed is Dictionary and parsed.has("graphic_settings") and parsed["graphic_settings"] is Dictionary:
					return parsed["graphic_settings"]
	return {}


## Checks whether surrounding features (highways and buildings) are enabled for the specified quality.
static func is_surrounding_features_enabled_for_quality(scene_root: Node, quality: String) -> bool:
	var q_key := quality.to_lower()
	var g_settings := get_course_graphic_settings(scene_root)
	if g_settings.has(q_key) and g_settings[q_key] is Dictionary:
		var q_dict: Dictionary = g_settings[q_key]
		if q_dict.has("generate_roads_buildings"):
			return bool(q_dict["generate_roads_buildings"])
		if q_dict.has("roads_buildings"):
			return bool(q_dict["roads_buildings"])
	var cfg_path := "user://course_search_settings.cfg"
	if FileAccess.file_exists(cfg_path):
		var cfg := ConfigFile.new()
		if cfg.load(cfg_path) == OK:
			var sec := "course_generation_" + q_key
			if cfg.has_section(sec) and cfg.has_section_key(sec, "generate_roads_buildings"):
				return bool(cfg.get_value(sec, "generate_roads_buildings"))
			elif q_key == "medium" and cfg.has_section("course_generation") and cfg.has_section_key("course_generation", "generate_roads_buildings"):
				return bool(cfg.get_value("course_generation", "generate_roads_buildings"))
	# Defaults: Low is false; Medium and High are true (matching default download presets)
	return q_key != "low"


## Checks whether cart paths are enabled for the specified quality.
static func is_cart_paths_enabled_for_quality(scene_root: Node, quality: String) -> bool:
	var q_key := quality.to_lower()
	var g_settings := get_course_graphic_settings(scene_root)
	if g_settings.has(q_key) and g_settings[q_key] is Dictionary:
		var q_dict: Dictionary = g_settings[q_key]
		if q_dict.has("generate_cart_paths"):
			return bool(q_dict["generate_cart_paths"])
	var cfg_path := "user://course_search_settings.cfg"
	if FileAccess.file_exists(cfg_path):
		var cfg := ConfigFile.new()
		if cfg.load(cfg_path) == OK:
			var sec := "course_generation_" + q_key
			if cfg.has_section(sec) and cfg.has_section_key(sec, "generate_cart_paths"):
				return bool(cfg.get_value(sec, "generate_cart_paths"))
	return q_key != "low"


## Checks whether shoreline reeds / water grass are enabled for the specified quality.
static func is_water_grass_enabled_for_quality(scene_root: Node, quality: String) -> bool:
	var q_key := quality.to_lower()
	var g_settings := get_course_graphic_settings(scene_root)
	if g_settings.has(q_key) and g_settings[q_key] is Dictionary:
		var q_dict: Dictionary = g_settings[q_key]
		if q_dict.has("generate_water_long_grass"):
			return bool(q_dict["generate_water_long_grass"])
	var cfg_path := "user://course_search_settings.cfg"
	if FileAccess.file_exists(cfg_path):
		var cfg := ConfigFile.new()
		if cfg.load(cfg_path) == OK:
			var sec := "course_generation_" + q_key
			if cfg.has_section(sec) and cfg.has_section_key(sec, "generate_water_long_grass"):
				return bool(cfg.get_value(sec, "generate_water_long_grass"))
	return q_key != "low"


## Checks whether bushes are enabled for the specified quality.
static func is_bushes_enabled_for_quality(scene_root: Node, quality: String) -> bool:
	var q_key := quality.to_lower()
	var g_settings := get_course_graphic_settings(scene_root)
	if g_settings.has(q_key) and g_settings[q_key] is Dictionary:
		var q_dict: Dictionary = g_settings[q_key]
		if q_dict.has("generate_bushes"):
			return bool(q_dict["generate_bushes"])
	var cfg_path := "user://course_search_settings.cfg"
	if FileAccess.file_exists(cfg_path):
		var cfg := ConfigFile.new()
		if cfg.load(cfg_path) == OK:
			var sec := "course_generation_" + q_key
			if cfg.has_section(sec) and cfg.has_section_key(sec, "generate_bushes"):
				return bool(cfg.get_value(sec, "generate_bushes"))
	return q_key != "low"


## Checks whether Ultra multi-tier native fescue, seed stalks & wildflowers are enabled for the specified quality.
## Defaults to false for Low/Medium/High and true for Ultra.
static func is_ultra_fescue_enabled_for_quality(scene_root: Node, quality: String) -> bool:
	var q_key := quality.to_lower()
	var g_settings := get_course_graphic_settings(scene_root)
	if g_settings.has(q_key) and g_settings[q_key] is Dictionary:
		var q_dict: Dictionary = g_settings[q_key]
		if q_dict.has("generate_ultra_fescue_wildflowers"):
			return bool(q_dict["generate_ultra_fescue_wildflowers"])
	for cfg_path in ["user://osm_download_settings.cfg", "user://course_search_settings.cfg"]:
		if FileAccess.file_exists(cfg_path):
			var cfg := ConfigFile.new()
			if cfg.load(cfg_path) == OK:
				var sec := "course_generation_" + q_key
				if cfg.has_section(sec) and cfg.has_section_key(sec, "generate_ultra_fescue_wildflowers"):
					return bool(cfg.get_value(sec, "generate_ultra_fescue_wildflowers"))
	return q_key == "ultra"


## Checks whether Ultra distant 3D mountain peaks & valley mist backdrop are enabled for the specified quality.
## Defaults to false for Low/Medium/High and true for Ultra.
static func is_ultra_mountain_scenery_enabled_for_quality(scene_root: Node, quality: String) -> bool:
	var q_key := quality.to_lower()
	var g_settings := get_course_graphic_settings(scene_root)
	if g_settings.has(q_key) and g_settings[q_key] is Dictionary:
		var q_dict: Dictionary = g_settings[q_key]
		if q_dict.has("generate_ultra_mountain_scenery"):
			return bool(q_dict["generate_ultra_mountain_scenery"])
	for cfg_path in ["user://osm_download_settings.cfg", "user://course_search_settings.cfg"]:
		if FileAccess.file_exists(cfg_path):
			var cfg := ConfigFile.new()
			if cfg.load(cfg_path) == OK:
				var sec := "course_generation_" + q_key
				if cfg.has_section(sec) and cfg.has_section_key(sec, "generate_ultra_mountain_scenery"):
					return bool(cfg.get_value(sec, "generate_ultra_mountain_scenery"))
	return q_key == "ultra"


## Shows or hides cart paths (and their collision) based on quality setting.
static func _apply_cart_paths_visibility(scene_root: Node, quality_arg: Variant = "High") -> void:
	if scene_root == null:
		return
	var quality_str := "High"
	if typeof(quality_arg) == TYPE_STRING:
		quality_str = str(quality_arg)
	elif typeof(quality_arg) == TYPE_BOOL:
		quality_str = "High" if bool(quality_arg) else "Low"

	var show_cart_paths := is_cart_paths_enabled_for_quality(scene_root, quality_str)
	var nodes_to_toggle: Array[Node] = []
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var curr: Node = stack.pop_back()
		if curr != null and curr != scene_root:
			var cname: String = String(curr.name).to_lower()
			if curr.is_in_group("cart_paths") or bool(curr.get_meta("is_cart_path", false)) or cname.begins_with("cartpath_"):
				if not nodes_to_toggle.has(curr):
					nodes_to_toggle.append(curr)
		for ch in curr.get_children():
			stack.append(ch)

	for node in nodes_to_toggle:
		if node is Node3D:
			(node as Node3D).visible = show_cart_paths
		if node is CollisionShape3D:
			var cs := node as CollisionShape3D
			cs.disabled = not show_cart_paths
			cs.set_deferred("disabled", not show_cart_paths)
		for sub in node.find_children("*", "Node", true, false):
			if sub is Node3D:
				(sub as Node3D).visible = show_cart_paths
			if sub is CollisionShape3D:
				var sub_cs := sub as CollisionShape3D
				sub_cs.disabled = not show_cart_paths
				sub_cs.set_deferred("disabled", not show_cart_paths)


## Shows or hides generated roads, clubhouses, houses and other buildings (and their collision).
## They appear on any graphics quality setting where enabled in download settings.
static func _apply_surrounding_features_visibility(scene_root: Node, quality_arg: Variant = "High") -> void:
	if scene_root == null:
		return
	var quality_str := "High"
	if typeof(quality_arg) == TYPE_STRING:
		quality_str = str(quality_arg)
	elif typeof(quality_arg) == TYPE_BOOL:
		quality_str = "High" if bool(quality_arg) else "Low"

	var show_features := is_surrounding_features_enabled_for_quality(scene_root, quality_str)

	var nodes_to_toggle: Array[Node] = []

	var tree := scene_root.get_tree() if scene_root.is_inside_tree() else Engine.get_main_loop() as SceneTree
	if tree != null:
		for g_name in ["roads", "buildings", "clubhouses", "houses", "business_buildings"]:
			for node in tree.get_nodes_in_group(g_name):
				if node != null and (node == scene_root or scene_root.is_ancestor_of(node) or node.is_ancestor_of(scene_root) or scene_root == tree.root):
					if not nodes_to_toggle.has(node):
						nodes_to_toggle.append(node)

	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var curr: Node = stack.pop_back()
		if curr != null and curr != scene_root:
			var cname: String = String(curr.name).to_lower()
			var is_target: bool = false
			if curr.is_in_group("roads") or curr.is_in_group("buildings") or curr.is_in_group("clubhouses") or curr.is_in_group("houses") or curr.is_in_group("business_buildings"):
				is_target = true
			elif bool(curr.get_meta("is_road", false)) or bool(curr.get_meta("is_building", false)):
				is_target = true
			elif cname.begins_with("road_") or cname.begins_with("house_") or cname.begins_with("clubhouse_") or cname.begins_with("building_") or cname.begins_with("business_") or cname.begins_with("commercial_"):
				is_target = true

			if is_target:
				if not nodes_to_toggle.has(curr):
					nodes_to_toggle.append(curr)

		for ch in curr.get_children():
			stack.append(ch)

	for node in nodes_to_toggle:
		if node is Node3D:
			(node as Node3D).visible = show_features
		if node is CollisionShape3D:
			var cs := node as CollisionShape3D
			cs.disabled = not show_features
			cs.set_deferred("disabled", not show_features)
		for sub in node.find_children("*", "Node", true, false):
			if sub is Node3D:
				(sub as Node3D).visible = show_features
			if sub is CollisionShape3D:
				var sub_cs := sub as CollisionShape3D
				sub_cs.disabled = not show_features
				sub_cs.set_deferred("disabled", not show_features)
