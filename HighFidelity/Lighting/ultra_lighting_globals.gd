extends RefCounted
class_name UltraLightingGlobals

## UltraLightingGlobals
## Central coordinator for Phase 4 global shader uniforms, synchronized 512x512 world-space
## cloud transmittance shadow LUT, canopy bent-normal map bindings, and the 8-HDRI CC0 sky bank.
## Safe no-op on Low/Medium/High/mobile when Ultra is inactive.

const HDRI_BANK_MANIFEST_PATH := "res://UltraAssets/skies/hdri_manifest.json"
const FALLBACK_HDRI_PATH := "res://Courses/Environments/ultra/skies/partly_cloudy_puresky.hdr"
const CLOUD_SHADOW_SIZE := 512

static var _hdri_manifest_cache: Dictionary = {}
static var _hdri_manifest_loaded: bool = false
static var _hdri_tex_cache: Dictionary = {}
static var _cloud_shadow_tex: ImageTexture = null
static var _cloud_wind_offset: Vector2 = Vector2.ZERO
static var _cloud_coverage: float = 0.45
static var _cloud_scale: float = 3600.0
static var _cloud_altitude: float = 1220.0
static var _cloud_shadow_strength: float = 0.48
static var _weather_wetness: float = 0.0
static var _dew_amount: float = 0.0
static var _dusk_factor: float = 0.0
static var _sun_dir: Vector3 = Vector3(-0.45, -0.75, -0.45).normalized()
static var _canopy_gi_tex: Texture2D = null
static var _canopy_gi_bounds: Vector4 = Vector4(0.0, 0.0, 1.0, 1.0)
static var _has_canopy_gi: bool = false
static var _planar_refl_tex: Texture2D = null
static var _planar_view_proj: Projection = Projection.IDENTITY
static var _planar_active: bool = false
static var _planar_water_y: float = 0.0


static func set_global_safe(param_name: String, value) -> void:
	RenderingServer.global_shader_parameter_set(param_name, value)


static func reset_globals_for_non_ultra() -> void:
	_cloud_shadow_strength = 0.0
	_weather_wetness = 0.0
	_dew_amount = 0.0
	_has_canopy_gi = false
	_planar_active = false
	set_global_safe("ultra_cloud_shadow_strength", 0.0)
	set_global_safe("ultra_weather_wetness", 0.0)
	set_global_safe("ultra_dew_amount", 0.0)
	set_global_safe("ultra_dusk_factor", 0.0)
	set_global_safe("ultra_planar_clip_active", false)
	set_global_safe("ultra_refl_cam_pos", Vector3(0.0, -10000.0, 0.0))


static func set_cloud_state(
	wind_offset: Vector2,
	coverage: float,
	shadow_strength: float,
	sun_dir: Vector3,
	cloud_scale: float = 1800.0,
	cloud_altitude: float = 1150.0
) -> void:
	_cloud_wind_offset = wind_offset
	_cloud_coverage = clampf(coverage, 0.0, 1.0)
	_cloud_shadow_strength = clampf(shadow_strength, 0.0, 1.0)
	_cloud_scale = maxf(cloud_scale, 200.0)
	_cloud_altitude = maxf(cloud_altitude, 200.0)
	if sun_dir.length_squared() > 0.0001:
		_sun_dir = sun_dir.normalized()
	set_global_safe("ultra_cloud_shadow_offset", _cloud_wind_offset)
	set_global_safe("ultra_cloud_coverage", _cloud_coverage)
	set_global_safe("ultra_cloud_scale", _cloud_scale)
	set_global_safe("ultra_cloud_altitude", _cloud_altitude)
	set_global_safe("ultra_cloud_shadow_strength", _cloud_shadow_strength)
	set_global_safe("ultra_cloud_sun_dir", _sun_dir)


static func get_cloud_wind_offset() -> Vector2:
	return _cloud_wind_offset


static func get_cloud_coverage() -> float:
	return _cloud_coverage


static func get_cloud_scale() -> float:
	return _cloud_scale


static func get_cloud_altitude() -> float:
	return _cloud_altitude


static func set_weather_wetness(wetness: float, dew: float) -> void:
	_weather_wetness = clampf(wetness, 0.0, 1.0)
	_dew_amount = clampf(dew, 0.0, 1.0)
	set_global_safe("ultra_weather_wetness", _weather_wetness)
	set_global_safe("ultra_dew_amount", _dew_amount)


