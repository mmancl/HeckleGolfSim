extends Control

## Career Hub Shell: Modern Sports Broadcast frame with UIShellHeader, UITabPills,
## Tier-Adaptive Atmospheric Backdrop, Vault Switcher, Local Member Switcher (CH11),
## BudgetPausedBanner, and CH19 return restoration.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerVaultPanel = preload("res://UI/CareerMode/career_vault_panel.gd")
const _TourCentralTab = preload("res://UI/CareerMode/career_tour_central_tab.gd")
const _ScheduleStandingsTab = preload("res://UI/CareerMode/career_schedule_standings_tab.gd")
const _RivalsTab = preload("res://UI/CareerMode/career_rivals_tab.gd")
const _CaddieLabTab = preload("res://UI/CareerMode/career_caddie_lab_tab.gd")
const _LegacyTrophyTab = preload("res://UI/CareerMode/career_legacy_trophy_tab.gd")
const _BudgetPausedBanner = preload("res://UI/Account/budget_paused_banner.gd")

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIShellHeader = preload("res://UI/Components/ui_shell_header.gd")
const _UITabPills = preload("res://UI/Components/ui_tab_pills.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")
const _UIToast = preload("res://UI/Components/ui_toast.gd")

const TAB_IDS: Array[String] = ["tour_central", "schedule", "rivals", "caddie_lab", "legacy"]
const TAB_DEFS: Array[Dictionary] = [
	{"id": "tour_central", "label": "Tour Central", "icon": "flag_pin"},
	{"id": "schedule", "label": "Standings", "icon": "calendar"},
	{"id": "rivals", "label": "Rivals", "icon": "swords"},
	{"id": "caddie_lab", "label": "Caddie Lab", "icon": "target_reticle"},
	{"id": "legacy", "label": "Legacy", "icon": "trophy"},
]

@onready var _root_vbox: VBoxContainer = $MainMargin/RootVBox
@onready var _backdrop_tint: ColorRect = $BackdropTint

var _shell_header: Control
var _back_btn: Button
var _tab_pills: Control
var _points_pill: Control
var _owgr_pill: Control
var _vault_btn: Button
var _member_btn: Button
var _code_btn: Button
var _sync_btn: Button
var _budget_banner: Control
var _tab_container: Control
var _tab_views: Dictionary = {}
var _active_tab_id: String = "tour_central"
var _vault_panel: Control = null
var _modal_root: Control = null


func _ready() -> void:
	SceneManager.current_scene = self
	_setup_backdrop_scrim()
	_build_shell_ui()
	_connect_career_signals()
	_handle_entry_state()


func _get_cm() -> Node:
	return get_node_or_null("/root/CareerManager")


func _setup_backdrop_scrim() -> void:
	if _backdrop_tint != null:
		_backdrop_tint.color = Color(0.03, 0.055, 0.095, 0.80)
	var scrim := TextureRect.new()
	scrim.name = "AtmosphericScrim"
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.texture = ThemeManager.create_vertical_scrim_texture(0.36, 0.58, 0.92)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)
	var tint_idx := _backdrop_tint.get_index() if _backdrop_tint != null else 1
	move_child(scrim, tint_idx + 1)


