class_name BattleStage
extends Node2D

## Turn-based 2vN Battle Presentation Stage subscribing to pure BattleEngine events.
## Features Speed-based Turn Order bar, dual heroes (Aria & Kael) with active gold floor ring,
## 3-enemy V-formation with selectable target reticle, AoE multi-Break VFX, staggered popup lanes,
## grounded dais contact shadows, Storybook-Ink theme, and AudioManager BGM/SFX.

const POPUP_WIDTH: float = 136.0
const POPUP_LANE_STEP: float = 20.0
const POPUP_MIN_Y: float = 64.0
const HERO_HOMES: Array[Vector2] = [Vector2(184.0, 224.0), Vector2(138.0, 250.0)]
const ENEMY_HOMES: Array[Vector2] = [Vector2(426.0, 212.0), Vector2(486.0, 232.0), Vector2(436.0, 254.0)]

var _encounter: EncounterData
var _engine := BattleEngine.new()
var _busy: bool = false
var _exiting: bool = false
var _idle_frame: int = 0
var _idle_timer: float = 0.0
var _pulse_time: float = 0.0
var _popup_lanes: Dictionary = {}
var _active_tweens: Array[Tween] = []
var _boost_armed_style: StyleBoxFlat

var _hero_sprites: Array[Sprite2D] = []
var _hero_shadows: Array[Sprite2D] = []
var _enemy_sprites: Array[Sprite2D] = []
var _enemy_shadows: Array[Sprite2D] = []
var _skill_buttons: Array[Button] = []

@onready var _backdrop: Sprite2D = $Backdrop as Sprite2D
@onready var _active_ring: Sprite2D = $Arena/ActiveHeroRing as Sprite2D
@onready var _target_reticle: Label = $Arena/TargetReticle as Label
@onready var _burst_vfx: CPUParticles2D = $Arena/BurstVFX as CPUParticles2D
@onready var _camera: Camera2D = $BattleCamera as Camera2D
@onready var _popups: Node2D = $Arena/Popups as Node2D
@onready var _break_flash: ColorRect = $BattleUI/BreakFlash as ColorRect
@onready var _turn_order_label: Label = $BattleUI/TopBanner/TopHBox/LeftBox/TurnOrderLabel as Label
@onready var _log_label: Label = $BattleUI/TopBanner/TopHBox/LeftBox/LogLabel as Label
@onready var _enemy_roster: VBoxContainer = $BattleUI/TopBanner/TopHBox/EnemyRoster as VBoxContainer
@onready var _telegraph_banner: PanelContainer = $BattleUI/TelegraphBanner as PanelContainer
@onready var _telegraph_label: Label = $BattleUI/TelegraphBanner/TelegraphLabel as Label
@onready var _party_box: VBoxContainer = $BattleUI/BottomBar/HBox/PartyStatsBox as VBoxContainer
@onready var _turn_status_label: Label = $BattleUI/BottomBar/HBox/PartyStatsBox/TurnStatusLabel as Label
@onready var _btn_skill0: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnSkill0 as Button
@onready var _btn_skill1: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnSkill1 as Button
@onready var _btn_skill2: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnSkill2 as Button
@onready var _btn_skill3: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnSkill3 as Button
@onready var _btn_target: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnTarget as Button
@onready var _btn_boost: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnBoost as Button
@onready var _btn_tonic: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnTonic as Button
@onready var _btn_retreat: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnRetreat as Button


func setup_encounter(encounter: EncounterData) -> void:
	_encounter = encounter


