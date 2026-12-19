extends Node

## Global typed EventBus autoload to eliminate cross-scene hardcoded NodePaths.

signal dialogue_requested(dialogue_path: String, title: String)
signal dialogue_started
signal dialogue_ended
signal battle_requested(encounter: EncounterData)
signal battle_finished(victory: bool, retreated: bool)
signal scene_change_requested(scene_id: String, spawn_pos: Vector2)
signal save_completed(success: bool)
signal party_status_changed
signal toast_requested(message: String)
signal atmosphere_toggled(enabled: bool)
signal mute_toggled(muted: bool)
signal help_toggled
signal locale_changed(locale: String)
signal interact_target_changed(action_label: String, available: bool)
