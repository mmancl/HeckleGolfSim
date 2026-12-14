extends Node

## HudLayoutManager
## Manages draggable, pop-out, auto-persisted gameplay HUD groups across
## Driving Range, Course Play (Stroke/Match/Multiplayer/Career), Training Arena, and Minigames.

signal edit_mode_changed(enabled: bool)
signal layout_changed(group_id: String)

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

const DEFAULT_LAYOUT_FILE := "user://hud_layout.json"
const LAYOUT_VERSION := 1
const WINDOW_POLL_INTERVAL := 0.4
const SAVE_DEBOUNCE_SECONDS := 0.35

var layout_file_path: String = DEFAULT_LAYOUT_FILE
var _suppress_save: bool = false

var _saved_groups: Dictionary = {} # group_id -> Dictionary
var _groups: Dictionary = {} # group_id -> Dictionary (runtime registrations)
var _popout_windows: Dictionary = {} # group_id -> Window
var _is_reparenting: bool = false

var _edit_mode: bool = false
var _overlay_layer: CanvasLayer = null
var _toolbar_panel: PanelContainer = null
var _popout_chips_hbox: HBoxContainer = null
var _group_overlays: Dictionary = {} # group_id -> Control

var _active_drag_group: String = ""
var _active_drag_mouse_start: Vector2 = Vector2.ZERO
var _active_drag_content_start: Vector2 = Vector2.ZERO

var _window_poll_accum: float = 0.0
var _save_debounce_timer: float = -1.0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	load_layout()


func _process(delta: float) -> void:
	if _save_debounce_timer > 0.0:
		_save_debounce_timer -= delta
		if _save_debounce_timer <= 0.0:
			_save_debounce_timer = -1.0
			save_layout()

	if not _popout_windows.is_empty():
		_window_poll_accum += delta
		if _window_poll_accum >= WINDOW_POLL_INTERVAL:
			_window_poll_accum = 0.0
			_poll_popout_window_geometries()

	if _edit_mode:
		_sync_edit_overlays()


func _unhandled_input(event: InputEvent) -> void:
	if _edit_mode and event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_ESCAPE:
			set_edit_mode(false)
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


# --- Persistence ---

func load_layout() -> void:
	_saved_groups.clear()
	if layout_file_path.is_empty() or not FileAccess.file_exists(layout_file_path):
		return
	var file := FileAccess.open(layout_file_path, FileAccess.READ)
	if file == null:
		return
	var json_str := file.get_as_text()
	file.close()
	if json_str.strip_edges().is_empty():
		return
	var parsed = JSON.parse_string(json_str)
	if parsed is Dictionary and parsed.has("groups") and parsed["groups"] is Dictionary:
		_saved_groups = parsed["groups"].duplicate(true)


func save_layout() -> void:
	if _suppress_save or layout_file_path.is_empty():
		return
	var payload := {
		"version": LAYOUT_VERSION,
		"groups": _saved_groups
	}
	var file := FileAccess.open(layout_file_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()


func _schedule_debounced_save() -> void:
	_save_debounce_timer = SAVE_DEBOUNCE_SECONDS


func _ensure_saved_entry(group_id: String) -> Dictionary:
	if not _saved_groups.has(group_id) or not (_saved_groups[group_id] is Dictionary):
		_saved_groups[group_id] = {}
	return _saved_groups[group_id]


# --- Capability Helpers ---

func can_pop_out() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS) and DisplayServer.get_name() != "headless"


func has_popped_out_windows() -> bool:
	for gid in _popout_windows.keys():
		var win = _popout_windows[gid]
		if win != null and is_instance_valid(win) and win.visible:
			return true
	return false


func is_group_popped_out(group_id: String) -> bool:
	if not _popout_windows.has(group_id):
		return false
	var win = _popout_windows[group_id]
	return win != null and is_instance_valid(win)


func has_custom_layout(group_id: String) -> bool:
	if is_group_popped_out(group_id):
		return true
	if _saved_groups.has(group_id) and _saved_groups[group_id] is Dictionary:
		var entry: Dictionary = _saved_groups[group_id]
		return bool(entry.get("has_pos", false)) or bool(entry.get("popped_out", false))
	return false


func is_edit_mode() -> bool:
	return _edit_mode


func toggle_edit_mode() -> void:
	set_edit_mode(not _edit_mode)


func set_edit_mode(enabled: bool) -> void:
	if _edit_mode == enabled:
		return
	_edit_mode = enabled
	_active_drag_group = ""
	if _edit_mode:
		_ensure_overlay_layer()
		_overlay_layer.visible = true
		_rebuild_edit_overlays()
		_sync_edit_overlays()
	else:
		if _overlay_layer != null and is_instance_valid(_overlay_layer):
			_overlay_layer.visible = false
		_clear_group_overlays()
	edit_mode_changed.emit(_edit_mode)


# --- Group Registration ---

