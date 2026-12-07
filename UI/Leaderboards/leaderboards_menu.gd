class_name LeaderboardsMenu
extends Control

## Global Leaderboards Menu for Heckle Golf Simulator.
## Displays public rankings across 7 categories without requiring authentication,
## highlights signed-in player's row and friends, shows personal best strip,
## handles 10-minute caching, budget paused state, and 100% controller navigation.

const LeaderboardService = preload("res://Utils/Cloud/leaderboard_service.gd")
const BudgetPausedBanner = preload("res://UI/Account/budget_paused_banner.gd")
const TouchScrollHelper = preload("res://Utils/touch_scroll_helper.gd")
const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")

@onready var _back_button: Button = $VBoxContainer/HeaderBar/MarginContainer/HBoxContainer/BackButton
@onready var _refresh_button: Button = $VBoxContainer/HeaderBar/MarginContainer/HBoxContainer/RightHBox/RefreshButton
@onready var _account_button: Button = $VBoxContainer/HeaderBar/MarginContainer/HBoxContainer/RightHBox/AccountButton
@onready var _status_label: Label = $VBoxContainer/HeaderBar/MarginContainer/HBoxContainer/RightHBox/StatusLabel
@onready var _budget_banner: BudgetPausedBanner = $VBoxContainer/BudgetPausedBanner
@onready var _offline_banner: PanelContainer = $VBoxContainer/OfflineBanner
@onready var _timeframe_container: HBoxContainer = $VBoxContainer/TimeframeBar/HBoxContainer/TimeframeContainer
@onready var _period_hint_label: Label = $VBoxContainer/TimeframeBar/HBoxContainer/PeriodHintLabel
@onready var _tabs_container: HBoxContainer = $VBoxContainer/TabsBar/ScrollContainer/TabsContainer
@onready var _scroll_container: ScrollContainer = $VBoxContainer/TableArea/ScrollContainer
@onready var _rows_container: VBoxContainer = $VBoxContainer/TableArea/ScrollContainer/RowsContainer
@onready var _empty_label: Label = $VBoxContainer/TableArea/EmptyLabel
@onready var _loading_indicator: Label = $VBoxContainer/TableArea/LoadingLabel
@onready var _pb_strip: PanelContainer = $VBoxContainer/BottomStripContainer/PersonalBestStrip
@onready var _pb_stat_label: Label = $VBoxContainer/BottomStripContainer/PersonalBestStrip/MarginContainer/HBoxContainer/StatValueLabel
@onready var _pb_sync_label: Label = $VBoxContainer/BottomStripContainer/PersonalBestStrip/MarginContainer/HBoxContainer/SyncStatusLabel
@onready var _pb_player_label: Label = $VBoxContainer/BottomStripContainer/PersonalBestStrip/MarginContainer/HBoxContainer/PlayerNameLabel

var leaderboard_service: LeaderboardService = null
var active_timeframe_id: String = "all_time"
var _active_timeframe_index: int = 3
var _timeframe_buttons: Array[Button] = []
var active_category_id: String = "longest_drive"
var _active_tab_index: int = 0
var _tab_buttons: Array[Button] = []
var _row_buttons: Array[Button] = []
var _last_refresh_ticks: int = -999999
var _current_entries: Array = []
var _last_updated_time: int = 0


func _ready() -> void:
	if leaderboard_service == null:
		leaderboard_service = LeaderboardService.new()

	_setup_header_styles()
	_setup_table_scroll()
	_connect_signals()

	_render_timeframe_tabs()
	_render_category_tabs()
	_load_current_category(false)
	_update_personal_best_strip()

	if has_node("/root/CloudSync"):
		var cs = get_node("/root/CloudSync")
		if cs.has_method("sync_all_eligible_profiles"):
			cs.sync_all_eligible_profiles("leaderboard_open")

	call_deferred("_grab_initial_focus")


