class_name StatsCustomizationModal
extends CanvasLayer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")

signal modal_closed

var _stats_count_label: Label = null
var _warning_banner: PanelContainer = null
var _warning_label: Label = null
var _checkboxes_by_stat_id: Dictionary = {}
var _check_button_list: Array[CheckButton] = []
var _close_btn: Button = null
var _reset_btn: Button = null
var _done_btn: Button = null
var _scroll: ScrollContainer = null
var _modal_panel: PanelContainer = null
var _preview_flow: HFlowContainer = null
var _focus_locked: bool = false

func _init() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	_build_ui()
	_update_responsive_layout()
	var vp = get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").push_lock(self)
		_focus_locked = true
	call_deferred("_grab_initial_focus")

func _exit_tree() -> void:
	if _focus_locked and has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(self, true)
	_focus_locked = false

func _update_responsive_layout() -> void:
	if _modal_panel == null or not is_instance_valid(_modal_panel):
		return
	var vp = get_viewport()
	var vp_size = vp.get_visible_rect().size if vp != null else Vector2(1728, 972)
	var is_mob: bool = MobilePerformance.is_mobile()
	var target_w = clamp(vp_size.x * (0.92 if is_mob else 0.80), 520.0, 780.0)
	var target_h = clamp(vp_size.y * (0.92 if is_mob else 0.85), 440.0, 680.0)
	_modal_panel.custom_minimum_size = Vector2(target_w, target_h)

func _grab_initial_focus() -> void:
	if not _check_button_list.is_empty() and is_instance_valid(_check_button_list[0]):
		_check_button_list[0].grab_focus()
	elif _close_btn != null and is_instance_valid(_close_btn):
		_close_btn.grab_focus()

