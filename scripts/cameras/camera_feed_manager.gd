extends Node

## Unified CameraFeedManager (Autoload)
## Owns camera hardware/network connections so docked cards and multi-monitor
## pop-out windows share a single ImageTexture without opening duplicate streams.
##
## Supported sources:
##  - DEVICE_CAMERA: Direct USB webcam / capture card (CameraServer + Desktop fallback)
##  - IP_MJPEG:      HTTP MJPEG stream (reuses MJPEGStreamReader)
##  - SQUARE_CAMERA_FEED: Bundled square_camera_feed local bridge (http://127.0.0.1:8765)
##  - SQUARE_NATIVE: Optional SquareCamCapture GDExtension if present

signal frame_updated(camera_id: String, texture: ImageTexture, image: Image)
signal connection_status_changed(camera_id: String, is_connected: bool, message: String)
signal impact_snapshot_received(camera_id: String, image: Image)
signal impact_clip_received(camera_id: String, impact_index: int)

enum SourceType {
	NONE = 0,
	DEVICE_CAMERA = 1,
	IP_MJPEG = 2,
	SQUARE_CAMERA_FEED = 3,
	SQUARE_NATIVE = 4,
}

const MJPEGStreamReaderClass = preload("res://UI/PuttingCamera/mjpeg_stream_reader.gd")
const ImpactFrameBufferClass = preload("res://scripts/cameras/impact_frame_buffer.gd")

const SETTINGS_PATH := "user://camera_sources.cfg"
const DEFAULT_SQUARE_CAMERA_FEED_URL := "http://127.0.0.1:8765"
const SQUARE_CAMERA_FEED_POLL_INTERVAL := 0.35
const SQUARE_CAMERA_FEED_EXE_REL := "res://addons/square_camera_feed/bin/windows/square_camera_feed.exe"

## Per-camera channel state keyed by camera_id ("ball", "swing", "putter").
var _channels: Dictionary = {}
var _square_camera_feed_pid: int = -1
var _square_cam_native: Object = null


func _ready() -> void:
	set_process(false)
	_load_settings()


func _exit_tree() -> void:
	stop_all_streams()
	stop_square_camera_feed_bridge()


func _ensure_channel(camera_id: String) -> Dictionary:
	if _channels.has(camera_id):
		return _channels[camera_id]
	var tex := ImageTexture.new()
	var buf := ImpactFrameBufferClass.new(120)
	var ch := {
		"id": camera_id,
		"source_type": SourceType.NONE,
		"device_index": 0,
		"ip_url": "",
		"square_url": DEFAULT_SQUARE_CAMERA_FEED_URL,
		"auto_launch_square": true,
		"texture": tex,
		"last_image": null,
		"buffer": buf,
		"active": false,
		"connected": false,
		"status": "Disconnected",
		"mjpeg_reader": null,
		"camera_feed": null,
		"http_req": null,
		"clip_req": null,
		"last_poll_msec": 0,
		"last_snapshot_hash": 0,
		"last_shot_id": -1,
		"last_clip_seq": 0,
		"last_impact_index": -1,
		"last_fps": 0.0,
		"pending_shot_header": {},
	}
	_channels[camera_id] = ch
	return ch


func get_texture(camera_id: String) -> ImageTexture:
	return _ensure_channel(camera_id)["texture"]


func get_last_image(camera_id: String) -> Image:
	return _ensure_channel(camera_id)["last_image"]


func get_frame_buffer(camera_id: String):
	return _ensure_channel(camera_id)["buffer"]


func is_channel_active(camera_id: String) -> bool:
	return _channels.has(camera_id) and bool(_channels[camera_id].get("active", false))


func get_last_clip_seq(camera_id: String) -> int:
	return int(_ensure_channel(camera_id).get("last_clip_seq", 0))


func get_last_impact_index(camera_id: String) -> int:
	return int(_ensure_channel(camera_id).get("last_impact_index", -1))


func get_last_fps(camera_id: String) -> float:
	return float(_ensure_channel(camera_id).get("last_fps", 0.0))


func get_channel_config(camera_id: String) -> Dictionary:
	var ch := _ensure_channel(camera_id)
	return {
		"source_type": ch["source_type"],
		"device_index": ch["device_index"],
		"ip_url": ch["ip_url"],
		"square_url": ch["square_url"],
		"auto_launch_square": ch["auto_launch_square"],
		"active": ch["active"],
		"connected": ch["connected"],
		"status": ch["status"],
	}


