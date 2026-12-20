extends Control

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")
const _UIToast = preload("res://UI/Components/ui_toast.gd")
const _CareerConstants = preload("res://Utils/Career/career_constants.gd")

@onready var _backdrop_scrim: TextureRect = $BackdropScrim
@onready var _background_tex: TextureRect = $Background
@onready var _top_strip: PanelContainer = $VerticalLayout/TopStrip
@onready var _brand_icon_badge: PanelContainer = $VerticalLayout/TopStrip/HBoxContainer/BrandCluster/BrandIconBadge
@onready var _brand_title: Label = $VerticalLayout/TopStrip/HBoxContainer/BrandCluster/TitleLabel
@onready var _version_pill: PanelContainer = $VerticalLayout/TopStrip/HBoxContainer/BrandCluster/VersionPill
@onready var _version_pill_label: Label = $VerticalLayout/TopStrip/HBoxContainer/BrandCluster/VersionPill/VersionPillLabel
@onready var _lm_pill_button: Button = $VerticalLayout/TopStrip/HBoxContainer/LaunchMonitorPillButton
@onready var _battery_alert_button: Button = $VerticalLayout/TopStrip/HBoxContainer/BatteryAlertButton
@onready var _settings_button: Button = $VerticalLayout/TopStrip/HBoxContainer/SettingsButton
@onready var _credits_button: Button = $VerticalLayout/TopStrip/HBoxContainer/CreditsButton
@onready var _exit_button: Button = $VerticalLayout/TopStrip/HBoxContainer/ExitButton
@onready var _account_button: Button = $VerticalLayout/TopStrip/HBoxContainer/AccountButton
@onready var _hero_spotlight: PanelContainer = $VerticalLayout/HeroSpotlight
@onready var _tiles_row: GridContainer = $VerticalLayout/TilesRow
@onready var _courses_button: Button = $VerticalLayout/TilesRow/CoursesTile/CoursesTextBackdrop/CoursesButton
@onready var _career_button: Button = $VerticalLayout/TilesRow/CareerTile/CareerTextBackdrop/CareerButton
@onready var _multiplayer_button: Button = $VerticalLayout/TilesRow/MultiplayerTile/MultiplayerTextBackdrop/MultiplayerButton
@onready var _range_button: Button = $VerticalLayout/TilesRow/RangeTile/RangeTextBackdrop/RangeButton
@onready var _practice_button: Button = $VerticalLayout/TilesRow/PracticeTile/PracticeTextBackdrop/PracticeButton
@onready var _history_button: Button = $VerticalLayout/TilesRow/HistoryTile/HistoryTextBackdrop/HistoryButton
@onready var _leaderboards_button: Button = $VerticalLayout/TilesRow/LeaderboardsTile/LeaderboardsTextBackdrop/LeaderboardsButton
@onready var _players_button: Button = $VerticalLayout/TilesRow/PlayersTile/PlayersTextBackdrop/PlayersButton
@onready var _minigames_button: Button = $VerticalLayout/TilesRow/MiniGamesTile/MiniGamesTextBackdrop/MiniGamesButton
@onready var _bottom_bar: MarginContainer = $VerticalLayout/BottomBarContainer
@onready var _nav_hint_label: Label = $VerticalLayout/BottomBarContainer/HBoxContainer/NavHintLabel
@onready var _discord_button: Button = $VerticalLayout/BottomBarContainer/HBoxContainer/DiscordButton
@onready var _youtube_button: Button = $VerticalLayout/BottomBarContainer/HBoxContainer/YouTubeButton
@onready var _community_button: Button = $VerticalLayout/BottomBarContainer/HBoxContainer/CommunityButton
@onready var _version_label: Label = $VerticalLayout/BottomBarContainer/HBoxContainer/VersionLabel

var _version_fall_back: String = "dev"
var _version_setting_path: String = "application/config/version"
var _version_text: String

var _lm_status_pill: _UIStatusPill
var _battery_status_pill: _UIStatusPill
var _hero_primary_btn: Button = null
var _hero_secondary_btn: Button = null
var _hero_is_career: bool = false
var _rejoin_modal: Control = null
var _ftue_modal: Control = null
var _right_column_vbox: VBoxContainer = null
var _play_top_row: HBoxContainer = null
var _play_mid_row: HBoxContainer = null
var _clubhouse_row: HBoxContainer = null
var _clubhouse_section: VBoxContainer = null

static var _startup_lm_checked: bool = false

const _TILE_DEFS := {
	"CoursesTile": {
		"title": "COURSES",
		"subtitle": "18-hole rounds & on-course practice",
		"tag": "SOLO / PRACTICE",
		"icon": "flag_pin",
		"accent": Color("#10B981"),
	},
	"CareerTile": {
		"title": "CAREER",
		"subtitle": "Seasons, OWGR rankings & rivalries",
		"tag": "TOUR PRO",
		"icon": "trophy",
		"accent": Color("#F59E0B"),
	},
	"MultiplayerTile": {
		"title": "MULTIPLAYER",
		"subtitle": "Live match rooms & tournaments",
		"tag": "ONLINE",
		"icon": "globe",
		"accent": Color("#38BDF8"),
	},
	"PracticeTile": {
		"title": "PRACTICE",
		"subtitle": "Drop balls anywhere on any hole",
		"tag": "ON-COURSE",
		"icon": "target_reticle",
		"accent": Color("#38BDF8"),
	},
	"RangeTile": {
		"title": "RANGE",
		"subtitle": "Full launch monitor & shot dispersion",
		"tag": "TELEMETRY",
		"icon": "rangefinder",
		"accent": Color("#10B981"),
	},
	"MiniGamesTile": {
		"title": "MINI GAMES",
		"subtitle": "Closest to pin, target & putting",
		"tag": "ARCADE",
		"icon": "medal_star",
		"accent": Color("#38BDF8"),
	},
	"HistoryTile": {
		"title": "HISTORY",
		"subtitle": "Past scorecards & round logs",
		"tag": "ARCHIVE",
		"icon": "calendar",
		"accent": Color("#94A3B8"),
	},
	"LeaderboardsTile": {
		"title": "LEADERBOARDS",
		"subtitle": "Global & club scoring records",
		"tag": "RANKINGS",
		"icon": "leaderboard_podium",
		"accent": Color("#F59E0B"),
	},
	"PlayersTile": {
		"title": "PLAYERS",
		"subtitle": "Profiles, golf bags & analytics",
		"tag": "ROSTER",
		"icon": "users_group",
		"accent": Color("#94A3B8"),
	},
}


func _ready() -> void:
	SceneManager.current_scene = self
	_setup_backdrop()
	_setup_top_bar()
	_setup_bottom_bar()
	_connect_signals()
	_update_version_label()
	_enrich_tiles()
	_organize_right_hierarchy()
	_build_hero_spotlight()
	_update_account_button_status()
	_update_launch_monitor_pill()

	_update_responsive_layout()
	if not get_viewport().size_changed.is_connected(_update_responsive_layout):
		get_viewport().size_changed.connect(_update_responsive_layout)

	_setup_focus_navigation()
	if _right_column_vbox != null:
		_UIMotion.stagger_children(_right_column_vbox, 0.04, 4)
	else:
		_UIMotion.stagger_children(_tiles_row, 0.035, 9)
	_check_startup_launch_monitor()

	if has_node("/root/OnlineMatchController"):
		var omc = get_node("/root/OnlineMatchController")
		if not omc.rejoin_dialog_requested.is_connected(_show_rejoin_match_dialog):
			omc.rejoin_dialog_requested.connect(_show_rejoin_match_dialog)
		call_deferred("_check_startup_rejoin")

	call_deferred("_grab_initial_focus")


func _setup_backdrop() -> void:
	if _backdrop_scrim != null:
		_backdrop_scrim.texture = ThemeManager.create_vertical_scrim_texture(0.36, 0.56, 0.90)
	if _background_tex != null and not _UIMotion.reduced_motion:
		_background_tex.pivot_offset = _background_tex.size * 0.5
		_background_tex.resized.connect(func():
			if is_instance_valid(_background_tex):
				_background_tex.pivot_offset = _background_tex.size * 0.5
		)
		var tw := create_tween().set_loops()
		tw.set_trans(Tween.TRANS_SINE)
		tw.set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(_background_tex, "scale", Vector2(1.035, 1.035), 14.0)
		tw.tween_property(_background_tex, "scale", Vector2(1.0, 1.0), 14.0)