func _build_ui() -> void:
	# Fullscreen dark translucent backdrop
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.06, 0.09, 0.75)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			close()
	)
	add_child(backdrop)

	# Center wrapper
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	# Modal Dialog Panel
	var modal_panel := PanelContainer.new()
	modal_panel.name = "ModalPanel"
	var is_mob: bool = MobilePerformance.is_mobile()
	var vp_size = get_viewport().get_visible_rect().size if get_viewport() != null else Vector2(1728, 972)
	var target_w = clamp(vp_size.x * (0.92 if is_mob else 0.80), 520.0, 820.0)
	var target_h = clamp(vp_size.y * (0.92 if is_mob else 0.85), 440.0, 720.0)
	modal_panel.custom_minimum_size = Vector2(target_w, target_h)
	modal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_panel.clip_contents = true
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.055, 0.086, 0.133, 0.98)
	card_style.border_color = Color(0.58, 0.64, 0.72, 0.28)
	card_style.set_border_width_all(1)
	card_style.border_width_top = 4
	card_style.set_corner_radius_all(14)
	card_style.content_margin_left = 22
	card_style.content_margin_right = 22
	card_style.content_margin_top = 18
	card_style.content_margin_bottom = 18
	card_style.shadow_color = Color(0, 0, 0, 0.65)
	card_style.shadow_size = 24
	modal_panel.add_theme_stylebox_override("panel", card_style)
	center.add_child(modal_panel)
	_modal_panel = modal_panel

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 12)
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	modal_panel.add_child(main_vbox)

	# Top Header Bar: Title + Close Button
	var header_hbox := HBoxContainer.new()
	header_hbox.add_theme_constant_override("separation", 10)

	header_hbox.add_child(_UIIcons.create_icon_rect("target_reticle", 22, ThemeManager.COLOR_ACCENT_CYAN))

	var title_lbl := Label.new()
	title_lbl.text = "CUSTOMIZE DISPLAYED STATISTICS"
	ThemeManager.apply_display_font(title_lbl, 24, "bold")
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_hbox.add_child(title_lbl)

	var close_btn := Button.new()
	close_btn.text = ""
	close_btn.custom_minimum_size = Vector2(44, 44)
	close_btn.focus_mode = Control.FOCUS_ALL
	close_btn.tooltip_text = "Close (Esc)"
	ThemeManager.apply_icon_button_style(close_btn, 999, 10)
	_UIIcons.apply_button_icon(close_btn, "close", 18, ThemeManager.COLOR_TEXT_SECONDARY)
	close_btn.pressed.connect(close)
	header_hbox.add_child(close_btn)

	main_vbox.add_child(header_hbox)

	# Header Info & Active Count Card + Presets
	var info_card := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(info_card, ThemeManager.COLOR_ACCENT_CYAN, false, 10, 12)

	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", 8)

	var info_top_hbox := HBoxContainer.new()
	info_top_hbox.add_theme_constant_override("separation", 12)

	var info_desc := Label.new()
	info_desc.text = "Select up to %d metrics to display on screen during play. Quick Presets:" % StatDefinitions.MAX_DISPLAYED_STATS
	info_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_ui_font(info_desc, 13, "regular")
	info_desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	info_top_hbox.add_child(info_desc)

	_stats_count_label = Label.new()
	ThemeManager.apply_mono_font(_stats_count_label, 15, "bold")
	info_top_hbox.add_child(_stats_count_label)
	info_vbox.add_child(info_top_hbox)

	# Quick Presets Row
	var presets_hbox := HBoxContainer.new()
	presets_hbox.add_theme_constant_override("separation", 8)
	var preset_defs := [
		{"label": "Pro Tour", "ids": ["Distance", "Carry", "BallSpeed", "ClubSpeed", "SmashFactor", "VLA", "BackSpin", "SpinAxis", "Apex", "Offline", "ClubPath", "FaceAngle"]},
		{"label": "Basic Sim", "ids": ["Distance", "Carry", "BallSpeed", "VLA", "BackSpin", "Offline"]},
		{"label": "Club Fitter", "ids": ["Carry", "BallSpeed", "ClubSpeed", "SmashFactor", "VLA", "BackSpin", "SideSpin", "AttackAngle", "DynamicLoft", "ClubPath", "FaceAngle", "DescentAngle"]},
	]
	for pdef in preset_defs:
		var p_btn := Button.new()
		p_btn.text = pdef["label"]
		p_btn.custom_minimum_size = Vector2(110, 34)
		p_btn.focus_mode = Control.FOCUS_ALL
		ThemeManager.apply_secondary_button_style(p_btn, 999)
		var p_ids: Array = pdef["ids"]
		p_btn.pressed.connect(func(): _apply_stat_preset(p_ids))
		presets_hbox.add_child(p_btn)
	info_vbox.add_child(presets_hbox)

	# Computed Stats Toggle Row (synced with GlobalSettings.range_settings.computed_stats_enabled)
	if has_node("/root/GlobalSettings") and GlobalSettings.range_settings != null and "computed_stats_enabled" in GlobalSettings.range_settings:
		var comp_hbox := HBoxContainer.new()
		comp_hbox.name = "ComputedStatsRow"
		comp_hbox.add_theme_constant_override("separation", 10)
		var comp_lbl := Label.new()
		comp_lbl.text = "Enable Computed Stats (*) — derive missing Smash Factor, Club Speed & camera stats"
		comp_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		comp_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_ui_font(comp_lbl, 13, "semibold")
		comp_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		comp_hbox.add_child(comp_lbl)

		var comp_cb := CheckButton.new()
		comp_cb.name = "ComputedStatsCheckButton"
		comp_cb.focus_mode = Control.FOCUS_ALL
		var comp_setting = GlobalSettings.range_settings.computed_stats_enabled
		comp_cb.set_pressed_no_signal(bool(comp_setting.value))
		comp_cb.toggled.connect(func(on: bool):
			comp_setting.set_value(on)
			GlobalSettings.save_settings()
		)
		var sync_cb = func(val):
			if is_instance_valid(comp_cb):
				comp_cb.set_pressed_no_signal(bool(val))
		comp_setting.setting_changed.connect(sync_cb)
		comp_cb.tree_exiting.connect(func():
			if is_instance_valid(comp_setting) and comp_setting.setting_changed.is_connected(sync_cb):
				comp_setting.setting_changed.disconnect(sync_cb)
		)
		comp_hbox.add_child(comp_cb)
		info_vbox.add_child(comp_hbox)

	# Warning banner when limit reached
	_warning_banner = PanelContainer.new()
	_warning_banner.visible = false
	ThemeManager.apply_broadcast_card_style(_warning_banner, ThemeManager.COLOR_ACCENT_CRIMSON, false, 8, 8)

	var warn_row := HBoxContainer.new()
	warn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	warn_row.add_theme_constant_override("separation", 8)
	warn_row.add_child(_UIIcons.create_icon_rect("warning", 16, ThemeManager.COLOR_ACCENT_CRIMSON))

	_warning_label = Label.new()
	_warning_label.text = "Maximum limit of %d stats reached. Disable an enabled stat before adding another." % StatDefinitions.MAX_DISPLAYED_STATS
	ThemeManager.apply_ui_font(_warning_label, 13, "semibold")
	_warning_label.add_theme_color_override("font_color", Color("#FCA5A5"))
	warn_row.add_child(_warning_label)
	_warning_banner.add_child(warn_row)
	info_vbox.add_child(_warning_banner)

	info_card.add_child(info_vbox)
	main_vbox.add_child(info_card)

	_update_count_label()

	# Scrollable stats list
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(scroll, 20)
	TouchScrollHelper.attach_to(scroll)

	var scroll_margin := MarginContainer.new()
	scroll_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll_pad_right: int = 68 if is_mob else 32
	scroll_margin.add_theme_constant_override("margin_right", scroll_pad_right)
	scroll_margin.add_theme_constant_override("margin_left", 4)
	scroll_margin.add_theme_constant_override("margin_top", 4)
	scroll_margin.add_theme_constant_override("margin_bottom", 4)
	scroll.add_child(scroll_margin)

	var stats_list_vbox := VBoxContainer.new()
	stats_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_list_vbox.add_theme_constant_override("separation", 10)
	scroll_margin.add_child(stats_list_vbox)

	var is_imperial: bool = GlobalSettings.range_settings.range_units.value == PhysicsEnums.Units.IMPERIAL if has_node("/root/GlobalSettings") else true

	_check_button_list.clear()

	var categories = ["Ball Flight", "Club Delivery", "Trajectory"]
	for cat in categories:
		var cat_lbl := Label.new()
		cat_lbl.text = cat.to_upper() + " METRICS"
		ThemeManager.apply_display_font(cat_lbl, 16, "bold")
		cat_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
		stats_list_vbox.add_child(cat_lbl)

		for stat in StatDefinitions.STATS:
			if stat.get("category", "") != cat:
				continue
			var card := _create_stat_card(stat, is_imperial)
			stats_list_vbox.add_child(card)

		var sep := HSeparator.new()
		stats_list_vbox.add_child(sep)

	main_vbox.add_child(scroll)
	_scroll = scroll

	# Live DataPanel Preview Strip
	var preview_card := PanelContainer.new()
	preview_card.name = "LivePreviewStrip"
	ThemeManager.apply_card_panel_style(preview_card, false, 10, 12, 8, 12, 8)
	var preview_vbox := VBoxContainer.new()
	preview_vbox.add_theme_constant_override("separation", 6)
	var preview_hdr := Label.new()
	preview_hdr.text = "LIVE TELEMETRY STRIP PREVIEW"
	ThemeManager.apply_ui_font(preview_hdr, 11, "bold")
	preview_hdr.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
	preview_vbox.add_child(preview_hdr)
	_preview_flow = HFlowContainer.new()
	_preview_flow.add_theme_constant_override("h_separation", 8)
	_preview_flow.add_theme_constant_override("v_separation", 6)
	preview_vbox.add_child(_preview_flow)
	preview_card.add_child(preview_vbox)
	main_vbox.add_child(preview_card)
	_refresh_live_preview_strip()

	_UIMotion.fade_slide_in(modal_panel, 12.0, 0.16)

	# Footer Actions: Reset to Defaults + Done Button
	var footer_hbox := HBoxContainer.new()
	footer_hbox.add_theme_constant_override("separation", 12)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Defaults"
	reset_btn.custom_minimum_size = Vector2(160, 44)
	ThemeManager.apply_nav_button_style(reset_btn, 8)
	reset_btn.pressed.connect(_on_reset_to_defaults_pressed)
	footer_hbox.add_child(reset_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_hbox.add_child(spacer)

	var done_btn := Button.new()
	done_btn.text = "Done"
	done_btn.custom_minimum_size = Vector2(130, 44)
	ThemeManager.apply_primary_button_style(done_btn, 8)
	done_btn.pressed.connect(close)
	footer_hbox.add_child(done_btn)

	main_vbox.add_child(footer_hbox)

	_close_btn = close_btn
	_reset_btn = reset_btn
	_done_btn = done_btn

	if not _check_button_list.is_empty():
		_close_btn.focus_neighbor_bottom = _close_btn.get_path_to(_check_button_list[0])
		for i in range(_check_button_list.size()):
			var cb = _check_button_list[i]
			if i == 0:
				cb.focus_neighbor_top = cb.get_path_to(_close_btn)
				cb.gui_input.connect(func(ev: InputEvent):
					if ev.is_action_pressed("ui_up") or (ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_DPAD_UP and ev.pressed) or (ev is InputEventJoypadMotion and ev.axis == JOY_AXIS_LEFT_Y and ev.axis_value <= -0.5):
						if _scroll != null and _scroll.scroll_vertical > 0:
							_scroll.scroll_vertical = 0
							get_viewport().set_input_as_handled()
				)
			else:
				cb.focus_neighbor_top = cb.get_path_to(_check_button_list[i - 1])
			if i < _check_button_list.size() - 1:
				cb.focus_neighbor_bottom = cb.get_path_to(_check_button_list[i + 1])
			else:
				cb.focus_neighbor_bottom = cb.get_path_to(_done_btn)
		
		_reset_btn.focus_neighbor_top = _reset_btn.get_path_to(_check_button_list.back())
		_done_btn.focus_neighbor_top = _done_btn.get_path_to(_check_button_list.back())

	_reset_btn.focus_neighbor_right = _reset_btn.get_path_to(_done_btn)
	_reset_btn.focus_neighbor_left = _reset_btn.get_path_to(_reset_btn)
	_done_btn.focus_neighbor_left = _done_btn.get_path_to(_reset_btn)
	_done_btn.focus_neighbor_right = _done_btn.get_path_to(_done_btn)


func _create_stat_card(stat: Dictionary, is_imperial: bool) -> PanelContainer:
	var card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(card, false, 8, 14, 8, 14, 8)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var text_vbox := VBoxContainer.new()
	text_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_vbox.add_theme_constant_override("separation", 3)

	var title_hbox := HBoxContainer.new()
	title_hbox.add_theme_constant_override("separation", 10)

	var title_lbl := Label.new()
	title_lbl.text = str(stat.get("name", ""))
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	title_hbox.add_child(title_lbl)

	var u_str = str(stat.get("units_imperial" if is_imperial else "units_metric", ""))
	var short_badge := Label.new()
	short_badge.text = "[Tile: %s | %s]" % [str(stat.get("short_label", "")), u_str]
	short_badge.add_theme_font_size_override("font_size", 13)
	short_badge.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
	title_hbox.add_child(short_badge)

	text_vbox.add_child(title_hbox)

	var desc_lbl := Label.new()
	desc_lbl.text = str(stat.get("description", ""))
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_font_size_override("font_size", 13)
	desc_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	text_vbox.add_child(desc_lbl)

	hbox.add_child(text_vbox)

	var check_btn := CheckButton.new()
	check_btn.custom_minimum_size = Vector2(68, 44)
	check_btn.focus_mode = Control.FOCUS_ALL

	var focus_style = StyleBoxFlat.new()
	focus_style.bg_color = Color(0.15, 0.25, 0.35, 0.6)
	focus_style.border_color = Color(0.35, 0.82, 1.0, 0.95)
	focus_style.border_width_left = 2
	focus_style.border_width_top = 2
	focus_style.border_width_right = 2
	focus_style.border_width_bottom = 2
	focus_style.corner_radius_top_left = 6
	focus_style.corner_radius_top_right = 6
	focus_style.corner_radius_bottom_left = 6
	focus_style.corner_radius_bottom_right = 6
	check_btn.add_theme_stylebox_override("focus", focus_style)

	var stat_id := str(stat.get("id", ""))
	var active_stats: Array = GlobalSettings.range_settings.displayed_stats.value if has_node("/root/GlobalSettings") else StatDefinitions.DEFAULT_ENABLED_STAT_IDS
	check_btn.set_pressed_no_signal(active_stats.has(stat_id))
	_checkboxes_by_stat_id[stat_id] = check_btn
	_check_button_list.append(check_btn)

	check_btn.toggled.connect(func(toggled_on: bool):
		_on_stat_toggled(stat_id, toggled_on, check_btn)
	)

	check_btn.gui_input.connect(func(ev: InputEvent):
		if ev.is_action_pressed("ui_left") and check_btn.button_pressed:
			check_btn.button_pressed = false
			get_viewport().set_input_as_handled()
		elif ev.is_action_pressed("ui_right") and not check_btn.button_pressed:
			check_btn.button_pressed = true
			get_viewport().set_input_as_handled()
	)

	hbox.add_child(check_btn)
	card.add_child(hbox)
	return card

func _on_stat_toggled(stat_id: String, toggled_on: bool, btn: CheckButton) -> void:
	if not has_node("/root/GlobalSettings"):
		return
	var active_stats: Array = GlobalSettings.range_settings.displayed_stats.value.duplicate()
	if toggled_on:
		if active_stats.size() >= StatDefinitions.MAX_DISPLAYED_STATS:
			btn.set_pressed_no_signal(false)
			if _warning_banner != null:
				_warning_banner.visible = true
			return
		if not active_stats.has(stat_id):
			active_stats.append(stat_id)
	else:
		active_stats.erase(stat_id)

	if _warning_banner != null:
		_warning_banner.visible = false

	GlobalSettings.range_settings.displayed_stats.set_value(active_stats)
	GlobalSettings.save_settings()
	_update_count_label()
	_refresh_live_preview_strip()

func _apply_stat_preset(preset_ids: Array) -> void:
	if not has_node("/root/GlobalSettings"):
		return
	var capped: Array = []
	for sid in preset_ids:
		if capped.size() >= StatDefinitions.MAX_DISPLAYED_STATS:
			break
		if _checkboxes_by_stat_id.has(sid):
			capped.append(sid)
	GlobalSettings.range_settings.displayed_stats.set_value(capped)
	GlobalSettings.save_settings()
	if _warning_banner != null:
		_warning_banner.visible = false
	for stat_id in _checkboxes_by_stat_id:
		var cb: CheckButton = _checkboxes_by_stat_id[stat_id]
		if is_instance_valid(cb):
			cb.set_pressed_no_signal(capped.has(stat_id))
	_update_count_label()
	_refresh_live_preview_strip()

func _refresh_live_preview_strip() -> void:
	if _preview_flow == null or not is_instance_valid(_preview_flow):
		return
	for ch in _preview_flow.get_children():
		ch.queue_free()
	var active_stats: Array = GlobalSettings.range_settings.displayed_stats.value if has_node("/root/GlobalSettings") else StatDefinitions.DEFAULT_ENABLED_STAT_IDS
	var is_imperial: bool = GlobalSettings.range_settings.range_units.value == PhysicsEnums.Units.IMPERIAL if has_node("/root/GlobalSettings") else true
	for sid in active_stats:
		var short_lbl := str(sid)
		var unit_str := ""
		for sdef in StatDefinitions.STATS:
			if str(sdef.get("id", "")) == str(sid):
				short_lbl = str(sdef.get("short_label", sid))
				unit_str = str(sdef.get("units_imperial" if is_imperial else "units_metric", ""))
				break
		var tile := PanelContainer.new()
		tile.custom_minimum_size = Vector2(88, 44)
		ThemeManager.apply_data_panel_style(tile, false)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 1)
		var l1 := Label.new()
		l1.text = short_lbl.to_upper()
		ThemeManager.apply_ui_font(l1, 10, "bold")
		l1.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
		tv.add_child(l1)
		var l2 := Label.new()
		l2.text = ("-- " + unit_str).strip_edges()
		ThemeManager.apply_mono_font(l2, 13, "bold")
		l2.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
		tv.add_child(l2)
		tile.add_child(tv)
		_preview_flow.add_child(tile)