func has_native_square_bridge() -> bool:
	return ClassDB.class_exists("SquareCamCapture")


func has_bundled_square_camera_feed() -> bool:
	return not _resolve_square_camera_feed_exe().is_empty()


func _resolve_square_camera_feed_exe() -> String:
	var exe_dir := OS.get_executable_path().get_base_dir()
	var candidates: Array[String] = []
	var os_name := OS.get_name()
	if os_name == "Windows":
		candidates = [
			exe_dir.path_join("addons/square_camera_feed/bin/windows/square_camera_feed.exe"),
			exe_dir.path_join("square_camera_feed.exe"),
			ProjectSettings.globalize_path(SQUARE_CAMERA_FEED_EXE_REL),
		]
	elif os_name == "macOS":
		candidates = [
			exe_dir.path_join("square_camera_feed"),
			exe_dir.path_join("../Resources/square_camera_feed"),
			ProjectSettings.globalize_path("res://addons/square_camera_feed/bin/macos/square_camera_feed"),
		]
	elif os_name == "Linux":
		candidates = [
			exe_dir.path_join("square_camera_feed"),
			ProjectSettings.globalize_path("res://addons/square_camera_feed/bin/linux/square_camera_feed"),
		]
	for p in candidates:
		if not p.is_empty() and FileAccess.file_exists(p):
			return p
	return ""


func list_device_cameras() -> Array[Dictionary]:
	var devices: Array[Dictionary] = []
	var feeds := CameraServer.feeds()
	for i in range(feeds.size()):
		var feed: CameraFeed = feeds[i]
		devices.append({
			"index": i,
			"name": feed.get_name(),
			"backend": "CameraServer",
		})
	if devices.is_empty() and has_node("/root/PoseDetectionBridge"):
		var pdb = get_node("/root/PoseDetectionBridge")
		var desk_cams = pdb.get("desktop_cameras")
		if desk_cams is Array:
			for i in range(desk_cams.size()):
				var entry = desk_cams[i]
				var label := str(entry.get("name", "Camera %d" % i)) if entry is Dictionary else str(entry)
				devices.append({
					"index": i,
					"name": label,
					"backend": "DesktopBridge",
				})
	return devices


func configure_channel(camera_id: String, config: Dictionary, start_immediately: bool = false) -> void:
	var ch := _ensure_channel(camera_id)
	if config.has("source_type"):
		ch["source_type"] = int(config["source_type"])
	if config.has("device_index"):
		ch["device_index"] = int(config["device_index"])
	if config.has("ip_url"):
		ch["ip_url"] = str(config["ip_url"]).strip_edges()
	if config.has("square_url"):
		var u := str(config["square_url"]).strip_edges()
		ch["square_url"] = u if not u.is_empty() else DEFAULT_SQUARE_CAMERA_FEED_URL
	if config.has("auto_launch_square"):
		ch["auto_launch_square"] = bool(config["auto_launch_square"])
	_save_settings()
	if start_immediately:
		start_stream(camera_id)


func start_stream(camera_id: String) -> void:
	stop_stream(camera_id)
	var ch := _ensure_channel(camera_id)
	ch["active"] = true
	var src: int = ch["source_type"]

	match src:
		SourceType.DEVICE_CAMERA:
			_start_device_camera(ch)
		SourceType.IP_MJPEG:
			_start_ip_mjpeg(ch)
		SourceType.SQUARE_CAMERA_FEED:
			_start_square_camera_feed(ch)
		SourceType.SQUARE_NATIVE:
			_start_square_native(ch)
		_:
			_set_status(ch, false, "No camera source selected")
			ch["active"] = false

	_update_process_flag()


func stop_stream(camera_id: String) -> void:
	if not _channels.has(camera_id):
		return
	var ch: Dictionary = _channels[camera_id]
	ch["active"] = false
	ch["connected"] = false

	var reader = ch.get("mjpeg_reader")
	if reader != null and is_instance_valid(reader):
		reader.stop_stream()
		reader.queue_free()
	ch["mjpeg_reader"] = null

	var feed: CameraFeed = ch.get("camera_feed")
	if feed != null:
		feed.set_active(false)
	ch["camera_feed"] = null

	var req: HTTPRequest = ch.get("http_req")
	if req != null and is_instance_valid(req):
		req.cancel_request()
		req.queue_free()
	ch["http_req"] = null

	var clip_req: HTTPRequest = ch.get("clip_req")
	if clip_req != null and is_instance_valid(clip_req):
		clip_req.cancel_request()
		clip_req.queue_free()
	ch["clip_req"] = null

	if _square_cam_native != null and _square_cam_native.has_method("stop_stream"):
		_square_cam_native.call("stop_stream")

	_set_status(ch, false, "Stopped")
	_update_process_flag()


