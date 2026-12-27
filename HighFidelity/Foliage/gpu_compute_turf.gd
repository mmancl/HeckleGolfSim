extends Node3D
class_name GPUComputeTurf

## GPUComputeTurf (Phase 5.1 + 5.2)
## Pure Vulkan / D3D12 / Metal RenderingDevice compute-driven multi-cut 3D turf engine:
##   - Zero CPU MultiMesh rebuild loops (0.0 ms CPU scatter cost!)
##   - 3 seamless indirect MultiMesh LODs written straight into Godot 4.7 GPU instance &
##     VkDrawIndexedIndirectCommand buffers via RenderingServer.multimesh_get_*_rd_rid():
##       * LOD0 (0 - 18m): 6-blade staggered 5-vertex curved Bezier micro-tufts covering
##         Tee (8mm), Fairway (12mm), Collar (18mm), First-Cut (45mm), Rough (95mm),
##         and Deep Fescue (350-650mm) + ultra-dense ball-lie hero ring (~13k blades/m^2).
##       * LOD1 (18 - 65m): 8-blade 3-vertex tapered tufts with width compensation.
##       * LOD2 (65 - 160m): 12-blade crossed rough/fescue tuft strips color-matched to ground.
##   - GPU Frustum Culling + conservative Reverse-Z Hi-Z Occlusion Culling.
##   - 256x256 R16F local Turf Depression Stamp (2m x 2m) + world-projected Contact-AO Decal.
##   - Critical Readability Guardrail: hard ball-sphere clearance + camera sightline parting cone
##     ensuring >= 55-65% of the white golf ball stays unobstructed even in deep rough!

const NODE_NAME := "GPUComputeTurf"
const POPULATE_SHADER_PATH := "res://HighFidelity/Foliage/shaders/turf_populate.glsl"
const STAMP_SHADER_PATH := "res://HighFidelity/Foliage/shaders/turf_depression_stamp.glsl"
const CLAMP_SHADER_PATH := "res://HighFidelity/Foliage/shaders/turf_clamp_cmd.glsl"
const HIZ_SHADER_PATH := "res://HighFidelity/Foliage/shaders/turf_hiz_downsample.glsl"
const BLADE_SHADER_PATH := "res://HighFidelity/Foliage/shaders/turf_gpu_blades.gdshader"

const LOD0_MAX_INSTANCES: int = 120000
const LOD1_MAX_INSTANCES: int = 96000
const LOD2_MAX_INSTANCES: int = 115000
const TURF_RENDER_LAYER_BIT: int = 1 << 18  # Layer 19 (skipped by lake planar reflection camera!)
const EXCL_MASK_SIZE: int = 2048
const STAMP_SIZE: int = 256
const STAMP_WORLD_SIZE_M: float = 2.0
const HIZ_W: int = 256
const HIZ_H: int = 144
const HIZ_MIPS: int = 4
const BALL_RADIUS_M: float = 0.021335

# World-snapped grid sizes (aligned to cell multiples for zero swimming!)
const HERO_CELL_M: float = 0.022
const HERO_GRID_N: int = 112        # ~2.46m x 2.46m around ball (12,544 slots)
const INNER_CELL_M: float = 0.0625
const INNER_GRID_N: int = 192       # 12m x 12m around camera
const LOD0_CELL_M: float = 0.15
const LOD0_GRID_N: int = 344        # ~51.6m x 51.6m (25.8m radius) around camera
const LOD1_CELL_M: float = 0.46
const LOD1_GRID_N: int = 480        # ~220.8m x 220.8m (110.4m radius) around camera
const LOD2_CELL_M: float = 1.25
const LOD2_GRID_N: int = 520        # 650m x 650m (325m / ~355 yd radius — dense interlocking carpet!)

var _scene_root: Node = null
var _terrain_mesh: MeshInstance3D = null
var _rd: RenderingDevice = null
var _init_ok: bool = false
var _fescue_enabled: bool = true
var _density_scale: float = 1.0
var _grass_visible: bool = true
var _cpu_dispatch_us: int = 0
var _last_gpu_turf_ms: float = -1.0
var _last_lod_counts: Dictionary = {"lod0": 0, "lod1": 0, "lod2": 0}
var _timestamps_enabled: bool = false
var _frame_counter: int = 0

# Compute pipelines & samplers
var _pop_shader: RID
var _pop_pipeline: RID
var _stamp_shader: RID
var _stamp_pipeline: RID
var _clamp_shader: RID
var _clamp_pipeline: RID
var _hiz_shader: RID
var _hiz_pipeline: RID
var _linear_clamp_sampler: RID
var _nearest_clamp_sampler: RID

# GPU buffers & textures
var _ubo_rids: Array[RID] = [] # 5 passes: hero, inner, lod0, lod1, lod2
var _stamp_ubo: RID
var _depression_tex: RID
var _height_tex: RID
var _excl_mask_tex: RID
var _has_excl_mask: bool = false
var _divot_zones: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
var _divot_cursor: int = 0
var _fallback_black_tex: RID
var _fallback_white_tex: RID
var _fallback_mid_tex: RID
var _hiz_tex: RID
var _hiz_mip_views: Array[RID] = []
var _hiz_ready: bool = false
var _hiz_effect: TurfHiZCompositor = null

# MultiMesh indirect rendering nodes
var _lod_meshes: Array[ArrayMesh] = []
var _lod_mmis: Array[MultiMeshInstance3D] = []
var _lod_mm_rids: Array[RID] = []
var _lod_inst_bufs: Array[RID] = []
var _lod_cmd_bufs: Array[RID] = []
var _lod_index_counts: Array[int] = [0, 0, 0]
var _lod_max_counts: Array[int] = [LOD0_MAX_INSTANCES, LOD1_MAX_INSTANCES, LOD2_MAX_INSTANCES]
var _blade_mat: ShaderMaterial = null
var _ball_ao_decal: Decal = null

# Terrain & texture metadata
var _terrain_min_xz: Vector2 = Vector2(-500.0, -500.0)
var _terrain_size_xz: Vector2 = Vector2(1000.0, 1000.0)
var _height_bounds: Vector4 = Vector4(-500.0, -500.0, 1000.0, 1000.0)
var _height_arr: PackedFloat32Array = PackedFloat32Array()
var _height_cols: int = 0
var _height_rows: int = 0
var _sdf_clip_bounds: Vector4 = Vector4(0.0, 0.0, 1.0, 1.0)
var _mower_bounds: Vector4 = Vector4(0.0, 0.0, 1.0, 1.0)
var _min_y_fallback: float = 0.0
var _has_height: bool = false
var _has_sdf: bool = false
var _has_sdf_clip: bool = false
var _has_mower: bool = false
var _has_ultra_rough: bool = false
var _has_splat: bool = false
var _has_aerial_macro_tint: bool = false
var _sdf_a_tex: Texture2D = null
var _sdf_b_tex: Texture2D = null
var _sdf_clip_a_tex: Texture2D = null
var _sdf_clip_b_tex: Texture2D = null
var _mower_tex: Texture2D = null
var _ultra_rough_tex: Texture2D = null
var _splat_tex: Texture2D = null
var _noise_macro_tex: Texture2D = null
var _aerial_macro_tint_tex: Texture2D = null
var _macro_tint_strength: float = 0.22
var _hyperreal_turf_v2: float = 1.0
var _desert_biome_weight: float = 0.0

# Render-thread state snapshot (copied cleanly from main thread)
var _prev_view_proj: Projection = Projection.IDENTITY
var _prev_cam_pos: Vector3 = Vector3(99999.0, 99999.0, 99999.0)
var _prev_cam_fwd: Vector3 = Vector3(0.0, 0.0, -1.0)
var _has_prev_vp: bool = false
var _last_ball_stamp_pos: Vector3 = Vector3(99999.0, 99999.0, 99999.0)
var _cached_ball: Node3D = null
var _ball_override_pos: Vector3 = Vector3(0.0, -99999.0, 0.0)
var _ball_override_active: bool = false
var _time_accum: float = 0.0
var _flight_lod0_fade: float = 1.0
var _flight_lod1_fade: float = 1.0
var _last_is_ball_flying: bool = false
var _last_cam_agl: float = 1.5


static func is_supported() -> bool:
	return (not MobilePerformance.is_mobile()) and RenderingServer.get_rendering_device() != null


func is_initialized() -> bool:
	return _init_ok


func get_last_cpu_dispatch_ms() -> float:
	return float(_cpu_dispatch_us) / 1000.0


func get_last_gpu_turf_ms() -> float:
	return _last_gpu_turf_ms


func get_last_lod_counts() -> Dictionary:
	return _last_lod_counts.duplicate()


func set_ball_override(world_pos: Vector3, active: bool) -> void:
	_ball_override_pos = world_pos
	_ball_override_active = active
	_last_ball_stamp_pos = Vector3(99999.0, 99999.0, 99999.0)


func set_density_scale(scale: float) -> void:
	_density_scale = clampf(scale, 0.25, 1.0)