func register_group(group_id: String, display_name: String, control: Control, options: Dictionary = {}) -> void:
	if group_id.is_empty() or control == null or not is_instance_valid(control):
		return

	if _groups.has(group_id):
		unregister_group(group_id, false)

	var entry := {
		"id": group_id,
		"display_name": display_name,
		"control": control,
		"options": options.duplicate(),
		"state_captured": false,
		"orig_state": {},
		"exit_callable": Callable(),
		"parent_exit_callable": Callable()
	}

	var exit_cb := Callable(self, "_on_group_control_tree_exiting").bind(group_id)
	entry["exit_callable"] = exit_cb
	if not control.tree_exiting.is_connected(exit_cb):
		control.tree_exiting.connect(exit_cb)

	var parent_node := control.get_parent()
	if parent_node != null:
		var p_exit_cb := Callable(self, "_on_group_parent_tree_exiting").bind(group_id)
		entry["parent_exit_callable"] = p_exit_cb
		if not parent_node.tree_exiting.is_connected(p_exit_cb):
			parent_node.tree_exiting.connect(p_exit_cb)

	_groups[group_id] = entry

	if control.is_inside_tree():
		call_deferred("_finalize_group_registration", group_id)
	else:
		control.tree_entered.connect(func():
			call_deferred("_finalize_group_registration", group_id)
		, CONNECT_ONE_SHOT)


func _finalize_group_registration(group_id: String) -> void:
	if not _groups.has(group_id):
		return
	var entry: Dictionary = _groups[group_id]
	var control: Control = entry.get("control")
	if control == null or not is_instance_valid(control) or not control.is_inside_tree():
		return

	if not bool(entry.get("state_captured", false)):
		_capture_original_state(entry)

	_apply_saved_layout_for_group(group_id)
	if _edit_mode:
		_rebuild_edit_overlays()


func _capture_original_state(entry: Dictionary) -> void:
	var control: Control = entry["control"]
	var parent := control.get_parent()
	entry["orig_state"] = {
		"parent": parent,
		"index": control.get_index() if parent != null else 0,
		"top_level": control.top_level,
		"anchor_left": control.anchor_left,
		"anchor_top": control.anchor_top,
		"anchor_right": control.anchor_right,
		"anchor_bottom": control.anchor_bottom,
		"offset_left": control.offset_left,
		"offset_top": control.offset_top,
		"offset_right": control.offset_right,
		"offset_bottom": control.offset_bottom,
		"position": control.position,
		"size": control.size,
		"grow_horizontal": control.grow_horizontal,
		"grow_vertical": control.grow_vertical,
		"size_flags_horizontal": control.size_flags_horizontal,
		"size_flags_vertical": control.size_flags_vertical
	}
	entry["state_captured"] = true


func unregister_group(group_id: String, clear_popout_only_on_exit: bool = true) -> void:
	if _popout_windows.has(group_id):
		var win: Window = _popout_windows[group_id]
		_popout_windows.erase(group_id)
		if win != null and is_instance_valid(win):
			if clear_popout_only_on_exit:
				# Keep control out of Window before freeing Window so scene cleanup handles it cleanly if needed
				pass
			win.hide()
			win.queue_free()
		_update_subwindow_embedding()

	if _groups.has(group_id):
		var entry: Dictionary = _groups[group_id]
		var control: Control = entry.get("control")
		var exit_cb: Callable = entry.get("exit_callable", Callable())
		if control != null and is_instance_valid(control) and exit_cb.is_valid() and control.tree_exiting.is_connected(exit_cb):
			control.tree_exiting.disconnect(exit_cb)
		var orig_state: Dictionary = entry.get("orig_state", {})
		var orig_parent: Node = orig_state.get("parent", null)
		var p_exit_cb: Callable = entry.get("parent_exit_callable", Callable())
		if orig_parent != null and is_instance_valid(orig_parent) and p_exit_cb.is_valid() and orig_parent.tree_exiting.is_connected(p_exit_cb):
			orig_parent.tree_exiting.disconnect(p_exit_cb)
		_groups.erase(group_id)

	if _group_overlays.has(group_id):
		var ov = _group_overlays[group_id]
		_group_overlays.erase(group_id)
		if ov != null and is_instance_valid(ov):
			ov.queue_free()


func _on_group_control_tree_exiting(group_id: String) -> void:
	if _is_reparenting:
		return
	unregister_group(group_id)


func _on_group_parent_tree_exiting(group_id: String) -> void:
	# Original gameplay scene is tearing down (e.g. changing back to Main Menu).
	# Close any popped-out Window for this group WITHOUT clearing saved popped_out preference.
	if _is_reparenting:
		return
	unregister_group(group_id)


# --- Geometry & Position Helpers ---

func _get_viewport_size() -> Vector2:
	var vp := get_viewport()
	if vp != null:
		var r := vp.get_visible_rect().size
		if r.x > 10.0 and r.y > 10.0:
			return r
	return Vector2(1728.0, 972.0)


