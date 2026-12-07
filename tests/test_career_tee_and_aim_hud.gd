extends SceneTree

## Regression test for:
## 1. Career round startup calling MultiplayerManager.start_hole() so players spawn at Hole 1 tee box (not Vector3.ZERO).
## 2. Top distance bar keeping legacy AimDistanceLabel hidden when AimMetricsRow is active (including after toggling aerial view).

var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	print("\n=== Running Test: Career Tee Spawn & Aim HUD Overlap Fix ===")
	_test_career_setup_initializes_hole_1_tee_position()
	_test_career_match_controller_calls_start_hole()
	_test_aim_distance_label_stays_hidden_with_metrics_row()
	print("=== ALL CAREER TEE & AIM HUD TESTS PASSED! ===")
	quit(0)
	return true


func _test_career_setup_initializes_hole_1_tee_position() -> void:
	var mp = root.get_node_or_null("MultiplayerManager")
	assert(mp != null, "MultiplayerManager autoload must exist")

	var mock_cfg := {
		"Title": "Career Test Club",
		"Hole Info": {
			"Hole 1": {
				"Name": "Hole 1",
				"Par": 5,
				"Distance": 507,
				"Hole Location": [420.0, -310.0],
				"Tee Boxes": {
					"Blue": [125.0, -640.0],
					"White": [135.0, -610.0],
				}
			}
		}
	}
	var configs := [
		{"name": "CareerTestHuman", "tee": "Blue", "is_computer": false, "is_remote": true, "is_career_human": true},
		{"name": "H. Morita", "tee": "Blue", "is_computer": true, "is_career_partner": true},
	]
	mp.setup_game(configs, mock_cfg, "", "", "Full 18", "Standard", {}, "Classic")
	mp.start_hole()

	assert(mp.players.size() == 2, "Expected 2 players in career group")
	for p in mp.players:
		var pos: Vector3 = p.get("position", Vector3.ZERO)
		assert(not (is_zero_approx(pos.x) and is_zero_approx(pos.z)), "Player %s must not spawn at origin (0,0)" % str(p.get("name", "")))
		assert(absf(pos.x - 125.0) < 0.01 and absf(pos.z - (-640.0)) < 0.01, "Player %s should spawn at Hole 1 Blue tee (125, -640), got %s" % [str(p.get("name", "")), str(pos)])
	print("  [PASS] MultiplayerManager.start_hole() positions career players on Hole 1 tee box")


func _test_career_match_controller_calls_start_hole() -> void:
	var src_file := FileAccess.open("res://Utils/Career/career_match_controller.gd", FileAccess.READ)
	assert(src_file != null, "Must be able to read career_match_controller.gd")
	var src := src_file.get_as_text()
	src_file.close()

	var setup_idx := src.find("mm.setup_game(")
	assert(setup_idx != -1, "career_match_controller.gd must call mm.setup_game")
	var start_idx := src.find("mm.start_hole()", setup_idx)
	var checkpoint_idx := src.find("save_mid_round_checkpoint(", setup_idx)
	assert(start_idx != -1, "career_match_controller.gd must call mm.start_hole() after mm.setup_game()")
	assert(checkpoint_idx == -1 or start_idx < checkpoint_idx, "mm.start_hole() must run before save_mid_round_checkpoint()")
	print("  [PASS] career_match_controller.gd calls mm.start_hole() before checkpoint save")


func _test_aim_distance_label_stays_hidden_with_metrics_row() -> void:
	var range_script = load("res://Courses/Range/range.gd")
	assert(range_script != null, "Failed to load range.gd")
	var r = range_script.new()
	var canvas := CanvasLayer.new()
	canvas.name = "MapCanvas"
	r.add_child(canvas)

	var badge := Panel.new()
	badge.name = "AimDistanceBadge"
	canvas.add_child(badge)

	var metrics_row := HBoxContainer.new()
	metrics_row.name = "AimMetricsRow"
	badge.add_child(metrics_row)
	r._aim_metrics_row = metrics_row

	var aim_lbl := RichTextLabel.new()
	aim_lbl.name = "AimDistanceLabel"
	aim_lbl.bbcode_enabled = true
	aim_lbl.visible = true # Simulate stale visible=true
	canvas.add_child(aim_lbl)

	root.add_child(r)

	# 1. Updating aim label text must keep legacy AimDistanceLabel hidden when AimMetricsRow is active
	r.current_aim_distance_yards = 221.0
	r.current_aim_elevation_diff_m = 26.2
	r._update_aim_distance_label_text()
	assert(aim_lbl.visible == false, "AimDistanceLabel must remain hidden when _aim_metrics_row is active")

	# 2. Toggling aerial view via map button must NOT unhide AimDistanceLabel when AimMetricsRow is active
	r._on_map_button_pressed()
	assert(aim_lbl.visible == false, "AimDistanceLabel must stay hidden after _on_map_button_pressed() on")
	r._on_map_button_pressed()
	assert(aim_lbl.visible == false, "AimDistanceLabel must stay hidden after _on_map_button_pressed() off")

	r.free()
	print("  [PASS] AimDistanceLabel remains hidden when AimMetricsRow renders (including after aerial view toggle)")
