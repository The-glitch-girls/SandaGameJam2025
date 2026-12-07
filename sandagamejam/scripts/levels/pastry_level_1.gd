# Pastry Level 1
extends Node2D

signal level_cleared
signal ingredients_timeout

@onready var characters = $Personajes
@onready var customer_scene := preload("res://scenes/characters/Customer.tscn")
@export var pause_texture: Texture

var characters_mood_file_path = "res://i18n/characters_moods.json"
var interact_btns_file_path = "res://i18n/interaction_texts.json"
var current_customer: Node2D = null

var center_frac_x := 0.5 # 0.25 cuando se abra el minijuego
var original_viewport_size: Vector2

# Variables para ingredientes en la mesa
var active_ingredients: Array = []
var active_tweens: Array = []
var ingredients_container: Node2D = null
var minigame_active: bool = false

# UI del minijuego
var ingredients_counter_label: Label = null
var progress_bar: ProgressBar = null
var total_ingredients_needed: int = 0
var current_customer_index: int = 0
var progress_start_time: float = 0.0
var progress_total_duration: float = 0.0

# Indicador de progreso de clientes
var customer_progress_container: HBoxContainer = null
var customer_dots: Array = []

# Ambiente
var ambient_container: Node2D = null
var ambient_lights: Array = []
var steam_timer: Timer = null

# Receta visible durante minijuego
var recipe_display: Control = null
var recipe_ingredient_labels: Array = []
var current_recipe_ingredients: Array = []
var day_label: Label = null
var tips_label: Label = null

# Pedido doble (para llevar): cuántas porciones faltan preparar
var portions_total: int = 1
var portions_remaining: int = 1
# Jefa: lo recolectado en su primera receta (la que se valida al final)
var boss_first_collected: Array = []

# Escena del nivel base
func _ready():
	add_to_group("levels")
	original_viewport_size = get_viewport().size
	get_viewport().connect("size_changed", Callable(self, "_on_viewport_resized"))

	# Música diferida
	call_deferred("_start_level_music")

	# Cargar combinaciones y preparar cola
	GameController.show_newton_layer()
	# La cola de clientes depende del día (DayManager / days.json)
	var universe_combinations := get_random_combinations(characters_mood_file_path, 99)
	var day_customers := DayManager.build_customer_queue(universe_combinations)
	if GameController.IS_TESTING:
		day_customers = day_customers.slice(0, 1)
	GlobalManager.initialize_customers(day_customers)
	AudioManager.play_crowd_talking_sfx()

	# Crear indicador de progreso de clientes
	create_customer_progress_indicator()

	# Efectos ambientales deshabilitados temporalmente
	# create_ambient_effects()

	GlobalManager.initialize_recipes("level1")
	# Tarjeta "Día N": el reloj no corre hasta abrir la cafetería
	_show_day_intro_card()
	
	_ajustar_fondo()
	_aplicar_tinte_del_dia()
	_mostrar_etiqueta_del_dia()

func _show_day_intro_card() -> void:
	GlobalManager.pause_game()
	var card = preload("res://scripts/ui/day_intro_card.gd").new()
	card.day_started.connect(_on_day_started)
	add_child(card)

func _on_day_started() -> void:
	GlobalManager.resume_game()
	spawn_next_customer()

# Cada día recolorea la cafetería (sin arte nuevo, solo modulate)
func _aplicar_tinte_del_dia():
	var tint: String = DayManager.get_value("tint", "#ffffff")
	$Fondo.modulate = Color(tint)

# "Día N · Título" en la esquina, debajo del botón de ajustes
func _mostrar_etiqueta_del_dia() -> void:
	day_label = Label.new()
	day_label.text = DayManager.get_full_title()
	day_label.add_theme_font_override("font", load("res://assets/fonts/Macondo/Macondo-Regular.ttf"))
	day_label.add_theme_font_size_override("font_size", 24)
	day_label.add_theme_color_override("font_color", Color(1, 0.95, 0.8))
	day_label.add_theme_color_override("font_outline_color", Color("#19211f"))
	day_label.add_theme_constant_override("outline_size", 6)
	day_label.position = Vector2(18, 74)
	var ui_layer_dl = $UILayer
	if ui_layer_dl:
		ui_layer_dl.add_child(day_label)
	else:
		add_child(day_label)
	# Ocultarla cuando termina el día (pantalla final)
	# Propinas acumuladas, debajo del día
	tips_label = day_label.duplicate()
	tips_label.add_theme_font_size_override("font_size", 22)
	tips_label.add_theme_color_override("font_color", Color("#ffd75e"))
	tips_label.position = Vector2(18, 106)
	day_label.get_parent().add_child(tips_label)
	_on_tips_changed(DayManager.coins)
	DayManager.tips_changed.connect(_on_tips_changed)
	for sig in ["win", "time_up", "game_over"]:
		GlobalManager.connect(sig, _hide_day_label)

func _on_tips_changed(total: int) -> void:
	if tips_label and is_instance_valid(tips_label):
		tips_label.text = "%s: %d" % [DayManager.label("tips"), total]

func _hide_day_label() -> void:
	if day_label and is_instance_valid(day_label):
		day_label.visible = false
	if tips_label and is_instance_valid(tips_label):
		tips_label.visible = false

func _ajustar_fondo():
	var vp = get_viewport_rect().size
	var tex_size = $Fondo.texture.get_size()
	
	# Calcular escala tipo "cover" (cubre todo sin deformar)
	var scale_x = vp.x / tex_size.x
	var scale_y = vp.y / tex_size.y
	var escala = max(scale_x, scale_y)
	
	# Aplicar escala
	$Fondo.scale = Vector2(escala, escala)
	
	# Centrar en pantalla
	var scaled_size = tex_size * escala
	$Fondo.position = Vector2(
		(vp.x - scaled_size.x) / 2,
		(vp.y - scaled_size.y) / 2
	)
func _exit_tree() -> void:
	# Limpiar elementos UI (se liberan automáticamente con el nivel)
	customer_progress_container = null
	ingredients_counter_label = null
	progress_bar = null
	recipe_display = null

