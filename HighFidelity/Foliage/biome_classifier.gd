extends RefCounted
class_name BiomeClassifierGD

## Phase 3 Change 3.1: GDScript mirror of Courses/Terrain/BiomeClassifier.cs.
## Used at runtime on both newly built and already-saved courses (reading Latitude,
## Longitude, Elevation, and optional Biome from course.json) so biome-matched trees,
## understory, and regional DEM palettes apply instantaneously on frame 1.

const TEMPERATE_PARKLAND := "temperate_parkland"
const PNW_ALPINE := "pnw_alpine"
const COASTAL_LINKS := "coastal_links"
const SOUTHEAST_SUBTROPICAL := "southeast_subtropical"
const DESERT_CANYON := "desert_canyon"
const BOREAL_NORDIC := "boreal_nordic"

const ALL_BIOMES: Array[String] = [
	TEMPERATE_PARKLAND,
	PNW_ALPINE,
	COASTAL_LINKS,
	SOUTHEAST_SUBTROPICAL,
	DESERT_CANYON,
	BOREAL_NORDIC,
]

const PROFILES := {
	TEMPERATE_PARKLAND: {
		"id": TEMPERATE_PARKLAND,
		"display_name": "Temperate Parkland",
		"koppen": "Cfa/Dfa/Dfb",
		"dem_forest_dark": Color(0.085, 0.145, 0.082),
		"dem_forest_mid": Color(0.145, 0.215, 0.105),
		"dem_meadow": Color(0.175, 0.255, 0.115),
		"dem_rock_dark": Color(0.20, 0.21, 0.22),
		"dem_rock_light": Color(0.35, 0.36, 0.37),
		"allow_willows": true,
		"tree_weights": [
			["white_oak", 0.28],
			["red_oak", 0.20],
			["sugar_maple", 0.18],
			["american_beech", 0.14],
			["white_pine", 0.14],
			["loblolly_pine", 0.06],
		],
		"impostor_species": ["white_oak", "sugar_maple", "white_pine"],
		"understory": ["shrub_01", "shrub_02", "shrub_03", "fern_02"],
	},
	PNW_ALPINE: {
		"id": PNW_ALPINE,
		"display_name": "Pacific Northwest / Alpine",
		"koppen": "Csb/Dsb/Dfc",
		"dem_forest_dark": Color(0.062, 0.112, 0.070),
		"dem_forest_mid": Color(0.108, 0.168, 0.088),
		"dem_meadow": Color(0.155, 0.220, 0.108),
		"dem_rock_dark": Color(0.17, 0.18, 0.20),
		"dem_rock_light": Color(0.34, 0.35, 0.38),
		"allow_willows": false,
		"tree_weights": [
			["ponderosa_pine", 0.34],
			["douglas_fir", 0.30],
			["blue_spruce", 0.16],
			["quaking_aspen", 0.12],
			["paper_birch", 0.08],
		],
		"impostor_species": ["ponderosa_pine", "douglas_fir", "blue_spruce"],
		"understory": ["fern_02", "pine_roots", "tree_stump_01", "rock_moss_set_01", "shrub_02"],
	},
	COASTAL_LINKS: {
		"id": COASTAL_LINKS,
		"display_name": "Coastal Links / Heathland",
		"koppen": "Cfb/Csb",
		"dem_forest_dark": Color(0.095, 0.135, 0.085),
		"dem_forest_mid": Color(0.160, 0.205, 0.112),
		"dem_meadow": Color(0.225, 0.245, 0.135),
		"dem_rock_dark": Color(0.22, 0.22, 0.21),
		"dem_rock_light": Color(0.40, 0.39, 0.36),
		"allow_willows": false,
		"tree_weights": [
			["monterey_cypress", 0.34],
			["windswept_scots_pine", 0.30],
			["shore_pine", 0.18],
			["gorse_bush", 0.12],
			["heather_shrub", 0.06],
		],
		"impostor_species": ["monterey_cypress", "windswept_scots_pine", "shore_pine"],
		"understory": ["gorse_bush", "heather_shrub", "shrub_03", "shrub_04", "boulder_01"],
	},
	SOUTHEAST_SUBTROPICAL: {
		"id": SOUTHEAST_SUBTROPICAL,
		"display_name": "Southeast / Subtropical",
		"koppen": "Cfa/Aw/Am",
		"dem_forest_dark": Color(0.072, 0.140, 0.068),
		"dem_forest_mid": Color(0.135, 0.225, 0.095),
		"dem_meadow": Color(0.175, 0.265, 0.110),
		"dem_rock_dark": Color(0.25, 0.24, 0.22),
		"dem_rock_light": Color(0.42, 0.40, 0.35),
		"allow_willows": true,
		"tree_weights": [
			["southern_live_oak", 0.32],
			["loblolly_pine", 0.30],
			["sabal_palm", 0.22],
			["saw_palmetto", 0.10],
			["azalea_shrub", 0.06],
		],
		"impostor_species": ["southern_live_oak", "loblolly_pine", "sabal_palm"],
		"understory": ["saw_palmetto", "azalea_shrub", "pachira_aquatica_01", "anthurium_botany_01", "fern_02"],
	},
	DESERT_CANYON: {
		"id": DESERT_CANYON,
		"display_name": "Desert / Canyon",
		"koppen": "BWh/BWk/BSh",
		"dem_forest_dark": Color(0.32, 0.25, 0.19),
		"dem_forest_mid": Color(0.46, 0.35, 0.24),
		"dem_meadow": Color(0.54, 0.42, 0.28),
		"dem_rock_dark": Color(0.36, 0.21, 0.15),
		"dem_rock_light": Color(0.58, 0.36, 0.24),
		"allow_willows": false,
		"tree_weights": [
			["palo_verde", 0.28],
			["mesquite", 0.26],
			["saguaro_cactus", 0.22],
			["quiver_tree", 0.12],
			["yucca_agave", 0.12],
		],
		"impostor_species": ["palo_verde", "mesquite", "saguaro_cactus"],
		"understory": ["wild_rooibos_bush", "namaqualand_boulder_02", "yucca_agave", "cholla_cactus"],
	},
	BOREAL_NORDIC: {
		"id": BOREAL_NORDIC,
		"display_name": "Boreal / Nordic",
		"koppen": "Dfc/Dfd/ET",
		"dem_forest_dark": Color(0.055, 0.102, 0.068),
		"dem_forest_mid": Color(0.098, 0.158, 0.088),
		"dem_meadow": Color(0.165, 0.205, 0.115),
		"dem_rock_dark": Color(0.20, 0.21, 0.23),
		"dem_rock_light": Color(0.38, 0.39, 0.41),
		"allow_willows": false,
		"tree_weights": [
			["norway_spruce", 0.34],
			["scots_pine", 0.32],
			["silver_birch", 0.22],
			["heather_shrub", 0.12],
		],
		"impostor_species": ["norway_spruce", "scots_pine", "silver_birch"],
		"understory": ["heather_shrub", "fern_02", "rock_moss_set_01", "tree_stump_02"],
	},
}


