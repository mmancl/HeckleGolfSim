extends Node3D

## Phase 2 v2.1 Close-Up Material Verification Sheet (6x4 grid of all 24 CC0 4K PBR golf surfaces)
## Renders real lit 3D slabs under calibrated midday directional sunlight with exact physical tile_size_m.

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")

const SURFACE_ORDER := [
	"green_bentgrass", "collar_fringe", "fairway_ryegrass", "rough_bluegrass", "native_fescue", "sparse_links_turf",
	"deep_meadow_grass", "bunker_silica_white", "bunker_links_tan", "bunker_desert_buff", "pine_straw_duff", "pine_sandy_duff",
	"hardwood_leaf_litter", "bunker_lip_loam", "wet_pond_silt", "river_pebbles", "riprap_cliff_rock", "mossy_limestone",
	"desert_red_hardpan", "desert_rocky_soil", "cart_path_concrete", "cart_path_gravel", "asphalt_granite_path", "clubhouse_brick_paver",
]


func _ready() -> void:
	UltraPackManager.ensure_mounted_if_present()

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.12, 0.14)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.00
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.80, 0.90)
	env.ambient_light_energy = 0.42
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36.0, 38.0, 0.0)
	sun.light_energy = 2.4
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	add_child(sun)

	var cols := 6
	var spacing_x := 2.25
	var spacing_z := 2.15
	var ox := -((cols - 1) * spacing_x) * 0.5
	var oz := -1.5 * spacing_z

	for i in range(SURFACE_ORDER.size()):
		var sid: String = SURFACE_ORDER[i]
		var col_idx := i % cols
		var row_idx := i / cols
		var pos := Vector3(ox + col_idx * spacing_x, 0.0, oz + row_idx * spacing_z)

		var pset := UltraPackManager.load_pbr_material_set(sid)
		var mat := StandardMaterial3D.new()
		var tile_m := 2.0
		var r_floor := 0.85
		if not pset.is_empty():
			mat.albedo_texture = pset["albedo"]
			mat.normal_enabled = true
			mat.normal_texture = pset["normal"]
			mat.normal_scale = 1.15
			var orm_tex: Texture2D = pset["orm"]
			mat.ao_enabled = true
			mat.ao_texture = orm_tex
			mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			mat.roughness_texture = orm_tex
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			mat.roughness = 1.0
			mat.metallic = 0.0
			mat.metallic_specular = 0.14 if sid.contains("pond") or sid.contains("pebble") else 0.07
			tile_m = maxf(float(pset["tile_size_m"]), 0.5)
			r_floor = float(pset["roughness_floor"])
			mat.uv1_scale = Vector3(2.0 / tile_m, 2.0 / tile_m, 1.0)
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		else:
			mat.albedo_color = Color(0.5, 0.1, 0.1)

		var slab := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(2.0, 0.10, 1.78)
		slab.mesh = pm
		slab.position = pos
		slab.material_override = mat
		add_child(slab)

		var lbl := Label3D.new()
		lbl.text = "%d. %s\n%.1fm | r>=%.2f" % [i + 1, sid, tile_m, r_floor]
		lbl.position = pos + Vector3(0.0, 0.10, 0.72)
		lbl.rotation_degrees = Vector3(-68.0, 0.0, 0.0)
		lbl.font_size = 30
		lbl.pixel_size = 0.0028
		lbl.outline_size = 8
		lbl.modulate = Color(1.0, 1.0, 1.0)
		lbl.outline_modulate = Color(0.0, 0.0, 0.0)
		add_child(lbl)

	var cam := Camera3D.new()
	cam.fov = 50.0
	cam.current = true
	add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 9.8, 6.2), Vector3(0.0, 0.0, 0.2), Vector3.UP)