func stop_all_streams() -> void:
	for cam_id in _channels.keys():
		stop_stream(cam_id)


func _start_device_camera(ch: Dictionary) -> void:
	var feeds := CameraServer.feeds()
	var idx: int = ch["device_index"]
	if idx >= 0 and idx < feeds.size():
		var feed: CameraFeed = feeds[idx]
		feed.set_active(true)
		ch["camera_feed"] = feed
		_set_status(ch, true, "USB Camera: %s" % feed.get_name())
		return

	# Fallback on Windows/Desktop if CameraServer has no feeds: use PoseDetectionBridge
	if has_node("/root/PoseDetectionBridge"):
		var pdb = get_node("/root/PoseDetectionBridge")
		if not pdb.desktop_frame_received.is_connected(_on_desktop_bridge_frame):
			pdb.desktop_frame_received.connect(_on_desktop_bridge_frame)
		if pdb.has_method("start_desktop_camera_polling"):
			pdb.call("start_desktop_camera_polling", idx)
			_set_status(ch, true, "Desktop Camera #%d" % idx)
			return

	_set_status(ch, false, "No USB/device camera detected")


func _start_ip_mjpeg(ch: Dictionary) -> void:
	var url: String = ch["ip_url"]
	if url.is_empty():
		_set_status(ch, false, "Enter an HTTP MJPEG stream URL in Setup")
		return
	var reader: Node = MJPEGStreamReaderClass.new()
	reader.name = "MJPEGReader_%s" % ch["id"]
	add_child(reader)
	var cam_id: String = ch["id"]
	reader.frame_received.connect(func(img: Image, ts_usec: int):
		_push_channel_frame(cam_id, img, ts_usec)
	)
	reader.connection_status_changed.connect(func(ok: bool, msg: String):
		if _channels.has(cam_id):
			_set_status(_channels[cam_id], ok, msg)
	)
	ch["mjpeg_reader"] = reader
	reader.start_stream(url)
	_set_status(ch, false, "Connecting to %s..." % url)


func _start_square_camera_feed(ch: Dictionary) -> void:
	if ch["auto_launch_square"] and has_bundled_square_camera_feed() and _square_camera_feed_pid <= 0:
		launch_square_camera_feed_bridge()
	var req := HTTPRequest.new()
	req.name = "SquareCameraFeedHTTP_%s" % ch["id"]
	req.use_threads = true
	req.timeout = 3.0
	add_child(req)
	var cam_id: String = ch["id"]
	req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray):
		_on_square_camera_feed_latest_response(cam_id, result, response_code, body)
	)
	var clip_req := HTTPRequest.new()
	clip_req.name = "SquareCameraFeedClip_%s" % ch["id"]
	clip_req.use_threads = true
	clip_req.download_chunk_size = 1048576  # 1 MB chunks so 10-20 MB clips finish in ~120 ms
	clip_req.timeout = 15.0
	add_child(clip_req)
	clip_req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray):
		_on_square_camera_feed_clip_response(cam_id, result, response_code, body)
	)
	ch["http_req"] = req
	ch["clip_req"] = clip_req
	ch["last_poll_msec"] = 0
	ch["last_shot_id"] = -1
	_set_status(ch, false, "Waiting for square camera (%s)..." % ch["square_url"])


func _start_square_native(ch: Dictionary) -> void:
	if not has_native_square_bridge():
		_set_status(ch, false, "Native SquareCamCapture library not installed")
		return
	if _square_cam_native == null:
		_square_cam_native = ClassDB.instantiate("SquareCamCapture")
	if _square_cam_native == null:
		_set_status(ch, false, "Failed to instantiate SquareCamCapture")
		return
	var err = _square_cam_native.call("start_stream")
	if err == OK:
		_set_status(ch, true, "Square Native USB-C Connected")
	else:
		_set_status(ch, false, "Square Native stream error (%s)" % str(err))


