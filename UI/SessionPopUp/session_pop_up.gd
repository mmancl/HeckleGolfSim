extends CenterContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")

var bad_dir_text: String = "This directory does not exist."

signal dir_selected(dir: String, player_name: String)
signal cancelled

@onready var _panel: PanelContainer = $PanelContainer
@onready var _header_icon_slot: CenterContainer = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/HeaderHBox/HeaderIconSlot
@onready var _title_label: Label = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/HeaderHBox/Label3
@onready var _desc_label: Label = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/Label
@onready var _player_label: Label = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/PlayerName/Label
@onready var _player_input: LineEdit = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/PlayerName/PlayerNameInput
@onready var _dir_label: Label = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/Directory/Label
@onready var _dir_input: LineEdit = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/Directory/DirectoryInput
@onready var _error_label: Label = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/Label2
@onready var _ok_btn: Button = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/Buttons/OKButton
@onready var _cancel_btn: Button = $PanelContainer/OuterVBox/MarginContainer/VBoxContainer/Buttons/CancelButton

var _has_lock: bool = false


func _ready() -> void:
	if _panel != null:
		_panel.self_modulate = Color.WHITE
		ThemeManager.apply_broadcast_card_style(_panel, Color.TRANSPARENT, true, 14, 0)

	if _header_icon_slot != null:
		for c in _header_icon_slot.get_children():
			c.queue_free()
		_header_icon_slot.add_child(_UIIcons.create_icon_rect("sliders", 22, ThemeManager.COLOR_ACCENT_EMERALD))

	if _title_label != null:
		ThemeManager.apply_display_font(_title_label, 24, "bold")
		_title_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)

	if _desc_label != null:
		ThemeManager.apply_ui_font(_desc_label, 14, "regular")
		_desc_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)

	for lbl in [_player_label, _dir_label]:
		if lbl != null:
			ThemeManager.apply_ui_font(lbl, 13, "semibold")
			lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)

	if _error_label != null:
		ThemeManager.apply_ui_font(_error_label, 13, "semibold")
		_error_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)

	if _ok_btn != null:
		ThemeManager.apply_primary_button_style(_ok_btn, 8)
	if _cancel_btn != null:
		ThemeManager.apply_secondary_button_style(_cancel_btn, 8)

	if _player_input != null:
		ThemeManager.apply_input_style(_player_input, 8)
		ThemeManager.apply_ui_font(_player_input, 15, "regular")
		_player_input.virtual_keyboard_enabled = true

	if _dir_input != null:
		ThemeManager.apply_input_style(_dir_input, 8)
		ThemeManager.apply_mono_font(_dir_input, 13, "medium")
		_dir_input.virtual_keyboard_enabled = true

	_wire_focus_neighbors()
	close()


func _wire_focus_neighbors() -> void:
	var ctrls: Array[Control] = [_player_input, _dir_input, _cancel_btn, _ok_btn]
	for i in range(ctrls.size()):
		var cur := ctrls[i]
		if cur == null:
			continue
		var prev := ctrls[(i - 1 + ctrls.size()) % ctrls.size()]
		var next := ctrls[(i + 1) % ctrls.size()]
		cur.focus_neighbor_top = cur.get_path_to(prev)
		cur.focus_neighbor_bottom = cur.get_path_to(next)
	if _cancel_btn != null and _ok_btn != null:
		_cancel_btn.focus_neighbor_right = _cancel_btn.get_path_to(_ok_btn)
		_ok_btn.focus_neighbor_left = _ok_btn.get_path_to(_cancel_btn)


func open() -> void:
	visible = true
	get_tree().paused = true
	if not _has_lock and has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").push_lock(self)
		_has_lock = true
	if _error_label != null:
		_error_label.visible = false
		_error_label.text = ""
	if _panel != null:
		_UIMotion.fade_slide_in(_panel, 12.0, 0.16)
	if _player_input != null:
		_player_input.call_deferred("grab_focus")


func set_session_data(user: String, dir: String) -> void:
	if _player_input != null:
		_player_input.text = user
	if _dir_input != null:
		_dir_input.text = dir


func close() -> void:
	visible = false
	get_tree().paused = false
	_release_lock()


func _release_lock() -> void:
	if _has_lock and has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(self, true)
	_has_lock = false


func _exit_tree() -> void:
	_release_lock()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_cancel_button_pressed()


func _on_ok_button_pressed() -> void:
	var dir_text := _dir_input.text if _dir_input != null else ""
	var player_name := _player_input.text if _player_input != null else ""
	if DirAccess.dir_exists_absolute(dir_text):
		emit_signal("dir_selected", dir_text, player_name)
		close()
	else:
		if _error_label != null:
			_error_label.visible = true
			_error_label.text = bad_dir_text


func _on_cancel_button_pressed() -> void:
	emit_signal("cancelled")
	close()
