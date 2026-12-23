extends RefCounted
## 细胞阵地 —— 免疫手册（3 页签图鉴）视图。
const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")

var u  # host UI (scripts/ui.gd Node2D)


func _init(host = null) -> void:
	u = host

func _codex_hover_at(pos: Vector2) -> String:
	if u.codex_close_rect().has_point(pos):
		return "codex_close"
	for i in range(Data.CODEX_TABS.size()):
		if u.codex_tab_rect(i).has_point(pos):
			return "codex_tab_%d" % i
	return ""


## 手册打开时的点击：切标签 / 关闭按钮 / 点面板外遮罩关闭；面板内消费点击
func _handle_codex_click(pos: Vector2) -> void:
	if u.codex_close_rect().has_point(pos):
		u._flash_press("codex_close")
		u.close_codex()
		u._sfx("click")
		return
	for i in range(Data.CODEX_TABS.size()):
		if u.codex_tab_rect(i).has_point(pos):
			var key: String = str(Data.CODEX_TABS[i].get("key", "towers"))
			u.codex_tab = key
			u._flash_press("codex_tab_%d" % i)
			u._sfx("select")
			return
	if not u.codex_panel_rect().has_point(pos):
		u.close_codex()
		return
	# 面板空白处：只消费


func _draw_codex() -> void:
	var pal: Dictionary = Data.PALETTE
	u._cur_alpha = 1.0
	u.draw_set_transform(Vector2.ZERO)
	# 全屏遮罩（点击面板外关闭）
	u.draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y), Color(0.012, 0.020, 0.055, 0.82))
	var p: Rect2 = u.codex_panel_rect()
	u._glass_panel(p, {"radius": 16, "level": 1, "accent": UI.C.cyan, "glow": true})
	# 顶部标题栏
	var hx: float = p.position.x + 24.0
	UI.draw_icon(u, "book", Vector2(hx + 8.0, p.position.y + 30.0), 18.0, UI.a(UI.C.cyan, 0.95))
	u._text_bold(Vector2(hx + 24.0, p.position.y + 37.0), "免疫手册", 20, Color(0.94, 0.98, 1.0), 1)
	u._text(Vector2(hx + 124.0, p.position.y + 36.0), "MICRO IMMUNE CODEX", 9, UI.a(UI.C.cyan, 0.62))
	# 关闭按钮 [×]
	var cr: Rect2 = u.codex_close_rect()
	var c_hov: bool = u._hover_id == "codex_close"
	var c_state: String = u._btn_state("codex_close", c_hov)
	var cvr: Rect2 = cr
	if c_state == "pressed":
		cvr.position.y += UI.PRESS_SINK
	u._chip(cvr, UI.C.red, false, c_hov, c_hov, 8)
	UI.draw_icon(u, "cross", Vector2(cvr.position.x + cvr.size.x * 0.5, cvr.position.y + cvr.size.y * 0.5), 10.0, Color(1.0, 0.86, 0.88, 0.98) if c_hov else Color(0.92, 0.95, 1.0, 0.92))
	u.draw_line(Vector2(p.position.x + 20.0, p.position.y + 46.0), Vector2(p.end.x - 20.0, p.position.y + 46.0), u._a(UI.C.border, 0.35), 1.0)
	# 3 个标签
	for i in range(Data.CODEX_TABS.size()):
		var tab: Dictionary = Data.CODEX_TABS[i]
		var tkey: String = str(tab.get("key", ""))
		var trect: Rect2 = u.codex_tab_rect(i)
		var selected: bool = tkey == u.codex_tab
		var thov: bool = u._hover_id == ("codex_tab_%d" % i)
		u._chip(trect, UI.C.cyan, selected, thov, selected, 10)
		var tcol: Color = Color(0.97, 1.0, 1.0, 0.98) if selected else Color(0.78, 0.90, 1.0, 0.92 if thov else 0.78)
		u._draw_text_fit_center(trect.position.x + trect.size.x * 0.5, trect.position.y + trect.size.y * 0.5 + 12.0 * 0.35, str(tab.get("name", tkey)), 12, tcol, trect.size.x - 20.0, selected or thov)
	# 内容区
	match u.codex_tab:
		"enemies":
			_draw_codex_enemies(pal)
		"mutations":
			_draw_codex_mutations(pal)
		_:
			_draw_codex_towers(pal)


func _codex_layout(p: Rect2, cols: int, rows: int) -> Dictionary:
	var x0: float = p.position.x + 24.0
	var y0: float = p.position.y + 96.0
	var w: float = p.size.x - 48.0
	var h: float = p.end.y - 12.0 - y0
	var gap: float = 10.0
	return {
		"x0": x0, "y0": y0, "gap": gap,
		"cw": (w - gap * float(cols - 1)) / float(cols),
		"ch": (h - gap * float(rows - 1)) / float(rows),
	}