func _ready() -> void:
	_exiting = false
	if _encounter == null:
		_encounter = GameState.boss_encounter
	var tonic: ItemData = GameState.get_tonic_item()
	if _encounter != null and not _encounter.backdrop_path.is_empty():
		var bg: Texture2D = load(_encounter.backdrop_path) as Texture2D
		if bg != null:
			_backdrop.texture = bg

	_collect_arena_nodes()
	_setup_shadows_and_ring()
	_boost_armed_style = BattleVfxHelper.create_boost_armed_style()
	_wire_buttons()
	_wire_focus_neighbors()

	var heroes_roster: Array[UnitData] = GameState.party_blueprints
	var enemies_roster: Array[UnitData] = _encounter.get_enemy_roster() if _encounter != null else []
	if heroes_roster.is_empty() or enemies_roster.is_empty():
		return

	_bind_combatant_sprites(heroes_roster, enemies_roster)
	var init_events: Array[BattleEvent] = _engine.setup_party(
		heroes_roster, enemies_roster, tonic,
		GameState.get_party_hp_list(), GameState.get_party_mp_list(),
		GameState.tonic_count, int(Time.get_ticks_msec()) % 100000
	)
	if AudioManager != null:
		AudioManager.play_bgm("battle")
	_refresh_ui()
	_play_events(init_events)
	_focus_default_command()


func _exit_tree() -> void:
	_exiting = true
	for tw in _active_tweens:
		if is_instance_valid(tw):
			tw.kill()
	_active_tweens.clear()
	_popup_lanes.clear()
	if is_instance_valid(_camera):
		_camera.offset = Vector2.ZERO


func _process(delta: float) -> void:
	_idle_timer += delta
	if _idle_timer >= 0.16:
		_idle_timer -= 0.16
		_idle_frame = (_idle_frame + 1) % 8
		for i in range(_hero_sprites.size()):
			_hero_sprites[i].region_rect = Rect2(((_idle_frame + i * 2) % 8) * 64, 128, 64, 64)
		for j in range(_enemy_sprites.size()):
			_enemy_sprites[j].region_rect = Rect2(((_idle_frame + j * 3) % 8) * 64, 384, 64, 64)

	_pulse_time += delta * 5.5
	if _telegraph_banner.visible:
		_telegraph_banner.modulate = Color(1.0, 1.0, 1.0, 0.78 + 0.22 * sin(_pulse_time))
	if _active_ring.visible:
		_active_ring.modulate = Color(1.0, 1.0, 1.0, 0.72 + 0.28 * sin(_pulse_time))
	if _target_reticle.visible and _engine.target_enemy_idx >= 0 and _engine.target_enemy_idx < ENEMY_HOMES.size():
		var idx: int = _engine.target_enemy_idx
		var base: Vector2 = ENEMY_HOMES[idx]
		var y_off: float = -88.0 if idx == 1 else -70.0
		_target_reticle.position = Vector2(base.x - 20.0, base.y + y_off + sin(_pulse_time * 1.2) * 2.5)


func _unhandled_input(event: InputEvent) -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		if k.keycode == KEY_B and _engine.can_boost():
			_engine.toggle_boost()
			_play_sfx("ui")
			_refresh_ui()
			get_viewport().set_input_as_handled()
		elif k.keycode == KEY_T or k.keycode == KEY_TAB:
			_engine.cycle_target_enemy(1)
			_play_sfx("ui")
			_refresh_ui()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var click_pos: Vector2 = get_global_mouse_position()
			for idx in range(mini(_engine.enemies.size(), ENEMY_HOMES.size())):
				if _engine.enemies[idx].is_alive() and click_pos.distance_to(ENEMY_HOMES[idx] + Vector2(0.0, -28.0)) <= 32.0:
					_engine.select_target_enemy(idx)
					_play_sfx("ui")
					_refresh_ui()
					get_viewport().set_input_as_handled()
					return


