extends SceneTree

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")
const _UIToast = preload("res://UI/Components/ui_toast.gd")
const _UITabPills = preload("res://UI/Components/ui_tab_pills.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")
const _UIShellHeader = preload("res://UI/Components/ui_shell_header.gd")
const _UIHeroBannerCard = preload("res://UI/Components/ui_hero_banner_card.gd")

## Targeted Unit Tests for UI-WP-01:
## Bundled OFL Fonts, Vector SVG Registry (UIIcons), ThemeManager v2 compatibility,
## UIModalFrame UIFocusGuard lock/unlock lifecycle, and UIMotion freed-node safety.

var _tested := false
var _failed := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERTION FAILED: " + msg)
		printerr("ASSERTION FAILED: " + msg)


func _initialize() -> void:
	print("=== Running UI Design System Tests (UI-WP-01) ===")
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _tested:
		return
	_tested = true
	await _run_all_tests()


func _run_all_tests() -> void:
	_test_1_bundled_fonts_loaded()
	_test_2_svg_icons_registry()
	_test_3_theme_manager_backcompat_and_v2()
	await _test_4_modal_frame_focus_guard_lifecycle()
	await _test_5_uimotion_freed_node_safety()
	_test_6_budget_banner_zero_emoji()
	_test_7_font_crispness_and_global_theme()

	print("\n=======================================================")
	if _failed:
		print("   UI DESIGN SYSTEM TESTS FAILED!                      ")
	else:
		print("   ALL UI DESIGN SYSTEM TESTS PASSED!                  ")
	print("=======================================================\n")
	quit(1 if _failed else 0)


func _test_1_bundled_fonts_loaded() -> void:
	print("\n--- Test 1: 3-Tier Bundled Font Stack ---")
	var disp := ThemeManager.get_display_font("bold")
	var ui_reg := ThemeManager.get_ui_font("regular")
	var ui_bold := ThemeManager.get_ui_font("bold")
	var mono := ThemeManager.get_mono_font("bold")
	_check(disp != null and disp != ThemeDB.fallback_font, "Display font (Barlow Condensed Bold) must load directly without fallback")
	_check(ui_reg != null and ui_reg != ThemeDB.fallback_font, "UI font (Plus Jakarta Sans Regular) must load cleanly")
	_check(ui_bold != null and ui_bold != ThemeDB.fallback_font, "UI font (Plus Jakarta Sans Bold) must load cleanly")
	_check(mono != null and mono != ThemeDB.fallback_font, "Mono font (JetBrains Mono Bold) must load cleanly")


func _test_2_svg_icons_registry() -> void:
	print("\n--- Test 2: Vector SVG Icon Registry (UH4) ---")
	var required_ids := [
		"arrow_left", "close", "chevron_right", "chevron_down", "plus", "trash",
		"edit", "refresh", "search", "filter", "settings", "info", "lock", "unlock",
		"check", "warning", "eye", "flag_pin", "golf_ball", "golf_bag", "trophy",
		"medal_star", "crown", "swords", "target_reticle", "wind_arrow",
		"elevation_up", "elevation_down", "rangefinder", "radar_wifi", "bluetooth",
		"battery_low", "camera_eye", "users_group", "user_avatar", "globe",
		"calendar", "chart_bars", "leaderboard_podium", "volume_on", "play_triangle",
		"mail", "sliders", "cloud_sync"
	]
	for id in required_ids:
		_check(_UIIcons.has_icon(id), "Missing required SVG icon: " + id)
		var tex: Texture2D = _UIIcons.get_icon(id, 24)
		_check(tex != null and tex.get_width() > 0 and tex.get_height() > 0, "Invalid rendered texture for icon: " + id)


