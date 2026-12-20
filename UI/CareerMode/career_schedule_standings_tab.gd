extends Control

## Screen 2: Schedule & Standings Tab — Broadcast Timeline, Zebra-Striped Leaderboards,
## 180+ OWGR, Shared Friends Ledger, and UIModalFrame Scouting Radar Modal.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerCourseService = preload("res://Utils/Career/career_course_service.gd")
const _CareerSeasonEngine = preload("res://Utils/Career/career_season_engine.gd")
const _CareerRivalsAndLegacy = preload("res://Utils/Career/career_rivals_and_legacy.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")
const _TouchScrollHelper = preload("res://Utils/touch_scroll_helper.gd")

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UITabPills = preload("res://UI/Components/ui_tab_pills.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")

const SUBVIEW_IDS: Array[String] = ["calendar", "standings", "owgr", "friends"]
const SUBVIEW_DEFS: Array[Dictionary] = [
	{"id": "calendar", "label": "Schedule Timeline", "icon": "calendar"},
	{"id": "standings", "label": "League Standings", "icon": "leaderboard_podium"},
	{"id": "owgr", "label": "World Rankings (OWGR)", "icon": "globe"},
	{"id": "friends", "label": "Shared Friends", "icon": "users_group"},
]

var _hub: Control = null
var _sub_pills: Control
var _batch_btn: Button
var _header_slot: Control
var _list_vbox: VBoxContainer
var _active_sub: String = "calendar"
var _cached_meta: Dictionary = {}
var _cached_mstate: Dictionary = {}


class _RadarSpiderChart extends Control:
	var axes_labels: Array[String] = ["PWR", "ACC", "APP", "SHORT", "PUTT", "CLUTCH"]
	var axes_values: Array[float] = [70.0, 70.0, 70.0, 70.0, 70.0, 70.0]
	var accent_color: Color = Color("#38BDF8")

	func _init() -> void:
		custom_minimum_size = Vector2(230, 220)

	func _draw() -> void:
		if size.x < 40.0 or size.y < 40.0:
			return
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.34
		var count := 6
		var font := ThemeManager.get_mono_font("bold")

		# Concentric hexagonal grid rings
		for ring in [0.25, 0.50, 0.75, 1.0]:
			var pts := PackedVector2Array()
			for i in range(count):
				var ang := -PI * 0.5 + float(i) * TAU / float(count)
				pts.append(center + Vector2(cos(ang), sin(ang)) * (radius * ring))
			pts.append(pts[0])
			draw_polyline(pts, Color(0.58, 0.64, 0.72, 0.22 if ring < 1.0 else 0.42), 1.0, true)

		# Axis spokes & labels
		for i in range(count):
			var ang := -PI * 0.5 + float(i) * TAU / float(count)
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(center, center + dir * radius, Color(0.58, 0.64, 0.72, 0.24), 1.0, true)
			if font != null:
				var lpos := center + dir * (radius + 20.0) - Vector2(26.0, -4.0)
				var txt := "%s %d" % [axes_labels[i], int(round(axes_values[i]))]
				draw_string(font, lpos, txt, HORIZONTAL_ALIGNMENT_CENTER, 52.0, 11, Color("#E2E8F0"))

		# Value polygon
		var poly := PackedVector2Array()
		for i in range(count):
			var ang := -PI * 0.5 + float(i) * TAU / float(count)
			var norm := clampf(axes_values[i] / 100.0, 0.08, 1.0)
			poly.append(center + Vector2(cos(ang), sin(ang)) * (radius * norm))

		draw_colored_polygon(poly, Color(accent_color.r, accent_color.g, accent_color.b, 0.26))
		var outline := poly.duplicate()
		outline.append(poly[0])
		draw_polyline(outline, accent_color, 2.0, true)
		for pt in poly:
			draw_circle(pt, 3.5, Color("#F8FAFC"))
			draw_circle(pt, 2.2, accent_color)


func _init(p_hub: Control = null) -> void:
	_hub = p_hub
	_build_ui()


func _get_cm() -> Node:
	return get_node_or_null("/root/CareerManager")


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
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.add_theme_constant_override("separation", 12)
	add_child(vb)

	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 12)
	vb.add_child(top_hb)

	_sub_pills = _UITabPills.new()
	_sub_pills.name = "ScheduleSubPills"
	_sub_pills.set_accent_color(ThemeManager.COLOR_ACCENT_CYAN)
	_sub_pills.set_tabs(SUBVIEW_DEFS, _active_sub)
	_sub_pills.tab_selected.connect(func(sid: String): _switch_subview(sid))
	top_hb.add_child(_sub_pills)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hb.add_child(spacer)

	_batch_btn = Button.new()
	_batch_btn.text = "Prepare All Season Venues"
	_batch_btn.custom_minimum_size = Vector2(245, 44)
	ThemeManager.apply_secondary_button_style(_batch_btn, 999)
	_UIIcons.apply_button_icon(_batch_btn, "cloud_sync", 16, ThemeManager.COLOR_ACCENT_CYAN)
	_apply_focus(_batch_btn)
	_batch_btn.pressed.connect(_on_batch_prepare_pressed)
	top_hb.add_child(_batch_btn)

	var card := PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_broadcast_card_style(card, ThemeManager.COLOR_ACCENT_CYAN, false, 12, 16)
	vb.add_child(card)

	var card_vb := VBoxContainer.new()
	card_vb.add_theme_constant_override("separation", 8)
	card.add_child(card_vb)

	_header_slot = VBoxContainer.new()
	card_vb.add_child(_header_slot)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(scroll)
	_TouchScrollHelper.attach_to(scroll)
	card_vb.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(_list_vbox)
	ThemeManager.pad_scroll_content(scroll)


