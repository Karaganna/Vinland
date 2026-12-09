# res://scripts/cutscenes/carpentry_qte_overlay.gd
class_name CarpentryQTEOverlay
extends CanvasLayer

## Сигнал успешного завершения всех плотницких заказов Эйнура (включая «Великого Змея»)
signal carpentry_completed()
signal _prompt_acknowledged()

const TASK_DEFINITIONS: Array[Dictionary] = [
	{
		"title": "1. Уборка верстака",
		"steps": 3,
		"speed": 0.90,
		"step_bonus": 0.04,
		"duration": 3.2,
		"success_w": 0.36,
		"perfect_w": 0.12,
		"intro": "Эйнур: «Для начала разбери стружку и инструменты на верстаке — 3 спокойных движения!»",
		"fail": "Эйнур: «Не торопись, братишка! Уберём верстак ещё раз в спокойном темпе.»",
		"done": "Эйнур: «Верстак чист! А теперь берись за три утренних заказа — один за другим.»"
	},
	{
		"title": "2. Крепление мачты",
		"steps": 4,
		"speed": 1.05,
		"step_bonus": 0.05,
		"duration": 2.8,
		"success_w": 0.32,
		"perfect_w": 0.11,
		"intro": "Эйнур: «Первый заказ — крепление мачты. Вгоняй нагели ровно в паз!»",
		"fail": "Эйнур: «Нагель пошёл вкривь — давай выровняем и забьём заново!»",
		"done": "Эйнур: «Крепко сидит! Следующий заказ уже ждёт.»"
	},
	{
		"title": "3. Ремонт весла",
		"steps": 4,
		"speed": 1.12,
		"step_bonus": 0.06,
		"duration": 2.7,
		"success_w": 0.30,
		"perfect_w": 0.10,
		"intro": "Эйнур: «Второй заказ — треснувшее весло. Стяни обод и зашлифуй скол!»",
		"fail": "Эйнур: «Сорвалась стамеска, но заготовка цела. Попробуем ещё раз!»",
		"done": "Эйнур: «Весло как новое! Остался последний мелкий заказ.»"
	},
	{
		"title": "4. Набор удочек",
		"steps": 5,
		"speed": 1.18,
		"step_bonus": 0.06,
		"duration": 2.6,
		"success_w": 0.29,
		"perfect_w": 0.10,
		"intro": "Эйнур: «Третий заказ — набор гибких удочек для рыбаков у пирса.»",
		"fail": "Эйнур: «Чуть не упустил ритм — соберись, у тебя всё выйдет!»",
		"done": "Эйнур: «Отлично! А теперь главный заказ дня — модель драккара „Великий Змей“ для самого ярла!»"
	},
	{
		"title": "5. «Великий Змей» (ярлу)",
		"steps": 10,
		"speed": 1.24,
		"step_bonus": 0.06,
		"duration": 2.4,
		"success_w": 0.28,
		"perfect_w": 0.09,
		"intro": "Эйнур: «Тонкая резьба по дубу — 10 точных движений подряд в ускоренном темпе!»",
		"fail": "Эйнур: «Не беда, дерево терпит мастера! Переведём дух и дорежем „Великого Змея“ заново.»",
		"done": "Эйнур: «Вот это работа, Рагнар! Отнеси „Великого Змея“ ярлу в ратушу — уже вечереет, я пойду домой.»"
	}
]

var _current_task_index: int = 0
var _waiting_prompt_ack: bool = false
var _is_finished: bool = false
var _last_series_hits: int = 0
var _last_series_max: int = 0
var _active_qte: SeriesChainQTE = null

var _checklist_rtl: RichTextLabel = null
var _einur_speech_lbl: Label = null
var _qte_host: Control = null
var _continue_btn: Button = null
var _hint_lbl: Label = null
var _sfx_player: AudioStreamPlayer = null
var _sfx_cache: Dictionary = {}

func _ready() -> void:
	layer = 32
	_build_overlay_ui()
	_refresh_checklist()
	_run_carpentry_flow()

func _exit_tree() -> void:
	if is_instance_valid(_active_qte):
		_active_qte.queue_free()
		_active_qte = null

func _unhandled_input(event: InputEvent) -> void:
	if not _waiting_prompt_ack:
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_acknowledge_prompt()

