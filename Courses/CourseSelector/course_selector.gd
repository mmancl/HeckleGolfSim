extends Control

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")
const _UITabPills = preload("res://UI/Components/ui_tab_pills.gd")
const _UIToast = preload("res://UI/Components/ui_toast.gd")

@onready var _course_list = $ContentPanel/ContentMargin/VBoxContainer/ScrollContainer/CourseList
var _play_button: Button
var _preview_button: Button

var active_tab: String = "Real" # "All", "Real", or "Custom"
var real_tab_btn: Button
var custom_tab_btn: Button
var create_custom_btn: Button

var selected_length: String = "Front 9, Back 9"
var front_9_selected: bool = true
var back_9_selected: bool = true
var extra_holes_selected: bool = false
var front_9_btn: Button
var back_9_btn: Button
var extra_holes_btn: Button

var _filter_pills: _UITabPills
var _search_input: LineEdit
var _delete_button: Button
var _wind_check: CheckButton
var _search_query: String = ""
var _cards_scroll: ScrollContainer
var _cards_vbox: VBoxContainer
var _card_buttons: Array[Button] = []
var _empty_label: Label
var _course_thumb_cache: Dictionary = {}
var _course_meta_cache: Dictionary = {}


func _ready() -> void:
	# Upgrade backdrop to full-color photography + directional dark scrim (UH6)
	var bg = get_node_or_null("Background") as TextureRect
	if bg != null:
		var color_bg := "res://assets/images/menu/practice_color.png"
		if ResourceLoader.exists(color_bg):
			bg.texture = load(color_bg)
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		var scrim := TextureRect.new()
		scrim.name = "BroadcastScrim"
		scrim.texture = ThemeManager.create_vertical_scrim_texture(0.75, 0.85, 0.95)
		scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		scrim.stretch_mode = TextureRect.STRETCH_SCALE
		scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(scrim)
		move_child(scrim, bg.get_index() + 1)

	var content_panel = get_node_or_null("ContentPanel") as PanelContainer
	if content_panel != null:
		ThemeManager.apply_broadcast_card_style(content_panel, ThemeManager.COLOR_ACCENT_EMERALD, false, 14, 0)

	var title_lbl = get_node_or_null("ContentPanel/ContentMargin/VBoxContainer/HeaderHBox/TitleLabel") as Label
	if title_lbl != null:
		title_lbl.text = "PRACTICE COURSE"
		ThemeManager.apply_display_font(title_lbl, 34, "bold")
		title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)

	var main_menu_btn = get_node_or_null("ContentPanel/ContentMargin/VBoxContainer/HeaderHBox/MainMenuButton") as Button
	if main_menu_btn != null:
		ThemeManager.apply_nav_button_style(main_menu_btn, 999)
		ThemeManager.apply_ui_font(main_menu_btn, 14, "semibold")
		_UIIcons.apply_button_icon(main_menu_btn, "arrow_left", 16, ThemeManager.COLOR_TEXT_SECONDARY)

	# Keep _course_list hidden as backing model so CourseList API & tests stay 100% intact (UH3)
	_course_list.item_selected.connect(_on_course_selected)
	_course_list.visible = false
	_course_list.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var vbox = $ContentPanel/ContentMargin/VBoxContainer
	if vbox != null:
		var scroll_node = vbox.get_node_or_null("ScrollContainer") as ScrollContainer
		if scroll_node != null:
			_cards_scroll = scroll_node
			_course_list.reparent(self)
			_cards_scroll.follow_focus = true
			_cards_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			ThemeManager.apply_scroll_container_style(_cards_scroll, 14)
			TouchScrollHelper.attach_to(_cards_scroll)

			_cards_vbox = VBoxContainer.new()
			_cards_vbox.name = "CourseCardsVBox"
			_cards_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_cards_vbox.add_theme_constant_override("separation", 10)
			_cards_scroll.add_child(_cards_vbox)

		# Toolbar row: Filter pills + Search + Create Custom + OSM Download + Delete
		var toolbar_panel := PanelContainer.new()
		toolbar_panel.name = "CourseToolbarPanel"
		ThemeManager.apply_broadcast_card_style(toolbar_panel, Color.TRANSPARENT, false, 12, 12)

		var toolbar_vbox := VBoxContainer.new()
		toolbar_vbox.add_theme_constant_override("separation", 10)
		toolbar_panel.add_child(toolbar_vbox)

		var tab_hbox = _create_tab_selector()
		toolbar_vbox.add_child(tab_hbox)

		var search_action_hbox := HBoxContainer.new()
		search_action_hbox.add_theme_constant_override("separation", 10)
		toolbar_vbox.add_child(search_action_hbox)

		_search_input = LineEdit.new()
		_search_input.name = "CourseSearchInput"
		_search_input.placeholder_text = "Search practice courses..."
		_search_input.clear_button_enabled = true
		_search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_search_input.custom_minimum_size = Vector2(0, 44)
		_search_input.right_icon = _UIIcons.get_icon_exact("search", 18)
		ThemeManager.apply_input_style(_search_input, 8)
		ThemeManager.apply_ui_font(_search_input, 14, "regular")
		_search_input.text_changed.connect(func(txt: String):
			_search_query = txt
			_rebuild_cards_from_course_list()
		)
		search_action_hbox.add_child(_search_input)

		var dl_btn := Button.new()
		dl_btn.text = "OSM World Downloader"
		dl_btn.focus_mode = Control.FOCUS_ALL
		dl_btn.custom_minimum_size = Vector2(210, 44)
		ThemeManager.apply_secondary_button_style(dl_btn, 8)
		ThemeManager.apply_ui_font(dl_btn, 14, "semibold")
		_UIIcons.apply_button_icon(dl_btn, "globe", 16, ThemeManager.COLOR_ACCENT_CYAN)
		dl_btn.pressed.connect(func():
			var dialog_scene = load("res://Courses/OsmDownloadDialog/osm_download_dialog.tscn")
			if dialog_scene != null:
				var dialog = dialog_scene.instantiate()
				add_child(dialog)
				dialog.course_downloaded.connect(func(_course_name):
					_request_course_reload()
				)
				dialog.tree_exited.connect(func():
					_request_course_reload()
				)
		)
		search_action_hbox.add_child(dl_btn)

		var delete_btn := Button.new()
		_delete_button = delete_btn
		delete_btn.text = "Delete Course"
		delete_btn.focus_mode = Control.FOCUS_ALL
		delete_btn.custom_minimum_size = Vector2(160, 44)
		ThemeManager.apply_danger_button_style(delete_btn, 8)
		ThemeManager.apply_ui_font(delete_btn, 14, "semibold")
		_UIIcons.apply_button_icon(delete_btn, "trash", 16, Color("#F8FAFC"))
		delete_btn.pressed.connect(_on_delete_course_pressed)
		search_action_hbox.add_child(delete_btn)

		vbox.add_child(toolbar_panel)
		if _cards_scroll != null:
			vbox.move_child(toolbar_panel, _cards_scroll.get_index())

		_empty_label = Label.new()
		_empty_label.visible = false
		_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ThemeManager.apply_ui_font(_empty_label, 15, "medium")
		_empty_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		_empty_label.text = "No courses found for this filter."
		vbox.add_child(_empty_label)
		if _cards_scroll != null:
			vbox.move_child(_empty_label, _cards_scroll.get_index() + 1)

		# Combined options row for hole length and wind simulation
		var options_hbox := HBoxContainer.new()
		options_hbox.add_theme_constant_override("separation", 14)
		options_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var length_selector = _create_length_selector()
		length_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		options_hbox.add_child(length_selector)

		var wind_selector = _create_wind_selector()
		wind_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		options_hbox.add_child(wind_selector)

		vbox.add_child(options_hbox)

		var green_speed_selector = _create_green_speed_selector()
		vbox.add_child(green_speed_selector)

		var footer_hbox := HBoxContainer.new()
		footer_hbox.alignment = BoxContainer.ALIGNMENT_END
		footer_hbox.add_theme_constant_override("separation", 14)

		_preview_button = Button.new()
		_preview_button.text = "Preview Course"
		_preview_button.focus_mode = Control.FOCUS_ALL
		_preview_button.custom_minimum_size = Vector2(210, 54)
		ThemeManager.apply_secondary_button_style(_preview_button, 10)
		ThemeManager.apply_ui_font(_preview_button, 16, "bold")
		_UIIcons.apply_button_icon(_preview_button, "eye", 18, ThemeManager.COLOR_ACCENT_CYAN)
		_preview_button.disabled = true
		_preview_button.pressed.connect(_on_preview_pressed)

		_play_button = Button.new()
		_play_button.text = "PLAY COURSE"
		_play_button.focus_mode = Control.FOCUS_ALL
		_play_button.custom_minimum_size = Vector2(230, 54)
		ThemeManager.apply_primary_button_style(_play_button, 10)
		ThemeManager.apply_display_font(_play_button, 22, "bold")
		_UIIcons.apply_button_icon(_play_button, "play_triangle", 18, Color("#F8FAFC"))
		_play_button.disabled = true
		_play_button.pressed.connect(_on_play_pressed)

		footer_hbox.add_child(_preview_button)
		footer_hbox.add_child(_play_button)
		vbox.add_child(footer_hbox)

	_switch_course_tab("Real")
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
		if event is InputEventKey and (event.keycode == KEY_BACKSPACE or event.physical_keycode == KEY_BACKSPACE):
			return
		for child in get_children():
			if child.is_visible_in_tree() and (child.name.contains("Dialog") or child.name.contains("Creator")):
				child.queue_free()
				get_viewport().set_input_as_handled()
				return
		_on_main_menu_button_pressed()
		get_viewport().set_input_as_handled()


