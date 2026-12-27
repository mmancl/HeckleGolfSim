extends SceneTree

## Phase 3 Change 3.2 & 3.3 Offline Botanical 3D glTF & Hemi-Octahedral Impostor Baker.
## Generates 36 pre-baked botanical 3D tree & shrub assets spanning ALL 6 regional biomes:
##   - PNW / Alpine (8): ponderosa_pine_v0/v1, douglas_fir_v0/v1, blue_spruce_v0/v1, quaking_aspen_v0, paper_birch_v0
##   - Temperate Parkland (7): white_oak_v0/v1, red_oak_v0, sugar_maple_v0, american_beech_v0, white_pine_v0, weeping_willow_v0
##   - Coastal Links / Heathland (6): monterey_cypress_v0/v1, windswept_scots_pine_v0, shore_pine_v0, gorse_bush_v0, heather_shrub_v0
##   - Southeast / Subtropical (6): southern_live_oak_v0, loblolly_pine_v0, sabal_palm_v0/v1, saw_palmetto_v0, azalea_shrub_v0
##   - Desert / Canyon (6): saguaro_cactus_v0/v1, palo_verde_v0, mesquite_v0, yucca_agave_v0, cholla_cactus_v0
##   - Boreal / Nordic (3): norway_spruce_v0, scots_pine_v0, silver_birch_v0
##
## For every asset:
##   - Exports engine-agnostic glTF 2.0 (.glb) LOD0, LOD1, LOD2 with organic flared roots,
##     real CC0 1.0 ambientCG bark PBR textures, and crisp 1K+ RGBA leaf/needle/blossom atlases.
##   - Renders TRUE 12x12 hemi-octahedral 2040x2040 (exact 170x170 integer cells, 4x4 BC7-aligned)
##     impostor atlases via GPU SubViewport capture (when NOT running --headless):
##       * impostor_albedo.png      (RGB albedo w/ alpha-bleed dilation + coverage A)
##       * impostor_normal.png      (View-space normal RGB + mask A)
##       * impostor_rough_trans.png (R=Roughness, G=Transmittance/SSS, B=Canopy Depth AO)
##   - Emits res://UltraAssets/trees/tree_manifest.json with exact LOD paths, heights,
##     radii, tri counts, biome mappings, impostor scales/offsets, and CC0 provenance.
##
## Usage:
##   Godot_console.exe --path . --rendering-driver vulkan --script res://scripts/tools/bake_ultra_tree_library.gd
##   Add -- --skip-impostors to export .glb LODs only, or -- --only ponderosa_pine_v0,douglas_fir_v0

const COSMO_TREE_GEN_SCRIPT := preload("res://addons/cosmo_tree_gen/core/cosmo_tree_gen.gd")
const COSMO_TREE_BUILDER := preload("res://addons/cosmo_tree_gen/core/tree_builder.gd")
const COSMO_TRUNK_PARAMS := preload("res://addons/cosmo_tree_gen/resources/trunk_params.gd")
const COSMO_BRANCH_LEVEL := preload("res://addons/cosmo_tree_gen/resources/branch_level.gd")
const COSMO_FOLIAGE_PARAMS := preload("res://addons/cosmo_tree_gen/resources/foliage_params.gd")
const CAPTURE_SHADER := preload("res://scripts/tools/impostor_bake_capture.gdshader")

const OUT_ROOT := "res://UltraAssets/trees"
const MODELS_DIR := "res://UltraAssets/trees/baked"
const IMPOSTOR_FRAMES := 12
const IMPOSTOR_CELL_PX := 170 # 12 * 170 = 2040x2040 (exact integer grid + 4x4 BC7 multiple!)

const BARK_PATHS := {
	"bark_fir_pine": "res://UltraAssets/trees/textures/bark_fir_pine",
	"bark_oak": "res://UltraAssets/trees/textures/bark_oak",
	"bark_conifer_dark": "res://UltraAssets/trees/textures/bark_conifer_dark",
	"bark_birch_light": "res://UltraAssets/trees/textures/bark_birch_light",
	"repo_birch": "res://Courses/Environments/high/bark_birch",
}

const LEAF_PATHS := {
	# Airy ~10-19% opacity photographic cutouts matching branchlet_birch_ultra's 3D floating-leaf look!
	"conifer_bough": "res://UltraAssets/trees/textures/airy/fir_spruce_airy_1k.png",
	"spruce_bough": "res://UltraAssets/trees/textures/airy/fir_spruce_airy_1k.png",
	"oak_cc0": "res://UltraAssets/trees/textures/leaf_oak_atlas/albedo.png",
	"birch_cc0": "res://UltraAssets/trees/textures/leaf_birch_atlas/albedo.png",
	"broadleaf_cc0": "res://UltraAssets/trees/textures/leaf_broadleaf_atlas/albedo.png",
	"oak_repo": "res://UltraAssets/trees/textures/airy/oak_spray_airy_1k.png",
	"maple_repo": "res://UltraAssets/trees/textures/airy/maple_spray_airy_1k.png",
	"birch_repo": "res://Courses/Environments/ultra/branchlet_birch_ultra.png",
	"willow_curtain": "res://UltraAssets/trees/textures/airy/willow_curtain_airy_1k.png",
	"palm_frond": "res://UltraAssets/trees/textures/specialty/palm_frond_1k.png",
	"gorse": "res://UltraAssets/trees/textures/specialty/gorse_blossom_1k.png",
	"heather": "res://UltraAssets/trees/textures/specialty/heather_blossom_1k.png",
	"azalea": "res://UltraAssets/trees/textures/specialty/azalea_blossom_1k.png",
}

var _tex_cache: Dictionary = {}
var _skip_impostors: bool = false
var _force: bool = false
var _only_ids: PackedStringArray = PackedStringArray()


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--skip-impostors":
			_skip_impostors = true
		elif a == "--force":
			_force = true
		elif a.begins_with("--only="):
			_only_ids = a.substr(7).split(",", false)
	if DisplayServer.get_name() == "headless":
		_skip_impostors = true
	call_deferred("_run")


