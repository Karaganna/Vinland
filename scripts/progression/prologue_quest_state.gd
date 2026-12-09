# res://scripts/progression/prologue_quest_state.gd
class_name PrologueQuestState
extends RefCounted

## Сигнал смены этапа пролога («Дерево и железо Сигтуны»)
signal stage_changed(new_stage: int)

enum Stage {
	WAKE_UP_HOME = 0,
	TALK_TO_INGVAR = 1,
	WORK_AT_EINUR = 2,
	REPORT_TO_JARL = 3,
	PICKUP_WEAPONS_AND_MEET_ULMAN = 4,
	NIGHT_FOREST_AMBUSH = 5,
	READY_TO_DEPART = 6,
	COMPLETED = 7
}

const AMBUSH_ENCOUNTER_ID: String = "prologue_night_ambush"

const ITEM_WORK_CLOTHES: String = "prologue_work_clothes"
const ITEM_BREAD: String = "prologue_bread"
const ITEM_DRIED_FISH: String = "prologue_dried_fish"
const ITEM_SMOKED_MEAT: String = "prologue_smoked_meat"
const ITEM_GREAT_SERPENT_MODEL: String = "prologue_great_serpent_model"

var stage: Stage = Stage.WAKE_UP_HOME
var has_seen_home_intro: bool = false
var has_collected_clothes: bool = false
var has_collected_table_supplies: bool = false
var has_collected_home_supplies: bool = false
var talked_ingvar: bool = false
var talked_cart_merchant: bool = false
var talked_olaf: bool = false
var carpentry_done: bool = false
var jarl_briefing_done: bool = false
var weapons_equipped_for_patrol: bool = false
var wolves_baited: bool = false
var ambush_defeated: bool = false

## Сбрасывает весь прогресс пролога в начальное состояние (утро в доме Рагнара)
func reset() -> void:
	stage = Stage.WAKE_UP_HOME
	has_seen_home_intro = false
	has_collected_clothes = false
	has_collected_table_supplies = false
	has_collected_home_supplies = false
	talked_ingvar = false
	talked_cart_merchant = false
	talked_olaf = false
	carpentry_done = false
	jarl_briefing_done = false
	weapons_equipped_for_patrol = false
	wolves_baited = false
	ambush_defeated = false
	stage_changed.emit(int(stage))

## Переводит пролог на указанный этап и уведомляет HUD
func set_stage(next_stage: Stage) -> void:
	stage = next_stage
	stage_changed.emit(int(stage))

func is_prologue_active() -> bool:
	return stage != Stage.COMPLETED

func is_evening_or_night() -> bool:
	return (
		stage == Stage.REPORT_TO_JARL
		or stage == Stage.PICKUP_WEAPONS_AND_MEET_ULMAN
		or stage == Stage.NIGHT_FOREST_AMBUSH
	)

func is_dawn() -> bool:
	return stage == Stage.READY_TO_DEPART

func mark_clothes_collected() -> void:
	has_collected_clothes = true
	_sync_home_supplies_completion()

func mark_table_supplies_collected() -> void:
	has_collected_table_supplies = true
	_sync_home_supplies_completion()

func _sync_home_supplies_completion() -> void:
	has_collected_home_supplies = has_collected_clothes and has_collected_table_supplies
	if has_collected_home_supplies and stage == Stage.WAKE_UP_HOME:
		set_stage(Stage.TALK_TO_INGVAR)

func on_ambush_victory() -> void:
	ambush_defeated = true
	set_stage(Stage.READY_TO_DEPART)

## Возвращает компактный текст текущей цели пролога для верхнего HUD
func get_current_objective_text() -> String:
	match stage:
		Stage.WAKE_UP_HOME:
			var parts: PackedStringArray = PackedStringArray()
			if not has_collected_clothes:
				parts.append("одежда в сундуке")
			if not has_collected_table_supplies:
				parts.append("припасы на столе")
			if not parts.is_empty():
				return "Пролог: Соберите дома (%s)" % ", ".join(parts)
			return "Пролог: Выйдите во двор Сигтуны"
		Stage.TALK_TO_INGVAR:
			return "Пролог: Поговорите с дядей Ингваром у костра"
		Stage.WORK_AT_EINUR:
			return "Пролог: Помогите брату Эйнуру в порту у пирса"
		Stage.REPORT_TO_JARL:
			return "Пролог: Отнесите «Великого Змея» ярлу в ратушу"
		Stage.PICKUP_WEAPONS_AND_MEET_ULMAN:
			return "Пролог: Возьмите дома копьё и щит отца"
		Stage.NIGHT_FOREST_AMBUSH:
			return "Пролог: Встретьте Ульмана у западного края деревни"
		Stage.READY_TO_DEPART:
			return "Пролог: Отправляйтесь на пирс к драккару"
		Stage.COMPLETED:
			return "Пролог завершён"
	return ""

