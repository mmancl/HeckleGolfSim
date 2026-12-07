class_name PuttingBallDetector
extends RefCounted

## Geometry and movement thresholds (normalized coordinates)
const MOVEMENT_THRESHOLD_NORM: float = 0.035          # Min distance from anchor to consider ball moved
const REST_FRAMES_REQUIRED: int = 5                   # Consecutive frames at rest (~165ms) to confirm READY
const JITTER_DEADBAND_NORM: float = 0.010             # Ignore sub-pixel noise under this threshold (~1.2px)

## Color & Contrast parameters
const MAX_BALL_SATURATION: float = 0.35               # White ball under warm/cool lights has saturation < 0.35
const MIN_BALL_CONTRAST: float = 0.12                 # Minimum brightness contrast above mat surface
const MIN_PEAK_LUMINANCE: float = 0.30                # Minimum peak brightness for a white ball in indoor lighting

## Blob constraints at downsampled scale
const MIN_BLOB_PIXELS: int = 4                        # Min pixels for ball blob at rest
const MIN_TRACKING_BLOB_PIXELS: int = 3               # Min pixels while in motion / receding perspective
const MAX_BLOB_PIXELS: int = 500                      # Max pixels (reject whole surfaces/walls/shoes/putters)

## Optional configured color profile
var color_profile: PuttingColorProfile = null

## Ball Identity Locking
var _reference_color_hsv: Vector3 = Vector3(-1, -1, -1)
var _reference_color_valid: bool = false

## Detection state
var ball_found: bool = false
var ball_center_norm: Vector2 = Vector2.ZERO
var ball_radius_norm: float = 0.0

var _rest_frame_count: int = 0
var _prev_center: Vector2 = Vector2.ZERO
var _smoothed_center: Vector2 = Vector2.ZERO
var _resting_anchor: Vector2 = Vector2.ZERO
var _last_image_aspect: float = 1.0
var is_tracking: bool = false                         # Set to true when ball has launched


## Convert RGB Color to HSV Vector3(hue_0_360, sat_0_1, val_0_1)
static func _rgb_to_hsv(c: Color) -> Vector3:
	var max_c: float = maxf(c.r, maxf(c.g, c.b))
	var min_c: float = minf(c.r, minf(c.g, c.b))
	var delta: float = max_c - min_c
	var h: float = 0.0
	var s: float = 0.0 if max_c < 0.001 else delta / max_c
	var v: float = max_c
	if delta > 0.001:
		if max_c == c.r:
			h = 60.0 * fmod((c.g - c.b) / delta, 6.0)
		elif max_c == c.g:
			h = 60.0 * ((c.b - c.r) / delta + 2.0)
		else:
			h = 60.0 * ((c.r - c.g) / delta + 4.0)
		if h < 0.0:
			h += 360.0
	return Vector3(h, s, v)


