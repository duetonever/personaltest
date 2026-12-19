class_name BattleVfxHelper
extends RefCounted

## Procedural pixel-art texture, localization, & StyleBox builders for BattleStage (WebGL 2 safe).

const SKILL_KEY_MAP: Dictionary = {
	"basic_strike": "SKILL_BASIC_STRIKE",
	"azure_slash": "SKILL_AZURE_SLASH",
	"guard_stance": "SKILL_GUARD_STANCE",
	"frost_lance": "SKILL_FROST_LANCE",
	"glacial_nova": "SKILL_GLACIAL_NOVA",
	"frost_barrier": "SKILL_FROST_BARRIER",
	"iron_cleave": "SKILL_IRON_CLEAVE",
	"tidal_surge": "SKILL_TIDAL_SURGE",
}

const SKILL_DESC_KEY_MAP: Dictionary = {
	"basic_strike": "SKILL_DESC_BASIC_STRIKE",
	"azure_slash": "SKILL_DESC_AZURE_SLASH",
	"guard_stance": "SKILL_DESC_GUARD_STANCE",
	"frost_lance": "SKILL_DESC_FROST_LANCE",
	"glacial_nova": "SKILL_DESC_GLACIAL_NOVA",
	"frost_barrier": "SKILL_DESC_FROST_BARRIER",
}


static func short_skill_label(skill: SkillData) -> String:
	if SKILL_KEY_MAP.has(skill.id):
		return TranslationServer.translate(str(SKILL_KEY_MAP[skill.id]))
	return "%s %dM" % [skill.display_name.left(6), skill.mp_cost] if skill.mp_cost > 0 else skill.display_name.left(9)


static func skill_description(skill: SkillData) -> String:
	if SKILL_DESC_KEY_MAP.has(skill.id):
		return TranslationServer.translate(str(SKILL_DESC_KEY_MAP[skill.id]))
	return skill.description


static func localize_skill_name(raw_name: String) -> String:
	if raw_name == "Ironhorn Cleave":
		return TranslationServer.translate("SKILL_IRON_CLEAVE")
	if raw_name == "Tidal Surge":
		return TranslationServer.translate("SKILL_TIDAL_SURGE")
	return raw_name


static func create_ellipse_texture(width: int, height: int, col: Color, hollow: bool) -> ImageTexture:
	var img: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	var rx: float = float(width) * 0.5
	var ry: float = float(height) * 0.5
	for y in range(height):
		for x in range(width):
			var dx: float = (float(x) + 0.5 - rx) / rx
			var dy: float = (float(y) + 0.5 - ry) / ry
			var d: float = dx * dx + dy * dy
			if hollow:
				img.set_pixel(x, y, col if (d >= 0.62 and d <= 1.0) else Color(0.0, 0.0, 0.0, 0.0))
			elif d <= 0.62:
				img.set_pixel(x, y, col)
			elif d <= 1.0:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * 0.5))
			else:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	return ImageTexture.create_from_image(img)


static func create_boost_armed_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.42, 0.28, 0.09, 0.98)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(1.0, 0.87, 0.4, 1.0)
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_right = 2
	sb.corner_radius_bottom_left = 2
	sb.anti_aliasing = false
	sb.content_margin_left = 6.0
	sb.content_margin_top = 3.0
	sb.content_margin_right = 6.0
	sb.content_margin_bottom = 3.0
	return sb


static func short_unit_name(full_name: String) -> String:
	if full_name == "Aria":
		return TranslationServer.translate("CHAR_ARIA")
	if full_name == "Kael":
		return TranslationServer.translate("CHAR_KAEL")
	if full_name.begins_with("Ironhorn"):
		return TranslationServer.translate("CHAR_IRONHORN_SHORT")
	if full_name.begins_with("Cascade"):
		return TranslationServer.translate("CHAR_CASCADE_WARDEN_SHORT")
	if full_name.begins_with("Thorn Imp"):
		var suffix: String = full_name.substr("Thorn Imp".length())
		return TranslationServer.translate("CHAR_THORN_IMP_SHORT") + suffix
	return full_name