func get_default_focus_control() -> Control:
	if _sub_pills != null:
		return _sub_pills.get_tab_button(_active_sub)
	return null


func refresh_view(meta: Dictionary, mstate: Dictionary) -> void:
	_cached_meta = meta
	_cached_mstate = mstate
	_switch_subview(_active_sub)


func _switch_subview(sub_id: String) -> void:
	_active_sub = sub_id
	if _sub_pills != null:
		_sub_pills.select_tab(sub_id, false)
	_batch_btn.visible = (sub_id == "calendar")
	_rebuild_rows()


func _rebuild_rows() -> void:
	for c in _header_slot.get_children():
		c.queue_free()
	for c in _list_vbox.get_children():
		c.queue_free()
	if _cached_meta.is_empty() or _cached_mstate.is_empty():
		return

	match _active_sub:
		"calendar":
			_render_calendar()
		"standings":
			_render_standings()
		"owgr":
			_render_owgr()
		"friends":
			_render_friends()


func _render_calendar() -> void:
	var sched: Array = _cached_mstate.get("season_schedule", [])
	var ev_map: Dictionary = _cached_mstate.get("season_events", {})
	var cur_idx := int(_cached_mstate.get("current_event_idx", 0))
	var req_holes := _CareerConstants.get_required_holes(str(_cached_meta.get("rules", {}).get("hole_length", "Full 18")))

	for i in range(sched.size()):
		var ev: Dictionary = sched[i]
		var slot_id := str(ev.get("event_slot_id", ""))
		var cslot: Dictionary = ev.get("course_slot", {})
		var etype := str(ev.get("event_type", _CareerConstants.EVENT_REGULAR))
		var is_major := (etype == _CareerConstants.EVENT_MAJOR or etype == _CareerConstants.EVENT_PLAYOFF)
		var is_live := (i == cur_idx)
		var installed := bool(_CareerCourseService.check_venue_installed(cslot, req_holes).get("installed", false))

		var row_panel := PanelContainer.new()
		var accent := ThemeManager.COLOR_ACCENT_EMERALD if is_live else (ThemeManager.COLOR_ACCENT_GOLD if is_major else Color.TRANSPARENT)
		ThemeManager.apply_broadcast_card_style(row_panel, accent, is_live or is_major, 10, 14)
		_list_vbox.add_child(row_panel)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 14)
		row_panel.add_child(hb)

		var wk_pill := _UIStatusPill.new()
		wk_pill.set_status("W%02d" % (i + 1), ThemeManager.COLOR_ACCENT_GOLD if is_major else (ThemeManager.COLOR_ACCENT_EMERALD if is_live else ThemeManager.COLOR_ACCENT_CYAN), is_live, "trophy" if is_major else "", true)
		hb.add_child(wk_pill)

		var info_vb := VBoxContainer.new()
		info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vb.add_theme_constant_override("separation", 2)
		hb.add_child(info_vb)

		var title_lbl := Label.new()
		title_lbl.text = str(ev.get("title", "Event")).to_upper() if is_major else str(ev.get("title", "Event"))
		ThemeManager.apply_display_font(title_lbl, 20 if is_major else 17, "bold")
		title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if is_major else ThemeManager.COLOR_TEXT_PRIMARY)
		info_vb.add_child(title_lbl)

		var venue_lbl := Label.new()
		venue_lbl.text = "%s • %d Rd(s) • %.1fx Pts" % [str(cslot.get("title", "TBD")), int(ev.get("total_rounds", 1)), float(ev.get("multiplier", 1.0))]
		ThemeManager.apply_ui_font(venue_lbl, 12, "semibold")
		venue_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		info_vb.add_child(venue_lbl)

		var ready_pill := _UIStatusPill.new()
		ready_pill.set_status("READY" if installed else "CACHED", ThemeManager.COLOR_ACCENT_EMERALD if installed else ThemeManager.COLOR_TEXT_MUTED, false, "check" if installed else "cloud_sync", false)
		hb.add_child(ready_pill)

		var status_pill := _UIStatusPill.new()
		if ev_map.has(slot_id):
			var rec: Dictionary = ev_map[slot_id]
			var pos := int(rec.get("pos", 99))
			var tp := int(rec.get("to_par", 0))
			var pcol := ThemeManager.COLOR_ACCENT_GOLD if pos <= 3 else (ThemeManager.COLOR_ACCENT_EMERALD if pos <= 10 else ThemeManager.COLOR_TEXT_SECONDARY)
			status_pill.set_status("POS #%d (%s)" % [pos, _fmt_tp(tp)], pcol, false, "medal_star" if pos <= 3 else "", true)
		elif is_live:
			status_pill.set_status("LIVE NOW", ThemeManager.COLOR_ACCENT_EMERALD, true, "play_triangle", false)
		else:
			status_pill.set_status("UPCOMING", ThemeManager.COLOR_ACCENT_CYAN, false, "", false)
		hb.add_child(status_pill)

		var has_results := ev_map.has(slot_id)
		if has_results or is_live:
			var res_btn := Button.new()
			res_btn.name = "EventLeaderboardBtn_%d" % i
			res_btn.text = "RESULTS" if has_results and not is_live else "LIVE STANDINGS"
			res_btn.focus_mode = Control.FOCUS_ALL
			res_btn.custom_minimum_size = Vector2(0, 30)
			ThemeManager.apply_secondary_button_style(res_btn, 999)
			ThemeManager.apply_ui_font(res_btn, 12, "semibold")
			_UIIcons.apply_button_icon(res_btn, "leaderboard_podium", 14, ThemeManager.COLOR_ACCENT_CYAN)
			res_btn.pressed.connect(_open_event_leaderboard_modal.bind(i))
			hb.add_child(res_btn)


