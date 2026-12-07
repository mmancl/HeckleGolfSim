extends CanvasLayer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

@onready var popup_control: Control = $PopupControl
@onready var panel: PanelContainer = $PopupControl/PanelContainer
@onready var badge_rect: TextureRect = $PopupControl/PanelContainer/MarginContainer/HBoxContainer/BadgeRect
@onready var header_lbl: Label = $PopupControl/PanelContainer/MarginContainer/HBoxContainer/VBoxContainer/HeaderLabel
@onready var title_lbl: Label = $PopupControl/PanelContainer/MarginContainer/HBoxContainer/VBoxContainer/TitleLabel
@onready var desc_lbl: Label = $PopupControl/PanelContainer/MarginContainer/HBoxContainer/VBoxContainer/DescLabel

var _queue: Array = []
var _is_showing: bool = false
var _header_icon: TextureRect = null

func is_showing_achievement() -> bool:
	return _is_showing or not _queue.is_empty() or (popup_control != null and is_instance_valid(popup_control) and popup_control.modulate.a > 0.05 and popup_control.offset_top > OFFSCREEN_TOP + 10.0)

const OFFSCREEN_TOP: float = -170.0
const OFFSCREEN_BOTTOM: float = -26.0
const ONSCREEN_TOP: float = 28.0
const ONSCREEN_BOTTOM: float = 172.0


func _ready() -> void:
	layer = 128

	popup_control.anchor_left = 0.5
	popup_control.anchor_right = 0.5
	popup_control.anchor_top = 0.0
	popup_control.anchor_bottom = 0.0
	popup_control.offset_left = -290.0
	popup_control.offset_right = 290.0
	popup_control.offset_top = OFFSCREEN_TOP
	popup_control.offset_bottom = OFFSCREEN_BOTTOM
	popup_control.modulate.a = 0.0

	popup_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_apply_broadcast_chrome()

	if has_node("/root/AchievementManager"):
		var ach_mgr = get_node("/root/AchievementManager")
		ach_mgr.connect("achievement_unlocked", _on_achievement_unlocked)
		if ach_mgr.has_signal("longest_drive_recorded"):
			ach_mgr.connect("longest_drive_recorded", _on_longest_drive_recorded)


func _apply_broadcast_chrome() -> void:
	var toast_style := StyleBoxFlat.new()
	toast_style.bg_color = Color(0.039, 0.067, 0.106, 0.96)
	toast_style.border_color = Color(0.961, 0.620, 0.043, 0.92)
	toast_style.set_border_width_all(1)
	toast_style.border_width_top = 3
	toast_style.set_corner_radius_all(12)
	toast_style.shadow_color = Color(0.0, 0.0, 0.0, 0.65)
	toast_style.shadow_size = 18
	toast_style.shadow_offset = Vector2(0, 6)
	panel.add_theme_stylebox_override("panel", toast_style)

	ThemeManager.apply_ui_font(header_lbl, 12, "bold")
	header_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_GOLD_BRIGHT)
	ThemeManager.apply_display_font(title_lbl, 26, "bold")
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	ThemeManager.apply_ui_font(desc_lbl, 14, "regular")
	desc_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)

	# Wrap HeaderLabel with a crisp Championship Gold trophy SVG icon
	var vbox := header_lbl.get_parent()
	if vbox != null and _header_icon == null:
		var hdr_row := HBoxContainer.new()
		hdr_row.name = "HeaderRow"
		hdr_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hdr_row.add_theme_constant_override("separation", 6)
		var idx := header_lbl.get_index()
		vbox.add_child(hdr_row)
		vbox.move_child(hdr_row, idx)
		_header_icon = _UIIcons.create_icon_rect("trophy", 16, ThemeManager.COLOR_ACCENT_GOLD_BRIGHT)
		hdr_row.add_child(_header_icon)
		header_lbl.reparent(hdr_row)


