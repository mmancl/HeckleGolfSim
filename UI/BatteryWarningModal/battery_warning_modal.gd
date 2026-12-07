class_name BatteryWarningModal
extends CanvasLayer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")

signal confirmed

@onready var modal_panel: PanelContainer = %ModalPanel
@onready var top_accent_bar: ColorRect = %TopAccentBar
@onready var icon_slot: CenterContainer = %IconSlot
@onready var title_label: Label = %TitleLabel
@onready var percent_pill_slot: CenterContainer = %PercentPillSlot
@onready var percent_value_label: Label = %PercentValueLabel
@onready var message_label: Label = %MessageLabel
@onready var confirm_button: Button = %ConfirmButton

var battery_percentage: int = 25
var _status_pill: _UIStatusPill = null


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	layer = 150
	add_to_group("modals")
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").push_lock(self)
	if modal_panel != null:
		ThemeManager.apply_broadcast_card_style(modal_panel, Color.TRANSPARENT, true, 14, 0)
	if title_label != null:
		ThemeManager.apply_display_font(title_label, 24, "bold")
	if percent_value_label != null:
		ThemeManager.apply_mono_font(percent_value_label, 34, "bold")
	if message_label != null:
		ThemeManager.apply_ui_font(message_label, 15, "regular")
		message_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	if percent_pill_slot != null and _status_pill == null:
		_status_pill = _UIStatusPill.new()
		percent_pill_slot.add_child(_status_pill)

	_update_ui()
	if confirm_button != null:
		confirm_button.focus_mode = Control.FOCUS_ALL
		confirm_button.pressed.connect(_on_confirm_pressed)
		confirm_button.grab_focus.call_deferred()
	_UIMotion.fade_slide_in(modal_panel, 12.0, 0.16)


func set_battery_level(level: int) -> void:
	battery_percentage = level
	if is_inside_tree():
		_update_ui()


func _update_ui() -> void:
	if confirm_button == null or title_label == null or message_label == null:
		return

	var is_critical := battery_percentage <= 10
	var accent := ThemeManager.COLOR_ACCENT_CRIMSON if is_critical else ThemeManager.COLOR_ACCENT_GOLD

	if top_accent_bar != null:
		top_accent_bar.color = accent
	if icon_slot != null:
		for c in icon_slot.get_children():
			c.queue_free()
		icon_slot.add_child(_UIIcons.create_icon_rect("battery_low", 30, accent))

	if percent_value_label != null:
		percent_value_label.text = "%d%%" % battery_percentage
		percent_value_label.add_theme_color_override("font_color", accent)

	if is_critical:
		title_label.text = "CRITICAL BATTERY WARNING"
		title_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)
		if _status_pill != null:
			_status_pill.set_status("CRITICAL CHARGE", ThemeManager.COLOR_ACCENT_CRIMSON, true, "battery_low")
		message_label.text = "Launch monitor battery is critically low at %d%%.\nConnect your device to a charger immediately." % battery_percentage
		ThemeManager.apply_danger_button_style(confirm_button, 8)
		confirm_button.text = "Dismiss"
	else:
		title_label.text = "LOW BATTERY WARNING"
		title_label.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_GOLD_BRIGHT)
		if _status_pill != null:
			_status_pill.set_status("LOW CHARGE", ThemeManager.COLOR_ACCENT_GOLD, true, "battery_low")
		message_label.text = "Launch monitor battery has %d%% remaining.\nPrepare to recharge your device soon." % battery_percentage
		ThemeManager.apply_primary_button_style(confirm_button, 8)
		confirm_button.text = "Dismiss"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		_on_confirm_pressed()
		get_viewport().set_input_as_handled()


func _on_confirm_pressed() -> void:
	confirmed.emit()
	queue_free()


func _exit_tree() -> void:
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(self)
