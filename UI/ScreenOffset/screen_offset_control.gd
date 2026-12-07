class_name ScreenOffsetControl
extends VBoxContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

## Reusable Screen Offset control widget.
## Contains a toggle button and expandable slider(s) (Left/Right) for lateral address offset.
## In Course Play mode (show_putter_slider = true, is_course_play = true),
## hides recenter button & percent text, and offers dual sliders (General & Putter).

signal offset_toggled(is_on: bool)
signal cancel_pressed

var style_button: Callable = Callable()
var is_course_play: bool = false:
	set(val):
		is_course_play = val
		if is_course_play and not show_putter_slider:
			show_putter_slider = true

var show_putter_slider: bool = false:
	set(val):
		if show_putter_slider == val:
			return
		show_putter_slider = val
		if _slider_container != null:
			_build_sliders_ui()

var external_top_neighbor: NodePath = NodePath()
var external_bottom_neighbor: NodePath = NodePath()

var _toggle_btn: Button = null
var _slider_container: VBoxContainer = null

# General / Standard slider
var _slider: HSlider = null
var _value_label: Label = null
var _center_btn: Button = null
var _general_header: Label = null

# Putter slider (used in Course Play)
var _putter_slider: HSlider = null
var _putter_value_label: Label = null
var _putter_center_btn: Button = null
var _putter_header: Label = null

var _updating_ui: bool = false
var _last_toggle_nudge_time: float = 0.0


func _init(p_show_putter_slider: bool = false) -> void:
	name = "ScreenOffsetControl"
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	show_putter_slider = p_show_putter_slider
	_build_ui()


func _ready() -> void:
	if _slider == null:
		_build_sliders_ui()
	_sync_from_manager()
	if Engine.has_singleton("ScreenOffsetManager") or has_node("/root/ScreenOffsetManager"):
		var som = get_node_or_null("/root/ScreenOffsetManager")
		if som != null and som.has_signal("offset_changed") and not som.offset_changed.is_connected(_on_manager_offset_changed):
			som.offset_changed.connect(_on_manager_offset_changed)


func _exit_tree() -> void:
	if has_node("/root/ScreenOffsetManager"):
		var som = get_node_or_null("/root/ScreenOffsetManager")
		if som != null and som.has_signal("offset_changed") and som.offset_changed.is_connected(_on_manager_offset_changed):
			som.offset_changed.disconnect(_on_manager_offset_changed)


func _build_ui() -> void:
	var on_cancel_input = func(event: InputEvent):
		if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B) or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
			if cancel_pressed.get_connections().size() > 0:
				cancel_pressed.emit()
				get_viewport().set_input_as_handled()

	# 1. Main Toggle Button
	_toggle_btn = Button.new()
	_toggle_btn.name = "ScreenOffsetToggleButton"
	_toggle_btn.text = "Screen Offset: OFF"
	_toggle_btn.tooltip_text = "Offset address camera for off-center golf bay hitting strips"
	_toggle_btn.custom_minimum_size = Vector2(180, 52)
	_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_nav_button_style(_toggle_btn, 8)
	_UIIcons.apply_button_icon(_toggle_btn, "sliders", 16, ThemeManager.COLOR_ACCENT_CYAN)
	_toggle_btn.pressed.connect(_on_toggle_pressed)
	_toggle_btn.gui_input.connect(_on_toggle_gui_input)
	_toggle_btn.gui_input.connect(on_cancel_input)
	add_child(_toggle_btn)

	# 2. Slider container (hidden when toggle is OFF)
	_slider_container = VBoxContainer.new()
	_slider_container.name = "SliderContainer"
	_slider_container.add_theme_constant_override("separation", 4)
	_slider_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_slider_container)

	_build_sliders_ui()


