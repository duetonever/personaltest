class_name BattleStage
extends Node2D

## Turn-based Battle Presentation Stage subscribing to pure BattleEngine events.
## Uses WebGL2-safe Tween lunges, grounded dais contact shadows, staggered popup lanes,
## CPUParticles2D, hitstop, hit-flash shader, Break flash, and Storybook-Ink RPG UI.

const POPUP_WIDTH: float = 148.0
const POPUP_LANE_STEP: float = 22.0
const POPUP_MIN_Y: float = 56.0
const HERO_POPUP_BASE_Y: float = 160.0
const ENEMY_POPUP_BASE_Y: float = 140.0

var _encounter: EncounterData
var _engine := BattleEngine.new()
var _busy: bool = false
var _exiting: bool = false
var _hero_home: Vector2 = Vector2(182.0, 246.0)
var _enemy_home: Vector2 = Vector2(458.0, 240.0)
var _idle_frame: int = 0
var _idle_timer: float = 0.0
var _pulse_time: float = 0.0
var _hero_popups: Array[Label] = []
var _enemy_popups: Array[Label] = []
var _active_tweens: Array[Tween] = []
var _boost_armed_style: StyleBoxFlat

@onready var _backdrop: Sprite2D = $Backdrop as Sprite2D
@onready var _hero_shadow: Sprite2D = $Arena/HeroShadow as Sprite2D
@onready var _enemy_shadow: Sprite2D = $Arena/EnemyShadow as Sprite2D
@onready var _hero_sprite: Sprite2D = $Arena/HeroSprite as Sprite2D
@onready var _enemy_sprite: Sprite2D = $Arena/EnemySprite as Sprite2D
@onready var _burst_vfx: CPUParticles2D = $Arena/BurstVFX as CPUParticles2D
@onready var _camera: Camera2D = $BattleCamera as Camera2D
@onready var _popups: Node2D = $Arena/Popups as Node2D
@onready var _break_flash: ColorRect = $BattleUI/BreakFlash as ColorRect
@onready var _log_label: Label = $BattleUI/TopBanner/TopHBox/LogLabel as Label
@onready var _enemy_name_label: Label = $BattleUI/TopBanner/TopHBox/EnemyBox/EnemyHeader/EnemyNameLabel as Label
@onready var _enemy_shield_label: Label = $BattleUI/TopBanner/TopHBox/EnemyBox/EnemyHeader/EnemyShieldLabel as Label
@onready var _enemy_hp_bar: ProgressBar = $BattleUI/TopBanner/TopHBox/EnemyBox/EnemyHpBar as ProgressBar
@onready var _enemy_hp_text: Label = $BattleUI/TopBanner/TopHBox/EnemyBox/EnemyHpBar/EnemyHpText as Label
@onready var _telegraph_banner: PanelContainer = $BattleUI/TelegraphBanner as PanelContainer
@onready var _telegraph_label: Label = $BattleUI/TelegraphBanner/TelegraphLabel as Label
@onready var _hero_name_label: Label = $BattleUI/BottomBar/HBox/HeroStatsBox/HeroHeader/HeroNameLabel as Label
@onready var _hero_bp_label: Label = $BattleUI/BottomBar/HBox/HeroStatsBox/HeroHeader/HeroBpLabel as Label
@onready var _hero_hp_bar: ProgressBar = $BattleUI/BottomBar/HBox/HeroStatsBox/HeroHpBar as ProgressBar
@onready var _hero_hp_text: Label = $BattleUI/BottomBar/HBox/HeroStatsBox/HeroHpBar/HeroHpText as Label
@onready var _hero_mp_bar: ProgressBar = $BattleUI/BottomBar/HBox/HeroStatsBox/HeroMpBar as ProgressBar
@onready var _hero_mp_text: Label = $BattleUI/BottomBar/HBox/HeroStatsBox/HeroMpBar/HeroMpText as Label
@onready var _turn_status_label: Label = $BattleUI/BottomBar/HBox/HeroStatsBox/TurnStatusLabel as Label
@onready var _btn_strike: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnStrike as Button
@onready var _btn_frost: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnFrost as Button
@onready var _btn_skill: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnSkill as Button
@onready var _btn_boost: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnBoost as Button
@onready var _btn_guard: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnGuard as Button
@onready var _btn_tonic: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnTonic as Button
@onready var _btn_retreat: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnRetreat as Button
@onready var _sfx_hit: AudioStreamPlayer = $SfxHit as AudioStreamPlayer
@onready var _sfx_heal: AudioStreamPlayer = $SfxHeal as AudioStreamPlayer