func _setup_top_bar() -> void:
	if _top_strip != null:
		var bar_style := StyleBoxFlat.new()
		bar_style.bg_color = Color(0.055, 0.088, 0.135, 0.90)
		bar_style.border_color = ThemeManager.COLOR_BORDER_SUBTLE
		bar_style.set_border_width_all(1)
		bar_style.set_corner_radius_all(14)
		bar_style.content_margin_left = 16
		bar_style.content_margin_right = 14
		bar_style.content_margin_top = 8
		bar_style.content_margin_bottom = 8
		bar_style.shadow_color = Color(0, 0, 0, 0.40)
		bar_style.shadow_size = 12
		_top_strip.add_theme_stylebox_override("panel", bar_style)

	if _brand_icon_badge != null:
		var badge_style := StyleBoxFlat.new()
		badge_style.bg_color = Color(0.063, 0.725, 0.506, 0.16)
		badge_style.border_color = Color(0.063, 0.725, 0.506, 0.55)
		badge_style.set_border_width_all(1)
		badge_style.set_corner_radius_all(10)
		badge_style.content_margin_left = 7
		badge_style.content_margin_right = 7
		badge_style.content_margin_top = 7
		badge_style.content_margin_bottom = 7
		_brand_icon_badge.add_theme_stylebox_override("panel", badge_style)
		for c in _brand_icon_badge.get_children():
			c.queue_free()
		_brand_icon_badge.add_child(_UIIcons.create_icon_rect("flag_pin", 22, ThemeManager.COLOR_ACCENT_EMERALD))

	if _brand_title != null:
		ThemeManager.apply_display_font(_brand_title, 25, "extrabold")
		_brand_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)

	if _version_pill != null:
		ThemeManager.apply_glass_pill_style(_version_pill, ThemeManager.COLOR_BORDER_SUBTLE, 999)
	if _version_pill_label != null:
		ThemeManager.apply_mono_font(_version_pill_label, 12, "medium")
		_version_pill_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)

	# Launch Monitor clickable status pill
	if _lm_pill_button != null:
		_style_pill_wrapper_button(_lm_pill_button)
		for c in _lm_pill_button.get_children():
			c.queue_free()
		_lm_status_pill = _UIStatusPill.new()
		_lm_status_pill.name = "LMStatusPill"
		_lm_pill_button.add_child(_lm_status_pill)
		_lm_status_pill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_lm_pill_button.custom_minimum_size = Vector2(228, 44)

	# Battery warning alert pill (auto-shown when <= 25%)
	if _battery_alert_button != null:
		_style_pill_wrapper_button(_battery_alert_button)
		for c in _battery_alert_button.get_children():
			c.queue_free()
		_battery_status_pill = _UIStatusPill.new()
		_battery_status_pill.name = "BatteryStatusPill"
		_battery_alert_button.add_child(_battery_status_pill)
		_battery_status_pill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_battery_alert_button.custom_minimum_size = Vector2(88, 44)

	# Account / Golfer pill
	if _account_button != null:
		ThemeManager.apply_nav_button_style(_account_button, 999)
		_account_button.custom_minimum_size = Vector2(144, 44)
		ThemeManager.apply_ui_font(_account_button, 13, "semibold")

	# 44x44 Icon Action Cluster
	if _settings_button != null:
		ThemeManager.apply_icon_button_style(_settings_button, 10, 10)
		_UIIcons.apply_button_icon(_settings_button, "settings", 20, ThemeManager.COLOR_TEXT_PRIMARY)
	if _credits_button != null:
		ThemeManager.apply_icon_button_style(_credits_button, 10, 10)
		_UIIcons.apply_button_icon(_credits_button, "info", 20, ThemeManager.COLOR_TEXT_PRIMARY)
	if _exit_button != null:
		ThemeManager.apply_icon_button_style(_exit_button, 10, 10)
		var exit_tex: Texture2D = load("res://UI/MainMenu/images/exit_door.svg")
		if exit_tex != null:
			_exit_button.icon = exit_tex
			_exit_button.expand_icon = true
			_exit_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_exit_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
			_exit_button.add_theme_constant_override("icon_max_width", 20)
			_exit_button.add_theme_color_override("icon_normal_color", ThemeManager.COLOR_TEXT_SECONDARY)
			_exit_button.add_theme_color_override("icon_hover_color", ThemeManager.COLOR_ACCENT_CRIMSON)
			_exit_button.add_theme_color_override("icon_focus_color", ThemeManager.COLOR_ACCENT_CRIMSON)
		else:
			_UIIcons.apply_button_icon(_exit_button, "close", 20, ThemeManager.COLOR_TEXT_SECONDARY)


func _style_pill_wrapper_button(btn: Button) -> void:
	var empty := StyleBoxEmpty.new()
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 1, 1, 0.06)
	hover.set_corner_radius_all(999)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(1, 1, 1, 0.04)
	focus.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(999)
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", focus)
	_UIMotion.bind_card_hover(btn, 1.03)


func _setup_bottom_bar() -> void:
	if _nav_hint_label != null:
		ThemeManager.apply_ui_font(_nav_hint_label, 13, "medium")
		_nav_hint_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	for btn in [_discord_button, _youtube_button, _community_button]:
		if btn != null:
			ThemeManager.apply_icon_button_style(btn, 10, 8)
			btn.custom_minimum_size = Vector2(40, 40)
	if _version_label != null:
		_version_label.visible = false


func _connect_signals() -> void:
	if _exit_button != null:
		_exit_button.pressed.connect(_on_exit_pressed)
	if _settings_button != null:
		_settings_button.pressed.connect(_on_settings_pressed)
	if _credits_button != null:
		_credits_button.pressed.connect(_on_credits_pressed)
	if _account_button != null:
		_account_button.pressed.connect(_on_account_pressed)
	if _lm_pill_button != null:
		_lm_pill_button.pressed.connect(_show_launch_monitor_connect_modal)
	if _battery_alert_button != null:
		_battery_alert_button.pressed.connect(_show_launch_monitor_connect_modal)
	if _discord_button != null:
		_discord_button.pressed.connect(_on_discord_pressed)
	if _youtube_button != null:
		_youtube_button.pressed.connect(_on_youtube_pressed)
	if _community_button != null:
		_community_button.pressed.connect(_on_community_pressed)

	_range_button.pressed.connect(_on_range_pressed)
	_courses_button.pressed.connect(_on_courses_pressed)
	if _career_button != null:
		_career_button.pressed.connect(_on_career_pressed)
	if _multiplayer_button != null:
		_multiplayer_button.pressed.connect(_on_multiplayer_pressed)
	_practice_button.pressed.connect(_on_practice_pressed)
	_history_button.pressed.connect(_on_history_pressed)
	if _leaderboards_button != null:
		_leaderboards_button.pressed.connect(_on_leaderboards_pressed)
	_players_button.pressed.connect(_on_players_pressed)
	_minigames_button.pressed.connect(_on_minigames_pressed)

	if has_node("/root/CloudAuth"):
		var ca = get_node("/root/CloudAuth")
		if ca.has_signal("auth_state_changed") and not ca.auth_state_changed.is_connected(_on_cloud_auth_state_changed):
			ca.auth_state_changed.connect(_on_cloud_auth_state_changed)

	if has_node("/root/LaunchMonitorManager"):
		var lm = get_node("/root/LaunchMonitorManager")
		if lm.has_signal("status_changed") and not lm.status_changed.is_connected(_on_lm_state_changed):
			lm.status_changed.connect(_on_lm_state_changed)
		if lm.has_signal("ready_changed") and not lm.ready_changed.is_connected(_on_lm_ready_changed):
			lm.ready_changed.connect(_on_lm_ready_changed)
		if lm.has_signal("battery_changed") and not lm.battery_changed.is_connected(_on_lm_battery_changed):
			lm.battery_changed.connect(_on_lm_battery_changed)

	if has_node("/root/CareerManager"):
		var cm = get_node("/root/CareerManager")
		if cm.has_signal("career_state_updated") and not cm.career_state_updated.is_connected(_on_career_state_updated):
			cm.career_state_updated.connect(_on_career_state_updated)


func _is_demo_mode_active() -> bool:
	if has_node("/root/GlobalSettings"):
		var gs = get_node("/root/GlobalSettings")
		if gs != null and gs.get("range_settings") != null and "demo_mode_enabled" in gs.range_settings:
			return bool(gs.range_settings.demo_mode_enabled.value)
	return false


func _on_lm_state_changed(_status: String) -> void:
	_update_launch_monitor_pill()
	if not _hero_is_career:
		_build_hero_spotlight()
		_setup_focus_navigation()


func _on_lm_ready_changed(_ready: bool) -> void:
	_update_launch_monitor_pill()
	if not _hero_is_career:
		_build_hero_spotlight()
		_setup_focus_navigation()


