class_name BattleCombatant
extends RefCounted

## Pure-logic runtime combatant state & stateless combat math helpers for 2vN BattleEngine.

const BREAK_DAMAGE_MULTIPLIER: float = 1.5
const BOOST_POWER_MULTIPLIER: float = 1.5
const ENRAGE_CLEAVE_MULTIPLIER: float = 1.2

var data: UnitData
var is_player: bool = false
var slot_index: int = 0
var display_name: String = ""

var hp: int = 100
var mp: int = 30
var bp: int = 1
var shields: int = 0
var bonus_attack: int = 0
var bonus_max_mp: int = 0

var guarding: bool = false
var broken: bool = false
var break_skip_pending: bool = false
var enraged: bool = false
var telegraphing: bool = false
var just_used_telegraphed_cleave: bool = false


static func create(
	unit: UnitData,
	p_is_player: bool,
	p_slot_index: int,
	p_name: String,
	start_hp: int,
	start_mp: int,
	p_bonus_atk: int = 0,
	p_bonus_max_mp: int = 0
) -> BattleCombatant:
	var c := BattleCombatant.new()
	c.data = unit
	c.is_player = p_is_player
	c.slot_index = p_slot_index
	c.display_name = p_name
	c.bonus_attack = maxi(p_bonus_atk, 0)
	c.bonus_max_mp = maxi(p_bonus_max_mp, 0)
	c.hp = clampi(start_hp, 1, unit.max_hp)
	c.mp = clampi(start_mp, 0, c.get_max_mp())
	c.bp = 1 if p_is_player else 0
	c.shields = maxi(unit.max_shields, 0)
	return c


func get_max_mp() -> int:
	return (data.max_mp if data != null else 0) + bonus_max_mp


func get_effective_attack() -> int:
	return (data.attack if data != null else 0) + bonus_attack


func is_alive() -> bool:
	return hp > 0


static func pick_enemy_skill(
	enemy: BattleCombatant,
	turn_number: int,
	force_heavy: bool
) -> SkillData:
	if enemy.data.skills.is_empty():
		var fallback := SkillData.new()
		fallback.id = "fallback_strike"
		fallback.display_name = "Strike"
		fallback.power_multiplier = 1.0
		return fallback
	if enemy.data.skills.size() > 1:
		var heavy: SkillData = enemy.data.skills[1]
		if force_heavy or (turn_number % 2 == 0 and enemy.mp >= heavy.mp_cost):
			return heavy
	return enemy.data.skills[0]


static func compute_damage(
	rng: RandomNumberGenerator,
	atk: int,
	target_def: int,
	skill: SkillData,
	target_guarding: bool,
	target_broken: bool = false,
	boosted: bool = false,
	enraged_heavy: bool = false
) -> int:
	var variance: float = rng.randf_range(0.94, 1.06)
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


static func apply_guard(hero: BattleCombatant, skill: SkillData, events: Array[BattleEvent]) -> void:
	hero.guarding = true
	var gained_mp: int = mini(skill.flat_bonus, hero.get_max_mp() - hero.mp)
	hero.mp += gained_mp
	events.append(BattleEvent.create(
		BattleEvent.Type.GUARD_RAISED, true, true, "%s raises %s!" % [hero.display_name, skill.display_name],
		0, skill.vfx_color, hero.slot_index, hero.slot_index
	))
	if gained_mp > 0:
		events.append(BattleEvent.create(
			BattleEvent.Type.MP_RESTORED, true, true, "+%d MP" % gained_mp,
			gained_mp, Color(0.45, 0.78, 1.0, 1.0), hero.slot_index, hero.slot_index
		))


static func apply_heal(
	hero: BattleCombatant, heroes: Array[BattleCombatant], skill: SkillData, events: Array[BattleEvent]
) -> void:
	var recipients: Array[BattleCombatant] = []
	if skill.is_aoe:
		for ally in heroes:
			if ally.is_alive():
				recipients.append(ally)
	else:
		recipients.append(hero)
	for ally in recipients:
		var heal_amt: int = mini(skill.flat_bonus, ally.data.max_hp - ally.hp)
		ally.hp += heal_amt
		events.append(BattleEvent.create(
			BattleEvent.Type.HEAL_APPLIED, true, true, "+%d HP" % heal_amt,
			heal_amt, skill.vfx_color, hero.slot_index, ally.slot_index
		))


static func apply_attack(
	rng: RandomNumberGenerator,
	hero: BattleCombatant,
	target: BattleCombatant,
	skill: SkillData,
	boosted: bool,
	events: Array[BattleEvent]
) -> void:
	if target.data.is_weak_to(skill.element) and not target.broken and target.shields > 0:
		var sh_dmg: int = maxi(skill.shield_damage, 1) + (1 if boosted else 0)
		var cracked: int = mini(sh_dmg, target.shields)
		target.shields -= cracked
		events.append(BattleEvent.create(
			BattleEvent.Type.SHIELD_DAMAGED, true, false, "WEAK! -%dS" % cracked,
			cracked, Color(1.0, 0.82, 0.32, 1.0), hero.slot_index, target.slot_index
		))
		if target.shields == 0:
			target.broken = true
			target.break_skip_pending = true
			target.telegraphing = false
			events.append(BattleEvent.create(
				BattleEvent.Type.ENEMY_BROKEN, true, false, "BREAK!! %s staggered!" % target.display_name,
				0, Color(1.0, 0.88, 0.24, 1.0), hero.slot_index, target.slot_index
			))

	var dmg: int = compute_damage(
		rng, hero.get_effective_attack(), target.data.defense, skill, target.guarding, target.broken, boosted, false
	)
	target.hp = maxi(target.hp - dmg, 0)
	var dmg_lbl: String = "-%d!" % dmg if (target.broken or boosted) else "-%d" % dmg
	events.append(BattleEvent.create(
		BattleEvent.Type.DAMAGE_DEALT, true, false, dmg_lbl, dmg,
		Color(1.0, 0.9, 0.35, 1.0) if target.broken else skill.vfx_color, hero.slot_index, target.slot_index
	))
	if target.hp > 0 and not target.enraged and target.data.skills.size() > 1 and target.hp * 2 < target.data.max_hp:
		target.enraged = true
		events.append(BattleEvent.create(
			BattleEvent.Type.BOSS_ENRAGED, false, false,
			"%s enters Phase 2! Halberd blazes crimson!" % target.display_name,
			0, Color(1.0, 0.36, 0.28, 1.0), target.slot_index, target.slot_index
		))
