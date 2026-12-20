class_name PuttingCameraWidget
extends Control

## Self-contained Putting Camera Widget with live video feed, overlay,
## state machine, 90-degree rotation support, and camera setup dialog.
## Designed for use in Putting Practice minigames, Driving Range, and Course Play.

signal putt_detected(putt_data: Dictionary)
signal visibility_changed_custom(is_visible: bool)

var _panel: PanelContainer = null
var _camera_feed_rect: TextureRect = null
var _overlay: PuttingCameraOverlay = null
var _state_machine: PuttingCameraStateMachine = null
var _camera_rotate_btn: Button = null
var _camera_flip_btn: Button = null
var _camera_minimize_btn: Button = null
var _camera_restore_pill: Button = null
var _overlay_status_vbox: VBoxContainer = null
var _feed_status_label: Label = null
var _align_slider: HSlider = null

enum PickerMode { NONE, PICK_BALL, PICK_BACKGROUND }

const MJPEGStreamReaderClass = preload("res://UI/PuttingCamera/mjpeg_stream_reader.gd")
const CameraPopoutWindowClass = preload("res://scripts/cameras/camera_window.gd")

var _popout_window: Window = null

var _picker_mode: PickerMode = PickerMode.NONE
var _color_profile: PuttingColorProfile = null
var _last_feed_image: Image = null

var _http_req: HTTPRequest = null
var _mjpeg_reader: Node = null
var _is_active: bool = false
var _is_minimized: bool = false
var _phone_stream_failed_count: int = 0
var _is_requesting_frame: bool = false
var _stream_established: bool = false
var _mjpeg_fallback_triggered: bool = false
var _mjpeg_connect_start_msec: int = 0
var _alt_endpoint_idx: int = 0
var _current_camera_feed_index: int = 0

var camera_rotation_deg: int:
	get:
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			return int(GlobalSettings.range_settings.putting_camera_rotation.value)
		return _local_rotation_deg
	set(val):
		_local_rotation_deg = val % 360
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			GlobalSettings.range_settings.putting_camera_rotation.set_value(_local_rotation_deg)
			GlobalSettings.save_settings()
		if _camera_feed_rect != null and _camera_feed_rect.material != null:
			_camera_feed_rect.material.set_shader_parameter("manual_rotation_rad", deg_to_rad(float(_local_rotation_deg)))

var _local_rotation_deg: int = 0

var _phone_cam_url: String:
	get:
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			return GlobalSettings.range_settings.phone_cam_url.value
		return ""
	set(val):
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			GlobalSettings.range_settings.phone_cam_url.set_value(val)
			GlobalSettings.save_settings()

var _use_phone_stream: bool:
	get:
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			return GlobalSettings.range_settings.use_phone_stream.value
		return false
	set(val):
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			GlobalSettings.range_settings.use_phone_stream.set_value(val)
			GlobalSettings.save_settings()

var putting_min_speed_mph: float:
	get:
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			if GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("putting_min_speed_mph"):
				return float(GlobalSettings.range_settings.putting_min_speed_mph.value)
		return 1.5
	set(val):
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			GlobalSettings.range_settings.putting_min_speed_mph.set_value(val)
			GlobalSettings.save_settings()
		if _state_machine != null:
			_state_machine.min_putt_speed_mph = val

var putting_max_speed_mph: float:
	get:
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			if GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("putting_max_speed_mph"):
				return float(GlobalSettings.range_settings.putting_max_speed_mph.value)
		return 20.0
	set(val):
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			GlobalSettings.range_settings.putting_max_speed_mph.set_value(val)
			GlobalSettings.save_settings()
		if _state_machine != null:
			_state_machine.max_putt_speed_mph = val

var putting_mishit_filter_enabled: bool:
	get:
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			if GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("putting_mishit_filter_enabled"):
				return bool(GlobalSettings.range_settings.putting_mishit_filter_enabled.value)
		return true
	set(val):
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			GlobalSettings.range_settings.putting_mishit_filter_enabled.set_value(val)
			GlobalSettings.save_settings()
		if _state_machine != null:
			_state_machine.mishit_filter_enabled = val

var putting_speed_calibration: float:
	get:
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			if GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("putting_speed_calibration"):
				return float(GlobalSettings.range_settings.putting_speed_calibration.value)
		return 1.0
	set(val):
		var clamped: float = clampf(val, 0.4, 2.0)
		if is_inside_tree() and has_node("/root/GlobalSettings"):
			GlobalSettings.range_settings.putting_speed_calibration.set_value(clamped)
			GlobalSettings.save_settings()
		if _state_machine != null:
			_state_machine.speed_calibration_multiplier = clamped


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_color_profile = PuttingColorProfile.new()
	_color_profile.load_from_settings()

	_build_ui()

	if _state_machine != null and _state_machine.detector != null:
		_state_machine.detector.color_profile = _color_profile
	_sync_overlay_color_swatches()

	# Connect to PuttingCameraService signals on desktop (or PoseDetectionBridge on Android)
	var put_service = _get_putting_service()
	if put_service != null:
		if put_service.has_signal("cameras_updated") and not put_service.cameras_updated.is_connected(_on_desktop_cameras_updated):
			put_service.cameras_updated.connect(_on_desktop_cameras_updated)

	var bridge = _get_pose_bridge()
	if bridge != null:
		var is_and = _is_android_platform()
		if is_and:
			if bridge.has_signal("desktop_frame_received") and not bridge.desktop_frame_received.is_connected(_on_desktop_frame_received):
				bridge.desktop_frame_received.connect(_on_desktop_frame_received)
			if bridge.has_signal("desktop_cameras_updated") and not bridge.desktop_cameras_updated.is_connected(_on_desktop_cameras_updated):
				bridge.desktop_cameras_updated.connect(_on_desktop_cameras_updated)

	if CameraServer.has_signal("camera_feed_added"):
		CameraServer.connect("camera_feed_added", func(_id):
			if _is_active and not _use_phone_stream:
				_update_camera_feed(true)
		)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		if _is_active and not _use_phone_stream:
			var bridge = _get_pose_bridge()
			var is_desk_active = bridge != null and bridge.has_method("is_desktop_camera_active") and bridge.is_desktop_camera_active()
			if not is_desk_active:
				_update_camera_feed(true)


func _pop_out_window() -> void:
	if _popout_window != null and is_instance_valid(_popout_window):
		return
	_popout_window = CameraPopoutWindowClass.new("putter", "Putting Camera")
	_popout_window.dock_requested.connect(func(_id: String):
		if _popout_window != null and is_instance_valid(_popout_window):
			_popout_window.queue_free()
		_popout_window = null
		if _panel != null and _is_active and not _is_minimized:
			_panel.visible = true
	)
	get_tree().root.add_child(_popout_window)
	if _camera_feed_rect != null:
		_popout_window.bind_texture(_camera_feed_rect.texture, _camera_feed_rect.material)
	if _panel != null:
		_panel.visible = false
	_popout_window.popup()


func _exit_tree() -> void:
	_close_camera_setup_dialog()
	set_camera_active(false)


func _unhandled_input(event: InputEvent) -> void:
	var cam_setup = _find_active_camera_setup_dialog()
	if cam_setup != null and is_instance_valid(cam_setup) and cam_setup.visible:
		if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE):
			_close_camera_setup_dialog(cam_setup)
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
			return


var _camera_server_process_time: float = 0.0
const CAMERA_SERVER_PROCESS_INTERVAL: float = 0.04

func _process(delta: float) -> void:
	if not _is_active or _use_phone_stream:
		return
	if _camera_feed_rect != null and _camera_feed_rect.texture == null:
		if CameraServer.is_monitoring_feeds() and CameraServer.get_feed_count() > 0:
			_update_camera_feed(true)

	if _state_machine != null and _camera_feed_rect != null and _camera_feed_rect.texture != null:
		var pose_bridge = _get_pose_bridge()
		var bridge_active: bool = pose_bridge != null and pose_bridge.has_method("is_desktop_camera_active") and pose_bridge.is_desktop_camera_active()
		if not bridge_active:
			_camera_server_process_time += delta
			if _camera_server_process_time >= CAMERA_SERVER_PROCESS_INTERVAL:
				_camera_server_process_time = 0.0
				var img: Image = null
				var tex = _camera_feed_rect.texture
				if tex != null and tex.has_method("get_image"):
					img = tex.get_image()
					if img != null and not img.is_empty():
						if img.is_compressed():
							img.decompress()
						if img.get_format() != Image.FORMAT_RGBA8 and img.get_format() != Image.FORMAT_RGB8:
							img.convert(Image.FORMAT_RGBA8)
				if (img == null or img.is_empty()) and is_inside_tree():
					var vp = get_viewport()
					if vp != null:
						var vp_tex = vp.get_texture()
						if vp_tex != null:
							var full_img = vp_tex.get_image()
							if full_img != null and not full_img.is_empty():
								if full_img.is_compressed():
									full_img.decompress()
								if full_img.get_format() != Image.FORMAT_RGBA8 and full_img.get_format() != Image.FORMAT_RGB8:
									full_img.convert(Image.FORMAT_RGBA8)
								var target_rect: Rect2 = _camera_feed_rect.get_global_rect()
								var vp_sz = vp.get_visible_rect().size
								if target_rect.size.x > 10 and target_rect.size.y > 10:
									var crop_x = clamp(int(target_rect.position.x), 0, int(vp_sz.x - 10))
									var crop_y = clamp(int(target_rect.position.y), 0, int(vp_sz.y - 10))
									var crop_w = clamp(int(target_rect.size.x), 10, int(vp_sz.x - crop_x))
									var crop_h = clamp(int(target_rect.size.y), 10, int(vp_sz.y - crop_y))
									if crop_w > 0 and crop_h > 0:
										img = full_img.get_region(Rect2i(crop_x, crop_y, crop_w, crop_h))
				if img != null and not img.is_empty():
					var active_img = img
					if camera_rotation_deg != 0:
						active_img = img.duplicate()
						apply_image_rotation(active_img)
					_last_feed_image = active_img
					_state_machine.process_frame(active_img)