func launch_square_camera_feed_bridge() -> bool:
	if _square_camera_feed_pid > 0:
		return true
	var exe_path := _resolve_square_camera_feed_exe()
	if exe_path.is_empty():
		return false
	var pid := OS.create_process(exe_path, ["obs", "--no-update-check"])
	if pid > 0:
		_square_camera_feed_pid = pid
		return true
	return false


func stop_square_camera_feed_bridge() -> void:
	if _square_camera_feed_pid > 0:
		OS.kill(_square_camera_feed_pid)
		_square_camera_feed_pid = -1


func _process(_delta: float) -> void:
	var now_msec := Time.get_ticks_msec()
	for cam_id in _channels.keys():
		var ch: Dictionary = _channels[cam_id]
		if not ch["active"]:
			continue
		match int(ch["source_type"]):
			SourceType.DEVICE_CAMERA:
				var feed: CameraFeed = ch.get("camera_feed")
				if feed != null and feed.is_active():
					# CameraServer feeds update via OS; if image is available via feed, push it.
					pass
			SourceType.SQUARE_CAMERA_FEED:
				var req: HTTPRequest = ch.get("http_req")
				var clip_req: HTTPRequest = ch.get("clip_req")
				var clip_idle: bool = (clip_req == null) or (clip_req.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED)
				if req != null and clip_idle and req.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
					if now_msec - int(ch["last_poll_msec"]) >= int(SQUARE_CAMERA_FEED_POLL_INTERVAL * 1000.0):
						ch["last_poll_msec"] = now_msec
						var url := "%s/api/latest" % str(ch["square_url"]).trim_suffix("/")
						req.request(url)
			SourceType.SQUARE_NATIVE:
				if _square_cam_native != null and _square_cam_native.has_method("update_texture"):
					var tex: ImageTexture = ch["texture"]
					if _square_cam_native.call("update_texture", tex):
						var img := tex.get_image()
						if img != null and not img.is_empty():
							_push_channel_frame(cam_id, img, Time.get_ticks_usec())


func _on_desktop_bridge_frame(image: Image, _texture: Texture2D, _landmarks: Dictionary) -> void:
	for cam_id in _channels.keys():
		var ch: Dictionary = _channels[cam_id]
		if ch["active"] and int(ch["source_type"]) == SourceType.DEVICE_CAMERA and ch["camera_feed"] == null:
			_push_channel_frame(cam_id, image, Time.get_ticks_usec())


func _on_square_camera_feed_latest_response(cam_id: String, result: int, response_code: int, body: PackedByteArray) -> void:
	if not _channels.has(cam_id):
		return
	var ch: Dictionary = _channels[cam_id]
	if not ch["active"]:
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or body.is_empty():
		if response_code == 404:
			_set_status(ch, true, "connected to square camera (waiting for shot)")
		else:
			_set_status(ch, false, "square camera offline (%s)" % str(ch["square_url"]))
		return

	_set_status(ch, true, "connected to square camera")
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var shot_id: int = int(parsed.get("id", -1))
	if shot_id <= 0 or shot_id == int(ch.get("last_shot_id", -1)):
		return
	var clip_req: HTTPRequest = ch.get("clip_req")
	if clip_req == null or clip_req.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	ch["pending_shot_header"] = parsed
	var clip_url := "%s/shot/%d.bin" % [str(ch["square_url"]).trim_suffix("/"), shot_id]
	clip_req.request(clip_url)


