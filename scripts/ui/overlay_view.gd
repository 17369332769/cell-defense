extends RefCounted
## 细胞阵地 —— 浮层视图（波次预告 / Boss 警告 / 新手引导 / 暂停设置 / 战报结算）。
const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")

var u  # host UI (scripts/ui.gd Node2D)


func _init(host = null) -> void:
	u = host

## 由滑条水平位置换算音量（两端 4px 吸附 0/1，中间保留 2 位小数）并发出对应信号
func _apply_volume_from_x(kind: String, x: float, preview_sfx: bool) -> void:
	var rect: Rect2 = u.pause_music_slider_rect() if kind == "music" else u.pause_sfx_slider_rect()
	var v: float = clampf((x - rect.position.x) / maxf(1.0, rect.size.x), 0.0, 1.0)
	if x <= rect.position.x + 4.0:
		v = 0.0
	elif x >= rect.end.x - 4.0:
		v = 1.0
	else:
		v = snappedf(v, 0.01)
	if kind == "music":
		u.music_volume = v
		u.music_volume_changed.emit(u.music_volume)
	else:
		u.sfx_volume = v
		u.sfx_volume_changed.emit(u.sfx_volume)
		if preview_sfx:
			u._sfx("click")


## 下一波的完整预告数据（绘制横幅与测试共用）
func _next_wave_preview() -> Dictionary:
	var next_n: int = (int(u._menu_view._game_get("wave", 0)) + 1) if u.game != null else 1
	var wdef: Dictionary = Data.wave_def(next_n)
	var mkey: String = str(wdef.get("mutation", ""))
	var raw_minfo = wdef.get("mutation_info", {})
	var minfo: Dictionary = raw_minfo if raw_minfo is Dictionary else {}
	if not wdef.has("mutation"):
		mkey = Data.mutation_for_wave(next_n)
	if minfo.is_empty() and mkey != "":
		minfo = Data.mutation_def(mkey)
	if mkey == "" and not minfo.is_empty():
		mkey = str(minfo.get("key", ""))
	var has_boss: bool = false
	var kinds: Array = []
	for g in wdef.get("groups", []):
		var kind: String = str(g.get("kind", ""))
		if not kinds.has(kind):
			kinds.append(kind)
		if bool(Data.ENEMIES.get(kind, {}).get("is_boss", false)) or kind == "boss":
			has_boss = true
	var is_final: bool = u._menu_view._current_mode() == "normal" and next_n == Data.TOTAL_WAVES
	# v14b：首领波按波次取 4 档 Boss 变体（非 Boss 波为空字典）
	var boss_variant: Dictionary = Data.boss_variant_for_wave(next_n) if has_boss else {}
	var boss_variant_name: String = str(boss_variant.get("name", "超级细菌"))
	var warn_text: String = ""
	if is_final:
		if has_boss:
			warn_text = "最终波 · 首领「%s」来袭！" % boss_variant_name
		else:
			warn_text = "最终波 · 最后一战！"
	elif has_boss:
		warn_text = "首领波 · 「%s」来袭！" % boss_variant_name
	var mutation_label: String = ""
	if mkey != "" and not minfo.is_empty():
		var mname: String = str(minfo.get("name", mkey))
		var mshort: String = str(minfo.get("short", ""))
		mutation_label = "变异 · %s：%s" % [mname, mshort] if mshort != "" else "变异 · %s" % mname
	var counter_text: String = str(minfo.get("counter", ""))
	if counter_text != "":
		counter_text = "应对：" + counter_text
	var mcolor: Color = minfo.get("color", Data.PALETTE["accent"]) if not minfo.is_empty() else Data.PALETTE["accent"]
	return {
		"wave": next_n,
		"wdef": wdef,
		"kinds": kinds,
		"mutation_key": mkey,
		"mutation_info": minfo,
		"mutation_color": mcolor,
		"mutation_label": mutation_label,
		"counter_text": counter_text,
		"has_boss": has_boss,
		"boss_variant": boss_variant,
		"is_final": is_final,
		"warning_text": warn_text,
		"ability_line": _banner_ability_line(kinds),
	}


## v16：贴顶栏极简细条高度 —— 默认单行 34px；仅「变异 + 应对提示」同时存在时底部加一行 16px（总高 50px）
func _ready_banner_height(pv: Dictionary) -> float:
	if str(pv.get("mutation_label", "")) != "" and str(pv.get("counter_text", "")) != "":
		return 50.0
	return 34.0


## v16：横幅矩形 —— 宽 800 水平居中、紧贴顶栏下方 4px（x=176, y=60；最高底边 110 不压第 2~11 行）
func ready_banner_rect() -> Rect2:
	var pv: Dictionary = _next_wave_preview()
	return Rect2(176, 60, 800, _ready_banner_height(pv))


## v16：右侧 × 手动关闭按钮（固定相对位置；点击/hover 需结合 ready_banner_visible() 判断）
func ready_banner_close_rect() -> Rect2:
	var r: Rect2 = ready_banner_rect()
	return Rect2(r.end.x - 28.0, r.position.y + 6.0, 22.0, 22.0)


## 预告条可见条件：准备期且未暂停/无 Boss 警告；选塔时自动收起；本波手动 × 关闭后保持隐藏
func ready_banner_visible() -> bool:
	if u.game == null:
		return false
	if str(u.game.state) != "ready":
		return false
	if u.pause_menu_open or u._boss_warn_t > 0.0:
		return false
	if not u.selected_tower.is_empty():
		return false
	if u._banner_dismissed_wave == int(u.game.wave):
		return false
	return true


## 敌人能力白话标签（单一主标签；boss 的护盾标签见 enemy_ability_tags）
func enemy_ability_tag(kind: String) -> String:
	match kind:
		"aerosol", "phage":
			return "飞行"
		"shield":
			return "护盾"
		"splitter":
			return "分裂"
		"sprinter":
			return "冲刺"
		"boss":
			return "首领·召唤·狂暴"
	return ""


## 敌人全部能力标签（boss 同时拥有护盾）
func enemy_ability_tags(kind: String) -> Array:
	match kind:
		"aerosol", "phage":
			return ["飞行"]
		"shield":
			return ["护盾"]
		"splitter":
			return ["分裂"]
		"sprinter":
			return ["冲刺"]
		"boss":
			return ["护盾", "首领·召唤·狂暴"]
	return []


## 预告条底部紧凑能力图例：例如 “飞行：飞沫、噬菌体 · 护盾：护盾菌、超级细菌 · 首领·召唤·狂暴：超级细菌”
func _banner_ability_line(kinds: Array) -> String:
	var tag_order: Array = ["飞行", "护盾", "分裂", "冲刺", "首领·召唤·狂暴"]
	var by_tag: Dictionary = {}
	for t in tag_order:
		by_tag[t] = []
	for kind in kinds:
		var k: String = str(kind)
		var nm: String = str(Data.ENEMIES.get(k, {}).get("name", k))
		for tg in enemy_ability_tags(k):
			var tkey: String = str(tg)
			if not by_tag.has(tkey):
				by_tag[tkey] = []
			if not (by_tag[tkey] as Array).has(nm):
				(by_tag[tkey] as Array).append(nm)
	var parts: Array = []
	for t in tag_order:
		var names: Array = by_tag.get(t, [])
		if not names.is_empty():
			parts.append("%s：%s" % [t, "、".join(names)])
	return " · ".join(parts)


## 当前波变异（战斗中显示；字段缺失时按波次号回退推导）
func _current_mutation_info() -> Dictionary:
	if u.game == null:
		return {}
	var raw_key = u.game.get("wave_mutation")
	var raw_info = u.game.get("wave_mutation_info")
	var key: String = str(raw_key) if raw_key != null else ""
	if raw_key == null:
		key = Data.mutation_for_wave(int(u._menu_view._game_get("wave", 0)))
	var info: Dictionary = raw_info if raw_info is Dictionary else {}
	if info.is_empty() and key != "":
		info = Data.mutation_def(key)
	return info


## 当前波变异短标签 “名字 · short”（无变异返回空串）
func current_mutation_short_text() -> String:
	var info: Dictionary = _current_mutation_info()
	if info.is_empty():
		return ""
	var nm: String = str(info.get("name", info.get("key", "")))
	var sh: String = str(info.get("short", ""))
	if sh != "":
		return "%s · %s" % [nm, sh]
	return nm


## v16：细条敌人构成行 —— 迷你头像直径（普通 16px / Boss 20px）
func _banner_enemy_icon_size(is_boss: bool) -> float:
	return 20.0 if is_boss else 16.0


## v16：敌人构成行自适应布局（max_w 可传入主行真实剩余宽度；单参默认 492 兼容旧测试）
func banner_enemy_layout(segs: Array, max_w: float = 492.0) -> Dictionary:
	var cfgs: Array = [[13, 14, 22.0], [13, 14, 10.0], [11, 12, 8.0]]
	var fs: int = 13
	var bfs: int = 14
	var gap: float = 22.0
	var total_w: float = 0.0
	var fit_found: bool = false
	var last_ci: int = cfgs.size() - 1
	for ci in range(cfgs.size()):
		var c: Array = cfgs[ci]
		fs = int(c[0])
		bfs = int(c[1])
		gap = float(c[2])
		total_w = 0.0
		for sgi in segs:
			var boss: bool = bool(sgi.get("boss", false))
			total_w += _banner_enemy_icon_size(boss) + 5.0 + u._text_w(str(sgi.get("text", "")), bfs if boss else fs)
		total_w += gap * maxf(0.0, float(segs.size() - 1))
		if total_w <= max_w or ci == last_ci:
			fit_found = total_w <= max_w
			break
	var n_show: int = segs.size()
	if not fit_found:
		total_w = 0.0
		n_show = 0
		for sgi in segs:
			var boss2: bool = bool(sgi.get("boss", false))
			var sw: float = u._text_w(str(sgi.get("text", "")), bfs if boss2 else fs)
			var add_w: float = _banner_enemy_icon_size(boss2) + 5.0 + sw + (gap if n_show > 0 else 0.0)
			if total_w + add_w + gap + u._text_w("…", fs) > max_w:
				break
			total_w += add_w
			n_show += 1
		if n_show == 0:
			n_show = 1
			var s0: Dictionary = segs[0]
			var b0: bool = bool(s0.get("boss", false))
			total_w = _banner_enemy_icon_size(b0) + 5.0 + u._text_w(str(s0.get("text", "")), bfs if b0 else fs)
		total_w += gap + u._text_w("…", fs)
	return {"total_w": minf(total_w, max_w), "n_show": n_show, "fs": fs, "bfs": bfs, "gap": gap, "fit": fit_found}


