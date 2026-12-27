extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")
const _UITabPills = preload("res://UI/Components/ui_tab_pills.gd")
const _UIToast = preload("res://UI/Components/ui_toast.gd")
const _UltraPackManager = preload("res://Utils/DLC/ultra_pack_manager.gd")

signal toggle_settings_requested
signal close_settings_requested
signal manage_players_requested

var reset_spin_box : SpinBox = null
var temperature_spin_box : SpinBox = null
var altitude_spin_box : SpinBox = null
var surface_option : OptionButton = null
var ball_type_option : OptionButton = null
var tracer_count_spin_box : SpinBox = null
var square_enabled_button : CheckButton = null
var square_device_type_option : OptionButton = null
var square_device_option : OptionButton = null
var square_scan_button : Button = null
var square_connect_button : Button = null
var square_disconnect_button : Button = null
var square_ready_button : Button = null
var garmin_calibrate_button : Button = null
var square_status_label : Label = null
var square_battery_label : Label = null
var square_firmware_label : Label = null
var square_club_option : OptionButton = null
var square_handedness_option : OptionButton = null
var temperature_unit_label : Label = null
var altitude_unit_label : Label = null
var _stats_count_label : Label = null
var _stat_limit_modal : Control = null
var _stat_check_buttons : Dictionary = {}
var _stat_check_button_list : Array[CheckButton] = []
var _is_internal_stats_sync : bool = false
var _key_buttons_by_action : Dictionary = {}
var _joy_buttons_by_action : Dictionary = {}
var _rebind_modal : Control = null
var _rebind_conflict_modal : Control = null
var _rebind_action_name : String = ""
var _rebind_mode : String = "key"
var _controller_status_label : Label = null
var _last_applied_graphics_quality: String = ""
var _graphics_quality_changed: bool = false
var _graphics_quality_option_btn: OptionButton = null
var _fsr_mode_option_btn: OptionButton = null
var _ultra_pack_status_label: Label = null
var _display_calibration_changed: bool = false
var _graphics_hw_hint_label: Label = null
var _graphics_hw_guide_panel: PanelContainer = null
var _wind_slider : HSlider = null
var _wind_slider_lbl : Label = null
var _fullscreen_check : CheckButton = null
var _units_label : Label = null
var _physics_ui_sync_callbacks : Array[Callable] = []
var _toggle_setting_sync_callbacks : Array[Callable] = []
var _physics_reset_status_lbl : Label = null
var _sidebar_overlay : Control = null
var _sidebar_rail : PanelContainer = null
var _sidebar_buttons : Array[Button] = []
var _mobile_pills_scroll : ScrollContainer = null
var _mobile_pills : _UITabPills = null
var _focus_hint_panel : PanelContainer = null
var _focus_hint_label : Label = null
var _category_defs : Array[Dictionary] = [
	{"id": "0", "tab_name": "Gameplay", "label": "Gameplay & Assists", "icon": "golf_ball"},
	{"id": "1", "tab_name": "Stats", "label": "Units, HUD & Telemetry", "icon": "chart_bars"},
	{"id": "2", "tab_name": "Camera", "label": "Graphics & Projector", "icon": "eye"},
	{"id": "3", "tab_name": "LaunchMonitor", "label": "Launch Monitor & Hardware", "icon": "radar_wifi"},
	{"id": "4", "tab_name": "Announcer", "label": "Audio & Commentary", "icon": "volume_on"},
	{"id": "5", "tab_name": "Physics", "label": "Ball & Course Physics", "icon": "sliders"},
	{"id": "6", "tab_name": "Keybindings", "label": "Controls & Keybindings", "icon": "play_triangle"},
	{"id": "7", "tab_name": "DeveloperDebug", "label": "Developer & Diagnostics", "icon": "settings"},
]

const SQUARE_UI_LOG_PREFIX := "[SquareUI]"
const SQUARE_CLUBS := {
	"Driver": "0104",
	"Putter": "0107",
	"3 Wood": "0305",
	"5 Wood": "0505",
	"7 Wood": "0705",
	"4 Iron": "0406",
	"5 Iron": "0506",
	"6 Iron": "0606",
	"7 Iron": "0706",
	"8 Iron": "0806",
	"9 Iron": "0906",
	"PW": "0a06",
	"LW": "0b06",
	"SW": "0c06"
}

const SETTING_TOOLTIPS := {
	# Gameplay
	"range_units": "Switch displayed distances, speeds, temperature, and elevation between Imperial (yd, mph, F, ft) and Metric (m, km/h, C, m).",
	"auto_ball_reset": "Automatically tee up the next ball after your shot finishes rolling.",
	"ball_reset_timer": "Delay after the ball stops rolling before resetting the ball or switching to the next player's shot.",
	"shot_tracer_count": "Number of recent shot flight tracer lines kept visible on the driving range.",
	"temperature": "Ambient air temperature used for air density and carry distance calculations.",
	"altitude": "Course elevation above sea level; higher altitude reduces air density and increases carry distance.",
	"surface_type": "Default turf surface firmness and friction for driving range shots.",
	"ball_type": "Golf ball physics profile affecting spin, launch compression, and distance.",
	"gimme_range_1_enabled": "Show the inner Gimme +1 auto-putt circle around the hole.",
	"gimme_range_2_enabled": "Show the middle Gimme +2 auto-putt circle around the hole.",
	"gimme_range_3_enabled": "Show the outer Gimme +3 auto-putt circle around the hole.",
	"gimme_range_1_distance": "Maximum distance from the pin that counts as a +1 stroke gimme.",
	"gimme_range_2_distance": "Maximum distance from the pin that counts as a +2 stroke gimme.",
	"gimme_range_3_distance": "Maximum distance from the pin that counts as a +3 stroke gimme.",
	"turn_order_mode": "Controls multiplayer turn rotation: Stay Up (finish hole), Classic (furthest from pin), or Full Hole.",
	"custom_next_player": "Allow the same player to hit again if their shot travels less than 35% of the remaining distance.",
	"golf_clap_enabled": "Play crowd applause audio after great shots and holed putts.",
	"ambient_sound_enabled": "Play ambient outdoor nature and wind sound effects on courses and ranges.",
	"menu_music_enabled": "Play background soundtrack music while navigating menus.",
	"minigame_music_enabled": "Play background soundtrack music during putting and chipping minigames.",
	"tension_effects_enabled": "Enable dramatic heartbeat audio and tunnel vision effects on high-stakes shots in Course Play.",
	"shot_analysis_enabled": "Show post-shot swing feedback and club adjustment suggestions.",
	"track_club_averages": "Automatically record shot distances per club to build your personal club averages.",
	"computed_stats_enabled": "Off by default. When enabled, derives missing metrics (such as Smash Factor, Club Speed, Face to Path, Spin Axis, and Angle of Attack) from exact physics formulas and active Ball Impact or Golfer Camera feeds. Computed stats show * asterisks * next to their name.",

	# Camera & Visual Effects
	"camera_follow_mode": "Follow the golf ball in flight instead of keeping a fixed tee-box camera.",
	"shot_replay_follow": "Follow the ball with the camera during shot replays.",
	"camera_distance": "Distance behind the golf ball for the default tee camera.",
	"camera_height": "Height above the ground for the default tee camera.",
	"camera_fov": "Camera field of view in degrees (higher = wider angle; lower = narrower zoom).",
	"camera_far": "Maximum render distance for terrain, trees, and distant course features.",
	"ball_visual_scale": "Visual size multiplier for the golf ball to make it easier to spot on screen or projector.",
	"dof_enabled": "Enable Depth of Field background blur for a cinematic camera look.",
	"vignette_enabled": "Enable subtle edge darkening around the screen.",
	"dof_blur_amount": "Strength of the Depth of Field background blur when enabled.",
	"vignette_intensity": "Strength of the screen-edge Vignette darkening when enabled.",
	"fsr_mode": "Anti-aliasing / upscaling mode. 'Off (4x MSAA)' uses native 100% resolution with hardware alpha-to-coverage for stutter-free distant trees and foliage. AMD FSR 2.2 presets (Native AA 100%, Quality 77%, Balanced 67%, Performance 59%) trade MSAA for temporal upscaling on lower-end GPUs.",
	"fsr_sharpness": "FSR 2.2 RCAS sharpening attenuation (0.0 = sharpest, 2.0 = softest; higher values soften distant foliage shimmer when FSR 2.2 is enabled).",
	"projector_mode_enabled": "Enable Sim-Bay Projector calibration (black-level lift, gamma, and daylight contrast) to prevent ceiling projectors from crushing tree shadows.",
	"projector_black_lift": "Raises deep shadow floor slightly so dark pine trunks and foliage stay readable on low-contrast projectors.",
	"projector_gamma": "Adjusts midtone display gamma curve for projector or bright-room viewing.",
	"projector_contrast": "Adjusts daylight scene contrast for projector screen calibration.",
	"ultra_sdfgi_enabled": "Ultra+ optional multi-cascade SDFGI global illumination (for RTX 4070 / RX 7800 XT+ class GPUs). Replaces per-hole VoxelGI bounce with dynamic long-range indirect lighting.",
	"ultra_volumetric_clouds_enabled": "Render 3D volumetric cloud skies and drifting cloud ground shadows on Ultra quality.",
	"ultra_planar_water_enabled": "Render real-time mirrored planar lake reflections on Ultra quality (disable to fall back to sky/probe reflections for extra GPU headroom).",
	"ultra_grass_density": "Control 3D GPU grass blade density on Ultra quality: High (Full), Balanced, Low, or Off.",
	"ultra_contact_shadows_enabled": "Enable screen-space contact micro-shadows on blades, tee markers, and bunker edges in Ultra quality.",
	"ultra_voxel_gi_enabled": "Enable per-hole VoxelGI sunlit bounce lighting (when Ultra+ SDFGI is disabled).",
	"ultra_adaptive_density_enabled": "Dynamically scale secondary grass density, foliage LOD distances, and reflection update rate to hold a smooth 60 FPS target.",
	"ultra_tree_tier": "Choose Ultra 3D tree library: 'Classic (v3)' (current stable baseline) or 'Hyperreal (v4)' (4-level branching, 3D-baked species twig clusters, Cycles-baked crown AO, hierarchical wind, and dedicated per-species impostors with automatic fallback to Classic v3 for any unbuilt species).",
	"ultra_turf_sand_tier": "Choose Ultra grass and bunker sand fidelity: 'Hyperreal (v2)' (contour-raked 3D silica sand, clean weed-free fairways, per-hole mowing stripes, softened bunker lips, and rough seed-heads) or 'Classic (v1)' (previous baseline fallback).",
	"ultra_ambient_life_enabled": "Subtle ambient world life on Ultra quality: slow-moving vehicles on distant perimeter roads, distant golf carts (>55m away), and soaring biome birds.",
	"range_covered_bay_enabled": "Choose between a covered timber-and-steel luxury driving range bay canopy or an open-air championship grass tee deck on Ultra.",
	"fullscreen": "Toggle between windowed mode and borderless windowed full screen.",

	# Launch Monitor
	"shot_injector_enabled": "Enable the on-screen Shot Injector tool for manually testing or simulating shots without a launch monitor.",
	"square_enabled": "Enable Bluetooth connection support for Square Golf and Garmin Approach R10 launch monitors.",
	"square_remember": "Automatically reconnect to your last paired Bluetooth launch monitor when the app starts.",
	"square_device_type": "Choose your launch monitor model or Auto-Detect to scan for any supported device.",
	"square_device": "Select a discovered Bluetooth launch monitor to connect.",
	"square_club": "Active club sent to the launch monitor (e.g., Putter mode vs full-swing irons/woods).",
	"square_handedness": "Set golfer handedness (Right or Left) for launch monitor alignment.",
	"square_ready_ding": "Play an audio chime when the launch monitor is ready for your shot.",
	"square_ready_indicator": "Display an on-screen ready status badge when the launch monitor is armed.",
	"square_placement_guide": "Show a ball placement alignment guide for your launch monitor.",
	"tcp_port": "TCP port for receiving GSPro Open Connect v1 shot packets (default 49152, legacy 921).",
	"tcp_ip": "Network interface IP to listen on (0.0.0.0 listens on all interfaces; 127.0.0.1 is local PC only).",

	# Announcer
	"AnnouncerCoursePlay": "Enable spoken play-by-play announcer commentary during Course Play.",
	"HeckleCoursePlay": "Allow the announcer to heckle poor shots during Course Play.",
	"AnnouncerRange": "Enable spoken announcer commentary on the Driving Range.",
	"HeckleRange": "Allow the announcer to heckle poor shots on the Driving Range.",
	"AnnouncerMiniGames": "Enable spoken announcer commentary during Putting & Chipping Minigames.",
	"HeckleMiniGames": "Allow the announcer to heckle poor shots during Minigames.",
	"PraiseEnabled": "Allow the announcer to praise great shots and birdies/eagles.",
	"announcer_voice": "Select the text-to-speech voice and accent used by the announcer.",
	"announcer_pitch": "Adjust the pitch of the announcer's voice (lower = deeper, higher = brighter).",
	"announcer_rate": "Adjust how fast the announcer speaks.",

	# Physics & Calibration
	"ball_rollout_enabled": "Enable realistic ball bounce and ground rollout after landing (disable for carry-only).",
	"wind_enabled": "Enable wind speed and direction forces acting on the ball in flight.",
	"wind_speed": "Set the simulated wind speed in MPH (0 = calm).",
	"power_calibration_percent": "Fine-tune launch monitor ball speed from -10% to +10% if your monitor reads consistently high or low (0% = default).",
	"foam_ball_boost_enabled": "Compensates for the reduced launch velocity of foam practice balls by scaling ball speed from the launch monitor before calculating flight and stats.",
	"foam_ball_boost_percent": "Percentage boost applied to measured ball speed when Foam Ball Boost Mode is enabled.",

	# Developer & Diagnostics
	"debug_show_suspense_cone": "Displays a real-time 3D cone of vision projecting from the ball in the world. Green/Cyan indicates the hole is within the suspense vision cone; Red/Orange indicates the hole is outside the cone.",
	"debug_show_hit_distance": "Enables the 'Hit Menu' button in helper menus and activates its shortcut keybind for testing and manual shot simulation.",
	"debug_logging_enabled": "When enabled, captures application version, hardware & OS analysis, file integrity checks, Bluetooth launch monitor telemetry, shot metrics, and engine errors to a diagnostic log file.",
	"debug_log_path": "File path where diagnostic logs are written when Debug Logging is enabled.",
	"osm_bypass": "Bypasses the 1 course per day rate limit for direct OpenStreetMap downloads. Requires entering developer verification passcode to unlock.",
}


func _get_setting_tooltip(key: String, fallback: String = "") -> String:
	if SETTING_TOOLTIPS.has(key):
		return str(SETTING_TOOLTIPS[key])
	return fallback


func _apply_tooltip_to_controls(controls: Array, tooltip: String) -> void:
	if tooltip.is_empty():
		return
	for ctrl in controls:
		if ctrl == null or not is_instance_valid(ctrl):
			continue
		if ctrl is Control:
			ctrl.tooltip_text = tooltip
			if ctrl is Label and ctrl.mouse_filter == Control.MOUSE_FILTER_IGNORE:
				ctrl.mouse_filter = Control.MOUSE_FILTER_PASS
			if ctrl is SpinBox:
				var le: LineEdit = ctrl.get_line_edit()
				if le != null:
					le.tooltip_text = tooltip


func _setup_spin_box(spin_box: SpinBox, setting: Setting, step: float) -> void:
	if spin_box == null:
		return
	spin_box.set_block_signals(true)
	spin_box.step = step
	if setting.min_value != null:
		spin_box.min_value = setting.min_value
	if setting.max_value != null:
		spin_box.max_value = setting.max_value
	spin_box.value = setting.value
	spin_box.set_block_signals(false)
	
	spin_box.custom_minimum_size = Vector2(100, 48)
	spin_box.focus_mode = Control.FOCUS_CLICK
	var line_edit = spin_box.get_line_edit()
	if line_edit != null:
		line_edit.focus_mode = Control.FOCUS_CLICK
		line_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		line_edit.add_theme_font_size_override("font_size", 18)
		ThemeManager.apply_input_style(line_edit, 8)
	
	if spin_box.value != setting.value:
		setting.set_value(spin_box.value)


func _enhance_spinbox_with_stepper(spin_box: SpinBox, step: float, tooltip: String = "") -> void:
	if spin_box == null:
		return
	var parent = spin_box.get_parent()
	if parent == null:
		return
		
	var minus_btn = Button.new()
	minus_btn.name = spin_box.name + "_MinusBtn"
	minus_btn.text = "-"
	minus_btn.custom_minimum_size = Vector2(48, 48)
	ThemeManager.apply_mono_font(minus_btn, 20, "bold")
	ThemeManager.apply_nav_button_style(minus_btn, 8)
	minus_btn.pressed.connect(func():
		spin_box.value = clamp(spin_box.value - step, spin_box.min_value, spin_box.max_value)
	)
	
	var plus_btn = Button.new()
	plus_btn.name = spin_box.name + "_PlusBtn"
	plus_btn.text = "+"
	plus_btn.custom_minimum_size = Vector2(48, 48)
	ThemeManager.apply_mono_font(plus_btn, 20, "bold")
	ThemeManager.apply_nav_button_style(plus_btn, 8)
	plus_btn.pressed.connect(func():
		spin_box.value = clamp(spin_box.value + step, spin_box.min_value, spin_box.max_value)
	)
	
	var spin_index = spin_box.get_index()
	parent.add_child(minus_btn)
	parent.move_child(minus_btn, spin_index)
	
	parent.add_child(plus_btn)
	parent.move_child(plus_btn, spin_index + 2)

	if not tooltip.is_empty():
		_apply_tooltip_to_controls([minus_btn, spin_box, plus_btn], tooltip)


func _setup_touch_option_button(opt: OptionButton) -> void:
	if opt == null:
		return
	ThemeManager.apply_option_button_style(opt, 18, Vector2(220, 52))


func _create_tab_style(bg_color: Color, border_color: Color) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 0
	style.corner_radius_top_left = 10
	style.corner_radius_top_right = 10
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style


func _get_tab_scroll_margin_right(scroll: ScrollContainer = null) -> int:
	var is_mob: bool = MobilePerformance.is_mobile()
	var bar_w: float = 56.0 if is_mob else 28.0
	if scroll != null:
		var v_bar = scroll.get_v_scroll_bar()
		if v_bar != null and v_bar.custom_minimum_size.x > 0:
			bar_w = maxf(bar_w, v_bar.custom_minimum_size.x)
	var clearance: int = 20 if (is_mob or bar_w >= 50.0) else 16
	return int(bar_w + clearance)


func _apply_tab_scroll_style(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	ThemeManager.apply_scroll_container_style(scroll, 28)
	var right_margin: int = _get_tab_scroll_margin_right(scroll)
	for child in scroll.get_children():
		if child is MarginContainer:
			child.add_theme_constant_override("margin_right", right_margin)


func _create_section_card(title_text: String, subtitle_text: String = "", accent_color: Color = Color.TRANSPARENT) -> Dictionary:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color("#131F2EEB")
	card_style.border_color = Color(accent_color.r, accent_color.g, accent_color.b, 0.35) if accent_color != Color.TRANSPARENT else ThemeManager.COLOR_BORDER_SUBTLE
	card_style.set_border_width_all(1)
	if accent_color != Color.TRANSPARENT:
		card_style.border_width_left = 3
	card_style.set_corner_radius_all(12)
	card_style.content_margin_left = 18
	card_style.content_margin_right = 18
	card_style.content_margin_top = 14
	card_style.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", card_style)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	if not title_text.is_empty():
		var title := Label.new()
		title.text = title_text.to_upper()
		ThemeManager.apply_display_font(title, 20, "bold")
		title.add_theme_color_override("font_color", accent_color if accent_color != Color.TRANSPARENT else ThemeManager.COLOR_TEXT_GOLD)
		vbox.add_child(title)

	if not subtitle_text.is_empty():
		var desc := Label.new()
		desc.text = subtitle_text
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_ui_font(desc, 13, "regular")
		desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		vbox.add_child(desc)

	return {"card": card, "vbox": vbox}


func _on_reset_all_defaults_pressed() -> void:
	_UIModalFrame.confirm(
		self,
		"Reset All Settings to Defaults",
		"Reset all simulator settings, units, camera, audio, and physics tuning back to factory defaults?\n\nThis will immediately apply and save the default configuration.",
		"Reset to Defaults",
		true,
		func():
			if GlobalSettings != null:
				if GlobalSettings.has_method("resett_defaults"):
					GlobalSettings.resett_defaults()
				elif GlobalSettings.has_method("reset_physics_defaults"):
					GlobalSettings.reset_physics_defaults()
				GlobalSettings.save_settings()
			_sync_all_physics_controls()
			_sync_all_toggle_setting_rows()
			_sync_displayed_stats_checkboxes()
			_UIToast.show_toast(self, "All settings reset to defaults", "info", 2.8)
	)


func _setup_category_rail(tab_container: TabContainer) -> void:
	if _sidebar_overlay != null and is_instance_valid(_sidebar_overlay):
		_sidebar_overlay.queue_free()

	_sidebar_overlay = Control.new()
	_sidebar_overlay.name = "SidebarOverlay"
	_sidebar_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sidebar_overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sidebar_overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_sidebar_overlay)

	_sidebar_rail = PanelContainer.new()
	_sidebar_rail.name = "CategorySidebarRail"
	_sidebar_rail.anchor_left = 0.0
	_sidebar_rail.anchor_top = 0.0
	_sidebar_rail.anchor_bottom = 1.0
	_sidebar_rail.offset_left = 20
	_sidebar_rail.offset_right = 286
	_sidebar_rail.offset_top = 16
	_sidebar_rail.offset_bottom = -16
	var rail_sb := StyleBoxFlat.new()
	rail_sb.bg_color = Color(0.045, 0.072, 0.115, 0.96)
	rail_sb.border_color = ThemeManager.COLOR_BORDER_SUBTLE
	rail_sb.set_border_width_all(1)
	rail_sb.set_corner_radius_all(12)
	rail_sb.content_margin_left = 12
	rail_sb.content_margin_right = 12
	rail_sb.content_margin_top = 16
	rail_sb.content_margin_bottom = 16
	_sidebar_rail.add_theme_stylebox_override("panel", rail_sb)
	_sidebar_overlay.add_child(_sidebar_rail)

	var rail_vbox := VBoxContainer.new()
	rail_vbox.add_theme_constant_override("separation", 8)
	_sidebar_rail.add_child(rail_vbox)

	var brand_row := HBoxContainer.new()
	brand_row.add_theme_constant_override("separation", 8)
	brand_row.add_child(_UIIcons.create_icon_rect("sliders", 18, ThemeManager.COLOR_ACCENT_EMERALD))
	var brand_lbl := Label.new()
	brand_lbl.text = "CATEGORIES"
	ThemeManager.apply_display_font(brand_lbl, 18, "bold")
	brand_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	brand_row.add_child(brand_lbl)
	rail_vbox.add_child(brand_row)

	var sep := HSeparator.new()
	rail_vbox.add_child(sep)

	var rail_scroll := ScrollContainer.new()
	rail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ThemeManager.apply_scroll_container_style(rail_scroll)
	TouchScrollHelper.attach_to(rail_scroll)
	rail_vbox.add_child(rail_scroll)

	var btns_vbox := VBoxContainer.new()
	btns_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btns_vbox.add_theme_constant_override("separation", 6)
	rail_scroll.add_child(btns_vbox)

	_sidebar_buttons.clear()
	for idx in range(tab_container.get_tab_count()):
		var tab_ctrl := tab_container.get_tab_control(idx)
		var cat_label := tab_container.get_tab_title(idx)
		var icon_id := "settings"
		for cdef in _category_defs:
			if tab_ctrl != null and tab_ctrl.name == cdef["tab_name"]:
				cat_label = cdef["label"]
				icon_id = cdef["icon"]
				break

		var btn := Button.new()
		btn.name = "SidebarCat_" + str(idx)
		btn.text = cat_label
		btn.tooltip_text = "Switch to %s settings. (Controller: LB / RB also switches tabs)" % cat_label
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_ALL
		_UIIcons.apply_button_icon(btn, icon_id, 17, ThemeManager.COLOR_TEXT_SECONDARY)
		var target_idx := idx
		btn.pressed.connect(func():
			if is_instance_valid(tab_container):
				tab_container.current_tab = target_idx
		)
		_UIMotion.bind_card_hover(btn, 1.015)
		if tab_ctrl != null and tab_ctrl.name == "DeveloperDebug":
			var dev_on := false
			if has_node("/root/GlobalSettings") and GlobalSettings.range_settings != null and "developer_mode_enabled" in GlobalSettings.range_settings:
				dev_on = bool(GlobalSettings.range_settings.developer_mode_enabled.value)
			btn.visible = dev_on
			btn.set_meta("is_developer_tab", true)
		btns_vbox.add_child(btn)
		_sidebar_buttons.append(btn)

	# Sidebar footer toggle to reveal Developer & Diagnostics tab on demand
	var dev_sep := HSeparator.new()
	btns_vbox.add_child(dev_sep)

	var dev_toggle := CheckBox.new()
	dev_toggle.name = "DeveloperModeToggle"
	dev_toggle.text = "Developer Mode"
	dev_toggle.tooltip_text = "Show Developer & Diagnostics settings tab"
	dev_toggle.focus_mode = Control.FOCUS_ALL
	ThemeManager.apply_checkbox_style(dev_toggle)
	ThemeManager.apply_ui_font(dev_toggle, 13, "semibold")
	dev_toggle.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	if has_node("/root/GlobalSettings") and GlobalSettings.range_settings != null and "developer_mode_enabled" in GlobalSettings.range_settings:
		dev_toggle.button_pressed = bool(GlobalSettings.range_settings.developer_mode_enabled.value)
	dev_toggle.toggled.connect(func(on: bool):
		if has_node("/root/GlobalSettings") and GlobalSettings.range_settings != null and "developer_mode_enabled" in GlobalSettings.range_settings:
			GlobalSettings.range_settings.developer_mode_enabled.value = on
			GlobalSettings.save_settings()
		for sb in _sidebar_buttons:
			if is_instance_valid(sb) and bool(sb.get_meta("is_developer_tab", false)):
				sb.visible = on
				if not on and tab_container != null:
					var cur_ctrl := tab_container.get_tab_control(tab_container.current_tab)
					if cur_ctrl != null and cur_ctrl.name == "DeveloperDebug":
						tab_container.current_tab = 0
	)
	btns_vbox.add_child(dev_toggle)

	# Mobile horizontal pill bar (hidden >= 900px, shown < 900px)
	var main_vbox := get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	if main_vbox != null:
		_mobile_pills_scroll = ScrollContainer.new()
		_mobile_pills_scroll.name = "MobileCategoryPillsScroll"
		_mobile_pills_scroll.custom_minimum_size = Vector2(0, 54)
		_mobile_pills_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_mobile_pills_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		_mobile_pills_scroll.visible = false
		main_vbox.add_child(_mobile_pills_scroll)
		main_vbox.move_child(_mobile_pills_scroll, tab_container.get_index())

		_mobile_pills = _UITabPills.new()
		var pill_defs: Array = []
		for idx in range(tab_container.get_tab_count()):
			var tab_ctrl := tab_container.get_tab_control(idx)
			var cat_label := tab_container.get_tab_title(idx)
			var icon_id := "settings"
			for cdef in _category_defs:
				if tab_ctrl != null and tab_ctrl.name == cdef["tab_name"]:
					cat_label = cdef["label"]
					icon_id = cdef["icon"]
					break
			pill_defs.append({"id": str(idx), "label": cat_label, "icon": icon_id})
		_mobile_pills.set_tabs(pill_defs, str(tab_container.current_tab))
		_mobile_pills.tab_selected.connect(func(tid: String):
			if is_instance_valid(tab_container):
				tab_container.current_tab = int(tid)
		)
		_mobile_pills_scroll.add_child(_mobile_pills)

	if not tab_container.tab_changed.is_connected(_sync_category_rail_selection):
		tab_container.tab_changed.connect(_sync_category_rail_selection)
	_sync_category_rail_selection(tab_container.current_tab)
	_update_settings_responsive_layout()

	# Wire up/down wrapping on sidebar category buttons
	for i in range(_sidebar_buttons.size()):
		var b := _sidebar_buttons[i]
		var prev_b := _sidebar_buttons[(i - 1 + _sidebar_buttons.size()) % _sidebar_buttons.size()]
		var next_b := _sidebar_buttons[(i + 1) % _sidebar_buttons.size()]
		b.focus_neighbor_top = b.get_path_to(prev_b)
		b.focus_neighbor_bottom = b.get_path_to(next_b)


