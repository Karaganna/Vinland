# res://scripts/cutscenes/drakkar_voyage_cutscene.gd
class_name DrakkarVoyageCutscene
extends Node

## Сигнал завершения катсцены отплытия (departed = true, если драккар успешно отплыл)
signal cutscene_finished(departed: bool)
signal _dialogue_sequence_done()

enum VoyageMode {
	DEPART_ONLY,
	VOYAGE_AND_SHIPWRECK
}

const MAP_WIDTH: float = 1672.0
const MAP_HEIGHT: float = 941.0
const VIEWPORT_W: float = 640.0
const VIEWPORT_H: float = 360.0
const DEPARTURE_TARGET_X: float = 1920.0

var _is_playing: bool = false
var _active_tweens: Array[Tween] = []
var _cutscene_camera: Camera2D = null
var _prev_camera: Camera2D = null
var _overlay_layer: CanvasLayer = null
var _storm_tint_rect: ColorRect = null
var _fog_band_a: ColorRect = null
var _fog_band_b: ColorRect = null
var _rain_particles: CPUParticles2D = null
var _lightning_rect: ColorRect = null
var _fade_rect: ColorRect = null

var _dialogue_layer: CanvasLayer = null
var _dialogue_title_lbl: Label = null
var _dialogue_body_lbl: RichTextLabel = null
var _dialogue_hint_lbl: Label = null
var _dialogue_lines: Array[String] = []
var _dialogue_index: int = 0
var _is_dialogue_open: bool = false
var _typewriter_tween: Tween = null

var _foam_emitters: Array[CPUParticles2D] = []
var _sfx_player: AudioStreamPlayer = null
var _thunder_wav_cache: Dictionary = {}
var _pixel_tex_cache: Dictionary = {}

var _cam_base_pos: Vector2 = Vector2.ZERO
var _is_shaking_camera: bool = false
var _shake_amplitude: float = 0.0
var _shake_time: float = 0.0
var _fog_drift_time: float = 0.0

func _exit_tree() -> void:
	_kill_all_tweens()
	_cleanup_foam_emitters()

func _process(delta: float) -> void:
	if not _is_playing:
		return
	
	_fog_drift_time += delta
	if is_instance_valid(_fog_band_a) and _fog_band_a.color.a > 0.005:
		var drift_a: float = fmod(_fog_drift_time * 38.0, 240.0)
		_fog_band_a.position.x = roundf(-drift_a)
	if is_instance_valid(_fog_band_b) and _fog_band_b.color.a > 0.005:
		var drift_b: float = fmod(_fog_drift_time * 54.0, 240.0)
		_fog_band_b.position.x = roundf(-240.0 + drift_b)
	
	if is_instance_valid(_cutscene_camera):
		if _is_shaking_camera and _shake_amplitude > 0.05:
			_shake_time += delta * 28.0
			var ox: float = roundf(sin(_shake_time * 1.37) * _shake_amplitude)
			var oy: float = roundf(cos(_shake_time * 1.91) * _shake_amplitude * 0.75)
			_cutscene_camera.global_position = Vector2(
				roundf(_cam_base_pos.x + ox),
				roundf(_cam_base_pos.y + oy)
			)
		else:
			_cutscene_camera.global_position = Vector2(
				roundf(_cam_base_pos.x),
				roundf(_cam_base_pos.y)
			)

func _unhandled_input(event: InputEvent) -> void:
	if not _is_dialogue_open:
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_advance_procedural_dialogue()

## Единый статический помощник для скрытия/возврата сопровождающего NPC на пирсе
static func set_companion_npc_present(npc_node: Node2D, present: bool) -> void:
	if not is_instance_valid(npc_node):
		return
	npc_node.visible = present
	npc_node.modulate.a = 1.0
	if npc_node is Area2D:
		var area: Area2D = npc_node as Area2D
		area.set_deferred("monitoring", present)
		area.set_deferred("monitorable", present)
	var prompt: Node2D = npc_node.get_node_or_null("PromptContainer") as Node2D
	if prompt != null and not present:
		prompt.visible = false
	var body_shape: CollisionShape2D = npc_node.get_node_or_null("BodyCollision/CollisionShape2D") as CollisionShape2D
	if body_shape != null:
		body_shape.set_deferred("disabled", not present)