static func get_profile(biome_id: String) -> Dictionary:
	if PROFILES.has(biome_id):
		return PROFILES[biome_id]
	return PROFILES[TEMPERATE_PARKLAND]


static func classify(
	lat: float,
	lon: float,
	elevation_m: float = 200.0,
	coastal_distance_km: float = -1.0,
	osm_tags: Array = [],
	course_title: String = ""
) -> String:
	var abs_lat := absf(lat)
	var title_low := course_title.to_lower()

	var desert_tags := 0
	var coastal_tags := 0
	var alpine_tags := 0
	var tropical_tags := 0
	for raw in osm_tags:
		var t := str(raw).to_lower()
		if t.contains("cactus") or t.contains("desert") or t.contains("scrub") or t.contains("badlands") or t.contains("arroyo"):
			desert_tags += 1
		if t.contains("dune") or t.contains("heath") or t.contains("coast") or t.contains("links") or t.contains("beach"):
			coastal_tags += 1
		if t.contains("glacier") or t.contains("alpine") or t.contains("conifer") or t.contains("needleleaved"):
			alpine_tags += 1
		if t.contains("palm") or t.contains("mangrove") or t.contains("wetland") or t.contains("swamp"):
			tropical_tags += 1

	if desert_tags >= 2:
		return DESERT_CANYON
	if coastal_tags >= 2 and abs_lat >= 38.0 and abs_lat <= 61.0:
		return COASTAL_LINKS
	if tropical_tags >= 2 and abs_lat <= 34.5:
		return SOUTHEAST_SUBTROPICAL

	var is_us_sw_desert := (
		(lat >= 25.0 and lat <= 37.8 and lon >= -119.5 and lon <= -103.5 and not (lat >= 34.0 and lon <= -118.2 and coastal_distance_km >= 0.0 and coastal_distance_km < 22.0))
		or (lat >= 35.5 and lat <= 40.5 and lon >= -116.5 and lon <= -108.5 and elevation_m >= 900.0 and title_low.contains("desert"))
	)
	var is_me_desert := lat >= 12.0 and lat <= 36.5 and lon >= 34.0 and lon <= 62.0
	var is_sahara := lat >= 14.0 and lat <= 32.5 and lon >= -16.0 and lon <= 34.0
	var is_aus := lat <= -19.0 and lat >= -32.5 and lon >= 115.0 and lon <= 143.0
	var is_mx_arid := lat >= 22.0 and lat <= 32.0 and lon >= -116.0 and lon <= -100.0
	var is_title_desert := title_low.contains("canyon") or title_low.contains("desert") or title_low.contains("red rock") or title_low.contains("saguaro") or title_low.contains("mesa")
	if is_us_sw_desert or is_me_desert or is_sahara or is_aus or is_mx_arid or (is_title_desert and abs_lat <= 40.5):
		if not (lat >= 34.5 and lat <= 39.0 and elevation_m > 1950.0):
			return DESERT_CANYON

	var is_uk := lat >= 49.8 and lat <= 60.9 and lon >= -10.8 and lon <= 2.2
	var is_pnw_coast := lat >= 41.0 and lat <= 49.0 and lon >= -125.0 and lon <= -123.3
	var is_north_sea := lat >= 50.8 and lat <= 57.9 and lon >= 1.5 and lon <= 10.6
	var near_coast := coastal_distance_km <= 18.0 if coastal_distance_km >= 0.0 else (is_pnw_coast or is_uk)
	var is_links_title := title_low.contains("links") or title_low.contains("bandon") or title_low.contains("heath") or title_low.contains("st andrews") or title_low.contains("pebble beach") or title_low.contains("cypress")
	if (is_uk and (near_coast or is_links_title or lon <= -1.0 or lat >= 54.0)) \
		or (is_pnw_coast and (near_coast or is_links_title)) \
		or (is_north_sea and (near_coast or is_links_title)) \
		or (is_links_title and abs_lat >= 35.0 and abs_lat <= 61.5):
		return COASTAL_LINKS

	if (lat >= 57.8 and lon >= 4.0 and lon <= 45.0) \
		or (lat >= 53.5 and lon >= -168.0 and lon <= -52.0) \
		or (lat >= 56.0 and lon > 45.0 and lon <= 179.0) \
		or lat <= -50.0 \
		or abs_lat >= 60.0:
		return BOREAL_NORDIC

	if (lat >= 41.5 and lat <= 53.5 and lon >= -124.5 and lon <= -110.5) \
		or (lat >= 36.5 and lat <= 52.0 and lon >= -114.5 and lon <= -104.5 and elevation_m >= 1150.0) \
		or (lat >= 43.8 and lat <= 48.3 and lon >= 5.5 and lon <= 16.5 and elevation_m >= 650.0) \
		or (lat >= 36.5 and lat <= 43.0 and lon >= -123.5 and lon <= -118.0 and elevation_m >= 850.0) \
		or (elevation_m >= 1350.0 and abs_lat >= 32.0 and abs_lat <= 57.0) \
		or alpine_tags >= 2:
		return PNW_ALPINE

	if (lat >= 24.0 and lat <= 34.0 and lon >= -97.5 and lon <= -75.0) \
		or (lat >= 18.8 and lat <= 22.3 and lon >= -160.5 and lon <= -154.5) \
		or abs_lat <= 25.0 \
		or (lat >= 18.0 and lat <= 33.5 and lon >= 100.0 and lon <= 142.0):
		return SOUTHEAST_SUBTROPICAL

	return TEMPERATE_PARKLAND