func _sync_category_rail_selection(tab_idx: int) -> void:
	for i in range(_sidebar_buttons.size()):
		var btn := _sidebar_buttons[i]
		if not is_instance_valid(btn):
			continue
		var is_active := (i == tab_idx)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(8)
		sb.content_margin_left = 12
		sb.content_margin_right = 10
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		if is_active:
			sb.bg_color = Color(0.06, 0.24, 0.18, 0.94)
			sb.border_color = ThemeManager.COLOR_ACCENT_EMERALD
			sb.set_border_width_all(1)
			sb.border_width_left = 4
			btn.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
			btn.add_theme_color_override("icon_normal_color", ThemeManager.COLOR_ACCENT_EMERALD_HOVER)
		else:
			sb.bg_color = Color(0.06, 0.095, 0.145, 0.55)
			sb.border_color = ThemeManager.COLOR_BORDER_SUBTLE
			sb.set_border_width_all(1)
			btn.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
			btn.add_theme_color_override("icon_normal_color", ThemeManager.COLOR_TEXT_MUTED)
		var hov := sb.duplicate() as StyleBoxFlat
		hov.bg_color = Color(0.10, 0.16, 0.24, 0.88)
		var foc := sb.duplicate() as StyleBoxFlat
		foc.border_color = ThemeManager.COLOR_BORDER_FOCUS
		foc.set_border_width_all(2)
		ThemeManager.apply_ui_font(btn, 14, "bold" if is_active else "semibold")
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", hov)
		btn.add_theme_stylebox_override("pressed", hov)
		btn.add_theme_stylebox_override("focus", foc)

	if _mobile_pills != null and is_instance_valid(_mobile_pills):
		_mobile_pills.select_tab(str(tab_idx), false)


