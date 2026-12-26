extends RefCounted
## 细胞阵地 —— 战斗 HUD 视图（顶栏 / 建造栏 / 战斗反馈 / 塔与敌人头像）。
const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")
const STATE_IDLE_PULSE_STEP := 0.066    # ~15Hz：选中卡片呼吸光
const SKILL_COOLDOWN_REDRAW_STEP := 0.1 # v23：技能冷却/激活期 HUD 重绘降频到 ~10Hz

var u  # host UI (scripts/ui.gd Node2D)
var _ui_dirty_sig: String = ""
var _ui_pulse_acc: float = 0.0
var _grad_pill_mesh: ArrayMesh = null

func _init(host = null) -> void:
	u = host

## v6：缺金手感反馈 —— 对应按钮抖动 + 红边高光 + 差额漂浮提示。
## target_id: card_N / branch_N / upgrade；anchor_pos 为零向量时取对应按钮上方居中。
func notify_insufficient_gold(target_id: String, missing_gold: int, anchor_pos: Vector2 = Vector2.ZERO) -> void:
	var txt: String = "还差 %d 金" % maxi(1, missing_gold)
	var pos: Vector2 = anchor_pos
	if pos == Vector2.ZERO:
		pos = _gold_toast_anchor(target_id)
	# 钳制在屏幕可视区内（按提示胶囊半宽 + 边距）
	var half_w: float = (u._text_w(txt, 12) + 24.0) * 0.5
	pos.x = clampf(pos.x, 8.0 + half_w, Data.VIEW_SIZE.x - 8.0 - half_w)
	pos.y = clampf(pos.y, 30.0, Data.VIEW_SIZE.y - 12.0)
	u._shake_id = target_id
	u._shake_t = u.SHAKE_DUR
	u._toast_text = txt
	u._toast_t = u.TOAST_DUR
	u._toast_pos = pos


## 缺金提示默认锚点：对应按钮上方居中
func _gold_toast_anchor(target_id: String) -> Vector2:
	if target_id.begins_with("card_"):
		var ci: int = int(target_id.substr(5))
		if ci >= 0 and ci < Data.TOWER_ORDER.size():
			var cr: Rect2 = u.card_rect(ci)
			return Vector2(cr.position.x + cr.size.x * 0.5, cr.position.y - 6.0)
	if target_id == "upgrade":
		var ur: Rect2 = u.selected_upgrade_rect()
		return Vector2(ur.position.x + ur.size.x * 0.5, ur.position.y - 4.0)
	if target_id.begins_with("branch_"):
		var bi: int = int(target_id.substr(7))
		var br: Rect2 = u.selected_branch_rect(bi)
		return Vector2(br.position.x + br.size.x * 0.5, br.position.y - 4.0)
	if target_id == "target_mode":
		var tr: Rect2 = u.selected_target_rect()
		return Vector2(tr.position.x + tr.size.x * 0.5, tr.position.y - 4.0)
	return Vector2(Data.VIEW_SIZE.x * 0.5, Data.FIELD_TOP + 34.0)


## 顶栏 36×36 图标按钮的 Tooltip 文案（非图标按钮返回空）
func top_icon_tooltip_text(btn_id: String) -> String:
	if u.game == null:
		return ""
	match btn_id:
		"speed":
			return "倍速 ×%d [F]" % int(round(float(u.game.speed)))
		"pause":
			return "继续战斗 [P]" if bool(u.game.paused) else "战术暂停 [P]（可自由布阵）"
		"damage_drawer_toggle":
			return "收起伤害榜 [D]" if u.damage_drawer_open else "实时伤害榜 [D]"
		"mute":
			return "取消静音 [M]" if u.muted else "静音 [M]"
		"menu_btn":
			return "菜单 / 设置 [Esc]"
		_:
			return ""


## 顶栏图标 Tooltip 矩形（按钮正下方，右边缘钳制 <= 1144；无文案返回空矩形）
func top_icon_tooltip_rect(btn_id: String) -> Rect2:
	var txt: String = top_icon_tooltip_text(btn_id)
	if txt == "":
		return Rect2()
	var btn: Rect2 = Rect2()
	match btn_id:
		"speed":
			btn = u.speed_rect()
		"pause":
			btn = u.pause_rect()
		"damage_drawer_toggle":
			btn = u.damage_drawer_toggle_rect()
		"mute":
			btn = u.mute_rect()
		"menu_btn":
			btn = u.menu_button_rect()
		_:
			return Rect2()
	var fs: int = 11
	var w: float = u._text_w(txt, fs) + 22.0
	var h: float = 26.0
	var x: float = clampf(btn.position.x + btn.size.x * 0.5 - w * 0.5, 8.0, 1144.0 - w)
	var y: float = maxf(btn.end.y + 6.0, Data.TOP_BAR_HEIGHT + 2.0)
	return Rect2(x, y, w, h)


# ── v7：免疫手册公开 API 与几何 ─────────────────────────

func _ui_needs_redraw(delta: float, state: String) -> bool:
	# v23：菜单 / 结算态空闲时停掉逐帧空转重绘（仅交互、面板入场动画或数据签名变化时重绘）
	if state != "fighting" and state != "ready":
		return _ui_needs_redraw_idle(state)
	if bool(u.game.paused) or u.codex_open or u._overlay_view._tutorial_visible_for_state():
		_ui_dirty_sig = ""
		return true
	if u._press_t > 0.0 or u._shake_t > 0.0 or u._toast_t > 0.0 or u._gold_pop_t > 0.0 or u._hp_flash_t > 0.0 or u._boss_warn_t > 0.0 or u._combo_alpha > 0.001 or u._sell_confirm_t > 0.0:
		_ui_dirty_sig = ""
		return true
	if not u._hovered_enemy.is_empty():
		_ui_dirty_sig = ""
		return true
	if not u.selected_tower.is_empty():
		var st_t: float = float(u._panel_anim_t.get("selected", UI.DUR_PANEL))
		if st_t < UI.DUR_PANEL:
			_ui_dirty_sig = ""
			return true
	var sel_id: int = int(u.selected_tower.get("id", -1)) if (u.selected_tower is Dictionary and not u.selected_tower.is_empty()) else -1
	var sel_lvl: int = int(u.selected_tower.get("level", 0)) if sel_id >= 0 else 0
	var sel_dmg: int = int(u.selected_tower.get("damage_dealt", 0.0)) if sel_id >= 0 else 0
	var rem: int = u.game.enemy_count_remaining() if u.game.has_method("enemy_count_remaining") else u.game.enemies.size()
	# v23：技能冷却/激活期间不再每帧 60Hz 重绘，改为把状态纳入签名 + ~10Hz 降频刷新倒计时与进度条
	var skill_sig: String = ""
	var skill_busy: bool = false
	for skey in Data.SKILL_ORDER:
		var sst: Dictionary = u._menu_view._skill_state(str(skey))
		var cd: float = maxf(0.0, float(sst.get("cooldown", 0.0)))
		var active: bool = bool(sst.get("active", false))
		if cd > 0.0 or active:
			skill_busy = true
		skill_sig += "%s:%d:%d:%d,%s," % [
			str(skey), 1 if bool(sst.get("can_cast", false)) else 0,
			1 if active else 0, int(ceil(cd)), "a" if active else ""
		]
	var sig: String = "%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%s|%.1f|%s|%s" % [
		state, int(u.game.gold), int(u.game.health), int(u.game.wave), int(u.game.score), rem,
		u.selected_build_type, sel_id, sel_lvl, sel_dmg, u._hover_id, float(u.game.speed), str(u.muted), skill_sig
	]
	if sig != _ui_dirty_sig:
		_ui_dirty_sig = sig
		_ui_pulse_acc = 0.0
		return true
	# 画面状态未变：普通 ~15Hz 呼吸光；技能冷却/激活期降频到 ~10Hz
	_ui_pulse_acc += delta
	var step: float = SKILL_COOLDOWN_REDRAW_STEP if skill_busy else STATE_IDLE_PULSE_STEP
	if _ui_pulse_acc >= step - 0.000001:
		_ui_pulse_acc = 0.0
		return true
	return false


## v23：菜单 / 结算态空闲停转判定 —— 仅反馈/面板动画进行中或可见状态签名变化才返回 true。
func _ui_needs_redraw_idle(state: String) -> bool:
	var anim_running: bool = (
		u._press_t > 0.0 or u._shake_t > 0.0 or u._toast_t > 0.0 or
		u._gold_pop_t > 0.0 or u._hp_flash_t > 0.0 or u._boss_warn_t > 0.0 or
		u._combo_alpha > 0.001 or u._sell_confirm_t > 0.0
	)
	if not anim_running:
		if state == "menu":
			if u.menu_prep_open and float(u._panel_anim_t.get("prep", UI.DUR_PANEL)) < UI.DUR_PANEL:
				anim_running = true
		elif state == "won" or state == "lost":
			if float(u._panel_anim_t.get("result", UI.DUR_PANEL)) < UI.DUR_PANEL:
				anim_running = true
		if u._overlay_view._tutorial_visible_for_state() and float(u._panel_anim_t.get("tutorial", UI.DUR_PANEL)) < UI.DUR_PANEL:
			anim_running = true
	if anim_running:
		_ui_dirty_sig = ""
		return true
	var sig: String = _idle_ui_sig(state)
	if sig != _ui_dirty_sig:
		_ui_dirty_sig = sig
		return true
	return false


## v23：菜单 / 结算态可见状态签名（不含 _time 环境脉冲，静止时保持完全不变）。
func _idle_ui_sig(state: String) -> String:
	var tut_visible: bool = u._overlay_view._tutorial_visible_for_state()
	var parts: Array = [
		"idle", state, str(u._hover_id), str(u.menu_prep_open),
		"1" if u.codex_open else "0", str(u.codex_tab),
		"1" if tut_visible else "0", str(u.tutorial_step),
		str(u.damage_number_mode),
	]
	if state == "menu":
		parts.append(str(u._menu_view._current_map_index()))
		parts.append(str(u._menu_view._current_difficulty_index()))
		parts.append(u._menu_view._current_mode())
		var has_save: bool = u._menu_view._has_run_autosave()
		parts.append("save" if has_save else "-")
		if has_save and u.game.has_method("get_run_autosave_summary"):
			var sm = u.game.get_run_autosave_summary()
			if sm is Dictionary:
				parts.append("%d:%d:%d:%s" % [int(sm.get("wave", 0)), int(sm.get("health", 0)), int(sm.get("gold", 0)), str(sm.get("map_name", ""))])
	else:
		parts.append(str(u.result_tab))
		parts.append(str(u._menu_view._game_get("result", {})))
		parts.append(str(u._menu_view._game_get("stats", {})))
		parts.append("%s:%s:%s:%s:%s" % [
			str(u._menu_view._game_get("score", 0)),
			str(u._menu_view._game_get("rating_stars", 0)),
			str(u._menu_view._game_get("rating_grade", "")),
			str(u._menu_view._game_get("wave", 0)),
			str(u._menu_view._game_get("health", 0)),
		])
		parts.append(str(u._menu_view._current_map_index()))
		parts.append(str(u._menu_view._current_difficulty_index()))
		parts.append(u._menu_view._current_mode())
	return "|".join(parts)


