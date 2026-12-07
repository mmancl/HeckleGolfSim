extends Control

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIShellHeader = preload("res://UI/Components/ui_shell_header.gd")


func _ready() -> void:
	name = "MiniGamesMenu"

	var root_bg := ColorRect.new()
	root_bg.color = ThemeManager.COLOR_BG_OBSIDIAN
	root_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root_bg)

	var bg_texture := TextureRect.new()
	bg_texture.name = "Background"
	if ResourceLoader.exists("res://assets/images/menu/minigames_color.png"):
		bg_texture.texture = load("res://assets/images/menu/minigames_color.png")
	else:
		bg_texture.texture = load("res://assets/images/menu/airways_small.png")
	bg_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_texture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_texture.modulate = Color(1, 1, 1, 0.38)
	add_child(bg_texture)

	var scrim := TextureRect.new()
	scrim.texture = ThemeManager.create_vertical_scrim_texture(0.58, 0.76, 0.96)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)

	var main_margin := MarginContainer.new()
	main_margin.add_theme_constant_override("margin_left", 28)
	main_margin.add_theme_constant_override("margin_right", 28)
	main_margin.add_theme_constant_override("margin_top", 22)
	main_margin.add_theme_constant_override("margin_bottom", 24)
	main_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(main_margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 22)
	main_margin.add_child(main_vbox)

	var header = _UIShellHeader.new()
	header.configure("ARCADE & SKILLS", "CHALLENGES & MULTIPLAYER MINIGAMES", "MAIN MENU")
	header.back_pressed.connect(func(): SceneManager.change_scene("res://UI/MainMenu/main_menu.tscn"))
	main_vbox.add_child(header)

	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	ThemeManager.apply_scroll_container_style(scroll)
	main_vbox.add_child(scroll)

	var center_wrap := CenterContainer.new()
	center_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center_wrap)

	var tiles_hbox := HBoxContainer.new()
	tiles_hbox.add_theme_constant_override("separation", 16)
	tiles_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	center_wrap.add_child(tiles_hbox)

	var defs := [
		{
			"title": "Putting Practice",
			"tag": "1–8 PLAYERS • GREEN",
			"icon": "flag_pin",
			"accent": ThemeManager.COLOR_ACCENT_EMERALD,
			"img": "res://assets/images/menu/putting.jpg",
			"desc": "Practice your short game on an undulating green with 8 target holes (5–50 ft). Includes single-player & turn-based putting race.",
			"scene": "res://Courses/Minigames/PuttingPractice/putting_practice.tscn",
		},
		{
			"title": "Chipping Practice",
			"tag": "1–8 PLAYERS • ISLANDS",
			"icon": "target_reticle",
			"accent": ThemeManager.COLOR_ACCENT_CYAN,
			"img": "res://assets/images/menu/chipping.jpg",
			"desc": "Chip onto 7 custom floating island greens (25–200 yds) with retaining walls, sandtraps, and docks. Single & multiplayer battles.",
			"scene": "res://Courses/Minigames/Chipping/chipping.tscn",
		},
		{
			"title": "Loft Control",
			"tag": "1–2 PLAYERS • 3×3 TARGET",
			"icon": "elevation_up",
			"accent": ThemeManager.COLOR_ACCENT_GOLD,
			"img": "res://assets/images/menu/loft_control.jpg",
			"desc": "Shatter a 3x3 grid of glass panes 100 yards out! Control vertical launch angle and trajectory to break all 9 panes (1–2 players).",
			"scene": "res://Courses/Minigames/LoftControl/loft_control.tscn",
		},
		{
			"title": "Shape Practice",
			"tag": "1–8 PLAYERS • SHOT SHAPE",
			"icon": "wind_arrow",
			"accent": ThemeManager.COLOR_ACCENT_CYAN,
			"img": "res://assets/images/menu/shape_control.jpg",
			"desc": "Curve around barrier walls every 25 yards. Launch through the center gate and draw or fade into 50–300 yd target zones.",
			"scene": "res://Courses/Minigames/ShapePractice/shape_practice.tscn",
		},
		{
			"title": "Closest to Pin",
			"tag": "1–8 PLAYERS • PRECISION",
			"icon": "trophy",
			"accent": ThemeManager.COLOR_ACCENT_GOLD,
			"img": "res://assets/images/menu/closest_to_pin.jpg",
			"desc": "Land closest to the flag between 50–200 yards with concentric scoring rings (5 pts to 1 pt) and multiplayer support.",
			"scene": "res://Courses/Minigames/ClosestToPin/closest_to_pin.tscn",
		},
	]

	var btns: Array[Button] = []
	for d in defs:
		var card := _create_minigame_tile(
			d["title"], d["desc"], d["img"], d["tag"], d["icon"], d["accent"],
			func(): SceneManager.change_scene(d["scene"])
		)
		tiles_hbox.add_child(card)
		var btn := card.find_child("PlayButton", true, false) as Button
		if btn != null:
			btns.append(btn)

	for i in range(btns.size()):
		var prev_b := btns[(btns.size() + i - 1) % btns.size()]
		var next_b := btns[(i + 1) % btns.size()]
		btns[i].focus_neighbor_left = btns[i].get_path_to(prev_b)
		btns[i].focus_neighbor_right = btns[i].get_path_to(next_b)

	_UIMotion.stagger_children(tiles_hbox, 0.045, 6)
	call_deferred("_grab_initial_focus")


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
		SceneManager.change_scene("res://UI/MainMenu/main_menu.tscn")
		get_viewport().set_input_as_handled()


