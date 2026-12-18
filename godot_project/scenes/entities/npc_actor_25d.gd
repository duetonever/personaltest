class_name NpcActor25D
extends Node2D

## 2.5D Isometric NPC / Boss Trigger actor with Pixel Barista V2.0 Depth Occlusion.

@export var npc_id: String = ""
@export var display_name: String = "Villager"
@export var dialogue_path: String = "res://dialogue/mossbrook.dialogue"
@export var dialogue_title: String = "elder_rowan"
@export var facing_dir: int = 4
@export var interact_radius: float = 34.0
@export var idle_sheet: Texture2D
@export var cell_size: Vector2i = Vector2i(64, 64)

var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _layers: SceneLayers25D

@onready var _sprite: Sprite2D = $Sprite2D as Sprite2D
@onready var _prompt_label: Label = $PromptLabel as Label


func _ready() -> void:
	_sprite.region_enabled = true
	_prompt_label.visible = false
	_prompt_label.text = "[E] %s" % display_name
	_update_frame()


func bind_layers(layers: SceneLayers25D, depth_tex: Texture2D) -> void:
	_layers = layers
	var mat := _sprite.material as ShaderMaterial
	if mat != null and depth_tex != null:
		mat.set_shader_parameter("depth_map", depth_tex)
	_sync_depth()


func set_prompt_visible(show_prompt: bool) -> void:
	_prompt_label.visible = show_prompt


func trigger_interact() -> void:
	EventBus.dialogue_requested.emit(dialogue_path, dialogue_title)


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
	z_index = int(round(sort_d))
	var mat := _sprite.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("actor_depth", sort_d)
		mat.set_shader_parameter("is_player", false)
		mat.set_shader_parameter("depth_v2", true)
