extends RefCounted
class_name UltraTreeMeshLibrary

## UltraTreeMeshLibrary
## Procedurally generates photorealistic skeletal-branch + high-resolution needle-fan /
## leaf-sprig 3D tree archetypes exclusively for Ultra Graphics Mode (modeled on the
## 6:25-6:40 GSPro 4.0 Silvertip forest reference):
##   - Flared roots sinking below ground (zero floating cylinders or grey rock rings)
##   - Visible curved woody trunks, primary/secondary branches & bare lower pine dead stubs
##   - Crisp 512x512 procedural pine needle fans & airy deciduous leaf sprigs (zero blobs)
##   - ~1,100-1,500 tris/tree (half the triangle bloat of legacy Shapespark meshes!)
##   - Surface 0 = "trunk" (`trunk_ultra.gdshader`), Surface 1 = "leaves" (`foliage_ultra.gdshader`)
## Low, Medium, and High graphics modes never invoke this library and remain 100% untouched.

const TRUNK_SHADER_PATH := "res://Courses/Environments/shaders/trunk_ultra.gdshader"
const FOLIAGE_SHADER_PATH := "res://Courses/Environments/shaders/foliage_ultra.gdshader"
const PINE_BARK_ALBEDO_PATH := "res://addons/shapespark-low-poly-exterior-plants/textures/pine-bark.jpg"
const OAK_BARK_ALBEDO_PATH := "res://Courses/Environments/tree-bark/albedo.png"
const ASPEN_BARK_ALBEDO_PATH := "res://addons/shapespark-low-poly-exterior-plants/textures/birch-bark.jpg"
const BARK_NORMAL_PATH := "res://Courses/Environments/tree-bark/normal.png"
const BARK_HEIGHT_PATH := "res://Courses/Environments/tree-bark/height.png"
const BARK_ROUGHNESS_PATH := "res://Courses/Environments/tree-bark/roughness.png"

static var _pine_bough_tex: ImageTexture = null
static var _broadleaf_sprig_tex: ImageTexture = null
static var _bush_fern_tex: ImageTexture = null
static var _cached_tree_meshes: Dictionary = {}
static var _cached_bush_mesh: ArrayMesh = null


static func get_ultra_tree_mesh_for_chunk(chunk_name: String, orig_mesh: Mesh, chunk_idx: int) -> ArrayMesh:
	var target_h := 10.5
	if orig_mesh != null:
		var aabb := orig_mesh.get_aabb()
		if aabb.size.y > 2.5 and aabb.size.y < 32.0:
			target_h = aabb.size.y
	# Quantize height to nearest 1.5m bucket so chunks share cached GPU meshes cleanly
	var h_bucket := clampf(snappedf(target_h, 1.5), 6.0, 22.0)

	var lname := chunk_name.to_lower()
	var species := "conifer_pine"
	if lname.contains("willow"):
		species = "willow"
	elif lname.contains("birch") or lname.contains("aspen"):
		species = "aspen_birch"
	elif lname.contains("pine") or lname.contains("spruce") or lname.contains("fir") or lname.contains("conifer"):
		species = "conifer_pine" if (chunk_idx % 2 == 0) else "conifer_spruce"
	else:
		# Rich Silvertip-style mixed alpine forest: 50% conifers + 50% airy hardwoods/aspens
		var palette := [
			"conifer_pine",
			"broadleaf_oak",
			"conifer_spruce",
			"aspen_birch",
			"conifer_pine",
			"woodland_multistem",
		]
		var h_idx := absi(chunk_name.hash() + chunk_idx * 7) % palette.size()
		species = palette[h_idx]

	var cache_key := "%s_%.1f" % [species, h_bucket]
	if _cached_tree_meshes.has(cache_key):
		return _cached_tree_meshes[cache_key]

	var mesh := _build_tree_archetype(species, h_bucket, absi(cache_key.hash()) + 1337)
	_cached_tree_meshes[cache_key] = mesh
	return mesh


static func get_ultra_bush_mesh(orig_mesh: Mesh) -> ArrayMesh:
	if _cached_bush_mesh != null:
		return _cached_bush_mesh
	var target_h := 1.25
	if orig_mesh != null:
		var aabb := orig_mesh.get_aabb()
		if aabb.size.y > 0.35 and aabb.size.y < 4.5:
			target_h = aabb.size.y
	_cached_bush_mesh = _build_woodland_fern_shrub_mesh(target_h)
	return _cached_bush_mesh


# ============================================================================
# 1. PROCEDURAL HIGH-RES BOTANICAL TEXTURES (512x512 RGBA8, Mipmapped)
# ============================================================================