func _get_specs() -> Array[Dictionary]:
	return [
		# --- PNW / Alpine (8) ---
		{"id": "ponderosa_pine_v0", "species": "ponderosa_pine", "biomes": ["pnw_alpine"], "kind": "cosmo_pine", "h": 19.5, "bark": "bark_fir_pine", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.92, 0.94, 0.84), "bark_tint": Color(1.06, 0.86, 0.72), "seed": 1101, "imp": true},
		{"id": "ponderosa_pine_v1", "species": "ponderosa_pine", "biomes": ["pnw_alpine"], "kind": "cosmo_pine_wide", "h": 17.5, "bark": "bark_fir_pine", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.88, 0.92, 0.82), "bark_tint": Color(1.04, 0.84, 0.70), "seed": 1102, "imp": true},
		{"id": "douglas_fir_v0", "species": "douglas_fir", "biomes": ["pnw_alpine"], "kind": "cosmo_fir", "h": 22.0, "bark": "bark_conifer_dark", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.86, 0.92, 0.84), "bark_tint": Color(0.86, 0.78, 0.72), "seed": 1201, "imp": true},
		{"id": "douglas_fir_v1", "species": "douglas_fir", "biomes": ["pnw_alpine"], "kind": "cosmo_fir", "h": 18.0, "bark": "bark_conifer_dark", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.88, 0.94, 0.86), "bark_tint": Color(0.88, 0.80, 0.74), "seed": 1202, "imp": false, "share_imp": "douglas_fir_v0"},
		{"id": "blue_spruce_v0", "species": "blue_spruce", "biomes": ["pnw_alpine"], "kind": "cosmo_spruce", "h": 16.5, "bark": "bark_conifer_dark", "leaf": "spruce_bough", "is_conifer": 1.0, "tint": Color(0.84, 0.95, 0.98), "bark_tint": Color(0.84, 0.78, 0.76), "seed": 1301, "imp": true},
		{"id": "blue_spruce_v1", "species": "blue_spruce", "biomes": ["pnw_alpine"], "kind": "cosmo_spruce", "h": 13.5, "bark": "bark_conifer_dark", "leaf": "spruce_bough", "is_conifer": 1.0, "tint": Color(0.86, 0.96, 0.98), "bark_tint": Color(0.86, 0.80, 0.78), "seed": 1302, "imp": false, "share_imp": "blue_spruce_v0"},
		{"id": "quaking_aspen_v0", "species": "quaking_aspen", "biomes": ["pnw_alpine"], "kind": "cosmo_birch", "h": 13.5, "bark": "repo_birch", "leaf": "birch_repo", "is_conifer": 0.0, "tint": Color(0.74, 0.80, 0.62), "bark_tint": Color(0.88, 0.87, 0.82), "seed": 1401, "imp": true},
		{"id": "paper_birch_v0", "species": "paper_birch", "biomes": ["pnw_alpine"], "kind": "cosmo_multistem", "h": 12.0, "bark": "repo_birch", "leaf": "birch_repo", "is_conifer": 0.0, "tint": Color(0.70, 0.78, 0.62), "bark_tint": Color(0.88, 0.86, 0.82), "seed": 1501, "imp": true},

		# --- Temperate Parkland (7) ---
		{"id": "white_oak_v0", "species": "white_oak", "biomes": ["temperate_parkland"], "kind": "cosmo_oak", "h": 14.5, "bark": "bark_oak", "leaf": "oak_repo", "is_conifer": 0.0, "tint": Color(0.88, 0.96, 0.82), "bark_tint": Color(0.92, 0.90, 0.86), "seed": 2101, "imp": true},
		{"id": "white_oak_v1", "species": "white_oak", "biomes": ["temperate_parkland"], "kind": "cosmo_oak", "h": 17.0, "bark": "bark_oak", "leaf": "oak_repo", "is_conifer": 0.0, "tint": Color(0.84, 0.94, 0.78), "bark_tint": Color(0.90, 0.88, 0.84), "seed": 2102, "imp": false, "share_imp": "white_oak_v0"},
		{"id": "red_oak_v0", "species": "red_oak", "biomes": ["temperate_parkland"], "kind": "cosmo_oak", "h": 15.5, "bark": "bark_oak", "leaf": "oak_repo", "is_conifer": 0.0, "tint": Color(0.94, 0.90, 0.74), "bark_tint": Color(0.86, 0.84, 0.82), "seed": 2201, "imp": false, "share_imp": "white_oak_v0"},
		{"id": "sugar_maple_v0", "species": "sugar_maple", "biomes": ["temperate_parkland"], "kind": "cosmo_maple", "h": 13.5, "bark": "bark_oak", "leaf": "maple_repo", "is_conifer": 0.0, "tint": Color(0.96, 0.94, 0.76), "bark_tint": Color(0.90, 0.88, 0.85), "seed": 2301, "imp": true},
		{"id": "american_beech_v0", "species": "american_beech", "biomes": ["temperate_parkland"], "kind": "cosmo_maple", "h": 15.0, "bark": "bark_birch_light", "leaf": "birch_repo", "is_conifer": 0.0, "tint": Color(0.86, 0.95, 0.80), "bark_tint": Color(0.92, 0.92, 0.90), "seed": 2401, "imp": false, "share_imp": "sugar_maple_v0"},
		{"id": "white_pine_v0", "species": "white_pine", "biomes": ["temperate_parkland"], "kind": "cosmo_pine", "h": 16.5, "bark": "bark_fir_pine", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.86, 0.96, 0.84), "bark_tint": Color(0.92, 0.86, 0.80), "seed": 2501, "imp": false, "share_imp": "ponderosa_pine_v0"},
		{"id": "weeping_willow_v0", "species": "weeping_willow", "biomes": ["temperate_parkland", "southeast_subtropical"], "kind": "custom_willow", "h": 13.5, "bark": "bark_oak", "leaf": "willow_curtain", "is_conifer": 0.0, "tint": Color(0.92, 1.00, 0.80), "bark_tint": Color(0.76, 0.72, 0.66), "seed": 2601, "imp": true},

		# --- Coastal Links / Heathland (6) ---
		{"id": "monterey_cypress_v0", "species": "monterey_cypress", "biomes": ["coastal_links"], "kind": "cosmo_cypress", "h": 11.5, "bark": "bark_conifer_dark", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.80, 0.90, 0.78), "bark_tint": Color(0.88, 0.84, 0.80), "seed": 3101, "imp": true},
		{"id": "monterey_cypress_v1", "species": "monterey_cypress", "biomes": ["coastal_links"], "kind": "cosmo_cypress", "h": 9.5, "bark": "bark_conifer_dark", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.84, 0.92, 0.80), "bark_tint": Color(0.90, 0.86, 0.82), "seed": 3102, "imp": false, "share_imp": "monterey_cypress_v0"},
		{"id": "windswept_scots_pine_v0", "species": "windswept_scots_pine", "biomes": ["coastal_links"], "kind": "cosmo_scots", "h": 12.5, "bark": "bark_fir_pine", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.82, 0.92, 0.82), "bark_tint": Color(1.06, 0.84, 0.68), "seed": 3201, "imp": true},
		{"id": "shore_pine_v0", "species": "shore_pine", "biomes": ["coastal_links"], "kind": "cosmo_cypress", "h": 8.5, "bark": "bark_conifer_dark", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.82, 0.91, 0.78), "bark_tint": Color(0.86, 0.80, 0.76), "seed": 3301, "imp": false, "share_imp": "monterey_cypress_v0"},
		{"id": "gorse_bush_v0", "species": "gorse_bush", "biomes": ["coastal_links"], "kind": "cosmo_shrub", "h": 1.5, "bark": "bark_oak", "leaf": "gorse", "is_conifer": 0.0, "tint": Color(1.0, 0.98, 0.88), "bark_tint": Color(0.80, 0.76, 0.70), "seed": 3401, "imp": false},
		{"id": "heather_shrub_v0", "species": "heather_shrub", "biomes": ["coastal_links", "boreal_nordic"], "kind": "cosmo_shrub", "h": 0.95, "bark": "bark_oak", "leaf": "heather", "is_conifer": 0.0, "tint": Color(0.98, 0.94, 0.98), "bark_tint": Color(0.80, 0.74, 0.70), "seed": 3501, "imp": false},

		# --- Southeast / Subtropical (6) ---
		{"id": "southern_live_oak_v0", "species": "southern_live_oak", "biomes": ["southeast_subtropical"], "kind": "cosmo_live_oak", "h": 13.0, "bark": "bark_oak", "leaf": "oak_repo", "is_conifer": 0.0, "tint": Color(0.82, 0.90, 0.78), "bark_tint": Color(0.86, 0.85, 0.82), "seed": 4101, "imp": true},
		{"id": "loblolly_pine_v0", "species": "loblolly_pine", "biomes": ["southeast_subtropical", "temperate_parkland"], "kind": "cosmo_pine", "h": 20.5, "bark": "bark_fir_pine", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.88, 0.96, 0.80), "bark_tint": Color(0.98, 0.84, 0.74), "seed": 4201, "imp": false, "share_imp": "ponderosa_pine_v0"},
		{"id": "sabal_palm_v0", "species": "sabal_palm", "biomes": ["southeast_subtropical"], "kind": "custom_palm", "h": 11.5, "bark": "bark_birch_light", "leaf": "palm_frond", "is_conifer": 0.0, "tint": Color(0.92, 1.00, 0.86), "bark_tint": Color(0.82, 0.76, 0.68), "seed": 4301, "imp": true},
		{"id": "sabal_palm_v1", "species": "sabal_palm", "biomes": ["southeast_subtropical"], "kind": "custom_palm", "h": 9.0, "bark": "bark_birch_light", "leaf": "palm_frond", "is_conifer": 0.0, "tint": Color(0.96, 1.00, 0.88), "bark_tint": Color(0.84, 0.78, 0.70), "seed": 4302, "imp": false, "share_imp": "sabal_palm_v0"},
		{"id": "saw_palmetto_v0", "species": "saw_palmetto", "biomes": ["southeast_subtropical"], "kind": "custom_rosette", "h": 1.35, "bark": "bark_oak", "leaf": "palm_frond", "is_conifer": 0.0, "tint": Color(0.88, 0.96, 0.80), "bark_tint": Color(0.75, 0.70, 0.62), "seed": 4401, "imp": false},
		{"id": "azalea_shrub_v0", "species": "azalea_shrub", "biomes": ["southeast_subtropical"], "kind": "cosmo_shrub", "h": 1.4, "bark": "bark_oak", "leaf": "azalea", "is_conifer": 0.0, "tint": Color(1.0, 0.96, 0.96), "bark_tint": Color(0.82, 0.78, 0.74), "seed": 4501, "imp": false},

		# --- Desert / Canyon (6) ---
		{"id": "saguaro_cactus_v0", "species": "saguaro_cactus", "biomes": ["desert_canyon"], "kind": "custom_saguaro", "h": 7.5, "bark": "bark_oak", "leaf": "oak_repo", "is_conifer": 0.0, "tint": Color(0.56, 0.68, 0.44), "bark_tint": Color(0.56, 0.68, 0.44), "seed": 5101, "imp": true},
		{"id": "saguaro_cactus_v1", "species": "saguaro_cactus", "biomes": ["desert_canyon"], "kind": "custom_saguaro", "h": 9.2, "bark": "bark_oak", "leaf": "oak_repo", "is_conifer": 0.0, "tint": Color(0.52, 0.64, 0.42), "bark_tint": Color(0.52, 0.64, 0.42), "seed": 5102, "imp": false, "share_imp": "saguaro_cactus_v0"},
		{"id": "palo_verde_v0", "species": "palo_verde", "biomes": ["desert_canyon"], "kind": "cosmo_desert_tree", "h": 6.5, "bark": "bark_birch_light", "leaf": "birch_repo", "is_conifer": 0.0, "tint": Color(0.88, 0.92, 0.62), "bark_tint": Color(0.62, 0.70, 0.46), "seed": 5201, "imp": true},
		{"id": "mesquite_v0", "species": "mesquite", "biomes": ["desert_canyon"], "kind": "cosmo_desert_tree", "h": 5.8, "bark": "bark_conifer_dark", "leaf": "birch_repo", "is_conifer": 0.0, "tint": Color(0.80, 0.86, 0.58), "bark_tint": Color(0.76, 0.68, 0.60), "seed": 5301, "imp": true},
		{"id": "yucca_agave_v0", "species": "yucca_agave", "biomes": ["desert_canyon"], "kind": "custom_rosette", "h": 1.65, "bark": "bark_oak", "leaf": "palm_frond", "is_conifer": 0.0, "tint": Color(0.70, 0.80, 0.66), "bark_tint": Color(0.70, 0.72, 0.60), "seed": 5401, "imp": false},
		{"id": "cholla_cactus_v0", "species": "cholla_cactus", "biomes": ["desert_canyon"], "kind": "custom_cholla", "h": 1.9, "bark": "bark_oak", "leaf": "oak_repo", "is_conifer": 0.0, "tint": Color(0.66, 0.72, 0.50), "bark_tint": Color(0.66, 0.72, 0.50), "seed": 5501, "imp": false},

		# --- Boreal / Nordic (3) ---
		{"id": "norway_spruce_v0", "species": "norway_spruce", "biomes": ["boreal_nordic"], "kind": "cosmo_spruce", "h": 18.5, "bark": "bark_conifer_dark", "leaf": "spruce_bough", "is_conifer": 1.0, "tint": Color(0.74, 0.82, 0.76), "bark_tint": Color(0.82, 0.74, 0.70), "seed": 6101, "imp": true},
		{"id": "scots_pine_v0", "species": "scots_pine", "biomes": ["boreal_nordic"], "kind": "cosmo_scots", "h": 16.0, "bark": "bark_fir_pine", "leaf": "conifer_bough", "is_conifer": 1.0, "tint": Color(0.80, 0.85, 0.76), "bark_tint": Color(1.10, 0.80, 0.62), "seed": 6201, "imp": true},
		{"id": "silver_birch_v0", "species": "silver_birch", "biomes": ["boreal_nordic"], "kind": "cosmo_birch", "h": 13.0, "bark": "repo_birch", "leaf": "birch_repo", "is_conifer": 0.0, "tint": Color(0.72, 0.80, 0.64), "bark_tint": Color(1.04, 1.02, 0.98), "seed": 6301, "imp": false, "share_imp": "paper_birch_v0"},
	]


func _load_tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	var tex: Texture2D = null
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	elif ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_tex_cache[path] = tex
	return tex


func _make_curve(pts: Array) -> Curve:
	var c := Curve.new()
	for p in pts:
		c.add_point(Vector2(float(p[0]), float(p[1])))
	return c


func _make_roots() -> Resource:
	var r = COSMO_BRANCH_LEVEL.new()
	r.count = 6
	r.start = 0.0
	r.end = 0.04
	r.angle = 68.0
	r.length = 0.18
	r.radius = 0.52
	r.segments = 4
	r.gnarl = 0.42
	r.up_force = -0.95
	return r


func _make_bark_mat(spec: Dictionary) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var base: String = BARK_PATHS.get(str(spec["bark"]), BARK_PATHS["bark_oak"])
	var alb := _load_tex(base + ("_albedo.png" if base.ends_with("bark_birch") else "/albedo.png"))
	var nrm := _load_tex(base + ("_normal.png" if base.ends_with("bark_birch") else "/normal.png"))
	var rgh := _load_tex(base + ("_roughness.png" if base.ends_with("bark_birch") else "/roughness.png"))
	mat.albedo_color = spec["bark_tint"]
	if alb != null: mat.albedo_texture = alb
	if nrm != null:
		mat.normal_enabled = true
		mat.normal_texture = nrm
		mat.normal_scale = 1.25
	if rgh != null:
		mat.roughness_texture = rgh
	mat.roughness = 0.88
	mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	mat.metallic_specular = 0.15
	mat.resource_name = "bark_" + str(spec["bark"])
	return mat


func _make_leaf_mat(spec: Dictionary) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var tex := _load_tex(LEAF_PATHS.get(str(spec["leaf"]), LEAF_PATHS["oak_repo"]))
	# Blue Spruce cool tint applied directly when using single airy pine_bough_albedo_ultra.png
	if str(spec["leaf"]) == "spruce_bough":
		mat.albedo_color = Color(spec["tint"].r * 0.80, spec["tint"].g * 0.96, minf(spec["tint"].b * 1.18, 1.0))
	else:
		mat.albedo_color = spec["tint"]
	if tex != null:
		mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.44
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.78 if float(spec["is_conifer"]) > 0.5 else 0.66
	mat.metallic_specular = 0.14
	mat.vertex_color_use_as_albedo = false
	mat.resource_name = "leaf_" + str(spec["leaf"])
	return mat