## Returns the leaderboard rows to show for a schedule index, plus a subtitle.
func _get_event_leaderboard(sched_idx: int) -> Dictionary:
	var sched: Array = _cached_mstate.get("season_schedule", [])
	var ev_map: Dictionary = _cached_mstate.get("season_events", {})
	var ev: Dictionary = sched[sched_idx]
	var slot_id := str(ev.get("event_slot_id", ""))
	var rec: Dictionary = ev_map.get(slot_id, {})
	var is_live := sched_idx == int(_cached_mstate.get("current_event_idx", 0)) and str(rec.get("status", "")) != "finished" and str(rec.get("status", "")) != "CUT"

	if is_live:
		var cm := _get_cm()
		if cm != null:
			var mc: Variant = cm.get_match_controller()
			if mc != null and mc.has_method("get_live_event_leaderboard_preview"):
				var preview: Dictionary = mc.get_live_event_leaderboard_preview(cm, ev)
				if not preview.get("rows", []).is_empty():
					return preview
		var rows: Array = rec.get("leaderboard", [])
		if rows.is_empty():
			return {"rows": [], "sub": "LIVE • Ready to tee off.", "is_live": true}
		return {"rows": rows, "sub": "LIVE • After round %d of %d" % [int(rec.get("thru_round", 2)) - 1, int(ev.get("total_rounds", 1))], "is_live": true}

	var past_rows: Array = rec.get("leaderboard", [])
	var status := "FINAL" if str(rec.get("status", "")) == "finished" else "FINAL • You missed the cut"
	if past_rows.is_empty():
		return {"rows": [], "sub": "%s • Detailed results weren't recorded for this event." % status, "is_live": false}
	return {"rows": past_rows, "sub": status, "is_live": false}


