# res://scripts/game_manager.gd
extends Node

## Сигналы перехода состояний игры
signal battle_started(enemy: EnemyData)
signal battle_ended(victory: bool, by_vow: bool)
signal location_changed(location_id: String)
signal party_changed()

const DEFAULT_BATTLE_SCENE_PATH: String = "res://scenes/battle_sandbox.tscn"
const BATTLE_BACKGROUNDS_DIR: String = "res://assets/battle/backgrounds"
const DEFAULT_BATTLE_BACKGROUND_ID: String = "winter_forest"
const DEFAULT_BATTLE_BACKGROUND_PATH: String = "res://assets/battle/backgrounds/winter_forest.png"
const PrologueQuestStateClass = preload("res://scripts/progression/prologue_quest_state.gd")

## Сохраненная позиция игрока в мире перед битвой или при переходе между локациями
var saved_player_position: Vector2 = Vector2.ZERO
## Флаг наличия валидной сохраненной позиции (для переходов между локациями мира)
var has_saved_player_position: bool = false
## Позиция возврата игрока в деревню при выходе из любого здания (не конфликтует с возвратом из боя)
var village_return_position: Vector2 = Vector2.ZERO
## Одноразовый флаг возврата к двери здания в деревне (сбрасывается при загрузке village_location.tscn)
var has_village_return_position: bool = false
## Путь к сцене, из которой начался бой, для точного возврата (legacy-совместимость)
var saved_return_scene_path: String = ""

## Контекст новой модульной боевой сессии и возврата в оверворлд
var pending_enemy_data: EnemyData = null
var pending_enemies: Array[EnemyData] = []
var return_scene_path: String = ""
var return_player_position: Vector2 = Vector2.ZERO
var has_return_position: bool = false
var active_encounter_id: String = ""
var pending_battle_background_id: String = ""
## Реестр побежденных одноразовых энкаунтеров {encounter_id: true}
var defeated_encounters: Dictionary = {}

## Активный отряд игрока (до 4 бойцов, слот 0 закреплен за ГГ) и резерв на корабле (ship_roster)
var active_party: Array[CombatantData] = []
var party_roster: Array[CombatantData] = []
var ship_roster: Array[CombatantData] = []
var pending_party_override: Array[CombatantData] = []
var party_runtime_snapshots: Dictionary = {}

## Глобальный инвентарь отряда, каталог синергий, Старший футарк ГГ и Система Богов
var inventory: InventoryState = null
var synergy_catalog: Array[WeaponSynergyData] = []
var rune_state: RuneSystemState = null
var god_state: GodAffinityState = null

## Глобальный флаг автопрохождения QTE для рядовых боев (по умолчанию выключен)
@export var auto_qte_enabled: bool = false

## Текущая активная локация мира ("home" или "village")
var current_location_id: String = "home"
## Данные текущего противника (legacy-совместимость)
var current_enemy: EnemyData = null
## Флаг нахождения в битве
var is_in_battle: bool = false
## Флаг отплытия драккара из деревни (скрывает корабль и сопровождающего NPC на пирсе)
var is_drakkar_departed: bool = false
## Состояние квестовой цепочки Пролога («Дерево и железо Сигтуны»)
var prologue_state: PrologueQuestStateClass = PrologueQuestStateClass.new()

## Задержка после окончания/побега из боя (сек), чтобы бой не начался повторно мгновенно
@export var post_battle_grace_seconds: float = 2.5
var _post_battle_grace_until_msec: int = 0

## Пути к сценам
@export var overworld_scene_path: String = "res://scenes/battle_arena.tscn"
@export var village_scene_path: String = "res://scenes/village_location.tscn"
@export var battle_scene_path: String = DEFAULT_BATTLE_SCENE_PATH

## Инициализирует общий инвентарь, каталог синергий, Старший футарк и Систему Богов, если еще не созданы
func ensure_inventory_initialized() -> void:
	if synergy_catalog.is_empty():
		synergy_catalog = InventorySandboxFactory.create_synergy_catalog()
	if inventory == null:
		inventory = InventorySandboxFactory.create_starter_inventory()
	if rune_state == null:
		rune_state = RuneSystemState.new()
		rune_state.initialize_defaults()
	if god_state == null:
		god_state = GodAffinityState.new()
		god_state.initialize_defaults()

## Проводит полный сброс рун за 1 ед. «Золы обряда» из инвентаря (возвращает все вложенные Знаки)
func reset_runes_with_ritual_ash() -> Dictionary:
	ensure_party_initialized()
	if rune_state == null:
		return {"ok": false, "reason": "Система рун не инициализирована."}
	return rune_state.reset_all_runes_with_consumable(inventory, InventorySandboxFactory.RITUAL_ASH_ITEM_ID)