func setup_encounter(encounter: EncounterData) -> void:
	_encounter = encounter


func _ready() -> void:
	_exiting = false
	if _encounter == null:
		_encounter = GameState.boss_encounter
	var hero_data: UnitData = GameState.hero_blueprint
	var tonic: ItemData = GameState.get_tonic_item()
	if _encounter != null and not _encounter.backdrop_path.is_empty():
		var bg: Texture2D = load(_encounter.backdrop_path) as Texture2D
		if bg != null:
			_backdrop.texture = bg

	_hero_sprite.position = _hero_home
	_enemy_sprite.position = _enemy_home
	_setup_contact_shadows()
	_setup_boost_armed_style()
	_wire_buttons()
	_wire_focus_neighbors()

	if hero_data == null or _encounter == null or _encounter.enemy == null:
		return

	var init_events: Array[BattleEvent] = _engine.setup(
		hero_data,
		_encounter.enemy,
		tonic,
		GameState.hero_hp,
		GameState.hero_mp,
		GameState.tonic_count,
		int(Time.get_ticks_msec()) % 100000
	)
	_refresh_ui()
	_play_events(init_events)
	_focus_default_command()


func _exit_tree() -> void:
	_exiting = true
	for tw in _active_tweens:
		if is_instance_valid(tw):
			tw.kill()
	_active_tweens.clear()
	_hero_popups.clear()
	_enemy_popups.clear()
	if is_instance_valid(_camera):
		_camera.offset = Vector2.ZERO


func _process(delta: float) -> void:
	_idle_timer += delta
	if _idle_timer >= 0.16:
		_idle_timer -= 0.16
		_idle_frame = (_idle_frame + 1) % 8
		# Row 2 = East (hero faces right), Row 6 = West (boss faces left)
		_hero_sprite.region_rect = Rect2(_idle_frame * 64, 2 * 64, 64, 64)
		_enemy_sprite.region_rect = Rect2(_idle_frame * 64, 6 * 64, 64, 64)

	if _telegraph_banner.visible:
		_pulse_time += delta * 6.0
		var alpha: float = 0.78 + 0.22 * sin(_pulse_time)
		_telegraph_banner.modulate = Color(1.0, 1.0, 1.0, alpha)
	else:
		_pulse_time = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return
		if k.keycode == KEY_B and _engine.can_boost():
			_engine.toggle_boost()
			_refresh_ui()
			get_viewport().set_input_as_handled()


func spawn_combat_popup(
	target_is_player: bool,
	text: String,
	col: Color,
	font_size: int = 14
) -> Label:
	var lane: int = _allocate_popup_lane(target_is_player)
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(POPUP_WIDTH, 0.0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0.169, 0.114, 0.125, 1.0))
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.set_meta("popup_lane", lane)

	var anchor_x: float = _hero_home.x if target_is_player else _enemy_home.x
	var base_y: float = HERO_POPUP_BASE_Y if target_is_player else ENEMY_POPUP_BASE_Y
	var x_jitter: float = 0.0 if lane % 3 == 0 else (8.0 if lane % 3 == 1 else -8.0)
	var start_y: float = maxf(base_y - float(lane) * POPUP_LANE_STEP, POPUP_MIN_Y)
	lbl.position = Vector2(anchor_x - POPUP_WIDTH * 0.5 + x_jitter, start_y)
	_popups.add_child(lbl)

	var list: Array[Label] = _hero_popups if target_is_player else _enemy_popups
	list.append(lbl)

	var tw: Tween = _track_tween(create_tween())
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", start_y - 20.0, 0.78).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.44).set_delay(0.34)
	tw.finished.connect(_cleanup_popup.bind(lbl, target_is_player))
	return lbl


