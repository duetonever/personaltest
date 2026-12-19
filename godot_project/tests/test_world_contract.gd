extends GutTest

## Headless GUT contract tests verifying Pixel Barista V2.0 Walk SDF, Depth X-Ray,
## Water SDF, Town & Hearth Inn scene instantiation, Town<->Inn portals, NPC facing,
## hidden Maple Cache pickup, storybook UI theme, and dialogue parsing.

const TOWN_SCENE: PackedScene = preload("res://scenes/world/town.tscn")
const INN_SCENE: PackedScene = preload("res://scenes/world/inn.tscn")
const MAIN_SCENE: PackedScene = preload("res://scenes/main.tscn")
const DIALOGUE_BOX_SCENE: PackedScene = preload("res://scenes/ui/dialogue_box.tscn")
const STORYBOOK_THEME: Theme = preload("res://assets/ui/storybook_theme.tres")

var _layers: SceneLayers25D


func before_each() -> void:
	_layers = SceneLayers25D.new()
	_layers.walk_texture = load("res://assets/world/mossbrook/walk_sdf.png") as Texture2D
	_layers.depth_texture = load("res://assets/world/mossbrook/depth_v2.png") as Texture2D
	_layers.water_texture = load("res://assets/world/mossbrook/water_sdf.png") as Texture2D
	add_child_autofree(_layers)


func test_walk_sdf_detects_continuous_field_and_spawn_valid() -> void:
	assert_true(_layers.is_walk_sdf(), "walk_sdf.png must be recognized as continuous V2.0 SDF.")
	assert_true(_layers.is_walkable(Vector2(210.0, 212.0)), "Player spawn in plaza must be walkable.")
	assert_true(_layers.is_walkable(Vector2(204.0, 170.0)), "Inn doorway plaza step must be walkable.")
	assert_true(_layers.is_walkable(Vector2(482.0, 188.0)), "Boss sanctuary must be walkable.")
	assert_true(_layers.is_walkable(Vector2(244.0, 222.0)), "Maple canopy cache spot must be walkable.")
	assert_false(_layers.is_walkable(Vector2(560.0, 72.0)), "Waterfall cliff must NOT be walkable.")
	assert_false(_layers.is_walkable(Vector2(140.0, 110.0)), "Inn building footprint must NOT be walkable.")


func test_bridge_walkable_with_positive_elevation() -> void:
	var bridge_mid := Vector2(384.0, 174.0)
	assert_true(_layers.is_walkable(bridge_mid), "Stone bridge center must be walkable.")
	assert_gt(_layers.get_elevation(bridge_mid), 2.0, "Bridge center must have positive elevation Z.")
	assert_eq(_layers.get_surface_id(bridge_mid), 240, "Bridge surface_id must be 240.")


func test_depth_map_encodes_canopy_xray_tag() -> void:
	var depth_img: Image = _layers.depth_texture.get_image()
	assert_not_null(depth_img)
	# Sample maple canopy area above trunk (236, 200) -> A=1.0 and G ~ 0.5 (canopy X-Ray)
	var c: Color = depth_img.get_pixel(236, 200)
	assert_gt(c.a, 0.5, "Canopy pixel must be a vertical occluder (A > 0.5).")
	assert_between(c.g, 0.45, 0.55, "Canopy pixel must carry G=0.5 Witchbrook X-Ray tag.")


func test_water_map_encodes_creek_and_waterfall_archetypes() -> void:
	var water_img: Image = _layers.water_texture.get_image()
	assert_not_null(water_img)
	var wf_r: int = int(round(water_img.get_pixel(560, 70).r * 255.0))
	assert_eq(wf_r, 255, "Waterfall zone must encode archetype R=255.")
	var land_r: int = int(round(water_img.get_pixel(210, 212).r * 255.0))
	assert_eq(land_r, 0, "Dry plaza land must encode R=0 (0px water bleed).")