static func _get_pine_bough_texture() -> ImageTexture:
	if _pine_bough_tex != null:
		return _pine_bough_tex
	var sz := 512
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.14, 0.24, 0.11, 0.0))

	var rng := RandomNumberGenerator.new()
	rng.seed = 625640

	# Central woody stem + 4 forked sub-twigs radiating outward from bottom-center (256, 495)
	var branches: Array = []
	branches.append({"p0": Vector2(256, 495), "p1": Vector2(256, 48), "w": 6.5})
	branches.append({"p0": Vector2(256, 415), "p1": Vector2(82, 235), "w": 4.8})
	branches.append({"p0": Vector2(256, 405), "p1": Vector2(432, 225), "w": 4.8})
	branches.append({"p0": Vector2(256, 300), "p1": Vector2(104, 130), "w": 4.0})
	branches.append({"p0": Vector2(256, 290), "p1": Vector2(408, 122), "w": 4.0})
	branches.append({"p0": Vector2(256, 195), "p1": Vector2(165, 65), "w": 3.2})
	branches.append({"p0": Vector2(256, 190), "p1": Vector2(348, 62), "w": 3.2})
	# Secondary forks
	branches.append({"p0": Vector2(162, 318), "p1": Vector2(58, 305), "w": 2.8})
	branches.append({"p0": Vector2(350, 308), "p1": Vector2(455, 295), "w": 2.8})
	branches.append({"p0": Vector2(182, 214), "p1": Vector2(68, 185), "w": 2.6})
	branches.append({"p0": Vector2(330, 206), "p1": Vector2(444, 178), "w": 2.6})

	# Pass 1: Draw lush layered pine needle fans along every twig (rich conifer volume + crisp sky gaps!)
	for b in branches:
		var p0: Vector2 = b["p0"]
		var p1: Vector2 = b["p1"]
		var dir := (p1 - p0).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var blen := p0.distance_to(p1)
		var needle_count := int(blen * 1.15)
		for ni in range(needle_count):
			var t := float(ni) / float(maxi(needle_count - 1, 1))
			if t < 0.06:
				continue
			var base := p0.lerp(p1, t)
			for side: float in [-1.0, 1.0]:
				var spread := rng.randf_range(0.28, 0.98)
				var n_dir: Vector2 = (dir * cos(spread) + perp * (side * sin(spread))).normalized()
				var n_len := rng.randf_range(40.0, 82.0) * lerpf(1.12, 0.68, t)
				var tip: Vector2 = base + n_dir * n_len
				var shade := rng.randf_range(0.80, 1.15)
				var base_col := Color(0.09 * shade, 0.17 * shade, 0.07 * shade, 1.0)
				var tip_col := Color(0.18 * shade, 0.30 * shade, 0.12 * shade, 1.0)
				_draw_tapered_stroke(img, base, tip, 2.8, 1.0, base_col, tip_col)

	# Pass 2: Draw warm reddish-brown woody twigs on top of needle roots for authentic botanical structure
	for b in branches:
		_draw_tapered_stroke(
			img, b["p0"], b["p1"], float(b["w"]), float(b["w"]) * 0.35,
			Color(0.26, 0.18, 0.12, 1.0), Color(0.36, 0.26, 0.17, 1.0)
		)

	# Pass 3: Foreground sunlit pine needles overlapping twigs for dense 3D bough volume
	for b in branches:
		var p0: Vector2 = b["p0"]
		var p1: Vector2 = b["p1"]
		var dir := (p1 - p0).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var blen := p0.distance_to(p1)
		var needle_count := int(blen * 0.55)
		for ni in range(needle_count):
			var t := float(ni) / float(maxi(needle_count - 1, 1))
			if t < 0.10:
				continue
			var base := p0.lerp(p1, t) + perp * rng.randf_range(-3.0, 3.0)
			var side := -1.0 if (ni % 2 == 0) else 1.0
			var spread := rng.randf_range(0.16, 0.78)
			var n_dir: Vector2 = (dir * cos(spread) + perp * (side * sin(spread))).normalized()
			var n_len := rng.randf_range(34.0, 68.0) * lerpf(1.05, 0.68, t)
			var shade := rng.randf_range(0.90, 1.18)
			_draw_tapered_stroke(
				img, base, base + n_dir * n_len, 2.5, 0.9,
				Color(0.13 * shade, 0.24 * shade, 0.10 * shade, 1.0),
				Color(0.22 * shade, 0.36 * shade, 0.15 * shade, 1.0)
			)

	img.generate_mipmaps()
	_pine_bough_tex = ImageTexture.create_from_image(img)
	return _pine_bough_tex


static func _get_broadleaf_sprig_texture() -> ImageTexture:
	if _broadleaf_sprig_tex != null:
		return _broadleaf_sprig_tex
	var sz := 512
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.18, 0.28, 0.10, 0.0))

	var rng := RandomNumberGenerator.new()
	rng.seed = 635640

	# Delicate branching deciduous twig skeleton
	var twigs: Array = [
		{"p0": Vector2(256, 495), "p1": Vector2(248, 60), "w": 4.2},
		{"p0": Vector2(253, 395), "p1": Vector2(72, 215), "w": 3.0},
		{"p0": Vector2(252, 385), "p1": Vector2(440, 205), "w": 3.0},
		{"p0": Vector2(251, 280), "p1": Vector2(96, 110), "w": 2.6},
		{"p0": Vector2(250, 270), "p1": Vector2(416, 105), "w": 2.6},
		{"p0": Vector2(165, 305), "p1": Vector2(56, 325), "w": 2.2},
		{"p0": Vector2(345, 295), "p1": Vector2(456, 315), "w": 2.2},
		{"p0": Vector2(178, 195), "p1": Vector2(68, 165), "w": 2.1},
		{"p0": Vector2(330, 190), "p1": Vector2(444, 158), "w": 2.1},
	]
	for tw in twigs:
		_draw_tapered_stroke(
			img, tw["p0"], tw["p1"], float(tw["w"]), 1.2,
			Color(0.22, 0.17, 0.12, 1.0), Color(0.28, 0.23, 0.15, 1.0)
		)

	# 175 full-bodied overlapping ovate/aspen leaves -> lush summer canopy with organic sky pockets!
	for tw in twigs:
		var p0: Vector2 = tw["p0"]
		var p1: Vector2 = tw["p1"]
		var dir := (p1 - p0).normalized()
		var blen := p0.distance_to(p1)
		var leaves_on_twig := maxi(14, int(blen / 11.0))
		for li in range(leaves_on_twig):
			var t := lerpf(0.14, 1.0, float(li) / float(maxi(leaves_on_twig - 1, 1)))
			var anchor := p0.lerp(p1, t) + Vector2(rng.randf_range(-28.0, 28.0), rng.randf_range(-28.0, 28.0))
			var ang := atan2(dir.y, dir.x) + rng.randf_range(-1.55, 1.55)
			var l_len := rng.randf_range(36.0, 62.0)
			var l_wid := l_len * rng.randf_range(0.56, 0.76)
			var sun_v := rng.randf_range(0.74, 1.24)
			var warm_shift := rng.randf_range(-0.04, 0.06)
			var leaf_col := Color(
				clampf((0.18 + warm_shift) * sun_v, 0.05, 0.85),
				clampf(0.31 * sun_v, 0.08, 0.88),
				clampf(0.11 * sun_v, 0.03, 0.65),
				1.0
			)
			_draw_ovate_leaf(img, anchor, ang, l_len, l_wid, leaf_col)

	img.generate_mipmaps()
	_broadleaf_sprig_tex = ImageTexture.create_from_image(img)
	return _broadleaf_sprig_tex


