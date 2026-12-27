extends RefCounted
class_name UltraTreeMeshLibrary

## UltraTreeMeshLibrary (CosmoTreeGen-powered for High & Ultra Graphics Modes)
## Generates realistic multi-level branching 3D trees & bushes using the CosmoTreeGen
## addon (`addons/cosmo_tree_gen/`) with photo-scanned bark + photographic branchlet /
## lush conifer bough textures, baked ellipsoid canopy normals, and inner-canopy AO:
##   - High mode: balanced trunk segments & lush branchlet density (~1,500-2,400 tris/tree)
##     with `foliage_realistic.gdshader` + alpha-to-coverage edge smoothing.
##   - Ultra mode: higher trunk/branch detail, flared root systems, and ~1.6x-1.8x denser
##     layered foliage cards (~2,800-4,500 tris/tree) with `trunk_ultra.gdshader` +
##     `foliage_ultra.gdshader` + alpha-to-coverage + SSIL bounce lighting.
##   - Low & Medium modes never invoke this library and keep lightweight baseline meshes.

const COSMO_TREE_GEN_SCRIPT := preload("res://addons/cosmo_tree_gen/core/cosmo_tree_gen.gd")
const COSMO_TREE_BUILDER := preload("res://addons/cosmo_tree_gen/core/tree_builder.gd")
const COSMO_TRUNK_PARAMS := preload("res://addons/cosmo_tree_gen/resources/trunk_params.gd")
const COSMO_BRANCH_LEVEL := preload("res://addons/cosmo_tree_gen/resources/branch_level.gd")
const COSMO_FOLIAGE_PARAMS := preload("res://addons/cosmo_tree_gen/resources/foliage_params.gd")

const TRUNK_ULTRA_SHADER_PATH := "res://Courses/Environments/shaders/trunk_ultra.gdshader"
const FOLIAGE_ULTRA_SHADER_PATH := "res://Courses/Environments/shaders/foliage_ultra.gdshader"
const FOLIAGE_HIGH_SHADER_PATH := "res://Courses/Environments/shaders/foliage_realistic.gdshader"

const COSMO_BRANCHLET_01_PATH := "res://addons/cosmo_tree_gen/textures/branchlet_01.png"
const COSMO_BRANCHLET_03_PATH := "res://addons/cosmo_tree_gen/textures/branchlet_03.png"
const COSMO_BARK_PATH := "res://addons/cosmo_tree_gen/textures/bark.png"
const PINE_BOUGH_ALBEDO_PATH := "res://Courses/Environments/high/pine_bough_albedo.png"
const ULTRA_PINE_BOUGH_ALBEDO_PATH := "res://Courses/Environments/ultra/pine_bough_albedo_ultra.png"
const ULTRA_PINE_BOUGH_NORMAL_PATH := "res://Courses/Environments/ultra/pine_bough_normal_ultra.png"
const ULTRA_PINE_BOUGH_ROUGHNESS_PATH := "res://Courses/Environments/ultra/pine_bough_roughness_ultra.png"
const ULTRA_BRANCHLET_01_PATH := "res://Courses/Environments/ultra/branchlet_birch_ultra.png"
const ULTRA_BRANCHLET_01_NORMAL_PATH := "res://Courses/Environments/ultra/branchlet_birch_normal_ultra.png"
const ULTRA_BRANCHLET_01_ROUGHNESS_PATH := "res://Courses/Environments/ultra/branchlet_birch_roughness_ultra.png"
const ULTRA_BRANCHLET_03_PATH := "res://Courses/Environments/ultra/branchlet_oak_ultra.png"
const ULTRA_BRANCHLET_03_NORMAL_PATH := "res://Courses/Environments/ultra/branchlet_oak_normal_ultra.png"
const ULTRA_BRANCHLET_03_ROUGHNESS_PATH := "res://Courses/Environments/ultra/branchlet_oak_roughness_ultra.png"
const ULTRA_BRANCHLET_MAPLE_PATH := "res://Courses/Environments/ultra/branchlet_maple_ultra.png"
const ULTRA_BRANCHLET_MAPLE_NORMAL_PATH := "res://Courses/Environments/ultra/branchlet_maple_normal_ultra.png"
const ULTRA_BRANCHLET_MAPLE_ROUGHNESS_PATH := "res://Courses/Environments/ultra/branchlet_maple_roughness_ultra.png"
const ULTRA_LEAF_NORMAL_PATH := "res://Courses/Environments/tree-foliage/normal.png"
const ULTRA_LEAF_ROUGHNESS_PATH := "res://Courses/Environments/tree-foliage/roughness.png"

const PINE_BARK_ALBEDO_PATH := "res://Courses/Environments/high/bark_pine_albedo.png"
const PINE_BARK_NORMAL_PATH := "res://Courses/Environments/high/bark_pine_normal.png"
const PINE_BARK_HEIGHT_PATH := "res://Courses/Environments/high/bark_pine_height.png"
const PINE_BARK_ROUGHNESS_PATH := "res://Courses/Environments/high/bark_pine_roughness.png"

const OAK_BARK_ALBEDO_PATH := "res://Courses/Environments/high/bark_oak_albedo.png"
const OAK_BARK_NORMAL_PATH := "res://Courses/Environments/high/bark_oak_normal.png"
const OAK_BARK_HEIGHT_PATH := "res://Courses/Environments/high/bark_oak_height.png"
const OAK_BARK_ROUGHNESS_PATH := "res://Courses/Environments/high/bark_oak_roughness.png"

const BIRCH_BARK_ALBEDO_PATH := "res://Courses/Environments/high/bark_birch_albedo.png"
const BIRCH_BARK_NORMAL_PATH := "res://Courses/Environments/high/bark_birch_normal.png"
const BIRCH_BARK_HEIGHT_PATH := "res://Courses/Environments/high/bark_birch_height.png"
const BIRCH_BARK_ROUGHNESS_PATH := "res://Courses/Environments/high/bark_birch_roughness.png"