## v6：监测金币/器官血量变化触发顶栏弹跳/红闪，并推进连击胶囊淡入淡出
func _sync_hud_feedback(delta: float) -> void:
	var g: int = int(u.game.gold)
	var h: int = int(u.game.health)
	if u._gold_baseline < 0 or u._hp_baseline < 0:
		# 首次同步 / 重开 / 返回标题后只记录基线，不触发闪动
		u._gold_baseline = g
		u._hp_baseline = h
	else:
		if g > u._gold_baseline:
			u._gold_pop_t = u.GOLD_POP_DUR
		if h < u._hp_baseline:
			u._hp_flash_t = u.HP_FLASH_DUR
		u._gold_baseline = g
		u._hp_baseline = h
	var state: String = str(u.game.state)
	var in_battle: bool = state == "ready" or state == "fighting"
	var combo_now: int = int(u._menu_view._game_get("combo", 0))
	if in_battle and not bool(u.game.paused) and combo_now >= 3:
		u._combo_display = combo_now
		u._combo_alpha = minf(1.0, u._combo_alpha + delta / u.COMBO_FADE_IN)
	else:
		u._combo_alpha = maxf(0.0, u._combo_alpha - delta / u.COMBO_FADE_OUT)
		if u._combo_alpha <= 0.0:
			u._combo_display = 0


## 当前活跃面板：详情面板 / 暂停 / 结算 / 引导
func _panel_active_flags() -> Dictionary:
	var state: String = str(u._menu_view._game_get("state", ""))
	var paused: bool = bool(u._menu_view._game_get("paused", false))
	return {
		"selected": (state == "ready" or state == "fighting") and not u.pause_menu_open and not u.selected_tower.is_empty(),
		"pause": u.pause_menu_open,
		"result": state == "won" or state == "lost",
		"tutorial": u._overlay_view._tutorial_visible_for_state(),
		"prep": u.menu_prep_open and state == "menu",
	}


## 面板出现/关闭只触发一次 panel_open/panel_close，并推进 160ms 淡入/上滑计时
func _update_panel_transitions(delta: float) -> void:
	var flags: Dictionary = _panel_active_flags()
	var any_closed: bool = false
	var any_opened: bool = false
	for key in ["selected", "pause", "result", "tutorial"]:
		var now_on: bool = bool(flags.get(key, false))
		var was_on: bool = bool(u._panel_flags.get(key, false))
		if now_on:
			if not was_on:
				u._panel_anim_t[key] = 0.0
				if key == "result":
					u.result_tab = "waves"
				any_opened = true
			else:
				u._panel_anim_t[key] = minf(UI.DUR_PANEL, float(u._panel_anim_t.get(key, 0.0)) + delta)
		else:
			if was_on:
				any_closed = true
			u._panel_anim_t[key] = 0.0
		u._panel_flags[key] = now_on
	if any_closed:
		u._sfx("panel_close")
	if any_opened:
		u._sfx("panel_open")
	# v15：备战弹窗入场滑入计时（开关音效由 open_menu_prep / close_menu_prep 自行发出，避免重复）
	if bool(flags.get("prep", false)):
		u._panel_anim_t["prep"] = minf(UI.DUR_PANEL, float(u._panel_anim_t.get("prep", 0.0)) + delta)
	else:
		u._panel_anim_t["prep"] = 0.0


func _anim_elapsed(key: String) -> float:
	return clampf(float(u._panel_anim_t.get(key, 0.0)), 0.0, UI.DUR_PANEL)


func _anim_alpha(key: String) -> float:
	return UI.appear_alpha(_anim_elapsed(key))


func _anim_slide(key: String) -> float:
	return UI.appear_slide(_anim_elapsed(key))


## v8：病原体头像（免疫手册图鉴用）——深蓝玻璃圆底 + 主题色荧光外晕 + 3D 透明精灵；
## 缺图 / 无缓存环境平滑回退为原程序化彩色徽章。
func _draw_enemy_avatar(center: Vector2, radius: float, kind: String, tint_col: Color = Color(0, 0, 0, 0)) -> void:
	var def: Dictionary = Data.ENEMIES.get(kind, {})
	var col: Color = tint_col if tint_col.a > 0.0 else def.get("color", Data.PALETTE["accent"])
	var acc: Color = def.get("accent", col)
	var r: float = maxf(radius, 4.0)
	# 底层：柔和深色圆形玻璃托底 + 主题色荧光外晕环
	u.draw_circle(center, r * 1.36, u._a(col, 0.09))
	u.draw_circle(center, r * 1.19, u._a(col, 0.17))
	u.draw_circle(center, r * 1.05, Color(0.022, 0.038, 0.100, 0.92 * u._cur_alpha))
	u.draw_circle(center + Vector2(-r * 0.20, -r * 0.28), r * 0.62, Color(0.50, 0.78, 1.0, 0.06 * u._cur_alpha))
	var tex: Texture2D = UI.enemy_art(kind)
	if tex != null:
		var s: float = r * 2.15
		var trect := Rect2(center.x - s * 0.5, center.y - s * 0.5, s, s)
		u.draw_texture_rect(tex, trect, false, Color(1.07, 1.07, 1.11, u._cur_alpha))
		# 圆框描边清晰，避免透明精灵边缘融入深底
		u.draw_arc(center, r * 1.03, 0.0, TAU, 32, u._a(col, 0.82), 1.5, true)
		u.draw_arc(center, r * 1.03, PI * 1.08, PI * 1.72, 12, Color(1, 1, 1, 0.30 * u._cur_alpha), 1.1, true)
	else:
		# 缺图回退：原程序化彩色徽章（圆底 + 外环 + 高光）
		u.draw_circle(center, r * 0.64, u._a(col, 0.95))
		u.draw_arc(center, r * 0.64, 0.0, TAU, 24, u._a(acc, 0.78), 1.4, true)
		u.draw_circle(center + Vector2(-r * 0.20, -r * 0.20), r * 0.16, Color(1, 1, 1, 0.45 * u._cur_alpha))
		u.draw_arc(center, r * 1.03, 0.0, TAU, 32, u._a(col, 0.55), 1.3, true)


func _coverage_overlay(a_top: float, a_bottom: float) -> void:
	var bands: int = 28
	var h: float = Data.VIEW_SIZE.y / float(bands)
	for i in range(bands):
		var t: float = float(i) / float(bands - 1)
		var a: float = lerpf(a_top, a_bottom, t)
		u.draw_rect(Rect2(0.0, float(i) * h, Data.VIEW_SIZE.x, h + 1.0), Color(0.012, 0.030, 0.058, a))


func _health_color(ratio: float) -> Color:
	var r: float = clampf(ratio, 0.0, 1.0)
	var red := Color(1.0, 0.36, 0.40)
	var amber := Color(0.95, 0.75, 0.30)
	var green := Color(0.35, 0.90, 0.58)
	if r >= 0.5:
		return amber.lerp(green, (r - 0.5) / 0.5)
	return red.lerp(amber, r / 0.5)


func _route_values() -> Dictionary:
	var ratio: float = float(u._menu_view._game_get("route_ratio", 0.0))
	var bonus: float = float(u._menu_view._game_get("route_gold_bonus", 0.0))
	if ratio <= 0.0:
		var length: int = int(u._menu_view._game_get("route_length", 0))
		var base: int = int(u._menu_view._game_get("route_base", 0))
		if length > 0 and base > 0:
			ratio = float(length) / float(base)
			bonus = Data.route_gold_bonus_for_ratio(ratio)
		else:
			ratio = 1.0
			bonus = 0.0
	return {"ratio": ratio, "bonus": bonus}


## HUD 路线加成文案，如 “绕行 ×1.35 · 金币 +9%”
func route_bonus_text() -> String:
	var rv: Dictionary = _route_values()
	var ratio: float = float(rv["ratio"])
	var bonus_pct: int = int(round(float(rv["bonus"]) * 100.0))
	return "绕行 ×%.2f · 金币 +%d%%" % [ratio, bonus_pct]


## 按像素宽度贪心换行；两行时做均衡折行（优先在标点后换行），超过 max_lines 截断加省略号。
func _wrap_text_lines(text: String, size: int, max_width: float, max_lines: int = 2) -> Array:
	var all: Array = []
	var cur: String = ""
	for i in range(text.length()):
		var ch: String = text[i]
		if ch == "\n":
			all.append(cur)
			cur = ""
			continue
		if cur != "" and u._text_w(cur + ch, size) > max_width:
			all.append(cur)
			cur = ""
		cur += ch
	if cur != "" or all.is_empty():
		all.append(cur)
	if all.size() == 2 and max_lines >= 2:
		# 两行均衡折行：在宽度中点附近切分，优先在标点后换行，避免第二行只剩一两个字
		var combined: String = str(all[0]) + str(all[1])
		var total_w: float = u._text_w(combined, size)
		if total_w <= max_width:
			return [combined]
		var target_w: float = total_w * 0.5
		var cut: int = 1
		while cut < combined.length() and u._text_w(combined.substr(0, cut), size) < target_w:
			cut += 1
		while cut > 1 and u._text_w(combined.substr(0, cut), size) > max_width:
			cut -= 1
		var punct_cut: int = -1
		var best_dist: int = 999
		for i in range(maxi(0, cut - 6), mini(combined.length() - 1, cut + 6)):
			if "，、；。：！？".contains(combined[i]):
				var c: int = i + 1
				if c >= 2 and c <= combined.length() - 2:
					var wpre: float = u._text_w(combined.substr(0, c), size)
					var wsuf: float = u._text_w(combined.substr(c), size)
					if wpre <= max_width and wsuf <= max_width and wpre >= max_width * 0.30:
						var dist: int = absi(c - cut)
						if dist < best_dist:
							best_dist = dist
							punct_cut = c
		if punct_cut > 0:
			cut = punct_cut
		var first: String = combined.substr(0, cut)
		var second: String = combined.substr(cut)
		if second != "" and u._text_w(first, size) <= max_width and u._text_w(second, size) <= max_width:
			return [first, second]
		return all
	if all.size() <= max_lines:
		return all
	var out: Array = []
	for i in range(max_lines):
		out.append(str(all[i]))
	var rest: String = ""
	for i in range(max_lines - 1, all.size()):
		rest += str(all[i])
	var last: String = ""
	for i in range(rest.length()):
		if u._text_w(last + rest[i] + "…", size) > max_width:
			break
		last += rest[i]
	out[max_lines - 1] = last + "…"
	return out


