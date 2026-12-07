# res://scripts/battle/battle_ui_presenter.gd
class_name BattleUIPresenter
extends Control

## Сигналы интерфейса боя (строго снизу вверх)
signal action_selected(action_type: BattleTypes.ActionType)
signal skill_selected(skill: SkillData)
signal item_selected(item: ConsumableItemData)
signal target_selected(target: Combatant, part: EnemyPartState)
signal cancel_requested()
signal battle_end_action_selected(action_id: String)
signal party_member_clicked(party_index: int)

@export_group("Автосборка UI")
@export var auto_build_ui_if_missing: bool = true

@export_group("Кнопки меню (5 действий)")
@export var attack_button: Button = null
@export var skill_button: Button = null
@export var block_button: Button = null
@export var item_button: Button = null
@export var ultimate_button: Button = null

@export_group("Контейнеры подменю и QTE")
@export var action_menu_container: Control = null
@export var sub_menu_scroll: ScrollContainer = null
@export var sub_menu_container: VBoxContainer = null
@export var qte_slot_container: Control = null

@export_group("Опциональные ссылки одиночной панели (совместимость)")
@export var player_name_label: Label = null
@export var player_hp_bar: ProgressBar = null
@export var player_hp_label: Label = null
@export var working_resource_tag_label: Label = null
@export var working_resource_bar: ProgressBar = null
@export var working_resource_value_label: Label = null
@export var tension_bar: ProgressBar = null
@export var tension_value_label: Label = null
@export var player_statuses_label: Label = null
@export var energy_bar: ProgressBar = null
@export var mana_bar: ProgressBar = null
@export var rage_bar: ProgressBar = null
@export var energy_value_label: Label = null
@export var mana_value_label: Label = null
@export var rage_value_label: Label = null

@export_group("Статус врага и телеграф")
@export var enemy_name_label: Label = null
@export var enemy_hp_bar: ProgressBar = null
@export var enemy_hp_label: Label = null
@export var enemy_parts_label: Label = null
@export var enemy_statuses_label: Label = null
@export var enemy_visual_rect: TextureRect = null
@export var telegraph_banner_label: Label = null

@export_group("Боевой лог")
@export var combat_log_label: RichTextLabel = null
@export var typewriter_duration: float = 0.22
@export var max_log_lines: int = 8

var _party_cards: Array[Dictionary] = []
var _party_arena_slots: Array[Dictionary] = []
var _selectable_party_indices: Array[int] = []
var _arena_container: Control = null
var _floating_text_layer: Control = null
var _sub_menu_panel: PanelContainer = null
var _qte_backdrop_panel: PanelContainer = null
var _arena_background_rect: TextureRect = null
var _arena_dim_overlay: ColorRect = null
var _arena_horizon_rect: ColorRect = null
var _arena_ground_rect: ColorRect = null
var _enemy_shadow_rect: TextureRect = null
var _enemy_fallback_rect: ColorRect = null
var _enemy_hp_trail_bar: ProgressBar = null
var _player_hp_trail_bar: ProgressBar = null
var _enemy_sprite_cache: Dictionary = {}
var _active_party_index: int = 0
var _focused_action_button: Button = null
var _action_button_base_labels: Dictionary = {}
var _log_tween: Tween = null
var _log_history: Array[String] = []
var _is_battle_end_menu_open: bool = false
var _marker_bob_time: float = 0.0
var _enemy_visual_base_pos: Vector2 = Vector2(398.0, 104.0)
var _arena_container_base_pos: Vector2 = Vector2.ZERO
var _hp_bar_last_values: Dictionary = {}
var _hp_bar_owner_keys: Dictionary = {}
var _hp_main_tweens: Dictionary = {}
var _hp_trail_tweens: Dictionary = {}
var _flash_tweens: Dictionary = {}
var _node_rest_modulate: Dictionary = {}
var _lunge_active_nodes: Dictionary = {}
var _enemy_shake_tween: Tween = null
var _arena_shake_tween: Tween = null
var _sfx_player: AudioStreamPlayer = null
var _sfx_cache: Dictionary = {}
var _impact_sequence_id: int = 0

func _ready() -> void:
	if auto_build_ui_if_missing and (attack_button == null or combat_log_label == null or qte_slot_container == null):
		_apply_built_ui(BattleUIBuilder.build_sandbox_ui(self))
	rebind_action_buttons()
	if combat_log_label != null:
		combat_log_label.bbcode_enabled = true
	clear_telegraph_banner()
	set_qte_active(false)
	hide_sub_menu()

func _exit_tree() -> void:
	_impact_sequence_id += 1
	_kill_all_active_tweens()
	_hp_bar_last_values.clear()
	_hp_bar_owner_keys.clear()
	_node_rest_modulate.clear()
	_lunge_active_nodes.clear()

func _process(delta: float) -> void:
	if _party_arena_slots.is_empty():
		return
	_marker_bob_time += delta * 5.0
	var bob_y: float = roundf(sin(_marker_bob_time) * 1.5)
	for slot: Dictionary in _party_arena_slots:
		var marker: TextureRect = slot.get("active_marker") as TextureRect
		if marker != null and marker.visible:
			var base_y: float = float(slot.get("active_marker_base_y", -10.0))
			marker.position.y = base_y + bob_y

func rebind_action_buttons() -> void:
	_bind_action_buttons()

## Устанавливает фон боевой арены по пути к ресурсу с сохранением затемнения и фильтрации NEAREST
func set_arena_background(res_path: String) -> void:
	if _arena_background_rect == null:
		return
	var target_path: String = res_path.strip_edges()
	var tex: Texture2D = BattleUIBuilder.load_texture_safe(target_path) if not target_path.is_empty() else null
	if tex == null and target_path != BattleUIBuilder.ARENA_BG_PATH:
		tex = BattleUIBuilder.load_texture_safe(BattleUIBuilder.ARENA_BG_PATH)
	
	_arena_background_rect.texture = tex
	_arena_background_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var has_tex: bool = tex != null
	_arena_background_rect.visible = has_tex
	if _arena_dim_overlay != null:
		_arena_dim_overlay.visible = has_tex
	if _arena_horizon_rect != null:
		_arena_horizon_rect.visible = not has_tex
	if _arena_ground_rect != null:
		_arena_ground_rect.visible = not has_tex

func set_qte_active(is_active: bool) -> void:
	if is_active:
		hide_sub_menu()
		set_action_menu_visible(false)
	if _qte_backdrop_panel != null:
		_qte_backdrop_panel.visible = is_active
	if qte_slot_container != null:
		qte_slot_container.visible = is_active

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _is_battle_end_menu_open:
			return
		var in_sub_menu: bool = sub_menu_container != null and sub_menu_container.visible
		var in_action_menu: bool = action_menu_container != null and action_menu_container.visible
		if in_sub_menu or in_action_menu:
			get_viewport().set_input_as_handled()
			cancel_requested.emit()

func _bind_action_buttons() -> void:
	if attack_button != null and not attack_button.pressed.is_connected(_on_attack_pressed):
		attack_button.pressed.connect(_on_attack_pressed)
	if skill_button != null and not skill_button.pressed.is_connected(_on_skill_pressed):
		skill_button.pressed.connect(_on_skill_pressed)
	if block_button != null and not block_button.pressed.is_connected(_on_block_pressed):
		block_button.pressed.connect(_on_block_pressed)
	if item_button != null and not item_button.pressed.is_connected(_on_item_pressed):
		item_button.pressed.connect(_on_item_pressed)
	if ultimate_button != null and not ultimate_button.pressed.is_connected(_on_ultimate_pressed):
		ultimate_button.pressed.connect(_on_ultimate_pressed)
	
	_register_action_button_cursor(attack_button, "⚔ Атака")
	_register_action_button_cursor(skill_button, "✦ Умения")
	_register_action_button_cursor(block_button, "🛡 Блок")
	_register_action_button_cursor(item_button, "🎒 Предмет")
	_register_action_button_cursor(ultimate_button, "★ Ульта")

func _register_action_button_cursor(btn: Button, default_label: String) -> void:
	if btn == null:
		return
	var btn_id: int = btn.get_instance_id()
	if not _action_button_base_labels.has(btn_id):
		var clean_lbl: String = btn.text.trim_prefix("▶ ").strip_edges()
		_action_button_base_labels[btn_id] = clean_lbl if not clean_lbl.is_empty() else default_label
	var on_focus: Callable = _on_action_button_highlighted.bind(btn)
	if not btn.focus_entered.is_connected(on_focus):
		btn.focus_entered.connect(on_focus)
	if not btn.mouse_entered.is_connected(on_focus):
		btn.mouse_entered.connect(on_focus)

func _on_action_button_highlighted(btn: Button) -> void:
	if btn == null or btn.disabled:
		return
	_focused_action_button = btn
	_refresh_action_button_cursors()

func _refresh_action_button_cursors() -> void:
	var buttons: Array[Button] = [attack_button, skill_button, block_button, item_button, ultimate_button]
	for btn: Button in buttons:
		if btn == null:
			continue
		var base_lbl: String = str(_action_button_base_labels.get(btn.get_instance_id(), btn.text.trim_prefix("▶ ")))
		if btn == _focused_action_button and not btn.disabled:
			btn.text = "▶ " + base_lbl
		else:
			btn.text = "  " + base_lbl

func _on_attack_pressed() -> void:
	action_selected.emit(BattleTypes.ActionType.ATTACK)

func _on_skill_pressed() -> void:
	action_selected.emit(BattleTypes.ActionType.SKILL)

