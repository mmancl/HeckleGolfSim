extends RefCounted
class_name HighFidelityLighting

## HighFidelityLighting
## Configures Forward+ desktop lighting, SSAO, SSR, crisp 4-split directional shadows,
## single-pass atmospheric depth haze, and calibrated AgX tonemapping for High graphics mode
## with smooth performance on mainstream PCs (no heavy SDFGI/SSIL voxel overhead).

const BACKDROP_HAZE_SHADER_PATH := "res://Courses/Environments/shaders/backdrop_aerial_haze.gdshader"
const ULTRA_HDRI_SKY_SHADER_PATH := "res://Courses/Environments/shaders/ultra_hdri_sky.gdshader"
const ULTRA_HDRI_SKY_PATH := "res://Courses/Environments/ultra/skies/partly_cloudy_puresky.hdr"
# Sun peak in partly_cloudy_puresky.hdr sits at u = 0.5950 -> azimuth (0.5950 - 0.5) * TAU = +0.5969026 rad from -Z
const ULTRA_HDRI_SUN_AZIMUTH_RAD := (0.5950 - 0.5) * TAU

static var _cached_original_env_settings: Dictionary = {}
static var _cached_original_light_settings: Dictionary = {}
static var _cached_original_skydome_settings: Dictionary = {}
static var _cached_original_tod_settings: Dictionary = {}
static var _ultra_filmic_lut_tex: ImageTexture = null
static var _ultra_broadcast_lut_3d_tex: ImageTexture3D = null
static var _ultra_broadcast_lut_key: String = ""
static var _projector_lut_3d_tex: ImageTexture3D = null
static var _projector_lut_key: String = ""
static var _cached_original_env_cam_attrs: Dictionary = {}
static var _cached_original_cam_attrs: Dictionary = {}
static var _ultra_physical_cam_attrs: CameraAttributesPhysical = null
static var _benchmark_fsr_mode_override: String = ""
static var _ultra_hdri_sky_tex: Texture2D = null
static var _ultra_hdri_sky_mat: ShaderMaterial = null
static var _ultra_hdri_env_ids: Dictionary = {}
static var _active_hdri_mood: String = ""
static var _active_hdri_sun_azimuth_rad: float = ULTRA_HDRI_SUN_AZIMUTH_RAD
static var _cached_original_compositors: Dictionary = {}
static var _ultra_compositor: Compositor = null
static var _ultra_clouds_fx: VolumetricCloudsCompositor = null
static var _ultra_contact_shadows_fx: ContactShadowsCompositor = null


static func get_fsr_scale_for_mode(mode: String) -> float:
	match mode.strip_edges():
		"Off (4x MSAA)", "Off", "MSAA 4x", "Native AA", "Native", "Native AA (100%)":
			return 1.0
		"Quality", "Quality (77%)":
			return 0.77
		"Balanced", "Balanced (67%)":
			return 0.67
		"Performance", "Performance (59%)":
			return 0.59
		_:
			return 1.0


static func is_msaa_mode(mode: String) -> bool:
	var m := mode.strip_edges().to_lower()
	return m == "off (4x msaa)" or m == "off" or m == "msaa 4x" or m == "msaa"


static func set_benchmark_fsr_mode_override(mode: String) -> void:
	_benchmark_fsr_mode_override = mode.strip_edges()


static func get_configured_fsr_mode() -> String:
	if not _benchmark_fsr_mode_override.is_empty():
		return _benchmark_fsr_mode_override
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gs: Node = ml.root.get_node_or_null("GlobalSettings")
		if gs != null and gs.range_settings != null and gs.range_settings.settings.has("fsr_mode"):
			return str(gs.range_settings.settings["fsr_mode"].value)
	return "Off (4x MSAA)"


static func get_configured_fsr_sharpness() -> float:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gs: Node = ml.root.get_node_or_null("GlobalSettings")
		if gs != null and gs.range_settings != null and gs.range_settings.settings.has("fsr_sharpness"):
			return clampf(float(gs.range_settings.settings["fsr_sharpness"].value), 0.0, 2.0)
	return 0.32


static func get_configured_projector_calibration() -> Dictionary:
	var cfg := {
		"enabled": false,
		"black_lift": 0.0,
		"gamma": 1.0,
		"contrast": 1.0,
	}
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var gs: Node = ml.root.get_node_or_null("GlobalSettings")
		if gs != null and gs.range_settings != null:
			var rs = gs.range_settings
			if rs.settings.has("projector_mode_enabled") and bool(rs.settings["projector_mode_enabled"].value):
				cfg["enabled"] = true
				if rs.settings.has("projector_black_lift"):
					cfg["black_lift"] = clampf(float(rs.settings["projector_black_lift"].value), 0.0, 0.20)
				if rs.settings.has("projector_gamma"):
					cfg["gamma"] = clampf(float(rs.settings["projector_gamma"].value), 0.75, 1.45)
				if rs.settings.has("projector_contrast"):
					cfg["contrast"] = clampf(float(rs.settings["projector_contrast"].value), 0.85, 1.30)
	return cfg


static func apply_fsr2_to_viewport(viewport: Viewport, quality_mode: String = "", sharpness: float = -1.0) -> void:
	if viewport == null or MobilePerformance.is_mobile():
		return
	var mode := quality_mode if not quality_mode.is_empty() else get_configured_fsr_mode()
	var sharp := sharpness if sharpness >= 0.0 else get_configured_fsr_sharpness()
	if "use_taa" in viewport:
		viewport.use_taa = false
	if is_msaa_mode(mode):
		if "msaa_3d" in viewport:
			viewport.msaa_3d = Viewport.MSAA_4X
		if "scaling_3d_mode" in viewport:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		if "scaling_3d_scale" in viewport:
			viewport.scaling_3d_scale = 1.0
		return
	if "msaa_3d" in viewport:
		viewport.msaa_3d = Viewport.MSAA_DISABLED
	if "scaling_3d_mode" in viewport:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	if "scaling_3d_scale" in viewport:
		viewport.scaling_3d_scale = get_fsr_scale_for_mode(mode)
	if "fsr_sharpness" in viewport:
		viewport.fsr_sharpness = clampf(sharp, 0.0, 2.0)


static func get_grass_density_config() -> Dictionary:
	var mode := str(get_ultra_setting("ultra_grass_density", "High (Full)"))
	match mode:
		"Balanced":
			return {"scale": 0.65, "visible": true, "mode": mode}
		"Low":
			return {"scale": 0.35, "visible": true, "mode": mode}
		"Off":
			return {"scale": 0.0, "visible": false, "mode": mode}
		_:
			return {"scale": 1.0, "visible": true, "mode": "High (Full)"}


static func get_ultra_setting(key: String, default_val: Variant) -> Variant:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null and gs.range_settings.settings.has(key):
			return gs.range_settings.settings[key].value
	return default_val


static func apply_display_calibration_live(scene_root: Node, quality: String = "") -> void:
	if scene_root == null or not scene_root.is_inside_tree():
		return
	var active_q := quality
	if active_q.is_empty():
		var ml := Engine.get_main_loop()
		if ml is SceneTree:
			var gs: Node = ml.root.get_node_or_null("GlobalSettings")
			if gs != null and gs.has_method("get_graphics_quality"):
				active_q = str(gs.get_graphics_quality())
	if active_q == "High" or active_q == "Ultra":
		apply_fsr2_to_viewport(scene_root.get_viewport())
	if active_q == "Ultra":
		sync_compositor_sub_toggles()
	var proj_cfg := get_configured_projector_calibration()
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is WorldEnvironment and node.environment != null:
			var env := node.environment as Environment
			if active_q == "Ultra":
				env.adjustment_enabled = true
				env.adjustment_contrast = 1.06 * (float(proj_cfg["contrast"]) if bool(proj_cfg["enabled"]) else 1.0)
				env.adjustment_color_correction = get_ultra_broadcast_lut_3d(
					float(proj_cfg["black_lift"]) if bool(proj_cfg["enabled"]) else 0.0,
					float(proj_cfg["gamma"]) if bool(proj_cfg["enabled"]) else 1.0,
					1.0
				)
			elif bool(proj_cfg["enabled"]):
				env.adjustment_enabled = true
				env.adjustment_contrast = float(proj_cfg["contrast"])
				env.adjustment_color_correction = _get_projector_only_lut_3d(
					float(proj_cfg["black_lift"]),
					float(proj_cfg["gamma"])
				)
			else:
				env.adjustment_enabled = false
				env.adjustment_contrast = 1.0
				env.adjustment_color_correction = null
			if active_q == "Ultra":
				var sdfgi_on := UltraHybridGI.is_sdfgi_requested()
				UltraHybridGI.apply_sdfgi_to_environment(env, sdfgi_on)
		for child in node.get_children():
			stack.append(child)
	if active_q == "Ultra":
		var hfb := scene_root.find_child("HighFidelityBuilder", true, false)
		if hfb != null and hfb.has_method("apply_live_sub_toggles"):
			hfb.call("apply_live_sub_toggles", scene_root)


