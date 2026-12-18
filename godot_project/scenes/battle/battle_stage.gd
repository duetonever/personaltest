class_name BattleStage
extends Node2D

## Turn-based Battle Presentation Stage subscribing to pure BattleEngine events.
## Uses WebGL2-safe Tween lunges, CPUParticles2D, 50ms hitstop, hit-flash shader, and camera shake.

var _encounter: EncounterData
var _engine := BattleEngine.new()
var _busy: bool = false
var _hero_home: Vector2 = Vector2(182.0, 246.0)
var _enemy_home: Vector2 = Vector2(458.0, 240.0)
var _idle_frame: int = 0
var _idle_timer: float = 0.0

@onready var _backdrop: Sprite2D = $Backdrop as Sprite2D
@onready var _hero_sprite: Sprite2D = $Arena/HeroSprite as Sprite2D
@onready var _enemy_sprite: Sprite2D = $Arena/EnemySprite as Sprite2D
@onready var _burst_vfx: CPUParticles2D = $Arena/BurstVFX as CPUParticles2D
@onready var _camera: Camera2D = $BattleCamera as Camera2D
@onready var _popups: Node2D = $Arena/Popups as Node2D
@onready var _log_label: Label = $BattleUI/TopBanner/LogLabel as Label
@onready var _hero_stats: Label = $BattleUI/BottomBar/HBox/HeroStatsBox/HeroStatsLabel as Label
@onready var _enemy_stats: Label = $BattleUI/TopBanner/EnemyStatsLabel as Label
@onready var _btn_strike: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnStrike as Button
@onready var _btn_skill: Button = $BattleUI/BottomBar/HBox/Commands/Row1/BtnSkill as Button
@onready var _btn_guard: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnGuard as Button
@onready var _btn_tonic: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnTonic as Button
@onready var _btn_retreat: Button = $BattleUI/BottomBar/HBox/Commands/Row2/BtnRetreat as Button
@onready var _sfx_hit: AudioStreamPlayer = $SfxHit as AudioStreamPlayer
@onready var _sfx_heal: AudioStreamPlayer = $SfxHeal as AudioStreamPlayer


func setup_encounter(encounter: EncounterData) -> void:
	_encounter = encounter


func _ready() -> void:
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
	_wire_buttons()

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


func _process(delta: float) -> void:
	_idle_timer += delta
	if _idle_timer >= 0.16:
		_idle_timer -= 0.16
		_idle_frame = (_idle_frame + 1) % 8
		# Row 2 = East (hero faces right), Row 6 = West (boss faces left)
		_hero_sprite.region_rect = Rect2(_idle_frame * 64, 2 * 64, 64, 64)
		_enemy_sprite.region_rect = Rect2(_idle_frame * 64, 6 * 64, 64, 64)


func _wire_buttons() -> void:
	_btn_strike.pressed.connect(_on_skill_pressed.bind(0))
	_btn_skill.pressed.connect(_on_skill_pressed.bind(1))
	_btn_guard.pressed.connect(_on_skill_pressed.bind(2))
	_btn_tonic.pressed.connect(_on_tonic_pressed)
	_btn_retreat.pressed.connect(_on_retreat_pressed)


func _on_skill_pressed(skill_idx: int) -> void:
	if _busy or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	if skill_idx >= _engine.hero_data.skills.size():
		return
	var skill: SkillData = _engine.hero_data.skills[skill_idx]
	_run_player_sequence(_engine.execute_player_skill(skill))


func _on_tonic_pressed() -> void:
	if _busy or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	_run_player_sequence(_engine.execute_player_tonic())


func _on_retreat_pressed() -> void:
	if _busy or _engine.phase != BattleEngine.Phase.PLAYER_TURN:
		return
	_run_player_sequence(_engine.execute_player_retreat(_encounter.can_retreat))


func _run_player_sequence(events: Array[BattleEvent]) -> void:
	_busy = true
	_refresh_ui()
	await _play_events(events)

	if _engine.phase == BattleEngine.Phase.ENEMY_TURN:
		await get_tree().create_timer(0.35).timeout
		var enemy_events: Array[BattleEvent] = _engine.execute_enemy_turn()
		await _play_events(enemy_events)

	if _engine.phase == BattleEngine.Phase.VICTORY:
		await get_tree().create_timer(1.1).timeout
		GameState.apply_battle_result(_engine.hero_hp, _engine.hero_mp, _engine.tonic_count, true)
		EventBus.battle_finished.emit(true, false)
	elif _engine.phase == BattleEngine.Phase.DEFEAT:
		await get_tree().create_timer(1.2).timeout
		GameState.apply_battle_result(1, _engine.hero_mp, _engine.tonic_count, false)
		GameState.heal_party()
		EventBus.battle_finished.emit(false, false)
	elif _engine.phase == BattleEngine.Phase.RETREATED:
		await get_tree().create_timer(0.6).timeout
		GameState.apply_battle_result(_engine.hero_hp, _engine.hero_mp, _engine.tonic_count, false)
		EventBus.battle_finished.emit(false, true)
	else:
		_busy = false
		_refresh_ui()