func _on_block_pressed() -> void:
	action_selected.emit(BattleTypes.ActionType.BLOCK)

func _on_item_pressed() -> void:
	action_selected.emit(BattleTypes.ActionType.ITEM)

func _on_ultimate_pressed() -> void:
	action_selected.emit(BattleTypes.ActionType.ULTIMATE)

## Единый метод получения портрета бойца (внешний PNG / CombatantData.portrait_texture -> 16-бит фолбэк)
func get_fighter_portrait_texture(member: Combatant) -> Texture2D:
	return InventoryVisualFactory.get_fighter_portrait(_build_visual_lookup_data(member))

## Единый метод получения ростового спрайта бойца для арены (внешний PNG -> 16-бит фолбэк)
func get_fighter_fullbody_texture(member: Combatant) -> Texture2D:
	return InventoryVisualFactory.get_fighter_fullbody(_build_visual_lookup_data(member))

func _build_visual_lookup_data(member: Combatant) -> CombatantData:
	if member != null and member.source_combatant_data != null:
		return member.source_combatant_data
	var fallback: CombatantData = CombatantData.new()
	if member != null:
		fallback.combatant_id = member.runtime_id
		fallback.display_name = member.display_name
		fallback.role_title = member.role_title
		fallback.is_hero = member.is_hero
		fallback.primary_resource = member.primary_resource
		fallback.sprite_color = member.sprite_color
	return fallback

## Задаёт индексы бойцов, доступных для выбора в текущем раунде
func set_selectable_party_indices(indices: Array[int]) -> void:
	_selectable_party_indices = indices.duplicate()

## Обновляет карточки всех бойцов отряда (до 4), спрайты на арене и панель ведущего противника
func refresh_combatants(
	player_party: Array[Combatant],
	enemy_party: Array[Combatant],
	active_player: Combatant
) -> void:
	_active_party_index = 0
	for idx: int in range(player_party.size()):
		if player_party[idx] != null and player_party[idx] == active_player:
			_active_party_index = idx
			break
	
	if not _party_cards.is_empty():
		for i: int in range(_party_cards.size()):
			var card_dict: Dictionary = _party_cards[i]
			var panel: PanelContainer = card_dict.get("panel") as PanelContainer
			if i >= player_party.size() or player_party[i] == null:
				if panel != null:
					panel.visible = false
				continue
			if panel != null:
				panel.visible = true
			_refresh_single_party_card(card_dict, i, player_party[i], player_party[i] == active_player)
	else:
		var hero: Combatant = active_player
		if hero == null and not player_party.is_empty():
			hero = player_party[0]
		if hero != null:
			if player_name_label != null:
				player_name_label.text = hero.display_name
			_update_hp_bar_animated(
				player_hp_bar,
				_player_hp_trail_bar,
				hero.current_hp,
				hero.max_hp,
				"solo:%s:%d" % [hero.runtime_id, hero.max_hp],
				true
			)
			if player_hp_label != null:
				player_hp_label.text = "HP: %d/%d" % [hero.current_hp, hero.max_hp]
	
	if not _party_arena_slots.is_empty():
		for i: int in range(_party_arena_slots.size()):
			var slot_dict: Dictionary = _party_arena_slots[i]
			var slot_root: Control = slot_dict.get("root") as Control
			if i >= player_party.size() or player_party[i] == null:
				if slot_root != null:
					slot_root.visible = false
				continue
			if slot_root != null:
				slot_root.visible = true
			_refresh_single_arena_slot(slot_dict, i, player_party[i], player_party[i] == active_player)
	
	if action_menu_container != null and action_menu_container.visible:
		_position_action_menu_for_active_card()
	
	var enemy: Combatant = _pick_display_enemy(enemy_party)
	if enemy != null:
		if enemy_name_label != null:
			enemy_name_label.text = enemy.display_name
		_refresh_enemy_visual(enemy)
		_update_hp_bar_animated(
			enemy_hp_bar,
			_enemy_hp_trail_bar,
			enemy.current_hp,
			enemy.max_hp,
			"enemy:%s:%d" % [enemy.runtime_id, enemy.max_hp],
			true
		)
		if enemy_hp_label != null:
			enemy_hp_label.text = "%d/%d" % [enemy.current_hp, enemy.max_hp]
		if enemy_parts_label != null:
			var parts_txt: String = _format_enemy_parts(enemy)
			enemy_parts_label.text = parts_txt
			enemy_parts_label.visible = not parts_txt.is_empty()
		if enemy_statuses_label != null:
			var statuses_txt: String = _format_statuses(enemy)
			enemy_statuses_label.text = statuses_txt
			enemy_statuses_label.visible = not statuses_txt.is_empty()
		if enemy.is_telegraphing() and enemy.pending_telegraph_skill != null:
			var warn: String = enemy.pending_telegraph_skill.telegraph_warning_text
			if warn.is_empty():
				warn = "%s готовит: %s" % [enemy.display_name, enemy.pending_telegraph_skill.skill_name]
			show_telegraph_banner(warn)
		else:
			clear_telegraph_banner()

func _refresh_single_arena_slot(slot: Dictionary, party_idx: int, member: Combatant, is_active_turn: bool) -> void:
	var slot_root: Control = slot.get("root") as Control
	var base_pos: Vector2 = slot.get("base_pos", Vector2.ZERO) as Vector2
	var shadow_rect: TextureRect = slot.get("shadow") as TextureRect
	var sprite_rect: TextureRect = slot.get("sprite_rect") as TextureRect
	var active_marker: TextureRect = slot.get("active_marker") as TextureRect
	var alive: bool = member.is_alive()
	var selectable: bool = alive and (_selectable_party_indices.is_empty() or _selectable_party_indices.has(party_idx))
	
	if slot_root != null:
		var slot_id: int = slot_root.get_instance_id()
		var step_x: float = 6.0 if (is_active_turn and alive) else 0.0
		if not _lunge_active_nodes.has(slot_id):
			slot_root.position = Vector2(roundf(base_pos.x + step_x), roundf(base_pos.y))
		slot_root.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if selectable else Control.CURSOR_ARROW
		var rest_col: Color = Color.WHITE
		if not alive:
			rest_col = Color(0.45, 0.45, 0.52, 0.72)
		elif not selectable:
			rest_col = Color(0.76, 0.78, 0.85, 0.90)
		_node_rest_modulate[slot_id] = rest_col
		if not _is_flash_active(slot_id):
			slot_root.modulate = rest_col
	
	if sprite_rect != null:
		sprite_rect.texture = get_fighter_fullbody_texture(member)
		sprite_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	
	if shadow_rect != null:
		if is_active_turn and alive:
			shadow_rect.texture = BattleUIBuilder.get_foot_shadow_texture("active")
		elif member.has_resonance_active and alive:
			shadow_rect.texture = BattleUIBuilder.get_foot_shadow_texture("resonance")
		else:
			shadow_rect.texture = BattleUIBuilder.get_foot_shadow_texture("normal")
	
	if active_marker != null:
		active_marker.visible = is_active_turn and alive

