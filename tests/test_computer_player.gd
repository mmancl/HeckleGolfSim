extends SceneTree

const ComputerPlayerAI = preload("res://Utils/computer_player_ai.gd")

var _tested := false

func _process(_delta: float) -> bool:
	if _tested:
		return false
	_tested = true

	print("\n=======================================================")
	print("STARTING TEST: Computer Player AI, Manager & Setup UI")
	print("=======================================================")

	_test_naming_and_skills()
	_test_full_swing_generation()
	_test_chip_and_putt_generation()
	_test_multiplayer_manager_integration()
	_test_setup_ui_computer_selection()

	print("ALL COMPUTER PLAYER TESTS PASSED!")
	quit(0)
	return true


func _test_naming_and_skills() -> void:
	assert(ComputerPlayerAI.get_next_computer_name([]) == "Computer", "First computer should be named Computer")
	assert(ComputerPlayerAI.get_next_computer_name([{"name": "Computer"}]) == "Computer 2", "Second computer should be Computer 2")
	assert(ComputerPlayerAI.get_next_computer_name([{"name": "Computer"}, {"name": "Computer 2"}]) == "Computer 3", "Third computer should be Computer 3")
	assert(ComputerPlayerAI.normalize_skill_level("beginner") == ComputerPlayerAI.SKILL_HIGH_HANDICAP)
	assert(ComputerPlayerAI.normalize_skill_level("tour_pro") == ComputerPlayerAI.SKILL_TOUR_PRO)
	assert(ComputerPlayerAI.get_skill_label("scratch") == "Scratch")
	print("  PASS: Naming and skill level helpers.")


func _test_full_swing_generation() -> void:
	var rng_beg := RandomNumberGenerator.new()
	rng_beg.seed = 42
	var rng_pro := RandomNumberGenerator.new()
	rng_pro.seed = 42

	var beg_speed_sum := 0.0
	var pro_speed_sum := 0.0
	var beg_hla_abs_sum := 0.0
	var pro_hla_abs_sum := 0.0
	var samples := 60

	for i in range(samples):
		var s_beg := ComputerPlayerAI.generate_shot_data({
			"ball_pos": Vector3(0, 0, 0),
			"target_pos": Vector3(260, 0, 0),
			"pin_pos": Vector3(360, 0, 0),
			"club": "Dr",
			"lie_type": "teebox",
			"skill_level": ComputerPlayerAI.SKILL_HIGH_HANDICAP,
			"rng": rng_beg,
		})
		var s_pro := ComputerPlayerAI.generate_shot_data({
			"ball_pos": Vector3(0, 0, 0),
			"target_pos": Vector3(260, 0, 0),
			"pin_pos": Vector3(360, 0, 0),
			"club": "Dr",
			"lie_type": "teebox",
			"skill_level": ComputerPlayerAI.SKILL_TOUR_PRO,
			"rng": rng_pro,
		})
		assert(bool(s_beg.get("IsComputerShot", false)), "Beginner shot must be flagged IsComputerShot")
		assert(bool(s_pro.get("IsComputerShot", false)), "Pro shot must be flagged IsComputerShot")
		assert(float(s_beg["BallSpeed"]) >= 35.0 and float(s_beg["BallSpeed"]) <= 185.0, "Valid driver speed range")
		assert(float(s_pro["VLA"]) >= 7.5 and float(s_pro["VLA"]) <= 42.0, "Valid driver VLA range")
		assert(float(s_pro["TotalSpin"]) >= 1500.0, "Valid driver spin")
		beg_speed_sum += float(s_beg["BallSpeed"])
		pro_speed_sum += float(s_pro["BallSpeed"])
		beg_hla_abs_sum += absf(float(s_beg["HLA"]))
		pro_hla_abs_sum += absf(float(s_pro["HLA"]))

	assert(pro_speed_sum > beg_speed_sum, "Tour Pro should average higher ball speed than Beginner")
	assert(pro_hla_abs_sum < beg_hla_abs_sum, "Tour Pro should have tighter HLA dispersion than Beginner")
	print("  PASS: Full-swing shot generation and skill dispersion scaling.")


