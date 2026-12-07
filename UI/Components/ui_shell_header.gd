class_name UIShellHeader
extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

## Standard 64px Sports Broadcast floating glass header with Back CTA, Display Title, and right Actions slot.

signal back_pressed

var back_button: Button
var title_label: Label
var subtitle_label: Label
var center_box: HBoxContainer
var actions_box: HBoxContainer


func _init() -> void:
	custom_minimum_size = Vector2(0, 64)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = Color(0.055, 0.088, 0.135, 0.92)
	bar_style.border_color = Color(0.58, 0.64, 0.72, 0.18)
	bar_style.set_border_width_all(1)
	bar_style.set_corner_radius_all(12)
	bar_style.content_margin_left = 14
	bar_style.content_margin_right = 14
	bar_style.content_margin_top = 8
	bar_style.content_margin_bottom = 8
	bar_style.shadow_color = Color(0, 0, 0, 0.35)
	bar_style.shadow_size = 8
	add_theme_stylebox_override("panel", bar_style)

	var root_hbox := HBoxContainer.new()
	root_hbox.name = "HeaderHBox"
	root_hbox.add_theme_constant_override("separation", 16)
	root_hbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(root_hbox)

	back_button = Button.new()
	back_button.name = "BackButton"
	back_button.text = "BACK"
	back_button.focus_mode = Control.FOCUS_ALL
	back_button.custom_minimum_size = Vector2(104, 44)
	ThemeManager.apply_nav_button_style(back_button, 999)
	_UIIcons.apply_button_icon(back_button, "arrow_left", 18, Color("#E2E8F0"))
	back_button.pressed.connect(func(): back_pressed.emit())
	root_hbox.add_child(back_button)

	var title_vbox := VBoxContainer.new()
	title_vbox.name = "TitleVBox"
	title_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	title_vbox.add_theme_constant_override("separation", 0)
	root_hbox.add_child(title_vbox)

	title_label = Label.new()
	title_label.name = "TitleLabel"
	title_label.text = "SCREEN TITLE"
	ThemeManager.apply_display_font(title_label, 28, "bold")
	title_label.add_theme_color_override("font_color", Color("#F8FAFC"))
	title_vbox.add_child(title_label)

	subtitle_label = Label.new()
	subtitle_label.name = "SubtitleLabel"
	subtitle_label.visible = false
	ThemeManager.apply_ui_font(subtitle_label, 12, "semibold")
	subtitle_label.add_theme_color_override("font_color", Color("#94A3B8"))
	title_vbox.add_child(subtitle_label)

	center_box = HBoxContainer.new()
	center_box.name = "CenterBox"
	center_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 10)
	root_hbox.add_child(center_box)

	actions_box = HBoxContainer.new()
	actions_box.name = "ActionsBox"
	actions_box.alignment = BoxContainer.ALIGNMENT_END
	actions_box.add_theme_constant_override("separation", 10)
	root_hbox.add_child(actions_box)


func configure(title_text: String, subtitle_text: String = "", back_text: String = "BACK", show_back: bool = true) -> void:
	title_label.text = title_text
	back_button.text = back_text
	back_button.visible = show_back
	if not subtitle_text.is_empty():
		subtitle_label.text = subtitle_text
		subtitle_label.visible = true
	else:
		subtitle_label.visible = false