func _on_achievement_unlocked(player_name: String, ach: Dictionary) -> void:
	_queue.append({
		"type": "achievement",
		"player_name": player_name,
		"ach": ach
	})
	if not _is_showing:
		_show_next()


func _on_longest_drive_recorded(player_name: String, distance_yds: float, prev_distance_yds: float) -> void:
	var prev_text = "Personal Best!"
	if prev_distance_yds > 0.0:
		prev_text = "Beat previous best: %.1f yds!" % prev_distance_yds
	_queue.append({
		"type": "longest_drive",
		"header": "NEW LONGEST DRIVE (%s)" % player_name.to_upper(),
		"title": "%.1f Yards!" % distance_yds,
		"description": prev_text,
		"badge_path": "res://assets/images/achievements/badge_long_drive.svg",
		"icon_id": "trophy"
	})
	if not _is_showing:
		_show_next()


func show_custom_notification(header_text: String, title_text: String, desc_text: String, badge_path: String = "res://assets/images/achievements/badge_long_drive.svg") -> void:
	_queue.append({
		"type": "custom",
		"header": header_text,
		"title": title_text,
		"description": desc_text,
		"badge_path": badge_path,
		"icon_id": "trophy"
	})
	if not _is_showing:
		_show_next()


func _show_next() -> void:
	if _queue.is_empty():
		_is_showing = false
		return

	_is_showing = true
	var item = _queue.pop_front()
	var item_type = item.get("type", "achievement")
	var icon_id: String = str(item.get("icon_id", "trophy"))

	if item_type == "achievement":
		var player_name: String = item["player_name"]
		var ach: Dictionary = item["ach"]
		header_lbl.text = "ACHIEVEMENT UNLOCKED (%s)" % player_name.to_upper()
		title_lbl.text = ach.get("title", "Achievement")
		desc_lbl.text = ach.get("description", "")
		var badge_path = ach.get("badge_path", "")
		if ResourceLoader.exists(badge_path):
			badge_rect.texture = load(badge_path)
			badge_rect.modulate = Color.WHITE
		else:
			badge_rect.texture = _UIIcons.get_icon("trophy", 48)
			badge_rect.modulate = ThemeManager.COLOR_ACCENT_GOLD_BRIGHT
	else:
		header_lbl.text = item.get("header", "NOTIFICATION")
		title_lbl.text = item.get("title", "")
		desc_lbl.text = item.get("description", "")
		var badge_path = item.get("badge_path", "")
		if ResourceLoader.exists(badge_path):
			badge_rect.texture = load(badge_path)
			badge_rect.modulate = Color.WHITE
		else:
			badge_rect.texture = _UIIcons.get_icon(icon_id, 48)
			badge_rect.modulate = ThemeManager.COLOR_ACCENT_GOLD_BRIGHT

	if _header_icon != null:
		_header_icon.texture = _UIIcons.get_icon(icon_id, 24)

	popup_control.offset_top = OFFSCREEN_TOP
	popup_control.offset_bottom = OFFSCREEN_BOTTOM
	popup_control.modulate.a = 0.0

	var tween = popup_control.create_tween().set_parallel(true)
	tween.tween_property(popup_control, "offset_top", ONSCREEN_TOP, 0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(popup_control, "offset_bottom", ONSCREEN_BOTTOM, 0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(popup_control, "modulate:a", 1.0, 0.22)

	await tween.finished

	if has_node("/root/GlobalSettings"):
		var gs = get_node("/root/GlobalSettings")
		if gs.has_method("play_golf_clap"):
			gs.play_golf_clap()

	await get_tree().create_timer(3.5).timeout

	if not is_instance_valid(popup_control) or not is_inside_tree():
		return

	var hide_tween = popup_control.create_tween().set_parallel(true)
	hide_tween.tween_property(popup_control, "offset_top", OFFSCREEN_TOP, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	hide_tween.tween_property(popup_control, "offset_bottom", OFFSCREEN_BOTTOM, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	hide_tween.tween_property(popup_control, "modulate:a", 0.0, 0.25)

	await hide_tween.finished
	_show_next()