func _setup_header_styles() -> void:
	var title_lbl := get_node_or_null("VBoxContainer/HeaderBar/MarginContainer/HBoxContainer/TitleLabel") as Label
	if title_lbl != null:
		ThemeManager.apply_display_font(title_lbl, 30, "bold")
		title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)

	if _back_button != null:
		ThemeManager.apply_nav_button_style(_back_button, 999)
		_UIIcons.apply_button_icon(_back_button, "arrow_left", 16, ThemeManager.COLOR_TEXT_PRIMARY)
	if _refresh_button != null:
		ThemeManager.apply_nav_button_style(_refresh_button, 8)
		_UIIcons.apply_button_icon(_refresh_button, "refresh", 16, ThemeManager.COLOR_ACCENT_EMERALD)
	if _account_button != null:
		ThemeManager.apply_primary_button_style(_account_button, 8)
		_UIIcons.apply_button_icon(_account_button, "cloud_sync", 16, ThemeManager.COLOR_TEXT_PRIMARY)

	if _offline_banner != null:
		_offline_banner.visible = false
		ThemeManager.apply_broadcast_card_style(_offline_banner, ThemeManager.COLOR_ACCENT_CYAN, false, 8, 10)

	if _pb_strip != null:
		ThemeManager.apply_broadcast_card_style(_pb_strip, ThemeManager.COLOR_ACCENT_EMERALD, false, 10, 12)
	if _pb_stat_label != null:
		ThemeManager.apply_mono_font(_pb_stat_label, 18, "bold")
	if _pb_player_label != null:
		ThemeManager.apply_ui_font(_pb_player_label, 14, "semibold")
	if _pb_sync_label != null:
		ThemeManager.apply_ui_font(_pb_sync_label, 13, "medium")


func _setup_table_scroll() -> void:
	if _scroll_container != null:
		_scroll_container.follow_focus = true
		ThemeManager.apply_scroll_container_style(_scroll_container)
		TouchScrollHelper.attach_to(_scroll_container)


func _connect_signals() -> void:
	if _back_button != null and not _back_button.pressed.is_connected(_on_back_pressed):
		_back_button.pressed.connect(_on_back_pressed)
	if _refresh_button != null and not _refresh_button.pressed.is_connected(_on_refresh_pressed):
		_refresh_button.pressed.connect(_on_refresh_pressed)
	if _account_button != null and not _account_button.pressed.is_connected(_on_account_pressed):
		_account_button.pressed.connect(_on_account_pressed)

	var auth := _get_cloud_auth()
	if auth != null and auth.has_signal("auth_state_changed"):
		if not auth.auth_state_changed.is_connected(_on_auth_state_changed):
			auth.auth_state_changed.connect(_on_auth_state_changed)


func _on_auth_state_changed(_is_signed_in: bool, _user: Dictionary) -> void:
	_update_personal_best_strip()
	_render_leaderboard_rows(_current_entries, false)
	_update_controller_focus_navigation()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if has_node("/root/UIFocusGuard"):
		var ufg = get_node("/root/UIFocusGuard")
		if ufg.is_modal_active():
			return
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()


func _on_back_pressed() -> void:
	if has_node("/root/SceneManager"):
		get_node("/root/SceneManager").change_scene("res://UI/MainMenu/main_menu.tscn")
	elif get_tree() != null:
		get_tree().change_scene_to_file("res://UI/MainMenu/main_menu.tscn")


func _on_refresh_pressed() -> void:
	var now_ticks: int = Time.get_ticks_msec()
	# 30 second throttle
	if _last_refresh_ticks > 0 and (now_ticks - _last_refresh_ticks) < 30000:
		var remaining_sec: int = int(ceil((30000 - (now_ticks - _last_refresh_ticks)) / 1000.0))
		_set_status_text("Please wait %ds to refresh" % remaining_sec)
		return

	_last_refresh_ticks = now_ticks
	if has_node("/root/CloudSync"):
		var cs = get_node("/root/CloudSync")
		if cs.has_method("sync_all_eligible_profiles"):
			cs.sync_all_eligible_profiles("leaderboard_refresh")
	_load_current_category(true)


func _on_account_pressed() -> void:
	var modal_scene = load("res://UI/Account/account_modal.tscn")
	if modal_scene != null:
		var modal = modal_scene.instantiate()
		modal.name = "AccountModal"
		if modal.has_signal("closed"):
			modal.closed.connect(func():
				_update_personal_best_strip()
				_render_leaderboard_rows(_current_entries, false)
				_update_controller_focus_navigation()
			)
		add_child(modal)