func test_town_scene_instantiates_and_binds_actors_and_ambient_vfx() -> void:
	assert_not_null(TOWN_SCENE, "town.tscn must load cleanly.")
	var town: Node2D = TOWN_SCENE.instantiate() as Node2D
	assert_not_null(town, "town.tscn must instantiate as Node2D.")
	add_child_autofree(town)

	var elder: NpcActor25D = town.get_node_or_null("Actors/ElderRowan") as NpcActor25D
	var sentinel: NpcActor25D = town.get_node_or_null("Actors/IronhornSentinel") as NpcActor25D
	var cache: WorldPickup25D = town.get_node_or_null("Actors/MapleCache") as WorldPickup25D
	var inn_portal: WorldPortal25D = town.get_node_or_null("Actors/InnDoorPortal") as WorldPortal25D
	var leaves: CPUParticles2D = town.get_node_or_null("AmbientVFX/MapleLeaves") as CPUParticles2D
	var glows: Node2D = town.get_node_or_null("AmbientVFX/LanternGlows") as Node2D

	assert_not_null(elder, "ElderRowan NPC must exist in town.tscn.")
	assert_not_null(sentinel, "IronhornSentinel NPC must exist in town.tscn.")
	assert_not_null(cache, "MapleCache pickup must exist in town.tscn.")
	assert_not_null(inn_portal, "InnDoorPortal must exist in town.tscn.")
	assert_eq(inn_portal.target_scene_id, "inn", "InnDoorPortal must target inn scene.")
	assert_not_null(leaves, "Drifting MapleLeaves CPUParticles2D must exist.")
	assert_true(leaves.emitting, "MapleLeaves CPUParticles2D must be emitting.")
	assert_not_null(glows, "LanternGlows container must exist.")
	assert_eq(glows.get_child_count(), 3, "Town must have 3 additive lantern glow halos.")

	var expected_pos: Array[Vector2] = [
		Vector2(186.0, 218.0),
		Vector2(324.0, 158.0),
		Vector2(452.0, 196.0),
	]
	for i in range(3):
		var glow_sp: Sprite2D = glows.get_child(i) as Sprite2D
		assert_not_null(glow_sp)
		assert_eq(glow_sp.position, expected_pos[i], "Lantern glow %d must match lantern position." % i)
		assert_true(glow_sp.texture is GradientTexture2D, "Lantern glow must use GradientTexture2D.")
		var mat: CanvasItemMaterial = glow_sp.material as CanvasItemMaterial
		assert_not_null(mat, "Lantern glow must use CanvasItemMaterial.")
		assert_eq(mat.blend_mode, CanvasItemMaterial.BLEND_MODE_ADD, "Lantern glow must use additive blending.")

	var elder_mat: ShaderMaterial = (elder.get_node("Sprite2D") as Sprite2D).material as ShaderMaterial
	assert_not_null(elder_mat.get_shader_parameter("depth_map"), "ElderRowan must have bound depth_map.")
	var boss_mat: ShaderMaterial = (sentinel.get_node("Sprite2D") as Sprite2D).material as ShaderMaterial
	assert_not_null(boss_mat.get_shader_parameter("depth_map"), "IronhornSentinel must have bound depth_map.")

	# Grounded pixel contact shadows on Player, Elder Rowan, and Ironhorn Sentinel
	var player: Player25D = town.get_node("Actors/Player") as Player25D
	for actor in [player, elder, sentinel]:
		var shadow: Sprite2D = actor.get_node_or_null("ContactShadow") as Sprite2D
		assert_not_null(shadow, "%s must have grounded ContactShadow." % actor.name)
		var shadow_mat: ShaderMaterial = shadow.material as ShaderMaterial
		assert_not_null(shadow_mat, "%s ContactShadow must use depth occlude ShaderMaterial." % actor.name)
		assert_not_null(shadow_mat.get_shader_parameter("depth_map"), "%s shadow must bind depth_map." % actor.name)

	# Compact Dual-Hero Town HUD with unified storybook theme (clear of inn roof ridge)
	var status_panel: PanelContainer = town.get_node("TownHUD/StatusPanel") as PanelContainer
	assert_eq(status_panel.theme, STORYBOOK_THEME, "TownHUD StatusPanel must use storybook_theme.tres.")
	assert_lte(status_panel.offset_right, 164.0, "StatusPanel must stay compact and clear of inn roof ridge.")
	assert_not_null(town.get_node_or_null("TownHUD/StatusPanel/VBox/AriaRow/HPBar"), "HUD must show Aria HPBar.")
	assert_not_null(town.get_node_or_null("TownHUD/StatusPanel/VBox/KaelRow/HPBar"), "HUD must show Kael HPBar.")


