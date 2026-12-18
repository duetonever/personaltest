extends Node2D

## Mossbrook Hamlet 2.5D Exploration Stage wiring Pixel Barista layers,
## stepped pixel water shader, depth-occluded actors, ambient maple VFX,
## additive WebGL2-safe lantern glow halos, and Phantom Camera 2D.

const LANTERN_POSITIONS: Array[Vector2] = [
	Vector2(186.0, 218.0),
	Vector2(324.0, 158.0),
	Vector2(452.0, 196.0),
]
const LANTERN_PHASES: Array[float] = [0.0, 2.1, 4.3]

var _flicker_time: float = 0.0
var _lantern_sprites: Array[Sprite2D] = []

@onready var _layers: SceneLayers25D = $SceneLayers25D as SceneLayers25D
@onready var _player: Player25D = $Actors/Player as Player25D
@onready var _elder: NpcActor25D = $Actors/ElderRowan as NpcActor25D
@onready var _boss_npc: NpcActor25D = $Actors/IronhornSentinel as NpcActor25D
@onready var _maple_cache: WorldPickup25D = $Actors/MapleCache as WorldPickup25D
@onready var _lantern_root: Node2D = $AmbientVFX/LanternGlows as Node2D
@onready var _maple_leaves: CPUParticles2D = $AmbientVFX/MapleLeaves as CPUParticles2D
@onready var _atmosphere: ColorRect = $AtmosphereLayer/TiltShiftRect as ColorRect
@onready var _state_label: Label = $TownHUD/StatusPanel/VBox/TopRow/StateLabel as Label
@onready var _tonic_label: Label = $TownHUD/StatusPanel/VBox/TopRow/TonicLabel as Label
@onready var _hp_bar: ProgressBar = $TownHUD/StatusPanel/VBox/BarsRow/HPBar as ProgressBar
@onready var _hp_label: Label = $TownHUD/StatusPanel/VBox/BarsRow/HPBar/HPLabel as Label
@onready var _mp_bar: ProgressBar = $TownHUD/StatusPanel/VBox/BarsRow/MPBar as ProgressBar
@onready var _mp_label: Label = $TownHUD/StatusPanel/VBox/BarsRow/MPBar/MPLabel as Label


func _ready() -> void:
	var depth_tex: Texture2D = _layers.depth_texture
	var npcs: Array[NpcActor25D] = [_elder, _boss_npc]
	for npc in npcs:
		npc.bind_layers(_layers, depth_tex)
	var pickups: Array[WorldPickup25D] = []
	if _maple_cache != null:
		_maple_cache.bind_layers(_layers, depth_tex)
		pickups.append(_maple_cache)
	_player.bind_world(_layers, npcs, depth_tex, pickups)
	_setup_lantern_glows()
	_setup_maple_leaves()
	_atmosphere.visible = GameState.atmosphere_enabled
	EventBus.atmosphere_toggled.connect(_on_atmosphere_toggled)
	EventBus.party_status_changed.connect(_refresh_hud)
	_refresh_hud()


func _exit_tree() -> void:
	if EventBus.atmosphere_toggled.is_connected(_on_atmosphere_toggled):
		EventBus.atmosphere_toggled.disconnect(_on_atmosphere_toggled)
	if EventBus.party_status_changed.is_connected(_refresh_hud):
		EventBus.party_status_changed.disconnect(_refresh_hud)


func _process(delta: float) -> void:
	_flicker_time += delta
	for i in range(_lantern_sprites.size()):
		var glow: Sprite2D = _lantern_sprites[i]
		var phase: float = LANTERN_PHASES[i % LANTERN_PHASES.size()]
		var pulse: float = (
			0.5 * sin(_flicker_time * 3.1 + phase)
			+ 0.3 * sin(_flicker_time * 7.4 + phase * 1.7)
		)
		var sc: float = 1.0 + pulse * 0.08
		glow.scale = Vector2(sc, sc)
		glow.modulate = Color(1.0, 0.94, 0.82, 0.86 + pulse * 0.14)