func _render_timeframe_tabs() -> void:
	if _timeframe_container == null:
		return

	for child in _timeframe_container.get_children():
		_timeframe_container.remove_child(child)
		child.queue_free()

	_timeframe_buttons.clear()
	var tfs := LeaderboardService.get_timeframes()

	for i in range(tfs.size()):
		var tf_def: Dictionary = tfs[i]
		var tf_id: String = tf_def.get("id", "")
		if tf_id == active_timeframe_id:
			_active_timeframe_index = i
		var btn := Button.new()
		btn.name = "Timeframe_%s" % tf_id
		btn.text = tf_def.get("title", tf_id)
		btn.focus_mode = Control.FOCUS_ALL
		btn.custom_minimum_size = Vector2(110, 38)

		var idx := i
		btn.pressed.connect(func():
			_select_timeframe_index(idx)
		)

		_timeframe_container.add_child(btn)
		_timeframe_buttons.append(btn)

	_update_timeframe_styles()
	_update_period_hint_label()


func _select_timeframe_index(index: int) -> void:
	if index < 0 or index >= _timeframe_buttons.size():
		return
	_active_timeframe_index = index
	var tfs := LeaderboardService.get_timeframes()
	if index < tfs.size():
		active_timeframe_id = tfs[index].get("id", "all_time")
	_update_timeframe_styles()
	_update_period_hint_label()
	_load_current_category(false)
	_update_personal_best_strip()


func _update_timeframe_styles() -> void:
	for i in range(_timeframe_buttons.size()):
		var btn := _timeframe_buttons[i]
		var is_active := (i == _active_timeframe_index)
		ThemeManager.apply_pill_tab_style(btn, is_active, ThemeManager.COLOR_ACCENT_EMERALD)


func _update_period_hint_label() -> void:
	if _period_hint_label == null:
		return
	var pkey := LeaderboardService.get_period_key(active_timeframe_id)
	match active_timeframe_id:
		"daily":
			_period_hint_label.text = "Daily Rankings • %s (UTC)" % pkey.trim_prefix("daily_")
		"weekly":
			_period_hint_label.text = "Weekly Rankings • %s (UTC)" % pkey.trim_prefix("weekly_")
		"monthly":
			_period_hint_label.text = "Monthly Rankings • %s (UTC)" % pkey.trim_prefix("monthly_")
		_:
			_period_hint_label.text = "All-Time Global Rankings"


func _render_category_tabs() -> void:
	if _tabs_container == null:
		return

	for child in _tabs_container.get_children():
		_tabs_container.remove_child(child)
		child.queue_free()

	_tab_buttons.clear()
	var cats := LeaderboardService.get_categories()

	for i in range(cats.size()):
		var cat_def: Dictionary = cats[i]
		var cat_id: String = cat_def.get("id", "")
		var btn := Button.new()
		btn.name = "Tab_%s" % cat_id
		btn.text = cat_def.get("title", cat_id)
		btn.focus_mode = Control.FOCUS_ALL
		btn.custom_minimum_size = Vector2(140, 42)

		var idx := i
		btn.pressed.connect(func():
			_select_category_index(idx)
		)

		_tabs_container.add_child(btn)
		_tab_buttons.append(btn)

	_update_tab_styles()
	_update_controller_focus_navigation()


func _select_category_index(index: int) -> void:
	if index < 0 or index >= _tab_buttons.size():
		return
	_active_tab_index = index
	var cats := LeaderboardService.get_categories()
	if index < cats.size():
		active_category_id = cats[index].get("id", "")
	_update_tab_styles()
	_load_current_category(false)
	_update_personal_best_strip()


func _update_tab_styles() -> void:
	for i in range(_tab_buttons.size()):
		var btn := _tab_buttons[i]
		var is_active := (i == _active_tab_index)
		ThemeManager.apply_pill_tab_style(btn, is_active, ThemeManager.COLOR_ACCENT_CYAN)


func _load_current_category(force_refresh: bool = false) -> void:
	if leaderboard_service == null:
		return

	if _loading_indicator != null:
		_loading_indicator.visible = true
	if _empty_label != null:
		_empty_label.visible = false

	var result: Dictionary = await leaderboard_service.fetch_category(active_category_id, force_refresh, active_timeframe_id)

	if _loading_indicator != null:
		_loading_indicator.visible = false

	var is_ok: bool = result.get("ok", false)
	var entries: Array = result.get("entries", [])
	var from_cache: bool = result.get("from_cache", false)
	var updated_at: int = int(result.get("updated_at", 0))
	_last_updated_time = updated_at

	_current_entries = entries

	if _offline_banner != null:
		var has_err := not str(result.get("error", "")).is_empty()
		_offline_banner.visible = from_cache and has_err

	_update_status_time_label(updated_at, from_cache)
	_render_leaderboard_rows(entries, from_cache)
	_update_controller_focus_navigation()


