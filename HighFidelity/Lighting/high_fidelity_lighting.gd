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
static var _ultra_hdri_sky_tex: Texture2D = null
static var _ultra_hdri_sky_mat: ShaderMaterial = null
static var _ultra_hdri_env_ids: Dictionary = {}

static func apply(scene_root: Node) -> void:
	if scene_root == null or not scene_root.is_inside_tree():
		return

	# Configure clean MSAA anti-aliasing without TAA temporal motion blur
	var viewport = scene_root.get_viewport()
	if viewport != null:
		if "use_taa" in viewport:
			viewport.use_taa = false
		if "msaa_3d" in viewport:
			viewport.msaa_3d = Viewport.MSAA_4X
		if "scaling_3d_mode" in viewport:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		if "scaling_3d_scale" in viewport:
			viewport.scaling_3d_scale = 1.0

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
			if node.camera_attributes != null and node.camera_attributes is CameraAttributesPractical:
				(node.camera_attributes as CameraAttributesPractical).dof_blur_far_enabled = false

		elif node is Camera3D:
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
		if is_course_scene:
			if "use_taa" in viewport:
				viewport.use_taa = true
			if "msaa_3d" in viewport:
				viewport.msaa_3d = Viewport.MSAA_2X
		else:
			if "use_taa" in viewport:
				viewport.use_taa = false
			if "msaa_3d" in viewport:
				viewport.msaa_3d = Viewport.MSAA_4X
		if "scaling_3d_mode" in viewport:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		if "scaling_3d_scale" in viewport:
			viewport.scaling_3d_scale = 1.0

	# Crisp 8K Directional Shadow Atlas + High-Precision Soft Shadow Filter for dappled canopy shadows
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH
	)
	RenderingServer.directional_shadow_atlas_set_size(8192, true)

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
			if node.camera_attributes != null and node.camera_attributes is CameraAttributesPractical:
				(node.camera_attributes as CameraAttributesPractical).dof_blur_far_enabled = false
			var skydome = node.get_node_or_null("Skydome")
			if skydome != null:
				if is_course_scene:
					_apply_ultra_skydome_settings(skydome, scene_root)
				else:
					_restore_skydome_settings(skydome)

		elif node is Camera3D:
			if node.attributes != null and node.attributes is CameraAttributesPractical:
				(node.attributes as CameraAttributesPractical).dof_blur_far_enabled = false
			# Ensure distant 3D alpine mountain range (up to 2,800m) never clips against Camera far plane
			if node.far < 4500.0 and node.projection == Camera3D.PROJECTION_PERSPECTIVE:
				node.far = 4500.0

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

	for env in ultra_envs:
		_apply_ultra_hdri_sky_to_env(env, is_course_scene and not is_rain_now and time_ratio_now >= 0.72, sun_dir)

	if wlc != null and wlc.has_method("refresh_cached_day_lighting"):
		wlc.call("refresh_cached_day_lighting")

	_apply_ultra_backdrop_haze(scene_root, true, Color(0.66, 0.79, 0.94))


static func get_ultra_hdri_rotation_rad(sun_dir: Vector3) -> float:
	var l_dir := (-sun_dir).normalized()
	var sun_az := atan2(l_dir.x, -l_dir.z)
	return ULTRA_HDRI_SUN_AZIMUTH_RAD - sun_az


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

	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var node = stack.pop_back()
		if node is WorldEnvironment and node.environment != null:
			_restore_tod_settings(node.get_node_or_null("TimeOfDay"))
			_restore_skydome_settings(node.get_node_or_null("Skydome"))
			_restore_environment_settings(node.environment)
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

	# Single-pass Atmospheric Depth Fog (crystal clear across playable hole distances 0-380m,
	# gentle aerial perspective only near far culling/horizon boundary 380m-1500m)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.76, 0.85, 0.95)
	env.fog_light_energy = 0.85
	env.fog_sun_scatter = 0.15
	env.fog_density = 0.45
	env.fog_sky_affect = 0.15
	env.fog_aerial_perspective = 0.25
	if "fog_depth_begin" in env:
		env.set("fog_depth_begin", 380.0)
	if "fog_depth_end" in env:
		env.set("fog_depth_end", 1500.0)
	if "fog_depth_curve" in env:
		env.set("fog_depth_curve", 1.6)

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
	env.tonemap_exposure = 1.12
	env.tonemap_white = 7.2
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.02
	env.adjustment_saturation = 1.02
	env.adjustment_brightness = 1.00
	env.adjustment_color_correction = _get_ultra_filmic_lut()

	# Crisp contact SSAO for grounded trunk bases & canopy undersides without crushing leaf interiors
	env.ssao_enabled = true
	env.ssao_radius = 1.45
	env.ssao_intensity = 1.32
	env.ssao_power = 1.35
	env.ssao_detail = 0.75
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.08

	# Screen-space indirect lighting (Ultra only): lively sky & turf bounce light in shadows
	env.ssil_enabled = true
	env.ssil_radius = 4.5
	env.ssil_intensity = 1.15
	env.ssil_sharpness = 0.96
	env.ssil_normal_rejection = 1.0

	# Pond water Screen-Space Reflections
	env.ssr_enabled = true
	env.ssr_max_steps = 40
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.25

	# Natural Rayleigh Atmospheric Aerial Perspective (crystal clear foreground/mid-fairway, gentle blue depth on far treelines)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.66, 0.79, 0.94)
	env.fog_light_energy = 0.95
	env.fog_sun_scatter = 0.28
	env.fog_density = 0.18
	env.fog_sky_affect = 0.05
	env.fog_aerial_perspective = 0.52
	if "fog_depth_begin" in env:
		env.set("fog_depth_begin", 165.0)
	if "fog_depth_end" in env:
		env.set("fog_depth_end", 1600.0)
	if "fog_depth_curve" in env:
		env.set("fog_depth_curve", 1.45)

	if env.sky != null:
		env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		env.sky.radiance_size = Sky.RADIANCE_SIZE_512

	# Photographic HDRI sky IBL fill + SSIL bounce light so shaded trees and rough stay naturally lit
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.78
	env.ambient_light_energy = 0.44
	env.ambient_light_color = Color(0.68, 0.82, 0.98)

	env.glow_enabled = true
	env.glow_intensity = 0.16
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.35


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


