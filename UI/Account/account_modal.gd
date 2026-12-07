class_name AccountModal
extends Control

## Cloud Account & Authentication Dialog.
## Provides Google Sign-In, Email/Password sign-up/in, token management,
## leaderboard opt-in toggle, budget pause banner, and 100% controller navigation.

const BudgetPausedBanner = preload("res://UI/Account/budget_paused_banner.gd")
const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")
const _UIStatusPill = preload("res://UI/Components/ui_status_pill.gd")
const _UIModalFrame = preload("res://UI/Components/ui_modal_frame.gd")

signal closed

@onready var dimmer_panel: Panel = $DimmerPanel
@onready var modal_card: PanelContainer = $CenterContainer/ModalCard
@onready var header_icon_slot: CenterContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/Header/HeaderIconSlot
@onready var banner: BudgetPausedBanner = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/BudgetPausedBanner
@onready var title_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/Header/TitleLabel
@onready var close_x_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/Header/CloseXButton

# Signed-out controls
@onready var signed_out_container: VBoxContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer
@onready var google_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/GoogleButton
@onready var google_device_panel: PanelContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/GoogleDevicePanel
@onready var google_code_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/GoogleDevicePanel/VBox/CodeLabel
@onready var google_copy_open_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/GoogleDevicePanel/VBox/CopyOpenButton
@onready var google_cancel_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/GoogleDevicePanel/VBox/CancelButton
@onready var google_status_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/GoogleDevicePanel/VBox/StatusLabel

@onready var divider_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/Divider
@onready var tab_track: PanelContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/TabTrack
@onready var tab_signin_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/TabTrack/TabContainer/SignInTabButton
@onready var tab_signup_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/TabTrack/TabContainer/SignUpTabButton

@onready var email_input: LineEdit = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/FormContainer/EmailInput
@onready var password_input: LineEdit = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/FormContainer/PasswordRow/PasswordInput
@onready var password_toggle_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/FormContainer/PasswordRow/PasswordToggleButton
@onready var display_name_container: VBoxContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/FormContainer/DisplayNameContainer
@onready var display_name_input: LineEdit = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/FormContainer/DisplayNameContainer/DisplayNameInput
@onready var submit_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/FormContainer/SubmitButton
@onready var forgot_password_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/FormContainer/ForgotPasswordButton
@onready var auth_status_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedOutContainer/AuthStatusLabel

# Signed-in controls
@onready var signed_in_container: VBoxContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer
@onready var profile_card: PanelContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/ProfileCard
@onready var avatar_badge: PanelContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/ProfileCard/ProfileHBox/AvatarBadge
@onready var user_display_name_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/ProfileCard/ProfileHBox/VBox/NameRow/DisplayNameLabel
@onready var sync_pill_slot: CenterContainer = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/ProfileCard/ProfileHBox/VBox/NameRow/SyncPillSlot
@onready var user_email_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/ProfileCard/ProfileHBox/VBox/EmailLabel
@onready var provider_label: Label = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/ProfileCard/ProfileHBox/VBox/ProviderLabel
@onready var resend_verification_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/ResendVerificationButton
@onready var leaderboard_opt_in_toggle: CheckButton = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/LeaderboardOptInToggle
@onready var sign_out_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/SignOutButton
@onready var delete_account_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/SignedInContainer/DeleteAccountButton

# Footer
@onready var footer_close_button: Button = $CenterContainer/ModalCard/OuterVBox/MarginContainer/VBox/Footer/CloseButton

var _is_signup_mode: bool = false
var _google_verification_url: String = "https://www.google.com/device"
var _active_google_code: String = ""
var _sync_pill: _UIStatusPill = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_styles()
	_connect_signals()
	_refresh_view()

	var ufg = _get_ui_focus_guard()
	if ufg != null and ufg.has_method("push_lock"):
		ufg.push_lock(self)

	_UIMotion.fade_slide_in(modal_card, 12.0, 0.16)
	call_deferred("_update_controller_focus_navigation")
	call_deferred("_focus_default_control")


func _exit_tree() -> void:
	var ufg = _get_ui_focus_guard()
	if ufg != null and ufg.has_method("pop_lock"):
		ufg.pop_lock(self)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		if event is InputEventKey and (event.keycode == KEY_BACKSPACE or event.physical_keycode == KEY_BACKSPACE):
			return
		_on_close_pressed()
		get_viewport().set_input_as_handled()