func _get_group_content_local_rect(group_id: String) -> Rect2:
	if not _groups.has(group_id):
		return Rect2()
	var entry: Dictionary = _groups[group_id]
	var control: Control = entry.get("control")
	if control == null or not is_instance_valid(control):
		return Rect2()
	var opts: Dictionary = entry.get("options", {})
	if opts.has("content_rect_getter"):
		var getter: Callable = opts["content_rect_getter"]
		if getter.is_valid():
			var rect_val = getter.call()
			if rect_val is Rect2 and rect_val.size.x > 1.0 and rect_val.size.y > 1.0:
				return rect_val
	var sz := control.size
	if sz.x < 1.0 or sz.y < 1.0:
		sz = control.get_combined_minimum_size()
	return Rect2(Vector2.ZERO, sz)


func _get_group_screen_rect(group_id: String) -> Rect2:
	if not _groups.has(group_id):
		return Rect2()
	var entry: Dictionary = _groups[group_id]
	var control: Control = entry.get("control")
	if control == null or not is_instance_valid(control):
		return Rect2()
	var local_rect := _get_group_content_local_rect(group_id)
	var base_pos := control.position if control.top_level else control.global_position
	return Rect2(base_pos + local_rect.position, local_rect.size)


func _clamp_content_pos_to_viewport(content_pos: Vector2, content_size: Vector2) -> Vector2:
	var vp_size := _get_viewport_size()
	var max_x := maxf(8.0, vp_size.x - maxf(content_size.x, 48.0) - 8.0)
	var max_y := maxf(8.0, vp_size.y - maxf(content_size.y, 36.0) - 8.0)
	return Vector2(
		clampf(content_pos.x, 8.0, max_x),
		clampf(content_pos.y, 8.0, max_y)
	)


func set_group_screen_position(group_id: String, desired_content_pos: Vector2, should_save: bool = true) -> void:
	if not _groups.has(group_id):
		return
	var entry: Dictionary = _groups[group_id]
	var control: Control = entry.get("control")
	if control == null or not is_instance_valid(control):
		return
	if not bool(entry.get("state_captured", false)):
		_capture_original_state(entry)

	var local_rect := _get_group_content_local_rect(group_id)
	var clamped_content_pos := _clamp_content_pos_to_viewport(desired_content_pos, local_rect.size)

	if not control.top_level:
		var prev_size := control.size
		if prev_size.x < 1.0 or prev_size.y < 1.0:
			prev_size = control.get_combined_minimum_size()
		control.top_level = true
		control.anchor_left = 0.0
		control.anchor_top = 0.0
		control.anchor_right = 0.0
		control.anchor_bottom = 0.0
		control.grow_horizontal = Control.GROW_DIRECTION_END
		control.grow_vertical = Control.GROW_DIRECTION_END
		control.size = prev_size

	control.position = clamped_content_pos - local_rect.position

	if should_save:
		var vp_size := _get_viewport_size()
		var saved := _ensure_saved_entry(group_id)
		saved["has_pos"] = true
		saved["x_ratio"] = clampf(clamped_content_pos.x / maxf(vp_size.x, 1.0), 0.0, 0.98)
		saved["y_ratio"] = clampf(clamped_content_pos.y / maxf(vp_size.y, 1.0), 0.0, 0.98)
		saved["popped_out"] = false
		save_layout()
		layout_changed.emit(group_id)


func _apply_saved_layout_for_group(group_id: String) -> void:
	if not _groups.has(group_id) or not _saved_groups.has(group_id):
		return
	var saved_raw = _saved_groups[group_id]
	if not (saved_raw is Dictionary):
		return
	var saved: Dictionary = saved_raw
	var entry: Dictionary = _groups[group_id]
	var opts: Dictionary = entry.get("options", {})
	var allow_pop_out: bool = bool(opts.get("allow_pop_out", true))

	if bool(saved.get("popped_out", false)) and allow_pop_out and can_pop_out():
		pop_out_group(group_id, false)
		return

	if bool(saved.get("has_pos", false)):
		var vp_size := _get_viewport_size()
		var target := Vector2(
			float(saved.get("x_ratio", 0.0)) * vp_size.x,
			float(saved.get("y_ratio", 0.0)) * vp_size.y
		)
		set_group_screen_position(group_id, target, false)


# --- Pop-Out & Dock-Back ---

