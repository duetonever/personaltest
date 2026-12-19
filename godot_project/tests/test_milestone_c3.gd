extends GutTest

## Milestone C3 Contract & Unit Tests:
## - Reusable Prop25D auto z_index, V2.0 depth shader binding & grounded ContactShadow
## - Morning Cascade Glade (3rd map) Walk SDF / Depth V2 / Water SDF / KaelFollower / Town portal
## - Second Boss (Cascade Warden) & Glade Patrol combat encounters + SaveManager glade persistence
## - Bilingual EN/ZH translation coverage for all Milestone C3 keys

const GLADE_SCENE_PATH := "res://scenes/world/glade.tscn"
const TOWN_SCENE_PATH := "res://scenes/world/town.tscn"
const CASCADE_ENC_PATH := "res://data/encounters/cascade_warden_trial.tres"
const PATROL_ENC_PATH := "res://data/encounters/glade_imp_patrol.tres"
const TEST_SAVE_PATH := "user://gut_test_c3_save.json"

const C3_LOCALE_KEYS: Array[String] = [
	"PROMPT_ENTER_GLADE",
	"TOAST_ENTERED_GLADE",
	"CHAR_GLADE_PATROL",
	"CHAR_CASCADE_WARDEN",
	"CHAR_CASCADE_WARDEN_SHORT",
	"SKILL_TIDAL_SURGE",
	"DLG_GLADE_PATROL_1",
	"DLG_GLADE_PATROL_OPT_FIGHT",
	"DLG_GLADE_PATROL_OPT_LEAVE",
	"DLG_GLADE_PATROL_LEAVE",
	"DLG_CASCADE_POST_1",
	"DLG_CASCADE_OPT_REMATCH",
	"DLG_CASCADE_OPT_REST",
	"DLG_CASCADE_REST_DONE",
	"DLG_CASCADE_PRE_1",
	"DLG_CASCADE_OPT_FIGHT",
	"DLG_CASCADE_FIGHT_LINE",
	"DLG_CASCADE_OPT_PREP",
	"DLG_CASCADE_PREP_LINE",
]


func after_each() -> void:
	SaveManager.delete_save(TEST_SAVE_PATH)
	GameState.reset_new_game()
	GameState.set_locale("en", false)


func test_prop_25d_auto_sort_and_depth_binding() -> void:
	var prop := Prop25D.new()
	prop.prop_id = "test_shrine"
	prop.prop_preset = "waterfall_shrine"
	prop.position = Vector2(506.0, 182.0)
	prop.enable_shadow = true
	prop.enable_glow = true
	add_child_autofree(prop)

	var depth_tex := load("res://assets/world/glade/depth_v2.png") as Texture2D
	assert_not_null(depth_tex, "glade depth_v2.png should load")
	prop.bind_layers(null, depth_tex)

	assert_eq(prop.z_index, 182, "Prop25D should auto-compute z_index from foot_y")
	var sp := prop.get_node_or_null("Sprite2D") as Sprite2D
	assert_not_null(sp, "Prop25D should create Sprite2D")
	assert_not_null(sp.texture, "Prop25D preset should generate a valid texture")
	assert_not_null(prop.get_node_or_null("ContactShadow"), "Prop25D should create ContactShadow")
	assert_not_null(prop.get_node_or_null("PropGlow"), "Prop25D should create PropGlow when enabled")


