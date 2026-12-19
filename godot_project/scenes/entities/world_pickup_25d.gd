class_name WorldPickup25D
extends Node2D

## Depth-occluded 2.5D interactive relic/tonic cache tucked beneath overhanging scenery.
## Stores claimed state in GameState runtime metadata to prevent double-claiming across
## scene reloads without modifying core autoload scripts.

const CLAIMED_META_KEY: StringName = &"world_pickup_claimed_ids"

@export var pickup_id: String = "maple_canopy_cache"
@export var display_name: String = "Maple Shrine Cache"
@export var claimed_display_name: String = "Opened Maple Cache"
@export var dialogue_path: String = "res://dialogue/mossbrook.dialogue"
@export var dialogue_title_unclaimed: String = "maple_cache_found"
@export var dialogue_title_claimed: String = "maple_cache_empty"
@export var interact_radius: float = 28.0
@export var tonic_reward: int = 1

var _layers: SceneLayers25D
var _closed_tex: ImageTexture
var _open_tex: ImageTexture
var _glint_particles: CPUParticles2D

@onready var _sprite: Sprite2D = $Sprite2D as Sprite2D
@onready var _prompt_label: Label = $PromptLabel as Label


static func is_claimed(id: String) -> bool:
	if GameState.has_method("is_pickup_opened"):
		if bool(GameState.call("is_pickup_opened", id)):
			return true
	var claimed: Dictionary = _get_claimed_dict()
	return bool(claimed.get(id, false))


static func mark_claimed(id: String) -> void:
	if id.is_empty():
		return
	if GameState.has_method("mark_pickup_opened"):
		GameState.call("mark_pickup_opened", id)
	var claimed: Dictionary = _get_claimed_dict()
	claimed[id] = true
	GameState.set_meta(CLAIMED_META_KEY, claimed)


static func reset_claimed_state() -> void:
	GameState.set_meta(CLAIMED_META_KEY, {})
	var opened_val: Variant = GameState.get("opened_pickups")
	if opened_val is Array:
		(opened_val as Array).clear()


static func _get_claimed_dict() -> Dictionary:
	if GameState.has_meta(CLAIMED_META_KEY):
		var meta_val: Variant = GameState.get_meta(CLAIMED_META_KEY)
		if meta_val is Dictionary:
			return meta_val as Dictionary
	return {}


func _ready() -> void:
	_closed_tex = _build_cache_texture(false)
	_open_tex = _build_cache_texture(true)
	_setup_glint_particles()
	if _prompt_label != null:
		_prompt_label.visible = false
		_prompt_label.z_as_relative = false
		_prompt_label.z_index = 360
	EventBus.locale_changed.connect(_on_locale_changed)
	_refresh_visuals()
	_sync_depth()


func _exit_tree() -> void:
	if EventBus.locale_changed.is_connected(_on_locale_changed):
		EventBus.locale_changed.disconnect(_on_locale_changed)


func bind_layers(layers: SceneLayers25D, depth_tex: Texture2D) -> void:
	_layers = layers
	if _sprite != null:
		var mat := _sprite.material as ShaderMaterial
		if mat != null and depth_tex != null:
			mat.set_shader_parameter("depth_map", depth_tex)
	_sync_depth()


func set_prompt_visible(show_prompt: bool) -> void:
	if _prompt_label != null:
		_prompt_label.visible = show_prompt


func get_localized_name(claimed: bool = false) -> String:
	return tr("PROMPT_MAPLE_CACHE_OPENED") if claimed else tr("PROMPT_MAPLE_CACHE")


func get_touch_action_label() -> String:
	return tr("HUD_ACTION_OPEN")


func trigger_interact() -> void:
	if not is_claimed(pickup_id):
		mark_claimed(pickup_id)
		if tonic_reward > 0:
			if GameState.has_method("add_tonics"):
				GameState.call("add_tonics", tonic_reward)
			else:
				GameState.tonic_count += tonic_reward
				EventBus.party_status_changed.emit()
		EventBus.toast_requested.emit(
			tr("TOAST_CACHE_FOUND") % [get_localized_name(false), tonic_reward]
		)
		var audio_mgr: Node = get_node_or_null("/root/AudioManager")
		if audio_mgr != null and audio_mgr.has_method("play_sfx"):
			audio_mgr.call("play_sfx", "heal")
		var save_mgr: Node = get_node_or_null("/root/SaveManager")
		if save_mgr != null and save_mgr.has_method("save_game"):
			save_mgr.call("save_game")
		_refresh_visuals()
		if not dialogue_title_unclaimed.is_empty():
			EventBus.dialogue_requested.emit(dialogue_path, dialogue_title_unclaimed)
	elif not dialogue_title_claimed.is_empty():
		EventBus.dialogue_requested.emit(dialogue_path, dialogue_title_claimed)


func _on_locale_changed(_locale: String) -> void:
	_refresh_visuals()


