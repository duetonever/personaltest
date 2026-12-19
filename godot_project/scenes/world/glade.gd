extends Node2D

## Morning Cascade Glade — Milestone C3 3rd 2.5D Exploration Map.
## Wires Pixel Barista V2.0 layers, animated waterfall shader, reusable Prop25D prefabs,
## Kael Follower25D, roaming Thorn Imp patrol, Cascade Warden 2nd Boss, and Town return portal.

const PATROL_POINT_A := Vector2(162.0, 224.0)
const PATROL_POINT_B := Vector2(218.0, 246.0)
const PATROL_SPEED: float = 24.0

var _patrol_target: Vector2 = PATROL_POINT_B

@onready var _layers: SceneLayers25D = $SceneLayers25D as SceneLayers25D
@onready var _player: Player25D = $Actors/Player as Player25D
@onready var _kael_follower: Follower25D = get_node_or_null("Actors/KaelFollower") as Follower25D
@onready var _patrol_imp: NpcActor25D = $Actors/GladePatrolImp as NpcActor25D
@onready var _cascade_warden: NpcActor25D = $Actors/CascadeWarden as NpcActor25D
@onready var _town_portal: WorldPortal25D = $Actors/TownTrailPortal as WorldPortal25D
@onready var _props_root: Node2D = $Props as Node2D
@onready var _cascade_mist: CPUParticles2D = $AmbientVFX/CascadeMist as CPUParticles2D
@onready var _atmosphere: ColorRect = $AtmosphereLayer/TiltShiftRect as ColorRect
@onready var _hud: PartyHudUI = get_node_or_null("GladeHUD") as PartyHudUI


func _ready() -> void:
	var depth_tex: Texture2D = _layers.depth_texture
	var npcs: Array[NpcActor25D] = []
	if _patrol_imp != null:
		_patrol_imp.bind_layers(_layers, depth_tex)
		if GameState.glade_patrol_cleared:
			_patrol_imp.visible = false
		else:
			npcs.append(_patrol_imp)
	if _cascade_warden != null:
		_cascade_warden.bind_layers(_layers, depth_tex)
		npcs.append(_cascade_warden)

	if _props_root != null:
		for child in _props_root.get_children():
			var prop := child as Prop25D
			if prop != null:
				prop.bind_layers(_layers, depth_tex)

	var pickups: Array[WorldPickup25D] = []
	var portals: Array[WorldPortal25D] = []
	if _town_portal != null:
		portals.append(_town_portal)

	_player.bind_world(_layers, npcs, depth_tex, pickups, portals)
	if _kael_follower != null:
		_kael_follower.bind_leader(_player, _layers, depth_tex)
	if _hud != null:
		_hud.bind_player(_player)

	_setup_cascade_mist()
	_atmosphere.visible = GameState.atmosphere_enabled
	EventBus.atmosphere_toggled.connect(_on_atmosphere_toggled)


func _exit_tree() -> void:
	if EventBus.atmosphere_toggled.is_connected(_on_atmosphere_toggled):
		EventBus.atmosphere_toggled.disconnect(_on_atmosphere_toggled)


func _process(delta: float) -> void:
	_update_roaming_patrol(delta)


func _update_roaming_patrol(delta: float) -> void:
	if _patrol_imp == null or not _patrol_imp.visible:
		return
	if GameState.input_locked:
		return
	if _player != null and _patrol_imp.position.distance_to(_player.position) <= 44.0:
		_patrol_imp.face_towards(_player.position)
		return
	var diff: Vector2 = _patrol_target - _patrol_imp.position
	if diff.length() <= 3.0:
		_patrol_target = PATROL_POINT_A if _patrol_target.distance_to(PATROL_POINT_B) < 1.0 else PATROL_POINT_B
		return
	var step: Vector2 = diff.normalized() * PATROL_SPEED * delta
	var candidate: Vector2 = _patrol_imp.position + step
	if _layers == null or _layers.is_walkable(candidate):
		_patrol_imp.position = candidate
		_patrol_imp.face_towards(_patrol_target)


func _setup_cascade_mist() -> void:
	if _cascade_mist == null:
		return
	var img := Image.create(3, 3, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.86, 0.97, 1.0, 0.85))
	_cascade_mist.texture = ImageTexture.create_from_image(img)
	_cascade_mist.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_cascade_mist.emission_rect_extents = Vector2(66.0, 10.0)
	_cascade_mist.direction = Vector2(0.0, -1.0)
	_cascade_mist.spread = 35.0
	_cascade_mist.gravity = Vector2(0.0, -4.0)
	_cascade_mist.initial_velocity_min = 6.0
	_cascade_mist.initial_velocity_max = 15.0
	_cascade_mist.scale_amount_min = 0.8
	_cascade_mist.scale_amount_max = 1.6
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([
		Color(0.88, 0.98, 1.0, 0.0),
		Color(0.88, 0.98, 1.0, 0.52),
		Color(0.88, 0.98, 1.0, 0.0),
	])
	ramp.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	_cascade_mist.color_ramp = ramp
	_cascade_mist.emitting = true


func _on_atmosphere_toggled(enabled: bool) -> void:
	_atmosphere.visible = enabled