func test_inn_scene_instantiates_and_wires_portals_and_vfx() -> void:
	assert_not_null(INN_SCENE, "inn.tscn must load cleanly.")
	var inn: Node2D = INN_SCENE.instantiate() as Node2D
	assert_not_null(inn, "inn.tscn must instantiate as Node2D.")
	add_child_autofree(inn)

	var inn_layers: SceneLayers25D = inn.get_node_or_null("SceneLayers25D") as SceneLayers25D
	var keeper: NpcActor25D = inn.get_node_or_null("Actors/Innkeeper") as NpcActor25D
	var bed: WorldPortal25D = inn.get_node_or_null("Actors/RestBed") as WorldPortal25D
	var exit_portal: WorldPortal25D = inn.get_node_or_null("Actors/ExitPortal") as WorldPortal25D
	var embers: CPUParticles2D = inn.get_node_or_null("AmbientVFX/HearthEmbers") as CPUParticles2D
	var hearth_glow: Sprite2D = inn.get_node_or_null("AmbientVFX/HearthGlow") as Sprite2D

	assert_not_null(inn_layers, "Inn must contain SceneLayers25D.")
	assert_not_null(keeper, "Inn must contain Innkeeper NPC.")
	assert_eq(keeper.dialogue_title, "innkeeper_shop", "Innkeeper must trigger innkeeper_shop.")
	assert_not_null(bed, "Inn must contain RestBed trigger.")
	assert_eq(bed.dialogue_title, "inn_bed_rest", "RestBed must trigger inn_bed_rest.")
	assert_not_null(exit_portal, "Inn must contain ExitPortal.")
	assert_eq(exit_portal.target_scene_id, "town", "ExitPortal must return to town.")
	assert_not_null(embers, "Inn must contain HearthEmbers CPUParticles2D.")
	assert_true(embers.emitting, "HearthEmbers must be emitting.")
	assert_not_null(hearth_glow, "Inn must contain HearthGlow Sprite2D.")
	assert_true(hearth_glow.texture is GradientTexture2D, "HearthGlow must use GradientTexture2D.")

	if inn_layers.walk_texture != null:
		assert_true(inn_layers.is_walk_sdf(), "Inn walk_sdf.png must be recognized as continuous V2.0 SDF.")
		assert_true(inn_layers.is_walkable(Vector2(196.0, 260.0)), "Inn player spawn must be walkable.")
		assert_true(inn_layers.is_walkable(Vector2(248.0, 202.0)), "Inn counter interact spot must be walkable.")
		assert_true(inn_layers.is_walkable(Vector2(476.0, 196.0)), "Inn bed spot must be walkable.")
	if inn_layers.depth_texture != null:
		var d_img: Image = inn_layers.depth_texture.get_image()
		assert_not_null(d_img, "Inn depth_v2.png must provide a readable Image.")
		assert_eq(d_img.get_width(), 640, "Inn depth_v2.png width must be 640.")
		assert_eq(d_img.get_height(), 360, "Inn depth_v2.png height must be 360.")


func test_town_and_inn_portals_emit_scene_change_requested() -> void:
	watch_signals(EventBus)
	var town: Node2D = TOWN_SCENE.instantiate() as Node2D
	add_child_autofree(town)
	var inn_door: WorldPortal25D = town.get_node("Actors/InnDoorPortal") as WorldPortal25D
	inn_door.trigger_interact()
	assert_signal_emitted_with_parameters(
		EventBus,
		"scene_change_requested",
		["inn", inn_door.target_spawn_pos]
	)

	var inn: Node2D = INN_SCENE.instantiate() as Node2D
	add_child_autofree(inn)
	var exit_door: WorldPortal25D = inn.get_node("Actors/ExitPortal") as WorldPortal25D
	exit_door.trigger_interact()
	assert_signal_emitted_with_parameters(
		EventBus,
		"scene_change_requested",
		["town", exit_door.target_spawn_pos]
	)


func test_bridge_visual_grounding_keeps_sort_depth_and_gentle_lift() -> void:
	var town: Node2D = TOWN_SCENE.instantiate() as Node2D
	add_child_autofree(town)
	var player: Player25D = town.get_node("Actors/Player") as Player25D
	var bridge_mid := Vector2(384.0, 174.0)
	var elev: float = _layers.get_elevation(bridge_mid)
	assert_gt(elev, 2.0, "Bridge midpoint must have positive elevation.")
	player.position = bridge_mid
	player.call("_sync_depth")
	assert_eq(player.z_index, int(round(bridge_mid.y + elev)), "Sort depth must retain full y + elev.")
	var player_sprite: Sprite2D = player.get_node("Sprite2D") as Sprite2D
	var player_shadow: Sprite2D = player.get_node("ContactShadow") as Sprite2D
	assert_almost_eq(
		player_sprite.position.y,
		-elev * 0.25,
		0.05,
		"Bridge visual lift must stay grounded at -elev * 0.25."
	)
	assert_almost_eq(
		player_shadow.position.y,
		player_sprite.position.y,
		0.01,
		"ContactShadow must track Player visual lift on bridge."
	)


func test_storybook_theme_loads_and_applies_to_dialogue_box() -> void:
	assert_not_null(STORYBOOK_THEME, "storybook_theme.tres must load cleanly.")
	var dlg: DialogueBoxUI = DIALOGUE_BOX_SCENE.instantiate() as DialogueBoxUI
	add_child_autofree(dlg)
	var root_ctrl: Control = dlg.get_node("Root") as Control
	assert_eq(root_ctrl.theme, STORYBOOK_THEME, "DialogueBox Root must use storybook_theme.tres.")


