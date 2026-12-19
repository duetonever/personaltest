class_name Prop25D
extends Node2D

## Reusable 2.5D Isometric World Prop Prefab.
## Automatically computes z_index, Pixel Barista V2.0 depth occlusion,
## grounded pixel contact shadow from foot_y, and optional WebGL2-safe additive glow.
## Supports both custom Texture2D sprites and built-in storybook pixel-art presets.

const BRIDGE_VISUAL_ELEV_SCALE: float = 0.25
const DEPTH_OCCLUDE_SHADER: Shader = preload("res://shaders/actor_depth_occlude.gdshader")
const WARM_INK: Color = Color(0.169, 0.114, 0.125, 1.0)

@export var prop_id: String = ""
@export_enum("custom", "stone_lantern", "waterfall_shrine", "crystal_cairn", "maple_boulder")
var prop_preset: String = "stone_lantern"
@export var prop_texture: Texture2D
@export var foot_offset_y: float = 0.0
@export var sort_bias: float = 0.0
@export var enable_shadow: bool = true
@export var shadow_scale: Vector2 = Vector2.ONE
@export var enable_glow: bool = false
@export var glow_color: Color = Color(0.55, 0.92, 1.0, 0.45)
@export var glow_radius: int = 44
@export var glow_offset: Vector2 = Vector2(0.0, -18.0)

var _layers: SceneLayers25D
var _sprite: Sprite2D
var _shadow: Sprite2D
var _glow: Sprite2D
var _pulse_time: float = 0.0


func _ready() -> void:
	_ensure_visual_nodes()
	_sync_depth()


func _process(delta: float) -> void:
	if _glow != null and _glow.visible:
		_pulse_time += delta
		var pulse: float = 0.5 + 0.5 * sin(_pulse_time * 2.8)
		var sc: float = 0.94 + pulse * 0.12
		_glow.scale = Vector2(sc, sc)
		_glow.modulate = Color(1.0, 1.0, 1.0, 0.78 + pulse * 0.22)


func bind_layers(layers: SceneLayers25D, depth_tex: Texture2D) -> void:
	_layers = layers
	_ensure_visual_nodes()
	if _sprite != null:
		var mat := _sprite.material as ShaderMaterial
		if mat != null and depth_tex != null:
			mat.set_shader_parameter("depth_map", depth_tex)
	if _shadow != null:
		var smat := _shadow.material as ShaderMaterial
		if smat != null and depth_tex != null:
			smat.set_shader_parameter("depth_map", depth_tex)
	_sync_depth()


func get_computed_sort_depth() -> float:
	var elev: float = _layers.get_elevation(position) if _layers != null else 0.0
	return position.y + foot_offset_y + elev + sort_bias


func _sync_depth() -> void:
	var elev: float = _layers.get_elevation(position) if _layers != null else 0.0
	var sort_d: float = position.y + foot_offset_y + elev + sort_bias
	var visual_lift: float = -elev * BRIDGE_VISUAL_ELEV_SCALE
	z_index = int(round(sort_d))
	if _sprite != null:
		_sprite.position.y = visual_lift
		var mat := _sprite.material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("actor_depth", sort_d)
			mat.set_shader_parameter("is_player", false)
			mat.set_shader_parameter("depth_v2", true)
	if _shadow != null:
		_shadow.position.y = visual_lift
		var smat := _shadow.material as ShaderMaterial
		if smat != null:
			smat.set_shader_parameter("actor_depth", sort_d)
			smat.set_shader_parameter("is_player", false)
			smat.set_shader_parameter("depth_v2", true)
	if _glow != null:
		_glow.position = glow_offset + Vector2(0.0, visual_lift)


func _ensure_visual_nodes() -> void:
	if _sprite == null:
		_sprite = get_node_or_null("Sprite2D") as Sprite2D
		if _sprite == null:
			_sprite = Sprite2D.new()
			_sprite.name = "Sprite2D"
			add_child(_sprite)
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if _sprite.material == null:
			var mat := ShaderMaterial.new()
			mat.shader = DEPTH_OCCLUDE_SHADER
			mat.set_shader_parameter("scene_size", Vector2(640.0, 360.0))
			mat.set_shader_parameter("is_player", false)
			mat.set_shader_parameter("depth_v2", true)
			_sprite.material = mat
		var tex: Texture2D = prop_texture if prop_texture != null else _build_preset_texture(prop_preset)
		_sprite.texture = tex
		if tex != null:
			_sprite.offset = Vector2(0.0, -float(tex.get_height()) * 0.5 + 2.0)

	if enable_shadow and _shadow == null:
		_shadow = Sprite2D.new()
		_shadow.name = "ContactShadow"
		_shadow.z_index = -1
		_shadow.scale = shadow_scale
		_shadow.texture = _build_contact_shadow_texture()
		var smat := ShaderMaterial.new()
		smat.shader = DEPTH_OCCLUDE_SHADER
		smat.set_shader_parameter("scene_size", Vector2(640.0, 360.0))
		smat.set_shader_parameter("is_player", false)
		smat.set_shader_parameter("depth_v2", true)
		_shadow.material = smat
		add_child(_shadow)
		move_child(_shadow, 0)

	if enable_glow and _glow == null:
		_glow = Sprite2D.new()
		_glow.name = "PropGlow"
		_glow.z_index = 2
		_glow.texture = _build_radial_glow(glow_radius, glow_color)
		_glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var add_mat := CanvasItemMaterial.new()
		add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_glow.material = add_mat
		add_child(_glow)


