class_name BattleEngine
extends RefCounted

## Pure-logic turn-based RPG state machine & 2vN multi-party combat rules engine.
## Zero Node or SceneTree dependencies: 100% deterministic & headless unit-testable via GUT.

enum Phase {
	INIT,
	PLAYER_TURN,
	ENEMY_TURN,
	VICTORY,
	DEFEAT,
	RETREATED,
}

const MAX_BP: int = 3
const BREAK_DAMAGE_MULTIPLIER: float = BattleCombatant.BREAK_DAMAGE_MULTIPLIER
const BOOST_POWER_MULTIPLIER: float = BattleCombatant.BOOST_POWER_MULTIPLIER

var phase: Phase = Phase.INIT
var turn_number: int = 1
var tonic_data: ItemData
var tonic_count: int = 3
var boost_armed: bool = false

var heroes: Array[BattleCombatant] = []
var enemies: Array[BattleCombatant] = []
var active_hero_idx: int = 0
var active_enemy_idx: int = 0
var target_enemy_idx: int = 0

var hero_data: UnitData:
	get: return get_active_hero().data if get_active_hero() != null else null
var enemy_data: UnitData:
	get: return get_target_enemy().data if get_target_enemy() != null else null
var hero_hp: int:
	get: return get_active_hero().hp if get_active_hero() != null else 0
	set(v):
		if get_active_hero() != null: get_active_hero().hp = v
var hero_mp: int:
	get: return get_active_hero().mp if get_active_hero() != null else 0
	set(v):
		if get_active_hero() != null: get_active_hero().mp = v
var hero_bp: int:
	get: return get_active_hero().bp if get_active_hero() != null else 0
	set(v):
		if get_active_hero() != null: get_active_hero().bp = v
var hero_guarding: bool:
	get: return get_active_hero().guarding if get_active_hero() != null else false
	set(v):
		if get_active_hero() != null: get_active_hero().guarding = v
var enemy_hp: int:
	get: return get_target_enemy().hp if get_target_enemy() != null else 0
	set(v):
		if get_target_enemy() != null: get_target_enemy().hp = v
var enemy_mp: int:
	get: return get_target_enemy().mp if get_target_enemy() != null else 0
	set(v):
		if get_target_enemy() != null: get_target_enemy().mp = v
var enemy_shields: int:
	get: return get_target_enemy().shields if get_target_enemy() != null else 0
	set(v):
		if get_target_enemy() != null: get_target_enemy().shields = v
var enemy_broken: bool:
	get: return get_target_enemy().broken if get_target_enemy() != null else false
	set(v):
		if get_target_enemy() != null: get_target_enemy().broken = v
var enemy_enraged: bool:
	get: return get_target_enemy().enraged if get_target_enemy() != null else false
	set(v):
		if get_target_enemy() != null: get_target_enemy().enraged = v
var enemy_telegraphing: bool:
	get: return get_target_enemy().telegraphing if get_target_enemy() != null else false
	set(v):
		if get_target_enemy() != null: get_target_enemy().telegraphing = v

var _rng := RandomNumberGenerator.new()
var _round_queue: Array[BattleCombatant] = []


func setup(
	p_hero: UnitData,
	p_enemy: UnitData,
	p_tonic: ItemData,
	start_hp: int,
	start_mp: int,
	start_tonics: int,
	rng_seed: int = 1337
) -> Array[BattleEvent]:
	return setup_party([p_hero], [p_enemy], p_tonic, [start_hp], [start_mp], start_tonics, rng_seed)


