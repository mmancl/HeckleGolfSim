extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")

signal dropdown_visibility_changed(is_open: bool)

const ALL_DEFAULT_CLUBS: Array[String] = [
	"Dr", "3w", "5w", "2H", "3H", "4H", "1i", "2i", "3i", "4i",
	"5i", "6i", "7i", "8i", "9i", "Pw", "Gw", "Sw", "Lw", "Pt"
]

var clubs: Array[String] = [
	"Dr", "3w", "5w", "2H", "3H", "4H", "1i", "2i", "3i", "4i",
	"5i", "6i", "7i", "8i", "9i", "Pw", "Gw", "Sw", "Lw", "Pt"
]
var current_club: Button = null
var club_button: Button = null
var grid_container: GridContainer = null
var active_player_name: String = ""
var _drawer_bg: Panel = null

# Sizing constants
const DEFAULT_TOGGLE_WIDTH: float = 256.0
const DEFAULT_TOGGLE_HEIGHT: float = 52.0
const CLUB_BUTTON_SIZE: Vector2 = Vector2(82, 70)
const CLUB_BUTTON_FONT_SIZE: int = 18
const GRID_COLUMNS: int = 4
const GRID_H_SEPARATION: int = 8
const GRID_V_SEPARATION: int = 8
const GRID_OFFSET_TOP: float = 8.0
const DRAWER_PAD: float = 10.0

# Design system v2 colors
const BUTTON_BG_NORMAL = Color(0.059, 0.102, 0.157, 0.92)
const BUTTON_BG_HOVER = Color(0.102, 0.169, 0.251, 0.96)
const BUTTON_BG_PRESSED = Color(0.039, 0.067, 0.106, 0.98)
const BUTTON_BG_SELECTED = Color(0.039, 0.220, 0.160, 0.96)
const BUTTON_BORDER = Color(0.58, 0.64, 0.72, 0.22)
const BUTTON_FONT_SELECTED = Color("#F8FAFC")


func _get_grid_width() -> float:
	return float(GRID_COLUMNS * CLUB_BUTTON_SIZE.x + (GRID_COLUMNS - 1) * GRID_H_SEPARATION) + DRAWER_PAD * 2.0


func _get_grid_height() -> float:
	var rows = int(ceil(float(clubs.size()) / float(GRID_COLUMNS)))
	if rows <= 0:
		rows = 1
	return float(rows * CLUB_BUTTON_SIZE.y + (rows - 1) * GRID_V_SEPARATION) + DRAWER_PAD * 2.0


func _ready() -> void:
	z_index = 0
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	grid_container = $MarginContainer/VBoxContainer/DropdownWrapper/GridContainer

	var vbox = $MarginContainer/VBoxContainer
	var title = vbox.get_node_or_null("Title")
	if title != null:
		title.visible = false
	var margin = $MarginContainer
	if margin != null:
		margin.add_theme_constant_override("margin_left", 0)
		margin.add_theme_constant_override("margin_right", 0)
		margin.add_theme_constant_override("margin_top", 0)
		margin.add_theme_constant_override("margin_bottom", 0)

	var wrapper = get_node_or_null("MarginContainer/VBoxContainer/DropdownWrapper")
	if wrapper != null:
		_drawer_bg = Panel.new()
		_drawer_bg.name = "DrawerBackdrop"
		_drawer_bg.visible = false
		_drawer_bg.mouse_filter = Control.MOUSE_FILTER_STOP
		var bg_style := StyleBoxFlat.new()
		bg_style.bg_color = Color(0.039, 0.067, 0.106, 0.95)
		bg_style.border_color = Color(0.58, 0.64, 0.72, 0.28)
		bg_style.set_border_width_all(1)
		bg_style.border_width_top = 2
		bg_style.set_corner_radius_all(12)
		bg_style.shadow_color = Color(0, 0, 0, 0.55)
		bg_style.shadow_size = 16
		_drawer_bg.add_theme_stylebox_override("panel", bg_style)
		wrapper.add_child(_drawer_bg)
		wrapper.move_child(_drawer_bg, 0)

	if grid_container != null:
		grid_container.columns = GRID_COLUMNS
		grid_container.add_theme_constant_override("h_separation", GRID_H_SEPARATION)
		grid_container.add_theme_constant_override("v_separation", GRID_V_SEPARATION)
		grid_container.offset_left = DRAWER_PAD
		grid_container.offset_right = -DRAWER_PAD
		grid_container.offset_top = GRID_OFFSET_TOP + DRAWER_PAD
		grid_container.offset_bottom = _get_grid_height() + GRID_OFFSET_TOP - DRAWER_PAD

	_create_club_display_button()
	_create_club_buttons()
	if grid_container != null:
		grid_container.visible = false
		if grid_container.get_child_count() > 0:
			current_club = grid_container.get_child(0)
			_set_button_selected(current_club)
			_update_display_button_text(current_club.text)
			EventBus.emit_signal("club_selected", current_club.text)

	var mp = get_node_or_null("/root/MultiplayerManager")
	if mp != null:
		if not mp.active_player_changed.is_connected(_on_active_player_changed):
			mp.active_player_changed.connect(_on_active_player_changed)
		if mp.has_signal("player_bag_changed") and not mp.player_bag_changed.is_connected(_on_player_bag_changed):
			mp.player_bag_changed.connect(_on_player_bag_changed)

	refresh_clubs()

	if is_inside_tree() and has_node("/root/KeybindingManager"):
		KeybindingManager.keybindings_changed.connect(_update_tooltip)
	_update_tooltip()


