# res://scripts/interior_location.gd
class_name InteriorLocation
extends Node2D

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

func _ready() -> void:
	GameManager.set_current_location(location_id)
	_setup_room_visuals()
	_setup_lighting()
	_setup_player_and_camera()
	_handle_return_from_battle()
	_setup_player_contact_shadow()
	_configure_door_triggers()
	_setup_inventory_overlay()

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