func _test_chip_and_putt_generation() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	var chip := ComputerPlayerAI.generate_shot_data({
		"ball_pos": Vector3(0, 0, 0),
		"target_pos": Vector3(22, 0, 0),
		"pin_pos": Vector3(22, 0, 0),
		"club": "Sw",
		"lie_type": "rough",
		"skill_level": ComputerPlayerAI.SKILL_SCRATCH,
		"shot_reduction": 0.15,
		"rng": rng,
	})
	assert(float(chip["BallSpeed"]) >= 14.0 and float(chip["BallSpeed"]) <= 82.0, "Chip speed in valid range")
	assert(float(chip["VLA"]) >= 16.0, "Chip VLA should be lofted")

	# Putts: uphill vs flat, rain vs dry (use tour_pro + fixed seeds for deterministic comparison)
	var rng_flat := RandomNumberGenerator.new()
	rng_flat.seed = 777
	var putt_flat := ComputerPlayerAI.generate_shot_data({
		"ball_pos": Vector3(0, 0, 0),
		"pin_pos": Vector3(5.0, 0.0, 0),
		"club": "Pt",
		"lie_type": "green",
		"is_putt": true,
		"effective_green_speed": 5.0,
		"is_rain": false,
		"skill_level": ComputerPlayerAI.SKILL_TOUR_PRO,
		"rng": rng_flat,
	})
	var rng_up := RandomNumberGenerator.new()
	rng_up.seed = 777
	var putt_up := ComputerPlayerAI.generate_shot_data({
		"ball_pos": Vector3(0, 0, 0),
		"pin_pos": Vector3(5.0, 0.35, 0),
		"club": "Pt",
		"lie_type": "green",
		"is_putt": true,
		"effective_green_speed": 5.0,
		"is_rain": false,
		"skill_level": ComputerPlayerAI.SKILL_TOUR_PRO,
		"rng": rng_up,
	})
	var rng_rain := RandomNumberGenerator.new()
	rng_rain.seed = 777
	var putt_rain := ComputerPlayerAI.generate_shot_data({
		"ball_pos": Vector3(0, 0, 0),
		"pin_pos": Vector3(5.0, 0.0, 0),
		"club": "Pt",
		"lie_type": "green",
		"is_putt": true,
		"effective_green_speed": 5.0,
		"is_rain": true,
		"skill_level": ComputerPlayerAI.SKILL_TOUR_PRO,
		"rng": rng_rain,
	})
	assert(putt_flat["Club"] == "Pt", "Putt club should be Pt")
	assert(float(putt_up["BallSpeed"]) > float(putt_flat["BallSpeed"]), "Uphill putt should have higher ball speed")
	assert(float(putt_rain["BallSpeed"]) > float(putt_flat["BallSpeed"]), "Rain putt should have higher ball speed")
	print("  PASS: Chip and putt shot generation (elevation and rain aware).")


func _test_multiplayer_manager_integration() -> void:
	var mp = root.get_node_or_null("MultiplayerManager")
	assert(mp != null, "MultiplayerManager autoload must exist")

	var mock_config := {
		"Title": "Unit Test Course",
		"Hole Info": {
			"Hole 1": {
				"Name": "Hole 1",
				"Par": 4,
				"Hole Location": [300.0, 0.0],
				"Tee Boxes": { "Blue": [0.0, 0.0] }
			}
		}
	}
	var comp_test_name := "Computer_UnitTest_Unique"
	mp.setup_game(
		[
			{"name": "HumanTester", "tee": "Blue", "is_computer": false},
			{"name": comp_test_name, "tee": "Blue", "is_computer": true, "skill_level": "scratch"},
		],
		mock_config
	)
	assert(mp.players.size() == 2, "Should have 2 players")
	assert(not bool(mp.players[0].get("is_computer", false)), "Player 0 should be human")
	assert(bool(mp.players[1].get("is_computer", false)), "Player 1 should be computer")
	assert(mp.players[1].get("skill_level", "") == "scratch", "Computer skill level preserved")

	mp.active_player_index = 0
	assert(not mp.is_active_player_computer(), "Active player 0 should not be computer")
	mp.active_player_index = 1
	assert(mp.is_active_player_computer(), "Active player 1 should be computer")

	# Verify computer was NOT registered as a human player profile
	var reg: Dictionary = mp.get_registered_player(comp_test_name)
	assert(reg.is_empty(), "Computer player should not be registered in persistent human profiles")

	# Verify serialization round-trip
	var ser: Array = mp._serialize_players(mp.players)
	var deser: Array = mp._deserialize_players(ser)
	assert(deser.size() == 2, "Deserialized player count must match")
	assert(bool(deser[1].get("is_computer", false)), "is_computer must survive serialization")
	assert(deser[1].get("skill_level", "") == "scratch", "skill_level must survive serialization")

	# Verify history keys exclude computer players
	var keys: Array[String] = mp._extract_history_player_keys({"players": ser})
	assert(keys.has("humantester"), "Human player key should be present")
	assert(not keys.has(comp_test_name.to_lower()), "Computer player key should be excluded")
	print("  PASS: MultiplayerManager integration, persistence, and profile isolation.")


func _test_setup_ui_computer_selection() -> void:
	var scene = load("res://Courses/CoursePlay/course_play_setup.tscn")
	assert(scene != null, "course_play_setup.tscn must load")
	var instance = scene.instantiate()
	assert(instance != null, "course_play_setup must instantiate")
	root.add_child(instance)

	var skill_opt: OptionButton = instance.find_child("ComputerSkillOpt", true, false) as OptionButton
	assert(skill_opt != null, "ComputerSkillOpt dropdown must exist in CoursePlaySetup")
	assert(skill_opt.item_count == 4, "ComputerSkillOpt should have 4 difficulty levels")

	var initial_count: int = instance.players_to_add.size()
	instance._add_player_ui("Computer", "Blue", true, "tour_pro")
	assert(instance.players_to_add.size() == initial_count + 1, "Adding Computer should append to players_to_add")
	var added: Dictionary = instance.players_to_add[instance.players_to_add.size() - 1]
	assert(bool(added.get("is_computer", false)), "Added Computer entry must have is_computer=true")
	assert(added.get("skill_level", "") == "tour_pro", "Added Computer entry must preserve skill_level")

	var row_skill_opt: OptionButton = instance.player_list_vbox.find_child("SkillOpt", true, false) as OptionButton
	assert(row_skill_opt != null, "Computer player row must expose inline SkillOpt dropdown")
	instance.queue_free()
	print("  PASS: CoursePlaySetup UI computer selection and difficulty controls.")
