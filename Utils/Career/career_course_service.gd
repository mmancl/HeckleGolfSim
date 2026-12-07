class_name CareerCourseService
extends RefCounted

## Real-course selection, installed-first + pre-cached catalog pooling,
## Major rotation, and rate-limit-free OsmMapLoader venue preparation (Holes CH5-CH9).

const _CareerConstants = preload("res://Utils/Career/career_constants.gd")
const _CareerRNG = preload("res://Utils/Career/career_rng.gd")
const _CourseFingerprint = preload("res://Utils/Cloud/course_fingerprint.gd")
const _CourseValidator = preload("res://Courses/CourseSelector/course_validator.gd")

const CATALOG_PATH: String = "res://Courses/Catalog/golf_courses.json"
const CACHED_GEOMETRY_DIR: String = "res://Courses/CachedGeometry"

# Curated Major Rotation Pools (matched against pre-cached catalog & installed real courses)
const MAJOR_ROTATION_POOLS: Dictionary = {
	0: ["Quail Hollow Club", "East Lake Golf Club", "Riviera Country Club", "Colonial Country Club"],
	1: ["Baltusrol Golf Course", "Bethpage State Park Golf Courses", "Oak Hill Country Club", "Valhalla Golf Club", "Southern Hills Golf Course"],
	2: ["Pinehurst No. 2", "Torrey Pines Golf Course (South)", "Winged Foot Golf Club", "Shinnecock Hills Golf Club", "Oakmont Country Club"],
	3: ["St Andrews Golf Club", "Royal Birkdale Golf Club", "Royal County Down Golf Course", "Royal Lytham & St Annes Golf Course", "Turnberry Golf Course"],
}

static var _cached_slug_set: Dictionary = {}
static var _catalog_entries_cache: Array[Dictionary] = []


static func _ensure_cached_slug_set() -> Dictionary:
	if not _cached_slug_set.is_empty():
		return _cached_slug_set
	for dir_path in [CACHED_GEOMETRY_DIR, "user://cached_geometry"]:
		if not DirAccess.dir_exists_absolute(dir_path):
			continue
		for fname in DirAccess.get_files_at(dir_path):
			if fname.ends_with(".json.gz"):
				var slug := fname.substr(0, fname.length() - 8)
				_cached_slug_set[slug] = true
			elif fname.ends_with(".json"):
				var slug := fname.substr(0, fname.length() - 5)
				_cached_slug_set[slug] = true
	return _cached_slug_set


static func is_forbidden_course_title_or_slug(title_or_slug: String) -> bool:
	var slug := _CourseFingerprint.slugify(title_or_slug)
	for bad in _CareerConstants.FORBIDDEN_COURSE_SLUGS:
		if slug == bad or slug.contains(bad):
			return true
	return false


static func is_course_precached(title: String, _lat: float = 0.0, _lon: float = 0.0) -> bool:
	if title.strip_edges().is_empty():
		return false
	var slugs := _ensure_cached_slug_set()
	var s := _CourseFingerprint.slugify(title)
	if slugs.has(s):
		return true
	# Also check common stripped variants matching OsmMapLoader.GetCourseGeometryCandidateSlugs
	var clean := title.to_lower().replace("(", " ").replace(")", " ")
	var s2 := _CourseFingerprint.slugify(clean)
	return slugs.has(s2)


static func _make_course_key(title: String, lat: float, lon: float) -> String:
	return "%s@%.4f,%.4f" % [_CourseFingerprint.slugify(title), lat, lon]


static func scan_installed_real_courses(
	required_holes: int = 18,
	require_precached_catalog_match: bool = false,
	search_dirs_override: Array[String] = []
) -> Array[Dictionary]:
	var dirs: Array = search_dirs_override if not search_dirs_override.is_empty() else [
		"user://courses",
		"res://Courses/UserCourses",
		"res://Courses/Cached",
	]
	var out: Array[Dictionary] = []
	var seen_keys: Dictionary = {}

	for base_dir in dirs:
		if not DirAccess.dir_exists_absolute(base_dir):
			continue
		for subdir in DirAccess.get_directories_at(base_dir):
			var sub_str := str(subdir)
			if sub_str.begins_with("."):
				continue
			if is_forbidden_course_title_or_slug(sub_str):
				continue

			var val_res := _CourseValidator.validate(base_dir, sub_str)
			if val_res.is_empty():
				continue
			if bool(val_res.get("is_custom", false)) or bool(val_res.get("is_corrupted", false)):
				continue

			var cfg_path := str(val_res.get("config_path", ""))
			var info := _CourseFingerprint.inspect_course_config(cfg_path)
			if not info.get("ok", false):
				continue
			if bool(info.get("is_custom", false)):
				continue

			var title := str(info.get("title", sub_str))
			if is_forbidden_course_title_or_slug(title):
				continue

			var lat := float(info.get("lat", 0.0))
			var lon := float(info.get("lon", 0.0))
			if absf(lat) <= 0.001 and absf(lon) <= 0.001:
				continue

			var hole_ids: Array = info.get("hole_ids", [])
			if hole_ids.size() < required_holes:
				continue

			var precached := is_course_precached(title, lat, lon)
			if require_precached_catalog_match and not precached:
				continue

			var ckey := str(info.get("key", _make_course_key(title, lat, lon)))
			if seen_keys.has(ckey):
				continue
			seen_keys[ckey] = true

			out.append({
				"course_key": ckey,
				"title": title,
				"lat": lat,
				"lon": lon,
				"location": str(info.get("location", "Installed Course")),
				"hole_count": hole_ids.size(),
				"is_pga_tour": bool(_is_title_pga_tour_in_catalog(title)),
				"is_cached": precached,
				"is_installed": true,
				"scene_path": str(val_res.get("scene_path", "")),
				"config_path": cfg_path,
			})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("title", "")) < str(b.get("title", ""))
	)
	return out