static func _draw_tapered_stroke(img: Image, p0: Vector2, p1: Vector2, w0: float, w1: float, c0: Color, c1: Color) -> void:
	var sz_x := img.get_width()
	var sz_y := img.get_height()
	var dist := p0.distance_to(p1)
	var steps := maxi(2, int(ceil(dist * 1.4)))
	for s in range(steps + 1):
		var t := float(s) / float(steps)
		var pt := p0.lerp(p1, t)
		var rad := lerpf(w0, w1, t)
		var col := c0.lerp(c1, t)
		var r_i := int(ceil(rad))
		var cx := int(round(pt.x))
		var cy := int(round(pt.y))
		for dy in range(-r_i, r_i + 1):
			var py := cy + dy
			if py < 0 or py >= sz_y:
				continue
			for dx in range(-r_i, r_i + 1):
				var px := cx + dx
				if px < 0 or px >= sz_x:
					continue
				var d := sqrt(float(dx * dx + dy * dy))
				if d <= rad:
					var edge_a := clampf((rad - d) * 1.35 + 0.35, 0.0, 1.0)
					var dst := img.get_pixel(px, py)
					if edge_a > dst.a * 0.5 or dst.a < 0.05:
						var out_a := maxf(dst.a, edge_a)
						var blend := edge_a if dst.a > 0.05 else 1.0
						var out_rgb := dst.lerp(col, blend)
						img.set_pixel(px, py, Color(out_rgb.r, out_rgb.g, out_rgb.b, out_a))


static func _draw_ovate_leaf(img: Image, center: Vector2, angle: float, length: float, width: float, col: Color) -> void:
	var sz_x := img.get_width()
	var sz_y := img.get_height()
	var ca := cos(angle)
	var sa := sin(angle)
	var half_l := length * 0.5
	var half_w := width * 0.5
	var bound := int(ceil(maxf(half_l, half_w))) + 2
	var cx := int(round(center.x))
	var cy := int(round(center.y))

	for dy in range(-bound, bound + 1):
		var py := cy + dy
		if py < 0 or py >= sz_y:
			continue
		for dx in range(-bound, bound + 1):
			var px := cx + dx
			if px < 0 or px >= sz_x:
				continue
			# Transform to leaf-local coordinates: lx along length (-1..1), ly across width (-1..1)
			var lx := (float(dx) * ca + float(dy) * sa) / maxf(half_l, 1.0)
			var ly := (-float(dx) * sa + float(dy) * ca) / maxf(half_w, 1.0)
			if lx < -1.0 or lx > 1.0:
				continue
			# Pointed botanical leaf profile (wider near base-mid, tapered tip)
			var u := (lx + 1.0) * 0.5 # 0 = stem base, 1 = pointed tip
			var profile := sin(pow(u, 0.78) * PI)
			var dist_edge := profile - absf(ly)
			if dist_edge > 0.0:
				var a := clampf(dist_edge * 5.0, 0.0, 1.0)
				# Subtle center midrib vein + tip highlight
				var midrib := 1.0 - smoothstep(0.0, 0.14, absf(ly))
				var tip_hi := lerpf(0.84, 1.14, u)
				var shaded := Color(
					clampf(col.r * tip_hi * (1.0 + midrib * 0.10), 0.0, 1.0),
					clampf(col.g * tip_hi * (1.0 + midrib * 0.12), 0.0, 1.0),
					clampf(col.b * tip_hi * (1.0 + midrib * 0.06), 0.0, 1.0),
					a
				)
				var dst := img.get_pixel(px, py)
				var out_a := maxf(dst.a, a)
				var mix_f := a if dst.a > 0.05 else 1.0
				var out_c := dst.lerp(shaded, mix_f)
				img.set_pixel(px, py, Color(out_c.r, out_c.g, out_c.b, out_a))


# ============================================================================
# 2. PROCEDURAL 3D TREE ARCHETYPES (Flared Trunk + Skeletal Limbs + Bough Cards)
# ============================================================================