static func apply(scene_root: Node) -> void:
	if scene_root == null or not scene_root.is_inside_tree():
		return

	# Enable AMD FSR 2.2 + RCAS on desktop (eliminates TAA blur & wasted MSAA bandwidth)
	var viewport = scene_root.get_viewport()
	if viewport != null:
		apply_fsr2_to_viewport(viewport)

	# 1. Configure Directional Soft Shadows & Shadow Atlas (SOFT_HIGH balances crisp edges + fast GPU filter)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH
	)
	RenderingServer.directional_shadow_atlas_set_size(4096, true)

	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var node = stack.pop_back()

		# 2. Tune WorldEnvironment / Sky3D (restore any Ultra-only Skydome/TimeOfDay overrides first)
		if node is WorldEnvironment and node.environment != null:
			var tod = node.get_node_or_null("TimeOfDay")
			if tod != null:
				_restore_tod_settings(tod)
			var skydome = node.get_node_or_null("Skydome")
			if skydome != null:
				_restore_skydome_settings(skydome)
				if "fog_visible" in skydome:
					skydome.fog_visible = false
			var env := node.environment as Environment
			var env_id: int = env.get_instance_id()
			if _cached_original_env_settings.has(env_id):
				var orig_env: Dictionary = _cached_original_env_settings[env_id]
				env.adjustment_enabled = orig_env.get("adjustment_enabled", false)
				env.adjustment_contrast = orig_env.get("adjustment_contrast", 1.0)
				env.adjustment_saturation = orig_env.get("adjustment_saturation", 1.0)
				env.adjustment_brightness = orig_env.get("adjustment_brightness", 1.0)
				env.adjustment_color_correction = orig_env.get("adjustment_color_correction", null)
				env.glow_hdr_threshold = orig_env.get("glow_hdr_threshold", 1.0)
				env.ssao_light_affect = orig_env.get("ssao_light_affect", 0.0)
				if env.sky != null and orig_env.has("sky_material"):
					env.sky.sky_material = orig_env.get("sky_material", null)
			_ultra_hdri_env_ids.erase(env_id)
			_apply_environment_settings(env)
			var proj_cfg := get_configured_projector_calibration()
			if bool(proj_cfg["enabled"]):
				env.adjustment_enabled = true
				env.adjustment_contrast = float(proj_cfg["contrast"])
				env.adjustment_color_correction = _get_projector_only_lut_3d(
					float(proj_cfg["black_lift"]),
					float(proj_cfg["gamma"])
				)
			_restore_env_camera_attributes(node)
			_restore_env_compositor(node)
			if node.camera_attributes != null and node.camera_attributes is CameraAttributesPractical:
				(node.camera_attributes as CameraAttributesPractical).dof_blur_far_enabled = false

		elif node is Camera3D:
			_restore_camera_attributes(node)
			if node.attributes != null and node.attributes is CameraAttributesPractical:
				(node.attributes as CameraAttributesPractical).dof_blur_far_enabled = false

		# 3. Tune Sun / DirectionalLight3D
		elif node is DirectionalLight3D:
			_apply_directional_light_settings(node)

		for child in node.get_children():
			stack.append(child)

	_apply_ultra_backdrop_haze(scene_root, false)


static func apply_ultra(scene_root: Node) -> void:
	if scene_root == null or not scene_root.is_inside_tree():
		return

	var is_course_scene: bool = MobilePerformance.is_ultra_course_scene(scene_root)
	var viewport = scene_root.get_viewport()
	if viewport != null:
		apply_fsr2_to_viewport(viewport)

	# Calibrated 4K Directional Shadow Atlas (260m 4-split: ~149 px/m at address, -5.5ms main + -3.5ms reflection GPU)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH
	)
	RenderingServer.directional_shadow_atlas_set_size(4096, true)

	var ultra_envs: Array[Environment] = []
	var sun_node: DirectionalLight3D = null
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var node = stack.pop_back()

		if node is WorldEnvironment and node.environment != null:
			var tod = node.get_node_or_null("TimeOfDay")
			if tod != null:
				if is_course_scene:
					_apply_ultra_tod_settings(tod)
				else:
					_restore_tod_settings(tod)
			_apply_ultra_environment_settings(node.environment)
			ultra_envs.append(node.environment)
			_apply_ultra_env_camera_attributes(node)
			if is_course_scene:
				_apply_ultra_env_compositor(node)
			else:
				_restore_env_compositor(node)
			var skydome = node.get_node_or_null("Skydome")
			if skydome != null:
				if is_course_scene:
					_apply_ultra_skydome_settings(skydome, scene_root)
				else:
					_restore_skydome_settings(skydome)

		elif node is Camera3D:
			# Ensure real 20-30km regional DEM horizon never clips against Camera far plane
			if node.far < 28000.0 and node.projection == Camera3D.PROJECTION_PERSPECTIVE:
				node.far = 28000.0
			node.cull_mask |= UltraPlanarWater.WATER_RENDER_LAYER_BIT | UltraPlanarWater.REFLECTION_EXCLUDE_LAYER_BIT
			_apply_ultra_camera_attributes(node)

		elif node.get("camera_3d_resource") != null:
			var pcam_res = node.get("camera_3d_resource")
			if pcam_res != null and "far" in pcam_res and float(pcam_res.get("far")) < 28000.0:
				pcam_res.set("far", 28000.0)

		elif node is DirectionalLight3D:
			_apply_ultra_directional_light_settings(node)
			if node.name == "SunLight" or sun_node == null:
				sun_node = node

		for child in node.get_children():
			stack.append(child)

	# Sync live SunLight direction into terrain, Ultra water, Ultra grass, and Ultra foliage shaders
	var sun_dir := Vector3(-0.45, -0.75, -0.45).normalized()
	if sun_node != null and sun_node.is_inside_tree():
		sun_dir = -(sun_node as Node3D).global_transform.basis.z.normalized()
		_sync_ultra_sun_direction(scene_root, sun_dir)

	var wlc = scene_root.get_node_or_null("WeatherLightingController")
	var is_rain_now := false
	var time_ratio_now := 1.0
	if wlc != null:
		if wlc.get("_is_rain") != null:
			is_rain_now = bool(wlc.get("_is_rain"))
		if wlc.get("_current_time_ratio") != null:
			time_ratio_now = float(wlc.get("_current_time_ratio"))

	var sun_hour_now := 13.25 * time_ratio_now
	UltraLightingGlobals.set_dusk_factor(UltraLightingGlobals.compute_dusk_factor_from_sun(sun_dir, sun_hour_now))

	for env in ultra_envs:
		_apply_ultra_hdri_sky_to_env(env, is_course_scene, sun_dir, sun_hour_now, is_rain_now)

	if wlc != null and wlc.has_method("refresh_cached_day_lighting"):
		wlc.call("refresh_cached_day_lighting")

	_apply_ultra_backdrop_haze(scene_root, true, Color(0.66, 0.79, 0.94))


static func get_ultra_hdri_rotation_rad(sun_dir: Vector3) -> float:
	var l_dir := (-sun_dir).normalized()
	var sun_az := atan2(l_dir.x, -l_dir.z)
	return _active_hdri_sun_azimuth_rad - sun_az


static func get_active_ultra_compositor_effects() -> Dictionary:
	return {
		"compositor": _ultra_compositor,
		"clouds": _ultra_clouds_fx,
		"contact_shadows": _ultra_contact_shadows_fx,
	}


static func _get_ultra_bool_setting(key: String, default_val: bool = true) -> bool:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null and gs.range_settings.settings.has(key):
			return bool(gs.range_settings.settings[key].value)
	return default_val


static func _ensure_ultra_compositor() -> Compositor:
	if _ultra_compositor != null:
		sync_compositor_sub_toggles()
		return _ultra_compositor
	_ultra_clouds_fx = VolumetricCloudsCompositor.new()
	_ultra_contact_shadows_fx = ContactShadowsCompositor.new()
	sync_compositor_sub_toggles()
	var comp := Compositor.new()
	# Volumetric clouds first (sky-only pixels), then Contact Shadows (opaque pixels) -> disjoint & fast!
	comp.compositor_effects = [_ultra_clouds_fx, _ultra_contact_shadows_fx]
	_ultra_compositor = comp
	return _ultra_compositor


