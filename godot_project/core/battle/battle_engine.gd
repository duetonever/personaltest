class_name BattleEngine
extends RefCounted

## Pure-logic turn-based RPG state machine & combat rules engine.
## Zero Node or SceneTree dependencies: 100% deterministic & headless unit-testable via GUT.

enum Phase {
	INIT,
	PLAYER_TURN,
	ENEMY_TURN,
	VICTORY,
	DEFEAT,
	RETREATED,
}

var phase: Phase = Phase.INIT
var turn_number: int = 1

var hero_data: UnitData
var enemy_data: UnitData
var tonic_data: ItemData

var hero_hp: int = 100
var hero_mp: int = 30
var hero_guarding: bool = false
var tonic_count: int = 3

var enemy_hp: int = 100
var enemy_mp: int = 20
var enemy_guarding: bool = false

var _rng := RandomNumberGenerator.new()


func setup(
	p_hero: UnitData,
	p_enemy: UnitData,
	p_tonic: ItemData,
	start_hp: int,
	start_mp: int,
	start_tonics: int,
	rng_seed: int = 1337
) -> Array[BattleEvent]:
	hero_data = p_hero
	enemy_data = p_enemy
	tonic_data = p_tonic
	hero_hp = clampi(start_hp, 1, p_hero.max_hp)
	hero_mp = clampi(start_mp, 0, p_hero.max_mp)
	hero_guarding = false
	tonic_count = maxi(start_tonics, 0)

	enemy_hp = p_enemy.max_hp
	enemy_mp = p_enemy.max_mp
	enemy_guarding = false

	turn_number = 1
	_rng.seed = rng_seed
	phase = Phase.PLAYER_TURN

	var events: Array[BattleEvent] = [
		BattleEvent.create(
			BattleEvent.Type.TURN_STARTED,
			true,
			false,
			"Turn %d — %s's command!" % [turn_number, hero_data.display_name]
		)
	]
	return events


func can_use_skill(skill: SkillData) -> bool:
	return phase == Phase.PLAYER_TURN and skill != null and hero_mp >= skill.mp_cost


func can_use_tonic() -> bool:
	return phase == Phase.PLAYER_TURN and tonic_data != null and tonic_count > 0


func execute_player_skill(skill: SkillData) -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	if phase != Phase.PLAYER_TURN:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Not player turn."))
		return events
	if skill == null or hero_mp < skill.mp_cost:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Not enough MP!"))
		return events

	hero_guarding = false
	hero_mp -= skill.mp_cost
	events.append(
		BattleEvent.create(
			BattleEvent.Type.ACTION_USED,
			true,
			false,
			"%s uses %s!" % [hero_data.display_name, skill.display_name],
			0,
			skill.vfx_color
		)
	)

	match skill.kind:
		SkillData.Kind.GUARD:
			hero_guarding = true
			var gained_mp: int = mini(skill.flat_bonus, hero_data.max_mp - hero_mp)
			hero_mp += gained_mp
			events.append(
				BattleEvent.create(
					BattleEvent.Type.GUARD_RAISED,
					true,
					true,
					"%s raises Aegis Guard!" % hero_data.display_name,
					0,
					skill.vfx_color
				)
			)
			if gained_mp > 0:
				events.append(
					BattleEvent.create(
						BattleEvent.Type.MP_RESTORED,
						true,
						true,
						"+%d MP" % gained_mp,
						gained_mp,
						Color(0.45, 0.78, 1.0, 1.0)
					)
				)
		SkillData.Kind.HEAL:
			var heal_amt: int = mini(skill.flat_bonus, hero_data.max_hp - hero_hp)
			hero_hp += heal_amt
			events.append(
				BattleEvent.create(
					BattleEvent.Type.HEAL_APPLIED,
					true,
					true,
					"+%d HP" % heal_amt,
					heal_amt,
					skill.vfx_color
				)
			)
		_:
			var dmg: int = _compute_damage(hero_data.attack, enemy_data.defense, skill, enemy_guarding)
			enemy_hp = maxi(enemy_hp - dmg, 0)
			events.append(
				BattleEvent.create(
					BattleEvent.Type.DAMAGE_DEALT,
					true,
					false,
					"-%d" % dmg,
					dmg,
					skill.vfx_color
				)
			)

	if enemy_hp <= 0:
		phase = Phase.VICTORY
		events.append(
			BattleEvent.create(
				BattleEvent.Type.BATTLE_WON,
				true,
				false,
				"Victory! %s defeated!" % enemy_data.display_name,
				0,
				Color(1.0, 0.88, 0.38, 1.0)
			)
		)
	else:
		phase = Phase.ENEMY_TURN
	return events