## Инициализирует отряд игрока (4 активных бойца + 2 рекрута в резерве на корабле), если отряд еще пуст
func ensure_party_initialized() -> void:
	ensure_inventory_initialized()
	if not active_party.is_empty():
		party_roster = active_party
		return
	if not party_roster.is_empty():
		active_party = party_roster
		return
	for m: CombatantData in BattleSandboxFactory.create_sandbox_active_party_data():
		if m != null:
			active_party.append(m)
	ship_roster.clear()
	for s: CombatantData in BattleSandboxFactory.create_sandbox_ship_roster_data():
		if s != null:
			ship_roster.append(s)
	party_roster = active_party

## Меняет местами рекрута из активного отряда (слоты 1..3) и рекрута с корабля (слот 0 закреплен за ГГ)
func swap_party_and_ship_member(party_idx: int, ship_idx: int) -> Dictionary:
	ensure_party_initialized()
	if party_idx <= 0:
		return {"ok": false, "reason": "Главный герой всегда остаётся лидером в слоте 1."}
	if party_idx >= active_party.size() or ship_idx < 0 or ship_idx >= ship_roster.size():
		return {"ok": false, "reason": "Некорректный слот ротации отряда."}
	var from_party: CombatantData = active_party[party_idx]
	var from_ship: CombatantData = ship_roster[ship_idx]
	if from_party != null and from_party.is_hero:
		return {"ok": false, "reason": "Главного героя нельзя отправить в резерв на корабль."}
	active_party[party_idx] = from_ship
	ship_roster[ship_idx] = from_party
	party_roster = active_party
	party_changed.emit()
	return {
		"ok": true,
		"reason": "%s вступает в отряд вместо %s." % [
			from_ship.display_name if from_ship != null else "Рекрут",
			from_party.display_name if from_party != null else "Рекрут"
		]
	}

## Переводит рекрута из активного отряда в резерв на корабль (минимум 1 ГГ остается в отряде)
func send_party_member_to_ship(party_idx: int) -> Dictionary:
	ensure_party_initialized()
	if party_idx <= 0 or party_idx >= active_party.size():
		return {"ok": false, "reason": "Главный герой не может покинуть отряд."}
	var member: CombatantData = active_party[party_idx]
	if member != null and member.is_hero:
		return {"ok": false, "reason": "Главный герой не может покинуть отряд."}
	active_party.remove_at(party_idx)
	if member != null:
		ship_roster.append(member)
	party_roster = active_party
	party_changed.emit()
	return {"ok": true, "reason": "%s отправлен в резерв на драккар." % (member.display_name if member != null else "Рекрут")}

## Добавляет рекрута с корабля в свободный слот активного отряда (если в отряде < 4 бойцов)
func add_ship_member_to_party(ship_idx: int) -> Dictionary:
	ensure_party_initialized()
	if active_party.size() >= BattleContext.MAX_PLAYER_PARTY_SIZE:
		return {"ok": false, "reason": "В активном отряде уже 4 бойца — выберите замену."}
	if ship_idx < 0 or ship_idx >= ship_roster.size():
		return {"ok": false, "reason": "Некорректный индекс резерва корабля."}
	var member: CombatantData = ship_roster[ship_idx]
	ship_roster.remove_at(ship_idx)
	if member != null:
		active_party.append(member)
	party_roster = active_party
	party_changed.emit()
	return {"ok": true, "reason": "%s присоединился к активному отряду." % (member.display_name if member != null else "Рекрут")}

## Собирает runtime-отряд игрока (до 4 бойцов) с переносом HP и Маны и сбросом Энергии/Ярости/Напряжения
func build_player_party_for_battle() -> Array[Combatant]:
	ensure_party_initialized()
	
	var use_override: bool = not pending_party_override.is_empty()
	var source_roster: Array[CombatantData] = pending_party_override if use_override else party_roster
	var party: Array[Combatant] = []
	var limit: int = mini(source_roster.size(), BattleContext.MAX_PLAYER_PARTY_SIZE)
	for i: int in range(limit):
		var member_data: CombatantData = source_roster[i]
		if member_data == null:
			continue
		var member_id: String = _resolve_member_id(member_data, i)
		
		var combatant: Combatant = Combatant.from_combatant_data(member_data, member_id, synergy_catalog)
		combatant.apply_progression_modifiers(rune_state, god_state, active_party, ship_roster.size())
		if not use_override and party_runtime_snapshots.has(member_id):
			var snap: Dictionary = party_runtime_snapshots[member_id] as Dictionary
			if snap.has("current_hp"):
				var saved_hp: int = int(snap.get("current_hp", combatant.max_hp))
				# Выживший после победы отряд приводит павших бойцов в чувство с минимум 1 HP
				combatant.current_hp = clampi(maxi(1, saved_hp), 1, combatant.max_hp)
			if bool(snap.get("has_mana", false)) and combatant.resources.has_resource(BattleTypes.ResourceType.MANA):
				var saved_mana: int = int(snap.get("current_mana", combatant.resources.get_current(BattleTypes.ResourceType.MANA)))
				combatant.resources.set_current(BattleTypes.ResourceType.MANA, saved_mana)
		
		party.append(combatant)
	
	# Гарантируем наличие хотя бы одного живого бойца перед стартом боя
	var has_alive: bool = false
	for c: Combatant in party:
		if c.is_alive():
			has_alive = true
			break
	if not has_alive and not party.is_empty():
		party[0].current_hp = maxi(1, party[0].max_hp)
	
	return party