func _on_lm_battery_changed(_pct: int) -> void:
	_update_launch_monitor_pill()


func _on_career_state_updated(_cid: String, _mkey: String) -> void:
	_build_hero_spotlight()
	_setup_focus_navigation()


func _update_launch_monitor_pill() -> void:
	if _lm_status_pill == null or not is_instance_valid(_lm_status_pill):
		return
	var lm := get_node_or_null("/root/LaunchMonitorManager")
	if lm == null:
		_lm_status_pill.set_status("CONNECT LAUNCH MONITOR", ThemeManager.COLOR_TEXT_MUTED, true, "radar_wifi")
		if _lm_pill_button != null:
			_lm_pill_button.custom_minimum_size.x = maxf(228.0, _lm_status_pill.get_combined_minimum_size().x + 4.0)
		if _battery_alert_button != null:
			_battery_alert_button.visible = false
		return

	var status_str: String = str(lm.status)
	var is_conn: bool = (status_str == "Connected" or status_str == "Ready" or status_str.to_lower().contains("detecting") or status_str.begins_with("Monitoring") or bool(lm.is_ready))
	var dev_name: String = str(lm.settings.get("device_name", "")).strip_edges()
	var battery_pct: int = int(lm.battery_level) if "battery_level" in lm else -1

	if is_conn:
		var label_txt := dev_name if not dev_name.is_empty() else "LAUNCH MONITOR READY"
		if battery_pct >= 0:
			label_txt = "%s • %d%%" % [label_txt, battery_pct]
		_lm_status_pill.set_status(label_txt, ThemeManager.COLOR_ACCENT_EMERALD, true, "radar_wifi")
	elif status_str.contains("Scanning") or status_str.contains("Searching") or status_str.contains("Connecting"):
		_lm_status_pill.set_status("SEARCHING...", ThemeManager.COLOR_ACCENT_GOLD, true, "radar_wifi")
	elif _is_demo_mode_active():
		_lm_status_pill.set_status("DEMO MODE • CONNECT LM", ThemeManager.COLOR_ACCENT_CYAN, true, "radar_wifi")
	else:
		_lm_status_pill.set_status("CONNECT LAUNCH MONITOR", ThemeManager.COLOR_TEXT_SECONDARY, true, "radar_wifi")

	if _lm_pill_button != null:
		_lm_pill_button.custom_minimum_size.x = maxf(228.0, _lm_status_pill.get_combined_minimum_size().x + 4.0)

	if _battery_alert_button != null and _battery_status_pill != null:
		if battery_pct >= 0 and battery_pct <= 25:
			var bcol := ThemeManager.COLOR_ACCENT_CRIMSON if battery_pct <= 10 else ThemeManager.COLOR_ACCENT_GOLD
			_battery_status_pill.set_status("%d%%" % battery_pct, bcol, false, "battery_low", true)
			_battery_alert_button.custom_minimum_size.x = maxf(88.0, _battery_status_pill.get_combined_minimum_size().x + 4.0)
			_battery_alert_button.visible = true
		else:
			_battery_alert_button.visible = false


func _enrich_tiles() -> void:
	if _tiles_row == null:
		return
	for tile in _tiles_row.get_children():
		if not (tile is PanelContainer):
			continue
		var tname := String(tile.name)
		var def: Dictionary = _TILE_DEFS.get(tname, {})
		if def.is_empty():
			continue

		tile.clip_contents = true
		tile.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
		var accent: Color = def["accent"]
		var backdrop := tile.get_node_or_null(tname.replace("Tile", "TextBackdrop")) as ColorRect
		var label := backdrop.get_node_or_null(tname.replace("Tile", "Label")) as Label if backdrop != null else null
		var btn := backdrop.get_node_or_null(tname.replace("Tile", "Button")) as Button if backdrop != null else null

		# Ensure UH6 directional bottom gradient scrim sits between image and text backdrop
		if tile.get_node_or_null("ScrimOverlay") == null and backdrop != null:
			var scrim := TextureRect.new()
			scrim.name = "ScrimOverlay"
			scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
			scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			scrim.stretch_mode = TextureRect.STRETCH_SCALE
			scrim.texture = ThemeManager.create_vertical_scrim_texture(0.18, 0.50, 0.94)
			tile.add_child(scrim)
			tile.move_child(scrim, backdrop.get_index())

		if tile.get_node_or_null("TopAccentBar") == null:
			var top_accent := ColorRect.new()
			top_accent.name = "TopAccentBar"
			top_accent.color = accent
			top_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
			top_accent.custom_minimum_size = Vector2(0, 3)
			top_accent.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			tile.add_child(top_accent)

		if backdrop != null:
			backdrop.color = Color(0, 0, 0, 0)
			if backdrop.get_node_or_null("ChromeMargin") == null:
				var chrome := MarginContainer.new()
				chrome.name = "ChromeMargin"
				chrome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
				chrome.add_theme_constant_override("margin_left", 14)
				chrome.add_theme_constant_override("margin_right", 14)
				chrome.add_theme_constant_override("margin_top", 12)
				chrome.add_theme_constant_override("margin_bottom", 12)
				backdrop.add_child(chrome)
				backdrop.move_child(chrome, 0)

				var vbox := VBoxContainer.new()
				vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
				vbox.add_theme_constant_override("separation", 2)
				chrome.add_child(vbox)

				var top_row := HBoxContainer.new()
				top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
				vbox.add_child(top_row)

				var tag_panel := PanelContainer.new()
				tag_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tag_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
				var tag_style := StyleBoxFlat.new()
				tag_style.bg_color = Color(0.04, 0.07, 0.11, 0.82)
				tag_style.border_color = Color(accent.r, accent.g, accent.b, 0.45)
				tag_style.set_border_width_all(1)
				tag_style.set_corner_radius_all(6)
				tag_style.content_margin_left = 8
				tag_style.content_margin_right = 8
				tag_style.content_margin_top = 3
				tag_style.content_margin_bottom = 3
				tag_panel.add_theme_stylebox_override("panel", tag_style)
				top_row.add_child(tag_panel)

				var tag_lbl := Label.new()
				tag_lbl.text = str(def["tag"])
				tag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				ThemeManager.apply_ui_font(tag_lbl, 10, "bold")
				tag_lbl.add_theme_color_override("font_color", accent.lightened(0.25))
				tag_panel.add_child(tag_lbl)

				var row_spacer := Control.new()
				row_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
				top_row.add_child(row_spacer)

				var icon_circle := PanelContainer.new()
				icon_circle.custom_minimum_size = Vector2(34, 34)
				icon_circle.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var ic_style := StyleBoxFlat.new()
				ic_style.bg_color = Color(0.055, 0.095, 0.145, 0.85)
				ic_style.border_color = Color(1, 1, 1, 0.16)
				ic_style.set_border_width_all(1)
				ic_style.set_corner_radius_all(99)
				ic_style.content_margin_left = 7
				ic_style.content_margin_right = 7
				ic_style.content_margin_top = 7
				ic_style.content_margin_bottom = 7
				icon_circle.add_theme_stylebox_override("panel", ic_style)
				icon_circle.add_child(_UIIcons.create_icon_rect(str(def["icon"]), 18, accent))
				top_row.add_child(icon_circle)

				var mid_spacer := Control.new()
				mid_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
				mid_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
				vbox.add_child(mid_spacer)

				var sub_lbl := Label.new()
				sub_lbl.name = "TileSubtitle"
				sub_lbl.text = str(def["subtitle"])
				sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				ThemeManager.apply_ui_font(sub_lbl, 13, "regular")
				sub_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
				vbox.add_child(sub_lbl)

				# Add bottom spacer reserve so preserved <Name>Label sits neatly above TileSubtitle
				vbox.move_child(sub_lbl, vbox.get_child_count() - 1)
				sub_lbl.visible = true

		if label != null:
			label.text = str(def["title"])
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			label.offset_left = 14
			label.offset_right = -14
			label.offset_bottom = -30
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			ThemeManager.apply_display_font(label, 24, "bold")
			var title_col := ThemeManager.COLOR_ACCENT_GOLD_BRIGHT if tname == "CareerTile" else ThemeManager.COLOR_TEXT_PRIMARY
			label.add_theme_color_override("font_color", title_col)
			label.add_theme_constant_override("outline_size", 0)

		if btn != null:
			btn.focus_mode = Control.FOCUS_ALL
			_bind_tile_choreography(tile, btn, accent)


