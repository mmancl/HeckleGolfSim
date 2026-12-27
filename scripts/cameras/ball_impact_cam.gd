class_name BallImpactCam
extends PanelContainer

## Ball & Clubface Impact Camera Widget
## Supports Square Camera Feed (bundled localhost:8765), USB Webcams, and IP MJPEG feeds.
## Features ROI zoom/pan, slow-mo (0.25x) shot-synced replay,
## and multi-monitor native window pop-out.

signal visibility_changed_custom(is_visible: bool)
signal popped_out_changed(is_popped_out: bool)
signal minimize_requested()

const CameraPopoutWindowClass = preload("res://scripts/cameras/camera_window.gd")
const CAMERA_ID := "ball"
const REPLAY_SPEED := 0.25
const DEFAULT_ROI_ZOOM := 1.5
const DEFAULT_ROI_PAN := Vector2(-0.16, 0.0)

const ROI_SHADER_CODE := """
shader_type canvas_item;
uniform float zoom = 1.5;
uniform vec2 pan = vec2(-0.16, 0.0);
uniform vec2 view_size = vec2(360.0, 216.0);

void fragment() {
	vec2 tex_size = 1.0 / max(TEXTURE_PIXEL_SIZE, vec2(0.0001));
	float tex_aspect = tex_size.x / max(tex_size.y, 1.0);
	float view_aspect = view_size.x / max(view_size.y, 1.0);
	vec2 aspect_scale = vec2(1.0);
	if (tex_aspect > view_aspect) {
		aspect_scale.y = tex_aspect / view_aspect;
	} else {
		aspect_scale.x = view_aspect / tex_aspect;
	}
	vec2 centered = ((UV - vec2(0.5)) * aspect_scale) / max(zoom, 1.0) + vec2(0.5) + pan;
	if (centered.x < 0.0 || centered.x > 1.0 || centered.y < 0.0 || centered.y > 1.0) {
		COLOR = vec4(0.04, 0.05, 0.07, 1.0);
	} else {
		COLOR = texture(TEXTURE, centered);
	}
}
"""

var _texture_rect: TextureRect = null
var _roi_material: ShaderMaterial = null
var _status_label: Label = null
var _mode_badge: Label = null
var _replay_bar: HBoxContainer = null
var _play_pause_btn: Button = null
var _frame_label: Label = null
var _roi_bar: HBoxContainer = null
var _zoom_slider: HSlider = null
var _pan_x_slider: HSlider = null
var _pan_y_slider: HSlider = null
var _setup_dialog: PanelContainer = null

var _popout_window: Window = null
var _is_popped_out: bool = false
var _is_minimized: bool = false
var _is_active: bool = false
var _display_suppressed: bool = false

# Replay state
var _is_replaying: bool = false
var _replay_paused: bool = false
var _replay_frames: Array[Dictionary] = []
var _replay_index: int = 0
var _replay_accum: float = 0.0
var _replay_texture: ImageTexture = ImageTexture.new()

# ROI settings (default zoomed in on the left 2/3rds of the wide Square camera feed)
var _roi_zoom: float = DEFAULT_ROI_ZOOM
var _roi_pan: Vector2 = DEFAULT_ROI_PAN


func _init() -> void:
	name = "BallImpactCamPanel"


func _ready() -> void:
	name = "BallImpactCamPanel"
	custom_minimum_size = Vector2(380, 360)
	size = Vector2(380, 360)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	_apply_panel_style()
	_build_ui()
	_connect_signals()
	_update_roi_view_size.call_deferred()
	set_process(false)


func _apply_panel_style() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.12, 0.92)
	style.set_corner_radius_all(12)
	style.set_border_width_all(1)
	style.border_color = Color(0.18, 0.62, 0.85, 0.85)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)