func _build_sliders_ui() -> void:
	if _slider_container == null:
		return

	for ch in _slider_container.get_children():
		_slider_container.remove_child(ch)
		ch.queue_free()

	_general_header = null
	_slider = null
	_value_label = null
	_center_btn = null
	_putter_header = null
	_putter_slider = null
	_putter_value_label = null
	_putter_center_btn = null

	var on_cancel_input = func(event: InputEvent):
		if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B) or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
			if cancel_pressed.get_connections().size() > 0:
				cancel_pressed.emit()
				get_viewport().set_input_as_handled()

	var slider_focus = StyleBoxFlat.new()
	slider_focus.draw_center = false
	slider_focus.border_color = Color(0.35, 0.82, 1.0, 0.95)
	slider_focus.border_width_left = 2
	slider_focus.border_width_top = 2
	slider_focus.border_width_right = 2
	slider_focus.border_width_bottom = 2
	slider_focus.corner_radius_top_left = 4
	slider_focus.corner_radius_top_right = 4
	slider_focus.corner_radius_bottom_right = 4
	slider_focus.corner_radius_bottom_left = 4

	# Optional Header for General Shots (when dual sliders shown)
	if show_putter_slider:
		_general_header = Label.new()
		_general_header.name = "GeneralHeader"
		_general_header.text = "GENERAL OFFSET"
		ThemeManager.apply_ui_font(_general_header, 11, "bold")
		_general_header.add_theme_color_override("font_color", Color("#94A3B8"))
		_slider_container.add_child(_general_header)

	# Standard Slider row with L / Slider / R
	var slider_row = HBoxContainer.new()
	slider_row.name = "GeneralSliderRow"
	slider_row.add_theme_constant_override("separation", 8)
	slider_row.alignment = BoxContainer.ALIGNMENT_CENTER
	slider_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider_container.add_child(slider_row)

	var l_lbl = Label.new()
	l_lbl.text = "L"
	ThemeManager.apply_mono_font(l_lbl, 12, "bold")
	l_lbl.add_theme_color_override("font_color", Color("#94A3B8"))
	slider_row.add_child(l_lbl)

	_slider = HSlider.new()
	_slider.name = "OffsetSlider"
	_slider.min_value = -1.0
	_slider.max_value = 1.0
	_slider.step = 0.05
	_slider.value = 0.0
	_slider.custom_minimum_size = Vector2(120, 44)
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_slider_style(_slider, 36, 100)
	_slider.value_changed.connect(_on_slider_value_changed)
	_slider.drag_ended.connect(_on_slider_drag_ended)
	_slider.add_theme_stylebox_override("focus", slider_focus)
	_slider.gui_input.connect(on_cancel_input)
	slider_row.add_child(_slider)

	var r_lbl = Label.new()
	r_lbl.text = "R"
	ThemeManager.apply_mono_font(r_lbl, 12, "bold")
	r_lbl.add_theme_color_override("font_color", Color("#94A3B8"))
	slider_row.add_child(r_lbl)

	# Details row for standard slider
	var info_row = HBoxContainer.new()
	info_row.name = "GeneralInfoRow"
	info_row.add_theme_constant_override("separation", 6)
	info_row.alignment = BoxContainer.ALIGNMENT_CENTER
	info_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider_container.add_child(info_row)

	_value_label = Label.new()
	_value_label.name = "GeneralValueLabel"
	_value_label.text = "Center"
	ThemeManager.apply_mono_font(_value_label, 12, "medium")
	_value_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_row.add_child(_value_label)

	_center_btn = Button.new()
	_center_btn.name = "CenterButton"
	_center_btn.text = "Center"
	_center_btn.custom_minimum_size = Vector2(88, 36)
	ThemeManager.apply_nav_button_style(_center_btn, 8)
	_center_btn.add_theme_font_size_override("font_size", 12)
	_UIIcons.apply_button_icon(_center_btn, "refresh", 14, ThemeManager.COLOR_TEXT_SECONDARY)
	_center_btn.pressed.connect(_on_center_pressed)
	_center_btn.gui_input.connect(on_cancel_input)
	info_row.add_child(_center_btn)

	# Putter slider (used in Course Play)
	if show_putter_slider:
		_putter_header = Label.new()
		_putter_header.name = "PutterHeader"
		_putter_header.text = "PUTTER OFFSET"
		ThemeManager.apply_ui_font(_putter_header, 11, "bold")
		_putter_header.add_theme_color_override("font_color", Color("#94A3B8"))
		_slider_container.add_child(_putter_header)

		var putter_row = HBoxContainer.new()
		putter_row.name = "PutterSliderRow"
		putter_row.add_theme_constant_override("separation", 8)
		putter_row.alignment = BoxContainer.ALIGNMENT_CENTER
		putter_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_slider_container.add_child(putter_row)

		var p_l_lbl = Label.new()
		p_l_lbl.text = "L"
		ThemeManager.apply_mono_font(p_l_lbl, 12, "bold")
		p_l_lbl.add_theme_color_override("font_color", Color("#94A3B8"))
		putter_row.add_child(p_l_lbl)

		_putter_slider = HSlider.new()
		_putter_slider.name = "PutterOffsetSlider"
		_putter_slider.min_value = -1.0
		_putter_slider.max_value = 1.0
		_putter_slider.step = 0.05
		_putter_slider.value = 0.0
		_putter_slider.custom_minimum_size = Vector2(120, 44)
		_putter_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_putter_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ThemeManager.apply_slider_style(_putter_slider, 36, 100)
		_putter_slider.value_changed.connect(_on_putter_slider_value_changed)
		_putter_slider.drag_ended.connect(_on_slider_drag_ended)
		_putter_slider.add_theme_stylebox_override("focus", slider_focus)
		_putter_slider.gui_input.connect(on_cancel_input)
		putter_row.add_child(_putter_slider)

		var p_r_lbl = Label.new()
		p_r_lbl.text = "R"
		ThemeManager.apply_mono_font(p_r_lbl, 12, "bold")
		p_r_lbl.add_theme_color_override("font_color", Color("#94A3B8"))
		putter_row.add_child(p_r_lbl)

		var p_info_row = HBoxContainer.new()
		p_info_row.name = "PutterInfoRow"
		p_info_row.add_theme_constant_override("separation", 6)
		p_info_row.alignment = BoxContainer.ALIGNMENT_CENTER
		p_info_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_slider_container.add_child(p_info_row)

		_putter_value_label = Label.new()
		_putter_value_label.name = "PutterValueLabel"
		_putter_value_label.text = "Center"
		ThemeManager.apply_mono_font(_putter_value_label, 12, "medium")
		_putter_value_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		_putter_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p_info_row.add_child(_putter_value_label)

		_putter_center_btn = Button.new()
		_putter_center_btn.name = "PutterCenterButton"
		_putter_center_btn.text = "Center"
		_putter_center_btn.custom_minimum_size = Vector2(88, 36)
		ThemeManager.apply_nav_button_style(_putter_center_btn, 8)
		_putter_center_btn.add_theme_font_size_override("font_size", 12)
		_UIIcons.apply_button_icon(_putter_center_btn, "refresh", 14, ThemeManager.COLOR_TEXT_SECONDARY)
		_putter_center_btn.pressed.connect(_on_putter_center_pressed)
		_putter_center_btn.gui_input.connect(on_cancel_input)
		p_info_row.add_child(_putter_center_btn)

	if is_inside_tree():
		_sync_from_manager()


