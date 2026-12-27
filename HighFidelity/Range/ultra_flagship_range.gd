class_name UltraFlagshipRange
extends RefCounted

## Phase 6 Change 6.4: Flagship 3D Tour Practice Facility (Driving Range Ultra Mode)
##   - Sculpted 350+ yd multi-tiered 3D terrain (flat y=0 at tee bay, 6 elevated target greens at
##     50, 100, 135, 175, 215, 255 yd, recessed white-silica bunkers, 135 yd planar-reflective pond)
##   - Heavy-timber cedar & matte-steel architectural covered hitting bay (with warm twilight LED
##     lights) OR open-air championship grass tee deck (toggleable via range_covered_bay_enabled)
##   - Dense tufted 3D mats, pyramid ball trays, leather bag stands + 3D clubs, granite monuments,
##     laser-prism target flagsticks, and 3D forested alpine horizon ridges
##   - Zero obstruction of launch sightlines (overhead beams >= 3.4m, posts strictly at bay sides/rear)
##   - Non-destructive to Low/Med/High modes (legacy range visuals restore automatically on switch)

const NODE_NAME := "UltraFlagshipRange"

const UltraPackManagerGD = preload("res://Utils/DLC/ultra_pack_manager.gd")
const BiomeClassifierGD = preload("res://HighFidelity/Foliage/biome_classifier.gd")
const FlagBuilderGD = preload("res://Courses/Range/flag_builder.gd")
const DivotAndTurfFXGD = preload("res://HighFidelity/Terrain/divot_and_turf_fx.gd")
const TeeboxMarkerBuilderGD = preload("res://Courses/Range/teebox_marker_builder.gd")
const UltraCoursePropsGD = preload("res://HighFidelity/Terrain/ultra_course_props.gd")

const YARDS_TO_METERS := 0.9144
const GRID_MIN_X := -120.0
const GRID_MAX_X := 450.0
const GRID_MIN_Z := -190.0
const GRID_MAX_Z := 190.0
const GRID_COLS := 144
const GRID_ROWS := 96
static var _cached_sdf_open: Dictionary = {}
static var _cached_sdf_covered: Dictionary = {}
static var _ground_num_tex_cache: Dictionary = {}

const TARGET_GREENS := [
	{"yd": 75,  "x": 68.58,  "z": -16.5, "rx": 6.0,  "rz": 4.8, "elev": 0.45, "col": Color(0.95, 0.20, 0.16)},
	{"yd": 125, "x": 114.30, "z":  19.5, "rx": 7.4,  "rz": 5.8, "elev": 0.72, "col": Color(0.98, 0.92, 0.86)},
	{"yd": 175, "x": 160.02, "z": -23.5, "rx": 8.6,  "rz": 6.6, "elev": 0.95, "col": Color(0.18, 0.48, 0.95)},
	{"yd": 225, "x": 205.74, "z":  27.0, "rx": 9.8,  "rz": 7.5, "elev": 1.18, "col": Color(0.96, 0.78, 0.14)},
	{"yd": 275, "x": 251.46, "z": -30.5, "rx": 11.0, "rz": 8.4, "elev": 1.40, "col": Color(0.95, 0.20, 0.16)},
]

const PRACTICE_BUNKERS := [
	{"x": 49.0, "z": -16.5, "rx": 4.2, "rz": 2.8, "rot": 0.35},
	{"x": 96.0, "z": 19.2, "rx": 5.5, "rz": 3.4, "rot": -0.25},
	{"x": 129.0, "z": -22.5, "rx": 6.2, "rz": 3.8, "rot": 0.2},
	{"x": 167.0, "z": -3.2, "rx": 6.8, "rz": 4.0, "rot": -0.3},
	{"x": 203.0, "z": 2.0, "rx": 7.4, "rz": 4.2, "rot": 0.18},
]

const POND_CENTER := Vector2(124.0, 21.0)
const POND_RX := 19.0
const POND_RZ := 12.5
const POND_WATER_Y := -0.38


static func apply(scene_root: Node, enabled: bool) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return

	if not enabled:
		var existing := scene_root.get_node_or_null(NODE_NAME) as Node3D
		if existing != null:
			existing.visible = false
		_set_range_collider_enabled(existing, false)
		_set_legacy_range_visible(scene_root, true)
		scene_root.remove_meta("ultra_range_height_lookup")
		scene_root.remove_meta("ultra_override_water_polygons")
		scene_root.remove_meta("ultra_override_bunker_polygons")
		return

	var range_node := ensure_flagship_range(scene_root)
	if range_node != null:
		range_node.visible = true
		_set_range_collider_enabled(range_node, true)
		_set_legacy_range_visible(scene_root, false)
		sync_bay_mode(scene_root)


static func ensure_flagship_range(scene_root: Node) -> Node3D:
	var existing := scene_root.get_node_or_null(NODE_NAME) as Node3D
	if existing != null:
		return existing

	var root := Node3D.new()
	root.name = NODE_NAME
	root.add_to_group("ultra_only_nodes")
	scene_root.add_child(root)

	scene_root.set_meta("course_biome", BiomeClassifierGD.PNW_ALPINE)
	scene_root.remove_meta("ultra_override_water_polygons")
	scene_root.remove_meta("ultra_override_bunker_polygons")

	# 1. Build sculpted 350+ yd terrain mesh named UnifiedTerrain + exact regular height lookup + collider
	var terrain_bundle := _build_sculpted_terrain()
	var terrain_mi: MeshInstance3D = terrain_bundle["mesh_inst"]
	var terrain_sb: StaticBody3D = terrain_bundle["static_body"]
	var h_info: Dictionary = terrain_bundle["height_info"]
	root.add_child(terrain_mi)
	root.add_child(terrain_sb)
	scene_root.set_meta("ultra_range_height_lookup", h_info)
	# Also store baked agronomy SDF maps cleanly so GPUComputeTurf discovers them
	var sdf_pair := _bake_range_agronomy_sdf(_is_covered_bay_enabled())
	scene_root.set_meta("ultra_practice_sdf_a", sdf_pair["sdf_a"])
	scene_root.set_meta("ultra_practice_sdf_b", sdf_pair["sdf_b"])
	var sm := terrain_mi.material_override as ShaderMaterial
	if sm != null:
		sm.set_shader_parameter("has_sdf_agronomy", true)
		sm.set_shader_parameter("sdf_agronomy_a", sdf_pair["sdf_a"])
		sm.set_shader_parameter("sdf_agronomy_b", sdf_pair["sdf_b"])
		sm.set_shader_parameter("splat_map", sdf_pair["splat"])

	# Add dedicated Target Green Layer 4 physics zones for PhysicsEnums surface detection
	_add_surface_zone_colliders(root)

	# 2. Architectural Covered Luxury Bay vs Open-Air Grass Tee Deck + Tee Furniture
	_build_tee_facility(root, scene_root)

	# 3. Target Greens: Laser-prism Flagsticks, Granite Yardage Monuments & Readable Distance Signage
	_build_target_flags_and_monuments(root)
	_build_range_distance_markings(root)

	# 4. Architectural Exterior ReflectionProbes for bays & target greens
	var tee_probe := ReflectionProbe.new()
	tee_probe.name = "RangeTeeReflectionProbe"
	tee_probe.position = Vector3(2.0, 4.5, 0.0)
	tee_probe.size = Vector3(36.0, 14.0, 46.0)
	tee_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	tee_probe.intensity = 0.72
	tee_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	root.add_child(tee_probe)

	# 6. Connect setting listener so switching Covered Bay vs Open Tee Deck takes effect live
	_connect_bay_setting_listener(scene_root)
	sync_bay_mode(scene_root)

	return root


