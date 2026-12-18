class_name BattleEngine
extends RefCounted

## Pure-logic turn-based RPG state machine & combat rules engine.
## Zero Node or SceneTree dependencies: 100% deterministic & headless unit-testable via GUT.
## Supports Octopath-inspired Shield/Break, Boost Points (BP), and Boss Phase 2 Telegraphing.

enum Phase {
	INIT,
	PLAYER_TURN,
	ENEMY_TURN,
	VICTORY,
	DEFEAT,
	RETREATED,
}

const MAX_BP: int = 3
const BREAK_DAMAGE_MULTIPLIER: float = 1.5
const BOOST_POWER_MULTIPLIER: float = 1.5
const ENRAGE_CLEAVE_MULTIPLIER: float = 1.2

var phase: Phase = Phase.INIT
var turn_number: int = 1

var hero_data: UnitData
var enemy_data: UnitData
var tonic_data: ItemData

var hero_hp: int = 100
var hero_mp: int = 30
var hero_bp: int = 1
var hero_guarding: bool = false
var boost_armed: bool = false
var tonic_count: int = 3

var enemy_hp: int = 100
var enemy_mp: int = 20
var enemy_shields: int = 0
var enemy_broken: bool = false
var enemy_enraged: bool = false
var enemy_telegraphing: bool = false
var enemy_guarding: bool = false

var _rng := RandomNumberGenerator.new()
var _break_skip_pending: bool = false
var _just_used_telegraphed_cleave: bool = false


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
	hero_bp = 1
	hero_guarding = false
	boost_armed = false
	tonic_count = maxi(start_tonics, 0)

	enemy_hp = p_enemy.max_hp
	enemy_mp = p_enemy.max_mp
	enemy_shields = maxi(p_enemy.max_shields, 0)
	enemy_broken = false
	enemy_enraged = false
	enemy_telegraphing = false
	enemy_guarding = false
	_break_skip_pending = false
	_just_used_telegraphed_cleave = false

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


func can_boost() -> bool:
	return phase == Phase.PLAYER_TURN and hero_bp >= 1


func toggle_boost() -> bool:
	if not can_boost():
		boost_armed = false
		return false
	boost_armed = not boost_armed
	return boost_armed


func set_boost_armed(enabled: bool) -> void:
	boost_armed = enabled and can_boost()


func get_telegraph_skill_name() -> String:
	if not enemy_telegraphing or enemy_data == null:
		return ""
	if enemy_data.skills.size() > 1:
		return enemy_data.skills[1].display_name
	if not enemy_data.skills.is_empty():
		return enemy_data.skills[0].display_name
	return "Heavy Strike"


func execute_player_skill(skill: SkillData, use_boost: bool = false) -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	if phase != Phase.PLAYER_TURN:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Not player turn."))
		return events
	if skill == null or hero_mp < skill.mp_cost:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Not enough MP!"))
		return events

	var is_offensive: bool = skill.kind == SkillData.Kind.PHYSICAL or skill.kind == SkillData.Kind.ARCANE
	var boosted: bool = is_offensive and (use_boost or boost_armed) and hero_bp >= 1
	boost_armed = false
	hero_guarding = false
	hero_mp -= skill.mp_cost
	if boosted:
		hero_bp -= 1

	var action_label: String = (
		"[BOOST] %s uses %s!" % [hero_data.display_name, skill.display_name]
		if boosted
		else "%s uses %s!" % [hero_data.display_name, skill.display_name]
	)
	events.append(
		BattleEvent.create(
			BattleEvent.Type.ACTION_USED,
			true,
			false if is_offensive else true,
			action_label,
			0,
			skill.vfx_color
		)
	)
	if boosted:
		events.append(
			BattleEvent.create(
				BattleEvent.Type.BOOST_USED,
				true,
				true,
				"BOOST!",
				1,
				Color(1.0, 0.86, 0.32, 1.0)
			)
		)

	match skill.kind:
		SkillData.Kind.GUARD:
			_resolve_guard(skill, events)
		SkillData.Kind.HEAL:
			_resolve_heal(skill, events)
		_:
			_resolve_player_attack(skill, boosted, events)

	if enemy_hp <= 0:
		phase = Phase.VICTORY
		enemy_telegraphing = false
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

	boost_armed = false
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
	boost_armed = false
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

	if enemy_broken and _break_skip_pending:
		_break_skip_pending = false
		hero_guarding = false
		events.append(
			BattleEvent.create(
				BattleEvent.Type.ENEMY_STUNNED,
				false,
				false,
				"%s is BROKEN and loses its turn!" % enemy_data.display_name,
				0,
				Color(1.0, 0.88, 0.34, 1.0)
			)
		)
		_advance_to_player_turn(events)
		return events

	if enemy_broken and not _break_skip_pending:
		enemy_broken = false
		enemy_shields = maxi(enemy_data.max_shields, 0)
		events.append(
			BattleEvent.create(
				BattleEvent.Type.ENEMY_RECOVERED,
				false,
				false,
				"%s recovers! Shields restored (%d)." % [enemy_data.display_name, enemy_shields],
				enemy_shields,
				Color(0.84, 0.76, 1.0, 1.0)
			)
		)

	enemy_guarding = false
	var using_telegraphed: bool = enemy_telegraphing
	var chosen: SkillData = _pick_enemy_skill(using_telegraphed)
	enemy_mp = maxi(enemy_mp - chosen.mp_cost, 0)
	enemy_telegraphing = false
	_just_used_telegraphed_cleave = using_telegraphed

	var attack_label: String = (
		"[ENRAGED] %s unleashes %s!" % [enemy_data.display_name, chosen.display_name]
		if using_telegraphed
		else "%s unleashes %s!" % [enemy_data.display_name, chosen.display_name]
	)
	events.append(
		BattleEvent.create(
			BattleEvent.Type.ACTION_USED,
			false,
			true,
			attack_label,
			0,
			chosen.vfx_color
		)
	)

	var dmg: int = _compute_damage(
		enemy_data.attack,
		hero_data.defense,
		chosen,
		hero_guarding,
		false,
		false,
		using_telegraphed
	)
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
		_advance_to_player_turn(events)
	return events


