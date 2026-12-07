# res://scenes/battle.gd
class_name BattleArena
extends Node2D

const MAP_WIDTH: float = 1280.0
const MAP_HEIGHT: float = 783.0
const LOCATION_TEXTURE_PATH: String = "res://assets/locations/interiors/home.png"
const SHADOW_TEX_WIDTH: int = 64
const SHADOW_TEX_HEIGHT: int = 32
const SHADOW_BASE_COLOR: Color = Color(0.047058824, 0.0627451, 0.14117648, 1.0)
const SHADOW_MAX_ALPHA: float = 0.42

## Идентификатор локации для привязки фона боевой арены
@export var location_id: String = "home"
## Начальная точка появления игрока у камина (при старте игры по F5)
@export var default_spawn_position: Vector2 = Vector2(640.0, 265.0)
## Точка появления игрока над нижним дверным ковриком при входе из деревни
@export var entry_spawn_position: Vector2 = Vector2(640.0, 580.0)
## Масштаб персонажа под пропорции интерьера 1280x783 (согласован с 1.45x для 960x540)
@export var player_visual_scale: Vector2 = Vector2(1.95, 1.95)
## Скорость передвижения персонажа в доме
@export var player_move_speed: float = 180.0
## Защита от мгновенного повторного срабатывания выхода на пороге (сек)
@export_range(0.0, 2.0, 0.05) var entry_grace_seconds: float = 0.45
## Отображать ли контуры невидимых стен и зон для отладки
@export var debug_show_invisible_walls: bool = false
## Включать ли случайные битвы прямо в этой локации (в доме отключено по умолчанию)
@export var enable_random_encounters: bool = false

@export_group("Lighting")
## Тёплый уютный полумрак внутри дома героя (CanvasModulate)
@export var ambient_tint: Color = Color(0.62, 0.56, 0.54, 1.0):
	set(value):
		ambient_tint = value
		if _ambient_modulate != null:
			_ambient_modulate.color = ambient_tint

@onready var player: Player = $Player
var _inventory_overlay: InventoryMenuOverlay = null
var _ambient_modulate: CanvasModulate = null
var _contact_shadow_texture: ImageTexture = null

## Прямоугольники коллизий стен и мебели в доме (1280x783)
const WALL_RECTS: Array[Rect2] = [
	# Верхняя стена, камин, полки и окно
	Rect2(0.0, 0.0, 1280.0, 240.0),
	Rect2(440.0, 240.0, 50.0, 32.0),   # Табурет слева от камина
	Rect2(490.0, 240.0, 260.0, 22.0),  # Каменное основание камина
	Rect2(800.0, 200.0, 108.0, 58.0),  # Шкаф с банками справа от камина
	# Кровать и тумбочка в левом верхнем углу
	Rect2(56.0, 180.0, 180.0, 138.0),
	Rect2(240.0, 220.0, 96.0, 45.0),
	# Левая стена и мебель слева
	Rect2(0.0, 0.0, 64.0, 783.0),
	Rect2(64.0, 324.0, 104.0, 84.0),   # Сундук под кроватью
	Rect2(64.0, 510.0, 386.0, 135.0),  # Письменный стол с картой, бочка и ящики
	# Правая стена и мебель справа
	Rect2(1216.0, 0.0, 64.0, 783.0),
	Rect2(920.0, 200.0, 296.0, 80.0),  # Бочка, сундук и стойка с копьями сверху справа
	Rect2(1110.0, 280.0, 106.0, 150.0),# Ящики у правой стены
	Rect2(1152.0, 480.0, 64.0, 165.0), # Растение и мешок справа снизу
	Rect2(885.0, 560.0, 215.0, 85.0),  # Сундук и бочка справа снизу
	# Центральный обеденный стол со скамьей и стулом
	Rect2(532.0, 355.0, 268.0, 155.0),
	# Нижняя стена слева и справа от выхода в деревню (проход x = 580..696 открыт)
	Rect2(0.0, 640.0, 580.0, 143.0),
	Rect2(696.0, 640.0, 584.0, 143.0),
	# Нижний край за ступеньками выхода
	Rect2(580.0, 760.0, 116.0, 23.0),
]

