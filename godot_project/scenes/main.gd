extends Node

## Root Vertical-Slice Coordinator:
## - Manages Exploration <-> Battle scene transitions with smooth screen fade
## - Provides WebGL2 Click-to-Start AudioContext unlock gate
## - Handles 1/2/3/4/M/H debug & QoL hotkeys + toast notifications

const TOWN_SCENE: PackedScene = preload("res://scenes/world/town.tscn")
const BATTLE_SCENE: PackedScene = preload("res://scenes/battle/battle_stage.tscn")
const FADE_OUT_SEC: float = 0.18
const FADE_IN_SEC: float = 0.22

var _active_scene: Node
var _in_battle: bool = false
var _started: bool = false
var _transitioning: bool = false
var _toast_timer: float = 0.0

@onready var _scene_root: Node = $SceneRoot
@onready var _transition_fade: ColorRect = $GlobalUI/TransitionFade as ColorRect
@onready var _start_overlay: Control = $GlobalUI/StartOverlay as Control
@onready var _start_button: Button = $GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/StartButton as Button
@onready var _help_panel: PanelContainer = $GlobalUI/HelpPanel as PanelContainer
@onready var _toast_label: Label = $GlobalUI/ToastLabel as Label
@onready var _sfx_ui: AudioStreamPlayer = $SfxUI as AudioStreamPlayer


func _ready() -> void:
	EventBus.battle_requested.connect(_on_battle_requested)
	EventBus.battle_finished.connect(_on_battle_finished)
	EventBus.dialogue_ended.connect(_on_dialogue_ended)
	EventBus.toast_requested.connect(_show_toast)
	_start_button.pressed.connect(_dismiss_start_overlay)

	_help_panel.visible = false
	_toast_label.visible = false
	if _transition_fade != null:
		_transition_fade.visible = false
		_transition_fade.color = Color(0.05, 0.04, 0.08, 0.0)
	GameState.input_locked = true
	_load_town()


func _exit_tree() -> void:
	if EventBus.battle_requested.is_connected(_on_battle_requested):
		EventBus.battle_requested.disconnect(_on_battle_requested)
	if EventBus.battle_finished.is_connected(_on_battle_finished):
		EventBus.battle_finished.disconnect(_on_battle_finished)
	if EventBus.dialogue_ended.is_connected(_on_dialogue_ended):
		EventBus.dialogue_ended.disconnect(_on_dialogue_ended)
	if EventBus.toast_requested.is_connected(_show_toast):
		EventBus.toast_requested.disconnect(_show_toast)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_label.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not _started:
		if event is InputEventKey:
			var k := event as InputEventKey
			if k.pressed and not k.echo:
				_dismiss_start_overlay()
		return

	if _transitioning:
		return

	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if not key_ev.pressed or key_ev.echo:
			return
		match key_ev.keycode:
			KEY_1:
				if _in_battle:
					_transition_to_town("[Debug 1] Returned to Mossbrook Hamlet.")
			KEY_2:
				if not _in_battle and not GameState.input_locked:
					GameState.start_boss_battle()
			KEY_3:
				GameState.heal_party()
			KEY_4:
				GameState.toggle_atmosphere()
				_show_toast("Atmosphere overlay: %s" % ("ON" if GameState.atmosphere_enabled else "OFF"))
			KEY_M:
				GameState.toggle_mute()
				_show_toast("Audio: %s" % ("MUTED" if GameState.is_muted else "ON"))
			KEY_H:
				_help_panel.visible = not _help_panel.visible


func _dismiss_start_overlay() -> void:
	if _started:
		return
	_started = true
	_start_overlay.visible = false
	GameState.input_locked = false
	if _sfx_ui != null and _sfx_ui.stream != null and not GameState.is_muted:
		_sfx_ui.play()
	_show_toast("Welcome to Mossbrook Hamlet! Walk under the maple canopy or cross the bridge.")


func _load_town() -> void:
	_clear_active_scene()
	_in_battle = false
	_active_scene = TOWN_SCENE.instantiate()
	_scene_root.add_child(_active_scene)


func _load_battle(encounter: EncounterData) -> void:
	_clear_active_scene()
	_in_battle = true
	var stage: BattleStage = BATTLE_SCENE.instantiate() as BattleStage
	stage.setup_encounter(encounter)
	_active_scene = stage
	_scene_root.add_child(_active_scene)


func _on_battle_requested(encounter: EncounterData) -> void:
	if _in_battle or _transitioning:
		return
	_transition_to_battle(encounter)


func _on_battle_finished(victory: bool, retreated: bool) -> void:
	if _transitioning:
		return
	var msg: String = "Rested at the inn hearth. Ready to try again!"
	if victory:
		msg = "Victory! Ironhorn Sentinel defeated — talk to Elder Rowan!"
	elif retreated:
		msg = "Retreated safely to Mossbrook Hamlet."
	_transition_to_town(msg)


func _on_dialogue_ended() -> void:
	if _transitioning or not _started:
		GameState.input_locked = true


func _transition_to_battle(encounter: EncounterData) -> void:
	await _run_fade_transition(func() -> void:
		_load_battle(encounter)
	)


func _transition_to_town(toast_message: String) -> void:
	await _run_fade_transition(func() -> void:
		_load_town()
	)
	if not toast_message.is_empty():
		_show_toast(toast_message)


func _run_fade_transition(swap_fn: Callable) -> void:
	_transitioning = true
	GameState.input_locked = true
	if _transition_fade == null or not is_inside_tree():
		swap_fn.call()
		_transitioning = false
		if _started:
			GameState.input_locked = false
		return

	_transition_fade.visible = true
	_transition_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	_transition_fade.color = Color(0.05, 0.04, 0.08, 0.0)

	var fade_out: Tween = create_tween()
	fade_out.tween_property(_transition_fade, "color:a", 1.0, FADE_OUT_SEC)
	await fade_out.finished
	if not is_inside_tree():
		_transitioning = false
		return

	swap_fn.call()

	var fade_in: Tween = create_tween()
	fade_in.tween_property(_transition_fade, "color:a", 0.0, FADE_IN_SEC)
	await fade_in.finished
	if not is_inside_tree():
		_transitioning = false
		return

	_transition_fade.visible = false
	_transition_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transitioning = false
	if _started:
		GameState.input_locked = false


func _clear_active_scene() -> void:
	if _active_scene != null:
		_active_scene.queue_free()
		_active_scene = null


func _show_toast(message: String) -> void:
	_toast_label.text = message
	_toast_label.visible = true
	_toast_timer = 3.2
