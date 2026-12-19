class_name Player25D
extends Node2D

## Pixel Barista V2.0 8-direction Isometric Player Controller with SDF wall sliding,
## per-pixel Depth + Canopy X-Ray sync, touch/mouse tap-to-walk, and proximity interaction.

const AXIS_MAP: Array[int] = [5, 0, 1, 6, 3, 2, 7, 4, 3]
const BRIDGE_VISUAL_ELEV_SCALE: float = 0.25
const DEPTH_OCCLUDE_SHADER: Shader = preload("res://shaders/actor_depth_occlude.gdshader")
const SHEET_DIR_VECS: Array[Vector2] = [
	Vector2(0.0, -0.78),
	Vector2(0.8944, -0.4472),
	Vector2(1.0, 0.0),
	Vector2(0.8944, 0.4472),
	Vector2(0.0, 0.78),
	Vector2(-0.8944, -0.4472),
	Vector2(-1.0, 0.0),
	Vector2(-0.8944, 0.4472),
]

@export var walk_speed: float = 54.0
@export var run_speed: float = 92.0
@export var idle_sheet: Texture2D
@export var walk_sheet: Texture2D
@export var cell_size: Vector2i = Vector2i(64, 64)

var _layers: SceneLayers25D
var _npcs: Array[NpcActor25D] = []
var _pickups: Array[WorldPickup25D] = []
var _portals: Array[WorldPortal25D] = []
var _nearest_npc: NpcActor25D
var _nearest_pickup: WorldPickup25D
var _nearest_portal: WorldPortal25D
var _dir_idx: int = 3
var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _moving: bool = false
var _has_target: bool = false
var _target_pos: Vector2 = Vector2.ZERO
var _shadow: Sprite2D
var _last_action_label: String = ""
var _last_action_avail: bool = false

@onready var _sprite: Sprite2D = $Sprite2D as Sprite2D


func _ready() -> void:
	position = GameState.player_town_pos
	_dir_idx = GameState.player_town_dir
	_sprite.region_enabled = true
	_setup_contact_shadow()
	_update_sprite_frame()


func bind_world(
	layers: SceneLayers25D,
	npcs: Array[NpcActor25D],
	depth_tex: Texture2D,
	pickups: Array[WorldPickup25D] = [],
	portals: Array[WorldPortal25D] = []
) -> void:
	_layers = layers
	_npcs = npcs
	_pickups = pickups
	_portals = portals
	var mat := _sprite.material as ShaderMaterial
	if mat != null and depth_tex != null:
		mat.set_shader_parameter("depth_map", depth_tex)
	if _shadow != null:
		var shadow_mat := _shadow.material as ShaderMaterial
		if shadow_mat != null and depth_tex != null:
			shadow_mat.set_shader_parameter("depth_map", depth_tex)
	_sync_depth()
	_refresh_nearest_npc()


func trigger_nearest_interact() -> bool:
	if GameState.input_locked:
		return false
	if _nearest_npc != null:
		_has_target = false
		_face_towards(_nearest_npc.position)
		_nearest_npc.face_towards(position)
		_nearest_npc.trigger_interact()
		return true
	if _nearest_pickup != null:
		_has_target = false
		_face_towards(_nearest_pickup.position)
		_nearest_pickup.trigger_interact()
		return true
	if _nearest_portal != null:
		_has_target = false
		_face_towards(_nearest_portal.position)
		_nearest_portal.trigger_interact()
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if GameState.input_locked:
		_has_target = false
		return
	if event.is_action_pressed("interact"):
		if trigger_nearest_interact():
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_try_set_walk_target(get_global_mouse_position())
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			GameState.mark_touch_input()
			var world_pos: Vector2 = get_canvas_transform().affine_inverse() * st.position
			_try_set_walk_target(world_pos)


func _try_set_walk_target(click_pos: Vector2) -> void:
	if _layers == null or _layers.is_walkable(click_pos):
		_target_pos = click_pos
		_has_target = true


