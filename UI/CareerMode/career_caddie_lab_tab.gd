extends Control

## Screen 4: Caddie & Swing Lab Tab — Equipment & Prep Telemetry Bay:
## 5-Pillar Tour Benchmark Bullet Gauges, Highs & Pressure Splits,
## Segmented Priority Pips, and 1-Click Training Drill Launch (CH19).

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerCaddieAnalytics = preload("res://Utils/Career/career_caddie_analytics.gd")
const _AnalyticsVisualWidgets = preload("res://UI/ShotAnalysis/analytics_visual_widgets.gd")
const _TrainingCatalog = preload("res://Courses/Training/training_catalog.gd")
const _TouchScrollHelper = preload("res://Utils/touch_scroll_helper.gd")

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")

var _hub: Control = null
var _tier_pill: Control
var _gauges_vbox: VBoxContainer
var _highs_grid: GridContainer
var _lows_lbl: Label
var _miss_left_bar: ColorRect
var _miss_right_bar: ColorRect
var _miss_split_lbl: Label
var _struggles_vbox: VBoxContainer
var _first_drill_btn: Button = null
var _cached_mstate: Dictionary = {}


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
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(scroll)
	_TouchScrollHelper.attach_to(scroll)
	add_child(scroll)

	var main_vb := VBoxContainer.new()
	main_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vb.add_theme_constant_override("separation", 14)
	scroll.add_child(main_vb)
	ThemeManager.pad_scroll_content(scroll)

	# Top: 5-Pillar Tour Benchmark Telemetry Bay
	var bench_card := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(bench_card, ThemeManager.COLOR_ACCENT_CYAN, false, 12, 16)
	main_vb.add_child(bench_card)
	var b_vb := VBoxContainer.new()
	b_vb.add_theme_constant_override("separation", 10)
	bench_card.add_child(b_vb)

	var b_hdr := HBoxContainer.new()
	b_hdr.add_theme_constant_override("separation", 10)
	b_vb.add_child(b_hdr)
	b_hdr.add_child(_UIIcons.create_icon_rect("chart_bars", 20, ThemeManager.COLOR_ACCENT_CYAN))
	var b_title := Label.new()
	b_title.text = "5-PILLAR TOUR BENCHMARK TELEMETRY"
	b_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_display_font(b_title, 20, "bold")
	b_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	b_hdr.add_child(b_title)

	_tier_pill = _UIStatusPill.new()
	_tier_pill.set_status("AMATEUR TARGETS", ThemeManager.COLOR_ACCENT_CYAN, false, "target_reticle", false)
	b_hdr.add_child(_tier_pill)

	_gauges_vbox = VBoxContainer.new()
	_gauges_vbox.add_theme_constant_override("separation", 6)
	b_vb.add_child(_gauges_vbox)

	# Middle: Highs & Pressure Splits
	var hl_hb := HBoxContainer.new()
	hl_hb.add_theme_constant_override("separation", 14)
	main_vb.add_child(hl_hb)

	var highs_card := PanelContainer.new()
	highs_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_broadcast_card_style(highs_card, ThemeManager.COLOR_ACCENT_EMERALD, false, 12, 16)
	hl_hb.add_child(highs_card)
	var h_vb := VBoxContainer.new()
	h_vb.add_theme_constant_override("separation", 10)
	highs_card.add_child(h_vb)

	var h_hdr := HBoxContainer.new()
	h_hdr.add_theme_constant_override("separation", 8)
	h_vb.add_child(h_hdr)
	h_hdr.add_child(_UIIcons.create_icon_rect("trophy", 18, ThemeManager.COLOR_ACCENT_EMERALD))
	var ht := Label.new()
	ht.text = "CAREER HIGHS & STREAKS"
	ThemeManager.apply_display_font(ht, 18, "bold")
	ht.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
	h_hdr.add_child(ht)

	_highs_grid = GridContainer.new()
	_highs_grid.columns = 3
	_highs_grid.add_theme_constant_override("h_separation", 10)
	_highs_grid.add_theme_constant_override("v_separation", 8)
	h_vb.add_child(_highs_grid)

	var lows_card := PanelContainer.new()
	lows_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_broadcast_card_style(lows_card, ThemeManager.COLOR_ACCENT_GOLD, false, 12, 16)
	hl_hb.add_child(lows_card)
	var l_vb := VBoxContainer.new()
	l_vb.add_theme_constant_override("separation", 10)
	lows_card.add_child(l_vb)

	var l_hdr := HBoxContainer.new()
	l_hdr.add_theme_constant_override("separation", 8)
	l_vb.add_child(l_hdr)
	l_hdr.add_child(_UIIcons.create_icon_rect("wind_arrow", 18, ThemeManager.COLOR_ACCENT_GOLD))
	var lt := Label.new()
	lt.text = "PRESSURE & DISPERSION SPLITS"
	ThemeManager.apply_display_font(lt, 18, "bold")
	lt.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	l_hdr.add_child(lt)

	# Visual Left/Right Tee Miss Bar
	var split_bar := HBoxContainer.new()
	split_bar.custom_minimum_size = Vector2(0, 10)
	split_bar.add_theme_constant_override("separation", 2)
	l_vb.add_child(split_bar)
	_miss_left_bar = ColorRect.new()
	_miss_left_bar.color = ThemeManager.COLOR_ACCENT_CYAN
	_miss_left_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_miss_left_bar.size_flags_stretch_ratio = 0.5
	split_bar.add_child(_miss_left_bar)
	_miss_right_bar = ColorRect.new()
	_miss_right_bar.color = ThemeManager.COLOR_ACCENT_CRIMSON
	_miss_right_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_miss_right_bar.size_flags_stretch_ratio = 0.5
	split_bar.add_child(_miss_right_bar)

	_miss_split_lbl = Label.new()
	ThemeManager.apply_mono_font(_miss_split_lbl, 12, "bold")
	_miss_split_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	l_vb.add_child(_miss_split_lbl)

	_lows_lbl = Label.new()
	_lows_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_lows_lbl, 13, "regular")
	_lows_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	l_vb.add_child(_lows_lbl)

	# Bottom: Caddie Strategy Notebook & Prescription Drills
	var str_hdr := HBoxContainer.new()
	str_hdr.add_theme_constant_override("separation", 8)
	main_vb.add_child(str_hdr)
	str_hdr.add_child(_UIIcons.create_icon_rect("target_reticle", 20, ThemeManager.COLOR_ACCENT_GOLD))
	var str_lbl := Label.new()
	str_lbl.text = "CADDIE STRATEGY NOTEBOOK & PRESCRIPTION DRILLS"
	ThemeManager.apply_display_font(str_lbl, 20, "bold")
	str_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	str_hdr.add_child(str_lbl)

	_struggles_vbox = VBoxContainer.new()
	_struggles_vbox.add_theme_constant_override("separation", 10)
	main_vb.add_child(_struggles_vbox)


