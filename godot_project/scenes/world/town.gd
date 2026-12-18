extends Node2D

## Mossbrook Hamlet 2.5D Exploration Stage wiring Pixel Barista layers,
## stepped pixel water shader, depth-occluded actors, and Phantom Camera 2D.

@onready var _layers: SceneLayers25D = $SceneLayers25D as SceneLayers25D
@onready var _player: Player25D = $Actors/Player as Player25D
@onready var _elder: NpcActor25D = $Actors/ElderRowan as NpcActor25D
@onready var _boss_npc: NpcActor25D = $Actors/IronhornSentinel as NpcActor25D
@onready var _atmosphere: ColorRect = $AtmosphereLayer/TiltShiftRect as ColorRect
@onready var _status_label: Label = $TownHUD/StatusPanel/StatusLabel as Label


func _ready() -> void:
	var depth_tex: Texture2D = _layers.depth_texture
	var npcs: Array[NpcActor25D] = [_elder, _boss_npc]
	for npc in npcs:
		npc.bind_layers(_layers, depth_tex)
	_player.bind_world(_layers, npcs, depth_tex)
	_atmosphere.visible = GameState.atmosphere_enabled
	EventBus.atmosphere_toggled.connect(_on_atmosphere_toggled)
	EventBus.party_status_changed.connect(_refresh_hud)
	_refresh_hud()


func _on_atmosphere_toggled(enabled: bool) -> void:
	_atmosphere.visible = enabled


func _refresh_hud() -> void:
	var max_hp: int = GameState.hero_blueprint.max_hp if GameState.hero_blueprint != null else 110
	var max_mp: int = GameState.hero_blueprint.max_mp if GameState.hero_blueprint != null else 30
	var state_tag: String = " [Sentinel Cleared]" if GameState.boss_defeated else ""
	_status_label.text = (
		"Aria  HP %d/%d  MP %d/%d  Tonics x%d%s"
		% [GameState.hero_hp, max_hp, GameState.hero_mp, max_mp, GameState.tonic_count, state_tag]
	)
