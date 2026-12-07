extends CanvasLayer

signal players_changed(players: Array[Dictionary])
signal reset_match_requested
signal modal_closed

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")

const PLAYER_COLORS: Array[Color] = [
	Color(0.20, 0.90, 1.00), # Neon Cyan (P1)
	Color(1.00, 0.75, 0.25), # Radiant Amber/Gold (P2)
	Color(0.25, 0.95, 0.45), # Emerald Lime (P3)
	Color(0.85, 0.35, 0.95), # Vivid Magenta/Purple (P4)
	Color(1.00, 0.35, 0.35), # Electric Coral/Red (P5)
	Color(1.00, 0.55, 0.15), # Vibrant Orange (P6)
	Color(0.35, 0.70, 1.00), # Sky Blue (P7)
	Color(1.00, 0.45, 0.75), # Hot Pink (P8)
]

var players: Array[Dictionary] = []
var min_players: int = 2
var max_players: int = 8
var total_targets: int = 8
var active_player_index: int = 0

var _modal_frame: _UIModalFrame = null
var root_control: Control = null
var player_list_vbox: VBoxContainer = null
var registered_opt: OptionButton = null
var name_input: LineEdit = null
var add_btn: Button = null


static func get_player_color(index: int) -> Color:
	return PLAYER_COLORS[index % PLAYER_COLORS.size()]


static func create_player(p_name: String, p_index: int, target_count: int) -> Dictionary:
	var completed_arr: Array[bool] = []
	for i in range(target_count):
		completed_arr.append(false)
	return {
		"name": p_name,
		"color": get_player_color(p_index),
		"completed": completed_arr,
		"shots": 0
	}