func _update_count_label() -> void:
	if _stats_count_label == null or not has_node("/root/GlobalSettings"):
		return
	var active_count: int = GlobalSettings.range_settings.displayed_stats.value.size()
	var max_count := StatDefinitions.MAX_DISPLAYED_STATS
	_stats_count_label.text = "Active: %d / %d (Max %d)" % [active_count, max_count, max_count]
	if active_count >= max_count:
		_stats_count_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	else:
		_stats_count_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)

func _on_reset_to_defaults_pressed() -> void:
	if not has_node("/root/GlobalSettings"):
		return
	var default_stats = StatDefinitions.DEFAULT_ENABLED_STAT_IDS.duplicate()
	GlobalSettings.range_settings.displayed_stats.set_value(default_stats)
	GlobalSettings.save_settings()
	if _warning_banner != null:
		_warning_banner.visible = false
	_update_count_label()

	for stat_id in _checkboxes_by_stat_id:
		var cb: CheckButton = _checkboxes_by_stat_id[stat_id]
		if is_instance_valid(cb):
			cb.set_pressed_no_signal(default_stats.has(stat_id))
	_refresh_live_preview_strip()

func _unhandled_input(event: InputEvent) -> void:
	if not is_inside_tree() or not visible:
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		close()
		get_viewport().set_input_as_handled()
		return

	# Right Stick vertical scrolling
	if event is InputEventJoypadMotion and event.axis == JOY_AXIS_RIGHT_Y:
		if abs(event.axis_value) >= 0.2 and _scroll != null:
			_scroll.scroll_vertical += int(event.axis_value * 18.0)
			get_viewport().set_input_as_handled()
			return

	# Analog Triggers (LT / RT) for list page scrolling
	if event is InputEventJoypadMotion:
		var motion_ev = event as InputEventJoypadMotion
		if motion_ev.axis == JOY_AXIS_TRIGGER_LEFT and motion_ev.axis_value > 0.6 and _scroll != null:
			var page_h := int(max(_scroll.size.y * 0.7, 120.0))
			_scroll.scroll_vertical = max(0, _scroll.scroll_vertical - page_h)
			get_viewport().set_input_as_handled()
			return
		elif motion_ev.axis == JOY_AXIS_TRIGGER_RIGHT and motion_ev.axis_value > 0.6 and _scroll != null:
			var page_h := int(max(_scroll.size.y * 0.7, 120.0))
			_scroll.scroll_vertical += page_h
			get_viewport().set_input_as_handled()
			return

func close() -> void:
	if _focus_locked and has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(self, true)
	_focus_locked = false
	modal_closed.emit()
	var vp = get_viewport()
	if vp != null:
		vp.gui_release_focus()
	queue_free()