# ── 程序化图标 ──────────────────────────────────────────

func _draw_coin(center: Vector2, r: float) -> void:
	u.draw_circle(center, r + 1.6, Color(0.45, 0.30, 0.06, 0.85))
	u.draw_circle(center, r, Color(1.0, 0.82, 0.35, 1.0))
	u.draw_circle(center, r * 0.68, Color(1.0, 0.90, 0.55, 1.0))
	u.draw_arc(center, r * 0.68, 0.0, TAU, 20, Color(0.82, 0.58, 0.14, 0.9), 1.2, true)
	u.draw_circle(center + Vector2(-r * 0.30, -r * 0.32), r * 0.22, Color(1, 1, 1, 0.7))


func _draw_heart(center: Vector2, s: float, col: Color) -> void:
	u.draw_circle(center + Vector2(-s * 0.42, -s * 0.18), s * 0.48, col)
	u.draw_circle(center + Vector2(s * 0.42, -s * 0.18), s * 0.48, col)
	u.draw_colored_polygon(PackedVector2Array([
		center + Vector2(-s * 0.88, s * 0.02),
		center + Vector2(s * 0.88, s * 0.02),
		center + Vector2(0.0, s * 0.92),
	]), col)
	u.draw_circle(center + Vector2(-s * 0.42, -s * 0.30), s * 0.16, Color(1, 1, 1, 0.45))


func _draw_star(center: Vector2, r_out: float, r_in: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var ang: float = -PI / 2.0 + float(i) * PI / 5.0
		var rr: float = r_out if i % 2 == 0 else r_in
		pts.append(center + Vector2(cos(ang), sin(ang)) * rr)
	u.draw_colored_polygon(pts, color)


func _draw_warn_triangle(center: Vector2, s: float, color: Color) -> void:
	u.draw_colored_polygon(PackedVector2Array([
		center + Vector2(0.0, -s),
		center + Vector2(s * 0.98, s * 0.82),
		center + Vector2(-s * 0.98, s * 0.82),
	]), color)
	# 内部感叹号（深色）
	var ex: Color = Color(0.22, 0.03, 0.05, color.a)
	u.draw_rect(Rect2(center.x - s * 0.11, center.y - s * 0.42, s * 0.22, s * 0.72), ex)
	u.draw_circle(Vector2(center.x, center.y + s * 0.56), s * 0.14, ex)


func _draw_hud_well(rect: Rect2, accent: Color = Color(0.31, 0.89, 0.88)) -> void:
	u.draw_style_box(u._make_sb(Color(0.018, 0.032, 0.088, 0.76), Color(accent.r, accent.g, accent.b, 0.22), 10, 1, Color(0, 0, 0, 0.26), 2, Vector2(0, 1)), rect)
	UI.draw_vgrad_rect(u, Rect2(rect.position.x + 5.0, rect.position.y + 1.0, rect.size.x - 10.0, 10.0), Color(0, 0, 0, 0.16), Color(0, 0, 0, 0.0))
	u.draw_line(Vector2(rect.position.x + 10.0, rect.end.y - 1.0), Vector2(rect.end.x - 10.0, rect.end.y - 1.0), Color(1, 1, 1, 0.065), 1.0, true)


func _draw_hud(state: String) -> void:
	var c: Dictionary = UI.C
	# v22：去掉全宽黑条，改为「左上极简状态胶囊 + 右上控制簇」，中间视野完全通透
	var has_route: bool = route_chip_visible()
	var status_w: float = 278.0 if has_route else 242.0
	var status_pill := Rect2(12.0, 9.0, status_w, 38.0)
	u.draw_style_box(u._make_sb(Color(0.022, 0.042, 0.105, 0.84 * u._cur_alpha), UI.a(c.cyan, 0.34), 19, 1, Color(0.0, 0.01, 0.03, 0.36 * u._cur_alpha), 8, Vector2(0, 3)), status_pill)
	UI.draw_vgrad_rect(u, Rect2(status_pill.position.x + 12.0, status_pill.position.y + 1.5, status_pill.size.x - 24.0, 14.0), Color(0.76, 0.94, 1.0, 0.06), Color(0.76, 0.94, 1.0, 0.0))

	# 1) 金币（纯图标 + 数值；有绕行加成时右侧紧贴 +N% 绿标）
	_draw_coin(Vector2(28.0, 28.0), 7.0)
	_draw_hud_gold()
	_draw_status_strip()

	var sep1: float = 122.0 if has_route else 86.0
	u.draw_line(Vector2(sep1, 18.0), Vector2(sep1, 38.0), UI.a(c.cyan, 0.20), 1.0)

	# 2) 器官血量（心形 + 数值 + 底部迷你血条）
	_draw_hud_health(sep1 + 10.0)

	var sep2: float = sep1 + 84.0
	u.draw_line(Vector2(sep2, 18.0), Vector2(sep2, 38.0), UI.a(c.cyan, 0.20), 1.0)

	# 3) 波次（极简 1/20波 + 底部细进度条）
	var wx: float = sep2 + 10.0
	var wv: int = int(u.game.wave)
	var endless: bool = u._menu_view._current_mode() == "endless"
	if endless:
		u._text_bold(Vector2(wx, 33.0), "无尽 %d波" % wv, 13, c.cyan, 1)
	else:
		u._text_bold(Vector2(wx, 30.0), "%d/%d波" % [wv, Data.TOTAL_WAVES], 13, c.cyan, 1)
		var w_ratio: float = clampf(float(wv) / float(maxi(1, Data.TOTAL_WAVES)), 0.0, 1.0)
		UI.draw_bar(u, Rect2(wx, 35.5, 56.0, 4.0), w_ratio, c.cyan, {"radius": 2, "alpha": (0.92 if state == "fighting" else 0.45) * u._cur_alpha})

	# 右上控制簇：召唤/战斗胶囊 + 倍速/暂停/(伤害榜由 _draw_damage_drawer 绘制)/静音/设置
	if state == "ready":
		_draw_call_button()
	else:
		_draw_fighting_capsule()
	var speed_lv: int = 1
	if u.game.speed >= 2.5:
		speed_lv = 3
	elif u.game.speed >= 1.5:
		speed_lv = 2
	_draw_icon_button_v5(u.speed_rect(), "speed", "speed", speed_lv > 1, c.gold, "×%d" % speed_lv)
	_draw_icon_button_v5(u.pause_rect(), "pause", "play" if bool(u.game.paused) else "pause", bool(u.game.paused), c.cyan, "")
	_draw_icon_button_v5(u.mute_rect(), "mute", "mute" if u.muted else "sound", u.muted, c.red, "")
	_draw_icon_button_v5(u.menu_button_rect(), "menu_btn", "settings", u.pause_menu_open, c.cyan, "")


## 36×36 顶栏图标按钮：玻璃底四态 + active 高亮 + 矢量图标（倍速可叠加 ×N 角标）
func _draw_icon_button_v5(rect: Rect2, btn_id: String, icon_name: String, active: bool, accent: Color, extra_label: String = "") -> void:
	var hovered: bool = u._hover_id == btn_id
	var state: String = u._btn_state(btn_id, hovered)
	UI.draw_icon_button(u, rect, state, active, {"accent": accent, "radius": 10, "alpha": u._cur_alpha})
	var eff_state: String = "hover" if (active and state == "normal") else state
	var lift: float = float(UI.state_colors(eff_state, "default")["lift"])
	var rr := Rect2(rect.position.x, rect.position.y + lift, rect.size.x, rect.size.y)
	var icol: Color = Color(accent.r, accent.g, accent.b, 1.0) if active else (UI.C.text if not hovered else Color(1, 1, 1, 1))
	if state == "pressed":
		icol = UI.C.text
	var cy: float = rr.position.y + rr.size.y * 0.5
	if extra_label != "":
		# v10：图标 + ×N 作为整体在按钮内水平居中（48px 宽时左右各有 ≈8px 留白）
		var total_w: float = u.icon_button_extra_width(extra_label)
		var x0: float = rr.position.x + (rr.size.x - total_w) * 0.5
		UI.draw_icon(u, icon_name, Vector2(x0 + u.ICON_BTN_EXTRA_ICON * 0.5, cy), u.ICON_BTN_EXTRA_ICON, Color(icol.r, icol.g, icol.b, icol.a * u._cur_alpha))
		u._text_left_mid(x0 + u.ICON_BTN_EXTRA_ICON + u.ICON_BTN_EXTRA_GAP, cy, extra_label, u.ICON_BTN_EXTRA_FONT, icol, true)
	else:
		UI.draw_icon(u, icon_name, Vector2(rr.position.x + rr.size.x * 0.5, cy), 17.0, Color(icol.r, icol.g, icol.b, icol.a * u._cur_alpha))


## v11：路线加成胶囊仅在金币加成 > 0 时显示（无加成完全隐藏，不占位不误触）
func route_chip_visible() -> bool:
	if u.game == null:
		return false
	var rv: Dictionary = _route_values()
	return float(rv.get("bonus", 0.0)) > 0.00001


## v22：绕行加成极简绿标收进左上状态胶囊金币右侧（隐藏时返回空矩形，0 遮挡战场）
func _route_chip_rect() -> Rect2:
	if not route_chip_visible():
		return Rect2()
	return Rect2(81.0, 19.0, 34.0, 18.0)


## v22：左上状态胶囊内的绕行加成 +N% 绿标（无加成时完全隐藏）
func _draw_status_strip() -> void:
	if u.game == null:
		return
	if not route_chip_visible():
		return
	var c: Dictionary = UI.C
	var rv: Dictionary = _route_values()
	var bonus_pct: int = int(round(float(rv["bonus"]) * 100.0))
	var pill: Rect2 = _route_chip_rect()
	u.draw_style_box(u._make_sb(Color(0.035, 0.145, 0.155, 0.85 * u._cur_alpha), UI.a(c.mint, 0.55), 9, 1), pill)
	u._draw_text_fit_center(pill.position.x + pill.size.x * 0.5, pill.position.y + pill.size.y * 0.5 + 3.2, "+%d%%" % bonus_pct, 9, Color(0.68, 1.0, 0.86, 0.98), pill.size.x - 4.0, true)


## v22：极简纯数字金币（去冗余「金币」文字，保留涨金弹跳发光）
func _draw_hud_gold() -> void:
	var c: Dictionary = UI.C
	var gold_txt: String = "%d" % int(u.game.gold)
	var gold_col: Color = c.gold
	var gx: float = 40.0
	var gy: float = 33.5
	var fs: int = 15
	if u._text_w(gold_txt, fs) > 38.0:
		fs = 13
	if u._text_w(gold_txt, fs) > 38.0:
		fs = 11
	if u._gold_pop_t > 0.0:
		var gp: float = clampf(u._gold_pop_t / u.GOLD_POP_DUR, 0.0, 1.0)
		gold_col = c.gold.lerp(Color(1.0, 0.97, 0.80), 0.55 * gp)
		UI.draw_text_glow(u, Vector2(gx, gy), gold_txt, fs, Color(gold_col.r, gold_col.g, gold_col.b, u._cur_alpha), Color(1.0, 0.80, 0.32, 0.78 * gp * u._cur_alpha), 5)
	u._text_bold(Vector2(gx, gy), gold_txt, fs, gold_col, 1)


## v22：极简器官血量（心形 + 数值 + 底部迷你血条，保留掉血红闪）
func _draw_hud_health(hx: float = 96.0) -> void:
	var c: Dictionary = UI.C
	var hp: int = int(u.game.health)
	var max_hp: int = Data.MAX_HEALTH
	var ratio: float = clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var hcol: Color = UI.health_color(ratio)
	var low_pulse: float = 0.0
	if ratio <= 0.25:
		low_pulse = 0.5 + 0.5 * sin(u._time * 6.0)
	var flash: float = 0.0
	if u._hp_flash_t > 0.0:
		var hpk: float = clampf(u._hp_flash_t / u.HP_FLASH_DUR, 0.0, 1.0)
		flash = hpk * (0.55 + 0.45 * sin(u._time * 30.0))
	var flash_col: Color = Color(1.0, 0.24, 0.30)
	if flash > 0.001:
		var area := Rect2(hx - 5.0, 12.0, 74.0, 32.0)
		u.draw_style_box(u._make_sb(Color(flash_col.r, flash_col.g, flash_col.b, 0.18 * flash), Color(flash_col.r, flash_col.g, flash_col.b, 0.85 * flash), 10, 1, Color(0, 0, 0, 0), 0), area)
	_draw_heart(Vector2(hx + 7.0, 27.5), 7.2 + low_pulse * 1.1 + flash * 1.4, hcol.lerp(flash_col, flash * 0.85))
	u._text_bold(Vector2(hx + 20.0, 30.0), "%d/%d" % [hp, max_hp], 13, c.text.lerp(Color(1.0, 0.62, 0.62), flash * 0.9), 1)
	var hp_bar := Rect2(hx + 20.0, 35.5, 44.0, 4.0)
	UI.draw_bar(u, hp_bar, ratio, hcol.lerp(Color(1.0, 0.30, 0.35), flash * 0.85), {"radius": 2, "alpha": u._cur_alpha})


## v6/v22：顶栏 36×36 图标按钮悬停 Tooltip（按钮正下方，右边缘钳制 <= 1144）
func _draw_top_tooltip() -> void:
	var txt: String = top_icon_tooltip_text(u._hover_id)
	if txt == "":
		return
	var rect: Rect2 = top_icon_tooltip_rect(u._hover_id)
	var accent: Color = UI.C.cyan
	var btn: Rect2 = u.speed_rect()
	match u._hover_id:
		"speed":
			accent = UI.C.gold
			btn = u.speed_rect()
		"pause":
			accent = UI.C.cyan
			btn = u.pause_rect()
		"damage_drawer_toggle":
			accent = UI.C.cyan
			btn = u.damage_drawer_toggle_rect()
		"mute":
			accent = UI.C.red
			btn = u.mute_rect()
		"menu_btn":
			accent = UI.C.cyan
			btn = u.menu_button_rect()
	u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0, u._a(accent, 0.25), 8, Vector2(0, 1)), rect)
	u.draw_style_box(u._make_sb(Color(0.030, 0.052, 0.100, 0.97 * u._cur_alpha), u._a(accent, 0.82), 8, 1, Color(0, 0, 0, 0.35 * u._cur_alpha), 5, Vector2(0, 2)), rect)
	# 指向按钮的小三角
	var ax: float = clampf(btn.position.x + btn.size.x * 0.5, rect.position.x + 10.0, rect.end.x - 10.0)
	u.draw_colored_polygon(PackedVector2Array([
		Vector2(ax - 5.0, rect.position.y + 1.0),
		Vector2(ax + 5.0, rect.position.y + 1.0),
		Vector2(ax, rect.position.y - 4.5),
	]), Color(0.030, 0.052, 0.100, 0.97 * u._cur_alpha))
	u._text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, txt, 11, Color(0.95, 0.98, 1.0, 0.98), true)