func _build_cosmo_mesh(spec: Dictionary, lod: int) -> ArrayMesh:
	var tree = COSMO_TREE_GEN_SCRIPT.new()
	tree.auto_generate = false
	tree.noise_seed = int(spec["seed"])
	tree.texel_density = 120.0
	tree.generate_lod = false
	tree.combine_trunk_and_foliage = false
	tree.collision_type = 0
	tree.foliage_collision_type = 0
	tree.create_trunk = true
	tree.create_foliage = true

	var kind: String = str(spec["kind"])
	var h: float = float(spec["h"])
	var tp = COSMO_TRUNK_PARAMS.new()
	# Minimum quality=1 prevents CosmoTreeGen mesh_utils.append_tube radial=0 crash on LOD2
	tp.quality = 2 if lod == 0 else 1
	# Organic fluted buttress trunk flare seats trunks directly into soil (no floating spider roots!)
	tp.flare = 0.72 if lod == 0 else 0.48
	tp.flare_height = 0.14
	tp.flare_lobes = 0.65
	tp.roots = null

	var fp = COSMO_FOLIAGE_PARAMS.new()
	fp.type = 2 # LEAVES
	fp.leaf_double = true
	fp.leaf_tip = true
	# Smooth 3D volumetric crown curvature + readable inner occlusion matching real photographic canopies
	fp.leaf_canopy_normals = 0.74
	fp.leaf_inner_ao = 0.30
	fp.leaf_size_variance = 0.50
	fp.leaf_aspect = 0.86

	var levels: Array = []
	var b_scale := 1.0 if lod == 0 else (0.72 if lod == 1 else 0.48)
	# More smaller airy twig clusters show individual leaves & sky peeking through the crown!
	var l_count := 14 if lod == 0 else (8 if lod == 1 else 4)
	var l_size_mul := 0.68 if lod == 0 else (0.90 if lod == 1 else 1.24)

	match kind:
		"cosmo_fir":
			tp.height = h * 0.96
			tp.radius_bottom = clampf(h * 0.026, 0.20, 0.44)
			tp.radius_top = 0.02; tp.lean = h * 0.012; tp.wobble = 0.06
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(9, int(round(16 * b_scale)))
			b0.terminal = true; b0.start = 0.14; b0.end = 0.97; b0.angle = 74.0
			b0.length = 0.34; b0.length_curve = _make_curve([[0.0, 1.0], [0.38, 0.80], [0.74, 0.42], [1.0, 0.08]])
			b0.radius = 0.34; b0.segments = 3 if lod == 0 else 2; b0.gnarl = 0.20; b0.up_force = -0.22
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 4 if lod == 0 else 2; b1.terminal = true; b1.start = 0.22; b1.end = 0.96
			b1.angle = 48.0; b1.length = 0.48; b1.radius = 0.44; b1.segments = 2 if lod == 0 else 1; b1.up_force = -0.10
			levels = [b0, b1]
			fp.leaf_count = maxi(5, int(round(13 * b_scale))); fp.leaf_size = h * 0.128 * l_size_mul; fp.leaf_start = 0.20; fp.leaf_angle = 46.0; fp.leaf_gravity = 0.24
		"cosmo_spruce":
			tp.height = h * 0.95
			tp.radius_bottom = clampf(h * 0.025, 0.18, 0.40)
			tp.radius_top = 0.02; tp.lean = h * 0.012; tp.wobble = 0.06
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(9, int(round(15 * b_scale)))
			b0.terminal = true; b0.start = 0.12; b0.end = 0.96; b0.angle = 76.0
			b0.length = 0.33; b0.length_curve = _make_curve([[0.0, 1.0], [0.42, 0.74], [0.78, 0.36], [1.0, 0.06]])
			b0.radius = 0.32; b0.segments = 3 if lod == 0 else 2; b0.gnarl = 0.16; b0.up_force = -0.20
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 4 if lod == 0 else 2; b1.terminal = true; b1.start = 0.20; b1.end = 0.96
			b1.angle = 46.0; b1.length = 0.46; b1.radius = 0.42; b1.segments = 2 if lod == 0 else 1; b1.up_force = -0.10
			levels = [b0, b1]
			fp.leaf_count = maxi(5, int(round(13 * b_scale))); fp.leaf_size = h * 0.126 * l_size_mul; fp.leaf_start = 0.18; fp.leaf_angle = 44.0; fp.leaf_gravity = 0.22
		"cosmo_pine", "cosmo_pine_wide", "cosmo_scots":
			var is_scots := (kind == "cosmo_scots")
			var is_wide := (kind == "cosmo_pine_wide")
			tp.height = h * 0.92
			tp.radius_bottom = clampf(h * 0.028, 0.20, 0.46)
			tp.radius_top = 0.035; tp.lean = h * (0.045 if is_scots else 0.025); tp.wobble = 0.14 if is_scots else 0.10
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(7, int(round((12 if is_wide else 13) * b_scale)))
			b0.terminal = true; b0.start = 0.44 if is_scots else 0.32; b0.end = 0.97; b0.angle = 72.0 if is_wide else 68.0
			b0.length = 0.44 if is_wide else 0.40
			b0.length_curve = _make_curve([[0.0, 0.78], [0.36, 1.0], [0.74, 0.62], [1.0, 0.22]])
			b0.radius = 0.38; b0.segments = 3 if lod == 0 else 2; b0.gnarl = 0.28; b0.up_force = 0.06 if is_scots else 0.02
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 4 if lod == 0 else 2; b1.terminal = true; b1.start = 0.22; b1.end = 0.96
			b1.angle = 46.0; b1.length = 0.50; b1.radius = 0.46; b1.segments = 2 if lod == 0 else 1; b1.up_force = 0.06
			levels = [b0, b1]
			fp.leaf_count = maxi(6, int(round(14 * b_scale))); fp.leaf_size = h * (0.140 if is_wide else 0.132) * l_size_mul; fp.leaf_start = 0.26; fp.leaf_angle = 44.0; fp.leaf_gravity = 0.16
		"cosmo_cypress":
			tp.height = h * 0.84
			tp.radius_bottom = clampf(h * 0.042, 0.24, 0.52)
			tp.radius_top = 0.07; tp.lean = h * 0.14; tp.wobble = 0.26
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(6, int(round(10 * b_scale)))
			b0.terminal = true; b0.start = 0.38; b0.end = 0.98; b0.angle = 72.0
			b0.length = 0.58; b0.length_curve = _make_curve([[0.0, 0.9], [0.6, 1.0], [1.0, 0.72]])
			b0.radius = 0.44; b0.segments = 3 if lod == 0 else 2; b0.gnarl = 0.44; b0.up_force = 0.14
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 4 if lod == 0 else 2; b1.terminal = true; b1.start = 0.22; b1.end = 0.96
			b1.angle = 50.0; b1.length = 0.54; b1.radius = 0.46; b1.segments = 2 if lod == 0 else 1; b1.up_force = 0.06
			levels = [b0, b1]
			fp.leaf_count = maxi(6, int(round(15 * b_scale))); fp.leaf_size = h * 0.165 * l_size_mul; fp.leaf_start = 0.24; fp.leaf_angle = 46.0; fp.leaf_gravity = 0.10
		"cosmo_live_oak":
			tp.height = h * 0.68
			tp.radius_bottom = clampf(h * 0.056, 0.36, 0.76)
			tp.radius_top = 0.10; tp.lean = h * 0.05; tp.wobble = 0.22
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(6, int(round(10 * b_scale)))
			b0.terminal = true; b0.start = 0.30; b0.end = 0.95; b0.angle = 68.0
			b0.length = 0.80; b0.radius = 0.50; b0.segments = 4 if lod == 0 else 2; b0.gnarl = 0.40; b0.up_force = 0.10
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 4 if lod == 0 else 3; b1.terminal = true; b1.start = 0.22; b1.end = 0.96
			b1.angle = 50.0; b1.length = 0.58; b1.radius = 0.46; b1.segments = 2 if lod == 0 else 1; b1.up_force = 0.06
			levels = [b0, b1]
			fp.leaf_count = maxi(7, int(round(18 * b_scale))); fp.leaf_size = h * 0.175 * l_size_mul; fp.leaf_start = 0.18; fp.leaf_angle = 50.0; fp.leaf_gravity = 0.26
		"cosmo_willow":
			tp.height = h * 0.50
			tp.radius_bottom = clampf(h * 0.048, 0.30, 0.62)
			tp.radius_top = 0.09; tp.lean = h * 0.04; tp.wobble = 0.16
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(8, int(round(12 * b_scale)))
			b0.terminal = true; b0.start = 0.42; b0.end = 0.90; b0.angle = 78.0
			b0.length = 0.78; b0.radius = 0.46; b0.segments = 4 if lod == 0 else 2; b0.gnarl = 0.24; b0.up_force = -0.34
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 5 if lod == 0 else 3; b1.terminal = true; b1.start = 0.14; b1.end = 0.98
			b1.angle = 48.0; b1.length = 0.72; b1.radius = 0.36; b1.segments = 3 if lod == 0 else 2; b1.up_force = -0.96
			levels = [b0, b1]
			fp.leaf_count = maxi(7, int(round(16 * b_scale))); fp.leaf_size = h * 0.205 * l_size_mul; fp.leaf_start = 0.10; fp.leaf_angle = 68.0; fp.leaf_gravity = 0.96
		"cosmo_birch", "cosmo_multistem":
			tp.height = h * 0.88
			tp.radius_bottom = clampf(h * 0.024, 0.14, 0.30)
			tp.radius_top = 0.02; tp.lean = h * 0.045; tp.wobble = 0.15
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(4, int(round(8 * b_scale)))
			b0.terminal = true; b0.start = 0.32; b0.end = 0.94; b0.angle = 46.0
			b0.length = 0.40; b0.radius = 0.38; b0.segments = 3 if lod == 0 else 2; b0.gnarl = 0.22; b0.up_force = 0.26
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 3 if lod == 0 else 2; b1.terminal = true; b1.start = 0.28; b1.end = 0.96
			b1.angle = 42.0; b1.length = 0.48; b1.radius = 0.44; b1.segments = 2 if lod == 0 else 1; b1.up_force = 0.12
			levels = [b0, b1]
			fp.leaf_count = l_count; fp.leaf_size = h * 0.175 * l_size_mul; fp.leaf_start = 0.28; fp.leaf_angle = 44.0; fp.leaf_gravity = 0.22
		"cosmo_desert_tree":
			tp.height = h * 0.65
			tp.radius_bottom = clampf(h * 0.042, 0.16, 0.36)
			tp.radius_top = 0.04; tp.lean = h * 0.08; tp.wobble = 0.26
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(4, int(round(6 * b_scale)))
			b0.terminal = true; b0.start = 0.26; b0.end = 0.95; b0.angle = 62.0
			b0.length = 0.66; b0.radius = 0.48; b0.segments = 3 if lod == 0 else 2; b0.gnarl = 0.44; b0.up_force = 0.20
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 3 if lod == 0 else 2; b1.terminal = true; b1.start = 0.32; b1.end = 0.96
			b1.angle = 52.0; b1.length = 0.54; b1.radius = 0.42; b1.segments = 2 if lod == 0 else 1; b1.up_force = 0.10
			levels = [b0, b1]
			fp.leaf_count = maxi(2, l_count - 1); fp.leaf_size = h * 0.21 * l_size_mul; fp.leaf_start = 0.38; fp.leaf_angle = 48.0; fp.leaf_gravity = 0.14
		"cosmo_shrub":
			tp.height = h * 0.45
			tp.radius_bottom = 0.06; tp.radius_top = 0.015; tp.lean = 0.05; tp.wobble = 0.14
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(4, int(round(8 * b_scale)))
			b0.terminal = true; b0.start = 0.12; b0.end = 0.94; b0.angle = 64.0
			b0.length = 0.92; b0.radius = 0.40; b0.segments = 2; b0.gnarl = 0.30; b0.up_force = 0.28
			levels = [b0]
			fp.leaf_count = l_count; fp.leaf_size = h * 0.52 * l_size_mul; fp.leaf_start = 0.20; fp.leaf_angle = 48.0; fp.leaf_gravity = 0.15
		_: # cosmo_oak, cosmo_maple
			var is_maple := (kind == "cosmo_maple")
			tp.height = h * 0.78
			tp.radius_bottom = clampf(h * 0.044, 0.24, 0.56)
			tp.radius_top = 0.06; tp.lean = h * 0.032; tp.wobble = 0.14
			var b0 = COSMO_BRANCH_LEVEL.new()
			b0.count = maxi(6, int(round((10 if is_maple else 9) * b_scale)))
			b0.terminal = true; b0.start = 0.34; b0.end = 0.95; b0.angle = 58.0 if is_maple else 64.0
			b0.length = 0.56 if is_maple else 0.60; b0.radius = 0.46; b0.segments = 3 if lod == 0 else 2; b0.gnarl = 0.28; b0.up_force = 0.24
			var b1 = COSMO_BRANCH_LEVEL.new()
			b1.count = 4 if lod == 0 else 3; b1.terminal = true; b1.start = 0.22; b1.end = 0.96
			b1.angle = 48.0; b1.length = 0.56; b1.radius = 0.46; b1.segments = 2 if lod == 0 else 1; b1.up_force = 0.16
			levels = [b0, b1]
			fp.leaf_count = maxi(7, int(round(17 * b_scale))); fp.leaf_size = h * 0.165 * l_size_mul; fp.leaf_start = 0.18; fp.leaf_angle = 46.0; fp.leaf_gravity = 0.14

	var typed_levels: Array[CosmoBranchLevel] = []
	for lv in levels:
		typed_levels.append(lv)
	tree.trunk_params = tp
	tree.branch_levels = typed_levels
	tree.foliage_params = fp

	var result = COSMO_TREE_BUILDER.build(tree)
	tree.free()
	var trunk_mesh: ArrayMesh = null
	var foliage_mesh: ArrayMesh = null
	if result != null and result.lods.size() > 0:
		trunk_mesh = result.lods[0].meshes.get(COSMO_TREE_BUILDER.Part.TRUNK, null)
		foliage_mesh = result.lods[0].meshes.get(COSMO_TREE_BUILDER.Part.FOLIAGE, null)
	if foliage_mesh != null and lod <= 1:
		var is_con := float(spec["is_conifer"]) > 0.5
		foliage_mesh = _curve_and_cup_foliage_cards(
			foliage_mesh,
			0.14 if is_con else 0.11,
			0.19 if is_con else 0.15,
			0.24 if is_con else 0.19,
			lod == 0
		)

	return _assemble_mesh(trunk_mesh, foliage_mesh, _make_bark_mat(spec), _make_leaf_mat(spec), str(spec["id"]) + "_lod%d" % lod, kind != "cosmo_shrub")


