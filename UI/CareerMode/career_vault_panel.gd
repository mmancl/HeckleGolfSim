extends PanelContainer

## Screen 0: Career Vault Panel — Golfer Passport Cards, UIModalFrame Delete Confirm,
## Guided 3-Step Visual Creation Wizard, Skill Calibration (CH21), and Join Shared Career by Code.

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerCourseService = preload("res://Utils/Career/career_course_service.gd")
const _CareerFieldSimulator = preload("res://Utils/Career/career_field_simulator.gd")
const _CareerGolferGenerator = preload("res://Utils/Career/career_golfer_generator.gd")
const _TouchScrollHelper = preload("res://Utils/touch_scroll_helper.gd")

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UITabPills = preload("res://UI/Components/ui_tab_pills.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")

const WIZARD_STEPS: Array[Dictionary] = [
	{"id": "step_1", "label": "1. IDENTITY", "icon": "user_avatar"},
	{"id": "step_2", "label": "2. TOUR TIER & FORMAT", "icon": "calendar"},
	{"id": "step_3", "label": "3. SKILL & LAUNCH", "icon": "flag_pin"},
]

var _hub: Control = null
var _body_hbox: HBoxContainer
var _cards_vbox: VBoxContainer
var _close_btn: Button
var _join_code_edit: LineEdit
var _join_player_opt: OptionButton
var _join_btn: Button

# Wizard controls & step containers
var _step_pills: Control
var _step_containers: Array[Control] = []
var _current_step: int = 0
var _name_edit: LineEdit
var _profile_opt: OptionButton
var _avatar_preview_rect: TextureRect
var _avatar_btns: Array[Button] = []
var _selected_avatar_idx: int = 1
var _tier_opt: OptionButton
var _tier_cards: Array[Button] = []
var _baseline_opt: OptionButton
var _calibrate_btn: Button
var _calibrate_lbl: Label
var _prefer_dl_cb: CheckBox
var _length_opt: OptionButton
var _holes_opt: OptionButton
var _rounds_opt: OptionButton
var _mulligans_cb: CheckBox
var _pace_opt: OptionButton
var _cloud_cb: CheckBox
var _local_co_box: VBoxContainer
var _local_co_checks: Dictionary = {}
var _summary_lbl: Label
var _create_btn: Button
var _calibrated_offset: float = 0.0
var _welcome_mode: bool = false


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


func _bind_virtual_keyboard(_le: LineEdit, _uppercase_mode: bool = false) -> void:
	# VirtualKeyboardManager monitors gui_focus_changed automatically in controller mode.
	pass


