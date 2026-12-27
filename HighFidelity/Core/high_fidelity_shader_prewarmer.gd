extends Node
class_name HighFidelityShaderPrewarmer

## Phase 7: Zero-Stutter PSO & Shader Pre-Warmer
## Renders a 64x64 isolated offscreen pass over 2 frames on course/range load and hole
## transitions covering ball, BallTrail ribbon, GPU turf blades, foliage/impostors, water,
## terrain, and DivotAndTurfFX particle systems so first tee shots, bunker blasts, and
## water splashes compile zero pipelines during live swings.

const NODE_NAME := "HighFidelityShaderPrewarmer"
const SELF_PATH := "res://HighFidelity/Core/high_fidelity_shader_prewarmer.gd"
const KEY_SHADER_PATHS := [
	"res://HighFidelity/Foliage/shaders/turf_gpu_blades.gdshader",
	"res://Courses/Environments/shaders/foliage_ultra.gdshader",
	"res://Courses/Environments/shaders/trunk_ultra.gdshader",
	"res://Courses/Environments/shaders/water_ultra.gdshader",
	"res://Courses/Environments/shaders/terrain_stipple.gdshader",
	"res://addons/cosmo_tree_gen/shaders/impostor_octahedral.gdshader",
]

var _course_root: Node = null
var _vp: SubViewport = null
var _cam: Camera3D = null
var _mesh_holder: Node3D = null
var _warm_queue: Array[Material] = []
var _warmed_count: int = 0
var _frames_left: int = 0
var _completed: bool = false


static func is_scene_warmed(scene_root: Node) -> bool:
	return scene_root != null and is_instance_valid(scene_root) and bool(scene_root.get_meta("_phase7_shaders_warmed", false))


static func warm_up_scene_async(scene_root: Node, force: bool = false) -> Node:
	if scene_root == null or not is_instance_valid(scene_root):
		return null
	if (not force) and is_scene_warmed(scene_root):
		return scene_root.get_node_or_null(NODE_NAME)
	var existing := scene_root.get_node_or_null(NODE_NAME)
	if existing != null and is_instance_valid(existing):
		if existing.has_method("restart"):
			existing.call("restart")
		return existing
	var self_script := load(SELF_PATH) as GDScript
	if self_script == null:
		return null
	var prewarmer: Node = self_script.new()
	prewarmer.name = NODE_NAME
	scene_root.add_child(prewarmer)
	prewarmer.call("start", scene_root)
	return prewarmer


func start(scene_root: Node) -> void:
	_course_root = scene_root
	_completed = false
	_warmed_count = 0
	_warm_queue.clear()

	# 1. Trigger DivotAndTurfFX offscreen 2-frame particle compile if present
	if _course_root != null and is_instance_valid(_course_root):
		var hfb := _course_root.get_node_or_null("HighFidelityBuilder")
		if hfb != null and hfb.get("divot_fx_node") != null:
			var dfx: Node = hfb.get("divot_fx_node")
			if is_instance_valid(dfx) and dfx.has_method("_prewarm_fx") and not bool(dfx.get("_prewarmed")):
				dfx.call("_prewarm_fx")

	# Headless dummy renderer has no GPU PSO to precompile; mark logically complete cleanly.
	if RenderingServer.get_rendering_device() == null:
		_collect_materials(_course_root)
		_warmed_count = _warm_queue.size()
		_finish_warmup()
		return

	_collect_materials(_course_root)
	_build_offscreen_viewport()
	_frames_left = 3
	set_process(true)


func restart() -> void:
	if _course_root != null and is_instance_valid(_course_root):
		start(_course_root)


func is_completed() -> bool:
	return _completed


func get_warmed_material_count() -> int:
	return _warmed_count


func _collect_materials(scene_root: Node) -> void:
	var seen_ids: Dictionary = {}
	var _add_mat: Callable = func(m: Material) -> void:
		if m == null:
			return
		var mid := m.get_instance_id()
		if not seen_ids.has(mid) and _warm_queue.size() < 28:
			seen_ids[mid] = true
			_warm_queue.append(m)

	# Include BallTrail exact ribbon shader/material
	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.vertex_color_use_as_albedo = true
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	trail_mat.disable_receive_shadows = true
	_add_mat.call(trail_mat)

	# Collect active scene materials (ball, terrain, water, turf, trees, impostors)
	if scene_root != null and is_instance_valid(scene_root):
		var stack: Array[Node] = [scene_root]
		while not stack.is_empty() and _warm_queue.size() < 24:
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D:
				var mi := cur as MeshInstance3D
				if mi.material_override != null:
					_add_mat.call(mi.material_override)
				if mi.mesh != null:
					for s in range(mini(mi.mesh.get_surface_count(), 2)):
						_add_mat.call(mi.mesh.surface_get_material(s))
			elif cur is MultiMeshInstance3D:
				var mmi := cur as MultiMeshInstance3D
				if mmi.material_override != null:
					_add_mat.call(mmi.material_override)
				elif mmi.multimesh != null and mmi.multimesh.mesh != null and mmi.multimesh.mesh.get_surface_count() > 0:
					_add_mat.call(mmi.multimesh.mesh.surface_get_material(0))
			for ch in cur.get_children():
				stack.append(ch)

	# Ensure core Ultra shaders are represented even if spawned lazily
	for spath in KEY_SHADER_PATHS:
		if ResourceLoader.exists(spath) and _warm_queue.size() < 28:
			var sh := load(spath) as Shader
			if sh != null:
				var sm := ShaderMaterial.new()
				sm.shader = sh
				_add_mat.call(sm)


func _build_offscreen_viewport() -> void:
	_cleanup_viewport()
	_vp = SubViewport.new()
	_vp.name = "WarmupViewport"
	_vp.own_world_3d = true
	_vp.world_3d = World3D.new()
	_vp.size = Vector2i(64, 64)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_vp.gui_disable_input = true
	_vp.audio_listener_enable_2d = false
	_vp.audio_listener_enable_3d = false
	add_child(_vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.3, 0.4)
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	_vp.add_child(sun)

	_cam = Camera3D.new()
	_cam.position = Vector3(0.0, 0.0, 6.0)
	_cam.current = true
	_vp.add_child(_cam)

	_mesh_holder = Node3D.new()
	_vp.add_child(_mesh_holder)

	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.8)
	var sphere := SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	for i in range(_warm_queue.size()):
		var mi := MeshInstance3D.new()
		mi.mesh = sphere if i == 0 else quad
		mi.material_override = _warm_queue[i]
		mi.position = Vector3((float(i % 5) - 2.0) * 0.5, (float(i / 5) - 2.0) * 0.5, 0.0)
		_mesh_holder.add_child(mi)
	_warmed_count = _warm_queue.size()


func _process(_delta: float) -> void:
	if _completed:
		set_process(false)
		return
	if _vp != null and is_instance_valid(_vp):
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_frames_left -= 1
	if _frames_left <= 0:
		_finish_warmup()


func _finish_warmup() -> void:
	_completed = true
	set_process(false)
	if _course_root != null and is_instance_valid(_course_root):
		_course_root.set_meta("_phase7_shaders_warmed", true)
	_warm_queue.clear()
	_cleanup_viewport()


func _cleanup_viewport() -> void:
	if _mesh_holder != null and is_instance_valid(_mesh_holder):
		_mesh_holder.queue_free()
		_mesh_holder = null
	if _vp != null and is_instance_valid(_vp):
		_vp.queue_free()
		_vp = null
	_cam = null


func teardown() -> void:
	set_process(false)
	_warm_queue.clear()
	_cleanup_viewport()


func _exit_tree() -> void:
	teardown()