func _ready() -> void:
	GameManager.set_current_location(location_id)
	_clean_legacy_nodes()
	_setup_map_visuals()
	_setup_house_lighting()
	_setup_invisible_walls()
	_setup_player_and_camera()
	_handle_return_from_battle()
	_setup_player_contact_shadow()
	_setup_inventory_overlay()
	_setup_house_interactables()
	_setup_exit_to_village()
	if enable_random_encounters:
		_setup_corridor_battle_zone()
	queue_redraw()

## Удаляет старый зеленый фон и границы арены 1920x1080
func _clean_legacy_nodes() -> void:
	var legacy_bg: Node = get_node_or_null("Background")
	if legacy_bg != null and legacy_bg is ColorRect and (legacy_bg as ColorRect).color.g > 0.3:
		legacy_bg.queue_free()
	
	var legacy_bounds: Node = get_node_or_null("Boundaries")
	if legacy_bounds != null:
		legacy_bounds.queue_free()

## Создает или обновляет спрайт стартовой локации (Дом героя)
func _setup_map_visuals() -> void:
	var bg_void: ColorRect = get_node_or_null("BackgroundVoid") as ColorRect
	if bg_void == null:
		bg_void = ColorRect.new()
		bg_void.name = "BackgroundVoid"
		add_child(bg_void)
		move_child(bg_void, 0)
	
	bg_void.offset_left = 0.0
	bg_void.offset_top = 0.0
	bg_void.offset_right = MAP_WIDTH
	bg_void.offset_bottom = MAP_HEIGHT
	bg_void.color = Color(0.04, 0.03, 0.03, 1.0)
	
	var sprite: Sprite2D = get_node_or_null("LocationSprite") as Sprite2D
	if sprite == null:
		sprite = Sprite2D.new()
		sprite.name = "LocationSprite"
		add_child(sprite)
		move_child(sprite, 1)
	
	sprite.centered = false
	sprite.position = Vector2.ZERO
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(LOCATION_TEXTURE_PATH):
		var tex: Texture2D = load(LOCATION_TEXTURE_PATH) as Texture2D
		if tex != null:
			sprite.texture = tex
			var tex_size: Vector2 = tex.get_size()
			if tex_size.x > 0.0 and tex_size.y > 0.0:
				sprite.scale = Vector2(MAP_WIDTH / tex_size.x, MAP_HEIGHT / tex_size.y)

## Процедурная расстановка невидимых стен по всей карте дома
func _setup_invisible_walls() -> void:
	var walls_node: StaticBody2D = get_node_or_null("InvisibleWalls") as StaticBody2D
	if walls_node != null:
		walls_node.queue_free()
	
	walls_node = StaticBody2D.new()
	walls_node.name = "InvisibleWalls"
	add_child(walls_node)
	
	for i: int in range(WALL_RECTS.size()):
		var rect: Rect2 = WALL_RECTS[i]
		var col_shape: CollisionShape2D = CollisionShape2D.new()
		col_shape.name = "Wall_%d" % i
		
		var rect_shape: RectangleShape2D = RectangleShape2D.new()
		rect_shape.size = rect.size
		col_shape.shape = rect_shape
		col_shape.position = rect.position + (rect.size / 2.0)
		
		walls_node.add_child(col_shape)

## Настройка камеры, масштаба и начальной позиции персонажа у камина
func _setup_player_and_camera() -> void:
	if player == null:
		return
	
	player.scale = player_visual_scale
	player.speed = player_move_speed
	
	var camera: Camera2D = player.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
		camera.limit_left = 0
		camera.limit_top = 0
		camera.limit_right = int(MAP_WIDTH)
		camera.limit_bottom = int(MAP_HEIGHT)
		camera.editor_draw_limits = true
	
	# При входе из деревни ставим героя над нижним ковриком лицом вверх; при первом запуске (F5) — у камина
	if not player.restored_position_on_ready and not GameManager.has_saved_player_position and not GameManager.has_return_position:
		if GameManager.has_village_return_position:
			player.global_position = entry_spawn_position
			player.set_facing_direction("up")
		else:
			player.global_position = default_spawn_position
			player.set_facing_direction("down")
		player.unlock_movement()