func _open_event_leaderboard_modal(sched_idx: int) -> void:
	var sched: Array = _cached_mstate.get("season_schedule", [])
	if sched_idx < 0 or sched_idx >= sched.size():
		return
	var ev: Dictionary = sched[sched_idx]
	var data := _get_event_leaderboard(sched_idx)
	var is_live := bool(data.get("is_live", false))

	var modal := _UIModalFrame.new()
	modal.configure(str(ev.get("title", "Event")).to_upper(), "leaderboard_podium", 700.0, ThemeManager.COLOR_ACCENT_EMERALD, 560.0)

	var sub := Label.new()
	sub.text = str(data["sub"])
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(sub, 13, "bold")
	sub.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	modal.body_container.add_child(sub)

	var rows: Array = data["rows"]
	var human_row: Dictionary = {}
	for r in rows:
		if r is Dictionary and bool(r.get("is_human", false)):
			human_row = r
			break
	if not human_row.is_empty():
		var you_pc := PanelContainer.new()
		var you_st := StyleBoxFlat.new()
		you_st.bg_color = Color(ThemeManager.COLOR_ACCENT_EMERALD.r, ThemeManager.COLOR_ACCENT_EMERALD.g, ThemeManager.COLOR_ACCENT_EMERALD.b, 0.16)
		you_st.border_width_left = 3
		you_st.border_color = ThemeManager.COLOR_ACCENT_GOLD
		you_st.set_corner_radius_all(6)
		you_st.content_margin_left = 12
		you_st.content_margin_right = 12
		you_st.content_margin_top = 6
		you_st.content_margin_bottom = 6
		you_pc.add_theme_stylebox_override("panel", you_st)
		var yhb := HBoxContainer.new()
		yhb.add_theme_constant_override("separation", 14)
		you_pc.add_child(yhb)
		var y_pos := Label.new()
		y_pos.text = "YOUR POS: %s" % (str(human_row.get("pos_label", human_row.get("rank", "-"))) if bool(human_row.get("made_cut", true)) else "CUT")
		ThemeManager.apply_ui_font(y_pos, 13, "bold")
		y_pos.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
		yhb.add_child(y_pos)
		var y_nm := Label.new()
		y_nm.text = str(human_row.get("name", "You"))
		y_nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_ui_font(y_nm, 13, "bold")
		y_nm.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		yhb.add_child(y_nm)
		if is_live:
			var y_thru := Label.new()
			var yt_raw := str(human_row.get("thru_label", ""))
			y_thru.text = "THRU: %s" % (yt_raw if not yt_raw.is_empty() else "-")
			ThemeManager.apply_ui_font(y_thru, 12, "semibold")
			y_thru.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
			yhb.add_child(y_thru)
		var y_sc := Label.new()
		y_sc.text = _fmt_tp(int(human_row.get("to_par", 0)))
		ThemeManager.apply_ui_font(y_sc, 13, "bold")
		y_sc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
		yhb.add_child(y_sc)
		modal.body_container.add_child(you_pc)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 340)
	_TouchScrollHelper.attach_to(scroll)
	modal.body_container.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 3)
	scroll.add_child(vb)

	var hdr := _make_lb_row("POS", "GOLFER", "SCORE", "PROJ PTS" if is_live else "PTS", false, true, "THRU" if is_live else "")
	vb.add_child(hdr)
	for row in rows:
		var made := bool(row.get("made_cut", true))
		var pts := float(row.get("points", row.get("points_awarded", 0.0)))
		var tp := int(row.get("to_par", 0))
		var thru_txt := ""
		if is_live:
			var raw_thru := str(row.get("thru_label", ""))
			if raw_thru.is_empty():
				var t_int := int(row.get("thru", 0))
				thru_txt = str(t_int) if t_int > 0 else "-"
			else:
				thru_txt = raw_thru
		vb.add_child(_make_lb_row(
			str(row.get("pos_label", row.get("rank", "-"))) if made else "CUT",
			str(row.get("name", "?")),
			_fmt_tp(tp),
			("%.1f" % pts) if pts > 0.0 else "-",
			bool(row.get("is_human", false)),
			false,
			thru_txt,
			tp))

	var close_btn: Button = modal.add_footer_button("Close", "secondary", func(): modal.close())
	var host: Node = _hub if _hub != null else self
	host.add_child(modal)
	modal.open(close_btn)


func _make_lb_row(pos: String, nm: String, score: String, pts: String, highlight: bool, is_header: bool, thru: String = "", score_to_par: int = 0) -> Control:
	var pc := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(ThemeManager.COLOR_ACCENT_EMERALD.r, ThemeManager.COLOR_ACCENT_EMERALD.g, ThemeManager.COLOR_ACCENT_EMERALD.b, 0.18) if highlight else Color(0.06, 0.09, 0.14, 0.7 if not is_header else 0.0)
	st.set_corner_radius_all(6)
	st.content_margin_left = 10
	st.content_margin_right = 10
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", st)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	pc.add_child(hb)
	var show_thru := not thru.is_empty()
	var specs: Array = []
	if show_thru:
		specs = [
			[pos, 56, HORIZONTAL_ALIGNMENT_LEFT, "pos"],
			[nm, 0, HORIZONTAL_ALIGNMENT_LEFT, "name"],
			[thru, 60, HORIZONTAL_ALIGNMENT_RIGHT, "thru"],
			[score, 66, HORIZONTAL_ALIGNMENT_RIGHT, "score"],
			[pts, 74, HORIZONTAL_ALIGNMENT_RIGHT, "pts"],
		]
	else:
		specs = [
			[pos, 60, HORIZONTAL_ALIGNMENT_LEFT, "pos"],
			[nm, 0, HORIZONTAL_ALIGNMENT_LEFT, "name"],
			[score, 70, HORIZONTAL_ALIGNMENT_RIGHT, "score"],
			[pts, 70, HORIZONTAL_ALIGNMENT_RIGHT, "pts"],
		]
	for s in specs:
		var l := Label.new()
		l.text = str(s[0])
		if int(s[1]) > 0:
			l.custom_minimum_size = Vector2(int(s[1]), 0)
		else:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.horizontal_alignment = s[2]
		var col_kind := str(s[3])
		ThemeManager.apply_ui_font(l, 11 if is_header else 14, "bold" if (is_header or highlight or col_kind == "score") else "medium")
		var fcol := ThemeManager.COLOR_TEXT_DIM if is_header else ThemeManager.COLOR_TEXT_PRIMARY
		if not is_header:
			if highlight and (col_kind == "pos" or col_kind == "name" or col_kind == "score"):
				fcol = ThemeManager.COLOR_TEXT_GOLD
			elif col_kind == "score":
				fcol = ThemeManager.COLOR_TEXT_SUCCESS if score_to_par < 0 else (ThemeManager.COLOR_ACCENT_CRIMSON if score_to_par > 0 else ThemeManager.COLOR_TEXT_PRIMARY)
			elif col_kind == "thru":
				fcol = ThemeManager.COLOR_TEXT_MUTED
		l.add_theme_color_override("font_color", fcol)
		hb.add_child(l)
	return pc


