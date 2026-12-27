extends SceneTree

## Phase 3 Visual Evidence Renderer: 6-Biome Botanical Matrix
## Renders real-time Vulkan Forward+ 3D previews of pre-baked botanical glTF trees & shrubs
## from ultra_photoreal_pack.pck v3.0.0 across all 6 regional biomes into a crisp 3x2 sheet:
##   1. Pacific Northwest / Alpine (Ponderosa Pine, Douglas Fir, Blue Spruce, Quaking Aspen)
##   2. Temperate Parkland (White Oak, Sugar Maple, White Pine, Weeping Willow)
##   3. Coastal Links / Heathland (Monterey Cypress, Windswept Scots Pine, Gorse, Heather)
##   4. Southeast / Subtropical (Southern Live Oak, Sabal Palm, Saw Palmetto, Azalea)
##   5. Desert / Canyon (Saguaro, Palo Verde, Mesquite, Yucca/Agave, Cholla)
##   6. Boreal / Nordic (Norway Spruce, Scots Pine, Silver Birch, Heather)

const UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")
const BiomeClassifier = preload("res://HighFidelity/Foliage/biome_classifier.gd")

const OUT_PATH := "res://captures/phase3/phase3_6biome_matrix.png"


func _init() -> void:
	call_deferred("_run")


func _make_cell_texture(biome_id: String, title: String, asset_ids: Array[String], ground_col: Color, cell_sz: Vector2i) -> Image:
	var vp := SubViewport.new()
	vp.size = cell_sz
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	root.add_child(vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var smat := ProceduralSkyMaterial.new()
	smat.sky_top_color = Color(0.24, 0.45, 0.78)
	smat.sky_horizon_color = Color(0.68, 0.79, 0.90)
	smat.ground_bottom_color = ground_col.darkened(0.25)
	smat.ground_horizon_color = ground_col.lightened(0.15)
	sky.sky_material = smat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.98
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.45
	sun.light_color = Color(1.0, 0.96, 0.90)
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-34.0, 38.0, 0.0)
	vp.add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(180.0, 180.0)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = ground_col
	gm.roughness = 0.92
	gm.metallic_specular = 0.08
	ground.material_override = gm
	vp.add_child(ground)

	var count := asset_ids.size()
	var span := 36.0 if biome_id == BiomeClassifier.SOUTHEAST_SUBTROPICAL else 28.0
	var max_h := 10.0
	for i in range(count):
		var aid := asset_ids[i]
		var mesh := UltraPackManager.load_tree_lod_mesh(aid, 0)
		if mesh == null:
			continue
		var aabb := mesh.get_aabb()
		max_h = maxf(max_h, aabb.size.y)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var t := float(i) / float(maxi(count - 1, 1)) if count > 1 else 0.5
		var x := lerpf(-span * 0.5, span * 0.5, t)
		var z := -1.5 if (i % 2 == 1) else 2.5
		mi.position = Vector3(x, -0.55 if aabb.size.y > 4.0 else 0.0, z)
		mi.rotation_degrees = Vector3(0.0, float(i) * 47.0, 0.0)
		vp.add_child(mi)

	var cam := Camera3D.new()
	cam.fov = 42.0
	cam.far = 400.0
	var dist := maxf(38.0, max_h * 2.45)
	cam.look_at_from_position(Vector3(0.0, maxf(4.2, max_h * 0.36), dist), Vector3(0.0, max_h * 0.34, 0.0), Vector3.UP)
	vp.add_child(cam)

	for _f in range(5):
		await process_frame

	var img := vp.get_texture().get_image()
	vp.queue_free()
	await process_frame
	if img != null and img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


func _run() -> void:
	if not UltraPackManager.ensure_mounted_if_present():
		push_error("[6BiomeMatrix] ultra_photoreal_pack.pck not mounted!")
		quit(1)
		return

	var cell_sz := Vector2i(640, 360)
	var sheet := Image.create_empty(cell_sz.x * 3, cell_sz.y * 2, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.08, 0.10, 0.12, 1.0))

	var panels := [
		[BiomeClassifier.PNW_ALPINE, "PNW / Alpine", ["ponderosa_pine_v0", "douglas_fir_v0", "blue_spruce_v0", "quaking_aspen_v0"], Color(0.14, 0.21, 0.10)],
		[BiomeClassifier.TEMPERATE_PARKLAND, "Temperate Parkland", ["white_oak_v0", "sugar_maple_v0", "white_pine_v0", "weeping_willow_v0"], Color(0.16, 0.24, 0.10)],
		[BiomeClassifier.COASTAL_LINKS, "Coastal Links", ["monterey_cypress_v0", "windswept_scots_pine_v0", "gorse_bush_v0", "heather_shrub_v0"], Color(0.24, 0.25, 0.13)],
		[BiomeClassifier.SOUTHEAST_SUBTROPICAL, "Southeast / Subtropical", ["southern_live_oak_v0", "sabal_palm_v0", "saw_palmetto_v0", "azalea_shrub_v0"], Color(0.15, 0.24, 0.09)],
		[BiomeClassifier.DESERT_CANYON, "Desert / Canyon", ["saguaro_cactus_v0", "palo_verde_v0", "mesquite_v0", "yucca_agave_v0", "cholla_cactus_v0"], Color(0.50, 0.37, 0.24)],
		[BiomeClassifier.BOREAL_NORDIC, "Boreal / Nordic", ["norway_spruce_v0", "scots_pine_v0", "silver_birch_v0", "heather_shrub_v0"], Color(0.15, 0.20, 0.10)],
	]

	for idx in range(panels.size()):
		var p: Array = panels[idx]
		var ids: Array[String] = []
		for s in p[2]:
			ids.append(str(s))
		var img := await _make_cell_texture(str(p[0]), str(p[1]), ids, p[3], cell_sz)
		if img != null:
			var col := idx % 3
			var row := idx / 3
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, cell_sz), Vector2i(col * cell_sz.x, row * cell_sz.y))

	var abs_out := ProjectSettings.globalize_path(OUT_PATH)
	DirAccess.make_dir_recursive_absolute(abs_out.get_base_dir())
	sheet.save_png(abs_out)
	print("[6BiomeMatrix] Saved %s (%dx%d)" % [abs_out, sheet.get_width(), sheet.get_height()])
	quit(0)
