# res://scripts/cutscenes/prologue_ambush_controller.gd
class_name PrologueAmbushController
extends CanvasLayer

## Сигнал завершения сценки ночной засады (start_battle = true запускает бой 2 на 2)
signal ambush_sequence_finished(start_battle: bool)
signal _dialogue_done()
signal _bait_triggered()

const PrologueQuestStateClass = preload("res://scripts/progression/prologue_quest_state.gd")

const VIEWPORT_W: float = 640.0
const VIEWPORT_H: float = 360.0

var _scene_root: Control = null
var _fire_glow: ColorRect = null
var _meat_node: ColorRect = null
var _bandits: Array[Control] = []
var _wolves: Array[Control] = []
var _fade_rect: ColorRect = null

var _dialogue_panel: PanelContainer = null
var _speaker_lbl: Label = null
var _body_rtl: RichTextLabel = null
var _hint_lbl: Label = null
var _bait_panel: PanelContainer = null
var _bait_btn: Button = null

var _dialogue_lines: Array[Dictionary] = []
var _dialogue_idx: int = 0
var _is_dialogue_open: bool = false
var _waiting_for_bait: bool = false
var _typewriter_tween: Tween = null
var _active_tweens: Array[Tween] = []
var _flicker_time: float = 0.0
var _sfx_player: AudioStreamPlayer = null
var _wav_cache: Dictionary = {}

func _ready() -> void:
	layer = 32
	_build_night_clearing_scene()
	_run_ambush_sequence()

func _exit_tree() -> void:
	if _typewriter_tween != null and _typewriter_tween.is_valid():
		_typewriter_tween.kill()
	for tw: Tween in _active_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_active_tweens.clear()

func _process(delta: float) -> void:
	_flicker_time += delta * 7.5
	if is_instance_valid(_fire_glow):
		_fire_glow.modulate.a = clampf(0.45 + sin(_flicker_time) * 0.12 + cos(_flicker_time * 1.7) * 0.08, 0.25, 0.72)

func _unhandled_input(event: InputEvent) -> void:
	if _waiting_for_bait:
		if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
			get_viewport().set_input_as_handled()
			_trigger_bait_throw()
		return
	if _is_dialogue_open:
		if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
			get_viewport().set_input_as_handled()
			_advance_dialogue()

