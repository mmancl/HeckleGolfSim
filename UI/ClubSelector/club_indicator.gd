extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

var _club_lbl: Label = null
var _yardage_lbl: Label = null
var _lie_badge: PanelContainer = null
var _lie_lbl: Label = null


func _ready() -> void:
	ThemeManager.apply_broadcast_card_style(self, ThemeManager.COLOR_ACCENT_EMERALD, false, 10, 10)
	_club_lbl = get_node_or_null("Label")
	if _club_lbl != null:
		ThemeManager.apply_display_font(_club_lbl, 20, "bold")
		_club_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)


func set_club_context(club_name: String, avg_yds: int = 0, lie_type: String = "", reduction: float = 0.0) -> void:
	if _club_lbl != null:
		_club_lbl.text = club_name.to_upper()
	elif has_node("Label"):
		$Label.text = club_name.to_upper()
	if _yardage_lbl != null:
		_yardage_lbl.text = ("%d YDS" % avg_yds) if avg_yds > 0 else "--- YDS"
	if _lie_lbl != null and _lie_badge != null:
		var pct := int(round((1.0 - reduction) * 100.0))
		var lie_clean := lie_type.capitalize() if not lie_type.is_empty() else "Fairway"
		_lie_lbl.text = "%s %d%%" % [lie_clean.to_upper(), pct]
		var col := ThemeManager.COLOR_ACCENT_EMERALD
		if reduction >= 0.25:
			col = ThemeManager.COLOR_ACCENT_GOLD
		elif reduction > 0.05:
			col = ThemeManager.COLOR_ACCENT_GOLD_BRIGHT
		var st := StyleBoxFlat.new()
		st.bg_color = Color(col.r, col.g, col.b, 0.18)
		st.border_color = Color(col.r, col.g, col.b, 0.65)
		st.set_border_width_all(1)
		st.set_corner_radius_all(999)
		st.content_margin_left = 8
		st.content_margin_right = 8
		st.content_margin_top = 2
		st.content_margin_bottom = 2
		_lie_badge.add_theme_stylebox_override("panel", st)
		_lie_lbl.add_theme_color_override("font_color", col)


func _on_club_selector_club_selected(club: String) -> void:
	if has_node("Label"):
		$Label.text = club
	elif _club_lbl != null:
		_club_lbl.text = club