func _refresh_visuals() -> void:
	var claimed: bool = is_claimed(pickup_id)
	if _sprite != null:
		_sprite.texture = _open_tex if claimed else _closed_tex
	if _prompt_label != null:
		_prompt_label.text = "[E] %s" % get_localized_name(claimed)
	if _glint_particles != null:
		_glint_particles.emitting = not claimed


func _sync_depth() -> void:
	var elev: float = _layers.get_elevation(position) if _layers != null else 0.0
	var sort_d: float = position.y + elev
	z_index = int(round(sort_d))
	if _sprite != null:
		var mat := _sprite.material as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("actor_depth", sort_d)
			mat.set_shader_parameter("is_player", false)
			mat.set_shader_parameter("depth_v2", true)


func _setup_glint_particles() -> void:
	_glint_particles = CPUParticles2D.new()
	_glint_particles.name = "GlintParticles"
	_glint_particles.position = Vector2(0.0, -8.0)
	_glint_particles.z_as_relative = false
	_glint_particles.z_index = 268
	_glint_particles.amount = 4
	_glint_particles.lifetime = 1.6
	_glint_particles.preprocess = 0.8
	_glint_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_glint_particles.emission_rect_extents = Vector2(6.0, 4.0)
	_glint_particles.direction = Vector2(0.0, -1.0)
	_glint_particles.spread = 24.0
	_glint_particles.gravity = Vector2(0.0, -4.0)
	_glint_particles.initial_velocity_min = 4.0
	_glint_particles.initial_velocity_max = 9.0
	_glint_particles.scale_amount_min = 1.0
	_glint_particles.scale_amount_max = 1.5
	var glint_img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	glint_img.fill(Color(1.0, 0.92, 0.56, 1.0))
	_glint_particles.texture = ImageTexture.create_from_image(glint_img)
	var fade := Gradient.new()
	fade.colors = PackedColorArray([
		Color(1.0, 0.94, 0.62, 0.0),
		Color(1.0, 0.92, 0.52, 0.92),
		Color(1.0, 0.78, 0.34, 0.0),
	])
	fade.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	_glint_particles.color_ramp = fade
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glint_particles.material = add_mat
	add_child(_glint_particles)


func _build_cache_texture(opened: bool) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var outline := Color(0.14, 0.10, 0.12, 1.0)
	var wood_dark := Color(0.36, 0.22, 0.14, 1.0)
	var wood_mid := Color(0.54, 0.34, 0.20, 1.0)
	var wood_hi := Color(0.68, 0.45, 0.26, 1.0)
	var brass := Color(0.95, 0.78, 0.34, 1.0)
	var moss := Color(0.34, 0.54, 0.32, 1.0)
	var interior := Color(0.18, 0.12, 0.14, 1.0)
	var shadow := Color(0.08, 0.06, 0.09, 0.55)

	# Ground contact shadow
	for x in range(2, 14):
		img.set_pixel(x, 14, shadow)
		img.set_pixel(x, 15, Color(0.08, 0.06, 0.09, 0.28))

	# Chest body (rows 7..13, cols 2..13)
	for y in range(7, 14):
		for x in range(2, 14):
			if x == 2 or x == 13 or y == 13:
				img.set_pixel(x, y, outline)
			elif y == 7:
				img.set_pixel(x, y, wood_dark)
			elif y <= 9:
				img.set_pixel(x, y, wood_mid)
			else:
				img.set_pixel(x, y, wood_dark)

	# Lid
	if not opened:
		for y in range(4, 8):
			for x in range(2, 14):
				if x == 2 or x == 13 or y == 4:
					img.set_pixel(x, y, outline)
				elif y == 5:
					img.set_pixel(x, y, wood_hi)
				else:
					img.set_pixel(x, y, wood_mid)
		# Brass bands & glowing clasp
		for y in range(5, 13):
			img.set_pixel(4, y, brass)
			img.set_pixel(11, y, brass)
		img.set_pixel(7, 7, brass)
		img.set_pixel(8, 7, brass)
		img.set_pixel(7, 8, Color(1.0, 0.94, 0.62, 1.0))
		img.set_pixel(8, 8, Color(1.0, 0.94, 0.62, 1.0))
	else:
		# Opened lid tilted back (rows 2..5)
		for y in range(2, 6):
			for x in range(3, 13):
				if x == 3 or x == 12 or y == 2:
					img.set_pixel(x, y, outline)
				elif y == 3:
					img.set_pixel(x, y, wood_hi)
				else:
					img.set_pixel(x, y, wood_dark)
		# Dark open interior
		for y in range(6, 9):
			for x in range(3, 13):
				img.set_pixel(x, y, interior)
		# Brass clasps on front
		for y in range(9, 13):
			img.set_pixel(4, y, brass)
			img.set_pixel(11, y, brass)

	# Mossy autumn tufts on base corners
	img.set_pixel(3, 12, moss)
	img.set_pixel(4, 12, moss)
	img.set_pixel(12, 12, moss)
	return ImageTexture.create_from_image(img)
