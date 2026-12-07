extends Control

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")

signal closed

@onready var backdrop: ColorRect = $Backdrop
@onready var modal_panel: PanelContainer = $CenterContainer/ModalPanel
@onready var header_icon_slot: CenterContainer = %HeaderIconSlot
@onready var title_label: Label = %TitleLabel
@onready var subtitle_label: Label = %SubtitleLabel
@onready var version_pill_slot: CenterContainer = %VersionPillSlot
@onready var scroll_container: ScrollContainer = $CenterContainer/ModalPanel/OuterVBox/MarginContainer/VBoxContainer/ScrollContainer
@onready var scroll_vbox: VBoxContainer = $CenterContainer/ModalPanel/OuterVBox/MarginContainer/VBoxContainer/ScrollContainer/ScrollVBox
@onready var close_header_button: Button = %CloseHeaderButton
@onready var close_footer_button: Button = %CloseFooterButton
@onready var repo_button: Button = %RepoButton
@onready var discord_button: Button = %DiscordModalButton
@onready var base_repo_button: Button = %BaseRepoButton
@onready var donation_feedback_label: Label = %DonationFeedbackLabel
@onready var donation_feedback_panel: PanelContainer = %DonationFeedbackPanel

# Donation Tier Buttons
@onready var donate_1_btn: Button = %Donate1Button
@onready var donate_5_btn: Button = %Donate5Button
@onready var donate_10_btn: Button = %Donate10Button
@onready var donate_50_btn: Button = %Donate50Button
@onready var donate_100_btn: Button = %Donate100Button

var _feedback_tween: Tween = null


func _ready() -> void:
	add_to_group("modals")
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").push_lock(self)

	_setup_design_system()

	# Responsive modal sizing
	var viewport_size = get_viewport().get_visible_rect().size
	var target_width = clamp(viewport_size.x * 0.90, 340.0, 920.0)
	var target_height = clamp(viewport_size.y * 0.90, 300.0, 760.0)
	modal_panel.custom_minimum_size = Vector2(target_width, target_height)

	# Connect Close signals
	close_header_button.pressed.connect(_on_close_pressed)
	close_footer_button.pressed.connect(_on_close_pressed)

	# Connect Repo and Community links
	repo_button.pressed.connect(_on_repo_pressed)
	if discord_button != null:
		discord_button.pressed.connect(_on_discord_pressed)
	base_repo_button.pressed.connect(_on_base_repo_pressed)

	# Connect Donation buttons (zero emoji)
	donate_1_btn.pressed.connect(func(): _on_donate_pressed(1, "Coffee", "Coffee secured! Energy boosted for late-night golf sim coding!"))
	donate_5_btn.pressed.connect(func(): _on_donate_pressed(5, "Tees", "Tees restocked! Peg it high and let it fly!"))
	donate_10_btn.pressed.connect(func(): _on_donate_pressed(10, "Balls", "Fresh dozen balls in the bag! Ready to attack the pins!"))
	donate_50_btn.pressed.connect(func(): _on_donate_pressed(50, "Round of Golf", "18 holes of pure golfing bliss unlocked! Thanks for sponsoring a round!"))
	donate_100_btn.pressed.connect(func(): _on_donate_pressed(100, "New Club", "New club added to the bag! Pure golf sim dedication unlocked!"))

	_connect_rich_text_links(self)

	if donation_feedback_panel != null:
		donation_feedback_panel.visible = false

	_UIMotion.fade_slide_in(modal_panel, 12.0, 0.16)
	call_deferred("_grab_initial_focus")


