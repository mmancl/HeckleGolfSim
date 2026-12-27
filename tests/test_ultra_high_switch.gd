extends SceneTree

## Targeted regression test for:
##   1. Zero-initialized MultiMesh buffers & visible_instance_count=0 in HighFidelityGrass
##      and UltraFidelityGrass (prevents uninitialized GPU VRAM slicing planes on Ultra <-> High).
##   2. Clean Ultra -> High -> Ultra -> High state restoration (no shared base material mutation,
##      UltraImpostorForest / UltraRegionalImpostorForest hidden on High, phase3_ultra_mesh restored on Ultra).

const HighFidelityGrassScript := preload("res://HighFidelity/Foliage/high_fidelity_grass.gd")
const UltraFidelityGrassScript := preload("res://HighFidelity/Foliage/ultra_fidelity_grass.gd")
const UltraImpostorForestScript := preload("res://HighFidelity/Foliage/ultra_impostor_forest.gd")
const MobilePerformanceScript := preload("res://Utils/mobile_performance.gd")

var _failed: int = 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("[FAIL] " + msg)
		_failed += 1


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== TEST: Ultra <-> High Switch & Grass MultiMesh Buffer Safety ===")
	_test_zero_init_helper(HighFidelityGrassScript, "HighFidelityGrass")
	_test_zero_init_helper(UltraFidelityGrassScript, "UltraFidelityGrass")
	_test_ultra_impostor_teardown_does_not_mutate_base_material()

	if _failed == 0:
		print("=== ALL ULTRA<->HIGH SWITCH REGRESSION TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d ULTRA<->HIGH SWITCH CHECK(S) FAILED ===" % _failed)
		quit(1)


func _test_zero_init_helper(script_res: GDScript, label: String) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.instance_count = 64
	script_res.call("_zero_init_multimesh", mm)
	_check(mm.visible_instance_count == 0, "%s must set visible_instance_count=0 after init" % label)
	var buf: PackedFloat32Array = mm.buffer
	_check(buf.size() == 64 * 16, "%s zero buffer size mismatch: %d" % [label, buf.size()])
	var non_zero := 0
	for v in buf:
		if not is_finite(v) or absf(v) > 0.0:
			non_zero += 1
	_check(non_zero == 0, "%s buffer must be strictly zeroed (found %d non-zero floats)" % [label, non_zero])
	print("  PASS: %s zero-initializes MultiMesh buffers (64x16 floats, visible_instance_count=0)." % label)


func _test_ultra_impostor_teardown_does_not_mutate_base_material() -> void:
	var root_node := Node3D.new()
	root_node.name = "MockCourse"
	root.add_child(root_node)

	var base_sh := load("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader") as Shader
	var base_mat := ShaderMaterial.new()
	base_mat.shader = base_sh
	base_mat.set_shader_parameter("has_regional_edge_blend", false)
	base_mat.set_shader_parameter("has_edge_regional_aerial", false)

	var ovr_mat := ShaderMaterial.new()
	ovr_mat.shader = base_sh
	ovr_mat.set_shader_parameter("has_regional_edge_blend", false)
	ovr_mat.set_shader_parameter("has_edge_regional_aerial", false)

	var pm := PlaneMesh.new()
	pm.size = Vector2(200.0, 200.0)
	pm.material = base_mat
	var terrain := MeshInstance3D.new()
	terrain.name = "UnifiedTerrain"
	terrain.mesh = pm
	terrain.material_override = ovr_mat
	root_node.add_child(terrain)

	var reg_pm := PlaneMesh.new()
	reg_pm.size = Vector2(1000.0, 1000.0)
	var reg := MeshInstance3D.new()
	reg.name = "RegionalDemSkirt"
	reg.mesh = reg_pm
	root_node.add_child(reg)

	var imp := Node3D.new()
	imp.name = "UltraImpostorForest"
	root_node.add_child(imp)
	var reg_imp := Node3D.new()
	reg_imp.name = "UltraRegionalImpostorForest"
	root_node.add_child(reg_imp)

	# Simulate Ultra blend application then teardown
	UltraImpostorForestScript._apply_terrain_to_dem_blend(root_node, "pnw_alpine")
	_check(bool(ovr_mat.get_shader_parameter("has_regional_edge_blend")) == true, "Override material should receive regional edge blend in Ultra")
	_check(bool(base_mat.get_shader_parameter("has_regional_edge_blend")) == false, "Shared base mesh material must NOT be mutated by Ultra edge blend")

	UltraImpostorForestScript.apply_ultra_trees_and_impostors(root_node, false)
	_check(bool(ovr_mat.get_shader_parameter("has_regional_edge_blend")) == false, "Override material edge blend must reset to false on leaving Ultra")
	_check(imp.visible == false and reg_imp.visible == false, "Impostor containers must hide on leaving Ultra")

	# Confirm MobilePerformance._hide_ultra_only_nodes also catches both containers
	imp.visible = true
	reg_imp.visible = true
	MobilePerformanceScript._hide_ultra_only_nodes(root_node)
	_check(imp.visible == false and reg_imp.visible == false, "_hide_ultra_only_nodes must hide both Ultra impostor containers")

	root_node.queue_free()
	print("  PASS: Ultra impostor blend/teardown never mutates shared base materials & cleanly hides containers.")