## v9：波次预告迷你 3D 敌人头像（深色圆托底 + 主题色细边 + 透明精灵；Boss 按变体取独立形态头像；缺图回退彩色圆点）
func _draw_banner_enemy_icon(center: Vector2, radius: float, kind: String, col: Color, is_boss: bool = false, boss_variant_key: String = "") -> void:
	var r: float = maxf(radius, 4.0)
	if is_boss:
		# Boss：变体主题色微光
		u.draw_circle(center, r * 1.48, Color(col.r, col.g, col.b, 0.22 * u._cur_alpha))
		u.draw_circle(center, r * 1.20, Color(col.r, col.g, col.b, 0.22 * u._cur_alpha))
	u.draw_circle(center, r * 1.06, Color(0.024, 0.040, 0.100, 0.92 * u._cur_alpha))
	var tex: Texture2D = UI.boss_variant_art(boss_variant_key) if is_boss else UI.enemy_art(kind)
	if tex != null:
		var s: float = r * 2.2
		var trect := Rect2(center.x - s * 0.5, center.y - s * 0.5, s, s)
		u.draw_texture_rect(tex, trect, false, Color(1.08, 1.08, 1.12, u._cur_alpha))
		u.draw_arc(center, r * 1.04, 0.0, TAU, 24, u._a(col, 0.86), 1.2, true)
	else:
		# 缺图 / 无缓存环境：回退原彩色小圆点
		u.draw_circle(center, r * 0.62, u._a(col, 0.96))
		u.draw_circle(center + Vector2(-r * 0.22, -r * 0.22), r * 0.22, Color(1, 1, 1, 0.55 * u._cur_alpha))
		u.draw_arc(center, r * 1.04, 0.0, TAU, 24, u._a(col, 0.68), 1.2, true)


## v16：预告细条主行布局（左侧标题/分隔线/警示与变异胶囊、右侧敌人区、× 关闭按钮；绘制与测试共用）
func banner_row_layout(pv: Dictionary, rect: Rect2) -> Dictionary:
	var row_cy: float = rect.position.y + 17.0
	var close_r := Rect2(rect.end.x - 28.0, rect.position.y + 6.0, 22.0, 22.0)
	var x: float = rect.position.x + 14.0
	var next_n: int = int(pv.get("wave", (int(u._menu_view._game_get("wave", 0)) + 1)))
	var title: String = "第 %d 波" % next_n
	var title_x: float = x
	x += u._text_w(title, 14) + 8.0
	var sep_x: float = x
	x += 12.0
	var warn_rect := Rect2()
	var warn_text: String = ""
	var wtxt_in: String = str(pv.get("warning_text", ""))
	if wtxt_in != "":
		var wlabel: String = wtxt_in
		if bool(pv.get("has_boss", false)):
			wlabel = "最终波·首领" if bool(pv.get("is_final", false)) else "首领波"
		var wf: Array = u._fit_text(wlabel, 11, 120.0)
		warn_text = str(wf[0])
		warn_rect = Rect2(x, row_cy - 10.0, u._text_w(warn_text, 11) + 16.0, 20.0)
		x = warn_rect.end.x + 8.0
	var mut_dot := Vector2.ZERO
	var mut_rect := Rect2()
	var mut_text: String = ""
	var mlabel: String = str(pv.get("mutation_label", ""))
	if mlabel != "":
		mut_dot = Vector2(x + 4.0, row_cy)
		var mf: Array = u._fit_text(mlabel, 10, 150.0)
		mut_text = str(mf[0])
		mut_rect = Rect2(x + 12.0, row_cy - 10.0, u._text_w(mut_text, 10) + 16.0, 20.0)
		x = mut_rect.end.x + 8.0
	var en_x0: float = x
	var en_x1: float = close_r.position.x - 10.0
	return {
		"row_cy": row_cy, "close_rect": close_r,
		"title_x": title_x, "title_text": title, "sep_x": sep_x,
		"warn_rect": warn_rect, "warn_text": warn_text,
		"mut_dot": mut_dot, "mut_rect": mut_rect, "mut_text": mut_text,
		"enemies_x0": en_x0, "enemies_x1": en_x1, "avail_w": maxf(80.0, en_x1 - en_x0),
	}


func _draw_ready_banner() -> void:
	var pal: Dictionary = Data.PALETTE
	var pv: Dictionary = _next_wave_preview()
	var rect: Rect2 = ready_banner_rect()
	var cx: float = rect.position.x + rect.size.x * 0.5
	var a: float = u._cur_alpha
	var lay: Dictionary = banner_row_layout(pv, rect)
	var row_cy: float = float(lay["row_cy"])
	var close_r: Rect2 = lay["close_rect"]

	# v16：轻透深蓝玻璃细条（圆角 10、半透深底 ~0.84、细亮顶边线，不画厚重投影）
	u.draw_style_box(u._make_sb(Color(0.030, 0.048, 0.100, 0.84 * a), u._a(pal.accent, 0.34), 10, 1, Color(0, 0, 0, 0), 0, Vector2.ZERO), rect)
	u.draw_line(Vector2(rect.position.x + 12.0, rect.position.y + 1.2), Vector2(rect.end.x - 12.0, rect.position.y + 1.2), Color(0.76, 0.95, 1.0, 0.26 * a), 1.0, true)

	# ── 左侧：第 X 波 · [首领/最终波红胶囊] [彩色变异胶囊] ──
	u._text_bold(Vector2(float(lay["title_x"]), row_cy + 14.0 * 0.35), str(lay["title_text"]), 14, Color(0.90, 0.98, 1.0, 0.98), 1)
	u.draw_line(Vector2(float(lay["sep_x"]), row_cy - 6.0), Vector2(float(lay["sep_x"]), row_cy + 6.0), u._a(pal.accent, 0.42), 1.2, true)

	var warn_rect: Rect2 = lay["warn_rect"]
	if warn_rect.size.x > 0.0:
		u._badge(warn_rect.position, str(lay["warn_text"]), pal.danger, 11, false, false, 8.0, 20.0)

	var mcol_raw = pv.get("mutation_color", pal.accent)
	var mcol: Color = mcol_raw if mcol_raw is Color else pal.accent
	var mut_rect: Rect2 = lay["mut_rect"]
	if mut_rect.size.x > 0.0:
		# 彩色小圆点 + 变异胶囊（高 20px）
		var mdot: Vector2 = lay["mut_dot"]
		u.draw_circle(mdot, 3.0, mcol)
		u.draw_circle(mdot + Vector2(-0.8, -0.8), 1.1, Color(1, 1, 1, 0.55 * a))
		u._badge(mut_rect.position, str(lay["mut_text"]), mcol, 10, true, true, 8.0, 20.0)

	# ── 右侧剩余空间：迷你 3D 敌人头像 × 数量（按 avail_w 自适应压缩/截断）──
	var wdef: Dictionary = pv.get("wdef", {})
	var groups: Array = wdef.get("groups", [])
	var order: Array = []
	var counts: Dictionary = {}
	for g in groups:
		var kind: String = str(g.get("kind", ""))
		if not counts.has(kind):
			counts[kind] = 0
			order.append(kind)
		counts[kind] = int(counts[kind]) + int(g.get("count", 0))
	if not order.is_empty():
		var segs: Array = []
		var raw_bv = pv.get("boss_variant", {})
		var bv: Dictionary = raw_bv if raw_bv is Dictionary else {}
		for kind2 in order:
			var edef: Dictionary = Data.ENEMIES.get(kind2, {})
			var nm: String = str(edef.get("name", kind2))
			var is_boss: bool = bool(edef.get("is_boss", false))
			var ecol: Color = edef.get("color", pal.text)
			if is_boss:
				ecol = pal.danger
				if not bv.is_empty():
					nm = str(bv.get("name", nm))
					var bvc = bv.get("color", null)
					if bvc is Color:
						ecol = bvc
			var bv_key: String = str(bv.get("key", "")) if is_boss else ""
			segs.append({"kind": kind2, "text": "%s ×%d" % [nm, int(counts[kind2])], "color": ecol, "boss": is_boss, "boss_variant": bv_key})
		var avail_w: float = float(lay["avail_w"])
		var elay: Dictionary = banner_enemy_layout(segs, avail_w)
		var fs: int = int(elay["fs"])
		var bfs: int = int(elay["bfs"])
		var gap: float = float(elay["gap"])
		var n_show: int = int(elay["n_show"])
		var ex: float = float(lay["enemies_x0"])
		for i in range(n_show):
			var sgi: Dictionary = segs[i]
			var sboss: bool = bool(sgi.get("boss", false))
			var sfs: int = bfs if sboss else fs
			var scol: Color = sgi["color"]
			var stxt: String = str(sgi["text"])
			var sw2: float = u._text_w(stxt, sfs)
			var icon_d: float = _banner_enemy_icon_size(sboss)
			_draw_banner_enemy_icon(Vector2(ex + icon_d * 0.5, row_cy), icon_d * 0.5, str(sgi.get("kind", "")), scol, sboss, str(sgi.get("boss_variant", "")))
			var tx: float = ex + icon_d + 5.0
			var base_y: float = row_cy + float(sfs) * 0.35
			if sboss:
				u._text_bold(Vector2(tx, base_y), stxt, sfs, scol, 1)
			else:
				u._text(Vector2(tx, base_y), stxt, sfs, scol)
			ex += icon_d + 5.0 + sw2 + gap
		if n_show < segs.size():
			u._text(Vector2(ex, row_cy + float(fs) * 0.35), "…", fs, pal.text_dim)

	# ── 最右侧 × 关闭按钮（悬停泛红/高亮）──
	var hov: bool = u._hover_id == "ready_banner_close"
	var cstate: String = u._btn_state("ready_banner_close", hov)
	var cvr: Rect2 = close_r
	if cstate == "pressed":
		cvr.position.y += 1.0
	u._chip(cvr, UI.C.red if hov else pal.text_dim, false, hov, hov, 7)
	UI.draw_icon(u, "cross", cvr.get_center(), 9.0, Color(1.0, 0.88, 0.90, 0.98 * a) if hov else Color(0.82, 0.88, 0.96, 0.82 * a))

	# ── 可选第 2 行：变异应对提示（仅 mlabel 且 counter_text 同时存在；总高 50）──
	var mlabel: String = str(pv.get("mutation_label", ""))
	var counter_text: String = str(pv.get("counter_text", ""))
	if mlabel != "" and counter_text != "":
		u._draw_text_fit_center(cx, rect.position.y + 44.0, counter_text, 10, u._a(mcol, 0.92), rect.size.x - 32.0)


