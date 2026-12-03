# res://scripts/battle/states/player_select_state.gd
class_name PlayerSelectState
extends BaseBattleState

## Выбор бойца отряда, меню действий, умения, расходника и цели (врага, части тела или союзника)
enum SelectionPhase {
	CHARACTER_SELECT,
	ACTION_MENU,
	SUB_MENU
}

enum SubMenuMode {
	NONE,
	SKILL_LIST,
	ITEM_LIST,
	TARGET_SELECT
}

var _phase: SelectionPhase = SelectionPhase.CHARACTER_SELECT
var _sub_menu_mode: SubMenuMode = SubMenuMode.NONE
var _is_listening_ui: bool = false

func get_state_id() -> StringName:
	return &"player_select"

func enter() -> void:
	if _context == null:
		return
	
	_phase = SelectionPhase.CHARACTER_SELECT
	_sub_menu_mode = SubMenuMode.NONE
	_context.clear_pending_player_action()
	
	var actor: Combatant = _context.get_active_player()
	if actor == null:
		if _context.is_player_party_defeated():
			_context.battle_victory = false
			_context.battle_by_vow = false
			_context.outcome_message = "Все герои пали в бою..."
			_emit_transition(&"battle_end")
			return
		_context.reset_enemy_turn_cursor()
		_emit_transition(&"enemy_turn")
		return
	
	if _try_handle_automatic_status_turn(actor):
		return
	
	_connect_ui()
	if _context.ui != null:
		_context.ui.set_selectable_party_indices(_context.get_selectable_player_indices())
	_refresh_ui()
	if _context.ui != null:
		_context.ui.hide_sub_menu()
		_context.ui.set_action_menu_visible(false)
	_emit_character_select_prompt(actor)

func exit() -> void:
	_disconnect_ui()
	_phase = SelectionPhase.CHARACTER_SELECT
	_sub_menu_mode = SubMenuMode.NONE
	if _context != null and _context.ui != null:
		_context.ui.hide_sub_menu()
		_context.ui.set_action_menu_visible(false)

func _unhandled_input(event: InputEvent) -> void:
	if not _is_listening_ui or _context == null or _phase != SelectionPhase.CHARACTER_SELECT:
		return
	if event.is_action_pressed("ui_left") or event.is_action_pressed("ui_up"):
		get_viewport().set_input_as_handled()
		_cycle_character(-1)
		return
	if event.is_action_pressed("ui_right") or event.is_action_pressed("ui_down") or event.is_action_pressed("ui_focus_next"):
		get_viewport().set_input_as_handled()
		_cycle_character(1)
		return
	var accept_pressed: bool = event.is_action_pressed("ui_accept")
	if not accept_pressed and InputMap.has_action("interact"):
		accept_pressed = event.is_action_pressed("interact")
	if accept_pressed:
		get_viewport().set_input_as_handled()
		_open_action_menu_for_active()

func _try_handle_automatic_status_turn(actor: Combatant) -> bool:
	if actor == null:
		return false
	# Проверка статусов потери хода (SLEEP, FREEZE, STUN, KNOCKED_DOWN, STAGGER)
	if actor.is_incapacitated():
		actor.resources.decay_rage_on_idle_or_block()
		var status_text: String = actor.get_incapacitation_reason()
		_emit_log("%s %s и пропускает ход!" % [actor.display_name, status_text])
		_refresh_ui()
		_advance_player_or_go_enemy_turn()
		return true
	# Проверка статуса HYPNOSIS (случайная цель среди всех живых бойцов)
	if actor.is_hypnotized():
		var all_alive: Array[Combatant] = _context.get_all_alive_combatants()
		if not all_alive.is_empty():
			var random_target: Combatant = all_alive.pick_random()
			_context.pending_action_type = BattleTypes.ActionType.ATTACK
			_context.pending_skill = actor.basic_attack
			_context.pending_target = random_target
			_context.pending_target_part = null
			_emit_log("%s под гипнозом атакует случайную цель (%s)!" % [actor.display_name, random_target.display_name])
			_emit_transition(&"player_action")
			return true
	return false

