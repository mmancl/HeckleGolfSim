class_name CareerBroadcastHUD
extends Control

## In-Match TV Golf Broadcast Overlay for Career Mode (Holes CH13, CH25):
## - Collapsible Top-Right TV Leaderboard Bug ([L] toggle, Major gold bar, Projected Cut, Rival Watch)
## - Featured Group Lower-Third + Pace Switcher (Full Broadcast / Quick Trace / Solo Pace) + [Skip]
## - Slide-In Broadcast Stinger Toasts (auto-dismiss on aim input, never overlaps aiming reticle)

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")

signal skip_partner_shot_requested()
signal pace_mode_changed(new_mode: String)

var _tower_panel: PanelContainer
var _tower_header_lbl: Label
var _tower_sub_badge: Label
var _tower_rows_vbox: VBoxContainer
var _tower_footer_lbl: Label
var _collapse_btn: Button
var _is_collapsed: bool = false
var _tower_top_y: float = 140.0

var _partner_bug: PanelContainer
var _partner_lbl: Label
var _pace_btn: Button
var _skip_btn: Button
var _pace_mode: String = _CareerConstants.PACE_FULL_BROADCAST

var _stinger_panel: PanelContainer
var _stinger_lbl: Label
var _stinger_timer: float = 0.0
var _last_stinger_time: float = -999.0


func _init() -> void:
	name = "CareerBroadcastHUD"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()


