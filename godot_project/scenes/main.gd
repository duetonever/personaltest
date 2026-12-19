extends Node

## Root Vertical-Slice Coordinator:
## - Manages Town <-> Hearth Inn <-> Battle transitions with smooth screen fade
## - Provides WebGL2 Click-to-Start AudioContext unlock gate with Continue / New Game / EN-ZH toggle
## - Coordinates AudioManager BGM, SaveManager quick/auto-save, and 1/2/3/4/F5/M/H hotkeys

const TOWN_SCENE: PackedScene = preload("res://scenes/world/town.tscn")
const INN_SCENE: PackedScene = preload("res://scenes/world/inn.tscn")
const GLADE_SCENE: PackedScene = preload("res://scenes/world/glade.tscn")
const BATTLE_SCENE: PackedScene = preload("res://scenes/battle/battle_stage.tscn")
const FADE_OUT_SEC: float = 0.18
const FADE_IN_SEC: float = 0.22

var _active_scene: Node
var _in_battle: bool = false
var _started: bool = false
var _transitioning: bool = false
var _toast_timer: float = 0.0
var _current_bgm: String = ""

@onready var _scene_root: Node = $SceneRoot
@onready var _transition_fade: ColorRect = $GlobalUI/TransitionFade as ColorRect
@onready var _start_overlay: Control = $GlobalUI/StartOverlay as Control
@onready var _title_label: Label = $GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/TitleLabel as Label
@onready var _sub_label: Label = $GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/SubLabel as Label
@onready var _continue_button: Button = $GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/ContinueButton as Button
@onready var _new_game_button: Button = $GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/NewGameButton as Button
@onready var _lang_button: Button = $GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/LangButton as Button
@onready var _help_panel: PanelContainer = $GlobalUI/HelpPanel as PanelContainer
@onready var _help_label: Label = $GlobalUI/HelpPanel/Margin/VBox/HelpLabel as Label
@onready var _help_lang_button: Button = $GlobalUI/HelpPanel/Margin/VBox/HelpLangButton as Button
@onready var _toast_label: Label = $GlobalUI/ToastLabel as Label
@onready var _sfx_ui: AudioStreamPlayer = $SfxUI as AudioStreamPlayer


func _ready() -> void:
	EventBus.battle_requested.connect(_on_battle_requested)
	EventBus.battle_finished.connect(_on_battle_finished)
	EventBus.dialogue_ended.connect(_on_dialogue_ended)
	EventBus.toast_requested.connect(_show_toast)
	EventBus.help_toggled.connect(_on_help_toggled)
	EventBus.locale_changed.connect(_on_locale_changed)
	if EventBus.has_signal("scene_change_requested"):
		EventBus.connect("scene_change_requested", Callable(self, "_on_scene_change_requested"))
	_continue_button.pressed.connect(_on_continue_pressed)
	_new_game_button.pressed.connect(_on_new_game_pressed)
	_lang_button.pressed.connect(_on_lang_toggle_pressed)
	_help_lang_button.pressed.connect(_on_lang_toggle_pressed)

	_help_panel.visible = false
	_toast_label.visible = false
	if _transition_fade != null:
		_transition_fade.visible = false
		_transition_fade.color = Color(0.05, 0.04, 0.08, 0.0)
	_refresh_localized_texts()
	_refresh_start_menu()
	GameState.input_locked = true
	_load_world_scene("town")


func _exit_tree() -> void:
	if EventBus.battle_requested.is_connected(_on_battle_requested):
		EventBus.battle_requested.disconnect(_on_battle_requested)
	if EventBus.battle_finished.is_connected(_on_battle_finished):
		EventBus.battle_finished.disconnect(_on_battle_finished)
	if EventBus.dialogue_ended.is_connected(_on_dialogue_ended):
		EventBus.dialogue_ended.disconnect(_on_dialogue_ended)
	if EventBus.toast_requested.is_connected(_show_toast):
		EventBus.toast_requested.disconnect(_show_toast)
	if EventBus.help_toggled.is_connected(_on_help_toggled):
		EventBus.help_toggled.disconnect(_on_help_toggled)
	if EventBus.locale_changed.is_connected(_on_locale_changed):
		EventBus.locale_changed.disconnect(_on_locale_changed)
	if EventBus.has_signal("scene_change_requested"):
		var cb := Callable(self, "_on_scene_change_requested")
		if EventBus.is_connected("scene_change_requested", cb):
			EventBus.disconnect("scene_change_requested", cb)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_label.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		GameState.mark_touch_input()

	if not _started:
		_handle_start_overlay_input(event)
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
					var target_id: String = _get_current_world_scene_id()
					_transition_to_world(target_id, tr("TOAST_DEBUG_TOWN"))
			KEY_2:
				if not _in_battle and not GameState.input_locked:
					GameState.start_boss_battle()
			KEY_3:
				GameState.heal_party()
			KEY_4:
				GameState.toggle_atmosphere()
				_show_toast(tr("TOAST_ATMO_ON") if GameState.atmosphere_enabled else tr("TOAST_ATMO_OFF"))
			KEY_F5:
				if not _in_battle:
					_quick_save()
			KEY_M:
				GameState.toggle_mute()
				_show_toast(tr("TOAST_AUDIO_MUTED") if GameState.is_muted else tr("TOAST_AUDIO_ON"))
			KEY_H:
				_help_panel.visible = not _help_panel.visible