static func _get_global_settings(node: Node = null) -> Node:
	if Engine.has_singleton("GlobalSettings"):
		return Engine.get_singleton("GlobalSettings")
	if node != null and node.has_node("/root/GlobalSettings"):
		return node.get_node("/root/GlobalSettings")
	var main_loop = Engine.get_main_loop()
	if main_loop is SceneTree and main_loop.root != null and main_loop.root.has_node("GlobalSettings"):
		return main_loop.root.get_node("GlobalSettings")
	return null


func _on_toggle_pressed() -> void:
	var gs = _get_global_settings(self)
	if gs == null:
		return
	var current_on: bool = gs.range_settings.screen_offset_enabled.value
	var new_on = not current_on
	if has_node("/root/ScreenOffsetManager"):
		get_node("/root/ScreenOffsetManager").set_enabled(new_on)
	else:
		gs.range_settings.screen_offset_enabled.value = new_on
		gs.save_settings()
	_sync_from_manager()


func _on_toggle_gui_input(event: InputEvent) -> void:
	if not event.is_pressed():
		return
	var is_left: bool = event.is_action_pressed("ui_left") or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_DPAD_LEFT)
	var is_right: bool = event.is_action_pressed("ui_right") or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_DPAD_RIGHT)
	if not is_left and not is_right and event is InputEventJoypadMotion and abs(event.axis_value) >= 0.5 and event.axis == JOY_AXIS_LEFT_X:
		var now := Time.get_ticks_msec() / 1000.0
		if (now - _last_toggle_nudge_time) >= 0.2:
			_last_toggle_nudge_time = now
			is_left = event.axis_value < 0.0
			is_right = event.axis_value > 0.0

	if is_left or is_right:
		var gs = _get_global_settings(self)
		var rs = gs.range_settings if gs != null else null
		if rs != null:
			if not rs.screen_offset_enabled.value:
				if has_node("/root/ScreenOffsetManager"):
					get_node("/root/ScreenOffsetManager").set_enabled(true)
				else:
					rs.screen_offset_enabled.value = true
					if gs != null:
						gs.save_settings()
				_sync_from_manager()
			var delta := -0.05 if is_left else 0.05
			var cur_val: float = _slider.value if _slider != null else rs.screen_offset_value.value
			var new_val = clampf(cur_val + delta, -1.0, 1.0)
			if _slider != null:
				_slider.value = new_val
			_on_slider_value_changed(new_val)
			if gs != null:
				gs.save_settings()
			get_viewport().set_input_as_handled()