func _build_ui() -> void:
	# 1. Main Camera Panel
	_panel = PanelContainer.new()
	_panel.name = "PuttingCameraPanel"
	_panel.visible = false
	_panel.position = Vector2(20, 20)
	_panel.custom_minimum_size = Vector2(320, 325)
	_panel.size = Vector2(320, 325)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var panel_style = StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.09, 0.12, 0.92)
	panel_style.corner_radius_top_left = 12
	panel_style.corner_radius_top_right = 12
	panel_style.corner_radius_bottom_left = 12
	panel_style.corner_radius_bottom_right = 12
	panel_style.border_width_left = 1
	panel_style.border_width_top = 1
	panel_style.border_width_right = 1
	panel_style.border_width_bottom = 1
	panel_style.border_color = Color(0.2, 0.5, 0.7, 0.8)
	panel_style.content_margin_left = 8
	panel_style.content_margin_top = 8
	panel_style.content_margin_right = 8
	panel_style.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(_panel)

	var main_vbox = VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 4)
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(main_vbox)

	# 2. Header Bar
	var header = HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 4)

	var title = Label.new()
	title.text = "🎯 PUTTING CAM"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0))
	header.add_child(title)

	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	var is_mob: bool = MobilePerformance.is_mobile()

	# Setup Button
	var setup_btn = Button.new()
	setup_btn.name = "SetupButton"
	setup_btn.text = "⚙️"
	setup_btn.tooltip_text = "Camera Setup (Connect Phone WiFi Stream or select Webcam)"
	setup_btn.custom_minimum_size = Vector2(44, 44) if is_mob else Vector2(36, 32)
	_apply_btn_style(setup_btn, Color(0.2, 0.45, 0.65, 0.9))
	setup_btn.pressed.connect(_toggle_camera_setup_dialog)
	header.add_child(setup_btn)

	# Color Picker / Profile Button
	var color_pick_btn = Button.new()
	color_pick_btn.name = "ColorPickButton"
	color_pick_btn.text = "🎨"
	color_pick_btn.tooltip_text = "Pick Ball or Mat/Background Color from Video Feed"
	color_pick_btn.custom_minimum_size = Vector2(44, 44) if is_mob else Vector2(36, 32)
	_apply_btn_style(color_pick_btn, Color(0.48, 0.28, 0.58, 0.9))
	color_pick_btn.pressed.connect(_open_color_picker_menu)
	header.add_child(color_pick_btn)

	# Rotate 90° Button
	_camera_rotate_btn = Button.new()
	_camera_rotate_btn.name = "RotateButton"
	_update_rotate_button_text()
	_camera_rotate_btn.custom_minimum_size = Vector2(68, 44) if is_mob else Vector2(56, 32)
	_camera_rotate_btn.add_theme_font_size_override("font_size", 14 if is_mob else 12)
	_apply_btn_style(_camera_rotate_btn, Color(0.25, 0.50, 0.40, 0.9))
	_camera_rotate_btn.pressed.connect(rotate_camera_90)
	header.add_child(_camera_rotate_btn)

	# Flip/Source Button
	_camera_flip_btn = Button.new()
	_camera_flip_btn.text = "🔄"
	_camera_flip_btn.tooltip_text = "Cycle through local camera inputs"
	_camera_flip_btn.custom_minimum_size = Vector2(44, 44) if is_mob else Vector2(36, 32)
	_apply_btn_style(_camera_flip_btn, Color(0.2, 0.4, 0.6, 0.9))
	_camera_flip_btn.pressed.connect(_on_flip_camera_pressed)
	header.add_child(_camera_flip_btn)

	# Pop-Out Button
	var popout_btn := Button.new()
	popout_btn.name = "PopoutButton"
	popout_btn.text = "↗"
	popout_btn.tooltip_text = "Pop out Putting Cam to separate monitor window"
	popout_btn.custom_minimum_size = Vector2(44, 44) if is_mob else Vector2(32, 32)
	_apply_btn_style(popout_btn, Color(0.18, 0.34, 0.52, 0.9))
	popout_btn.pressed.connect(_pop_out_window)
	header.add_child(popout_btn)

	# Minimize Button
	_camera_minimize_btn = Button.new()
	_camera_minimize_btn.text = "🗕"
	_camera_minimize_btn.tooltip_text = "Minimize Putting Cam (Keeps tracking in background)"
	_camera_minimize_btn.custom_minimum_size = Vector2(44, 44) if is_mob else Vector2(32, 32)
	_apply_btn_style(_camera_minimize_btn, Color(0.25, 0.35, 0.45, 0.9))
	_camera_minimize_btn.pressed.connect(minimize)
	header.add_child(_camera_minimize_btn)

	main_vbox.add_child(header)

	# 3. Video Feed Container
	var feed_container = PanelContainer.new()
	feed_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feed_container.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var inner_style = StyleBoxFlat.new()
	inner_style.bg_color = Color(0.04, 0.05, 0.07, 0.95)
	inner_style.corner_radius_top_left = 8
	inner_style.corner_radius_top_right = 8
	inner_style.corner_radius_bottom_left = 8
	inner_style.corner_radius_bottom_right = 8
	feed_container.add_theme_stylebox_override("panel", inner_style)

	_camera_feed_rect = TextureRect.new()
	_camera_feed_rect.name = "CameraFeedRect"
	_camera_feed_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_camera_feed_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_camera_feed_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_camera_feed_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_camera_feed_rect.mouse_filter = Control.MOUSE_FILTER_PASS
	_camera_feed_rect.gui_input.connect(_on_feed_gui_input)
	feed_container.add_child(_camera_feed_rect)

	# 4. Putting Camera Overlay
	_overlay = PuttingCameraOverlay.new()
	_overlay.name = "PuttingCameraOverlay"
	_overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_overlay.gui_input.connect(_on_overlay_gui_input)
	feed_container.add_child(_overlay)

	# 5. Status Overlay for Searching/Errors
	_overlay_status_vbox = VBoxContainer.new()
	_overlay_status_vbox.name = "OverlayStatusVBox"
	_overlay_status_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_overlay_status_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay_status_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_overlay_status_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_feed_status_label = Label.new()
	_feed_status_label.name = "FeedStatusLabel"
	_feed_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feed_status_label.add_theme_font_size_override("font_size", 13)
	_feed_status_label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	_overlay_status_vbox.add_child(_feed_status_label)
	feed_container.add_child(_overlay_status_vbox)

	main_vbox.add_child(feed_container)

	# Track Line Alignment Controls (avoids camera stand obstruction)
	var align_container = PanelContainer.new()
	align_container.name = "TrackLineAlignContainer"
	var align_style = StyleBoxFlat.new()
	align_style.bg_color = Color(0.06, 0.08, 0.11, 0.9)
	align_style.corner_radius_bottom_left = 8
	align_style.corner_radius_bottom_right = 8
	align_style.corner_radius_top_left = 8
	align_style.corner_radius_top_right = 8
	align_style.content_margin_left = 6
	align_style.content_margin_top = 2
	align_style.content_margin_right = 6
	align_style.content_margin_bottom = 2
	align_container.add_theme_stylebox_override("panel", align_style)

	var align_hbox = HBoxContainer.new()
	align_hbox.add_theme_constant_override("separation", 6 if is_mob else 4)
	align_hbox.alignment = BoxContainer.ALIGNMENT_CENTER

	var line_lbl = Label.new()
	line_lbl.text = "🎯 Line:"
	line_lbl.add_theme_font_size_override("font_size", 13 if is_mob else 11)
	line_lbl.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	align_hbox.add_child(line_lbl)

	var left_btn = Button.new()
	left_btn.text = "◀"
	left_btn.tooltip_text = "Move Ball Circle & Track Line Left"
	left_btn.custom_minimum_size = Vector2(42, 44) if is_mob else Vector2(30, 28)
	left_btn.add_theme_font_size_override("font_size", 18 if is_mob else 14)
	_apply_btn_style(left_btn, Color(0.2, 0.35, 0.45, 0.85))
	left_btn.pressed.connect(func():
		if _overlay != null:
			_overlay.set_circle_x(_overlay.circle_center.x - 0.03, true)
	)
	align_hbox.add_child(left_btn)

	_align_slider = HSlider.new()
	_align_slider.name = "TrackLineSlider"
	_align_slider.min_value = 0.15
	_align_slider.max_value = 0.85
	_align_slider.step = 0.01
	_align_slider.value = _overlay.circle_center.x
	_align_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_align_slider.custom_minimum_size = Vector2(70, 48 if is_mob else 36)
	_align_slider.tooltip_text = "Move Track Line left or right (avoids camera stand obstruction)"
	ThemeManager.apply_slider_style(_align_slider, 48 if is_mob else 36, 70)
	_align_slider.value_changed.connect(func(val: float):
		if _overlay != null:
			_overlay.set_circle_x(val, true)
	)
	align_hbox.add_child(_align_slider)

	var right_btn = Button.new()
	right_btn.text = "▶"
	right_btn.tooltip_text = "Move Ball Circle & Track Line Right"
	right_btn.custom_minimum_size = Vector2(42, 44) if is_mob else Vector2(30, 28)
	right_btn.add_theme_font_size_override("font_size", 18 if is_mob else 14)
	_apply_btn_style(right_btn, Color(0.2, 0.35, 0.45, 0.85))
	right_btn.pressed.connect(func():
		if _overlay != null:
			_overlay.set_circle_x(_overlay.circle_center.x + 0.03, true)
	)
	align_hbox.add_child(right_btn)

	var center_btn = Button.new()
	center_btn.text = "Center"
	center_btn.tooltip_text = "Reset Track Line to Center (50%)"
	center_btn.custom_minimum_size = Vector2(60, 44) if is_mob else Vector2(50, 28)
	center_btn.add_theme_font_size_override("font_size", 13 if is_mob else 11)
	_apply_btn_style(center_btn, Color(0.25, 0.4, 0.35, 0.85))
	center_btn.pressed.connect(func():
		if _overlay != null:
			_overlay.reset_circle_x()
	)
	align_hbox.add_child(center_btn)

	align_container.add_child(align_hbox)
	main_vbox.add_child(align_container)

	_overlay.circle_position_changed.connect(func(new_pos: Vector2):
		if _align_slider != null:
			_align_slider.set_value_no_signal(new_pos.x)
	)

	# 6. State Machine
	_state_machine = PuttingCameraStateMachine.new()
	_state_machine.name = "PuttingCameraStateMachine"
	_state_machine.overlay = _overlay
	add_child(_state_machine)
	_state_machine.putt_detected.connect(_on_putt_detected)
	_state_machine.putt_rejected.connect(_on_putt_rejected)

	# 7. Floating Restore Pill (when minimized)
	_camera_restore_pill = Button.new()
	_camera_restore_pill.name = "CameraRestorePill"
	_camera_restore_pill.text = "🎯 Putting Cam [REC] 🗖"
	_camera_restore_pill.tooltip_text = "Putting Cam is tracking in background. Click to expand preview."
	_camera_restore_pill.visible = false
	_camera_restore_pill.position = Vector2(20, 20)
	_camera_restore_pill.custom_minimum_size = Vector2(210, 48) if is_mob else Vector2(190, 44)
	_camera_restore_pill.add_theme_font_size_override("font_size", 15 if is_mob else 13)
	_apply_btn_style(_camera_restore_pill, Color(0.18, 0.40, 0.30, 0.9))
	_camera_restore_pill.pressed.connect(restore)
	add_child(_camera_restore_pill)