## Полный отдых в лагере/доме: восстанавливает HP и Ману всего отряда с учетом экипировки
func rest_at_camp() -> void:
	ensure_party_initialized()
	party_runtime_snapshots.clear()
	var all_members: Array[CombatantData] = []
	all_members.append_array(active_party)
	all_members.append_array(ship_roster)
	for i: int in range(all_members.size()):
		var member_data: CombatantData = all_members[i]
		if member_data == null:
			continue
		var member_id: String = _resolve_member_id(member_data, i)
		var preview: Combatant = Combatant.from_combatant_data(member_data, member_id, synergy_catalog)
		preview.apply_progression_modifiers(rune_state, god_state, active_party, ship_roster.size())
		var true_max_hp: int = maxi(1, preview.max_hp)
		var has_mana: bool = preview.resources.has_resource(BattleTypes.ResourceType.MANA)
		var true_max_mana: int = preview.resources.get_max(BattleTypes.ResourceType.MANA)
		party_runtime_snapshots[member_id] = {
			"combatant_id": member_id,
			"current_hp": true_max_hp,
			"max_hp": true_max_hp,
			"has_mana": has_mana,
			"current_mana": true_max_mana,
			"max_mana": maxi(1, true_max_mana)
		}

## Возвращает актуальные статы, HP/Ману и активные синергии бойца с учетом экипировки для UI мира
func get_party_member_status(member_data: CombatantData) -> Dictionary:
	ensure_party_initialized()
	if member_data == null:
		return {}
	var idx: int = party_roster.find(member_data)
	if idx < 0:
		var ship_idx: int = ship_roster.find(member_data)
		idx = (10 + ship_idx) if ship_idx >= 0 else 0
	var member_id: String = _resolve_member_id(member_data, idx)
	var preview: Combatant = Combatant.from_combatant_data(member_data, member_id, synergy_catalog)
	preview.apply_progression_modifiers(rune_state, god_state, active_party, ship_roster.size())
	var cur_hp: int = preview.max_hp
	var cur_mana: int = preview.resources.get_current(BattleTypes.ResourceType.MANA)
	var has_mana: bool = preview.resources.has_resource(BattleTypes.ResourceType.MANA)
	var max_mana: int = preview.resources.get_max(BattleTypes.ResourceType.MANA)
	
	if party_runtime_snapshots.has(member_id):
		var snap: Dictionary = party_runtime_snapshots[member_id] as Dictionary
		if snap.has("current_hp"):
			cur_hp = clampi(int(snap.get("current_hp", cur_hp)), 1, preview.max_hp)
		if has_mana and bool(snap.get("has_mana", false)) and snap.has("current_mana"):
			cur_mana = clampi(int(snap.get("current_mana", cur_mana)), 0, max_mana)
	
	return {
		"combatant_id": member_id,
		"display_name": preview.display_name,
		"role_title": member_data.role_title,
		"is_hero": preview.is_hero,
		"is_viking": preview.is_viking,
		"weapon_category": member_data.weapon_category,
		"can_wear_heavy": member_data.can_wear_heavy,
		"available_hands": member_data.equipment_loadout.available_hands if member_data.equipment_loadout != null else 2,
		"gifts": member_data.gifts,
		"ancestral_rune_id": member_data.ancestral_rune_id,
		"patron_god": member_data.patron_god,
		"working_resource_name": preview.resources.get_working_display_name(),
		"working_resource_type": preview.resources.get_working_resource_type(),
		"has_flow_passive": preview.equipment_loadout != null and not preview.equipment_loadout.get_flow_threshold_items().is_empty(),
		"current_hp": cur_hp,
		"max_hp": preview.max_hp,
		"has_mana": has_mana,
		"current_mana": cur_mana,
		"max_mana": max_mana,
		"attack": preview.get_base_attack_without_rage(),
		"magic_power": preview.get_effective_magic(),
		"defense": preview.get_effective_defense(),
		"speed": preview.get_effective_speed(),
		"crit_chance": preview.get_effective_crit_chance(),
		"crit_multiplier": preview.get_effective_crit_multiplier(),
		"active_synergies": preview.active_synergies,
		"granted_weapon_skills": preview.equipment_loadout.get_granted_skills(synergy_catalog) if preview.equipment_loadout != null else [],
		"all_active_skills": preview.skills,
		"ultimate_skill_name": preview.ultimate_skill.skill_name if preview.ultimate_skill != null else "",
		"has_resonance": preview.has_resonance_active,
		"resonance_label": preview.resonance_label,
		"active_blessings": preview.active_blessing_names,
		"qte_override": preview.get_effective_qte_override()
	}