func _on_slider_value_changed(val: float) -> void:
	if _updating_ui:
		return
	if is_zero_approx(val) or absf(val) < 0.01:
		val = 0.0
		if _slider != null:
			_slider.set_value_no_signal(0.0)
	_update_value_label(val)
	if has_node("/root/ScreenOffsetManager"):
		var som = get_node("/root/ScreenOffsetManager")
		if not show_putter_slider and som.is_putter_active():
			som.set_putter_value(val, true)
		else:
			som.set_value(val, true)


func _on_putter_slider_value_changed(val: float) -> void:
	if _updating_ui:
		return
	if is_zero_approx(val) or absf(val) < 0.01:
		val = 0.0
		if _putter_slider != null:
			_putter_slider.set_value_no_signal(0.0)
	_update_putter_value_label(val)
	if has_node("/root/ScreenOffsetManager"):
		get_node("/root/ScreenOffsetManager").set_putter_value(val, true)


func _on_slider_drag_ended(_val_changed: bool) -> void:
	var gs = _get_global_settings(self)
	if gs != null:
		gs.save_settings()


func _on_center_pressed() -> void:
	if _slider != null:
		_slider.value = 0.0
	_update_value_label(0.0)
	if has_node("/root/ScreenOffsetManager"):
		var som = get_node("/root/ScreenOffsetManager")
		if not show_putter_slider and som.is_putter_active():
			som.set_putter_value(0.0, false)
		else:
			som.set_value(0.0, false)
	else:
		var gs = _get_global_settings(self)
		if gs != null:
			gs.range_settings.screen_offset_value.value = 0.0
			gs.save_settings()


func _on_putter_center_pressed() -> void:
	if _putter_slider != null:
		_putter_slider.value = 0.0
	_update_putter_value_label(0.0)
	if has_node("/root/ScreenOffsetManager"):
		get_node("/root/ScreenOffsetManager").set_putter_value(0.0, false)
	else:
		var gs = _get_global_settings(self)
		if gs != null:
			var rs = gs.range_settings
			if "screen_offset_putter_value" in rs:
				rs.screen_offset_putter_value.value = 0.0
			gs.save_settings()


func _on_manager_offset_changed(_val: float) -> void:
	_sync_from_manager()


