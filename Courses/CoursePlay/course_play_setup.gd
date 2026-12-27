extends Control

const ComputerPlayerAI = preload("res://Utils/computer_player_ai.gd")
const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")
const _UIShellHeader = preload("res://UI/Components/ui_shell_header.gd")
const _UITabPills = preload("res://UI/Components/ui_tab_pills.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")
const _UIToast = preload("res://UI/Components/ui_toast.gd")

const TEE_SWATCH_COLORS: Dictionary = {
	"black": Color("#1E293B"),
	"gold": Color("#F59E0B"),
	"blue": Color("#38BDF8"),
	"white": Color("#F8FAFC"),
	"red": Color("#EF4444"),
	"green": Color("#10B981"),
	"orange": Color("#FB923C"),
}

@onready var player_list_vbox = VBoxContainer.new()
@onready var course_list = ItemList.new()
@onready var start_button = Button.new()
var preview_button = Button.new()

var available_courses: Array[Dictionary] = []
var players_to_add: Array[Dictionary] = []
var current_course_tees: Array[String] = ["Blue", "Red", "White", "Black", "Gold"]
var add_row_tee_opt: OptionButton = null
var player_tee_options: Array[OptionButton] = []

var selected_length: String = "Front 9, Back 9"
var front_9_selected: bool = true
var back_9_selected: bool = true
var extra_holes_selected: bool = false
var front_9_btn: Button
var back_9_btn: Button
var extra_holes_btn: Button

var active_course_tab: String = "Real" # "All", "Real", "Custom", "OSM"
var real_tab_btn: Button
var custom_tab_btn: Button
var create_custom_btn: Button

var selected_game_mode: String = "Standard"
var mode_std_btn: Button
var mode_scramble_btn: Button
var mode_2v2_btn: Button
var mode_skins_btn: Button
var mode_closest_btn: Button
var mode_practice_btn: Button
var mode_desc_lbl: Label
var _turn_order_panel: PanelContainer = null
var _match_rules_btn: Button = null
var _match_rules_drawer: VBoxContainer = null
var _quick_round_btn: Button = null
var _quick_practice_btn: Button = null
var team_assignments: Dictionary = {}

var selected_turn_order: String = "Stay Up"
var turn_stay_up_btn: Button
var turn_classic_btn: Button
var turn_full_hole_btn: Button
var turn_desc_lbl: Label

var quality_low_btn: Button
var quality_med_btn: Button
var quality_high_btn: Button
var quality_ultra_btn: Button
var quality_desc_lbl: Label

var wind_off_btn: Button
var wind_on_btn: Button

# Modern Matchday Lobby UI elements
var _shell_header: _UIShellHeader
var _filter_pills: _UITabPills
var _search_input: LineEdit
var _search_query: String = ""
var _course_cards_scroll: ScrollContainer
var _course_cards_vbox: VBoxContainer
var _course_card_buttons: Array[Button] = []
var _empty_courses_lbl: Label
var _spotlight_title_lbl: Label
var _spotlight_meta_lbl: Label
var _spotlight_delete_btn: Button
var _roster_count_pill: _UIStatusPill
var _footer_summary_lbl: Label
var _download_btn: Button
var _main_columns_box: BoxContainer
var _course_meta_cache: Dictionary = {}
var _course_thumb_cache: Dictionary = {}


func _ready() -> void:
	name = "CoursePlaySetup"

	# Full-color atmospheric backdrop under dark broadcast scrim (UH6)
	var bg_texture := TextureRect.new()
	bg_texture.name = "Background"
	var bg_path := "res://assets/images/menu/airways_small.png"
	if not ResourceLoader.exists(bg_path):
		bg_path = "res://assets/images/menu/cabo_openfairway_bnw.png"
	bg_texture.texture = load(bg_path)
	bg_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_texture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg_texture)

	var scrim := TextureRect.new()
	scrim.name = "BroadcastScrim"
	scrim.texture = ThemeManager.create_vertical_scrim_texture(0.76, 0.86, 0.96)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scrim)

	# Keep internal backing ItemList hidden so existing selection/test contracts stay 100% intact (UH3)
	course_list.name = "CourseList"
	course_list.visible = false
	course_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(course_list)
	course_list.item_selected.connect(func(idx):
		_sync_card_selection_from_index(idx)
		_update_start_button()
		_update_course_length_options(idx)
		_update_spotlight_and_footer()
	)
	course_list.item_activated.connect(func(_idx):
		if not start_button.disabled:
			_on_start_pressed()
	)

	var main_margin := MarginContainer.new()
	main_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var is_compact := _is_compact_viewport()
	main_margin.add_theme_constant_override("margin_left", 16 if is_compact else 32)
	main_margin.add_theme_constant_override("margin_right", 16 if is_compact else 32)
	main_margin.add_theme_constant_override("margin_top", 16 if is_compact else 22)
	main_margin.add_theme_constant_override("margin_bottom", 16 if is_compact else 22)
	add_child(main_margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 16)
	main_margin.add_child(main_vbox)

	# ── 1. SHELL HEADER ────────────────────────────────────────────────────────
	_shell_header = _UIShellHeader.new()
	_shell_header.configure("PLAY ROUND", "Select a course, build your lineup, and dial in match rules", "Main Menu", true)
	_shell_header.back_pressed.connect(func(): SceneManager.change_scene("res://UI/MainMenu/main_menu.tscn"))
	main_vbox.add_child(_shell_header)

	create_custom_btn = Button.new()
	create_custom_btn.name = "CreateCustomButton"
	create_custom_btn.text = "Create Course"
	create_custom_btn.focus_mode = Control.FOCUS_ALL
	create_custom_btn.custom_minimum_size = Vector2(156, 42)
	ThemeManager.apply_secondary_button_style(create_custom_btn, 999)
	ThemeManager.apply_ui_font(create_custom_btn, 13, "bold")
	_UIIcons.apply_button_icon(create_custom_btn, "plus", 16, ThemeManager.COLOR_ACCENT_EMERALD)
	create_custom_btn.pressed.connect(_on_create_custom_pressed)
	_shell_header.actions_box.add_child(create_custom_btn)

	_download_btn = Button.new()
	_download_btn.name = "DownloadCourseButton"
	_download_btn.text = "Download Real-World Course"
	_download_btn.focus_mode = Control.FOCUS_ALL
	_download_btn.custom_minimum_size = Vector2(238, 42)
	ThemeManager.apply_secondary_button_style(_download_btn, 999)
	ThemeManager.apply_ui_font(_download_btn, 13, "bold")
	_UIIcons.apply_button_icon(_download_btn, "globe", 16, ThemeManager.COLOR_ACCENT_CYAN)
	_download_btn.pressed.connect(_open_osm_download_dialog)
	_shell_header.actions_box.add_child(_download_btn)

	# ── 2. TWO-COLUMN MATCHDAY LOBBY ───────────────────────────────────────────
	_main_columns_box = BoxContainer.new()
	_main_columns_box.vertical = is_compact
	_main_columns_box.add_theme_constant_override("separation", 20)
	_main_columns_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_columns_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_child(_main_columns_box)

	# LEFT COLUMN (~52%): Course Card Browser
	var left_panel := PanelContainer.new()
	left_panel.name = "CourseBrowserPanel"
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 1.08
	ThemeManager.apply_broadcast_card_style(left_panel, ThemeManager.COLOR_ACCENT_EMERALD, false, 14, 16)
	_main_columns_box.add_child(left_panel)

	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 12)
	left_panel.add_child(left_vbox)

	var browser_hdr := HBoxContainer.new()
	browser_hdr.add_theme_constant_override("separation", 12)
	left_vbox.add_child(browser_hdr)

	var course_title := Label.new()
	course_title.text = "COURSE BROWSER"
	ThemeManager.apply_display_font(course_title, 24, "bold")
	course_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	course_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browser_hdr.add_child(course_title)

	var tab_selector := _create_tab_selector()
	browser_hdr.add_child(tab_selector)

	# Search Bar
	var search_hbox := HBoxContainer.new()
	search_hbox.add_theme_constant_override("separation", 8)
	left_vbox.add_child(search_hbox)

	_search_input = LineEdit.new()
	_search_input.name = "CourseSearchInput"
	_search_input.placeholder_text = "Search courses by name or location..."
	_search_input.clear_button_enabled = true
	_search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_input.custom_minimum_size = Vector2(0, 44)
	_search_input.right_icon = _UIIcons.get_icon_exact("search", 18)
	ThemeManager.apply_input_style(_search_input, 8)
	ThemeManager.apply_ui_font(_search_input, 14, "regular")
	_search_input.text_changed.connect(_on_search_text_changed)
	_search_input.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventJoypadButton and ev.pressed and ev.button_index == JOY_BUTTON_A:
			if has_node("/root/VirtualKeyboardManager"):
				get_node("/root/VirtualKeyboardManager").open_for(_search_input, false)
	)
	search_hbox.add_child(_search_input)

	# Scrollable Course Browser Cards
	_course_cards_scroll = ScrollContainer.new()
	_course_cards_scroll.name = "CourseBrowserScroll"
	_course_cards_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_course_cards_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_course_cards_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_course_cards_scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(_course_cards_scroll, 14)
	TouchScrollHelper.attach_to(_course_cards_scroll)
	left_vbox.add_child(_course_cards_scroll)

	_course_cards_vbox = VBoxContainer.new()
	_course_cards_vbox.name = "CourseCardsVBox"
	_course_cards_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_course_cards_vbox.add_theme_constant_override("separation", 10)
	_course_cards_scroll.add_child(_course_cards_vbox)

	_empty_courses_lbl = Label.new()
	_empty_courses_lbl.visible = false
	_empty_courses_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_courses_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_empty_courses_lbl, 15, "medium")
	_empty_courses_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	_empty_courses_lbl.text = "No courses match the active filter. Try switching tabs or downloading a course from OSM."
	left_vbox.add_child(_empty_courses_lbl)

	# RIGHT COLUMN (~48%): Lineup & Settings Inspector
	var right_scroll := ScrollContainer.new()
	right_scroll.name = "SettingsInspectorScroll"
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_stretch_ratio = 0.92
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(right_scroll, 14)
	TouchScrollHelper.attach_to(right_scroll)
	_main_columns_box.add_child(right_scroll)

	var right_vbox := VBoxContainer.new()
	right_vbox.name = "InspectorVBox"
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.add_theme_constant_override("separation", 8)
	right_scroll.add_child(right_vbox)

	# 2A. Course Spotlight Summary Strip
	var spotlight_card := _create_course_spotlight_card()
	right_vbox.add_child(spotlight_card)

	# 2B. Golfer & AI Roster Builder Card
	var roster_card := _create_roster_card()
	right_vbox.add_child(roster_card)

	# 2C. Primary Quick Controls (Holes + Play vs. On-Course Practice)
	var length_selector := _create_length_selector()
	right_vbox.add_child(length_selector)

	var quick_mode_panel := PanelContainer.new()
	quick_mode_panel.name = "QuickPlayModePanel"
	ThemeManager.apply_broadcast_card_style(quick_mode_panel, Color.TRANSPARENT, false, 12, 10)
	var qm_hbox := HBoxContainer.new()
	qm_hbox.add_theme_constant_override("separation", 10)
	quick_mode_panel.add_child(qm_hbox)
	var qm_lbl := Label.new()
	qm_lbl.text = "SESSION"
	ThemeManager.apply_display_font(qm_lbl, 18, "bold")
	qm_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	qm_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	qm_hbox.add_child(qm_lbl)
	var qm_seg := HBoxContainer.new()
	qm_seg.add_theme_constant_override("separation", 4)
	qm_seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qm_hbox.add_child(qm_seg)
	_quick_round_btn = _make_setting_pill("Play Round", "flag_pin")
	_quick_round_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quick_practice_btn = _make_setting_pill("On-Course Practice", "target_reticle")
	_quick_practice_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quick_round_btn.pressed.connect(func():
		if selected_game_mode == "On-Course Practice":
			_select_game_mode("Standard")
	)
	_quick_practice_btn.pressed.connect(func():
		_select_game_mode("On-Course Practice")
	)
	qm_seg.add_child(_quick_round_btn)
	qm_seg.add_child(_quick_practice_btn)
	right_vbox.add_child(quick_mode_panel)

	# 2D. Collapsible Match Rules Drawer (keeps lobby clean while preserving all settings contracts)
	_match_rules_btn = Button.new()
	_match_rules_btn.name = "MatchRulesDrawerToggle"
	_match_rules_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_match_rules_btn.focus_mode = Control.FOCUS_ALL
	_match_rules_btn.custom_minimum_size = Vector2(0, 44)
	_match_rules_btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	ThemeManager.apply_secondary_button_style(_match_rules_btn, 10)
	ThemeManager.apply_ui_font(_match_rules_btn, 14, "semibold")
	_UIIcons.apply_button_icon(_match_rules_btn, "sliders", 16, ThemeManager.COLOR_ACCENT_CYAN)
	right_vbox.add_child(_match_rules_btn)

	_match_rules_drawer = VBoxContainer.new()
	_match_rules_drawer.name = "MatchRulesDrawer"
	_match_rules_drawer.add_theme_constant_override("separation", 8)
	_match_rules_drawer.visible = false
	right_vbox.add_child(_match_rules_drawer)

	_match_rules_btn.pressed.connect(func():
		_match_rules_drawer.visible = not _match_rules_drawer.visible
		_update_match_rules_summary_label()
	)

	var game_mode_selector := _create_game_mode_selector()
	_match_rules_drawer.add_child(game_mode_selector)

	_turn_order_panel = _create_turn_order_selector()
	_match_rules_drawer.add_child(_turn_order_panel)

	var wind_selector := _create_wind_selector()
	_match_rules_drawer.add_child(wind_selector)

	var green_speed_selector := _create_green_speed_selector()
	_match_rules_drawer.add_child(green_speed_selector)

	# Graphics quality belongs in Settings -> Graphics; keep backing node hidden so contracts stay intact
	var quality_selector := _create_quality_selector()
	quality_selector.visible = false
	_match_rules_drawer.add_child(quality_selector)

	_update_match_rules_summary_label()

	# ── 3. STICKY FOOTER LAUNCH BAR ────────────────────────────────────────────
	var footer_bar := PanelContainer.new()
	footer_bar.name = "FooterLaunchBar"
	ThemeManager.apply_broadcast_card_style(footer_bar, ThemeManager.COLOR_ACCENT_EMERALD, true, 12, 12)
	main_vbox.add_child(footer_bar)

	var footer_hbox := HBoxContainer.new()
	footer_hbox.add_theme_constant_override("separation", 16)
	footer_bar.add_child(footer_hbox)

	_footer_summary_lbl = Label.new()
	_footer_summary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_summary_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_footer_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_ui_font(_footer_summary_lbl, 15, "semibold")
	_footer_summary_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	footer_hbox.add_child(_footer_summary_lbl)

	start_button.name = "PlayCourseButton"
	start_button.text = "PLAY COURSE"
	start_button.focus_mode = Control.FOCUS_ALL
	start_button.custom_minimum_size = Vector2(240, 56)
	ThemeManager.apply_primary_button_style(start_button, 10)
	ThemeManager.apply_display_font(start_button, 22, "bold")
	_UIIcons.apply_button_icon(start_button, "play_triangle", 18, Color("#F8FAFC"))
	start_button.disabled = true
	start_button.pressed.connect(_on_start_pressed)
	footer_hbox.add_child(start_button)

	# Populate initial courses and default player
	_scan_available_courses()
	var selected_items := course_list.get_selected_items()
	if not selected_items.is_empty():
		_update_course_length_options(selected_items[0])

	var default_player := MultiplayerManager.get_default_player_name()
	var def_tee := MultiplayerManager.get_player_preferred_tee(default_player)
	if def_tee.is_empty():
		def_tee = "Blue"
	_add_player_ui(default_player, def_tee)

	_update_spotlight_and_footer()
	_wire_focus_navigation()
	resized.connect(_on_viewport_resized)
	call_deferred("_grab_initial_focus")