func _refresh_single_party_card(card: Dictionary, party_idx: int, member: Combatant, is_active_turn: bool) -> void:
	var panel: PanelContainer = card.get("panel") as PanelContainer
	var portrait_frame: PanelContainer = card.get("portrait_frame") as PanelContainer
	var portrait_rect: TextureRect = card.get("portrait_rect") as TextureRect
	var name_lbl: Label = card.get("name_label") as Label
	var status_lbl: Label = card.get("status_label") as Label
	var hp_bar: ProgressBar = card.get("hp_bar") as ProgressBar
	var hp_trail_bar: ProgressBar = card.get("hp_trail_bar") as ProgressBar
	var hp_lbl: Label = card.get("hp_label") as Label
	var tension_bar_node: ProgressBar = card.get("tension_bar") as ProgressBar
	var tension_lbl: Label = card.get("tension_label") as Label
	var res_tag_lbl: Label = card.get("res_tag_label") as Label
	var res_bar: ProgressBar = card.get("res_bar") as ProgressBar
	var res_lbl: Label = card.get("res_label") as Label
	
	var alive: bool = member.is_alive()
	var highlight_active: bool = is_active_turn and alive
	var selectable: bool = alive and (_selectable_party_indices.is_empty() or _selectable_party_indices.has(party_idx))
	
	if portrait_rect != null:
		portrait_rect.texture = get_fighter_portrait_texture(member)
		portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	
	if portrait_frame != null:
		portrait_frame.add_theme_stylebox_override(
			"panel",
			InventoryVisualFactory.get_slot_style("selected" if highlight_active else "normal")
		)
	
	if panel != null:
		var panel_id: int = panel.get_instance_id()
		panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_card_style(highlight_active))
		var card_x: float = float(card.get("card_x", panel.position.x))
		var base_y: float = float(card.get("base_y", BattleUIBuilder.CARD_BASE_Y))
		var active_y: float = float(card.get("active_y", BattleUIBuilder.CARD_ACTIVE_LIFT_Y))
		panel.position = Vector2(card_x, active_y if highlight_active else base_y)
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if selectable else Control.CURSOR_ARROW
		var panel_rest_col: Color = Color.WHITE
		if not alive:
			panel_rest_col = Color(0.58, 0.58, 0.64, 0.85)
		elif not selectable:
			panel_rest_col = Color(0.76, 0.78, 0.84, 0.88)
		_node_rest_modulate[panel_id] = panel_rest_col
		if not _is_flash_active(panel_id):
			panel.modulate = panel_rest_col
	
	if name_lbl != null:
		var prefix: String = "▶ " if highlight_active else ""
		var resonance_tag: String = "✦ " if (member.has_resonance_active and alive) else ""
		var fallen_tag: String = " [ПАЛ]" if not alive else ""
		name_lbl.text = "%s%s%s%s" % [prefix, resonance_tag, member.display_name, fallen_tag]
		if highlight_active:
			name_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
		elif member.has_resonance_active and alive:
			name_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_RUNE_CYAN)
		else:
			name_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_PRIMARY)
	
	var barrier_hp: int = member.get_shield_barrier_hp()
	var hp_ratio: float = float(member.current_hp) / float(maxi(1, member.max_hp))
	var hp_fill_col: Color = InventoryVisualFactory.BAR_HP if hp_ratio <= 0.30 else Color(0.22, 0.78, 0.34, 1.0)
	_set_bar_fill_color(hp_bar, hp_fill_col)
	_update_hp_bar_animated(
		hp_bar,
		hp_trail_bar,
		member.current_hp,
		member.max_hp,
		"party_%d:%s:%d" % [party_idx, member.runtime_id, member.max_hp],
		true
	)
	if hp_lbl != null:
		var b_tag: String = "+%d" % barrier_hp if barrier_hp > 0 else ""
		hp_lbl.text = "%d/%d%s" % [member.current_hp, member.max_hp, b_tag]
	
	var t_cur: int = member.resources.get_current(BattleTypes.ResourceType.TENSION)
	var t_max: int = member.resources.get_max(BattleTypes.ResourceType.TENSION)
	_update_bar(tension_bar_node, t_cur, t_max, true)
	if tension_lbl != null:
		var t_tier: BattleTypes.TensionTier = member.resources.get_available_tension_tier()
		var stars: String = " ★★" if t_tier == BattleTypes.TensionTier.FULL_100 else (" ★" if t_tier == BattleTypes.TensionTier.HALF_50 else "")
		tension_lbl.text = "%d/%d%s" % [t_cur, t_max, stars]
	
	var work_type: BattleTypes.ResourceType = member.resources.get_working_resource_type()
	var w_cur: int = member.resources.get_current(work_type)
	var w_max: int = member.resources.get_max(work_type)
	var work_col: Color = BattleTypes.get_resource_color(work_type)
	if res_tag_lbl != null:
		res_tag_lbl.text = _get_short_resource_tag(work_type)
		res_tag_lbl.add_theme_color_override("font_color", work_col)
	if res_bar != null:
		_set_bar_fill_color(res_bar, work_col)
		_update_bar(res_bar, w_cur, w_max, true)
	if res_lbl != null:
		var fire_icon: String = " 🔥" if not member.get_triggered_flow_threshold_items().is_empty() else ""
		res_lbl.text = "%d/%d%s" % [w_cur, w_max, fire_icon]
	
	var full_st: String = _format_statuses(member)
	if status_lbl != null:
		status_lbl.text = full_st
		status_lbl.visible = not full_st.is_empty()
	if panel != null:
		var extra_lines: PackedStringArray = PackedStringArray()
		var full_res_name: String = member.resources.get_working_display_name()
		if member.resources.is_flow_mode:
			full_res_name = "%s (%s)" % [BattleTypes.HERO_FLOW_DISPLAY_NAME, BattleTypes.get_resource_display_name(work_type)]
		extra_lines.append("Ресурс: %s %d/%d" % [full_res_name, w_cur, w_max])
		if member.has_resonance_active:
			extra_lines.append("Резонанс: %s" % member.resonance_label)
		if not member.active_blessing_names.is_empty():
			extra_lines.append("Благословение: %s" % ", ".join(member.active_blessing_names))
		var extra_str: String = "\n" + "\n".join(extra_lines)
		panel.tooltip_text = "%s (%s)\nСтатусы: %s%s" % [
			member.display_name,
			member.role_title if not member.role_title.is_empty() else "Боец",
			full_st if not full_st.is_empty() else "нет",
			extra_str
		]

## Показывает или скрывает всплывающее меню из 5 кнопок над активной карточкой
func set_action_menu_visible(menu_visible: bool, active_hero: Combatant = null) -> void:
	if action_menu_container != null:
		action_menu_container.visible = menu_visible
		if menu_visible:
			_position_action_menu_for_active_card()
	
	var buttons: Array[Button] = [attack_button, skill_button, block_button, item_button, ultimate_button]
	for btn: Button in buttons:
		if btn != null:
			btn.disabled = not menu_visible
	
	if menu_visible and active_hero != null:
		if attack_button != null:
			var atk_lbl: String = "↻ Перезарядка" if active_hero.has_status(BattleTypes.StatusType.RELOAD_REQUIRED) else "⚔ Атака"
			_action_button_base_labels[attack_button.get_instance_id()] = atk_lbl
		if skill_button != null:
			skill_button.disabled = active_hero.skills.is_empty()
		if ultimate_button != null:
			var can_ult: bool = (
				active_hero.ultimate_skill != null
				and active_hero.resources.can_use_ultimate(active_hero.ultimate_skill.min_tension_tier)
			)
			ultimate_button.disabled = not can_ult
		_focused_action_button = attack_button
		_refresh_action_button_cursors()
		if attack_button != null and attack_button.is_inside_tree():
			attack_button.grab_focus()
	elif not menu_visible:
		_focused_action_button = null
		_refresh_action_button_cursors()
		for btn: Button in buttons:
			if btn != null and btn.has_focus():
				btn.release_focus()
		if is_inside_tree():
			var vp: Viewport = get_viewport()
			if vp != null:
				var focus_owner: Control = vp.gui_get_focus_owner()
				if focus_owner != null and action_menu_container != null and (focus_owner == action_menu_container or action_menu_container.is_ancestor_of(focus_owner)):
					vp.gui_release_focus()

func _position_action_menu_for_active_card() -> void:
	if action_menu_container == null or _party_cards.is_empty():
		return
	var clamped_idx: int = clampi(_active_party_index, 0, _party_cards.size() - 1)
	var card_dict: Dictionary = _party_cards[clamped_idx]
	var card_x: float = float(card_dict.get("card_x", 0.0))
	var card_center_x: float = BattleUIBuilder.PARTY_STRIP_X + card_x + BattleUIBuilder.CARD_WIDTH * 0.5
	var menu_w: float = maxf(action_menu_container.size.x, 128.0)
	var menu_x: float = clampf(card_center_x - menu_w * 0.5, 6.0, BattleUIBuilder.VIEWPORT_W - menu_w - 6.0)
	action_menu_container.position = Vector2(roundf(menu_x), 146.0)

## Отображает список навыков активного бойца с ценой и типом QTE
func show_skill_list(actor: Combatant) -> void:
	if sub_menu_container == null or actor == null:
		return
	_open_sub_menu_panel()
	
	var res_label: String = BattleTypes.HERO_FLOW_DISPLAY_NAME if actor.resources.is_flow_mode else actor.resources.get_working_display_name()
	for skill: SkillData in actor.skills:
		if skill == null:
			continue
		var btn: Button = _create_sub_menu_button("")
		var eff_cost: int = actor.get_effective_skill_cost(skill)
		var cost_text: String = ""
		if eff_cost > 0:
			cost_text = " (%d %s)" % [eff_cost, res_label]
		elif skill.is_rage_to_heal():
			cost_text = " (сжигает %s)" % res_label
		elif skill.has_tag(BattleTypes.SkillTag.SCALES_WITH_RAGE):
			cost_text = " (скейл %s)" % res_label
		var qte_tag: String = ""
		if skill.requires_qte and skill.qte_config != null and skill.qte_config.qte_type != BattleTypes.QTEType.NONE:
			qte_tag = " [%s]" % BattleTypes.get_qte_display_name(skill.qte_config.qte_type)
		btn.text = "%s%s%s" % [skill.skill_name, cost_text, qte_tag]
		btn.tooltip_text = skill.description
		var reload_blocked: bool = actor.has_status(BattleTypes.StatusType.RELOAD_REQUIRED) and skill.has_tag(BattleTypes.SkillTag.RANGED_ATTACK)
		btn.disabled = reload_blocked or not actor.resources.can_afford(skill.resource_type, eff_cost)
		var captured_skill: SkillData = skill
		btn.pressed.connect(func() -> void:
			skill_selected.emit(captured_skill)
		)
		sub_menu_container.add_child(btn)
	
	_add_cancel_button()
	_focus_first_enabled_sub_menu_button()

## Отображает список доступных боевых расходников из инвентаря
func show_item_list(entries: Array[Dictionary]) -> void:
	if sub_menu_container == null:
		return
	_is_battle_end_menu_open = false
	_open_sub_menu_panel()
	
	for entry: Dictionary in entries:
		var cons: ConsumableItemData = entry.get("item", null) as ConsumableItemData
		var cnt: int = int(entry.get("count", 0))
		if cons == null or cnt <= 0:
			continue
		var btn: Button = _create_sub_menu_button("%s x%d — %s" % [cons.display_name, cnt, cons.get_effect_summary()])
		btn.tooltip_text = cons.description
		var captured_item: ConsumableItemData = cons
		btn.pressed.connect(func() -> void:
			item_selected.emit(captured_item)
		)
		sub_menu_container.add_child(btn)
	
	_add_cancel_button()
	_focus_first_enabled_sub_menu_button()

