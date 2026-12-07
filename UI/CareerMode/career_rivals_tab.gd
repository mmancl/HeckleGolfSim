extends Control

## Screen 3: Rivals & Showdowns Tab — Fight-Night Split Vs. Showdown, 5-Segment Tension Meter,
## Tale-of-the-Tape Comparison Bars, 24 Tier Boss Cards, and Dynamic Emergent Rivalries.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")
const _CareerRivalsAndLegacy = preload("res://Utils/Career/career_rivals_and_legacy.gd")
const _CareerCaddieAnalytics = preload("res://Utils/Career/career_caddie_analytics.gd")
const _TouchScrollHelper = preload("res://Utils/touch_scroll_helper.gd")

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")

var _hub: Control = null
var _player_avatar: TextureRect
var _player_name_lbl: Label
var _player_score_lbl: Label
var _rival_avatar: TextureRect
var _rival_name_lbl: Label
var _rival_meta_lbl: Label
var _rival_score_lbl: Label
var _rival_ovr_pill: Control
var _clash_series_lbl: Label
var _heat_lbl: Label
var _heat_segments: Array[ColorRect] = []
var _clash_quote_lbl: Label
var _tape_vbox: VBoxContainer
var _ladder_grid: GridContainer
var _emergent_hbox: HBoxContainer
var _first_focus_btn: Button = null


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

	# Top Panel: Fight-Night Split Vs. Showdown Hero Card (Pinned)
	var top_card := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(top_card, ThemeManager.COLOR_ACCENT_CRIMSON, true, 14, 16)
	vb.add_child(top_card)

	var hero_vb := VBoxContainer.new()
	hero_vb.add_theme_constant_override("separation", 14)
	top_card.add_child(hero_vb)

	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 16)
	hero_vb.add_child(split)

	# Left Corner: Player
	var p_panel := PanelContainer.new()
	p_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_card_panel_style(p_panel, true, 12, 14, 12, 14, 12)
	split.add_child(p_panel)

	var p_hb := HBoxContainer.new()
	p_hb.add_theme_constant_override("separation", 12)
	p_panel.add_child(p_hb)

	var p_av_bundle := _make_avatar_frame("res://assets/images/avatars/avatar_1.svg", 64, ThemeManager.COLOR_ACCENT_EMERALD)
	_player_avatar = p_av_bundle[1]
	p_hb.add_child(p_av_bundle[0])

	var p_vb := VBoxContainer.new()
	p_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_vb.add_theme_constant_override("separation", 4)
	p_hb.add_child(p_vb)

	var you_tag := Label.new()
	you_tag.text = "CHALLENGER • YOU"
	ThemeManager.apply_ui_font(you_tag, 11, "bold")
	you_tag.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_EMERALD)
	p_vb.add_child(you_tag)

	_player_name_lbl = Label.new()
	_player_name_lbl.text = "PLAYER"
	ThemeManager.apply_display_font(_player_name_lbl, 26, "bold")
	_player_name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	p_vb.add_child(_player_name_lbl)

	_player_score_lbl = Label.new()
	_player_score_lbl.text = "0 PTS"
	ThemeManager.apply_mono_font(_player_score_lbl, 22, "bold")
	_player_score_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_EMERALD)
	p_hb.add_child(_player_score_lbl)

	# Center VS & 5-Segment Tension Meter
	var center_vb := VBoxContainer.new()
	center_vb.custom_minimum_size = Vector2(260, 0)
	center_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	center_vb.add_theme_constant_override("separation", 6)
	split.add_child(center_vb)

	var vs_hb := HBoxContainer.new()
	vs_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vs_hb.add_theme_constant_override("separation", 8)
	center_vb.add_child(vs_hb)
	vs_hb.add_child(_UIIcons.create_icon_rect("swords", 24, ThemeManager.COLOR_ACCENT_CRIMSON))
	var vs_lbl := Label.new()
	vs_lbl.text = "VS"
	ThemeManager.apply_display_font(vs_lbl, 30, "extrabold")
	vs_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_GOLD)
	vs_hb.add_child(vs_lbl)

	_clash_series_lbl = Label.new()
	_clash_series_lbl.text = "EVENT 0 OF 5 • FIRST TO 100"
	_clash_series_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemeManager.apply_mono_font(_clash_series_lbl, 11, "bold")
	_clash_series_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	center_vb.add_child(_clash_series_lbl)

	var heat_row := HBoxContainer.new()
	heat_row.alignment = BoxContainer.ALIGNMENT_CENTER
	heat_row.add_theme_constant_override("separation", 4)
	center_vb.add_child(heat_row)
	for i in range(5):
		var seg := ColorRect.new()
		seg.custom_minimum_size = Vector2(40, 8)
		seg.color = Color(0.18, 0.24, 0.34, 1.0)
		heat_row.add_child(seg)
		_heat_segments.append(seg)

	_heat_lbl = Label.new()
	_heat_lbl.text = "RIVALRY HEAT: BREWING"
	_heat_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemeManager.apply_ui_font(_heat_lbl, 11, "bold")
	_heat_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CRIMSON)
	center_vb.add_child(_heat_lbl)

	# Right Corner: Active Rival
	var r_panel := PanelContainer.new()
	r_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_broadcast_card_style(r_panel, ThemeManager.COLOR_ACCENT_CRIMSON, false, 12, 14)
	split.add_child(r_panel)

	var r_hb := HBoxContainer.new()
	r_hb.add_theme_constant_override("separation", 12)
	r_panel.add_child(r_hb)

	_rival_score_lbl = Label.new()
	_rival_score_lbl.text = "0 PTS"
	ThemeManager.apply_mono_font(_rival_score_lbl, 22, "bold")
	_rival_score_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CRIMSON)
	r_hb.add_child(_rival_score_lbl)

	var r_vb := VBoxContainer.new()
	r_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_vb.add_theme_constant_override("separation", 4)
	r_hb.add_child(r_vb)

	var r_top_hb := HBoxContainer.new()
	r_top_hb.add_theme_constant_override("separation", 8)
	r_vb.add_child(r_top_hb)

	_rival_meta_lbl = Label.new()
	_rival_meta_lbl.text = "USA • ACTIVE RIVAL"
	_rival_meta_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_ui_font(_rival_meta_lbl, 11, "bold")
	_rival_meta_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_GOLD)
	r_top_hb.add_child(_rival_meta_lbl)

	_rival_ovr_pill = _UIStatusPill.new()
	r_top_hb.add_child(_rival_ovr_pill)

	_rival_name_lbl = Label.new()
	_rival_name_lbl.text = "RIVAL"
	ThemeManager.apply_display_font(_rival_name_lbl, 26, "bold")
	_rival_name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	r_vb.add_child(_rival_name_lbl)

	var r_av_bundle := _make_avatar_frame("res://assets/images/avatars/avatar_2.svg", 64, ThemeManager.COLOR_ACCENT_CRIMSON)
	_rival_avatar = r_av_bundle[1]
	r_hb.add_child(r_av_bundle[0])

	# Quote Bubble + Tale of the Tape
	var quote_box := PanelContainer.new()
	ThemeManager.apply_table_header_style(quote_box)
	hero_vb.add_child(quote_box)
	_clash_quote_lbl = Label.new()
	_clash_quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_clash_quote_lbl, 13, "semibold")
	_clash_quote_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	quote_box.add_child(_clash_quote_lbl)

	_tape_vbox = VBoxContainer.new()
	_tape_vbox.add_theme_constant_override("separation", 6)
	hero_vb.add_child(_tape_vbox)

	# Bottom Grid: 24 Tier Rivals Ladder (Scrollable)
	var ladder_card := PanelContainer.new()
	ladder_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_broadcast_card_style(ladder_card, ThemeManager.COLOR_ACCENT_CYAN, false, 12, 16)
	vb.add_child(ladder_card)

	var ladder_scroll := ScrollContainer.new()
	ladder_scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(ladder_scroll)
	_TouchScrollHelper.attach_to(ladder_scroll)
	ladder_card.add_child(ladder_scroll)

	var inner_vb := VBoxContainer.new()
	inner_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner_vb.add_theme_constant_override("separation", 12)
	ladder_scroll.add_child(inner_vb)
	ThemeManager.pad_scroll_content(ladder_scroll)

	var lad_hdr := HBoxContainer.new()
	lad_hdr.add_theme_constant_override("separation", 8)
	inner_vb.add_child(lad_hdr)
	lad_hdr.add_child(_UIIcons.create_icon_rect("crown", 18, ThemeManager.COLOR_ACCENT_GOLD))
	var lad_lbl := Label.new()
	lad_lbl.text = "24 TIER RIVALS LADDER (SELECT TO CHALLENGE)"
	ThemeManager.apply_display_font(lad_lbl, 20, "bold")
	lad_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	lad_hdr.add_child(lad_lbl)

	_ladder_grid = GridContainer.new()
	_ladder_grid.columns = 4
	_ladder_grid.add_theme_constant_override("h_separation", 10)
	_ladder_grid.add_theme_constant_override("v_separation", 10)
	_ladder_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner_vb.add_child(_ladder_grid)

	var em_hdr := HBoxContainer.new()
	em_hdr.add_theme_constant_override("separation", 8)
	inner_vb.add_child(em_hdr)
	em_hdr.add_child(_UIIcons.create_icon_rect("swords", 18, ThemeManager.COLOR_ACCENT_GOLD))
	var em_lbl := Label.new()
	em_lbl.text = "EMERGENT RIVALRIES"
	ThemeManager.apply_display_font(em_lbl, 18, "bold")
	em_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	em_hdr.add_child(em_lbl)

	_emergent_hbox = HBoxContainer.new()
	_emergent_hbox.add_theme_constant_override("separation", 10)
	inner_vb.add_child(_emergent_hbox)