func _organize_right_hierarchy() -> void:
	if _tiles_row == null or _right_column_vbox != null:
		return
	var parent_node := _tiles_row.get_parent()
	if parent_node == null:
		return

	_right_column_vbox = VBoxContainer.new()
	_right_column_vbox.name = "RightHierarchyVBox"
	_right_column_vbox.add_theme_constant_override("separation", 14)
	parent_node.add_child(_right_column_vbox)

	# Row 1: 2 wide feature Play tiles (Courses & Range)
	_play_top_row = HBoxContainer.new()
	_play_top_row.name = "PlayTopRow"
	_play_top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_top_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_play_top_row.size_flags_stretch_ratio = 1.22
	_play_top_row.add_theme_constant_override("separation", 16)
	_right_column_vbox.add_child(_play_top_row)

	# Row 2: 3 secondary Play tiles (Mini Games, Career, Multiplayer)
	_play_mid_row = HBoxContainer.new()
	_play_mid_row.name = "PlayMidRow"
	_play_mid_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_mid_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_play_mid_row.size_flags_stretch_ratio = 1.0
	_play_mid_row.add_theme_constant_override("separation", 16)
	_right_column_vbox.add_child(_play_mid_row)

	# Row 3: Compact Clubhouse Utility Strip (Players, History, Leaderboards)
	_clubhouse_section = VBoxContainer.new()
	_clubhouse_section.name = "ClubhouseSection"
	_clubhouse_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clubhouse_section.size_flags_vertical = Control.SIZE_SHRINK_END
	_clubhouse_section.add_theme_constant_override("separation", 6)
	_right_column_vbox.add_child(_clubhouse_section)

	var club_hdr := Label.new()
	club_hdr.text = "CLUBHOUSE"
	ThemeManager.apply_ui_font(club_hdr, 11, "bold")
	club_hdr.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	_clubhouse_section.add_child(club_hdr)

	_clubhouse_row = HBoxContainer.new()
	_clubhouse_row.name = "ClubhouseRow"
	_clubhouse_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clubhouse_row.add_theme_constant_override("separation", 14)
	_clubhouse_section.add_child(_clubhouse_row)

	var move_tile := func(tile_name: String, target: Control) -> PanelContainer:
		var t := _tiles_row.get_node_or_null(tile_name) as PanelContainer
		if t != null:
			_tiles_row.remove_child(t)
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			t.size_flags_vertical = Control.SIZE_EXPAND_FILL
			target.add_child(t)
		return t

	move_tile.call("CoursesTile", _play_top_row)
	move_tile.call("RangeTile", _play_top_row)

	move_tile.call("MiniGamesTile", _play_mid_row)
	move_tile.call("CareerTile", _play_mid_row)
	move_tile.call("MultiplayerTile", _play_mid_row)

	var utility_meta := {
		"PlayersTile": {"title": "PLAYERS", "sub": "Profiles & bags", "icon": "users_group", "accent": ThemeManager.COLOR_ACCENT_CYAN},
		"HistoryTile": {"title": "HISTORY", "sub": "Past scorecards", "icon": "calendar", "accent": ThemeManager.COLOR_TEXT_SECONDARY},
		"LeaderboardsTile": {"title": "LEADERBOARDS", "sub": "Global records", "icon": "leaderboard_podium", "accent": ThemeManager.COLOR_ACCENT_GOLD},
	}
	for ut_name in ["PlayersTile", "HistoryTile", "LeaderboardsTile"]:
		var ut: PanelContainer = move_tile.call(ut_name, _clubhouse_row)
		if ut != null:
			_convert_tile_to_clubhouse_pill(ut, ut_name, utility_meta[ut_name])

	# Practice mode is now unified inside Courses; hide the redundant tile cleanly
	var practice_tile := _tiles_row.get_node_or_null("PracticeTile") as Control
	if practice_tile != null:
		practice_tile.visible = false
	_tiles_row.visible = false


func _convert_tile_to_clubhouse_pill(tile: PanelContainer, tname: String, meta: Dictionary) -> void:
	tile.custom_minimum_size = Vector2(140, 74)
	tile.size_flags_vertical = Control.SIZE_SHRINK_END
	var backdrop := tile.get_node_or_null(tname.replace("Tile", "TextBackdrop")) as ColorRect
	var label := backdrop.get_node_or_null(tname.replace("Tile", "Label")) as Label if backdrop != null else null
	var btn := backdrop.get_node_or_null(tname.replace("Tile", "Button")) as Button if backdrop != null else null

	# Hide heavy tall photo/scrim/chrome children so the card becomes a sleek horizontal utility pill
	for child in tile.get_children():
		if child != backdrop:
			if child is CanvasItem:
				child.visible = false
	if backdrop != null:
		var chrome := backdrop.get_node_or_null("ChromeMargin")
		if chrome != null:
			chrome.visible = false
	if label != null:
		label.visible = false

	if backdrop != null and backdrop.get_node_or_null("ClubhousePillContent") == null:
		var m := MarginContainer.new()
		m.name = "ClubhousePillContent"
		m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		m.add_theme_constant_override("margin_left", 14)
		m.add_theme_constant_override("margin_right", 14)
		m.add_theme_constant_override("margin_top", 10)
		m.add_theme_constant_override("margin_bottom", 10)
		backdrop.add_child(m)
		if btn != null:
			backdrop.move_child(m, btn.get_index())

		var hb := HBoxContainer.new()
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_theme_constant_override("separation", 12)
		m.add_child(hb)

		var icon_box := PanelContainer.new()
		icon_box.custom_minimum_size = Vector2(40, 40)
		icon_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ib_style := StyleBoxFlat.new()
		ib_style.bg_color = Color(0.055, 0.095, 0.145, 0.90)
		ib_style.border_color = Color(1, 1, 1, 0.14)
		ib_style.set_border_width_all(1)
		ib_style.set_corner_radius_all(99)
		ib_style.content_margin_left = 9
		ib_style.content_margin_right = 9
		ib_style.content_margin_top = 9
		ib_style.content_margin_bottom = 9
		icon_box.add_theme_stylebox_override("panel", ib_style)
		icon_box.add_child(_UIIcons.create_icon_rect(str(meta["icon"]), 18, meta["accent"]))
		hb.add_child(icon_box)

		var txt_vb := VBoxContainer.new()
		txt_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		txt_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt_vb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		txt_vb.add_theme_constant_override("separation", 2)
		hb.add_child(txt_vb)

		var t_lbl := Label.new()
		t_lbl.text = str(meta["title"])
		t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemeManager.apply_display_font(t_lbl, 17, "bold")
		t_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		txt_vb.add_child(t_lbl)

		var s_lbl := Label.new()
		s_lbl.text = str(meta["sub"])
		s_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		s_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemeManager.apply_ui_font(s_lbl, 12, "regular")
		s_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
		txt_vb.add_child(s_lbl)


func _bind_tile_choreography(tile: PanelContainer, btn: Button, accent: Color) -> void:
	_apply_tile_panel_state(tile, accent, "normal")

	var empty := StyleBoxEmpty.new()
	var focus_ring := StyleBoxFlat.new()
	focus_ring.bg_color = Color(0, 0, 0, 0)
	focus_ring.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus_ring.set_border_width_all(3)
	focus_ring.set_corner_radius_all(12)

	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", empty)
	btn.add_theme_stylebox_override("pressed", empty)
	btn.add_theme_stylebox_override("disabled", empty)
	btn.add_theme_stylebox_override("focus", focus_ring)

	if not tile.has_meta("_tile_hover_bound"):
		tile.set_meta("_tile_hover_bound", true)
		tile.resized.connect(func():
			if is_instance_valid(tile):
				tile.pivot_offset = tile.size * 0.5
		)
		tile.pivot_offset = tile.size * 0.5

		var animate_tile := func(target_scale: float, state_name: String, dur: float):
			if not is_instance_valid(tile) or not tile.is_inside_tree():
				return
			_apply_tile_panel_state(tile, accent, state_name)
			if tile.has_meta("_tile_tween"):
				var prev: Variant = tile.get_meta("_tile_tween")
				if prev is Tween and (prev as Tween).is_valid():
					(prev as Tween).kill()
			if _UIMotion.reduced_motion:
				tile.scale = Vector2.ONE
				return
			tile.pivot_offset = tile.size * 0.5
			var tw := tile.create_tween()
			tw.set_trans(Tween.TRANS_CUBIC)
			tw.set_ease(Tween.EASE_OUT)
			tw.tween_property(tile, "scale", Vector2(target_scale, target_scale), dur)
			tile.set_meta("_tile_tween", tw)

		btn.mouse_entered.connect(func(): animate_tile.call(1.025, "hover", 0.14))
		btn.mouse_exited.connect(func():
			var st := "focus" if btn.has_focus() else "normal"
			animate_tile.call(1.02 if st == "focus" else 1.0, st, 0.14)
		)
		btn.focus_entered.connect(func(): animate_tile.call(1.025, "focus", 0.14))
		btn.focus_exited.connect(func(): animate_tile.call(1.0, "normal", 0.14))
		btn.button_down.connect(func(): animate_tile.call(0.985, "hover", 0.07))
		btn.button_up.connect(func():
			var active := btn.has_focus() or btn.get_rect().has_point(btn.get_local_mouse_position())
			animate_tile.call(1.025 if active else 1.0, "hover" if active else "normal", 0.11)
		)