static func sync_compositor_sub_toggles() -> void:
	if _ultra_clouds_fx != null:
		_ultra_clouds_fx.enabled = _get_ultra_bool_setting("ultra_volumetric_clouds_enabled", true)
	if _ultra_contact_shadows_fx != null:
		_ultra_contact_shadows_fx.enabled = _get_ultra_bool_setting("ultra_contact_shadows_enabled", true)


static func cleanup_static_resources(scene_root: Node = null) -> void:
	if scene_root != null and is_instance_valid(scene_root):
		var stack: Array[Node] = [scene_root]
		while not stack.is_empty():
			var node: Node = stack.pop_back()
			if node is WorldEnvironment:
				_restore_env_compositor(node as WorldEnvironment)
			for child in node.get_children():
				stack.append(child)
	if _ultra_clouds_fx != null:
		_ultra_clouds_fx.cleanup()
		_ultra_clouds_fx = null
	if _ultra_contact_shadows_fx != null:
		_ultra_contact_shadows_fx.cleanup()
		_ultra_contact_shadows_fx = null
	if _ultra_compositor != null:
		_ultra_compositor.compositor_effects = []
		_ultra_compositor = null
	_cached_original_compositors.clear()
	_cached_original_env_settings.clear()
	_cached_original_light_settings.clear()
	_cached_original_skydome_settings.clear()
	_cached_original_tod_settings.clear()
	_cached_original_env_cam_attrs.clear()
	_cached_original_cam_attrs.clear()
	_ultra_physical_cam_attrs = null
	_ultra_hdri_sky_mat = null
	_active_hdri_mood = ""
	_ultra_hdri_env_ids.clear()
	_ultra_broadcast_lut_3d_tex = null
	_ultra_broadcast_lut_key = ""
	_projector_lut_3d_tex = null
	_projector_lut_key = ""
	_ultra_filmic_lut_tex = null


static func _apply_ultra_env_compositor(we: WorldEnvironment) -> void:
	if we == null or RenderingServer.get_rendering_device() == null:
		return
	var wid := we.get_instance_id()
	if not _cached_original_compositors.has(wid):
		_cached_original_compositors[wid] = we.compositor
	we.compositor = _ensure_ultra_compositor()


static func _restore_env_compositor(we: WorldEnvironment) -> void:
	if we == null:
		return
	var wid := we.get_instance_id()
	if _cached_original_compositors.has(wid):
		we.compositor = _cached_original_compositors[wid]


static func _sync_ultra_sun_direction(scene_root: Node, sun_dir: Vector3) -> void:
	if scene_root == null:
		return
	for tname in ["UnifiedTerrain", "Terrain", "TerrainMesh"]:
		var terrain := scene_root.find_child(tname, true, false) as MeshInstance3D
		if terrain != null:
			if terrain.material_override is ShaderMaterial:
				(terrain.material_override as ShaderMaterial).set_shader_parameter("sun_direction", sun_dir)
			elif terrain.mesh != null and terrain.mesh.get_surface_count() > 0 and terrain.mesh.surface_get_material(0) is ShaderMaterial:
				(terrain.mesh.surface_get_material(0) as ShaderMaterial).set_shader_parameter("sun_direction", sun_dir)

	for ufg in scene_root.find_children("UltraFidelityGrass", "Node3D", true, false):
		if ufg.has_method("_sync_grass_sun_direction"):
			ufg.call("_sync_grass_sun_direction")

	var sky_rot := get_ultra_hdri_rotation_rad(sun_dir)
	for wnode in scene_root.find_children("*", "MeshInstance3D", true, false):
		var wmi := wnode as MeshInstance3D
		if wmi == null:
			continue
		if wmi.name.to_lower().begins_with("water") or bool(wmi.get_meta("is_water", false)):
			if wmi.mesh != null and wmi.mesh.get_surface_count() > 0 and wmi.mesh.surface_get_material(0) is ShaderMaterial:
				var wm := wmi.mesh.surface_get_material(0) as ShaderMaterial
				wm.set_shader_parameter("sun_direction", sun_dir)
				wm.set_shader_parameter("sky_rotation_rad", sky_rot)
		_sync_ultra_shader_sun_on_materials(wmi, sun_dir)

	for mmi_node in scene_root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := mmi_node as MultiMeshInstance3D
		if mmi == null:
			continue
		if mmi.material_override is ShaderMaterial:
			_set_sun_if_ultra_grass_or_foliage(mmi.material_override as ShaderMaterial, sun_dir)
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			for s_idx in range(mmi.multimesh.mesh.get_surface_count()):
				var sm := mmi.multimesh.mesh.surface_get_material(s_idx) as ShaderMaterial
				if sm != null:
					_set_sun_if_ultra_grass_or_foliage(sm, sun_dir)

	for cached_mat in MobilePerformance._ultra_tree_materials.values():
		if cached_mat is ShaderMaterial:
			_set_sun_if_ultra_grass_or_foliage(cached_mat as ShaderMaterial, sun_dir)


static func _sync_ultra_shader_sun_on_materials(mi: MeshInstance3D, sun_dir: Vector3) -> void:
	if mi.material_override is ShaderMaterial:
		_set_sun_if_ultra_grass_or_foliage(mi.material_override as ShaderMaterial, sun_dir)
	if mi.mesh != null:
		for s_idx in range(mi.mesh.get_surface_count()):
			var om := mi.get_surface_override_material(s_idx) as ShaderMaterial
			if om != null:
				_set_sun_if_ultra_grass_or_foliage(om, sun_dir)
			var sm := mi.mesh.surface_get_material(s_idx) as ShaderMaterial
			if sm != null:
				_set_sun_if_ultra_grass_or_foliage(sm, sun_dir)


static func _set_sun_if_ultra_grass_or_foliage(sm: ShaderMaterial, sun_dir: Vector3) -> void:
	if sm == null or sm.shader == null:
		return
	var sp := sm.shader.resource_path
	if sp.ends_with("grass_blades_ultra.gdshader") or sp.ends_with("foliage_ultra.gdshader"):
		sm.set_shader_parameter("sun_direction", sun_dir)


static func remove(scene_root: Node) -> void:
	if scene_root == null:
		return

	var viewport = scene_root.get_viewport()
	if viewport != null:
		if "use_taa" in viewport:
			viewport.use_taa = false
		if "msaa_3d" in viewport:
			viewport.msaa_3d = Viewport.MSAA_DISABLED
		if "scaling_3d_mode" in viewport:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		if "scaling_3d_scale" in viewport:
			viewport.scaling_3d_scale = 1.0

	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var node = stack.pop_back()
		if node is WorldEnvironment and node.environment != null:
			_restore_tod_settings(node.get_node_or_null("TimeOfDay"))
			_restore_skydome_settings(node.get_node_or_null("Skydome"))
			_restore_env_camera_attributes(node)
			_restore_env_compositor(node)
			_restore_environment_settings(node.environment)
		elif node is Camera3D:
			_restore_camera_attributes(node)
		elif node is DirectionalLight3D:
			_restore_directional_light_settings(node)

		for child in node.get_children():
			stack.append(child)

	_apply_ultra_backdrop_haze(scene_root, false)


