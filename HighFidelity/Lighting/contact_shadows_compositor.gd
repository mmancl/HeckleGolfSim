@tool
extends CompositorEffect
class_name ContactShadowsCompositor

## ContactShadowsCompositor (Phase 4.1)
## Post-opaque Vulkan/D3D12/Metal compute pass marching 20 temporally jittered
## screen-space contact shadow steps (0.5 cm -> 65 cm) toward the live directional sun.
## Grounds golf balls, tee pegs, bunker sod lips, sand rakes, tee markers, and roots.

const SHADER_PATH := "res://HighFidelity/Lighting/shaders/contact_shadows.glsl"

@export_range(0.0, 1.0) var shadow_strength: float = 0.62
@export_range(0.1, 1.5) var max_distance_m: float = 0.65
@export_range(0.02, 0.35) var thickness_m: float = 0.11
@export_range(0.001, 0.05) var depth_bias_m: float = 0.007
@export var fade_start_m: float = 40.0
@export var fade_end_m: float = 145.0

var sun_direction_world: Vector3 = Vector3(-0.45, -0.75, -0.45).normalized()

var _rd: RenderingDevice = null
var _shader: RID
var _pipeline: RID
var _nearest_sampler: RID
var _params_ubo: RID
var _frame_index: int = 0
var _init_attempted: bool = false
var _init_ok: bool = false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_OPAQUE
	access_resolved_color = true
	access_resolved_depth = true
	needs_motion_vectors = false
	enabled = true


func cleanup() -> void:
	if _rd == null:
		_init_attempted = false
		_init_ok = false
		return
	if _pipeline.is_valid():
		_rd.free_rid(_pipeline)
		_pipeline = RID()
	if _shader.is_valid():
		_rd.free_rid(_shader)
		_shader = RID()
	if _nearest_sampler.is_valid():
		_rd.free_rid(_nearest_sampler)
		_nearest_sampler = RID()
	if _params_ubo.is_valid():
		_rd.free_rid(_params_ubo)
		_params_ubo = RID()
	_init_attempted = false
	_init_ok = false
	_rd = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		if _pipeline.is_valid():
			_rd.free_rid(_pipeline)
			_pipeline = RID()
		if _shader.is_valid():
			_rd.free_rid(_shader)
			_shader = RID()
		if _nearest_sampler.is_valid():
			_rd.free_rid(_nearest_sampler)
			_nearest_sampler = RID()
		if _params_ubo.is_valid():
			_rd.free_rid(_params_ubo)
			_params_ubo = RID()
		_init_ok = false
		_rd = null


func _ensure_initialized() -> bool:
	if _init_attempted:
		return _init_ok
	_init_attempted = true

	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return false

	if not FileAccess.file_exists(SHADER_PATH):
		push_warning("[ContactShadowsCompositor] Missing GLSL shader: %s" % SHADER_PATH)
		return false

	var glsl_src := FileAccess.get_file_as_string(SHADER_PATH)
	var src := RDShaderSource.new()
	src.set_stage_source(RenderingDevice.SHADER_STAGE_COMPUTE, glsl_src)
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv == null or spirv.compile_error_compute != "":
		push_warning("[ContactShadowsCompositor] Compute compile error: %s" % (spirv.compile_error_compute if spirv != null else "null spirv"))
		return false

	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		push_warning("[ContactShadowsCompositor] shader_create_from_spirv failed")
		return false

	_pipeline = _rd.compute_pipeline_create(_shader)
	if not _pipeline.is_valid():
		push_warning("[ContactShadowsCompositor] compute_pipeline_create failed")
		return false

	var samp_state := RDSamplerState.new()
	samp_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	samp_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	samp_state.mip_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	samp_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	samp_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_nearest_sampler = _rd.sampler_create(samp_state)

	# 2x mat4 (128 bytes) + 3x vec4 (48 bytes) = 176 bytes
	var init_bytes := PackedByteArray()
	init_bytes.resize(176)
	_params_ubo = _rd.uniform_buffer_create(176, init_bytes)

	_init_ok = _pipeline.is_valid() and _nearest_sampler.is_valid() and _params_ubo.is_valid()
	return _init_ok