func set_panel_position(pos: Vector2) -> void:
	if _panel != null:
		_panel.position = pos
	if _camera_restore_pill != null:
		_camera_restore_pill.position = pos


func get_panel_position() -> Vector2:
	return _panel.position if _panel != null else Vector2.ZERO


func set_panel_size(sz: Vector2) -> void:
	if _panel != null:
		_panel.custom_minimum_size = sz
		_panel.size = sz


func get_panel_size() -> Vector2:
	return _panel.size if _panel != null else Vector2.ZERO


func _open_color_picker_menu() -> void:
	var existing = get_node_or_null("ColorPickerMenu")
	if existing != null and is_instance_valid(existing):
		if not existing.is_queued_for_deletion():
			remove_child(existing)
			existing.queue_free()
		return

	var menu = PopupMenu.new()
	menu.name = "ColorPickerMenu"
	menu.add_item("🏐 Pick Ball Color (Click Ball on Feed)", 0)
	menu.add_item("🟩 Pick Mat/Background Color (Click Mat)", 1)
	menu.add_separator()
	menu.add_item("🔄 Reset to Auto-Detect (Default)", 2)
	menu.id_pressed.connect(func(id: int):
		match id:
			0:
				_picker_mode = PickerMode.PICK_BALL
				if _overlay != null:
					_overlay.picker_active = true
				_show_picker_instructions("👉 CLICK ON THE BALL in the video feed below")
			1:
				_picker_mode = PickerMode.PICK_BACKGROUND
				if _overlay != null:
					_overlay.picker_active = true
				_show_picker_instructions("👉 CLICK ON THE MAT/BACKGROUND in the video feed below")
			2:
				if _color_profile != null:
					_color_profile.ball_configured = false
					_color_profile.bg_configured = false
					_color_profile.save_to_settings()
				_update_color_profile()
				_show_picker_instructions("Reset to auto-detect ball mode")
		menu.queue_free()
	)
	add_child(menu)
	ThemeManager.style_popup_menu(menu, 18 if MobilePerformance.is_mobile() else 15)
	menu.popup_centered()


func _show_picker_instructions(msg: String) -> void:
	_update_status_overlay(msg, true)
	get_tree().create_timer(3.5).timeout.connect(func():
		if _picker_mode == PickerMode.NONE:
			_update_status_overlay("", false)
	)


func _on_overlay_gui_input(event: InputEvent) -> void:
	if _picker_mode != PickerMode.NONE:
		_on_feed_gui_input(event)


func _on_feed_gui_input(event: InputEvent) -> void:
	if _picker_mode == PickerMode.NONE:
		return

	if event is InputEventMouseMotion and _overlay != null:
		_overlay.picker_cursor_pos = event.position
		return

	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return

	if _last_feed_image == null or _camera_feed_rect == null:
		_picker_mode = PickerMode.NONE
		if _overlay != null:
			_overlay.picker_active = false
		return

	var feed_sz = _camera_feed_rect.size
	var img_w = _last_feed_image.get_width()
	var img_h = _last_feed_image.get_height()
	if feed_sz.x <= 1.0 or feed_sz.y <= 1.0 or img_w < 2 or img_h < 2:
		return

	# Account for STRETCH_KEEP_ASPECT_CENTERED
	var draw_scale = minf(feed_sz.x / float(img_w), feed_sz.y / float(img_h))
	var draw_w = float(img_w) * draw_scale
	var draw_h = float(img_h) * draw_scale
	var pad_x = (feed_sz.x - draw_w) * 0.5
	var pad_y = (feed_sz.y - draw_h) * 0.5

	var click_pos = event.position
	var img_x = int((click_pos.x - pad_x) / maxf(draw_scale, 0.0001))
	var img_y = int((click_pos.y - pad_y) / maxf(draw_scale, 0.0001))

	img_x = clampi(img_x, 0, img_w - 1)
	img_y = clampi(img_y, 0, img_h - 1)

	var sampled_hsv: Vector3 = PuttingBallDetector.sample_patch_hsv(_last_feed_image, Vector2i(img_x, img_y), 3, false)
	if sampled_hsv.x >= 0.0 and _color_profile != null:

		match _picker_mode:
			PickerMode.PICK_BALL:
				_color_profile.ball_hsv = sampled_hsv
				_color_profile.ball_configured = true
				_show_picker_instructions("✅ Ball Color Set (H: %.0f°, S: %.2f, V: %.2f)" % [sampled_hsv.x, sampled_hsv.y, sampled_hsv.z])
			PickerMode.PICK_BACKGROUND:
				_color_profile.bg_hsv = sampled_hsv
				_color_profile.bg_configured = true
				_show_picker_instructions("✅ Mat Color Set (H: %.0f°, S: %.2f, V: %.2f)" % [sampled_hsv.x, sampled_hsv.y, sampled_hsv.z])

		_color_profile.save_to_settings()
		_update_color_profile()

	_picker_mode = PickerMode.NONE
	if _overlay != null:
		_overlay.picker_active = false


func _update_color_profile() -> void:
	if _color_profile != null:
		_color_profile.load_from_settings()
		if _state_machine != null and _state_machine.detector != null:
			_state_machine.detector.color_profile = _color_profile
			_state_machine.reset()
	_sync_overlay_color_swatches()


func _sync_overlay_color_swatches() -> void:
	if _overlay == null or _color_profile == null:
		return

	_overlay.ball_color_configured = _color_profile.ball_configured
	if _color_profile.ball_configured:
		_overlay.ball_color_swatch = Color.from_hsv(_color_profile.ball_hsv.x / 360.0, _color_profile.ball_hsv.y, _color_profile.ball_hsv.z)

	_overlay.bg_color_configured = _color_profile.bg_configured
	if _color_profile.bg_configured:
		_overlay.bg_color_swatch = Color.from_hsv(_color_profile.bg_hsv.x / 360.0, _color_profile.bg_hsv.y, _color_profile.bg_hsv.z)


func _update_rotate_button_text() -> void:
	if _camera_rotate_btn != null:
		var deg = camera_rotation_deg
		_camera_rotate_btn.text = "🔁 %d°" % deg
		_camera_rotate_btn.tooltip_text = "Rotate Camera Feed 90° (Current: %d°). Align feed with putting roll direction." % deg


## Rotates the incoming video feed and ball detection by 90 degrees clockwise
func rotate_camera_90() -> void:
	camera_rotation_deg = (camera_rotation_deg + 90) % 360
	_update_rotate_button_text()
	if _state_machine != null:
		_state_machine.reset()
	print("[PuttingCamWidget] Camera rotation set to: %d°" % camera_rotation_deg)


## Helper to apply rotation to an Image
func apply_image_rotation(img: Image) -> Image:
	if img == null:
		return null
	var deg = camera_rotation_deg
	match deg:
		90:
			img.rotate_90(CLOCKWISE)
		180:
			img.rotate_180()
		270:
			img.rotate_90(COUNTERCLOCKWISE)
		_:
			pass
	return img


func set_camera_active(active: bool) -> void:
	_is_active = active
	if active:
		_is_minimized = false
		if _panel != null:
			_panel.visible = true
		if _camera_restore_pill != null:
			_camera_restore_pill.visible = false
		if _state_machine != null:
			_state_machine.reset()
		_update_camera_feed(true)
	else:
		if _panel != null:
			_panel.visible = false
		if _camera_restore_pill != null:
			_camera_restore_pill.visible = false
		_close_camera_setup_dialog()
		_update_camera_feed(false)
		if _state_machine != null:
			_state_machine.reset()
	visibility_changed_custom.emit(active)


func is_camera_active() -> bool:
	return _is_active


func is_camera_minimized() -> bool:
	return _is_minimized


func _get_pose_bridge() -> Node:
	if Engine.has_singleton("PoseDetectionBridge"):
		return Engine.get_singleton("PoseDetectionBridge")
	if is_inside_tree():
		return get_node_or_null("/root/PoseDetectionBridge")
	var tree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		return tree.root.get_node_or_null("PoseDetectionBridge")
	return null


func _get_putting_service() -> Node:
	if Engine.has_singleton("PuttingCameraService"):
		return Engine.get_singleton("PuttingCameraService")
	if is_inside_tree():
		return get_node_or_null("/root/PuttingCameraService")
	var tree = Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		return tree.root.get_node_or_null("PuttingCameraService")
	return null


func _is_android_platform() -> bool:
	if OS.has_feature("android") or OS.get_name() == "Android":
		return true
	var bridge = _get_pose_bridge()
	if bridge != null and "_is_android" in bridge and bridge._is_android:
		return true
	return false


func minimize() -> void:
	if not _is_active:
		return
	_close_camera_setup_dialog()
	_is_minimized = true
	_panel.visible = false
	_camera_restore_pill.visible = true
	visibility_changed_custom.emit(false)


func restore() -> void:
	if not _is_active:
		set_camera_active(true)
		return
	_is_minimized = false
	_panel.visible = true
	_camera_restore_pill.visible = false
	visibility_changed_custom.emit(true)


func on_next_shot_started() -> void:
	if _state_machine != null and _state_machine.current_state == PuttingCameraStateMachine.State.EXECUTION:
		_state_machine._transition_to(PuttingCameraStateMachine.State.IDLE)