func spawn_combat_popup(
	target_is_player: bool, text: String, col: Color, font_size: int = 12, slot_index: int = 0
) -> Label:
	var key: String = "%s_%d" % ["h" if target_is_player else "e", slot_index]
	var lane: int = _allocate_popup_lane(key)
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(POPUP_WIDTH, 0.0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0.169, 0.114, 0.125, 1.0))
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.set_meta("popup_lane", lane)

	var anchor: Vector2 = _get_combatant_home(target_is_player, slot_index)
	var head_off: float = 72.0 if target_is_player else (84.0 if slot_index == 1 else 68.0)
	var x_jit: float = 0.0 if lane % 3 == 0 else (7.0 if lane % 3 == 1 else -7.0)
	var start_y: float = maxf(anchor.y - head_off - float(lane) * POPUP_LANE_STEP, POPUP_MIN_Y)
	lbl.position = Vector2(anchor.x - POPUP_WIDTH * 0.5 + x_jit, start_y)
	_popups.add_child(lbl)

	var list: Array = _popup_lanes.get(key, []) as Array
	list.append(lbl)
	_popup_lanes[key] = list

	var tw: Tween = _track_tween(create_tween())
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", start_y - 18.0, 0.78).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.44).set_delay(0.34)
	tw.finished.connect(_cleanup_popup.bind(lbl, key))
	return lbl


func _collect_arena_nodes() -> void:
	_hero_sprites = [$Arena/HeroSprite as Sprite2D, $Arena/HeroSprite1 as Sprite2D]
	_hero_shadows = [$Arena/HeroShadow as Sprite2D, $Arena/HeroShadow1 as Sprite2D]
	_enemy_sprites = [$Arena/EnemySprite0 as Sprite2D, $Arena/EnemySprite as Sprite2D, $Arena/EnemySprite2 as Sprite2D]
	_enemy_shadows = [$Arena/EnemyShadow0 as Sprite2D, $Arena/EnemyShadow as Sprite2D, $Arena/EnemyShadow2 as Sprite2D]
	_skill_buttons = [_btn_skill0, _btn_skill1, _btn_skill2, _btn_skill3]


func _setup_shadows_and_ring() -> void:
	var plum := Color(0.169, 0.114, 0.125, 0.48)
	var hero_shd: ImageTexture = BattleVfxHelper.create_ellipse_texture(32, 9, plum, false)
	var imp_shd: ImageTexture = BattleVfxHelper.create_ellipse_texture(30, 9, plum, false)
	var boss_shd: ImageTexture = BattleVfxHelper.create_ellipse_texture(44, 13, Color(0.169, 0.114, 0.125, 0.5), false)
	for i in range(_hero_shadows.size()):
		_hero_shadows[i].texture = hero_shd
		_hero_shadows[i].position = HERO_HOMES[i]
	for j in range(_enemy_shadows.size()):
		_enemy_shadows[j].texture = boss_shd if j == 1 else imp_shd
		_enemy_shadows[j].position = ENEMY_HOMES[j]
	_active_ring.texture = BattleVfxHelper.create_ellipse_texture(42, 14, Color(1.0, 0.86, 0.36, 0.9), true)


func _bind_combatant_sprites(heroes_roster: Array[UnitData], enemies_roster: Array[UnitData]) -> void:
	for i in range(_hero_sprites.size()):
		var active: bool = i < heroes_roster.size()
		_hero_sprites[i].visible = active
		_hero_shadows[i].visible = active
		if active:
			_hero_sprites[i].position = HERO_HOMES[i]
			var tex_path: String = heroes_roster[i].sprite_sheet_path
			if not tex_path.is_empty() and ResourceLoader.exists(tex_path):
				_hero_sprites[i].texture = load(tex_path) as Texture2D
			elif i == 1:
				_hero_sprites[i].self_modulate = Color(0.75, 0.9, 1.0, 1.0)
	for j in range(_enemy_sprites.size()):
		var active: bool = j < enemies_roster.size()
		_enemy_sprites[j].visible = active
		_enemy_shadows[j].visible = active
		if active:
			_enemy_sprites[j].position = ENEMY_HOMES[j]
			var is_boss: bool = enemies_roster[j].id == "boss_ironhorn"
			_enemy_sprites[j].scale = Vector2(1.55, 1.55) if is_boss else Vector2(1.2, 1.2)
			var tex_path: String = enemies_roster[j].sprite_sheet_path
			if not tex_path.is_empty() and ResourceLoader.exists(tex_path):
				_enemy_sprites[j].texture = load(tex_path) as Texture2D