func test_npc_dynamic_facing_maps_iso8_directions() -> void:
	var town: Node2D = TOWN_SCENE.instantiate() as Node2D
	add_child_autofree(town)
	var elder: NpcActor25D = town.get_node("Actors/ElderRowan") as NpcActor25D

	elder.face_towards(elder.position + Vector2(0.0, -40.0))
	assert_eq(elder.facing_dir, 0, "Facing North must select iso8 row 0.")
	elder.face_towards(elder.position + Vector2(40.0, 0.0))
	assert_eq(elder.facing_dir, 2, "Facing East must select iso8 row 2.")
	elder.face_towards(elder.position + Vector2(0.0, 40.0))
	assert_eq(elder.facing_dir, 4, "Facing South must select iso8 row 4.")
	elder.face_towards(elder.position + Vector2(-40.0, 0.0))
	assert_eq(elder.facing_dir, 6, "Facing West must select iso8 row 6.")


func test_maple_cache_discovery_grants_tonic_once_without_double_claim() -> void:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	var had_save: bool = save_mgr != null and bool(save_mgr.call("has_save"))
	WorldPickup25D.reset_claimed_state()
	var prev_tonics: int = GameState.tonic_count
	var town: Node2D = TOWN_SCENE.instantiate() as Node2D
	add_child_autofree(town)
	var cache: WorldPickup25D = town.get_node("Actors/MapleCache") as WorldPickup25D

	assert_false(WorldPickup25D.is_claimed(cache.pickup_id), "Maple cache should start unclaimed.")
	cache.trigger_interact()
	assert_true(WorldPickup25D.is_claimed(cache.pickup_id), "Maple cache should be marked claimed after interaction.")
	assert_eq(GameState.tonic_count, prev_tonics + cache.tonic_reward, "First claim must grant Maple Tonic.")

	cache.trigger_interact()
	assert_eq(GameState.tonic_count, prev_tonics + cache.tonic_reward, "Second interact must NOT double-grant tonic.")

	GameState.tonic_count = prev_tonics
	WorldPickup25D.reset_claimed_state()
	if not had_save and save_mgr != null and save_mgr.has_method("delete_save"):
		save_mgr.call("delete_save")


func test_mossbrook_dialogue_resource_parses_all_titles_cleanly() -> void:
	var dialogue_path: String = "res://dialogue/mossbrook.dialogue"
	assert_true(FileAccess.file_exists(dialogue_path), "mossbrook.dialogue must exist.")
	var raw: String = FileAccess.get_file_as_string(dialogue_path)
	var res: DialogueResource = DialogueManager.create_resource_from_text(raw) as DialogueResource
	assert_not_null(res, "mossbrook.dialogue must parse into a valid DialogueResource.")
	assert_false(res.lines.is_empty(), "Parsed dialogue must contain lines.")
	assert_true(res.cues.has("elder_rowan"), "Dialogue must define elder_rowan cue.")
	assert_true(res.cues.has("innkeeper_shop"), "Dialogue must define innkeeper_shop cue.")
	assert_true(res.cues.has("inn_bed_rest"), "Dialogue must define inn_bed_rest cue.")
	assert_true(res.cues.has("ironhorn_sentinel"), "Dialogue must define ironhorn_sentinel cue.")
	assert_true(res.cues.has("maple_cache_found"), "Dialogue must define maple_cache_found cue.")
	assert_true(res.cues.has("maple_cache_empty"), "Dialogue must define maple_cache_empty cue.")


func test_main_start_overlay_has_continue_and_new_game_buttons() -> void:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	var had_save: bool = save_mgr != null and bool(save_mgr.call("has_save"))
	if not had_save and save_mgr != null:
		save_mgr.call("save_game")

	var main_node: Node = MAIN_SCENE.instantiate()
	add_child_autofree(main_node)
	var cont_btn: Button = main_node.get_node_or_null(
		"GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/ContinueButton"
	) as Button
	var new_btn: Button = main_node.get_node_or_null(
		"GlobalUI/StartOverlay/CenterBox/TitleCard/Margin/VBox/NewGameButton"
	) as Button
	assert_not_null(cont_btn, "Main StartOverlay must expose ContinueButton.")
	assert_not_null(new_btn, "Main StartOverlay must expose NewGameButton.")
	if save_mgr != null:
		assert_true(cont_btn.visible, "ContinueButton must be visible when save exists.")
	assert_true(new_btn.visible, "NewGameButton must be visible.")

	if not had_save and save_mgr != null and save_mgr.has_method("delete_save"):
		save_mgr.call("delete_save")
	GameState.input_locked = false