## Subdivides CosmoTreeGen's flat 4-vertex quads into 3D arched, drooping, V-cupped botanical sprays
## (3x3 at LOD0, 3x2 V-cup at LOD1) so cards never read as flat rectangular posters edge-on!
func _curve_and_cup_foliage_cards(src: ArrayMesh, arch_frac: float, droop_frac: float, cup_frac: float, high_detail: bool) -> ArrayMesh:
	if src == null or src.get_surface_count() == 0:
		return src
	var arr := src.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr.size() > Mesh.ARRAY_TEX_UV and arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	if verts.size() < 4 or verts.size() % 4 != 0:
		return src

	var new_v := PackedVector3Array()
	var new_n := PackedVector3Array()
	var new_uv := PackedVector2Array()
	var new_c := PackedColorArray()
	var new_idx := PackedInt32Array()

	var rows := 3 if high_detail else 2
	var cols_g := 3

	for q in range(0, verts.size(), 4):
		var v0 := verts[q]
		var v1 := verts[q + 1]
		var v2 := verts[q + 2]
		var v3 := verts[q + 3]
		var u_vec := v1 - v0
		var v_vec := v3 - v0
		var w := u_vec.length()
		var l := v_vec.length()
		if w < 0.001 or l < 0.001:
			continue
		var avg_n := Vector3.UP
		if norms.size() >= q + 4:
			avg_n = (norms[q] + norms[q + 1] + norms[q + 2] + norms[q + 3]).normalized()
		var card_n := u_vec.cross(v_vec).normalized()
		if card_n.dot(avg_n) < 0.0:
			card_n = -card_n
		var u_dir := u_vec / w
		var v_dir := v_vec / l
		# Deterministic subtle +/- roll twist per card so neighboring sprays break out of parallel flat planes
		var h_seed: float = sin(float(q) * 12.9898 + 78.233) * 43758.5453
		var twist_rad: float = (h_seed - floorf(h_seed) - 0.5) * 0.44
		var twist_s: float = sin(twist_rad)

		var base_i := new_v.size()
		for ir in range(rows):
			var vt := float(ir) / float(rows - 1)
			var arch := sin(vt * PI) * arch_frac * l - (vt * vt) * droop_frac * l
			var d_arch := (cos(vt * PI) * PI * arch_frac - 2.0 * vt * droop_frac) * 0.65
			for ic in range(cols_g):
				var ut := float(ic) / float(cols_g - 1)
				var su := ut * 2.0 - 1.0
				var cup := -su * su * cup_frac * w
				var twist := su * vt * w * 0.28 * twist_s
				var p := v0 + u_vec * ut + v_vec * vt + card_n * (arch + cup + twist)
				new_v.append(p)
				new_uv.append(Vector2(ut, 1.0 - vt))
				# Bilinear interpolate baked ellipsoid normal & vertex AO from CosmoTreeGen
				var bn := avg_n
				if norms.size() >= q + 4:
					var nb := norms[q].lerp(norms[q + 1], ut)
					var nt := norms[q + 3].lerp(norms[q + 2], ut)
					bn = nb.lerp(nt, vt).normalized()
				var local_n := (card_n - u_dir * (su * cup_frac * 2.8 + vt * twist_s * 0.55) - v_dir * d_arch).normalized()
				new_n.append(bn.lerp(local_n, 0.52).normalized())
				var bc := Color.WHITE
				if cols.size() >= q + 4:
					var cb := cols[q].lerp(cols[q + 1], ut)
					var ct := cols[q + 3].lerp(cols[q + 2], ut)
					bc = cb.lerp(ct, vt)
				new_c.append(bc)

		for ir in range(rows - 1):
			for ic in range(cols_g - 1):
				var a := base_i + ir * cols_g + ic
				var b := a + 1
				var c := a + cols_g + 1
				var d := a + cols_g
				new_idx.append_array(PackedInt32Array([a, d, c, a, c, b]))

	var out_arr := []
	out_arr.resize(Mesh.ARRAY_MAX)
	out_arr[Mesh.ARRAY_VERTEX] = new_v
	out_arr[Mesh.ARRAY_NORMAL] = new_n
	out_arr[Mesh.ARRAY_TEX_UV] = new_uv
	out_arr[Mesh.ARRAY_COLOR] = new_c
	out_arr[Mesh.ARRAY_INDEX] = new_idx
	var out_mesh := ArrayMesh.new()
	out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arr)
	return out_mesh


func _add_curved_tube(st: SurfaceTool, pts: Array[Vector3], radii: Array[float], sides: int, rib_amp: float = 0.0, rib_count: int = 0) -> void:
	var n := pts.size()
	if n < 2:
		return
	var rings: Array = []
	var prev_right := Vector3.RIGHT
	for i in range(n):
		var fwd := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		if absf(fwd.dot(prev_right)) > 0.92:
			prev_right = Vector3.FORWARD
		var right := (prev_right - fwd * prev_right.dot(fwd)).normalized()
		var side := fwd.cross(right).normalized()
		prev_right = right
		var ring: Array[Vector3] = []
		var r := radii[i]
		for s in range(sides + 1):
			var ang := float(s) / float(sides) * TAU
			var rib := 1.0 + rib_amp * cos(ang * float(rib_count)) if rib_count > 0 else 1.0
			ring.append(pts[i] + (right * cos(ang) + side * sin(ang)) * (r * rib))
		rings.append(ring)

	for i in range(n - 1):
		var v0 := float(i) / float(n - 1) * 4.0
		var v1 := float(i + 1) / float(n - 1) * 4.0
		for s in range(sides):
			var u0 := float(s) / float(sides) * 2.0
			var u1 := float(s + 1) / float(sides) * 2.0
			var p00: Vector3 = rings[i][s]
			var p10: Vector3 = rings[i][s + 1]
			var p01: Vector3 = rings[i + 1][s]
			var p11: Vector3 = rings[i + 1][s + 1]
			var tn: Vector3 = (p10 - p00).cross(p01 - p00).normalized()
			if tn.length_squared() < 0.01: tn = Vector3.UP
			st.set_normal(tn); st.set_uv(Vector2(u0, v0)); st.set_color(Color.WHITE); st.add_vertex(p00)
			st.set_normal(tn); st.set_uv(Vector2(u1, v0)); st.set_color(Color.WHITE); st.add_vertex(p10)
			st.set_normal(tn); st.set_uv(Vector2(u1, v1)); st.set_color(Color.WHITE); st.add_vertex(p11)
			st.set_normal(tn); st.set_uv(Vector2(u0, v0)); st.set_color(Color.WHITE); st.add_vertex(p00)
			st.set_normal(tn); st.set_uv(Vector2(u1, v1)); st.set_color(Color.WHITE); st.add_vertex(p11)
			st.set_normal(tn); st.set_uv(Vector2(u0, v1)); st.set_color(Color.WHITE); st.add_vertex(p01)


func _add_dome_cap(st: SurfaceTool, center: Vector3, up_dir: Vector3, radius: float, sides: int, rib_amp: float = 0.0, rib_count: int = 0) -> void:
	var rings := 5
	var up := up_dir.normalized()
	var helper := Vector3.RIGHT if absf(up.y) > 0.92 else Vector3.UP
	var right := up.cross(helper).normalized()
	var fwd := up.cross(right).normalized()
	for ri in range(rings):
		var p0 := float(ri) / float(rings) * (PI * 0.5)
		var p1 := float(ri + 1) / float(rings) * (PI * 0.5)
		var r0 := cos(p0) * radius
		var r1 := cos(p1) * radius
		var y0 := sin(p0) * radius * 0.95
		var y1 := sin(p1) * radius * 0.95
		var damp0 := (1.0 - float(ri) / float(rings))
		var damp1 := (1.0 - float(ri + 1) / float(rings))
		for s in range(sides):
			var a0 := float(s) / float(sides) * TAU
			var a1 := float(s + 1) / float(sides) * TAU
			var rb00 := 1.0 + rib_amp * damp0 * cos(a0 * float(rib_count)) if rib_count > 0 else 1.0
			var rb10 := 1.0 + rib_amp * damp0 * cos(a1 * float(rib_count)) if rib_count > 0 else 1.0
			var rb01 := 1.0 + rib_amp * damp1 * cos(a0 * float(rib_count)) if rib_count > 0 else 1.0
			var rb11 := 1.0 + rib_amp * damp1 * cos(a1 * float(rib_count)) if rib_count > 0 else 1.0
			var q00 := center + up * y0 + (right * cos(a0) + fwd * sin(a0)) * (r0 * rb00)
			var q10 := center + up * y0 + (right * cos(a1) + fwd * sin(a1)) * (r0 * rb10)
			var q01 := center + up * y1 + (right * cos(a0) + fwd * sin(a0)) * (r1 * rb01)
			var q11 := center + up * y1 + (right * cos(a1) + fwd * sin(a1)) * (r1 * rb11)
			var dn := (q00 - center).normalized()
			st.set_normal(dn); st.set_uv(Vector2(float(s)/sides, 1.0)); st.set_color(Color.WHITE); st.add_vertex(q00)
			st.set_normal(dn); st.set_uv(Vector2(float(s+1)/sides, 1.0)); st.set_color(Color.WHITE); st.add_vertex(q10)
			st.set_normal(dn); st.set_uv(Vector2(float(s+1)/sides, 0.5)); st.set_color(Color.WHITE); st.add_vertex(q11)
			st.set_normal(dn); st.set_uv(Vector2(float(s)/sides, 1.0)); st.set_color(Color.WHITE); st.add_vertex(q00)
			st.set_normal(dn); st.set_uv(Vector2(float(s+1)/sides, 0.5)); st.set_color(Color.WHITE); st.add_vertex(q11)
			st.set_normal(dn); st.set_uv(Vector2(float(s)/sides, 0.5)); st.set_color(Color.WHITE); st.add_vertex(q01)