func _format_club_display_name(club_code: String) -> String:
	return "CLUB  %s" % club_code


func _update_display_button_text(club_code: String) -> void:
	if club_button == null:
		return
	var avg_yds := _get_club_avg_carry_yds(club_code)
	if avg_yds > 0:
		club_button.text = "CLUB: %s  •  %d YDS" % [club_code, avg_yds]
	else:
		club_button.text = "CLUB: %s" % club_code


func _get_club_avg_carry_yds(club_code: String) -> int:
	var mp = get_node_or_null("/root/MultiplayerManager")
	if mp == null or not mp.has_method("get_player_club_averages"):
		return 0
	var p_name := active_player_name if not active_player_name.is_empty() else _detect_current_player_name()
	if p_name.is_empty():
		return 0
	var avgs: Variant = mp.call("get_player_club_averages", p_name)
	if avgs is Dictionary and avgs.has(club_code):
		var entry: Variant = avgs[club_code]
		if entry is Dictionary:
			var carry_m := float(entry.get("carry_m", entry.get("avg_carry_m", 0.0)))
			if carry_m > 1.0:
				return int(round(carry_m * 1.09361))
			var carry_y := float(entry.get("carry_yds", entry.get("avg_carry_yds", 0.0)))
			if carry_y > 1.0:
				return int(round(carry_y))
	return 0


func set_available_clubs(new_clubs: Array) -> void:
	var target_clubs: Array[String] = []
	if new_clubs.is_empty():
		target_clubs = ALL_DEFAULT_CLUBS.duplicate()
	else:
		for std in ALL_DEFAULT_CLUBS:
			if new_clubs.has(std):
				target_clubs.append(std)
		for c in new_clubs:
			var c_str = str(c)
			if not target_clubs.has(c_str):
				target_clubs.append(c_str)

	if target_clubs.is_empty():
		target_clubs = ALL_DEFAULT_CLUBS.duplicate()

	var prev_selected_name = get_current_club_name()
	var was_clubs_equal = (target_clubs == clubs)

	clubs = target_clubs

	if grid_container == null:
		return

	if not was_clubs_equal or grid_container.get_child_count() != clubs.size():
		for child in grid_container.get_children():
			grid_container.remove_child(child)
			child.queue_free()

		_create_club_buttons()

	grid_container.offset_bottom = _get_grid_height() + GRID_OFFSET_TOP - DRAWER_PAD
	var wrapper = get_node_or_null("MarginContainer/VBoxContainer/DropdownWrapper")
	if wrapper != null and grid_container.visible:
		var grid_w = _get_grid_width()
		var grid_h = _get_grid_height() + GRID_OFFSET_TOP
		wrapper.custom_minimum_size = Vector2(grid_w, grid_h)
		if _drawer_bg != null:
			_drawer_bg.position = Vector2(0, GRID_OFFSET_TOP)
			_drawer_bg.size = Vector2(grid_w, _get_grid_height())
		dropdown_visibility_changed.emit(true)

	var target_btn: Button = null
	for child in grid_container.get_children():
		if child is Button and child.text == prev_selected_name:
			target_btn = child
			break

	if target_btn != null:
		if current_club != target_btn:
			if current_club != null:
				_set_button_deselected(current_club)
			current_club = target_btn
			_set_button_selected(current_club)
		_update_display_button_text(current_club.text)
	else:
		if grid_container.get_child_count() > 0:
			var first_btn = grid_container.get_child(0) as Button
			if first_btn != null:
				if current_club != null:
					_set_button_deselected(current_club)
				current_club = first_btn
				_set_button_selected(current_club)
				_update_display_button_text(current_club.text)
				EventBus.emit_signal("club_selected", current_club.text)