static func detect_course_biome(scene_root: Node) -> String:
	if scene_root == null:
		return TEMPERATE_PARKLAND
	if scene_root.has_meta("course_biome"):
		var mb := str(scene_root.get_meta("course_biome", ""))
		if PROFILES.has(mb):
			return mb

	var course_dir := resolve_course_dir(scene_root)
	if not course_dir.is_empty():
		var json_path := course_dir.path_join("course.json")
		if FileAccess.file_exists(json_path):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(json_path))
			if parsed is Dictionary:
				var explicit_biome := str(parsed.get("Biome", parsed.get("biome", "")))
				if PROFILES.has(explicit_biome):
					scene_root.set_meta("course_biome", explicit_biome)
					return explicit_biome
				var lat := float(parsed.get("Latitude", parsed.get("latitude", 0.0)))
				var lon := float(parsed.get("Longitude", parsed.get("longitude", 0.0)))
				var title := str(parsed.get("Title", parsed.get("title", scene_root.name)))
				var elev := 200.0
				var reg_dem := scene_root.find_child("RegionalDemSkirt", true, false) as MeshInstance3D
				if reg_dem != null and reg_dem.material_override is ShaderMaterial:
					var sm := reg_dem.material_override as ShaderMaterial
					elev = (float(sm.get_shader_parameter("dem_min_elevation")) + float(sm.get_shader_parameter("dem_max_elevation"))) * 0.5
				if absf(lat) > 0.001 or absf(lon) > 0.001:
					var bid := classify(lat, lon, elev, -1.0, [], title)
					scene_root.set_meta("course_biome", bid)
					return bid

	# Fallback using scene path / name heuristics (e.g., Flagship Driving Range defaults to PNW/Parkland)
	var hint := (str(scene_root.scene_file_path) + " " + str(scene_root.name)).to_lower()
	if hint.contains("coeur"):
		return PNW_ALPINE
	if hint.contains("bandon"):
		return COASTAL_LINKS
	if hint.contains("devil") or hint.contains("desert") or hint.contains("dragonfly"):
		return DESERT_CANYON
	return TEMPERATE_PARKLAND