func _on_main_menu_button_pressed() -> void:
	SceneManager.change_scene("res://UI/MainMenu/main_menu.tscn")


func _on_course_list_item_activated(index: int) -> void:
	var metadata = _course_list.get_item_metadata(index) if index >= 0 and index < _course_list.get_item_count() else {}
	if bool(metadata.get("is_corrupted", false)):
		_UIModalFrame.confirm(
			self,
			"CORRUPTED COURSE SCENE",
			"The course \"%s\" has a corrupted or unreadable scene file.\n\nPlease delete it and redownload it fresh from the Course Catalog." % metadata.get("title", "this course"),
			"OK",
			true,
			Callable(),
			"Close"
		)
		return

	var scene_path: String = _course_list.get_scene_path_for_index(index)
	var config_path: String = _course_list.get_config_path_for_index(index)

	if scene_path.is_empty():
		printerr("[CourseSelector] Play requested with an empty scene_path.")
		return

	if GlobalSettings.practice_mode_primed:
		var players_to_add = [
			{
				"name": "Practice Player",
				"tee": "Blue"
			}
		]
		var file = FileAccess.open(config_path, FileAccess.READ)
		if file != null:
			var json_text = file.get_as_text()
			var json = JSON.new()
			if json.parse(json_text) == OK:
				var config_dict = json.data
				var mp_mgr = get_node_or_null("/root/MultiplayerManager")
				if mp_mgr != null:
					mp_mgr.setup_game(players_to_add, config_dict, scene_path, config_path, selected_length)
					mp_mgr.practice_mode_active = true
					mp_mgr.start_hole()
					print("[PracticeMode] MultiplayerManager primed with single practice player")

	if GlobalSettings != null:
		GlobalSettings.start_round_wind(true)

	SceneManager.load_course(scene_path, config_path)


