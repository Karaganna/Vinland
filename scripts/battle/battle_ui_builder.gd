# res://scripts/battle/battle_ui_builder.gd
class_name BattleUIBuilder
extends RefCounted

## Процедурный сборщик боевого UI (3-й вариант) под базовый Viewport 640x360:
## - Верхняя скандинавская полоса лога (y = 2..24)
## - Боевая арена (y = 26..274): слева 4 спрайта отряда, справа враг с HP/частями/статусами
## - Нижняя панель отряда (y = 276..358): 4 горизонтальные карточки с портретами и подъёмом активного бойца
## - Всплывающее меню из 5 действий над активной карточкой, центральное подменю и панель QTE

const MAX_PARTY_CARDS: int = 4
const VIEWPORT_W: float = 640.0
const VIEWPORT_H: float = 360.0
const CARD_WIDTH: float = 154.0
const CARD_HEIGHT: float = 74.0
const CARD_GAP: float = 4.0
const CARD_BASE_Y: float = 4.0
const CARD_ACTIVE_LIFT_Y: float = 0.0
const PARTY_STRIP_X: float = 6.0
const PARTY_STRIP_Y: float = 276.0
const FOOT_SHADOW_W: int = 44
const FOOT_SHADOW_H: int = 14
const ENEMY_SHADOW_W: int = 112
const ENEMY_SHADOW_H: int = 22
const ACTIVE_ARROW_W: int = 10
const ACTIVE_ARROW_H: int = 8
const ARENA_BG_PATH: String = "res://assets/battle/backgrounds/winter_forest.png"

static var _shadow_tex_cache: Dictionary = {}

const ARENA_PARTY_POSITIONS: Array[Vector2] = [
	Vector2(182.0, 128.0),
	Vector2(204.0, 174.0),
	Vector2(114.0, 134.0),
	Vector2(134.0, 180.0)
]