func _add_table_header(cols: Array) -> void:
	var hdr := PanelContainer.new()
	ThemeManager.apply_table_header_style(hdr)
	_header_slot.add_child(hdr)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	hdr.add_child(hb)
	for col in cols:
		var lbl := Label.new()
		lbl.text = str(col["label"])
		if int(col.get("width", 0)) > 0:
			lbl.custom_minimum_size = Vector2(int(col["width"]), 0)
		else:
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.horizontal_alignment = col.get("align", HORIZONTAL_ALIGNMENT_LEFT)
		ThemeManager.apply_ui_font(lbl, 11, "bold")
		lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
		hb.add_child(lbl)


func _make_table_row_button(is_even: bool, is_human: bool, clickable: bool) -> Array:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 44)
	btn.text = ""
	btn.disabled = not clickable
	_apply_focus(btn)

	var bg := Color(0.055, 0.086, 0.133, 0.85) if is_even else Color(0.075, 0.118, 0.175, 0.85)
	var border := ThemeManager.COLOR_BORDER_SUBTLE
	if is_human:
		bg = Color(ThemeManager.COLOR_ACCENT_EMERALD.r, ThemeManager.COLOR_ACCENT_EMERALD.g, ThemeManager.COLOR_ACCENT_EMERALD.b, 0.16)
		border = Color(ThemeManager.COLOR_ACCENT_EMERALD.r, ThemeManager.COLOR_ACCENT_EMERALD.g, ThemeManager.COLOR_ACCENT_EMERALD.b, 0.72)

	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(1)
	if is_human:
		normal.border_width_left = 3
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6

	var hover := normal.duplicate()
	hover.bg_color = bg.lightened(0.08)
	hover.border_color = ThemeManager.COLOR_ACCENT_CYAN if clickable else border

	var focus := hover.duplicate()
	focus.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus.set_border_width_all(2)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("disabled", normal)
	btn.add_theme_stylebox_override("focus", focus)

	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.add_theme_constant_override("separation", 12)
	hb.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.add_child(hb)

	var pad := MarginContainer.new()
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 12)
	pad.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.remove_child(hb)
	btn.add_child(pad)
	pad.add_child(hb)
	return [btn, hb]


