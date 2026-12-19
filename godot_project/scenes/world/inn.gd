extends Node2D

## Mossbrook Hearth Inn 2.5D Interior Stage wiring Pixel Barista V2.0 layers,
## Innkeeper shop NPC, Bed Rest & Save trigger, Exit portal to Mossbrook Hamlet,
## flickering hearth glow + rising embers (WebGL2 safe), and Phantom Camera 2D.

const INN_CLEAN_PLATE_PATH: String = "res://assets/world/inn/clean_plate.png"
const INN_WALK_SDF_PATH: String = "res://assets/world/inn/walk_sdf.png"
const INN_DEPTH_V2_PATH: String = "res://assets/world/inn/depth_v2.png"
const INN_META_PATH: String = "res://assets/world/inn/scene_meta.json"

var _flicker_time: float = 0.0

@onready var _clean_plate: Sprite2D = $CleanPlate as Sprite2D
@onready var _layers: SceneLayers25D = $SceneLayers25D as SceneLayers25D
@onready var _player: Player25D = $Actors/Player as Player25D
@onready var _kael_follower: Follower25D = get_node_or_null("Actors/KaelFollower") as Follower25D
@onready var _innkeeper: NpcActor25D = $Actors/Innkeeper as NpcActor25D
@onready var _rest_bed: WorldPortal25D = $Actors/RestBed as WorldPortal25D
@onready var _exit_portal: WorldPortal25D = $Actors/ExitPortal as WorldPortal25D
@onready var _hearth_glow: Sprite2D = $AmbientVFX/HearthGlow as Sprite2D
@onready var _chandelier_glow: Sprite2D = $AmbientVFX/ChandelierGlow as Sprite2D
@onready var _hearth_embers: CPUParticles2D = $AmbientVFX/HearthEmbers as CPUParticles2D
@onready var _atmosphere: ColorRect = $AtmosphereLayer/TiltShiftRect as ColorRect
@onready var _hud: PartyHudUI = get_node_or_null("InnHUD") as PartyHudUI


func _ready() -> void:
	_load_inn_assets()
	_apply_meta_landmarks()

	var depth_tex: Texture2D = _layers.depth_texture
	var npcs: Array[NpcActor25D] = [_innkeeper]
	for npc in npcs:
		npc.bind_layers(_layers, depth_tex)
	var pickups: Array[WorldPickup25D] = []
	var portals: Array[WorldPortal25D] = [_rest_bed, _exit_portal]
	_player.bind_world(_layers, npcs, depth_tex, pickups, portals)
	if _kael_follower != null:
		_kael_follower.bind_leader(_player, _layers, depth_tex)
	if _hud != null:
		_hud.bind_player(_player)

	_setup_hearth_vfx()
	_atmosphere.visible = GameState.atmosphere_enabled
	EventBus.atmosphere_toggled.connect(_on_atmosphere_toggled)


func _exit_tree() -> void:
	if EventBus.atmosphere_toggled.is_connected(_on_atmosphere_toggled):
		EventBus.atmosphere_toggled.disconnect(_on_atmosphere_toggled)


func _process(delta: float) -> void:
	_flicker_time += delta
	if _hearth_glow != null:
		var pulse: float = (
			0.55 * sin(_flicker_time * 4.6)
			+ 0.30 * sin(_flicker_time * 9.8 + 1.2)
		)
		var sc: float = 1.0 + pulse * 0.11
		_hearth_glow.scale = Vector2(sc, sc * 0.85)
		_hearth_glow.modulate = Color(1.0, 0.86, 0.64, 0.84 + pulse * 0.16)
	if _chandelier_glow != null:
		var gentle: float = sin(_flicker_time * 2.4 + 0.9)
		var csc: float = 1.0 + gentle * 0.05
		_chandelier_glow.scale = Vector2(csc, csc)
		_chandelier_glow.modulate = Color(1.0, 0.94, 0.80, 0.72 + gentle * 0.10)


func _load_inn_assets() -> void:
	if ResourceLoader.exists(INN_CLEAN_PLATE_PATH):
		_clean_plate.texture = load(INN_CLEAN_PLATE_PATH) as Texture2D
	else:
		_clean_plate.texture = _build_fallback_plate()

	if ResourceLoader.exists(INN_WALK_SDF_PATH):
		_layers.walk_texture = load(INN_WALK_SDF_PATH) as Texture2D
	if ResourceLoader.exists(INN_DEPTH_V2_PATH):
		_layers.depth_texture = load(INN_DEPTH_V2_PATH) as Texture2D
	_layers.scene_meta_path = INN_META_PATH
	_layers.reload_layers()