func _build_overlay_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.name = "CarpentryBackdrop"
	backdrop.position = Vector2.ZERO
	backdrop.size = Vector2(640.0, 360.0)
	backdrop.color = Color(0.02, 0.04, 0.07, 0.78)
	add_child(backdrop)
	
	var main_panel: PanelContainer = PanelContainer.new()
	main_panel.name = "CarpentryMainPanel"
	main_panel.position = Vector2(26.0, 28.0)
	main_panel.size = Vector2(588.0, 304.0)
	main_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	main_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		main_panel.theme = px_theme
	add_child(main_panel)
	
	var outer_vbox: VBoxContainer = VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 6)
	main_panel.add_child(outer_vbox)
	
	var header_panel: PanelContainer = PanelContainer.new()
	header_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_header_metal_style())
	outer_vbox.add_child(header_panel)
	
	var header_lbl: Label = Label.new()
	header_lbl.text = "ПЛОТНИЦКАЯ МАСТЕРСКАЯ ЭЙНУРА"
	header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header_lbl.add_theme_font_size_override("font_size", 10)
	header_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	header_lbl.add_theme_constant_override("outline_size", 1)
	header_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	header_panel.add_child(header_lbl)
	
	var body_hbox: HBoxContainer = HBoxContainer.new()
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hbox.add_theme_constant_override("separation", 8)
	outer_vbox.add_child(body_hbox)
	
	# Левая колонка: список заказов с зачёркиванием
	var list_panel: PanelContainer = PanelContainer.new()
	list_panel.custom_minimum_size = Vector2(188.0, 0.0)
	list_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_inspector_recessed_style())
	body_hbox.add_child(list_panel)
	
	var list_vbox: VBoxContainer = VBoxContainer.new()
	list_vbox.add_theme_constant_override("separation", 4)
	list_panel.add_child(list_vbox)
	
	var list_title: Label = Label.new()
	list_title.text = "Заказы на день:"
	list_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	list_title.add_theme_font_size_override("font_size", 9)
	list_title.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	list_title.add_theme_constant_override("outline_size", 1)
	list_title.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	list_vbox.add_child(list_title)
	
	_checklist_rtl = RichTextLabel.new()
	_checklist_rtl.name = "OrdersChecklist"
	_checklist_rtl.bbcode_enabled = true
	_checklist_rtl.scroll_active = false
	_checklist_rtl.fit_content = false
	_checklist_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_checklist_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_checklist_rtl.add_theme_font_size_override("normal_font_size", 8)
	_checklist_rtl.add_theme_constant_override("outline_size", 1)
	_checklist_rtl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	list_vbox.add_child(_checklist_rtl)
	
	# Правая колонка: реплика Эйнура + QTE шкала + кнопка продолжения
	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vbox.add_theme_constant_override("separation", 6)
	body_hbox.add_child(right_vbox)
	
	var speech_panel: PanelContainer = PanelContainer.new()
	speech_panel.custom_minimum_size = Vector2(0.0, 56.0)
	speech_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_inspector_recessed_style())
	right_vbox.add_child(speech_panel)
	
	_einur_speech_lbl = Label.new()
	_einur_speech_lbl.name = "EinurSpeechLabel"
	_einur_speech_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_einur_speech_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_einur_speech_lbl.add_theme_font_size_override("font_size", 9)
	_einur_speech_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_PRIMARY)
	_einur_speech_lbl.add_theme_constant_override("outline_size", 1)
	_einur_speech_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	speech_panel.add_child(_einur_speech_lbl)
	
	var qte_frame: PanelContainer = PanelContainer.new()
	qte_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qte_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	qte_frame.add_theme_stylebox_override("panel", InventoryVisualFactory.get_inspector_recessed_style())
	right_vbox.add_child(qte_frame)
	
	_qte_host = Control.new()
	_qte_host.name = "CarpentryQTEHost"
	_qte_host.custom_minimum_size = Vector2(340.0, 96.0)
	_qte_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_qte_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_qte_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	qte_frame.add_child(_qte_host)
	
	_continue_btn = Button.new()
	_continue_btn.name = "CarpentryContinueButton"
	_continue_btn.text = "Продолжить [E / Пробел]"
	_continue_btn.custom_minimum_size = Vector2(220.0, 22.0)
	_continue_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_continue_btn.visible = false
	_continue_btn.add_theme_font_size_override("font_size", 8)
	InventoryVisualFactory.style_iron_button(_continue_btn, true)
	_continue_btn.pressed.connect(_acknowledge_prompt)
	right_vbox.add_child(_continue_btn)
	
	_hint_lbl = Label.new()
	_hint_lbl.text = "Нажимайте [E / Пробел] когда бегунок попадает в зелёную или золотую зону"
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.add_theme_font_size_override("font_size", 7)
	_hint_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_SECONDARY)
	_hint_lbl.add_theme_constant_override("outline_size", 1)
	_hint_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	outer_vbox.add_child(_hint_lbl)

func _refresh_checklist() -> void:
	if not is_instance_valid(_checklist_rtl):
		return
	var lines: PackedStringArray = PackedStringArray()
	for i: int in range(TASK_DEFINITIONS.size()):
		var task: Dictionary = TASK_DEFINITIONS[i]
		var title: String = str(task.get("title", ""))
		if i < _current_task_index:
			lines.append("[color=#6ee787]✓ [s]%s[/s][/color]" % title)
		elif i == _current_task_index and not _is_finished:
			lines.append("[color=#f5c962]▶ %s[/color]" % title)
		else:
			lines.append("[color=#9aa6b8]• %s[/color]" % title)
	_checklist_rtl.text = "\n\n".join(lines)