static func sync_bay_mode(scene_root: Node) -> void:
	if scene_root == null or not is_instance_valid(scene_root):
		return
	var root := scene_root.get_node_or_null(NODE_NAME) as Node3D
	if root == null:
		return
	var covered := _is_covered_bay_enabled()
	var cov_group := root.get_node_or_null("CoveredBayGroup") as Node3D
	var open_group := root.get_node_or_null("OpenAirDeckGroup") as Node3D
	if cov_group != null:
		cov_group.visible = covered
	if open_group != null:
		open_group.visible = not covered
	var sdf_pair := _bake_range_agronomy_sdf(covered)
	scene_root.set_meta("ultra_practice_sdf_a", sdf_pair["sdf_a"])
	scene_root.set_meta("ultra_practice_sdf_b", sdf_pair["sdf_b"])
	var tmi := root.get_node_or_null("UnifiedTerrain") as MeshInstance3D
	if tmi != null and tmi.material_override is ShaderMaterial:
		var sm := tmi.material_override as ShaderMaterial
		sm.set_shader_parameter("sdf_agronomy_a", sdf_pair["sdf_a"])
		sm.set_shader_parameter("sdf_agronomy_b", sdf_pair["sdf_b"])
		sm.set_shader_parameter("splat_map", sdf_pair["splat"])


# ---------------------------------------------------------------------------
# Height & Slope Analytical Sculpting Model (shared by mesh, physics & colliders)
# ---------------------------------------------------------------------------

static func eval_range_height(x: float, z: float) -> float:
	# Keep hitting bay, tee deck AND the entire middle driving range fairway floor totally flat at y = 0.0
	var center_flat_half_w: float = 9.5 + clampf(x, 0.0, 300.0) * 0.055
	if x <= 12.0 and absf(z) <= 30.0:
		return 0.0

	var bay_mask := clampf(maxf((x - 12.0) / 14.0, (absf(z) - 24.0) / 14.0), 0.0, 1.0)
	if x < -4.0:
		bay_mask = clampf((absf(z) - 28.0) / 22.0, 0.0, 1.0)
	bay_mask = bay_mask * bay_mask * (3.0 - 2.0 * bay_mask)

	# Outer valley berm walls strictly outside the flared fairway corridor & back hillside beyond 305m
	var fairway_corridor_half_w := 17.5 + maxf(0.0, x) * 0.160
	var lateral_excess := maxf(0.0, absf(z) - fairway_corridor_half_w)
	var amphitheater_berm := clampf(lateral_excess * 0.12, 0.0, 11.5) + maxf(0.0, lateral_excess - 35.0) * 0.18
	var end_hill := maxf(0.0, x - 305.0) * 0.18

	var y := (amphitheater_berm + end_hill) * bay_mask

	# Elevate staggered left/right target green pads softly while keeping the middle lane strictly 0.0m flat
	var outer_mask: float = _smoothstep_range(center_flat_half_w, center_flat_half_w + 3.2, absf(z))
	if outer_mask > 0.001:
		for g in TARGET_GREENS:
			var dx: float = (x - float(g["x"])) / float(g["rx"])
			var dz: float = (z - float(g["z"])) / float(g["rz"])
			var r := sqrt(dx * dx + dz * dz)
			if r < 1.65:
				var t := (1.0 - _smoothstep01((r - 0.85) / 0.80)) * outer_mask
				y = lerpf(y, float(g["elev"]), t)

	return y


static func eval_range_normal(x: float, z: float) -> Vector3:
	var eps := 0.35
	var hL := eval_range_height(x - eps, z)
	var hR := eval_range_height(x + eps, z)
	var hD := eval_range_height(x, z - eps)
	var hU := eval_range_height(x, z + eps)
	return Vector3(hL - hR, 2.0 * eps, hD - hU).normalized()


static func sample_height_from_lookup(info: Dictionary, x: float, z: float) -> float:
	if info.is_empty():
		return 0.0
	var cols := int(info.get("cols", 0))
	var rows := int(info.get("rows", 0))
	var g_min_x := float(info.get("grid_min_x", GRID_MIN_X))
	var g_max_x := float(info.get("grid_max_x", GRID_MAX_X))
	var g_min_z := float(info.get("grid_min_z", GRID_MIN_Z))
	var g_max_z := float(info.get("grid_max_z", GRID_MAX_Z))
	var h_arr: PackedFloat32Array = info.get("height_array", PackedFloat32Array())
	if cols < 2 or rows < 2 or h_arr.size() != cols * rows:
		return 0.0
	var u := clampf((x - g_min_x) / maxf(1.0, g_max_x - g_min_x), 0.0, 1.0) * float(cols - 1)
	var v := clampf((z - g_min_z) / maxf(1.0, g_max_z - g_min_z), 0.0, 1.0) * float(rows - 1)
	var c0 := mini(int(floor(u)), cols - 2)
	var r0 := mini(int(floor(v)), rows - 2)
	var tc := u - float(c0)
	var tr := v - float(r0)
	var h00 := h_arr[r0 * cols + c0]
	var h10 := h_arr[r0 * cols + c0 + 1]
	var h01 := h_arr[(r0 + 1) * cols + c0]
	var h11 := h_arr[(r0 + 1) * cols + c0 + 1]
	if tc + tr <= 1.0:
		return h00 + tc * (h10 - h00) + tr * (h01 - h00)
	return h11 + (1.0 - tc) * (h01 - h11) + (1.0 - tr) * (h10 - h11)


# ---------------------------------------------------------------------------
# Terrain Mesh, Splat & SDF Bake
# ---------------------------------------------------------------------------