func _is_compact_viewport() -> bool:
	return get_viewport_rect().size.x > 0.0 and get_viewport_rect().size.x < 900.0


func _on_viewport_resized() -> void:
	if _main_columns_box != null:
		_main_columns_box.vertical = _is_compact_viewport()


func _create_course_spotlight_card() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "CourseSpotlightCard"
	ThemeManager.apply_broadcast_card_style(panel, ThemeManager.COLOR_ACCENT_CYAN, false, 12, 10)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	panel.add_child(hbox)

	var text_vbox := VBoxContainer.new()
	text_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_vbox.add_theme_constant_override("separation", 4)
	hbox.add_child(text_vbox)

	var eyebrow := Label.new()
	eyebrow.text = "SELECTED COURSE SPOTLIGHT"
	ThemeManager.apply_ui_font(eyebrow, 11, "bold")
	eyebrow.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
	text_vbox.add_child(eyebrow)

	_spotlight_title_lbl = Label.new()
	_spotlight_title_lbl.text = "Select a Course"
	_spotlight_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_display_font(_spotlight_title_lbl, 24, "bold")
	_spotlight_title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	text_vbox.add_child(_spotlight_title_lbl)

	_spotlight_meta_lbl = Label.new()
	_spotlight_meta_lbl.text = "--"
	ThemeManager.apply_mono_font(_spotlight_meta_lbl, 13, "medium")
	_spotlight_meta_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	text_vbox.add_child(_spotlight_meta_lbl)

	preview_button.name = "PreviewCourseButton"
	preview_button.text = "PREVIEW"
	preview_button.focus_mode = Control.FOCUS_ALL
	preview_button.custom_minimum_size = Vector2(126, 44)
	ThemeManager.apply_secondary_button_style(preview_button, 8)
	ThemeManager.apply_ui_font(preview_button, 13, "bold")
	_UIIcons.apply_button_icon(preview_button, "eye", 16, ThemeManager.COLOR_ACCENT_CYAN)
	preview_button.disabled = true
	preview_button.pressed.connect(_on_preview_pressed)
	hbox.add_child(preview_button)

	_spotlight_delete_btn = Button.new()
	_spotlight_delete_btn.name = "DeleteCourseButton"
	_spotlight_delete_btn.text = ""
	_spotlight_delete_btn.tooltip_text = "Delete Selected User Course"
	_spotlight_delete_btn.focus_mode = Control.FOCUS_ALL
	_spotlight_delete_btn.custom_minimum_size = Vector2(44, 44)
	_apply_danger_icon_button_style(_spotlight_delete_btn, 18)
	_spotlight_delete_btn.pressed.connect(_on_delete_course_pressed)
	hbox.add_child(_spotlight_delete_btn)

	return panel


func _apply_danger_icon_button_style(btn: Button, icon_size: int = 18) -> void:
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var make_box := func(bg: Color, border: Color, bw: int = 1) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(bw)
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		return sb
	btn.add_theme_stylebox_override("normal", make_box.call(ThemeManager.COLOR_DANGER_NORMAL, ThemeManager.COLOR_ACCENT_CRIMSON))
	btn.add_theme_stylebox_override("hover", make_box.call(ThemeManager.COLOR_DANGER_HOVER, Color(1, 1, 1, 0.45)))
	btn.add_theme_stylebox_override("pressed", make_box.call(ThemeManager.COLOR_DANGER_PRESSED, Color(1, 1, 1, 0.25)))
	btn.add_theme_stylebox_override("focus", make_box.call(ThemeManager.COLOR_DANGER_HOVER, ThemeManager.COLOR_BORDER_FOCUS, 2))
	_UIIcons.apply_button_icon(btn, "trash", icon_size, Color("#F8FAFC"))