func _build_shell_ui() -> void:
	# 1. Top Broadcast Shell Header (64px)
	_shell_header = _UIShellHeader.new()
	_shell_header.name = "CareerBroadcastHeader"
	_shell_header.configure("SEASON 01", "AMATEUR CIRCUIT", "MENU", true)
	var header_hbox := _shell_header.get_node_or_null("HeaderHBox") as HBoxContainer
	if header_hbox != null:
		header_hbox.add_theme_constant_override("separation", 10)
	_shell_header.actions_box.add_theme_constant_override("separation", 6)
	_shell_header.back_pressed.connect(_on_back_to_main_menu)
	_back_btn = _shell_header.back_button
	_back_btn.name = "BackToMainMenuButton"
	_back_btn.custom_minimum_size = Vector2(90, 44)
	_back_btn.add_theme_font_size_override("font_size", 14)
	apply_focus_border(_back_btn)
	_root_vbox.add_child(_shell_header)

	# Center segmented pill tabs
	_tab_pills = _UITabPills.new()
	_tab_pills.name = "CareerTabPills"
	_tab_pills.set_tabs(TAB_DEFS, _active_tab_id)
	for tid in TAB_IDS:
		var tb: Button = _tab_pills.get_tab_button(tid)
		if tb != null:
			tb.add_theme_font_size_override("font_size", 14)
	_tab_pills.tab_selected.connect(func(tid: String): switch_tab(tid))
	_shell_header.center_box.add_child(_tab_pills)

	# Right floating bio & action strip
	_points_pill = _UIStatusPill.new()
	_points_pill.name = "SeasonPointsPill"
	_points_pill.set_status("0.0 PTS", ThemeManager.COLOR_ACCENT_GOLD, false, "trophy", true)
	_shell_header.actions_box.add_child(_points_pill)

	_owgr_pill = _UIStatusPill.new()
	_owgr_pill.name = "OwgrStatusPill"
	_owgr_pill.set_status("OWGR #181", ThemeManager.COLOR_ACCENT_CYAN, false, "globe", true)
	_shell_header.actions_box.add_child(_owgr_pill)

	_member_btn = Button.new()
	_member_btn.name = "ActiveMemberButton"
	_member_btn.text = "Player"
	_member_btn.custom_minimum_size = Vector2(94, 44)
	_member_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_nav_button_style(_member_btn, 999)
	_member_btn.add_theme_font_size_override("font_size", 14)
	_UIIcons.apply_button_icon(_member_btn, "user_avatar", 15, ThemeManager.COLOR_TEXT_SECONDARY)
	apply_focus_border(_member_btn)
	_member_btn.pressed.connect(_on_cycle_or_pick_local_member)
	_shell_header.actions_box.add_child(_member_btn)

	_code_btn = Button.new()
	_code_btn.name = "InviteCodeButton"
	_code_btn.text = "Invite"
	_code_btn.custom_minimum_size = Vector2(88, 44)
	ThemeManager.apply_nav_button_style(_code_btn, 999)
	_code_btn.add_theme_font_size_override("font_size", 14)
	_UIIcons.apply_button_icon(_code_btn, "users_group", 15, ThemeManager.COLOR_ACCENT_CYAN)
	apply_focus_border(_code_btn)
	_code_btn.pressed.connect(_on_invite_or_copy_code_pressed)
	_shell_header.actions_box.add_child(_code_btn)

	_sync_btn = Button.new()
	_sync_btn.name = "SyncCareerButton"
	_sync_btn.text = ""
	_sync_btn.tooltip_text = "Sync Career"
	_sync_btn.custom_minimum_size = Vector2(44, 44)
	ThemeManager.apply_icon_button_style(_sync_btn, 999, 10)
	_UIIcons.apply_button_icon(_sync_btn, "refresh", 17, ThemeManager.COLOR_TEXT_SECONDARY)
	apply_focus_border(_sync_btn)
	_sync_btn.pressed.connect(_on_sync_pressed)
	_shell_header.actions_box.add_child(_sync_btn)

	_vault_btn = Button.new()
	_vault_btn.name = "CareerVaultButton"
	_vault_btn.text = "SWITCH CAREER"
	_vault_btn.custom_minimum_size = Vector2(142, 44)
	ThemeManager.apply_secondary_button_style(_vault_btn, 999)
	_vault_btn.add_theme_font_size_override("font_size", 14)
	_UIIcons.apply_button_icon(_vault_btn, "golf_bag", 15, ThemeManager.COLOR_ACCENT_GOLD)
	apply_focus_border(_vault_btn)
	_vault_btn.pressed.connect(func(): open_vault_panel(false))
	_shell_header.actions_box.add_child(_vault_btn)

	# 2. Budget Paused Banner (auto-manages visibility)
	_budget_banner = _BudgetPausedBanner.new()
	_root_vbox.add_child(_budget_banner)

	# 3. Content Area
	_tab_container = Control.new()
	_tab_container.name = "TabContentContainer"
	_tab_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tab_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vbox.add_child(_tab_container)

	_tab_views["tour_central"] = _TourCentralTab.new(self)
	_tab_views["schedule"] = _ScheduleStandingsTab.new(self)
	_tab_views["rivals"] = _RivalsTab.new(self)
	_tab_views["caddie_lab"] = _CaddieLabTab.new(self)
	_tab_views["legacy"] = _LegacyTrophyTab.new(self)

	for tid in _tab_views.keys():
		var view: Control = _tab_views[tid]
		view.set_anchors_preset(Control.PRESET_FULL_RECT)
		view.visible = false
		_tab_container.add_child(view)

	# 4. Overlay layers for Vault & Generic Modals
	_vault_panel = _CareerVaultPanel.new(self)
	_vault_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vault_panel.visible = false
	add_child(_vault_panel)

	_modal_root = Control.new()
	_modal_root.name = "CareerHubModalRoot"
	_modal_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_root.visible = false
	add_child(_modal_root)

	_wire_shell_focus_neighbors()