static var _pine_bough_tex: Texture2D = null
static var _branchlet_01_tex: Texture2D = null
static var _branchlet_03_tex: Texture2D = null
static var _ultra_pine_bough_tex: Texture2D = null
static var _ultra_pine_bough_normal_tex: Texture2D = null
static var _ultra_pine_bough_roughness_tex: Texture2D = null
static var _ultra_branchlet_01_tex: Texture2D = null
static var _ultra_branchlet_01_normal_tex: Texture2D = null
static var _ultra_branchlet_01_roughness_tex: Texture2D = null
static var _ultra_branchlet_03_tex: Texture2D = null
static var _ultra_branchlet_03_normal_tex: Texture2D = null
static var _ultra_branchlet_03_roughness_tex: Texture2D = null
static var _ultra_branchlet_maple_tex: Texture2D = null
static var _ultra_branchlet_maple_normal_tex: Texture2D = null
static var _ultra_branchlet_maple_roughness_tex: Texture2D = null
static var _ultra_leaf_normal_tex: Texture2D = null
static var _ultra_leaf_roughness_tex: Texture2D = null
static var _cached_tree_meshes: Dictionary = {}
static var _cached_bush_meshes: Dictionary = {}


static func get_ultra_tree_mesh_for_chunk(chunk_name: String, orig_mesh: Mesh, chunk_idx: int) -> ArrayMesh:
	return get_tree_mesh_for_chunk(chunk_name, orig_mesh, chunk_idx, "Ultra")


static func get_tree_mesh_for_chunk(chunk_name: String, orig_mesh: Mesh, chunk_idx: int, quality_tier: String = "Ultra") -> ArrayMesh:
	var is_ultra := (quality_tier == "Ultra")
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
	elif lname.contains("spruce") or lname.contains("fir"):
		species = "conifer_spruce"
	elif lname.contains("pine") or lname.contains("conifer"):
		species = "conifer_pine" if (chunk_idx % 3 != 2) else "conifer_spruce"
	elif lname.contains("maple") or lname.contains("autumn"):
		species = "broadleaf_maple" if is_ultra else "broadleaf_oak"
	elif lname.contains("oak") or lname.contains("broadleaf") or lname.contains("blossom"):
		if is_ultra:
			var bl_opts := ["broadleaf_oak", "broadleaf_maple", "woodland_multistem"]
			species = bl_opts[absi(chunk_idx) % bl_opts.size()]
		else:
			species = "broadleaf_oak" if (chunk_idx % 3 != 2) else "woodland_multistem"
	else:
		var palette := [
			"broadleaf_oak",
			"conifer_pine",
			"broadleaf_maple",
			"woodland_multistem",
			"conifer_spruce",
			"aspen_birch",
			"broadleaf_oak",
			"broadleaf_maple",
		] if is_ultra else [
			"broadleaf_oak",
			"conifer_pine",
			"woodland_multistem",
			"conifer_spruce",
			"aspen_birch",
			"broadleaf_oak",
		]
		var h_idx := absi(chunk_name.hash() + chunk_idx * 7) % palette.size()
		species = palette[h_idx]

	var tier_key := "ultra" if is_ultra else "high"
	# Quantize height to 3.0m buckets; Ultra uses 2 distinct silhouette seeds per species so neighboring chunks vary organically
	var h_q := clampf(snappedf(h_bucket, 3.0), 6.0, 21.0)
	var sil_var := (absi(chunk_idx) % 2) if is_ultra else 0
	var cache_key := "%s_%s_%.0f_v%d" % [tier_key, species, h_q, sil_var]
	if _cached_tree_meshes.has(cache_key):
		return _cached_tree_meshes[cache_key]

	var mesh := _build_cosmo_tree_archetype(species, h_bucket, absi(cache_key.hash()) + 1337 + sil_var * 7919, is_ultra)
	_cached_tree_meshes[cache_key] = mesh
	return mesh


static func get_ultra_bush_mesh(orig_mesh: Mesh, chunk_idx: int = 0) -> ArrayMesh:
	return get_bush_mesh(orig_mesh, chunk_idx, "Ultra")


static func get_bush_mesh(orig_mesh: Mesh, chunk_idx: int = 0, quality_tier: String = "Ultra") -> ArrayMesh:
	var is_ultra := (quality_tier == "Ultra")
	var target_h := 1.25
	if orig_mesh != null:
		var aabb := orig_mesh.get_aabb()
		if aabb.size.y > 0.35 and aabb.size.y < 4.5:
			target_h = aabb.size.y
	var h_bucket := clampf(snappedf(target_h, 0.35), 0.75, 2.6)
	var variant := absi(chunk_idx) % 3
	var tier_key := "ultra" if is_ultra else "high"
	var cache_key := "%s_bush_%d_%.2f" % [tier_key, variant, h_bucket]
	if _cached_bush_meshes.has(cache_key):
		return _cached_bush_meshes[cache_key]
	var mesh := _build_cosmo_bush(h_bucket, variant, is_ultra)
	_cached_bush_meshes[cache_key] = mesh
	return mesh


# ============================================================================
# 1. FOLIAGE TEXTURES (CosmoTreeGen photographic branchlets + lush conifer bough)
# ============================================================================

static func _get_branchlet_01_texture() -> Texture2D:
	if _branchlet_01_tex != null:
		return _branchlet_01_tex
	if ResourceLoader.exists(COSMO_BRANCHLET_01_PATH):
		_branchlet_01_tex = load(COSMO_BRANCHLET_01_PATH) as Texture2D
	if _branchlet_01_tex == null:
		var img := Image.load_from_file(ProjectSettings.globalize_path(COSMO_BRANCHLET_01_PATH))
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			_branchlet_01_tex = ImageTexture.create_from_image(img)
	return _branchlet_01_tex if _branchlet_01_tex != null else _get_pine_bough_texture()


static func _get_branchlet_03_texture() -> Texture2D:
	if _branchlet_03_tex != null:
		return _branchlet_03_tex
	if ResourceLoader.exists(COSMO_BRANCHLET_03_PATH):
		_branchlet_03_tex = load(COSMO_BRANCHLET_03_PATH) as Texture2D
	if _branchlet_03_tex == null:
		var img := Image.load_from_file(ProjectSettings.globalize_path(COSMO_BRANCHLET_03_PATH))
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			_branchlet_03_tex = ImageTexture.create_from_image(img)
	return _branchlet_03_tex if _branchlet_03_tex != null else _get_branchlet_01_texture()


static func _load_tex_safe(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var t := load(res_path) as Texture2D
		if t != null:
			return t
	var abs_p := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_p):
		var img := Image.load_from_file(abs_p)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


static func _get_ultra_branchlet_01_texture() -> Texture2D:
	if _ultra_branchlet_01_tex != null:
		return _ultra_branchlet_01_tex
	_ultra_branchlet_01_tex = _load_tex_safe(ULTRA_BRANCHLET_01_PATH)
	if _ultra_branchlet_01_tex != null:
		return _ultra_branchlet_01_tex
	return _get_branchlet_01_texture()


