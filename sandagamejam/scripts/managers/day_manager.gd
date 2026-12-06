# DayManager.gd
# Días de la cafetería: lee la configuración de res://i18n/days.json
# y guarda el progreso del jugador en user://progress.cfg.
# Para agregar un día nuevo basta con añadir una entrada en days.json.
extends Node

const DAYS_PATH := "res://i18n/days.json"
const PROGRESS_PATH := "user://progress.cfg"
const LABELS_PATH := "res://i18n/menu_labels.json"

var days: Array = []
var character_rules: Dictionary = {}
var double_order_text: Dictionary = {}
var current_day_idx: int = 0
var unlocked_days: int = 1
var best_scores: Dictionary = {}
var _menu_labels: Dictionary = {}

func _ready() -> void:
	load_days()
	load_progress()

func load_days() -> void:
	var data = FileHelper.read_data_from_file(DAYS_PATH)
	if typeof(data) != TYPE_DICTIONARY or not data.has("days"):
		push_error("days.json no tiene la sección 'days'")
		return
	days = data["days"]
	character_rules = data.get("character_rules", {})
	double_order_text = data.get("double_order_text", {})

func day_count() -> int:
	return days.size()

func get_day(idx: int = -1) -> Dictionary:
	if idx < 0:
		idx = current_day_idx
	if idx < 0 or idx >= days.size():
		return {}
	return days[idx]

func get_value(key: String, default_value: Variant = null) -> Variant:
	return get_day().get(key, default_value)

func get_text(day: Dictionary, key: String) -> String:
	var texts: Dictionary = day.get(key, {})
	return String(texts.get(GlobalManager.game_language, texts.get("es", "")))

# Textos de la interfaz de días (menu_labels.json → "days")
func label(key: String) -> String:
	if _menu_labels.is_empty():
		var data = FileHelper.read_data_from_file(LABELS_PATH)
		if typeof(data) == TYPE_DICTIONARY:
			_menu_labels = data
	var lang_labels: Dictionary = _menu_labels.get(GlobalManager.game_language, _menu_labels.get("es", {}))
	var day_labels: Dictionary = lang_labels.get("days", {})
	return String(day_labels.get(key, key))

# "Día 3 · Ventarrón"
func get_full_title(idx: int = -1) -> String:
	if idx < 0:
		idx = current_day_idx
	return "%s %d · %s" % [label("day"), idx + 1, get_text(get_day(idx), "title")]

func is_last_day() -> bool:
	return current_day_idx >= days.size() - 1

func is_unlocked(idx: int) -> bool:
	return idx < unlocked_days

# ============ CONFIGURACIÓN DEL DÍA ============

# Aplica vidas, tiempo y cantidad de ingredientes del día actual
func apply_day_settings() -> void:
	var day := get_day()
	if day.is_empty():
		return
	GlobalManager.max_lives = int(day.get("max_lives", GameController.MAX_LIVES))
	GlobalManager.lives = int(day.get("lives", GlobalManager.max_lives))
	GlobalManager.time_left = float(day.get("time", GameController.TIME_LEFT))
	GlobalManager.ingredientes_array_size = int(day.get("ingredients_pool_size", GameController.ING_ARR_SIZE))