func spawn_next_customer():
	GlobalManager.recipe_started = false
	var next := GlobalManager.get_next_customer()
	if next.is_empty():
		emit_signal("level_cleared")
		return

	# Incrementar índice de cliente (para velocidad progresiva)
	current_customer_index += 1

	# Acelerar música gradualmente con cada cliente (estilo Club Penguin)
	if current_customer_index > 1:
		AudioManager.speed_up_music_gradually(0.03)

	current_customer = customer_scene.instantiate()
	current_customer.visible = false # Evita que se vea el new customer en la esquina
	current_customer.setup(next, GlobalManager.game_language)
	current_customer.patience_limit = DayManager.get_patience(next.get("character_id", ""))
	portions_total = int(next.get("portions", 1))
	portions_remaining = portions_total
	boss_first_collected = []
	characters.add_child(current_customer)
	if next.get("boss", false):
		_dress_boss(next)
	
	# Conectar señales
	current_customer.arrived_at_center.connect(_on_customer_seated)
	current_customer.connect("listen_customer_pressed", Callable(self, "_on_listen_customer_pressed"))
	current_customer.connect("patience_expired", Callable(self, "_on_customer_patience_expired"))

	# Estado del cliente
	current_customer.set_state(GlobalManager.State.ENTERING)
	
	# Esperar el frame cuando se hace resize 
	await get_tree().process_frame
	
	# Calcular posiciones usando helpers del customer
	var start_pos = current_customer.get_initial_position()
	current_customer.visible = true
	var target_pos = current_customer.get_target_position()
	current_customer.position = start_pos
	current_customer.move_to(target_pos)

func get_random_combinations(json_path: String, count: int = 4) -> Array:
	var customer_data = FileHelper.read_data_from_file(json_path)

	if typeof(customer_data) != TYPE_DICTIONARY: #27
		push_error("El JSON no es un Dictionary válido")
		return []
	
	if not customer_data.has("combinations"):
		push_error("El JSON no tiene la sección 'combinations'")
		return []
		
	# Clonar customer_data, para no modificar el original, y mezclar
	var combos = customer_data["combinations"].duplicate()
	combos.shuffle()

	# Tomar las primeras `count` combinaciones
	var selected : Array = combos.slice(0, min(count, combos.size()))
	return selected

# La reaccion (animacion + sfx) debe durar maximo 2.5
func show_customer_reaction(success: bool):
	#print("DEBUG > show_customer_reaction, success: ", success, current_customer)
	if current_customer:
		if success:
			current_customer.react_happy()
			# Mini celebracion estilo Club Penguin
			create_celebration_effect(current_customer.global_position)
		else:
			current_customer.react_angry()
			# Mostrar animación de pérdida de vida durante la salida del cliente
			show_life_lost_animation(current_customer.global_position)

	# Indicador de progreso deshabilitado temporalmente
	# update_customer_dot(current_customer_index - 1, success)

	# Esperar menos tiempo para crear overlap
	await get_tree().create_timer(0.8).timeout

	# Animación de salida: caminar hacia la derecha
	if current_customer and is_instance_valid(current_customer):
		var exiting_customer = current_customer
		var viewport_size = get_viewport().get_visible_rect().size

		# Posición de salida (fuera de pantalla a la derecha)
		var exit_pos = Vector2(viewport_size.x + 200, exiting_customer.position.y)

		# Voltear el sprite para que mire hacia la derecha
		if exiting_customer.has_node("Sprite2D"):
			var sprite = exiting_customer.get_node("Sprite2D")
			sprite.flip_h = true

		var tween := create_tween()
		tween.set_parallel(true)
		# Caminar hacia la derecha
		tween.tween_property(exiting_customer, "position", exit_pos, 1.5).set_trans(Tween.TRANS_LINEAR)
		# Reducir escala ligeramente (se aleja)
		tween.tween_property(exiting_customer, "scale", exiting_customer.scale * 0.8, 1.5)
		tween.set_parallel(false)
		tween.tween_callback(func():
			if exiting_customer and is_instance_valid(exiting_customer):
				exiting_customer.queue_free()
		)

		# Overlap: empezar a traer el siguiente cliente mientras el actual sale
		# Esperar un poco antes de traer al siguiente para que haya mejor overlap
		await get_tree().create_timer(0.3).timeout
		current_customer = null
		AudioManager.stop_customer_sfx()
		spawn_next_customer()

# Funciones lanzadas por los signals
func _on_customer_seated(cust: Node2D):
	var btn_listen : TextureButton = cust.get_node("BtnListen")
	btn_listen.show()
	#print("DEBUG > _on_customer_seated El cliente llegó y se sentó: ", cust.character_id, "\n", cust.mood_id, "\n", cust.texts, "\n", cust.language)
	
func _on_listen_customer_pressed():
	UILayerManager.show_message(current_customer.texts[current_customer.language])

# El cliente se cansó de esperar (días con paciencia limitada)
func _on_customer_patience_expired() -> void:
	if not current_customer or not is_instance_valid(current_customer):
		return
	current_customer.hide_listen_button()
	UILayerManager.hide_message()
	AudioManager.stop_customer_sfx()
	GlobalManager.lose_life()
	show_customer_reaction(false)

func _on_ingredients_minigame_started():
	if current_customer:
		current_customer.hide_listen_button()

func _on_viewport_resized():
	if current_customer:
		var new_target = current_customer.get_target_position()

		# Mantener coherencia en X e Y
		current_customer.position.x = new_target.x
		current_customer.position.y = new_target.y

func _start_level_music():
	AudioManager.stop_end_music()
	AudioManager.play_game_music()
	AudioManager.play_crowd_talking_sfx()

# ============ INDICADOR DE PROGRESO DE CLIENTES ============

func create_customer_progress_indicator() -> void:
	# Deshabilitado temporalmente para debug
	return
	#if customer_progress_container and is_instance_valid(customer_progress_container):
	#	customer_progress_container.queue_free()
	#
	#customer_progress_container = HBoxContainer.new()
	#customer_progress_container.add_theme_constant_override("separation", 6)
	#customer_progress_container.position = Vector2(1060, 610)
	#
	#if UILayerManager.ui_layer_instance:
	#	UILayerManager.ui_layer_instance.add_child(customer_progress_container)
	#else:
	#	get_tree().root.add_child(customer_progress_container)
	#
	#customer_dots.clear()
	#
	## Crear círculos para cada cliente (pequeños y sutiles)
	#for i in range(customer_count):
	#	var panel = Panel.new()
	#	panel.custom_minimum_size = Vector2(12, 12)
	#
	#	var style = StyleBoxFlat.new()
	#	style.bg_color = Color(0.4, 0.4, 0.4, 0.5)  # Gris semi-transparente
	#	style.corner_radius_top_left = 6
	#	style.corner_radius_top_right = 6
	#	style.corner_radius_bottom_left = 6
	#	style.corner_radius_bottom_right = 6
	#	panel.add_theme_stylebox_override("panel", style)
	#
	#	customer_progress_container.add_child(panel)
	#	customer_dots.append(panel)

