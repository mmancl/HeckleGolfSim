extends Node

class CursorOverlay extends CanvasLayer:
	var cursor_pos: Vector2 = Vector2(640, 360)
	var ripple_t: float = 1.0
	var ripple_pos: Vector2 = Vector2.ZERO
	var drawer: Control = null

	func _ready() -> void:
		layer = 105
		drawer = Control.new()
		drawer.set_anchors_preset(Control.PRESET_FULL_RECT)
		drawer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		drawer.draw.connect(_on_draw)
		add_child(drawer)

	func _process(delta: float) -> void:
		if ripple_t < 1.0:
			ripple_t = minf(1.0, ripple_t + delta * 2.2)
		if drawer != null:
			drawer.queue_redraw()

	func trigger_click_ripple(pos: Vector2) -> void:
		ripple_pos = pos
		ripple_t = 0.0

	func _on_draw() -> void:
		if drawer == null:
			return
		if ripple_t < 1.0:
			var rad := 10.0 + ripple_t * 38.0
			var alpha := (1.0 - ripple_t) * 0.90
			drawer.draw_arc(ripple_pos, rad, 0.0, TAU, 36, Color(0.06, 0.88, 0.52, alpha), 3.2, true)
			drawer.draw_circle(ripple_pos, 6.0 * (1.0 - ripple_t), Color(0.06, 0.88, 0.52, alpha * 0.55))

		var p := cursor_pos
		var pts := PackedVector2Array([
			p,
			p + Vector2(0, 26),
			p + Vector2(6.5, 19.5),
			p + Vector2(13, 29),
			p + Vector2(17.5, 27),
			p + Vector2(11, 17.5),
			p + Vector2(19.5, 17.5),
		])
		var sh_pts := PackedVector2Array()
		for pt in pts:
			sh_pts.append(pt + Vector2(2, 3))
		drawer.draw_colored_polygon(sh_pts, Color(0, 0, 0, 0.45))
		drawer.draw_colored_polygon(pts, Color(0.98, 0.99, 1.0, 0.98))
		var outline := PackedVector2Array(pts)
		outline.append(pts[0])
		drawer.draw_polyline(outline, Color(0.06, 0.84, 0.50, 0.98), 2.0, true)