func _build_ui() -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.028, 0.047, 0.075, 0.96)
	add_theme_stylebox_override("panel", bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var outer_vb := VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 14)
	margin.add_child(outer_vb)

	# Title Row
	var top_bar := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(top_bar, ThemeManager.COLOR_ACCENT_GOLD, false, 12, 14)
	outer_vb.add_child(top_bar)

	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 12)
	top_bar.add_child(top_hb)

	top_hb.add_child(_UIIcons.create_icon_rect("golf_bag", 26, ThemeManager.COLOR_ACCENT_GOLD))

	var title_vb := VBoxContainer.new()
	title_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vb.add_theme_constant_override("separation", 0)
	top_hb.add_child(title_vb)

	var title := Label.new()
	title.text = "CAREER PASSPORT VAULT & TOUR CREATION"
	ThemeManager.apply_display_font(title, 28, "bold")
	title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	title_vb.add_child(title)

	var sub_title := Label.new()
	sub_title.text = "Select an existing Golfer Passport or sign a new Tour Card to launch your career."
	ThemeManager.apply_ui_font(sub_title, 13, "regular")
	sub_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	title_vb.add_child(sub_title)

	_close_btn = Button.new()
	_close_btn.name = "VaultCloseButton"
	_close_btn.text = "CLOSE"
	_close_btn.custom_minimum_size = Vector2(118, 44)
	ThemeManager.apply_nav_button_style(_close_btn, 999)
	_UIIcons.apply_button_icon(_close_btn, "close", 16, ThemeManager.COLOR_TEXT_SECONDARY)
	_apply_focus(_close_btn)
	_close_btn.pressed.connect(func():
		if _hub != null:
			_hub.close_vault_panel()
	)
	top_hb.add_child(_close_btn)

	_body_hbox = HBoxContainer.new()
	_body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_hbox.add_theme_constant_override("separation", 20)
	outer_vb.add_child(_body_hbox)

	# Left Column: Passport Collection + Join by Code
	var left_vb := VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_stretch_ratio = 0.92
	left_vb.add_theme_constant_override("separation", 12)
	_body_hbox.add_child(left_vb)

	var saved_hdr := HBoxContainer.new()
	saved_hdr.add_theme_constant_override("separation", 8)
	left_vb.add_child(saved_hdr)
	saved_hdr.add_child(_UIIcons.create_icon_rect("users_group", 18, ThemeManager.COLOR_ACCENT_CYAN))
	var saved_lbl := Label.new()
	saved_lbl.text = "PASSPORT COLLECTION"
	ThemeManager.apply_display_font(saved_lbl, 20, "bold")
	saved_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	saved_hdr.add_child(saved_lbl)

	var scroll_left := ScrollContainer.new()
	scroll_left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll_left.follow_focus = true
	ThemeManager.apply_scroll_container_style(scroll_left)
	_TouchScrollHelper.attach_to(scroll_left)
	left_vb.add_child(scroll_left)

	_cards_vbox = VBoxContainer.new()
	_cards_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_vbox.add_theme_constant_override("separation", 10)
	scroll_left.add_child(_cards_vbox)
	ThemeManager.pad_scroll_content(scroll_left)

	# Join Shared Career Box
	var join_panel := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(join_panel, ThemeManager.COLOR_ACCENT_CYAN, false, 12, 14)
	left_vb.add_child(join_panel)

	var join_vb := VBoxContainer.new()
	join_vb.add_theme_constant_override("separation", 8)
	join_panel.add_child(join_vb)

	var join_hdr := HBoxContainer.new()
	join_hdr.add_theme_constant_override("separation", 8)
	join_vb.add_child(join_hdr)
	join_hdr.add_child(_UIIcons.create_icon_rect("cloud_sync", 18, ThemeManager.COLOR_ACCENT_CYAN))
	var join_title := Label.new()
	join_title.text = "JOIN SHARED TOUR (6-CHAR CODE)"
	ThemeManager.apply_display_font(join_title, 18, "bold")
	join_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	join_hdr.add_child(join_title)

	var join_hb := HBoxContainer.new()
	join_hb.add_theme_constant_override("separation", 8)
	join_vb.add_child(join_hb)

	_join_code_edit = LineEdit.new()
	_join_code_edit.name = "JoinCodeLineEdit"
	_join_code_edit.placeholder_text = "e.g. 7K9P2M"
	_join_code_edit.max_length = 6
	_join_code_edit.custom_minimum_size = Vector2(130, 44)
	ThemeManager.apply_input_style(_join_code_edit)
	ThemeManager.apply_mono_font(_join_code_edit, 15, "bold")
	_apply_focus(_join_code_edit)
	_bind_virtual_keyboard(_join_code_edit, true)
	join_hb.add_child(_join_code_edit)

	var paste_btn := Button.new()
	paste_btn.text = "Paste"
	paste_btn.custom_minimum_size = Vector2(76, 44)
	ThemeManager.apply_nav_button_style(paste_btn, 8)
	_apply_focus(paste_btn)
	paste_btn.pressed.connect(func():
		_join_code_edit.text = DisplayServer.clipboard_get().strip_edges().to_upper().substr(0, 6)
	)
	join_hb.add_child(paste_btn)

	_join_player_opt = OptionButton.new()
	_join_player_opt.custom_minimum_size = Vector2(130, 44)
	ThemeManager.apply_option_button_style(_join_player_opt, 14, Vector2(130, 44))
	_apply_focus(_join_player_opt)
	join_hb.add_child(_join_player_opt)

	_join_btn = Button.new()
	_join_btn.name = "JoinByCodeButton"
	_join_btn.text = "Join"
	_join_btn.custom_minimum_size = Vector2(90, 44)
	ThemeManager.apply_primary_button_style(_join_btn, 8)
	_UIIcons.apply_button_icon(_join_btn, "check", 16, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(_join_btn)
	_join_btn.pressed.connect(_on_join_by_code_pressed)
	join_hb.add_child(_join_btn)

	# Right Column: Guided 3-Step Creation Wizard
	var wiz_panel := PanelContainer.new()
	wiz_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wiz_panel.size_flags_stretch_ratio = 1.25
	ThemeManager.apply_broadcast_card_style(wiz_panel, ThemeManager.COLOR_ACCENT_EMERALD, false, 12, 18)
	_body_hbox.add_child(wiz_panel)

	var wiz_outer := VBoxContainer.new()
	wiz_outer.add_theme_constant_override("separation", 12)
	wiz_panel.add_child(wiz_outer)

	var wiz_hdr := HBoxContainer.new()
	wiz_hdr.add_theme_constant_override("separation", 10)
	wiz_outer.add_child(wiz_hdr)
	var wiz_title := Label.new()
	wiz_title.text = "TOUR CARD CREATION WIZARD"
	ThemeManager.apply_display_font(wiz_title, 22, "bold")
	wiz_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	wiz_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wiz_hdr.add_child(wiz_title)

	_step_pills = _UITabPills.new()
	_step_pills.name = "WizardStepPills"
	_step_pills.set_accent_color(ThemeManager.COLOR_ACCENT_EMERALD)
	_step_pills.set_tabs(WIZARD_STEPS, "step_1")
	_step_pills.tab_selected.connect(func(sid: String):
		var idx := 0
		for i in range(WIZARD_STEPS.size()):
			if str(WIZARD_STEPS[i]["id"]) == sid:
				idx = i
				break
		_set_wizard_step(idx)
	)
	wiz_outer.add_child(_step_pills)

	var wiz_scroll := ScrollContainer.new()
	wiz_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wiz_scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(wiz_scroll)
	_TouchScrollHelper.attach_to(wiz_scroll)
	wiz_outer.add_child(wiz_scroll)

	var steps_holder := VBoxContainer.new()
	steps_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steps_holder.add_theme_constant_override("separation", 12)
	wiz_scroll.add_child(steps_holder)
	ThemeManager.pad_scroll_content(wiz_scroll)

	_build_step_1_identity(steps_holder)
	_build_step_2_format(steps_holder)
	_build_step_3_launch(steps_holder)
	_set_wizard_step(0)


func _build_step_1_identity(parent: VBoxContainer) -> void:
	var s1 := VBoxContainer.new()
	s1.name = "WizardStep1"
	s1.add_theme_constant_override("separation", 12)
	parent.add_child(s1)
	_step_containers.append(s1)

	_name_edit = LineEdit.new()
	_name_edit.name = "CareerNameLineEdit"
	_name_edit.placeholder_text = "Career Name (e.g. Road to the Grand Slam)"
	_name_edit.custom_minimum_size = Vector2(0, 44)
	ThemeManager.apply_input_style(_name_edit)
	_apply_focus(_name_edit)
	_bind_virtual_keyboard(_name_edit, false)
	s1.add_child(_make_labeled_row("Career Name:", _name_edit))

	_profile_opt = OptionButton.new()
	_profile_opt.name = "PrimaryProfileOption"
	ThemeManager.apply_option_button_style(_profile_opt, 15, Vector2(220, 44))
	_apply_focus(_profile_opt)
	_profile_opt.item_selected.connect(func(_idx: int): _sync_avatar_from_profile())
	s1.add_child(_make_labeled_row("Primary Golfer:", _profile_opt))

	# Visual Avatar Carousel Preview
	var av_card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(av_card, false, 10, 12, 10, 12, 10)
	s1.add_child(av_card)
	var av_vb := VBoxContainer.new()
	av_vb.add_theme_constant_override("separation", 8)
	av_card.add_child(av_vb)

	var av_top := HBoxContainer.new()
	av_top.add_theme_constant_override("separation", 10)
	av_vb.add_child(av_top)
	_avatar_preview_rect = _make_avatar_badge("res://assets/images/avatars/avatar_1.svg", 44, ThemeManager.COLOR_ACCENT_EMERALD)
	av_top.add_child(_avatar_preview_rect.get_parent())
	var av_lbl := Label.new()
	av_lbl.text = "GOLFER PASSPORT AVATAR"
	ThemeManager.apply_display_font(av_lbl, 16, "bold")
	av_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	av_top.add_child(av_lbl)

	var av_row := HBoxContainer.new()
	av_row.add_theme_constant_override("separation", 6)
	av_vb.add_child(av_row)
	for i in range(1, 11):
		var av_btn := Button.new()
		av_btn.custom_minimum_size = Vector2(44, 44)
		av_btn.text = ""
		ThemeManager.apply_icon_button_style(av_btn, 999, 4)
		_apply_focus(av_btn)
		var av_path := _CareerGolferGenerator.get_avatar_path(i)
		if ResourceLoader.exists(av_path):
			av_btn.icon = load(av_path)
			av_btn.expand_icon = true
		var idx_copy := i
		av_btn.pressed.connect(func(): _select_avatar(idx_copy))
		av_row.add_child(av_btn)
		_avatar_btns.append(av_btn)

	_cloud_cb = CheckBox.new()
	_cloud_cb.text = "Enable Online Invite Code (Cloud Shared Career)"
	_cloud_cb.button_pressed = false
	ThemeManager.apply_checkbox_style(_cloud_cb)
	_apply_focus(_cloud_cb)
	_cloud_cb.toggled.connect(func(on: bool):
		if _mulligans_cb != null:
			if on:
				_mulligans_cb.button_pressed = false
				_mulligans_cb.disabled = true
			else:
				_mulligans_cb.disabled = false
	)
	s1.add_child(_cloud_cb)

	var co_lbl := Label.new()
	co_lbl.text = "Include Additional Local Profiles (Async Co-Members):"
	ThemeManager.apply_ui_font(co_lbl, 13, "semibold")
	co_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	s1.add_child(co_lbl)

	_local_co_box = VBoxContainer.new()
	_local_co_box.add_theme_constant_override("separation", 4)
	s1.add_child(_local_co_box)

	var nav1 := HBoxContainer.new()
	nav1.alignment = BoxContainer.ALIGNMENT_END
	s1.add_child(nav1)
	var next1 := Button.new()
	next1.text = "Next: Tour Tier & Format"
	next1.custom_minimum_size = Vector2(220, 46)
	ThemeManager.apply_primary_button_style(next1, 8)
	_UIIcons.apply_button_icon(next1, "chevron_right", 16, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(next1)
	next1.pressed.connect(func(): _set_wizard_step(1))
	nav1.add_child(next1)


func _build_step_2_format(parent: VBoxContainer) -> void:
	var s2 := VBoxContainer.new()
	s2.name = "WizardStep2"
	s2.add_theme_constant_override("separation", 12)
	parent.add_child(s2)
	_step_containers.append(s2)

	# Keep _tier_opt synced for compatibility while displaying visual Tier Selection Cards
	_tier_opt = OptionButton.new()
	_tier_opt.add_item("Amateur Circuit (Recommended)", 0)
	_tier_opt.add_item("Challenger Semi-Pro Tour", 1)
	_tier_opt.visible = false
	s2.add_child(_tier_opt)

	var tier_lbl := Label.new()
	tier_lbl.text = "SELECT STARTING TOUR TIER"
	ThemeManager.apply_display_font(tier_lbl, 16, "bold")
	tier_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	s2.add_child(tier_lbl)

	var tier_hb := HBoxContainer.new()
	tier_hb.add_theme_constant_override("separation", 12)
	s2.add_child(tier_hb)

	var tier_specs := [
		{
			"idx": 0,
			"title": "AMATEUR CIRCUIT",
			"badge": "RECOMMENDED",
			"meta": "40-Player Field • 1-Rd Events • Earn Tour Card",
			"accent": ThemeManager.COLOR_ACCENT_CYAN,
		},
		{
			"idx": 1,
			"title": "CHALLENGER SEMI-PRO",
			"badge": "FAST TRACK",
			"meta": "60-Player Field • 2-Rd Cuts • Graduate Top 10",
			"accent": ThemeManager.COLOR_ACCENT_EMERALD,
		},
	]
	for spec in tier_specs:
		var tbtn := Button.new()
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.custom_minimum_size = Vector2(0, 88)
		tbtn.text = "%s [%s]\n%s" % [str(spec["title"]), str(spec["badge"]), str(spec["meta"])]
		_apply_focus(tbtn)
		var tidx := int(spec["idx"])
		tbtn.pressed.connect(func(): _select_tier_card(tidx))
		tier_hb.add_child(tbtn)
		_tier_cards.append(tbtn)
	_select_tier_card(0)

	_prefer_dl_cb = CheckBox.new()
	_prefer_dl_cb.name = "PreferDownloadedCheckBox"
	_prefer_dl_cb.button_pressed = true
	_prefer_dl_cb.text = "Prefer Already Downloaded Real Courses (Default ON)"
	ThemeManager.apply_checkbox_style(_prefer_dl_cb)
	_apply_focus(_prefer_dl_cb)
	s2.add_child(_prefer_dl_cb)

	_length_opt = OptionButton.new()
	_length_opt.add_item("Short Season (3 / 5 / 8 Events)", 0)
	_length_opt.set_item_metadata(0, "short")
	_length_opt.add_item("Standard Season (4 / 8 / 12 Events)", 1)
	_length_opt.set_item_metadata(1, "standard")
	_length_opt.add_item("Extended Season (6 / 12 / 18 Events)", 2)
	_length_opt.set_item_metadata(2, "extended")
	_length_opt.select(1)
	ThemeManager.apply_option_button_style(_length_opt, 14, Vector2(220, 44))
	_apply_focus(_length_opt)
	s2.add_child(_make_labeled_row("Season Length:", _length_opt))

	_holes_opt = OptionButton.new()
	_holes_opt.add_item("Full 18", 0)
	_holes_opt.add_item("Front 9", 1)
	_holes_opt.add_item("Back 9", 2)
	ThemeManager.apply_option_button_style(_holes_opt, 14, Vector2(220, 44))
	_apply_focus(_holes_opt)
	s2.add_child(_make_labeled_row("Hole Format:", _holes_opt))

	_rounds_opt = OptionButton.new()
	_rounds_opt.add_item("Standard Rounds (1 / 2 / 4)", 0)
	_rounds_opt.add_item("Fast Tour (1 / 1 / 2)", 1)
	ThemeManager.apply_option_button_style(_rounds_opt, 14, Vector2(220, 44))
	_apply_focus(_rounds_opt)
	s2.add_child(_make_labeled_row("Rounds / Event:", _rounds_opt))

	var nav2 := HBoxContainer.new()
	nav2.add_theme_constant_override("separation", 10)
	nav2.alignment = BoxContainer.ALIGNMENT_END
	s2.add_child(nav2)
	var back2 := Button.new()
	back2.text = "Back"
	back2.custom_minimum_size = Vector2(120, 46)
	ThemeManager.apply_nav_button_style(back2, 8)
	_UIIcons.apply_button_icon(back2, "arrow_left", 16, ThemeManager.COLOR_TEXT_SECONDARY)
	_apply_focus(back2)
	back2.pressed.connect(func(): _set_wizard_step(0))
	nav2.add_child(back2)

	var next2 := Button.new()
	next2.text = "Next: Skill & Launch"
	next2.custom_minimum_size = Vector2(210, 46)
	ThemeManager.apply_primary_button_style(next2, 8)
	_UIIcons.apply_button_icon(next2, "chevron_right", 16, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(next2)
	next2.pressed.connect(func(): _set_wizard_step(2))
	nav2.add_child(next2)


func _build_step_3_launch(parent: VBoxContainer) -> void:
	var s3 := VBoxContainer.new()
	s3.name = "WizardStep3"
	s3.add_theme_constant_override("separation", 12)
	parent.add_child(s3)
	_step_containers.append(s3)

	var base_hb := HBoxContainer.new()
	base_hb.add_theme_constant_override("separation", 8)
	_baseline_opt = OptionButton.new()
	_baseline_opt.name = "SkillBaselineOption"
	_baseline_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in ["high_handicap", "mid_handicap", "scratch", "tour_pro"]:
		_baseline_opt.add_item(str(_CareerConstants.SKILL_BASELINES[k]["label"]))
		_baseline_opt.set_item_metadata(_baseline_opt.item_count - 1, k)
	_baseline_opt.select(1)
	ThemeManager.apply_option_button_style(_baseline_opt, 14, Vector2(200, 44))
	_apply_focus(_baseline_opt)
	base_hb.add_child(_baseline_opt)

	_calibrate_btn = Button.new()
	_calibrate_btn.name = "CalibrateStatsButton"
	_calibrate_btn.text = "Calibrate from My Stats"
	_calibrate_btn.custom_minimum_size = Vector2(210, 44)
	ThemeManager.apply_secondary_button_style(_calibrate_btn, 8)
	_UIIcons.apply_button_icon(_calibrate_btn, "sliders", 16, ThemeManager.COLOR_ACCENT_CYAN)
	_apply_focus(_calibrate_btn)
	_calibrate_btn.pressed.connect(_on_calibrate_pressed)
	base_hb.add_child(_calibrate_btn)
	s3.add_child(_make_labeled_row("AI Skill Baseline:", base_hb))

	_calibrate_lbl = Label.new()
	_calibrate_lbl.name = "CalibrateSummaryLabel"
	_calibrate_lbl.text = "Matches fictional tour scoring & cut lines to your game."
	_calibrate_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_calibrate_lbl, 13, "regular")
	_calibrate_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	s3.add_child(_calibrate_lbl)

	_pace_opt = OptionButton.new()
	_pace_opt.add_item("Partner: Full Broadcast", 0)
	_pace_opt.set_item_metadata(0, _CareerConstants.PACE_FULL_BROADCAST)
	_pace_opt.add_item("Partner: Quick Trace", 1)
	_pace_opt.set_item_metadata(1, _CareerConstants.PACE_QUICK_TRACE)
	_pace_opt.add_item("Partner: Solo Pace", 2)
	_pace_opt.set_item_metadata(2, _CareerConstants.PACE_SOLO)
	ThemeManager.apply_option_button_style(_pace_opt, 14, Vector2(220, 44))
	_apply_focus(_pace_opt)
	s3.add_child(_make_labeled_row("Broadcast Pace:", _pace_opt))

	_mulligans_cb = CheckBox.new()
	_mulligans_cb.text = "Allow Mulligans (Offline Only)"
	_mulligans_cb.button_pressed = false
	ThemeManager.apply_checkbox_style(_mulligans_cb)
	_apply_focus(_mulligans_cb)
	s3.add_child(_mulligans_cb)

	var sum_card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(sum_card, true, 10, 14, 12, 14, 12)
	s3.add_child(sum_card)
	_summary_lbl = Label.new()
	_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(_summary_lbl, 14, "semibold")
	_summary_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	sum_card.add_child(_summary_lbl)

	var nav3 := HBoxContainer.new()
	nav3.add_theme_constant_override("separation", 10)
	s3.add_child(nav3)

	var back3 := Button.new()
	back3.text = "Back"
	back3.custom_minimum_size = Vector2(120, 48)
	ThemeManager.apply_nav_button_style(back3, 8)
	_UIIcons.apply_button_icon(back3, "arrow_left", 16, ThemeManager.COLOR_TEXT_SECONDARY)
	_apply_focus(back3)
	back3.pressed.connect(func(): _set_wizard_step(1))
	nav3.add_child(back3)

	_create_btn = Button.new()
	_create_btn.name = "CreateCareerButton"
	_create_btn.text = "SIGN TOUR CARD & BEGIN"
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_create_btn.custom_minimum_size = Vector2(0, 50)
	ThemeManager.apply_primary_button_style(_create_btn, 10)
	_UIIcons.apply_button_icon(_create_btn, "flag_pin", 18, ThemeManager.COLOR_TEXT_PRIMARY)
	_apply_focus(_create_btn)
	_create_btn.pressed.connect(_on_create_career_pressed)
	nav3.add_child(_create_btn)


func _set_wizard_step(step_idx: int) -> void:
	_current_step = clampi(step_idx, 0, _step_containers.size() - 1)
	for i in range(_step_containers.size()):
		_step_containers[i].visible = (i == _current_step)
	if _step_pills != null and _current_step < WIZARD_STEPS.size():
		_step_pills.select_tab(str(WIZARD_STEPS[_current_step]["id"]), false)
	if _current_step == 2:
		_update_launch_summary()


func _update_launch_summary() -> void:
	if _summary_lbl == null:
		return
	var pname := _profile_opt.get_item_text(_profile_opt.selected) if _profile_opt.selected >= 0 else "Player 1"
	var tname := "Challenger Semi-Pro Tour" if _tier_opt.selected == 1 else "Amateur Circuit"
	var fmt := "%s • %s" % [_length_opt.get_item_text(_length_opt.selected), _holes_opt.get_item_text(_holes_opt.selected)]
	var base := _baseline_opt.get_item_text(_baseline_opt.selected) if _baseline_opt.selected >= 0 else "Mid Handicap"
	_summary_lbl.text = "TOUR CARD READY: %s • %s\nFormat: %s • Baseline: %s" % [pname, tname, fmt, base]


func _select_tier_card(tier_idx: int) -> void:
	if _tier_opt != null:
		_tier_opt.select(tier_idx)
	for i in range(_tier_cards.size()):
		if i == tier_idx:
			ThemeManager.apply_primary_button_style(_tier_cards[i], 10)
		else:
			ThemeManager.apply_nav_button_style(_tier_cards[i], 10)


func _select_avatar(idx: int) -> void:
	_selected_avatar_idx = clampi(idx, 1, 10)
	var path := _CareerGolferGenerator.get_avatar_path(_selected_avatar_idx)
	if _avatar_preview_rect != null and ResourceLoader.exists(path):
		_avatar_preview_rect.texture = load(path)
	for i in range(_avatar_btns.size()):
		if i + 1 == _selected_avatar_idx:
			ThemeManager.apply_secondary_button_style(_avatar_btns[i], 999)
		else:
			ThemeManager.apply_icon_button_style(_avatar_btns[i], 999, 4)


func _sync_avatar_from_profile() -> void:
	var pname := _profile_opt.get_item_text(_profile_opt.selected) if _profile_opt.selected >= 0 else ""
	for p in MultiplayerManager.get_registered_players():
		if str(p.get("name", "")) == pname:
			var av := str(p.get("avatar", ""))
			for i in range(1, 11):
				if av.ends_with("avatar_%d.svg" % i):
					_select_avatar(i)
					return
	_select_avatar(1)


func _make_avatar_badge(avatar_path: String, size_px: int, ring_color: Color) -> TextureRect:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(size_px + 8, size_px + 8)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.06, 0.10, 0.16, 0.95)
	st.border_color = ring_color
	st.set_border_width_all(2)
	st.set_corner_radius_all(999)
	st.content_margin_left = 4
	st.content_margin_right = 4
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	frame.add_theme_stylebox_override("panel", st)

	var rect := TextureRect.new()
	rect.custom_minimum_size = Vector2(size_px, size_px)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not avatar_path.is_empty() and ResourceLoader.exists(avatar_path):
		rect.texture = load(avatar_path)
	else:
		var p := _CareerGolferGenerator.get_avatar_path(1)
		if ResourceLoader.exists(p):
			rect.texture = load(p)
	frame.add_child(rect)
	return rect


func _make_labeled_row(lbl_text: String, ctrl: Control) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	var l := Label.new()
	l.text = lbl_text
	l.custom_minimum_size = Vector2(145, 0)
	ThemeManager.apply_ui_font(l, 14, "semibold")
	l.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	hb.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ctrl)
	return hb