func _apply_tile_panel_state(tile: PanelContainer, accent: Color, state: String) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemeManager.COLOR_SURFACE_CARD_HOVER if state != "normal" else ThemeManager.COLOR_SURFACE_CARD
	sb.set_corner_radius_all(12)
	if state == "hover":
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.90)
		sb.set_border_width_all(2)
		sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.25)
		sb.shadow_size = 14
	elif state == "focus":
		sb.border_color = ThemeManager.COLOR_BORDER_FOCUS
		sb.set_border_width_all(2)
		sb.shadow_color = Color(0.22, 0.74, 0.97, 0.25)
		sb.shadow_size = 14
	else:
		sb.border_color = ThemeManager.COLOR_BORDER_SUBTLE
		sb.set_border_width_all(1)
		sb.shadow_color = Color(0, 0, 0, 0.36)
		sb.shadow_size = 8
	# Draw the border/glow as a top overlay so the tile image can't cover the rounded corners.
	var border_sb := StyleBoxFlat.new()
	border_sb.bg_color = Color(0, 0, 0, 0)
	border_sb.border_color = sb.border_color
	border_sb.border_width_left = sb.border_width_left
	border_sb.border_width_top = sb.border_width_top
	border_sb.border_width_right = sb.border_width_right
	border_sb.border_width_bottom = sb.border_width_bottom
	border_sb.set_corner_radius_all(12)
	border_sb.draw_center = false
	sb.set_border_width_all(0)
	sb.set_content_margin_all(0)
	var overlay := tile.get_node_or_null("BorderOverlay") as Panel
	if overlay == null:
		overlay = Panel.new()
		overlay.name = "BorderOverlay"
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(overlay)
	tile.move_child(overlay, tile.get_child_count() - 1)
	overlay.add_theme_stylebox_override("panel", border_sb)
	tile.add_theme_stylebox_override("panel", sb)


func _build_hero_spotlight() -> void:
	if _hero_spotlight == null:
		return
	for c in _hero_spotlight.get_children():
		_hero_spotlight.remove_child(c)
		c.queue_free()
	_hero_primary_btn = null
	_hero_secondary_btn = null

	var career_info := _query_active_career_summary()
	_hero_is_career = bool(career_info.get("has_active", false))
	var accent := ThemeManager.COLOR_ACCENT_GOLD if _hero_is_career else ThemeManager.COLOR_ACCENT_EMERALD

	ThemeManager.apply_broadcast_card_style(_hero_spotlight, accent, true, 16, 0)
	_hero_spotlight.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW

	# Full-color background photo + directional dark scrim inside hero
	var bg_photo := TextureRect.new()
	bg_photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_photo.clip_contents = true
	bg_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var photo_path := "res://assets/images/menu/airways_small.png" if _hero_is_career else "res://assets/images/menu/practice_color.png"
	if ResourceLoader.exists(photo_path):
		bg_photo.texture = load(photo_path)
	_hero_spotlight.add_child(bg_photo)

	var scrim := TextureRect.new()
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.texture = ThemeManager.create_vertical_scrim_texture(0.32, 0.68, 0.96)
	_hero_spotlight.add_child(scrim)

	var top_bar := ColorRect.new()
	top_bar.color = accent
	top_bar.custom_minimum_size = Vector2(0, 4)
	top_bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_spotlight.add_child(top_bar)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 20)
	_hero_spotlight.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	# Top pill
	var pill_row := HBoxContainer.new()
	pill_row.add_theme_constant_override("separation", 8)
	vbox.add_child(pill_row)

	var hero_pill := _UIStatusPill.new()
	if _hero_is_career:
		hero_pill.set_status("ACTIVE TOUR CAREER", ThemeManager.COLOR_ACCENT_GOLD, true, "trophy")
	else:
		hero_pill.set_status("READY TO PLAY", ThemeManager.COLOR_ACCENT_EMERALD, true, "flag_pin")
	pill_row.add_child(hero_pill)

	if _hero_is_career and not str(career_info.get("league_label", "")).is_empty():
		var league_pill := _UIStatusPill.new()
		league_pill.set_status(str(career_info["league_label"]).to_upper(), ThemeManager.COLOR_ACCENT_CYAN, false, "")
		pill_row.add_child(league_pill)

	var push_spacer := Control.new()
	push_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(push_spacer)

	var eyebrow := Label.new()
	eyebrow.text = str(career_info.get("eyebrow", "OPENFAIRWAY PRO SIMULATOR"))
	eyebrow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_ui_font(eyebrow, 12, "bold")
	eyebrow.add_theme_color_override("font_color", accent.lightened(0.2))
	eyebrow.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vbox.add_child(eyebrow)

	var headline := Label.new()
	headline.text = str(career_info.get("headline", "TEE IT UP TODAY"))
	headline.custom_minimum_size = Vector2(260, 0)
	headline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_display_font(headline, 30, "extrabold")
	headline.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	vbox.add_child(headline)

	var desc := Label.new()
	desc.text = str(career_info.get("subtitle", "Play real-world OSM courses, dial in on the range, or launch a PGA-style Career Tour."))
	desc.custom_minimum_size = Vector2(260, 0)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(desc, 13, "regular")
	desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	vbox.add_child(desc)

	# 3-Metric Telemetry Strip
	var metrics_row := HBoxContainer.new()
	metrics_row.add_theme_constant_override("separation", 10)
	vbox.add_child(metrics_row)

	var stats: Array = career_info.get("stats", [])
	for st in stats:
		var stat_card := PanelContainer.new()
		stat_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sc_style := StyleBoxFlat.new()
		sc_style.bg_color = Color(0.04, 0.068, 0.105, 0.85)
		sc_style.border_color = ThemeManager.COLOR_BORDER_SUBTLE
		sc_style.set_border_width_all(1)
		sc_style.set_corner_radius_all(10)
		sc_style.content_margin_left = 10
		sc_style.content_margin_right = 10
		sc_style.content_margin_top = 8
		sc_style.content_margin_bottom = 8
		stat_card.add_theme_stylebox_override("panel", sc_style)
		metrics_row.add_child(stat_card)

		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", 2)
		stat_card.add_child(sv)

		var k_lbl := Label.new()
		k_lbl.text = str(st.get("label", ""))
		ThemeManager.apply_ui_font(k_lbl, 12, "bold")
		k_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		sv.add_child(k_lbl)

		var v_lbl := Label.new()
		v_lbl.text = str(st.get("value", "--"))
		v_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemeManager.apply_mono_font(v_lbl, 15, "bold")
		v_lbl.add_theme_color_override("font_color", st.get("color", ThemeManager.COLOR_TEXT_PRIMARY))
		sv.add_child(v_lbl)

	# Primary & Secondary CTAs
	var cta_col := VBoxContainer.new()
	cta_col.add_theme_constant_override("separation", 10)
	vbox.add_child(cta_col)

	_hero_primary_btn = Button.new()
	_hero_primary_btn.name = "HeroPrimaryCTA"
	_hero_primary_btn.custom_minimum_size = Vector2(0, 52)
	_hero_primary_btn.focus_mode = Control.FOCUS_ALL
	ThemeManager.apply_primary_button_style(_hero_primary_btn, 10)
	if _hero_is_career:
		_hero_primary_btn.text = "RESUME ROUND" if bool(career_info.get("has_resume", false)) else "CONTINUE CAREER"
		_UIIcons.apply_button_icon(_hero_primary_btn, "play_triangle", 18, Color("#F8FAFC"))
		_hero_primary_btn.pressed.connect(_on_career_pressed)
	else:
		_hero_primary_btn.text = "QUICK RANGE  •  INSTANT HIT"
		_UIIcons.apply_button_icon(_hero_primary_btn, "play_triangle", 18, Color("#F8FAFC"))
		_hero_primary_btn.pressed.connect(_on_range_pressed)
	cta_col.add_child(_hero_primary_btn)

	_hero_secondary_btn = Button.new()
	_hero_secondary_btn.name = "HeroSecondaryCTA"
	_hero_secondary_btn.custom_minimum_size = Vector2(0, 46)
	_hero_secondary_btn.focus_mode = Control.FOCUS_ALL
	ThemeManager.apply_secondary_button_style(_hero_secondary_btn, 10)
	if _hero_is_career:
		_hero_secondary_btn.text = "PLAY QUICK ROUND"
		_UIIcons.apply_button_icon(_hero_secondary_btn, "flag_pin", 16, ThemeManager.COLOR_TEXT_PRIMARY)
		_hero_secondary_btn.pressed.connect(_on_courses_pressed)
	else:
		_hero_secondary_btn.text = "PLAY 18 HOLES"
		_UIIcons.apply_button_icon(_hero_secondary_btn, "flag_pin", 16, ThemeManager.COLOR_TEXT_PRIMARY)
		_hero_secondary_btn.pressed.connect(_on_courses_pressed)
	cta_col.add_child(_hero_secondary_btn)


