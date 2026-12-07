# res://scripts/scene_door_trigger.gd
class_name SceneDoorTrigger
extends Area2D

## Сигнал вызывается непосредственно перед переключением сцены
signal door_triggered(player: Player, target_scene: String)

## Путь к целевой сцене (.tscn) для перехода
@export_file("*.tscn") var target_scene_path: String = ""
## Если true, триггер возвращает игрока обратно в деревню (GameManager.exit_building)
@export var is_exit_to_village: bool = false
## Точка возврата в деревню перед дверью (для входа в здание — сохраняется в GameManager;
## для выхода — используется как фолбэк при автономном запуске интерьера по F6)
@export var custom_return_village_pos: Vector2 = Vector2.ZERO
## Защита от мгновенного повторного срабатывания при спавне рядом с порогом (сек)
@export_range(0.0, 2.0, 0.05) var grace_seconds: float = 0.45
## Размер зоны срабатывания, если CollisionShape2D не добавлен вручную в сцене
@export var trigger_size: Vector2 = Vector2(44.0, 16.0)
## Отладочная отрисовка контура триггера двери
@export var debug_show_zone: bool = false

var _grace_until_msec: int = 0
var _is_transitioning: bool = false
var _pending_player: Player = null
var _blocked_spawn_player: Player = null

func _ready() -> void:
	add_to_group("scene_door_triggers")
	_ensure_collision_shape()
	_grace_until_msec = Time.get_ticks_msec() + roundi(grace_seconds * 1000.0)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	call_deferred("_record_initial_overlaps")
	queue_redraw()

func _physics_process(_delta: float) -> void:
	if _is_transitioning or _pending_player == null:
		return
	if Time.get_ticks_msec() < _grace_until_msec:
		return
	if _pending_player == _blocked_spawn_player:
		return
	if not is_instance_valid(_pending_player) or _pending_player.is_locked:
		return
	_execute_transition(_pending_player)

func _record_initial_overlaps() -> void:
	for body: Node2D in get_overlapping_bodies():
		if body is Player:
			_blocked_spawn_player = body as Player
			break

func _ensure_collision_shape() -> void:
	for child: Node in get_children():
		if child is CollisionShape2D:
			return
	var col_shape: CollisionShape2D = CollisionShape2D.new()
	col_shape.name = "CollisionShape2D"
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = trigger_size
	col_shape.shape = rect
	add_child(col_shape)

func _on_body_entered(body: Node2D) -> void:
	if _is_transitioning or not (body is Player):
		return
	var player: Player = body as Player
	if player.is_locked:
		return
	if Time.get_ticks_msec() < _grace_until_msec:
		_pending_player = player
		return
	if player == _blocked_spawn_player:
		return
	_execute_transition(player)

func _on_body_exited(body: Node2D) -> void:
	if body == _pending_player:
		_pending_player = null
	if body == _blocked_spawn_player:
		_blocked_spawn_player = null

func _execute_transition(player: Player) -> void:
	_is_transitioning = true
	_pending_player = null
	player.lock_movement()

	if is_exit_to_village:
		var exit_scene: String = target_scene_path.strip_edges()
		if exit_scene.is_empty():
			exit_scene = GameManager.village_scene_path
		if not GameManager.has_village_return_position and custom_return_village_pos != Vector2.ZERO:
			GameManager.village_return_position = custom_return_village_pos
			GameManager.has_village_return_position = true
		door_triggered.emit(player, exit_scene)
		GameManager.exit_building(exit_scene)
		return

	var dest_scene: String = target_scene_path.strip_edges()
	if dest_scene.is_empty():
		push_warning("SceneDoorTrigger (%s): target_scene_path не задан." % name)
		_is_transitioning = false
		player.unlock_movement()
		return

	var return_pos: Vector2 = custom_return_village_pos
	if return_pos == Vector2.ZERO:
		return_pos = player.global_position
	door_triggered.emit(player, dest_scene)
	GameManager.enter_building(dest_scene, return_pos)

func _draw() -> void:
	if not debug_show_zone:
		return
	var draw_size: Vector2 = trigger_size
	var col: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col != null and col.shape is RectangleShape2D:
		draw_size = (col.shape as RectangleShape2D).size
	var rect: Rect2 = Rect2(-draw_size * 0.5, draw_size)
	draw_rect(rect, Color(0.25, 0.9, 0.45, 0.28))
	draw_rect(rect, Color(0.35, 1.0, 0.55, 0.9), false, 1.5)
