extends RefCounted
class_name MowerLayGenerator

## Phase 2 Change 2.4 + Hyperreal Turf v2 runtime generator / cache fallback for courses
## that have SDF clipmaps + course.json and need a 1024x1024 RG8 Mower-Lay Direction Field
## matching MowerLayFieldBuilder.cs across all holes (Hole 01..18).

const DEFAULT_SIZE := 1024
const GREEN_PASS_M := 0.95
const FAIRWAY_PASS_M := 1.60
const TEE_PASS_M := 1.00


static func ensure_clipmap_mower_lay(base_dir: String, clip_bounds: Vector4, sdf_clip_a: Texture2D, sdf_clip_b: Texture2D, cache_filename: String = "mower_lay_v2.png") -> Texture2D:
	if base_dir.is_empty() or clip_bounds.z <= 1.0 or clip_bounds.w <= 1.0:
		return null
	var full_path := ProjectSettings.globalize_path(base_dir.path_join(cache_filename))
	if FileAccess.file_exists(full_path):
		var cached := Image.load_from_file(full_path)
		if cached != null and not cached.is_empty():
			cached.generate_mipmaps()
			return ImageTexture.create_from_image(cached)

	if sdf_clip_a == null or sdf_clip_b == null:
		return null
	var img_a := sdf_clip_a.get_image()
	var img_b := sdf_clip_b.get_image()
	if img_a == null or img_b == null or img_a.is_empty() or img_b.is_empty():
		return null

	var holes := _read_all_hole_paths(base_dir)
	var out_img: Image = null
	if not holes.is_empty():
		out_img = bake_multi_hole_from_sdf_images(img_a, img_b, clip_bounds, holes, DEFAULT_SIZE)
	else:
		var mow_dir := _read_hole1_direction(base_dir)
		out_img = bake_from_sdf_images(img_a, img_b, clip_bounds, mow_dir, DEFAULT_SIZE)
	if out_img == null:
		return null
	out_img.save_png(full_path)
	out_img.generate_mipmaps()
	return ImageTexture.create_from_image(out_img)


static func bake_from_sdf_images(img_a: Image, img_b: Image, bounds: Vector4, hole_dir: Vector2, out_size: int = DEFAULT_SIZE) -> Image:
	var a_src := img_a.duplicate() as Image
	var b_src := img_b.duplicate() as Image
	if a_src.get_format() != Image.FORMAT_RGBA8:
		a_src.convert(Image.FORMAT_RGBA8)
	if b_src.get_format() != Image.FORMAT_RGBA8:
		b_src.convert(Image.FORMAT_RGBA8)
	if a_src.get_width() != out_size or a_src.get_height() != out_size:
		a_src.resize(out_size, out_size, Image.INTERPOLATE_BILINEAR)
	if b_src.get_width() != out_size or b_src.get_height() != out_size:
		b_src.resize(out_size, out_size, Image.INTERPOLATE_BILINEAR)

	var dir := hole_dir.normalized() if hole_dir.length_squared() > 0.001 else Vector2(0.0, -1.0)
	var perp := Vector2(-dir.y, dir.x)
	var g_dir := dir.rotated(0.436)
	var g_perp := Vector2(-g_dir.y, g_dir.x)

	var min_x := bounds.x
	var min_z := bounds.y
	var world_w := bounds.z
	var world_d := bounds.w
	var inv_n := 1.0 / float(max(out_size - 1, 1))

	var a_bytes := a_src.get_data()
	var b_bytes := b_src.get_data()
	var rg := PackedByteArray()
	rg.resize(out_size * out_size * 2)

	for py in range(out_size):
		var v := float(py) * inv_n
		var wz := min_z + v * world_d
		var row := py * out_size
		for px in range(out_size):
			var u := float(px) * inv_n
			var wx := min_x + u * world_w
			var i4 := (row + px) * 4
			var i2 := (row + px) * 2

			var d_green := (float(a_bytes[i4]) / 255.0 - 0.5) * 12.0
			var d_fairway := (float(a_bytes[i4 + 1]) / 255.0 - 0.5) * 12.0
			var d_bunker := (float(a_bytes[i4 + 2]) / 255.0 - 0.5) * 8.0
			var d_tee := (float(b_bytes[i4 + 2]) / 255.0 - 0.5) * 8.0

			if d_bunker > 0.0:
				rg[i2] = 128
				rg[i2 + 1] = 128
				continue

			var lean := Vector2.ZERO
			if d_green > -0.46:
				if d_green < GREEN_PASS_M:
					var tang := _sdf_tangent(a_bytes, out_size, px, py, 0, -1.0 if d_green < 0.0 else 1.0)
					lean = tang
				else:
					var across_g := wx * g_perp.x + wz * g_perp.y
					lean = g_dir * _stripe_wave(across_g, GREEN_PASS_M, 0.14)
			elif d_tee > -0.15:
				# Align 1.0m tee stripes along the shot line (natural forward perspective, zero harsh horizontal bars)
				var across_t := wx * perp.x + wz * perp.y
				lean = dir * _stripe_wave(across_t, TEE_PASS_M, 0.34)
			elif d_fairway > -1.85:
				if d_fairway < FAIRWAY_PASS_M * 2.0:
					var sign_f := -1.0 if d_fairway < 0.0 else _stripe_wave(d_fairway, FAIRWAY_PASS_M, 0.34)
					lean = _sdf_tangent(a_bytes, out_size, px, py, 1, sign_f)
				else:
					var across_f := wx * perp.x + wz * perp.y
					lean = dir * _stripe_wave(across_f, FAIRWAY_PASS_M, 0.34)

			rg[i2] = clampi(int(round((lean.x * 0.5 + 0.5) * 255.0)), 0, 255)
			rg[i2 + 1] = clampi(int(round((lean.y * 0.5 + 0.5) * 255.0)), 0, 255)

	return Image.create_from_data(out_size, out_size, false, Image.FORMAT_RG8, rg)