func set_turf_visible(vis: bool) -> void:
	_grass_visible = vis
	for mmi in _lod_mmis:
		if is_instance_valid(mmi):
			mmi.visible = vis
	if _ball_ao_decal != null and is_instance_valid(_ball_ao_decal) and not vis:
		_ball_ao_decal.visible = false


func set_fescue_enabled(enabled: bool) -> void:
	_fescue_enabled = enabled


func register_divot_zone(world_pos: Vector3, radius_m: float) -> void:
	_divot_zones[_divot_cursor % 4] = Vector4(world_pos.x, world_pos.y, world_pos.z, maxf(radius_m, 0.04))
	_divot_cursor += 1


func clear_divot_zones() -> void:
	for i in range(4):
		_divot_zones[i] = Vector4.ZERO
	_divot_cursor = 0


func read_back_indirect_counts() -> Dictionary:
	if not _init_ok or _rd == null:
		return {"lod0": 0, "lod1": 0, "lod2": 0}
	var out := {}
	var keys := ["lod0", "lod1", "lod2"]
	for i in range(3):
		if _lod_cmd_bufs[i].is_valid():
			var bytes := _rd.buffer_get_data(_lod_cmd_bufs[i], 0, 20)
			if bytes.size() >= 8:
				var u32 := bytes.to_int32_array()
				out[keys[i]] = clampi(u32[1], 0, _lod_max_counts[i])
			else:
				out[keys[i]] = 0
		else:
			out[keys[i]] = 0
	_last_lod_counts = out
	return out


func setup(scene_root: Node) -> bool:
	teardown()
	_scene_root = scene_root
	if _scene_root == null or not is_supported():
		return false
	if not MobilePerformance.is_ultra_course_scene(_scene_root):
		return false

	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return false

	_discover_terrain_inputs()
	_init_blade_material()
	_init_ball_ao_decal()
	if not _init_indirect_multimeshes():
		push_warning("[GPUComputeTurf] Indirect MultiMesh allocation failed; falling back.")
		teardown()
		return false

	# Initialize compute shaders & GPU resources on the rendering thread cleanly
	_init_ok = _init_rd_resources()
	if not _init_ok:
		push_warning("[GPUComputeTurf] RenderingDevice compute initialization failed.")
		teardown()
		return false

	_attach_hiz_compositor()
	RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
	set_process(true)
	print("[GPUComputeTurf] Initialized OK (height=%s sdf=%s clip=%s mower=%s ultra_rough=%s splat=%s hiz=%s)" % [
		str(_has_height), str(_has_sdf), str(_has_sdf_clip), str(_has_mower),
		str(_has_ultra_rough), str(_has_splat), str(_hiz_pipeline.is_valid())
	])
	return true


func teardown() -> void:
	set_process(false)
	if RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_on_frame_pre_draw)
	_detach_hiz_compositor()
	_free_rd_resources()
	for mmi in _lod_mmis:
		if is_instance_valid(mmi):
			if mmi.get_parent() != null:
				mmi.get_parent().remove_child(mmi)
			mmi.queue_free()
	_lod_mmis.clear()
	# Keep ArrayMesh references alive as long as GPU MultiMesh references their RIDs
	_lod_meshes.clear()
	_lod_mm_rids.clear()
	_lod_inst_bufs.clear()
	_lod_cmd_bufs.clear()
	if _ball_ao_decal != null and is_instance_valid(_ball_ao_decal):
		if _ball_ao_decal.get_parent() != null:
			_ball_ao_decal.get_parent().remove_child(_ball_ao_decal)
		_ball_ao_decal.queue_free()
		_ball_ao_decal = null
	_init_ok = false
	_hiz_ready = false
	_has_prev_vp = false


func _exit_tree() -> void:
	teardown()


func _process(delta: float) -> void:
	if not _init_ok or not _grass_visible:
		return
	var dt := minf(delta, 0.1)
	_time_accum += dt
	_update_flight_lod_fades(dt)
	_sync_wind_and_sun_uniforms()
	_update_ball_ao_decal()


func _sample_cpu_ground_y(wx: float, wz: float) -> float:
	if _height_cols >= 2 and _height_rows >= 2 and _height_bounds.z > 1.0 and _height_bounds.w > 1.0 and _height_arr.size() == _height_cols * _height_rows:
		var u := clampf((wx - _height_bounds.x) / _height_bounds.z, 0.0, 1.0) * float(_height_cols - 1)
		var v := clampf((wz - _height_bounds.y) / _height_bounds.w, 0.0, 1.0) * float(_height_rows - 1)
		var x0 := mini(int(floorf(u)), _height_cols - 2)
		var y0 := mini(int(floorf(v)), _height_rows - 2)
		var fx := u - float(x0)
		var fy := v - float(y0)
		var row0 := y0 * _height_cols
		var row1 := (y0 + 1) * _height_cols
		var h00 := _height_arr[row0 + x0]
		var h10 := _height_arr[row0 + x0 + 1]
		var h01 := _height_arr[row1 + x0]
		var h11 := _height_arr[row1 + x0 + 1]
		return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)
	return _min_y_fallback


func _update_flight_lod_fades(dt: float) -> void:
	var b := _find_ball()
	var is_flying := false
	if not _ball_override_active and b != null and is_instance_valid(b) and b.get("state") != null:
		is_flying = (int(b.get("state")) != 0)
	var cam_agl := 1.5
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp != null else null
	if cam != null and is_instance_valid(cam):
		var cpos := cam.get_global_transform_interpolated().origin
		cam_agl = maxf(cpos.y - _sample_cpu_ground_y(cpos.x, cpos.z), 0.0)
	_last_is_ball_flying = is_flying
	_last_cam_agl = cam_agl
	# Suppress the sweeping close-range LOD0 wave during ball flight & elevated flyovers;
	# smoothly bring it right back in when settled low behind the resting ball!
	var alt_suppress := smoothstep(4.5, 11.5, cam_agl)
	var target0 := 0.0 if is_flying else (1.0 - alt_suppress)
	var rate0 := 16.0 if target0 < _flight_lod0_fade else 3.5
	_flight_lod0_fade = lerpf(_flight_lod0_fade, target0, clampf(dt * rate0, 0.0, 1.0))
	if absf(_flight_lod0_fade - target0) < 0.005:
		_flight_lod0_fade = target0
	# Softly taper LOD1 only during very high aerial hole-overview cameras (> 16m AGL)
	var target1 := 1.0 - smoothstep(16.0, 34.0, cam_agl)
	var rate1 := 8.0 if target1 < _flight_lod1_fade else 3.5
	_flight_lod1_fade = lerpf(_flight_lod1_fade, target1, clampf(dt * rate1, 0.0, 1.0))
	if absf(_flight_lod1_fade - target1) < 0.005:
		_flight_lod1_fade = target1


func _free_rd_resources() -> void:
	if _rd == null:
		return
	var rids: Array[RID] = []
	for mv in _hiz_mip_views:
		if mv.is_valid():
			rids.append(mv)
	_hiz_mip_views.clear()
	for r in [_hiz_tex, _height_tex, _excl_mask_tex, _depression_tex, _fallback_black_tex, _fallback_white_tex, _fallback_mid_tex,
		_stamp_ubo, _linear_clamp_sampler, _nearest_clamp_sampler,
		_pop_pipeline, _pop_shader, _stamp_pipeline, _stamp_shader, _clamp_pipeline, _clamp_shader,
		_hiz_pipeline, _hiz_shader]:
		if r.is_valid():
			rids.append(r)
	for u in _ubo_rids:
		if u.is_valid():
			rids.append(u)
	_ubo_rids.clear()
	_hiz_tex = RID()
	_height_tex = RID()
	_excl_mask_tex = RID()
	_has_excl_mask = false
	_depression_tex = RID()
	_fallback_black_tex = RID()
	_fallback_white_tex = RID()
	_fallback_mid_tex = RID()
	_stamp_ubo = RID()
	_linear_clamp_sampler = RID()
	_nearest_clamp_sampler = RID()
	_pop_pipeline = RID()
	_pop_shader = RID()
	_stamp_pipeline = RID()
	_stamp_shader = RID()
	_clamp_pipeline = RID()
	_clamp_shader = RID()
	_hiz_pipeline = RID()
	_hiz_shader = RID()
	if not rids.is_empty():
		var rd_ref := _rd
		RenderingServer.call_on_render_thread(func() -> void:
			if rd_ref == null:
				return
			for rid in rids:
				if rid.is_valid():
					rd_ref.free_rid(rid)
		)


func _compile_compute(path: String) -> Array:
	if not FileAccess.file_exists(path):
		push_warning("[GPUComputeTurf] Missing compute shader: %s" % path)
		return [RID(), RID()]
	var src := RDShaderSource.new()
	src.set_stage_source(RenderingDevice.SHADER_STAGE_COMPUTE, FileAccess.get_file_as_string(path))
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv == null or spirv.compile_error_compute != "":
		push_warning("[GPUComputeTurf] Compile error in %s: %s" % [path, spirv.compile_error_compute if spirv != null else "null"])
		return [RID(), RID()]
	var sh := _rd.shader_create_from_spirv(spirv)
	if not sh.is_valid():
		return [RID(), RID()]
	var pipe := _rd.compute_pipeline_create(sh)
	if not pipe.is_valid():
		_rd.free_rid(sh)
		return [RID(), RID()]
	return [sh, pipe]