static func _build_sculpted_terrain() -> Dictionary:
	var cols := GRID_COLS
	var rows := GRID_ROWS
	var total := cols * rows
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var h_arr := PackedFloat32Array()
	verts.resize(total)
	norms.resize(total)
	uvs.resize(total)
	uv2s.resize(total)
	colors.resize(total)
	h_arr.resize(total)

	var span_x := GRID_MAX_X - GRID_MIN_X
	var span_z := GRID_MAX_Z - GRID_MIN_Z
	var min_y := INF

	var step_x := span_x / float(cols - 1)
	var step_z := span_z / float(rows - 1)

	for r in range(rows):
		var tz := float(r) / float(rows - 1)
		var wz := GRID_MIN_Z + tz * span_z
		for c in range(cols):
			var tx := float(c) / float(cols - 1)
			var wx := GRID_MIN_X + tx * span_x
			var wy := eval_range_height(wx, wz)
			var idx := r * cols + c
			verts[idx] = Vector3(wx, wy, wz)
			uvs[idx] = Vector2(wx * 0.1, wz * 0.1)
			uv2s[idx] = Vector2(tx, tz)
			colors[idx] = Color(0.5, 0.5, 0.5, 1.0)
			h_arr[idx] = wy
			if wy < min_y:
				min_y = wy

	for r in range(rows):
		var r0 := maxi(0, r - 1)
		var r1 := mini(rows - 1, r + 1)
		var dz_m := maxf(0.1, float(r1 - r0) * step_z)
		for c in range(cols):
			var c0 := maxi(0, c - 1)
			var c1 := mini(cols - 1, c + 1)
			var dx_m := maxf(0.1, float(c1 - c0) * step_x)
			var hl := h_arr[r * cols + c0]
			var hr := h_arr[r * cols + c1]
			var hd := h_arr[r0 * cols + c]
			var hu := h_arr[r1 * cols + c]
			norms[r * cols + c] = Vector3((hl - hr) / dx_m, 1.0, (hd - hu) / dz_m).normalized()

	var indices := PackedInt32Array()
	indices.resize((cols - 1) * (rows - 1) * 6)
	var ii := 0
	for r in range(rows - 1):
		for c in range(cols - 1):
			var i00 := r * cols + c
			var i10 := i00 + 1
			var i01 := i00 + cols
			var i11 := i01 + 1
			indices[ii] = i00; ii += 1
			indices[ii] = i10; ii += 1
			indices[ii] = i01; ii += 1
			indices[ii] = i10; ii += 1
			indices[ii] = i11; ii += 1
			indices[ii] = i01; ii += 1

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mi := MeshInstance3D.new()
	mi.name = "UnifiedTerrain"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.set_meta("preserve_ultra_sdf", true)

	var sm := _create_range_ultra_terrain_material()
	mi.material_override = sm

	var sb := StaticBody3D.new()
	sb.name = "TerrainStatic"
	sb.set_meta("surface_type", 2) # Default rough; zones override cleanly
	var shape := ConcavePolygonShape3D.new()
	var col_faces := PackedVector3Array()
	col_faces.resize(indices.size())
	for k in range(indices.size()):
		col_faces[k] = verts[indices[k]]
	shape.data = col_faces
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	cs.shape = shape
	sb.add_child(cs)

	var height_info := {
		"is_regular_grid": true,
		"diag_ur_dl": true,
		"cols": cols,
		"rows": rows,
		"grid_min_x": GRID_MIN_X,
		"grid_max_x": GRID_MAX_X,
		"grid_min_z": GRID_MIN_Z,
		"grid_max_z": GRID_MAX_Z,
		"min_x": GRID_MIN_X,
		"max_x": GRID_MAX_X,
		"min_z": GRID_MIN_Z,
		"max_z": GRID_MAX_Z,
		"min_y": min_y,
		"height_array": h_arr,
	}
	return {"mesh_inst": mi, "static_body": sb, "height_info": height_info}


static func _create_range_ultra_terrain_material() -> ShaderMaterial:
	var shader := load("res://Courses/Environments/shaders/terrain_splat_ultra.gdshader") as Shader
	var sm := ShaderMaterial.new()
	if shader != null:
		sm.shader = shader
	MobilePerformance.bind_ultra_noise_luts(sm)
	MobilePerformance._bind_ultra_pbr_pack(sm, null)
	# Ensure core base PBR fallbacks exist when running standalone or before MobilePerformance mounts packs
	var fallback_tex := {
		"tex_rough": "res://Courses/Environments/high/grass_rough_albedo.png",
		"tex_green": "res://Courses/Environments/high/grass_green_albedo.png",
		"tex_fairway": "res://Courses/Environments/high/grass_fairway_albedo.png",
		"tex_bunker": "res://Courses/Environments/sand-bunker/albedo.png",
		"tex_mulch": "res://Courses/Environments/tree-bark/albedo.png",
		"tex_rock": "res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_albedo.png",
		"normal_rough": "res://Courses/Environments/high/grass_rough_normal.png",
		"normal_green": "res://Courses/Environments/high/grass_green_normal.png",
		"normal_fairway": "res://Courses/Environments/high/grass_fairway_normal.png",
		"normal_bunker": "res://Courses/Environments/sand-bunker/normal.png",
		"normal_rock": "res://Courses/Environments/dry-rocky-ground-bl/dry-rocky-ground_normal-ogl.png",
		"roughness_tex_rough": "res://Courses/Environments/high/grass_rough_roughness.png",
		"roughness_tex_green": "res://Courses/Environments/high/grass_green_roughness.png",
		"roughness_tex_fairway": "res://Courses/Environments/high/grass_fairway_roughness.png",
	}
	for param in fallback_tex.keys():
		if sm.get_shader_parameter(param) == null and ResourceLoader.exists(fallback_tex[param]):
			sm.set_shader_parameter(param, load(fallback_tex[param]))
	if sm.get_shader_parameter("tex_rock") != null:
		sm.set_shader_parameter("has_rock_tex", true)
	sm.set_shader_parameter("course_edge_bounds", Vector4(GRID_MIN_X, GRID_MIN_Z, GRID_MAX_X, GRID_MAX_Z))
	sm.set_shader_parameter("has_regional_edge_blend", false)
	sm.set_shader_parameter("hole_mow_direction", Vector2(1.0, 0.0))
	sm.set_shader_parameter("enable_ultra_fescue_wildflowers", true)
	return sm