func _update_status_time_label(updated_at: int, from_cache: bool) -> void:
	if _status_label == null:
		return
	if updated_at <= 0:
		_status_label.text = ""
		return

	var now := int(Time.get_unix_time_from_system())
	var diff_sec: int = int(max(0, now - updated_at))
	var diff_min := int(diff_sec / 60)

	var text := ""
	if diff_min <= 0:
		text = "Updated just now"
	elif diff_min == 1:
		text = "Updated 1 min ago"
	else:
		text = "Updated %d min ago" % diff_min

	if from_cache:
		text += " (Cached)"
	_status_label.text = text


func _set_status_text(txt: String) -> void:
	if _status_label != null:
		_status_label.text = txt


func _render_leaderboard_rows(entries: Array, _from_cache: bool) -> void:
	if _rows_container == null:
		return

	for child in _rows_container.get_children():
		_rows_container.remove_child(child)
		child.queue_free()

	_row_buttons.clear()

	if entries.is_empty():
		if _empty_label != null:
			_empty_label.visible = true
			var tf_def := LeaderboardService.get_timeframe_def(active_timeframe_id)
			var tf_label: String = tf_def.get("short_label", "All Time")
			if active_timeframe_id == "all_time":
				_empty_label.text = "No scores posted yet in this category."
			else:
				_empty_label.text = "No scores posted yet for %s in this category." % tf_label
		return

	if _empty_label != null:
		_empty_label.visible = false

	var cat_def := LeaderboardService.get_category_def(active_category_id)
	var current_uid := ""
	var auth := _get_cloud_auth()
	if auth != null and auth.has_method("get_uid"):
		current_uid = auth.get_uid()

	# Championship Top-3 Podium Hero Strip
	var podium_count := mini(3, entries.size())
	if podium_count > 0:
		var podium_pad := MarginContainer.new()
		podium_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		podium_pad.add_theme_constant_override("margin_left", 8)
		podium_pad.add_theme_constant_override("margin_right", 8)
		podium_pad.add_theme_constant_override("margin_top", 6)
		podium_pad.add_theme_constant_override("margin_bottom", 4)
		_rows_container.add_child(podium_pad)

		var podium_hbox := HBoxContainer.new()
		podium_hbox.name = "PodiumHeroStrip"
		podium_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		podium_hbox.add_theme_constant_override("separation", 14)
		podium_pad.add_child(podium_hbox)

		for rank_idx in range(podium_count):
			var entry: Dictionary = entries[rank_idx]
			var rank_num := rank_idx + 1
			var entry_uid: String = entry.get("uid", "")
			var is_you := (not current_uid.is_empty() and entry_uid == current_uid)
			var podium_btn := _create_podium_card(rank_num, entry, cat_def, is_you)
			podium_hbox.add_child(podium_btn)
			_row_buttons.append(podium_btn)

	# Remaining Ranks Zebra Table (#4+)
	if entries.size() > 3:
		var table_hdr := PanelContainer.new()
		ThemeManager.apply_table_header_style(table_hdr)
		var th_hbox := HBoxContainer.new()
		th_hbox.add_theme_constant_override("separation", 14)
		table_hdr.add_child(th_hbox)
		var h_rank := Label.new()
		h_rank.text = "RANK"
		h_rank.custom_minimum_size = Vector2(72, 0)
		ThemeManager.apply_ui_font(h_rank, 11, "bold")
		h_rank.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
		th_hbox.add_child(h_rank)
		var h_name := Label.new()
		h_name.text = "GOLFER"
		h_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_ui_font(h_name, 11, "bold")
		h_name.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
		th_hbox.add_child(h_name)
		var h_val := Label.new()
		h_val.text = str(cat_def.get("title", "SCORE")).to_upper()
		ThemeManager.apply_ui_font(h_val, 11, "bold")
		h_val.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
		th_hbox.add_child(h_val)
		_rows_container.add_child(table_hdr)

	for rank_idx in range(3, entries.size()):
		var entry: Dictionary = entries[rank_idx]
		var rank_num := rank_idx + 1
		var entry_uid: String = entry.get("uid", "")
		var is_you := (not current_uid.is_empty() and entry_uid == current_uid)

		var row_btn := _create_row_button(rank_num, entry, cat_def, is_you)
		_rows_container.add_child(row_btn)
		_row_buttons.append(row_btn)