func _create_solid_tex_rgba8(r: int, g: int, b: int, a: int) -> RID:
	var fmt := RDTextureFormat.new()
	fmt.width = 4
	fmt.height = 4
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	var bytes := PackedByteArray()
	bytes.resize(4 * 4 * 4)
	for i in range(16):
		bytes[i * 4 + 0] = r
		bytes[i * 4 + 1] = g
		bytes[i * 4 + 2] = b
		bytes[i * 4 + 3] = a
	return _rd.texture_create(fmt, RDTextureView.new(), [bytes])


func _init_rd_resources() -> bool:
	var p_pop := _compile_compute(POPULATE_SHADER_PATH)
	_pop_shader = p_pop[0]; _pop_pipeline = p_pop[1]
	var p_st := _compile_compute(STAMP_SHADER_PATH)
	_stamp_shader = p_st[0]; _stamp_pipeline = p_st[1]
	var p_cl := _compile_compute(CLAMP_SHADER_PATH)
	_clamp_shader = p_cl[0]; _clamp_pipeline = p_cl[1]
	var p_hz := _compile_compute(HIZ_SHADER_PATH)
	_hiz_shader = p_hz[0]; _hiz_pipeline = p_hz[1]
	if not (_pop_pipeline.is_valid() and _stamp_pipeline.is_valid() and _clamp_pipeline.is_valid()):
		return false

	var ls := RDSamplerState.new()
	ls.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ls.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ls.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ls.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	ls.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_linear_clamp_sampler = _rd.sampler_create(ls)

	var ns := RDSamplerState.new()
	ns.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	ns.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	ns.mip_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	ns.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	ns.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_nearest_clamp_sampler = _rd.sampler_create(ns)

	_fallback_black_tex = _create_solid_tex_rgba8(0, 0, 0, 0)
	_fallback_white_tex = _create_solid_tex_rgba8(255, 255, 255, 255)
	_fallback_mid_tex = _create_solid_tex_rgba8(128, 128, 128, 0)

	# 256x256 R16F local ball-lie turf depression stamp (2m x 2m)
	var dfmt := RDTextureFormat.new()
	dfmt.width = STAMP_SIZE
	dfmt.height = STAMP_SIZE
	dfmt.format = RenderingDevice.DATA_FORMAT_R16_SFLOAT
	dfmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_depression_tex = _rd.texture_create(dfmt, RDTextureView.new())

	# Conservative Hi-Z min-depth pyramid (256x144 R32F, 4 mips)
	if _hiz_pipeline.is_valid():
		var hfmt := RDTextureFormat.new()
		hfmt.width = HIZ_W
		hfmt.height = HIZ_H
		hfmt.mipmaps = HIZ_MIPS
		hfmt.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
		hfmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		_hiz_tex = _rd.texture_create(hfmt, RDTextureView.new())
		if _hiz_tex.is_valid():
			for m in range(HIZ_MIPS):
				var mv := _rd.texture_create_shared_from_slice(RDTextureView.new(), _hiz_tex, 0, m)
				_hiz_mip_views.append(mv)

	# UBOs: 5 populate passes (2x mat4 + 6x vec4 frustum + 10x vec4 + 4x divot vec4 = 544 bytes) + 1 stamp UBO (64 bytes)
	var pop_zero := PackedByteArray()
	pop_zero.resize(544)
	for _i in range(5):
		_ubo_rids.append(_rd.uniform_buffer_create(544, pop_zero))
	var st_zero := PackedByteArray()
	st_zero.resize(64)
	_stamp_ubo = _rd.uniform_buffer_create(64, st_zero)

	_upload_height_texture()
	_upload_exclusion_mask()
	return true


func _discover_terrain_inputs() -> void:
	_terrain_mesh = null
	for tname in ["UnifiedTerrain", "DynamicGround", "RangeFairwayGround", "GroundTurfMesh", "PuttingRoughMesh", "RoughGround", "TeeRoughTurf", "Terrain", "TerrainMesh"]:
		_terrain_mesh = _scene_root.find_child(tname, true, false) as MeshInstance3D
		if _terrain_mesh != null:
			break
	if _terrain_mesh == null or _terrain_mesh.mesh == null:
		return

	var aabb := _terrain_mesh.mesh.get_aabb()
	var xf := _terrain_mesh.global_transform if _terrain_mesh.is_inside_tree() else _terrain_mesh.transform
	_terrain_min_xz = Vector2(xf.origin.x + aabb.position.x, xf.origin.z + aabb.position.z)
	_terrain_size_xz = Vector2(maxf(aabb.size.x, 1.0), maxf(aabb.size.z, 1.0))
	_min_y_fallback = xf.origin.y + aabb.position.y

	var sm := _terrain_mesh.material_override as ShaderMaterial
	if sm == null and _terrain_mesh.mesh.get_surface_count() > 0:
		sm = _terrain_mesh.mesh.surface_get_material(0) as ShaderMaterial

	_aerial_macro_tint_tex = null
	_has_aerial_macro_tint = false
	_macro_tint_strength = 0.22
	_hyperreal_turf_v2 = 1.0

	if sm != null:
		_sdf_a_tex = sm.get_shader_parameter("sdf_agronomy_a") as Texture2D
		_sdf_b_tex = sm.get_shader_parameter("sdf_agronomy_b") as Texture2D
		var raw_sdf = sm.get_shader_parameter("has_sdf_agronomy")
		_has_sdf = (raw_sdf == true) and _sdf_a_tex != null and _sdf_b_tex != null
		_sdf_clip_a_tex = sm.get_shader_parameter("sdf_clipmap_a") as Texture2D
		_sdf_clip_b_tex = sm.get_shader_parameter("sdf_clipmap_b") as Texture2D
		var cb = sm.get_shader_parameter("sdf_clipmap_bounds")
		if cb is Vector4:
			_sdf_clip_bounds = cb
		var raw_clip = sm.get_shader_parameter("has_sdf_clipmap")
		_has_sdf_clip = (raw_clip == true) and _sdf_clip_a_tex != null and _sdf_clip_b_tex != null and _sdf_clip_bounds.z > 1.0
		_mower_tex = sm.get_shader_parameter("mower_lay_field") as Texture2D
		var mb = sm.get_shader_parameter("mower_lay_bounds")
		if mb is Vector4:
			_mower_bounds = mb
		var raw_mow = sm.get_shader_parameter("has_mower_lay_field")
		_has_mower = (raw_mow == true) and _mower_tex != null and _mower_bounds.z > 1.0
		_ultra_rough_tex = sm.get_shader_parameter("ultra_rough_map") as Texture2D
		_has_ultra_rough = _ultra_rough_tex != null
		_splat_tex = sm.get_shader_parameter("splat_map") as Texture2D
		_has_splat = _splat_tex != null
		_aerial_macro_tint_tex = sm.get_shader_parameter("aerial_macro_tint") as Texture2D
		var raw_aerial = sm.get_shader_parameter("has_aerial_macro_tint")
		_has_aerial_macro_tint = (raw_aerial == true) and _aerial_macro_tint_tex != null
		var raw_mts = sm.get_shader_parameter("macro_tint_strength")
		if raw_mts is float or raw_mts is int:
			_macro_tint_strength = float(raw_mts)
		var raw_v2 = sm.get_shader_parameter("hyperreal_turf_v2")
		if raw_v2 is float or raw_v2 is int:
			_hyperreal_turf_v2 = clampf(float(raw_v2), 0.0, 1.0)
		elif raw_v2 is bool:
			_hyperreal_turf_v2 = 1.0 if raw_v2 else 0.0
		var raw_db = sm.get_shader_parameter("desert_biome_weight")
		if raw_db is float or raw_db is int:
			_desert_biome_weight = clampf(float(raw_db), 0.0, 1.0)

	if _desert_biome_weight <= 0.01 and _scene_root != null and ResourceLoader.exists("res://HighFidelity/Foliage/biome_classifier.gd"):
		var bc = load("res://HighFidelity/Foliage/biome_classifier.gd")
		if bc != null and bc.has_method("detect_course_biome"):
			if str(bc.detect_course_biome(_scene_root)) == bc.DESERT_CANYON:
				_desert_biome_weight = 1.0

	if not _has_sdf and _scene_root.has_meta("ultra_practice_sdf_a") and _scene_root.has_meta("ultra_practice_sdf_b"):
		var psa := _scene_root.get_meta("ultra_practice_sdf_a") as Texture2D
		var psb := _scene_root.get_meta("ultra_practice_sdf_b") as Texture2D
		if psa != null and psb != null:
			_sdf_a_tex = psa
			_sdf_b_tex = psb
			_has_sdf = true

	if not _has_ultra_rough:
		var ensured := CourseDetailEnhancer.ensure_ultra_rough_zones_map(_scene_root, _terrain_mesh)
		if ensured != null:
			_ultra_rough_tex = ensured
			_has_ultra_rough = true

	var macro_path := "res://Courses/Environments/ultra/luts/noise_macro_lut.png"
	if ResourceLoader.exists(macro_path):
		_noise_macro_tex = load(macro_path) as Texture2D