static func init_default_players(target_count: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var mp_players = []
	var tree = Engine.get_main_loop()
	if tree is SceneTree and tree.root != null and tree.root.has_node("MultiplayerManager"):
		var mp = tree.root.get_node("MultiplayerManager")
		if mp != null and not mp.players.is_empty():
			mp_players = mp.players

	if mp_players.size() >= 2:
		for i in range(mp_players.size()):
			var p_name = mp_players[i].get("name", "Player %d" % (i + 1))
			result.append(create_player(p_name, i, target_count))
	elif mp_players.size() == 1:
		var p1 = mp_players[0].get("name", "Player 1")
		result.append(create_player(p1, 0, target_count))
		result.append(create_player("Player 2", 1, target_count))
	else:
		var p1 = "Player 1"
		if tree is SceneTree and tree.root != null and tree.root.has_node("MultiplayerManager"):
			var mp = tree.root.get_node("MultiplayerManager")
			if mp != null and mp.has_method("get_default_player_name"):
				p1 = mp.get_default_player_name()
		result.append(create_player(p1, 0, target_count))
		result.append(create_player("Player 2", 1, target_count))

	return result


func _ready() -> void:
	layer = 120
	_build_ui()


func open(p_players: Array[Dictionary], p_min_players: int = 2, p_total_targets: int = 8, p_active_idx: int = 0) -> void:
	players = p_players
	min_players = p_min_players
	total_targets = p_total_targets
	active_player_index = p_active_idx

	visible = true
	_refresh_players_list()
	_refresh_registered_dropdown()
	if name_input != null:
		name_input.clear()
	if _modal_frame != null:
		_modal_frame.open()


func close_modal() -> void:
	if _modal_frame != null:
		_modal_frame.close(false)
	visible = false
	emit_signal("modal_closed")
	queue_free()


func _build_ui() -> void:
	_modal_frame = _UIModalFrame.new()
	_modal_frame.configure("MULTIPLAYER GOLFERS", "users_group", 680.0, ThemeManager.COLOR_ACCENT_EMERALD, 480.0)
	_modal_frame.cancelled.connect(func():
		visible = false
		emit_signal("modal_closed")
		queue_free()
	)
	add_child(_modal_frame)
	root_control = _modal_frame

	var subtitle_lbl := Label.new()
	subtitle_lbl.text = "Add or remove golfers for turn-based minigame competition"
	ThemeManager.apply_ui_font(subtitle_lbl, 13, "regular")
	subtitle_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	_modal_frame.body_container.add_child(subtitle_lbl)

	# Roster Header + Quick Actions
	var roster_hdr := HBoxContainer.new()
	roster_hdr.add_theme_constant_override("separation", 8)
	_modal_frame.body_container.add_child(roster_hdr)

	var list_lbl := Label.new()
	list_lbl.text = "ROSTER IN MATCH"
	list_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_ui_font(list_lbl, 12, "bold")
	list_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
	roster_hdr.add_child(list_lbl)

	var add_guest_pill := Button.new()
	add_guest_pill.text = "Add Guest"
	add_guest_pill.focus_mode = Control.FOCUS_ALL
	add_guest_pill.custom_minimum_size = Vector2(96, 34)
	ThemeManager.apply_secondary_button_style(add_guest_pill, 999)
	ThemeManager.apply_ui_font(add_guest_pill, 12, "semibold")
	_UIIcons.apply_button_icon(add_guest_pill, "plus", 13, ThemeManager.COLOR_ACCENT_EMERALD)
	add_guest_pill.pressed.connect(_add_guest_player)
	roster_hdr.add_child(add_guest_pill)

	var select_all_pill := Button.new()
	select_all_pill.text = "Add All Registered"
	select_all_pill.focus_mode = Control.FOCUS_ALL
	select_all_pill.custom_minimum_size = Vector2(146, 34)
	ThemeManager.apply_secondary_button_style(select_all_pill, 999)
	ThemeManager.apply_ui_font(select_all_pill, 12, "semibold")
	_UIIcons.apply_button_icon(select_all_pill, "users_group", 13, ThemeManager.COLOR_ACCENT_CYAN)
	select_all_pill.pressed.connect(_add_all_registered_players)
	roster_hdr.add_child(select_all_pill)

	# Current Players Scroll List
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 210)
	scroll.follow_focus = true
	ThemeManager.apply_scroll_container_style(scroll, 12)
	TouchScrollHelper.attach_to(scroll)
	_modal_frame.body_container.add_child(scroll)

	player_list_vbox = VBoxContainer.new()
	player_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(player_list_vbox)

	# Add Player Section
	var add_section_panel := PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(add_section_panel, ThemeManager.COLOR_ACCENT_CYAN, false, 10, 12)
	_modal_frame.body_container.add_child(add_section_panel)

	var add_vbox := VBoxContainer.new()
	add_vbox.add_theme_constant_override("separation", 8)
	add_section_panel.add_child(add_vbox)

	var add_title := Label.new()
	add_title.text = "ADD GOLFER TO MATCH"
	ThemeManager.apply_ui_font(add_title, 12, "bold")
	add_title.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
	add_vbox.add_child(add_title)

	var add_controls_hbox := HBoxContainer.new()
	add_controls_hbox.add_theme_constant_override("separation", 8)
	add_vbox.add_child(add_controls_hbox)

	registered_opt = OptionButton.new()
	registered_opt.focus_mode = Control.FOCUS_ALL
	registered_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_option_button_style(registered_opt, 14, Vector2(190, 44))
	registered_opt.item_selected.connect(_on_registered_opt_selected)
	add_controls_hbox.add_child(registered_opt)

	name_input = LineEdit.new()
	name_input.placeholder_text = "Custom Name..."
	name_input.custom_minimum_size = Vector2(150, 44)
	name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_input_style(name_input, 8)
	ThemeManager.apply_ui_font(name_input, 14, "regular")
	name_input.text_submitted.connect(func(_t): _add_player_pressed())
	name_input.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventJoypadButton and ev.pressed and ev.button_index == JOY_BUTTON_A:
			if has_node("/root/VirtualKeyboardManager"):
				get_node("/root/VirtualKeyboardManager").open_for(name_input, false)
	)
	add_controls_hbox.add_child(name_input)

	add_btn = Button.new()
	add_btn.text = "Add Golfer"
	add_btn.focus_mode = Control.FOCUS_ALL
	add_btn.custom_minimum_size = Vector2(126, 44)
	ThemeManager.apply_primary_button_style(add_btn, 8)
	ThemeManager.apply_ui_font(add_btn, 14, "bold")
	_UIIcons.apply_button_icon(add_btn, "plus", 15, Color("#F8FAFC"))
	add_btn.pressed.connect(_add_player_pressed)
	add_controls_hbox.add_child(add_btn)

	# Footer Buttons
	var reset_scores_btn := _modal_frame.add_footer_button("Restart Match", "secondary", func():
		emit_signal("reset_match_requested")
		close_modal()
	, 150.0)
	_UIIcons.apply_button_icon(reset_scores_btn, "refresh", 15, ThemeManager.COLOR_TEXT_SECONDARY)

	var done_btn := _modal_frame.add_footer_button("LAUNCH / DONE", "primary", close_modal, 170.0)
	_UIIcons.apply_button_icon(done_btn, "play_triangle", 15, Color("#F8FAFC"))


