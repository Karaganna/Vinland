# res://scripts/npc.gd
class_name NPC
extends InteractableObject

const PLACEHOLDER_COMPANION_DIR: String = "res://assets/ui/inventory/fullbody"
const SUPPORTED_PLACEHOLDER_IDS: Array[String] = ["einar", "ingrid", "sigrun", "bjorn", "halfdan"]
const SHADOW_TEX_WIDTH: int = 64
const SHADOW_TEX_HEIGHT: int = 32
const SHADOW_BASE_COLOR: Color = Color(0.047058824, 0.0627451, 0.14117648, 1.0)
const SHADOW_MAX_ALPHA: float = 0.42
const DEFAULT_INTERACTION_SIZE: Vector2 = Vector2(56.0, 44.0)
const DEFAULT_INTERACTION_OFFSET: Vector2 = Vector2(0.0, -8.0)
const DEFAULT_BODY_COLLISION_SIZE: Vector2 = Vector2(20.0, 10.0)
const DEFAULT_BODY_COLLISION_OFFSET: Vector2 = Vector2(0.0, -4.0)
const DEFAULT_PROMPT_OFFSET: Vector2 = Vector2(0.0, -68.0)

static var _shared_shadow_texture: ImageTexture = null

@export_group("Параметры NPC")
## Уникальный идентификатор NPC (используется также для object_id и encounter_id)
@export var npc_id: String = ""
## Имя NPC (отображается в заголовке диалогового окна)
@export var npc_name: String = "Житель"
## Прямая текстура спрайта; если не задана, подгружается заглушка по placeholder_companion_id
@export var sprite_texture: Texture2D = null
## Идентификатор спрайта-заглушки напарника (einar, ingrid, sigrun, bjorn, halfdan)
@export var placeholder_companion_id: String = "einar"
## Целевая визуальная высота спрайта в пикселях для гармонии с Player в деревне
@export_range(16.0, 128.0, 1.0) var target_visual_height: float = 54.0
## Горизонтальный разворот спрайта
@export var flip_h: bool = false:
	set(value):
		flip_h = value
		if _sprite != null:
			_sprite.flip_h = flip_h
## Поворачиваться ли лицом к игроку при начале разговора
@export var face_player_on_interact: bool = true

@export_group("Диалоги и бой")
## Основные реплики при первом разговоре
@export_multiline var dialogue_lines: Array[String] = []
## Реплики при повторных разговорах (если пусто — повторяются dialogue_lines)
@export_multiline var repeat_dialogue_lines: Array[String] = []
## Задел: если задан противник, после диалога запускается бой через GameManager.start_battle(...)
@export var optional_encounter_enemy: EnemyData = null

var _sprite: Sprite2D = null
var _contact_shadow: Sprite2D = null
var _body_collision: StaticBody2D = null
var _has_completed_initial_dialogue: bool = false
var _active_interacting_player: Player = null

func _init() -> void:
	prompt_text = "[E] Поговорить"
	interaction_size = DEFAULT_INTERACTION_SIZE
	prompt_offset = DEFAULT_PROMPT_OFFSET

func _ready() -> void:
	add_to_group("npcs")
	_sync_identity_fields()
	_configure_area_layers()
	if prompt_offset == DEFAULT_PROMPT_OFFSET:
		prompt_offset = Vector2(0.0, -float(roundi(target_visual_height + 14.0)))
	
	var had_editor_collision_shape: bool = _has_direct_collision_shape()
	super._ready()
	if not had_editor_collision_shape and _collision_shape != null:
		_collision_shape.position = DEFAULT_INTERACTION_OFFSET
	
	_setup_visuals()
	_setup_contact_shadow()
	_setup_solid_body_collision()
	
	if not interaction_finished.is_connected(_on_npc_interaction_finished):
		interaction_finished.connect(_on_npc_interaction_finished)

## Совместимая точка входа для взаимодействия (например, при вызове от RayCast2D)
func interact(player: Player) -> void:
	trigger_interaction(player)

## Переопределение взаимодействия: разворот к игроку, выбор реплик и запуск диалога
func trigger_interaction(player: Player) -> void:
	if one_shot and _has_been_used:
		return
	_on_interact(player)

func _on_interact(player: Player) -> void:
	_sync_identity_fields()
	_active_interacting_player = player
	if player != null and _player_in_range == null:
		_player_in_range = player
	
	if face_player_on_interact and player != null:
		var delta_x: float = player.global_position.x - global_position.x
		if absf(delta_x) > 2.0:
			flip_h = delta_x < 0.0
	
	interaction_lines = _resolve_active_dialogue_lines()
	super.trigger_interaction(player)

func _sync_identity_fields() -> void:
	var clean_id: String = npc_id.strip_edges()
	if clean_id.is_empty():
		clean_id = String(name).to_snake_case()
		npc_id = clean_id
	object_id = clean_id
	
	var clean_name: String = npc_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "Житель"
		npc_name = clean_name
	display_name = clean_name