func _render_standings() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var cid := str(_cached_meta.get("career_id", ""))
	var s_num := int(_cached_mstate.get("current_season", 1))
	var lg := str(_cached_mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR))
	var golfers: Array = cm.get_all_universe_golfers(cid, s_num)
	var ai_pts: Dictionary = _cached_mstate.get("ai_season_standings", {})

	var rows: Array[Dictionary] = [{
		"entity_id": str(_cached_mstate.get("member_key", "you")),
		"name": "%s (YOU)" % str(_cached_mstate.get("player_name", "Player")),
		"points": float(_cached_mstate.get("season_points", 0.0)),
		"is_human": true,
		"golfer": {},
	}]
	for g in golfers:
		if str(g.get("current_league", g.get("initial_league", ""))) == lg:
			var gid := str(g.get("golfer_id", ""))
			rows.append({
				"entity_id": gid,
				"name": str(g.get("name", gid)),
				"points": float(ai_pts.get(gid, 0.0)),
				"is_human": false,
				"golfer": g,
			})

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if is_equal_approx(float(a["points"]), float(b["points"])):
			return str(a["name"]) < str(b["name"])
		return float(a["points"]) > float(b["points"])
	)

	_add_table_header([
		{"label": "RANK", "width": 78, "align": HORIZONTAL_ALIGNMENT_LEFT},
		{"label": "GOLFER", "width": 0, "align": HORIZONTAL_ALIGNMENT_LEFT},
		{"label": "TOUR STATUS", "width": 230, "align": HORIZONTAL_ALIGNMENT_LEFT},
		{"label": "POINTS", "width": 110, "align": HORIZONTAL_ALIGNMENT_RIGHT},
	])

	var zones := _CareerSeasonEngine.evaluate_standings_status_zones(lg, rows)
	for i in range(rows.size()):
		var r := rows[i]
		var eid := str(r["entity_id"])
		var is_human := bool(r["is_human"])
		var z: Dictionary = zones.get(eid, {"zone": "safe", "label": "Safe"})
		var z_col := ThemeManager.COLOR_TEXT_SECONDARY
		match str(z.get("zone", "safe")):
			"promote": z_col = ThemeManager.COLOR_TEXT_SUCCESS
			"bubble": z_col = ThemeManager.COLOR_TEXT_WARNING
			"danger", "qschool": z_col = ThemeManager.COLOR_TEXT_DANGER

		var row_pair := _make_table_row_button(i % 2 == 0, is_human, not is_human and not r["golfer"].is_empty())
		var btn: Button = row_pair[0]
		var hb: HBoxContainer = row_pair[1]

		var rank_hb := HBoxContainer.new()
		rank_hb.custom_minimum_size = Vector2(78, 0)
		rank_hb.add_theme_constant_override("separation", 6)
		rank_hb.mouse_filter = Control.MOUSE_FILTER_PASS
		hb.add_child(rank_hb)
		if i < 3:
			var m_col := Color("#FBBF24") if i == 0 else (Color("#CBD5E1") if i == 1 else Color("#D97706"))
			rank_hb.add_child(_UIIcons.create_icon_rect("medal_star", 16, m_col))
		var rank_lbl := Label.new()
		rank_lbl.text = "#%d" % (i + 1)
		rank_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_mono_font(rank_lbl, 14, "bold")
		rank_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if i < 3 else ThemeManager.COLOR_TEXT_PRIMARY)
		rank_hb.add_child(rank_lbl)

		var name_lbl := Label.new()
		name_lbl.text = str(r["name"])
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_ui_font(name_lbl, 14, "bold" if is_human else "semibold")
		name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS if is_human else ThemeManager.COLOR_TEXT_PRIMARY)
		hb.add_child(name_lbl)

		var zone_lbl := Label.new()
		zone_lbl.text = str(z.get("label", ""))
		zone_lbl.custom_minimum_size = Vector2(230, 0)
		zone_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		zone_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_ui_font(zone_lbl, 12, "semibold")
		zone_lbl.add_theme_color_override("font_color", z_col)
		hb.add_child(zone_lbl)

		var pts_lbl := Label.new()
		pts_lbl.text = "%.1f" % float(r["points"])
		pts_lbl.custom_minimum_size = Vector2(110, 0)
		pts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pts_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_mono_font(pts_lbl, 14, "bold")
		pts_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if is_human else ThemeManager.COLOR_TEXT_PRIMARY)
		hb.add_child(pts_lbl)

		if not is_human and not r["golfer"].is_empty():
			var g_ref: Dictionary = r["golfer"]
			btn.pressed.connect(func(): _open_golfer_bio_modal(g_ref))
		_list_vbox.add_child(btn)


func _render_owgr() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var cid := str(_cached_meta.get("career_id", ""))
	var s_num := int(_cached_mstate.get("current_season", 1))
	var golfers: Array = cm.get_all_universe_golfers(cid, s_num)
	var entries: Array[Dictionary] = [{
		"entity_id": str(_cached_mstate.get("member_key", "you")),
		"name": "%s (YOU)" % str(_cached_mstate.get("player_name", "Player")),
		"league": str(_cached_mstate.get("current_league", "amateur")),
		"owgr": float(_cached_mstate.get("owgr_points", 0.0)),
		"golfer": {},
	}]
	for g in golfers:
		var ovr := float(g.get("ratings", {}).get("overall", 70))
		var prior_wins := int(g.get("historical_prior", {}).get("pro_wins", 0))
		var base_owgr := float(g.get("owgr_points", maxf(1.0, (ovr - 50.0) * 4.5 + float(prior_wins) * 6.0)))
		entries.append({
			"entity_id": str(g.get("golfer_id", "")),
			"name": str(g.get("name", "")),
			"league": str(g.get("current_league", g.get("initial_league", "pro"))),
			"owgr": snappedf(base_owgr, 0.01),
			"golfer": g,
		})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["owgr"]) > float(b["owgr"])
	)

	_add_table_header([
		{"label": "WORLD", "width": 84, "align": HORIZONTAL_ALIGNMENT_LEFT},
		{"label": "GOLFER", "width": 0, "align": HORIZONTAL_ALIGNMENT_LEFT},
		{"label": "TOUR", "width": 90, "align": HORIZONTAL_ALIGNMENT_CENTER},
		{"label": "OWGR PTS", "width": 120, "align": HORIZONTAL_ALIGNMENT_RIGHT},
	])

	for i in range(entries.size()):
		var e := entries[i]
		var is_human: bool = (e["golfer"] as Dictionary).is_empty()
		var row_pair := _make_table_row_button(i % 2 == 0, is_human, not is_human)
		var btn: Button = row_pair[0]
		var hb: HBoxContainer = row_pair[1]

		var rank_hb := HBoxContainer.new()
		rank_hb.custom_minimum_size = Vector2(84, 0)
		rank_hb.add_theme_constant_override("separation", 6)
		rank_hb.mouse_filter = Control.MOUSE_FILTER_PASS
		hb.add_child(rank_hb)
		if i < 3:
			var m_col := Color("#FBBF24") if i == 0 else (Color("#CBD5E1") if i == 1 else Color("#D97706"))
			rank_hb.add_child(_UIIcons.create_icon_rect("medal_star", 16, m_col))
		var rlbl := Label.new()
		rlbl.text = "#%03d" % (i + 1)
		rlbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_mono_font(rlbl, 14, "bold")
		rlbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if i < 3 else ThemeManager.COLOR_TEXT_PRIMARY)
		rank_hb.add_child(rlbl)

		var nlbl := Label.new()
		nlbl.text = str(e["name"])
		nlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nlbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nlbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_ui_font(nlbl, 14, "bold" if is_human else "semibold")
		nlbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS if is_human else ThemeManager.COLOR_TEXT_PRIMARY)
		hb.add_child(nlbl)

		var tlbl := Label.new()
		tlbl.text = _CareerConstants.get_league_short_code(str(e["league"]))
		tlbl.custom_minimum_size = Vector2(90, 0)
		tlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tlbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_mono_font(tlbl, 13, "bold")
		tlbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
		hb.add_child(tlbl)

		var plbl := Label.new()
		plbl.text = "%.2f" % float(e["owgr"])
		plbl.custom_minimum_size = Vector2(120, 0)
		plbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		plbl.mouse_filter = Control.MOUSE_FILTER_PASS
		ThemeManager.apply_mono_font(plbl, 14, "bold")
		plbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if is_human else ThemeManager.COLOR_TEXT_PRIMARY)
		hb.add_child(plbl)

		if not is_human:
			var g_ref: Dictionary = e["golfer"]
			btn.pressed.connect(func(): _open_golfer_bio_modal(g_ref))
		_list_vbox.add_child(btn)