func _request_course_reload() -> void:
	_course_list.reload_courses("user://courses")
	_rebuild_cards_from_course_list()
	_update_play_button()


func _rebuild_cards_from_course_list() -> void:
	if _cards_vbox == null:
		return
	for c in _cards_vbox.get_children():
		c.queue_free()
	_card_buttons.clear()

	var query := _search_query.strip_edges().to_lower()
	var shown := 0
	var first_valid := -1
	for i in range(_course_list.get_item_count()):
		var meta: Dictionary = _course_list.get_item_metadata(i)
		var title := str(meta.get("title", _course_list.get_item_text(i)))
		if not query.is_empty() and not title.to_lower().contains(query):
			continue
		if first_valid == -1:
			first_valid = i
		var card := _create_course_card(meta, i)
		_cards_vbox.add_child(card)
		_card_buttons.append(card)
		shown += 1

	if _empty_label != null:
		_empty_label.visible = (shown == 0)

	var sel: PackedInt32Array = _course_list.get_selected_items()
	if sel.is_empty() and first_valid >= 0:
		_select_course_idx(first_valid)
	elif not sel.is_empty():
		_sync_card_selection(sel[0])

	_wire_card_focus_neighbors()


func _create_course_card(course: Dictionary, list_idx: int) -> Button:
	var card := Button.new()
	card.name = "PracticeCourseCard_%d" % list_idx
	card.text = ""
	card.focus_mode = Control.FOCUS_ALL
	card.custom_minimum_size = Vector2(0, 96)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.clip_contents = true
	card.set_meta("list_idx", list_idx)
	card.pressed.connect(func():
		_select_course_idx(list_idx)
		_focus_holes_section()
	)
	_UIMotion.bind_card_hover(card, 1.01)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 12)
	hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(hbox)

	var strip := ColorRect.new()
	strip.name = "AccentStrip"
	strip.custom_minimum_size = Vector2(4, 0)
	strip.color = ThemeManager.COLOR_BORDER_SUBTLE
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(strip)

	var thumb_pad := MarginContainer.new()
	thumb_pad.add_theme_constant_override("margin_top", 8)
	thumb_pad.add_theme_constant_override("margin_bottom", 8)
	thumb_pad.mouse_filter = Control.MOUSE_FILTER_PASS
	hbox.add_child(thumb_pad)

	var thumb_rect := TextureRect.new()
	thumb_rect.custom_minimum_size = Vector2(128, 80)
	thumb_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb_rect.mouse_filter = Control.MOUSE_FILTER_PASS
	thumb_rect.texture = _get_course_thumb(course)
	thumb_pad.add_child(thumb_rect)

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	info_vbox.add_theme_constant_override("separation", 4)
	info_vbox.mouse_filter = Control.MOUSE_FILTER_PASS
	hbox.add_child(info_vbox)

	var title_lbl := Label.new()
	var is_corrupt := bool(course.get("is_corrupted", false))
	title_lbl.text = str(course.get("title", "Course")) + (" [Corrupted]" if is_corrupt else "")
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	ThemeManager.apply_display_font(title_lbl, 22, "bold")
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CRIMSON if is_corrupt else ThemeManager.COLOR_TEXT_PRIMARY)
	info_vbox.add_child(title_lbl)

	var meta_lbl := Label.new()
	var meta := _get_course_meta(course)
	var is_custom := bool(course.get("is_custom", false))
	meta_lbl.text = "%s  |  %d HOLES  |  PAR %d" % ["CUSTOM" if is_custom else "REAL COURSE", int(meta["holes"]), int(meta["par"])]
	meta_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	ThemeManager.apply_mono_font(meta_lbl, 12, "medium")
	meta_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	info_vbox.add_child(meta_lbl)

	var right_margin := MarginContainer.new()
	right_margin.add_theme_constant_override("margin_right", 14)
	right_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	hbox.add_child(right_margin)

	var q_play := Button.new()
	q_play.name = "PreviewButton"
	q_play.text = "Preview"
	q_play.focus_mode = Control.FOCUS_ALL
	q_play.custom_minimum_size = Vector2(104, 40)
	q_play.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_secondary_button_style(q_play, 8)
	ThemeManager.apply_ui_font(q_play, 13, "semibold")
	_UIIcons.apply_button_icon(q_play, "eye", 15, ThemeManager.COLOR_ACCENT_CYAN)
	q_play.pressed.connect(func():
		_select_course_idx(list_idx)
		_on_preview_pressed()
	)
	right_margin.add_child(q_play)
	card.set_meta("preview_button", q_play)

	_apply_card_style(card, false)
	return card