func _build_custom_mesh(spec: Dictionary, lod: int) -> ArrayMesh:
	var kind: String = str(spec["kind"])
	var h: float = float(spec["h"])
	var rng := RandomNumberGenerator.new()
	rng.seed = int(spec["seed"])

	var st_trunk := SurfaceTool.new(); st_trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_leaf := SurfaceTool.new(); st_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var has_trunk := false
	var has_leaf := false
	var is_geom_3d_leaf := false
	var sides := 20 if lod == 0 else (12 if lod == 1 else 8)

	if kind == "custom_palm":
		# TRUE 3D Sabal Palm: ringed curved trunk + 26 arched fronds, each built from 30 individual 3D leaflets!
		has_trunk = true; has_leaf = true; is_geom_3d_leaf = true
		var curve_x := rng.randf_range(-0.95, 0.95)
		var curve_z := rng.randf_range(-0.95, 0.95)
		var pts: Array[Vector3] = []
		var rads: Array[float] = []
		for i in range(15):
			var t := float(i) / 14.0
			pts.append(Vector3(curve_x * t * t, -0.35 + t * h, curve_z * t * t))
			var boot := 1.18 if t > 0.92 else 1.0
			rads.append(lerpf(0.30, 0.17, t) * boot * (1.0 + 0.06 * sin(t * TAU * 11.0)))
		_add_curved_tube(st_trunk, pts, rads, 14 if lod == 0 else 9)
		var crown := pts[pts.size() - 1]
		var frond_cnt := 26 if lod == 0 else (16 if lod == 1 else 10)
		var leaflet_pairs := 14 if lod == 0 else (8 if lod == 1 else 5)
		for fi in range(frond_cnt):
			var yaw := float(fi) / float(frond_cnt) * TAU + rng.randf_range(-0.14, 0.14)
			var tier := fi % 4
			var pitch0 := 0.92 - float(tier) * 0.34
			var flen := h * rng.randf_range(0.28, 0.37)
			var fdir := Vector3(cos(yaw), 0.0, sin(yaw))
			var fside := Vector3(-sin(yaw), 0.0, cos(yaw))
			# Curved woody central rachis stem
			var r_pts: Array[Vector3] = []
			var r_rad: Array[float] = []
			for si in range(7):
				var t := float(si) / 6.0
				var arc_y := sin(t * 2.15) * flen * (0.28 + pitch0 * 0.24) - t * t * flen * (0.44 - pitch0 * 0.18)
				r_pts.append(crown + fdir * (t * flen) + Vector3.UP * arc_y)
				r_rad.append(lerpf(0.045, 0.008, t))
			_add_curved_tube(st_leaf, r_pts, r_rad, 4)
			# Individual 3D V-drooping leaflets along both sides of the rachis (airy sky gaps!)
			for li in range(leaflet_pairs):
				var t := lerpf(0.14, 0.96, float(li) / float(maxi(leaflet_pairs - 1, 1)))
				var idx_f := t * 6.0
				var i0 := mini(int(idx_f), 5)
				var base_p := r_pts[i0].lerp(r_pts[i0 + 1], idx_f - float(i0))
				var tang := (r_pts[i0 + 1] - r_pts[i0]).normalized()
				var llen := flen * (0.14 + 0.26 * sin(t * PI)) * rng.randf_range(0.86, 1.12)
				var lwid := llen * 0.115
				for sgn: float in [-1.0, 1.0]:
					var ldir: Vector3 = (fside * sgn * 0.86 + tang * 0.42 + Vector3.UP * (0.18 - t * 0.30)).normalized()
					var mid_p: Vector3 = base_p + ldir * (llen * 0.54) + Vector3.UP * (llen * 0.06)
					var tip_p: Vector3 = base_p + ldir * llen - Vector3.UP * (llen * 0.26)
					var ln: Vector3 = (Vector3.UP * 0.82 + fside * sgn * 0.25 + fdir * 0.20).normalized()
					var perp := tang * lwid * 0.5
					var ao := Color(lerpf(0.76, 1.0, t), 1.0, 1.0, 1.0)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0, 1)); st_leaf.set_color(ao); st_leaf.add_vertex(base_p - perp)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(1, 1)); st_leaf.set_color(ao); st_leaf.add_vertex(base_p + perp)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0.8, 0.4)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + perp * 0.85)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0, 1)); st_leaf.set_color(ao); st_leaf.add_vertex(base_p - perp)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0.8, 0.4)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + perp * 0.85)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0.2, 0.4)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p - perp * 0.85)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0.2, 0.4)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p - perp * 0.85)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0.8, 0.4)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + perp * 0.85)
					st_leaf.set_normal(ln); st_leaf.set_uv(Vector2(0.5, 0.0)); st_leaf.set_color(ao); st_leaf.add_vertex(tip_p)

	elif kind == "custom_willow":
		# TRUE Salix babylonica Weeping Willow matching photo ref:
		# gnarled leaning trunk -> 6 broad arching primary boughs -> 18 secondary arches
		# -> dense graceful cascading vertical curtains of willow whips!
		has_trunk = true; has_leaf = true
		var tr_pts: Array[Vector3] = []
		var tr_r: Array[float] = []
		var lean_x := 0.85; var lean_z := -0.35
		for i in range(10):
			var t := float(i) / 9.0
			tr_pts.append(Vector3(lean_x * t * t + sin(t * 2.4) * 0.14, -1.6 + t * (h * 0.34 + 1.6), lean_z * t * t + cos(t * 2.1) * 0.08))
			var flare := 1.48 if t < 0.18 else 1.0
			tr_r.append(lerpf(0.62, 0.32, t) * flare)
		_add_curved_tube(st_trunk, tr_pts, tr_r, 14 if lod == 0 else 9)
		var fork_pt := tr_pts[tr_pts.size() - 1]
		var anchors: Array[Dictionary] = []
		var limbs := 6
		for li in range(limbs):
			var yaw := float(li) / float(limbs) * TAU + rng.randf_range(-0.22, 0.22)
			var d := Vector3(cos(yaw), 0.0, sin(yaw))
			var l_len := h * rng.randf_range(0.36, 0.46)
			var l_pts: Array[Vector3] = []
			var l_rad: Array[float] = []
			var p0 := fork_pt - Vector3.UP * rng.randf_range(0.1, 0.6)
			var p1 := p0 + d * (l_len * 0.36) + Vector3.UP * (h * rng.randf_range(0.28, 0.38))
			var p2 := p0 + d * (l_len * 0.82) + Vector3.UP * (h * rng.randf_range(0.42, 0.54))
			var p3 := p0 + d * l_len + Vector3.UP * (h * rng.randf_range(0.26, 0.36))
			for si in range(7):
				var t := float(si) / 6.0; var u := 1.0 - t
				var pt: Vector3 = u*u*u*p0 + 3.0*u*u*t*p1 + 3.0*u*t*t*p2 + t*t*t*p3
				l_pts.append(pt)
				l_rad.append(lerpf(0.24, 0.08, t))
				if t >= 0.45:
					anchors.append({"pos": pt, "out": d, "tier": 0.4})
			_add_curved_tube(st_trunk, l_pts, l_rad, 8 if lod == 0 else 6)
			for bi in range(3):
				var b_t := 0.35 + float(bi) * 0.28
				var bi0 := mini(int(b_t * 6.0), 5)
				var bp0 := l_pts[bi0]
				var b_yaw := yaw + (float(bi) - 1.0) * 0.68 + rng.randf_range(-0.18, 0.18)
				var bd := Vector3(cos(b_yaw), 0.0, sin(b_yaw))
				var blen := h * rng.randf_range(0.22, 0.36)
				var bp1 := bp0 + bd * (blen * 0.42) + Vector3.UP * (h * rng.randf_range(0.10, 0.22))
				var bp2 := bp0 + bd * (blen * 0.88) + Vector3.UP * (h * rng.randf_range(0.08, 0.16))
				var bp3 := bp0 + bd * blen - Vector3.UP * (h * rng.randf_range(0.04, 0.14))
				var s_pts: Array[Vector3] = []
				var s_rad: Array[float] = []
				for si in range(5):
					var t := float(si) / 4.0; var u := 1.0 - t
					var pt: Vector3 = u*u*u*bp0 + 3.0*u*u*t*bp1 + 3.0*u*t*t*bp2 + t*t*t*bp3
					s_pts.append(pt)
					s_rad.append(lerpf(0.08, 0.025, t))
					if t >= 0.20:
						var rad_f := Vector2(pt.x - fork_pt.x, pt.z - fork_pt.z).length() / (h * 0.52)
						anchors.append({"pos": pt, "out": bd, "tier": clampf(rad_f, 0.15, 1.0)})
				_add_curved_tube(st_trunk, s_pts, s_rad, 6 if lod == 0 else 4)

		var curtain_cnt := 172 if lod == 0 else (88 if lod == 1 else 44)
		var segs_v := 4 if lod == 0 else 2
		for ci in range(curtain_cnt):
			var is_crown_cap := (ci >= (curtain_cnt - (36 if lod == 0 else 18)))
			var anc: Dictionary = anchors[rng.randi() % anchors.size()]
			var base_p: Vector3 = (anc["pos"] as Vector3) + Vector3(rng.randf_range(-0.65, 0.65), rng.randf_range(0.55, 1.35) if is_crown_cap else rng.randf_range(0.10, 0.75), rng.randf_range(-0.65, 0.65))
			var out_d: Vector3 = (anc["out"] as Vector3)
			out_d.y = 0.0
			if out_d.length_squared() < 0.01: out_d = Vector3(1, 0, 0)
			out_d = out_d.normalized()
			var c_yaw := rng.randf() * TAU
			var side_d := Vector3(cos(c_yaw), 0.0, sin(c_yaw))
			var face_n := side_d.cross(Vector3.UP).normalized()
			var tier_r := float(anc["tier"])
			var c_w := rng.randf_range(2.4, 4.0) if is_crown_cap else rng.randf_range(2.2, 3.8)
			var max_drop := maxf(base_p.y - rng.randf_range(0.35, 1.6), 2.4)
			var c_len := rng.randf_range(2.8, 4.6) if is_crown_cap else clampf(lerpf(h * 0.30, h * 0.64, tier_r) * rng.randf_range(0.80, 1.18), 2.4, max_drop)
			var sway_x := rng.randf_range(-0.55, 0.55)
			var bow_out := rng.randf_range(0.45, 1.15)
			var cup_w := c_w * 0.22
			var crown_center := Vector3(fork_pt.x, h * 0.42, fork_pt.z)
			for si in range(segs_v):
				var t0 := float(si) / float(segs_v)
				var t1 := float(si + 1) / float(segs_v)
				var p_c0 := base_p + out_d * (bow_out * sin(t0 * 1.45)) + Vector3(sway_x * t0 * t0, -c_len * t0, sway_x * 0.5 * t0 * t0)
				var p_c1 := base_p + out_d * (bow_out * sin(t1 * 1.45)) + Vector3(sway_x * t1 * t1, -c_len * t1, sway_x * 0.5 * t1 * t1)
				var w0 := c_w * 0.5 * lerpf(0.86, 1.08, t0)
				var w1 := c_w * 0.5 * lerpf(0.86, 1.08, t1)
				var n_mid0 := (p_c0 - crown_center).normalized().lerp(Vector3.UP * 0.5 + out_d * 0.5, 0.38).normalized()
				var n_mid1 := (p_c1 - crown_center).normalized().lerp(Vector3.UP * 0.5 + out_d * 0.5, 0.38).normalized()
				var ao0 := Color(lerpf(0.68, 1.0, clampf(tier_r * 0.8 + (1.0 - t0) * 0.35, 0.0, 1.0)), 1.0, 1.0, 1.0)
				var ao1 := Color(lerpf(0.64, 0.98, clampf(tier_r * 0.8 + (1.0 - t1) * 0.35, 0.0, 1.0)), 1.0, 1.0, 1.0)
				var l0 := p_c0 - side_d * w0 - face_n * cup_w
				var r0 := p_c0 + side_d * w0 - face_n * cup_w
				var l1 := p_c1 - side_d * w1 - face_n * cup_w
				var r1 := p_c1 + side_d * w1 - face_n * cup_w
				st_leaf.set_normal(n_mid0); st_leaf.set_uv(Vector2(0.0, t0)); st_leaf.set_color(ao0); st_leaf.add_vertex(l0)
				st_leaf.set_normal(n_mid0); st_leaf.set_uv(Vector2(0.5, t0)); st_leaf.set_color(ao0); st_leaf.add_vertex(p_c0)
				st_leaf.set_normal(n_mid1); st_leaf.set_uv(Vector2(0.5, t1)); st_leaf.set_color(ao1); st_leaf.add_vertex(p_c1)
				st_leaf.set_normal(n_mid0); st_leaf.set_uv(Vector2(0.0, t0)); st_leaf.set_color(ao0); st_leaf.add_vertex(l0)
				st_leaf.set_normal(n_mid1); st_leaf.set_uv(Vector2(0.5, t1)); st_leaf.set_color(ao1); st_leaf.add_vertex(p_c1)
				st_leaf.set_normal(n_mid1); st_leaf.set_uv(Vector2(0.0, t1)); st_leaf.set_color(ao1); st_leaf.add_vertex(l1)
				st_leaf.set_normal(n_mid0); st_leaf.set_uv(Vector2(0.5, t0)); st_leaf.set_color(ao0); st_leaf.add_vertex(p_c0)
				st_leaf.set_normal(n_mid0); st_leaf.set_uv(Vector2(1.0, t0)); st_leaf.set_color(ao0); st_leaf.add_vertex(r0)
				st_leaf.set_normal(n_mid1); st_leaf.set_uv(Vector2(1.0, t1)); st_leaf.set_color(ao1); st_leaf.add_vertex(r1)
				st_leaf.set_normal(n_mid0); st_leaf.set_uv(Vector2(0.5, t0)); st_leaf.set_color(ao0); st_leaf.add_vertex(p_c0)
				st_leaf.set_normal(n_mid1); st_leaf.set_uv(Vector2(1.0, t1)); st_leaf.set_color(ao1); st_leaf.add_vertex(r1)
				st_leaf.set_normal(n_mid1); st_leaf.set_uv(Vector2(0.5, t1)); st_leaf.set_color(ao1); st_leaf.add_vertex(p_c1)

	elif kind == "custom_saguaro":
		has_trunk = true
		var sag_sides := 32 if lod == 0 else (18 if lod == 1 else 10)
		var main_pts: Array[Vector3] = []
		var main_r: Array[float] = []
		var segs_m := 18 if lod == 0 else 10
		for i in range(segs_m):
			var t := float(i) / float(segs_m - 1)
			main_pts.append(Vector3(sin(t * 2.2) * 0.05, -0.55 + t * (h + 0.15), cos(t * 1.9) * 0.04))
			var bulge := sin(clampf(t, 0.04, 0.98) * PI * 0.92)
			main_r.append(lerpf(0.27, 0.37, bulge))
		_add_curved_tube(st_trunk, main_pts, main_r, sag_sides, 0.135, 16)
		_add_dome_cap(st_trunk, main_pts[main_pts.size() - 1], Vector3.UP, main_r[main_r.size() - 1], sag_sides, 0.12, 16)
		var arm_cnt := 2 if h < 8.5 else 3
		for ai in range(arm_cnt):
			var ang := float(ai) * TAU / float(arm_cnt) + rng.randf_range(-0.35, 0.35)
			var y_join := h * rng.randf_range(0.32, 0.56)
			var reach := rng.randf_range(0.92, 1.32)
			var rise := h * rng.randf_range(0.28, 0.42)
			var d := Vector3(cos(ang), 0.0, sin(ang))
			var p0 := Vector3(0, y_join, 0)
			var p1 := Vector3(0, y_join - 0.10, 0) + d * (reach * 0.86)
			var p2 := Vector3(0, y_join + rise * 0.36, 0) + d * (reach * 1.06)
			var p3 := Vector3(0, y_join + rise, 0) + d * (reach * 0.96)
			var apts: Array[Vector3] = []
			var ar: Array[float] = []
			var a_segs := 16 if lod == 0 else 9
			for si in range(a_segs):
				var t := float(si) / float(a_segs - 1)
				var u := 1.0 - t
				apts.append(u*u*u*p0 + 3.0*u*u*t*p1 + 3.0*u*t*t*p2 + t*t*t*p3)
				ar.append(lerpf(0.14, 0.24, sin(t * PI * 0.72 + 0.30)))
			var arm_sides := 24 if lod == 0 else (14 if lod == 1 else 8)
			_add_curved_tube(st_trunk, apts, ar, arm_sides, 0.135, 12)
			_add_dome_cap(st_trunk, apts[apts.size() - 1], (apts[apts.size() - 1] - apts[apts.size() - 2]).normalized(), ar[ar.size() - 1], arm_sides, 0.12, 12)

	elif kind == "custom_cholla":
		has_trunk = true
		var base_pts: Array[Vector3] = []
		var base_r: Array[float] = []
		for i in range(8):
			var t := float(i) / 7.0
			base_pts.append(Vector3(sin(t * 2.8) * 0.06, -0.35 + t * (h * 0.56), cos(t * 2.4) * 0.05))
			base_r.append(lerpf(0.095, 0.072, t))
		_add_curved_tube(st_trunk, base_pts, base_r, 14, 0.08, 10)
		_add_dome_cap(st_trunk, base_pts[base_pts.size() - 1], Vector3.UP, base_r[base_r.size() - 1], 14, 0.08, 10)
		var main_arms := 5 if lod == 0 else 4
		for ai in range(main_arms):
			var ang := float(ai) / float(main_arms) * TAU + rng.randf_range(-0.28, 0.28)
			var start_p := base_pts[clampi(4 + (ai % 4), 3, 7)]
			var d := Vector3(cos(ang), 0.35 + rng.randf_range(0.05, 0.45), sin(ang)).normalized()
			var seg_len := h * rng.randf_range(0.24, 0.34)
			var j1_pts: Array[Vector3] = []
			var j1_r: Array[float] = []
			for si in range(7):
				var t := float(si) / 6.0
				j1_pts.append(start_p + d * (t * seg_len) + Vector3.UP * (t * t * 0.14))
				j1_r.append(lerpf(0.048, 0.078, sin(t * PI * 0.85 + 0.15)))
			_add_curved_tube(st_trunk, j1_pts, j1_r, 12 if lod == 0 else 8, 0.12, 8)
			var tip1 := j1_pts[j1_pts.size() - 1]
			_add_dome_cap(st_trunk, tip1, d, j1_r[j1_r.size() - 1], 12 if lod == 0 else 8, 0.10, 8)
			var sub_cnt := 3 if lod == 0 else 2
			for sbi in range(sub_cnt):
				var sb_ang := ang + (float(sbi) - 1.0) * 0.95 + rng.randf_range(-0.3, 0.3)
				var sd := Vector3(cos(sb_ang) * 0.72, rng.randf_range(0.25, 0.95), sin(sb_ang) * 0.72).normalized()
				var s_len := h * rng.randf_range(0.18, 0.28)
				var j2_pts: Array[Vector3] = []
				var j2_r: Array[float] = []
				var sp0 := tip1 - d * 0.05
				for si in range(7):
					var t := float(si) / 6.0
					j2_pts.append(sp0 + sd * (t * s_len) + Vector3.UP * (sin(t * PI * 0.7) * 0.06))
					j2_r.append(lerpf(0.036, 0.074, sin(clampf(t, 0.08, 0.96) * PI)))
				_add_curved_tube(st_trunk, j2_pts, j2_r, 10 if lod == 0 else 7, 0.12, 7)
				_add_dome_cap(st_trunk, j2_pts[j2_pts.size() - 1], sd, j2_r[j2_r.size() - 1], 10 if lod == 0 else 7, 0.10, 7)

	elif kind == "custom_rosette":
		has_leaf = true; is_geom_3d_leaf = true
		var is_yucca := str(spec["species"]).contains("yucca")
		if is_yucca:
			var blades := 56 if lod == 0 else (30 if lod == 1 else 16)
			for bi in range(blades):
				var yaw := float(bi) * 2.39996 + rng.randf_range(-0.06, 0.06)
				var tier := float(bi) / float(maxi(blades - 1, 1))
				var elev := lerpf(1.32, 0.18, tier)
				var blen := h * lerpf(0.66, 1.24, tier) * rng.randf_range(0.92, 1.08)
				var bwid := blen * 0.115
				var d := Vector3(cos(yaw), 0.0, sin(yaw))
				var s := Vector3(-sin(yaw), 0.0, cos(yaw))
				var segs_b := 5 if lod == 0 else 3
				for si in range(segs_b):
					var t0 := float(si) / float(segs_b)
					var t1 := float(si + 1) / float(segs_b)
					var arch0 := blen * (elev * t0 - 0.36 * t0 * t0 * (1.0 - tier * 0.35))
					var arch1 := blen * (elev * t1 - 0.36 * t1 * t1 * (1.0 - tier * 0.35))
					var c0 := d * (blen * t0 * (0.36 + 0.64 * (1.0 - elev * 0.42))) + Vector3.UP * maxf(arch0, 0.02)
					var c1 := d * (blen * t1 * (0.36 + 0.64 * (1.0 - elev * 0.42))) + Vector3.UP * maxf(arch1, 0.02)
					var w0 := bwid * lerpf(0.75, 1.0, sin(clampf(t0, 0.05, 0.95) * PI * 0.8)) * (1.0 - t0 * t0 * 0.92)
					var w1 := bwid * (0.0 if si == segs_b - 1 else lerpf(0.75, 1.0, sin(clampf(t1, 0.05, 0.95) * PI * 0.8)) * (1.0 - t1 * t1 * 0.92))
					var v_dip := 0.065 * blen * (1.0 - t0 * 0.7)
					var n_dome := (Vector3.UP * 0.72 + d * 0.56).normalized()
					var ao := Color(lerpf(0.70, 1.0, t0), 1.0, 1.0, 1.0)
					st_leaf.set_normal((n_dome - s * 0.42).normalized()); st_leaf.set_uv(Vector2(0.0, 1.0 - t0)); st_leaf.set_color(ao); st_leaf.add_vertex(c0 - s * w0 + Vector3.UP * v_dip)
					st_leaf.set_normal(n_dome); st_leaf.set_uv(Vector2(0.5, 1.0 - t0)); st_leaf.set_color(ao); st_leaf.add_vertex(c0)
					st_leaf.set_normal(n_dome); st_leaf.set_uv(Vector2(0.5, 1.0 - t1)); st_leaf.set_color(ao); st_leaf.add_vertex(c1)
					st_leaf.set_normal((n_dome - s * 0.42).normalized()); st_leaf.set_uv(Vector2(0.0, 1.0 - t0)); st_leaf.set_color(ao); st_leaf.add_vertex(c0 - s * w0 + Vector3.UP * v_dip)
					st_leaf.set_normal(n_dome); st_leaf.set_uv(Vector2(0.5, 1.0 - t1)); st_leaf.set_color(ao); st_leaf.add_vertex(c1)
					st_leaf.set_normal((n_dome - s * 0.42).normalized()); st_leaf.set_uv(Vector2(0.0, 1.0 - t1)); st_leaf.set_color(ao); st_leaf.add_vertex(c1 - s * w1 + Vector3.UP * v_dip)
					st_leaf.set_normal(n_dome); st_leaf.set_uv(Vector2(0.5, 1.0 - t0)); st_leaf.set_color(ao); st_leaf.add_vertex(c0)
					st_leaf.set_normal((n_dome + s * 0.42).normalized()); st_leaf.set_uv(Vector2(1.0, 1.0 - t0)); st_leaf.set_color(ao); st_leaf.add_vertex(c0 + s * w0 + Vector3.UP * v_dip)
					st_leaf.set_normal((n_dome + s * 0.42).normalized()); st_leaf.set_uv(Vector2(1.0, 1.0 - t1)); st_leaf.set_color(ao); st_leaf.add_vertex(c1 + s * w1 + Vector3.UP * v_dip)
					st_leaf.set_normal(n_dome); st_leaf.set_uv(Vector2(0.5, 1.0 - t0)); st_leaf.set_color(ao); st_leaf.add_vertex(c0)
					st_leaf.set_normal((n_dome + s * 0.42).normalized()); st_leaf.set_uv(Vector2(1.0, 1.0 - t1)); st_leaf.set_color(ao); st_leaf.add_vertex(c1 + s * w1 + Vector3.UP * v_dip)
					st_leaf.set_normal(n_dome); st_leaf.set_uv(Vector2(0.5, 1.0 - t1)); st_leaf.set_color(ao); st_leaf.add_vertex(c1)
		else:
			var fronds := 15 if lod == 0 else (10 if lod == 1 else 6)
			var rays := 11 if lod == 0 else (7 if lod == 1 else 5)
			for fi in range(fronds):
				var yaw := float(fi) * 2.39996 + rng.randf_range(-0.12, 0.12)
				var tier := float(fi) / float(maxi(fronds - 1, 1))
				var d := Vector3(cos(yaw), 0.0, sin(yaw))
				var s := Vector3(-sin(yaw), 0.0, cos(yaw))
				var stem_len := h * lerpf(0.38, 0.68, tier)
				var elev := lerpf(1.26, 0.46, tier)
				var base_p := d * 0.08
				var hub := base_p + d * (stem_len * cos(elev)) + Vector3.UP * (stem_len * sin(elev))
				var st_pts: Array[Vector3] = [base_p, base_p.lerp(hub, 0.5) + Vector3.UP * 0.12, hub]
				var st_rads: Array[float] = [0.032, 0.025, 0.018]
				_add_curved_tube(st_leaf, st_pts, st_rads, 4)
				for ri in range(rays):
					var rf := (float(ri) / float(maxi(rays - 1, 1))) * 2.0 - 1.0
					var fan_ang := rf * 1.65
					var rdir := (d * cos(fan_ang) + s * sin(fan_ang) + Vector3.UP * (0.58 - absf(rf) * 0.22)).normalized()
					var rside := rdir.cross(Vector3.UP).normalized()
					var rlen := h * lerpf(0.58, 0.42, absf(rf)) * rng.randf_range(0.90, 1.08)
					var rwid := rlen * 0.125
					var mid_p := hub + rdir * (rlen * 0.56) + Vector3.UP * (rlen * 0.05)
					var tip_p := hub + rdir * rlen - Vector3.UP * (rlen * 0.18)
					var rib_lift := Vector3.UP * (rlen * 0.045)
					var n_up := (Vector3.UP * 0.78 + rdir * 0.35).normalized()
					var ao := Color(lerpf(0.75, 1.0, absf(rf) * 0.3 + 0.7), 1.0, 1.0, 1.0)
					st_leaf.set_normal((n_up - rside * 0.45).normalized()); st_leaf.set_uv(Vector2(0.0, 1.0)); st_leaf.set_color(ao); st_leaf.add_vertex(hub - rside * rwid * 0.35)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 1.0)); st_leaf.set_color(ao); st_leaf.add_vertex(hub + rib_lift * 0.4)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rib_lift)
					st_leaf.set_normal((n_up - rside * 0.45).normalized()); st_leaf.set_uv(Vector2(0.0, 1.0)); st_leaf.set_color(ao); st_leaf.add_vertex(hub - rside * rwid * 0.35)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rib_lift)
					st_leaf.set_normal((n_up - rside * 0.45).normalized()); st_leaf.set_uv(Vector2(0.0, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p - rside * rwid)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 1.0)); st_leaf.set_color(ao); st_leaf.add_vertex(hub + rib_lift * 0.4)
					st_leaf.set_normal((n_up + rside * 0.45).normalized()); st_leaf.set_uv(Vector2(1.0, 1.0)); st_leaf.set_color(ao); st_leaf.add_vertex(hub + rside * rwid * 0.35)
					st_leaf.set_normal((n_up + rside * 0.45).normalized()); st_leaf.set_uv(Vector2(1.0, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rside * rwid)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 1.0)); st_leaf.set_color(ao); st_leaf.add_vertex(hub + rib_lift * 0.4)
					st_leaf.set_normal((n_up + rside * 0.45).normalized()); st_leaf.set_uv(Vector2(1.0, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rside * rwid)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rib_lift)
					st_leaf.set_normal((n_up - rside * 0.35).normalized()); st_leaf.set_uv(Vector2(0.0, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p - rside * rwid)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rib_lift)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 0.0)); st_leaf.set_color(ao); st_leaf.add_vertex(tip_p)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rib_lift)
					st_leaf.set_normal((n_up + rside * 0.35).normalized()); st_leaf.set_uv(Vector2(1.0, 0.45)); st_leaf.set_color(ao); st_leaf.add_vertex(mid_p + rside * rwid)
					st_leaf.set_normal(n_up); st_leaf.set_uv(Vector2(0.5, 0.0)); st_leaf.set_color(ao); st_leaf.add_vertex(tip_p)

	var tm: ArrayMesh = null
	var fm: ArrayMesh = null
	var bark_m: Material = _make_bark_mat(spec)
	var leaf_m: Material = _make_leaf_mat(spec)
	if kind == "custom_saguaro" or kind == "custom_cholla":
		var cm := StandardMaterial3D.new()
		var c_base := "res://UltraAssets/trees/textures/desert/" + ("saguaro_skin_1k" if kind == "custom_saguaro" else "cholla_skin_1k")
		var c_alb := _load_tex(c_base + "_albedo.png")
		var c_nrm := _load_tex(c_base + "_normal.png")
		var c_rgh := _load_tex(c_base + "_roughness.png")
		cm.albedo_color = Color.WHITE if c_alb != null else Color(0.38, 0.48, 0.28)
		if c_alb != null: cm.albedo_texture = c_alb
		if c_nrm != null: cm.normal_enabled = true; cm.normal_texture = c_nrm; cm.normal_scale = 1.65
		if c_rgh != null: cm.roughness_texture = c_rgh; cm.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED; cm.roughness = 1.0
		else: cm.roughness = 0.84
		cm.metallic_specular = 0.14
		cm.resource_name = "cactus_skin"
		bark_m = cm
	if is_geom_3d_leaf:
		var gm := StandardMaterial3D.new()
		var p_base := "res://UltraAssets/trees/textures/desert/" + ("agave_blade_1k" if str(spec["species"]).contains("yucca") else "palmetto_blade_1k")
		var p_alb := _load_tex(p_base + "_albedo.png")
		var p_nrm := _load_tex(p_base + "_normal.png")
		var p_rgh := _load_tex(p_base + "_roughness.png")
		gm.albedo_color = Color.WHITE if p_alb != null else Color(0.32, 0.46, 0.22)
		if p_alb != null: gm.albedo_texture = p_alb
		if p_nrm != null: gm.normal_enabled = true; gm.normal_texture = p_nrm; gm.normal_scale = 1.4
		if p_rgh != null: gm.roughness_texture = p_rgh; gm.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED; gm.roughness = 1.0
		else: gm.roughness = 0.64
		gm.cull_mode = BaseMaterial3D.CULL_DISABLED
		gm.metallic_specular = 0.18
		gm.resource_name = "geom_fol_3d"
		leaf_m = gm
	if has_trunk:
		st_trunk.generate_normals(); st_trunk.generate_tangents()
		tm = st_trunk.commit()
	if has_leaf:
		if not is_geom_3d_leaf and kind != "custom_willow":
			st_leaf.generate_normals()
		st_leaf.generate_tangents()
		fm = st_leaf.commit()
	return _assemble_mesh(tm, fm, bark_m, leaf_m, str(spec["id"]) + "_lod%d" % lod, kind == "custom_willow" or kind == "custom_palm")