func _create_podium_card(rank: int, entry: Dictionary, cat_def: Dictionary, is_you: bool) -> Button:
	var btn := Button.new()
	btn.name = "Row_%d" % rank
	btn.custom_minimum_size = Vector2(0, 142 if rank == 1 else 130)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_SHRINK_END
	btn.focus_mode = Control.FOCUS_ALL

	var rim_color := ThemeManager.COLOR_ACCENT_GOLD_BRIGHT
	var icon_id := "crown"
	if rank == 2:
		rim_color = Color("#94A3B8")
		icon_id = "medal_star"
	elif rank == 3:
		rim_color = Color("#CD7F32")
		icon_id = "medal_star"

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.14, 0.18, 0.96) if is_you else Color(0.065, 0.105, 0.165, 0.94)
	style.border_color = ThemeManager.COLOR_ACCENT_EMERALD if is_you else rim_color
	style.set_border_width_all(2)
	style.border_width_top = 4
	style.set_corner_radius_all(12)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 10

	var hover_style := style.duplicate() as StyleBoxFlat
	hover_style.bg_color = style.bg_color.lightened(0.08)

	var focus_style := style.duplicate() as StyleBoxFlat
	focus_style.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus_style.set_border_width_all(2)

	btn.add_theme_stylebox_override("normal", style)
	btn.add_theme_stylebox_override("hover", hover_style)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_stylebox_override("focus", focus_style)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 18
	vbox.offset_right = -18
	vbox.offset_top = 14
	vbox.offset_bottom = -14
	vbox.add_theme_constant_override("separation", 8)
	btn.add_child(vbox)

	# Top row: Rank + Crown/Medal SVG + Badges
	var top_hbox := HBoxContainer.new()
	top_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hbox.add_theme_constant_override("separation", 8)
	vbox.add_child(top_hbox)

	top_hbox.add_child(_UIIcons.create_icon_rect(icon_id, 22 if rank == 1 else 18, rim_color))

	var rank_lbl := Label.new()
	rank_lbl.text = "#%d" % rank
	ThemeManager.apply_display_font(rank_lbl, 22 if rank == 1 else 19, "extrabold")
	rank_lbl.add_theme_color_override("font_color", rim_color)
	rank_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hbox.add_child(rank_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hbox.add_child(sp)

	if is_you:
		top_hbox.add_child(_create_badge("YOU", Color(0.06, 0.35, 0.24, 0.94), ThemeManager.COLOR_ACCENT_EMERALD))

	var skill_level: String = entry.get("skill_level", "")
	if not skill_level.is_empty():
		var skill_title := _format_skill_badge(skill_level)
		if not skill_title.is_empty():
			top_hbox.add_child(_create_badge(skill_title, Color(0.09, 0.13, 0.19, 0.9), ThemeManager.COLOR_BORDER_STRONG))

	# Middle row: Golfer name
	var name_lbl := Label.new()
	name_lbl.text = str(entry.get("display_name", "Golfer"))
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_display_font(name_lbl, 24 if rank == 1 else 21, "bold")
	name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(name_lbl)

	# Bottom row: Huge Telemetry Value
	var val_lbl := Label.new()
	val_lbl.text = LeaderboardService.format_metric_value(cat_def, entry)
	ThemeManager.apply_mono_font(val_lbl, 28 if rank == 1 else 24, "bold")
	val_lbl.add_theme_color_override("font_color", rim_color if not is_you else ThemeManager.COLOR_TEXT_SUCCESS)
	val_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(val_lbl)

	_UIMotion.bind_card_hover(btn, 1.018)
	return btn


func _create_row_button(rank: int, entry: Dictionary, cat_def: Dictionary, is_you: bool) -> Button:
	var btn := Button.new()
	btn.name = "Row_%d" % rank
	btn.custom_minimum_size = Vector2(0, 54)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_ALL

	# Crisp Zebra-striped Broadcast Styling
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(8)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0

	if is_you:
		style.bg_color = Color(0.06, 0.22, 0.18, 0.92)
		style.border_color = ThemeManager.COLOR_ACCENT_EMERALD
		style.set_border_width_all(2)
		style.border_width_left = 4
	else:
		style.bg_color = Color(0.055, 0.086, 0.133, 0.88) if (rank % 2 == 1) else Color(0.075, 0.115, 0.175, 0.88)
		style.border_color = ThemeManager.COLOR_BORDER_SUBTLE
		style.set_border_width_all(1)

	var hover_style := style.duplicate() as StyleBoxFlat
	hover_style.bg_color = Color(0.10, 0.16, 0.24, 0.96)
	hover_style.border_color = ThemeManager.COLOR_ACCENT_CYAN

	var focus_style := style.duplicate() as StyleBoxFlat
	focus_style.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus_style.set_border_width_all(2)

	btn.add_theme_stylebox_override("normal", style)
	btn.add_theme_stylebox_override("hover", hover_style)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_stylebox_override("focus", focus_style)

	# Content layout inside row button
	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.offset_left = 16
	hbox.offset_right = -16
	hbox.offset_top = 8
	hbox.offset_bottom = -8
	hbox.add_theme_constant_override("separation", 14)
	btn.add_child(hbox)

	# 1. Rank Label
	var rank_lbl := Label.new()
	rank_lbl.custom_minimum_size = Vector2(72, 0)
	rank_lbl.text = "#%d" % rank
	ThemeManager.apply_mono_font(rank_lbl, 16, "bold")
	rank_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	hbox.add_child(rank_lbl)

	# 2. Player Display Name + Badges
	var player_box := HBoxContainer.new()
	player_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	player_box.add_theme_constant_override("separation", 10)
	hbox.add_child(player_box)

	var name_lbl := Label.new()
	name_lbl.text = str(entry.get("display_name", "Golfer"))
	ThemeManager.apply_ui_font(name_lbl, 16, "semibold")
	name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	player_box.add_child(name_lbl)

	if is_you:
		var you_badge := _create_badge("YOU", Color(0.06, 0.35, 0.24, 0.94), ThemeManager.COLOR_ACCENT_EMERALD)
		player_box.add_child(you_badge)

	var skill_level: String = entry.get("skill_level", "")
	if not skill_level.is_empty():
		var skill_title := _format_skill_badge(skill_level)
		if not skill_title.is_empty():
			var skill_badge := _create_badge(skill_title, Color(0.09, 0.13, 0.19, 0.88), ThemeManager.COLOR_BORDER_STRONG)
			player_box.add_child(skill_badge)

	# 3. Stat Value (Mono right-aligned)
	var val_lbl := Label.new()
	val_lbl.text = LeaderboardService.format_metric_value(cat_def, entry)
	ThemeManager.apply_mono_font(val_lbl, 17, "bold")
	val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS if is_you else ThemeManager.COLOR_TEXT_PRIMARY)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hbox.add_child(val_lbl)

	return btn


