#GameController.tscn maneja Newton, los niveles y el minigame overlay.
extends Node

signal ingredients_minigame_started
signal ingredients_minigame_timeout
signal ingredients_minigame_finished

@onready var current_scene_container: Node2D = $CurrentSceneContainer
@onready var minigame_overlay = $MiniGameOverlay
@onready var newton_layer = $NewtonLayer
@onready var newton_ready_sprite: Sprite2D = $NewtonLayer/NewtonReadySprite
@onready var newton_moods_sprite: Sprite2D = $NewtonLayer/NewtonMoodsSprite
@onready var correct_recipe_sprite: Sprite2D = $NewtonLayer/CorrectRecipeSprite
@onready var wrong_recipe_sprite: Sprite2D = $NewtonLayer/WrongRecipeSprite
@onready var gravitational_recipe_sprite: Sprite2D = $NewtonLayer/GravitationalRecipeSprite
@onready var feedback_message: RichTextLabel = $NewtonLayer/FeedbackMessage
@onready var outcome_message: RichTextLabel = $NewtonLayer/OutcomeMessage
@onready var continue_button: TextureButton = $NewtonLayer/ContinueBtn
@onready var overlay_layer = $OverlayLayer
var final_screen: Node = null

const IS_TESTING = false
const SECONDS_TO_LOSE = 30
const SECONDS_TO_LOSE_NOT_PREPARED = 42
const SECONDS_TO_GAIN = 15
var LIVES = 1 if IS_TESTING else 4
var MAX_LIVES = 2 if IS_TESTING else 4
var ING_ARR_SIZE = 20 #TO DO> Debe disminuir si el nivel aumenta
var TIME_LEFT = 180.0
var global_ranking: Array = []

var is_success: bool = false
var current_level: Node = null
var current_minigame: Node = null
var newton_original_scale: Vector2 = Vector2(0.22, 0.22)
var newton_original_pos: Vector2 = Vector2(978.0, 472)
var pending_final_state : Variant = null
var pause_screen: Control = null
var is_paused: bool = false

# Diccionario de equivalencias normales → gravitacionales
var gravitational_equivalents = {
	"ing_002": ["ing_202"],  # Apple → Falling Apple
	"ing_005": ["ing_205"],  # Sugar → Gravity Sugar
	"ing_007": ["ing_207"]   # Honey → Sticky Fall Honey
}

func get_screen_width() -> float:
	return get_viewport().get_visible_rect().size.x

func _ready():
	newton_layer.visible = false
	newton_ready_sprite.visible = false

	GlobalManager.connect("time_up", Callable(self, "_on_time_up"))
	GlobalManager.connect("game_over", Callable(self, "_on_game_over"))
	GlobalManager.connect("win", Callable(self, "_on_win"))


func _ajustar_newton_layer():
	var vp = get_viewport().get_visible_rect().size
	var test_rect = $NewtonLayer/TestTextureRect

	var panel_width = 580.0
	
	test_rect.anchor_left   = 1.0
	test_rect.anchor_right  = 1.0
	test_rect.anchor_top    = 0.0
	test_rect.anchor_bottom = 1.0
	test_rect.offset_left   = -panel_width
	test_rect.offset_right  = 0.0
	test_rect.offset_top    = 0.0
	test_rect.offset_bottom = 0.0
	test_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	
	var newton_x = vp.x - (panel_width * 0.5)  
	newton_original_pos = Vector2(newton_x, vp.y * 0.65)
	newton_ready_sprite.position = newton_original_pos
	newton_moods_sprite.position = newton_original_pos

func show_newton_layer():
	newton_layer.visible = true
	newton_ready_sprite.visible = false
# Cargar Main Menu: Jugar, Opciones, Creditos
func load_main_menu():
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1152, 648))
	DisplayServer.window_set_position(
		DisplayServer.screen_get_position() + 
		(DisplayServer.screen_get_size() - Vector2i(1152, 648)) / 2
	)
	# Limpiar cualquier escena previa
	free_children(current_scene_container)
	
	# Instanciar MainMenu
	var main_menu = load("res://scenes/menus/MainMenu.tscn").instantiate()
	current_scene_container.add_child(main_menu)
	
	# Ajustar tamaño y posición si es Control
	if main_menu is Control:
		main_menu.position = Vector2.ZERO

		newton_layer.visible = false
		pass
	
# Cargar cualquier nivel menos el juego
# En GameController.gd — reemplaza load_level completo

