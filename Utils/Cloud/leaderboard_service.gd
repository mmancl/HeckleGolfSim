class_name LeaderboardService
extends RefCounted

## Service managing global leaderboards queries, client-side tie-breaking,
## metric formatting, and 10-minute caching (in-memory + user://leaderboard_cache.json).

const CACHE_TTL_SEC := 600 # 10 minutes
const DEFAULT_LIMIT := 25
const CACHE_FILE := "user://leaderboard_cache.json"

const TIMEFRAMES: Array[Dictionary] = [
	{
		"id": "daily",
		"title": "Daily",
		"short_label": "Today"
	},
	{
		"id": "weekly",
		"title": "Weekly",
		"short_label": "This Week"
	},
	{
		"id": "monthly",
		"title": "Monthly",
		"short_label": "This Month"
	},
	{
		"id": "all_time",
		"title": "All Time",
		"short_label": "All Time"
	}
]

const CATEGORIES: Array[Dictionary] = [
	{
		"id": "longest_drive",
		"title": "Longest Drive",
		"field": "longest_drive_yds",
		"dir": "DESCENDING",
		"unit": "yds",
		"decimals": 1
	},
	{
		"id": "longest_putt",
		"title": "Longest Putt",
		"field": "longest_putt_ft",
		"dir": "DESCENDING",
		"unit": "ft",
		"decimals": 1
	},
	{
		"id": "lowest_score_18",
		"title": "Lowest Score (18H)",
		"field": "best_to_par_18",
		"secondary_field": "best_gross_18",
		"dir": "ASCENDING",
		"unit": "to_par",
		"decimals": 0
	},
	{
		"id": "lowest_score_9",
		"title": "Lowest Score (9H)",
		"field": "best_to_par_9",
		"secondary_field": "best_gross_9",
		"dir": "ASCENDING",
		"unit": "to_par",
		"decimals": 0
	},
	{
		"id": "most_achievements",
		"title": "Most Achievements",
		"field": "achievements_count",
		"dir": "DESCENDING",
		"unit": "count",
		"decimals": 0
	},
	{
		"id": "most_games",
		"title": "Most Games Played",
		"field": "matches_played",
		"dir": "DESCENDING",
		"unit": "games",
		"decimals": 0
	},
	{
		"id": "most_wins",
		"title": "Most Wins",
		"field": "wins",
		"dir": "DESCENDING",
		"unit": "wins",
		"decimals": 0
	}
]

const FirestoreClientClass = preload("res://Utils/Cloud/firestore_client.gd")

var firestore: RefCounted = null
var _cache: Dictionary = {}


func _init(p_firestore: RefCounted = null) -> void:
	if p_firestore != null:
		firestore = p_firestore
	_load_cache_from_disk()


static func get_timeframes() -> Array[Dictionary]:
	return TIMEFRAMES


static func get_timeframe_def(timeframe_id: String) -> Dictionary:
	for tf in TIMEFRAMES:
		if tf.get("id", "") == timeframe_id:
			return tf
	return {}


static func get_period_start_unix(timeframe_id: String, unix_time: int = -1) -> int:
	if timeframe_id == "all_time":
		return 0
	var t: int = unix_time if unix_time >= 0 else int(Time.get_unix_time_from_system())
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(t)
	var day_start: int = t - (int(dt["hour"]) * 3600 + int(dt["minute"]) * 60 + int(dt["second"]))
	if timeframe_id == "daily":
		return day_start
	elif timeframe_id == "weekly":
		var iso_weekday: int = 7 if int(dt["weekday"]) == 0 else int(dt["weekday"])
		return day_start - (iso_weekday - 1) * 86400
	elif timeframe_id == "monthly":
		return int(Time.get_unix_time_from_datetime_dict({
			"year": int(dt["year"]),
			"month": int(dt["month"]),
			"day": 1,
			"hour": 0,
			"minute": 0,
			"second": 0
		}))
	return 0


