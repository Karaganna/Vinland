# res://scripts/village_location.gd
class_name VillageLocation
extends Node2D

const VILLAGE_WIDTH: float = 1672.0
const VILLAGE_HEIGHT: float = 941.0
const CAMERA_LEFT_MARGIN_PX: float = 48.0
const LEFT_PALISADE_COLLISION_RIGHT_X: float = 152.0
const PLAYER_SCENE_PATH: String = "res://scenes/Player.tscn"
const GROUND_TONE_SHADER_PATH: String = "res://assets/shaders/ground_tone.gdshader"
const SHADOW_TEX_WIDTH: int = 64
const SHADOW_TEX_HEIGHT: int = 32
const SHADOW_BASE_COLOR: Color = Color(0.047058824, 0.0627451, 0.14117648, 1.0)
const SHADOW_MAX_ALPHA: float = 0.42
const DEFAULT_VOYAGE_INTRO_LINES: Array[String] = [
	"Канаты сброшены. Драккар отходит от пирса и берёт курс на открытое море.",
	"Ветер усиливается, но команда держит вёсла ровно."
]
const DEFAULT_VOYAGE_STORM_LINES: Array[String] = [
	"Небо темнеет на глазах — штормовая волна обрушивается на борт драккара!"
]
const PROLOGUE_FINAL_INTRO_LINES: Array[String] = [
	"Яр: «Весла на воду! Обоз вернулся, паруса поставлены — выходим на рассвете!»",
	"Эйнар: «Хорошо ты постарался вчера, братишка. Держись крепче за борт!»",
	"Торвальд: «Сигтуна остаётся за кормой. Вперёд, к новым берегам!»"
]
const PROLOGUE_FINAL_STORM_LINES: Array[String] = [
	"Торвальд: «Шквал с запада! Штормовой туман накрывает флот — держите руль!!»"
]
const DrakkarCutsceneClass = preload("res://scripts/cutscenes/drakkar_voyage_cutscene.gd")
const PrologueQuestStateClass = preload("res://scripts/progression/prologue_quest_state.gd")
const PrologueObjectiveHudClass = preload("res://scripts/ui/prologue_objective_hud.gd")
const CarpentryQTEOverlayClass = preload("res://scripts/cutscenes/carpentry_qte_overlay.gd")
const PrologueAmbushControllerClass = preload("res://scripts/cutscenes/prologue_ambush_controller.gd")

## Идентификатор локации для привязки фона боевой арены
@export var location_id: String = "village"
## Стартовая позиция перед дверью верхнего левого дома героя (с запасом ниже HouseDoorTrigger)
@export var default_spawn_position: Vector2 = Vector2(340.0, 356.0)
@export var player_visual_scale: Vector2 = Vector2(1.0, 1.0)
## Создавать ли программные границы по краям карты, если в сцене нет WorldCollisions
@export var enable_map_boundaries: bool = true
## Деревня по умолчанию является полностью безопасной локацией
@export var enable_random_encounters: bool = false
## Показывать и активировать ли тестовую боевую зону на свободной площади
@export var enable_temp_test_battle_zone: bool = true
## Показывать ли компактную тестовую панель запуска катсцены отплытия (для проверки по F5)
@export var enable_voyage_test_hud: bool = true
## Защита от случайного срабатывания дверного триггера в первые доли секунды после входа в сцену
@export_range(0.0, 2.0, 0.05) var door_entry_grace_seconds: float = 0.45

@export_group("Ground Tone Shader")
## Насыщенность фона земли (ниже — спокойнее и глубже фон)
@export_range(0.0, 2.0, 0.01) var ground_saturation: float = 0.85:
	set(value):
		ground_saturation = value
		_update_ground_tone_uniforms()
## Контраст фона земли (ниже — тёмные пятна грязи не спорят с контурами зданий)
@export_range(0.0, 2.0, 0.01) var ground_contrast: float = 0.88:
	set(value):
		ground_contrast = value
		_update_ground_tone_uniforms()
## Яркость фона земли
@export_range(0.0, 2.0, 0.01) var ground_brightness: float = 1.06:
	set(value):
		ground_brightness = value
		_update_ground_tone_uniforms()
## Мягкий холодный оттенок для отделения земли от тёплых зданий и персонажа
@export var ground_tint_color: Color = Color(0.92, 0.94, 1.0, 1.0):
	set(value):
		ground_tint_color = value
		_update_ground_tone_uniforms()

@export_group("Lighting")
## Мягкий холодный зимний оттенок глобального освещения деревни (CanvasModulate)
@export var ambient_tint: Color = Color(0.76, 0.82, 0.92, 1.0):
	set(value):
		ambient_tint = value
		if _ambient_modulate != null:
			_ambient_modulate.color = ambient_tint

var player: Player = null
var _inventory_overlay: InventoryMenuOverlay = null
var _scene_enter_grace_until_msec: int = 0
var _ground_shader_material: ShaderMaterial = null
var _splat_shader_material: ShaderMaterial = null
var _pier_shader_material: ShaderMaterial = null
var _contact_shadow_texture: ImageTexture = null
var _ambient_modulate: CanvasModulate = null
var _drakkar_node: Node2D = null
var _drakkar_initial_pos: Vector2 = Vector2(1358.0, 853.0)
var _pier_companion_npc: NPC = null
var _pier_departure_trigger: InteractableObject = null
var _active_cutscene: DrakkarCutsceneClass = null
var _confirm_layer: CanvasLayer = null
var _confirm_panel: PanelContainer = null
var _voyage_test_hud_layer: CanvasLayer = null
var _voyage_test_menu_box: HBoxContainer = null
var _prologue_hud: PrologueObjectiveHudClass = null
var _ingvar_npc: NPC = null
var _cart_merchant_npc: NPC = null
var _olaf_npc: NPC = null
var _einur_npc: NPC = null
var _ulman_west_npc: NPC = null
var _crew_jar_npc: NPC = null
var _crew_einar_npc: NPC = null
var _crew_thorvald_npc: NPC = null
var _is_prologue_overlay_active: bool = false

func _ready() -> void:
	GameManager.set_current_location(location_id)
	_scene_enter_grace_until_msec = Time.get_ticks_msec() + roundi(door_entry_grace_seconds * 1000.0)
	
	if not _has_map_background():
		_setup_green_background()
	else:
		_apply_ground_tone_shader()
	if get_node_or_null("WorldCollisions") == null:
		_setup_boundaries()
	else:
		_reinforce_left_map_boundary()
	
	_setup_return_to_house_zone()
	_setup_temp_test_battle_zone()
	if enable_random_encounters:
		_setup_village_battle_zone()
	_setup_player_and_camera()
	_setup_village_npcs()
	_setup_contact_shadows()
	_setup_village_lighting()
	_handle_return_from_battle()
	_setup_inventory_overlay()
	_setup_prologue_hud()
	_setup_drakkar_voyage_system()

func _unhandled_input(event: InputEvent) -> void:
	if _confirm_layer != null and _confirm_layer.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_departure_confirm_modal(true)

func _has_map_background() -> bool:
	var splat_rect: ColorRect = get_node_or_null("GroundLayer/GroundSplatRect") as ColorRect
	if splat_rect != null and splat_rect.visible:
		return true
	var tile_map: TileMapLayer = get_node_or_null("GroundLayer/GroundTileMap") as TileMapLayer
	if tile_map != null and tile_map.visible and tile_map.tile_set != null:
		return true
	var sprite: Sprite2D = get_node_or_null("GroundLayer/MapBackground") as Sprite2D
	return sprite != null and sprite.visible and sprite.texture != null

func _transform_control_rect(ctrl: Control, xform: Transform2D) -> Rect2:
	var p0: Vector2 = xform * Vector2.ZERO
	var p1: Vector2 = xform * ctrl.size
	return Rect2(p0.min(p1), (p1 - p0).abs())

func _get_sprite_local_size(sprite: Sprite2D) -> Vector2:
	if sprite.region_enabled:
		return sprite.region_rect.size
	if sprite.texture != null:
		return sprite.texture.get_size()
	return Vector2.ZERO