static func _bake_range_agronomy_sdf(covered_bay: bool = false) -> Dictionary:
	if covered_bay and not _cached_sdf_covered.is_empty():
		return _cached_sdf_covered
	if (not covered_bay) and not _cached_sdf_open.is_empty():
		return _cached_sdf_open
	var nw := 256
	var nh := 192
	var total := nw * nh * 4
	var ba := PackedByteArray(); ba.resize(total)
	var bb := PackedByteArray(); bb.resize(total)
	var bsp := PackedByteArray(); bsp.resize(total)
	var span_x := GRID_MAX_X - GRID_MIN_X
	var span_z := GRID_MAX_Z - GRID_MIN_Z

	for py in range(nh):
		var wz := GRID_MIN_Z + (float(py) / float(nh - 1)) * span_z
		for px in range(nw):
			var wx := GRID_MIN_X + (float(px) / float(nw - 1)) * span_x
			var sd_green := -12.0
			if wx >= 30.0 and wx <= 255.0 and absf(wz) <= 32.0:
				for g in TARGET_GREENS:
					var gx := float(g["x"])
					if absf(wx - gx) > 22.0:
						continue
					var rx := float(g["rx"])
					var rz := float(g["rz"])
					var dx := (wx - gx) / rx
					var dz := (wz - float(g["z"])) / rz
					var dist_m := (1.0 - sqrt(dx * dx + dz * dz)) * minf(rx, rz)
					if dist_m > sd_green:
						sd_green = dist_m

			var sd_bunk := -8.0
			var sd_water := -12.0

			var sd_path := -8.0
			if covered_bay and wx >= -11.0 and wx <= 1.2 and absf(wz) <= 18.0:
				sd_path = minf(minf(wx + 11.0, 1.2 - wx), 18.0 - absf(wz)) + 0.35

			var tee_x0: float = 1.4 if covered_bay else -6.5
			var sd_tee := -8.0
			if wx >= tee_x0 and wx <= 11.5 and absf(wz) <= 16.0:
				sd_tee = minf(minf(wx - tee_x0, 11.5 - wx), 16.0 - absf(wz))
			elif wx > -10.0 and wx < 20.0 and absf(wz) < 24.0:
				var dx_t := maxf(0.0, maxf(tee_x0 - wx, wx - 11.5))
				var dz_t := maxf(0.0, absf(wz) - 16.0)
				sd_tee = -sqrt(dx_t * dx_t + dz_t * dz_t)

			var corr_w := 14.0 + clampf(wx, 0.0, 300.0) * 0.145
			var sd_fairway := -12.0
			if wx >= 12.0 and wx <= 295.0:
				sd_fairway = minf(minf(wx - 12.0, 295.0 - wx), corr_w - absf(wz))
			else:
				var fx := maxf(0.0, maxf(12.0 - wx, wx - 295.0))
				var fz := maxf(0.0, absf(wz) - corr_w)
				sd_fairway = -sqrt(fx * fx + fz * fz)

			var fescue_tier := clampf((maxf(absf(wz) - (corr_w + 18.0), maxf(0.0, wx - 285.0))) / 25.0, 0.0, 1.0)
			if sd_fairway > -4.0 or sd_green > -4.0 or sd_tee > -4.0 or sd_water > -4.0:
				fescue_tier = 0.0
			var sd_mulch := -8.0
			if sd_water > 0.15:
				sd_mulch = clampf(sd_water - 0.15, -2.0, 4.0)
				sd_fairway = minf(sd_fairway, -sd_water - 0.4)
			var bi := (py * nw + px) * 4
			ba[bi + 0] = int(round(clampf(sd_green / 12.0 + 0.5, 0.0, 1.0) * 255.0))
			ba[bi + 1] = int(round(clampf(sd_fairway / 12.0 + 0.5, 0.0, 1.0) * 255.0))
			ba[bi + 2] = int(round(clampf(sd_bunk / 8.0 + 0.5, 0.0, 1.0) * 255.0))
			ba[bi + 3] = int(round(clampf(sd_mulch / 8.0 + 0.5, 0.0, 1.0) * 255.0))

			bb[bi + 0] = int(round(clampf(sd_path / 8.0 + 0.5, 0.0, 1.0) * 255.0))
			bb[bi + 1] = int(round(clampf(sd_water / 12.0 + 0.5, 0.0, 1.0) * 255.0))
			bb[bi + 2] = int(round(clampf(sd_tee / 8.0 + 0.5, 0.0, 1.0) * 255.0))
			bb[bi + 3] = int(round(fescue_tier * 255.0))

			var sp_r := 255 if sd_green > -0.1 else 0
			var sp_g := 255 if (sd_fairway > 0.0 or sd_tee > 0.0) and sp_r == 0 else 0
			var sp_b := 255 if sd_bunk > -0.1 else 0
			bsp[bi + 0] = sp_r
			bsp[bi + 1] = sp_g
			bsp[bi + 2] = sp_b
			bsp[bi + 3] = 255 if (sp_r + sp_g + sp_b) == 0 else 0

	var img_a := Image.create_from_data(nw, nh, false, Image.FORMAT_RGBA8, ba)
	var img_b := Image.create_from_data(nw, nh, false, Image.FORMAT_RGBA8, bb)
	var img_sp := Image.create_from_data(nw, nh, false, Image.FORMAT_RGBA8, bsp)
	var res := {
		"sdf_a": ImageTexture.create_from_image(img_a),
		"sdf_b": ImageTexture.create_from_image(img_b),
		"splat": ImageTexture.create_from_image(img_sp),
	}
	if covered_bay:
		_cached_sdf_covered = res
	else:
		_cached_sdf_open = res
	return res


static func _add_surface_zone_colliders(root: Node3D) -> void:
	# Target green Layer 4 physics zones (SurfaceType = Green = 4)
	for i in range(TARGET_GREENS.size()):
		var g: Dictionary = TARGET_GREENS[i]
		var sb := StaticBody3D.new()
		sb.name = "green_Static_%d" % i
		sb.collision_layer = 8 # Layer 4 overlay so ball height tracks exact sculpted UnifiedTerrain!
		sb.collision_mask = 0
		sb.set_meta("surface_type", 4)
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(float(g["rx"]), float(g["rz"]))
		cyl.height = 4.0
		var cs := CollisionShape3D.new()
		cs.shape = cyl
		sb.position = Vector3(float(g["x"]), float(g["elev"]), float(g["z"]))
		sb.add_child(cs)
		root.add_child(sb)


# ---------------------------------------------------------------------------
# Architectural Tee Facility (Covered Luxury Bays vs Open-Air Grass Tee Deck)
# ---------------------------------------------------------------------------