func _wire_buttons() -> void:
	for i in range(_skill_buttons.size()):
		_skill_buttons[i].pressed.connect(_on_skill_pressed.bind(i))
	_btn_target.pressed.connect(_on_target_pressed)
	_btn_boost.pressed.connect(_on_boost_pressed)
	_btn_tonic.pressed.connect(_on_tonic_pressed)
	_btn_retreat.pressed.connect(_on_retreat_pressed)
	for j in range(3):
		var row: HBoxContainer = _enemy_roster.get_node("EnemyRow%d" % j) as HBoxContainer
		row.gui_input.connect(_on_enemy_row_input.bind(j))


func _wire_focus_neighbors() -> void:
	var row1: Array[Button] = [_btn_skill0, _btn_skill1, _btn_skill2, _btn_skill3]
	var row2: Array[Button] = [_btn_target, _btn_boost, _btn_tonic, _btn_retreat]
	for i in range(4):
		row1[i].focus_neighbor_bottom = row2[i].get_path()
		row2[i].focus_neighbor_top = row1[i].get_path()
		if i > 0:
			row1[i].focus_neighbor_left = row1[i - 1].get_path()
			row2[i].focus_neighbor_left = row2[i - 1].get_path()
		if i < 3:
			row1[i].focus_neighbor_right = row1[i + 1].get_path()
			row2[i].focus_neighbor_right = row2[i + 1].get_path()


func _focus_default_command() -> void:
	if not _exiting and is_inside_tree() and not _btn_skill0.disabled:
		_btn_skill0.grab_focus()


func _release_command_focus() -> void:
	if _exiting or not is_inside_tree():
		return
	var owner_ctrl: Control = get_viewport().gui_get_focus_owner()
	if owner_ctrl != null:
		owner_ctrl.release_focus()


func _on_enemy_row_input(event: InputEvent, enemy_idx: int) -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and _engine.select_target_enemy(enemy_idx):
			_play_sfx("ui")
			_refresh_ui()


func _on_target_pressed() -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	_engine.cycle_target_enemy(1)
	_play_sfx("ui")
	_refresh_ui()


func _on_boost_pressed() -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	_engine.set_boost_armed(_btn_boost.button_pressed)
	_play_sfx("ui")
	_refresh_ui()


func _on_skill_pressed(skill_idx: int) -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	var hero: BattleCombatant = _engine.get_active_hero()
	if hero == null or skill_idx >= hero.data.skills.size():
		return
	_run_player_sequence(_engine.execute_player_skill(hero.data.skills[skill_idx]))


func _on_tonic_pressed() -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	_run_player_sequence(_engine.execute_player_tonic())


func _on_retreat_pressed() -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	_run_player_sequence(_engine.execute_player_retreat(_encounter.can_retreat))


func _run_player_sequence(events: Array[BattleEvent]) -> void:
	_busy = true
	_release_command_focus()
	_refresh_ui()
	await _play_events(events)
	if _exiting or not is_inside_tree():
		return

	while _engine.phase == BattleEngine.Phase.ENEMY_TURN:
		await get_tree().create_timer(0.32).timeout
		if _exiting or not is_inside_tree():
			return
		await _play_events(_engine.execute_enemy_turn())
		if _exiting or not is_inside_tree():
			return

	if _engine.phase == BattleEngine.Phase.VICTORY:
		_play_sfx("victory")
		await get_tree().create_timer(1.2).timeout
		if _exiting or not is_inside_tree():
			return
		var reward: int = _encounter.gold_reward if _encounter != null else 80
		GameState.apply_party_battle_result(
			_engine.get_party_hp_dict(), _engine.get_party_mp_dict(), _engine.tonic_count, true, reward
		)
		EventBus.battle_finished.emit(true, false)
	elif _engine.phase == BattleEngine.Phase.DEFEAT:
		await get_tree().create_timer(1.2).timeout
		if _exiting or not is_inside_tree():
			return
		GameState.apply_party_battle_result({}, {}, _engine.tonic_count, false, 0)
		GameState.heal_party()
		EventBus.battle_finished.emit(false, false)
	elif _engine.phase == BattleEngine.Phase.RETREATED:
		await get_tree().create_timer(0.6).timeout
		if _exiting or not is_inside_tree():
			return
		GameState.apply_party_battle_result(
			_engine.get_party_hp_dict(), _engine.get_party_mp_dict(), _engine.tonic_count, false, 0
		)
		EventBus.battle_finished.emit(false, true)
	else:
		_busy = false
		_refresh_ui()
		_focus_default_command()