func _get_local_map_bounds() -> Rect2:
	var splat_rect: ColorRect = get_node_or_null("GroundLayer/GroundSplatRect") as ColorRect
	if splat_rect != null and splat_rect.visible:
		return Rect2(0.0, 0.0, VILLAGE_WIDTH, VILLAGE_HEIGHT)
	var tile_map: TileMapLayer = get_node_or_null("GroundLayer/GroundTileMap") as TileMapLayer
	if tile_map != null and tile_map.visible and tile_map.tile_set != null:
		return Rect2(0.0, 0.0, VILLAGE_WIDTH, VILLAGE_HEIGHT)
	var map_sprite: Sprite2D = get_node_or_null("GroundLayer/MapBackground") as Sprite2D
	if map_sprite != null and map_sprite.visible and map_sprite.texture != null:
		var tex_size: Vector2 = _get_sprite_local_size(map_sprite)
		var origin: Vector2 = (-tex_size / 2.0 if map_sprite.centered else Vector2.ZERO) + map_sprite.offset
		var xform: Transform2D = map_sprite.get_transform()
		var ground_layer: Node2D = get_node_or_null("GroundLayer") as Node2D
		if ground_layer != null:
			xform = ground_layer.get_transform() * xform
		var p0: Vector2 = xform * origin
		var p1: Vector2 = xform * (origin + tex_size)
		return Rect2(p0.min(p1), (p1 - p0).abs())
	
	var bg: Control = get_node_or_null("VillageGreenBackground") as Control
	if bg != null:
		return _transform_control_rect(bg, bg.get_transform())
	return Rect2(0.0, 0.0, VILLAGE_WIDTH, VILLAGE_HEIGHT)

func _get_global_map_bounds() -> Rect2:
	var splat_rect: ColorRect = get_node_or_null("GroundLayer/GroundSplatRect") as ColorRect
	if splat_rect != null and splat_rect.visible:
		var root_xform_splat: Transform2D = get_global_transform()
		var sp0: Vector2 = root_xform_splat * Vector2.ZERO
		var sp1: Vector2 = root_xform_splat * Vector2(VILLAGE_WIDTH, VILLAGE_HEIGHT)
		return Rect2(sp0.min(sp1), (sp1 - sp0).abs())
	var tile_map: TileMapLayer = get_node_or_null("GroundLayer/GroundTileMap") as TileMapLayer
	if tile_map != null and tile_map.visible and tile_map.tile_set != null:
		var root_xform_tile: Transform2D = get_global_transform()
		var tp0: Vector2 = root_xform_tile * Vector2.ZERO
		var tp1: Vector2 = root_xform_tile * Vector2(VILLAGE_WIDTH, VILLAGE_HEIGHT)
		return Rect2(tp0.min(tp1), (tp1 - tp0).abs())
	var map_sprite: Sprite2D = get_node_or_null("GroundLayer/MapBackground") as Sprite2D
	if map_sprite != null and map_sprite.visible and map_sprite.texture != null:
		var tex_size: Vector2 = _get_sprite_local_size(map_sprite)
		var origin: Vector2 = (-tex_size / 2.0 if map_sprite.centered else Vector2.ZERO) + map_sprite.offset
		var xform: Transform2D = map_sprite.get_global_transform()
		var p0: Vector2 = xform * origin
		var p1: Vector2 = xform * (origin + tex_size)
		return Rect2(p0.min(p1), (p1 - p0).abs())
	
	var bg: Control = get_node_or_null("VillageGreenBackground") as Control
	if bg != null:
		return _transform_control_rect(bg, bg.get_global_transform())
	var local_rect: Rect2 = _get_local_map_bounds()
	var root_xform: Transform2D = get_global_transform()
	var gp0: Vector2 = root_xform * local_rect.position
	var gp1: Vector2 = root_xform * local_rect.end
	return Rect2(gp0.min(gp1), (gp1 - gp0).abs())

func _setup_green_background() -> void:
	var bg: ColorRect = get_node_or_null("VillageGreenBackground") as ColorRect
	if bg == null:
		bg = ColorRect.new()
		bg.name = "VillageGreenBackground"
		bg.position = Vector2.ZERO
		bg.size = Vector2(VILLAGE_WIDTH, VILLAGE_HEIGHT)
		bg.color = Color(0.18, 0.45, 0.22, 1.0)
		bg.z_index = -10
		add_child(bg)
		move_child(bg, 0)

func _setup_boundaries() -> void:
	if not enable_map_boundaries or get_node_or_null("VillageBoundaries") != null:
		return
	
	var bounds: StaticBody2D = StaticBody2D.new()
	bounds.name = "VillageBoundaries"
	add_child(bounds)
	
	var bounds_rect: Rect2 = _get_local_map_bounds()
	var wall_thickness: float = 32.0
	var rects: Array[Rect2] = [
		Rect2(bounds_rect.position.x, bounds_rect.position.y - wall_thickness, bounds_rect.size.x, wall_thickness),
		Rect2(bounds_rect.position.x, bounds_rect.end.y, bounds_rect.size.x, wall_thickness),
		Rect2(bounds_rect.position.x, bounds_rect.position.y, LEFT_PALISADE_COLLISION_RIGHT_X, bounds_rect.size.y),
		Rect2(bounds_rect.end.x, bounds_rect.position.y, wall_thickness, bounds_rect.size.y)
	]
	for i: int in range(rects.size()):
		var r: Rect2 = rects[i]
		var col: CollisionShape2D = CollisionShape2D.new()
		col.name = "Boundary_%d" % i
		var shape: RectangleShape2D = RectangleShape2D.new()
		shape.size = r.size
		col.shape = shape
		col.position = r.position + (r.size / 2.0)
		bounds.add_child(col)

func _reinforce_left_map_boundary() -> void:
	var left_palisade: CollisionPolygon2D = get_node_or_null("WorldCollisions/LeftPalisade") as CollisionPolygon2D
	if left_palisade == null:
		return
	left_palisade.polygon = PackedVector2Array([
		Vector2(0.0, 180.0),
		Vector2(LEFT_PALISADE_COLLISION_RIGHT_X, 180.0),
		Vector2(LEFT_PALISADE_COLLISION_RIGHT_X, 768.0),
		Vector2(0.0, 768.0)
	])

func _setup_return_to_house_zone() -> void:
	var triggers_root: Node = get_node_or_null("Triggers")
	var has_scene_door_house: bool = false
	if triggers_root != null:
		for child: Node in triggers_root.get_children():
			if child is SceneDoorTrigger:
				var scene_door: SceneDoorTrigger = child as SceneDoorTrigger
				scene_door.grace_seconds = maxf(scene_door.grace_seconds, door_entry_grace_seconds)
				if scene_door.name == "HouseDoorTrigger":
					has_scene_door_house = true
	if has_scene_door_house:
		return

	var door_trigger: InteractableObject = get_node_or_null("Triggers/HouseDoorTrigger") as InteractableObject
	if door_trigger == null:
		door_trigger = get_node_or_null("Interactable_return_home_door") as InteractableObject
	
	if door_trigger != null:
		door_trigger.trigger_on_enter = true
		door_trigger.show_prompt_hint = false
		if not door_trigger.interacted.is_connected(_on_return_home_triggered):
			door_trigger.interacted.connect(_on_return_home_triggered)
		return
	
	# Программный фолбэк, если сцена собрана без узлов Triggers
	var target_parent: Node = triggers_root if triggers_root != null else self
	var fallback_door: SceneDoorTrigger = SceneDoorTrigger.new()
	fallback_door.name = "HouseDoorTrigger"
	fallback_door.position = Vector2(340.0, 330.0)
	fallback_door.trigger_size = Vector2(36.0, 14.0)
	fallback_door.target_scene_path = GameManager.overworld_scene_path
	fallback_door.is_exit_to_village = false
	fallback_door.custom_return_village_pos = default_spawn_position
	fallback_door.grace_seconds = door_entry_grace_seconds
	target_parent.add_child(fallback_door)

func _on_return_home_triggered(p: Player, _id: String) -> void:
	if Time.get_ticks_msec() < _scene_enter_grace_until_msec:
		return
	if p != null and p.is_locked:
		return
	GameManager.enter_building(GameManager.overworld_scene_path, default_spawn_position)

## Настраивает или обновляет видимость/активность тестовой боевой зоны на свободной площади
func _setup_temp_test_battle_zone() -> void:
	var test_zone: BattleZone = get_node_or_null("Triggers/TempRedTestBattleZone") as BattleZone
	if test_zone == null:
		test_zone = get_node_or_null("TempRedTestBattleZone") as BattleZone
	
	var prologue_blocking: bool = GameManager != null and GameManager.prologue_state != null and GameManager.prologue_state.is_prologue_active()
	var should_enable: bool = enable_temp_test_battle_zone and not prologue_blocking
	
	if test_zone != null:
		test_zone.visible = should_enable
		test_zone.set_deferred("monitoring", should_enable)
		test_zone.set_deferred("monitorable", should_enable)
		return
	
	if not should_enable:
		return
	
	var triggers_root: Node = get_node_or_null("Triggers")
	var target_parent: Node = triggers_root if triggers_root != null else self
	test_zone = BattleZone.new()
	test_zone.name = "TempRedTestBattleZone"
	test_zone.zone_name = "Тестовая зона боя"
	test_zone.position = Vector2(695.0, 680.0)
	test_zone.zone_size = Vector2(140.0, 96.0)
	test_zone.use_time_based_encounters = true
	test_zone.min_encounter_seconds = 0.5
	test_zone.max_encounter_seconds = 0.8
	test_zone.show_visual_marker = true
	test_zone.zone_color = Color(0.9, 0.15, 0.15, 0.25)
	test_zone.border_color = Color(1.0, 0.3, 0.3, 0.95)
	target_parent.add_child(test_zone)