func execute_player_tonic() -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	if not can_use_tonic():
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "No Maple Tonics left!"))
		return events

	hero_guarding = false
	tonic_count -= 1
	events.append(
		BattleEvent.create(
			BattleEvent.Type.ACTION_USED,
			true,
			true,
			"%s drinks %s!" % [hero_data.display_name, tonic_data.display_name],
			0,
			tonic_data.vfx_color
		)
	)
	var hp_gain: int = mini(tonic_data.heal_hp, hero_data.max_hp - hero_hp)
	hero_hp += hp_gain
	events.append(
		BattleEvent.create(
			BattleEvent.Type.HEAL_APPLIED,
			true,
			true,
			"+%d HP" % hp_gain,
			hp_gain,
			tonic_data.vfx_color
		)
	)
	var mp_gain: int = mini(tonic_data.restore_mp, hero_data.max_mp - hero_mp)
	hero_mp += mp_gain
	if mp_gain > 0:
		events.append(
			BattleEvent.create(
				BattleEvent.Type.MP_RESTORED,
				true,
				true,
				"+%d MP" % mp_gain,
				mp_gain,
				Color(0.45, 0.78, 1.0, 1.0)
			)
		)
	phase = Phase.ENEMY_TURN
	return events


func execute_player_retreat(can_retreat: bool) -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	if phase != Phase.PLAYER_TURN or not can_retreat:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Cannot retreat!"))
		return events
	phase = Phase.RETREATED
	events.append(
		BattleEvent.create(
			BattleEvent.Type.BATTLE_RETREATED,
			true,
			true,
			"%s retreats safely to Mossbrook." % hero_data.display_name
		)
	)
	return events


func execute_enemy_turn() -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	if phase != Phase.ENEMY_TURN:
		return events

	enemy_guarding = false
	var chosen: SkillData = _pick_enemy_skill()
	enemy_mp = maxi(enemy_mp - chosen.mp_cost, 0)
	events.append(
		BattleEvent.create(
			BattleEvent.Type.ACTION_USED,
			false,
			true,
			"%s unleashes %s!" % [enemy_data.display_name, chosen.display_name],
			0,
			chosen.vfx_color
		)
	)

	var dmg: int = _compute_damage(enemy_data.attack, hero_data.defense, chosen, hero_guarding)
	hero_hp = maxi(hero_hp - dmg, 0)
	hero_guarding = false
	events.append(
		BattleEvent.create(
			BattleEvent.Type.DAMAGE_DEALT,
			false,
			true,
			"-%d" % dmg,
			dmg,
			chosen.vfx_color
		)
	)

	if hero_hp <= 0:
		phase = Phase.DEFEAT
		events.append(
			BattleEvent.create(
				BattleEvent.Type.BATTLE_LOST,
				false,
				true,
				"%s fell in battle... Returning to the inn." % hero_data.display_name,
				0,
				Color(0.95, 0.35, 0.35, 1.0)
			)
		)
	else:
		turn_number += 1
		phase = Phase.PLAYER_TURN
		events.append(
			BattleEvent.create(
				BattleEvent.Type.TURN_STARTED,
				true,
				false,
				"Turn %d — %s's command!" % [turn_number, hero_data.display_name]
			)
		)
	return events


func _pick_enemy_skill() -> SkillData:
	# Deterministic boss cadence: every 2nd turn use heavy skill if MP permits.
	if enemy_data.skills.size() > 1 and turn_number % 2 == 0:
		var heavy: SkillData = enemy_data.skills[1]
		if enemy_mp >= heavy.mp_cost:
			return heavy
	return enemy_data.skills[0]


func _compute_damage(atk: int, target_def: int, skill: SkillData, target_guarding: bool) -> int:
	var variance: float = _rng.randf_range(0.94, 1.06)
	var raw: float = (float(atk) * skill.power_multiplier + float(skill.flat_bonus)) * variance
	var mitigated: float = raw - float(target_def) * 0.55
	if target_guarding:
		mitigated *= 0.5
	return maxi(int(round(mitigated)), 2)
