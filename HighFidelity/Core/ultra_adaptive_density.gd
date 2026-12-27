extends Node
class_name UltraAdaptiveDensity

## Phase 7: Optional Adaptive Density Governor
## Monitors rolling GPU/frame render times when enabled and gracefully trims secondary
## foliage density, planar reflection update frequency, and foliage LOD range bias to
## keep steady-state frame times locked <= 16.6 ms (60+ FPS) with hysteresis to avoid
## visual pumping.

const NODE_NAME := "UltraAdaptiveDensity"
const TARGET_BUDGET_MS := 16.6
const RECOVERY_THRESHOLD_MS := 13.8
const EVAL_INTERVAL_SEC := 0.50
const MAX_LEVEL := 3
const MIN_COOLDOWN_SEC := 1.25

const LEVEL_TURF_CAPS := [1.0, 0.72, 0.45, 0.25]
const LEVEL_REFL_CADENCE := [1, 2, 3, 4]
const LEVEL_LOD_SCALES := [1.0, 0.85, 0.72, 0.60]

var _enabled: bool = false
var _level: int = 0
var _ema_ms: float = 12.0
var _eval_timer: float = 0.0
var _cooldown_timer: float = 0.0
var _builder: Node = null
var _base_turf_scale: float = 1.0


func setup(builder_node: Node, enabled: bool, base_turf_scale: float = 1.0) -> void:
	_builder = builder_node
	_base_turf_scale = clampf(base_turf_scale, 0.0, 1.0)
	set_enabled(enabled)


func set_base_turf_scale(scale_val: float) -> void:
	_base_turf_scale = clampf(scale_val, 0.0, 1.0)
	_apply_current_level()


func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	set_process(enabled)
	if enabled:
		var vp := get_viewport()
		if vp != null:
			RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	else:
		_level = 0
		_eval_timer = 0.0
		_cooldown_timer = 0.0
		_apply_current_level()


func is_adaptive_enabled() -> bool:
	return _enabled


func get_current_level() -> int:
	return _level


func get_ema_ms() -> float:
	return _ema_ms


func get_effective_turf_scale() -> float:
	if not _enabled:
		return _base_turf_scale
	return minf(_base_turf_scale, float(LEVEL_TURF_CAPS[clampi(_level, 0, MAX_LEVEL)]))


func get_effective_planar_cadence_multiplier() -> int:
	if not _enabled:
		return 1
	return int(LEVEL_REFL_CADENCE[clampi(_level, 0, MAX_LEVEL)])


func get_effective_foliage_lod_scale() -> float:
	if not _enabled:
		return 1.0
	return float(LEVEL_LOD_SCALES[clampi(_level, 0, MAX_LEVEL)])


func _process(delta: float) -> void:
	if not _enabled:
		return
	var dt := minf(delta, 0.12)
	var wall_ms := dt * 1000.0
	var sample_ms := wall_ms
	var vp := get_viewport()
	if vp != null:
		var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
		if gpu_ms > 0.5 and gpu_ms < 250.0:
			sample_ms = maxf(wall_ms, gpu_ms)
	_ema_ms = lerpf(_ema_ms, sample_ms, 0.15)
	_cooldown_timer = maxf(0.0, _cooldown_timer - dt)
	_eval_timer += dt
	if _eval_timer >= EVAL_INTERVAL_SEC:
		_eval_timer = 0.0
		_evaluate_and_adjust()


## Deterministic evaluation entry point (also exercised directly in unit tests).
func evaluate_sample(sample_ms: float) -> int:
	_ema_ms = lerpf(_ema_ms, clampf(sample_ms, 1.0, 200.0), 0.35)
	_cooldown_timer = 0.0
	_evaluate_and_adjust()
	return _level


func _evaluate_and_adjust() -> void:
	if not _enabled or _cooldown_timer > 0.0:
		return
	var new_level := _level
	if _ema_ms > TARGET_BUDGET_MS and _level < MAX_LEVEL:
		new_level = _level + 1
	elif _ema_ms < RECOVERY_THRESHOLD_MS and _level > 0:
		new_level = _level - 1
	if new_level != _level:
		_level = new_level
		_cooldown_timer = MIN_COOLDOWN_SEC
		_apply_current_level()


func _apply_current_level() -> void:
	if _builder == null or not is_instance_valid(_builder):
		return
	var turf_node = _builder.get("grass_node")
	if turf_node != null and is_instance_valid(turf_node) and turf_node.has_method("set_density_scale"):
		turf_node.call("set_density_scale", get_effective_turf_scale())
	var pw_node = _builder.get("planar_water_node")
	if pw_node != null and is_instance_valid(pw_node) and pw_node.has_method("set_cadence_multiplier"):
		pw_node.call("set_cadence_multiplier", get_effective_planar_cadence_multiplier())
	var course_root: Node = _builder.get_parent()
	if course_root != null and is_instance_valid(course_root):
		_apply_foliage_lod_scale(course_root, get_effective_foliage_lod_scale())


static func _apply_foliage_lod_scale(course_root: Node, lod_scale: float) -> void:
	for container_name in ["MultiMeshFoliageContainer", "UltraImpostorForest"]:
		var cont := course_root.get_node_or_null(container_name)
		if cont == null:
			continue
		for child in cont.get_children():
			if not (child is MultiMeshInstance3D):
				continue
			var mmi := child as MultiMeshInstance3D
			if not mmi.has_meta("phase7_orig_vis_end"):
				mmi.set_meta("phase7_orig_vis_end", mmi.visibility_range_end)
			var orig_end := float(mmi.get_meta("phase7_orig_vis_end", mmi.visibility_range_end))
			if orig_end > 1.0 and orig_end < 5000.0:
				mmi.visibility_range_end = orig_end * lod_scale