static func _load_raw_catalog() -> Array[Dictionary]:
	if not _catalog_entries_cache.is_empty():
		return _catalog_entries_cache
	if not FileAccess.file_exists(CATALOG_PATH):
		return []
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		return []
	var txt := f.get_as_text()
	f.close()
	var jp := JSON.new()
	if jp.parse(txt) != OK or not (jp.data is Array):
		return []
	var out: Array[Dictionary] = []
	for item in jp.data:
		if item is Dictionary:
			out.append(item)
	_catalog_entries_cache = out
	return _catalog_entries_cache


static func _is_title_pga_tour_in_catalog(title: String) -> bool:
	var slug := _CourseFingerprint.slugify(title)
	for entry in _load_raw_catalog():
		if _CourseFingerprint.slugify(str(entry.get("name", ""))) == slug:
			return bool(entry.get("is_pga_tour", false))
	return false


static func load_precached_catalog_pools(required_holes: int = 18) -> Dictionary:
	var raw := _load_raw_catalog()
	var amateur_pool: Array[Dictionary] = []
	var semi_pro_pool: Array[Dictionary] = []
	var pro_pool: Array[Dictionary] = []
	var all_by_slug: Dictionary = {}

	for item in raw:
		var title := str(item.get("name", "")).strip_edges()
		if title.is_empty() or is_forbidden_course_title_or_slug(title):
			continue
		if bool(item.get("is_custom", false)):
			continue
		var lat := float(item.get("lat", 0.0))
		var lon := float(item.get("lon", 0.0))
		if absf(lat) <= 0.001 and absf(lon) <= 0.001:
			continue
		var hole_count := int(item.get("hole_count", 0))
		if hole_count < required_holes:
			continue
		if not is_course_precached(title, lat, lon):
			continue

		var is_pga := bool(item.get("is_pga_tour", false))
		var slot := {
			"course_key": _make_course_key(title, lat, lon),
			"title": title,
			"lat": lat,
			"lon": lon,
			"location": str(item.get("location", "Cached Course")),
			"hole_count": hole_count,
			"is_pga_tour": is_pga,
			"is_cached": true,
			"is_installed": false,
		}
		all_by_slug[_CourseFingerprint.slugify(title)] = slot
		if is_pga:
			pro_pool.append(slot)
			semi_pro_pool.append(slot)
		else:
			amateur_pool.append(slot)
			if semi_pro_pool.size() < 250:
				semi_pro_pool.append(slot)

	var majors: Dictionary = {}
	for m_idx in MAJOR_ROTATION_POOLS.keys():
		var m_list: Array[Dictionary] = []
		for m_name in MAJOR_ROTATION_POOLS[m_idx]:
			var m_slug := _CourseFingerprint.slugify(str(m_name))
			if all_by_slug.has(m_slug):
				m_list.append(all_by_slug[m_slug].duplicate(true))
		if m_list.is_empty() and not pro_pool.is_empty():
			m_list.append(pro_pool[int(m_idx) % pro_pool.size()].duplicate(true))
		majors[int(m_idx)] = m_list

	return {
		"amateur": amateur_pool,
		"semi_pro": semi_pro_pool,
		"pro": pro_pool,
		"majors": majors,
	}