func update_bag_for_player(player_name: String) -> void:
	active_player_name = player_name
	var mp = get_node_or_null("/root/MultiplayerManager")
	var bag: Array = []
	if mp != null and not player_name.is_empty():
		bag = mp.get_player_bag(player_name)
	set_available_clubs(bag)


func refresh_clubs() -> void:
	var p_name = active_player_name
	if p_name.is_empty():
		p_name = _detect_current_player_name()
	if not p_name.is_empty():
		update_bag_for_player(p_name)
	else:
		set_available_clubs([])


func _detect_current_player_name() -> String:
	var mp = get_node_or_null("/root/MultiplayerManager")
	if mp != null and not mp.players.is_empty():
		var ap = mp.get_active_player()
		if not ap.is_empty() and not ap.get("name", "").is_empty():
			return ap.get("name", "")
	var curr = get_parent() if is_inside_tree() else null
	while curr != null and is_instance_valid(curr):
		if curr.has_method("get_selected_player_name"):
			var sel = curr.get_selected_player_name()
			if not sel.is_empty():
				return sel
		if not curr.is_inside_tree():
			break
		curr = curr.get_parent()
	if mp != null and mp.has_method("get_default_range_profile_name"):
		return mp.get_default_range_profile_name()
	return ""


func _on_active_player_changed(player: Dictionary) -> void:
	var p_name = player.get("name", "")
	var bag = player.get("bag", [])
	if bag.is_empty() and not p_name.is_empty():
		var mp = get_node_or_null("/root/MultiplayerManager")
		if mp != null:
			bag = mp.get_player_bag(p_name)
	active_player_name = p_name
	set_available_clubs(bag)


func _on_player_bag_changed(player_name: String, bag: Array) -> void:
	var cur_name = active_player_name
	if cur_name.is_empty():
		cur_name = _detect_current_player_name()
	if cur_name.to_lower() == player_name.to_lower() or cur_name.is_empty():
		set_available_clubs(bag)


func _update_tooltip() -> void:
	if club_button != null and is_instance_valid(club_button) and is_inside_tree() and has_node("/root/KeybindingManager"):
		var km = get_node("/root/KeybindingManager")
		var prev_k = km.get_action_summary_str("prev_club")
		var next_k = km.get_action_summary_str("next_club")
		club_button.tooltip_text = "Select Club [Prev: %s, Next: %s]" % [prev_k, next_k]


func _input(event: InputEvent) -> void:
	if not grid_container.visible:
		return
	var global_mouse_pos = get_global_mouse_position()
	var selector_rect = get_global_rect()
	var grid_rect = _drawer_bg.get_global_rect() if (_drawer_bg != null and _drawer_bg.visible) else grid_container.get_global_rect()
	var is_over_selector = selector_rect.has_point(global_mouse_pos) or grid_rect.has_point(global_mouse_pos)

	if event is InputEventMouseButton:
		if not is_over_selector:
			if event.pressed:
				_toggle_grid_visibility()
			get_tree().root.set_input_as_handled()
			return

	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE):
		_toggle_grid_visibility()
		get_viewport().set_input_as_handled()
		return


func _create_club_display_button() -> void:
	club_button = Button.new()
	club_button.name = "ClubDisplayButton"
	club_button.text = "CLUB: " + clubs[0]
	club_button.custom_minimum_size = Vector2(DEFAULT_TOGGLE_WIDTH, DEFAULT_TOGGLE_HEIGHT)
	club_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	club_button.focus_mode = Control.FOCUS_ALL
	club_button.theme = _create_display_button_theme()
	_UIIcons.apply_button_icon(club_button, "golf_bag", 18, ThemeManager.COLOR_ACCENT_EMERALD)
	club_button.pressed.connect(_on_display_button_pressed)
	_update_tooltip()

	$MarginContainer/VBoxContainer.add_child(club_button)
	$MarginContainer/VBoxContainer.move_child(club_button, 1)