static func resolve_course_dir(scene_root: Node) -> String:
	if scene_root == null:
		return ""
	if scene_root.has_meta("course_dir"):
		var md := str(scene_root.get_meta("course_dir", ""))
		if not md.is_empty():
			return md
	var sp := str(scene_root.scene_file_path)
	if sp.is_empty():
		return ""
	var gsp := ProjectSettings.globalize_path(sp)
	var dir := gsp.get_base_dir()
	if FileAccess.file_exists(dir.path_join("course.json")) or FileAccess.file_exists(dir.path_join("regional_dem.dat")):
		return dir
	return dir


static func pick_species(biome_id: String, roll01: float, is_water_shoreline: bool = false) -> String:
	var profile := get_profile(biome_id)
	if is_water_shoreline and bool(profile.get("allow_willows", false)):
		return "weeping_willow"
	var weights: Array = profile.get("tree_weights", [])
	var r := clampf(roll01, 0.0, 0.999999)
	var acc := 0.0
	for pair in weights:
		acc += float(pair[1])
		if r < acc:
			return str(pair[0])
	if not weights.is_empty():
		return str(weights[0][0])
	return "white_oak"


static func apply_biome_to_regional_dem(scene_root: Node, biome_id: String = "") -> bool:
	if scene_root == null:
		return false
	var reg := scene_root.find_child("RegionalDemSkirt", true, false) as MeshInstance3D
	if reg == null:
		return false
	var mat := reg.material_override as ShaderMaterial
	if mat == null and reg.mesh != null and reg.mesh.get_surface_count() > 0:
		mat = reg.mesh.surface_get_material(0) as ShaderMaterial
	if mat == null:
		return false
	var bid := biome_id if not biome_id.is_empty() else detect_course_biome(scene_root)
	var p := get_profile(bid)
	mat.set_shader_parameter("forest_dark_col", p["dem_forest_dark"])
	mat.set_shader_parameter("forest_mid_col", p["dem_forest_mid"])
	mat.set_shader_parameter("meadow_col", p["dem_meadow"])
	mat.set_shader_parameter("rock_dark_col", p["dem_rock_dark"])
	mat.set_shader_parameter("rock_light_col", p["dem_rock_light"])
	return true
