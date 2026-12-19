extends Node

## JSON Save/Load Manager persisting party HP/MP, tonics, gold, accessories, locale,
## flags, pickups, and scene location.
## Supports an optional override_path parameter for deterministic headless GUT unit testing.

const DEFAULT_SAVE_PATH := "user://save_slot_1.json"
const SAVE_VERSION: int = 2


func has_save(override_path: String = "") -> bool:
	var path: String = _resolve_path(override_path)
	return FileAccess.file_exists(path)


func save_game(override_path: String = "") -> bool:
	var path: String = _resolve_path(override_path)
	var payload: Dictionary = {
		"version": SAVE_VERSION,
		"party_hp": GameState.party_hp.duplicate(),
		"party_mp": GameState.party_mp.duplicate(),
		"tonic_count": GameState.tonic_count,
		"gold": GameState.gold,
		"boss_defeated": GameState.boss_defeated,
		"glade_patrol_cleared": GameState.glade_patrol_cleared,
		"cascade_boss_defeated": GameState.cascade_boss_defeated,
		"opened_pickups": GameState.opened_pickups.duplicate(),
		"owned_accessories": GameState.owned_accessories.duplicate(),
		"locale": GameState.current_locale,
		"current_scene_id": GameState.current_scene_id,
		"player_town_pos": {
			"x": GameState.player_town_pos.x,
			"y": GameState.player_town_pos.y,
		},
		"player_town_dir": GameState.player_town_dir,
	}
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		EventBus.save_completed.emit(false)
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	EventBus.save_completed.emit(true)
	return true


func load_game(override_path: String = "") -> bool:
	var path: String = _resolve_path(override_path)
	if not FileAccess.file_exists(path):
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var raw_text: String = file.get_as_text()
	file.close()

	var json := JSON.new()
	if json.parse(raw_text) != OK:
		return false
	if not (json.data is Dictionary):
		return false
	var data: Dictionary = json.data as Dictionary

	GameState.owned_accessories.clear()
	var saved_acc: Variant = data.get("owned_accessories", [])
	if saved_acc is Array:
		for acc in saved_acc as Array:
			var aid: String = str(acc)
			if not aid.is_empty() and not GameState.owned_accessories.has(aid):
				GameState.owned_accessories.append(aid)

	var saved_hp: Dictionary = data.get("party_hp", {}) as Dictionary
	var saved_mp: Dictionary = data.get("party_mp", {}) as Dictionary
	for unit in GameState.party_blueprints:
		var max_m: int = GameState.get_effective_max_mp(unit)
		var hp_val: int = int(saved_hp.get(unit.id, unit.max_hp))
		var mp_val: int = int(saved_mp.get(unit.id, max_m))
		GameState.party_hp[unit.id] = clampi(hp_val, 1, unit.max_hp)
		GameState.party_mp[unit.id] = clampi(mp_val, 0, max_m)

	GameState.tonic_count = maxi(int(data.get("tonic_count", 3)), 0)
	GameState.gold = maxi(int(data.get("gold", 50)), 0)
	GameState.boss_defeated = bool(data.get("boss_defeated", false))
	GameState.glade_patrol_cleared = bool(data.get("glade_patrol_cleared", false))
	GameState.cascade_boss_defeated = bool(data.get("cascade_boss_defeated", false))

	GameState.opened_pickups.clear()
	var saved_pickups: Variant = data.get("opened_pickups", [])
	if saved_pickups is Array:
		for item in saved_pickups as Array:
			var pid: String = str(item)
			if not pid.is_empty() and not GameState.opened_pickups.has(pid):
				GameState.opened_pickups.append(pid)
	GameState.set_meta("maple_cache_claimed", GameState.is_pickup_opened("maple_cache"))

	var saved_locale: String = str(data.get("locale", ""))
	if saved_locale == "en" or saved_locale == "zh":
		GameState.set_locale(saved_locale, true)

	var scene_id: String = str(data.get("current_scene_id", "town"))
	GameState.current_scene_id = scene_id if scene_id in ["town", "inn", "glade"] else "town"

	var pos_data: Variant = data.get("player_town_pos", {})
	if pos_data is Dictionary:
		var pd: Dictionary = pos_data as Dictionary
		GameState.player_town_pos = Vector2(
			float(pd.get("x", GameState.DEFAULT_TOWN_POS.x)),
			float(pd.get("y", GameState.DEFAULT_TOWN_POS.y))
		)
	else:
		GameState.player_town_pos = GameState.DEFAULT_TOWN_POS
	GameState.player_town_dir = clampi(int(data.get("player_town_dir", 3)), 0, 7)

	EventBus.party_status_changed.emit()
	return true


func delete_save(override_path: String = "") -> bool:
	var path: String = _resolve_path(override_path)
	if not FileAccess.file_exists(path):
		return false
	var abs_path: String = ProjectSettings.globalize_path(path)
	return DirAccess.remove_absolute(abs_path) == OK


func _resolve_path(override_path: String) -> String:
	return DEFAULT_SAVE_PATH if override_path.is_empty() else override_path