## v6：缺金差额漂浮提示（短暂上浮 + 淡出，不消费点击）
func _draw_gold_toast() -> void:
	if u._toast_text == "":
		return
	var age: float = u.TOAST_DUR - u._toast_t
	var fade_in: float = clampf(age / 0.08, 0.0, 1.0)
	var fade_out: float = clampf(u._toast_t / 0.35, 0.0, 1.0)
	var fade: float = fade_in * fade_out
	var rise: float = 14.0 * clampf(age / u.TOAST_DUR, 0.0, 1.0)
	var fs: int = 12
	var w: float = u._text_w(u._toast_text, fs) + 24.0
	var h: float = 24.0
	var top: float = u._toast_pos.y - h - 4.0 - rise
	var rect := Rect2(u._toast_pos.x - w * 0.5, top, w, h)
	var red: Color = Color(1.0, 0.36, 0.40)
	u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 12, 0, Color(red.r, red.g, red.b, 0.30 * fade), 8, Vector2(0, 1)), rect)
	u.draw_style_box(u._make_sb(Color(0.13, 0.035, 0.055, 0.94 * fade), Color(red.r, red.g, red.b, 0.90 * fade), 12, 1, Color(0, 0, 0, 0.30 * fade), 4, Vector2(0, 2)), rect)
	u._text_center_mid(rect.position.x + w * 0.5, rect.position.y + h * 0.5, u._toast_text, fs, Color(1.0, 0.88, 0.78, fade), true)


## v6：实时连击胶囊显隐条件（供绘制与测试共用）
func combo_badge_visible() -> bool:
	if u.game == null:
		return false
	var state: String = str(u.game.state)
	if state != "ready" and state != "fighting":
		return false
	if bool(u.game.paused):
		return false
	return u._combo_alpha > 0.01 and u._combo_display >= 3


## v6：连击胶囊文案（如 “5 连击 · 得分 ×1.1”）
func combo_badge_text() -> String:
	var c: int = u._combo_display
	if c < 3:
		return ""
	var txt: String = "%d 连击" % c
	var label: String = Data.combo_tier_label(c)
	if label != "":
		txt += " · 得分 " + label
	return txt


## 圆角矩形轮廓点（顺时针，用于渐变描边）
func _rounded_rect_points(rect: Rect2, radius: float, segments: int = 6) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var r: float = minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
	var centers: Array = [
		Vector2(rect.end.x - r, rect.position.y + r),
		Vector2(rect.end.x - r, rect.end.y - r),
		Vector2(rect.position.x + r, rect.end.y - r),
		Vector2(rect.position.x + r, rect.position.y + r),
	]
	var starts: Array = [-PI * 0.5, 0.0, PI * 0.5, PI]
	for ci in range(4):
		var center: Vector2 = centers[ci]
		var a0: float = float(starts[ci])
		for i in range(segments + 1):
			var ang: float = a0 + (PI * 0.5) * float(i) / float(segments)
			pts.append(center + Vector2(cos(ang), sin(ang)) * r)
	return pts


## 圆角胶囊渐变描边（上琥珀金 → 下青；v12d：合并为 1 个 ArrayMesh，56 DC → 1 DC）
func _draw_gradient_pill_border(rect: Rect2, radius: float, col_top: Color, col_bot: Color, width: float, alpha: float) -> void:
	var outer: PackedVector2Array = _rounded_rect_points(rect, radius, 6)
	var inner: PackedVector2Array = _rounded_rect_points(rect.grow(-width), maxf(0.0, radius - width), 6)
	var n: int = outer.size()
	if inner.size() != n or n < 4:
		return
	var cy: float = rect.position.y + rect.size.y * 0.5
	var half_h: float = maxf(1.0, rect.size.y * 0.5)
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.resize(n * 2)
	cols.resize(n * 2)
	idx.resize(n * 6)
	for i in range(n):
		var p: Vector2 = outer[i]
		var k: float = clampf((p.y - cy) / half_h * 0.5 + 0.5, 0.0, 1.0)
		var cc: Color = col_top.lerp(col_bot, k)
		var col := Color(cc.r, cc.g, cc.b, cc.a * alpha)
		verts[i * 2] = p
		verts[i * 2 + 1] = inner[i]
		cols[i * 2] = col
		cols[i * 2 + 1] = col
		var j: int = (i + 1) % n
		var o0: int = i * 2
		var i0: int = o0 + 1
		var o1: int = j * 2
		var i1: int = o1 + 1
		var ii: int = i * 6
		idx[ii] = o0
		idx[ii + 1] = o1
		idx[ii + 2] = i1
		idx[ii + 3] = o0
		idx[ii + 4] = i1
		idx[ii + 5] = i0
	if _grad_pill_mesh == null:
		_grad_pill_mesh = ArrayMesh.new()
	else:
		_grad_pill_mesh.clear_surfaces()
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	_grad_pill_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	u.draw_mesh(_grad_pill_mesh, null)