static func _get_ultra_hdri_sky_material(sun_dir: Vector3) -> ShaderMaterial:
	var tex := _get_ultra_hdri_sky_texture()
	if tex == null or not ResourceLoader.exists(ULTRA_HDRI_SKY_SHADER_PATH):
		return null
	if _ultra_hdri_sky_mat == null:
		var sh := load(ULTRA_HDRI_SKY_SHADER_PATH) as Shader
		if sh == null:
			return null
		_ultra_hdri_sky_mat = ShaderMaterial.new()
		_ultra_hdri_sky_mat.shader = sh
		_ultra_hdri_sky_mat.set_shader_parameter("panorama", tex)
		_ultra_hdri_sky_mat.set_shader_parameter("exposure", 1.02)
		_ultra_hdri_sky_mat.set_shader_parameter("tint", Color(1.0, 1.0, 1.0))
		_ultra_hdri_sky_mat.set_shader_parameter("horizon_ground_color", Color(0.56, 0.68, 0.82))
	_ultra_hdri_sky_mat.set_shader_parameter("rotation_rad", get_ultra_hdri_rotation_rad(sun_dir))
	return _ultra_hdri_sky_mat


static func _apply_ultra_hdri_sky_to_env(env: Environment, use_hdri: bool, sun_dir: Vector3) -> void:
	if env == null or env.sky == null:
		return
	var env_id: int = env.get_instance_id()
	if use_hdri:
		var mat := _get_ultra_hdri_sky_material(sun_dir)
		if mat != null:
			env.sky.sky_material = mat
			env.sky.radiance_size = Sky.RADIANCE_SIZE_512
			_ultra_hdri_env_ids[env_id] = true
			return
	if _cached_original_env_settings.has(env_id) and _cached_original_env_settings[env_id].has("sky_material"):
		env.sky.sky_material = _cached_original_env_settings[env_id].get("sky_material", null)
	if not use_hdri:
		_ultra_hdri_env_ids.erase(env_id)


static func sync_ultra_sky_for_weather(scene_root: Node, time_ratio: float, is_rain: bool) -> void:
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
	var show_hdri: bool = (not is_rain) and (time_ratio >= 0.72)
	for env in envs:
		var env_id: int = env.get_instance_id()
		if not _ultra_hdri_env_ids.has(env_id) or env.sky == null:
			continue
		if show_hdri:
			var mat := _get_ultra_hdri_sky_material(sun_dir)
			if mat != null:
				env.sky.sky_material = mat
		elif _cached_original_env_settings.has(env_id) and _cached_original_env_settings[env_id].has("sky_material"):
			env.sky.sky_material = _cached_original_env_settings[env_id].get("sky_material", null)


static func _apply_ultra_directional_light_settings(light: DirectionalLight3D) -> void:
	if light == null:
		return
	_apply_directional_light_settings(light)
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_max_distance = 540.0
	light.directional_shadow_blend_splits = true
	light.directional_shadow_split_1 = 0.022
	light.directional_shadow_split_2 = 0.088
	light.directional_shadow_split_3 = 0.28
	light.shadow_opacity = 0.88
	light.light_color = Color(1.0, 0.955, 0.87)
	light.light_energy = maxf(light.light_energy, 2.35)
	light.light_angular_distance = 0.38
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

