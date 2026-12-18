class_name SkillData
extends Resource

## Typed Skill definition for turn-based combat (GDQuest Open RPG Resource pattern).

enum Kind {
	PHYSICAL,
	ARCANE,
	HEAL,
	GUARD,
}

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var kind: Kind = Kind.PHYSICAL
@export var mp_cost: int = 0
@export var power_multiplier: float = 1.0
@export var flat_bonus: int = 0
@export var vfx_color: Color = Color(0.95, 0.85, 0.45, 1.0)
