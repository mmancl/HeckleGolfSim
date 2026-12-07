class_name UIHeroBannerCard
extends Button

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")

## Photographic broadcast banner card with bottom directional gradient scrim (UH6),
## top rim accent, category badge, vector icon circle, Display title, and hover choreography.

var _photo_rect: TextureRect
var _scrim_rect: TextureRect
var _top_accent: ColorRect
var _tag_panel: PanelContainer
var _tag_label: Label
var _icon_badge: PanelContainer
var _icon_rect: TextureRect
var _title_label: Label
var _subtitle_label: Label
var _accent_color: Color = Color("#10B981")


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	text = ""
	custom_minimum_size = Vector2(220, 148)

	_apply_card_styles()

	_photo_rect = TextureRect.new()
	_photo_rect.name = "PhotoRect"
	_photo_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_photo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_photo_rect.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_photo_rect)

	_scrim_rect = TextureRect.new()
	_scrim_rect.name = "ScrimRect"
	_scrim_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_scrim_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_scrim_rect.texture = ThemeManager.create_vertical_scrim_texture(0.18, 0.48, 0.92)
	_scrim_rect.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_scrim_rect)

	_top_accent = ColorRect.new()
	_top_accent.name = "TopAccent"
	_top_accent.color = _accent_color
	_top_accent.anchor_right = 1.0
	_top_accent.offset_bottom = 3.0
	_top_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top_accent)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_PASS
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_PASS
	vbox.add_child(top_row)

	_tag_panel = PanelContainer.new()
	_tag_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	_tag_panel.visible = false
	var tag_style := StyleBoxFlat.new()
	tag_style.bg_color = Color(0.04, 0.07, 0.11, 0.80)
	tag_style.border_color = Color(0.58, 0.64, 0.72, 0.25)
	tag_style.set_border_width_all(1)
	tag_style.set_corner_radius_all(6)
	tag_style.content_margin_left = 8
	tag_style.content_margin_right = 8
	tag_style.content_margin_top = 3
	tag_style.content_margin_bottom = 3
	_tag_panel.add_theme_stylebox_override("panel", tag_style)
	top_row.add_child(_tag_panel)

	_tag_label = Label.new()
	ThemeManager.apply_ui_font(_tag_label, 11, "bold")
	_tag_label.add_theme_color_override("font_color", Color("#E2E8F0"))
	_tag_panel.add_child(_tag_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_PASS
	top_row.add_child(spacer)

	_icon_badge = PanelContainer.new()
	_icon_badge.custom_minimum_size = Vector2(36, 36)
	_icon_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	var ib_style := StyleBoxFlat.new()
	ib_style.bg_color = Color(0.06, 0.10, 0.15, 0.82)
	ib_style.border_color = Color(1, 1, 1, 0.18)
	ib_style.set_border_width_all(1)
	ib_style.set_corner_radius_all(99)
	ib_style.content_margin_left = 8
	ib_style.content_margin_right = 8
	ib_style.content_margin_top = 8
	ib_style.content_margin_bottom = 8
	_icon_badge.add_theme_stylebox_override("panel", ib_style)
	top_row.add_child(_icon_badge)

	_icon_rect = _UIIcons.create_icon_rect("flag_pin", 20, _accent_color)
	_icon_badge.add_child(_icon_rect)

	var bottom_spacer := Control.new()
	bottom_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_PASS
	vbox.add_child(bottom_spacer)

	_title_label = Label.new()
	_title_label.name = "HeroTitle"
	_title_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_display_font(_title_label, 25, "bold")
	_title_label.add_theme_color_override("font_color", Color("#F8FAFC"))
	vbox.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.name = "HeroSubtitle"
	_subtitle_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_subtitle_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_ui_font(_subtitle_label, 13, "regular")
	_subtitle_label.add_theme_color_override("font_color", Color("#CBD5E1"))
	vbox.add_child(_subtitle_label)

	_UIMotion.bind_card_hover(self)


func configure(title_text: String, subtitle_text: String, photo_path: String, icon_id: String, accent_color: Color = Color("#10B981"), category_tag: String = "") -> void:
	_accent_color = accent_color
	_top_accent.color = accent_color
	_title_label.text = title_text
	_subtitle_label.text = subtitle_text
	_subtitle_label.visible = not subtitle_text.is_empty()

	if not photo_path.is_empty() and ResourceLoader.exists(photo_path):
		_photo_rect.texture = load(photo_path)

	if not icon_id.is_empty():
		_icon_rect.texture = _UIIcons.get_icon(icon_id, 24)
		_icon_rect.modulate = accent_color
		_icon_badge.visible = true
	else:
		_icon_badge.visible = false

	if not category_tag.is_empty():
		_tag_label.text = category_tag
		_tag_panel.visible = true
	else:
		_tag_panel.visible = false

	_apply_card_styles()


func _apply_card_styles() -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.075, 0.118, 0.175, 0.96)
	normal.border_color = Color(0.58, 0.64, 0.72, 0.22)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(12)
	normal.shadow_color = Color(0, 0, 0, 0.36)
	normal.shadow_size = 8

	var hover := normal.duplicate()
	hover.border_color = Color(_accent_color.r, _accent_color.g, _accent_color.b, 0.85)
	hover.set_border_width_all(2)

	var pressed := hover.duplicate()
	pressed.bg_color = Color(0.05, 0.08, 0.13, 0.98)

	var focus := hover.duplicate()
	focus.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus.set_border_width_all(2)

	add_theme_stylebox_override("normal", normal)
	add_theme_stylebox_override("hover", hover)
	add_theme_stylebox_override("pressed", pressed)
	add_theme_stylebox_override("focus", focus)