# ── Boss 警告横幅 ───────────────────────────────────────

func _draw_boss_warning() -> void:
	var rect: Rect2 = u.BOSS_WARN_RECT
	# 淡入 0.25s / 淡出 0.5s
	var elapsed: float = u.BOSS_WARN_DURATION - u._boss_warn_t
	var env: float = clampf(elapsed / 0.25, 0.0, 1.0)
	if u._boss_warn_t < 0.5:
		env = minf(env, clampf(u._boss_warn_t / 0.5, 0.0, 1.0))
	if env <= 0.0:
		return
	var pulse: float = 0.5 + 0.5 * sin(u._time * 8.0)
	# v14b：按 Boss 变体取主题色（缺省回退旧版红/金配色）
	var bv: Dictionary = Data.boss_variant_def(u._boss_warn_variant)
	var main_col: Color = Color(1.0, 0.22, 0.30, 1.0)
	var accent_col: Color = Color(1.0, 0.50, 0.50, 1.0)
	if not bv.is_empty():
		var raw_main = bv.get("color", null)
		if raw_main is Color:
			main_col = raw_main
		var raw_acc = bv.get("accent", null)
		if raw_acc is Color:
			accent_col = raw_acc
	# 深色底框保持高对比度，仅叠入少量变体主色；边框 / 外发光 / 顶部高亮条融入变体配色
	var bg_col := Color(0.14 + main_col.r * 0.06, 0.028 + main_col.g * 0.02, 0.058 + main_col.b * 0.03, 0.93 * env)
	var warn_sb := UI.make_sb(
		bg_col,
		Color(main_col.r, main_col.g, main_col.b, (0.68 + 0.32 * pulse) * env),
		14, 2,
		Color(main_col.r, main_col.g, main_col.b, (0.28 + 0.24 * pulse) * env),
		14 + int(6.0 * pulse), Vector2(0, 4)
	)
	u.draw_style_box(warn_sb, rect)
	UI.draw_top_highlight(u, rect, 14, 0.55 * env)
	u.draw_rect(Rect2(rect.position.x + 26, rect.position.y, rect.size.x - 52, 2), Color(accent_col.r, accent_col.g, accent_col.b, (0.45 + 0.40 * pulse) * env))

	var cx: float = rect.position.x + rect.size.x * 0.5
	var bname: String = str(bv.get("name", "超级细菌")) if not bv.is_empty() else "超级细菌"
	var title: String = "%s来袭！" % bname
	var icon_w: float = 26.0
	var gap: float = 10.0
	var fitted_title: Array = u._fit_text(title, 25, rect.size.x - icon_w - gap - 44.0)
	var title_txt: String = str(fitted_title[0])
	var title_size: int = int(fitted_title[1])
	var tw: float = u._text_w(title_txt, title_size)
	var total_w: float = icon_w + gap + tw
	var start_x: float = cx - total_w * 0.5
	u._hud_view._draw_warn_triangle(Vector2(start_x + 12.0, rect.position.y + 22.0), 11.0, Color(accent_col.r, accent_col.g, accent_col.b, env))
	var tx: float = start_x + icon_w + gap
	var font: Font = u._ui_font()
	u.draw_string_outline(font, Vector2(tx, rect.position.y + 30.0), title_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 8, Color(main_col.r, main_col.g, main_col.b, 0.38 * env))
	u._text_bold(Vector2(tx, rect.position.y + 30.0), title_txt, title_size, Color(1.0, 0.92, 0.72, env), 2)
	# 副标题：变体机制一句（_fit_text 自适应，绝不越界）
	var sub_txt: String = str(bv.get("subtitle", "它会召唤援军，并在残血时狂暴")) if not bv.is_empty() else "它会召唤援军，并在残血时狂暴"
	u._draw_text_fit_center(cx, rect.position.y + 49.0, sub_txt, 12, Color(1.0, 0.86, 0.80, 0.94 * env), rect.size.x - 40.0)


# ── 标题页（v15 方案 A：极简电影主屏 → 单图轮播备战弹窗）──────

func _draw_pause_overlay() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	u.draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y), Color(0.012, 0.020, 0.065, 0.66))
	u._cur_alpha = u._hud_view._anim_alpha("pause")
	u.draw_set_transform(Vector2(0.0, u._hud_view._anim_slide("pause")))
	u._glass_panel(u.PAUSE_PANEL_RECT, {"radius": 16, "level": 1, "accent": UI.C.cyan, "glow": true})
	var py: float = u.PAUSE_PANEL_RECT.position.y
	u.draw_style_box(u._make_sb(u._a(UI.C.cyan, 0.85), u._a(UI.C.cyan, 0.0), 2, 0), Rect2(cx - 24, py + 14, 48, 3))
	# v10：顶部留白加大，右上角手册入口（y=134~162）与标题大字（基线 py+74）清晰分离
	UI.draw_icon(u, "settings", Vector2(cx - 82, py + 62), 18.0, UI.a(UI.C.cyan, 0.72))
	u._text_center(cx, py + 74, "游戏菜单", UI.FONT_SIZE.panel_title + 10, Color(0.93, 0.98, 1.0), true)
	u._text_center(cx, py + 98, "可调整音量 / 查看手册 / 返回战场", 12, UI.a(UI.C.text_sub, 0.92))
	u._menu_view._draw_codex_button(u.codex_button_rect())
	u._menu_view._draw_action_button(u.PAUSE_RESUME_RECT, "继续游戏 (P)", u._hover_id == "resume", true, 19, "resume", "play")
	u._menu_view._draw_action_button(u.PAUSE_RESTART_RECT, "重新开始", u._hover_id == "pause_restart", false, 19, "pause_restart", "restart")
	u._menu_view._draw_action_button(u.PAUSE_BACK_RECT, "返回标题", u._hover_id == "pause_back", false, 19, "pause_back", "home")
	# v7：分轨音量滑条
	_draw_volume_row(u.pause_music_slider_rect(), "背景音乐", u.music_volume, UI.C.cyan, "music", u._pause_drag == "music")
	_draw_volume_row(u.pause_sfx_slider_rect(), "战斗音效", u.sfx_volume, UI.C.gold, "sfx", u._pause_drag == "sfx")
	# v19：伤害飘字精简开关 + 出波节奏切换
	_draw_pause_pref_row("伤害飘字", 523.0, ["完整", "仅重击", "关闭"], ["all", "heavy", "off"], str(u.damage_number_mode), "pause_dmg", UI.C.cyan, true)
	var cur_wm: String = str(u._menu_view._game_get("wave_auto_mode", "auto"))
	_draw_pause_pref_row("出波节奏", 553.0, ["自动 4s", "极速连波", "手动开波"], ["auto", "fast", "manual"], cur_wm, "pause_wave", UI.C.mint, false)
	u._draw_text_fit_center(cx, u.PAUSE_PANEL_RECT.end.y - 14.0, u.PAUSE_HOTKEY_HINT, 10, UI.a(UI.C.text_dim, 0.88), u.PAUSE_PANEL_RECT.size.x - 40.0)
	u.draw_set_transform(Vector2.ZERO)
	u._cur_alpha = 1.0


## v19：暂停页 3 段式光学偏好切换行
func _draw_pause_pref_row(label: String, cy: float, names: Array, keys: Array, current: String, id_prefix: String, accent: Color, is_dmg: bool) -> void:
	u._text_left_mid(426.0, cy, label, 11, Color(0.86, 0.93, 1.0, 0.94), true)
	for i in range(3):
		var r: Rect2 = u.pause_dmg_mode_rect(i) if is_dmg else u.pause_wave_mode_rect(i)
		var bid: String = "%s_%d" % [id_prefix, i]
		var active: bool = current == str(keys[i])
		var hovered: bool = u._hover_id == bid
		u._chip(r, accent, active, hovered, active or hovered, 7)
		var tc: Color = Color(0.98, 1.0, 1.0, 0.98) if active else (Color(0.92, 0.96, 1.0, 0.95) if hovered else UI.a(UI.C.text_sub, 0.90))
		u._draw_text_fit_center(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5 + 3.5, str(names[i]), 10, tc, r.size.x - 8.0, active)


## v7：一行暂停页音量滑条（左侧标签 + 轨道/填充/圆钮 + 右侧百分比）
func _draw_volume_row(rect: Rect2, label: String, value: float, accent: Color, slider_id: String, dragging: bool) -> void:
	var hovered: bool = u._hover_id == slider_id or dragging
	var cy: float = rect.position.y + rect.size.y * 0.5
	var v: float = clampf(value, 0.0, 1.0)
	u._text_left_mid(rect.position.x - 64.0, cy, label, 11, Color(0.86, 0.93, 1.0, 0.94), true)
	var track_h: float = 8.0
	var track := Rect2(rect.position.x, cy - track_h * 0.5, rect.size.x, track_h)
	u.draw_style_box(u._make_sb(Color(0.03, 0.05, 0.13, 0.90 * u._cur_alpha), Color(0.49, 0.60, 0.78, 0.32 * u._cur_alpha), 4, 1, Color(0, 0, 0, 0.25 * u._cur_alpha), 2, Vector2(0, 1)), track)
	if v > 0.001:
		var fill_w: float = maxf(track_h, track.size.x * v)
		var fill := Rect2(track.position.x, track.position.y + 1.0, fill_w, track.size.y - 2.0)
		u.draw_style_box(u._make_sb(Color(accent.r, accent.g, accent.b, 0.30 * u._cur_alpha), Color(0, 0, 0, 0), 3, 0, u._a(accent, 0.22 + (0.16 if hovered else 0.0)), 6, Vector2(0, 0)), fill)
		u.draw_style_box(u._make_sb(Color(accent.r, accent.g, accent.b, 0.88 * u._cur_alpha), u._a(accent.lerp(Color(1, 1, 1, 1), 0.35), 0.90), 3, 0), fill)
		if fill.size.y > 4.0:
			u.draw_line(Vector2(fill.position.x + 3.0, fill.position.y + 1.5), Vector2(fill.end.x - 3.0, fill.position.y + 1.5), Color(1, 1, 1, 0.30 * u._cur_alpha), 1.0, true)
	var knob := Vector2(track.position.x + track.size.x * v, cy)
	var kr: float = 6.5 if hovered else 5.5
	u.draw_circle(knob, kr + 4.0, u._a(accent, 0.16 + (0.14 if hovered else 0.0)))
	u.draw_circle(knob, kr, Color(0.96, 0.99, 1.0, 0.98 * u._cur_alpha))
	u.draw_arc(knob, kr, 0.0, TAU, 24, u._a(accent, 0.95), 1.8, true)
	var pct_txt: String = "%d%%" % int(round(v * 100.0))
	u._text_right(rect.end.x + 46.0, cy + 4.0, pct_txt, 11, accent.lerp(Color(1, 1, 1, 1), 0.30 if hovered else 0.0), true)


