class_name DialogueBoxUI
extends CanvasLayer

## Pixel-art 640x360 RPG Dialogue UI powered by Godot Dialogue Manager.
## Supports bilingual ZH/EN speaker/hint translation, keyboard, mouse, and touch controls.

const CHARS_PER_SEC: float = 48.0
const SPEAKER_KEYS: Dictionary = {
	"Elder Rowan": "CHAR_ELDER_ROWAN",
	"Innkeeper Rowan": "CHAR_INNKEEPER_ROWAN",
	"Ironhorn Sentinel": "CHAR_IRONHORN",
	"Cascade Warden": "CHAR_CASCADE_WARDEN",
	"Thorn Imp Patrol": "CHAR_GLADE_PATROL",
	"Narrator": "CHAR_NARRATOR",
	"Ranger's Note": "CHAR_RANGER_NOTE",
	"Aria": "CHAR_ARIA",
	"Kael": "CHAR_KAEL",
}

var _resource: DialogueResource
var _current_line: DialogueLine
var _is_open: bool = false
var _typing: bool = false
var _char_accum: float = 0.0
var _last_blip_char: int = -1
var _awaiting_choice: bool = false
var _choice_buttons: Array[Button] = []
var _choice_texts: Array[String] = []
var _choice_next_ids: Array[String] = []
var _selected_choice_idx: int = 0

@onready var _panel: PanelContainer = $Root/DialogPanel as PanelContainer
@onready var _speaker_label: Label = $Root/DialogPanel/Margin/VBox/SpeakerLabel as Label
@onready var _body_label: RichTextLabel = $Root/DialogPanel/Margin/VBox/BodyLabel as RichTextLabel
@onready var _choices_box: VBoxContainer = $Root/DialogPanel/Margin/VBox/ChoicesBox as VBoxContainer
@onready var _hint_label: Label = $Root/DialogPanel/Margin/VBox/HintLabel as Label


func _ready() -> void:
	_panel.visible = false
	EventBus.dialogue_requested.connect(start_dialogue)


func _exit_tree() -> void:
	if EventBus.dialogue_requested.is_connected(start_dialogue):
		EventBus.dialogue_requested.disconnect(start_dialogue)


func start_dialogue(dialogue_path: String, title: String) -> void:
	if _is_open:
		return
	var loaded: Resource = load(dialogue_path)
	if loaded is DialogueResource:
		_resource = loaded as DialogueResource
	elif FileAccess.file_exists(dialogue_path):
		var raw: String = FileAccess.get_file_as_string(dialogue_path)
		_resource = DialogueManager.create_resource_from_text(raw) as DialogueResource
	if _resource == null:
		push_error("Failed to load dialogue resource: %s" % dialogue_path)
		return

	_is_open = true
	GameState.input_locked = true
	_panel.visible = true
	EventBus.dialogue_started.emit()
	_advance_to(title)


func _process(delta: float) -> void:
	if not _is_open or not _typing:
		return
	_char_accum += delta * CHARS_PER_SEC
	var target_chars: int = int(floor(_char_accum))
	if target_chars >= _body_label.get_total_character_count():
		_finish_typing()
	else:
		_body_label.visible_characters = target_chars
		if target_chars > _last_blip_char + 2:
			_last_blip_char = target_chars
			_play_sfx("blip")


func _input(event: InputEvent) -> void:
	if not _is_open or not _awaiting_choice or _typing or _choice_buttons.is_empty():
		return
	if event.is_action_pressed("ui_up") or event.is_action_pressed("move_up"):
		_select_choice((_selected_choice_idx - 1 + _choice_buttons.size()) % _choice_buttons.size())
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_down") or event.is_action_pressed("move_down"):
		_select_choice((_selected_choice_idx + 1) % _choice_buttons.size())
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		var idx: int = clampi(_selected_choice_idx, 0, _choice_next_ids.size() - 1)
		_on_choice_selected(_choice_next_ids[idx])


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return
	var advance_pressed: bool = event.is_action_pressed("interact")
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not _awaiting_choice:
			advance_pressed = true
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			GameState.mark_touch_input()
			if not _awaiting_choice:
				advance_pressed = true
	if not advance_pressed:
		return

	get_viewport().set_input_as_handled()
	if _typing:
		_finish_typing()
	elif not _awaiting_choice and _current_line != null:
		_advance_to(_current_line.next_id)