func _update_settings_responsive_layout() -> void:
	var vp := get_viewport()
	var vp_w: float = vp.get_visible_rect().size.x if vp != null else 1728.0
	var is_compact: bool = vp_w < 900.0
	var margin_node := get_node_or_null("MarginContainer") as MarginContainer
	if margin_node != null:
		margin_node.add_theme_constant_override("margin_left", 20 if is_compact else 302)
	if _sidebar_overlay != null and is_instance_valid(_sidebar_overlay):
		_sidebar_overlay.visible = not is_compact
	if _mobile_pills_scroll != null and is_instance_valid(_mobile_pills_scroll):
		_mobile_pills_scroll.visible = is_compact


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.035, 0.055, 0.088, 0.98)
	bg_sb.border_color = ThemeManager.COLOR_BORDER_SUBTLE
	bg_sb.set_border_width_all(1)
	bg_sb.set_corner_radius_all(14)
	bg_sb.shadow_color = Color(0, 0, 0, 0.65)
	bg_sb.shadow_size = 24
	add_theme_stylebox_override("panel", bg_sb)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	if GlobalSettings and GlobalSettings.range_settings and "graphics_quality" in GlobalSettings.range_settings:
		_last_applied_graphics_quality = str(GlobalSettings.range_settings.graphics_quality.value)
	close_settings_requested.connect(_on_close_settings_requested)
	tree_exiting.connect(_on_close_settings_requested)
	visibility_changed.connect(func():
		if not is_visible_in_tree():
			_on_close_settings_requested()
		else:
			_on_settings_opened()
	)
	if is_visible_in_tree():
		_on_settings_opened()

	# Header Bar Styling (Settings Hub + Reset + Save & Apply + Close)
	var header_hbox := get_node_or_null("MarginContainer/VBoxContainer/HeaderHBox") as HBoxContainer
	if header_hbox != null:
		header_hbox.custom_minimum_size = Vector2(0, 56)
		var left_sp := header_hbox.get_node_or_null("HeaderSpacerLeft")
		if left_sp != null:
			left_sp.queue_free()
		var title_lbl := header_hbox.get_node_or_null("SettingsTitle") as Label
		if title_lbl != null:
			title_lbl.text = "SETTINGS HUB"
			title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			ThemeManager.apply_display_font(title_lbl, 28, "bold")
			title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)

		var header_close_btn := header_hbox.get_node_or_null("HeaderCloseButton") as Button
		var close_idx := header_close_btn.get_index() if header_close_btn != null else header_hbox.get_child_count()

		var reset_defaults_btn := Button.new()
		reset_defaults_btn.name = "ResetDefaultsButton"
		reset_defaults_btn.text = "RESET TO DEFAULTS"
		reset_defaults_btn.custom_minimum_size = Vector2(180, 44)
		reset_defaults_btn.focus_mode = Control.FOCUS_ALL
		reset_defaults_btn.tooltip_text = "Restore all settings across every tab back to their default values."
		ThemeManager.apply_secondary_button_style(reset_defaults_btn, 8)
		_UIIcons.apply_button_icon(reset_defaults_btn, "refresh", 15, ThemeManager.COLOR_ACCENT_CRIMSON)
		reset_defaults_btn.pressed.connect(_on_reset_all_defaults_pressed)
		header_hbox.add_child(reset_defaults_btn)
		header_hbox.move_child(reset_defaults_btn, close_idx)

		var save_apply_btn := Button.new()
		save_apply_btn.name = "SaveApplyButton"
		save_apply_btn.text = "SAVE & APPLY"
		save_apply_btn.custom_minimum_size = Vector2(165, 44)
		save_apply_btn.focus_mode = Control.FOCUS_ALL
		save_apply_btn.tooltip_text = "Save all current settings to disk and apply changes immediately."
		ThemeManager.apply_primary_button_style(save_apply_btn, 8)
		_UIIcons.apply_button_icon(save_apply_btn, "check", 16, ThemeManager.COLOR_TEXT_PRIMARY)
		save_apply_btn.pressed.connect(func():
			if GlobalSettings != null:
				GlobalSettings.save_settings()
			_UIToast.show_toast(self, "Settings saved & applied", "success", 2.5)
		)
		header_hbox.add_child(save_apply_btn)
		header_hbox.move_child(save_apply_btn, close_idx + 1)

		if header_close_btn != null:
			header_close_btn.text = ""
			header_close_btn.custom_minimum_size = Vector2(46, 46)
			header_close_btn.focus_mode = Control.FOCUS_ALL
			ThemeManager.apply_icon_button_style(header_close_btn, 999, 10)
			_UIIcons.apply_button_icon(header_close_btn, "close", 18, ThemeManager.COLOR_TEXT_PRIMARY)

	# Style TabContainer (tabs_visible = false so Category Sidebar Rail / Mobile Pills drive navigation)
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer")
	if tab_container != null:
		tab_container.tabs_visible = false
		var panel_sb := StyleBoxFlat.new()
		panel_sb.bg_color = Color(0.045, 0.072, 0.112, 0.72)
		panel_sb.border_color = ThemeManager.COLOR_BORDER_SUBTLE
		panel_sb.set_border_width_all(1)
		panel_sb.set_corner_radius_all(12)
		tab_container.add_theme_stylebox_override("panel", panel_sb)

		tab_container.set_tab_title(0, "Gameplay")
		tab_container.set_tab_title(1, "Stats")
		tab_container.set_tab_title(2, "Camera")
		tab_container.set_tab_title(3, "Launch Monitor")
		tab_container.set_tab_title(4, "Announcer")

	# Apply touch-friendly scrollbar styling, kinetic swipe scrolling, and clearance padding to all tabs
	for tab_name in ["Gameplay", "Stats", "Camera", "LaunchMonitor", "Announcer"]:
		var tab_scroll = get_node_or_null("MarginContainer/VBoxContainer/TabContainer/" + tab_name) as ScrollContainer
		if tab_scroll != null:
			_apply_tab_scroll_style(tab_scroll)
			TouchScrollHelper.attach_to(tab_scroll)

	reset_spin_box = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/BallResetTimer/ResetSpinBox
	temperature_spin_box = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/Temperature/TemperatureSpinBox
	altitude_spin_box = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/Altitude/AltitudeSpinBox
	surface_option = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/SurfaceType/SurfaceOption
	ball_type_option = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/BallType/BallTypeOption
	tracer_count_spin_box = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/TracerCount/TracerCountSpinBox
	temperature_unit_label = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/Temperature/Label2
	altitude_unit_label = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox/Altitude/Label2

	# Reset Timer Settings
	_setup_spin_box(reset_spin_box, GlobalSettings.range_settings.ball_reset_timer, 0.5)
	_enhance_spinbox_with_stepper(reset_spin_box, 0.5, _get_setting_tooltip("ball_reset_timer"))

	# Temperature Settings
	_setup_spin_box(temperature_spin_box, GlobalSettings.range_settings.temperature, 1.0)
	_enhance_spinbox_with_stepper(temperature_spin_box, 1.0, _get_setting_tooltip("temperature"))

	# Altitude Settings
	_setup_spin_box(altitude_spin_box, GlobalSettings.range_settings.altitude, 10.0)
	_enhance_spinbox_with_stepper(altitude_spin_box, 10.0, _get_setting_tooltip("altitude"))

	# Tracer count
	_setup_spin_box(tracer_count_spin_box, GlobalSettings.range_settings.shot_tracer_count, 1.0)
	_enhance_spinbox_with_stepper(tracer_count_spin_box, 1.0, _get_setting_tooltip("shot_tracer_count"))

	for pair in [
		[reset_spin_box, "ball_reset_timer"],
		[temperature_spin_box, "temperature"],
		[altitude_spin_box, "altitude"],
		[tracer_count_spin_box, "shot_tracer_count"]
	]:
		var sb: SpinBox = pair[0]
		var tip_key: String = pair[1]
		if sb != null and sb.get_parent() != null:
			var row_node := sb.get_parent()
			var lbl := row_node.get_node_or_null("Label")
			var unit_lbl := row_node.get_node_or_null("Label2") as Label
			if unit_lbl != null:
				unit_lbl.custom_minimum_size = Vector2(52, 0)
			_apply_tooltip_to_controls([lbl, unit_lbl], _get_setting_tooltip(tip_key))

	# Surface type options
	surface_option.clear()
	surface_option.add_item("Fairway", PhysicsEnums.SurfaceType.FAIRWAY)
	surface_option.add_item("Soft Fairway", PhysicsEnums.SurfaceType.FAIRWAY_SOFT)
	surface_option.add_item("Rough", PhysicsEnums.SurfaceType.ROUGH)
	surface_option.add_item("Firm", PhysicsEnums.SurfaceType.FIRM)
	var surface_id: int = GlobalSettings.range_settings.surface_type.value
	var surface_index := surface_option.get_item_index(surface_id)
	if surface_index >= 0:
		surface_option.select(surface_index)
	_setup_touch_option_button(surface_option)
	if surface_option.get_parent() != null:
		_apply_tooltip_to_controls([surface_option.get_parent().get_node_or_null("Label"), surface_option], _get_setting_tooltip("surface_type"))

	# Ball type options
	if ball_type_option != null:
		ball_type_option.clear()
		ball_type_option.add_item("Standard Ball", 0)
		ball_type_option.add_item("Soft Ball", 1)
		ball_type_option.add_item("Distance Ball", 2)
		var ball_id: int = GlobalSettings.range_settings.ball_type.value
		if ball_id < ball_type_option.item_count:
			ball_type_option.select(ball_id)
		_setup_touch_option_button(ball_type_option)
		if ball_type_option.get_parent() != null:
			_apply_tooltip_to_controls([ball_type_option.get_parent().get_node_or_null("Label"), ball_type_option], _get_setting_tooltip("ball_type"))

	GlobalSettings.range_settings.range_units.setting_changed.connect(update_units)

	var gameplay_vbox = $MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox
	var camera_vbox = $MarginContainer/VBoxContainer/TabContainer/Camera/MarginContainer/CameraVBox
	var lm_vbox = $MarginContainer/VBoxContainer/TabContainer/LaunchMonitor/MarginContainer/LaunchMonitorVBox

	var units_row = gameplay_vbox.get_node_or_null("Units") as HBoxContainer
	var auto_reset_row = gameplay_vbox.get_node_or_null("AutoBallReset") as HBoxContainer
	var camera_follow_row = camera_vbox.get_node_or_null("CameraFollow") as HBoxContainer
	var shot_replay_follow_row = camera_vbox.get_node_or_null("ShotReplayFollow") as HBoxContainer
	var shot_injector_row = lm_vbox.get_node_or_null("ShotInjector") as HBoxContainer

	# Initialize toggle button states
	var units_check = _find_check_button(units_row)
	if units_check != null:
		units_check.set_pressed_no_signal(GlobalSettings.range_settings.range_units.value == PhysicsEnums.Units.METRIC)
	var camera_follow_check = _find_check_button(camera_follow_row)
	if camera_follow_check != null:
		camera_follow_check.set_pressed_no_signal(GlobalSettings.range_settings.camera_follow_mode.value)
	var shot_replay_follow_check = _find_check_button(shot_replay_follow_row)
	if shot_replay_follow_check != null:
		shot_replay_follow_check.set_pressed_no_signal(GlobalSettings.range_settings.shot_replay_follow.value)
	var auto_reset_check = _find_check_button(auto_reset_row)
	if auto_reset_check != null:
		auto_reset_check.set_pressed_no_signal(GlobalSettings.range_settings.auto_ball_reset.value)
	var shot_injector_check = _find_check_button(shot_injector_row)
	if shot_injector_check != null:
		shot_injector_check.set_pressed_no_signal(GlobalSettings.range_settings.shot_injector_enabled.value)

	_format_static_toggle_row(units_row, "Units (Metric)" if GlobalSettings.range_settings.range_units.value == PhysicsEnums.Units.METRIC else "Units (Imperial)", _get_setting_tooltip("range_units"))
	_units_label = units_row.get_node_or_null("Label") if units_row != null else null
	_format_static_toggle_row(auto_reset_row, "Auto Ball Reset", _get_setting_tooltip("auto_ball_reset"))
	_format_static_toggle_row(camera_follow_row, "Camera Follow Mode", _get_setting_tooltip("camera_follow_mode"))
	_format_static_toggle_row(shot_replay_follow_row, "Shot Replay Follow", _get_setting_tooltip("shot_replay_follow"))
	_format_static_toggle_row(shot_injector_row, "Shot Injector", _get_setting_tooltip("shot_injector_enabled"))

	var cam_toggles = []
	if camera_follow_row != null:
		camera_follow_row.get_parent().remove_child(camera_follow_row)
		cam_toggles.append(camera_follow_row)
	if shot_replay_follow_row != null:
		shot_replay_follow_row.get_parent().remove_child(shot_replay_follow_row)
		cam_toggles.append(shot_replay_follow_row)
	if not cam_toggles.is_empty():
		var cam_top_grid = _create_toggle_grid(cam_toggles, 3)
		camera_vbox.add_child(cam_top_grid)
		camera_vbox.move_child(cam_top_grid, 0)

	if shot_injector_row != null:
		shot_injector_row.get_parent().remove_child(shot_injector_row)
		var lm_top_grid = _create_toggle_grid([shot_injector_row], 3)
		lm_vbox.add_child(lm_top_grid)
		lm_vbox.move_child(lm_top_grid, 0)

	_setup_displayed_stats_section()
	if GlobalSettings and GlobalSettings.range_settings and "displayed_stats" in GlobalSettings.range_settings:
		if not GlobalSettings.range_settings.displayed_stats.setting_changed.is_connected(_on_displayed_stats_setting_changed):
			GlobalSettings.range_settings.displayed_stats.setting_changed.connect(_on_displayed_stats_setting_changed)
	_setup_square_monitor_section()
	_setup_tcp_monitor_section()
	_setup_hecklelinks_announcer_section()
	_setup_physics_section()
	_setup_keybindings_section()
	_setup_developer_debugging_section()

	if units_row != null:
		units_row.get_parent().remove_child(units_row)
	if auto_reset_row != null:
		auto_reset_row.get_parent().remove_child(auto_reset_row)
	var gameplay_top_toggles = _create_toggle_grid([units_row, auto_reset_row], 3)
	gameplay_vbox.add_child(gameplay_top_toggles)
	gameplay_vbox.move_child(gameplay_top_toggles, 0)

	# Group remaining gameplay numeric range items (Ball Reset Timer & Tracer Count) into a 2-column grid
	var ball_reset_row = gameplay_vbox.get_node_or_null("BallResetTimer") as HBoxContainer
	var tracer_row = gameplay_vbox.get_node_or_null("TracerCount") as HBoxContainer

	if ball_reset_row != null and tracer_row != null:
		var numeric_rows = [ball_reset_row, tracer_row]
		for r in numeric_rows:
			r.get_parent().remove_child(r)
			r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var lbl = r.get_node_or_null("Label")
			if lbl != null:
				lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			var ctrl = r.get_node_or_null("Control3")
			if ctrl != null:
				r.remove_child(ctrl)
				ctrl.queue_free()

		var gameplay_spin_grid = _create_range_grid(numeric_rows, 2)
		gameplay_vbox.add_child(gameplay_spin_grid)
		gameplay_vbox.move_child(gameplay_spin_grid, 1)

	# Create and insert Gimme Range configuration settings rows in the Gameplay tab
	var gimme_sep = HSeparator.new()
	gameplay_vbox.add_child(gimme_sep)
	
	var gimme_label = Label.new()
	gimme_label.text = "Gimme Ranges"
	gimme_label.add_theme_font_size_override("font_size", 22)
	gimme_label.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	gameplay_vbox.add_child(gimme_label)
	
	var gimme_1_toggle = _create_toggle_setting_row("Gimme +1 Circle", "gimme_range_1_enabled")
	var gimme_2_toggle = _create_toggle_setting_row("Gimme +2 Circle", "gimme_range_2_enabled")
	var gimme_3_toggle = _create_toggle_setting_row("Gimme +3 Circle", "gimme_range_3_enabled")
	var gimme_toggles_grid = _create_toggle_grid([gimme_1_toggle, gimme_2_toggle, gimme_3_toggle], 3)
	gameplay_vbox.add_child(gimme_toggles_grid)
	
	var gimme_1_dist = _create_spinbox_setting_row("Gimme +1 Distance", "gimme_range_1_distance", 1.0, 100.0, 0.5, "ft")
	var gimme_2_dist = _create_spinbox_setting_row("Gimme +2 Distance", "gimme_range_2_distance", 1.0, 100.0, 0.5, "ft")
	var gimme_3_dist = _create_spinbox_setting_row("Gimme +3 Distance", "gimme_range_3_distance", 1.0, 100.0, 0.5, "ft")
	var gimme_dist_grid = _create_range_grid([gimme_1_dist, gimme_2_dist, gimme_3_dist], 2)
	gameplay_vbox.add_child(gimme_dist_grid)

	var turn_sep = HSeparator.new()
	gameplay_vbox.add_child(turn_sep)
	
	var turn_label = Label.new()
	turn_label.text = "Audio & Turn Settings"
	turn_label.add_theme_font_size_override("font_size", 22)
	turn_label.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	gameplay_vbox.add_child(turn_label)
	
	var turn_order_row = _create_option_setting_row("Turn Order Mode", "turn_order_mode", ["Stay Up", "Classic", "Full Hole"])
	gameplay_vbox.add_child(turn_order_row)
	
	var custom_next_player_toggle = _create_toggle_setting_row("Repeat Shot <= 35% Dist", "custom_next_player")
	var golf_clap_toggle = _create_toggle_setting_row("Golf Clap Audio", "golf_clap_enabled")
	var ambient_sound_toggle = _create_toggle_setting_row("Ambient Nature Sounds", "ambient_sound_enabled")
	var menu_music_toggle = _create_toggle_setting_row("Menu Soundtrack", "menu_music_enabled")
	var minigame_music_toggle = _create_toggle_setting_row("Minigame Music Soundtrack", "minigame_music_enabled")
	var suspense_toggle = _create_toggle_setting_row("Course Play Suspense", "tension_effects_enabled")
	var shot_analysis_toggle = _create_toggle_setting_row("Shot Analysis Suggestions", "shot_analysis_enabled")
	var track_averages_toggle = _create_toggle_setting_row("Track Club Distances & Averages", "track_club_averages")

	var audio_toggles_grid = _create_toggle_grid([
		custom_next_player_toggle,
		golf_clap_toggle,
		ambient_sound_toggle,
		menu_music_toggle,
		minigame_music_toggle,
		suspense_toggle,
		shot_analysis_toggle,
		track_averages_toggle
	], 3)
	gameplay_vbox.add_child(audio_toggles_grid)


	# Create and insert camera configuration settings rows in the Camera tab
	camera_vbox = $MarginContainer/VBoxContainer/TabContainer/Camera/MarginContainer/CameraVBox
	
	var height_row = _create_spinbox_setting_row("Camera Height", "camera_height", 0.5, 10.0, 0.1, "m")
	var dist_row = _create_spinbox_setting_row("Camera Distance", "camera_distance", 1.0, 30.0, 0.1, "m")
	var fov_row = _create_spinbox_setting_row("Camera FOV", "camera_fov", 1.0, 90.0, 0.1, "deg")
	var far_row = _create_spinbox_setting_row("Camera Far", "camera_far", 100.0, 1000.0, 1.0, "m")
	var ball_scale_row = _create_spinbox_setting_row("Ball Visual Size", "ball_visual_scale", 1.0, 2.5, 0.05, "x")
	
	var camera_range_grid = _create_range_grid([dist_row, height_row, fov_row, far_row, ball_scale_row], 2)
	camera_vbox.add_child(camera_range_grid)
	
	# Visual effects separator
	var fx_sep = HSeparator.new()
	camera_vbox.add_child(fx_sep)

	var fx_label = Label.new()
	fx_label.text = "Visual Effects"
	fx_label.add_theme_font_size_override("font_size", 22)
	fx_label.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	camera_vbox.add_child(fx_label)
	
	var graphics_options: Array[String] = (["Low", "Medium"] as Array[String]) if MobilePerformance.is_mobile() else (["Low", "Medium", "High", "Ultra"] as Array[String])
	if MobilePerformance.is_mobile() and GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("graphics_quality"):
		var cur_mob_q := str(GlobalSettings.range_settings.settings["graphics_quality"].value)
		if cur_mob_q == "High" or cur_mob_q == "Ultra":
			GlobalSettings.range_settings.settings["graphics_quality"].set_value("Medium")
	var graphics_row = _create_option_setting_row("Graphics Quality", "graphics_quality", graphics_options)
	_attach_graphics_hardware_tooltips(graphics_row, graphics_options, camera_vbox)
	camera_vbox.add_child(graphics_row)
	if _graphics_hw_hint_label != null:
		camera_vbox.add_child(_graphics_hw_hint_label)
	if _graphics_hw_guide_panel != null:
		camera_vbox.add_child(_graphics_hw_guide_panel)

	if not MobilePerformance.is_mobile():
		var fsr_options: Array[String] = ["Off (4x MSAA)", "Native AA", "Quality", "Balanced", "Performance"]
		var fsr_row := _create_option_setting_row("FSR 2.2 Upscaling", "fsr_mode", fsr_options)
		camera_vbox.add_child(fsr_row)
		var fsr_sharp_row := _create_spinbox_setting_row("FSR Sharpness", "fsr_sharpness", 0.0, 2.0, 0.02, "")
		camera_vbox.add_child(fsr_sharp_row)
		var sdfgi_row := _create_toggle_setting_row("Ultra+ SDFGI", "ultra_sdfgi_enabled")
		camera_vbox.add_child(sdfgi_row)
		var clouds_row := _create_toggle_setting_row("Volumetric Clouds (Ultra)", "ultra_volumetric_clouds_enabled")
		camera_vbox.add_child(clouds_row)
		var planar_row := _create_toggle_setting_row("Planar Water Reflections (Ultra)", "ultra_planar_water_enabled")
		camera_vbox.add_child(planar_row)
		var grass_dens_options: Array[String] = ["High (Full)", "Balanced", "Low", "Off"]
		var grass_dens_row := _create_option_setting_row("Ultra 3D Grass Density", "ultra_grass_density", grass_dens_options)
		camera_vbox.add_child(grass_dens_row)
		var contact_row := _create_toggle_setting_row("Contact Shadows (Ultra)", "ultra_contact_shadows_enabled")
		camera_vbox.add_child(contact_row)
		var voxel_row := _create_toggle_setting_row("Per-Hole VoxelGI (Ultra)", "ultra_voxel_gi_enabled")
		camera_vbox.add_child(voxel_row)
		var adaptive_row := _create_toggle_setting_row("Adaptive Density (Lock 60 FPS)", "ultra_adaptive_density_enabled")
		camera_vbox.add_child(adaptive_row)
		var tree_tier_options: Array[String] = ["Classic (v3)", "Hyperreal (v4)"]
		var tree_tier_row := _create_option_setting_row("Ultra Tree Fidelity", "ultra_tree_tier", tree_tier_options)
		camera_vbox.add_child(tree_tier_row)
		var turf_sand_options: Array[String] = ["Classic (v1)", "Hyperreal (v2)"]
		var turf_sand_row := _create_option_setting_row("Ultra Turf & Sand", "ultra_turf_sand_tier", turf_sand_options)
		camera_vbox.add_child(turf_sand_row)
		var ambient_row := _create_toggle_setting_row("Ambient World Life (Ultra)", "ultra_ambient_life_enabled")
		camera_vbox.add_child(ambient_row)
		var covered_bay_row := _create_toggle_setting_row("Covered Driving Range Bay (Ultra)", "range_covered_bay_enabled")
		camera_vbox.add_child(covered_bay_row)

		_ultra_pack_status_label = Label.new()
		_ultra_pack_status_label.name = "UltraPackStatusLabel"
		_ultra_pack_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_ui_font(_ultra_pack_status_label, 13, "regular")
		_ultra_pack_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
		_ultra_pack_status_label.text = "Ultra Photoreal Asset Pack: %s" % _UltraPackManager.get_static_status_label()
		camera_vbox.add_child(_ultra_pack_status_label)

	var proj_sep := HSeparator.new()
	camera_vbox.add_child(proj_sep)
	var proj_label := Label.new()
	proj_label.text = "Sim-Bay Projector Calibration"
	proj_label.add_theme_font_size_override("font_size", 20)
	proj_label.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	camera_vbox.add_child(proj_label)

	var proj_toggle_row := _create_toggle_setting_row("Projector Mode", "projector_mode_enabled")
	camera_vbox.add_child(proj_toggle_row)
	var proj_lift_row := _create_spinbox_setting_row("Black-Level Lift", "projector_black_lift", 0.0, 0.20, 0.01, "")
	var proj_gamma_row := _create_spinbox_setting_row("Gamma", "projector_gamma", 0.75, 1.45, 0.02, "")
	var proj_contrast_row := _create_spinbox_setting_row("Daylight Contrast", "projector_contrast", 0.85, 1.30, 0.02, "")
	var proj_grid := _create_range_grid([proj_lift_row, proj_gamma_row, proj_contrast_row], 3)
	camera_vbox.add_child(proj_grid)
	
	var visual_toggles: Array[Control] = []
	if GlobalSettings != null and GlobalSettings.has_method("is_fullscreen_supported") and GlobalSettings.is_fullscreen_supported():
		var fs_row = _create_fullscreen_setting_row("Windowed Full Screen")
		visual_toggles.append(fs_row)
	
	# DOF toggle
	var dof_row = _create_toggle_setting_row("Depth of Field", "dof_enabled")
	visual_toggles.append(dof_row)
	
	# Vignette toggle
	var vig_row = _create_toggle_setting_row("Vignette", "vignette_enabled")
	visual_toggles.append(vig_row)
	
	var visual_toggles_grid = _create_toggle_grid(visual_toggles, 3)
	camera_vbox.add_child(visual_toggles_grid)
	
	# DOF blur amount and Vignette intensity
	var blur_row = _create_spinbox_setting_row("DOF Blur", "dof_blur_amount", 0.0, 0.3, 0.01, "")
	var vig_int_row = _create_spinbox_setting_row("Vignette Intensity", "vignette_intensity", 0.0, 3.0, 0.1, "")
	var vfx_range_grid = _create_range_grid([blur_row, vig_int_row], 2)
	camera_vbox.add_child(vfx_range_grid)

	# Add live Focus Description Bar (displays tooltip text for controller/keyboard focused controls)
	var main_vbox := get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	var buttons_hbox = get_node_or_null("MarginContainer/VBoxContainer/ButtonsHBox")
	if main_vbox != null:
		_focus_hint_panel = PanelContainer.new()
		_focus_hint_panel.name = "FocusHintPanel"
		_focus_hint_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var hint_sb := StyleBoxFlat.new()
		hint_sb.bg_color = Color(0.035, 0.06, 0.095, 0.85)
		hint_sb.border_color = ThemeManager.COLOR_BORDER_SUBTLE
		hint_sb.set_border_width_all(1)
		hint_sb.set_corner_radius_all(8)
		hint_sb.content_margin_left = 12
		hint_sb.content_margin_right = 12
		hint_sb.content_margin_top = 6
		hint_sb.content_margin_bottom = 6
		_focus_hint_panel.add_theme_stylebox_override("panel", hint_sb)

		var hint_hbox := HBoxContainer.new()
		hint_hbox.add_theme_constant_override("separation", 8)
		var hint_icon := _UIIcons.create_icon_rect("sliders", 15, ThemeManager.COLOR_ACCENT_CYAN)
		hint_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hint_hbox.add_child(hint_icon)

		_focus_hint_label = Label.new()
		_focus_hint_label.name = "FocusHintLabel"
		_focus_hint_label.text = "Highlight or hover any setting to view its description  •  LB/RB: Switch Tab  •  B/Esc: Close"
		ThemeManager.apply_ui_font(_focus_hint_label, 14, "regular")
		_focus_hint_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
		_focus_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_focus_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint_hbox.add_child(_focus_hint_label)
		_focus_hint_panel.add_child(hint_hbox)

		main_vbox.add_child(_focus_hint_panel)
		if buttons_hbox != null:
			main_vbox.move_child(_focus_hint_panel, buttons_hbox.get_index())

	# Add Close button dynamically to ButtonsHBox and style all buttons
	if buttons_hbox != null:
		var edit_hud_btn = Button.new()
		edit_hud_btn.name = "EditHudLayoutButton"
		edit_hud_btn.text = "Edit HUD Layout"
		edit_hud_btn.custom_minimum_size = Vector2(180, 54)
		edit_hud_btn.add_theme_font_size_override("font_size", 17)
		edit_hud_btn.focus_mode = Control.FOCUS_ALL
		edit_hud_btn.tooltip_text = "Drag & drop HUD panels anywhere on screen or pop them out to separate windows."
		ThemeManager.apply_secondary_button_style(edit_hud_btn, 8)
		_UIIcons.apply_button_icon(edit_hud_btn, "sliders", 18, ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
		edit_hud_btn.pressed.connect(func():
			request_close()
			if has_node("/root/HudLayoutManager"):
				get_node("/root/HudLayoutManager").set_edit_mode(true)
		)
		buttons_hbox.add_child(edit_hud_btn)
		buttons_hbox.move_child(edit_hud_btn, 0)

		var reset_btn = buttons_hbox.get_node_or_null("ResetLayoutButton")
		if reset_btn != null:
			reset_btn.custom_minimum_size = Vector2(170, 54)
			reset_btn.add_theme_font_size_override("font_size", 18)
			reset_btn.tooltip_text = "Reset all HUD panels, pop-out windows, and stat tiles back to default locations."
			ThemeManager.apply_secondary_button_style(reset_btn, 8)

		var exit_btn = buttons_hbox.get_node_or_null("ExitButton")
		if exit_btn != null:
			exit_btn.custom_minimum_size = Vector2(170, 54)
			exit_btn.add_theme_font_size_override("font_size", 18)
			exit_btn.tooltip_text = "Exit the current session and return to the Main Menu."
			ThemeManager.apply_danger_button_style(exit_btn, 8)

		if not MultiplayerManager.players.is_empty() and not MultiplayerManager.practice_mode_active:
			var players_btn = Button.new()
			players_btn.name = "PlayersButton"
			players_btn.text = "Players"
			players_btn.custom_minimum_size = Vector2(170, 52)
			players_btn.tooltip_text = "Manage players in the current match."
			ThemeManager.apply_primary_button_style(players_btn, 8)
			_UIIcons.apply_button_icon(players_btn, "users_group", 18, ThemeManager.COLOR_TEXT_PRIMARY)
			players_btn.pressed.connect(func():
				manage_players_requested.emit()
				request_close()
			)
			buttons_hbox.add_child(players_btn)

		var close_btn = Button.new()
		close_btn.name = "CloseButton"
		close_btn.text = "Close"
		close_btn.custom_minimum_size = Vector2(170, 52)
		close_btn.focus_mode = Control.FOCUS_ALL
		close_btn.tooltip_text = "Save and close Settings."
		ThemeManager.apply_secondary_button_style(close_btn, 8)
		close_btn.pressed.connect(func(): request_close())
		buttons_hbox.add_child(close_btn)

	# Ensure all tabs (including dynamically added Keybindings and Developer tabs) have styled scrollbars and non-overlapping margins
	if tab_container != null:
		for child in tab_container.get_children():
			if child is ScrollContainer:
				_apply_tab_scroll_style(child)
				TouchScrollHelper.attach_to(child)
		_setup_category_rail(tab_container)
		ThemeManager.apply_global_ui_theme(self)
		var vp := get_viewport()
		if vp != null:
			if not vp.size_changed.is_connected(_update_settings_responsive_layout):
				vp.size_changed.connect(_update_settings_responsive_layout)
			if not vp.gui_focus_changed.is_connected(_on_gui_focus_changed):
				vp.gui_focus_changed.connect(_on_gui_focus_changed)


func request_close() -> void:
	visible = false
	var curr: Node = get_parent() if is_inside_tree() else null
	while curr != null and is_instance_valid(curr):
		if curr is CanvasLayer or curr.name == "SettingsLayer" or curr.name.ends_with("Settings") or curr.name == "SettingsModalLayer":
			if "visible" in curr:
				curr.visible = false
		if not curr.is_inside_tree():
			break
		curr = curr.get_parent()
	var vp = get_viewport()
	if vp != null:
		vp.gui_release_focus()
	close_settings_requested.emit()
	_on_close_settings_requested()


func _on_close_settings_requested() -> void:
	if not is_inside_tree():
		return
	visible = false
	var curr: Node = get_parent() if is_inside_tree() else null
	while curr != null and is_instance_valid(curr):
		if curr is CanvasLayer or curr.name == "SettingsLayer" or curr.name.ends_with("Settings") or curr.name == "SettingsModalLayer":
			if "visible" in curr:
				curr.visible = false
		if not curr.is_inside_tree():
			break
		curr = curr.get_parent()
	var vp = get_viewport()
	if vp != null:
		vp.gui_release_focus()
	if GlobalSettings and GlobalSettings.range_settings and "graphics_quality" in GlobalSettings.range_settings:
		GlobalSettings.save_settings()
		var q = str(GlobalSettings.range_settings.graphics_quality.value)
		if _graphics_quality_changed or q != _last_applied_graphics_quality:
			_graphics_quality_changed = false
			_last_applied_graphics_quality = q
			print("[RangeSettings] Graphics quality setting changed to '%s'. Reloading graphics in scene tree with spinner..." % q)
			MobilePerformance.apply_graphics_quality_with_spinner(get_tree(), q)
		elif not MobilePerformance.is_mobile():
			var hfl_script = load("res://HighFidelity/Lighting/high_fidelity_lighting.gd")
			if hfl_script != null and get_tree() != null and get_tree().current_scene != null:
				hfl_script.apply_display_calibration_live(get_tree().current_scene, q)


var _last_opened_msec: int = 0

func _on_settings_opened() -> void:
	var now = Time.get_ticks_msec()
	if now - _last_opened_msec < 500:
		return
	_last_opened_msec = now
	_sync_all_physics_controls()
	_sync_all_toggle_setting_rows()
	if _physics_reset_status_lbl != null:
		_physics_reset_status_lbl.text = ""
	_sync_fullscreen_toggle()
	_refresh_keybinding_buttons()
	if has_node("/root/AnnouncerEngine"):
		get_node("/root/AnnouncerEngine").call("SpeakSettingsOpened")
	call_deferred("_focus_initial_control")


func _focus_initial_control() -> void:
	if not is_visible_in_tree():
		return
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer")
	if tab_container != null and tab_container.is_visible_in_tree():
		var cur_tab = tab_container.get_current_tab_control()
		if cur_tab != null and KeybindingManager.focus_first_control(cur_tab):
			return
	var header_close = get_node_or_null("MarginContainer/VBoxContainer/HeaderHBox/HeaderCloseButton")
	if header_close != null and header_close.is_visible_in_tree():
		header_close.grab_focus()


func _sync_wind_slider() -> void:
	if _wind_slider != null and GlobalSettings != null:
		var spd: float = GlobalSettings.current_wind_speed_mph
		_wind_slider.set_value_no_signal(spd)
		if _wind_slider_lbl != null:
			if spd <= 0.0:
				_wind_slider_lbl.text = "Wind Speed: 0 MPH (Calm)"
			else:
				_wind_slider_lbl.text = "Wind Speed: %d MPH" % int(spd)


func _sync_fullscreen_toggle() -> void:
	if _fullscreen_check != null and is_instance_valid(_fullscreen_check) and GlobalSettings != null and GlobalSettings.has_method("is_fullscreen"):
		_fullscreen_check.set_pressed_no_signal(GlobalSettings.is_fullscreen())


func _on_header_close_button_pressed() -> void:
	request_close()


func _on_settings_button_pressed() -> void:
	toggle_settings_requested.emit()


func _on_background_clicked(event: InputEvent) -> void:
	# Close the menu when clicking on the background
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		request_close()


func _on_exit_button_pressed() -> void:
	SceneManager.change_scene("res://UI/MainMenu/main_menu.tscn")


func _on_reset_layout_button_pressed() -> void:
	GlobalSettings.range_settings.displayed_stats.set_value(StatDefinitions.DEFAULT_ENABLED_STAT_IDS.duplicate())
	GlobalSettings.save_settings()
	_setup_displayed_stats_section()
	if has_node("/root/HudLayoutManager"):
		get_node("/root/HudLayoutManager").reset_all_layouts()
	var grid_canvas = get_node_or_null("../../../GridCanvas")
	if grid_canvas != null and grid_canvas.has_method("reset_layout"):
		grid_canvas.reset_layout()
	else:
		var dir = DirAccess.open("user://")
		if dir and dir.file_exists("layout.cfg"):
			dir.remove("layout.cfg")


func _on_units_check_button_toggled(toggled_on: bool) -> void:
	if toggled_on:
		GlobalSettings.range_settings.range_units.set_value(PhysicsEnums.Units.METRIC)
	else:
		GlobalSettings.range_settings.range_units.set_value(PhysicsEnums.Units.IMPERIAL)


func _on_camer_check_button_toggled(toggled_on: bool) -> void:
	GlobalSettings.range_settings.camera_follow_mode.set_value(toggled_on)


func _on_shot_replay_follow_check_button_toggled(toggled_on: bool) -> void:
	GlobalSettings.range_settings.shot_replay_follow.set_value(toggled_on)


func _on_auto_reset_check_button_toggled(toggled_on: bool) -> void:
	GlobalSettings.range_settings.auto_ball_reset.set_value(toggled_on)


func _on_injector_check_button_toggled(toggled_on: bool) -> void:
	GlobalSettings.range_settings.shot_injector_enabled.set_value(toggled_on)


func _on_reset_spin_box_value_changed(value: float) -> void:
	GlobalSettings.range_settings.ball_reset_timer.set_value(value)


func _on_temperature_spin_box_value_changed(value: float) -> void:
	GlobalSettings.range_settings.temperature.set_value(value)


func _on_altitude_spin_box_value_changed(value: float) -> void:
	GlobalSettings.range_settings.altitude.set_value(value)


func _on_drag_spin_box_value_changed(_value: float) -> void:
	pass


func _on_surface_option_item_selected(index: int) -> void:
	var id: int = surface_option.get_item_id(index)
	GlobalSettings.range_settings.surface_type.set_value(id)


func _on_tracer_count_spin_box_value_changed(value: float) -> void:
	GlobalSettings.range_settings.shot_tracer_count.set_value(int(value))


func _on_ball_type_option_item_selected(index: int) -> void:
	GlobalSettings.range_settings.ball_type.set_value(index)


func _setup_square_monitor_section() -> void:
	if not has_node("/root/LaunchMonitorManager"):
		_square_debug("LaunchMonitorManager singleton not found; Square section not created.")
		return

	var launch_monitor = get_node("/root/LaunchMonitorManager")
	_square_debug("Creating Square settings section. Initial status=%s" % str(launch_monitor.status))
	var root := $MarginContainer/VBoxContainer/TabContainer/LaunchMonitor/MarginContainer/LaunchMonitorVBox
	var section := VBoxContainer.new()
	section.name = "SquareMonitor"
	section.add_theme_constant_override("separation", 16)

	var title := Label.new()
	title.text = "Bluetooth Launch Monitor (Square Golf / Garmin Approach R10)"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	section.add_child(title)

	square_enabled_button = CheckButton.new()
	square_enabled_button.custom_minimum_size = Vector2(72, 48)
	square_enabled_button.set_pressed_no_signal(bool(launch_monitor.settings.get("enabled", false)))
	square_enabled_button.toggled.connect(_on_square_enabled_toggled)
	var enabled_row := _create_toggle_widget("Enabled", square_enabled_button, _get_setting_tooltip("square_enabled"))

	var square_remember_button := CheckButton.new()
	square_remember_button.custom_minimum_size = Vector2(72, 48)
	square_remember_button.set_pressed_no_signal(bool(launch_monitor.settings.get("remember_device", false)))
	square_remember_button.toggled.connect(func(toggled_on: bool):
		launch_monitor.set_remember_device(toggled_on)
	)
	var remember_row := _create_toggle_widget("Remember Device (Auto-Connect on Startup)", square_remember_button, _get_setting_tooltip("square_remember"))
	section.add_child(_create_toggle_grid([enabled_row, remember_row], 2))

	var type_row := HBoxContainer.new()
	type_row.custom_minimum_size = Vector2(0, 52)
	var type_lbl := _make_label("Device Type")
	type_row.add_child(type_lbl)
	square_device_type_option = OptionButton.new()
	square_device_type_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	square_device_type_option.add_item("Auto-Detect (Recommended)", 0)
	square_device_type_option.set_item_metadata(0, "auto")
	square_device_type_option.add_item("Square Golf", 1)
	square_device_type_option.set_item_metadata(1, "square")
	square_device_type_option.add_item("Garmin Approach R10", 2)
	square_device_type_option.set_item_metadata(2, "garmin")
	var saved_t := str(launch_monitor.settings.get("device_type", "auto"))
	match saved_t:
		"square": square_device_type_option.select(1)
		"garmin": square_device_type_option.select(2)
		_: square_device_type_option.select(0)
	square_device_type_option.item_selected.connect(func(idx: int):
		var val := str(square_device_type_option.get_item_metadata(idx))
		launch_monitor.set_device_type(val)
		_refresh_square_devices()
	)
	_setup_touch_option_button(square_device_type_option)
	_apply_tooltip_to_controls([type_lbl, square_device_type_option], _get_setting_tooltip("square_device_type"))
	type_row.add_child(square_device_type_option)
	section.add_child(type_row)

	var device_row := HBoxContainer.new()
	device_row.custom_minimum_size = Vector2(0, 52)
	var device_lbl := _make_label("Device")
	device_row.add_child(device_lbl)
	square_device_option = OptionButton.new()
	square_device_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_setup_touch_option_button(square_device_option)
	square_device_option.item_selected.connect(_on_square_device_selected)
	_apply_tooltip_to_controls([device_lbl, square_device_option], _get_setting_tooltip("square_device"))
	device_row.add_child(square_device_option)
	section.add_child(device_row)

	var status_info_vbox := VBoxContainer.new()
	status_info_vbox.name = "SquareStatusInfo"
	status_info_vbox.add_theme_constant_override("separation", 6)

	square_status_label = Label.new()
	square_status_label.add_theme_font_size_override("font_size", 18)
	square_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)

	square_battery_label = Label.new()
	square_battery_label.add_theme_font_size_override("font_size", 18)
	square_battery_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)

	square_firmware_label = Label.new()
	square_firmware_label.add_theme_font_size_override("font_size", 18)
	square_firmware_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)

	status_info_vbox.add_child(square_status_label)
	status_info_vbox.add_child(square_battery_label)
	status_info_vbox.add_child(square_firmware_label)
	section.add_child(status_info_vbox)

	var action_row := HBoxContainer.new()
	action_row.custom_minimum_size = Vector2(0, 52)
	action_row.add_theme_constant_override("separation", 12)
	
	square_scan_button = Button.new()
	square_scan_button.text = "Scan"
	square_scan_button.custom_minimum_size = Vector2(120, 52)
	square_scan_button.add_theme_font_size_override("font_size", 18)
	ThemeManager.apply_secondary_button_style(square_scan_button, 8)
	square_scan_button.pressed.connect(_on_square_scan_pressed)
	action_row.add_child(square_scan_button)
	
	square_connect_button = Button.new()
	square_connect_button.text = "Connect"
	square_connect_button.custom_minimum_size = Vector2(120, 52)
	square_connect_button.add_theme_font_size_override("font_size", 18)
	ThemeManager.apply_primary_button_style(square_connect_button, 8)
	square_connect_button.pressed.connect(_on_square_connect_pressed)
	action_row.add_child(square_connect_button)
	
	square_disconnect_button = Button.new()
	square_disconnect_button.text = "Disconnect"
	square_disconnect_button.custom_minimum_size = Vector2(120, 52)
	square_disconnect_button.add_theme_font_size_override("font_size", 18)
	ThemeManager.apply_danger_button_style(square_disconnect_button, 8)
	square_disconnect_button.pressed.connect(_on_square_disconnect_pressed)
	action_row.add_child(square_disconnect_button)
	
	square_ready_button = Button.new()
	square_ready_button.text = "Ready"
	square_ready_button.custom_minimum_size = Vector2(120, 52)
	square_ready_button.add_theme_font_size_override("font_size", 18)
	ThemeManager.apply_primary_button_style(square_ready_button, 8)
	square_ready_button.pressed.connect(_on_square_ready_pressed)
	action_row.add_child(square_ready_button)

	garmin_calibrate_button = Button.new()
	garmin_calibrate_button.text = "Calibrate Tilt"
	garmin_calibrate_button.custom_minimum_size = Vector2(140, 52)
	garmin_calibrate_button.add_theme_font_size_override("font_size", 18)
	ThemeManager.apply_secondary_button_style(garmin_calibrate_button, 8)
	garmin_calibrate_button.pressed.connect(func():
		launch_monitor.calibrate_garmin_tilt()
	)
	action_row.add_child(garmin_calibrate_button)
	
	section.add_child(action_row)

	var club_row := HBoxContainer.new()
	club_row.custom_minimum_size = Vector2(0, 52)
	var club_lbl := _make_label("Club")
	club_row.add_child(club_lbl)
	square_club_option = OptionButton.new()
	square_club_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for club_name in SQUARE_CLUBS.keys():
		var index := square_club_option.item_count
		square_club_option.add_item(club_name)
		square_club_option.set_item_metadata(index, SQUARE_CLUBS[club_name])
	var current_club := str(launch_monitor.settings.get("club_code", "0104"))
	_select_option_by_metadata(square_club_option, current_club)
	square_club_option.item_selected.connect(_on_square_club_selected)
	_setup_touch_option_button(square_club_option)
	_apply_tooltip_to_controls([club_lbl, square_club_option], _get_setting_tooltip("square_club"))
	club_row.add_child(square_club_option)
	section.add_child(club_row)

	var handedness_row := HBoxContainer.new()
	handedness_row.custom_minimum_size = Vector2(0, 52)
	var hand_lbl := _make_label("Handedness")
	handedness_row.add_child(hand_lbl)
	square_handedness_option = OptionButton.new()
	square_handedness_option.add_item("Right", 0)
	square_handedness_option.add_item("Left", 1)
	var handedness := int(launch_monitor.settings.get("handedness", 0))
	var hand_index := square_handedness_option.get_item_index(handedness)
	if hand_index >= 0:
		square_handedness_option.select(hand_index)
	square_handedness_option.item_selected.connect(_on_square_handedness_selected)
	_setup_touch_option_button(square_handedness_option)
	_apply_tooltip_to_controls([hand_lbl, square_handedness_option], _get_setting_tooltip("square_handedness"))
	handedness_row.add_child(square_handedness_option)
	section.add_child(handedness_row)

	var sound_button := CheckButton.new()
	sound_button.custom_minimum_size = Vector2(72, 48)
	sound_button.set_pressed_no_signal(bool(launch_monitor.settings.get("ready_ding_enabled", true)))
	sound_button.toggled.connect(func(toggled_on: bool):
		launch_monitor.set_ready_ding_enabled(toggled_on)
	)
	var sound_row := _create_toggle_widget("Ready Sound", sound_button, _get_setting_tooltip("square_ready_ding"))

	var hud_button := CheckButton.new()
	hud_button.custom_minimum_size = Vector2(72, 48)
	hud_button.set_pressed_no_signal(bool(launch_monitor.settings.get("ready_indicator_enabled", true)))
	hud_button.toggled.connect(func(toggled_on: bool):
		launch_monitor.set_ready_indicator_enabled(toggled_on)
	)
	var hud_row := _create_toggle_widget("Ready Indicator", hud_button, _get_setting_tooltip("square_ready_indicator"))

	var guide_button := CheckButton.new()
	guide_button.custom_minimum_size = Vector2(72, 48)
	guide_button.set_pressed_no_signal(bool(launch_monitor.settings.get("ball_placement_guide_enabled", true)))
	guide_button.toggled.connect(func(toggled_on: bool):
		if launch_monitor.has_method("set_ball_placement_guide_enabled"):
			launch_monitor.set_ball_placement_guide_enabled(toggled_on)
	)
	var guide_row := _create_toggle_widget("Placement Guide", guide_button, _get_setting_tooltip("square_placement_guide"))

	var lm_toggles_grid = _create_toggle_grid([sound_row, hud_row, guide_row], 3)
	section.add_child(lm_toggles_grid)

	root.add_child(section)

	if not launch_monitor.device_discovered.is_connected(_on_square_device_discovered):
		launch_monitor.device_discovered.connect(_on_square_device_discovered)
	if not launch_monitor.status_changed.is_connected(_on_square_status_changed):
		launch_monitor.status_changed.connect(_on_square_status_changed)
	if not launch_monitor.error_occurred.is_connected(_on_square_error_occurred):
		launch_monitor.error_occurred.connect(_on_square_error_occurred)
	if not launch_monitor.battery_changed.is_connected(_on_square_battery_changed):
		launch_monitor.battery_changed.connect(_on_square_battery_changed)
	if not launch_monitor.firmware_changed.is_connected(_on_square_firmware_changed):
		launch_monitor.firmware_changed.connect(_on_square_firmware_changed)
	if not launch_monitor.ready_changed.is_connected(_on_square_ready_changed):
		launch_monitor.ready_changed.connect(_on_square_ready_changed)
	if not launch_monitor.club_code_changed.is_connected(_on_square_club_code_changed):
		launch_monitor.club_code_changed.connect(_on_square_club_code_changed)

	_refresh_square_devices()
	_update_square_status_labels()