static func _build_tee_facility(root: Node3D, _scene_root: Node) -> void:
	# Covered Luxury Timber & Matte Steel Bays Group (6 bays along Z = -12.5 .. +12.5)
	var cov_group := Node3D.new()
	cov_group.name = "CoveredBayGroup"
	root.add_child(cov_group)

	# Architectural stone apron belongs ONLY to Covered Bay mode so Open Grass Tee Deck stays continuous championship turf
	var slab := MeshInstance3D.new()
	slab.name = "RangeTeeConcreteSlab"
	var box := BoxMesh.new()
	box.size = Vector3(11.6, 0.24, 34.0)
	slab.mesh = box
	slab.position = Vector3(-4.7, -0.105, 0.0)
	var slab_mat := StandardMaterial3D.new()
	slab_mat.albedo_color = Color(0.24, 0.25, 0.26)
	slab_mat.roughness = 0.85
	slab.material_override = slab_mat
	cov_group.add_child(slab)

	var bay_z_offsets := [-10.0, -5.0, 0.0, 5.0, 10.0]
	for i in range(bay_z_offsets.size()):
		var bz: float = bay_z_offsets[i]
		# Timber bay structure positioned at x = -2.6 (posts at x=-6.0..-2.2 so forward launch x>=0 is 100% unobstructed!)
		var bay := UltraPackManagerGD.load_glb_scene("res://UltraAssets/range/range_timber_bay.glb")
		if bay != null:
			bay.name = "TimberBay_%d" % i
			# GLB faces +X when yawed +90 deg (local -Z front becomes +X)
			bay.rotation_degrees = Vector3(0.0, 90.0, 0.0)
			bay.position = Vector3(-2.6, 0.0, bz)
			bay.scale = Vector3(1.15, 1.08, 1.15)
			cov_group.add_child(bay)

		# Tufted 3D hitting mat centered right at player ball line (x=0.0, z=bz)
		var mat_node := UltraPackManagerGD.load_glb_scene("res://UltraAssets/range/range_hitting_mat.glb")
		if mat_node != null:
			mat_node.name = "TuftedHittingMat_%d" % i
			mat_node.position = Vector3(-0.35, 0.015, bz)
			mat_node.scale = Vector3(1.15, 1.0, 1.15)
			cov_group.add_child(mat_node)

		# Leather bag stand & clubs neatly behind right shoulder (never near swing plane!)
		var bag := UltraPackManagerGD.load_glb_scene("res://UltraAssets/range/range_bag_stand_clubs.glb")
		if bag != null:
			bag.name = "BagStand_%d" % i
			bag.position = Vector3(-2.35, 0.015, bz + 1.55)
			bag.rotation_degrees = Vector3(0.0, 62.0, 0.0)
			cov_group.add_child(bag)

		# Warm recessed LED overhead bay downlight (especially magical at Golden Hour & Twilight!)
		var bay_light := SpotLight3D.new()
		bay_light.name = "BayLEDLight_%d" % i
		bay_light.position = Vector3(-1.4, 3.45, bz)
		bay_light.rotation_degrees = Vector3(-78.0, -90.0, 0.0)
		bay_light.light_color = Color(1.0, 0.85, 0.62)
		bay_light.light_energy = 2.4
		bay_light.spot_range = 8.5
		bay_light.spot_angle = 58.0
		bay_light.shadow_enabled = false
		cov_group.add_child(bay_light)

	# Open-Air Championship Grass Tee Deck Group (DEFAULT active when Covered Bay toggle is OFF)
	var open_group := Node3D.new()
	open_group.name = "OpenAirDeckGroup"
	root.add_child(open_group)

	for i in range(bay_z_offsets.size()):
		var bz: float = bay_z_offsets[i]
		# Clean wood tee markers along open grass tee stations (x = 1.15m flanking ball origin)
		for side: float in [-1.0, 1.0]:
			var tm := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/tee_marker_wood.glb")
			if tm != null:
				tm.name = "OpenTeeMarker_%d_%s" % [i, "R" if side > 0 else "L"]
				tm.position = Vector3(1.15, 0.0, bz + side * 1.45)
				open_group.add_child(tm)
		var bag_o := UltraPackManagerGD.load_glb_scene("res://UltraAssets/range/range_bag_stand_clubs.glb")
		if bag_o != null:
			bag_o.position = Vector3(-0.95, 0.0, bz + 1.55)
			bag_o.rotation_degrees = Vector3(0.0, 72.0, 0.0)
			open_group.add_child(bag_o)
	# Keep a single green sand divot caddy beside the active center station instead of duplicating across neighbor bays
	var divot_o := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/divot_box.glb")
	if divot_o != null:
		divot_o.name = "OpenTeeDivotBox"
		divot_o.position = Vector3(0.15, 0.0, -2.05)
		divot_o.rotation_degrees = Vector3(0.0, 15.0, 0.0)
		open_group.add_child(divot_o)

	# Spectator benches & ball washers oriented facing (+X / inward) toward active tee hitting stations
	for b_idx in range(2):
		var bz_bench: float = -4.35 if b_idx == 0 else 4.35
		var b_pos := Vector3(-1.35, 0.0, bz_bench)
		var to_station := (Vector2(0.5, 0.0) - Vector2(b_pos.x, b_pos.z)).normalized()
		var bench := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/tee_bench.glb")
		if bench != null:
			bench.name = "OpenTeeBench_%s" % ("L" if b_idx == 0 else "R")
			bench.position = b_pos
			bench.rotation = Vector3(0.0, atan2(to_station.x, to_station.y), 0.0)
			open_group.add_child(bench)
		var washer := UltraPackManagerGD.load_glb_scene("res://UltraAssets/props/ball_washer.glb")
		if washer != null:
			washer.name = "OpenBallWasher_%s" % ("L" if b_idx == 0 else "R")
			var w_pos := Vector3(0.15, 0.0, bz_bench * 0.85)
			var w_to := (Vector2(0.2, 0.0) - Vector2(w_pos.x, w_pos.z)).normalized()
			washer.position = w_pos
			washer.rotation = Vector3(0.0, atan2(w_to.x, w_to.y), 0.0)
			open_group.add_child(washer)

	# Active iron warm-up divot strips + scattered 3D torn grass/dirt sod chunks ahead of the open tee stations
	_build_open_tee_divots(open_group)