func _wire_card_focus_neighbors() -> void:
	if _card_buttons.is_empty():
		if _delete_button != null and is_instance_valid(_delete_button):
			_delete_button.focus_neighbor_bottom = NodePath()
		if _wind_check != null and is_instance_valid(_wind_check):
			_wind_check.focus_neighbor_top = NodePath()
		return

	var count := _card_buttons.size()
	for i in range(count):
		var card := _card_buttons[i]
		if not is_instance_valid(card):
			continue
		var preview_btn := card.get_meta("preview_button", null) as Button
		if preview_btn != null and is_instance_valid(preview_btn):
			card.focus_neighbor_right = card.get_path_to(preview_btn)
			preview_btn.focus_neighbor_left = preview_btn.get_path_to(card)
			preview_btn.focus_neighbor_right = preview_btn.get_path_to(preview_btn)

		if i > 0:
			var prev_card := _card_buttons[i - 1]
			if is_instance_valid(prev_card):
				card.focus_neighbor_top = card.get_path_to(prev_card)
				var prev_preview := prev_card.get_meta("preview_button", null) as Button
				if preview_btn != null and prev_preview != null and is_instance_valid(prev_preview):
					preview_btn.focus_neighbor_top = preview_btn.get_path_to(prev_preview)
		else:
			if _search_input != null and is_instance_valid(_search_input):
				card.focus_neighbor_top = card.get_path_to(_search_input)
			if preview_btn != null and _delete_button != null and is_instance_valid(_delete_button):
				preview_btn.focus_neighbor_top = preview_btn.get_path_to(_delete_button)
				_delete_button.focus_neighbor_bottom = _delete_button.get_path_to(preview_btn)

		if i < count - 1:
			var next_card := _card_buttons[i + 1]
			if is_instance_valid(next_card):
				card.focus_neighbor_bottom = card.get_path_to(next_card)
				var next_preview := next_card.get_meta("preview_button", null) as Button
				if preview_btn != null and next_preview != null and is_instance_valid(next_preview):
					preview_btn.focus_neighbor_bottom = preview_btn.get_path_to(next_preview)
		else:
			if front_9_btn != null and is_instance_valid(front_9_btn):
				card.focus_neighbor_bottom = card.get_path_to(front_9_btn)
			if preview_btn != null and _wind_check != null and is_instance_valid(_wind_check):
				preview_btn.focus_neighbor_bottom = preview_btn.get_path_to(_wind_check)
				_wind_check.focus_neighbor_top = _wind_check.get_path_to(preview_btn)