func _test_3_theme_manager_backcompat_and_v2() -> void:
	print("\n--- Test 3: ThemeManager v2 & Legacy Contract Compatibility (UH10) ---")
	_check(ThemeManager.COLOR_BG_OBSIDIAN is Color, "COLOR_BG_OBSIDIAN defined")
	_check(ThemeManager.COLOR_ACCENT_EMERALD is Color, "COLOR_ACCENT_EMERALD defined")
	_check(ThemeManager.COLOR_GLASS_PANEL is Color, "Legacy COLOR_GLASS_PANEL preserved")
	_check(ThemeManager.COLOR_TEXT_GOLD is Color, "Legacy COLOR_TEXT_GOLD preserved")

	var btn := Button.new()
	ThemeManager.apply_primary_button_style(btn)
	ThemeManager.apply_secondary_button_style(btn)
	ThemeManager.apply_nav_button_style(btn)
	ThemeManager.apply_tab_button_style(btn, true)
	ThemeManager.apply_pill_tab_style(btn, true, ThemeManager.COLOR_ACCENT_GOLD)
	ThemeManager.apply_icon_button_style(btn)
	ThemeManager.apply_danger_button_style(btn)
	ThemeManager.apply_add_remove_tile_style(btn)
	btn.free()

	var panel := PanelContainer.new()
	ThemeManager.apply_card_panel_style(panel, true)
	ThemeManager.apply_broadcast_card_style(panel, ThemeManager.COLOR_ACCENT_EMERALD, true)
	ThemeManager.apply_glass_pill_style(panel)
	ThemeManager.apply_table_header_style(panel)
	ThemeManager.apply_table_row_style(panel, true, true)
	ThemeManager.apply_data_panel_style(panel, true)
	ThemeManager.apply_modal_style(panel)
	panel.free()

	var scrim := ThemeManager.create_vertical_scrim_texture()
	_check(scrim != null and scrim.get_height() > 0, "Vertical scrim texture must generate cleanly")


func _test_4_modal_frame_focus_guard_lifecycle() -> void:
	print("\n--- Test 4: UIModalFrame Focus Guard Push/Pop & Free Safety (UH8) ---")
	var ufg = root.get_node_or_null("UIFocusGuard")
	var modal = _UIModalFrame.new()
	modal.configure("TEST MODAL", "trophy", 520.0, ThemeManager.COLOR_ACCENT_GOLD)
	modal.add_footer_button("OK", "primary")
	root.add_child(modal)
	modal.open()
	await process_frame
	if ufg != null:
		_check(ufg.is_modal_active(), "UIFocusGuard must report active modal when UIModalFrame is open")
	modal.close(true)
	await process_frame
	if ufg != null:
		_check(not ufg.is_modal_active(), "UIFocusGuard must release lock on close()")

	# Abrupt queue_free without calling close()
	var modal2 = _UIModalFrame.new()
	root.add_child(modal2)
	modal2.open()
	await process_frame
	modal2.queue_free()
	await process_frame
	await process_frame
	if ufg != null:
		_check(not ufg.is_modal_active(), "UIFocusGuard must release lock when UIModalFrame exits tree")


func _test_5_uimotion_freed_node_safety() -> void:
	print("\n--- Test 5: UIMotion Freed-Node Tween Safety (UH7) ---")
	var host := Control.new()
	var lbl := Label.new()
	root.add_child(host)
	root.add_child(lbl)
	_UIMotion.bind_card_hover(host)
	_UIMotion.fade_slide_in(host, 12.0, 0.25)
	_UIMotion.animate_number(lbl, 0.0, 100.0, "%d", 0.25)
	await process_frame
	host.queue_free()
	lbl.queue_free()
	await process_frame
	await process_frame
	_check(true, "No crash after freeing animating controls")


