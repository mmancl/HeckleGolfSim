extends Control

## Screen 1: Tour Central Tab — Sports Illustrated Event Poster (65%) + Live Season Pulse (35%),
## Smart Venue Readiness, Battlefield Promotion Banner (CH17), Cutoff Thermometer, and Tour Wire.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerCourseService = preload("res://Utils/Career/career_course_service.gd")
const _CareerSeasonEngine = preload("res://Utils/Career/career_season_engine.gd")
const _CareerCaddieAnalytics = preload("res://Utils/Career/career_caddie_analytics.gd")
const _TouchScrollHelper = preload("res://Utils/touch_scroll_helper.gd")

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")

var _hub: Control = null
var _hero_card: PanelContainer
var _hero_photo: TextureRect
var _hero_top_accent: ColorRect
var _type_pill: Control
var _round_pill: Control
var _field_pill: Control
var _mult_pill: Control
var _event_title: Label
var _course_lbl: Label
var _wind_val_lbl: Label
var _green_val_lbl: Label
var _tee_val_lbl: Label
var _partner_lbl: Label
var _rivals_jump_btn: Button
var _primary_cta: Button
var _abandon_btn: Button
var _prep_bar: ProgressBar
var _prep_status_lbl: Label
var _promo_banner: PanelContainer
var _promo_lbl: Label
var _promo_accept_btn: Button
var _promo_finish_btn: Button
var _pts_kpi_lbl: Label
var _wins_kpi_lbl: Label
var _legacy_kpi_lbl: Label
var _thermo_sub_lbl: Label
var _thermo_gauge: _CutoffThermometer
var _caddie_alert_lbl: Label
var _caddie_jump_btn: Button
var _wire_vbox: VBoxContainer
var _current_slot: Dictionary = {}
var _is_prepping: bool = false
var _is_launching_round: bool = false