static func _build_open_tee_divots(open_group: Node3D) -> void:
	# Authentic Tour-style practiced iron divot trenches using Phase 5 POM divot_scar_ultra.gdshader
	# so every divot scar visibly carves DOWNWARD INTO the tee turf rather than floating on top!
	var fx_helper := DivotAndTurfFXGD.new()
	var tset: Dictionary = fx_helper.call("_generate_scar_textures", 0)
	fx_helper.free()

	var scar_shader := load("res://HighFidelity/Terrain/shaders/divot_scar_ultra.gdshader") as Shader
	var div_mat: Material = null
	if scar_shader != null and not tset.is_empty():
		var sm := ShaderMaterial.new()
		sm.shader = scar_shader
		sm.set_shader_parameter("mode_type", 0)
		sm.set_shader_parameter("scar_depth", 0.056)
		sm.set_shader_parameter("opacity_fade", 1.0)
		sm.set_shader_parameter("scar_albedo", tset["albedo"])
		sm.set_shader_parameter("scar_normal", tset["normal"])
		sm.set_shader_parameter("scar_height", tset["height"])
		UltraLightingGlobals.bind_lighting_textures_to_material(sm)
		div_mat = sm

	# Clustered Tour-style linear practice patterns + natural iron scars across active tee stations
	# [center_x, center_z, length_x, width_z, yaw_rad]
	var strip_specs: Array = [
		# Primary tee bay tight linear practice row 1 & 2
		[0.52,  0.34, 0.34, 0.115,  0.02],
		[0.82,  0.35, 0.34, 0.115,  0.01],
		[1.12,  0.36, 0.32, 0.110,  0.02],
		[0.58,  0.54, 0.34, 0.112, -0.01],
		[0.88,  0.53, 0.34, 0.112, -0.02],
		[1.18,  0.52, 0.30, 0.105,  0.01],
		# Second side-bay practice tracks
		[0.72, -0.44, 0.33, 0.112, -0.02],
		[1.02, -0.45, 0.33, 0.110, -0.01],
		[1.32, -0.46, 0.30, 0.105,  0.01],
		# Neighbor tee stations
		[0.64, -4.84, 0.34, 0.115,  0.02],
		[0.94, -4.83, 0.32, 0.110,  0.01],
		[0.70,  5.16, 0.34, 0.115, -0.01],
		[1.00,  5.15, 0.32, 0.110,  0.00],
	]

	var seg_w: int = 6
	var seg_l: int = 10
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tangs := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	for sp in strip_specs:
		var cx: float = float(sp[0])
		var cz: float = float(sp[1])
		var lx: float = float(sp[2])
		var wz: float = float(sp[3])
		var yaw: float = float(sp[4])
		var fwd := Vector3(cos(yaw), 0.0, sin(yaw)).normalized()
		var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
		var center := Vector3(cx, eval_range_height(cx, cz), cz)
		var base_v := verts.size()
		for il in range(seg_l + 1):
			var v: float = float(il) / float(seg_l)
			var l_off: float = (v - 0.5) * lx
			for iw in range(seg_w + 1):
				var u: float = float(iw) / float(seg_w)
				var w_off: float = (u - 0.5) * wz
				var p_xz := center + right * w_off + fwd * l_off
				# Keep scar mesh strictly flush at +3mm above turf so POM carves cleanly downward into terrain
				var py: float = eval_range_height(p_xz.x, p_xz.z) + 0.003
				verts.append(Vector3(p_xz.x, py, p_xz.z))
				norms.append(Vector3.UP)
				tangs.append_array([right.x, right.y, right.z, 1.0])
				uvs.append(Vector2(u, v))
		for il in range(seg_l):
			for iw in range(seg_w):
				var a := base_v + il * (seg_w + 1) + iw
				var b := a + 1
				var c := a + (seg_w + 1)
				var d := c + 1
				indices.append(a); indices.append(c); indices.append(b)
				indices.append(b); indices.append(c); indices.append(d)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TANGENT] = tangs
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var div_mesh := ArrayMesh.new()
	div_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if div_mesh != null and div_mesh.get_surface_count() > 0:
		var div_mi := MeshInstance3D.new()
		div_mi.name = "RangeOpenDivotStrips"
		div_mi.mesh = div_mesh
		div_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if div_mat != null:
			div_mi.material_override = div_mat
		open_group.add_child(div_mi)

	# Scattered 3D torn sod/earth divot pelts ejected neatly ahead of the practiced divot strips
	var chunk_mesh := UltraPackManagerGD.load_glb_mesh("res://UltraAssets/range/range_divot_chunk.glb")
	if chunk_mesh != null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 420615
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false
		mm.mesh = chunk_mesh
		var xforms: Array[Transform3D] = []
		var station_centers := [Vector2(0.95, 0.12), Vector2(0.96, -4.92), Vector2(0.96, 5.08)]
		for k in range(36):
			var base: Vector2 = station_centers[0 if k < 22 else (1 if k < 29 else 2)]
			var cx: float = base.x + rng.randf_range(0.45, 2.85)
			var cz: float = base.y + rng.randf_range(-0.92, 0.92)
			var cy: float = eval_range_height(cx, cz) + 0.008
			var s_xz: float = rng.randf_range(0.65, 1.25)
			var s_y: float = rng.randf_range(0.55, 1.05)
			var rot := Basis.from_euler(Vector3(rng.randf_range(-0.22, 0.22), rng.randf_range(0.0, TAU), rng.randf_range(-0.22, 0.22)))
			var b := rot.scaled(Vector3(s_xz, s_y, s_xz))
			xforms.append(Transform3D(b, Vector3(cx, cy, cz)))
		mm.instance_count = xforms.size()
		for k in range(xforms.size()):
			mm.set_instance_transform(k, xforms[k])
		var chunk_mmi := MultiMeshInstance3D.new()
		chunk_mmi.name = "RangeOpenDivotChunks"
		chunk_mmi.multimesh = mm
		chunk_mmi.visibility_range_end = 45.0
		chunk_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		open_group.add_child(chunk_mmi)


static func _build_target_flags_and_monuments(root: Node3D) -> void:
	var font_bold: Font = null
	if ResourceLoader.exists("res://addons/phantom_camera/fonts/Nunito-Black.ttf"):
		font_bold = load("res://addons/phantom_camera/fonts/Nunito-Black.ttf") as Font

	# 6 carved target greens with official fluttering laser-prism flagsticks & green-side yardage plaques
	for i in range(TARGET_GREENS.size()):
		var g: Dictionary = TARGET_GREENS[i]
		var gx: float = float(g["x"])
		var gz: float = float(g["z"])
		var gy: float = eval_range_height(gx, gz)
		var pin_holder := Node3D.new()
		pin_holder.position = Vector3(gx, gy, gz)
		root.add_child(pin_holder)
		FlagBuilderGD.build_flag_pin(pin_holder, 2.35, g["col"] as Color, 0.054, "Ultra")
		var yd_int: int = int(g["yd"])
		pin_holder.name = "RangeTargetPin_%dyd" % yd_int
		UltraCoursePropsGD.sync_pin_flag_emblem(pin_holder, "%d" % yd_int, true)

		# Sleek golfer-facing yardage plaque tucked on the inner front apron edge of each staggered target green
		var px: float = gx - float(g["rx"]) * 0.78
		var pz: float = gz + (float(g["rz"]) * 0.55 if gz < 0.0 else -float(g["rz"]) * 0.55)
		var py: float = eval_range_height(px, pz)
		_add_yardage_sign_board(
			root,
			"GreenYardageBoard_%d" % yd_int,
			Vector3(px, py, pz),
			"%d YDS" % yd_int,
			Vector2(0.0, 0.0),
			Vector2(1.05, 0.52),
			0.75,
			font_bold
		)

	# Chiseled granite yardage monuments + readable hunter-green/brass distance boards along corridor borders
	for yd: int in [50, 100, 150, 200, 250, 300]:
		var mx: float = float(yd) * YARDS_TO_METERS
		var corr_edge: float = 15.5 + mx * 0.145
		for sgn: float in [-1.0, 1.0]:
			var mz: float = corr_edge * sgn
			var my: float = eval_range_height(mx, mz)
			var mon := UltraPackManagerGD.load_glb_scene("res://UltraAssets/range/range_yardage_monument.glb")
			if mon != null:
				mon.name = "YardageMonument_%d_%s" % [yd, "R" if sgn > 0 else "L"]
				mon.position = Vector3(mx, my - 0.02, mz)
				mon.rotation_degrees = Vector3(0.0, 90.0 if sgn > 0 else -90.0, 0.0)
				root.add_child(mon)
			var bz_sign: float = mz + (1.35 if sgn > 0 else -1.35)
			var by: float = eval_range_height(mx, bz_sign)
			_add_yardage_sign_board(
				root,
				"DistanceBoard_%d_%s" % [yd, "R" if sgn > 0 else "L"],
				Vector3(mx, by, bz_sign),
				"%d YDS" % yd,
				Vector2(0.0, 0.0),
				Vector2(1.55 + clampf((float(yd) - 50.0) / 250.0, 0.0, 1.0) * 0.65, 0.78 + clampf((float(yd) - 50.0) / 250.0, 0.0, 1.0) * 0.30),
				1.32,
				font_bold
			)