func _create_roster_card() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "LineupCard"
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	vbox.add_child(hdr)

	var title := Label.new()
	title.text = "MATCHDAY LINEUP"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_display_font(title, 20, "bold")
	title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	hdr.add_child(title)

	_roster_count_pill = _UIStatusPill.new()
	_roster_count_pill.set_status("0 / 4 GOLFERS", ThemeManager.COLOR_ACCENT_EMERALD, false, "users_group", true)
	hdr.add_child(_roster_count_pill)

	# Add golfer / AI row
	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 8)
	vbox.add_child(add_row)

	var player_select_opt := OptionButton.new()
	player_select_opt.name = "PlayerSelectOpt"
	player_select_opt.focus_mode = Control.FOCUS_ALL
	ThemeManager.apply_option_button_style(player_select_opt, 15, Vector2(180, 46))
	add_row.add_child(player_select_opt)

	var name_input := LineEdit.new()
	name_input.name = "PlayerNameInput"
	name_input.placeholder_text = "Golfer Name"
	name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_input.custom_minimum_size = Vector2(120, 46)
	ThemeManager.apply_input_style(name_input, 8)
	ThemeManager.apply_ui_font(name_input, 15, "regular")
	name_input.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventJoypadButton and ev.pressed and ev.button_index == JOY_BUTTON_A:
			if has_node("/root/VirtualKeyboardManager"):
				get_node("/root/VirtualKeyboardManager").open_for(name_input, false)
	)
	add_row.add_child(name_input)

	var computer_skill_opt := OptionButton.new()
	computer_skill_opt.name = "ComputerSkillOpt"
	computer_skill_opt.focus_mode = Control.FOCUS_ALL
	computer_skill_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s_idx in range(ComputerPlayerAI.SKILL_ORDER.size()):
		var sk: String = ComputerPlayerAI.SKILL_ORDER[s_idx]
		computer_skill_opt.add_item(ComputerPlayerAI.get_skill_label(sk), s_idx)
		computer_skill_opt.set_item_metadata(s_idx, sk)
	computer_skill_opt.selected = 1
	ThemeManager.apply_option_button_style(computer_skill_opt, 14, Vector2(150, 46))
	computer_skill_opt.visible = false
	add_row.add_child(computer_skill_opt)

	var refresh_player_select := func():
		player_select_opt.clear()
		player_select_opt.add_item("New Player...", 0)
		player_select_opt.add_item("Computer (AI)", 1)
		var registered = MultiplayerManager.get_registered_players()
		for i in range(registered.size()):
			player_select_opt.add_item(registered[i].get("name", "Player"), i + 2)
		player_select_opt.selected = 0
		name_input.visible = true
		computer_skill_opt.visible = false

	refresh_player_select.call()

	var tee_opt := OptionButton.new()
	tee_opt.name = "AddRowTeeOpt"
	tee_opt.focus_mode = Control.FOCUS_ALL
	add_row_tee_opt = tee_opt
	for t_idx in range(current_course_tees.size()):
		tee_opt.add_item(current_course_tees[t_idx], t_idx)
		tee_opt.set_item_icon(t_idx, _create_tee_swatch_icon(current_course_tees[t_idx]))
	ThemeManager.apply_option_button_style(tee_opt, 15, Vector2(124, 46))
	add_row.add_child(tee_opt)

	player_select_opt.item_selected.connect(func(index):
		if index == 0:
			name_input.visible = true
			computer_skill_opt.visible = false
			name_input.call_deferred("grab_focus")
		elif index == 1:
			name_input.visible = false
			computer_skill_opt.visible = true
		else:
			name_input.visible = false
			computer_skill_opt.visible = false
			var p_name = player_select_opt.get_item_text(index)
			var pref_tee = MultiplayerManager.get_player_preferred_tee(p_name)
			if not pref_tee.is_empty():
				for t_i in range(tee_opt.item_count):
					if tee_opt.get_item_text(t_i).to_lower() == pref_tee.to_lower():
						tee_opt.selected = t_i
						break
	)

	var add_btn := Button.new()
	add_btn.name = "AddPlayerButton"
	add_btn.text = "Add"
	add_btn.focus_mode = Control.FOCUS_ALL
	add_btn.custom_minimum_size = Vector2(96, 46)
	ThemeManager.apply_primary_button_style(add_btn, 8)
	ThemeManager.apply_ui_font(add_btn, 14, "bold")
	_UIIcons.apply_button_icon(add_btn, "plus", 15, Color("#F8FAFC"))
	add_btn.pressed.connect(func():
		var tee_color = tee_opt.get_item_text(tee_opt.selected)
		if player_select_opt.selected == 1:
			var comp_name := ComputerPlayerAI.get_next_computer_name(players_to_add)
			var sel_skill: String = str(computer_skill_opt.get_item_metadata(computer_skill_opt.selected))
			_add_player_ui(comp_name, tee_color, true, sel_skill)
			refresh_player_select.call()
			return

		var name_text = ""
		if player_select_opt.selected == 0:
			name_text = name_input.text.strip_edges()
			if name_text.is_empty():
				name_text = "Player " + str(players_to_add.size() + 1)
		else:
			name_text = player_select_opt.get_item_text(player_select_opt.selected)

		_add_player_ui(name_text, tee_color)
		MultiplayerManager.register_player(name_text)
		name_input.clear()
		refresh_player_select.call()
	)
	add_row.add_child(add_btn)

	player_list_vbox.name = "PlayerListVBox"
	player_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_list_vbox.add_theme_constant_override("separation", 8)
	vbox.add_child(player_list_vbox)

	return panel


func _create_tee_swatch_icon(tee_name: String) -> Texture2D:
	var c: Color = TEE_SWATCH_COLORS.get(tee_name.strip_edges().to_lower(), Color("#94A3B8"))
	var fill_hex := "#" + c.to_html(false)
	var border_hex := "#334155" if c.get_luminance() > 0.65 else "#e2e8f0"
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32">' \
		+ '<circle cx="16" cy="16" r="11" fill="%s" stroke="%s" stroke-width="2.5"/>' % [fill_hex, border_hex] \
		+ '</svg>'
	var img := Image.new()
	if img.load_svg_from_string(svg, 1.0) == OK:
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img)
	var fallback := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	fallback.fill(c)
	return ImageTexture.create_from_image(fallback)


func _open_osm_download_dialog() -> void:
	var dialog_scene = load("res://Courses/OsmDownloadDialog/osm_download_dialog.tscn")
	if dialog_scene != null:
		var dialog = dialog_scene.instantiate()
		add_child(dialog)
		dialog.course_downloaded.connect(func(course_name):
			_scan_available_courses()
			_select_course_by_name(course_name)
		)
		dialog.tree_exited.connect(func():
			_scan_available_courses()
		)


func _grab_initial_focus() -> void:
	if not is_visible_in_tree():
		return
	if has_node("/root/KeybindingManager"):
		var km = get_node("/root/KeybindingManager")
		km.focus_first_control(self)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if has_node("/root/UIFocusGuard"):
		var ufg = get_node("/root/UIFocusGuard")
		if ufg.is_modal_active():
			return
	if event.is_action_pressed("ui_cancel"):
		for child in get_children():
			if child.is_visible_in_tree() and (child.name.contains("Dialog") or child.name.contains("Preview")):
				child.queue_free()
				get_viewport().set_input_as_handled()
				return
		SceneManager.change_scene("res://UI/MainMenu/main_menu.tscn")
		get_viewport().set_input_as_handled()


func _add_player_ui(p_name: String, tee: String = "", is_computer: bool = false, skill_level: String = "") -> void:
	var idx = players_to_add.size()
	var avatar_path = "" if is_computer else MultiplayerManager.get_player_avatar(p_name)
	var email = "" if is_computer else MultiplayerManager.get_player_email(p_name)
	var resolved_tee = tee
	if resolved_tee.is_empty():
		resolved_tee = "Blue" if is_computer else MultiplayerManager.get_player_preferred_tee(p_name)
		if resolved_tee.is_empty():
			resolved_tee = "Blue"
	var hand = 0 if is_computer else MultiplayerManager.get_player_handedness(p_name)
	var bg = "single_line" if is_computer else MultiplayerManager.get_player_ball_graphic(p_name)
	var bt = "standard" if is_computer else (MultiplayerManager.get_player_ball_type(p_name) if MultiplayerManager.has_method("get_player_ball_type") else "standard")
	var resolved_skill = ComputerPlayerAI.normalize_skill_level(skill_level) if is_computer else MultiplayerManager.get_player_skill_level(p_name)
	var player_data = {
		"name": p_name,
		"tee": resolved_tee,
		"avatar": avatar_path,
		"email": email,
		"handedness": hand,
		"ball_graphic": bg,
		"ball_type": bt,
		"is_computer": is_computer,
		"skill_level": resolved_skill,
	}
	players_to_add.append(player_data)

	var slot_card := PanelContainer.new()
	slot_card.name = "PlayerRow_" + str(idx)
	var p_color: Color = MultiplayerManager.player_colors[idx % MultiplayerManager.player_colors.size()]
	ThemeManager.apply_table_row_style(slot_card, idx % 2 == 0, false, p_color)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	slot_card.add_child(row)

	if not is_computer and not avatar_path.is_empty() and ResourceLoader.exists(avatar_path):
		var avatar_rect := TextureRect.new()
		avatar_rect.texture = load(avatar_path)
		avatar_rect.custom_minimum_size = Vector2(38, 38)
		avatar_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		avatar_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		avatar_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(avatar_rect)
	else:
		var badge := PanelContainer.new()
		badge.custom_minimum_size = Vector2(38, 38)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var badge_style := StyleBoxFlat.new()
		badge_style.bg_color = Color(0.08, 0.22, 0.34, 0.95) if is_computer else p_color
		badge_style.border_color = ThemeManager.COLOR_ACCENT_CYAN if is_computer else Color(1, 1, 1, 0.3)
		badge_style.set_border_width_all(1)
		badge_style.set_corner_radius_all(99)
		badge.add_theme_stylebox_override("panel", badge_style)
		if is_computer:
			badge.add_child(_UIIcons.create_icon_rect("sliders", 18, ThemeManager.COLOR_ACCENT_CYAN))
		else:
			var badge_lbl := Label.new()
			badge_lbl.text = p_name.substr(0, 1).to_upper()
			badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			ThemeManager.apply_display_font(badge_lbl, 18, "bold")
			badge.add_child(badge_lbl)
		row.add_child(badge)

	var name_vbox := VBoxContainer.new()
	name_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	name_vbox.add_theme_constant_override("separation", 2)
	row.add_child(name_vbox)

	var name_lbl := Label.new()
	name_lbl.text = p_name
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ThemeManager.apply_ui_font(name_lbl, 16, "bold")
	name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	name_vbox.add_child(name_lbl)

	var sub_hbox := HBoxContainer.new()
	sub_hbox.add_theme_constant_override("separation", 5)
	name_vbox.add_child(sub_hbox)

	sub_hbox.add_child(_UIIcons.create_icon_rect("sliders" if is_computer else "golf_ball", 12, ThemeManager.COLOR_ACCENT_CYAN if is_computer else ThemeManager.COLOR_ACCENT_EMERALD))

	var hand_sub_lbl := Label.new()
	if is_computer:
		hand_sub_lbl.text = "AI - " + ComputerPlayerAI.get_skill_label(resolved_skill)
		hand_sub_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	else:
		hand_sub_lbl.text = "Left-Handed" if hand == 1 else "Right-Handed"
		hand_sub_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	ThemeManager.apply_ui_font(hand_sub_lbl, 12, "semibold")
	sub_hbox.add_child(hand_sub_lbl)

	if is_computer:
		var row_skill_opt := OptionButton.new()
		row_skill_opt.name = "SkillOpt"
		row_skill_opt.focus_mode = Control.FOCUS_ALL
		var selected_skill_idx := 1
		for s_idx in range(ComputerPlayerAI.SKILL_ORDER.size()):
			var sk: String = ComputerPlayerAI.SKILL_ORDER[s_idx]
			row_skill_opt.add_item(ComputerPlayerAI.get_skill_label(sk), s_idx)
			row_skill_opt.set_item_metadata(s_idx, sk)
			if sk == resolved_skill:
				selected_skill_idx = s_idx
		row_skill_opt.selected = selected_skill_idx
		ThemeManager.apply_option_button_style(row_skill_opt, 13, Vector2(132, 44))
		row_skill_opt.item_selected.connect(func(sel_idx):
			var new_sk: String = str(row_skill_opt.get_item_metadata(sel_idx))
			player_data["skill_level"] = new_sk
			hand_sub_lbl.text = "AI - " + ComputerPlayerAI.get_skill_label(new_sk)
		)
		row.add_child(row_skill_opt)

	var player_tee_opt := OptionButton.new()
	player_tee_opt.name = "PlayerTeeOpt"
	player_tee_opt.focus_mode = Control.FOCUS_ALL
	player_tee_opt.set_meta("player_data", player_data)
	player_tee_options.append(player_tee_opt)
	for t_idx in range(current_course_tees.size()):
		player_tee_opt.add_item(current_course_tees[t_idx], t_idx)
		player_tee_opt.set_item_icon(t_idx, _create_tee_swatch_icon(current_course_tees[t_idx]))
	player_tee_opt.selected = 0
	for t_idx in range(player_tee_opt.item_count):
		if player_tee_opt.get_item_text(t_idx).to_lower() == resolved_tee.to_lower():
			player_tee_opt.selected = t_idx
			break
	ThemeManager.apply_option_button_style(player_tee_opt, 14, Vector2(124, 44))
	player_tee_opt.item_selected.connect(func(sel_idx):
		player_data["tee"] = player_tee_opt.get_item_text(sel_idx)
		_update_spotlight_and_footer()
	)
	row.add_child(player_tee_opt)

	var remove_btn := Button.new()
	remove_btn.name = "RemovePlayerBtn"
	remove_btn.text = ""
	remove_btn.tooltip_text = "Remove " + p_name
	remove_btn.focus_mode = Control.FOCUS_ALL
	remove_btn.custom_minimum_size = Vector2(44, 44)
	_apply_danger_icon_button_style(remove_btn, 18)
	remove_btn.pressed.connect(func():
		players_to_add.erase(player_data)
		player_tee_options.erase(player_tee_opt)
		slot_card.queue_free()
		_update_start_button()
		_update_spotlight_and_footer()
	)
	row.add_child(remove_btn)

	player_list_vbox.add_child(slot_card)
	_update_start_button()
	_update_spotlight_and_footer()