static func get_period_key(timeframe_id: String, unix_time: int = -1) -> String:
	if timeframe_id == "all_time":
		return ""
	var t: int = unix_time if unix_time >= 0 else int(Time.get_unix_time_from_system())
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(t)
	if timeframe_id == "daily":
		return "daily_%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]
	elif timeframe_id == "weekly":
		var week_start: int = get_period_start_unix("weekly", t)
		var thursday_unix: int = week_start + 3 * 86400
		var thu_dt: Dictionary = Time.get_datetime_dict_from_unix_time(thursday_unix)
		var iso_year: int = int(thu_dt["year"])
		var jan1_unix: int = int(Time.get_unix_time_from_datetime_dict({
			"year": iso_year,
			"month": 1,
			"day": 1,
			"hour": 0,
			"minute": 0,
			"second": 0
		}))
		var day_of_year: int = int((thursday_unix - jan1_unix) / 86400)
		var iso_week: int = int(day_of_year / 7) + 1
		return "weekly_%04d-W%02d" % [iso_year, iso_week]
	elif timeframe_id == "monthly":
		return "monthly_%04d-%02d" % [int(dt["year"]), int(dt["month"])]
	return ""


static func get_collection_path(timeframe_id: String = "all_time", unix_time: int = -1) -> String:
	if timeframe_id == "all_time" or timeframe_id.is_empty():
		return "public_profiles"
	var pkey := get_period_key(timeframe_id, unix_time)
	if pkey.is_empty():
		return "public_profiles"
	return "leaderboard_periods/%s/entries" % pkey