# ── v17：战术暂停轻提示 + Boss 顶部大血条 ──────────────

## v17：战术暂停轻量状态提示（点击 100% 穿透，不拦截任何操作）
func _draw_tactical_pause_pill() -> void:
	if u.game == null:
		return
	var txt: String = "已暂停 · 可自由布阵与升级 · 按 P 或点 ▶ 继续"
	var fs: int = 11
	var w: float = u._text_w(txt, fs) + 46.0
	var h: float = 22.0
	var rect := Rect2(Data.VIEW_SIZE.x * 0.5 - w * 0.5, 532.0, w, h)
	u._chip(rect, UI.C.cyan, false, false, true, 11)
	UI.draw_icon(u, "play", Vector2(rect.position.x + 15.0, rect.position.y + h * 0.5), 8.0, Color(0.62, 0.95, 1.0, u._cur_alpha))
	u._text_left_mid(rect.position.x + 25.0, rect.position.y + h * 0.5, txt, fs, Color(0.90, 0.98, 1.0, 0.96), true)


## v17：Boss 顶部大血条几何（居中紧贴顶栏下方，仅高 28px；与准备期细条同槽位天然互斥）
func boss_bar_rect() -> Rect2:
	return Rect2(306.0, 60.0, 540.0, 28.0)


## v17：Boss 顶部血条可见性：战斗中、无 Boss 警告、未开菜单/手册且存在存活 Boss
func boss_bar_visible() -> bool:
	if u.game == null:
		return false
	if str(u.game.state) != "fighting":
		return false
	if u.pause_menu_open or u.codex_open or u._boss_warn_t > 0.0:
		return false
	return not _primary_boss_info().is_empty()


func _normalize_boss_info(src: Dictionary, count: int) -> Dictionary:
	var vkey: String = str(src.get("boss_variant", src.get("variant", "")))
	var vdef: Dictionary = Data.boss_variant_def(vkey) if vkey != "" else {}
	var is_boss_like: bool = bool(src.get("is_boss", false)) or str(src.get("kind", "")) == "boss" or vkey != ""
	if vdef.is_empty() and is_boss_like:
		var wave_n: int = int(u._menu_view._game_get("wave", 0))
		if wave_n > 0:
			vdef = Data.boss_variant_for_wave(wave_n)
	var fallback_def: Dictionary = Data.ENEMIES.get("boss", {})
	var nm: String = str(src.get("name", ""))
	if nm == "":
		nm = str(vdef.get("name", fallback_def.get("name", "超级细菌")))
	var hp: float = maxf(0.0, float(src.get("hp", 0.0)))
	var max_hp: float = maxf(1.0, float(src.get("max_hp", hp)))
	var shield: float = maxf(0.0, float(src.get("shield", 0.0)))
	var max_shield_raw = src.get("max_shield", src.get("shield_max", shield))
	var max_shield: float = maxf(shield, float(max_shield_raw))
	var col_raw = src.get("color", null)
	if not (col_raw is Color):
		col_raw = vdef.get("color", fallback_def.get("color", Data.PALETTE["danger"]))
	var acc_raw = src.get("accent", null)
	if not (acc_raw is Color):
		acc_raw = vdef.get("accent", fallback_def.get("accent", Data.PALETTE["accent"]))
	var th_src = src.get("summon_thresholds", null)
	var summon_ths: Array = []
	if th_src is Array:
		for th in th_src:
			summon_ths.append(float(th))
	if summon_ths.is_empty():
		for s in vdef.get("summon", fallback_def.get("summon", [])):
			if s is Dictionary and s.has("threshold"):
				summon_ths.append(float(s["threshold"]))
	var enrage_th: float = float(src.get("enrage_threshold", vdef.get("enrage_threshold", fallback_def.get("enrage_threshold", -1.0))))
	return {
		"count": maxi(1, int(src.get("count", count))),
		"name": nm,
		"hp": hp,
		"max_hp": max_hp,
		"shield": shield,
		"max_shield": max_shield,
		"enraged": bool(src.get("enraged", false)),
		"summon_thresholds": summon_ths,
		"enrage_threshold": enrage_th,
		"color": col_raw,
		"accent": acc_raw,
	}


## v17：取当前主 Boss 信息（优先 game.get_primary_boss()，否则遍历 enemies 兼容 MockGame）
func _primary_boss_info() -> Dictionary:
	if u.game == null:
		return {}
	var enemies_arr = u.game.get("enemies")
	if not (enemies_arr is Array):
		enemies_arr = []
	var boss_cnt: int = 0
	var first_boss: Dictionary = {}
	for e in enemies_arr:
		if e is Dictionary and str(e.get("kind", "")) == "boss" and float(e.get("hp", 0.0)) > 0.0:
			boss_cnt += 1
			if first_boss.is_empty():
				first_boss = e
	if u.game.has_method("get_primary_boss"):
		var raw_info = u.game.get_primary_boss()
		if raw_info is Dictionary and not (raw_info as Dictionary).is_empty():
			return _normalize_boss_info(raw_info, maxi(1, boss_cnt))
	if first_boss.is_empty():
		return {}
	return _normalize_boss_info(first_boss, maxi(1, boss_cnt))


## v17：Boss 顶部大血条（变体色渐变填充 + 青蓝护盾条 + 召唤/狂暴阈值刻度 + 名称/计数/狂暴标 + HP 数值）
func _draw_boss_bar() -> void:
	var info: Dictionary = _primary_boss_info()
	if info.is_empty():
		return
	var rect: Rect2 = boss_bar_rect()
	var col: Color = info.get("color", Data.PALETTE["danger"])
	var accent: Color = info.get("accent", Data.PALETTE["accent"])
	var a: float = u._cur_alpha
	var cy: float = rect.position.y + rect.size.y * 0.5
	# 轻透深色玻璃底槽（圆角 9、细变体色边线、细亮顶边）
	u.draw_style_box(u._make_sb(Color(0.028, 0.042, 0.092, 0.86), Color(col.r, col.g, col.b, 0.62), 9, 1, Color(0, 0, 0, 0), 0, Vector2.ZERO), rect)
	u.draw_line(Vector2(rect.position.x + 10.0, rect.position.y + 1.2), Vector2(rect.end.x - 10.0, rect.position.y + 1.2), Color(1.0, 0.93, 0.95, 0.22 * a), 1.0, true)

	# ── 左侧：变体色点 + 变体名（多 Boss 追加 ×N）+ 狂暴红标 ──
	var lx: float = rect.position.x + 12.0
	var dot_c := Vector2(lx + 4.0, cy)
	u.draw_circle(dot_c, 6.0, u._a(col, 0.24))
	u.draw_circle(dot_c, 3.6, col)
	u.draw_circle(dot_c + Vector2(-1.0, -1.0), 1.2, Color(1, 1, 1, 0.60 * a))
	var name_txt: String = str(info.get("name", "超级细菌"))
	var cnt: int = int(info.get("count", 1))
	if cnt > 1:
		name_txt += " ×%d" % cnt
	var enraged: bool = bool(info.get("enraged", false))
	var badge_w: float = (u._text_w("狂暴", 9) + 12.0) if enraged else 0.0
	var nf: Array = u._fit_text(name_txt, 11, 150.0)
	var ntxt: String = str(nf[0])
	var nsize: int = int(nf[1])
	var nw: float = u._text_w(ntxt, nsize)
	u._text_left_mid(lx + 13.0, cy, ntxt, nsize, Color(0.96, 0.99, 1.0, 0.98), true)
	if enraged:
		var br := Rect2(lx + 13.0 + nw + 6.0, cy - 8.0, badge_w, 16.0)
		u._chip(br, UI.C.red, true, false, true, 8)
		u._text_center_mid(br.position.x + badge_w * 0.5, br.position.y + 8.0, "狂暴", 9, Color(1.0, 0.92, 0.90, 0.98), true)
	var left_end: float = lx + 13.0 + nw + ((badge_w + 6.0) if enraged else 0.0)

	# ── 右侧：HP / MAX_HP（有护盾追加 +N 青色数值）──
	var hp: float = float(info.get("hp", 0.0))
	var max_hp: float = maxf(1.0, float(info.get("max_hp", 1.0)))
	var shield: float = float(info.get("shield", 0.0))
	var hp_txt: String = "%s / %s" % [u._menu_view._fmt_num(int(round(hp))), u._menu_view._fmt_num(int(round(max_hp)))]
	var hp_fit: Array = u._fit_text(hp_txt, 10, 96.0)
	var hp_str: String = str(hp_fit[0])
	var hp_size: int = int(hp_fit[1])
	var hp_w: float = u._text_w(hp_str, hp_size)
	var sh_txt: String = ("+%s" % u._menu_view._fmt_num(int(round(shield)))) if shield > 0.5 else ""
	var sh_w: float = (u._text_w(sh_txt, 10) + 6.0) if sh_txt != "" else 0.0
	var rx: float = rect.end.x - 12.0
	u._text_right(rx, cy + 3.5, hp_str, hp_size, Color(0.92, 0.96, 1.0, 0.95), true)
	if sh_txt != "":
		u._text_right(rx - hp_w - 6.0, cy + 3.5, sh_txt, 10, Color(0.45, 0.85, 1.0, 0.98), true)

	# ── 中间：主血条（变体色渐变）+ 青蓝护盾条 + 召唤/狂暴阈值刻度 ──
	var bar_x0: float = left_end + 12.0
	var bar_x1: float = rx - hp_w - sh_w - 12.0
	var bar_w: float = bar_x1 - bar_x0
	if bar_w < 60.0:
		bar_x0 = left_end + 8.0
		bar_w = maxf(40.0, bar_x1 - bar_x0)
	var bar := Rect2(bar_x0, cy - 5.0, bar_w, 10.0)
	u.draw_style_box(u._make_sb(Color(0.020, 0.030, 0.068, 0.92), Color(col.r, col.g, col.b, 0.38), 5, 1), bar)
	var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
	if ratio > 0.001:
		var fw: float = maxf(3.0, (bar.size.x - 2.0) * ratio)
		var fill := Rect2(bar.position.x + 1.0, bar.position.y + 1.0, fw, bar.size.y - 2.0)
		u.draw_style_box(u._make_sb(Color(col.r, col.g, col.b, 0.94), Color(accent.r, accent.g, accent.b, 0.85), 4, 0), fill)
		if fill.size.x > 4.0:
			# 变体色水平渐变叠层（左亮白高光 → 右侧变体强调色）
			u.draw_polygon(PackedVector2Array([
				Vector2(fill.position.x + 1.0, fill.position.y),
				Vector2(fill.end.x - 1.0, fill.position.y),
				Vector2(fill.end.x - 1.0, fill.end.y),
				Vector2(fill.position.x + 1.0, fill.end.y),
			]), PackedColorArray([
				Color(1.0, 1.0, 1.0, 0.20 * a), Color(accent.r, accent.g, accent.b, 0.30 * a),
				Color(accent.r, accent.g, accent.b, 0.30 * a), Color(1.0, 1.0, 1.0, 0.20 * a),
			]))
			u.draw_line(Vector2(fill.position.x + 2.5, fill.position.y + 1.5), Vector2(fill.end.x - 2.5, fill.position.y + 1.5), Color(1, 1, 1, 0.30 * a), 1.0, true)
	if shield > 0.5:
		var sratio: float = clampf(shield / max_hp, 0.0, 1.0)
		var sw: float = maxf(2.0, (bar.size.x - 2.0) * sratio)
		var strect := Rect2(bar.position.x + 1.0, bar.end.y - 3.6, sw, 2.4)
		u.draw_style_box(u._make_sb(Color(0.35, 0.82, 1.0, 0.94), Color(0, 0, 0, 0), 1, 0), strect)
	var summon_ths = info.get("summon_thresholds", [])
	if summon_ths is Array:
		for th in summon_ths:
			var tv: float = clampf(float(th), 0.0, 1.0)
			var tx: float = bar.position.x + bar.size.x * tv
			u.draw_line(Vector2(tx, bar.position.y - 2.5), Vector2(tx, bar.end.y + 2.5), Color(0.96, 0.98, 1.0, 0.80 * a), 1.3, true)
	var eth: float = float(info.get("enrage_threshold", -1.0))
	if eth > 0.0 and eth < 1.0:
		var ex: float = bar.position.x + bar.size.x * eth
		u.draw_line(Vector2(ex, bar.position.y - 3.5), Vector2(ex, bar.end.y + 3.5), Color(1.0, 0.66, 0.30, 0.96 * a), 1.6, true)


