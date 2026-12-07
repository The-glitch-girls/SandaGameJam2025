# shop.gd
# Tienda entre días: se gastan las propinas en mejoras de upgrades.json.
# Se arma solo con el arte existente (fondo, papel, ingredientes, botones).
extends Control

const CARD_SIZE := Vector2(236, 330)
const CARD_GAP := 22.0
const BROWN := Color("#3b2414")
const CREAM := Color("#fff4dc")
const GOLD := Color("#ffd75e")

var macondo: FontFile = load("res://assets/fonts/Macondo/Macondo-Regular.ttf")
var baskerville: FontFile = load("res://assets/fonts/Libre_Baskerville/LibreBaskerville-Regular.ttf")
var coins_label: Label = null
var cards_box: Control = null

func _ready() -> void:
	size = get_viewport_rect().size
	_build_background()
	_build_header()
	cards_box = Control.new()
	cards_box.size = size
	cards_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cards_box)
	_build_cards(true)
	_build_bottom_buttons()
	DayManager.tips_changed.connect(_on_tips_changed)

func _build_background() -> void:
	var bg := TextureRect.new()
	bg.texture = load("res://assets/backgrounds/level1.png")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.size = size
	bg.modulate = Color(0.42, 0.33, 0.26)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	# Newton contento atiende la tienda
	var newton := TextureRect.new()
	newton.texture = load("res://assets/sprites/newtown/newton_happy.png")
	newton.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	newton.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	newton.size = Vector2(130, 160)
	newton.position = Vector2(16, size.y - 165)
	newton.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(newton)

func _build_header() -> void:
	var title := _label(DayManager.label("shop"), macondo, 48, CREAM)
	title.add_theme_color_override("font_outline_color", Color("#19211f"))
	title.add_theme_constant_override("outline_size", 10)
	title.position = Vector2(0, 18)
	title.size = Vector2(size.x, 64)
	add_child(title)

	var hint := _label(DayManager.label("shop_hint"), baskerville, 15, CREAM)
	hint.position = Vector2(0, 80)
	hint.size = Vector2(size.x, 24)
	add_child(hint)

	coins_label = _label("", macondo, 30, GOLD)
	coins_label.add_theme_color_override("font_outline_color", Color("#19211f"))
	coins_label.add_theme_constant_override("outline_size", 8)
	coins_label.position = Vector2(0, 104)
	coins_label.size = Vector2(size.x, 40)
	add_child(coins_label)
	_on_tips_changed(DayManager.coins)

func _on_tips_changed(total: int) -> void:
	if coins_label:
		coins_label.text = "%s: %d" % [DayManager.label("tips"), total]

func _build_cards(animate: bool = false) -> void:
	for c in cards_box.get_children():
		# Se quita ya del árbol para que la carta nueva conserve su nombre
		cards_box.remove_child(c)
		c.queue_free()
	var list: Array = DayManager.upgrades
	var count := list.size()
	var total_w := count * CARD_SIZE.x + (count - 1) * CARD_GAP
	var x0 := (size.x - total_w) / 2.0
	for i in range(count):
		var card := _create_card(list[i])
		card.position = Vector2(x0 + i * (CARD_SIZE.x + CARD_GAP), 150)
		cards_box.add_child(card)
		if animate:
			card.modulate.a = 0.0
			var tween := create_tween()
			tween.tween_interval(0.07 * i)
			tween.tween_property(card, "modulate:a", 1.0, 0.25)

func _text(u: Dictionary, key: String) -> String:
	var texts: Dictionary = u.get(key, {})
	return String(texts.get(GlobalManager.game_language, texts.get("es", "")))