static func _create_trunk_material(species: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(TRUNK_SHADER_PATH) as Shader
	var n_tex: Texture2D = load(BARK_NORMAL_PATH) as Texture2D if ResourceLoader.exists(BARK_NORMAL_PATH) else null
	var h_tex: Texture2D = load(BARK_HEIGHT_PATH) as Texture2D if ResourceLoader.exists(BARK_HEIGHT_PATH) else null
	var r_tex: Texture2D = load(BARK_ROUGHNESS_PATH) as Texture2D if ResourceLoader.exists(BARK_ROUGHNESS_PATH) else null
	if n_tex != null:
		mat.set_shader_parameter("tex_bark_normal", n_tex)
	if h_tex != null:
		mat.set_shader_parameter("tex_bark_height", h_tex)
	if r_tex != null:
		mat.set_shader_parameter("tex_bark_roughness", r_tex)

	if species == "aspen_birch":
		var a_tex: Texture2D = load(ASPEN_BARK_ALBEDO_PATH) as Texture2D if ResourceLoader.exists(ASPEN_BARK_ALBEDO_PATH) else (load(OAK_BARK_ALBEDO_PATH) as Texture2D if ResourceLoader.exists(OAK_BARK_ALBEDO_PATH) else null)
		if a_tex != null:
			mat.set_shader_parameter("tex_bark_albedo", a_tex)
		mat.set_shader_parameter("species_mode", 1)
		mat.set_shader_parameter("aspen_upper_col", Color(0.70, 0.67, 0.61)) # Weathered warm silver-ash aspen (GSPro 6:35 right)
		mat.set_shader_parameter("aspen_mottle_col", Color(0.32, 0.30, 0.27))
		mat.set_shader_parameter("fissure_tint", Color(0.15, 0.14, 0.12))
		mat.set_shader_parameter("bark_bump_depth", 1.25)
	elif species == "conifer_pine" or species == "conifer_spruce":
		var p_tex: Texture2D = load(PINE_BARK_ALBEDO_PATH) as Texture2D if ResourceLoader.exists(PINE_BARK_ALBEDO_PATH) else (load(OAK_BARK_ALBEDO_PATH) as Texture2D if ResourceLoader.exists(OAK_BARK_ALBEDO_PATH) else null)
		if p_tex != null:
			mat.set_shader_parameter("tex_bark_albedo", p_tex)
		mat.set_shader_parameter("species_mode", 0)
		mat.set_shader_parameter("bark_tint", Color(0.98, 0.91, 0.84)) # True photo-scanned weathered fir/pine umber (GSPro 6:35 left)
		mat.set_shader_parameter("fissure_tint", Color(0.14, 0.11, 0.08))
		mat.set_shader_parameter("bark_bump_depth", 1.45)
	else:
		var o_tex: Texture2D = load(OAK_BARK_ALBEDO_PATH) as Texture2D if ResourceLoader.exists(OAK_BARK_ALBEDO_PATH) else null
		if o_tex != null:
			mat.set_shader_parameter("tex_bark_albedo", o_tex)
		mat.set_shader_parameter("species_mode", 2)
		mat.set_shader_parameter("bark_tint", Color(0.84, 0.80, 0.74)) # Craggy weathered woodland hardwood/oak bark
		mat.set_shader_parameter("fissure_tint", Color(0.13, 0.12, 0.10))
		mat.set_shader_parameter("bark_bump_depth", 1.40)
	return mat


static func _create_foliage_material(species: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(FOLIAGE_SHADER_PATH) as Shader
	var is_conifer := species == "conifer_pine" or species == "conifer_spruce"
	mat.set_shader_parameter("texture_albedo", _get_pine_bough_texture() if is_conifer else _get_broadleaf_sprig_texture())
	mat.set_shader_parameter("is_conifer", 1.0 if is_conifer else 0.0)
	mat.set_shader_parameter("alpha_scissor_threshold", 0.43 if is_conifer else 0.42)
	if species == "conifer_spruce":
		mat.set_shader_parameter("albedo", Color(0.88, 0.93, 0.90, 1.0))
		mat.set_shader_parameter("backlight_color", Color(0.16, 0.27, 0.08))
		mat.set_shader_parameter("backlight_strength", 0.24)
	elif species == "conifer_pine":
		mat.set_shader_parameter("albedo", Color(0.94, 0.97, 0.92, 1.0))
		mat.set_shader_parameter("backlight_color", Color(0.19, 0.30, 0.09))
		mat.set_shader_parameter("backlight_strength", 0.26)
	elif species == "aspen_birch":
		mat.set_shader_parameter("albedo", Color(0.98, 1.00, 0.90, 1.0))
		mat.set_shader_parameter("backlight_color", Color(0.24, 0.36, 0.10))
		mat.set_shader_parameter("backlight_strength", 0.32)
	else:
		mat.set_shader_parameter("albedo", Color(0.95, 0.98, 0.91, 1.0))
		mat.set_shader_parameter("backlight_color", Color(0.21, 0.33, 0.09))
		mat.set_shader_parameter("backlight_strength", 0.28)
	return mat


static func _build_tree_archetype(species: String, total_h: float, seed_val: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val

	var st_wood := SurfaceTool.new()
	st_wood.begin(Mesh.PRIMITIVE_TRIANGLES)

	var st_leaf := SurfaceTool.new()
	st_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)

	if species == "conifer_pine" or species == "conifer_spruce":
		_build_conifer_tree(st_wood, st_leaf, total_h, species == "conifer_spruce", rng)
	elif species == "aspen_birch":
		_build_aspen_birch_tree(st_wood, st_leaf, total_h, rng)
	elif species == "woodland_multistem":
		_build_multistem_woodland_tree(st_wood, st_leaf, total_h, rng)
	elif species == "willow":
		_build_willow_tree(st_wood, st_leaf, total_h, rng)
	else:
		_build_broadleaf_oak_tree(st_wood, st_leaf, total_h, rng)

	st_wood.generate_tangents()
	st_leaf.generate_normals()

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_wood.commit_to_arrays())
	mesh.surface_set_name(0, "trunk")
	mesh.surface_set_material(0, _create_trunk_material(species))

	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_leaf.commit_to_arrays())
	mesh.surface_set_name(1, "leaves")
	mesh.surface_set_material(1, _create_foliage_material(species))

	return mesh


