class_name ImpactFrameBuffer
extends RefCounted

## High-FPS circular ring buffer for Ball / Clubface Impact Replay.
## Unlike SwingFrameBuffer (which caps at 15 FPS for pose analysis),
## ImpactFrameBuffer records every incoming frame at native camera FPS.

var max_frames: int = 120
var _frames: Array[Dictionary] = []
var _write_head: int = 0
var _count: int = 0
var _is_recording: bool = true


func _init(p_max_frames: int = 120) -> void:
	max_frames = maxi(10, p_max_frames)
	_frames.resize(max_frames)


func set_recording(enabled: bool) -> void:
	_is_recording = enabled


func is_recording() -> bool:
	return _is_recording


func clear() -> void:
	_frames.clear()
	_frames.resize(max_frames)
	_write_head = 0
	_count = 0


func get_frame_count() -> int:
	return _count


## Push a new frame at native camera rate (no artificial FPS throttling).
func push_frame(img: Image, timestamp_usec: int = -1) -> void:
	if not _is_recording or img == null or img.is_empty():
		return
	var ts := timestamp_usec if timestamp_usec >= 0 else Time.get_ticks_usec()
	_frames[_write_head] = {
		"image": img.duplicate(),
		"timestamp_usec": ts,
	}
	_write_head = (_write_head + 1) % max_frames
	if _count < max_frames:
		_count += 1


## Return frames in chronological order (oldest -> newest).
func get_ordered_frames() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _count == 0:
		return result
	result.resize(_count)
	var start_idx := (_write_head - _count + max_frames) % max_frames
	for i in range(_count):
		var idx := (start_idx + i) % max_frames
		result[i] = _frames[idx]
	return result


## Freeze and return a chronological copy of the buffer for slow-motion playback.
func freeze_snapshot() -> Array[Dictionary]:
	var ordered := get_ordered_frames()
	var copy: Array[Dictionary] = []
	copy.resize(ordered.size())
	for i in range(ordered.size()):
		var entry := ordered[i]
		var img: Image = entry.get("image")
		copy[i] = {
			"image": img.duplicate() if img != null else null,
			"timestamp_usec": entry.get("timestamp_usec", 0),
		}
	return copy
