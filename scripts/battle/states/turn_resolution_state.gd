# res://scripts/battle/states/turn_resolution_state.gd
class_name TurnResolutionState
extends BaseBattleState

## Конец раунда: периодический урон (BURN/BLEED/POISON), тики статусов, рост Напряжения, проверка конца боя
var _is_active: bool = false
var _sequence_token: int = 0

func get_state_id() -> StringName:
	return &"turn_resolution"

func enter() -> void:
	if _context == null:
		return
	
	_is_active = true
	_sequence_token += 1
	var token: int = _sequence_token
	
	var dot_logs: PackedStringArray = PackedStringArray()
	var feedback_ticks: Array[Dictionary] = []
	for c: Combatant in _context.get_all_alive_combatants():
		var is_player_c: bool = _context.player_party.has(c)
		var c_idx: int = maxi(0, _context.player_party.find(c)) if is_player_c else maxi(0, _context.enemy_party.find(c))
		var dot_events: Array[Dictionary] = c.process_end_of_round_dots()
		for ev: Dictionary in dot_events:
			var st_type: BattleTypes.StatusType = ev.get("status_type", BattleTypes.StatusType.BURN) as BattleTypes.StatusType
			var dmg: int = int(ev.get("damage", 0))
			var stacks: int = int(ev.get("stacks", 1))
			var stack_suffix: String = " x%d" % stacks if stacks > 1 else ""
			dot_logs.append("%s (%s%s): -%d HP." % [
				c.display_name,
				BattleTypes.get_status_display_name(st_type),
				stack_suffix,
				dmg
			])
			if dmg > 0:
				feedback_ticks.append({
					"target_index": c_idx,
					"is_player": is_player_c,
					"status_type": int(st_type),
					"damage": dmg,
					"heal": 0
				})
		if c.is_alive():
			c.tick_statuses()
			c.clear_block_stance()
	
	for hero: Combatant in _context.get_alive_players():
		hero.restore_resource(BattleTypes.ResourceType.TENSION, 10)
		if hero.has_rune_seal(&"seal_jera"):
			var jera_hp: int = hero.heal_hp(maxi(4, roundi(float(hero.max_hp) * 0.08)), true, false)
			var jera_flow: int = hero.restore_resource(hero.resources.get_working_resource_type(), 8)
			if jera_hp > 0 or jera_flow > 0:
				dot_logs.append("[ᛃ Печать Йеры] %s: +%d HP, +%d Потока." % [hero.display_name, jera_hp, jera_flow])
			if jera_hp > 0:
				feedback_ticks.append({
					"target_index": maxi(0, _context.player_party.find(hero)),
					"is_player": true,
					"status_type": -1,
					"damage": 0,
					"heal": jera_hp
				})
	
	if not dot_logs.is_empty():
		log_requested.emit(" ".join(dot_logs))
	
	_context.turn_number += 1
	_refresh_ui()
	
	if _context.ui != null and not feedback_ticks.is_empty() and is_inside_tree():
		for tick_i: int in range(feedback_ticks.size()):
			if tick_i > 0:
				await get_tree().create_timer(0.06).timeout
				if not _is_active or token != _sequence_token or not is_inside_tree():
					return
			var tick: Dictionary = feedback_ticks[tick_i]
			_context.ui.play_status_tick_feedback(
				int(tick.get("target_index", 0)),
				bool(tick.get("is_player", true)),
				int(tick.get("status_type", -1)),
				int(tick.get("damage", 0)),
				int(tick.get("heal", 0))
			)
		await get_tree().create_timer(0.30).timeout
		if not _is_active or token != _sequence_token:
			return
	
	if _context.is_enemy_party_defeated():
		_context.battle_victory = true
		_context.battle_by_vow = false
		_context.outcome_message = "Победа в бою!"
		transition_requested.emit(&"battle_end")
		return
	
	if _context.is_player_party_defeated():
		_context.battle_victory = false
		_context.battle_by_vow = false
		_context.outcome_message = "Поражение..."
		transition_requested.emit(&"battle_end")
		return
	
	_context.reset_player_turn_cursor()
	transition_requested.emit(&"player_select")

func exit() -> void:
	_is_active = false
	_sequence_token += 1