func _play_events(events: Array[BattleEvent]) -> void:
	for ev in events:
		match ev.type:
			BattleEvent.Type.TURN_STARTED, BattleEvent.Type.ACTION_REJECTED, BattleEvent.Type.BATTLE_RETREATED:
				_log_label.text = ev.label
			BattleEvent.Type.ACTION_USED:
				_log_label.text = ev.label
				if ev.actor_is_player != ev.target_is_player:
					await _animate_lunge(ev.actor_is_player)
			BattleEvent.Type.DAMAGE_DEALT:
				_play_sfx(_sfx_hit)
				_spawn_vfx(ev.target_is_player, ev.color)
				_spawn_popup(ev.target_is_player, ev.label, ev.color)
				await _animate_hit_feedback(ev.target_is_player)
			BattleEvent.Type.HEAL_APPLIED, BattleEvent.Type.MP_RESTORED, BattleEvent.Type.GUARD_RAISED:
				_play_sfx(_sfx_heal)
				_spawn_vfx(ev.target_is_player, ev.color)
				_spawn_popup(ev.target_is_player, ev.label, ev.color)
				await get_tree().create_timer(0.28).timeout
			BattleEvent.Type.BATTLE_WON, BattleEvent.Type.BATTLE_LOST:
				_log_label.text = ev.label
		_refresh_ui()


func _animate_lunge(is_player: bool) -> void:
	var spr: Sprite2D = _hero_sprite if is_player else _enemy_sprite
	var home: Vector2 = _hero_home if is_player else _enemy_home
	var delta_x: float = 54.0 if is_player else -54.0
	var tw: Tween = create_tween()
	tw.tween_property(spr, "position", home + Vector2(delta_x, -6.0), 0.14).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(spr, "position", home, 0.18).set_trans(Tween.TRANS_QUAD)
	await tw.finished


func _animate_hit_feedback(target_is_player: bool) -> void:
	var spr: Sprite2D = _hero_sprite if target_is_player else _enemy_sprite
	var mat := spr.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("flash_amount", 0.92)
	# 50ms crisp hitstop feel + micro camera shake
	var shake_tw: Tween = create_tween()
	shake_tw.tween_property(_camera, "offset", Vector2(4.0, -2.0), 0.04)
	shake_tw.tween_property(_camera, "offset", Vector2(-3.0, 2.0), 0.04)
	shake_tw.tween_property(_camera, "offset", Vector2.ZERO, 0.05)
	await get_tree().create_timer(0.06).timeout
	if mat != null:
		mat.set_shader_parameter("flash_amount", 0.0)
	await shake_tw.finished


func _spawn_vfx(target_is_player: bool, col: Color) -> void:
	var pos: Vector2 = (_hero_home if target_is_player else _enemy_home) + Vector2(0.0, -22.0)
	_burst_vfx.position = pos
	_burst_vfx.color = col
	_burst_vfx.restart()
	_burst_vfx.emitting = true


func _spawn_popup(target_is_player: bool, text: String, col: Color) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0.1, 0.07, 0.12, 1.0))
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.add_theme_font_size_override("font_size", 14)
	var base: Vector2 = (_hero_home if target_is_player else _enemy_home) + Vector2(-18.0, -64.0)
	lbl.position = base
	_popups.add_child(lbl)
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", base.y - 26.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.65).set_delay(0.2)
	tw.finished.connect(lbl.queue_free)


func _play_sfx(player: AudioStreamPlayer) -> void:
	if player != null and player.stream != null and not GameState.is_muted:
		player.play()


func _refresh_ui() -> void:
	if _engine.hero_data == null or _engine.enemy_data == null:
		return
	var guard_tag: String = " [GUARD]" if _engine.hero_guarding else ""
	_hero_stats.text = (
		"%s%s\nHP: %d / %d\nMP: %d / %d"
		% [
			_engine.hero_data.display_name,
			guard_tag,
			_engine.hero_hp,
			_engine.hero_data.max_hp,
			_engine.hero_mp,
			_engine.hero_data.max_mp,
		]
	)
	_enemy_stats.text = "%s  HP %d / %d" % [
		_engine.enemy_data.display_name,
		_engine.enemy_hp,
		_engine.enemy_data.max_hp,
	]
	var can_act: bool = (not _busy) and _engine.phase == BattleEngine.Phase.PLAYER_TURN
	_btn_strike.disabled = not can_act
	_btn_skill.disabled = not (can_act and _engine.can_use_skill(_engine.hero_data.skills[1]))
	_btn_guard.disabled = not can_act
	_btn_tonic.disabled = not (can_act and _engine.can_use_tonic())
	_btn_tonic.text = "Maple Tonic (x%d)" % _engine.tonic_count
	_btn_retreat.disabled = not (can_act and _encounter.can_retreat)