func pop_out_group(group_id: String, should_save: bool = true) -> Window:
	if not _groups.has(group_id):
		return null
	if is_group_popped_out(group_id):
		return _popout_windows[group_id]

	var entry: Dictionary = _groups[group_id]
	var control: Control = entry.get("control")
	if control == null or not is_instance_valid(control):
		return null
	var opts: Dictionary = entry.get("options", {})
	if not bool(opts.get("allow_pop_out", true)):
		return null
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null

	if not bool(entry.get("state_captured", false)):
		_capture_original_state(entry)

	var display_name: String = str(entry.get("display_name", group_id))
	var pre_rect := _get_group_content_local_rect(group_id)

	_is_reparenting = true

	if DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS):
		tree.root.gui_embed_subwindows = false

	var win := Window.new()
	win.name = "HudPopout_%s" % group_id
	win.title = "%s — Heckle Golf" % display_name
	win.popup_window = false
	win.borderless = false
	win.unresizable = false
	win.mode = Window.MODE_WINDOWED
	win.transient = false
	win.exclusive = false
	win.always_on_top = false

	var saved: Dictionary = _saved_groups.get(group_id, {}) if _saved_groups.get(group_id) is Dictionary else {}
	var fallback_size: Vector2i = opts.get("default_window_size", Vector2i(0, 0))
	var auto_w := int(maxf(pre_rect.size.x + 28.0, 280.0))
	var auto_h := int(maxf(pre_rect.size.y + 68.0, 180.0))
	if fallback_size.x > 0:
		auto_w = maxi(auto_w, fallback_size.x)
	if fallback_size.y > 0:
		auto_h = maxi(auto_h, fallback_size.y)

	var win_w := int(saved.get("win_w", auto_w))
	var win_h := int(saved.get("win_h", auto_h))
	win.min_size = Vector2i(240, 140)
	win.size = Vector2i(maxi(win_w, 240), maxi(win_h, 140))

	if saved.has("win_x") and saved.has("win_y"):
		win.position = _clamp_window_pos_to_screens(Vector2i(int(saved["win_x"]), int(saved["win_y"])), win.size)
	else:
		win.position = _get_default_popout_window_position(win.size)

	# Window backdrop & header
	var root_ctrl := Control.new()
	root_ctrl.name = "PopoutRoot"
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win.add_child(root_ctrl)

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.039, 0.067, 0.106, 1.0)
	root_ctrl.add_child(bg)

	var header := PanelContainer.new()
	header.name = "PopoutHeader"
	header.anchor_left = 0.0
	header.anchor_right = 1.0
	header.anchor_top = 0.0
	header.anchor_bottom = 0.0
	header.offset_bottom = 38.0
	var hdr_style := StyleBoxFlat.new()
	hdr_style.bg_color = Color(0.075, 0.125, 0.195, 1.0)
	hdr_style.border_width_bottom = 1
	hdr_style.border_color = Color(0.22, 0.74, 0.97, 0.45)
	hdr_style.content_margin_left = 12.0
	hdr_style.content_margin_right = 8.0
	hdr_style.content_margin_top = 4.0
	hdr_style.content_margin_bottom = 4.0
	header.add_theme_stylebox_override("panel", hdr_style)
	root_ctrl.add_child(header)

	var hdr_hb := HBoxContainer.new()
	hdr_hb.add_theme_constant_override("separation", 8)
	header.add_child(hdr_hb)

	var title_lbl := Label.new()
	title_lbl.text = display_name
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	hdr_hb.add_child(title_lbl)

	var dock_btn := Button.new()
	dock_btn.name = "DockBackButton"
	dock_btn.text = "Dock Back"
	dock_btn.custom_minimum_size = Vector2(96, 28)
	dock_btn.add_theme_font_size_override("font_size", 12)
	_apply_pill_btn_style(dock_btn, Color(0.11, 0.25, 0.40, 0.95), Color(0.22, 0.74, 0.97, 0.6))
	dock_btn.pressed.connect(func():
		dock_back_group(group_id, true)
	)
	hdr_hb.add_child(dock_btn)

	var content_host := Control.new()
	content_host.name = "PopoutContentHost"
	content_host.anchor_left = 0.0
	content_host.anchor_top = 0.0
	content_host.anchor_right = 1.0
	content_host.anchor_bottom = 1.0
	content_host.offset_left = 0.0
	content_host.offset_top = 38.0
	content_host.offset_right = 0.0
	content_host.offset_bottom = 0.0
	content_host.clip_contents = true
	root_ctrl.add_child(content_host)

	# Invoke pre/pop-out hook (e.g., GridCanvas.set_compact_origin(true))
	if opts.has("on_pop_out"):
		var on_pop: Callable = opts["on_pop_out"]
		if on_pop.is_valid():
			on_pop.call()

	control.reparent(content_host)
	control.top_level = false
	control.visible = true

	if bool(opts.get("fill_popout", false)):
		control.anchor_left = 0.0
		control.anchor_top = 0.0
		control.anchor_right = 1.0
		control.anchor_bottom = 1.0
		control.offset_left = 12.0
		control.offset_top = 12.0
		control.offset_right = -12.0
		control.offset_bottom = -12.0
	else:
		control.anchor_left = 0.0
		control.anchor_top = 0.0
		control.anchor_right = 0.0
		control.anchor_bottom = 0.0
		control.offset_left = 12.0
		control.offset_top = 12.0
		var target_sz := pre_rect.size
		if opts.has("on_pop_out"):
			# Re-query after compact origin change if applicable
			target_sz = _get_group_content_local_rect(group_id).size
		control.offset_right = 12.0 + maxf(target_sz.x, 120.0)
		control.offset_bottom = 12.0 + maxf(target_sz.y, 48.0)
		control.position = Vector2(12.0, 12.0)

	win.close_requested.connect(func():
		dock_back_group(group_id, true)
	)

	tree.root.add_child(win)
	_popout_windows[group_id] = win
	win.show()

	_is_reparenting = false

	if should_save:
		var saved_entry := _ensure_saved_entry(group_id)
		saved_entry["popped_out"] = true
		saved_entry["win_x"] = win.position.x
		saved_entry["win_y"] = win.position.y
		saved_entry["win_w"] = win.size.x
		saved_entry["win_h"] = win.size.y
		save_layout()
		layout_changed.emit(group_id)

	if _edit_mode:
		_rebuild_edit_overlays()

	return win