## v22：实时连击轻量悬浮胶囊（紧随左上状态胶囊右侧，仅 >=3 连击时出现，0 遮挡战场）
func _draw_combo_badge() -> void:
	var rect: Rect2 = u.combo_badge_rect()
	var a: float = u._combo_alpha * u._cur_alpha
	if a <= 0.001:
		return
	var gold_col: Color = Color(1.0, 0.78, 0.34, 1.0)
	var cyan_col: Color = Color(0.31, 0.89, 0.92, 1.0)
	var pulse: float = 0.5 + 0.5 * sin(u._time * 5.0)
	var rad: float = rect.size.y * 0.5
	u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), int(rad), 0, Color(gold_col.r, gold_col.g, gold_col.b, (0.16 + 0.12 * pulse) * a), 9, Vector2(0, 1)), rect)
	u.draw_style_box(u._make_sb(Color(0.065, 0.052, 0.118, 0.88 * a), Color(0, 0, 0, 0), int(rad), 0), rect)
	_draw_gradient_pill_border(rect, rad, gold_col, cyan_col, 1.5, 0.95 * a)
	var cy: float = rect.position.y + rect.size.y * 0.5
	var dot_c := Vector2(rect.position.x + 12.0, cy)
	u.draw_circle(dot_c, 4.6, Color(gold_col.r, gold_col.g, gold_col.b, (0.24 + 0.18 * pulse) * a))
	u.draw_circle(dot_c, 2.5, Color(1.0, 0.88, 0.50, a))
	var c_val: int = u._combo_display
	if c_val < 3:
		return
	var tier: String = Data.combo_tier_label(c_val)
	var disp: String = "%d连 · %s" % [c_val, tier] if tier != "" else "%d 连击" % c_val
	var tx_cx: float = rect.position.x + 19.0 + (rect.size.x - 24.0) * 0.5
	u._draw_text_fit_center(tx_cx, cy + 3.8, disp, 11, Color(1.0, 0.95, 0.82, a), rect.size.x - 26.0, true)


func _draw_map_badge(pal: Dictionary) -> void:
	var c: Dictionary = UI.C
	var map: Dictionary = u._menu_view._current_map()
	var mname: String = str(map.get("name", ""))
	if mname == "":
		return
	var macc: Color = map.get("accent", c.cyan)
	var diff: Dictionary = u._menu_view._current_difficulty()
	var dname: String = str(diff.get("name", ""))
	var dkey: String = str(diff.get("key", "normal"))
	var dcol: Color = c.cyan
	match dkey:
		"easy":
			dcol = c.mint
		"hard":
			dcol = c.red
	var name_w: float = u._text_w(mname, 13)
	var sep_w: float = u._text_w(" · ", 11) if dname != "" else 0.0
	var diff_w: float = u._text_w(dname, 11) if dname != "" else 0.0
	var pill_w: float = 26.0 + name_w + sep_w + diff_w + 10.0
	var call_x: float = u.call_wave_rect().position.x
	var x: float = clampf(705.0 - pill_w * 0.5, 630.0, call_x - 8.0 - pill_w)
	var rect := Rect2(x, 14, pill_w, 28)
	u._chip(rect, macc, false, false, false, 14)
	u.draw_circle(Vector2(x + 14.0, 28.0), 4.0, macc)
	u.draw_circle(Vector2(x + 12.8, 26.8), 1.4, Color(1, 1, 1, 0.55))
	u._text_bold(Vector2(x + 24.0, 32.5), mname, 13, Color(0.94, 0.98, 1.0, 0.98), 1)
	if dname != "":
		var sep_x: float = x + 24.0 + name_w
		u._text(Vector2(sep_x, 32.0), " · ", 11, UI.a(c.text_sub, 0.95))
		u._text_bold(Vector2(sep_x + sep_w, 32.0), dname, 11, dcol, 1)


func _draw_call_button() -> void:
	var c: Dictionary = UI.C
	var rect: Rect2 = u.call_wave_rect()
	var hovered: bool = u._hover_id == "call_wave"
	var pulse: float = 0.5 + 0.5 * sin(u._time * 2.4)
	var state: String = u._btn_state("call_wave", hovered)
	var vr: Rect2 = u._glass_button(rect, state, "primary", 19, pulse)
	var sc: Dictionary = UI.state_colors(state, "primary")
	u.draw_line(Vector2(vr.position.x + 18, vr.position.y + 2.5), Vector2(vr.position.x + vr.size.x - 18, vr.position.y + 2.5), Color(1, 1, 1, 0.18), 1.2, true)
	var cx: float = vr.position.x + vr.size.x * 0.5
	var next_n: int = int(u.game.wave) + 1
	var label: String = "召唤第 %d 波" % next_n
	var lf: Array = u._fit_text(label, 14, vr.size.x - 36.0)
	var ltxt: String = str(lf[0])
	var lfs: int = int(lf[1])
	var lw: float = u._text_w(ltxt, lfs)
	UI.draw_icon(u, "play", Vector2(cx - lw * 0.5 - 8.0, vr.position.y + 14.0), 10.0, Color(sc["text"].r, sc["text"].g, sc["text"].b, u._cur_alpha))
	u._text_center(cx + 4.0, vr.position.y + 19.0, ltxt, lfs, sc["text"], true)
	var timer: float = float(u.game.ready_timer)
	var reward: int = u._menu_view._early_call_reward()
	var wmode: String = str(u._menu_view._game_get("wave_auto_mode", "auto"))
	var brake: String = str(u._menu_view._game_get("auto_wave_brake", ""))
	if wmode == "manual":
		var mt: String = "手动 · 空格 +%d金" % reward if reward > 0 else "手动 · 空格出波"
		u._draw_text_fit_center(cx, vr.position.y + 32.0, mt, 9, Color(0.84, 1.0, 0.91, 0.95), vr.size.x - 16.0)
	elif wmode == "fast" and brake != "":
		var bt: String = "首领波已停 · 空格" if brake == "boss" else "低血量已停 · 空格"
		u._draw_text_fit_center(cx, vr.position.y + 32.0, bt, 9, c.gold, vr.size.x - 16.0)
	elif reward > 0:
		var t1: String = ("极速 %.1fs · " % timer) if wmode == "fast" else ("%.1fs · " % timer)
		var t2: String = "+%d 金" % reward
		var w1: float = u._text_w(t1, 9)
		var w2: float = u._text_w(t2, 9)
		var x0: float = cx - (w1 + w2) * 0.5
		u._text(Vector2(x0, vr.position.y + 32.0), t1, 9, Color(0.84, 1.0, 0.91, 0.95))
		u._text_bold(Vector2(x0 + w1, vr.position.y + 32.0), t2, 9, c.gold, 1)
	else:
		u._draw_text_fit_center(cx, vr.position.y + 32.0, "即将开始…", 9, Color(0.84, 1.0, 0.91, 0.95), vr.size.x - 16.0)


func _draw_fighting_capsule() -> void:
	var c: Dictionary = UI.C
	var rect: Rect2 = u.call_wave_rect()
	var pulse: float = 0.5 + 0.5 * sin(u._time * 4.0)
	var minfo_pre: Dictionary = u._overlay_view._current_mutation_info()
	var has_m: bool = u._overlay_view.current_mutation_short_text() != ""
	var mcol: Color = minfo_pre.get("color", c.cyan) if not minfo_pre.is_empty() else c.cyan
	u._chip(rect, mcol if has_m else c.cyan, has_m, false, true, 19)
	var remain: int = 0
	if u.game.has_method("enemy_count_remaining"):
		remain = int(u.game.enemy_count_remaining())
	var txt: String = "作战中 · 剩 %d" % remain
	var cx: float = rect.position.x + rect.size.x * 0.5
	var mtext: String = u._overlay_view.current_mutation_short_text()
	if mtext == "":
		var w: float = u._text_w(txt, 13)
		var tx: float = cx - (w + 14.0) * 0.5 + 14.0
		var cy: float = rect.position.y + rect.size.y * 0.5
		u.draw_circle(Vector2(tx - 10.0, cy), 3.8, UI.a(c.cyan, 0.35 + 0.65 * pulse))
		u._text_left_mid(tx, cy, txt, 13, c.text)
		return
	var w2: float = u._text_w(txt, 11)
	var tx2: float = cx - (w2 + 12.0) * 0.5 + 12.0
	u.draw_circle(Vector2(tx2 - 8.5, rect.position.y + 13.0), 3.0, UI.a(c.cyan, 0.35 + 0.65 * pulse))
	u._text_left_mid(tx2, rect.position.y + 13.0, txt, 11, c.text)
	u._draw_text_fit_center(cx, rect.position.y + 29.5, mtext, 9, mcol.lerp(Color(1, 1, 1, 1), 0.35), rect.size.x - 16.0, true)


## 兼容旧调用名：统一走玻璃按钮样式
func _draw_small_button(rect: Rect2, label: String, hovered: bool, active: bool, active_col: Color, pal: Dictionary, font_size: int = 14) -> void:
	var state: String = "hover" if hovered else ("selected" if active else "normal")
	var vr: Rect2 = u._glass_button(rect, state, "cyan", 9)
	var tc: Color = active_col if active else UI.C.text
	u._text_center_mid(vr.position.x + vr.size.x * 0.5, vr.position.y + vr.size.y * 0.5, label, font_size, tc, true)


# ── 底部悬浮 Dock（v22：去掉全宽黑条，改为居中轻量光学悬浮坞：2 技能方钮 | 6 紧凑塔卡）──

func _draw_build_bar() -> void:
	var c: Dictionary = UI.C
	var dr: Rect2 = u.dock_rect()
	u.draw_style_box(u._make_sb(Color(0.020, 0.038, 0.098, 0.86 * u._cur_alpha), UI.a(c.cyan, 0.36), 16, 1, Color(0.0, 0.008, 0.028, 0.48 * u._cur_alpha), 14, Vector2(0, 4)), dr)
	UI.draw_vgrad_rect(u, Rect2(dr.position.x + 12.0, dr.position.y + 1.5, dr.size.x - 24.0, 16.0), Color(0.74, 0.94, 1.0, 0.055), Color(0.74, 0.94, 1.0, 0.0))
	u.draw_line(Vector2(dr.position.x + 18.0, dr.position.y + 1.2), Vector2(dr.end.x - 18.0, dr.position.y + 1.2), Color(1, 1, 1, 0.14), 1.0, true)
	# 技能方钮与 6 张塔卡之间的细分隔线
	u.draw_line(Vector2(386.5, dr.position.y + 12.0), Vector2(386.5, dr.end.y - 12.0), UI.a(c.cyan, 0.24), 1.0)
	for i in range(Data.TOWER_ORDER.size()):
		_draw_card(i)


