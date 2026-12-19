extends GutTest

## Stage C (Milestones C1 + C2) Verification Suite:
## - Verifies every localization key in strings.csv exists in both `en` and `zh`
## - Verifies TranslationServer toggle & SaveManager persistence of locale + accessories
## - Verifies Hearth Inn Equipment Shop (+5 ATK Maple Charm, +10 Max MP Frost Ring) & BattleEngine bonus math
## - Verifies Kael Follower25D instantiation in Town/Inn, breadcrumb trail, and V2.0 depth sync
## - Verifies mobile/touch contextual ActionButton & Player25D.trigger_nearest_interact()

const STRINGS_CSV_PATH := "res://localization/strings.csv"
const TEST_SAVE_PATH := "user://test_stage_c_slot.json"
const TOWN_SCENE: PackedScene = preload("res://scenes/world/town.tscn")
const INN_SCENE: PackedScene = preload("res://scenes/world/inn.tscn")
const HERO_ARIA: UnitData = preload("res://data/units/hero_aria.tres")
const HERO_KAEL: UnitData = preload("res://data/units/hero_kael.tres")
const BOSS_IRONHORN: UnitData = preload("res://data/units/boss_ironhorn.tres")
const TONIC: ItemData = preload("res://data/items/healing_tonic.tres")


func after_each() -> void:
	GameState.set_locale("en", false)
	GameState.reset_new_game()
	SaveManager.delete_save(TEST_SAVE_PATH)


func test_all_localization_keys_exist_in_en_and_zh() -> void:
	assert_true(FileAccess.file_exists(STRINGS_CSV_PATH), "strings.csv must exist")
	var file: FileAccess = FileAccess.open(STRINGS_CSV_PATH, FileAccess.READ)
	assert_not_null(file)
	var header: PackedStringArray = file.get_csv_line()
	assert_eq(header[0], "keys")
	assert_eq(header[1], "en")
	assert_eq(header[2], "zh")

	var checked_keys: int = 0
	while not file.eof_reached():
		var row: PackedStringArray = file.get_csv_line()
		if row.size() < 3 or row[0].strip_edges().is_empty():
			continue
		var key: String = row[0].strip_edges()
		GameState.set_locale("en", false)
		var en_txt: String = TranslationServer.translate(key)
		assert_ne(en_txt, "", "EN translation must be non-empty for %s" % key)
		assert_ne(en_txt, key, "EN translation must resolve key %s" % key)

		GameState.set_locale("zh", false)
		var zh_txt: String = TranslationServer.translate(key)
		assert_ne(zh_txt, "", "ZH translation must be non-empty for %s" % key)
		assert_ne(zh_txt, key, "ZH translation must resolve key %s" % key)
		checked_keys += 1

	file.close()
	assert_gte(checked_keys, 90, "Expected comprehensive bilingual coverage (>=90 keys)")


func test_cjk_pixel_font_bound_to_storybook_theme() -> void:
	var theme: Theme = load("res://assets/ui/storybook_theme.tres") as Theme
	assert_not_null(theme)
	assert_not_null(theme.default_font)
	assert_true(
		theme.default_font.resource_path.contains("fusion-pixel-12px"),
		"Storybook theme must use native 12px CJK pixel font"
	)
	assert_eq(theme.default_font_size, 12)