func _play_events(events: Array[BattleEvent]) -> void:
	for ev in events:
		if _exiting or not is_inside_tree():
			return
		match ev.type:
			BattleEvent.Type.TURN_STARTED, BattleEvent.Type.ACTION_REJECTED, BattleEvent.Type.BATTLE_RETREATED:
				_log_label.text = ev.label
			BattleEvent.Type.ACTION_USED:
				_log_label.text = ev.label
				if ev.actor_is_player != ev.target_is_player:
					await _animate_lunge(ev.actor_is_player, ev.actor_index)
			BattleEvent.Type.BOOST_USED:
				_spawn_vfx(true, ev.target_index, ev.color)
				spawn_combat_popup(true, ev.label, ev.color, 12, ev.target_index)
			BattleEvent.Type.SHIELD_DAMAGED:
				spawn_combat_popup(false, ev.label, ev.color, 11, ev.target_index)
			BattleEvent.Type.ENEMY_BROKEN:
				_log_label.text = ev.label
				_play_sfx("break")
				_spawn_vfx(false, ev.target_index, ev.color)
				spawn_combat_popup(false, "BREAK!!", ev.color, 16, ev.target_index)
				await _animate_break_flash()
			BattleEvent.Type.ENEMY_STUNNED, BattleEvent.Type.ENEMY_RECOVERED:
				_log_label.text = ev.label
				var tag: String = "STUNNED!" if ev.type == BattleEvent.Type.ENEMY_STUNNED else "SHIELDS UP!"
				spawn_combat_popup(false, tag, ev.color, 11, ev.target_index)
				await get_tree().create_timer(0.28).timeout
			BattleEvent.Type.BOSS_ENRAGED:
				_log_label.text = ev.label
				_spawn_vfx(false, ev.target_index, ev.color)
				spawn_combat_popup(false, "PHASE 2!", ev.color, 13, ev.target_index)
				await get_tree().create_timer(0.28).timeout
			BattleEvent.Type.BOSS_TELEGRAPH, BattleEvent.Type.BATTLE_WON, BattleEvent.Type.BATTLE_LOST:
				_log_label.text = ev.label
			BattleEvent.Type.DAMAGE_DEALT:
				_play_sfx("hit")
				_spawn_vfx(ev.target_is_player, ev.target_index, ev.color)
				spawn_combat_popup(ev.target_is_player, ev.label, ev.color, 13, ev.target_index)
				await _animate_hit_feedback(ev.target_is_player, ev.target_index)
			BattleEvent.Type.HEAL_APPLIED, BattleEvent.Type.MP_RESTORED, BattleEvent.Type.GUARD_RAISED:
				_play_sfx("heal")
				_spawn_vfx(ev.target_is_player, ev.target_index, ev.color)
				spawn_combat_popup(ev.target_is_player, ev.label, ev.color, 11, ev.target_index)
				await get_tree().create_timer(0.22).timeout
		if _exiting or not is_inside_tree():
			return
		_refresh_ui()