# ── SETUP & STYLES ───────────────────────────────────────────────────────

func _setup_styles() -> void:
	if dimmer_panel != null:
		var dimmer_style := StyleBoxFlat.new()
		dimmer_style.bg_color = Color(0.02, 0.032, 0.055, 0.82)
		dimmer_panel.add_theme_stylebox_override("panel", dimmer_style)

	if modal_card != null:
		ThemeManager.apply_broadcast_card_style(modal_card, Color.TRANSPARENT, true, 14, 0)

	if header_icon_slot != null:
		for c in header_icon_slot.get_children():
			c.queue_free()
		header_icon_slot.add_child(_UIIcons.create_icon_rect("globe", 22, ThemeManager.COLOR_ACCENT_EMERALD))

	if title_label != null:
		ThemeManager.apply_display_font(title_label, 24, "bold")
		title_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_PRIMARY)

	if divider_label != null:
		ThemeManager.apply_ui_font(divider_label, 12, "semibold")
		divider_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_MUTED)

	if close_x_button != null:
		ThemeManager.apply_icon_button_style(close_x_button, 999, 10)
		_UIIcons.apply_button_icon(close_x_button, "close", 18, ThemeManager.COLOR_TEXT_SECONDARY)

	if footer_close_button != null:
		ThemeManager.apply_secondary_button_style(footer_close_button, 8)
	if submit_button != null:
		ThemeManager.apply_primary_button_style(submit_button, 8)
	if forgot_password_button != null:
		ThemeManager.apply_ui_font(forgot_password_button, 14, "semibold")
		forgot_password_button.add_theme_color_override("font_color", ThemeManager.COLOR_ACCENT_CYAN)
		forgot_password_button.add_theme_color_override("font_hover_color", ThemeManager.COLOR_ACCENT_CYAN_BRIGHT)
	if sign_out_button != null:
		ThemeManager.apply_secondary_button_style(sign_out_button, 8)
	if delete_account_button != null:
		ThemeManager.apply_danger_button_style(delete_account_button, 8)
	if resend_verification_button != null:
		ThemeManager.apply_secondary_button_style(resend_verification_button, 8)
	if google_copy_open_button != null:
		ThemeManager.apply_secondary_button_style(google_copy_open_button, 8)
	if google_cancel_button != null:
		ThemeManager.apply_secondary_button_style(google_cancel_button, 8)

	if password_toggle_button != null:
		ThemeManager.apply_icon_button_style(password_toggle_button, 8, 12)
		_UIIcons.apply_button_icon(password_toggle_button, "eye", 18, ThemeManager.COLOR_TEXT_SECONDARY)

	# LineEdit inputs + VirtualKeyboard bindings
	for inp in [email_input, password_input, display_name_input]:
		if inp != null:
			ThemeManager.apply_input_style(inp, 8)
			ThemeManager.apply_ui_font(inp, 15, "regular")
			inp.virtual_keyboard_enabled = true

	if tab_track != null:
		var track_style := StyleBoxFlat.new()
		track_style.bg_color = Color(0.039, 0.063, 0.098, 0.94)
		track_style.border_color = ThemeManager.COLOR_BORDER_SUBTLE
		track_style.set_border_width_all(1)
		track_style.set_corner_radius_all(999)
		track_style.content_margin_left = 5
		track_style.content_margin_right = 5
		track_style.content_margin_top = 4
		track_style.content_margin_bottom = 4
		tab_track.add_theme_stylebox_override("panel", track_style)

	if profile_card != null:
		ThemeManager.apply_broadcast_card_style(profile_card, ThemeManager.COLOR_ACCENT_GOLD, false, 12, 16)

	if avatar_badge != null:
		var av_style := StyleBoxFlat.new()
		av_style.bg_color = Color(0.96, 0.62, 0.04, 0.16)
		av_style.border_color = Color(0.96, 0.62, 0.04, 0.55)
		av_style.set_border_width_all(1)
		av_style.set_corner_radius_all(999)
		av_style.content_margin_left = 12
		av_style.content_margin_right = 12
		av_style.content_margin_top = 12
		av_style.content_margin_bottom = 12
		avatar_badge.add_theme_stylebox_override("panel", av_style)
		for c in avatar_badge.get_children():
			c.queue_free()
		avatar_badge.add_child(_UIIcons.create_icon_rect("user_avatar", 26, ThemeManager.COLOR_ACCENT_GOLD_BRIGHT))

	if user_display_name_label != null:
		ThemeManager.apply_display_font(user_display_name_label, 22, "bold")
	if user_email_label != null:
		ThemeManager.apply_ui_font(user_email_label, 14, "medium")
	if provider_label != null:
		ThemeManager.apply_ui_font(provider_label, 12, "regular")
	if leaderboard_opt_in_toggle != null:
		ThemeManager.apply_ui_font(leaderboard_opt_in_toggle, 14, "medium")

	if sync_pill_slot != null and _sync_pill == null:
		_sync_pill = _UIStatusPill.new()
		_sync_pill.set_status("CLOUD SYNCED", ThemeManager.COLOR_ACCENT_EMERALD, true, "cloud_sync")
		sync_pill_slot.add_child(_sync_pill)

	if google_device_panel != null:
		ThemeManager.apply_broadcast_card_style(google_device_panel, ThemeManager.COLOR_ACCENT_CYAN, false, 10, 16)
	if google_code_label != null:
		ThemeManager.apply_mono_font(google_code_label, 28, "bold")
	if google_status_label != null:
		ThemeManager.apply_ui_font(google_status_label, 12, "medium")
	if auth_status_label != null:
		ThemeManager.apply_ui_font(auth_status_label, 13, "semibold")

	_update_tab_button_styles()

	var focus_box := StyleBoxFlat.new()
	focus_box.bg_color = Color(0, 0, 0, 0)
	focus_box.border_color = ThemeManager.COLOR_BORDER_FOCUS
	focus_box.set_border_width_all(2)
	focus_box.set_corner_radius_all(8)

	var focusable_controls: Array[Control] = [
		close_x_button, google_button, google_copy_open_button, google_cancel_button,
		tab_signin_button, tab_signup_button, email_input, password_input, password_toggle_button,
		display_name_input, submit_button, forgot_password_button,
		resend_verification_button, leaderboard_opt_in_toggle, sign_out_button,
		delete_account_button, footer_close_button
	]
	for c in focusable_controls:
		if c != null:
			c.focus_mode = Control.FOCUS_ALL
			if c != tab_signin_button and c != tab_signup_button:
				c.add_theme_stylebox_override("focus", focus_box)

	_apply_standard_google_button_style()