class LiveTourRunner extends Node:
	var _sim_time: float = 0.0
	var _timestamps: Dictionary = {}
	var _cursor: CursorOverlay = null
	var _fast: bool = false
	var _meta_path: String = "res://output/promo_walkthrough_assets/tour_timestamps.json"

	func _process(delta: float) -> void:
		_sim_time += delta

	func _input(_event: InputEvent) -> void:
		# Ignore physical user mouse/keyboard input while automated tour is recording
		get_viewport().set_input_as_handled()

	func _wait(sec: float) -> void:
		var t := sec * (0.18 if _fast else 1.0)
		await get_tree().create_timer(maxf(0.12, t)).timeout

	func _mark(key: String) -> void:
		_timestamps[key] = snappedf(_sim_time, 0.01)
		var sc_name: String = str(get_tree().current_scene.name) if get_tree().current_scene != null else "null"
		print("[LiveTour] MARK ", key, " @ ", _timestamps[key], "s (scene=", sc_name, ")")

	func _move_and_click(ctrl: Control, travel_sec: float = 0.50) -> bool:
		if ctrl == null or not is_instance_valid(ctrl):
			return false
		var t_sec := travel_sec * (0.2 if _fast else 1.0)
		var rect := ctrl.get_global_rect()
		var target := rect.position + rect.size * 0.5
		if _cursor != null:
			var start := _cursor.cursor_pos
			var elapsed := 0.0
			while elapsed < t_sec:
				await get_tree().process_frame
				elapsed += get_process_delta_time()
				var u := clampf(elapsed / t_sec, 0.0, 1.0)
				var e := u * u * (3.0 - 2.0 * u)
				_cursor.cursor_pos = start.lerp(target, e)
			_cursor.cursor_pos = target
			_cursor.trigger_click_ripple(target)
		if ctrl is BaseButton:
			ctrl.pressed.emit()
		await _wait(0.25)
		return true

	func _find_btn(node: Node, needle: String, exact: bool = false) -> BaseButton:
		if node is BaseButton and node.is_visible_in_tree():
			var nl := needle.to_lower()
			var nm := node.name.to_lower()
			var txt := str(node.text).strip_edges().to_lower() if "text" in node else ""
			if exact:
				if nm == nl or txt == nl:
					return node
			else:
				if nm == nl or txt == nl or txt.contains(nl) or nm.contains(nl):
					return node
		for c in node.get_children():
			var found := _find_btn(c, needle, exact)
			if found != null:
				return found
		return null

	func _find_all_btns(node: Node, needle: String, out: Array) -> void:
		if node is BaseButton and node.is_visible_in_tree():
			var txt := str(node.text).strip_edges().to_lower() if "text" in node else ""
			if txt.contains(needle.to_lower()):
				out.append(node)
		for c in node.get_children():
			_find_all_btns(c, needle, out)

	func _find_line_edit_named(node: Node, target_name: String) -> LineEdit:
		if node is LineEdit and node.is_visible_in_tree() and node.name.to_lower() == target_name.to_lower():
			return node
		for c in node.get_children():
			var found := _find_line_edit_named(c, target_name)
			if found != null:
				return found
		return null

	func _find_tab_container_with(node: Node, needle: String) -> TabContainer:
		if node is TabContainer and node.is_visible_in_tree():
			var tc := node as TabContainer
			for i in range(tc.get_tab_count()):
				if tc.get_tab_title(i).to_lower().contains(needle.to_lower()):
					return tc
		for c in node.get_children():
			var found := _find_tab_container_with(c, needle)
			if found != null:
				return found
		return null

	func _click_tab(needle: String, fallback_idx: int = -1, travel: float = 0.45) -> bool:
		for _attempt in range(15):
			var cs := get_tree().current_scene
			var tc: TabContainer = null
			if cs != null:
				tc = cs.find_child("TabContainer", true, false) as TabContainer
			if tc == null:
				tc = _find_tab_container_with(get_tree().root, needle)
			if tc != null and tc.get_tab_count() > 0:
				var target_i := -1
				for i in range(tc.get_tab_count()):
					var t_title := tc.get_tab_title(i).to_lower()
					var ctrl := tc.get_tab_control(i)
					var c_name := str(ctrl.name).to_lower() if ctrl != null else ""
					if t_title.contains(needle.to_lower()) or c_name.contains(needle.to_lower()):
						target_i = i
						break
				if target_i == -1 and fallback_idx >= 0 and fallback_idx < tc.get_tab_count():
					target_i = fallback_idx
				if target_i >= 0:
					var r := tc.get_global_rect()
					var tb := tc.get_tab_bar()
					var tab_rect: Rect2 = tb.get_tab_rect(target_i) if tb != null else Rect2(80.0 + target_i * 120.0, 0, 100, 32)
					var base_pos: Vector2 = tb.get_global_rect().position if tb != null else r.position
					var target: Vector2 = base_pos + tab_rect.position + tab_rect.size * 0.5
					if _cursor != null:
						var t_sec := travel * (0.2 if _fast else 1.0)
						var start := _cursor.cursor_pos
						var elapsed := 0.0
						while elapsed < t_sec:
							await get_tree().process_frame
							elapsed += get_process_delta_time()
							var u := clampf(elapsed / t_sec, 0.0, 1.0)
							_cursor.cursor_pos = start.lerp(target, u * u * (3.0 - 2.0 * u))
						_cursor.cursor_pos = target
						_cursor.trigger_click_ripple(target)
					tc.current_tab = target_i
					print("[LiveTour] OK TabContainer[", target_i, "] -> '", tc.get_tab_title(target_i), "'")
					await _wait(0.25)
					return true
			await get_tree().create_timer(0.2).timeout
		print("[LiveTour] WARN: TabContainer tab not found: '", needle, "'")
		return false

	func _click_target(needle: String, exact: bool = false, travel: float = 0.50) -> bool:
		for _attempt in range(15):
			var btn := _find_btn(get_tree().root, needle, exact)
			if btn != null:
				print("[LiveTour] OK Click '", btn.name, "' (", btn.text if "text" in btn else "", ")")
				return await _move_and_click(btn, travel)
			await get_tree().create_timer(0.2).timeout
		print("[LiveTour] WARN: Could not find target '", needle, "' (scene=", get_tree().current_scene.name if get_tree().current_scene != null else "null", ")")
		return false

	func _type_into_search(text: String) -> void:
		var le: LineEdit = null
		for _attempt in range(15):
			le = _find_line_edit_named(get_tree().root, "SearchInput")
			if le != null:
				break
			await get_tree().create_timer(0.2).timeout
		if le == null:
			print("[LiveTour] WARN: SearchInput not found")
			return
		var rect := le.get_global_rect()
		var target := rect.position + Vector2(180, rect.size.y * 0.5)
		if _cursor != null:
			var t_sec := 0.40 * (0.2 if _fast else 1.0)
			var start := _cursor.cursor_pos
			var elapsed := 0.0
			while elapsed < t_sec:
				await get_tree().process_frame
				elapsed += get_process_delta_time()
				var u := clampf(elapsed / t_sec, 0.0, 1.0)
				_cursor.cursor_pos = start.lerp(target, u * u * (3.0 - 2.0 * u))
			_cursor.trigger_click_ripple(target)
		le.text = ""
		le.text_changed.emit("")
		await _wait(0.20)
		var cur := ""
		for ch in text:
			cur += ch
			le.text = cur
			le.caret_column = cur.length()
			le.text_changed.emit(cur)
			await get_tree().create_timer(0.02 if _fast else 0.09).timeout
		print("[LiveTour] OK Typed '", text, "' into SearchInput")

	func _wait_for_scene(substr: String) -> void:
		for _i in range(30):
			var cs := get_tree().current_scene
			if cs != null and (cs.scene_file_path.to_lower().contains(substr.to_lower()) or cs.name.to_lower().contains(substr.to_lower())):
				return
			await get_tree().create_timer(0.2).timeout

	func start_tour() -> void:
		for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
			if arg == "--fast":
				_fast = true

		var wd := get_tree().create_timer(360.0)
		wd.timeout.connect(func():
			printerr("[LiveTour] Safety timeout reached, quitting.")
			get_tree().quit(0)
		)

		_cursor = CursorOverlay.new()
		get_tree().root.add_child(_cursor)

		# 1. Start on Main Menu
		SceneManager.change_scene("res://UI/MainMenu/main_menu.tscn")
		await _wait_for_scene("main_menu")
		await _wait(1.2)
		_mark("tour_start")
		await _wait(4.5)

		# === STEP 1: CAREER MODE ===
		await _click_target("CareerButton", true, 0.55)
		await _wait_for_scene("career_hub")
		await _wait(1.0)
		_mark("career_start")
		await _wait(4.6)

		_mark("career_standings")
		await _click_target("Tab_Schedule", true, 0.45)
		await _wait(3.5)

		_mark("career_rivals")
		await _click_target("Tab_Rivals", true, 0.45)
		await _wait(3.5)

		_mark("career_caddie")
		await _click_target("Tab_CaddieLab", true, 0.45)
		await _wait(3.2)

		_mark("career_legacy")
		await _click_target("Tab_Legacy", true, 0.45)
		await _wait(3.5)

		# Return to Main Menu
		await _click_target("BackToMainMenuButton", true, 0.50)
		await _wait_for_scene("main_menu")
		await _wait(0.8)

		# === STEP 2: COURSES — OFFLINE CACHED & ONLINE OSM ===
		await _click_target("CoursesButton", true, 0.55)
		await _wait_for_scene("course_play_setup")
		await _wait(1.0)
		_mark("courses_start")
		await _wait(4.6)

		# Open OSM World Downloader
		await _click_target("DownloadCourseButton", true, 0.50)
		await _wait(1.4)
		_mark("osm_cached")
		await _wait(4.6)

		# Live type offline cached search ("Lake Breeze")
		_mark("osm_search_cached")
		await _type_into_search("Lake Breeze")
		await _wait(3.2)

		# Live type online search ("Whistling")
		_mark("osm_search_online")
		await _type_into_search("Whistling")
		await _wait(3.4)

		# Close OSM Downloader & return to Main Menu
		await _click_target("CancelButton", true, 0.45)
		await _wait(0.6)
		await _click_target("Main Menu", false, 0.50)
		await _wait_for_scene("main_menu")
		await _wait(0.8)

		# === STEP 3: ONLINE MULTIPLAYER ===
		await _click_target("MultiplayerButton", true, 0.55)
		await _wait_for_scene("multiplayer_menu")
		await _wait(1.0)
		_mark("multiplayer_start")
		await _wait(5.0)

		_mark("multiplayer_join")
		await _click_target("TabJoinCodeButton", true, 0.45)
		await _wait(3.6)

		await _click_target("TabBrowserButton", true, 0.45)
		await _wait(2.4)

		await _click_target("Tournaments", false, 0.45)
		await _wait(2.4)

		await _click_target("BackButton", true, 0.50)
		await _wait_for_scene("main_menu")
		await _wait(0.8)

		# === STEP 4: PLAYER PROFILE, SHOT HISTORY & ACHIEVEMENTS ===
		await _click_target("PlayersButton", true, 0.55)
		await _wait_for_scene("players_menu")
		await _wait(1.2)
		var pm := get_tree().current_scene
		if pm != null and pm.has_method("_select_player"):
			var sp := str(pm.get("selected_player_name"))
			if sp.is_empty():
				pm.call("_select_player", "mike")
				await _wait(0.5)
		_mark("profile_start")
		await _wait(5.2)

		_mark("profile_clubs")
		await _click_tab("Club Distances", 1, 0.45)
		await _wait(4.8)

		_mark("profile_clubs_expand")
		await _click_target("Expand", false, 0.50)
		await _wait(4.6)

		_mark("profile_trends")
		await _click_tab("Swing Recommendations", 4, 0.45)
		await _wait(3.0)
		await _click_tab("Improvement Trends", 5, 0.45)
		await _wait(3.8)

		_mark("achievements_start")
		await _click_tab("Achievements", 3, 0.45)
		await _wait(6.0)

		await _click_target("Main Menu", false, 0.50)
		await _wait_for_scene("main_menu")
		await _wait(0.8)

		# === SESSION ARCHIVE / SHOT HISTORY ===
		await _click_target("HistoryButton", true, 0.55)
		await _wait_for_scene("history_menu")
		await _wait(1.0)
		_mark("history_start")
		await _wait(7.0)

		await _click_target("Main Menu", false, 0.50)
		await _wait_for_scene("main_menu")
		await _wait(0.8)

		# === STEP 5B: GLOBAL LEADERBOARDS ===
		await _click_target("LeaderboardsButton", true, 0.55)
		await _wait_for_scene("leaderboards_menu")
		await _wait(1.2)
		_mark("leaderboards_start")
		await _wait(4.2)

		await _click_target("Longest Putt", false, 0.40)
		await _wait(2.4)
		await _click_target("Lowest Score (18H)", false, 0.40)
		await _wait(2.4)
		await _click_target("Most Achievements", false, 0.40)
		await _wait(2.6)

		await _click_target("Main Menu", false, 0.50)
		await _wait_for_scene("main_menu")
		await _wait(0.8)

		# === STEP 6: ARCADE MINI-GAMES + LIVE 3D SHOT ===
		await _click_target("MiniGamesButton", true, 0.55)
		await _wait_for_scene("minigames_menu")
		await _wait(1.0)
		_mark("minigames_start")
		await _wait(4.8)

		# Click PLAY CHALLENGE on Loft Control (3rd card)
		var play_btns: Array = []
		_find_all_btns(get_tree().root, "PLAY CHALLENGE", play_btns)
		if play_btns.size() >= 3:
			print("[LiveTour] OK Clicking Loft Control PLAY CHALLENGE")
			await _move_and_click(play_btns[2], 0.55)
		elif play_btns.size() > 0:
			await _move_and_click(play_btns[0], 0.55)

		await _wait_for_scene("loft_control")
		await _wait(1.8)
		_mark("minigames_live")
		if _cursor != null:
			_cursor.visible = false
		await _wait(1.0)

		# Fire a REAL crisp wedge shot at the 3x3 glass wall!
		_mark("minigames_shot")
		var lm = get_node_or_null("/root/LaunchMonitorManager")
		if lm != null and lm.has_signal("hit_ball"):
			lm.hit_ball.emit({
				"Speed": 88.0,
				"VLA": 24.0,
				"HLA": 0.0,
				"BackSpin": 7200.0,
				"SideSpin": 0.0,
				"TotalSpin": 7200.0,
				"SpinAxis": 0.0,
				"ShotType": "iron"
			})
		await _wait(6.8)
		_mark("tour_end")

		if not _fast:
			var mf := FileAccess.open(ProjectSettings.globalize_path(_meta_path), FileAccess.WRITE)
			if mf != null:
				mf.store_string(JSON.stringify(_timestamps, "  "))
				mf.close()
		print("[LiveTour] COMPLETE! Total sim_time=", _sim_time)
		get_tree().quit(0)


func _ready() -> void:
	var runner := LiveTourRunner.new()
	runner.name = "LiveTourPersistentRunner"
	get_tree().root.call_deferred("add_child", runner)
	runner.call_deferred("start_tour")
