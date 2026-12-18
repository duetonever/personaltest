class_name UnitData
extends Resource

## Typed combatant blueprint shared between exploration status and BattleEngine.

@export var id: String = ""
@export var display_name: String = ""
@export var max_hp: int = 100
@export var max_mp: int = 30
@export var attack: int = 18
@export var defense: int = 8
@export var speed: int = 12
@export var is_player: bool = false
@export var sprite_sheet_path: String = ""
@export var max_shields: int = 0
@export var weaknesses: Array[SkillData.Element] = []
@export var skills: Array[SkillData] = []


func is_weak_to(el: SkillData.Element) -> bool:
	if el == SkillData.Element.NONE:
		return false
	return weaknesses.has(el)


func format_weaknesses() -> String:
	if weaknesses.is_empty():
		return "None"
	var tags: PackedStringArray = []
	for el in weaknesses:
		var tag: String = SkillData.element_short_name(el)
		if not tag.is_empty():
			tags.append(tag)
	return "/".join(tags) if not tags.is_empty() else "None"