func _build_ui() -> void:
	# 1. Top-Right TV Leaderboard Tower (positioned cleanly 8px below Wind Pill via set_top_offset)
	_tower_panel = PanelContainer.new()
	_tower_panel.name = "BroadcastLeaderboardTower"
	_tower_panel.anchor_left = 1.0
	_tower_panel.anchor_right = 1.0
	_tower_panel.anchor_top = 0.0
	_tower_panel.anchor_bottom = 0.0
	_tower_panel.offset_left = -334
	_tower_panel.offset_right = -24
	_tower_panel.offset_top = _tower_top_y
	_tower_panel.offset_bottom = _tower_top_y + 276.0
	ThemeManager.apply_broadcast_card_style(_tower_panel, ThemeManager.COLOR_ACCENT_CYAN, false, 10, 12)
	add_child(_tower_panel)

	var tvb := VBoxContainer.new()
	tvb.add_theme_constant_override("separation", 6)
	_tower_panel.add_child(tvb)

	var hdr_hb := HBoxContainer.new()
	hdr_hb.add_theme_constant_override("separation", 6)
	tvb.add_child(hdr_hb)

	var hdr_icon := _UIIcons.create_icon_rect("leaderboard_podium", 16, ThemeManager.COLOR_ACCENT_GOLD_BRIGHT)
	hdr_hb.add_child(hdr_icon)

	_tower_header_lbl = Label.new()
	_tower_header_lbl.text = "TOUR EVENT • RD 1/2"
	_tower_header_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tower_header_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_display_font(_tower_header_lbl, 16, "bold")
	_tower_header_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	hdr_hb.add_child(_tower_header_lbl)

	_collapse_btn = Button.new()
	_collapse_btn.name = "CollapseLeaderboardButton"
	_collapse_btn.text = "[L]"
	_collapse_btn.focus_mode = Control.FOCUS_ALL
	_collapse_btn.custom_minimum_size = Vector2(58, 30)
	ThemeManager.apply_nav_button_style(_collapse_btn, 6)
	_collapse_btn.add_theme_font_size_override("font_size", 11)
	_UIIcons.apply_button_icon(_collapse_btn, "chevron_down", 13, ThemeManager.COLOR_TEXT_SECONDARY)
	_collapse_btn.pressed.connect(toggle_leaderboard_collapsed)
	hdr_hb.add_child(_collapse_btn)

	_tower_sub_badge = Label.new()
	_tower_sub_badge.name = "BroadcastSubBadge"
	_tower_sub_badge.visible = false
	ThemeManager.apply_mono_font(_tower_sub_badge, 11, "bold")
	_tower_sub_badge.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	tvb.add_child(_tower_sub_badge)

	_tower_rows_vbox = VBoxContainer.new()
	_tower_rows_vbox.add_theme_constant_override("separation", 3)
	tvb.add_child(_tower_rows_vbox)

	_tower_footer_lbl = Label.new()
	_tower_footer_lbl.text = "PROJECTED CUT: E"
	ThemeManager.apply_mono_font(_tower_footer_lbl, 11, "bold")
	_tower_footer_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
	tvb.add_child(_tower_footer_lbl)

	# 2. Featured Group Partner Lower-Third + Pace Switcher
	_partner_bug = PanelContainer.new()
	_partner_bug.name = "FeaturedGroupLowerThird"
	_partner_bug.visible = false
	_partner_bug.anchor_left = 0.5
	_partner_bug.anchor_right = 0.5
	_partner_bug.anchor_top = 1.0
	_partner_bug.anchor_bottom = 1.0
	_partner_bug.offset_left = -360
	_partner_bug.offset_right = 360
	_partner_bug.offset_top = -132
	_partner_bug.offset_bottom = -78
	ThemeManager.apply_broadcast_card_style(_partner_bug, ThemeManager.COLOR_ACCENT_EMERALD, true, 10, 12)
	add_child(_partner_bug)

	var phb := HBoxContainer.new()
	phb.add_theme_constant_override("separation", 10)
	_partner_bug.add_child(phb)

	phb.add_child(_UIIcons.create_icon_rect("users_group", 18, ThemeManager.COLOR_ACCENT_EMERALD))

	_partner_lbl = Label.new()
	_partner_lbl.text = "FEATURED GROUP | PARTNER"
	_partner_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_partner_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_ui_font(_partner_lbl, 13, "semibold")
	_partner_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	phb.add_child(_partner_lbl)

	_pace_btn = Button.new()
	_pace_btn.name = "PaceCycleButton"
	_pace_btn.text = "Pace: Broadcast"
	_pace_btn.focus_mode = Control.FOCUS_ALL
	_pace_btn.custom_minimum_size = Vector2(150, 36)
	ThemeManager.apply_secondary_button_style(_pace_btn, 8)
	_pace_btn.add_theme_font_size_override("font_size", 12)
	_pace_btn.pressed.connect(cycle_pace_mode)
	phb.add_child(_pace_btn)

	_skip_btn = Button.new()
	_skip_btn.name = "SkipPartnerShotButton"
	_skip_btn.text = "Skip"
	_skip_btn.focus_mode = Control.FOCUS_ALL
	_skip_btn.custom_minimum_size = Vector2(92, 36)
	ThemeManager.apply_nav_button_style(_skip_btn, 8)
	_skip_btn.add_theme_font_size_override("font_size", 12)
	_UIIcons.apply_button_icon(_skip_btn, "play_triangle", 14, ThemeManager.COLOR_ACCENT_GOLD_BRIGHT)
	_skip_btn.pressed.connect(func(): skip_partner_shot_requested.emit())
	phb.add_child(_skip_btn)

	# 3. Safe-Zone Slide-In Broadcast Stinger Toast (Top-Center below Aim)
	_stinger_panel = PanelContainer.new()
	_stinger_panel.name = "BroadcastStingerToast"
	_stinger_panel.visible = false
	_stinger_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stinger_panel.anchor_left = 0.0
	_stinger_panel.anchor_right = 0.0
	_stinger_panel.anchor_top = 1.0
	_stinger_panel.anchor_bottom = 1.0
	_stinger_panel.offset_left = 30
	_stinger_panel.offset_right = 470
	_stinger_panel.offset_top = -176
	_stinger_panel.offset_bottom = -124
	ThemeManager.apply_broadcast_card_style(_stinger_panel, ThemeManager.COLOR_ACCENT_GOLD, true, 10, 12)
	add_child(_stinger_panel)

	var stinger_hb := HBoxContainer.new()
	stinger_hb.add_theme_constant_override("separation", 8)
	stinger_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stinger_panel.add_child(stinger_hb)
	stinger_hb.add_child(_UIIcons.create_icon_rect("trophy", 18, ThemeManager.COLOR_ACCENT_GOLD_BRIGHT))

	_stinger_lbl = Label.new()
	_stinger_lbl.text = ""
	_stinger_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stinger_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_stinger_lbl, 13, "bold")
	_stinger_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	stinger_hb.add_child(_stinger_lbl)


func set_top_offset(top_y: float) -> void:
	_tower_top_y = top_y
	if _tower_panel != null and is_instance_valid(_tower_panel):
		_tower_panel.offset_top = _tower_top_y
		_tower_panel.offset_bottom = _tower_top_y + (54.0 if _is_collapsed else 276.0)


func get_tower_bottom_y() -> float:
	if _tower_panel == null or not is_instance_valid(_tower_panel) or not _tower_panel.visible:
		return _tower_top_y
	return _tower_panel.offset_bottom


