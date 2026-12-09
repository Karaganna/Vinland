# res://scripts/ui/prologue_objective_hud.gd
class_name PrologueObjectiveHud
extends CanvasLayer

const PrologueQuestStateClass = preload("res://scripts/progression/prologue_quest_state.gd")

var _banner_panel: PanelContainer = null
var _objective_lbl: Label = null
var _toast_panel: PanelContainer = null
var _toast_lbl: Label = null
var _toast_tween: Tween = null
var _complete_layer: CanvasLayer = null
var _is_hud_hidden: bool = false

func _ready() -> void:
	layer = 16
	_build_objective_banner()
	_build_toast_banner()
	if GameManager != null and GameManager.prologue_state != null:
		if not GameManager.prologue_state.stage_changed.is_connected(_on_stage_changed):
			GameManager.prologue_state.stage_changed.connect(_on_stage_changed)
	refresh_objective()

func _exit_tree() -> void:
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = null
	if GameManager != null and GameManager.prologue_state != null:
		if GameManager.prologue_state.stage_changed.is_connected(_on_stage_changed):
			GameManager.prologue_state.stage_changed.disconnect(_on_stage_changed)

func _on_stage_changed(_new_stage: int) -> void:
	refresh_objective()

## Принудительно скрывает/показывает плашку цели (на время инвентаря, QTE и катсцен)
func set_hud_hidden(hidden: bool) -> void:
	_is_hud_hidden = hidden
	refresh_objective()

## Обновляет текст текущей задачи пролога
func refresh_objective() -> void:
	if not is_instance_valid(_banner_panel) or not is_instance_valid(_objective_lbl):
		return
	if GameManager == null or GameManager.prologue_state == null:
		_banner_panel.visible = false
		return
	var active: bool = GameManager.prologue_state.is_prologue_active()
	_banner_panel.visible = active and not _is_hud_hidden
	if active:
		_objective_lbl.text = "✦ " + GameManager.prologue_state.get_current_objective_text()

## Показывает короткое уведомление о полученном предмете или прогрессе пролога
func show_toast(message: String, duration: float = 2.4) -> void:
	if not is_instance_valid(_toast_panel) or not is_instance_valid(_toast_lbl):
		return
	var clean_msg: String = message.strip_edges()
	if clean_msg.is_empty():
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_lbl.text = clean_msg
	_toast_panel.modulate.a = 1.0
	_toast_panel.visible = true
	_toast_tween = create_tween()
	_toast_tween.tween_interval(maxf(0.5, duration))
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.35)
	_toast_tween.tween_callback(func() -> void:
		if is_instance_valid(_toast_panel):
			_toast_panel.visible = false
	)