func _create_card(u: Dictionary) -> Control:
	var id: String = u.get("id", "")
	var lvl := DayManager.upgrade_level(id)
	var max_lvl := int(u.get("max_level", 1))
	var cost := DayManager.upgrade_cost(id)
	var can_buy := cost >= 0 and DayManager.coins >= cost

	var card := TextureRect.new()
	card.texture = load("res://assets/ui/receta_texture.png")
	card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card.stretch_mode = TextureRect.STRETCH_SCALE
	card.size = CARD_SIZE
	card.name = "Card_%s" % id

	var vbox := VBoxContainer.new()
	vbox.position = Vector2(14, 16)
	vbox.size = CARD_SIZE - Vector2(28, 30)
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(vbox)

	vbox.add_child(_label(_text(u, "name"), macondo, 25, BROWN, true))

	var icon := TextureRect.new()
	var icon_path := "res://assets/pastry/ingredients/%s.png" % u.get("icon", "ing_002")
	if ResourceLoader.exists(icon_path):
		icon.texture = load(icon_path)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(0, 80)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(icon)

	var desc := _label(_text(u, "description"), baskerville, 13, BROWN, true)
	desc.custom_minimum_size = Vector2(CARD_SIZE.x - 28, 92)
	desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vbox.add_child(desc)

	# Nivel con puntos: ●●○
	var dots := ""
	for i in range(max_lvl):
		dots += "●" if i < lvl else "○"
	vbox.add_child(_label("%s %d/%d  %s" % [DayManager.label("level"), lvl, max_lvl, dots], baskerville, 14, Color("#7a3a1c")))

	var btn := Button.new()
	btn.name = "BuyBtn"
	btn.custom_minimum_size = Vector2(CARD_SIZE.x - 40, 40)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_override("font", macondo)
	btn.add_theme_font_size_override("font_size", 19)
	if cost < 0:
		btn.text = DayManager.label("max_level")
		btn.disabled = true
	elif can_buy:
		btn.text = "%s · %d" % [DayManager.label("buy"), cost]
	else:
		btn.text = "%s (%d)" % [DayManager.label("not_enough"), cost]
		btn.disabled = true
	_style_button(btn, can_buy)
	btn.pressed.connect(_on_buy_pressed.bind(id))
	vbox.add_child(btn)
	return card

func _style_button(btn: Button, active: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.4, 0.3, 0.2) if active else Color(0.55, 0.5, 0.45, 0.7)
	normal.set_corner_radius_all(10)
	normal.set_border_width_all(2)
	normal.border_color = Color(0.6, 0.5, 0.3)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("disabled", normal)
	var hover := normal.duplicate()
	hover.bg_color = Color(0.5, 0.4, 0.25)
	hover.border_color = Color(1, 0.85, 0.4)
	btn.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.3, 0.25, 0.15)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_color_override("font_color", CREAM)
	btn.add_theme_color_override("font_disabled_color", Color(1, 0.95, 0.85, 0.85))

func _on_buy_pressed(id: String) -> void:
	if DayManager.buy_upgrade(id):
		AudioManager.play_click_sfx()
		_build_cards()
		var card = cards_box.get_node_or_null("Card_%s" % id)
		if card:
			card.pivot_offset = CARD_SIZE / 2.0
			card.scale = Vector2(1.08, 1.08)
			var tween := create_tween()
			tween.tween_property(card, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _build_bottom_buttons() -> void:
	var next := DayManager.shop_next_day
	var buttons: Array = []
	if next >= 0 and next < DayManager.day_count():
		buttons.append(["%s %d" % [DayManager.label("open_day"), next + 1], _on_open_day_pressed])
	buttons.append([DayManager.label("choose_other"), _on_choose_day_pressed])
	var total_w := buttons.size() * 247 + (buttons.size() - 1) * 24
	var x := (size.x - total_w) / 2.0
	for b in buttons:
		var btn := TextureButton.new()
		btn.texture_normal = load("res://assets/ui/interact-btn.png")
		btn.texture_pressed = load("res://assets/ui/interact-btn-pressed.png")
		btn.position = Vector2(x, size.y - 92)
		var l := _label(b[0], macondo, 22, CREAM)
		l.size = Vector2(247, 76)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		btn.add_child(l)
		btn.pressed.connect(b[1])
		add_child(btn)
		x += 247 + 24

func _on_open_day_pressed() -> void:
	AudioManager.play_click_sfx()
	var next := DayManager.shop_next_day
	DayManager.shop_next_day = -1
	GameController.start_day(next)

func _on_choose_day_pressed() -> void:
	AudioManager.play_click_sfx()
	DayManager.shop_next_day = -1
	GameController.load_day_select()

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
		l.custom_minimum_size = Vector2(CARD_SIZE.x - 28, 0)
	return l