func _apply_card_style(card: Button, is_sel: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.08, 0.16, 0.17, 0.96) if is_sel else ThemeManager.COLOR_SURFACE_CARD
	n.border_color = ThemeManager.COLOR_ACCENT_EMERALD if is_sel else ThemeManager.COLOR_BORDER_SUBTLE
	n.set_border_width_all(2 if is_sel else 1)
	n.set_corner_radius_all(12)
	var h := n.duplicate()
	h.bg_color = ThemeManager.COLOR_SURFACE_CARD_HOVER
	h.border_color = ThemeManager.COLOR_ACCENT_CYAN
	var f := h.duplicate()
	f.border_color = ThemeManager.COLOR_BORDER_FOCUS
	f.set_border_width_all(2)
	card.add_theme_stylebox_override("normal", n)
	card.add_theme_stylebox_override("hover", h)
	card.add_theme_stylebox_override("pressed", h)
	card.add_theme_stylebox_override("focus", f)
	var strip := card.find_child("AccentStrip", true, false) as ColorRect
	if strip != null:
		strip.color = ThemeManager.COLOR_ACCENT_EMERALD if is_sel else Color(0.58, 0.64, 0.72, 0.20)


func _select_course_idx(list_idx: int) -> void:
	if list_idx < 0 or list_idx >= _course_list.get_item_count():
		return
	_course_list.select(list_idx)
	_sync_card_selection(list_idx)
	_on_course_selected(list_idx)


func _focus_holes_section() -> void:
	for btn in [front_9_btn, back_9_btn, extra_holes_btn]:
		if btn != null and is_instance_valid(btn) and btn.visible and not btn.disabled and btn.focus_mode != Control.FOCUS_NONE:
			btn.grab_focus()
			return


func _sync_card_selection(list_idx: int) -> void:
	for c in _card_buttons:
		if is_instance_valid(c):
			_apply_card_style(c, int(c.get_meta("list_idx", -1)) == list_idx)