# ── v4：新手三步引导（首次进入标题页/游戏时出现，可跳过，持久化到 tutorial_path）──

func _ensure_tutorial_loaded() -> void:
	if u.game == null:
		return
	if u._tutorial_loaded and u._tutorial_loaded_path == u.tutorial_path:
		return
	u._tutorial_loaded = true
	u._tutorial_loaded_path = u.tutorial_path
	u.tutorial_done = false
	u.tutorial_active = false
	u.tutorial_step = 0
	if u.tutorial_path != "" and FileAccess.file_exists(u.tutorial_path):
		var cfg := ConfigFile.new()
		if cfg.load(u.tutorial_path) == OK:
			u.tutorial_done = bool(cfg.get_value("tutorial", "done", false))
	if not u.tutorial_done:
		_activate_tutorial_for_state()


func _tutorial_state() -> String:
	if u.game == null:
		return ""
	return str(u._menu_view._game_get("state", ""))


func _activate_tutorial_for_state() -> void:
	if u.game == null or u.tutorial_done:
		u.tutorial_active = false
		u.tutorial_step = 0
		return
	var state: String = _tutorial_state()
	if state == "menu":
		u.tutorial_active = true
		u.tutorial_step = 1
	elif state == "ready":
		u.tutorial_active = true
		u.tutorial_step = 2
	elif state == "fighting":
		u.tutorial_active = true
		u.tutorial_step = 3
	else:
		u.tutorial_active = false
		u.tutorial_step = 0


func _tutorial_visible_for_state() -> bool:
	if u.game == null or u.tutorial_done or not u.tutorial_active:
		return false
	var state: String = _tutorial_state()
	if state == "menu":
		return u.tutorial_step == 1 and not u.menu_prep_open
	if state == "ready" or state == "fighting":
		if bool(u._menu_view._game_get("paused", false)):
			return false
		return u.tutorial_step >= 2
	return false


func _tick_tutorial() -> void:
	if u.game == null:
		return
	if u.tutorial_done:
		if u.tutorial_active or u.tutorial_step != 0:
			u.tutorial_active = false
			u.tutorial_step = 0
		return
	var state: String = _tutorial_state()
	if state != "menu" and state != "ready" and state != "fighting":
		return
	if bool(u._menu_view._game_get("paused", false)) and state != "menu":
		return
	if not u.tutorial_active:
		_activate_tutorial_for_state()
		return
	if u.tutorial_step <= 1:
		if state != "menu":
			u.tutorial_step = 2
			u.tutorial_active = true
	elif u.tutorial_step == 2:
		var towers_n: int = u._menu_view._game_towers_size()
		if state == "fighting" and int(u._menu_view._game_get("wave", 0)) > 0:
			_complete_tutorial()
		elif towers_n > 0:
			u.tutorial_step = 3
	elif u.tutorial_step >= 3:
		if state == "fighting" and int(u._menu_view._game_get("wave", 0)) > 0:
			_complete_tutorial()


func _save_tutorial_done() -> void:
	if u.tutorial_path == "":
		return
	var cfg := ConfigFile.new()
	cfg.set_value("tutorial", "done", true)
	cfg.save(u.tutorial_path)


func _complete_tutorial() -> void:
	u.tutorial_active = false
	u.tutorial_step = 0
	u.tutorial_done = true
	_save_tutorial_done()


## 公开：跳过新手引导（并持久化，之后不再出现）
func skip_tutorial() -> void:
	if u.game == null:
		# 未绑定 game 的独立 UI 实例：只改内存状态，不读写 user:// 文件
		u.tutorial_active = false
		u.tutorial_step = 0
		u.tutorial_done = true
		return
	_ensure_tutorial_loaded()
	_complete_tutorial()
	u.queue_redraw()


## 公开：重置引导状态并删除存档文件（测试用；正常玩家不会调用）
func reset_tutorial_for_test() -> void:
	if u.game == null:
		u.tutorial_done = false
		u.tutorial_active = false
		u.tutorial_step = 0
		return
	if u.tutorial_path != "" and FileAccess.file_exists(u.tutorial_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(u.tutorial_path))
	u.tutorial_done = false
	u.tutorial_active = false
	u.tutorial_step = 0
	u._tutorial_loaded = true
	u._tutorial_loaded_path = u.tutorial_path
	if u.game != null:
		_activate_tutorial_for_state()
	u.queue_redraw()


func _tutorial_text_lines(step: int) -> Array:
	match step:
		1:
			return ["在标题页选择地图、难度和模式，", "再点击「开始」进入战场。"]
		2:
			return ["点击底部卡片选择防御塔，", "再点击空地放下防御塔。"]
		_:
			return ["按空格或点击「召唤」按钮，", "开始抵御第一波入侵。"]


func _draw_tutorial() -> void:
	if u.game == null:
		return
	var pal: Dictionary = Data.PALETTE
	var p: Rect2 = u.tutorial_panel_rect()
	var accent: Color = UI.C.cyan
	var is_menu: bool = str(u.game.state) == "menu"
	u._cur_alpha = u._hud_view._anim_alpha("tutorial")
	u.draw_set_transform(Vector2(0.0, u._hud_view._anim_slide("tutorial")))
	u._glass_panel(p, {"radius": 12, "level": 1, "accent": accent, "glow": false})
	u.draw_rect(Rect2(p.position.x + 4.0, p.position.y + 10.0, 3.0, p.size.y - 20.0), u._a(accent, 0.85))
	var step: int = clampi(u.tutorial_step, 1, 3)
	u._text_bold(Vector2(p.position.x + 14.0, p.position.y + 21.0), "新手引导 %d/3" % step, 12, Color(0.90, 0.98, 1.0), 1)
	# 跳过按钮（只有它消费点击）
	var sr: Rect2 = u.tutorial_skip_rect()
	var hovered: bool = u._hover_id == "tutorial_skip"
	var pressed: bool = u._btn_state("tutorial_skip", hovered) == "pressed"
	u._chip(sr, accent, false, hovered, hovered, 8)
	UI.draw_icon(u, "cross", Vector2(sr.position.x + 12.0, sr.position.y + sr.size.y * 0.5), 7.5, UI.a(accent, 0.95))
	u._text_center_mid(sr.position.x + sr.size.x * 0.5 + 5.0, sr.position.y + sr.size.y * 0.5 + (1.0 if pressed else 0.0), "跳过引导", 9, Color(0.94, 0.98, 1.0), true)

	# 三个步骤小卡片：已完成（勾）/ 当前（高亮）/ 未到（压暗）
	var labels: Array = ["选战场", "放防御塔", "召唤开战"]
	var cards_y: float = p.position.y + 29.0
	var card_h: float = 22.0
	var gap: float = 5.0
	var card_w: float = (p.size.x - 24.0 - gap * 2.0) / 3.0
	for i in range(3):
		var cr := Rect2(p.position.x + 12.0 + float(i) * (card_w + gap), cards_y, card_w, card_h)
		var cnum: int = i + 1
		if cnum == step:
			u._chip(cr, accent, true, false, true, 7)
		elif cnum < step:
			u._chip(cr, UI.C.mint, false, false, false, 7)
		else:
			u._chip(cr, pal.text_dim, false, false, false, 7)
		var icon_x: float = cr.position.x + 12.0
		var cy: float = cr.position.y + cr.size.y * 0.5
		if cnum < step:
			UI.draw_icon(u, "check", Vector2(icon_x, cy), 9.0, UI.C.mint)
		else:
			u._text_center_mid(icon_x, cy, str(cnum), 9, Color(0.86, 0.95, 1.0, 0.95 if cnum <= step else 0.45), true)
		var label_col: Color = Color(1, 1, 1, 0.98) if cnum == step else (Color(0.82, 0.98, 0.90, 0.92) if cnum < step else UI.a(pal.text_dim, 0.60))
		u._draw_text_fit(Vector2(cr.position.x + 22.0, cr.position.y + 15.0), str(labels[i]), 10, label_col, cr.size.x - 27.0, cnum == step)

	# 正文两行
	var lines: Array = _tutorial_text_lines(step)
	var ly: float = cards_y + card_h + 15.0
	for line in lines:
		u._draw_text_fit(Vector2(p.position.x + 14.0, ly), str(line), 10, UI.a(pal.text, 0.96), p.size.x - 28.0)
		ly += 14.0
	if is_menu:
		u._draw_text_fit(Vector2(p.position.x + 14.0, p.position.y + p.size.y - 9.0), "引导不挡操作 · 点击右上角可跳过", 9, UI.a(pal.text_dim, 0.72), p.size.x - 28.0)
	u.draw_set_transform(Vector2.ZERO)
	u._cur_alpha = 1.0