func _make_avatar_frame(path: String, size_px: int, ring_col: Color) -> Array:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(size_px + 8, size_px + 8)
	frame.mouse_filter = Control.MOUSE_FILTER_PASS
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.06, 0.10, 0.16, 0.95)
	st.border_color = ring_col
	st.set_border_width_all(2)
	st.set_corner_radius_all(999)
	st.set_content_margin_all(4)
	frame.add_theme_stylebox_override("panel", st)

	var rect := TextureRect.new()
	rect.custom_minimum_size = Vector2(size_px, size_px)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_PASS
	if ResourceLoader.exists(path):
		rect.texture = load(path)
	frame.add_child(rect)
	return [frame, rect]


func get_default_focus_control() -> Control:
	return _first_focus_btn


func refresh_view(meta: Dictionary, mstate: Dictionary) -> void:
	if meta.is_empty() or mstate.is_empty():
		return
	var cm := _get_cm()
	if cm == null:
		return
	var cid := str(meta.get("career_id", ""))
	var s_num := int(mstate.get("current_season", 1))
	var r_state: Dictionary = mstate.get("rivals", {})
	var active_id := _CareerRivalsAndLegacy.ensure_initial_rival(mstate, str(mstate.get("current_league", "amateur")))
	var conquered: Array = r_state.get("conquered_rivals", [])

	var active_g: Dictionary = cm.get_universe_golfer(cid, active_id, s_num)
	var pts_y := int(r_state.get("clash_points_you", 0))
	var pts_r := int(r_state.get("clash_points_rival", 0))
	var evs := int(r_state.get("clash_events_played", 0))

	_player_name_lbl.text = str(mstate.get("player_name", "You")).to_upper()
	_player_score_lbl.text = "%d PTS" % pts_y

	var riv_av_idx := int(active_g.get("avatar_idx", 2))
	var riv_av_path := _CareerGolferGenerator.get_avatar_path(riv_av_idx)
	if ResourceLoader.exists(riv_av_path):
		_rival_avatar.texture = load(riv_av_path)
	_rival_name_lbl.text = str(active_g.get("name", active_id)).to_upper()
	_rival_meta_lbl.text = "%s • \"%s\"" % [str(active_g.get("country", "USA")), str(active_g.get("nickname", "Rival"))]
	_rival_score_lbl.text = "%d PTS" % pts_r
	var r_ratings: Dictionary = active_g.get("ratings", {})
	_rival_ovr_pill.set_status("OVR %d" % int(r_ratings.get("overall", 75)), ThemeManager.COLOR_ACCENT_GOLD, false, "medal_star", true)

	_clash_series_lbl.text = "EVENT %d OF 5 • FIRST TO 100" % evs
	var heat_level := clampi(int(ceil(float(pts_y + pts_r) / 35.0)) + (1 if evs > 0 else 0), 1, 5)
	for i in range(_heat_segments.size()):
		if i < heat_level:
			_heat_segments[i].color = ThemeManager.COLOR_ACCENT_CRIMSON if i >= 3 else ThemeManager.COLOR_ACCENT_GOLD
		else:
			_heat_segments[i].color = Color(0.16, 0.22, 0.31, 1.0)
	var heat_names := ["BREWING", "SIMMERING", "HEATED", "FIERCE", "BLOOD FEUD"]
	_heat_lbl.text = "RIVALRY HEAT: %s" % heat_names[heat_level - 1]
	_clash_quote_lbl.text = "\"%s\" — %s" % [str(active_g.get("nickname", "")), str(active_g.get("bio", ""))]

	# Tale of the Tape Comparison Bars
	for c in _tape_vbox.get_children():
		c.queue_free()
	var diag := _CareerCaddieAnalytics.compute_pillars_and_leaks(mstate)
	var pillars: Dictionary = diag.get("pillars", {})
	var h2h: Dictionary = r_state.get("h2h_records", {}).get(active_id, {"wins": 0, "losses": 0, "ties": 0})
	var p_pwr := clampi(int(round(float(pillars.get("fir_pct", 55.0)) * 0.4 + 48.0)), 45, 99)
	var p_app := clampi(int(round(float(pillars.get("gir_pct", 50.0)) * 0.55 + 44.0)), 45, 99)
	var p_short := clampi(int(round(float(pillars.get("scrambling_pct", 40.0)) * 0.6 + 46.0)), 45, 99)
	var p_putt := clampi(int(round(125.0 - float(pillars.get("putts_per_gir", 1.9)) * 22.0)), 45, 99)

	_add_tape_row("DRIVING", p_pwr, int(r_ratings.get("driving_power", 75)))
	_add_tape_row("APPROACH", p_app, int(r_ratings.get("approach_precision", 75)))
	_add_tape_row("SHORT GAME", p_short, int(r_ratings.get("short_game_touch", 75)))
	_add_tape_row("PUTTING", p_putt, int(r_ratings.get("putting_clutch", 75)))

	var h2h_lbl := Label.new()
	h2h_lbl.text = "SERIES H2H RECORD: %dW - %dL - %dT" % [int(h2h.get("wins", 0)), int(h2h.get("losses", 0)), int(h2h.get("ties", 0))]
	h2h_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemeManager.apply_mono_font(h2h_lbl, 12, "bold")
	h2h_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
	_tape_vbox.add_child(h2h_lbl)

	# 24 Tier Rivals Boss Grid
	for c in _ladder_grid.get_children():
		c.queue_free()
	_first_focus_btn = null

	for spec in _CareerGolferGenerator.NAMED_RIVALS_SPEC:
		var gid := str(spec["golfer_id"])
		var is_conq := gid in conquered
		var is_act := (gid == active_id)
		var tier_code := _CareerConstants.get_league_short_code(str(spec["rival_tier"]))
		var bounty := 500 if tier_code == "PRO" else (250 if tier_code == "SP" else 120)

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(210, 74)
		btn.text = "%s\n%s #%d • OVR %d • +%d LEGACY" % [
			str(spec["name"]),
			tier_code,
			int(spec.get("rival_rank_in_tier", 1)),
			int(spec["overall"]),
			bounty,
		]
		if is_act:
			ThemeManager.apply_primary_button_style(btn, 10)
			_UIIcons.apply_button_icon(btn, "swords", 18, ThemeManager.COLOR_TEXT_PRIMARY)
		elif is_conq:
			ThemeManager.apply_secondary_button_style(btn, 10)
			_UIIcons.apply_button_icon(btn, "check", 18, ThemeManager.COLOR_ACCENT_GOLD)
		else:
			ThemeManager.apply_nav_button_style(btn, 10)
			_UIIcons.apply_button_icon(btn, "user_avatar", 18, ThemeManager.COLOR_TEXT_MUTED)
		_apply_focus(btn)
		btn.pressed.connect(func():
			_CareerRivalsAndLegacy.set_active_rival(mstate, gid)
			cm.save_active_member_state(mstate)
			if _hub != null:
				_hub.show_toast("Challenging %s!" % str(spec["name"]), "info")
		)
		_ladder_grid.add_child(btn)
		if _first_focus_btn == null:
			_first_focus_btn = btn

	for c in _emergent_hbox.get_children():
		c.queue_free()
	var em_list: Array = r_state.get("emergent_candidates", [])
	if em_list.is_empty():
		var elbl := Label.new()
		elbl.text = "Finish within 1 stroke of a contender in 2 events to spark an Emergent Rivalry."
		ThemeManager.apply_ui_font(elbl, 13, "regular")
		elbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		_emergent_hbox.add_child(elbl)
	else:
		for eid in em_list:
			var eg: Dictionary = cm.get_universe_golfer(cid, str(eid), s_num)
			var eb := Button.new()
			eb.text = str(eg.get("name", eid))
			ThemeManager.apply_secondary_button_style(eb, 8)
			_UIIcons.apply_button_icon(eb, "swords", 16, ThemeManager.COLOR_ACCENT_CRIMSON)
			_apply_focus(eb)
			eb.pressed.connect(func():
				_CareerRivalsAndLegacy.set_active_rival(mstate, str(eid))
				cm.save_active_member_state(mstate)
			)
			_emergent_hbox.add_child(eb)