static func refresh_enemy_roster(
	engine: BattleEngine,
	enemy_roster: VBoxContainer,
	enemy_sprites: Array[Sprite2D],
	enemy_shadows: Array[Sprite2D],
	target_reticle: Label,
	telegraph_banner: PanelContainer,
	telegraph_label: Label
) -> void:
	var target_e: BattleCombatant = engine.get_target_enemy()
	target_reticle.visible = target_e != null and target_e.is_alive() and engine.phase == BattleEngine.Phase.PLAYER_TURN
	for i in range(3):
		var row: HBoxContainer = enemy_roster.get_node("EnemyRow%d" % i) as HBoxContainer
		row.visible = i < engine.enemies.size()
		if not row.visible:
			continue
		var e: BattleCombatant = engine.enemies[i]
		enemy_sprites[i].visible = e.is_alive()
		enemy_shadows[i].visible = e.is_alive()
		if e.is_alive():
			enemy_sprites[i].modulate = (
				Color(1.0, 0.9, 0.65, 1.0) if e.broken
				else (Color(1.0, 0.78, 0.74, 1.0) if e.telegraphing else Color.WHITE)
			)
		var name_lbl: Label = row.get_node("Name%d" % i) as Label
		var hp_bar: ProgressBar = row.get_node("HpBar%d" % i) as ProgressBar
		var hp_txt: Label = hp_bar.get_node("HpText%d" % i) as Label
		var sh_lbl: Label = row.get_node("Shield%d" % i) as Label
		var is_sel: bool = (i == engine.target_enemy_idx and e.is_alive())
		name_lbl.text = "%s%s%s" % ["> " if is_sel else "  ", short_unit_name(e.display_name), "!" if e.enraged else ""]
		name_lbl.add_theme_color_override(
			"font_color",
			Color(1.0, 0.88, 0.42, 1.0) if is_sel else Color(0.95, 0.78, 0.72, 1.0 if e.is_alive() else 0.45)
		)
		hp_bar.max_value = float(e.data.max_hp)
		hp_bar.value = float(e.hp)
		hp_txt.text = "%d/%d" % [e.hp, e.data.max_hp]
		if not e.is_alive():
			sh_lbl.text = TranslationServer.translate("BATTLE_KO")
			sh_lbl.add_theme_color_override("font_color", Color(0.6, 0.55, 0.58, 0.7))
		elif e.broken:
			sh_lbl.text = TranslationServer.translate("BATTLE_BRK")
			sh_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.25, 1.0))
		else:
			sh_lbl.text = "[S:%d] %s" % [e.shields, e.data.format_weaknesses()]
			sh_lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.48, 1.0))

	telegraph_banner.visible = engine.get_telegraphing_enemy() != null
	if telegraph_banner.visible:
		var sk_name: String = localize_skill_name(engine.get_telegraph_skill_name())
		telegraph_label.text = TranslationServer.translate("BATTLE_TELEGRAPH") % sk_name


static func refresh_party_cards(
	engine: BattleEngine,
	party_box: VBoxContainer,
	hero_sprites: Array[Sprite2D],
	active_ring: Sprite2D,
	hero_homes: Array[Vector2]
) -> void:
	var active_h: BattleCombatant = engine.get_active_hero()
	active_ring.visible = active_h != null and active_h.is_alive() and engine.phase == BattleEngine.Phase.PLAYER_TURN
	if active_ring.visible:
		active_ring.position = hero_homes[clampi(active_h.slot_index, 0, hero_homes.size() - 1)]
	for i in range(2):
		var card: VBoxContainer = party_box.get_node("HeroCard%d" % i) as VBoxContainer
		card.visible = i < engine.heroes.size()
		if not card.visible:
			continue
		var h: BattleCombatant = engine.heroes[i]
		hero_sprites[i].modulate = Color(0.45, 0.42, 0.48, 0.55) if not h.is_alive() else Color.WHITE
		var name_lbl: Label = card.get_node("Header%d/Name%d" % [i, i]) as Label
		var bp_lbl: Label = card.get_node("Header%d/Bp%d" % [i, i]) as Label
		var hp_bar: ProgressBar = card.get_node("Bars%d/HpBar%d" % [i, i]) as ProgressBar
		var hp_txt: Label = hp_bar.get_node("HpText%d" % i) as Label
		var mp_bar: ProgressBar = card.get_node("Bars%d/MpBar%d" % [i, i]) as ProgressBar
		var mp_txt: Label = mp_bar.get_node("MpText%d" % i) as Label
		var is_act: bool = (i == engine.active_hero_idx and engine.phase == BattleEngine.Phase.PLAYER_TURN)
		name_lbl.text = "%s%s%s" % [
			"> " if is_act else "  ", short_unit_name(h.display_name), " [G]" if h.guarding else ""
		]
		name_lbl.add_theme_color_override(
			"font_color",
			Color(1.0, 0.92, 0.5, 1.0) if is_act else Color(0.957, 0.922, 0.839, 1.0 if h.is_alive() else 0.5)
		)
		bp_lbl.text = "[BP:%d/%d]" % [h.bp, BattleEngine.MAX_BP]
		hp_bar.max_value = float(h.data.max_hp)
		hp_bar.value = float(h.hp)
		hp_txt.text = "%d/%d" % [h.hp, h.data.max_hp]
		mp_bar.max_value = float(h.get_max_mp())
		mp_bar.value = float(h.mp)
		mp_txt.text = "%d/%d" % [h.mp, h.get_max_mp()]