func setup_party(
	p_heroes: Array[UnitData],
	p_enemies: Array[UnitData],
	p_tonic: ItemData,
	start_hps: Array[int],
	start_mps: Array[int],
	start_tonics: int,
	rng_seed: int = 1337
) -> Array[BattleEvent]:
	tonic_data = p_tonic
	tonic_count = maxi(start_tonics, 0)
	boost_armed = false
	turn_number = 1
	_rng.seed = rng_seed

	heroes.clear()
	for i in range(p_heroes.size()):
		var hu: UnitData = p_heroes[i]
		var hp_val: int = start_hps[i] if i < start_hps.size() else hu.max_hp
		var mp_val: int = start_mps[i] if i < start_mps.size() else hu.max_mp
		heroes.append(BattleCombatant.create(hu, true, i, hu.display_name, hp_val, mp_val))

	enemies.clear()
	var name_totals: Dictionary = {}
	for eu in p_enemies:
		name_totals[eu.display_name] = int(name_totals.get(eu.display_name, 0)) + 1
	var name_seen: Dictionary = {}
	for j in range(p_enemies.size()):
		var eu: UnitData = p_enemies[j]
		var label_name: String = eu.display_name
		if int(name_totals.get(eu.display_name, 1)) > 1:
			var idx_num: int = int(name_seen.get(eu.display_name, 0))
			name_seen[eu.display_name] = idx_num + 1
			label_name = "%s %s" % [eu.display_name, char(65 + idx_num)]
		enemies.append(BattleCombatant.create(eu, false, j, label_name, eu.max_hp, eu.max_mp))

	active_hero_idx = 0
	active_enemy_idx = 0
	target_enemy_idx = 0
	_round_queue = _collect_sorted_living()

	var events: Array[BattleEvent] = []
	_activate_front_combatant(events)
	return events


func apply_party_bonuses(bonus_atk: int, bonus_max_mp: int, start_mps: Array[int] = []) -> void:
	for i in range(heroes.size()):
		var h: BattleCombatant = heroes[i]
		h.bonus_attack = maxi(bonus_atk, 0)
		h.bonus_max_mp = maxi(bonus_max_mp, 0)
		if i < start_mps.size():
			h.mp = clampi(start_mps[i], 0, h.get_max_mp())


func get_active_hero() -> BattleCombatant:
	if active_hero_idx >= 0 and active_hero_idx < heroes.size():
		return heroes[active_hero_idx]
	return heroes[0] if not heroes.is_empty() else null


func get_target_enemy() -> BattleCombatant:
	if target_enemy_idx >= 0 and target_enemy_idx < enemies.size():
		return enemies[target_enemy_idx]
	return enemies[0] if not enemies.is_empty() else null


func select_target_enemy(index: int) -> bool:
	if index < 0 or index >= enemies.size() or not enemies[index].is_alive():
		return false
	target_enemy_idx = index
	return true


func cycle_target_enemy(delta: int) -> int:
	if enemies.is_empty():
		return -1
	var count: int = enemies.size()
	var step: int = 1 if delta >= 0 else -1
	for offset in range(1, count + 1):
		var candidate: int = (target_enemy_idx + step * offset + count) % count
		if enemies[candidate].is_alive():
			target_enemy_idx = candidate
			return target_enemy_idx
	return target_enemy_idx


func get_turn_order_preview(count: int = 6) -> Array[Dictionary]:
	var preview: Array[Dictionary] = []
	for c in _round_queue:
		if c.is_alive():
			preview.append({"name": c.display_name, "is_player": c.is_player, "slot": c.slot_index, "broken": c.broken})
			if preview.size() >= count:
				return preview
	var next_round: Array[BattleCombatant] = _collect_sorted_living()
	if next_round.is_empty():
		return preview
	while preview.size() < count:
		for c in next_round:
			preview.append({"name": c.display_name, "is_player": c.is_player, "slot": c.slot_index, "broken": c.broken})
			if preview.size() >= count:
				break
	return preview


func can_use_skill(skill: SkillData) -> bool:
	var h: BattleCombatant = get_active_hero()
	return phase == Phase.PLAYER_TURN and h != null and h.is_alive() and skill != null and h.mp >= skill.mp_cost


func can_use_tonic() -> bool:
	return phase == Phase.PLAYER_TURN and tonic_data != null and tonic_count > 0


func can_boost() -> bool:
	var h: BattleCombatant = get_active_hero()
	return phase == Phase.PLAYER_TURN and h != null and h.bp >= 1


func toggle_boost() -> bool:
	if not can_boost():
		boost_armed = false
		return false
	boost_armed = not boost_armed
	return boost_armed


func set_boost_armed(enabled: bool) -> void:
	boost_armed = enabled and can_boost()


func get_telegraphing_enemy() -> BattleCombatant:
	for e in enemies:
		if e.is_alive() and e.telegraphing and not e.broken:
			return e
	return null