func _process(delta: float) -> void:
	if _stinger_panel.visible:
		_stinger_timer -= delta
		if _stinger_timer <= 0.0:
			_stinger_panel.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_L:
			toggle_leaderboard_collapsed()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_SPACE and _partner_bug.visible:
			skip_partner_shot_requested.emit()


func toggle_leaderboard_collapsed() -> void:
	_is_collapsed = not _is_collapsed
	_tower_rows_vbox.visible = not _is_collapsed
	_tower_footer_lbl.visible = not _is_collapsed
	if _tower_sub_badge != null:
		_tower_sub_badge.visible = (not _is_collapsed) and (not _tower_sub_badge.text.is_empty())
	_collapse_btn.text = "[L]"
	_UIIcons.apply_button_icon(_collapse_btn, "chevron_right" if _is_collapsed else "chevron_down", 13, ThemeManager.COLOR_TEXT_SECONDARY)
	_tower_panel.offset_bottom = _tower_top_y + (54.0 if _is_collapsed else 276.0)


func is_leaderboard_collapsed() -> bool:
	return _is_collapsed


func cycle_pace_mode() -> String:
	match _pace_mode:
		_CareerConstants.PACE_FULL_BROADCAST:
			_pace_mode = _CareerConstants.PACE_QUICK_TRACE
		_CareerConstants.PACE_QUICK_TRACE:
			_pace_mode = _CareerConstants.PACE_SOLO
		_:
			_pace_mode = _CareerConstants.PACE_FULL_BROADCAST
	_update_pace_button_text()
	pace_mode_changed.emit(_pace_mode)
	return _pace_mode


func get_pace_mode() -> String:
	return _pace_mode


func set_pace_mode(mode: String) -> void:
	_pace_mode = mode
	_update_pace_button_text()


func _update_pace_button_text() -> void:
	if _pace_btn != null:
		_pace_btn.text = "Pace: %s" % str(_CareerConstants.PACE_LABELS.get(_pace_mode, "Broadcast"))


func update_broadcast_state(ctx: Dictionary, leaderboard: Array[Dictionary]) -> void:
	var title := str(ctx.get("event_title", "Tour Event"))
	var rnum := int(ctx.get("round_num", 1))
	var tot_r := int(ctx.get("total_rounds", 1))
	var is_major := str(ctx.get("event_type", "")) == _CareerConstants.EVENT_MAJOR
	_tower_header_lbl.text = "%s • RD %d/%d" % [title.to_upper().substr(0, 22), rnum, tot_r]
	_tower_header_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if is_major else ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	ThemeManager.apply_broadcast_card_style(_tower_panel, ThemeManager.COLOR_ACCENT_GOLD if is_major else ThemeManager.COLOR_ACCENT_CYAN, false, 10, 12)

	for c in _tower_rows_vbox.get_children():
		c.queue_free()

	var human_id := str(ctx.get("human_member_key", ""))
	var partner_id := str(ctx.get("partner_info", {}).get("golfer_id", ""))
	var rival_id := str(ctx.get("active_rival_id", ""))
	var shown := {}

	var human_tp := 0
	var rival_tp := 0
	var rival_name := ""
	var has_rival := false
	for row in leaderboard:
		var eid := str(row.get("entity_id", ""))
		if eid == human_id or bool(row.get("is_human", false)):
			human_tp = int(row.get("to_par", 0))
		if not rival_id.is_empty() and eid == rival_id:
			has_rival = true
			rival_tp = int(row.get("to_par", 0))
			rival_name = str(row.get("name", "RIVAL")).to_upper().substr(0, 10)

	if _tower_sub_badge != null:
		var parts: Array[String] = []
		var proj_rank := int(ctx.get("projected_fedex_rank", 0))
		if proj_rank > 0:
			parts.append("PROJ #%d" % proj_rank)
		if has_rival:
			var diff := rival_tp - human_tp
			var status := ("+%d UP" % diff) if diff > 0 else (("-%d DN" % abs(diff)) if diff < 0 else "AS")
			parts.append("VS %s: %s" % [rival_name, status])
		_tower_sub_badge.text = "  •  ".join(parts)
		_tower_sub_badge.visible = (not _is_collapsed) and (not _tower_sub_badge.text.is_empty())

	for i in range(mini(5, leaderboard.size())):
		var row := leaderboard[i]
		shown[str(row.get("entity_id", ""))] = true
		_add_tower_row(row, human_id, rival_id)

	var extra_rows: Array[Dictionary] = []
	for row in leaderboard:
		var eid := str(row.get("entity_id", ""))
		if not shown.has(eid) and (eid == human_id or eid == partner_id):
			extra_rows.append(row)
			shown[eid] = true

	if not extra_rows.is_empty():
		var sep := HSeparator.new()
		_tower_rows_vbox.add_child(sep)
		for er in extra_rows:
			_add_tower_row(er, human_id, rival_id)

	var cut_cnt := int(ctx.get("cut_line_count", 0))
	if cut_cnt > 0 and leaderboard.size() > cut_cnt:
		var cut_tp := int(leaderboard[cut_cnt - 1].get("to_par", 0))
		_tower_footer_lbl.text = "PROJECTED CUT: %s (Top %d & ties)" % [_fmt_tp(cut_tp), cut_cnt]
	else:
		_tower_footer_lbl.text = "TOUR STANDINGS LIVE"