func _build_ui() -> void:
	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 6)
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(main_vbox)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 5)
	main_vbox.add_child(header)

	var title := Label.new()
	title.text = "BALL IMPACT CAM"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	header.add_child(title)

	_mode_badge = Label.new()
	_mode_badge.text = "LIVE"
	_mode_badge.add_theme_font_size_override("font_size", 11)
	_mode_badge.add_theme_color_override("font_color", Color(0.3, 0.95, 0.6))
	header.add_child(_mode_badge)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var setup_btn := _make_header_btn("Setup", "Configure Camera Source (Square Camera / USB / IP)", Color(0.12, 0.28, 0.42, 0.92))
	setup_btn.custom_minimum_size = Vector2(56, 32)
	setup_btn.pressed.connect(_toggle_setup_dialog)
	header.add_child(setup_btn)

	var popout_btn := _make_header_btn("↗", "Pop out to separate monitor window", Color(0.16, 0.34, 0.52, 0.92))
	popout_btn.custom_minimum_size = Vector2(34, 32)
	popout_btn.pressed.connect(pop_out)
	header.add_child(popout_btn)

	var minimize_btn := _make_header_btn("_", "Minimize Ball Impact Camera (Keeps capturing in background)", Color(0.14, 0.18, 0.25, 0.92))
	minimize_btn.custom_minimum_size = Vector2(34, 32)
	minimize_btn.pressed.connect(func(): minimize_requested.emit())
	header.add_child(minimize_btn)

	var close_btn := _make_header_btn("✕", "Hide Ball Impact Camera", Color(0.45, 0.16, 0.18, 0.92))
	close_btn.custom_minimum_size = Vector2(32, 32)
	close_btn.pressed.connect(func(): set_camera_active(false))
	header.add_child(close_btn)

	# Video Viewport
	var view_box := Control.new()
	view_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_box.custom_minimum_size = Vector2(340, 210)
	view_box.clip_contents = true
	main_vbox.add_child(view_box)

	var view_bg := ColorRect.new()
	view_bg.color = Color(0.04, 0.05, 0.07, 1.0)
	view_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view_box.add_child(view_bg)

	var shader := Shader.new()
	shader.code = ROI_SHADER_CODE
	_roi_material = ShaderMaterial.new()
	_roi_material.shader = shader
	_roi_material.set_shader_parameter("zoom", _roi_zoom)
	_roi_material.set_shader_parameter("pan", _roi_pan)
	_roi_material.set_shader_parameter("view_size", Vector2(360.0, 216.0))

	_texture_rect = TextureRect.new()
	_texture_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_texture_rect.material = _roi_material
	_texture_rect.resized.connect(_update_roi_view_size)
	view_box.add_child(_texture_rect)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.text = "Click Setup to select Square Camera, USB, or IP camera"
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.85, 0.90, 0.98, 0.9))
	_status_label.clip_text = true
	main_vbox.add_child(_status_label)

	# Replay Controls Bar
	_replay_bar = HBoxContainer.new()
	_replay_bar.add_theme_constant_override("separation", 6)
	main_vbox.add_child(_replay_bar)

	var replay_btn := _make_header_btn("Replay 0.25x", "Replay last ~1.5s impact buffer", Color(0.18, 0.38, 0.28, 0.92))
	replay_btn.pressed.connect(trigger_impact_replay)
	_replay_bar.add_child(replay_btn)

	_play_pause_btn = _make_header_btn("Pause", "Pause/Resume replay", Color(0.22, 0.28, 0.38, 0.92))
	_play_pause_btn.pressed.connect(func():
		_replay_paused = not _replay_paused
		_play_pause_btn.text = "Play" if _replay_paused else "Pause"
	)
	_replay_bar.add_child(_play_pause_btn)

	var step_back_btn := _make_header_btn("<", "Previous frame", Color(0.2, 0.25, 0.35, 0.92))
	step_back_btn.custom_minimum_size = Vector2(30, 28)
	step_back_btn.pressed.connect(func(): _step_replay(-1))
	_replay_bar.add_child(step_back_btn)

	var step_fwd_btn := _make_header_btn(">", "Next frame", Color(0.2, 0.25, 0.35, 0.92))
	step_fwd_btn.custom_minimum_size = Vector2(30, 28)
	step_fwd_btn.pressed.connect(func(): _step_replay(1))
	_replay_bar.add_child(step_fwd_btn)

	var live_btn := _make_header_btn("Live", "Return to live camera feed", Color(0.15, 0.35, 0.50, 0.92))
	live_btn.pressed.connect(_return_to_live)
	_replay_bar.add_child(live_btn)

	_frame_label = Label.new()
	_frame_label.text = ""
	_frame_label.add_theme_font_size_override("font_size", 11)
	_replay_bar.add_child(_frame_label)

	# ROI Zoom & Pan Bar
	_roi_bar = HBoxContainer.new()
	_roi_bar.add_theme_constant_override("separation", 6)
	main_vbox.add_child(_roi_bar)

	var z_lbl := Label.new()
	z_lbl.text = "Zoom"
	z_lbl.add_theme_font_size_override("font_size", 11)
	_roi_bar.add_child(z_lbl)

	_zoom_slider = HSlider.new()
	_zoom_slider.min_value = 1.0
	_zoom_slider.max_value = 4.0
	_zoom_slider.step = 0.1
	_zoom_slider.value = _roi_zoom
	_zoom_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_zoom_slider.value_changed.connect(func(v: float):
		_roi_zoom = v
		_roi_material.set_shader_parameter("zoom", v)
	)
	_roi_bar.add_child(_zoom_slider)

	var x_lbl := Label.new()
	x_lbl.text = "X"
	x_lbl.add_theme_font_size_override("font_size", 11)
	_roi_bar.add_child(x_lbl)

	_pan_x_slider = HSlider.new()
	_pan_x_slider.min_value = -0.4
	_pan_x_slider.max_value = 0.4
	_pan_x_slider.step = 0.02
	_pan_x_slider.value = _roi_pan.x
	_pan_x_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pan_x_slider.value_changed.connect(func(v: float):
		_roi_pan.x = v
		_roi_material.set_shader_parameter("pan", _roi_pan)
	)
	_roi_bar.add_child(_pan_x_slider)

	var y_lbl := Label.new()
	y_lbl.text = "Y"
	y_lbl.add_theme_font_size_override("font_size", 11)
	_roi_bar.add_child(y_lbl)

	_pan_y_slider = HSlider.new()
	_pan_y_slider.min_value = -0.4
	_pan_y_slider.max_value = 0.4
	_pan_y_slider.step = 0.02
	_pan_y_slider.value = _roi_pan.y
	_pan_y_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pan_y_slider.value_changed.connect(func(v: float):
		_roi_pan.y = v
		_roi_material.set_shader_parameter("pan", _roi_pan)
	)
	_roi_bar.add_child(_pan_y_slider)