func _emit_character_select_prompt(actor: Combatant) -> void:
	if actor == null:
		return
	var selectable_count: int = _context.get_selectable_player_indices().size()
	if selectable_count > 1:
		_emit_log("[Ход %d] Выберите бойца: %s (←/→ или клик, Enter — действия)" % [_context.turn_number, actor.display_name])
	else:
		_emit_log("[Ход %d] Ход бойца: %s (Enter или клик — действия)" % [_context.turn_number, actor.display_name])

func _cycle_character(step: int) -> void:
	if _context == null:
		return
	if not _context.cycle_active_player(step):
		return
	var actor: Combatant = _context.get_active_player()
	if actor == null:
		return
	if _try_handle_automatic_status_turn(actor):
		return
	_refresh_ui()
	_emit_character_select_prompt(actor)

func _open_action_menu_for_active() -> void:
	if _context == null:
		return
	var actor: Combatant = _context.get_active_player()
	if actor == null:
		return
	if _try_handle_automatic_status_turn(actor):
		return
	_phase = SelectionPhase.ACTION_MENU
	_sub_menu_mode = SubMenuMode.NONE
	if _context.ui != null:
		_context.ui.hide_sub_menu()
		_context.ui.set_action_menu_visible(true, actor)
	_emit_log("[Ход %d] Выберите действие для: %s" % [_context.turn_number, actor.display_name])

func _on_party_member_clicked(party_index: int) -> void:
	if _context == null or _phase == SelectionPhase.SUB_MENU:
		return
	if not _context.is_player_selectable(party_index):
		return
	if party_index == _context.active_player_index:
		if _phase == SelectionPhase.CHARACTER_SELECT:
			_open_action_menu_for_active()
		return
	if not _context.select_player_by_index(party_index):
		return
	_phase = SelectionPhase.CHARACTER_SELECT
	_sub_menu_mode = SubMenuMode.NONE
	if _context.ui != null:
		_context.ui.hide_sub_menu()
		_context.ui.set_action_menu_visible(false)
	var actor: Combatant = _context.get_active_player()
	if _try_handle_automatic_status_turn(actor):
		return
	_refresh_ui()
	_emit_character_select_prompt(actor)

func _connect_ui() -> void:
	if _context == null or _context.ui == null or _is_listening_ui:
		return
	var ui: BattleUIPresenter = _context.ui
	ui.action_selected.connect(_on_action_selected)
	ui.skill_selected.connect(_on_skill_selected)
	ui.item_selected.connect(_on_item_selected)
	ui.target_selected.connect(_on_target_selected)
	ui.cancel_requested.connect(_on_cancel_requested)
	ui.party_member_clicked.connect(_on_party_member_clicked)
	_is_listening_ui = true

func _disconnect_ui() -> void:
	if _context == null or _context.ui == null or not _is_listening_ui:
		return
	var ui: BattleUIPresenter = _context.ui
	if ui.action_selected.is_connected(_on_action_selected):
		ui.action_selected.disconnect(_on_action_selected)
	if ui.skill_selected.is_connected(_on_skill_selected):
		ui.skill_selected.disconnect(_on_skill_selected)
	if ui.item_selected.is_connected(_on_item_selected):
		ui.item_selected.disconnect(_on_item_selected)
	if ui.target_selected.is_connected(_on_target_selected):
		ui.target_selected.disconnect(_on_target_selected)
	if ui.cancel_requested.is_connected(_on_cancel_requested):
		ui.cancel_requested.disconnect(_on_cancel_requested)
	if ui.party_member_clicked.is_connected(_on_party_member_clicked):
		ui.party_member_clicked.disconnect(_on_party_member_clicked)
	_is_listening_ui = false