func _get_course_thumb(course: Dictionary) -> Texture2D:
	var cfg := str(course.get("config_path", ""))
	if _course_thumb_cache.has(cfg):
		return _course_thumb_cache[cfg]
	var aerial := cfg.get_base_dir().path_join("aerial_course.png")
	if FileAccess.file_exists(aerial):
		var img := Image.load_from_file(aerial)
		if img != null:
			var tex := ImageTexture.create_from_image(img)
			_course_thumb_cache[cfg] = tex
			return tex
	var fb_path := "res://assets/images/menu/airways_small.png"
	var fb: Texture2D = load(fb_path) if ResourceLoader.exists(fb_path) else null
	_course_thumb_cache[cfg] = fb
	return fb


func _get_course_meta(course: Dictionary) -> Dictionary:
	var cfg := str(course.get("config_path", ""))
	if _course_meta_cache.has(cfg):
		return _course_meta_cache[cfg]
	var out := {"holes": 18, "par": 72}
	var f := FileAccess.open(cfg, FileAccess.READ)
	if f != null:
		var parsed = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			var holes: Dictionary = parsed.get("Hole Info", {})
			out["holes"] = holes.size()
			var par_sum := 0
			for h in holes.values():
				if h is Dictionary:
					par_sum += int(h.get("Par", 4))
			if par_sum > 0:
				out["par"] = par_sum
	_course_meta_cache[cfg] = out
	return out


func _on_delete_course_pressed() -> void:
	var selected = _course_list.get_selected_items()
	if selected.is_empty():
		return

	var metadata = _course_list.get_item_metadata(selected[0])
	var config_path: String = metadata.get("config_path", "")
	if config_path.is_empty():
		return
	if not config_path.begins_with("user://"):
		return

	var course_dir = config_path.get_base_dir()
	var course_title = metadata.get("title", course_dir.get_file())

	_UIModalFrame.confirm(
		self,
		"DELETE COURSE",
		"Delete course \"%s\"?\n\nThis will permanently remove all files in:\n%s" % [course_title, course_dir],
		"Delete Course",
		true,
		func():
			_delete_course_dir(course_dir, course_title)
			_UIToast.show_toast(self, "Deleted '%s'" % course_title, "info")
			_request_course_reload()
	)


func _delete_course_dir(dir_path: String, course_title: String = "") -> void:
	CourseValidator._delete_dir_recursive(dir_path)
	print("[CourseSelector] Deleted course directory: %s" % dir_path)
	_delete_user_cached_geometry(dir_path.get_file(), course_title)


func _delete_user_cached_geometry(folder_name: String, course_title: String = "") -> void:
	var user_cache_dir = "user://cached_geometry"
	if not DirAccess.dir_exists_absolute(user_cache_dir):
		return

	var candidates: Array[String] = [
		folder_name,
		folder_name.to_lower(),
		_slugify_name(folder_name),
	]
	if not course_title.is_empty():
		candidates.append(course_title.to_lower().replace(" ", "_"))
		candidates.append(_slugify_name(course_title))

	for cand in candidates:
		if cand.is_empty():
			continue
		for ext in [".json.gz", ".json"]:
			var file_path = user_cache_dir.path_join(cand + ext)
			if FileAccess.file_exists(file_path):
				DirAccess.remove_absolute(file_path)
				print("[CourseSelector] Cleaned up cached geometry file: %s" % file_path)


static func _slugify_name(text: String) -> String:
	var res = ""
	var prev_sep = false
	for ch in text.to_lower():
		if (ch >= 'a' and ch <= 'z') or (ch >= '0' and ch <= '9'):
			res += ch
			prev_sep = false
		elif ch in [' ', '_', '-', '(', ')', '.']:
			if not prev_sep and not res.is_empty():
				res += "_"
				prev_sep = true
	return res.strip_edges().trim_prefix("_").trim_suffix("_")


func _on_course_selected(index: int) -> void:
	_update_play_button()
	_update_course_length_options(index)


func _update_play_button() -> void:
	var has_selection = not _course_list.get_selected_items().is_empty()
	if _play_button != null:
		_play_button.disabled = not has_selection
	if _preview_button != null:
		_preview_button.disabled = not has_selection


func _on_play_pressed() -> void:
	var selected = _course_list.get_selected_items()
	if not selected.is_empty():
		_on_course_list_item_activated(selected[0])