func _on_putt_detected(speed_mph: float, hla_deg: float) -> void:
	var putt_data: Dictionary = {
		"Speed": speed_mph,
		"BallSpeed": speed_mph,
		"VLA": 0.0,
		"HLA": hla_deg,
		"TotalSpin": 0.0,
		"SpinAxis": 0.0,
		"BackSpin": 0.0,
		"SideSpin": 0.0,
		"Club": "Pt",
		"ShotType": "putt",
		"Source": "PuttingCamera",
	}
	print("[PuttingCamWidget] Dispatching putt: %s" % str(putt_data))
	putt_detected.emit(putt_data)


func _on_putt_rejected(reason: String, speed_mph: float) -> void:
	print("[PuttingCamWidget] Putt rejected (%s): %.1f mph — not registered as hit" % [reason, speed_mph])


func _stop_local_camera_stream() -> void:
	var put_service = _get_putting_service()
	if put_service != null and put_service.has_method("stop_camera"):
		put_service.stop_camera()
	var pose_bridge = _get_pose_bridge()
	if pose_bridge != null and pose_bridge.has_method("stop_android_camera"):
		pose_bridge.stop_android_camera()
	if _mjpeg_reader != null and _mjpeg_reader.has_method("stop_stream") and not _use_phone_stream:
		_mjpeg_reader.stop_stream()
	if _camera_feed_rect != null:
		_camera_feed_rect.material = null
	if CameraServer.is_monitoring_feeds():
		for feed in CameraServer.feeds():
			if feed != null:
				feed.feed_is_active = false
		CameraServer.set_monitoring_feeds(false)


func _start_local_mjpeg_stream() -> void:
	if _mjpeg_reader == null:
		_mjpeg_reader = MJPEGStreamReaderClass.new()
		_mjpeg_reader.name = "MJPEGStreamReader"
		add_child(_mjpeg_reader)
		_mjpeg_reader.frame_received.connect(_on_mjpeg_frame_received)
		_mjpeg_reader.connection_status_changed.connect(_on_mjpeg_connection_changed)
	var put_service = _get_putting_service()
	var stream_url = put_service.get_stream_url() if put_service != null else "http://127.0.0.1:49155/video"
	_mjpeg_reader.start_stream(stream_url)


func _stop_phone_camera_stream() -> void:
	_is_requesting_frame = false
	if _mjpeg_reader != null and _mjpeg_reader.has_method("stop_stream"):
		_mjpeg_reader.stop_stream()
	if _http_req != null and _http_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_http_req.cancel_request()


func _find_default_camera_index(feeds: Array = []) -> int:
	if feeds.is_empty():
		if CameraServer.is_monitoring_feeds():
			feeds = CameraServer.feeds()
	for i in range(feeds.size()):
		var feed = feeds[i]
		if feed != null and feed.get_position() == CameraFeed.FEED_BACK:
			return i
	return 0


func _update_camera_feed(active: bool) -> void:
	var put_service = _get_putting_service()
	var pose_bridge = _get_pose_bridge()

	if not active:
		_stop_local_camera_stream()
		_stop_phone_camera_stream()
		if _camera_feed_rect != null:
			_camera_feed_rect.material = null
			_camera_feed_rect.texture = null
		_update_status_overlay("PUTTING CAMERA FEED\n[ Click ⚙️ Setup to connect ]", true)
		return

	# If using phone/WiFi stream, stop all local/device cameras immediately
	if _use_phone_stream:
		_stop_local_camera_stream()
		if not _phone_cam_url.is_empty():
			_start_phone_camera_stream(_phone_cam_url)
		else:
			if _camera_feed_rect != null:
				_camera_feed_rect.material = null
				_camera_feed_rect.texture = null
			_update_status_overlay("NO PHONE STREAM URL\n[ Click ⚙️ Setup for Phone Stream ]", true)
		return

	# Stop any phone stream polling before starting local camera
	_stop_phone_camera_stream()

	# If local MJPEG stream is already actively streaming, maintain it
	if _mjpeg_reader != null and _mjpeg_reader.has_method("is_active") and _mjpeg_reader.is_active():
		_update_status_overlay("", false)
		return

	var is_android: bool = _is_android_platform()

	# If Android camera is already actively streaming via PoseDetectionBridge, maintain it
	if is_android and pose_bridge != null and pose_bridge.has_method("is_desktop_camera_active") and pose_bridge.is_desktop_camera_active():
		_update_status_overlay("", false)
		return

	# Request permission on mobile OS if needed
	if OS.has_feature("android") or OS.has_feature("ios"):
		var permissions: Variant = OS.call("get_granted_permissions") if OS.has_method("get_granted_permissions") else []
		var has_cam_perm: bool = false
		if permissions is PackedStringArray or permissions is Array:
			has_cam_perm = "android.permission.CAMERA" in permissions
		if not has_cam_perm:
			if OS.has_method("request_permission"):
				OS.call("request_permission", "android.permission.CAMERA")
			elif OS.has_method("request_permissions"):
				OS.call("request_permissions")
			_update_status_overlay("CAMERA PERMISSION REQUIRED\n[ Please grant camera permission when prompted ]", true)
			if _camera_feed_rect != null:
				_camera_feed_rect.material = null
				_camera_feed_rect.texture = null
			# Multi-stage retry after user grants permission
			var tree: SceneTree = get_tree() if is_inside_tree() else (Engine.get_main_loop() as SceneTree)
			if tree != null:
				var retry_timer1 = tree.create_timer(1.2)
				retry_timer1.timeout.connect(func():
					if _is_active:
						_update_camera_feed(true)
				)
				var retry_timer2 = tree.create_timer(3.0)
				retry_timer2.timeout.connect(func():
					if _is_active:
						var bridge = _get_pose_bridge()
						if bridge == null or not bridge.has_method("is_desktop_camera_active") or not bridge.is_desktop_camera_active():
							_update_camera_feed(true)
				)
			return

	if not CameraServer.is_monitoring_feeds():
		CameraServer.set_monitoring_feeds(true)

	var feeds = CameraServer.feeds()
	var desk_cams: Array = put_service.desktop_cameras if (put_service != null and "desktop_cameras" in put_service) else []
	if feeds.size() > 0:
		var selected_index = _current_camera_feed_index
		if selected_index < 0 or selected_index >= feeds.size():
			selected_index = _find_default_camera_index(feeds)
			_current_camera_feed_index = selected_index
		_activate_camera_feed_index(selected_index)
	elif desk_cams.size() > 0:
		var sel_idx = clamp(_current_camera_feed_index, 0, desk_cams.size() - 1)
		_current_camera_feed_index = sel_idx
		_activate_camera_feed_index(sel_idx)
	elif is_android and pose_bridge != null and "desktop_cameras" in pose_bridge and pose_bridge.desktop_cameras.size() > 0:
		var sel_idx = clamp(_current_camera_feed_index, 0, pose_bridge.desktop_cameras.size() - 1)
		_current_camera_feed_index = sel_idx
		_activate_camera_feed_index(sel_idx)
	else:
		if _camera_feed_rect != null:
			_camera_feed_rect.material = null
			_camera_feed_rect.texture = null
		_update_status_overlay("SEARCHING FOR CAMERAS...\n[ Click ⚙️ Setup for phone stream ]", true)
		if is_android and pose_bridge != null and pose_bridge.has_method("fetch_desktop_cameras"):
			pose_bridge.fetch_desktop_cameras()
		elif not is_android and put_service != null and put_service.has_method("fetch_cameras"):
			put_service.fetch_cameras()
		var tree: SceneTree = get_tree() if is_inside_tree() else (Engine.get_main_loop() as SceneTree)
		if tree != null:
			tree.create_timer(0.6).timeout.connect(func():
				if _is_active and not _use_phone_stream:
					if not CameraServer.is_monitoring_feeds():
						CameraServer.set_monitoring_feeds(true)
					var rescan_feeds = CameraServer.feeds()
					var rescan_desk = put_service.desktop_cameras if (put_service != null and "desktop_cameras" in put_service) else []
					if rescan_feeds.size() > 0:
						var sel_idx = _find_default_camera_index(rescan_feeds) if _current_camera_feed_index < 0 or _current_camera_feed_index >= rescan_feeds.size() else _current_camera_feed_index
						_current_camera_feed_index = sel_idx
						_activate_camera_feed_index(sel_idx)
					elif rescan_desk.size() > 0:
						var sel_idx = clamp(_current_camera_feed_index, 0, rescan_desk.size() - 1)
						_current_camera_feed_index = sel_idx
						_activate_camera_feed_index(sel_idx)
					elif is_android and pose_bridge != null and "desktop_cameras" in pose_bridge and pose_bridge.desktop_cameras.size() > 0:
						var sel_idx = clamp(_current_camera_feed_index, 0, pose_bridge.desktop_cameras.size() - 1)
						_current_camera_feed_index = sel_idx
						_activate_camera_feed_index(sel_idx)
					elif _phone_cam_url.is_empty():
						_update_status_overlay("NO LOCAL CAMERA DETECTED\n[ Click ⚙️ Setup for Phone Stream ]", true)
			)