## Отображает выбор союзника как цели (живые для обычного лечения/баффов/«Начеку», павшие — для воскрешения)
func show_ally_selection(allies: Array[Combatant]) -> void:
	if sub_menu_container == null:
		return
	_open_sub_menu_panel()
	
	for ally: Combatant in allies:
		if ally == null:
			continue
		var label_text: String = ""
		if not ally.is_alive():
			label_text = "%s [ПАЛ — 0/%d HP]" % [ally.display_name, ally.max_hp]
		else:
			var work_type: BattleTypes.ResourceType = ally.resources.get_working_resource_type()
			label_text = "%s (HP: %d/%d · %s: %d/%d)" % [
				ally.display_name,
				ally.current_hp,
				ally.max_hp,
				ally.resources.get_working_display_name(),
				ally.resources.get_current(work_type),
				ally.resources.get_max(work_type)
			]
		var btn: Button = _create_sub_menu_button(label_text)
		var captured_ally: Combatant = ally
		btn.pressed.connect(func() -> void:
			target_selected.emit(captured_ally, null)
		)
		sub_menu_container.add_child(btn)
	
	_add_cancel_button()
	_focus_first_enabled_sub_menu_button()

## Отображает доступные цели врагов и их открытые части тела (зоны атаки)
func show_target_and_part_selection(enemies: Array[Combatant]) -> void:
	if sub_menu_container == null:
		return
	_open_sub_menu_panel()
	
	for enemy: Combatant in enemies:
		if enemy == null or not enemy.is_alive():
			continue
		var targetable_parts: Array[EnemyPartState] = enemy.get_targetable_parts()
		if targetable_parts.is_empty():
			var btn: Button = _create_sub_menu_button("%s (HP: %d/%d)" % [enemy.display_name, enemy.current_hp, enemy.max_hp])
			var captured_enemy: Combatant = enemy
			btn.pressed.connect(func() -> void:
				target_selected.emit(captured_enemy, null)
			)
			sub_menu_container.add_child(btn)
		else:
			for part: EnemyPartState in targetable_parts:
				if part == null or part.data == null:
					continue
				var weak_tag: String = " [УЯЗВИМА x%.1f]" % part.data.damage_multiplier if part.data.damage_multiplier > 1.0 else ""
				var btn: Button = _create_sub_menu_button("%s — %s (HP: %d/%d, Броня: %d)%s" % [
					enemy.display_name,
					part.data.part_name,
					part.current_hp,
					part.data.max_hp,
					part.data.armor,
					weak_tag
				])
				var captured_enemy: Combatant = enemy
				var captured_part: EnemyPartState = part
				btn.pressed.connect(func() -> void:
					target_selected.emit(captured_enemy, captured_part)
				)
				sub_menu_container.add_child(btn)
	
	_add_cancel_button()
	_focus_first_enabled_sub_menu_button()

func hide_sub_menu() -> void:
	_is_battle_end_menu_open = false
	if sub_menu_container != null:
		_clear_sub_menu()
		sub_menu_container.visible = false
	if sub_menu_scroll != null:
		sub_menu_scroll.visible = false
	if _sub_menu_panel != null:
		_sub_menu_panel.visible = false

func show_battle_end_options(is_overworld_battle: bool) -> void:
	set_qte_active(false)
	set_action_menu_visible(false)
	if sub_menu_container == null:
		return
	_open_sub_menu_panel()
	_is_battle_end_menu_open = true
	
	var action_id: String = "return_to_world" if is_overworld_battle else "restart_sandbox"
	var action_btn: Button = _create_sub_menu_button(
		"Вернуться в мир" if is_overworld_battle else "Повторить бой (Sandbox)",
		true
	)
	action_btn.custom_minimum_size = Vector2(220.0, 28.0)
	action_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_btn.add_theme_font_size_override("font_size", 10)
	action_btn.pressed.connect(func() -> void:
		battle_end_action_selected.emit(action_id)
	)
	sub_menu_container.add_child(action_btn)
	if action_btn.is_inside_tree():
		action_btn.call_deferred("grab_focus")

func _open_sub_menu_panel() -> void:
	_clear_sub_menu()
	if _sub_menu_panel != null:
		_sub_menu_panel.visible = true
	if sub_menu_scroll != null:
		sub_menu_scroll.visible = true
	if sub_menu_container != null:
		sub_menu_container.visible = true

func _create_sub_menu_button(p_text: String, gold_accent: bool = false) -> Button:
	var btn: Button = Button.new()
	btn.text = p_text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", 9)
	btn.custom_minimum_size = Vector2(0.0, 20.0)
	InventoryVisualFactory.style_iron_button(btn, gold_accent)
	return btn

func _focus_first_enabled_sub_menu_button() -> void:
	if sub_menu_container == null:
		return
	for child: Node in sub_menu_container.get_children():
		if child is Button:
			var btn: Button = child as Button
			if not btn.disabled and btn.is_inside_tree():
				btn.call_deferred("grab_focus")
				return

func set_log_text(message: String) -> void:
	if combat_log_label == null:
		return
	var trimmed: String = message.strip_edges()
	if trimmed.is_empty():
		return
	
	if _log_history.size() >= maxi(1, max_log_lines):
		_log_history.remove_at(0)
	_log_history.append(trimmed)
	
	combat_log_label.bbcode_enabled = true
	combat_log_label.text = trimmed
	combat_log_label.tooltip_text = "\n".join(_log_history)
	if _log_tween != null and _log_tween.is_valid():
		_log_tween.kill()
	
	var total_chars: int = combat_log_label.get_total_character_count()
	if not is_inside_tree() or typewriter_duration <= 0.0 or total_chars <= 0:
		combat_log_label.visible_characters = -1
		return
	
	combat_log_label.visible_characters = 0
	_log_tween = create_tween()
	_log_tween.tween_property(combat_log_label, "visible_characters", total_chars, typewriter_duration)

func show_telegraph_banner(warning: String) -> void:
	if telegraph_banner_label == null:
		return
	telegraph_banner_label.text = "⚠ " + warning
	telegraph_banner_label.visible = true

func clear_telegraph_banner() -> void:
	if telegraph_banner_label == null:
		return
	telegraph_banner_label.text = ""
	telegraph_banner_label.visible = false

func get_qte_container() -> Control:
	return qte_slot_container if qte_slot_container != null else self

func _clear_sub_menu() -> void:
	if sub_menu_container == null:
		return
	for child: Node in sub_menu_container.get_children():
		child.queue_free()

func _add_cancel_button() -> void:
	if sub_menu_container == null:
		return
	var back_btn: Button = _create_sub_menu_button("← Назад", false)
	back_btn.pressed.connect(func() -> void:
		cancel_requested.emit()
	)
	sub_menu_container.add_child(back_btn)

func _set_bar_fill_color(bar: ProgressBar, color: Color) -> void:
	if bar == null:
		return
	bar.add_theme_stylebox_override("fill", InventoryVisualFactory.get_bar_fill_style(color))

func _get_short_resource_tag(res_type: BattleTypes.ResourceType) -> String:
	match res_type:
		BattleTypes.ResourceType.MANA:
			return "МН"
		BattleTypes.ResourceType.RAGE:
			return "ЯР"
		BattleTypes.ResourceType.HAMINGJA:
			return "ХМ"
		BattleTypes.ResourceType.TENSION:
			return "УЛ"
		_:
			return "ЭН"

func _update_bar(bar: ProgressBar, current_val: int, max_val: int, show_bar: bool) -> void:
	if bar == null:
		return
	bar.visible = show_bar
	bar.max_value = float(maxi(1, max_val))
	bar.value = float(clampi(current_val, 0, maxi(1, max_val)))

func _format_enemy_parts(enemy: Combatant) -> String:
	if enemy == null or enemy.parts.is_empty():
		return ""
	var lines: PackedStringArray = PackedStringArray()
	var staggered: bool = enemy.is_staggered() or enemy.has_status(BattleTypes.StatusType.KNOCKED_DOWN)
	var telegraphing: bool = enemy.is_telegraphing()
	for part: EnemyPartState in enemy.parts:
		if part == null or part.data == null:
			continue
		var can_hit: bool = part.is_targetable(staggered, telegraphing)
		if part.is_broken and not part.data.stay_targetable_when_broken:
			lines.append("%s: [СЛОМАНО]" % part.data.part_name)
		elif can_hit:
			var tag: String = " [x%.1f!]" % part.data.damage_multiplier if part.data.damage_multiplier > 1.0 else ""
			lines.append("%s: %d/%d%s" % [part.data.part_name, part.current_hp, part.data.max_hp, tag])
		else:
			lines.append("%s: [закрыта]" % part.data.part_name)
	return "\n".join(lines)