func _add_guest_player() -> void:
	if players.size() >= max_players:
		return
	var guest_name := "Guest %d" % (players.size() + 1)
	_append_player_named(guest_name, false)


func _add_all_registered_players() -> void:
	if not has_node("/root/MultiplayerManager"):
		return
	var mp = get_node("/root/MultiplayerManager")
	if not mp.has_method("get_registered_players"):
		return
	var reg: Array = mp.get_registered_players()
	for r in reg:
		if players.size() >= max_players:
			break
		var r_name := str(r.get("name", "")).strip_edges()
		if r_name.is_empty():
			continue
		var exists := false
		for p in players:
			if str(p.get("name", "")).to_lower() == r_name.to_lower():
				exists = true
				break
		if not exists:
			_append_player_named(r_name, false)


func _refresh_players_list() -> void:
	if player_list_vbox == null:
		return

	for child in player_list_vbox.get_children():
		child.queue_free()

	for i in range(players.size()):
		var p = players[i]
		var p_name = str(p.get("name", "Player %d" % (i + 1)))
		var p_color = p.get("color", get_player_color(i))
		var completed_count = 0
		if p.has("completed") and p["completed"] is Array:
			completed_count = p["completed"].count(true)
		var shots_count = int(p.get("shots", 0))

		var row_panel := PanelContainer.new()
		ThemeManager.apply_table_row_style(row_panel, i % 2 == 0, i == active_player_index, p_color)
		player_list_vbox.add_child(row_panel)

		var row_hbox := HBoxContainer.new()
		row_hbox.add_theme_constant_override("separation", 12)
		row_panel.add_child(row_hbox)

		# Circular Avatar / Index Badge
		var badge_panel := PanelContainer.new()
		badge_panel.custom_minimum_size = Vector2(36, 36)
		badge_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var badge_style := StyleBoxFlat.new()
		badge_style.bg_color = p_color
		badge_style.set_corner_radius_all(99)
		badge_panel.add_theme_stylebox_override("panel", badge_style)
		row_hbox.add_child(badge_panel)

		var badge := Label.new()
		badge.text = "P%d" % (i + 1)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ThemeManager.apply_mono_font(badge, 12, "bold")
		badge.add_theme_color_override("font_color", Color("#070C12"))
		badge_panel.add_child(badge)

		# Player Name
		var name_lbl := Label.new()
		name_lbl.text = p_name
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ThemeManager.apply_ui_font(name_lbl, 16, "semibold")
		name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
		row_hbox.add_child(name_lbl)

		# Active Turn Indicator (Zero Emoji)
		if i == active_player_index:
			var turn_hbox := HBoxContainer.new()
			turn_hbox.add_theme_constant_override("separation", 4)
			turn_hbox.add_child(_UIIcons.create_icon_rect("target_reticle", 14, p_color))
			var turn_badge := Label.new()
			turn_badge.text = "CURRENT TURN"
			ThemeManager.apply_ui_font(turn_badge, 11, "bold")
			turn_badge.add_theme_color_override("font_color", p_color)
			turn_hbox.add_child(turn_badge)
			row_hbox.add_child(turn_hbox)

		# Progress Indicator
		var progress_lbl := Label.new()
		progress_lbl.text = "%d/%d  (%d shots)" % [completed_count, total_targets, shots_count]
		ThemeManager.apply_mono_font(progress_lbl, 12, "medium")
		progress_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		row_hbox.add_child(progress_lbl)

		# Delete Button
		var del_btn := Button.new()
		del_btn.text = ""
		del_btn.focus_mode = Control.FOCUS_ALL
		del_btn.custom_minimum_size = Vector2(38, 38)
		if players.size() <= min_players:
			del_btn.disabled = true
			del_btn.tooltip_text = "Minimum %d players required" % min_players
			ThemeManager.apply_nav_button_style(del_btn, 8)
			_UIIcons.apply_button_icon(del_btn, "trash", 15, ThemeManager.COLOR_TEXT_DIM)
		else:
			ThemeManager.apply_danger_button_style(del_btn, 8)
			_UIIcons.apply_button_icon(del_btn, "trash", 15, Color("#F8FAFC"))
			del_btn.pressed.connect(func(remove_idx = i):
				_remove_player(remove_idx)
			)
		row_hbox.add_child(del_btn)

	if add_btn != null:
		add_btn.disabled = (players.size() >= max_players)
		if players.size() >= max_players:
			add_btn.tooltip_text = "Maximum %d players reached" % max_players
		else:
			add_btn.tooltip_text = ""


