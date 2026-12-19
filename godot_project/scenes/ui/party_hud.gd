class_name PartyHudUI
extends CanvasLayer

## Compact 640x360 Storybook-Ink Exploration HUD showing Aria & Kael HP/MP,
## Gold, Maple Tonics, Accessories, Boss Clear badge, tappable quick-action toolbar,
## and floating mobile/touch contextual [Action] button.

@export var hint_key: String = "HUD_HINT_TOWN"
@export var hint_text: String = ""

var _player: Player25D

@onready var _gold_label: Label = $StatusPanel/VBox/TopRow/GoldLabel as Label
@onready var _state_label: Label = $StatusPanel/VBox/TopRow/StateLabel as Label
@onready var _tonic_label: Label = $StatusPanel/VBox/TopRow/TonicLabel as Label
@onready var _aria_name_label: Label = $StatusPanel/VBox/AriaRow/NameLabel as Label
@onready var _aria_hp_bar: ProgressBar = $StatusPanel/VBox/AriaRow/HPBar as ProgressBar
@onready var _aria_hp_label: Label = $StatusPanel/VBox/AriaRow/HPBar/HPLabel as Label
@onready var _aria_mp_bar: ProgressBar = $StatusPanel/VBox/AriaRow/MPBar as ProgressBar
@onready var _aria_mp_label: Label = $StatusPanel/VBox/AriaRow/MPBar/MPLabel as Label
@onready var _kael_name_label: Label = $StatusPanel/VBox/KaelRow/NameLabel as Label
@onready var _kael_hp_bar: ProgressBar = $StatusPanel/VBox/KaelRow/HPBar as ProgressBar
@onready var _kael_hp_label: Label = $StatusPanel/VBox/KaelRow/HPBar/HPLabel as Label
@onready var _kael_mp_bar: ProgressBar = $StatusPanel/VBox/KaelRow/MPBar as ProgressBar
@onready var _kael_mp_label: Label = $StatusPanel/VBox/KaelRow/MPBar/MPLabel as Label
@onready var _hint_label: Label = $HintLabel as Label
@onready var _btn_save: Button = $QuickBar/BtnSave as Button
@onready var _btn_mute: Button = $QuickBar/BtnMute as Button
@onready var _btn_lang: Button = $QuickBar/BtnLang as Button
@onready var _btn_help: Button = $QuickBar/BtnHelp as Button
@onready var _action_button: Button = $ActionButton as Button


func _ready() -> void:
	_btn_save.pressed.connect(_on_save_pressed)
	_btn_mute.pressed.connect(_on_mute_pressed)
	_btn_lang.pressed.connect(_on_lang_pressed)
	_btn_help.pressed.connect(_on_help_pressed)
	_action_button.pressed.connect(_on_action_pressed)
	_action_button.visible = false

	EventBus.party_status_changed.connect(refresh)
	EventBus.locale_changed.connect(_on_locale_changed)
	EventBus.mute_toggled.connect(_on_mute_toggled)
	EventBus.interact_target_changed.connect(_on_interact_target_changed)
	refresh()


func _exit_tree() -> void:
	if EventBus.party_status_changed.is_connected(refresh):
		EventBus.party_status_changed.disconnect(refresh)
	if EventBus.locale_changed.is_connected(_on_locale_changed):
		EventBus.locale_changed.disconnect(_on_locale_changed)
	if EventBus.mute_toggled.is_connected(_on_mute_toggled):
		EventBus.mute_toggled.disconnect(_on_mute_toggled)
	if EventBus.interact_target_changed.is_connected(_on_interact_target_changed):
		EventBus.interact_target_changed.disconnect(_on_interact_target_changed)


func bind_player(player: Player25D) -> void:
	_player = player