static func _apply_environment_settings(env: Environment) -> void:
	if env == null:
		return

	var env_id = env.get_instance_id()
	if not _cached_original_env_settings.has(env_id):
		_cached_original_env_settings[env_id] = {
			"sdfgi_enabled": env.sdfgi_enabled,
			"ssil_enabled": env.ssil_enabled,
			"ssao_enabled": env.ssao_enabled,
			"ssr_enabled": env.ssr_enabled,
			"glow_enabled": env.glow_enabled,
			"glow_intensity": env.glow_intensity,
			"glow_bloom": env.glow_bloom,
			"glow_hdr_threshold": env.glow_hdr_threshold,
			"fog_enabled": env.fog_enabled,
			"fog_mode": env.fog_mode,
			"fog_light_color": env.fog_light_color,
			"fog_light_energy": env.fog_light_energy,
			"fog_sun_scatter": env.fog_sun_scatter,
			"fog_density": env.fog_density,
			"fog_sky_affect": env.fog_sky_affect,
			"fog_aerial_perspective": env.fog_aerial_perspective,
			"fog_depth_begin": env.get("fog_depth_begin") if "fog_depth_begin" in env else 10.0,
			"fog_depth_end": env.get("fog_depth_end") if "fog_depth_end" in env else 100.0,
			"fog_depth_curve": env.get("fog_depth_curve") if "fog_depth_curve" in env else 1.0,
			"volumetric_fog_enabled": env.volumetric_fog_enabled,
			"tonemap_mode": env.tonemap_mode,
			"tonemap_exposure": env.tonemap_exposure,
			"tonemap_white": env.tonemap_white,
			"ambient_light_source": env.ambient_light_source,
			"ambient_light_energy": env.ambient_light_energy,
			"ambient_light_sky_contribution": env.ambient_light_sky_contribution,
			"ambient_light_color": env.ambient_light_color,
			"ssao_light_affect": env.ssao_light_affect,
			"adjustment_enabled": env.adjustment_enabled,
			"adjustment_contrast": env.adjustment_contrast,
			"adjustment_saturation": env.adjustment_saturation,
			"adjustment_brightness": env.adjustment_brightness,
			"adjustment_color_correction": env.adjustment_color_correction,
			"sky_material": env.sky.sky_material if env.sky != null else null,
		}

	# Calibrated AgX / Filmic Tonemapping:
	# tonemap_white = 6.0 prevents highlight clipping on white silica sand and cumulus clouds
	if ClassDB.class_has_enum("Environment", "ToneMapper") and "TONE_MAPPER_AGX" in ClassDB.class_get_enum_constants("Environment", "ToneMapper"):
		env.tonemap_mode = 3 as Environment.ToneMapper
	else:
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.02
	env.tonemap_white = 6.0

	# Disable heavy SDFGI & SSIL (saves 6-10 ms/frame on mainstream PCs & eliminates voxel blotching)
	env.sdfgi_enabled = false
	env.ssil_enabled = false
	env.volumetric_fog_enabled = false

	# SSAO: Crisp contact & canopy pocket ambient occlusion
	env.ssao_enabled = true
	env.ssao_radius = 1.35
	env.ssao_intensity = 1.15
	env.ssao_power = 1.45
	env.ssao_detail = 0.55
	env.ssao_horizon = 0.06

	# Screen-Space Reflections (pond water reflections, capped at 32 steps for mainstream GPU speed)
	env.ssr_enabled = true
	env.ssr_max_steps = 32
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.25

	# Single-pass Atmospheric Depth Fog (crystal clear across playable holes and mid vistas,
	# gentle aerial perspective only far out toward horizon mountains)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.74, 0.84, 0.95)
	env.fog_light_energy = 0.82
	env.fog_sun_scatter = 0.08
	env.fog_density = 0.022
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.14
	if "fog_depth_begin" in env:
		env.set("fog_depth_begin", 1400.0)
	if "fog_depth_end" in env:
		env.set("fog_depth_end", 9500.0)
	if "fog_depth_curve" in env:
		env.set("fog_depth_curve", 1.85)

	# Incremental Sky Radiance (prevents per-frame full cubemap convolution spike)
	if env.sky != null:
		env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		env.sky.radiance_size = Sky.RADIANCE_SIZE_256

	# Balanced Daylight Sky IBL Fill (Crisp Warwick Hills shadow contrast)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.52
	env.ambient_light_energy = 0.28
	env.ambient_light_color = Color(0.68, 0.80, 0.94)

	# Subtle Natural HDR Highlight Bloom (glow_bloom=0.0 avoids full-screen softness/blur)
	env.glow_enabled = true
	env.glow_intensity = 0.15
	env.glow_bloom = 0.0


static func _restore_environment_settings(env: Environment) -> void:
	if env == null:
		return
	var env_id = env.get_instance_id()
	if not _cached_original_env_settings.has(env_id):
		return

	var orig = _cached_original_env_settings[env_id]
	env.sdfgi_enabled = orig.get("sdfgi_enabled", false)
	env.ssil_enabled = orig.get("ssil_enabled", false)
	env.ssao_enabled = orig.get("ssao_enabled", false)
	env.ssr_enabled = orig.get("ssr_enabled", false)
	env.glow_enabled = orig.get("glow_enabled", false)
	env.glow_intensity = orig.get("glow_intensity", 0.8)
	env.glow_bloom = orig.get("glow_bloom", 0.0)
	env.glow_hdr_threshold = orig.get("glow_hdr_threshold", 1.0)
	env.fog_enabled = orig.get("fog_enabled", false)
	env.fog_mode = orig.get("fog_mode", Environment.FOG_MODE_EXPONENTIAL)
	env.fog_light_color = orig.get("fog_light_color", Color(0.518, 0.553, 0.608, 1.0))
	env.fog_light_energy = orig.get("fog_light_energy", 1.0)
	env.fog_sun_scatter = orig.get("fog_sun_scatter", 0.0)
	env.fog_density = orig.get("fog_density", 0.01)
	env.fog_sky_affect = orig.get("fog_sky_affect", 1.0)
	env.fog_aerial_perspective = orig.get("fog_aerial_perspective", 0.0)
	if "fog_depth_begin" in env:
		env.set("fog_depth_begin", orig.get("fog_depth_begin", 10.0))
	if "fog_depth_end" in env:
		env.set("fog_depth_end", orig.get("fog_depth_end", 100.0))
	if "fog_depth_curve" in env:
		env.set("fog_depth_curve", orig.get("fog_depth_curve", 1.0))
	env.volumetric_fog_enabled = orig.get("volumetric_fog_enabled", false)
	env.tonemap_mode = orig.get("tonemap_mode", Environment.TONE_MAPPER_LINEAR)
	env.tonemap_exposure = orig.get("tonemap_exposure", 1.0)
	env.tonemap_white = orig.get("tonemap_white", 1.0)
	env.ambient_light_source = orig.get("ambient_light_source", Environment.AMBIENT_SOURCE_BG)
	env.ambient_light_energy = orig.get("ambient_light_energy", 1.0)
	env.ambient_light_sky_contribution = orig.get("ambient_light_sky_contribution", 1.0)
	env.ambient_light_color = orig.get("ambient_light_color", Color.WHITE)
	env.ssao_light_affect = orig.get("ssao_light_affect", 0.0)
	env.adjustment_enabled = orig.get("adjustment_enabled", false)
	env.adjustment_contrast = orig.get("adjustment_contrast", 1.0)
	env.adjustment_saturation = orig.get("adjustment_saturation", 1.0)
	env.adjustment_brightness = orig.get("adjustment_brightness", 1.0)
	env.adjustment_color_correction = orig.get("adjustment_color_correction", null)
	if env.sky != null and orig.has("sky_material"):
		env.sky.sky_material = orig.get("sky_material", null)
	_ultra_hdri_env_ids.erase(env_id)


static func _apply_directional_light_settings(light: DirectionalLight3D) -> void:
	if light == null:
		return
	var light_id = light.get_instance_id()
	if not _cached_original_light_settings.has(light_id):
		_cached_original_light_settings[light_id] = {
			"directional_shadow_mode": light.directional_shadow_mode,
			"directional_shadow_max_distance": light.directional_shadow_max_distance,
			"directional_shadow_blend_splits": light.directional_shadow_blend_splits,
			"directional_shadow_split_1": light.directional_shadow_split_1,
			"directional_shadow_split_2": light.directional_shadow_split_2,
			"directional_shadow_split_3": light.directional_shadow_split_3,
			"light_angular_distance": light.light_angular_distance,
			"shadow_bias": light.shadow_bias,
			"shadow_normal_bias": light.shadow_normal_bias,
			"light_energy": light.light_energy,
			"light_color": light.light_color
		}

	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_max_distance = 550.0
	light.directional_shadow_blend_splits = true
	light.directional_shadow_split_1 = 0.025  # Razor-sharp leaf & bunker lip shadows at tee address (0-15m)
	light.directional_shadow_split_2 = 0.10
	light.directional_shadow_split_3 = 0.32
	light.shadow_enabled = true
	light.shadow_opacity = 0.92
	light.light_color = Color(1.0, 0.96, 0.88)
	# Base on the cached original energy so switching Ultra -> High doesn't keep Ultra's brighter sun
	light.light_energy = maxf(float(_cached_original_light_settings[light_id].get("light_energy", light.light_energy)), 1.45)
	light.light_angular_distance = 0.35
	light.shadow_bias = 0.018
	light.shadow_normal_bias = 1.6