func _setup_tcp_monitor_section() -> void:
	var root := $MarginContainer/VBoxContainer/TabContainer/LaunchMonitor/MarginContainer/LaunchMonitorVBox
	
	var sep := HSeparator.new()
	root.add_child(sep)
	
	var section := VBoxContainer.new()
	section.name = "TcpMonitorSection"
	section.add_theme_constant_override("separation", 14)
	
	var title := Label.new()
	title.text = "GSPro / Network Launch Monitor (TCP)"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	section.add_child(title)
	
	var desc := Label.new()
	desc.text = "Receives GSPro Open Connect v1 shot packets over TCP from external bridges (PiTrac, MLM2PRO, Garmin R10, FlightScope, Uneekor, Bushnell, inject_shot.py)."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 15)
	desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	section.add_child(desc)
	
	# Current values
	var current_port: int = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
	var current_ip: String = str(GlobalSettings.range_settings.tcp_server_ip.value) if "tcp_server_ip" in GlobalSettings.range_settings else "0.0.0.0"
	
	# Status Label
	var tcp_status_lbl := Label.new()
	tcp_status_lbl.name = "TcpStatusLabel"
	tcp_status_lbl.add_theme_font_size_override("font_size", 17)
	tcp_status_lbl.add_theme_color_override("font_color", Color(0.4, 0.85, 0.55))
	
	var update_status_text = func():
		var p = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
		var ip = str(GlobalSettings.range_settings.tcp_server_ip.value) if "tcp_server_ip" in GlobalSettings.range_settings else "0.0.0.0"
		var host_str = ip if ip != "0.0.0.0" and ip != "*" else "all interfaces (0.0.0.0)"
		tcp_status_lbl.text = "Active Listener: %s on port %d" % [host_str, p]
	
	update_status_text.call()
	section.add_child(tcp_status_lbl)
	
	# Port Row
	var port_row := HBoxContainer.new()
	port_row.custom_minimum_size = Vector2(0, 52)
	port_row.add_theme_constant_override("separation", 10)
	var port_lbl := _make_label("Port")
	port_row.add_child(port_lbl)
	
	var btn_49152 := Button.new()
	btn_49152.text = "49152 (Default)"
	btn_49152.custom_minimum_size = Vector2(150, 48)
	btn_49152.add_theme_font_size_override("font_size", 16)
	port_row.add_child(btn_49152)
	
	var btn_921 := Button.new()
	btn_921.text = "921 (Legacy GSPro v1)"
	btn_921.custom_minimum_size = Vector2(190, 48)
	btn_921.add_theme_font_size_override("font_size", 16)
	port_row.add_child(btn_921)
	
	var port_spin := SpinBox.new()
	port_spin.focus_mode = Control.FOCUS_CLICK
	port_spin.min_value = 1
	port_spin.max_value = 65535
	port_spin.step = 1
	port_spin.value = current_port
	port_spin.custom_minimum_size = Vector2(130, 48)
	var spin_le = port_spin.get_line_edit()
	if spin_le != null:
		spin_le.focus_mode = Control.FOCUS_CLICK
		spin_le.alignment = HORIZONTAL_ALIGNMENT_CENTER
		spin_le.add_theme_font_size_override("font_size", 18)
		ThemeManager.apply_input_style(spin_le, 8)
	port_row.add_child(port_spin)
	_apply_tooltip_to_controls([port_lbl, btn_49152, btn_921, port_spin], _get_setting_tooltip("tcp_port"))
	
	section.add_child(port_row)
	
	# Bind IP Row
	var ip_row := HBoxContainer.new()
	ip_row.custom_minimum_size = Vector2(0, 52)
	ip_row.add_theme_constant_override("separation", 10)
	var ip_lbl := _make_label("Bind IP")
	ip_row.add_child(ip_lbl)
	
	var btn_ip_all := Button.new()
	btn_ip_all.text = "0.0.0.0 (All)"
	btn_ip_all.custom_minimum_size = Vector2(150, 48)
	btn_ip_all.add_theme_font_size_override("font_size", 16)
	ip_row.add_child(btn_ip_all)
	
	var btn_ip_local := Button.new()
	btn_ip_local.text = "127.0.0.1 (Local)"
	btn_ip_local.custom_minimum_size = Vector2(160, 48)
	btn_ip_local.add_theme_font_size_override("font_size", 16)
	ip_row.add_child(btn_ip_local)
	
	var ip_input := LineEdit.new()
	ip_input.focus_mode = Control.FOCUS_CLICK
	ip_input.text = current_ip
	ip_input.placeholder_text = "0.0.0.0"
	ip_input.custom_minimum_size = Vector2(140, 48)
	ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_input.add_theme_font_size_override("font_size", 16)
	ThemeManager.apply_input_style(ip_input, 8)
	ip_row.add_child(ip_input)
	_apply_tooltip_to_controls([ip_lbl, btn_ip_all, btn_ip_local, ip_input], _get_setting_tooltip("tcp_ip"))
	
	section.add_child(ip_row)
	
	# LAN IP hint
	var lan_lbl := Label.new()
	var lan_ip := "127.0.0.1"
	for addr in IP.get_local_addresses():
		if not addr.contains(":") and not addr.begins_with("127.") and not addr.begins_with("169.254."):
			lan_ip = addr
			break
	lan_lbl.text = "Local Network IP: %s (configure this destination in phone or tablet connector apps on Wi-Fi)" % lan_ip
	lan_lbl.add_theme_font_size_override("font_size", 14)
	lan_lbl.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))
	lan_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	section.add_child(lan_lbl)
	
	# Highlight helper
	var update_buttons_and_restart = func(new_port: int, new_ip: String):
		if "tcp_server_port" in GlobalSettings.range_settings:
			GlobalSettings.range_settings.tcp_server_port.set_value(new_port)
		if "tcp_server_ip" in GlobalSettings.range_settings:
			GlobalSettings.range_settings.tcp_server_ip.set_value(new_ip)
		GlobalSettings.save_settings()
		
		# Update UI
		if int(port_spin.value) != new_port:
			port_spin.set_value_no_signal(new_port)
		if ip_input.text != new_ip:
			ip_input.text = new_ip
			
		if new_port == 49152:
			ThemeManager.apply_primary_button_style(btn_49152, 8)
			ThemeManager.apply_secondary_button_style(btn_921, 8)
		elif new_port == 921:
			ThemeManager.apply_secondary_button_style(btn_49152, 8)
			ThemeManager.apply_primary_button_style(btn_921, 8)
		else:
			ThemeManager.apply_secondary_button_style(btn_49152, 8)
			ThemeManager.apply_secondary_button_style(btn_921, 8)
			
		if new_ip == "0.0.0.0" or new_ip == "*":
			ThemeManager.apply_primary_button_style(btn_ip_all, 8)
			ThemeManager.apply_secondary_button_style(btn_ip_local, 8)
		elif new_ip == "127.0.0.1":
			ThemeManager.apply_secondary_button_style(btn_ip_all, 8)
			ThemeManager.apply_primary_button_style(btn_ip_local, 8)
		else:
			ThemeManager.apply_secondary_button_style(btn_ip_all, 8)
			ThemeManager.apply_secondary_button_style(btn_ip_local, 8)
			
		update_status_text.call()
		
		# Restart any active TCPServer in scene
		var scene_tcp = get_tree().root.find_child("TCPServer", true, false)
		if scene_tcp != null and scene_tcp.has_method("Restart"):
			scene_tcp.call("Restart", new_port, new_ip)
	
	# Initial button highlight
	var init_p = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
	var init_ip = str(GlobalSettings.range_settings.tcp_server_ip.value) if "tcp_server_ip" in GlobalSettings.range_settings else "0.0.0.0"
	update_buttons_and_restart.call(init_p, init_ip)
	
	btn_49152.pressed.connect(func():
		var current_ip_val = str(GlobalSettings.range_settings.tcp_server_ip.value) if "tcp_server_ip" in GlobalSettings.range_settings else "0.0.0.0"
		update_buttons_and_restart.call(49152, current_ip_val)
	)
	btn_921.pressed.connect(func():
		var current_ip_val = str(GlobalSettings.range_settings.tcp_server_ip.value) if "tcp_server_ip" in GlobalSettings.range_settings else "0.0.0.0"
		update_buttons_and_restart.call(921, current_ip_val)
	)
	port_spin.value_changed.connect(func(v: float):
		var current_ip_val = str(GlobalSettings.range_settings.tcp_server_ip.value) if "tcp_server_ip" in GlobalSettings.range_settings else "0.0.0.0"
		update_buttons_and_restart.call(int(v), current_ip_val)
	)
	btn_ip_all.pressed.connect(func():
		var current_p_val = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
		update_buttons_and_restart.call(current_p_val, "0.0.0.0")
	)
	btn_ip_local.pressed.connect(func():
		var current_p_val = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
		update_buttons_and_restart.call(current_p_val, "127.0.0.1")
	)
	ip_input.text_changed.connect(func(txt: String):
		var current_p_val = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
		var trimmed = txt.strip_edges()
		if trimmed.is_empty():
			trimmed = "0.0.0.0"
		if "tcp_server_ip" in GlobalSettings.range_settings:
			GlobalSettings.range_settings.tcp_server_ip.set_value(trimmed)
		GlobalSettings.save_settings()
		update_status_text.call()
		var scene_tcp = get_tree().root.find_child("TCPServer", true, false)
		if scene_tcp != null and scene_tcp.has_method("Restart"):
			scene_tcp.call("Restart", current_p_val, trimmed)
	)
	ip_input.text_submitted.connect(func(txt: String):
		var current_p_val = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
		update_buttons_and_restart.call(current_p_val, txt.strip_edges() if not txt.strip_edges().is_empty() else "0.0.0.0")
	)
	ip_input.focus_exited.connect(func():
		var current_p_val = int(GlobalSettings.range_settings.tcp_server_port.value) if "tcp_server_port" in GlobalSettings.range_settings else 49152
		update_buttons_and_restart.call(current_p_val, ip_input.text.strip_edges() if not ip_input.text.strip_edges().is_empty() else "0.0.0.0")
	)
	
	root.add_child(section)


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 19)
	label.custom_minimum_size = Vector2(140, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


func _make_spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spacer


func _select_option_by_metadata(option: OptionButton, metadata: String) -> void:
	for index in range(option.item_count):
		if str(option.get_item_metadata(index)) == metadata:
			option.select(index)
			return


func _on_square_device_selected(index: int) -> void:
	if square_device_option == null or not has_node("/root/LaunchMonitorManager") or index < 0:
		return
	var launch_monitor = get_node("/root/LaunchMonitorManager")
	var dev_id := str(square_device_option.get_item_metadata(index))
	if dev_id == "":
		return
	launch_monitor.settings["device_id"] = dev_id
	if launch_monitor.devices.has(dev_id):
		var dev = launch_monitor.devices[dev_id]
		launch_monitor.settings["device_name"] = str(dev.get("name", ""))
	launch_monitor._save_settings()
	_square_debug("Selected device_id=%s (%s)" % [dev_id, launch_monitor.settings.get("device_name", "")])


func _refresh_square_devices(preferred_device_id: String = "") -> void:
	if square_device_option == null or not has_node("/root/LaunchMonitorManager"):
		return
	var launch_monitor = get_node("/root/LaunchMonitorManager")
	var selected_device := preferred_device_id
	if selected_device == "":
		selected_device = str(launch_monitor.settings.get("device_id", ""))
	var saved_name := str(launch_monitor.settings.get("device_name", ""))
	var saved_t := str(launch_monitor.settings.get("device_type", "auto"))
	if saved_name == "":
		saved_name = "Square Golf" if saved_t != "garmin" else "Garmin Approach R10"
	if selected_device != "" and not launch_monitor.devices.has(selected_device):
		launch_monitor.devices[selected_device] = {
			"name": saved_name,
			"rssi": 0,
			"type": saved_t if saved_t != "auto" else launch_monitor.detect_device_type(selected_device, saved_name),
			"is_discovered": false
		}

	var matching_keys: Array[String] = []
	for device_id in launch_monitor.devices.keys():
		var device = launch_monitor.devices[device_id]
		var dev_name: String = str(device.get("name", "Launch Monitor"))
		var dev_type: String = str(device.get("type", ""))
		if dev_type == "":
			dev_type = launch_monitor.detect_device_type(device_id, dev_name)

		if saved_t == "square" and dev_type != "square":
			continue
		if saved_t == "garmin" and dev_type != "garmin":
			continue
		matching_keys.append(device_id)

	# Sort matching keys: live discovered devices first (highest RSSI first), then offline devices
	matching_keys.sort_custom(func(a, b):
		var dev_a = launch_monitor.devices[a]
		var dev_b = launch_monitor.devices[b]
		var live_a = bool(dev_a.get("is_discovered", false))
		var live_b = bool(dev_b.get("is_discovered", false))
		if live_a != live_b:
			return live_a
		var rssi_a = int(dev_a.get("rssi", 0))
		var rssi_b = int(dev_b.get("rssi", 0))
		var eff_a = rssi_a if (rssi_a <= -10 and rssi_a >= -120 and live_a) else -999
		var eff_b = rssi_b if (rssi_b <= -10 and rssi_b >= -120 and live_b) else -999
		return eff_a > eff_b
	)

	var active_live_keys: Array[String] = []
	for k in matching_keys:
		if bool(launch_monitor.devices[k].get("is_discovered", false)):
			active_live_keys.append(k)

	if preferred_device_id != "" and matching_keys.has(preferred_device_id) and bool(launch_monitor.devices[preferred_device_id].get("is_discovered", false)):
		selected_device = preferred_device_id
	else:
		var current_is_live := matching_keys.has(selected_device) and bool(launch_monitor.devices[selected_device].get("is_discovered", false))
		if not current_is_live and not active_live_keys.is_empty():
			selected_device = active_live_keys[0]
		elif (selected_device == "" or not matching_keys.has(selected_device)) and matching_keys.size() > 0:
			selected_device = matching_keys[0]

	if selected_device != "":
		launch_monitor.settings["device_id"] = selected_device
		if launch_monitor.devices.has(selected_device):
			var dev = launch_monitor.devices[selected_device]
			launch_monitor.settings["device_name"] = str(dev.get("name", ""))
		launch_monitor._save_settings()

	# Avoid clearing dropdown if items are already identical (prevents closing popup while user interacts)
	var needs_rebuild := false
	if square_device_option.item_count != matching_keys.size():
		needs_rebuild = true
	else:
		for i in range(matching_keys.size()):
			if str(square_device_option.get_item_metadata(i)) != matching_keys[i]:
				needs_rebuild = true
				break

	if needs_rebuild:
		square_device_option.clear()
		for device_id in matching_keys:
			var device = launch_monitor.devices[device_id]
			var dev_name: String = str(device.get("name", "Launch Monitor"))
			var dev_type: String = str(device.get("type", ""))
			var is_live: bool = bool(device.get("is_discovered", false))
			if dev_type == "":
				dev_type = launch_monitor.detect_device_type(device_id, dev_name)

			var prefix := ""
			if saved_t == "auto":
				prefix = "[Garmin R10] " if dev_type == "garmin" else "[Square] "
			var live_suffix := " (Live)" if is_live else " (Offline)"
			var label := prefix + dev_name + live_suffix
			var index := square_device_option.item_count
			square_device_option.add_item(label)
			square_device_option.set_item_metadata(index, device_id)

	for index in range(square_device_option.item_count):
		if str(square_device_option.get_item_metadata(index)) == selected_device:
			if square_device_option.selected != index:
				square_device_option.select(index)
			break


func _exit_tree() -> void:
	if has_node("/root/LaunchMonitorManager"):
		var launch_monitor = get_node("/root/LaunchMonitorManager")
		if launch_monitor.device_discovered.is_connected(_on_square_device_discovered):
			launch_monitor.device_discovered.disconnect(_on_square_device_discovered)
		if launch_monitor.status_changed.is_connected(_on_square_status_changed):
			launch_monitor.status_changed.disconnect(_on_square_status_changed)
		if launch_monitor.error_occurred.is_connected(_on_square_error_occurred):
			launch_monitor.error_occurred.disconnect(_on_square_error_occurred)
		if launch_monitor.battery_changed.is_connected(_on_square_battery_changed):
			launch_monitor.battery_changed.disconnect(_on_square_battery_changed)
		if launch_monitor.firmware_changed.is_connected(_on_square_firmware_changed):
			launch_monitor.firmware_changed.disconnect(_on_square_firmware_changed)
		if launch_monitor.ready_changed.is_connected(_on_square_ready_changed):
			launch_monitor.ready_changed.disconnect(_on_square_ready_changed)


func _update_square_status_labels() -> void:
	if not has_node("/root/LaunchMonitorManager") or square_status_label == null:
		return
	var launch_monitor = get_node("/root/LaunchMonitorManager")
	var disp_status := str(launch_monitor.status)
	if launch_monitor.is_ready and (disp_status == "Connecting" or disp_status.begins_with("Found")):
		disp_status = "Connected"
	square_status_label.text = "Status: %s" % disp_status
	if square_scan_button != null:
		square_scan_button.text = "Stop Scan" if launch_monitor.status == "Scanning" else "Scan"
	if int(launch_monitor.battery_level) >= 0:
		square_battery_label.text = "Battery: %d%%" % int(launch_monitor.battery_level)
	else:
		square_battery_label.text = "Battery: --"
	if str(launch_monitor.firmware) != "":
		square_firmware_label.text = "Firmware: %s" % str(launch_monitor.firmware)
	else:
		square_firmware_label.text = "Firmware: --"


func _on_square_enabled_toggled(toggled_on: bool) -> void:
	_square_debug("Enabled toggled: %s" % str(toggled_on))
	var launch_monitor = get_node("/root/LaunchMonitorManager")
	launch_monitor.set_enabled(toggled_on)
	if not toggled_on:
		launch_monitor.disconnect_device()


func _on_square_scan_pressed() -> void:
	_square_debug("Scan pressed")
	var launch_monitor = get_node("/root/LaunchMonitorManager")
	if launch_monitor.status == "Scanning":
		launch_monitor.stop_scan()
		if square_scan_button != null:
			square_scan_button.text = "Scan"
	else:
		launch_monitor.start_scan()
		if square_scan_button != null:
			square_scan_button.text = "Stop Scan"


func _on_square_connect_pressed() -> void:
	if square_device_option == null or square_device_option.item_count == 0:
		_square_debug("Connect pressed with no selectable device.")
		return
	var index := square_device_option.selected
	var device_id := str(square_device_option.get_item_metadata(index))
	_square_debug("Connect pressed for device_id=%s" % device_id)
	var launch_monitor = get_node("/root/LaunchMonitorManager")
	launch_monitor.set_enabled(true)
	square_enabled_button.set_pressed_no_signal(true)
	launch_monitor.connect_to_device(device_id)


func _on_square_disconnect_pressed() -> void:
	_square_debug("Disconnect pressed")
	if square_enabled_button != null:
		square_enabled_button.set_pressed_no_signal(false)
	var launch_monitor = get_node("/root/LaunchMonitorManager")
	launch_monitor.set_enabled(false)
	launch_monitor.disconnect_device()


func _on_square_ready_pressed() -> void:
	_square_debug("Ready pressed")
	get_node("/root/LaunchMonitorManager").set_ready()


func _on_square_club_selected(index: int) -> void:
	var club_code := str(square_club_option.get_item_metadata(index))
	get_node("/root/LaunchMonitorManager").set_club_code(club_code)


func _on_square_club_code_changed(club_code: String) -> void:
	if square_club_option != null:
		_select_option_by_metadata(square_club_option, club_code)


func _on_square_handedness_selected(index: int) -> void:
	var handedness := square_handedness_option.get_item_id(index)
	get_node("/root/LaunchMonitorManager").set_handedness(handedness)


func _on_square_device_discovered(device_id: String, name: String, rssi: int) -> void:
	_square_debug("Device discovered event received for %s (rssi=%d)" % [device_id, rssi])
	var launch_monitor = get_node_or_null("/root/LaunchMonitorManager")
	var dev = launch_monitor.devices.get(device_id, {}) if launch_monitor != null else {}
	var is_live: bool = bool(dev.get("is_discovered", false)) or ((rssi <= -10 and rssi >= -120) or (rssi != 0 and rssi != -1))
	var pref_id := device_id if is_live else ""
	_refresh_square_devices(pref_id)
	if is_live and launch_monitor != null and (launch_monitor.status == "Scanning" or launch_monitor.status.contains("Searching")):
		var display_name := name if name != "" else "Launch Monitor"
		if square_status_label != null:
			square_status_label.text = "Status: Found %s! Ready to connect." % display_name
			square_status_label.add_theme_color_override("font_color", Color(0.35, 0.85, 0.45))


func _on_square_status_changed(status: String) -> void:
	_square_debug("Status changed: %s" % status)
	_update_square_status_labels()


func _on_square_error_occurred(message: String) -> void:
	_square_debug("Error occurred: %s" % message)
	if square_status_label != null:
		square_status_label.text = "Status: %s" % message


func _on_square_battery_changed(_level: int) -> void:
	_update_square_status_labels()


func _on_square_firmware_changed(_firmware: String) -> void:
	_update_square_status_labels()


func _on_square_ready_changed(_is_ready: bool) -> void:
	_update_square_status_labels()


func _square_debug(message: String) -> void:
	print("%s %s" % [SQUARE_UI_LOG_PREFIX, message])


func update_units(value) -> void:
	const m2ft = 3.28084

	if _units_label != null and is_instance_valid(_units_label):
		if value == PhysicsEnums.Units.IMPERIAL:
			_units_label.text = "Units (Imperial)"
		else:
			_units_label.text = "Units (Metric)"

	# Block spin box signals to prevent _on_*_value_changed from firing
	# during conversion, which would double-write the setting.
	temperature_spin_box.set_block_signals(true)
	altitude_spin_box.set_block_signals(true)

	if value == PhysicsEnums.Units.IMPERIAL:
		if temperature_unit_label != null:
			temperature_unit_label.text = "F"
		var temp_f = GlobalSettings.range_settings.temperature.value * 9.0 / 5.0 + 32.0
		temperature_spin_box.value = temp_f
		GlobalSettings.range_settings.temperature.set_value(temp_f)

		if altitude_unit_label != null:
			altitude_unit_label.text = "ft"
		var alt_ft = GlobalSettings.range_settings.altitude.value * m2ft
		altitude_spin_box.value = alt_ft
		GlobalSettings.range_settings.altitude.set_value(alt_ft)
	else:
		if temperature_unit_label != null:
			temperature_unit_label.text = "C"
		var temp_c = (GlobalSettings.range_settings.temperature.value - 32.0) * 5.0 / 9.0
		temperature_spin_box.value = temp_c
		GlobalSettings.range_settings.temperature.set_value(temp_c)

		if altitude_unit_label != null:
			altitude_unit_label.text = "m"
		var alt_m = GlobalSettings.range_settings.altitude.value / m2ft
		altitude_spin_box.value = alt_m
		GlobalSettings.range_settings.altitude.set_value(alt_m)

	temperature_spin_box.set_block_signals(false)
	altitude_spin_box.set_block_signals(false)


func _create_announcer_toggle_row(label_text: String, prop_name: String, announcer: Node) -> HBoxContainer:
	var btn := CheckButton.new()
	btn.custom_minimum_size = Vector2(72, 48)
	btn.set_pressed_no_signal(bool(announcer.get(prop_name)))
	btn.toggled.connect(func(toggled_on: bool):
		announcer.set(prop_name, toggled_on)
		GlobalSettings.save_settings()
		if prop_name.begins_with("Heckle") or prop_name.begins_with("Announcer"):
			if toggled_on:
				announcer.call("SpeakHecklesEnabled")
			else:
				announcer.call("SpeakHecklesDisabled")
	)
	return _create_toggle_widget(label_text, btn, _get_setting_tooltip(prop_name, label_text))


func _setup_hecklelinks_announcer_section() -> void:
	if not has_node("/root/AnnouncerEngine"):
		return

	var announcer = get_node("/root/AnnouncerEngine")
	var root := $MarginContainer/VBoxContainer/TabContainer/Announcer/MarginContainer/AnnouncerVBox
	
	for child in root.get_children():
		child.queue_free()

	var section := VBoxContainer.new()
	section.name = "AnnouncerSettings"
	section.add_theme_constant_override("separation", 16)

	var title := Label.new()
	title.text = "HeckleLinks Announcer Settings"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	section.add_child(title)

	# --- 1. COURSE PLAY ---
	var course_lbl := Label.new()
	course_lbl.text = "Course Play"
	course_lbl.add_theme_font_size_override("font_size", 18)
	course_lbl.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
	section.add_child(course_lbl)

	var cp_voice = _create_announcer_toggle_row("Announcer Voice", "AnnouncerCoursePlay", announcer)
	var cp_heckle = _create_announcer_toggle_row("Heckling", "HeckleCoursePlay", announcer)
	section.add_child(_create_toggle_grid([cp_voice, cp_heckle], 3))

	var sep1 := HSeparator.new()
	section.add_child(sep1)

	# --- 2. DRIVING RANGE ---
	var range_lbl := Label.new()
	range_lbl.text = "Driving Range"
	range_lbl.add_theme_font_size_override("font_size", 18)
	range_lbl.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
	section.add_child(range_lbl)

	var rg_voice = _create_announcer_toggle_row("Announcer Voice", "AnnouncerRange", announcer)
	var rg_heckle = _create_announcer_toggle_row("Heckling", "HeckleRange", announcer)
	section.add_child(_create_toggle_grid([rg_voice, rg_heckle], 3))

	var sep2 := HSeparator.new()
	section.add_child(sep2)

	# --- 3. MINI GAMES ---
	var mg_lbl := Label.new()
	mg_lbl.text = "Mini Games (Putting & Chipping)"
	mg_lbl.add_theme_font_size_override("font_size", 18)
	mg_lbl.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
	section.add_child(mg_lbl)

	var mg_voice = _create_announcer_toggle_row("Announcer Voice", "AnnouncerMiniGames", announcer)
	var mg_heckle = _create_announcer_toggle_row("Heckling", "HeckleMiniGames", announcer)
	section.add_child(_create_toggle_grid([mg_voice, mg_heckle], 3))

	var sep3 := HSeparator.new()
	section.add_child(sep3)

	# --- 4. VOICE OPTIONS ---
	var voice_header := Label.new()
	voice_header.text = "Voice & Commentary Options"
	voice_header.add_theme_font_size_override("font_size", 18)
	voice_header.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
	section.add_child(voice_header)

	var praise_toggle = _create_announcer_toggle_row("Praise Commentary", "PraiseEnabled", announcer)
	section.add_child(_create_toggle_grid([praise_toggle], 3))

	var voice_row := HBoxContainer.new()
	voice_row.custom_minimum_size = Vector2(0, 52)
	var voice_lbl := Label.new()
	voice_lbl.text = "Voice Locale"
	voice_lbl.add_theme_font_size_override("font_size", 19)
	voice_lbl.custom_minimum_size = Vector2(200, 0)
	voice_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	voice_row.add_child(voice_lbl)
	
	var voice_opt := OptionButton.new()
	voice_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var voices = []
	if announcer.has_method("GetTtsVoices"):
		var voices_arr = announcer.call("GetTtsVoices")
		for i in range(voices_arr.size()):
			var v = voices_arr[i]
			var lang: String = v.get("language", "").to_lower()
			if lang.begins_with("en") or lang.contains("en"):
				voices.append(v)
		if voices.is_empty() and not voices_arr.is_empty():
			for i in range(voices_arr.size()):
				voices.append(voices_arr[i])
				
	if voices.is_empty():
		voices = [
			{"id": "en-US-default", "name": "US English (Default)", "language": "en_US"},
			{"id": "en-GB-default", "name": "British English", "language": "en_GB"},
			{"id": "en-US-southern", "name": "US Southern", "language": "en_US"}
		]
		
	var active_v = announcer.get("ActiveVoice")
	var active_index := 0
	for i in range(voices.size()):
		var v = voices[i]
		var v_id = v.get("id", "")
		var lang = v.get("language", "")
		var v_name = v.get("name", "")
		var label = _get_friendly_accent_name(lang) + " (" + v_name + ")"
		voice_opt.add_item(label)
		voice_opt.set_item_metadata(i, v_id)
		if v_id == active_v:
			active_index = i
			
	if voice_opt.item_count > 0:
		voice_opt.select(active_index)
		
	voice_opt.item_selected.connect(func(idx):
		var chosen_id = voice_opt.get_item_metadata(idx)
		announcer.set("ActiveVoice", chosen_id)
		GlobalSettings.save_settings()
	)
	_setup_touch_option_button(voice_opt)
	_apply_tooltip_to_controls([voice_lbl, voice_opt], _get_setting_tooltip("announcer_voice"))
	voice_row.add_child(voice_opt)
	section.add_child(voice_row)

	# Voice Pitch Slider Row with Touch Stepper
	var pitch_row := HBoxContainer.new()
	pitch_row.custom_minimum_size = Vector2(0, 52)
	pitch_row.add_theme_constant_override("separation", 10)
	pitch_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var pitch_label := Label.new()
	pitch_label.text = "Voice Pitch: %.1f" % announcer.get("Pitch")
	pitch_label.add_theme_font_size_override("font_size", 18)
	pitch_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pitch_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pitch_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pitch_label.tooltip_text = "Voice Pitch"
	pitch_row.add_child(pitch_label)
	
	var pitch_minus_btn := Button.new()
	pitch_minus_btn.text = "－"
	pitch_minus_btn.custom_minimum_size = Vector2(48, 48)
	pitch_minus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(pitch_minus_btn, 8)
	pitch_row.add_child(pitch_minus_btn)
	
	var pitch_slider := HSlider.new()
	pitch_slider.focus_mode = Control.FOCUS_CLICK
	pitch_slider.min_value = 0.5
	pitch_slider.max_value = 2.0
	pitch_slider.step = 0.1
	pitch_slider.value = announcer.get("Pitch")
	pitch_slider.custom_minimum_size = Vector2(140, 48)
	pitch_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pitch_slider.value_changed.connect(func(val):
		announcer.set("Pitch", val)
		pitch_label.text = "Voice Pitch: %.1f" % val
		GlobalSettings.save_settings()
	)
	pitch_row.add_child(pitch_slider)
	
	var pitch_plus_btn := Button.new()
	pitch_plus_btn.text = "＋"
	pitch_plus_btn.custom_minimum_size = Vector2(48, 48)
	pitch_plus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(pitch_plus_btn, 8)
	pitch_row.add_child(pitch_plus_btn)
	
	pitch_minus_btn.pressed.connect(func():
		pitch_slider.value = clamp(pitch_slider.value - 0.1, pitch_slider.min_value, pitch_slider.max_value)
	)
	pitch_plus_btn.pressed.connect(func():
		pitch_slider.value = clamp(pitch_slider.value + 0.1, pitch_slider.min_value, pitch_slider.max_value)
	)
	_apply_tooltip_to_controls([pitch_label, pitch_minus_btn, pitch_slider, pitch_plus_btn], _get_setting_tooltip("announcer_pitch"))

	# Voice Speed/Rate Slider Row with Touch Stepper
	var rate_row := HBoxContainer.new()
	rate_row.custom_minimum_size = Vector2(0, 52)
	rate_row.add_theme_constant_override("separation", 10)
	rate_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var rate_label := Label.new()
	rate_label.text = "Voice Speed: %.1f" % announcer.get("Rate")
	rate_label.add_theme_font_size_override("font_size", 18)
	rate_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rate_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rate_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	rate_label.tooltip_text = "Voice Speed"
	rate_row.add_child(rate_label)
	
	var rate_minus_btn := Button.new()
	rate_minus_btn.text = "－"
	rate_minus_btn.custom_minimum_size = Vector2(48, 48)
	rate_minus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(rate_minus_btn, 8)
	rate_row.add_child(rate_minus_btn)
	
	var rate_slider := HSlider.new()
	rate_slider.focus_mode = Control.FOCUS_CLICK
	rate_slider.min_value = 0.5
	rate_slider.max_value = 2.0
	rate_slider.step = 0.1
	rate_slider.value = announcer.get("Rate")
	rate_slider.custom_minimum_size = Vector2(140, 48)
	rate_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rate_slider.value_changed.connect(func(val):
		announcer.set("Rate", val)
		rate_label.text = "Voice Speed: %.1f" % val
		GlobalSettings.save_settings()
	)
	rate_row.add_child(rate_slider)
	
	var rate_plus_btn := Button.new()
	rate_plus_btn.text = "＋"
	rate_plus_btn.custom_minimum_size = Vector2(48, 48)
	rate_plus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(rate_plus_btn, 8)
	rate_row.add_child(rate_plus_btn)
	
	rate_minus_btn.pressed.connect(func():
		rate_slider.value = clamp(rate_slider.value - 0.1, rate_slider.min_value, rate_slider.max_value)
	)
	rate_plus_btn.pressed.connect(func():
		rate_slider.value = clamp(rate_slider.value + 0.1, rate_slider.min_value, rate_slider.max_value)
	)
	_apply_tooltip_to_controls([rate_label, rate_minus_btn, rate_slider, rate_plus_btn], _get_setting_tooltip("announcer_rate"))

	var announcer_voice_grid = _create_range_grid([pitch_row, rate_row], 2)
	section.add_child(announcer_voice_grid)

	root.add_child(section)


func _get_friendly_accent_name(lang: String) -> String:
	var clean_lang = lang.to_lower().replace("-", "_")
	if clean_lang.begins_with("en_us"):
		return "US Accent"
	elif clean_lang.begins_with("en_gb"):
		return "British Accent"
	elif clean_lang.begins_with("en_au"):
		return "Australian Accent"
	elif clean_lang.begins_with("en_in"):
		return "Indian Accent"
	elif clean_lang.begins_with("en_ca"):
		return "Canadian Accent"
	elif clean_lang.begins_with("en_ie"):
		return "Irish Accent"
	elif clean_lang.begins_with("en_za"):
		return "South African Accent"
	elif clean_lang.begins_with("en_nz"):
		return "New Zealand Accent"
	elif clean_lang.begins_with("en"):
		return "English Accent"
	else:
		return lang.to_upper() + " Accent"


func _create_range_grid(items: Array, columns: int = 2) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 10)
	for item in items:
		if item is Control:
			item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(item)
	var remainder = items.size() % columns
	if remainder > 0:
		for i in range(columns - remainder):
			var dummy := Control.new()
			dummy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(dummy)
	return grid