func _activate_camera_feed_index(index: int) -> void:
	if not CameraServer.is_monitoring_feeds():
		CameraServer.set_monitoring_feeds(true)
	var feeds = CameraServer.feeds()
	var is_android: bool = _is_android_platform()
	if index < 0 or index >= feeds.size():
		var put_service = _get_putting_service()
		var pose_bridge = _get_pose_bridge()
		if is_android and pose_bridge != null and "desktop_cameras" in pose_bridge and index >= 0 and index < pose_bridge.desktop_cameras.size():
			var target_idx = clamp(index, 0, pose_bridge.desktop_cameras.size() - 1)
			_current_camera_feed_index = target_idx
			if _camera_feed_rect != null:
				_camera_feed_rect.material = null
			if pose_bridge.has_method("select_desktop_camera"):
				pose_bridge.select_desktop_camera(target_idx)
			_update_status_overlay("", false)
			return
		elif not is_android and put_service != null:
			var target_idx = max(index, 0)
			if "desktop_cameras" in put_service and put_service.desktop_cameras.size() > 0:
				target_idx = clamp(index, 0, put_service.desktop_cameras.size() - 1)
			_current_camera_feed_index = target_idx
			if _camera_feed_rect != null:
				_camera_feed_rect.material = null
			if put_service.has_method("select_camera"):
				put_service.select_camera(target_idx)
			_start_local_mjpeg_stream()
			_update_status_overlay("", false)
			return
		if _camera_feed_rect != null:
			_camera_feed_rect.material = null
			_camera_feed_rect.texture = null
		_update_status_overlay("NO LOCAL CAMERA DETECTED\n[ Click ⚙️ Setup for Phone Stream ]", true)
		return

	var feed = feeds[index]
	if feed != null:
		feed.feed_is_active = true
		var data_type = feed.get_datatype()
		if data_type == CameraFeed.FEED_YCBCR or data_type == CameraFeed.FEED_YCBCR_SEP:
			var y_tex = CameraTexture.new()
			y_tex.camera_feed_id = feed.get_id()
			y_tex.which_feed = CameraServer.FEED_Y_IMAGE
			y_tex.camera_is_active = true

			var cbcr_tex = CameraTexture.new()
			cbcr_tex.camera_feed_id = feed.get_id()
			cbcr_tex.which_feed = CameraServer.FEED_CBCR_IMAGE
			cbcr_tex.camera_is_active = true

			var shader = Shader.new()
			shader.code = """
shader_type canvas_item;

uniform sampler2D y_tex : hint_default_black;
uniform sampler2D cbcr_tex : hint_default_black;
uniform mat3 feed_transform;
uniform float manual_rotation_rad : default_value(0.0);

void fragment() {
	vec2 center = vec2(0.5);
	vec2 uv_rot = UV - center;
	float c = cos(manual_rotation_rad);
	float s = sin(manual_rotation_rad);
	uv_rot = vec2(c * uv_rot.x - s * uv_rot.y, s * uv_rot.x + c * uv_rot.y) + center;

	vec2 uv = (feed_transform * vec3(uv_rot, 1.0)).xy;
	float y = texture(y_tex, uv).r;
	vec2 cbcr = texture(cbcr_tex, uv).rg;

	float cb = cbcr.r - 0.5;
	float cr = cbcr.g - 0.5;

	float r = y + 1.402 * cr;
	float g = y - 0.344136 * cb - 0.714136 * cr;
	float b = y + 1.772 * cb;

	COLOR = vec4(clamp(vec3(r, g, b), 0.0, 1.0), 1.0);
}
"""
			var mat = ShaderMaterial.new()
			mat.shader = shader
			mat.set_shader_parameter("y_tex", y_tex)
			mat.set_shader_parameter("cbcr_tex", cbcr_tex)
			mat.set_shader_parameter("feed_transform", feed.get_transform())
			mat.set_shader_parameter("manual_rotation_rad", deg_to_rad(float(camera_rotation_deg)))

			if _camera_feed_rect != null:
				_camera_feed_rect.material = mat
				_camera_feed_rect.texture = y_tex
		else:
			if _camera_feed_rect != null:
				_camera_feed_rect.material = null
				var cam_tex = CameraTexture.new()
				cam_tex.camera_feed_id = feed.get_id()
				cam_tex.which_feed = CameraServer.FEED_RGBA_IMAGE
				cam_tex.camera_is_active = true
				_camera_feed_rect.texture = cam_tex
		_update_status_overlay("", false)


func _on_desktop_cameras_updated(cams: Array) -> void:
	if _use_phone_stream:
		_stop_local_camera_stream()
		return
	if _is_active and not _use_phone_stream and cams.size() > 0:
		var is_android: bool = _is_android_platform()
		if is_android:
			var bridge = _get_pose_bridge()
			if bridge != null and bridge.has_method("select_desktop_camera"):
				var sel_idx = clamp(_current_camera_feed_index, 0, cams.size() - 1)
				bridge.select_desktop_camera(sel_idx)
				_update_status_overlay("", false)
		else:
			var put_service = _get_putting_service()
			if put_service != null and put_service.has_method("select_camera"):
				var sel_idx = clamp(_current_camera_feed_index, 0, cams.size() - 1)
				put_service.select_camera(sel_idx)
				_start_local_mjpeg_stream()
				_update_status_overlay("", false)


func _on_desktop_frame_received(_img: Image, tex: Texture2D, _landmarks: Dictionary) -> void:
	if not _is_active or _use_phone_stream or _img == null:
		return

	# Apply rotation to the frame
	var rotated_img: Image = _img.duplicate()
	apply_image_rotation(rotated_img)
	_last_feed_image = rotated_img

	if _camera_feed_rect != null:
		_camera_feed_rect.texture = ImageTexture.create_from_image(rotated_img)
	_update_status_overlay("", false)

	if _state_machine != null:
		var bridge = _get_pose_bridge()
		var ts_usec: int = bridge.last_capture_timestamp_usec if (bridge != null and "last_capture_timestamp_usec" in bridge and bridge.last_capture_timestamp_usec > 0) else Time.get_ticks_usec()
		_state_machine.process_frame(rotated_img, ts_usec)


func _on_flip_camera_pressed() -> void:
	if _use_phone_stream:
		_stop_phone_camera_stream()
		_use_phone_stream = false

	var put_service = _get_putting_service()
	var pose_bridge = _get_pose_bridge()
	var is_android: bool = _is_android_platform()
	if not CameraServer.is_monitoring_feeds():
		CameraServer.set_monitoring_feeds(true)
	var feeds = CameraServer.feeds()
	var desk_cams: Array = []
	if is_android:
		desk_cams = pose_bridge.desktop_cameras if (pose_bridge != null and "desktop_cameras" in pose_bridge) else []
	elif put_service != null and "desktop_cameras" in put_service:
		desk_cams = put_service.desktop_cameras
	var total_count = max(feeds.size(), desk_cams.size())
	if is_android and total_count < 2:
		total_count = 2

	if total_count > 1:
		_current_camera_feed_index = (_current_camera_feed_index + 1) % total_count
		_update_camera_feed(true)
	elif total_count == 1:
		_current_camera_feed_index = 0
		_update_camera_feed(true)
	else:
		_open_camera_setup_dialog()


func _apply_feed_texture(img: Image) -> void:
	if _camera_feed_rect == null or img == null:
		return
	var cur_tex = _camera_feed_rect.texture
	if cur_tex is ImageTexture:
		var img_tex: ImageTexture = cur_tex as ImageTexture
		if img_tex.get_size() == Vector2(img.get_width(), img.get_height()) and img_tex.get_format() == img.get_format():
			img_tex.update(img)
			return
	_camera_feed_rect.texture = ImageTexture.create_from_image(img)


func _start_phone_camera_stream(url_str: String) -> void:
	_stop_local_camera_stream()
	_stop_phone_camera_stream()
	_phone_cam_url = _normalize_phone_url(url_str)
	if _phone_cam_url.is_empty():
		_update_status_overlay("INVALID PHONE STREAM URL\n[ Enter IP e.g. 192.168.1.100:8080 ]", true)
		return

	_stream_established = false
	_mjpeg_fallback_triggered = false
	_mjpeg_connect_start_msec = Time.get_ticks_msec()
	_phone_stream_failed_count = 0
	_alt_endpoint_idx = 0
	_update_status_overlay("CONNECTING TO PHONE STREAM...\n" + url_str.strip_edges(), true)

	if _mjpeg_reader == null:
		_mjpeg_reader = MJPEGStreamReaderClass.new()
		_mjpeg_reader.name = "MJPEGStreamReader"
		add_child(_mjpeg_reader)
		_mjpeg_reader.frame_received.connect(_on_mjpeg_frame_received)
		_mjpeg_reader.connection_status_changed.connect(_on_mjpeg_connection_changed)

	# Pass the raw/stream URL so MJPEGStreamReader uses /video or /mjpegfeed instead of /shot.jpg
	_mjpeg_reader.start_stream(url_str.strip_edges())


func _on_mjpeg_frame_received(img: Image, timestamp_usec: int) -> void:
	if not _is_active or img == null:
		return

	_phone_stream_failed_count = 0
	_stream_established = true

	apply_image_rotation(img)
	_last_feed_image = img

	_apply_feed_texture(img)
	_update_status_overlay("", false)

	if _state_machine != null:
		_state_machine.process_frame(img, timestamp_usec)


func _on_mjpeg_connection_changed(connected: bool, message: String) -> void:
	if connected:
		_stream_established = true
		_is_requesting_frame = false
		if _http_req != null and _http_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
			_http_req.cancel_request()
		_update_status_overlay("", false)
	else:
		var is_failure_msg: bool = (
			message.begins_with("Connection dropped")
			or message.begins_with("Connection error")
			or message.begins_with("Request failed")
			or message.begins_with("Invalid host")
		)
		var timed_out: bool = _mjpeg_connect_start_msec > 0 and (Time.get_ticks_msec() - _mjpeg_connect_start_msec) > 2500
		if not _stream_established and _is_active and _use_phone_stream and not _mjpeg_fallback_triggered and (is_failure_msg or timed_out):
			# Fallback to polling /shot.jpg only after MJPEG connection fails, and stop MJPEG reader
			_mjpeg_fallback_triggered = true
			if _mjpeg_reader != null and _mjpeg_reader.has_method("stop_stream"):
				_mjpeg_reader.stop_stream()
			if _http_req == null:
				_http_req = HTTPRequest.new()
				_http_req.name = "PhoneCameraHTTPRequest"
				_http_req.timeout = 3.0
				_http_req.request_completed.connect(_on_phone_cam_frame_received)
				add_child(_http_req)
			if not _is_requesting_frame:
				_request_next_phone_frame()


func _request_next_phone_frame() -> void:
	if not _is_active or _phone_cam_url.is_empty() or _http_req == null or _is_requesting_frame:
		return

	_is_requesting_frame = true
	var headers = PackedStringArray([
		"User-Agent: HeckleGolfSim/1.0",
		"Accept: image/jpeg, image/*, */*",
		"Connection: keep-alive"
	])
	var err = _http_req.request(_phone_cam_url, headers)
	if err != OK:
		_is_requesting_frame = false
		_handle_phone_stream_error(-1, 0, "HTTP Request dispatch error: %d" % err)


