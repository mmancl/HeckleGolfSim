class_name ThemeManager
extends Node

# --- Heckle Golf Simulator Design System Tokens (v2: Modern Sports Broadcast & Pro Sim) ---

# Foundation v2 Surfaces & Accents
const COLOR_BG_OBSIDIAN = Color("#070C12")
const COLOR_BG_SLATE = Color("#0D1520")
const COLOR_SURFACE_CARD = Color("#131F2EEB")
const COLOR_SURFACE_CARD_HOVER = Color("#1A2B40F5")
const COLOR_SURFACE_RECESSED = Color("#0A1019F0")
const COLOR_SURFACE_GLASS = Color("#0F1A28E8")

const COLOR_BORDER_SUBTLE = Color("#94A3B847")
const COLOR_BORDER_STRONG = Color("#94A3B870")
const COLOR_BORDER_FOCUS = Color("#38BDF8")
const COLOR_BORDER_GOLD_FOCUS = Color("#F59E0B")

const COLOR_ACCENT_EMERALD = Color("#10B981")
const COLOR_ACCENT_EMERALD_HOVER = Color("#34D399")
const COLOR_ACCENT_EMERALD_DARK = Color("#059669")
const COLOR_ACCENT_GOLD = Color("#F59E0B")
const COLOR_ACCENT_GOLD_BRIGHT = Color("#FBBF24")
const COLOR_ACCENT_CYAN = Color("#38BDF8")
const COLOR_ACCENT_CYAN_BRIGHT = Color("#7DD3FC")
const COLOR_ACCENT_CRIMSON = Color("#EF4444")

const COLOR_TEXT_PRIMARY = Color("#F8FAFC")
const COLOR_TEXT_SECONDARY = Color("#CBD5E1")

# Typography Scale
const FONT_SIZE_HERO = 42
const FONT_SIZE_H1 = 30
const FONT_SIZE_H2 = 22
const FONT_SIZE_H3 = 17
const FONT_SIZE_BODY = 15
const FONT_SIZE_CAPTION = 13
const FONT_SIZE_TELEMETRY_LG = 28
const FONT_SIZE_TELEMETRY_MD = 18
const FONT_SIZE_TELEMETRY_SM = 13

# Backward-Compatible Palette Tokens (UH10)
const COLOR_BG_OVERLAY = Color(0.027, 0.047, 0.071, 0.90)
const COLOR_GLASS_PANEL = Color(0.055, 0.088, 0.135, 0.90)
const COLOR_GLASS_BORDER = Color(0.58, 0.64, 0.72, 0.22)

const COLOR_PRIMARY_NORMAL = Color(0.02, 0.59, 0.41)
const COLOR_PRIMARY_HOVER = Color(0.06, 0.73, 0.51)
const COLOR_PRIMARY_PRESSED = Color(0.02, 0.47, 0.34)

const COLOR_SECONDARY_NORMAL = Color(0.11, 0.21, 0.34, 0.92)
const COLOR_SECONDARY_HOVER = Color(0.16, 0.30, 0.48, 0.96)
const COLOR_SECONDARY_PRESSED = Color(0.08, 0.15, 0.24, 0.96)

const COLOR_NAV_NORMAL = Color(0.08, 0.13, 0.19, 0.88)
const COLOR_NAV_HOVER = Color(0.13, 0.20, 0.30, 0.96)
const COLOR_NAV_PRESSED = Color(0.05, 0.08, 0.12, 0.96)

const COLOR_DANGER_NORMAL = Color(0.75, 0.18, 0.20)
const COLOR_DANGER_HOVER = Color(0.90, 0.24, 0.26)
const COLOR_DANGER_PRESSED = Color(0.58, 0.12, 0.14)

const COLOR_INPUT_BG = Color(0.04, 0.063, 0.098, 0.95)
const COLOR_INPUT_BORDER = Color(0.58, 0.64, 0.72, 0.28)

const COLOR_TEXT_WHITE = COLOR_TEXT_PRIMARY
const COLOR_TEXT_MUTED = Color(0.76, 0.82, 0.89)
const COLOR_TEXT_DIM = Color(0.57, 0.65, 0.74)

# High-contrast, mobile-readable semantic text tokens
const COLOR_TEXT_GOLD = Color("#FBBF24")
const COLOR_TEXT_WARNING = Color("#FBBF24")
const COLOR_TEXT_DANGER = Color("#F87171")
const COLOR_TEXT_SUCCESS = Color("#34D399")
const COLOR_TEXT_ACCENT = Color("#38BDF8")
const COLOR_SUCCESS = COLOR_TEXT_SUCCESS

# --- Font Cache & Loaders ---
static var _font_cache: Dictionary = {}
static var _scrim_cache: Dictionary = {}


static func _get_wght_axis_tag() -> int:
	var ts := TextServerManager.get_primary_interface()
	if ts != null:
		return ts.name_to_tag("wght")
	return 2003265652 # OpenType 'wght' FourCC tag (0x77676874)


static func _configure_font_file_crispness(ff: FontFile) -> void:
	if ff == null:
		return
	ff.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	ff.hinting = TextServer.HINTING_NORMAL
	ff.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	ff.generate_mipmaps = false
	ff.oversampling = 0.0


static func _load_font_file(path: String, variation_weight: int = 0) -> Font:
	var cache_key := "%s:%d" % [path, variation_weight]
	if _font_cache.has(cache_key):
		return _font_cache[cache_key]

	var base_font: Font = null
	if ResourceLoader.exists(path):
		var loaded = ResourceLoader.load(path)
		if loaded is Font:
			if loaded is FontFile:
				_configure_font_file_crispness(loaded as FontFile)
			base_font = loaded
	if base_font == null and FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			var ff := FontFile.new()
			ff.data = bytes
			_configure_font_file_crispness(ff)
			base_font = ff
	if base_font == null:
		base_font = ThemeDB.fallback_font

	if variation_weight > 0 and base_font != null and base_font != ThemeDB.fallback_font:
		var fv := FontVariation.new()
		fv.base_font = base_font
		fv.variation_opentype = { _get_wght_axis_tag(): variation_weight }
		_font_cache[cache_key] = fv
		return fv

	_font_cache[cache_key] = base_font
	return base_font