func _test_6_budget_banner_zero_emoji() -> void:
	print("\n--- Test 6: BudgetPausedBanner & Shell Component Smoke Checks ---")
	var banner := BudgetPausedBanner.new()
	var hdr := banner.find_child("HeaderLabel", true, false) as Label
	_check(hdr != null, "HeaderLabel must exist")
	_check(not hdr.text.contains("☁"), "HeaderLabel must use vector icon instead of cloud emoji (UH4)")
	banner.free()

	var header = _UIShellHeader.new()
	header.configure("PLAY ROUND", "MATCHDAY LOBBY")
	_check(header.title_label.text == "PLAY ROUND", "UIShellHeader title must update")
	header.free()

	var pills = _UITabPills.new()
	pills.set_tabs([{"id": "a", "label": "Tab A", "icon": "flag_pin"}, {"id": "b", "label": "Tab B", "icon": "trophy"}], "a")
	_check(pills.get_active_tab() == "a", "UITabPills active tab must initialize")
	pills.free()

	var status = _UIStatusPill.new()
	status.set_status("CONNECTED", ThemeManager.COLOR_ACCENT_EMERALD, true, "radar_wifi", true)
	status.free()

	var hero = _UIHeroBannerCard.new()
	hero.configure("COURSES", "120+ Links", "res://assets/images/menu/airways_small.png", "flag_pin", ThemeManager.COLOR_ACCENT_EMERALD, "SOLO")
	hero.free()

	var toast_parent := Control.new()
	root.add_child(toast_parent)
	var toast = _UIToast.show_toast(toast_parent, "Saved!", "success", 0.6)
	_check(toast != null, "UIToast must instantiate cleanly")
	var conf = _UIModalFrame.confirm(toast_parent, "Delete?", "Confirm action", "Delete", true)
	_check(conf != null, "UIModalFrame.confirm must instantiate cleanly")
	conf.close(false)
	toast_parent.queue_free()


func _test_7_font_crispness_and_global_theme() -> void:
	print("\n--- Test 7: Variable Font Weights, Crisp Hinting, 2x Icons & Global Theme ---")
	var ts := TextServerManager.get_primary_interface()
	var wght_tag: int = ts.name_to_tag("wght") if ts != null else 2003265652

	var ui_bold := ThemeManager.get_ui_font("bold")
	_check(ui_bold is FontVariation, "Plus Jakarta Sans Bold must return a FontVariation")
	if ui_bold is FontVariation:
		var fv := ui_bold as FontVariation
		_check(fv.variation_opentype.has(wght_tag), "FontVariation must use integer 'wght' FourCC axis tag, not string")
		_check(int(fv.variation_opentype.get(wght_tag, 0)) >= 700, "UI bold weight must be >= 700")
		if fv.base_font is FontFile:
			var ff := fv.base_font as FontFile
			_check(ff.hinting == TextServer.HINTING_NORMAL, "FontFile hinting must be HINTING_NORMAL for crisp vertical stems")
			_check(ff.subpixel_positioning == TextServer.SUBPIXEL_POSITIONING_AUTO, "FontFile subpixel positioning must be AUTO for even spacing")

	var mono_bold := ThemeManager.get_mono_font("bold")
	_check(mono_bold is FontVariation, "JetBrains Mono Bold must return a FontVariation")
	if mono_bold is FontVariation:
		var mfv := mono_bold as FontVariation
		_check(mfv.variation_opentype.has(wght_tag) and int(mfv.variation_opentype.get(wght_tag, 0)) >= 700, "Mono bold must apply integer wght >= 700")

	var icon_24: Texture2D = _UIIcons.get_icon("settings", 24)
	_check(icon_24 != null and icon_24.get_width() >= 48, "SVG icons must oversample at least 2x (48px+ for 24px target) for HiDPI/scaled crispness")

	var th := ThemeManager.get_global_ui_theme()
	_check(th != null and th.default_font != null and th.default_font != ThemeDB.fallback_font, "Global UI theme must configure bundled default font")
	_check(root.theme == th, "SceneManager must attach global UI theme to root Window so all scenes/popups inherit crisp fonts")

	var hover_ctrl := Button.new()
	root.add_child(hover_ctrl)
	_UIMotion.bind_card_hover(hover_ctrl)
	hover_ctrl.mouse_entered.emit()
	_check(hover_ctrl.scale == Vector2.ONE, "Hover choreography must keep Control scale at 1:1 to prevent text/border blur")
	hover_ctrl.queue_free()