func _setup_player_and_camera() -> void:
	player = get_node_or_null("YSortWorld/Player") as Player
	if player == null:
		player = get_node_or_null("Player") as Player
	
	if player == null:
		var y_sort_root: Node = get_node_or_null("YSortWorld")
		var spawn_parent: Node = y_sort_root if y_sort_root != null else self
		if ResourceLoader.exists(PLAYER_SCENE_PATH):
			var packed: PackedScene = load(PLAYER_SCENE_PATH) as PackedScene
			if packed != null:
				var inst: Node = packed.instantiate()
				if not (inst is Player):
					inst.set_script(load("res://scripts/player.gd"))
				player = inst as Player
				player.name = "Player"
				spawn_parent.add_child(player)
		if player == null:
			player = Player.new()
			player.name = "Player"
			spawn_parent.add_child(player)
	
	player.scale = player_visual_scale
	player.speed = 180.0
	
	var camera: Camera2D = player.get_node_or_null("Camera2D") as Camera2D
	if camera == null:
		camera = Camera2D.new()
		camera.name = "Camera2D"
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
		player.add_child(camera)
	else:
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	
	var global_bounds: Rect2 = _get_global_map_bounds()
	camera.limit_left = int(ceil(global_bounds.position.x + CAMERA_LEFT_MARGIN_PX))
	camera.limit_top = int(ceil(global_bounds.position.y))
	camera.limit_right = int(floor(global_bounds.end.x))
	camera.limit_bottom = int(floor(global_bounds.end.y))
	camera.editor_draw_limits = true
	
	if not player.restored_position_on_ready and not GameManager.has_return_position and not GameManager.has_village_return_position and not GameManager.has_saved_player_position:
		player.global_position = default_spawn_position
		player.set_facing_direction("down")

func _setup_village_npcs() -> void:
	var y_sort_root: Node2D = get_node_or_null("YSortWorld") as Node2D
	var host_parent: Node2D = y_sort_root if y_sort_root != null else self
	var npcs_container: Node2D = host_parent.get_node_or_null("NPCs") as Node2D
	if npcs_container == null:
		npcs_container = Node2D.new()
		npcs_container.name = "NPCs"
		npcs_container.y_sort_enabled = true
		host_parent.add_child(npcs_container)
	
	if GameManager != null and GameManager.prologue_state != null and GameManager.prologue_state.is_prologue_active():
		_setup_prologue_village_npcs(npcs_container)
		return
	
	_spawn_free_roam_village_npcs(npcs_container)

func _spawn_free_roam_village_npcs(npcs_container: Node2D) -> void:
	_spawn_village_npc(
		npcs_container,
		"NpcEinar",
		"village_einar",
		"Эйнар",
		"einar",
		Vector2(760.0, 382.0),
		false,
		[
			"Проверь клинки и щиты, прежде чем соваться за частокол. Хорошее снаряжение в походе спасает чаще удачи.",
			"Если захочешь размять руки и отработать хват — загляни к тренировочному двору или проверь инвентарь по клавише I."
		],
		[
			"Топор наточен, ремни подтянуты. Когда будешь готов выступать — я прикрою твой фланг."
		]
	)
	
	_spawn_village_npc(
		npcs_container,
		"NpcIngrid",
		"village_ingrid",
		"Ингрид",
		"ingrid",
		Vector2(1128.0, 368.0),
		true,
		[
			"Я только что вернулась с северной тропы. За частоколом тихо, но на снегу у леса остались свежие следы.",
			"Держи глаза открытыми, если пойдёшь дальше деревни — зимний туман легко скрывает засаду."
		],
		[
			"Пока на севере спокойно. Если замечу движение у опушки — сразу подам знак."
		]
	)
	
	_spawn_village_npc(
		npcs_container,
		"NpcSigrun",
		"village_sigrun",
		"Сигрун",
		"sigrun",
		Vector2(1008.0, 526.0),
		true,
		[
			"Подойди ближе к костру, мороз сегодня кусается. Я уже собрала целебные травы и перевязки для всего отряда.",
			"Не забывай проверять запас настоев и состояние спутников перед боем — раненый воин долго не выстоит."
		],
		[
			"Отвар ещё горячий. Если кому-то из отряда понадобится помощь, возвращайтесь к очагу."
		]
	)
	
	_spawn_village_npc(
		npcs_container,
		"NpcBjorn",
		"village_bjorn",
		"Бьёрн",
		"bjorn",
		Vector2(1012.0, 816.0),
		false,
		[
			"Драккар почти готов к выходу: паруса проверены, вёсла на местах, а ветер дует ровно от берега.",
			"Как только уладишь дела в деревне и соберёшь отряд, скажи слово — и мы отвяжем канаты."
		],
		[
			"Корпус крепкий, вода чистая. Команда на пирсе ждёт твоего приказа к отплытию."
		]
	)