func open_panel(welcome_mode: bool = false) -> void:
	_welcome_mode = welcome_mode
	_close_btn.visible = not welcome_mode
	_populate_profiles()
	_refresh_saved_cards()
	var installed_real := _CareerCourseService.scan_installed_real_courses(18, false)
	_prefer_dl_cb.text = "Prefer Downloaded Real Courses (%d found, Default ON)" % installed_real.size()
	_set_wizard_step(0)
	if welcome_mode:
		_name_edit.call_deferred("grab_focus")
	else:
		_close_btn.call_deferred("grab_focus")


func _populate_profiles() -> void:
	_profile_opt.clear()
	_join_player_opt.clear()
	for c in _local_co_box.get_children():
		c.queue_free()
	_local_co_checks.clear()

	var players := MultiplayerManager.get_registered_players()
	if players.is_empty():
		players = [{"name": "Player 1"}]
	for p in players:
		var pname := str(p.get("name", "Player 1"))
		_profile_opt.add_item(pname)
		_join_player_opt.add_item(pname)
		var cb := CheckBox.new()
		cb.text = pname
		ThemeManager.apply_checkbox_style(cb)
		_apply_focus(cb)
		_local_co_box.add_child(cb)
		_local_co_checks[pname] = cb

	var first_name := _profile_opt.get_item_text(0)
	if _name_edit.text.strip_edges().is_empty():
		_name_edit.text = "%s's Pro Journey" % first_name
	_sync_avatar_from_profile()