func _sync_from_manager() -> void:
	if not is_inside_tree():
		return
	var gs = _get_global_settings(self)
	if gs == null:
		return
	_updating_ui = true
	var rs = gs.range_settings
	var is_on: bool = rs.screen_offset_enabled.value
	var val: float = rs.screen_offset_value.value
	var p_val: float = rs.screen_offset_putter_value.value if "screen_offset_putter_value" in rs else 0.0
	var som = get_node_or_null("/root/ScreenOffsetManager") if has_node("/root/ScreenOffsetManager") else null
	var putter_mode: bool = (som != null and som.is_putter_active())

	if _toggle_btn != null:
		_toggle_btn.text = "Screen Offset: ON" if is_on else "Screen Offset: OFF"
		if style_button.is_valid():
			style_button.call(_toggle_btn, is_on)
		_UIIcons.apply_button_icon(_toggle_btn, "sliders", 16, ThemeManager.COLOR_ACCENT_EMERALD if is_on else ThemeManager.COLOR_TEXT_SECONDARY)

	if _slider_container != null:
		_slider_container.visible = is_on

	var displayed_val: float = p_val if (not show_putter_slider and putter_mode) else val
	if _slider != null:
		_slider.value = displayed_val

	if _putter_slider != null:
		_putter_slider.value = p_val

	_update_value_label(displayed_val)
	_update_putter_value_label(p_val)
	_updating_ui = false

	# Wire internal focus navigation
	if is_on and _slider != null and _toggle_btn != null:
		_toggle_btn.focus_neighbor_bottom = _slider.get_path()
		_slider.focus_neighbor_top = _toggle_btn.get_path()
		if _center_btn != null:
			_slider.focus_neighbor_bottom = _center_btn.get_path()
			_center_btn.focus_neighbor_top = _slider.get_path()
			if _putter_slider != null:
				_center_btn.focus_neighbor_bottom = _putter_slider.get_path()
				_putter_slider.focus_neighbor_top = _center_btn.get_path()
				if _putter_center_btn != null:
					_putter_slider.focus_neighbor_bottom = _putter_center_btn.get_path()
					_putter_center_btn.focus_neighbor_top = _putter_slider.get_path()
		elif _putter_slider != null:
			_slider.focus_neighbor_bottom = _putter_slider.get_path()
			_putter_slider.focus_neighbor_top = _slider.get_path()
			if _putter_center_btn != null:
				_putter_slider.focus_neighbor_bottom = _putter_center_btn.get_path()
				_putter_center_btn.focus_neighbor_top = _putter_slider.get_path()

	_update_external_focus_wiring()
	emit_signal("offset_toggled", is_on)


func _update_value_label(val: float) -> void:
	if _value_label == null:
		return
	if absf(val) < 0.02:
		_value_label.text = "Center"
	elif val < 0.0:
		_value_label.text = "Left %d%%" % int(round(absf(val) * 100.0))
	else:
		_value_label.text = "Right %d%%" % int(round(val * 100.0))


func _update_putter_value_label(val: float) -> void:
	if _putter_value_label == null:
		return
	if absf(val) < 0.02:
		_putter_value_label.text = "Center"
	elif val < 0.0:
		_putter_value_label.text = "Left %d%%" % int(round(absf(val) * 100.0))
	else:
		_putter_value_label.text = "Right %d%%" % int(round(val * 100.0))


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B) or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		if cancel_pressed.get_connections().size() > 0:
			cancel_pressed.emit()
			get_viewport().set_input_as_handled()


func set_external_focus_neighbors(top_path: NodePath, bottom_path: NodePath) -> void:
	external_top_neighbor = top_path
	external_bottom_neighbor = bottom_path
	_update_external_focus_wiring()


func get_bottom_focusable() -> Control:
	var gs = _get_global_settings(self)
	var is_on: bool = (gs != null and gs.range_settings.screen_offset_enabled.value)
	if is_on:
		if show_putter_slider and _putter_center_btn != null and _putter_center_btn.is_visible_in_tree():
			return _putter_center_btn
		if _center_btn != null and _center_btn.is_visible_in_tree():
			return _center_btn
		if _slider != null and _slider.is_visible_in_tree():
			return _slider
	if _toggle_btn != null and _toggle_btn.is_visible_in_tree():
		return _toggle_btn
	return self


