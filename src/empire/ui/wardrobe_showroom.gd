extends RefCounted

const GOLD := Color("#e6bc76")
const TEXT := Color("#f4efe6")
const MUTED := Color("#bcb7b4")
const PANEL := Color(0.13, 0.145, 0.17, 0.58)
const TILE := Color(0.94, 0.92, 0.87, 0.065)
const RIM := Color(1.0, 0.97, 0.92, 0.17)
const ART := "res://assets/ui/wardrobe_items/"


static func surface(content: Control, pad: int) -> PanelContainer:
	var panel := Glass.surface(16.0, 0.0, PANEL, true, true)
	panel.add_child(Glass.margin(content, pad, pad, pad, pad))
	return panel


static func _states(button: Button, fill: Color, selected: bool, radius: int, margin: float) -> void:
	var rim := GOLD if selected else RIM
	button.add_theme_stylebox_override("normal", Glass.shared_box(fill, radius, margin, rim))
	button.add_theme_stylebox_override("hover", Glass.shared_box(fill.lightened(0.08), radius, margin, GOLD if selected else Color(RIM, 0.4)))
	button.add_theme_stylebox_override("pressed", Glass.shared_box(fill.darkened(0.17), radius, margin, GOLD))
	button.add_theme_stylebox_override("focus", Glass.shared_box(fill, radius, margin, GOLD))
	button.add_theme_stylebox_override("disabled", Glass.shared_box(Color(fill, fill.a * 0.62), radius, margin, RIM))


static func button(label: String, action: Callable, selected := false, primary := false) -> Button:
	var control := Button.new()
	control.text = label
	control.custom_minimum_size = Vector2(36, 40)
	control.add_theme_font_override("font", Glass.font("semibold"))
	control.add_theme_font_size_override("font_size", 17)
	var foreground := Color("#261c12") if primary else (GOLD if selected else TEXT)
	for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color"]:
		control.add_theme_color_override(state, foreground)
	_states(control, GOLD if primary else (Color(GOLD, 0.12) if selected else TILE), selected, 9, 6.0)
	Glass.feedback(control, action, false)
	return control


static func swatch(color: Color, active: bool, action: Callable) -> Button:
	var control := Button.new()
	control.custom_minimum_size = Vector2(34, 34)
	control.tooltip_text = "#" + color.to_html(false).to_upper()
	_states(control, color, active, 8, 0.0)
	Glass.feedback(control, action, false)
	return control


static func item(label: String, path: String, width: float, action: Callable, selected := false, locked := false) -> Button:
	var control := button("", action, selected)
	control.custom_minimum_size = Vector2(width, 152 if path.is_empty() else 164)
	control.tooltip_text = label + (" · Available when owned" if locked else "")
	control.disabled = locked
	var content := Glass.vbox(5)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 6.0
	content.offset_right = -6.0
	content.offset_top = 6.0
	content.offset_bottom = -7.0
	var photo := TextureRect.new()
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	photo.size_flags_vertical = Control.SIZE_EXPAND_FILL
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if not path.is_empty() and ResourceLoader.exists(path):
		photo.texture = load(path) as Texture2D
	else:
		var icon := Glass.Symbol.new("shirt", MUTED, 29)
		icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		photo.add_child(icon)
	content.add_child(photo)
	var nameplate := Glass.text(label, "caption1", GOLD if selected else TEXT, "semibold")
	nameplate.add_theme_font_size_override("font_size", 15)
	nameplate.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nameplate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nameplate.custom_minimum_size.y = 34.0
	content.add_child(nameplate)
	if locked:
		photo.modulate.a = 0.55
	return control