func _update_tab_button_styles() -> void:
	if tab_signin_button == null or tab_signup_button == null:
		return
	ThemeManager.apply_pill_tab_style(tab_signin_button, not _is_signup_mode, ThemeManager.COLOR_ACCENT_EMERALD)
	ThemeManager.apply_pill_tab_style(tab_signup_button, _is_signup_mode, ThemeManager.COLOR_ACCENT_EMERALD)


func _apply_standard_google_button_style() -> void:
	if google_button == null:
		return

	var g_normal := StyleBoxFlat.new()
	g_normal.bg_color = Color(1.0, 1.0, 1.0, 1.0)
	g_normal.border_color = Color(0.455, 0.467, 0.459, 1.0)
	g_normal.set_border_width_all(1)
	g_normal.set_corner_radius_all(8)
	g_normal.content_margin_left = 14
	g_normal.content_margin_right = 14
	g_normal.content_margin_top = 8
	g_normal.content_margin_bottom = 8

	var g_hover := g_normal.duplicate()
	g_hover.bg_color = Color(0.949, 0.949, 0.949, 1.0)
	g_hover.border_color = Color(0.35, 0.36, 0.36, 1.0)

	var g_pressed := g_normal.duplicate()
	g_pressed.bg_color = Color(0.910, 0.918, 0.929, 1.0)
	g_pressed.border_color = Color(0.259, 0.522, 0.957, 1.0)

	var g_focus := g_normal.duplicate()
	g_focus.bg_color = Color(1.0, 1.0, 1.0, 1.0)
	g_focus.border_color = ThemeManager.COLOR_BORDER_FOCUS
	g_focus.set_border_width_all(3)

	google_button.add_theme_stylebox_override("normal", g_normal)
	google_button.add_theme_stylebox_override("hover", g_hover)
	google_button.add_theme_stylebox_override("pressed", g_pressed)
	google_button.add_theme_stylebox_override("focus", g_focus)

	var dark_text := Color(0.122, 0.122, 0.122, 1.0)
	google_button.add_theme_color_override("font_color", dark_text)
	google_button.add_theme_color_override("font_hover_color", dark_text)
	google_button.add_theme_color_override("font_pressed_color", dark_text)
	google_button.add_theme_color_override("font_focus_color", dark_text)
	google_button.add_theme_color_override("icon_normal_color", Color.WHITE)
	google_button.add_theme_color_override("icon_hover_color", Color.WHITE)
	google_button.add_theme_color_override("icon_pressed_color", Color.WHITE)
	google_button.add_theme_color_override("icon_focus_color", Color.WHITE)
	google_button.add_theme_constant_override("h_separation", 12)
	google_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	google_button.text = "Sign in with Google"
	ThemeManager.apply_ui_font(google_button, 15, "semibold")

	var svg_str := '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 48 48"><path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"/><path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/><path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/><path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/></svg>'
	var img := Image.new()
	if img.load_svg_from_string(svg_str) == OK:
		google_button.icon = ImageTexture.create_from_image(img)