func _draw_card(index: int) -> void:
	var c: Dictionary = UI.C
	var order: Array = Data.TOWER_ORDER
	if index < 0 or index >= order.size():
		return
	var key: String = order[index]
	var def: Dictionary = Data.TOWERS[key]
	var col: Color = def.color
	var rect: Rect2 = u.card_rect(index)
	var card_id: String = "card_%d" % index
	rect.position.x += _shake_offset(card_id)
	var is_sel: bool = u.selected_build_type == key
	var is_hover: bool = u._hover_id == ("card_%d" % index)
	var cost: int = int(def.cost)
	var afford: bool = int(u.game.gold) >= cost

	var lift: float = 0.0
	if is_sel:
		lift = Theme_style_lift("selected")
	elif is_hover and afford:
		lift = Theme_style_lift("hover")
	var vr := Rect2(rect.position.x, rect.position.y + lift, rect.size.x, rect.size.y)
	var state: String = u._btn_state("card_%d" % index, is_hover, not afford)
	if is_sel and state != "pressed":
		state = "selected"
	var pulse: float = round((0.5 + 0.5 * sin(u._time * 3.6)) * 16.0) / 16.0
	if state == "disabled":
		UI.draw_panel(u, vr, {"radius": 10, "level": 1, "accent": UI.a(col, 0.36), "alpha": 0.64 * u._cur_alpha, "shadow": false, "corners": false})
	elif state == "selected":
		u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 10, 0, u._a(col, 0.24 + 0.12 * pulse), 10), vr)
		UI.draw_panel(u, vr, {"radius": 10, "level": 2, "accent": col, "alpha": u._cur_alpha, "corners": false})
	elif state == "pressed":
		UI.draw_panel(u, vr, {"radius": 10, "level": 0, "accent": col, "alpha": 0.88 * u._cur_alpha, "glow": false, "corners": false})
	elif state == "hover":
		UI.draw_panel(u, vr, {"radius": 10, "level": 0, "accent": col, "alpha": u._cur_alpha, "corners": false})
	else:
		UI.draw_panel(u, vr, {"radius": 10, "level": 0, "accent": UI.a(col, 0.45), "alpha": 0.90 * u._cur_alpha, "glow": false, "corners": false})

	if afford:
		var wash_a: float = (0.18 if is_sel else (0.12 if is_hover else 0.06)) * u._cur_alpha
		UI.draw_vgrad_rect(u, Rect2(vr.position.x + 4.0, vr.position.y + 2.0, vr.size.x - 8.0, vr.size.y * 0.55), Color(col.r, col.g, col.b, wash_a), Color(col.r, col.g, col.b, 0.0))

	if is_sel:
		var bar_w: float = vr.size.x - 24.0
		var bar_r := Rect2(vr.position.x + (vr.size.x - bar_w) * 0.5, vr.position.y + 1.5, bar_w, 2.5)
		u.draw_style_box(u._make_sb(u._a(col.lightened(0.28), 0.96), Color(0, 0, 0, 0), 2, 0, u._a(col, 0.55), 5, Vector2.ZERO), bar_r)

	var cx: float = vr.position.x + vr.size.x * 0.5
	var dim: float = 1.0 if afford else 0.52
	# 中央大细胞头像（无冗余文字说明，视觉直观清爽）
	u._panel_view._draw_tower_avatar(Vector2(cx, vr.position.y + 25.0), 13.0, key, dim, col)
	if not afford:
		u.draw_style_box(u._make_sb(Color(0.015, 0.025, 0.065, 0.28), Color(0, 0, 0, 0), 10, 0), vr)

	# 左上小键帽 1..6
	var badge := Rect2(vr.position.x + 3.5, vr.position.y + 3.5, 13.0, 13.0)
	u.draw_style_box(u._make_sb(Color(0.015, 0.030, 0.080, 0.90), u._a(col, 0.58 if afford else 0.28), 4, 1), badge)
	u._text_center_mid(badge.position.x + 6.5, badge.position.y + 6.5, str(index + 1), 8, Color(0.95, 0.99, 1.0, 0.94 if afford else 0.45), true)

	# 右上紧凑价格（直接金/红数字，省去笨重胶囊底）
	var cost_col: Color = c.gold if afford else Color(1.0, 0.44, 0.48, 0.92)
	u._text_right(vr.end.x - 4.0, vr.position.y + 12.5, "%d金" % cost, 9, cost_col, true)

	# 底部居中短塔名（悬停弹出完整属性卡）
	var name_col: Color = Color(c.text.r, c.text.g, c.text.b, 0.96 if afford else 0.48)
	u._draw_text_fit_center(cx, vr.position.y + 49.5, str(def.name), 10, name_col, vr.size.x - 8.0, true)

	if _is_shaking(card_id):
		_draw_shake_highlight(vr, 10)


## v6：缺金抖动的水平偏移量（正弦衰减；t 从 SHAKE_DUR 递减到 0）
func _shake_offset(control_id: String) -> float:
	if u._shake_t <= 0.0 or u._shake_id != control_id:
		return 0.0
	return sin(u._shake_t * 48.0) * 4.5 * (u._shake_t / u.SHAKE_DUR)


func _is_shaking(control_id: String) -> bool:
	return u._shake_t > 0.0 and u._shake_id == control_id


## 抖动中的控件红边高光
func _draw_shake_highlight(rect: Rect2, radius: int) -> void:
	var k: float = clampf(u._shake_t / u.SHAKE_DUR, 0.0, 1.0)
	var red: Color = Color(1.0, 0.32, 0.36)
	u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(red.r, red.g, red.b, 0.92 * k * u._cur_alpha), radius, 2, Color(red.r, red.g, red.b, 0.32 * k * u._cur_alpha), 8, Vector2(0, 0)), rect)


## 读取 UI 主题状态上浮量（保持与 UI.state_colors 一致）
func Theme_style_lift(state: String) -> float:
	return float(UI.state_colors(state, "default")["lift"])


func _tower_special_text(def: Dictionary) -> String:
	match str(def.get("shape", "")):
		"splash":
			return "范围 %d · 减速 %d%%" % [int(def.get("splash_radius", 0.0)), int(round(float(def.get("slow_factor", 0.0)) * 100.0))]
		"chain":
			return "连锁 %d 目标" % int(def.get("chain_count", 0))
		"sniper":
			return "对首领 ×%.1f" % float(def.get("boss_bonus", 1.0))
		"cone":
			return "扇形 %d° · 范围 %d" % [int(round(float(def.get("cone_deg", 0.0)))), int(round(float(def.get("range", 0.0))))]
		"aura":
			var s: String = "光环 半径 %d · 伤+%d%% 程+%d%%" % [
				int(round(float(def.get("range", 0.0)))),
				int(round((float(def.get("damage_mult", 1.0)) - 1.0) * 100.0)),
				int(round((float(def.get("range_mult", 1.0)) - 1.0) * 100.0)),
			]
			var cdm: float = float(def.get("cd_mult", 1.0))
			if cdm < 0.999:
				s += " 速+%d%%" % int(round((1.0 / maxf(0.01, cdm) - 1.0) * 100.0))
			return s
		_:
			return "单体目标 · 快速射击"


func _draw_build_tooltip(index: int) -> void:
	var pal: Dictionary = Data.PALETTE
	var key: String = Data.TOWER_ORDER[index]
	var def: Dictionary = Data.TOWERS[key]
	var col: Color = def.color
	var acc: Color = def.accent
	var shape: String = str(def.get("shape", ""))
	var card: Rect2 = u.card_rect(index)
	var tw: float = 230.0
	var th: float = 96.0
	var tx: float = clampf(card.position.x + card.size.x * 0.5 - tw * 0.5, 8.0, Data.VIEW_SIZE.x - tw - 8.0)
	var ty: float = u.dock_rect().position.y - 104.0
	var rect := Rect2(tx, ty, tw, th)
	var cxc: float = card.position.x + card.size.x * 0.5
	if cxc > tx + 16.0 and cxc < tx + tw - 16.0:
		u.draw_colored_polygon(PackedVector2Array([
			Vector2(cxc - 7.0, ty + th - 1.0),
			Vector2(cxc + 7.0, ty + th - 1.0),
			Vector2(cxc, ty + th + 8.0),
		]), Color(0.028, 0.062, 0.105, 0.97))
	u._glass_panel(rect, {"radius": 12, "level": 0, "accent": col})

	u._text_bold(Vector2(tx + 12, ty + 22), str(def.name), 15, col, 1)
	u._text_right(tx + tw - 12, ty + 22, "%d 金" % int(def.cost), 13, UI.C.gold, true)
	u.draw_line(Vector2(tx + 12, ty + 30), Vector2(tx + tw - 12, ty + 30), UI.a(UI.C.border, 0.45), 1.0)

	if shape == "aura":
		# 光环塔：不显示“伤害 0 / DPS 0”，改为展示光环数值
		u._text(Vector2(tx + 12, ty + 47), _tower_special_text(def), 11, Color(acc.r, acc.g, acc.b, 0.98))
		u._text(Vector2(tx + 12, ty + 64), "光环辅助 · 不主动攻击", 11, pal.text)
		u._text_right(tx + tw - 12, ty + 64, "Lv.1 基础光环", 11, u._a(pal.text_dim, 0.90))
		u._text(Vector2(tx + 12, ty + 83), "Lv.2 可选强化/急速分支 · 点击卡片选择", 10, u._a(pal.text_dim, 0.80))
		return

	var base: Dictionary = {}
	if u.game != null and u.game.has_method("tower_stats"):
		base = u.game.tower_stats(key, 1, "")
	if base.is_empty():
		base = Data.tower_config(key, 1, "")
	var dmg: float = float(base.get("damage", def.get("damage", 0.0)))
	var cd: float = maxf(0.01, float(base.get("cooldown", def.get("cooldown", 1.0))))
	var rng: float = float(base.get("range", def.get("range", 0.0)))
	var aps: float = 1.0 / cd
	var dps: float = dmg * aps
	u._text(Vector2(tx + 12, ty + 47), "伤害 %d · 攻速 %.1f/s · 射程 %d" % [int(round(dmg)), aps, int(round(rng))], 11, pal.text)
	u._text_bold(Vector2(tx + 12, ty + 64), "DPS %.1f" % dps, 11, pal.gold, 1)
	u._text_right(tx + tw - 12, ty + 64, _tower_special_text(def), 11, u._a(acc, 0.95))
	u._text(Vector2(tx + 12, ty + 83), "Lv.2 可选升级分支 · 点击卡片选择", 10, u._a(pal.text_dim, 0.80))


# ── 已选塔详情面板（含分支升级 / 光环属性 / 光环加成）──