func _refresh_registered_dropdown() -> void:
	if registered_opt == null:
		return

	registered_opt.clear()
	registered_opt.add_item("Custom Name...", 0)

	var registered = []
	if has_node("/root/MultiplayerManager"):
		var mp = get_node("/root/MultiplayerManager")
		if mp.has_method("get_registered_players"):
			registered = mp.get_registered_players()

	var existing_names = []
	for p in players:
		existing_names.append(str(p.get("name", "")).to_lower())

	var item_idx = 1
	for reg in registered:
		var reg_name = str(reg.get("name", ""))
		if not reg_name.is_empty() and not existing_names.has(reg_name.to_lower()):
			registered_opt.add_item(reg_name, item_idx)
			item_idx += 1

	registered_opt.selected = 0
	if name_input != null:
		name_input.visible = true


func _on_registered_opt_selected(index: int) -> void:
	if index == 0:
		name_input.visible = true
		name_input.call_deferred("grab_focus")
	else:
		name_input.visible = false


func _add_player_pressed() -> void:
	if players.size() >= max_players:
		return

	var chosen_name = ""
	if registered_opt.selected > 0:
		chosen_name = registered_opt.get_item_text(registered_opt.selected)
	else:
		chosen_name = name_input.text.strip_edges()

	if chosen_name.is_empty():
		chosen_name = "Player %d" % (players.size() + 1)

	_append_player_named(chosen_name, true)
	name_input.clear()


func _append_player_named(chosen_name: String, register_persistently: bool) -> void:
	var existing_names = []
	for p in players:
		existing_names.append(str(p.get("name", "")).to_lower())
	if existing_names.has(chosen_name.to_lower()):
		var suffix = 2
		var test_name = "%s (%d)" % [chosen_name, suffix]
		while existing_names.has(test_name.to_lower()):
			suffix += 1
			test_name = "%s (%d)" % [chosen_name, suffix]
		chosen_name = test_name

	var new_player = create_player(chosen_name, players.size(), total_targets)
	if has_node("/root/MultiplayerManager"):
		var mp = get_node("/root/MultiplayerManager")
		if mp.has_method("get_player_handedness"):
			new_player["handedness"] = mp.get_player_handedness(chosen_name)
		if mp.has_method("get_player_ball_type"):
			new_player["ball_type"] = mp.get_player_ball_type(chosen_name)
	players.append(new_player)

	if register_persistently and has_node("/root/MultiplayerManager"):
		var mp = get_node("/root/MultiplayerManager")
		if mp.has_method("register_player"):
			mp.register_player(chosen_name)

	_refresh_players_list()
	_refresh_registered_dropdown()
	emit_signal("players_changed", players)


func _remove_player(idx: int) -> void:
	if players.size() <= min_players or idx < 0 or idx >= players.size():
		return

	players.remove_at(idx)
	for i in range(players.size()):
		players[i]["color"] = get_player_color(i)

	if active_player_index >= players.size():
		active_player_index = 0

	_refresh_players_list()
	_refresh_registered_dropdown()
	emit_signal("players_changed", players)
