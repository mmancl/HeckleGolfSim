class_name BudgetPausedBanner
extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

## Reusable UI banner displayed when the cloud budget circuit-breaker is active.
## Automatically connects to CloudAuth and updates visibility and friendly messaging.

const DEFAULT_BUDGET_MSG := "Multiplayer is temporarily paused for the remainder of the month as the developer's monthly budget has been reached, sorry for the inconvenience."

@export var show_subtitle: bool = true

var _message_label: Label
var _subtitle_label: Label
var _header_label: Label


func _init() -> void:
	custom_minimum_size = Vector2(0, 60)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	visible = false

	# Broadcast Amber/Crimson card stylebox
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.08, 0.03, 0.95)
	style.border_color = Color(ThemeManager.COLOR_ACCENT_GOLD.r, ThemeManager.COLOR_ACCENT_GOLD.g, ThemeManager.COLOR_ACCENT_GOLD.b, 0.72)
	style.set_border_width_all(1)
	style.border_width_top = 3
	style.set_corner_radius_all(10)
	style.content_margin_left = 16.0
	style.content_margin_top = 12.0
	style.content_margin_right = 16.0
	style.content_margin_bottom = 12.0
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 8
	add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.name = "BannerVBox"
	vbox.add_theme_constant_override("separation", 4)
	add_child(vbox)

	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 8)
	vbox.add_child(header_row)
	header_row.add_child(_UIIcons.create_icon_rect("warning", 16, ThemeManager.COLOR_ACCENT_GOLD))

	_header_label = Label.new()
	_header_label.name = "HeaderLabel"
	_header_label.text = "MONTHLY CLOUD BUDGET NOTICE"
	_header_label.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_GOLD_BRIGHT)
	ThemeManager.apply_ui_font(_header_label, 14, "bold")
	header_row.add_child(_header_label)

	_message_label = Label.new()
	_message_label.name = "MessageLabel"
	_message_label.text = DEFAULT_BUDGET_MSG
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	ThemeManager.apply_ui_font(_message_label, 13, "regular")
	vbox.add_child(_message_label)

	_subtitle_label = Label.new()
	_subtitle_label.name = "SubtitleLabel"
	_subtitle_label.text = "Local single-player, local pass-and-play multiplayer, driving range, and local stats continue to work normally."
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	ThemeManager.apply_ui_font(_subtitle_label, 12, "regular")
	vbox.add_child(_subtitle_label)


func _ready() -> void:
	var cloud_auth = _get_cloud_auth()
	if cloud_auth != null:
		if not cloud_auth.cloud_service_paused_changed.is_connected(_on_cloud_service_paused_changed):
			cloud_auth.cloud_service_paused_changed.connect(_on_cloud_service_paused_changed)
		update_status(cloud_auth.is_cloud_service_paused(), cloud_auth.get_cloud_pause_message())


func _get_cloud_auth() -> Node:
	var loop = Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("CloudAuth")
	return null


func _on_cloud_service_paused_changed(is_paused: bool, msg: String) -> void:
	update_status(is_paused, msg)


func update_status(is_paused: bool, msg: String = "") -> void:
	visible = is_paused
	if not msg.is_empty() and _message_label != null:
		_message_label.text = msg
	elif _message_label != null:
		var auth = _get_cloud_auth()
		if auth != null and auth.has_method("get_cloud_pause_message"):
			_message_label.text = auth.get_cloud_pause_message()

	if _subtitle_label != null:
		_subtitle_label.visible = show_subtitle


func get_message() -> String:
	return _message_label.text if _message_label != null else ""


func set_message(txt: String) -> void:
	if _message_label != null:
		_message_label.text = txt