func _query_active_career_summary() -> Dictionary:
	var cm := get_node_or_null("/root/CareerManager")
	if cm == null:
		return _default_quickplay_summary()
	var meta: Dictionary = cm.get_active_career_meta()
	var mstate: Dictionary = cm.get_active_member_state()
	if meta.is_empty() or mstate.is_empty():
		var careers: Array = cm.list_careers_for_local_user()
		if not careers.is_empty():
			return {
				"has_active": false,
				"eyebrow": "TOUR VAULT READY",
				"headline": "SELECT YOUR TOUR CAREER",
				"subtitle": "%d saved career(s) ready in Career Hub, or jump straight into a solo course round." % careers.size(),
				"stats": [
					{"label": "CAREERS", "value": str(careers.size()), "color": ThemeManager.COLOR_ACCENT_GOLD_BRIGHT},
					{"label": "MODES", "value": "9", "color": ThemeManager.COLOR_ACCENT_CYAN},
					{"label": "PHYSICS", "value": "OPENFAIRWAY", "color": ThemeManager.COLOR_ACCENT_EMERALD},
				],
			}
		return _default_quickplay_summary()

	var sched: Array = mstate.get("season_schedule", [])
	var eidx := int(mstate.get("current_event_idx", 0))
	var rnum := int(mstate.get("current_round_num", 1))
	var snum := int(mstate.get("current_season", 1))
	var owgr := int(mstate.get("owgr_rank", 181))
	var pts := float(mstate.get("tour_points", mstate.get("fedex_points", 0.0)))
	var wallet := int(mstate.get("tour_wallet", mstate.get("wallet", 0)))
	var has_resume := bool(cm.has_resumable_round())

	var league_id := str(mstate.get("current_league", "amateur"))
	var league_label := _CareerConstants.get_league_label(league_id)

	var ev_title := "Season Complete"
	var venue_txt := "Next season ready in Career Hub"
	var eyebrow := "SEASON %d • OFF-SEASON" % snum
	if eidx < sched.size():
		var ev: Dictionary = sched[eidx]
		var tot_r := int(ev.get("total_rounds", 1))
		var slot: Dictionary = ev.get("course_slot", {})
		ev_title = str(ev.get("title", "Tour Event"))
		venue_txt = "%s  •  Round %d of %d" % [str(slot.get("title", "Featured Venue")), rnum, tot_r]
		eyebrow = "NEXT TEE • SEASON %d • R%d" % [snum, rnum]
		if has_resume:
			var cp: Dictionary = cm.get_active_round_checkpoint()
			var hole_num := int(cp.get("multiplayer_match_snapshot", {}).get("current_hole_index", 0)) + 1
			eyebrow = "ROUND IN PROGRESS • HOLE %d" % hole_num

	return {
		"has_active": true,
		"has_resume": has_resume,
		"league_label": league_label,
		"eyebrow": eyebrow,
		"headline": ev_title.to_upper(),
		"subtitle": venue_txt,
		"stats": [
			{"label": "OWGR", "value": "#%d" % owgr, "color": ThemeManager.COLOR_ACCENT_GOLD_BRIGHT},
			{"label": "POINTS", "value": "%.0f" % pts, "color": ThemeManager.COLOR_ACCENT_CYAN},
			{"label": "EARNINGS", "value": _format_currency(wallet), "color": ThemeManager.COLOR_ACCENT_EMERALD},
		],
	}


func _default_quickplay_summary() -> Dictionary:
	var lm_val := "OFFLINE"
	var lm_col := ThemeManager.COLOR_TEXT_SECONDARY
	var lm := get_node_or_null("/root/LaunchMonitorManager")
	if lm != null:
		var st := str(lm.status)
		if st == "Connected" or st == "Ready" or st.to_lower().contains("detecting") or st.begins_with("Monitoring") or bool(lm.is_ready):
			lm_val = "READY"
			lm_col = ThemeManager.COLOR_ACCENT_EMERALD
		elif _is_demo_mode_active():
			lm_val = "DEMO MODE"
			lm_col = ThemeManager.COLOR_ACCENT_CYAN
	elif _is_demo_mode_active():
		lm_val = "DEMO MODE"
		lm_col = ThemeManager.COLOR_ACCENT_CYAN

	var golfer_name := "PLAYER 1"
	var mp := get_node_or_null("/root/MultiplayerManager")
	if mp != null and mp.has_method("get_default_player_name"):
		var dn := str(mp.get_default_player_name()).strip_edges()
		if not dn.is_empty():
			golfer_name = dn.to_upper()

	return {
		"has_active": false,
		"eyebrow": "HECKLE GOLF SIMULATOR",
		"headline": "STEP UP TO THE TEE",
		"subtitle": "Hit balls on the range immediately or tee off on real-world courses.",
		"stats": [
			{"label": "MONITOR", "value": lm_val, "color": lm_col},
			{"label": "GOLFER", "value": golfer_name, "color": ThemeManager.COLOR_TEXT_PRIMARY},
			{"label": "QUICK TIP", "value": "1-CLICK HIT", "color": ThemeManager.COLOR_ACCENT_EMERALD},
		],
	}


func _format_currency(amount: int) -> String:
	if amount >= 1000000:
		return "$%.1fM" % (float(amount) / 1000000.0)
	if amount >= 1000:
		return "$%dK" % int(round(float(amount) / 1000.0))
	return "$%d" % amount


func _update_responsive_layout() -> void:
	var vp := get_viewport()
	if vp == null or _tiles_row == null or _hero_spotlight == null:
		return
	var vs := vp.get_visible_rect().size
	var w := vs.x
	var h := vs.y
	var pad_x := clampf(w * 0.024, 16.0, 40.0)
	var top_y := 102.0
	var bottom_pad := 58.0
	var avail_w := maxf(w - pad_x * 2.0, 320.0)
	var avail_h := maxf(h - top_y - bottom_pad, 360.0)

	if _top_strip != null:
		_top_strip.offset_left = pad_x
		_top_strip.offset_right = -pad_x
	if _bottom_bar != null:
		_bottom_bar.add_theme_constant_override("margin_left", int(pad_x))
		_bottom_bar.add_theme_constant_override("margin_right", int(pad_x))

	var is_compact := w < 900.0
	if _nav_hint_label != null:
		_nav_hint_label.visible = not is_compact
	if _version_pill != null:
		_version_pill.visible = w >= 640.0

	if is_compact:
		var hero_h := clampf(avail_h * 0.36, 200.0, 260.0)
		_hero_spotlight.position = Vector2(pad_x, top_y)
		_hero_spotlight.size = Vector2(avail_w, hero_h)

		var grid_top := top_y + hero_h + 14.0
		var grid_h := maxf(avail_h - hero_h - 14.0, 260.0)
		if _right_column_vbox != null:
			_right_column_vbox.position = Vector2(pad_x, grid_top)
			_right_column_vbox.size = Vector2(avail_w, grid_h)
		else:
			_tiles_row.position = Vector2(pad_x, grid_top)
			_tiles_row.size = Vector2(avail_w, grid_h)
	else:
		var content_h := minf(avail_h, 700.0)
		var content_y := top_y + (avail_h - content_h) * 0.5
		var gap := 22.0
		var hero_w := clampf(avail_w * 0.355, 310.0, 560.0)
		var grid_w := maxf(avail_w - hero_w - gap, 480.0)

		_hero_spotlight.custom_minimum_size = Vector2(hero_w, 0)
		_hero_spotlight.position = Vector2(pad_x, content_y)
		_hero_spotlight.size = Vector2(hero_w, content_h)

		if _right_column_vbox != null:
			_right_column_vbox.position = Vector2(pad_x + hero_w + gap, content_y)
			_right_column_vbox.size = Vector2(grid_w, content_h)
		else:
			_tiles_row.position = Vector2(pad_x + hero_w + gap, content_y)
			_tiles_row.size = Vector2(grid_w, content_h)


