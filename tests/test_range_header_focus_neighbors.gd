extends SceneTree

var _tested := false
var _failed := false

func _initialize() -> void:
	print("=== Running Range Header Focus Neighbors Test ===")
	process_frame.connect(_on_frame)

func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_tests()

func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		print("FAIL: " + msg)
		_failed = true

func _run_tests() -> void:
	var range_parent := Node.new()
	range_parent.name = "Range"
	root.add_child(range_parent)

	var range_ui_scene = load("res://UI/range_ui.tscn")
	_check(range_ui_scene != null, "range_ui.tscn must be loadable")
	if _failed:
		quit(1)
		return

	var r_ui = range_ui_scene.instantiate()
	range_parent.add_child(r_ui)
	await process_frame
	await process_frame

	r_ui.call("_update_hud_focus_neighbors")

	var profile_opt := r_ui.get("_profile_option") as Control
	var header_bar := r_ui.get("_range_header_bar") as Control
	var hide_helpers_btn := r_ui.get("_hide_helpers_btn") as Control
	_check(profile_opt != null, "_profile_option must exist")
	_check(header_bar != null, "_range_header_bar must exist")
	_check(hide_helpers_btn != null, "_hide_helpers_btn must exist")
	if _failed:
		quit(1)
		return

	var reset_btn := header_bar.find_child("ResetTargetQuickBtn", true, false) as Button
	var cust_btn := header_bar.find_child("CustomizeStatsQuickBtn", true, false) as Button
	var clear_btn := header_bar.find_child("ClearShotsQuickBtn", true, false) as Button
	var analysis_btn := header_bar.find_child("ShotAnalysisQuickBtn", true, false) as Button

	var quick_btns: Array[Button] = [reset_btn, cust_btn, clear_btn, analysis_btn]
	for b in quick_btns:
		_check(b != null, "Quick button must exist inside RangeHeaderBar")
		if b != null:
			_check(b.focus_mode == Control.FOCUS_ALL, "%s must have FOCUS_ALL" % b.name)
			_check(not b.focus_neighbor_bottom.is_empty(), "%s must have focus_neighbor_bottom" % b.name)

	if _failed:
		quit(1)
		return

	_check(profile_opt.get_node_or_null(profile_opt.focus_neighbor_right) == reset_btn,
		"ProfileOptionButton.focus_neighbor_right must point to ResetTargetQuickBtn")
	_check(reset_btn.get_node_or_null(reset_btn.focus_neighbor_left) == profile_opt,
		"ResetTargetQuickBtn.focus_neighbor_left must point to ProfileOptionButton")

	_check(reset_btn.get_node_or_null(reset_btn.focus_neighbor_right) == cust_btn,
		"ResetTargetQuickBtn.focus_neighbor_right must point to CustomizeStatsQuickBtn")
	_check(cust_btn.get_node_or_null(cust_btn.focus_neighbor_left) == reset_btn,
		"CustomizeStatsQuickBtn.focus_neighbor_left must point to ResetTargetQuickBtn")

	_check(cust_btn.get_node_or_null(cust_btn.focus_neighbor_right) == clear_btn,
		"CustomizeStatsQuickBtn.focus_neighbor_right must point to ClearShotsQuickBtn")
	_check(clear_btn.get_node_or_null(clear_btn.focus_neighbor_left) == cust_btn,
		"ClearShotsQuickBtn.focus_neighbor_left must point to CustomizeStatsQuickBtn")

	_check(clear_btn.get_node_or_null(clear_btn.focus_neighbor_right) == analysis_btn,
		"ClearShotsQuickBtn.focus_neighbor_right must point to ShotAnalysisQuickBtn")
	_check(analysis_btn.get_node_or_null(analysis_btn.focus_neighbor_left) == clear_btn,
		"ShotAnalysisQuickBtn.focus_neighbor_left must point to ClearShotsQuickBtn")

	_check(analysis_btn.get_node_or_null(analysis_btn.focus_neighbor_right) == hide_helpers_btn,
		"ShotAnalysisQuickBtn.focus_neighbor_right must point to HideHelpersButton when no weather controls")
	_check(hide_helpers_btn.get_node_or_null(hide_helpers_btn.focus_neighbor_left) == analysis_btn,
		"HideHelpersButton.focus_neighbor_left must point to ShotAnalysisQuickBtn when no weather controls")

	# Also verify with a visible TimeOfDaySlider in tree
	var slider := HSlider.new()
	slider.name = "TimeOfDaySlider"
	slider.visible = true
	root.add_child(slider)
	await process_frame
	r_ui.call("_update_hud_focus_neighbors")

	_check(analysis_btn.get_node_or_null(analysis_btn.focus_neighbor_right) == slider,
		"ShotAnalysisQuickBtn.focus_neighbor_right must point to TimeOfDaySlider when visible")
	_check(slider.get_node_or_null(slider.focus_neighbor_left) == analysis_btn,
		"TimeOfDaySlider.focus_neighbor_left must point to ShotAnalysisQuickBtn")

	if _failed:
		quit(1)
		return

	print("  PASS: All RangeHeaderBar focus neighbors wired properly.")
	quit(0)