## Применяет расходник к бойцу вне боя (включая ритуальный сброс рун через «Золу обряда»)
func use_overworld_consumable(member_data: CombatantData, item: ConsumableItemData) -> Dictionary:
	ensure_party_initialized()
	if member_data == null or item == null:
		return {"ok": false, "message": "Не указан боец или расходник."}
	if not item.usable_in_overworld:
		return {"ok": false, "message": "«%s» можно применять только в бою." % item.display_name}
	if inventory == null or inventory.get_item_count(item.item_id) <= 0:
		return {"ok": false, "message": "Предмет закончился."}
	if item.is_rune_reset_item and rune_state != null:
		var reset_res: Dictionary = rune_state.reset_all_runes_with_consumable(inventory, item.item_id)
		return {"ok": bool(reset_res.get("ok", false)), "message": str(reset_res.get("reason", ""))}
	
	var status: Dictionary = get_party_member_status(member_data)
	var member_id: String = str(status.get("combatant_id", ""))
	var cur_hp: int = int(status.get("current_hp", 1))
	var max_hp_val: int = int(status.get("max_hp", 1))
	var has_mana: bool = bool(status.get("has_mana", false))
	var cur_mana: int = int(status.get("current_mana", 0))
	var max_mana_val: int = int(status.get("max_mana", 100))
	
	var healed_hp: int = 0
	if item.heal_hp > 0 and cur_hp < max_hp_val:
		var next_hp: int = mini(max_hp_val, cur_hp + item.heal_hp)
		healed_hp = next_hp - cur_hp
		cur_hp = next_hp
	
	var restored_mana: int = 0
	if item.restore_resource_amount > 0 and item.restore_resource_type == BattleTypes.ResourceType.MANA and has_mana and cur_mana < max_mana_val:
		var next_mana: int = mini(max_mana_val, cur_mana + item.restore_resource_amount)
		restored_mana = next_mana - cur_mana
		cur_mana = next_mana
	
	if healed_hp <= 0 and restored_mana <= 0:
		return {"ok": false, "message": "HP и Мана уже максимальны."}
	
	if not inventory.remove_item(item.item_id, 1):
		return {"ok": false, "message": "Не удалось списать предмет из инвентаря."}
	
	party_runtime_snapshots[member_id] = {
		"combatant_id": member_id,
		"current_hp": cur_hp,
		"max_hp": max_hp_val,
		"has_mana": has_mana,
		"current_mana": cur_mana,
		"max_mana": maxi(1, max_mana_val)
	}
	
	var parts: PackedStringArray = PackedStringArray()
	if healed_hp > 0:
		parts.append("+%d HP" % healed_hp)
	if restored_mana > 0:
		parts.append("+%d Маны" % restored_mana)
	return {"ok": true, "message": "Использовано «%s»: %s." % [item.display_name, ", ".join(parts)]}

func _resolve_member_id(member_data: CombatantData, index: int) -> String:
	var member_id: String = member_data.combatant_id.strip_edges() if member_data != null else ""
	if member_id.is_empty():
		member_id = "hero_%d" % (index + 1)
	return member_id

## Сбрасывает сохраненную позицию игрока после восстановления
func clear_saved_player_position() -> void:
	has_saved_player_position = false
	saved_player_position = Vector2.ZERO
	has_return_position = false
	return_player_position = Vector2.ZERO

## Извлекает позицию возврата из боя и сбрасывает флаги
func consume_return_position() -> Dictionary:
	var result: Dictionary = {
		"valid": has_return_position,
		"position": return_player_position
	}
	has_return_position = false
	return_player_position = Vector2.ZERO
	has_saved_player_position = false
	saved_player_position = Vector2.ZERO
	return result

