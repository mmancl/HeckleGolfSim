extends Control

## Screen 5: Legacy & Trophies Tab ("Chasing Legends") — GOAT Legacy Ladder,
## 4-Major Grand Slam Pedestal Showcase, Animated Milestones, Engraved Trophy Case, and Season Archive.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerRivalsAndLegacy = preload("res://Utils/Career/career_rivals_and_legacy.gd")
const _TouchScrollHelper = preload("res://Utils/touch_scroll_helper.gd")

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")

var _hub: Control = null
var _rank_lbl: Label
var _next_rank_lbl: Label
var _legacy_bar: ProgressBar
var _wins_val_lbl: Label
var _majors_val_lbl: Label
var _streak_val_lbl: Label
var _legacy_val_lbl: Label
var _slam_hbox: HBoxContainer
var _trophy_grid: GridContainer
var _archive_vbox: VBoxContainer


func _init(p_hub: Control = null) -> void:
	_hub = p_hub
	_build_ui()


func _build_ui() -> void:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(scroll)
	_TouchScrollHelper.attach_to(scroll)
	add_child(scroll)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 14)
	scroll.add_child(vb)
	ThemeManager.pad_scroll_content(scroll)

	# GOAT Banner + Animated Milestone Strip
	var goat_card := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(goat_card, ThemeManager.COLOR_ACCENT_GOLD, true, 14, 18)
	vb.add_child(goat_card)
	var g_vb := VBoxContainer.new()
	g_vb.add_theme_constant_override("separation", 10)
	goat_card.add_child(g_vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	g_vb.add_child(hdr)
	hdr.add_child(_UIIcons.create_icon_rect("crown", 24, ThemeManager.COLOR_ACCENT_GOLD))

	_rank_lbl = Label.new()
	_rank_lbl.text = "LEGACY RANK: CLUBHOUSE AMATEUR"
	_rank_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_display_font(_rank_lbl, 26, "bold")
	_rank_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	hdr.add_child(_rank_lbl)

	_next_rank_lbl = Label.new()
	_next_rank_lbl.text = "NEXT: CHALLENGER CONTENDER (250)"
	ThemeManager.apply_mono_font(_next_rank_lbl, 13, "bold")
	_next_rank_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	hdr.add_child(_next_rank_lbl)

	_legacy_bar = ProgressBar.new()
	_legacy_bar.min_value = 0.0
	_legacy_bar.max_value = 30000.0
	_legacy_bar.show_percentage = false
	_legacy_bar.custom_minimum_size = Vector2(0, 12)
	var lbg := StyleBoxFlat.new()
	lbg.bg_color = Color(0.06, 0.09, 0.14, 1.0)
	lbg.set_corner_radius_all(6)
	var lfill := StyleBoxFlat.new()
	lfill.bg_color = ThemeManager.COLOR_ACCENT_GOLD
	lfill.set_corner_radius_all(6)
	_legacy_bar.add_theme_stylebox_override("background", lbg)
	_legacy_bar.add_theme_stylebox_override("fill", lfill)
	g_vb.add_child(_legacy_bar)

	var kpi_hb := HBoxContainer.new()
	kpi_hb.add_theme_constant_override("separation", 12)
	g_vb.add_child(kpi_hb)

	_wins_val_lbl = _make_milestone_card(kpi_hb, "CAREER WINS", "/ 82 LEGEND", ThemeManager.COLOR_ACCENT_EMERALD)
	_majors_val_lbl = _make_milestone_card(kpi_hb, "MAJOR TITLES", "/ 15 LEGEND", ThemeManager.COLOR_ACCENT_GOLD)
	_streak_val_lbl = _make_milestone_card(kpi_hb, "CUTS STREAK", "/ 142 LEGEND", ThemeManager.COLOR_ACCENT_CYAN)
	_legacy_val_lbl = _make_milestone_card(kpi_hb, "LEGACY SCORE", "HALL OF FAME", ThemeManager.COLOR_TEXT_GOLD)

	# 4-Major Grand Slam Showcase Pedestals
	var slam_hdr := HBoxContainer.new()
	slam_hdr.add_theme_constant_override("separation", 8)
	vb.add_child(slam_hdr)
	slam_hdr.add_child(_UIIcons.create_icon_rect("trophy", 20, ThemeManager.COLOR_ACCENT_GOLD))
	var slam_title := Label.new()
	slam_title.text = "4-MAJOR GRAND SLAM SHOWCASE"
	ThemeManager.apply_display_font(slam_title, 20, "bold")
	slam_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	slam_hdr.add_child(slam_title)

	_slam_hbox = HBoxContainer.new()
	_slam_hbox.add_theme_constant_override("separation", 12)
	vb.add_child(_slam_hbox)

	# Engraved Trophy Case
	var t_hdr := HBoxContainer.new()
	t_hdr.add_theme_constant_override("separation", 8)
	vb.add_child(t_hdr)
	t_hdr.add_child(_UIIcons.create_icon_rect("medal_star", 18, ThemeManager.COLOR_ACCENT_CYAN))
	var t_title := Label.new()
	t_title.text = "ENGRAVED TROPHY CASE"
	ThemeManager.apply_display_font(t_title, 20, "bold")
	t_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	t_hdr.add_child(t_title)

	_trophy_grid = GridContainer.new()
	_trophy_grid.columns = 3
	_trophy_grid.add_theme_constant_override("h_separation", 12)
	_trophy_grid.add_theme_constant_override("v_separation", 12)
	_trophy_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(_trophy_grid)

	# Season Archive
	var a_hdr := HBoxContainer.new()
	a_hdr.add_theme_constant_override("separation", 8)
	vb.add_child(a_hdr)
	a_hdr.add_child(_UIIcons.create_icon_rect("calendar", 18, ThemeManager.COLOR_ACCENT_CYAN))
	var a_title := Label.new()
	a_title.text = "HISTORICAL SEASON LEDGER"
	ThemeManager.apply_display_font(a_title, 20, "bold")
	a_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	a_hdr.add_child(a_title)

	_archive_vbox = VBoxContainer.new()
	_archive_vbox.add_theme_constant_override("separation", 8)
	vb.add_child(_archive_vbox)


func _make_milestone_card(parent: HBoxContainer, title_txt: String, sub_txt: String, accent: Color) -> Label:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_table_header_style(box)
	parent.add_child(box)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	box.add_child(vb)
	var tl := Label.new()
	tl.text = title_txt
	ThemeManager.apply_ui_font(tl, 11, "bold")
	tl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
	vb.add_child(tl)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	vb.add_child(hb)
	var vl := Label.new()
	vl.text = "0"
	ThemeManager.apply_mono_font(vl, 22, "bold")
	vl.add_theme_color_override("font_color", accent)
	hb.add_child(vl)
	var sl := Label.new()
	sl.text = sub_txt
	sl.size_flags_vertical = Control.SIZE_SHRINK_END
	ThemeManager.apply_mono_font(sl, 11, "medium")
	sl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	hb.add_child(sl)
	return vl


func get_default_focus_control() -> Control:
	return null


func refresh_view(_meta: Dictionary, mstate: Dictionary) -> void:
	if mstate.is_empty():
		return
	var leg := int(mstate.get("legacy_score", 0))
	var rinfo := _CareerRivalsAndLegacy.get_goat_rank_info(leg)
	_rank_lbl.text = "LEGACY RANK: %s" % str(rinfo["title"]).to_upper()
	_next_rank_lbl.text = "NEXT: %s (%d PTS)" % [str(rinfo["next_title"]).to_upper(), int(rinfo["next_score"])]
	_legacy_bar.value = float(leg)

	var wins := int(mstate.get("wins_total", 0))
	var majs := int(mstate.get("majors_total", 0))
	var streak := int(mstate.get("cuts_streak", 0))
	_UIMotion.animate_number(_wins_val_lbl, 0.0, float(wins), "%d", 0.40)
	_UIMotion.animate_number(_majors_val_lbl, 0.0, float(majs), "%d", 0.40)
	_UIMotion.animate_number(_streak_val_lbl, 0.0, float(streak), "%d", 0.40)
	_UIMotion.animate_number(_legacy_val_lbl, 0.0, float(leg), "%d", 0.45)

	var trophies: Array = mstate.get("trophies", [])
	var won_majors: Dictionary = {}
	for t in trophies:
		var mi := int(t.get("major_index", -1))
		if mi >= 0:
			won_majors[mi] = t

	for c in _slam_hbox.get_children():
		c.queue_free()
	var major_names := [
		"Major I: Spring Tradition",
		"Major II: Heritage PGA",
		"Major III: National Open",
		"Major IV: Open Links",
	]
	for i in range(4):
		var unlocked := won_majors.has(i)
		var pedestal := PanelContainer.new()
		pedestal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pedestal.custom_minimum_size = Vector2(0, 148)
		if unlocked:
			ThemeManager.apply_broadcast_card_style(pedestal, ThemeManager.COLOR_ACCENT_GOLD, true, 12, 14)
		else:
			var locked_style := StyleBoxFlat.new()
			locked_style.bg_color = Color(0.055, 0.086, 0.133, 0.72)
			locked_style.border_color = Color(ThemeManager.COLOR_ACCENT_GOLD.r, ThemeManager.COLOR_ACCENT_GOLD.g, ThemeManager.COLOR_ACCENT_GOLD.b, 0.25)
			locked_style.set_border_width_all(1)
			locked_style.set_corner_radius_all(12)
			locked_style.set_content_margin_all(14)
			pedestal.add_theme_stylebox_override("panel", locked_style)

		var pvb := VBoxContainer.new()
		pvb.alignment = BoxContainer.ALIGNMENT_CENTER
		pvb.add_theme_constant_override("separation", 8)
		pedestal.add_child(pvb)

		var icon_center := CenterContainer.new()
		var t_icon := _UIIcons.create_icon_rect("trophy", 40, ThemeManager.COLOR_ACCENT_GOLD if unlocked else Color(0.38, 0.44, 0.54, 0.55))
		icon_center.add_child(t_icon)
		pvb.add_child(icon_center)

		var pl := Label.new()
		pl.text = major_names[i].to_upper()
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_display_font(pl, 16, "bold")
		pl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if unlocked else ThemeManager.COLOR_TEXT_MUTED)
		pvb.add_child(pl)

		var badge := _UIStatusPill.new()
		if unlocked:
			var mt: Dictionary = won_majors[i]
			badge.set_status("S%d • %s • %s" % [int(mt.get("season_num", 1)), _fmt_tp(int(mt.get("winning_to_par", 0))), str(mt.get("course_title", ""))], ThemeManager.COLOR_ACCENT_GOLD, false, "check", true)
		else:
			badge.set_status("UNCLAIMED", ThemeManager.COLOR_TEXT_DIM, false, "lock", false)
		var b_center := CenterContainer.new()
		b_center.add_child(badge)
		pvb.add_child(b_center)

		_slam_hbox.add_child(pedestal)

	for c in _trophy_grid.get_children():
		c.queue_free()
	if trophies.is_empty():
		var empty_card := PanelContainer.new()
		ThemeManager.apply_card_panel_style(empty_card, false, 10, 14, 14, 14, 14)
		var empty_t := Label.new()
		empty_t.text = "Win tournaments or conquer Rivals to engrave trophies here."
		ThemeManager.apply_ui_font(empty_t, 14, "regular")
		empty_t.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		empty_card.add_child(empty_t)
		_trophy_grid.add_child(empty_card)
	else:
		for t in trophies:
			var card := PanelContainer.new()
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ThemeManager.apply_broadcast_card_style(card, ThemeManager.COLOR_ACCENT_GOLD, false, 10, 14)
			var chb := HBoxContainer.new()
			chb.add_theme_constant_override("separation", 10)
			card.add_child(chb)
			chb.add_child(_UIIcons.create_icon_rect("trophy", 26, ThemeManager.COLOR_ACCENT_GOLD))
			var cvb := VBoxContainer.new()
			cvb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cvb.add_theme_constant_override("separation", 2)
			chb.add_child(cvb)
			var tl := Label.new()
			tl.text = str(t.get("title", "Trophy")).to_upper()
			ThemeManager.apply_display_font(tl, 17, "bold")
			tl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
			cvb.add_child(tl)
			var sub := Label.new()
			sub.text = "%s • Season %d (%s)" % [
				str(t.get("course_title", "")),
				int(t.get("season_num", 1)),
				_fmt_tp(int(t.get("winning_to_par", 0))),
			]
			ThemeManager.apply_mono_font(sub, 12, "medium")
			sub.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
			cvb.add_child(sub)
			_trophy_grid.add_child(card)

	for c in _archive_vbox.get_children():
		c.queue_free()
	var arch: Dictionary = mstate.get("archived_seasons", {})
	if arch.is_empty():
		var al := Label.new()
		al.text = "Completed seasons will be archived here."
		ThemeManager.apply_ui_font(al, 14, "regular")
		al.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		_archive_vbox.add_child(al)
	else:
		for i_key in range(arch.keys().size()):
			var s_key = arch.keys()[i_key]
			var s_obj: Dictionary = arch[s_key]
			var panel := PanelContainer.new()
			ThemeManager.apply_table_row_style(panel, i_key % 2 == 0, false, ThemeManager.COLOR_ACCENT_CYAN)
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 12)
			panel.add_child(hb)

			var sl := Label.new()
			sl.text = "SEASON %s — %s" % [
				str(s_key),
				_CareerConstants.get_league_label(str(s_obj.get("league", "amateur"))).to_upper(),
			]
			sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ThemeManager.apply_display_font(sl, 17, "bold")
			sl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
			hb.add_child(sl)

			var sr := Label.new()
			sr.text = "%d WINS  •  %.1f PTS" % [int(s_obj.get("wins", 0)), float(s_obj.get("points", 0.0))]
			ThemeManager.apply_mono_font(sr, 14, "bold")
			sr.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
			hb.add_child(sr)
			_archive_vbox.add_child(panel)


static func _fmt_tp(tp: int) -> String:
	if tp == 0:
		return "E"
	return ("+%d" % tp) if tp > 0 else str(tp)