func _create_badge(txt: String, bg_col: Color, border_col: Color) -> PanelContainer:
	var badge := PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = bg_col
	style.border_color = border_col
	style.set_border_width_all(1)
	style.set_corner_radius_all(999)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	badge.add_theme_stylebox_override("panel", style)

	var lbl := Label.new()
	lbl.text = txt
	ThemeManager.apply_ui_font(lbl, 11, "bold")
	lbl.add_theme_color_override("font_color", border_col)
	badge.add_child(lbl)
	return badge


func _format_skill_badge(skill: String) -> String:
	match skill.to_lower():
		"scratch_or_better", "scratch":
			return "Scratch"
		"low_handicap", "low":
			return "Low HCP"
		"mid_handicap", "mid":
			return "Mid HCP"
		"high_handicap", "high":
			return "High HCP"
		"beginner":
			return "Beginner"
		_:
			return ""


func _update_personal_best_strip() -> void:
	if _pb_strip == null:
		return

	var primary_player := _get_local_primary_player()
	var player_name: String = primary_player.get("name", "Local Golfer")
	if _pb_player_label != null:
		match active_timeframe_id:
			"daily":
				_pb_player_label.text = "YOUR DAILY BEST (%s):" % player_name
			"weekly":
				_pb_player_label.text = "YOUR WEEKLY BEST (%s):" % player_name
			"monthly":
				_pb_player_label.text = "YOUR MONTHLY BEST (%s):" % player_name
			_:
				_pb_player_label.text = "YOUR RECORD (%s):" % player_name

	var stat_str := _get_local_player_stat(primary_player, active_category_id, active_timeframe_id)
	if _pb_stat_label != null:
		_pb_stat_label.text = stat_str

	if _pb_sync_label != null:
		var auth := _get_cloud_auth()
		var signed_in: bool = (auth != null and auth.has_method("is_signed_in") and auth.is_signed_in())
		if signed_in:
			_pb_sync_label.text = "Synced to Leaderboard"
			_pb_sync_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
		else:
			_pb_sync_label.text = "Sign in on the Players page or tap Account above to post your stats to global leaderboards"
			_pb_sync_label.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_GOLD_BRIGHT)


