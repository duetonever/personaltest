class_name Follower25D
extends Node2D

## 2.5D Isometric Party Follower (Kael) trailing the player smoothly along a
## breadcrumb ring buffer with V2.0 Depth + Canopy X-Ray occlusion and contact shadow.

const BRIDGE_VISUAL_ELEV_SCALE: float = 0.25
const DEPTH_OCCLUDE_SHADER: Shader = preload("res://shaders/actor_depth_occlude.gdshader")
const TRAIL_MAX_POINTS: int = 48
const TRAIL_RECORD_STEP: float = 2.5

@export var idle_sheet: Texture2D
@export var cell_size: Vector2i = Vector2i(64, 64)
@export var follow_distance: float = 22.0
@export var follow_speed: float = 60.0
@export var catchup_speed: float = 98.0

var _leader: Node2D
var _layers: SceneLayers25D
var _shadow: Sprite2D
var _trail: Array[Vector2] = []
var _dir_idx: int = 3
var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _moving: bool = false

@onready var _sprite: Sprite2D = $Sprite2D as Sprite2D


func _ready() -> void:
	_sprite.region_enabled = true
	_setup_contact_shadow()
	_update_frame()


func bind_leader(leader: Node2D, layers: SceneLayers25D, depth_tex: Texture2D) -> void:
	_leader = leader
	_layers = layers
	if _leader != null:
		position = _find_initial_spawn(_leader.position)
		_trail.clear()
		_trail.append(position)
		_trail.append(_leader.position)
		_dir_idx = GameState.player_town_dir
	var mat := _sprite.material as ShaderMaterial
	if mat != null and depth_tex != null:
		mat.set_shader_parameter("depth_map", depth_tex)
	if _shadow != null:
		var shadow_mat := _shadow.material as ShaderMaterial
		if shadow_mat != null and depth_tex != null:
			shadow_mat.set_shader_parameter("depth_map", depth_tex)
	_update_frame()
	_sync_depth()


func _physics_process(delta: float) -> void:
	if _leader == null or not is_instance_valid(_leader):
		return

	var leader_pos: Vector2 = _leader.position
	if _trail.is_empty() or _trail[_trail.size() - 1].distance_to(leader_pos) >= TRAIL_RECORD_STEP:
		_trail.append(leader_pos)
		if _trail.size() > TRAIL_MAX_POINTS:
			_trail.remove_at(0)

	var target: Vector2 = _sample_trail_target(leader_pos)
	var diff: Vector2 = target - position
	var dist: float = diff.length()

	if dist > 2.0 and not GameState.input_locked:
		var spd: float = catchup_speed if position.distance_to(leader_pos) > follow_distance * 2.0 else follow_speed
		var step: Vector2 = diff.normalized() * minf(spd * delta, dist)
		var cand: Vector2 = position + step
		if _layers == null or _layers.is_walkable(cand):
			position = cand
			_moving = true
			_dir_idx = _dir_from_vector(diff)
		elif position.distance_to(leader_pos) > follow_distance * 2.4:
			position = position.lerp(leader_pos, minf(delta * 5.0, 1.0))
			_moving = true
			_dir_idx = _dir_from_vector(leader_pos - position)
		else:
			_moving = false
	else:
		_moving = false

	_advance_anim(delta)
	_sync_depth()


func get_trail_size() -> int:
	return _trail.size()


func _find_initial_spawn(leader_pos: Vector2) -> Vector2:
	var offsets: Array[Vector2] = [
		Vector2(-18.0, 8.0),
		Vector2(-18.0, -6.0),
		Vector2(18.0, 8.0),
		Vector2(0.0, 16.0),
		Vector2(0.0, -14.0),
	]
	for off in offsets:
		var cand: Vector2 = leader_pos + off
		if _layers == null or _layers.is_walkable(cand):
			return cand
	return leader_pos


func _sample_trail_target(leader_pos: Vector2) -> Vector2:
	if _trail.size() < 2:
		return leader_pos
	var accum: float = 0.0
	var prev: Vector2 = leader_pos
	for i in range(_trail.size() - 1, -1, -1):
		var pt: Vector2 = _trail[i]
		var seg: float = prev.distance_to(pt)
		if accum + seg >= follow_distance:
			var remain: float = follow_distance - accum
			var t: float = clampf(remain / maxf(seg, 0.001), 0.0, 1.0)
			return prev.lerp(pt, t)
		accum += seg
		prev = pt
	return _trail[0]


func _advance_anim(delta: float) -> void:
	var dur: float = 0.11 if _moving else 0.17
	_anim_timer += delta
	if _anim_timer >= dur:
		_anim_timer -= dur
		_anim_frame = (_anim_frame + 1) % 8
	_update_frame()


func _update_frame() -> void:
	if idle_sheet != null:
		_sprite.texture = idle_sheet
	_sprite.region_rect = Rect2(
		_anim_frame * cell_size.x,
		_dir_idx * cell_size.y,
		cell_size.x,
		cell_size.y
	)


func _sync_depth() -> void:
	var elev: float = _layers.get_elevation(position) if _layers != null else 0.0
	var sort_d: float = position.y + elev
	var visual_lift: float = -elev * BRIDGE_VISUAL_ELEV_SCALE
	var step_bob: float = -1.0 if (_moving and (_anim_frame % 2 == 1)) else 0.0
	z_index = int(round(sort_d))
	_sprite.position.y = visual_lift + step_bob
	var mat := _sprite.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("actor_depth", sort_d)
		mat.set_shader_parameter("is_player", false)
		mat.set_shader_parameter("depth_v2", true)
	if _shadow != null:
		_shadow.position.y = visual_lift
		var shadow_mat := _shadow.material as ShaderMaterial
		if shadow_mat != null:
			shadow_mat.set_shader_parameter("actor_depth", sort_d)
			shadow_mat.set_shader_parameter("is_player", false)
			shadow_mat.set_shader_parameter("depth_v2", true)


func _setup_contact_shadow() -> void:
	_shadow = Sprite2D.new()
	_shadow.name = "ContactShadow"
	_shadow.z_index = -1
	_shadow.texture = _build_contact_shadow_texture()
	_shadow.offset = Vector2(0.0, 0.0)
	var shadow_mat := ShaderMaterial.new()
	shadow_mat.shader = DEPTH_OCCLUDE_SHADER
	shadow_mat.set_shader_parameter("scene_size", Vector2(640.0, 360.0))
	shadow_mat.set_shader_parameter("is_player", false)
	shadow_mat.set_shader_parameter("depth_v2", true)
	_shadow.material = shadow_mat
	add_child(_shadow)
	move_child(_shadow, 0)


func _build_contact_shadow_texture() -> ImageTexture:
	var w: int = 18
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
				img.set_pixel(x, y, Color(0.169, 0.114, 0.125, 0.44))
			elif d2 <= 1.0:
				img.set_pixel(x, y, Color(0.169, 0.114, 0.125, 0.24))
	return ImageTexture.create_from_image(img)


func _dir_from_vector(diff: Vector2) -> int:
	var ang: float = atan2(diff.y * 1.35, diff.x)
	var sector: int = int(round((ang / (PI * 0.25)) + 8.0)) % 8
	var cw_to_row: PackedInt32Array = PackedInt32Array([2, 3, 4, 7, 6, 5, 0, 1])
	return cw_to_row[sector]