func _animate_lunge(is_player: bool, slot_idx: int) -> void:
	if _exiting or not is_inside_tree():
		return
	var spr: Sprite2D = _get_combatant_sprite(is_player, slot_idx)
	var shd: Sprite2D = _get_combatant_shadow(is_player, slot_idx)
	if spr == null or shd == null:
		return
	var home: Vector2 = _get_combatant_home(is_player, slot_idx)
	var dx: float = 46.0 if is_player else -46.0
	var tw: Tween = _track_tween(create_tween())
	tw.set_parallel(true)
	tw.tween_property(spr, "position", home + Vector2(dx, -6.0), 0.13).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "position:x", home.x + dx, 0.13).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "scale", Vector2(0.88, 0.88), 0.13).set_trans(Tween.TRANS_QUAD)
	tw.chain().set_parallel(true)
	tw.tween_property(spr, "position", home, 0.16).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "position:x", home.x, 0.16).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_QUAD)
	await tw.finished


func _animate_hit_feedback(target_is_player: bool, slot_idx: int) -> void:
	if _exiting or not is_inside_tree():
		return
	var spr: Sprite2D = _get_combatant_sprite(target_is_player, slot_idx)
	var mat := spr.material as ShaderMaterial if spr != null else null
	if mat != null:
		mat.set_shader_parameter("flash_amount", 0.92)
	var shake_tw: Tween = _track_tween(create_tween())
	shake_tw.tween_property(_camera, "offset", Vector2(4.0, -2.0), 0.04)
	shake_tw.tween_property(_camera, "offset", Vector2(-3.0, 2.0), 0.04)
	shake_tw.tween_property(_camera, "offset", Vector2.ZERO, 0.05)
	await get_tree().create_timer(0.06).timeout
	if _exiting or not is_inside_tree():
		return
	if mat != null:
		mat.set_shader_parameter("flash_amount", 0.0)
	if is_instance_valid(shake_tw) and shake_tw.is_running():
		await shake_tw.finished


func _animate_break_flash() -> void:
	if _exiting or not is_inside_tree():
		return
	_break_flash.color = Color(1.0, 0.9, 0.45, 0.42)
	var tw: Tween = _track_tween(create_tween())
	tw.set_parallel(true)
	tw.tween_property(_break_flash, "color:a", 0.0, 0.32).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_camera, "offset", Vector2(6.0, -4.0), 0.05)
	tw.chain().tween_property(_camera, "offset", Vector2(-5.0, 3.0), 0.05)
	tw.chain().tween_property(_camera, "offset", Vector2.ZERO, 0.07)
	await tw.finished


func _spawn_vfx(target_is_player: bool, slot_idx: int, col: Color) -> void:
	_burst_vfx.position = _get_combatant_home(target_is_player, slot_idx) + Vector2(0.0, -22.0)
	_burst_vfx.color = col
	_burst_vfx.restart()
	_burst_vfx.emitting = true


func _allocate_popup_lane(key: String) -> int:
	var raw_list: Array = _popup_lanes.get(key, []) as Array
	var used: Dictionary = {}
	var alive: Array = []
	for item in raw_list:
		var lbl := item as Label
		if is_instance_valid(lbl) and not lbl.is_queued_for_deletion():
			alive.append(lbl)
			used[int(lbl.get_meta("popup_lane", 0))] = true
	_popup_lanes[key] = alive
	var lane: int = 0
	while used.has(lane):
		lane += 1
	return lane


func _cleanup_popup(lbl: Label, key: String) -> void:
	var raw_list: Array = _popup_lanes.get(key, []) as Array
	raw_list.erase(lbl)
	_popup_lanes[key] = raw_list
	if is_instance_valid(lbl):
		lbl.queue_free()


func _track_tween(tw: Tween) -> Tween:
	_active_tweens.append(tw)
	tw.finished.connect(func() -> void: _active_tweens.erase(tw))
	return tw


func _play_sfx(sfx_name: String) -> void:
	if AudioManager != null:
		AudioManager.play_sfx(sfx_name)


func _get_combatant_home(is_player: bool, slot_idx: int) -> Vector2:
	var arr: Array[Vector2] = HERO_HOMES if is_player else ENEMY_HOMES
	return arr[clampi(slot_idx, 0, arr.size() - 1)]


