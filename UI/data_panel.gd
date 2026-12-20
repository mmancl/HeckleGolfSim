extends PanelContainer
@export var label: String = "Label"
@export var data: String = "---"
@export var units: String = "units"

const DEFAULT_DATA_FONT_SIZE: int = 23
const DEFAULT_LABEL_FONT_SIZE: int = 12

var _accent_color: Color = Color("#38BDF8")
var _arrival_tween: Tween = null


func _ready() -> void:
	clip_contents = true
	_apply_glass_style()
	_apply_typography()
	_refresh_accent_color()
	set_label(label)
	set_data(data)
	set_units(units)
	if not resized.is_connected(_on_panel_resized):
		resized.connect(_on_panel_resized)


func _on_panel_resized() -> void:
	_adjust_label_font_size(label.to_upper())
	_adjust_data_font_size(data)


func _apply_glass_style() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.039, 0.071, 0.110, 0.88)
	style.border_color = Color(0.58, 0.64, 0.72, 0.16)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 8
	style.content_margin_top = 5
	style.content_margin_right = 8
	style.content_margin_bottom = 4
	# No shadow: clip_contents would crop it into a sharp-cornered rectangle.
	style.shadow_size = 0
	add_theme_stylebox_override("panel", style)


func _apply_typography() -> void:
	if has_node("VBoxContainer/Label"):
		var label_lbl: Label = $VBoxContainer/Label
		ThemeManager.apply_ui_font(label_lbl, DEFAULT_LABEL_FONT_SIZE, "bold")
		label_lbl.add_theme_color_override("font_color", Color("#CBD5E1"))
	if has_node("VBoxContainer/Data"):
		var data_lbl: Label = $VBoxContainer/Data
		ThemeManager.apply_mono_font(data_lbl, DEFAULT_DATA_FONT_SIZE, "bold")
		data_lbl.add_theme_color_override("font_color", Color("#F8FAFC"))
	if has_node("VBoxContainer/Units"):
		var units_lbl: Label = $VBoxContainer/Units
		ThemeManager.apply_ui_font(units_lbl, 11, "semibold")
		units_lbl.add_theme_color_override("font_color", Color("#94A3B8"))


func _refresh_accent_color() -> void:
	# Unified Obsidian-Glass card styling with consistent hairline border
	_accent_color = Color.TRANSPARENT
	queue_redraw()


func _draw() -> void:
	pass


func set_label(l: String) -> void:
	label = l
	_refresh_accent_color()
	if has_node("VBoxContainer/Label"):
		var label_lbl: Label = $VBoxContainer/Label
		var display_txt := l.to_upper()
		label_lbl.text = display_txt
		_adjust_label_font_size(display_txt)


func _adjust_label_font_size(val: String) -> void:
	if not has_node("VBoxContainer/Label"):
		return
	var label_lbl: Label = $VBoxContainer/Label
	var target_size: int = DEFAULT_LABEL_FONT_SIZE
	var str_len: int = val.length()

	if str_len >= 16:
		target_size = 10
	elif str_len >= 13:
		target_size = 11
	else:
		target_size = DEFAULT_LABEL_FONT_SIZE

	var font = label_lbl.get_theme_font("font")
	if font != null:
		var available_width: float = size.x - 18.0 if size.x > 36.0 else 82.0
		while target_size > 9:
			var text_w: float = font.get_string_size(val, HORIZONTAL_ALIGNMENT_CENTER, -1, target_size).x
			if text_w <= available_width:
				break
			target_size -= 1

	label_lbl.add_theme_font_size_override("font_size", target_size)


func set_data(value: String) -> void:
	var prev_data := data
	data = value
	if has_node("VBoxContainer/Data"):
		var data_lbl: Label = $VBoxContainer/Data
		data_lbl.text = value
		_adjust_data_font_size(value)
		_trigger_arrival_tint(data_lbl, prev_data, value)


func _trigger_arrival_tint(data_lbl: Label, prev_val: String, new_val: String) -> void:
	if data_lbl == null or not is_instance_valid(data_lbl) or not is_inside_tree():
		return
	if new_val == prev_val or new_val == "---" or new_val == "N/A" or new_val.is_empty():
		data_lbl.add_theme_color_override("font_color", Color("#F8FAFC"))
		return
	if _arrival_tween != null and _arrival_tween.is_valid():
		_arrival_tween.kill()
	var flash_col := _accent_color.lightened(0.35)
	data_lbl.add_theme_color_override("font_color", flash_col)
	_arrival_tween = data_lbl.create_tween()
	_arrival_tween.set_trans(Tween.TRANS_CUBIC)
	_arrival_tween.set_ease(Tween.EASE_OUT)
	_arrival_tween.tween_method(func(col: Color):
		if is_instance_valid(data_lbl):
			data_lbl.add_theme_color_override("font_color", col)
	, flash_col, Color("#F8FAFC"), 0.18)


func _adjust_data_font_size(val: String) -> void:
	if not has_node("VBoxContainer/Data"):
		return
	var data_lbl: Label = $VBoxContainer/Data
	var target_size: int = DEFAULT_DATA_FONT_SIZE
	var str_len: int = val.length()

	if str_len >= 10:
		target_size = 13
	elif str_len >= 8:
		target_size = 16
	elif str_len >= 6:
		target_size = 18
	else:
		target_size = DEFAULT_DATA_FONT_SIZE

	var font = data_lbl.get_theme_font("font")
	if font != null:
		var available_width: float = size.x - 16.0 if size.x > 30.0 else 84.0
		while target_size > 10:
			var text_w: float = font.get_string_size(val, HORIZONTAL_ALIGNMENT_CENTER, -1, target_size).x
			if text_w <= available_width:
				break
			target_size -= 1

	data_lbl.add_theme_font_size_override("font_size", target_size)


func set_units(u: String) -> void:
	if units == u and has_node("VBoxContainer/Units") and $VBoxContainer/Units.text == u:
		return
	units = u
	if has_node("VBoxContainer/Units"):
		$VBoxContainer/Units.text = units