func _refresh_saved_cards() -> void:
	for c in _cards_vbox.get_children():
		c.queue_free()
	var cm := _get_cm()
	if cm == null:
		return
	var careers: Array = cm.list_careers_for_local_user()
	if careers.is_empty():
		var empty_card := PanelContainer.new()
		ThemeManager.apply_card_panel_style(empty_card, false, 10, 16, 16, 16, 16)
		var empty_lbl := Label.new()
		empty_lbl.text = "No Golfer Passports saved yet. Complete the Tour Card Creation Wizard on the right to begin your career."
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_ui_font(empty_lbl, 14, "regular")
		empty_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		empty_card.add_child(empty_lbl)
		_cards_vbox.add_child(empty_card)
		return

	for idx in range(careers.size()):
		var item: Dictionary = careers[idx]
		var cid := str(item.get("career_id", ""))
		var lg := str(item.get("current_league", "amateur"))
		var tier_col := ThemeManager.COLOR_ACCENT_GOLD if lg == _CareerConstants.LEAGUE_PRO else (
			ThemeManager.COLOR_ACCENT_EMERALD if lg == _CareerConstants.LEAGUE_SEMI_PRO else ThemeManager.COLOR_ACCENT_CYAN
		)
		var is_active: bool = (cid == str(cm.active_career_id))

		var card := PanelContainer.new()
		ThemeManager.apply_broadcast_card_style(card, tier_col, is_active, 12, 14)
		_cards_vbox.add_child(card)

		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 10)
		card.add_child(vb)

		# Header: Circular Avatar + Career Name + Tier Pill
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 12)
		vb.add_child(top)

		var av_idx := (idx % 10) + 1
		var av_rect := _make_avatar_badge(_CareerGolferGenerator.get_avatar_path(av_idx), 42, tier_col)
		top.add_child(av_rect.get_parent())

		var name_vb := VBoxContainer.new()
		name_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_vb.add_theme_constant_override("separation", 2)
		top.add_child(name_vb)

		var title := Label.new()
		title.text = str(item.get("career_name", "Career")).to_upper()
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemeManager.apply_display_font(title, 21, "bold")
		title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		name_vb.add_child(title)

		var sub := Label.new()
		sub.text = _CareerConstants.get_league_label(lg)
		ThemeManager.apply_ui_font(sub, 12, "semibold")
		sub.add_theme_color_override("font_color", tier_col)
		name_vb.add_child(sub)

		var status_pill := _UIStatusPill.new()
		if bool(item.get("has_resumable_round", false)):
			status_pill.set_status("ROUND LIVE", ThemeManager.COLOR_ACCENT_EMERALD, true, "play_triangle", false)
		elif is_active:
			status_pill.set_status("ACTIVE", tier_col, true, "", false)
		else:
			status_pill.set_status(_CareerConstants.get_league_short_code(lg), tier_col, false, "", true)
		top.add_child(status_pill)

		# 3-Column Mono Stat Strip
		var stat_strip := PanelContainer.new()
		ThemeManager.apply_table_header_style(stat_strip)
		vb.add_child(stat_strip)
		var shb := HBoxContainer.new()
		shb.add_theme_constant_override("separation", 12)
		stat_strip.add_child(shb)

		var stats := [
			["SEASON", "S%02d" % int(item.get("current_season", 1)), ThemeManager.COLOR_TEXT_PRIMARY],
			["OWGR", "#%d" % int(item.get("owgr_rank", 181)), ThemeManager.COLOR_ACCENT_CYAN],
			["TOUR CARD", _CareerConstants.get_league_short_code(lg), tier_col],
		]
		for st_item in stats:
			var svb := VBoxContainer.new()
			svb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			shb.add_child(svb)
			var sk := Label.new()
			sk.text = st_item[0]
			ThemeManager.apply_ui_font(sk, 10, "bold")
			sk.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
			svb.add_child(sk)
			var sv := Label.new()
			sv.text = st_item[1]
			ThemeManager.apply_mono_font(sv, 15, "bold")
			sv.add_theme_color_override("font_color", st_item[2])
			svb.add_child(sv)

		# Actions Row: RESUME / OPEN + Delete (UIModalFrame.confirm)
		var btn_hb := HBoxContainer.new()
		btn_hb.add_theme_constant_override("separation", 10)
		vb.add_child(btn_hb)

		var open_btn := Button.new()
		open_btn.text = "RESUME CAREER" if is_active or bool(item.get("has_resumable_round", false)) else "OPEN CAREER"
		open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_btn.custom_minimum_size = Vector2(140, 44)
		ThemeManager.apply_primary_button_style(open_btn, 8)
		_UIIcons.apply_button_icon(open_btn, "play_triangle", 15, ThemeManager.COLOR_TEXT_PRIMARY)
		_apply_focus(open_btn)
		open_btn.pressed.connect(func():
			cm.select_active_career(cid)
			if _hub != null:
				_hub.close_vault_panel()
		)
		btn_hb.add_child(open_btn)

		var del_btn := Button.new()
		del_btn.text = ""
		del_btn.tooltip_text = "Delete Career"
		del_btn.custom_minimum_size = Vector2(44, 44)
		ThemeManager.apply_danger_button_style(del_btn, 8)
		_UIIcons.apply_button_icon(del_btn, "trash", 16, ThemeManager.COLOR_TEXT_PRIMARY)
		_apply_focus(del_btn)
		var cname := str(item.get("career_name", "Career"))
		del_btn.pressed.connect(func():
			_UIModalFrame.confirm(
				self,
				"DELETE CAREER PASSPORT",
				"Permanently delete '%s' and all season progress? This cannot be undone." % cname,
				"Delete Career",
				true,
				func():
					cm.delete_career(cid)
					_refresh_saved_cards()
			)
		)
		btn_hb.add_child(del_btn)


