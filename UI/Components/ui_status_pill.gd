class_name UIStatusPill
extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

## Compact Obsidian-Glass badge chip with optional animated/colored LED dot and vector icon.

var _hbox: HBoxContainer
var _led_panel: Panel
var _icon_rect: TextureRect
var _label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hbox = HBoxContainer.new()
	_hbox.name = "PillHBox"
	_hbox.add_theme_constant_override("separation", 7)
	_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_hbox)

	_led_panel = Panel.new()
	_led_panel.name = "LedDot"
	_led_panel.custom_minimum_size = Vector2(8, 8)
	_led_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_led_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hbox.add_child(_led_panel)

	_icon_rect = TextureRect.new()
	_icon_rect.name = "PillIcon"
	_icon_rect.custom_minimum_size = Vector2(16, 16)
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_rect.visible = false
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hbox.add_child(_icon_rect)

	_label = Label.new()
	_label.name = "PillLabel"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hbox.add_child(_label)

	set_status("READY", Color("#10B981"), true, "")


func set_status(text_val: String, accent_color: Color = Color("#10B981"), show_led: bool = true, icon_id: String = "", use_mono: bool = false) -> void:
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.055, 0.095, 0.145, 0.90)
	panel_style.border_color = Color(accent_color.r, accent_color.g, accent_color.b, 0.45)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(999)
	panel_style.content_margin_left = 12
	panel_style.content_margin_right = 12
	panel_style.content_margin_top = 5
	panel_style.content_margin_bottom = 5
	add_theme_stylebox_override("panel", panel_style)

	_led_panel.visible = show_led
	if show_led:
		var led_style := StyleBoxFlat.new()
		led_style.bg_color = accent_color
		led_style.set_corner_radius_all(99)
		_led_panel.add_theme_stylebox_override("panel", led_style)

	if not icon_id.is_empty():
		_icon_rect.texture = _UIIcons.get_icon(icon_id, 24)
		_icon_rect.modulate = accent_color
		_icon_rect.visible = true
	else:
		_icon_rect.visible = false

	_label.text = text_val
	_label.add_theme_color_override("font_color", Color("#F8FAFC"))
	_label.add_theme_font_size_override("font_size", 13)
	if use_mono:
		ThemeManager.apply_mono_font(_label, 13, "bold")
	else:
		ThemeManager.apply_ui_font(_label, 13, "semibold")