func _create_spinbox_setting_row(label_text: String, setting_name: String, min_val: float, max_val: float, step: float, suffix: String = "", tooltip: String = "") -> HBoxContainer:
	var row = HBoxContainer.new()
	row.name = label_text.replace(" ", "")
	row.custom_minimum_size = Vector2(0, 52)
	row.add_theme_constant_override("separation", 8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var label = Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 18)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(label)
	
	var setting = GlobalSettings.range_settings.settings[setting_name]
	
	# Minus Button
	var minus_btn = Button.new()
	minus_btn.text = "－"
	minus_btn.custom_minimum_size = Vector2(48, 48)
	minus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(minus_btn, 8)
	row.add_child(minus_btn)
	
	var spinbox = SpinBox.new()
	spinbox.custom_minimum_size = Vector2(100, 48)
	spinbox.focus_mode = Control.FOCUS_CLICK
	spinbox.min_value = min_val
	spinbox.max_value = max_val
	spinbox.step = step
	spinbox.value = setting.value
	
	var line_edit = spinbox.get_line_edit()
	if line_edit != null:
		line_edit.focus_mode = Control.FOCUS_CLICK
		line_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		line_edit.add_theme_font_size_override("font_size", 18)
		ThemeManager.apply_input_style(line_edit, 8)
		
	spinbox.value_changed.connect(func(val):
		setting.set_value(val)
	)
	row.add_child(spinbox)
	
	# Plus Button
	var plus_btn = Button.new()
	plus_btn.text = "＋"
	plus_btn.custom_minimum_size = Vector2(48, 48)
	plus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(plus_btn, 8)
	row.add_child(plus_btn)
	
	minus_btn.pressed.connect(func():
		spinbox.value = clamp(spinbox.value - step, spinbox.min_value, spinbox.max_value)
	)
	plus_btn.pressed.connect(func():
		spinbox.value = clamp(spinbox.value + step, spinbox.min_value, spinbox.max_value)
	)
	
	# Always reserve consistent unit suffix width so "-" / SpinBox / "+" align vertically across rows
	var label2 = Label.new()
	label2.text = suffix
	label2.custom_minimum_size = Vector2(52, 0)
	label2.add_theme_font_size_override("font_size", 18)
	label2.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	label2.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label2)

	var resolved_tip := tooltip if not tooltip.is_empty() else _get_setting_tooltip(setting_name, label_text)
	_apply_tooltip_to_controls([label, minus_btn, spinbox, plus_btn, label2], resolved_tip)
	
	return row


func _find_check_button(node: Node) -> CheckButton:
	if node == null:
		return null
	if node is CheckButton:
		return node
	for child in node.get_children():
		var found = _find_check_button(child)
		if found != null:
			return found
	return null


func _format_static_toggle_row(row: HBoxContainer, label_text: String, tooltip: String = "") -> HBoxContainer:
	if row == null:
		return null
	var label: Label = null
	var check: CheckButton = null
	var to_remove: Array[Node] = []
	for child in row.get_children():
		if child is Label and label == null:
			label = child
		elif child is CheckButton and check == null:
			check = child
		else:
			to_remove.append(child)
	for child in to_remove:
		row.remove_child(child)
		child.queue_free()
	if label != null:
		label.text = label_text
		label.add_theme_font_size_override("font_size", 18)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if check != null:
		check.custom_minimum_size = Vector2(72, 48)
		check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if label != null and check.get_index() < label.get_index():
			row.move_child(check, label.get_index())
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	var resolved_tip := tooltip if not tooltip.is_empty() else label_text
	_apply_tooltip_to_controls([label, check], resolved_tip)
	return row


func _create_toggle_widget(label_text: String, check_btn: CheckButton, tooltip: String = "") -> HBoxContainer:
	var item := HBoxContainer.new()
	item.name = label_text.replace(" ", "")
	item.custom_minimum_size = Vector2(0, 52)
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.add_theme_constant_override("separation", 10)
	
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 18)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.add_child(label)
	
	check_btn.custom_minimum_size = Vector2(72, 48)
	check_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	item.add_child(check_btn)

	var resolved_tip := tooltip if not tooltip.is_empty() else label_text
	_apply_tooltip_to_controls([label, check_btn], resolved_tip)
	
	return item


func _create_toggle_grid(items: Array, columns: int = 3) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 10)
	for item in items:
		if item is Control:
			item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(item)
	var remainder = items.size() % columns
	if remainder > 0:
		for i in range(columns - remainder):
			var dummy := Control.new()
			dummy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(dummy)
	return grid


func _sync_all_toggle_setting_rows() -> void:
	var valid_callbacks: Array[Callable] = []
	for cb in _toggle_setting_sync_callbacks:
		if cb.is_valid():
			cb.call()
			valid_callbacks.append(cb)
	_toggle_setting_sync_callbacks = valid_callbacks


func _create_toggle_setting_row(label_text: String, setting_name: String, tooltip: String = "") -> HBoxContainer:
	var check = CheckButton.new()
	check.custom_minimum_size = Vector2(72, 48)
	var setting = GlobalSettings.range_settings.settings[setting_name]
	check.set_pressed_no_signal(bool(setting.value))
	check.toggled.connect(func(on):
		setting.set_value(on)
	)
	var on_setting_changed = func(val):
		if is_instance_valid(check):
			check.set_pressed_no_signal(bool(val))
	setting.setting_changed.connect(on_setting_changed)
	check.tree_exiting.connect(func():
		if is_instance_valid(setting) and setting.setting_changed.is_connected(on_setting_changed):
			setting.setting_changed.disconnect(on_setting_changed)
	)
	_toggle_setting_sync_callbacks.append(func():
		if is_instance_valid(check):
			check.set_pressed_no_signal(bool(setting.value))
	)
	var resolved_tip := tooltip if not tooltip.is_empty() else _get_setting_tooltip(setting_name, label_text)
	return _create_toggle_widget(label_text, check, resolved_tip)


func _create_fullscreen_setting_row(label_text: String) -> HBoxContainer:
	_fullscreen_check = CheckButton.new()
	_fullscreen_check.custom_minimum_size = Vector2(72, 48)
	_fullscreen_check.focus_mode = Control.FOCUS_ALL
	_fullscreen_check.set_pressed_no_signal(GlobalSettings.is_fullscreen())
	_fullscreen_check.toggled.connect(func(on: bool):
		GlobalSettings.set_fullscreen(on)
	)
	if GlobalSettings.has_signal("fullscreen_changed"):
		if not GlobalSettings.fullscreen_changed.is_connected(_on_global_fullscreen_changed):
			GlobalSettings.fullscreen_changed.connect(_on_global_fullscreen_changed)
	return _create_toggle_widget(label_text, _fullscreen_check, _get_setting_tooltip("fullscreen", label_text))


func _on_displayed_stats_setting_changed(_v) -> void:
	if _is_internal_stats_sync:
		return
	if _stat_check_buttons.is_empty():
		_setup_displayed_stats_section()
	else:
		_sync_displayed_stats_checkboxes()


func _on_global_wind_changed(_spd: float, _dir: float) -> void:
	_sync_wind_slider()


func _on_global_fullscreen_changed(is_fs: bool) -> void:
	if is_instance_valid(_fullscreen_check):
		_fullscreen_check.set_pressed_no_signal(is_fs)


func _create_option_setting_row(label_text: String, setting_name: String, options: Array[String]) -> HBoxContainer:
	var row = HBoxContainer.new()
	row.name = label_text.replace(" ", "")
	row.custom_minimum_size = Vector2(0, 52)

	var label = Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 19)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)

	var opt = OptionButton.new()
	for i in range(options.size()):
		opt.add_item(options[i], i)
	_setup_touch_option_button(opt)

	var setting: Setting = GlobalSettings.range_settings.settings.get(setting_name, null)
	var active_val = ""
	if setting_name == "turn_order_mode" and has_node("/root/MultiplayerManager"):
		var mp_mgr = get_node("/root/MultiplayerManager")
		if "turn_order_mode" in mp_mgr and not str(mp_mgr.turn_order_mode).is_empty():
			active_val = str(mp_mgr.turn_order_mode)
	if active_val.is_empty() and setting != null:
		active_val = str(setting.value)

	for i in range(options.size()):
		if options[i] == active_val:
			opt.selected = i
			break

	opt.focus_mode = Control.FOCUS_ALL
	opt.item_selected.connect(func(index: int):
		var val = options[index]
		if setting != null:
			setting.set_value(val)
		if setting_name == "turn_order_mode" and has_node("/root/MultiplayerManager"):
			var mp_mgr = get_node("/root/MultiplayerManager")
			mp_mgr.turn_order_mode = val
			if mp_mgr.has_method("save_current_match"):
				mp_mgr.save_current_match()
		elif setting_name == "graphics_quality":
			_graphics_quality_changed = true
			_update_graphics_quality_hardware_ui(val)
			if GlobalSettings:
				GlobalSettings.save_settings()
	)
	row.add_child(opt)

	var resolved_tip := _get_setting_tooltip(setting_name)
	if not resolved_tip.is_empty():
		_apply_tooltip_to_controls([label, opt], resolved_tip)

	return row


func _attach_graphics_hardware_tooltips(graphics_row: HBoxContainer, graphics_options: Array[String], _parent_vbox: VBoxContainer) -> void:
	if graphics_row == null:
		return

	var is_mob := MobilePerformance.is_mobile()
	var all_recs_tooltip := MobilePerformance.get_all_graphics_quality_recommendations_tooltip(is_mob)

	var opt: OptionButton = null
	var row_label: Label = null
	for child in graphics_row.get_children():
		if child is OptionButton:
			opt = child
		elif child is Label:
			row_label = child

	_graphics_quality_option_btn = opt

	if row_label != null:
		row_label.mouse_filter = Control.MOUSE_FILTER_STOP
		row_label.tooltip_text = all_recs_tooltip

	# Compact info badge button next to the dropdown (hover for tooltip, click/tap to toggle full hardware guide)
	var info_btn := Button.new()
	info_btn.name = "GraphicsHardwareInfoButton"
	info_btn.text = "?"
	info_btn.custom_minimum_size = Vector2(36, 36)
	info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_btn.focus_mode = Control.FOCUS_ALL
	info_btn.tooltip_text = all_recs_tooltip + "\n\nClick to expand or hide the hardware guide."
	ThemeManager.apply_secondary_button_style(info_btn, 18)
	info_btn.add_theme_font_size_override("font_size", 16)
	info_btn.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)

	# Insert info button right before the OptionButton
	graphics_row.add_child(info_btn)
	if opt != null:
		graphics_row.move_child(info_btn, opt.get_index())
		var popup := opt.get_popup()
		if popup != null:
			for i in range(graphics_options.size()):
				popup.set_item_tooltip(i, MobilePerformance.get_graphics_quality_tooltip(graphics_options[i]))

	# Concise live hardware recommendation line below the Graphics Quality row
	_graphics_hw_hint_label = Label.new()
	_graphics_hw_hint_label.name = "GraphicsHardwareHintLabel"
	_graphics_hw_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_graphics_hw_hint_label.mouse_filter = Control.MOUSE_FILTER_STOP
	ThemeManager.apply_ui_font(_graphics_hw_hint_label, 14, "regular")
	_graphics_hw_hint_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)

	# Collapsible full hardware recommendation guide (great for touchscreens & quick reference)
	_graphics_hw_guide_panel = PanelContainer.new()
	_graphics_hw_guide_panel.name = "GraphicsHardwareGuidePanel"
	_graphics_hw_guide_panel.visible = false
	var guide_style := StyleBoxFlat.new()
	guide_style.bg_color = ThemeManager.COLOR_SURFACE_RECESSED
	guide_style.border_color = ThemeManager.COLOR_BORDER_STRONG
	guide_style.set_border_width_all(1)
	guide_style.set_corner_radius_all(10)
	guide_style.content_margin_left = 14
	guide_style.content_margin_right = 14
	guide_style.content_margin_top = 10
	guide_style.content_margin_bottom = 10
	_graphics_hw_guide_panel.add_theme_stylebox_override("panel", guide_style)

	var guide_vbox := VBoxContainer.new()
	guide_vbox.add_theme_constant_override("separation", 6)
	_graphics_hw_guide_panel.add_child(guide_vbox)

	var guide_title := Label.new()
	guide_title.text = "Hardware Recommendations (Suggested for this device: %s)" % MobilePerformance.get_default_graphics_quality()
	ThemeManager.apply_ui_font(guide_title, 15, "semibold")
	guide_title.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	guide_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_vbox.add_child(guide_title)

	for tier in graphics_options:
		var info := MobilePerformance.get_graphics_quality_hardware_info(tier)
		var tier_lbl := Label.new()
		tier_lbl.text = "• %s — GPU: %s | CPU: %s | RAM: %s | Target: %s" % [
			info["title"], info["gpu"], info["cpu"], info["ram"], info["target"]
		]
		tier_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ThemeManager.apply_ui_font(tier_lbl, 13, "regular")
		tier_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
		guide_vbox.add_child(tier_lbl)

	info_btn.pressed.connect(func():
		if is_instance_valid(_graphics_hw_guide_panel):
			_graphics_hw_guide_panel.visible = not _graphics_hw_guide_panel.visible
	)

	var initial_q := MobilePerformance.get_default_graphics_quality()
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("graphics_quality"):
		initial_q = str(GlobalSettings.range_settings.settings["graphics_quality"].value)
	_update_graphics_quality_hardware_ui(initial_q)


func _update_graphics_quality_hardware_ui(quality: String) -> void:
	var info := MobilePerformance.get_graphics_quality_hardware_info(quality)
	var full_tip := MobilePerformance.get_graphics_quality_tooltip(quality)
	if is_instance_valid(_graphics_quality_option_btn):
		_graphics_quality_option_btn.tooltip_text = full_tip
	if is_instance_valid(_graphics_hw_hint_label):
		_graphics_hw_hint_label.text = "Recommended hardware (%s): %s" % [info["quality"], info["short_hw"]]
		_graphics_hw_hint_label.tooltip_text = full_tip


