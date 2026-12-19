class_name PartyHudUI
extends CanvasLayer

## Compact 640x360 Storybook-Ink Exploration HUD showing Aria & Kael HP/MP,
## Gold, Maple Tonics, Boss Clear badge, and top-right shortcut hints.

@export var hint_text: String = "[F5] Save | [H] Help | [L] Layers | [2] Boss"

@onready var _gold_label: Label = $StatusPanel/VBox/TopRow/GoldLabel as Label
@onready var _state_label: Label = $StatusPanel/VBox/TopRow/StateLabel as Label
@onready var _tonic_label: Label = $StatusPanel/VBox/TopRow/TonicLabel as Label
@onready var _aria_hp_bar: ProgressBar = $StatusPanel/VBox/AriaRow/HPBar as ProgressBar
@onready var _aria_hp_label: Label = $StatusPanel/VBox/AriaRow/HPBar/HPLabel as Label
@onready var _aria_mp_bar: ProgressBar = $StatusPanel/VBox/AriaRow/MPBar as ProgressBar
@onready var _aria_mp_label: Label = $StatusPanel/VBox/AriaRow/MPBar/MPLabel as Label
@onready var _kael_hp_bar: ProgressBar = $StatusPanel/VBox/KaelRow/HPBar as ProgressBar
@onready var _kael_hp_label: Label = $StatusPanel/VBox/KaelRow/HPBar/HPLabel as Label
@onready var _kael_mp_bar: ProgressBar = $StatusPanel/VBox/KaelRow/MPBar as ProgressBar
@onready var _kael_mp_label: Label = $StatusPanel/VBox/KaelRow/MPBar/MPLabel as Label
@onready var _hint_label: Label = $HintLabel as Label


func _ready() -> void:
	if _hint_label != null and not hint_text.is_empty():
		_hint_label.text = hint_text
	EventBus.party_status_changed.connect(refresh)
	refresh()


func _exit_tree() -> void:
	if EventBus.party_status_changed.is_connected(refresh):
		EventBus.party_status_changed.disconnect(refresh)


func refresh() -> void:
	var gold_amt: int = int(GameState.get("gold")) if GameState.get("gold") != null else 50
	if _gold_label != null:
		_gold_label.text = "%dG" % gold_amt
	if _state_label != null:
		_state_label.text = "[Cleared]" if GameState.boss_defeated else ""
	if _tonic_label != null:
		_tonic_label.text = "Tonic x%d" % GameState.tonic_count

	_update_hero_row("hero_aria", 110, 30, _aria_hp_bar, _aria_hp_label, _aria_mp_bar, _aria_mp_label)
	_update_hero_row("hero_kael", 90, 40, _kael_hp_bar, _kael_hp_label, _kael_mp_bar, _kael_mp_label)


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
	var max_mp: int = fallback_max_mp
	var bp: UnitData = _find_blueprint(unit_id)
	if bp != null:
		max_hp = bp.max_hp
		max_mp = bp.max_mp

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
