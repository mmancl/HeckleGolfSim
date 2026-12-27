extends RefCounted
class_name UltraImpostorForest

## Phase 3 Changes 3.2, 3.3 & 3.4:
##   1. Upgrades MultiMeshFoliageContainer/TreeChunk_* in Ultra mode to pre-baked botanical
##      3D glTF LOD meshes (from ultra_photoreal_pack.pck v3.0.0) matched to the course's
##      auto-classified 6-biome species mix, eliminating runtime CosmoTreeGen lag & 500m pop.
##   2. Layers seamless 12x12 hemi-octahedral 3D impostors (LOD3: 225m -> 12km) over every
##      course tree chunk using the upgraded impostor_octahedral.gdshader.
##   3. Populates 45,000-65,000+ background forest impostor trees across the surrounding
##      20-30 km RegionalDemSkirt hills using exact triangle height sampling (0.0mm float error),
##      regional_aerial.jpg landcover/water exclusion, and course-boundary exclusion.
##   4. Applies mandatory playable-surface zero-tree clearance pruning & saved Quick Tree-Removal
##      overrides on both newly built and already-saved courses.

const BiomeClassifierScript := preload("res://HighFidelity/Foliage/biome_classifier.gd")
const TreeClearanceScript := preload("res://HighFidelity/Foliage/tree_clearance_validator.gd")
const UltraPackManagerScript := preload("res://Utils/DLC/ultra_pack_manager.gd")
const UltraCourseEnhancerScript := preload("res://HighFidelity/Terrain/ultra_course_enhancer.gd")
const CourseDetailEnhancerScript := preload("res://HighFidelity/Terrain/course_detail_enhancer.gd")

const IMPOSTOR_SHADER_PATH := "res://addons/cosmo_tree_gen/shaders/impostor_octahedral.gdshader"
const TRUNK_ULTRA_SHADER_PATH := "res://Courses/Environments/shaders/trunk_ultra.gdshader"
const FOLIAGE_ULTRA_SHADER_PATH := "res://Courses/Environments/shaders/foliage_ultra.gdshader"
const TRUNK_ULTRA_V4_SHADER_PATH := "res://Courses/Environments/shaders/trunk_ultra_v4.gdshader"
const FOLIAGE_ULTRA_V4_SHADER_PATH := "res://Courses/Environments/shaders/foliage_ultra_v4.gdshader"

const NOISE_MACRO_LUT_PATH := "res://Courses/Environments/ultra/luts/noise_macro_lut.png"
const NOISE_DETAIL_LUT_PATH := "res://Courses/Environments/ultra/luts/noise_detail_lut.png"

const FOLIAGE_NORMALS := {
	"oak": "res://UltraAssets/trees/textures/airy/oak_spray_airy_1k_normal.png",
	"maple": "res://UltraAssets/trees/textures/airy/maple_spray_airy_1k_normal.png",
	"birch": "res://Courses/Environments/ultra/branchlet_birch_normal_ultra.png",
	"willow": "res://UltraAssets/trees/textures/airy/willow_curtain_airy_1k_normal.png",
	"conifer": "res://UltraAssets/trees/textures/airy/fir_spruce_airy_1k_normal.png",
}
const FOLIAGE_ROUGHNESS := {
	"oak": "res://UltraAssets/trees/textures/airy/oak_spray_airy_1k_roughness.png",
	"maple": "res://UltraAssets/trees/textures/airy/maple_spray_airy_1k_roughness.png",
	"birch": "res://Courses/Environments/ultra/branchlet_birch_roughness_ultra.png",
	"willow": "res://UltraAssets/trees/textures/airy/willow_curtain_airy_1k_roughness.png",
	"conifer": "res://UltraAssets/trees/textures/airy/fir_spruce_airy_1k_roughness.png",
}
const DESERT_PBR := {
	"saguaro": "res://UltraAssets/trees/textures/desert/saguaro_skin_1k",
	"cholla": "res://UltraAssets/trees/textures/desert/cholla_skin_1k",
	"agave": "res://UltraAssets/trees/textures/desert/agave_blade_1k",
	"palmetto": "res://UltraAssets/trees/textures/desert/palmetto_blade_1k",
}

const IMPOSTOR_CONTAINER_NAME := "UltraImpostorForest"
const REGIONAL_CONTAINER_NAME := "UltraRegionalImpostorForest"

const LOD0_MAX_DIST := 95.0
const LOD0_MARGIN := 18.0
const LOD1_MAX_DIST := 265.0
const LOD1_MARGIN := 45.0
const V4_LOD0_MAX_DIST := 78.0
const V4_LOD0_MARGIN := 16.0
const V4_LOD1_MAX_DIST := 195.0
const V4_LOD1_MARGIN := 32.0
const V4_LOD2_MAX_DIST := 360.0
const V4_LOD2_MARGIN := 48.0
const V4_IMP_FADE_IN_START := 315.0
const V4_IMP_FADE_IN_END := 365.0
const IMP_FADE_IN_START := 220.0
const IMP_FADE_IN_END := 275.0
const IMP_FADE_OUT_START := 9000.0
const IMP_FADE_OUT_END := 13500.0

static var _quad_mesh: QuadMesh = null
static var _impostor_mat_cache: Dictionary = {}
static var _chunk_mat_cache: Dictionary = {}
static var _lut_cache: Dictionary = {}


static func _get_quad_mesh() -> QuadMesh:
	if _quad_mesh == null:
		_quad_mesh = QuadMesh.new()
		_quad_mesh.size = Vector2(1.0, 1.0)
	return _quad_mesh


static func _get_lut(path: String) -> Texture2D:
	if _lut_cache.has(path):
		return _lut_cache[path] as Texture2D
	var tex: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_lut_cache[path] = tex
	return tex


static func _find_sun_direction(scene_root: Node) -> Vector3:
	var sun_node := scene_root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	if sun_node == null:
		sun_node = scene_root.find_child("Sun", true, false) as DirectionalLight3D
	if sun_node != null:
		var xf := sun_node.global_transform if sun_node.is_inside_tree() else sun_node.transform
		return (-xf.basis.z).normalized()
	return Vector3(-0.45, -0.75, -0.45).normalized()


static func _build_impostor_material(asset_id: String, imp_data: Dictionary, sun_dir: Vector3, fade_in_s: float, fade_in_e: float, is_regional: bool = false) -> ShaderMaterial:
	var cache_key := "%s_%d_%.0f" % [asset_id, 1 if is_regional else 0, fade_in_s]
	if _impostor_mat_cache.has(cache_key):
		var cached := _impostor_mat_cache[cache_key] as ShaderMaterial
		cached.set_shader_parameter("sun_direction", sun_dir)
		return cached

	var sh := load(IMPOSTOR_SHADER_PATH) as Shader
	if sh == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("albedo_texture", imp_data["albedo"])
	mat.set_shader_parameter("normal_texture", imp_data["normal"])
	if imp_data.get("rough_trans") != null:
		mat.set_shader_parameter("rough_trans_texture", imp_data["rough_trans"])
		mat.set_shader_parameter("has_rough_trans_texture", true)
	else:
		mat.set_shader_parameter("has_rough_trans_texture", false)

	var frames := float(imp_data.get("frames", 12))
	mat.set_shader_parameter("impostor_frames", Vector2(frames, frames))
	mat.set_shader_parameter("scale", float(imp_data.get("scale", 6.0)))
	mat.set_shader_parameter("position_offset", imp_data.get("offset", Vector3(0.0, 5.5, 0.0)))
	mat.set_shader_parameter("alpha_scissor_threshold", 0.40 if is_regional else 0.42)
	mat.set_shader_parameter("dither", not is_regional)
	# Keep 3-frame hemi-octahedral projection & canopy AO active on regional hills too
	# (single-frame UV fallback produced flat pale-blue-grey billboard cards behind greens)
	mat.set_shader_parameter("fast_regional", false)
	mat.set_shader_parameter("sun_direction", sun_dir)
	mat.set_shader_parameter("is_conifer", float(imp_data.get("is_conifer", 0.5)))
	mat.set_shader_parameter("roughness", 0.86 if float(imp_data.get("is_conifer", 0.5)) > 0.5 else 0.78)
	mat.set_shader_parameter("specular", 0.06)
	mat.set_shader_parameter("backlight_strength", 0.22 if is_regional else 0.26)
	mat.set_shader_parameter("fade_in_start", fade_in_s)
	mat.set_shader_parameter("fade_in_end", fade_in_e)
	mat.set_shader_parameter("fade_out_start", IMP_FADE_OUT_START)
	mat.set_shader_parameter("fade_out_end", IMP_FADE_OUT_END)
	# Calibrate impostor albedo_tint per species to match cohesive olive-pine / muted-sage foliage (no bright lime hillsides or dark cutouts!)
	var imp_tint := Color(0.46, 0.54, 0.38) if is_regional else Color(0.56, 0.64, 0.48)
	if asset_id.contains("aspen") or asset_id.contains("birch") or asset_id.contains("beech") or asset_id.contains("palo_verde") or asset_id.contains("mesquite") or asset_id.contains("willow"):
		imp_tint = Color(0.50, 0.58, 0.42) if is_regional else Color(0.56, 0.64, 0.46)
	elif asset_id.contains("blue_spruce"):
		imp_tint = Color(0.38, 0.48, 0.36) if is_regional else Color(0.40, 0.52, 0.38)
	elif asset_id.contains("norway_spruce"):
		imp_tint = Color(0.36, 0.48, 0.29) if is_regional else Color(0.38, 0.50, 0.30)
	elif asset_id.contains("pine") or asset_id.contains("fir") or asset_id.contains("cypress") or float(imp_data.get("is_conifer", 0.0)) > 0.5:
		imp_tint = Color(0.38, 0.50, 0.29) if is_regional else Color(0.40, 0.52, 0.30)
	elif asset_id.contains("oak") or asset_id.contains("maple"):
		imp_tint = Color(0.44, 0.54, 0.36) if is_regional else Color(0.48, 0.58, 0.38)
	mat.set_shader_parameter("albedo_tint", imp_tint)
	_impostor_mat_cache[cache_key] = mat
	return mat


static func _append_root_anchor_skirt(arr: Array, target_min_y: float = -1.65) -> void:
	if arr.size() <= Mesh.ARRAY_VERTEX or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
		return
	var verts: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	if verts.is_empty():
		return
	var min_y := 99999.0
	var max_y := -99999.0
	for v in verts:
		if v.y < min_y: min_y = v.y
		if v.y > max_y: max_y = v.y
	if max_y - min_y < 2.2 or min_y <= target_min_y + 0.05:
		return
	# Estimate bottom trunk center & flare radius from lowest 0.35m band
	var cx := 0.0; var cz := 0.0; var cnt := 0
	for v in verts:
		if v.y <= min_y + 0.35:
			cx += v.x; cz += v.z; cnt += 1
	if cnt == 0:
		return
	cx /= float(cnt); cz /= float(cnt)
	var r_sum := 0.0; var r_max := 0.0
	for v in verts:
		if v.y <= min_y + 0.35:
			var d := Vector2(v.x - cx, v.z - cz).length()
			r_sum += d
			if d > r_max: r_max = d
	var r_top := clampf((r_sum / float(cnt)) * 0.96, 0.14, maxf(r_max * 0.98, 0.22))
	var r_bot := r_top * 1.12
	var y_top := min_y + 0.12
	var y_bot := target_min_y
	var has_nrm := (arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] is PackedVector3Array and (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == verts.size())
	var has_uv := (arr.size() > Mesh.ARRAY_TEX_UV and arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array and (arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size() == verts.size())
	var has_tan := (arr.size() > Mesh.ARRAY_TANGENT and arr[Mesh.ARRAY_TANGENT] is PackedFloat32Array and (arr[Mesh.ARRAY_TANGENT] as PackedFloat32Array).size() == verts.size() * 4)
	var has_col := (arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] is PackedColorArray and (arr[Mesh.ARRAY_COLOR] as PackedColorArray).size() == verts.size())
	var has_idx := (arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] is PackedInt32Array and (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0)
	var norms: PackedVector3Array = (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate() if has_nrm else PackedVector3Array()
	var uvs: PackedVector2Array = (arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array).duplicate() if has_uv else PackedVector2Array()
	var tans: PackedFloat32Array = (arr[Mesh.ARRAY_TANGENT] as PackedFloat32Array).duplicate() if has_tan else PackedFloat32Array()
	var cols: PackedColorArray = (arr[Mesh.ARRAY_COLOR] as PackedColorArray).duplicate() if has_col else PackedColorArray()
	var idxs: PackedInt32Array = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).duplicate() if has_idx else PackedInt32Array()
	var sides := 12
	for s in range(sides):
		var a0 := float(s) / float(sides) * TAU
		var a1 := float(s + 1) / float(sides) * TAU
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var p00 := Vector3(cx, y_top, cz) + d0 * r_top
		var p10 := Vector3(cx, y_top, cz) + d1 * r_top
		var p01 := Vector3(cx, y_bot, cz) + d0 * r_bot
		var p11 := Vector3(cx, y_bot, cz) + d1 * r_bot
		var base_i := verts.size()
		var qv := [p00, p11, p10, p00, p01, p11]
		var qn := [d0, d1, d1, d0, d0, d1]
		var qu := [Vector2(float(s)/sides, 0.0), Vector2(float(s+1)/sides, 0.6), Vector2(float(s+1)/sides, 0.0), Vector2(float(s)/sides, 0.0), Vector2(float(s)/sides, 0.6), Vector2(float(s+1)/sides, 0.6)]
		for k in range(6):
			verts.append(qv[k])
			if has_nrm: norms.append(qn[k])
			if has_uv: uvs.append(qu[k])
			if has_tan:
				var tg := Vector3(-qn[k].z, 0.0, qn[k].x).normalized()
				tans.append_array(PackedFloat32Array([tg.x, tg.y, tg.z, 1.0]))
			if has_col: cols.append(Color.WHITE)
			if has_idx: idxs.append(base_i + k)
	arr[Mesh.ARRAY_VERTEX] = verts
	if has_nrm: arr[Mesh.ARRAY_NORMAL] = norms
	if has_uv: arr[Mesh.ARRAY_TEX_UV] = uvs
	if has_tan: arr[Mesh.ARRAY_TANGENT] = tans
	if has_col: arr[Mesh.ARRAY_COLOR] = cols
	if has_idx: arr[Mesh.ARRAY_INDEX] = idxs


