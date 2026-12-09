# res://scripts/interior_location.gd
class_name InteriorLocation
extends Node2D

const PrologueQuestStateClass = preload("res://scripts/progression/prologue_quest_state.gd")
const PrologueObjectiveHudClass = preload("res://scripts/ui/prologue_objective_hud.gd")

const PLAYER_SCENE_PATH: String = "res://scenes/Player.tscn"
const SHADOW_TEX_WIDTH: int = 64
const SHADOW_TEX_HEIGHT: int = 32
const SHADOW_BASE_COLOR: Color = Color(0.047058824, 0.0627451, 0.14117648, 1.0)
const SHADOW_MAX_ALPHA: float = 0.42

## Идентификатор локации для привязки фона боевой арены и состояния GameManager
@export var location_id: String = "interior"
## Игровой размер комнаты (под него масштабируется фон и выставляются лимиты Camera2D)
@export var room_size: Vector2 = Vector2(960.0, 540.0)
## Точка появления игрока над нижним дверным ковриком при входе
@export var spawn_position: Vector2 = Vector2(480.0, 412.0)
## Направление взгляда при входе ("up", "down", "left", "right")
@export var spawn_facing_direction: String = "up"
## Масштаб персонажа под пропорции интерьера (гармонично для 960x540 ~ 1.45x)
@export var player_visual_scale: Vector2 = Vector2(1.45, 1.45)
## Скорость передвижения внутри помещений
@export var player_move_speed: float = 165.0
## Защита от мгновенного повторного срабатывания дверных триггеров при входе (сек)
@export_range(0.0, 2.0, 0.05) var entry_grace_seconds: float = 0.45

@export_group("Lighting")
## Мягкий уютный полумрак помещения (CanvasModulate)
@export var ambient_tint: Color = Color(0.66, 0.60, 0.58, 1.0):
	set(value):
		ambient_tint = value
		if _ambient_modulate != null:
			_ambient_modulate.color = ambient_tint

var player: Player = null
var _inventory_overlay: InventoryMenuOverlay = null
var _ambient_modulate: CanvasModulate = null
var _contact_shadow_texture: ImageTexture = null
var _prologue_hud: PrologueObjectiveHudClass = null
var _jarl_npc: NPC = null
var _longhouse_ulman_npc: NPC = null
var _guard_left_npc: NPC = null
var _guard_right_npc: NPC = null

func _ready() -> void:
	GameManager.set_current_location(location_id)
	_setup_room_visuals()
	_setup_lighting()
	_setup_player_and_camera()
	_handle_return_from_battle()
	_setup_player_contact_shadow()
	_configure_door_triggers()
	_setup_inventory_overlay()
	_setup_longhouse_prologue()

func _setup_room_visuals() -> void:
	var bg_void: ColorRect = get_node_or_null("BackgroundVoid") as ColorRect
	if bg_void == null:
		bg_void = ColorRect.new()
		bg_void.name = "BackgroundVoid"
		add_child(bg_void)
		move_child(bg_void, 0)
	bg_void.offset_left = 0.0
	bg_void.offset_top = 0.0
	bg_void.offset_right = room_size.x
	bg_void.offset_bottom = room_size.y
	bg_void.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_void.color = Color(0.04, 0.03, 0.035, 1.0)

	var room_sprite: Sprite2D = get_node_or_null("RoomBackground") as Sprite2D
	if room_sprite == null:
		room_sprite = get_node_or_null("LocationSprite") as Sprite2D
	if room_sprite != null:
		room_sprite.centered = false
		room_sprite.position = Vector2.ZERO
		room_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if room_sprite.texture != null:
			var tex_size: Vector2 = room_sprite.texture.get_size()
			if tex_size.x > 0.0 and tex_size.y > 0.0:
				room_sprite.scale = Vector2(room_size.x / tex_size.x, room_size.y / tex_size.y)

func _setup_lighting() -> void:
	_ambient_modulate = get_node_or_null("InteriorAmbientModulate") as CanvasModulate
	if _ambient_modulate == null:
		_ambient_modulate = CanvasModulate.new()
		_ambient_modulate.name = "InteriorAmbientModulate"
		add_child(_ambient_modulate)
	_ambient_modulate.color = ambient_tint