func _upload_height_texture() -> void:
	_has_height = false
	var info: Dictionary = {}
	if _scene_root != null and _scene_root.has_meta("ultra_range_height_lookup"):
		var rinfo = _scene_root.get_meta("ultra_range_height_lookup")
		if rinfo is Dictionary:
			info = rinfo as Dictionary
	if info.is_empty():
		info = UltraCourseEnhancer.get_cached_terrain_height_lookup(_scene_root)
	var cols := int(info.get("cols", 0))
	var rows := int(info.get("rows", 0))
	var h_arr = info.get("height_array", null)
	if bool(info.get("is_regular_grid", false)) and cols >= 2 and rows >= 2 and cols <= 4096 and rows <= 4096 and h_arr is PackedFloat32Array and (h_arr as PackedFloat32Array).size() == cols * rows:
		var min_x := float(info["grid_min_x"])
		var max_x := float(info["grid_max_x"])
		var min_z := float(info["grid_min_z"])
		var max_z := float(info["grid_max_z"])
		_height_bounds = Vector4(min_x, min_z, maxf(max_x - min_x, 1.0), maxf(max_z - min_z, 1.0))
		_height_arr = h_arr
		_height_cols = cols
		_height_rows = rows
		_min_y_fallback = float(info.get("min_y", _min_y_fallback))

		var fmt := RDTextureFormat.new()
		fmt.width = cols
		fmt.height = rows
		fmt.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
		fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		_height_tex = _rd.texture_create(fmt, RDTextureView.new(), [(h_arr as PackedFloat32Array).to_byte_array()])
		_has_height = _height_tex.is_valid()
	if not _height_tex.is_valid():
		# Fallback 4x4 flat R32F texture
		var fmt := RDTextureFormat.new()
		fmt.width = 4
		fmt.height = 4
		fmt.format = RenderingDevice.DATA_FORMAT_R32_SFLOAT
		fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
		var f := PackedFloat32Array()
		f.resize(16)
		f.fill(_min_y_fallback)
		_height_tex = _rd.texture_create(fmt, RDTextureView.new(), [f.to_byte_array()])


func _upload_exclusion_mask() -> void:
	_has_excl_mask = false
	if _scene_root == null or _terrain_size_xz.x <= 1.0 or _terrain_size_xz.y <= 1.0:
		return
	var excl_idx: Dictionary = UltraCourseEnhancer.build_path_exclusion_index(_scene_root, 0.95, 1.45)
	if excl_idx.is_empty():
		return
	var segments: Array = excl_idx.get("segments", [])
	var tris: Array = excl_idx.get("tris", [])
	if segments.is_empty() and tris.is_empty():
		return

	var n := EXCL_MASK_SIZE
	var data := PackedByteArray()
	data.resize(n * n)
	data.fill(0)
	var min_x := _terrain_min_xz.x
	var min_z := _terrain_min_xz.y
	var inv_sx := float(n - 1) / _terrain_size_xz.x
	var inv_sz := float(n - 1) / _terrain_size_xz.y
	var sx := _terrain_size_xz.x / float(n - 1)
	var sz := _terrain_size_xz.y / float(n - 1)
	var blocked := 0

	# Direct bounded rasterization of polyline segments (cart paths & roads)
	for item in segments:
		var a: Vector2 = item["a"]
		var b: Vector2 = item["b"]
		var rad: float = float(item["radius"])
		var rad_sq: float = float(item["radius_sq"])
		var px0 := clampi(int(floor((minf(a.x, b.x) - rad - min_x) * inv_sx)), 0, n - 1)
		var px1 := clampi(int(ceil((maxf(a.x, b.x) + rad - min_x) * inv_sx)), 0, n - 1)
		var py0 := clampi(int(floor((minf(a.y, b.y) - rad - min_z) * inv_sz)), 0, n - 1)
		var py1 := clampi(int(ceil((maxf(a.y, b.y) + rad - min_z) * inv_sz)), 0, n - 1)
		var ab := b - a
		var ab_len_sq := ab.length_squared()
		for py in range(py0, py1 + 1):
			var wz := min_z + float(py) * sz
			var row := py * n
			for px in range(px0, px1 + 1):
				if data[row + px] == 255:
					continue
				var wx := min_x + float(px) * sx
				var pt := Vector2(wx, wz)
				var t := clampf((pt - a).dot(ab) / ab_len_sq, 0.0, 1.0) if ab_len_sq > 1e-8 else 0.0
				if pt.distance_squared_to(a + ab * t) <= rad_sq:
					data[row + px] = 255
					blocked += 1

	# Direct bounded rasterization of exact road, cart path, and bridge mesh triangles
	for item in tris:
		var a: Vector2 = item["a"]
		var b: Vector2 = item["b"]
		var c: Vector2 = item["c"]
		var m_sq: float = float(item["margin_sq"])
		var pad := sqrt(maxf(m_sq, 0.0))
		var px0 := clampi(int(floor((minf(a.x, minf(b.x, c.x)) - pad - min_x) * inv_sx)), 0, n - 1)
		var px1 := clampi(int(ceil((maxf(a.x, maxf(b.x, c.x)) + pad - min_x) * inv_sx)), 0, n - 1)
		var py0 := clampi(int(floor((minf(a.y, minf(b.y, c.y)) - pad - min_z) * inv_sz)), 0, n - 1)
		var py1 := clampi(int(ceil((maxf(a.y, maxf(b.y, c.y)) + pad - min_z) * inv_sz)), 0, n - 1)
		var ab := b - a
		var bc := c - b
		var ca := a - c
		var ab_lsq := ab.length_squared()
		var bc_lsq := bc.length_squared()
		var ca_lsq := ca.length_squared()
		for py in range(py0, py1 + 1):
			var wz := min_z + float(py) * sz
			var row := py * n
			for px in range(px0, px1 + 1):
				if data[row + px] == 255:
					continue
				var wx := min_x + float(px) * sx
				var d1 := (wx - b.x) * (a.y - b.y) - (a.x - b.x) * (wz - b.y)
				var d2 := (wx - c.x) * (b.y - c.y) - (b.x - c.x) * (wz - c.y)
				var d3 := (wx - a.x) * (c.y - a.y) - (c.x - a.x) * (wz - a.y)
				var inside := not (((d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)) and ((d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)))
				if inside:
					data[row + px] = 255
					blocked += 1
				elif m_sq > 0.0:
					var pt := Vector2(wx, wz)
					var t0 := clampf((pt - a).dot(ab) / ab_lsq, 0.0, 1.0) if ab_lsq > 1e-8 else 0.0
					if pt.distance_squared_to(a + ab * t0) <= m_sq:
						data[row + px] = 255
						blocked += 1
						continue
					var t1 := clampf((pt - b).dot(bc) / bc_lsq, 0.0, 1.0) if bc_lsq > 1e-8 else 0.0
					if pt.distance_squared_to(b + bc * t1) <= m_sq:
						data[row + px] = 255
						blocked += 1
						continue
					var t2 := clampf((pt - c).dot(ca) / ca_lsq, 0.0, 1.0) if ca_lsq > 1e-8 else 0.0
					if pt.distance_squared_to(c + ca * t2) <= m_sq:
						data[row + px] = 255
						blocked += 1

	var rep_lake_y: float = float(_scene_root.get_meta("repaired_lake_surface_y", -99999.0))
	if rep_lake_y > -9000.0 and _has_height and _height_cols >= 2 and _height_rows >= 2 and _height_arr.size() == _height_cols * _height_rows:
		var h_sx := _height_bounds.z
		var h_sz := _height_bounds.w
		if h_sx > 1.0 and h_sz > 1.0:
			for py in range(n):
				var wz := min_z + float(py) * sz
				var hv := clampf((wz - _height_bounds.y) / h_sz, 0.0, 1.0)
				var hy_i := clampi(int(round(hv * float(_height_rows - 1))), 0, _height_rows - 1)
				var h_row := hy_i * _height_cols
				var d_row := py * n
				for px in range(n):
					if data[d_row + px] == 255:
						continue
					var wx := min_x + float(px) * sx
					var hu := clampf((wx - _height_bounds.x) / h_sx, 0.0, 1.0)
					var hx_i := clampi(int(round(hu * float(_height_cols - 1))), 0, _height_cols - 1)
					if _height_arr[h_row + hx_i] <= rep_lake_y + 0.16:
						data[d_row + px] = 255
						blocked += 1

	var fmt := RDTextureFormat.new()
	fmt.width = n
	fmt.height = n
	fmt.format = RenderingDevice.DATA_FORMAT_R8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_excl_mask_tex = _rd.texture_create(fmt, RDTextureView.new(), [data])
	_has_excl_mask = _excl_mask_tex.is_valid() and blocked > 0