func _on_action_selected(action_type: BattleTypes.ActionType) -> void:
	var actor: Combatant = _context.get_active_player()
	if actor == null:
		return
	
	match action_type:
		BattleTypes.ActionType.ATTACK:
			_context.pending_action_type = BattleTypes.ActionType.ATTACK
			_context.pending_skill = actor.basic_attack
			if actor.has_status(BattleTypes.StatusType.RELOAD_REQUIRED):
				_context.pending_target = actor
				_context.pending_target_part = null
				_emit_transition(&"player_action")
				return
			_open_target_selection_or_execute(actor.basic_attack)
		BattleTypes.ActionType.SKILL:
			_context.pending_action_type = BattleTypes.ActionType.SKILL
			_phase = SelectionPhase.SUB_MENU
			_sub_menu_mode = SubMenuMode.SKILL_LIST
			if _context.ui != null:
				_context.ui.show_skill_list(actor)
		BattleTypes.ActionType.BLOCK:
			_context.pending_action_type = BattleTypes.ActionType.BLOCK
			_context.pending_skill = null
			_emit_transition(&"player_action")
		BattleTypes.ActionType.ITEM:
			if GameManager == null:
				_emit_log("Инвентарь недоступен.")
				return
			GameManager.ensure_inventory_initialized()
			var entries: Array[Dictionary] = GameManager.inventory.get_consumables(true, false)
			if entries.is_empty():
				_emit_log("В инвентаре нет доступных расходников.")
				return
			_context.pending_action_type = BattleTypes.ActionType.ITEM
			_phase = SelectionPhase.SUB_MENU
			_sub_menu_mode = SubMenuMode.ITEM_LIST
			if _context.ui != null:
				_context.ui.show_item_list(entries)
		BattleTypes.ActionType.ULTIMATE:
			if actor.ultimate_skill == null or not actor.resources.can_use_ultimate(actor.ultimate_skill.min_tension_tier):
				_emit_log("Шкала Напряжения еще не заполнена для Ульты!")
				return
			_context.pending_action_type = BattleTypes.ActionType.ULTIMATE
			_context.pending_skill = actor.ultimate_skill
			_open_target_selection_or_execute(actor.ultimate_skill)

func _on_skill_selected(skill: SkillData) -> void:
	if skill == null:
		return
	var actor: Combatant = _context.get_active_player()
	if actor != null and actor.has_status(BattleTypes.StatusType.RELOAD_REQUIRED) and skill.has_tag(BattleTypes.SkillTag.RANGED_ATTACK):
		_emit_log("Оружие разряжено! Используйте базовое действие для перезарядки.")
		return
	_context.pending_skill = skill
	_open_target_selection_or_execute(skill)

func _on_item_selected(item: ConsumableItemData) -> void:
	if item == null:
		return
	var actor: Combatant = _context.get_active_player()
	_context.pending_action_type = BattleTypes.ActionType.ITEM
	_context.pending_consumable = item
	_context.pending_skill = null
	var alive_allies: Array[Combatant] = _context.get_alive_players()
	if alive_allies.size() > 1 and _context.ui != null:
		_phase = SelectionPhase.SUB_MENU
		_sub_menu_mode = SubMenuMode.TARGET_SELECT
		_context.ui.show_ally_selection(alive_allies)
		return
	_context.pending_target = actor
	_context.pending_target_part = null
	_emit_transition(&"player_action")

func _on_target_selected(target: Combatant, part: EnemyPartState) -> void:
	_context.pending_target = target
	_context.pending_target_part = part
	_emit_transition(&"player_action")

