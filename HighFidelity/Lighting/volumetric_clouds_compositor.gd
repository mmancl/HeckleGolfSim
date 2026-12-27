@tool
extends CompositorEffect
class_name VolumetricCloudsCompositor

## VolumetricCloudsCompositor (Phase 4.3)
## Two-pass Vulkan/D3D12/Metal compute effect (EFFECT_CALLBACK_TYPE_POST_OPAQUE):
##   Pass 1: Half-res temporally reprojected raymarched cumulus + wispy cirrus clouds
##           sampling the EXACT same 512x512 cloud LUT & world wind offset as ground shadows.
##   Pass 2: Sky-only bilinear upsample & composite (strictly raw_depth <= 0.00001).

const MARCH_SHADER_PATH := "res://HighFidelity/Lighting/shaders/volumetric_clouds.glsl"
const COMPOSITE_SHADER_PATH := "res://HighFidelity/Lighting/shaders/volumetric_clouds_composite.glsl"

@export_range(0.0, 1.0) var cloud_coverage: float = 0.45
@export_range(0.0, 1.0) var cloud_opacity: float = 0.88
@export_range(0.0, 0.92) var temporal_blend: float = 0.82
@export var cloud_scale_m: float = 1800.0
@export var base_altitude_m: float = 1150.0
@export var top_altitude_m: float = 1950.0

var sun_direction_world: Vector3 = Vector3(-0.45, -0.75, -0.45).normalized()
var sun_color: Color = Color(1.0, 0.96, 0.88)
var ambient_color: Color = Color(0.54, 0.65, 0.80)
var wind_offset: Vector2 = Vector2.ZERO
var rain_darkening: float = 0.0

var _rd: RenderingDevice = null
var _march_shader: RID
var _march_pipeline: RID
var _comp_shader: RID
var _comp_pipeline: RID
var _linear_clamp_sampler: RID
var _linear_repeat_sampler: RID
var _nearest_sampler: RID
var _params_ubo: RID

var _cloud_tex_a: RID
var _cloud_tex_b: RID
var _half_size: Vector2i = Vector2i.ZERO
var _ping_pong: int = 0
var _frame_index: int = 0
var _has_prev_vp: bool = false
var _prev_view_proj: Projection = Projection.IDENTITY
var _init_attempted: bool = false
var _init_ok: bool = false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_SKY
	access_resolved_color = true
	access_resolved_depth = true
	needs_motion_vectors = false
	enabled = true


func cleanup() -> void:
	if _rd == null:
		_init_attempted = false
		_init_ok = false
		return
	for rid in [_cloud_tex_a, _cloud_tex_b, _march_pipeline, _march_shader, _comp_pipeline, _comp_shader, _linear_clamp_sampler, _linear_repeat_sampler, _nearest_sampler, _params_ubo]:
		if rid.is_valid():
			_rd.free_rid(rid)
	_cloud_tex_a = RID()
	_cloud_tex_b = RID()
	_half_size = Vector2i.ZERO
	_has_prev_vp = false
	_march_pipeline = RID()
	_march_shader = RID()
	_comp_pipeline = RID()
	_comp_shader = RID()
	_linear_clamp_sampler = RID()
	_linear_repeat_sampler = RID()
	_nearest_sampler = RID()
	_params_ubo = RID()
	_init_attempted = false
	_init_ok = false
	_rd = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid in [_cloud_tex_a, _cloud_tex_b, _march_pipeline, _march_shader, _comp_pipeline, _comp_shader, _linear_clamp_sampler, _linear_repeat_sampler, _nearest_sampler, _params_ubo]:
			if rid.is_valid():
				_rd.free_rid(rid)
		_cloud_tex_a = RID()
		_cloud_tex_b = RID()
		_march_pipeline = RID()
		_march_shader = RID()
		_comp_pipeline = RID()
		_comp_shader = RID()
		_linear_clamp_sampler = RID()
		_linear_repeat_sampler = RID()
		_nearest_sampler = RID()
		_params_ubo = RID()
		_init_ok = false
		_rd = null


func _free_cloud_targets() -> void:
	if _rd == null:
		return
	if _cloud_tex_a.is_valid():
		_rd.free_rid(_cloud_tex_a)
		_cloud_tex_a = RID()
	if _cloud_tex_b.is_valid():
		_rd.free_rid(_cloud_tex_b)
		_cloud_tex_b = RID()
	_half_size = Vector2i.ZERO
	_has_prev_vp = false