static func set_dusk_factor(dusk: float) -> void:
	_dusk_factor = clampf(dusk, 0.0, 1.0)
	set_global_safe("ultra_dusk_factor", _dusk_factor)


static func get_dusk_factor() -> float:
	return _dusk_factor


static func compute_dusk_factor_from_sun(sun_dir: Vector3, sun_hour: float = 13.25) -> float:
	var sun_elev := clampf(-sun_dir.y, -1.0, 1.0)
	var elev_dusk := 1.0 - smoothstep(0.06, 0.30, sun_elev)
	var hour_dusk := 0.0
	if sun_hour >= 16.5:
		hour_dusk = clampf((sun_hour - 16.5) / 2.2, 0.0, 1.0)
	elif sun_hour <= 6.8:
		hour_dusk = clampf((6.8 - sun_hour) / 1.8, 0.0, 1.0)
	return clampf(maxf(elev_dusk, hour_dusk), 0.0, 1.0)


static func get_weather_wetness() -> float:
	return _weather_wetness


static func get_dew_amount() -> float:
	return _dew_amount


static func set_planar_clip_state(active: bool, water_y: float, refl_cam_pos: Vector3) -> void:
	set_global_safe("ultra_planar_clip_active", active)
	set_global_safe("ultra_water_clip_y", water_y)
	set_global_safe("ultra_refl_cam_pos", refl_cam_pos if active else Vector3(0.0, -10000.0, 0.0))


static func set_canopy_gi(tex: Texture2D, bounds: Vector4, enabled: bool) -> void:
	_canopy_gi_tex = tex
	_canopy_gi_bounds = bounds
	_has_canopy_gi = enabled and tex != null


static func get_canopy_gi_tex() -> Texture2D:
	return _canopy_gi_tex


static func get_canopy_gi_bounds() -> Vector4:
	return _canopy_gi_bounds


static func has_canopy_gi() -> bool:
	return _has_canopy_gi


static func set_planar_reflection_state(active: bool, tex: Texture2D, view_proj: Projection, water_y: float) -> void:
	_planar_active = active and tex != null
	_planar_refl_tex = tex if _planar_active else null
	_planar_view_proj = view_proj
	_planar_water_y = water_y


