extends GutTest

## Headless GUT test suite verifying typed RPG Resources and pure BattleEngine rules:
## Shield/Break, BP/Boost amplification, Boss Phase 2 Enrage & Telegraph, and core flows.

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
	assert_eq(_hero.skills.size(), 4, "Hero should have Strike, Azure Tempest, Aegis Guard, Frost Lance.")
	assert_eq(_boss.skills.size(), 2, "Boss should have Strike and Ironhorn Cleave.")
	assert_eq(_boss.max_shields, 3, "Boss should have 3 shields.")
	assert_true(_boss.is_weak_to(SkillData.Element.ARCANE), "Boss must be weak to Arcane.")
	assert_true(_boss.is_weak_to(SkillData.Element.FROST), "Boss must be weak to Frost.")
	assert_false(_boss.is_weak_to(SkillData.Element.BLADE), "Boss must not be weak to Blade.")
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
	eng_guarded.execute_player_skill(_hero.skills[2])  # Aegis Guard (+6 MP)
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


func test_weakness_shield_decrement_and_break_lifecycle() -> void:
	var eng := BattleEngine.new()
	eng.setup(_hero, _boss, _tonic, 110, 30, 3, 505)
	assert_eq(eng.enemy_shields, 3)
	assert_false(eng.enemy_broken)

	# Non-weakness (Blade Strike) must not reduce shields.
	eng.execute_player_skill(_hero.skills[0])
	assert_eq(eng.enemy_shields, 3, "Blade Strike is not a Sentinel weakness.")
	eng.execute_enemy_turn()

	# Frost Lance (FROST) cracks 1 shield (3 -> 2).
	var frost_evs: Array[BattleEvent] = eng.execute_player_skill(_hero.skills[3])
	assert_eq(eng.enemy_shields, 2, "Frost Lance should crack 1 shield.")
	assert_true(_has_event(frost_evs, BattleEvent.Type.SHIELD_DAMAGED))
	assert_false(eng.enemy_broken)
	eng.execute_enemy_turn()

	# Azure Tempest (ARCANE, 2 shield dmg) cracks remaining 2 shields -> BREAK!
	var hp_before_break_skip: int = eng.hero_hp
	var break_evs: Array[BattleEvent] = eng.execute_player_skill(_hero.skills[1])
	assert_eq(eng.enemy_shields, 0)
	assert_true(eng.enemy_broken, "Reaching 0 shields must trigger BROKEN state.")
	assert_true(_has_event(break_evs, BattleEvent.Type.ENEMY_BROKEN))

	# Enemy turn immediately after Break must skip attack (0 damage to hero) and remain broken.
	var stun_evs: Array[BattleEvent] = eng.execute_enemy_turn()
	assert_true(_has_event(stun_evs, BattleEvent.Type.ENEMY_STUNNED))
	assert_eq(eng.hero_hp, hp_before_break_skip, "Broken enemy must skip its attack.")
	assert_true(eng.enemy_broken, "Enemy must stay broken for hero's bonus punish turn.")

	# Hero attacks during Break; then on next enemy turn, shields recover back to 3.
	eng.execute_player_skill(_hero.skills[0])
	if eng.phase == BattleEngine.Phase.ENEMY_TURN:
		var rec_evs: Array[BattleEvent] = eng.execute_enemy_turn()
		assert_true(_has_event(rec_evs, BattleEvent.Type.ENEMY_RECOVERED))
		assert_false(eng.enemy_broken)
		assert_eq(eng.enemy_shields, _boss.max_shields, "Shields must recover after recovery.")