func _update_start_button() -> void:
	var has_course = not course_list.get_selected_items().is_empty()
	start_button.disabled = players_to_add.is_empty() or not has_course
	if preview_button != null:
		preview_button.disabled = not has_course
	if _roster_count_pill != null:
		var cnt := players_to_add.size()
		_roster_count_pill.set_status("%d / 4 GOLFERS" % cnt, ThemeManager.COLOR_ACCENT_EMERALD if cnt > 0 else ThemeManager.COLOR_ACCENT_CRIMSON, cnt > 0, "users_group", true)
	if _turn_order_panel != null:
		_turn_order_panel.visible = players_to_add.size() > 1


func _on_preview_pressed() -> void:
	var selected_items = course_list.get_selected_items()
	if selected_items.is_empty():
		return

	var selected_idx = selected_items[0]
	var course_data = course_list.get_item_metadata(selected_idx)
	_open_preview_for_course(course_data)


func _open_preview_for_course(course_data: Dictionary) -> void:
	var config_path = course_data.get("config_path", "")
	var scene_path = course_data.get("scene_path", "")

	var dialog_scene = load("res://UI/CoursePreviewDialog/course_preview_dialog.tscn")
	if dialog_scene != null:
		var dialog = dialog_scene.instantiate()
		add_child(dialog)
		dialog.setup(config_path, scene_path)


func _scan_available_courses() -> void:
	var prev_config_path := ""
	var prev_sel := course_list.get_selected_items()
	if not prev_sel.is_empty():
		var prev_meta = course_list.get_item_metadata(prev_sel[0])
		if prev_meta is Dictionary:
			prev_config_path = str(prev_meta.get("config_path", ""))

	course_list.clear()
	available_courses.clear()

	var validated: Array[Dictionary] = []
	_scan_dir("user://courses", validated)
	validated.sort_custom(func(a, b): return str(a.get("title", "")).nocasecmp_to(str(b.get("title", ""))) < 0)

	var query := _search_query.strip_edges().to_lower()
	for course in validated:
		var is_custom: bool = bool(course.get("is_custom", false))
		var is_osm: bool = bool(course.get("is_osm", false)) or str(course.get("config_path", "")).begins_with("user://courses/")
		if active_course_tab == "Real" and is_custom:
			continue
		elif active_course_tab == "Custom" and not is_custom:
			continue
		elif active_course_tab == "OSM" and (is_custom or not is_osm):
			continue

		if not query.is_empty():
			var title_str := str(course.get("title", "")).to_lower()
			var loc_str := str(course.get("location", "")).to_lower()
			var dir_str := str(course.get("dir_name", "")).to_lower()
			if not title_str.contains(query) and not loc_str.contains(query) and not dir_str.contains(query):
				continue

		var item_idx = course_list.get_item_count()
		course_list.add_item(course["title"])
		course_list.set_item_metadata(item_idx, course)
		available_courses.append(course)

	_rebuild_course_browser_cards()

	if course_list.get_item_count() > 0:
		var target_idx := 0
		if not prev_config_path.is_empty():
			for i in range(course_list.get_item_count()):
				var m = course_list.get_item_metadata(i)
				if m is Dictionary and str(m.get("config_path", "")) == prev_config_path:
					target_idx = i
					break
		_select_course_index(target_idx)
	else:
		_update_start_button()
		_update_spotlight_and_footer()


func _select_course_index(idx: int) -> void:
	if idx < 0 or idx >= course_list.get_item_count():
		return
	course_list.select(idx)
	_sync_card_selection_from_index(idx)
	_update_start_button()
	_update_course_length_options(idx)
	_update_spotlight_and_footer()


func _rebuild_course_browser_cards() -> void:
	if _course_cards_vbox == null:
		return
	for child in _course_cards_vbox.get_children():
		child.queue_free()
	_course_card_buttons.clear()

	if available_courses.is_empty():
		if _empty_courses_lbl != null:
			_empty_courses_lbl.visible = true
		return
	if _empty_courses_lbl != null:
		_empty_courses_lbl.visible = false

	for i in range(available_courses.size()):
		var course := available_courses[i]
		var card_btn := _create_course_card(course, i)
		_course_cards_vbox.add_child(card_btn)
		_course_card_buttons.append(card_btn)

	_UIMotion.stagger_children(_course_cards_vbox, 0.025, 10)


func _create_course_card(course: Dictionary, idx: int) -> Button:
	var card := Button.new()
	card.name = "CourseCard_" + str(idx)
	card.text = ""
	card.focus_mode = Control.FOCUS_ALL
	card.custom_minimum_size = Vector2(0, 108)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.clip_contents = true
	card.set_meta("course_idx", idx)
	card.pressed.connect(func(): _select_course_index(idx))
	_UIMotion.bind_card_hover(card, 1.012)

	var outer_hbox := HBoxContainer.new()
	outer_hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer_hbox.add_theme_constant_override("separation", 12)
	outer_hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(outer_hbox)

	# Left selection indicator bar
	var accent_strip := ColorRect.new()
	accent_strip.name = "AccentStrip"
	accent_strip.custom_minimum_size = Vector2(4, 0)
	accent_strip.color = Color(0.58, 0.64, 0.72, 0.25)
	accent_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_hbox.add_child(accent_strip)

	# Thumbnail container (140x92)
	var thumb_pad := MarginContainer.new()
	thumb_pad.add_theme_constant_override("margin_top", 8)
	thumb_pad.add_theme_constant_override("margin_bottom", 8)
	thumb_pad.mouse_filter = Control.MOUSE_FILTER_PASS
	outer_hbox.add_child(thumb_pad)

	var thumb_frame := PanelContainer.new()
	thumb_frame.custom_minimum_size = Vector2(138, 90)
	thumb_frame.clip_contents = true
	thumb_frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	thumb_frame.mouse_filter = Control.MOUSE_FILTER_PASS
	var tf_style := StyleBoxFlat.new()
	tf_style.bg_color = Color("#070C12")
	tf_style.border_color = ThemeManager.COLOR_BORDER_SUBTLE
	tf_style.set_border_width_all(1)
	tf_style.set_corner_radius_all(8)
	thumb_frame.add_theme_stylebox_override("panel", tf_style)
	thumb_pad.add_child(thumb_frame)

	var thumb_rect := TextureRect.new()
	thumb_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb_rect.mouse_filter = Control.MOUSE_FILTER_PASS
	thumb_rect.texture = _get_course_thumbnail(course)
	thumb_frame.add_child(thumb_rect)

	var thumb_scrim := TextureRect.new()
	thumb_scrim.texture = ThemeManager.create_vertical_scrim_texture(0.05, 0.20, 0.60)
	thumb_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	thumb_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb_frame.add_child(thumb_scrim)

	# Middle Metadata
	var info_margin := MarginContainer.new()
	info_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_margin.add_theme_constant_override("margin_top", 10)
	info_margin.add_theme_constant_override("margin_bottom", 10)
	info_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	outer_hbox.add_child(info_margin)

	var info_vbox := VBoxContainer.new()
	info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	info_vbox.add_theme_constant_override("separation", 6)
	info_vbox.mouse_filter = Control.MOUSE_FILTER_PASS
	info_margin.add_child(info_vbox)

	var title_lbl := Label.new()
	title_lbl.text = str(course.get("title", "Course"))
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	ThemeManager.apply_display_font(title_lbl, 22, "bold")
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	info_vbox.add_child(title_lbl)

	var meta := _get_course_meta_summary(course)
	var badges_hbox := HBoxContainer.new()
	badges_hbox.add_theme_constant_override("separation", 8)
	badges_hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	info_vbox.add_child(badges_hbox)

	var is_custom := bool(course.get("is_custom", false))
	var badge_text := "CUSTOM" if is_custom else "OSM WORLD"
	var badge_col := ThemeManager.COLOR_ACCENT_GOLD if is_custom else ThemeManager.COLOR_ACCENT_CYAN
	var type_pill := _make_inline_chip(badge_text, badge_col, false)
	badges_hbox.add_child(type_pill)

	var holes_pill := _make_inline_chip("%dH" % int(meta.get("holes", 18)), ThemeManager.COLOR_ACCENT_EMERALD, true)
	badges_hbox.add_child(holes_pill)

	var par_pill := _make_inline_chip("PAR %d" % int(meta.get("par", 72)), Color("#CBD5E1"), true)
	badges_hbox.add_child(par_pill)

	if int(meta.get("yards", 0)) > 0:
		var yds_pill := _make_inline_chip("%d YDS" % int(meta.get("yards", 0)), Color("#94A3B8"), true)
		badges_hbox.add_child(yds_pill)

	# Right Quick Actions
	var act_margin := MarginContainer.new()
	act_margin.add_theme_constant_override("margin_right", 12)
	act_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	outer_hbox.add_child(act_margin)

	var act_hbox := HBoxContainer.new()
	act_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	act_hbox.add_theme_constant_override("separation", 6)
	act_hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	act_margin.add_child(act_hbox)

	var q_preview := Button.new()
	q_preview.text = ""
	q_preview.tooltip_text = "Preview Course"
	q_preview.focus_mode = Control.FOCUS_ALL
	q_preview.custom_minimum_size = Vector2(40, 40)
	q_preview.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_icon_button_style(q_preview, 8, 8)
	_UIIcons.apply_button_icon(q_preview, "eye", 16, ThemeManager.COLOR_ACCENT_CYAN)
	q_preview.pressed.connect(func():
		_select_course_index(idx)
		_open_preview_for_course(course)
	)
	act_hbox.add_child(q_preview)

	var cfg_dir := str(course.get("config_path", "")).get_base_dir()
	if cfg_dir.begins_with("user://courses/"):
		var q_del := Button.new()
		q_del.text = ""
		q_del.tooltip_text = "Delete Course"
		q_del.focus_mode = Control.FOCUS_ALL
		q_del.custom_minimum_size = Vector2(40, 40)
		q_del.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_apply_danger_icon_button_style(q_del, 16)
		q_del.pressed.connect(func():
			_select_course_index(idx)
			_on_delete_course_pressed()
		)
		act_hbox.add_child(q_del)

	_apply_course_card_visual(card, false)
	return card