static func get_display_font(weight: String = "bold") -> Font:
	match weight:
		"semibold":
			return _load_font_file("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
		"extrabold":
			return _load_font_file("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
		_:
			return _load_font_file("res://assets/fonts/BarlowCondensed-Bold.ttf")


static func get_ui_font(weight: String = "regular") -> Font:
	match weight:
		"medium":
			return _load_font_file("res://assets/fonts/PlusJakartaSans-Medium.ttf", 550)
		"semibold":
			return _load_font_file("res://assets/fonts/PlusJakartaSans-SemiBold.ttf", 650)
		"bold":
			return _load_font_file("res://assets/fonts/PlusJakartaSans-Bold.ttf", 750)
		_:
			return _load_font_file("res://assets/fonts/PlusJakartaSans-Regular.ttf", 450)


static func get_mono_font(weight: String = "bold") -> Font:
	match weight:
		"medium":
			return _load_font_file("res://assets/fonts/JetBrainsMono-Medium.ttf", 550)
		_:
			return _load_font_file("res://assets/fonts/JetBrainsMono-Bold.ttf", 700)


static func apply_display_font(ctrl: Control, size: int = FONT_SIZE_H1, weight: String = "bold") -> void:
	if ctrl == null:
		return
	ctrl.add_theme_font_override("font", get_display_font(weight))
	ctrl.add_theme_font_size_override("font_size", size)


static func apply_ui_font(ctrl: Control, size: int = FONT_SIZE_BODY, weight: String = "regular") -> void:
	if ctrl == null:
		return
	ctrl.add_theme_font_override("font", get_ui_font(weight))
	ctrl.add_theme_font_size_override("font_size", size)


static func apply_mono_font(ctrl: Control, size: int = FONT_SIZE_TELEMETRY_MD, weight: String = "bold") -> void:
	if ctrl == null:
		return
	ctrl.add_theme_font_override("font", get_mono_font(weight))
	ctrl.add_theme_font_size_override("font_size", size)


static var _global_ui_theme: Theme = null

static func get_global_ui_theme() -> Theme:
	if _global_ui_theme != null:
		return _global_ui_theme
	var th := Theme.new()
	var ui_reg := get_ui_font("regular")
	var ui_med := get_ui_font("medium")
	var ui_semi := get_ui_font("semibold")
	var ui_bold := get_ui_font("bold")
	var mono_med := get_mono_font("medium")
	var disp_bold := get_display_font("bold")

	th.default_font = ui_med
	th.default_font_size = FONT_SIZE_BODY
	th.set_font("font", "Label", ui_med)
	th.set_color("font_color", "Label", COLOR_TEXT_PRIMARY)
	th.set_font("font", "Button", ui_semi)
	th.set_font("font", "CheckButton", ui_med)
	th.set_font("font", "CheckBox", ui_med)
	th.set_font("font", "OptionButton", ui_semi)
	th.set_font("font", "PopupMenu", ui_med)
	th.set_font("font", "LineEdit", ui_med)
	th.set_font("font", "TextEdit", ui_med)
	th.set_font("font", "ItemList", ui_med)
	th.set_font("font", "TabBar", ui_semi)
	th.set_font("font", "TabContainer", ui_semi)
	th.set_font("font", "Tree", ui_med)
	th.set_font("title_button_font", "Tree", ui_semi)
	th.set_font("normal_font", "RichTextLabel", ui_reg)
	th.set_font("bold_font", "RichTextLabel", ui_bold)
	th.set_font("italics_font", "RichTextLabel", ui_reg)
	th.set_font("bold_italics_font", "RichTextLabel", ui_bold)
	th.set_font("mono_font", "RichTextLabel", mono_med)
	th.set_font("font", "TooltipLabel", ui_med)
	th.set_font_size("font_size", "TooltipLabel", 13)
	th.set_color("font_color", "TooltipLabel", COLOR_TEXT_PRIMARY)
	th.set_font("title_font", "Window", disp_bold)
	th.set_font("title_font", "AcceptDialog", disp_bold)
	th.set_font("title_font", "ConfirmationDialog", disp_bold)

	var tooltip_panel := _create_stylebox(Color(0.04, 0.07, 0.11, 0.96), COLOR_BORDER_STRONG, 8, 1, 10, 6, 10, 6)
	tooltip_panel.shadow_color = Color(0, 0, 0, 0.45)
	tooltip_panel.shadow_size = 8
	th.set_stylebox("panel", "TooltipPanel", tooltip_panel)

	_global_ui_theme = th
	return th


static func apply_global_ui_theme(root_ctrl: Control) -> void:
	if root_ctrl == null:
		return
	root_ctrl.theme = get_global_ui_theme()
	_apply_font_tree_recursive(root_ctrl)


static func _apply_font_tree_recursive(node: Node) -> void:
	if node is Control:
		var ctrl := node as Control
		if node is SpinBox:
			var le := (node as SpinBox).get_line_edit()
			if le != null and not le.has_theme_font_override("font"):
				le.add_theme_font_override("font", get_mono_font("bold"))
		elif node is RichTextLabel:
			var rtl := node as RichTextLabel
			if not rtl.has_theme_font_override("normal_font"):
				rtl.add_theme_font_override("normal_font", get_ui_font("regular"))
			if not rtl.has_theme_font_override("bold_font"):
				rtl.add_theme_font_override("bold_font", get_ui_font("bold"))
			if not rtl.has_theme_font_override("mono_font"):
				rtl.add_theme_font_override("mono_font", get_mono_font("medium"))
		elif not ctrl.has_theme_font_override("font"):
			if node is Label or node is CheckButton or node is CheckBox:
				ctrl.add_theme_font_override("font", get_ui_font("medium"))
			elif node is OptionButton or node is Button:
				ctrl.add_theme_font_override("font", get_ui_font("semibold"))
			elif node is LineEdit or node is TextEdit:
				ctrl.add_theme_font_override("font", get_ui_font("medium"))
	for child in node.get_children():
		_apply_font_tree_recursive(child)

# --- Helper Methods for Button Styling ---

static func apply_primary_button_style(btn: Button, corner_radius: int = 8) -> void:
	var n := _create_stylebox(COLOR_PRIMARY_NORMAL, Color(COLOR_ACCENT_EMERALD_HOVER.r, COLOR_ACCENT_EMERALD_HOVER.g, COLOR_ACCENT_EMERALD_HOVER.b, 0.55), corner_radius, 1, 18, 12, 18, 12)
	n.shadow_color = Color(0.06, 0.72, 0.50, 0.22)
	n.shadow_size = 8
	_apply_button_styles(
		btn,
		n,
		_create_stylebox(COLOR_PRIMARY_HOVER, Color(1, 1, 1, 0.40), corner_radius, 1, 18, 12, 18, 12),
		_create_stylebox(COLOR_PRIMARY_PRESSED, Color(1, 1, 1, 0.20), corner_radius, 1, 18, 12, 18, 12),
		COLOR_TEXT_WHITE
	)
	if btn != null:
		btn.add_theme_font_override("font", get_ui_font("bold"))

static func apply_secondary_button_style(btn: Button, corner_radius: int = 8) -> void:
	_apply_button_styles(
		btn,
		_create_stylebox(COLOR_SECONDARY_NORMAL, Color(0.58, 0.64, 0.72, 0.28), corner_radius, 1, 18, 12, 18, 12),
		_create_stylebox(COLOR_SECONDARY_HOVER, Color(COLOR_ACCENT_CYAN.r, COLOR_ACCENT_CYAN.g, COLOR_ACCENT_CYAN.b, 0.55), corner_radius, 1, 18, 12, 18, 12),
		_create_stylebox(COLOR_SECONDARY_PRESSED, Color(1, 1, 1, 0.2), corner_radius, 1, 18, 12, 18, 12),
		COLOR_TEXT_WHITE
	)
	if btn != null:
		btn.add_theme_font_override("font", get_ui_font("semibold"))

static func apply_nav_button_style(btn: Button, corner_radius: int = 8) -> void:
	_apply_button_styles(
		btn,
		_create_stylebox(COLOR_NAV_NORMAL, COLOR_BORDER_SUBTLE, corner_radius, 1, 16, 10, 16, 10),
		_create_stylebox(COLOR_NAV_HOVER, COLOR_BORDER_STRONG, corner_radius, 1, 16, 10, 16, 10),
		_create_stylebox(COLOR_NAV_PRESSED, Color(1, 1, 1, 0.12), corner_radius, 1, 16, 10, 16, 10),
		COLOR_TEXT_WHITE
	)
	if btn != null:
		btn.add_theme_font_override("font", get_ui_font("semibold"))

static func apply_tab_button_style(btn: Button, is_active: bool, corner_radius: int = 8) -> void:
	if btn == null:
		return
	btn.disabled = false
	btn.add_theme_font_override("font", get_ui_font("semibold"))
	if is_active:
		var normal_box = _create_stylebox(Color(0.09, 0.22, 0.34, 0.96), Color(COLOR_ACCENT_CYAN.r, COLOR_ACCENT_CYAN.g, COLOR_ACCENT_CYAN.b, 0.90), corner_radius, 2, 18, 10, 18, 10)
		var hover_box = _create_stylebox(Color(0.13, 0.28, 0.42, 0.98), COLOR_ACCENT_CYAN_BRIGHT, corner_radius, 2, 18, 10, 18, 10)
		var pressed_box = _create_stylebox(Color(0.07, 0.18, 0.28, 0.98), COLOR_ACCENT_CYAN, corner_radius, 2, 18, 10, 18, 10)
		_apply_button_styles(btn, normal_box, hover_box, pressed_box, COLOR_TEXT_GOLD)
		btn.add_theme_color_override("font_hover_color", COLOR_TEXT_GOLD)
		btn.add_theme_color_override("font_focus_color", COLOR_TEXT_GOLD)
	else:
		var normal_box = _create_stylebox(Color(0.055, 0.086, 0.133, 0.80), COLOR_BORDER_SUBTLE, corner_radius, 1, 18, 10, 18, 10)
		var hover_box = _create_stylebox(Color(0.10, 0.16, 0.25, 0.92), COLOR_BORDER_STRONG, corner_radius, 1, 18, 10, 18, 10)
		var pressed_box = _create_stylebox(Color(0.04, 0.06, 0.10, 0.92), COLOR_BORDER_SUBTLE, corner_radius, 1, 18, 10, 18, 10)
		_apply_button_styles(btn, normal_box, hover_box, pressed_box, COLOR_TEXT_MUTED)
		btn.add_theme_color_override("font_hover_color", COLOR_TEXT_WHITE)
		btn.add_theme_color_override("font_focus_color", COLOR_TEXT_WHITE)


static func apply_pill_tab_style(btn: Button, is_active: bool, active_accent: Color = COLOR_ACCENT_EMERALD) -> void:
	if btn == null:
		return
	btn.disabled = false
	btn.add_theme_font_override("font", get_ui_font("bold" if is_active else "semibold"))
	if is_active:
		var use_dark_text := active_accent.get_luminance() > 0.45
		var txt_col := Color("#070C12") if use_dark_text else COLOR_TEXT_WHITE
		var n := _create_stylebox(active_accent, active_accent.lightened(0.25), 999, 1, 13, 8, 13, 8)
		var h := _create_stylebox(active_accent.lightened(0.1), Color(1, 1, 1, 0.45), 999, 1, 13, 8, 13, 8)
		var p := _create_stylebox(active_accent.darkened(0.1), active_accent, 999, 1, 13, 8, 13, 8)
		_apply_button_styles(btn, n, h, p, txt_col)
		btn.add_theme_color_override("font_hover_color", txt_col)
		btn.add_theme_color_override("font_focus_color", txt_col)
	else:
		var n := _create_stylebox(Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.0), 999, 0, 13, 8, 13, 8)
		var h := _create_stylebox(Color(0.12, 0.18, 0.27, 0.70), COLOR_BORDER_SUBTLE, 999, 1, 13, 8, 13, 8)
		var p := _create_stylebox(Color(0.08, 0.12, 0.18, 0.85), COLOR_BORDER_SUBTLE, 999, 1, 13, 8, 13, 8)
		_apply_button_styles(btn, n, h, p, COLOR_TEXT_MUTED)
		btn.add_theme_color_override("font_hover_color", COLOR_TEXT_WHITE)
		btn.add_theme_color_override("font_focus_color", COLOR_TEXT_WHITE)

static func apply_icon_button_style(btn: Button, corner_radius: int = 8, padding: int = 12) -> void:
	_apply_button_styles(
		btn,
		_create_stylebox(COLOR_NAV_NORMAL, COLOR_BORDER_SUBTLE, corner_radius, 1, padding, padding, padding, padding),
		_create_stylebox(COLOR_NAV_HOVER, COLOR_BORDER_STRONG, corner_radius, 1, padding, padding, padding, padding),
		_create_stylebox(COLOR_NAV_PRESSED, Color(1, 1, 1, 0.12), corner_radius, 1, padding, padding, padding, padding),
		COLOR_TEXT_WHITE
	)

static func apply_danger_button_style(btn: Button, corner_radius: int = 8) -> void:
	_apply_button_styles(
		btn,
		_create_stylebox(COLOR_DANGER_NORMAL, Color(COLOR_ACCENT_CRIMSON.r, COLOR_ACCENT_CRIMSON.g, COLOR_ACCENT_CRIMSON.b, 0.55), corner_radius, 1, 18, 12, 18, 12),
		_create_stylebox(COLOR_DANGER_HOVER, Color(1, 1, 1, 0.35), corner_radius, 1, 18, 12, 18, 12),
		_create_stylebox(COLOR_DANGER_PRESSED, Color(1, 1, 1, 0.2), corner_radius, 1, 18, 12, 18, 12),
		COLOR_TEXT_WHITE
	)
	if btn != null:
		btn.add_theme_font_override("font", get_ui_font("bold"))

static func apply_card_panel_style(panel: Control, is_highlighted: bool = false, corner_radius: int = 12, m_left: int = 16, m_top: int = 16, m_right: int = 16, m_bottom: int = 16) -> void:
	var bg = COLOR_SURFACE_CARD if not is_highlighted else COLOR_SURFACE_CARD_HOVER
	var border = COLOR_BORDER_SUBTLE if not is_highlighted else Color(COLOR_ACCENT_EMERALD.r, COLOR_ACCENT_EMERALD.g, COLOR_ACCENT_EMERALD.b, 0.72)
	var bw := 1 if not is_highlighted else 2
	var style = _create_stylebox(bg, border, corner_radius, bw, m_left, m_top, m_right, m_bottom)
	style.shadow_color = Color(0, 0, 0, 0.36)
	style.shadow_size = 8
	if panel is PanelContainer or panel is Panel:
		panel.add_theme_stylebox_override("panel", style)


static func apply_broadcast_card_style(panel: Control, accent_color: Color = Color.TRANSPARENT, elevated: bool = false, corner_radius: int = 12, padding: int = 16) -> void:
	if panel == null:
		return
	var bg := COLOR_SURFACE_CARD_HOVER if elevated else COLOR_SURFACE_CARD
	var has_accent := accent_color.a > 0.01
	var border := Color(accent_color.r, accent_color.g, accent_color.b, 0.65) if has_accent else COLOR_BORDER_SUBTLE
	var style := _create_stylebox(bg, border, corner_radius, 1, padding, padding, padding, padding)
	if has_accent:
		style.border_width_top = 3
	style.shadow_color = Color(0, 0, 0, 0.42 if elevated else 0.30)
	style.shadow_size = 12 if elevated else 8
	if panel is PanelContainer or panel is Panel:
		panel.add_theme_stylebox_override("panel", style)


static func apply_glass_pill_style(panel: Control, border_color: Color = COLOR_BORDER_SUBTLE, corner_radius: int = 999) -> void:
	if panel == null:
		return
	var style := _create_stylebox(COLOR_SURFACE_GLASS, border_color, corner_radius, 1, 14, 7, 14, 7)
	style.shadow_color = Color(0, 0, 0, 0.28)
	style.shadow_size = 6
	if panel is PanelContainer or panel is Panel:
		panel.add_theme_stylebox_override("panel", style)


static func apply_table_header_style(ctrl: Control) -> void:
	if ctrl == null:
		return
	var style := _create_stylebox(COLOR_SURFACE_RECESSED, COLOR_BORDER_SUBTLE, 8, 1, 12, 8, 12, 8)
	if ctrl is PanelContainer or ctrl is Panel:
		ctrl.add_theme_stylebox_override("panel", style)


static func apply_table_row_style(panel: Control, is_even: bool, is_highlighted: bool = false, highlight_color: Color = COLOR_ACCENT_EMERALD) -> void:
	if panel == null:
		return
	var bg := Color(0.055, 0.086, 0.133, 0.85) if is_even else Color(0.075, 0.118, 0.175, 0.85)
	var border := COLOR_BORDER_SUBTLE
	if is_highlighted:
		bg = Color(highlight_color.r, highlight_color.g, highlight_color.b, 0.14)
		border = Color(highlight_color.r, highlight_color.g, highlight_color.b, 0.65)
	var style := _create_stylebox(bg, border, 8, 1, 12, 8, 12, 8)
	if is_highlighted:
		style.border_width_left = 3
	if panel is PanelContainer or panel is Panel:
		panel.add_theme_stylebox_override("panel", style)


static func create_vertical_scrim_texture(top_alpha: float = 0.20, mid_alpha: float = 0.45, bottom_alpha: float = 0.92) -> GradientTexture2D:
	var key := "%.2f:%.2f:%.2f" % [top_alpha, mid_alpha, bottom_alpha]
	if _scrim_cache.has(key):
		return _scrim_cache[key]
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([
		Color(0.027, 0.047, 0.071, top_alpha),
		Color(0.027, 0.047, 0.071, mid_alpha),
		Color(0.027, 0.047, 0.071, bottom_alpha),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(0.0, 1.0)
	tex.width = 16
	tex.height = 128
	_scrim_cache[key] = tex
	return tex

static func apply_data_panel_style(panel: Control, is_highlighted: bool = false) -> void:
	if panel != null:
		panel.clip_contents = true
	var bg = COLOR_SURFACE_GLASS if not is_highlighted else COLOR_SURFACE_CARD_HOVER
	var border = COLOR_BORDER_SUBTLE if not is_highlighted else Color(COLOR_ACCENT_CYAN.r, COLOR_ACCENT_CYAN.g, COLOR_ACCENT_CYAN.b, 0.72)
	var style = _create_stylebox(bg, border, 8, 1, 10, 6, 10, 6)
	style.border_width_top = 2
	style.shadow_color = Color(0, 0, 0, 0.30)
	style.shadow_size = 6
	if panel is PanelContainer or panel is Panel:
		panel.add_theme_stylebox_override("panel", style)

static func apply_add_remove_tile_style(btn: Button) -> void:
	var corner_radius = 8
	var normal_box = _create_stylebox(COLOR_GLASS_PANEL, Color(0.30, 0.55, 0.80, 0.6), corner_radius, 1, 6, 4, 6, 4)
	var hover_box = _create_stylebox(Color(0.12, 0.20, 0.30, 0.92), Color(0.45, 0.75, 1.0, 0.9), corner_radius, 1, 6, 4, 6, 4)
	var pressed_box = _create_stylebox(Color(0.08, 0.14, 0.22, 0.95), Color(0.25, 0.50, 0.75, 0.9), corner_radius, 1, 6, 4, 6, 4)
	_apply_button_styles(btn, normal_box, hover_box, pressed_box, COLOR_TEXT_WHITE)

static func apply_modal_style(panel: Control, corner_radius: int = 12) -> void:
	var style = _create_stylebox(COLOR_GLASS_PANEL, COLOR_GLASS_BORDER, corner_radius, 1, 20, 20, 20, 20)
	style.shadow_color = Color(0, 0, 0, 0.6)
	style.shadow_size = 16
	if panel is PanelContainer or panel is Panel:
		panel.add_theme_stylebox_override("panel", style)

static func apply_input_style(control: Control, corner_radius: int = 6) -> void:
	var normal_style = _create_stylebox(COLOR_INPUT_BG, COLOR_INPUT_BORDER, corner_radius, 1, 12, 10, 12, 10)
	var focus_style = _create_stylebox(COLOR_INPUT_BG, COLOR_SECONDARY_HOVER, corner_radius, 2, 12, 10, 12, 10)
	if control is LineEdit:
		control.add_theme_stylebox_override("normal", normal_style)
		control.add_theme_stylebox_override("focus", focus_style)
		control.add_theme_color_override("font_color", COLOR_TEXT_WHITE)
		control.add_theme_color_override("placeholder_color", COLOR_TEXT_DIM)
		if control.custom_minimum_size.y < 48:
			control.custom_minimum_size.y = 48

static func apply_scrollbar_style(scrollbar: ScrollBar, width: int = -1) -> void:
	if scrollbar == null:
		return
	var is_mob = MobilePerformance.is_mobile()
	var effective_width = width
	if effective_width <= 0:
		effective_width = 56 if is_mob else 28
	elif is_mob and effective_width < 52:
		effective_width = 56

	if scrollbar is VScrollBar:
		scrollbar.custom_minimum_size = Vector2(effective_width, 0)
	else:
		scrollbar.custom_minimum_size = Vector2(0, effective_width)
	
	var corner_rad = 12 if is_mob else 8
	var pad = 4 if is_mob else 2
	var track_style = _create_stylebox(
		Color(0.04, 0.07, 0.11, 0.75),
		Color(0.24, 0.44, 0.65, 0.40),
		corner_rad, 1,
		pad + 1, pad + 1, pad + 1, pad + 1
	)
	var grabber_normal = _create_stylebox(
		COLOR_SECONDARY_HOVER,
		Color(0.45, 0.70, 0.95, 0.75),
		corner_rad, 1,
		pad, 14 if is_mob else 4, pad, 14 if is_mob else 4
	)
	var grabber_hover = _create_stylebox(
		Color(0.35, 0.65, 0.95, 0.95),
		Color(0.75, 0.90, 1.0, 0.90),
		corner_rad, 1,
		pad, 14 if is_mob else 4, pad, 14 if is_mob else 4
	)
	var grabber_pressed = _create_stylebox(
		COLOR_PRIMARY_HOVER,
		Color(0.80, 1.0, 0.80, 0.95),
		corner_rad, 1,
		pad, 14 if is_mob else 4, pad, 14 if is_mob else 4
	)

	scrollbar.add_theme_stylebox_override("scroll", track_style)
	scrollbar.add_theme_stylebox_override("scroll_focus", track_style)
	scrollbar.add_theme_stylebox_override("grabber", grabber_normal)
	scrollbar.add_theme_stylebox_override("grabber_highlight", grabber_hover)
	scrollbar.add_theme_stylebox_override("grabber_pressed", grabber_pressed)

static func apply_scroll_container_style(scroll: ScrollContainer, width: int = -1) -> void:
	if scroll == null:
		return
	var v_bar = scroll.get_v_scroll_bar()
	if v_bar != null:
		apply_scrollbar_style(v_bar, width)
	var h_bar = scroll.get_h_scroll_bar()
	if h_bar != null:
		apply_scrollbar_style(h_bar, width)
	TouchScrollHelper.attach_to(scroll)

static func pad_scroll_content(scroll: ScrollContainer, right_padding: int = -1) -> void:
	# Wraps scroll content in a right-padded margin so it never sits under the scrollbar.
	if scroll == null:
		return
	var pad := right_padding
	if pad <= 0:
		pad = (56 if MobilePerformance.is_mobile() else 28) + 8
	for child in scroll.get_children():
		if not (child is Control) or child is ScrollBar:
			continue
		var content := child as Control
		if content.get_parent() is MarginContainer:
			continue
		var wrap := MarginContainer.new()
		wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wrap.size_flags_vertical = content.size_flags_vertical
		wrap.add_theme_constant_override("margin_right", pad)
		scroll.remove_child(content)
		scroll.add_child(wrap)
		wrap.add_child(content)
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
static func apply_item_list_style(list: ItemList, scrollbar_width: int = -1) -> void:
	if list == null:
		return
	var is_mob = MobilePerformance.is_mobile()
	var effective_width = scrollbar_width
	if effective_width <= 0:
		effective_width = 56 if is_mob else 28
	elif is_mob and effective_width < 52:
		effective_width = 56

	var v_bar = list.get_v_scroll_bar()
	if v_bar != null:
		apply_scrollbar_style(v_bar, effective_width)
	var h_bar = list.get_h_scroll_bar()
	if h_bar != null:
		apply_scrollbar_style(h_bar, effective_width)

	# Clean glass panel with right padding so items don't overlap the scrollbar
	var list_panel = _create_stylebox(
		Color(0.05, 0.08, 0.12, 0.50),
		Color(0.24, 0.44, 0.65, 0.25),
		8, 1,
		14, 10, effective_width + 12, 10
	)
	list.add_theme_stylebox_override("panel", list_panel)

	# Ensure item vertical separation is touch-friendly
	if is_mob:
		var curr_v_sep = list.get_theme_constant("v_separation")
		if curr_v_sep < 24:
			list.add_theme_constant_override("v_separation", 24)

	# Keep scrollbar width enforced if layout recalculates
	if not list.resized.is_connected(_on_item_list_resized):
		list.resized.connect(_on_item_list_resized.bind(list, effective_width))

	TouchScrollHelper.attach_to(list)

static func _on_item_list_resized(list: ItemList, effective_width: int) -> void:
	if list == null:
		return
	var v_bar = list.get_v_scroll_bar()
	if v_bar != null and v_bar.custom_minimum_size.x != effective_width:
		v_bar.custom_minimum_size = Vector2(effective_width, 0)

static func _apply_button_styles(btn: Button, style_normal: StyleBoxFlat, style_hover: StyleBoxFlat, style_pressed: StyleBoxFlat, text_color: Color) -> void:
	btn.add_theme_stylebox_override("normal", style_normal)
	btn.add_theme_stylebox_override("hover", style_hover)
	btn.add_theme_stylebox_override("pressed", style_pressed)
	var style_focus = style_hover.duplicate()
	style_focus.border_color = Color(0.35, 0.82, 1.0, 0.95)
	style_focus.border_width_left = maxi(style_hover.border_width_left, 2)
	style_focus.border_width_top = maxi(style_hover.border_width_top, 2)
	style_focus.border_width_right = maxi(style_hover.border_width_right, 2)
	style_focus.border_width_bottom = maxi(style_hover.border_width_bottom, 2)
	btn.add_theme_stylebox_override("focus", style_focus)
	btn.add_theme_color_override("font_color", text_color)
	btn.add_theme_color_override("font_hover_color", text_color)
	btn.add_theme_color_override("font_pressed_color", text_color)
	if btn.custom_minimum_size.y < 48:
		btn.custom_minimum_size.y = 48
	if not btn.has_theme_font_size_override("font_size"):
		btn.add_theme_font_size_override("font_size", 16)
	elif btn.get_theme_font_size("font_size") < 15:
		btn.add_theme_font_size_override("font_size", 16)

static func _create_stylebox(bg: Color, border: Color, corner_radius: int, border_width: int, m_left: int, m_top: int, m_right: int, m_bottom: int) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.border_width_left = border_width
	style.border_width_top = border_width
	style.border_width_right = border_width
	style.border_width_bottom = border_width
	style.corner_radius_top_left = corner_radius
	style.corner_radius_top_right = corner_radius
	style.corner_radius_bottom_right = corner_radius
	style.corner_radius_bottom_left = corner_radius
	style.corner_detail = 8
	style.anti_aliasing = true
	style.anti_aliasing_size = 0.65
	style.content_margin_left = m_left
	style.content_margin_top = m_top
	style.content_margin_right = m_right
	style.content_margin_bottom = m_bottom
	return style

static var _slider_grabber_normal: Texture2D = null
static var _slider_grabber_hover: Texture2D = null
static var _slider_grabber_pressed: Texture2D = null
static var _slider_grabber_normal_mob: Texture2D = null
static var _slider_grabber_hover_mob: Texture2D = null
static var _slider_grabber_pressed_mob: Texture2D = null

static func get_slider_grabber_icon(state: String = "normal", is_mob: bool = false) -> Texture2D:
	if is_mob:
		if state == "hover" and _slider_grabber_hover_mob != null:
			return _slider_grabber_hover_mob
		if state == "pressed" and _slider_grabber_pressed_mob != null:
			return _slider_grabber_pressed_mob
		if state == "normal" and _slider_grabber_normal_mob != null:
			return _slider_grabber_normal_mob
	else:
		if state == "hover" and _slider_grabber_hover != null:
			return _slider_grabber_hover
		if state == "pressed" and _slider_grabber_pressed != null:
			return _slider_grabber_pressed
		if state == "normal" and _slider_grabber_normal != null:
			return _slider_grabber_normal

	var size: int = 36 if is_mob else 28
	var fill_hex := "#f0f7ff"
	var border_hex := "#59d1ff"
	var dot_hex := "#2e6199"
	if state == "hover":
		fill_hex = "#ffffff"
		border_hex = "#8cebff"
		dot_hex = "#3d8cd9"
	elif state == "pressed":
		fill_hex = "#d9ffeb"
		border_hex = "#59f28c"
		dot_hex = "#1f8040"

	var half: float = float(size) * 0.5
	var r: float = half - 2.5
	var bw: float = 2.4 if is_mob else 2.0
	var dot_r: float = 3.6 if is_mob else 2.8
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % [size, size, size, size] \
		+ '<circle cx="%.1f" cy="%.1f" r="%.2f" fill="#000000" fill-opacity="0.32"/>' % [half, half + 0.8, r + 1.0] \
		+ '<circle cx="%.1f" cy="%.1f" r="%.2f" fill="%s" stroke="%s" stroke-width="%.2f"/>' % [half, half, r, fill_hex, border_hex, bw] \
		+ '<circle cx="%.1f" cy="%.1f" r="%.2f" fill="%s"/>' % [half, half, dot_r, dot_hex] \
		+ '</svg>'
	var tex: Texture2D = _svg_to_texture(svg)
	if tex == null:
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		tex = ImageTexture.create_from_image(img)
	if is_mob:
		if state == "hover":
			_slider_grabber_hover_mob = tex
		elif state == "pressed":
			_slider_grabber_pressed_mob = tex
		else:
			_slider_grabber_normal_mob = tex
	else:
		if state == "hover":
			_slider_grabber_hover = tex
		elif state == "pressed":
			_slider_grabber_pressed = tex
		else:
			_slider_grabber_normal = tex
	return tex

static func apply_slider_style(slider: Slider, min_height: int = -1, min_width: int = -1) -> void:
	if slider == null:
		return
	var is_mob = MobilePerformance.is_mobile()
	var effective_height = min_height
	if effective_height <= 0:
		effective_height = 48 if is_mob else 36
	elif is_mob and effective_height < 44:
		effective_height = 48

	var current_min = slider.custom_minimum_size
	var target_w = maxf(current_min.x, float(min_width) if min_width > 0 else (100.0 if is_mob else 70.0))
	var target_h = maxf(current_min.y, float(effective_height))
	slider.custom_minimum_size = Vector2(target_w, target_h)
	slider.focus_mode = Control.FOCUS_ALL

	var grab_normal = get_slider_grabber_icon("normal", is_mob)
	var grab_hover = get_slider_grabber_icon("hover", is_mob)
	var grab_pressed = get_slider_grabber_icon("pressed", is_mob)

	slider.add_theme_icon_override("grabber", grab_normal)
	slider.add_theme_icon_override("grabber_highlight", grab_hover)
	slider.add_theme_icon_override("grabber_disabled", grab_normal)
	slider.add_theme_constant_override("center_grabber", 1)

	var corner_rad = 5 if is_mob else 4
	var margin_v = 5 if is_mob else 4

	var track_bg = StyleBoxFlat.new()
	track_bg.bg_color = Color(0.08, 0.12, 0.18, 0.90)
	track_bg.border_color = Color(0.24, 0.44, 0.65, 0.45)
	track_bg.border_width_left = 1
	track_bg.border_width_right = 1
	track_bg.border_width_top = 1
	track_bg.border_width_bottom = 1
	track_bg.corner_radius_top_left = corner_rad
	track_bg.corner_radius_top_right = corner_rad
	track_bg.corner_radius_bottom_right = corner_rad
	track_bg.corner_radius_bottom_left = corner_rad
	track_bg.content_margin_top = margin_v
	track_bg.content_margin_bottom = margin_v

	var track_fill = StyleBoxFlat.new()
	track_fill.bg_color = Color(0.22, 0.58, 0.90, 0.95)
	track_fill.corner_radius_top_left = corner_rad
	track_fill.corner_radius_bottom_left = corner_rad
	track_fill.content_margin_top = margin_v
	track_fill.content_margin_bottom = margin_v

	var track_fill_hi = StyleBoxFlat.new()
	track_fill_hi.bg_color = Color(0.32, 0.72, 1.0, 1.0)
	track_fill_hi.corner_radius_top_left = corner_rad
	track_fill_hi.corner_radius_bottom_left = corner_rad
	track_fill_hi.content_margin_top = margin_v
	track_fill_hi.content_margin_bottom = margin_v

	slider.add_theme_stylebox_override("slider", track_bg)
	slider.add_theme_stylebox_override("grabber_area", track_fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", track_fill_hi)

static var _dialog_close_icon_normal: Texture2D = null
static var _dialog_close_icon_pressed: Texture2D = null

static func get_dialog_close_icon(pressed: bool = false) -> Texture2D:
	if pressed and _dialog_close_icon_pressed != null:
		return _dialog_close_icon_pressed
	if not pressed and _dialog_close_icon_normal != null:
		return _dialog_close_icon_normal

	var bg_hex := "#a63333" if pressed else "#293d57"
	var stroke_hex := "#e66666" if pressed else "#598cbf"
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32">' \
		+ '<circle cx="16" cy="16" r="14" fill="%s" fill-opacity="0.92" stroke="%s" stroke-width="1.8"/>' % [bg_hex, stroke_hex] \
		+ '<path d="M11 11 L21 21 M21 11 L11 21" stroke="#ffffff" stroke-width="2.4" stroke-linecap="round"/>' \
		+ '</svg>'
	var tex := _svg_to_texture(svg)
	if tex == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		tex = ImageTexture.create_from_image(img)
	if pressed:
		_dialog_close_icon_pressed = tex
	else:
		_dialog_close_icon_normal = tex
	return tex

static func apply_option_button_style(opt: OptionButton, font_size: int = 20, min_size: Vector2 = Vector2(180, 52)) -> void:
	if opt == null:
		return
	var eff_font_size := maxi(font_size, 14)
	opt.custom_minimum_size = min_size
	opt.expand_icon = true
	opt.add_theme_constant_override("icon_max_width", 24)
	apply_secondary_button_style(opt, 8)
	opt.add_theme_font_override("font", get_ui_font("semibold"))
	opt.add_theme_font_size_override("font_size", eff_font_size)

	var popup = opt.get_popup()
	if popup != null:
		style_popup_menu(popup, eff_font_size)

static func style_popup_menu(popup: PopupMenu, font_size: int = 20) -> void:
	if popup == null:
		return
	popup.add_theme_font_override("font", get_ui_font("medium"))
	popup.add_theme_font_size_override("font_size", font_size)
	popup.add_theme_constant_override("v_separation", 8)
	popup.add_theme_constant_override("item_start_padding", 14)
	popup.add_theme_constant_override("item_end_padding", 14)
	popup.add_theme_color_override("font_color", COLOR_TEXT_WHITE)
	popup.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	
	var panel_style = _create_stylebox(COLOR_GLASS_PANEL, COLOR_GLASS_BORDER, 10, 1, 10, 10, 10, 10)
	panel_style.shadow_color = Color(0, 0, 0, 0.6)
	panel_style.shadow_size = 12
	popup.add_theme_stylebox_override("panel", panel_style)
	
	var hover_style = _create_stylebox(COLOR_SECONDARY_HOVER, Color(0.40, 0.65, 0.90, 0.5), 6, 1, 12, 6, 12, 6)
	popup.add_theme_stylebox_override("hover", hover_style)

static func apply_dialog_style(dialog: AcceptDialog, min_button_size: Vector2 = Vector2(150, 52), font_size: int = 18) -> void:
	if dialog == null:
		return
		
	dialog.add_theme_font_size_override("title_font_size", 22)
	dialog.add_theme_color_override("title_color", COLOR_TEXT_WHITE)
	dialog.add_theme_constant_override("title_height", 48)
	dialog.add_theme_constant_override("close_h_offset", 34)
	dialog.add_theme_constant_override("close_v_offset", 24)
	dialog.add_theme_constant_override("buttons_separation", 24)

	var close_normal = get_dialog_close_icon(false)
	var close_pressed = get_dialog_close_icon(true)
	dialog.add_theme_icon_override("close", close_normal)
	dialog.add_theme_icon_override("close_pressed", close_pressed)

	var border_style = _create_stylebox(COLOR_GLASS_PANEL, COLOR_GLASS_BORDER, 12, 1, 16, 16, 16, 16)
	dialog.add_theme_stylebox_override("embedded_border", border_style)
	dialog.add_theme_stylebox_override("panel", border_style)

	var ok_btn = dialog.get_ok_button()
	if ok_btn != null:
		ok_btn.custom_minimum_size = min_button_size
		ok_btn.add_theme_font_size_override("font_size", font_size)
		apply_primary_button_style(ok_btn)

	if dialog is ConfirmationDialog:
		var cancel_btn = (dialog as ConfirmationDialog).get_cancel_button()
		if cancel_btn != null:
			cancel_btn.custom_minimum_size = min_button_size
			cancel_btn.add_theme_font_size_override("font_size", font_size)
			apply_secondary_button_style(cancel_btn)

	var label = dialog.get_label()
	if label != null:
		label.add_theme_font_size_override("font_size", 18)
		label.add_theme_color_override("font_color", COLOR_TEXT_WHITE)

	# Re-enforce sizing on about_to_popup to prevent engine resets
	if not dialog.about_to_popup.is_connected(_on_dialog_about_to_popup):
		dialog.about_to_popup.connect(_on_dialog_about_to_popup.bind(dialog, min_button_size, font_size))

static func _on_dialog_about_to_popup(dialog: AcceptDialog, min_button_size: Vector2, font_size: int) -> void:
	if dialog == null:
		return
	var ok_btn = dialog.get_ok_button()
	if ok_btn != null:
		ok_btn.custom_minimum_size = min_button_size
		ok_btn.add_theme_font_size_override("font_size", font_size)
		apply_primary_button_style(ok_btn)
	if dialog is ConfirmationDialog:
		var cancel_btn = (dialog as ConfirmationDialog).get_cancel_button()
		if cancel_btn != null:
			cancel_btn.custom_minimum_size = min_button_size
			cancel_btn.add_theme_font_size_override("font_size", font_size)
			apply_secondary_button_style(cancel_btn)
	var label = dialog.get_label()
	if label != null:
		label.add_theme_font_size_override("font_size", 18)

static var _checkbox_unchecked_icon: Texture2D = null
static var _checkbox_checked_icon: Texture2D = null
static var _checkbox_unchecked_disabled_icon: Texture2D = null
static var _checkbox_checked_disabled_icon: Texture2D = null

const SVG_CHECKBOX_UNCHECKED = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><rect x="2" y="2" width="20" height="20" rx="5" fill="#142132" stroke="#6098cc" stroke-width="2.2"/></svg>'
const SVG_CHECKBOX_CHECKED = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><rect x="2" y="2" width="20" height="20" rx="5" fill="#156e34" stroke="#4ade80" stroke-width="2.2"/><path d="M6 12.5 L10 16.5 L18 8.5" fill="none" stroke="#ffffff" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/></svg>'
const SVG_CHECKBOX_UNCHECKED_DISABLED = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><rect x="2" y="2" width="20" height="20" rx="5" fill="#0f1722" stroke="#334d66" stroke-width="1.8"/></svg>'
const SVG_CHECKBOX_CHECKED_DISABLED = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><rect x="2" y="2" width="20" height="20" rx="5" fill="#1a3b25" stroke="#2e6d42" stroke-width="1.8"/><path d="M6 12.5 L10 16.5 L18 8.5" fill="none" stroke="#8fa896" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/></svg>'

static func _init_checkbox_icons() -> void:
	_checkbox_unchecked_icon = _svg_to_texture(SVG_CHECKBOX_UNCHECKED)
	_checkbox_checked_icon = _svg_to_texture(SVG_CHECKBOX_CHECKED)
	_checkbox_unchecked_disabled_icon = _svg_to_texture(SVG_CHECKBOX_UNCHECKED_DISABLED)
	_checkbox_checked_disabled_icon = _svg_to_texture(SVG_CHECKBOX_CHECKED_DISABLED)

static func _svg_to_texture(svg_code: String) -> Texture2D:
	var img = Image.new()
	if img.load_svg_from_string(svg_code, 1.0) == OK:
		return ImageTexture.create_from_image(img)
	return null

static func apply_checkbox_style(cb: CheckBox) -> void:
	if cb == null:
		return
	if _checkbox_unchecked_icon == null:
		_init_checkbox_icons()
	if _checkbox_unchecked_icon != null:
		cb.add_theme_icon_override("unchecked", _checkbox_unchecked_icon)
	if _checkbox_checked_icon != null:
		cb.add_theme_icon_override("checked", _checkbox_checked_icon)
	if _checkbox_unchecked_disabled_icon != null:
		cb.add_theme_icon_override("unchecked_disabled", _checkbox_unchecked_disabled_icon)
	if _checkbox_checked_disabled_icon != null:
		cb.add_theme_icon_override("checked_disabled", _checkbox_checked_disabled_icon)
	cb.add_theme_constant_override("h_separation", 10)
	cb.add_theme_constant_override("check_v_offset", 0)
	cb.add_theme_color_override("font_color", COLOR_TEXT_WHITE)
	cb.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	cb.add_theme_color_override("font_pressed_color", Color(0.4, 0.85, 0.55))
	cb.add_theme_color_override("font_hover_pressed_color", Color(0.5, 0.95, 0.65))