func _on_cancel_requested() -> void:
	var actor: Combatant = _context.get_active_player()
	if _phase == SelectionPhase.SUB_MENU:
		if _sub_menu_mode == SubMenuMode.TARGET_SELECT and _context.pending_action_type == BattleTypes.ActionType.SKILL and actor != null:
			_sub_menu_mode = SubMenuMode.SKILL_LIST
			if _context.ui != null:
				_context.ui.show_skill_list(actor)
			return
		if _sub_menu_mode == SubMenuMode.TARGET_SELECT and _context.pending_action_type == BattleTypes.ActionType.ITEM and GameManager != null and GameManager.inventory != null:
			_sub_menu_mode = SubMenuMode.ITEM_LIST
			if _context.ui != null:
				_context.ui.show_item_list(GameManager.inventory.get_consumables(true, false))
			return
		_phase = SelectionPhase.ACTION_MENU
		_sub_menu_mode = SubMenuMode.NONE
		if _context.ui != null:
			_context.ui.hide_sub_menu()
			_context.ui.set_action_menu_visible(true, actor)
		return
	
	if _phase == SelectionPhase.ACTION_MENU:
		_phase = SelectionPhase.CHARACTER_SELECT
		_sub_menu_mode = SubMenuMode.NONE
		if _context.ui != null:
			_context.ui.hide_sub_menu()
			_context.ui.set_action_menu_visible(false)
		_emit_character_select_prompt(actor)

func _open_target_selection_or_execute(skill: SkillData) -> void:
	var actor: Combatant = _context.get_active_player()
	if skill == null:
		_emit_transition(&"player_action")
		return
	
	if skill.target_side == BattleTypes.TargetSide.SELF:
		_context.pending_target = actor
		_context.pending_target_part = null
		_emit_transition(&"player_action")
		return
	
	if skill.target_side == BattleTypes.TargetSide.ALL_ENEMIES or skill.target_side == BattleTypes.TargetSide.ALL_ALLIES:
		_context.pending_target = null
		_context.pending_target_part = null
		_emit_transition(&"player_action")
		return
	
	if skill.target_side == BattleTypes.TargetSide.ALLY:
		var candidates: Array[Combatant] = []
		if skill.revives_fallen_ally:
			candidates = _context.get_fallen_players()
			if candidates.is_empty():
				_emit_log("В отряде нет павших бойцов для «%s»." % skill.skill_name)
				return
		elif skill.can_target_fallen_ally:
			for m: Combatant in _context.player_party:
				if m != null:
					candidates.append(m)
		else:
			var alive_allies: Array[Combatant] = _context.get_alive_players()
			var exclude_self: bool = skill.enters_stance and skill.stance_status == BattleTypes.StatusType.COVER_ALLY
			for ally: Combatant in alive_allies:
				if exclude_self and ally == actor:
					continue
				candidates.append(ally)
			if candidates.is_empty():
				candidates = alive_allies
		if candidates.size() == 1:
			_context.pending_target = candidates[0]
			_context.pending_target_part = null
			_emit_transition(&"player_action")
			return
		_phase = SelectionPhase.SUB_MENU
		_sub_menu_mode = SubMenuMode.TARGET_SELECT
		if _context.ui != null:
			_context.ui.show_ally_selection(candidates)
		return
	
	var alive_enemies: Array[Combatant] = _context.get_alive_enemies()
	if alive_enemies.is_empty():
		_emit_transition(&"battle_end")
		return
	
	if alive_enemies.size() == 1 and alive_enemies[0].get_targetable_parts().is_empty():
		_context.pending_target = alive_enemies[0]
		_context.pending_target_part = null
		_emit_transition(&"player_action")
		return
	
	_phase = SelectionPhase.SUB_MENU
	_sub_menu_mode = SubMenuMode.TARGET_SELECT
	if _context.ui != null:
		_context.ui.show_target_and_part_selection(alive_enemies)

func _advance_player_or_go_enemy_turn() -> void:
	if _context.advance_to_next_alive_player():
		_emit_transition(&"player_select")
	else:
		_context.reset_enemy_turn_cursor()
		_emit_transition(&"enemy_turn")