func _create_slider_setting_row(label_prefix: String, setting_name: String, min_val: float, max_val: float, step: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = label_prefix.replace(" ", "")
	row.custom_minimum_size = Vector2(0, 52)
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var setting = GlobalSettings.range_settings.settings[setting_name]

	var label := Label.new()
	label.text = label_prefix
	ThemeManager.apply_ui_font(label, 16, "semibold")
	label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = label_prefix
	row.add_child(label)

	var minus_btn := Button.new()
	minus_btn.text = "-"
	minus_btn.custom_minimum_size = Vector2(44, 44)
	ThemeManager.apply_mono_font(minus_btn, 18, "bold")
	ThemeManager.apply_nav_button_style(minus_btn, 8)
	row.add_child(minus_btn)

	var slider := HSlider.new()
	slider.focus_mode = Control.FOCUS_CLICK
	slider.min_value = min_val
	slider.max_value = max_val
	slider.step = step
	slider.value = setting.value
	slider.custom_minimum_size = Vector2(140, 44)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_slider_style(slider)
	row.add_child(slider)

	var plus_btn := Button.new()
	plus_btn.text = "+"
	plus_btn.custom_minimum_size = Vector2(44, 44)
	ThemeManager.apply_mono_font(plus_btn, 18, "bold")
	ThemeManager.apply_nav_button_style(plus_btn, 8)
	row.add_child(plus_btn)

	var val_pill := PanelContainer.new()
	val_pill.custom_minimum_size = Vector2(76, 36)
	val_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_glass_pill_style(val_pill, ThemeManager.COLOR_BORDER_STRONG, 8)
	var val_lbl := Label.new()
	val_lbl.text = "%.1f" % float(setting.value)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ThemeManager.apply_mono_font(val_lbl, 14, "bold")
	val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	val_pill.add_child(val_lbl)
	row.add_child(val_pill)

	slider.value_changed.connect(func(val):
		setting.set_value(val)
		val_lbl.text = "%.1f" % float(val)
	)
	minus_btn.pressed.connect(func():
		slider.value = clamp(slider.value - step, slider.min_value, slider.max_value)
	)
	plus_btn.pressed.connect(func():
		slider.value = clamp(slider.value + step, slider.min_value, slider.max_value)
	)

	return row


func _setup_displayed_stats_section() -> void:
	var root := get_node_or_null("MarginContainer/VBoxContainer/TabContainer/Stats/MarginContainer/StatsVBox")
	if root == null:
		return

	_stat_check_buttons.clear()
	_stat_check_button_list.clear()

	for child in root.get_children():
		child.queue_free()

	# --- Header & Instruction Card ---
	var header_card := PanelContainer.new()
	header_card.name = "StatsHeaderCard"
	ThemeManager.apply_card_panel_style(header_card, true, 10, 16, 14, 16, 14)
	
	var header_vbox := VBoxContainer.new()
	header_vbox.add_theme_constant_override("separation", 6)
	
	var header_top_hbox := HBoxContainer.new()
	header_top_hbox.add_theme_constant_override("separation", 8)
	header_top_hbox.add_child(_UIIcons.create_icon_rect("target_reticle", 20, ThemeManager.COLOR_ACCENT_CYAN))
	var header_title := Label.new()
	header_title.text = "On-Screen Displayed Statistics"
	ThemeManager.apply_display_font(header_title, 22, "bold")
	header_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_top_hbox.add_child(header_title)
	
	_stats_count_label = Label.new()
	_stats_count_label.add_theme_font_size_override("font_size", 18)
	header_top_hbox.add_child(_stats_count_label)
	header_vbox.add_child(header_top_hbox)
	
	var header_desc := Label.new()
	header_desc.text = "Select up to %d metrics to display in on-screen tiles during play. You can drag and drop tiles on the range to customize your layout. Only %d stats can be enabled at a time." % [StatDefinitions.MAX_DISPLAYED_STATS, StatDefinitions.MAX_DISPLAYED_STATS]
	header_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_desc.add_theme_font_size_override("font_size", 16)
	header_desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	header_vbox.add_child(header_desc)
	
	header_card.add_child(header_vbox)
	root.add_child(header_card)

	var grid_rows: Array[Array] = []

	# --- Computed Stats Toggle Card (Off by Default) ---
	if GlobalSettings != null and GlobalSettings.range_settings != null and GlobalSettings.range_settings.settings.has("computed_stats_enabled"):
		var comp_card := PanelContainer.new()
		comp_card.name = "ComputedStatsCard"
		ThemeManager.apply_card_panel_style(comp_card, false, 10, 16, 12, 16, 12)

		var comp_vbox := VBoxContainer.new()
		comp_vbox.add_theme_constant_override("separation", 6)

		var comp_toggle_row := _create_toggle_setting_row("Enable Computed Stats (*)", "computed_stats_enabled")
		comp_toggle_row.name = "ComputedStatsToggleRow"
		comp_vbox.add_child(comp_toggle_row)

		var comp_desc := Label.new()
		comp_desc.text = "Off by default. Calculates missing metrics using valid physics relationships (e.g., Smash Factor from Ball & Club Speed, Face to Path, Spin vectors) and active Ball Impact or Golfer Camera tracking (e.g., Club Speed and Angle of Attack). Computed values keep * asterisks * around the stat name."
		comp_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		comp_desc.add_theme_font_size_override("font_size", 14)
		comp_desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
		comp_vbox.add_child(comp_desc)

		comp_card.add_child(comp_vbox)
		root.add_child(comp_card)

		var comp_cb := _find_check_button(comp_toggle_row)
		if comp_cb != null:
			grid_rows.append([comp_cb])

	_update_stats_count_label()

	# --- Categorized Stat Cards ---
	var categories = ["Ball Flight", "Club Delivery", "Trajectory"]
	var cur_row: Array[CheckButton] = []

	for cat in categories:
		var cat_label := Label.new()
		cat_label.text = cat.to_upper() + " METRICS"
		cat_label.add_theme_font_size_override("font_size", 18)
		cat_label.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
		root.add_child(cat_label)

		var cards: Array[Control] = []
		for stat in StatDefinitions.STATS:
			if stat.get("category", "") != cat:
				continue
			var card = _create_stat_card_row(stat)
			cards.append(card)

		var grid = _create_toggle_grid(cards, 3)
		root.add_child(grid)

		var cat_sep := HSeparator.new()
		root.add_child(cat_sep)

	# Group all check buttons into rows of 3 for full 2D grid navigation
	for i in range(_stat_check_button_list.size()):
		cur_row.append(_stat_check_button_list[i])
		if cur_row.size() == 3:
			grid_rows.append(cur_row)
			cur_row = []
	if not cur_row.is_empty():
		grid_rows.append(cur_row)

	_wire_stats_grid_focus(grid_rows)


func _wire_stats_grid_focus(grid_rows: Array[Array]) -> void:
	if grid_rows.is_empty():
		return

	var header_close = get_node_or_null("MarginContainer/VBoxContainer/HeaderHBox/HeaderCloseButton")
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer")
	var edit_hud_layout_btn = get_node_or_null("MarginContainer/VBoxContainer/ButtonsHBox/EditHudLayoutButton")
	var reset_layout_btn = get_node_or_null("MarginContainer/VBoxContainer/ButtonsHBox/ResetLayoutButton")
	var exit_btn = get_node_or_null("MarginContainer/VBoxContainer/ButtonsHBox/ExitButton")
	var close_btn = get_node_or_null("MarginContainer/VBoxContainer/ButtonsHBox/CloseButton")

	for r in range(grid_rows.size()):
		var row: Array = grid_rows[r]
		for c in range(row.size()):
			var btn: CheckButton = row[c] as CheckButton
			if btn == null or not is_instance_valid(btn):
				continue

			# Left / Right navigation within row (prevent horizontal focus bleeding)
			if c > 0:
				btn.focus_neighbor_left = btn.get_path_to(row[c - 1])
			else:
				btn.focus_neighbor_left = btn.get_path_to(btn)

			if c < row.size() - 1:
				btn.focus_neighbor_right = btn.get_path_to(row[c + 1])
			else:
				btn.focus_neighbor_right = btn.get_path_to(btn)

			# Down navigation
			if r < grid_rows.size() - 1:
				var next_row: Array = grid_rows[r + 1]
				var target_c = clampi(c, 0, next_row.size() - 1)
				btn.focus_neighbor_bottom = btn.get_path_to(next_row[target_c])
			else:
				if reset_layout_btn != null and is_instance_valid(reset_layout_btn):
					btn.focus_neighbor_bottom = btn.get_path_to(reset_layout_btn)

			# Up navigation
			if r > 0:
				var prev_row: Array = grid_rows[r - 1]
				var target_c = clampi(c, 0, prev_row.size() - 1)
				btn.focus_neighbor_top = btn.get_path_to(prev_row[target_c])
			else:
				# Top row of stats selection window (r == 0)
				# Connect gui_input so if scrolled down (scroll_vertical > 0),
				# pressing UP pulls up the slider to the top first instead of jumping to top menu items!
				if not btn.gui_input.is_connected(_on_top_stat_button_gui_input):
					btn.gui_input.connect(_on_top_stat_button_gui_input)
				if header_close != null and is_instance_valid(header_close):
					btn.focus_neighbor_top = btn.get_path_to(header_close)
				elif tab_container != null and is_instance_valid(tab_container):
					btn.focus_neighbor_top = btn.get_path_to(tab_container)

	# Wire bottom buttons back up to last row of stats
	var last_row: Array = grid_rows.back()
	if not last_row.is_empty():
		if edit_hud_layout_btn != null and is_instance_valid(edit_hud_layout_btn):
			edit_hud_layout_btn.focus_neighbor_top = edit_hud_layout_btn.get_path_to(last_row[0])
		if reset_layout_btn != null and is_instance_valid(reset_layout_btn):
			reset_layout_btn.focus_neighbor_top = reset_layout_btn.get_path_to(last_row[0])
		if exit_btn != null and is_instance_valid(exit_btn):
			var mid_c = clampi(1, 0, last_row.size() - 1)
			exit_btn.focus_neighbor_top = exit_btn.get_path_to(last_row[mid_c])
		if close_btn != null and is_instance_valid(close_btn):
			var right_c = last_row.size() - 1
			close_btn.focus_neighbor_top = close_btn.get_path_to(last_row[right_c])


func _on_top_stat_button_gui_input(ev: InputEvent) -> void:
	if ev.is_action_pressed("ui_up") or (ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_DPAD_UP and ev.pressed) or (ev is InputEventJoypadMotion and ev.axis == JOY_AXIS_LEFT_Y and ev.axis_value <= -0.5):
		var stats_scroll = get_node_or_null("MarginContainer/VBoxContainer/TabContainer/Stats") as ScrollContainer
		if stats_scroll != null and stats_scroll.scroll_vertical > 0:
			stats_scroll.scroll_vertical = 0
			get_viewport().set_input_as_handled()


func _sync_displayed_stats_checkboxes() -> void:
	if not (GlobalSettings and GlobalSettings.range_settings and "displayed_stats" in GlobalSettings.range_settings):
		return
	var active_stats: Array = GlobalSettings.range_settings.displayed_stats.value
	for s_id in _stat_check_buttons:
		var cb: CheckButton = _stat_check_buttons[s_id]
		if is_instance_valid(cb):
			cb.set_pressed_no_signal(active_stats.has(s_id))
	_update_stats_count_label()


func _update_stats_count_label() -> void:
	if _stats_count_label == null:
		return
	var active_count: int = GlobalSettings.range_settings.displayed_stats.value.size()
	var max_count := StatDefinitions.MAX_DISPLAYED_STATS
	_stats_count_label.text = "Active: %d / %d (Max %d)" % [active_count, max_count, max_count]
	if active_count >= max_count:
		_stats_count_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	else:
		_stats_count_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.6))


func _create_stat_card_row(stat: Dictionary) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_card_panel_style(card, false, 8, 16, 12, 16, 12)
	
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	var text_vbox := VBoxContainer.new()
	text_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_vbox.add_theme_constant_override("separation", 4)
	
	var title_hbox := HBoxContainer.new()
	title_hbox.add_theme_constant_override("separation", 10)
	
	var title_lbl := Label.new()
	title_lbl.text = str(stat.get("name", ""))
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	title_hbox.add_child(title_lbl)
	
	var u_str = str(stat.get("units_imperial", ""))
	var short_badge := Label.new()
	short_badge.text = "[Tile: %s | %s]" % [str(stat.get("short_label", "")), u_str]
	short_badge.add_theme_font_size_override("font_size", 14)
	short_badge.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DIM)
	title_hbox.add_child(short_badge)
	
	text_vbox.add_child(title_hbox)
	text_vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	
	hbox.add_child(text_vbox)
	
	var check_btn := CheckButton.new()
	check_btn.custom_minimum_size = Vector2(72, 48)
	check_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var stat_id := str(stat.get("id", ""))
	var active_stats: Array = GlobalSettings.range_settings.displayed_stats.value
	check_btn.set_pressed_no_signal(active_stats.has(stat_id))
	
	check_btn.toggled.connect(func(toggled_on: bool):
		_on_stat_toggled(stat_id, toggled_on, check_btn)
	)
	
	_stat_check_buttons[stat_id] = check_btn
	_stat_check_button_list.append(check_btn)

	hbox.add_child(check_btn)
	card.add_child(hbox)

	var stat_desc := str(stat.get("description", ""))
	var stat_tip := stat_desc if not stat_desc.is_empty() else str(stat.get("name", ""))
	_apply_tooltip_to_controls([card, title_lbl, short_badge, check_btn], stat_tip)
	return card


func _on_stat_toggled(stat_id: String, toggled_on: bool, btn: CheckButton) -> void:
	var active_stats: Array = GlobalSettings.range_settings.displayed_stats.value.duplicate()
	if toggled_on:
		if active_stats.size() >= StatDefinitions.MAX_DISPLAYED_STATS:
			# Max limit reached! Revert toggle and display modal warning prompt
			btn.set_pressed_no_signal(false)
			_show_stat_limit_popup()
			return
		if not active_stats.has(stat_id):
			active_stats.append(stat_id)
	else:
		active_stats.erase(stat_id)
		
	_is_internal_stats_sync = true
	GlobalSettings.range_settings.displayed_stats.set_value(active_stats)
	GlobalSettings.save_settings()
	_is_internal_stats_sync = false
	_update_stats_count_label()


func _show_stat_limit_popup() -> void:
	if _stat_limit_modal != null and is_instance_valid(_stat_limit_modal):
		if _stat_limit_modal.has_method("close"):
			_stat_limit_modal.close()
		else:
			_stat_limit_modal.queue_free()
		_stat_limit_modal = null

	var modal := _UIModalFrame.new()
	modal.name = "StatLimitOverlay"
	modal.configure("Maximum Display Limit Reached", "warning", 520.0, ThemeManager.COLOR_ACCENT_GOLD)
	var msg := Label.new()
	msg.text = "You can display a maximum of %d stats on screen at a time.\n\nPlease disable one of your currently enabled stats before enabling this one to keep it at %d total displayed stats." % [StatDefinitions.MAX_DISPLAYED_STATS, StatDefinitions.MAX_DISPLAYED_STATS]
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(msg, 15, "regular")
	msg.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	modal.body_container.add_child(msg)
	var ok_btn := modal.add_footer_button("Got It", "primary", func():
		modal.close()
		_stat_limit_modal = null
	, 140.0)
	add_child(modal)
	modal.open(ok_btn)
	_stat_limit_modal = modal


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	# If Key/Joy Listening Modal active, intercept in _input before GUI consumes it
	if _rebind_modal != null and is_instance_valid(_rebind_modal):
		if _rebind_mode == "joy":
			if (event is InputEventJoypadButton and event.pressed) or (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventJoypadMotion and ((event as InputEventJoypadMotion).axis == JOY_AXIS_TRIGGER_LEFT or (event as InputEventJoypadMotion).axis == JOY_AXIS_TRIGGER_RIGHT) and (event as InputEventJoypadMotion).axis_value > 0.5):
				_handle_rebind_joy_event(event, _rebind_action_name, _rebind_modal)
				get_viewport().set_input_as_handled()
				return
		else:
			if event is InputEventKey and event.pressed and not event.echo:
				_handle_rebind_key_event(event, _rebind_action_name, _rebind_modal)
				get_viewport().set_input_as_handled()
				return


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	# 1. Conflict Confirmation Modal active
	if _rebind_conflict_modal != null and is_instance_valid(_rebind_conflict_modal):
		if event.is_action_pressed("ui_cancel"):
			_rebind_conflict_modal.queue_free()
			_rebind_conflict_modal = null
			get_viewport().set_input_as_handled()
			return
		return

	# If Rebind Modal active, handled by _input
	if _rebind_modal != null and is_instance_valid(_rebind_modal):
		return

	# 2. Dismiss Stat Limit Modal if active
	if _stat_limit_modal != null and is_instance_valid(_stat_limit_modal):
		if event.is_action_pressed("ui_cancel"):
			_stat_limit_modal.queue_free()
			_stat_limit_modal = null
			get_viewport().set_input_as_handled()
			return

	# 3. Close Settings via B button, Escape, or Settings toggle action
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("settings"):
		request_close()
		get_viewport().set_input_as_handled()
		return

	# 4. Tab cycling with LB / RB (Joypad shoulders) when in settings
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer") as TabContainer
	if tab_container != null and tab_container.is_visible_in_tree():
		if event is InputEventJoypadButton and event.pressed:
			var btn_idx = (event as InputEventJoypadButton).button_index
			if btn_idx == JOY_BUTTON_LEFT_SHOULDER:
				var prev_tab = (tab_container.current_tab - 1 + tab_container.get_tab_count()) % tab_container.get_tab_count()
				tab_container.current_tab = prev_tab
				call_deferred("_focus_first_in_current_tab")
				get_viewport().set_input_as_handled()
				return
			elif btn_idx == JOY_BUTTON_RIGHT_SHOULDER:
				var next_tab = (tab_container.current_tab + 1) % tab_container.get_tab_count()
				tab_container.current_tab = next_tab
				call_deferred("_focus_first_in_current_tab")
				get_viewport().set_input_as_handled()
				return

		# 5. Controller Right Stick vertical scrolling for scrollable tabs
		if event is InputEventJoypadMotion and event.axis == JOY_AXIS_RIGHT_Y:
			if abs(event.axis_value) >= 0.2:
				var cur_scroll = tab_container.get_current_tab_control() as ScrollContainer
				if cur_scroll != null:
					cur_scroll.scroll_vertical += int(event.axis_value * 18.0)
					get_viewport().set_input_as_handled()
					return

		# 6. Analog Triggers (LT / RT) for list page scrolling
		if event is InputEventJoypadMotion:
			var motion_ev = event as InputEventJoypadMotion
			if motion_ev.axis == JOY_AXIS_TRIGGER_LEFT and motion_ev.axis_value > 0.6:
				var cur_scroll = tab_container.get_current_tab_control() as ScrollContainer
				if cur_scroll != null:
					var page_h := int(max(cur_scroll.size.y * 0.7, 120.0))
					cur_scroll.scroll_vertical = max(0, cur_scroll.scroll_vertical - page_h)
					get_viewport().set_input_as_handled()
					return
			elif motion_ev.axis == JOY_AXIS_TRIGGER_RIGHT and motion_ev.axis_value > 0.6:
				var cur_scroll = tab_container.get_current_tab_control() as ScrollContainer
				if cur_scroll != null:
					var page_h := int(max(cur_scroll.size.y * 0.7, 120.0))
					cur_scroll.scroll_vertical += page_h
					get_viewport().set_input_as_handled()
					return

		# 7. Controller directional focus fallback so focus never gets stuck at region edges
		var is_dir := event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right") or event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")
		if is_dir:
			var vp := get_viewport()
			var focus_owner: Control = vp.gui_get_focus_owner() if vp != null else null
			if focus_owner == null or not is_ancestor_of(focus_owner):
				_focus_first_in_current_tab()
				if vp != null:
					vp.set_input_as_handled()
				return

			var buttons_hbox := get_node_or_null("MarginContainer/VBoxContainer/ButtonsHBox")
			var header_hbox := get_node_or_null("MarginContainer/VBoxContainer/HeaderHBox")
			var in_sidebar := _sidebar_rail != null and is_instance_valid(_sidebar_rail) and _sidebar_rail.is_ancestor_of(focus_owner)
			var in_tab := tab_container.is_ancestor_of(focus_owner)
			var in_buttons := buttons_hbox != null and buttons_hbox.is_ancestor_of(focus_owner)
			var in_header := header_hbox != null and header_hbox.is_ancestor_of(focus_owner)

			if event.is_action_pressed("ui_left") and (in_tab or in_buttons):
				if _sidebar_rail != null and _sidebar_rail.is_visible_in_tree() and not _sidebar_buttons.is_empty():
					var idx := clampi(tab_container.current_tab, 0, _sidebar_buttons.size() - 1)
					if is_instance_valid(_sidebar_buttons[idx]):
						_sidebar_buttons[idx].grab_focus()
						vp.set_input_as_handled()
						return
			elif event.is_action_pressed("ui_right") and in_sidebar:
				_focus_first_in_current_tab()
				vp.set_input_as_handled()
				return
			elif event.is_action_pressed("ui_down") and in_tab:
				if buttons_hbox != null and KeybindingManager.focus_first_control(buttons_hbox):
					vp.set_input_as_handled()
					return
			elif event.is_action_pressed("ui_down") and in_header:
				_focus_first_in_current_tab()
				vp.set_input_as_handled()
				return
			elif event.is_action_pressed("ui_up") and in_tab:
				if header_hbox != null and KeybindingManager.focus_first_control(header_hbox):
					vp.set_input_as_handled()
					return
			elif event.is_action_pressed("ui_up") and in_buttons:
				_focus_first_in_current_tab()
				vp.set_input_as_handled()
				return


func _on_gui_focus_changed(control: Control) -> void:
	if _focus_hint_label == null or not is_instance_valid(_focus_hint_label):
		return
	if not is_visible_in_tree():
		return
	var tip := ""
	var curr: Node = control
	while curr != null and curr != self:
		if curr is Control and not (curr as Control).tooltip_text.is_empty():
			tip = (curr as Control).tooltip_text
			break
		curr = curr.get_parent()
	if tip.is_empty():
		_focus_hint_label.text = "Highlight or hover any setting to view its description  •  LB/RB: Switch Tab  •  B/Esc: Close"
		_focus_hint_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SECONDARY)
	else:
		_focus_hint_label.text = tip
		_focus_hint_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)


func _focus_first_in_current_tab() -> void:
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer") as TabContainer
	if tab_container == null:
		return
	var cur_tab = tab_container.get_current_tab_control()
	if cur_tab != null:
		KeybindingManager.focus_first_control(cur_tab)


func _create_physics_section_card(title_text: String, desc_text: String) -> Dictionary:
	return _create_section_card(title_text, desc_text, ThemeManager.COLOR_ACCENT_EMERALD)


func _create_physics_multiplier_row(
	label_prefix: String,
	setting_name: String,
	min_val: float,
	max_val: float,
	step: float,
	description: String = "",
	slider_node_name: String = "",
	value_format: String = "%.2fx"
) -> VBoxContainer:
	var wrapper := VBoxContainer.new()
	wrapper.name = setting_name + "_Container"
	wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrapper.add_theme_constant_override("separation", 4)

	var row := HBoxContainer.new()
	row.name = setting_name + "_Row"
	row.custom_minimum_size = Vector2(0, 52)
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var setting: Setting = GlobalSettings.range_settings.settings[setting_name]

	var label := Label.new()
	label.name = setting_name + "_Label"
	label.text = label_prefix
	ThemeManager.apply_ui_font(label, 16, "semibold")
	label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = description if not description.is_empty() else label_prefix
	row.add_child(label)

	var minus_btn := Button.new()
	minus_btn.text = "-"
	minus_btn.custom_minimum_size = Vector2(44, 44)
	ThemeManager.apply_mono_font(minus_btn, 18, "bold")
	ThemeManager.apply_nav_button_style(minus_btn, 8)
	row.add_child(minus_btn)

	var slider := HSlider.new()
	slider.focus_mode = Control.FOCUS_CLICK
	slider.name = slider_node_name if not slider_node_name.is_empty() else (setting_name + "_Slider")
	slider.min_value = min_val
	slider.max_value = max_val
	slider.step = step
	slider.value = float(setting.value)
	slider.custom_minimum_size = Vector2(140, 44)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_slider_style(slider)
	row.add_child(slider)

	var plus_btn := Button.new()
	plus_btn.text = "+"
	plus_btn.custom_minimum_size = Vector2(44, 44)
	ThemeManager.apply_mono_font(plus_btn, 18, "bold")
	ThemeManager.apply_nav_button_style(plus_btn, 8)
	row.add_child(plus_btn)

	var val_pill := PanelContainer.new()
	val_pill.custom_minimum_size = Vector2(84, 36)
	val_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_glass_pill_style(val_pill, ThemeManager.COLOR_BORDER_STRONG, 8)
	var val_lbl := Label.new()
	val_lbl.text = value_format % float(setting.value)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ThemeManager.apply_mono_font(val_lbl, 14, "bold")
	val_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	val_pill.add_child(val_lbl)
	row.add_child(val_pill)

	slider.value_changed.connect(func(val: float):
		setting.set_value(val)
		val_lbl.text = value_format % val
		if _physics_reset_status_lbl != null:
			_physics_reset_status_lbl.text = ""
	)
	minus_btn.pressed.connect(func():
		slider.value = clamp(snappedf(slider.value - step, step), slider.min_value, slider.max_value)
	)
	plus_btn.pressed.connect(func():
		slider.value = clamp(snappedf(slider.value + step, step), slider.min_value, slider.max_value)
	)

	_physics_ui_sync_callbacks.append(func():
		var cur_val := float(setting.value)
		slider.set_value_no_signal(cur_val)
		val_lbl.text = value_format % cur_val
	)

	wrapper.add_child(row)

	var resolved_tip := description if not description.is_empty() else label_prefix
	_apply_tooltip_to_controls([label, minus_btn, slider, plus_btn, val_pill], resolved_tip)

	return wrapper


func _sync_all_physics_controls() -> void:
	for cb in _physics_ui_sync_callbacks:
		if cb.is_valid():
			cb.call()
	_sync_wind_slider()