static func _get_ultra_branchlet_03_texture() -> Texture2D:
	if _ultra_branchlet_03_tex != null:
		return _ultra_branchlet_03_tex
	_ultra_branchlet_03_tex = _load_tex_safe(ULTRA_BRANCHLET_03_PATH)
	if _ultra_branchlet_03_tex != null:
		return _ultra_branchlet_03_tex
	return _get_branchlet_03_texture()


static func _get_ultra_branchlet_maple_texture() -> Texture2D:
	if _ultra_branchlet_maple_tex != null:
		return _ultra_branchlet_maple_tex
	_ultra_branchlet_maple_tex = _load_tex_safe(ULTRA_BRANCHLET_MAPLE_PATH)
	if _ultra_branchlet_maple_tex != null:
		return _ultra_branchlet_maple_tex
	return _get_ultra_branchlet_03_texture()


static func _get_ultra_pine_bough_texture() -> Texture2D:
	if _ultra_pine_bough_tex != null:
		return _ultra_pine_bough_tex
	_ultra_pine_bough_tex = _load_tex_safe(ULTRA_PINE_BOUGH_ALBEDO_PATH)
	if _ultra_pine_bough_tex != null:
		return _ultra_pine_bough_tex
	return _get_pine_bough_texture()


static func _get_ultra_foliage_normal_for_species(species: String) -> Texture2D:
	if species == "conifer_pine" or species == "conifer_spruce":
		if _ultra_pine_bough_normal_tex == null:
			_ultra_pine_bough_normal_tex = _load_tex_safe(ULTRA_PINE_BOUGH_NORMAL_PATH)
		return _ultra_pine_bough_normal_tex
	elif species == "broadleaf_maple" or species == "woodland_multistem" or species == "bush_maple":
		if _ultra_branchlet_maple_normal_tex == null:
			_ultra_branchlet_maple_normal_tex = _load_tex_safe(ULTRA_BRANCHLET_MAPLE_NORMAL_PATH)
		return _ultra_branchlet_maple_normal_tex if _ultra_branchlet_maple_normal_tex != null else _get_ultra_foliage_normal_for_species("broadleaf_oak")
	elif species == "broadleaf_oak" or species == "bush":
		if _ultra_branchlet_03_normal_tex == null:
			_ultra_branchlet_03_normal_tex = _load_tex_safe(ULTRA_BRANCHLET_03_NORMAL_PATH)
		return _ultra_branchlet_03_normal_tex
	else:
		if _ultra_branchlet_01_normal_tex == null:
			_ultra_branchlet_01_normal_tex = _load_tex_safe(ULTRA_BRANCHLET_01_NORMAL_PATH)
		return _ultra_branchlet_01_normal_tex


static func _get_ultra_foliage_roughness_for_species(species: String) -> Texture2D:
	if species == "conifer_pine" or species == "conifer_spruce":
		if _ultra_pine_bough_roughness_tex == null:
			_ultra_pine_bough_roughness_tex = _load_tex_safe(ULTRA_PINE_BOUGH_ROUGHNESS_PATH)
		return _ultra_pine_bough_roughness_tex
	elif species == "broadleaf_maple" or species == "woodland_multistem" or species == "bush_maple":
		if _ultra_branchlet_maple_roughness_tex == null:
			_ultra_branchlet_maple_roughness_tex = _load_tex_safe(ULTRA_BRANCHLET_MAPLE_ROUGHNESS_PATH)
		return _ultra_branchlet_maple_roughness_tex if _ultra_branchlet_maple_roughness_tex != null else _get_ultra_foliage_roughness_for_species("broadleaf_oak")
	elif species == "broadleaf_oak" or species == "bush":
		if _ultra_branchlet_03_roughness_tex == null:
			_ultra_branchlet_03_roughness_tex = _load_tex_safe(ULTRA_BRANCHLET_03_ROUGHNESS_PATH)
		return _ultra_branchlet_03_roughness_tex
	else:
		if _ultra_branchlet_01_roughness_tex == null:
			_ultra_branchlet_01_roughness_tex = _load_tex_safe(ULTRA_BRANCHLET_01_ROUGHNESS_PATH)
		return _ultra_branchlet_01_roughness_tex


## Loads the photorealistic botanical evergreen pine/spruce branchlet texture (768x1024 RGBA8)
## with crisp individual needles, sunlit olive-green tips, brown shoots, and natural airy gaps.
static func _get_pine_bough_texture() -> Texture2D:
	if _pine_bough_tex != null:
		return _pine_bough_tex
	_pine_bough_tex = _load_tex_safe(PINE_BOUGH_ALBEDO_PATH)
	if _pine_bough_tex != null:
		return _pine_bough_tex
	return _get_branchlet_03_texture()


# ============================================================================
# 2. MATERIALS (Photo Bark + CosmoTreeGen Foliage w/ Baked Ellipsoid Canopy AO)
# ============================================================================

