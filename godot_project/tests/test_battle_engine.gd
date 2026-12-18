extends GutTest

## Headless GUT test suite verifying typed RPG Resources and pure BattleEngine rules.

var _hero: UnitData
var _boss: UnitData
var _tonic: ItemData
var _encounter: EncounterData


func before_each() -> void:
	_hero = load("res://data/units/hero_aria.tres") as UnitData
	_boss = load("res://data/units/boss_ironhorn.tres") as UnitData
	_tonic = load("res://data/items/healing_tonic.tres") as ItemData
	_encounter = load("res://data/encounters/ironhorn_duel.tres") as EncounterData


func test_typed_resources_schema_integrity() -> void:
	assert_not_null(_hero, "Hero UnitData must load cleanly.")
	assert_not_null(_boss, "Boss UnitData must load cleanly.")
	assert_not_null(_tonic, "Maple Tonic ItemData must load cleanly.")
	assert_not_null(_encounter, "Ironhorn EncounterData must load cleanly.")
	assert_gt(_hero.max_hp, 0)
	assert_eq(_hero.skills.size(), 3, "Hero should have Strike, Azure Tempest, Aegis Guard.")
	assert_eq(_boss.skills.size(), 2, "Boss should have Strike and Ironhorn Cleave.")
	assert_eq(_encounter.enemy.id, "boss_ironhorn")


func test_player_skill_damage_and_mp_rejection() -> void:
	var eng := BattleEngine.new()
	eng.setup(_hero, _boss, _tonic, 110, 4, 2, 100)
	assert_eq(eng.phase, BattleEngine.Phase.PLAYER_TURN)

	# Azure Tempest costs 8 MP, hero only has 4 MP -> must reject without advancing turn.
	var azure: SkillData = _hero.skills[1]
	assert_false(eng.can_use_skill(azure))
	var rej: Array[BattleEvent] = eng.execute_player_skill(azure)
	assert_eq(rej[0].type, BattleEvent.Type.ACTION_REJECTED)
	assert_eq(eng.phase, BattleEngine.Phase.PLAYER_TURN)

	# Basic Strike succeeds and transitions to ENEMY_TURN.
	var strike: SkillData = _hero.skills[0]
	var evs: Array[BattleEvent] = eng.execute_player_skill(strike)
	assert_eq(evs[0].type, BattleEvent.Type.ACTION_USED)
	assert_lt(eng.enemy_hp, _boss.max_hp)
	assert_eq(eng.phase, BattleEngine.Phase.ENEMY_TURN)


func test_aegis_guard_halves_damage_and_restores_mp() -> void:
	var eng_unshielded := BattleEngine.new()
	eng_unshielded.setup(_hero, _boss, _tonic, 110, 10, 1, 777)
	eng_unshielded.execute_player_skill(_hero.skills[0])
	eng_unshielded.execute_enemy_turn()
	var dmg_unshielded: int = 110 - eng_unshielded.hero_hp

	var eng_guarded := BattleEngine.new()
	eng_guarded.setup(_hero, _boss, _tonic, 110, 10, 1, 777)
	eng_guarded.execute_player_skill(_hero.skills[2]) # Aegis Guard (+6 MP)
	assert_eq(eng_guarded.hero_mp, 16)
	assert_true(eng_guarded.hero_guarding)
	eng_guarded.execute_enemy_turn()
	var dmg_guarded: int = 110 - eng_guarded.hero_hp

	assert_lt(dmg_guarded, dmg_unshielded, "Guarding must meaningfully reduce incoming enemy damage.")
	assert_false(eng_guarded.hero_guarding, "Guard stance must reset after enemy resolves.")


func test_tonic_healing_and_depletion() -> void:
	var eng := BattleEngine.new()
	eng.setup(_hero, _boss, _tonic, 40, 10, 1, 42)
	assert_true(eng.can_use_tonic())
	eng.execute_player_tonic()
	assert_eq(eng.hero_hp, 85)
	assert_eq(eng.hero_mp, 18)
	assert_eq(eng.tonic_count, 0)

	eng.execute_enemy_turn()
	assert_false(eng.can_use_tonic())
	var rej: Array[BattleEvent] = eng.execute_player_tonic()
	assert_eq(rej[0].type, BattleEvent.Type.ACTION_REJECTED)


func test_full_battle_reaches_victory_and_defeat_cleanly() -> void:
	# Victory simulation
	var eng_win := BattleEngine.new()
	eng_win.setup(_hero, _boss, _tonic, 110, 30, 3, 2026)
	var safety: int = 0
	while eng_win.phase == BattleEngine.Phase.PLAYER_TURN and safety < 30:
		if eng_win.hero_hp < 45 and eng_win.can_use_tonic():
			eng_win.execute_player_tonic()
		elif eng_win.can_use_skill(_hero.skills[1]):
			eng_win.execute_player_skill(_hero.skills[1])
		else:
			eng_win.execute_player_skill(_hero.skills[0])
		if eng_win.phase == BattleEngine.Phase.ENEMY_TURN:
			eng_win.execute_enemy_turn()
		safety += 1
	assert_eq(eng_win.phase, BattleEngine.Phase.VICTORY, "Hero with skills+tonics should defeat Sentinel.")

	# Defeat simulation (1 HP hero vs boss)
	var eng_lose := BattleEngine.new()
	eng_lose.setup(_hero, _boss, _tonic, 1, 0, 0, 99)
	eng_lose.execute_player_skill(_hero.skills[0])
	eng_lose.execute_enemy_turn()
	assert_eq(eng_lose.phase, BattleEngine.Phase.DEFEAT)


func test_retreat_transitions_cleanly() -> void:
	var eng := BattleEngine.new()
	eng.setup(_hero, _boss, _tonic, 100, 20, 2, 11)
	var evs: Array[BattleEvent] = eng.execute_player_retreat(true)
	assert_eq(eng.phase, BattleEngine.Phase.RETREATED)
	assert_eq(evs[0].type, BattleEvent.Type.BATTLE_RETREATED)