static func _restore_directional_light_settings(light: DirectionalLight3D) -> void:
	if light == null:
		return
	var light_id = light.get_instance_id()
	if not _cached_original_light_settings.has(light_id):
		return
	var orig = _cached_original_light_settings[light_id]
	light.directional_shadow_mode = orig.get("directional_shadow_mode", DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	light.directional_shadow_max_distance = orig.get("directional_shadow_max_distance", 500.0)
	light.directional_shadow_blend_splits = orig.get("directional_shadow_blend_splits", true)
	light.directional_shadow_split_1 = orig.get("directional_shadow_split_1", 0.05)
	light.directional_shadow_split_2 = orig.get("directional_shadow_split_2", 0.15)
	light.directional_shadow_split_3 = orig.get("directional_shadow_split_3", 0.40)
	light.light_angular_distance = orig.get("light_angular_distance", 0.0)
	light.shadow_bias = orig.get("shadow_bias", 0.03)
	light.shadow_normal_bias = orig.get("shadow_normal_bias", 2.0)
	if orig.has("light_energy"):
		light.light_energy = orig["light_energy"]
	if orig.has("light_color"):
		light.light_color = orig["light_color"]


static func get_ultra_physical_camera_attributes() -> CameraAttributesPhysical:
	if _ultra_physical_cam_attrs == null:
		var cap := CameraAttributesPhysical.new()
		cap.frustum_focal_length = 38.0
		cap.frustum_focus_distance = 120.0
		cap.frustum_near = 0.05
		cap.frustum_far = 28000.0
		cap.exposure_aperture = 5.6
		cap.exposure_shutter_speed = 125.0
		cap.exposure_sensitivity = 100.0
		# Project does not enable global use_physical_light_units yet (protects Low/Med/High/mobile lights),
		# so use gentle bounded EV auto-exposure tuned for non-physical daylight radiance.
		# Keep exposure metadata aligned with broadcast EV100 guidance (11.5..15.0) once physical lux units land in Phase 4.
		cap.auto_exposure_enabled = true
		cap.auto_exposure_scale = 0.25
		cap.auto_exposure_speed = 0.85
		cap.auto_exposure_min_exposure_value = -0.25
		cap.auto_exposure_max_exposure_value = 0.50
		cap.exposure_multiplier = 1.0
		cap.set_meta("broadcast_ev100_target_min", 11.5)
		cap.set_meta("broadcast_ev100_target_max", 15.0)
		_ultra_physical_cam_attrs = cap
	return _ultra_physical_cam_attrs


static func _apply_ultra_env_camera_attributes(we: WorldEnvironment) -> void:
	if we == null:
		return
	var wid := we.get_instance_id()
	if not _cached_original_env_cam_attrs.has(wid):
		_cached_original_env_cam_attrs[wid] = we.camera_attributes
	we.camera_attributes = get_ultra_physical_camera_attributes()


static func _restore_env_camera_attributes(we: WorldEnvironment) -> void:
	if we == null:
		return
	var wid := we.get_instance_id()
	if _cached_original_env_cam_attrs.has(wid):
		we.camera_attributes = _cached_original_env_cam_attrs[wid]


static func _apply_ultra_camera_attributes(cam: Camera3D) -> void:
	if cam == null:
		return
	var cid := cam.get_instance_id()
	if not _cached_original_cam_attrs.has(cid):
		_cached_original_cam_attrs[cid] = cam.attributes
	cam.attributes = get_ultra_physical_camera_attributes()


static func _restore_camera_attributes(cam: Camera3D) -> void:
	if cam == null:
		return
	var cid := cam.get_instance_id()
	if _cached_original_cam_attrs.has(cid):
		cam.attributes = _cached_original_cam_attrs[cid]


static func _rgb_to_hsv(c: Color) -> Vector3:
	var mx := maxf(c.r, maxf(c.g, c.b))
	var mn := minf(c.r, minf(c.g, c.b))
	var diff := mx - mn
	var h := 0.0
	if diff > 0.00001:
		if is_equal_approx(mx, c.r):
			h = fmod((c.g - c.b) / diff, 6.0)
		elif is_equal_approx(mx, c.g):
			h = (c.b - c.r) / diff + 2.0
		else:
			h = (c.r - c.g) / diff + 4.0
		h *= 60.0
		if h < 0.0:
			h += 360.0
	var s := (diff / mx) if mx > 0.00001 else 0.0
	return Vector3(h, s, mx)


static func _hsv_to_rgb(h_deg: float, s: float, v: float) -> Color:
	var h := fposmod(h_deg, 360.0) / 60.0
	var i := int(floor(h))
	var f := h - float(i)
	var p := v * (1.0 - s)
	var q := v * (1.0 - s * f)
	var t := v * (1.0 - s * (1.0 - f))
	match i:
		0:
			return Color(v, t, p, 1.0)
		1:
			return Color(q, v, p, 1.0)
		2:
			return Color(p, v, t, 1.0)
		3:
			return Color(p, q, v, 1.0)
		4:
			return Color(t, p, v, 1.0)
		_:
			return Color(v, p, q, 1.0)


static func _apply_filmic_channel_curve(t: float, shadow_w: float, hi_w: float, is_red: bool, is_green: bool, is_blue: bool) -> float:
	var smooth_s: float = t * t * (3.0 - 2.0 * t)
	var base: float = lerpf(t, smooth_s, 0.09)
	if t > 0.74:
		var ht: float = (t - 0.74) / 0.26
		base = lerpf(base, 1.0 - pow(1.0 - ht, 1.25) * 0.26, 0.30)
	if is_red:
		return clampf(base - 0.010 * shadow_w + 0.006 * hi_w, 0.0, 1.0)
	if is_green:
		return clampf(base - 0.002 * shadow_w + 0.002 * hi_w, 0.0, 1.0)
	if is_blue:
		return clampf(base + 0.014 * shadow_w - 0.004 * hi_w, 0.0, 1.0)
	return clampf(base, 0.0, 1.0)


static func _apply_projector_transfer(v: float, black_lift: float, gamma: float, contrast: float) -> float:
	var out_v := clampf(lerpf(black_lift, 1.0, v), 0.0, 1.0)
	if not is_equal_approx(gamma, 1.0):
		out_v = pow(maxf(out_v, 0.0), 1.0 / clampf(gamma, 0.5, 2.5))
	if not is_equal_approx(contrast, 1.0):
		out_v = clampf((out_v - 0.45) * contrast + 0.45, 0.0, 1.0)
	return clampf(out_v, 0.0, 1.0)


static func evaluate_broadcast_lut_color(color_in: Color, black_lift: float = 0.0, gamma: float = 1.0, contrast: float = 1.0) -> Color:
	# 1. Broadcast chlorophyll hue/saturation calibration:
	# Gently pull artificial lime/yellow-green (hue ~110-135) toward natural olive-emerald (~94-106)
	# while preserving sky blues, cream sand bunkers, and reds untouched.
	var hsv := _rgb_to_hsv(color_in)
	var h_deg := hsv.x
	var s := hsv.y
	var v := hsv.z
	if h_deg >= 72.0 and h_deg <= 152.0 and s > 0.14 and v > 0.06:
		var d := (h_deg - 115.0) / 36.0
		var green_w := exp(-d * d)
		var sat_w := clampf((s - 0.14) / 0.36, 0.0, 1.0)
		var w := green_w * sat_w
		var target_h := lerpf(h_deg, 100.0, 0.36)
		h_deg = lerpf(h_deg, target_h, w)
		s = clampf(s * (1.0 - 0.11 * w * clampf((s - 0.25) / 0.55, 0.0, 1.0)), 0.0, 1.0)
	var cal := _hsv_to_rgb(h_deg, s, v)

	# 2. Gentle filmic toe + cool slate shadow kiss + highlight shoulder rolloff
	var lum := 0.2126 * cal.r + 0.7152 * cal.g + 0.0722 * cal.b
	var shadow_fade_in: float = clampf(lum / 0.08, 0.0, 1.0)
	var shadow_fade_out: float = pow(clampf(1.0 - lum / 0.44, 0.0, 1.0), 1.5)
	var shadow_w: float = shadow_fade_in * shadow_fade_in * (3.0 - 2.0 * shadow_fade_in) * shadow_fade_out
	var hi_w: float = clampf((lum - 0.55) / 0.30, 0.0, 1.0) * clampf((1.0 - lum) / 0.15, 0.0, 1.0)

	var r_out := _apply_filmic_channel_curve(cal.r, shadow_w, hi_w, true, false, false)
	var g_out := _apply_filmic_channel_curve(cal.g, shadow_w, hi_w, false, true, false)
	var b_out := _apply_filmic_channel_curve(cal.b, shadow_w, hi_w, false, false, true)

	# 3. Optional Sim-Bay Projector black-lift / gamma / contrast
	if black_lift > 0.0001 or not is_equal_approx(gamma, 1.0) or not is_equal_approx(contrast, 1.0):
		r_out = _apply_projector_transfer(r_out, black_lift, gamma, contrast)
		g_out = _apply_projector_transfer(g_out, black_lift, gamma, contrast)
		b_out = _apply_projector_transfer(b_out, black_lift, gamma, contrast)

	return Color(r_out, g_out, b_out, 1.0)


static func get_ultra_broadcast_lut_3d(black_lift: float = 0.0, gamma: float = 1.0, contrast: float = 1.0) -> ImageTexture3D:
	var key := "%.3f|%.3f|%.3f" % [black_lift, gamma, contrast]
	if _ultra_broadcast_lut_3d_tex != null and _ultra_broadcast_lut_key == key:
		return _ultra_broadcast_lut_3d_tex

	const SIZE := 33
	const INV := 1.0 / float(SIZE - 1)
	var slices: Array[Image] = []
	slices.resize(SIZE)

	for zi in range(SIZE):
		var b_in := float(zi) * INV
		var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for yi in range(SIZE):
			var g_in := float(yi) * INV
			for xi in range(SIZE):
				var r_in := float(xi) * INV
				img.set_pixel(xi, yi, evaluate_broadcast_lut_color(Color(r_in, g_in, b_in, 1.0), black_lift, gamma, contrast))
		slices[zi] = img

	var tex3d := ImageTexture3D.new()
	var err := tex3d.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, slices)
	if err != OK:
		push_warning("[HighFidelityLighting] Failed to build 33x33x33 Broadcast AgX 3D LUT (err=%d)" % err)
		return null
	_ultra_broadcast_lut_3d_tex = tex3d
	_ultra_broadcast_lut_key = key
	return _ultra_broadcast_lut_3d_tex


