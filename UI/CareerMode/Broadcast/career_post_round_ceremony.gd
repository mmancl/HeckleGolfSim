class_name CareerPostRoundCeremony
extends PanelContainer

## Post-Round TV Broadcast Ceremony Overlay:
## Beat 1: Scorecard Stamp, Animated Tour Points & Rank KPIs, Zebra-Striped Broadcast Leaderboard.
## Beat 2: Rival Verdict, Engraved Trophy / Promotion Banner, & Focus-Locked Footer CTAs.

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")

signal play_next_round_requested()
signal return_to_career_hub_requested()

var _card: PanelContainer
var _top_accent: ColorRect
var _title_lbl: Label
var _status_pill: Control
var _kpi_score_lbl: Label
var _kpi_pts_lbl: Label
var _kpi_rank_lbl: Label
var _recap_card: PanelContainer
var _recap_icon: TextureRect
var _banner_lbl: Label
var _details_lbl: Label
var _board_vbox: VBoxContainer
var _next_btn: Button
var _hub_btn: Button
var _has_lock: bool = false


func _init() -> void:
	name = "CareerPostRoundCeremony"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 95
	visible = false
	_build_ui()


func _apply_focus(ctrl: Control) -> void:
	if ctrl == null:
		return
	ctrl.focus_mode = Control.FOCUS_ALL
	var fb := StyleBoxFlat.new()
	fb.bg_color = Color(0.12, 0.22, 0.34, 0.25)
	fb.border_color = ThemeManager.COLOR_BORDER_FOCUS
	fb.set_border_width_all(2)
	fb.set_corner_radius_all(8)
	ctrl.add_theme_stylebox_override("focus", fb)