func _on_preview_pressed() -> void:
	var selected = _course_list.get_selected_items()
	if selected.is_empty():
		return

	var idx = selected[0]
	var metadata = _course_list.get_item_metadata(idx)
	var config_path: String = metadata.get("config_path", "")
	var scene_path: String = metadata.get("scene_path", "")

	var dialog_scene = load("res://UI/CoursePreviewDialog/course_preview_dialog.tscn")
	if dialog_scene != null:
		var dialog = dialog_scene.instantiate()
		add_child(dialog)
		dialog.setup(config_path, scene_path)


func _create_length_selector() -> PanelContainer:
	var panel = PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	panel.add_child(hbox)

	var lbl = Label.new()
	lbl.text = "HOLES"
	ThemeManager.apply_display_font(lbl, 18, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	var seg_hbox = HBoxContainer.new()
	seg_hbox.add_theme_constant_override("separation", 2)
	seg_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(seg_hbox)

	front_9_btn = Button.new()
	front_9_btn.text = "Front 9"
	front_9_btn.focus_mode = Control.FOCUS_ALL
	front_9_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	front_9_btn.custom_minimum_size = Vector2(120, 44)
	seg_hbox.add_child(front_9_btn)

	back_9_btn = Button.new()
	back_9_btn.text = "Back 9"
	back_9_btn.focus_mode = Control.FOCUS_ALL
	back_9_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_9_btn.custom_minimum_size = Vector2(120, 44)
	seg_hbox.add_child(back_9_btn)

	extra_holes_btn = Button.new()
	extra_holes_btn.text = "Extra Holes"
	extra_holes_btn.focus_mode = Control.FOCUS_ALL
	extra_holes_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra_holes_btn.custom_minimum_size = Vector2(130, 44)
	seg_hbox.add_child(extra_holes_btn)

	front_9_btn.pressed.connect(func(): _toggle_length("Front 9"))
	back_9_btn.pressed.connect(func(): _toggle_length("Back 9"))
	extra_holes_btn.pressed.connect(func(): _toggle_length("Extra Holes"))

	_update_length_button_styles()
	return panel


func _style_seg_button(btn: Button, position: String, active: bool) -> void:
	var style = StyleBoxFlat.new()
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
	if position == "left":
		style.corner_radius_top_left = 8
		style.corner_radius_bottom_left = 8
	elif position == "right":
		style.corner_radius_top_right = 8
		style.corner_radius_bottom_right = 8
	else:
		style.set_corner_radius_all(3)

	var hover = style.duplicate()
	if not btn.disabled:
		hover.bg_color = style.bg_color.lightened(0.12)
	var focus = hover.duplicate()
	focus.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus.set_border_width_all(2)

	btn.add_theme_stylebox_override("normal", style)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", style)
	btn.add_theme_stylebox_override("focus", focus)
	btn.add_theme_stylebox_override("disabled", style)

	ThemeManager.apply_ui_font(btn, 14, "bold" if active else "semibold")
	if btn.disabled:
		btn.add_theme_color_override("font_disabled_color", ThemeManager.COLOR_TEXT_DIM)
	elif active:
		btn.add_theme_color_override("font_color", Color("#070C12"))
		btn.add_theme_color_override("font_hover_color", Color("#070C12"))
	else:
		btn.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
		btn.add_theme_color_override("font_hover_color", ThemeManager.COLOR_TEXT_PRIMARY)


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
	var course_data = _course_list.get_item_metadata(idx)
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


func _create_green_speed_selector() -> PanelContainer:
	var panel = PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	panel.add_child(hbox)

	var lbl = Label.new()
	lbl.text = "GREEN SPEED"
	ThemeManager.apply_display_font(lbl, 17, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	var slider = HSlider.new()
	slider.min_value = 5.0
	slider.max_value = 16.0
	slider.step = 0.5
	slider.value = GlobalSettings.range_settings.green_speed.value
	slider.custom_minimum_size = Vector2(110, 36 if MobilePerformance.is_mobile() else 28)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_slider_style(slider, 36 if MobilePerformance.is_mobile() else 28, 110)
	hbox.add_child(slider)

	var val_lbl = Label.new()
	val_lbl.text = "%.1f" % slider.value
	ThemeManager.apply_mono_font(val_lbl, 16, "bold")
	val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_EMERALD)
	val_lbl.custom_minimum_size = Vector2(44, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(val_lbl)

	hbox.add_child(VSeparator.new())
	var pin_check = CheckBox.new()
	pin_check.text = "Random Pin"
	ThemeManager.apply_checkbox_style(pin_check)
	ThemeManager.apply_ui_font(pin_check, 15, "semibold")
	pin_check.button_pressed = bool(GlobalSettings.range_settings.random_pin_enabled.value)
	pin_check.toggled.connect(func(on):
		GlobalSettings.range_settings.random_pin_enabled.set_value(on)
		GlobalSettings.save_settings()
	)
	hbox.add_child(pin_check)
	pin_check.focus_neighbor_left = pin_check.get_path_to(slider)

	slider.value_changed.connect(func(val):
		GlobalSettings.range_settings.green_speed.set_value(val)
		val_lbl.text = "%.1f" % val
	)

	GlobalSettings.range_settings.green_speed.setting_changed.connect(_on_green_speed_setting_changed.bind(slider, val_lbl))
	return panel


func _on_green_speed_setting_changed(val: float, slider: HSlider, val_lbl: Label) -> void:
	if slider != null and is_instance_valid(slider) and not is_equal_approx(slider.value, val):
		slider.value = val
	if val_lbl != null and is_instance_valid(val_lbl):
		val_lbl.text = "%.1f" % val


func _create_wind_selector() -> PanelContainer:
	var panel = PanelContainer.new()
	ThemeManager.apply_broadcast_card_style(panel, Color.TRANSPARENT, false, 12, 10)

	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	panel.add_child(hbox)

	var lbl = Label.new()
	lbl.text = "WIND SIMULATION"
	ThemeManager.apply_display_font(lbl, 18, "bold")
	lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(lbl)

	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	var check = CheckButton.new()
	_wind_check = check
	check.custom_minimum_size = Vector2(72, 44)
	check.focus_mode = Control.FOCUS_ALL
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("wind_enabled"):
		check.set_pressed_no_signal(bool(GlobalSettings.range_settings.wind_enabled.value))
	check.toggled.connect(func(enabled: bool):
		if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("wind_enabled"):
			GlobalSettings.range_settings.wind_enabled.set_value(enabled)
			GlobalSettings.save_settings()
	)
	hbox.add_child(check)

	return panel


func _create_tab_selector() -> HBoxContainer:
	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)

	_filter_pills = _UITabPills.new()
	_filter_pills.set_accent_color(ThemeManager.COLOR_ACCENT_EMERALD)
	_filter_pills.set_tabs([
		{"id": "All", "label": "All"},
		{"id": "Real", "label": "Real Courses"},
		{"id": "Custom", "label": "Custom Courses"},
	], active_tab)
	_filter_pills.tab_selected.connect(func(tab_id: String): _switch_course_tab(tab_id))
	hbox.add_child(_filter_pills)

	real_tab_btn = _filter_pills.get_tab_button("Real")
	custom_tab_btn = _filter_pills.get_tab_button("Custom")

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	create_custom_btn = Button.new()
	create_custom_btn.text = "Create Custom Course"
	create_custom_btn.focus_mode = Control.FOCUS_ALL
	create_custom_btn.custom_minimum_size = Vector2(210, 42)
	ThemeManager.apply_secondary_button_style(create_custom_btn, 999)
	ThemeManager.apply_ui_font(create_custom_btn, 14, "bold")
	_UIIcons.apply_button_icon(create_custom_btn, "plus", 16, ThemeManager.COLOR_ACCENT_EMERALD)
	create_custom_btn.pressed.connect(_on_create_custom_pressed)
	hbox.add_child(create_custom_btn)

	return hbox


func _switch_course_tab(tab: String) -> void:
	active_tab = tab
	if _filter_pills != null:
		_filter_pills.select_tab(tab, false)
	if _course_list != null:
		_course_list.set_filter_mode(active_tab)
		_rebuild_cards_from_course_list()
		_update_play_button()


func _on_create_custom_pressed() -> void:
	var dialog_scene = load("res://UI/CustomCourseCreator/custom_course_creator.tscn")
	if dialog_scene != null:
		var dialog = dialog_scene.instantiate()
		add_child(dialog)
		dialog.course_created.connect(func(_new_course):
			_switch_course_tab("Custom")
			_request_course_reload()
		)