class _CutoffThermometer extends Control:
	var progress_ratio: float = 0.0
	var accent_color: Color = Color("#10B981")
	var zone_label: String = "SEASON PROGRESS"

	func _init() -> void:
		custom_minimum_size = Vector2(0, 34)

	func _draw() -> void:
		if size.x < 24.0 or size.y < 16.0:
			return
		var bar_h := 10.0
		var bar_y := 10.0
		var w := size.x
		# Track
		draw_rect(Rect2(0.0, bar_y, w, bar_h), Color(0.06, 0.09, 0.14, 1.0))
		draw_rect(Rect2(0.0, bar_y, w, bar_h), Color(0.58, 0.64, 0.72, 0.25), false, 1.0)
		# Zone bands (Relegation / Bubble / Promote)
		draw_rect(Rect2(0.0, bar_y, w * 0.35, bar_h), Color(0.94, 0.27, 0.27, 0.16))
		draw_rect(Rect2(w * 0.35, bar_y, w * 0.35, bar_h), Color(0.96, 0.62, 0.04, 0.18))
		draw_rect(Rect2(w * 0.70, bar_y, w * 0.30, bar_h), Color(0.06, 0.72, 0.50, 0.22))
		# Fill
		var fill_w := clampf(progress_ratio, 0.0, 1.0) * w
		draw_rect(Rect2(0.0, bar_y, fill_w, bar_h), accent_color)
		# Cutoff ticks at 35% and 70%
		for tick: float in [0.35, 0.70]:
			var tx: float = w * tick
			draw_line(Vector2(tx, bar_y - 3.0), Vector2(tx, bar_y + bar_h + 3.0), Color(0.95, 0.97, 1.0, 0.55), 1.5)
		# Glowing dot indicator
		var dot_x := clampf(fill_w, 6.0, w - 6.0)
		var dot_y := bar_y + bar_h * 0.5
		draw_circle(Vector2(dot_x, dot_y), 8.0, Color(accent_color.r, accent_color.g, accent_color.b, 0.28))
		draw_circle(Vector2(dot_x, dot_y), 5.0, Color("#F8FAFC"))
		draw_circle(Vector2(dot_x, dot_y), 3.0, accent_color)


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
	var split := HBoxContainer.new()
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	split.add_theme_constant_override("separation", 18)
	add_child(split)

	# Left Column (65%): Battlefield Promo Banner + Sports Poster Hero Event Card
	var left_vb := VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_stretch_ratio = 1.75
	left_vb.add_theme_constant_override("separation", 12)
	split.add_child(left_vb)

	_promo_banner = PanelContainer.new()
	_promo_banner.visible = false
	ThemeManager.apply_broadcast_card_style(_promo_banner, ThemeManager.COLOR_ACCENT_GOLD, true, 12, 14)
	left_vb.add_child(_promo_banner)
	var promo_hb := HBoxContainer.new()
	promo_hb.add_theme_constant_override("separation", 12)
	_promo_banner.add_child(promo_hb)
	promo_hb.add_child(_UIIcons.create_icon_rect("elevation_up", 24, ThemeManager.COLOR_ACCENT_GOLD))

	_promo_lbl = Label.new()
	_promo_lbl.text = "BATTLEFIELD PROMOTION UNLOCKED!"
	_promo_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_display_font(_promo_lbl, 20, "bold")
	_promo_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	promo_hb.add_child(_promo_lbl)

	_promo_accept_btn = Button.new()
	_promo_accept_btn.text = "Accept Immediate Promotion"
	ThemeManager.apply_primary_button_style(_promo_accept_btn, 8)
	_UIIcons.apply_button_icon(_promo_accept_btn, "elevation_up", 16, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(_promo_accept_btn)
	_promo_accept_btn.pressed.connect(_on_accept_battlefield_promo)
	promo_hb.add_child(_promo_accept_btn)

	_promo_finish_btn = Button.new()
	_promo_finish_btn.text = "Finish Season"
	ThemeManager.apply_nav_button_style(_promo_finish_btn, 8)
	_apply_focus(_promo_finish_btn)
	_promo_finish_btn.pressed.connect(func(): _promo_banner.visible = false)
	promo_hb.add_child(_promo_finish_btn)

	# Sports Illustrated Event Poster Hero Card
	_hero_card = PanelContainer.new()
	_hero_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hero_card.clip_contents = true
	var poster_style := StyleBoxFlat.new()
	poster_style.bg_color = Color(0.055, 0.086, 0.133, 0.96)
	poster_style.border_color = ThemeManager.COLOR_BORDER_STRONG
	poster_style.set_border_width_all(1)
	poster_style.set_corner_radius_all(14)
	poster_style.shadow_color = Color(0, 0, 0, 0.45)
	poster_style.shadow_size = 16
	_hero_card.add_theme_stylebox_override("panel", poster_style)
	left_vb.add_child(_hero_card)

	var poster_layers := Control.new()
	poster_layers.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_card.add_child(poster_layers)

	_hero_photo = TextureRect.new()
	_hero_photo.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hero_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_hero_photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists("res://assets/images/menu/airways_small.png"):
		_hero_photo.texture = load("res://assets/images/menu/airways_small.png")
	poster_layers.add_child(_hero_photo)

	var scrim := TextureRect.new()
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.texture = ThemeManager.create_vertical_scrim_texture(0.32, 0.56, 0.94)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	poster_layers.add_child(scrim)

	_hero_top_accent = ColorRect.new()
	_hero_top_accent.color = ThemeManager.COLOR_ACCENT_EMERALD
	_hero_top_accent.anchor_right = 1.0
	_hero_top_accent.offset_bottom = 4.0
	_hero_top_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	poster_layers.add_child(_hero_top_accent)

	var hero_pad := MarginContainer.new()
	hero_pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	hero_pad.add_theme_constant_override("margin_left", 28)
	hero_pad.add_theme_constant_override("margin_right", 28)
	hero_pad.add_theme_constant_override("margin_top", 24)
	hero_pad.add_theme_constant_override("margin_bottom", 24)
	poster_layers.add_child(hero_pad)

	var hero_vb := VBoxContainer.new()
	hero_vb.add_theme_constant_override("separation", 12)
	hero_pad.add_child(hero_vb)

	# Top Badge Row
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", 10)
	hero_vb.add_child(badge_row)

	_type_pill = _UIStatusPill.new()
	badge_row.add_child(_type_pill)

	_round_pill = _UIStatusPill.new()
	badge_row.add_child(_round_pill)

	_field_pill = _UIStatusPill.new()
	badge_row.add_child(_field_pill)

	var b_spacer := Control.new()
	b_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	badge_row.add_child(b_spacer)

	_mult_pill = _UIStatusPill.new()
	badge_row.add_child(_mult_pill)

	var mid_spacer := Control.new()
	mid_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_vb.add_child(mid_spacer)

	# Event Title & Venue
	_event_title = Label.new()
	_event_title.text = "STATE AMATEUR QUALIFIER"
	_event_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_display_font(_event_title, 42, "extrabold")
	_event_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	hero_vb.add_child(_event_title)

	var venue_hb := HBoxContainer.new()
	venue_hb.add_theme_constant_override("separation", 8)
	hero_vb.add_child(venue_hb)
	venue_hb.add_child(_UIIcons.create_icon_rect("flag_pin", 20, ThemeManager.COLOR_ACCENT_EMERALD))
	_course_lbl = Label.new()
	_course_lbl.text = "Venue: Loading..."
	_course_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_course_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_ui_font(_course_lbl, 17, "semibold")
	_course_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	venue_hb.add_child(_course_lbl)

	# Course Conditions Telemetry Strip
	var cond_strip := PanelContainer.new()
	ThemeManager.apply_glass_pill_style(cond_strip, ThemeManager.COLOR_BORDER_SUBTLE, 10)
	hero_vb.add_child(cond_strip)
	var cond_hb := HBoxContainer.new()
	cond_hb.add_theme_constant_override("separation", 20)
	cond_strip.add_child(cond_hb)

	var wind_hb := HBoxContainer.new()
	wind_hb.add_theme_constant_override("separation", 6)
	wind_hb.add_child(_UIIcons.create_icon_rect("wind_arrow", 16, ThemeManager.COLOR_ACCENT_CYAN))
	_wind_val_lbl = Label.new()
	_wind_val_lbl.text = "8 mph"
	ThemeManager.apply_mono_font(_wind_val_lbl, 13, "bold")
	_wind_val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	wind_hb.add_child(_wind_val_lbl)
	cond_hb.add_child(wind_hb)

	var green_hb := HBoxContainer.new()
	green_hb.add_theme_constant_override("separation", 6)
	green_hb.add_child(_UIIcons.create_icon_rect("target_reticle", 16, ThemeManager.COLOR_ACCENT_EMERALD))
	_green_val_lbl = Label.new()
	_green_val_lbl.text = "Medium Greens"
	ThemeManager.apply_ui_font(_green_val_lbl, 13, "semibold")
	_green_val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	green_hb.add_child(_green_val_lbl)
	cond_hb.add_child(green_hb)

	var tee_hb := HBoxContainer.new()
	tee_hb.add_theme_constant_override("separation", 6)
	tee_hb.add_child(_UIIcons.create_icon_rect("golf_ball", 16, ThemeManager.COLOR_ACCENT_GOLD))
	_tee_val_lbl = Label.new()
	_tee_val_lbl.text = "Blue Tees"
	ThemeManager.apply_ui_font(_tee_val_lbl, 13, "semibold")
	_tee_val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	tee_hb.add_child(_tee_val_lbl)
	cond_hb.add_child(tee_hb)

	var cond_spacer := Control.new()
	cond_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cond_hb.add_child(cond_spacer)

	var rival_hb := HBoxContainer.new()
	rival_hb.add_theme_constant_override("separation", 6)
	rival_hb.add_child(_UIIcons.create_icon_rect("swords", 16, ThemeManager.COLOR_ACCENT_CRIMSON))
	_partner_lbl = Label.new()
	_partner_lbl.text = "Featured Pairing: --"
	ThemeManager.apply_ui_font(_partner_lbl, 13, "semibold")
	_partner_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	rival_hb.add_child(_partner_lbl)
	cond_hb.add_child(rival_hb)

	_rivals_jump_btn = Button.new()
	_rivals_jump_btn.text = "Rivals"
	_rivals_jump_btn.custom_minimum_size = Vector2(82, 34)
	ThemeManager.apply_nav_button_style(_rivals_jump_btn, 999)
	_apply_focus(_rivals_jump_btn)
	_rivals_jump_btn.pressed.connect(func():
		if _hub != null:
			_hub.switch_tab("rivals")
	)
	cond_hb.add_child(_rivals_jump_btn)

	# Venue Download Progress
	_prep_bar = ProgressBar.new()
	_prep_bar.visible = false
	_prep_bar.min_value = 0.0
	_prep_bar.max_value = 100.0
	_prep_bar.custom_minimum_size = Vector2(0, 14)
	hero_vb.add_child(_prep_bar)

	_prep_status_lbl = Label.new()
	_prep_status_lbl.visible = false
	ThemeManager.apply_ui_font(_prep_status_lbl, 13, "semibold")
	_prep_status_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	hero_vb.add_child(_prep_status_lbl)

	# Oversized CTA Row
	var cta_hb := HBoxContainer.new()
	cta_hb.add_theme_constant_override("separation", 12)
	hero_vb.add_child(cta_hb)

	_primary_cta = Button.new()
	_primary_cta.name = "TourCentralPrimaryCTA"
	_primary_cta.text = "TEE OFF — ROUND 1"
	_primary_cta.custom_minimum_size = Vector2(300, 60)
	_primary_cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_primary_button_style(_primary_cta, 12)
	ThemeManager.apply_display_font(_primary_cta, 22, "bold")
	_UIIcons.apply_button_icon(_primary_cta, "play_triangle", 20, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(_primary_cta)
	_UIMotion.bind_card_hover(_primary_cta, 1.012, -1.0)
	_primary_cta.pressed.connect(_on_primary_cta_pressed)
	cta_hb.add_child(_primary_cta)

	_abandon_btn = Button.new()
	_abandon_btn.text = "WITHDRAW"
	_abandon_btn.custom_minimum_size = Vector2(140, 60)
	_abandon_btn.visible = false
	ThemeManager.apply_danger_button_style(_abandon_btn, 12)
	_apply_focus(_abandon_btn)
	_abandon_btn.pressed.connect(_on_withdraw_pressed)
	cta_hb.add_child(_abandon_btn)

	# Right Column (35%): Season Pulse, Caddie Diagnostic, Tour Wire
	var right_vb := VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_stretch_ratio = 1.0
	right_vb.add_theme_constant_override("separation", 12)
	split.add_child(right_vb)

	# 1. Season Pulse & Cutoff Thermometer Card
	var thermo_card := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(thermo_card, ThemeManager.COLOR_ACCENT_EMERALD, false, 12, 16)
	right_vb.add_child(thermo_card)
	var th_vb := VBoxContainer.new()
	th_vb.add_theme_constant_override("separation", 10)
	thermo_card.add_child(th_vb)

	var th_hdr := HBoxContainer.new()
	th_hdr.add_theme_constant_override("separation", 8)
	th_vb.add_child(th_hdr)
	th_hdr.add_child(_UIIcons.create_icon_rect("chart_bars", 18, ThemeManager.COLOR_ACCENT_EMERALD))
	var th_title := Label.new()
	th_title.text = "SEASON PULSE & CUTOFF"
	ThemeManager.apply_display_font(th_title, 18, "bold")
	th_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	th_hdr.add_child(th_title)

	var kpi_hb := HBoxContainer.new()
	kpi_hb.add_theme_constant_override("separation", 10)
	th_vb.add_child(kpi_hb)

	_pts_kpi_lbl = _make_kpi_box(kpi_hb, "SEASON PTS", "0.0", ThemeManager.COLOR_ACCENT_GOLD)
	_wins_kpi_lbl = _make_kpi_box(kpi_hb, "WINS", "0", ThemeManager.COLOR_ACCENT_EMERALD)
	_legacy_kpi_lbl = _make_kpi_box(kpi_hb, "LEGACY", "0", ThemeManager.COLOR_ACCENT_CYAN)

	_thermo_gauge = _CutoffThermometer.new()
	th_vb.add_child(_thermo_gauge)

	_thermo_sub_lbl = Label.new()
	_thermo_sub_lbl.text = "Cut Zone • Promotion Target"
	ThemeManager.apply_ui_font(_thermo_sub_lbl, 12, "semibold")
	_thermo_sub_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	th_vb.add_child(_thermo_sub_lbl)

	# 2. Form & Quick Caddie Alert Card
	var caddie_card := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(caddie_card, ThemeManager.COLOR_ACCENT_GOLD, false, 12, 16)
	right_vb.add_child(caddie_card)
	var ca_vb := VBoxContainer.new()
	ca_vb.add_theme_constant_override("separation", 8)
	caddie_card.add_child(ca_vb)

	var ca_hdr := HBoxContainer.new()
	ca_hdr.add_theme_constant_override("separation", 8)
	ca_vb.add_child(ca_hdr)
	ca_hdr.add_child(_UIIcons.create_icon_rect("target_reticle", 18, ThemeManager.COLOR_ACCENT_GOLD))
	var ca_title := Label.new()
	ca_title.text = "CADDIE DIAGNOSTIC PULSE"
	ca_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_display_font(ca_title, 18, "bold")
	ca_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	ca_hdr.add_child(ca_title)

	_caddie_jump_btn = Button.new()
	_caddie_jump_btn.text = "Open Lab"
	_caddie_jump_btn.custom_minimum_size = Vector2(92, 34)
	ThemeManager.apply_nav_button_style(_caddie_jump_btn, 999)
	_apply_focus(_caddie_jump_btn)
	_caddie_jump_btn.pressed.connect(func():
		if _hub != null:
			_hub.switch_tab("caddie_lab")
	)
	ca_hdr.add_child(_caddie_jump_btn)

	_caddie_alert_lbl = Label.new()
	_caddie_alert_lbl.text = "Play your first tournament round to unlock live tour diagnostics."
	_caddie_alert_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_caddie_alert_lbl, 13, "regular")
	_caddie_alert_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	ca_vb.add_child(_caddie_alert_lbl)

	# 3. Tour Wire Card
	var wire_card := PanelContainer.new()
	wire_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_broadcast_card_style(wire_card, ThemeManager.COLOR_ACCENT_CYAN, false, 12, 16)
	right_vb.add_child(wire_card)
	var wire_outer := VBoxContainer.new()
	wire_outer.add_theme_constant_override("separation", 8)
	wire_card.add_child(wire_outer)

	var wire_hdr := HBoxContainer.new()
	wire_hdr.add_theme_constant_override("separation", 8)
	wire_outer.add_child(wire_hdr)
	wire_hdr.add_child(_UIIcons.create_icon_rect("globe", 18, ThemeManager.COLOR_ACCENT_CYAN))
	var wire_title := Label.new()
	wire_title.text = "TOUR WIRE"
	ThemeManager.apply_display_font(wire_title, 18, "bold")
	wire_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	wire_hdr.add_child(wire_title)

	var wire_scroll := ScrollContainer.new()
	wire_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wire_scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(wire_scroll)
	_TouchScrollHelper.attach_to(wire_scroll)
	wire_outer.add_child(wire_scroll)

	_wire_vbox = VBoxContainer.new()
	_wire_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wire_vbox.add_theme_constant_override("separation", 8)
	wire_scroll.add_child(_wire_vbox)
	ThemeManager.pad_scroll_content(wire_scroll)


func _make_kpi_box(parent: HBoxContainer, label_txt: String, val_txt: String, col: Color) -> Label:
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
	ThemeManager.apply_mono_font(vl, 18, "bold")
	vl.add_theme_color_override("font_color", col)
	vb.add_child(vl)
	return vl


func get_default_focus_control() -> Control:
	return _primary_cta


func refresh_view(meta: Dictionary, mstate: Dictionary) -> void:
	if meta.is_empty() or mstate.is_empty():
		return
	var cm := _get_cm()
	var sched: Array = mstate.get("season_schedule", [])
	var eidx := int(mstate.get("current_event_idx", 0))
	var rules: Dictionary = meta.get("rules", {})
	var req_holes := _CareerConstants.get_required_holes(str(rules.get("hole_length", "Full 18")))

	var promo := str(mstate.get("pending_battlefield_promotion", ""))
	_promo_banner.visible = not promo.is_empty()
	if _promo_banner.visible:
		_promo_lbl.text = "BATTLEFIELD PROMOTION EARNED: %s!" % _CareerConstants.get_league_label(promo).to_upper()

	if eidx >= sched.size():
		_hero_top_accent.color = ThemeManager.COLOR_ACCENT_GOLD
		_type_pill.set_status("OFF-SEASON", ThemeManager.COLOR_ACCENT_GOLD, true, "trophy", false)
		_round_pill.set_status("SEASON COMPLETE", ThemeManager.COLOR_ACCENT_EMERALD, false, "check", false)
		_field_pill.set_status("STANDINGS LOCKED", ThemeManager.COLOR_ACCENT_CYAN, false, "", false)
		_mult_pill.set_status("NEXT SEASON", ThemeManager.COLOR_ACCENT_GOLD, false, "", true)
		_event_title.text = "SEASON COMPLETE"
		_course_lbl.text = "Review Standings & Trophies or advance to the next season."
		_wind_val_lbl.text = "--"
		_green_val_lbl.text = "--"
		_tee_val_lbl.text = "--"
		_partner_lbl.text = "Off-Season Transition Ready"
		_primary_cta.text = "ADVANCE TO NEXT SEASON"
		_UIIcons.apply_button_icon(_primary_cta, "chevron_right", 20, ThemeManager.COLOR_TEXT_PRIMARY)
		_abandon_btn.visible = false
	else:
		var ev: Dictionary = sched[eidx]
		var rnum := int(mstate.get("current_round_num", 1))
		var tot_r := int(ev.get("total_rounds", 1))
		var etype := str(ev.get("event_type", _CareerConstants.EVENT_REGULAR))
		var mult := float(ev.get("multiplier", 1.0))
		_current_slot = ev.get("course_slot", {})

		var is_major := (etype == _CareerConstants.EVENT_MAJOR or etype == _CareerConstants.EVENT_PLAYOFF)
		var is_sig := (etype == _CareerConstants.EVENT_SIGNATURE)
		var event_col := ThemeManager.COLOR_ACCENT_GOLD if is_major else (ThemeManager.COLOR_ACCENT_CYAN if is_sig else ThemeManager.COLOR_ACCENT_EMERALD)
		_hero_top_accent.color = event_col

		var type_text := "MAJOR CHAMPIONSHIP" if etype == _CareerConstants.EVENT_MAJOR else (
			"TOUR PLAYOFFS" if etype == _CareerConstants.EVENT_PLAYOFF else (
				"SIGNATURE EVENT" if is_sig else "REGULAR TOUR EVENT"
			)
		)
		_type_pill.set_status(type_text, event_col, true, "trophy" if is_major else "flag_pin", false)
		_round_pill.set_status("ROUND %d OF %d" % [rnum, tot_r], ThemeManager.COLOR_TEXT_PRIMARY, false, "", true)
		_field_pill.set_status("%d PLAYERS • %s" % [int(ev.get("field_size", 40)), str(rules.get("hole_length", "Full 18")).to_upper()], ThemeManager.COLOR_ACCENT_CYAN, false, "users_group", true)
		_mult_pill.set_status("%.1fx PTS" % mult, ThemeManager.COLOR_ACCENT_GOLD, false, "medal_star", true)

		var photo_path := "res://assets/images/menu/history_color.jpg" if is_major else ("res://assets/images/menu/practice_color.png" if is_sig else "res://assets/images/menu/airways_small.png")
		if ResourceLoader.exists(photo_path):
			_hero_photo.texture = load(photo_path)

		_event_title.text = str(ev.get("title", "Tour Event")).to_upper()
		_course_lbl.text = "%s (%s)" % [
			str(_current_slot.get("title", "TBD")),
			str(_current_slot.get("location", "Real Course")),
		]

		var cond := _CareerSeasonEngine.get_event_round_conditions(
			str(meta.get("universe_seed_str", "123456789")),
			int(mstate.get("current_season", 1)),
			ev, rnum
		)
		_wind_val_lbl.text = "%.0f mph%s" % [float(cond["wind_speed_mph"]), " • Rain" if bool(cond["is_rain"]) else ""]
		_green_val_lbl.text = "%s Greens" % str(cond["green_speed"])
		_tee_val_lbl.text = "%s Tees" % str(ev.get("tee_color", "Blue"))

		var rival_id := str(mstate.get("rivals", {}).get("active_rival_id", ""))
		if cm != null and not rival_id.is_empty():
			var rg: Dictionary = cm.get_universe_golfer(str(meta.get("career_id", "")), rival_id, int(mstate.get("current_season", 1)))
			_partner_lbl.text = "Rival in Field: %s" % str(rg.get("name", rival_id))
		else:
			_partner_lbl.text = "Featured Pairing on Tee #1"

		var has_resume: bool = (cm != null and bool(cm.has_resumable_round()))
		_abandon_btn.visible = has_resume
		if has_resume:
			var cp: Dictionary = cm.get_active_round_checkpoint()
			var hole_idx := int(cp.get("multiplayer_match_snapshot", {}).get("current_hole_index", 0)) + 1
			_primary_cta.text = "RESUME ROUND %d • HOLE %d" % [int(cp.get("round_num", rnum)), hole_idx]
			_UIIcons.apply_button_icon(_primary_cta, "play_triangle", 20, ThemeManager.COLOR_TEXT_PRIMARY)
		else:
			var check := _CareerCourseService.check_venue_installed(_current_slot, req_holes)
			if bool(check.get("installed", false)):
				_primary_cta.text = "TEE OFF — ROUND %d" % rnum
				_UIIcons.apply_button_icon(_primary_cta, "play_triangle", 20, ThemeManager.COLOR_TEXT_PRIMARY)
			else:
				_primary_cta.text = "DOWNLOAD & PREPARE VENUE"
				_UIIcons.apply_button_icon(_primary_cta, "cloud_sync", 20, ThemeManager.COLOR_TEXT_PRIMARY)

	var s_pts := float(mstate.get("season_points", 0.0))
	var s_wins := int(mstate.get("season_wins", 0))
	var leg_pts := int(mstate.get("legacy_score", 0))
	_pts_kpi_lbl.text = "%.1f" % s_pts
	_wins_kpi_lbl.text = str(s_wins)
	_legacy_kpi_lbl.text = str(leg_pts)

	var lg := str(mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR))
	var target_pts := 650.0 if lg == _CareerConstants.LEAGUE_AMATEUR else (1200.0 if lg == _CareerConstants.LEAGUE_SEMI_PRO else 2200.0)
	_thermo_gauge.progress_ratio = clampf(s_pts / target_pts, 0.0, 1.0)
	_thermo_gauge.accent_color = ThemeManager.COLOR_ACCENT_EMERALD if _thermo_gauge.progress_ratio >= 0.70 else (
		ThemeManager.COLOR_ACCENT_GOLD if _thermo_gauge.progress_ratio >= 0.35 else ThemeManager.COLOR_ACCENT_CYAN
	)
	_thermo_gauge.queue_redraw()
	_thermo_sub_lbl.text = "Progress toward Tour Card / Playoffs target (%.0f / %.0f pts)" % [s_pts, target_pts]

	var diag := _CareerCaddieAnalytics.compute_pillars_and_leaks(mstate)
	var struggles: Array = diag.get("struggles", [])
	if int(mstate.get("caddie_stats", {}).get("holes_tracked", 0)) > 0 and not struggles.is_empty():
		_caddie_alert_lbl.text = "%s — %s" % [
			str(struggles[0].get("struggle_title", "")),
			str(struggles[0].get("evidence_bullets", [""])[0]),
		]
	else:
		_caddie_alert_lbl.text = "Play your first tournament round to populate Tour Benchmarks & Caddie tips."

	for c in _wire_vbox.get_children():
		c.queue_free()
	var wire: Array = mstate.get("tour_wire", [])
	if wire.is_empty():
		_add_wire_item("Welcome to Season %d! Tee off in the %s." % [
			int(mstate.get("current_season", 1)),
			_CareerConstants.get_league_label(lg),
		], ThemeManager.COLOR_ACCENT_EMERALD)
	else:
		for w in wire.slice(0, 8):
			_add_wire_item(str(w.get("headline", "")), ThemeManager.COLOR_ACCENT_CYAN)


