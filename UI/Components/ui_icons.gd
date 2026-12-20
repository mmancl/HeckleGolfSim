class_name UIIcons
extends RefCounted

## Vector SVG icon registry for UI-WP-01 (zero-emoji UH4 guarantee).
## Renders crisp 24x24 single-color SVGs tinted cleanly via TextureRect/Button modulate.

const ICON_DIR := "res://assets/icons/ui/"

static var _cache: Dictionary = {}
static var _fallback_tex: Texture2D = null


static func get_icon(icon_id: String, size_px: int = 24) -> Texture2D:
	# Oversample 2x so vector SVGs stay razor-sharp under fractional viewport scaling (1080p/1440p/4K/HiDPI)
	var raster_px := maxi(size_px * 2, 48)
	var key := "%s:%d" % [icon_id, raster_px]
	if _cache.has(key):
		return _cache[key]

	var path := ICON_DIR + icon_id + ".svg"
	if FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			var scale_factor := maxf(float(raster_px) / 24.0, 2.0)
			var img := Image.new()
			if img.load_svg_from_buffer(bytes, scale_factor) == OK:
				img.generate_mipmaps()
				var tex := ImageTexture.create_from_image(img)
				_cache[key] = tex
				return tex

	# Fallback to ResourceLoader if packed in PCK export where FileAccess may defer to imported stream
	if ResourceLoader.exists(path):
		var res = ResourceLoader.load(path)
		if res is Texture2D:
			_cache[key] = res
			return res

	return _get_fallback_texture(size_px)


static func has_icon(icon_id: String) -> bool:
	var path := ICON_DIR + icon_id + ".svg"
	return FileAccess.file_exists(path) or ResourceLoader.exists(path)


static func create_icon_rect(icon_id: String, size_px: int = 20, tint: Color = Color.WHITE) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = get_icon(icon_id, maxi(size_px, 24))
	rect.custom_minimum_size = Vector2(size_px, size_px)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rect.modulate = tint
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func get_icon_exact(icon_id: String, target_px: int = 24) -> Texture2D:
	var px := maxi(target_px, 12)
	var key := "exact:%s:%d" % [icon_id, px]
	if _cache.has(key):
		return _cache[key]

	var path := ICON_DIR + icon_id + ".svg"
	if FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			var scale_factor := float(px) / 24.0
			var img := Image.new()
			if img.load_svg_from_buffer(bytes, scale_factor) == OK:
				var tex := ImageTexture.create_from_image(img)
				_cache[key] = tex
				return tex
	return get_icon(icon_id, px)


static func apply_button_icon(btn: Button, icon_id: String, size_px: int = 18, tint: Color = Color.WHITE) -> void:
	if btn == null:
		return
	if btn.text.is_empty():
		btn.icon = get_icon(icon_id, maxi(size_px, 24))
		btn.expand_icon = true
		btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	else:
		# Non-expanding exact-size icon ensures Godot reserves full icon width in Button.get_minimum_size()
		# so text never squeezes or collapses the icon on compact buttons.
		btn.icon = get_icon_exact(icon_id, size_px)
		btn.expand_icon = false
		btn.add_theme_constant_override("h_separation", 6)
	btn.add_theme_constant_override("icon_max_width", size_px)
	btn.add_theme_color_override("icon_normal_color", tint)
	btn.add_theme_color_override("icon_hover_color", tint.lightened(0.15))
	btn.add_theme_color_override("icon_pressed_color", tint.darkened(0.15))
	btn.add_theme_color_override("icon_focus_color", tint.lightened(0.15))


static func _get_fallback_texture(size_px: int) -> Texture2D:
	if _fallback_tex != null:
		return _fallback_tex
	var s := maxi(size_px, 8)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0.35))
	_fallback_tex = ImageTexture.create_from_image(img)
	return _fallback_tex