func _get_local_primary_player() -> Dictionary:
	if has_node("/root/MultiplayerManager"):
		var mp = get_node("/root/MultiplayerManager")
		if mp.has_method("get_registered_players"):
			var players = mp.get_registered_players()
			for p in players:
				if p.get("link_role", "") == "primary" or p.get("is_primary", false):
					return p
			if players.size() > 0:
				return players[0]
	return {}


func _get_local_player_stat(player: Dictionary, category_id: String, timeframe_id: String = "all_time") -> String:
	var cat_def := LeaderboardService.get_category_def(category_id)
	if cat_def.is_empty():
		return "--"

	var player_name: String = player.get("name", "")

	if timeframe_id != "all_time":
		var clubs: Dictionary = {}
		var records: Dictionary = {}
		var achievements: Dictionary = {}
		if has_node("/root/MultiplayerManager"):
			var mp = get_node("/root/MultiplayerManager")
			if mp.has_method("load_global_club_stats"):
				var all_stats = mp.load_global_club_stats()
				if all_stats is Dictionary:
					var p_stats = all_stats.get(player_name, {})
					if p_stats is Dictionary:
						records = p_stats.get("_records", {}) if p_stats.get("_records") is Dictionary else {}
						clubs = p_stats
		if has_node("/root/AchievementManager"):
			var ach_mgr = get_node("/root/AchievementManager")
			if ach_mgr.has_method("get_unlocked_achievements"):
				var unl = ach_mgr.get_unlocked_achievements(player_name)
				if unl is Dictionary:
					achievements = {"unlocked": unl}

		var recent_matches: Array = []
		if has_node("/root/CloudSync"):
			var cs = get_node("/root/CloudSync")
			if cs.has_method("_collect_recent_matches_for_player"):
				var period_start := LeaderboardService.get_period_start_unix(timeframe_id)
				var uid := str(player.get("cloud_uid", ""))
				recent_matches = cs._collect_recent_matches_for_player(player_name, uid, period_start)

		var pstats := LeaderboardService.compute_period_stats(timeframe_id, recent_matches, clubs, records, achievements)
		var field_name: String = cat_def.get("field", "")
		var val = pstats.get(field_name, null)
		var unit: String = cat_def.get("unit", "")
		if val == null:
			return "--"
		if unit in ["yds", "ft", "count", "games", "wins"] and float(val) <= 0.0:
			return "--"
		return LeaderboardService.format_metric_value(cat_def, pstats)

	var stat_val: Variant = null

	if category_id == "longest_drive" and has_node("/root/MultiplayerManager"):
		var mp = get_node("/root/MultiplayerManager")
		if mp.has_method("get_player_longest_drive"):
			stat_val = mp.get_player_longest_drive(player_name)
	elif category_id == "longest_putt" and has_node("/root/MultiplayerManager"):
		var mp = get_node("/root/MultiplayerManager")
		if mp.has_method("get_player_longest_putt"):
			stat_val = mp.get_player_longest_putt(player_name)
	elif category_id == "most_achievements":
		if has_node("/root/AchievementManager"):
			var ach_mgr = get_node("/root/AchievementManager")
			if ach_mgr.has_method("get_unlocked_achievements"):
				var unl = ach_mgr.get_unlocked_achievements(player_name)
				if unl is Dictionary and unl.size() > 0:
					stat_val = unl.size()

	if stat_val == null or float(stat_val) <= 0.0:
		var lifetime = player.get("lifetime", {})
		if lifetime.is_empty():
			lifetime = player.get("cloud_lifetime_cache", {})
		stat_val = lifetime.get(cat_def.get("field", ""), null)

	if stat_val != null:
		var dummy_doc := {cat_def.get("field", ""): stat_val}
		if cat_def.has("secondary_field"):
			var lt_dict = player.get("lifetime", player.get("cloud_lifetime_cache", {}))
			dummy_doc[cat_def["secondary_field"]] = lt_dict.get(cat_def["secondary_field"], 0)
		return LeaderboardService.format_metric_value(cat_def, dummy_doc)

	return "--"