func _assemble_mesh(trunk_mesh: ArrayMesh, foliage_mesh: ArrayMesh, bark_mat: Material, leaf_mat: Material, mesh_name: String, add_root_skirt: bool) -> ArrayMesh:
	var out := ArrayMesh.new()
	out.resource_name = mesh_name
	var min_y := 99999.0
	# Anchor origin to TRUNK base ONLY so drooping lower needles/boughs NEVER lift the trunk above ground!
	if trunk_mesh != null and trunk_mesh.get_surface_count() > 0:
		var a := trunk_mesh.get_aabb()
		min_y = a.position.y
	elif foliage_mesh != null and foliage_mesh.get_surface_count() > 0:
		var a := foliage_mesh.get_aabb()
		min_y = a.position.y
	if min_y > 9000.0:
		min_y = 0.0
	var y_shift := Vector3(0.0, -min_y - (0.55 if add_root_skirt else 0.12), 0.0)

	var surf_idx := 0
	if trunk_mesh != null and trunk_mesh.get_surface_count() > 0:
		var arr := trunk_mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in range(verts.size()):
			verts[i] += y_shift
		arr[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(surf_idx, bark_mat)
		out.surface_set_name(surf_idx, "trunk")
		surf_idx += 1

	if foliage_mesh != null and foliage_mesh.get_surface_count() > 0:
		var arr := foliage_mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in range(verts.size()):
			verts[i] += y_shift
		arr[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(surf_idx, leaf_mat)
		out.surface_set_name(surf_idx, "foliage")
		surf_idx += 1
	return out


func _count_tris(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for s in range(mesh.get_surface_count()):
		var arr := mesh.surface_get_arrays(s)
		if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] is PackedInt32Array and (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
			total += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		elif arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			total += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total


func _export_glb(mesh: ArrayMesh, out_res_path: String) -> bool:
	var root_n := Node3D.new()
	root_n.name = out_res_path.get_file().get_basename()
	var mi := MeshInstance3D.new()
	mi.name = "TreeMesh"
	mi.mesh = mesh
	root_n.add_child(mi)
	mi.owner = root_n

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(root_n, state)
	var abs_p := ProjectSettings.globalize_path(out_res_path)
	DirAccess.make_dir_recursive_absolute(abs_p.get_base_dir())
	if err == OK:
		err = doc.write_to_filesystem(state, abs_p)
	root_n.free()
	return err == OK


func _hemi_octahedron_dir(ix: int, iy: int, frames: int) -> Vector3:
	var f1 := float(maxi(frames - 1, 1))
	var cx := (float(ix) / f1) * 2.0 - 1.0
	var cz := (float(iy) / f1) * 2.0 - 1.0
	var ox := (cx - cz) * 0.5
	var oz := (cx + cz) * 0.5
	var oy := maxf(0.0, 1.0 - absf(ox) - absf(oz))
	return Vector3(ox, oy, oz).normalized()


func _dilate_rgba_edges(img: Image, bg_rgb: Color, passes: int = 3) -> void:
	# Simple fast bleed fill into transparent pixels so bilinear mipmaps have zero halos
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var r_sum := 0.0
	var g_sum := 0.0
	var b_sum := 0.0
	var cnt := 0
	for i in range(0, data.size(), 4):
		if data[i + 3] > 200:
			r_sum += float(data[i])
			g_sum += float(data[i + 1])
			b_sum += float(data[i + 2])
			cnt += 1
	var br := int(round(r_sum / cnt)) if cnt > 0 else int(bg_rgb.r * 255.0)
	var bg := int(round(g_sum / cnt)) if cnt > 0 else int(bg_rgb.g * 255.0)
	var bb := int(round(b_sum / cnt)) if cnt > 0 else int(bg_rgb.b * 255.0)
	for i in range(0, data.size(), 4):
		if data[i + 3] < 20:
			data[i] = br; data[i + 1] = bg; data[i + 2] = bb; data[i + 3] = 0
	img.set_data(w, h, false, Image.FORMAT_RGBA8, data)


func _bake_impostor_atlas(mesh: ArrayMesh, spec: Dictionary, out_dir_res: String) -> Dictionary:
	# Ultra-fast 3-frame simultaneous 12x12 hemi-octahedral GPU atlas bake:
	# Places 144 shared-mesh instances on a non-overlapping orthographic grid inside a single
	# 2040x2040 SubViewport, each rotated by the inverse camera basis of its view direction.
	# Renders albedo_alpha, view-space normal, and packed rough/trans/ao in just 3 passes (~0.3s/tree!).
	var aabb := mesh.get_aabb()
	var center := aabb.position + aabb.size * 0.5
	# Tight cell framing (~85% fill) doubles texel sharpness per 170x170 impostor cell without clipping
	var radius := maxf(aabb.size.y, maxf(aabb.size.x, aabb.size.z)) * 0.56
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
		var src_mat := cap_mesh.surface_get_material(s)
		var is_fol: bool = (str(cap_mesh.surface_get_name(s)) == "foliage")
		var cm := ShaderMaterial.new()
		cm.shader = CAPTURE_SHADER
		cm.set_shader_parameter("is_foliage", is_fol)
		if src_mat is StandardMaterial3D:
			var sm := src_mat as StandardMaterial3D
			cm.set_shader_parameter("albedo", sm.albedo_color)
			if sm.albedo_texture != null:
				cm.set_shader_parameter("albedo_texture", sm.albedo_texture)
			cm.set_shader_parameter("alpha_scissor_threshold", sm.alpha_scissor_threshold if is_fol else 0.0)
			cm.set_shader_parameter("out_roughness", sm.roughness)
			cm.set_shader_parameter("out_transmittance", 0.72 if is_fol else 0.0)
		cap_mesh.surface_set_material(s, cm)
		cap_mats.append(cm)

	# Build 12x12 rotated instance grid centered around each tree's bounding sphere pivot
	for iy in range(IMPOSTOR_FRAMES):
		for ix in range(IMPOSTOR_FRAMES):
			var d := _hemi_octahedron_dir(ix, iy, IMPOSTOR_FRAMES)
			var up_d := Vector3(0, 0, 1) if absf(d.y) > 0.999 else Vector3.UP
			var right := up_d.cross(d).normalized()
			var cam_up := d.cross(right).normalized()
			# Inverse of camera basis aligns tree view direction +d onto +Z looking at ortho camera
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

	var alb_atlas := images[0]
	var nrm_atlas := images[1]
	var rt_atlas := images[2]

	_dilate_rgba_edges(alb_atlas, Color(0.11, 0.17, 0.09, 0.0))
	_dilate_rgba_edges(nrm_atlas, Color(0.5, 0.5, 1.0, 0.0))
	_dilate_rgba_edges(rt_atlas, Color(0.86, 0.0, 0.80, 0.0))

	var abs_dir := ProjectSettings.globalize_path(out_dir_res)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var alb_res := out_dir_res.path_join("impostor_albedo.png")
	var nrm_res := out_dir_res.path_join("impostor_normal.png")
	var rt_res := out_dir_res.path_join("impostor_rough_trans.png")
	var e0 := alb_atlas.save_png(ProjectSettings.globalize_path(alb_res))
	var e1 := nrm_atlas.save_png(ProjectSettings.globalize_path(nrm_res))
	var e2 := rt_atlas.save_png(ProjectSettings.globalize_path(rt_res))
	print("  [IMP] Saved %s (errs=%d,%d,%d, %dx%d, scale=%.2f)" % [out_dir_res, e0, e1, e2, atlas_sz, atlas_sz, radius])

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
	var specs := _get_specs()
	print("[BakeUltraTrees] Starting bake of %d botanical assets (impostors=%s)..." % [specs.size(), str(not _skip_impostors)])

	var manifest_assets := {}
	var manifest_path := OUT_ROOT.path_join("tree_manifest.json")
	if FileAccess.file_exists(manifest_path):
		var old_p = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if old_p is Dictionary and old_p.get("assets") is Dictionary:
			manifest_assets = (old_p["assets"] as Dictionary).duplicate(true)

	var baked_count := 0
	var imp_count := 0
	for spec in specs:
		var aid: String = str(spec["id"])
		if not _only_ids.is_empty() and not _only_ids.has(aid):
			continue
		var asset_dir := MODELS_DIR.path_join(aid)
		var kind: String = str(spec["kind"])
		var is_custom := kind.begins_with("custom_")

		var lods_dict := {}
		var tri_counts := {}
		var lod0_mesh: ArrayMesh = null
		var aabb_h := float(spec["h"])
		var aabb_r := float(spec["h"]) * 0.3

		for lod in [0, 1, 2]:
			var glb_res := asset_dir.path_join("%s_lod%d.glb" % [aid, lod])
			lods_dict["lod%d" % lod] = glb_res
			var mesh: ArrayMesh = _build_custom_mesh(spec, lod) if is_custom else _build_cosmo_mesh(spec, lod)
			if lod == 0:
				lod0_mesh = mesh
				var ab := mesh.get_aabb()
				aabb_h = ab.size.y
				aabb_r = maxf(ab.size.x, ab.size.z) * 0.5
			tri_counts["lod%d" % lod] = _count_tris(mesh)
			if _force or not FileAccess.file_exists(ProjectSettings.globalize_path(glb_res)):
				if not _export_glb(mesh, glb_res):
					push_error("[BakeUltraTrees] Failed to export " + glb_res)

		var imp_info: Dictionary = manifest_assets.get(aid, {}).get("impostor", {})
		if bool(spec.get("imp", false)) and lod0_mesh != null:
			var imp_alb := ProjectSettings.globalize_path(asset_dir.path_join("impostor_albedo.png"))
			if not _skip_impostors and (_force or not FileAccess.file_exists(imp_alb)):
				print("  [IMP] Baking 12x12 hemi-octahedral atlas for %s (%d tris)..." % [aid, tri_counts["lod0"]])
				imp_info = await _bake_impostor_atlas(lod0_mesh, spec, asset_dir)
				imp_count += 1
		elif spec.has("share_imp"):
			var sid := str(spec["share_imp"])
			if manifest_assets.has(sid) and manifest_assets[sid].get("impostor") is Dictionary:
				imp_info = (manifest_assets[sid]["impostor"] as Dictionary).duplicate(true)

		manifest_assets[aid] = {
			"id": aid,
			"species": str(spec["species"]),
			"biomes": spec["biomes"],
			"height_m": snappedf(aabb_h, 0.01),
			"crown_radius_m": snappedf(aabb_r, 0.01),
			"is_conifer": float(spec["is_conifer"]),
			"bark_set": str(spec["bark"]),
			"leaf_atlas": str(spec["leaf"]),
			"lods": lods_dict,
			"tri_counts": tri_counts,
			"impostor": imp_info,
			"provenance": "cc0_1_0_textures+cosmotreegen_mit_baked",
			"license": "CC0-1.0 / MIT",
		}
		baked_count += 1
		print("  [GLB] %s -> LOD0=%d / LOD1=%d / LOD2=%d tris" % [aid, tri_counts["lod0"], tri_counts["lod1"], tri_counts["lod2"]])

	# Also resolve any share_imp entries after primary assets complete
	for spec in specs:
		if spec.has("share_imp"):
			var aid := str(spec["id"])
			var sid := str(spec["share_imp"])
			if manifest_assets.has(aid) and manifest_assets.has(sid):
				var shared_imp = manifest_assets[sid].get("impostor", {})
				if shared_imp is Dictionary and not shared_imp.is_empty():
					manifest_assets[aid]["impostor"] = (shared_imp as Dictionary).duplicate(true)

	# Register the 13 downloaded Poly Haven CC0 photo-scanned understory/desert/prop glTFs
	var scanned_entries := {}
	var cc0_path := OUT_ROOT.path_join("cc0_sources.json")
	if FileAccess.file_exists(cc0_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(cc0_path))
		if parsed is Dictionary and parsed.get("scanned_models") is Dictionary:
			scanned_entries = parsed["scanned_models"]

	var manifest := {
		"schema_version": 3,
		"version": "3.0.0",
		"impostor_grid": "%dx%d" % [IMPOSTOR_FRAMES, IMPOSTOR_FRAMES],
		"impostor_atlas_px": IMPOSTOR_FRAMES * IMPOSTOR_CELL_PX,
		"asset_count": manifest_assets.size(),
		"scanned_understory_count": scanned_entries.size(),
		"assets": manifest_assets,
		"scanned_understory": scanned_entries,
	}

	var fa := FileAccess.open(manifest_path, FileAccess.WRITE)
	fa.store_string(JSON.stringify(manifest, "\t"))
	fa.close()
	print("[BakeUltraTrees] Finished %d assets (%d impostor atlases baked) in %.1fs -> %s" % [
		baked_count, imp_count, float(Time.get_ticks_msec() - t0) / 1000.0, manifest_path
	])
	quit(0)