## Плавный выход экрана из чёрного затемнения (для утреннего пробуждения)
func play_fade_from_black(duration: float = 0.90) -> void:
	if not is_inside_tree():
		return
	var fade_layer: CanvasLayer = CanvasLayer.new()
	fade_layer.name = "PrologueFadeInLayer"
	fade_layer.layer = 40
	add_child(fade_layer)
	
	var fade_rect: ColorRect = ColorRect.new()
	fade_rect.position = Vector2.ZERO
	fade_rect.size = Vector2(640.0, 360.0)
	fade_rect.color = Color(0.02, 0.03, 0.05, 1.0)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_layer.add_child(fade_rect)
	
	var tw: Tween = fade_layer.create_tween()
	tw.tween_property(fade_rect, "color:a", 0.0, maxf(0.15, duration)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished
	if is_instance_valid(fade_layer):
		fade_layer.queue_free()

## Показывает финальный экран завершения Пролога с двумя кнопками выбора
func show_prologue_complete_screen(on_continue: Callable, on_replay: Callable) -> void:
	if is_instance_valid(_complete_layer):
		_complete_layer.queue_free()
	
	_complete_layer = CanvasLayer.new()
	_complete_layer.name = "PrologueCompleteLayer"
	_complete_layer.layer = 38
	add_child(_complete_layer)
	
	var backdrop: ColorRect = ColorRect.new()
	backdrop.position = Vector2.ZERO
	backdrop.size = Vector2(640.0, 360.0)
	backdrop.color = Color(0.02, 0.03, 0.06, 0.82)
	_complete_layer.add_child(backdrop)
	
	var panel: PanelContainer = PanelContainer.new()
	panel.position = Vector2(120.0, 74.0)
	panel.size = Vector2(400.0, 212.0)
	panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		panel.theme = px_theme
	_complete_layer.add_child(panel)
	
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	
	var title_lbl: Label = Label.new()
	title_lbl.text = "ПРОЛОГ ЗАВЕРШЁН"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 12)
	title_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	title_lbl.add_theme_constant_override("outline_size", 1)
	title_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(title_lbl)
	
	var subtitle_lbl: Label = Label.new()
	subtitle_lbl.text = "«Дерево и железо Сигтуны»"
	subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_lbl.add_theme_font_size_override("font_size", 9)
	subtitle_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_RUNE_CYAN)
	subtitle_lbl.add_theme_constant_override("outline_size", 1)
	subtitle_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(subtitle_lbl)
	
	var body_lbl: Label = Label.new()
	body_lbl.text = "Флот Сигтуны вышел в открытое море, но внезапный шторм разметал корабли в тумане. Впереди — Глава 1 и незнакомый берег."
	body_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_lbl.custom_minimum_size = Vector2(360.0, 58.0)
	body_lbl.add_theme_font_size_override("font_size", 9)
	body_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_PRIMARY)
	body_lbl.add_theme_constant_override("outline_size", 1)
	body_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	vbox.add_child(body_lbl)
	
	var continue_btn: Button = Button.new()
	continue_btn.text = "Продолжить в свободном режиме"
	continue_btn.custom_minimum_size = Vector2(320.0, 24.0)
	continue_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	continue_btn.add_theme_font_size_override("font_size", 9)
	InventoryVisualFactory.style_iron_button(continue_btn, true)
	continue_btn.pressed.connect(func() -> void:
		if is_instance_valid(_complete_layer):
			_complete_layer.queue_free()
			_complete_layer = null
		if on_continue.is_valid():
			on_continue.call()
	)
	vbox.add_child(continue_btn)
	
	var replay_btn: Button = Button.new()
	replay_btn.text = "Пройти пролог заново"
	replay_btn.custom_minimum_size = Vector2(320.0, 24.0)
	replay_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	replay_btn.add_theme_font_size_override("font_size", 9)
	InventoryVisualFactory.style_iron_button(replay_btn, false)
	replay_btn.pressed.connect(func() -> void:
		if is_instance_valid(_complete_layer):
			_complete_layer.queue_free()
			_complete_layer = null
		if on_replay.is_valid():
			on_replay.call()
	)
	vbox.add_child(replay_btn)
	
	if continue_btn.is_inside_tree():
		continue_btn.call_deferred("grab_focus")

func _build_objective_banner() -> void:
	_banner_panel = PanelContainer.new()
	_banner_panel.name = "PrologueObjectiveBanner"
	_banner_panel.position = Vector2(142.0, 6.0)
	_banner_panel.size = Vector2(356.0, 22.0)
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_banner_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_header_metal_style())
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		_banner_panel.theme = px_theme
	add_child(_banner_panel)
	
	_objective_lbl = Label.new()
	_objective_lbl.name = "ObjectiveLabel"
	_objective_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_objective_lbl.clip_text = true
	_objective_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_objective_lbl.add_theme_font_size_override("font_size", 8)
	_objective_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	_objective_lbl.add_theme_constant_override("outline_size", 1)
	_objective_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	_banner_panel.add_child(_objective_lbl)

func _build_toast_banner() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.name = "PrologueToastBanner"
	_toast_panel.position = Vector2(160.0, 32.0)
	_toast_panel.size = Vector2(320.0, 22.0)
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_toast_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		_toast_panel.theme = px_theme
	add_child(_toast_panel)
	
	_toast_lbl = Label.new()
	_toast_lbl.name = "ToastLabel"
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_lbl.clip_text = true
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_lbl.add_theme_font_size_override("font_size", 8)
	_toast_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_PRIMARY)
	_toast_lbl.add_theme_constant_override("outline_size", 1)
	_toast_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	_toast_panel.add_child(_toast_lbl)