func _make_inline_chip(text_val: String, accent: Color, use_mono: bool) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_PASS
	var st := StyleBoxFlat.new()
	st.bg_color = Color(accent.r, accent.g, accent.b, 0.14)
	st.border_color = Color(accent.r, accent.g, accent.b, 0.42)
	st.set_border_width_all(1)
	st.set_corner_radius_all(6)
	st.content_margin_left = 7
	st.content_margin_right = 7
	st.content_margin_top = 2
	st.content_margin_bottom = 2
	chip.add_theme_stylebox_override("panel", st)

	var lbl := Label.new()
	lbl.text = text_val
	lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	if use_mono:
		ThemeManager.apply_mono_font(lbl, 11, "bold")
	else:
		ThemeManager.apply_ui_font(lbl, 11, "bold")
	lbl.add_theme_color_override("font_color", accent.lightened(0.25))
	chip.add_child(lbl)
	return chip


func _apply_course_card_visual(card: Button, is_selected: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.08, 0.16, 0.17, 0.96) if is_selected else ThemeManager.COLOR_SURFACE_CARD
	n.border_color = ThemeManager.COLOR_ACCENT_EMERALD if is_selected else ThemeManager.COLOR_BORDER_SUBTLE
	n.set_border_width_all(2 if is_selected else 1)
	n.set_corner_radius_all(12)
	n.shadow_color = Color(0.06, 0.72, 0.50, 0.25) if is_selected else Color(0, 0, 0, 0.28)
	n.shadow_size = 10 if is_selected else 6

	var h := n.duplicate()
	h.bg_color = ThemeManager.COLOR_SURFACE_CARD_HOVER
	h.border_color = ThemeManager.COLOR_ACCENT_EMERALD_HOVER if is_selected else ThemeManager.COLOR_ACCENT_CYAN

	var p := h.duplicate()
	p.bg_color = ThemeManager.COLOR_SURFACE_RECESSED

	var f := h.duplicate()
	f.border_color = ThemeManager.COLOR_BORDER_FOCUS
	f.set_border_width_all(2)

	card.add_theme_stylebox_override("normal", n)
	card.add_theme_stylebox_override("hover", h)
	card.add_theme_stylebox_override("pressed", p)
	card.add_theme_stylebox_override("focus", f)

	var strip := card.find_child("AccentStrip", true, false) as ColorRect
	if strip != null:
		strip.color = ThemeManager.COLOR_ACCENT_EMERALD if is_selected else Color(0.58, 0.64, 0.72, 0.20)


func _sync_card_selection_from_index(idx: int) -> void:
	for i in range(_course_card_buttons.size()):
		var btn := _course_card_buttons[i]
		if is_instance_valid(btn):
			_apply_course_card_visual(btn, i == idx)


func _decode_course_image_bytes(bytes: PackedByteArray) -> Image:
	if bytes.size() < 12:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes[0] == 0x89 and bytes[1] == 0x50:
		err = img.load_png_from_buffer(bytes)
	elif bytes[0] == 0x52 and bytes[1] == 0x49:
		err = img.load_webp_from_buffer(bytes)
	return img if err == OK else null


func _get_course_thumbnail(course: Dictionary) -> Texture2D:
	var cfg_path := str(course.get("config_path", ""))
	if _course_thumb_cache.has(cfg_path):
		return _course_thumb_cache[cfg_path]
	var course_dir := cfg_path.get_base_dir()
	var photo_path := course_dir.path_join("course_photo.jpg")
	if FileAccess.file_exists(photo_path):
		var img := _decode_course_image_bytes(FileAccess.get_file_as_bytes(photo_path))
		if img != null and not img.is_empty():
			var tex := ImageTexture.create_from_image(img)
			_course_thumb_cache[cfg_path] = tex
			return tex
	var generic_path := "res://UI/Assets/generic_course_photo.jpg"
	if ResourceLoader.exists(generic_path):
		var fb: Texture2D = load(generic_path)
		_course_thumb_cache[cfg_path] = fb
		return fb
	var fallback_path := "res://assets/images/menu/airways_small.png" if not bool(course.get("is_custom", false)) else "res://assets/images/menu/range_small.png"
	var fb2: Texture2D = load(fallback_path) if ResourceLoader.exists(fallback_path) else null
	_course_thumb_cache[cfg_path] = fb2
	return fb2


func _get_course_meta_summary(course: Dictionary) -> Dictionary:
	var cfg_path := str(course.get("config_path", ""))
	if _course_meta_cache.has(cfg_path):
		return _course_meta_cache[cfg_path]
	var res := {"holes": 18, "par": 72, "yards": 0}
	var f := FileAccess.open(cfg_path, FileAccess.READ)
	if f != null:
		var parsed = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			var holes: Dictionary = parsed.get("Hole Info", {})
			res["holes"] = holes.size()
			var total_par := 0
			var total_m := 0.0
			for h in holes.values():
				if h is Dictionary:
					total_par += int(h.get("Par", 4))
					var pin = h.get("Hole Location", [0.0, 0.0])
					var tees = h.get("Tee Boxes", {})
					if pin is Array and pin.size() >= 2 and tees is Dictionary and not tees.is_empty():
						var tee_key := "Blue" if tees.has("Blue") else str(tees.keys()[0])
						var t_arr = tees[tee_key]
						if t_arr is Array and t_arr.size() >= 2:
							total_m += Vector2(float(t_arr[0]), float(t_arr[1])).distance_to(Vector2(float(pin[0]), float(pin[1])))
			if total_par > 0:
				res["par"] = total_par
			if total_m > 0.0:
				res["yards"] = int(round(total_m * 1.09361))
	_course_meta_cache[cfg_path] = res
	return res


func _update_spotlight_and_footer() -> void:
	var selected_items := course_list.get_selected_items()
	if selected_items.is_empty():
		if _spotlight_title_lbl != null:
			_spotlight_title_lbl.text = "No Course Selected"
		if _spotlight_meta_lbl != null:
			_spotlight_meta_lbl.text = "Choose a course on the left to begin"
		if _spotlight_delete_btn != null:
			_spotlight_delete_btn.visible = false
		if _footer_summary_lbl != null:
			_footer_summary_lbl.text = "%d Golfer(s)  |  %s  |  %s" % [players_to_add.size(), selected_game_mode, selected_length]
		return

	var course_data = course_list.get_item_metadata(selected_items[0])
	if not (course_data is Dictionary):
		return
	var title := str(course_data.get("title", "Course"))
	var meta := _get_course_meta_summary(course_data)
	var cfg_dir := str(course_data.get("config_path", "")).get_base_dir()

	if _spotlight_title_lbl != null:
		_spotlight_title_lbl.text = title
	if _spotlight_meta_lbl != null:
		var yds_str := "%d YDS  |  " % int(meta.get("yards", 0)) if int(meta.get("yards", 0)) > 0 else ""
		_spotlight_meta_lbl.text = "%d HOLES  |  PAR %d  |  %s%d TEES" % [
			int(meta.get("holes", 18)),
			int(meta.get("par", 72)),
			yds_str,
			current_course_tees.size()
		]
	if _spotlight_delete_btn != null:
		_spotlight_delete_btn.visible = cfg_dir.begins_with("user://courses/")
	if _footer_summary_lbl != null:
		_footer_summary_lbl.text = "%s  |  %d Golfer(s)  |  %s  |  %s" % [
			title,
			players_to_add.size(),
			selected_game_mode,
			selected_length
		]


func _create_tab_selector() -> HBoxContainer:
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)

	_filter_pills = _UITabPills.new()
	_filter_pills.set_accent_color(ThemeManager.COLOR_ACCENT_EMERALD)
	_filter_pills.set_tabs([
		{"id": "All", "label": "All"},
		{"id": "Real", "label": "Real Courses"},
		{"id": "Custom", "label": "Custom Courses"},
		{"id": "OSM", "label": "OSM World"},
	], active_course_tab)
	_filter_pills.tab_selected.connect(func(tab_id: String): _switch_course_tab(tab_id))
	hbox.add_child(_filter_pills)

	# Preserve compatibility aliases for existing callers/tests
	real_tab_btn = _filter_pills.get_tab_button("Real")
	custom_tab_btn = _filter_pills.get_tab_button("Custom")

	return hbox


func _on_search_text_changed(new_text: String) -> void:
	_search_query = new_text
	_scan_available_courses()


func _switch_course_tab(tab: String) -> void:
	active_course_tab = tab
	if _filter_pills != null:
		_filter_pills.select_tab(tab, false)
	_scan_available_courses()