# =========================================================================
# ПРОГРАММНЫЕ ФАБРИКИ ПРЕДМЕТОВ И БОЙЦОВ ПРОЛОГА
# =========================================================================

static func create_work_clothes_item() -> EquipmentItemData:
	var eq: EquipmentItemData = EquipmentItemData.new()
	eq.item_id = ITEM_WORK_CLOTHES
	eq.display_name = "Тёплая рабочая одежда"
	eq.description = "Плотная шерстяная куртка и меховой плащ плотника для зимней работы на верфи."
	eq.slot_type = InventoryTypes.EquipmentSlotType.BODY
	eq.weapon_category = InventoryTypes.WeaponCategory.NONE
	eq.is_unique = true
	eq.is_heavy = false
	eq.bonus_defense = 2
	eq.bonus_max_hp = 6
	return eq

static func create_bread_item() -> ConsumableItemData:
	var item: ConsumableItemData = ConsumableItemData.new()
	item.item_id = ITEM_BREAD
	item.display_name = "Хлеб"
	item.description = "Свежая краюха ржаного хлеба. Восстанавливает +20 HP."
	item.heal_hp = 20
	item.usable_in_battle = true
	item.usable_in_overworld = true
	return item

static func create_dried_fish_item() -> ConsumableItemData:
	var item: ConsumableItemData = ConsumableItemData.new()
	item.item_id = ITEM_DRIED_FISH
	item.display_name = "Сушёная рыба"
	item.description = "Солёная вяленая треска в дорогу. Восстанавливает +25 HP."
	item.heal_hp = 25
	item.usable_in_battle = true
	item.usable_in_overworld = true
	return item

static func create_smoked_meat_item() -> ConsumableItemData:
	var item: ConsumableItemData = ConsumableItemData.new()
	item.item_id = ITEM_SMOKED_MEAT
	item.display_name = "Копчёное мясо"
	item.description = "Ароматный ломоть копчёного мяса (+35 HP). Сильный запах привлекает лесных зверей."
	item.heal_hp = 35
	item.usable_in_battle = true
	item.usable_in_overworld = true
	return item

static func create_great_serpent_model_item() -> ConsumableItemData:
	var item: ConsumableItemData = ConsumableItemData.new()
	item.item_id = ITEM_GREAT_SERPENT_MODEL
	item.display_name = "Модель драккара «Великий Змей»"
	item.description = "Тонко вырезанная из северного дуба модель боевого корабля для ярла Сигтуны."
	item.stackable = false
	item.max_stack = 1
	item.is_unique = true
	item.usable_in_battle = false
	item.usable_in_overworld = false
	return item

static func create_prologue_ulman_ally() -> CombatantData:
	var ulman: CombatantData = CombatantData.new()
	ulman.combatant_id = "prologue_ulman"
	ulman.display_name = "Ульман"
	ulman.role_title = "Купец с ножом"
	ulman.is_player_controlled = true
	ulman.is_hero = false
	ulman.is_viking = false
	ulman.weapon_category = InventoryTypes.WeaponCategory.NONE
	ulman.can_wear_heavy = false
	ulman.primary_resource = BattleTypes.ResourceType.ENERGY
	ulman.patron_god = BattleTypes.GodId.NONE
	ulman.sprite_color = Color(0.74, 0.62, 0.36, 1.0)
	
	var st: CombatStatsData = CombatStatsData.new()
	st.max_hp = 85
	st.attack = 9
	st.magic_power = 6
	st.defense = 4
	st.speed = 11
	st.crit_chance = 0.06
	st.crit_multiplier = 1.4
	ulman.stats = st
	ulman.max_energy = 100
	ulman.initial_energy = 70
	ulman.max_tension = 100
	ulman.initial_tension = 0
	ulman.ultimate_unlocked = false
	
	var knife: SkillData = SkillData.new()
	knife.skill_id = "ulman_knife_poke"
	knife.skill_name = "Укол ножом"
	knife.description = "Короткий выпад торговым ножом (+22 Энергии)."
	knife.action_category = BattleTypes.ActionType.ATTACK
	knife.target_side = BattleTypes.TargetSide.ENEMY
	knife.resource_type = BattleTypes.ResourceType.ENERGY
	knife.resource_cost = 0
	knife.energy_restore_on_use = 22
	knife.damage_type = BattleTypes.DamageType.PHYSICAL
	knife.base_power = 6
	knife.power_multiplier = 0.85
	knife.blockability = BattleTypes.Blockability.HIGH_80
	var knife_tags: Array[BattleTypes.SkillTag] = [BattleTypes.SkillTag.MELEE]
	knife.tags = knife_tags
	ulman.basic_attack = knife
	
	var bandage: SkillData = SkillData.new()
	bandage.skill_id = "ulman_bandage"
	bandage.skill_name = "Перевязка"
	bandage.description = "Быстрая перевязка ран союзника или себя (+32 HP)."
	bandage.action_category = BattleTypes.ActionType.SKILL
	bandage.target_side = BattleTypes.TargetSide.ALLY
	bandage.resource_type = BattleTypes.ResourceType.ENERGY
	bandage.resource_cost = 20
	bandage.base_heal_amount = 32
	bandage.requires_qte = false
	var ulman_skills: Array[SkillData] = [bandage]
	ulman.personal_skills = ulman_skills
	ulman.skills.clear()
	
	var loadout: EquipmentLoadout = EquipmentLoadout.new()
	loadout.available_hands = 2
	ulman.equipment_loadout = loadout
	return ulman