func _get_club_category_color(club_code: String) -> Color:
	var c := club_code.to_lower()
	if c == "dr" or c.ends_with("w") and not c.ends_with("pw") and not c.ends_with("gw") and not c.ends_with("sw") and not c.ends_with("lw"):
		return ThemeManager.COLOR_ACCENT_GOLD
	if c.ends_with("h"):
		return ThemeManager.COLOR_ACCENT_CYAN
	if c.ends_with("i"):
		return ThemeManager.COLOR_TEXT_SECONDARY
	if c == "pt":
		return ThemeManager.COLOR_ACCENT_EMERALD
	return ThemeManager.COLOR_ACCENT_CYAN_BRIGHT


func _create_club_buttons() -> void:
	var button_theme = _create_club_button_theme()
	for i in range(clubs.size()):
		var c_code: String = clubs[i]
		var button = Button.new()
		button.text = c_code
		button.custom_minimum_size = CLUB_BUTTON_SIZE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_ALL
		button.theme = button_theme
		button.add_theme_font_override("font", ThemeManager.get_mono_font("bold"))

		# Subtle category top accent bar + average carry label inside chip
		var cat_bar := ColorRect.new()
		cat_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cat_bar.color = _get_club_category_color(c_code)
		cat_bar.anchor_left = 0.0
		cat_bar.anchor_right = 1.0
		cat_bar.anchor_top = 0.0
		cat_bar.anchor_bottom = 0.0
		cat_bar.offset_left = 12
		cat_bar.offset_right = -12
		cat_bar.offset_top = 2
		cat_bar.offset_bottom = 4
		button.add_child(cat_bar)

		var avg_yds := _get_club_avg_carry_yds(c_code)
		if avg_yds > 0:
			var avg_lbl := Label.new()
			avg_lbl.text = "%dy" % avg_yds
			avg_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			avg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			avg_lbl.anchor_left = 0.0
			avg_lbl.anchor_right = 1.0
			avg_lbl.anchor_top = 1.0
			avg_lbl.anchor_bottom = 1.0
			avg_lbl.offset_top = -17
			avg_lbl.offset_bottom = -2
			ThemeManager.apply_mono_font(avg_lbl, 10, "medium")
			avg_lbl.add_theme_color_override("font_color", Color("#94A3B8"))
			button.add_child(avg_lbl)

		button.pressed.connect(_on_club_button_pressed.bindv([button]))
		grid_container.add_child(button)


func _create_club_button_theme() -> Theme:
	var button_theme = Theme.new()
	button_theme.set_font("font", "Button", ThemeManager.get_mono_font("bold"))
	button_theme.set_font_size("font_size", "Button", CLUB_BUTTON_FONT_SIZE)

	var normal_style = _create_button_style(BUTTON_BG_NORMAL, BUTTON_BORDER)
	button_theme.set_stylebox("normal", "Button", normal_style)

	var hover_style = _create_button_style(BUTTON_BG_HOVER, Color(ThemeManager.COLOR_ACCENT_CYAN.r, ThemeManager.COLOR_ACCENT_CYAN.g, ThemeManager.COLOR_ACCENT_CYAN.b, 0.55))
	button_theme.set_stylebox("hover", "Button", hover_style)

	var pressed_style = _create_button_style(BUTTON_BG_PRESSED, ThemeManager.COLOR_ACCENT_CYAN)
	button_theme.set_stylebox("pressed", "Button", pressed_style)

	var focus_style = hover_style.duplicate()
	focus_style.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus_style.set_border_width_all(2)
	button_theme.set_stylebox("focus", "Button", focus_style)

	return button_theme


func _create_button_style(bg_color: Color, border_color: Color = BUTTON_BORDER, border_w: int = 1) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.set_corner_radius_all(10)
	style.border_color = border_color
	style.set_border_width_all(border_w)
	return style