## Извлекает одноразовую позицию возврата в деревню перед дверью здания и сбрасывает флаг
func consume_village_return_position() -> Dictionary:
	var result: Dictionary = {
		"valid": has_village_return_position,
		"position": village_return_position
	}
	has_village_return_position = false
	village_return_position = Vector2.ZERO
	return result

## Проверяет, побежден ли ранее одноразовый энкаунтер с указанным ключом
func is_encounter_defeated(encounter_id: String) -> bool:
	var key: String = encounter_id.strip_edges()
	if key.is_empty():
		return false
	return bool(defeated_encounters.get(key, false))

## Сбрасывает состояние отплытия драккара (для новой игры или повторного теста в деревне)
func reset_voyage_state() -> void:
	is_drakkar_departed = false

## Экипирует Рагнару отцовское копьё и круглый щит (Поток ENERGY, Выпад и Скьяльдборг)
func equip_ragnar_prologue_patrol_kit() -> void:
	ensure_party_initialized()
	if active_party.is_empty() or active_party[0] == null:
		return
	var hero: CombatantData = active_party[0]
	if hero.display_name.strip_edges().is_empty() or hero.display_name == "Главный герой":
		hero.display_name = "Рагнар"
	hero.default_flow_mode = BattleTypes.ResourceType.ENERGY
	if hero.equipment_loadout == null:
		hero.equipment_loadout = EquipmentLoadout.new()
	hero.equipment_loadout.available_hands = 2
	hero.equipment_loadout.equip_into_slot(InventoryTypes.SLOT_LEFT_HAND, WeaponCatalogFactory.create_fathers_spear())
	hero.equipment_loadout.equip_into_slot(InventoryTypes.SLOT_RIGHT_HAND, WeaponCatalogFactory.create_fathers_round_shield())
	party_changed.emit()

## Собирает отряд 2 на 2 для засады Пролога (Рагнар + Купец Ульман)
func build_prologue_ambush_party() -> Array[CombatantData]:
	equip_ragnar_prologue_patrol_kit()
	var list: Array[CombatantData] = []
	if not active_party.is_empty() and active_party[0] != null:
		list.append(active_party[0])
	list.append(PrologueQuestStateClass.create_prologue_ulman_ally())
	return list

## Полностью сбрасывает пролог и переносит игрока к пробуждению в доме героя
func reset_prologue_for_replay() -> void:
	if prologue_state != null:
		prologue_state.reset()
	is_drakkar_departed = false
	defeated_encounters.erase(PrologueQuestStateClass.AMBUSH_ENCOUNTER_ID)
	pending_party_override.clear()
	pending_enemy_data = null
	pending_enemies.clear()
	active_encounter_id = ""
	pending_battle_background_id = ""
	inventory = InventorySandboxFactory.create_starter_inventory()
	rest_at_camp()
	has_village_return_position = false
	village_return_position = Vector2.ZERO
	has_return_position = false
	return_player_position = Vector2.ZERO
	has_saved_player_position = false
	saved_player_position = Vector2.ZERO
	return_scene_path = ""
	saved_return_scene_path = ""
	current_location_id = "home"
	location_changed.emit(current_location_id)
	call_deferred("_switch_to_home_scene")

## Проверяет, ожидают ли в GameManager данные для старта боя из оверворлда
func has_pending_battle() -> bool:
	return pending_enemy_data != null or not pending_enemies.is_empty()

## Возвращает список врагов, ожидающих старта боя
func get_pending_enemies() -> Array[EnemyData]:
	var result: Array[EnemyData] = []
	for e: EnemyData in pending_enemies:
		if e != null:
			result.append(e)
	if result.is_empty() and pending_enemy_data != null:
		result.append(pending_enemy_data)
	return result

## Проверяет, активен ли защитный интервал после завершения/побега из боя
func is_in_post_battle_grace() -> bool:
	return Time.get_ticks_msec() < _post_battle_grace_until_msec

## Устанавливает текущую локацию мира и уведомляет слушателей
func set_current_location(location_id: String) -> void:
	var clean_id: String = location_id.strip_edges().to_lower()
	if clean_id.is_empty():
		return
	if current_location_id == clean_id:
		return
	current_location_id = clean_id
	location_changed.emit(current_location_id)