func _apply_meta_landmarks() -> void:
	var meta: Dictionary = _layers.scene_meta
	if meta.is_empty():
		return
	var exit_pt: Vector2 = _meta_vec2(meta, "exit_portal", _exit_portal.position)
	_exit_portal.position = exit_pt
	var keeper_pt: Vector2 = _meta_vec2(meta, "innkeeper_pos", _innkeeper.position)
	_innkeeper.position = keeper_pt
	var bed_pt: Vector2 = _meta_vec2(meta, "bed_pos", _rest_bed.position)
	_rest_bed.position = bed_pt
	var hearth_pt: Vector2 = _meta_vec2(meta, "hearth_pos", _hearth_glow.position)
	_hearth_glow.position = hearth_pt
	_hearth_embers.position = hearth_pt + Vector2(0.0, 4.0)
	if meta.has("chandelier_center"):
		var chand_pt: Vector2 = _meta_vec2(meta, "chandelier_center", _chandelier_glow.position)
		_chandelier_glow.position = chand_pt + Vector2(0.0, -4.0)


func _meta_vec2(meta: Dictionary, key: String, fallback: Vector2) -> Vector2:
	if not meta.has(key):
		return fallback
	var v: Variant = meta[key]
	if v is Array and (v as Array).size() >= 2:
		var arr := v as Array
		return Vector2(float(arr[0]), float(arr[1]))
	return fallback


func _setup_hearth_vfx() -> void:
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	if _hearth_glow != null:
		_hearth_glow.texture = _build_radial_glow(
			92,
			Color(1.0, 0.72, 0.28, 0.64),
			Color(0.96, 0.42, 0.12, 0.26),
			Color(0.85, 0.22, 0.06, 0.0)
		)
		_hearth_glow.material = add_mat
		_hearth_glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	if _chandelier_glow != null:
		_chandelier_glow.texture = _build_radial_glow(
			76,
			Color(1.0, 0.88, 0.54, 0.42),
			Color(1.0, 0.68, 0.30, 0.16),
			Color(0.95, 0.48, 0.16, 0.0)
		)
		_chandelier_glow.material = add_mat
		_chandelier_glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	if _hearth_embers != null:
		var ember_img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		ember_img.fill(Color(1.0, 0.86, 0.42, 1.0))
		_hearth_embers.texture = ImageTexture.create_from_image(ember_img)
		_hearth_embers.material = add_mat
		_hearth_embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		_hearth_embers.emission_rect_extents = Vector2(14.0, 5.0)
		_hearth_embers.direction = Vector2(0.15, -1.0)
		_hearth_embers.spread = 22.0
		_hearth_embers.gravity = Vector2(0.0, -8.0)
		_hearth_embers.initial_velocity_min = 8.0
		_hearth_embers.initial_velocity_max = 18.0
		_hearth_embers.scale_amount_min = 0.8
		_hearth_embers.scale_amount_max = 1.4
		var ember_ramp := Gradient.new()
		ember_ramp.colors = PackedColorArray([
			Color(1.0, 0.94, 0.56, 0.0),
			Color(1.0, 0.76, 0.28, 0.95),
			Color(0.96, 0.34, 0.12, 0.0),
		])
		ember_ramp.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
		_hearth_embers.color_ramp = ember_ramp
		_hearth_embers.emitting = true


func _build_radial_glow(size_px: int, inner: Color, mid: Color, outer: Color) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.width = size_px
	tex.height = size_px
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([inner, mid, outer])
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	tex.gradient = grad
	return tex


func _build_fallback_plate() -> ImageTexture:
	var img := Image.create(640, 360, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.16, 0.11, 0.13, 1.0))
	for y in range(132, 292):
		for x in range(112, 536):
			var plank: float = 0.03 if ((y / 8) % 2 == 0) else 0.0
			img.set_pixel(x, y, Color(0.36 + plank, 0.24 + plank, 0.17, 1.0))
	return ImageTexture.create_from_image(img)


func _on_atmosphere_toggled(enabled: bool) -> void:
	_atmosphere.visible = enabled