func dock_back_group(group_id: String, should_save: bool = true) -> void:
	if not _groups.has(group_id):
		return
	var entry: Dictionary = _groups[group_id]
	var control: Control = entry.get("control")
	var orig_state: Dictionary = entry.get("orig_state", {})
	var orig_parent: Node = orig_state.get("parent", null)
	var opts: Dictionary = entry.get("options", {})

	var win: Window = _popout_windows.get(group_id, null)
	_popout_windows.erase(group_id)

	_is_reparenting = true

	if control != null and is_instance_valid(control) and orig_parent != null and is_instance_valid(orig_parent):
		if control.get_parent() != orig_parent:
			control.reparent(orig_parent)
			var target_idx := clampi(int(orig_state.get("index", 0)), 0, maxi(0, orig_parent.get_child_count() - 1))
			orig_parent.move_child(control, target_idx)

		if opts.has("on_dock_back"):
			var on_dock: Callable = opts["on_dock_back"]
			if on_dock.is_valid():
				on_dock.call()

		var saved_raw = _saved_groups.get(group_id, {})
		var saved: Dictionary = saved_raw if saved_raw is Dictionary else {}
		if bool(saved.get("has_pos", false)):
			var vp_size := _get_viewport_size()
			var target := Vector2(
				float(saved.get("x_ratio", 0.0)) * vp_size.x,
				float(saved.get("y_ratio", 0.0)) * vp_size.y
			)
			set_group_screen_position(group_id, target, false)
		else:
			_restore_control_original_geometry(control, orig_state)

	if win != null and is_instance_valid(win):
		win.hide()
		win.queue_free()

	_update_subwindow_embedding()
	_is_reparenting = false

	if should_save:
		var saved_entry := _ensure_saved_entry(group_id)
		saved_entry["popped_out"] = false
		save_layout()
		layout_changed.emit(group_id)

	if _edit_mode:
		_rebuild_edit_overlays()


func _restore_control_original_geometry(control: Control, orig_state: Dictionary) -> void:
	if control == null or not is_instance_valid(control) or orig_state.is_empty():
		return
	control.top_level = bool(orig_state.get("top_level", false))
	control.anchor_left = float(orig_state.get("anchor_left", 0.0))
	control.anchor_top = float(orig_state.get("anchor_top", 0.0))
	control.anchor_right = float(orig_state.get("anchor_right", 0.0))
	control.anchor_bottom = float(orig_state.get("anchor_bottom", 0.0))
	control.offset_left = float(orig_state.get("offset_left", 0.0))
	control.offset_top = float(orig_state.get("offset_top", 0.0))
	control.offset_right = float(orig_state.get("offset_right", 0.0))
	control.offset_bottom = float(orig_state.get("offset_bottom", 0.0))
	control.grow_horizontal = int(orig_state.get("grow_horizontal", Control.GROW_DIRECTION_END))
	control.grow_vertical = int(orig_state.get("grow_vertical", Control.GROW_DIRECTION_END))
	control.size_flags_horizontal = int(orig_state.get("size_flags_horizontal", Control.SIZE_FILL))
	control.size_flags_vertical = int(orig_state.get("size_flags_vertical", Control.SIZE_FILL))
	control.position = orig_state.get("position", Vector2.ZERO)
	control.size = orig_state.get("size", control.size)

	var parent := control.get_parent()
	if parent is Container:
		(parent as Container).queue_sort()


# --- Reset API ---

func reset_group(group_id: String, should_save: bool = true) -> void:
	_saved_groups.erase(group_id)
	if is_group_popped_out(group_id):
		dock_back_group(group_id, false)
	elif _groups.has(group_id):
		var entry: Dictionary = _groups[group_id]
		var control: Control = entry.get("control")
		var orig_state: Dictionary = entry.get("orig_state", {})
		var opts: Dictionary = entry.get("options", {})
		if opts.has("on_dock_back"):
			var on_dock: Callable = opts["on_dock_back"]
			if on_dock.is_valid():
				on_dock.call()
		_restore_control_original_geometry(control, orig_state)

	if should_save:
		save_layout()
	layout_changed.emit(group_id)
	if _edit_mode:
		_rebuild_edit_overlays()


func reset_all_layouts() -> void:
	_saved_groups.clear()
	var group_ids := _groups.keys()
	for gid in group_ids:
		reset_group(str(gid), false)
	save_layout()
	layout_changed.emit("")
	if _edit_mode:
		_rebuild_edit_overlays()