static func get_cloud_shadow_texture() -> ImageTexture:
	if _cloud_shadow_tex != null:
		return _cloud_shadow_tex
	# Deterministic seamless periodic Perlin-style multi-octave cloud density + detail LUT (512x512 RGBA8).
	# R = low-freq cumulus shape, G = eroded detail billow, B = soft transmittance (pre-blurred), A = cirrus wisps.
	# Matches the exact periodic UV mapping sampled in volumetric_clouds.glsl and all Ultra shaders!
	# Seamless periodic Perlin-Worley cloud LUT (512x512 RGBA8):
	# R = domain-warped Perlin-Worley cumulus shape (zero grid squares!)
	# G = multi-octave inverted Worley billow erosion
	# B = soft low-frequency shadow transmittance map (pre-smoothed for ground penumbras)
	# A = wispy streaked high-altitude cirrus
	var n := CLOUD_SHADOW_SIZE
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var data := PackedByteArray()
	data.resize(n * n * 4)

	var grad_4 := _make_periodic_grads(4, 1337)
	var grad_8 := _make_periodic_grads(8, 2718)
	var grad_16 := _make_periodic_grads(16, 4242)
	var grad_32 := _make_periodic_grads(32, 9001)
	var worley_6 := _make_periodic_worley_pts(6, 5501)
	var worley_12 := _make_periodic_worley_pts(12, 7711)
	var worley_24 := _make_periodic_worley_pts(24, 3141)

	var c_arr := PackedFloat32Array(); c_arr.resize(n * n)
	var b_arr := PackedFloat32Array(); b_arr.resize(n * n)
	var s_arr := PackedFloat32Array(); s_arr.resize(n * n)
	var r_arr := PackedFloat32Array(); r_arr.resize(n * n)

	var c_min := 1e9; var c_max := -1e9
	var b_min := 1e9; var b_max := -1e9
	var s_min := 1e9; var s_max := -1e9
	var r_min := 1e9; var r_max := -1e9

	for y in range(n):
		var v := float(y) / float(n)
		var row_i := y * n
		for x in range(n):
			var u := float(x) / float(n)
			# Domain warp breaks every axis-aligned pattern completely!
			var wx := _sample_periodic_perlin(u + 0.13, v + 0.29, grad_4, 4) * 0.11 + _sample_periodic_perlin(u + 0.51, v + 0.71, grad_8, 8) * 0.045
			var wy := _sample_periodic_perlin(u + 0.67, v + 0.19, grad_4, 4) * 0.11 + _sample_periodic_perlin(u + 0.23, v + 0.83, grad_8, 8) * 0.045
			var wu := fposmod(u + wx, 1.0)
			var wv := fposmod(v + wy, 1.0)

			var p_low := _sample_periodic_perlin(wu, wv, grad_4, 4) * 0.55 + _sample_periodic_perlin(wu, wv, grad_8, 8) * 0.45
			var p_mid := _sample_periodic_perlin(wu, wv, grad_16, 16) * 0.60 + _sample_periodic_perlin(wu, wv, grad_32, 32) * 0.40
			var w_lo := 1.0 - _sample_periodic_worley(wu, wv, worley_6, 6)
			var w_md := 1.0 - _sample_periodic_worley(wu, wv, worley_12, 12)
			var w_hi := 1.0 - _sample_periodic_worley(wu, wv, worley_24, 24)

			# Classic Schneider/GUERRILLA Perlin-Worley cumulus blend!
			var perlin_fbm := p_low * 0.68 + p_mid * 0.32
			var worley_fbm := w_lo * 0.52 + w_md * 0.32 + w_hi * 0.16
			var cumulus := perlin_fbm * 0.58 + (worley_fbm - 0.5) * 0.56
			var billow := w_md * 0.55 + w_hi * 0.45
			var soft_shadow := p_low * 0.72 + (w_lo - 0.5) * 0.34
			# Streaked high-altitude cirrus
			var cu := fposmod(u * 2.0 + wx * 1.4, 1.0)
			var cv := fposmod(v + wy * 0.8, 1.0)
			var cirrus := maxf(0.0, _sample_periodic_perlin(cu, cv, grad_8, 8) * 0.5 + 0.5)
			cirrus = pow(cirrus * (0.55 + 0.45 * w_md), 1.4)

			var i := row_i + x
			c_arr[i] = cumulus; b_arr[i] = billow; s_arr[i] = soft_shadow; r_arr[i] = cirrus
			if cumulus < c_min: c_min = cumulus
			if cumulus > c_max: c_max = cumulus
			if billow < b_min: b_min = billow
			if billow > b_max: b_max = billow
			if soft_shadow < s_min: s_min = soft_shadow
			if soft_shadow > s_max: s_max = soft_shadow
			if cirrus < r_min: r_min = cirrus
			if cirrus > r_max: r_max = cirrus

	var c_inv := 1.0 / maxf(c_max - c_min, 0.01)
	var b_inv := 1.0 / maxf(b_max - b_min, 0.01)
	var s_inv := 1.0 / maxf(s_max - s_min, 0.01)
	var r_inv := 1.0 / maxf(r_max - r_min, 0.01)

	for i in range(n * n):
		var idx := i * 4
		data[idx + 0] = int(clampf((c_arr[i] - c_min) * c_inv * 255.0, 0.0, 255.0))
		data[idx + 1] = int(clampf((b_arr[i] - b_min) * b_inv * 255.0, 0.0, 255.0))
		data[idx + 2] = int(clampf((s_arr[i] - s_min) * s_inv * 255.0, 0.0, 255.0))
		data[idx + 3] = int(clampf((r_arr[i] - r_min) * r_inv * 255.0, 0.0, 255.0))

	img.set_data(n, n, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	_cloud_shadow_tex = ImageTexture.create_from_image(img)
	return _cloud_shadow_tex


static func _make_periodic_grads(res: int, seed_val: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var g := PackedVector2Array()
	g.resize(res * res)
	for i in range(res * res):
		var ang := rng.randf() * TAU
		g[i] = Vector2(cos(ang), sin(ang))
	return g


static func _sample_periodic_perlin(u: float, v: float, grads: PackedVector2Array, res: int) -> float:
	var fx := fposmod(u, 1.0) * float(res)
	var fy := fposmod(v, 1.0) * float(res)
	var ix := int(floor(fx))
	var iy := int(floor(fy))
	var dx := fx - float(ix)
	var dy := fy - float(iy)
	# Quintic Hermite fade (C2 continuous — zero square creases!)
	var sx := dx * dx * dx * (dx * (dx * 6.0 - 15.0) + 10.0)
	var sy := dy * dy * dy * (dy * (dy * 6.0 - 15.0) + 10.0)
	var x0 := ix % res
	var x1 := (ix + 1) % res
	var y0 := iy % res
	var y1 := (iy + 1) % res
	var g00 := grads[y0 * res + x0]
	var g10 := grads[y0 * res + x1]
	var g01 := grads[y1 * res + x0]
	var g11 := grads[y1 * res + x1]
	var n00 := g00.x * dx + g00.y * dy
	var n10 := g10.x * (dx - 1.0) + g10.y * dy
	var n01 := g01.x * dx + g01.y * (dy - 1.0)
	var n11 := g11.x * (dx - 1.0) + g11.y * (dy - 1.0)
	return lerpf(lerpf(n00, n10, sx), lerpf(n01, n11, sx), sy)


static func _make_periodic_worley_pts(res: int, seed_val: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var pts := PackedVector2Array()
	pts.resize(res * res)
	for i in range(res * res):
		pts[i] = Vector2(rng.randf(), rng.randf())
	return pts


static func _sample_periodic_worley(u: float, v: float, pts: PackedVector2Array, res: int) -> float:
	var fx := fposmod(u, 1.0) * float(res)
	var fy := fposmod(v, 1.0) * float(res)
	var ix := int(floor(fx))
	var iy := int(floor(fy))
	var lx := fx - float(ix)
	var ly := fy - float(iy)
	var min_d2 := 2.0
	for oy in range(-1, 2):
		var cy := (iy + oy + res) % res
		var row := cy * res
		for ox in range(-1, 2):
			var cx := (ix + ox + res) % res
			var p := pts[row + cx]
			var dx := float(ox) + p.x - lx
			var dy := float(oy) + p.y - ly
			var d2 := dx * dx + dy * dy
			if d2 < min_d2:
				min_d2 = d2
	return clampf(sqrt(min_d2), 0.0, 1.0)


static func bind_lighting_textures_to_material(sm: ShaderMaterial) -> void:
	if sm == null or sm.shader == null:
		return
	var cloud_tex := get_cloud_shadow_texture()
	if cloud_tex != null:
		sm.set_shader_parameter("ultra_cloud_shadow_tex", cloud_tex)
	if _has_canopy_gi and _canopy_gi_tex != null:
		sm.set_shader_parameter("canopy_bent_normal_tex", _canopy_gi_tex)
		sm.set_shader_parameter("canopy_gi_bounds", _canopy_gi_bounds)
		sm.set_shader_parameter("has_canopy_gi", true)
	else:
		sm.set_shader_parameter("has_canopy_gi", false)


static func bind_lighting_textures_to_scene(scene_root: Node) -> int:
	if scene_root == null:
		return 0
	var count := 0
	var cloud_tex := get_cloud_shadow_texture()
	var visited_mats: Dictionary = {}
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			count += _bind_on_mat_if_ultra(mi.material_override, cloud_tex, visited_mats)
			if mi.mesh != null:
				for s in range(mi.mesh.get_surface_count()):
					count += _bind_on_mat_if_ultra(mi.get_surface_override_material(s), cloud_tex, visited_mats)
					count += _bind_on_mat_if_ultra(mi.mesh.surface_get_material(s), cloud_tex, visited_mats)
		elif node is MultiMeshInstance3D:
			var mmi := node as MultiMeshInstance3D
			count += _bind_on_mat_if_ultra(mmi.material_override, cloud_tex, visited_mats)
			if mmi.multimesh != null and mmi.multimesh.mesh != null:
				for s in range(mmi.multimesh.mesh.get_surface_count()):
					count += _bind_on_mat_if_ultra(mmi.multimesh.mesh.surface_get_material(s), cloud_tex, visited_mats)
		for child in node.get_children():
			stack.append(child)
	for cached_mat in MobilePerformance._ultra_tree_materials.values():
		count += _bind_on_mat_if_ultra(cached_mat, cloud_tex, visited_mats)
	return count


static func _bind_on_mat_if_ultra(mat, cloud_tex: Texture2D, visited: Dictionary) -> int:
	if not (mat is ShaderMaterial):
		return 0
	var sm := mat as ShaderMaterial
	var mid := sm.get_instance_id()
	if visited.has(mid) or sm.shader == null:
		return 0
	visited[mid] = true
	var sp := sm.shader.resource_path
	if not (sp.contains("_ultra.gdshader") or sp.contains("ultra_") or sp.ends_with("turf_gpu_blades.gdshader")):
		return 0
	if cloud_tex != null:
		sm.set_shader_parameter("ultra_cloud_shadow_tex", cloud_tex)
	if sp.ends_with("terrain_splat_ultra.gdshader") or sp.ends_with("bunker_ultra.gdshader") \
		or sp.ends_with("bunker_lip_ultra.gdshader") or sp.ends_with("cart_path_ultra.gdshader") \
		or sp.ends_with("trunk_ultra.gdshader") or sp.ends_with("turf_gpu_blades.gdshader"):
		if _has_canopy_gi and _canopy_gi_tex != null:
			sm.set_shader_parameter("canopy_bent_normal_tex", _canopy_gi_tex)
			sm.set_shader_parameter("canopy_gi_bounds", _canopy_gi_bounds)
			sm.set_shader_parameter("has_canopy_gi", true)
		else:
			sm.set_shader_parameter("has_canopy_gi", false)
	return 1


# ============================================================================
# 8-HDRI CC0 Calibrated Sky Bank Loader
# ============================================================================

static func clear_hdri_bank_cache() -> void:
	_hdri_manifest_loaded = false
	_hdri_manifest_cache.clear()
	_hdri_tex_cache.clear()


static func get_hdri_manifest() -> Dictionary:
	if _hdri_manifest_loaded:
		return _hdri_manifest_cache
	_hdri_manifest_loaded = true
	if not UltraPhotorealPackManager.is_pack_mounted():
		UltraPhotorealPackManager.ensure_mounted_if_present()
	if FileAccess.file_exists(HDRI_BANK_MANIFEST_PATH):
		var raw := FileAccess.get_file_as_string(HDRI_BANK_MANIFEST_PATH)
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			_hdri_manifest_cache = parsed
			return _hdri_manifest_cache
	return _hdri_manifest_cache


static func get_available_hdri_moods() -> Array[String]:
	var out: Array[String] = []
	var manifest := get_hdri_manifest()
	var skies = manifest.get("skies", {})
	if skies is Dictionary:
		for k in skies.keys():
			out.append(str(k))
	out.sort()
	return out


static func select_hdri_mood_for_conditions(sun_hour: float, is_rain: bool, overcast: bool = false) -> String:
	if is_rain:
		return "light_rain"
	if overcast:
		return "soft_overcast"
	if sun_hour < 7.0:
		return "misty_alpine_dawn"
	if sun_hour < 9.5:
		return "crisp_morning"
	if sun_hour < 11.2:
		return "broken_cumulus"
	if sun_hour < 14.5:
		return "clear_midday"
	if sun_hour < 17.5:
		return "golden_hour"
	return "sunset_dusk"


static func get_hdri_spec(mood_id: String) -> Dictionary:
	var manifest := get_hdri_manifest()
	var skies = manifest.get("skies", {})
	if skies is Dictionary and skies.has(mood_id):
		return (skies[mood_id] as Dictionary).duplicate(true)
	return {
		"id": "broken_cumulus",
		"label": "Broken Cumulus (Fallback)",
		"path": FALLBACK_HDRI_PATH,
		"kelvin": 5600,
		"sun_to_sky_lux": 6.8,
		"cloud_coverage": 0.45,
		"exposure": 1.02,
		"fog_density": 0.0018,
		"fog_color": [0.66, 0.79, 0.94],
		"sun_azimuth_rad": (0.5950 - 0.5) * TAU,
	}


static func load_hdri_texture_for_mood(mood_id: String) -> Dictionary:
	var spec := get_hdri_spec(mood_id)
	var path := str(spec.get("path", FALLBACK_HDRI_PATH))
	var tex: Texture2D = null
	if _hdri_tex_cache.has(path):
		tex = _hdri_tex_cache[path] as Texture2D
	else:
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
		if tex == null and FileAccess.file_exists(path):
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null and not img.is_empty():
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
		if tex == null and path != FALLBACK_HDRI_PATH:
			if ResourceLoader.exists(FALLBACK_HDRI_PATH):
				tex = load(FALLBACK_HDRI_PATH) as Texture2D
			elif FileAccess.file_exists(ProjectSettings.globalize_path(FALLBACK_HDRI_PATH)):
				var fimg := Image.load_from_file(ProjectSettings.globalize_path(FALLBACK_HDRI_PATH))
				if fimg != null and not fimg.is_empty():
					fimg.generate_mipmaps()
					tex = ImageTexture.create_from_image(fimg)
		if tex != null:
			_hdri_tex_cache[path] = tex
	return {
		"texture": tex,
		"spec": spec,
	}