func _setup_physics_section() -> void:
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer")
	if tab_container == null:
		return

	_physics_ui_sync_callbacks.clear()

	var scroll: ScrollContainer = tab_container.get_node_or_null("Physics")
	if scroll == null:
		scroll = ScrollContainer.new()
		scroll.name = "Physics"
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.follow_focus = true
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		tab_container.add_child(scroll)
		var t_idx = scroll.get_index()
		tab_container.set_tab_title(t_idx, "Physics")

	for c in scroll.get_children():
		c.queue_free()

	ThemeManager.apply_scroll_container_style(scroll, 28)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", _get_tab_scroll_margin_right(scroll))
	margin.add_theme_constant_override("margin_bottom", 16)
	scroll.add_child(margin)

	var root := VBoxContainer.new()
	root.name = "PhysicsVBox"
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)

	# --- Header & Reset to Defaults Card ---
	var header_card := PanelContainer.new()
	header_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_card_panel_style(header_card, true, 10, 16, 14, 16, 14)

	var header_hbox := HBoxContainer.new()
	header_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_hbox.add_theme_constant_override("separation", 16)
	header_card.add_child(header_hbox)

	var header_text_vbox := VBoxContainer.new()
	header_text_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_text_vbox.add_theme_constant_override("separation", 6)
	header_hbox.add_child(header_text_vbox)

	var header_title := Label.new()
	header_title.text = "Ball & Course Physics Tuning"
	header_title.add_theme_font_size_override("font_size", 23)
	header_title.add_theme_color_override("font_color", Color(0.85, 0.96, 0.88))
	header_text_vbox.add_child(header_title)

	var header_desc := Label.new()
	header_desc.text = "Adjust aerodynamics, side spin, turf resistances, bounce, slope gravity, wind, and ball calibration. All tuning multipliers default to 1.00x for realistic calibrated physics."
	header_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_desc.add_theme_font_size_override("font_size", 15)
	header_desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	header_text_vbox.add_child(header_desc)

	_physics_reset_status_lbl = Label.new()
	_physics_reset_status_lbl.name = "PhysicsResetStatusLabel"
	_physics_reset_status_lbl.text = ""
	_physics_reset_status_lbl.add_theme_font_size_override("font_size", 15)
	_physics_reset_status_lbl.add_theme_color_override("font_color", Color(0.55, 0.95, 0.65))
	header_text_vbox.add_child(_physics_reset_status_lbl)

	var reset_physics_btn := Button.new()
	reset_physics_btn.name = "ResetPhysicsDefaultsButton"
	reset_physics_btn.text = "Reset Physics to Defaults"
	reset_physics_btn.custom_minimum_size = Vector2(260, 52)
	reset_physics_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ThemeManager.apply_danger_button_style(reset_physics_btn, 8)
	_UIIcons.apply_button_icon(reset_physics_btn, "refresh", 16, ThemeManager.COLOR_TEXT_PRIMARY)
	reset_physics_btn.pressed.connect(func():
		GlobalSettings.reset_physics_defaults()
		_sync_all_physics_controls()
		if _physics_reset_status_lbl != null:
			_physics_reset_status_lbl.text = "All physics settings reset to defaults."
		_UIToast.show_toast(self, "Physics settings reset to defaults", "info", 2.2)
	)
	header_hbox.add_child(reset_physics_btn)
	root.add_child(header_card)

	# --- Section 1: Aerodynamics & Spin ---
	var aero_sec = _create_physics_section_card(
		"Aerodynamics & Spin",
		"Tune in-flight air drag, backspin lift, side-spin curvature, and tree canopy drag."
	)
	var aero_vbox: VBoxContainer = aero_sec["vbox"]
	var air_res_row = _create_physics_multiplier_row(
		"Air Resistance (Drag)", "physics_air_resistance", 0.50, 2.00, 0.05,
		"Higher values increase air drag and shorten carry; lower values make shots fly farther."
	)
	var lift_row = _create_physics_multiplier_row(
		"Lift / Backspin Carry", "physics_lift_scale", 0.50, 2.00, 0.05,
		"Controls vertical Magnus lift from backspin (higher = taller apex and more float)."
	)
	var side_spin_row = _create_physics_multiplier_row(
		"Side Spin Effect (Slice / Hook)", "shot_curve_sensitivity", 0.00, 2.00, 0.05,
		"Scales left/right curve from spin axis tilt (0.00x = straight, 1.00x = TrackMan calibrated).",
		"ShotCurveSensitivitySlider"
	)
	var foliage_row = _create_physics_multiplier_row(
		"Tree Foliage Damping", "physics_foliage_damping", 0.00, 2.50, 0.05,
		"Controls how much tree leaves slow down the ball (0.00x = no leaf drag)."
	)
	aero_vbox.add_child(_create_range_grid([air_res_row, lift_row, side_spin_row, foliage_row], 2))
	root.add_child(aero_sec["card"])

	# --- Section 2: Surface Resistances & Turf Physics ---
	var surf_sec = _create_physics_section_card(
		"Surface Resistances & Turf",
		"Fine-tune ground friction for each surface type, green speed, bounce firmness, spinback, and slope break."
	)
	var surf_vbox: VBoxContainer = surf_sec["vbox"]
	var fairway_res_row = _create_physics_multiplier_row(
		"Fairway Resistance", "physics_fairway_resistance", 0.25, 2.50, 0.05,
		"Higher = softer fairway with less rollout; lower = firmer fairway with longer rollout."
	)
	var rough_res_row = _create_physics_multiplier_row(
		"Rough Resistance", "physics_rough_resistance", 0.25, 2.50, 0.05,
		"Controls grass friction and stopping power in the rough."
	)
	var green_res_row = _create_physics_multiplier_row(
		"Green Resistance", "physics_green_resistance", 0.25, 2.50, 0.05,
		"Fine-tunes rolling & sliding friction on putting greens."
	)
	var bunker_res_row = _create_physics_multiplier_row(
		"Bunker / Sand Resistance", "physics_bunker_resistance", 0.25, 2.50, 0.05,
		"Controls how quickly the ball slows down in sand bunkers."
	)
	var green_speed_row = _create_physics_multiplier_row(
		"Green Speed (Stimp)", "green_speed", 5.0, 16.0, 0.5,
		"Stimpmeter rating for greens (default 10.0; higher = faster putts).",
		"GreenSpeedSlider",
		"%.1f"
	)
	var spinback_row = _create_physics_multiplier_row(
		"Spinback / Check Response", "physics_spinback_scale", 0.00, 2.50, 0.05,
		"Scales how strongly high-spin approach shots check up or zip back on impact."
	)
	var bounce_row = _create_physics_multiplier_row(
		"Bounce / Turf Firmness", "physics_bounce_scale", 0.50, 1.50, 0.05,
		"Higher = livelier, firmer bounces; lower = softer, deadened landings."
	)
	var slope_row = _create_physics_multiplier_row(
		"Slope / Break Gravity", "physics_slope_scale", 0.00, 2.50, 0.05,
		"Controls how strongly terrain and green slopes pull rolling balls (0.00x = flat break)."
	)
	surf_vbox.add_child(_create_range_grid([
		fairway_res_row,
		rough_res_row,
		green_res_row,
		bunker_res_row,
		green_speed_row,
		spinback_row,
		bounce_row,
		slope_row
	], 2))

	var ball_rollout_toggle = _create_toggle_setting_row("Ball Rollout", "ball_rollout_enabled")
	var rollout_check = _find_check_button(ball_rollout_toggle)
	if rollout_check != null:
		_physics_ui_sync_callbacks.append(func():
			rollout_check.set_pressed_no_signal(bool(GlobalSettings.range_settings.ball_rollout_enabled.value))
		)
	surf_vbox.add_child(_create_toggle_grid([ball_rollout_toggle], 3))

	# Move existing Range Surface Type row from GameplayVBox into Surface card
	var gameplay_vbox = get_node_or_null("MarginContainer/VBoxContainer/TabContainer/Gameplay/MarginContainer/GameplayVBox")
	if gameplay_vbox != null:
		var surface_row = gameplay_vbox.get_node_or_null("SurfaceType") as HBoxContainer
		if surface_row != null:
			surface_row.get_parent().remove_child(surface_row)
			surface_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			surf_vbox.add_child(surface_row)
			_physics_ui_sync_callbacks.append(func():
				if surface_option != null:
					var s_id: int = int(GlobalSettings.range_settings.surface_type.value)
					var s_idx := surface_option.get_item_index(s_id)
					if s_idx >= 0:
						surface_option.select(s_idx)
			)

	root.add_child(surf_sec["card"])

	# --- Section 3: Environment & Wind ---
	var env_sec = _create_physics_section_card(
		"Environment & Wind",
		"Configure wind simulation, temperature, and elevation altitude affecting air density."
	)
	var env_vbox: VBoxContainer = env_sec["vbox"]

	var wind_toggle_row = _create_toggle_setting_row("Wind Simulation", "wind_enabled")
	env_vbox.add_child(_create_toggle_grid([wind_toggle_row], 3))

	var wind_slider_container = VBoxContainer.new()
	wind_slider_container.name = "WindSliderContainer"
	wind_slider_container.add_theme_constant_override("separation", 6)
	wind_slider_container.visible = bool(GlobalSettings.range_settings.wind_enabled.value)

	var wind_slider_row = HBoxContainer.new()
	wind_slider_row.name = "WindSliderRow"
	wind_slider_row.custom_minimum_size = Vector2(0, 52)
	wind_slider_row.add_theme_constant_override("separation", 10)

	_wind_slider_lbl = Label.new()
	var init_spd: float = GlobalSettings.current_wind_speed_mph
	if init_spd <= 0.0:
		_wind_slider_lbl.text = "Wind Speed: 0 MPH (Calm)"
	else:
		_wind_slider_lbl.text = "Wind Speed: %d MPH" % int(init_spd)
	_wind_slider_lbl.add_theme_font_size_override("font_size", 19)
	_wind_slider_lbl.custom_minimum_size = Vector2(300, 0)
	_wind_slider_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	wind_slider_row.add_child(_wind_slider_lbl)

	var wind_minus_btn = Button.new()
	wind_minus_btn.text = "－"
	wind_minus_btn.custom_minimum_size = Vector2(48, 48)
	wind_minus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(wind_minus_btn, 8)
	wind_slider_row.add_child(wind_minus_btn)

	_wind_slider = HSlider.new()
	_wind_slider.focus_mode = Control.FOCUS_CLICK
	_wind_slider.name = "WindSpeedSlider"
	_wind_slider.min_value = 0.0
	_wind_slider.max_value = 35.0
	_wind_slider.step = 1.0
	_wind_slider.value = init_spd
	_wind_slider.custom_minimum_size = Vector2(180, 48)
	_wind_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wind_slider_row.add_child(_wind_slider)

	var wind_plus_btn = Button.new()
	wind_plus_btn.text = "＋"
	wind_plus_btn.custom_minimum_size = Vector2(48, 48)
	wind_plus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(wind_plus_btn, 8)
	wind_slider_row.add_child(wind_plus_btn)

	_apply_tooltip_to_controls([_wind_slider_lbl, wind_minus_btn, _wind_slider, wind_plus_btn], _get_setting_tooltip("wind_speed"))

	wind_slider_container.add_child(wind_slider_row)

	_wind_slider.value_changed.connect(func(val: float):
		GlobalSettings.set_wind_speed_mph(val)
		if _wind_slider_lbl != null:
			if val <= 0.0:
				_wind_slider_lbl.text = "Wind Speed: 0 MPH (Calm)"
			else:
				_wind_slider_lbl.text = "Wind Speed: %d MPH" % int(val)
	)
	wind_minus_btn.pressed.connect(func():
		_wind_slider.value = clamp(_wind_slider.value - 1.0, _wind_slider.min_value, _wind_slider.max_value)
	)
	wind_plus_btn.pressed.connect(func():
		_wind_slider.value = clamp(_wind_slider.value + 1.0, _wind_slider.min_value, _wind_slider.max_value)
	)

	var wind_check = _find_check_button(wind_toggle_row)
	if wind_check != null:
		wind_check.toggled.connect(func(toggled_on: bool):
			wind_slider_container.visible = toggled_on
			if toggled_on:
				_sync_wind_slider()
		)
		_physics_ui_sync_callbacks.append(func():
			var w_on := bool(GlobalSettings.range_settings.wind_enabled.value)
			wind_check.set_pressed_no_signal(w_on)
			wind_slider_container.visible = w_on
		)

	if not GlobalSettings.wind_changed.is_connected(_on_global_wind_changed):
		GlobalSettings.wind_changed.connect(_on_global_wind_changed)

	env_vbox.add_child(wind_slider_container)

	# Move Temperature & Altitude rows from GameplayVBox into Environment card
	if gameplay_vbox != null:
		var temp_row = gameplay_vbox.get_node_or_null("Temperature") as HBoxContainer
		var alt_row = gameplay_vbox.get_node_or_null("Altitude") as HBoxContainer
		var env_spin_rows: Array = []
		for r in [temp_row, alt_row]:
			if r != null:
				r.get_parent().remove_child(r)
				r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var lbl = r.get_node_or_null("Label")
				if lbl != null:
					lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				var ctrl = r.get_node_or_null("Control3")
				if ctrl != null:
					r.remove_child(ctrl)
					ctrl.queue_free()
				env_spin_rows.append(r)
		if not env_spin_rows.is_empty():
			env_vbox.add_child(_create_range_grid(env_spin_rows, 2))
		_physics_ui_sync_callbacks.append(func():
			if temperature_spin_box != null:
				temperature_spin_box.set_value_no_signal(float(GlobalSettings.range_settings.temperature.value))
			if altitude_spin_box != null:
				altitude_spin_box.set_value_no_signal(float(GlobalSettings.range_settings.altitude.value))
		)

	root.add_child(env_sec["card"])

	# --- Section 4: Ball & Launch Calibration ---
	var ball_sec = _create_physics_section_card(
		"Ball & Launch Calibration",
		"Select golf ball physics profile, fine-tune launch monitor power, and configure foam practice ball boost."
	)
	var ball_vbox: VBoxContainer = ball_sec["vbox"]

	# Move BallType row from GameplayVBox
	if gameplay_vbox != null:
		var ball_type_row = gameplay_vbox.get_node_or_null("BallType") as HBoxContainer
		if ball_type_row != null:
			ball_type_row.get_parent().remove_child(ball_type_row)
			ball_type_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ball_vbox.add_child(ball_type_row)
			_physics_ui_sync_callbacks.append(func():
				if ball_type_option != null:
					var b_id: int = int(GlobalSettings.range_settings.ball_type.value)
					if b_id >= 0 and b_id < ball_type_option.item_count:
						ball_type_option.select(b_id)
			)

	# Power Calibration (moved from Gameplay)
	var power_sep = HSeparator.new()
	ball_vbox.add_child(power_sep)

	var power_title = Label.new()
	power_title.text = "Power Calibration"
	power_title.add_theme_font_size_override("font_size", 19)
	power_title.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	ball_vbox.add_child(power_title)

	var power_slider_container = VBoxContainer.new()
	power_slider_container.name = "PowerCalibrationContainer"
	power_slider_container.add_theme_constant_override("separation", 6)

	var power_setting = GlobalSettings.range_settings.power_calibration_percent
	var power_slider_row = HBoxContainer.new()
	power_slider_row.name = "PowerCalibrationRow"
	power_slider_row.custom_minimum_size = Vector2(0, 52)
	power_slider_row.add_theme_constant_override("separation", 10)
	power_slider_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var format_power_label = func(val: float) -> String:
		if is_zero_approx(val):
			return "Power Adjust: 0%"
		return "Power Adjust: %+.0f%%" % val

	var power_slider_lbl = Label.new()
	power_slider_lbl.name = "PowerCalibrationLabel"
	power_slider_lbl.text = format_power_label.call(float(power_setting.value))
	power_slider_lbl.add_theme_font_size_override("font_size", 18)
	power_slider_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	power_slider_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	power_slider_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	power_slider_lbl.tooltip_text = "Power Calibration"
	power_slider_row.add_child(power_slider_lbl)

	var power_minus_btn = Button.new()
	power_minus_btn.name = "PowerCalibrationMinusBtn"
	power_minus_btn.text = "－"
	power_minus_btn.custom_minimum_size = Vector2(48, 48)
	power_minus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(power_minus_btn, 8)
	power_slider_row.add_child(power_minus_btn)

	var power_slider = HSlider.new()
	power_slider.focus_mode = Control.FOCUS_CLICK
	power_slider.name = "PowerCalibrationSlider"
	power_slider.min_value = -10.0
	power_slider.max_value = 10.0
	power_slider.step = 1.0
	power_slider.value = float(power_setting.value)
	power_slider.custom_minimum_size = Vector2(140, 48)
	power_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	power_slider_row.add_child(power_slider)

	var power_plus_btn = Button.new()
	power_plus_btn.name = "PowerCalibrationPlusBtn"
	power_plus_btn.text = "＋"
	power_plus_btn.custom_minimum_size = Vector2(48, 48)
	power_plus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(power_plus_btn, 8)
	power_slider_row.add_child(power_plus_btn)

	_apply_tooltip_to_controls([power_title, power_slider_lbl, power_minus_btn, power_slider, power_plus_btn], _get_setting_tooltip("power_calibration_percent"))

	var power_grid = _create_range_grid([power_slider_row], 2)
	power_slider_container.add_child(power_grid)

	power_slider.value_changed.connect(func(val: float):
		power_setting.set_value(val)
		power_slider_lbl.text = format_power_label.call(val)
	)
	power_minus_btn.pressed.connect(func():
		power_slider.value = clamp(power_slider.value - 1.0, power_slider.min_value, power_slider.max_value)
	)
	power_plus_btn.pressed.connect(func():
		power_slider.value = clamp(power_slider.value + 1.0, power_slider.min_value, power_slider.max_value)
	)
	_physics_ui_sync_callbacks.append(func():
		var p_val := float(power_setting.value)
		power_slider.set_value_no_signal(p_val)
		power_slider_lbl.text = format_power_label.call(p_val)
	)

	ball_vbox.add_child(power_slider_container)

	# Foam Ball Boost Mode (moved from Gameplay)
	var foam_sep = HSeparator.new()
	ball_vbox.add_child(foam_sep)

	var foam_title = Label.new()
	foam_title.text = "Foam Ball Boost Mode"
	foam_title.add_theme_font_size_override("font_size", 19)
	foam_title.add_theme_color_override("font_color", Color(0.8, 0.95, 0.8))
	ball_vbox.add_child(foam_title)

	var foam_toggle_row = _create_toggle_setting_row("Enable Foam Ball Boost", "foam_ball_boost_enabled")
	_apply_tooltip_to_controls([foam_title], _get_setting_tooltip("foam_ball_boost_enabled"))
	ball_vbox.add_child(_create_toggle_grid([foam_toggle_row], 3))

	var foam_slider_container = VBoxContainer.new()
	foam_slider_container.name = "FoamBoostSliderContainer"
	foam_slider_container.add_theme_constant_override("separation", 6)
	foam_slider_container.visible = bool(GlobalSettings.range_settings.foam_ball_boost_enabled.value)

	var boost_setting = GlobalSettings.range_settings.foam_ball_boost_percent
	var foam_slider_row = HBoxContainer.new()
	foam_slider_row.name = "FoamBoostSliderRow"
	foam_slider_row.custom_minimum_size = Vector2(0, 52)
	foam_slider_row.add_theme_constant_override("separation", 10)
	foam_slider_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var foam_slider_lbl = Label.new()
	foam_slider_lbl.text = "Boost Amount: %.0f%%" % boost_setting.value
	foam_slider_lbl.add_theme_font_size_override("font_size", 18)
	foam_slider_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foam_slider_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foam_slider_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	foam_slider_lbl.tooltip_text = "Boost Amount"
	foam_slider_row.add_child(foam_slider_lbl)

	var minus_btn = Button.new()
	minus_btn.text = "－"
	minus_btn.custom_minimum_size = Vector2(48, 48)
	minus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(minus_btn, 8)
	foam_slider_row.add_child(minus_btn)

	var slider = HSlider.new()
	slider.focus_mode = Control.FOCUS_CLICK
	slider.name = "HSlider"
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = boost_setting.value
	slider.custom_minimum_size = Vector2(140, 48)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foam_slider_row.add_child(slider)

	var plus_btn = Button.new()
	plus_btn.text = "＋"
	plus_btn.custom_minimum_size = Vector2(48, 48)
	plus_btn.add_theme_font_size_override("font_size", 20)
	ThemeManager.apply_nav_button_style(plus_btn, 8)
	foam_slider_row.add_child(plus_btn)

	_apply_tooltip_to_controls([foam_slider_lbl, minus_btn, slider, plus_btn], _get_setting_tooltip("foam_ball_boost_percent"))

	var foam_grid = _create_range_grid([foam_slider_row], 2)
	foam_slider_container.add_child(foam_grid)

	var preview_lbl = Label.new()
	preview_lbl.add_theme_font_size_override("font_size", 16)
	preview_lbl.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0))

	var update_preview = func(pct: float):
		var woods_pct = pct * 1.0
		var irons_pct = pct * 0.75
		var wedges_pct = pct * 0.50
		preview_lbl.text = "Scaling: Woods/Driver: +%.1f%% (100%%) | Hybrids/Irons: +%.1f%% (75%%) | Wedges: +%.1f%% (50%%) | Putter: +0%%" % [
			woods_pct, irons_pct, wedges_pct
		]

	update_preview.call(boost_setting.value)
	foam_slider_container.add_child(preview_lbl)

	slider.value_changed.connect(func(val: float):
		boost_setting.set_value(val)
		foam_slider_lbl.text = "Boost Amount: %.0f%%" % val
		update_preview.call(val)
	)
	minus_btn.pressed.connect(func():
		slider.value = clamp(slider.value - 1.0, slider.min_value, slider.max_value)
	)
	plus_btn.pressed.connect(func():
		slider.value = clamp(slider.value + 1.0, slider.min_value, slider.max_value)
	)

	var foam_check = _find_check_button(foam_toggle_row)
	if foam_check != null:
		foam_check.toggled.connect(func(toggled_on: bool):
			foam_slider_container.visible = toggled_on
		)
		_physics_ui_sync_callbacks.append(func():
			var f_on := bool(GlobalSettings.range_settings.foam_ball_boost_enabled.value)
			var b_val := float(boost_setting.value)
			foam_check.set_pressed_no_signal(f_on)
			foam_slider_container.visible = f_on
			slider.set_value_no_signal(b_val)
			foam_slider_lbl.text = "Boost Amount: %.0f%%" % b_val
			update_preview.call(b_val)
		)

	ball_vbox.add_child(foam_slider_container)
	root.add_child(ball_sec["card"])


func _setup_keybindings_section() -> void:
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer")
	if tab_container == null:
		return

	var scroll: ScrollContainer = tab_container.get_node_or_null("Keybindings")
	if scroll == null:
		scroll = ScrollContainer.new()
		scroll.name = "Keybindings"
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.follow_focus = true
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		tab_container.add_child(scroll)
		var t_idx = scroll.get_index()
		tab_container.set_tab_title(t_idx, "Keybindings")

	for c in scroll.get_children():
		c.queue_free()

	ThemeManager.apply_scroll_container_style(scroll, 28)

	_key_buttons_by_action.clear()
	_joy_buttons_by_action.clear()

	var margin = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", _get_tab_scroll_margin_right(scroll))
	margin.add_theme_constant_override("margin_bottom", 16)
	scroll.add_child(margin)

	var root = VBoxContainer.new()
	root.name = "KeybindingsVBox"
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)

	# --- Header & Description Card ---
	var header_card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(header_card, true, 10, 16, 14, 16, 14)

	var header_vbox := VBoxContainer.new()
	header_vbox.add_theme_constant_override("separation", 10)

	var header_top_hbox := HBoxContainer.new()
	var header_title := Label.new()
	header_title.text = "Controls & Keybindings"
	ThemeManager.apply_display_font(header_title, 22, "bold")
	header_title.add_theme_font_size_override("font_size", 20)
	header_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_top_hbox.add_child(header_title)

	var reset_key_btn := Button.new()
	reset_key_btn.text = "⌨ Reset Keys"
	reset_key_btn.custom_minimum_size = Vector2(130, 42)
	ThemeManager.apply_secondary_button_style(reset_key_btn, 8)
	reset_key_btn.pressed.connect(func():
		if has_node("/root/KeybindingManager"):
			KeybindingManager.reset_keys_to_defaults()
			_refresh_keybinding_buttons()
	)
	header_top_hbox.add_child(reset_key_btn)

	var reset_joy_btn := Button.new()
	reset_joy_btn.text = "Reset Controller"
	reset_joy_btn.custom_minimum_size = Vector2(150, 42)
	ThemeManager.apply_secondary_button_style(reset_joy_btn, 8)
	reset_joy_btn.pressed.connect(func():
		if has_node("/root/KeybindingManager"):
			KeybindingManager.reset_joy_to_defaults()
			_refresh_keybinding_buttons()
	)
	header_top_hbox.add_child(reset_joy_btn)

	var reset_all_btn := Button.new()
	reset_all_btn.text = "↺ Reset All"
	reset_all_btn.custom_minimum_size = Vector2(120, 42)
	ThemeManager.apply_secondary_button_style(reset_all_btn, 8)
	reset_all_btn.pressed.connect(func():
		if has_node("/root/KeybindingManager"):
			KeybindingManager.reset_to_defaults()
			_refresh_keybinding_buttons()
	)
	header_top_hbox.add_child(reset_all_btn)
	header_vbox.add_child(header_top_hbox)

	# Controller Live Status Banner
	var status_panel := PanelContainer.new()
	ThemeManager.apply_card_panel_style(status_panel, false, 6, 12, 8, 12, 8)
	var status_hbox := HBoxContainer.new()
	status_hbox.add_theme_constant_override("separation", 10)
	
	_controller_status_label = Label.new()
	_controller_status_label.add_theme_font_size_override("font_size", 16)
	_controller_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_controller_status_label()
	status_hbox.add_child(_controller_status_label)
	status_panel.add_child(status_hbox)
	header_vbox.add_child(status_panel)

	# Connect signal for live controller plug/unplug updates
	if has_node("/root/KeybindingManager"):
		var km_node = get_node("/root/KeybindingManager")
		if not km_node.controller_connection_changed.is_connected(_update_controller_status_label):
			km_node.controller_connection_changed.connect(_update_controller_status_label)

	var header_desc := Label.new()
	header_desc.text = "Customize your PC keyboard shortcuts and Bluetooth / Xbox / gamepad controller buttons. Click any button to rebind it. Both keyboard and controller can be used simultaneously."
	header_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_desc.add_theme_font_size_override("font_size", 15)
	header_desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	header_vbox.add_child(header_desc)

	header_card.add_child(header_vbox)
	root.add_child(header_card)

	# --- Categorized Action Cards ---
	if not has_node("/root/KeybindingManager"):
		return
	var km = get_node("/root/KeybindingManager")
	var categories = km.get_categories()

	for cat in categories:
		var cat_actions = km.get_actions_in_category(cat)
		if cat_actions.is_empty():
			continue

		var cat_label := Label.new()
		cat_label.text = cat.to_upper()
		cat_label.add_theme_font_size_override("font_size", 18)
		cat_label.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
		root.add_child(cat_label)

		var card := PanelContainer.new()
		ThemeManager.apply_card_panel_style(card, false, 8, 16, 12, 16, 12)

		var card_vbox := VBoxContainer.new()
		card_vbox.add_theme_constant_override("separation", 10)
		card_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		for i in range(cat_actions.size()):
			var act_name = cat_actions[i]
			var act_label = km.get_action_label(act_name)
			var row = _create_keybinding_row(act_name, act_label)
			card_vbox.add_child(row)
			if i < cat_actions.size() - 1:
				var row_sep = HSeparator.new()
				row_sep.modulate.a = 0.25
				card_vbox.add_child(row_sep)

		card.add_child(card_vbox)
		root.add_child(card)

		var cat_sep := HSeparator.new()
		root.add_child(cat_sep)


func _update_controller_status_label(_connected: bool = false, _name: String = "") -> void:
	if _controller_status_label == null or not is_instance_valid(_controller_status_label):
		return
	if not has_node("/root/KeybindingManager"):
		return
	var km = get_node("/root/KeybindingManager")
	if km.is_controller_connected():
		var c_name = km.get_connected_controller_name()
		_controller_status_label.text = "Controller Connected: %s (Ready)" % c_name
		_controller_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
	else:
		_controller_status_label.text = "No controller detected (Connect an Xbox, PlayStation, or Bluetooth gamepad)"
		_controller_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)


func _create_keybinding_row(action_name: String, action_label: String) -> HBoxContainer:
	var hbox := HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.custom_minimum_size = Vector2(0, 48)
	hbox.add_theme_constant_override("separation", 12)

	var name_lbl := Label.new()
	name_lbl.text = action_label
	name_lbl.add_theme_font_size_override("font_size", 17)
	name_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(name_lbl)

	var km = get_node_or_null("/root/KeybindingManager")

	# Keyboard button
	var key_btn := Button.new()
	key_btn.name = "KeyBtn_" + action_name
	var current_key_str = km.get_action_key_name(action_name) if km != null else ""
	key_btn.text = "⌨ " + current_key_str
	key_btn.custom_minimum_size = Vector2(150, 44)
	key_btn.add_theme_font_size_override("font_size", 15)
	ThemeManager.apply_secondary_button_style(key_btn, 8)
	key_btn.pressed.connect(func():
		_open_rebind_modal(action_name, action_label, false)
	)
	key_btn.tooltip_text = "Click to rebind the keyboard shortcut for %s." % action_label
	hbox.add_child(key_btn)
	_key_buttons_by_action[action_name] = key_btn

	# Controller button
	var joy_btn := Button.new()
	joy_btn.name = "JoyBtn_" + action_name
	var current_joy_str = km.get_action_joy_button_name(action_name) if km != null else ""
	joy_btn.text = current_joy_str
	joy_btn.custom_minimum_size = Vector2(175, 44)
	joy_btn.add_theme_font_size_override("font_size", 15)
	ThemeManager.apply_secondary_button_style(joy_btn, 8)
	joy_btn.pressed.connect(func():
		_open_rebind_modal(action_name, action_label, true)
	)
	joy_btn.tooltip_text = "Click to rebind the controller button for %s." % action_label
	hbox.add_child(joy_btn)
	_joy_buttons_by_action[action_name] = joy_btn

	_apply_tooltip_to_controls([name_lbl], "Keyboard and controller binding for %s." % action_label)

	return hbox


func _refresh_keybinding_buttons() -> void:
	if not has_node("/root/KeybindingManager"):
		return
	var km = get_node("/root/KeybindingManager")
	for act_name in _key_buttons_by_action.keys():
		var btn = _key_buttons_by_action[act_name] as Button
		if btn != null and is_instance_valid(btn):
			var k_name = km.get_action_key_name(act_name)
			btn.text = "⌨ " + k_name
	for act_name in _joy_buttons_by_action.keys():
		var btn = _joy_buttons_by_action[act_name] as Button
		if btn != null and is_instance_valid(btn):
			var j_name = km.get_action_joy_button_name(act_name)
			btn.text = j_name
	_update_controller_status_label()