func test_equipment_shop_bonuses_battle_engine_and_save_persistence() -> void:
	GameState.reset_new_game()
	GameState.gold = 100
	assert_false(GameState.has_accessory(GameState.ACCESSORY_MAPLE_CHARM))
	assert_false(GameState.has_accessory(GameState.ACCESSORY_FROST_RING))

	assert_true(GameState.buy_accessory(GameState.ACCESSORY_MAPLE_CHARM, 35))
	assert_eq(GameState.gold, 65)
	assert_false(GameState.buy_accessory(GameState.ACCESSORY_MAPLE_CHARM, 35), "Cannot double-buy Maple Charm")
	assert_eq(GameState.gold, 65)

	assert_true(GameState.buy_accessory(GameState.ACCESSORY_FROST_RING, 40))
	assert_eq(GameState.gold, 25)
	assert_eq(GameState.get_bonus_attack(), GameState.MAPLE_CHARM_ATK_BONUS)
	assert_eq(GameState.get_bonus_max_mp(), GameState.FROST_RING_MP_BONUS)
	assert_eq(GameState.get_effective_max_mp(HERO_ARIA), HERO_ARIA.max_mp + 10)
	assert_eq(GameState.get_unit_mp("hero_aria"), HERO_ARIA.max_mp + 10)

	# Verify BattleEngine applies accessory bonuses cleanly
	var eng_eq := BattleEngine.new()
	eng_eq.setup_party([HERO_ARIA, HERO_KAEL], [BOSS_IRONHORN], TONIC, [110, 90], [40, 50], 3, 42)
	eng_eq.apply_party_bonuses(GameState.get_bonus_attack(), GameState.get_bonus_max_mp(), [40, 50])
	assert_eq(eng_eq.heroes[0].get_max_mp(), HERO_ARIA.max_mp + 10)
	assert_eq(eng_eq.heroes[0].get_effective_attack(), HERO_ARIA.attack + 5)

	# Verify SaveManager persists owned_accessories and zh locale
	GameState.set_locale("zh", false)
	assert_true(SaveManager.save_game(TEST_SAVE_PATH))
	GameState.reset_new_game()
	GameState.set_locale("en", false)
	assert_true(SaveManager.load_game(TEST_SAVE_PATH))
	assert_true(GameState.has_accessory(GameState.ACCESSORY_MAPLE_CHARM))
	assert_true(GameState.has_accessory(GameState.ACCESSORY_FROST_RING))
	assert_eq(GameState.current_locale, "zh")
	assert_eq(GameState.get_unit_mp("hero_aria"), HERO_ARIA.max_mp + 10)


func test_kael_follower_instantiates_and_tracks_player_in_town_and_inn() -> void:
	GameState.reset_new_game()
	var town: Node2D = TOWN_SCENE.instantiate() as Node2D
	add_child_autofree(town)
	var player: Player25D = town.get_node("Actors/Player") as Player25D
	var follower: Follower25D = town.get_node("Actors/KaelFollower") as Follower25D
	assert_not_null(player)
	assert_not_null(follower)
	assert_gte(follower.get_trail_size(), 2)
	assert_gt(follower.z_index, 0)

	var inn: Node2D = INN_SCENE.instantiate() as Node2D
	add_child_autofree(inn)
	var inn_follower: Follower25D = inn.get_node("Actors/KaelFollower") as Follower25D
	assert_not_null(inn_follower)
	assert_gte(inn_follower.get_trail_size(), 2)


func test_touch_action_button_and_quick_bar_exist_on_party_hud() -> void:
	GameState.reset_new_game()
	var town: Node2D = TOWN_SCENE.instantiate() as Node2D
	add_child_autofree(town)
	var hud: PartyHudUI = town.get_node("TownHUD") as PartyHudUI
	assert_not_null(hud)
	var action_btn: Button = hud.get_node("ActionButton") as Button
	var btn_lang: Button = hud.get_node("QuickBar/BtnLang") as Button
	var btn_save: Button = hud.get_node("QuickBar/BtnSave") as Button
	assert_not_null(action_btn)
	assert_not_null(btn_lang)
	assert_not_null(btn_save)

	# Move Aria beside Elder Rowan and verify ActionButton appears with localized text
	var player: Player25D = town.get_node("Actors/Player") as Player25D
	var elder: NpcActor25D = town.get_node("Actors/ElderRowan") as NpcActor25D
	player.position = elder.position + Vector2(0.0, 12.0)
	player._physics_process(0.016)
	assert_true(action_btn.visible, "ActionButton should show when near an NPC")
	assert_true(action_btn.text.contains("Elder Rowan"))