func _make_header_btn(txt: String, tip: String, bg: Color) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.tooltip_text = tip
	btn.custom_minimum_size = Vector2(48, 28)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_font_size_override("font_size", 12)
	return btn


func _connect_signals() -> void:
	if has_node("/root/CameraFeedManager"):
		var cfm = get_node("/root/CameraFeedManager")
		cfm.connection_status_changed.connect(_on_cfm_status_changed)
		cfm.impact_snapshot_received.connect(_on_cfm_impact_snapshot)
		if cfm.has_signal("impact_clip_received"):
			cfm.impact_clip_received.connect(_on_cfm_impact_clip)
		_texture_rect.texture = cfm.get_texture(CAMERA_ID)
	if has_node("/root/LaunchMonitorManager"):
		var lmm = get_node("/root/LaunchMonitorManager")
		if lmm.has_signal("hit_ball") and not lmm.hit_ball.is_connected(_on_launch_monitor_shot):
			lmm.hit_ball.connect(_on_launch_monitor_shot)


func set_minimized(minimized: bool) -> void:
	_is_minimized = minimized
	if minimized:
		if _setup_dialog != null and is_instance_valid(_setup_dialog):
			_setup_dialog.queue_free()
			_setup_dialog = null
		visible = false
	else:
		visible = _is_active and not _is_popped_out and not _display_suppressed


func set_display_suppressed(suppressed: bool) -> void:
	_display_suppressed = suppressed
	if suppressed:
		if _setup_dialog != null and is_instance_valid(_setup_dialog):
			_setup_dialog.queue_free()
			_setup_dialog = null
		visible = false
	else:
		visible = _is_active and not _is_minimized and not _is_popped_out


func set_camera_active(active: bool) -> void:
	_is_active = active
	_is_minimized = false
	visible = active and not _is_popped_out and not _display_suppressed
	set_process(active)
	if has_node("/root/CameraFeedManager"):
		var cfm = get_node("/root/CameraFeedManager")
		if active:
			var cfg: Dictionary = cfm.get_channel_config(CAMERA_ID)
			if int(cfg.get("source_type", 0)) == 0:
				# Default to Square Camera Feed if bundled, else Device Camera
				var default_src := 3 if cfm.has_bundled_square_camera_feed() else 1
				cfm.configure_channel(CAMERA_ID, {"source_type": default_src}, true)
			else:
				cfm.start_stream(CAMERA_ID)
			_texture_rect.texture = cfm.get_texture(CAMERA_ID)
		else:
			cfm.stop_stream(CAMERA_ID)
			if _is_popped_out:
				_dock_from_popout(false)
	visibility_changed_custom.emit(active)