## Восстанавливает позицию игрока и разблокирует управление при возврате
func _handle_return_from_battle() -> void:
	if GameManager.has_return_position:
		var return_data: Dictionary = GameManager.consume_return_position()
		if bool(return_data.get("valid", false)) and player != null:
			if return_data.has("position") and return_data["position"] is Vector2:
				player.global_position = return_data["position"] as Vector2
			player.is_locked = false
	elif GameManager.has_saved_player_position:
		if player != null:
			player.global_position = GameManager.saved_player_position
			player.unlock_movement()
		GameManager.clear_saved_player_position()
	elif player != null and player.restored_position_on_ready:
		player.is_locked = false

func _setup_inventory_overlay() -> void:
	_inventory_overlay = get_node_or_null("InventoryMenuOverlay") as InventoryMenuOverlay
	if _inventory_overlay == null:
		_inventory_overlay = InventoryMenuOverlay.new()
		_inventory_overlay.name = "InventoryMenuOverlay"
		add_child(_inventory_overlay)
	_inventory_overlay.bind_player(player)

## Универсальный метод для добавления интерактивного объекта в локацию
func register_interactable(
	p_id: String,
	p_title: String,
	p_pos: Vector2,
	p_size: Vector2,
	p_lines: Array[String],
	p_prompt: String = "[E] Осмотреть"
) -> InteractableObject:
	var obj: InteractableObject = InteractableObject.create_interactable(
		p_id, p_title, p_pos, p_size, p_lines, p_prompt
	)
	obj.debug_show_zone = debug_show_invisible_walls
	obj.interacted.connect(_on_house_object_interacted)
	add_child(obj)
	return obj

## Базовые интерактивные объекты в доме (готовый шаблон для расширения)
func _setup_house_interactables() -> void:
	register_interactable(
		"fireplace",
		"Камин",
		Vector2(640.0, 285.0),
		Vector2(140.0, 50.0),
		["В очаге потрескивают сосновые поленья. Тепло огня придает сил перед дорогой."],
		"[E] Согреться"
	)
	register_interactable(
		"map_desk",
		"Письменный стол",
		Vector2(210.0, 495.0),
		Vector2(180.0, 50.0),
		["На столе развернута старая карта северных земель и записи о древних Заветах."],
		"[E] Изучить карту"
	)

func _on_house_object_interacted(_p: Player, _object_id: String) -> void:
	# Сюда в будущем можно добавлять квестовые триггеры по _object_id
	pass

## Зона выхода из дома снизу -> переносит игрока в Деревню
func _setup_exit_to_village() -> void:
	var existing_trigger: SceneDoorTrigger = get_node_or_null("Triggers/ExitDoorTrigger") as SceneDoorTrigger
	if existing_trigger != null:
		existing_trigger.target_scene_path = GameManager.village_scene_path
		existing_trigger.is_exit_to_village = true
		existing_trigger.custom_return_village_pos = Vector2(340.0, 356.0)
		existing_trigger.grace_seconds = maxf(existing_trigger.grace_seconds, entry_grace_seconds)
		existing_trigger.debug_show_zone = debug_show_invisible_walls
		return

	var triggers_root: Node = get_node_or_null("Triggers")
	var parent_node: Node = triggers_root if triggers_root != null else self
	var exit_trigger: SceneDoorTrigger = SceneDoorTrigger.new()
	exit_trigger.name = "ExitDoorTrigger"
	exit_trigger.position = Vector2(638.0, 712.0)
	exit_trigger.trigger_size = Vector2(112.0, 64.0)
	exit_trigger.target_scene_path = GameManager.village_scene_path
	exit_trigger.is_exit_to_village = true
	exit_trigger.custom_return_village_pos = Vector2(340.0, 356.0)
	exit_trigger.grace_seconds = entry_grace_seconds
	exit_trigger.debug_show_zone = debug_show_invisible_walls
	parent_node.add_child(exit_trigger)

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

