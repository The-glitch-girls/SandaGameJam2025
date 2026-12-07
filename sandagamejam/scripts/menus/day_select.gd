# day_select.gd
# Pantalla para elegir el día de la cafetería. Se arma con el arte que ya
# existe (fondo, papel arrugado, ingredientes) a partir de days.json.
extends Control

# Se angosta si hay más días de los que caben (6 días o más)
var CARD_SIZE := Vector2(196, 330)
const CARD_GAP := 18.0
const BROWN := Color("#3b2414")
const CREAM := Color("#fff4dc")

var macondo: FontFile = load("res://assets/fonts/Macondo/Macondo-Regular.ttf")
var baskerville: FontFile = load("res://assets/fonts/Libre_Baskerville/LibreBaskerville-Regular.ttf")
var cards: Array = []

func _ready() -> void:
	size = get_viewport_rect().size
	var count := DayManager.day_count()
	var max_w: float = (size.x - 40.0 - (count - 1) * CARD_GAP) / maxi(count, 1)
	CARD_SIZE.x = min(CARD_SIZE.x, max_w)
	_build_background()
	_build_title()
	_build_cards()
	_build_back_button()

func _build_background() -> void:
	var bg := TextureRect.new()
	bg.texture = load("res://assets/backgrounds/level1.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.size = size
	bg.modulate = Color(0.45, 0.36, 0.28)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

func _build_title() -> void:
	var title := Label.new()
	title.text = DayManager.label("choose_day")
	title.add_theme_font_override("font", macondo)
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", CREAM)
	title.add_theme_color_override("font_outline_color", Color("#19211f"))
	title.add_theme_constant_override("outline_size", 10)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(0, 28)
	title.size = Vector2(size.x, 70)
	add_child(title)

func _build_cards() -> void:
	var count := DayManager.day_count()
	var total_w := count * CARD_SIZE.x + (count - 1) * CARD_GAP
	var x0 := (size.x - total_w) / 2.0
	for i in range(count):
		var card := _create_card(i)
		card.position = Vector2(x0 + i * (CARD_SIZE.x + CARD_GAP), 125)
		add_child(card)
		cards.append(card)
		# Entrada escalonada
		card.modulate.a = 0.0
		card.position.y += 30
		var tween := create_tween()
		tween.tween_interval(0.08 * i)
		tween.tween_property(card, "modulate:a", 1.0, 0.3)
		tween.parallel().tween_property(card, "position:y", card.position.y - 30, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _create_card(idx: int) -> TextureButton:
	var day := DayManager.get_day(idx)
	var unlocked := DayManager.is_unlocked(idx)

	var card := TextureButton.new()
	card.name = "Day%d" % (idx + 1)
	card.texture_normal = load("res://assets/ui/receta_texture.png")
	card.ignore_texture_size = true
	card.stretch_mode = TextureButton.STRETCH_SCALE
	card.custom_minimum_size = CARD_SIZE
	card.size = CARD_SIZE
	card.pivot_offset = CARD_SIZE / 2.0
	card.disabled = not unlocked
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Bloqueado: el papel se ve apagado pero se sigue leyendo
	card.self_modulate = Color(1, 1, 1) if unlocked else Color(0.8, 0.76, 0.72)

	var vbox := VBoxContainer.new()
	vbox.position = Vector2(14, 18)
	vbox.size = CARD_SIZE - Vector2(28, 36)
	vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	vbox.add_theme_constant_override("separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(vbox)

	vbox.add_child(_label("%s %d" % [DayManager.label("day"), idx + 1], macondo, 34, BROWN))
	vbox.add_child(_label(DayManager.get_text(day, "title"), macondo, 21, Color("#7a3a1c"), true, 52))

	# Ícono del día: un ingrediente que ya existe en el juego
	var icon := TextureRect.new()
	var icon_path := "res://assets/pastry/ingredients/%s.png" % day.get("icon", "ing_002")
	if ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(0, 92)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not unlocked:
		# Ícono en gris (shader), visible pero claramente bloqueado
		icon.material = _grayscale_material()
		icon.modulate = Color(1, 1, 1, 0.85)
	vbox.add_child(icon)

	var mins := int(day.get("time", 180)) / 60
	var secs := int(day.get("time", 180)) % 60
	var stats := "%s: %d\n%s: %d:%02d" % [DayManager.label("customers"), int(day.get("customers", 4)), DayManager.label("time"), mins, secs]
	vbox.add_child(_label(stats, baskerville, 14, BROWN))

	var status := ""
	var status_color := Color("#397002")
	if not unlocked:
		status = "— %s —" % DayManager.label("locked")
		status_color = Color("#2b2b2b")
	elif DayManager.is_completed(idx):
		status = "✓ %s\n%s %d" % [DayManager.label("completed"), DayManager.label("best"), DayManager.get_best_score(idx)]
	vbox.add_child(_label(status, baskerville, 13, status_color))

	card.pressed.connect(_on_day_pressed.bind(idx))
	card.mouse_entered.connect(_on_card_hover.bind(card, true))
	card.mouse_exited.connect(_on_card_hover.bind(card, false))
	return card

func _grayscale_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	float g = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	g = 0.35 + 0.65 * g;
	COLOR = vec4(vec3(g) * vec3(0.95, 0.88, 0.78), c.a);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	return mat

func _label(text: String, font: FontFile, font_size: int, color: Color, wrap: bool = false, min_h: float = 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(CARD_SIZE.x - 28, min_h)
	return l

func _build_back_button() -> void:
	# Volver y Tienda, uno al lado del otro
	var x := (size.x - (247 * 2 + 24)) / 2.0
	for b in [[DayManager.label("back"), _on_back_pressed], [DayManager.label("shop_button"), _on_shop_pressed]]:
		var btn := TextureButton.new()
		btn.texture_normal = load("res://assets/ui/interact-btn.png")
		btn.texture_pressed = load("res://assets/ui/interact-btn-pressed.png")
		btn.position = Vector2(x, size.y - 100)
		var l := _label(b[0], macondo, 24, CREAM)
		l.size = Vector2(247, 76)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		btn.add_child(l)
		btn.pressed.connect(b[1])
		add_child(btn)
		x += 247 + 24

func _on_shop_pressed() -> void:
	AudioManager.play_click_sfx()
	GameController.load_shop(-1)

func _on_card_hover(card: TextureButton, hovering: bool) -> void:
	if card.disabled:
		return
	var tween := create_tween()
	tween.tween_property(card, "scale", Vector2(1.06, 1.06) if hovering else Vector2.ONE, 0.12)

func _on_day_pressed(idx: int) -> void:
	AudioManager.play_click_sfx()
	for c in cards:
		c.disabled = true
	GameController.start_day(idx)

func _on_back_pressed() -> void:
	AudioManager.play_click_sfx()
	GameController.load_main_menu()