func _on_phone_cam_frame_received(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_is_requesting_frame = false

	var success = (result == HTTPRequest.RESULT_SUCCESS and response_code == 200 and body.size() > 0)
	if success:
		var img = Image.new()
		var err = img.load_jpg_from_buffer(body)
		if err != OK:
			err = img.load_png_from_buffer(body)
		if err == OK:
			_phone_stream_failed_count = 0
			_stream_established = true

			# Rotate frame according to user setting
			apply_image_rotation(img)
			_last_feed_image = img

			_apply_feed_texture(img)
			_update_status_overlay("", false)

			if _state_machine != null:
				_state_machine.process_frame(img, Time.get_ticks_usec())
		else:
			_try_fallback_endpoint_or_error(result, response_code, "Invalid image encoding received")
	else:
		_try_fallback_endpoint_or_error(result, response_code, "")

	if _is_active and not _phone_cam_url.is_empty():
		var delay = 0.005 if _phone_stream_failed_count == 0 else clamp(0.4 * _phone_stream_failed_count, 0.4, 2.0)
		get_tree().create_timer(delay).timeout.connect(_request_next_phone_frame)


func _try_fallback_endpoint_or_error(result: int, response_code: int, custom_msg: String) -> void:
	if _stream_established:
		_handle_phone_stream_error(result, response_code, custom_msg)
		return

	var alt_paths = ["/shot.jpg", "/cam/1/frame.jpg", "/oneshot.jpg", "/photo.jpg", "/jpeg"]
	if _alt_endpoint_idx < alt_paths.size() - 1:
		_alt_endpoint_idx += 1
		var current_path = alt_paths[_alt_endpoint_idx]
		var base = _phone_cam_url.get_base_dir()
		if not base.begins_with("http://") and not base.begins_with("https://"):
			base = "http://" + base.trim_prefix("http:/").trim_prefix("http:")
		_phone_cam_url = base + current_path
		return

	_handle_phone_stream_error(result, response_code, custom_msg)


func _handle_phone_stream_error(result: int, response_code: int, custom_msg: String) -> void:
	_phone_stream_failed_count += 1
	var err_detail := ""
	if not custom_msg.is_empty():
		err_detail = custom_msg
	elif result == HTTPRequest.RESULT_CANT_CONNECT:
		err_detail = "Cannot connect to " + _phone_cam_url + "\nCheck phone IP & WiFi"
	elif result == HTTPRequest.RESULT_TIMEOUT:
		err_detail = "Connection timed out"
	elif response_code == 404:
		err_detail = "404 Not Found. Check stream endpoint."
	else:
		err_detail = "Stream error (Result: %d, HTTP %d)" % [result, response_code]

	var max_allowed = 10 if _stream_established else 2
	if _phone_stream_failed_count >= max_allowed:
		if _camera_feed_rect != null:
			_camera_feed_rect.texture = null
		_update_status_overlay("📡 PHONE STREAM DISCONNECTED\n" + err_detail + "\n[ Click ⚙️ Setup to reconfigure ]", true)


func _normalize_phone_url(raw_url: String) -> String:
	var trimmed = raw_url.strip_edges()
	if trimmed.is_empty():
		return ""
	var scheme = "http://"
	if trimmed.begins_with("https://") or trimmed.begins_with("https:/"):
		scheme = "https://"
	var cleaned = trimmed
	for p in ["https://", "https:/", "https:", "http://", "http:/", "http:"]:
		if cleaned.begins_with(p):
			cleaned = cleaned.substr(p.length())
			break
	while cleaned.begins_with("/"):
		cleaned = cleaned.substr(1)
	if cleaned.is_empty():
		return ""
	if cleaned.ends_with("/video") or cleaned.ends_with("/mjpeg") or cleaned.ends_with("/mjpegfeed"):
		cleaned = (cleaned.get_base_dir() + "/cam/1/frame.jpg") if cleaned.contains(":4747") else (cleaned.get_base_dir() + "/shot.jpg")
	var final_url = scheme + cleaned
	var has_ext = final_url.ends_with(".jpg") or final_url.ends_with(".jpeg") or final_url.ends_with(".png")
	var has_path = final_url.contains("/shot.jpg") or final_url.contains("/oneshot.jpg") or final_url.contains("/cam/1/")
	if not has_ext and not has_path:
		if not final_url.ends_with("/"):
			final_url += "/"
		final_url += ("cam/1/frame.jpg" if final_url.contains(":4747") else "shot.jpg")
	return final_url


func _update_status_overlay(msg: String, is_vis: bool) -> void:
	if _overlay_status_vbox != null:
		_overlay_status_vbox.visible = is_vis
	if _feed_status_label != null and not msg.is_empty():
		_feed_status_label.text = msg


func _apply_btn_style(btn: Button, bg_color: Color) -> void:
	var style = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	btn.add_theme_stylebox_override("normal", style)
	var hover = style.duplicate()
	hover.bg_color = bg_color.lightened(0.15)
	btn.add_theme_stylebox_override("hover", hover)
	var pressed = style.duplicate()
	pressed.bg_color = bg_color.darkened(0.15)
	btn.add_theme_stylebox_override("pressed", pressed)
	var focus = hover.duplicate()
	focus.border_color = Color(0.35, 0.82, 1.0, 0.9)
	focus.border_width_left = 2
	focus.border_width_right = 2
	focus.border_width_top = 2
	focus.border_width_bottom = 2
	btn.add_theme_stylebox_override("focus", focus)


func _find_active_camera_setup_dialog() -> Control:
	var tree = get_tree() if is_inside_tree() else null
	if tree != null:
		for node in tree.get_nodes_in_group("camera_setup_dialog"):
			if is_instance_valid(node) and not node.is_queued_for_deletion():
				return node as Control
	var parent_canvas: Node = tree.root if tree != null else (get_parent() if get_parent() != null else self)
	if parent_canvas != null:
		for child in parent_canvas.get_children():
			if is_instance_valid(child) and not child.is_queued_for_deletion():
				if child.name == "CameraSetupDialog" or child.name.begins_with("CameraSetupDialog") or child.is_in_group("camera_setup_dialog"):
					return child as Control
		var found = parent_canvas.find_child("CameraSetupDialog*", true, false)
		if found != null and is_instance_valid(found) and not found.is_queued_for_deletion():
			return found as Control
	return null


func _close_camera_setup_dialog(dialog: Control = null) -> void:
	if dialog != null and is_instance_valid(dialog) and not dialog.is_queued_for_deletion():
		if dialog.get_parent() != null:
			dialog.get_parent().remove_child(dialog)
		dialog.queue_free()
	var tree = get_tree() if is_inside_tree() else null
	if tree != null:
		for node in tree.get_nodes_in_group("camera_setup_dialog"):
			if is_instance_valid(node) and not node.is_queued_for_deletion():
				if node.get_parent() != null:
					node.get_parent().remove_child(node)
				node.queue_free()
	var parent_canvas: Node = tree.root if tree != null else (get_parent() if get_parent() != null else self)
	if parent_canvas != null:
		for child in parent_canvas.get_children():
			if is_instance_valid(child) and not child.is_queued_for_deletion():
				if child.name == "CameraSetupDialog" or child.name.begins_with("CameraSetupDialog") or child.is_in_group("camera_setup_dialog"):
					parent_canvas.remove_child(child)
					child.queue_free()


func _toggle_camera_setup_dialog() -> void:
	var existing = _find_active_camera_setup_dialog()
	if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		_close_camera_setup_dialog(existing)
		return
	_open_camera_setup_dialog()


func _open_camera_setup_dialog() -> void:
	var tree = get_tree() if is_inside_tree() else null
	var parent_canvas: Node = tree.root if tree != null else (get_parent() if get_parent() != null else self)
	var existing = _find_active_camera_setup_dialog()
	if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		existing.visible = true
		if existing.has_method("move_to_front"):
			existing.move_to_front()
		return

	# Ensure any orphaned or queued dialogs are cleaned up
	_close_camera_setup_dialog()

	var is_mob: bool = MobilePerformance.is_mobile()
	var vp_size = parent_canvas.get_viewport().get_visible_rect().size if parent_canvas.get_viewport() != null else Vector2(1728, 972)
	var target_w = minf(540.0, vp_size.x * 0.95)
	var target_h = minf(680.0, vp_size.y * 0.88)

	var popup = PanelContainer.new()
	popup.name = "CameraSetupDialog"
	popup.add_to_group("camera_setup_dialog")
	popup.tree_exited.connect(func():
		if _use_phone_stream:
			_stop_local_camera_stream()
	)
	popup.z_index = 200
	popup.custom_minimum_size = Vector2(target_w, target_h)
	popup.size = Vector2(target_w, target_h)
	popup.anchor_left = 0.5
	popup.anchor_top = 0.5
	popup.anchor_right = 0.5
	popup.anchor_bottom = 0.5
	popup.offset_left = -target_w * 0.5
	popup.offset_top = -target_h * 0.5
	popup.offset_right = target_w * 0.5
	popup.offset_bottom = target_h * 0.5

	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.12, 0.16, 0.98)
	style.corner_radius_top_left = 14
	style.corner_radius_top_right = 14
	style.corner_radius_bottom_left = 14
	style.corner_radius_bottom_right = 14
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(0.3, 0.6, 0.8, 0.9)
	style.content_margin_left = 20
	style.content_margin_top = 20
	style.content_margin_right = 20
	style.content_margin_bottom = 20
	popup.add_theme_stylebox_override("panel", style)

	var outer_vbox = VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 10)
	outer_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var header_hbox = HBoxContainer.new()
	header_hbox.name = "HeaderHBox"
	header_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var header_spacer_left = Control.new()
	header_spacer_left.custom_minimum_size = Vector2(36, 0)
	header_hbox.add_child(header_spacer_left)

	var title = Label.new()
	title.text = "🎯 Putting Camera Setup"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color.WHITE)
	header_hbox.add_child(title)

	var header_close_btn = Button.new()
	header_close_btn.name = "HeaderCloseButton"
	header_close_btn.text = "✕"
	header_close_btn.tooltip_text = "Close Setup"
	header_close_btn.custom_minimum_size = Vector2(36, 36)
	_apply_btn_style(header_close_btn, Color(0.4, 0.4, 0.4, 0.8))
	header_close_btn.pressed.connect(func(): _close_camera_setup_dialog(popup))
	header_hbox.add_child(header_close_btn)

	outer_vbox.add_child(header_hbox)

	var scroll = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ThemeManager.apply_scroll_container_style(scroll)
	outer_vbox.add_child(scroll)

	var scroll_margin = MarginContainer.new()
	scroll_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scroll_pad_right = 64 if is_mob else 36
	scroll_margin.add_theme_constant_override("margin_right", scroll_pad_right)
	scroll_margin.add_theme_constant_override("margin_left", 6)
	scroll_margin.add_theme_constant_override("margin_top", 4)
	scroll_margin.add_theme_constant_override("margin_bottom", 6)
	scroll.add_child(scroll_margin)

	var vbox = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	scroll_margin.add_child(vbox)

	var is_android: bool = _is_android_platform()
	if not CameraServer.is_monitoring_feeds():
		CameraServer.set_monitoring_feeds(true)
	var feeds = CameraServer.feeds()
	var put_service = _get_putting_service()
	if not is_android and put_service != null and put_service.has_method("fetch_cameras"):
		put_service.fetch_cameras()
	var pose_bridge = _get_pose_bridge()
	if is_android and pose_bridge != null and pose_bridge.has_method("fetch_desktop_cameras"):
		pose_bridge.fetch_desktop_cameras()
	var desk_cams: Array = []
	if is_android:
		desk_cams = pose_bridge.desktop_cameras if (pose_bridge != null and "desktop_cameras" in pose_bridge) else []
	elif put_service != null and "desktop_cameras" in put_service:
		desk_cams = put_service.desktop_cameras
	var total_count = max(feeds.size(), desk_cams.size())
	if is_android and total_count < 2 and desk_cams.is_empty() and feeds.is_empty():
		total_count = 2

	# Section 1: Local / Desktop Webcams
	var webcams_lbl = Label.new()
	webcams_lbl.text = "1. Local Webcams (%d detected):" % total_count
	webcams_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	vbox.add_child(webcams_lbl)

	var cam_option = OptionButton.new()
	cam_option.custom_minimum_size = Vector2(0, 46 if is_mob else 36)
	cam_option.add_theme_font_size_override("font_size", 15 if is_mob else 13)

	if feeds.size() > 0:
		cam_option.disabled = false
		for i in range(feeds.size()):
			var feed = feeds[i]
			var feed_name = "Camera %d" % i
			if feed != null:
				var pos_name = ""
				match feed.get_position():
					CameraFeed.FEED_BACK: pos_name = " (Back)"
					CameraFeed.FEED_FRONT: pos_name = " (Front)"
					_: pos_name = ""
				if not feed.get_name().is_empty():
					feed_name = feed.get_name() + pos_name
				else:
					feed_name = "Camera %d%s" % [i, pos_name]
			cam_option.add_item(feed_name, i)
		cam_option.select(clamp(_current_camera_feed_index, 0, feeds.size() - 1))
	elif desk_cams.size() > 0:
		cam_option.disabled = false
		for i in range(desk_cams.size()):
			var c_name: String = desk_cams[i].get("name", "System Camera %d" % i)
			cam_option.add_item(c_name, i)
		cam_option.select(clamp(_current_camera_feed_index, 0, desk_cams.size() - 1))
	elif is_android:
		cam_option.disabled = false
		cam_option.add_item("Camera 0 (Back Camera)", 0)
		cam_option.add_item("Camera 1 (Front Camera)", 1)
		for i in range(2, total_count):
			cam_option.add_item("Camera %d (Device)" % i, i)
		cam_option.select(clamp(_current_camera_feed_index, 0, cam_option.item_count - 1))
	else:
		cam_option.add_item("No local webcams detected", 0)
		cam_option.disabled = true
	vbox.add_child(cam_option)

	# Connect item_selected so tapping in dropdown switches camera immediately!
	cam_option.item_selected.connect(func(idx: int):
		_stop_phone_camera_stream()
		_use_phone_stream = false
		_current_camera_feed_index = idx
		_update_camera_feed(true)
	)

	var switch_cam_btn = Button.new()
	switch_cam_btn.text = "Connect Selected Local Camera"
	switch_cam_btn.custom_minimum_size = Vector2(0, 46 if is_mob else 36)
	switch_cam_btn.add_theme_font_size_override("font_size", 15 if is_mob else 13)
	_apply_btn_style(switch_cam_btn, Color(0.2, 0.45, 0.65, 0.9))
	switch_cam_btn.pressed.connect(func():
		_stop_phone_camera_stream()
		_use_phone_stream = false
		var sel_idx = cam_option.get_selected_id() if is_instance_valid(cam_option) else _current_camera_feed_index
		if sel_idx < 0:
			sel_idx = 0
		_current_camera_feed_index = sel_idx
		_update_camera_feed(true)
		popup.queue_free()
	)
	vbox.add_child(switch_cam_btn)

	# Section 2: Phone Wi-Fi Stream
	var sep = HSeparator.new()
	vbox.add_child(sep)

	var phone_lbl = Label.new()
	phone_lbl.text = "2. Phone Wi-Fi Camera Stream (IP Webcam / DroidCam):"
	phone_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	vbox.add_child(phone_lbl)

	var ip_input = LineEdit.new()
	ip_input.name = "PuttingCameraIpInput"
	ip_input.placeholder_text = "e.g. 192.168.1.100:8080"
	ip_input.text = _phone_cam_url
	ip_input.custom_minimum_size = Vector2(0, 48)
	ip_input.add_theme_font_size_override("font_size", 16)
	ThemeManager.apply_input_style(ip_input)
	ip_input.gui_input.connect(func(ev: InputEvent):
		if has_node("/root/VirtualKeyboardManager"):
			var vkm = get_node("/root/VirtualKeyboardManager")
			if vkm.is_controller_mode_active():
				if (ev is InputEventJoypadButton and ev.pressed and ev.button_index == JOY_BUTTON_A) or ev.is_action_pressed("ui_accept"):
					vkm.open_for(ip_input, true)
					get_viewport().set_input_as_handled()
	)
	var connect_phone_btn = Button.new()

	ip_input.text_submitted.connect(func(_t):
		if is_instance_valid(connect_phone_btn):
			connect_phone_btn.grab_focus()
	)
	vbox.add_child(ip_input)

	connect_phone_btn.text = "Connect Phone Wi-Fi Camera"
	connect_phone_btn.custom_minimum_size = Vector2(0, 46 if is_mob else 36)
	connect_phone_btn.add_theme_font_size_override("font_size", 15 if is_mob else 13)
	_apply_btn_style(connect_phone_btn, Color(0.18, 0.50, 0.32, 0.9))
	connect_phone_btn.pressed.connect(func():
		var url = ip_input.text.strip_edges()
		if not url.is_empty():
			popup.queue_free()
			_stop_local_camera_stream()
			_use_phone_stream = true
			_start_phone_camera_stream(url)
	)
	vbox.add_child(connect_phone_btn)

	# Section 3: Rotation
	var sep2 = HSeparator.new()
	vbox.add_child(sep2)

	var rot_lbl = Label.new()
	rot_lbl.text = "3. Camera Orientation Rotation:"
	rot_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	vbox.add_child(rot_lbl)

	var rot_hbox = HBoxContainer.new()
	rot_hbox.add_theme_constant_override("separation", 8)
	for deg in [0, 90, 180, 270]:
		var r_btn = Button.new()
		r_btn.text = "%d°" % deg
		r_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 34)
		r_btn.add_theme_font_size_override("font_size", 15 if is_mob else 13)
		_apply_btn_style(r_btn, Color(0.22, 0.38, 0.52) if camera_rotation_deg == deg else Color(0.18, 0.22, 0.28))
		r_btn.pressed.connect(func(d=deg):
			camera_rotation_deg = d
			_update_rotate_button_text()
			if _state_machine != null:
				_state_machine.reset()
			popup.queue_free()
		)
		rot_hbox.add_child(r_btn)
	vbox.add_child(rot_hbox)

	# Section 4: Ball & Background Color
	var sep3 = HSeparator.new()
	vbox.add_child(sep3)

	var color_lbl = Label.new()
	color_lbl.text = "4. Ball & Background Color Detection:"
	color_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	vbox.add_child(color_lbl)

	var color_info = Label.new()
	if _color_profile != null and _color_profile.ball_configured:
		color_info.text = "Ball: H=%.0f° S=%.0f%% V=%.0f%%" % [
			_color_profile.ball_hsv.x,
			_color_profile.ball_hsv.y * 100.0,
			_color_profile.ball_hsv.z * 100.0
		]
	else:
		color_info.text = "Ball: Auto-detect (white ball default)"
	color_info.add_theme_font_size_override("font_size", 13 if is_mob else 12)
	color_info.add_theme_color_override("font_color", Color(0.75, 0.85, 0.95))
	vbox.add_child(color_info)

	var pick_ball_btn = Button.new()
	pick_ball_btn.text = "🏐 Click to Pick Ball Color from Feed"
	pick_ball_btn.custom_minimum_size = Vector2(0, 46 if is_mob else 36)
	pick_ball_btn.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	_apply_btn_style(pick_ball_btn, Color(0.45, 0.28, 0.55, 0.9))
	pick_ball_btn.pressed.connect(func():
		_picker_mode = PickerMode.PICK_BALL
		if _overlay != null:
			_overlay.picker_active = true
		_show_picker_instructions("👉 CLICK ON THE BALL in the video feed below")
		popup.queue_free()
	)
	vbox.add_child(pick_ball_btn)

	var pick_bg_btn = Button.new()
	pick_bg_btn.text = "🟩 Click to Pick Mat/Background Color"
	pick_bg_btn.custom_minimum_size = Vector2(0, 46 if is_mob else 36)
	pick_bg_btn.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	_apply_btn_style(pick_bg_btn, Color(0.20, 0.45, 0.30, 0.9))
	pick_bg_btn.pressed.connect(func():
		_picker_mode = PickerMode.PICK_BACKGROUND
		if _overlay != null:
			_overlay.picker_active = true
		_show_picker_instructions("👉 CLICK ON THE MAT/BACKGROUND in the video feed below")
		popup.queue_free()
	)
	vbox.add_child(pick_bg_btn)

	var reset_color_btn = Button.new()
	reset_color_btn.text = "🔄 Reset to Auto-Detect Colors"
	reset_color_btn.custom_minimum_size = Vector2(0, 44 if is_mob else 32)
	reset_color_btn.add_theme_font_size_override("font_size", 14 if is_mob else 12)
	_apply_btn_style(reset_color_btn, Color(0.30, 0.35, 0.40, 0.8))
	reset_color_btn.pressed.connect(func():
		if _color_profile != null:
			_color_profile.ball_configured = false
			_color_profile.bg_configured = false
			_color_profile.save_to_settings()
		_update_color_profile()
		popup.queue_free()
	)
	vbox.add_child(reset_color_btn)

	# Tolerance Slider
	var tol_card = VBoxContainer.new()
	tol_card.add_theme_constant_override("separation", 4)

	var tol_header = HBoxContainer.new()
	var tol_label = Label.new()
	tol_label.text = "Color Tolerance:"
	tol_label.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	tol_label.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0))
	tol_header.add_child(tol_label)

	var tol_spacer = Control.new()
	tol_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tol_header.add_child(tol_spacer)

	var tol_val_lbl = Label.new()
	tol_val_lbl.text = "%.0f°" % (_color_profile.ball_hue_tolerance if _color_profile != null else 30.0)
	tol_val_lbl.add_theme_font_size_override("font_size", 15 if is_mob else 13)
	tol_val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	tol_header.add_child(tol_val_lbl)
	tol_card.add_child(tol_header)

	var tol_slider = HSlider.new()
	tol_slider.min_value = 10.0
	tol_slider.max_value = 90.0
	tol_slider.step = 5.0
	tol_slider.value = _color_profile.ball_hue_tolerance if _color_profile != null else 30.0
	tol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tol_slider.custom_minimum_size = Vector2(0, 48 if is_mob else 38)
	ThemeManager.apply_slider_style(tol_slider, 48 if is_mob else 38)
	tol_slider.value_changed.connect(func(v: float):
		tol_val_lbl.text = "%.0f°" % v
		if _color_profile != null:
			_color_profile.ball_hue_tolerance = v
			_color_profile.save_to_settings()
			_update_color_profile()
	)
	tol_card.add_child(tol_slider)
	vbox.add_child(tol_card)

	# Section 5: Speed Validation & Mishit Filtering
	var sep4 = HSeparator.new()
	vbox.add_child(sep4)

	var speed_filter_lbl = Label.new()
	speed_filter_lbl.text = "5. Speed Validation & Mishit Filtering:"
	speed_filter_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	vbox.add_child(speed_filter_lbl)

	var mishit_check = CheckButton.new()
	mishit_check.text = "Auto-Reject Mishits & Tracking Glitches"
	mishit_check.button_pressed = putting_mishit_filter_enabled
	mishit_check.custom_minimum_size = Vector2(0, 44 if is_mob else 36)
	mishit_check.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	mishit_check.toggled.connect(func(val: bool):
		putting_mishit_filter_enabled = val
	)
	vbox.add_child(mishit_check)

	# Min Speed Slider (Mishits)
	var min_spd_card = VBoxContainer.new()
	min_spd_card.add_theme_constant_override("separation", 4)

	var min_spd_hdr = HBoxContainer.new()
	var min_spd_lbl = Label.new()
	min_spd_lbl.text = "Min Speed (Mishit Cutoff):"
	min_spd_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	min_spd_lbl.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0))
	min_spd_hdr.add_child(min_spd_lbl)

	var min_spd_spacer = Control.new()
	min_spd_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	min_spd_hdr.add_child(min_spd_spacer)

	var min_spd_val_lbl = Label.new()
	min_spd_val_lbl.text = "%.1f mph" % putting_min_speed_mph
	min_spd_val_lbl.add_theme_font_size_override("font_size", 15 if is_mob else 13)
	min_spd_val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	min_spd_hdr.add_child(min_spd_val_lbl)
	min_spd_card.add_child(min_spd_hdr)

	var min_spd_slider = HSlider.new()
	min_spd_slider.min_value = 0.5
	min_spd_slider.max_value = 4.0
	min_spd_slider.step = 0.1
	min_spd_slider.value = putting_min_speed_mph
	min_spd_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	min_spd_slider.custom_minimum_size = Vector2(0, 48 if is_mob else 38)
	ThemeManager.apply_slider_style(min_spd_slider, 48 if is_mob else 38)
	min_spd_slider.value_changed.connect(func(v: float):
		min_spd_val_lbl.text = "%.1f mph" % v
		putting_min_speed_mph = v
	)
	min_spd_card.add_child(min_spd_slider)

	var min_spd_hint = Label.new()
	min_spd_hint.text = "Accidental taps and practice waggles under this speed are ignored."
	min_spd_hint.add_theme_font_size_override("font_size", 12 if is_mob else 11)
	min_spd_hint.add_theme_color_override("font_color", Color(0.65, 0.7, 0.75))
	min_spd_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	min_spd_card.add_child(min_spd_hint)
	vbox.add_child(min_spd_card)

	# Max Speed Slider (Tracking Glitches)
	var max_spd_card = VBoxContainer.new()
	max_spd_card.add_theme_constant_override("separation", 4)

	var max_spd_hdr = HBoxContainer.new()
	var max_spd_lbl = Label.new()
	max_spd_lbl.text = "Max Speed (Glitch Cutoff):"
	max_spd_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	max_spd_lbl.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0))
	max_spd_hdr.add_child(max_spd_lbl)

	var max_spd_spacer = Control.new()
	max_spd_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	max_spd_hdr.add_child(max_spd_spacer)

	var max_spd_val_lbl = Label.new()
	max_spd_val_lbl.text = "%.1f mph" % putting_max_speed_mph
	max_spd_val_lbl.add_theme_font_size_override("font_size", 15 if is_mob else 13)
	max_spd_val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	max_spd_hdr.add_child(max_spd_val_lbl)
	max_spd_card.add_child(max_spd_hdr)

	var max_spd_slider = HSlider.new()
	max_spd_slider.min_value = 10.0
	max_spd_slider.max_value = 30.0
	max_spd_slider.step = 0.5
	max_spd_slider.value = putting_max_speed_mph
	max_spd_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	max_spd_slider.custom_minimum_size = Vector2(0, 48 if is_mob else 38)
	ThemeManager.apply_slider_style(max_spd_slider, 48 if is_mob else 38)
	max_spd_slider.value_changed.connect(func(v: float):
		max_spd_val_lbl.text = "%.1f mph" % v
		putting_max_speed_mph = v
	)
	max_spd_card.add_child(max_spd_slider)

	var max_spd_hint = Label.new()
	max_spd_hint.text = "Speeds exceeding this are ignored as tracking glitches/anomalies."
	max_spd_hint.add_theme_font_size_override("font_size", 12 if is_mob else 11)
	max_spd_hint.add_theme_color_override("font_color", Color(0.65, 0.7, 0.75))
	max_spd_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	max_spd_card.add_child(max_spd_hint)
	vbox.add_child(max_spd_card)

	# Speed Calibration Multiplier Slider
	var cal_card = VBoxContainer.new()
	cal_card.add_theme_constant_override("separation", 4)

	var cal_hdr = HBoxContainer.new()
	var cal_lbl = Label.new()
	cal_lbl.text = "Speed Calibration:"
	cal_lbl.add_theme_font_size_override("font_size", 14 if is_mob else 13)
	cal_lbl.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0))
	cal_hdr.add_child(cal_lbl)

	var cal_spacer = Control.new()
	cal_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cal_hdr.add_child(cal_spacer)

	var cal_val_lbl = Label.new()
	cal_val_lbl.text = "%.2fx" % putting_speed_calibration
	cal_val_lbl.add_theme_font_size_override("font_size", 15 if is_mob else 13)
	cal_val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	cal_hdr.add_child(cal_val_lbl)
	cal_card.add_child(cal_hdr)

	var cal_slider = HSlider.new()
	cal_slider.min_value = 0.4
	cal_slider.max_value = 2.0
	cal_slider.step = 0.05
	cal_slider.value = putting_speed_calibration
	cal_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cal_slider.custom_minimum_size = Vector2(0, 48 if is_mob else 38)
	ThemeManager.apply_slider_style(cal_slider, 48 if is_mob else 38)
	cal_slider.value_changed.connect(func(v: float):
		cal_val_lbl.text = "%.2fx" % v
		putting_speed_calibration = v
	)
	cal_card.add_child(cal_slider)

	var cal_hint = Label.new()
	cal_hint.text = "Scale speed to match your camera height/distance (decrease if putts roll too far)."
	cal_hint.add_theme_font_size_override("font_size", 12 if is_mob else 11)
	cal_hint.add_theme_color_override("font_color", Color(0.65, 0.7, 0.75))
	cal_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cal_card.add_child(cal_hint)
	vbox.add_child(cal_card)

	var close_btn = Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 48 if is_mob else 38)
	close_btn.add_theme_font_size_override("font_size", 16 if is_mob else 14)
	_apply_btn_style(close_btn, Color(0.35, 0.35, 0.35, 0.8))
	close_btn.pressed.connect(func(): _close_camera_setup_dialog(popup))
	outer_vbox.add_child(close_btn)

	popup.add_child(outer_vbox)
	parent_canvas.add_child(popup)

	# Focus neighbors & controller auto-focus
	if popup.is_inside_tree():
		if is_instance_valid(switch_cam_btn) and is_instance_valid(ip_input):
			switch_cam_btn.focus_neighbor_bottom = ip_input.get_path()
			ip_input.focus_neighbor_top = switch_cam_btn.get_path()
		if is_instance_valid(ip_input) and is_instance_valid(connect_phone_btn):
			ip_input.focus_neighbor_bottom = connect_phone_btn.get_path()
			connect_phone_btn.focus_neighbor_top = ip_input.get_path()

	if is_inside_tree() and has_node("/root/VirtualKeyboardManager"):
		var vkm = get_node("/root/VirtualKeyboardManager")
		if vkm.is_controller_mode_active():
			feeds = CameraServer.feeds()
			if feeds.is_empty() and desk_cams.is_empty():
				ip_input.call_deferred("grab_focus")
			elif is_instance_valid(cam_option):
				cam_option.call_deferred("grab_focus")