static func create_prologue_ambush_enemies() -> Array[EnemyData]:
	var raider: EnemyData = EnemyData.new()
	raider.enemy_id = "prologue_experienced_raider"
	raider.enemy_name = "Опытный грабитель"
	raider.max_hp = 72
	raider.current_hp = 72
	raider.attack_power = 12
	raider.max_resolve = 100
	raider.resolve_per_vow = 35
	raider.sprite_color = Color(0.68, 0.24, 0.20, 1.0)
	raider.dialogue_intro = "Двое разбойников бросаются в бой у тлеющего костра! Один из них уже изранен волками."
	raider.dialogue_defeat = "Опытный грабитель падает в снег и роняет топор."
	
	var slash: SkillData = SkillData.new()
	slash.skill_id = "raider_heavy_slash"
	slash.skill_name = "Разбойничий удар"
	slash.action_category = BattleTypes.ActionType.ATTACK
	slash.target_side = BattleTypes.TargetSide.ENEMY
	slash.damage_type = BattleTypes.DamageType.PHYSICAL
	slash.base_power = 7
	slash.power_multiplier = 1.0
	slash.blockability = BattleTypes.Blockability.HIGH_80
	var slash_tags: Array[BattleTypes.SkillTag] = [BattleTypes.SkillTag.MELEE]
	slash.tags = slash_tags
	raider.basic_attack = slash
	
	var trip_qte: QTEConfigData = QTEConfigData.new()
	trip_qte.qte_type = BattleTypes.QTEType.PRECISION_BAR
	trip_qte.duration_seconds = 2.0
	trip_qte.cursor_speed = 1.25
	trip_qte.success_zone_width = 0.28
	trip_qte.perfect_zone_width = 0.10
	
	var trip: SkillData = SkillData.new()
	trip.skill_id = "raider_trip_strike"
	trip.skill_name = "Подсечка"
	trip.action_category = BattleTypes.ActionType.SKILL
	trip.target_side = BattleTypes.TargetSide.ENEMY
	trip.damage_type = BattleTypes.DamageType.PHYSICAL
	trip.base_power = 9
	trip.power_multiplier = 1.05
	trip.blockability = BattleTypes.Blockability.MEDIUM_60
	trip.requires_qte = true
	trip.qte_config = trip_qte
	trip.applies_status = true
	trip.status_to_apply = BattleTypes.StatusType.UNBALANCED
	trip.status_duration_turns = 1
	trip.status_apply_chance = 0.85
	var trip_tags: Array[BattleTypes.SkillTag] = [BattleTypes.SkillTag.MELEE]
	trip.tags = trip_tags
	var r_skills: Array[SkillData] = [trip]
	raider.skills = r_skills
	
	var bitten: EnemyData = EnemyData.new()
	bitten.enemy_id = "prologue_bitten_bandit"
	bitten.enemy_name = "Покусанный разбойник"
	bitten.max_hp = 56
	bitten.current_hp = 28
	bitten.attack_power = 10
	bitten.max_resolve = 80
	bitten.resolve_per_vow = 40
	bitten.sprite_color = Color(0.55, 0.28, 0.26, 1.0)
	bitten.dialogue_intro = "Израненный волками разбойник едва держится на ногах!"
	bitten.dialogue_defeat = "Покусанный разбойник бросает клинок и валится в сугроб."
	
	var desperate_hit: SkillData = SkillData.new()
	desperate_hit.skill_id = "bitten_desperate_swing"
	desperate_hit.skill_name = "Отчаянный взмах"
	desperate_hit.action_category = BattleTypes.ActionType.ATTACK
	desperate_hit.target_side = BattleTypes.TargetSide.ENEMY
	desperate_hit.damage_type = BattleTypes.DamageType.PHYSICAL
	desperate_hit.base_power = 5
	desperate_hit.power_multiplier = 0.90
	desperate_hit.blockability = BattleTypes.Blockability.FULL_100
	var dh_tags: Array[BattleTypes.SkillTag] = [BattleTypes.SkillTag.MELEE]
	desperate_hit.tags = dh_tags
	bitten.basic_attack = desperate_hit
	
	var result: Array[EnemyData] = [raider, bitten]
	return result