func _create_display_button_theme() -> Theme:
	var display_theme = Theme.new()
	display_theme.set_font("font", "Button", ThemeManager.get_display_font("bold"))
	display_theme.set_font_size("font_size", "Button", 19)

	var normal_style = StyleBoxFlat.new()
	normal_style.bg_color = Color(0.055, 0.095, 0.145, 0.92)
	normal_style.border_color = Color(ThemeManager.COLOR_ACCENT_EMERALD.r, ThemeManager.COLOR_ACCENT_EMERALD.g, ThemeManager.COLOR_ACCENT_EMERALD.b, 0.55)
	normal_style.set_border_width_all(1)
	normal_style.border_width_top = 2
	normal_style.set_corner_radius_all(12)
	normal_style.content_margin_left = 14
	normal_style.content_margin_right = 14
	normal_style.content_margin_top = 8
	normal_style.content_margin_bottom = 8
	normal_style.shadow_color = Color(0, 0, 0, 0.35)
	normal_style.shadow_size = 8
	display_theme.set_stylebox("normal", "Button", normal_style)

	var hover_style = normal_style.duplicate()
	hover_style.bg_color = Color(0.085, 0.145, 0.215, 0.96)
	hover_style.border_color = ThemeManager.COLOR_ACCENT_EMERALD
	display_theme.set_stylebox("hover", "Button", hover_style)

	var pressed_style = normal_style.duplicate()
	pressed_style.bg_color = Color(0.04, 0.075, 0.115, 0.98)
	display_theme.set_stylebox("pressed", "Button", pressed_style)

	var focus_style = hover_style.duplicate()
	focus_style.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus_style.set_border_width_all(2)
	display_theme.set_stylebox("focus", "Button", focus_style)

	return display_theme


func _toggle_grid_visibility() -> void:
	grid_container.visible = not grid_container.visible
	var wrapper = get_node_or_null("MarginContainer/VBoxContainer/DropdownWrapper")
	var grid_w = _get_grid_width()
	var grid_h = _get_grid_height() + GRID_OFFSET_TOP

	if wrapper != null:
		var vbox_ctrl := get_node_or_null("MarginContainer/VBoxContainer")
		var is_bottom_anchored := (anchor_top >= 0.99)
		if grid_container.visible:
			z_index = 20
			grid_container.set_meta("on_focus_lock_popped", Callable(self, "_on_focus_lock_popped"))
			wrapper.custom_minimum_size = Vector2(grid_w, grid_h)
			custom_minimum_size.x = grid_w
			if is_bottom_anchored and vbox_ctrl != null and club_button != null:
				vbox_ctrl.move_child(wrapper, 0)
				if _drawer_bg != null:
					_drawer_bg.visible = true
					_drawer_bg.position = Vector2(0, 0)
					_drawer_bg.size = Vector2(grid_w, _get_grid_height())
				grid_container.offset_top = DRAWER_PAD
				grid_container.offset_bottom = _get_grid_height() - DRAWER_PAD
				offset_top = offset_bottom - (DEFAULT_TOGGLE_HEIGHT + grid_h)
			else:
				if vbox_ctrl != null and club_button != null:
					vbox_ctrl.move_child(club_button, 1)
					vbox_ctrl.move_child(wrapper, 2)
				if _drawer_bg != null:
					_drawer_bg.visible = true
					_drawer_bg.position = Vector2(0, GRID_OFFSET_TOP)
					_drawer_bg.size = Vector2(grid_w, _get_grid_height())
				grid_container.offset_top = GRID_OFFSET_TOP + DRAWER_PAD
				grid_container.offset_bottom = _get_grid_height() + GRID_OFFSET_TOP - DRAWER_PAD
			if anchor_left == 1.0 and anchor_right == 1.0:
				offset_left = offset_right - grid_w
			_UIMotion.fade_slide_in(wrapper, 6.0, 0.14)
			if has_node("/root/UIFocusGuard"):
				get_node("/root/UIFocusGuard").push_lock(grid_container)
			if current_club != null and is_instance_valid(current_club):
				current_club.call_deferred("grab_focus")
			elif grid_container.get_child_count() > 0:
				var first_child = grid_container.get_child(0) as Control
				if first_child != null:
					first_child.call_deferred("grab_focus")
		else:
			z_index = 0
			if _drawer_bg != null:
				_drawer_bg.visible = false
			var current_right = offset_right
			wrapper.custom_minimum_size = Vector2(DEFAULT_TOGGLE_WIDTH, 0)
			custom_minimum_size.x = DEFAULT_TOGGLE_WIDTH
			if is_bottom_anchored:
				offset_top = offset_bottom - DEFAULT_TOGGLE_HEIGHT
			if anchor_left == 1.0 and anchor_right == 1.0:
				offset_right = current_right
				offset_left = current_right - DEFAULT_TOGGLE_WIDTH
			if has_node("/root/UIFocusGuard"):
				var guard = get_node("/root/UIFocusGuard")
				if guard.current_lock_root() == grid_container:
					guard.pop_lock(false)
			var cur_f = get_viewport().gui_get_focus_owner() if get_viewport() != null else null
			var had_focus = (cur_f != null and (cur_f == club_button or (grid_container != null and grid_container.is_ancestor_of(cur_f))))
			if had_focus and club_button != null and is_instance_valid(club_button):
				club_button.call_deferred("grab_focus")
			elif cur_f != null and (cur_f == club_button or (grid_container != null and grid_container.is_ancestor_of(cur_f))):
				var vp = get_viewport()
				if vp != null:
					vp.gui_release_focus()
	dropdown_visibility_changed.emit(grid_container.visible)