static func build_sandbox_ui(root: Control) -> Dictionary:
	if root == null:
		return {}
	
	root.position = Vector2.ZERO
	root.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	root.custom_minimum_size = Vector2(VIEWPORT_W, VIEWPORT_H)
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var px_theme: Theme = InventoryVisualFactory.get_inventory_theme()
	if px_theme != null:
		root.theme = px_theme
	
	# 1. Общий фон экрана
	var bg: ColorRect = ColorRect.new()
	bg.name = "ArenaBackground"
	bg.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	bg.color = Color(0.05, 0.06, 0.10, 1.0)
	root.add_child(bg)
	
	# 2. Верхняя полоса лога и статуса хода (y = 2..24)
	var top_log_panel: PanelContainer = PanelContainer.new()
	top_log_panel.name = "TopLogPanel"
	top_log_panel.position = Vector2(4.0, 2.0)
	top_log_panel.size = Vector2(632.0, 22.0)
	top_log_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	top_log_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_header_metal_style())
	root.add_child(top_log_panel)
	
	var log_lbl: RichTextLabel = RichTextLabel.new()
	log_lbl.name = "CombatLogLabel"
	log_lbl.bbcode_enabled = true
	log_lbl.scroll_active = false
	log_lbl.fit_content = false
	log_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_lbl.add_theme_font_size_override("normal_font_size", 9)
	log_lbl.add_theme_font_size_override("bold_font_size", 9)
	log_lbl.add_theme_color_override("default_color", InventoryVisualFactory.TEXT_PRIMARY)
	log_lbl.add_theme_constant_override("outline_size", 1)
	log_lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)
	top_log_panel.add_child(log_lbl)
	
	# 3. Боевая арена (y = 26..274, высота 248 px) внутри отдельного контейнера для тряски
	var arena_container: Control = Control.new()
	arena_container.name = "ArenaContainer"
	arena_container.position = Vector2.ZERO
	arena_container.size = Vector2(VIEWPORT_W, 276.0)
	arena_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(arena_container)
	
	var arena_sky: ColorRect = ColorRect.new()
	arena_sky.name = "ArenaFloor"
	arena_sky.position = Vector2(4.0, 26.0)
	arena_sky.size = Vector2(632.0, 248.0)
	arena_sky.color = Color(0.07, 0.09, 0.15, 1.0)
	arena_container.add_child(arena_sky)
	
	var arena_bg_tex: Texture2D = load_texture_safe(ARENA_BG_PATH)
	var arena_bg_rect: TextureRect = TextureRect.new()
	arena_bg_rect.name = "ArenaBackgroundRect"
	arena_bg_rect.position = Vector2(4.0, 26.0)
	arena_bg_rect.size = Vector2(632.0, 248.0)
	arena_bg_rect.clip_contents = true
	arena_bg_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	arena_bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	arena_bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	arena_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_bg_rect.texture = arena_bg_tex
	arena_bg_rect.visible = arena_bg_tex != null
	arena_container.add_child(arena_bg_rect)
	
	var arena_dim_overlay: ColorRect = ColorRect.new()
	arena_dim_overlay.name = "ArenaDimOverlay"
	arena_dim_overlay.position = Vector2(4.0, 26.0)
	arena_dim_overlay.size = Vector2(632.0, 248.0)
	arena_dim_overlay.color = Color(0.05, 0.08, 0.14, 0.22)
	arena_dim_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_dim_overlay.visible = arena_bg_tex != null
	arena_container.add_child(arena_dim_overlay)
	
	var arena_horizon: ColorRect = ColorRect.new()
	arena_horizon.name = "ArenaHorizon"
	arena_horizon.position = Vector2(6.0, 140.0)
	arena_horizon.size = Vector2(628.0, 132.0)
	arena_horizon.color = Color(0.11, 0.13, 0.20, 1.0)
	arena_horizon.visible = arena_bg_tex == null
	arena_container.add_child(arena_horizon)
	
	var arena_ground: ColorRect = ColorRect.new()
	arena_ground.name = "ArenaGroundBand"
	arena_ground.position = Vector2(6.0, 214.0)
	arena_ground.size = Vector2(628.0, 58.0)
	arena_ground.color = Color(0.14, 0.16, 0.23, 0.85)
	arena_ground.visible = arena_bg_tex == null
	arena_container.add_child(arena_ground)
	
	var arena_outer_border: ReferenceRect = ReferenceRect.new()
	arena_outer_border.name = "ArenaOuterOutline"
	arena_outer_border.position = Vector2(3.0, 25.0)
	arena_outer_border.size = Vector2(634.0, 250.0)
	arena_outer_border.border_color = InventoryVisualFactory.OUTLINE_DARK
	arena_outer_border.border_width = 1.0
	arena_outer_border.editor_only = false
	arena_container.add_child(arena_outer_border)
	
	var arena_border: ReferenceRect = ReferenceRect.new()
	arena_border.name = "ArenaBorder"
	arena_border.position = Vector2(4.0, 26.0)
	arena_border.size = Vector2(632.0, 248.0)
	arena_border.border_color = InventoryVisualFactory.IRON_MID
	arena_border.border_width = 2.0
	arena_border.editor_only = false
	arena_container.add_child(arena_border)
	
	var arena_inner_highlight: ReferenceRect = ReferenceRect.new()
	arena_inner_highlight.name = "ArenaInnerHighlight"
	arena_inner_highlight.position = Vector2(6.0, 28.0)
	arena_inner_highlight.size = Vector2(628.0, 244.0)
	arena_inner_highlight.border_color = Color(
		InventoryVisualFactory.IRON_HIGHLIGHT.r,
		InventoryVisualFactory.IRON_HIGHLIGHT.g,
		InventoryVisualFactory.IRON_HIGHLIGHT.b,
		0.45
	)
	arena_inner_highlight.border_width = 1.0
	arena_inner_highlight.editor_only = false
	arena_container.add_child(arena_inner_highlight)
	
	# 3a. Левая зона арены: 4 спрайта бойцов отряда
	var party_arena_root: Control = Control.new()
	party_arena_root.name = "PartyArenaFormation"
	party_arena_root.position = Vector2.ZERO
	party_arena_root.size = Vector2(276.0, 274.0)
	party_arena_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_container.add_child(party_arena_root)
	
	var party_arena_slots: Array[Dictionary] = []
	for idx: int in range(MAX_PARTY_CARDS):
		var slot_pos: Vector2 = ARENA_PARTY_POSITIONS[idx]
		var arena_slot: Dictionary = _create_arena_fighter_slot(idx, slot_pos)
		party_arena_root.add_child(arena_slot["root"] as Control)
		party_arena_slots.append(arena_slot)
	
	# 3b. Правая зона арены: телеграф, имя + HP врага, части тела, статусы и спрайт врага
	var telegraph_banner: Label = _create_label(
		"TelegraphBanner",
		Vector2(320.0, 28.0),
		Vector2(296.0, 16.0),
		"",
		8,
		HORIZONTAL_ALIGNMENT_RIGHT
	)
	telegraph_banner.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	telegraph_banner.modulate = Color(1.0, 0.52, 0.24, 1.0)
	_apply_pixel_outline(telegraph_banner, 1)
	telegraph_banner.visible = false
	arena_container.add_child(telegraph_banner)
	
	var enemy_header: PanelContainer = PanelContainer.new()
	enemy_header.name = "EnemyHeaderPanel"
	enemy_header.position = Vector2(376.0, 44.0)
	enemy_header.size = Vector2(184.0, 34.0)
	enemy_header.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	enemy_header.add_theme_stylebox_override("panel", InventoryVisualFactory.get_header_metal_style())
	arena_container.add_child(enemy_header)
	
	var enemy_header_vbox: VBoxContainer = VBoxContainer.new()
	enemy_header_vbox.add_theme_constant_override("separation", 2)
	enemy_header.add_child(enemy_header_vbox)
	
	var enemy_name_lbl: Label = Label.new()
	enemy_name_lbl.name = "EnemyNameLabel"
	enemy_name_lbl.text = "Противник"
	enemy_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	enemy_name_lbl.clip_text = true
	enemy_name_lbl.add_theme_font_size_override("font_size", 9)
	enemy_name_lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_GOLD)
	_apply_pixel_outline(enemy_name_lbl, 1)
	enemy_header_vbox.add_child(enemy_name_lbl)
	
	var enemy_hp_pair: Dictionary = _create_labeled_overlay_bar(
		"EnemyHP",
		"HP",
		11.0,
		InventoryVisualFactory.BAR_HP,
		InventoryVisualFactory.TEXT_GOLD,
		8,
		true
	)
	enemy_header_vbox.add_child(enemy_hp_pair["row"] as Control)
	var enemy_hp_bar: ProgressBar = enemy_hp_pair["bar"] as ProgressBar
	var enemy_hp_trail_bar: ProgressBar = enemy_hp_pair["trail_bar"] as ProgressBar
	var enemy_hp_lbl: Label = enemy_hp_pair["label"] as Label
	
	var enemy_shadow: TextureRect = TextureRect.new()
	enemy_shadow.name = "EnemyShadowRect"
	enemy_shadow.position = Vector2(412.0, 222.0)
	enemy_shadow.size = Vector2(float(ENEMY_SHADOW_W), float(ENEMY_SHADOW_H))
	enemy_shadow.texture = get_enemy_foot_shadow_texture()
	enemy_shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	enemy_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	enemy_shadow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	enemy_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_container.add_child(enemy_shadow)
	
	var enemy_visual: TextureRect = TextureRect.new()
	enemy_visual.name = "EnemyVisualRect"
	enemy_visual.position = Vector2(398.0, 104.0)
	enemy_visual.size = Vector2(140.0, 132.0)
	enemy_visual.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	enemy_visual.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	enemy_visual.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	enemy_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_container.add_child(enemy_visual)
	
	var enemy_fallback: ColorRect = ColorRect.new()
	enemy_fallback.name = "EnemyFallbackRect"
	enemy_fallback.position = Vector2(28.0, 16.0)
	enemy_fallback.size = Vector2(84.0, 100.0)
	enemy_fallback.color = Color(0.75, 0.20, 0.16, 1.0)
	enemy_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_fallback.visible = false
	enemy_visual.add_child(enemy_fallback)
	
	var enemy_frame: ReferenceRect = ReferenceRect.new()
	enemy_frame.name = "EnemyVisualFrame"
	enemy_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	enemy_frame.border_color = InventoryVisualFactory.IRON_HIGHLIGHT
	enemy_frame.border_width = 1.0
	enemy_frame.editor_only = false
	enemy_fallback.add_child(enemy_frame)
	
	var enemy_info_vbox: VBoxContainer = VBoxContainer.new()
	enemy_info_vbox.name = "EnemyInfoVBox"
	enemy_info_vbox.position = Vector2(278.0, 104.0)
	enemy_info_vbox.size = Vector2(116.0, 116.0)
	enemy_info_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_info_vbox.add_theme_constant_override("separation", 3)
	arena_container.add_child(enemy_info_vbox)
	
	var enemy_parts_lbl: Label = Label.new()
	enemy_parts_lbl.name = "EnemyPartsLabel"
	enemy_parts_lbl.text = ""
	enemy_parts_lbl.visible = false
	enemy_parts_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	enemy_parts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	enemy_parts_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_parts_lbl.add_theme_font_size_override("font_size", 8)
	_apply_pixel_outline(enemy_parts_lbl, 1)
	enemy_parts_lbl.modulate = Color(0.96, 0.90, 0.72, 1.0)
	enemy_info_vbox.add_child(enemy_parts_lbl)
	
	var enemy_statuses_lbl: Label = Label.new()
	enemy_statuses_lbl.name = "EnemyStatusesLabel"
	enemy_statuses_lbl.text = ""
	enemy_statuses_lbl.visible = false
	enemy_statuses_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	enemy_statuses_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	enemy_statuses_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_statuses_lbl.add_theme_font_size_override("font_size", 8)
	_apply_pixel_outline(enemy_statuses_lbl, 1)
	enemy_statuses_lbl.modulate = Color(1.0, 0.78, 0.70, 1.0)
	enemy_info_vbox.add_child(enemy_statuses_lbl)
	
	# 4. Нижняя панель отряда: 4 карточки в один горизонтальный ряд (640 px)
	var party_strip: Control = Control.new()
	party_strip.name = "BottomPartyStrip"
	party_strip.position = Vector2(PARTY_STRIP_X, PARTY_STRIP_Y)
	party_strip.size = Vector2(628.0, 82.0)
	root.add_child(party_strip)
	
	var party_cards: Array[Dictionary] = []
	for idx: int in range(MAX_PARTY_CARDS):
		var card_x: float = float(idx) * (CARD_WIDTH + CARD_GAP)
		var card_dict: Dictionary = _create_party_member_card(idx, card_x)
		party_strip.add_child(card_dict["panel"] as PanelContainer)
		party_cards.append(card_dict)
	
	# 5. Всплывающее вертикальное меню команд (5 действий) над активной карточкой
	var action_menu_panel: PanelContainer = PanelContainer.new()
	action_menu_panel.name = "ActionMenuContainer"
	action_menu_panel.position = Vector2(14.0, 146.0)
	action_menu_panel.size = Vector2(128.0, 126.0)
	action_menu_panel.z_index = 20
	action_menu_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	action_menu_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	root.add_child(action_menu_panel)
	
	var action_menu_vbox: VBoxContainer = VBoxContainer.new()
	action_menu_vbox.name = "ActionMenuVBox"
	action_menu_vbox.add_theme_constant_override("separation", 2)
	action_menu_panel.add_child(action_menu_vbox)
	
	var attack_btn: Button = _create_menu_button("AttackButton", "⚔ Атака", false)
	var skill_btn: Button = _create_menu_button("SkillButton", "✦ Умения", false)
	var block_btn: Button = _create_menu_button("BlockButton", "🛡 Блок", false)
	var item_btn: Button = _create_menu_button("ItemButton", "🎒 Предмет", false)
	var ultimate_btn: Button = _create_menu_button("UltimateButton", "★ Ульта", true)
	action_menu_vbox.add_child(attack_btn)
	action_menu_vbox.add_child(skill_btn)
	action_menu_vbox.add_child(block_btn)
	action_menu_vbox.add_child(item_btn)
	action_menu_vbox.add_child(ultimate_btn)
	
	# 6. Центральное всплывающее подменю (умения, предметы, цели/части тела, финал боя)
	var sub_menu_panel: PanelContainer = PanelContainer.new()
	sub_menu_panel.name = "SubMenuPanel"
	sub_menu_panel.position = Vector2(182.0, 134.0)
	sub_menu_panel.size = Vector2(276.0, 136.0)
	sub_menu_panel.z_index = 25
	sub_menu_panel.visible = false
	sub_menu_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sub_menu_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	root.add_child(sub_menu_panel)
	
	var sub_scroll: ScrollContainer = ScrollContainer.new()
	sub_scroll.name = "SubMenuScroll"
	sub_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sub_scroll.visible = false
	sub_menu_panel.add_child(sub_scroll)
	
	var sub_menu: VBoxContainer = VBoxContainer.new()
	sub_menu.name = "SubMenuContainer"
	sub_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_menu.add_theme_constant_override("separation", 3)
	sub_menu.visible = false
	sub_scroll.add_child(sub_menu)
	
	# 7. Панель QTE поверх нижней части арены (активна только во время QTE)
	var qte_panel: PanelContainer = PanelContainer.new()
	qte_panel.name = "QTEBackdropPanel"
	qte_panel.position = Vector2(104.0, 150.0)
	qte_panel.size = Vector2(432.0, 118.0)
	qte_panel.z_index = 30
	qte_panel.visible = false
	qte_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	qte_panel.add_theme_stylebox_override("panel", InventoryVisualFactory.get_panel_wood_iron_style())
	root.add_child(qte_panel)
	
	var qte_slot: Control = Control.new()
	qte_slot.name = "QTESlotContainer"
	qte_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qte_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	qte_slot.visible = false
	qte_panel.add_child(qte_slot)
	
	# 8. Слой всплывающих цифр урона, критов, лечения и статусов поверх всего UI
	var floating_layer: Control = Control.new()
	floating_layer.name = "FloatingTextLayer"
	floating_layer.position = Vector2.ZERO
	floating_layer.size = Vector2(VIEWPORT_W, VIEWPORT_H)
	floating_layer.z_index = 40
	floating_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	floating_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(floating_layer)
	
	var first_card: Dictionary = party_cards[0]
	return {
		"attack_button": attack_btn,
		"skill_button": skill_btn,
		"block_button": block_btn,
		"item_button": item_btn,
		"ultimate_button": ultimate_btn,
		"action_menu_container": action_menu_panel,
		"sub_menu_panel": sub_menu_panel,
		"sub_menu_scroll": sub_scroll,
		"sub_menu_container": sub_menu,
		"qte_backdrop_panel": qte_panel,
		"qte_slot_container": qte_slot,
		"arena_container": arena_container,
		"floating_text_layer": floating_layer,
		"party_cards": party_cards,
		"party_arena_slots": party_arena_slots,
		"player_name_label": first_card["name_label"],
		"player_hp_bar": first_card["hp_bar"],
		"player_hp_trail_bar": first_card["hp_trail_bar"],
		"player_hp_label": first_card["hp_label"],
		"working_resource_bar": first_card["res_bar"],
		"working_resource_value_label": first_card["res_label"],
		"tension_bar": first_card["tension_bar"],
		"tension_value_label": first_card["tension_label"],
		"player_statuses_label": first_card["status_label"],
		"enemy_name_label": enemy_name_lbl,
		"enemy_hp_bar": enemy_hp_bar,
		"enemy_hp_trail_bar": enemy_hp_trail_bar,
		"enemy_hp_label": enemy_hp_lbl,
		"enemy_parts_label": enemy_parts_lbl,
		"enemy_statuses_label": enemy_statuses_lbl,
		"arena_background_rect": arena_bg_rect,
		"arena_dim_overlay": arena_dim_overlay,
		"arena_horizon": arena_horizon,
		"arena_ground": arena_ground,
		"enemy_shadow_rect": enemy_shadow,
		"enemy_visual_rect": enemy_visual,
		"enemy_fallback_rect": enemy_fallback,
		"telegraph_banner_label": telegraph_banner,
		"combat_log_label": log_lbl
	}

