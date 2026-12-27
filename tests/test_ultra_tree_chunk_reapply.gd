extends SceneTree

## Targeted unit tests for Ultra tree chunk re-apply & CourseManager double-apply freeze fix:
##   - upgrade_tree_chunk_mesh_in_place() must never overwrite Phase 3 Ultra tree meshes
##   - upgrade_tree_chunk_mesh_in_place() must skip chunks whose orig_std_tree_mesh is already _v4_photo
##   - upgrade_tree_chunk_mesh_in_place() marks chunks upgraded so repeat calls are O(1) no-ops

const ProceduralTreeGenerator = preload("res://HighFidelity/Foliage/procedural_tree_generator.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _make_tree_chunk(mesh_name: String) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "TreeChunk_0"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var mesh := ArrayMesh.new()
	mesh.resource_name = mesh_name
	mm.mesh = mesh
	mm.instance_count = 1
	mmi.multimesh = mm
	return mmi


func _run() -> void:
	print("=======================================================")
	print("  RUNNING ULTRA TREE CHUNK RE-APPLY REGRESSION TESTS   ")
	print("=======================================================")

	# 1. Phase 3 Ultra mesh (e.g. saguaro cactus glTF) must NOT be replaced by legacy Shapespark tree
	var mmi_p3 := _make_tree_chunk("saguaro_cactus_v0_lod0")
	var p3_mesh := mmi_p3.multimesh.mesh
	mmi_p3.set_meta("phase3_ultra_mesh", p3_mesh)
	var changed_p3 := ProceduralTreeGenerator.upgrade_tree_chunk_mesh_in_place(mmi_p3, 0)
	_check(not changed_p3, "upgrade_tree_chunk_mesh_in_place must return false for Phase 3 Ultra chunks")
	_check(mmi_p3.multimesh.mesh == p3_mesh, "Phase 3 Ultra mesh must remain untouched")
	mmi_p3.free()

	# 2. Chunk whose active mesh is Cosmo Ultra but orig_std_tree_mesh is already _v4_photo must NOT be re-upgraded
	var mmi_cosmo := _make_tree_chunk("cosmo_ultra_oak")
	var orig_v4 := ArrayMesh.new()
	orig_v4.resource_name = "tree-02-4_v4_photo"
	var active_cosmo := mmi_cosmo.multimesh.mesh
	mmi_cosmo.set_meta("orig_std_tree_mesh", orig_v4)
	var changed_cosmo := ProceduralTreeGenerator.upgrade_tree_chunk_mesh_in_place(mmi_cosmo, 1)
	_check(not changed_cosmo, "upgrade_tree_chunk_mesh_in_place must skip when orig_std_tree_mesh ends with _v4_photo")
	_check(mmi_cosmo.multimesh.mesh == active_cosmo, "Active Cosmo mesh must not be overwritten")
	_check(bool(mmi_cosmo.get_meta("tree_chunk_v4_upgraded", false)), "tree_chunk_v4_upgraded meta should be cached")
	mmi_cosmo.free()

	# 3. Direct _v4_photo mesh sets tree_chunk_v4_upgraded and skips
	var mmi_v4 := _make_tree_chunk("tree-01-2_v4_photo")
	var changed_v4 := ProceduralTreeGenerator.upgrade_tree_chunk_mesh_in_place(mmi_v4, 2)
	_check(not changed_v4, "Direct _v4_photo chunk must return false")
	_check(bool(mmi_v4.get_meta("tree_chunk_v4_upgraded", false)), "Direct _v4_photo chunk must cache tree_chunk_v4_upgraded")
	mmi_v4.free()

	# 4. Legacy non-v4 chunk upgrades once and caches tree_chunk_v4_upgraded so 2nd call is an instant no-op
	var mmi_legacy := _make_tree_chunk("legacy_box_tree")
	var changed_first := ProceduralTreeGenerator.upgrade_tree_chunk_mesh_in_place(mmi_legacy, 3)
	_check(changed_first, "Legacy chunk should upgrade on first call")
	_check(bool(mmi_legacy.get_meta("tree_chunk_v4_upgraded", false)), "Legacy chunk must set tree_chunk_v4_upgraded after upgrade")
	var upgraded_mesh := mmi_legacy.multimesh.mesh
	var changed_second := ProceduralTreeGenerator.upgrade_tree_chunk_mesh_in_place(mmi_legacy, 3)
	_check(not changed_second, "Second call on upgraded legacy chunk must be a no-op")
	_check(mmi_legacy.multimesh.mesh == upgraded_mesh, "Upgraded legacy mesh must not be replaced on second call")
	mmi_legacy.free()

	if _failures.is_empty():
		print("ALL TESTS PASSED! (4/4)")
		quit(0)
	else:
		printerr("FAILED %d test(s): %s" % [_failures.size(), str(_failures)])
		quit(1)