static func select_season_courses(
	universe_seed_str: String,
	season_num: int,
	league_id: String,
	event_defs: Array[Dictionary],
	prefer_downloaded: bool,
	is_cloud_shared: bool,
	required_holes: int = 18,
	installed_override: Array[Dictionary] = []
) -> Array[Dictionary]:
	# Holes CH7 & CH8: Season 2+ in Cloud Shared Careers must use deterministic pre-cached catalog only
	var use_installed := prefer_downloaded
	if is_cloud_shared and season_num >= 2:
		use_installed = false

	var installed: Array[Dictionary] = []
	if use_installed:
		installed = installed_override.duplicate(true) if not installed_override.is_empty() else scan_installed_real_courses(required_holes, is_cloud_shared)

	var pools := load_precached_catalog_pools(required_holes)
	var rng = _CareerRNG.from_context(universe_seed_str, ["courses", season_num, league_id])

	var installed_non_pga: Array[Dictionary] = []
	var installed_pga: Array[Dictionary] = []
	var installed_by_slug: Dictionary = {}
	for c in installed:
		installed_by_slug[_CourseFingerprint.slugify(str(c.get("title", "")))] = c
		if bool(c.get("is_pga_tour", false)):
			installed_pga.append(c)
		else:
			installed_non_pga.append(c)

	var cat_pool: Array = pools.get(league_id, pools.get("amateur", []))
	var shuffled_cat: Array = rng.shuffled(cat_pool)
	var majors_pools: Dictionary = pools.get("majors", {})

	# Build priority queue for non-major events
	var primary_candidates: Array[Dictionary] = []
	if use_installed:
		if league_id == _CareerConstants.LEAGUE_AMATEUR:
			primary_candidates.append_array(installed_non_pga)
			primary_candidates.append_array(installed_pga)
		elif league_id == _CareerConstants.LEAGUE_PRO:
			primary_candidates.append_array(installed_pga)
			primary_candidates.append_array(installed_non_pga)
		else:
			primary_candidates.append_array(installed)
	for c in shuffled_cat:
		primary_candidates.append(c)

	var used_keys: Dictionary = {}
	var selected: Array[Dictionary] = []

	for ev in event_defs:
		var ev_type := str(ev.get("event_type", _CareerConstants.EVENT_REGULAR))
		var chosen: Dictionary = {}

		if league_id == _CareerConstants.LEAGUE_PRO and ev_type == _CareerConstants.EVENT_MAJOR:
			var major_idx := int(ev.get("major_index", 0))
			var m_pool: Array = majors_pools.get(major_idx, [])
			if use_installed:
				for mc in m_pool:
					var m_slug := _CourseFingerprint.slugify(str(mc.get("title", "")))
					if installed_by_slug.has(m_slug) and not used_keys.has(str(installed_by_slug[m_slug].get("course_key", ""))):
						chosen = installed_by_slug[m_slug].duplicate(true)
						break
			if chosen.is_empty() and not m_pool.is_empty():
				var rot_idx := (season_num - 1) % m_pool.size()
				for step in range(m_pool.size()):
					var cand: Dictionary = m_pool[(rot_idx + step) % m_pool.size()]
					if not used_keys.has(str(cand.get("course_key", ""))):
						chosen = cand.duplicate(true)
						break

		if chosen.is_empty():
			for cand in primary_candidates:
				var ck := str(cand.get("course_key", ""))
				if not ck.is_empty() and not used_keys.has(ck):
					chosen = cand.duplicate(true)
					break

		if chosen.is_empty() and not primary_candidates.is_empty():
			chosen = primary_candidates[0].duplicate(true)

		var chosen_key := str(chosen.get("course_key", ""))
		if not chosen_key.is_empty():
			used_keys[chosen_key] = true

		# Assign deterministic backup_course (Hole CH9)
		var backup: Dictionary = {}
		for cand in shuffled_cat:
			var bk := str(cand.get("course_key", ""))
			if bk != chosen_key and not used_keys.has(bk):
				backup = _strip_runtime_fields(cand)
				break
		if backup.is_empty() and not shuffled_cat.is_empty():
			backup = _strip_runtime_fields(shuffled_cat[0])

		var slot_out := _strip_runtime_fields(chosen)
		slot_out["backup_course"] = backup
		selected.append(slot_out)

	return selected


static func _strip_runtime_fields(slot: Dictionary) -> Dictionary:
	return {
		"course_key": str(slot.get("course_key", "")),
		"title": str(slot.get("title", "")),
		"lat": float(slot.get("lat", 0.0)),
		"lon": float(slot.get("lon", 0.0)),
		"location": str(slot.get("location", "")),
		"hole_count": int(slot.get("hole_count", 18)),
		"is_pga_tour": bool(slot.get("is_pga_tour", false)),
		"is_cached": bool(slot.get("is_cached", true)),
	}


