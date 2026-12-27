extends SceneTree
## Offline 16x16 Hemi-Octahedral Impostor Baker for Hyperreal v4 Trees.
## Reads res://UltraAssets/trees_v4/tree_manifest_v4.json, renders unique
## per-asset 2048x2048 (128px cell) impostor atlases from each v4 LOD0 GLB
## using the shared impostor_bake_capture.gdshader, performs neighbor-bleed
## edge dilation, and writes impostor metadata back to tree_manifest_v4.json.
##
## Run on a GPU-backed Godot window (SubViewport rendering requires GPU/Vulkan):
##   godot.exe --path . --script res://scripts/tools/bake_v4_impostors.gd -- --only id1,id2

const MANIFEST_V4_PATH := "res://UltraAssets/trees_v4/tree_manifest_v4.json"
const CAPTURE_SHADER := preload("res://scripts/tools/impostor_bake_capture.gdshader")
const IMPOSTOR_FRAMES := 16
const IMPOSTOR_CELL_PX := 128 # 16 * 128 = 2048x2048 (4x4 BC7 exact multiple)

var _only_ids: Dictionary = {}
var _use_lod := 0
var _tex_cache: Dictionary = {}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if args[i] == "--only" and i + 1 < args.size():
			for part in str(args[i + 1]).split(",", false):
				_only_ids[part.strip_edges()] = true
			i += 2
		elif args[i] == "--lod" and i + 1 < args.size():
			_use_lod = clampi(int(args[i + 1]), 0, 2)
			i += 2
		else:
			i += 1
	call_deferred("_run")


func _hemi_octahedron_dir(ix: int, iy: int, frames: int) -> Vector3:
	var f1 := float(maxi(frames - 1, 1))
	var cx := (float(ix) / f1) * 2.0 - 1.0
	var cz := (float(iy) / f1) * 2.0 - 1.0
	var ox := (cx - cz) * 0.5
	var oz := (cx + cz) * 0.5
	var oy := maxf(0.0, 1.0 - absf(ox) - absf(oz))
	return Vector3(ox, oy, oz).normalized()


func _load_tex(res_path: String) -> Texture2D:
	if res_path.is_empty():
		return null
	if _tex_cache.has(res_path):
		return _tex_cache[res_path] as Texture2D
	var tex: Texture2D = null
	if FileAccess.file_exists(res_path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	if tex == null and ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	_tex_cache[res_path] = tex
	return tex


func _extract_first_mesh(node: Node) -> ArrayMesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh is ArrayMesh:
		return ((node as MeshInstance3D).mesh as ArrayMesh).duplicate() as ArrayMesh
	for ch in node.get_children():
		var m := _extract_first_mesh(ch)
		if m != null:
			return m
	return null


func _load_glb_mesh(res_path: String) -> ArrayMesh:
	if res_path.is_empty() or not FileAccess.file_exists(res_path):
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(res_path), state) != OK:
		return null
	var gen := doc.generate_scene(state)
	if gen == null:
		return null
	var mesh := _extract_first_mesh(gen)
	gen.free()
	return mesh


func _dilate_rgba_bfs(img: Image, fallback_rgb: Color, max_rings: int = 8) -> void:
	## Fast neighbor-bleed dilation across transparent pixels using a frontier ring queue.
	## Eliminates bright/dark mipmap halos around conifer needles & fine birch twigs.
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var n := w * h
	var data := img.get_data()

	var solid := PackedByteArray()
	solid.resize(n)
	var frontier := PackedInt32Array()

	var r_sum := 0.0
	var g_sum := 0.0
	var b_sum := 0.0
	var s_cnt := 0

	for p in range(n):
		var o := p * 4
		if data[o + 3] >= 32:
			solid[p] = 1
			r_sum += float(data[o])
			g_sum += float(data[o + 1])
			b_sum += float(data[o + 2])
			s_cnt += 1

	# Seed initial frontier with transparent pixels touching at least one solid pixel
	for y in range(h):
		var row := y * w
		for x in range(w):
			var p := row + x
			if solid[p] == 1:
				continue
			if (x > 0 and solid[p - 1] == 1) or (x + 1 < w and solid[p + 1] == 1) or (y > 0 and solid[p - w] == 1) or (y + 1 < h and solid[p + w] == 1):
				solid[p] = 2
				frontier.append(p)

	var ring := 0
	while not frontier.is_empty() and ring < max_rings:
		var next_frontier := PackedInt32Array()
		var updates := PackedByteArray()
		updates.resize(frontier.size() * 3)
		for fi in range(frontier.size()):
			var p := frontier[fi]
			var x := p % w
			var y := p / w
			var rs := 0
			var gs := 0
			var bs := 0
			var c := 0
			if x > 0 and solid[p - 1] == 1:
				var o := (p - 1) * 4; rs += data[o]; gs += data[o + 1]; bs += data[o + 2]; c += 1
			if x + 1 < w and solid[p + 1] == 1:
				var o := (p + 1) * 4; rs += data[o]; gs += data[o + 1]; bs += data[o + 2]; c += 1
			if y > 0 and solid[p - w] == 1:
				var o := (p - w) * 4; rs += data[o]; gs += data[o + 1]; bs += data[o + 2]; c += 1
			if y + 1 < h and solid[p + w] == 1:
				var o := (p + w) * 4; rs += data[o]; gs += data[o + 1]; bs += data[o + 2]; c += 1
			if c > 0:
				updates[fi * 3] = int(rs / c)
				updates[fi * 3 + 1] = int(gs / c)
				updates[fi * 3 + 2] = int(bs / c)
		for fi in range(frontier.size()):
			var p := frontier[fi]
			var o := p * 4
			data[o] = updates[fi * 3]
			data[o + 1] = updates[fi * 3 + 1]
			data[o + 2] = updates[fi * 3 + 2]
			data[o + 3] = 0
			solid[p] = 1
		if ring + 1 < max_rings:
			for fi in range(frontier.size()):
				var p := frontier[fi]
				var x := p % w
				var y := p / w
				if x > 0 and solid[p - 1] == 0:
					solid[p - 1] = 2; next_frontier.append(p - 1)
				if x + 1 < w and solid[p + 1] == 0:
					solid[p + 1] = 2; next_frontier.append(p + 1)
				if y > 0 and solid[p - w] == 0:
					solid[p - w] = 2; next_frontier.append(p - w)
				if y + 1 < h and solid[p + w] == 0:
					solid[p + w] = 2; next_frontier.append(p + w)
		frontier = next_frontier
		ring += 1

	var br := int(round(r_sum / s_cnt)) if s_cnt > 0 else int(fallback_rgb.r * 255.0)
	var bg := int(round(g_sum / s_cnt)) if s_cnt > 0 else int(fallback_rgb.g * 255.0)
	var bb := int(round(b_sum / s_cnt)) if s_cnt > 0 else int(fallback_rgb.b * 255.0)
	for p in range(n):
		if solid[p] != 1:
			var o := p * 4
			data[o] = br; data[o + 1] = bg; data[o + 2] = bb; data[o + 3] = 0
	img.set_data(w, h, false, Image.FORMAT_RGBA8, data)