func _draw_particles() -> void:
	var pal: Dictionary = Data.PALETTE
	# v15：8 颗极淡慢光尘（alpha 0.04~0.09），不再满屏乱飘
	for i in range(8):
		var spd: float = 3.0 + float(i % 3) * 2.0
		var x: float = fmod(float(i) * 137.0 + u._time * spd, Data.VIEW_SIZE.x + 20.0) - 10.0
		var y: float = 84.0 + fmod(float(i) * 89.0, 486.0) + sin(u._time * 0.5 + float(i) * 1.3) * 16.0
		var r: float = 1.0 + float(i % 3) * 0.35
		var a: float = 0.04 + 0.05 * (0.5 + 0.5 * sin(u._time * 0.8 + float(i) * 1.7))
		u.draw_circle(Vector2(x, y), r, u._a(pal.accent, a))


# ── v18：左下主动技能槽（Q 低温脉冲 / E 免疫过载）────────────

func _draw_skill_bar() -> void:
	if u.game == null:
		return
	var state: String = str(u.game.state)
	if state != "ready" and state != "fighting":
		return
	if u.pause_menu_open or u.codex_open:
		return
	for i in range(Data.SKILL_ORDER.size()):
		_draw_skill_slot(i, str(Data.SKILL_ORDER[i]))
	if u._hover_id == "skill_0" or u._hover_id == "skill_1":
		var hi: int = int(u._hover_id.substr(6))
		if hi >= 0 and hi < Data.SKILL_ORDER.size():
			_draw_skill_tooltip(hi, str(Data.SKILL_ORDER[hi]))


func _draw_skill_icon(center: Vector2, key: String, col: Color, acc: Color, alpha: float) -> void:
	if key == "cryo_pulse":
		for k in range(3):
			var ang: float = float(k) * PI / 3.0
			var dir := Vector2(cos(ang), sin(ang)) * 6.5
			u.draw_line(center - dir, center + dir, Color(acc.r, acc.g, acc.b, 0.96 * alpha), 1.6, true)
			for sgn in [-1.0, 1.0]:
				var tip: Vector2 = center + dir * float(sgn)
				var bdir := Vector2(cos(ang + 2.35 * float(sgn)), sin(ang + 2.35 * float(sgn))) * 2.5
				u.draw_line(tip, tip + bdir, Color(acc.r, acc.g, acc.b, 0.88 * alpha), 1.1, true)
		u.draw_circle(center, 1.8, Color(1.0, 1.0, 1.0, 0.88 * alpha))
	else:
		u.draw_colored_polygon(PackedVector2Array([
			center + Vector2(1.8, -6.8), center + Vector2(-4.0, 0.6), center + Vector2(-0.3, 0.6),
			center + Vector2(-2.0, 6.8), center + Vector2(4.2, -0.8), center + Vector2(0.4, -0.8),
		]), Color(acc.r, acc.g, acc.b, 0.96 * alpha))


func _draw_skill_slot(index: int, key: String) -> void:
	var rect: Rect2 = u.skill_rect(index)
	var btn_id: String = "skill_%d" % index
	var def: Dictionary = Data.skill_def(key)
	var st: Dictionary = u._menu_view._skill_state(key)
	var col: Color = def.get("color", UI.C.cyan)
	var acc: Color = def.get("accent", col)
	var hovered: bool = u._hover_id == btn_id
	var state: String = u._btn_state(btn_id, hovered)
	var paused_now: bool = bool(u.game.paused)
	var cd: float = float(st.get("cooldown", 0.0))
	var cd_max: float = maxf(0.1, float(st.get("cooldown_max", def.get("cooldown", 1.0))))
	var active: bool = bool(st.get("active", false))
	var dur_left: float = float(st.get("duration_left", 0.0))
	var dur_max: float = maxf(0.1, float(st.get("duration_max", def.get("duration", 1.0))))
	var can: bool = bool(st.get("can_cast", false)) and not paused_now

	var sh: float = _shake_offset(btn_id)
	var vr := Rect2(rect.position.x + sh, rect.position.y, rect.size.x, rect.size.y)
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	elif hovered:
		vr.position.y -= 1.5

	# v22：54×56 极简技能方钮（大图标 + 角落 Q/E + 底部简短标签/倒计时，去掉冗余说明字）
	var short_name: String = "脉冲" if key == "cryo_pulse" else "过载"
	var sub_txt: String = short_name
	var sub_col: Color = Color(0.84, 0.92, 1.0, 0.92)
	var hot_col: Color = Color(acc.r, acc.g, acc.b, 0.94)
	var icon_alpha: float = 1.0
	if active:
		var pulse: float = 0.5 + 0.5 * sin(u._time * 6.0)
		u.draw_style_box(u._make_sb(Color(col.r * 0.28 + 0.03, col.g * 0.28 + 0.04, col.b * 0.28 + 0.08, 0.92), Color(acc.r, acc.g, acc.b, 0.75 + 0.25 * pulse), 10, 2, Color(col.r, col.g, col.b, 0.24 + 0.16 * pulse), 8, Vector2(0, 1)), vr)
		var rr: float = clampf(dur_left / dur_max, 0.0, 1.0)
		var track := Rect2(vr.position.x + 6.0, vr.end.y - 4.5, vr.size.x - 12.0, 2.5)
		u.draw_style_box(u._make_sb(Color(0.03, 0.05, 0.12, 0.86), Color(0, 0, 0, 0), 2, 0), track)
		u.draw_style_box(u._make_sb(Color(acc.r, acc.g, acc.b, 0.95), Color(0, 0, 0, 0), 2, 0), Rect2(track.position.x, track.position.y, maxf(3.0, track.size.x * rr), track.size.y))
		sub_txt = "%.1fs" % maxf(0.0, dur_left)
		sub_col = Color(acc.r, acc.g, acc.b, 0.98)
	elif cd > 0.0:
		u.draw_style_box(u._make_sb(Color(0.038, 0.054, 0.105, 0.86), Color(col.r * 0.48, col.g * 0.48, col.b * 0.48, 0.42), 10, 1), vr)
		var rr2: float = clampf(cd / cd_max, 0.0, 1.0)
		var track2 := Rect2(vr.position.x + 6.0, vr.end.y - 4.5, vr.size.x - 12.0, 2.5)
		u.draw_style_box(u._make_sb(Color(0.03, 0.05, 0.12, 0.86), Color(0, 0, 0, 0), 2, 0), track2)
		var recovered: float = 1.0 - rr2
		if recovered > 0.001:
			u.draw_style_box(u._make_sb(Color(col.r * 0.78, col.g * 0.78, col.b * 0.78, 0.85), Color(0, 0, 0, 0), 2, 0), Rect2(track2.position.x, track2.position.y, maxf(2.0, track2.size.x * recovered), track2.size.y))
		sub_txt = "%ds" % int(ceil(cd))
		sub_col = Color(1.0, 0.86, 0.58, 0.98)
		hot_col = Color(acc.r, acc.g, acc.b, 0.50)
		icon_alpha = 0.40
	elif can:
		u.draw_style_box(u._make_sb(Color(0.028, 0.050, 0.122, 0.92), Color(col.r, col.g, col.b, 0.88 if hovered else 0.62), 10, 1, Color(col.r, col.g, col.b, 0.24 if hovered else 0.10), 8 if hovered else 4, Vector2(0, 2)), vr)
		UI.draw_vgrad_rect(u, Rect2(vr.position.x + 4.0, vr.position.y + 1.5, vr.size.x - 8.0, vr.size.y * 0.48), Color(col.r, col.g, col.b, 0.14 if hovered else 0.08), Color(col.r, col.g, col.b, 0.0))
		sub_col = Color(acc.r, acc.g, acc.b, 0.98)
	else:
		u.draw_style_box(u._make_sb(Color(0.042, 0.060, 0.112, 0.64), Color(col.r * 0.58, col.g * 0.58, col.b * 0.58, 0.30), 10, 1), vr)
		sub_col = Color(0.68, 0.76, 0.88, 0.68)
		hot_col = Color(acc.r, acc.g, acc.b, 0.45)
		icon_alpha = 0.44

	var cx: float = vr.position.x + vr.size.x * 0.5
	var ic := Vector2(cx, vr.position.y + 23.0)
	u.draw_circle(ic, 11.5, Color(col.r * 0.28 + 0.03, col.g * 0.28 + 0.03, col.b * 0.28 + 0.07, 0.82 * icon_alpha))
	u.draw_arc(ic, 11.0, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.72 * icon_alpha), 1.3, true)
	_draw_skill_icon(ic, key, col, acc, icon_alpha)

	var hk: String = str(def.get("hotkey", "Q" if index == 0 else "E"))
	var kb := Rect2(vr.position.x + 3.5, vr.position.y + 3.5, 13.0, 13.0)
	u.draw_style_box(u._make_sb(Color(0.015, 0.030, 0.080, 0.90), Color(col.r, col.g, col.b, 0.52 if can or active else 0.25), 4, 1), kb)
	u._text_center_mid(kb.position.x + 6.5, kb.position.y + 6.5, hk, 8, hot_col, true)
	u._draw_text_fit_center(cx, vr.position.y + 47.0, sub_txt, 10 if cd > 0.0 else 9, sub_col, vr.size.x - 8.0, true)

	if _is_shaking(btn_id):
		_draw_shake_highlight(vr, 10)


func _draw_skill_tooltip(index: int, key: String) -> void:
	var rect: Rect2 = u.skill_rect(index)
	var def: Dictionary = Data.skill_def(key)
	var hk: String = str(def.get("hotkey", "Q" if index == 0 else "E"))
	var cd_max: float = float(def.get("cooldown", 0.0))
	var txt: String = "%s [%s] · %s（冷却 %ds）" % [str(def.get("name", key)), hk, str(def.get("short_desc", "")), int(round(cd_max))]
	var col: Color = def.get("color", UI.C.cyan)
	var fs: int = 10
	var w: float = minf(u._text_w(txt, fs) + 22.0, 560.0)
	var h: float = 24.0
	var x: float = clampf(rect.position.x + rect.size.x * 0.5 - w * 0.5, 10.0, Data.VIEW_SIZE.x - 10.0 - w)
	var y: float = u.dock_rect().position.y - 32.0
	var tr := Rect2(x, y, w, h)
	u.draw_style_box(u._make_sb(Color(0.030, 0.052, 0.100, 0.97), Color(col.r, col.g, col.b, 0.82), 8, 1, Color(0, 0, 0, 0.30), 5, Vector2(0, 2)), tr)
	u._draw_text_fit_center(tr.position.x + w * 0.5, tr.position.y + h * 0.5 + fs * 0.35, txt, fs, Color(0.95, 0.98, 1.0, 0.98), w - 14.0, true)