func _wire_shell_focus_neighbors() -> void:
	var row_btns: Array[Button] = [_back_btn]
	for tid in TAB_IDS:
		var tb: Button = _tab_pills.get_tab_button(tid)
		if tb != null:
			row_btns.append(tb)
	row_btns.append_array([_member_btn, _code_btn, _sync_btn, _vault_btn])

	for i in range(row_btns.size()):
		var b := row_btns[i]
		var prev := row_btns[(i - 1 + row_btns.size()) % row_btns.size()]
		var nxt := row_btns[(i + 1) % row_btns.size()]
		b.focus_neighbor_left = b.get_path_to(prev)
		b.focus_neighbor_right = b.get_path_to(nxt)


func _connect_career_signals() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	if not cm.active_career_changed.is_connected(_on_career_changed):
		cm.active_career_changed.connect(_on_career_changed)
	if not cm.career_state_updated.is_connected(_on_career_changed):
		cm.career_state_updated.connect(_on_career_changed)
	if not cm.career_list_changed.is_connected(_refresh_all):
		cm.career_list_changed.connect(_refresh_all)


func _on_career_changed(_cid: String, _mk: String) -> void:
	_refresh_all()


func _handle_entry_state() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var target_tab := "tour_central"
	if not cm.pending_hub_return_context.is_empty():
		var ctx: Dictionary = cm.pending_hub_return_context.duplicate(true)
		cm.pending_hub_return_context.clear()
		var cid := str(ctx.get("career_id", ""))
		var mkey := str(ctx.get("member_key", ""))
		if not cid.is_empty():
			cm.select_active_career(cid, mkey)
		target_tab = str(ctx.get("tab", "caddie_lab"))

	var careers: Array = cm.list_careers_for_local_user()
	if careers.is_empty():
		switch_tab("tour_central")
		open_vault_panel(true)
		return

	if cm.active_career_id.is_empty():
		cm.select_active_career(str(careers[0].get("career_id", "")))

	_refresh_all()
	switch_tab(target_tab)
	if cm.get_active_career_meta().get("is_cloud_shared", false):
		var sync = cm.get_sync_service()
		if sync != null:
			sync.sync_career_members(cm.active_career_id, false)


func _refresh_all() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	if meta.is_empty() or mstate.is_empty():
		_shell_header.configure("CAREER HUB", "CREATE OR JOIN A CAREER", "MAIN MENU", true)
		_vault_btn.text = "CAREER VAULT"
		_member_btn.text = "Player"
		_points_pill.set_status("0.0 PTS", ThemeManager.COLOR_ACCENT_GOLD, false, "trophy", true)
		_owgr_pill.set_status("OWGR --", ThemeManager.COLOR_ACCENT_CYAN, false, "globe", true)
		_code_btn.visible = false
		_apply_tier_atmosphere(_CareerConstants.LEAGUE_AMATEUR, false)
		return

	var lg := str(mstate.get("current_league", _CareerConstants.LEAGUE_AMATEUR))
	var s_num := int(mstate.get("current_season", 1))
	var owgr := int(mstate.get("owgr_rank", 181))
	var s_pts := float(mstate.get("season_points", 0.0))
	var league_label := _CareerConstants.get_league_label(lg).to_upper()
	var career_title := str(meta.get("career_name", "Career")).to_upper()

	# Check if current event is Major or Playoff week for atmospheric glow
	var sched: Array = mstate.get("season_schedule", [])
	var eidx := int(mstate.get("current_event_idx", 0))
	var is_major_week := false
	if eidx < sched.size():
		var etype := str(sched[eidx].get("event_type", ""))
		is_major_week = (etype == _CareerConstants.EVENT_MAJOR or etype == _CareerConstants.EVENT_PLAYOFF)

	_apply_tier_atmosphere(lg, is_major_week)
	_shell_header.configure("SEASON %02d" % s_num, "%s • %s" % [league_label, career_title], "MAIN MENU", true)

	var tier_accent := _get_tier_accent(lg, is_major_week)
	_tab_pills.set_accent_color(tier_accent)

	_member_btn.text = str(mstate.get("player_name", "Player"))
	_points_pill.set_status("%.1f PTS" % s_pts, ThemeManager.COLOR_ACCENT_GOLD, false, "trophy", true)
	_owgr_pill.set_status("OWGR #%d" % owgr, ThemeManager.COLOR_ACCENT_CYAN, false, "globe", true)
	_vault_btn.text = "SWITCH CAREER"

	_code_btn.visible = true
	var jcode := str(meta.get("join_code", ""))
	if bool(meta.get("is_cloud_shared", false)) and not jcode.is_empty():
		_code_btn.text = jcode
		_code_btn.tooltip_text = "Copy Cloud Join Code %s" % jcode
	else:
		_code_btn.text = "Invite"
		_code_btn.tooltip_text = "Enable Cloud Invite Code"

	for tid in _tab_views.keys():
		var v = _tab_views[tid]
		if v != null and v.has_method("refresh_view"):
			v.refresh_view(meta, mstate)