static func compute_period_stats(
	timeframe_id: String,
	matches: Array,
	clubs: Dictionary = {},
	records: Dictionary = {},
	achievements: Dictionary = {},
	unix_time: int = -1
) -> Dictionary:
	var t: int = unix_time if unix_time >= 0 else int(Time.get_unix_time_from_system())
	var period_start: int = get_period_start_unix(timeframe_id, t)
	var period_key: String = get_period_key(timeframe_id, t)

	var longest_dr: float = 0.0
	var longest_pt: float = 0.0
	var matches_played: int = 0
	var wins: int = 0
	var achievements_count: int = 0

	var has_best_18 := false
	var best_to_par_18: int = 9999
	var best_gross_18: int = 9999

	var has_best_9 := false
	var best_to_par_9: int = 9999
	var best_gross_9: int = 9999

	var seen_match_ids: Dictionary = {}
	for m in matches:
		if not (m is Dictionary):
			continue
		var mid: String = str(m.get("match_id", ""))
		if not mid.is_empty():
			if seen_match_ids.has(mid):
				continue
			seen_match_ids[mid] = true

		var played_at: int = int(m.get("played_at", m.get("unix_time", m.get("timestamp", 0))))
		if played_at < period_start:
			continue

		var m_dr: float = clampf(float(m.get("longest_drive_yds", 0.0)), 0.0, 450.0)
		if m_dr > longest_dr:
			longest_dr = m_dr

		var m_pt: float = clampf(float(m.get("longest_putt_ft", 0.0)), 0.0, 180.0)
		if m_pt > longest_pt:
			longest_pt = m_pt

		var is_finished: bool = bool(m.get("is_finished", true))
		var m_test_shots: int = int(m.get("test_shots_used", 0))
		if is_finished and m_test_shots == 0:
			matches_played += 1
			if bool(m.get("is_winner", false)):
				wins += 1

			var holes_count: int = int(m.get("holes_count", 0))
			var game_mode: String = str(m.get("game_mode", "Standard"))
			var mulligans: int = int(m.get("mulligans_used", 0))
			var strokes: int = int(round(float(m.get("strokes", 0))))
			var to_par: int = int(round(float(m.get("to_par", 0))))

			if game_mode == "Standard" and mulligans == 0:
				if holes_count == 18 and strokes >= 18 and strokes <= 250 and to_par >= -36 and to_par <= 180:
					if (not has_best_18) or to_par < best_to_par_18 or (to_par == best_to_par_18 and strokes < best_gross_18):
						has_best_18 = true
						best_to_par_18 = to_par
						best_gross_18 = strokes
				elif holes_count == 9 and strokes >= 9 and strokes <= 130 and to_par >= -18 and to_par <= 90:
					if (not has_best_9) or to_par < best_to_par_9 or (to_par == best_to_par_9 and strokes < best_gross_9):
						has_best_9 = true
						best_to_par_9 = to_par
						best_gross_9 = strokes

	# Check club shots (range & course drives / holed putts)
	if clubs is Dictionary:
		var dr_shots = clubs.get("Dr", [])
		if dr_shots is Array:
			for s in dr_shots:
				if not (s is Dictionary):
					continue
				var shot_t: int = int(s.get("t", 0))
				if shot_t < period_start:
					continue
				if bool(s.get("is_test_shot", false)) or bool(s.get("is_hit_distance_shot", false)) or bool(s.get("is_simulated", false)):
					continue
				var src: String = str(s.get("src", "")).strip_edges().to_lower()
				if src in ["test", "hit_distance", "sim", "simulated"]:
					continue
				if src == "lm" or src.is_empty():
					var shot_yds: float = float(s.get("TotalDistance", s.get("CarryDistance", 0.0))) * 1.09361
					if shot_yds > longest_dr and shot_yds <= 450.0:
						longest_dr = shot_yds

		var pt_shots = clubs.get("Pt", [])
		if pt_shots is Array:
			for s in pt_shots:
				if not (s is Dictionary):
					continue
				var shot_t: int = int(s.get("t", 0))
				if shot_t < period_start:
					continue
				if bool(s.get("is_test_shot", false)) or bool(s.get("is_hit_distance_shot", false)) or bool(s.get("is_simulated", false)):
					continue
				if str(s.get("src", "")).strip_edges().to_lower() in ["test", "hit_distance", "sim", "simulated"]:
					continue
				var was_holed: bool = bool(s.get("holed", s.get("is_holed", false)))
				if was_holed:
					var shot_ft: float = float(s.get("TotalDistance", s.get("CarryDistance", 0.0))) * 1.09361 * 3.0
					if shot_ft > longest_pt and shot_ft <= 180.0:
						longest_pt = shot_ft

	# Check period_bests recorded directly (e.g. putting practice or outlier drives)
	if records is Dictionary and not period_key.is_empty():
		var period_bests = records.get("period_bests", {})
		if period_bests is Dictionary and period_bests.has(period_key):
			var pb = period_bests[period_key]
			if pb is Dictionary:
				var pb_dr: float = clampf(float(pb.get("longest_drive_yds", 0.0)), 0.0, 450.0)
				if pb_dr > longest_dr:
					longest_dr = pb_dr
				var pb_pt: float = clampf(float(pb.get("longest_putt_ft", 0.0)), 0.0, 180.0)
				if pb_pt > longest_pt:
					longest_pt = pb_pt

	# Check achievements unlocked within period
	if achievements is Dictionary:
		var unlocked = achievements.get("unlocked", {})
		if unlocked is Dictionary:
			for ach_id in unlocked.keys():
				var ach_val = unlocked[ach_id]
				if ach_val is Dictionary:
					var unl_at: int = int(ach_val.get("unlocked_at", 0))
					if unl_at >= period_start:
						achievements_count += 1
	achievements_count = clampi(achievements_count, 0, 100)

	var result: Dictionary = {
		"longest_drive_yds": snappedf(longest_dr, 0.1),
		"longest_putt_ft": snappedf(longest_pt, 0.1),
		"achievements_count": achievements_count,
		"matches_played": matches_played,
		"wins": wins
	}
	if has_best_18:
		result["best_gross_18"] = best_gross_18
		result["best_to_par_18"] = best_to_par_18
	if has_best_9:
		result["best_gross_9"] = best_gross_9
		result["best_to_par_9"] = best_to_par_9

	var has_activity: bool = (
		longest_dr > 0.0
		or longest_pt > 0.0
		or achievements_count > 0
		or matches_played > 0
		or wins > 0
		or has_best_18
		or has_best_9
	)
	result["has_activity"] = has_activity
	return result


static func get_categories() -> Array[Dictionary]:
	return CATEGORIES