static func _add_yardage_sign_board(
	parent: Node3D, node_name: String, base_pos: Vector3, text_str: String,
	look_target_2d: Vector2, panel_size: Vector2, post_h: float, font_res: Font
) -> void:
	var holder := Node3D.new()
	holder.name = node_name
	holder.position = base_pos
	var to_tee := (look_target_2d - Vector2(base_pos.x, base_pos.z)).normalized()
	if to_tee.length_squared() < 0.001:
		to_tee = Vector2(-1.0, 0.0)
	holder.rotation = Vector3(0.0, atan2(to_tee.x, to_tee.y), 0.0)

	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.14, 0.13, 0.11)
	frame_mat.metallic = 0.65
	frame_mat.roughness = 0.42

	for side_sgn: float in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.032
		cyl.bottom_radius = 0.036
		cyl.height = post_h + panel_size.y * 0.45
		post.mesh = cyl
		post.material_override = frame_mat
		post.position = Vector3(side_sgn * (panel_size.x * 0.40), cyl.height * 0.5 - 0.08, -0.03)
		holder.add_child(post)

	var board := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(panel_size.x, panel_size.y, 0.05)
	board.mesh = bmesh
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.09, 0.21, 0.14)
	bmat.roughness = 0.36
	bmat.metallic = 0.08
	board.material_override = bmat
	board.position = Vector3(0.0, post_h, 0.0)
	board.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	holder.add_child(board)

	var lbl := Label3D.new()
	lbl.text = text_str
	if font_res != null:
		lbl.font = font_res
	lbl.font_size = 112
	lbl.pixel_size = (panel_size.y * 0.54) / 112.0
	lbl.modulate = Color(0.97, 0.93, 0.80)
	lbl.outline_modulate = Color(0.03, 0.05, 0.04, 0.92)
	lbl.outline_size = 10
	lbl.shaded = false
	lbl.double_sided = false
	lbl.position = Vector3(0.0, post_h, 0.032)
	holder.add_child(lbl)

	parent.add_child(holder)


static func _build_range_distance_markings(root: Node3D) -> void:
	var markings := Node3D.new()
	markings.name = "RangeDistanceMarkings"
	root.add_child(markings)

	# Paint crisp yardage lines, corridor sidelines, 10-yd ticks, and mipmapped 50..350 numerals directly
	# inside UnifiedTerrain's PBR shader with analytical fwidth() screen-space AA -> ZERO Z-fighting or flicker!
	var terrain := root.get_node_or_null("UnifiedTerrain") as MeshInstance3D
	if terrain != null and terrain.material_override is ShaderMaterial:
		var sm := terrain.material_override as ShaderMaterial
		var b_min_x := 18.0
		var b_max_x := 325.0
		var b_min_z := -18.0
		var b_max_z := 18.0
		var num_map := _bake_range_numbers_paint_tex(b_min_x, b_min_z, b_max_x, b_max_z)
		sm.set_shader_parameter("has_range_markings", true)
		sm.set_shader_parameter("range_numbers_tex", num_map)
		sm.set_shader_parameter("range_numbers_bounds", Vector4(b_min_x, b_min_z, b_max_x, b_max_z))