func _setup_lantern_glows() -> void:
	if _lantern_root == null:
		return
	var glow_tex := GradientTexture2D.new()
	glow_tex.width = 56
	glow_tex.height = 56
	glow_tex.fill = GradientTexture2D.FILL_RADIAL
	glow_tex.fill_from = Vector2(0.5, 0.5)
	glow_tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(1.0, 0.86, 0.44, 0.62),
		Color(1.0, 0.62, 0.22, 0.26),
		Color(0.95, 0.42, 0.12, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	glow_tex.gradient = grad

	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	_lantern_sprites.clear()
	var children: Array[Node] = _lantern_root.get_children()
	for i in range(children.size()):
		var sp := children[i] as Sprite2D
		if sp == null:
			continue
		if i < LANTERN_POSITIONS.size():
			sp.position = LANTERN_POSITIONS[i]
		sp.texture = glow_tex
		sp.material = add_mat
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_lantern_sprites.append(sp)


func _setup_maple_leaves() -> void:
	if _maple_leaves == null:
		return
	_maple_leaves.texture = _build_maple_leaf_texture()
	_maple_leaves.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_maple_leaves.emission_rect_extents = Vector2(280.0, 125.0)
	_maple_leaves.direction = Vector2(0.82, 0.57)
	_maple_leaves.spread = 28.0
	_maple_leaves.gravity = Vector2(3.5, 8.5)
	_maple_leaves.initial_velocity_min = 10.0
	_maple_leaves.initial_velocity_max = 22.0
	_maple_leaves.angular_velocity_min = -48.0
	_maple_leaves.angular_velocity_max = 48.0
	_maple_leaves.scale_amount_min = 0.85
	_maple_leaves.scale_amount_max = 1.35

	var palette := Gradient.new()
	palette.colors = PackedColorArray([
		Color(0.92, 0.28, 0.18, 1.0),
		Color(0.96, 0.52, 0.18, 1.0),
		Color(0.98, 0.74, 0.26, 1.0),
	])
	palette.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	_maple_leaves.color_initial_ramp = palette

	var alpha_curve := Gradient.new()
	alpha_curve.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.92),
		Color(1.0, 1.0, 1.0, 0.85),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	alpha_curve.offsets = PackedFloat32Array([0.0, 0.15, 0.82, 1.0])
	_maple_leaves.color_ramp = alpha_curve
	_maple_leaves.emitting = true


func _build_maple_leaf_texture() -> ImageTexture:
	var img := Image.create(4, 3, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var bright := Color(1.0, 1.0, 1.0, 1.0)
	var mid := Color(0.86, 0.82, 0.78, 1.0)
	img.set_pixel(1, 0, bright)
	img.set_pixel(2, 0, bright)
	img.set_pixel(0, 1, mid)
	img.set_pixel(1, 1, bright)
	img.set_pixel(2, 1, bright)
	img.set_pixel(3, 1, mid)
	img.set_pixel(1, 2, mid)
	img.set_pixel(2, 2, mid)
	return ImageTexture.create_from_image(img)


func _on_atmosphere_toggled(enabled: bool) -> void:
	_atmosphere.visible = enabled


func _refresh_hud() -> void:
	var max_hp: int = GameState.hero_blueprint.max_hp if GameState.hero_blueprint != null else 110
	var max_mp: int = GameState.hero_blueprint.max_mp if GameState.hero_blueprint != null else 30
	if _state_label != null:
		_state_label.text = "[Cleared]" if GameState.boss_defeated else ""
	if _tonic_label != null:
		_tonic_label.text = "Tonic x%d" % GameState.tonic_count
	if _hp_bar != null:
		_hp_bar.max_value = float(max_hp)
		_hp_bar.value = float(clampi(GameState.hero_hp, 0, max_hp))
	if _hp_label != null:
		_hp_label.text = "HP %d/%d" % [GameState.hero_hp, max_hp]
	if _mp_bar != null:
		_mp_bar.max_value = float(max_mp)
		_mp_bar.value = float(clampi(GameState.hero_mp, 0, max_mp))
	if _mp_label != null:
		_mp_label.text = "MP %d/%d" % [GameState.hero_mp, max_mp]