func _render_friends() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var sync = cm.get_sync_service()
	var peers: Array = sync.get_all_peer_statuses(str(_cached_meta.get("career_id", "")), str(_cached_mstate.get("member_key", ""))) if sync != null else []
	if peers.is_empty():
		var lbl := Label.new()
		lbl.text = "No other local or cloud members in this career yet. Add local profiles in Career Vault or share your 6-char Join Code!"
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_ui_font(lbl, 14, "regular")
		lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		_list_vbox.add_child(lbl)
		return
	for i in range(peers.size()):
		var p: Dictionary = peers[i]
		var panel := PanelContainer.new()
		ThemeManager.apply_table_row_style(panel, i % 2 == 0, false, ThemeManager.COLOR_ACCENT_CYAN)
		_list_vbox.add_child(panel)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		panel.add_child(hb)

		var l := Label.new()
		l.text = "%s (%s) • Season %d %s • %s" % [
			str(p.get("player_name", "Friend")),
			"Local" if bool(p.get("is_local", false)) else "Cloud",
			int(p.get("current_season", 1)),
			_CareerConstants.get_league_label(str(p.get("current_league", "amateur"))),
			str(p.get("current_event_title", "")),
		]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_ui_font(l, 14, "semibold")
		l.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		hb.add_child(l)

		var stats := Label.new()
		stats.text = "%dW • %.1f OWGR" % [int(p.get("wins_total", 0)), float(p.get("owgr_points", 0.0))]
		ThemeManager.apply_mono_font(stats, 14, "bold")
		stats.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
		hb.add_child(stats)


