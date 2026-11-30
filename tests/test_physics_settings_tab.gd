extends SceneTree

var _tested := false

func _initialize() -> void:
	process_frame.connect(_on_frame)

func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	_run_tests()

func _run_tests() -> void:
	print("=== Running Physics Settings Tab & Simulation Tests ===")
	var gs = root.get_node_or_null("GlobalSettings")
	assert(gs != null, "GlobalSettings autoload must exist")
	gs.suppress_save = true
	gs.reset_physics_defaults()

	# Test 1: All new physics settings exist with default 1.0
	print("\n--- Test 1: New Physics Settings Defaults ---")
	var new_keys := [
		"physics_air_resistance",
		"physics_lift_scale",
		"physics_fairway_resistance",
		"physics_rough_resistance",
		"physics_green_resistance",
		"physics_bunker_resistance",
		"physics_spinback_scale",
		"physics_bounce_scale",
		"physics_slope_scale",
		"physics_foliage_damping",
	]
	for k in new_keys:
		assert(gs.range_settings.settings.has(k), "RangeSettings must contain %s" % k)
		assert(is_equal_approx(float(gs.range_settings.settings[k].value), 1.0), "%s default must be 1.0" % k)
	print("  PASS: All %d new physics settings registered with default 1.0." % new_keys.size())

	# Test 2: Physics tab presence and moved controls
	print("\n--- Test 2: Physics Tab UI & Moved Controls ---")
	var settings_scene = load("res://UI/Settings/RangeSettings/range_settings.tscn")
	assert(settings_scene != null, "range_settings.tscn must load")
	var settings_ui = settings_scene.instantiate()
	root.add_child(settings_ui)
	await process_frame
	await process_frame

	var tab_container = settings_ui.get_node_or_null("MarginContainer/VBoxContainer/TabContainer") as TabContainer
	assert(tab_container != null, "TabContainer must exist")

	var physics_tab = tab_container.get_node_or_null("Physics")
	assert(physics_tab != null, "Physics tab must exist in TabContainer")
	var physics_idx = physics_tab.get_index()
	assert(tab_container.get_tab_title(physics_idx).contains("Physics"), "Physics tab title must contain 'Physics'")

	var gameplay_vbox = tab_container.get_node_or_null("Gameplay/MarginContainer/GameplayVBox")
	assert(gameplay_vbox != null, "GameplayVBox must exist")

	# Verify moved controls are in Physics tab and NOT in Gameplay tab
	var moved_node_names := [
		"ShotCurveSensitivitySlider",
		"GreenSpeedSlider",
		"WindSpeedSlider",
		"PowerCalibrationSlider",
		"FoamBoostSliderContainer",
		"Temperature",
		"Altitude",
		"SurfaceType",
		"BallType",
		"ResetPhysicsDefaultsButton",
	]
	for node_name in moved_node_names:
		assert(physics_tab.find_child(node_name, true, false) != null, "Physics tab must contain %s" % node_name)
		assert(gameplay_vbox.find_child(node_name, true, false) == null, "Gameplay tab must NOT contain moved node %s" % node_name)

	# Verify all new physics sliders exist in Physics tab
	for k in new_keys:
		var slider_name: String = str(k) + "_Slider"
		assert(physics_tab.find_child(slider_name, true, false) != null, "Physics tab must contain slider %s" % slider_name)
	print("  PASS: Physics tab contains all new & moved controls; Gameplay tab cleaned up.")

	# Test 3: Slider changes propagate to GlobalSettings and GolfBall
	print("\n--- Test 3: Live Physics Tuning Propagation to GolfBall ---")
	var air_slider := physics_tab.find_child("physics_air_resistance_Slider", true, false) as HSlider
	var fairway_slider := physics_tab.find_child("physics_fairway_resistance_Slider", true, false) as HSlider
	var rough_slider := physics_tab.find_child("physics_rough_resistance_Slider", true, false) as HSlider
	var green_slider := physics_tab.find_child("physics_green_resistance_Slider", true, false) as HSlider
	var curve_slider := physics_tab.find_child("ShotCurveSensitivitySlider", true, false) as HSlider
	var slope_slider := physics_tab.find_child("physics_slope_scale_Slider", true, false) as HSlider
	var power_slider := physics_tab.find_child("PowerCalibrationSlider", true, false) as HSlider

	air_slider.value = 1.5
	fairway_slider.value = 1.75
	rough_slider.value = 0.5
	green_slider.value = 1.4
	curve_slider.value = 0.25
	slope_slider.value = 1.8
	power_slider.value = 6.0
	await process_frame

	assert(is_equal_approx(float(gs.range_settings.physics_air_resistance.value), 1.5), "Air resistance must update to 1.5")
	assert(is_equal_approx(float(gs.range_settings.physics_fairway_resistance.value), 1.75), "Fairway resistance must update to 1.75")
	assert(is_equal_approx(float(gs.range_settings.physics_rough_resistance.value), 0.5), "Rough resistance must update to 0.5")
	assert(is_equal_approx(float(gs.range_settings.physics_green_resistance.value), 1.4), "Green resistance must update to 1.4")
	assert(is_equal_approx(float(gs.range_settings.shot_curve_sensitivity.value), 0.25), "Shot curve sensitivity must update to 0.25")
	assert(is_equal_approx(float(gs.range_settings.physics_slope_scale.value), 1.8), "Slope scale must update to 1.8")
	assert(is_equal_approx(float(gs.range_settings.power_calibration_percent.value), 6.0), "Power calibration must update to 6.0")

	var ball_script = load("res://Player/ball.gd")
	assert(ball_script != null, "ball.gd must load")
	var ball = ball_script.new()
	root.add_child(ball)
	await process_frame

	assert(is_equal_approx(ball._get_effective_drag_scale(), 1.5), "Ball effective drag scale must reflect 1.5x air resistance")
	assert(is_equal_approx(ball._get_effective_slope_force_scale(), 0.5 * 1.8), "Ball effective slope scale must reflect 1.8x")

	ball.set_surface(PhysicsEnums.SurfaceType.FAIRWAY)
	var fairway_rolling_175: float = float(ball._rolling_friction)
	gs.range_settings.physics_fairway_resistance.set_value(1.0)
	var fairway_rolling_100: float = float(ball._rolling_friction)
	assert(fairway_rolling_175 > fairway_rolling_100 * 1.6, "Fairway resistance 1.75x must increase rolling friction")

	ball.set_surface(PhysicsEnums.SurfaceType.ROUGH)
	var rough_rolling_050: float = float(ball._rolling_friction)
	gs.range_settings.physics_rough_resistance.set_value(1.0)
	var rough_rolling_100: float = float(ball._rolling_friction)
	assert(rough_rolling_050 < rough_rolling_100 * 0.6, "Rough resistance 0.5x must decrease rolling friction")

	ball.set_surface(PhysicsEnums.SurfaceType.GREEN)
	var green_rolling_140: float = float(ball._rolling_friction)
	gs.range_settings.physics_green_resistance.set_value(1.0)
	var green_rolling_100: float = float(ball._rolling_friction)
	assert(green_rolling_140 > green_rolling_100 * 1.3, "Green resistance 1.4x must increase rolling friction")
	print("  PASS: Ball aerodynamics and surface resistances respond live to physics sliders.")

	# Test 4: Reset Physics to Defaults button
	print("\n--- Test 4: Reset Physics to Defaults Button ---")
	gs.range_settings.physics_fairway_resistance.set_value(1.75)
	gs.range_settings.green_speed.set_value(14.0)
	gs.range_settings.ball_rollout_enabled.set_value(false)
	gs.range_settings.temperature.set_value(95)
	gs.range_settings.wind_enabled.set_value(true)

	var reset_btn := physics_tab.find_child("ResetPhysicsDefaultsButton", true, false) as Button
	var status_lbl := physics_tab.find_child("PhysicsResetStatusLabel", true, false) as Label
	assert(reset_btn != null and status_lbl != null, "Reset button and status label must exist")

	reset_btn.emit_signal("pressed")
	await process_frame

	for k in new_keys:
		assert(is_equal_approx(float(gs.range_settings.settings[k].value), 1.0), "%s must reset to 1.0" % k)
	assert(is_equal_approx(float(gs.range_settings.shot_curve_sensitivity.value), 1.0), "shot_curve_sensitivity must reset to 1.0")
	assert(is_equal_approx(float(gs.range_settings.green_speed.value), 10.0), "green_speed must reset to 10.0")
	assert(bool(gs.range_settings.ball_rollout_enabled.value) == true, "ball_rollout_enabled must reset to true")
	assert(int(gs.range_settings.temperature.value) == 75, "temperature must reset to 75")
	assert(bool(gs.range_settings.wind_enabled.value) == false, "wind_enabled must reset to false")
	assert(is_equal_approx(float(gs.range_settings.power_calibration_percent.value), 0.0), "power_calibration_percent must reset to 0.0")
	assert(is_equal_approx(air_slider.value, 1.0), "Air resistance slider UI must sync back to 1.0")
	assert(is_equal_approx(power_slider.value, 0.0), "Power calibration slider UI must sync back to 0.0")
	assert(not status_lbl.text.is_empty(), "Reset status confirmation label must display feedback")
	print("  PASS: Reset Physics to Defaults button restored all settings and synced UI.")

	ball.queue_free()
	settings_ui.queue_free()
	gs.suppress_save = false
	print("\n=== ALL PHYSICS SETTINGS TAB TESTS PASSED! ===")
	quit(0)