func _spawn_village_npc(
	parent_node: Node2D,
	node_name: String,
	p_npc_id: String,
	p_npc_name: String,
	p_companion_id: String,
	p_position: Vector2,
	p_flip_h: bool,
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
	npc.target_visual_height = 54.0
	npc.dialogue_lines = p_dialogue_lines
	npc.repeat_dialogue_lines = p_repeat_lines
	parent_node.add_child(npc)
	return npc

func _handle_return_from_battle() -> void:
	# Приоритет 1: возврат из боя (прямой или уже применённый в Player._ready())
	if GameManager.has_return_position:
		var return_data: Dictionary = GameManager.consume_return_position()
		if bool(return_data.get("valid", false)) and player != null:
			if return_data.has("position") and return_data["position"] is Vector2:
				player.global_position = return_data["position"] as Vector2
			player.unlock_movement()
	elif player != null and player.restored_position_on_ready:
		player.unlock_movement()
	# Приоритет 2: возврат из любого здания к двери того дома, из которого вышел игрок
	elif GameManager.has_village_return_position:
		var village_return: Dictionary = GameManager.consume_village_return_position()
		if bool(village_return.get("valid", false)) and player != null:
			if village_return.has("position") and village_return["position"] is Vector2:
				player.global_position = village_return["position"] as Vector2
			player.unlock_movement()
			player.set_facing_direction("down")
		GameManager.clear_saved_player_position()
	# Приоритет 3: совместимый возврат по saved_player_position
	elif GameManager.has_saved_player_position:
		if player != null:
			player.global_position = GameManager.saved_player_position
			player.unlock_movement()
			player.set_facing_direction("down")
		GameManager.clear_saved_player_position()

func _setup_inventory_overlay() -> void:
	_inventory_overlay = get_node_or_null("InventoryMenuOverlay") as InventoryMenuOverlay
	if _inventory_overlay == null:
		_inventory_overlay = InventoryMenuOverlay.new()
		_inventory_overlay.name = "InventoryMenuOverlay"
		add_child(_inventory_overlay)
	_inventory_overlay.bind_player(player)

func _setup_village_battle_zone() -> void:
	var bounds_rect: Rect2 = _get_local_map_bounds()
	var zone: BattleZone = BattleZone.new()
	zone.name = "VillageOutskirtsBattleZone"
	zone.zone_name = "Окрестности Деревни"
	zone.position = bounds_rect.get_center()
	zone.zone_size = bounds_rect.size
	zone.use_time_based_encounters = true
	zone.min_encounter_seconds = 30.0
	zone.max_encounter_seconds = 45.0
	zone.show_visual_marker = false
	add_child(zone)

func _apply_ground_tone_shader() -> void:
	var splat_rect: ColorRect = get_node_or_null("GroundLayer/GroundSplatRect") as ColorRect
	var ground_tile_map: TileMapLayer = get_node_or_null("GroundLayer/GroundTileMap") as TileMapLayer
	var decor_tile_map: TileMapLayer = get_node_or_null("GroundLayer/GroundDecorTileMap") as TileMapLayer
	var map_sprite: Sprite2D = get_node_or_null("GroundLayer/MapBackground") as Sprite2D
	var pier_sprite: Sprite2D = get_node_or_null("GroundLayer/PierPlanks") as Sprite2D
	if pier_sprite == null:
		pier_sprite = get_node_or_null("GroundLayer/WoodenPier") as Sprite2D

	if splat_rect != null and splat_rect.material is ShaderMaterial:
		var splat_mat: ShaderMaterial = (splat_rect.material as ShaderMaterial).duplicate() as ShaderMaterial
		splat_rect.material = splat_mat
		_splat_shader_material = splat_mat

	if ground_tile_map != null or decor_tile_map != null or map_sprite != null or pier_sprite != null:
		if ResourceLoader.exists(GROUND_TONE_SHADER_PATH):
			var shader: Shader = load(GROUND_TONE_SHADER_PATH) as Shader
			if shader != null:
				_ground_shader_material = ShaderMaterial.new()
				_ground_shader_material.shader = shader
				if ground_tile_map != null:
					ground_tile_map.material = _ground_shader_material
				if decor_tile_map != null:
					decor_tile_map.material = _ground_shader_material
				if map_sprite != null:
					map_sprite.material = _ground_shader_material
				if pier_sprite != null:
					_pier_shader_material = ShaderMaterial.new()
					_pier_shader_material.shader = shader
					pier_sprite.material = _pier_shader_material

	_update_ground_tone_uniforms()

func _update_ground_tone_uniforms() -> void:
	if _splat_shader_material != null:
		_splat_shader_material.set_shader_parameter("ground_saturation", ground_saturation)
		_splat_shader_material.set_shader_parameter("ground_contrast", ground_contrast)
		_splat_shader_material.set_shader_parameter("ground_brightness", ground_brightness)
		_splat_shader_material.set_shader_parameter("ground_tint", ground_tint_color)
	if _ground_shader_material != null:
		_ground_shader_material.set_shader_parameter("saturation", ground_saturation)
		_ground_shader_material.set_shader_parameter("contrast", ground_contrast)
		_ground_shader_material.set_shader_parameter("brightness", ground_brightness)
		_ground_shader_material.set_shader_parameter("tint_color", ground_tint_color)
	if _pier_shader_material != null:
		_pier_shader_material.set_shader_parameter("saturation", clampf(ground_saturation * 0.87, 0.0, 2.0))
		_pier_shader_material.set_shader_parameter("contrast", clampf(ground_contrast * 0.98, 0.0, 2.0))
		_pier_shader_material.set_shader_parameter("brightness", clampf(ground_brightness * 0.76, 0.0, 2.0))
		var pier_tint: Color = Color(
			ground_tint_color.r * 0.85,
			ground_tint_color.g * 0.90,
			minf(1.0, ground_tint_color.b * 0.96),
			ground_tint_color.a
		)
		_pier_shader_material.set_shader_parameter("tint_color", pier_tint)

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

func _setup_contact_shadows() -> void:
	var shadow_tex: ImageTexture = _create_pixel_shadow_texture()
	var shadow_layer: Node2D = get_node_or_null("ContactShadows") as Node2D
	if shadow_layer == null:
		shadow_layer = Node2D.new()
		shadow_layer.name = "ContactShadows"
		shadow_layer.z_index = -5
		add_child(shadow_layer)
	
	# Контактные тени под основаниями зданий
	_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Buildings/HeroHouse", shadow_tex, 0.94, 36.0, Vector2(0.0, -6.0))
	_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Buildings/CentralLonghouse", shadow_tex, 0.94, 44.0, Vector2(0.0, -7.0))
	_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Buildings/UpperRightHouse", shadow_tex, 0.92, 36.0, Vector2(0.0, -6.0))
	_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Buildings/BlacksmithForge", shadow_tex, 0.94, 42.0, Vector2(0.0, -8.0))
	_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Buildings/MarketStall", shadow_tex, 0.94, 34.0, Vector2(0.0, -6.0))
	
	# Контактные тени под крупными пропсами
	_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Props/CampfireAndBenches", shadow_tex, 0.94, 86.0, Vector2(0.0, -46.0))
	_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Props/LanternPost", shadow_tex, 0.42, 16.0, Vector2(22.0, -8.0))
	if get_node_or_null("YSortWorld/Props/WoodenSignpost") != null:
		_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Props/WoodenSignpost", shadow_tex, 0.65, 16.0, Vector2(0.0, -7.0))
	else:
		_add_sprite_contact_shadow(shadow_layer, "YSortWorld/Props/Signpost", shadow_tex, 0.65, 16.0, Vector2(0.0, -7.0))
	
	# Контактная тень под ногами игрока (дочерний Sprite2D)
	_setup_player_contact_shadow(shadow_tex)

func _add_sprite_contact_shadow(
	shadow_layer: Node2D,
	target_path: String,
	shadow_tex: ImageTexture,
	width_ratio: float,
	shadow_height: float,
	base_offset: Vector2
) -> void:
	var target: Sprite2D = get_node_or_null(target_path) as Sprite2D
	if target == null:
		return
	var shadow_name: String = target.name + "Shadow"
	if shadow_layer.get_node_or_null(shadow_name) != null:
		return
	
	var local_size: Vector2 = _get_sprite_local_size(target)
	var abs_scale: Vector2 = target.scale.abs()
	var visual_width: float = local_size.x * abs_scale.x
	var local_center_x: float = target.offset.x if target.centered else (target.offset.x + local_size.x * 0.5)
	var local_bottom_y: float = (target.offset.y + local_size.y * 0.5) if target.centered else (target.offset.y + local_size.y)
	var world_base: Vector2 = target.global_position + Vector2(local_center_x * target.scale.x, local_bottom_y * target.scale.y)
	var local_pos: Vector2 = shadow_layer.to_local(world_base) + base_offset
	var target_width: float = maxf(16.0, visual_width * width_ratio)
	
	var shadow_sprite: Sprite2D = Sprite2D.new()
	shadow_sprite.name = shadow_name
	shadow_sprite.texture = shadow_tex
	shadow_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shadow_sprite.centered = true
	shadow_sprite.position = Vector2(roundf(local_pos.x), roundf(local_pos.y))
	shadow_sprite.scale = Vector2(target_width / float(SHADOW_TEX_WIDTH), shadow_height / float(SHADOW_TEX_HEIGHT))
	shadow_layer.add_child(shadow_sprite)

func _setup_player_contact_shadow(shadow_tex: ImageTexture) -> void:
	if player == null:
		return
	if player.get_node_or_null("ContactShadow") != null:
		return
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

func _setup_village_lighting() -> void:
	_ambient_modulate = get_node_or_null("VillageAmbientModulate") as CanvasModulate
	if _ambient_modulate == null:
		_ambient_modulate = CanvasModulate.new()
		_ambient_modulate.name = "VillageAmbientModulate"
		add_child(_ambient_modulate)
	_ambient_modulate.color = _resolve_village_ambient_color()
	
	var lights_layer: Node2D = get_node_or_null("VillageLights") as Node2D
	if lights_layer == null:
		lights_layer = Node2D.new()
		lights_layer.name = "VillageLights"
		add_child(lights_layer)
	
	# 1. Костёр (CampfireAndBenches) — широкий яркий тёплый свет + искры
	_add_sprite_light(
		lights_layer,
		"CampfireLight",
		"YSortWorld/Props/CampfireAndBenches",
		Vector2(0.498, 0.394),
		Color.html("#ff9d3b"),
		1.35, 3.2, 0.22, 0.14, 5.4, 0.4,
		0.24, true, 10, 14.0
	)
	
	# 2. Кузница (BlacksmithForge) — красно-оранжевый свет из устья горна на наковальню + редкие искры
	_add_sprite_light(
		lights_layer,
		"BlacksmithForgeLight",
		"YSortWorld/Buildings/BlacksmithForge",
		Vector2(0.254, 0.703),
		Color.html("#ff6a2b"),
		1.15, 2.4, 0.16, 0.09, 4.6, 1.7,
		0.22, true, 5, 10.0
	)
	
	# 3. Окна домов (HeroHouse и UpperRightHouse) — по 2 мягких янтарных пятна, без искр
	_add_sprite_light(
		lights_layer,
		"HeroHouseWindowLeftLight",
		"YSortWorld/Buildings/HeroHouse",
		Vector2(0.277, 0.752),
		Color.html("#ffb84d"),
		0.75, 1.35, 0.04, 0.02, 2.6, 2.5,
		0.17, false, 0, 6.0
	)
	_add_sprite_light(
		lights_layer,
		"HeroHouseWindowRightLight",
		"YSortWorld/Buildings/HeroHouse",
		Vector2(0.766, 0.757),
		Color.html("#ffb84d"),
		0.75, 1.35, 0.04, 0.02, 2.6, 3.9,
		0.17, false, 0, 6.0
	)
	_add_sprite_light(
		lights_layer,
		"UpperRightHouseWindowLeftLight",
		"YSortWorld/Buildings/UpperRightHouse",
		Vector2(0.277, 0.752),
		Color.html("#ffb84d"),
		0.75, 1.35, 0.04, 0.02, 2.5, 4.8,
		0.17, false, 0, 6.0
	)
	_add_sprite_light(
		lights_layer,
		"UpperRightHouseWindowRightLight",
		"YSortWorld/Buildings/UpperRightHouse",
		Vector2(0.766, 0.757),
		Color.html("#ffb84d"),
		0.75, 1.35, 0.04, 0.02, 2.7, 5.9,
		0.17, false, 0, 6.0
	)
	
	# 4. Факелы у входа главного дома (CentralLonghouse)
	_add_sprite_light(
		lights_layer,
		"LonghouseTorchLeftLight",
		"YSortWorld/Buildings/CentralLonghouse",
		Vector2(0.347, 0.741),
		Color.html("#ff8c32"),
		1.0, 1.75, 0.14, 0.07, 5.0, 1.1,
		0.20, false, 0, 6.0
	)
	_add_sprite_light(
		lights_layer,
		"LonghouseTorchRightLight",
		"YSortWorld/Buildings/CentralLonghouse",
		Vector2(0.701, 0.740),
		Color.html("#ff8c32"),
		1.0, 1.75, 0.14, 0.07, 5.2, 3.3,
		0.20, false, 0, 6.0
	)
	
	# 5. Фонарный столб (LanternPost) — подвесной фонарь + слабый отсвет у основания
	_add_sprite_light(
		lights_layer,
		"LanternPostLampLight",
		"YSortWorld/Props/LanternPost",
		Vector2(0.491, 0.432),
		Color.html("#ffae42"),
		0.95, 1.45, 0.07, 0.03, 3.2, 2.2,
		0.20, false, 0, 6.0
	)
	_add_sprite_light(
		lights_layer,
		"LanternPostBaseGlow",
		"YSortWorld/Props/LanternPost",
		Vector2(0.720, 0.940),
		Color.html("#ffae42"),
		0.42, 1.05, 0.03, 0.02, 3.2, 2.2,
		0.16, false, 0, 6.0
	)

func _get_sprite_uv_world_position(sprite: Sprite2D, uv: Vector2) -> Vector2:
	var local_size: Vector2 = _get_sprite_local_size(sprite)
	var local_origin: Vector2 = (-local_size * 0.5 if sprite.centered else Vector2.ZERO) + sprite.offset
	var local_point: Vector2 = local_origin + Vector2(local_size.x * uv.x, local_size.y * uv.y)
	return sprite.to_global(local_point)

func _add_sprite_light(
	lights_layer: Node2D,
	light_name: String,
	target_path: String,
	uv: Vector2,
	color: Color,
	energy: float,
	scale_val: float,
	energy_amp: float,
	scale_amp: float,
	speed: float,
	phase: float,
	halo_a: float,
	embers: bool,
	ember_cnt: int,
	ember_rad: float
) -> void:
	if lights_layer.get_node_or_null(light_name) != null:
		return
	var target: Sprite2D = get_node_or_null(target_path) as Sprite2D
	if target == null:
		return
	var world_pos: Vector2 = _get_sprite_uv_world_position(target, uv)
	var light: FlickeringLight2D = FlickeringLight2D.new()
	light.name = light_name
	light.position = lights_layer.to_local(world_pos)
	light.light_color = color
	light.base_energy = energy
	light.base_scale = scale_val
	light.energy_amplitude = energy_amp
	light.scale_amplitude = scale_amp
	light.flicker_speed = speed
	light.phase_offset = phase
	light.halo_alpha = halo_a
	light.enable_embers = embers
	if embers:
		light.ember_amount = ember_cnt
		light.ember_emission_radius = ember_rad
	lights_layer.add_child(light)

# =========================================================================
# КАТСЦЕНА ОТПЛЫТИЯ ДРАККАРА И ТРИГГЕР НА ПИРСЕ
# =========================================================================

## Публичная обёртка запуска катсцены отплытия драккара из деревни
func start_drakkar_voyage_cutscene(with_shipwreck: bool = true, next_scene_path: String = "") -> void:
	if _active_cutscene != null or _drakkar_node == null or not is_inside_tree():
		return
	_close_departure_confirm_modal(false)
	
	if GameManager != null and GameManager.is_drakkar_departed and next_scene_path.strip_edges().is_empty():
		GameManager.reset_voyage_state()
		_drakkar_node.position = _drakkar_initial_pos
		_sync_drakkar_departure_visuals()
	
	_drakkar_node.position = _drakkar_initial_pos
	_drakkar_node.visible = true
	
	if is_instance_valid(_voyage_test_hud_layer):
		_voyage_test_hud_layer.visible = false
	if is_instance_valid(_inventory_overlay):
		if _inventory_overlay.has_method("close_menu"):
			_inventory_overlay.call("close_menu")
		_inventory_overlay.visible = false
	
	_active_cutscene = DrakkarCutsceneClass.new()
	_active_cutscene.name = "DrakkarVoyageCutscene"
	add_child(_active_cutscene)
	
	var mode: DrakkarCutsceneClass.VoyageMode = (
		DrakkarCutsceneClass.VoyageMode.VOYAGE_AND_SHIPWRECK
		if with_shipwreck
		else DrakkarCutsceneClass.VoyageMode.DEPART_ONLY
	)
	var intro_copy: Array[String] = []
	intro_copy.assign(DEFAULT_VOYAGE_INTRO_LINES)
	var storm_copy: Array[String] = []
	if with_shipwreck:
		storm_copy.assign(DEFAULT_VOYAGE_STORM_LINES)
	
	await _active_cutscene.play(
		self,
		player,
		_drakkar_node,
		mode,
		intro_copy,
		storm_copy,
		next_scene_path,
		_pier_companion_npc
	)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	_active_cutscene = null
	_sync_drakkar_departure_visuals()
	if is_instance_valid(_inventory_overlay):
		_inventory_overlay.visible = true
	if is_instance_valid(_voyage_test_hud_layer):
		_voyage_test_hud_layer.visible = enable_voyage_test_hud

## Сбрасывает состояние отплытия и возвращает драккар с Бьёрном на пирс (для повторного теста)
func reset_drakkar_for_testing() -> void:
	if _active_cutscene != null:
		return
	if GameManager != null:
		GameManager.reset_voyage_state()
	if is_instance_valid(_drakkar_node):
		_drakkar_node.position = _drakkar_initial_pos
	_sync_drakkar_departure_visuals()

func _setup_drakkar_voyage_system() -> void:
	_drakkar_node = get_node_or_null("YSortWorld/Drakkar") as Node2D
	if _drakkar_node != null:
		_drakkar_initial_pos = Vector2(roundf(_drakkar_node.position.x), roundf(_drakkar_node.position.y))
	_pier_companion_npc = get_node_or_null("YSortWorld/NPCs/NpcBjorn") as NPC
	if _pier_companion_npc == null and is_instance_valid(_crew_einar_npc):
		_pier_companion_npc = _crew_einar_npc
	
	_sync_drakkar_departure_visuals()
	if enable_voyage_test_hud:
		_setup_voyage_test_hud()

func _ensure_pier_departure_trigger() -> void:
	if is_instance_valid(_pier_departure_trigger):
		return
	var triggers_root: Node = get_node_or_null("Triggers")
	var target_parent: Node = triggers_root if triggers_root != null else self
	_pier_departure_trigger = target_parent.get_node_or_null("Interactable_pier_drakkar_departure") as InteractableObject
	if _pier_departure_trigger == null:
		_pier_departure_trigger = InteractableObject.create_interactable(
			"pier_drakkar_departure",
			"Драккар у пирса",
			Vector2(1042.0, 882.0),
			Vector2(68.0, 62.0),
			[],
			"[E] Отплыть на драккаре"
		)
		_pier_departure_trigger.prompt_offset = Vector2(0.0, -44.0)
		_pier_departure_trigger.debug_show_zone = false
		target_parent.add_child(_pier_departure_trigger)
	if not _pier_departure_trigger.interacted.is_connected(_on_pier_departure_interacted):
		_pier_departure_trigger.interacted.connect(_on_pier_departure_interacted)

func _sync_drakkar_departure_visuals() -> void:
	var departed: bool = GameManager != null and GameManager.is_drakkar_departed
	var prologue_blocking_pier: bool = false
	if GameManager != null and GameManager.prologue_state != null:
		var st: PrologueQuestStateClass.Stage = GameManager.prologue_state.stage
		prologue_blocking_pier = (
			st != PrologueQuestStateClass.Stage.READY_TO_DEPART
			and st != PrologueQuestStateClass.Stage.COMPLETED
		)
	if is_instance_valid(_drakkar_node):
		_drakkar_node.visible = not departed
	if is_instance_valid(_pier_companion_npc):
		DrakkarCutsceneClass.set_companion_npc_present(_pier_companion_npc, not departed)
	if departed or prologue_blocking_pier:
		if is_instance_valid(_pier_departure_trigger):
			_pier_departure_trigger.queue_free()
			_pier_departure_trigger = null
	else:
		_ensure_pier_departure_trigger()

func _on_pier_departure_interacted(_p: Player, _obj_id: String) -> void:
	if _active_cutscene != null or _is_prologue_overlay_active:
		return
	if GameManager != null and GameManager.is_drakkar_departed:
		return
	if Time.get_ticks_msec() < _scene_enter_grace_until_msec:
		return
	if GameManager != null and GameManager.prologue_state != null and GameManager.prologue_state.stage == PrologueQuestStateClass.Stage.READY_TO_DEPART:
		_start_prologue_final_voyage()
		return
	_open_departure_confirm_modal()

func _open_departure_confirm_modal() -> void:
	if is_instance_valid(player):
		player.is_locked = true
	if not is_instance_valid(_confirm_layer):
		_build_departure_confirm_modal()
	_confirm_layer.visible = true

func _close_departure_confirm_modal(unlock_player: bool) -> void:
	if is_instance_valid(_confirm_layer):
		_confirm_layer.visible = false
	if unlock_player and _active_cutscene == null and is_instance_valid(player):
		player.is_locked = false

func _build_departure_confirm_modal() -> void:
	_confirm_layer = CanvasLayer.new()
	_confirm_layer.name = "DrakkarConfirmLayer"
	_confirm_layer.layer = 28
	_confirm_layer.visible = false
	add_child(_confirm_layer)
	
	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.position = Vector2.ZERO
	backdrop.size = Vector2(640.0, 360.0)
	backdrop.color = Color(0.02, 0.04, 0.08, 0.58)
	_confirm_layer.add_child(backdrop)
	
	_confirm_panel = PanelContainer.new()
	_confirm_panel.name = "ConfirmPanel"
	_confirm_panel.position = Vector2(165.0, 106.0)
	_confirm_panel.size = Vector2(310.0, 148.0)
	_confirm_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_confirm_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		_confirm_panel.theme = px_theme
	_confirm_layer.add_child(_confirm_panel)
	
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_confirm_panel.add_child(vbox)
	
	var title_lbl: Label = Label.new()
	title_lbl.text = "Отплытие на драккаре"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 10)
	title_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	title_lbl.add_theme_constant_override("outline_size", 1)
	title_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(title_lbl)
	
	var desc_lbl: Label = Label.new()
	desc_lbl.text = "Команда готова отвязать канаты. Выйти в море сейчас?"
	desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_font_size_override("font_size", 8)
	desc_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_PRIMARY)
	desc_lbl.add_theme_constant_override("outline_size", 1)
	desc_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(desc_lbl)
	
	var storm_btn: Button = _create_voyage_modal_button("Отплыть (шторм и крушение)", true)
	storm_btn.pressed.connect(func() -> void:
		start_drakkar_voyage_cutscene(true, "")
	)
	vbox.add_child(storm_btn)
	
	var depart_btn: Button = _create_voyage_modal_button("Отплыть (только отплытие)", false)
	depart_btn.pressed.connect(func() -> void:
		start_drakkar_voyage_cutscene(false, "")
	)
	vbox.add_child(depart_btn)
	
	var cancel_btn: Button = _create_voyage_modal_button("Остаться в деревне", false)
	cancel_btn.pressed.connect(func() -> void:
		_close_departure_confirm_modal(true)
	)
	vbox.add_child(cancel_btn)

