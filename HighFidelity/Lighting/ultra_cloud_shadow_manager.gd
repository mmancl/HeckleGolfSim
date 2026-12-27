extends Node
class_name UltraCloudShadowManager

## UltraCloudShadowManager (Phase 4.3 + 4.4)
## Keeps volumetric 3D sky clouds, synchronized 512x512 world-space ground cloud shadows,
## screen-space contact shadow sun direction, and dynamic weather wetness/dew in 100% lockstep.

const NODE_NAME := "UltraCloudShadowManager"

var clouds_compositor: VolumetricCloudsCompositor = null
var contact_shadows_compositor: ContactShadowsCompositor = null
var _course_root: Node = null
var _sun_node: DirectionalLight3D = null
var _wind_offset: Vector2 = Vector2.ZERO
var _cloud_coverage: float = 0.42
var _cloud_scale_m: float = 3600.0
var _cloud_altitude_m: float = 1220.0
var _cloud_shadow_strength: float = 0.34
var _wind_dir: Vector2 = Vector2(0.84, 0.54).normalized()
var _base_drift_uv_per_sec: float = 0.00038
var _wetness_target: float = 0.0
var _wetness_current: float = 0.0
var _dew_target: float = 0.0
var _dew_current: float = 0.0
var _rain_active: bool = false
var _sun_hour: float = 13.25
var _time_override_offset: Vector2 = Vector2.INF


func setup(
	course_root: Node,
	clouds_fx: VolumetricCloudsCompositor,
	contact_fx: ContactShadowsCompositor
) -> void:
	_course_root = course_root
	clouds_compositor = clouds_fx
	contact_shadows_compositor = contact_fx
	_sun_node = _find_sun(course_root)
	UltraLightingGlobals.get_cloud_shadow_texture()
	UltraLightingGlobals.bind_lighting_textures_to_scene(course_root)
	_sync_weather_and_sun(true)
	set_process(true)


func teardown() -> void:
	set_process(false)
	UltraLightingGlobals.reset_globals_for_non_ultra()


func set_weather_state(sun_hour: float, is_rain: bool, coverage_override: float = -1.0, instant_wetness: bool = false) -> void:
	_sun_hour = sun_hour
	_rain_active = is_rain
	if coverage_override >= 0.0:
		_cloud_coverage = clampf(coverage_override, 0.0, 1.0)
	elif is_rain:
		_cloud_coverage = 0.90
	elif sun_hour < 7.0:
		_cloud_coverage = 0.40
	elif sun_hour < 10.0:
		_cloud_coverage = 0.32
	elif sun_hour > 16.5:
		_cloud_coverage = 0.38
	else:
		_cloud_coverage = 0.44

	_wetness_target = 0.92 if is_rain else 0.0
	# Early-morning dew between 5:30 AM and 8:45 AM on dry days (strictly clamped against glare!)
	if not is_rain and sun_hour >= 5.2 and sun_hour <= 9.0:
		var dew_t := 1.0 - smoothstep(6.8, 9.0, sun_hour)
		_dew_target = clampf(dew_t * 0.42, 0.0, 0.42)
	else:
		_dew_target = 0.0

	if instant_wetness:
		_wetness_current = _wetness_target
		_dew_current = _dew_target

	_sync_weather_and_sun(instant_wetness)


func set_wind_offset_override(offset: Vector2) -> void:
	_wind_offset = offset
	_time_override_offset = offset
	if clouds_compositor != null:
		clouds_compositor.reset_history()
	_push_globals()


func advance_cloud_time(seconds: float) -> void:
	var spd := _get_wind_speed_multiplier()
	_wind_offset += _wind_dir * (_base_drift_uv_per_sec * spd * seconds)
	_push_globals()


