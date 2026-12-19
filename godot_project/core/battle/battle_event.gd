class_name BattleEvent
extends RefCounted

## Immutable event emitted by pure BattleEngine for the presentation layer to animate.

enum Type {
	TURN_STARTED,
	ACTION_USED,
	BOOST_USED,
	SHIELD_DAMAGED,
	ENEMY_BROKEN,
	ENEMY_STUNNED,
	ENEMY_RECOVERED,
	BOSS_ENRAGED,
	BOSS_TELEGRAPH,
	DAMAGE_DEALT,
	HEAL_APPLIED,
	GUARD_RAISED,
	MP_RESTORED,
	ACTION_REJECTED,
	BATTLE_WON,
	BATTLE_LOST,
	BATTLE_RETREATED,
}

var type: Type = Type.TURN_STARTED
var actor_is_player: bool = true
var target_is_player: bool = false
var actor_index: int = 0
var target_index: int = 0
var label: String = ""
var amount: int = 0
var color: Color = Color.WHITE


static func create(
	p_type: Type,
	p_actor_is_player: bool,
	p_target_is_player: bool,
	p_label: String,
	p_amount: int = 0,
	p_color: Color = Color.WHITE,
	p_actor_index: int = 0,
	p_target_index: int = 0
) -> BattleEvent:
	var ev := BattleEvent.new()
	ev.type = p_type
	ev.actor_is_player = p_actor_is_player
	ev.target_is_player = p_target_is_player
	ev.label = p_label
	ev.amount = p_amount
	ev.color = p_color
	ev.actor_index = p_actor_index
	ev.target_index = p_target_index
	return ev
