extends Node

## Root Vertical-Slice Coordinator:
## - Manages Exploration <-> Battle scene transitions
## - Provides WebGL2 Click-to-Start AudioContext unlock gate
## - Handles 1/2/3/4/M/H debug & QoL hotkeys + toast notifications

const TOWN_SCENE: PackedScene = preload("res://scenes/world/town.tscn")
const BATTLE_SCENE: PackedScene = preload("res://scenes/battle/battle_stage.tscn")

var _active_scene: Node
var _in_battle: bool = false
var _started: bool = false
var _toast_timer: float = 0.0

@onready var _scene_root: Node = $SceneRoot
@onready var _start_overlay: Control = $GlobalUI/StartOverlay as Control
@onready var _start_button: Button = $GlobalUI/StartOverlay/CenterBox/VBox/StartButton as Button
@onready var _help_panel: PanelContainer = $GlobalUI/HelpPanel as PanelContainer
@onready var _toast_label: Label = $GlobalUI/ToastLabel as Label
@onready var _sfx_ui: AudioStreamPlayer = $SfxUI as AudioStreamPlayer


func _ready() -> void:
	EventBus.battle_requested.connect(_on_battle_requested)
	EventBus.battle_finished.connect(_on_battle_finished)
	EventBus.toast_requested.connect(_show_toast)
	_start_button.pressed.connect(_dismiss_start_overlay)

	_help_panel.visible = false
	_toast_label.visible = false
	GameState.input_locked = true
	_load_town()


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

	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if not key_ev.pressed or key_ev.echo:
			return
		match key_ev.keycode:
			KEY_1:
				if _in_battle:
					_load_town()
					_show_toast("[Debug 1] Returned to Mossbrook Hamlet.")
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


func _on_battle_requested(encounter: EncounterData) -> void:
	if _in_battle:
		return
	_clear_active_scene()
	_in_battle = true
	GameState.input_locked = false
	var stage: BattleStage = BATTLE_SCENE.instantiate() as BattleStage
	stage.setup_encounter(encounter)
	_active_scene = stage
	_scene_root.add_child(_active_scene)


func _on_battle_finished(victory: bool, retreated: bool) -> void:
	_load_town()
	if victory:
		_show_toast("Victory! Ironhorn Sentinel defeated — talk to Elder Rowan!")
	elif retreated:
		_show_toast("Retreated safely to Mossbrook Hamlet.")
	else:
		_show_toast("Rested at the inn hearth. Ready to try again!")


func _clear_active_scene() -> void:
	if _active_scene != null:
		_active_scene.queue_free()
		_active_scene = null


func _show_toast(message: String) -> void:
	_toast_label.text = message
	_toast_label.visible = true
	_toast_timer = 3.2