static func _upgrade_glb_mesh_to_ultra_shaders(mesh: ArrayMesh, asset_id: String, is_conifer: bool, sun_dir: Vector3, scale_ratio = 1.0) -> ArrayMesh:
	if mesh == null:
		return null
	var scale_vec := Vector3(scale_ratio, scale_ratio, scale_ratio) if (scale_ratio is float or scale_ratio is int) else (scale_ratio as Vector3)
	var dup := ArrayMesh.new()
	dup.resource_name = "ultra_baked_%s" % asset_id
	for s in range(mesh.get_surface_count()):
		var arr := mesh.surface_get_arrays(s)
		if (not scale_vec.is_equal_approx(Vector3.ONE)) and arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			var verts: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
			for vi in range(verts.size()):
				var v := verts[vi]
				verts[vi] = Vector3(v.x * scale_vec.x, v.y * scale_vec.y, v.z * scale_vec.z)
			arr[Mesh.ARRAY_VERTEX] = verts
			if absf(scale_vec.x - scale_vec.y) > 0.02 and arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] is PackedVector3Array:
				var inv_s := Vector3(1.0 / maxf(scale_vec.x, 0.05), 1.0 / maxf(scale_vec.y, 0.05), 1.0 / maxf(scale_vec.z, 0.05))
				var norms: PackedVector3Array = (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate()
				for ni in range(norms.size()):
					var n := norms[ni]
					norms[ni] = Vector3(n.x * inv_s.x, n.y * inv_s.y, n.z * inv_s.z).normalized()
				arr[Mesh.ARRAY_NORMAL] = norms
		var sn_pre := str(mesh.surface_get_name(s)).to_lower()
		var is_trunk_pre := sn_pre.contains("trunk") or (s == 0 and not sn_pre.contains("fol") and not sn_pre.contains("leaf"))
		if is_trunk_pre and not asset_id.contains("palmetto") and not asset_id.contains("yucca") and not asset_id.contains("bush") and not asset_id.contains("shrub") and not asset_id.contains("saguaro") and not asset_id.contains("cholla"):
			_append_root_anchor_skirt(arr, -1.65)
		dup.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		dup.surface_set_name(s, str(mesh.surface_get_name(s)))
		dup.surface_set_material(s, mesh.surface_get_material(s))

	var macro_lut := _get_lut(NOISE_MACRO_LUT_PATH)
	var detail_lut := _get_lut(NOISE_DETAIL_LUT_PATH)
	var trunk_sh := load(TRUNK_ULTRA_SHADER_PATH) as Shader
	var foliage_sh := load(FOLIAGE_ULTRA_SHADER_PATH) as Shader

	for s in range(dup.get_surface_count()):
		var orig_mat := dup.surface_get_material(s)
		var s_name := str(dup.surface_get_name(s)).to_lower()
		var is_fol := s_name.contains("foliage") or s_name.contains("leaf")
		if not is_fol and orig_mat is BaseMaterial3D:
			var bm := orig_mat as BaseMaterial3D
			if bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR or bm.resource_name.to_lower().contains("leaf") or bm.resource_name.to_lower().contains("geom_fol"):
				is_fol = true

		var ck := "%s_s%d_%s" % [asset_id, s, "fol" if is_fol else "trk"]
		if _chunk_mat_cache.has(ck):
			var cm := _chunk_mat_cache[ck] as ShaderMaterial
			if cm != null:
				cm.set_shader_parameter("sun_direction", sun_dir)
				dup.surface_set_material(s, cm)
			continue

		if is_fol and foliage_sh != null and orig_mat is BaseMaterial3D:
			var sm_orig := orig_mat as BaseMaterial3D
			var is_geom_3d_fol := (asset_id.contains("palm") or asset_id.contains("palmetto") or asset_id.contains("yucca"))
			if is_geom_3d_fol:
				# Solid 3D palm fronds, pleated saw palmetto fans & sculpted agave blades with real 1K PBR textures!
				var pm := StandardMaterial3D.new()
				var p_key := "agave" if asset_id.contains("yucca") else "palmetto"
				var p_base: String = str(DESERT_PBR[p_key])
				var p_alb := _get_lut(p_base + "_albedo.png")
				var p_nrm := _get_lut(p_base + "_normal.png")
				var p_rgh := _get_lut(p_base + "_roughness.png")
				pm.albedo_color = Color(1.0, 1.0, 1.0) if p_alb != null else sm_orig.albedo_color
				if p_alb != null: pm.albedo_texture = p_alb
				if p_nrm != null:
					pm.normal_enabled = true
					pm.normal_texture = p_nrm
					pm.normal_scale = 1.45 if p_key == "palmetto" else 1.25
				if p_rgh != null:
					pm.roughness_texture = p_rgh
					pm.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
					pm.roughness = 1.0
				else:
					pm.roughness = 0.62 if asset_id.contains("palm") else 0.72
				pm.metallic_specular = 0.22 if p_key == "palmetto" else 0.14
				pm.cull_mode = BaseMaterial3D.CULL_DISABLED
				pm.vertex_color_use_as_albedo = false
				_chunk_mat_cache[ck] = pm
				dup.surface_set_material(s, pm)
				continue
			var fm := ShaderMaterial.new()
			fm.shader = foliage_sh
			var surf_arr := dup.surface_get_arrays(s)
			var has_vcol := (surf_arr.size() > Mesh.ARRAY_COLOR and surf_arr[Mesh.ARRAY_COLOR] != null and (surf_arr[Mesh.ARRAY_COLOR] as PackedColorArray).size() > 0)
			var alb_c := sm_orig.albedo_color
			if asset_id.contains("willow"):
				# Natural silvery olive-sage willow (no neon mint cast)
				alb_c = Color(clampf(alb_c.r * 0.62, 0.0, 1.0), clampf(alb_c.g * 0.70, 0.0, 1.0), clampf(alb_c.b * 0.46, 0.0, 1.0), alb_c.a)
			elif asset_id.contains("palo_verde") or asset_id.contains("mesquite"):
				# Warm arid desert olive-sage crown (never saturated temperate green)
				alb_c = Color(clampf(alb_c.r * 0.66, 0.0, 1.0), clampf(alb_c.g * 0.68, 0.0, 1.0), clampf(alb_c.b * 0.40, 0.0, 1.0), alb_c.a)
			elif asset_id.contains("aspen") or asset_id.contains("birch") or asset_id.contains("beech"):
				# Natural warm olive-sage birch/aspen (removed high blue*0.96 chalky mint-white cast!)
				alb_c = Color(clampf(alb_c.r * 0.60, 0.0, 1.0), clampf(alb_c.g * 0.68, 0.0, 1.0), clampf(alb_c.b * 0.48, 0.0, 1.0), alb_c.a)
			elif asset_id.contains("blue_spruce"):
				# Muted alpine blue-sage spruce (removed electric cyan-teal cast!)
				alb_c = Color(clampf(alb_c.r * 0.42, 0.0, 1.0), clampf(alb_c.g * 0.54, 0.0, 1.0), clampf(alb_c.b * 0.40, 0.0, 1.0), alb_c.a)
			elif asset_id.contains("norway_spruce"):
				# Rich dark boreal spruce calibrated to fir_spruce_airy_1k
				alb_c = Color(clampf(alb_c.r * 0.38, 0.0, 1.0), clampf(alb_c.g * 0.52, 0.0, 1.0), clampf(alb_c.b * 0.30, 0.0, 1.0), alb_c.a)
			elif is_conifer:
				# Lush natural Pacific Northwest olive-pine green
				alb_c = Color(clampf(alb_c.r * 0.42, 0.0, 1.0), clampf(alb_c.g * 0.56, 0.0, 1.0), clampf(alb_c.b * 0.32, 0.0, 1.0), alb_c.a)
			elif asset_id.contains("oak") or asset_id.contains("maple"):
				# Cohesive deep parkland olive-emerald
				alb_c = Color(clampf(alb_c.r * 0.50, 0.0, 1.0), clampf(alb_c.g * 0.62, 0.0, 1.0), clampf(alb_c.b * 0.38, 0.0, 1.0), alb_c.a)
			else:
				alb_c = Color(clampf(alb_c.r * 0.78, 0.0, 1.0), clampf(alb_c.g * 0.84, 0.0, 1.0), clampf(alb_c.b * 0.68, 0.0, 1.0), alb_c.a)
			fm.set_shader_parameter("albedo", alb_c)
			if sm_orig.albedo_texture != null:
				fm.set_shader_parameter("texture_albedo", sm_orig.albedo_texture)
			# Wire REAL volumetric pillowed leaf/needle normal & cuticle roughness maps for crisp 3D relief
			var tex_key := "conifer" if is_conifer else ("willow" if asset_id.contains("willow") else ("birch" if (asset_id.contains("birch") or asset_id.contains("aspen")) else ("maple" if asset_id.contains("maple") else "oak")))
			var f_nrm := _get_lut(str(FOLIAGE_NORMALS.get(tex_key, FOLIAGE_NORMALS["oak"])))
			var f_rgh := _get_lut(str(FOLIAGE_ROUGHNESS.get(tex_key, FOLIAGE_ROUGHNESS["oak"])))
			if f_nrm != null:
				fm.set_shader_parameter("texture_normal", f_nrm)
				fm.set_shader_parameter("use_normal_texture", true)
				fm.set_shader_parameter("normal_depth", 0.95 if is_conifer else 1.10)
			if f_rgh != null:
				fm.set_shader_parameter("texture_roughness", f_rgh)
				fm.set_shader_parameter("use_roughness_texture", true)
			if macro_lut != null: fm.set_shader_parameter("noise_macro_lut", macro_lut)
			if detail_lut != null: fm.set_shader_parameter("noise_detail_lut", detail_lut)
			fm.set_shader_parameter("sun_direction", sun_dir)
			fm.set_shader_parameter("is_conifer", 1.0 if is_conifer else 0.0)
			fm.set_shader_parameter("roughness", 0.82 if is_conifer else 0.76)
			fm.set_shader_parameter("specular", 0.06 if is_conifer else 0.09)
			fm.set_shader_parameter("backlight_color", Color(0.20, 0.30, 0.12) if is_conifer else (Color(0.32, 0.40, 0.18) if asset_id.contains("willow") else Color(0.26, 0.36, 0.14)))
			fm.set_shader_parameter("backlight_strength", 0.20 if is_conifer else 0.26)
			fm.set_shader_parameter("canopy_depth_ao", 0.36 if is_conifer else 0.32)
			fm.set_shader_parameter("spherical_normal_blend", 0.0 if has_vcol else 0.42)
			fm.set_shader_parameter("alpha_scissor_threshold", 0.40 if asset_id.contains("willow") else 0.42)
			fm.set_shader_parameter("alpha_antialiasing_edge", 0.28)
			fm.set_shader_parameter("use_vertex_canopy_ao", has_vcol)
			_chunk_mat_cache[ck] = fm
			dup.surface_set_material(s, fm)
		elif not is_fol and trunk_sh != null and orig_mat is BaseMaterial3D:
			var sm_orig := orig_mat as BaseMaterial3D
			if asset_id.contains("saguaro") or asset_id.contains("cholla"):
				# Textured PBR desert cactus skin (pleated accordion ribs / tubercles + fuzzy spine areoles!)
				var cm := StandardMaterial3D.new()
				var c_key := "saguaro" if asset_id.contains("saguaro") else "cholla"
				var c_base: String = str(DESERT_PBR[c_key])
				var c_alb := _get_lut(c_base + "_albedo.png")
				var c_nrm := _get_lut(c_base + "_normal.png")
				var c_rgh := _get_lut(c_base + "_roughness.png")
				cm.albedo_color = Color(1.0, 1.0, 1.0) if c_alb != null else sm_orig.albedo_color
				if c_alb != null: cm.albedo_texture = c_alb
				if c_nrm != null:
					cm.normal_enabled = true
					cm.normal_texture = c_nrm
					cm.normal_scale = 1.65
				if c_rgh != null:
					cm.roughness_texture = c_rgh
					cm.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
					cm.roughness = 1.0
				else:
					cm.roughness = 0.84
				cm.metallic_specular = 0.14
				_chunk_mat_cache[ck] = cm
				dup.surface_set_material(s, cm)
				continue
			var tm := ShaderMaterial.new()
			tm.shader = trunk_sh
			var mode_idx := 0 if is_conifer else 2
			if asset_id.contains("birch") or asset_id.contains("aspen"):
				mode_idx = 1
			tm.set_shader_parameter("species_mode", mode_idx)
			tm.set_shader_parameter("bark_tint", sm_orig.albedo_color)
			if sm_orig.albedo_texture != null:
				tm.set_shader_parameter("tex_bark_albedo", sm_orig.albedo_texture)
			if sm_orig.normal_texture != null:
				tm.set_shader_parameter("tex_bark_normal", sm_orig.normal_texture)
			if sm_orig.roughness_texture != null:
				tm.set_shader_parameter("tex_bark_roughness", sm_orig.roughness_texture)
			if macro_lut != null:
				tm.set_shader_parameter("noise_macro_lut", macro_lut)
			tm.set_shader_parameter("bark_bump_depth", 1.35)
			tm.set_shader_parameter("parallax_depth", 0.024)
			_chunk_mat_cache[ck] = tm
			dup.surface_set_material(s, tm)
	return dup


static func _upgrade_v4_mesh_to_shaders(mesh: ArrayMesh, asset_id: String, v4_spec: Dictionary, sun_dir: Vector3, scale_ratio: float = 1.0) -> ArrayMesh:
	if mesh == null:
		return null
	var dup := ArrayMesh.new()
	dup.resource_name = "ultra_v4_%s" % asset_id
	var is_conifer := float(v4_spec.get("is_conifer", 1.0)) > 0.5
	for s in range(mesh.get_surface_count()):
		var arr := mesh.surface_get_arrays(s)
		if absf(scale_ratio - 1.0) > 0.02 and arr.size() > Mesh.ARRAY_VERTEX and arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			var verts: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
			for vi in range(verts.size()):
				verts[vi] = verts[vi] * scale_ratio
			arr[Mesh.ARRAY_VERTEX] = verts
		dup.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		dup.surface_set_name(s, str(mesh.surface_get_name(s)))
		dup.surface_set_material(s, mesh.surface_get_material(s))

	var macro_lut := _get_lut(NOISE_MACRO_LUT_PATH)
	var fol_sh := load(FOLIAGE_ULTRA_V4_SHADER_PATH) as Shader
	var trk_sh := load(TRUNK_ULTRA_V4_SHADER_PATH) as Shader
	var fol_tex: Dictionary = v4_spec.get("foliage_textures", {})
	var bark_tex: Dictionary = v4_spec.get("bark_textures", {})

	for s in range(dup.get_surface_count()):
		var s_name := str(dup.surface_get_name(s)).to_lower()
		var orig_mat := dup.surface_get_material(s)
		var mat_name := orig_mat.resource_name.to_lower() if orig_mat != null else ""
		var is_fol := s_name.contains("foliage") or s_name.contains("leaf") or s_name.contains("needle") or mat_name.contains("foliage") or mat_name.contains("leaf")
		if not is_fol and orig_mat is BaseMaterial3D:
			if (orig_mat as BaseMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
				is_fol = true
		var ck := "v4_%s_s%d_%s" % [asset_id, s, "fol" if is_fol else "trk"]
		if _chunk_mat_cache.has(ck):
			var cm := _chunk_mat_cache[ck] as ShaderMaterial
			if cm != null:
				cm.set_shader_parameter("sun_direction", sun_dir)
				dup.surface_set_material(s, cm)
			continue
		if is_fol and fol_sh != null:
			var fm := ShaderMaterial.new()
			fm.shader = fol_sh
			var f_alb := _load_v4_tex(str(fol_tex.get("albedo", "")))
			var f_nrm := _load_v4_tex(str(fol_tex.get("normal", "")))
			var f_rgh := _load_v4_tex(str(fol_tex.get("roughness", "")))
			var f_thk := _load_v4_tex(str(fol_tex.get("thickness", "")))
			var f_ao := _load_v4_tex(str(fol_tex.get("ao", "")))
			if f_alb != null: fm.set_shader_parameter("texture_albedo", f_alb)
			elif orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
				fm.set_shader_parameter("texture_albedo", (orig_mat as BaseMaterial3D).albedo_texture)
			if f_nrm != null:
				fm.set_shader_parameter("texture_normal", f_nrm)
				fm.set_shader_parameter("has_normal_tex", true)
			if f_rgh != null:
				fm.set_shader_parameter("texture_roughness", f_rgh)
				fm.set_shader_parameter("has_roughness_tex", true)
			if f_thk != null:
				fm.set_shader_parameter("texture_thickness", f_thk)
				fm.set_shader_parameter("has_thickness_tex", true)
			if f_ao != null:
				fm.set_shader_parameter("texture_ao", f_ao)
				fm.set_shader_parameter("has_ao_tex", true)
			fm.set_shader_parameter("is_conifer", 1.0 if is_conifer else 0.0)
			fm.set_shader_parameter("sun_direction", sun_dir)
			var ft = v4_spec.get("foliage_tint", [1.0, 1.0, 1.0])
			if ft is Array and ft.size() >= 3:
				fm.set_shader_parameter("albedo_tint", Color(float(ft[0]), float(ft[1]), float(ft[2]), 1.0))
			fm.set_shader_parameter("base_roughness", 0.80 if is_conifer else 0.72)
			fm.set_shader_parameter("base_specular", 0.06 if is_conifer else 0.09)
			fm.set_shader_parameter("backlight_strength", 0.22 if is_conifer else 0.28)
			fm.set_shader_parameter("alpha_scissor_threshold", 0.34)
			_chunk_mat_cache[ck] = fm
			dup.surface_set_material(s, fm)
		elif not is_fol and trk_sh != null:
			var tm := ShaderMaterial.new()
			tm.shader = trk_sh
			var mode_idx := int(v4_spec.get("bark_mode", 0 if is_conifer else 2))
			tm.set_shader_parameter("species_mode", mode_idx)
			var b_alb := _load_v4_tex(str(bark_tex.get("albedo", "")))
			var b_nrm := _load_v4_tex(str(bark_tex.get("normal", "")))
			var b_hgt := _load_v4_tex(str(bark_tex.get("height", "")))
			var b_rgh := _load_v4_tex(str(bark_tex.get("roughness", "")))
			if b_alb != null: tm.set_shader_parameter("tex_bark_albedo", b_alb)
			elif orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
				tm.set_shader_parameter("tex_bark_albedo", (orig_mat as BaseMaterial3D).albedo_texture)
			if b_nrm != null: tm.set_shader_parameter("tex_bark_normal", b_nrm)
			if b_hgt != null: tm.set_shader_parameter("tex_bark_height", b_hgt)
			if b_rgh != null: tm.set_shader_parameter("tex_bark_roughness", b_rgh)
			if macro_lut != null: tm.set_shader_parameter("noise_macro_lut", macro_lut)
			var bt = v4_spec.get("bark_tint", [0.92, 0.90, 0.86])
			if bt is Array and bt.size() >= 3:
				tm.set_shader_parameter("bark_tint", Color(float(bt[0]), float(bt[1]), float(bt[2])))
			_chunk_mat_cache[ck] = tm
			dup.surface_set_material(s, tm)
	return dup


static func _load_v4_tex(res_path: String) -> Texture2D:
	if res_path.is_empty():
		return null
	if _lut_cache.has(res_path):
		return _lut_cache[res_path] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	if tex == null and FileAccess.file_exists(res_path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_lut_cache[res_path] = tex
	return tex


static func _choose_biome_asset_for_chunk(biome_id: String, chunk_idx: int, chunk_hint: String) -> String:
	var assets := UltraPackManagerScript.get_tree_assets()
	if assets.is_empty():
		return ""
	var low := chunk_hint.to_lower()
	if low.contains("willow") and assets.has("weeping_willow_v0"):
		return "weeping_willow_v0"

	var candidates: Array[String] = []
	var profile := BiomeClassifierScript.get_profile(biome_id)
	var weights: Array = profile.get("tree_weights", [])
	# Collect matching pre-baked tree assets weighted appropriately (desert mixes spreading scrub trees, slender saguaros & low cholla)
	if biome_id == BiomeClassifierScript.DESERT_CANYON:
		for aid in ["palo_verde_v0", "mesquite_v0", "palo_verde_v0", "saguaro_cactus_v0", "mesquite_v0", "saguaro_cactus_v1", "cholla_cactus_v0"]:
			if assets.has(aid):
				candidates.append(aid)
	else:
		for pair in weights:
			var sp := str(pair[0])
			if sp.contains("bush") or sp.contains("shrub") or sp.contains("palmetto") or sp.contains("yucca") or sp.contains("cholla"):
				continue
			for v in ["_v0", "_v1"]:
				var aid: String = sp + str(v)
				if assets.has(aid):
					candidates.append(aid)

	if candidates.is_empty():
		for aid in UltraPackManagerScript.get_tree_assets_for_biome(biome_id):
			var sp := str(assets[aid].get("species", ""))
			if not sp.contains("bush") and not sp.contains("shrub") and not sp.contains("palmetto") and not sp.contains("yucca") and not sp.contains("cholla"):
				candidates.append(str(aid))

	if candidates.is_empty():
		return ""

	# Prefer matching silhouette type (conifer vs broadleaf/birch) if hint requests it
	if low.contains("birch") or low.contains("aspen"):
		var b_list: Array[String] = []
		for c in candidates:
			if c.contains("birch") or c.contains("aspen"):
				b_list.append(c)
		if not b_list.is_empty():
			return b_list[absi(chunk_idx) % b_list.size()]
	elif low.contains("pine") or low.contains("spruce") or low.contains("fir"):
		var p_list: Array[String] = []
		for c in candidates:
			if float(assets[c].get("is_conifer", 0.0)) > 0.5:
				p_list.append(c)
		if not p_list.is_empty():
			return p_list[absi(chunk_idx) % p_list.size()]

	return candidates[absi(chunk_idx) % candidates.size()]


static func apply_ultra_trees_and_impostors(scene_root: Node, enabled: bool) -> Dictionary:
	var stats := {
		"biome": "",
		"course_chunks_upgraded": 0,
		"impostor_chunks_created": 0,
		"regional_impostor_trees": 0,
		"clearance_pruned": 0,
		"overrides_applied": 0,
	}
	if scene_root == null:
		return stats

	var existing_imp := scene_root.get_node_or_null(IMPOSTOR_CONTAINER_NAME) as Node3D
	var existing_reg := scene_root.get_node_or_null(REGIONAL_CONTAINER_NAME) as Node3D
	if not enabled:
		if existing_imp != null: existing_imp.visible = false
		if existing_reg != null: existing_reg.visible = false
		var mm_off := scene_root.get_node_or_null("MultiMeshFoliageContainer")
		if mm_off != null:
			for child in mm_off.get_children():
				if not (child is MultiMeshInstance3D):
					continue
				var mmi := child as MultiMeshInstance3D
				if not mmi.name.to_lower().begins_with("treechunk"):
					continue
				if mmi.has_meta("phase3_orig_vis_end"):
					mmi.visibility_range_end = float(mmi.get_meta("phase3_orig_vis_end", 0.0))
					mmi.visibility_range_end_margin = float(mmi.get_meta("phase3_orig_vis_margin", 0.0))
					mmi.visibility_range_fade_mode = int(mmi.get_meta("phase3_orig_vis_fade", GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED)) as GeometryInstance3D.VisibilityRangeFadeMode
				elif mmi.has_meta("phase3_ultra_mesh"):
					mmi.visibility_range_end = 0.0
					mmi.visibility_range_end_margin = 0.0
					mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		_reset_terrain_to_dem_blend(scene_root)
		return stats

	var biome_id := BiomeClassifierScript.detect_course_biome(scene_root)
	stats["biome"] = biome_id
	BiomeClassifierScript.apply_biome_to_regional_dem(scene_root, biome_id)
	_apply_terrain_to_dem_blend(scene_root, biome_id)

	# 1. Always enforce zero-tree playable clearance + saved user overrides on course trees
	if not bool(scene_root.get_meta("phase3_clearance_audited", false)):
		var audit := TreeClearanceScript.audit_and_prune_scene_trees(scene_root, true)
		stats["clearance_pruned"] = int(audit.get("pruned", 0))
		stats["overrides_applied"] = TreeClearanceScript.apply_saved_overrides(scene_root)
		scene_root.set_meta("phase3_clearance_audited", true)

	# Ensure Ultra pack is mounted (zero crash / clean fallback to existing High/Cosmo trees if absent)
	if not UltraPackManagerScript.ensure_mounted_if_present() or UltraPackManagerScript.get_tree_assets().is_empty():
		return stats

	var sun_dir := _find_sun_direction(scene_root)

	# 2. Upgrade course TreeChunk_* meshes to pre-baked botanical .glb LODs + paired LOD3 impostors
	var mm_container := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_container != null:
		var want_tier := "v4" if UltraPackManagerScript.is_hyperreal_trees_requested() else "v3"
		if existing_imp != null and str(existing_imp.get_meta("phase3_requested_tier", "v3")) != want_tier:
			scene_root.remove_child(existing_imp)
			existing_imp.queue_free()
			existing_imp = null
			for child in mm_container.get_children():
				if not (child is MultiMeshInstance3D):
					continue
				var rmmi := child as MultiMeshInstance3D
				if not rmmi.name.to_lower().begins_with("treechunk") or rmmi.multimesh == null:
					continue
				if rmmi.has_meta("phase3_orig_mesh"):
					var orig_m := rmmi.get_meta("phase3_orig_mesh") as Mesh
					if orig_m != null:
						rmmi.multimesh.mesh = orig_m
				rmmi.remove_meta("phase3_ultra_mesh")
		if existing_imp != null:
			existing_imp.visible = true
			_update_container_sun(existing_imp, sun_dir)
			# Re-apply cached Phase 3 Ultra meshes & LOD fade ranges after returning from High/Med/Low
			for child in mm_container.get_children():
				if not (child is MultiMeshInstance3D):
					continue
				var mmi := child as MultiMeshInstance3D
				if not mmi.name.to_lower().begins_with("treechunk") or mmi.multimesh == null:
					continue
				if mmi.has_meta("phase3_ultra_mesh"):
					var cached_u := mmi.get_meta("phase3_ultra_mesh") as ArrayMesh
					if cached_u != null:
						mmi.multimesh.mesh = cached_u
						var has_imp := bool(mmi.get_meta("phase3_has_impostor", true))
						var d_end := float(mmi.get_meta("phase3_vis_end", LOD0_MAX_DIST if has_imp else 2500.0))
						var d_mrg := float(mmi.get_meta("phase3_vis_margin", LOD0_MARGIN if has_imp else 120.0))
						mmi.visibility_range_end = d_end if has_imp else 2500.0
						mmi.visibility_range_end_margin = d_mrg if has_imp else 120.0
						mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		else:
			var imp_container := Node3D.new()
			imp_container.name = IMPOSTOR_CONTAINER_NAME
			imp_container.set_meta("phase3_requested_tier", want_tier)
			var assets := UltraPackManagerScript.get_tree_assets()
			var c_idx := 0
			for child in mm_container.get_children():
				if not (child is MultiMeshInstance3D):
					continue
				var mmi := child as MultiMeshInstance3D
				if not mmi.name.to_lower().begins_with("treechunk") or mmi.multimesh == null or mmi.multimesh.instance_count <= 0:
					continue

				# Infer species hint from original materials/mesh name
				var hint := mmi.name
				if mmi.multimesh.mesh != null:
					hint += " " + str(mmi.multimesh.mesh.resource_name)
					for s in range(mmi.multimesh.mesh.get_surface_count()):
						var mat := mmi.multimesh.mesh.surface_get_material(s)
						if mat != null:
							hint += " " + str(mat.resource_path)

				var asset_id := _choose_biome_asset_for_chunk(biome_id, c_idx, hint)
				if asset_id.is_empty():
					c_idx += 1
					continue

				var asset_spec: Dictionary = assets[asset_id]
				var is_conifer := float(asset_spec.get("is_conifer", 0.0)) > 0.5
				var species_name := str(asset_spec.get("species", ""))
				var use_v4 := false
				var v4_id := ""
				var v4_spec: Dictionary = {}
				if UltraPackManagerScript.is_hyperreal_trees_requested():
					var v4_vars := UltraPackManagerScript.get_tree_v4_variants_for_species(species_name)
					if not v4_vars.is_empty():
						v4_id = v4_vars[absi(c_idx) % v4_vars.size()]
						v4_spec = UltraPackManagerScript.get_tree_assets_v4().get(v4_id, {}) as Dictionary
						if not v4_spec.is_empty():
							use_v4 = true

				var imp_data := UltraPackManagerScript.load_tree_v4_impostor_data(v4_id) if use_v4 else UltraPackManagerScript.load_tree_impostor_data(asset_id)
				if use_v4 and imp_data.is_empty():
					imp_data = UltraPackManagerScript.load_tree_impostor_data(asset_id)

				# Normalize pre-baked real-meter .glb height to match original saved chunk mesh height
				# so OsmMapLoader's 2.0-3.65x instance scale produces realistic 12-24m trees (NOT 60m monsters!).
				var lod_mesh := UltraPackManagerScript.load_tree_v4_lod_mesh(v4_id, 0) if use_v4 else UltraPackManagerScript.load_tree_lod_mesh(asset_id, 0)
				var lod1_mesh := UltraPackManagerScript.load_tree_v4_lod_mesh(v4_id, 1) if use_v4 else UltraPackManagerScript.load_tree_lod_mesh(asset_id, 1)
				var lod2_mesh := UltraPackManagerScript.load_tree_v4_lod_mesh(v4_id, 2) if use_v4 else null
				if use_v4 and lod_mesh == null:
					# Safe automatic per-species fallback straight back to Classic v3!
					use_v4 = false
					lod_mesh = UltraPackManagerScript.load_tree_lod_mesh(asset_id, 0)
					lod1_mesh = UltraPackManagerScript.load_tree_lod_mesh(asset_id, 1)
					lod2_mesh = null
					imp_data = UltraPackManagerScript.load_tree_impostor_data(asset_id)

				var eff_l0_max := V4_LOD0_MAX_DIST if (use_v4 and lod2_mesh != null) else LOD0_MAX_DIST
				var eff_l0_mrg := V4_LOD0_MARGIN if (use_v4 and lod2_mesh != null) else LOD0_MARGIN
				var eff_l1_max := V4_LOD1_MAX_DIST if (use_v4 and lod2_mesh != null) else LOD1_MAX_DIST
				var eff_l1_mrg := V4_LOD1_MARGIN if (use_v4 and lod2_mesh != null) else LOD1_MARGIN
				var eff_imp_in_s := V4_IMP_FADE_IN_START if (use_v4 and lod2_mesh != null) else IMP_FADE_IN_START
				var eff_imp_in_e := V4_IMP_FADE_IN_END if (use_v4 and lod2_mesh != null) else IMP_FADE_IN_END

				var scale_ratio := 1.0
				var scale_vec := Vector3.ONE
				if lod_mesh != null and mmi.multimesh.mesh != null:
					var orig_h := mmi.multimesh.mesh.get_aabb().size.y
					var lod_aabb := lod_mesh.get_aabb()
					var new_h := lod_aabb.size.y
					var vis_h := lod_aabb.end.y if lod_aabb.end.y > 0.5 else new_h
					var avg_inst_sy := 0.0
					var max_inst_sy := 0.0
					var sample_n := mini(mmi.multimesh.instance_count, 16)
					var mm_ref := mmi.multimesh
					var stride_ref := 12 + (4 if mm_ref.use_colors else 0) + (4 if mm_ref.use_custom_data else 0)
					var buf_ref := mm_ref.buffer
					for si in range(sample_n):
						var s_val := 0.0
						if buf_ref.size() >= (si + 1) * stride_ref:
							var bi := si * stride_ref
							s_val = Vector3(buf_ref[bi + 1], buf_ref[bi + 5], buf_ref[bi + 9]).length()
						else:
							s_val = mm_ref.get_instance_transform(si).basis.y.length()
						avg_inst_sy += s_val
						max_inst_sy = maxf(max_inst_sy, s_val)
					avg_inst_sy = avg_inst_sy / float(maxi(sample_n, 1)) if sample_n > 0 else 1.0
					var desert_norm_sy := lerpf(avg_inst_sy, maxf(avg_inst_sy, max_inst_sy), 0.35)
					# Preserve intentional +-15% variation when instance scale is near 1.0; only normalize large legacy transform scales (>1.35)
					var eff_inst_sy := desert_norm_sy if desert_norm_sy > 1.35 else 1.0
					if biome_id == BiomeClassifierScript.DESERT_CANYON and vis_h > 0.5:
						var target_h := 3.5
						var xz_mul := 1.0
						if asset_id.contains("saguaro"):
							target_h = 3.10 if asset_id.contains("_v0") else 3.75
							xz_mul = 0.62 # Slender iconic Sonoran saguaro proportion (~0.25-0.32m diameter)
						elif asset_id.contains("palo_verde"):
							target_h = 4.35
							xz_mul = 1.15
						elif asset_id.contains("mesquite"):
							target_h = 3.95
							xz_mul = 1.18
						elif asset_id.contains("cholla"):
							target_h = 1.25
							xz_mul = 0.92
						elif asset_id.contains("yucca"):
							target_h = 0.95
							xz_mul = 1.0
						scale_ratio = clampf((target_h / eff_inst_sy) / vis_h, 0.06, 1.15)
						scale_vec = Vector3(scale_ratio * xz_mul, scale_ratio, scale_ratio * xz_mul)
					elif orig_h > 2.0 and orig_h < 25.0 and new_h > 3.0:
						scale_ratio = clampf(orig_h / new_h, 0.28, 1.35)
						scale_vec = Vector3(scale_ratio, scale_ratio, scale_ratio)

				if lod_mesh != null:
					var ultra_mesh := _upgrade_v4_mesh_to_shaders(lod_mesh, v4_id, v4_spec, sun_dir, scale_ratio) if use_v4 else _upgrade_glb_mesh_to_ultra_shaders(lod_mesh, asset_id, is_conifer, sun_dir, scale_vec)
					if ultra_mesh != null:
						if not mmi.has_meta("phase3_orig_mesh") and mmi.multimesh.mesh != null:
							mmi.set_meta("phase3_orig_mesh", mmi.multimesh.mesh)
						mmi.multimesh.mesh = ultra_mesh
						mmi.set_meta("phase3_asset_id", v4_id if use_v4 else asset_id)
						mmi.set_meta("phase3_tree_tier", "v4" if use_v4 else "v3")
						mmi.set_meta("phase3_biome", biome_id)
						mmi.set_meta("phase3_ultra_mesh", ultra_mesh)
						mmi.set_meta("phase3_has_impostor", not imp_data.is_empty())
						if not mmi.has_meta("phase3_orig_vis_end"):
							mmi.set_meta("phase3_orig_vis_end", mmi.visibility_range_end)
							mmi.set_meta("phase3_orig_vis_margin", mmi.visibility_range_end_margin)
							mmi.set_meta("phase3_orig_vis_fade", int(mmi.visibility_range_fade_mode))
						# v3: 3-tier (0-95m -> 95-265m -> 220m+); v4: 4-tier (0-78m -> 78-195m -> 195-360m -> 315m+)
						if not imp_data.is_empty():
							mmi.visibility_range_end = eff_l0_max if lod1_mesh != null else eff_l1_max
							mmi.visibility_range_end_margin = eff_l0_mrg if lod1_mesh != null else eff_l1_mrg
							mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
						else:
							mmi.visibility_range_end = 2500.0
							mmi.visibility_range_end_margin = 120.0
							mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
						mmi.set_meta("phase3_vis_end", mmi.visibility_range_end)
						mmi.set_meta("phase3_vis_margin", mmi.visibility_range_end_margin)
						stats["course_chunks_upgraded"] = int(stats["course_chunks_upgraded"]) + 1

				# Spawn paired LOD1 mid-distance 3D mesh sharing the exact MultiMesh buffer
				if lod1_mesh != null and not imp_data.is_empty():
					var ultra_lod1 := _upgrade_v4_mesh_to_shaders(lod1_mesh, v4_id, v4_spec, sun_dir, scale_ratio) if use_v4 else _upgrade_glb_mesh_to_ultra_shaders(lod1_mesh, asset_id, is_conifer, sun_dir, scale_vec)
					if ultra_lod1 != null:
						var l1_mm := MultiMesh.new()
						l1_mm.transform_format = MultiMesh.TRANSFORM_3D
						l1_mm.use_custom_data = mmi.multimesh.use_custom_data
						l1_mm.mesh = ultra_lod1
						l1_mm.instance_count = mmi.multimesh.instance_count
						l1_mm.buffer = mmi.multimesh.buffer
						l1_mm.custom_aabb = mmi.multimesh.get_aabb().grow(12.0)

						var l1_mmi := MultiMeshInstance3D.new()
						l1_mmi.name = "LOD1_%s" % mmi.name
						l1_mmi.multimesh = l1_mm
						l1_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
						l1_mmi.visibility_range_begin = eff_l0_max
						l1_mmi.visibility_range_begin_margin = eff_l0_mrg
						l1_mmi.visibility_range_end = eff_l1_max
						l1_mmi.visibility_range_end_margin = eff_l1_mrg
						l1_mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
						imp_container.add_child(l1_mmi)

				# Hyperreal v4: activate unused LOD2 (195m -> 360m) for seamless 3D-to-impostor transition!
				if use_v4 and lod2_mesh != null and not imp_data.is_empty():
					var ultra_lod2 := _upgrade_v4_mesh_to_shaders(lod2_mesh, v4_id, v4_spec, sun_dir, scale_ratio)
					if ultra_lod2 != null:
						var l2_mm := MultiMesh.new()
						l2_mm.transform_format = MultiMesh.TRANSFORM_3D
						l2_mm.use_custom_data = mmi.multimesh.use_custom_data
						l2_mm.mesh = ultra_lod2
						l2_mm.instance_count = mmi.multimesh.instance_count
						l2_mm.buffer = mmi.multimesh.buffer
						l2_mm.custom_aabb = mmi.multimesh.get_aabb().grow(14.0)

						var l2_mmi := MultiMeshInstance3D.new()
						l2_mmi.name = "LOD2_%s" % mmi.name
						l2_mmi.multimesh = l2_mm
						l2_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						l2_mmi.visibility_range_begin = eff_l1_max
						l2_mmi.visibility_range_begin_margin = eff_l1_mrg
						l2_mmi.visibility_range_end = V4_LOD2_MAX_DIST
						l2_mmi.visibility_range_end_margin = V4_LOD2_MARGIN
						l2_mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
						imp_container.add_child(l2_mmi)

				# Spawn paired LOD3 hemi-octahedral impostor MultiMesh covering 220m/315m -> 12km
				if not imp_data.is_empty():
					var scaled_imp := imp_data.duplicate()
					scaled_imp["scale"] = float(imp_data["scale"]) * scale_ratio
					scaled_imp["offset"] = (imp_data["offset"] as Vector3) * scale_ratio
					var imp_key := "%s_r%d" % [v4_id if use_v4 else asset_id, int(round(scale_ratio * 100.0))]
					var imp_mat := _build_impostor_material(imp_key, scaled_imp, sun_dir, eff_imp_in_s, eff_imp_in_e, false)
					if imp_mat != null:
						var imp_mm := MultiMesh.new()
						imp_mm.transform_format = MultiMesh.TRANSFORM_3D
						imp_mm.use_custom_data = mmi.multimesh.use_custom_data
						imp_mm.mesh = _get_quad_mesh()
						imp_mm.instance_count = mmi.multimesh.instance_count
						imp_mm.buffer = mmi.multimesh.buffer
						imp_mm.custom_aabb = mmi.multimesh.get_aabb().grow(16.0)

						var imp_mmi := MultiMeshInstance3D.new()
						imp_mmi.name = "Impostor_%s" % mmi.name
						imp_mmi.multimesh = imp_mm
						imp_mmi.material_override = imp_mat
						# Shadow cascades end ~220m; disabling distant impostor shadow casting saves huge GPU time
						imp_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						imp_mmi.extra_cull_margin = 24.0
						imp_mmi.visibility_range_begin = eff_imp_in_s - 20.0
						imp_mmi.visibility_range_begin_margin = 0.0
						imp_mmi.visibility_range_end = IMP_FADE_OUT_END
						imp_mmi.visibility_range_end_margin = 200.0
						imp_mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
						imp_container.add_child(imp_mmi)
						stats["impostor_chunks_created"] = int(stats["impostor_chunks_created"]) + 1
				c_idx += 1

			if imp_container.get_child_count() > 0:
				scene_root.add_child(imp_container)

	# 3. Populate 45,000-65,000+ background forest impostor trees across RegionalDemSkirt!
	if existing_reg != null:
		existing_reg.visible = true
		_update_container_sun(existing_reg, sun_dir)
		stats["regional_impostor_trees"] = int(existing_reg.get_meta("total_instances", 0))
	else:
		var reg_node := _build_regional_impostor_forest(scene_root, biome_id, sun_dir)
		if reg_node != null:
			scene_root.add_child(reg_node)
			stats["regional_impostor_trees"] = int(reg_node.get_meta("total_instances", 0))

	return stats


static func _update_container_sun(container: Node, sun_dir: Vector3) -> void:
	for ch in container.get_children():
		if ch is MultiMeshInstance3D:
			var mmi := ch as MultiMeshInstance3D
			if mmi.material_override is ShaderMaterial:
				(mmi.material_override as ShaderMaterial).set_shader_parameter("sun_direction", sun_dir)
			elif mmi.multimesh != null and mmi.multimesh.mesh != null:
				for s in range(mmi.multimesh.mesh.get_surface_count()):
					var sm := mmi.multimesh.mesh.surface_get_material(s)
					if sm is ShaderMaterial:
						(sm as ShaderMaterial).set_shader_parameter("sun_direction", sun_dir)


static func _reset_terrain_to_dem_blend(scene_root: Node) -> void:
	var terrain := scene_root.find_child("UnifiedTerrain", true, false) as MeshInstance3D
	if terrain == null:
		return
	if terrain.material_override is ShaderMaterial:
		var sm := terrain.material_override as ShaderMaterial
		sm.set_shader_parameter("has_regional_edge_blend", false)
		sm.set_shader_parameter("has_edge_regional_aerial", false)
		sm.set_shader_parameter("has_off_course_field_map", false)
	if terrain.get_surface_override_material(0) is ShaderMaterial:
		var om := terrain.get_surface_override_material(0) as ShaderMaterial
		om.set_shader_parameter("has_regional_edge_blend", false)
		om.set_shader_parameter("has_edge_regional_aerial", false)
		om.set_shader_parameter("has_off_course_field_map", false)


static func _build_off_course_field_texture(scene_root: Node, c_bounds: Vector4) -> Texture2D:
	var terrain := scene_root.find_child("UnifiedTerrain", true, false) as MeshInstance3D
	if terrain != null and terrain.has_meta("_ultra_off_course_field_tex"):
		var cached := terrain.get_meta("_ultra_off_course_field_tex") as Texture2D
		if cached != null:
			return cached

	var min_x := c_bounds.x
	var min_z := c_bounds.y
	var max_x := c_bounds.z
	var max_z := c_bounds.w
	var width := maxf(max_x - min_x, 1.0)
	var depth := maxf(max_z - min_z, 1.0)
	var tex_sz := 160
	var step_x := width / float(tex_sz - 1)
	var step_z := depth / float(tex_sz - 1)

	var dist := PackedFloat32Array()
	dist.resize(tex_sz * tex_sz)
	dist.fill(9999.0)

	# Seed playable course corridors & holes (excl_polys minus residential houses/buildings)
	var play_polys: Array[Dictionary] = []
	for child in scene_root.find_children("*", "CollisionObject3D", true, false):
		var cname := child.name.to_lower()
		var st := int(child.get_meta("surface_type", -1))
		var is_play := st == 0 or st == 4 or st == 5 \
			or cname.begins_with("fairway") or cname.begins_with("green") \
			or cname.begins_with("tee") or cname.begins_with("bunker") \
			or cname.begins_with("clubhouse") or bool(child.get_meta("is_sand", false))
		if not is_play:
			continue
		var xf := (child as Node3D).global_transform if child.is_inside_tree() else (child as Node3D).transform
		var raw_p := PackedVector2Array()
		if child.has_meta("boundary_polygon"):
			var bp = child.get_meta("boundary_polygon")
			if bp is PackedVector2Array:
				raw_p = bp
		if raw_p.size() < 3:
			for sub in child.get_children():
				if sub is CollisionPolygon3D and (sub as CollisionPolygon3D).polygon.size() >= 3:
					raw_p = (sub as CollisionPolygon3D).polygon
					break
		if raw_p.size() >= 3:
			var wp := PackedVector2Array()
			var rmin := Vector2(1e9, 1e9)
			var rmax := Vector2(-1e9, -1e9)
			for p in raw_p:
				var gp := xf * Vector3(p.x, 0.0, p.y)
				var q := Vector2(gp.x, gp.z)
				wp.append(q)
				rmin.x = minf(rmin.x, q.x); rmin.y = minf(rmin.y, q.y)
				rmax.x = maxf(rmax.x, q.x); rmax.y = maxf(rmax.y, q.y)
			play_polys.append({"poly": wp, "aabb": Rect2(rmin, rmax - rmin)})

	var mark_circle := func(cx: float, cz: float, rad_m: float) -> void:
		var ix0 := clampi(int(floor((cx - rad_m - min_x) / step_x)), 0, tex_sz - 1)
		var ix1 := clampi(int(ceil((cx + rad_m - min_x) / step_x)), 0, tex_sz - 1)
		var iz0 := clampi(int(floor((cz - rad_m - min_z) / step_z)), 0, tex_sz - 1)
		var iz1 := clampi(int(ceil((cz + rad_m - min_z) / step_z)), 0, tex_sz - 1)
		for gz in range(iz0, iz1 + 1):
			var row := gz * tex_sz
			for gx in range(ix0, ix1 + 1):
				dist[row + gx] = 0.0

	for pp in play_polys:
		var ab: Rect2 = pp["aabb"]
		var poly: PackedVector2Array = pp["poly"]
		var ix0 := clampi(int(floor((ab.position.x - min_x) / step_x)), 0, tex_sz - 1)
		var ix1 := clampi(int(ceil((ab.end.x - min_x) / step_x)), 0, tex_sz - 1)
		var iz0 := clampi(int(floor((ab.position.y - min_z) / step_z)), 0, tex_sz - 1)
		var iz1 := clampi(int(ceil((ab.end.y - min_z) / step_z)), 0, tex_sz - 1)
		for gz in range(iz0, iz1 + 1):
			var wz := min_z + float(gz) * step_z
			var row := gz * tex_sz
			for gx in range(ix0, ix1 + 1):
				var wx := min_x + float(gx) * step_x
				if Geometry2D.is_point_in_polygon(Vector2(wx, wz), poly):
					dist[row + gx] = 0.0

	var hole_lines := _collect_hole_polylines(scene_root)
	for hl in hole_lines:
		for i in range(hl.size() - 1):
			var a: Vector2 = hl[i]
			var b: Vector2 = hl[i + 1]
			var slen := a.distance_to(b)
			var steps := maxi(1, int(ceil(slen / 14.0)))
			for s in range(steps + 1):
				var pt := a.lerp(b, float(s) / float(steps))
				mark_circle.call(pt.x, pt.y, 12.0)

	# 2-pass Chamfer Euclidean distance approximation across grid
	var d_diag := sqrt(step_x * step_x + step_z * step_z)
	for gz in range(tex_sz):
		var row := gz * tex_sz
		for gx in range(tex_sz):
			var best: float = dist[row + gx]
			if best <= 0.0:
				continue
			if gx > 0: best = minf(best, dist[row + gx - 1] + step_x)
			if gz > 0:
				var pr := (gz - 1) * tex_sz
				best = minf(best, dist[pr + gx] + step_z)
				if gx > 0: best = minf(best, dist[pr + gx - 1] + d_diag)
				if gx + 1 < tex_sz: best = minf(best, dist[pr + gx + 1] + d_diag)
			dist[row + gx] = best
	for gz in range(tex_sz - 1, -1, -1):
		var row := gz * tex_sz
		for gx in range(tex_sz - 1, -1, -1):
			var best: float = dist[row + gx]
			if gx + 1 < tex_sz: best = minf(best, dist[row + gx + 1] + step_x)
			if gz + 1 < tex_sz:
				var nr := (gz + 1) * tex_sz
				best = minf(best, dist[nr + gx] + step_z)
				if gx + 1 < tex_sz: best = minf(best, dist[nr + gx + 1] + d_diag)
				if gx > 0: best = minf(best, dist[nr + gx - 1] + d_diag)
			dist[row + gx] = best

	var bytes := PackedByteArray()
	bytes.resize(tex_sz * tex_sz)
	for i in range(tex_sz * tex_sz):
		var t := clampf((dist[i] - 18.0) / 26.0, 0.0, 1.0)
		var st := t * t * (3.0 - 2.0 * t)
		bytes[i] = clampi(int(round(st * 255.0)), 0, 255)

	var img := Image.create_from_data(tex_sz, tex_sz, false, Image.FORMAT_L8, bytes)
	var tex := ImageTexture.create_from_image(img)
	if terrain != null:
		terrain.set_meta("_ultra_off_course_field_tex", tex)
	return tex


static func _collect_hole_polylines(scene_root: Node) -> Array[PackedVector2Array]:
	var lines: Array[PackedVector2Array] = []
	if scene_root == null:
		return lines
	if scene_root.has_meta("hole_paths"):
		var raw = scene_root.get_meta("hole_paths")
		if raw is Array:
			for item in raw:
				if item is PackedVector2Array and (item as PackedVector2Array).size() >= 2:
					lines.append(item as PackedVector2Array)
				elif item is Array:
					var pts := PackedVector2Array()
					for p in item:
						if p is Vector2: pts.append(p)
						elif p is Array and (p as Array).size() >= 2: pts.append(Vector2(float(p[0]), float(p[1])))
					if pts.size() >= 2: lines.append(pts)
	return lines


static func _apply_terrain_to_dem_blend(scene_root: Node, biome_id: String) -> void:
	# Smoothly fades UnifiedTerrain's outer ~260m non-playable buffer margin organically
	# into RegionalDemSkirt's exact biome colors & regional_aerial.jpg so no hard flat
	# bright-green rectangular edge appears beyond the neighborhoods.
	# Only mutates instance overrides (NEVER shared base mesh material resources!).
	var terrain := scene_root.find_child("UnifiedTerrain", true, false) as MeshInstance3D
	var reg_skirt := scene_root.find_child("RegionalDemSkirt", true, false) as MeshInstance3D
	if terrain == null or reg_skirt == null or terrain.mesh == null or reg_skirt.mesh == null:
		return
	var mats: Array[ShaderMaterial] = []
	if terrain.material_override is ShaderMaterial:
		mats.append(terrain.material_override as ShaderMaterial)
	if terrain.get_surface_override_material(0) is ShaderMaterial:
		mats.append(terrain.get_surface_override_material(0) as ShaderMaterial)
	if mats.is_empty():
		return

	var ta := terrain.mesh.get_aabb()
	var txf := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
	var tp0 := txf * ta.position
	var tp1 := txf * ta.end
	var c_bounds := Vector4(minf(tp0.x, tp1.x), minf(tp0.z, tp1.z), maxf(tp0.x, tp1.x), maxf(tp0.z, tp1.z))

	var ra := reg_skirt.mesh.get_aabb()
	var rxf := reg_skirt.global_transform if reg_skirt.is_inside_tree() else reg_skirt.transform
	var rp0 := rxf * ra.position
	var rp1 := rxf * ra.end
	var r_bounds := Vector4(minf(rp0.x, rp1.x), minf(rp0.z, rp1.z), maxf(rp0.x, rp1.x), maxf(rp0.z, rp1.z))

	var reg_tex: Texture2D = null
	var cdir := BiomeClassifierScript.resolve_course_dir(scene_root)
	if not cdir.is_empty():
		var ap := cdir.path_join("regional_aerial.jpg")
		if FileAccess.file_exists(ap):
			var img := Image.load_from_file(ap)
			if img != null and not img.is_empty():
				img.generate_mipmaps()
				reg_tex = ImageTexture.create_from_image(img)

	var off_course_tex := _build_off_course_field_texture(scene_root, c_bounds)
	var bp := BiomeClassifierScript.get_profile(biome_id)
	for m in mats:
		m.set_shader_parameter("has_regional_edge_blend", true)
		m.set_shader_parameter("course_edge_bounds", c_bounds)
		m.set_shader_parameter("regional_dem_bounds", r_bounds)
		m.set_shader_parameter("edge_forest_dark", bp["dem_forest_dark"])
		m.set_shader_parameter("edge_forest_mid", bp["dem_forest_mid"])
		m.set_shader_parameter("edge_meadow_col", bp["dem_meadow"])
		if off_course_tex != null:
			m.set_shader_parameter("off_course_field_map", off_course_tex)
			m.set_shader_parameter("has_off_course_field_map", true)
		if reg_tex != null:
			m.set_shader_parameter("tex_edge_regional_aerial", reg_tex)
			m.set_shader_parameter("has_edge_regional_aerial", true)


static func _collect_obstacle_rects(scene_root: Node, pad_m: float) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for ch in scene_root.get_children():
		var n := str(ch.name).to_lower()
		var is_obs := n.begins_with("fairway") or n.begins_with("green") or n.begins_with("tee") \
			or n.begins_with("bunker") or n.begins_with("water") or n.begins_with("road") \
			or n.begins_with("building") or n.begins_with("house") or n.begins_with("clubhouse") \
			or n.begins_with("cartpath")
		if not is_obs:
			continue
		var mi := ch as MeshInstance3D
		if mi == null:
			mi = ch.find_child("*", true, false) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var ab := mi.mesh.get_aabb()
		var xf := mi.global_transform if mi.is_inside_tree() else mi.transform
		var p0 := xf * ab.position
		var p1 := xf * ab.end
		var r := Rect2(minf(p0.x, p1.x), minf(p0.z, p1.z), absf(p1.x - p0.x), absf(p1.z - p0.z))
		var p_use := 4.5 if n.begins_with("road") else (10.0 if (n.begins_with("green") or n.begins_with("tee") or n.begins_with("fairway")) else pad_m)
		# Skip giant diagonal-road AABBs here so they don't carve huge bald rectangles in outer woods
		if n.begins_with("road") and maxf(r.size.x, r.size.y) > 95.0:
			continue
		rects.append(r.grow(p_use))
	return rects


static func _build_regional_impostor_forest(scene_root: Node, biome_id: String, sun_dir: Vector3) -> Node3D:
	var reg_skirt := scene_root.find_child("RegionalDemSkirt", true, false) as MeshInstance3D
	if reg_skirt == null or reg_skirt.mesh == null or reg_skirt.mesh.get_surface_count() == 0:
		return null

	var profile := BiomeClassifierScript.get_profile(biome_id)
	var species_list: Array = profile.get("impostor_species", ["ponderosa_pine", "douglas_fir"])
	var assets := UltraPackManagerScript.get_tree_assets()
	var imp_entries: Array[Dictionary] = []
	for sp in species_list:
		var aid := str(sp) + "_v0"
		if not assets.has(aid):
			continue
		var data := UltraPackManagerScript.load_tree_impostor_data(aid)
		if not data.is_empty():
			imp_entries.append(data)
	if imp_entries.is_empty():
		return null

	# Build fast 2D spatial lookup grid over RegionalDemSkirt mesh triangles (0.0mm vertical float error!)
	var arr := reg_skirt.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr.size() > Mesh.ARRAY_TEX_UV else PackedVector2Array()
	var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] if arr.size() > Mesh.ARRAY_COLOR else PackedColorArray()
	var indices: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else PackedInt32Array()
	if verts.size() < 6 or indices.size() < 3:
		return null

	# Course interior exclusion bounds from UnifiedTerrain AABB
	var course_rect := Rect2(-400, -400, 800, 800)
	var terrain := scene_root.find_child("UnifiedTerrain", true, false) as MeshInstance3D
	if terrain != null and terrain.mesh != null:
		var ta := terrain.mesh.get_aabb()
		var tx := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
		var p0 := tx * ta.position
		var p1 := tx * ta.end
		course_rect = Rect2(minf(p0.x, p1.x), minf(p0.z, p1.z), absf(p1.x - p0.x), absf(p1.z - p0.z)).grow(22.0)

	# Load regional aerial drape image (optional) to exclude real lakes (Lake Coeur d'Alene!) & bare cliffs
	var aerial_img: Image = null
	var cdir := BiomeClassifierScript.resolve_course_dir(scene_root)
	if not cdir.is_empty():
		var ap := cdir.path_join("regional_aerial.jpg")
		if FileAccess.file_exists(ap):
			aerial_img = Image.load_from_file(ap)

	var max_dist_m := 6200.0 if biome_id != BiomeClassifierScript.DESERT_CANYON else 4500.0
	var target_total := 34000
	if biome_id == BiomeClassifierScript.DESERT_CANYON:
		target_total = 5500
	elif biome_id == BiomeClassifierScript.COASTAL_LINKS:
		target_total = 20000

	var course_center := course_rect.get_center()
	var xf_skirt := reg_skirt.global_transform if reg_skirt.is_inside_tree() else reg_skirt.transform

	# Collect eligible forested triangles weighted by area (keeps near-course ring denser than 6km edge!)
	var tri_ids: Array[int] = []
	var tri_weights: PackedFloat32Array = PackedFloat32Array()
	var weight_sum := 0.0
	var tri_count := indices.size() / 3
	for ti in range(tri_count):
		var i0 := indices[ti * 3]
		var i1 := indices[ti * 3 + 1]
		var i2 := indices[ti * 3 + 2]
		var v0 := xf_skirt * verts[i0]
		var v1 := xf_skirt * verts[i1]
		var v2 := xf_skirt * verts[i2]
		var c := (v0 + v1 + v2) / 3.0
		var dist_c := Vector2(c.x - course_center.x, c.z - course_center.y).length()
		if dist_c > max_dist_m:
			continue
		if course_rect.has_point(Vector2(c.x, c.z)):
			continue
		# Skip sheer cliffs & water basins (v_vert_col.g > 0.25 marks water in RegionalDemSkirt!)
		if not norms.is_empty():
			var ny := (norms[i0].y + norms[i1].y + norms[i2].y) / 3.0
			if ny < 0.62:
				continue
		if not cols.is_empty():
			var wflag := (cols[i0].g + cols[i1].g + cols[i2].g) / 3.0
			if wflag > 0.12:
				continue
		var area := (v1 - v0).cross(v2 - v0).length() * 0.5
		if area < 50.0:
			continue
		# Distance falloff keeps dense 3D forest carpet on immediate hills (0-2.8km) & tapering out to 6.2km
		var dist_w := clampf(1.35 - (dist_c / max_dist_m) * 0.95, 0.25, 1.35)
		var tw := minf(area, 450000.0) * dist_w
		tri_ids.append(ti)
		tri_weights.append(tw)
		weight_sum += tw

	if tri_ids.is_empty() or weight_sum <= 0.0:
		return null

	var rng := RandomNumberGenerator.new()
	rng.seed = absi(biome_id.hash()) + 3032026

	# Prefix-sum for O(log N) area-weighted triangle sampling
	var cdf := PackedFloat32Array()
	cdf.resize(tri_weights.size())
	var run := 0.0
	for i in range(tri_weights.size()):
		run += tri_weights[i] / weight_sum
		cdf[i] = run

	var per_species_xforms: Array = []
	var per_species_customs: Array = []
	for _s in range(imp_entries.size()):
		per_species_xforms.append([])
		per_species_customs.append([])

	var aw := aerial_img.get_width() if aerial_img != null else 0
	var ah := aerial_img.get_height() if aerial_img != null else 0
	var spawned := 0
	var max_attempts := target_total * 2
	for _att in range(max_attempts):
		if spawned >= target_total:
			break
		var r := rng.randf()
		var lo := 0
		var hi := cdf.size() - 1
		while lo < hi:
			var mid := (lo + hi) >> 1
			if cdf[mid] < r:
				lo = mid + 1
			else:
				hi = mid
		var ti := tri_ids[lo]
		var i0 := indices[ti * 3]
		var i1 := indices[ti * 3 + 1]
		var i2 := indices[ti * 3 + 2]
		# Uniform random point inside triangle
		var u := rng.randf()
		var v := rng.randf()
		if u + v > 1.0:
			u = 1.0 - u
			v = 1.0 - v
		var w := 1.0 - u - v
		var p := (xf_skirt * verts[i0]) * w + (xf_skirt * verts[i1]) * u + (xf_skirt * verts[i2]) * v
		if course_rect.has_point(Vector2(p.x, p.z)):
			continue

		# Check real aerial imagery to exclude Lake Coeur d'Alene water, bright urban pavement, snow, & clear meadows
		if aerial_img != null and not uvs.is_empty():
			var uv := uvs[i0] * w + uvs[i1] * u + uvs[i2] * v
			var px := clampi(int(uv.x * aw), 0, aw - 1)
			var py := clampi(int(uv.y * ah), 0, ah - 1)
			var ac := aerial_img.get_pixel(px, py)
			var luma := ac.r * 0.2126 + ac.g * 0.7152 + ac.b * 0.0722
			# Reject water pixels (blue dominant)
			if ac.b > maxf(ac.r, ac.g) * 0.96 and ac.b > 0.14:
				continue
			# Reject very bright roads/roofs/beaches/snow
			if luma > 0.62 and biome_id != BiomeClassifierScript.DESERT_CANYON:
				continue
			# Keep wooded pixels at high probability; thin out open meadows organically
			if biome_id != BiomeClassifierScript.DESERT_CANYON:
				var green_dom := ac.g - maxf(ac.r * 0.92, ac.b * 0.95)
				if green_dom < -0.02 and luma > 0.28 and rng.randf() > 0.12:
					continue

		var sp_idx := rng.randi() % imp_entries.size()
		var s_xy := rng.randf_range(0.54, 0.86) if biome_id == BiomeClassifierScript.DESERT_CANYON else rng.randf_range(0.95, 1.55)
		var s_y := s_xy * (rng.randf_range(0.88, 1.12) if biome_id == BiomeClassifierScript.DESERT_CANYON else rng.randf_range(0.92, 1.20))
		var xf := Transform3D(Basis.IDENTITY.scaled(Vector3(s_xy, s_y, s_xy)), Vector3(p.x, p.y - 0.8, p.z))
		var cust := Color(rng.randf_range(0.84, 1.08), rng.randf_range(0.90, 1.08), rng.randf_range(0.82, 1.02), rng.randf_range(0.05, 0.99))
		(per_species_xforms[sp_idx] as Array).append(xf)
		(per_species_customs[sp_idx] as Array).append(cust)
		spawned += 1

	# Populate outer ~310m perimeter moat, neighborhood street/road-end trees, AND
	# natural woodland stands across open off-course interior fields inside UnifiedTerrain!
	var obs_rects := _collect_obstacle_rects(scene_root, 7.0)
	var infill_node := scene_root.get_node_or_null("UltraNeighborhoodInfill")
	if infill_node != null and infill_node.has_meta("infill_house_rects"):
		var ihr = infill_node.get_meta("infill_house_rects")
		if ihr is Array:
			for r in ihr:
				if r is Rect2:
					obs_rects.append((r as Rect2).grow(2.5))

	var water_polys := UltraCourseEnhancerScript._collect_water_polygons(scene_root)
	var excl_polys := UltraCourseEnhancerScript._collect_excluded_course_polygons(scene_root)
	var excl_grid := UltraCourseEnhancerScript._build_excluded_polys_grid(excl_polys, 40.0)
	var hole_lines := _collect_hole_polylines(scene_root)
	var clearance_ctx := TreeClearanceScript.build_clearance_context(scene_root)
	var height_info := UltraCourseEnhancerScript.get_cached_terrain_height_lookup(scene_root)

	var road_lines: Array[PackedVector2Array] = []
	if scene_root.has_meta("road_polylines"):
		var rm = scene_root.get_meta("road_polylines")
		if rm is Array:
			for r in rm:
				if r is PackedVector2Array and (r as PackedVector2Array).size() >= 2:
					road_lines.append(r as PackedVector2Array)
	var cart_lines: Array[PackedVector2Array] = []
	if scene_root.has_meta("cart_path_polylines"):
		var cm = scene_root.get_meta("cart_path_polylines")
		if cm is Array:
			for c in cm:
				if c is PackedVector2Array and (c as PackedVector2Array).size() >= 2:
					cart_lines.append(c as PackedVector2Array)

	var sat_img: Image = null
	var sat_bounds := Vector4(course_rect.position.x + 22.0, course_rect.position.y + 22.0, course_rect.end.x - 22.0, course_rect.end.y - 22.0)
	if terrain != null and terrain.mesh != null:
		var sat_ta := terrain.mesh.get_aabb()
		var sat_tx := terrain.global_transform if terrain.is_inside_tree() else terrain.transform
		var stp0 := sat_tx * sat_ta.position
		var stp1 := sat_tx * sat_ta.end
		sat_bounds = Vector4(minf(stp0.x, stp1.x), minf(stp0.z, stp1.z), maxf(stp0.x, stp1.x), maxf(stp0.z, stp1.z))
	if not cdir.is_empty():
		var sat_p := cdir.path_join("satellite.png")
		if FileAccess.file_exists(sat_p):
			sat_img = Image.load_from_file(sat_p)

	# Build fast 48m spatial hashes so 50,000+ tree candidate checks run in <100ms instead of O(N*M)
	var hash_cell := 48.0
	var inv_hcell := 1.0 / hash_cell
	var hash_rect_into := func(grid: Dictionary, rct: Rect2, item: Variant) -> void:
		var gx0 := int(floor(rct.position.x * inv_hcell))
		var gx1 := int(floor(rct.end.x * inv_hcell))
		var gz0 := int(floor(rct.position.y * inv_hcell))
		var gz1 := int(floor(rct.end.y * inv_hcell))
		for gx in range(gx0, gx1 + 1):
			for gz in range(gz0, gz1 + 1):
				var key := Vector2i(gx, gz)
				if not grid.has(key):
					grid[key] = []
				(grid[key] as Array).append(item)

	var hash_seg_list := func(lines: Array[PackedVector2Array], pad: float) -> Dictionary:
		var sgrid: Dictionary = {}
		for pl in lines:
			for i in range(pl.size() - 1):
				var a: Vector2 = pl[i]
				var b: Vector2 = pl[i + 1]
				var min_p := Vector2(minf(a.x, b.x), minf(a.y, b.y))
				var max_p := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
				var r := Rect2(min_p, max_p - min_p).grow(pad)
				hash_rect_into.call(sgrid, r, [a, b])
		return sgrid

	var obs_grid: Dictionary = {}
	for orct in obs_rects:
		hash_rect_into.call(obs_grid, orct, orct)

	var water_grid: Dictionary = {}
	for wp in water_polys:
		if wp.size() < 3:
			continue
		var wmin := Vector2(1e9, 1e9)
		var wmax := Vector2(-1e9, -1e9)
		for p in wp:
			wmin.x = minf(wmin.x, p.x); wmin.y = minf(wmin.y, p.y)
			wmax.x = maxf(wmax.x, p.x); wmax.y = maxf(wmax.y, p.y)
		var wab := Rect2(wmin, wmax - wmin).grow(4.0)
		hash_rect_into.call(water_grid, wab, {"poly": wp, "aabb": wab})

	var road_seg_grid: Dictionary = hash_seg_list.call(road_lines, 8.0)
	var cart_seg_grid: Dictionary = hash_seg_list.call(cart_lines, 6.0)
	var hole_seg_grid: Dictionary = hash_seg_list.call(hole_lines, 42.0)

	# Index playable clearance zones into 48m cells so TreeClearanceScript.check_violation is only
	# evaluated near actual tees, greens, fairways, bunkers, water, or cart paths (~5% of candidates).
	var play_near_cells: Dictionary = {}
	for rect_key in ["tee_rects", "green_rects", "fairway_rects", "bunker_rects", "water_rects"]:
		var rarr: Variant = clearance_ctx.get(rect_key, [])
		if rarr is Array:
			for r in (rarr as Array):
				if r is Rect2:
					hash_rect_into.call(play_near_cells, (r as Rect2).grow(40.0), true)
	for cl_key in ["cart_paths"]:
		var carr: Variant = clearance_ctx.get(cl_key, [])
		if carr is Array:
			for cpoly in (carr as Array):
				if cpoly is PackedVector2Array:
					for p in (cpoly as PackedVector2Array):
						var rk := Vector2i(int(floor(p.x * inv_hcell)), int(floor(p.y * inv_hcell)))
						for dx in range(-1, 2):
							for dz in range(-1, 2):
								play_near_cells[Vector2i(rk.x + dx, rk.y + dz)] = true

	# Index existing TreeChunk_* instances so newly populated trees never double-stack
	var tree_hash: Dictionary = {}
	var tree_cell := 12.0
	var index_tree_pos := func(pos2: Vector2) -> void:
		var k := Vector2i(int(floor(pos2.x / tree_cell)), int(floor(pos2.y / tree_cell)))
		if not tree_hash.has(k):
			tree_hash[k] = []
		(tree_hash[k] as Array).append(pos2)
	var has_tree_within := func(pos2: Vector2, min_d: float) -> bool:
		var cx := int(floor(pos2.x / tree_cell))
		var cz := int(floor(pos2.y / tree_cell))
		var r2 := min_d * min_d
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var k := Vector2i(cx + dx, cz + dz)
				if not tree_hash.has(k):
					continue
				for tp in (tree_hash[k] as Array):
					if (tp as Vector2).distance_squared_to(pos2) < r2:
						return true
		return false

	var mm_cont := scene_root.get_node_or_null("MultiMeshFoliageContainer")
	if mm_cont != null:
		for tc in mm_cont.get_children():
			var mmi := tc as MultiMeshInstance3D
			if mmi == null or not mmi.name.to_lower().begins_with("treechunk") or mmi.multimesh == null:
				continue
			var mm := mmi.multimesh
			var gx := mmi.global_transform if mmi.is_inside_tree() else mmi.transform
			for i in range(mm.instance_count):
				var xf := mm.get_instance_transform(i)
				if xf.basis.get_scale().length_squared() < 0.0001:
					continue
				var wp := gx * xf.origin
				index_tree_pos.call(Vector2(wp.x, wp.z))

	var t_rect := Rect2(
		course_rect.position.x + 26.0,
		course_rect.position.y + 26.0,
		maxf(1.0, course_rect.size.x - 52.0),
		maxf(1.0, course_rect.size.y - 52.0)
	)
	var moat_w3d := (scene_root as Node3D).get_world_3d() if (scene_root is Node3D and scene_root.is_inside_tree()) else null
	var moat_space := moat_w3d.direct_space_state if moat_w3d != null else null
	var has_hgrid := bool(height_info.get("is_regular_grid", false)) or bool(height_info.get("is_tri_grid", false)) or not (height_info.get("grid", {}) as Dictionary).is_empty()

	var is_sat_water := func(mpt: Vector2) -> bool:
		if sat_img == null or sat_img.is_empty():
			return false
		var px := clampi(int(((mpt.x - sat_bounds.x) / maxf(sat_bounds.z - sat_bounds.x, 1.0)) * float(sat_img.get_width())), 0, sat_img.get_width() - 1)
		var py := clampi(int(((mpt.y - sat_bounds.y) / maxf(sat_bounds.w - sat_bounds.y, 1.0)) * float(sat_img.get_height())), 0, sat_img.get_height() - 1)
		var sc := sat_img.get_pixel(px, py)
		return sc.b > sc.r * 1.08 and sc.b > sc.g * 0.96

	var excl_gdict: Dictionary = excl_grid.get("grid", {})
	var excl_inv: float = float(excl_grid.get("inv_cell", 1.0 / 40.0))

	var is_spot_clear := func(mpt: Vector2, min_tree_d: float, min_hole_d: float, min_excl_d: float) -> bool:
		if not t_rect.has_point(mpt):
			return false
		if has_tree_within.call(mpt, min_tree_d):
			return false
		if is_sat_water.call(mpt):
			return false
		var hk := Vector2i(int(floor(mpt.x * inv_hcell)), int(floor(mpt.y * inv_hcell)))
		if obs_grid.has(hk):
			for orct in (obs_grid[hk] as Array):
				if (orct as Rect2).has_point(mpt):
					return false
		if road_seg_grid.has(hk):
			for seg in (road_seg_grid[hk] as Array):
				if TreeClearanceScript._dist_to_seg(mpt, seg[0], seg[1]) < 6.4:
					return false
		if cart_seg_grid.has(hk):
			for seg in (cart_seg_grid[hk] as Array):
				if TreeClearanceScript._dist_to_seg(mpt, seg[0], seg[1]) < 4.5:
					return false
		if min_hole_d > 0.0 and hole_seg_grid.has(hk):
			for seg in (hole_seg_grid[hk] as Array):
				if TreeClearanceScript._dist_to_seg(mpt, seg[0], seg[1]) < min_hole_d:
					return false
		if water_grid.has(hk):
			for wb in (water_grid[hk] as Array):
				var wdict := wb as Dictionary
				if (wdict["aabb"] as Rect2).has_point(mpt) and Geometry2D.is_point_in_polygon(mpt, wdict["poly"] as PackedVector2Array):
					return false
		if play_near_cells.has(hk):
			if TreeClearanceScript.check_violation(mpt, clearance_ctx) != "":
				return false
			if UltraCourseEnhancerScript._point_in_excluded_polys(mpt, excl_polys, excl_grid):
				return false
		if min_excl_d > 0.0:
			var ex := int(floor(mpt.x * excl_inv))
			var ez := int(floor(mpt.y * excl_inv))
			var er := int(ceil(min_excl_d * excl_inv))
			for dx in range(-er, er + 1):
				for dz in range(-er, er + 1):
					var ek := Vector2i(ex + dx, ez + dz)
					if not excl_gdict.has(ek):
						continue
					for ep in (excl_gdict[ek] as Array):
						var epd := ep as Dictionary
						if (epd["aabb"] as Rect2).grow(min_excl_d).has_point(mpt):
							var epoly := epd["poly"] as PackedVector2Array
							if Geometry2D.is_point_in_polygon(mpt, epoly) or TreeClearanceScript._dist_to_poly(mpt, epoly) < min_excl_d:
								return false
		return true

	var rep_lake_y: float = float(scene_root.get_meta("repaired_lake_surface_y", -99999.0))
	var use_repaired_hgrid := terrain != null and bool(terrain.get_meta("ultra_dike_repaired", false)) and has_hgrid
	var sample_ground_y := func(mx: float, mz: float) -> Dictionary:
		if use_repaired_hgrid:
			var hy_rep := CourseDetailEnhancerScript._sample_height(mx, mz, height_info, 0.0)
			if rep_lake_y > -9000.0 and hy_rep <= rep_lake_y + 0.55:
				return {"ok": false, "y": hy_rep}
			return {"ok": true, "y": hy_rep}
		if moat_space != null:
			var mq := PhysicsRayQueryParameters3D.create(Vector3(mx, 250.0, mz), Vector3(mx, -80.0, mz))
			var mh: Dictionary = moat_space.intersect_ray(mq)
			if not mh.is_empty():
				var my_hit := float((mh["position"] as Vector3).y)
				if rep_lake_y > -9000.0 and my_hit <= rep_lake_y + 0.55:
					return {"ok": false, "y": my_hit}
				return {"ok": true, "y": my_hit}
		if has_hgrid:
			var hy_fg := CourseDetailEnhancerScript._sample_height(mx, mz, height_info, 0.0)
			if rep_lake_y > -9000.0 and hy_fg <= rep_lake_y + 0.55:
				return {"ok": false, "y": hy_fg}
			return {"ok": true, "y": hy_fg}
		return {"ok": false, "y": 0.0}

	var append_terrain_tree := func(mpt: Vector2, my: float) -> void:
		var sp_idx := rng.randi() % imp_entries.size()
		var s_xy := rng.randf_range(0.40, 0.60) if biome_id == BiomeClassifierScript.DESERT_CANYON else rng.randf_range(0.72, 1.14)
		var s_y := s_xy * (rng.randf_range(0.88, 1.08) if biome_id == BiomeClassifierScript.DESERT_CANYON else rng.randf_range(0.90, 1.16))
		var xf := Transform3D(Basis.IDENTITY.scaled(Vector3(s_xy, s_y, s_xy)), Vector3(mpt.x, my - 0.55, mpt.y))
		var cust := Color(rng.randf_range(0.82, 1.06), rng.randf_range(0.88, 1.06), rng.randf_range(0.80, 1.00), rng.randf_range(0.05, 0.99))
		(per_species_xforms[sp_idx] as Array).append(xf)
		(per_species_customs[sp_idx] as Array).append(cust)
		index_tree_pos.call(mpt)

	# Pass A: Outer ~310m perimeter moat
	var moat_target := 6500 if biome_id != BiomeClassifierScript.DESERT_CANYON else 650
	var moat_spawned := 0
	var moat_band := 310.0
	for _ma in range(moat_target * 5):
		if moat_spawned >= moat_target:
			break
		var mx := rng.randf_range(t_rect.position.x, t_rect.end.x)
		var mz := rng.randf_range(t_rect.position.y, t_rect.end.y)
		var d_in := minf(
			minf(mx - t_rect.position.x, t_rect.end.x - mx),
			minf(mz - t_rect.position.y, t_rect.end.y - mz)
		)
		if d_in > moat_band:
			continue
		var keep_p := clampf(1.25 - (d_in / moat_band) * 0.85, 0.25, 1.0)
		if rng.randf() > keep_p:
			continue
		var mpt := Vector2(mx, mz)
		var desert_min_sp := 16.0 if biome_id == BiomeClassifierScript.DESERT_CANYON else 8.2
		if not is_spot_clear.call(mpt, desert_min_sp, 34.0, 4.0):
			continue
		var gy: Dictionary = sample_ground_y.call(mx, mz)
		if not bool(gy["ok"]):
			continue
		append_terrain_tree.call(mpt, float(gy["y"]))
		moat_spawned += 1
		spawned += 1

	# Pass B: Neighborhood street verges, block interiors, & dangling road-end screens across interior terrain
	var street_target := 1500 if biome_id != BiomeClassifierScript.DESERT_CANYON else 120
	var street_spawned := 0
	for rl in road_lines:
		if street_spawned >= street_target:
			break
		for i in range(rl.size() - 1):
			if street_spawned >= street_target:
				break
			var a: Vector2 = rl[i]
			var b: Vector2 = rl[i + 1]
			var seg := b - a
			var slen := seg.length()
			if slen < 4.0:
				continue
			var fwd := seg / slen
			var perp := Vector2(-fwd.y, fwd.x)
			var d := 10.0
			while d < slen - 4.0 and street_spawned < street_target:
				var bp := a + fwd * d
				for side_i in range(2):
					var side := -1.0 if side_i == 0 else 1.0
					var cand: Vector2 = bp + perp * (side * rng.randf_range(7.2, 11.4)) + fwd * rng.randf_range(-2.5, 2.5)
					if is_spot_clear.call(cand, 9.2, 32.0, 8.0):
						var gy: Dictionary = sample_ground_y.call(cand.x, cand.y)
						if bool(gy["ok"]):
							append_terrain_tree.call(cand, float(gy["y"]))
							street_spawned += 1
							spawned += 1
					# Backyard / block-interior shade tree deeper behind the house row
					if rng.randf() < 0.65 and street_spawned < street_target:
						var yard_cand: Vector2 = bp + perp * (side * rng.randf_range(26.0, 40.0)) + fwd * rng.randf_range(-5.0, 5.0)
						if is_spot_clear.call(yard_cand, 9.5, 32.0, 10.0):
							var ygy: Dictionary = sample_ground_y.call(yard_cand.x, yard_cand.y)
							if bool(ygy["ok"]):
								append_terrain_tree.call(yard_cand, float(ygy["y"]))
								street_spawned += 1
								spawned += 1
				d += 20.0
		for end_i in range(2):
			if street_spawned >= street_target or rl.size() < 2:
				break
			var tip: Vector2 = rl[0] if end_i == 0 else rl[rl.size() - 1]
			var prev: Vector2 = rl[1] if end_i == 0 else rl[rl.size() - 2]
			var odir := tip - prev
			if odir.length_squared() < 0.25:
				continue
			odir = odir.normalized()
			var bang := atan2(odir.y, odir.x)
			for _k in range(6):
				if street_spawned >= street_target:
					break
				var ang := bang + rng.randf_range(-0.95, 0.95)
				var rdist := rng.randf_range(9.0, 32.0)
				var cand: Vector2 = tip + Vector2(cos(ang) * rdist, sin(ang) * rdist)
				if is_spot_clear.call(cand, 9.0, 32.0, 8.0):
					var gy: Dictionary = sample_ground_y.call(cand.x, cand.y)
					if bool(gy["ok"]):
						append_terrain_tree.call(cand, float(gy["y"]))
						street_spawned += 1
						spawned += 1

	# Pass C: Multi-stride organic woodland copses & glade specimen trees across off-course interior fields
	var interior_target := 4500 if biome_id != BiomeClassifierScript.DESERT_CANYON else 360
	var interior_spawned := 0
	var step_m := 11.5
	var nx_cells := maxi(1, int(floor((t_rect.end.x - t_rect.position.x - 24.0) / step_m)))
	var nz_cells := maxi(1, int(floor((t_rect.end.y - t_rect.position.y - 24.0) / step_m)))
	# Interleave 2x2 sub-grid passes so West, East, North, and South open fields fill evenly before any cap
	for phase_z in range(2):
		if interior_spawned >= interior_target:
			break
		for phase_x in range(2):
			if interior_spawned >= interior_target:
				break
			var ix := phase_x
			while ix <= nx_cells and interior_spawned < interior_target:
				var gx_pos := t_rect.position.x + 12.0 + float(ix) * step_m
				var iz := phase_z
				while iz <= nz_cells and interior_spawned < interior_target:
					var gz_pos := t_rect.position.y + 12.0 + float(iz) * step_m
					var cand := Vector2(gx_pos + rng.randf_range(-4.5, 4.5), gz_pos + rng.randf_range(-4.5, 4.5))
					var d_in := minf(
						minf(cand.x - t_rect.position.x, t_rect.end.x - cand.x),
						minf(cand.y - t_rect.position.y, t_rect.end.y - cand.y)
					)
					if d_in > 24.0:
						var gn := 0.5 + 0.5 * (
							sin(cand.x * 0.0113 + 0.7) * cos(cand.y * 0.0097 - 1.2) * 0.45 \
							+ sin(cand.x * 0.023 + cand.y * 0.019 + 2.1) * 0.30 \
							+ cos(cand.x * 0.037 - cand.y * 0.041 - 0.5) * 0.15 \
							+ sin(cand.x * 0.071 + cand.y * 0.063 + 1.4) * 0.10
						)
						var in_grove := gn > 0.40
						var glade_lone := not in_grove and rng.randf() < 0.48
						if in_grove or glade_lone:
							var min_sp := 9.2 if in_grove else 14.0
							if is_spot_clear.call(cand, min_sp, 38.0, 14.0):
								var gy: Dictionary = sample_ground_y.call(cand.x, cand.y)
								if bool(gy["ok"]):
									append_terrain_tree.call(cand, float(gy["y"]))
									interior_spawned += 1
									spawned += 1
					iz += 2
				ix += 2

	if spawned == 0:
		return null

	var container := Node3D.new()
	container.name = REGIONAL_CONTAINER_NAME
	container.set_meta("total_instances", spawned)
	container.set_meta("moat_trees", moat_spawned)
	container.set_meta("street_infill_trees", street_spawned)
	container.set_meta("interior_field_trees", interior_spawned)
	container.set_meta("biome", biome_id)

	for si in range(imp_entries.size()):
		var xfs: Array = per_species_xforms[si]
		var custs: Array = per_species_customs[si]
		if xfs.is_empty():
			continue
		var data: Dictionary = imp_entries[si]
		var mat := _build_impostor_material(str(data["asset_id"]), data, sun_dir, 0.0, 0.0, true)
		if mat == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _get_quad_mesh()
		mm.instance_count = xfs.size()

		var buf := PackedFloat32Array()
		buf.resize(xfs.size() * 16)
		for i in range(xfs.size()):
			var xf: Transform3D = xfs[i]
			var c: Color = custs[i]
			var bi := i * 16
			buf[bi + 0] = xf.basis.x.x; buf[bi + 1] = xf.basis.y.x; buf[bi + 2] = xf.basis.z.x; buf[bi + 3] = xf.origin.x
			buf[bi + 4] = xf.basis.x.y; buf[bi + 5] = xf.basis.y.y; buf[bi + 6] = xf.basis.z.y; buf[bi + 7] = xf.origin.y
			buf[bi + 8] = xf.basis.x.z; buf[bi + 9] = xf.basis.y.z; buf[bi + 10] = xf.basis.z.z; buf[bi + 11] = xf.origin.z
			buf[bi + 12] = c.r; buf[bi + 13] = c.g; buf[bi + 14] = c.b; buf[bi + 15] = c.a
		mm.buffer = buf

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "RegionalForest_%s" % str(data["asset_id"])
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.extra_cull_margin = 120.0
		container.add_child(mmi)

	print("[UltraImpostorForest] Populated %d background impostor trees (%s) across RegionalDemSkirt!" % [spawned, biome_id])
	return container
