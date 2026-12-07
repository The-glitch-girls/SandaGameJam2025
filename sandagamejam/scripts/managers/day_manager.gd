# DayManager.gd
# Días de la cafetería: lee la configuración de res://i18n/days.json
# y guarda el progreso del jugador en user://progress.cfg.
# Para agregar un día nuevo basta con añadir una entrada en days.json.
extends Node

const DAYS_PATH := "res://i18n/days.json"
const PROGRESS_PATH := "user://progress.cfg"
const LABELS_PATH := "res://i18n/menu_labels.json"
const UPGRADES_PATH := "res://i18n/upgrades.json"

signal tips_changed(total: int)

var days: Array = []
var character_rules: Dictionary = {}
var double_order_text: Dictionary = {}
var current_day_idx: int = 0
var unlocked_days: int = 1
var best_scores: Dictionary = {}
var _menu_labels: Dictionary = {}

# Propinas y mejoras (tienda entre días)
var coins: int = 0
var tips_today: int = 0
var upgrade_levels: Dictionary = {}
var upgrades: Array = []
var tip_rules: Dictionary = {}
# Día que abre el botón principal de la tienda (-1 = solo elegir día)
var shop_next_day: int = -1

func _ready() -> void:
	load_days()
	load_upgrades()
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
	var extra := int(upgrade_effect("extra_lives"))
	GlobalManager.max_lives = int(day.get("max_lives", GameController.MAX_LIVES)) + extra
	GlobalManager.lives = int(day.get("lives", GlobalManager.max_lives - extra)) + extra
	tips_today = 0
	GlobalManager.time_left = float(day.get("time", GameController.TIME_LEFT))
	GlobalManager.ingredientes_array_size = int(day.get("ingredients_pool_size", GameController.ING_ARR_SIZE))

# Arma la cola de clientes del día repitiendo los personajes cuando hay
# más clientes que combinaciones (sin repetir el mismo dos veces seguidas).
func build_customer_queue(combinations: Array) -> Array:
	var day := get_day()
	var count := int(day.get("customers", combinations.size()))
	var boss: Dictionary = day.get("boss", {})
	if not boss.is_empty():
		count -= 1  # la jefa es la última clienta del día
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

	if not boss.is_empty():
		var boss_customer := _build_boss(boss, combinations)
		if not boss_customer.is_empty():
			# Que la jefa no llegue justo después de su versión normal
			var boss_char: String = boss_customer["character_id"]
			if queue.size() > 1 and queue[-1]["character_id"] == boss_char:
				for i in range(queue.size() - 2, -1, -1):
					if queue[i]["character_id"] != boss_char:
						var tmp = queue[i]
						queue[i] = queue[-1]
						queue[-1] = tmp
						break
			queue.append(boss_customer)
	return queue

# La jefa: un personaje existente, más grande y recoloreado, que pide su
# receta y después las de recipe_chain, una tras otra.
func _build_boss(boss: Dictionary, combinations: Array) -> Dictionary:
	for combo in combinations:
		if combo.get("character_id", "") == boss.get("character_id", ""):
			var customer: Dictionary = combo.duplicate(true)
			customer["boss"] = true
			customer["texts"] = boss.get("texts", customer["texts"]).duplicate()
			customer["boss_name"] = boss.get("name", {})
			customer["recipe_chain"] = boss.get("recipe_chain", []).duplicate()
			customer["portions"] = 1 + customer["recipe_chain"].size()
			customer["boss_scale"] = float(boss.get("scale", 1.0))
			customer["boss_tint"] = String(boss.get("tint", "#ffffff"))
			customer["boss_hue_shift"] = float(boss.get("hue_shift", 0.0))
			customer["boss_patience_mult"] = float(boss.get("patience_mult", 1.0))
			return customer
	push_error("No existe el personaje de la jefa: %s" % boss.get("character_id", ""))
	return {}

# Movimiento de un ingrediente: el del día, o uno al azar si es "mix"
func pick_movement() -> String:
	var movement: String = get_value("movement", "conveyor")
	if movement != "mix":
		return movement
	var options: Array = get_value("movements", ["conveyor"])
	return String(options[randi() % options.size()])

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
	patience *= 1.0 + upgrade_effect("patience_mult")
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
	cfg.set_value("progress", "coins", coins)
	cfg.set_value("progress", "upgrades", upgrade_levels)
	cfg.save(PROGRESS_PATH)

func load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PROGRESS_PATH) != OK:
		return
	unlocked_days = clamp(int(cfg.get_value("progress", "unlocked_days", 1)), 1, max(days.size(), 1))
	best_scores = cfg.get_value("progress", "best_scores", {})
	coins = int(cfg.get_value("progress", "coins", 0))
	upgrade_levels = cfg.get_value("progress", "upgrades", {})

# ============ PROPINAS Y TIENDA ============

func load_upgrades() -> void:
	var data = FileHelper.read_data_from_file(UPGRADES_PATH)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("upgrades.json no se pudo leer")
		return
	upgrades = data.get("upgrades", [])
	tip_rules = data.get("tips", {})

# Propina de un cliente atendido: la del día por cada porción, y un extra
# si lo atendiste rápido (antes de fast_seconds de espera).
func earn_tip(wait_seconds: float, portions: int) -> Dictionary:
	var base: int = int(get_value("tip", 0)) * maxi(portions, 1)
	var fast: bool = wait_seconds <= float(tip_rules.get("fast_seconds", 12))
	var amount: int = base
	if fast:
		amount += int(round(base * float(tip_rules.get("fast_bonus", 0.5))))
	add_coins(amount)
	tips_today += amount
	return {"amount": amount, "fast": fast}

func add_coins(amount: int) -> void:
	coins = maxi(0, coins + amount)
	tips_changed.emit(coins)
	save_progress()

func get_upgrade(id: String) -> Dictionary:
	for u in upgrades:
		if u.get("id", "") == id:
			return u
	return {}

func upgrade_level(id: String) -> int:
	return int(upgrade_levels.get(id, 0))

# Costo del siguiente nivel (-1 si ya está al máximo)
func upgrade_cost(id: String) -> int:
	var u := get_upgrade(id)
	var lvl := upgrade_level(id)
	var costs: Array = u.get("costs", [])
	if u.is_empty() or lvl >= int(u.get("max_level", costs.size())) or lvl >= costs.size():
		return -1
	return int(costs[lvl])

func buy_upgrade(id: String) -> bool:
	var cost := upgrade_cost(id)
	if cost < 0 or coins < cost:
		return false
	upgrade_levels[id] = upgrade_level(id) + 1
	add_coins(-cost)
	return true

# Suma del efecto de todas las mejoras compradas (nivel × valor)
func upgrade_effect(key: String) -> float:
	var total := 0.0
	for u in upgrades:
		var effect: Dictionary = u.get("effect", {})
		if effect.has(key):
			total += float(effect[key]) * upgrade_level(u.get("id", ""))
	return total