func update_customer_dot(index: int, success: bool) -> void:
	if index < 0 or index >= customer_dots.size():
		return

	var panel = customer_dots[index] as Panel
	if not panel:
		return

	var style = panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	if success:
		style.bg_color = Color(0.2, 0.8, 0.3)  # Verde (éxito)
	else:
		style.bg_color = Color(0.9, 0.2, 0.2)  # Rojo (fallo)

	panel.add_theme_stylebox_override("panel", style)

	# Animación de pulso
	var tween = create_tween()
	tween.tween_property(panel, "scale", Vector2(1.3, 1.3), 0.1)
	tween.tween_property(panel, "scale", Vector2(1.0, 1.0), 0.1)

# Debug :]
func print_combos(combos):
	for comb in combos:
		print("Personaje: ", comb["character_id"], "\nEstado: ", comb["mood_id"], "\nTexto: ", comb["texts"][GlobalManager.game_language])
		print("......")

# ============ AMBIENTE CON VIDA ============

func create_ambient_effects() -> void:
	# Crear contenedor para efectos ambientales
	if ambient_container and is_instance_valid(ambient_container):
		ambient_container.queue_free()

	ambient_container = Node2D.new()
	ambient_container.name = "AmbientEffects"
	ambient_container.z_index = -1  # Detras de todo
	add_child(ambient_container)

	# Crear luces decorativas parpadeantes
	create_ambient_lights()

	# Iniciar timer para vapor
	start_steam_effects()

func create_ambient_lights() -> void:
	var viewport_size = get_viewport().get_visible_rect().size
	var light_positions = [
		Vector2(100, 80),
		Vector2(300, 60),
		Vector2(500, 90),
		Vector2(700, 70),
		Vector2(900, 85),
	]

	for pos in light_positions:
		var light = ColorRect.new()
		light.size = Vector2(8, 8)
		light.position = pos
		light.color = Color(1, 0.9, 0.5, 0.6)  # Luz calida
		ambient_container.add_child(light)
		ambient_lights.append(light)

		# Animacion de parpadeo
		animate_light_twinkle(light)

func animate_light_twinkle(light: ColorRect) -> void:
	var tween = create_tween().set_loops()
	var delay = randf_range(0.0, 2.0)
	var duration = randf_range(1.5, 3.0)
	var min_alpha = randf_range(0.2, 0.4)
	var max_alpha = randf_range(0.7, 1.0)

	tween.tween_interval(delay)
	tween.tween_property(light, "color:a", min_alpha, duration * 0.5).set_trans(Tween.TRANS_SINE)
	tween.tween_property(light, "color:a", max_alpha, duration * 0.5).set_trans(Tween.TRANS_SINE)

func start_steam_effects() -> void:
	if steam_timer and is_instance_valid(steam_timer):
		steam_timer.queue_free()

	steam_timer = Timer.new()
	steam_timer.wait_time = 0.8
	steam_timer.autostart = true
	add_child(steam_timer)

	steam_timer.timeout.connect(create_steam_particle)