func _setup_contact_shadows() -> void:
	_hero_shadow.texture = _create_contact_shadow_texture(34, 10)
	_hero_shadow.position = _hero_home
	_enemy_shadow.texture = _create_contact_shadow_texture(46, 13)
	_enemy_shadow.position = _enemy_home


func _create_contact_shadow_texture(width: int, height: int) -> ImageTexture:
	var img: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	var rx: float = float(width) * 0.5
	var ry: float = float(height) * 0.5
	for y in range(height):
		for x in range(width):
			var dx: float = (float(x) + 0.5 - rx) / rx
			var dy: float = (float(y) + 0.5 - ry) / ry
			var d: float = dx * dx + dy * dy
			if d <= 0.62:
				img.set_pixel(x, y, Color(0.169, 0.114, 0.125, 0.48))
			elif d <= 1.0:
				img.set_pixel(x, y, Color(0.169, 0.114, 0.125, 0.24))
			else:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	return ImageTexture.create_from_image(img)


func _setup_boost_armed_style() -> void:
	_boost_armed_style = StyleBoxFlat.new()
	_boost_armed_style.bg_color = Color(0.42, 0.28, 0.09, 0.98)
	_boost_armed_style.border_width_left = 2
	_boost_armed_style.border_width_top = 2
	_boost_armed_style.border_width_right = 2
	_boost_armed_style.border_width_bottom = 2
	_boost_armed_style.border_color = Color(1.0, 0.87, 0.4, 1.0)
	_boost_armed_style.corner_radius_top_left = 2
	_boost_armed_style.corner_radius_top_right = 2
	_boost_armed_style.corner_radius_bottom_right = 2
	_boost_armed_style.corner_radius_bottom_left = 2
	_boost_armed_style.anti_aliasing = false
	_boost_armed_style.content_margin_left = 6.0
	_boost_armed_style.content_margin_top = 3.0
	_boost_armed_style.content_margin_right = 6.0
	_boost_armed_style.content_margin_bottom = 3.0


func _wire_buttons() -> void:
	_btn_strike.pressed.connect(_on_skill_pressed.bind(0))
	_btn_skill.pressed.connect(_on_skill_pressed.bind(1))
	_btn_guard.pressed.connect(_on_skill_pressed.bind(2))
	_btn_frost.pressed.connect(_on_skill_pressed.bind(3))
	_btn_boost.pressed.connect(_on_boost_pressed)
	_btn_tonic.pressed.connect(_on_tonic_pressed)
	_btn_retreat.pressed.connect(_on_retreat_pressed)


func _wire_focus_neighbors() -> void:
	_btn_strike.focus_neighbor_right = _btn_frost.get_path()
	_btn_strike.focus_neighbor_bottom = _btn_boost.get_path()
	_btn_frost.focus_neighbor_left = _btn_strike.get_path()
	_btn_frost.focus_neighbor_right = _btn_skill.get_path()
	_btn_frost.focus_neighbor_bottom = _btn_guard.get_path()
	_btn_skill.focus_neighbor_left = _btn_frost.get_path()
	_btn_skill.focus_neighbor_bottom = _btn_tonic.get_path()

	_btn_boost.focus_neighbor_top = _btn_strike.get_path()
	_btn_boost.focus_neighbor_right = _btn_guard.get_path()
	_btn_guard.focus_neighbor_top = _btn_frost.get_path()
	_btn_guard.focus_neighbor_left = _btn_boost.get_path()
	_btn_guard.focus_neighbor_right = _btn_tonic.get_path()
	_btn_tonic.focus_neighbor_top = _btn_skill.get_path()
	_btn_tonic.focus_neighbor_left = _btn_guard.get_path()
	_btn_tonic.focus_neighbor_right = _btn_retreat.get_path()
	_btn_retreat.focus_neighbor_top = _btn_skill.get_path()
	_btn_retreat.focus_neighbor_left = _btn_tonic.get_path()


func _focus_default_command() -> void:
	if not _exiting and is_inside_tree() and not _btn_strike.disabled:
		_btn_strike.grab_focus()