func _on_create_custom_pressed() -> void:
	var dialog_scene = load("res://UI/CustomCourseCreator/custom_course_creator.tscn")
	if dialog_scene != null:
		var dialog = dialog_scene.instantiate()
		add_child(dialog)
		dialog.course_created.connect(func(_new_course):
			_switch_course_tab("Custom")
		)


func _scan_dir(dir_path: String, validated: Array[Dictionary]) -> void:
	var path_to_scan = dir_path
	if not DirAccess.dir_exists_absolute(path_to_scan):
		var global_dir = ProjectSettings.globalize_path(dir_path)
		if DirAccess.dir_exists_absolute(global_dir):
			path_to_scan = global_dir
		else:
			return
	var dir_names := DirAccess.get_directories_at(path_to_scan)
	if dir_names.is_empty() and path_to_scan == dir_path:
		var global_dir = ProjectSettings.globalize_path(dir_path)
		if DirAccess.dir_exists_absolute(global_dir):
			dir_names = DirAccess.get_directories_at(global_dir)
			if not dir_names.is_empty():
				path_to_scan = global_dir

	for dir_name in dir_names:
		if not dir_name.begins_with("."):
			var lower_name = dir_name.to_lower()
			if lower_name == "airways" or lower_name == "dragonfly" or lower_name == "dragon_fly":
				continue
			var result: Dictionary = CourseValidator.validate(path_to_scan, dir_name)
			if not result.is_empty():
				result["dir_name"] = dir_name
				validated.append(result)


func _select_course_by_name(target_name: String) -> void:
	if target_name.is_empty():
		return
	for i in range(course_list.get_item_count()):
		var item_text = course_list.get_item_text(i)
		var meta = course_list.get_item_metadata(i)
		var meta_title = meta.get("title", "") if typeof(meta) == TYPE_DICTIONARY else ""
		if item_text.nocasecmp_to(target_name) == 0 or meta_title.nocasecmp_to(target_name) == 0:
			_select_course_index(i)
			break


func _on_delete_course_pressed() -> void:
	var selected_items = course_list.get_selected_items()
	if selected_items.is_empty():
		push_warning("[CoursePlaySetup] No course selected to delete.")
		return

	var selected_idx = selected_items[0]
	var course_data = course_list.get_item_metadata(selected_idx)
	var config_path: String = course_data.get("config_path", "")
	var course_dir: String = config_path.get_base_dir()

	if not course_dir.begins_with("user://courses/"):
		push_warning("[CoursePlaySetup] Cannot delete built-in course: " + course_dir)
		return

	var course_title: String = course_data.get("title", course_dir)
	_UIModalFrame.confirm(
		self,
		"DELETE COURSE",
		"Are you sure you want to permanently delete '%s'?\nThis cannot be undone." % course_title,
		"Delete Course",
		true,
		func(): _confirm_delete_course(course_dir, course_title),
		"Keep Course"
	)


func _confirm_delete_course(course_dir: String, course_title: String) -> void:
	_delete_course_dir(course_dir)
	print("[CoursePlaySetup] Deleted course '" + course_title + "' at: " + course_dir)
	_UIToast.show_toast(self, "Deleted '%s'" % course_title, "info")
	_scan_available_courses()