## Разрешает путь к фону боевой арены (приоритет: явный аргумент -> триггер -> локация -> winter_forest)
func resolve_battle_background_path(explicit_bg_id: String = "") -> String:
	var chosen_id: String = explicit_bg_id.strip_edges()
	if chosen_id.is_empty():
		chosen_id = pending_battle_background_id.strip_edges()
	if chosen_id.is_empty():
		chosen_id = current_location_id.strip_edges()
	if chosen_id.is_empty():
		chosen_id = DEFAULT_BATTLE_BACKGROUND_ID
	
	var candidates: Array[String] = []
	if chosen_id.begins_with("res://"):
		candidates.append(chosen_id)
	else:
		var lower_id: String = chosen_id.to_lower()
		candidates.append("%s/%s.png" % [BATTLE_BACKGROUNDS_DIR, lower_id])
		candidates.append("%s/%s.jpg" % [BATTLE_BACKGROUNDS_DIR, lower_id])
	
	for path: String in candidates:
		if ResourceLoader.exists(path) or FileAccess.file_exists(ProjectSettings.globalize_path(path)):
			return path
	
	return DEFAULT_BATTLE_BACKGROUND_PATH

## Запуск битвы из оверворлда: сохраняет врага, сцену возврата, позицию, ID триггера и фон арены
func start_battle(
	enemy_data: EnemyData,
	return_scene: String,
	player_pos: Vector2,
	encounter_id: String = "",
	target_battle_scene: String = DEFAULT_BATTLE_SCENE_PATH,
	battle_background_id: String = ""
) -> void:
	if is_in_battle:
		return
	
	is_in_battle = true
	
	var resolved_return: String = return_scene.strip_edges()
	if resolved_return.is_empty():
		var current_scene: Node = get_tree().current_scene
		if current_scene != null and not current_scene.scene_file_path.is_empty():
			resolved_return = current_scene.scene_file_path
	
	return_scene_path = resolved_return
	saved_return_scene_path = resolved_return
	
	return_player_position = player_pos
	has_return_position = true
	saved_player_position = player_pos
	has_saved_player_position = true
	active_encounter_id = encounter_id.strip_edges()
	pending_battle_background_id = battle_background_id.strip_edges().to_lower()
	
	var enemy_copy: EnemyData = enemy_data.clone() if enemy_data != null else BattleSandboxFactory.create_young_dragon()
	pending_enemy_data = enemy_copy
	pending_enemies.clear()
	pending_enemies.append(enemy_copy)
	current_enemy = enemy_copy
	
	battle_started.emit(pending_enemy_data)
	
	var resolved_battle_scene: String = target_battle_scene.strip_edges()
	if resolved_battle_scene.is_empty():
		resolved_battle_scene = battle_scene_path if not battle_scene_path.is_empty() else DEFAULT_BATTLE_SCENE_PATH
	call_deferred("_switch_to_battle_scene", resolved_battle_scene)

## Запуск сюжетного/группового боя с несколькими врагами и кастомным отрядом (например, 2 на 2 в Прологе)
func start_custom_battle(
	enemies: Array[EnemyData],
	custom_party: Array[CombatantData],
	return_scene: String,
	player_pos: Vector2,
	encounter_id: String = "",
	target_battle_scene: String = DEFAULT_BATTLE_SCENE_PATH,
	battle_background_id: String = ""
) -> void:
	if is_in_battle:
		return
	is_in_battle = true
	
	var resolved_return: String = return_scene.strip_edges()
	if resolved_return.is_empty():
		var current_scene: Node = get_tree().current_scene
		if current_scene != null and not current_scene.scene_file_path.is_empty():
			resolved_return = current_scene.scene_file_path
	
	return_scene_path = resolved_return
	saved_return_scene_path = resolved_return
	return_player_position = player_pos
	has_return_position = true
	saved_player_position = player_pos
	has_saved_player_position = true
	active_encounter_id = encounter_id.strip_edges()
	pending_battle_background_id = battle_background_id.strip_edges().to_lower()
	
	pending_party_override.clear()
	for member: CombatantData in custom_party:
		if member != null:
			pending_party_override.append(member)
	
	pending_enemies.clear()
	for e: EnemyData in enemies:
		if e == null:
			continue
		var enemy_copy: EnemyData = e.clone()
		enemy_copy.current_hp = clampi(e.current_hp, 1, maxi(1, enemy_copy.max_hp))
		pending_enemies.append(enemy_copy)
	if pending_enemies.is_empty():
		pending_enemies.append(BattleSandboxFactory.create_young_dragon())
	
	pending_enemy_data = pending_enemies[0]
	current_enemy = pending_enemy_data
	battle_started.emit(pending_enemy_data)
	
	var resolved_battle_scene: String = target_battle_scene.strip_edges()
	if resolved_battle_scene.is_empty():
		resolved_battle_scene = battle_scene_path if not battle_scene_path.is_empty() else DEFAULT_BATTLE_SCENE_PATH
	call_deferred("_switch_to_battle_scene", resolved_battle_scene)

