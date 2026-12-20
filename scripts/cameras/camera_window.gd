class_name CameraPopoutWindow
extends Window

## Detachable native OS Window for multi-monitor camera pop-out.
## Shares the underlying Texture2D from CameraFeedManager or a docked widget
## so popping out never opens a duplicate hardware or USB connection.

signal dock_requested(camera_id: String)

const LAYOUTS_PATH := "user://camera_layouts.cfg"

var camera_id: String = "ball"
var _texture_rect: TextureRect = null
var _pin_btn: Button = null
var _status_label: Label = null


func _init(p_camera_id: String = "ball", p_title: String = "Camera") -> void:
	camera_id = p_camera_id
	title = "%s — Heckle Golf" % p_title
	popup_window = false
	borderless = false
	unresizable = false
	mode = Window.MODE_WINDOWED
	transient = false
	exclusive = false
	always_on_top = false
	initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
	min_size = Vector2i(360, 260)
	size = Vector2i(640, 480)
	wrap_controls = false
	close_requested.connect(_on_close_requested)


static func prepare_native_subwindows(tree: SceneTree) -> void:
	if tree != null and tree.root != null and DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS):
		tree.root.gui_embed_subwindows = false


func open_native() -> void:
	apply_saved_layout()
	show()
	grab_focus()


func _ready() -> void:
	_build_ui()
	apply_saved_layout()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.08, 0.11, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 4)
	add_child(vbox)

	# Compact top toolbar
	var bar := HBoxContainer.new()
	bar.custom_minimum_size = Vector2(0, 36)
	bar.add_theme_constant_override("separation", 6)
	vbox.add_child(bar)

	var lbl := Label.new()
	lbl.text = "  %s" % title
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	bar.add_child(lbl)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.55, 0.85, 0.95))
	bar.add_child(_status_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_pin_btn = Button.new()
	_pin_btn.text = "Pin"
	_pin_btn.toggle_mode = true
	_pin_btn.tooltip_text = "Keep window always on top"
	_pin_btn.custom_minimum_size = Vector2(56, 30)
	_pin_btn.toggled.connect(func(on: bool):
		always_on_top = on
		save_current_layout()
	)
	bar.add_child(_pin_btn)

	var dock_btn := Button.new()
	dock_btn.text = "Dock"
	dock_btn.tooltip_text = "Return camera to main simulator window"
	dock_btn.custom_minimum_size = Vector2(64, 30)
	dock_btn.pressed.connect(_on_close_requested)
	bar.add_child(dock_btn)

	# Video container
	var view_container := Control.new()
	view_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_container.clip_contents = true
	vbox.add_child(view_container)

	_texture_rect = TextureRect.new()
	_texture_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_texture_rect.resized.connect(_sync_shader_view_size)
	view_container.add_child(_texture_rect)


func _sync_shader_view_size() -> void:
	if _texture_rect == null:
		return
	var sm := _texture_rect.material as ShaderMaterial
	if sm != null and _texture_rect.size.x > 1.0 and _texture_rect.size.y > 1.0:
		sm.set_shader_parameter("view_size", _texture_rect.size)


func bind_texture(tex: Texture2D, mat: Material = null) -> void:
	if _texture_rect != null:
		_texture_rect.texture = tex
		_texture_rect.material = mat
		_texture_rect.stretch_mode = TextureRect.STRETCH_SCALE if (mat is ShaderMaterial) else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_sync_shader_view_size.call_deferred()


func set_status_text(txt: String) -> void:
	if _status_label != null:
		_status_label.text = txt


func apply_saved_layout() -> void:
	var layout := load_layout(camera_id)
	if layout.is_empty():
		# Default to centered on the main window's screen (never stuck at 0,0)
		var main_scr := DisplayServer.window_get_current_screen(DisplayServer.MAIN_WINDOW_ID)
		var usable := DisplayServer.screen_get_usable_rect(main_scr)
		position = Vector2i(
			usable.position.x + maxi(40, (usable.size.x - size.x) / 2),
			usable.position.y + maxi(40, (usable.size.y - size.y) / 2)
		)
		return
	var saved_screen: int = int(layout.get("screen", current_screen))
	if saved_screen >= 0 and saved_screen < DisplayServer.get_screen_count():
		current_screen = saved_screen
	var saved_size: Vector2i = layout.get("size", Vector2i(640, 480))
	if saved_size.x >= 200 and saved_size.y >= 160:
		size = saved_size
	if layout.has("position"):
		var saved_pos: Vector2i = layout["position"]
		# Guard against stale (0,0) embedded-subwindow positions so the OS title bar is always draggable
		var scr := current_screen if (current_screen >= 0 and current_screen < DisplayServer.get_screen_count()) else 0
		var usable := DisplayServer.screen_get_usable_rect(scr)
		if saved_pos.x <= usable.position.x + 4 and saved_pos.y <= usable.position.y + 4:
			saved_pos = Vector2i(
				usable.position.x + maxi(40, (usable.size.x - size.x) / 2),
				usable.position.y + maxi(40, (usable.size.y - size.y) / 2)
			)
		else:
			saved_pos.y = maxi(saved_pos.y, usable.position.y + 32)
		position = saved_pos
	var on_top: bool = bool(layout.get("always_on_top", false))
	always_on_top = on_top
	if _pin_btn != null:
		_pin_btn.set_pressed_no_signal(on_top)


func save_current_layout() -> void:
	save_layout(camera_id, {
		"screen": current_screen,
		"position": position,
		"size": size,
		"always_on_top": always_on_top,
	})


func _on_close_requested() -> void:
	save_current_layout()
	dock_requested.emit(camera_id)


static func save_layout(p_camera_id: String, data: Dictionary, path: String = LAYOUTS_PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)
	for key in data.keys():
		cfg.set_value(p_camera_id, str(key), data[key])
	cfg.save(path)


static func load_layout(p_camera_id: String, path: String = LAYOUTS_PATH) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK or not cfg.has_section(p_camera_id):
		return {}
	var out := {}
	for key in cfg.get_section_keys(p_camera_id):
		out[key] = cfg.get_value(p_camera_id, key)
	return out
