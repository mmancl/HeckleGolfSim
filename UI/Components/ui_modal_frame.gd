class_name UIModalFrame
extends Control

const _UIIcons = preload("res://UI/Components/ui_icons.gd")
const _UIMotion = preload("res://UI/Components/ui_motion.gd")

## Modern Obsidian-Slate modal shell replacing raw ConfirmationDialog / AcceptDialog windows (UH2, UH8).
## Automatically acquires and releases UIFocusGuard lock across open(), close(), and abrupt freeing.

signal closed
signal confirmed
signal cancelled

var body_container: VBoxContainer
var footer_container: HBoxContainer
var _scrim: ColorRect
var _card: PanelContainer
var _accent_bar: ColorRect
var _icon_rect: TextureRect
var _title_label: Label
var _close_btn: Button
var _body_scroll: ScrollContainer
var _is_open: bool = false
var _max_width: float = 560.0
var _max_body_height: float = 540.0
var _accent_color: Color = Color("#10B981")


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 90

	_scrim = ColorRect.new()
	_scrim.name = "Scrim"
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.color = Color(0.02, 0.032, 0.055, 0.80)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	_card.name = "ModalCard"
	_card.custom_minimum_size = Vector2(460, 0)
	_card.clip_contents = true
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.055, 0.086, 0.133, 0.98)
	card_style.border_color = Color(0.58, 0.64, 0.72, 0.28)
	card_style.set_border_width_all(1)
	card_style.set_corner_radius_all(14)
	card_style.shadow_color = Color(0, 0, 0, 0.65)
	card_style.shadow_size = 24
	_card.add_theme_stylebox_override("panel", card_style)
	center.add_child(_card)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 0)
	_card.add_child(outer_vbox)

	_accent_bar = ColorRect.new()
	_accent_bar.custom_minimum_size = Vector2(0, 4)
	_accent_bar.color = _accent_color
	outer_vbox.add_child(_accent_bar)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 20)
	pad.add_theme_constant_override("margin_bottom", 20)
	outer_vbox.add_child(pad)

	var content_vbox := VBoxContainer.new()
	content_vbox.add_theme_constant_override("separation", 16)
	pad.add_child(content_vbox)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	content_vbox.add_child(header)

	_icon_rect = _UIIcons.create_icon_rect("info", 22, _accent_color)
	header.add_child(_icon_rect)

	_title_label = Label.new()
	_title_label.name = "ModalTitle"
	_title_label.text = "MODAL"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_display_font(_title_label, 24, "bold")
	_title_label.add_theme_color_override("font_color", Color("#F8FAFC"))
	header.add_child(_title_label)

	_close_btn = Button.new()
	_close_btn.name = "CloseButton"
	_close_btn.text = ""
	_close_btn.custom_minimum_size = Vector2(44, 44)
	_close_btn.focus_mode = Control.FOCUS_ALL
	ThemeManager.apply_icon_button_style(_close_btn, 999, 10)
	_UIIcons.apply_button_icon(_close_btn, "close", 18, Color("#CBD5E1"))
	_close_btn.pressed.connect(func(): cancel_and_close())
	header.add_child(_close_btn)

	# Body scroll slot
	_body_scroll = ScrollContainer.new()
	_body_scroll.name = "BodyScroll"
	_body_scroll.follow_focus = true
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.custom_minimum_size = Vector2(0, 80)
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ThemeManager.apply_scroll_container_style(_body_scroll, 14)
	content_vbox.add_child(_body_scroll)

	var body_pad := MarginContainer.new()
	body_pad.name = "BodyPad"
	body_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_pad.add_theme_constant_override("margin_right", 20)
	_body_scroll.add_child(body_pad)

	body_container = VBoxContainer.new()
	body_container.name = "BodyContainer"
	body_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_container.add_theme_constant_override("separation", 12)
	body_container.minimum_size_changed.connect(_fit_body_height)
	body_pad.add_child(body_container)

	# Footer
	footer_container = HBoxContainer.new()
	footer_container.name = "FooterContainer"
	footer_container.alignment = BoxContainer.ALIGNMENT_END
	footer_container.add_theme_constant_override("separation", 12)
	content_vbox.add_child(footer_container)