## Analyze a single Image frame and detect the golf ball.
## Returns a Dictionary: { "found": bool, "center": Vector2, "radius": float, "moved": bool, "at_rest": bool }
func detect_ball(image: Image, circle_center_norm: Vector2, circle_radius_norm: float) -> Dictionary:
	if image == null or image.get_width() < 10 or image.get_height() < 10:
		return {"found": false, "center": Vector2.ZERO, "radius": 0.0, "moved": false, "at_rest": false}

	var orig_w: int = image.get_width()
	var orig_h: int = image.get_height()

	# Downsample preserving exact aspect ratio (no non-uniform squashing/distortion)
	var max_dim: float = 160.0
	var scale: float = minf(max_dim / float(orig_w), max_dim / float(orig_h))
	var target_w: int = clampi(int(float(orig_w) * scale), 16, 160)
	var target_h: int = clampi(int(float(orig_h) * scale), 16, 160)

	var scaled_img: Image
	if orig_w != target_w or orig_h != target_h:
		scaled_img = image.duplicate()
		scaled_img.resize(target_w, target_h, Image.INTERPOLATE_BILINEAR)
	else:
		scaled_img = image

	var w: int = scaled_img.get_width()
	var h: int = scaled_img.get_height()
	_last_image_aspect = float(w) / maxf(float(h), 1.0)

	# 1. Determine Search Region (ROI)
	# When looking for the ball in IDLE/READY, search the placement circle and forward departure zone
	# When tracking, cover the entire forward putting corridor
	var roi_min_x: int
	var roi_max_x: int
	var roi_min_y: int
	var roi_max_y: int

	if is_tracking:
		if _prev_center != Vector2.ZERO:
			# Follow the ball forward: do NOT scan far behind the ball's last known position,
			# while keeping enough lower margin so the ball's bottom half isn't clipped on frame 1.
			var back_margin: float = maxf(ball_radius_norm * 2.2, 0.06)
			roi_min_x = clampi(int((_prev_center.x - 0.28) * float(w)), 0, w - 1)
			roi_max_x = clampi(int((_prev_center.x + 0.28) * float(w)), 0, w - 1)
			roi_min_y = 0
			roi_max_y = clampi(int((_prev_center.y + back_margin) * float(h)), 0, h - 1)
		else:
			roi_min_x = clampi(int((circle_center_norm.x - 0.35) * float(w)), 0, w - 1)
			roi_max_x = clampi(int((circle_center_norm.x + 0.35) * float(w)), 0, w - 1)
			roi_min_y = 0
			roi_max_y = clampi(int((circle_center_norm.y + 0.07) * float(h)), 0, h - 1)
	else:
		var search_r = maxf(circle_radius_norm * 2.2, 0.28)
		roi_min_x = clampi(int((circle_center_norm.x - search_r) * float(w)), 0, w - 1)
		roi_max_x = clampi(int((circle_center_norm.x + search_r) * float(w)), 0, w - 1)
		# Allow forward search up to y=0.0 so departure is captured immediately
		roi_min_y = clampi(int((circle_center_norm.y - search_r * 2.2) * float(h)), 0, h - 1)
		roi_max_y = clampi(int((circle_center_norm.y + search_r * 1.2) * float(h)), 0, h - 1)

	if roi_max_x <= roi_min_x or roi_max_y <= roi_min_y:
		roi_min_x = 0; roi_max_x = w - 1; roi_min_y = 0; roi_max_y = h - 1

	# 2. Adaptive Contrast Analysis of the Mat & Potential Ball in the ROI
	# Sample mat brightness near the placement zone so bright lamps/walls at the top of frame
	# cannot skew the contrast threshold for the ball on the mat.
	var sum_lum: float = 0.0
	var max_lum: float = 0.0
	var roi_pixel_count: int = 0
	var local_sum_lum: float = 0.0
	var local_max_lum: float = 0.0
	var local_pixel_count: int = 0
	var local_y_min: int = maxi(roi_min_y, int((circle_center_norm.y - circle_radius_norm * 2.0) * float(h)))
	var local_y_max: int = mini(roi_max_y, int((circle_center_norm.y + circle_radius_norm * 1.5) * float(h)))

	for y in range(roi_min_y, roi_max_y + 1):
		var in_local_band: bool = (y >= local_y_min and y <= local_y_max)
		for x in range(roi_min_x, roi_max_x + 1):
			var c: Color = scaled_img.get_pixel(x, y)
			var lum: float = (c.r + c.g + c.b) / 3.0
			sum_lum += lum
			if lum > max_lum:
				max_lum = lum
			roi_pixel_count += 1
			if in_local_band:
				local_sum_lum += lum
				if lum > local_max_lum:
					local_max_lum = lum
				local_pixel_count += 1

	if roi_pixel_count == 0:
		return _not_found()

	var avg_mat_lum: float = (local_sum_lum / float(local_pixel_count)) if (not is_tracking and local_pixel_count > 0) else (sum_lum / float(roi_pixel_count))
	var ref_max_lum: float = local_max_lum if (not is_tracking and local_pixel_count > 0) else max_lum
	var contrast: float = ref_max_lum - avg_mat_lum

	var use_color_filter: bool = color_profile != null and color_profile.ball_configured
	var use_bg_filter: bool = color_profile != null and color_profile.bg_configured

	# If there is no bright object contrasting against the surface, no ball is present
	# (Only enforce strict white-ball luminance gates when not using a custom ball color profile)
	if not use_color_filter:
		var min_contrast = 0.09 if is_tracking else MIN_BALL_CONTRAST
		var min_peak = 0.25 if is_tracking else MIN_PEAK_LUMINANCE
		if contrast < min_contrast or ref_max_lum < min_peak:
			return _not_found()

	# Adaptive brightness threshold: ball sits above the mat brightness, capped so distant glare
	# doesn't push the threshold above the actual golf ball luminance.
	var raw_threshold: float = avg_mat_lum + contrast * (0.42 if is_tracking else 0.48)
	var capped_threshold: float = minf(raw_threshold, avg_mat_lum + 0.30)
	var ball_lum_threshold: float = clampf(maxf(capped_threshold, avg_mat_lum + 0.08), 0.26, 0.90)

	# 3. Label Candidate Pixels in the ROI
	var candidate_grid: PackedByteArray = PackedByteArray()
	candidate_grid.resize(w * h)
	var active_hue_tol: float = color_profile.ball_hue_tolerance if color_profile != null else 35.0

	for y in range(roi_min_y, roi_max_y + 1):
		var row_offset: int = y * w
		for x in range(roi_min_x, roi_max_x + 1):
			var c: Color = scaled_img.get_pixel(x, y)
			var lum: float = (c.r + c.g + c.b) / 3.0
			var need_hsv: bool = is_tracking or use_color_filter or use_bg_filter
			var pixel_hsv: Vector3 = _rgb_to_hsv(c) if need_hsv else Vector3.ZERO

			# Exclude user-selected mat/background color across all detection modes
			if use_bg_filter and color_profile.should_exclude_background(pixel_hsv):
				continue

			# Path 1: Active tracking (honor configured color_profile when set, plus locked reference color)
			if is_tracking and (_reference_color_valid or use_color_filter):
				var matched: bool = false
				if use_color_filter and color_profile.matches_ball(pixel_hsv):
					matched = true
				elif _reference_color_valid:
					if _reference_color_hsv.y < 0.22:
						# Ball is white/off-white: low saturation and adequate brightness
						if pixel_hsv.y <= 0.38 and pixel_hsv.z >= maxf(0.26, _reference_color_hsv.z - 0.38):
							matched = true
					else:
						# Colored ball: check hue match and moderate sat/val tolerances
						var hue_diff = minf(absf(pixel_hsv.x - _reference_color_hsv.x), 360.0 - absf(pixel_hsv.x - _reference_color_hsv.x))
						var track_hue_tol = maxf(35.0, active_hue_tol)
						if hue_diff <= track_hue_tol and absf(pixel_hsv.y - _reference_color_hsv.y) <= 0.45 and absf(pixel_hsv.z - _reference_color_hsv.z) <= 0.45:
							matched = true
				if matched:
					candidate_grid[row_offset + x] = 1
			# Path 2: User-configured ball color profile
			elif use_color_filter:
				if color_profile.matches_ball(pixel_hsv):
					candidate_grid[row_offset + x] = 1
			# Path 3: Standard white-ball detector
			else:
				if lum < ball_lum_threshold:
					continue
				var max_c: float = maxf(c.r, maxf(c.g, c.b))
				var min_c: float = minf(c.r, minf(c.g, c.b))
				var sat: float = (max_c - min_c) / max_c if max_c > 0.01 else 0.0
				if sat <= MAX_BALL_SATURATION:
					candidate_grid[row_offset + x] = 1

	# 3b. Bridge narrow 1-2px internal gaps (alignment stripes, logos, dimple shadows)
	# Only fills pixels bounded on opposite sides by candidate pixels so outer silhouettes never bloat.
	var bridged_grid: PackedByteArray = candidate_grid.duplicate()
	for y in range(roi_min_y, roi_max_y + 1):
		var row_offset: int = y * w
		for x in range(roi_min_x, roi_max_x + 1):
			var idx: int = row_offset + x
			if candidate_grid[idx] == 1:
				continue
			var h_bridge: bool = (x > roi_min_x and x < roi_max_x and candidate_grid[idx - 1] == 1 and candidate_grid[idx + 1] == 1)
			if not h_bridge and x > roi_min_x + 1 and x < roi_max_x:
				h_bridge = (candidate_grid[idx - 2] == 1 and candidate_grid[idx + 1] == 1)
			if not h_bridge and x > roi_min_x and x < roi_max_x - 1:
				h_bridge = (candidate_grid[idx - 1] == 1 and candidate_grid[idx + 2] == 1)
			var v_bridge: bool = (y > roi_min_y and y < roi_max_y and candidate_grid[idx - w] == 1 and candidate_grid[idx + w] == 1)
			if not v_bridge and y > roi_min_y + 1 and y < roi_max_y:
				v_bridge = (candidate_grid[idx - 2 * w] == 1 and candidate_grid[idx + w] == 1)
			if not v_bridge and y > roi_min_y and y < roi_max_y - 1:
				v_bridge = (candidate_grid[idx - w] == 1 and candidate_grid[idx + 2 * w] == 1)
			if h_bridge or v_bridge:
				bridged_grid[idx] = 1
	candidate_grid = bridged_grid

	# 4. Connected Component (Blob) Clustering (8-connected)
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(w * h)
	var blobs: Array[Dictionary] = []

	var queue: PackedInt32Array = PackedInt32Array()
	queue.resize(w * h)

	for y in range(roi_min_y, roi_max_y + 1):
		var row_offset: int = y * w
		for x in range(roi_min_x, roi_max_x + 1):
			var idx: int = row_offset + x
			if candidate_grid[idx] == 0 or visited[idx] == 1:
				continue

			# Flood fill blob
			var q_head: int = 0
			var q_tail: int = 0
			queue[q_tail] = idx
			q_tail += 1
			visited[idx] = 1

			var b_sum_x: float = 0.0
			var b_sum_y: float = 0.0
			var b_min_x: int = x
			var b_max_x: int = x
			var b_min_y: int = y
			var b_max_y: int = y
			var b_count: int = 0

			while q_head < q_tail:
				var cur_idx: int = queue[q_head]
				q_head += 1

				var cx: int = cur_idx % w
				var cy: int = cur_idx / w

				b_sum_x += float(cx)
				b_sum_y += float(cy)
				b_count += 1

				if cx < b_min_x: b_min_x = cx
				if cx > b_max_x: b_max_x = cx
				if cy < b_min_y: b_min_y = cy
				if cy > b_max_y: b_max_y = cy

				# 8-connected neighbors
				for ny in range(maxi(roi_min_y, cy - 1), mini(roi_max_y, cy + 1) + 1):
					var nrow: int = ny * w
					for nx in range(maxi(roi_min_x, cx - 1), mini(roi_max_x, cx + 1) + 1):
						var n_idx: int = nrow + nx
						if candidate_grid[n_idx] == 1 and visited[n_idx] == 0:
							visited[n_idx] = 1
							queue[q_tail] = n_idx
							q_tail += 1

			# Size filter
			var min_pixels: int = MIN_TRACKING_BLOB_PIXELS if is_tracking else MIN_BLOB_PIXELS
			if b_count < min_pixels or b_count > MAX_BLOB_PIXELS:
				continue

			var bw: int = b_max_x - b_min_x + 1
			var bh: int = b_max_y - b_min_y + 1

			var min_dim: float = minf(float(bw), float(bh))
			var max_dim_b: float = maxf(float(bw), float(bh))
			var roundness: float = min_dim / max_dim_b

			# Motion-blur tolerance: allow elongated streaks when in motion
			var min_aspect = 0.25 if is_tracking else 0.45
			if roundness < min_aspect:
				continue

			# Fill factor check (solidity)
			var fill: float = float(b_count) / float(bw * bh)
			var min_fill = 0.22 if is_tracking else 0.36
			if fill < min_fill:
				continue

			var blob_cx: float = b_sum_x / float(b_count)
			var blob_cy: float = b_sum_y / float(b_count)

			# Sample blob center color and HSV (use brightest core pixel in 3x3 to ignore logos/alignment lines)
			var core_x: int = clampi(int(round(blob_cx)), 0, w - 1)
			var core_y: int = clampi(int(round(blob_cy)), 0, h - 1)
			var core_c: Color = scaled_img.get_pixel(core_x, core_y)
			var peak_core_lum: float = (core_c.r + core_c.g + core_c.b) / 3.0
			for sy in range(maxi(0, core_y - 1), mini(h, core_y + 2)):
				for sx in range(maxi(0, core_x - 1), mini(w, core_x + 2)):
					var sc: Color = scaled_img.get_pixel(sx, sy)
					var slum: float = (sc.r + sc.g + sc.b) / 3.0
					if slum > peak_core_lum:
						peak_core_lum = slum
						core_c = sc
			var core_hsv: Vector3 = _rgb_to_hsv(core_c)

			# 3D Spherical Profile Check (only enforced for white balls when stationary / entering READY)
			if not is_tracking and not use_color_filter:
				var border_lum_sum: float = 0.0
				var test_pts = [
					Vector2i(b_min_x, int(blob_cy)),
					Vector2i(b_max_x, int(blob_cy)),
					Vector2i(int(blob_cx), b_min_y),
					Vector2i(int(blob_cx), b_max_y)
				]
				for tp in test_pts:
					var pc: Color = scaled_img.get_pixel(clampi(tp.x, 0, w - 1), clampi(tp.y, 0, h - 1))
					border_lum_sum += (pc.r + pc.g + pc.b) / 3.0
				var border_lum_avg: float = border_lum_sum / 4.0

				var radial_gradient: float = peak_core_lum - border_lum_avg
				# Flat reflections / tape markings are rejected
				if radial_gradient < -0.10:
					continue

			blobs.append({
				"count": b_count,
				"center": Vector2(blob_cx / float(w), blob_cy / float(h)),
				"radius": sqrt(float(b_count) / PI) / float(w),
				"roundness": roundness,
				"fill": fill,
				"hsv": core_hsv,
			})

	# 5. Candidate Evaluation
	if blobs.is_empty():
		return _not_found()

	var target_anchor: Vector2
	if is_tracking and _prev_center != Vector2.ZERO:
		target_anchor = _prev_center
	else:
		target_anchor = circle_center_norm

	var best_blob: Dictionary = {}
	var best_score: float = -9999.0

	for b in blobs:
		var c_norm: Vector2 = b["center"]
		var dist_to_target: float = c_norm.distance_to(target_anchor)
		var proximity_score: float = 1.0 / (1.0 + dist_to_target * 5.0)
		var size_score: float = clampf(float(b["count"]) / 120.0, 0.2, 1.0)
		var round_score: float = float(b["roundness"])

		var score: float = proximity_score * 4.0 + round_score * 2.0 + size_score

		# Color match score against configured profile or locked reference color
		if use_color_filter:
			var blob_hsv: Vector3 = b.get("hsv", Vector3.ZERO)
			var color_dist: float = PuttingColorProfile.hsv_distance(blob_hsv, color_profile.ball_hsv)
			score += (1.0 - clampf(color_dist, 0.0, 1.0)) * 3.5
		elif _reference_color_valid:
			var blob_hsv: Vector3 = b.get("hsv", Vector3.ZERO)
			var color_dist: float = PuttingColorProfile.hsv_distance(blob_hsv, _reference_color_hsv)
			score += (1.0 - clampf(color_dist, 0.0, 1.0)) * 3.5

		# Extra weight if inside the target placement circle (when looking for ball)
		if not is_tracking and is_ball_in_circle(c_norm, circle_center_norm, circle_radius_norm, _last_image_aspect):
			score += 3.0

		# During active tracking, strongly favor forward progress and penalize backward/static distractors
		if is_tracking:
			if c_norm.y < target_anchor.y - 0.005:
				score += 2.5
			elif c_norm.y > target_anchor.y + 0.025:
				score -= 4.0

		if score > best_score:
			best_score = score
			best_blob = b

	var raw_center: Vector2 = best_blob["center"]
	var approx_radius: float = best_blob["radius"]

	# 6. Anti-Jitter Smoothing with Deadband (bypassed on real movement & active tracking to prevent lag)
	if is_tracking:
		_smoothed_center = raw_center
	elif _smoothed_center == Vector2.ZERO or not ball_found:
		_smoothed_center = raw_center
		_resting_anchor = raw_center
		_rest_frame_count = 0
	else:
		var jitter_dist: float = raw_center.distance_to(_smoothed_center)
		if jitter_dist < JITTER_DEADBAND_NORM:
			# Sub-pixel noise: freeze position to prevent shaking/jumping
			_smoothed_center = _smoothed_center.lerp(raw_center, 0.05)
		elif jitter_dist < 0.015:
			# Minor settling adjustment
			_smoothed_center = _smoothed_center.lerp(raw_center, 0.35)
		else:
			# True movement / launch: report raw center immediately with zero lag
			_smoothed_center = raw_center

	ball_found = true
	ball_center_norm = _smoothed_center
	ball_radius_norm = approx_radius

	# 7. Movement & Rest Analysis
	var moved: bool = false
	var dist_from_anchor: float = ball_center_norm.distance_to(_resting_anchor)

	if dist_from_anchor > MOVEMENT_THRESHOLD_NORM:
		moved = true
		_rest_frame_count = 0
		_resting_anchor = ball_center_norm
	else:
		_resting_anchor = _resting_anchor.lerp(ball_center_norm, 0.08)
		# Only count towards at_rest if the ball is inside the designated target circle!
		if is_ball_in_circle(ball_center_norm, circle_center_norm, circle_radius_norm, _last_image_aspect):
			_rest_frame_count += 1
		else:
			_rest_frame_count = 0

	_prev_center = ball_center_norm

	return {
		"found": true,
		"center": ball_center_norm,
		"radius": approx_radius,
		"moved": moved,
		"at_rest": _rest_frame_count >= REST_FRAMES_REQUIRED,
	}


