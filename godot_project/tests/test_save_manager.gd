extends GutTest

## Headless GUT test suite verifying SaveManager JSON persistence, GameState economy/party APIs,
## and AudioManager graceful no-op handling.

const TEST_SAVE_PATH := "user://gut_test_save_slot.json"
const CORRUPT_SAVE_PATH := "user://gut_test_corrupt_save.json"


func before_each() -> void:
	SaveManager.delete_save(TEST_SAVE_PATH)
	SaveManager.delete_save(CORRUPT_SAVE_PATH)
	GameState.reset_new_game()


func after_each() -> void:
	SaveManager.delete_save(TEST_SAVE_PATH)
	SaveManager.delete_save(CORRUPT_SAVE_PATH)
	GameState.reset_new_game()


func test_save_and_load_roundtrip_persists_all_state() -> void:
	assert_false(SaveManager.has_save(TEST_SAVE_PATH))

	GameState.party_hp["hero_aria"] = 77
	GameState.party_mp["hero_aria"] = 14
	GameState.party_hp["hero_kael"] = 63
	GameState.party_mp["hero_kael"] = 21
	GameState.tonic_count = 5
	GameState.gold = 145
	GameState.boss_defeated = true
	GameState.mark_pickup_opened("maple_cache")
	GameState.current_scene_id = "inn"
	GameState.player_town_pos = Vector2(312.5, 198.0)
	GameState.player_town_dir = 6

	assert_true(SaveManager.save_game(TEST_SAVE_PATH), "save_game must succeed.")
	assert_true(SaveManager.has_save(TEST_SAVE_PATH), "has_save must detect created save file.")

	# Reset to clean new-game defaults and confirm state diverged.
	GameState.reset_new_game()
	assert_eq(GameState.gold, 50)
	assert_eq(GameState.current_scene_id, "town")
	assert_false(GameState.boss_defeated)
	assert_false(GameState.is_pickup_opened("maple_cache"))

	# Reload and verify every single persisted field!
	assert_true(SaveManager.load_game(TEST_SAVE_PATH), "load_game must succeed.")
	assert_eq(GameState.get_unit_hp("hero_aria"), 77)
	assert_eq(GameState.get_unit_mp("hero_aria"), 14)
	assert_eq(GameState.get_unit_hp("hero_kael"), 63)
	assert_eq(GameState.get_unit_mp("hero_kael"), 21)
	assert_eq(GameState.hero_hp, 77, "Legacy hero_hp getter must stay synced with Aria.")
	assert_eq(GameState.tonic_count, 5)
	assert_eq(GameState.gold, 145)
	assert_true(GameState.boss_defeated)
	assert_true(GameState.is_pickup_opened("maple_cache"))
	assert_eq(GameState.current_scene_id, "inn")
	assert_almost_eq(GameState.player_town_pos.x, 312.5, 0.01)
	assert_almost_eq(GameState.player_town_pos.y, 198.0, 0.01)
	assert_eq(GameState.player_town_dir, 6)

	assert_true(SaveManager.delete_save(TEST_SAVE_PATH))
	assert_false(SaveManager.has_save(TEST_SAVE_PATH))


func test_save_manager_handles_missing_and_corrupt_files() -> void:
	assert_false(SaveManager.load_game(TEST_SAVE_PATH), "Missing file must return false.")

	var f: FileAccess = FileAccess.open(CORRUPT_SAVE_PATH, FileAccess.WRITE)
	assert_not_null(f)
	f.store_string("{not valid json!!!")
	f.close()
	assert_true(SaveManager.has_save(CORRUPT_SAVE_PATH))
	assert_false(SaveManager.load_game(CORRUPT_SAVE_PATH), "Corrupt JSON must fail cleanly.")


func test_game_state_economy_pickups_and_audio_manager_safe_noop() -> void:
	assert_eq(GameState.party_blueprints.size(), 2, "Party must contain Aria and Kael.")
	assert_eq(GameState.gold, 50)
	GameState.add_gold(30)
	assert_eq(GameState.gold, 80)
	assert_true(GameState.spend_gold(25))
	assert_eq(GameState.gold, 55)
	assert_false(GameState.spend_gold(999), "Overspending must be rejected.")
	assert_eq(GameState.gold, 55)

	var tonics_before: int = GameState.tonic_count
	assert_true(GameState.buy_tonic(25))
	assert_eq(GameState.tonic_count, tonics_before + 1)
	assert_eq(GameState.gold, 30)

	assert_false(GameState.is_pickup_opened("secret_chest"))
	GameState.mark_pickup_opened("secret_chest")
	assert_true(GameState.is_pickup_opened("secret_chest"))

	# AudioManager must gracefully no-op on unknown track/SFX names without erroring.
	AudioManager.play_sfx("missing_sfx_xyz")
	AudioManager.play_bgm("missing_bgm_xyz")
	AudioManager.stop_bgm()
	assert_eq(AudioManager.get_current_bgm(), "")