func _resolve_guard(skill: SkillData, events: Array[BattleEvent]) -> void:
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


func _resolve_heal(skill: SkillData, events: Array[BattleEvent]) -> void:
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


func _resolve_player_attack(skill: SkillData, boosted: bool, events: Array[BattleEvent]) -> void:
	var hits_weakness: bool = enemy_data.is_weak_to(skill.element)
	if hits_weakness and not enemy_broken and enemy_shields > 0:
		var sh_dmg: int = maxi(skill.shield_damage, 1) + (1 if boosted else 0)
		var cracked: int = mini(sh_dmg, enemy_shields)
		enemy_shields -= cracked
		events.append(
			BattleEvent.create(
				BattleEvent.Type.SHIELD_DAMAGED,
				true,
				false,
				"WEAK! -%dS" % cracked,
				cracked,
				Color(1.0, 0.82, 0.32, 1.0)
			)
		)
		if enemy_shields == 0:
			enemy_broken = true
			_break_skip_pending = true
			enemy_telegraphing = false
			events.append(
				BattleEvent.create(
					BattleEvent.Type.ENEMY_BROKEN,
					true,
					false,
					"BREAK!! %s staggered!" % enemy_data.display_name,
					0,
					Color(1.0, 0.88, 0.24, 1.0)
				)
			)

	var dmg: int = _compute_damage(
		hero_data.attack,
		enemy_data.defense,
		skill,
		enemy_guarding,
		enemy_broken,
		boosted,
		false
	)
	enemy_hp = maxi(enemy_hp - dmg, 0)
	var dmg_label: String = "-%d!" % dmg if (enemy_broken or boosted) else "-%d" % dmg
	events.append(
		BattleEvent.create(
			BattleEvent.Type.DAMAGE_DEALT,
			true,
			false,
			dmg_label,
			dmg,
			Color(1.0, 0.9, 0.35, 1.0) if enemy_broken else skill.vfx_color
		)
	)

	if enemy_hp > 0 and not enemy_enraged and enemy_hp * 2 < enemy_data.max_hp:
		enemy_enraged = true
		events.append(
			BattleEvent.create(
				BattleEvent.Type.BOSS_ENRAGED,
				false,
				false,
				"%s enters Phase 2! Halberd blazes crimson!" % enemy_data.display_name,
				0,
				Color(1.0, 0.36, 0.28, 1.0)
			)
		)


func _advance_to_player_turn(events: Array[BattleEvent]) -> void:
	turn_number += 1
	hero_bp = mini(hero_bp + 1, MAX_BP)
	phase = Phase.PLAYER_TURN
	events.append(
		BattleEvent.create(
			BattleEvent.Type.TURN_STARTED,
			true,
			false,
			"Turn %d — %s's command!" % [turn_number, hero_data.display_name]
		)
	)
	if enemy_enraged and not enemy_broken and enemy_data.skills.size() > 1:
		if not _just_used_telegraphed_cleave:
			enemy_telegraphing = true
			var heavy_name: String = enemy_data.skills[1].display_name
			events.append(
				BattleEvent.create(
					BattleEvent.Type.BOSS_TELEGRAPH,
					false,
					true,
					"WARNING: %s prepares %s! Break or Guard!" % [enemy_data.display_name, heavy_name],
					0,
					Color(1.0, 0.42, 0.24, 1.0)
				)
			)
		else:
			_just_used_telegraphed_cleave = false
			enemy_telegraphing = false
	else:
		enemy_telegraphing = false


func _pick_enemy_skill(force_heavy: bool) -> SkillData:
	if enemy_data.skills.is_empty():
		var fallback := SkillData.new()
		fallback.id = "fallback_strike"
		fallback.display_name = "Strike"
		fallback.power_multiplier = 1.0
		return fallback
	if enemy_data.skills.size() > 1:
		var heavy: SkillData = enemy_data.skills[1]
		if force_heavy:
			return heavy
		if turn_number % 2 == 0 and enemy_mp >= heavy.mp_cost:
			return heavy
	return enemy_data.skills[0]


func _compute_damage(
	atk: int,
	target_def: int,
	skill: SkillData,
	target_guarding: bool,
	target_broken: bool = false,
	boosted: bool = false,
	enraged_heavy: bool = false
) -> int:
	var variance: float = _rng.randf_range(0.94, 1.06)
	var safe_atk: float = maxf(float(atk), 0.0)
	var safe_def: float = maxf(float(target_def), 0.0)
	var raw: float = (safe_atk * maxf(skill.power_multiplier, 0.0) + float(skill.flat_bonus)) * variance
	var mitigated: float = raw - safe_def * 0.55
	if boosted:
		mitigated *= BOOST_POWER_MULTIPLIER
	if target_broken:
		mitigated *= BREAK_DAMAGE_MULTIPLIER
	if enraged_heavy:
		mitigated *= ENRAGE_CLEAVE_MULTIPLIER
	if target_guarding:
		mitigated *= 0.5
	return maxi(int(round(mitigated)), 2)