# --- Pop-out Window Geometry Helpers ---

func _poll_popout_window_geometries() -> void:
	var changed := false
	for gid in _popout_windows.keys():
		var win: Window = _popout_windows[gid]
		if win == null or not is_instance_valid(win):
			continue
		var saved := _ensure_saved_entry(str(gid))
		var wx := win.position.x
		var wy := win.position.y
		var ww := win.size.x
		var wh := win.size.y
		if int(saved.get("win_x", -99999)) != wx or int(saved.get("win_y", -99999)) != wy or int(saved.get("win_w", -1)) != ww or int(saved.get("win_h", -1)) != wh:
			saved["win_x"] = wx
			saved["win_y"] = wy
			saved["win_w"] = ww
			saved["win_h"] = wh
			changed = true
	if changed:
		_schedule_debounced_save()


func _get_default_popout_window_position(win_size: Vector2i) -> Vector2i:
	var screen_count := DisplayServer.get_screen_count()
	var current_screen := DisplayServer.window_get_current_screen()
	var target_screen := current_screen
	if screen_count > 1:
		target_screen = (current_screen + 1) % screen_count
	var usable_rect := DisplayServer.screen_get_usable_rect(target_screen)
	var offset_idx := _popout_windows.size()
	if target_screen != current_screen:
		return usable_rect.position + Vector2i(32 + offset_idx * 36, 48 + offset_idx * 36)
	return usable_rect.position + Vector2i(40 + offset_idx * 36, 60 + offset_idx * 36)


func _clamp_window_pos_to_screens(pos: Vector2i, win_size: Vector2i) -> Vector2i:
	var screen_count := maxi(1, DisplayServer.get_screen_count())
	for i in range(screen_count):
		var r := DisplayServer.screen_get_usable_rect(i)
		if r.intersects(Rect2i(pos, Vector2i(maxi(80, win_size.x / 2), maxi(60, win_size.y / 2)))):
			return pos
	var cur := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	return cur.position + Vector2i(40, 60)


func _update_subwindow_embedding() -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS):
		return
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	if has_popped_out_windows():
		tree.root.gui_embed_subwindows = false
	else:
		# Check if any existing RangeUI/TeeShotView also has an open subwindow
		var other_open := false
		for node in tree.get_nodes_in_group("hud_subwindow_owners"):
			if node != null and is_instance_valid(node) and node.has_method("has_open_subwindow") and node.call("has_open_subwindow"):
				other_open = true
				break
		if not other_open:
			tree.root.gui_embed_subwindows = bool(ProjectSettings.get_setting("display/window/subwindows/embed_subwindows", true))


# --- Edit Mode UI Overlay ---

func _ensure_overlay_layer() -> void:
	if _overlay_layer != null and is_instance_valid(_overlay_layer):
		return
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.name = "HudLayoutEditLayer"
	_overlay_layer.layer = 120
	_overlay_layer.visible = false
	add_child(_overlay_layer)

	_toolbar_panel = PanelContainer.new()
	_toolbar_panel.name = "HudEditToolbar"
	_toolbar_panel.anchor_left = 0.5
	_toolbar_panel.anchor_right = 0.5
	_toolbar_panel.anchor_top = 0.0
	_toolbar_panel.anchor_bottom = 0.0
	_toolbar_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toolbar_panel.offset_left = -360.0
	_toolbar_panel.offset_right = 360.0
	_toolbar_panel.offset_top = 12.0
	_toolbar_panel.offset_bottom = 66.0

	var tb_style := StyleBoxFlat.new()
	tb_style.bg_color = Color(0.039, 0.067, 0.106, 0.96)
	tb_style.border_color = Color(0.22, 0.74, 0.97, 0.9)
	tb_style.set_border_width_all(2)
	tb_style.set_corner_radius_all(12)
	tb_style.content_margin_left = 16.0
	tb_style.content_margin_right = 14.0
	tb_style.content_margin_top = 8.0
	tb_style.content_margin_bottom = 8.0
	tb_style.shadow_color = Color(0.0, 0.0, 0.0, 0.65)
	tb_style.shadow_size = 12
	_toolbar_panel.add_theme_stylebox_override("panel", tb_style)
	_overlay_layer.add_child(_toolbar_panel)

	var tb_vbox := VBoxContainer.new()
	tb_vbox.add_theme_constant_override("separation", 6)
	_toolbar_panel.add_child(tb_vbox)

	var tb_hbox := HBoxContainer.new()
	tb_hbox.add_theme_constant_override("separation", 12)
	tb_vbox.add_child(tb_hbox)

	var info_lbl := Label.new()
	info_lbl.name = "ToolbarInfoLabel"
	info_lbl.text = "HUD LAYOUT MODE  •  Drag groups to reposition or Pop Out to window"
	info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	info_lbl.add_theme_font_size_override("font_size", 14)
	info_lbl.add_theme_color_override("font_color", Color(0.92, 0.97, 1.0))
	tb_hbox.add_child(info_lbl)

	var reset_all_btn := Button.new()
	reset_all_btn.name = "ResetAllHudButton"
	reset_all_btn.text = "Reset All"
	reset_all_btn.custom_minimum_size = Vector2(96, 34)
	reset_all_btn.add_theme_font_size_override("font_size", 13)
	_apply_pill_btn_style(reset_all_btn, Color(0.55, 0.18, 0.20, 0.95), Color(0.94, 0.44, 0.44, 0.7))
	reset_all_btn.pressed.connect(reset_all_layouts)
	tb_hbox.add_child(reset_all_btn)

	var done_btn := Button.new()
	done_btn.name = "DoneHudEditButton"
	done_btn.text = "Done"
	done_btn.custom_minimum_size = Vector2(88, 34)
	done_btn.add_theme_font_size_override("font_size", 13)
	_apply_pill_btn_style(done_btn, Color(0.04, 0.42, 0.30, 0.96), Color(0.20, 0.83, 0.60, 0.8))
	done_btn.pressed.connect(func(): set_edit_mode(false))
	tb_hbox.add_child(done_btn)

	_popout_chips_hbox = HBoxContainer.new()
	_popout_chips_hbox.name = "PopoutChipsRow"
	_popout_chips_hbox.add_theme_constant_override("separation", 8)
	_popout_chips_hbox.visible = false
	tb_vbox.add_child(_popout_chips_hbox)