## Завершение боя из новой боевой системы (обновляет HP/Ману отряда, отмечает триггер и возвращает в мир)
func finish_battle(outcome: String, party_snapshot: Array[Dictionary]) -> void:
	var normalized: String = outcome.strip_edges().to_lower()
	var is_vow: bool = normalized == "vow" or normalized == "pacified"
	var is_victory: bool = normalized == "victory" or is_vow
	var is_defeat: bool = normalized == "defeat"
	var completed_encounter_id: String = active_encounter_id
	var used_custom_party: bool = not pending_party_override.is_empty()
	
	is_in_battle = false
	_post_battle_grace_until_msec = Time.get_ticks_msec() + roundi(post_battle_grace_seconds * 1000.0)
	
	if is_victory and not completed_encounter_id.is_empty():
		defeated_encounters[completed_encounter_id] = true
	
	if is_defeat:
		if party_snapshot.is_empty() or used_custom_party:
			rest_at_camp()
		else:
			_apply_party_snapshots(party_snapshot, true)
	elif not party_snapshot.is_empty() and not used_custom_party:
		_apply_party_snapshots(party_snapshot, false)
	
	if is_victory and completed_encounter_id == PrologueQuestStateClass.AMBUSH_ENCOUNTER_ID and prologue_state != null:
		prologue_state.on_ambush_victory()
		is_drakkar_departed = false
	
	pending_party_override.clear()
	pending_enemy_data = null
	pending_enemies.clear()
	current_enemy = null
	active_encounter_id = ""
	pending_battle_background_id = ""
	
	battle_ended.emit(is_victory, is_vow)
	
	if not return_scene_path.is_empty() or not saved_return_scene_path.is_empty():
		call_deferred("_transition_to_overworld")

## Совместимый метод возврата в открытый мир (для старой арены и прямого вызова)
func return_to_overworld(victory: bool, by_vow: bool) -> void:
	is_in_battle = false
	_post_battle_grace_until_msec = Time.get_ticks_msec() + roundi(post_battle_grace_seconds * 1000.0)
	var completed_encounter_id: String = active_encounter_id
	if victory and not completed_encounter_id.is_empty():
		defeated_encounters[completed_encounter_id] = true
	if victory and completed_encounter_id == PrologueQuestStateClass.AMBUSH_ENCOUNTER_ID and prologue_state != null:
		prologue_state.on_ambush_victory()
		is_drakkar_departed = false
	pending_party_override.clear()
	pending_enemy_data = null
	pending_enemies.clear()
	current_enemy = null
	active_encounter_id = ""
	pending_battle_background_id = ""
	battle_ended.emit(victory, by_vow)
	
	call_deferred("_transition_to_overworld")

func _apply_party_snapshots(party_snapshot: Array[Dictionary], restore_base_hp: bool) -> void:
	ensure_party_initialized()
	for snap: Dictionary in party_snapshot:
		var cid: String = str(snap.get("combatant_id", "")).strip_edges()
		if cid.is_empty():
			continue
		var max_hp_val: int = maxi(1, int(snap.get("max_hp", 100)))
		var raw_hp: int = int(snap.get("current_hp", max_hp_val))
		var cur_hp_val: int = max_hp_val if restore_base_hp else clampi(maxi(1, raw_hp), 1, max_hp_val)
		var has_mana: bool = bool(snap.get("has_mana", false))
		var max_mana_val: int = maxi(1, int(snap.get("max_mana", 100)))
		var cur_mana_val: int = clampi(int(snap.get("current_mana", max_mana_val)), 0, max_mana_val)
		party_runtime_snapshots[cid] = {
			"combatant_id": cid,
			"current_hp": cur_hp_val,
			"max_hp": max_hp_val,
			"has_mana": has_mana,
			"current_mana": cur_mana_val,
			"max_mana": max_mana_val
		}

func _switch_to_battle_scene(target_scene_path: String) -> void:
	if not target_scene_path.is_empty() and ResourceLoader.exists(target_scene_path):
		var err: Error = get_tree().change_scene_to_file(target_scene_path)
		if err == OK:
			return
		push_warning("GameManager: не удалось переключить сцену боя %s (код %d)" % [target_scene_path, int(err)])
	
	if not battle_scene_path.is_empty() and battle_scene_path != target_scene_path and ResourceLoader.exists(battle_scene_path):
		get_tree().change_scene_to_file(battle_scene_path)
		return
	
	# Запасной программный фолбэк, если сцена боя не найдена
	var battle_script: GDScript = load("res://scripts/battle_scene.gd") as GDScript
	if battle_script == null:
		push_error("GameManager: не удалось загрузить запасной скрипт battle_scene.gd")
		is_in_battle = false
		return
	var battle_node: Node = battle_script.new() as Node
	if battle_node == null:
		is_in_battle = false
		return
	battle_node.call("init_battle", current_enemy, saved_player_position)
	
	var current: Node = get_tree().current_scene
	if current != null:
		current.queue_free()
	
	get_tree().root.add_child(battle_node)
	get_tree().current_scene = battle_node