## Adds a curved, tapered woody limb or flared-root trunk tube to SurfaceTool
static func _add_tapered_tube(
	st: SurfaceTool,
	pts: Array[Vector3],
	radii: Array[float],
	sides: int,
	root_flare: bool = false,
	uv_y_start: float = 0.0
) -> void:
	if pts.size() < 2:
		return
	var rings: Array = []
	var cum_len := uv_y_start
	for i in range(pts.size()):
		if i > 0:
			cum_len += pts[i].distance_to(pts[i - 1])
		var tang: Vector3
		if i == 0:
			tang = (pts[1] - pts[0]).normalized()
		elif i == pts.size() - 1:
			tang = (pts[i] - pts[i - 1]).normalized()
		else:
			tang = (pts[i + 1] - pts[i - 1]).normalized()
		if tang.length_squared() < 0.001:
			tang = Vector3.UP
		var ref := Vector3.RIGHT if absf(tang.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
		var b1 := tang.cross(ref).normalized()
		var b2 := tang.cross(b1).normalized()
		var r: float = radii[i]
		var ring_pts: Array[Vector3] = []
		var ring_norms: Array[Vector3] = []
		for s in range(sides + 1):
			var ang := (float(s) / float(sides)) * TAU
			var radial_dir := (b1 * cos(ang) + b2 * sin(ang)).normalized()
			var local_r := r
			if root_flare and i <= 1:
				# Organic 5-lobe root buttress flare sinking into sloped turf (exact 6:35 base!)
				var lobe := 1.0 + 0.24 * sin(ang * 5.0 + 0.7) + 0.12 * cos(ang * 3.0)
				local_r *= lerpf(lobe, 1.0, float(i))
			var v := pts[i] + radial_dir * local_r
			ring_pts.append(v)
			ring_norms.append(radial_dir)
		rings.append({"pts": ring_pts, "norms": ring_norms, "v": cum_len})

	# Preserve real-world physical bark scale across thick flared trunks and slender limbs (seamless integer U wrap!)
	var base_circ: float = TAU * maxf(radii[0], 0.05)
	var u_wraps: float = maxf(1.0, round(base_circ / 0.95))
	var v_scale: float = 0.52

	for i in range(rings.size() - 1):
		var r0: Array = rings[i]["pts"]
		var r1: Array = rings[i + 1]["pts"]
		var n0: Array = rings[i]["norms"]
		var n1: Array = rings[i + 1]["norms"]
		var v0: float = float(rings[i]["v"]) * v_scale
		var v1: float = float(rings[i + 1]["v"]) * v_scale
		for s in range(sides):
			var u0 := (float(s) / float(sides)) * u_wraps
			var u1 := (float(s + 1) / float(sides)) * u_wraps
			var p00: Vector3 = r0[s]
			var p10: Vector3 = r0[s + 1]
			var p01: Vector3 = r1[s]
			var p11: Vector3 = r1[s + 1]
			var nm00: Vector3 = n0[s]
			var nm10: Vector3 = n0[s + 1]
			var nm01: Vector3 = n1[s]
			var nm11: Vector3 = n1[s + 1]

			st.set_normal(nm00); st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
			st.set_normal(nm01); st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
			st.set_normal(nm11); st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)

			st.set_normal(nm00); st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
			st.set_normal(nm11); st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
			st.set_normal(nm10); st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)


## Adds a curved, gently arched 2-segment botanical bough/sprig card (never flat planar billboards!)
static func _add_arched_bough_card(
	st: SurfaceTool,
	base: Vector3,
	dir: Vector3,
	up_hint: Vector3,
	length: float,
	width: float,
	droop: float,
	arch_fold: float = 0.14
) -> void:
	var fwd := dir.normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	var side := fwd.cross(up_hint)
	if side.length_squared() < 0.001:
		side = fwd.cross(Vector3.RIGHT)
	side = side.normalized()
	var up := side.cross(fwd).normalized()

	var mid := base + fwd * (length * 0.52) - Vector3.UP * (droop * 0.35) + up * (arch_fold * width * 0.4)
	var tip := base + fwd * length - Vector3.UP * droop
	var hw := width * 0.5

	# Slightly folded V-dihedral across width so bough reads 3D from both above and underneath
	var fold := -up * (width * arch_fold)

	var b_l := base - side * (hw * 0.65) + fold * 0.5
	var b_c := base
	var b_r := base + side * (hw * 0.65) + fold * 0.5

	var m_l := mid - side * hw + fold
	var m_c := mid
	var m_r := mid + side * hw + fold

	var t_l := tip - side * (hw * 0.52) + fold * 0.4
	var t_c := tip
	var t_r := tip + side * (hw * 0.52) + fold * 0.4

	# Left half (base -> mid -> tip)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(b_l)
	st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(m_l)
	st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(m_c)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(b_l)
	st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(m_c)
	st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(b_c)

	st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(m_l)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(t_l)
	st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(t_c)
	st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(m_l)
	st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(t_c)
	st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(m_c)

	# Right half (base -> mid -> tip)
	st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(b_c)
	st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(m_c)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m_r)
	st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(b_c)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m_r)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(b_r)

	st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(m_c)
	st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(t_c)
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(t_r)
	st.set_uv(Vector2(0.5, 0.5)); st.add_vertex(m_c)
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(t_r)
	st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(m_r)