func _setup_focus_navigation() -> void:
	if _courses_button == null:
		return

	var set_neighbors = func(btn: Control, left: Control, right: Control, top: Control, bottom: Control):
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

	var hero_top := _hero_primary_btn if _hero_primary_btn != null else _courses_button
	var hero_bot := _hero_secondary_btn if _hero_secondary_btn != null else hero_top
	var top_left := _lm_pill_button if _lm_pill_button != null else _settings_button
	var top_mid := _account_button if _account_button != null else _settings_button

	# Row 0 (2 wide Play tiles): Courses, Range
	set_neighbors.call(_courses_button, hero_top, _range_button, top_left, _minigames_button)
	set_neighbors.call(_range_button, _courses_button, hero_top, top_mid, _multiplayer_button)

	# Row 1 (3 Play tiles): Mini Games, Career, Multiplayer
	set_neighbors.call(_minigames_button, hero_bot, _career_button, _courses_button, _players_button)
	set_neighbors.call(_career_button, _minigames_button, _multiplayer_button, _courses_button, _history_button)
	set_neighbors.call(_multiplayer_button, _career_button, _minigames_button, _range_button, _leaderboards_button)

	# Row 2 (Clubhouse strip): Players, History, Leaderboards
	set_neighbors.call(_players_button, hero_bot, _history_button, _minigames_button, _discord_button)
	set_neighbors.call(_history_button, _players_button, _leaderboards_button, _career_button, _youtube_button)
	set_neighbors.call(_leaderboards_button, _history_button, _players_button, _multiplayer_button, _community_button)

	# Hero Spotlight CTA buttons
	if _hero_primary_btn != null:
		set_neighbors.call(_hero_primary_btn, _range_button, _courses_button, top_left, _hero_secondary_btn)
	if _hero_secondary_btn != null:
		set_neighbors.call(_hero_secondary_btn, _leaderboards_button, _minigames_button, _hero_primary_btn, _discord_button)

	# Top Bar
	var top_buttons: Array[Button] = []
	for b in [_lm_pill_button, _account_button, _battery_alert_button, _settings_button, _credits_button, _exit_button]:
		if b != null and b.visible:
			top_buttons.append(b)
	for i in range(top_buttons.size()):
		var cur := top_buttons[i]
		var prev := top_buttons[(i - 1 + top_buttons.size()) % top_buttons.size()]
		var next := top_buttons[(i + 1) % top_buttons.size()]
		set_neighbors.call(cur, prev, next, _leaderboards_button, _career_button if i >= top_buttons.size() / 2 else hero_top)

	# Bottom social cluster
	set_neighbors.call(_discord_button, hero_bot, _youtube_button, _history_button, top_left)
	set_neighbors.call(_youtube_button, _discord_button, _community_button, _leaderboards_button, top_mid)
	set_neighbors.call(_community_button, _youtube_button, _discord_button, _players_button, _settings_button)


func _grab_initial_focus() -> void:
	if not is_visible_in_tree():
		return
	if has_node("/root/UIFocusGuard"):
		var ufg = get_node("/root/UIFocusGuard")
		if ufg.is_modal_active():
			return
	if _hero_primary_btn != null and is_instance_valid(_hero_primary_btn):
		_hero_primary_btn.grab_focus()
	elif _courses_button != null and is_instance_valid(_courses_button):
		_courses_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if has_node("/root/UIFocusGuard"):
		var ufg = get_node("/root/UIFocusGuard")
		if ufg.is_modal_active():
			return
	if event.is_action_pressed("ui_cancel"):
		if _exit_button != null and is_instance_valid(_exit_button):
			if get_viewport().gui_get_focus_owner() == _exit_button:
				_on_exit_pressed()
			else:
				_exit_button.grab_focus()
			get_viewport().set_input_as_handled()


func _on_range_pressed() -> void:
	SceneManager.change_scene("res://Courses/Range/range.tscn")


func _on_courses_pressed() -> void:
	SceneManager.change_scene("res://Courses/CoursePlay/course_play_setup.tscn")


func _on_career_pressed() -> void:
	SceneManager.change_scene("res://UI/CareerMode/career_hub.tscn")


func _on_multiplayer_pressed() -> void:
	const MP_SCENE := "res://UI/OnlineMultiplayer/multiplayer_menu.tscn"
	if ResourceLoader.exists(MP_SCENE):
		SceneManager.change_scene(MP_SCENE)
	else:
		push_warning("[MainMenu] Online Multiplayer scene not installed yet.")
		_show_toast_message("Online Multiplayer is coming soon in an upcoming release!")


func _on_leaderboards_pressed() -> void:
	SceneManager.change_scene("res://UI/Leaderboards/leaderboards_menu.tscn")


func _show_toast_message(msg: String) -> void:
	_UIToast.show_toast(self, msg, "info", 3.0)


func _on_practice_pressed() -> void:
	GlobalSettings.practice_mode_primed = true
	SceneManager.change_scene("res://Courses/CourseSelector/course_selector.tscn")


func _update_version_label() -> void:
	_version_text = _version_fall_back
	if ProjectSettings.has_setting(_version_setting_path):
		var configured_version := str(ProjectSettings.get_setting(_version_setting_path)).strip_edges()
		if not configured_version.is_empty():
			_version_text = configured_version
	if _version_label != null:
		_version_label.visible = false
	if _version_pill_label != null:
		_version_pill_label.text = "v%s" % _version_text


func _on_settings_pressed() -> void:
	if get_node_or_null("MainMenuSettings") != null:
		return
	var settings_scene = load("res://UI/Settings/RangeSettings/range_settings.tscn")
	if settings_scene != null:
		var inst = settings_scene.instantiate()
		inst.name = "MainMenuSettings"
		inst.set_anchors_preset(Control.PRESET_FULL_RECT)
		inst.grow_horizontal = Control.GROW_DIRECTION_BOTH
		inst.grow_vertical = Control.GROW_DIRECTION_BOTH
		inst.close_settings_requested.connect(func():
			if is_instance_valid(inst):
				inst.visible = false
				inst.queue_free()
		)
		add_child(inst)


func _on_credits_pressed() -> void:
	if get_node_or_null("MainMenuCredits") != null:
		return
	var credits_scene = load("res://UI/CreditsModal/credits_modal.tscn")
	if credits_scene != null:
		var inst = credits_scene.instantiate()
		inst.name = "MainMenuCredits"
		add_child(inst)


func _on_exit_pressed() -> void:
	get_tree().quit()


func _on_discord_pressed() -> void:
	OS.shell_open("https://discord.gg/gjaNhkQwJ")


func _on_youtube_pressed() -> void:
	OS.shell_open("https://www.youtube.com/@hecklegolfsimulator")


func _on_community_pressed() -> void:
	OS.shell_open("https://heckle-golf-sim.firebaseapp.com/")


func _on_history_pressed() -> void:
	SceneManager.change_scene("res://UI/HistoryMenu/history_menu.tscn")


func _on_players_pressed() -> void:
	SceneManager.change_scene("res://UI/PlayersMenu/players_menu.tscn")


func _on_minigames_pressed() -> void:
	SceneManager.change_scene("res://UI/MiniGamesMenu/minigames_menu.tscn")


func _on_training_pressed() -> void:
	SceneManager.change_scene("res://UI/TrainingMenu/training_menu.tscn")


func _check_startup_launch_monitor() -> void:
	if _startup_lm_checked:
		return
	_startup_lm_checked = true

	var is_connected := false
	var should_auto_connect := false
	if has_node("/root/LaunchMonitorManager"):
		var lm = get_node("/root/LaunchMonitorManager")
		var status = str(lm.status)
		if status == "Connected" or status == "Ready" or lm.is_ready:
			is_connected = true
		should_auto_connect = bool(lm.settings.get("remember_device", false)) and bool(lm.settings.get("enabled", true)) and str(lm.settings.get("device_id", "")).strip_edges() != ""

	var has_completed_ftue := false
	if has_node("/root/GlobalSettings"):
		var gs = get_node("/root/GlobalSettings")
		if gs != null and gs.get("range_settings") != null and "has_completed_ftue_setup" in gs.range_settings:
			has_completed_ftue = bool(gs.range_settings.has_completed_ftue_setup.value)

	if not is_connected and not should_auto_connect and not has_completed_ftue:
		call_deferred("_show_ftue_welcome_modal")


