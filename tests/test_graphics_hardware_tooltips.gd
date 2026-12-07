extends SceneTree

func _init() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	print("=== RUNNING GRAPHICS HARDWARE TOOLTIPS TESTS ===")

	# 1. Verify MobilePerformance hardware metadata & tooltips for all tiers
	var tiers: Array[String] = ["Low", "Medium", "High", "Ultra"]
	for tier in tiers:
		var info := MobilePerformance.get_graphics_quality_hardware_info(tier)
		assert(info.get("quality", "") == tier, "Quality mismatch for %s" % tier)
		assert(not str(info.get("gpu", "")).is_empty(), "GPU recommendation missing for %s" % tier)
		assert(not str(info.get("cpu", "")).is_empty(), "CPU recommendation missing for %s" % tier)
		assert(not str(info.get("ram", "")).is_empty(), "RAM recommendation missing for %s" % tier)
		assert(not str(info.get("short_hw", "")).is_empty(), "short_hw missing for %s" % tier)

		var tip := MobilePerformance.get_graphics_quality_tooltip(tier, false)
		assert(tip.contains("Recommended Hardware:"), "Tooltip missing hardware header for %s" % tier)
		assert(tip.contains("GPU:"), "Tooltip missing GPU for %s" % tier)
		assert(tip.contains("CPU:"), "Tooltip missing CPU for %s" % tier)
		assert(tip.contains("Memory:"), "Tooltip missing Memory for %s" % tier)

		var cycle_tip := MobilePerformance.get_graphics_quality_tooltip(tier, true)
		assert(cycle_tip.contains("Click to cycle"), "Cycle tooltip missing click hint for %s" % tier)

	var all_tip := MobilePerformance.get_all_graphics_quality_recommendations_tooltip(false)
	assert(all_tip.contains("Low (Fast Stylized)"), "All-tiers tooltip missing Low")
	assert(all_tip.contains("Medium (Balanced PBR)"), "All-tiers tooltip missing Medium")
	assert(all_tip.contains("High (Photorealistic)"), "All-tiers tooltip missing High")
	assert(all_tip.contains("Ultra (Cinema Realistic)"), "All-tiers tooltip missing Ultra")

	var mob_tip := MobilePerformance.get_all_graphics_quality_recommendations_tooltip(true)
	assert(mob_tip.contains("Low (Fast Stylized)"), "Mobile tooltip missing Low")
	assert(mob_tip.contains("Medium (Balanced PBR)"), "Mobile tooltip missing Medium")
	assert(not mob_tip.contains("Ultra (Cinema Realistic)"), "Mobile tooltip should exclude Ultra")
	print("[PASS] MobilePerformance hardware info & tooltips verified")

	# 2. Verify RangeSettings Graphics Quality row tooltips & collapsible guide
	var rs_scene := load("res://UI/Settings/RangeSettings/range_settings.tscn") as PackedScene
	assert(rs_scene != null, "Failed to load range_settings.tscn")
	var rs := rs_scene.instantiate()
	root.add_child(rs)
	await process_frame
	await process_frame

	var info_btn := rs.find_child("GraphicsHardwareInfoButton", true, false) as Button
	var hint_lbl := rs.find_child("GraphicsHardwareHintLabel", true, false) as Label
	var guide_panel := rs.find_child("GraphicsHardwareGuidePanel", true, false) as PanelContainer
	assert(info_btn != null, "GraphicsHardwareInfoButton must exist in RangeSettings")
	assert(hint_lbl != null, "GraphicsHardwareHintLabel must exist in RangeSettings")
	assert(guide_panel != null, "GraphicsHardwareGuidePanel must exist in RangeSettings")
	assert(info_btn.tooltip_text.contains("Recommended Hardware"), "Info button tooltip missing hardware recs")
	assert(hint_lbl.text.begins_with("Recommended hardware ("), "Hint label should show recommended hardware")
	assert(not guide_panel.visible, "Guide panel should start collapsed")

	# Toggle guide panel via info button
	info_btn.pressed.emit()
	await process_frame
	assert(guide_panel.visible, "Guide panel should expand when info button is pressed")

	info_btn.pressed.emit()
	await process_frame
	assert(not guide_panel.visible, "Guide panel should collapse when info button is pressed again")

	# Check OptionButton & popup item tooltips
	var opt := rs.get("_graphics_quality_option_btn") as OptionButton
	assert(opt != null, "_graphics_quality_option_btn must be bound")
	assert(opt.tooltip_text.contains("Recommended Hardware:"), "OptionButton tooltip missing hardware recs")
	var popup := opt.get_popup()
	assert(popup != null and popup.item_count >= 2, "OptionButton popup should have quality options")
	for i in range(popup.item_count):
		assert(popup.get_item_tooltip(i).contains("Recommended Hardware:"), "Popup item %d missing hardware tooltip" % i)

	# Selecting another item updates hint & tooltip
	var orig_idx := opt.selected
	var next_idx := (orig_idx + 1) % opt.item_count
	opt.selected = next_idx
	opt.item_selected.emit(next_idx)
	await process_frame
	var selected_text := opt.get_item_text(next_idx)
	assert(hint_lbl.text.contains("(%s)" % selected_text), "Hint label did not update to %s" % selected_text)
	assert(opt.tooltip_text.contains(selected_text), "OptionButton tooltip did not update to %s" % selected_text)

	# Restore original selection
	opt.selected = orig_idx
	opt.item_selected.emit(orig_idx)
	await process_frame

	rs.queue_free()
	await process_frame
	print("[PASS] RangeSettings graphics hardware tooltips & guide verified")

	print("=== ALL GRAPHICS HARDWARE TOOLTIPS TESTS PASSED ===")
	quit(0)