func _update_external_focus_wiring() -> void:
	if _toggle_btn != null and not external_top_neighbor.is_empty():
		_toggle_btn.focus_neighbor_top = external_top_neighbor

	var gs = _get_global_settings(self)
	var is_on: bool = (gs != null and gs.range_settings.screen_offset_enabled.value)

	if not external_bottom_neighbor.is_empty():
		if is_on:
			var bottom_btn: Control = _center_btn
			if show_putter_slider and _putter_center_btn != null and _putter_center_btn.visible:
				bottom_btn = _putter_center_btn
			if bottom_btn != null:
				bottom_btn.focus_neighbor_bottom = external_bottom_neighbor
		else:
			if _toggle_btn != null:
				_toggle_btn.focus_neighbor_bottom = external_bottom_neighbor


func get_focusables() -> Array[Control]:
	var result: Array[Control] = []
	if _toggle_btn != null and _toggle_btn.visible:
		result.append(_toggle_btn)
	if _slider_container != null and _slider_container.visible:
		if _slider != null and _slider.visible:
			result.append(_slider)
		if _center_btn != null and _center_btn.visible:
			result.append(_center_btn)
		if _putter_slider != null and _putter_slider.visible:
			result.append(_putter_slider)
		if _putter_center_btn != null and _putter_center_btn.visible:
			result.append(_putter_center_btn)
	return result