func _codex_card(rect: Rect2, accent: Color) -> void:
	u._glass_panel(rect, {"radius": 10, "level": 0, "accent": UI.a(accent, 0.72), "glow": false})
	u.draw_style_box(u._make_sb(u._a(accent, 0.85), u._a(accent, 0.0), 2, 0), Rect2(rect.position.x + 4.0, rect.position.y + 12.0, 3.0, rect.size.y - 24.0))


func _draw_codex_towers(pal: Dictionary) -> void:
	var p: Rect2 = u.codex_panel_rect()
	var lay: Dictionary = _codex_layout(p, 2, 3)
	for i in range(Data.TOWER_ORDER.size()):
		var key: String = Data.TOWER_ORDER[i]
		var def: Dictionary = Data.TOWERS.get(key, {})
		var card: Rect2 = Rect2(
			float(lay["x0"]) + float(i % 2) * (float(lay["cw"]) + float(lay["gap"])),
			float(lay["y0"]) + float(i / 2) * (float(lay["ch"]) + float(lay["gap"])),
			float(lay["cw"]), float(lay["ch"]))
		var tcol: Color = def.get("color", pal.accent)
		var acc: Color = def.get("accent", tcol)
		_codex_card(card, tcol)
		u._panel_view._draw_tower_avatar(Vector2(card.position.x + 34.0, card.position.y + 30.0), 15.0, key, 1.0, tcol)
		u._draw_text_fit(Vector2(card.position.x + 58.0, card.position.y + 26.0), str(def.get("name", key)), 14, Color(0.96, 0.99, 1.0, 0.98), card.size.x - 58.0 - 64.0, true)
		u._text_right(card.end.x - 12.0, card.position.y + 26.0, "%d 金" % int(def.get("cost", 0)), 11, UI.C.gold, true)
		u._draw_text_fit(Vector2(card.position.x + 58.0, card.position.y + 44.0), str(def.get("desc", "")), 10, u._a(pal.text_dim, 0.95), card.size.x - 58.0 - 12.0)
		u._draw_text_fit(Vector2(card.position.x + 58.0, card.position.y + 60.0), u._hud_view._tower_special_text(def), 9, Color(acc.r, acc.g, acc.b, 0.95), card.size.x - 58.0 - 12.0)
		u.draw_line(Vector2(card.position.x + 12.0, card.position.y + 72.0), Vector2(card.end.x - 12.0, card.position.y + 72.0), u._a(UI.C.border, 0.25), 1.0)
		var branches: Array = def.get("branches", [])
		for bi in range(mini(2, branches.size())):
			var b: Dictionary = branches[bi]
			var by: float = card.position.y + 91.0 + float(bi) * 21.0
			u.draw_circle(Vector2(card.position.x + 18.0, by - 3.5), 2.6, tcol)
			var line: String = "Lv.2「%s」：%s" % [str(b.get("name", b.get("key", ""))), str(b.get("desc", ""))]
			u._draw_text_fit(Vector2(card.position.x + 26.0, by), line, 10, Color(0.86, 0.93, 1.0, 0.92), card.size.x - 38.0)