func _build_curved_tuft_mesh(blade_count: int, segments_per_blade: int, spread_r: float, base_w: float, seed_val: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	var denom := maxf(float(blade_count - 1), 1.0)
	for b in range(blade_count):
		var ang := (float(b) / float(blade_count)) * TAU + rng.randf_range(-0.32, 0.32)
		var rad := rng.randf_range(0.0, spread_r)
		var bx := cos(ang) * rad
		var bz := sin(ang) * rad
		var yaw := rng.randf() * TAU
		var side := Vector3(cos(yaw), 0.0, sin(yaw))
		var arch_dir := Vector3(-sin(yaw), 0.0, cos(yaw))
		var h_mul := rng.randf_range(0.76, 1.24)
		var w_half := base_w * rng.randf_range(0.84, 1.18) * 0.5
		# Keep local horizontal bend proportional to tuft spread (NOT 0.44m!) so short 8-12mm
		# tee/fairway blades NEVER stretch horizontally like spider legs under non-uniform Y scaling.
		# Height-proportional Bezier arching is applied smoothly in turf_gpu_blades.gdshader!
		var bend := rng.randf_range(0.002, 0.008)
		var blade_meta := Color(
			float(b) / denom,
			1.0 if b == 0 else 0.0,
			rng.randf(),
			1.0
		)
		var base_v := verts.size()

		if segments_per_blade >= 2:
			# 5-vertex curved quadratic Bezier blade (3 triangles: 2 lower + 2 mid + 1 tip)
			var p0 := Vector3(bx, 0.0, bz)
			var p1 := Vector3(bx, h_mul * 0.52, bz) + arch_dir * (bend * 0.28)
			var p2 := Vector3(bx, h_mul, bz) + arch_dir * bend
			var mid_w := w_half * 0.62
			verts.append(p0 - side * w_half)
			verts.append(p0 + side * w_half)
			verts.append(p1 - side * mid_w)
			verts.append(p1 + side * mid_w)
			verts.append(p2)
			var n0 := (Vector3.UP + side * -0.25).normalized()
			var n1 := (Vector3.UP + side * 0.25).normalized()
			var nt := (Vector3.UP - arch_dir * 0.28).normalized()
			norms.append(n0); norms.append(n1); norms.append(n0); norms.append(n1); norms.append(nt)
			uvs.append(Vector2(0.0, 1.0)); uvs.append(Vector2(1.0, 1.0))
			uvs.append(Vector2(0.0, 0.48)); uvs.append(Vector2(1.0, 0.48))
			uvs.append(Vector2(0.5, 0.0))
			colors.append(blade_meta); colors.append(blade_meta); colors.append(blade_meta); colors.append(blade_meta); colors.append(blade_meta)
			indices.append(base_v + 0); indices.append(base_v + 1); indices.append(base_v + 2)
			indices.append(base_v + 2); indices.append(base_v + 1); indices.append(base_v + 3)
			indices.append(base_v + 2); indices.append(base_v + 3); indices.append(base_v + 4)
		else:
			# 3-vertex tapered blade (1 triangle)
			var p0 := Vector3(bx, 0.0, bz)
			var p2 := Vector3(bx, h_mul, bz) + arch_dir * (bend * 0.85)
			verts.append(p0 - side * w_half)
			verts.append(p0 + side * w_half)
			verts.append(p2)
			norms.append((Vector3.UP - side * 0.2).normalized())
			norms.append((Vector3.UP + side * 0.2).normalized())
			norms.append((Vector3.UP - arch_dir * 0.25).normalized())
			uvs.append(Vector2(0.0, 1.0)); uvs.append(Vector2(1.0, 1.0)); uvs.append(Vector2(0.5, 0.0))
			colors.append(blade_meta); colors.append(blade_meta); colors.append(blade_meta)
			indices.append(base_v + 0); indices.append(base_v + 1); indices.append(base_v + 2)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _init_blade_material() -> void:
	var sh := load(BLADE_SHADER_PATH) as Shader
	_blade_mat = ShaderMaterial.new()
	_blade_mat.shader = sh
	if _noise_macro_tex != null:
		_blade_mat.set_shader_parameter("noise_macro_lut", _noise_macro_tex)
	if _has_mower and _mower_tex != null:
		_blade_mat.set_shader_parameter("mower_lay_field", _mower_tex)
		_blade_mat.set_shader_parameter("mower_lay_bounds", _mower_bounds)
		_blade_mat.set_shader_parameter("has_mower_lay_field", true)
	else:
		_blade_mat.set_shader_parameter("has_mower_lay_field", false)
	_blade_mat.set_shader_parameter("terrain_bounds", Vector4(_terrain_min_xz.x, _terrain_min_xz.y, _terrain_size_xz.x, _terrain_size_xz.y))
	_blade_mat.set_shader_parameter("hyperreal_turf_v2", _hyperreal_turf_v2)
	_blade_mat.set_shader_parameter("desert_biome_weight", _desert_biome_weight)
	_blade_mat.set_shader_parameter("macro_tint_strength", _macro_tint_strength)
	if _has_aerial_macro_tint and _aerial_macro_tint_tex != null:
		_blade_mat.set_shader_parameter("aerial_macro_tint", _aerial_macro_tint_tex)
		_blade_mat.set_shader_parameter("has_aerial_macro_tint", true)
	else:
		_blade_mat.set_shader_parameter("has_aerial_macro_tint", false)
	UltraLightingGlobals.bind_lighting_textures_to_material(_blade_mat)


func _init_ball_ao_decal() -> void:
	# Soft world-projected Contact-AO Decal scaled dynamically by turf cut height
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var bytes := PackedByteArray()
	bytes.resize(128 * 128 * 4)
	for y in range(128):
		var dy := (float(y) + 0.5) / 128.0 * 2.0 - 1.0
		for x in range(128):
			var dx := (float(x) + 0.5) / 128.0 * 2.0 - 1.0
			var r := sqrt(dx * dx + dy * dy)
			var core := exp(-r * r * 11.5)
			var a := clampf(core * (1.0 - smoothstep(0.65, 1.0, r)), 0.0, 1.0)
			var i := (y * 128 + x) * 4
			bytes[i + 0] = 6
			bytes[i + 1] = 10
			bytes[i + 2] = 4
			bytes[i + 3] = int(round(a * 255.0))
	img.set_data(128, 128, false, Image.FORMAT_RGBA8, bytes)
	var tex := ImageTexture.create_from_image(img)

	_ball_ao_decal = Decal.new()
	_ball_ao_decal.name = "BallLieContactAODecal"
	_ball_ao_decal.texture_albedo = tex
	_ball_ao_decal.size = Vector3(0.24, 0.35, 0.24)
	_ball_ao_decal.modulate = Color(1.0, 1.0, 1.0, 0.42)
	_ball_ao_decal.upper_fade = 0.2
	_ball_ao_decal.lower_fade = 0.2
	_ball_ao_decal.visible = false
	add_child(_ball_ao_decal)


func _init_indirect_multimeshes() -> bool:
	# LOD0: 5-blade staggered 5-vert curved Bezier micro-tuft (lean early-Z opaque!)
	var m0 := _build_curved_tuft_mesh(5, 2, 0.026, 0.009, 101)
	# LOD1: 6-blade 3-vert tapered tuft
	var m1 := _build_curved_tuft_mesh(6, 1, 0.058, 0.014, 202)
	# LOD2: 10-blade wide interlocking rough/fescue meadow cluster (matches 1.25m cell spacing seamlessly!)
	var m2 := _build_curved_tuft_mesh(10, 1, 0.42, 0.044, 303)
	var meshes: Array[ArrayMesh] = [m0, m1, m2]
	var names := ["GPUTurf_LOD0", "GPUTurf_LOD1", "GPUTurf_LOD2"]
	var world_aabb := AABB(Vector3(-4000.0, -500.0, -4000.0), Vector3(8000.0, 1000.0, 8000.0))

	for i in range(3):
		var mm := MultiMesh.new()
		var mm_rid := mm.get_rid()
		var mesh_rid := meshes[i].get_rid()
		# Godot 4.7 order requirement: allocate_data(..., use_indirect=true) BEFORE set_mesh
		# so both instance buffer AND VkDrawIndexedIndirectCommand buffer RIDs are allocated!
		RenderingServer.multimesh_allocate_data(
			mm_rid,
			_lod_max_counts[i],
			RenderingServer.MULTIMESH_TRANSFORM_3D,
			false,
			true,
			true
		)
		RenderingServer.multimesh_set_mesh(mm_rid, mesh_rid)
		RenderingServer.multimesh_set_custom_aabb(mm_rid, world_aabb)

		var inst_buf := RenderingServer.multimesh_get_buffer_rd_rid(mm_rid)
		var cmd_buf := RenderingServer.multimesh_get_command_buffer_rd_rid(mm_rid)
		if not inst_buf.is_valid() or not cmd_buf.is_valid():
			push_warning("[GPUComputeTurf] Invalid RD buffer RID for %s (inst=%s cmd=%s)" % [names[i], str(inst_buf.is_valid()), str(cmd_buf.is_valid())])
			return false

		var idx_arr := meshes[i].surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array
		_lod_index_counts[i] = idx_arr.size()
		_lod_meshes.append(meshes[i])
		_lod_mm_rids.append(mm_rid)
		_lod_inst_bufs.append(inst_buf)
		_lod_cmd_bufs.append(cmd_buf)

		var mmi := MultiMeshInstance3D.new()
		mmi.name = names[i]
		mmi.multimesh = mm
		mmi.material_override = _blade_mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = world_aabb
		# Render on Layer 19 (main camera sees all 20 layers; half-res lake reflection camera skips Layer 19!)
		mmi.layers = TURF_RENDER_LAYER_BIT
		add_child(mmi)
		_lod_mmis.append(mmi)

		# Clear command buffer initially
		var init_cmd := PackedInt32Array([_lod_index_counts[i], 0, 0, 0, 0])
		_rd.buffer_update(cmd_buf, 0, 20, init_cmd.to_byte_array())

	return true


func _attach_hiz_compositor() -> void:
	if not _hiz_pipeline.is_valid() or not _hiz_tex.is_valid():
		return
	var env := _find_environment()
	if env == null:
		return
	if _hiz_effect == null:
		_hiz_effect = TurfHiZCompositor.new()
		_hiz_effect.setup_external(_hiz_shader, _hiz_pipeline, _hiz_mip_views, _nearest_clamp_sampler, func(): _hiz_ready = true)
	var we := _find_world_env()
	if we != null and we.compositor != null:
		var list := we.compositor.compositor_effects
		if not list.has(_hiz_effect):
			var next_list := list.duplicate()
			next_list.append(_hiz_effect)
			we.compositor.compositor_effects = next_list


func _detach_hiz_compositor() -> void:
	if _hiz_effect == null:
		return
	_hiz_effect.enabled = false
	var we := _find_world_env()
	if we != null and we.compositor != null:
		var list := we.compositor.compositor_effects
		if list.has(_hiz_effect):
			var next_list := list.duplicate()
			next_list.erase(_hiz_effect)
			we.compositor.compositor_effects = next_list
	_hiz_effect.clear_external()
	_hiz_effect = null


func _find_world_env() -> WorldEnvironment:
	if _scene_root == null:
		return null
	return _scene_root.find_child("WorldEnvironment", true, false) as WorldEnvironment


func _find_environment() -> Environment:
	var we := _find_world_env()
	return we.environment if we != null else null


func _find_ball() -> Node3D:
	if _cached_ball != null and is_instance_valid(_cached_ball):
		return _cached_ball
	if _scene_root != null and _scene_root.is_inside_tree():
		var balls := _scene_root.get_tree().get_nodes_in_group("golf_ball")
		if not balls.is_empty() and balls[0] is Node3D:
			_cached_ball = balls[0] as Node3D
			return _cached_ball
	return null


func _get_ball_state() -> Dictionary:
	if _ball_override_active:
		return {"active": true, "pos": _ball_override_pos, "lie": "rough"}
	var b := _find_ball()
	if b == null or not is_instance_valid(b):
		return {"active": false, "pos": Vector3(0.0, -99999.0, 0.0), "lie": "fairway"}
	if b.get("state") != null and int(b.get("state")) != 0:
		return {"active": false, "pos": b.global_position, "lie": str(b.get("lie_type"))}
	var lie_s := str(b.get("lie_type")).to_lower() if b.get("lie_type") != null else "fairway"
	if lie_s == "sand" or lie_s == "water" or lie_s == "green":
		return {"active": false, "pos": b.global_position, "lie": lie_s}
	return {"active": true, "pos": b.global_position, "lie": lie_s}


func _update_ball_ao_decal() -> void:
	if _ball_ao_decal == null:
		return
	var bs := _get_ball_state()
	if not bool(bs["active"]):
		_ball_ao_decal.visible = false
		return
	var bp: Vector3 = bs["pos"]
	var lie: String = str(bs["lie"])
	var is_rough := (lie == "rough" or lie == "fescue")
	var sz := 0.30 if is_rough else 0.11
	_ball_ao_decal.global_position = Vector3(bp.x, bp.y - BALL_RADIUS_M, bp.z)
	_ball_ao_decal.size = Vector3(sz, 0.25, sz)
	_ball_ao_decal.modulate = Color(1.0, 1.0, 1.0, 0.56 if is_rough else 0.26)
	_ball_ao_decal.visible = true


func _sync_wind_and_sun_uniforms() -> void:
	if _blade_mat == null:
		return
	var sun_dir := Vector3(-0.45, -0.75, -0.45).normalized()
	var sun := _scene_root.find_child("SunLight", true, false) as DirectionalLight3D if _scene_root != null else null
	if sun == null and _scene_root != null:
		sun = _scene_root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	if sun != null:
		sun_dir = (-sun.global_transform.basis.z).normalized()
	_blade_mat.set_shader_parameter("sun_direction", sun_dir)
	var wind := _get_wind_params()
	_blade_mat.set_shader_parameter("wind_direction", wind["dir"])
	_blade_mat.set_shader_parameter("wind_speed", wind["speed"])
	_blade_mat.set_shader_parameter("wind_strength", wind["strength"])
	var bs := _get_ball_state()
	var bp: Vector3 = bs["pos"]
	_blade_mat.set_shader_parameter("ball_pos_rad", Vector4(bp.x, bp.y, bp.z, BALL_RADIUS_M if bool(bs["active"]) else 0.0))
	UltraLightingGlobals.bind_lighting_textures_to_material(_blade_mat)


func _get_wind_params() -> Dictionary:
	var enabled := true
	var spd_mph := 7.0
	var dir_deg := 32.0
	var gs := get_node_or_null("/root/GlobalSettings")
	if gs != null and gs.get("range_settings") != null:
		var rs = gs.range_settings
		if rs.settings.has("wind_enabled"):
			enabled = bool(rs.settings["wind_enabled"].value)
		if rs.settings.has("wind_speed"):
			spd_mph = float(rs.settings["wind_speed"].value)
		if rs.settings.has("wind_direction"):
			dir_deg = float(rs.settings["wind_direction"].value)
	var rad := deg_to_rad(dir_deg)
	var wdir := Vector2(cos(rad), sin(rad))
	if not enabled or spd_mph <= 0.05:
		return {"dir": wdir, "speed": 0.0, "strength": 0.0}
	return {
		"dir": wdir,
		"speed": clampf(0.65 + spd_mph * 0.08, 0.4, 2.8),
		"strength": clampf(0.015 + spd_mph * 0.0045, 0.01, 0.14),
	}


func _resolve_rd_tex(tex: Texture2D, fallback: RID) -> RID:
	if tex != null:
		var rid := RenderingServer.texture_get_rd_texture(tex.get_rid())
		if rid.is_valid():
			return rid
	return fallback


static func _write_mat4(buf: PackedFloat32Array, off: int, proj: Projection) -> void:
	buf[off + 0] = proj.x.x; buf[off + 1] = proj.x.y; buf[off + 2] = proj.x.z; buf[off + 3] = proj.x.w
	buf[off + 4] = proj.y.x; buf[off + 5] = proj.y.y; buf[off + 6] = proj.y.z; buf[off + 7] = proj.y.w
	buf[off + 8] = proj.z.x; buf[off + 9] = proj.z.y; buf[off + 10] = proj.z.z; buf[off + 11] = proj.z.w
	buf[off + 12] = proj.w.x; buf[off + 13] = proj.w.y; buf[off + 14] = proj.w.z; buf[off + 15] = proj.w.w


static func _extract_frustum_planes_from_xform(cam_xform: Transform3D, fov_deg: float, aspect: float, z_near: float, z_far: float) -> Array[Vector4]:
	# Derive inward unit planes straight from the RENDERED interpolated camera transform
	# so frustum culling stays locked bit-for-bit to high-speed ball-follow frames!
	var tan_y := tan(deg_to_rad(fov_deg) * 0.5)
	var tan_x := tan_y * maxf(aspect, 0.01)
	var origin := cam_xform.origin
	var b := cam_xform.basis
	var specs := [
		[Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -z_near)],
		[Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -z_far)],
		[Vector3(1.0, 0.0, -tan_x).normalized(), Vector3.ZERO],
		[Vector3(-1.0, 0.0, -tan_x).normalized(), Vector3.ZERO],
		[Vector3(0.0, 1.0, -tan_y).normalized(), Vector3.ZERO],
		[Vector3(0.0, -1.0, -tan_y).normalized(), Vector3.ZERO],
	]
	var out: Array[Vector4] = []
	for sp in specs:
		var nw := (b * (sp[0] as Vector3)).normalized()
		var pw := origin + b * (sp[1] as Vector3)
		out.append(Vector4(nw.x, nw.y, nw.z, -nw.dot(pw)))
	return out