func _create_voyage_modal_button(p_text: String, gold_accent: bool) -> Button:
	var btn: Button = Button.new()
	btn.text = p_text
	btn.custom_minimum_size = Vector2(260.0, 22.0)
	btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.add_theme_font_size_override("font_size", 8)
	InventoryVisualFactory.style_iron_button(btn, gold_accent)
	return btn

func _setup_voyage_test_hud() -> void:
	if is_instance_valid(_voyage_test_hud_layer):
		return
	_voyage_test_hud_layer = CanvasLayer.new()
	_voyage_test_hud_layer.name = "VoyageTestHudLayer"
	_voyage_test_hud_layer.layer = 18
	add_child(_voyage_test_hud_layer)
	
	var root_box: VBoxContainer = VBoxContainer.new()
	root_box.name = "VoyageTestRoot"
	root_box.position = Vector2(8.0, 8.0)
	root_box.add_theme_constant_override("separation", 4)
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		root_box.theme = px_theme
	_voyage_test_hud_layer.add_child(root_box)
	
	var toggle_btn: Button = Button.new()
	toggle_btn.name = "ToggleVoyageTestButton"
	toggle_btn.text = "⛵ Тест отплытия"
	toggle_btn.custom_minimum_size = Vector2(118.0, 20.0)
	toggle_btn.focus_mode = Control.FOCUS_NONE
	toggle_btn.add_theme_font_size_override("font_size", 8)
	InventoryVisualFactory.style_iron_button(toggle_btn, true)
	root_box.add_child(toggle_btn)
	
	_voyage_test_menu_box = HBoxContainer.new()
	_voyage_test_menu_box.name = "VoyageTestActions"
	_voyage_test_menu_box.visible = false
	_voyage_test_menu_box.add_theme_constant_override("separation", 4)
	root_box.add_child(_voyage_test_menu_box)
	
	toggle_btn.pressed.connect(func() -> void:
		if is_instance_valid(_voyage_test_menu_box):
			_voyage_test_menu_box.visible = not _voyage_test_menu_box.visible
	)
	
	var btn_storm: Button = Button.new()
	btn_storm.text = "Шторм"
	btn_storm.custom_minimum_size = Vector2(62.0, 20.0)
	btn_storm.focus_mode = Control.FOCUS_NONE
	btn_storm.add_theme_font_size_override("font_size", 8)
	InventoryVisualFactory.style_iron_button(btn_storm, true)
	btn_storm.pressed.connect(func() -> void:
		start_drakkar_voyage_cutscene(true, "")
	)
	_voyage_test_menu_box.add_child(btn_storm)
	
	var btn_depart: Button = Button.new()
	btn_depart.text = "Отплытие"
	btn_depart.custom_minimum_size = Vector2(72.0, 20.0)
	btn_depart.focus_mode = Control.FOCUS_NONE
	btn_depart.add_theme_font_size_override("font_size", 8)
	InventoryVisualFactory.style_iron_button(btn_depart, false)
	btn_depart.pressed.connect(func() -> void:
		start_drakkar_voyage_cutscene(false, "")
	)
	_voyage_test_menu_box.add_child(btn_depart)
	
	var btn_reset: Button = Button.new()
	btn_reset.text = "Сброс корабля"
	btn_reset.custom_minimum_size = Vector2(92.0, 20.0)
	btn_reset.focus_mode = Control.FOCUS_NONE
	btn_reset.add_theme_font_size_override("font_size", 8)
	InventoryVisualFactory.style_iron_button(btn_reset, false)
	btn_reset.pressed.connect(func() -> void:
		reset_drakkar_for_testing()
	)
	_voyage_test_menu_box.add_child(btn_reset)
	
	var btn_reset_prologue: Button = Button.new()
	btn_reset_prologue.text = "Сброс пролога"
	btn_reset_prologue.custom_minimum_size = Vector2(94.0, 20.0)
	btn_reset_prologue.focus_mode = Control.FOCUS_NONE
	btn_reset_prologue.add_theme_font_size_override("font_size", 8)
	InventoryVisualFactory.style_iron_button(btn_reset_prologue, false)
	btn_reset_prologue.pressed.connect(func() -> void:
		if GameManager != null:
			GameManager.reset_prologue_for_replay()
	)
	_voyage_test_menu_box.add_child(btn_reset_prologue)
	
	if is_instance_valid(_inventory_overlay):
		if _inventory_overlay.has_signal("inventory_opened") and not _inventory_overlay.inventory_opened.is_connected(_on_inventory_overlay_opened):
			_inventory_overlay.inventory_opened.connect(_on_inventory_overlay_opened)
		if _inventory_overlay.has_signal("inventory_closed") and not _inventory_overlay.inventory_closed.is_connected(_on_inventory_overlay_closed):
			_inventory_overlay.inventory_closed.connect(_on_inventory_overlay_closed)