func _process(delta: float) -> void:
	if _course_root == null or not is_instance_valid(_course_root):
		return
	var dt := clampf(delta, 0.0, 0.1)
	if _time_override_offset.x == INF:
		var spd := _get_wind_speed_multiplier()
		_wind_offset += _wind_dir * (_base_drift_uv_per_sec * spd * dt)
	_wetness_current = lerpf(_wetness_current, _wetness_target, clampf(dt * 1.6, 0.0, 1.0))
	_dew_current = lerpf(_dew_current, _dew_target, clampf(dt * 1.6, 0.0, 1.0))
	_sync_weather_and_sun(false)


func _get_wind_speed_multiplier() -> float:
	var ml := Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs: Node = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if rs.settings.has("wind_enabled") and bool(rs.settings["wind_enabled"].value):
				var ws := float(rs.settings["wind_speed"].value) if rs.settings.has("wind_speed") else 10.0
				return clampf(0.55 + ws * 0.12, 0.55, 3.8)
	return 1.0


func _sync_weather_and_sun(_instant: bool) -> void:
	if _sun_node == null or not is_instance_valid(_sun_node):
		_sun_node = _find_sun(_course_root)
	_push_globals()


func _push_globals() -> void:
	var sun_dir := Vector3(-0.45, -0.75, -0.45).normalized()
	var sun_col := Color(1.0, 0.96, 0.88)
	if _sun_node != null and is_instance_valid(_sun_node) and _sun_node.is_inside_tree():
		sun_dir = -_sun_node.global_transform.basis.z.normalized()
		sun_col = _sun_node.light_color

	var clouds_enabled: bool = (clouds_compositor == null) or clouds_compositor.enabled
	var to_sun_y := clampf(-sun_dir.y, -1.0, 1.0)
	var shadow_fade := clampf(smoothstep(0.06, 0.25, to_sun_y), 0.0, 1.0)
	var eff_shadow_strength := ((0.14 if _rain_active else lerpf(0.16, 0.46, _cloud_coverage)) * shadow_fade) if clouds_enabled else 0.0

	UltraLightingGlobals.set_cloud_state(
		_wind_offset,
		_cloud_coverage,
		eff_shadow_strength,
		sun_dir,
		_cloud_scale_m,
		_cloud_altitude_m
	)
	UltraLightingGlobals.set_weather_wetness(_wetness_current, _dew_current)

	if clouds_compositor != null:
		clouds_compositor.sun_direction_world = sun_dir
		clouds_compositor.sun_color = sun_col
		clouds_compositor.ambient_color = Color(0.36, 0.42, 0.50) if _rain_active else (Color(0.64, 0.58, 0.62) if _sun_hour < 7.2 or _sun_hour > 17.0 else Color(0.38, 0.50, 0.68))
		clouds_compositor.wind_offset = _wind_offset
		clouds_compositor.cloud_coverage = _cloud_coverage
		clouds_compositor.cloud_scale_m = _cloud_scale_m
		clouds_compositor.base_altitude_m = _cloud_altitude_m
		clouds_compositor.top_altitude_m = _cloud_altitude_m + 340.0
		clouds_compositor.rain_darkening = 0.85 if _rain_active else 0.0
		clouds_compositor.cloud_opacity = 0.88 if _rain_active else 0.78

	if contact_shadows_compositor != null:
		contact_shadows_compositor.sun_direction_world = sun_dir
		contact_shadows_compositor.shadow_strength = 0.20 if _rain_active else 0.62


static func _find_sun(course_root: Node) -> DirectionalLight3D:
	if course_root == null:
		return null
	var named := course_root.get_node_or_null("Sky3D/SunLight") as DirectionalLight3D
	if named != null:
		return named
	var fallback: DirectionalLight3D = null
	var stack: Array[Node] = [course_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is DirectionalLight3D:
			if n.name == "SunLight" or n.name == "Sun":
				return n as DirectionalLight3D
			if fallback == null:
				fallback = n as DirectionalLight3D
		for c in n.get_children():
			stack.append(c)
	return fallback