## Запускает модульную катсцену отплытия драккара (и опционального шторма/кораблекрушения)
func play(
	village_root: Node2D,
	player: Player,
	drakkar: Node2D,
	mode: VoyageMode = VoyageMode.VOYAGE_AND_SHIPWRECK,
	intro_lines: Array[String] = [],
	storm_lines: Array[String] = [],
	next_scene_path: String = "",
	pier_companion_npc: Node2D = null
) -> void:
	if _is_playing or village_root == null or drakkar == null:
		return
	if not is_inside_tree():
		return
	
	_is_playing = true
	_is_shaking_camera = false
	_shake_amplitude = 0.0
	_shake_time = 0.0
	_fog_drift_time = 0.0
	
	# 1. Подготовка: блокируем игрока и создаём временную камеру катсцены
	if is_instance_valid(player):
		player.is_locked = true
	
	_prev_camera = get_viewport().get_camera_2d()
	if _prev_camera == null and is_instance_valid(player):
		_prev_camera = player.get_node_or_null("Camera2D") as Camera2D
	
	var start_cam_pos: Vector2 = drakkar.global_position
	if is_instance_valid(_prev_camera):
		start_cam_pos = _prev_camera.get_screen_center_position()
	elif is_instance_valid(player):
		start_cam_pos = player.global_position
	start_cam_pos = _clamp_camera_center(start_cam_pos)
	_cam_base_pos = start_cam_pos
	
	_cutscene_camera = Camera2D.new()
	_cutscene_camera.name = "DrakkarCutsceneCamera"
	_cutscene_camera.limit_left = 0
	_cutscene_camera.limit_top = 0
	_cutscene_camera.limit_right = int(MAP_WIDTH)
	_cutscene_camera.limit_bottom = int(MAP_HEIGHT)
	_cutscene_camera.position_smoothing_enabled = false
	_cutscene_camera.global_position = start_cam_pos
	village_root.add_child(_cutscene_camera)
	_cutscene_camera.make_current()
	
	_build_overlay_layer()
	
	var pier_focus_pos: Vector2 = _clamp_camera_center(
		Vector2(drakkar.global_position.x - 150.0, drakkar.global_position.y - 36.0)
	)
	await _tween_camera_base_to(pier_focus_pos, 1.05, Tween.TRANS_SINE, Tween.EASE_IN_OUT)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	# 2. Опциональный диалог перед отплытием
	if not intro_lines.is_empty():
		await _play_dialogue_sequence(intro_lines, player, "Отплытие")
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if is_instance_valid(player):
			player.is_locked = true
	
	# 3. Отплытие драккара (погрузка сопровождающего NPC, пена и разгон на восток)
	if is_instance_valid(pier_companion_npc) and pier_companion_npc.visible:
		var npc_fade: Tween = _create_tracked_tween()
		npc_fade.tween_property(pier_companion_npc, "modulate:a", 0.0, 0.35)
		await npc_fade.finished
		if not is_instance_valid(self) or not is_inside_tree():
			return
		set_companion_npc_present(pier_companion_npc, false)
	
	drakkar.visible = true
	_spawn_drakkar_foam_particles(drakkar)
	
	var ship_start_pos: Vector2 = Vector2(roundf(drakkar.global_position.x), roundf(drakkar.global_position.y))
	var target_ship_x: float = maxf(DEPARTURE_TARGET_X, ship_start_pos.x + 560.0)
	var sail_duration: float = 4.4
	var sail_state: Dictionary = {"elapsed": 0.0, "storm_started": false}
	
	var sail_tw: Tween = _create_tracked_tween()
	sail_tw.tween_method(func(progress: float) -> void:
		if not is_instance_valid(drakkar):
			return
		sail_state["elapsed"] = progress * sail_duration
		var cur_x: float = roundf(lerpf(ship_start_pos.x, target_ship_x, progress))
		var bob_y: float = roundf(sin(float(sail_state["elapsed"]) * 4.2) * 2.0)
		drakkar.global_position = Vector2(cur_x, roundf(ship_start_pos.y + bob_y))
		_cam_base_pos = _clamp_camera_center(Vector2(cur_x - 40.0, ship_start_pos.y - 36.0))
		if mode == VoyageMode.VOYAGE_AND_SHIPWRECK and not bool(sail_state["storm_started"]) and cur_x > 1490.0:
			sail_state["storm_started"] = true
			_begin_storm_buildup()
	, 0.0, 1.0, sail_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await sail_tw.finished
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	# 4. Фаза шторма/кораблекрушения или спокойный уход
	if mode == VoyageMode.VOYAGE_AND_SHIPWRECK:
		await _run_shipwreck_storm_phase(player, storm_lines)
		if not is_instance_valid(self) or not is_inside_tree():
			return
	else:
		await get_tree().create_timer(0.55).timeout
		if not is_instance_valid(self) or not is_inside_tree():
			return
		await _fade_screen_to(1.0, 0.55)
		if not is_instance_valid(self) or not is_inside_tree():
			return
	
	# 5. Завершение: фиксируем отплытие, скрываем драккар и переходим дальше / возвращаем управление
	if GameManager != null:
		GameManager.is_drakkar_departed = true
	_cleanup_foam_emitters()
	if is_instance_valid(drakkar):
		drakkar.visible = false
	if is_instance_valid(pier_companion_npc):
		set_companion_npc_present(pier_companion_npc, false)
	
	_is_shaking_camera = false
	_shake_amplitude = 0.0
	if is_instance_valid(_rain_particles):
		_rain_particles.emitting = false
	if is_instance_valid(_storm_tint_rect):
		_storm_tint_rect.color.a = 0.0
	if is_instance_valid(_fog_band_a):
		_fog_band_a.color.a = 0.0
	if is_instance_valid(_fog_band_b):
		_fog_band_b.color.a = 0.0
	
	var clean_next_path: String = next_scene_path.strip_edges()
	if not clean_next_path.is_empty() and ResourceLoader.exists(clean_next_path):
		_is_playing = false
		cutscene_finished.emit(true)
		get_tree().change_scene_to_file(clean_next_path)
		return
	
	# Режим теста в деревне (next_scene_path пуст): возвращаем камеру игроку и снимаем затемнение
	if is_instance_valid(_prev_camera):
		_prev_camera.make_current()
	if is_instance_valid(_cutscene_camera):
		_cutscene_camera.queue_free()
		_cutscene_camera = null
	
	await _fade_screen_to(0.0, 0.65)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	_cleanup_ui_layers()
	if is_instance_valid(player):
		player.is_locked = false
	
	_is_playing = false
	cutscene_finished.emit(true)
	queue_free()

func _begin_storm_buildup() -> void:
	if is_instance_valid(_rain_particles):
		_rain_particles.emitting = true
	_is_shaking_camera = true
	_shake_amplitude = 2.0
	if is_instance_valid(_storm_tint_rect):
		var tint_tw: Tween = _create_tracked_tween()
		tint_tw.tween_property(_storm_tint_rect, "color:a", 0.34, 1.35)
	if is_instance_valid(_fog_band_a):
		var fog_a_tw: Tween = _create_tracked_tween()
		fog_a_tw.tween_property(_fog_band_a, "color:a", 0.24, 1.35)
	if is_instance_valid(_fog_band_b):
		var fog_b_tw: Tween = _create_tracked_tween()
		fog_b_tw.tween_property(_fog_band_b, "color:a", 0.18, 1.35)

func _run_shipwreck_storm_phase(player: Player, storm_lines: Array[String]) -> void:
	if is_instance_valid(_rain_particles):
		_rain_particles.emitting = true
	_is_shaking_camera = true
	
	var amp_tw: Tween = _create_tracked_tween()
	amp_tw.tween_property(self, "_shake_amplitude", 4.5, 0.9)
	if is_instance_valid(_storm_tint_rect):
		var tint_tw: Tween = _create_tracked_tween()
		tint_tw.tween_property(_storm_tint_rect, "color:a", 0.58, 0.9)
	if is_instance_valid(_fog_band_a):
		var fog_a_tw: Tween = _create_tracked_tween()
		fog_a_tw.tween_property(_fog_band_a, "color:a", 0.42, 0.9)
	if is_instance_valid(_fog_band_b):
		var fog_b_tw: Tween = _create_tracked_tween()
		fog_b_tw.tween_property(_fog_band_b, "color:a", 0.34, 0.9)
	
	# Первая вспышка молнии и раскат грома
	_play_thunder_sfx("rumble")
	await _flash_lightning(0.84, 0.28)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	await get_tree().create_timer(0.42).timeout
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	# Короткая реплика в разгар шторма
	if not storm_lines.is_empty():
		await _play_dialogue_sequence(storm_lines, player, "Шторм")
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if is_instance_valid(player):
			player.is_locked = true
	
	# Усиление шторма и финальная двойная молния
	_shake_amplitude = 7.0
	_play_thunder_sfx("crack")
	await _flash_lightning(0.95, 0.14)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	await _flash_lightning(0.88, 0.32)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	await _fade_screen_to(1.0, 0.90)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	await get_tree().create_timer(0.45).timeout

func _build_overlay_layer() -> void:
	if is_instance_valid(_overlay_layer):
		return
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.name = "DrakkarCutsceneOverlay"
	_overlay_layer.layer = 30
	add_child(_overlay_layer)
	
	_storm_tint_rect = ColorRect.new()
	_storm_tint_rect.name = "StormTintRect"
	_storm_tint_rect.position = Vector2.ZERO
	_storm_tint_rect.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	_storm_tint_rect.color = Color(0.05, 0.08, 0.15, 0.0)
	_storm_tint_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_storm_tint_rect)
	
	_fog_band_a = ColorRect.new()
	_fog_band_a.name = "StormFogBandA"
	_fog_band_a.position = Vector2(0.0, 0.0)
	_fog_band_a.size = Vector2(VIEWPORT_W + 260.0, VIEWPORT_H)
	_fog_band_a.color = Color(0.36, 0.44, 0.56, 0.0)
	_fog_band_a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_fog_band_a)
	
	_fog_band_b = ColorRect.new()
	_fog_band_b.name = "StormFogBandB"
	_fog_band_b.position = Vector2(-240.0, 140.0)
	_fog_band_b.size = Vector2(VIEWPORT_W + 260.0, 220.0)
	_fog_band_b.color = Color(0.48, 0.56, 0.68, 0.0)
	_fog_band_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_fog_band_b)
	
	_rain_particles = CPUParticles2D.new()
	_rain_particles.name = "StormRainParticles"
	_rain_particles.position = Vector2(VIEWPORT_W * 0.55, -16.0)
	_rain_particles.texture = _get_or_create_pixel_texture(1, 6, Color(0.75, 0.86, 0.98, 0.72))
	_rain_particles.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_rain_particles.amount = 110
	_rain_particles.lifetime = 0.55
	_rain_particles.preprocess = 0.30
	_rain_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_rain_particles.emission_rect_extents = Vector2(VIEWPORT_W * 0.65, 8.0)
	_rain_particles.direction = Vector2(-0.35, 1.0)
	_rain_particles.spread = 6.0
	_rain_particles.gravity = Vector2(0.0, 220.0)
	_rain_particles.initial_velocity_min = 520.0
	_rain_particles.initial_velocity_max = 680.0
	_rain_particles.emitting = false
	_overlay_layer.add_child(_rain_particles)
	
	_lightning_rect = ColorRect.new()
	_lightning_rect.name = "LightningFlashRect"
	_lightning_rect.position = Vector2.ZERO
	_lightning_rect.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	_lightning_rect.color = Color(0.92, 0.96, 1.0, 0.0)
	_lightning_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_lightning_rect)
	
	_fade_rect = ColorRect.new()
	_fade_rect.name = "FadeBlackRect"
	_fade_rect.position = Vector2.ZERO
	_fade_rect.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	_fade_rect.color = Color(0.02, 0.03, 0.05, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.add_child(_fade_rect)

func _spawn_drakkar_foam_particles(drakkar: Node2D) -> void:
	_cleanup_foam_emitters()
	if not is_instance_valid(drakkar):
		return
	var foam_tex: ImageTexture = _get_or_create_pixel_texture(2, 2, Color(0.92, 0.97, 1.0, 0.90))
	
	var bow_foam: CPUParticles2D = CPUParticles2D.new()
	bow_foam.name = "DrakkarBowFoam"
	bow_foam.position = Vector2(132.0, 28.0)
	bow_foam.z_index = 2
	bow_foam.texture = foam_tex
	bow_foam.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bow_foam.local_coords = false
	bow_foam.amount = 24
	bow_foam.lifetime = 0.75
	bow_foam.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	bow_foam.emission_rect_extents = Vector2(10.0, 5.0)
	bow_foam.direction = Vector2(-1.0, 0.20)
	bow_foam.spread = 32.0
	bow_foam.gravity = Vector2(0.0, 6.0)
	bow_foam.initial_velocity_min = 18.0
	bow_foam.initial_velocity_max = 44.0
	bow_foam.scale_amount_min = 1.0
	bow_foam.scale_amount_max = 1.5
	bow_foam.emitting = true
	drakkar.add_child(bow_foam)
	_foam_emitters.append(bow_foam)
	
	var hull_foam: CPUParticles2D = CPUParticles2D.new()
	hull_foam.name = "DrakkarHullFoam"
	hull_foam.position = Vector2(-28.0, 34.0)
	hull_foam.z_index = 2
	hull_foam.texture = foam_tex
	hull_foam.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	hull_foam.local_coords = false
	hull_foam.amount = 32
	hull_foam.lifetime = 0.95
	hull_foam.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	hull_foam.emission_rect_extents = Vector2(90.0, 4.0)
	hull_foam.direction = Vector2(-1.0, 0.08)
	hull_foam.spread = 20.0
	hull_foam.gravity = Vector2(0.0, 4.0)
	hull_foam.initial_velocity_min = 12.0
	hull_foam.initial_velocity_max = 30.0
	hull_foam.scale_amount_min = 1.0
	hull_foam.scale_amount_max = 1.5
	hull_foam.emitting = true
	drakkar.add_child(hull_foam)
	_foam_emitters.append(hull_foam)

func _cleanup_foam_emitters() -> void:
	for emitter: CPUParticles2D in _foam_emitters:
		if is_instance_valid(emitter):
			emitter.emitting = false
			emitter.queue_free()
	_foam_emitters.clear()

func _play_dialogue_sequence(lines: Array[String], player: Player, speaker_title: String) -> void:
	var clean_lines: Array[String] = []
	for line: String in lines:
		var trimmed: String = line.strip_edges()
		if not trimmed.is_empty():
			clean_lines.append(trimmed)
	if clean_lines.is_empty():
		return
	
	var dm: Node = get_node_or_null("/root/DialogueManager")
	if dm != null and dm.has_method("start_dialogue"):
		dm.call("start_dialogue", clean_lines, player)
		if dm.has_signal("dialogue_finished"):
			await Signal(dm, &"dialogue_finished")
			return
		if dm.has_signal("finished"):
			await Signal(dm, &"finished")
			return
		await get_tree().create_timer(clampf(float(clean_lines.size()) * 1.8, 1.5, 6.0)).timeout
		return
	
	_ensure_dialogue_ui()
	_dialogue_lines = clean_lines
	_dialogue_index = 0
	_is_dialogue_open = true
	_dialogue_layer.visible = true
	if _dialogue_title_lbl != null:
		_dialogue_title_lbl.text = speaker_title
	_show_current_dialogue_line()
	await _dialogue_sequence_done

func _ensure_dialogue_ui() -> void:
	if is_instance_valid(_dialogue_layer):
		return
	_dialogue_layer = CanvasLayer.new()
	_dialogue_layer.name = "DrakkarCutsceneDialogueLayer"
	_dialogue_layer.layer = 35
	_dialogue_layer.visible = false
	add_child(_dialogue_layer)
	
	var panel: PanelContainer = PanelContainer.new()
	panel.name = "CutsceneDialoguePanel"
	panel.position = Vector2(40.0, 260.0)
	panel.size = Vector2(560.0, 88.0)
	panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		panel.theme = px_theme
	_dialogue_layer.add_child(panel)
	
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)
	
	_dialogue_title_lbl = Label.new()
	_dialogue_title_lbl.name = "SpeakerTitleLabel"
	_dialogue_title_lbl.add_theme_font_size_override("font_size", 9)
	_dialogue_title_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	_dialogue_title_lbl.add_theme_constant_override("outline_size", 1)
	_dialogue_title_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(_dialogue_title_lbl)
	
	_dialogue_body_lbl = RichTextLabel.new()
	_dialogue_body_lbl.name = "DialogueBodyRichLabel"
	_dialogue_body_lbl.bbcode_enabled = true
	_dialogue_body_lbl.scroll_active = false
	_dialogue_body_lbl.fit_content = false
	_dialogue_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogue_body_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dialogue_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dialogue_body_lbl.add_theme_font_size_override("normal_font_size", 9)
	_dialogue_body_lbl.add_theme_color_override("default_color", InventoryVisualFactory.TEXT_PRIMARY)
	_dialogue_body_lbl.add_theme_constant_override("outline_size", 1)
	_dialogue_body_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(_dialogue_body_lbl)
	
	_dialogue_hint_lbl = Label.new()
	_dialogue_hint_lbl.name = "ContinueHintLabel"
	_dialogue_hint_lbl.text = "[E / Пробел] Далее"
	_dialogue_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_dialogue_hint_lbl.add_theme_font_size_override("font_size", 7)
	_dialogue_hint_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_SECONDARY)
	_dialogue_hint_lbl.add_theme_constant_override("outline_size", 1)
	_dialogue_hint_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(_dialogue_hint_lbl)