func _open_golfer_bio_modal(golfer: Dictionary) -> void:
	var modal := _UIModalFrame.new()
	var nick := str(golfer.get("nickname", ""))
	var title_txt := "%s (%s)" % [str(golfer.get("name", "Golfer")), str(golfer.get("country", "USA"))]
	modal.configure(title_txt.to_upper(), "user_avatar", 680.0, ThemeManager.COLOR_ACCENT_CYAN, 560.0)

	# Top Identity Strip
	var id_hb := HBoxContainer.new()
	id_hb.add_theme_constant_override("separation", 14)
	modal.body_container.add_child(id_hb)

	var av_idx := int(golfer.get("avatar_idx", 1))
	var av_path := _CareerGolferGenerator.get_avatar_path(av_idx)
	var av_frame := PanelContainer.new()
	av_frame.custom_minimum_size = Vector2(64, 64)
	var av_st := StyleBoxFlat.new()
	av_st.bg_color = Color(0.06, 0.10, 0.16, 0.95)
	av_st.border_color = ThemeManager.COLOR_ACCENT_CYAN
	av_st.set_border_width_all(2)
	av_st.set_corner_radius_all(999)
	av_st.set_content_margin_all(4)
	av_frame.add_theme_stylebox_override("panel", av_st)
	var av_rect := TextureRect.new()
	av_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	av_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if ResourceLoader.exists(av_path):
		av_rect.texture = load(av_path)
	av_frame.add_child(av_rect)
	id_hb.add_child(av_frame)

	var id_vb := VBoxContainer.new()
	id_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	id_vb.add_theme_constant_override("separation", 4)
	id_hb.add_child(id_vb)

	var sub_lbl := Label.new()
	var arch: String = str(_CareerConstants.ARCHETYPE_LABELS.get(str(golfer.get("archetype", "")), "Tour Contender"))
	sub_lbl.text = "%s%s" % [("\"%s\" • " % nick) if not nick.is_empty() else "", str(arch)]
	ThemeManager.apply_ui_font(sub_lbl, 14, "bold")
	sub_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	id_vb.add_child(sub_lbl)

	var bio := Label.new()
	bio.text = str(golfer.get("bio", ""))
	bio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(bio, 13, "regular")
	bio.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	id_vb.add_child(bio)

	var r: Dictionary = golfer.get("ratings", {})
	var ovr_pill := _UIStatusPill.new()
	ovr_pill.set_status("OVR %d" % int(r.get("overall", 70)), ThemeManager.COLOR_ACCENT_GOLD, false, "medal_star", true)
	id_hb.add_child(ovr_pill)

	# Split: 6-Axis Scouting Radar Chart + Season / H2H Stats
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 18)
	modal.body_container.add_child(split)

	var radar := _RadarSpiderChart.new()
	radar.axes_values = [
		float(r.get("driving_power", 70)),
		float(r.get("driving_accuracy", 70)),
		float(r.get("approach_precision", 70)),
		float(r.get("short_game_touch", 70)),
		float(r.get("putting_clutch", 70)),
		float(r.get("composure", 70)),
	]
	split.add_child(radar)

	var stats_vb := VBoxContainer.new()
	stats_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_vb.add_theme_constant_override("separation", 8)
	split.add_child(stats_vb)

	var gid := str(golfer.get("golfer_id", ""))
	var h2h: Dictionary = _cached_mstate.get("rivals", {}).get("h2h_records", {}).get(gid, {"wins": 0, "losses": 0, "ties": 0})
	var h2h_pill := _UIStatusPill.new()
	h2h_pill.set_status("H2H VS YOU: %dW - %dL - %dT" % [int(h2h.get("wins", 0)), int(h2h.get("losses", 0)), int(h2h.get("ties", 0))], ThemeManager.COLOR_ACCENT_EMERALD, false, "swords", true)
	stats_vb.add_child(h2h_pill)

	var stat_rows := [
		["Driving Power", int(r.get("driving_power", 70))],
		["Driving Accuracy", int(r.get("driving_accuracy", 70))],
		["Approach Precision", int(r.get("approach_precision", 70))],
		["Short Game Touch", int(r.get("short_game_touch", 70))],
		["Putting Clutch", int(r.get("putting_clutch", 70))],
		["Composure", int(r.get("composure", 70))],
	]
	for sr in stat_rows:
		var r_hb := HBoxContainer.new()
		stats_vb.add_child(r_hb)
		var kl := Label.new()
		kl.text = str(sr[0])
		kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_ui_font(kl, 13, "regular")
		kl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		r_hb.add_child(kl)
		var vl := Label.new()
		vl.text = str(sr[1])
		ThemeManager.apply_mono_font(vl, 13, "bold")
		vl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
		r_hb.add_child(vl)

	modal.add_footer_button("Close", "secondary", func(): modal.close())
	var rival_btn: Button = modal.add_footer_button("Set as Active Rival", "primary", func():
		_CareerRivalsAndLegacy.set_active_rival(_cached_mstate, gid)
		var cm := _get_cm()
		if cm != null:
			cm.save_active_member_state(_cached_mstate)
		modal.close()
		if _hub != null:
			_hub.show_toast("Active Rival set to %s!" % str(golfer.get("name", "")), "success")
	, 190.0)
	_UIIcons.apply_button_icon(rival_btn, "swords", 16, ThemeManager.COLOR_TEXT_PRIMARY)

	var host_parent := _hub if _hub != null else self
	host_parent.add_child(modal)
	modal.open(rival_btn)


func _on_batch_prepare_pressed() -> void:
	var sched: Array = _cached_mstate.get("season_schedule", [])
	var cur_idx := int(_cached_mstate.get("current_event_idx", 0))
	var req_holes := _CareerConstants.get_required_holes(str(_cached_meta.get("rules", {}).get("hole_length", "Full 18")))
	_batch_btn.disabled = true
	for i in range(cur_idx, sched.size()):
		var cslot: Dictionary = sched[i].get("course_slot", {})
		_batch_btn.text = "Preparing %d/%d..." % [i - cur_idx + 1, sched.size() - cur_idx]
		await _CareerCourseService.download_and_prepare_venue(get_tree(), cslot, Callable(), req_holes)
	_batch_btn.disabled = false
	_batch_btn.text = "Prepare All Season Venues"
	_rebuild_rows()
	if _hub != null:
		_hub.show_toast("All remaining season venues are ready!", "success")


static func _fmt_tp(tp: int) -> String:
	if tp == 0:
		return "E"
	return ("+%d" % tp) if tp > 0 else str(tp)
