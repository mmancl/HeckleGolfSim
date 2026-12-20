extends Node

class PersistentRunner extends Node:
	var _sim_time: float = 0.0
	var _meta_path: String = "res://output/promo_walkthrough_assets/winneconne_meta.json"

	func _process(delta: float) -> void:
		_sim_time += delta

	func start_run() -> void:
		var wd := get_tree().create_timer(120.0)
		wd.timeout.connect(func():
			printerr("[WinneconneRec] Safety timeout reached, quitting.")
			get_tree().quit(0)
		)

		var scene_path := "user://courses/Lake_Breeze_Golf_Club/course.scn"
		var config_path := "user://courses/Lake_Breeze_Golf_Club/course.json"

		var f := FileAccess.open(config_path, FileAccess.READ)
		if f == null:
			printerr("[WinneconneRec] Could not open ", config_path)
			get_tree().quit(1)
			return
		var json := JSON.new()
		if json.parse(f.get_as_text()) != OK:
			printerr("[WinneconneRec] Failed to parse course.json")
			get_tree().quit(1)
			return
		var config_dict: Dictionary = json.data

		var mp_mgr = get_node_or_null("/root/MultiplayerManager")
		if mp_mgr != null:
			mp_mgr.setup_game([{"name": "mike", "tee": "White"}], config_dict, scene_path, config_path, "Full 18")
			mp_mgr.practice_mode_active = false
			mp_mgr.start_hole()

		if GlobalSettings != null:
			GlobalSettings.start_round_wind(true)

		print("[WinneconneRec] Loading Lake Breeze Golf Club (Winneconne, WI) Hole 1...")
		await SceneManager.load_course(scene_path, config_path)

		# Cancel any automatic hole flyover so camera is right behind the ball on Hole 1 tee box
		await get_tree().create_timer(0.8).timeout
		_press_button_containing(get_tree().root, "Cancel Flyover")
		await get_tree().create_timer(0.9).timeout
		var tee_ready_time := _sim_time
		print("[WinneconneRec] Hole 1 Tee Ready at sim_time=", tee_ready_time)

		# Show Hole 1 tee box for 1.3s before swing
		await get_tree().create_timer(1.3).timeout
		var shot_time := _sim_time

		var shot := {
			"Speed": 156.0,
			"VLA": 12.2,
			"HLA": 0.0,
			"BackSpin": 2400.0,
			"SideSpin": 0.0,
			"TotalSpin": 2400.0,
			"SpinAxis": 0.0,
			"ShotType": "drive"
		}
		print("[WinneconneRec] Firing Driver tee shot on Winneconne Hole 1 at sim_time=", shot_time)
		var lm = get_node_or_null("/root/LaunchMonitorManager")
		if lm != null and lm.has_signal("hit_ball"):
			lm.hit_ball.emit(shot)

		# Record full flight, tracer arc, bounce, roll, and landing HUD (~10.0 seconds)
		await get_tree().create_timer(10.0).timeout
		var end_time := _sim_time

		var meta := {
			"tee_ready_sec": tee_ready_time,
			"shot_sec": shot_time,
			"end_sec": end_time,
		}
		var mf := FileAccess.open(ProjectSettings.globalize_path(_meta_path), FileAccess.WRITE)
		if mf != null:
			mf.store_string(JSON.stringify(meta, "  "))
			mf.close()

		print("[WinneconneRec] Recording complete! Meta: ", meta)
		get_tree().quit(0)

	func _press_button_containing(node: Node, needle: String) -> bool:
		if node is BaseButton and node.is_visible_in_tree():
			if "text" in node and str(node.text).to_lower().contains(needle.to_lower()):
				print("[WinneconneRec] Pressing button: ", node.text)
				node.pressed.emit()
				return true
		for c in node.get_children():
			if _press_button_containing(c, needle):
				return true
		return false

func _ready() -> void:
	var runner := PersistentRunner.new()
	runner.name = "WinneconnePersistentRunner"
	get_tree().root.call_deferred("add_child", runner)
	runner.call_deferred("start_run")