func _draw_codex_enemies(pal: Dictionary) -> void:
	var p: Rect2 = u.codex_panel_rect()
	var lay: Dictionary = _codex_layout(p, 3, 3)
	for i in range(Data.ENEMY_ORDER.size()):
		var kind: String = Data.ENEMY_ORDER[i]
		var def: Dictionary = Data.ENEMIES.get(kind, {})
		var card: Rect2 = Rect2(
			float(lay["x0"]) + float(i % 3) * (float(lay["cw"]) + float(lay["gap"])),
			float(lay["y0"]) + float(i / 3) * (float(lay["ch"]) + float(lay["gap"])),
			float(lay["cw"]), float(lay["ch"]))
		var col: Color = def.get("color", pal.danger)
		_codex_card(card, col)
		# v8：3D 高清敌人头像（透明精灵 + 圆形玻璃托底；缺图回退程序化徽章）
		u._hud_view._draw_enemy_avatar(Vector2(card.position.x + 28.0, card.position.y + 27.0), 15.0, kind, col)
		u._draw_text_fit(Vector2(card.position.x + 50.0, card.position.y + 25.0), str(def.get("name", kind)), 14, Color(0.96, 0.99, 1.0, 0.98), card.size.x - 50.0 - 12.0, true)
		# 核心数值：血 / 速 /（盾）/ 赏金
		var sp: Array = ["血 %d" % int(round(float(def.get("hp", 0.0)))), "速 %d" % int(round(float(def.get("speed", 0.0))))]
		if float(def.get("shield", 0.0)) > 0.0:
			sp.append("盾 %d" % int(round(float(def.get("shield", 0.0)))))
		sp.append("赏 %d" % int(def.get("reward", 0)))
		u._draw_text_fit(Vector2(card.position.x + 50.0, card.position.y + 43.0), " · ".join(sp), 10, u._a(pal.text_dim, 0.95), card.size.x - 50.0 - 12.0)
		# 能力白话标签（复用 enemy_ability_tags）
		var tx: float = card.position.x + 12.0
		var ty: float = card.position.y + 53.0
		for tg in u._overlay_view.enemy_ability_tags(kind):
			var tag_txt: String = str(tg)
			var tag_w: float = u._text_w(tag_txt, 9) + 14.0
			if tx + tag_w > card.end.x - 12.0:
				break
			var br := Rect2(tx, ty, tag_w, 17.0)
			u._chip(br, col, false, false, false, 8)
			u._text_center_mid(tx + tag_w * 0.5, ty + 8.5, tag_txt, 9, Color(col.r, col.g, col.b, 1.0).lerp(Color(1, 1, 1, 1), 0.62), true)
			tx += tag_w + 4.0
		u.draw_line(Vector2(card.position.x + 12.0, card.position.y + 76.0), Vector2(card.end.x - 12.0, card.position.y + 76.0), u._a(UI.C.border, 0.22), 1.0)
		# 定位简评（最多 2 行）
		var lines: Array = u._hud_view._wrap_text_lines(Data.enemy_role_desc(kind), 9, card.size.x - 24.0, 2)
		for li in range(mini(2, lines.size())):
			u._draw_text_fit(Vector2(card.position.x + 12.0, card.position.y + 92.0 + float(li) * 14.0), str(lines[li]), 9, Color(0.82, 0.89, 0.98, 0.92), card.size.x - 24.0)


func _draw_codex_mutations(pal: Dictionary) -> void:
	var p: Rect2 = u.codex_panel_rect()
	var lay: Dictionary = _codex_layout(p, 2, 3)
	for i in range(Data.MUTATION_ORDER.size()):
		var key: String = Data.MUTATION_ORDER[i]
		var mdef: Dictionary = Data.mutation_def(key)
		if mdef.is_empty():
			continue
		var card: Rect2 = Rect2(
			float(lay["x0"]) + float(i % 2) * (float(lay["cw"]) + float(lay["gap"])),
			float(lay["y0"]) + float(i / 2) * (float(lay["ch"]) + float(lay["gap"])),
			float(lay["cw"]), float(lay["ch"]))
		var col: Color = mdef.get("color", pal.accent)
		_codex_card(card, col)
		var mc := Vector2(card.position.x + 26.0, card.position.y + 27.0)
		u.draw_circle(mc, 12.0, u._a(col, 0.20))
		u.draw_circle(mc, 7.5, u._a(col, 0.95))
		u.draw_circle(mc + Vector2(-2.4, -2.4), 2.0, Color(1, 1, 1, 0.50))
		u._draw_text_fit(Vector2(card.position.x + 48.0, card.position.y + 26.0), str(mdef.get("name", key)), 14, Color(0.96, 0.99, 1.0, 0.98), card.size.x - 48.0 - 150.0, true)
		u._text_right(card.end.x - 12.0, card.position.y + 26.0, str(mdef.get("short", "")), 11, col.lerp(Color(1, 1, 1, 1), 0.35), true)
		# 详细规则（最多 2 行）
		var dlines: Array = u._hud_view._wrap_text_lines(str(mdef.get("desc", "")), 10, card.size.x - 24.0, 2)
		for li in range(mini(2, dlines.size())):
			u._draw_text_fit(Vector2(card.position.x + 12.0, card.position.y + 54.0 + float(li) * 15.0), str(dlines[li]), 10, Color(0.86, 0.92, 1.0, 0.94), card.size.x - 24.0)
		# 应对提示（薄荷绿）
		var ccol: Color = Color(0.42, 0.94, 0.78, 0.96)
		u.draw_circle(Vector2(card.position.x + 18.0, card.position.y + 92.0), 3.0, u._a(ccol, 0.85))
		var ctxt: String = "应对：" + str(mdef.get("counter", ""))
		var clines: Array = u._hud_view._wrap_text_lines(ctxt, 9, card.size.x - 42.0, 2)
		for li in range(mini(2, clines.size())):
			u._draw_text_fit(Vector2(card.position.x + 27.0, card.position.y + 95.0 + float(li) * 14.0), str(clines[li]), 9, ccol, card.size.x - 39.0)