func _on_square_camera_feed_clip_response(cam_id: String, result: int, response_code: int, body: PackedByteArray) -> void:
	if not _channels.has(cam_id):
		return
	var ch: Dictionary = _channels[cam_id]
	if not ch["active"]:
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or body.is_empty():
		push_warning("CameraFeedManager: square_camera_feed clip fetch failed (result=%d, http=%d)" % [result, response_code])
		return

	var header: Dictionary = ch.get("pending_shot_header", {})
	var segments: Array = header.get("segments", [])
	if segments.is_empty():
		return
	ch["last_shot_id"] = int(header.get("id", -1))
	var buf = ch["buffer"]
	buf.clear()
	var offset: int = 0
	var total_frames: int = 0
	var impact_global_idx: int = -1
	var impact_img: Image = null
	var first_img: Image = null
	var base_ts: int = Time.get_ticks_usec()
	var last_seg_fps: float = 250.0
	for seg_v in segments:
		if typeof(seg_v) != TYPE_DICTIONARY:
			continue
		var seg: Dictionary = seg_v
		var w: int = int(seg.get("w", 0))
		var h: int = int(seg.get("h", 0))
		var n: int = int(seg.get("n", 0))
		var seg_impact: int = int(seg.get("impact", -1)) if seg.get("impact") != null else -1
		var seg_fps: float = float(seg.get("fps", 0.0))
		if seg_fps <= 1.0:
			seg_fps = 220.0 if str(seg.get("board", "")) == "exgolf" else 250.0
		last_seg_fps = seg_fps
		var dt_usec: int = maxi(1000, int(round(1000000.0 / seg_fps)))
		var frame_len: int = w * h
		if w <= 0 or h <= 0 or n <= 0 or frame_len <= 0:
			continue
		for i in range(n):
			if offset + frame_len > body.size():
				break
			var raw_frame := body.slice(offset, offset + frame_len)
			offset += frame_len
			var img := Image.create_from_data(w, h, false, Image.FORMAT_L8, raw_frame)
			if img == null or img.is_empty():
				continue
			buf.push_frame(img, base_ts + total_frames * dt_usec)
			if first_img == null:
				first_img = img
			if seg_impact >= 0 and i == seg_impact and impact_global_idx < 0:
				impact_global_idx = total_frames
				impact_img = img
			total_frames += 1
	if total_frames <= 0:
		return
	ch["last_clip_seq"] = int(ch.get("last_clip_seq", 0)) + 1
	ch["last_impact_index"] = impact_global_idx
	ch["last_fps"] = last_seg_fps
	var display_img: Image = impact_img if impact_img != null else first_img
	if display_img != null:
		var tex: ImageTexture = ch["texture"]
		if tex.get_size() != Vector2(display_img.get_width(), display_img.get_height()) or tex.get_format() != display_img.get_format():
			tex.set_image(display_img)
		else:
			tex.update(display_img)
		ch["last_image"] = display_img
		frame_updated.emit(cam_id, tex, display_img)
		impact_snapshot_received.emit(cam_id, display_img)
	impact_clip_received.emit(cam_id, maxi(0, impact_global_idx))


func _push_channel_frame(camera_id: String, img: Image, timestamp_usec: int) -> void:
	if img == null or img.is_empty() or not _channels.has(camera_id):
		return
	var ch: Dictionary = _channels[camera_id]
	var tex: ImageTexture = ch["texture"]
	if tex.get_size() != Vector2(img.get_width(), img.get_height()) or tex.get_format() != img.get_format():
		tex.set_image(img)
	else:
		tex.update(img)
	ch["last_image"] = img
	var buf = ch["buffer"]
	buf.push_frame(img, timestamp_usec)
	frame_updated.emit(camera_id, tex, img)


func _set_status(ch: Dictionary, connected: bool, msg: String) -> void:
	var changed: bool = (ch["connected"] != connected) or (ch["status"] != msg)
	ch["connected"] = connected
	ch["status"] = msg
	if changed:
		connection_status_changed.emit(ch["id"], connected, msg)


func _update_process_flag() -> void:
	var any_active := false
	for ch in _channels.values():
		if ch["active"]:
			any_active = true
			break
	set_process(any_active)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	for cam_id in _channels.keys():
		var ch: Dictionary = _channels[cam_id]
		cfg.set_value(cam_id, "source_type", ch["source_type"])
		cfg.set_value(cam_id, "device_index", ch["device_index"])
		cfg.set_value(cam_id, "ip_url", ch["ip_url"])
		cfg.set_value(cam_id, "square_url", ch["square_url"])
		cfg.set_value(cam_id, "auto_launch_square", ch["auto_launch_square"])
	cfg.save(SETTINGS_PATH)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	for cam_id in cfg.get_sections():
		var ch := _ensure_channel(cam_id)
		ch["source_type"] = int(cfg.get_value(cam_id, "source_type", SourceType.NONE))
		ch["device_index"] = int(cfg.get_value(cam_id, "device_index", 0))
		ch["ip_url"] = str(cfg.get_value(cam_id, "ip_url", ""))
		ch["square_url"] = str(cfg.get_value(cam_id, "square_url", DEFAULT_SQUARE_CAMERA_FEED_URL))
		ch["auto_launch_square"] = bool(cfg.get_value(cam_id, "auto_launch_square", true))
