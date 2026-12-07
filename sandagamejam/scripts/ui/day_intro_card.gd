# day_intro_card.gd
# Tarjeta "Día N" que se muestra antes de abrir la cafetería.
# Explica qué cambia ese día y las manías de los clientes (si aplica).
extends CanvasLayer

signal day_started

const BROWN := Color("#3b2414")
const RED := Color("#7a3a1c")
const CREAM := Color("#fff4dc")

var macondo: FontFile = load("res://assets/fonts/Macondo/Macondo-Regular.ttf")
var baskerville: FontFile = load("res://assets/fonts/Libre_Baskerville/LibreBaskerville-Regular.ttf")
var root: Control
var started := false

func _ready() -> void:
	layer = 60
	add_to_group("day_intro_card")
	_build()

func _build() -> void:
	var vp := get_viewport().get_visible_rect().size
	var day := DayManager.get_day()

	root = Control.new()
	root.size = vp
	add_child(root)

	var dim := ColorRect.new()
	dim.color = Color(0.1, 0.08, 0.05, 0.78)
	dim.size = vp
	root.add_child(dim)

	var paper := TextureRect.new()
	paper.texture = load("res://assets/ui/text_message.png")
	paper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	paper.stretch_mode = TextureRect.STRETCH_SCALE
	# El papel rasgado ocupa ~84% x 66% de la textura: se agranda para
	# que el contenido quede dentro de la parte visible
	var paper_size := Vector2(900, 800)
	paper.size = paper_size
	paper.position = Vector2((vp.x - paper_size.x) / 2.0, vp.y / 2.0 - paper_size.y * 0.468)
	paper.pivot_offset = paper_size / 2.0
	root.add_child(paper)

	var vbox := VBoxContainer.new()
	vbox.position = Vector2(120, 146)
	vbox.size = Vector2(paper_size.x - 240, 420)
	vbox.add_theme_constant_override("separation", 10)
	paper.add_child(vbox)

	vbox.add_child(_label("%s %d" % [DayManager.label("day"), DayManager.current_day_idx + 1], macondo, 40, BROWN))
	vbox.add_child(_label(DayManager.get_text(day, "title"), macondo, 32, RED))
	vbox.add_child(_label(DayManager.get_text(day, "description"), baskerville, 16, BROWN, true))

	var secs := int(day.get("time", 180))
	var stats := "%s: %d   ·   %s: %d:%02d   ·   %s: %d/%d" % [
		DayManager.label("customers"), int(day.get("customers", 4)),
		DayManager.label("time"), secs / 60, secs % 60,
		DayManager.label("lives"), int(day.get("lives", 4)), int(day.get("max_lives", 4))]
	vbox.add_child(_label(stats, macondo, 20, Color("#397002")))

	# Manías de los clientes: carita del personaje + regla
	if DayManager.rules_active():
		vbox.add_child(_label(DayManager.label("rules"), macondo, 20, RED))
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 14)
		grid.add_theme_constant_override("v_separation", 4)
		for char_id in DayManager.character_rules.keys():
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			var face := TextureRect.new()
			var face_path := "res://assets/sprites/customers/%s_happy.png" % char_id
			if ResourceLoader.exists(face_path):
				face.texture = load(face_path)
			face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			face.custom_minimum_size = Vector2(52, 62)
			row.add_child(face)
			var texts: Dictionary = DayManager.character_rules[char_id].get("text", {})
			var rule := _label(String(texts.get(GlobalManager.game_language, texts.get("es", ""))), baskerville, 13, BROWN, true)
			rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			rule.custom_minimum_size = Vector2(250, 0)
			row.add_child(rule)
			grid.add_child(row)
		var center := CenterContainer.new()
		center.add_child(grid)
		vbox.add_child(center)

	var btn := TextureButton.new()
	btn.texture_normal = load("res://assets/ui/interact-btn.png")
	btn.texture_pressed = load("res://assets/ui/interact-btn-pressed.png")
	btn.position = Vector2((paper_size.x - 247) / 2.0, paper_size.y * 0.8 - 100)
	var l := _label(DayManager.label("open_cafe"), macondo, 22, CREAM)
	l.size = Vector2(247, 76)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	btn.add_child(l)
	btn.pressed.connect(_on_start_pressed)
	paper.add_child(btn)

	# Animación de entrada
	paper.scale = Vector2(0.85, 0.85)
	paper.modulate.a = 0.0
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(paper, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(paper, "modulate:a", 1.0, 0.25)

func _label(text: String, font: FontFile, font_size: int, color: Color, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _on_start_pressed() -> void:
	if started:
		return
	started = true
	AudioManager.play_click_sfx()
	var tween := create_tween()
	tween.tween_property(root, "modulate:a", 0.0, 0.25)
	tween.tween_callback(func():
		emit_signal("day_started")
		queue_free()
	)
