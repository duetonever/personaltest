class_name NpcActor25D
extends Node2D

## 2.5D Isometric NPC / Boss Trigger actor with Pixel Barista V2.0 Depth Occlusion,
## bilingual prompt localization, and grounded pixel contact shadow.

const BRIDGE_VISUAL_ELEV_SCALE: float = 0.25
const DEPTH_OCCLUDE_SHADER: Shader = preload("res://shaders/actor_depth_occlude.gdshader")
const NPC_NAME_KEYS: Dictionary = {
	"elder_rowan": "CHAR_ELDER_ROWAN",
	"innkeeper_rowan": "CHAR_INNKEEPER_ROWAN",
	"ironhorn_sentinel": "CHAR_IRONHORN",
	"glade_patrol_imp": "CHAR_GLADE_PATROL",
	"cascade_warden": "CHAR_CASCADE_WARDEN",
}

@export var npc_id: String = ""
@export var display_name: String = "Villager"
@export var dialogue_path: String = "res://dialogue/mossbrook.dialogue"
@export var dialogue_title: String = "elder_rowan"
@export var facing_dir: int = 4
@export var interact_radius: float = 34.0
@export var idle_sheet: Texture2D
@export var cell_size: Vector2i = Vector2i(64, 64)
@export var shadow_scale: Vector2 = Vector2.ONE

var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _layers: SceneLayers25D
var _shadow: Sprite2D

@onready var _sprite: Sprite2D = $Sprite2D as Sprite2D
@onready var _prompt_label: Label = $PromptLabel as Label


func _ready() -> void:
	_sprite.region_enabled = true
	_prompt_label.visible = false
	_refresh_prompt_text()
	EventBus.locale_changed.connect(_on_locale_changed)
	_setup_contact_shadow()
	_update_frame()


func _exit_tree() -> void:
	if EventBus.locale_changed.is_connected(_on_locale_changed):
		EventBus.locale_changed.disconnect(_on_locale_changed)


func bind_layers(layers: SceneLayers25D, depth_tex: Texture2D) -> void:
	_layers = layers
	var mat := _sprite.material as ShaderMaterial
	if mat != null and depth_tex != null:
		mat.set_shader_parameter("depth_map", depth_tex)
	if _shadow != null:
		var shadow_mat := _shadow.material as ShaderMaterial
		if shadow_mat != null and depth_tex != null:
			shadow_mat.set_shader_parameter("depth_map", depth_tex)
	_sync_depth()


func set_prompt_visible(show_prompt: bool) -> void:
	_prompt_label.visible = show_prompt


func get_localized_name() -> String:
	if NPC_NAME_KEYS.has(npc_id):
		return tr(str(NPC_NAME_KEYS[npc_id]))
	return display_name


func get_touch_action_label() -> String:
	return "%s: %s" % [tr("HUD_ACTION_TALK"), get_localized_name()]


func face_towards(target_pos: Vector2) -> void:
	var diff: Vector2 = target_pos - position
	if diff.length_squared() < 0.01:
		return
	facing_dir = _dir_from_vector(diff)
	_update_frame()


func trigger_interact() -> void:
	EventBus.dialogue_requested.emit(dialogue_path, dialogue_title)


func _on_locale_changed(_locale: String) -> void:
	_refresh_prompt_text()


func _refresh_prompt_text() -> void:
	if _prompt_label != null:
		_prompt_label.text = "[E] %s" % get_localized_name()


func _process(delta: float) -> void:
	_anim_timer += delta
	if _anim_timer >= 0.16:
		_anim_timer -= 0.16
		_anim_frame = (_anim_frame + 1) % 8
		_update_frame()
	_sync_depth()


func _update_frame() -> void:
	if idle_sheet != null:
		_sprite.texture = idle_sheet
	_sprite.region_rect = Rect2(
		_anim_frame * cell_size.x,
		facing_dir * cell_size.y,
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
	_shadow.scale = shadow_scale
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
	# Maps 2D delta onto iso8 sheet rows: 0=N, 1=NE, 2=E, 3=SE, 4=S, 5=NW, 6=W, 7=SW
	var ang: float = atan2(diff.y * 1.35, diff.x)
	var sector: int = int(round((ang / (PI * 0.25)) + 8.0)) % 8
	var cw_to_row: PackedInt32Array = PackedInt32Array([2, 3, 4, 7, 6, 5, 0, 1])
	return cw_to_row[sector]