static func _build_conifer_tree(st_wood: SurfaceTool, st_leaf: SurfaceTool, total_h: float, is_spruce: bool, rng: RandomNumberGenerator) -> void:
	var base_r := clampf(total_h * (0.026 if is_spruce else 0.031), 0.16, 0.44)
	var lean := Vector2(rng.randf_range(-0.18, 0.18), rng.randf_range(-0.18, 0.18))

	# 1. Flared-root gently swaying conifer trunk sinking 0.45m below ground
	var trunk_pts: Array[Vector3] = []
	var trunk_r: Array[float] = []
	var segs := 8
	for i in range(segs + 1):
		var t := float(i) / float(segs)
		var y := lerpf(-0.45, total_h * 0.94, t)
		var bend := sin(t * PI) * 0.12
		trunk_pts.append(Vector3(lean.x * t + bend, y, lean.y * t))
		var r := base_r * (1.72 if i == 0 else (1.18 if i == 1 else lerpf(1.0, 0.10, pow(t, 0.85))))
		trunk_r.append(maxf(r, 0.035))
	_add_tapered_tube(st_wood, trunk_pts, trunk_r, 8, true, 0.0)

	# 2. Bare weathered horizontal dead lower branch stubs (exact 6:35 foreground conifer detail!)
	var canopy_start := total_h * (0.16 if is_spruce else 0.25)
	var stub_count := 4 if is_spruce else 6
	for si in range(stub_count):
		var sy := lerpf(total_h * 0.09, canopy_start * 0.96, float(si) / float(maxi(stub_count, 1)))
		var ang := float(si) * 2.399 + rng.randf_range(-0.3, 0.3)
		var s_len := rng.randf_range(0.55, 1.35) * (total_h / 12.0)
		var s_origin := Vector3(lean.x * (sy / total_h), sy, lean.y * (sy / total_h))
		var s_dir := Vector3(cos(ang), rng.randf_range(-0.18, 0.08), sin(ang)).normalized()
		var s_mid := s_origin + s_dir * (s_len * 0.55) + Vector3(0.0, rng.randf_range(-0.08, 0.06), 0.0)
		var s_tip := s_origin + s_dir * s_len + Vector3(0.0, rng.randf_range(-0.14, 0.10), 0.0)
		_add_tapered_tube(st_wood, [s_origin, s_mid, s_tip], [0.042, 0.024, 0.008], 4, false, sy)

	# 3. Lush tiered horizontal / gently drooping bough whorls from canopy_start all the way to natural spire tip
	var whorl_count := 17 if is_spruce else 15
	var max_crown_r := total_h * (0.24 if is_spruce else 0.28)
	for wi in range(whorl_count):
		var wt := float(wi) / float(maxi(whorl_count - 1, 1))
		var wy := lerpf(canopy_start, total_h * 0.97, wt)
		# Natural conical taper with organic irregular bough reach (breaks robotic cone silhouette!)
		var env := pow(1.0 - wt * 0.86, 0.80) * (0.90 + 0.20 * sin(float(wi) * 1.9))
		var bough_len := max_crown_r * env
		var branches_in_whorl := 6 if wt < 0.60 else (5 if wt < 0.85 else 4)
		var base_ang := float(wi) * 1.18 + rng.randf_range(-0.2, 0.2)
		var trunk_pt := Vector3(lean.x * (wy / total_h), wy, lean.y * (wy / total_h))

		for bi in range(branches_in_whorl):
			var ang := base_ang + (float(bi) / float(branches_in_whorl)) * TAU + rng.randf_range(-0.20, 0.20)
			var bl := bough_len * rng.randf_range(0.86, 1.18)
			var pitch := lerpf(-0.15 if is_spruce else -0.06, 0.42, wt)
			var b_dir := Vector3(cos(ang), pitch, sin(ang)).normalized()

			# Visible interior woody branch limb on lower/mid whorls
			if wt < 0.68 and bi % 2 == 0:
				var limb_end := trunk_pt + b_dir * (bl * 0.62) - Vector3.UP * (bl * 0.08)
				_add_tapered_tube(st_wood, [trunk_pt, limb_end], [maxf(base_r * 0.24 * env, 0.022), 0.011], 4, false, wy)

			# Main wide feathery arched pine-needle bough fan
			var b_w := bl * rng.randf_range(0.95, 1.26)
			var droop := bl * (0.22 if is_spruce else 0.16) * (1.0 - wt * 0.68)
			_add_arched_bough_card(st_leaf, trunk_pt + b_dir * 0.04, b_dir, Vector3.UP, bl, b_w, droop, 0.16)

			# Angled cross-fan for thick volumetric evergreen fullness from every angle
			if wt < 0.88:
				var side_up := Vector3(-sin(ang) * 0.48, 0.88, cos(ang) * 0.48).normalized()
				_add_arched_bough_card(
					st_leaf,
					trunk_pt + b_dir * (bl * 0.14),
					(b_dir + Vector3(0.0, 0.12, 0.0)).normalized(),
					side_up,
					bl * 0.90,
					b_w * 0.88,
					droop * 0.72,
					0.13
				)

	# 4. Natural wispy conifer crown tuft (blends seamlessly into top whorl — no lollipop bulb!)
	var top_pt := Vector3(lean.x * 0.97, total_h * 0.95, lean.y * 0.97)
	var spire_h := total_h * 0.075
	for k in range(3):
		var a := float(k) * (TAU / 3.0)
		var up_dir := Vector3(cos(a) * 0.28, 0.96, sin(a) * 0.28).normalized()
		_add_arched_bough_card(st_leaf, top_pt, up_dir, Vector3(-sin(a), 0.0, cos(a)), spire_h, spire_h * 0.55, 0.0, 0.10)


