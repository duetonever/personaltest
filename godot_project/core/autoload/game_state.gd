extends Node

## Persistent vertical-slice runtime state + Dialogue Manager callable helpers.
## Tracks multi-hero party (Aria & Kael), gold, tonics, opened pickups, and active scene.

const HERO_ARIA_PATH := "res://data/units/hero_aria.tres"
const HERO_KAEL_PATH := "res://data/units/hero_kael.tres"
const HERO_DATA_PATH := HERO_ARIA_PATH
const BOSS_ENCOUNTER_PATH := "res://data/encounters/ironhorn_duel.tres"
const TONIC_DATA_PATH := "res://data/items/healing_tonic.tres"
const DEFAULT_TOWN_POS := Vector2(210.0, 212.0)

var hero_blueprint: UnitData
var party_blueprints: Array[UnitData] = []
var boss_encounter: EncounterData
var party_hp: Dictionary = {}
var party_mp: Dictionary = {}
var tonic_count: int = 3
var gold: int = 50
var boss_defeated: bool = false
var opened_pickups: Array[String] = []
var current_scene_id: String = "town"
var player_town_pos: Vector2 = DEFAULT_TOWN_POS
var player_town_dir: int = 3
var is_muted: bool = false
var atmosphere_enabled: bool = true
var input_locked: bool = false

var hero_hp: int:
	get:
		return int(party_hp.get("hero_aria", 110))
	set(value):
		var max_h: int = hero_blueprint.max_hp if hero_blueprint != null else 110
		party_hp["hero_aria"] = clampi(value, 0, max_h)

var hero_mp: int:
	get:
		return int(party_mp.get("hero_aria", 30))
	set(value):
		var max_m: int = hero_blueprint.max_mp if hero_blueprint != null else 30
		party_mp["hero_aria"] = clampi(value, 0, max_m)


func _ready() -> void:
	_load_defaults()


func _load_defaults() -> void:
	hero_blueprint = load(HERO_ARIA_PATH) as UnitData
	party_blueprints.clear()
	if hero_blueprint != null:
		party_blueprints.append(hero_blueprint)
	if ResourceLoader.exists(HERO_KAEL_PATH):
		var kael: UnitData = load(HERO_KAEL_PATH) as UnitData
		if kael != null:
			party_blueprints.append(kael)

	boss_encounter = load(BOSS_ENCOUNTER_PATH) as EncounterData
	_fill_party_stats()
	tonic_count = 3
	gold = 50
	boss_defeated = false
	opened_pickups.clear()
	current_scene_id = "town"
	player_town_pos = DEFAULT_TOWN_POS
	player_town_dir = 3


func _fill_party_stats() -> void:
	party_hp.clear()
	party_mp.clear()
	for unit in party_blueprints:
		party_hp[unit.id] = unit.max_hp
		party_mp[unit.id] = unit.max_mp
	if party_blueprints.is_empty():
		party_hp["hero_aria"] = 110
		party_mp["hero_aria"] = 30


func get_tonic_item() -> ItemData:
	return load(TONIC_DATA_PATH) as ItemData


func get_unit_hp(unit_id: String) -> int:
	return int(party_hp.get(unit_id, 0))


func get_unit_mp(unit_id: String) -> int:
	return int(party_mp.get(unit_id, 0))


func get_party_hp_list() -> Array[int]:
	var result: Array[int] = []
	for unit in party_blueprints:
		result.append(int(party_hp.get(unit.id, unit.max_hp)))
	return result


func get_party_mp_list() -> Array[int]:
	var result: Array[int] = []
	for unit in party_blueprints:
		result.append(int(party_mp.get(unit.id, unit.max_mp)))
	return result


func heal_party() -> void:
	for unit in party_blueprints:
		party_hp[unit.id] = unit.max_hp
		party_mp[unit.id] = unit.max_mp
	if party_blueprints.is_empty():
		hero_hp = 110
		hero_mp = 30
	tonic_count = maxi(tonic_count, 3)
	EventBus.party_status_changed.emit()
	EventBus.toast_requested.emit("Party rested! Aria & Kael HP/MP & Tonics restored.")


func add_tonics(amount: int = 1) -> void:
	if amount <= 0:
		return
	tonic_count += amount
	EventBus.party_status_changed.emit()


func add_gold(amount: int) -> void:
	if amount <= 0:
		return
	gold += amount
	EventBus.party_status_changed.emit()


func spend_gold(amount: int) -> bool:
	if amount < 0 or gold < amount:
		return false
	gold -= amount
	EventBus.party_status_changed.emit()
	return true


func buy_tonic(cost: int = 25) -> bool:
	if not spend_gold(cost):
		EventBus.toast_requested.emit("Not enough Gold (%dG needed)." % cost)
		return false
	tonic_count += 1
	EventBus.party_status_changed.emit()
	EventBus.toast_requested.emit("Purchased Maple Tonic (-%dG)!" % cost)
	return true


func mark_pickup_opened(pickup_id: String) -> void:
	if pickup_id.is_empty():
		return
	if not opened_pickups.has(pickup_id):
		opened_pickups.append(pickup_id)
	if pickup_id == "maple_cache":
		set_meta("maple_cache_claimed", true)
	EventBus.party_status_changed.emit()


func is_pickup_opened(pickup_id: String) -> bool:
	if opened_pickups.has(pickup_id):
		return true
	if pickup_id == "maple_cache" and bool(get_meta("maple_cache_claimed", false)):
		return true
	return false


func reset_new_game() -> void:
	_load_defaults()
	set_meta("maple_cache_claimed", false)
	input_locked = false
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


func apply_party_battle_result(
	hp_map: Dictionary,
	mp_map: Dictionary,
	remaining_tonics: int,
	victory: bool,
	gold_reward: int = 0
) -> void:
	for unit in party_blueprints:
		var rem_hp: int = int(hp_map.get(unit.id, unit.max_hp))
		var rem_mp: int = int(mp_map.get(unit.id, unit.max_mp))
		party_hp[unit.id] = clampi(rem_hp, 1, unit.max_hp)
		party_mp[unit.id] = clampi(rem_mp, 0, unit.max_mp)
	tonic_count = maxi(remaining_tonics, 0)
	if victory:
		boss_defeated = true
		if gold_reward > 0:
			gold += gold_reward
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