# ── 胜利 / 失败结算（得分 / 星级 / 评级 / 用时 / 最高连击 / 每波成绩条 / 换图）──

## 秒 → m:ss（负数按 0 处理）
func _fmt_time(seconds: float) -> String:
	var total: int = maxi(0, int(floor(seconds)))
	var m: int = int(floor(float(total) / 60.0))
	var sec: int = total % 60
	return "%d:%02d" % [m, sec]


func _result_time_seconds(res: Dictionary) -> float:
	var v = res.get("time") if res.has("time") else null
	if v != null:
		return float(v)
	return float(u._menu_view._game_get("elapsed_time", 0.0))


func _result_max_combo(res: Dictionary, stats: Dictionary) -> int:
	var v = res.get("max_combo") if res.has("max_combo") else null
	if v != null:
		return maxi(0, int(v))
	return maxi(0, int(stats.get("max_combo", 0)))


func _result_wave_log(res: Dictionary, stats: Dictionary) -> Array:
	var v = res.get("wave_log") if res.has("wave_log") else null
	if v is Array:
		return v
	var sv = stats.get("wave_log", null)
	if sv is Array:
		return sv
	return []


func _compare_wave_log(a, b) -> bool:
	var wa: int = int(a.get("wave", 0)) if a is Dictionary else 0
	var wb: int = int(b.get("wave", 0)) if b is Dictionary else 0
	return wa < wb


## 结算页每波成绩窗口：过滤非法项、按波次升序，超过 max_n 时取最后 max_n 波（无尽模式标注）
func _wave_log_window(log_arr: Array, max_n: int = 12) -> Array:
	var items: Array = []
	for e in log_arr:
		if e is Dictionary:
			items.append(e)
	items.sort_custom(Callable(self, "_compare_wave_log"))
	if items.size() > max_n:
		var out: Array = []
		for i in range(items.size() - max_n, items.size()):
			out.append(items[i])
		return out
	return items