func _on_frame_pre_draw() -> void:
	if not _init_ok or not _grass_visible or _rd == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null or not is_instance_valid(cam):
		return

	var t0 := Time.get_ticks_usec()
	_frame_counter += 1

	# Match Godot's physics interpolation (common/physics_interpolation=true) so grass
	# never jitters or trails behind a 120+ mph follow-cam during ball flight!
	var cam_xform := cam.get_global_transform_interpolated()
	var cam_pos := cam_xform.origin
	var cam_fwd := (-cam_xform.basis.z).normalized()
	var vp_size := vp.get_visible_rect().size
	var aspect := maxf(vp_size.x, 1.0) / maxf(vp_size.y, 1.0)
	var proj := Projection.create_perspective(cam.fov, aspect, cam.near, cam.far)
	var view_proj := proj * Projection(cam_xform.affine_inverse())

	# Disable Hi-Z during ANY meaningful camera motion (flyovers, overview pans, ball follow-cam)
	# so terrain/grass patches never lag a frame behind and pop in!
	var use_hiz := _hiz_ready and _has_prev_vp and cam_pos.distance_to(_prev_cam_pos) < 0.25 and cam_fwd.dot(_prev_cam_fwd) > 0.998

	var bs := _get_ball_state()
	var ball_active := bool(bs["active"])
	var ball_pos: Vector3 = bs["pos"]
	var lie_s: String = str(bs["lie"])
	var cut_h_est := 0.095 if lie_s == "rough" else (0.35 if lie_s == "fescue" else (0.018 if lie_s == "fringe" else 0.012))

	# Resolve texture RD RIDs
	var t_sdf_a := _resolve_rd_tex(_sdf_a_tex, _fallback_black_tex)
	var t_sdf_b := _resolve_rd_tex(_sdf_b_tex, _fallback_black_tex)
	var t_clip_a := _resolve_rd_tex(_sdf_clip_a_tex, _fallback_black_tex)
	var t_clip_b := _resolve_rd_tex(_sdf_clip_b_tex, _fallback_black_tex)
	var t_mower := _resolve_rd_tex(_mower_tex, _fallback_mid_tex)
	var t_ur := _resolve_rd_tex(_ultra_rough_tex, _fallback_black_tex)
	var t_splat := _resolve_rd_tex(_splat_tex, _fallback_black_tex)
	var t_hiz := _hiz_tex if _hiz_tex.is_valid() else _fallback_black_tex
	var t_excl := _excl_mask_tex if (_has_excl_mask and _excl_mask_tex.is_valid()) else _fallback_black_tex

	# 1. Update local 256x256 R16F Ball-Lie Depression Stamp (only when resting ball moved > 1mm!)
	if ball_active and ball_pos.distance_squared_to(_last_ball_stamp_pos) > 0.000001:
		var sf := PackedFloat32Array()
		sf.resize(16)
		sf[0] = ball_pos.x; sf[1] = ball_pos.y; sf[2] = ball_pos.z; sf[3] = BALL_RADIUS_M
		sf[4] = STAMP_WORLD_SIZE_M; sf[5] = cut_h_est; sf[6] = 1.0; sf[7] = 1.0
		sf[8] = cam_pos.x; sf[9] = cam_pos.y; sf[10] = cam_pos.z; sf[11] = 0.0
		sf[12] = cam_fwd.x; sf[13] = 0.0; sf[14] = cam_fwd.z; sf[15] = 1.15 if cut_h_est > 0.03 else 0.72
		_rd.buffer_update(_stamp_ubo, 0, 64, sf.to_byte_array())

		var su0 := RDUniform.new(); su0.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE; su0.binding = 0; su0.add_id(_depression_tex)
		var su1 := RDUniform.new(); su1.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER; su1.binding = 1; su1.add_id(_stamp_ubo)
		var stamp_us := UniformSetCacheRD.get_cache(_stamp_shader, 0, [su0, su1])
		if stamp_us.is_valid():
			var scl := _rd.compute_list_begin()
			_rd.compute_list_bind_compute_pipeline(scl, _stamp_pipeline)
			_rd.compute_list_bind_uniform_set(scl, stamp_us, 0)
			_rd.compute_list_dispatch(scl, STAMP_SIZE >> 3, STAMP_SIZE >> 3, 1)
			_rd.compute_list_end()
		_last_ball_stamp_pos = ball_pos

	# 2. Reset indirect draw command buffers (indexCount preserved, instanceCount = 0)
	for i in range(3):
		var init_cmd := PackedInt32Array([_lod_index_counts[i], 0, 0, 0, 0])
		_rd.buffer_update(_lod_cmd_bufs[i], 0, 20, init_cmd.to_byte_array())

	var frustum := _extract_frustum_planes_from_xform(cam_xform, cam.fov, aspect, cam.near, cam.far)
	var wind := _get_wind_params()
	var wdir: Vector2 = wind["dir"]

	# Exact INTEGER multiple snapping of each grid's cell spacing!
	# (Previously snapping to 4.0m / 8.0m with non-dividing cell sizes caused EVERY blade to jump
	#  and re-hash whenever the camera crossed a boundary during ball flight or flyovers!)
	var hero_ox := floorf((ball_pos.x - float(HERO_GRID_N) * 0.5 * HERO_CELL_M) / HERO_CELL_M) * HERO_CELL_M
	var hero_oz := floorf((ball_pos.z - float(HERO_GRID_N) * 0.5 * HERO_CELL_M) / HERO_CELL_M) * HERO_CELL_M
	var inner_ox := floorf((cam_pos.x - float(INNER_GRID_N) * 0.5 * INNER_CELL_M) / INNER_CELL_M) * INNER_CELL_M
	var inner_oz := floorf((cam_pos.z - float(INNER_GRID_N) * 0.5 * INNER_CELL_M) / INNER_CELL_M) * INNER_CELL_M
	var lod0_ox := floorf((cam_pos.x - float(LOD0_GRID_N) * 0.5 * LOD0_CELL_M) / LOD0_CELL_M) * LOD0_CELL_M
	var lod0_oz := floorf((cam_pos.z - float(LOD0_GRID_N) * 0.5 * LOD0_CELL_M) / LOD0_CELL_M) * LOD0_CELL_M
	var lod1_ox := floorf((cam_pos.x - float(LOD1_GRID_N) * 0.5 * LOD1_CELL_M) / LOD1_CELL_M) * LOD1_CELL_M
	var lod1_oz := floorf((cam_pos.z - float(LOD1_GRID_N) * 0.5 * LOD1_CELL_M) / LOD1_CELL_M) * LOD1_CELL_M
	var lod2_ox := floorf((cam_pos.x - float(LOD2_GRID_N) * 0.5 * LOD2_CELL_M) / LOD2_CELL_M) * LOD2_CELL_M
	var lod2_oz := floorf((cam_pos.z - float(LOD2_GRID_N) * 0.5 * LOD2_CELL_M) / LOD2_CELL_M) * LOD2_CELL_M

	var passes := [
		{"lod_id": 0, "buf": 0, "ox": hero_ox,  "oz": hero_oz,  "cell": HERO_CELL_M,  "n": HERO_GRID_N,  "min_d": 0.0,  "max_d": 14.0},
		{"lod_id": 1, "buf": 0, "ox": inner_ox, "oz": inner_oz, "cell": INNER_CELL_M, "n": INNER_GRID_N, "min_d": 0.0,  "max_d": 6.5},
		{"lod_id": 2, "buf": 0, "ox": lod0_ox,  "oz": lod0_oz,  "cell": LOD0_CELL_M,  "n": LOD0_GRID_N,  "min_d": 3.8,  "max_d": 26.5},
		{"lod_id": 3, "buf": 1, "ox": lod1_ox,  "oz": lod1_oz,  "cell": LOD1_CELL_M,  "n": LOD1_GRID_N,  "min_d": 0.0,  "max_d": 111.0},
		{"lod_id": 4, "buf": 2, "ox": lod2_ox,  "oz": lod2_oz,  "cell": LOD2_CELL_M,  "n": LOD2_GRID_N,  "min_d": 54.0, "max_d": 326.0},
	]

	# Update all pass UBOs BEFORE opening the compute list (Vulkan/Godot forbids buffer_update inside compute_list!)
	var active_passes: Array[Dictionary] = []
	for p_idx in range(passes.size()):
		var ps: Dictionary = passes[p_idx]
		var lod_id: int = ps["lod_id"]
		var buf_idx: int = ps["buf"]
		if lod_id == 0 and not ball_active:
			continue
		if lod_id <= 2 and _flight_lod0_fade <= 0.02:
			continue
		if lod_id == 3 and _flight_lod1_fade <= 0.02:
			continue

		var f := PackedFloat32Array()
		f.resize(136) # 544 bytes
		_write_mat4(f, 0, view_proj)
		_write_mat4(f, 16, _prev_view_proj)
		for fi in range(6):
			var pl: Vector4 = frustum[fi]
			f[32 + fi * 4 + 0] = pl.x; f[32 + fi * 4 + 1] = pl.y; f[32 + fi * 4 + 2] = pl.z; f[32 + fi * 4 + 3] = pl.w
		f[56] = cam_pos.x; f[57] = cam_pos.y; f[58] = cam_pos.z; f[59] = _time_accum
		f[60] = ball_pos.x; f[61] = ball_pos.y; f[62] = ball_pos.z; f[63] = BALL_RADIUS_M if ball_active else 0.0
		f[64] = _terrain_min_xz.x; f[65] = _terrain_min_xz.y; f[66] = _terrain_size_xz.x; f[67] = _terrain_size_xz.y
		f[68] = _height_bounds.x; f[69] = _height_bounds.y; f[70] = _height_bounds.z; f[71] = _height_bounds.w
		f[72] = _sdf_clip_bounds.x; f[73] = _sdf_clip_bounds.y; f[74] = _sdf_clip_bounds.z; f[75] = _sdf_clip_bounds.w
		f[76] = _mower_bounds.x; f[77] = _mower_bounds.y; f[78] = _mower_bounds.z; f[79] = _mower_bounds.w
		f[80] = ps["ox"]; f[81] = ps["oz"]; f[82] = ps["cell"]; f[83] = float(ps["n"])
		f[84] = float(lod_id); f[85] = ps["min_d"]; f[86] = ps["max_d"]; f[87] = float(_lod_max_counts[buf_idx])
		f[88] = 1.0 if _has_height else 0.0
		f[89] = 1.0 if _has_sdf else 0.0
		f[90] = 1.0 if _has_sdf_clip else 0.0
		f[91] = 1.0 if _has_mower else 0.0
		f[92] = 1.0 if _has_ultra_rough else 0.0
		f[93] = 1.0 if _has_splat else 0.0
		f[94] = 1.0 if use_hiz else 0.0
		f[95] = 1.0 if _fescue_enabled else 0.0
		f[96] = wdir.x; f[97] = wdir.y; f[98] = float(wind["speed"]); f[99] = float(wind["strength"])
		f[100] = STAMP_WORLD_SIZE_M; f[101] = _density_scale; f[102] = _min_y_fallback; f[103] = 1.0 if _has_excl_mask else 0.0
		for di in range(4):
			var dz: Vector4 = _divot_zones[di]
			f[104 + di * 4 + 0] = dz.x; f[104 + di * 4 + 1] = dz.y; f[104 + di * 4 + 2] = dz.z; f[104 + di * 4 + 3] = dz.w
		# Free trailing vec4 slot (f[120..123]) already inside 544-byte UBO!
		f[120] = _flight_lod0_fade
		f[121] = _flight_lod1_fade
		f[122] = 1.0 if _last_is_ball_flying else 0.0
		f[123] = _last_cam_agl
		f[124] = _desert_biome_weight
		f[125] = 0.0
		f[126] = 0.0
		f[127] = 0.0
		_rd.buffer_update(_ubo_rids[p_idx], 0, 544, f.to_byte_array())
		active_passes.append({"p_idx": p_idx, "buf": buf_idx, "n": int(ps["n"])})

	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pop_pipeline)

	for ap in active_passes:
		var p_idx: int = ap["p_idx"]
		var buf_idx: int = ap["buf"]
		var uniforms: Array[RDUniform] = []
		var u0 := RDUniform.new(); u0.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER; u0.binding = 0; u0.add_id(_lod_inst_bufs[buf_idx]); uniforms.append(u0)
		var u1 := RDUniform.new(); u1.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER; u1.binding = 1; u1.add_id(_lod_cmd_bufs[buf_idx]); uniforms.append(u1)
		var u2 := RDUniform.new(); u2.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER; u2.binding = 2; u2.add_id(_ubo_rids[p_idx]); uniforms.append(u2)
		var tex_bindings := [
			[3, _height_tex], [4, t_sdf_a], [5, t_sdf_b], [6, t_clip_a], [7, t_clip_b],
			[8, t_mower], [9, t_ur], [10, t_splat], [11, _depression_tex], [12, t_hiz], [13, t_excl]
		]
		for tb in tex_bindings:
			var ut := RDUniform.new()
			ut.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			ut.binding = int(tb[0])
			ut.add_id(_nearest_clamp_sampler if int(tb[0]) == 12 else _linear_clamp_sampler)
			ut.add_id(tb[1])
			uniforms.append(ut)
		var us := UniformSetCacheRD.get_cache(_pop_shader, 0, uniforms)
		if not us.is_valid():
			continue
		_rd.compute_list_bind_uniform_set(cl, us, 0)
		var groups := (int(ap["n"]) + 7) >> 3
		_rd.compute_list_dispatch(cl, groups, groups, 1)

	# 3. Barrier + clamp instance_count safely <= max_instances on every indirect buffer
	_rd.compute_list_add_barrier(cl)
	_rd.compute_list_bind_compute_pipeline(cl, _clamp_pipeline)
	for i in range(3):
		var uc := RDUniform.new()
		uc.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		uc.binding = 0
		uc.add_id(_lod_cmd_bufs[i])
		var us_c := UniformSetCacheRD.get_cache(_clamp_shader, 0, [uc])
		if not us_c.is_valid():
			continue
		_rd.compute_list_bind_uniform_set(cl, us_c, 0)
		var pc := PackedInt32Array([_lod_max_counts[i], 0, 0, 0])
		_rd.compute_list_set_push_constant(cl, pc.to_byte_array(), 16)
		_rd.compute_list_dispatch(cl, 1, 1, 1)

	_rd.compute_list_end()

	_prev_view_proj = view_proj
	_prev_cam_pos = cam_pos
	_prev_cam_fwd = cam_fwd
	_has_prev_vp = true
	_cpu_dispatch_us = Time.get_ticks_usec() - t0


