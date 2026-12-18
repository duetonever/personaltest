extends Node

## Persistent vertical-slice runtime state + Dialogue Manager callable helpers.

const HERO_DATA_PATH := "res://data/units/hero_aria.tres"
const BOSS_ENCOUNTER_PATH := "res://data/encounters/ironhorn_duel.tres"
const TONIC_DATA_PATH := "res://data/items/healing_tonic.tres"

var hero_blueprint: UnitData
var boss_encounter: EncounterData
var hero_hp: int = 100
var hero_mp: int = 30
var tonic_count: int = 3
var boss_defeated: bool = false
var player_town_pos: Vector2 = Vector2(210.0, 212.0)
var player_town_dir: int = 3
var is_muted: bool = false
var atmosphere_enabled: bool = true
var input_locked: bool = false


func _ready() -> void:
	_load_defaults()


func _load_defaults() -> void:
	hero_blueprint = load(HERO_DATA_PATH) as UnitData
	boss_encounter = load(BOSS_ENCOUNTER_PATH) as EncounterData
	if hero_blueprint != null:
		hero_hp = hero_blueprint.max_hp
		hero_mp = hero_blueprint.max_mp
	tonic_count = 3


func get_tonic_item() -> ItemData:
	return load(TONIC_DATA_PATH) as ItemData


func heal_party() -> void:
	if hero_blueprint != null:
		hero_hp = hero_blueprint.max_hp
		hero_mp = hero_blueprint.max_mp
	tonic_count = maxi(tonic_count, 3)
	EventBus.party_status_changed.emit()
	EventBus.toast_requested.emit("Aria fully rested! HP/MP & Tonics restored.")


func add_tonics(amount: int = 1) -> void:
	if amount <= 0:
		return
	tonic_count += amount
	EventBus.party_status_changed.emit()


func start_boss_battle() -> void:
	if boss_encounter == null:
		boss_encounter = load(BOSS_ENCOUNTER_PATH) as EncounterData
	if boss_encounter != null:
		EventBus.battle_requested.emit(boss_encounter)


func apply_battle_result(remaining_hp: int, remaining_mp: int, remaining_tonics: int, victory: bool) -> void:
	hero_hp = clampi(remaining_hp, 1, hero_blueprint.max_hp if hero_blueprint else 100)
	hero_mp = clampi(remaining_mp, 0, hero_blueprint.max_mp if hero_blueprint else 30)
	tonic_count = maxi(remaining_tonics, 0)
	if victory:
		boss_defeated = true
	EventBus.party_status_changed.emit()


func toggle_mute() -> void:
	is_muted = not is_muted
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		AudioServer.set_bus_mute(bus_idx, is_muted)
	EventBus.mute_toggled.emit(is_muted)


func toggle_atmosphere() -> void:
	atmosphere_enabled = not atmosphere_enabled
	EventBus.atmosphere_toggled.emit(atmosphere_enabled)