static func bake_multi_hole_from_sdf_images(img_a: Image, img_b: Image, bounds: Vector4, holes: Array, out_size: int = DEFAULT_SIZE) -> Image:
	if img_a == null or img_b == null or out_size < 2:
		return null

	var seg_ax := PackedFloat32Array()
	var seg_az := PackedFloat32Array()
	var seg_abx := PackedFloat32Array()
	var seg_abz := PackedFloat32Array()
	var seg_inv_len_sq := PackedFloat32Array()
	var seg_tanx := PackedFloat32Array()
	var seg_tanz := PackedFloat32Array()
	var seg_perpx := PackedFloat32Array()
	var seg_perpz := PackedFloat32Array()
	var seg_gdirx := PackedFloat32Array()
	var seg_gdirz := PackedFloat32Array()
	var seg_gperpx := PackedFloat32Array()
	var seg_gperpz := PackedFloat32Array()

	var c25 := cos(0.436)
	var s25 := sin(0.436)

	for entry in holes:
		var pts := _extract_hole_points(entry)
		if pts.size() < 2:
			continue
		for i in range(pts.size() - 1):
			var p0 := pts[i]
			var p1 := pts[i + 1]
			var ab := p1 - p0
			var len_sq := ab.length_squared()
			if len_sq < 0.01:
				continue
			var inv_len := 1.0 / sqrt(len_sq)
			var tx := ab.x * inv_len
			var tz := ab.y * inv_len
			var gx := tx * c25 - tz * s25
			var gz := tx * s25 + tz * c25
			seg_ax.append(p0.x)
			seg_az.append(p0.y)
			seg_abx.append(ab.x)
			seg_abz.append(ab.y)
			seg_inv_len_sq.append(1.0 / len_sq)
			seg_tanx.append(tx)
			seg_tanz.append(tz)
			seg_perpx.append(-tz)
			seg_perpz.append(tx)
			seg_gdirx.append(gx)
			seg_gdirz.append(gz)
			seg_gperpx.append(-gz)
			seg_gperpz.append(gx)

	var seg_count := seg_ax.size()
	if seg_count == 0:
		return bake_from_sdf_images(img_a, img_b, bounds, Vector2(0.0, -1.0), out_size)

	var a_src := img_a.duplicate() as Image
	var b_src := img_b.duplicate() as Image
	if a_src.get_format() != Image.FORMAT_RGBA8:
		a_src.convert(Image.FORMAT_RGBA8)
	if b_src.get_format() != Image.FORMAT_RGBA8:
		b_src.convert(Image.FORMAT_RGBA8)
	if a_src.get_width() != out_size or a_src.get_height() != out_size:
		a_src.resize(out_size, out_size, Image.INTERPOLATE_BILINEAR)
	if b_src.get_width() != out_size or b_src.get_height() != out_size:
		b_src.resize(out_size, out_size, Image.INTERPOLATE_BILINEAR)

	var min_x := bounds.x
	var min_z := bounds.y
	var world_w := bounds.z
	var world_d := bounds.w
	var inv_n := 1.0 / float(maxi(out_size - 1, 1))

	var a_bytes := a_src.get_data()
	var b_bytes := b_src.get_data()
	var rg := PackedByteArray()
	rg.resize(out_size * out_size * 2)

	var seg_d2 := PackedFloat32Array()
	seg_d2.resize(seg_count)
	var tile_segs := PackedInt32Array()
	var tile_px := maxi(out_size >> 5, 4)

	var ty0 := 0
	while ty0 < out_size:
		var ty1 := mini(ty0 + tile_px, out_size)
		var tx0 := 0
		while tx0 < out_size:
			var tx1 := mini(tx0 + tile_px, out_size)
			var tile_ready := false
			for py in range(ty0, ty1):
				var wz := min_z + (float(py) * inv_n) * world_d
				var row := py * out_size
				for px in range(tx0, tx1):
					var i4 := (row + px) * 4
					var i2 := (row + px) * 2

					var d_bunker := (float(a_bytes[i4 + 2]) / 255.0 - 0.5) * 8.0
					if d_bunker > 0.0:
						rg[i2] = 128
						rg[i2 + 1] = 128
						continue

					var d_green := (float(a_bytes[i4]) / 255.0 - 0.5) * 12.0
					var d_fairway := (float(a_bytes[i4 + 1]) / 255.0 - 0.5) * 12.0
					var d_tee := (float(b_bytes[i4 + 2]) / 255.0 - 0.5) * 8.0

					if d_green <= -0.46 and d_tee <= -0.15 and d_fairway <= -1.85:
						rg[i2] = 128
						rg[i2 + 1] = 128
						continue

					var lean := Vector2.ZERO
					var mode := 0
					if d_green > -0.46:
						if d_green < GREEN_PASS_M:
							lean = _sdf_tangent(a_bytes, out_size, px, py, 0, -1.0 if d_green < 0.0 else 1.0)
						else:
							mode = 1
					elif d_tee > -0.15:
						if d_tee < TEE_PASS_M * 0.9:
							# Crisp perimeter pass around tees (0..0.9 m)
							lean = _sdf_tangent(b_bytes, out_size, px, py, 2, -1.0 if d_tee < 0.0 else 1.0)
						else:
							mode = 2
					elif d_fairway > -1.85:
						if d_fairway < FAIRWAY_PASS_M * 2.0:
							# 2-pass contour collar ring around fairways (0..3.2 m)
							var sign_f := -1.0 if d_fairway < 0.0 else _stripe_wave(d_fairway, FAIRWAY_PASS_M, 0.34)
							lean = _sdf_tangent(a_bytes, out_size, px, py, 1, sign_f)
						else:
							mode = 3

					if mode != 0:
						if not tile_ready:
							tile_segs.clear()
							if seg_count <= 2:
								for si in range(seg_count):
									tile_segs.append(si)
							else:
								var tw := float(tx1 - tx0) * inv_n * world_w
								var td := float(ty1 - ty0) * inv_n * world_d
								var tcx := min_x + (float(tx0) + float(tx1 - 1)) * 0.5 * inv_n * world_w
								var tcz := min_z + (float(ty0) + float(ty1 - 1)) * 0.5 * inv_n * world_d
								var tile_r := 0.5 * sqrt(tw * tw + td * td)
								var min_d2 := 1.0e30
								for si in range(seg_count):
									var dx0 := tcx - seg_ax[si]
									var dz0 := tcz - seg_az[si]
									var abx := seg_abx[si]
									var abz := seg_abz[si]
									var t := clampf((dx0 * abx + dz0 * abz) * seg_inv_len_sq[si], 0.0, 1.0)
									var cx := dx0 - abx * t
									var cz := dz0 - abz * t
									var d2 := cx * cx + cz * cz
									seg_d2[si] = d2
									if d2 < min_d2:
										min_d2 = d2
								var cutoff := sqrt(min_d2) + 2.0 * tile_r + 0.05
								var cutoff_sq := cutoff * cutoff
								for si in range(seg_count):
									if seg_d2[si] <= cutoff_sq:
										tile_segs.append(si)
								if tile_segs.is_empty():
									tile_segs.append(0)
							tile_ready = true

						var wx := min_x + (float(px) * inv_n) * world_w
						var best_si := tile_segs[0]
						var best_d2 := 1.0e30
						var best_lat := 0.0
						for si in tile_segs:
							var dx0 := wx - seg_ax[si]
							var dz0 := wz - seg_az[si]
							var abx := seg_abx[si]
							var abz := seg_abz[si]
							var t := clampf((dx0 * abx + dz0 * abz) * seg_inv_len_sq[si], 0.0, 1.0)
							var cx := dx0 - abx * t
							var cz := dz0 - abz * t
							var d2 := cx * cx + cz * cz
							if d2 < best_d2:
								best_d2 = d2
								best_si = si
								best_lat = cx * seg_perpx[si] + cz * seg_perpz[si]

						if mode == 1:
							var across_g := wx * seg_gperpx[best_si] + wz * seg_gperpz[best_si]
							var sg := _stripe_wave(across_g, GREEN_PASS_M, 0.14)
							lean = Vector2(seg_gdirx[best_si] * sg, seg_gdirz[best_si] * sg)
						elif mode == 2:
							var st := _stripe_wave(best_lat, TEE_PASS_M, 0.34)
							lean = Vector2(seg_tanx[best_si] * st, seg_tanz[best_si] * st)
						else:
							var sf := _stripe_wave(best_lat, FAIRWAY_PASS_M, 0.34)
							lean = Vector2(seg_tanx[best_si] * sf, seg_tanz[best_si] * sf)

					rg[i2] = clampi(int(round((lean.x * 0.5 + 0.5) * 255.0)), 0, 255)
					rg[i2 + 1] = clampi(int(round((lean.y * 0.5 + 0.5) * 255.0)), 0, 255)
			tx0 = tx1
		ty0 = ty1

	return Image.create_from_data(out_size, out_size, false, Image.FORMAT_RG8, rg)


