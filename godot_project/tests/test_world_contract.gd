extends GutTest

## Headless GUT contract tests verifying Pixel Barista V2.0 Walk SDF, Depth X-Ray,
## Water SDF, Town scene instantiation, NPC facing, hidden Maple Cache pickup, and dialogue parsing.

const TOWN_SCENE: PackedScene = preload("res://scenes/world/town.tscn")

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
	var leaves: CPUParticles2D = town.get_node_or_null("AmbientVFX/MapleLeaves") as CPUParticles2D
	var glows: Node2D = town.get_node_or_null("AmbientVFX/LanternGlows") as Node2D

	assert_not_null(elder, "ElderRowan NPC must exist in town.tscn.")
	assert_not_null(sentinel, "IronhornSentinel NPC must exist in town.tscn.")
	assert_not_null(cache, "MapleCache pickup must exist in town.tscn.")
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


func test_mossbrook_dialogue_resource_parses_all_titles_cleanly() -> void:
	var dialogue_path: String = "res://dialogue/mossbrook.dialogue"
	assert_true(FileAccess.file_exists(dialogue_path), "mossbrook.dialogue must exist.")
	var raw: String = FileAccess.get_file_as_string(dialogue_path)
	var res: DialogueResource = DialogueManager.create_resource_from_text(raw) as DialogueResource
	assert_not_null(res, "mossbrook.dialogue must parse into a valid DialogueResource.")
	assert_false(res.lines.is_empty(), "Parsed dialogue must contain lines.")
	assert_true(res.cues.has("elder_rowan"), "Dialogue must define elder_rowan cue.")
	assert_true(res.cues.has("ironhorn_sentinel"), "Dialogue must define ironhorn_sentinel cue.")
	assert_true(res.cues.has("maple_cache_found"), "Dialogue must define maple_cache_found cue.")
	assert_true(res.cues.has("maple_cache_empty"), "Dialogue must define maple_cache_empty cue.")