func load_level(level_path: String) -> void:
	if current_level and is_instance_valid(current_level):
		current_level.queue_free()
		current_level = null
	
	var scene = load(level_path)
	if not scene:
		push_error("No se encontró la escena: " + level_path)
		return
	
	current_level = scene.instantiate()
	current_scene_container.add_child(current_level)
	
	if current_level.has_signal("level_cleared"):
		current_level.connect("level_cleared", Callable(self, "_on_level_cleared"))

func load_game_level() -> void:
	var level_path = "res://scenes/levels/PastryLevel1.tscn"
	
	if current_level and is_instance_valid(current_level):
		current_level.queue_free()
		current_level = null
	
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	
	var scene = load(level_path)
	current_level = scene.instantiate()
	current_scene_container.add_child(current_level)
	
	if current_level.has_signal("level_cleared"):
		current_level.connect("level_cleared", Callable(self, "_on_level_cleared"))
	
	for i in range(8):
		await get_tree().process_frame
	
	var fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 1)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.z_index = 999
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_layer.add_child(fade)
	
	var tween = create_tween()
	tween.tween_property(fade, "modulate:a", 0.0, 0.6)\
		.set_trans(Tween.TRANS_SINE)\
		.set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(fade.queue_free)

func show_minigame(path: String):
	var new_scale = 0.15
	var new_scale_vector = Vector2(new_scale, new_scale)
	
	slide_minigame_overlay(path)
	slide_current_level("left")
	resize_newton_ready(new_scale_vector)
	GlobalManager.is_minigame_overlay_visible = true
		
func finish_minigame():
	emit_signal("ingredients_minigame_finished")

	# Solo deslizar si el overlay estaba visible (evita deslizar múltiples veces)
	if GlobalManager.is_minigame_overlay_visible:
		slide_current_level("right")
		GlobalManager.is_minigame_overlay_visible = false

	reset_newton_ready()
	
	# Si existe minigame_instance guardado, animar antes de eliminarlo
	if self.current_minigame and is_instance_valid(self.current_minigame):
		var tween = create_tween()
		tween.tween_property(self.current_minigame, "modulate:a", 0.0, 0.5)
		tween.finished.connect(_on_minigame_hidden)
	else:
		_cleanup_minigames()
	
	# Invertir colores del timer cuando cierre el minijuego
	var ui_layer = get_tree().get_first_node_in_group("UILayer")
	if ui_layer:
		ui_layer.revert_label_colors_from_minigame()
		
func free_children(parent: Node):
	for child in parent.get_children():
		child.queue_free()