func _get_combatant_sprite(is_player: bool, slot_idx: int) -> Sprite2D:
	var arr: Array[Sprite2D] = _hero_sprites if is_player else _enemy_sprites
	return arr[slot_idx] if (slot_idx >= 0 and slot_idx < arr.size()) else null


func _get_combatant_shadow(is_player: bool, slot_idx: int) -> Sprite2D:
	var arr: Array[Sprite2D] = _hero_shadows if is_player else _enemy_shadows
	return arr[slot_idx] if (slot_idx >= 0 and slot_idx < arr.size()) else null


func _refresh_ui() -> void:
	if _engine.heroes.is_empty() or _engine.enemies.is_empty():
		return
	var preview: Array[Dictionary] = _engine.get_turn_order_preview(5)
	var parts: PackedStringArray = []
	for item in preview:
		parts.append(BattleVfxHelper.short_unit_name(str(item["name"])) + ("*" if bool(item["broken"]) else ""))
	_turn_order_label.text = "Next: " + " > ".join(parts)
	BattleVfxHelper.refresh_enemy_roster(
		_engine, _enemy_roster, _enemy_sprites, _enemy_shadows, _target_reticle, _telegraph_banner, _telegraph_label
	)
	BattleVfxHelper.refresh_party_cards(_engine, _party_box, _hero_sprites, _active_ring, HERO_HOMES)
	_refresh_commands()


func _refresh_commands() -> void:
	var active_h: BattleCombatant = _engine.get_active_hero()
	var can_act: bool = (not _busy) and _engine.phase == BattleEngine.Phase.PLAYER_TURN and active_h != null
	if can_act:
		_turn_status_label.text = "> %s'S TURN" % active_h.display_name.to_upper()
		_turn_status_label.add_theme_color_override("font_color", Color(0.91, 0.776, 0.471, 1.0))
	elif _engine.phase == BattleEngine.Phase.VICTORY:
		_turn_status_label.text = "* VICTORY! +%dG" % (_encounter.gold_reward if _encounter != null else 80)
		_turn_status_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36, 1.0))
	elif _engine.phase == BattleEngine.Phase.DEFEAT:
		_turn_status_label.text = "X DEFEATED"
		_turn_status_label.add_theme_color_override("font_color", Color(0.95, 0.42, 0.4, 1.0))
	else:
		_turn_status_label.text = "... RESOLVING"
		_turn_status_label.add_theme_color_override("font_color", Color(0.84, 0.74, 0.62, 0.92))

	for i in range(_skill_buttons.size()):
		var btn: Button = _skill_buttons[i]
		if active_h != null and i < active_h.data.skills.size():
			var sk: SkillData = active_h.data.skills[i]
			btn.visible = true
			btn.text = BattleVfxHelper.short_skill_label(sk)
			btn.tooltip_text = sk.description
			btn.disabled = not (can_act and _engine.can_use_skill(sk))
		else:
			btn.visible = false

	_btn_target.disabled = not (can_act and _engine.enemies.size() > 1)
	_btn_tonic.disabled = not (can_act and _engine.can_use_tonic())
	_btn_tonic.text = "Tonic x%d" % _engine.tonic_count
	_btn_retreat.disabled = not (can_act and _encounter != null and _encounter.can_retreat)
	_btn_boost.disabled = not (can_act and _engine.can_boost())
	_btn_boost.set_pressed_no_signal(_engine.boost_armed)
	_btn_boost.text = "BOOST ON!" if _engine.boost_armed else "Boost [B]"
	if _engine.boost_armed:
		_btn_boost.add_theme_color_override("font_color", Color(1.0, 0.94, 0.52, 1.0))
		_btn_boost.add_theme_stylebox_override("normal", _boost_armed_style)
		_btn_boost.add_theme_stylebox_override("focus", _boost_armed_style)
	else:
		_btn_boost.remove_theme_color_override("font_color")
		_btn_boost.remove_theme_stylebox_override("normal")
		_btn_boost.remove_theme_stylebox_override("focus")