## Nested CompositorEffect capturing resolved Reverse-Z depth pyramid in POST_OPAQUE
## for next frame's conservative Hi-Z occlusion culling in turf_populate.glsl.
class TurfHiZCompositor extends CompositorEffect:
	var _shader: RID
	var _pipe: RID
	var _mip_views: Array[RID] = []
	var _sampler: RID
	var _on_ready: Callable

	func _init() -> void:
		effect_callback_type = EFFECT_CALLBACK_TYPE_POST_OPAQUE
		access_resolved_depth = true
		access_resolved_color = false
		needs_motion_vectors = false
		enabled = true

	func setup_external(shader: RID, pipe: RID, mip_views: Array[RID], sampler: RID, on_ready: Callable) -> void:
		_shader = shader
		_pipe = pipe
		_mip_views = mip_views
		_sampler = sampler
		_on_ready = on_ready

	func clear_external() -> void:
		_shader = RID()
		_pipe = RID()
		_mip_views.clear()
		_sampler = RID()
		_on_ready = Callable()

	func _render_callback(cb_type: int, p_render_data: RenderData) -> void:
		if cb_type != EFFECT_CALLBACK_TYPE_POST_OPAQUE or not _shader.is_valid() or not _pipe.is_valid() or _mip_views.is_empty():
			return
		var rd := RenderingServer.get_rendering_device()
		if rd == null:
			return
		var rsb := p_render_data.get_render_scene_buffers() as RenderSceneBuffersRD
		if rsb == null:
			return
		var sz := rsb.get_internal_size()
		if sz.x <= 0 or sz.y <= 0:
			return
		var depth_tex := rsb.get_depth_layer(0)
		if not depth_tex.is_valid():
			return

		var cl := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(cl, _pipe)

		var dst_w := HIZ_W
		var dst_h := HIZ_H
		var src_w := sz.x
		var src_h := sz.y
		for m in range(_mip_views.size()):
			if m > 0:
				rd.compute_list_add_barrier(cl)
			var src_rid := depth_tex if m == 0 else _mip_views[m - 1]
			var u0 := RDUniform.new(); u0.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE; u0.binding = 0; u0.add_id(_sampler); u0.add_id(src_rid)
			var u1 := RDUniform.new(); u1.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE; u1.binding = 1; u1.add_id(_mip_views[m])
			var us := UniformSetCacheRD.get_cache(_shader, 0, [u0, u1])
			if not us.is_valid():
				break
			rd.compute_list_bind_uniform_set(cl, us, 0)
			var push := PackedByteArray()
			push.resize(32)
			push.encode_float(0, float(dst_w))
			push.encode_float(4, float(dst_h))
			push.encode_float(8, float(src_w))
			push.encode_float(12, float(src_h))
			push.encode_s32(16, 1 if m == 0 else 0)
			rd.compute_list_set_push_constant(cl, push, 32)
			rd.compute_list_dispatch(cl, (dst_w + 7) >> 3, (dst_h + 7) >> 3, 1)
			src_w = dst_w
			src_h = dst_h
			dst_w = maxi(dst_w >> 1, 1)
			dst_h = maxi(dst_h >> 1, 1)

		rd.compute_list_end()
		if _on_ready.is_valid():
			_on_ready.call()