func _advance_to(line_key: String) -> void:
	_clear_choices()
	_awaiting_choice = false
	var states: Array = [GameState]
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null:
		states.append(save_mgr)
	var next_line: DialogueLine = await DialogueManager.get_next_dialogue_line(_resource, line_key, states)
	if not is_inside_tree() or not _is_open:
		return
	if next_line == null:
		_close()
		return

	_current_line = next_line
	var raw_speaker: String = next_line.character if not next_line.character.is_empty() else "Narrator"
	_speaker_label.text = _localize_speaker(raw_speaker)
	_body_label.text = next_line.text
	_body_label.visible_characters = 0
	_char_accum = 0.0
	_last_blip_char = -1
	_typing = true
	_hint_label.text = tr("DLG_HINT_TYPING")


func _localize_speaker(raw_speaker: String) -> String:
	if SPEAKER_KEYS.has(raw_speaker):
		return tr(str(SPEAKER_KEYS[raw_speaker]))
	return raw_speaker


func _finish_typing() -> void:
	_typing = false
	_body_label.visible_characters = -1
	if _current_line != null and not _current_line.responses.is_empty():
		_show_choices(_current_line.responses)
	else:
		_hint_label.text = tr("DLG_HINT_CONTINUE")


func _show_choices(responses: Array) -> void:
	_clear_choices()
	_awaiting_choice = true
	_hint_label.text = tr("DLG_HINT_CHOICE")
	for idx in range(responses.size()):
		var resp: DialogueResponse = responses[idx] as DialogueResponse
		if resp == null or not resp.is_allowed:
			continue
		var choice_idx: int = _choice_buttons.size()
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0.0, 20.0)
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(_on_choice_selected.bind(resp.next_id))
		btn.mouse_entered.connect(_select_choice.bind(choice_idx))
		btn.focus_entered.connect(_on_choice_focused.bind(choice_idx))
		_choices_box.add_child(btn)
		_choice_buttons.append(btn)
		_choice_texts.append(resp.text)
		_choice_next_ids.append(resp.next_id)
	if not _choice_buttons.is_empty():
		_select_choice(0)


func _select_choice(idx: int) -> void:
	if _choice_buttons.is_empty():
		return
	_selected_choice_idx = clampi(idx, 0, _choice_buttons.size() - 1)
	_refresh_choice_labels()
	_choice_buttons[_selected_choice_idx].grab_focus()


func _on_choice_focused(idx: int) -> void:
	if idx < 0 or idx >= _choice_buttons.size():
		return
	if _selected_choice_idx != idx:
		_selected_choice_idx = idx
		_refresh_choice_labels()


func _refresh_choice_labels() -> void:
	for i in range(_choice_buttons.size()):
		var prefix: String = "> " if i == _selected_choice_idx else "  "
		_choice_buttons[i].text = prefix + _choice_texts[i]


func _on_choice_selected(next_id: String) -> void:
	if not _awaiting_choice:
		return
	_awaiting_choice = false
	_play_sfx("ui")
	_advance_to(next_id)


func _play_sfx(sfx_name: String) -> void:
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", sfx_name)


func _clear_choices() -> void:
	_choice_buttons.clear()
	_choice_texts.clear()
	_choice_next_ids.clear()
	_selected_choice_idx = 0
	for child in _choices_box.get_children():
		child.queue_free()


func _close() -> void:
	_is_open = false
	_typing = false
	_awaiting_choice = false
	_current_line = null
	_clear_choices()
	_panel.visible = false
	GameState.input_locked = false
	EventBus.dialogue_ended.emit()