static func get_category_def(category_id: String) -> Dictionary:
	for cat in CATEGORIES:
		if cat.get("id", "") == category_id:
			return cat
	return {}


## Fetches leaderboard entries for category_id and timeframe_id ("daily", "weekly", "monthly", "all_time").
## Returns {"ok": bool, "entries": Array[Dictionary], "from_cache": bool, "updated_at": int, "error": String, "timeframe": String, "period_key": String}
func fetch_category(category_id: String, force_refresh: bool = false, timeframe_id: String = "all_time") -> Dictionary:
	var cat_def := get_category_def(category_id)
	if cat_def.is_empty():
		return {
			"ok": false,
			"entries": [],
			"from_cache": false,
			"updated_at": 0,
			"error": "Unknown category: %s" % category_id,
			"timeframe": timeframe_id,
			"period_key": ""
		}

	var tf_def := get_timeframe_def(timeframe_id)
	if tf_def.is_empty():
		timeframe_id = "all_time"

	var now: int = int(Time.get_unix_time_from_system())
	var period_key := get_period_key(timeframe_id, now)
	var collection_path := get_collection_path(timeframe_id, now)
	var cache_key := "%s::%s::%s" % [timeframe_id, period_key, category_id]

	# 1. Check in-memory cache if not forcing refresh
	if not force_refresh and _cache.has(cache_key):
		var cached_data: Dictionary = _cache[cache_key]
		var updated_at: int = int(cached_data.get("updated_at", 0))
		if now - updated_at < CACHE_TTL_SEC:
			var cached_entries: Array = cached_data.get("entries", [])
			return {
				"ok": true,
				"entries": cached_entries,
				"from_cache": true,
				"updated_at": updated_at,
				"error": "",
				"timeframe": timeframe_id,
				"period_key": period_key
			}

	# 2. Resolve FirestoreClient
	var client := _get_firestore_client()
	if client == null:
		if _cache.has(cache_key):
			var cached_data: Dictionary = _cache[cache_key]
			return {
				"ok": true,
				"entries": cached_data.get("entries", []),
				"from_cache": true,
				"updated_at": int(cached_data.get("updated_at", 0)),
				"error": "Firestore client unavailable, returning cached data",
				"timeframe": timeframe_id,
				"period_key": period_key
			}
		return {
			"ok": false,
			"entries": [],
			"from_cache": false,
			"updated_at": 0,
			"error": "Firestore client unavailable",
			"timeframe": timeframe_id,
			"period_key": period_key
		}

	# 3. Execute zero-auth query against public_profiles or leaderboard_periods/{period_key}/entries
	var field: String = cat_def.get("field", "")
	var dir: String = cat_def.get("dir", "DESCENDING")
	var order_by := [{"field": field, "dir": dir}]
	var where_filters: Array = []
	var unit: String = cat_def.get("unit", "")
	if unit in ["yds", "ft", "count", "games", "wins"]:
		where_filters.append({"field": field, "op": "GREATER_THAN", "val": 0.0})

	var resp = await client.run_query(collection_path, where_filters, order_by, DEFAULT_LIMIT, false)
	if not resp.get("ok", false) and where_filters.size() > 0:
		resp = await client.run_query(collection_path, [], order_by, DEFAULT_LIMIT, false)
	var is_ok: bool = resp.get("ok", false)

	if is_ok:
		var raw_docs: Array = resp.get("documents", [])
		var sorted_docs := sort_entries(cat_def, raw_docs)
		_cache[cache_key] = {
			"entries": sorted_docs,
			"updated_at": now
		}
		_save_cache_to_disk()
		return {
			"ok": true,
			"entries": sorted_docs,
			"from_cache": false,
			"updated_at": now,
			"error": "",
			"timeframe": timeframe_id,
			"period_key": period_key
		}
	else:
		# If query fails, fall back to cached data if available
		if _cache.has(cache_key):
			var cached_data: Dictionary = _cache[cache_key]
			return {
				"ok": true,
				"entries": cached_data.get("entries", []),
				"from_cache": true,
				"updated_at": int(cached_data.get("updated_at", 0)),
				"error": resp.get("error", "Offline - using cached leaderboard"),
				"timeframe": timeframe_id,
				"period_key": period_key
			}
		return {
			"ok": false,
			"entries": [],
			"from_cache": false,
			"updated_at": 0,
			"error": resp.get("error", "Failed to fetch leaderboard data"),
			"timeframe": timeframe_id,
			"period_key": period_key
		}