func _update_controller_focus_navigation() -> void:
	if _back_button == null:
		return

	# Helper to link
	var set_btn_neighbors = func(btn: Control, left: Control, right: Control, top: Control, bottom: Control):
		if btn == null:
			return
		if left != null:
			btn.focus_neighbor_left = left.get_path()
		if right != null:
			btn.focus_neighbor_right = right.get_path()
		if top != null:
			btn.focus_neighbor_top = top.get_path()
		if bottom != null:
			btn.focus_neighbor_bottom = bottom.get_path()

	var first_tf: Control = _timeframe_buttons[0] if _timeframe_buttons.size() > 0 else null
	var active_tf: Control = _timeframe_buttons[_active_timeframe_index] if (_active_timeframe_index < _timeframe_buttons.size()) else first_tf
	var first_tab: Control = _tab_buttons[0] if _tab_buttons.size() > 0 else null
	var active_tab: Control = _tab_buttons[_active_tab_index] if (_active_tab_index < _tab_buttons.size()) else first_tab

	# Header bar connections
	var below_header: Control = active_tf if active_tf != null else active_tab
	set_btn_neighbors.call(_back_button, _account_button, _refresh_button, active_tab, below_header)
	set_btn_neighbors.call(_refresh_button, _back_button, _account_button, active_tab, below_header)
	set_btn_neighbors.call(_account_button, _refresh_button, _back_button, active_tab, below_header)

	# Timeframe Tabs
	for t_idx in range(_timeframe_buttons.size()):
		var tf_btn := _timeframe_buttons[t_idx]
		var left_n := _timeframe_buttons[(t_idx - 1 + _timeframe_buttons.size()) % _timeframe_buttons.size()]
		var right_n := _timeframe_buttons[(t_idx + 1) % _timeframe_buttons.size()]
		var top_n := _back_button if (t_idx < 2) else (_refresh_button if t_idx == 2 else _account_button)
		var bottom_n := active_tab if active_tab != null else _account_button
		set_btn_neighbors.call(tf_btn, left_n, right_n, top_n, bottom_n)

	# Category Tabs
	var first_row: Control = _row_buttons[0] if _row_buttons.size() > 0 else null

	for i in range(_tab_buttons.size()):
		var tab := _tab_buttons[i]
		var left_neighbor := _tab_buttons[(i - 1 + _tab_buttons.size()) % _tab_buttons.size()]
		var right_neighbor := _tab_buttons[(i + 1) % _tab_buttons.size()]
		var top_neighbor: Control = active_tf if active_tf != null else (_back_button if (i < 3) else (_refresh_button if (i < 5) else _account_button))
		var bottom_neighbor := first_row if (first_row != null) else _account_button

		set_btn_neighbors.call(tab, left_neighbor, right_neighbor, top_neighbor, bottom_neighbor)

	# Leaderboard Rows
	for j in range(_row_buttons.size()):
		var row := _row_buttons[j]
		var top_neighbor := active_tab if (j == 0) else _row_buttons[j - 1]
		var bottom_neighbor := active_tab if (j == _row_buttons.size() - 1) else _row_buttons[j + 1]
		var left_neighbor := _tab_buttons[max(0, _active_tab_index - 1)] if _tab_buttons.size() > 0 else null
		var right_neighbor := _tab_buttons[min(_tab_buttons.size() - 1, _active_tab_index + 1)] if _tab_buttons.size() > 0 else null

		set_btn_neighbors.call(row, left_neighbor, right_neighbor, top_neighbor, bottom_neighbor)


func _grab_initial_focus() -> void:
	if not is_visible_in_tree():
		return
	if has_node("/root/UIFocusGuard"):
		var ufg = get_node("/root/UIFocusGuard")
		if ufg.is_modal_active():
			return
	if _tab_buttons.size() > _active_tab_index and is_instance_valid(_tab_buttons[_active_tab_index]):
		_tab_buttons[_active_tab_index].grab_focus()
	elif _back_button != null and is_instance_valid(_back_button):
		_back_button.grab_focus()


func _get_cloud_auth() -> Node:
	var loop = Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("CloudAuth")
	return null