func _open_rebind_modal(action_name: String, action_label: String, is_joy: bool) -> void:
	if _rebind_modal != null and is_instance_valid(_rebind_modal):
		_rebind_modal.queue_free()
		_rebind_modal = null

	_rebind_action_name = action_name
	_rebind_mode = "joy" if is_joy else "key"

	var vp = get_viewport()
	if vp != null:
		vp.gui_release_focus()

	var overlay := ColorRect.new()
	overlay.name = "RebindOverlay"
	overlay.color = Color(0.0, 0.0, 0.0, 0.75)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var modal := PanelContainer.new()
	ThemeManager.apply_modal_style(modal, 12)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER

	var title_lbl := Label.new()
	title_lbl.text = "Rebind Controller Button" if is_joy else "Rebind Keyboard Key"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 24)
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_ACCENT)
	vbox.add_child(title_lbl)

	var target_lbl := Label.new()
	var dev_prompt = "Press any button on your controller to assign to:\n\"%s\"" if is_joy else "Press any key on your keyboard to assign to:\n\"%s\""
	target_lbl.text = dev_prompt % action_label
	target_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	target_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	target_lbl.add_theme_font_size_override("font_size", 18)
	target_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	vbox.add_child(target_lbl)

	var listening_lbl := Label.new()
	listening_lbl.text = "● LISTENING FOR CONTROLLER BUTTON PRESS..." if is_joy else "● LISTENING FOR KEY PRESS..."
	listening_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	listening_lbl.add_theme_font_size_override("font_size", 18)
	listening_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	vbox.add_child(listening_lbl)

	var note_lbl := Label.new()
	note_lbl.text = "Press ESC to cancel  •  Press Backspace to unbind"
	note_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_lbl.add_theme_font_size_override("font_size", 14)
	note_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	vbox.add_child(note_lbl)

	var btn_hbox := HBoxContainer.new()
	btn_hbox.add_theme_constant_override("separation", 14)
	btn_hbox.alignment = BoxContainer.ALIGNMENT_CENTER

	var unbind_btn := Button.new()
	unbind_btn.name = "UnbindButton"
	unbind_btn.text = "Clear / Unbind"
	unbind_btn.focus_mode = Control.FOCUS_NONE
	unbind_btn.custom_minimum_size = Vector2(140, 44)
	ThemeManager.apply_secondary_button_style(unbind_btn, 8)
	unbind_btn.pressed.connect(func():
		if has_node("/root/KeybindingManager"):
			var km = get_node("/root/KeybindingManager")
			if is_joy:
				km.rebind_joy_button(action_name, -1)
			else:
				km.rebind_key(action_name, KEY_NONE)
			_refresh_keybinding_buttons()
		overlay.queue_free()
		_rebind_modal = null
		_rebind_action_name = ""
	)
	btn_hbox.add_child(unbind_btn)

	var cancel_btn := Button.new()
	cancel_btn.name = "CancelButton"
	cancel_btn.text = "Cancel"
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.custom_minimum_size = Vector2(130, 44)
	ThemeManager.apply_secondary_button_style(cancel_btn, 8)
	cancel_btn.pressed.connect(func():
		overlay.queue_free()
		_rebind_modal = null
		_rebind_action_name = ""
	)
	btn_hbox.add_child(cancel_btn)

	vbox.add_child(btn_hbox)
	modal.add_child(vbox)
	overlay.add_child(modal)

	modal.anchor_left = 0.5
	modal.anchor_top = 0.5
	modal.anchor_right = 0.5
	modal.anchor_bottom = 0.5
	modal.offset_left = -270
	modal.offset_top = -145
	modal.offset_right = 270
	modal.offset_bottom = 145

	add_child(overlay)
	_rebind_modal = overlay


func _handle_rebind_key_event(event: InputEventKey, action_name: String, overlay: Control) -> void:
	if event.keycode == KEY_ESCAPE:
		overlay.queue_free()
		_rebind_modal = null
		_rebind_action_name = ""
		return

	if event.keycode == KEY_BACKSPACE:
		if has_node("/root/KeybindingManager"):
			var km = get_node("/root/KeybindingManager")
			km.rebind_key(action_name, KEY_NONE)
			_refresh_keybinding_buttons()
		overlay.queue_free()
		_rebind_modal = null
		_rebind_action_name = ""
		return

	var chosen_key: Key = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if chosen_key == KEY_NONE or chosen_key == 0:
		return

	if has_node("/root/KeybindingManager"):
		var km = get_node("/root/KeybindingManager")
		var conflict_action = km.get_conflict_key_action(chosen_key, action_name)
		if not conflict_action.is_empty():
			var action_label = km.get_action_label(action_name)
			var conflict_label = km.get_action_label(conflict_action)
			_open_rebind_conflict_dialog(action_name, action_label, chosen_key, false, conflict_action, conflict_label, overlay)
			return

		km.rebind_key(action_name, chosen_key)
		_refresh_keybinding_buttons()

	overlay.queue_free()
	_rebind_modal = null
	_rebind_action_name = ""


func _handle_rebind_joy_event(event: InputEvent, action_name: String, overlay: Control) -> void:
	if event is InputEventKey:
		var key_ev = event as InputEventKey
		if key_ev.keycode == KEY_ESCAPE:
			overlay.queue_free()
			_rebind_modal = null
			_rebind_action_name = ""
			return
		if key_ev.keycode == KEY_BACKSPACE:
			if has_node("/root/KeybindingManager"):
				var km = get_node("/root/KeybindingManager")
				km.rebind_joy_button(action_name, -1)
				_refresh_keybinding_buttons()
			overlay.queue_free()
			_rebind_modal = null
			_rebind_action_name = ""
			return

	var chosen_joy_btn: int = -1
	if event is InputEventJoypadButton and event.pressed:
		chosen_joy_btn = (event as InputEventJoypadButton).button_index
	elif event is InputEventJoypadMotion:
		var motion_ev = event as InputEventJoypadMotion
		if motion_ev.axis == JOY_AXIS_TRIGGER_LEFT and motion_ev.axis_value > 0.5:
			chosen_joy_btn = KeybindingManager.JOY_TRIGGER_LEFT
		elif motion_ev.axis == JOY_AXIS_TRIGGER_RIGHT and motion_ev.axis_value > 0.5:
			chosen_joy_btn = KeybindingManager.JOY_TRIGGER_RIGHT

	if chosen_joy_btn >= 0:
		if has_node("/root/KeybindingManager"):
			var km = get_node("/root/KeybindingManager")
			var conflict_action = km.get_conflict_joy_action(chosen_joy_btn, action_name)
			if not conflict_action.is_empty():
				var action_label = km.get_action_label(action_name)
				var conflict_label = km.get_action_label(conflict_action)
				_open_rebind_conflict_dialog(action_name, action_label, chosen_joy_btn, true, conflict_action, conflict_label, overlay)
				return

			km.rebind_joy_button(action_name, chosen_joy_btn)
			_refresh_keybinding_buttons()

		overlay.queue_free()
		_rebind_modal = null
		_rebind_action_name = ""


func _open_rebind_conflict_dialog(action_name: String, action_label: String, new_code: Variant, is_joy: bool, conflict_action: String, conflict_label: String, rebind_overlay: Control) -> void:
	if _rebind_conflict_modal != null and is_instance_valid(_rebind_conflict_modal):
		_rebind_conflict_modal.queue_free()
		_rebind_conflict_modal = null

	var overlay := ColorRect.new()
	overlay.name = "RebindConflictOverlay"
	overlay.color = Color(0.0, 0.0, 0.0, 0.85)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var modal := PanelContainer.new()
	ThemeManager.apply_modal_style(modal, 12)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER

	var title_lbl := Label.new()
	title_lbl.text = "Binding Conflict"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 22)
	title_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WARNING)
	vbox.add_child(title_lbl)

	var input_name = KeybindingManager.get_joy_button_display_name(int(new_code)) if is_joy else KeybindingManager.get_key_display_name(new_code as Key)

	var msg_lbl := Label.new()
	msg_lbl.text = "%s \"%s\" is already bound to:\n\"%s\"\n\nDo you want to reassign it to \"%s\" and unbind it from \"%s\"?" % [
		"Controller button" if is_joy else "Key",
		input_name,
		conflict_label,
		action_label,
		conflict_label
	]
	msg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg_lbl.add_theme_font_size_override("font_size", 16)
	msg_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	vbox.add_child(msg_lbl)

	var btn_hbox := HBoxContainer.new()
	btn_hbox.add_theme_constant_override("separation", 16)
	btn_hbox.alignment = BoxContainer.ALIGNMENT_CENTER

	var confirm_btn := Button.new()
	confirm_btn.name = "ConfirmReassignButton"
	confirm_btn.text = "Reassign"
	confirm_btn.custom_minimum_size = Vector2(140, 44)
	ThemeManager.apply_primary_button_style(confirm_btn, 8)
	confirm_btn.pressed.connect(func():
		if has_node("/root/KeybindingManager"):
			var km = get_node("/root/KeybindingManager")
			if is_joy:
				km.rebind_joy_button(conflict_action, -1)
				km.rebind_joy_button(action_name, int(new_code))
			else:
				km.rebind_key(conflict_action, KEY_NONE)
				km.rebind_key(action_name, new_code as Key)
			_refresh_keybinding_buttons()
		overlay.queue_free()
		_rebind_conflict_modal = null
		if rebind_overlay != null and is_instance_valid(rebind_overlay):
			rebind_overlay.queue_free()
		_rebind_modal = null
		_rebind_action_name = ""
	)
	btn_hbox.add_child(confirm_btn)

	var cancel_btn := Button.new()
	cancel_btn.name = "CancelReassignButton"
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(130, 44)
	ThemeManager.apply_secondary_button_style(cancel_btn, 8)
	cancel_btn.pressed.connect(func():
		overlay.queue_free()
		_rebind_conflict_modal = null
	)
	btn_hbox.add_child(cancel_btn)

	vbox.add_child(btn_hbox)
	modal.add_child(vbox)
	overlay.add_child(modal)

	modal.anchor_left = 0.5
	modal.anchor_top = 0.5
	modal.anchor_right = 0.5
	modal.anchor_bottom = 0.5
	modal.offset_left = -290
	modal.offset_top = -140
	modal.offset_right = 290
	modal.offset_bottom = 140

	add_child(overlay)
	_rebind_conflict_modal = overlay
	confirm_btn.grab_focus()


func _setup_developer_debugging_section() -> void:
	var tab_container = get_node_or_null("MarginContainer/VBoxContainer/TabContainer")
	if tab_container == null:
		return

	var scroll: ScrollContainer = tab_container.get_node_or_null("DeveloperDebug")
	if scroll == null:
		scroll = ScrollContainer.new()
		scroll.name = "DeveloperDebug"
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.follow_focus = true
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		tab_container.add_child(scroll)
		var t_idx = scroll.get_index()
		tab_container.set_tab_title(t_idx, "Developer")

	for c in scroll.get_children():
		c.queue_free()

	ThemeManager.apply_scroll_container_style(scroll, 28)

	var margin = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", _get_tab_scroll_margin_right(scroll))
	margin.add_theme_constant_override("margin_bottom", 16)
	scroll.add_child(margin)

	var root = VBoxContainer.new()
	root.name = "DevDebugVBox"
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)

	# --- Header & Description Card ---
	var header_card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(header_card, true, 10, 16, 14, 16, 14)

	var header_vbox := VBoxContainer.new()
	header_vbox.add_theme_constant_override("separation", 8)

	var header_title := Label.new()
	header_title.text = "Developer Debugging"
	ThemeManager.apply_display_font(header_title, 22, "bold")
	header_title.add_theme_font_size_override("font_size", 20)
	header_title.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	header_vbox.add_child(header_title)

	var header_desc := Label.new()
	header_desc.text = "Tools and live 3D visualizers for diagnosing physics, trajectory predictions, and suspense triggers."
	header_desc.add_theme_font_size_override("font_size", 16)
	header_desc.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	header_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header_vbox.add_child(header_desc)

	header_card.add_child(header_vbox)
	root.add_child(header_card)

	# --- Visualizers Section Card ---
	var viz_card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(viz_card, false, 8, 16, 14, 16, 14)
	var viz_vbox := VBoxContainer.new()
	viz_vbox.add_theme_constant_override("separation", 12)

	var viz_sec_title := Label.new()
	viz_sec_title.text = "Suspense & Trajectory Visualizers"
	viz_sec_title.add_theme_font_size_override("font_size", 18)
	viz_sec_title.add_theme_color_override("font_color", ThemeManager.COLOR_PRIMARY_NORMAL)
	viz_vbox.add_child(viz_sec_title)

	# Toggle row for cone of vision
	var cone_toggle_row = _create_toggle_setting_row("Show Suspense Vision Cone", "debug_show_suspense_cone")
	viz_vbox.add_child(cone_toggle_row)

	var hit_dist_sep := HSeparator.new()
	hit_dist_sep.modulate.a = 0.3
	viz_vbox.add_child(hit_dist_sep)

	# Toggle row for hit distance button & keybind
	var hit_dist_toggle_row = _create_toggle_setting_row("Show Hit Distance Menu", "debug_show_hit_distance")
	viz_vbox.add_child(hit_dist_toggle_row)

	viz_card.add_child(viz_vbox)
	root.add_child(viz_card)

	# --- Diagnostic Logging Section Card ---
	var log_card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(log_card, false, 8, 16, 14, 16, 14)
	var log_vbox := VBoxContainer.new()
	log_vbox.add_theme_constant_override("separation", 12)

	var log_sec_title := Label.new()
	log_sec_title.text = "Diagnostic Logging"
	log_sec_title.add_theme_font_size_override("font_size", 18)
	log_sec_title.add_theme_color_override("font_color", ThemeManager.COLOR_PRIMARY_NORMAL)
	log_vbox.add_child(log_sec_title)

	var log_toggle_row = _create_toggle_setting_row("Enable Debug Logging", "debug_logging_enabled")
	log_vbox.add_child(log_toggle_row)

	var log_sep := HSeparator.new()
	log_vbox.add_child(log_sep)

	var path_header := Label.new()
	path_header.text = "Debug Log File Path"
	path_header.add_theme_font_size_override("font_size", 16)
	path_header.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	log_vbox.add_child(path_header)

	var path_row := HBoxContainer.new()
	path_row.add_theme_constant_override("separation", 8)

	var path_input := LineEdit.new()
	path_input.focus_mode = Control.FOCUS_CLICK
	_apply_tooltip_to_controls([path_header, path_input], _get_setting_tooltip("debug_log_path"))
	var current_path := ""
	if GlobalSettings.range_settings.settings.has("debug_log_path"):
		current_path = str(GlobalSettings.range_settings.debug_log_path.value)
	if current_path.is_empty():
		current_path = "user://debug.log"
	path_input.text = current_path
	path_input.placeholder_text = "user://debug.log"
	path_input.custom_minimum_size = Vector2(280, 44)
	path_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_input_style(path_input, 8)
	path_row.add_child(path_input)

	var browse_btn := Button.new()
	browse_btn.text = "Browse..."
	browse_btn.custom_minimum_size = Vector2(100, 44)
	ThemeManager.apply_secondary_button_style(browse_btn, 8)
	path_row.add_child(browse_btn)

	var reset_path_btn := Button.new()
	reset_path_btn.text = "Default"
	reset_path_btn.tooltip_text = "Reset path to user://debug.log"
	reset_path_btn.custom_minimum_size = Vector2(80, 44)
	ThemeManager.apply_secondary_button_style(reset_path_btn, 8)
	path_row.add_child(reset_path_btn)

	log_vbox.add_child(path_row)

	var is_mobile_platform := MobilePerformance.is_mobile() or OS.get_name() in ["iOS", "Android"]

	# Action Buttons Row
	var actions_row := HBoxContainer.new()
	actions_row.add_theme_constant_override("separation", 8)

	var copy_path_btn := Button.new()
	copy_path_btn.text = "Copy Path"
	copy_path_btn.custom_minimum_size = Vector2(120, 38)
	ThemeManager.apply_secondary_button_style(copy_path_btn, 8)
	actions_row.add_child(copy_path_btn)

	var copy_log_content_btn := Button.new()
	copy_log_content_btn.text = "Copy Full Log"
	copy_log_content_btn.tooltip_text = "Copies full diagnostics and engine logs directly to your clipboard"
	copy_log_content_btn.custom_minimum_size = Vector2(150, 38)
	ThemeManager.apply_secondary_button_style(copy_log_content_btn, 8)
	actions_row.add_child(copy_log_content_btn)

	var open_folder_btn := Button.new()
	open_folder_btn.text = "Open Folder"
	open_folder_btn.custom_minimum_size = Vector2(130, 38)
	ThemeManager.apply_secondary_button_style(open_folder_btn, 8)
	if not is_mobile_platform:
		actions_row.add_child(open_folder_btn)

	var flush_btn := Button.new()
	flush_btn.text = "Write Diagnostics Now"
	flush_btn.tooltip_text = "Immediately write environment diagnostics and file integrity scan into the log file"
	flush_btn.custom_minimum_size = Vector2(190, 38)
	ThemeManager.apply_secondary_button_style(flush_btn, 8)
	actions_row.add_child(flush_btn)

	log_vbox.add_child(actions_row)

	# Resolved System Path Info Label
	var resolved_path_label := Label.new()
	var global_path: String = ProjectSettings.globalize_path(current_path)
	resolved_path_label.text = "System path: %s" % global_path
	resolved_path_label.add_theme_font_size_override("font_size", 13)
	resolved_path_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	resolved_path_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_vbox.add_child(resolved_path_label)

	if is_mobile_platform:
		var mobile_log_hint := Label.new()
		mobile_log_hint.text = "Tip: Tap 'Copy Full Log' above to copy all logs to your clipboard, or browse logs in the iOS Files app under 'On My iPhone / iPad' -> 'Heckle Golf Simulator'."
		mobile_log_hint.add_theme_font_size_override("font_size", 13)
		mobile_log_hint.add_theme_color_override("font_color", ThemeManager.COLOR_PRIMARY_NORMAL)
		mobile_log_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		log_vbox.add_child(mobile_log_hint)

	# Status Label
	var status_label := Label.new()
	status_label.add_theme_font_size_override("font_size", 14)
	log_vbox.add_child(status_label)

	var update_status = func():
		if not is_instance_valid(status_label):
			return
		var is_enabled := false
		if GlobalSettings.range_settings.settings.has("debug_logging_enabled"):
			is_enabled = bool(GlobalSettings.range_settings.debug_logging_enabled.value)
		if is_enabled:
			var bytes_cnt := 0
			var lines_cnt := 0
			if has_node("/root/DebugLogger"):
				var dl = get_node("/root/DebugLogger")
				bytes_cnt = dl.get_bytes_written()
				lines_cnt = dl.get_session_log_count()
			status_label.text = "● Logging Active (%d bytes written, %d events recorded)" % [bytes_cnt, lines_cnt]
			status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
		else:
			status_label.text = "○ Logging Inactive (Toggle above to activate diagnostic recording)"
			status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)

	update_status.call()

	# Connect input handlers
	path_input.text_changed.connect(func(new_text: String):
		var clean := new_text.strip_edges()
		if clean.is_empty():
			clean = "user://debug.log"
		GlobalSettings.range_settings.debug_log_path.set_value(clean)
		resolved_path_label.text = "System path: %s" % ProjectSettings.globalize_path(clean)
	)

	reset_path_btn.pressed.connect(func():
		path_input.text = "user://debug.log"
		GlobalSettings.range_settings.debug_log_path.set_value("user://debug.log")
		resolved_path_label.text = "System path: %s" % ProjectSettings.globalize_path("user://debug.log")
	)

	copy_path_btn.pressed.connect(func():
		var target := path_input.text.strip_edges()
		if target.is_empty():
			target = "user://debug.log"
		DisplayServer.clipboard_set(ProjectSettings.globalize_path(target))
		copy_path_btn.text = "Copied!"
		var t := get_tree().create_timer(1.5)
		t.timeout.connect(func():
			if is_instance_valid(copy_path_btn):
				copy_path_btn.text = "Copy Path"
		)
	)

	copy_log_content_btn.pressed.connect(func():
		var log_text := ""
		if has_node("/root/DebugLogger"):
			var dl = get_node("/root/DebugLogger")
			log_text = dl.get_all_logs_text()
		if log_text.strip_edges().is_empty():
			log_text = "[No logs recorded yet]"
		DisplayServer.clipboard_set(log_text)
		copy_log_content_btn.text = "Copied Log!"
		var t := get_tree().create_timer(1.5)
		t.timeout.connect(func():
			if is_instance_valid(copy_log_content_btn):
				copy_log_content_btn.text = "Copy Full Log"
		)
	)

	if not is_mobile_platform:
		open_folder_btn.pressed.connect(func():
			var target := path_input.text.strip_edges()
			if target.is_empty():
				target = "user://debug.log"
			var full := ProjectSettings.globalize_path(target)
			var folder := full.get_base_dir()
			if not DirAccess.dir_exists_absolute(folder):
				DirAccess.make_dir_recursive_absolute(folder)
			OS.shell_open(folder)
		)

	flush_btn.pressed.connect(func():
		if has_node("/root/DebugLogger"):
			var dl = get_node("/root/DebugLogger")
			dl.refresh_logger()
			dl.log_info("Manual diagnostics report requested from settings UI.")
			update_status.call()
			flush_btn.text = "Written!"
			var t := get_tree().create_timer(1.5)
			t.timeout.connect(func():
				if is_instance_valid(flush_btn):
					flush_btn.text = "Write Diagnostics Now"
			)
	)

	# FileDialog for Browse button - only created on supported desktop platforms
	# Note: use_native_dialog crashes on iOS and mobile platforms where native dialog hooks are not implemented.
	if is_mobile_platform:
		browse_btn.visible = false
	else:
		var file_dialog := FileDialog.new()
		file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		var supports_native: bool = DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG) if OS.get_name() not in ["iOS", "Android"] else false
		file_dialog.use_native_dialog = supports_native
		file_dialog.filters = PackedStringArray(["*.log ; Log Files", "*.txt ; Text Files", "* ; All Files"])
		file_dialog.current_file = "debug.log"
		file_dialog.file_selected.connect(func(selected_path: String):
			path_input.text = selected_path
			GlobalSettings.range_settings.debug_log_path.set_value(selected_path)
			resolved_path_label.text = "System path: %s" % ProjectSettings.globalize_path(selected_path)
		)
		add_child(file_dialog)

		browse_btn.pressed.connect(func():
			file_dialog.popup_centered(Vector2i(700, 500))
		)

	if has_node("/root/DebugLogger"):
		var dl = get_node("/root/DebugLogger")
		var on_state_changed = func(_enabled, _p):
			if is_instance_valid(status_label):
				update_status.call()
		var on_entry_written = func(_entry):
			if is_instance_valid(status_label):
				update_status.call()
		dl.logging_state_changed.connect(on_state_changed)
		dl.log_written.connect(on_entry_written)
		tree_exited.connect(func():
			if is_instance_valid(dl):
				if dl.logging_state_changed.is_connected(on_state_changed):
					dl.logging_state_changed.disconnect(on_state_changed)
				if dl.log_written.is_connected(on_entry_written):
					dl.log_written.disconnect(on_entry_written)
		)

	log_card.add_child(log_vbox)
	root.add_child(log_card)

	# --- OSM Course Download Limits Card ---
	var osm_card := PanelContainer.new()
	ThemeManager.apply_card_panel_style(osm_card, false, 8, 16, 14, 16, 14)
	var osm_vbox := VBoxContainer.new()
	osm_vbox.add_theme_constant_override("separation", 12)

	var osm_sec_title := Label.new()
	osm_sec_title.text = "OpenStreetMap Course Downloads"
	osm_sec_title.add_theme_font_size_override("font_size", 18)
	osm_sec_title.add_theme_color_override("font_color", ThemeManager.COLOR_PRIMARY_NORMAL)
	osm_vbox.add_child(osm_sec_title)

	var bypass_row := _create_osm_bypass_setting_row()
	osm_vbox.add_child(bypass_row)

	osm_card.add_child(osm_vbox)
	root.add_child(osm_card)


func _create_osm_bypass_setting_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var label := Label.new()
	label.text = "Bypass 1 Course Per Day Limit"
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)

	var status_lbl := Label.new()
	status_lbl.add_theme_font_size_override("font_size", 14)
	row.add_child(status_lbl)

	var toggle_btn := CheckButton.new()
	toggle_btn.focus_mode = Control.FOCUS_ALL
	row.add_child(toggle_btn)

	_apply_tooltip_to_controls([label, status_lbl, toggle_btn], _get_setting_tooltip("osm_bypass"))

	var is_bypassed := false
	if GlobalSettings.range_settings.settings.has("debug_bypass_osm_limit"):
		is_bypassed = bool(GlobalSettings.range_settings.debug_bypass_osm_limit.value)
	toggle_btn.set_pressed_no_signal(is_bypassed)

	var update_status = func(active: bool):
		if active:
			status_lbl.text = "Unlocked (Unlimited)"
			status_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
		else:
			status_lbl.text = "Enforced (1 / Day)"
			status_lbl.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)

	update_status.call(is_bypassed)

	toggle_btn.pressed.connect(func():
		var wants_enabled := toggle_btn.button_pressed
		if not wants_enabled:
			GlobalSettings.range_settings.debug_bypass_osm_limit.set_value(false)
			update_status.call(false)
		else:
			toggle_btn.set_pressed_no_signal(false)
			_show_developer_passcode_modal(func(success: bool):
				if success:
					GlobalSettings.range_settings.debug_bypass_osm_limit.set_value(true)
					toggle_btn.set_pressed_no_signal(true)
					update_status.call(true)
				else:
					toggle_btn.set_pressed_no_signal(false)
					update_status.call(false)
			)
	)

	return row


func _show_developer_passcode_modal(callback: Callable) -> void:
	var overlay = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.z_index = 100

	var dimmer = ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0, 0, 0, 0.70)
	overlay.add_child(dimmer)

	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var card = PanelContainer.new()
	card.custom_minimum_size = Vector2(460, 240)
	ThemeManager.apply_modal_style(card, 12)
	center.add_child(card)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	var title = Label.new()
	title.text = "Developer Passcode Required"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", ThemeManager.COLOR_PRIMARY_NORMAL)
	vbox.add_child(title)

	var msg = Label.new()
	msg.text = "Enter developer passcode to bypass the 1 course per day OpenStreetMap download limit:"
	msg.add_theme_font_size_override("font_size", 14)
	msg.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_WHITE)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(msg)

	var code_input = LineEdit.new()
	code_input.placeholder_text = "Enter passcode..."
	code_input.secret = true
	code_input.custom_minimum_size = Vector2(0, 44)
	code_input.add_theme_font_size_override("font_size", 16)
	ThemeManager.apply_input_style(code_input, 8)
	vbox.add_child(code_input)

	var err_label = Label.new()
	err_label.text = ""
	err_label.add_theme_font_size_override("font_size", 13)
	err_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.4, 1.0))
	vbox.add_child(err_label)

	var btn_row = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.alignment = BoxContainer.ALIGNMENT_END

	var cancel_btn = Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(100, 42)
	ThemeManager.apply_secondary_button_style(cancel_btn, 8)
	btn_row.add_child(cancel_btn)

	var unlock_btn = Button.new()
	unlock_btn.text = "Unlock"
	unlock_btn.custom_minimum_size = Vector2(110, 42)
	ThemeManager.apply_primary_button_style(unlock_btn, 8)
	btn_row.add_child(unlock_btn)

	vbox.add_child(btn_row)

	add_child(overlay)
	code_input.call_deferred("grab_focus")

	var close_modal = func(success: bool):
		overlay.queue_free()
		if callback.is_valid():
			callback.call(success)

	cancel_btn.pressed.connect(func(): close_modal.call(false))
	dimmer.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			close_modal.call(false)
	)

	var submit_code = func():
		var entered: String = code_input.text.strip_edges()
		var expected: String = _get_developer_bypass_code()
		if entered == expected:
			close_modal.call(true)
		else:
			err_label.text = "Incorrect passcode. Please try again."
			code_input.text = ""
			code_input.grab_focus()

	unlock_btn.pressed.connect(submit_code)
	code_input.text_submitted.connect(func(_t): submit_code.call())


static func _get_developer_bypass_code() -> String:
	var code_file = "res://dev_bypass_code.txt"
	if FileAccess.file_exists(code_file):
		var f = FileAccess.open(code_file, FileAccess.ModeFlags.READ)
		if f != null:
			var code = f.get_as_text().strip_edges()
			if not code.is_empty():
				return code
	return "gimli88lol"