func _build_preset_texture(preset: String) -> ImageTexture:
	match preset:
		"waterfall_shrine":
			return _build_waterfall_shrine_tex()
		"crystal_cairn":
			return _build_crystal_cairn_tex()
		"maple_boulder":
			return _build_maple_boulder_tex()
		_:
			return _build_stone_lantern_tex()


func _build_stone_lantern_tex() -> ImageTexture:
	var img := Image.create(16, 26, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var stone_d := Color(0.45, 0.44, 0.46, 1.0)
	var stone_l := Color(0.66, 0.65, 0.64, 1.0)
	var flame := Color(1.0, 0.86, 0.44, 1.0)
	_fill_rect(img, 4, 21, 12, 25, WARM_INK)
	_fill_rect(img, 5, 22, 11, 24, stone_d)
	_fill_rect(img, 6, 12, 10, 22, WARM_INK)
	_fill_rect(img, 7, 13, 9, 21, stone_l)
	_fill_rect(img, 4, 7, 12, 13, WARM_INK)
	_fill_rect(img, 5, 8, 11, 12, flame)
	_fill_rect(img, 2, 4, 14, 8, WARM_INK)
	_fill_rect(img, 3, 5, 13, 7, stone_l)
	_fill_rect(img, 6, 2, 10, 5, WARM_INK)
	_fill_rect(img, 7, 3, 9, 4, stone_d)
	return ImageTexture.create_from_image(img)


func _build_waterfall_shrine_tex() -> ImageTexture:
	var img := Image.create(32, 36, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var stone_d := Color(0.44, 0.48, 0.50, 1.0)
	var stone_l := Color(0.70, 0.74, 0.72, 1.0)
	var moss := Color(0.36, 0.58, 0.36, 1.0)
	var crystal := Color(0.46, 0.90, 0.96, 1.0)
	_fill_rect(img, 3, 29, 29, 35, WARM_INK)
	_fill_rect(img, 4, 30, 28, 34, stone_d)
	_fill_rect(img, 6, 12, 11, 30, WARM_INK)
	_fill_rect(img, 7, 13, 10, 29, stone_l)
	_fill_rect(img, 21, 12, 26, 30, WARM_INK)
	_fill_rect(img, 22, 13, 25, 29, stone_l)
	_fill_rect(img, 12, 16, 20, 28, WARM_INK)
	_fill_rect(img, 13, 17, 19, 27, crystal)
	_fill_rect(img, 2, 7, 30, 13, WARM_INK)
	_fill_rect(img, 3, 8, 29, 12, stone_l)
	_fill_rect(img, 5, 4, 27, 8, WARM_INK)
	_fill_rect(img, 6, 5, 26, 7, moss)
	return ImageTexture.create_from_image(img)


func _build_crystal_cairn_tex() -> ImageTexture:
	var img := Image.create(18, 20, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rock := Color(0.52, 0.50, 0.52, 1.0)
	var crystal := Color(0.42, 0.86, 0.96, 1.0)
	var hi := Color(0.84, 0.98, 1.0, 1.0)
	_fill_rect(img, 3, 13, 15, 19, WARM_INK)
	_fill_rect(img, 4, 14, 14, 18, rock)
	_fill_rect(img, 6, 4, 12, 15, WARM_INK)
	_fill_rect(img, 7, 5, 11, 14, crystal)
	_fill_rect(img, 8, 6, 10, 11, hi)
	return ImageTexture.create_from_image(img)


func _build_maple_boulder_tex() -> ImageTexture:
	var img := Image.create(20, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rock_d := Color(0.46, 0.44, 0.44, 1.0)
	var rock_l := Color(0.64, 0.62, 0.58, 1.0)
	var leaf := Color(0.86, 0.34, 0.22, 1.0)
	_fill_rect(img, 2, 6, 18, 15, WARM_INK)
	_fill_rect(img, 3, 7, 17, 14, rock_d)
	_fill_rect(img, 4, 7, 15, 11, rock_l)
	_fill_rect(img, 6, 6, 11, 9, leaf)
	return ImageTexture.create_from_image(img)


func _fill_rect(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	for y in range(maxi(y0, 0), mini(y1, img.get_height())):
		for x in range(maxi(x0, 0), mini(x1, img.get_width())):
			img.set_pixel(x, y, col)


func _build_contact_shadow_texture() -> ImageTexture:
	var w: int = 20
	var h: int = 7
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var cx: float = float(w - 1) * 0.5
	var cy: float = float(h - 1) * 0.5
	var rx: float = float(w) * 0.48
	var ry: float = float(h) * 0.46
	for y in range(h):
		for x in range(w):
			var nx: float = (float(x) - cx) / rx
			var ny: float = (float(y) - cy) / ry
			var d2: float = nx * nx + ny * ny
			if d2 <= 0.62:
				img.set_pixel(x, y, Color(0.169, 0.114, 0.125, 0.42))
			elif d2 <= 1.0:
				img.set_pixel(x, y, Color(0.169, 0.114, 0.125, 0.22))
	return ImageTexture.create_from_image(img)


func _build_radial_glow(size_px: int, col: Color) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.width = size_px
	tex.height = size_px
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		col,
		Color(col.r, col.g, col.b, col.a * 0.35),
		Color(col.r, col.g, col.b, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.46, 1.0])
	tex.gradient = grad
	return tex
