class_name SkillData
extends Resource

## Typed Skill definition for turn-based combat (GDQuest Open RPG Resource pattern).

enum Kind {
	PHYSICAL,
	ARCANE,
	HEAL,
	GUARD,
}

enum Element {
	NONE,
	BLADE,
	FROST,
	ARCANE,
}

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var kind: Kind = Kind.PHYSICAL
@export var element: Element = Element.NONE
@export var is_aoe: bool = false
@export var mp_cost: int = 0
@export var power_multiplier: float = 1.0
@export var flat_bonus: int = 0
@export var shield_damage: int = 1
@export var vfx_color: Color = Color(0.95, 0.85, 0.45, 1.0)


static func element_short_name(el: Element) -> String:
	match el:
		Element.BLADE:
			return "BLD"
		Element.FROST:
			return "FRS"
		Element.ARCANE:
			return "ARC"
		_:
			return ""