func create_steam_particle() -> void:
	if not ambient_container or not is_instance_valid(ambient_container):
		return

	# Posiciones de donde sale vapor (cerca de donde estaria la cocina)
	var steam_sources = [
		Vector2(950, 500),  # Cerca de Newton
		Vector2(920, 510),
	]

	if steam_sources.size() == 0:
		return
	var source = steam_sources[randi() % steam_sources.size()]
	source.x += randf_range(-20, 20)

	var steam = ColorRect.new()
	steam.size = Vector2(randf_range(6, 12), randf_range(6, 12))
	steam.position = source
	steam.color = Color(1, 1, 1, randf_range(0.15, 0.3))
	steam.z_index = 2
	ambient_container.add_child(steam)

	# Animacion: sube y se desvanece
	var target_y = source.y - randf_range(60, 120)
	var target_x = source.x + randf_range(-30, 30)
	var duration = randf_range(2.0, 3.5)

	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(steam, "position", Vector2(target_x, target_y), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(steam, "color:a", 0.0, duration)
	tween.tween_property(steam, "size", steam.size * 2, duration)
	tween.set_parallel(false)
	tween.tween_callback(steam.queue_free)

func stop_ambient_effects() -> void:
	if steam_timer and is_instance_valid(steam_timer):
		steam_timer.stop()
		steam_timer.queue_free()
		steam_timer = null

	if ambient_container and is_instance_valid(ambient_container):
		ambient_container.queue_free()
		ambient_container = null

	ambient_lights.clear()

# ============ INGREDIENTES EN LA MESA ============

func start_ingredients_on_table(recipe_data: Dictionary, ingr_loop: Array) -> void:

	# Guardar total de ingredientes necesarios para la receta
	total_ingredients_needed = recipe_data["ingredients"].size()

	# Guardar ingredientes correctos de la receta para validación
	current_recipe_ingredients = recipe_data.get("ingredients", [])

	# Crear contenedor si no existe
	if not ingredients_container:
		ingredients_container = Node2D.new()
		ingredients_container.name = "IngredientsContainer"
		ingredients_container.z_index = 5
		ingredients_container.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(ingredients_container)

	# Limpiar ingredientes anteriores
	clear_ingredients()

	# UI del minijuego (contador de ingredientes y barra de progreso)
	create_minigame_ui()

	# Configuracion del movimiento horizontal (de izquierda a derecha)
	var viewport_size = get_viewport().get_visible_rect().size
	var start_x: float = -100.0  # Empieza desde la izquierda (fuera de pantalla)
	var end_x: float = viewport_size.x + 100.0  # Sale por la derecha
	var table_y: float = 540.0  # Sobre la mesa

	# Velocidad según el día y el cliente (primer cliente más lento, últimos más rápidos)
	var base_duration: float = float(DayManager.get_value("base_duration", 6.0))
	var speed_increase: float = float(DayManager.get_value("speed_increase", 0.8))
	var min_duration: float = float(DayManager.get_value("min_duration", 3.0))
	var duration: float = max(min_duration, base_duration - (current_customer_index * speed_increase))
	var spawn_interval: float = float(DayManager.get_value("spawn_interval", 0.6))
	# Regla de Ada (días con manías): los ingredientes pasan más despacio
	var char_id: String = GlobalManager.current_customer.get("character_id", "")
	duration *= float(DayManager.get_rule(char_id, "speed_mult", 1.0))
	# Mejora «Engranaje lento»: los ingredientes van más despacio
	duration *= 1.0 + DayManager.upgrade_effect("speed_mult")

	var ingredients_created = 0
	for i in range(ingr_loop.size()):
		var ing_id = ingr_loop[i]

		var ingredient = create_clickable_ingredient(ing_id)
		if not ingredient:
			print("❌ No se pudo crear ingrediente: ", ing_id)
			continue

		ingredients_container.add_child(ingredient)
		active_ingredients.append(ingredient)
		ingredients_created += 1

		# Posición inicial y movimiento según la gravedad del día
		# (en los días "mix" cada ingrediente tiene su propia gravedad)
		var movement := DayManager.pick_movement()
		var start_pos := _ingredient_start_pos(i, start_x, end_x, table_y, viewport_size, movement)
		ingredient.position = start_pos
		_tint_ingredient_for_day(ingredient, movement)

		var tween := _animate_ingredient(ingredient, i, start_pos, start_x, end_x, table_y, viewport_size, duration, spawn_interval, movement)
		active_tweens.append(tween)

		# En el ultimo ingrediente, emitir timeout
		if i == ingr_loop.size() - 1:
			tween.finished.connect(_on_last_ingredient_finished)


	# Calcular duración total del minijuego para la barra de progreso
	var total_duration = duration + (spawn_interval * (ingr_loop.size() - 1))
	start_progress_bar_timer(total_duration)

	# Activar minijuego
	minigame_active = true

	# Mostrar panel de receta
	create_recipe_display(recipe_data)

func create_minigame_ui() -> void:
	var viewport_size = get_viewport().get_visible_rect().size

	# Crear contador de ingredientes (esquina superior derecha, debajo del botón pausa)
	if ingredients_counter_label and is_instance_valid(ingredients_counter_label):
		ingredients_counter_label.queue_free()

	ingredients_counter_label = Label.new()
	ingredients_counter_label.text = "0/%d" % total_ingredients_needed
	ingredients_counter_label.add_theme_font_size_override("font_size", 24)
	ingredients_counter_label.add_theme_color_override("font_color", Color(1, 1, 1))
	ingredients_counter_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	ingredients_counter_label.add_theme_constant_override("shadow_offset_x", 2)
	ingredients_counter_label.add_theme_constant_override("shadow_offset_y", 2)
	ingredients_counter_label.position = Vector2(viewport_size.x - 80, 90)

	# Añadir al UILayer del nivel
	var ui_layer = $UILayer
	if ui_layer:
		ui_layer.add_child(ingredients_counter_label)
	else:
		add_child(ingredients_counter_label)

	# Crear barra de progreso (debajo del contador, en la esquina superior derecha)
	if progress_bar and is_instance_valid(progress_bar):
		progress_bar.queue_free()

	progress_bar = ProgressBar.new()
	progress_bar.custom_minimum_size = Vector2(150, 12)
	progress_bar.max_value = 100
	progress_bar.value = 100
	progress_bar.show_percentage = false
	progress_bar.position = Vector2(viewport_size.x - 170, 120)

	# Estilo de la barra
	var style_bg = StyleBoxFlat.new()
	style_bg.bg_color = Color(0.2, 0.2, 0.2, 0.8)
	style_bg.corner_radius_top_left = 5
	style_bg.corner_radius_top_right = 5
	style_bg.corner_radius_bottom_left = 5
	style_bg.corner_radius_bottom_right = 5
	progress_bar.add_theme_stylebox_override("background", style_bg)

	var style_fill = StyleBoxFlat.new()
	style_fill.bg_color = Color(0.2, 0.8, 0.3)  # Verde
	style_fill.corner_radius_top_left = 5
	style_fill.corner_radius_top_right = 5
	style_fill.corner_radius_bottom_left = 5
	style_fill.corner_radius_bottom_right = 5
	progress_bar.add_theme_stylebox_override("fill", style_fill)

	# Añadir al UILayer del nivel
	var ui_layer_pb = $UILayer
	if ui_layer_pb:
		ui_layer_pb.add_child(progress_bar)
	else:
		add_child(progress_bar)

func update_ingredients_counter() -> void:
	if ingredients_counter_label and is_instance_valid(ingredients_counter_label):
		var collected = GlobalManager.collected_ingredients.size()
		ingredients_counter_label.text = "%d/%d" % [collected, total_ingredients_needed]

		# Cambiar color si tiene todos los necesarios
		if collected >= total_ingredients_needed:
			ingredients_counter_label.add_theme_color_override("font_color", Color(0.2, 1, 0.2))

func update_progress_bar(progress: float) -> void:
	if progress_bar and is_instance_valid(progress_bar):
		progress_bar.value = progress * 100

		# Cambiar color según progreso
		var style_fill = progress_bar.get_theme_stylebox("fill") as StyleBoxFlat
		if style_fill:
			if progress < 0.3:
				style_fill.bg_color = Color(0.9, 0.2, 0.2)  # Rojo
			elif progress < 0.6:
				style_fill.bg_color = Color(0.9, 0.7, 0.2)  # Amarillo
			else:
				style_fill.bg_color = Color(0.2, 0.8, 0.3)  # Verde

func start_progress_bar_timer(total_duration: float) -> void:
	progress_start_time = Time.get_ticks_msec() / 1000.0
	progress_total_duration = total_duration

func _process(_delta: float) -> void:
	# Actualizar barra de progreso si el minijuego está activo
	if minigame_active and progress_total_duration > 0:
		var elapsed = (Time.get_ticks_msec() / 1000.0) - progress_start_time
		var progress = 1.0 - (elapsed / progress_total_duration)
		progress = clamp(progress, 0.0, 1.0)
		update_progress_bar(progress)

		# Si el tiempo se acabó y no se ha completado la receta, emitir timeout
		if progress <= 0.0 and GlobalManager.collected_ingredients.size() < total_ingredients_needed:
			minigame_active = false
			clear_ingredients()
			clear_minigame_ui()
			emit_signal("ingredients_timeout")

func clear_minigame_ui() -> void:
	progress_total_duration = 0.0  # Detener actualización de barra
	if ingredients_counter_label and is_instance_valid(ingredients_counter_label):
		ingredients_counter_label.queue_free()
		ingredients_counter_label = null
	if progress_bar and is_instance_valid(progress_bar):
		progress_bar.queue_free()
		progress_bar = null
	clear_recipe_display()

# ============ RECETA VISIBLE CON CHECKMARKS ============

func create_recipe_display(recipe_data: Dictionary) -> void:

	clear_recipe_display()

	# current_recipe_ingredients ya está asignado en start_ingredients_on_table
	recipe_ingredient_labels.clear()

	if current_recipe_ingredients.size() == 0:
		print("⚠️ NO HAY INGREDIENTES EN LA RECETA - Panel no se creará")
		return

	var viewport_size = get_viewport().get_visible_rect().size

	recipe_display = PanelContainer.new()
	# Posicionar en la esquina superior derecha, debajo del contador
	recipe_display.position = Vector2(viewport_size.x - 200, 145)
	recipe_display.z_index = 50

	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.12, 0.08, 0.92)
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_left = 12
	style.corner_radius_bottom_right = 12
	style.border_width_top = 3
	style.border_width_bottom = 3
	style.border_width_left = 3
	style.border_width_right = 3
	style.border_color = Color(0.8, 0.65, 0.3)
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	style.content_margin_left = 16
	style.content_margin_right = 16
	recipe_display.add_theme_stylebox_override("panel", style)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	recipe_display.add_child(vbox)

	# Titulo
	var title = Label.new()
	title.text = DayManager.label("recipe") + ":"
	if portions_total > 1:
		title.text = "%s: %d/%d" % [DayManager.label("recipe"), portions_total - portions_remaining + 1, portions_total]
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	vbox.add_child(title)

	# Ingredientes de la receta
	for ing_id in current_recipe_ingredients:
		var hbox = HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)

		# Imagen del ingrediente
		var img_container = Control.new()
		img_container.custom_minimum_size = Vector2(40, 40)

		var path = "res://assets/pastry/ingredients/%s.png" % ing_id
		if ResourceLoader.exists(path):
			var tex = load(path)
			var texture_rect = TextureRect.new()
			texture_rect.texture = tex
			texture_rect.custom_minimum_size = Vector2(40, 40)
			texture_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
			texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			img_container.add_child(texture_rect)

		hbox.add_child(img_container)

		# Icono de estado (checkmark o cuadrado vacio)
		var status = Label.new()
		status.text = "[ ]"
		status.add_theme_font_size_override("font_size", 16)
		status.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		status.custom_minimum_size = Vector2(30, 0)
		hbox.add_child(status)

		vbox.add_child(hbox)

		# Guardar referencia al label de estado y la imagen
		recipe_ingredient_labels.append({
			"id": ing_id,
			"status_label": status,
			"img_container": img_container,
			"hbox": hbox,
			"collected": false
		})

	# Añadir al UILayer del nivel
	var ui_layer_rd = $UILayer
	if ui_layer_rd:
		ui_layer_rd.add_child(recipe_display)
	else:
		print("⚠️ UILayer no encontrado, agregando al nivel directamente")
		add_child(recipe_display)


	# Animacion de entrada
	recipe_display.modulate.a = 0
	recipe_display.scale = Vector2(0.9, 0.9)
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(recipe_display, "modulate:a", 1.0, 0.3)
	tween.tween_property(recipe_display, "scale", Vector2(1.0, 1.0), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func update_recipe_checkmark(ing_id: String) -> void:
	# Buscar si el ingrediente esta en la receta
	for item in recipe_ingredient_labels:
		if item["id"] == ing_id and not item["collected"]:
			item["collected"] = true
			var status_label = item["status_label"] as Label
			var img_container = item["img_container"] as Control
			var hbox = item["hbox"] as HBoxContainer

			# Marcar como recolectado con checkmark verde
			status_label.text = "[✓]"
			status_label.add_theme_color_override("font_color", Color(0.2, 0.9, 0.3))

			# Línea de tachado sobre la imagen
			var line = Line2D.new()
			line.default_color = Color(0.2, 0.9, 0.3, 0.9)
			line.width = 3
			line.add_point(Vector2(0, 20))
			line.add_point(Vector2(40, 20))
			line.z_index = 10
			img_container.add_child(line)

			# Reducir opacidad de toda la fila
			if hbox:
				var opacity_tween = create_tween()
				opacity_tween.tween_property(hbox, "modulate:a", 0.5, 0.3)

			# Animacion de pulso
			var tween = create_tween()
			tween.tween_property(status_label, "scale", Vector2(1.3, 1.3), 0.1)
			tween.tween_property(status_label, "scale", Vector2(1.0, 1.0), 0.1)
			return

	# Si no esta en la receta, mostrar indicador de ingrediente incorrecto
	# (solo visual, no penaliza)
	show_wrong_ingredient_indicator()

func show_wrong_ingredient_indicator() -> void:
	if not recipe_display or not is_instance_valid(recipe_display):
		return

	# Flash rojo sutil en el panel
	var original_color = recipe_display.get_theme_stylebox("panel").border_color
	var style = recipe_display.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	style.border_color = Color(0.9, 0.3, 0.2)
	recipe_display.add_theme_stylebox_override("panel", style)

	var tween = create_tween()
	tween.tween_interval(0.15)
	tween.tween_callback(func():
		if recipe_display and is_instance_valid(recipe_display):
			var restore_style = recipe_display.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
			restore_style.border_color = original_color
			recipe_display.add_theme_stylebox_override("panel", restore_style)
	)

func clear_recipe_display() -> void:
	if recipe_display and is_instance_valid(recipe_display):
		recipe_display.queue_free()
		recipe_display = null
	recipe_ingredient_labels.clear()
	# NO limpiar current_recipe_ingredients aquí, ya está asignado en start_ingredients_on_table

func get_ingredient_name(ing_id: String) -> String:
	# Mapeo simple de IDs a nombres
	var names = {
		"ing_001": "Harina",
		"ing_002": "Manzana",
		"ing_003": "Leche",
		"ing_004": "Huevo",
		"ing_005": "Azucar",
		"ing_006": "Mantequilla",
		"ing_007": "Miel",
		"ing_008": "Canela",
		"ing_009": "Vainilla",
		"ing_010": "Chocolate",
		"ing_202": "Manzana*",
		"ing_205": "Azucar*",
		"ing_207": "Miel*",
	}
	return names.get(ing_id, ing_id)

func is_ingredient_valid(ing_id: String) -> bool:
	# Verificar si el ingrediente está directamente en la receta
	if current_recipe_ingredients.has(ing_id):
		return true

	# Diccionario de equivalentes gravitacionales (normal → gravitacional)
	var gravitational_map = {
		"ing_002": "ing_202",  # Manzana → Manzana Gravitacional
		"ing_005": "ing_205",  # Azúcar → Azúcar Gravitacional
		"ing_007": "ing_207"   # Miel → Miel Gravitacional
	}

	# Verificar si es un ingrediente gravitacional que corresponde a uno normal de la receta
	for normal_ing in current_recipe_ingredients:
		if gravitational_map.has(normal_ing):
			var gravitational_variant = gravitational_map[normal_ing]
			if ing_id == gravitational_variant:
				return true

	return false

func normalize_ingredient_id(ing_id: String) -> String:
	# Convertir ingredientes gravitacionales a sus equivalentes normales
	var reverse_map = {
		"ing_202": "ing_002",  # Manzana Gravitacional → Manzana
		"ing_205": "ing_005",  # Azúcar Gravitacional → Azúcar
		"ing_207": "ing_007"   # Miel Gravitacional → Miel
	}

	if reverse_map.has(ing_id):
		return reverse_map[ing_id]

	return ing_id  # Si no es gravitacional, devolver el mismo ID

func _on_last_ingredient_finished() -> void:
	if not minigame_active:
		return
	minigame_active = false
	clear_minigame_ui()
	emit_signal("ingredients_timeout")

# ============ GRAVEDAD DEL DÍA ============
# movement en days.json: conveyor | reverse | wind | rain | float

func _ingredient_start_pos(_i: int, start_x: float, end_x: float, table_y: float, viewport_size: Vector2, movement: String) -> Vector2:
	match movement:
		"reverse":
			# Entra por la derecha
			return Vector2(end_x, table_y + randf_range(-60.0, 40.0))
		"rain":
			# Cae desde arriba de la pantalla
			return Vector2(_free_column_x(80.0, viewport_size.x - 240.0), -80.0)
		"float":
			# Sube flotando desde abajo
			return Vector2(_free_column_x(100.0, viewport_size.x - 240.0), viewport_size.y + 80.0)
		_:
			return Vector2(start_x, table_y + randf_range(-60.0, 40.0))

# X al azar fuera de la franja del HUD (corazones y reloj) para que lo que
# cae o sube no pase por encima del tiempo; a la derecha queda la receta.
func _free_column_x(min_x: float, max_x: float) -> float:
	var hud_min := 380.0
	var hud_max := 780.0
	var ui = UILayerManager.ui_layer_instance
	if ui and is_instance_valid(ui):
		var hud = ui.get_node_or_null("GameHUD/HUDContainer")
		if hud:
			var r: Rect2 = hud.get_global_rect()
			hud_min = r.position.x
			hud_max = r.end.x
	# Margen: el sprite mide ~90 px y en "float" se desvía hasta 25 px
	hud_min -= 75.0
	hud_max += 75.0
	var left: float = max(0.0, hud_min - min_x)
	var right: float = max(0.0, max_x - hud_max)
	if left + right <= 0.0:
		return randf_range(min_x, max_x)
	var t := randf_range(0.0, left + right)
	return min_x + t if t < left else hud_max + (t - left)

func _animate_ingredient(ingredient: Area2D, i: int, start_pos: Vector2, start_x: float, end_x: float, table_y: float, viewport_size: Vector2, duration: float, spawn_interval: float, movement: String) -> Tween:
	var tween := get_tree().create_tween()
	tween.bind_node(ingredient)
	if i > 0:
		tween.tween_interval(spawn_interval * i)
	match movement:
		"reverse":
			tween.tween_property(ingredient, "position:x", start_x, duration).set_trans(Tween.TRANS_LINEAR)
		"wind":
			# Ráfagas: zigzag vertical mientras cruza la mesa
			var steps := 4
			for step in range(1, steps + 1):
				var x: float = lerp(start_x, end_x, float(step) / steps)
				var y: float = table_y + (-110.0 if step % 2 == 1 else 60.0) + randf_range(-25.0, 25.0)
				tween.tween_property(ingredient, "position", Vector2(x, y), duration / steps).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		"rain":
			# Cae acelerando (gravedad), rebota en la mesa y se desliza
			var land_y := table_y + randf_range(-30.0, 40.0)
			tween.tween_property(ingredient, "position:y", land_y, duration * 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tween.tween_property(ingredient, "position:y", land_y - 50.0, duration * 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tween.tween_property(ingredient, "position:y", land_y, duration * 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tween.tween_property(ingredient, "position:x", start_pos.x + randf_range(-120.0, 120.0), duration * 0.31).set_trans(Tween.TRANS_SINE)
		"float":
			# Gravedad invertida: sube con un leve vaivén
			var up_y := -100.0
			var half := duration * 0.5
			tween.tween_property(ingredient, "position", Vector2(start_pos.x + randf_range(-25.0, 25.0), table_y), half).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tween.tween_property(ingredient, "position", Vector2(start_pos.x + randf_range(-25.0, 25.0), up_y), half).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_:
			tween.tween_property(ingredient, "position:x", end_x, duration).set_trans(Tween.TRANS_LINEAR)
	tween.tween_callback(ingredient.queue_free)
	return tween

# Recolorea levemente los ingredientes según la gravedad del día
func _tint_ingredient_for_day(ingredient: Area2D, movement: String) -> void:
	var tints := {
		"reverse": Color(1.0, 0.96, 0.88),
		"wind": Color(0.92, 1.0, 0.9),
		"rain": Color(0.88, 0.93, 1.0),
		"float": Color(0.96, 0.88, 1.0),
	}
	ingredient.modulate = tints.get(movement, Color(1, 1, 1))

func create_clickable_ingredient(ingredient_id: String) -> Area2D:
	var path = "res://assets/pastry/ingredients/%s.png" % ingredient_id
	if not ResourceLoader.exists(path):
		return null

	var tex = load(path)

	var area = Area2D.new()
	area.add_to_group("ingredients")
	area.set_meta("id", ingredient_id)
	area.input_pickable = true

	var sprite = Sprite2D.new()
	sprite.texture = tex
	sprite.scale = Vector2(0.4, 0.4)
	area.add_child(sprite)

	var collision = CollisionShape2D.new()
	var shape = CircleShape2D.new()
	# Mejora «Imán de manzanas»: área de clic más grande
	shape.radius = 45 * (1.0 + DayManager.upgrade_effect("grab_mult"))
	collision.shape = shape
	area.add_child(collision)

	area.z_index = 10

	area.input_event.connect(_on_table_ingredient_clicked.bind(area, ingredient_id))

	return area



func _on_table_ingredient_clicked(_viewport: Node, event: InputEvent, _shape_idx: int, area: Area2D, ing_id: String) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Verificar si el ingrediente es correcto (incluyendo equivalentes gravitacionales)
		var is_correct = is_ingredient_valid(ing_id)

		if is_correct:
			# Ingrediente CORRECTO - Agregar y contar para el total
			AudioManager.play_collect_ingredient_sfx()
			create_collect_effect(area.global_position)

			# Convertir ingrediente gravitacional a su equivalente normal para el conteo
			var normalized_id = normalize_ingredient_id(ing_id)
			GlobalManager.collected_ingredients.append(normalized_id)

			# Actualizar checkmark en la receta (tachado + opacidad en el panel)
			update_recipe_checkmark(normalized_id)
		else:
			# Ingrediente INCORRECTO - Solo penalizar, NO agregar
			AudioManager.play_wrong_recipe_sfx()
			create_wrong_ingredient_effect(area.global_position)
			# Penalización de tiempo (quitar 5 segundos)
			GlobalManager.apply_penalty(5)

		# Animacion de recoleccion (para ambos casos - ambos desaparecen)
		var tween = create_tween()
		tween.tween_property(area, "scale", Vector2(1.5, 1.5), 0.1)
		tween.tween_property(area, "modulate:a", 0.0, 0.15)
		tween.tween_callback(area.queue_free)

		# Remover de la lista
		active_ingredients.erase(area)

		# Actualizar contador (solo cuenta ingredientes correctos)
		update_ingredients_counter()

		# Verificar si ya no quedan ingredientes y no se recolectaron todos los necesarios
		if active_ingredients.size() == 0 and GlobalManager.collected_ingredients.size() < total_ingredients_needed:
			# Timeout: se acabaron los ingredientes sin completar la receta
			minigame_active = false
			clear_minigame_ui()
			emit_signal("ingredients_timeout")
			return

		# Preparar automáticamente cuando tiene todos los ingredientes CORRECTOS necesarios
		if GlobalManager.collected_ingredients.size() >= total_ingredients_needed:
			auto_prepare_dish()

func clear_ingredients() -> void:
	# Detener tweens
	for t in active_tweens:
		if is_instance_valid(t):
			t.kill()
	active_tweens.clear()

	# Eliminar ingredientes
	for ing in active_ingredients:
		if is_instance_valid(ing):
			ing.queue_free()
	active_ingredients.clear()

	# Limpiar contenedor
	if ingredients_container:
		for child in ingredients_container.get_children():
			child.queue_free()

func auto_prepare_dish() -> void:
	if not minigame_active:
		return

	AudioManager.play_click_sfx()
	GlobalManager.recipe_started = true
	minigame_active = false

	# Limpiar ingredientes y UI
	clear_ingredients()
	clear_minigame_ui()

	# Pedido doble: otra tanda de ingredientes antes de cocinar
	portions_remaining -= 1
	var chain: Array = GlobalManager.current_customer.get("recipe_chain", [])
	if not chain.is_empty() and portions_remaining == portions_total - 1:
		boss_first_collected = GlobalManager.collected_ingredients.duplicate()
	if portions_remaining > 0:
		_start_next_portion()
		return
	# Jefa: se juzga su propia receta (la primera); las otras ya se completaron
	if not chain.is_empty():
		GlobalManager.collected_ingredients = boss_first_collected.duplicate()

	# Hacer que Newton cocine
	GameController.make_newton_cook()

func _start_next_portion() -> void:
	GlobalManager.collected_ingredients.clear()
	if current_customer and is_instance_valid(current_customer):
		create_celebration_effect(current_customer.global_position)
	await get_tree().create_timer(0.8).timeout
	var recipe: Dictionary = GlobalManager.selected_recipe_data
	# Jefa: después de su receta vienen las de recipe_chain
	var chain: Array = GlobalManager.current_customer.get("recipe_chain", [])
	var chain_idx := portions_total - portions_remaining - 1
	if chain_idx >= 0 and chain_idx < chain.size():
		var chained := _find_recipe(String(chain[chain_idx]))
		if not chained.is_empty():
			recipe = chained
	if recipe.is_empty() or not is_inside_tree():
		return
	var loop := DayManager.build_ingredient_loop(recipe["ingredients"], GlobalManager.ingredientes_array_size)
	start_ingredients_on_table(recipe, loop)

func stop_ingredients_minigame() -> void:
	minigame_active = false
	clear_ingredients()
	clear_minigame_ui()

# ============ EFECTOS VISUALES ============

func create_collect_effect(pos: Vector2) -> void:
	var flash = ColorRect.new()
	flash.color = Color(1, 1, 1, 0.6)
	flash.size = Vector2(80, 80)
	flash.position = pos - Vector2(40, 40)
	flash.z_index = 100
	add_child(flash)

	var flash_tween = create_tween()
	flash_tween.tween_property(flash, "modulate:a", 0.0, 0.15)
	flash_tween.tween_callback(flash.queue_free)
	
	# ← AGREGA ESTO: seguridad por si el tween falla
	get_tree().create_timer(0.5).timeout.connect(func():
		if flash and is_instance_valid(flash):
			flash.queue_free()
	)

	for i in range(5):
		var particle = ColorRect.new()
		particle.color = Color(1, 0.9, 0.3)
		particle.size = Vector2(8, 8)
		particle.position = pos - Vector2(4, 4)
		particle.z_index = 99
		add_child(particle)

		var angle = randf() * TAU
		var distance = randf_range(30, 60)
		var target_pos = pos + Vector2(cos(angle), sin(angle)) * distance

		var p_tween = create_tween()
		p_tween.set_parallel(true)
		p_tween.tween_property(particle, "position", target_pos, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		p_tween.tween_property(particle, "modulate:a", 0.0, 0.3)
		p_tween.set_parallel(false)
		p_tween.tween_callback(particle.queue_free)
		
		# ← seguridad también para partículas
		get_tree().create_timer(0.5).timeout.connect(func():
			if particle and is_instance_valid(particle):
				particle.queue_free()
		)

func create_wrong_ingredient_effect(pos: Vector2) -> void:
	# Flash rojo para ingrediente incorrecto
	var flash = ColorRect.new()
	flash.color = Color(1, 0.2, 0.2, 0.7)  # Rojo
	flash.size = Vector2(100, 100)
	flash.position = pos - Vector2(50, 50)
	flash.z_index = 100
	add_child(flash)

	var flash_tween = create_tween()
	flash_tween.tween_property(flash, "modulate:a", 0.0, 0.2)
	flash_tween.tween_callback(flash.queue_free)

	# Partículas rojas
	for i in range(6):
		var particle = ColorRect.new()
		particle.color = Color(1, 0.3, 0.2)  # Rojo
		particle.size = Vector2(10, 10)
		particle.position = pos - Vector2(5, 5)
		particle.z_index = 99
		add_child(particle)

		var angle = randf() * TAU
		var distance = randf_range(40, 70)
		var target_pos = pos + Vector2(cos(angle), sin(angle)) * distance

		var p_tween = create_tween()
		p_tween.set_parallel(true)
		p_tween.tween_property(particle, "position", target_pos, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		p_tween.tween_property(particle, "modulate:a", 0.0, 0.4)
		p_tween.set_parallel(false)
		p_tween.tween_callback(particle.queue_free)

	# Símbolo X grande
	var x_label = Label.new()
	x_label.text = "✗"
	x_label.add_theme_font_size_override("font_size", 48)
	x_label.add_theme_color_override("font_color", Color(1, 0.2, 0.2))
	x_label.position = pos - Vector2(24, 30)
	x_label.z_index = 101
	add_child(x_label)

	var x_tween = create_tween()
	x_tween.tween_property(x_label, "position:y", x_label.position.y - 40, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	x_tween.parallel().tween_property(x_label, "modulate:a", 0.0, 0.5).set_delay(0.2)
	x_tween.tween_callback(x_label.queue_free)

func show_life_lost_animation(pos: Vector2) -> void:
	# Texto "-1" flotante (simple, sin corazón roto)
	var text = Label.new()
	text.text = "-1"
	text.add_theme_font_size_override("font_size", 48)
	text.add_theme_color_override("font_color", Color(1, 0.2, 0.2))
	text.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	text.add_theme_constant_override("shadow_offset_x", 3)
	text.add_theme_constant_override("shadow_offset_y", 3)
	text.position = pos + Vector2(-24, -60)
	text.z_index = 151
	add_child(text)

	# Animación: escala + flota hacia arriba + desaparece
	var text_tween = create_tween()
	text_tween.set_parallel(true)
	text_tween.tween_property(text, "position:y", text.position.y - 100, 1.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	text_tween.tween_property(text, "modulate:a", 0.0, 1.2).set_delay(0.5)
	text_tween.tween_property(text, "scale", Vector2(1.3, 1.3), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	text_tween.set_parallel(false)
	text_tween.tween_callback(text.queue_free)

func create_celebration_effect(pos: Vector2) -> void:
	# Estrellas y particulas de celebracion (estilo Club Penguin)
	var colors = [
		Color(1, 0.85, 0.2),   # Dorado
		Color(1, 0.5, 0.2),    # Naranja
		Color(0.2, 0.8, 0.4),  # Verde
		Color(0.4, 0.7, 1),    # Azul claro
	]

	if colors.size() == 0:
		return

	# Crear estrellas
	for i in range(8):
		var star = Label.new()
		star.text = "*"
		star.add_theme_font_size_override("font_size", randi_range(24, 40))
		star.add_theme_color_override("font_color", colors[i % colors.size()])
		star.position = pos
		star.z_index = 150
		add_child(star)

		var angle = (TAU / 8) * i + randf_range(-0.2, 0.2)
		var distance = randf_range(80, 150)
		var target_pos_star = pos + Vector2(cos(angle), sin(angle)) * distance

		var s_tween = create_tween()
		s_tween.set_parallel(true)
		s_tween.tween_property(star, "position", target_pos_star, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		s_tween.tween_property(star, "rotation", randf_range(-PI, PI), 0.6)
		s_tween.tween_property(star, "modulate:a", 0.0, 0.6).set_delay(0.3)
		s_tween.set_parallel(false)
		s_tween.tween_callback(star.queue_free)

	# Circulos de celebracion
	for i in range(12):
		var circle = ColorRect.new()
		circle.size = Vector2(randf_range(6, 14), randf_range(6, 14))
		circle.color = colors[i % colors.size()]
		circle.position = pos
		circle.z_index = 149
		add_child(circle)

		var angle = randf() * TAU
		var distance = randf_range(60, 120)
		var target_pos_circle = pos + Vector2(cos(angle), sin(angle)) * distance
		var up_offset = Vector2(0, randf_range(-50, -100))

		var c_tween = create_tween()
		c_tween.set_parallel(true)
		c_tween.tween_property(circle, "position", target_pos_circle + up_offset, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		c_tween.tween_property(circle, "modulate:a", 0.0, 0.8).set_delay(0.2)
		c_tween.set_parallel(false)
		c_tween.tween_callback(circle.queue_free)

# ============ JEFA DEL DÍA ============

func _find_recipe(recipe_id: String) -> Dictionary:
	for r in GlobalManager.current_level_recipes:
		if r.get("id", "") == recipe_id:
			return r
	return {}

# Mismo arte del personaje, pero más grande, recoloreado y con más paciencia
func _dress_boss(data: Dictionary) -> void:
	var s: float = float(data.get("boss_scale", 1.0))
	current_customer.scale = Vector2(s, s)
	if current_customer.sprite:
		current_customer.sprite.self_modulate = Color(String(data.get("boss_tint", "#ffffff")))
		# Recolor: gira el tono del arte original (p. ej. capa morada → carmesí)
		var hue := float(data.get("boss_hue_shift", 0.0))
		if hue != 0.0:
			var mat := ShaderMaterial.new()
			mat.shader = load("res://scripts/customer/hue_shift.gdshader")
			mat.set_shader_parameter("shift", hue)
			current_customer.sprite.material = mat
	current_customer.patience_limit *= float(data.get("boss_patience_mult", 1.0))
	_show_boss_banner(data.get("boss_name", {}))

func _show_boss_banner(names: Dictionary) -> void:
	var text := String(names.get(GlobalManager.game_language, names.get("es", "")))
	if text == "":
		return
	var banner := Label.new()
	banner.text = text
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_font_override("font", load("res://assets/fonts/Macondo/Macondo-Regular.ttf"))
	banner.add_theme_font_size_override("font_size", 56)
	banner.add_theme_color_override("font_color", Color("#ffd75e"))
	banner.add_theme_color_override("font_outline_color", Color("#3b2414"))
	banner.add_theme_constant_override("outline_size", 14)
	var vp := get_viewport_rect().size
	banner.size = Vector2(vp.x, 90)
	banner.position = Vector2(0, vp.y * 0.30)
	banner.pivot_offset = banner.size / 2.0
	banner.scale = Vector2(0.6, 0.6)
	banner.modulate.a = 0.0
	var ui_layer = $UILayer
	if ui_layer:
		ui_layer.add_child(banner)
	else:
		add_child(banner)
	AudioManager.play_win_sfx()
	var tween := banner.create_tween()
	tween.tween_property(banner, "modulate:a", 1.0, 0.25)
	tween.parallel().tween_property(banner, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(1.8)
	tween.tween_property(banner, "modulate:a", 0.0, 0.4)
	tween.tween_callback(banner.queue_free)
