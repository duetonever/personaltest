extends GutTest

## Headless GUT contract tests verifying Pixel Barista V2.0 Walk SDF, Depth X-Ray, and Water SDF.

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