func get_telegraph_skill_name() -> String:
	var tele: BattleCombatant = get_telegraphing_enemy()
	if tele == null or tele.data == null or tele.data.skills.is_empty():
		return ""
	return tele.data.skills[1].display_name if tele.data.skills.size() > 1 else tele.data.skills[0].display_name


func get_party_hp_dict() -> Dictionary:
	var out: Dictionary = {}
	for h in heroes:
		out[h.data.id] = h.hp
	return out


func get_party_mp_dict() -> Dictionary:
	var out: Dictionary = {}
	for h in heroes:
		out[h.data.id] = h.mp
	return out


func execute_player_skill(skill: SkillData, use_boost: bool = false, target_idx: int = -1) -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	var hero: BattleCombatant = get_active_hero()
	if phase != Phase.PLAYER_TURN or hero == null:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Not player turn."))
		return events
	if skill == null or hero.mp < skill.mp_cost:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Not enough MP!"))
		return events

	if target_idx >= 0:
		select_target_enemy(target_idx)
	_ensure_valid_target()

	var is_off: bool = skill.kind == SkillData.Kind.PHYSICAL or skill.kind == SkillData.Kind.ARCANE
	var boosted: bool = is_off and (use_boost or boost_armed) and hero.bp >= 1
	boost_armed = false
	hero.guarding = false
	hero.mp -= skill.mp_cost
	if boosted:
		hero.bp -= 1

	var lbl: String = (
		"[BOOST] %s uses %s!" % [hero.display_name, skill.display_name]
		if boosted
		else "%s uses %s!" % [hero.display_name, skill.display_name]
	)
	events.append(BattleEvent.create(
		BattleEvent.Type.ACTION_USED, true, not is_off, lbl, 0,
		skill.vfx_color, hero.slot_index, target_enemy_idx if is_off else hero.slot_index
	))
	if boosted:
		events.append(BattleEvent.create(
			BattleEvent.Type.BOOST_USED, true, true, "BOOST!", 1,
			Color(1.0, 0.86, 0.32, 1.0), hero.slot_index, hero.slot_index
		))

	match skill.kind:
		SkillData.Kind.GUARD:
			BattleCombatant.apply_guard(hero, skill, events)
		SkillData.Kind.HEAL:
			BattleCombatant.apply_heal(hero, heroes, skill, events)
		_:
			_resolve_player_attack(hero, skill, boosted, events)

	_finish_actor_turn(hero, events)
	return events


func execute_player_tonic() -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	var hero: BattleCombatant = get_active_hero()
	if not can_use_tonic() or hero == null:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "No Maple Tonics left!"))
		return events

	boost_armed = false
	hero.guarding = false
	tonic_count -= 1
	var rec: BattleCombatant = _pick_tonic_recipient(hero)
	events.append(BattleEvent.create(
		BattleEvent.Type.ACTION_USED, true, true,
		"%s uses %s on %s!" % [hero.display_name, tonic_data.display_name, rec.display_name],
		0, tonic_data.vfx_color, hero.slot_index, rec.slot_index
	))
	var hp_gain: int = mini(tonic_data.heal_hp, rec.data.max_hp - rec.hp)
	rec.hp += hp_gain
	events.append(BattleEvent.create(
		BattleEvent.Type.HEAL_APPLIED, true, true, "+%d HP" % hp_gain,
		hp_gain, tonic_data.vfx_color, hero.slot_index, rec.slot_index
	))
	var mp_gain: int = mini(tonic_data.restore_mp, rec.data.max_mp - rec.mp)
	rec.mp += mp_gain
	if mp_gain > 0:
		events.append(BattleEvent.create(
			BattleEvent.Type.MP_RESTORED, true, true, "+%d MP" % mp_gain,
			mp_gain, Color(0.45, 0.78, 1.0, 1.0), hero.slot_index, rec.slot_index
		))
	_finish_actor_turn(hero, events)
	return events


