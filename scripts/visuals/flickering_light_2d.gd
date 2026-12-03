# res://scripts/visuals/flickering_light_2d.gd
class_name FlickeringLight2D
extends Node2D

const RADIAL_TEX_SIZE: int = 128

static var _cached_radial_texture: ImageTexture = null
static var _cached_ember_texture: ImageTexture = null

@export var light_color: Color = Color(1.0, 0.65, 0.25, 1.0)
@export_range(0.0, 4.0, 0.05) var base_energy: float = 1.0
@export_range(0.05, 8.0, 0.05) var base_scale: float = 1.6
@export_range(0.0, 1.0, 0.01) var energy_amplitude: float = 0.12
@export_range(0.0, 1.0, 0.01) var scale_amplitude: float = 0.05
@export_range(0.1, 16.0, 0.1) var flicker_speed: float = 4.2
@export var phase_offset: float = 0.0

@export_group("Halo")
@export_range(0.0, 1.0, 0.01) var halo_alpha: float = 0.20
@export_range(0.1, 4.0, 0.05) var halo_scale_multiplier: float = 0.85
@export var halo_z_index: int = 20

@export_group("Embers")
@export var enable_embers: bool = false
@export_range(1, 32, 1) var ember_amount: int = 6
@export_range(2.0, 48.0, 1.0) var ember_emission_radius: float = 10.0

var _point_light: PointLight2D = null
var _halo_sprite: Sprite2D = null
var _embers: CPUParticles2D = null
var _elapsed: float = 0.0

func _ready() -> void:
	_setup_point_light()
	_setup_halo_sprite()
	if enable_embers:
		_setup_embers()

func _process(delta: float) -> void:
	_elapsed += delta
	var wave: float = (
		sin(_elapsed * flicker_speed + phase_offset) * 0.65
		+ sin(_elapsed * (flicker_speed * 2.37) + phase_offset * 1.73) * 0.35
	)
	if _point_light != null:
		_point_light.energy = maxf(0.0, base_energy + wave * energy_amplitude)
		_point_light.texture_scale = maxf(0.05, base_scale + wave * scale_amplitude)
	if _halo_sprite != null:
		var halo_scale: float = maxf(0.05, (base_scale + wave * scale_amplitude) * halo_scale_multiplier)
		_halo_sprite.scale = Vector2(halo_scale, halo_scale)
		var alpha_mod: float = clampf(halo_alpha * (1.0 + wave * 0.18), 0.0, 1.0)
		_halo_sprite.modulate = Color(light_color.r, light_color.g, light_color.b, alpha_mod)

static func _get_radial_texture() -> ImageTexture:
	if _cached_radial_texture != null:
		return _cached_radial_texture
	var img: Image = Image.create(RADIAL_TEX_SIZE, RADIAL_TEX_SIZE, false, Image.FORMAT_RGBA8)
	var center: float = float(RADIAL_TEX_SIZE) * 0.5
	var inv_radius: float = 1.0 / center
	for py: int in range(RADIAL_TEX_SIZE):
		var dy: float = (float(py) + 0.5 - center) * inv_radius
		var dy2: float = dy * dy
		for px: int in range(RADIAL_TEX_SIZE):
			var dx: float = (float(px) + 0.5 - center) * inv_radius
			var dist: float = sqrt(dx * dx + dy2)
			var t: float = clampf(1.0 - dist, 0.0, 1.0)
			var falloff: float = t * t
			img.set_pixel(px, py, Color(1.0, 1.0, 1.0, falloff))
	_cached_radial_texture = ImageTexture.create_from_image(img)
	return _cached_radial_texture

static func _get_ember_texture() -> ImageTexture:
	if _cached_ember_texture != null:
		return _cached_ember_texture
	var img: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	img.set_pixel(0, 0, Color(1.0, 1.0, 1.0, 1.0))
	_cached_ember_texture = ImageTexture.create_from_image(img)
	return _cached_ember_texture

func _setup_point_light() -> void:
	_point_light = PointLight2D.new()
	_point_light.name = "PointLight2D"
	_point_light.texture = _get_radial_texture()
	_point_light.color = light_color
	_point_light.energy = base_energy
	_point_light.texture_scale = base_scale
	_point_light.blend_mode = Light2D.BLEND_MODE_ADD
	add_child(_point_light)

func _setup_halo_sprite() -> void:
	if halo_alpha <= 0.0:
		return
	var halo_mat: CanvasItemMaterial = CanvasItemMaterial.new()
	halo_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	halo_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	
	_halo_sprite = Sprite2D.new()
	_halo_sprite.name = "HaloSprite"
	_halo_sprite.texture = _get_radial_texture()
	_halo_sprite.material = halo_mat
	_halo_sprite.modulate = Color(light_color.r, light_color.g, light_color.b, clampf(halo_alpha, 0.0, 1.0))
	var initial_scale: float = maxf(0.05, base_scale * halo_scale_multiplier)
	_halo_sprite.scale = Vector2(initial_scale, initial_scale)
	_halo_sprite.z_index = halo_z_index
	add_child(_halo_sprite)

func _setup_embers() -> void:
	var ember_mat: CanvasItemMaterial = CanvasItemMaterial.new()
	ember_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	ember_mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	
	var ramp: Gradient = Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.90, 0.45, 0.95),
		Color(1.0, 0.55, 0.16, 0.80),
		Color(0.95, 0.25, 0.05, 0.0)
	])
	
	_embers = CPUParticles2D.new()
	_embers.name = "EmberParticles"
	_embers.texture = _get_ember_texture()
	_embers.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_embers.material = ember_mat
	_embers.z_index = halo_z_index + 1
	_embers.amount = ember_amount
	_embers.lifetime = 1.6
	_embers.randomness = 0.45
	_embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	_embers.emission_sphere_radius = ember_emission_radius
	_embers.direction = Vector2(0.0, -1.0)
	_embers.spread = 26.0
	_embers.gravity = Vector2(0.0, -6.0)
	_embers.initial_velocity_min = 10.0
	_embers.initial_velocity_max = 22.0
	_embers.scale_amount_min = 1.0
	_embers.scale_amount_max = 2.0
	_embers.color_ramp = ramp
	_embers.emitting = true
	add_child(_embers)