func _on_inventory_overlay_opened() -> void:
	if is_instance_valid(_voyage_test_hud_layer):
		_voyage_test_hud_layer.visible = false
	if is_instance_valid(_prologue_hud):
		_prologue_hud.set_hud_hidden(true)

func _on_inventory_overlay_closed() -> void:
	if is_instance_valid(_voyage_test_hud_layer) and _active_cutscene == null and not _is_prologue_overlay_active:
		_voyage_test_hud_layer.visible = enable_voyage_test_hud
	if is_instance_valid(_prologue_hud) and _active_cutscene == null and not _is_prologue_overlay_active:
		_prologue_hud.set_hud_hidden(false)

# =========================================================================
# КВЕСТОВАЯ ЦЕПОЧКА ПРОЛОГА В ДЕРЕВНЕ СИГТУНА (П.2, П.3, П.5, П.6)
# =========================================================================

func _setup_prologue_hud() -> void:
	_prologue_hud = PrologueObjectiveHudClass.new()
	_prologue_hud.name = "PrologueObjectiveHud"
	add_child(_prologue_hud)

func _resolve_village_ambient_color() -> Color:
	if GameManager == null or GameManager.prologue_state == null:
		return ambient_tint
	var pstate: PrologueQuestStateClass = GameManager.prologue_state
	if not pstate.is_prologue_active():
		return ambient_tint
	if pstate.is_evening_or_night():
		return Color(0.38, 0.44, 0.60, 1.0)
	if pstate.is_dawn():
		return Color(0.92, 0.82, 0.74, 1.0)
	return Color(0.84, 0.88, 0.96, 1.0)