## Боевая зона со случайными битвами (используется только если enable_random_encounters = true)
func _setup_corridor_battle_zone() -> void:
	var existing_zones: Array[Node] = get_tree().get_nodes_in_group("battle_zones")
	for zone: Node in existing_zones:
		if zone != null and zone.is_inside_tree():
			zone.queue_free()
	
	var world_battle_zone: BattleZone = BattleZone.new()
	world_battle_zone.name = "CorridorBattleZone"
	world_battle_zone.zone_name = "Святилище Семи Миров"
	world_battle_zone.position = Vector2(MAP_WIDTH / 2.0, MAP_HEIGHT / 2.0)
	world_battle_zone.zone_size = Vector2(MAP_WIDTH, MAP_HEIGHT)
	world_battle_zone.use_time_based_encounters = true
	world_battle_zone.min_encounter_seconds = 30.0
	world_battle_zone.max_encounter_seconds = 45.0
	world_battle_zone.show_visual_marker = false
	world_battle_zone.possible_enemies = _create_location_enemies()
	add_child(world_battle_zone)

## Создает противников с учетом механики Завета (Dual Victory Condition)
func _create_location_enemies() -> Array[EnemyData]:
	var list: Array[EnemyData] = []
	
	var guardian: EnemyData = EnemyData.new()
	guardian.enemy_name = "Хранитель Святилища"
	guardian.max_hp = 65
	guardian.current_hp = 65
	guardian.attack_power = 12
	guardian.max_resolve = 100
	guardian.current_resolve = 0
	guardian.resolve_per_vow = 35
	guardian.sprite_color = Color(0.9, 0.75, 0.2, 1.0)
	guardian.dialogue_intro = "Древний бронзовый Хранитель оживает от стука шагов! Его клинок пылает золотым светом."
	guardian.dialogue_on_attack = "Хранитель парирует удар и готовит сокрушительный ответ!"
	guardian.dialogue_on_vow = "Слова древнего Завета отзываются в механизме Хранителя. Он замедляет движения."
	guardian.dialogue_pacified = "Хранитель опускает клинок и склоняется перед истинным наследником."
	guardian.dialogue_defeat = "Бронзовый доспех с грохотом рассыпается на плитах храма."
	list.append(guardian)
	
	var frost: EnemyData = EnemyData.new()
	frost.enemy_name = "Морозный Фантом"
	frost.max_hp = 50
	frost.current_hp = 50
	frost.attack_power = 14
	frost.max_resolve = 90
	frost.current_resolve = 0
	frost.resolve_per_vow = 30
	frost.sprite_color = Color(0.3, 0.65, 0.95, 1.0)
	frost.dialogue_intro = "Ледяной вихрь с северных пиков материализуется в Морозного Фантома!"
	frost.dialogue_on_attack = "Фантом шипит от ярости, воздух вокруг замерзает!"
	frost.dialogue_on_vow = "Тепло искренних слов согревает замерзшую душу призрака."
	frost.dialogue_pacified = "Фантом улыбается и растворяется в морозном воздухе, оставив кристалл мира."
	frost.dialogue_defeat = "Ледяной призрак раскалывается на осколки и тает."
	list.append(frost)
	
	var ashen: EnemyData = EnemyData.new()
	ashen.enemy_name = "Пепельный Скиталец"
	ashen.max_hp = 55
	ashen.current_hp = 55
	ashen.attack_power = 11
	ashen.max_resolve = 100
	ashen.current_resolve = 0
	ashen.resolve_per_vow = 40
	ashen.sprite_color = Color(0.85, 0.3, 0.15, 1.0)
	ashen.dialogue_intro = "Из трещин магматических пещер поднимается клубящийся Пепельный Скиталец!"
	ashen.dialogue_on_attack = "Скиталец взрывается искрами и бросается в атаку!"
	ashen.dialogue_on_vow = "Завет гасит пламя гнева, оставляя лишь тихое мерцание углей."
	ashen.dialogue_pacified = "Скиталец опускается на колени и затихает, обретя долгожданный покой."
	ashen.dialogue_defeat = "Пепел оседает на камнях."
	list.append(ashen)
	
	return list

func _draw() -> void:
	if not debug_show_invisible_walls:
		return
	
	var debug_color: Color = Color(1.0, 0.1, 0.1, 0.35)
	var border_color: Color = Color(1.0, 0.3, 0.3, 0.8)
	for rect: Rect2 in WALL_RECTS:
		draw_rect(rect, debug_color)
		draw_rect(rect, border_color, false, 1.0)