func _release_command_focus() -> void:
	if _exiting or not is_inside_tree():
		return
	var owner_ctrl: Control = get_viewport().gui_get_focus_owner()
	if owner_ctrl != null:
		owner_ctrl.release_focus()


func _on_boost_pressed() -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	_engine.set_boost_armed(_btn_boost.button_pressed)
	_refresh_ui()


func _on_skill_pressed(skill_idx: int) -> void:
	if _busy or _exiting or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	if _engine.hero_data == null or skill_idx >= _engine.hero_data.skills.size():
		return
	var skill: SkillData = _engine.hero_data.skills[skill_idx]
	_run_player_sequence(_engine.execute_player_skill(skill))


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

	if _engine.phase == BattleEngine.Phase.ENEMY_TURN:
		await get_tree().create_timer(0.35).timeout
		if _exiting or not is_inside_tree():
			return
		var enemy_events: Array[BattleEvent] = _engine.execute_enemy_turn()
		await _play_events(enemy_events)
		if _exiting or not is_inside_tree():
			return

	if _engine.phase == BattleEngine.Phase.VICTORY:
		await get_tree().create_timer(1.1).timeout
		if _exiting or not is_inside_tree():
			return
		GameState.apply_battle_result(_engine.hero_hp, _engine.hero_mp, _engine.tonic_count, true)
		EventBus.battle_finished.emit(true, false)
	elif _engine.phase == BattleEngine.Phase.DEFEAT:
		await get_tree().create_timer(1.2).timeout
		if _exiting or not is_inside_tree():
			return
		GameState.apply_battle_result(1, _engine.hero_mp, _engine.tonic_count, false)
		GameState.heal_party()
		EventBus.battle_finished.emit(false, false)
	elif _engine.phase == BattleEngine.Phase.RETREATED:
		await get_tree().create_timer(0.6).timeout
		if _exiting or not is_inside_tree():
			return
		GameState.apply_battle_result(_engine.hero_hp, _engine.hero_mp, _engine.tonic_count, false)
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
					await _animate_lunge(ev.actor_is_player)
			BattleEvent.Type.BOOST_USED:
				_spawn_vfx(true, ev.color)
				spawn_combat_popup(true, ev.label, ev.color, 13)
			BattleEvent.Type.SHIELD_DAMAGED:
				spawn_combat_popup(false, ev.label, ev.color, 12)
			BattleEvent.Type.ENEMY_BROKEN:
				_log_label.text = ev.label
				_play_sfx(_sfx_hit)
				_spawn_vfx(false, ev.color)
				spawn_combat_popup(false, "BREAK!!", ev.color, 17)
				await _animate_break_flash()
			BattleEvent.Type.ENEMY_STUNNED, BattleEvent.Type.ENEMY_RECOVERED:
				_log_label.text = ev.label
				var tag: String = (
					"STUNNED!"
					if ev.type == BattleEvent.Type.ENEMY_STUNNED
					else "SHIELDS UP!"
				)
				spawn_combat_popup(false, tag, ev.color, 13)
				await get_tree().create_timer(0.32).timeout
			BattleEvent.Type.BOSS_ENRAGED:
				_log_label.text = ev.label
				_spawn_vfx(false, ev.color)
				spawn_combat_popup(false, "PHASE 2!", ev.color, 14)
				await get_tree().create_timer(0.32).timeout
			BattleEvent.Type.BOSS_TELEGRAPH:
				_log_label.text = ev.label
			BattleEvent.Type.DAMAGE_DEALT:
				_play_sfx(_sfx_hit)
				_spawn_vfx(ev.target_is_player, ev.color)
				spawn_combat_popup(ev.target_is_player, ev.label, ev.color, 14)
				await _animate_hit_feedback(ev.target_is_player)
			BattleEvent.Type.HEAL_APPLIED, BattleEvent.Type.MP_RESTORED, BattleEvent.Type.GUARD_RAISED:
				_play_sfx(_sfx_heal)
				_spawn_vfx(ev.target_is_player, ev.color)
				spawn_combat_popup(ev.target_is_player, ev.label, ev.color, 13)
				await get_tree().create_timer(0.28).timeout
			BattleEvent.Type.BATTLE_WON, BattleEvent.Type.BATTLE_LOST:
				_log_label.text = ev.label
		if _exiting or not is_inside_tree():
			return
		_refresh_ui()


