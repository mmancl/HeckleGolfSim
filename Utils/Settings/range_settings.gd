class_name RangeSettings
extends SettingCollector

var range_units := Setting.new(PhysicsEnums.Units.IMPERIAL)
var camera_follow_mode := Setting.new(true)
var shot_replay_follow := Setting.new(false)
var shot_injector_enabled := Setting.new(false)
var auto_ball_reset := Setting.new(false)
var ball_reset_timer := Setting.new(1.5, 0.0, 15.0)
var temperature := Setting.new(75, -40, 120)
var altitude := Setting.new(0.0, -1000.0, 10000.0)
var surface_type := Setting.new(PhysicsEnums.SurfaceType.FAIRWAY)
var shot_tracer_count := Setting.new(10, 0, 10)
var ball_type := Setting.new(0)
var camera_height := Setting.new(1.35, 0.5, 10.0)
var camera_distance := Setting.new(3.6, 1.0, 30.0)
var camera_fov := Setting.new(55.0, 1.0, 90.0)
var camera_far := Setting.new(1000.0, 100.0, 1000.0)
var ball_visual_scale := Setting.new(1.35, 1.0, 2.5)
var dof_enabled := Setting.new(false)
var dof_blur_amount := Setting.new(0.03, 0.0, 0.3)
var vignette_enabled := Setting.new(false)
var vignette_intensity := Setting.new(1.5, 0.0, 3.0)
var gimme_range_1_enabled := Setting.new(true)
var gimme_range_1_distance := Setting.new(4.0, 1.0, 100.0)
var gimme_range_2_enabled := Setting.new(false)
var gimme_range_2_distance := Setting.new(10.0, 1.0, 100.0)
var gimme_range_3_enabled := Setting.new(false)
var gimme_range_3_distance := Setting.new(30.0, 1.0, 100.0)
var custom_next_player := Setting.new(true)
var turn_order_mode := Setting.new("Stay Up")
var golf_clap_enabled := Setting.new(true)
var ambient_sound_enabled := Setting.new(true)
var menu_music_enabled := Setting.new(true)
var minigame_music_enabled := Setting.new(true)
var green_speed := Setting.new(10.0, 5.0, 16.0)
var random_pin_enabled := Setting.new(true)
var phone_cam_url := Setting.new("")
var use_phone_stream := Setting.new(false)
var tension_effects_enabled := Setting.new(true)
var shot_analysis_enabled := Setting.new(false)
var ball_rollout_enabled := Setting.new(true)
var computed_stats_enabled := Setting.new(false)
var displayed_stats := Setting.new(StatDefinitions.DEFAULT_ENABLED_STAT_IDS.duplicate())
var foam_ball_boost_enabled := Setting.new(false)
var foam_ball_boost_percent := Setting.new(20.0, 0.0, 100.0)
var power_calibration_percent := Setting.new(0.0, -10.0, 10.0)
var tcp_server_ip := Setting.new("0.0.0.0")
var tcp_server_port := Setting.new(49152, 1, 65535)
var launch_monitor_tab := Setting.new(0, 0, 3)
var fsx_csv_path := Setting.new("")
var fsx_poll_interval := Setting.new(0.25, 0.05, 2.0)
var gspro_selected_device := Setting.new("mlm2pro")
var graphics_quality := Setting.new(MobilePerformance.get_default_graphics_quality())
var fsr_mode := Setting.new("Off (4x MSAA)")
var fsr_sharpness := Setting.new(0.32, 0.0, 2.0)
var projector_mode_enabled := Setting.new(false)
var projector_black_lift := Setting.new(0.0, 0.0, 0.20)
var projector_gamma := Setting.new(1.0, 0.75, 1.45)
var projector_contrast := Setting.new(1.0, 0.85, 1.30)
var ultra_sdfgi_enabled := Setting.new(false)
var ultra_volumetric_clouds_enabled := Setting.new(true)
var ultra_planar_water_enabled := Setting.new(true)
var ultra_grass_density := Setting.new("High (Full)")
var ultra_contact_shadows_enabled := Setting.new(true)
var ultra_voxel_gi_enabled := Setting.new(true)
var ultra_adaptive_density_enabled := Setting.new(false)
var ultra_tree_tier := Setting.new("Classic (v3)")
var ultra_turf_sand_tier := Setting.new("Hyperreal (v2)")
var ultra_ambient_life_enabled := Setting.new(true)
var range_covered_bay_enabled := Setting.new(false)
var wind_enabled := Setting.new(false)
var wind_speed := Setting.new(10.0, 0.0, 35.0)
var tee_shot_view_enabled := Setting.new(false)
var tee_shot_view_detached := Setting.new(false)
var tee_shot_window_position_x := Setting.new(-1)
var tee_shot_window_position_y := Setting.new(-1)
var tee_shot_window_width := Setting.new(480)
var tee_shot_window_height := Setting.new(640)
var replay_window_detached := Setting.new(false)
var replay_window_position_x := Setting.new(-1)
var replay_window_position_y := Setting.new(-1)
var replay_window_width := Setting.new(1100)
var replay_window_height := Setting.new(750)
var putting_camera_enabled := Setting.new(false)
var putting_camera_fps := Setting.new(30, 15, 120)
var putting_camera_fps_mode := Setting.new("Auto")
var putting_camera_rotation := Setting.new(0)
var putting_camera_circle_x := Setting.new(0.5, 0.15, 0.85)
var putting_ball_color_hsv := Setting.new("")
var putting_ball_color_tolerance := Setting.new(30.0, 10.0, 90.0)
var putting_bg_color_hsv := Setting.new("")
var putting_min_speed_mph := Setting.new(1.5, 0.5, 5.0)
var putting_max_speed_mph := Setting.new(20.0, 10.0, 30.0)
var putting_mishit_filter_enabled := Setting.new(true)
var putting_speed_calibration := Setting.new(1.0, 0.4, 2.0)
var windowed_fullscreen := Setting.new(true)
var shot_curve_sensitivity := Setting.new(1.0, 0.0, 2.0)
var physics_air_resistance := Setting.new(1.0, 0.5, 2.0)
var physics_lift_scale := Setting.new(1.0, 0.5, 2.0)
var physics_fairway_resistance := Setting.new(1.0, 0.25, 2.5)
var physics_rough_resistance := Setting.new(1.0, 0.25, 2.5)
var physics_green_resistance := Setting.new(1.0, 0.25, 2.5)
var physics_bunker_resistance := Setting.new(1.0, 0.25, 2.5)
var physics_spinback_scale := Setting.new(1.0, 0.0, 2.5)
var physics_bounce_scale := Setting.new(1.0, 0.5, 1.5)
var physics_slope_scale := Setting.new(1.0, 0.0, 2.5)
var physics_foliage_damping := Setting.new(1.0, 0.0, 2.5)
var debug_show_suspense_cone := Setting.new(false)
var debug_show_hit_distance := Setting.new(false)
var debug_bypass_osm_limit := Setting.new(false)
var screen_offset_enabled := Setting.new(false)
var screen_offset_value := Setting.new(0.0, -1.0, 1.0)
var screen_offset_putter_value := Setting.new(0.0, -1.0, 1.0)
var debug_logging_enabled := Setting.new(OS.get_name() in ["iOS", "Android"])
var debug_log_path := Setting.new("user://debug.log")
var track_club_averages := Setting.new(true)
var auto_aim_putt_enabled := Setting.new(false)
var hole_flyover_enabled := Setting.new(true)
var has_completed_ftue_setup := Setting.new(false)
var demo_mode_enabled := Setting.new(false)
var has_seen_controls_hint := Setting.new(false)
var developer_mode_enabled := Setting.new(false)