func _setup_player_and_camera() -> void:
	player = get_node_or_null("Player") as Player
	if player == null:
		player = get_node_or_null("YSortWorld/Player") as Player

	if player == null:
		if ResourceLoader.exists(PLAYER_SCENE_PATH):
			var packed: PackedScene = load(PLAYER_SCENE_PATH) as PackedScene
			if packed != null:
				var inst: Node = packed.instantiate()
				if not (inst is Player):
					inst.set_script(load("res://scripts/player.gd"))
				player = inst as Player
				player.name = "Player"
				add_child(player)
		if player == null:
			player = Player.new()
			player.name = "Player"
			add_child(player)

	player.scale = player_visual_scale
	player.speed = player_move_speed

	var camera: Camera2D = player.get_node_or_null("Camera2D") as Camera2D
	if camera == null:
		camera = Camera2D.new()
		camera.name = "Camera2D"
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
		player.add_child(camera)
	else:
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS

	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = roundi(room_size.x)
	camera.limit_bottom = roundi(room_size.y)
	camera.editor_draw_limits = true

	if not player.restored_position_on_ready and not GameManager.has_return_position:
		player.global_position = spawn_position
		player.unlock_movement()
		player.set_facing_direction(spawn_facing_direction)

func _handle_return_from_battle() -> void:
	if GameManager.has_return_position:
		var return_data: Dictionary = GameManager.consume_return_position()
		if bool(return_data.get("valid", false)) and player != null:
			if return_data.has("position") and return_data["position"] is Vector2:
				player.global_position = return_data["position"] as Vector2
			player.unlock_movement()
	elif player != null and player.restored_position_on_ready:
		player.unlock_movement()