static func refresh_command_bar(
	engine: BattleEngine,
	encounter: EncounterData,
	busy: bool,
	turn_status_label: Label,
	skill_buttons: Array[Button],
	cmd_buttons: Array[Button],
	boost_armed_style: StyleBoxFlat
) -> void:
	var active_h: BattleCombatant = engine.get_active_hero()
	var can_act: bool = (not busy) and engine.phase == BattleEngine.Phase.PLAYER_TURN and active_h != null
	if can_act:
		var hero_lbl: String = short_unit_name(active_h.display_name)
		var fmt_name: String = hero_lbl if GameState.is_zh() else hero_lbl.to_upper()
		turn_status_label.text = TranslationServer.translate("BATTLE_YOUR_TURN") % fmt_name
		turn_status_label.add_theme_color_override("font_color", Color(0.91, 0.776, 0.471, 1.0))
	elif engine.phase == BattleEngine.Phase.VICTORY:
		var reward: int = encounter.gold_reward if encounter != null else 80
		turn_status_label.text = TranslationServer.translate("BATTLE_VICTORY_BANNER") % reward
		turn_status_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.36, 1.0))
	elif engine.phase == BattleEngine.Phase.DEFEAT:
		turn_status_label.text = TranslationServer.translate("BATTLE_DEFEAT_BANNER")
		turn_status_label.add_theme_color_override("font_color", Color(0.95, 0.42, 0.4, 1.0))
	else:
		turn_status_label.text = TranslationServer.translate("BATTLE_RESOLVING")
		turn_status_label.add_theme_color_override("font_color", Color(0.84, 0.74, 0.62, 0.92))

	for i in range(skill_buttons.size()):
		var btn: Button = skill_buttons[i]
		if active_h != null and i < active_h.data.skills.size():
			var sk: SkillData = active_h.data.skills[i]
			btn.visible = true
			btn.text = short_skill_label(sk)
			btn.tooltip_text = skill_description(sk)
			btn.disabled = not (can_act and engine.can_use_skill(sk))
		else:
			btn.visible = false

	var btn_target: Button = cmd_buttons[0]
	var btn_boost: Button = cmd_buttons[1]
	var btn_tonic: Button = cmd_buttons[2]
	var btn_retreat: Button = cmd_buttons[3]
	btn_target.disabled = not (can_act and engine.enemies.size() > 1)
	btn_target.text = TranslationServer.translate("BATTLE_BTN_TARGET")
	btn_tonic.disabled = not (can_act and engine.can_use_tonic())
	btn_tonic.text = TranslationServer.translate("HUD_TONIC_FMT") % engine.tonic_count
	btn_retreat.disabled = not (can_act and encounter != null and encounter.can_retreat)
	btn_retreat.text = TranslationServer.translate("BATTLE_BTN_RETREAT")
	btn_boost.disabled = not (can_act and engine.can_boost())
	btn_boost.set_pressed_no_signal(engine.boost_armed)
	btn_boost.text = TranslationServer.translate("BATTLE_BTN_BOOST_ON" if engine.boost_armed else "BATTLE_BTN_BOOST")
	if engine.boost_armed:
		btn_boost.add_theme_color_override("font_color", Color(1.0, 0.94, 0.52, 1.0))
		btn_boost.add_theme_stylebox_override("normal", boost_armed_style)
		btn_boost.add_theme_stylebox_override("focus", boost_armed_style)
	else:
		btn_boost.remove_theme_color_override("font_color")
		btn_boost.remove_theme_stylebox_override("normal")
		btn_boost.remove_theme_stylebox_override("focus")