static func _create_trunk_material(species: String, is_ultra: bool) -> Material:
	var mat := ShaderMaterial.new()
	mat.shader = load(TRUNK_ULTRA_SHADER_PATH) as Shader
	mat.set_shader_parameter("uv_scale", Vector2(1.0, 1.0))
	if ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_macro_lut.png"):
		mat.set_shader_parameter("noise_macro_lut", load("res://Courses/Environments/ultra/luts/noise_macro_lut.png"))

	var a_path := OAK_BARK_ALBEDO_PATH
	var n_path := OAK_BARK_NORMAL_PATH
	var h_path := OAK_BARK_HEIGHT_PATH
	var r_path := OAK_BARK_ROUGHNESS_PATH

	if species == "aspen_birch":
		a_path = BIRCH_BARK_ALBEDO_PATH
		n_path = BIRCH_BARK_NORMAL_PATH
		h_path = BIRCH_BARK_HEIGHT_PATH
		r_path = BIRCH_BARK_ROUGHNESS_PATH
		mat.set_shader_parameter("species_mode", 1)
		mat.set_shader_parameter("bark_tint", Color(0.88, 0.87, 0.84) if is_ultra else Color(0.96, 0.95, 0.92))
		mat.set_shader_parameter("fissure_tint", Color(0.14, 0.12, 0.10) if is_ultra else Color(0.16, 0.14, 0.12))
		mat.set_shader_parameter("bark_bump_depth", 1.05 if is_ultra else 0.72)
		mat.set_shader_parameter("parallax_depth", 0.015 if is_ultra else 0.006)
	elif species == "conifer_pine" or species == "conifer_spruce":
		a_path = PINE_BARK_ALBEDO_PATH
		n_path = PINE_BARK_NORMAL_PATH
		h_path = PINE_BARK_HEIGHT_PATH
		r_path = PINE_BARK_ROUGHNESS_PATH
		mat.set_shader_parameter("species_mode", 0)
		mat.set_shader_parameter("bark_tint", Color(0.96, 0.91, 0.86))
		mat.set_shader_parameter("fissure_tint", Color(0.14, 0.11, 0.09))
		mat.set_shader_parameter("bark_bump_depth", 1.42 if is_ultra else 0.90)
		mat.set_shader_parameter("parallax_depth", 0.032 if is_ultra else 0.014)
	else:
		mat.set_shader_parameter("species_mode", 2)
		mat.set_shader_parameter("bark_tint", Color(0.95, 0.93, 0.89))
		mat.set_shader_parameter("fissure_tint", Color(0.14, 0.12, 0.10))
		mat.set_shader_parameter("bark_bump_depth", 1.40 if is_ultra else 0.90)
		mat.set_shader_parameter("parallax_depth", 0.030 if is_ultra else 0.014)

	var a_tex := _load_tex_safe(a_path)
	var n_tex := _load_tex_safe(n_path)
	var h_tex := _load_tex_safe(h_path)
	var r_tex := _load_tex_safe(r_path)
	if a_tex != null:
		mat.set_shader_parameter("tex_bark_albedo", a_tex)
	if n_tex != null:
		mat.set_shader_parameter("tex_bark_normal", n_tex)
	if h_tex != null:
		mat.set_shader_parameter("tex_bark_height", h_tex)
	if r_tex != null:
		mat.set_shader_parameter("tex_bark_roughness", r_tex)
	return mat


static func _get_foliage_texture_for_species(species: String, is_ultra: bool = false) -> Texture2D:
	if species == "conifer_pine" or species == "conifer_spruce":
		return _get_ultra_pine_bough_texture() if is_ultra else _get_pine_bough_texture()
	elif species == "broadleaf_maple" or species == "woodland_multistem" or species == "bush_maple":
		return _get_ultra_branchlet_maple_texture() if is_ultra else _get_branchlet_03_texture()
	elif species == "broadleaf_oak" or species == "bush":
		return _get_ultra_branchlet_03_texture() if is_ultra else _get_branchlet_03_texture()
	else:
		# aspen_birch, willow, bush_birch
		return _get_ultra_branchlet_01_texture() if is_ultra else _get_branchlet_01_texture()