func _build_night_clearing_scene() -> void:
	_scene_root = Control.new()
	_scene_root.name = "NightAmbushScene"
	_scene_root.position = Vector2.ZERO
	_scene_root.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	_scene_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		_scene_root.theme = px_theme
	add_child(_scene_root)
	
	# Ночное небо, опушка и снег
	var sky: ColorRect = ColorRect.new()
	sky.position = Vector2.ZERO
	sky.size = Vector2(VIEWPORT_W, 178.0)
	sky.color = Color(0.04, 0.06, 0.12, 1.0)
	_scene_root.add_child(sky)
	
	var moon: ColorRect = ColorRect.new()
	moon.position = Vector2(520.0, 32.0)
	moon.size = Vector2(22.0, 22.0)
	moon.color = Color(0.84, 0.90, 1.0, 0.85)
	_scene_root.add_child(moon)
	
	var snow_ground: ColorRect = ColorRect.new()
	snow_ground.position = Vector2(0.0, 178.0)
	snow_ground.size = Vector2(VIEWPORT_W, 182.0)
	snow_ground.color = Color(0.12, 0.16, 0.24, 1.0)
	_scene_root.add_child(snow_ground)
	
	# Дальний силуэт елей
	for tree_i: int in range(11):
		var tx: float = float(tree_i) * 62.0 - 10.0
		var th: float = 72.0 + float((tree_i * 23) % 34)
		var pine: ColorRect = ColorRect.new()
		pine.position = Vector2(tx, 178.0 - th)
		pine.size = Vector2(32.0, th)
		pine.color = Color(0.05, 0.08, 0.13, 1.0)
		_scene_root.add_child(pine)
	
	# Кривое дерево у стоянки разбойников
	var crooked_trunk: ColorRect = ColorRect.new()
	crooked_trunk.position = Vector2(468.0, 96.0)
	crooked_trunk.size = Vector2(18.0, 118.0)
	crooked_trunk.color = Color(0.16, 0.11, 0.09, 1.0)
	_scene_root.add_child(crooked_trunk)
	var crooked_branch: ColorRect = ColorRect.new()
	crooked_branch.position = Vector2(416.0, 106.0)
	crooked_branch.size = Vector2(72.0, 10.0)
	crooked_branch.color = Color(0.16, 0.11, 0.09, 1.0)
	_scene_root.add_child(crooked_branch)
	
	# Костёр разбойников
	_fire_glow = ColorRect.new()
	_fire_glow.position = Vector2(368.0, 174.0)
	_fire_glow.size = Vector2(96.0, 62.0)
	_fire_glow.color = Color(0.95, 0.45, 0.12, 0.45)
	_scene_root.add_child(_fire_glow)
	
	var logs: ColorRect = ColorRect.new()
	logs.position = Vector2(404.0, 210.0)
	logs.size = Vector2(24.0, 8.0)
	logs.color = Color(0.24, 0.14, 0.08, 1.0)
	_scene_root.add_child(logs)
	
	var flame: ColorRect = ColorRect.new()
	flame.position = Vector2(408.0, 194.0)
	flame.size = Vector2(16.0, 18.0)
	flame.color = Color(1.0, 0.62, 0.16, 1.0)
	_scene_root.add_child(flame)
	
	var sparks: CPUParticles2D = CPUParticles2D.new()
	sparks.position = Vector2(416.0, 198.0)
	sparks.amount = 18
	sparks.lifetime = 0.85
	sparks.direction = Vector2(0.0, -1.0)
	sparks.spread = 28.0
	sparks.gravity = Vector2(0.0, -18.0)
	sparks.initial_velocity_min = 14.0
	sparks.initial_velocity_max = 32.0
	sparks.color = Color(1.0, 0.78, 0.25, 0.90)
	_scene_root.add_child(sparks)
	
	# 3 разбойника у костра
	var bandit_positions: Array[Vector2] = [
		Vector2(358.0, 182.0),
		Vector2(444.0, 184.0),
		Vector2(486.0, 192.0)
	]
	for b_i: int in range(bandit_positions.size()):
		var b_node: Control = _create_silhouette_figure(
			"Bandit_%d" % b_i,
			bandit_positions[b_i],
			Color(0.58, 0.18, 0.16, 1.0),
			Color(0.82, 0.68, 0.56, 1.0)
		)
		_scene_root.add_child(b_node)
		_bandits.append(b_node)
	
	# 3 волка за правой кромкой леса
	for w_i: int in range(3):
		var wolf: Control = _create_wolf_silhouette("Wolf_%d" % w_i, Vector2(676.0 + float(w_i) * 26.0, 194.0 + float(w_i) * 14.0))
		_scene_root.add_child(wolf)
		_wolves.append(wolf)
	
	# Кусок мяса (скрыт до броска)
	_meat_node = ColorRect.new()
	_meat_node.name = "BaitMeatRect"
	_meat_node.size = Vector2(10.0, 6.0)
	_meat_node.color = Color(0.76, 0.22, 0.18, 1.0)
	_meat_node.visible = false
	_scene_root.add_child(_meat_node)
	
	# Кусты слева, Рагнар и Ульман в засаде
	var ragnar_fig: Control = _create_silhouette_figure("RagnarCover", Vector2(92.0, 196.0), Color(0.24, 0.50, 0.82, 1.0), Color(0.88, 0.76, 0.64, 1.0))
	var ulman_fig: Control = _create_silhouette_figure("UlmanCover", Vector2(60.0, 204.0), Color(0.68, 0.56, 0.32, 1.0), Color(0.84, 0.72, 0.60, 1.0))
	_scene_root.add_child(ragnar_fig)
	_scene_root.add_child(ulman_fig)
	
	var bush_back: ColorRect = ColorRect.new()
	bush_back.position = Vector2(46.0, 214.0)
	bush_back.size = Vector2(88.0, 32.0)
	bush_back.color = Color(0.10, 0.20, 0.16, 1.0)
	_scene_root.add_child(bush_back)
	var snow_cap: ColorRect = ColorRect.new()
	snow_cap.position = Vector2(52.0, 212.0)
	snow_cap.size = Vector2(74.0, 6.0)
	snow_cap.color = Color(0.76, 0.84, 0.94, 0.92)
	_scene_root.add_child(snow_cap)
	
	# Диалоговая панель
	_dialogue_panel = PanelContainer.new()
	_dialogue_panel.position = Vector2(36.0, 258.0)
	_dialogue_panel.size = Vector2(568.0, 90.0)
	_dialogue_panel.visible = false
	_dialogue_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	_scene_root.add_child(_dialogue_panel)
	
	var d_vbox: VBoxContainer = VBoxContainer.new()
	d_vbox.add_theme_constant_override("separation", 3)
	_dialogue_panel.add_child(d_vbox)
	
	_speaker_lbl = Label.new()
	_speaker_lbl.add_theme_font_size_override("font_size", 9)
	_speaker_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	_speaker_lbl.add_theme_constant_override("outline_size", 1)
	_speaker_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	d_vbox.add_child(_speaker_lbl)
	
	_body_rtl = RichTextLabel.new()
	_body_rtl.bbcode_enabled = true
	_body_rtl.scroll_active = false
	_body_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_rtl.add_theme_font_size_override("normal_font_size", 9)
	_body_rtl.add_theme_color_override("default_color", InventoryVisualFactory.TEXT_PRIMARY)
	_body_rtl.add_theme_constant_override("outline_size", 1)
	_body_rtl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	d_vbox.add_child(_body_rtl)
	
	_hint_lbl = Label.new()
	_hint_lbl.text = "[E / Пробел] Далее"
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint_lbl.add_theme_font_size_override("font_size", 7)
	_hint_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_SECONDARY)
	d_vbox.add_child(_hint_lbl)
	
	# Панель интерактивного действия с приманкой
	_bait_panel = PanelContainer.new()
	_bait_panel.position = Vector2(118.0, 274.0)
	_bait_panel.size = Vector2(404.0, 56.0)
	_bait_panel.visible = false
	_bait_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	_scene_root.add_child(_bait_panel)
	
	_bait_btn = Button.new()
	_bait_btn.text = "[E] Бросить кусок копчёного мяса к стоянке разбойников"
	_bait_btn.custom_minimum_size = Vector2(380.0, 32.0)
	_bait_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bait_btn.add_theme_font_size_override("font_size", 9)
	InventoryVisualFactory.style_iron_button(_bait_btn, true)
	_bait_btn.pressed.connect(_trigger_bait_throw)
	_bait_panel.add_child(_bait_btn)
	
	_fade_rect = ColorRect.new()
	_fade_rect.position = Vector2.ZERO
	_fade_rect.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	_fade_rect.color = Color(0.02, 0.03, 0.05, 1.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scene_root.add_child(_fade_rect)

func _create_silhouette_figure(p_name: String, p_pos: Vector2, tunic_col: Color, skin_col: Color) -> Control:
	var root: Control = Control.new()
	root.name = p_name
	root.position = Vector2(roundf(p_pos.x), roundf(p_pos.y))
	root.size = Vector2(20.0, 34.0)
	
	var cloak: ColorRect = ColorRect.new()
	cloak.position = Vector2(2.0, 10.0)
	cloak.size = Vector2(16.0, 22.0)
	cloak.color = tunic_col
	root.add_child(cloak)
	
	var head: ColorRect = ColorRect.new()
	head.position = Vector2(5.0, 1.0)
	head.size = Vector2(10.0, 9.0)
	head.color = skin_col
	root.add_child(head)
	return root

func _create_wolf_silhouette(p_name: String, p_pos: Vector2) -> Control:
	var root: Control = Control.new()
	root.name = p_name
	root.position = Vector2(roundf(p_pos.x), roundf(p_pos.y))
	root.size = Vector2(28.0, 16.0)
	
	var body: ColorRect = ColorRect.new()
	body.position = Vector2(4.0, 5.0)
	body.size = Vector2(20.0, 9.0)
	body.color = Color(0.28, 0.32, 0.40, 1.0)
	root.add_child(body)
	
	var head: ColorRect = ColorRect.new()
	head.position = Vector2(0.0, 2.0)
	head.size = Vector2(8.0, 7.0)
	head.color = Color(0.32, 0.36, 0.44, 1.0)
	root.add_child(head)
	
	var eye: ColorRect = ColorRect.new()
	eye.position = Vector2(2.0, 4.0)
	eye.size = Vector2(2.0, 2.0)
	eye.color = Color(1.0, 0.78, 0.18, 1.0)
	root.add_child(eye)
	return root

func _run_ambush_sequence() -> void:
	await _fade_screen(0.0, 0.55)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	var opening_lines: Array[Dictionary] = [
		{
			"speaker": "Ульман (шёпотом)",
			"text": "Вон они, у кривого дерева! Троих нам вдвоём не свалить — у меня только нож, а ты без доспеха."
		},
		{
			"speaker": "Рагнар",
			"text": "Зато в чаще полно голодных волков. У меня с собой копчёное мясо — бросим к их костру и подождём суматохи!"
		}
	]
	await _play_dialogue_lines(opening_lines)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	# Страховка: если игрок съел всё копчёное мясо по пути, Ульман делится запасным куском из сумки
	var used_spare_meat: bool = false
	var meat_count: int = 0
	if GameManager != null and GameManager.inventory != null:
		meat_count = GameManager.inventory.get_item_count(PrologueQuestStateClass.ITEM_SMOKED_MEAT)
	if meat_count <= 0:
		used_spare_meat = true
		var spare_lines: Array[Dictionary] = [
			{
				"speaker": "Ульман (шёпотом)",
				"text": "Съел все припасы по дороге? Держи — у меня в котомке как раз завалялся кусок копчёного мяса!"
			}
		]
		await _play_dialogue_lines(spare_lines)
		if not is_instance_valid(self) or not is_inside_tree():
			return
	
	# Интерактивная кнопка броска мяса
	_waiting_for_bait = true
	if is_instance_valid(_bait_panel):
		_bait_panel.visible = true
	if is_instance_valid(_bait_btn) and _bait_btn.is_inside_tree():
		_bait_btn.call_deferred("grab_focus")
	await _bait_triggered
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	if not used_spare_meat and GameManager != null and GameManager.inventory != null:
		GameManager.inventory.remove_item(PrologueQuestStateClass.ITEM_SMOKED_MEAT, 1)
	
	# Бросок приманки по дуге
	await _animate_meat_throw()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	# Набег волков, бегство 1 бандита, ранение 2-го
	_play_ambush_sfx("wolves")
	await _animate_wolf_ambush()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	var aftermath_lines: Array[Dictionary] = [
		{
			"speaker": "Рагнар",
			"text": "Сработало! Один сбежал в лес, второй покусан волками — стая отступает. В бой, Ульман!"
		}
	]
	await _play_dialogue_lines(aftermath_lines)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	if GameManager != null and GameManager.prologue_state != null:
		GameManager.prologue_state.wolves_baited = true
	
	await _fade_screen(1.0, 0.45)
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	ambush_sequence_finished.emit(true)
	queue_free()

func _trigger_bait_throw() -> void:
	if not _waiting_for_bait:
		return
	_waiting_for_bait = false
	if is_instance_valid(_bait_panel):
		_bait_panel.visible = false
	_bait_triggered.emit()

func _animate_meat_throw() -> void:
	if not is_instance_valid(_meat_node):
		return
	var start_pos: Vector2 = Vector2(104.0, 206.0)
	var end_pos: Vector2 = Vector2(394.0, 214.0)
	_meat_node.position = start_pos
	_meat_node.visible = true
	var tw: Tween = create_tween()
	_active_tweens.append(tw)
	tw.tween_method(func(t: float) -> void:
		if not is_instance_valid(_meat_node):
			return
		var arc_y: float = -sin(t * PI) * 58.0
		_meat_node.position = Vector2(
			roundf(lerpf(start_pos.x, end_pos.x, t)),
			roundf(lerpf(start_pos.y, end_pos.y, t) + arc_y)
		)
	, 0.0, 1.0, 0.55)
	await tw.finished

func _animate_wolf_ambush() -> void:
	# Волки выбегают из леса справа к костру
	var wolf_targets: Array[Vector2] = [
		Vector2(436.0, 196.0),
		Vector2(476.0, 204.0),
		Vector2(382.0, 208.0)
	]
	var rush_tw: Tween = create_tween().set_parallel(true)
	_active_tweens.append(rush_tw)
	for i: int in range(mini(_wolves.size(), wolf_targets.size())):
		var wolf: Control = _wolves[i]
		var w_start: Vector2 = wolf.position
		var w_end: Vector2 = wolf_targets[i]
		rush_tw.tween_method(func(t: float) -> void:
			if is_instance_valid(wolf):
				wolf.position = Vector2(roundf(lerpf(w_start.x, w_end.x, t)), roundf(lerpf(w_start.y, w_end.y, t)))
		, 0.0, 1.0, 0.50).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await rush_tw.finished
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	if is_instance_valid(_meat_node):
		_meat_node.visible = false
	
	# Схватка: 1-й разбойник убегает в лес, 2-й получает ранение (подсвечивается красным), волки отступают
	if _bandits.size() >= 3:
		var fleeing: Control = _bandits[2]
		var flee_start: Vector2 = fleeing.position
		var flee_tw: Tween = create_tween()
		_active_tweens.append(flee_tw)
		flee_tw.tween_method(func(t: float) -> void:
			if is_instance_valid(fleeing):
				fleeing.position = Vector2(roundf(lerpf(flee_start.x, 680.0, t)), flee_start.y)
		, 0.0, 1.0, 0.55)
	if _bandits.size() >= 2:
		var bitten: Control = _bandits[1]
		bitten.modulate = Color(1.8, 0.6, 0.6, 1.0)
		var hurt_tw: Tween = create_tween()
		_active_tweens.append(hurt_tw)
		hurt_tw.tween_property(bitten, "modulate", Color(0.82, 0.62, 0.62, 1.0), 0.45)
	
	await get_tree().create_timer(0.45).timeout
	if not is_instance_valid(self) or not is_inside_tree():
		return
	
	var retreat_tw: Tween = create_tween().set_parallel(true)
	_active_tweens.append(retreat_tw)
	for w_i: int in range(_wolves.size()):
		var wolf_r: Control = _wolves[w_i]
		var r_start: Vector2 = wolf_r.position
		retreat_tw.tween_method(func(t: float) -> void:
			if is_instance_valid(wolf_r):
				wolf_r.position = Vector2(roundf(lerpf(r_start.x, 690.0, t)), r_start.y)
		, 0.0, 1.0, 0.50)
	await retreat_tw.finished

func _play_dialogue_lines(lines: Array[Dictionary]) -> void:
	if lines.is_empty():
		return
	_dialogue_lines = lines
	_dialogue_idx = 0
	_is_dialogue_open = true
	if is_instance_valid(_dialogue_panel):
		_dialogue_panel.visible = true
	_show_current_line()
	await _dialogue_done

func _show_current_line() -> void:
	if _dialogue_idx < 0 or _dialogue_idx >= _dialogue_lines.size():
		return
	var entry: Dictionary = _dialogue_lines[_dialogue_idx]
	if is_instance_valid(_speaker_lbl):
		_speaker_lbl.text = str(entry.get("speaker", ""))
	if is_instance_valid(_body_rtl):
		if _typewriter_tween != null and _typewriter_tween.is_valid():
			_typewriter_tween.kill()
		_body_rtl.text = str(entry.get("text", ""))
		var total_chars: int = _body_rtl.get_total_character_count()
		if total_chars <= 0:
			_body_rtl.visible_characters = -1
		else:
			_body_rtl.visible_characters = 0
			_typewriter_tween = create_tween()
			_typewriter_tween.tween_property(_body_rtl, "visible_characters", total_chars, clampf(float(total_chars) * 0.016, 0.25, 1.2))
			_active_tweens.append(_typewriter_tween)

func _advance_dialogue() -> void:
	if not _is_dialogue_open:
		return
	if is_instance_valid(_body_rtl):
		var total_chars: int = _body_rtl.get_total_character_count()
		if _body_rtl.visible_characters >= 0 and _body_rtl.visible_characters < total_chars:
			if _typewriter_tween != null and _typewriter_tween.is_valid():
				_typewriter_tween.kill()
			_body_rtl.visible_characters = total_chars
			return
	_dialogue_idx += 1
	if _dialogue_idx >= _dialogue_lines.size():
		_is_dialogue_open = false
		if is_instance_valid(_dialogue_panel):
			_dialogue_panel.visible = false
		_dialogue_done.emit()
	else:
		_show_current_line()

func _fade_screen(target_alpha: float, duration: float) -> void:
	if not is_instance_valid(_fade_rect):
		return
	var tw: Tween = create_tween()
	_active_tweens.append(tw)
	tw.tween_property(_fade_rect, "color:a", clampf(target_alpha, 0.0, 1.0), duration)
	await tw.finished

func _play_ambush_sfx(kind: String) -> void:
	if not is_inside_tree():
		return
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", "ambush_" + kind)
		return
	if not is_instance_valid(_sfx_player):
		_sfx_player = AudioStreamPlayer.new()
		_sfx_player.name = "AmbushSFXPlayer"
		_sfx_player.volume_db = -6.0
		add_child(_sfx_player)
	var wav: AudioStreamWAV = _get_or_create_wolf_wav()
	if wav != null:
		_sfx_player.stream = wav
		_sfx_player.play()

func _get_or_create_wolf_wav() -> AudioStreamWAV:
	if _wav_cache.has("wolves"):
		return _wav_cache["wolves"] as AudioStreamWAV
	var mix_rate: int = 22050
	var dur: float = 0.55
	var sample_count: int = maxi(1, roundi(dur * float(mix_rate)))
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(sample_count * 2)
	var phase: float = 0.0
	var rng_state: int = 5511
	for i: int in range(sample_count):
		var t_norm: float = float(i) / float(sample_count)
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var noise: float = (float(rng_state % 2000) / 1000.0) - 1.0
		var freq: float = lerpf(320.0, 145.0, t_norm)
		phase += TAU * freq / float(mix_rate)
		var growl: float = sin(phase) * 0.45 + noise * 0.35
		var env: float = sin(t_norm * PI)
		var s16: int = clampi(roundi(growl * env * 15000.0), -32767, 32767)
		var u16: int = s16 & 0xFFFF
		pcm[i * 2] = u16 & 0xFF
		pcm[i * 2 + 1] = (u16 >> 8) & 0xFF
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = pcm
	_wav_cache["wolves"] = wav
	return wav