func _delete_course_dir(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var files := DirAccess.get_files_at(dir_path)
	for f in files:
		DirAccess.remove_absolute(dir_path.path_join(f))
	var subdirs := DirAccess.get_directories_at(dir_path)
	for d in subdirs:
		_delete_course_dir(dir_path.path_join(d))
	DirAccess.remove_absolute(dir_path)


func _on_start_pressed() -> void:
	var selected_items = course_list.get_selected_items()
	if selected_items.is_empty():
		return

	var selected_idx = selected_items[0]
	var course_data = course_list.get_item_metadata(selected_idx)

	var scene_path = course_data.get("scene_path", "")
	var config_path = course_data.get("config_path", "")

	var file = FileAccess.open(config_path, FileAccess.READ)
	if file == null:
		push_error("[CoursePlaySetup] Failed to read course config JSON: " + config_path)
		return

	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("[CoursePlaySetup] Invalid course JSON: " + config_path)
		return

	var is_practice := (selected_game_mode == "On-Course Practice")
	if GlobalSettings != null:
		GlobalSettings.practice_mode_primed = is_practice
		if GlobalSettings.range_settings != null and GlobalSettings.range_settings.turn_order_mode != null:
			GlobalSettings.range_settings.turn_order_mode.set_value(selected_turn_order)
		GlobalSettings.start_round_wind(true)
	var effective_mode := "Standard" if is_practice else selected_game_mode
	var mp_mgr = get_node("/root/MultiplayerManager")
	mp_mgr.setup_game(players_to_add, parsed, scene_path, config_path, selected_length, effective_mode, team_assignments, selected_turn_order)
	mp_mgr.practice_mode_active = is_practice
	mp_mgr.start_hole()

	if has_node("/root/LaunchMonitorManager"):
		var lm = get_node("/root/LaunchMonitorManager")
		if lm != null and lm.has_method("set_ready"):
			lm.call("set_ready")

	SceneManager.load_course(scene_path, config_path)


func _create_game_mode_selector() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "GameModePanel"
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	vbox.add_child(hbox)

	var lbl := Label.new()
	lbl.text = "GAME MODE"
	ThemeManager.apply_display_font(lbl, 18, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	var seg_hbox := HBoxContainer.new()
	seg_hbox.add_theme_constant_override("separation", 4)
	seg_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(seg_hbox)

	mode_std_btn = _make_setting_pill("Standard", "flag_pin")
	mode_scramble_btn = _make_setting_pill("Scramble", "users_group")
	mode_2v2_btn = _make_setting_pill("2v2 Scramble", "swords")
	mode_skins_btn = _make_setting_pill("Skins", "trophy")
	mode_closest_btn = _make_setting_pill("Closest to Pin", "target_reticle")
	mode_practice_btn = _make_setting_pill("On-Course Practice", "target_reticle")

	for b in [mode_std_btn, mode_scramble_btn, mode_2v2_btn, mode_skins_btn, mode_closest_btn, mode_practice_btn]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg_hbox.add_child(b)

	mode_desc_lbl = Label.new()
	mode_desc_lbl.visible = false
	vbox.add_child(mode_desc_lbl)

	mode_std_btn.pressed.connect(func(): _select_game_mode("Standard"))
	mode_scramble_btn.pressed.connect(func(): _select_game_mode("Scramble"))
	mode_2v2_btn.pressed.connect(func(): _select_game_mode("2v2 Scramble"))
	mode_skins_btn.pressed.connect(func(): _select_game_mode("Skins"))
	mode_closest_btn.pressed.connect(func(): _select_game_mode("Closest to Pin"))
	mode_practice_btn.pressed.connect(func(): _select_game_mode("On-Course Practice"))

	_select_game_mode("Standard")
	return panel


func _update_match_rules_summary_label() -> void:
	if _match_rules_btn == null:
		return
	var arrow := "▾" if (_match_rules_drawer != null and _match_rules_drawer.visible) else "▸"
	var wind_txt := "Wind ON" if (wind_on_btn != null and wind_on_btn.get_meta("active", false)) else "Wind OFF"
	_match_rules_btn.text = "Match Rules  •  %s  •  %s  %s" % [selected_game_mode, wind_txt, arrow]


func _make_setting_pill(label_text: String, icon_id: String = "") -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size = Vector2(0, 42)
	ThemeManager.apply_ui_font(btn, 13, "semibold")
	if not icon_id.is_empty():
		_UIIcons.apply_button_icon(btn, icon_id, 14, ThemeManager.COLOR_TEXT_SECONDARY)
	return btn


func _select_game_mode(mode_name: String) -> void:
	selected_game_mode = mode_name
	_style_seg_button(mode_std_btn, "left", selected_game_mode == "Standard")
	_style_seg_button(mode_scramble_btn, "middle", selected_game_mode == "Scramble")
	_style_seg_button(mode_2v2_btn, "middle", selected_game_mode == "2v2 Scramble")
	_style_seg_button(mode_skins_btn, "middle", selected_game_mode == "Skins")
	_style_seg_button(mode_closest_btn, "middle", selected_game_mode == "Closest to Pin")
	if mode_practice_btn != null:
		_style_seg_button(mode_practice_btn, "right", selected_game_mode == "On-Course Practice")
	if _quick_round_btn != null and _quick_practice_btn != null:
		_style_seg_button(_quick_round_btn, "left", selected_game_mode != "On-Course Practice")
		_style_seg_button(_quick_practice_btn, "right", selected_game_mode == "On-Course Practice")
	if start_button != null:
		start_button.text = "START PRACTICE" if selected_game_mode == "On-Course Practice" else "PLAY COURSE"

	match selected_game_mode:
		"Standard":
			mode_desc_lbl.text = "Standard: Traditional stroke play. Everyone plays their own ball from tee to hole."
		"Scramble":
			mode_desc_lbl.text = "Scramble: Everyone hits the ball and then the closest to the hole is where everyone hits the next shot from."
		"2v2 Scramble":
			mode_desc_lbl.text = "2v2 Scramble: Group makes 2 teams (Team 1 vs Team 2). Scramble works off your teammate's shot."
		"Skins":
			mode_desc_lbl.text = "Skins: Each hole is worth 1 Skin for the lowest score. Ties carry over to the next hole!"
		"Closest to Pin":
			mode_desc_lbl.text = "Closest to Pin: Each player takes one shot per hole. Whoever is closest to the pin gets 1 point, and everyone else gets 0."
		"On-Course Practice":
			mode_desc_lbl.text = "On-Course Practice: Drop balls anywhere on any hole to dial in approach shots and putting."
	_update_match_rules_summary_label()
	_update_spotlight_and_footer()


func _create_length_selector() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "HoleLengthPanel"
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	panel.add_child(hbox)

	var lbl := Label.new()
	lbl.text = "HOLES"
	ThemeManager.apply_display_font(lbl, 17, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	# Keep seg_hbox -> hbox -> length_panel nesting preserved for test_course_play_setup_ui.gd
	var seg_hbox := HBoxContainer.new()
	seg_hbox.add_theme_constant_override("separation", 2)
	seg_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(seg_hbox)

	front_9_btn = Button.new()
	front_9_btn.text = "Front 9"
	front_9_btn.focus_mode = Control.FOCUS_ALL
	front_9_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	front_9_btn.custom_minimum_size = Vector2(70, 42)
	seg_hbox.add_child(front_9_btn)

	back_9_btn = Button.new()
	back_9_btn.text = "Back 9"
	back_9_btn.focus_mode = Control.FOCUS_ALL
	back_9_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_9_btn.custom_minimum_size = Vector2(70, 42)
	seg_hbox.add_child(back_9_btn)

	extra_holes_btn = Button.new()
	extra_holes_btn.text = "Extra Holes"
	extra_holes_btn.focus_mode = Control.FOCUS_ALL
	extra_holes_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra_holes_btn.custom_minimum_size = Vector2(82, 42)
	seg_hbox.add_child(extra_holes_btn)

	front_9_btn.pressed.connect(func(): _toggle_length("Front 9"))
	back_9_btn.pressed.connect(func(): _toggle_length("Back 9"))
	extra_holes_btn.pressed.connect(func(): _toggle_length("Extra Holes"))

	_update_length_button_styles()
	return panel


func _create_turn_order_selector() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "TurnOrderPanel"
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	vbox.add_child(hbox)

	var lbl := Label.new()
	lbl.text = "TURN ORDER"
	ThemeManager.apply_display_font(lbl, 18, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	var seg_hbox := HBoxContainer.new()
	seg_hbox.add_theme_constant_override("separation", 4)
	seg_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(seg_hbox)

	turn_stay_up_btn = _make_setting_pill("Stay Up")
	turn_stay_up_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seg_hbox.add_child(turn_stay_up_btn)

	turn_classic_btn = _make_setting_pill("Classic")
	turn_classic_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seg_hbox.add_child(turn_classic_btn)

	turn_full_hole_btn = _make_setting_pill("Full Hole")
	turn_full_hole_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seg_hbox.add_child(turn_full_hole_btn)

	turn_desc_lbl = Label.new()
	turn_desc_lbl.visible = false
	vbox.add_child(turn_desc_lbl)

	turn_stay_up_btn.pressed.connect(func(): _select_turn_order("Stay Up"))
	turn_classic_btn.pressed.connect(func(): _select_turn_order("Classic"))
	turn_full_hole_btn.pressed.connect(func(): _select_turn_order("Full Hole"))

	var initial_mode = "Stay Up"
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.turn_order_mode != null:
		initial_mode = GlobalSettings.range_settings.turn_order_mode.value
	_select_turn_order(initial_mode)
	return panel


func _select_turn_order(mode_name: String) -> void:
	selected_turn_order = mode_name
	_style_seg_button(turn_stay_up_btn, "left", selected_turn_order == "Stay Up")
	_style_seg_button(turn_classic_btn, "middle", selected_turn_order == "Classic")
	_style_seg_button(turn_full_hole_btn, "right", selected_turn_order == "Full Hole")

	match selected_turn_order:
		"Stay Up":
			turn_desc_lbl.text = "Stay Up (Default): All players tee off first (never repeat hit off teebox). The furthest player hits next and stays up to hit again if still furthest or <= 35% of club average (only on green if all on green)."
		"Classic":
			turn_desc_lbl.text = "Classic: Whichever player is currently furthest from the pin always hits next."
		"Full Hole":
			turn_desc_lbl.text = "Full Hole: The player with honors plays their entire hole from tee to cup, followed by the next player."


func _create_quality_selector() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "QualityPanel"
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	vbox.add_child(hbox)

	var lbl := Label.new()
	lbl.text = "GRAPHICS QUALITY"
	ThemeManager.apply_display_font(lbl, 18, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	lbl.tooltip_text = MobilePerformance.get_all_graphics_quality_recommendations_tooltip(MobilePerformance.is_mobile())
	hbox.add_child(lbl)

	var info_btn := Button.new()
	info_btn.name = "GraphicsHardwareInfoButton"
	info_btn.text = "?"
	info_btn.custom_minimum_size = Vector2(30, 30)
	info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_btn.focus_mode = Control.FOCUS_ALL
	info_btn.tooltip_text = MobilePerformance.get_all_graphics_quality_recommendations_tooltip(MobilePerformance.is_mobile()) + "\n\nClick to show or hide hardware details."
	ThemeManager.apply_secondary_button_style(info_btn, 15)
	info_btn.add_theme_font_size_override("font_size", 14)
	info_btn.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	hbox.add_child(info_btn)

	var seg_hbox := HBoxContainer.new()
	seg_hbox.add_theme_constant_override("separation", 4)
	seg_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(seg_hbox)

	quality_low_btn = _make_setting_pill("Low (Fast)")
	quality_low_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quality_low_btn.tooltip_text = MobilePerformance.get_graphics_quality_tooltip("Low")
	seg_hbox.add_child(quality_low_btn)

	quality_med_btn = _make_setting_pill("Medium (PBR)")
	quality_med_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quality_med_btn.tooltip_text = MobilePerformance.get_graphics_quality_tooltip("Medium")
	seg_hbox.add_child(quality_med_btn)

	quality_high_btn = _make_setting_pill("High (Realistic)")
	quality_high_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quality_high_btn.tooltip_text = MobilePerformance.get_graphics_quality_tooltip("High")
	quality_ultra_btn = _make_setting_pill("Ultra (Cinema)")
	quality_ultra_btn.name = "QualityUltraBtn"
	quality_ultra_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quality_ultra_btn.tooltip_text = MobilePerformance.get_graphics_quality_tooltip("Ultra")
	if MobilePerformance.is_mobile():
		quality_high_btn.visible = false
		quality_ultra_btn.visible = false
	else:
		seg_hbox.add_child(quality_high_btn)
		seg_hbox.add_child(quality_ultra_btn)

	quality_desc_lbl = Label.new()
	quality_desc_lbl.visible = false
	quality_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(quality_desc_lbl, 13, "regular")
	quality_desc_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	vbox.add_child(quality_desc_lbl)

	info_btn.pressed.connect(func():
		if is_instance_valid(quality_desc_lbl):
			quality_desc_lbl.visible = not quality_desc_lbl.visible
	)

	quality_low_btn.pressed.connect(func(): _select_quality("Low"))
	quality_med_btn.pressed.connect(func(): _select_quality("Medium"))
	quality_high_btn.pressed.connect(func(): _select_quality("High"))
	quality_ultra_btn.pressed.connect(func(): _select_quality("Ultra"))

	var current_q = "Low"
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("graphics_quality"):
		current_q = GlobalSettings.range_settings.settings["graphics_quality"].value
	if MobilePerformance.is_mobile() and (current_q == "High" or current_q == "Ultra"):
		current_q = "Medium"
	_select_quality(current_q)
	return panel


func _select_quality(q_name: String) -> void:
	if MobilePerformance.is_mobile() and (q_name == "High" or q_name == "Ultra"):
		q_name = "Medium"

	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("graphics_quality"):
		GlobalSettings.range_settings.settings["graphics_quality"].set_value(q_name)
		GlobalSettings.save_settings()

	_style_seg_button(quality_low_btn, "left", q_name == "Low")
	if MobilePerformance.is_mobile():
		_style_seg_button(quality_med_btn, "right", q_name == "Medium")
	else:
		_style_seg_button(quality_med_btn, "middle", q_name == "Medium")
		_style_seg_button(quality_high_btn, "middle", q_name == "High")
		_style_seg_button(quality_ultra_btn, "right", q_name == "Ultra")

	var hw_info := MobilePerformance.get_graphics_quality_hardware_info(q_name)
	var extra_note := ""
	if q_name == "Ultra" and not MobilePerformance.is_mobile() and not MobilePerformance.has_ultra_photoreal_pack():
		extra_note = "\nAsset Pack: Not installed (3.5-5.5 GB) — using built-in Ultra shaders with High fallback for v2 assets."
	quality_desc_lbl.text = "%s: %s\nRecommended: %s%s" % [hw_info["title"], hw_info["visuals"], hw_info["short_hw"], extra_note]


func _create_wind_selector() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "WindPanel"
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	panel.add_child(hbox)

	var lbl := Label.new()
	lbl.text = "WIND"
	ThemeManager.apply_display_font(lbl, 17, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	# Keep seg_hbox -> hbox -> wind_panel nesting preserved for test_course_play_setup_ui.gd
	var seg_hbox := HBoxContainer.new()
	seg_hbox.add_theme_constant_override("separation", 2)
	seg_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(seg_hbox)

	wind_off_btn = Button.new()
	wind_off_btn.text = "Disabled"
	wind_off_btn.focus_mode = Control.FOCUS_ALL
	wind_off_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wind_off_btn.custom_minimum_size = Vector2(72, 42)
	seg_hbox.add_child(wind_off_btn)

	wind_on_btn = Button.new()
	wind_on_btn.text = "Enabled"
	wind_on_btn.focus_mode = Control.FOCUS_ALL
	wind_on_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wind_on_btn.custom_minimum_size = Vector2(72, 42)
	seg_hbox.add_child(wind_on_btn)

	wind_off_btn.pressed.connect(func(): _select_wind(false))
	wind_on_btn.pressed.connect(func(): _select_wind(true))

	var current_wind = false
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("wind_enabled"):
		current_wind = bool(GlobalSettings.range_settings.wind_enabled.value)
	_select_wind(current_wind)
	return panel


func _create_green_speed_selector() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "GreenSpeedPanel"
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	panel.add_child(hbox)

	var lbl := Label.new()
	lbl.text = "GREEN SPEED"
	ThemeManager.apply_display_font(lbl, 17, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = 5.0
	slider.max_value = 16.0
	slider.step = 0.5
	slider.focus_mode = Control.FOCUS_ALL
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("green_speed"):
		slider.value = GlobalSettings.range_settings.green_speed.value
	else:
		slider.value = 10.0
	slider.custom_minimum_size = Vector2(110, 36 if MobilePerformance.is_mobile() else 28)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_slider_style(slider, 36 if MobilePerformance.is_mobile() else 28, 110)
	hbox.add_child(slider)

	var val_lbl := Label.new()
	val_lbl.text = "%.1f" % slider.value
	ThemeManager.apply_mono_font(val_lbl, 16, "bold")
	val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_EMERALD)
	val_lbl.custom_minimum_size = Vector2(44, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(val_lbl)

	slider.value_changed.connect(func(val):
		if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("green_speed"):
			GlobalSettings.range_settings.green_speed.set_value(val)
		val_lbl.text = "%.1f" % val
	)

	hbox.add_child(VSeparator.new())
	var pin_check := CheckBox.new()
	pin_check.text = "Random Pin"
	pin_check.focus_mode = Control.FOCUS_ALL
	ThemeManager.apply_checkbox_style(pin_check)
	ThemeManager.apply_ui_font(pin_check, 14, "semibold")
	pin_check.button_pressed = true
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("random_pin_enabled"):
		pin_check.button_pressed = bool(GlobalSettings.range_settings.random_pin_enabled.value)
	pin_check.toggled.connect(func(on):
		if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("random_pin_enabled"):
			GlobalSettings.range_settings.random_pin_enabled.set_value(on)
			GlobalSettings.save_settings()
	)
	hbox.add_child(pin_check)

	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("green_speed"):
		GlobalSettings.range_settings.green_speed.setting_changed.connect(_on_green_speed_setting_changed.bind(slider, val_lbl))

	return panel


func _on_green_speed_setting_changed(val: float, slider: HSlider, val_lbl: Label) -> void:
	if slider != null and is_instance_valid(slider) and not is_equal_approx(slider.value, val):
		slider.value = val
	if val_lbl != null and is_instance_valid(val_lbl):
		val_lbl.text = "%.1f" % val


func _select_wind(enabled: bool) -> void:
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("wind_enabled"):
		GlobalSettings.range_settings.wind_enabled.set_value(enabled)
		GlobalSettings.save_settings()

	if wind_off_btn != null and wind_on_btn != null:
		_style_seg_button(wind_off_btn, "left", not enabled)
		_style_seg_button(wind_on_btn, "right", enabled)


func _style_seg_button(btn: Button, position: String, active: bool) -> void:
	if btn == null:
		return
	var style := StyleBoxFlat.new()
	if btn.disabled:
		style.bg_color = Color(0.05, 0.07, 0.10, 0.40)
		style.border_color = Color(0.25, 0.30, 0.36, 0.20)
	elif active:
		style.bg_color = ThemeManager.COLOR_ACCENT_EMERALD
		style.border_color = ThemeManager.COLOR_ACCENT_EMERALD_HOVER
	else:
		style.bg_color = ThemeManager.COLOR_SURFACE_RECESSED
		style.border_color = ThemeManager.COLOR_BORDER_SUBTLE

	style.set_border_width_all(1)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6

	if position == "left":
		style.corner_radius_top_left = 8
		style.corner_radius_bottom_left = 8
		style.corner_radius_top_right = 2
		style.corner_radius_bottom_right = 2
	elif position == "right":
		style.corner_radius_top_right = 8
		style.corner_radius_bottom_right = 8
		style.corner_radius_top_left = 2
		style.corner_radius_bottom_left = 2
	else:
		style.set_corner_radius_all(3)

	var hover := style.duplicate()
	if not btn.disabled:
		hover.bg_color = style.bg_color.lightened(0.12)
		hover.border_color = ThemeManager.COLOR_ACCENT_CYAN if not active else Color(1, 1, 1, 0.55)

	var focus := hover.duplicate()
	focus.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus.set_border_width_all(2)

	btn.add_theme_stylebox_override("normal", style)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_stylebox_override("focus", focus)
	btn.add_theme_stylebox_override("disabled", style)

	ThemeManager.apply_ui_font(btn, 13, "bold" if active else "semibold")
	if btn.disabled:
		btn.add_theme_color_override("font_disabled_color", ThemeManager.COLOR_TEXT_DIM)
	elif active:
		var txt_col := Color("#070C12")
		btn.add_theme_color_override("font_color", txt_col)
		btn.add_theme_color_override("font_hover_color", txt_col)
		btn.add_theme_color_override("font_focus_color", txt_col)
		btn.add_theme_color_override("icon_normal_color", txt_col)
		btn.add_theme_color_override("icon_hover_color", txt_col)
	else:
		btn.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
		btn.add_theme_color_override("font_hover_color", ThemeManager.COLOR_TEXT_PRIMARY)
		btn.add_theme_color_override("font_focus_color", ThemeManager.COLOR_TEXT_PRIMARY)
		btn.add_theme_color_override("icon_normal_color", ThemeManager.COLOR_TEXT_MUTED)
		btn.add_theme_color_override("icon_hover_color", ThemeManager.COLOR_TEXT_PRIMARY)


func _get_selected_length_string() -> String:
	var parts: Array[String] = []
	if front_9_selected:
		parts.append("Front 9")
	if back_9_selected and not back_9_btn.disabled:
		parts.append("Back 9")
	if extra_holes_selected and not extra_holes_btn.disabled:
		parts.append("Extra Holes")
	if parts.is_empty():
		parts.append("Front 9")
	return ", ".join(parts)


func _update_length_button_styles() -> void:
	selected_length = _get_selected_length_string()
	if front_9_btn != null and is_instance_valid(front_9_btn):
		_style_seg_button(front_9_btn, "left", front_9_selected)
	if back_9_btn != null and is_instance_valid(back_9_btn):
		_style_seg_button(back_9_btn, "middle", back_9_selected and not back_9_btn.disabled)
	if extra_holes_btn != null and is_instance_valid(extra_holes_btn):
		_style_seg_button(extra_holes_btn, "right", extra_holes_selected and not extra_holes_btn.disabled)
	_update_spotlight_and_footer()


func _toggle_length(segment: String) -> void:
	if segment == "Front 9":
		if front_9_selected:
			var can_deselect = (back_9_selected and not back_9_btn.disabled) or (extra_holes_selected and not extra_holes_btn.disabled)
			if can_deselect:
				front_9_selected = false
		else:
			front_9_selected = true
	elif segment == "Back 9":
		if back_9_btn.disabled:
			return
		if back_9_selected:
			var can_deselect = front_9_selected or (extra_holes_selected and not extra_holes_btn.disabled)
			if can_deselect:
				back_9_selected = false
		else:
			back_9_selected = true
	elif segment == "Extra Holes":
		if extra_holes_btn.disabled:
			return
		if extra_holes_selected:
			var can_deselect = front_9_selected or (back_9_selected and not back_9_btn.disabled)
			if can_deselect:
				extra_holes_selected = false
		else:
			extra_holes_selected = true

	_update_length_button_styles()


func _update_course_length_options(idx: int) -> void:
	if back_9_btn == null or not is_instance_valid(back_9_btn):
		return
	if extra_holes_btn == null or not is_instance_valid(extra_holes_btn):
		return
	var course_data = course_list.get_item_metadata(idx)
	if course_data == null:
		return
	var config_path: String = course_data.get("config_path", "")
	var file = FileAccess.open(config_path, FileAccess.READ)
	if file != null:
		var parsed = JSON.parse_string(file.get_as_text())
		if typeof(parsed) == TYPE_DICTIONARY:
			var holes = parsed.get("Hole Info", {})
			var num_holes = holes.keys().size()
			var has_extra = false
			var max_hole_num = 0
			for h_id in holes.keys():
				var h_num = MultiplayerManager.get_hole_number_from_id(str(h_id))
				if h_num > max_hole_num:
					max_hole_num = h_num
				if h_num >= 19:
					has_extra = true
			if num_holes > 18 or max_hole_num >= 19:
				has_extra = true

			if num_holes < 10 and max_hole_num < 10:
				back_9_btn.disabled = true
				back_9_selected = false
				extra_holes_btn.disabled = true
				extra_holes_selected = false
				front_9_selected = true
			elif num_holes < 18 and max_hole_num < 18 and not has_extra:
				back_9_btn.disabled = false
				extra_holes_btn.disabled = true
				extra_holes_selected = false
				front_9_selected = true
				back_9_selected = false
			else:
				back_9_btn.disabled = false
				front_9_selected = true
				back_9_selected = true
				extra_holes_selected = false
				extra_holes_btn.disabled = not has_extra

			_update_length_button_styles()

			var course_info = parsed.get("Course Info", {})
			var tees_raw = course_info.get("Tee Colors", [])
			var detected_tees: Array[String] = []
			if tees_raw is Array:
				for tc in tees_raw:
					var tc_str = str(tc).strip_edges()
					if not tc_str.is_empty() and not detected_tees.has(tc_str):
						detected_tees.append(tc_str)
			if detected_tees.is_empty():
				for h in holes.values():
					if h is Dictionary and h.has("Tee Boxes"):
						for k in h["Tee Boxes"].keys():
							var k_str = str(k).strip_edges()
							if not k_str.is_empty() and not detected_tees.has(k_str):
								detected_tees.append(k_str)
			if not detected_tees.is_empty():
				current_course_tees = detected_tees
			else:
				current_course_tees = ["Blue", "Red", "White", "Black", "Gold"]
			_refresh_tee_dropdowns()


func _refresh_tee_dropdowns() -> void:
	if add_row_tee_opt != null and is_instance_valid(add_row_tee_opt):
		var prev_sel = add_row_tee_opt.get_item_text(add_row_tee_opt.selected) if add_row_tee_opt.selected >= 0 else ""
		add_row_tee_opt.clear()
		for i in range(current_course_tees.size()):
			add_row_tee_opt.add_item(current_course_tees[i], i)
			add_row_tee_opt.set_item_icon(i, _create_tee_swatch_icon(current_course_tees[i]))
		var found = false
		for i in range(add_row_tee_opt.item_count):
			if add_row_tee_opt.get_item_text(i).to_lower() == prev_sel.to_lower():
				add_row_tee_opt.selected = i
				found = true
				break
		if not found:
			add_row_tee_opt.selected = 0

	for opt in player_tee_options:
		if opt != null and is_instance_valid(opt):
			var prev_sel = opt.get_item_text(opt.selected) if opt.selected >= 0 else ""
			opt.clear()
			for i in range(current_course_tees.size()):
				opt.add_item(current_course_tees[i], i)
				opt.set_item_icon(i, _create_tee_swatch_icon(current_course_tees[i]))
			var found = false
			for i in range(opt.item_count):
				if opt.get_item_text(i).to_lower() == prev_sel.to_lower():
					opt.selected = i
					found = true
					break
			if not found:
				opt.selected = 0
			if opt.has_meta("player_data"):
				var pd = opt.get_meta("player_data")
				pd["tee"] = opt.get_item_text(opt.selected)


func _wire_focus_navigation() -> void:
	if _shell_header != null and create_custom_btn != null:
		_shell_header.back_button.focus_neighbor_right = _shell_header.back_button.get_path_to(create_custom_btn)
		create_custom_btn.focus_neighbor_left = create_custom_btn.get_path_to(_shell_header.back_button)
		create_custom_btn.focus_neighbor_right = create_custom_btn.get_path_to(_download_btn)
		_download_btn.focus_neighbor_left = _download_btn.get_path_to(create_custom_btn)
	if _search_input != null and _shell_header != null:
		_shell_header.back_button.focus_neighbor_bottom = _shell_header.back_button.get_path_to(_search_input)
		_search_input.focus_neighbor_top = _search_input.get_path_to(_shell_header.back_button)