func _show_current_dialogue_line() -> void:
	if _dialogue_body_lbl == null or _dialogue_index < 0 or _dialogue_index >= _dialogue_lines.size():
		return
	if _typewriter_tween != null and _typewriter_tween.is_valid():
		_typewriter_tween.kill()
	_dialogue_body_lbl.text = _dialogue_lines[_dialogue_index]
	var total_chars: int = _dialogue_body_lbl.get_total_character_count()
	if total_chars <= 0:
		_dialogue_body_lbl.visible_characters = -1
		return
	_dialogue_body_lbl.visible_characters = 0
	var tw_dur: float = clampf(float(total_chars) * 0.018, 0.25, 1.35)
	_typewriter_tween = create_tween()
	_typewriter_tween.tween_property(_dialogue_body_lbl, "visible_characters", total_chars, tw_dur)
	_active_tweens.append(_typewriter_tween)

func _advance_procedural_dialogue() -> void:
	if not _is_dialogue_open:
		return
	if _dialogue_body_lbl != null:
		var total_chars: int = _dialogue_body_lbl.get_total_character_count()
		if _dialogue_body_lbl.visible_characters >= 0 and _dialogue_body_lbl.visible_characters < total_chars:
			if _typewriter_tween != null and _typewriter_tween.is_valid():
				_typewriter_tween.kill()
			_dialogue_body_lbl.visible_characters = total_chars
			return
	
	_dialogue_index += 1
	if _dialogue_index >= _dialogue_lines.size():
		_is_dialogue_open = false
		if is_instance_valid(_dialogue_layer):
			_dialogue_layer.visible = false
		_dialogue_sequence_done.emit()
	else:
		_show_current_dialogue_line()