func _clear_group_overlays() -> void:
	for gid in _group_overlays.keys():
		var ov = _group_overlays[gid]
		if ov != null and is_instance_valid(ov):
			ov.queue_free()
	_group_overlays.clear()


func _rebuild_edit_overlays() -> void:
	if not _edit_mode or _overlay_layer == null or not is_instance_valid(_overlay_layer):
		return
	_clear_group_overlays()

	# Rebuild popped-out chips row
	if _popout_chips_hbox != null and is_instance_valid(_popout_chips_hbox):
		for child in _popout_chips_hbox.get_children():
			child.queue_free()
		var any_popped := false
		for gid in _groups.keys():
			var gid_str := str(gid)
			if is_group_popped_out(gid_str):
				any_popped = true
				var entry: Dictionary = _groups[gid_str]
				var chip_btn := Button.new()
				chip_btn.text = "%s (Popped Out) — Dock Back" % str(entry.get("display_name", gid_str))
				chip_btn.add_theme_font_size_override("font_size", 12)
				chip_btn.custom_minimum_size = Vector2(0, 28)
				_apply_pill_btn_style(chip_btn, Color(0.11, 0.23, 0.36, 0.95), Color(0.22, 0.74, 0.97, 0.65))
				chip_btn.pressed.connect(dock_back_group.bind(gid_str, true))
				_popout_chips_hbox.add_child(chip_btn)
		_popout_chips_hbox.visible = any_popped

	for gid in _groups.keys():
		var gid_str := str(gid)
		if is_group_popped_out(gid_str):
			continue
		var entry: Dictionary = _groups[gid_str]
		var ov := _create_group_overlay(gid_str, entry)
		_overlay_layer.add_child(ov)
		_group_overlays[gid_str] = ov

	if _toolbar_panel != null and is_instance_valid(_toolbar_panel):
		_overlay_layer.move_child(_toolbar_panel, _overlay_layer.get_child_count() - 1)