func _show_ftue_welcome_modal() -> void:
	if _ftue_modal != null and is_instance_valid(_ftue_modal):
		return
	if get_node_or_null("StartupLaunchMonitorModal") != null:
		return

	var modal := _UIModalFrame.new()
	modal.name = "FtueWelcomeModal"
	modal.configure("HOW ARE YOU PLAYING TODAY?", "flag_pin", 660.0, ThemeManager.COLOR_ACCENT_EMERALD)

	var sub_lbl := Label.new()
	sub_lbl.text = "Pick how you'd like to get started. You can connect or switch launch monitors anytime from the top bar."
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(sub_lbl, 14, "regular")
	sub_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	modal.body_vbox.add_child(sub_lbl)

	var cards_row := HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", 16)
	cards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modal.body_vbox.add_child(cards_row)

	var make_choice_card := func(title_txt: String, desc_txt: String, btn_txt: String, icon_id: String, accent: Color, is_primary: bool, cb: Callable) -> PanelContainer:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_broadcast_card_style(card, accent, true, 12, 16)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 10)
		card.add_child(vb)

		var hdr := HBoxContainer.new()
		hdr.add_theme_constant_override("separation", 10)
		vb.add_child(hdr)
		hdr.add_child(_UIIcons.create_icon_rect(icon_id, 22, accent))
		var tl := Label.new()
		tl.text = title_txt
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_display_font(tl, 19, "bold")
		tl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		hdr.add_child(tl)

		var dl := Label.new()
		dl.text = desc_txt
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ThemeManager.apply_ui_font(dl, 13, "regular")
		dl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
		vb.add_child(dl)

		var b := Button.new()
		b.text = btn_txt
		b.custom_minimum_size = Vector2(0, 46)
		b.focus_mode = Control.FOCUS_ALL
		if is_primary:
			ThemeManager.apply_primary_button_style(b, 8)
		else:
			ThemeManager.apply_secondary_button_style(b, 8)
		ThemeManager.apply_ui_font(b, 14, "bold")
		b.pressed.connect(cb)
		vb.add_child(b)
		return card

	var finish_ftue := func(enable_demo: bool, open_lm: bool):
		if has_node("/root/GlobalSettings"):
			var gs = get_node("/root/GlobalSettings")
			if gs != null and gs.get("range_settings") != null:
				if "has_completed_ftue_setup" in gs.range_settings:
					gs.range_settings.has_completed_ftue_setup.value = true
				if "demo_mode_enabled" in gs.range_settings:
					gs.range_settings.demo_mode_enabled.value = enable_demo
				gs.save_settings()
		if is_instance_valid(_ftue_modal):
			_ftue_modal.queue_free()
		_ftue_modal = null
		_update_launch_monitor_pill()
		_build_hero_spotlight()
		_setup_focus_navigation()
		if open_lm:
			call_deferred("_show_launch_monitor_connect_modal")
		else:
			call_deferred("_grab_initial_focus")

	var lm_card: PanelContainer = make_choice_card.call(
		"Connect Launch Monitor",
		"Garmin R10, MLM2PRO, Square, Bushnell/FSX, Uneekor, or any GSPro Open Connect bridge.",
		"CONNECT MONITOR",
		"radar_wifi",
		ThemeManager.COLOR_ACCENT_EMERALD,
		true,
		func(): finish_ftue.call(false, true)
	)
	cards_row.add_child(lm_card)

	var demo_card: PanelContainer = make_choice_card.call(
		"Just Exploring (Demo Mode)",
		"No hardware needed — hit simulated shots immediately with the on-screen Shot Launcher.",
		"START IN DEMO MODE",
		"play_triangle",
		ThemeManager.COLOR_ACCENT_CYAN,
		false,
		func(): finish_ftue.call(true, false)
	)
	cards_row.add_child(demo_card)

	modal.closed.connect(func():
		if _ftue_modal == modal:
			_ftue_modal = null
			if has_node("/root/GlobalSettings"):
				var gs = get_node("/root/GlobalSettings")
				if gs != null and gs.get("range_settings") != null and "has_completed_ftue_setup" in gs.range_settings:
					gs.range_settings.has_completed_ftue_setup.value = true
					gs.save_settings()
			call_deferred("_grab_initial_focus")
	)

	add_child(modal)
	_ftue_modal = modal


func _show_launch_monitor_connect_modal() -> void:
	if get_node_or_null("StartupLaunchMonitorModal") != null:
		return
	var modal_scene = load("res://UI/LaunchMonitorConnectModal/launch_monitor_connect_modal.tscn")
	if modal_scene != null:
		var modal = modal_scene.instantiate()
		modal.name = "StartupLaunchMonitorModal"
		add_child(modal)
		if modal.has_signal("closed"):
			modal.closed.connect(func():
				_update_launch_monitor_pill()
				if not _hero_is_career:
					_build_hero_spotlight()
					_setup_focus_navigation()
				call_deferred("_grab_initial_focus")
			)


func _check_startup_rejoin() -> void:
	if has_node("/root/OnlineMatchController"):
		get_node("/root/OnlineMatchController").check_and_prompt_rejoin()


func _show_rejoin_match_dialog(match_id: String, course_title: String) -> void:
	if _rejoin_modal != null and is_instance_valid(_rejoin_modal):
		_rejoin_modal.queue_free()

	var modal := _UIModalFrame.new()
	modal.name = "RejoinMatchDialog"
	modal.configure("REJOIN ONLINE MATCH?", "flag_pin", 500.0, ThemeManager.COLOR_ACCENT_CYAN)

	var msg_lbl := Label.new()
	msg_lbl.text = "You have an active online match in progress on %s." % course_title
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(msg_lbl, 15, "regular")
	msg_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	modal.body_container.add_child(msg_lbl)

	modal.add_footer_button("Abandon", "secondary", func():
		modal.close()
		_rejoin_modal = null
		if has_node("/root/OnlineMatchController"):
			get_node("/root/OnlineMatchController").clear_active_match_file()
	)
	var rejoin_btn: Button = modal.add_footer_button("Rejoin Match", "primary", func():
		modal.close()
		_rejoin_modal = null
		if has_node("/root/OnlineMatchController"):
			get_node("/root/OnlineMatchController").rejoin_active_match(match_id)
	)

	add_child(modal)
	_rejoin_modal = modal
	modal.open(rejoin_btn)


func _on_cloud_auth_state_changed(_is_signed_in: bool, _user: Dictionary) -> void:
	_update_account_button_status()


func _update_account_button_status() -> void:
	if _account_button == null or not is_instance_valid(_account_button):
		return
	var ca = get_node_or_null("/root/CloudAuth")
	var mp = get_node_or_null("/root/MultiplayerManager")
	var avatar_path := ""
	if mp != null and mp.has_method("get_active_player"):
		var active_p: Dictionary = mp.get_active_player()
		avatar_path = str(active_p.get("avatar", ""))

	if ca != null and ca.is_signed_in():
		var dname: String = ca.get_display_name()
		var email: String = ca.get_email()
		if dname.is_empty():
			dname = email.split("@")[0] if not email.is_empty() else "Golfer"
		_account_button.text = dname
		_account_button.tooltip_text = "Signed in as %s (%s) — Click to manage account" % [dname, email]
		_account_button.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
		if not avatar_path.is_empty() and ResourceLoader.exists(avatar_path):
			_account_button.icon = load(avatar_path)
			_account_button.expand_icon = true
			_account_button.add_theme_constant_override("icon_max_width", 24)
			_account_button.add_theme_color_override("icon_normal_color", Color.WHITE)
		else:
			_UIIcons.apply_button_icon(_account_button, "user_avatar", 18, ThemeManager.COLOR_ACCENT_EMERALD)
	else:
		_account_button.text = "SIGN IN"
		_account_button.tooltip_text = "Sign in to sync player profiles and play online"
		_account_button.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		_UIIcons.apply_button_icon(_account_button, "globe", 18, ThemeManager.COLOR_ACCENT_CYAN)


func _on_account_pressed() -> void:
	if find_child("AccountModal", true, false) != null:
		return
	var modal_scene = load("res://UI/Account/account_modal.tscn")
	if modal_scene == null:
		return
	var modal = modal_scene.instantiate()
	modal.name = "AccountModal"
	add_child(modal)
	if modal.has_signal("closed"):
		modal.closed.connect(func():
			_update_account_button_status()
			if _account_button != null and is_instance_valid(_account_button):
				_account_button.call_deferred("grab_focus")
		)
	elif modal.has_signal("modal_closed"):
		modal.modal_closed.connect(func():
			_update_account_button_status()
			if _account_button != null and is_instance_valid(_account_button):
				_account_button.call_deferred("grab_focus")
		)