static func format_metric_value(category_def: Dictionary, doc: Dictionary) -> String:
	var field_name: String = category_def.get("field", "")
	if not doc.has(field_name) or doc[field_name] == null:
		return "--"

	var val = doc[field_name]
	var unit: String = category_def.get("unit", "")
	var decimals: int = category_def.get("decimals", 0)

	if unit == "to_par":
		var par_int: int = int(val)
		var par_str: String = ""
		if par_int == 0:
			par_str = "E"
		elif par_int > 0:
			par_str = "+%d" % par_int
		else:
			par_str = str(par_int)

		var sec_field: String = category_def.get("secondary_field", "")
		if not sec_field.is_empty() and doc.has(sec_field) and doc[sec_field] != null:
			var gross_val = int(doc[sec_field])
			if gross_val > 0:
				par_str += " (%d)" % gross_val
		return par_str

	if unit == "yds":
		return "%.*f yds" % [decimals, float(val)]
	elif unit == "ft":
		return "%.*f ft" % [decimals, float(val)]
	elif unit == "count" or unit == "games" or unit == "wins":
		return "%d" % int(val)

	if decimals > 0:
		return "%.*f" % [decimals, float(val)]
	return str(val)


static func sort_entries(category_def: Dictionary, entries: Array) -> Array:
	var field: String = category_def.get("field", "")
	var sec_field: String = category_def.get("secondary_field", "")
	var is_desc: bool = category_def.get("dir", "DESCENDING") == "DESCENDING"
	var unit: String = category_def.get("unit", "")
	var filter_positive: bool = unit in ["yds", "ft", "count", "games", "wins"]

	var filtered: Array = []
	for e in entries:
		if e is Dictionary:
			var val = e.get(field, null)
			if val == null:
				continue
			if filter_positive and float(val) <= 0.0:
				continue
			filtered.append(e)

	var sorted: Array = filtered.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var val_a = a.get(field, null)
		var val_b = b.get(field, null)
		if val_a == null and val_b != null:
			return false
		if val_a != null and val_b == null:
			return true
		if val_a != null and val_b != null:
			var fa: float = float(val_a)
			var fb: float = float(val_b)
			if not is_equal_approx(fa, fb):
				return fa > fb if is_desc else fa < fb

		# Primary fields are equal; apply tie breaker on secondary_field (gross score ascending)
		if not sec_field.is_empty():
			var sa = a.get(sec_field, null)
			var sb = b.get(sec_field, null)
			if sa != null and sb != null:
				var fsa: float = float(sa)
				var fsb: float = float(sb)
				if not is_equal_approx(fsa, fsb):
					return fsa < fsb

		return false
	)
	return sorted


func clear_cache(delete_disk: bool = true) -> void:
	_cache.clear()
	if delete_disk and FileAccess.file_exists(CACHE_FILE):
		DirAccess.remove_absolute(CACHE_FILE)


func _load_cache_from_disk() -> void:
	if not FileAccess.file_exists(CACHE_FILE):
		return
	var f := FileAccess.open(CACHE_FILE, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		_cache = parsed


func _save_cache_to_disk() -> void:
	var f := FileAccess.open(CACHE_FILE, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_cache))
	f.close()


func _get_firestore_client() -> RefCounted:
	if firestore != null:
		return firestore
	var auth := _resolve_cloud_auth()
	if auth != null and "firestore" in auth and auth.firestore != null:
		firestore = auth.firestore
		return firestore
	firestore = FirestoreClientClass.new()
	return firestore


func _resolve_cloud_auth() -> Node:
	var loop = Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("CloudAuth")
	return null