func pop_out() -> void:
	if _is_popped_out:
		return
	_is_popped_out = true
	_is_minimized = false
	visible = false
	CameraPopoutWindowClass.prepare_native_subwindows(get_tree())
	_popout_window = CameraPopoutWindowClass.new(CAMERA_ID, "Ball Impact Camera")
	_popout_window.dock_requested.connect(func(_id: String): _dock_from_popout(true))
	get_tree().root.add_child(_popout_window)
	var active_tex := _replay_texture if _is_replaying else _texture_rect.texture
	_popout_window.bind_texture(active_tex, _roi_material)
	if _status_label != null:
		_popout_window.set_status_text(_status_label.text)
	_popout_window.open_native()
	popped_out_changed.emit(true)


func _update_roi_view_size() -> void:
	if _roi_material != null and _texture_rect != null and _texture_rect.size.x > 1.0 and _texture_rect.size.y > 1.0:
		_roi_material.set_shader_parameter("view_size", _texture_rect.size)


func _dock_from_popout(show_panel: bool) -> void:
	_is_popped_out = false
	if _popout_window != null and is_instance_valid(_popout_window):
		_popout_window.queue_free()
	_popout_window = null
	visible = show_panel and _is_active and not _is_minimized and not _display_suppressed
	_update_roi_view_size.call_deferred()
	popped_out_changed.emit(false)


func trigger_impact_replay() -> void:
	if not has_node("/root/CameraFeedManager"):
		return
	var buf = get_node("/root/CameraFeedManager").get_frame_buffer(CAMERA_ID)
	var snap: Array = buf.freeze_snapshot()
	if snap.is_empty():
		return
	_replay_frames = snap
	_replay_index = 0
	_replay_accum = 0.0
	_replay_paused = false
	_is_replaying = true
	if _play_pause_btn != null:
		_play_pause_btn.text = "Pause"
	_update_mode_badge()
	_show_replay_frame(0)


func _return_to_live() -> void:
	_is_replaying = false
	_replay_paused = false
	if has_node("/root/CameraFeedManager"):
		var tex: ImageTexture = get_node("/root/CameraFeedManager").get_texture(CAMERA_ID)
		_texture_rect.texture = tex
		if _popout_window != null and is_instance_valid(_popout_window):
			_popout_window.bind_texture(tex, _roi_material)
	if _frame_label != null:
		_frame_label.text = ""
	_update_mode_badge()


func _step_replay(delta_idx: int) -> void:
	if not _is_replaying or _replay_frames.is_empty():
		return
	_replay_paused = true
	if _play_pause_btn != null:
		_play_pause_btn.text = "Play"
	_replay_index = (_replay_index + delta_idx + _replay_frames.size()) % _replay_frames.size()
	_show_replay_frame(_replay_index)


func _show_replay_frame(idx: int) -> void:
	if idx < 0 or idx >= _replay_frames.size():
		return
	var img: Image = _replay_frames[idx].get("image")
	if img == null or img.is_empty():
		return
	if _replay_texture.get_size() != Vector2(img.get_width(), img.get_height()) or _replay_texture.get_format() != img.get_format():
		_replay_texture.set_image(img)
	else:
		_replay_texture.update(img)
	_texture_rect.texture = _replay_texture
	if _popout_window != null and is_instance_valid(_popout_window):
		_popout_window.bind_texture(_replay_texture, _roi_material)
	if _frame_label != null:
		_frame_label.text = "%d/%d" % [idx + 1, _replay_frames.size()]


func _process(delta: float) -> void:
	if not _is_replaying or _replay_paused or _replay_frames.is_empty():
		return
	# Play at ~15 fps slow-mo visual rate (0.25x of 60 fps)
	var step_interval := 1.0 / (60.0 * REPLAY_SPEED)
	_replay_accum += delta
	if _replay_accum >= step_interval:
		_replay_accum = 0.0
		_replay_index += 1
		if _replay_index >= _replay_frames.size():
			_replay_index = 0
		_show_replay_frame(_replay_index)


func _on_launch_monitor_shot(_data: Dictionary) -> void:
	if not visible and not _is_popped_out:
		return
	if has_node("/root/CameraFeedManager"):
		var cfg: Dictionary = get_node("/root/CameraFeedManager").get_channel_config(CAMERA_ID)
		# For live streams (USB/IP), auto-trigger 0.25x replay after a short post-impact capture window
		if int(cfg.get("source_type", 0)) in [1, 2, 4]:
			get_tree().create_timer(0.35).timeout.connect(trigger_impact_replay)