## v21：汇总当前局内各塔伤害行与总伤（供展开浮层动态高度与入口共用）
func _damage_drawer_summary() -> Dictionary:
	var stats_d = u._menu_view._game_get("stats", {})
	var raw_map = stats_d.get("damage_by_tower", {}) if (stats_d is Dictionary) else {}
	var rows: Array = []
	var total_dmg: float = 0.0
	if raw_map is Dictionary:
		for k in raw_map.keys():
			var dv: float = maxf(0.0, float(raw_map[k]))
			if dv > 0.0:
				total_dmg += dv
				rows.append({"type": str(k), "dmg": dv})
	rows.sort_custom(func(a, b): return float(a["dmg"]) > float(b["dmg"]))
	return {"rows": rows, "total": total_dmg}


func _damage_drawer_row_count() -> int:
	if u.game == null:
		return 0
	var rows: Array = _damage_drawer_summary()["rows"]
	return mini(rows.size(), 6)


## v22：右上 36×36 伤害榜迷你图标按钮 + 展开态轻量化下拉半透浮层
func _draw_damage_drawer() -> void:
	if u.game == null:
		return
	var c: Dictionary = UI.C
	var tr: Rect2 = u.damage_drawer_toggle_rect()
	var thov: bool = u._hover_id == "damage_drawer_toggle"
	var tstate: String = u._btn_state("damage_drawer_toggle", thov)
	UI.draw_icon_button(u, tr, tstate, u.damage_drawer_open, {"accent": c.cyan, "radius": 10, "alpha": u._cur_alpha})
	var eff_state: String = "hover" if (u.damage_drawer_open and tstate == "normal") else tstate
	var lift: float = float(UI.state_colors(eff_state, "default")["lift"])
	var vr := Rect2(tr.position.x, tr.position.y + lift, tr.size.x, tr.size.y)
	var active: bool = u.damage_drawer_open or thov
	# 居中 3 根迷你柱状图矢量图标（与顶栏其余图标视觉统一）
	var cx: float = vr.position.x + vr.size.x * 0.5
	var base_y: float = vr.position.y + vr.size.y * 0.5 + 7.5
	var bar_cols: Array = [c.cyan, c.gold, c.mint]
	var bar_hs: Array = [9.5, 14.5, 6.5]
	for bi in range(3):
		var bx: float = cx - 8.5 + float(bi) * 6.2
		var bh: float = float(bar_hs[bi])
		var bc: Color = bar_cols[bi] if active else Color(0.86, 0.94, 1.0, 0.88)
		u.draw_style_box(u._make_sb(Color(bc.r, bc.g, bc.b, (0.96 if active else 0.86) * u._cur_alpha), Color(0, 0, 0, 0), 2, 0), Rect2(bx, base_y - bh, 4.4, bh))

	if not u.damage_drawer_open:
		return
	var sum: Dictionary = _damage_drawer_summary()
	var rows: Array = sum["rows"]
	var total_dmg: float = float(sum["total"])
	var dr: Rect2 = u.damage_drawer_rect()
	u._glass_panel(dr, {"radius": 10, "level": 1, "accent": c.cyan, "alpha": 0.88 * u._cur_alpha, "glow": false})
	UI.draw_vgrad_rect(u, Rect2(dr.position.x + 4.0, dr.position.y + 2.0, dr.size.x - 8.0, 22.0), UI.a(c.cyan, 0.12), UI.a(c.cyan, 0.0))
	u._text_bold(Vector2(dr.position.x + 10.0, dr.position.y + 18.0), "实时输出构成", 10, Color(0.92, 0.98, 1.0, 0.98), 1)
	var tot_txt: String = "总伤 %s" % (_fmt_compact_dmg(total_dmg))
	u._text_right(dr.end.x - 10.0, dr.position.y + 18.0, tot_txt, 9, c.gold, true)
	u.draw_line(Vector2(dr.position.x + 9.0, dr.position.y + 25.0), Vector2(dr.end.x - 9.0, dr.position.y + 25.0), UI.a(c.cyan, 0.22), 1.0)
	if rows.is_empty():
		u._draw_text_fit_center(dr.position.x + dr.size.x * 0.5, dr.position.y + dr.size.y * 0.5 + 10.0, "开战后实时统计各细胞输出", 10, UI.a(c.text_dim, 0.92), dr.size.x - 18.0)
		return
	var max_dmg: float = maxf(1.0, float(rows[0]["dmg"]))
	var shown: int = mini(rows.size(), 6)
	var row_h: float = 20.0
	var y0: float = dr.position.y + 30.0
	for i in range(shown):
		var item: Dictionary = rows[i]
		var tk: String = str(item["type"])
		var dv: float = float(item["dmg"])
		var td: Dictionary = Data.TOWERS.get(tk, {})
		var tname: String = str(td.get("name", tk))
		var tcol: Color = td.get("color", c.cyan) if (td.get("color", null) is Color) else c.cyan
		var ry: float = y0 + float(i) * row_h
		var pct: int = int(round((dv / maxf(1.0, total_dmg)) * 100.0))
		u.draw_circle(Vector2(dr.position.x + 14.0, ry + 7.0), 3.1, tcol)
		u._draw_text_fit(Vector2(dr.position.x + 21.0, ry + 10.5), tname, 10, Color(0.92, 0.97, 1.0, 0.96), 58.0, true)
		var bar_r := Rect2(dr.position.x + 81.0, ry + 3.0, 66.0, 7.5)
		UI.draw_bar(u, bar_r, dv / max_dmg, tcol, {"radius": 4, "alpha": u._cur_alpha})
		var vt: String = "%s %d%%" % [_fmt_compact_dmg(dv), pct]
		u._text_right(dr.end.x - 9.0, ry + 10.5, vt, 9, Color(0.84, 0.93, 1.0, 0.92), true)


func _fmt_compact_dmg(v: float) -> String:
	if v >= 100000.0:
		return "%.0fk" % (v / 1000.0)
	if v >= 1000.0:
		return "%.1fk" % (v / 1000.0)
	return "%d" % int(round(v))


func _draw_enemy_hover_pill() -> void:
	var e: Dictionary = u._hovered_enemy
	if e.is_empty() or bool(e.get("_dead", false)):
		return
	var ep_v = e.get("pos", null)
	if not (ep_v is Vector2):
		return
	var ep: Vector2 = ep_v
	var kind: String = str(e.get("kind", "virus"))
	var edef: Dictionary = Data.ENEMIES.get(kind, Data.ENEMIES["virus"])
	var is_boss: bool = bool(edef.get("is_boss", false))
	var vkey: String = str(e.get("boss_variant", "")) if is_boss else ""
	var bv: Dictionary = Data.boss_variant_def(vkey) if vkey != "" else {}
	var title: String = str(bv.get("name", edef.get("name", kind))) if not bv.is_empty() else str(edef.get("name", kind))
	var col: Color = bv.get("color", edef.get("color", UI.C.cyan)) if not bv.is_empty() else edef.get("color", UI.C.cyan)
	var hp: int = maxi(0, int(ceil(float(e.get("hp", 0.0)))))
	var max_hp: int = maxi(1, int(round(float(e.get("max_hp", 1.0)))))
	var sh: int = maxi(0, int(ceil(float(e.get("shield", 0.0)))))
	var sh_max: int = maxi(0, int(round(float(e.get("shield_max", 0.0)))))
	var mkey: String = str(e.get("mutation", ""))
	var mdef: Dictionary = Data.mutation_def(mkey) if mkey != "" else {}
	var lines: Array = []
	var hp_line: String = "生命 %d/%d" % [hp, max_hp]
	if sh_max > 0:
		hp_line += " · 护盾 %d/%d" % [sh, sh_max]
	lines.append({"txt": hp_line, "col": Color(0.92, 0.97, 1.0, 0.96)})
	if not mdef.is_empty():
		var mcol: Color = mdef.get("color", UI.C.gold)
		var mname: String = str(mdef.get("name", mkey))
		var mdesc: String = str(mdef.get("desc", ""))
		var mline: String = ("变异·" + mdesc) if (mdesc.begins_with(mname + "：") or mdesc.begins_with(mname + ":")) else ("变异·%s：%s" % [mname, mdesc])
		lines.append({"txt": mline, "col": mcol.lerp(Color(1, 1, 1, 1), 0.30)})
	elif bool(edef.get("flying", false)):
		lines.append({"txt": "飞行单位 · 无视路障直扑器官", "col": Color(0.76, 0.92, 1.0, 0.94)})
	elif str(edef.get("desc", "")) != "":
		lines.append({"txt": str(edef.get("desc", "")), "col": UI.a(UI.C.text_sub, 0.95)})
	var debuffs: Array = []
	if float(e.get("slow_timer", 0.0)) > 0.0:
		debuffs.append("减速")
	if float(e.get("vulnerable_timer", 0.0)) > 0.0:
		debuffs.append("易伤")
	if float(e.get("poison_timer", 0.0)) > 0.0:
		debuffs.append("中毒")
	if float(e.get("burn_timer", 0.0)) > 0.0:
		debuffs.append("灼烧")
	if not debuffs.is_empty():
		lines.append({"txt": "状态：" + " · ".join(debuffs), "col": Color(1.0, 0.86, 0.48, 0.95)})

	var w: float = 216.0
	for ln in lines:
		w = maxf(w, minf(272.0, u._text_w(str(ln["txt"]), 10) + 24.0))
	var h: float = 28.0 + float(lines.size()) * 15.0 + 8.0
	var rad: float = float(e.get("radius", 14.0))
	var x: float = clampf(ep.x - w * 0.5, 10.0, Data.VIEW_SIZE.x - 10.0 - w)
	var y: float = ep.y - rad - h - 18.0
	if y < Data.FIELD_TOP + 8.0:
		y = minf(Data.FIELD_BOTTOM - h - 8.0, ep.y + rad + 16.0)
	var rect := Rect2(round(x), round(y), round(w), round(h))
	u._glass_panel(rect, {"radius": 10, "level": 0, "accent": col, "alpha": 0.95})
	u.draw_circle(Vector2(rect.position.x + 12.0, rect.position.y + 14.0), 3.6, col)
	u._draw_text_fit(Vector2(rect.position.x + 21.0, rect.position.y + 18.0), title, 12, Color(0.96, 0.99, 1.0, 0.98), rect.size.x - 32.0, true)
	for i in range(lines.size()):
		var ln2: Dictionary = lines[i]
		u._draw_text_fit(Vector2(rect.position.x + 12.0, rect.position.y + 34.0 + float(i) * 15.0), str(ln2["txt"]), 10, ln2["col"], rect.size.x - 24.0)