func _physics_process(delta: float) -> void:
	if GameState.input_locked:
		_moving = false
		_hide_all_prompts()
		_emit_interact_state("", false)
		_advance_anim(delta, false)
		return

	var ix: int = int(Input.is_action_pressed("move_right")) - int(Input.is_action_pressed("move_left"))
	var iy: int = int(Input.is_action_pressed("move_down")) - int(Input.is_action_pressed("move_up"))
	var is_running: bool = Input.is_key_pressed(KEY_SHIFT)
	var spd: float = run_speed if is_running else walk_speed
	var vel: Vector2 = Vector2.ZERO
	var want_move: bool = false

	if ix != 0 or iy != 0:
		_has_target = false
		want_move = true
		_dir_idx = _dir_from_axes(ix, iy)
		vel = SHEET_DIR_VECS[_dir_idx] * spd
	elif _has_target:
		var diff: Vector2 = _target_pos - position
		var dist: float = diff.length()
		if dist < 2.5:
			_has_target = false
		else:
			want_move = true
			_dir_idx = _dir_from_vector(diff)
			vel = diff.normalized() * minf(spd, dist / maxf(delta, 0.0001))

	var moved: bool = _apply_sdf_step(vel, delta) if want_move else false
	if not _moving and moved:
		_anim_frame = 0
		_anim_timer = 0.0
	_moving = moved

	GameState.player_town_pos = position
	GameState.player_town_dir = _dir_idx

	_advance_anim(delta, is_running)
	_sync_depth()
	_refresh_nearest_npc()


func _apply_sdf_step(vel: Vector2, delta: float) -> bool:
	var surf_id: int = _layers.get_surface_id(position) if _layers != null else 0
	var surf_scale: float = 0.90 if surf_id == 240 else 1.0
	var cur_z: float = _layers.get_elevation(position) if _layers != null else 0.0
	var probe_z: float = _layers.get_elevation(position + vel * delta) if _layers != null else 0.0
	var dz: float = probe_z - cur_z
	var slope_scale: float = (0.86 if dz > 0.15 else (0.94 if dz < -0.15 else 1.0)) * surf_scale
	var step: Vector2 = vel * delta * slope_scale
	var next_pos: Vector2 = position + step

	if _layers == null or _layers.is_walkable(next_pos):
		position = next_pos
		return true

	if _layers.is_walk_sdf():
		return _slide_along_sdf(step, next_pos)

	_has_target = false
	return false


func _slide_along_sdf(step: Vector2, next_pos: Vector2) -> bool:
	var mag: float = step.length()
	var normal: Vector2 = _layers.sample_walk_normal(next_pos)
	if normal == Vector2.ZERO:
		normal = _layers.sample_walk_normal(position)
	if normal != Vector2.ZERO:
		var vn: float = step.dot(normal)
		var slide: Vector2 = step - (normal * vn if vn < 0.0 else Vector2.ZERO)
		if slide.length() > mag * 0.18 and _layers.is_walkable(position + slide):
			position += slide
			return true
		if mag > 0.01:
			var u: Vector2 = step / mag
			var perp := Vector2(-u.y, u.x)
			var l_sdf: float = _layers.sample_walk_sdf(next_pos + perp * 6.0)
			var r_sdf: float = _layers.sample_walk_sdf(next_pos - perp * 6.0)
			if l_sdf >= 2.2 or r_sdf >= 2.2:
				var sgn: float = 1.0 if l_sdf >= r_sdf else -1.0
				var cand: Vector2 = position + (u * 0.45 + perp * sgn * 0.85) * mag
				if _layers.is_walkable(cand):
					position = cand
					return true
		var cur_sdf: float = _layers.sample_walk_sdf(position)
		if cur_sdf < 1.8:
			var pushed: Vector2 = position + normal * 1.2
			if _layers.sample_walk_sdf(pushed) > cur_sdf:
				position = pushed
	_has_target = false
	return false