func _on_calibrate_pressed() -> void:
	var pname := _profile_opt.get_item_text(_profile_opt.selected) if _profile_opt.selected >= 0 else "Player 1"
	var res := _CareerFieldSimulator.suggest_skill_baseline_from_profile(pname)
	var b_key := str(res.get("skill_baseline", "mid_handicap"))
	_calibrated_offset = float(res.get("baseline_offset_strokes", 0.0))
	for i in range(_baseline_opt.item_count):
		if str(_baseline_opt.get_item_metadata(i)) == b_key:
			_baseline_opt.select(i)
			break
	_calibrate_lbl.text = str(res.get("summary_text", ""))
	_update_launch_summary()


func _on_create_career_pressed() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var pname := _profile_opt.get_item_text(_profile_opt.selected) if _profile_opt.selected >= 0 else "Player 1"
	var tier := _CareerConstants.LEAGUE_SEMI_PRO if _tier_opt.selected == 1 else _CareerConstants.LEAGUE_AMATEUR
	var baseline := str(_baseline_opt.get_item_metadata(_baseline_opt.selected))
	var preset := str(_length_opt.get_item_metadata(_length_opt.selected))
	var hole_len := _holes_opt.get_item_text(_holes_opt.selected)
	var fast_rds := (_rounds_opt.selected == 1)
	var pace := str(_pace_opt.get_item_metadata(_pace_opt.selected))

	var extras: Array = []
	for co_name in _local_co_checks.keys():
		var cb: CheckBox = _local_co_checks[co_name]
		if cb.button_pressed and co_name != pname:
			extras.append(co_name)

	var cfg := {
		"career_name": _name_edit.text.strip_edges(),
		"player_name": pname,
		"starting_league": tier,
		"skill_baseline": baseline,
		"baseline_offset_strokes": _calibrated_offset,
		"season_length_preset": preset,
		"hole_length": hole_len,
		"amateur_rounds": 1,
		"regular_rounds": 1 if fast_rds else 2,
		"major_rounds": 2 if fast_rds else 4,
		"prefer_downloaded_courses": _prefer_dl_cb.button_pressed,
		"allow_mulligans": _mulligans_cb.button_pressed and not _cloud_cb.button_pressed,
		"default_partner_pace": pace,
		"is_cloud_shared": _cloud_cb.button_pressed,
		"additional_local_players": extras,
	}

	var res: Dictionary = cm.create_career(cfg)
	if not res.get("ok", false):
		if _hub != null:
			_hub.show_toast(str(res.get("error", "Could not create career.")), "error")
		return

	if _cloud_cb.button_pressed:
		var sync = cm.get_sync_service()
		if sync != null:
			var pub: Dictionary = await sync.publish_career_to_cloud(str(res["career_id"]))
			if pub.get("ok", false) and _hub != null:
				_hub.show_toast("Shared Career Created! Join Code: %s" % str(pub.get("join_code", "")), "success")

	if _hub != null:
		_hub.close_vault_panel()


func _on_join_by_code_pressed() -> void:
	var cm := _get_cm()
	if cm == null:
		return
	var code := _join_code_edit.text.strip_edges().to_upper()
	var pname := _join_player_opt.get_item_text(_join_player_opt.selected) if _join_player_opt.selected >= 0 else "Player 1"
	var res: Dictionary = await cm.join_shared_career_by_code(code, pname)
	if res.get("ok", false):
		if _hub != null:
			_hub.show_toast("Joined Shared Career!", "success")
			_hub.close_vault_panel()
	elif _hub != null:
		_hub.show_toast(str(res.get("error", "Unable to join career.")), "error")