func _add_tower_row(row: Dictionary, human_id: String, rival_id: String) -> void:
	var eid := str(row.get("entity_id", ""))
	var is_you := (eid == human_id) or bool(row.get("is_human", false))
	var is_rival := (not rival_id.is_empty() and eid == rival_id)
	var is_ghost := bool(row.get("is_ghost_peer", false))

	var row_hb := HBoxContainer.new()
	row_hb.add_theme_constant_override("separation", 6)

	var pos_lbl := Label.new()
	pos_lbl.text = "%-3s" % str(row.get("pos_label", "-"))
	pos_lbl.custom_minimum_size = Vector2(28, 0)
	ThemeManager.apply_mono_font(pos_lbl, 12, "bold")
	pos_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if is_you else ThemeManager.COLOR_TEXT_MUTED)
	row_hb.add_child(pos_lbl)

	if is_rival:
		row_hb.add_child(_UIIcons.create_icon_rect("swords", 13, ThemeManager.COLOR_ACCENT_CRIMSON))
	elif is_ghost:
		row_hb.add_child(_UIIcons.create_icon_rect("user_avatar", 13, ThemeManager.COLOR_ACCENT_CYAN))

	var name_lbl := Label.new()
	name_lbl.text = str(row.get("name", "")).substr(0, 14)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_ui_font(name_lbl, 12, "bold" if is_you else "semibold")
	name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD if is_you else ThemeManager.COLOR_TEXT_PRIMARY)
	row_hb.add_child(name_lbl)

	var score_lbl := Label.new()
	var tp := int(row.get("to_par", 0))
	score_lbl.text = _fmt_tp(tp)
	score_lbl.custom_minimum_size = Vector2(36, 0)
	score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemeManager.apply_mono_font(score_lbl, 12, "bold")
	var score_col := ThemeManager.COLOR_TEXT_GOLD if is_you else (ThemeManager.COLOR_TEXT_SUCCESS if tp < 0 else ThemeManager.COLOR_TEXT_PRIMARY)
	score_lbl.add_theme_color_override("font_color", score_col)
	row_hb.add_child(score_lbl)

	var thru_lbl := Label.new()
	thru_lbl.text = "(%s)" % str(row.get("thru_label", "-"))
	thru_lbl.custom_minimum_size = Vector2(38, 0)
	thru_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ThemeManager.apply_mono_font(thru_lbl, 11, "medium")
	thru_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	row_hb.add_child(thru_lbl)

	_tower_rows_vbox.add_child(row_hb)


func show_partner_lower_third(visible_flag: bool, partner_name: String = "", pos_label: String = "", to_par: int = 0, club: String = "") -> void:
	_partner_bug.visible = visible_flag
	if visible_flag:
		_partner_lbl.text = "FEATURED GROUP | %s • %s (%s) • %s" % [
			partner_name, pos_label, _fmt_tp(to_par), club
		]
		_UIMotion.fade_slide_in(_partner_bug, 8.0, 0.18)


func show_broadcast_stinger(headline: String) -> void:
	if headline.is_empty():
		return
	var now := Time.get_unix_time_from_system()
	if (now - _last_stinger_time) < 18.0:
		return
	_last_stinger_time = now
	_stinger_lbl.text = headline
	_stinger_panel.visible = true
	_stinger_timer = 3.8
	_UIMotion.fade_slide_in(_stinger_panel, 8.0, 0.18)


func dismiss_stinger_for_aim() -> void:
	_stinger_panel.visible = false


static func _fmt_tp(tp: int) -> String:
	if tp == 0:
		return "E"
	return ("+%d" % tp) if tp > 0 else str(tp)
