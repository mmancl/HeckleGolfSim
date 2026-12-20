extends Node

func _ready() -> void:
	print("[GenWinneconne] Starting generation of Lake Breeze Golf Club (Winneconne, WI)...")
	var dlg_scene: PackedScene = load("res://Courses/OsmDownloadDialog/osm_download_dialog.tscn")
	var dlg = dlg_scene.instantiate()
	add_child(dlg)
	await get_tree().create_timer(1.5).timeout

	var loader = dlg._loader
	if loader == null:
		printerr("[GenWinneconne] _loader is null!")
		get_tree().quit(1)
		return

	if dlg.ultra_fescue_wildflowers_check != null:
		dlg.ultra_fescue_wildflowers_check.button_pressed = false
	if dlg.ultra_mountain_scenery_check != null:
		dlg.ultra_mountain_scenery_check.button_pressed = false
	dlg._apply_course_generation_settings_to_loader()
	print("[GenWinneconne] Calling DownloadAndGenerateCourse for Lake Breeze Golf Club (Winneconne)...")
	loader.call("DownloadAndGenerateCourse", 44.122218, -88.657992, "Lake Breeze Golf Club", true, "Winneconne")
	var ok = await loader.CourseGenerated
	print("[GenWinneconne] CourseGenerated result = ", ok)
	if loader.has_method("GetGenerationMessage"):
		print("[GenWinneconne] Message = ", loader.GetGenerationMessage())
	await get_tree().create_timer(0.5).timeout
	get_tree().quit(0 if ok else 1)