static func _extract_hole_points(entry: Variant) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if entry is PackedVector2Array:
		var src := entry as PackedVector2Array
		for pt in src:
			if pts.is_empty() or pts[pts.size() - 1].distance_squared_to(pt) > 0.25:
				pts.append(pt)
		return pts
	var raw_arr = null
	if entry is Array:
		raw_arr = entry
	elif entry is Dictionary:
		var d := entry as Dictionary
		raw_arr = d.get("path", d.get("Hole Path", d.get("HolePath", [])))
	if raw_arr is Array:
		for item in raw_arr:
			var pt := Vector2.ZERO
			var ok := false
			if item is Vector2:
				pt = item
				ok = true
			elif item is Vector3:
				var v3 := item as Vector3
				pt = Vector2(v3.x, v3.z)
				ok = true
			elif item is Array and (item as Array).size() >= 2:
				var a := item as Array
				pt = Vector2(float(a[0]), float(a[1]))
				ok = true
			if ok and (pts.is_empty() or pts[pts.size() - 1].distance_squared_to(pt) > 0.25):
				pts.append(pt)
	return pts


static func _stripe_wave(coord_m: float, pass_w: float, softness: float) -> float:
	var s := sin((coord_m / maxf(pass_w, 0.2)) * PI)
	var t := clampf(absf(s) / maxf(softness, 0.05), 0.0, 1.0)
	var sm := t * t * (3.0 - 2.0 * t)
	return sm if s >= 0.0 else -sm