func _init():
	init({
		"range_units": range_units,
		"camera_follow_mode": camera_follow_mode,
		"shot_replay_follow": shot_replay_follow,
		"shot_injector_enabled": shot_injector_enabled,
		"auto_ball_reset": auto_ball_reset,
		"ball_reset_timer": ball_reset_timer,
		"temperature": temperature,
		"altitude": altitude,
		"surface_type": surface_type,
		"shot_tracer_count": shot_tracer_count,
		"ball_type": ball_type,
		"camera_height": camera_height,
		"camera_distance": camera_distance,
		"camera_fov": camera_fov,
		"camera_far": camera_far,
		"ball_visual_scale": ball_visual_scale,
		"dof_enabled": dof_enabled,
		"dof_blur_amount": dof_blur_amount,
		"vignette_enabled": vignette_enabled,
		"vignette_intensity": vignette_intensity,
		"gimme_range_1_enabled": gimme_range_1_enabled,
		"gimme_range_1_distance": gimme_range_1_distance,
		"gimme_range_2_enabled": gimme_range_2_enabled,
		"gimme_range_2_distance": gimme_range_2_distance,
		"gimme_range_3_enabled": gimme_range_3_enabled,
		"gimme_range_3_distance": gimme_range_3_distance,
		"custom_next_player": custom_next_player,
		"turn_order_mode": turn_order_mode,
		"golf_clap_enabled": golf_clap_enabled,
		"ambient_sound_enabled": ambient_sound_enabled,
		"menu_music_enabled": menu_music_enabled,
		"minigame_music_enabled": minigame_music_enabled,
		"green_speed": green_speed,
		"random_pin_enabled": random_pin_enabled,
		"phone_cam_url": phone_cam_url,
		"use_phone_stream": use_phone_stream,
		"tension_effects_enabled": tension_effects_enabled,
		"shot_analysis_enabled": shot_analysis_enabled,
		"ball_rollout_enabled": ball_rollout_enabled,
		"computed_stats_enabled": computed_stats_enabled,
		"displayed_stats": displayed_stats,
		"foam_ball_boost_enabled": foam_ball_boost_enabled,
		"foam_ball_boost_percent": foam_ball_boost_percent,
		"power_calibration_percent": power_calibration_percent,
		"tcp_server_ip": tcp_server_ip,
		"tcp_server_port": tcp_server_port,
		"launch_monitor_tab": launch_monitor_tab,
		"fsx_csv_path": fsx_csv_path,
		"fsx_poll_interval": fsx_poll_interval,
		"gspro_selected_device": gspro_selected_device,
		"graphics_quality": graphics_quality,
		"fsr_mode": fsr_mode,
		"fsr_sharpness": fsr_sharpness,
		"projector_mode_enabled": projector_mode_enabled,
		"projector_black_lift": projector_black_lift,
		"projector_gamma": projector_gamma,
		"projector_contrast": projector_contrast,
		"ultra_sdfgi_enabled": ultra_sdfgi_enabled,
		"ultra_volumetric_clouds_enabled": ultra_volumetric_clouds_enabled,
		"ultra_planar_water_enabled": ultra_planar_water_enabled,
		"ultra_grass_density": ultra_grass_density,
		"ultra_contact_shadows_enabled": ultra_contact_shadows_enabled,
		"ultra_voxel_gi_enabled": ultra_voxel_gi_enabled,
		"ultra_adaptive_density_enabled": ultra_adaptive_density_enabled,
		"ultra_tree_tier": ultra_tree_tier,
		"ultra_turf_sand_tier": ultra_turf_sand_tier,
		"ultra_ambient_life_enabled": ultra_ambient_life_enabled,
		"range_covered_bay_enabled": range_covered_bay_enabled,
		"wind_enabled": wind_enabled,
		"wind_speed": wind_speed,
		"tee_shot_view_enabled": tee_shot_view_enabled,
		"tee_shot_view_detached": tee_shot_view_detached,
		"tee_shot_window_position_x": tee_shot_window_position_x,
		"tee_shot_window_position_y": tee_shot_window_position_y,
		"tee_shot_window_width": tee_shot_window_width,
		"tee_shot_window_height": tee_shot_window_height,
		"replay_window_detached": replay_window_detached,
		"replay_window_position_x": replay_window_position_x,
		"replay_window_position_y": replay_window_position_y,
		"replay_window_width": replay_window_width,
		"replay_window_height": replay_window_height,
		"putting_camera_enabled": putting_camera_enabled,
		"putting_camera_fps": putting_camera_fps,
		"putting_camera_fps_mode": putting_camera_fps_mode,
		"putting_camera_rotation": putting_camera_rotation,
		"putting_camera_circle_x": putting_camera_circle_x,
		"putting_ball_color_hsv": putting_ball_color_hsv,
		"putting_ball_color_tolerance": putting_ball_color_tolerance,
		"putting_bg_color_hsv": putting_bg_color_hsv,
		"putting_min_speed_mph": putting_min_speed_mph,
		"putting_max_speed_mph": putting_max_speed_mph,
		"putting_mishit_filter_enabled": putting_mishit_filter_enabled,
		"putting_speed_calibration": putting_speed_calibration,
		"windowed_fullscreen": windowed_fullscreen,
		"shot_curve_sensitivity": shot_curve_sensitivity,
		"physics_air_resistance": physics_air_resistance,
		"physics_lift_scale": physics_lift_scale,
		"physics_fairway_resistance": physics_fairway_resistance,
		"physics_rough_resistance": physics_rough_resistance,
		"physics_green_resistance": physics_green_resistance,
		"physics_bunker_resistance": physics_bunker_resistance,
		"physics_spinback_scale": physics_spinback_scale,
		"physics_bounce_scale": physics_bounce_scale,
		"physics_slope_scale": physics_slope_scale,
		"physics_foliage_damping": physics_foliage_damping,
		"debug_show_suspense_cone": debug_show_suspense_cone,
		"debug_show_hit_distance": debug_show_hit_distance,
		"debug_bypass_osm_limit": debug_bypass_osm_limit,
		"screen_offset_enabled": screen_offset_enabled,
		"screen_offset_value": screen_offset_value,
		"screen_offset_putter_value": screen_offset_putter_value,
		"debug_logging_enabled": debug_logging_enabled,
		"debug_log_path": debug_log_path,
		"track_club_averages": track_club_averages,
		"auto_aim_putt_enabled": auto_aim_putt_enabled,
		"hole_flyover_enabled": hole_flyover_enabled,
		"has_completed_ftue_setup": has_completed_ftue_setup,
		"demo_mode_enabled": demo_mode_enabled,
		"has_seen_controls_hint": has_seen_controls_hint,
		"developer_mode_enabled": developer_mode_enabled,
	})


const PHYSICS_SETTING_KEYS: Array[String] = [
	"physics_air_resistance",
	"physics_lift_scale",
	"shot_curve_sensitivity",
	"physics_fairway_resistance",
	"physics_rough_resistance",
	"physics_green_resistance",
	"physics_bunker_resistance",
	"physics_spinback_scale",
	"physics_bounce_scale",
	"physics_slope_scale",
	"physics_foliage_damping",
	"green_speed",
	"surface_type",
	"ball_type",
	"ball_rollout_enabled",
	"temperature",
	"altitude",
	"wind_enabled",
	"wind_speed",
	"power_calibration_percent",
	"foam_ball_boost_enabled",
	"foam_ball_boost_percent",
]


func reset_physics_defaults() -> void:
	_block_events = true
	for key in PHYSICS_SETTING_KEYS:
		if settings.has(key):
			settings[key].reset_default()
	_block_events = false
	emit_signal("settings_changed")

