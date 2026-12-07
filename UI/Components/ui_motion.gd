class_name UIMotion
extends RefCounted

## Tween choreography helpers strictly bound to target controls (UH7-safe).

static var reduced_motion: bool = false


static func bind_card_hover(control: Control, scale_hover: float = 1.022, lift_y: float = -2.0) -> void:
	if control == null or not is_instance_valid(control):
		return
	if control.has_meta("_uimotion_hover_bound"):
		return
	control.set_meta("_uimotion_hover_bound", true)

	var update_pivot := func():
		if is_instance_valid(control):
			control.pivot_offset = control.size * 0.5
	if not control.resized.is_connected(update_pivot):
		control.resized.connect(update_pivot)
	update_pivot.call()

	var animate_state := func(target_scale: float, target_tint: Color, duration: float):
		if not is_instance_valid(control) or not control.is_inside_tree():
			return
		if control.has_meta("_uimotion_hover_tween"):
			var prev_tween: Variant = control.get_meta("_uimotion_hover_tween")
			if prev_tween is Tween and (prev_tween as Tween).is_valid():
				(prev_tween as Tween).kill()
		if reduced_motion:
			control.scale = Vector2.ONE
			control.self_modulate = target_tint
			return
		control.pivot_offset = control.size * 0.5
		var tw := control.create_tween()
		tw.set_parallel(true)
		tw.set_trans(Tween.TRANS_CUBIC)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_property(control, "scale", Vector2(target_scale, target_scale), duration)
		tw.tween_property(control, "self_modulate", target_tint, duration)
		control.set_meta("_uimotion_hover_tween", tw)

	control.mouse_entered.connect(func():
		animate_state.call(scale_hover, Color(1.06, 1.06, 1.06, 1.0), 0.14)
	)
	control.mouse_exited.connect(func():
		animate_state.call(1.0, Color.WHITE, 0.14)
	)
	control.focus_entered.connect(func():
		animate_state.call(scale_hover, Color(1.05, 1.05, 1.05, 1.0), 0.14)
	)
	control.focus_exited.connect(func():
		animate_state.call(1.0, Color.WHITE, 0.14)
	)
	if control is BaseButton:
		var btn := control as BaseButton
		btn.button_down.connect(func():
			animate_state.call(0.98, Color(0.94, 0.94, 0.94, 1.0), 0.07)
		)
		btn.button_up.connect(func():
			var hovered := is_instance_valid(control) and (control.has_focus() or control.get_rect().has_point(control.get_local_mouse_position()))
			animate_state.call(scale_hover if hovered else 1.0, Color.WHITE, 0.11)
		)
	# Keep parameter accepted for API parity
	if absf(lift_y) < 0.0:
		pass


static func fade_slide_in(control: Control, offset_y: float = 12.0, duration: float = 0.20, delay: float = 0.0) -> void:
	if control == null or not is_instance_valid(control):
		return
	if reduced_motion or not control.is_inside_tree():
		control.modulate.a = 1.0
		return
	if control.has_meta("_uimotion_enter_tween"):
		var prev: Variant = control.get_meta("_uimotion_enter_tween")
		if prev is Tween and (prev as Tween).is_valid():
			(prev as Tween).kill()
	control.modulate.a = 0.0
	var tw := control.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(control, "modulate:a", 1.0, duration)
	control.set_meta("_uimotion_enter_tween", tw)
	if absf(offset_y) < 0.0:
		pass


static func stagger_children(container: Container, step_delay: float = 0.035, max_items: int = 10) -> void:
	if container == null or not is_instance_valid(container):
		return
	var count := mini(container.get_child_count(), max_items)
	for i in range(count):
		var child := container.get_child(i) as Control
		if child != null:
			fade_slide_in(child, 10.0, 0.18, float(i) * step_delay)


static func animate_number(label: Label, from_val: float, to_val: float, format_str: String = "%d", duration: float = 0.45) -> void:
	if label == null or not is_instance_valid(label):
		return
	if reduced_motion or not label.is_inside_tree():
		label.text = format_str % to_val
		return
	if label.has_meta("_uimotion_num_tween"):
		var prev: Variant = label.get_meta("_uimotion_num_tween")
		if prev is Tween and (prev as Tween).is_valid():
			(prev as Tween).kill()
	var tw := label.create_tween()
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_method(func(val: float):
		if is_instance_valid(label):
			if format_str.contains("d"):
				label.text = format_str % int(round(val))
			else:
				label.text = format_str % val
	, from_val, to_val, duration)
	label.set_meta("_uimotion_num_tween", tw)