static func _bake_range_numbers_paint_tex(min_x: float, min_z: float, max_x: float, max_z: float) -> ImageTexture:
	var rw: int = 2048
	var rh: int = 256
	var img := Image.create(rw, rh, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 1.0))
	var anamorphic_stretch_y: float = 2.25
	var span_x: float = max_x - min_x
	var span_z: float = max_z - min_z

	for yd: int in [50, 100, 150, 200, 250, 300, 350]:
		var x_line: float = float(yd) * YARDS_TO_METERS
		var dist_ratio: float = clampf((float(yd) - 50.0) / 300.0, 0.0, 1.0)
		var half_t: float = (1.35 + dist_ratio * 0.85) * 0.5
		var base_h: float = 4.4 + dist_ratio * 11.5
		var eff_h: float = base_h * anamorphic_stretch_y
		var x_top: float = (x_line - half_t) - (1.4 + dist_ratio * 1.4)
		var x_bot: float = x_top - eff_h
		var half_w_num: float = base_h * (0.24 * float(str(yd).length()))
		var ntex := _get_or_create_ground_num_tex(str(yd))
		var nimg := ntex.get_image()
		if nimg == null:
			continue
		var nw: int = nimg.get_width()
		var nh: int = nimg.get_height()
		var px0: int = clampi(int(floor((x_bot - min_x) / span_x * float(rw))), 0, rw - 1)
		var px1: int = clampi(int(ceil((x_top - min_x) / span_x * float(rw))), 0, rw - 1)
		var py0: int = clampi(int(floor((-half_w_num - min_z) / span_z * float(rh))), 0, rh - 1)
		var py1: int = clampi(int(ceil((half_w_num - min_z) / span_z * float(rh))), 0, rh - 1)
		for py in range(py0, py1 + 1):
			var wz: float = min_z + (float(py) + 0.5) / float(rh) * span_z
			var u: float = clampf((wz + half_w_num) / maxf(0.001, half_w_num * 2.0), 0.0, 1.0)
			var sx: int = clampi(int(u * float(nw - 1)), 0, nw - 1)
			for px in range(px0, px1 + 1):
				var wx: float = min_x + (float(px) + 0.5) / float(rw) * span_x
				var v: float = clampf((x_top - wx) / maxf(0.001, eff_h), 0.0, 1.0)
				var sy: int = clampi(int(v * float(nh - 1)), 0, nh - 1)
				var c := nimg.get_pixel(sx, sy)
				if c.a > 0.01:
					var old := img.get_pixel(px, py)
					var lum := maxf(old.r, c.a)
					img.set_pixel(px, py, Color(lum, lum, lum, 1.0))

	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _get_or_create_ground_num_tex(num_str: String) -> ImageTexture:
	if _ground_num_tex_cache.has(num_str):
		return _ground_num_tex_cache[num_str] as ImageTexture
	# Smooth anti-aliased SDF rounded stroke numerals for crisp broadcast range markings
	var w := 256
	var h := 144
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	# Normalized [x0, y0, x1, y1] stroke segments per digit in 0..1 box
	var segs_map := {
		"0": [[0.2, 0.1, 0.8, 0.1], [0.8, 0.1, 0.8, 0.9], [0.8, 0.9, 0.2, 0.9], [0.2, 0.9, 0.2, 0.1]],
		"1": [[0.35, 0.22, 0.55, 0.1], [0.55, 0.1, 0.55, 0.9], [0.25, 0.9, 0.80, 0.9]],
		"2": [[0.2, 0.12, 0.8, 0.12], [0.8, 0.12, 0.8, 0.48], [0.8, 0.48, 0.2, 0.48], [0.2, 0.48, 0.2, 0.88], [0.2, 0.88, 0.8, 0.88]],
		"3": [[0.2, 0.12, 0.8, 0.12], [0.8, 0.12, 0.8, 0.88], [0.25, 0.48, 0.8, 0.48], [0.2, 0.88, 0.8, 0.88]],
		"5": [[0.8, 0.12, 0.2, 0.12], [0.2, 0.12, 0.2, 0.48], [0.2, 0.48, 0.78, 0.48], [0.78, 0.48, 0.78, 0.88], [0.2, 0.88, 0.78, 0.88]],
	}
	var n_ch := num_str.length()
	var cw := float(w) / float(maxi(1, n_ch))
	var stroke_r := maxf(6.5, minf(cw * 0.115, float(h) * 0.085))
	var pad_top := 12.0
	var box_h := float(h) - pad_top * 2.0
	for py in range(h):
		for px in range(w):
			var p := Vector2(float(px) + 0.5, float(py) + 0.5)
			var ci := mini(n_ch - 1, maxi(0, int(p.x / cw)))
			var ch := num_str[ci]
			var segs: Array = segs_map.get(ch, segs_map["0"])
			var bx := float(ci) * cw + cw * 0.06
			var bw := cw * 0.88
			var min_d := 1e6
			for seg in segs:
				var a := Vector2(bx + float(seg[0]) * bw, pad_top + float(seg[1]) * box_h)
				var b := Vector2(bx + float(seg[2]) * bw, pad_top + float(seg[3]) * box_h)
				var ab := b - a
				var t := clampf((p - a).dot(ab) / maxf(0.001, ab.length_squared()), 0.0, 1.0)
				var d := p.distance_to(a + ab * t)
				if d < min_d:
					min_d = d
			if min_d <= stroke_r + 4.5:
				var core_a := 1.0 - smoothstep(stroke_r - 1.2, stroke_r + 1.0, min_d)
				var rim_a := (1.0 - smoothstep(stroke_r + 1.0, stroke_r + 4.2, min_d)) * 0.55
				var col_f := Color(0.04, 0.08, 0.04, rim_a).lerp(Color(0.98, 0.99, 0.97, 0.96), core_a)
				col_f.a = clampf(maxf(core_a * 0.96, rim_a), 0.0, 1.0)
				img.set_pixel(px, py, col_f)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_ground_num_tex_cache[num_str] = tex
	return tex


static func _emit_terrain_quad(st: SurfaceTool, p00: Vector3, p10: Vector3, p11: Vector3, p01: Vector3, col: Color) -> void:
	for p: Vector3 in [p00, p10, p11, p00, p11, p01]:
		st.set_color(col)
		st.set_normal(Vector3.UP)
		st.add_vertex(p)


# ---------------------------------------------------------------------------
# Helpers & Settings Binding
# ---------------------------------------------------------------------------

static func _set_legacy_range_visible(scene_root: Node, vis: bool) -> void:
	for nm in ["DynamicGround", "MountainBackdrop", "DrivingRangeBaySetup", "DrivingRangeMarkings"]:
		var n := scene_root.get_node_or_null(nm) as Node3D
		if n != null:
			n.visible = vis
			var cs := n.find_child("CollisionShape3D", true, false) as CollisionShape3D
			if cs != null and nm == "DynamicGround":
				cs.disabled = not vis


static func _set_range_collider_enabled(range_node: Node3D, enabled: bool) -> void:
	if range_node == null:
		return
	for cs in range_node.find_children("*", "CollisionShape3D", true, false):
		(cs as CollisionShape3D).disabled = not enabled


static func _is_covered_bay_enabled() -> bool:
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null:
			var rs = gs.range_settings
			if "range_covered_bay_enabled" in rs and rs.range_covered_bay_enabled != null:
				return bool(rs.range_covered_bay_enabled.value)
	return false


static func _connect_bay_setting_listener(scene_root: Node) -> void:
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var gs = (ml as SceneTree).root.get_node_or_null("GlobalSettings")
		if gs != null and gs.get("range_settings") != null and "range_covered_bay_enabled" in gs.range_settings:
			var s = gs.range_settings.range_covered_bay_enabled
			var sr_ref: WeakRef = weakref(scene_root)
			if s != null and s.has_signal("setting_changed"):
				var cb: Callable = func(_v):
					var sr: Node = sr_ref.get_ref() as Node
					if sr != null and is_instance_valid(sr):
						sync_bay_mode(sr)
				if s.has_meta("_ultra_range_bay_cb"):
					var old_cb = s.get_meta("_ultra_range_bay_cb")
					if old_cb is Callable and s.setting_changed.is_connected(old_cb):
						s.setting_changed.disconnect(old_cb)
				s.setting_changed.connect(cb)
				s.set_meta("_ultra_range_bay_cb", cb)


static func _sample_ellipse_poly(center: Vector2, rx: float, rz: float, n: int, wobble: float = 0.0, rot: float = 0.0) -> PackedVector2Array:
	var poly := PackedVector2Array()
	for i in range(n):
		var a := (float(i) / float(n)) * TAU
		var s := 1.0 + wobble * sin(a * 3.0 + 0.7)
		var pt := Vector2(cos(a) * rx * s, sin(a) * rz * s).rotated(rot) + center
		poly.append(pt)
	return poly


static func _smoothstep01(t: float) -> float:
	var c := clampf(t, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


static func _make_water_noise_texture(seed_val: int, freq: float, as_normal: bool) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = freq
	noise.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.as_normal_map = as_normal
	if as_normal:
		tex.bump_strength = 4.0
	tex.noise = noise
	return tex


static func _smoothstep_range(e0: float, e1: float, x: float) -> float:
	return _smoothstep01((x - e0) / maxf(0.0001, e1 - e0))