func get_default_focus_control() -> Control:
	return _first_drill_btn


func refresh_view(_meta: Dictionary, mstate: Dictionary) -> void:
	_cached_mstate = mstate
	if mstate.is_empty():
		return
	var lg := str(mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR))
	_tier_pill.set_status("%s TARGETS" % _CareerConstants.get_league_short_code(lg), ThemeManager.COLOR_ACCENT_CYAN, false, "target_reticle", false)

	var diag := _CareerCaddieAnalytics.compute_pillars_and_leaks(mstate)
	var p: Dictionary = diag.get("pillars", {})
	var b: Dictionary = diag.get("benchmarks", {})

	for c in _gauges_vbox.get_children():
		c.queue_free()

	var specs := [
		["Driving FIR %", float(p.get("fir_pct", 50.0)), float(b.get("fir_pct", 55.0)) - 5.0, float(b.get("fir_pct", 55.0)) + 15.0, 0.0, 100.0, "%"],
		["Approach GIR %", float(p.get("gir_pct", 45.0)), float(b.get("gir_pct", 50.0)) - 5.0, float(b.get("gir_pct", 50.0)) + 15.0, 0.0, 100.0, "%"],
		["Wedge GIR %", float(p.get("wedge_gir_pct", 60.0)), float(b.get("wedge_gir_pct", 65.0)) - 5.0, float(b.get("wedge_gir_pct", 65.0)) + 15.0, 0.0, 100.0, "%"],
		["Scrambling %", float(p.get("scrambling_pct", 35.0)), float(b.get("scrambling_pct", 40.0)) - 5.0, float(b.get("scrambling_pct", 40.0)) + 18.0, 0.0, 100.0, "%"],
		["Putts / GIR", float(p.get("putts_per_gir", 1.95)), 1.50, float(b.get("putts_per_gir", 1.88)), 1.4, 2.5, ""],
	]
	for sp in specs:
		var g = _AnalyticsVisualWidgets.BulletGaugeBar.new()
		g.label_text = sp[0]
		g.value = sp[1]
		g.target_min = sp[2]
		g.target_max = sp[3]
		g.scale_min = sp[4]
		g.scale_max = sp[5]
		g.unit = sp[6]
		g.custom_minimum_size = Vector2(0, 30)
		_gauges_vbox.add_child(g)

	for c in _highs_grid.get_children():
		c.queue_free()
	var highs: Dictionary = diag.get("highs", {})
	var best18 := int(highs.get("best_18_gross", 999))
	var high_items := [
		["BEST 18H", ("%d" % best18) if best18 < 900 else "--", ThemeManager.COLOR_ACCENT_GOLD],
		["LONGEST DRIVE", "%.1f yds" % float(highs.get("longest_drive_yds", 0.0)), ThemeManager.COLOR_ACCENT_EMERALD],
		["LONGEST PUTT", "%.1f ft" % float(highs.get("longest_putt_ft", 0.0)), ThemeManager.COLOR_ACCENT_CYAN],
		["BIRDIE STREAK", str(int(highs.get("longest_birdie_streak", 0))), ThemeManager.COLOR_ACCENT_GOLD],
		["CUTS STREAK", str(int(mstate.get("cuts_streak", 0))), ThemeManager.COLOR_ACCENT_EMERALD],
		["BEST COURSE", str(highs.get("best_18_course", "--")) if best18 < 900 else "--", ThemeManager.COLOR_TEXT_SECONDARY],
	]
	for hi in high_items:
		var kbox := PanelContainer.new()
		kbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_table_header_style(kbox)
		var kvb := VBoxContainer.new()
		kvb.add_theme_constant_override("separation", 2)
		kbox.add_child(kvb)
		var kl := Label.new()
		kl.text = str(hi[0])
		ThemeManager.apply_ui_font(kl, 10, "bold")
		kl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
		kvb.add_child(kl)
		var vl := Label.new()
		vl.text = str(hi[1])
		vl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemeManager.apply_mono_font(vl, 14, "bold")
		vl.add_theme_color_override("font_color", hi[2])
		kvb.add_child(vl)
		_highs_grid.add_child(kbox)

	var lows: Dictionary = diag.get("lows", {})
	var worst_over := int(lows.get("worst_hole_over_par", 0))
	var miss_l := float(p.get("miss_left_pct", 50.0))
	var miss_r := float(p.get("miss_right_pct", 50.0))
	_miss_left_bar.size_flags_stretch_ratio = maxf(0.08, miss_l / 100.0)
	_miss_right_bar.size_flags_stretch_ratio = maxf(0.08, miss_r / 100.0)
	_miss_split_lbl.text = "TEE MISS SPLIT: %.0f%% LEFT  |  %.0f%% RIGHT" % [miss_l, miss_r]
	_lows_lbl.text = "Closing Stretch (15-18): %+.2f / hole vs Early %+.2f / hole\nDouble+ Rate: %.1f%% • Worst Hole: %s" % [
		float(p.get("closing_to_par_per_hole", 0.0)),
		float(p.get("early_to_par_per_hole", 0.0)),
		float(p.get("double_bogey_rate_pct", 0.0)),
		("+%d on #%d (%s)" % [worst_over, int(lows.get("worst_hole_num", 0)), str(lows.get("worst_hole_course", ""))]) if worst_over > 0 else "--",
	]

	for c in _struggles_vbox.get_children():
		c.queue_free()
	_first_drill_btn = null

	for s in diag.get("struggles", []):
		var scard := PanelContainer.new()
		ThemeManager.apply_broadcast_card_style(scard, ThemeManager.COLOR_ACCENT_EMERALD, true, 12, 16)
		_struggles_vbox.add_child(scard)
		var shb := HBoxContainer.new()
		shb.add_theme_constant_override("separation", 14)
		scard.add_child(shb)

		var club_id := str(s.get("recommended_club", "7i"))
		var slot_icon := "golf_bag" if club_id == "Dr" else ("rangefinder" if club_id == "Pw" else "flag_pin")
		var icon_wrap := PanelContainer.new()
		icon_wrap.custom_minimum_size = Vector2(48, 48)
		ThemeManager.apply_table_header_style(icon_wrap)
		icon_wrap.add_child(_UIIcons.create_icon_rect(slot_icon, 24, ThemeManager.COLOR_ACCENT_GOLD))
		shb.add_child(icon_wrap)

		var svb := VBoxContainer.new()
		svb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		svb.add_theme_constant_override("separation", 6)
		shb.add_child(svb)

		var title_hb := HBoxContainer.new()
		title_hb.add_theme_constant_override("separation", 10)
		svb.add_child(title_hb)

		var st := Label.new()
		st.text = str(s.get("struggle_title", "Focus Area")).to_upper()
		ThemeManager.apply_display_font(st, 19, "bold")
		st.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
		title_hb.add_child(st)

		var club_pill := _UIStatusPill.new()
		club_pill.set_status("CLUB: %s" % club_id.to_upper(), ThemeManager.COLOR_ACCENT_CYAN, false, "", true)
		title_hb.add_child(club_pill)

		# Segmented Priority Pips (1..5)
		var sev_pips := clampi(int(ceil(float(s.get("severity", 15.0)) / 8.0)), 1, 5)
		var pip_hb := HBoxContainer.new()
		pip_hb.add_theme_constant_override("separation", 3)
		for pi in range(5):
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(14, 6)
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pip.color = ThemeManager.COLOR_ACCENT_EMERALD if pi < sev_pips else Color(0.18, 0.24, 0.34, 1.0)
			pip_hb.add_child(pip)
		title_hb.add_child(pip_hb)

		var ev_lbl := Label.new()
		ev_lbl.text = " • ".join(s.get("evidence_bullets", []))
		ev_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_ui_font(ev_lbl, 13, "regular")
		ev_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		svb.add_child(ev_lbl)

		var train_btn := Button.new()
		train_btn.name = "TrainDrill_%s" % str(s.get("drill_id", ""))
		train_btn.text = "TRAIN THIS SKILL"
		train_btn.custom_minimum_size = Vector2(215, 48)
		ThemeManager.apply_primary_button_style(train_btn, 10)
		_UIIcons.apply_button_icon(train_btn, "target_reticle", 18, ThemeManager.COLOR_TEXT_PRIMARY)
		_apply_focus(train_btn)
		var s_copy: Dictionary = s.duplicate(true)
		train_btn.pressed.connect(func(): _launch_prescribed_drill(s_copy))
		shb.add_child(train_btn)
		if _first_drill_btn == null:
			_first_drill_btn = train_btn


func _launch_prescribed_drill(struggle: Dictionary, change_scene_now: bool = true) -> void:
	var cm := _get_cm()
	if cm != null:
		cm.pending_hub_return_context = {
			"career_id": cm.active_career_id,
			"member_key": cm.active_member_key,
			"tab": "caddie_lab",
		}
	_TrainingCatalog.set_active_session(
		str(struggle.get("drill_id", "fairway_finder")),
		str(_cached_mstate.get("player_name", "Player 1")),
		str(struggle.get("difficulty", "standard")),
		str(struggle.get("recommended_club", "7i")),
		str(struggle.get("struggle_title", "")),
		true,
		struggle.get("evidence_bullets", [])
	)
	if change_scene_now:
		SceneManager.change_scene("res://Courses/Training/training_arena.tscn")