static func _get_projector_only_lut_3d(black_lift: float, gamma: float) -> ImageTexture3D:
	var key := "%.3f|%.3f" % [black_lift, gamma]
	if _projector_lut_3d_tex != null and _projector_lut_key == key:
		return _projector_lut_3d_tex

	const SIZE := 17
	const INV := 1.0 / float(SIZE - 1)
	var slices: Array[Image] = []
	slices.resize(SIZE)
	for zi in range(SIZE):
		var b_in := float(zi) * INV
		var b_out := _apply_projector_transfer(b_in, black_lift, gamma, 1.0)
		var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for yi in range(SIZE):
			var g_in := float(yi) * INV
			var g_out := _apply_projector_transfer(g_in, black_lift, gamma, 1.0)
			for xi in range(SIZE):
				var r_in := float(xi) * INV
				var r_out := _apply_projector_transfer(r_in, black_lift, gamma, 1.0)
				img.set_pixel(xi, yi, Color(r_out, g_out, b_out, 1.0))
		slices[zi] = img

	var tex3d := ImageTexture3D.new()
	if tex3d.create(Image.FORMAT_RGBA8, SIZE, SIZE, SIZE, false, slices) != OK:
		return null
	_projector_lut_3d_tex = tex3d
	_projector_lut_key = key
	return _projector_lut_3d_tex


static func _get_ultra_filmic_lut() -> ImageTexture:
	if _ultra_filmic_lut_tex != null:
		return _ultra_filmic_lut_tex

	# Procedural 256x1 1D filmic LUT (Ultra-only):
	# - Gentle toe S-curve keeps deep shadows cool-blue & readable while preserving midtone separation and highlight rolloff
	# - Cool slate-blue tint in shadows, rich neutral-emerald midtones, clean unclipped white highlights
	var img := Image.create(256, 1, false, Image.FORMAT_RGBAH)
	for i in range(256):
		var t: float = float(i) / 255.0
		var smooth_s: float = t * t * (3.0 - 2.0 * t)
		var base: float = lerpf(t, smooth_s, 0.10)

		# Smooth highlight shoulder rolloff above 0.74 so sunlit sand and clouds retain detail
		if t > 0.74:
			var ht: float = (t - 0.74) / 0.26
			base = lerpf(base, 1.0 - pow(1.0 - ht, 1.25) * 0.26, 0.32)

		# Cool shadow tint peaking in lower shadows, fading smoothly to zero at pure black and midtones
		var shadow_fade_in: float = clampf(t / 0.08, 0.0, 1.0)
		var shadow_fade_out: float = pow(clampf(1.0 - t / 0.44, 0.0, 1.0), 1.5)
		var shadow_w: float = shadow_fade_in * shadow_fade_in * (3.0 - 2.0 * shadow_fade_in) * shadow_fade_out

		# Subtle warm sunlit kiss in upper midtones fading to zero at pure white
		var hi_w: float = clampf((t - 0.55) / 0.30, 0.0, 1.0) * clampf((1.0 - t) / 0.15, 0.0, 1.0)

		var r: float = clampf(base - 0.010 * shadow_w + 0.006 * hi_w, 0.0, 1.0)
		var g: float = clampf(base - 0.002 * shadow_w + 0.002 * hi_w, 0.0, 1.0)
		var b: float = clampf(base + 0.014 * shadow_w - 0.004 * hi_w, 0.0, 1.0)
		img.set_pixel(i, 0, Color(r, g, b, 1.0))

	_ultra_filmic_lut_tex = ImageTexture.create_from_image(img)
	return _ultra_filmic_lut_tex


static func _apply_ultra_environment_settings(env: Environment) -> void:
	if env == null:
		return
	_apply_environment_settings(env)

	# Calibrated AgX Daylight Cinema Grading (bright natural afternoon sun, cool readable shadows, unclipped highlights)
	var proj_cfg := get_configured_projector_calibration()
	var proj_on := bool(proj_cfg["enabled"])
	env.tonemap_exposure = 0.98
	env.tonemap_white = 6.2
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06 * (float(proj_cfg["contrast"]) if proj_on else 1.0)
	env.adjustment_saturation = 1.06
	env.adjustment_brightness = 1.00
	var lut_3d := get_ultra_broadcast_lut_3d(
		float(proj_cfg["black_lift"]) if proj_on else 0.0,
		float(proj_cfg["gamma"]) if proj_on else 1.0,
		1.0
	)
	env.adjustment_color_correction = lut_3d if lut_3d != null else _get_ultra_filmic_lut()

	# Crisp contact SSAO for grounded trunk bases & canopy undersides without crushing leaf interiors
	env.ssao_enabled = true
	env.ssao_radius = 1.45
	env.ssao_intensity = 1.32
	env.ssao_power = 1.35
	env.ssao_detail = 0.75
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.08

	# Screen-space indirect lighting (Ultra only): grounded sky & turf bounce without milky shadow wash
	env.ssil_enabled = true
	env.ssil_radius = 4.2
	env.ssil_intensity = 0.78
	env.ssil_sharpness = 0.96
	env.ssil_normal_rejection = 1.0

	# Pond water Screen-Space Reflections
	env.ssr_enabled = true
	env.ssr_max_steps = 40
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.25

	# Natural Rayleigh Atmospheric Aerial Perspective pushed beyond all 18 holes (0..1400m is crystal clear!)
	# Volumetric fog stays strictly OFF in clear daylight so sun-facing holes (Hole 2+) never develop a white veil
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.68, 0.82, 0.96)
	env.fog_light_energy = 0.78
	env.fog_sun_scatter = 0.01
	env.fog_density = 0.018
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.12
	if "fog_depth_begin" in env:
		env.set("fog_depth_begin", 1850.0)
	if "fog_depth_end" in env:
		env.set("fog_depth_end", 11500.0)
	if "fog_depth_curve" in env:
		env.set("fog_depth_curve", 1.9)

	env.volumetric_fog_enabled = false
	env.volumetric_fog_density = 0.00004
	env.volumetric_fog_albedo = Color(0.86, 0.92, 0.99)
	env.volumetric_fog_anisotropy = 0.12
	env.volumetric_fog_length = 720.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_ambient_inject = 0.02
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.88

	# Optional "Ultra+ SDFGI" Settings Toggle (Phase 4.2)
	UltraHybridGI.apply_sdfgi_to_environment(env, UltraHybridGI.is_sdfgi_requested())

	if env.sky != null:
		env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		env.sky.radiance_size = Sky.RADIANCE_SIZE_512

	# Photographic HDRI sky IBL fill + subtle SSIL bounce light keeping deep emerald canopy shadows
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.84
	env.ambient_light_energy = 0.34
	env.ambient_light_color = Color(0.66, 0.80, 0.97)

	env.glow_enabled = true
	env.glow_intensity = 0.06
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 3.0


static func _get_ultra_hdri_sky_texture() -> Texture2D:
	if _ultra_hdri_sky_tex != null:
		return _ultra_hdri_sky_tex
	if ResourceLoader.exists(ULTRA_HDRI_SKY_PATH):
		var loaded := load(ULTRA_HDRI_SKY_PATH) as Texture2D
		if loaded != null:
			_ultra_hdri_sky_tex = loaded
			return _ultra_hdri_sky_tex
	var abs_p := ProjectSettings.globalize_path(ULTRA_HDRI_SKY_PATH)
	if FileAccess.file_exists(abs_p):
		var img := Image.load_from_file(abs_p)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			_ultra_hdri_sky_tex = ImageTexture.create_from_image(img)
			return _ultra_hdri_sky_tex
	return null


