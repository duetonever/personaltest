class_name WorldPortal25D
extends Node2D

## 2.5D Interactive Portal / World Trigger (e.g. Town <-> Hearth Inn doorways or Bed Rest).
## Renders a subtle WebGL2-safe additive doorway beacon glow and emits scene changes or dialogue.

@export var display_name: String = "Enter Hearth Inn"
@export var target_scene_id: String = ""
@export var target_spawn_pos: Vector2 = Vector2.ZERO
@export var dialogue_path: String = "res://dialogue/mossbrook.dialogue"
@export var dialogue_title: String = ""
@export var interact_radius: float = 32.0
@export var show_beacon: bool = true
@export var beacon_color: Color = Color(1.0, 0.84, 0.44, 0.56)

var _pulse_time: float = 0.0
var _beacon: Sprite2D

@onready var _prompt_label: Label = get_node_or_null("PromptLabel") as Label


func _ready() -> void:
	if _prompt_label != null:
		_prompt_label.visible = false
		_prompt_label.z_as_relative = false
		_prompt_label.z_index = 360
	_refresh_prompt_text()
	EventBus.locale_changed.connect(_on_locale_changed)
	if show_beacon:
		_setup_beacon()


func _exit_tree() -> void:
	if EventBus.locale_changed.is_connected(_on_locale_changed):
		EventBus.locale_changed.disconnect(_on_locale_changed)


func _process(delta: float) -> void:
	if _beacon == null:
		return
	_pulse_time += delta
	var pulse: float = 0.5 + 0.5 * sin(_pulse_time * 3.2)
	var sc: float = 0.92 + pulse * 0.16
	_beacon.scale = Vector2(sc, sc * 0.72)
	_beacon.modulate = Color(1.0, 0.96, 0.86, 0.72 + pulse * 0.28)


func set_prompt_visible(show_prompt: bool) -> void:
	if _prompt_label != null:
		_prompt_label.visible = show_prompt


func get_localized_name() -> String:
	if target_scene_id == "inn":
		return tr("PROMPT_ENTER_INN")
	if target_scene_id == "glade":
		return tr("PROMPT_ENTER_GLADE")
	if target_scene_id == "town":
		return tr("PROMPT_EXIT_INN")
	if dialogue_title == "inn_bed_rest":
		return tr("PROMPT_REST_BED")
	return display_name


func get_touch_action_label() -> String:
	if target_scene_id == "inn" or target_scene_id == "glade":
		return tr("HUD_ACTION_ENTER")
	if target_scene_id == "town":
		return tr("HUD_ACTION_EXIT")
	if dialogue_title == "inn_bed_rest":
		return tr("HUD_ACTION_REST")
	return tr("HUD_ACTION_INTERACT")


func trigger_interact() -> void:
	_play_ui_sfx()
	if not target_scene_id.is_empty():
		if EventBus.has_signal("scene_change_requested"):
			EventBus.emit_signal("scene_change_requested", target_scene_id, target_spawn_pos)
		return
	if not dialogue_title.is_empty():
		EventBus.dialogue_requested.emit(dialogue_path, dialogue_title)


func _on_locale_changed(_locale: String) -> void:
	_refresh_prompt_text()


func _refresh_prompt_text() -> void:
	if _prompt_label != null:
		_prompt_label.text = "[E] %s" % get_localized_name()


func _setup_beacon() -> void:
	_beacon = Sprite2D.new()
	_beacon.name = "PortalBeacon"
	_beacon.z_index = 264
	var glow_tex := GradientTexture2D.new()
	glow_tex.width = 36
	glow_tex.height = 36
	glow_tex.fill = GradientTexture2D.FILL_RADIAL
	glow_tex.fill_from = Vector2(0.5, 0.5)
	glow_tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		beacon_color,
		Color(beacon_color.r, beacon_color.g * 0.78, beacon_color.b * 0.55, beacon_color.a * 0.4),
		Color(beacon_color.r, beacon_color.g * 0.6, beacon_color.b * 0.4, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	glow_tex.gradient = grad
	_beacon.texture = glow_tex
	_beacon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_beacon.material = add_mat
	add_child(_beacon)


func _play_ui_sfx() -> void:
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", "ui")