func _get_room_background_rect() -> Rect2:
	var sprite: Sprite2D = get_node_or_null("LocationSprite") as Sprite2D
	if sprite != null:
		var tex_size: Vector2 = Vector2(MAP_WIDTH, MAP_HEIGHT)
		if sprite.region_enabled:
			tex_size = sprite.region_rect.size
		elif sprite.texture != null:
			tex_size = sprite.texture.get_size()
		var local_origin: Vector2 = (-tex_size * 0.5 if sprite.centered else Vector2.ZERO) + sprite.offset
		var p0: Vector2 = sprite.get_transform() * local_origin
		var p1: Vector2 = sprite.get_transform() * (local_origin + tex_size)
		return Rect2(p0.min(p1), (p1 - p0).abs())
	return Rect2(0.0, 0.0, MAP_WIDTH, MAP_HEIGHT)

func _setup_house_lighting() -> void:
	_ambient_modulate = get_node_or_null("HouseAmbientModulate") as CanvasModulate
	if _ambient_modulate == null:
		_ambient_modulate = CanvasModulate.new()
		_ambient_modulate.name = "HouseAmbientModulate"
		add_child(_ambient_modulate)
	_ambient_modulate.color = ambient_tint
	
	var lights_layer: Node2D = get_node_or_null("HouseLights") as Node2D
	if lights_layer == null:
		lights_layer = Node2D.new()
		lights_layer.name = "HouseLights"
		add_child(lights_layer)
	
	var room_rect: Rect2 = _get_room_background_rect()
	
	# Камин (сверху по центру) — главный яркий оранжевый свет с живым мерцанием и искрами
	_add_room_light(
		lights_layer, room_rect, "FireplaceLight",
		Vector2(0.5008, 0.2567), Color.html("#ff9330"),
		1.65, 3.8, 0.24, 0.16, 5.6, 0.3,
		0.24, true, 10, 16.0
	)
	
	# 2 факела у входа (снизу по бокам от двери)
	_add_room_light(
		lights_layer, room_rect, "EntranceTorchLeftLight",
		Vector2(0.4367, 0.8544), Color.html("#ff8c30"),
		1.15, 2.0, 0.15, 0.08, 5.0, 1.4,
		0.21, false, 0, 6.0
	)
	_add_room_light(
		lights_layer, room_rect, "EntranceTorchRightLight",
		Vector2(0.5602, 0.8531), Color.html("#ff8c30"),
		1.15, 2.0, 0.15, 0.08, 5.2, 3.1,
		0.21, false, 0, 6.0
	)
	
	# 4 фонаря — спокойный тёплый свет с минимальным мерцанием
	_add_room_light(
		lights_layer, room_rect, "BedsideLanternLight",
		Vector2(0.2078, 0.2414), Color.html("#ffb448"),
		1.0, 2.15, 0.05, 0.02, 2.7, 0.9,
		0.19, false, 0, 6.0
	)
	_add_room_light(
		lights_layer, room_rect, "CenterTableLanternLight",
		Vector2(0.4711, 0.5019), Color.html("#ffb448"),
		1.05, 2.35, 0.05, 0.02, 2.9, 2.3,
		0.19, false, 0, 6.0
	)
	_add_room_light(
		lights_layer, room_rect, "DeskLanternLight",
		Vector2(0.2477, 0.6935), Color.html("#ffb448"),
		1.0, 2.15, 0.05, 0.02, 2.6, 4.0,
		0.19, false, 0, 6.0
	)
	_add_room_light(
		lights_layer, room_rect, "RightWallLanternLight",
		Vector2(0.9281, 0.5121), Color.html("#ffb448"),
		1.0, 2.15, 0.05, 0.02, 2.8, 5.5,
		0.19, false, 0, 6.0
	)
	
	# Свеча на подоконнике (слева от камина) — маленький мягкий огонёк
	_add_room_light(
		lights_layer, room_rect, "WindowCandleLight",
		Vector2(0.3750, 0.1724), Color.html("#ffc45c"),
		0.68, 1.15, 0.06, 0.03, 4.2, 4.7,
		0.18, false, 0, 6.0
	)

func _add_room_light(
	lights_layer: Node2D,
	room_rect: Rect2,
	light_name: String,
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
	var light: FlickeringLight2D = FlickeringLight2D.new()
	light.name = light_name
	light.position = room_rect.position + Vector2(room_rect.size.x * uv.x, room_rect.size.y * uv.y)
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