static func _get_ultra_hdri_sky_material(sun_dir: Vector3, mood_id: String = "") -> ShaderMaterial:
	var chosen_mood := mood_id if not mood_id.is_empty() else "broken_cumulus"
	var entry := UltraLightingGlobals.load_hdri_texture_for_mood(chosen_mood)
	var tex: Texture2D = entry.get("texture") as Texture2D
	var spec: Dictionary = entry.get("spec", {})
	if tex == null:
		tex = _get_ultra_hdri_sky_texture()
	if tex == null or not ResourceLoader.exists(ULTRA_HDRI_SKY_SHADER_PATH):
		return null
	var created_fresh_mat := (_ultra_hdri_sky_mat == null)
	if created_fresh_mat:
		var sh := load(ULTRA_HDRI_SKY_SHADER_PATH) as Shader
		if sh == null:
			return null
		_ultra_hdri_sky_mat = ShaderMaterial.new()
		_ultra_hdri_sky_mat.shader = sh
		_ultra_hdri_sky_mat.set_shader_parameter("tint", Color(1.0, 1.0, 1.0))
		_ultra_hdri_sky_mat.set_shader_parameter("horizon_ground_color", Color(0.56, 0.68, 0.82))
	if created_fresh_mat or _active_hdri_mood != chosen_mood:
		_active_hdri_mood = chosen_mood
		_ultra_hdri_sky_tex = tex
		_active_hdri_sun_azimuth_rad = float(spec.get("sun_azimuth_rad", ULTRA_HDRI_SUN_AZIMUTH_RAD))
		_ultra_hdri_sky_mat.set_shader_parameter("panorama", tex)
		_ultra_hdri_sky_mat.set_shader_parameter("exposure", float(spec.get("exposure", 1.02)))
		var sky_mood_tuning := _get_ultra_hdri_mood_sky_tuning(chosen_mood)
		_ultra_hdri_sky_mat.set_shader_parameter("clear_sky_richness", float(sky_mood_tuning["clear_sky_richness"]))
		_ultra_hdri_sky_mat.set_shader_parameter("haze_blue_fill", float(sky_mood_tuning["haze_blue_fill"]))
		_ultra_hdri_sky_mat.set_shader_parameter("sky_brightness_scale", float(sky_mood_tuning["sky_brightness_scale"]))
		var fc = spec.get("fog_color", [0.66, 0.79, 0.94])
		if fc is Array and fc.size() >= 3:
			_ultra_hdri_sky_mat.set_shader_parameter("horizon_ground_color", Color(float(fc[0]), float(fc[1]), float(fc[2])))
	_ultra_hdri_sky_mat.set_shader_parameter("rotation_rad", get_ultra_hdri_rotation_rad(sun_dir))
	return _ultra_hdri_sky_mat


static func _get_ultra_hdri_mood_sky_tuning(mood_id: String) -> Dictionary:
	match mood_id:
		"clear_midday":
			return {"clear_sky_richness": 1.05, "haze_blue_fill": 0.85, "sky_brightness_scale": 0.80}
		"broken_cumulus", "crisp_morning":
			return {"clear_sky_richness": 0.88, "haze_blue_fill": 0.45, "sky_brightness_scale": 0.85}
		"golden_hour", "misty_alpine_dawn":
			return {"clear_sky_richness": 0.35, "haze_blue_fill": 0.15, "sky_brightness_scale": 0.92}
		_:
			return {"clear_sky_richness": 0.0, "haze_blue_fill": 0.0, "sky_brightness_scale": 1.0}


static func _resolve_ultra_fog_density(spec: Dictionary) -> float:
	# Scale HDRI manifest densities down into ultra-crisp range (prevents whiteout on sun-facing holes too!)
	return clampf(float(spec.get("fog_density", 0.0018)) * 0.05, 0.00006, 0.00024)


static func _resolve_ultra_fog_color(spec: Dictionary) -> Color:
	var crisp_blue := Color(0.68, 0.82, 0.96)
	var fc = spec.get("fog_color", [0.68, 0.82, 0.96])
	if fc is Array and fc.size() >= 3:
		var raw := Color(float(fc[0]), float(fc[1]), float(fc[2]))
		# Softly neutralize overly warm amber/brown sky-manifest tints so fog reads as clean air, not smoke
		var warmth := clampf((raw.r - raw.b) * 2.2, 0.0, 1.0)
		return raw.lerp(crisp_blue, lerpf(0.18, 0.58, warmth))
	return crisp_blue


static func _apply_ultra_hdri_sky_to_env(env: Environment, use_hdri: bool, sun_dir: Vector3, sun_hour: float = 13.25, is_rain: bool = false) -> void:
	if env == null or env.sky == null:
		return
	var env_id: int = env.get_instance_id()
	if use_hdri:
		var mood := UltraLightingGlobals.select_hdri_mood_for_conditions(sun_hour, is_rain)
		var mat := _get_ultra_hdri_sky_material(sun_dir, mood)
		if mat != null:
			var spec := UltraLightingGlobals.get_hdri_spec(mood)
			var fog_col := _resolve_ultra_fog_color(spec)
			env.sky.sky_material = mat
			env.sky.radiance_size = Sky.RADIANCE_SIZE_512
			var mist_needed: bool = is_rain or (sun_hour < 8.0)
			env.volumetric_fog_enabled = mist_needed
			env.volumetric_fog_density = _resolve_ultra_fog_density(spec) if mist_needed else 0.00002
			env.fog_light_color = fog_col
			env.volumetric_fog_albedo = fog_col.lerp(Color(0.92, 0.95, 1.0), 0.35)
			_ultra_hdri_env_ids[env_id] = true
			return
	if _cached_original_env_settings.has(env_id) and _cached_original_env_settings[env_id].has("sky_material"):
		env.sky.sky_material = _cached_original_env_settings[env_id].get("sky_material", null)
	if not use_hdri:
		_ultra_hdri_env_ids.erase(env_id)


static func sync_ultra_sky_for_weather(scene_root: Node, time_ratio: float, is_rain: bool, sun_hour_override: float = -1.0) -> void:
	if scene_root == null or not MobilePerformance.is_ultra_course_scene(scene_root):
		return
	var sun_dir := Vector3(-0.45, -0.75, -0.45).normalized()
	var sun_node: DirectionalLight3D = null
	var envs: Array[Environment] = []
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var node = stack.pop_back()
		if node is WorldEnvironment and node.environment != null:
			envs.append(node.environment)
		elif node is DirectionalLight3D:
			if node.name == "SunLight" or sun_node == null:
				sun_node = node
		for child in node.get_children():
			stack.append(child)
	if sun_node != null and sun_node.is_inside_tree():
		sun_dir = -(sun_node as Node3D).global_transform.basis.z.normalized()
	var sun_hour := sun_hour_override if sun_hour_override >= 0.0 else (13.25 * clampf(time_ratio, 0.0, 1.0))
	var show_hdri: bool = is_rain or (sun_hour >= 5.0) or (time_ratio >= 0.35)
	var mood := UltraLightingGlobals.select_hdri_mood_for_conditions(sun_hour, is_rain)
	var spec := UltraLightingGlobals.get_hdri_spec(mood)
	var mist_needed: bool = is_rain or (sun_hour < 8.0)
	for env in envs:
		var env_id: int = env.get_instance_id()
		if not _ultra_hdri_env_ids.has(env_id) or env.sky == null:
			continue
		if show_hdri:
			var mat := _get_ultra_hdri_sky_material(sun_dir, mood)
			if mat != null:
				var fog_col := _resolve_ultra_fog_color(spec)
				env.sky.sky_material = mat
				env.volumetric_fog_enabled = mist_needed
				env.volumetric_fog_density = _resolve_ultra_fog_density(spec) if mist_needed else 0.00002
				env.fog_light_color = fog_col
				env.volumetric_fog_albedo = fog_col.lerp(Color(0.92, 0.95, 1.0), 0.35)
		elif _cached_original_env_settings.has(env_id) and _cached_original_env_settings[env_id].has("sky_material"):
			env.sky.sky_material = _cached_original_env_settings[env_id].get("sky_material", null)
		# Keep depth fog strictly outside playable course holes on sunny holes (clear Holes 1-18!)
		if not is_rain:
			env.fog_mode = Environment.FOG_MODE_DEPTH
			env.fog_density = 0.018
			if "fog_depth_begin" in env:
				env.set("fog_depth_begin", 1850.0)
			if "fog_depth_end" in env:
				env.set("fog_depth_end", 11500.0)
			if "fog_depth_curve" in env:
				env.set("fog_depth_curve", 1.9)
	# Sync Phase 4 cloud shadow manager & ReflectionProbes + Phase 6 dusk glow
	UltraLightingGlobals.set_dusk_factor(UltraLightingGlobals.compute_dusk_factor_from_sun(sun_dir, sun_hour))
	var csm := scene_root.find_child(UltraCloudShadowManager.NODE_NAME, true, false) as UltraCloudShadowManager
	if csm != null:
		csm.set_weather_state(sun_hour, is_rain)
	var hgi := scene_root.find_child(UltraHybridGI.NODE_NAME, true, false) as UltraHybridGI
	if hgi != null:
		hgi.refresh_probes_if_needed(sun_dir)
	# Sync HDRI sky panorama & rotation into Ultra water shaders
	var sky_rot := get_ultra_hdri_rotation_rad(sun_dir)
	if _ultra_hdri_sky_tex != null:
		for wnode in scene_root.find_children("*", "MeshInstance3D", true, false):
			var wmi := wnode as MeshInstance3D
			if wmi != null and (wmi.name.to_lower().begins_with("water") or bool(wmi.get_meta("is_water", false))):
				if wmi.mesh != null and wmi.mesh.get_surface_count() > 0 and wmi.mesh.surface_get_material(0) is ShaderMaterial:
					var wm := wmi.mesh.surface_get_material(0) as ShaderMaterial
					wm.set_shader_parameter("sky_panorama", _ultra_hdri_sky_tex)
					wm.set_shader_parameter("sky_rotation_rad", sky_rot)
					wm.set_shader_parameter("sun_direction", sun_dir)