func _bake_asset_impostor(asset_id: String, spec: Dictionary) -> Dictionary:
	var lods: Dictionary = spec.get("lods", {})
	var mesh_path := str(lods.get("lod%d" % _use_lod, lods.get("lod0", "")))
	var mesh := _load_glb_mesh(mesh_path)
	if mesh == null:
		printerr("[BakeV4Imp] Missing mesh for %s: %s" % [asset_id, mesh_path])
		return {}

	var is_conifer := float(spec.get("is_conifer", 1.0)) > 0.5
	var fol_tex: Dictionary = spec.get("foliage_textures", {})
	var bark_tex: Dictionary = spec.get("bark_textures", {})
	var ft_arr: Array = spec.get("foliage_tint", [1.0, 1.0, 1.0])
	var bt_arr: Array = spec.get("bark_tint", [0.92, 0.90, 0.86])
	var fol_tint := Color(
		float(ft_arr[0]) if ft_arr.size() > 0 else 1.0,
		float(ft_arr[1]) if ft_arr.size() > 1 else 1.0,
		float(ft_arr[2]) if ft_arr.size() > 2 else 1.0,
		1.0
	)
	var bark_tint := Color(
		float(bt_arr[0]) if bt_arr.size() > 0 else 0.92,
		float(bt_arr[1]) if bt_arr.size() > 1 else 0.90,
		float(bt_arr[2]) if bt_arr.size() > 2 else 0.86,
		1.0
	)
	var f_alb := _load_tex(str(fol_tex.get("albedo", "")))
	var b_alb := _load_tex(str(bark_tex.get("albedo", "")))

	var aabb := mesh.get_aabb()
	var center := aabb.position + aabb.size * 0.5
	var radius := maxf(aabb.size.y, maxf(aabb.size.x, aabb.size.z)) * 0.54
	var cell_world := radius * 2.0
	var atlas_sz := IMPOSTOR_FRAMES * IMPOSTOR_CELL_PX

	var vp := SubViewport.new()
	vp.size = Vector2i(atlas_sz, atlas_sz)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	root.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(IMPOSTOR_FRAMES) * cell_world
	cam.near = 0.5
	cam.far = radius * 16.0
	cam.look_at_from_position(Vector3(0.0, 0.0, radius * 6.0), Vector3.ZERO, Vector3.UP)
	vp.add_child(cam)

	var cap_mesh := mesh.duplicate() as ArrayMesh
	var cap_mats: Array[ShaderMaterial] = []
	for s in range(cap_mesh.get_surface_count()):
		var s_name := str(cap_mesh.surface_get_name(s)).to_lower()
		var orig_mat := cap_mesh.surface_get_material(s)
		var mat_name := orig_mat.resource_name.to_lower() if orig_mat != null else ""
		var is_fol := s_name.contains("foliage") or s_name.contains("leaf") or s_name.contains("needle") or mat_name.contains("foliage") or mat_name.contains("leaf")
		var cm := ShaderMaterial.new()
		cm.shader = CAPTURE_SHADER
		cm.set_shader_parameter("is_foliage", is_fol)
		if is_fol:
			cm.set_shader_parameter("albedo", fol_tint)
			if f_alb != null:
				cm.set_shader_parameter("albedo_texture", f_alb)
			cm.set_shader_parameter("alpha_scissor_threshold", 0.36)
			cm.set_shader_parameter("out_roughness", 0.80 if is_conifer else 0.72)
			cm.set_shader_parameter("out_transmittance", 0.52 if is_conifer else 0.68)
		else:
			cm.set_shader_parameter("albedo", bark_tint)
			if b_alb != null:
				cm.set_shader_parameter("albedo_texture", b_alb)
			cm.set_shader_parameter("alpha_scissor_threshold", 0.0)
			cm.set_shader_parameter("out_roughness", 0.90)
			cm.set_shader_parameter("out_transmittance", 0.0)
		cap_mesh.surface_set_material(s, cm)
		cap_mats.append(cm)

	for iy in range(IMPOSTOR_FRAMES):
		for ix in range(IMPOSTOR_FRAMES):
			var d := _hemi_octahedron_dir(ix, iy, IMPOSTOR_FRAMES)
			var up_d := Vector3(0, 0, 1) if absf(d.y) > 0.999 else Vector3.UP
			var right := up_d.cross(d).normalized()
			var cam_up := d.cross(right).normalized()
			var rot_basis := Basis(right, cam_up, d).transposed()
			var cell_x := (float(ix) + 0.5 - float(IMPOSTOR_FRAMES) * 0.5) * cell_world
			var cell_y := (float(IMPOSTOR_FRAMES) * 0.5 - float(iy) - 0.5) * cell_world
			var mi := MeshInstance3D.new()
			mi.mesh = cap_mesh
			mi.transform = Transform3D(rot_basis, Vector3(cell_x, cell_y, 0.0) - rot_basis * center)
			vp.add_child(mi)

	var images: Array[Image] = []
	for pass_mode in [0, 1, 2]:
		for cm in cap_mats:
			cm.set_shader_parameter("output_mode", pass_mode)
		await process_frame
		await process_frame
		await process_frame
		var img := vp.get_texture().get_image()
		if img == null or img.is_empty():
			img = Image.create_empty(atlas_sz, atlas_sz, false, Image.FORMAT_RGBA8)
		elif img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		images.append(img)

	vp.queue_free()
	await process_frame

	_dilate_rgba_bfs(images[0], Color(0.11, 0.16, 0.08, 0.0), 8)
	_dilate_rgba_bfs(images[1], Color(0.5, 0.5, 1.0, 0.0), 8)
	_dilate_rgba_bfs(images[2], Color(0.84, 0.0, 0.72, 0.0), 6)

	var out_dir_res := mesh_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir_res))
	var alb_res := out_dir_res.path_join("impostor_albedo.png")
	var nrm_res := out_dir_res.path_join("impostor_normal.png")
	var rt_res := out_dir_res.path_join("impostor_rough_trans.png")
	var e0 := images[0].save_png(ProjectSettings.globalize_path(alb_res))
	var e1 := images[1].save_png(ProjectSettings.globalize_path(nrm_res))
	var e2 := images[2].save_png(ProjectSettings.globalize_path(rt_res))
	print("[BakeV4Imp] %s -> %dx%d (16x16), scale=%.2f, errs=%d,%d,%d" % [asset_id, atlas_sz, atlas_sz, radius, e0, e1, e2])

	return {
		"albedo": alb_res,
		"normal": nrm_res,
		"rough_trans": rt_res,
		"frames": IMPOSTOR_FRAMES,
		"cell_px": IMPOSTOR_CELL_PX,
		"atlas_px": atlas_sz,
		"scale": radius,
		"offset": [center.x, center.y, center.z],
	}


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	if not FileAccess.file_exists(MANIFEST_V4_PATH):
		printerr("[BakeV4Imp] Manifest not found: %s" % MANIFEST_V4_PATH)
		quit(1)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_V4_PATH))
	if not (parsed is Dictionary) or not (parsed.get("assets") is Dictionary):
		printerr("[BakeV4Imp] Invalid manifest JSON")
		quit(1)
		return

	var assets: Dictionary = parsed["assets"]
	var keys := assets.keys()
	keys.sort()
	var baked := 0
	for aid_v in keys:
		var aid := str(aid_v)
		if not _only_ids.is_empty() and not _only_ids.has(aid):
			continue
		var spec: Dictionary = assets[aid]
		var imp := await _bake_asset_impostor(aid, spec)
		if not imp.is_empty():
			spec["impostor"] = imp
			assets[aid] = spec
			baked += 1

	parsed["assets"] = assets
	parsed["impostor_grid"] = "%dx%d" % [IMPOSTOR_FRAMES, IMPOSTOR_FRAMES]
	parsed["impostor_atlas_px"] = IMPOSTOR_FRAMES * IMPOSTOR_CELL_PX
	var f := FileAccess.open(MANIFEST_V4_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(parsed, "\t"))
		f.close()
	print("[BakeV4Imp] Baked %d/%d v4 impostors in %.1fs" % [baked, keys.size(), float(Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)