func _tween_camera_base_to(
	target_pos: Vector2,
	duration: float,
	trans_type: Tween.TransitionType,
	ease_type: Tween.EaseType
) -> void:
	var start_pos: Vector2 = _cam_base_pos
	var snapped_target: Vector2 = _clamp_camera_center(target_pos)
	var tw: Tween = _create_tracked_tween()
	tw.tween_method(func(t: float) -> void:
		_cam_base_pos = Vector2(
			roundf(lerpf(start_pos.x, snapped_target.x, t)),
			roundf(lerpf(start_pos.y, snapped_target.y, t))
		)
	, 0.0, 1.0, duration).set_trans(trans_type).set_ease(ease_type)
	await tw.finished

func _flash_lightning(peak_alpha: float, fade_duration: float) -> void:
	if not is_instance_valid(_lightning_rect):
		return
	_lightning_rect.color.a = peak_alpha
	var tw: Tween = _create_tracked_tween()
	tw.tween_property(_lightning_rect, "color:a", 0.0, fade_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tw.finished

func _fade_screen_to(target_alpha: float, duration: float) -> void:
	if not is_instance_valid(_fade_rect):
		return
	var tw: Tween = _create_tracked_tween()
	tw.tween_property(_fade_rect, "color:a", clampf(target_alpha, 0.0, 1.0), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished

func _clamp_camera_center(raw_pos: Vector2) -> Vector2:
	var half_w: float = VIEWPORT_W * 0.5
	var half_h: float = VIEWPORT_H * 0.5
	return Vector2(
		roundf(clampf(raw_pos.x, half_w, MAP_WIDTH - half_w)),
		roundf(clampf(raw_pos.y, half_h, MAP_HEIGHT - half_h))
	)

func _create_tracked_tween() -> Tween:
	var tw: Tween = create_tween()
	_active_tweens.append(tw)
	return tw

func _kill_all_tweens() -> void:
	if _typewriter_tween != null and _typewriter_tween.is_valid():
		_typewriter_tween.kill()
	_typewriter_tween = null
	for tw: Tween in _active_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_active_tweens.clear()

func _cleanup_ui_layers() -> void:
	if is_instance_valid(_dialogue_layer):
		_dialogue_layer.queue_free()
		_dialogue_layer = null
	if is_instance_valid(_overlay_layer):
		_overlay_layer.queue_free()
		_overlay_layer = null

func _get_or_create_pixel_texture(width: int, height: int, fill_color: Color) -> ImageTexture:
	var key: String = "%dx%d_%s" % [width, height, fill_color.to_html(true)]
	if _pixel_tex_cache.has(key):
		return _pixel_tex_cache[key] as ImageTexture
	var img: Image = Image.create(maxi(1, width), maxi(1, height), false, Image.FORMAT_RGBA8)
	img.fill(fill_color)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_pixel_tex_cache[key] = tex
	return tex

func _play_thunder_sfx(sfx_kind: String) -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", "thunder_" + sfx_kind)
		return
	if not is_instance_valid(_sfx_player):
		_sfx_player = AudioStreamPlayer.new()
		_sfx_player.name = "CutsceneThunderPlayer"
		_sfx_player.max_polyphony = 3
		_sfx_player.volume_db = -5.0
		add_child(_sfx_player)
	var wav: AudioStreamWAV = _get_or_create_thunder_wav(sfx_kind)
	if wav != null:
		_sfx_player.stream = wav
		_sfx_player.play()

func _get_or_create_thunder_wav(sfx_kind: String) -> AudioStreamWAV:
	if _thunder_wav_cache.has(sfx_kind):
		return _thunder_wav_cache[sfx_kind] as AudioStreamWAV
	var mix_rate: int = 22050
	var dur: float = 0.85 if sfx_kind == "crack" else 1.15
	var sample_count: int = maxi(1, roundi(dur * float(mix_rate)))
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(sample_count * 2)
	var rng_state: int = 9001 if sfx_kind == "crack" else 4242
	var lp_state: float = 0.0
	var phase: float = 0.0
	
	for i: int in range(sample_count):
		var t_norm: float = float(i) / float(sample_count)
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white: float = (float(rng_state % 2000) / 1000.0) - 1.0
		var cutoff: float = 0.045 if sfx_kind == "rumble" else lerpf(0.28, 0.035, clampf(t_norm * 2.4, 0.0, 1.0))
		lp_state = lerpf(lp_state, white, cutoff)
		var sub_freq: float = lerpf(72.0, 34.0, t_norm)
		phase += TAU * sub_freq / float(mix_rate)
		var sub_wave: float = sin(phase) * 0.35
		var env: float = pow(clampf(1.0 - t_norm, 0.0, 1.0), 1.35)
		if sfx_kind == "crack" and t_norm < 0.08:
			env *= 1.45
		var mixed: float = (lp_state * 1.6 + sub_wave) * env
		var s16: int = clampi(roundi(mixed * 18000.0), -32767, 32767)
		var u16: int = s16 & 0xFFFF
		pcm[i * 2] = u16 & 0xFF
		pcm[i * 2 + 1] = (u16 >> 8) & 0xFF
	
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = pcm
	_thunder_wav_cache[sfx_kind] = wav
	return wav
