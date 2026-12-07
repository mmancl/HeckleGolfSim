class_name UITabPills
extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

## Segmented Obsidian-Slate pill selector with vector icons, controller focus wrapping, and accent states.

signal tab_selected(tab_id: String)

var _hbox: HBoxContainer
var _tab_buttons: Dictionary = {}
var _tab_order: Array[String] = []
var _active_tab_id: String = ""
var _accent_color: Color = Color("#10B981")


func _init() -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.039, 0.063, 0.098, 0.94)
	track.border_color = Color(0.58, 0.64, 0.72, 0.18)
	track.set_border_width_all(1)
	track.set_corner_radius_all(999)
	track.content_margin_left = 5
	track.content_margin_right = 5
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	add_theme_stylebox_override("panel", track)

	_hbox = HBoxContainer.new()
	_hbox.name = "TabsHBox"
	_hbox.add_theme_constant_override("separation", 4)
	add_child(_hbox)


func set_accent_color(color: Color) -> void:
	_accent_color = color
	_refresh_styles()


func set_tabs(defs: Array, initial_tab_id: String = "") -> void:
	for child in _hbox.get_children():
		child.queue_free()
	_tab_buttons.clear()
	_tab_order.clear()

	for def in defs:
		var tid := ""
		var label := ""
		var icon_id := ""
		if def is Dictionary:
			tid = str(def.get("id", ""))
			label = str(def.get("label", tid))
			icon_id = str(def.get("icon", ""))
		else:
			tid = str(def)
			label = tid
		if tid.is_empty():
			continue

		var btn := Button.new()
		btn.name = "Tab_" + tid.capitalize().replace(" ", "")
		btn.text = label
		btn.focus_mode = Control.FOCUS_ALL
		btn.custom_minimum_size = Vector2(0, 42)
		if not icon_id.is_empty():
			_UIIcons.apply_button_icon(btn, icon_id, 16, Color("#CBD5E1"))
		btn.pressed.connect(func(): select_tab(tid, true))
		_hbox.add_child(btn)
		_tab_buttons[tid] = btn
		_tab_order.append(tid)

	_wire_focus_neighbors()

	if not initial_tab_id.is_empty() and _tab_buttons.has(initial_tab_id):
		_active_tab_id = initial_tab_id
	elif not _tab_order.is_empty():
		_active_tab_id = _tab_order[0]
	_refresh_styles()


func select_tab(tab_id: String, emit: bool = true) -> void:
	if not _tab_buttons.has(tab_id):
		return
	_active_tab_id = tab_id
	_refresh_styles()
	if emit:
		tab_selected.emit(tab_id)


func get_active_tab() -> String:
	return _active_tab_id


func get_tab_button(tab_id: String) -> Button:
	return _tab_buttons.get(tab_id, null) as Button


func _wire_focus_neighbors() -> void:
	for i in range(_tab_order.size()):
		var btn: Button = _tab_buttons[_tab_order[i]]
		var prev_idx := (_tab_order.size() + i - 1) % _tab_order.size()
		var next_idx := (i + 1) % _tab_order.size()
		btn.focus_neighbor_left = btn.get_path_to(_tab_buttons[_tab_order[prev_idx]])
		btn.focus_neighbor_right = btn.get_path_to(_tab_buttons[_tab_order[next_idx]])


func _refresh_styles() -> void:
	for tid in _tab_order:
		var btn: Button = _tab_buttons[tid]
		var is_active := (tid == _active_tab_id)
		ThemeManager.apply_pill_tab_style(btn, is_active, _accent_color)
		if is_active:
			btn.add_theme_color_override("icon_normal_color", Color("#070C12") if _accent_color.get_luminance() > 0.45 else Color("#F8FAFC"))
			btn.add_theme_color_override("icon_hover_color", Color("#070C12") if _accent_color.get_luminance() > 0.45 else Color("#F8FAFC"))
		else:
			btn.add_theme_color_override("icon_normal_color", Color("#94A3B8"))
			btn.add_theme_color_override("icon_hover_color", Color("#F8FAFC"))