func _apply_built_ui(built: Dictionary) -> void:
	if built.is_empty():
		return
	var cards_var: Variant = built.get("party_cards", [])
	_party_cards.clear()
	if cards_var is Array:
		for item: Variant in cards_var:
			if item is Dictionary:
				_party_cards.append(item as Dictionary)
	var arena_var: Variant = built.get("party_arena_slots", [])
	_party_arena_slots.clear()
	if arena_var is Array:
		for slot_item: Variant in arena_var:
			if slot_item is Dictionary:
				_party_arena_slots.append(slot_item as Dictionary)
	_arena_container = built.get("arena_container") as Control
	if _arena_container != null:
		_arena_container_base_pos = _arena_container.position
	_floating_text_layer = built.get("floating_text_layer") as Control
	_enemy_hp_trail_bar = built.get("enemy_hp_trail_bar") as ProgressBar
	_player_hp_trail_bar = built.get("player_hp_trail_bar") as ProgressBar
	_sub_menu_panel = built.get("sub_menu_panel") as PanelContainer
	_qte_backdrop_panel = built.get("qte_backdrop_panel") as PanelContainer
	_arena_background_rect = built.get("arena_background_rect") as TextureRect
	_arena_dim_overlay = built.get("arena_dim_overlay") as ColorRect
	_arena_horizon_rect = built.get("arena_horizon") as ColorRect
	_arena_ground_rect = built.get("arena_ground") as ColorRect
	_enemy_shadow_rect = built.get("enemy_shadow_rect") as TextureRect
	_enemy_fallback_rect = built.get("enemy_fallback_rect") as ColorRect
	if attack_button == null: attack_button = built.get("attack_button") as Button
	if skill_button == null: skill_button = built.get("skill_button") as Button
	if block_button == null: block_button = built.get("block_button") as Button
	if item_button == null: item_button = built.get("item_button") as Button
	if ultimate_button == null: ultimate_button = built.get("ultimate_button") as Button
	if action_menu_container == null: action_menu_container = built.get("action_menu_container") as Control
	if sub_menu_scroll == null: sub_menu_scroll = built.get("sub_menu_scroll") as ScrollContainer
	if sub_menu_container == null: sub_menu_container = built.get("sub_menu_container") as VBoxContainer
	if qte_slot_container == null: qte_slot_container = built.get("qte_slot_container") as Control
	if player_name_label == null: player_name_label = built.get("player_name_label") as Label
	if player_hp_bar == null: player_hp_bar = built.get("player_hp_bar") as ProgressBar
	if player_hp_label == null: player_hp_label = built.get("player_hp_label") as Label
	if working_resource_bar == null: working_resource_bar = built.get("working_resource_bar") as ProgressBar
	if working_resource_value_label == null: working_resource_value_label = built.get("working_resource_value_label") as Label
	if tension_bar == null: tension_bar = built.get("tension_bar") as ProgressBar
	if tension_value_label == null: tension_value_label = built.get("tension_value_label") as Label
	if player_statuses_label == null: player_statuses_label = built.get("player_statuses_label") as Label
	if enemy_name_label == null: enemy_name_label = built.get("enemy_name_label") as Label
	if enemy_hp_bar == null: enemy_hp_bar = built.get("enemy_hp_bar") as ProgressBar
	if enemy_hp_label == null: enemy_hp_label = built.get("enemy_hp_label") as Label
	if enemy_parts_label == null: enemy_parts_label = built.get("enemy_parts_label") as Label
	if enemy_statuses_label == null: enemy_statuses_label = built.get("enemy_statuses_label") as Label
	if enemy_visual_rect == null: enemy_visual_rect = built.get("enemy_visual_rect") as TextureRect
	if enemy_visual_rect != null:
		_enemy_visual_base_pos = enemy_visual_rect.position
	if telegraph_banner_label == null: telegraph_banner_label = built.get("telegraph_banner_label") as Label
	if combat_log_label == null: combat_log_label = built.get("combat_log_label") as RichTextLabel
	_bind_party_click_handlers()

func _bind_party_click_handlers() -> void:
	for i: int in range(_party_cards.size()):
		var card_panel: PanelContainer = _party_cards[i].get("panel") as PanelContainer
		if card_panel != null:
			var cb_card: Callable = _on_party_control_gui_input.bind(i)
			if not card_panel.gui_input.is_connected(cb_card):
				card_panel.gui_input.connect(cb_card)
	for i: int in range(_party_arena_slots.size()):
		var slot_root: Control = _party_arena_slots[i].get("root") as Control
		if slot_root != null:
			var cb_slot: Callable = _on_party_control_gui_input.bind(i)
			if not slot_root.gui_input.is_connected(cb_slot):
				slot_root.gui_input.connect(cb_slot)

func _on_party_control_gui_input(event: InputEvent, party_idx: int) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			get_viewport().set_input_as_handled()
			party_member_clicked.emit(party_idx)

func _pick_display_enemy(enemies: Array[Combatant]) -> Combatant:
	for enemy: Combatant in enemies:
		if enemy != null and enemy.is_alive():
			return enemy
	return enemies[0] if not enemies.is_empty() else null

func _refresh_enemy_visual(enemy: Combatant) -> void:
	var sprite_tex: Texture2D = _resolve_enemy_sprite(enemy)
	var alive: bool = enemy != null and enemy.is_alive()
	if enemy_visual_rect != null:
		var enemy_node_id: int = enemy_visual_rect.get_instance_id()
		enemy_visual_rect.texture = sprite_tex
		enemy_visual_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var rest_col: Color = Color.WHITE if alive else Color(0.55, 0.55, 0.62, 0.72)
		_node_rest_modulate[enemy_node_id] = rest_col
		if not _is_flash_active(enemy_node_id):
			enemy_visual_rect.modulate = rest_col
	if _enemy_fallback_rect != null:
		_enemy_fallback_rect.visible = sprite_tex == null
		if sprite_tex == null and enemy != null:
			_enemy_fallback_rect.color = enemy.sprite_color
	if _enemy_shadow_rect != null:
		_enemy_shadow_rect.visible = enemy != null
		_enemy_shadow_rect.modulate = Color.WHITE if alive else Color(1.0, 1.0, 1.0, 0.45)

func _resolve_enemy_sprite(enemy: Combatant) -> Texture2D:
	if enemy == null:
		return null
	if enemy.source_enemy_data != null and enemy.source_enemy_data.battle_sprite != null:
		return enemy.source_enemy_data.battle_sprite
	
	var candidates: Array[String] = []
	var raw_ids: Array[String] = []
	if enemy.source_enemy_data != null and not enemy.source_enemy_data.enemy_id.strip_edges().is_empty():
		raw_ids.append(enemy.source_enemy_data.enemy_id.strip_edges().to_lower())
	if not enemy.runtime_id.strip_edges().is_empty():
		raw_ids.append(enemy.runtime_id.strip_edges().to_lower())
	
	var lower_name: String = enemy.display_name.strip_edges().to_lower()
	var is_forest_spirit: bool = lower_name.contains("лесной дух")
	for raw_id: String in raw_ids:
		if raw_id == "wild_forest_spirit" or raw_id == "forest_spirit":
			is_forest_spirit = true
			break
	if is_forest_spirit:
		candidates.append("res://assets/battle/enemies/forest_spirit.png")
	
	for raw_id: String in raw_ids:
		var path: String = "res://assets/battle/enemies/%s.png" % raw_id
		if not candidates.has(path):
			candidates.append(path)
	
	for path: String in candidates:
		if _enemy_sprite_cache.has(path):
			var cached_tex: Texture2D = _enemy_sprite_cache[path] as Texture2D
			if cached_tex != null:
				return cached_tex
			continue
		var loaded_tex: Texture2D = BattleUIBuilder.load_texture_safe(path)
		_enemy_sprite_cache[path] = loaded_tex
		if loaded_tex != null:
			return loaded_tex
	
	return null

func _format_statuses(combatant: Combatant) -> String:
	if combatant == null:
		return ""
	var parts: PackedStringArray = PackedStringArray()
	if combatant.is_blocking:
		parts.append("БЛОК")
	for st: StatusEffectInstance in combatant.statuses:
		if st.status_type == BattleTypes.StatusType.SHIELD_BARRIER:
			parts.append("Барьер:%d" % st.barrier_hp)
			continue
		var stack_part: String = " x%d" % st.stacks if st.stacks > 1 else ""
		var turn_part: String = "∞" if st.is_permanent_in_battle else str(st.remaining_turns)
		parts.append("%s%s(%s)" % [BattleTypes.get_status_display_name(st.status_type), stack_part, turn_part])
	return ", ".join(parts)

## Сбрасывает активные визуальные эффекты (при рестарте песочницы или начале нового боя)
func reset_visual_effects(clear_floating_texts: bool = false) -> void:
	_impact_sequence_id += 1
	_kill_all_active_tweens()
	_hp_bar_last_values.clear()
	_hp_bar_owner_keys.clear()
	_lunge_active_nodes.clear()
	if is_instance_valid(_arena_container):
		_arena_container.position = Vector2(roundf(_arena_container_base_pos.x), roundf(_arena_container_base_pos.y))
	if is_instance_valid(enemy_visual_rect):
		enemy_visual_rect.position = Vector2(roundf(_enemy_visual_base_pos.x), roundf(_enemy_visual_base_pos.y))
		var e_id: int = enemy_visual_rect.get_instance_id()
		enemy_visual_rect.modulate = _node_rest_modulate.get(e_id, Color.WHITE) as Color
	for slot: Dictionary in _party_arena_slots:
		var slot_root: Control = slot.get("root") as Control
		if is_instance_valid(slot_root):
			var base_pos: Vector2 = slot.get("base_pos", Vector2.ZERO) as Vector2
			slot_root.position = Vector2(roundf(base_pos.x), roundf(base_pos.y))
			slot_root.modulate = _node_rest_modulate.get(slot_root.get_instance_id(), Color.WHITE) as Color
	for card: Dictionary in _party_cards:
		var panel: PanelContainer = card.get("panel") as PanelContainer
		if is_instance_valid(panel):
			panel.modulate = _node_rest_modulate.get(panel.get_instance_id(), Color.WHITE) as Color
	if clear_floating_texts and is_instance_valid(_floating_text_layer):
		for child: Node in _floating_text_layer.get_children():
			child.queue_free()

## Возвращает точку появления всплывающего текста над спрайтом противника
func get_enemy_impact_pos() -> Vector2:
	if is_instance_valid(enemy_visual_rect):
		return Vector2(
			roundf(_enemy_visual_base_pos.x + enemy_visual_rect.size.x * 0.5),
			roundf(_enemy_visual_base_pos.y + 26.0)
		)
	return Vector2(468.0, 130.0)