static func check_venue_installed(course_slot: Dictionary, required_holes: int = 18) -> Dictionary:
	var ckey := str(course_slot.get("course_key", ""))
	var lat := float(course_slot.get("lat", 0.0))
	var lon := float(course_slot.get("lon", 0.0))
	var title := str(course_slot.get("title", ""))

	var found := _CourseFingerprint.find_installed_course(ckey, lat, lon, title)
	if not found.is_empty() and found.get("ok", false):
		var hole_ids: Array = found.get("hole_ids", [])
		var cfg_path := str(found.get("config_path", ""))
		var course_dir := cfg_path.get_base_dir().get_base_dir()
		var folder_name := cfg_path.get_base_dir().get_file()
		var val := _CourseValidator.validate(course_dir, folder_name)
		if not val.is_empty() and not bool(val.get("is_corrupted", false)) and hole_ids.size() >= required_holes:
			return {
				"installed": true,
				"scene_path": str(val.get("scene_path", found.get("scene_path", ""))),
				"config_path": cfg_path,
				"hole_ids": hole_ids,
				"title": str(found.get("title", title)),
				"course_key": str(found.get("key", ckey)),
			}

	return {
		"installed": false,
		"scene_path": "",
		"config_path": "",
		"hole_ids": [],
		"title": title,
		"course_key": ckey,
	}


static func download_and_prepare_venue(
	tree: SceneTree,
	course_slot: Dictionary,
	progress_cb: Callable = Callable(),
	required_holes: int = 18
) -> Dictionary:
	var check := check_venue_installed(course_slot, required_holes)
	if bool(check.get("installed", false)):
		return {
			"ok": true,
			"scene_path": str(check["scene_path"]),
			"config_path": str(check["config_path"]),
			"hole_ids": check["hole_ids"],
			"used_backup": false,
			"course_slot": course_slot,
		}

	var first_try := await _generate_single_venue(tree, course_slot, progress_cb, required_holes)
	if first_try.get("ok", false):
		return first_try

	var backup: Dictionary = course_slot.get("backup_course", {})
	if not backup.is_empty():
		if progress_cb.is_valid():
			progress_cb.call(str(backup.get("title", "Backup Venue")), "Primary failed; preparing backup venue...", 0.5)
		var second_try := await _generate_single_venue(tree, backup, progress_cb, required_holes)
		if second_try.get("ok", false):
			second_try["used_backup"] = true
			second_try["course_slot"] = backup
			return second_try

	return {"ok": false, "error": str(first_try.get("error", "Failed to generate course venue."))}


static func _generate_single_venue(
	tree: SceneTree,
	course_slot: Dictionary,
	progress_cb: Callable,
	required_holes: int
) -> Dictionary:
	if tree == null or tree.root == null:
		return {"ok": false, "error": "SceneTree unavailable for OsmMapLoader."}
	if not ResourceLoader.exists("res://Courses/OsmMapLoader.cs"):
		return {"ok": false, "error": "OsmMapLoader.cs not found."}

	var loader_script = load("res://Courses/OsmMapLoader.cs")
	if loader_script == null:
		return {"ok": false, "error": "Failed to load OsmMapLoader.cs."}

	var loader: Node = loader_script.new()
	tree.root.add_child(loader)

	var title := str(course_slot.get("title", "Course"))
	var lat := float(course_slot.get("lat", 0.0))
	var lon := float(course_slot.get("lon", 0.0))
	var loc := str(course_slot.get("location", "Cached Course"))

	if loader.has_signal("DownloadProgress") and progress_cb.is_valid():
		loader.connect("DownloadProgress", func(msg: String):
			progress_cb.call(title, msg, 0.5)
		)

	var state := {"done": false, "success": false}
	if loader.has_signal("CourseGenerated"):
		loader.connect("CourseGenerated", func(ok_flag: bool):
			state["success"] = ok_flag
			state["done"] = true
		)

	if progress_cb.is_valid():
		progress_cb.call(title, "Building cached terrain & holes...", 0.15)

	loader.call("DownloadAndGenerateCourse", lat, lon, title, true, loc)

	var elapsed: float = 0.0
	while not bool(state["done"]) and elapsed < 90.0:
		await tree.process_frame
		elapsed += 0.016

	loader.queue_free()

	if not bool(state["success"]):
		return {"ok": false, "error": "Course generation failed for %s" % title}

	var check := check_venue_installed(course_slot, required_holes)
	if not bool(check.get("installed", false)):
		return {"ok": false, "error": "Generated course %s lacked %d valid holes." % [title, required_holes]}

	if progress_cb.is_valid():
		progress_cb.call(title, "Venue ready!", 1.0)

	return {
		"ok": true,
		"scene_path": str(check["scene_path"]),
		"config_path": str(check["config_path"]),
		"hole_ids": check["hole_ids"],
		"used_backup": false,
		"course_slot": course_slot,
	}