static func _sdf_tangent(rgba: PackedByteArray, sz: int, px: int, py: int, ch: int, sign_mul: float) -> Vector2:
	var xl := maxi(px - 2, 0)
	var xr := mini(px + 2, sz - 1)
	var yd := maxi(py - 2, 0)
	var yu := mini(py + 2, sz - 1)
	var gx := float(rgba[(py * sz + xr) * 4 + ch]) - float(rgba[(py * sz + xl) * 4 + ch])
	var gz := float(rgba[(yu * sz + px) * 4 + ch]) - float(rgba[(yd * sz + px) * 4 + ch])
	var g := Vector2(gx, gz)
	if g.length_squared() < 0.01:
		return Vector2(0.0, sign_mul)
	g = g.normalized()
	return Vector2(-g.y, g.x) * sign_mul


static func _read_all_hole_paths(base_dir: String) -> Array:
	var holes: Array = []
	var json_path := ProjectSettings.globalize_path(base_dir.path_join("course.json"))
	if not FileAccess.file_exists(json_path):
		return holes
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if not (parsed is Dictionary):
		return holes
	var hi = (parsed as Dictionary).get("Hole Info", {})
	if not (hi is Dictionary) or (hi as Dictionary).is_empty():
		return holes
	var hi_dict := hi as Dictionary
	var keys := hi_dict.keys()
	keys.sort()
	for hk in keys:
		var h = hi_dict[hk]
		if not (h is Dictionary):
			continue
		var h_dict := h as Dictionary
		var pts := _extract_hole_points(h_dict.get("Hole Path", h_dict.get("HolePath", [])))
		if pts.size() < 2:
			var has_tee := false
			var tee_pt := Vector2.ZERO
			var raw_tees = h_dict.get("Tee Boxes", h_dict.get("TeeBoxes", {}))
			if raw_tees is Dictionary and not (raw_tees as Dictionary).is_empty():
				var tees_dict := raw_tees as Dictionary
				for tk in ["Blue", "Black", "Gold", "White", "Red"]:
					if tees_dict.has(tk):
						var tv = tees_dict[tk]
						if tv is Array and (tv as Array).size() >= 2:
							var ta := tv as Array
							tee_pt = Vector2(float(ta[0]), float(ta[1]))
							has_tee = true
							break
				if not has_tee:
					for tk in tees_dict.keys():
						var tv = tees_dict[tk]
						if tv is Array and (tv as Array).size() >= 2:
							var ta := tv as Array
							tee_pt = Vector2(float(ta[0]), float(ta[1]))
							has_tee = true
							break
			var has_pin := false
			var pin_pt := Vector2.ZERO
			var raw_hl = h_dict.get("Hole Location", h_dict.get("HoleLocation", []))
			if raw_hl is Array and (raw_hl as Array).size() >= 2:
				var ha := raw_hl as Array
				pin_pt = Vector2(float(ha[0]), float(ha[1]))
				has_pin = true
			var fallback := PackedVector2Array()
			if has_tee:
				fallback.append(tee_pt)
			if pts.size() == 1:
				if fallback.is_empty() or fallback[fallback.size() - 1].distance_squared_to(pts[0]) > 0.25:
					fallback.append(pts[0])
			if has_pin:
				if fallback.is_empty() or fallback[fallback.size() - 1].distance_squared_to(pin_pt) > 0.25:
					fallback.append(pin_pt)
			pts = fallback
		if pts.size() >= 2:
			holes.append(pts)
	return holes


static func _read_hole1_direction(base_dir: String) -> Vector2:
	var json_path := ProjectSettings.globalize_path(base_dir.path_join("course.json"))
	if not FileAccess.file_exists(json_path):
		return Vector2(0.0, -1.0)
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_path))
	if not (parsed is Dictionary):
		return Vector2(0.0, -1.0)
	var hi = parsed.get("Hole Info", {})
	if not (hi is Dictionary) or hi.is_empty():
		return Vector2(0.0, -1.0)
	var h1 = hi.get("Hole 01", hi.get("Hole 1", hi.get("1", hi.values()[0])))
	if not (h1 is Dictionary):
		return Vector2(0.0, -1.0)
	var hp = h1.get("Hole Path", [])
	if hp is Array and hp.size() >= 2:
		var p0 = hp[0]
		var p1 = hp[1]
		if p0 is Array and p0.size() >= 2 and p1 is Array and p1.size() >= 2:
			var v := Vector2(float(p1[0]) - float(p0[0]), float(p1[1]) - float(p0[1]))
			if v.length_squared() > 1.0:
				return v.normalized()
	return Vector2(0.0, -1.0)