func _create_minigame_tile(title: String, desc: String, icon_path: String, tag_text: String, icon_id: String, accent_color: Color, on_click: Callable) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(288, 390)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.clip_contents = true
	panel.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	ThemeManager.apply_broadcast_card_style(panel, accent_color, false, 12, 0)
	_UIMotion.bind_card_hover(panel, 1.018)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 0)
	panel.add_child(outer_vbox)

	# Hero image + dark scrim + top-right icon badge
	var photo_box := Control.new()
	photo_box.custom_minimum_size = Vector2(0, 148)
	outer_vbox.add_child(photo_box)

	var tex := TextureRect.new()
	tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists(icon_path):
		tex.texture = load(icon_path)
	elif FileAccess.file_exists(icon_path):
		var img := Image.load_from_file(icon_path)
		if img != null:
			tex.texture = ImageTexture.create_from_image(img)
	photo_box.add_child(tex)

	var card_scrim := TextureRect.new()
	card_scrim.texture = ThemeManager.create_vertical_scrim_texture(0.15, 0.45, 0.90)
	card_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	photo_box.add_child(card_scrim)

	var badge_row := MarginContainer.new()
	badge_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	badge_row.add_theme_constant_override("margin_left", 12)
	badge_row.add_theme_constant_override("margin_right", 12)
	badge_row.add_theme_constant_override("margin_top", 12)
	badge_row.add_theme_constant_override("margin_bottom", 10)
	photo_box.add_child(badge_row)

	var badge_vbox := VBoxContainer.new()
	badge_row.add_child(badge_vbox)
	var badge_top := HBoxContainer.new()
	badge_vbox.add_child(badge_top)

	var tag_pill := PanelContainer.new()
	ThemeManager.apply_glass_pill_style(tag_pill, Color(accent_color.r, accent_color.g, accent_color.b, 0.45), 6)
	var tag_lbl := Label.new()
	tag_lbl.text = tag_text
	ThemeManager.apply_mono_font(tag_lbl, 11, "bold")
	tag_lbl.add_theme_color_override("font_color", accent_color)
	tag_pill.add_child(tag_lbl)
	badge_top.add_child(tag_pill)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	badge_top.add_child(sp)
	badge_top.add_child(_UIIcons.create_icon_rect(icon_id, 20, accent_color))

	var body_margin := MarginContainer.new()
	body_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_left", 16)
	body_margin.add_theme_constant_override("margin_right", 16)
	body_margin.add_theme_constant_override("margin_top", 14)
	body_margin.add_theme_constant_override("margin_bottom", 16)
	outer_vbox.add_child(body_margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	body_margin.add_child(vbox)

	var name_lbl := Label.new()
	name_lbl.text = title.to_upper()
	ThemeManager.apply_display_font(name_lbl, 24, "bold")
	name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	vbox.add_child(name_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = desc
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(desc_lbl, 13, "regular")
	desc_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc_lbl)

	var play_btn := Button.new()
	play_btn.name = "PlayButton"
	play_btn.text = "PLAY CHALLENGE"
	play_btn.focus_mode = Control.FOCUS_ALL
	play_btn.custom_minimum_size = Vector2(0, 46)
	ThemeManager.apply_primary_button_style(play_btn, 8)
	_UIIcons.apply_button_icon(play_btn, "play_triangle", 15, ThemeManager.COLOR_TEXT_PRIMARY)
	play_btn.pressed.connect(on_click)
	play_btn.focus_entered.connect(func(): ThemeManager.apply_broadcast_card_style(panel, accent_color, true, 12, 0))
	play_btn.focus_exited.connect(func(): ThemeManager.apply_broadcast_card_style(panel, accent_color, false, 12, 0))
	vbox.add_child(play_btn)

	return panel