func _connect_signals() -> void:
	close_x_button.pressed.connect(_on_close_pressed)
	footer_close_button.pressed.connect(_on_close_pressed)

	google_button.pressed.connect(_on_google_sign_in_pressed)
	google_copy_open_button.pressed.connect(_on_google_copy_open_pressed)
	google_cancel_button.pressed.connect(_on_google_cancel_pressed)

	tab_signin_button.pressed.connect(func(): _set_auth_mode(false))
	tab_signup_button.pressed.connect(func(): _set_auth_mode(true))

	if password_toggle_button != null:
		password_toggle_button.pressed.connect(_on_toggle_password_visibility)

	submit_button.pressed.connect(_on_submit_pressed)
	forgot_password_button.pressed.connect(_on_forgot_password_pressed)

	resend_verification_button.pressed.connect(_on_resend_verification_pressed)
	leaderboard_opt_in_toggle.toggled.connect(_on_leaderboard_opt_in_toggled)
	sign_out_button.pressed.connect(_on_sign_out_pressed)
	delete_account_button.pressed.connect(_on_delete_account_pressed)

	var vkb = _get_virtual_keyboard()
	if vkb != null and vkb.has_method("open_for"):
		for inp in [email_input, password_input, display_name_input]:
			if inp != null:
				inp.text_submitted.connect(func(_t: String):
					if inp == password_input and not _is_signup_mode:
						_on_submit_pressed()
				)

	var auth = _get_cloud_auth()
	if auth != null:
		if not auth.auth_state_changed.is_connected(_on_auth_state_changed):
			auth.auth_state_changed.connect(_on_auth_state_changed)
		if not auth.google_device_code_received.is_connected(_on_google_device_code_received):
			auth.google_device_code_received.connect(_on_google_device_code_received)
		if not auth.auth_error.is_connected(_on_auth_error):
			auth.auth_error.connect(_on_auth_error)


func _on_toggle_password_visibility() -> void:
	if password_input == null:
		return
	password_input.secret = not password_input.secret
	var tint := ThemeManager.COLOR_ACCENT_CYAN if not password_input.secret else ThemeManager.COLOR_TEXT_SECONDARY
	if password_toggle_button != null:
		_UIIcons.apply_button_icon(password_toggle_button, "eye", 18, tint)


# ── VIEW SWITCHING & RENDERING ───────────────────────────────────────────

func _refresh_view() -> void:
	var auth = _get_cloud_auth()
	var signed_in: bool = auth != null and auth.is_signed_in()

	signed_out_container.visible = not signed_in
	signed_in_container.visible = signed_in
	google_device_panel.visible = false
	google_button.visible = not signed_in

	if signed_in:
		user_display_name_label.text = auth.get_display_name() if not auth.get_display_name().is_empty() else "Golfer"
		user_email_label.text = auth.get_email()
		provider_label.text = "Account Provider: %s" % str(auth.get_user_dictionary().get("provider_id", "Email/Password"))
		resend_verification_button.visible = not auth.is_email_verified()
		if _sync_pill != null:
			if auth.is_email_verified():
				_sync_pill.set_status("CLOUD SYNCED", ThemeManager.COLOR_ACCENT_EMERALD, true, "cloud_sync")
			else:
				_sync_pill.set_status("UNVERIFIED", ThemeManager.COLOR_ACCENT_GOLD, true, "warning")
		_load_user_leaderboard_setting()
	else:
		_set_auth_mode(_is_signup_mode)

	_update_controller_focus_navigation()