func test_break_deals_150_percent_damage() -> void:
	# Compare Blade Strike damage on an unbroken vs broken boss using identical RNG state.
	var eng_normal := BattleEngine.new()
	eng_normal.setup(_hero, _boss, _tonic, 110, 30, 3, 9001)
	var normal_evs: Array[BattleEvent] = eng_normal.execute_player_skill(_hero.skills[0])
	var normal_dmg: int = _get_event_amount(normal_evs, BattleEvent.Type.DAMAGE_DEALT)

	var eng_broken := BattleEngine.new()
	eng_broken.setup(_hero, _boss, _tonic, 110, 30, 3, 9001)
	eng_broken.enemy_broken = true
	eng_broken.enemy_shields = 0
	var broken_evs: Array[BattleEvent] = eng_broken.execute_player_skill(_hero.skills[0])
	var broken_dmg: int = _get_event_amount(broken_evs, BattleEvent.Type.DAMAGE_DEALT)

	assert_gt(broken_dmg, normal_dmg, "Break state must amplify damage.")
	var ratio: float = float(broken_dmg) / float(normal_dmg)
	assert_between(ratio, 1.42, 1.58, "Break damage multiplier should be ~1.5x.")


func test_bp_gain_cap_and_boost_amplification() -> void:
	var eng := BattleEngine.new()
	eng.setup(_hero, _boss, _tonic, 110, 30, 3, 404)
	assert_eq(eng.hero_bp, 1, "Hero starts with 1 BP.")

	# Gain +1 BP per turn up to MAX_BP = 3.
	eng.execute_player_skill(_hero.skills[2])  # Guard
	eng.execute_enemy_turn()
	assert_eq(eng.hero_bp, 2)
	eng.execute_player_skill(_hero.skills[2])  # Guard
	eng.execute_enemy_turn()
	assert_eq(eng.hero_bp, 3)
	eng.execute_player_skill(_hero.skills[2])  # Guard
	eng.execute_enemy_turn()
	assert_eq(eng.hero_bp, BattleEngine.MAX_BP, "BP must cap at MAX_BP (3).")

	# Boosted Blade Strike deals ~1.5x damage and consumes 1 BP.
	var eng_base := BattleEngine.new()
	eng_base.setup(_hero, _boss, _tonic, 110, 30, 3, 1234)
	var base_evs: Array[BattleEvent] = eng_base.execute_player_skill(_hero.skills[0], false)
	var base_dmg: int = _get_event_amount(base_evs, BattleEvent.Type.DAMAGE_DEALT)

	var eng_boost := BattleEngine.new()
	eng_boost.setup(_hero, _boss, _tonic, 110, 30, 3, 1234)
	assert_true(eng_boost.toggle_boost())
	var boost_evs: Array[BattleEvent] = eng_boost.execute_player_skill(_hero.skills[0])
	var boost_dmg: int = _get_event_amount(boost_evs, BattleEvent.Type.DAMAGE_DEALT)
	assert_true(_has_event(boost_evs, BattleEvent.Type.BOOST_USED))
	assert_eq(eng_boost.hero_bp, 0, "Using Boost must consume 1 BP.")
	assert_false(eng_boost.boost_armed, "Boost flag must reset after action.")
	assert_gt(boost_dmg, base_dmg, "Boosted attack must deal more damage than unboosted.")

	# Boosted Azure Tempest deals 2 + 1 = 3 shield damage -> 1-shot Break!
	var eng_one_break := BattleEngine.new()
	eng_one_break.setup(_hero, _boss, _tonic, 110, 30, 3, 321)
	eng_one_break.set_boost_armed(true)
	var one_break_evs: Array[BattleEvent] = eng_one_break.execute_player_skill(_hero.skills[1])
	assert_eq(eng_one_break.enemy_shields, 0, "Boosted Azure Tempest should crack all 3 shields.")
	assert_true(eng_one_break.enemy_broken)
	assert_true(_has_event(one_break_evs, BattleEvent.Type.ENEMY_BROKEN))