func _get_tier_accent(league_id: String, is_major_week: bool) -> Color:
	if is_major_week:
		return ThemeManager.COLOR_ACCENT_GOLD
	match league_id:
		_CareerConstants.LEAGUE_PRO:
			return ThemeManager.COLOR_ACCENT_GOLD
		_CareerConstants.LEAGUE_SEMI_PRO:
			return ThemeManager.COLOR_ACCENT_EMERALD
		_:
			return ThemeManager.COLOR_ACCENT_CYAN


func _apply_tier_atmosphere(league_id: String, is_major_week: bool) -> void:
	if _backdrop_tint == null:
		return
	if is_major_week:
		_backdrop_tint.color = Color(0.085, 0.062, 0.024, 0.80)
		return
	match league_id:
		_CareerConstants.LEAGUE_PRO:
			_backdrop_tint.color = Color(0.065, 0.055, 0.028, 0.82)
		_CareerConstants.LEAGUE_SEMI_PRO:
			_backdrop_tint.color = Color(0.022, 0.068, 0.068, 0.82)
		_:
			_backdrop_tint.color = Color(0.026, 0.054, 0.098, 0.82)


func switch_tab(tab_id: String) -> void:
	if not _tab_views.has(tab_id):
		tab_id = "tour_central"
	_active_tab_id = tab_id
	if _tab_pills != null:
		_tab_pills.select_tab(tab_id, false)

	for tid in TAB_IDS:
		if _tab_views.has(tid):
			_tab_views[tid].visible = (tid == tab_id)

	var cur_view = _tab_views[tab_id]
	var cm := _get_cm()
	if cm != null and cur_view.has_method("refresh_view"):
		cur_view.refresh_view(cm.get_active_career_meta(), cm.get_active_member_state())

	_UIMotion.fade_slide_in(cur_view, 8.0, 0.16)

	if not _vault_panel.visible and not _modal_root.visible:
		if cur_view.has_method("get_default_focus_control"):
			var fc = cur_view.get_default_focus_control()
			if fc != null and is_instance_valid(fc) and fc.visible:
				fc.call_deferred("grab_focus")
				return
		var tb: Button = _tab_pills.get_tab_button(tab_id) if _tab_pills != null else null
		if tb != null and is_instance_valid(tb):
			tb.call_deferred("grab_focus")


func get_active_tab_id() -> String:
	return _active_tab_id


func open_vault_panel(welcome_mode: bool = false) -> void:
	_vault_panel.visible = true
	_vault_panel.open_panel(welcome_mode)
	_UIMotion.fade_slide_in(_vault_panel, 10.0, 0.18)
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").push_lock(_vault_panel)


func close_vault_panel() -> void:
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(_vault_panel, false)
	_vault_panel.visible = false
	_refresh_all()
	switch_tab(_active_tab_id)