func _refresh_localized_texts() -> void:
	if _title_label != null:
		_title_label.text = tr("UI_TITLE")
	if _sub_label != null:
		_sub_label.text = tr("UI_SUBTITLE")
	if _continue_button != null:
		_continue_button.text = tr("UI_CONTINUE")
	if _new_game_button != null:
		_new_game_button.text = tr("UI_NEW_GAME")
	if _lang_button != null:
		_lang_button.text = tr("UI_LANG_TOGGLE")
	if _help_lang_button != null:
		_help_lang_button.text = tr("UI_LANG_TOGGLE")
	if _help_label != null:
		_help_label.text = tr("UI_HELP_BODY")


func _on_locale_changed(_locale: String) -> void:
	_refresh_localized_texts()


func _on_lang_toggle_pressed() -> void:
	GameState.toggle_locale()
	_play_ui_sfx()
	if _started:
		_show_toast(tr("TOAST_LANG_SWITCHED"))


func _on_help_toggled() -> void:
	if not _started:
		return
	_help_panel.visible = not _help_panel.visible
	_play_ui_sfx()


func _refresh_start_menu() -> void:
	var has_save: bool = _save_exists()
	_continue_button.visible = has_save
	if has_save:
		_continue_button.grab_focus()
	else:
		_new_game_button.grab_focus()


func _handle_start_overlay_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var buttons: Array[Button] = []
	if _continue_button.visible:
		buttons.append(_continue_button)
	buttons.append(_new_game_button)
	buttons.append(_lang_button)
	var cur_idx: int = 0
	for i in range(buttons.size()):
		if buttons[i].has_focus():
			cur_idx = i
			break
	if k.keycode == KEY_UP or k.keycode == KEY_W:
		buttons[(cur_idx - 1 + buttons.size()) % buttons.size()].grab_focus()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_DOWN or k.keycode == KEY_S:
		buttons[(cur_idx + 1) % buttons.size()].grab_focus()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER or k.keycode == KEY_SPACE or k.keycode == KEY_E:
		if _lang_button.has_focus():
			_on_lang_toggle_pressed()
		elif _continue_button.visible and _continue_button.has_focus():
			_on_continue_pressed()
		else:
			_on_new_game_pressed()
		get_viewport().set_input_as_handled()


func _on_continue_pressed() -> void:
	if _started:
		return
	var loaded: bool = false
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and save_mgr.has_method("load_game"):
		loaded = bool(save_mgr.call("load_game"))
	_started = true
	_start_overlay.visible = false
	GameState.input_locked = false
	_play_ui_sfx()
	_play_bgm("town")
	var target_id: String = _get_current_world_scene_id() if loaded else "town"
	_load_world_scene(target_id)
	if loaded:
		_show_toast(tr("TOAST_WELCOME_BACK"))
	else:
		_show_toast(tr("TOAST_WELCOME_NEW"))


func _on_new_game_pressed() -> void:
	if _started:
		return
	if GameState.has_method("reset_new_game"):
		GameState.call("reset_new_game")
	WorldPickup25D.reset_claimed_state()
	_started = true
	_start_overlay.visible = false
	GameState.input_locked = false
	_play_ui_sfx()
	_play_bgm("town")
	_load_world_scene("town")
	_show_toast(tr("TOAST_WELCOME_NEW"))


func _load_world_scene(scene_id: String) -> void:
	_clear_active_scene()
	_in_battle = false
	var normalized: String = _normalize_scene_id(scene_id)
	GameState.set("current_scene_id", normalized)
	var packed: PackedScene = TOWN_SCENE
	if normalized == "inn":
		packed = INN_SCENE
	elif normalized == "glade":
		packed = GLADE_SCENE
	_active_scene = packed.instantiate()
	_scene_root.add_child(_active_scene)