## Универсальный вход в здание из деревни с запоминанием точки возврата к его двери
func enter_building(interior_scene_path: String, return_village_pos: Vector2) -> void:
	var target_path: String = interior_scene_path.strip_edges()
	if target_path.is_empty():
		push_warning("GameManager.enter_building: не указан путь к сцене интерьера.")
		return
	village_return_position = return_village_pos
	has_village_return_position = true
	has_return_position = false
	return_player_position = Vector2.ZERO
	return_scene_path = ""
	saved_return_scene_path = ""
	has_saved_player_position = false
	saved_player_position = Vector2.ZERO
	call_deferred("_switch_to_scene_path", target_path)

## Универсальный выход из здания обратно в деревню (к сохранённой двери здания)
func exit_building(target_village_scene_path: String = "res://scenes/village_location.tscn") -> void:
	var resolved_path: String = target_village_scene_path.strip_edges()
	if resolved_path.is_empty():
		resolved_path = village_scene_path
	current_location_id = "village"
	has_return_position = false
	return_player_position = Vector2.ZERO
	return_scene_path = ""
	saved_return_scene_path = ""
	location_changed.emit(current_location_id)
	call_deferred("_switch_to_village_scene_path", resolved_path)

## Переход в локацию Деревня (совместимый метод)
func transition_to_village(spawn_pos: Vector2 = Vector2(340.0, 356.0)) -> void:
	current_location_id = "village"
	village_return_position = spawn_pos
	has_village_return_position = true
	saved_player_position = spawn_pos
	has_saved_player_position = true
	has_return_position = false
	return_player_position = Vector2.ZERO
	return_scene_path = ""
	saved_return_scene_path = ""
	location_changed.emit(current_location_id)
	call_deferred("_switch_to_village_scene")

## Возврат в стартовую локацию (Дом героя, совместимый метод)
func transition_to_home(spawn_pos: Vector2 = Vector2(640.0, 265.0)) -> void:
	current_location_id = "home"
	village_return_position = Vector2(340.0, 356.0)
	has_village_return_position = true
	saved_player_position = spawn_pos
	has_saved_player_position = true
	has_return_position = false
	return_player_position = Vector2.ZERO
	return_scene_path = ""
	saved_return_scene_path = ""
	location_changed.emit(current_location_id)
	call_deferred("_switch_to_home_scene")

func _switch_to_scene_path(target_path: String) -> void:
	if ResourceLoader.exists(target_path):
		var err: Error = get_tree().change_scene_to_file(target_path)
		if err != OK:
			push_error("GameManager: ошибка переключения на сцену %s (код %d)" % [target_path, int(err)])
	else:
		push_error("GameManager: сцена не найдена по пути: " + target_path)

func _switch_to_village_scene_path(target_path: String) -> void:
	if ResourceLoader.exists(target_path):
		get_tree().change_scene_to_file(target_path)
		return
	_switch_to_village_scene()

func _switch_to_village_scene() -> void:
	if ResourceLoader.exists(village_scene_path):
		get_tree().change_scene_to_file(village_scene_path)
		return
	
	var village_script: GDScript = load("res://scripts/village_location.gd") as GDScript
	if village_script == null:
		push_error("GameManager: не удалось загрузить запасной скрипт village_location.gd")
		return
	var village_node: Node = village_script.new() as Node
	if village_node == null:
		return
	var current: Node = get_tree().current_scene
	if current != null:
		current.queue_free()
	
	get_tree().root.add_child(village_node)
	get_tree().current_scene = village_node

func _switch_to_home_scene() -> void:
	if ResourceLoader.exists(overworld_scene_path):
		get_tree().change_scene_to_file(overworld_scene_path)
	else:
		push_error("Сцена дома не найдена по пути: " + overworld_scene_path)

func _transition_to_overworld() -> void:
	var target_scene_path: String = return_scene_path.strip_edges()
	if target_scene_path.is_empty():
		target_scene_path = saved_return_scene_path.strip_edges()
	return_scene_path = ""
	saved_return_scene_path = ""
	
	if not target_scene_path.is_empty() and ResourceLoader.exists(target_scene_path):
		get_tree().change_scene_to_file(target_scene_path)
		return
	
	if current_location_id == "village":
		_switch_to_village_scene()
	else:
		_switch_to_home_scene()