func show_modal(modal_panel: Control, initial_focus: Control = null) -> void:
	for c in _modal_root.get_children():
		c.queue_free()
	var dimmer := ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.02, 0.032, 0.055, 0.78)
	_modal_root.add_child(dimmer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_root.add_child(center)
	center.add_child(modal_panel)
	_modal_root.visible = true
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").push_lock(_modal_root)
	if initial_focus != null and is_instance_valid(initial_focus):
		initial_focus.call_deferred("grab_focus")


func close_modal() -> void:
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(_modal_root, false)
	_modal_root.visible = false
	for c in _modal_root.get_children():
		c.queue_free()
	switch_tab(_active_tab_id)


func _on_cycle_or_pick_local_member() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var meta: Dictionary = cm.get_active_career_meta()
	var members: Array = meta.get("members", [])
	if members.size() <= 1:
		show_toast("Use Career Vault to add another local profile to this career.")
		return
	var cur_idx := 0
	for i in range(members.size()):
		if str(members[i].get("member_key", "")) == cm.active_member_key:
			cur_idx = i
			break
	var next_m: Dictionary = members[(cur_idx + 1) % members.size()]
	cm.select_active_career(cm.active_career_id, str(next_m.get("member_key", "")))
	show_toast("Switched active golfer to %s" % str(next_m.get("player_name", "Player")), "success")


func _on_invite_or_copy_code_pressed() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var meta: Dictionary = cm.get_active_career_meta()
	var code := str(meta.get("join_code", ""))
	if bool(meta.get("is_cloud_shared", false)) and not code.is_empty():
		DisplayServer.clipboard_set(code)
		show_toast("Copied Career Join Code %s to clipboard!" % code, "success")
		return
	var sync = cm.get_sync_service()
	if sync != null:
		show_toast("Publishing career for Cloud Invite Code...")
		var res: Dictionary = await sync.publish_career_to_cloud(cm.active_career_id)
		if res.get("ok", false):
			var new_code := str(res.get("join_code", ""))
			DisplayServer.clipboard_set(new_code)
			show_toast("Cloud Invite Code Ready: %s (copied!)" % new_code, "success")
			_refresh_all()
		else:
			show_toast(str(res.get("error", "Sign in under Account to publish a Cloud Shared Career.")), "warning")


func _on_sync_pressed() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var sync = cm.get_sync_service()
	if sync == null:
		return
	var res: Dictionary = await sync.sync_career_members(cm.active_career_id, true)
	if res.get("ok", false):
		show_toast("Career synchronized.", "success")
		_refresh_all()
	else:
		show_toast(str(res.get("error", "Offline — local career progress saved.")), "warning")


func _on_back_to_main_menu() -> void:
	SceneManager.load_main_menu()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var focus_owner := get_viewport().gui_get_focus_owner()
	if event.is_action_pressed("ui_cancel"):
		if _modal_root.visible:
			close_modal()
			get_viewport().set_input_as_handled()
			return
		if _vault_panel.visible:
			var cm := _get_cm()
			if cm != null and not cm.list_careers_for_local_user().is_empty():
				close_vault_panel()
				get_viewport().set_input_as_handled()
				return
		_on_back_to_main_menu()
		get_viewport().set_input_as_handled()
		return

	if focus_owner is LineEdit:
		return
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			var idx := (TAB_IDS.find(_active_tab_id) - 1 + TAB_IDS.size()) % TAB_IDS.size()
			switch_tab(TAB_IDS[idx])
			get_viewport().set_input_as_handled()
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			var idx := (TAB_IDS.find(_active_tab_id) + 1) % TAB_IDS.size()
			switch_tab(TAB_IDS[idx])
			get_viewport().set_input_as_handled()


func show_toast(msg: String, kind: String = "info") -> void:
	var old := get_node_or_null("CareerHubToast")
	if old != null:
		old.queue_free()
	var toast := _UIToast.show_toast(self, msg, kind, 3.0)
	if toast != null:
		toast.name = "CareerHubToast"


static func apply_focus_border(ctrl: Control) -> void:
	if ctrl == null:
		return
	ctrl.focus_mode = Control.FOCUS_ALL
	var fb := StyleBoxFlat.new()
	fb.bg_color = Color(0.12, 0.22, 0.34, 0.25)
	fb.border_color = ThemeManager.COLOR_BORDER_FOCUS
	fb.set_border_width_all(2)
	fb.set_corner_radius_all(8)
	ctrl.add_theme_stylebox_override("focus", fb)