func _compile_compute(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("[VolumetricCloudsCompositor] Missing shader: %s" % path)
		return {}
	var src := RDShaderSource.new()
	src.set_stage_source(RenderingDevice.SHADER_STAGE_COMPUTE, FileAccess.get_file_as_string(path))
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv == null or spirv.compile_error_compute != "":
		push_warning("[VolumetricCloudsCompositor] Compile error (%s): %s" % [path, spirv.compile_error_compute if spirv != null else "null"])
		return {}
	var sh := _rd.shader_create_from_spirv(spirv)
	if not sh.is_valid():
		return {}
	var pipe := _rd.compute_pipeline_create(sh)
	if not pipe.is_valid():
		_rd.free_rid(sh)
		return {}
	return {"shader": sh, "pipeline": pipe}


func _ensure_initialized() -> bool:
	if _init_attempted:
		return _init_ok
	_init_attempted = true

	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return false

	var m := _compile_compute(MARCH_SHADER_PATH)
	var c := _compile_compute(COMPOSITE_SHADER_PATH)
	if m.is_empty() or c.is_empty():
		return false
	_march_shader = m["shader"]
	_march_pipeline = m["pipeline"]
	_comp_shader = c["shader"]
	_comp_pipeline = c["pipeline"]

	var clamp_s := RDSamplerState.new()
	clamp_s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	clamp_s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	clamp_s.mip_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	clamp_s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	clamp_s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_linear_clamp_sampler = _rd.sampler_create(clamp_s)

	var rep_s := RDSamplerState.new()
	rep_s.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	rep_s.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	rep_s.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	rep_s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	rep_s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	_linear_repeat_sampler = _rd.sampler_create(rep_s)

	var near_s := RDSamplerState.new()
	near_s.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	near_s.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	near_s.mip_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	near_s.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	near_s.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_nearest_sampler = _rd.sampler_create(near_s)

	# 2x mat4 (128) + 6x vec4 (96) = 224 bytes
	var init_bytes := PackedByteArray()
	init_bytes.resize(224)
	_params_ubo = _rd.uniform_buffer_create(224, init_bytes)

	_init_ok = _march_pipeline.is_valid() and _comp_pipeline.is_valid() and _params_ubo.is_valid()
	return _init_ok


func _ensure_half_targets(full_size: Vector2i) -> bool:
	var target_half := Vector2i(maxi(full_size.x >> 1, 1), maxi(full_size.y >> 1, 1))
	if _half_size == target_half and _cloud_tex_a.is_valid() and _cloud_tex_b.is_valid():
		return true
	_free_cloud_targets()

	var fmt := RDTextureFormat.new()
	fmt.width = target_half.x
	fmt.height = target_half.y
	fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	fmt.mipmaps = 1
	fmt.array_layers = 1

	var view := RDTextureView.new()
	_cloud_tex_a = _rd.texture_create(fmt, view)
	_cloud_tex_b = _rd.texture_create(fmt, view)
	_half_size = target_half
	_has_prev_vp = false
	return _cloud_tex_a.is_valid() and _cloud_tex_b.is_valid()


func reset_history() -> void:
	_has_prev_vp = false


static func _write_mat4(buf: PackedFloat32Array, off: int, m: Projection) -> void:
	buf[off + 0] = m.x.x;  buf[off + 1] = m.x.y;  buf[off + 2] = m.x.z;  buf[off + 3] = m.x.w
	buf[off + 4] = m.y.x;  buf[off + 5] = m.y.y;  buf[off + 6] = m.y.z;  buf[off + 7] = m.y.w
	buf[off + 8] = m.z.x;  buf[off + 9] = m.z.y;  buf[off + 10] = m.z.z; buf[off + 11] = m.z.w
	buf[off + 12] = m.w.x; buf[off + 13] = m.w.y; buf[off + 14] = m.w.z; buf[off + 15] = m.w.w


func is_initialized() -> bool:
	return _init_ok


func _render_callback(p_effect_callback_type: int, p_render_data: RenderData) -> void:
	if not enabled or p_effect_callback_type != EFFECT_CALLBACK_TYPE_POST_SKY:
		return
	if not _ensure_initialized() or p_render_data == null:
		return
	if cloud_opacity <= 0.01:
		return

	var rsb := p_render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var rsd := p_render_data.get_render_scene_data() as RenderSceneDataRD
	if rsb == null or rsd == null:
		return

	var full_size := rsb.get_internal_size()
	if full_size.x <= 0 or full_size.y <= 0:
		return
	if not _ensure_half_targets(full_size):
		return

	var cloud_lut_tex := UltraLightingGlobals.get_cloud_shadow_texture()
	if cloud_lut_tex == null:
		return
	var cloud_lut_rd := RenderingServer.texture_get_rd_texture(cloud_lut_tex.get_rid())
	if not cloud_lut_rd.is_valid():
		return

	var cam_xform := rsd.get_cam_transform()
	var view_mat := Projection(cam_xform.affine_inverse())
	var proj := rsd.get_view_projection(0)
	var view_proj := proj * view_mat
	var inv_view_proj := view_proj.inverse()
	var prev_vp := _prev_view_proj if _has_prev_vp else view_proj
	var eff_hist_blend := temporal_blend if _has_prev_vp else 0.0

	var to_sun := (-sun_direction_world).normalized()
	var day_fade := clampf(smoothstep(-0.08, 0.14, to_sun.y), 0.10, 1.0)
	var eff_sun_col := Color(sun_color.r * day_fade, sun_color.g * day_fade, sun_color.b * day_fade)
	var eff_amb_col := Color(ambient_color.r * lerpf(0.22, 1.0, day_fade), ambient_color.g * lerpf(0.26, 1.0, day_fade), ambient_color.b * lerpf(0.38, 1.0, day_fade))

	var floats := PackedFloat32Array()
	floats.resize(56)
	_write_mat4(floats, 0, inv_view_proj)
	_write_mat4(floats, 16, prev_vp)
	floats[32] = cam_xform.origin.x
	floats[33] = cam_xform.origin.y
	floats[34] = cam_xform.origin.z
	floats[35] = float(_frame_index)
	floats[36] = to_sun.x
	floats[37] = to_sun.y
	floats[38] = to_sun.z
	floats[39] = clampf(cloud_coverage, 0.0, 1.0)
	floats[40] = wind_offset.x
	floats[41] = wind_offset.y
	floats[42] = maxf(cloud_scale_m, 200.0)
	floats[43] = base_altitude_m
	floats[44] = eff_sun_col.r
	floats[45] = eff_sun_col.g
	floats[46] = eff_sun_col.b
	floats[47] = top_altitude_m
	floats[48] = eff_amb_col.r
	floats[49] = eff_amb_col.g
	floats[50] = eff_amb_col.b
	floats[51] = eff_hist_blend
	floats[52] = float(_half_size.x)
	floats[53] = float(_half_size.y)
	floats[54] = clampf(cloud_opacity, 0.0, 1.0)
	floats[55] = clampf(rain_darkening, 0.0, 1.0)
	_rd.buffer_update(_params_ubo, 0, 224, floats.to_byte_array())

	var write_tex := _cloud_tex_a if _ping_pong == 0 else _cloud_tex_b
	var hist_tex := _cloud_tex_b if _ping_pong == 0 else _cloud_tex_a

	# Pass 1: Half-res raymarch into write_tex
	var u0 := RDUniform.new()
	u0.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u0.binding = 0
	u0.add_id(write_tex)

	var u1 := RDUniform.new()
	u1.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u1.binding = 1
	u1.add_id(_linear_clamp_sampler)
	u1.add_id(hist_tex)

	var u2 := RDUniform.new()
	u2.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u2.binding = 2
	u2.add_id(_linear_repeat_sampler)
	u2.add_id(cloud_lut_rd)

	var u3 := RDUniform.new()
	u3.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	u3.binding = 3
	u3.add_id(_params_ubo)

	var march_set := UniformSetCacheRD.get_cache(_march_shader, 0, [u0, u1, u2, u3])
	if march_set.is_valid():
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _march_pipeline)
		_rd.compute_list_bind_uniform_set(cl, march_set, 0)
		_rd.compute_list_dispatch(cl, (_half_size.x + 7) >> 3, (_half_size.y + 7) >> 3, 1)
		_rd.compute_list_end()

	# Pass 2: Full-res sky-only composite behind opaque geometry
	var color_tex := rsb.get_color_layer(0)
	var depth_tex := rsb.get_depth_layer(0)
	if color_tex.is_valid() and depth_tex.is_valid():
		var c0 := RDUniform.new()
		c0.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		c0.binding = 0
		c0.add_id(color_tex)

		var c1 := RDUniform.new()
		c1.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		c1.binding = 1
		c1.add_id(_nearest_sampler)
		c1.add_id(depth_tex)

		var c2 := RDUniform.new()
		c2.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		c2.binding = 2
		c2.add_id(_linear_clamp_sampler)
		c2.add_id(write_tex)

		var comp_set := UniformSetCacheRD.get_cache(_comp_shader, 0, [c0, c1, c2])
		if comp_set.is_valid():
			var pc := PackedFloat32Array([float(full_size.x), float(full_size.y), 1.0, 0.0]).to_byte_array()
			var cl2 := _rd.compute_list_begin()
			_rd.compute_list_bind_compute_pipeline(cl2, _comp_pipeline)
			_rd.compute_list_bind_uniform_set(cl2, comp_set, 0)
			_rd.compute_list_set_push_constant(cl2, pc, pc.size())
			_rd.compute_list_dispatch(cl2, (full_size.x + 7) >> 3, (full_size.y + 7) >> 3, 1)
			_rd.compute_list_end()

	_prev_view_proj = view_proj
	_has_prev_vp = true
	_ping_pong = 1 - _ping_pong
	_frame_index = (_frame_index + 1) & 1023