func _run_carpentry_flow() -> void:
	while _current_task_index < TASK_DEFINITIONS.size():
		if not is_instance_valid(self) or not is_inside_tree():
			return
		var task: Dictionary = TASK_DEFINITIONS[_current_task_index]
		_refresh_checklist()
		if _einur_speech_lbl != null:
			_einur_speech_lbl.text = str(task.get("intro", ""))
		
		var cfg: QTEConfigData = QTEConfigData.new()
		cfg.qte_type = BattleTypes.QTEType.SERIES_CHAIN
		cfg.series_max_steps = int(task.get("steps", 4))
		cfg.cursor_speed = float(task.get("speed", 1.1))
		cfg.series_speed_step_bonus = float(task.get("step_bonus", 0.05))
		cfg.duration_seconds = float(task.get("duration", 2.8))
		cfg.success_zone_width = float(task.get("success_w", 0.30))
		cfg.perfect_zone_width = float(task.get("perfect_w", 0.10))
		
		var succeeded: bool = await _run_single_qte_attempt(cfg)
		if not is_instance_valid(self) or not is_inside_tree():
			return
		
		if not succeeded:
			_play_carpentry_sfx("miss")
			if _einur_speech_lbl != null:
				_einur_speech_lbl.text = str(task.get("fail", ""))
			await get_tree().create_timer(1.05).timeout
			continue
		
		_play_carpentry_sfx("done")
		var completed_idx: int = _current_task_index
		_current_task_index += 1
		_refresh_checklist()
		if _einur_speech_lbl != null:
			_einur_speech_lbl.text = str(task.get("done", ""))
		
		# Пауза с репликой Эйнура после уборки верстака (0), после 3 обычных заказов (3) и в финале (4)
		if completed_idx == 0 or completed_idx == 3 or completed_idx == TASK_DEFINITIONS.size() - 1:
			await _wait_for_prompt_ack()
			if not is_instance_valid(self) or not is_inside_tree():
				return
		else:
			await get_tree().create_timer(0.65).timeout
			if not is_instance_valid(self) or not is_inside_tree():
				return
	
	_is_finished = true
	_refresh_checklist()
	carpentry_completed.emit()
	queue_free()

func _run_single_qte_attempt(cfg: QTEConfigData) -> bool:
	_last_series_hits = 0
	_last_series_max = cfg.series_max_steps
	
	if is_instance_valid(_active_qte):
		_active_qte.queue_free()
		_active_qte = null
	
	_active_qte = SeriesChainQTE.new()
	_active_qte.qte_metadata_reported.connect(_on_qte_metadata_reported)
	_qte_host.add_child(_active_qte)
	_active_qte.start_qte(cfg)
	
	await _active_qte.qte_finished
	_active_qte = null
	return _last_series_hits >= _last_series_max

func _on_qte_metadata_reported(metadata: Dictionary) -> void:
	_last_series_hits = int(metadata.get("series_hits", 0))
	_last_series_max = int(metadata.get("series_max", 0))

func _wait_for_prompt_ack() -> void:
	_waiting_prompt_ack = true
	if is_instance_valid(_continue_btn):
		_continue_btn.visible = true
		if _continue_btn.is_inside_tree():
			_continue_btn.call_deferred("grab_focus")
	await _prompt_acknowledged

func _acknowledge_prompt() -> void:
	if not _waiting_prompt_ack:
		return
	_waiting_prompt_ack = false
	if is_instance_valid(_continue_btn):
		_continue_btn.visible = false
	_prompt_acknowledged.emit()

func _play_carpentry_sfx(kind: String) -> void:
	if not is_inside_tree():
		return
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", "carpentry_" + kind)
		return
	if not is_instance_valid(_sfx_player):
		_sfx_player = AudioStreamPlayer.new()
		_sfx_player.name = "CarpentrySFXPlayer"
		_sfx_player.volume_db = -8.0
		add_child(_sfx_player)
	var wav: AudioStreamWAV = _get_or_create_wav(kind)
	if wav != null:
		_sfx_player.stream = wav
		_sfx_player.play()

func _get_or_create_wav(kind: String) -> AudioStreamWAV:
	if _sfx_cache.has(kind):
		return _sfx_cache[kind] as AudioStreamWAV
	var mix_rate: int = 22050
	var dur: float = 0.14 if kind == "done" else 0.11
	var sample_count: int = maxi(1, roundi(dur * float(mix_rate)))
	var pcm: PackedByteArray = PackedByteArray()
	pcm.resize(sample_count * 2)
	var phase: float = 0.0
	for i: int in range(sample_count):
		var t_norm: float = float(i) / float(sample_count)
		var freq: float = (520.0 if t_norm < 0.45 else 680.0) if kind == "done" else lerpf(240.0, 120.0, t_norm)
		phase += TAU * freq / float(mix_rate)
		var sq: float = 1.0 if sin(phase) >= 0.0 else -1.0
		var env: float = clampf(1.0 - t_norm, 0.0, 1.0)
		var s16: int = clampi(roundi(sq * env * 12000.0), -32767, 32767)
		var u16: int = s16 & 0xFFFF
		pcm[i * 2] = u16 & 0xFF
		pcm[i * 2 + 1] = (u16 >> 8) & 0xFF
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = pcm
	_sfx_cache[kind] = wav
	return wav