func _animate_lunge(is_player: bool) -> void:
	if _exiting or not is_inside_tree():
		return
	var spr: Sprite2D = _hero_sprite if is_player else _enemy_sprite
	var shd: Sprite2D = _hero_shadow if is_player else _enemy_shadow
	var home: Vector2 = _hero_home if is_player else _enemy_home
	var delta_x: float = 54.0 if is_player else -54.0
	var tw: Tween = _track_tween(create_tween())
	tw.set_parallel(true)
	tw.tween_property(spr, "position", home + Vector2(delta_x, -6.0), 0.14).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "position:x", home.x + delta_x, 0.14).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "scale", Vector2(0.88, 0.88), 0.14).set_trans(Tween.TRANS_QUAD)
	tw.chain().set_parallel(true)
	tw.tween_property(spr, "position", home, 0.18).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "position:x", home.x, 0.18).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(shd, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD)
	await tw.finished


func _animate_hit_feedback(target_is_player: bool) -> void:
	if _exiting or not is_inside_tree():
		return
	var spr: Sprite2D = _hero_sprite if target_is_player else _enemy_sprite
	var mat := spr.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("flash_amount", 0.92)
	# 50ms crisp hitstop feel + micro camera shake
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
	tw.tween_property(_break_flash, "color:a", 0.0, 0.34).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_camera, "offset", Vector2(7.0, -4.0), 0.05)
	tw.chain().tween_property(_camera, "offset", Vector2(-6.0, 3.0), 0.05)
	tw.chain().tween_property(_camera, "offset", Vector2.ZERO, 0.08)
	await tw.finished


func _spawn_vfx(target_is_player: bool, col: Color) -> void:
	var pos: Vector2 = (_hero_home if target_is_player else _enemy_home) + Vector2(0.0, -22.0)
	_burst_vfx.position = pos
	_burst_vfx.color = col
	_burst_vfx.restart()
	_burst_vfx.emitting = true


func _allocate_popup_lane(target_is_player: bool) -> int:
	var list: Array[Label] = _hero_popups if target_is_player else _enemy_popups
	var used: Dictionary = {}
	var alive: Array[Label] = []
	for item in list:
		if is_instance_valid(item) and not item.is_queued_for_deletion():
			alive.append(item)
			used[int(item.get_meta("popup_lane", 0))] = true
	if target_is_player:
		_hero_popups = alive
	else:
		_enemy_popups = alive

	var lane: int = 0
	while used.has(lane):
		lane += 1
	return lane


func _cleanup_popup(lbl: Label, target_is_player: bool) -> void:
	var list: Array[Label] = _hero_popups if target_is_player else _enemy_popups
	list.erase(lbl)
	if is_instance_valid(lbl):
		lbl.queue_free()


func _track_tween(tw: Tween) -> Tween:
	_active_tweens.append(tw)
	tw.finished.connect(func() -> void: _active_tweens.erase(tw))
	return tw


func _play_sfx(player: AudioStreamPlayer) -> void:
	if player != null and player.stream != null and not GameState.is_muted:
		player.play()