static func _apply_ultra_directional_light_settings(light: DirectionalLight3D) -> void:
	if light == null:
		return
	_apply_directional_light_settings(light)
	# Phase 7 (revised): keep long shadow reach so distant trees stay grounded; 4K atlas
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_max_distance = 620.0
	light.directional_shadow_blend_splits = true
	light.directional_shadow_split_1 = 0.024
	light.directional_shadow_split_2 = 0.095
	light.directional_shadow_split_3 = 0.30
	light.directional_shadow_fade_start = 0.9
	light.shadow_opacity = 0.91
	light.light_color = Color(1.0, 0.955, 0.87)
	light.light_energy = maxf(light.light_energy, 2.05)
	light.light_angular_distance = 0.40
	light.shadow_bias = 0.014
	light.shadow_normal_bias = 1.15


static func _apply_ultra_tod_settings(tod: Node) -> void:
	if tod == null:
		return
	var tid := tod.get_instance_id()
	if not _cached_original_tod_settings.has(tid):
		var snap := {}
		for prop in ["latitude", "month", "day"]:
			if prop in tod:
				snap[prop] = tod.get(prop)
		_cached_original_tod_settings[tid] = snap
	# Set 48.5N October so 13.25h sits at a natural ~33 deg afternoon sun elevation (keeps total_hours = 13.25)
	if "latitude" in tod:
		tod.set("latitude", 48.5)
	if "month" in tod:
		tod.set("month", 10)
	if tod.has_method("_update_celestial_coords"):
		tod.call("_update_celestial_coords")


static func _restore_tod_settings(tod: Node) -> void:
	if tod == null:
		return
	var tid := tod.get_instance_id()
	if not _cached_original_tod_settings.has(tid):
		return
	var orig: Dictionary = _cached_original_tod_settings[tid]
	for prop in orig.keys():
		if prop in tod:
			tod.set(prop, orig[prop])
	if tod.has_method("_update_celestial_coords"):
		tod.call("_update_celestial_coords")


static func _apply_ultra_skydome_settings(skydome: Node, scene_root: Node = null) -> void:
	if skydome == null:
		return
	if scene_root != null and not MobilePerformance.is_ultra_course_scene(scene_root):
		_restore_skydome_settings(skydome)
		return
	var sid := skydome.get_instance_id()
	if not _cached_original_skydome_settings.has(sid):
		var snap := {}
		for prop in [
			"fog_visible", "ground_color", "clouds_coverage", "clouds_thickness", "clouds_intensity",
			"clouds_cumulus_visible", "clouds_cumulus_coverage", "clouds_cumulus_thickness",
			"clouds_cumulus_absorption", "clouds_cumulus_intensity", "clouds_cumulus_size",
			"clouds_cumulus_day_color", "clouds_cumulus_horizon_light_color",
			"atm_day_tint", "atm_horizon_light_tint", "atm_mie", "atm_turbidity", "atm_sun_mie_intensity"
		]:
			if prop in skydome:
				snap[prop] = skydome.get(prop)
		_cached_original_skydome_settings[sid] = snap

	var overrides := {
		"fog_visible": false,
		"ground_color": Color(0.56, 0.65, 0.74),
		"clouds_coverage": 0.16,
		"clouds_thickness": 0.70,
		"clouds_intensity": 4.2,
		"clouds_cumulus_visible": true,
		"clouds_cumulus_coverage": 0.58,
		"clouds_cumulus_thickness": 0.068,
		"clouds_cumulus_absorption": 3.35,
		"clouds_cumulus_intensity": 1.24,
		"clouds_cumulus_size": 0.68,
		"clouds_cumulus_day_color": Color(1.0, 0.98, 0.95),
		"clouds_cumulus_horizon_light_color": Color(0.83, 0.86, 0.92),
		"atm_day_tint": Color(0.74, 0.84, 0.96),
		"atm_horizon_light_tint": Color(0.92, 0.92, 0.90),
		"atm_mie": 0.16,
		"atm_turbidity": 0.008,
		"atm_sun_mie_intensity": 1.35,
	}
	for prop in overrides.keys():
		if prop in skydome:
			skydome.set(prop, overrides[prop])


static func _restore_skydome_settings(skydome: Node) -> void:
	if skydome == null:
		return
	var sid := skydome.get_instance_id()
	if not _cached_original_skydome_settings.has(sid):
		return
	var orig: Dictionary = _cached_original_skydome_settings[sid]
	for prop in orig.keys():
		if prop in skydome:
			skydome.set(prop, orig[prop])


static func _apply_ultra_backdrop_haze(scene_root: Node, enabled: bool, haze_color: Color = Color(0.73, 0.81, 0.91)) -> void:
	if scene_root == null:
		return
	# 1. Sync calibrated atmospheric sky-blue haze into LIT 3D UltraDistantMountains on course scenes
	if enabled and MobilePerformance.is_ultra_course_scene(scene_root):
		var alpine_ring := scene_root.get_node_or_null("UltraDistantMountains/AlpineMountainRing") as MeshInstance3D
		if alpine_ring != null and alpine_ring.mesh != null and alpine_ring.mesh.get_surface_count() > 0:
			var m_mat := alpine_ring.mesh.surface_get_material(0) as ShaderMaterial
			if m_mat != null:
				m_mat.set_shader_parameter("sky_haze_col", Color(0.34, 0.46, 0.62))

	# 2. Apply or remove atmospheric aerial-perspective overlay on 2D MountainBackdrop (range / minigames)
	var backdrop := scene_root.get_node_or_null("MountainBackdrop/MountainMesh") as MeshInstance3D
	if backdrop == null:
		return
	if not enabled:
		if backdrop.material_overlay is ShaderMaterial:
			var sm := backdrop.material_overlay as ShaderMaterial
			if sm.shader != null and sm.shader.resource_path == BACKDROP_HAZE_SHADER_PATH:
				backdrop.material_overlay = null
		return
	if not ResourceLoader.exists(BACKDROP_HAZE_SHADER_PATH):
		return
	var base_mat := backdrop.material_override as StandardMaterial3D
	if base_mat == null or base_mat.albedo_texture == null:
		return
	var overlay_mat := backdrop.material_overlay as ShaderMaterial
	if overlay_mat == null or overlay_mat.shader == null or overlay_mat.shader.resource_path != BACKDROP_HAZE_SHADER_PATH:
		overlay_mat = ShaderMaterial.new()
		overlay_mat.shader = load(BACKDROP_HAZE_SHADER_PATH) as Shader
		backdrop.material_overlay = overlay_mat
	overlay_mat.set_shader_parameter("backdrop_tex", base_mat.albedo_texture)
	overlay_mat.set_shader_parameter("haze_color", Color(0.56, 0.70, 0.88))
	overlay_mat.set_shader_parameter("base_tint", base_mat.albedo_color)
	overlay_mat.set_shader_parameter("haze_amount", 0.38)
	overlay_mat.set_shader_parameter("desaturation", 0.36)
	overlay_mat.set_shader_parameter("day_factor", 1.0)
	overlay_mat.set_shader_parameter("alpha_cutoff", base_mat.alpha_scissor_threshold)