static func _build_aspen_birch_tree(st_wood: SurfaceTool, st_leaf: SurfaceTool, total_h: float, rng: RandomNumberGenerator) -> void:
	var base_r := clampf(total_h * 0.020, 0.11, 0.28)
	var curve_x := rng.randf_range(-0.42, 0.42)
	var curve_z := rng.randf_range(-0.42, 0.42)

	# Slender gracefully curving silver-ash trunk (exact 6:35 right trunk!)
	var trunk_pts: Array[Vector3] = []
	var trunk_r: Array[float] = []
	for i in range(9):
		var t := float(i) / 8.0
		var y := lerpf(-0.40, total_h * 0.86, t)
		var s_bend := sin(t * PI) * 0.28
		trunk_pts.append(Vector3(curve_x * t + s_bend, y, curve_z * t))
		var r := base_r * (1.58 if i == 0 else (1.12 if i == 1 else lerpf(1.0, 0.14, pow(t, 0.82))))
		trunk_r.append(maxf(r, 0.025))
	_add_tapered_tube(st_wood, trunk_pts, trunk_r, 8, true, 0.0)

	# Ascending slender forked primary branches + airy olive-lime deciduous leaf clouds
	var limb_count := 10
	for li in range(limb_count):
		var lt := float(li) / float(limb_count - 1)
		var ly := lerpf(total_h * 0.34, total_h * 0.84, lt)
		var t_idx := clampf((ly + 0.4) / (total_h * 0.86 + 0.4), 0.0, 1.0)
		var origin := Vector3(curve_x * t_idx + sin(t_idx * PI) * 0.28, ly, curve_z * t_idx)
		var ang := float(li) * 2.399 + rng.randf_range(-0.25, 0.25)
		var reach := total_h * lerpf(0.24, 0.12, lt) * rng.randf_range(0.85, 1.18)
		var dir := Vector3(cos(ang) * 0.72, rng.randf_range(0.55, 0.85), sin(ang) * 0.72).normalized()
		var mid := origin + dir * (reach * 0.55)
		var tip := origin + dir * reach
		_add_tapered_tube(st_wood, [origin, mid, tip], [base_r * 0.32 * (1.0 - lt * 0.4), base_r * 0.18, 0.014], 5, false, ly)

		# Airy 3-card leaf sprig cluster at mid & tip of each branch (leaves sky visible through crown!)
		_add_leaf_cluster(st_leaf, mid + Vector3(0.0, 0.18, 0.0), reach * 0.56, 2, rng)
		_add_leaf_cluster(st_leaf, tip, reach * 0.68, 3, rng)

	# Crown apex cluster
	var crown_top: Vector3 = trunk_pts[trunk_pts.size() - 1]
	_add_leaf_cluster(st_leaf, crown_top + Vector3(0.0, total_h * 0.06, 0.0), total_h * 0.18, 4, rng)


static func _build_broadleaf_oak_tree(st_wood: SurfaceTool, st_leaf: SurfaceTool, total_h: float, rng: RandomNumberGenerator) -> void:
	var base_r := clampf(total_h * 0.032, 0.18, 0.46)
	var fork_y := total_h * 0.34

	# Sturdy flared lower trunk up to main scaffold fork
	var trunk_pts: Array[Vector3] = [
		Vector3(0.0, -0.45, 0.0),
		Vector3(0.03, fork_y * 0.22, -0.02),
		Vector3(0.08, fork_y * 0.62, 0.04),
		Vector3(0.04, fork_y, 0.02),
	]
	var trunk_r: Array[float] = [base_r * 1.72, base_r * 1.16, base_r * 0.92, base_r * 0.78]
	_add_tapered_tube(st_wood, trunk_pts, trunk_r, 8, true, 0.0)

	# 5 spreading gnarled primary limbs -> secondary forks -> airy layered deciduous crown lobes
	var fork_pt: Vector3 = trunk_pts[3]
	var prim_count := 5
	for pi in range(prim_count):
		var ang := (float(pi) / float(prim_count)) * TAU + rng.randf_range(-0.28, 0.28)
		var is_central := (pi == 0)
		var elev := rng.randf_range(0.78, 0.95) if is_central else rng.randf_range(0.45, 0.72)
		var horiz := sqrt(maxf(1.0 - elev * elev, 0.05))
		var p_dir := Vector3(cos(ang) * horiz, elev, sin(ang) * horiz).normalized()
		var p_len := total_h * (0.52 if is_central else rng.randf_range(0.40, 0.50))
		var p_mid := fork_pt + p_dir * (p_len * 0.52) + Vector3(rng.randf_range(-0.25, 0.25), 0.15, rng.randf_range(-0.25, 0.25))
		var p_tip := fork_pt + p_dir * p_len
		_add_tapered_tube(st_wood, [fork_pt, p_mid, p_tip], [base_r * 0.52, base_r * 0.30, base_r * 0.12], 5, false, fork_y)

		# 2 secondary branches per primary limb
		for si in range(2):
			var s_ang := ang + (0.65 if si == 0 else -0.65) + rng.randf_range(-0.2, 0.2)
			var s_dir := Vector3(cos(s_ang) * 0.78, rng.randf_range(0.32, 0.68), sin(s_ang) * 0.78).normalized()
			var s_len := p_len * rng.randf_range(0.44, 0.62)
			var s_base := p_mid if si == 0 else p_mid.lerp(p_tip, 0.55)
			var s_tip := s_base + s_dir * s_len
			_add_tapered_tube(st_wood, [s_base, s_tip], [base_r * 0.22, 0.025], 4, false, s_base.y)
			_add_leaf_cluster(st_leaf, s_tip, total_h * 0.20, 4, rng)

		_add_leaf_cluster(st_leaf, p_tip, total_h * 0.22, 4, rng)