static func load_texture_safe(res_path: String) -> Texture2D:
	if res_path.is_empty():
		return null
	if ResourceLoader.exists(res_path):
		var loaded: Texture2D = load(res_path) as Texture2D
		if loaded != null:
			return loaded
	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var img: Image = Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null

static func get_enemy_foot_shadow_texture() -> ImageTexture:
	if _shadow_tex_cache.has("enemy_normal"):
		return _shadow_tex_cache["enemy_normal"] as ImageTexture
	var img: Image = Image.create(ENEMY_SHADOW_W, ENEMY_SHADOW_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var cx: float = float(ENEMY_SHADOW_W) * 0.5
	var cy: float = float(ENEMY_SHADOW_H) * 0.5
	var rx: float = cx - 3.0
	var ry: float = cy - 2.0
	for py: int in range(ENEMY_SHADOW_H):
		var dy: float = (float(py) + 0.5 - cy) / ry
		var dy2: float = dy * dy
		for px: int in range(ENEMY_SHADOW_W):
			var dx: float = (float(px) + 0.5 - cx) / rx
			var dist: float = sqrt(dx * dx + dy2)
			if dist > 1.0:
				continue
			var alpha: float = 0.0
			if dist <= 0.56:
				alpha = 0.56
			elif dist <= 0.78:
				alpha = 0.36
			else:
				alpha = 0.16
			img.set_pixel(px, py, Color(0.03, 0.05, 0.11, alpha))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_shadow_tex_cache["enemy_normal"] = tex
	return tex

static func get_foot_shadow_texture(variant: String) -> ImageTexture:
	if _shadow_tex_cache.has(variant):
		return _shadow_tex_cache[variant] as ImageTexture
	var img: Image = Image.create(FOOT_SHADOW_W, FOOT_SHADOW_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var cx: float = float(FOOT_SHADOW_W) * 0.5
	var cy: float = float(FOOT_SHADOW_H) * 0.5
	var rx: float = cx - 2.0
	var ry: float = cy - 1.5
	var is_active: bool = variant == "active"
	var is_resonance: bool = variant == "resonance"
	for py: int in range(FOOT_SHADOW_H):
		var dy: float = (float(py) + 0.5 - cy) / ry
		var dy2: float = dy * dy
		for px: int in range(FOOT_SHADOW_W):
			var dx: float = (float(px) + 0.5 - cx) / rx
			var dist: float = sqrt(dx * dx + dy2)
			if dist > 1.0:
				continue
			if is_active:
				if dist <= 0.54:
					img.set_pixel(px, py, Color(0.14, 0.10, 0.04, 0.58))
				elif dist <= 0.76:
					var gold_t: float = clampf(1.0 - (dist - 0.54) / 0.22, 0.0, 1.0)
					var col: Color = Color(0.98, 0.78, 0.26, 0.78).lerp(Color(1.0, 0.90, 0.48, 0.92), 1.0 - gold_t)
					img.set_pixel(px, py, col)
				else:
					var rim_t: float = clampf(1.0 - (dist - 0.76) / 0.24, 0.0, 1.0)
					img.set_pixel(px, py, Color(1.0, 0.84, 0.34, 0.55 * rim_t))
			elif is_resonance:
				if dist <= 0.58:
					img.set_pixel(px, py, Color(0.04, 0.09, 0.14, 0.56))
				elif dist <= 0.82:
					img.set_pixel(px, py, Color(0.32, 0.85, 0.92, 0.68))
				else:
					var res_t: float = clampf(1.0 - (dist - 0.82) / 0.18, 0.0, 1.0)
					img.set_pixel(px, py, Color(0.32, 0.85, 0.92, 0.40 * res_t))
			else:
				var alpha: float = 0.0
				if dist <= 0.56:
					alpha = 0.56
				elif dist <= 0.78:
					alpha = 0.38
				else:
					alpha = 0.18
				img.set_pixel(px, py, Color(0.03, 0.05, 0.11, alpha))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_shadow_tex_cache[variant] = tex
	return tex

static func get_active_arrow_texture() -> ImageTexture:
	if _shadow_tex_cache.has("active_arrow"):
		return _shadow_tex_cache["active_arrow"] as ImageTexture
	var img: Image = Image.create(ACTIVE_ARROW_W, ACTIVE_ARROW_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var rows: Array[String] = [
		"..........",
		".OOOOOOOO.",
		".OHHHHHHO.",
		".OGGGGGGO.",
		"..OGGGGO..",
		"...OGGO...",
		"....OO....",
		".........."
	]
	var outline_col: Color = InventoryVisualFactory.OUTLINE_DARK
	var gold_col: Color = InventoryVisualFactory.GOLD_BRIGHT
	var hi_col: Color = Color("#fff0a8")
	for py: int in range(ACTIVE_ARROW_H):
		var row_str: String = rows[py]
		for px: int in range(ACTIVE_ARROW_W):
			var ch: String = row_str.substr(px, 1)
			if ch == "O":
				img.set_pixel(px, py, outline_col)
			elif ch == "H":
				img.set_pixel(px, py, hi_col)
			elif ch == "G":
				img.set_pixel(px, py, gold_col)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_shadow_tex_cache["active_arrow"] = tex
	return tex

static func _apply_pixel_outline(lbl: Label, outline_size: int = 1) -> void:
	if lbl == null:
		return
	lbl.add_theme_constant_override("outline_size", outline_size)
	lbl.add_theme_color_override("font_outline_color", InventoryVisualFactory.OUTLINE_DARK)

static func _create_arena_fighter_slot(index: int, base_pos: Vector2) -> Dictionary:
	var slot_root: Control = Control.new()
	slot_root.name = "ArenaFighterSlot_%d" % index
	slot_root.position = base_pos
	slot_root.size = Vector2(44.0, 68.0)
	slot_root.z_index = 1 if base_pos.y < 155.0 else 2
	slot_root.mouse_filter = Control.MOUSE_FILTER_STOP
	slot_root.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	
	var shadow: TextureRect = TextureRect.new()
	shadow.name = "ShadowRect"
	shadow.position = Vector2(0.0, 52.0)
	shadow.size = Vector2(float(FOOT_SHADOW_W), float(FOOT_SHADOW_H))
	shadow.texture = get_foot_shadow_texture("normal")
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shadow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot_root.add_child(shadow)
	
	var sprite_rect: TextureRect = TextureRect.new()
	sprite_rect.name = "FighterSpriteRect"
	sprite_rect.position = Vector2.ZERO
	sprite_rect.size = Vector2(44.0, 60.0)
	sprite_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot_root.add_child(sprite_rect)
	
	var active_marker: TextureRect = TextureRect.new()
	active_marker.name = "ActiveMarkerRect"
	active_marker.position = Vector2(17.0, -10.0)
	active_marker.size = Vector2(float(ACTIVE_ARROW_W), float(ACTIVE_ARROW_H))
	active_marker.texture = get_active_arrow_texture()
	active_marker.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	active_marker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	active_marker.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	active_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	active_marker.visible = false
	slot_root.add_child(active_marker)
	
	return {
		"root": slot_root,
		"base_pos": base_pos,
		"shadow": shadow,
		"sprite_rect": sprite_rect,
		"active_marker": active_marker,
		"active_marker_base_y": -10.0
	}

static func _create_party_member_card(index: int, card_x: float) -> Dictionary:
	var card: PanelContainer = PanelContainer.new()
	card.name = "PartyMemberCard_%d" % index
	card.position = Vector2(card_x, CARD_BASE_Y)
	card.size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	card.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.add_theme_stylebox_override("panel", InventoryVisualFactory.get_card_style(false))
	
	var card_hbox: HBoxContainer = HBoxContainer.new()
	card_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_hbox.add_theme_constant_override("separation", 5)
	card.add_child(card_hbox)
	
	# Левая колонка: квадратный портрет 34x34 в кованой рамке + компактная строка статуса
	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	left_vbox.add_theme_constant_override("separation", 2)
	card_hbox.add_child(left_vbox)
	
	var portrait_frame: PanelContainer = PanelContainer.new()
	portrait_frame.name = "PortraitFrame"
	portrait_frame.custom_minimum_size = Vector2(34.0, 34.0)
	portrait_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	portrait_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait_frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_frame.add_theme_stylebox_override("panel", InventoryVisualFactory.get_slot_style("normal"))
	left_vbox.add_child(portrait_frame)
	
	var portrait_rect: TextureRect = TextureRect.new()
	portrait_rect.name = "PortraitRect"
	portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	portrait_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_frame.add_child(portrait_rect)
	
	var status_lbl: Label = Label.new()
	status_lbl.name = "StatusLabel"
	status_lbl.text = ""
	status_lbl.custom_minimum_size = Vector2(34.0, 9.0)
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_lbl.clip_text = true
	status_lbl.visible = false
	status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_lbl.add_theme_font_size_override("font_size", 6)
	status_lbl.add_theme_color_override("font_color", Color(0.78, 0.92, 1.0, 1.0))
	_apply_pixel_outline(status_lbl, 1)
	left_vbox.add_child(status_lbl)
	
	# Правая колонка: имя + 3 аккуратные окантованные шкалы (HP, ресурс, УЛ)
	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_vbox.add_theme_constant_override("separation", 2)
	card_hbox.add_child(right_vbox)
	
	var name_lbl: Label = Label.new()
	name_lbl.name = "NameLabel"
	name_lbl.text = "Боец %d" % (index + 1)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.clip_text = true
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_lbl.add_theme_font_size_override("font_size", 8)
	_apply_pixel_outline(name_lbl, 1)
	right_vbox.add_child(name_lbl)
	
	# 1. Шкала HP (с промежуточным слоем шлейфа урона)
	var hp_pair: Dictionary = _create_labeled_overlay_bar(
		"HP",
		"HP",
		11.0,
		Color(0.22, 0.78, 0.34, 1.0),
		InventoryVisualFactory.TEXT_PRIMARY,
		7,
		true
	)
	right_vbox.add_child(hp_pair["row"] as Control)
	
	# 2. Основной рабочий ресурс (ЭН / МН / ЯР / ХМ)
	var res_pair: Dictionary = _create_labeled_overlay_bar(
		"WorkingRes",
		"ЭН",
		11.0,
		BattleTypes.get_resource_color(BattleTypes.ResourceType.ENERGY),
		InventoryVisualFactory.TEXT_RUNE_CYAN,
		7
	)
	right_vbox.add_child(res_pair["row"] as Control)
	
	# 3. Шкала УЛ / Напряжение
	var tension_pair: Dictionary = _create_labeled_overlay_bar(
		"Tension",
		"УЛ",
		11.0,
		BattleTypes.get_resource_color(BattleTypes.ResourceType.TENSION),
		InventoryVisualFactory.TEXT_GOLD,
		7
	)
	right_vbox.add_child(tension_pair["row"] as Control)
	
	return {
		"panel": card,
		"card_x": card_x,
		"base_y": CARD_BASE_Y,
		"active_y": CARD_ACTIVE_LIFT_Y,
		"portrait_frame": portrait_frame,
		"portrait_rect": portrait_rect,
		"name_label": name_lbl,
		"status_label": status_lbl,
		"hp_bar": hp_pair["bar"],
		"hp_trail_bar": hp_pair["trail_bar"],
		"hp_label": hp_pair["label"],
		"res_tag_label": res_pair["tag_label"],
		"res_bar": res_pair["bar"],
		"res_label": res_pair["label"],
		"tension_bar": tension_pair["bar"],
		"tension_label": tension_pair["label"]
	}

static func _create_labeled_overlay_bar(
	p_prefix: String,
	p_tag_text: String,
	p_bar_height: float,
	fill_col: Color,
	tag_col: Color,
	font_size: int = 7,
	enable_damage_trail: bool = false
) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = p_prefix + "Row"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 3)
	
	var tag_lbl: Label = Label.new()
	tag_lbl.name = p_prefix + "Tag"
	tag_lbl.text = p_tag_text
	tag_lbl.custom_minimum_size = Vector2(18.0, p_bar_height)
	tag_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	tag_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_lbl.add_theme_font_size_override("font_size", 7)
	tag_lbl.add_theme_color_override("font_color", tag_col)
	_apply_pixel_outline(tag_lbl, 1)
	row.add_child(tag_lbl)
	
	var holder: Control = Control.new()
	holder.name = p_prefix + "Holder"
	holder.custom_minimum_size = Vector2(72.0, p_bar_height)
	holder.size = Vector2(72.0, p_bar_height)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(holder)
	
	var trail_bar: ProgressBar = null
	if enable_damage_trail:
		trail_bar = _create_bar(p_prefix + "DamageTrailBar", Vector2.ZERO, Vector2(72.0, p_bar_height), Color("#ffd29d"))
		trail_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		trail_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(trail_bar)
	
	var bar: ProgressBar = _create_bar(p_prefix + "Bar", Vector2.ZERO, Vector2(72.0, p_bar_height), fill_col)
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if enable_damage_trail:
		var empty_bg: StyleBoxEmpty = StyleBoxEmpty.new()
		empty_bg.content_margin_left = 2.0
		empty_bg.content_margin_right = 2.0
		empty_bg.content_margin_top = 2.0
		empty_bg.content_margin_bottom = 2.0
		bar.add_theme_stylebox_override("background", empty_bg)
	holder.add_child(bar)
	
	var lbl: Label = Label.new()
	lbl.name = p_prefix + "Text"
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_PRIMARY)
	_apply_pixel_outline(lbl, 1)
	holder.add_child(lbl)
	
	return {"row": row, "tag_label": tag_lbl, "bar": bar, "trail_bar": trail_bar, "label": lbl}

static func _create_compact_overlay_bar(
	p_prefix: String,
	p_size: Vector2,
	fill_col: Color,
	font_size: int = 8
) -> Dictionary:
	var holder: Control = Control.new()
	holder.name = p_prefix + "Holder"
	holder.custom_minimum_size = p_size
	holder.size = p_size
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	var bar: ProgressBar = _create_bar(p_prefix + "Bar", Vector2.ZERO, p_size, fill_col)
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(bar)
	
	var lbl: Label = Label.new()
	lbl.name = p_prefix + "Text"
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", InventoryVisualFactory.TEXT_PRIMARY)
	_apply_pixel_outline(lbl, 1)
	holder.add_child(lbl)
	
	return {"holder": holder, "bar": bar, "label": lbl}

static func _create_label(
	p_name: String,
	p_pos: Vector2,
	p_size: Vector2,
	p_text: String,
	p_font_size: int,
	p_align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
) -> Label:
	var lbl: Label = Label.new()
	lbl.name = p_name
	lbl.position = p_pos
	lbl.size = p_size
	lbl.text = p_text
	lbl.horizontal_alignment = p_align
	lbl.add_theme_font_size_override("font_size", p_font_size)
	return lbl

static func _create_bar(p_name: String, p_pos: Vector2, p_size: Vector2, fill_color: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.name = p_name
	bar.position = p_pos
	bar.size = p_size
	bar.show_percentage = false
	bar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	bar.add_theme_stylebox_override("background", InventoryVisualFactory.get_bar_frame_style())
	bar.add_theme_stylebox_override("fill", InventoryVisualFactory.get_bar_fill_style(fill_color))
	return bar

static func _create_menu_button(p_name: String, p_text: String, gold_accent: bool) -> Button:
	var btn: Button = Button.new()
	btn.name = p_name
	btn.text = p_text
	btn.custom_minimum_size = Vector2(110.0, 21.0)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", 9)
	InventoryVisualFactory.style_iron_button(btn, gold_accent)
	return btn