func _on_cfm_impact_snapshot(cam_id: String, _img: Image) -> void:
	if cam_id != CAMERA_ID or not _is_replaying:
		return
	if has_node("/root/CameraFeedManager"):
		var cfg: Dictionary = get_node("/root/CameraFeedManager").get_channel_config(CAMERA_ID)
		if int(cfg.get("source_type", 0)) == 3:
			return
	_return_to_live()


func _on_cfm_impact_clip(cam_id: String, _impact_idx: int) -> void:
	if cam_id != CAMERA_ID:
		return
	trigger_impact_replay()


func _on_cfm_status_changed(cam_id: String, is_conn: bool, msg: String) -> void:
	if cam_id != CAMERA_ID:
		return
	if _status_label != null:
		_status_label.text = msg
		_status_label.add_theme_color_override("font_color", Color(0.5, 0.95, 0.7) if is_conn else Color(0.95, 0.75, 0.45))
	if _popout_window != null and is_instance_valid(_popout_window):
		_popout_window.set_status_text(msg)


func _update_mode_badge() -> void:
	if _mode_badge == null:
		return
	if _is_replaying:
		_mode_badge.text = "REPLAY 0.25x"
		_mode_badge.add_theme_color_override("font_color", Color(1.0, 0.75, 0.25))
	else:
		_mode_badge.text = "LIVE"
		_mode_badge.add_theme_color_override("font_color", Color(0.3, 0.95, 0.6))


func _toggle_setup_dialog() -> void:
	if _setup_dialog != null and is_instance_valid(_setup_dialog):
		_setup_dialog.queue_free()
		_setup_dialog = null
		return
	_build_setup_dialog()


func _build_setup_dialog() -> void:
	if not has_node("/root/CameraFeedManager"):
		return
	var cfm = get_node("/root/CameraFeedManager")
	var cfg: Dictionary = cfm.get_channel_config(CAMERA_ID)

	_setup_dialog = PanelContainer.new()
	_setup_dialog.name = "BallCamSetupDialog"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.12, 0.16, 0.96)
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.3, 0.7, 0.95, 0.9)
	sb.set_content_margin_all(12)
	_setup_dialog.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_setup_dialog.add_child(vbox)

	var hdr := Label.new()
	hdr.text = "Ball Impact Camera Source"
	hdr.add_theme_font_size_override("font_size", 14)
	vbox.add_child(hdr)

	var src_opt := OptionButton.new()
	src_opt.add_item("Square Camera Bridge (Omni / Home Edition)", 3)
	src_opt.add_item("USB Webcam / Capture Card", 1)
	src_opt.add_item("IP / Phone Camera (HTTP MJPEG)", 2)
	if cfm.has_native_square_bridge():
		src_opt.add_item("Square Native USB-C", 4)
	var cur_src: int = int(cfg.get("source_type", 3))
	for i in range(src_opt.item_count):
		if src_opt.get_item_id(i) == cur_src:
			src_opt.select(i)
			break
	vbox.add_child(src_opt)

	var url_edit := LineEdit.new()
	url_edit.placeholder_text = "MJPEG URL (e.g. http://192.168.1.50:8080/video)"
	url_edit.text = str(cfg.get("ip_url", ""))
	vbox.add_child(url_edit)

	var dev_opt := OptionButton.new()
	var devs: Array = cfm.list_device_cameras()
	if devs.is_empty():
		dev_opt.add_item("Default Device Camera (0)", 0)
	else:
		for d in devs:
			dev_opt.add_item("%s (%s)" % [d["name"], d["backend"]], int(d["index"]))
	vbox.add_child(dev_opt)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	var apply_btn := _make_header_btn("Connect", "Save and start camera feed", Color(0.14, 0.45, 0.30, 0.95))
	apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	apply_btn.pressed.connect(func():
		var chosen_src := src_opt.get_selected_id()
		var chosen_dev := dev_opt.get_selected_id()
		cfm.configure_channel(CAMERA_ID, {
			"source_type": chosen_src,
			"device_index": chosen_dev,
			"ip_url": url_edit.text,
		}, true)
		_setup_dialog.queue_free()
		_setup_dialog = null
	)
	btn_row.add_child(apply_btn)

	var cancel_btn := _make_header_btn("Close", "Close setup", Color(0.32, 0.22, 0.24, 0.95))
	cancel_btn.pressed.connect(func():
		_setup_dialog.queue_free()
		_setup_dialog = null
	)
	btn_row.add_child(cancel_btn)

	add_child(_setup_dialog)
