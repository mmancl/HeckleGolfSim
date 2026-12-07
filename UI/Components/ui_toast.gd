class_name UIToast
extends PanelContainer

const _UIIcons = preload("res://UI/Components/ui_icons.gd")

## Top-center broadcast slide-down notification pill (zero input blocking).

static func show_toast(parent: Node, message: String, kind: String = "info", duration: float = 3.0) -> PanelContainer:
	var script_res: GDScript = load("res://UI/Components/ui_toast.gd")
	var toast = script_res.new()
	toast._configure(message, kind, duration)
	if parent != null and is_instance_valid(parent):
		parent.add_child(toast)
		toast._animate_lifecycle(duration)
	return toast


func _configure(message: String, kind: String, _duration: float) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 110
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.0
	anchor_bottom = 0.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	offset_top = 20.0

	var accent := ThemeManager.COLOR_ACCENT_CYAN
	var icon_id := "info"
	match kind:
		"success":
			accent = ThemeManager.COLOR_ACCENT_EMERALD
			icon_id = "check"
		"warning":
			accent = ThemeManager.COLOR_ACCENT_GOLD
			icon_id = "warning"
		"error", "danger":
			accent = ThemeManager.COLOR_ACCENT_CRIMSON
			icon_id = "warning"

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.085, 0.13, 0.96)
	style.border_color = Color(accent.r, accent.g, accent.b, 0.75)
	style.set_border_width_all(1)
	style.border_width_top = 3
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 18
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 14
	add_theme_stylebox_override("panel", style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hbox)

	hbox.add_child(_UIIcons.create_icon_rect(icon_id, 18, accent))

	var lbl := Label.new()
	lbl.text = message
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ThemeManager.apply_ui_font(lbl, 14, "semibold")
	lbl.add_theme_color_override("font_color", Color("#F8FAFC"))
	hbox.add_child(lbl)


func _animate_lifecycle(duration: float) -> void:
	if not is_inside_tree():
		return
	modulate.a = 0.0
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.18)
	tw.tween_interval(maxf(duration, 0.5))
	tw.tween_property(self, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func():
		if is_inside_tree():
			queue_free()
	)