func execute_player_retreat(can_retreat: bool) -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	var hero: BattleCombatant = get_active_hero()
	if phase != Phase.PLAYER_TURN or not can_retreat or hero == null:
		events.append(BattleEvent.create(BattleEvent.Type.ACTION_REJECTED, true, true, "Cannot retreat!"))
		return events
	boost_armed = false
	phase = Phase.RETREATED
	events.append(BattleEvent.create(
		BattleEvent.Type.BATTLE_RETREATED, true, true,
		"%s leads a safe retreat to Mossbrook." % hero.display_name,
		0, Color.WHITE, hero.slot_index, hero.slot_index
	))
	return events


func execute_enemy_turn() -> Array[BattleEvent]:
	var events: Array[BattleEvent] = []
	if phase != Phase.ENEMY_TURN or active_enemy_idx < 0 or active_enemy_idx >= enemies.size():
		return events
	var enemy: BattleCombatant = enemies[active_enemy_idx]
	if not enemy.is_alive():
		_finish_actor_turn(enemy, events)
		return events

	if enemy.broken and enemy.break_skip_pending:
		enemy.break_skip_pending = false
		events.append(BattleEvent.create(
			BattleEvent.Type.ENEMY_STUNNED, false, false,
			"%s is BROKEN and loses its turn!" % enemy.display_name,
			0, Color(1.0, 0.88, 0.34, 1.0), enemy.slot_index, enemy.slot_index
		))
		_finish_actor_turn(enemy, events)
		return events

	if enemy.broken and not enemy.break_skip_pending:
		enemy.broken = false
		enemy.shields = maxi(enemy.data.max_shields, 0)
		events.append(BattleEvent.create(
			BattleEvent.Type.ENEMY_RECOVERED, false, false,
			"%s recovers! Shields restored (%d)." % [enemy.display_name, enemy.shields],
			enemy.shields, Color(0.84, 0.76, 1.0, 1.0), enemy.slot_index, enemy.slot_index
		))

	var target_hero: BattleCombatant = _pick_living_hero_target()
	if target_hero == null:
		phase = Phase.DEFEAT
		return events

	enemy.guarding = false
	var using_tele: bool = enemy.telegraphing
	var chosen: SkillData = BattleCombatant.pick_enemy_skill(enemy, turn_number, using_tele)
	enemy.mp = maxi(enemy.mp - chosen.mp_cost, 0)
	enemy.telegraphing = false
	enemy.just_used_telegraphed_cleave = using_tele

	var atk_lbl: String = (
		"[ENRAGED] %s unleashes %s on %s!" % [enemy.display_name, chosen.display_name, target_hero.display_name]
		if using_tele
		else "%s unleashes %s on %s!" % [enemy.display_name, chosen.display_name, target_hero.display_name]
	)
	events.append(BattleEvent.create(
		BattleEvent.Type.ACTION_USED, false, true, atk_lbl, 0,
		chosen.vfx_color, enemy.slot_index, target_hero.slot_index
	))

	var dmg: int = BattleCombatant.compute_damage(
		_rng, enemy.data.attack, target_hero.data.defense, chosen, target_hero.guarding, false, false, using_tele
	)
	target_hero.hp = maxi(target_hero.hp - dmg, 0)
	target_hero.guarding = false
	events.append(BattleEvent.create(
		BattleEvent.Type.DAMAGE_DEALT, false, true, "-%d" % dmg, dmg,
		chosen.vfx_color, enemy.slot_index, target_hero.slot_index
	))
	_finish_actor_turn(enemy, events)
	return events


func _resolve_player_attack(hero: BattleCombatant, skill: SkillData, boosted: bool, events: Array[BattleEvent]) -> void:
	var targets: Array[BattleCombatant] = []
	if skill.is_aoe:
		for e in enemies:
			if e.is_alive():
				targets.append(e)
	else:
		var single: BattleCombatant = get_target_enemy()
		if single != null and single.is_alive():
			targets.append(single)
	for target in targets:
		BattleCombatant.apply_attack(_rng, hero, target, skill, boosted, events)