func _apply_prologue_time_of_day_lighting() -> void:
	if is_instance_valid(_ambient_modulate):
		_ambient_modulate.color = _resolve_village_ambient_color()

func _setup_prologue_village_npcs(npcs_container: Node2D) -> void:
	var pstate: PrologueQuestStateClass = GameManager.prologue_state
	
	# 1. Дядя Ингвар у костра рядом с домом
	_ingvar_npc = _spawn_village_npc(
		npcs_container,
		"NpcIngvar",
		"prologue_ingvar",
		"Дядя Ингвар",
		"halfdan",
		Vector2(676.0, 488.0),
		false,
		[
			"А, Рагнар! Доброе утро. Чуешь, какой ветер тянет с моря? Не иначе как к вечеру буран накроет.",
			"На трактах снова неспокойно — лесные разбойники сбились в шайки. Задержится наш обоз, как пить дать.",
			"Не зевай, ступай на восток в порт к брату Эйнуру — у него с рассвета куча плотницких заказов, да и модель ярлу дорезать надо."
		],
		[
			"Иди в порт к брату Эйнуру. К вечеру закончите работу, а я пока пригляжу за воротами."
		]
	)
	if not _ingvar_npc.interaction_finished.is_connected(_on_ingvar_dialogue_finished):
		_ingvar_npc.interaction_finished.connect(_on_ingvar_dialogue_finished)
	
	# 2. Необязательные NPC рынка: Торговец с тележкой и Лавочник Олаф
	var market_cart_lines: Array[String] = []
	if pstate.stage == PrologueQuestStateClass.Stage.READY_TO_DEPART:
		market_cart_lines = [
			"Слышал, обоз вернулся к рассвету! Теперь и пилы, и точильные камни снова в достатке."
		]
	else:
		market_cart_lines = [
			"Пусто пока на тележке, парень. Ни хорошей пилы, ни точильного камня — обоз задерживается где-то на западном тракте.",
			"Говорят, клановые распри развязали руки разбойникам. Как Эйнур без нового камня справляется — ума не приложу!"
		]
	_cart_merchant_npc = _spawn_village_npc(
		npcs_container,
		"NpcCartMerchant",
		"prologue_cart_merchant",
		"Торговец с тележкой",
		"einar",
		Vector2(1188.0, 664.0),
		false,
		market_cart_lines,
		market_cart_lines
	)
	if not _cart_merchant_npc.interaction_finished.is_connected(_on_cart_merchant_finished):
		_cart_merchant_npc.interaction_finished.connect(_on_cart_merchant_finished)
	
	var olaf_lines: Array[String] = []
	if pstate.stage == PrologueQuestStateClass.Stage.READY_TO_DEPART:
		olaf_lines = [
			"Наконец-то лес очистили и обоз прошёл! Удачи в плавании, Рагнар!"
		]
	else:
		olaf_lines = [
			"Олаф: «Товар на прилавке почти весь вышел. Пока обоз из-за бандитов стоит в лесу, ни гвоздей, ни точил не жди.»"
		]
	_olaf_npc = _spawn_village_npc(
		npcs_container,
		"NpcOlaf",
		"prologue_olaf",
		"Лавочник Олаф",
		"bjorn",
		Vector2(1346.0, 664.0),
		true,
		olaf_lines,
		olaf_lines
	)
	if not _olaf_npc.interaction_finished.is_connected(_on_olaf_finished):
		_olaf_npc.interaction_finished.connect(_on_olaf_finished)
	
	# 3. Брат Эйнур у входа в портовую мастерскую (пока заказы не завершены)
	if pstate.stage < PrologueQuestStateClass.Stage.REPORT_TO_JARL:
		var einur_lines: Array[String] = []
		if pstate.stage < PrologueQuestStateClass.Stage.WORK_AT_EINUR:
			einur_lines = [
				"Рагнар! Прежде чем браться за топор и стамеску, загляни к дяде Ингвару у костра — он звал тебя."
			]
		else:
			einur_lines = [
				"Вовремя ты, братишка! Сначала уберём верстак, потом добьём три заказа, а под конец — «Великий Змей» для самого ярла.",
				"Становись к доске!"
			]
		_einur_npc = _spawn_village_npc(
			npcs_container,
			"NpcEinur",
			"prologue_einur",
			"Брат Эйнур",
			"einar",
			Vector2(1018.0, 774.0),
			true,
			einur_lines,
			einur_lines
		)
		if not _einur_npc.interaction_finished.is_connected(_on_einur_dialogue_finished):
			_einur_npc.interaction_finished.connect(_on_einur_dialogue_finished)
	
	# 4. Купец Ульман у западного края деревни (после аудиенции у ярла)
	if (
		pstate.stage == PrologueQuestStateClass.Stage.PICKUP_WEAPONS_AND_MEET_ULMAN
		or pstate.stage == PrologueQuestStateClass.Stage.NIGHT_FOREST_AMBUSH
	):
		var ulman_lines: Array[String] = []
		if pstate.stage == PrologueQuestStateClass.Stage.PICKUP_WEAPONS_AND_MEET_ULMAN:
			ulman_lines = [
				"Рагнар, без оружия на ночную тропу нельзя! Забери дома отцовское копьё и круглый щит — я подожду здесь."
			]
		else:
			ulman_lines = [
				"Копьё и щит при тебе — вот это дело! Я выследил троих грабителей на опушке чуть западнее частокола.",
				"Идём тихо, держась за кустами."
			]
		_ulman_west_npc = _spawn_village_npc(
			npcs_container,
			"NpcUlmanWest",
			"prologue_ulman_west",
			"Купец Ульман",
			"ingrid",
			Vector2(196.0, 470.0),
			false,
			ulman_lines,
			ulman_lines
		)
		if not _ulman_west_npc.interaction_finished.is_connected(_on_ulman_west_finished):
			_ulman_west_npc.interaction_finished.connect(_on_ulman_west_finished)
	
	# 5. Экипаж драккара на рассвете (Яр, Эйнар, Торвальд)
	if pstate.stage == PrologueQuestStateClass.Stage.READY_TO_DEPART:
		_crew_jar_npc = _spawn_village_npc(
			npcs_container,
			"NpcCrewJar",
			"prologue_crew_jar",
			"Яр",
			"halfdan",
			Vector2(936.0, 816.0),
			false,
			["Обоз с лесом благополучно дошёл до верфи. Пора поднимать парус, Рагнар!"],
			["Подходи к краю пирса, как будешь готов к отплытию."]
		)
		_crew_einar_npc = _spawn_village_npc(
			npcs_container,
			"NpcCrewEinar",
			"prologue_crew_einar",
			"Эйнар",
			"einar",
			Vector2(980.0, 822.0),
			false,
			["После ночной вылазки ты заслужил место на носу драккара! Все ждут только тебя."],
			["Канаты готовы — шаг к краю пирса, и отходим."]
		)
		_crew_thorvald_npc = _spawn_village_npc(
			npcs_container,
			"NpcCrewThorvald",
			"prologue_crew_thorvald",
			"Торвальд",
			"bjorn",
			Vector2(1024.0, 814.0),
			true,
			["Ветер ровный, вода чистая. Скоро оставим берега Сигтуны позади."],
			["Ждём твоей команды у трапа драккара."]
		)