## Возвращает точку появления всплывающего текста над спрайтом бойца отряда
func get_party_impact_pos(party_index: int) -> Vector2:
	if party_index >= 0 and party_index < _party_arena_slots.size():
		var slot: Dictionary = _party_arena_slots[party_index]
		var base_pos: Vector2 = slot.get("base_pos", Vector2.ZERO) as Vector2
		return Vector2(roundf(base_pos.x + 22.0), roundf(base_pos.y + 8.0))
	return Vector2(180.0, 140.0)

## Создаёт всплывающие цифры урона, критов, лечения, блока и статусов поверх арены
func spawn_floating_text(world_pos: Vector2, text: String, style_type: String) -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var clean_text: String = text.strip_edges()
	if clean_text.is_empty():
		return
	var parent_layer: Control = _floating_text_layer if is_instance_valid(_floating_text_layer) else self
	
	var lbl: Label = Label.new()
	lbl.text = clean_text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		lbl.theme = px_theme
	var px_font: Font = InventoryVisualFactory.get_pixel_font()
	if px_font != null:
		lbl.add_theme_font_override("font", px_font)
	
	var style_lc: String = style_type.strip_edges().to_lower()
	var font_col: Color = Color("#f4f1ea")
	var font_sz: int = 10
	var rise_px: float = 28.0
	var jitter_x: float = randf_range(-8.0, 8.0)
	var duration: float = 1.05
	var is_crit_style: bool = (style_lc == "crit")
	
	match style_lc:
		"crit":
			font_col = Color("#ffd15c")
			font_sz = 11
			rise_px = 28.0
			jitter_x = randf_range(-5.0, 5.0)
		"heal":
			font_col = Color("#6ee787")
			font_sz = 10
			rise_px = 28.0
			jitter_x = randf_range(-5.0, 5.0)
			duration = 1.05
		"block", "miss":
			font_col = Color("#9fb0c7")
			font_sz = 9
			rise_px = 24.0
			jitter_x = randf_range(-6.0, 6.0)
			duration = 1.05
		_:
			if style_lc.begins_with("status"):
				font_col = _resolve_status_text_color(style_lc, clean_text.to_upper())
				font_sz = 8
				rise_px = 26.0
				jitter_x = randf_range(-6.0, 6.0)
				duration = 1.10
	
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_color", font_col)
	lbl.add_theme_constant_override("outline_size", 1)
	lbl.add_theme_color_override("font_outline_color", Color("#121721"))
	parent_layer.add_child(lbl)
	lbl.reset_size()
	
	var lbl_size: Vector2 = lbl.size
	if lbl_size.x <= 1.0:
		lbl_size = lbl.get_combined_minimum_size()
	var start_x: float = clampf(
		roundf(world_pos.x - lbl_size.x * 0.5 + jitter_x),
		6.0,
		BattleUIBuilder.VIEWPORT_W - lbl_size.x - 6.0
	)
	var start_y: float = clampf(
		roundf(world_pos.y - lbl_size.y * 0.5),
		28.0,
		BattleUIBuilder.VIEWPORT_H - lbl_size.y - 6.0
	)
	var start_pos: Vector2 = Vector2(start_x, start_y)
	var end_y: float = maxf(26.0, start_y - rise_px)
	lbl.position = start_pos
	lbl.pivot_offset = Vector2(roundf(lbl_size.x * 0.5), roundf(lbl_size.y * 0.5))
	
	var tw: Tween = lbl.create_tween()
	if is_crit_style:
		lbl.scale = Vector2(1.25, 1.25)
		tw.set_parallel(true)
		tw.tween_property(lbl, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(t: float) -> void:
			if not is_instance_valid(lbl):
				return
			lbl.position = Vector2(start_pos.x, roundf(lerpf(start_pos.y, end_y, t)))
		, 0.0, 1.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.set_parallel(false)
		tw.tween_interval(0.28)
		tw.tween_property(lbl, "modulate:a", 0.0, 0.50).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	else:
		tw.set_parallel(true)
		tw.tween_method(func(t: float) -> void:
			if not is_instance_valid(lbl):
				return
			lbl.position = Vector2(start_pos.x, roundf(lerpf(start_pos.y, end_y, t)))
		, 0.0, 1.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(lbl, "modulate:a", 0.0, duration * 0.45).set_delay(duration * 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.set_parallel(false)
	tw.tween_callback(lbl.queue_free)

## Проигрывает выпад атакующего, вспышку, хитстоп, тряску, звук и каскад всплывающих цифр
func play_attack_impact(
	attacker_index: int,
	is_player_attacker: bool,
	target_indices: Array[int],
	damage_events: Array[Dictionary],
	on_impact: Callable = Callable()
) -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		if on_impact.is_valid():
			on_impact.call()
		return
	
	_impact_sequence_id += 1
	var seq_id: int = _impact_sequence_id
	
	var attacker_node: Control = null
	var attacker_start_pos: Vector2 = Vector2.ZERO
	var windup_delta_x: float = 0.0
	var windup_dur: float = 0.07
	var lunge_delta_x: float = 0.0
	var lunge_in_dur: float = 0.13
	var lunge_out_dur: float = 0.20
	
	if is_player_attacker:
		if attacker_index >= 0 and attacker_index < _party_arena_slots.size():
			attacker_node = _party_arena_slots[attacker_index].get("root") as Control
		windup_delta_x = -4.0
		lunge_delta_x = 22.0
		lunge_in_dur = 0.13
		lunge_out_dur = 0.20
	else:
		attacker_node = enemy_visual_rect
		windup_delta_x = 5.0
		lunge_delta_x = -24.0
		lunge_in_dur = 0.15
		lunge_out_dur = 0.22
	
	var attacker_id: int = -1
	if is_instance_valid(attacker_node):
		attacker_id = attacker_node.get_instance_id()
		attacker_start_pos = Vector2(roundf(attacker_node.position.x), roundf(attacker_node.position.y))
		_lunge_active_nodes[attacker_id] = true
		var windup_pos: Vector2 = Vector2(roundf(attacker_start_pos.x + windup_delta_x), attacker_start_pos.y)
		var lunge_target_pos: Vector2 = Vector2(roundf(attacker_start_pos.x + lunge_delta_x), attacker_start_pos.y)
		var lunge_tw: Tween = create_tween()
		lunge_tw.tween_method(func(t: float) -> void:
			if not is_instance_valid(attacker_node):
				return
			attacker_node.position = Vector2(roundf(lerpf(attacker_start_pos.x, windup_pos.x, t)), attacker_start_pos.y)
		, 0.0, 1.0, windup_dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		lunge_tw.tween_method(func(t: float) -> void:
			if not is_instance_valid(attacker_node):
				return
			attacker_node.position = Vector2(roundf(lerpf(windup_pos.x, lunge_target_pos.x, t)), attacker_start_pos.y)
		, 0.0, 1.0, lunge_in_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		await lunge_tw.finished
		if not is_instance_valid(self) or not is_inside_tree() or seq_id != _impact_sequence_id:
			_lunge_active_nodes.erase(attacker_id)
			return
	
	if on_impact.is_valid():
		on_impact.call()
	
	var events_to_play: Array[Dictionary] = damage_events
	if events_to_play.is_empty() and not target_indices.is_empty():
		events_to_play = []
		for t_idx: int in target_indices:
			events_to_play.append({"target_index": t_idx, "damage": 0})
	
	for ev_idx: int in range(events_to_play.size()):
		if ev_idx > 0:
			await get_tree().create_timer(0.15).timeout
			if not is_instance_valid(self) or not is_inside_tree() or seq_id != _impact_sequence_id:
				if attacker_id >= 0:
					_lunge_active_nodes.erase(attacker_id)
				return
		
		var ev: Dictionary = events_to_play[ev_idx]
		var fallback_t_idx: int = target_indices[0] if not target_indices.is_empty() else 0
		var t_idx: int = int(ev.get("target_index", fallback_t_idx))
		var dmg: int = int(ev.get("damage", 0))
		var is_crit: bool = bool(ev.get("is_crit", false))
		var missed: bool = bool(ev.get("missed", false))
		var is_blocked: bool = bool(ev.get("is_blocked", false))
		var block_ratio: float = float(ev.get("block_ratio", 0.0))
		var guard_broken: bool = bool(ev.get("guard_broken", false))
		var absorbed: int = int(ev.get("absorbed", 0))
		var heavy_hit: bool = bool(ev.get("heavy_hit", false))
		var status_type: int = int(ev.get("status_type", -1))
		var status_text: String = str(ev.get("status_text", "")).strip_edges()
		var extra_text: String = str(ev.get("extra_text", "")).strip_edges()
		var extra_style: String = str(ev.get("extra_style", "block"))
		
		var impact_pos: Vector2 = get_enemy_impact_pos() if is_player_attacker else get_party_impact_pos(t_idx)
		var cascade_offset: Vector2 = Vector2(0.0, float(ev_idx % 3) * -6.0)
		
		if missed:
			play_battle_sfx("miss")
			spawn_floating_text(impact_pos + cascade_offset, "ПРОМАХ", "miss")
			continue
		
		var flash_col: Color = Color(2.2, 2.2, 2.2, 1.0)
		if is_crit:
			flash_col = Color(2.4, 2.0, 1.1, 1.0)
		elif status_type >= 0:
			flash_col = _get_status_flash_color(status_type)
		elif is_blocked and dmg <= 0:
			flash_col = Color(1.4, 1.6, 2.0, 1.0)
		
		var flash_hold: float = 0.16 if is_crit else 0.12
		var flash_fade: float = 0.14
		if is_player_attacker:
			if is_instance_valid(enemy_visual_rect):
				_flash_node(enemy_visual_rect, flash_col, flash_hold, flash_fade)
				_shake_node_x(enemy_visual_rect, _enemy_visual_base_pos, 6.0, 0.28, false)
		else:
			if t_idx >= 0 and t_idx < _party_arena_slots.size():
				var hero_slot_root: Control = _party_arena_slots[t_idx].get("root") as Control
				if is_instance_valid(hero_slot_root):
					_flash_node(hero_slot_root, flash_col, flash_hold, flash_fade)
			if t_idx >= 0 and t_idx < _party_cards.size():
				var card_panel: PanelContainer = _party_cards[t_idx].get("panel") as PanelContainer
				if is_instance_valid(card_panel):
					_flash_node(card_panel, flash_col, flash_hold, flash_fade)
			if is_instance_valid(_arena_container):
				var shake_amp: float = 5.0 if (is_crit or guard_broken) else (2.0 if (is_blocked and dmg <= 0) else 4.0)
				_shake_node_x(_arena_container, _arena_container_base_pos, shake_amp, 0.25, true)
		
		if guard_broken:
			play_battle_sfx("guard_break")
		elif is_crit:
			play_battle_sfx("crit")
		elif is_blocked and (dmg <= 0 or block_ratio >= 0.6):
			play_battle_sfx("block")
		else:
			play_battle_sfx("hit")
		
		if guard_broken:
			spawn_floating_text(impact_pos + Vector2(0.0, -14.0), "ПРОБИТИЕ!", "crit")
		
		if dmg > 0:
			var dmg_style: String = "crit" if is_crit else "damage"
			var dmg_str: String = "-%d!" % dmg if is_crit else "-%d" % dmg
			spawn_floating_text(impact_pos + cascade_offset, dmg_str, dmg_style)
			if is_blocked:
				spawn_floating_text(impact_pos + Vector2(16.0, 8.0), "БЛОК %d%%" % roundi(block_ratio * 100.0), "block")
			elif absorbed > 0:
				spawn_floating_text(impact_pos + Vector2(16.0, 8.0), "БАРЬЕР -%d" % absorbed, "block")
		elif is_blocked:
			var blk_lbl: String = "БЛОК" if block_ratio >= 0.99 or block_ratio <= 0.0 else "БЛОК %d%%" % roundi(block_ratio * 100.0)
			spawn_floating_text(impact_pos + cascade_offset, blk_lbl, "block")
		elif absorbed > 0:
			spawn_floating_text(impact_pos + cascade_offset, "БАРЬЕР -%d" % absorbed, "block")
		elif not extra_text.is_empty():
			spawn_floating_text(impact_pos + cascade_offset, extra_text, extra_style)
		
		if not status_text.is_empty():
			spawn_floating_text(impact_pos + Vector2(0.0, -18.0), status_text.to_upper(), _get_status_style_key(status_type))
		
		var hitstop_dur: float = 0.11 if (is_crit or guard_broken or heavy_hit) else 0.07
		await get_tree().create_timer(hitstop_dur).timeout
		if not is_instance_valid(self) or not is_inside_tree() or seq_id != _impact_sequence_id:
			if attacker_id >= 0:
				_lunge_active_nodes.erase(attacker_id)
			return
	
	if is_instance_valid(attacker_node) and attacker_id >= 0:
		var ret_from: Vector2 = Vector2(roundf(attacker_node.position.x), roundf(attacker_node.position.y))
		var return_tw: Tween = create_tween()
		return_tw.tween_method(func(t: float) -> void:
			if not is_instance_valid(attacker_node):
				return
			attacker_node.position = Vector2(roundf(lerpf(ret_from.x, attacker_start_pos.x, t)), attacker_start_pos.y)
		, 0.0, 1.0, lunge_out_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		await return_tw.finished
		_lunge_active_nodes.erase(attacker_id)
		if is_instance_valid(attacker_node):
			attacker_node.position = attacker_start_pos

## Визуальный и звуковой отклик для тиков DoT и регенерации в конце раунда
func play_status_tick_feedback(
	target_index: int,
	is_player_target: bool,
	status_type: int,
	damage: int,
	heal_amount: int = 0
) -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var impact_pos: Vector2 = get_party_impact_pos(target_index) if is_player_target else get_enemy_impact_pos()
	if heal_amount > 0:
		play_battle_sfx("heal")
		spawn_floating_text(impact_pos, "+%d" % heal_amount, "heal")
		if is_player_target and target_index >= 0 and target_index < _party_arena_slots.size():
			var slot_root: Control = _party_arena_slots[target_index].get("root") as Control
			if is_instance_valid(slot_root):
				_flash_node(slot_root, Color(0.9, 1.9, 1.1, 1.0), 0.07, 0.14)
		return
	
	if damage <= 0:
		return
	play_battle_sfx("dot")
	var tint_col: Color = _get_status_flash_color(status_type)
	if is_player_target:
		if target_index >= 0 and target_index < _party_arena_slots.size():
			var hero_root: Control = _party_arena_slots[target_index].get("root") as Control
			if is_instance_valid(hero_root):
				_flash_node(hero_root, tint_col, 0.07, 0.12)
		if target_index >= 0 and target_index < _party_cards.size():
			var card_panel: PanelContainer = _party_cards[target_index].get("panel") as PanelContainer
			if is_instance_valid(card_panel):
				_flash_node(card_panel, tint_col, 0.07, 0.12)
		if is_instance_valid(_arena_container):
			_shake_node_x(_arena_container, _arena_container_base_pos, 2.0, 0.12, true)
	else:
		if is_instance_valid(enemy_visual_rect):
			_flash_node(enemy_visual_rect, tint_col, 0.07, 0.12)
			_shake_node_x(enemy_visual_rect, _enemy_visual_base_pos, 3.0, 0.14, false)
	
	spawn_floating_text(impact_pos, "-%d" % damage, "damage")
	if status_type >= 0:
		var st_name: String = BattleTypes.get_status_display_name(status_type as BattleTypes.StatusType).to_upper()
		spawn_floating_text(impact_pos + Vector2(0.0, -14.0), st_name, _get_status_style_key(status_type))

## Воспроизводит короткий звук боя через AudioManager (если присутствует) или встроенный 8-bit синтезатор
func play_battle_sfx(sfx_id: String) -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", sfx_id)
		return
	_ensure_sfx_player()
	if _sfx_player == null:
		return
	var wav: AudioStreamWAV = _get_or_create_8bit_sfx(sfx_id)
	if wav != null:
		_sfx_player.stream = wav
		_sfx_player.play()

func _update_hp_bar_animated(
	bar: ProgressBar,
	trail_bar: ProgressBar,
	current_val: int,
	max_val: int,
	owner_key: String,
	show_bar: bool
) -> void:
	if bar == null:
		return
	var safe_max: int = maxi(1, max_val)
	var clamped_val: int = clampi(current_val, 0, safe_max)
	var bar_id: int = bar.get_instance_id()
	
	bar.visible = show_bar
	bar.max_value = float(safe_max)
	if trail_bar != null:
		trail_bar.visible = show_bar
		trail_bar.max_value = float(safe_max)
	
	var prev_owner: String = str(_hp_bar_owner_keys.get(bar_id, ""))
	var is_first_or_new_owner: bool = (not _hp_bar_last_values.has(bar_id)) or (prev_owner != owner_key)
	if is_first_or_new_owner or not is_inside_tree():
		_kill_single_tween(_hp_main_tweens, bar_id)
		_kill_single_tween(_hp_trail_tweens, bar_id)
		bar.value = float(clamped_val)
		if trail_bar != null:
			trail_bar.value = float(clamped_val)
		_hp_bar_last_values[bar_id] = clamped_val
		_hp_bar_owner_keys[bar_id] = owner_key
		return
	
	var prev_val: int = int(_hp_bar_last_values[bar_id])
	_hp_bar_last_values[bar_id] = clamped_val
	_hp_bar_owner_keys[bar_id] = owner_key
	
	if clamped_val == prev_val:
		return
	
	_kill_single_tween(_hp_main_tweens, bar_id)
	_kill_single_tween(_hp_trail_tweens, bar_id)
	
	if clamped_val < prev_val:
		if trail_bar != null:
			trail_bar.value = maxf(trail_bar.value, float(prev_val))
		var main_tw: Tween = create_tween()
		main_tw.tween_property(bar, "value", float(clamped_val), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_hp_main_tweens[bar_id] = main_tw
		if trail_bar != null:
			var trail_tw: Tween = create_tween()
			trail_tw.tween_interval(0.42)
			trail_tw.tween_property(trail_bar, "value", float(clamped_val), 0.40).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			_hp_trail_tweens[bar_id] = trail_tw
	else:
		var heal_tw: Tween = create_tween()
		heal_tw.tween_property(bar, "value", float(clamped_val), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_hp_main_tweens[bar_id] = heal_tw
		if trail_bar != null:
			var heal_trail_tw: Tween = create_tween()
			heal_trail_tw.tween_property(trail_bar, "value", float(clamped_val), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_hp_trail_tweens[bar_id] = heal_trail_tw

func _flash_node(node: CanvasItem, flash_color: Color, hold_duration: float = 0.12, return_duration: float = 0.14) -> void:
	if not is_instance_valid(node) or not is_inside_tree():
		return
	var node_id: int = node.get_instance_id()
	_kill_single_tween(_flash_tweens, node_id)
	if not _node_rest_modulate.has(node_id):
		_node_rest_modulate[node_id] = node.modulate
	node.modulate = flash_color
	var tw: Tween = create_tween()
	tw.tween_interval(hold_duration)
	tw.tween_method(func(t: float) -> void:
		if not is_instance_valid(node):
			return
		var rest_col: Color = _node_rest_modulate.get(node_id, Color.WHITE) as Color
		node.modulate = flash_color.lerp(rest_col, t)
	, 0.0, 1.0, return_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		_flash_tweens.erase(node_id)
		if is_instance_valid(node):
			node.modulate = _node_rest_modulate.get(node_id, Color.WHITE) as Color
	)
	_flash_tweens[node_id] = tw

func _shake_node_x(node: Control, base_pos: Vector2, amplitude: float, duration: float, is_arena: bool) -> void:
	if not is_instance_valid(node) or not is_inside_tree():
		return
	if is_arena:
		if _arena_shake_tween != null and _arena_shake_tween.is_valid():
			_arena_shake_tween.kill()
	else:
		if _enemy_shake_tween != null and _enemy_shake_tween.is_valid():
			_enemy_shake_tween.kill()
	
	var snapped_base: Vector2 = Vector2(roundf(base_pos.x), roundf(base_pos.y))
	var tw: Tween = create_tween()
	tw.tween_method(func(progress: float) -> void:
		if not is_instance_valid(node):
			return
		var decay: float = clampf(1.0 - progress, 0.0, 1.0)
		var offset_x: float = roundf(sin(progress * TAU * 4.5) * amplitude * decay)
		node.position = Vector2(roundf(snapped_base.x + offset_x), snapped_base.y)
	, 0.0, 1.0, duration)
	tw.tween_callback(func() -> void:
		if is_instance_valid(node):
			node.position = snapped_base
	)
	if is_arena:
		_arena_shake_tween = tw
	else:
		_enemy_shake_tween = tw

func _is_flash_active(node_id: int) -> bool:
	if not _flash_tweens.has(node_id):
		return false
	var tw: Tween = _flash_tweens[node_id] as Tween
	return tw != null and tw.is_valid()

func _kill_single_tween(dict: Dictionary, key: int) -> void:
	if not dict.has(key):
		return
	var tw: Tween = dict[key] as Tween
	if tw != null and tw.is_valid():
		tw.kill()
	dict.erase(key)

func _kill_tween_dict(dict: Dictionary) -> void:
	for key: Variant in dict.keys():
		var tw: Tween = dict[key] as Tween
		if tw != null and tw.is_valid():
			tw.kill()
	dict.clear()

func _kill_all_active_tweens() -> void:
	if _log_tween != null and _log_tween.is_valid():
		_log_tween.kill()
	_log_tween = null
	if _enemy_shake_tween != null and _enemy_shake_tween.is_valid():
		_enemy_shake_tween.kill()
	_enemy_shake_tween = null
	if _arena_shake_tween != null and _arena_shake_tween.is_valid():
		_arena_shake_tween.kill()
	_arena_shake_tween = null
	_kill_tween_dict(_hp_main_tweens)
	_kill_tween_dict(_hp_trail_tweens)
	_kill_tween_dict(_flash_tweens)

func _get_status_flash_color(status_type: int) -> Color:
	match status_type:
		BattleTypes.StatusType.BURN:
			return Color(2.3, 1.3, 0.7, 1.0)
		BattleTypes.StatusType.BLEED:
			return Color(2.2, 0.75, 0.8, 1.0)
		BattleTypes.StatusType.FREEZE:
			return Color(0.9, 1.9, 2.4, 1.0)
		BattleTypes.StatusType.POISON:
			return Color(1.0, 2.2, 0.9, 1.0)
		BattleTypes.StatusType.STUN, BattleTypes.StatusType.STAGGER, BattleTypes.StatusType.KNOCKED_DOWN:
			return Color(2.3, 2.0, 0.9, 1.0)
	return Color(1.9, 1.5, 2.3, 1.0)

func _get_status_style_key(status_type: int) -> String:
	match status_type:
		BattleTypes.StatusType.BURN:
			return "status_burn"
		BattleTypes.StatusType.BLEED:
			return "status_bleed"
		BattleTypes.StatusType.POISON:
			return "status_poison"
		BattleTypes.StatusType.FREEZE:
			return "status_freeze"
		BattleTypes.StatusType.STUN, BattleTypes.StatusType.STAGGER, BattleTypes.StatusType.KNOCKED_DOWN:
			return "status_stun"
	return "status"

func _resolve_status_text_color(style_lc: String, text_upper: String) -> Color:
	if style_lc == "status_burn" or text_upper.contains("ОЖОГ"):
		return Color("#ff7b3a")
	if style_lc == "status_bleed" or text_upper.contains("КРОВОТ"):
		return Color("#e84855")
	if style_lc == "status_poison" or text_upper.contains("ЯД"):
		return Color("#7ce85b")
	if style_lc == "status_freeze" or text_upper.contains("ЗАМОРОЗ"):
		return Color("#7be0ff")
	if style_lc == "status_stun" or text_upper.contains("ОГЛУШ") or text_upper.contains("ОШЕЛОМ") or text_upper.contains("СБИТ"):
		return Color("#ffd15c")
	return Color("#c8a8ff")

func _ensure_sfx_player() -> void:
	if is_instance_valid(_sfx_player):
		return
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "BattleSFXPlayer"
	_sfx_player.max_polyphony = 6
	_sfx_player.volume_db = -8.0
	add_child(_sfx_player)

func _get_or_create_8bit_sfx(sfx_id: String) -> AudioStreamWAV:
	if _sfx_cache.has(sfx_id):
		return _sfx_cache[sfx_id] as AudioStreamWAV
	var wav: AudioStreamWAV = _build_8bit_wav(sfx_id)
	_sfx_cache[sfx_id] = wav
	return wav

func _build_8bit_wav(sfx_id: String) -> AudioStreamWAV:
	var mix_rate: int = 22050
	var dur: float = 0.08
	match sfx_id:
		"crit":
			dur = 0.13
		"guard_break":
			dur = 0.15
		"block":
			dur = 0.09
		"heal":
			dur = 0.14
		"miss":
			dur = 0.08
		"dot":
			dur = 0.07
	var sample_count: int = maxi(1, roundi(dur * float(mix_rate)))
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(sample_count * 2)
	var phase: float = 0.0
	var rng_state: int = 1337 + sfx_id.length() * 97
	
	for i: int in range(sample_count):
		var t_norm: float = float(i) / float(sample_count)
		var env: float = clampf(1.0 - t_norm, 0.0, 1.0)
		var freq: float = 220.0
		var sample_f: float = 0.0
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var noise: float = (float(rng_state % 2000) / 1000.0) - 1.0
		
		match sfx_id:
			"crit":
				freq = lerpf(520.0, 880.0, clampf(t_norm * 2.2, 0.0, 1.0)) if t_norm < 0.45 else 1040.0
				phase += TAU * freq / float(mix_rate)
				var sq: float = 1.0 if sin(phase) >= 0.0 else -1.0
				var sub: float = 1.0 if sin(phase * 0.25) >= 0.0 else -1.0
				sample_f = (sq * 0.55 + sub * 0.30 + noise * (0.25 * (1.0 - t_norm))) * env
			"guard_break":
				freq = lerpf(210.0, 62.0, t_norm)
				phase += TAU * freq / float(mix_rate)
				var sq_gb: float = 1.0 if sin(phase) >= 0.0 else -1.0
				sample_f = (sq_gb * 0.60 + noise * 0.40) * env
			"block":
				freq = 360.0 if t_norm < 0.35 else 240.0
				phase += TAU * freq / float(mix_rate)
				var sq_blk: float = 1.0 if sin(phase) >= 0.0 else -1.0
				sample_f = sq_blk * 0.65 * pow(env, 1.4)
			"miss":
				freq = lerpf(480.0, 190.0, t_norm)
				phase += TAU * freq / float(mix_rate)
				var tri: float = 2.0 * absf(2.0 * (phase / TAU - floorf(phase / TAU + 0.5))) - 1.0
				sample_f = (tri * 0.45 + noise * 0.12) * pow(env, 1.5)
			"heal":
				freq = 523.25 if t_norm < 0.48 else 659.25
				phase += TAU * freq / float(mix_rate)
				var sq_h: float = 1.0 if sin(phase) >= 0.0 else -1.0
				sample_f = sq_h * 0.40 * env
			"dot":
				freq = lerpf(300.0, 150.0, t_norm)
				phase += TAU * freq / float(mix_rate)
				var sq_d: float = 1.0 if sin(phase) >= 0.0 else -1.0
				sample_f = (sq_d * 0.45 + noise * 0.35) * env
			_:
				freq = lerpf(260.0, 95.0, t_norm)
				phase += TAU * freq / float(mix_rate)
				var sq_hit: float = 1.0 if sin(phase) >= 0.0 else -1.0
				sample_f = (sq_hit * 0.60 + noise * (0.35 * clampf(1.0 - t_norm * 2.5, 0.0, 1.0))) * env
		
		var s16: int = clampi(roundi(sample_f * 16000.0), -32767, 32767)
		var u16: int = s16 & 0xFFFF
		pcm[i * 2] = u16 & 0xFF
		pcm[i * 2 + 1] = (u16 >> 8) & 0xFF
	
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = pcm
	return wav