func _finish_actor_turn(actor: BattleCombatant, events: Array[BattleEvent]) -> void:
	_round_queue.erase(actor)
	_ensure_valid_target()
	if _all_dead(enemies):
		phase = Phase.VICTORY
		for e in enemies:
			e.telegraphing = false
		events.append(BattleEvent.create(
			BattleEvent.Type.BATTLE_WON, true, false, "Victory! All enemies defeated!", 0, Color(1.0, 0.88, 0.38, 1.0)
		))
		return
	if _all_dead(heroes):
		phase = Phase.DEFEAT
		events.append(BattleEvent.create(
			BattleEvent.Type.BATTLE_LOST, false, true, "The party fell in battle... Returning to the inn.",
			0, Color(0.95, 0.35, 0.35, 1.0)
		))
		return
	_prune_dead_from_queue()
	if _round_queue.is_empty():
		_start_next_round(events)
	_activate_front_combatant(events)


func _start_next_round(events: Array[BattleEvent]) -> void:
	turn_number += 1
	for h in heroes:
		if h.is_alive():
			h.bp = mini(h.bp + 1, MAX_BP)
			h.guarding = false
	for e in enemies:
		if e.is_alive() and e.enraged and not e.broken and e.data.skills.size() > 1:
			if not e.just_used_telegraphed_cleave:
				e.telegraphing = true
				var heavy_name: String = e.data.skills[1].display_name
				events.append(BattleEvent.create(
					BattleEvent.Type.BOSS_TELEGRAPH, false, true,
					"WARNING: %s prepares %s! Break or Guard!" % [e.display_name, heavy_name],
					0, Color(1.0, 0.42, 0.24, 1.0), e.slot_index, 0
				))
			else:
				e.just_used_telegraphed_cleave = false
				e.telegraphing = false
		else:
			e.telegraphing = false
	_round_queue = _collect_sorted_living()


func _activate_front_combatant(events: Array[BattleEvent]) -> void:
	_prune_dead_from_queue()
	if _round_queue.is_empty():
		return
	var front: BattleCombatant = _round_queue[0]
	if front.is_player:
		active_hero_idx = front.slot_index
		phase = Phase.PLAYER_TURN
		_ensure_valid_target()
		events.append(BattleEvent.create(
			BattleEvent.Type.TURN_STARTED, true, false,
			"Turn %d — %s's command!" % [turn_number, front.display_name],
			0, Color.WHITE, front.slot_index, target_enemy_idx
		))
	else:
		active_enemy_idx = front.slot_index
		phase = Phase.ENEMY_TURN


func _collect_sorted_living() -> Array[BattleCombatant]:
	var all_living: Array[BattleCombatant] = []
	for h in heroes:
		if h.is_alive():
			all_living.append(h)
	for e in enemies:
		if e.is_alive():
			all_living.append(e)
	all_living.sort_custom(_sort_by_speed)
	return all_living


func _sort_by_speed(a: BattleCombatant, b: BattleCombatant) -> bool:
	if a.data.speed != b.data.speed:
		return a.data.speed > b.data.speed
	if a.is_player != b.is_player:
		return a.is_player
	return a.slot_index < b.slot_index


func _prune_dead_from_queue() -> void:
	var alive_q: Array[BattleCombatant] = []
	for c in _round_queue:
		if c.is_alive():
			alive_q.append(c)
	_round_queue = alive_q


func _ensure_valid_target() -> void:
	if target_enemy_idx >= 0 and target_enemy_idx < enemies.size() and enemies[target_enemy_idx].is_alive():
		return
	for i in range(enemies.size()):
		if enemies[i].is_alive():
			target_enemy_idx = i
			return


func _all_dead(list: Array[BattleCombatant]) -> bool:
	for c in list:
		if c.is_alive():
			return false
	return true


func _pick_tonic_recipient(actor: BattleCombatant) -> BattleCombatant:
	if actor.hp < actor.data.max_hp:
		return actor
	var lowest: BattleCombatant = actor
	for ally in heroes:
		if ally.is_alive() and ally.hp < ally.data.max_hp:
			if lowest.hp >= lowest.data.max_hp or ally.hp < lowest.hp:
				lowest = ally
	return lowest


func _pick_living_hero_target() -> BattleCombatant:
	var living: Array[BattleCombatant] = []
	for h in heroes:
		if h.is_alive():
			living.append(h)
	if living.is_empty():
		return null
	return living[0] if living.size() == 1 else living[_rng.randi_range(0, living.size() - 1)]