func _set_auth_mode(is_signup: bool) -> void:
	_is_signup_mode = is_signup
	display_name_container.visible = is_signup
	submit_button.text = "Create Account" if is_signup else "Sign In"
	forgot_password_button.visible = not is_signup
	auth_status_label.text = ""

	_update_tab_button_styles()
	_update_controller_focus_navigation()


func _load_user_leaderboard_setting() -> void:
	var auth = _get_cloud_auth()
	if auth == null or not auth.is_signed_in():
		return
	var uid: String = auth.get_uid()
	var doc: Dictionary = await auth.firestore.get_doc("users/%s" % uid, false)
	if doc.get("ok", false) and doc.get("data") is Dictionary:
		var data: Dictionary = doc["data"]
		leaderboard_opt_in_toggle.set_pressed_no_signal(bool(data.get("leaderboard_opt_in", true)))
	else:
		leaderboard_opt_in_toggle.set_pressed_no_signal(true)


# ── CONTROLLER / GAMEPAD FOCUS MANAGEMENT ────────────────────────────────

func _update_controller_focus_navigation() -> void:
	var active_controls: Array[Control] = []

	var auth = _get_cloud_auth()
	var signed_in: bool = auth != null and auth.is_signed_in()

	active_controls.append(close_x_button)

	if not signed_in:
		if google_device_panel.visible:
			active_controls.append(google_copy_open_button)
			active_controls.append(google_cancel_button)
		else:
			active_controls.append(google_button)
			active_controls.append(tab_signin_button)
			active_controls.append(tab_signup_button)
			active_controls.append(email_input)
			active_controls.append(password_input)
			if _is_signup_mode:
				active_controls.append(display_name_input)
			active_controls.append(submit_button)
			if not _is_signup_mode:
				active_controls.append(forgot_password_button)
	else:
		if resend_verification_button.visible:
			active_controls.append(resend_verification_button)
		active_controls.append(leaderboard_opt_in_toggle)
		active_controls.append(sign_out_button)
		active_controls.append(delete_account_button)

	active_controls.append(footer_close_button)

	var n := active_controls.size()
	for i in range(n):
		var cur := active_controls[i]
		var prev := active_controls[(i - 1 + n) % n]
		var next := active_controls[(i + 1) % n]

		cur.focus_neighbor_top = cur.get_path_to(prev)
		cur.focus_neighbor_bottom = cur.get_path_to(next)
		cur.focus_neighbor_left = cur.get_path_to(prev)
		cur.focus_neighbor_right = cur.get_path_to(next)

	if not signed_in and not google_device_panel.visible:
		tab_signin_button.focus_neighbor_right = tab_signin_button.get_path_to(tab_signup_button)
		tab_signup_button.focus_neighbor_left = tab_signup_button.get_path_to(tab_signin_button)
		if password_toggle_button != null:
			password_input.focus_neighbor_right = password_input.get_path_to(password_toggle_button)
			password_toggle_button.focus_neighbor_left = password_toggle_button.get_path_to(password_input)
			password_toggle_button.focus_neighbor_top = password_toggle_button.get_path_to(email_input)
			password_toggle_button.focus_neighbor_bottom = password_toggle_button.get_path_to(display_name_input if _is_signup_mode else submit_button)


func _focus_default_control() -> void:
	var auth = _get_cloud_auth()
	if auth != null and auth.is_signed_in():
		leaderboard_opt_in_toggle.grab_focus()
	else:
		google_button.grab_focus()


# ── ACTION HANDLERS ──────────────────────────────────────────────────────

func _on_google_sign_in_pressed() -> void:
	var auth = _get_cloud_auth()
	if auth == null:
		return
	auth_status_label.text = "Contacting Google..."
	auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)
	var res: Dictionary = await auth.start_google_sign_in()
	if res.get("ok", false):
		_refresh_view()
	else:
		auth_status_label.text = res.get("error", "Google sign in failed")
		auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)


func _on_google_device_code_received(user_code: String, verification_url: String, expires_in: int) -> void:
	_active_google_code = user_code
	_google_verification_url = verification_url
	google_code_label.text = user_code
	google_status_label.text = "Waiting for approval in browser (%ds)..." % expires_in
	google_device_panel.visible = true
	google_button.visible = false
	_update_controller_focus_navigation()
	google_copy_open_button.grab_focus()