func _on_ingvar_dialogue_finished(_p: Player, _id: String) -> void:
	if GameManager == null or GameManager.prologue_state == null:
		return
	var pstate: PrologueQuestStateClass = GameManager.prologue_state
	if pstate.stage == PrologueQuestStateClass.Stage.TALK_TO_INGVAR or pstate.stage == PrologueQuestStateClass.Stage.WAKE_UP_HOME:
		pstate.talked_ingvar = true
		pstate.set_stage(PrologueQuestStateClass.Stage.WORK_AT_EINUR)
		if is_instance_valid(_einur_npc):
			var ready_lines: Array[String] = [
				"Вовремя ты, братишка! Сначала уберём верстак, потом добьём три заказа, а под конец — «Великий Змей» для самого ярла.",
				"Становись к доске!"
			]
			_einur_npc.dialogue_lines = ready_lines
			_einur_npc.repeat_dialogue_lines = ready_lines
		if is_instance_valid(_prologue_hud):
			_prologue_hud.show_toast("Дядя Ингвар направил вас в порт к Эйнуру")

func _on_cart_merchant_finished(_p: Player, _id: String) -> void:
	if GameManager != null and GameManager.prologue_state != null:
		GameManager.prologue_state.talked_cart_merchant = true

func _on_olaf_finished(_p: Player, _id: String) -> void:
	if GameManager != null and GameManager.prologue_state != null:
		GameManager.prologue_state.talked_olaf = true

func _on_einur_dialogue_finished(_p: Player, _id: String) -> void:
	if GameManager == null or GameManager.prologue_state == null:
		return
	var pstate: PrologueQuestStateClass = GameManager.prologue_state
	if pstate.stage != PrologueQuestStateClass.Stage.WORK_AT_EINUR or pstate.carpentry_done:
		return
	_start_einur_carpentry_minigame()

func _start_einur_carpentry_minigame() -> void:
	if _is_prologue_overlay_active or not is_inside_tree():
		return
	_is_prologue_overlay_active = true
	if is_instance_valid(player):
		player.is_locked = true
	_set_world_overlays_hidden(true)
	
	var carpentry: CarpentryQTEOverlayClass = CarpentryQTEOverlayClass.new()
	carpentry.name = "CarpentryQTEOverlay"
	add_child(carpentry)
	await carpentry.carpentry_completed
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	_is_prologue_overlay_active = false
	if GameManager != null and GameManager.prologue_state != null:
		GameManager.ensure_inventory_initialized()
		if GameManager.inventory != null:
			GameManager.inventory.add_item(PrologueQuestStateClass.create_great_serpent_model_item(), 1)
		GameManager.prologue_state.carpentry_done = true
		GameManager.prologue_state.set_stage(PrologueQuestStateClass.Stage.REPORT_TO_JARL)
	
	_apply_prologue_time_of_day_lighting()
	if is_instance_valid(_einur_npc):
		DrakkarCutsceneClass.set_companion_npc_present(_einur_npc, false)
	_set_world_overlays_hidden(false)
	if is_instance_valid(player):
		player.is_locked = false
	if is_instance_valid(_prologue_hud):
		_prologue_hud.show_toast("Получено: Модель драккара «Великий Змей»")

func _on_ulman_west_finished(_p: Player, _id: String) -> void:
	if GameManager == null or GameManager.prologue_state == null:
		return
	if GameManager.prologue_state.stage != PrologueQuestStateClass.Stage.NIGHT_FOREST_AMBUSH:
		return
	_start_night_ambush_sequence()

func _start_night_ambush_sequence() -> void:
	if _is_prologue_overlay_active or not is_inside_tree():
		return
	_is_prologue_overlay_active = true
	if is_instance_valid(player):
		player.is_locked = true
	_set_world_overlays_hidden(true)
	
	var ambush: PrologueAmbushControllerClass = PrologueAmbushControllerClass.new()
	ambush.name = "PrologueAmbushController"
	add_child(ambush)
	await ambush.ambush_sequence_finished
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	_is_prologue_overlay_active = false
	if GameManager != null:
		var return_pos: Vector2 = player.global_position if is_instance_valid(player) else Vector2(210.0, 470.0)
		GameManager.start_custom_battle(
			PrologueQuestStateClass.create_prologue_ambush_enemies(),
			GameManager.build_prologue_ambush_party(),
			GameManager.village_scene_path,
			return_pos,
			PrologueQuestStateClass.AMBUSH_ENCOUNTER_ID,
			GameManager.DEFAULT_BATTLE_SCENE_PATH,
			"winter_forest"
		)

func _start_prologue_final_voyage() -> void:
	if _active_cutscene != null or _drakkar_node == null or not is_inside_tree():
		return
	_close_departure_confirm_modal(false)
	_is_prologue_overlay_active = true
	_set_world_overlays_hidden(true)
	
	_drakkar_node.position = _drakkar_initial_pos
	_drakkar_node.visible = true
	
	_active_cutscene = DrakkarCutsceneClass.new()
	_active_cutscene.name = "DrakkarVoyageCutscene"
	add_child(_active_cutscene)
	
	var intro_copy: Array[String] = []
	intro_copy.assign(PROLOGUE_FINAL_INTRO_LINES)
	var storm_copy: Array[String] = []
	storm_copy.assign(PROLOGUE_FINAL_STORM_LINES)
	
	if is_instance_valid(_crew_jar_npc):
		DrakkarCutsceneClass.set_companion_npc_present(_crew_jar_npc, false)
	if is_instance_valid(_crew_thorvald_npc):
		DrakkarCutsceneClass.set_companion_npc_present(_crew_thorvald_npc, false)
	var companion_for_cutscene: Node2D = _crew_einar_npc if is_instance_valid(_crew_einar_npc) else _pier_companion_npc
	
	await _active_cutscene.play(
		self,
		player,
		_drakkar_node,
		DrakkarCutsceneClass.VoyageMode.VOYAGE_AND_SHIPWRECK,
		intro_copy,
		storm_copy,
		"",
		companion_for_cutscene
	)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	_active_cutscene = null
	if is_instance_valid(player):
		player.is_locked = true
	if GameManager != null and GameManager.prologue_state != null:
		GameManager.prologue_state.set_stage(PrologueQuestStateClass.Stage.COMPLETED)
	
	if is_instance_valid(_prologue_hud):
		_prologue_hud.set_hud_hidden(true)
		_prologue_hud.show_prologue_complete_screen(
			Callable(self, "_on_prologue_continue_free_roam"),
			Callable(self, "_on_prologue_replay_requested")
		)
	else:
		_on_prologue_continue_free_roam()

func _on_prologue_continue_free_roam() -> void:
	_is_prologue_overlay_active = false
	_apply_prologue_time_of_day_lighting()
	_setup_temp_test_battle_zone()
	var npcs_container: Node2D = get_node_or_null("YSortWorld/NPCs") as Node2D
	if npcs_container != null:
		for child: Node in npcs_container.get_children():
			child.queue_free()
		_spawn_free_roam_village_npcs(npcs_container)
		_pier_companion_npc = npcs_container.get_node_or_null("NpcBjorn") as NPC
	_sync_drakkar_departure_visuals()
	_set_world_overlays_hidden(false)
	if is_instance_valid(player):
		player.is_locked = false

func _on_prologue_replay_requested() -> void:
	_is_prologue_overlay_active = false
	if GameManager != null:
		GameManager.reset_prologue_for_replay()

func _set_world_overlays_hidden(should_hide: bool) -> void:
	if is_instance_valid(_prologue_hud):
		_prologue_hud.set_hud_hidden(should_hide)
	if is_instance_valid(_voyage_test_hud_layer):
		_voyage_test_hud_layer.visible = false if should_hide else enable_voyage_test_hud
	if is_instance_valid(_inventory_overlay):
		if should_hide and _inventory_overlay.has_method("close_menu"):
			_inventory_overlay.call("close_menu")
		_inventory_overlay.visible = not should_hide