## Static helper for Minigames: creates a compact launcher button and a popup panel containing ScreenOffsetControl
static func create_minigame_launcher(host: Node, ctrl_hbox: HBoxContainer, apply_style_fn: Callable) -> Button:
	var launcher_btn = Button.new()
	launcher_btn.name = "ScreenOffsetLauncherButton"
	launcher_btn.text = "Offset"
	launcher_btn.custom_minimum_size = Vector2(108, 52)
	launcher_btn.add_theme_font_size_override("font_size", 15)
	if apply_style_fn.is_valid():
		apply_style_fn.call(launcher_btn, Color(0.20, 0.25, 0.35), Color(0.28, 0.35, 0.48))
	else:
		ThemeManager.apply_nav_button_style(launcher_btn, 8)
	_UIIcons.apply_button_icon(launcher_btn, "sliders", 16, ThemeManager.COLOR_ACCENT_CYAN)
	ctrl_hbox.add_child(launcher_btn)

	# Find canvas or root control to attach floating popup panel
	var parent_canvas: Node = host
	for ch in host.get_children():
		if ch is CanvasLayer:
			parent_canvas = ch
			break

	var popup_panel = PanelContainer.new()
	popup_panel.name = "ScreenOffsetPopupPanel"
	popup_panel.visible = false
	popup_panel.custom_minimum_size = Vector2(260, 160)
	ThemeManager.apply_broadcast_card_style(popup_panel, ThemeManager.COLOR_ACCENT_CYAN, true, 12, 0)

	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	popup_panel.add_child(margin)

	var content_vbox = VBoxContainer.new()
	content_vbox.add_theme_constant_override("separation", 8)
	margin.add_child(content_vbox)

	# Header with title and close button
	var header_hbox = HBoxContainer.new()
	header_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_vbox.add_child(header_hbox)

	var title_lbl = Label.new()
	title_lbl.text = "SCREEN OFFSET"
	ThemeManager.apply_ui_font(title_lbl, 12, "bold")
	title_lbl.add_theme_color_override("font_color", Color("#94A3B8"))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_hbox.add_child(title_lbl)

	var close_btn = Button.new()
	close_btn.name = "ScreenOffsetCloseButton"
	close_btn.text = ""
	close_btn.custom_minimum_size = Vector2(36, 36)
	close_btn.tooltip_text = "Close (B / Esc)"
	if apply_style_fn.is_valid():
		apply_style_fn.call(close_btn, Color(0.28, 0.16, 0.16), Color(0.42, 0.22, 0.22))
	else:
		ThemeManager.apply_icon_button_style(close_btn, 999, 6)
	_UIIcons.apply_button_icon(close_btn, "close", 14, ThemeManager.COLOR_TEXT_SECONDARY)
	header_hbox.add_child(close_btn)

	var so_ctrl = new()
	so_ctrl.style_button = func(btn: Button, is_on: bool):
		if apply_style_fn.is_valid():
			if is_on:
				apply_style_fn.call(btn, Color(0.18, 0.45, 0.65), Color(0.25, 0.58, 0.82))
			else:
				apply_style_fn.call(btn, Color(0.20, 0.25, 0.35), Color(0.28, 0.35, 0.48))
	content_vbox.add_child(so_ctrl)

	parent_canvas.add_child(popup_panel)

	# Style center button with host button styling if available
	if apply_style_fn.is_valid() and so_ctrl._center_btn != null:
		apply_style_fn.call(so_ctrl._center_btn, Color(0.20, 0.25, 0.35), Color(0.28, 0.35, 0.48))

	var close_popup = func():
		if popup_panel.visible:
			popup_panel.visible = false
			launcher_btn.text = "Offset"
			launcher_btn.focus_neighbor_top = NodePath()
			launcher_btn.grab_focus()

	close_btn.pressed.connect(close_popup)
	so_ctrl.cancel_pressed.connect(close_popup)

	# Direct cancel input on popup panel
	popup_panel.gui_input.connect(func(event: InputEvent):
		if event.is_action_pressed("ui_cancel") or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B) or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
			close_popup.call()
			popup_panel.get_viewport().set_input_as_handled()
	)

	# External focus navigation wiring
	var wire_nav = func():
		if close_btn.is_inside_tree() and launcher_btn.is_inside_tree() and so_ctrl.is_inside_tree() and so_ctrl._toggle_btn != null and so_ctrl._toggle_btn.is_inside_tree():
			so_ctrl.set_external_focus_neighbors(close_btn.get_path(), launcher_btn.get_path())
			close_btn.focus_neighbor_bottom = so_ctrl._toggle_btn.get_path()
			close_btn.focus_neighbor_top = launcher_btn.get_path()
	wire_nav.call_deferred()

	if so_ctrl.has_signal("offset_toggled"):
		so_ctrl.offset_toggled.connect(func(_on: bool):
			so_ctrl._update_external_focus_wiring()
			if popup_panel.visible:
				launcher_btn.focus_neighbor_top = so_ctrl.get_bottom_focusable().get_path()
		)

	# Position popup above launcher button and handle open/close
	launcher_btn.pressed.connect(func():
		var sl = host.get("_settings_layer")
		if sl != null and is_instance_valid(sl):
			return
		popup_panel.visible = not popup_panel.visible
		if popup_panel.visible:
			var btn_rect = launcher_btn.get_global_rect()
			var popup_height = popup_panel.size.y if popup_panel.size.y > 0 else 180.0
			popup_panel.position = Vector2(
				clampf(btn_rect.position.x - 70, 10, host.get_viewport().get_visible_rect().size.x - 270),
				btn_rect.position.y - popup_height - 10
			)
			launcher_btn.text = "Offset: OPEN"
			wire_nav.call()
			so_ctrl._update_external_focus_wiring()
			launcher_btn.focus_neighbor_top = so_ctrl.get_bottom_focusable().get_path()

			# Transfer focus into popup
			var is_on = false
			var gs = _get_global_settings(host)
			if gs != null and "range_settings" in gs and "screen_offset_enabled" in gs.range_settings:
				is_on = gs.range_settings.screen_offset_enabled.value
			if is_on and so_ctrl._slider != null and so_ctrl._slider.is_visible_in_tree():
				so_ctrl._slider.grab_focus()
			elif so_ctrl._toggle_btn != null:
				so_ctrl._toggle_btn.grab_focus()
		else:
			launcher_btn.text = "Offset"
			launcher_btn.focus_neighbor_top = NodePath()
	)

	return launcher_btn