func test_boss_phase2_enrage_and_telegraph_cadence() -> void:
	var eng := BattleEngine.new()
	eng.setup(_hero, _boss, _tonic, 110, 30, 3, 808)
	# Bring boss just above 50% HP so next non-breaking Blade Strike drops it < 50%.
	eng.enemy_hp = 75
	var p2_evs: Array[BattleEvent] = eng.execute_player_skill(_hero.skills[0])
	assert_lt(eng.enemy_hp * 2, _boss.max_hp, "Boss should now be below 50% HP.")
	assert_true(eng.enemy_enraged, "Boss must enter Phase 2 enrage below 50% HP.")
	assert_true(_has_event(p2_evs, BattleEvent.Type.BOSS_ENRAGED))

	# After enemy resolves turn, next player turn must display Ironhorn Cleave telegraph!
	var next_turn_evs: Array[BattleEvent] = eng.execute_enemy_turn()
	assert_true(eng.enemy_telegraphing, "Enraged unbroken boss must telegraph Ironhorn Cleave.")
	assert_true(_has_event(next_turn_evs, BattleEvent.Type.BOSS_TELEGRAPH))
	assert_eq(eng.get_telegraph_skill_name(), "Ironhorn Cleave")

	# Breaking a telegraphing boss cancels the telegraph and skips the cleave!
	eng.set_boost_armed(true)
	eng.execute_player_skill(_hero.skills[1])  # Boosted Azure Tempest -> instant Break!
	assert_true(eng.enemy_broken)
	assert_false(eng.enemy_telegraphing, "Breaking boss must cancel telegraphed cleave.")

	# Separate check: letting telegraphed cleave fire resets telegraph for one breather turn.
	var eng_cleave := BattleEngine.new()
	eng_cleave.setup(_hero, _boss, _tonic, 110, 30, 3, 808)
	eng_cleave.enemy_hp = 60
	eng_cleave.enemy_enraged = true
	eng_cleave.enemy_telegraphing = true
	eng_cleave.execute_player_skill(_hero.skills[2])  # Guard against telegraphed cleave
	var cleave_evs: Array[BattleEvent] = eng_cleave.execute_enemy_turn()
	assert_true(cleave_evs[0].label.contains("Ironhorn Cleave"), "Telegraphed turn must execute Ironhorn Cleave.")
	assert_false(eng_cleave.enemy_telegraphing, "Breather turn after enraged cleave must not telegraph.")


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


func test_consecutive_break_recovery_and_rebreak_cycles() -> void:
	var durable_boss: UnitData = _boss.duplicate() as UnitData
	durable_boss.max_hp = 500
	var eng := BattleEngine.new()
	eng.setup(_hero, durable_boss, _tonic, 110, 30, 3, 616)

	# Cycle 1: Boosted Azure Tempest breaks all 3 shields -> enemy skips turn -> recovers on next turn.
	eng.set_boost_armed(true)
	eng.execute_player_skill(_hero.skills[1])
	assert_true(eng.enemy_broken)
	var hp_c1: int = eng.hero_hp
	var stun1: Array[BattleEvent] = eng.execute_enemy_turn()
	assert_true(_has_event(stun1, BattleEvent.Type.ENEMY_STUNNED))
	assert_eq(eng.hero_hp, hp_c1, "Cycle 1 Break must skip enemy attack.")
	eng.execute_player_skill(_hero.skills[0])
	var rec1: Array[BattleEvent] = eng.execute_enemy_turn()
	assert_true(_has_event(rec1, BattleEvent.Type.ENEMY_RECOVERED))
	assert_false(eng.enemy_broken)
	assert_eq(eng.enemy_shields, 3)

	# Cycle 2: Boosted Azure Tempest re-breaks all 3 shields cleanly -> second stun skip works!
	assert_gte(eng.hero_bp, 1, "Hero should have regenerated BP for a second Boost Break.")
	eng.set_boost_armed(true)
	var rebreak_evs: Array[BattleEvent] = eng.execute_player_skill(_hero.skills[1])
	assert_true(_has_event(rebreak_evs, BattleEvent.Type.ENEMY_BROKEN))
	assert_true(eng.enemy_broken)
	var hp_c2: int = eng.hero_hp
	var stun2: Array[BattleEvent] = eng.execute_enemy_turn()
	assert_true(_has_event(stun2, BattleEvent.Type.ENEMY_STUNNED))
	assert_eq(eng.hero_hp, hp_c2, "Cycle 2 Break must also skip enemy attack.")