func _add_wire_item(headline: String, accent: Color) -> void:
	var row := PanelContainer.new()
	ThemeManager.apply_table_row_style(row, true, false, accent)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(4, 18)
	dot.color = accent
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(dot)
	var wl := Label.new()
	wl.text = headline
	wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(wl, 13, "regular")
	wl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	hb.add_child(wl)
	_wire_vbox.add_child(row)


func _on_primary_cta_pressed() -> void:
	if _is_prepping or _is_launching_round:
		return
	var cm := _get_cm()
	if cm == null:
		return
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	var sched: Array = mstate.get("season_schedule", [])
	var eidx := int(mstate.get("current_event_idx", 0))

	if eidx >= sched.size():
		var next_s := int(mstate.get("current_season", 1)) + 1
		var cur_lg := str(mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR))
		_CareerSeasonEngine.initialize_member_season(mstate, meta, next_s, cur_lg)
		cm.save_active_member_state(mstate)
		refresh_view(meta, mstate)
		return

	if cm.has_resumable_round():
		_is_launching_round = true
		if _primary_cta != null:
			_primary_cta.disabled = true
		var r_res: Dictionary = cm.resume_active_tournament_round()
		if not r_res.get("ok", false):
			_is_launching_round = false
			if _primary_cta != null:
				_primary_cta.disabled = false
			if _hub != null:
				_hub.show_toast(str(r_res.get("error", "Unable to resume round.")), "error")
		return

	var req_holes := _CareerConstants.get_required_holes(str(meta.get("rules", {}).get("hole_length", "Full 18")))
	var check := _CareerCourseService.check_venue_installed(_current_slot, req_holes)
	if not bool(check.get("installed", false)):
		_is_prepping = true
		_prep_bar.visible = true
		_prep_status_lbl.visible = true
		_prep_bar.value = 10.0
		_prep_status_lbl.text = "Preparing %s..." % str(_current_slot.get("title", "Venue"))
		var prep_res: Dictionary = await _CareerCourseService.download_and_prepare_venue(
			get_tree(), _current_slot,
			func(_title: String, msg: String, pct: float):
				_prep_bar.value = pct * 100.0
				_prep_status_lbl.text = msg,
			req_holes
		)
		_is_prepping = false
		_prep_bar.visible = false
		_prep_status_lbl.visible = false
		if not prep_res.get("ok", false):
			if _hub != null:
				_hub.show_toast(str(prep_res.get("error", "Failed to prepare venue.")), "error")
			return
		refresh_view(meta, mstate)
		return

	_is_launching_round = true
	if _primary_cta != null:
		_primary_cta.disabled = true
	var start_res: Dictionary = cm.start_next_tournament_round()
	if not start_res.get("ok", false):
		_is_launching_round = false
		if _primary_cta != null:
			_primary_cta.disabled = false
		if _hub != null:
			_hub.show_toast(str(start_res.get("error", "Unable to start tournament round.")), "error")


func _on_withdraw_pressed() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	cm.get_store().clear_active_round(cm.active_career_id, cm.active_member_key)
	if _hub != null:
		_hub.show_toast("Withdrew from suspended round.", "warning")
	refresh_view(cm.get_active_career_meta(), cm.get_active_member_state())


func _on_accept_battlefield_promo() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	var target_lg := str(mstate.get("pending_battlefield_promotion", ""))
	if target_lg.is_empty():
		return
	mstate["pending_battlefield_promotion"] = ""
	_CareerSeasonEngine.initialize_member_season(mstate, meta, int(mstate.get("current_season", 1)) + 1, target_lg)
	cm.save_active_member_state(mstate)
	if _hub != null:
		_hub.show_toast("Promoted to %s!" % _CareerConstants.get_league_label(target_lg), "success")
	refresh_view(meta, mstate)
