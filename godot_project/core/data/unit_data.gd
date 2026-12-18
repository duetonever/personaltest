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
@export var skills: Array[SkillData] = []