func _advance_anim(delta: float, is_running: bool) -> void:
	var frame_dur: float = (0.08 if is_running else 0.12) if _moving else 0.15
	_anim_timer += delta
	if _anim_timer >= frame_dur:
		_anim_timer -= frame_dur
		_anim_frame = (_anim_frame + 1) % 8
		if _moving and (_anim_frame == 1 or _anim_frame == 5):
			var audio_mgr: Node = get_node_or_null("/root/AudioManager")
			if audio_mgr != null and audio_mgr.has_method("play_sfx"):
				audio_mgr.call("play_sfx", "step")
	_update_sprite_frame()


func _update_sprite_frame() -> void:
	_sprite.texture = walk_sheet if (_moving and walk_sheet != null) else idle_sheet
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
	z_index = int(round(sort_d))
	_sprite.position.y = visual_lift
	var mat := _sprite.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("actor_depth", sort_d)
		mat.set_shader_parameter("is_player", true)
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


func _hide_all_prompts() -> void:
	for npc in _npcs:
		npc.set_prompt_visible(false)
	for pickup in _pickups:
		pickup.set_prompt_visible(false)
	for portal in _portals:
		portal.set_prompt_visible(false)


func _refresh_nearest_npc() -> void:
	var best_npc: NpcActor25D = null
	var best_pickup: WorldPickup25D = null
	var best_portal: WorldPortal25D = null
	var best_dist: float = INF
	for npc in _npcs:
		var d: float = position.distance_to(npc.position)
		if d <= npc.interact_radius and d < best_dist:
			best_dist = d
			best_npc = npc
			best_pickup = null
			best_portal = null
	for pickup in _pickups:
		var d: float = position.distance_to(pickup.position)
		if d <= pickup.interact_radius and d < best_dist:
			best_dist = d
			best_npc = null
			best_pickup = pickup
			best_portal = null
	for portal in _portals:
		var d: float = position.distance_to(portal.position)
		if d <= portal.interact_radius and d < best_dist:
			best_dist = d
			best_npc = null
			best_pickup = null
			best_portal = portal
	_nearest_npc = best_npc
	_nearest_pickup = best_pickup
	_nearest_portal = best_portal
	for npc in _npcs:
		npc.set_prompt_visible(npc == _nearest_npc and not GameState.input_locked)
	for pickup in _pickups:
		pickup.set_prompt_visible(pickup == _nearest_pickup and not GameState.input_locked)
	for portal in _portals:
		portal.set_prompt_visible(portal == _nearest_portal and not GameState.input_locked)

	if GameState.input_locked:
		_emit_interact_state("", false)
	elif _nearest_npc != null:
		_emit_interact_state(_nearest_npc.get_touch_action_label(), true)
	elif _nearest_pickup != null:
		_emit_interact_state(_nearest_pickup.get_touch_action_label(), true)
	elif _nearest_portal != null:
		_emit_interact_state(_nearest_portal.get_touch_action_label(), true)
	else:
		_emit_interact_state("", false)


func _emit_interact_state(label_txt: String, avail: bool) -> void:
	if label_txt == _last_action_label and avail == _last_action_avail:
		return
	_last_action_label = label_txt
	_last_action_avail = avail
	EventBus.interact_target_changed.emit(label_txt, avail)


func _face_towards(target_pos: Vector2) -> void:
	var diff: Vector2 = target_pos - position
	if diff.length_squared() < 0.01:
		return
	_dir_idx = _dir_from_vector(diff)
	GameState.player_town_dir = _dir_idx
	_update_sprite_frame()


func _dir_from_axes(ix: int, iy: int) -> int:
	# Lookup table indexed by (iy + 1) * 3 + (ix + 1): NW, N, NE / W, -, E / SW, S, SE
	return AXIS_MAP[(iy + 1) * 3 + (ix + 1)]


func _dir_from_vector(diff: Vector2) -> int:
	# Maps 2D delta onto iso8 sheet rows: 0=N, 1=NE, 2=E, 3=SE, 4=S, 5=NW, 6=W, 7=SW
	var ang: float = atan2(diff.y * 1.35, diff.x)
	var sector: int = int(round((ang / (PI * 0.25)) + 8.0)) % 8
	var cw_to_row: PackedInt32Array = PackedInt32Array([2, 3, 4, 7, 6, 5, 0, 1])
	return cw_to_row[sector]