static func _create_foliage_material(species: String, is_ultra: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	var shader_path := FOLIAGE_ULTRA_SHADER_PATH if is_ultra else FOLIAGE_HIGH_SHADER_PATH
	mat.shader = load(shader_path) as Shader
	var is_conifer := (species == "conifer_pine" or species == "conifer_spruce")
	var tex := _get_foliage_texture_for_species(species, is_ultra)
	mat.set_shader_parameter("texture_albedo", tex)
	mat.set_shader_parameter("use_vertex_canopy_ao", true)
	mat.set_shader_parameter("spherical_normal_blend", 0.0)
	if is_ultra:
		mat.set_shader_parameter("alpha_scissor_threshold", 0.44 if is_conifer else 0.44)
		mat.set_shader_parameter("alpha_antialiasing_edge", 0.24 if is_conifer else 0.26)
		mat.set_shader_parameter("canopy_depth_ao", 0.66)
		mat.set_shader_parameter("sun_top_boost", 0.22)
		mat.set_shader_parameter("is_conifer", 1.0 if is_conifer else 0.0)
		if ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_macro_lut.png"):
			mat.set_shader_parameter("noise_macro_lut", load("res://Courses/Environments/ultra/luts/noise_macro_lut.png"))
		if ResourceLoader.exists("res://Courses/Environments/ultra/luts/noise_detail_lut.png"):
			mat.set_shader_parameter("noise_detail_lut", load("res://Courses/Environments/ultra/luts/noise_detail_lut.png"))
		var norm_tex := _get_ultra_foliage_normal_for_species(species)
		var rough_tex := _get_ultra_foliage_roughness_for_species(species)
		if norm_tex != null:
			mat.set_shader_parameter("texture_normal", norm_tex)
			mat.set_shader_parameter("use_normal_texture", true)
			mat.set_shader_parameter("normal_depth", 0.50 if is_conifer else 0.64)
		else:
			mat.set_shader_parameter("use_normal_texture", false)
		if rough_tex != null:
			mat.set_shader_parameter("texture_roughness", rough_tex)
			mat.set_shader_parameter("use_roughness_texture", true)
		else:
			mat.set_shader_parameter("use_roughness_texture", false)
		var wp: Dictionary = MobilePerformance.get_foliage_wind_params(MobilePerformance.get_effective_wind_speed_mph())
		mat.set_shader_parameter("wind_strength", float(wp["strength"]))
		mat.set_shader_parameter("wind_speed", float(wp["speed"]))
		mat.set_shader_parameter("leaf_flutter_strength", float(wp["flutter"]) * (0.55 if is_conifer else 0.85))
		mat.set_shader_parameter("leaf_flutter_speed", float(wp["flutter_spd"]))
		MobilePerformance.register_ultra_foliage_material("ultratree_%s" % species, mat)
		if is_conifer:
			mat.set_shader_parameter("roughness", 0.84)
			mat.set_shader_parameter("specular", 0.045)
		else:
			mat.set_shader_parameter("roughness", 0.68)
			mat.set_shader_parameter("specular", 0.11)
	else:
		mat.set_shader_parameter("alpha_scissor_threshold", 0.42 if is_conifer else 0.42)
		mat.set_shader_parameter("alpha_antialiasing_edge", 0.20 if is_conifer else 0.28)
		mat.set_shader_parameter("canopy_depth_ao", 0.48)

	if species == "conifer_spruce":
		# Rich deep blue-spruce evergreen preserving cohesive needle tufts & luminous sunlit tips
		if is_ultra:
			mat.set_shader_parameter("albedo", Color(0.56, 0.68, 0.58, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.20, 0.36, 0.14))
			mat.set_shader_parameter("backlight_strength", 0.36)
		else:
			mat.set_shader_parameter("albedo", Color(0.68, 0.80, 0.72, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.18, 0.28, 0.18))
			mat.set_shader_parameter("backlight_strength", 0.22)
	elif species == "conifer_pine":
		# Rich sunlit Ponderosa/Scots pine preserving warm olive tips & deep forest interior
		if is_ultra:
			mat.set_shader_parameter("albedo", Color(0.62, 0.72, 0.54, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.26, 0.42, 0.14))
			mat.set_shader_parameter("backlight_strength", 0.40)
		else:
			mat.set_shader_parameter("albedo", Color(0.78, 0.84, 0.68, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.24, 0.34, 0.16))
			mat.set_shader_parameter("backlight_strength", 0.24)
	elif species == "aspen_birch":
		# Grounded warm olive-emerald birch leaves (never bleached pastel mint under strong sunlight)
		if is_ultra:
			mat.set_shader_parameter("albedo", Color(0.66, 0.74, 0.48, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.36, 0.54, 0.14))
			mat.set_shader_parameter("backlight_strength", 0.52)
		else:
			mat.set_shader_parameter("albedo", Color(1.02, 1.06, 0.92, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.28, 0.44, 0.18))
			mat.set_shader_parameter("backlight_strength", 0.34)
	elif species == "broadleaf_maple":
		if is_ultra:
			mat.set_shader_parameter("albedo", Color(0.60, 0.68, 0.46, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.34, 0.50, 0.13))
			mat.set_shader_parameter("backlight_strength", 0.48)
		else:
			mat.set_shader_parameter("albedo", Color(0.94, 1.00, 0.88, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.24, 0.40, 0.18))
			mat.set_shader_parameter("backlight_strength", 0.30)
	elif species == "bush" or species == "bush_maple" or species == "bush_birch":
		# Shaded woodland floor shrubs & base ferns — deeper natural forest greens so they ground trunks cleanly
		if is_ultra:
			mat.set_shader_parameter("albedo", Color(0.46, 0.56, 0.38, 1.0) if species == "bush" else Color(0.50, 0.59, 0.40, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.20, 0.34, 0.10))
			mat.set_shader_parameter("backlight_strength", 0.24)
		else:
			mat.set_shader_parameter("albedo", Color(0.86, 0.95, 0.80, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.22, 0.38, 0.16))
			mat.set_shader_parameter("backlight_strength", 0.26)
	else:
		# broadleaf_oak, woodland_multistem, willow
		if is_ultra:
			mat.set_shader_parameter("albedo", Color(0.56, 0.66, 0.46, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.32, 0.48, 0.13))
			mat.set_shader_parameter("backlight_strength", 0.46)
		else:
			mat.set_shader_parameter("albedo", Color(0.94, 1.00, 0.88, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.24, 0.40, 0.18))
			mat.set_shader_parameter("backlight_strength", 0.30)
	return mat


# ============================================================================
# 3. COSMOTREEGEN SPECIES RECIPES (Scaled foliage & branch detail for High vs Ultra)
# ============================================================================

static func _make_curve(points: Array) -> Curve:
	var c := Curve.new()
	for pt in points:
		c.add_point(Vector2(float(pt[0]), float(pt[1])))
	return c


static func _make_roots_level() -> Resource:
	var roots = COSMO_BRANCH_LEVEL.new()
	roots.count = 5
	roots.start = 0.0
	roots.end = 0.035
	roots.angle = 66.0
	roots.length = 0.16
	roots.radius = 0.48
	roots.segments = 4
	roots.gnarl = 0.38
	roots.up_force = -0.95
	return roots


static func _build_cosmo_tree_archetype(species: String, total_h: float, seed_val: int, is_ultra: bool) -> ArrayMesh:
	var tree = COSMO_TREE_GEN_SCRIPT.new()
	tree.auto_generate = false
	tree.noise_seed = seed_val
	# Physical bark UV density (~0.94 tiles/m when fallback width=128) so 1024px bark tiles at true ~1.1m scale
	tree.texel_density = 120.0
	tree.generate_lod = false
	tree.combine_trunk_and_foliage = false
	tree.collision_type = 0 # NONE
	tree.foliage_collision_type = 0 # NONE
	tree.create_trunk = true
	tree.create_foliage = true

	var tp = COSMO_TRUNK_PARAMS.new()
	tp.quality = 2 if is_ultra else 1
	tp.flare = 0.82 if is_ultra else 0.45
	tp.flare_height = 0.17 if is_ultra else 0.14
	tp.flare_lobes = 0.65 if is_ultra else 0.55
	if is_ultra:
		tp.roots = _make_roots_level()

	var fp = COSMO_FOLIAGE_PARAMS.new()
	fp.type = 2 # LEAVES
	fp.leaf_double = true
	fp.leaf_tip = true
	# Moderate ellipsoid normal blend preserves individual bough-cluster 3D volume instead of smooth egg/lollipop shading
	fp.leaf_canopy_normals = (0.38 if (species == "conifer_pine" or species == "conifer_spruce") else 0.46) if is_ultra else 0.80
	fp.leaf_inner_ao = 0.20 if is_ultra else 0.36
	fp.leaf_size_variance = 0.44 if is_ultra else 0.28

	var tex := _get_foliage_texture_for_species(species, is_ultra)
	var tex_aspect := 0.85
	if tex != null and tex.get_height() > 0:
		tex_aspect = clampf(float(tex.get_width()) / float(tex.get_height()), 0.48, 1.25)
	fp.leaf_aspect = tex_aspect

	var levels: Array = []

	if species == "conifer_spruce":
		# Sculpted tiered Alpine / Blue Spruce: cohesive layered bough pads with natural shadow gaps
		tp.height = total_h * 0.94
		tp.radius_bottom = clampf(total_h * 0.025, 0.16, 0.42)
		tp.radius_top = 0.025
		tp.lean = total_h * 0.015
		tp.wobble = 0.08

		var b0 = COSMO_BRANCH_LEVEL.new()
		b0.count = 11 if is_ultra else 11
		b0.terminal = true
		b0.start = 0.20 if is_ultra else 0.16
		b0.end = 0.96
		b0.angle = 82.0 if is_ultra else 76.0
		b0.length = 0.34 if is_ultra else 0.31
		b0.length_curve = _make_curve([[0.0, 1.0], [0.45, 0.72], [0.82, 0.34], [1.0, 0.10]])
		b0.radius = 0.34 if is_ultra else 0.30
		b0.segments = 3 if is_ultra else 2
		b0.gnarl = 0.18
		b0.up_force = -0.26 if is_ultra else -0.18

		var b1 = COSMO_BRANCH_LEVEL.new()
		b1.count = 3 if is_ultra else 2
		b1.terminal = true
		b1.start = 0.26 if is_ultra else 0.20
		b1.end = 0.95
		b1.angle = 48.0
		b1.length = 0.48
		b1.radius = 0.46
		b1.segments = 2 if is_ultra else 1
		b1.gnarl = 0.18
		b1.up_force = -0.10
		levels = [b0, b1]

		if is_ultra:
			fp.leaf_count = 6
			fp.leaf_size = total_h * 0.146
		else:
			fp.leaf_count = 4
			fp.leaf_size = total_h * 0.205
		fp.leaf_length_influence = 0.45
		fp.leaf_start = 0.30 if is_ultra else 0.12
		fp.leaf_angle = 36.0 if is_ultra else 50.0
		fp.leaf_gravity = 0.24 if is_ultra else 0.18
		fp.leaf_aspect = 0.85

	elif species == "conifer_pine":
		# Stately Golf-Course Pine: clear flaky lower trunk, sculpted layered bough pads above
		tp.height = total_h * 0.90
		tp.radius_bottom = clampf(total_h * 0.028, 0.18, 0.48)
		tp.radius_top = 0.04
		tp.lean = total_h * 0.035
		tp.wobble = 0.14

		var b0 = COSMO_BRANCH_LEVEL.new()
		b0.count = 9 if is_ultra else 8
		b0.terminal = true
		b0.start = 0.42 if is_ultra else 0.38
		b0.end = 0.97
		b0.angle = 74.0 if is_ultra else 66.0
		b0.length = 0.44 if is_ultra else 0.39
		b0.length_curve = _make_curve([[0.0, 0.75], [0.35, 1.0], [0.75, 0.62], [1.0, 0.25]])
		b0.radius = 0.40 if is_ultra else 0.36
		b0.segments = 3 if is_ultra else 2
		b0.gnarl = 0.28
		b0.up_force = 0.04 if is_ultra else 0.08

		var b1 = COSMO_BRANCH_LEVEL.new()
		b1.count = 3 if is_ultra else 2
		b1.terminal = true
		b1.start = 0.30 if is_ultra else 0.24
		b1.end = 0.96
		b1.angle = 44.0
		b1.length = 0.50
		b1.radius = 0.48
		b1.segments = 2 if is_ultra else 1
		b1.gnarl = 0.24
		b1.up_force = 0.12
		levels = [b0, b1]

		if is_ultra:
			fp.leaf_count = 7
			fp.leaf_size = total_h * 0.152
		else:
			fp.leaf_count = 5
			fp.leaf_size = total_h * 0.225
		fp.leaf_length_influence = 0.35
		fp.leaf_start = 0.34 if is_ultra else 0.16
		fp.leaf_angle = 34.0 if is_ultra else 46.0
		fp.leaf_gravity = 0.16 if is_ultra else 0.10
		fp.leaf_aspect = 0.85

	elif species == "aspen_birch":
		# Graceful tall white-bark Birch / Aspen with airy upward crown
		tp.height = total_h * 0.80
		tp.radius_bottom = clampf(total_h * 0.022, 0.14, 0.34)
		tp.radius_top = 0.03
		tp.lean = total_h * 0.045
		tp.wobble = 0.18

		var b0 = COSMO_BRANCH_LEVEL.new()
		b0.count = 10 if is_ultra else 6
		b0.terminal = true
		b0.start = 0.32 if is_ultra else 0.34
		b0.end = 0.95
		b0.angle = 48.0 if is_ultra else 44.0
		b0.length = 0.49 if is_ultra else 0.44
		b0.length_curve = _make_curve([[0.0, 0.85], [0.5, 1.0], [1.0, 0.45]])
		b0.radius = 0.44
		b0.segments = 3 if is_ultra else 2
		b0.gnarl = 0.28
		b0.up_force = 0.30 if is_ultra else 0.35

		var b1 = COSMO_BRANCH_LEVEL.new()
		b1.count = 4 if is_ultra else 3
		b1.terminal = true
		b1.start = 0.15
		b1.end = 0.96
		b1.angle = 44.0 if is_ultra else 42.0
		b1.length = 0.50 if is_ultra else 0.48
		b1.radius = 0.52
		b1.segments = 2 if is_ultra else 1
		b1.gnarl = 0.30
		b1.up_force = 0.20 if is_ultra else 0.22
		levels = [b0, b1]

		if is_ultra:
			fp.leaf_count = 10
			fp.leaf_size = total_h * 0.148
			fp.leaf_aspect = 0.94
		else:
			fp.leaf_count = 7
			fp.leaf_size = total_h * 0.210
		fp.leaf_start = 0.36 if is_ultra else 0.12
		fp.leaf_angle = 52.0
		fp.leaf_gravity = 0.14

	elif species == "willow":
		# Wide spreading Weeping Willow with hanging curtain branchlets
		tp.height = total_h * 0.62
		tp.radius_bottom = clampf(total_h * 0.040, 0.22, 0.55)
		tp.radius_top = 0.09
		tp.lean = total_h * 0.04
		tp.wobble = 0.16

		var b0 = COSMO_BRANCH_LEVEL.new()
		b0.count = 7 if is_ultra else 5
		b0.terminal = true
		b0.start = 0.48
		b0.end = 0.96
		b0.angle = 56.0
		b0.length = 0.62
		b0.radius = 0.58
		b0.segments = 3 if is_ultra else 2
		b0.gnarl = 0.30
		b0.up_force = 0.15

		var b1 = COSMO_BRANCH_LEVEL.new()
		b1.count = 5 if is_ultra else 4
		b1.terminal = true
		b1.start = 0.20
		b1.end = 0.98
		b1.angle = 48.0
		b1.length = 0.64
		b1.radius = 0.40
		b1.segments = 3 if is_ultra else 2
		b1.gnarl = 0.20
		b1.up_force = -0.82
		levels = [b0, b1]

		if is_ultra:
			fp.leaf_count = 12
			fp.leaf_size = total_h * 0.158
			fp.leaf_aspect = 0.90
		else:
			fp.leaf_count = 8
			fp.leaf_size = total_h * 0.22
		fp.leaf_start = 0.08
		fp.leaf_angle = 32.0
		fp.leaf_gravity = 0.85

	elif species == "woodland_multistem":
		# Twin-trunk Ash / Maple hardwood with full domed compound-leaf canopy
		tp.amount = 2
		tp.spread = 0.85
		tp.height = total_h * 0.66
		tp.radius_bottom = clampf(total_h * 0.028, 0.16, 0.38)
		tp.radius_top = 0.05
		tp.lean = total_h * 0.075
		tp.wobble = 0.16

		var b0 = COSMO_BRANCH_LEVEL.new()
		b0.count = 6 if is_ultra else 5
		b0.terminal = true
		b0.start = 0.36
		b0.end = 0.95
		b0.angle = 50.0
		b0.length = 0.52
		b0.radius = 0.58
		b0.segments = 3 if is_ultra else 2
		b0.gnarl = 0.28
		b0.up_force = 0.22

		var b1 = COSMO_BRANCH_LEVEL.new()
		b1.count = 4 if is_ultra else 3
		b1.terminal = true
		b1.start = 0.15
		b1.end = 0.96
		b1.angle = 46.0
		b1.length = 0.46
		b1.radius = 0.52
		b1.segments = 2 if is_ultra else 1
		b1.gnarl = 0.32
		b1.up_force = 0.18
		levels = [b0, b1]

		if is_ultra:
			fp.leaf_count = 8
			fp.leaf_size = total_h * 0.142
			fp.leaf_aspect = 0.94
		else:
			fp.leaf_count = 6
			fp.leaf_size = total_h * 0.210
		fp.leaf_start = 0.38 if is_ultra else 0.12
		fp.leaf_angle = 54.0
		fp.leaf_gravity = 0.08

	elif species == "broadleaf_maple":
		# Broad irregular Sugar Maple with separated airy palmate leaf boughs & visible dark limbs
		tp.height = total_h * 0.66
		tp.radius_bottom = clampf(total_h * 0.038, 0.20, 0.52)
		tp.radius_top = 0.07
		tp.lean = total_h * 0.035
		tp.wobble = 0.18

		var b0 = COSMO_BRANCH_LEVEL.new()
		b0.count = 7 if is_ultra else 6
		b0.terminal = true
		b0.start = 0.36
		b0.end = 0.95
		b0.angle = 58.0
		b0.length = 0.62
		b0.length_curve = _make_curve([[0.0, 0.85], [0.45, 1.0], [0.85, 0.65], [1.0, 0.35]])
		b0.radius = 0.66
		b0.segments = 3 if is_ultra else 2
		b0.gnarl = 0.34
		b0.up_force = 0.22

		var b1 = COSMO_BRANCH_LEVEL.new()
		b1.count = 4 if is_ultra else 3
		b1.terminal = true
		b1.start = 0.22
		b1.end = 0.96
		b1.angle = 50.0
		b1.length = 0.48
		b1.radius = 0.56
		b1.segments = 2 if is_ultra else 1
		b1.gnarl = 0.36
		b1.up_force = 0.16

		var b2 = COSMO_BRANCH_LEVEL.new()
		b2.count = 3 if is_ultra else 2
		b2.terminal = true
		b2.start = 0.26
		b2.end = 0.95
		b2.angle = 46.0
		b2.length = 0.42
		b2.radius = 0.50
		b2.segments = 1
		b2.gnarl = 0.28
		b2.up_force = 0.20
		levels = [b0, b1, b2]

		if is_ultra:
			fp.leaf_count = 8
			fp.leaf_size = total_h * 0.140
		else:
			fp.leaf_count = 5
			fp.leaf_size = total_h * 0.215
		fp.leaf_start = 0.42 if is_ultra else 0.15
		fp.leaf_angle = 52.0
		fp.leaf_gravity = 0.08
		fp.leaf_aspect = maxf(tex_aspect, 0.94 if is_ultra else 0.65)

	else:
		# broadleaf_oak: Majestic gnarled parkland Oak with open interior branches & distinct airy foliage clusters
		tp.height = total_h * 0.62
		tp.radius_bottom = clampf(total_h * 0.044, 0.22, 0.58)
		tp.radius_top = 0.085
		tp.lean = total_h * 0.038
		tp.wobble = 0.18

		var b0 = COSMO_BRANCH_LEVEL.new()
		b0.count = 7 if is_ultra else 6
		b0.terminal = true
		b0.start = 0.36
		b0.end = 0.94
		b0.angle = 65.0 if is_ultra else 54.0
		b0.length = 0.68 if is_ultra else 0.54
		b0.radius = 0.68 if is_ultra else 0.62
		b0.segments = 3 if is_ultra else 2
		b0.gnarl = 0.36 if is_ultra else 0.28
		b0.up_force = 0.16 if is_ultra else 0.22

		var b1 = COSMO_BRANCH_LEVEL.new()
		b1.count = 4 if is_ultra else 3
		b1.terminal = true
		b1.start = 0.22 if is_ultra else 0.12
		b1.end = 0.96
		b1.angle = 50.0 if is_ultra else 46.0
		b1.length = 0.48 if is_ultra else 0.45
		b1.radius = 0.58 if is_ultra else 0.54
		b1.segments = 2 if is_ultra else 1
		b1.gnarl = 0.38 if is_ultra else 0.34
		b1.up_force = 0.14

		var b2 = COSMO_BRANCH_LEVEL.new()
		b2.count = 3 if is_ultra else 2
		b2.terminal = true
		b2.start = 0.24 if is_ultra else 0.15
		b2.end = 0.95
		b2.angle = 44.0
		b2.length = 0.44
		b2.radius = 0.50
		b2.segments = 1
		b2.gnarl = 0.28
		b2.up_force = 0.22
		levels = [b0, b1, b2]

		if is_ultra:
			fp.leaf_count = 7
			fp.leaf_size = total_h * 0.136
		else:
			fp.leaf_count = 5
			fp.leaf_size = total_h * 0.215
		fp.leaf_start = 0.42 if is_ultra else 0.15
		fp.leaf_angle = 55.0
		fp.leaf_gravity = 0.06
		fp.leaf_aspect = maxf(tex_aspect, 0.94 if is_ultra else 0.65)

	tree.trunk_params = tp
	var typed_levels: Array[CosmoBranchLevel] = []
	for lvl in levels:
		typed_levels.append(lvl)
	tree.branch_levels = typed_levels
	tree.foliage_params = fp

	var result = COSMO_TREE_BUILDER.build(tree)
	tree.free()

	var trunk_mesh: ArrayMesh = null
	var foliage_mesh: ArrayMesh = null
	if result != null and not result.lods.is_empty():
		var lod0 = result.lods[0]
		trunk_mesh = lod0.meshes.get(COSMO_TREE_BUILDER.Part.TRUNK, null)
		foliage_mesh = lod0.meshes.get(COSMO_TREE_BUILDER.Part.FOLIAGE, null)

	return _assemble_final_tree_mesh(trunk_mesh, foliage_mesh, species, total_h, is_ultra, -0.36)


static func _build_cosmo_bush(target_h: float, variant: int, is_ultra: bool) -> ArrayMesh:
	var tree = COSMO_TREE_GEN_SCRIPT.new()
	tree.auto_generate = false
	tree.noise_seed = 4200 + variant * 137
	tree.generate_lod = false
	tree.combine_trunk_and_foliage = false
	tree.collision_type = 0
	tree.foliage_collision_type = 0
	tree.create_trunk = false
	tree.create_foliage = true

	var tp = COSMO_TRUNK_PARAMS.new()
	tp.quality = 1
	tp.height = target_h * 0.28
	tp.radius_bottom = 0.05
	tp.radius_top = 0.01
	tp.lean = 0.0
	tp.wobble = 0.0

	var b0 = COSMO_BRANCH_LEVEL.new()
	b0.count = 12 if is_ultra else 9
	b0.start = 0.0
	b0.end = 1.0
	b0.angle = 56.0
	b0.length = target_h * 2.2
	b0.radius = 0.8
	b0.segments = 1
	b0.gnarl = 0.12
	b0.up_force = 0.15

	var fp = COSMO_FOLIAGE_PARAMS.new()
	fp.type = 2 # LEAVES
	fp.leaf_double = true
	fp.leaf_tip = true
	fp.leaf_count = (11 if variant == 2 else 10) if is_ultra else 7
	fp.leaf_size = target_h * ((0.50 if variant == 2 else 0.56) if is_ultra else 0.82)
	fp.leaf_size_variance = 0.34
	fp.leaf_start = 0.0
	fp.leaf_angle = 56.0 if variant == 2 else 48.0
	fp.leaf_canopy_normals = 0.85
	fp.leaf_inner_ao = 0.34
	fp.leaf_aspect = 0.92 if is_ultra else 0.72

	tree.trunk_params = tp
	var typed_levels: Array[CosmoBranchLevel] = [b0]
	tree.branch_levels = typed_levels
	tree.foliage_params = fp

	var result = COSMO_TREE_BUILDER.build(tree)
	tree.free()

	var foliage_mesh: ArrayMesh = null
	if result != null and not result.lods.is_empty():
		foliage_mesh = result.lods[0].meshes.get(COSMO_TREE_BUILDER.Part.FOLIAGE, null)

	var bush_species := "bush"
	if is_ultra:
		if variant == 1:
			bush_species = "bush_maple"
		elif variant == 2:
			bush_species = "bush_birch"
	return _assemble_final_tree_mesh(null, foliage_mesh, bush_species, target_h, is_ultra, -0.08)


## Combines CosmoTreeGen's trunk + foliage surfaces into a normalized, tangent-enabled ArrayMesh
## with Surface 0 = "trunk" and Surface 1 = "leaves" (or single surface for trunkless bushes).
static func _assemble_final_tree_mesh(
	trunk_mesh: ArrayMesh,
	foliage_mesh: ArrayMesh,
	species: String,
	target_h: float,
	is_ultra: bool,
	ground_sink: float
) -> ArrayMesh:
	var combined_aabb := AABB()
	var has_bounds := false
	if trunk_mesh != null and trunk_mesh.get_surface_count() > 0:
		combined_aabb = trunk_mesh.get_aabb()
		has_bounds = true
	if foliage_mesh != null and foliage_mesh.get_surface_count() > 0:
		var fa := foliage_mesh.get_aabb()
		combined_aabb = combined_aabb.merge(fa) if has_bounds else fa
		has_bounds = true

	var scale_factor := 1.0
	if has_bounds and combined_aabb.size.y > 0.25:
		scale_factor = clampf(target_h / combined_aabb.size.y, 0.55, 1.85)
	var y_offset := (-combined_aabb.position.y * scale_factor + ground_sink) if has_bounds else ground_sink

	var out := ArrayMesh.new()

	if trunk_mesh != null and trunk_mesh.get_surface_count() > 0:
		var st_t := SurfaceTool.new()
		st_t.create_from(trunk_mesh, 0)
		var t_arr := st_t.commit_to_arrays()
		var t_verts: PackedVector3Array = t_arr[Mesh.ARRAY_VERTEX]
		var t_norms: PackedVector3Array = t_arr[Mesh.ARRAY_NORMAL]
		var disp_amp := (0.016 if species != "aspen_birch" else 0.008) if is_ultra else 0.008
		for i in range(t_verts.size()):
			var v := t_verts[i] * scale_factor + Vector3(0.0, y_offset, 0.0)
			if i < t_norms.size():
				# Subtle organic 3D fluted bark ridge displacement so trunk silhouettes aren't sterile CAD cones
				var ang := atan2(v.z, v.x)
				var radial_r := sqrt(v.x * v.x + v.z * v.z)
				var trunk_mask := clampf(radial_r / 0.18, 0.0, 1.0) * (1.0 - smoothstep(target_h * 0.45, target_h * 0.75, v.y))
				var flute := sin(ang * 7.0 + v.y * 1.6) * 0.55 + sin(ang * 13.0 - v.y * 2.9) * 0.45
				v += t_norms[i] * (flute * disp_amp * trunk_mask)
			t_verts[i] = v
		t_arr[Mesh.ARRAY_VERTEX] = t_verts
		var tmp_t := ArrayMesh.new()
		tmp_t.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, t_arr)
		var st_t2 := SurfaceTool.new()
		st_t2.create_from(tmp_t, 0)
		st_t2.generate_normals()
		st_t2.generate_tangents()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_t2.commit_to_arrays())
		var s_idx := out.get_surface_count() - 1
		out.surface_set_name(s_idx, "trunk")
		out.surface_set_material(s_idx, _create_trunk_material(species, is_ultra))

	if foliage_mesh != null and foliage_mesh.get_surface_count() > 0:
		var f_arr := foliage_mesh.surface_get_arrays(0)
		var f_verts: PackedVector3Array = f_arr[Mesh.ARRAY_VERTEX]
		for i in range(f_verts.size()):
			f_verts[i] = f_verts[i] * scale_factor + Vector3(0.0, y_offset, 0.0)
		f_arr[Mesh.ARRAY_VERTEX] = f_verts
		var tmp_f := ArrayMesh.new()
		tmp_f.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, f_arr)
		var st_f := SurfaceTool.new()
		st_f.create_from(tmp_f, 0)
		st_f.generate_tangents()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st_f.commit_to_arrays())
		var s_idx := out.get_surface_count() - 1
		out.surface_set_name(s_idx, "leaves")
		out.surface_set_material(s_idx, _create_foliage_material(species, is_ultra))

	return out