func _create_group_overlay(group_id: String, entry: Dictionary) -> Control:
	var display_name: String = str(entry.get("display_name", group_id))
	var opts: Dictionary = entry.get("options", {})
	var allow_pop_out: bool = bool(opts.get("allow_pop_out", true)) and can_pop_out()

	var box := Panel.new()
	box.name = "HudOverlay_%s" % group_id
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.mouse_default_cursor_shape = Control.CURSOR_MOVE

	var box_style := StyleBoxFlat.new()
	box_style.bg_color = Color(0.06, 0.45, 0.68, 0.14)
	box_style.border_color = Color(0.22, 0.74, 0.97, 0.92)
	box_style.set_border_width_all(2)
	box_style.set_corner_radius_all(8)
	box.add_theme_stylebox_override("panel", box_style)

	var handle_bar := PanelContainer.new()
	handle_bar.name = "HandleBar"
	handle_bar.anchor_left = 0.0
	handle_bar.anchor_right = 1.0
	handle_bar.anchor_top = 0.0
	handle_bar.anchor_bottom = 0.0
	handle_bar.offset_top = -30.0
	handle_bar.offset_bottom = 0.0
	handle_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	handle_bar.mouse_default_cursor_shape = Control.CURSOR_MOVE

	var bar_style := StyleBoxFlat.new()
	bar_style.bg_color = Color(0.045, 0.085, 0.145, 0.96)
	bar_style.border_color = Color(0.22, 0.74, 0.97, 0.92)
	bar_style.border_width_left = 2
	bar_style.border_width_top = 2
	bar_style.border_width_right = 2
	bar_style.border_width_bottom = 0
	bar_style.corner_radius_top_left = 6
	bar_style.corner_radius_top_right = 6
	bar_style.content_margin_left = 8.0
	bar_style.content_margin_right = 4.0
	bar_style.content_margin_top = 2.0
	bar_style.content_margin_bottom = 2.0
	handle_bar.add_theme_stylebox_override("panel", bar_style)
	box.add_child(handle_bar)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	handle_bar.add_child(hb)

	var name_lbl := Label.new()
	name_lbl.text = display_name
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.clip_text = true
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(name_lbl)

	if allow_pop_out:
		var pop_btn := Button.new()
		pop_btn.name = "PopOutButton"
		pop_btn.text = "Pop Out"
		pop_btn.tooltip_text = "Pop %s out to its own window" % display_name
		pop_btn.custom_minimum_size = Vector2(62, 22)
		pop_btn.add_theme_font_size_override("font_size", 11)
		_apply_pill_btn_style(pop_btn, Color(0.11, 0.30, 0.48, 0.96), Color(0.22, 0.74, 0.97, 0.75))
		pop_btn.pressed.connect(func():
			pop_out_group(group_id, true)
		)
		hb.add_child(pop_btn)

	var rst_btn := Button.new()
	rst_btn.name = "ResetGroupButton"
	rst_btn.text = "Reset"
	rst_btn.tooltip_text = "Reset %s to default position" % display_name
	rst_btn.custom_minimum_size = Vector2(46, 22)
	rst_btn.add_theme_font_size_override("font_size", 11)
	_apply_pill_btn_style(rst_btn, Color(0.38, 0.14, 0.18, 0.95), Color(0.94, 0.44, 0.44, 0.65))
	rst_btn.pressed.connect(func():
		reset_group(group_id, true)
	)
	hb.add_child(rst_btn)

	var drag_handler := Callable(self, "_on_overlay_gui_input").bind(group_id)
	box.gui_input.connect(drag_handler)
	handle_bar.gui_input.connect(drag_handler)

	return box


func _on_overlay_gui_input(event: InputEvent, group_id: String) -> void:
	if not _edit_mode:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_active_drag_group = group_id
				_active_drag_mouse_start = _get_global_mouse_pos()
				_active_drag_content_start = _get_group_screen_rect(group_id).position
			elif _active_drag_group == group_id:
				var final_pos := _get_group_screen_rect(group_id).position
				set_group_screen_position(group_id, final_pos, true)
				_active_drag_group = ""
	elif event is InputEventMouseMotion and _active_drag_group == group_id:
		var delta_pos := _get_global_mouse_pos() - _active_drag_mouse_start
		set_group_screen_position(group_id, _active_drag_content_start + delta_pos, false)
		_sync_edit_overlays()


func _get_global_mouse_pos() -> Vector2:
	var vp := get_viewport()
	if vp != null:
		return vp.get_mouse_position()
	return Vector2.ZERO


func _sync_edit_overlays() -> void:
	if not _edit_mode:
		return
	for gid in _group_overlays.keys():
		var gid_str := str(gid)
		var ov: Control = _group_overlays[gid_str]
		if ov == null or not is_instance_valid(ov):
			continue
		if not _groups.has(gid_str) or is_group_popped_out(gid_str):
			ov.visible = false
			continue
		var entry: Dictionary = _groups[gid_str]
		var control: Control = entry.get("control")
		if control == null or not is_instance_valid(control) or not control.is_visible_in_tree():
			ov.visible = false
			continue
		var opts: Dictionary = entry.get("options", {})
		if opts.has("is_visible_getter"):
			var vis_getter: Callable = opts["is_visible_getter"]
			if vis_getter.is_valid() and not bool(vis_getter.call()):
				ov.visible = false
				continue
		var rect := _get_group_screen_rect(gid_str)
		if rect.size.x < 4.0 or rect.size.y < 4.0:
			ov.visible = false
			continue
		ov.visible = true
		ov.position = rect.position
		ov.size = Vector2(maxf(rect.size.x, 145.0), rect.size.y)

		var hb_bar := ov.get_node_or_null("HandleBar") as Control
		if hb_bar != null:
			# If group is near top edge, place handle bar below instead of above so it stays clickable
			if rect.position.y < 34.0:
				hb_bar.anchor_top = 1.0
				hb_bar.anchor_bottom = 1.0
				hb_bar.offset_top = 0.0
				hb_bar.offset_bottom = 30.0
			else:
				hb_bar.anchor_top = 0.0
				hb_bar.anchor_bottom = 0.0
				hb_bar.offset_top = -30.0
				hb_bar.offset_bottom = 0.0


func _apply_pill_btn_style(btn: Button, bg_color: Color, border_color: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_color
	normal.border_color = border_color
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 8.0
	normal.content_margin_right = 8.0
	normal.content_margin_top = 2.0
	normal.content_margin_bottom = 2.0

	var hover := normal.duplicate()
	hover.bg_color = bg_color.lightened(0.14)

	var pressed := normal.duplicate()
	pressed.bg_color = bg_color.darkened(0.15)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