# Slide Minigame Overlay
func slide_minigame_overlay(path: String):
	var screen_width = get_screen_width()
	var target_x = screen_width - 700
	var tween = create_tween()
	
	var minigame_instance = load(path).instantiate()
	minigame_overlay.add_child(minigame_instance)
	minigame_instance.scale = Vector2(1, 1)
	minigame_instance.z_index = 50

	if minigame_instance.has_signal("ingredients_minigame_started"):
		minigame_instance.connect("ingredients_minigame_started", Callable(self, "_on_overlay_minigame_started"))

	if minigame_instance.has_signal("ingredients_minigame_timeout"):
		minigame_instance.connect("ingredients_minigame_timeout", Callable(self, "_on_overlay_minigame_timeout"))

	if minigame_instance.has_signal("recipe_selected"):
		minigame_instance.connect("recipe_selected", Callable(self, "_on_recipe_selected"))

	self.current_minigame = minigame_instance

	# Conectar la señal con el nivel actual
	if current_level and current_level.has_method("_on_ingredients_minigame_started"):
		minigame_instance.ingredients_minigame_started.connect(
			Callable(current_level, "_on_ingredients_minigame_started")
		)

	# Posición inicial: fuera de la pantalla (derecha)
	minigame_instance.position = Vector2(screen_width, 0)
	# Posición final: borde izquierdo del Node2D en la mitad de la pantalla
	var target_pos = Vector2(target_x, 0)
		# Tween para entrada del overlay
	tween.tween_property(minigame_instance, "position", target_pos, 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

# Slide Level scene
func slide_current_level(direction: String = "left", duration: float = 0.5):
	var tween = create_tween()
	var screen_width = get_screen_width()  # ← dinámico
	var start_scene_pos = current_scene_container.position
	var offset = Vector2(screen_width / 4, 0)  # ← ya no usa SCREEN_WIDTH
	var target_scene_pos
	if direction == "left":
		target_scene_pos = start_scene_pos - offset
	elif direction == "right":
		target_scene_pos = start_scene_pos + offset
	else:
		push_warning("Dirección inválida: " + direction)
		return
	
	tween.tween_property(current_scene_container, "position", target_scene_pos, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

# Empezar a cocinar
# print("🧑🏽‍🍳 Newton esta cocinando")
func make_newton_cook():
	newton_ready_sprite.visible = false
	newton_moods_sprite.visible = true
	AudioManager.play_whisking_sfx()

	var original_scale = newton_moods_sprite.scale
	var original_rotation = newton_moods_sprite.rotation

	# Hacer flip horizontal repetidamente
	var flip_timer := Timer.new()
	flip_timer.wait_time = 0.2
	flip_timer.autostart = true
	flip_timer.one_shot = false
	add_child(flip_timer)

	flip_timer.timeout.connect(func():
		newton_moods_sprite.flip_h = !newton_moods_sprite.flip_h
	)

	# Animación de bounce (escala)
	var bounce_tween = create_tween().set_loops()
	bounce_tween.tween_property(newton_moods_sprite, "scale", original_scale * 1.1, 0.15).set_trans(Tween.TRANS_SINE)
	bounce_tween.tween_property(newton_moods_sprite, "scale", original_scale * 0.95, 0.15).set_trans(Tween.TRANS_SINE)

	# Animación de rotación oscilante
	var rotation_tween = create_tween().set_loops()
	rotation_tween.tween_property(newton_moods_sprite, "rotation", deg_to_rad(5), 0.1).set_trans(Tween.TRANS_SINE)
	rotation_tween.tween_property(newton_moods_sprite, "rotation", deg_to_rad(-5), 0.2).set_trans(Tween.TRANS_SINE)
	rotation_tween.tween_property(newton_moods_sprite, "rotation", 0.0, 0.1).set_trans(Tween.TRANS_SINE)

	# Partículas de cocina
	var particle_timer := Timer.new()
	particle_timer.wait_time = 0.15
	particle_timer.autostart = true
	particle_timer.one_shot = false
	add_child(particle_timer)

	particle_timer.timeout.connect(func():
		create_cooking_particle(newton_moods_sprite.global_position + Vector2(0, -30))
	)

	# Detener animación después de 2 segundos
	var end_timer := get_tree().create_timer(2.0)
	end_timer.timeout.connect(func():
		flip_timer.stop()
		flip_timer.queue_free()
		particle_timer.stop()
		particle_timer.queue_free()
		bounce_tween.kill()
		rotation_tween.kill()

		# Restaurar estado original
		newton_moods_sprite.scale = original_scale
		newton_moods_sprite.rotation = original_rotation

		AudioManager.stop_whisking_sfx()
		# Obtener los resultados
		var result = check_recipe()
		await show_recipe_result_with_delay(result)
		show_netown_feedback()
	)

func create_cooking_particle(pos: Vector2) -> void:
	var particle = ColorRect.new()
	var colors = [Color(1, 1, 0.8), Color(1, 0.9, 0.6), Color(0.9, 0.8, 0.5)]  # Tonos de mezcla
	if colors.size() == 0:
		return
	particle.color = colors[randi() % colors.size()]
	particle.size = Vector2(6, 6)
	particle.position = pos + Vector2(randf_range(-20, 20), 0)
	particle.z_index = 50
	newton_layer.add_child(particle)

	var target_y = pos.y - randf_range(40, 80)
	var target_x = pos.x + randf_range(-30, 30)

	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(particle, "position", Vector2(target_x, target_y), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(particle, "modulate:a", 0.0, 0.4)
	tween.set_parallel(false)
	tween.tween_callback(particle.queue_free)

func show_netown_feedback():
	# Reproducir sonido según resultado
	if is_success:
		AudioManager.play_correct_recipe_sfx()
	else:
		AudioManager.play_wrong_recipe_sfx()

func check_recipe() -> Dictionary:
	var selected_recipe_ingredients = GlobalManager.selected_recipe_data["ingredients"]
	var selected_recipe_mood = GlobalManager.selected_recipe_data["mood"]
	var collected_ingredients = GlobalManager.collected_ingredients
	var customer_mood = GlobalManager.current_customer["mood_id"]

	# Selecciono receta correcta?
	var correct_recipe_selected = true if selected_recipe_mood == customer_mood else false
	# Recolectó todos los ingredientes?
	var is_exact_match = arrays_match_with_gravity(collected_ingredients, selected_recipe_ingredients)
	is_success = correct_recipe_selected and is_exact_match
	var gravitational = is_gravitational(collected_ingredients, selected_recipe_ingredients)

	# Determinar respuesta y reglas
	var sprite_id = GlobalManager.selected_recipe_data["id"]
	var response_type
	var sprite_to_show : Sprite2D
	
	if not GlobalManager.recipe_started:
		response_type = GlobalManager.ResponseType.RECIPE_NOT_PREPARED
	elif not correct_recipe_selected:
		wrong_recipe_sprite.texture = load("res://assets/pastry/recipes/%s_wrong.png" % sprite_id)
		sprite_to_show = wrong_recipe_sprite
		response_type = GlobalManager.ResponseType.RECIPE_WRONG
	elif not is_exact_match:
		wrong_recipe_sprite.texture = load("res://assets/pastry/recipes/%s_wrong.png" % sprite_id)
		sprite_to_show = wrong_recipe_sprite
		response_type = GlobalManager.ResponseType.INGREDIENTS_WRONG
	elif is_success:
		if gravitational:
			gravitational_recipe_sprite.texture = load("res://assets/pastry/recipes/%s_gravitational.png" % sprite_id)
			sprite_to_show = gravitational_recipe_sprite
			response_type = GlobalManager.ResponseType.GRAVITATIONAL
		else:
			correct_recipe_sprite.texture = load("res://assets/pastry/recipes/%s_correct.png" % sprite_id)
			sprite_to_show = correct_recipe_sprite
			response_type = GlobalManager.ResponseType.RECIPE_CORRECT
	
	var result = GlobalManager.get_response_texts(response_type)
	
	return {
		"type": response_type,
		"sprite": sprite_to_show,
		"feedback": result[0],
		"outcome": result[1]
	}

func show_recipe_result_with_delay(result: Dictionary) -> void:	
	AudioManager.play_recipe_ready_sfx()
	await apply_recipe_result(result, true, true)
	show_netown_feedback()

func reset_newton_ready() -> void:
	newton_ready_sprite.visible = false
	newton_moods_sprite.visible = false

	var tween = create_tween()
	tween.tween_property(newton_ready_sprite, "position", newton_original_pos, 0.5)
	tween.tween_property(newton_ready_sprite, "scale", newton_original_scale, 0.5)
	
func resize_newton_ready(new_scale_vector: Vector2) -> void:
	var tween = create_tween()
	
	# Escalar con animación
	tween.tween_property(newton_ready_sprite, "scale", new_scale_vector, 0.5)
	
	# Mover con animación (20px más abajo/derecha de su posición actual)
	#var new_pos = newton_ready_sprite.position + Vector2(84,100)
	#tween.tween_property(newton_ready_sprite, "position", new_pos, 0.5)

func arrays_match_with_gravity(collected: Array, recipe: Array) -> bool:	
	for recipe_id in recipe: #["ing_001", "ing_002", "ing_005", "ing_003"]
		# IDs válidos = ingrediente normal + versiones gravitacionales
		var valid_ids = [recipe_id] #gravitational_equivalents[recipe_id] if gravitational_equivalents.has(recipe_id) else [recipe_id]
		if gravitational_equivalents.has(recipe_id):
			valid_ids += gravitational_equivalents[recipe_id]
		# Verificar si al menos uno está en collected
		var matched = false
		for id in valid_ids:
			if collected.has(id):
				matched = true
				break
		if not matched:
			return false
	return true

# Detectar si la receta contiene algún ingrediente gravitacional
func is_gravitational(collected: Array, recipe: Array) -> bool:
	for recipe_id in recipe:
		if gravitational_equivalents.has(recipe_id):
			for grav_id in gravitational_equivalents[recipe_id]:
				if collected.has(grav_id):
					return true
	return false

# Función común para mostrar resultados y aplicar consecuencias
func apply_recipe_result(result: Dictionary, show_sprite: bool = false, delayed: bool = false) -> void:
	var msg: String = result["feedback"]
	var response_type: int = result["type"]
	var sprite: Sprite2D = result.get("sprite", null)

	if delayed:
		var timer := get_tree().create_timer(1.5)
		await timer.timeout

	# Aplicar consecuencias
	match response_type:
		GlobalManager.ResponseType.RECIPE_WRONG:
			GlobalManager.lose_life()
		GlobalManager.ResponseType.RECIPE_NOT_PREPARED:
			GlobalManager.apply_penalty(SECONDS_TO_LOSE_NOT_PREPARED)
		GlobalManager.ResponseType.INGREDIENTS_WRONG:
			GlobalManager.apply_penalty(SECONDS_TO_LOSE)
		GlobalManager.ResponseType.RECIPE_CORRECT:
			GlobalManager.apply_penalty(-SECONDS_TO_GAIN)
		GlobalManager.ResponseType.GRAVITATIONAL:
			GlobalManager.gain_life()
		_:
			print(">> response_type no coincide con ninguna opción:", response_type)

	# Esperar un frame para que las señales de game over/time up se procesen
	await get_tree().process_frame

	# Si el juego terminó, no mostrar modal y ir directo a pantalla final
	if pending_final_state != null:
		# Limpiar minijuegos
		reset_newton_ready()
		finish_minigame()
		_go_to_final_screen()
		return

	# Si el juego continúa, mostrar modal con el resultado
	create_result_modal(result, sprite, show_sprite)

func create_result_modal(result: Dictionary, sprite: Sprite2D, show_sprite: bool) -> void:
	# Ocultar Newton antes de mostrar el modal
	newton_ready_sprite.visible = false
	newton_moods_sprite.visible = false

	var modal = Control.new()
	modal.name = "ResultModal"
	modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal.z_index = 250

	# Fondo semi-transparente
	var bg = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.1, 0.08, 0.05, 0.85)
	modal.add_child(bg)

	# Panel central
	var panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(600, 450)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-300, -225)

	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.95, 0.93, 0.88, 0.98)
	style.corner_radius_top_left = 20
	style.corner_radius_top_right = 20
	style.corner_radius_bottom_left = 20
	style.corner_radius_bottom_right = 20
	style.border_width_top = 4
	style.border_width_bottom = 4
	style.border_width_left = 4
	style.border_width_right = 4
	style.border_color = Color(0.85, 0.65, 0.4)
	style.content_margin_top = 30
	style.content_margin_bottom = 30
	style.content_margin_left = 40
	style.content_margin_right = 40
	panel.add_theme_stylebox_override("panel", style)
	modal.add_child(panel)

	# Contenedor vertical
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 25)
	vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	panel.add_child(vbox)

	# Cargar fuente Macondo
	var macondo_font = load("res://assets/fonts/Macondo/Macondo-Regular.ttf")

	# Sprite de la receta arriba y centrado
	if show_sprite and sprite:
		var sprite_container = CenterContainer.new()
		sprite_container.custom_minimum_size = Vector2(0, 180)
		var sprite_copy = Sprite2D.new()
		sprite_copy.texture = sprite.texture
		sprite_copy.scale = Vector2(0.5, 0.5)
		sprite_copy.position = Vector2(280, 90)  # Centrado en el contenedor
		sprite_container.add_child(sprite_copy)
		vbox.add_child(sprite_container)

		# Animación pop
		sprite_copy.scale = Vector2(0.2, 0.2)
		var tween = create_tween()
		tween.tween_property(sprite_copy, "scale", Vector2(0.5, 0.5), 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Mensaje de feedback
	var feedback_label = RichTextLabel.new()
	feedback_label.bbcode_enabled = true
	feedback_label.fit_content = true
	feedback_label.scroll_active = false
	feedback_label.custom_minimum_size = Vector2(520, 0)
	feedback_label.add_theme_font_override("normal_font", macondo_font)
	feedback_label.add_theme_font_size_override("normal_font_size", 26)
	feedback_label.add_theme_color_override("default_color", Color(0.2, 0.15, 0.1))
	feedback_label.text = "[center]" + result["feedback"] + "[/center]"
	vbox.add_child(feedback_label)

	# Espaciador pequeño
	var spacer = Control.new()
	spacer.custom_minimum_size = Vector2(0, 5)
	vbox.add_child(spacer)

	# Mensaje de outcome
	var outcome_label = RichTextLabel.new()
	outcome_label.bbcode_enabled = true
	outcome_label.fit_content = true
	outcome_label.scroll_active = false
	outcome_label.custom_minimum_size = Vector2(520, 0)
	outcome_label.add_theme_font_override("normal_font", macondo_font)
	outcome_label.add_theme_font_size_override("normal_font_size", 32)
	outcome_label.text = "[center]" + result["outcome"] + "[/center]"
	vbox.add_child(outcome_label)

	# Espaciador flexible para empujar el botón hacia abajo
	var spacer_flex = Control.new()
	spacer_flex.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer_flex)

	# Botón continuar
	var btn_continue = create_pause_button(GlobalManager.btn_continuar_label)
	btn_continue.pressed.connect(func():
		# Cerrar modal con animación
		var close_tween = create_tween()
		close_tween.tween_property(panel, "scale", Vector2(0.8, 0.8), 0.15)
		close_tween.parallel().tween_property(panel, "modulate:a", 0.0, 0.15)
		close_tween.tween_callback(func():
			modal.queue_free()

			# Restaurar Newton y ocultar minijuegos
			reset_newton_ready()
			finish_minigame()

			# Avisar al nivel que muestre reacción del cliente
			get_tree().call_group("levels", "show_customer_reaction", is_success)

			if pending_final_state != null:
				_go_to_final_screen()
		)
	)
	vbox.add_child(btn_continue)

	overlay_layer.add_child(modal)

	# Animación de entrada
	panel.scale = Vector2(0.8, 0.8)
	panel.modulate.a = 0
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(panel, "scale", Vector2(1, 1), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(panel, "modulate:a", 1.0, 0.2)

# Pantalla de selección de días
func load_day_select() -> void:
	if final_screen and is_instance_valid(final_screen):
		final_screen.queue_free()
		final_screen = null
	newton_layer.visible = false
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	free_children(current_scene_container)
	current_level = null
	load_level("res://scenes/menus/DaySelect.tscn")

# Tienda entre días. next_day_idx = día que abre el botón principal (-1 = ninguno)
func load_shop(next_day_idx: int = -1) -> void:
	DayManager.shop_next_day = next_day_idx
	# La tienda no es un nivel: sin corazones ni reloj encima
	if UILayerManager.ui_layer_instance and is_instance_valid(UILayerManager.ui_layer_instance):
		UILayerManager.ui_layer_instance.visible = false
	if final_screen and is_instance_valid(final_screen):
		final_screen.queue_free()
		final_screen = null
	newton_layer.visible = false
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	free_children(current_scene_container)
	current_level = null
	load_level("res://scenes/menus/Shop.tscn")

# Empezar un día de la cafetería (índice en days.json)
func start_day(day_idx: int) -> void:
	DayManager.current_day_idx = clamp(day_idx, 0, max(DayManager.day_count() - 1, 0))
	if final_screen and is_instance_valid(final_screen):
		final_screen.queue_free()
		final_screen = null
	pending_final_state = null
	GlobalManager.reset()
	DayManager.apply_day_settings()
	AudioManager.reset_music_speed()
	GlobalManager.start_game()
	if UILayerManager.ui_layer_instance:
		UILayerManager.ui_layer_instance.reset_timer_colors()
	free_children(current_scene_container)
	current_level = null
	load_game_level()
	show_newton_layer()

# Controles

func reset_game():
	# Reset de variables globales (vidas, tiempo, arrays…)
	GlobalManager.reset()
	DayManager.apply_day_settings()
	AudioManager.reset_music_speed()
	
	# Cargar nivel inicial
	load_level("res://scenes/levels/PastryLevel1.tscn")
	
	# Reset de UI
	UILayerManager.init_ui_layer()
	UILayerManager.show_hud()
	
	if UILayerManager.ui_layer_instance:
		UILayerManager.ui_layer_instance.reset_timer_colors()
	
# Senales
func _on_ingredients_minigame_timeout():
	# Obtener los resultados
	var result = check_recipe()
	
	# Forzar feedback negativo si no presionaron preparar
	is_success = false
	await apply_recipe_result(result, false, false)
	show_netown_feedback()

func _on_minigame_hidden():
	if self.current_minigame and is_instance_valid(self.current_minigame):
		self.current_minigame.queue_free()
		self.current_minigame = null
	
	_cleanup_minigames()

func _on_continue_btn_pressed() -> void:
	# Esta función ya no se usa, el modal maneja el botón continuar
	pass
		
func _cleanup_minigames():
	# Liberar lo que esté dentro del overlay
	for child in minigame_overlay.get_children():
		child.queue_free()
	
	# Resetear flags globales
	GlobalManager.is_minigame_overlay_visible = false
	# Resetear también ingredientes recolectados, recetas, etc.
	GlobalManager.collected_ingredients.clear()
	GlobalManager.selected_recipe_idx = -1

func _on_level_cleared():
	GlobalManager.check_win_condition()

func _on_win():
	_prepare_final(GlobalManager.GameState.WIN)
	#load_final_screen(GlobalManager.GameState.WIN)
	
func _on_time_up():
	_prepare_final(GlobalManager.GameState.TIMEUP)
	#load_final_screen(GlobalManager.GameState.TIMEUP)

func _on_game_over():
	_prepare_final(GlobalManager.GameState.GAMEOVER)
	#load_final_screen(GlobalManager.GameState.GAMEOVER)

func _on_overlay_minigame_started():
	emit_signal("ingredients_minigame_started")

func _on_overlay_minigame_timeout():
	emit_signal("ingredients_minigame_timeout")
	_on_ingredients_minigame_timeout() # sigue llamando tu lógica actual

func _on_recipe_selected(recipe_data: Dictionary, ingredients_array: Array) -> void:
	# Cerrar el overlay y restaurar el nivel
	finish_minigame()

	# Iniciar ingredientes en el nivel principal
	if current_level and current_level.has_method("start_ingredients_on_table"):
		current_level.start_ingredients_on_table(recipe_data, ingredients_array)

		# Conectar timeout del nivel si tiene la señal
		if current_level.has_signal("ingredients_timeout") and not current_level.is_connected("ingredients_timeout", Callable(self, "_on_level_ingredients_timeout")):
			current_level.connect("ingredients_timeout", Callable(self, "_on_level_ingredients_timeout"))

func _on_level_ingredients_timeout() -> void:

	# Detener ingredientes en el nivel
	if current_level and current_level.has_method("stop_ingredients_minigame"):
		current_level.stop_ingredients_minigame()

	# Perder vida directamente (sin mostrar a Newton)
	GlobalManager.lose_life()

	# Hacer que el cliente reaccione enojado y se vaya
	# La animación de pérdida de vida se mostrará durante la salida del cliente
	get_tree().call_group("levels", "show_customer_reaction", false)

func _prepare_final(state: GlobalManager.GameState):
	pending_final_state = state
	
	# Mostrar feedback (si el overlay está visible)
	if GlobalManager.is_minigame_overlay_visible:
	#	is_success = (state == GlobalManager.GameState.WIN)
		show_netown_feedback()
	else:
		_go_to_final_screen()

func _go_to_final_screen():
	load_final_screen(pending_final_state)
	pending_final_state = null
	
func load_final_screen(state: GlobalManager.GameState):
	# 1 Ocultar Newton, no eliminar el minijuego aun
	newton_layer.visible = false
	
	var fade = ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.z_index = 999
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_layer.add_child(fade)
	
	var tween_in = create_tween()
	tween_in.tween_property(fade, "modulate:a", 1.0, 0.3)
	await tween_in.finished
	
	# Volver a windowed mientras está negro
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	
	for i in range(5):
		await get_tree().process_frame

	#if current_minigame and is_instance_valid(current_minigame):
	#	current_minigame.visible = false
	
	# 2️ Limpiar pantalla final previa
	if final_screen and is_instance_valid(final_screen):
		final_screen.queue_free()
	
	# 3️ Instanciar pantalla final
	final_screen = load("res://scenes/ui/FinalScreen.tscn").instantiate()
	overlay_layer.add_child(final_screen)
	
	var tween_out = create_tween()
	tween_out.tween_property(fade, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_SINE)
	tween_out.tween_callback(fade.queue_free)
	
	final_screen.show_final_screen(state)
		#_cleanup_minigames()
		#hide_continue_btn()

		# Restaurar Newton
		#reset_newton_ready()
		# Ocultar minijuegos
		#finish_minigame()

# ============ PANTALLA DE PAUSA ============

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):  # ESC por defecto
		if is_paused:
			resume_game()
		else:
			# Solo pausar si hay un nivel activo
			if current_level and is_instance_valid(current_level):
				pause_game()