func _add_tape_row(stat_label: String, you_val: int, rival_val: int) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	_tape_vbox.add_child(hb)

	var y_lbl := Label.new()
	y_lbl.text = str(you_val)
	y_lbl.custom_minimum_size = Vector2(36, 0)
	y_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemeManager.apply_mono_font(y_lbl, 13, "bold")
	y_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_EMERALD if you_val >= rival_val else ThemeManager.COLOR_TEXT_SECONDARY)
	hb.add_child(y_lbl)

	var y_bar := ProgressBar.new()
	y_bar.min_value = 0.0
	y_bar.max_value = 100.0
	y_bar.value = float(you_val)
	y_bar.show_percentage = false
	y_bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	y_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	y_bar.custom_minimum_size = Vector2(0, 10)
	_style_tape_bar(y_bar, ThemeManager.COLOR_ACCENT_EMERALD)
	hb.add_child(y_bar)

	var mid_lbl := Label.new()
	mid_lbl.text = stat_label
	mid_lbl.custom_minimum_size = Vector2(105, 0)
	mid_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ThemeManager.apply_ui_font(mid_lbl, 11, "bold")
	mid_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
	hb.add_child(mid_lbl)

	var r_bar := ProgressBar.new()
	r_bar.min_value = 0.0
	r_bar.max_value = 100.0
	r_bar.value = float(rival_val)
	r_bar.show_percentage = false
	r_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_bar.custom_minimum_size = Vector2(0, 10)
	_style_tape_bar(r_bar, ThemeManager.COLOR_ACCENT_CRIMSON)
	hb.add_child(r_bar)

	var r_lbl := Label.new()
	r_lbl.text = str(rival_val)
	r_lbl.custom_minimum_size = Vector2(36, 0)
	ThemeManager.apply_mono_font(r_lbl, 13, "bold")
	r_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CRIMSON if rival_val > you_val else ThemeManager.COLOR_TEXT_SECONDARY)
	hb.add_child(r_lbl)


static func _style_tape_bar(bar: ProgressBar, fill_col: Color) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.06, 0.09, 0.14, 1.0)
	bg.set_corner_radius_all(5)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_col
	fill.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