func _refresh_ui() -> void:
	if _engine.hero_data == null or _engine.enemy_data == null:
		return

	var guard_tag: String = " [GUARD]" if _engine.hero_guarding else ""
	var boost_tag: String = " [BOOST]" if _engine.boost_armed else ""
	_hero_name_label.text = "%s%s%s" % [_engine.hero_data.display_name, guard_tag, boost_tag]
	_hero_bp_label.text = "[BP:%d/%d]" % [_engine.hero_bp, BattleEngine.MAX_BP]
	_hero_hp_bar.max_value = float(_engine.hero_data.max_hp)
	_hero_hp_bar.value = float(_engine.hero_hp)
	_hero_hp_text.text = "HP %d / %d" % [_engine.hero_hp, _engine.hero_data.max_hp]
	_hero_mp_bar.max_value = float(_engine.hero_data.max_mp)
	_hero_mp_bar.value = float(_engine.hero_mp)
	_hero_mp_text.text = "MP %d / %d" % [_engine.hero_mp, _engine.hero_data.max_mp]

	var enrage_tag: String = " [P2]" if _engine.enemy_enraged else ""
	_enemy_name_label.text = "%s%s" % [_engine.enemy_data.display_name, enrage_tag]
	if _engine.enemy_broken:
		_enemy_shield_label.text = "[BROKEN! 1.5x]"
		_enemy_shield_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.25, 1.0))
		_enemy_sprite.modulate = Color(1.0, 0.9, 0.65, 1.0)
	else:
		var weak_txt: String = _engine.enemy_data.format_weaknesses()
		_enemy_shield_label.text = "[S:%d] Wk:%s" % [_engine.enemy_shields, weak_txt]
		_enemy_shield_label.add_theme_color_override("font_color", Color(0.98, 0.86, 0.48, 1.0))
		_enemy_sprite.modulate = (
			Color(1.0, 0.78, 0.74, 1.0) if _engine.enemy_telegraphing else Color.WHITE
		)

	_enemy_hp_bar.max_value = float(_engine.enemy_data.max_hp)
	_enemy_hp_bar.value = float(_engine.enemy_hp)
	_enemy_hp_text.text = "HP %d / %d" % [_engine.enemy_hp, _engine.enemy_data.max_hp]

	_telegraph_banner.visible = _engine.enemy_telegraphing and not _engine.enemy_broken
	if _telegraph_banner.visible:
		var heavy_name: String = _engine.get_telegraph_skill_name()
		_telegraph_label.text = "! WARNING: %s incoming — Break or Aegis Guard !" % heavy_name

	var can_act: bool = (not _busy) and _engine.phase == BattleEngine.Phase.PLAYER_TURN
	if can_act:
		_turn_status_label.text = "> YOUR TURN"
		_turn_status_label.add_theme_color_override("font_color", Color(0.91, 0.776, 0.471, 1.0))
	elif _engine.phase == BattleEngine.Phase.VICTORY:
		_turn_status_label.text = "* VICTORY!"
		_turn_status_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36, 1.0))
	elif _engine.phase == BattleEngine.Phase.DEFEAT:
		_turn_status_label.text = "X DEFEATED"
		_turn_status_label.add_theme_color_override("font_color", Color(0.95, 0.42, 0.4, 1.0))
	else:
		_turn_status_label.text = "... RESOLVING"
		_turn_status_label.add_theme_color_override("font_color", Color(0.84, 0.74, 0.62, 0.92))

	_btn_strike.disabled = not can_act
	_btn_frost.visible = _engine.hero_data.skills.size() > 3
	if _btn_frost.visible:
		_btn_frost.disabled = not (can_act and _engine.can_use_skill(_engine.hero_data.skills[3]))
	_btn_skill.disabled = not (can_act and _engine.can_use_skill(_engine.hero_data.skills[1]))
	_btn_guard.disabled = not can_act
	_btn_tonic.disabled = not (can_act and _engine.can_use_tonic())
	_btn_tonic.text = "Tonic (x%d)" % _engine.tonic_count
	_btn_retreat.disabled = not (can_act and _encounter.can_retreat)

	_btn_boost.disabled = not (can_act and _engine.can_boost())
	_btn_boost.set_pressed_no_signal(_engine.boost_armed)
	_btn_boost.text = "[B] BOOST ON!" if _engine.boost_armed else "Boost +1BP [B]"
	if _engine.boost_armed:
		_btn_boost.add_theme_color_override("font_color", Color(1.0, 0.94, 0.52, 1.0))
		_btn_boost.add_theme_stylebox_override("normal", _boost_armed_style)
		_btn_boost.add_theme_stylebox_override("focus", _boost_armed_style)
	else:
		_btn_boost.remove_theme_color_override("font_color")
		_btn_boost.remove_theme_stylebox_override("normal")
		_btn_boost.remove_theme_stylebox_override("focus")