func _on_google_copy_open_pressed() -> void:
	if not _active_google_code.is_empty():
		DisplayServer.clipboard_set(_active_google_code)
	OS.shell_open(_google_verification_url)
	google_status_label.text = "Code copied! Approve sign-in in your browser window."


func _on_google_cancel_pressed() -> void:
	var auth = _get_cloud_auth()
	if auth != null:
		auth.cancel_google_sign_in()
	google_device_panel.visible = false
	google_button.visible = true
	_update_controller_focus_navigation()
	google_button.grab_focus()


func _on_submit_pressed() -> void:
	var auth = _get_cloud_auth()
	if auth == null:
		return

	var email := email_input.text.strip_edges()
	var pass_txt := password_input.text
	var dname := display_name_input.text.strip_edges()

	if email.is_empty() or pass_txt.is_empty():
		auth_status_label.text = "Please enter both email and password."
		auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)
		return

	auth_status_label.text = "Connecting..."
	auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_GOLD)

	var res: Dictionary
	if _is_signup_mode:
		res = await auth.sign_up_email(email, pass_txt, dname)
	else:
		res = await auth.sign_in_email(email, pass_txt)

	if res.get("ok", false):
		_refresh_view()
	else:
		auth_status_label.text = res.get("error", "Authentication failed")
		auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)


func _on_forgot_password_pressed() -> void:
	var auth = _get_cloud_auth()
	if auth == null:
		return
	var email := email_input.text.strip_edges()
	if email.is_empty():
		auth_status_label.text = "Please enter your email address to reset password."
		auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)
		return

	var res: Dictionary = await auth.send_password_reset(email)
	if res.get("ok", false):
		auth_status_label.text = "Password reset email sent! Check your inbox."
		auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_SUCCESS)
	else:
		auth_status_label.text = res.get("error", "Failed to send reset email")
		auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)


func _on_resend_verification_pressed() -> void:
	var auth = _get_cloud_auth()
	if auth == null:
		return
	var res: Dictionary = await auth.send_email_verification()
	if res.get("ok", false):
		resend_verification_button.text = "Verification Email Sent!"
		resend_verification_button.disabled = true


func _on_leaderboard_opt_in_toggled(toggled_on: bool) -> void:
	var auth = _get_cloud_auth()
	if auth == null or not auth.is_signed_in():
		return
	var uid: String = auth.get_uid()

	await auth.firestore.set_doc("users/%s" % uid, {
		"leaderboard_opt_in": toggled_on,
		"updated_at": Time.get_datetime_string_from_system(true, true)
	}, PackedStringArray(["leaderboard_opt_in", "updated_at"]))

	if not toggled_on:
		await auth.firestore.delete_doc("public_profiles/%s" % uid)


func _on_sign_out_pressed() -> void:
	var auth = _get_cloud_auth()
	if auth != null:
		auth.sign_out()
	_refresh_view()


func _on_delete_account_pressed() -> void:
	var auth = _get_cloud_auth()
	if auth == null:
		return
	_UIModalFrame.confirm(
		self,
		"DELETE CLOUD ACCOUNT?",
		"This permanently deletes your cloud account, public leaderboard entries, and synced data. Local profiles on this device remain untouched.",
		"Delete Account",
		true,
		func():
			var res: Dictionary = await auth.delete_account_and_cloud_data()
			if res.get("ok", false):
				_refresh_view()
	)


func _on_auth_state_changed(_is_signed_in: bool, _user: Dictionary) -> void:
	_refresh_view()


func _on_auth_error(_code: String, message: String) -> void:
	auth_status_label.text = message
	auth_status_label.add_theme_color_override("font_color", ThemeManager.COLOR_TEXT_DANGER)


func _on_close_pressed() -> void:
	var ufg = _get_ui_focus_guard()
	if ufg != null and ufg.has_method("pop_lock"):
		ufg.pop_lock(self)
	closed.emit()
	queue_free()


func _get_cloud_auth() -> Node:
	var loop = Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("CloudAuth")
	return null


func _get_ui_focus_guard() -> Node:
	var loop = Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("UIFocusGuard")
	return null


func _get_virtual_keyboard() -> Node:
	var loop = Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("VirtualKeyboardManager")
	return null