static func _write_mat4_bytes(buf: PackedFloat32Array, offset_f: int, proj: Projection) -> void:
	buf[offset_f + 0] = proj.x.x
	buf[offset_f + 1] = proj.x.y
	buf[offset_f + 2] = proj.x.z
	buf[offset_f + 3] = proj.x.w
	buf[offset_f + 4] = proj.y.x
	buf[offset_f + 5] = proj.y.y
	buf[offset_f + 6] = proj.y.z
	buf[offset_f + 7] = proj.y.w
	buf[offset_f + 8] = proj.z.x
	buf[offset_f + 9] = proj.z.y
	buf[offset_f + 10] = proj.z.z
	buf[offset_f + 11] = proj.z.w
	buf[offset_f + 12] = proj.w.x
	buf[offset_f + 13] = proj.w.y
	buf[offset_f + 14] = proj.w.z
	buf[offset_f + 15] = proj.w.w


func is_initialized() -> bool:
	return _init_ok


func _render_callback(p_effect_callback_type: int, p_render_data: RenderData) -> void:
	if not enabled or p_effect_callback_type != EFFECT_CALLBACK_TYPE_POST_OPAQUE:
		return
	if not _ensure_initialized():
		return
	if p_render_data == null:
		return
	var rsb := p_render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var rsd := p_render_data.get_render_scene_data() as RenderSceneDataRD
	if rsb == null or rsd == null:
		return

	var size := rsb.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return

	var to_sun_world := (-sun_direction_world).normalized()
	if to_sun_world.y <= -0.02:
		return

	# Gently fade contact shadows right near horizon sunset/night
	var elev_fade := clampf(smoothstep(-0.02, 0.14, to_sun_world.y), 0.0, 1.0)
	var eff_strength := shadow_strength * elev_fade
	if eff_strength <= 0.005:
		return

	var view_count := rsb.get_view_count()
	var x_groups := (size.x + 7) >> 3
	var y_groups := (size.y + 7) >> 3
	_frame_index = (_frame_index + 1) & 1023

	for view in range(view_count):
		var color_tex := rsb.get_color_layer(view)
		var depth_tex := rsb.get_depth_layer(view)
		if not color_tex.is_valid() or not depth_tex.is_valid():
			continue

		var proj := rsd.get_view_projection(view)
		var inv_proj := proj.inverse()
		var cam_xform := rsd.get_cam_transform()
		var to_sun_view := (cam_xform.basis.inverse() * to_sun_world).normalized()

		var floats := PackedFloat32Array()
		floats.resize(44)
		_write_mat4_bytes(floats, 0, proj)
		_write_mat4_bytes(floats, 16, inv_proj)
		floats[32] = to_sun_view.x
		floats[33] = to_sun_view.y
		floats[34] = to_sun_view.z
		floats[35] = eff_strength
		floats[36] = float(size.x)
		floats[37] = float(size.y)
		floats[38] = float(_frame_index)
		floats[39] = max_distance_m
		floats[40] = thickness_m
		floats[41] = fade_start_m
		floats[42] = fade_end_m
		floats[43] = depth_bias_m
		_rd.buffer_update(_params_ubo, 0, 176, floats.to_byte_array())

		var u_color := RDUniform.new()
		u_color.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u_color.binding = 0
		u_color.add_id(color_tex)

		var u_depth := RDUniform.new()
		u_depth.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u_depth.binding = 1
		u_depth.add_id(_nearest_sampler)
		u_depth.add_id(depth_tex)

		var u_params := RDUniform.new()
		u_params.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
		u_params.binding = 2
		u_params.add_id(_params_ubo)

		var uset := UniformSetCacheRD.get_cache(_shader, 0, [u_color, u_depth, u_params])
		if not uset.is_valid():
			continue

		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
		_rd.compute_list_bind_uniform_set(cl, uset, 0)
		_rd.compute_list_dispatch(cl, x_groups, y_groups, 1)
		_rd.compute_list_end()
