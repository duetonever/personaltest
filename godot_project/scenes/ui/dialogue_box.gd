class_name DialogueBoxUI
extends CanvasLayer

## Pixel-art 640x360 RPG Dialogue UI powered by Godot Dialogue Manager.

const CHARS_PER_SEC: float = 48.0

var _resource: DialogueResource
var _current_line: DialogueLine
var _is_open: bool = false
var _typing: bool = false
var _char_accum: float = 0.0
var _awaiting_choice: bool = false

@onready var _panel: PanelContainer = $Root/DialogPanel as PanelContainer
@onready var _speaker_label: Label = $Root/DialogPanel/Margin/VBox/SpeakerLabel as Label
@onready var _body_label: RichTextLabel = $Root/DialogPanel/Margin/VBox/BodyLabel as RichTextLabel
@onready var _choices_box: VBoxContainer = $Root/DialogPanel/Margin/VBox/ChoicesBox as VBoxContainer
@onready var _hint_label: Label = $Root/DialogPanel/Margin/VBox/HintLabel as Label


func _ready() -> void:
	_panel.visible = false
	EventBus.dialogue_requested.connect(start_dialogue)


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


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return
	var advance_pressed: bool = event.is_action_pressed("interact")
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not _awaiting_choice:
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
	var next_line: DialogueLine = await DialogueManager.get_next_dialogue_line(_resource, line_key, [GameState])
	if next_line == null:
		_close()
		return

	_current_line = next_line
	_speaker_label.text = next_line.character if not next_line.character.is_empty() else "Narrator"
	_body_label.text = next_line.text
	_body_label.visible_characters = 0
	_char_accum = 0.0
	_typing = true
	_hint_label.text = "[E / Enter] ..."


func _finish_typing() -> void:
	_typing = false
	_body_label.visible_characters = -1
	if _current_line != null and not _current_line.responses.is_empty():
		_show_choices(_current_line.responses)
	else:
		_hint_label.text = "[E / Enter / Click] Continue"


func _show_choices(responses: Array) -> void:
	_clear_choices()
	_awaiting_choice = true
	_hint_label.text = "Select an option:"
	for idx in range(responses.size()):
		var resp: DialogueResponse = responses[idx] as DialogueResponse
		if resp == null or not resp.is_allowed:
			continue
		var btn := Button.new()
		btn.text = "> " + resp.text
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 11)
		btn.pressed.connect(_on_choice_selected.bind(resp.next_id))
		_choices_box.add_child(btn)
		if idx == 0:
			btn.grab_focus()


func _on_choice_selected(next_id: String) -> void:
	_advance_to(next_id)


func _clear_choices() -> void:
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