static func _build_multistem_woodland_tree(st_wood: SurfaceTool, st_leaf: SurfaceTool, total_h: float, rng: RandomNumberGenerator) -> void:
	# 3 diverging multi-stem woodland trunks + crooked bare branch accent (exact 6:30 understory look!)
	var stem_count := 3
	for si in range(stem_count):
		var ang := (float(si) / float(stem_count)) * TAU + rng.randf_range(-0.35, 0.35)
		var sh := total_h * rng.randf_range(0.76, 1.02)
		var lean_r := total_h * rng.randf_range(0.10, 0.19)
		var sr := clampf(sh * 0.019, 0.09, 0.22)
		var pts: Array[Vector3] = []
		var rads: Array[float] = []
		for k in range(6):
			var t := float(k) / 5.0
			var y := lerpf(-0.40, sh * 0.84, t)
			var r_out := lean_r * pow(t, 0.85)
			pts.append(Vector3(cos(ang) * r_out, y, sin(ang) * r_out))
			rads.append(maxf(sr * (1.55 if k == 0 else lerpf(1.0, 0.16, t)), 0.022))
		_add_tapered_tube(st_wood, pts, rads, 6, true, 0.0)

		# 3 sub-limbs + airy leaf puffs per stem
		for bi in range(3):
			var b_origin: Vector3 = pts[3 + (bi % 2)]
			var bang := ang + rng.randf_range(-1.1, 1.1)
			var bdir := Vector3(cos(bang) * 0.72, rng.randf_range(0.45, 0.82), sin(bang) * 0.72).normalized()
			var blen := sh * rng.randf_range(0.20, 0.32)
			var btip := b_origin + bdir * blen
			_add_tapered_tube(st_wood, [b_origin, btip], [sr * 0.35, 0.014], 4, false, b_origin.y)
			_add_leaf_cluster(st_leaf, btip, sh * 0.21, 3, rng)
		_add_leaf_cluster(st_leaf, pts[pts.size() - 1], sh * 0.22, 3, rng)


static func _build_willow_tree(st_wood: SurfaceTool, st_leaf: SurfaceTool, total_h: float, rng: RandomNumberGenerator) -> void:
	_build_broadleaf_oak_tree(st_wood, st_leaf, total_h * 0.92, rng)
	# Add graceful weeping leafy curtain strands around perimeter
	var strand_count := 14
	for i in range(strand_count):
		var ang := (float(i) / float(strand_count)) * TAU + rng.randf_range(-0.18, 0.18)
		var rad := total_h * rng.randf_range(0.24, 0.38)
		var top_y := total_h * rng.randf_range(0.55, 0.76)
		var base := Vector3(cos(ang) * rad, top_y, sin(ang) * rad)
		var dir := Vector3(cos(ang) * 0.16, -0.98, sin(ang) * 0.16).normalized()
		_add_arched_bough_card(st_leaf, base, dir, Vector3(cos(ang), 0.0, sin(ang)), total_h * 0.44, total_h * 0.18, 0.0, 0.10)


static func _add_leaf_cluster(st_leaf: SurfaceTool, center: Vector3, radius: float, card_count: int, rng: RandomNumberGenerator) -> void:
	var n_cards := maxi(card_count + 2, 5)
	for i in range(n_cards):
		var a := (float(i) / float(n_cards)) * TAU + rng.randf_range(-0.35, 0.35)
		var pitch := rng.randf_range(-0.28, 0.62)
		var dir := Vector3(cos(a) * cos(pitch), sin(pitch), sin(a) * cos(pitch)).normalized()
		var offset := dir * (radius * rng.randf_range(-0.28, 0.10))
		var len_c := radius * rng.randf_range(1.25, 1.65)
		var wid_c := len_c * rng.randf_range(0.92, 1.20)
		var tilt_up := Vector3(-sin(a) * rng.randf_range(-0.55, 0.55), 0.85, cos(a) * rng.randf_range(-0.55, 0.55)).normalized()
		_add_arched_bough_card(st_leaf, center + offset, dir, tilt_up, len_c, wid_c, len_c * 0.14, 0.18)


static func _build_woodland_fern_shrub_mesh(height: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6301009
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fronds := 10
	for i in range(fronds):
		var a := (float(i) / float(fronds)) * TAU + rng.randf_range(-0.25, 0.25)
		var pitch := rng.randf_range(0.28, 0.72)
		var dir := Vector3(cos(a) * cos(pitch), sin(pitch), sin(a) * cos(pitch)).normalized()
		var f_len := height * rng.randf_range(0.85, 1.30)
		var f_wid := f_len * rng.randf_range(0.58, 0.82)
		_add_arched_bough_card(st, Vector3(cos(a) * 0.08, -0.05, sin(a) * 0.08), dir, Vector3.UP, f_len, f_wid, f_len * 0.26, 0.18)
	st.generate_normals()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	mesh.surface_set_name(0, "leaves")
	var mat := ShaderMaterial.new()
	mat.shader = load(FOLIAGE_SHADER_PATH) as Shader
	mat.set_shader_parameter("texture_albedo", _get_broadleaf_sprig_texture())
	mat.set_shader_parameter("is_conifer", 0.0)
	mat.set_shader_parameter("albedo", Color(0.82, 0.92, 0.74, 1.0))
	mat.set_shader_parameter("alpha_scissor_threshold", 0.38)
	mat.set_shader_parameter("wind_strength", 0.015)
	mesh.surface_set_material(0, mat)
	return mesh