func _configure_area_layers() -> void:
	# Совместимо со слоем Player (Layer 1) и базовым InteractableObject
	collision_layer = 1
	collision_mask = 1
	monitoring = true
	monitorable = true

func _has_direct_collision_shape() -> bool:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return true
	return false

func _resolve_active_dialogue_lines() -> Array[String]:
	var source: Array[String] = dialogue_lines
	if _has_completed_initial_dialogue and not repeat_dialogue_lines.is_empty():
		source = repeat_dialogue_lines
	elif source.is_empty() and not interaction_lines.is_empty():
		source = interaction_lines
	
	var formatted: Array[String] = []
	for line: String in source:
		var clean_line: String = line.strip_edges()
		if not clean_line.is_empty():
			formatted.append(clean_line)
	return formatted

func _resolve_sprite_texture() -> Texture2D:
	if sprite_texture != null:
		return sprite_texture
	
	var comp_id: String = placeholder_companion_id.strip_edges().to_lower()
	if not SUPPORTED_PLACEHOLDER_IDS.has(comp_id):
		comp_id = "einar"
	
	var path: String = "%s/%s.png" % [PLACEHOLDER_COMPANION_DIR, comp_id]
	if ResourceLoader.exists(path):
		var loaded: Texture2D = load(path) as Texture2D
		if loaded != null:
			return loaded
	return null

func _setup_visuals() -> void:
	_sprite = get_node_or_null("Sprite2D") as Sprite2D
	if _sprite == null:
		_sprite = Sprite2D.new()
		_sprite.name = "Sprite2D"
		add_child(_sprite)
	
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.centered = true
	_sprite.flip_h = flip_h
	
	var resolved_tex: Texture2D = _resolve_sprite_texture()
	if resolved_tex != null:
		_sprite.texture = resolved_tex
		var tex_size: Vector2 = resolved_tex.get_size()
		if tex_size.y > 0.0:
			var clamped_height: float = clampf(target_visual_height, 16.0, 128.0)
			var uniform_scale: float = clamped_height / tex_size.y
			_sprite.scale = Vector2(uniform_scale, uniform_scale)
			# Смещаем вверх на половину высоты текстуры, чтобы position NPC был ровно в точке ног
			_sprite.offset = Vector2(0.0, -tex_size.y * 0.5)
	else:
		push_warning("NPC '%s': не удалось загрузить текстуру спрайта (placeholder_companion_id='%s')." % [npc_name, placeholder_companion_id])

func _setup_contact_shadow() -> void:
	_contact_shadow = get_node_or_null("ContactShadow") as Sprite2D
	if _contact_shadow == null:
		_contact_shadow = Sprite2D.new()
		_contact_shadow.name = "ContactShadow"
		add_child(_contact_shadow)
	
	_contact_shadow.texture = _get_or_create_shadow_texture()
	_contact_shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_contact_shadow.centered = true
	_contact_shadow.position = Vector2.ZERO
	_contact_shadow.scale = Vector2(28.0 / float(SHADOW_TEX_WIDTH), 12.0 / float(SHADOW_TEX_HEIGHT))
	_contact_shadow.show_behind_parent = true
	move_child(_contact_shadow, 0)

func _setup_solid_body_collision() -> void:
	_body_collision = get_node_or_null("BodyCollision") as StaticBody2D
	if _body_collision == null:
		_body_collision = StaticBody2D.new()
		_body_collision.name = "BodyCollision"
		add_child(_body_collision)
	
	_body_collision.collision_layer = 1
	_body_collision.collision_mask = 0
	
	var existing_shape: CollisionShape2D = _body_collision.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if existing_shape == null:
		var shape_node: CollisionShape2D = CollisionShape2D.new()
		shape_node.name = "CollisionShape2D"
		var rect_shape: RectangleShape2D = RectangleShape2D.new()
		rect_shape.size = DEFAULT_BODY_COLLISION_SIZE
		shape_node.shape = rect_shape
		shape_node.position = DEFAULT_BODY_COLLISION_OFFSET
		_body_collision.add_child(shape_node)

func _on_npc_interaction_finished(p: Player, _obj_id: String) -> void:
	_has_completed_initial_dialogue = true
	var interacting_player: Player = p if p != null else _active_interacting_player
	_active_interacting_player = null
	
	if interacting_player != null and interacting_player.is_locked:
		interacting_player.unlock_movement()
	
	if optional_encounter_enemy == null or GameManager == null:
		return
	if GameManager.is_in_battle:
		return
	
	var encounter_key: String = npc_id if not npc_id.is_empty() else String(name)
	if GameManager.is_encounter_defeated(encounter_key):
		return
	
	var return_pos: Vector2 = interacting_player.global_position if interacting_player != null else global_position
	GameManager.start_battle(optional_encounter_enemy, "", return_pos, encounter_key)

static func _get_or_create_shadow_texture() -> ImageTexture:
	if _shared_shadow_texture != null:
		return _shared_shadow_texture
	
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
	
	_shared_shadow_texture = ImageTexture.create_from_image(img)
	return _shared_shadow_texture