func configure(title_text: String, icon_id: String = "info", max_width_px: float = 560.0, accent_color: Color = Color("#10B981"), max_body_height: float = 540.0) -> void:
	_title_label.text = title_text
	_max_width = max_width_px
	_max_body_height = max_body_height
	_accent_color = accent_color
	_accent_bar.color = accent_color
	_card.custom_minimum_size = Vector2(minf(max_width_px, 960.0), 0)
	_fit_body_height()
	if not icon_id.is_empty():
		_icon_rect.texture = _UIIcons.get_icon(icon_id, 24)
		_icon_rect.modulate = accent_color
		_icon_rect.visible = true
	else:
		_icon_rect.visible = false


func add_footer_button(label_text: String, style_kind: String = "secondary", callback: Callable = Callable(), min_width: float = 130.0) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size = Vector2(min_width, 46)
	match style_kind:
		"primary":
			ThemeManager.apply_primary_button_style(btn, 8)
		"danger":
			ThemeManager.apply_danger_button_style(btn, 8)
		_:
			ThemeManager.apply_secondary_button_style(btn, 8)
	if callback.is_valid():
		btn.pressed.connect(callback)
	footer_container.add_child(btn)
	return btn


func open(initial_focus: Control = null) -> void:
	if _is_open:
		return
	_is_open = true
	visible = true
	_fit_body_height()
	call_deferred("_fit_body_height")
	var ufg := _get_focus_guard()
	if ufg != null and ufg.has_method("push_lock"):
		ufg.push_lock(self)
	if initial_focus != null and is_instance_valid(initial_focus):
		initial_focus.call_deferred("grab_focus")
	elif footer_container.get_child_count() > 0:
		var last_btn := footer_container.get_child(footer_container.get_child_count() - 1) as Control
		if last_btn != null:
			last_btn.call_deferred("grab_focus")
	else:
		_close_btn.call_deferred("grab_focus")
	_UIMotion.fade_slide_in(_card, 12.0, 0.16)


func close(free_self: bool = true) -> void:
	_release_focus_lock()
	visible = false
	closed.emit()
	if free_self and is_inside_tree():
		queue_free()


func cancel_and_close(free_self: bool = true) -> void:
	cancelled.emit()
	close(free_self)


func _release_focus_lock() -> void:
	if not _is_open:
		return
	_is_open = false
	var ufg := _get_focus_guard()
	if ufg != null and ufg.has_method("pop_lock"):
		ufg.pop_lock(self, true)


func _exit_tree() -> void:
	_release_focus_lock()


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open or not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		cancel_and_close()


func _fit_body_height() -> void:
	if not is_inside_tree() or body_container == null or _body_scroll == null:
		return
	var vp_size := get_viewport_rect().size
	var cap_h := minf(_max_body_height, maxf(180.0, vp_size.y * 0.72))
	var content_h := body_container.get_combined_minimum_size().y + 8.0
	_body_scroll.custom_minimum_size = Vector2(0, clampf(content_h, 80.0, cap_h))


func _get_focus_guard() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree and loop.root != null:
		return loop.root.get_node_or_null("UIFocusGuard")
	return null


static func confirm(parent: Node, title_text: String, message_text: String, confirm_text: String = "Confirm", is_danger: bool = false, on_confirm: Callable = Callable(), cancel_text: String = "Cancel") -> Control:
	var script_res: GDScript = load("res://UI/Components/ui_modal_frame.gd")
	var modal = script_res.new()
	var accent := ThemeManager.COLOR_ACCENT_CRIMSON if is_danger else ThemeManager.COLOR_ACCENT_EMERALD
	var icon := "warning" if is_danger else "info"
	modal.configure(title_text, icon, 520.0, accent)

	var lbl := Label.new()
	lbl.text = message_text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ThemeManager.apply_ui_font(lbl, 15, "regular")
	lbl.add_theme_color_override("font_color", Color("#CBD5E1"))
	modal.body_container.add_child(lbl)

	modal.add_footer_button(cancel_text, "secondary", func(): modal.cancel_and_close())
	var confirm_btn: Button = modal.add_footer_button(confirm_text, "danger" if is_danger else "primary", func():
		modal.confirmed.emit()
		modal.close()
		if on_confirm.is_valid():
			on_confirm.call()
	)
	if parent != null and is_instance_valid(parent):
		parent.add_child(modal)
		modal.open(confirm_btn)
	return modal