func _create_pixel_shadow_texture() -> ImageTexture:
	if _contact_shadow_texture != null:
		return _contact_shadow_texture
	var img: Image = Image.create(SHADOW_TEX_WIDTH, SHADOW_TEX_HEIGHT, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var cx: float = float(SHADOW_TEX_WIDTH) * 0.5
	var cy: float = float(SHADOW_TEX_HEIGHT) * 0.5
	var rx: float = cx - 1.0
	var ry: float = cy - 1.0
	for py: int in range(SHADOW_TEX_HEIGHT):
		var dy: float = (float(py) + 0.5 - cy) / ry
		var dy2: float = dy * dy
		for px: int in range(SHADOW_TEX_WIDTH):
			var dx: float = (float(px) + 0.5 - cx) / rx
			var dist: float = sqrt(dx * dx + dy2)
			var alpha: float = 0.0
			if dist <= 0.62:
				alpha = SHADOW_MAX_ALPHA
			elif dist <= 0.82:
				alpha = SHADOW_MAX_ALPHA * 0.65
			elif dist <= 1.0:
				alpha = SHADOW_MAX_ALPHA * 0.30
			if alpha > 0.0:
				img.set_pixel(px, py, Color(SHADOW_BASE_COLOR.r, SHADOW_BASE_COLOR.g, SHADOW_BASE_COLOR.b, alpha))
	_contact_shadow_texture = ImageTexture.create_from_image(img)
	return _contact_shadow_texture

func _setup_player_contact_shadow() -> void:
	if player == null:
		return
	if player.get_node_or_null("ContactShadow") != null:
		return
	var shadow_tex: ImageTexture = _create_pixel_shadow_texture()
	var shadow_sprite: Sprite2D = Sprite2D.new()
	shadow_sprite.name = "ContactShadow"
	shadow_sprite.texture = shadow_tex
	shadow_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shadow_sprite.centered = true
	shadow_sprite.position = Vector2(0.0, 27.0)
	shadow_sprite.scale = Vector2(28.0 / float(SHADOW_TEX_WIDTH), 12.0 / float(SHADOW_TEX_HEIGHT))
	shadow_sprite.show_behind_parent = true
	player.add_child(shadow_sprite)
	player.move_child(shadow_sprite, 0)

func _configure_door_triggers() -> void:
	var triggers_root: Node = get_node_or_null("Triggers")
	if triggers_root != null:
		for child: Node in triggers_root.get_children():
			if child is SceneDoorTrigger:
				var door: SceneDoorTrigger = child as SceneDoorTrigger
				door.grace_seconds = maxf(door.grace_seconds, entry_grace_seconds)
	for child: Node in get_children():
		if child is SceneDoorTrigger:
			var direct_door: SceneDoorTrigger = child as SceneDoorTrigger
			direct_door.grace_seconds = maxf(direct_door.grace_seconds, entry_grace_seconds)

func _setup_inventory_overlay() -> void:
	_inventory_overlay = get_node_or_null("InventoryMenuOverlay") as InventoryMenuOverlay
	if _inventory_overlay == null:
		_inventory_overlay = InventoryMenuOverlay.new()
		_inventory_overlay.name = "InventoryMenuOverlay"
		add_child(_inventory_overlay)
	_inventory_overlay.bind_player(player)
	if not _inventory_overlay.inventory_opened.is_connected(_on_inventory_opened):
		_inventory_overlay.inventory_opened.connect(_on_inventory_opened)
	if not _inventory_overlay.inventory_closed.is_connected(_on_inventory_closed):
		_inventory_overlay.inventory_closed.connect(_on_inventory_closed)

func _on_inventory_opened() -> void:
	if is_instance_valid(_prologue_hud):
		_prologue_hud.set_hud_hidden(true)

func _on_inventory_closed() -> void:
	if is_instance_valid(_prologue_hud):
		_prologue_hud.set_hud_hidden(false)

func _setup_longhouse_prologue() -> void:
	if GameManager == null or GameManager.prologue_state == null:
		return
	var pstate: PrologueQuestStateClass = GameManager.prologue_state
	if not pstate.is_prologue_active():
		return
	
	_prologue_hud = PrologueObjectiveHudClass.new()
	_prologue_hud.name = "PrologueObjectiveHud"
	add_child(_prologue_hud)
	_prologue_hud.refresh_objective()
	
	if location_id != "longhouse":
		return
	
	var is_audience_stage: bool = (
		pstate.stage == PrologueQuestStateClass.Stage.REPORT_TO_JARL
		or pstate.stage == PrologueQuestStateClass.Stage.PICKUP_WEAPONS_AND_MEET_ULMAN
	)
	if not is_audience_stage:
		return
	
	var throne_interactable: Area2D = get_node_or_null("Interactables/JarlThroneInteractable") as Area2D
	if is_instance_valid(throne_interactable):
		throne_interactable.visible = false
		throne_interactable.monitoring = false
		throne_interactable.monitorable = false
	
	var npc_parent: Node2D = get_node_or_null("YSortWorld") as Node2D
	if npc_parent == null:
		npc_parent = self
	
	var jarl_done: bool = pstate.stage != PrologueQuestStateClass.Stage.REPORT_TO_JARL
	var jarl_initial_lines: Array[String] = []
	var jarl_repeat_lines: Array[String] = [
		"Ярл: Не медли, Рагнар. Забери оружие отца дома и выходи с Ульманом к западному тракту."
	]
	if jarl_done:
		jarl_initial_lines.assign(jarl_repeat_lines)
	else:
		jarl_initial_lines = [
			"Рагнар: Ярл, Эйнур просил передать готовую модель — «Великий Змей».",
			"Ярл: Хорошая работа. Скажи брату, что его рука чувствуется в каждой линии киля.",
			"Купец Ульман: Прости, что перебиваю, ярл! На западном тракте снова беда — обоз с отборным лесом и инструментом не прошёл.",
			"Ярл: Опять эти лесные волки и наёмные грабители... У меня сейчас нет лишней дружины, чтобы гнать туда отряд вслепую.",
			"Ярл: Рагнар, ты парень с головой и знаешь окрестные тропы. Пройди с Ульманом на разведку, узнай, кто перерезал дорогу.",
			"Купец Ульман: Слыхал, парень? Я пошёл к выходу. Забери своё оружие — в ночь без копья и щита лучше не соваться."
		]
	
	_jarl_npc = _spawn_longhouse_npc(
		npc_parent,
		"NpcJarl",
		"prologue_jarl",
		"Ярл Сигтуны",
		"halfdan",
		Vector2(480.0, 212.0),
		false,
		66.0,
		jarl_initial_lines,
		jarl_repeat_lines
	)
	if not _jarl_npc.interaction_finished.is_connected(_on_jarl_interaction_finished):
		_jarl_npc.interaction_finished.connect(_on_jarl_interaction_finished)
	
	var guard_lines: Array[String] = [
		"Стражник: Без дела к трону не подходи. Ярл сейчас разбирает донесения о тракте."
	]
	_guard_left_npc = _spawn_longhouse_npc(
		npc_parent,
		"NpcGuardLeft",
		"prologue_guard_left",
		"Стражник",
		"bjorn",
		Vector2(388.0, 232.0),
		false,
		60.0,
		guard_lines,
		guard_lines
	)
	_guard_right_npc = _spawn_longhouse_npc(
		npc_parent,
		"NpcGuardRight",
		"prologue_guard_right",
		"Стражник",
		"einar",
		Vector2(572.0, 232.0),
		true,
		60.0,
		guard_lines,
		guard_lines
	)
	
	var ulman_pos: Vector2 = Vector2(418.0, 424.0) if jarl_done else Vector2(438.0, 246.0)
	var ulman_lines: Array[String] = []
	if jarl_done:
		ulman_lines = [
			"Ульман: Домой зайди за копьём и щитом. Я подожду тебя у западного выхода из Сигтуны."
		]
	else:
		ulman_lines = [
			"Купец Ульман: Поговори с ярлом. Нужно срочно вызволить обоз с древесиной на западной дороге!"
		]
	_longhouse_ulman_npc = _spawn_longhouse_npc(
		npc_parent,
		"NpcLonghouseUlman",
		"prologue_longhouse_ulman",
		"Купец Ульман",
		"ingrid",
		ulman_pos,
		false,
		56.0,
		ulman_lines,
		ulman_lines
	)

func _spawn_longhouse_npc(
	parent_node: Node2D,
	node_name: String,
	p_npc_id: String,
	p_npc_name: String,
	p_companion_id: String,
	p_position: Vector2,
	p_flip_h: bool,
	p_visual_height: float,
	p_dialogue_lines: Array[String],
	p_repeat_lines: Array[String]
) -> NPC:
	var existing: NPC = parent_node.get_node_or_null(node_name) as NPC
	if existing != null:
		return existing
	
	var npc: NPC = NPC.new()
	npc.name = node_name
	npc.npc_id = p_npc_id
	npc.npc_name = p_npc_name
	npc.placeholder_companion_id = p_companion_id
	npc.position = Vector2(float(roundi(p_position.x)), float(roundi(p_position.y)))
	npc.flip_h = p_flip_h
	npc.face_player_on_interact = true
	npc.target_visual_height = p_visual_height
	npc.dialogue_lines = p_dialogue_lines
	npc.repeat_dialogue_lines = p_repeat_lines
	parent_node.add_child(npc)
	return npc

func _on_jarl_interaction_finished(_interactor_player: Player, _object_id: String) -> void:
	if GameManager == null or GameManager.prologue_state == null:
		return
	var pstate: PrologueQuestStateClass = GameManager.prologue_state
	if pstate.stage != PrologueQuestStateClass.Stage.REPORT_TO_JARL:
		return
	
	if GameManager.inventory != null:
		if GameManager.inventory.get_item_count(PrologueQuestStateClass.ITEM_GREAT_SERPENT_MODEL) > 0:
			GameManager.inventory.remove_item(PrologueQuestStateClass.ITEM_GREAT_SERPENT_MODEL, 1)
	
	pstate.jarl_briefing_done = true
	pstate.set_stage(PrologueQuestStateClass.Stage.PICKUP_WEAPONS_AND_MEET_ULMAN)
	
	if is_instance_valid(_jarl_npc):
		var done_lines: Array[String] = [
			"Ярл: Не медли, Рагнар. Забери оружие отца дома и выходи с Ульманом к западному тракту."
		]
		_jarl_npc.dialogue_lines = done_lines
		_jarl_npc.repeat_dialogue_lines = done_lines
	
	if is_instance_valid(_longhouse_ulman_npc):
		_longhouse_ulman_npc.position = Vector2(418.0, 424.0)
		var post_ulman_lines: Array[String] = [
			"Ульман: Домой зайди за копьём и щитом. Я подожду тебя у западного выхода из Сигтуны."
		]
		_longhouse_ulman_npc.dialogue_lines = post_ulman_lines
		_longhouse_ulman_npc.repeat_dialogue_lines = post_ulman_lines
	
	if is_instance_valid(_prologue_hud):
		_prologue_hud.refresh_objective()
		_prologue_hud.show_toast("Пора домой за оружием отца!", 2.8)