# Arma la cola de clientes del día repitiendo los personajes cuando hay
# más clientes que combinaciones (sin repetir el mismo dos veces seguidas).
func build_customer_queue(combinations: Array) -> Array:
	var day := get_day()
	var count := int(day.get("customers", combinations.size()))
	var visit_texts: Dictionary = day.get("visit_texts", {})
	var queue: Array = []
	var seen: Dictionary = {}
	if combinations.is_empty():
		return queue

	while queue.size() < count:
		var round_combos := combinations.duplicate()
		round_combos.shuffle()
		if not queue.is_empty() and round_combos.size() > 1 \
				and round_combos[0]["character_id"] == queue[-1]["character_id"]:
			round_combos.append(round_combos.pop_front())
		for combo in round_combos:
			if queue.size() >= count:
				break
			var customer: Dictionary = combo.duplicate(true)
			var char_id: String = customer["character_id"]
			# La primera visita del día usa la frase propia del día
			if visit_texts.has(char_id) and not seen.has(char_id):
				customer["texts"] = visit_texts[char_id].duplicate()
			seen[char_id] = true
			customer["portions"] = 1
			queue.append(customer)

	# Pedidos dobles: algunos clientes piden otra porción para llevar
	var doubles: int = min(int(day.get("double_orders", 0)), queue.size())
	var idxs := range(queue.size())
	idxs.shuffle()
	for i in range(doubles):
		var customer: Dictionary = queue[idxs[i]]
		customer["portions"] = 2
		for lang in customer["texts"].keys():
			customer["texts"][lang] += " " + String(double_order_text.get(lang, ""))
	return queue

# Ingredientes que pasan por la mesa: los de la receta + objetos falsos
# del día (+ manías del cliente) + gravitacionales si perdiste vidas
func build_ingredient_loop(base: Array, base_len: int) -> Array:
	var result: Array = base.duplicate()
	var fake_count := int(get_value("fake_count", 2))
	var character_id: String = GlobalManager.current_customer.get("character_id", "")
	fake_count += int(get_rule(character_id, "extra_fakes", 0))
	_add_random_ingredients(result, GlobalManager.fake_ingredients, fake_count)

	if GlobalManager.lives < GlobalManager.max_lives:
		_add_random_ingredients(result, GlobalManager.gravitational_ingredients, 2)

	while result.size() < base_len and base.size() > 0:
		result.append(base[randi() % base.size()])

	result.shuffle()
	return result

func _add_random_ingredients(result: Array, source_array: Array, count: int) -> void:
	if source_array.size() == 0:
		return
	for i in range(count):
		var ing = source_array[randi() % source_array.size()]
		result.append(ing.id)

# ============ REGLAS POR PERSONAJE ============

func rules_active() -> bool:
	return bool(get_value("character_rules", false))

func get_rule(character_id: String, key: String, default_value: Variant) -> Variant:
	if not rules_active():
		return default_value
	var rule: Dictionary = character_rules.get(character_id, {})
	return rule.get(key, default_value)

func get_rule_texts() -> Array:
	var result: Array = []
	if not rules_active():
		return result
	for char_id in character_rules.keys():
		var texts: Dictionary = character_rules[char_id].get("text", {})
		result.append(String(texts.get(GlobalManager.game_language, texts.get("es", ""))))
	return result

# Segundos que espera el cliente antes de irse (0 = sin límite)
func get_patience(character_id: String) -> float:
	var patience := float(get_value("patience", 0))
	if patience <= 0:
		return 0.0
	return patience * float(get_rule(character_id, "patience_mult", 1.0))

# ============ PROGRESO ============

func complete_current_day(score: int) -> void:
	var day := get_day()
	if day.is_empty():
		return
	var id: String = day["id"]
	best_scores[id] = max(int(best_scores.get(id, 0)), score)
	unlocked_days = clamp(max(unlocked_days, current_day_idx + 2), 1, days.size())
	save_progress()

func get_best_score(idx: int) -> int:
	var day := get_day(idx)
	if day.is_empty():
		return 0
	return int(best_scores.get(day["id"], 0))

func is_completed(idx: int) -> bool:
	var day := get_day(idx)
	return not day.is_empty() and best_scores.has(day["id"])

func save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "unlocked_days", unlocked_days)
	cfg.set_value("progress", "best_scores", best_scores)
	cfg.save(PROGRESS_PATH)

func load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PROGRESS_PATH) != OK:
		return
	unlocked_days = clamp(int(cfg.get_value("progress", "unlocked_days", 1)), 1, max(days.size(), 1))
	best_scores = cfg.get_value("progress", "best_scores", {})