func test_glade_scene_and_town_portal_contract() -> void:
	var town_packed := load(TOWN_SCENE_PATH) as PackedScene
	assert_not_null(town_packed, "town.tscn should load")
	var town := town_packed.instantiate()
	add_child_autofree(town)
	var town_layers := town.get_node("SceneLayers25D") as SceneLayers25D
	var glade_portal := town.get_node_or_null("Actors/GladeTrailPortal") as WorldPortal25D
	assert_not_null(glade_portal, "town.tscn must contain GladeTrailPortal")
	assert_eq(glade_portal.target_scene_id, "glade", "GladeTrailPortal must target glade")
	assert_true(
		town_layers.is_walkable(glade_portal.position),
		"GladeTrailPortal position in town must be walkable"
	)

	var glade_packed := load(GLADE_SCENE_PATH) as PackedScene
	assert_not_null(glade_packed, "glade.tscn should load")
	var glade := glade_packed.instantiate()
	add_child_autofree(glade)
	var layers := glade.get_node("SceneLayers25D") as SceneLayers25D
	assert_not_null(layers.walk_texture, "Glade must have walk_sdf.png")
	assert_not_null(layers.depth_texture, "Glade must have depth_v2.png")
	assert_not_null(layers.water_texture, "Glade must have water_sdf.png")
	assert_not_null(glade.get_node_or_null("Actors/KaelFollower"), "Glade must include KaelFollower")

	var props_root := glade.get_node_or_null("Props") as Node2D
	assert_not_null(props_root, "Glade must have Props container")
	assert_gte(props_root.get_child_count(), 4, "Glade should place at least 4 Prop25D prefabs")

	var player := glade.get_node("Actors/Player") as Player25D
	var patrol := glade.get_node("Actors/GladePatrolImp") as NpcActor25D
	var boss := glade.get_node("Actors/CascadeWarden") as NpcActor25D
	var back_portal := glade.get_node("Actors/TownTrailPortal") as WorldPortal25D
	assert_true(layers.is_walkable(player.position), "Glade player spawn must be walkable")
	assert_true(layers.is_walkable(patrol.position), "Glade patrol imp spawn must be walkable")
	assert_true(layers.is_walkable(boss.position), "Glade Cascade Warden position must be walkable")
	assert_true(layers.is_walkable(back_portal.position), "Glade TownTrailPortal must be walkable")
	assert_eq(back_portal.target_scene_id, "town", "TownTrailPortal must return to town")


func test_cascade_boss_and_patrol_encounters_and_save_persistence() -> void:
	var cascade_enc := load(CASCADE_ENC_PATH) as EncounterData
	var patrol_enc := load(PATROL_ENC_PATH) as EncounterData
	assert_not_null(cascade_enc, "cascade_warden_trial.tres must load")
	assert_not_null(patrol_enc, "glade_imp_patrol.tres must load")
	assert_eq(cascade_enc.victory_flag, "cascade_boss_defeated")
	assert_eq(patrol_enc.victory_flag, "glade_patrol_cleared")

	var engine := BattleEngine.new()
	var tonic := GameState.get_tonic_item()
	engine.setup_party(GameState.party_blueprints, cascade_enc.enemies, tonic, [110, 88], [30, 42], 3, 42)
	assert_eq(engine.enemies.size(), 2, "Cascade trial should spawn Thorn Imp + Cascade Warden")
	var warden: BattleCombatant = engine.enemies[1]
	assert_eq(warden.data.id, "boss_cascade_warden")
	assert_eq(warden.shields, 4, "Cascade Warden should start with 4 Shields")

	GameState.current_scene_id = "glade"
	GameState.apply_party_battle_result(
		{"hero_aria": 95, "hero_kael": 74},
		{"hero_aria": 18, "hero_kael": 22},
		2,
		true,
		120,
		"cascade_boss_defeated"
	)
	assert_true(GameState.cascade_boss_defeated, "cascade_boss_defeated flag must be set")
	assert_false(GameState.boss_defeated, "Defeating Cascade Warden should not overwrite Ironhorn flag")

	assert_true(SaveManager.save_game(TEST_SAVE_PATH), "SaveManager should save glade state")
	GameState.reset_new_game()
	assert_true(SaveManager.load_game(TEST_SAVE_PATH), "SaveManager should load glade state")
	assert_eq(GameState.current_scene_id, "glade", "Loaded scene_id should preserve glade")
	assert_true(GameState.cascade_boss_defeated, "Loaded save should preserve cascade_boss_defeated")


func test_c3_bilingual_keys_present_in_en_and_zh() -> void:
	for loc in ["en", "zh"]:
		GameState.set_locale(loc, false)
		for key in C3_LOCALE_KEYS:
			var translated: String = TranslationServer.translate(key)
			assert_ne(translated, key, "Missing %s translation for C3 key: %s" % [loc, key])
			assert_false(translated.strip_edges().is_empty(), "Empty %s translation for %s" % [loc, key])