func is_dropdown_open() -> bool:
	return grid_container != null and grid_container.visible


func get_dropdown_bottom_y() -> float:
	if not is_dropdown_open():
		return offset_bottom
	var btn_h := club_button.size.y if (club_button != null and club_button.size.y > 0.0) else DEFAULT_TOGGLE_HEIGHT
	var computed_bottom := offset_top + btn_h + GRID_OFFSET_TOP + _get_grid_height()
	if _drawer_bg != null and _drawer_bg.visible and _drawer_bg.size.y > 0.0:
		var bg_rect := _drawer_bg.get_global_rect()
		if bg_rect.size.y > 0.0 and bg_rect.end.y > offset_bottom:
			return maxf(computed_bottom, bg_rect.end.y)
	return computed_bottom


func close_grid() -> void:
	if grid_container != null and grid_container.visible:
		_toggle_grid_visibility()


func _on_focus_lock_popped() -> void:
	if grid_container != null and grid_container.visible:
		_toggle_grid_visibility()


func _on_display_button_pressed() -> void:
	_toggle_grid_visibility()


func _on_club_button_pressed(button: Button) -> void:
	if current_club:
		_set_button_deselected(current_club)

	_update_display_button_text(button.text)

	current_club = button
	_set_button_selected(current_club)

	_toggle_grid_visibility()

	EventBus.emit_signal("club_selected", current_club.text)


func _set_button_selected(button: Button) -> void:
	button.add_theme_color_override("font_color", BUTTON_FONT_SELECTED)
	var selected_style = _create_selected_button_style()
	button.add_theme_stylebox_override("normal", selected_style)


func _set_button_deselected(button: Button) -> void:
	button.remove_theme_color_override("font_color")
	button.remove_theme_stylebox_override("normal")


func _create_selected_button_style() -> StyleBoxFlat:
	return _create_button_style(BUTTON_BG_SELECTED, ThemeManager.COLOR_ACCENT_EMERALD, 2)


func select_club_by_name(club_name: String) -> void:
	if not grid_container:
		return
	var target_btn: Button = null
	for child in grid_container.get_children():
		if child is Button and child.text == club_name:
			target_btn = child
			break

	if target_btn != null and target_btn != current_club:
		if current_club:
			_set_button_deselected(current_club)
		_update_display_button_text(target_btn.text)
		current_club = target_btn
		_set_button_selected(current_club)
		EventBus.emit_signal("club_selected", current_club.text)


func get_current_club_name() -> String:
	if current_club != null:
		return current_club.text
	return clubs[0] if not clubs.is_empty() else ""


func select_next_club() -> void:
	var cur_name = get_current_club_name()
	var idx = clubs.find(cur_name)
	if idx > 0:
		select_club_by_name(clubs[idx - 1])


func select_prev_club() -> void:
	var cur_name = get_current_club_name()
	var idx = clubs.find(cur_name)
	if idx >= 0 and idx < clubs.size() - 1:
		select_club_by_name(clubs[idx + 1])