func test_negative_and_zero_stats_damage_clamping() -> void:
	var fragile_enemy: UnitData = _boss.duplicate() as UnitData
	fragile_enemy.defense = -50
	var zero_def_enemy: UnitData = _boss.duplicate() as UnitData
	zero_def_enemy.defense = 0

	var eng_neg := BattleEngine.new()
	eng_neg.setup(_hero, fragile_enemy, _tonic, 110, 30, 1, 777)
	var neg_evs: Array[BattleEvent] = eng_neg.execute_player_skill(_hero.skills[0])

	var eng_zero := BattleEngine.new()
	eng_zero.setup(_hero, zero_def_enemy, _tonic, 110, 30, 1, 777)
	var zero_evs: Array[BattleEvent] = eng_zero.execute_player_skill(_hero.skills[0])

	assert_eq(
		_get_event_amount(neg_evs, BattleEvent.Type.DAMAGE_DEALT),
		_get_event_amount(zero_evs, BattleEvent.Type.DAMAGE_DEALT),
		"Negative defense must clamp to 0 instead of amplifying damage."
	)

	var armored_enemy: UnitData = _boss.duplicate() as UnitData
	armored_enemy.defense = 999
	var eng_tank := BattleEngine.new()
	eng_tank.setup(_hero, armored_enemy, _tonic, 110, 30, 1, 777)
	var tank_evs: Array[BattleEvent] = eng_tank.execute_player_skill(_hero.skills[0])
	assert_eq(
		_get_event_amount(tank_evs, BattleEvent.Type.DAMAGE_DEALT),
		2,
		"Minimum combat damage must clamp to 2."
	)


func test_battle_stage_popup_stagger_shadows_and_theme() -> void:
	var scene: PackedScene = load("res://scenes/battle/battle_stage.tscn") as PackedScene
	assert_not_null(scene)
	var stage: BattleStage = scene.instantiate() as BattleStage
	stage.setup_encounter(_encounter)
	add_child_autofree(stage)

	var hero_shadow: Sprite2D = stage.get_node("Arena/HeroShadow") as Sprite2D
	var enemy_shadow: Sprite2D = stage.get_node("Arena/EnemyShadow") as Sprite2D
	assert_not_null(hero_shadow.texture, "Hero dais contact shadow texture must be generated.")
	assert_not_null(enemy_shadow.texture, "Enemy dais contact shadow texture must be generated.")

	var bottom_bar: PanelContainer = stage.get_node("BattleUI/BottomBar") as PanelContainer
	assert_not_null(bottom_bar.theme, "BattleStage BottomBar must bind shared Storybook-Ink theme.")

	var p1: Label = stage.spawn_combat_popup(false, "WEAK! -3S", Color.GOLD, 12)
	var p2: Label = stage.spawn_combat_popup(false, "BREAK!!", Color.YELLOW, 17)
	var p3: Label = stage.spawn_combat_popup(false, "-67!", Color.CYAN, 14)
	assert_gte(absf(p1.position.y - p2.position.y), 20.0, "WEAK and BREAK popups must not overlap.")
	assert_gte(absf(p2.position.y - p3.position.y), 20.0, "BREAK and damage popups must not overlap.")
	assert_gte(p3.position.y, BattleStage.POPUP_MIN_Y, "Stacked popups must stay below TopBanner.")


func _has_event(events: Array[BattleEvent], target_type: BattleEvent.Type) -> bool:
	for ev in events:
		if ev.type == target_type:
			return true
	return false


func _get_event_amount(events: Array[BattleEvent], target_type: BattleEvent.Type) -> int:
	for ev in events:
		if ev.type == target_type:
			return ev.amount
	return 0