func refresh() -> void:
	var gold_amt: int = int(GameState.get("gold")) if GameState.get("gold") != null else 50
	if _gold_label != null:
		_gold_label.text = "%dG" % gold_amt
	if _state_label != null:
		var badges: PackedStringArray = []
		if GameState.boss_defeated:
			badges.append(tr("HUD_CLEARED"))
		var eq: String = GameState.get_equip_badge_text()
		if not eq.is_empty():
			badges.append(eq)
		_state_label.text = " ".join(badges)
	if _tonic_label != null:
		_tonic_label.text = tr("HUD_TONIC_FMT") % GameState.tonic_count
	if _aria_name_label != null:
		_aria_name_label.text = tr("CHAR_ARIA")
	if _kael_name_label != null:
		_kael_name_label.text = tr("CHAR_KAEL")
	if _hint_label != null:
		_hint_label.text = tr(hint_key) if not hint_key.is_empty() else hint_text
	if _btn_save != null:
		_btn_save.text = tr("HUD_BTN_SAVE")
	if _btn_mute != null:
		_btn_mute.text = tr("HUD_BTN_UNMUTE") if GameState.is_muted else tr("HUD_BTN_MUTE")
	if _btn_lang != null:
		_btn_lang.text = tr("HUD_BTN_LANG")
	if _btn_help != null:
		_btn_help.text = tr("HUD_BTN_HELP")

	_update_hero_row("hero_aria", 110, 30, _aria_hp_bar, _aria_hp_label, _aria_mp_bar, _aria_mp_label)
	_update_hero_row("hero_kael", 90, 40, _kael_hp_bar, _kael_hp_label, _kael_mp_bar, _kael_mp_label)


func _on_locale_changed(_locale: String) -> void:
	refresh()


func _on_mute_toggled(_muted: bool) -> void:
	refresh()


func _on_interact_target_changed(action_label: String, available: bool) -> void:
	if _action_button == null:
		return
	_action_button.visible = available and not action_label.is_empty()
	if _action_button.visible:
		_action_button.text = "[E] %s" % action_label


func _on_action_pressed() -> void:
	if _player != null and is_instance_valid(_player):
		_player.trigger_nearest_interact()


func _on_save_pressed() -> void:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and save_mgr.has_method("save_game"):
		var ok: bool = bool(save_mgr.call("save_game"))
		_play_ui_sfx()
		EventBus.toast_requested.emit(tr("TOAST_SAVED") if ok else tr("TOAST_SAVE_FAILED"))


func _on_mute_pressed() -> void:
	GameState.toggle_mute()
	EventBus.toast_requested.emit(tr("TOAST_AUDIO_MUTED") if GameState.is_muted else tr("TOAST_AUDIO_ON"))


func _on_lang_pressed() -> void:
	GameState.toggle_locale()
	_play_ui_sfx()
	EventBus.toast_requested.emit(tr("TOAST_LANG_SWITCHED"))


func _on_help_pressed() -> void:
	EventBus.help_toggled.emit()


func _play_ui_sfx() -> void:
	var audio_mgr: Node = get_node_or_null("/root/AudioManager")
	if audio_mgr != null and audio_mgr.has_method("play_sfx"):
		audio_mgr.call("play_sfx", "ui")


func _update_hero_row(
	unit_id: String,
	fallback_max_hp: int,
	fallback_max_mp: int,
	hp_bar: ProgressBar,
	hp_lbl: Label,
	mp_bar: ProgressBar,
	mp_lbl: Label
) -> void:
	var max_hp: int = fallback_max_hp
	var max_mp: int = fallback_max_mp + GameState.get_bonus_max_mp()
	var bp: UnitData = _find_blueprint(unit_id)
	if bp != null:
		max_hp = bp.max_hp
		max_mp = GameState.get_effective_max_mp(bp)

	var cur_hp: int = max_hp
	var cur_mp: int = max_mp
	if GameState.has_method("get_unit_hp"):
		cur_hp = int(GameState.call("get_unit_hp", unit_id))
	elif unit_id == "hero_aria":
		cur_hp = GameState.hero_hp
	if GameState.has_method("get_unit_mp"):
		cur_mp = int(GameState.call("get_unit_mp", unit_id))
	elif unit_id == "hero_aria":
		cur_mp = GameState.hero_mp

	if hp_bar != null:
		hp_bar.max_value = float(max_hp)
		hp_bar.value = float(clampi(cur_hp, 0, max_hp))
	if hp_lbl != null:
		hp_lbl.text = "%d/%d" % [cur_hp, max_hp]
	if mp_bar != null:
		mp_bar.max_value = float(max_mp)
		mp_bar.value = float(clampi(cur_mp, 0, max_mp))
	if mp_lbl != null:
		mp_lbl.text = "%d/%d" % [cur_mp, max_mp]


func _find_blueprint(unit_id: String) -> UnitData:
	var party_val: Variant = GameState.get("party_blueprints")
	if party_val is Array:
		for item in party_val as Array:
			var u := item as UnitData
			if u != null and u.id == unit_id:
				return u
	if unit_id == "hero_aria":
		return GameState.hero_blueprint
	return null