func _not_found() -> Dictionary:
	ball_found = false
	_rest_frame_count = 0
	return {
		"found": false,
		"center": Vector2.ZERO,
		"radius": 0.0,
		"moved": false,
		"at_rest": false,
	}


## Check if ball center is inside the target circle overlay (aspect-ratio aware)
func is_ball_in_circle(ball_center: Vector2, circle_center: Vector2, circle_radius: float, aspect_ratio: float = -1.0) -> bool:
	var aspect: float = aspect_ratio if aspect_ratio > 0.0 else _last_image_aspect
	if aspect <= 0.0:
		aspect = 1.0
	var dx: float = ball_center.x - circle_center.x
	var dy: float = (ball_center.y - circle_center.y) / aspect
	return Vector2(dx, dy).length() <= circle_radius


## Calculate lateral offset in pixels/normalized units relative to the midline arrow
func calculate_lateral_offset(ball_center: Vector2, midline_x: float) -> float:
	return ball_center.x - midline_x


## Sample median/circular-mean HSV over a square patch (safe across 0/360 hue wraparound)
static func sample_patch_hsv(image: Image, center_px: Vector2i, radius_px: int = 3, ignore_dark_outliers: bool = false) -> Vector3:
	if image == null:
		return Vector3(-1, -1, -1)
	var w: int = image.get_width()
	var h: int = image.get_height()
	if w <= 0 or h <= 0:
		return Vector3(-1, -1, -1)

	var samples: Array[Vector3] = []
	var v_list: Array[float] = []
	for py in range(maxi(0, center_px.y - radius_px), mini(h, center_px.y + radius_px + 1)):
		for px in range(maxi(0, center_px.x - radius_px), mini(w, center_px.x + radius_px + 1)):
			var hsv: Vector3 = _rgb_to_hsv(image.get_pixel(px, py))
			samples.append(hsv)
			v_list.append(hsv.z)

	if samples.is_empty():
		return Vector3(-1, -1, -1)

	var min_v: float = -1.0
	if ignore_dark_outliers and v_list.size() >= 4:
		v_list.sort()
		min_v = v_list[v_list.size() / 2] * 0.85

	var s_list: Array[float] = []
	var filtered_v: Array[float] = []
	var sum_cos: float = 0.0
	var sum_sin: float = 0.0
	var hue_weight_sum: float = 0.0
	var fallback_cos: float = 0.0
	var fallback_sin: float = 0.0

	for hsv in samples:
		if min_v >= 0.0 and hsv.z < min_v:
			continue
		s_list.append(hsv.y)
		filtered_v.append(hsv.z)
		var rad: float = deg_to_rad(hsv.x)
		var w_hue: float = maxf(hsv.y, 0.01)
		sum_cos += cos(rad) * w_hue
		sum_sin += sin(rad) * w_hue
		hue_weight_sum += w_hue
		fallback_cos += cos(rad)
		fallback_sin += sin(rad)

	if s_list.is_empty():
		return Vector3(-1, -1, -1)

	s_list.sort()
	filtered_v.sort()
	var mid: int = s_list.size() / 2
	var avg_h: float = 0.0
	if hue_weight_sum > 0.001 and (absf(sum_cos) > 1e-5 or absf(sum_sin) > 1e-5):
		avg_h = rad_to_deg(atan2(sum_sin, sum_cos))
	elif absf(fallback_cos) > 1e-5 or absf(fallback_sin) > 1e-5:
		avg_h = rad_to_deg(atan2(fallback_sin, fallback_cos))
	if avg_h < 0.0:
		avg_h += 360.0

	return Vector3(avg_h, s_list[mid], filtered_v[mid])


## Sample reference color from the resting ball to lock onto its identity
func sample_reference_color(image: Image, center_norm: Vector2) -> void:
	if image == null:
		return
	var w: int = image.get_width()
	var h: int = image.get_height()
	var cx: int = clampi(int(center_norm.x * float(w)), 0, w - 1)
	var cy: int = clampi(int(center_norm.y * float(h)), 0, h - 1)
	var sample_rad: int = clampi(int(maxf(ball_radius_norm, 0.02) * float(w) * 0.5), 2, 12)
	var sampled: Vector3 = sample_patch_hsv(image, Vector2i(cx, cy), sample_rad, true)
	if sampled.x >= 0.0:
		_reference_color_hsv = sampled
		_reference_color_valid = true


func reset() -> void:
	ball_found = false
	ball_center_norm = Vector2.ZERO
	ball_radius_norm = 0.0
	_rest_frame_count = 0
	_prev_center = Vector2.ZERO
	_smoothed_center = Vector2.ZERO
	_resting_anchor = Vector2.ZERO
	is_tracking = false
	_reference_color_valid = false
	_reference_color_hsv = Vector3(-1, -1, -1)