func _load_battle(encounter: EncounterData) -> void:
	_clear_active_scene()
	_in_battle = true
	var stage: BattleStage = BATTLE_SCENE.instantiate() as BattleStage
	stage.setup_encounter(encounter)
	_active_scene = stage
	_scene_root.add_child(_active_scene)


func _on_scene_change_requested(scene_id: String, spawn_pos: Vector2) -> void:
	if _in_battle or _transitioning:
		return
	var normalized: String = _normalize_scene_id(scene_id)
	var toast_msg: String = tr("TOAST_RETURNED_TOWN")
	if normalized == "inn":
		toast_msg = tr("TOAST_ENTERED_INN")
	elif normalized == "glade":
		toast_msg = tr("TOAST_ENTERED_GLADE")
	_transition_to_world_with_spawn(normalized, spawn_pos, toast_msg)


func _on_battle_requested(encounter: EncounterData) -> void:
	if _in_battle or _transitioning:
		return
	_transition_to_battle(encounter)


func _on_battle_finished(victory: bool, retreated: bool) -> void:
	if _transitioning:
		return
	var msg: String = tr("TOAST_BATTLE_DEFEAT")
	if victory:
		msg = tr("TOAST_BATTLE_VICTORY")
	elif retreated:
		msg = tr("TOAST_BATTLE_RETREAT")
	var target_id: String = _get_current_world_scene_id()
	_transition_to_world_after_battle(target_id, msg, victory)


func _on_dialogue_ended() -> void:
	if _transitioning or not _started:
		GameState.input_locked = true


func _transition_to_battle(encounter: EncounterData) -> void:
	_play_bgm("battle")
	await _run_fade_transition(func() -> void:
		_load_battle(encounter)
	)


func _transition_to_world(scene_id: String, toast_message: String) -> void:
	_play_bgm("town")
	await _run_fade_transition(func() -> void:
		_load_world_scene(scene_id)
	)
	if not toast_message.is_empty():
		_show_toast(toast_message)


func _transition_to_world_after_battle(scene_id: String, toast_message: String, auto_save: bool) -> void:
	_play_bgm("town")
	await _run_fade_transition(func() -> void:
		_load_world_scene(scene_id)
	)
	if auto_save:
		var save_mgr: Node = get_node_or_null("/root/SaveManager")
		if save_mgr != null and save_mgr.has_method("save_game"):
			save_mgr.call("save_game")
	if not toast_message.is_empty():
		_show_toast(toast_message)


func _transition_to_world_with_spawn(scene_id: String, spawn_pos: Vector2, toast_message: String) -> void:
	_play_bgm("town")
	await _run_fade_transition(func() -> void:
		if spawn_pos != Vector2.ZERO:
			GameState.player_town_pos = spawn_pos
		var next_dir: int = 4
		if scene_id == "inn":
			next_dir = 1
		elif scene_id == "glade":
			next_dir = 2
		GameState.player_town_dir = next_dir
		_load_world_scene(scene_id)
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


func _quick_save() -> void:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and save_mgr.has_method("save_game"):
		var ok: bool = bool(save_mgr.call("save_game"))
		_play_ui_sfx()
		_show_toast(tr("TOAST_SAVED") if ok else tr("TOAST_SAVE_FAILED"))


func _save_exists() -> bool:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and save_mgr.has_method("has_save"):
		return bool(save_mgr.call("has_save"))
	return false


func _normalize_scene_id(scene_id: String) -> String:
	if scene_id == "inn" or scene_id == "glade":
		return scene_id
	return "town"


func _get_current_world_scene_id() -> String:
	var val: Variant = GameState.get("current_scene_id")
	if val is String:
		return _normalize_scene_id(val)
	return "town"


func _play_bgm(track_name: String) -> void:
	if _current_bgm == track_name:
		return
	_current_bgm = track_name
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_bgm"):
		audio_mgr.call("play_bgm", track_name)


func _play_ui_sfx() -> void:
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", "ui")
	elif _sfx_ui != null and _sfx_ui.stream != null and not GameState.is_muted:
		_sfx_ui.play()


func _clear_active_scene() -> void:
	if _active_scene != null:
		_active_scene.queue_free()
		_active_scene = null


func _show_toast(message: String) -> void:
	_toast_label.text = message
	_toast_label.visible = true
	_toast_timer = 3.2
