class_name EncounterData
extends Resource

## Typed encounter definition passed from exploration triggers to the battle stage.

@export var id: String = ""
@export var title: String = ""
@export var backdrop_path: String = "res://assets/world/mossbrook/battle_glade.png"
@export var enemy: UnitData
@export var can_retreat: bool = true
@export var victory_flag: String = ""