## v7：结算页 MVP / 伤害构成的原始数据解析（兼容缺失字段的旧 mock）
func _result_mvp_raw(res: Dictionary, stats: Dictionary) -> Dictionary:
	var raw = res.get("mvp_tower", null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		return raw
	var sv = stats.get("mvp_tower", null)
	if sv is Dictionary and not (sv as Dictionary).is_empty():
		return sv
	return {}


## MVP 塔详报：{} 表示无；否则含 type/name/branch_name/level/damage/kills/label
func result_mvp_info(res: Dictionary, stats: Dictionary) -> Dictionary:
	var raw: Dictionary = _result_mvp_raw(res, stats)
	if raw.is_empty():
		return {}
	var key: String = str(raw.get("type", ""))
	if not Data.TOWERS.has(key):
		for k in ["type_key", "key", "kind"]:
			if raw.has(k) and Data.TOWERS.has(str(raw[k])):
				key = str(raw[k])
				break
	var def: Dictionary = Data.TOWERS.get(key, {})
	var nm: String = str(def.get("name", key))
	if nm == "":
		nm = "未知塔"
	var branch: String = str(raw.get("branch", ""))
	var branch_name: String = ""
	if branch != "":
		var bdef: Dictionary = Data.tower_branch(key, branch) if Data.TOWERS.has(key) else {}
		branch_name = str(bdef.get("name", branch)) if not bdef.is_empty() else branch
	var level: int = clampi(int(raw.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	var label: String = nm
	if branch_name != "":
		label += "·" + branch_name
	label += " Lv.%d" % level
	return {
		"type": key, "name": nm, "branch": branch, "branch_name": branch_name,
		"level": level, "damage": float(raw.get("damage", 0.0)), "kills": int(raw.get("kills", 0)),
		"label": label,
	}


func _compare_damage_rows(a, b) -> bool:
	var da: float = float(a.get("damage", 0.0))
	var db: float = float(b.get("damage", 0.0))
	if absf(da - db) > 0.0001:
		return da > db
	return Data.TOWER_ORDER.find(str(a.get("key", ""))) < Data.TOWER_ORDER.find(str(b.get("key", "")))


## 伤害构成行（按伤害降序；res.damage_by_tower 为空时回退 stats.damage_by_tower）
func result_damage_rows(res: Dictionary, stats: Dictionary) -> Array:
	var dbt: Dictionary = {}
	var raw = res.get("damage_by_tower", null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		dbt = raw
	else:
		var sv = stats.get("damage_by_tower", null)
		if sv is Dictionary:
			dbt = sv
	var rows: Array = []
	var total: float = 0.0
	for k in dbt.keys():
		var val = dbt[k]
		var dmg: float = 0.0
		if val is float or val is int:
			dmg = maxf(0.0, float(val))
		if dmg <= 0.0:
			continue
		var key: String = str(k)
		var def: Dictionary = Data.TOWERS.get(key, {})
		var nm: String = str(def.get("name", key))
		var col: Color = def.get("color", UI.C.cyan)
		rows.append({"key": key, "name": nm, "color": col, "damage": dmg})
		total += dmg
	rows.sort_custom(Callable(self, "_compare_damage_rows"))
	for r in rows:
		r["pct"] = (float(r["damage"]) / total * 100.0) if total > 0.0 else 0.0
	return rows


## 结算页中部两个紧凑标签：每波成绩（默认原样）/ 伤害构成
func _draw_result_tabs(pal: Dictionary) -> void:
	var r0: Rect2 = u.result_tab_rect(0)
	var r1: Rect2 = u.result_tab_rect(1)
	var acc: Color = pal.accent
	var dmg_sel: bool = u.result_tab == "damage"
	var unsel_base: Color = Color(acc.r, acc.g, acc.b, 1.0).lerp(Color(1, 1, 1, 1), 0.62)
	# 每波成绩（默认选中）
	var sel0: bool = not dmg_sel
	var hov0: bool = u._hover_id == "result_tab_0"
	u._chip(r0, acc, sel0, hov0, sel0, 8)
	var c0: Color = Color(0.97, 1.0, 1.0, 0.98) if sel0 else unsel_base.lerp(Color(1, 1, 1, 1), 0.16 if hov0 else 0.0)
	u._draw_text_fit_center(r0.position.x + r0.size.x * 0.5, r0.position.y + r0.size.y * 0.5 + 4.0, "每波成绩", 11, c0, r0.size.x - 16.0, sel0 or hov0)
	# 伤害构成
	var sel1: bool = dmg_sel
	var hov1: bool = u._hover_id == "result_tab_1"
	u._chip(r1, acc, sel1, hov1, sel1, 8)
	var c1: Color = Color(0.97, 1.0, 1.0, 0.98) if sel1 else unsel_base.lerp(Color(1, 1, 1, 1), 0.16 if hov1 else 0.0)
	u._draw_text_fit_center(r1.position.x + r1.size.x * 0.5, r1.position.y + r1.size.y * 0.5 + 4.0, "伤害构成", 11, c1, r1.size.x - 16.0, sel1 or hov1)


## 结算页「伤害构成」：144px 玻璃子容器内 —— MVP 详报行（y≈368）+ 最多 6 行塔种霓虹条形占比
func _draw_result_damage_section(cx: float, res: Dictionary, stats: Dictionary, pal: Dictionary) -> void:
	var mid: Rect2 = u.RESULT_MID_RECT
	var rows: Array = result_damage_rows(res, stats)
	var mvp: Dictionary = result_mvp_info(res, stats)
	# 顶部栏右侧简洁说明（与左侧两个 tab 同一行）
	var nf: Array = u._fit_text("按伤害降序", 9, 140.0)
	u._text_right(mid.end.x - 12.0, 347.0, str(nf[0]), int(nf[1]), u._a(pal.text_dim, 0.85))
	# MVP 详报行（y≈368）
	var has_mvp: bool = not mvp.is_empty()
	var mvp_txt: String = "MVP：%s 造成 %s 伤害 / %d 击杀" % [str(mvp["label"]), u._panel_view.format_damage_value(float(mvp["damage"])), int(mvp["kills"])] if has_mvp else "MVP：暂无"
	UI.draw_icon(u, "crown", Vector2(mid.position.x + 20.0, 365.0), 11.0, UI.a(UI.C.gold, 0.95 if has_mvp else 0.42))
	u._draw_text_fit(Vector2(mid.position.x + 30.0, 369.0), mvp_txt, 10, Color(1.0, 0.88, 0.56, 0.96) if has_mvp else u._a(pal.text_dim, 0.85), mid.size.x - 42.0, has_mvp)
	if rows.is_empty():
		u._text_center(cx, 416.0, "本局尚未产生伤害记录", 10, u._a(pal.text_dim, 0.78))
		return
	var max_n: int = mini(rows.size(), 6)
	var row_h: float = 12.0
	var row_gap: float = 2.0
	var rows_y0: float = 380.0
	var track_x0: float = mid.position.x + 124.0
	var track_w: float = 208.0
	var pct_right: float = mid.position.x + 384.0
	var dmg_right: float = mid.end.x - 12.0
	var max_dmg: float = maxf(0.001, float(rows[0]["damage"]))
	for i in range(max_n):
		var r: Dictionary = rows[i]
		var row_top: float = rows_y0 + float(i) * (row_h + row_gap)
		var cy: float = row_top + row_h * 0.5
		var col: Color = r["color"]
		var dmg: float = float(r["damage"])
		var pct: float = float(r["pct"])
		# 塔色点 + 塔名
		u.draw_circle(Vector2(mid.position.x + 18.0, cy), 4.0, u._a(col, 0.24))
		u.draw_circle(Vector2(mid.position.x + 18.0, cy), 2.5, col)
		u._draw_text_fit(Vector2(mid.position.x + 28.0, cy + 3.5), str(r["name"]), 10, Color(0.90, 0.95, 1.0, 0.95), 88.0, true)
		# 进度条轨道 + 霓虹填充
		var track := Rect2(track_x0, cy - 4.0, track_w, 8.0)
		u.draw_style_box(u._make_sb(Color(0.03, 0.05, 0.13, 0.86 * u._cur_alpha), Color(0.49, 0.60, 0.78, 0.24 * u._cur_alpha), 4, 1), track)
		var ratio: float = clampf(dmg / max_dmg, 0.0, 1.0)
		var fill_w: float = maxf(4.0, (track_w - 2.0) * ratio)
		var fill := Rect2(track_x0 + 1.0, track.position.y + 1.0, fill_w, 6.0)
		u.draw_style_box(u._make_sb(u._a(col, 0.26), Color(0, 0, 0, 0), 3, 0, u._a(col, 0.30), 7, Vector2(0, 0)), fill)
		u.draw_style_box(u._make_sb(u._a(col, 0.92), u._a(col.lerp(Color(1, 1, 1, 1), 0.35), 0.95), 3, 0), fill)
		if fill.size.x > 8.0:
			u.draw_line(Vector2(fill.position.x + 2.5, fill.position.y + 1.5), Vector2(fill.end.x - 2.5, fill.position.y + 1.5), Color(1, 1, 1, 0.32 * u._cur_alpha), 1.0, true)
		# 百分比 + 格式化伤害
		u._text_right(pct_right, cy + 3.5, "%d%%" % int(round(pct)), 9, Color(0.86, 0.93, 1.0, 0.92), true)
		u._text_right(dmg_right, cy + 3.5, u._panel_view.format_damage_value(dmg), 10, col.lerp(Color(1, 1, 1, 1), 0.35), true)


## 结算页「每波成绩」：144px 子容器内 —— 顶部栏 tab（332~354），变异圆点 369，柱条轨 379~433，波次数字 450
func _draw_result_wave_section(cx: float, log_arr: Array, is_endless: bool, pal: Dictionary) -> void:
	var mid: Rect2 = u.RESULT_MID_RECT
	var items: Array = _wave_log_window(log_arr, Data.TOTAL_WAVES)
	var total_count: int = 0
	for e in log_arr:
		if e is Dictionary:
			total_count += 1
	var note: String = ""
	if items.is_empty():
		note = "暂无每波记录"
	elif is_endless:
		note = "无尽 · 最近 %d 波（共 %d 波）· 顶部圆点=变异波" % [items.size(), total_count]
	else:
		note = "共 %d 波 · 顶部圆点=变异波" % total_count
	var nf: Array = u._fit_text(note, 9, 296.0)
	u._text_right(mid.end.x - 12.0, 347.0, str(nf[0]), int(nf[1]), u._a(pal.text_dim, 0.90))
	if items.is_empty():
		u._text_center(cx, 404.0, "打完一波后会在这里显示得分条", 10, u._a(pal.text_dim, 0.72))
		return
	var max_score: int = 0
	for e in items:
		max_score = maxi(max_score, maxi(0, int(e.get("score", 0))))
	var n: int = items.size()
	var slot_w: float = 42.0 if n <= 12 else minf(42.0, (mid.size.x - 32.0) / float(n))
	var bar_w: float = 24.0 if n <= 12 else clampf(slot_w * 0.62, 12.0, 24.0)
	var total_w: float = float(n) * slot_w - (slot_w - bar_w)
	var x0: float = cx - total_w * 0.5
	var track_top: float = u.RESULT_WAVE_TRACK_TOP
	var track_h: float = u.RESULT_WAVE_TRACK_H
	var mark_y: float = u.RESULT_WAVE_MARKER_Y
	var label_y: float = u.RESULT_WAVE_LABEL_Y
	var bar_radius: int = 6 if bar_w >= 20.0 else 4
	var label_font: int = 9 if n <= 16 else 8
	for i in range(n):
		var e: Dictionary = items[i]
		var bx: float = x0 + float(i) * slot_w + (slot_w - bar_w) * 0.5
		var track := Rect2(bx, track_top, bar_w, track_h)
		UI.draw_chip(u, track, pal.accent, {"selected": false, "hovered": false, "alpha": u._cur_alpha * 0.55, "radius": bar_radius, "bg_alpha": 0.10, "border_alpha": 0.30})
		var sc: int = maxi(0, int(e.get("score", 0)))
		var ratio: float = float(sc) / float(maxi(1, max_score))
		var bh: float = maxf(3.0, (track_h - 3.0) * ratio) if sc > 0 else 2.5
		var leaks: int = int(e.get("leaks", 0))
		var fill_col: Color = UI.C.gold if leaks <= 0 else Color(1.0, 0.58, 0.42)
		var fill := Rect2(bx + 1.5, track_top + track_h - 1.5 - bh, bar_w - 3.0, bh)
		u.draw_style_box(u._make_sb(u._a(fill_col, 0.90), u._a(fill_col.lightened(0.30), 0.90), 3, 0, u._a(fill_col, 0.20), 6, Vector2(0, 1)), fill)
		if fill.size.y > 5.0:
			u.draw_line(Vector2(fill.position.x + 3.0, fill.position.y + 1.5), Vector2(fill.end.x - 3.0, fill.position.y + 1.5), Color(1, 1, 1, 0.34), 1.0, true)
		var mkey: String = str(e.get("mutation", ""))
		var mdef: Dictionary = Data.mutation_def(mkey)
		if not mdef.is_empty():
			var mcol: Color = mdef.get("color", pal.accent)
			u.draw_circle(Vector2(bx + bar_w * 0.5, mark_y), 4.8, u._a(mcol, 0.26))
			u.draw_circle(Vector2(bx + bar_w * 0.5, mark_y), 3.0, mcol)
			u.draw_circle(Vector2(bx + bar_w * 0.5 - 0.8, mark_y - 0.8), 1.0, Color(1, 1, 1, 0.65))
		var wnum: int = int(e.get("wave", i + 1))
		u._text_center(bx + bar_w * 0.5, label_y, str(wnum), label_font, u._a(pal.text_dim, 0.90))


func _draw_result(state: String) -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	u._hud_view._coverage_overlay(0.86, 0.72)
	u._cur_alpha = u._hud_view._anim_alpha("result")
	u.draw_set_transform(Vector2(0.0, u._hud_view._anim_slide("result")))

	var raw_res = u._menu_view._game_get("result", {})
	var res: Dictionary = raw_res if raw_res is Dictionary else {}
	var map_cur: Dictionary = u._menu_view._current_map()
	var diff_cur: Dictionary = u._menu_view._current_difficulty()
	var mode_cur: String = str(res.get("mode", u._menu_view._current_mode()))
	var is_endless: bool = mode_cur == "endless"
	var won: bool = bool(res.get("won", state == "won"))
	var raw_stats = u._menu_view._game_get("stats", {})
	var stats: Dictionary = raw_stats if raw_stats is Dictionary else {}

	var map_name: String = str(res.get("map_name", map_cur.get("name", "")))
	var diff_name: String = str(res.get("difficulty_name", diff_cur.get("name", "")))
	var score: int = int(res.get("score", u._menu_view._game_get("score", 0)))
	var stars: int = clampi(int(res.get("stars", u._menu_view._game_get("rating_stars", 0))), 0, 3)
	var grade: String = str(res.get("grade", u._menu_view._game_get("rating_grade", ""))).to_upper()
	var new_record: bool = bool(res.get("new_record", false))
	var best_score: int = int(res.get("best_score", 0))
	var best_wave: int = int(res.get("best_wave", 0))
	var wave_n: int = int(u._menu_view._game_get("wave", 0))
	var hp: int = int(u._menu_view._game_get("health", 0))
	var time_sec: float = _result_time_seconds(res)
	var time_txt: String = _fmt_time(time_sec)
	var max_combo_val: int = _result_max_combo(res, stats)
	var wave_log_arr: Array = _result_wave_log(res, stats)

	var accent_col: Color
	if is_endless:
		accent_col = UI.C.gold
	elif won:
		accent_col = UI.C.mint
	else:
		accent_col = UI.C.red
	var pr: Rect2 = u.RESULT_PANEL_RECT
	u._glass_panel(pr, {"radius": 16, "level": 1, "accent": accent_col, "glow": true})
	var bar_col: Color = accent_col if (is_endless or not won) else UI.C.gold
	u.draw_style_box(u._make_sb(u._a(bar_col, 0.90), u._a(bar_col, 0.0), 2, 0), Rect2(cx - 28.0, pr.position.y + 14.0, 56.0, 4.0))

	# ── 顶部标题区（y=86~168）：发光大标题 y≈134 + 副标题 y≈158 + 分割线 y≈170 ──
	var title: String = "无尽挑战结束" if is_endless else ("防线守住了！" if won else "器官失守…")
	var title_col: Color = Color(1.0, 0.88, 0.58) if is_endless else (Color(0.66, 1.0, 0.84) if won else Color(1.0, 0.52, 0.56))
	var font: Font = u._ui_font()
	var title_size: int = 32
	var title_fit: Array = u._fit_text(title, title_size, pr.size.x - 80.0)
	var title_txt: String = str(title_fit[0])
	title_size = int(title_fit[1])
	var tw: float = u._text_w(title_txt, title_size)
	var title_x: float = cx - tw * 0.5
	var title_y: float = pr.position.y + 48.0
	u.draw_string_outline(font, Vector2(title_x, title_y), title_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 12, u._a(title_col, 0.16))
	u.draw_string_outline(font, Vector2(title_x, title_y), title_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 5, u._a(title_col, 0.30))
	u._text_bold(Vector2(title_x, title_y), title_txt, title_size, title_col, 2)

	# 副标题：地图名 · 难度名 · 模式 + 结果信息
	var sub_parts: Array = []
	if map_name != "":
		sub_parts.append(map_name)
	if diff_name != "":
		sub_parts.append(diff_name)
	sub_parts.append(u._menu_view._mode_label(mode_cur))
	if is_endless:
		sub_parts.append("坚持到第 %d 波" % wave_n)
	elif won:
		sub_parts.append("器官剩余 %d / %d" % [hp, Data.MAX_HEALTH])
	else:
		sub_parts.append("坚持到了第 %d 波" % wave_n)
	u._draw_text_fit_center(cx, pr.position.y + 72.0, " · ".join(sub_parts), 13, UI.a(UI.C.text_sub, 0.95), pr.size.x - 80.0)
	u.draw_line(Vector2(pr.position.x + 40.0, pr.position.y + 84.0), Vector2(pr.end.x - 40.0, pr.position.y + 84.0), u._a(UI.C.border, 0.55), 1.0)

	# ── 得分 + 评级双玻璃卡（y=180~244，高 64）──
	var score_card: Rect2 = u.RESULT_SCORE_CARD_RECT
	u._glass_panel(score_card, {"radius": 12, "level": 0, "accent": UI.C.gold, "glow": false})
	u._text_left_mid(score_card.position.x + 14.0, score_card.position.y + 18.0, "得分", 10, UI.a(pal.text_dim, 0.95), true)
	var score_txt: String = u._menu_view._fmt_num(maxi(0, score))
	var score_size: int = 26
	if u._text_w(score_txt, score_size) > score_card.size.x - 28.0:
		score_size = 22
	if u._text_w(score_txt, score_size) > score_card.size.x - 28.0:
		score_size = 18
	u._text_right(score_card.end.x - 14.0, score_card.position.y + 52.0, score_txt, score_size, Color(1.0, 0.88, 0.50), true)

	if new_record:
		# 新纪录内嵌得分卡右上角（不再挤在卡片和统计网格之间）
		var pulse: float = 0.5 + 0.5 * sin(u._time * 5.0)
		var nr_label: String = "新纪录！"
		var nr_w: float = u._text_w(nr_label, 10) + 18.0
		var nr_rect := Rect2(score_card.end.x - 10.0 - nr_w, score_card.position.y + 8.0, nr_w, 18.0)
		u._chip(nr_rect, UI.C.gold, true, false, true, 9)
		u._text_center_mid(nr_rect.position.x + nr_w * 0.5, nr_rect.position.y + 9.0, nr_label, 10, Color(1.0, 0.96, 0.78), true)
	else:
		if res.is_empty() and best_score <= 0 and best_wave <= 0:
			var fb: Dictionary = u._menu_view._get_best(str(map_cur.get("id", "")), str(diff_cur.get("key", "normal")), mode_cur)
			best_score = int(fb.get("score", 0))
			best_wave = int(fb.get("wave", 0))
		var best_line: String = ""
		if best_score > 0 or best_wave > 0:
			best_line = "最高分 %s · 最佳第 %d 波" % [u._menu_view._fmt_num(best_score), best_wave]
		else:
			best_line = "继续挑战最高分吧"
		var bf: Array = u._fit_text(best_line, 10, score_card.size.x - 68.0)
		u._text_right(score_card.end.x - 12.0, score_card.position.y + 22.0, str(bf[0]), int(bf[1]), u._a(pal.text_dim, 0.95))

	var rating_card: Rect2 = u.RESULT_RATING_CARD_RECT
	u._glass_panel(rating_card, {"radius": 12, "level": 0, "accent": UI.C.cyan, "glow": false})
	u._text_left_mid(rating_card.position.x + 14.0, rating_card.position.y + 18.0, "评级", 10, UI.a(pal.text_dim, 0.95), true)
	var gcol: Color = u._menu_view._grade_color(grade)
	var badge_c := Vector2(rating_card.position.x + 38.0, rating_card.position.y + 38.0)
	var badge_r: float = 15.0
	u.draw_circle(badge_c, badge_r + 4.0, u._a(gcol, 0.12))
	u.draw_circle(badge_c, badge_r, u._a(gcol, 0.22))
	u.draw_arc(badge_c, badge_r, 0.0, TAU, 40, u._a(gcol, 0.95), 2.2, true)
	var letter: String = grade if grade != "" else "-"
	u._text_center_mid(badge_c.x, badge_c.y, letter, 20, gcol if grade != "" else u._a(pal.text_dim, 0.80), true)
	for k in range(3):
		var sxc: float = rating_card.position.x + 88.0 + float(k) * 22.0
		var on: bool = k < stars
		if on:
			u.draw_circle(Vector2(sxc, rating_card.position.y + 38.0), 10.5, u._a(UI.C.gold, 0.14))
		u._hud_view._draw_star(Vector2(sxc, rating_card.position.y + 38.0), 9.5, 4.2, UI.C.gold if on else u._a(pal.text_dim, 0.26))

	# ── v11：1 排 4 张舒展大卡（y=256~312，各 124×56、间距 8）：到达波次 / 击杀·连击 / 用时·漏怪 / 本局 MVP ──
	var leaks: int = int(stats.get("leaks", 0))
	var wave_txt: String = ("%d 波" % wave_n) if is_endless else ("%d / %d" % [clampi(wave_n, 0, Data.TOTAL_WAVES), Data.TOTAL_WAVES])
	var kills_combo_txt: String = "%d / %d" % [int(stats.get("kills", 0)), max_combo_val]
	var time_leak_txt: String = "%s / %d" % [time_txt, leaks]
	var stat_cards: Array = [
		["到达波次", wave_txt, pal.text, UI.C.cyan],
		["击杀 / 最高连击", kills_combo_txt, pal.text, UI.C.mint],
		["用时 / 漏怪", time_leak_txt, pal.danger if leaks > 0 else pal.text, UI.C.red if leaks > 0 else UI.C.cyan],
	]
	var grid: Rect2 = u.RESULT_STATS_GRID_RECT
	var grid_x0: float = grid.position.x
	var col_w: float = (grid.size.x - 3.0 * 8.0) / 4.0
	var card_h: float = grid.size.y
	for col_i in range(4):
		var card := Rect2(grid_x0 + float(col_i) * (col_w + 8.0), grid.position.y, col_w, card_h)
		if col_i < stat_cards.size():
			var item: Array = stat_cards[col_i]
			var item_acc: Color = item[3]
			u._glass_panel(card, {"radius": 10, "level": 0, "accent": UI.a(item_acc, 0.7), "glow": false})
			u._text_left_mid(card.position.x + 11.0, card.position.y + 15.0, str(item[0]), 10, UI.a(pal.text_dim, 0.94), true)
			var vfit: Array = u._fit_text(str(item[1]), 17, card.size.x - 22.0)
			u._text_right(card.end.x - 11.0, card.position.y + 44.0, str(vfit[0]), int(vfit[1]), item[2], true)
		else:
			# 本局 MVP 卡：皇冠 + 塔名 + 累计伤害（无 MVP 时显示暂无）
			var mvp_info: Dictionary = result_mvp_info(res, stats)
			if not mvp_info.is_empty():
				u._glass_panel(card, {"radius": 10, "level": 0, "accent": UI.a(UI.C.gold, 0.95), "glow": true})
				u._text_left_mid(card.position.x + 11.0, card.position.y + 15.0, "本局 MVP", 10, UI.a(UI.C.gold, 0.92), true)
				UI.draw_icon(u, "crown", Vector2(card.position.x + 16.5, card.position.y + 31.0), 11.0, UI.a(UI.C.gold, 0.98))
				u._draw_text_fit(Vector2(card.position.x + 26.0, card.position.y + 35.5), str(mvp_info["name"]), 12, Color(1.0, 0.90, 0.62, 0.98), card.size.x - 36.0, true)
				u._draw_text_fit(Vector2(card.position.x + 11.0, card.position.y + 49.5), "伤害 " + u._panel_view.format_damage_value(float(mvp_info["damage"])), 10, Color(1.0, 0.88, 0.58, 0.92), card.size.x - 22.0)
			else:
				u._glass_panel(card, {"radius": 10, "level": 0, "accent": UI.a(UI.C.gold, 0.45), "glow": false})
				u._text_left_mid(card.position.x + 11.0, card.position.y + 15.0, "本局 MVP", 10, UI.a(pal.text_dim, 0.94), true)
				u._text_left_mid(card.position.x + 11.0, card.position.y + 38.0, "暂无", 12, UI.a(pal.text_dim, 0.88))

	# ── 中部独立玻璃子容器（y=324~468，高 144）：每波成绩 / 伤害构成 ──
	var mid: Rect2 = u.RESULT_MID_RECT
	u._glass_panel(mid, {"radius": 12, "level": 0, "accent": UI.a(accent_col, 0.55), "glow": false})
	_draw_result_tabs(pal)
	if u.result_tab == "damage":
		_draw_result_damage_section(cx, res, stats, pal)
	else:
		_draw_result_wave_section(cx, wave_log_arr, is_endless, pal)

	# ── v11：底部按钮区（y=484~528）—— 删除底部提示小字，快捷键直接写进按钮 ──
	u._menu_view._draw_action_button(u.RESULT_RESTART_RECT, "再来一局 (R)", u._hover_id == "again", true, 19, "again", "restart")
	u._menu_view._draw_action_button(u.RESULT_MENU_RECT, "返回标题", u._hover_id == "to_menu", false, 19, "to_menu", "home")
	u.draw_set_transform(Vector2.ZERO)
	u._cur_alpha = 1.0


# ── v7：免疫手册 / 图鉴弹窗（标题页 & 暂停页入口 + H 键）──────────