func _setup_design_system() -> void:
	if backdrop != null:
		backdrop.color = Color(0.02, 0.032, 0.055, 0.82)
	if modal_panel != null:
		ThemeManager.apply_broadcast_card_style(modal_panel, Color.TRANSPARENT, true, 14, 0)
	if header_icon_slot != null:
		for c in header_icon_slot.get_children():
			c.queue_free()
		header_icon_slot.add_child(_UIIcons.create_icon_rect("info", 22, ThemeManager.COLOR_ACCENT_GOLD))
	if title_label != null:
		ThemeManager.apply_display_font(title_label, 24, "bold")
		title_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)
	if subtitle_label != null:
		ThemeManager.apply_ui_font(subtitle_label, 13, "regular")
		subtitle_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)
	if version_pill_slot != null:
		for c in version_pill_slot.get_children():
			c.queue_free()
		var ver := "dev"
		if ProjectSettings.has_setting("application/config/version"):
			ver = str(ProjectSettings.get_setting("application/config/version")).strip_edges()
		var v_pill := _UIStatusPill.new()
		v_pill.set_status("BUILD v%s" % ver, ThemeManager.COLOR_ACCENT_CYAN, false, "", true)
		version_pill_slot.add_child(v_pill)

	if scroll_container != null:
		scroll_container.follow_focus = true
		ThemeManager.apply_scroll_container_style(scroll_container, 24)

	# Restyle section cards with Obsidian broadcast card surfaces & typography
	var card_accents := {
		"AboutCard": ThemeManager.COLOR_ACCENT_EMERALD,
		"ForkCard": ThemeManager.COLOR_ACCENT_CYAN,
		"AttributionsCard": ThemeManager.COLOR_ACCENT_GOLD,
		"HardwareCard": ThemeManager.COLOR_ACCENT_CRIMSON,
		"CourseDataCard": ThemeManager.COLOR_ACCENT_CYAN,
		"CommentaryCard": ThemeManager.COLOR_ACCENT_GOLD,
		"SafetyCard": ThemeManager.COLOR_ACCENT_GOLD,
		"PrivacyCard": ThemeManager.COLOR_ACCENT_EMERALD,
		"ContactCard": ThemeManager.COLOR_BORDER_STRONG,
		"DonationsCard": ThemeManager.COLOR_ACCENT_EMERALD,
	}
	if scroll_vbox != null:
		for child in scroll_vbox.get_children():
			if child is PanelContainer:
				var acc: Color = card_accents.get(String(child.name), Color.TRANSPARENT)
				ThemeManager.apply_broadcast_card_style(child, acc, false, 10, 16)
				var inner_vb := child.get_child(0)
				if inner_vb != null and inner_vb.get_child_count() > 0:
					var heading := inner_vb.get_child(0) as Label
					if heading != null:
						ThemeManager.apply_display_font(heading, 20, "bold")
						heading.add_theme_color_override("font_color", acc.lightened(0.25) if acc != Color.TRANSPARENT else ThemeManager.COLOR_TEXT_PRIMARY)

	for rtl in find_children("*", "RichTextLabel", true, false):
		if rtl is RichTextLabel:
			ThemeManager.apply_ui_font(rtl, 14, "regular")
			rtl.add_theme_font_override("bold_font", ThemeManager.get_ui_font("bold"))
			rtl.add_theme_color_override("default_color", ThemeManager.COLOR_TEXT_SECONDARY)

	ThemeManager.apply_icon_button_style(close_header_button, 999, 10)
	_UIIcons.apply_button_icon(close_header_button, "close", 18, ThemeManager.COLOR_TEXT_SECONDARY)
	ThemeManager.apply_secondary_button_style(close_footer_button, 8)
	ThemeManager.apply_primary_button_style(repo_button, 8)
	_UIIcons.apply_button_icon(repo_button, "medal_star", 16, ThemeManager.COLOR_TEXT_PRIMARY)
	if discord_button != null:
		ThemeManager.apply_secondary_button_style(discord_button, 8)
		_UIIcons.apply_button_icon(discord_button, "globe", 16, ThemeManager.COLOR_ACCENT_CYAN)
	ThemeManager.apply_secondary_button_style(base_repo_button, 8)

	_style_donation_button(donate_1_btn)
	_style_donation_button(donate_5_btn)
	_style_donation_button(donate_10_btn)
	_style_donation_button(donate_50_btn)
	_style_donation_button(donate_100_btn)


func _grab_initial_focus() -> void:
	if close_footer_button != null and is_instance_valid(close_footer_button):
		close_footer_button.grab_focus()
	elif close_header_button != null and is_instance_valid(close_header_button):
		close_header_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		_on_close_pressed()
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var mouse_pos = get_global_mouse_position()
		if not modal_panel.get_global_rect().has_point(mouse_pos):
			_on_close_pressed()


func _on_close_pressed() -> void:
	closed.emit()
	queue_free()


func _on_repo_pressed() -> void:
	OS.shell_open("https://github.com/mmancl/HeckleGolfSim")


func _on_discord_pressed() -> void:
	OS.shell_open("https://discord.gg/gjaNhkQwJ")


func _on_base_repo_pressed() -> void:
	OS.shell_open("https://github.com/jhauck2/OpenShotGolf")


func _on_donate_pressed(amount: int, title: String, funny_message: String) -> void:
	if donation_feedback_panel == null or donation_feedback_label == null:
		return

	donation_feedback_label.text = "[$" + str(amount) + " - " + title + "]: " + funny_message + "\n(In-app purchases will be enabled in Google Play Store soon!)"
	ThemeManager.apply_ui_font(donation_feedback_label, 14, "semibold")
	donation_feedback_panel.visible = true
	donation_feedback_panel.modulate.a = 0.0

	if _feedback_tween != null and _feedback_tween.is_valid():
		_feedback_tween.kill()

	_feedback_tween = create_tween()
	_feedback_tween.tween_property(donation_feedback_panel, "modulate:a", 1.0, 0.25)


func _on_meta_clicked(meta) -> void:
	var url = str(meta)
	if url.begins_with("http://") or url.begins_with("https://"):
		OS.shell_open(url)


func _connect_rich_text_links(node: Node) -> void:
	if node is RichTextLabel:
		node.mouse_filter = Control.MOUSE_FILTER_PASS
		node.selection_enabled = false
		if not node.meta_clicked.is_connected(_on_meta_clicked):
			node.meta_clicked.connect(_on_meta_clicked)
	for child in node.get_children():
		_connect_rich_text_links(child)


func _style_donation_button(btn: Button) -> void:
	if btn == null:
		return
	ThemeManager.apply_secondary_button_style(btn, 8)


func _exit_tree() -> void:
	if has_node("/root/UIFocusGuard"):
		get_node("/root/UIFocusGuard").pop_lock(self)