func _build_ui() -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.035, 0.06, 0.88)
	add_theme_stylebox_override("panel", bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(820, 560)
	_card.clip_contents = true
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.055, 0.086, 0.133, 0.98)
	card_style.border_color = ThemeManager.COLOR_BORDER_STRONG
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(14)
	card_style.shadow_color = Color(0, 0, 0, 0.65)
	card_style.shadow_size = 24
	_card.add_theme_stylebox_override("panel", card_style)
	center.add_child(_card)

	var outer_vb := VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 0)
	_card.add_child(outer_vb)

	_top_accent = ColorRect.new()
	_top_accent.custom_minimum_size = Vector2(0, 4)
	_top_accent.color = ThemeManager.COLOR_ACCENT_EMERALD
	outer_vb.add_child(_top_accent)

	var pad := MarginContainer.new()
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 20)
	outer_vb.add_child(pad)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	pad.add_child(vb)

	# Header Row
	var hdr_hb := HBoxContainer.new()
	hdr_hb.add_theme_constant_override("separation", 12)
	vb.add_child(hdr_hb)

	_title_lbl = Label.new()
	_title_lbl.text = "TOURNAMENT ROUND COMPLETE"
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_display_font(_title_lbl, 28, "extrabold")
	_title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	hdr_hb.add_child(_title_lbl)

	_status_pill = _UIStatusPill.new()
	hdr_hb.add_child(_status_pill)

	# Beat 1: 3-Column Broadcast KPI Strip
	var kpi_hb := HBoxContainer.new()
	kpi_hb.add_theme_constant_override("separation", 12)
	vb.add_child(kpi_hb)

	_kpi_score_lbl = _make_kpi_tile(kpi_hb, "SCORE TO PAR", "E", ThemeManager.COLOR_ACCENT_EMERALD)
	_kpi_pts_lbl = _make_kpi_tile(kpi_hb, "TOUR POINTS", "0.0", ThemeManager.COLOR_ACCENT_GOLD)
	_kpi_rank_lbl = _make_kpi_tile(kpi_hb, "STATUS", "--", ThemeManager.COLOR_ACCENT_CYAN)

	# Beat 2: Headline & Rivalry / Trophy Callout Banner
	_recap_card = PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(_recap_card, ThemeManager.COLOR_ACCENT_EMERALD, false, 10, 12)
	vb.add_child(_recap_card)
	var recap_hb := HBoxContainer.new()
	recap_hb.add_theme_constant_override("separation", 12)
	_recap_card.add_child(recap_hb)

	_recap_icon = _UIIcons.create_icon_rect("trophy", 26, ThemeManager.COLOR_ACCENT_GOLD)
	recap_hb.add_child(_recap_icon)

	var recap_vb := VBoxContainer.new()
	recap_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recap_vb.add_theme_constant_override("separation", 2)
	recap_hb.add_child(recap_vb)

	_banner_lbl = Label.new()
	_banner_lbl.text = "MADE THE CUT"
	ThemeManager.apply_display_font(_banner_lbl, 20, "bold")
	_banner_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
	recap_vb.add_child(_banner_lbl)

	_details_lbl = Label.new()
	_details_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_details_lbl, 13, "regular")
	_details_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	recap_vb.add_child(_details_lbl)

	# Leaderboard Standings Strip
	var lb_panel := PanelContainer.new()
	lb_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_card_panel_style(lb_panel, false, 10, 12, 10, 12, 10)
	vb.add_child(lb_panel)

	var lb_outer := VBoxContainer.new()
	lb_outer.add_theme_constant_override("separation", 6)
	lb_panel.add_child(lb_outer)

	var lb_hdr := PanelContainer.new()
	ThemeManager.apply_table_header_style(lb_hdr)
	lb_outer.add_child(lb_hdr)
	var lb_h_hb := HBoxContainer.new()
	lb_h_hb.add_theme_constant_override("separation", 10)
	lb_hdr.add_child(lb_h_hb)
	for col in [["POS", 64], ["GOLFER", 0], ["SCORE", 80], ["PTS", 86]]:
		var cl := Label.new()
		cl.text = str(col[0])
		if int(col[1]) > 0:
			cl.custom_minimum_size = Vector2(int(col[1]), 0)
			if str(col[0]) != "POS":
				cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		else:
			cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_ui_font(cl, 11, "bold")
		cl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
		lb_h_hb.add_child(cl)

	_board_vbox = VBoxContainer.new()
	_board_vbox.add_theme_constant_override("separation", 4)
	lb_outer.add_child(_board_vbox)

	# Footer CTAs
	var btn_hb := HBoxContainer.new()
	btn_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_hb.add_theme_constant_override("separation", 16)
	vb.add_child(btn_hb)

	_next_btn = Button.new()
	_next_btn.name = "CeremonyPlayNextButton"
	_next_btn.text = "PLAY NEXT ROUND"
	_next_btn.custom_minimum_size = Vector2(240, 50)
	ThemeManager.apply_primary_button_style(_next_btn, 10)
	_UIIcons.apply_button_icon(_next_btn, "play_triangle", 18, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(_next_btn)
	_next_btn.pressed.connect(func():
		close_ceremony()
		play_next_round_requested.emit()
	)
	btn_hb.add_child(_next_btn)

	_hub_btn = Button.new()
	_hub_btn.name = "CeremonyReturnHubButton"
	_hub_btn.text = "RETURN TO CAREER HUB"
	_hub_btn.custom_minimum_size = Vector2(240, 50)
	ThemeManager.apply_secondary_button_style(_hub_btn, 10)
	_UIIcons.apply_button_icon(_hub_btn, "flag_pin", 18, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(_hub_btn)
	_hub_btn.pressed.connect(func():
		close_ceremony()
		return_to_career_hub_requested.emit()
	)
	btn_hb.add_child(_hub_btn)

	_next_btn.focus_neighbor_right = _next_btn.get_path_to(_hub_btn)
	_hub_btn.focus_neighbor_left = _hub_btn.get_path_to(_next_btn)


func _make_kpi_tile(parent: HBoxContainer, label_txt: String, val_txt: String, col: Color) -> Label:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_table_header_style(box)
	parent.add_child(box)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	box.add_child(vb)
	var kl := Label.new()
	kl.text = label_txt
	ThemeManager.apply_ui_font(kl, 10, "bold")
	kl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
	vb.add_child(kl)
	var vl := Label.new()
	vl.text = val_txt
	ThemeManager.apply_mono_font(vl, 22, "bold")
	vl.add_theme_color_override("font_color", col)
	vb.add_child(vl)
	return vl


func present_round_result(result: Dictionary, event_title: String = "Tour Event") -> void:
	visible = true
	var finished := bool(result.get("event_finished", false))
	var made_cut := bool(result.get("made_cut", true))
	var to_par := int(result.get("to_par", 0))
	var cut_score := int(result.get("cut_score", 0))

	_title_lbl.text = "%s — %s" % [event_title.to_upper(), "FINAL RESULTS" if finished else "ROUND SUMMARY"]
	_kpi_score_lbl.text = _fmt_tp(to_par)
	_kpi_score_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_EMERALD if to_par <= 0 else ThemeManager.COLOR_ACCENT_CRIMSON)

	if not made_cut:
		_top_accent.color = ThemeManager.COLOR_ACCENT_CRIMSON
		_status_pill.set_status("MISSED CUT", ThemeManager.COLOR_ACCENT_CRIMSON, true, "warning", false)
		ThemeManager.apply_broadcast_card_style(_recap_card, ThemeManager.COLOR_ACCENT_CRIMSON, false, 10, 12)
		_recap_icon.texture = _UIIcons.get_icon("warning", 26)
		_recap_icon.modulate = ThemeManager.COLOR_ACCENT_CRIMSON
		_banner_lbl.text = "MISSED THE CUT (%s vs %s CUT LINE)" % [_fmt_tp(to_par), _fmt_tp(cut_score)]
		_banner_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)
		_details_lbl.text = "0 Event Points earned. Remaining weekend rounds were simulated to crown the champion."
		_kpi_pts_lbl.text = "0.0"
		_kpi_rank_lbl.text = "MC"
		_next_btn.visible = false
	elif not finished:
		_top_accent.color = ThemeManager.COLOR_ACCENT_EMERALD
		_status_pill.set_status("ADVANCING", ThemeManager.COLOR_ACCENT_EMERALD, true, "check", false)
		ThemeManager.apply_broadcast_card_style(_recap_card, ThemeManager.COLOR_ACCENT_EMERALD, false, 10, 12)
		_recap_icon.texture = _UIIcons.get_icon("check", 26)
		_recap_icon.modulate = ThemeManager.COLOR_ACCENT_EMERALD
		var next_rd := int(result.get("next_round", 2))
		_banner_lbl.text = "MADE THE CUT — ADVANCING TO ROUND %d" % next_rd
		_banner_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
		_details_lbl.text = "Score locked at %s. Tomorrow's championship pairing is ready." % _fmt_tp(to_par)
		_kpi_pts_lbl.text = "IN PLAY"
		_kpi_rank_lbl.text = "RD %d" % next_rd
		_next_btn.visible = true
	else:
		var commit: Dictionary = result.get("commit_info", {})
		var rank := int(commit.get("rank", 1))
		var pts := float(commit.get("points_earned", 0.0))
		var riv_res: Dictionary = commit.get("rivalry_result", {})
		var trophy: Dictionary = riv_res.get("trophy_unlocked", {})
		_UIMotion.animate_number(_kpi_pts_lbl, 0.0, pts, "%.1f", 0.50)
		_kpi_rank_lbl.text = "#%d" % rank
		if not trophy.is_empty():
			_top_accent.color = ThemeManager.COLOR_ACCENT_GOLD
			_status_pill.set_status("CHAMPION", ThemeManager.COLOR_ACCENT_GOLD, true, "trophy", false)
			ThemeManager.apply_broadcast_card_style(_recap_card, ThemeManager.COLOR_ACCENT_GOLD, true, 10, 12)
			_recap_icon.texture = _UIIcons.get_icon("trophy", 26)
			_recap_icon.modulate = ThemeManager.COLOR_ACCENT_GOLD
			_banner_lbl.text = "CHAMPION! %s ENGRAVED" % str(trophy.get("title", "TROPHY")).to_upper()
			_banner_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
		else:
			_top_accent.color = ThemeManager.COLOR_ACCENT_CYAN
			_status_pill.set_status("FINISHED #%d" % rank, ThemeManager.COLOR_ACCENT_CYAN, true, "flag_pin", true)
			ThemeManager.apply_broadcast_card_style(_recap_card, ThemeManager.COLOR_ACCENT_CYAN, false, 10, 12)
			_recap_icon.texture = _UIIcons.get_icon("swords" if bool(riv_res.get("clash_completed", false)) else "flag_pin", 26)
			_recap_icon.modulate = ThemeManager.COLOR_ACCENT_CYAN
			_banner_lbl.text = "TOURNAMENT COMPLETE • FINISHED #%d (%s)" % [rank, _fmt_tp(to_par)]
			_banner_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
		var clash_note := ""
		if bool(riv_res.get("clash_completed", false)):
			clash_note = " • Rivalry Clash %s!" % ("WON" if bool(riv_res.get("clash_won", false)) else "CONCLUDED")
		_details_lbl.text = "Earned %.1f Tour Points • Standings & OWGR updated%s." % [pts, clash_note]
		_next_btn.visible = false

	for c in _board_vbox.get_children():
		c.queue_free()
	var lb: Array = result.get("leaderboard", [])
	for i in range(mini(8, lb.size())):
		var row: Dictionary = lb[i]
		var is_human := bool(row.get("is_human", false))
		var row_panel := PanelContainer.new()
		ThemeManager.apply_table_row_style(row_panel, i % 2 == 0, is_human, ThemeManager.COLOR_ACCENT_EMERALD)
		_board_vbox.add_child(row_panel)

		var rhb := HBoxContainer.new()
		rhb.add_theme_constant_override("separation", 10)
		row_panel.add_child(rhb)

		var pos_hb := HBoxContainer.new()
		pos_hb.custom_minimum_size = Vector2(64, 0)
		pos_hb.add_theme_constant_override("separation", 4)
		rhb.add_child(pos_hb)
		if i < 3:
			var m_col := Color("#FBBF24") if i == 0 else (Color("#CBD5E1") if i == 1 else Color("#D97706"))
			pos_hb.add_child(_UIIcons.create_icon_rect("medal_star", 14, m_col))
		var pos_lbl := Label.new()
		pos_lbl.text = str(row.get("pos_label", str(i + 1)))
		ThemeManager.apply_mono_font(pos_lbl, 13, "bold")
		pos_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if i < 3 else ThemeManager.COLOR_TEXT_PRIMARY)
		pos_hb.add_child(pos_lbl)

		var name_lbl := Label.new()
		name_lbl.text = str(row.get("name", ""))
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemeManager.apply_ui_font(name_lbl, 13, "bold" if is_human else "semibold")
		name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS if is_human else ThemeManager.COLOR_TEXT_PRIMARY)
		rhb.add_child(name_lbl)

		var sc_lbl := Label.new()
		var tp := int(row.get("to_par", 0))
		sc_lbl.text = _fmt_tp(tp)
		sc_lbl.custom_minimum_size = Vector2(80, 0)
		sc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ThemeManager.apply_mono_font(sc_lbl, 13, "bold")
		sc_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_EMERALD if tp < 0 else ThemeManager.COLOR_TEXT_PRIMARY)
		rhb.add_child(sc_lbl)

		var pts_lbl := Label.new()
		pts_lbl.text = "%.1f" % float(row.get("points_awarded", 0.0))
		pts_lbl.custom_minimum_size = Vector2(86, 0)
		pts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ThemeManager.apply_mono_font(pts_lbl, 13, "bold")
		pts_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
		rhb.add_child(pts_lbl)

	if not _has_lock and has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").push_lock(self)
		_has_lock = true
	var focus_btn := get_default_focus_button()
	if focus_btn != null:
		focus_btn.grab_focus()
		focus_btn.call_deferred("grab_focus")
	_UIMotion.fade_slide_in(_card, 14.0, 0.20)
	_UIMotion.fade_slide_in(_recap_card, 10.0, 0.24, 0.12)


func close_ceremony() -> void:
	if _has_lock and has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(self, false)
	_has_lock = false
	visible = false


func _exit_tree() -> void:
	if _has_lock and has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(self, false)
	_has_lock = false


func get_default_focus_button() -> Button:
	return _next_btn if _next_btn.visible else _hub_btn


static func _fmt_tp(tp: int) -> String:
	if tp == 0:
		return "E"
	return ("+%d" % tp) if tp > 0 else str(tp)