func pause_game() -> void:
	if is_paused or pending_final_state != null:
		return

	is_paused = true
	get_tree().paused = true
	create_pause_screen()
	_sync_pause_icon()

func resume_game() -> void:
	if not is_paused:
		return

	is_paused = false
	get_tree().paused = false
	hide_pause_screen()
	_sync_pause_icon()

func _sync_pause_icon() -> void:
	var ui = UILayerManager.ui_layer_instance
	if ui and is_instance_valid(ui) and ui.has_method("sync_pause_icon"):
		ui.sync_pause_icon()

func create_pause_screen() -> void:
	if pause_screen and is_instance_valid(pause_screen):
		pause_screen.queue_free()

	pause_screen = Control.new()
	pause_screen.name = "PauseScreen"
	pause_screen.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_screen.z_index = 200

	# Fondo semi-transparente
	var bg = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.1, 0.08, 0.05, 0.85)
	pause_screen.add_child(bg)

	# Panel central
	var panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 350)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-200, -175)

	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.25, 0.2, 0.15, 0.98)
	style.corner_radius_top_left = 20
	style.corner_radius_top_right = 20
	style.corner_radius_bottom_left = 20
	style.corner_radius_bottom_right = 20
	style.border_width_top = 4
	style.border_width_bottom = 4
	style.border_width_left = 4
	style.border_width_right = 4
	style.border_color = Color(1, 0.85, 0.4)
	style.content_margin_top = 30
	style.content_margin_bottom = 30
	style.content_margin_left = 40
	style.content_margin_right = 40
	panel.add_theme_stylebox_override("panel", style)
	pause_screen.add_child(panel)

	# Contenedor vertical
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 25)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vbox)

	# Titulo
	var title = Label.new()
	title.text = _pause_label("title", "PAUSA")
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.6))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Espaciador
	var spacer = Control.new()
	spacer.custom_minimum_size = Vector2(0, 10)
	vbox.add_child(spacer)

	# Botones
	var btn_continue = create_pause_button(_pause_label("continue", "Continuar"))
	btn_continue.pressed.connect(resume_game)
	vbox.add_child(btn_continue)

	var btn_restart = create_pause_button(_pause_label("restart", "Reiniciar día"))
	btn_restart.pressed.connect(func():
		resume_game()
		_restart_current_day()
	)
	vbox.add_child(btn_restart)

	var btn_menu = create_pause_button(_pause_label("main_menu", "Menú principal"))
	btn_menu.pressed.connect(func():
		resume_game()
		load_main_menu()
	)
	vbox.add_child(btn_menu)

	overlay_layer.add_child(pause_screen)

	# Animacion de entrada
	panel.scale = Vector2(0.8, 0.8)
	panel.modulate.a = 0
	# El juego está en pausa: la animación corre en la pantalla de pausa
	# (PROCESS_MODE_ALWAYS); con create_tween() del controlador se quedaba
	# congelada y el panel nunca aparecía.
	var tween = pause_screen.create_tween()
	tween.set_parallel(true)
	tween.tween_property(panel, "scale", Vector2(1, 1), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(panel, "modulate:a", 1.0, 0.2)

# Textos de la pausa desde menu_labels.json → "pause"
func _pause_label(key: String, fallback: String) -> String:
	GlobalManager.load_texts()
	var labels: Dictionary = GlobalManager.menu_labels.get(GlobalManager.game_language, GlobalManager.menu_labels.get("es", {}))
	return String(labels.get("pause", {}).get(key, fallback))

# Reinicia el día actual desde cero (misma lógica que «Reintentar día»)
func _restart_current_day() -> void:
	if current_minigame and is_instance_valid(current_minigame):
		current_minigame.queue_free()
		current_minigame = null
	_cleanup_minigames()
	start_day(DayManager.current_day_idx)

func create_pause_button(text: String) -> Button:
	var btn = Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(250, 50)

	var style_normal = StyleBoxFlat.new()
	style_normal.bg_color = Color(0.4, 0.3, 0.2)
	style_normal.corner_radius_top_left = 10
	style_normal.corner_radius_top_right = 10
	style_normal.corner_radius_bottom_left = 10
	style_normal.corner_radius_bottom_right = 10
	style_normal.border_width_top = 2
	style_normal.border_width_bottom = 2
	style_normal.border_width_left = 2
	style_normal.border_width_right = 2
	style_normal.border_color = Color(0.6, 0.5, 0.3)
	btn.add_theme_stylebox_override("normal", style_normal)

	var style_hover = style_normal.duplicate()
	style_hover.bg_color = Color(0.5, 0.4, 0.25)
	style_hover.border_color = Color(1, 0.85, 0.4)
	btn.add_theme_stylebox_override("hover", style_hover)

	var style_pressed = style_normal.duplicate()
	style_pressed.bg_color = Color(0.3, 0.25, 0.15)
	btn.add_theme_stylebox_override("pressed", style_pressed)

	btn.add_theme_font_size_override("font_size", 22)
	btn.add_theme_color_override("font_color", Color(1, 0.95, 0.8))
	btn.add_theme_color_override("font_hover_color", Color(1, 1, 0.9))

	return btn

func hide_pause_screen() -> void:
	if pause_screen and is_instance_valid(pause_screen):
		var tween = create_tween()
		tween.tween_property(pause_screen, "modulate:a", 0.0, 0.15)
		tween.tween_callback(func():
			if pause_screen and is_instance_valid(pause_screen):
				pause_screen.queue_free()
				pause_screen = null
		)
