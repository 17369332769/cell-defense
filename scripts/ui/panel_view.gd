extends RefCounted
## 细胞阵地 —— 已选塔详情面板视图（属性 / 分支升级 / 出售 / 索敌 / 升级对比）。
const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")

var u  # host UI (scripts/ui.gd Node2D)


func _init(host = null) -> void:
	u = host

## v4：快捷键 U / S。无选中塔时静默返回；Lv.1 → 第一条分支升 Lv.2；Lv.2 → 沿当前分支升 Lv.3；
## 成功发 click，失败或已满级发 error。
func handle_key_upgrade() -> void:
	if u.game == null or u.selected_tower.is_empty():
		return
	var level: int = clampi(int(u.selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	if level <= 1:
		var key: String = _tower_key(u.selected_tower)
		var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
		var branches: Array = def.get("branches", [])
		if branches.is_empty() or str(branches[0].get("key", "")) == "":
			u.game.emit_sfx("error")
			return
		_handle_branch_click(0)
	elif level == 2:
		_handle_upgrade_click()
	else:
		u.game.emit_sfx("error")


## v7：快捷键 I → Lv.1 塔升级第 2 条分支；Lv.2/Lv.3 或无第 2 分支发 error
func handle_key_upgrade_right() -> void:
	if u.game == null or u.selected_tower.is_empty():
		return
	var level: int = clampi(int(u.selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	if level <= 1:
		var key: String = _tower_key(u.selected_tower)
		var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
		var branches: Array = def.get("branches", [])
		if branches.size() >= 2 and str(branches[1].get("key", "")) != "":
			_handle_branch_click(1)
			return
	u.game.emit_sfx("error")


## v4：快捷键 S → 等价点击出售按钮
func handle_key_sell() -> void:
	if u.game == null:
		return
	_handle_sell_click()


## v6：快捷键 T / 点击「目标」胶囊 → 循环切换已选塔的索敌优先级（光环塔不支持）
func handle_key_target_mode() -> void:
	if u.game == null or u.selected_tower.is_empty():
		return
	if _selected_is_aura():
		return
	u._flash_press("target_mode")
	if u.game.has_method("cycle_tower_target_mode"):
		u.game.cycle_tower_target_mode(u.selected_tower)
	else:
		# 旧 mock / 旧 game 兼容回退：直接改塔字典并播放选中音
		var cur: String = str(u.selected_tower.get("target_mode", "first"))
		u.selected_tower["target_mode"] = Data.next_target_priority(cur)
		u._sfx("select")


func is_sell_confirm_armed() -> bool:
	if u.selected_tower.is_empty():
		return false
	var tid: int = int(u.selected_tower.get("id", -1))
	return tid >= 0 and u._sell_confirm_tid == tid and u._sell_confirm_t > 0.0


func _clear_sell_confirm() -> void:
	u._sell_confirm_tid = -1
	u._sell_confirm_t = 0.0


func _handle_panel_click(pos: Vector2) -> void:
	if u.selected_tower.is_empty():
		return
	if not _selected_is_aura() and u.selected_target_rect().has_point(pos):
		_clear_sell_confirm()
		handle_key_target_mode()
		return
	var level: int = clampi(int(u.selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	if level <= 1:
		for i in range(2):
			if u.selected_branch_rect(i).has_point(pos):
				_clear_sell_confirm()
				_handle_branch_click(i)
				return
	elif level == 2:
		if u.selected_upgrade_rect().has_point(pos):
			_clear_sell_confirm()
			_handle_upgrade_click()
			return
	# 3 级升级区域为禁用态：只消费、不操作
	if u.selected_sell_rect().has_point(pos):
		_handle_sell_click()
		return
	_clear_sell_confirm()


## 1 级塔：选择分支升到 Lv.2
func _handle_branch_click(branch_index: int) -> void:
	if u.selected_tower.is_empty():
		return
	_clear_sell_confirm()
	var key: String = _tower_key(u.selected_tower)
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var branches: Array = def.get("branches", [])
	if branch_index < 0 or branch_index >= branches.size():
		return
	var branch_key: String = str(branches[branch_index].get("key", ""))
	if branch_key == "":
		return
	u._flash_press("branch_%d" % branch_index)
	var ok: bool = bool(u.game.upgrade_tower(u.selected_tower, branch_key))
	if ok:
		# 字典被原地修改，selected_tower 引用保持不变
		u.game.emit_sfx("click")
	else:
		# 金币不足 / 其他失败原因
		var bcost: int = _upgrade_cost_for(u.selected_tower, key, branch_key, 0)
		if bcost >= 0 and int(u.game.gold) < bcost:
			u._hud_view.notify_insufficient_gold("branch_%d" % branch_index, bcost - int(u.game.gold))
		u.game.emit_sfx("error")


## 2 级塔：沿当前分支升到 Lv.3
func _handle_upgrade_click() -> void:
	if u.selected_tower.is_empty():
		return
	_clear_sell_confirm()
	if int(u.selected_tower.get("level", 1)) != 2:
		return
	var branch_key: String = str(u.selected_tower.get("branch", ""))
	var key: String = _tower_key(u.selected_tower)
	u._flash_press("upgrade")
	var ok: bool = bool(u.game.upgrade_tower(u.selected_tower, branch_key))
	if ok:
		u.game.emit_sfx("click")
	else:
		var ucost: int = _upgrade_cost_for(u.selected_tower, key, branch_key, 1)
		if ucost >= 0 and int(u.game.gold) < ucost:
			u._hud_view.notify_insufficient_gold("upgrade", ucost - int(u.game.gold))
		u.game.emit_sfx("error")


## v19：未开火新塔（fresh=true）一键秒撤回；已开火/已升级塔实行原地二段确认防误卖（2.6s 内再点才卖）
func _handle_sell_click() -> void:
	if u.selected_tower.is_empty():
		return
	var is_fresh: bool = bool(u.selected_tower.get("fresh", false))
	var tid: int = int(u.selected_tower.get("id", -1))
	if not is_fresh and tid >= 0:
		if u._sell_confirm_tid != tid or u._sell_confirm_t <= 0.0:
			u._sell_confirm_tid = tid
			u._sell_confirm_t = u.SELL_CONFIRM_DUR
			u._flash_press("sell")
			u._sfx("select")
			return
	_clear_sell_confirm()
	u._flash_press("sell")
	var ok: bool = bool(u.game.sell_tower(u.selected_tower))
	u.selected_tower = {}
	if ok:
		u.game.emit_sfx("click")
	else:
		u.game.emit_sfx("error")


## 带自定义强调色的立体琉璃按钮（v20：上亮下深液态光泽 + 内倒角 + 左侧荧光能量竖条）
func _draw_tinted_button(rect: Rect2, state: String, accent: Color, radius: int = 10) -> Rect2:
	var sc: Dictionary = UI.state_colors(state, "default")
	var lift: float = float(sc["lift"])
	var vr := Rect2(rect.position.x, rect.position.y + (lift if state != "disabled" else 0.0), rect.size.x, rect.size.y)
	var am: float = u._cur_alpha
	if state == "disabled":
		u.draw_style_box(u._make_sb(Color(0.065, 0.088, 0.165, 0.66 * am), Color(0.49, 0.56, 0.70, 0.24 * am), radius, 1), vr)
		return vr
	if int(sc["glow_size"]) > 0:
		u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, UI.a(accent, 0.28 * am), int(sc["glow_size"]), Vector2(0, 2)), vr)
	var bg: Color = Color(0.042, 0.070, 0.168, 0.94)
	if state == "normal":
		bg = bg.lerp(accent, 0.16)
	elif state == "hover" or state == "selected":
		bg = bg.lerp(accent, 0.28)
	else:
		bg = bg.lerp(accent, 0.14).darkened(0.20)
	var border: Color = sc["border"]
	if state == "normal":
		border = border.lerp(accent, 0.62)
	u.draw_style_box(u._make_sb(Color(bg.r, bg.g, bg.b, 0.95 * am), Color(border.r, border.g, border.b, border.a * am), radius, int(sc["border_w"]), Color(0, 0, 0, 0.36 * am), int(sc["shadow_size"]), Vector2(0, 3)), vr)
	var px: float = maxf(2.5, float(radius) * 0.45)
	if vr.size.x - px * 2.0 > 8.0 and vr.size.y > 14.0:
		UI.draw_vgrad_rect(u, Rect2(vr.position.x + px, vr.position.y + 1.5, vr.size.x - px * 2.0, vr.size.y * 0.48), Color(1.0, 1.0, 1.0, (0.12 if state == "hover" else 0.08) * am), Color(1.0, 1.0, 1.0, 0.0))
		UI.draw_vgrad_rect(u, Rect2(vr.position.x + px, vr.position.y + vr.size.y * 0.56, vr.size.x - px * 2.0, vr.size.y * 0.40), Color(0.0, 0.0, 0.02, 0.0), Color(0.0, 0.0, 0.02, 0.20 * am))
	u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(1, 1, 1, 0.09 * am), maxi(2, radius - 1), 1), vr.grow(-1.0))
	# 左侧 3px 分支荧光标识条
	u.draw_style_box(u._make_sb(Color(accent.r, accent.g, accent.b, 0.88 * am), Color(0, 0, 0, 0), 2, 0), Rect2(vr.position.x + 3.0, vr.position.y + 8.0, 2.6, maxf(6.0, vr.size.y - 16.0)))
	UI.draw_top_highlight(u, vr, radius, 0.85 * am)
	return vr


## 方形头像：优先 assets/art/towers/*.png，缺图回退程序化 _draw_tower_icon
func _draw_tower_avatar(center: Vector2, radius: float, key: String, alpha: float = 1.0, frame_col: Color = Color(0, 0, 0, 0), branch_key: String = "", level: int = 1) -> void:
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var col: Color = frame_col if frame_col.a > 0.0 else def.color
	var acc: Color = def.get("accent", col)
	var r: float = maxf(radius, 4.0)
	# v9：Lv.2 / Lv.3 且已选分支时，优先使用 6 帧进化序列图的第 0 帧作为高清进化头像
	var evo_tex: Texture2D = null
	if level >= 2 and branch_key != "":
		evo_tex = UI.tower_evo_sheet_art(key, branch_key, level)
	if evo_tex != null:
		var evo_ring: Color = acc.lerp(Color(1.0, 0.86, 0.45), 0.42)
		# 分支进化形态：圆形玻璃托底 + 分支强调色/金色柔晕
		u.draw_circle(center, r * 1.44, u._a(evo_ring, 0.11 * alpha))
		u.draw_circle(center, r * 1.23, u._a(evo_ring, 0.18 * alpha))
		u.draw_circle(center, r * 1.05, Color(0.024, 0.040, 0.105, 0.92 * alpha * u._cur_alpha))
		u.draw_circle(center + Vector2(-r * 0.20, -r * 0.28), r * 0.62, Color(0.50, 0.78, 1.0, 0.06 * alpha * u._cur_alpha))
		var se: float = r * 2.04
		var erect := Rect2(center.x - se * 0.5, center.y - se * 0.5, se, se)
		UI.draw_sheet_frame(u, evo_tex, erect, 0, Color(1.10, 1.08, 1.10, alpha * u._cur_alpha))
		# 进化圆框：强化描边（Lv.3 略粗）+ 顶部高光弧
		var ring_w: float = 2.0 if level >= 3 else 1.7
		u.draw_arc(center, r * 1.03, 0.0, TAU, 32, u._a(evo_ring, 0.92 * alpha), ring_w, true)
		u.draw_arc(center, r * 1.03, PI * 1.08, PI * 1.72, 12, Color(1, 1, 1, 0.36 * alpha * u._cur_alpha), 1.2, true)
		return
	var tex: Texture2D = UI.tower_art(key)
	if tex != null:
		# v20：精密显微载物皿凹槽（深邃暗玻底 + 内晕荧光 + 3D 活体精灵 + 双层光学镜圈）
		u.draw_circle(center, r * 1.38, u._a(col, 0.08 * alpha))
		u.draw_circle(center, r * 1.18, u._a(col, 0.15 * alpha))
		u.draw_circle(center, r * 1.06, Color(0.014, 0.024, 0.068, 0.95 * alpha * u._cur_alpha))
		u.draw_circle(center, r * 0.88, u._a(col, 0.10 * alpha))
		u.draw_circle(center + Vector2(-r * 0.22, -r * 0.30), r * 0.56, Color(0.60, 0.86, 1.0, 0.08 * alpha * u._cur_alpha))
		var s: float = r * 2.18
		var trect := Rect2(center.x - s * 0.5, center.y - s * 0.5, s, s)
		u.draw_texture_rect(tex, trect, false, Color(1.08, 1.08, 1.12, alpha * u._cur_alpha))
		u.draw_arc(center, r * 1.04, 0.0, TAU, 32, u._a(col, 0.72 * alpha), 1.3, true)
		u.draw_arc(center, r * 0.96, 0.0, TAU, 32, Color(1, 1, 1, 0.10 * alpha * u._cur_alpha), 0.9, true)
		u.draw_arc(center, r * 1.04, PI * 1.08, PI * 1.72, 12, Color(1, 1, 1, 0.38 * alpha * u._cur_alpha), 1.2, true)
	else:
		# 缺图 / 无缓存环境：回退程序化增强图标
		_draw_tower_icon(center, r * 0.94, key, alpha)
		u.draw_arc(center, r + 1.5, 0.0, TAU, 28, u._a(acc, 0.42), 1.2, true)


func _draw_tower_icon(center: Vector2, r: float, key: String, alpha: float = 1.0) -> void:
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var col: Color = def.color
	var acc: Color = def.accent
	var shape: String = str(def.get("shape", "single"))
	# v5：缺图回退时增强为“显微荧光”质感 —— 多层外发光 + 深色玻璃圆底 + 荧光核心 + 高光点
	u.draw_circle(center, r * 1.62, u._a(col, 0.07 * alpha))
	u.draw_circle(center, r * 1.30, u._a(col, 0.13 * alpha))
	u.draw_circle(center, r * 1.08, u._a(acc, 0.10 * alpha))
	# 所有程序化头像共用的深色玻璃圆底（与两张 PNG 头像的暗底荧光细胞分量接近）
	u.draw_circle(center, r * 0.99, Color(0.030, 0.040, 0.115, 0.90 * alpha))
	match shape:
		"single":
			u.draw_circle(center, r * 0.76, u._a(col, alpha))
			u.draw_arc(center, r * 0.76, 0.0, TAU, 28, u._a(acc, 0.55 * alpha), maxf(1.5, r * 0.10), true)
			u.draw_circle(center + Vector2(-r * 0.28, -r * 0.28), r * 0.30, u._a(acc, 0.85 * alpha))
			u.draw_circle(center + Vector2(r * 0.36, -r * 0.36), r * 0.13, u._a(acc, 0.90 * alpha))
			u.draw_circle(center + Vector2(r * 0.42, r * 0.34), r * 0.10, u._a(acc, 0.70 * alpha))
		"splash":
			var pts: PackedVector2Array = u._ngon_points(center, r * 0.86, 6, PI / 6.0)
			u.draw_colored_polygon(pts, u._a(col, alpha))
			var loop: PackedVector2Array = pts.duplicate()
			loop.append(pts[0])
			u.draw_polyline(loop, u._a(acc, 0.60 * alpha), maxf(1.5, r * 0.09), true)
			u.draw_circle(center, r * 0.36, u._a(acc, 0.85 * alpha))
			for i in range(3):
				var ang: float = -0.8 + float(i) * 2.1 + u._time * 0.6
				u.draw_circle(center + Vector2(cos(ang), sin(ang)) * r * 0.55, r * 0.10, u._a(acc, 0.75 * alpha))
		"chain":
			# 浆细胞：深色玻璃圆底 + 紫色多层细胞膜 + Y 形抗体 + 颗粒
			u.draw_circle(center, r * 0.98, Color(0.038, 0.028, 0.125, 0.94 * alpha))
			u.draw_arc(center, r * 0.98, 0.0, TAU, 32, u._a(col, 0.62 * alpha), maxf(1.2, r * 0.075), true)
			var bc: Vector2 = center + Vector2(0.0, r * 0.10)
			u.draw_circle(bc, r * 0.68, u._a(col.darkened(0.40), alpha))
			u.draw_circle(bc + Vector2(-r * 0.06, -r * 0.06), r * 0.55, u._a(col.darkened(0.10), alpha))
			u.draw_circle(bc + Vector2(-r * 0.14, -r * 0.16), r * 0.34, u._a(col.lightened(0.30), 0.88 * alpha))
			u.draw_circle(bc + Vector2(-r * 0.21, -r * 0.23), r * 0.13, Color(1, 1, 1, 0.30 * alpha))
			u.draw_arc(bc, r * 0.68, -2.55, -0.55, 18, u._a(acc, 0.62 * alpha), maxf(1.2, r * 0.085), true)
			# Y 形抗体：柔光底 + 亮芯 + 端点
			var fork: Vector2 = center + Vector2(0.0, r * 0.12)
			var p1: Vector2 = center + Vector2(-r * 0.56, -r * 0.50)
			var p2: Vector2 = center + Vector2(r * 0.56, -r * 0.50)
			var stem: Vector2 = center + Vector2(0.0, r * 0.62)
			var lw: float = maxf(2.2, r * 0.17)
			u.draw_line(fork, p1, u._a(acc, 0.32 * alpha), lw * 1.9, true)
			u.draw_line(fork, p2, u._a(acc, 0.32 * alpha), lw * 1.9, true)
			u.draw_line(fork, stem, u._a(acc, 0.32 * alpha), lw * 1.9, true)
			u.draw_line(fork, p1, u._a(Color(0.94, 0.88, 1.0), alpha), lw, true)
			u.draw_line(fork, p2, u._a(Color(0.94, 0.88, 1.0), alpha), lw, true)
			u.draw_line(fork, stem, u._a(Color(0.86, 0.76, 1.0), alpha), lw * 0.9, true)
			u.draw_circle(p1, r * 0.19, u._a(acc, 0.95 * alpha))
			u.draw_circle(p2, r * 0.19, u._a(acc, 0.95 * alpha))
			u.draw_circle(p1 + Vector2(-r * 0.05, -r * 0.05), r * 0.07, Color(1, 1, 1, 0.65 * alpha))
			u.draw_circle(p2 + Vector2(-r * 0.05, -r * 0.05), r * 0.07, Color(1, 1, 1, 0.65 * alpha))
			u.draw_circle(fork, r * 0.14, u._a(Color(1.0, 0.92, 1.0), 0.95 * alpha))
			u.draw_circle(center + Vector2(-r * 0.46, r * 0.36), r * 0.095, u._a(acc, 0.85 * alpha))
			u.draw_circle(center + Vector2(r * 0.48, r * 0.24), r * 0.085, u._a(acc, 0.80 * alpha))
			u.draw_circle(center + Vector2(-r * 0.22, r * 0.50), r * 0.07, u._a(acc, 0.72 * alpha))
		"sniper":
			# 杀伤 T 细胞：深色玻璃圆底 + 青绿双层膜 + 十字准星 / 穿刺光刃
			u.draw_circle(center, r * 0.98, Color(0.022, 0.065, 0.075, 0.94 * alpha))
			u.draw_arc(center, r * 0.98, 0.0, TAU, 32, u._a(col, 0.64 * alpha), maxf(1.2, r * 0.075), true)
			u.draw_circle(center, r * 0.66, u._a(col.darkened(0.44), alpha))
			u.draw_circle(center + Vector2(-r * 0.04, -r * 0.04), r * 0.53, u._a(col.darkened(0.08), alpha))
			u.draw_circle(center + Vector2(-r * 0.12, -r * 0.13), r * 0.32, u._a(col.lightened(0.28), 0.85 * alpha))
			u.draw_arc(center, r * 0.66, PI * 0.15, PI * 0.95, 14, u._a(acc, 0.60 * alpha), maxf(1.1, r * 0.08), true)
			u.draw_line(center + Vector2(-r * 0.92, 0.0), center + Vector2(r * 0.92, 0.0), u._a(acc, 0.45 * alpha), maxf(1.2, r * 0.065), true)
			u.draw_line(center + Vector2(0.0, -r * 0.94), center + Vector2(0.0, r * 0.94), u._a(acc, 0.95 * alpha), maxf(2.2, r * 0.16), true)
			u.draw_line(center + Vector2(0.0, -r * 0.94), center + Vector2(0.0, r * 0.94), u._a(Color(0.86, 1.0, 0.90), 0.88 * alpha), maxf(1.0, r * 0.06), true)
			var blade := PackedVector2Array([
				center + Vector2(0.0, -r * 0.86),
				center + Vector2(r * 0.27, 0.0),
				center + Vector2(0.0, r * 0.86),
				center + Vector2(-r * 0.27, 0.0),
			])
			u.draw_colored_polygon(blade, u._a(Color(0.88, 1.0, 0.92), 0.88 * alpha))
			u.draw_polyline(PackedVector2Array([blade[0], blade[1], blade[2], blade[3], blade[0]]), u._a(acc, 0.95 * alpha), maxf(1.2, r * 0.07), true)
			u.draw_circle(center, r * 0.20, u._a(col, 0.95 * alpha))
			u.draw_circle(center + Vector2(-r * 0.05, -r * 0.05), r * 0.08, Color(1, 1, 1, 0.75 * alpha))
			u.draw_line(center + Vector2(-r * 0.62, -r * 0.42), center + Vector2(-r * 0.42, -r * 0.22), u._a(acc, 0.80 * alpha), maxf(1.2, r * 0.09), true)
			u.draw_line(center + Vector2(r * 0.62, r * 0.42), center + Vector2(r * 0.42, r * 0.22), u._a(acc, 0.80 * alpha), maxf(1.2, r * 0.09), true)
		"cone":
			# NK 细胞：深色玻璃圆底 + 粉红扇形喷吐粒子雾 + 颗粒细胞体
			u.draw_circle(center, r * 0.98, Color(0.095, 0.030, 0.075, 0.94 * alpha))
			u.draw_arc(center, r * 0.98, 0.0, TAU, 32, u._a(col, 0.62 * alpha), maxf(1.2, r * 0.075), true)
			var apex: Vector2 = center + Vector2(0.0, r * 0.42)
			var fan_outer := PackedVector2Array([apex])
			var fan_inner := PackedVector2Array([apex])
			for i in range(13):
				var a_off: float = (float(i) / 12.0 - 0.5) * PI * 0.86
				var ang: float = -PI * 0.5 + a_off
				fan_outer.append(center + Vector2(cos(ang), sin(ang)) * r * (0.94 - 0.10 * absf(a_off)))
				if i % 2 == 0:
					fan_inner.append(center + Vector2(cos(ang), sin(ang)) * r * 0.72)
			u.draw_colored_polygon(fan_outer, u._a(col, 0.42 * alpha))
			if fan_inner.size() >= 3:
				u.draw_colored_polygon(fan_inner, u._a(acc, 0.48 * alpha))
			var nb: Vector2 = center + Vector2(0.0, r * 0.34)
			u.draw_circle(nb, r * 0.52, u._a(col.darkened(0.40), alpha))
			u.draw_circle(nb + Vector2(-r * 0.05, -r * 0.06), r * 0.40, u._a(col, alpha))
			u.draw_circle(nb + Vector2(-r * 0.12, -r * 0.14), r * 0.22, u._a(acc, 0.84 * alpha))
			u.draw_arc(nb, r * 0.52, -2.5, -0.6, 14, u._a(Color(1.0, 0.84, 0.93), 0.65 * alpha), maxf(1.1, r * 0.08), true)
			for i in range(5):
				var pa: float = -PI * 0.5 + (float(i) - 2.0) * 0.32
				var pd: float = r * (0.46 + 0.10 * float(i % 3))
				u.draw_circle(center + Vector2(cos(pa), sin(pa)) * pd + Vector2(0.0, r * 0.12), r * (0.10 - 0.012 * float(i % 2)), u._a(Color(1.0, 0.88, 0.96), 0.92 * alpha))
			u.draw_circle(center + Vector2(0.0, -r * 0.50), r * 0.09, u._a(acc, 0.85 * alpha))
		"aura":
			# 树突细胞：深色玻璃圆底 + 金色树突触角分叉 + 发光核心
			u.draw_circle(center, r * 0.98, Color(0.090, 0.066, 0.022, 0.94 * alpha))
			u.draw_arc(center, r * 0.98, 0.0, TAU, 32, u._a(col, 0.64 * alpha), maxf(1.2, r * 0.075), true)
			for i in range(8):
				var ang4: float = float(i) * TAU / 8.0 + u._time * 0.22
				var dir: Vector2 = Vector2(cos(ang4), sin(ang4))
				var tip: Vector2 = center + dir * r * 0.86
				u.draw_line(center, tip, u._a(acc, 0.30 * alpha), maxf(2.2, r * 0.20), true)
				u.draw_line(center, tip, u._a(col.lightened(0.24), alpha), maxf(1.2, r * 0.085), true)
				u.draw_circle(tip, r * 0.17, u._a(col, alpha))
				u.draw_circle(tip + Vector2(-r * 0.05, -r * 0.05), r * 0.07, Color(1, 1, 1, 0.65 * alpha))
				var side: Vector2 = Vector2(-dir.y, dir.x)
				var fork_p: Vector2 = center + dir * r * 0.56
				u.draw_line(fork_p, fork_p + (dir * 0.72 + side * 0.55).normalized() * r * 0.30, u._a(col, 0.78 * alpha), maxf(1.0, r * 0.06), true)
				u.draw_line(fork_p, fork_p + (dir * 0.72 - side * 0.55).normalized() * r * 0.30, u._a(col, 0.78 * alpha), maxf(1.0, r * 0.06), true)
			u.draw_circle(center, r * 0.44, u._a(col.darkened(0.34), alpha))
			u.draw_circle(center, r * 0.33, u._a(col, alpha))
			u.draw_circle(center, r * 0.20, u._a(acc, 0.95 * alpha))
			u.draw_circle(center + Vector2(-r * 0.09, -r * 0.10), r * 0.10, Color(1, 1, 1, 0.55 * alpha))
		_:
			u.draw_circle(center, r * 0.76, u._a(col, alpha))
	# 统一顶部高光 + 外圈荧光描边，让程序化图标与素材头像质感一致
	u.draw_arc(center, r * 0.98, -PI * 0.95, -PI * 0.25, 14, u._a(acc, 0.60 * alpha), maxf(1.0, r * 0.075), true)
	u.draw_circle(center + Vector2(-r * 0.30, -r * 0.34), maxf(0.8, r * 0.12), Color(1, 1, 1, 0.34 * alpha))

# ── 顶部 HUD（v5：玻璃条 + 荧光数据 + 36×36 图标按钮）──────────

func _tower_key(t: Dictionary) -> String:
	for k in ["type", "type_key", "key", "kind", "id"]:
		if t.has(k) and Data.TOWERS.has(str(t[k])):
			return str(t[k])
	return "neutrophil"


## 当前选中的是否为光环塔（树突细胞）：光环塔不显示/不响应索敌优先级切换
func _selected_is_aura() -> bool:
	if u.selected_tower.is_empty():
		return false
	var key: String = _tower_key(u.selected_tower)
	return str(Data.TOWERS.get(key, {}).get("shape", "")) == "aura"


func _hovered_branch_index() -> int:
	if u._hover_id == "branch_0":
		return 0
	if u._hover_id == "branch_1":
		return 1
	return -1


## v19：返回当前鼠标悬停升级/分支按钮对应的「升级后射程预览信息」（供 renderer 在战场画虚线新射程圈）
func hovered_upgrade_preview() -> Dictionary:
	if u.game == null or u.selected_tower.is_empty() or u.pause_menu_open or u.codex_open:
		return {}
	var t: Dictionary = u.selected_tower
	var pos_v = t.get("pos", null)
	if not (pos_v is Vector2):
		return {}
	var key: String = _tower_key(t)
	var def: Dictionary = Data.TOWERS.get(key, {})
	if def.is_empty():
		return {}
	var level: int = clampi(int(t.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	if level >= Data.MAX_TOWER_LEVEL:
		return {}
	var target_branch: String = ""
	if level <= 1:
		var hb: int = _hovered_branch_index()
		var branches: Array = def.get("branches", [])
		if hb < 0 or hb >= branches.size():
			return {}
		target_branch = str(branches[hb].get("key", ""))
	elif level == 2:
		if u._hover_id != "upgrade":
			return {}
		target_branch = str(t.get("branch", ""))
	if target_branch == "":
		return {}
	var cur_branch: String = str(t.get("branch", "")) if level >= 2 else ""
	var c0: Dictionary = Data.tower_config(key, level, cur_branch)
	var c1: Dictionary = Data.tower_config(key, level + 1, target_branch)
	if c0.is_empty() or c1.is_empty():
		return {}
	var base_r0: float = maxf(1.0, float(c0.get("range", def.get("range", 100.0))))
	var base_r1: float = float(c1.get("range", base_r0))
	var is_aura: bool = str(def.get("shape", "")) == "aura"
	var cur_eff_r: float = base_r0
	if not is_aura and u.game.has_method("tower_effective_stats"):
		var est: Dictionary = u.game.tower_effective_stats(t)
		if est.has("range"):
			cur_eff_r = float(est["range"])
	var mult: float = (cur_eff_r / base_r0) if not is_aura else 1.0
	var next_eff_r: float = base_r1 * mult
	return {
		"tower_id": int(t.get("id", -1)),
		"pos": pos_v,
		"cur_range": cur_eff_r,
		"range": next_eff_r,
		"is_aura": is_aura,
		"branch": target_branch,
		"color": Color(1.0, 0.86, 0.36) if next_eff_r >= cur_eff_r else Color(1.0, 0.52, 0.44),
	}


static func _branch_short_tag(branch_key: String) -> String:
	match branch_key:
		"burst":
			return "3连发 · 高射速"
		"laser":
			return "直线穿透激光"
		"pool":
			return "持续腐蚀酸池"
		"toxin":
			return "广域减速毒雾"
		"storm":
			return "多目标闪电链"
		"weaken":
			return "破甲易伤标记"
		"execute":
			return "残血高倍斩杀"
		"rail":
			return "贯穿射线·克首领"
		"flame":
			return "扇形灼烧火浪"
		"frost":
			return "广域冰霜减速"
		"empower":
			return "光环增伤+射程"
		"haste":
			return "光环极限攻速"
		_:
			return ""


## 升级价格：优先问 game，再回退到 Data 表。tier 0 → 升 Lv.2，tier 1 → 升 Lv.3。
func _upgrade_cost_for(t: Dictionary, key: String, branch_key: String, tier: int) -> int:
	var cost: int = -1
	if u.game != null and u.game.has_method("tower_upgrade_cost"):
		cost = int(u.game.tower_upgrade_cost(t, branch_key))
	if cost < 0:
		var bdef: Dictionary = Data.tower_branch(key, branch_key)
		var costs: Array = bdef.get("upgrade_cost", [])
		if costs.size() > tier:
			cost = int(costs[tier])
	return cost


func _tower_effective_stats(t: Dictionary, key: String, level: int) -> Dictionary:
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var branch: String = str(t.get("branch", ""))
	var dmg: float = float(t.get("damage", 0.0))
	var rng: float = float(t.get("range", 0.0))
	var cd: float = float(t.get("cooldown_max", 0.0))
	if dmg <= 0.0 or rng <= 0.0 or cd <= 0.0:
		var s: Dictionary = {}
		if u.game != null and u.game.has_method("tower_stats"):
			s = u.game.tower_stats(key, level, branch)
		if s.is_empty():
			s = Data.tower_config(key, level, branch)
		if dmg <= 0.0:
			dmg = float(s.get("damage", def.get("damage", 0.0)))
		if rng <= 0.0:
			rng = float(s.get("range", def.get("range", 0.0)))
		if cd <= 0.0:
			cd = float(s.get("cooldown", def.get("cooldown", 0.01)))
	if cd <= 0.0:
		cd = 0.01
	return {"damage": dmg, "range": rng, "cooldown": cd}


func _draw_stat(x: float, baseline_y: float, label: String, value: String, value_col: Color, val_offset: float = 30.0) -> void:
	var pal: Dictionary = Data.PALETTE
	u._text(Vector2(x, baseline_y), label, 12, pal.text_dim)
	u._text_bold(Vector2(x + val_offset, baseline_y), value, 14, value_col, 1)


func _draw_branch_badge(pos: Vector2, text: String, col: Color, _acc: Color) -> void:
	u._badge(pos, text, col, 11, false, false, 8.0, 18.0)


# ── v4：升级前数值对比（当前 → 升级后，取 Data.tower_config 字段）──────

## v7：累计伤害格式化 —— <1000 显示整数，>=1000 显示 1.2k
func format_damage_value(v: float) -> String:
	var n: float = maxf(0.0, v)
	if n < 1000.0:
		return "%d" % int(round(n))
	return "%.1fk" % (n / 1000.0)


func _cfg_dmg_str(v: float) -> String:
	if absf(v - round(v)) < 0.05:
		return "%d" % int(round(v))
	return "%.1f" % v


func _cmp_row(label: String, from_num: float, to_num: float, from_str: String, to_str: String) -> Dictionary:
	var up: int = 0
	if to_num > from_num + 0.0001:
		up = 1
	elif to_num < from_num - 0.0001:
		up = -1
	return {"label": label, "from": from_str, "to": to_str, "up": up, "from_num": from_num, "to_num": to_num}


## 当前等级（branch_key 为当前分支，Lv.1 传空）→ 升一级（target_branch）的关键数值行。
## 每行：{label, from, to, up, from_num, to_num}；up: 1 上升 / -1 下降 / 0 不变。
func upgrade_compare_rows(type_key: String, level: int, branch_key: String, target_branch: String) -> Array:
	var rows: Array = []
	if level >= Data.MAX_TOWER_LEVEL or not Data.TOWERS.has(type_key):
		return rows
	var from_branch: String = branch_key if level >= 2 else ""
	var c0: Dictionary = Data.tower_config(type_key, level, from_branch)
	var c1: Dictionary = Data.tower_config(type_key, level + 1, target_branch)
	if c0.is_empty() or c1.is_empty():
		return rows
	var shape: String = str(c1.get("shape", c0.get("shape", "")))
	if shape == "aura":
		var r0: float = float(c0.get("range", 0.0))
		var r1: float = float(c1.get("range", 0.0))
		rows.append(_cmp_row("光环半径", r0, r1, "%d" % int(round(r0)), "%d" % int(round(r1))))
		var dm0: float = (float(c0.get("damage_mult", 1.0)) - 1.0) * 100.0
		var dm1: float = (float(c1.get("damage_mult", 1.0)) - 1.0) * 100.0
		rows.append(_cmp_row("伤害加成", dm0, dm1, "+%d%%" % int(round(dm0)), "+%d%%" % int(round(dm1))))
		var rm0: float = (float(c0.get("range_mult", 1.0)) - 1.0) * 100.0
		var rm1: float = (float(c1.get("range_mult", 1.0)) - 1.0) * 100.0
		rows.append(_cmp_row("射程加成", rm0, rm1, "+%d%%" % int(round(rm0)), "+%d%%" % int(round(rm1))))
		var sp0: float = (1.0 / maxf(0.01, float(c0.get("cd_mult", 1.0))) - 1.0) * 100.0
		var sp1: float = (1.0 / maxf(0.01, float(c1.get("cd_mult", 1.0))) - 1.0) * 100.0
		rows.append(_cmp_row("攻速加成", sp0, sp1, "+%d%%" % int(round(sp0)), "+%d%%" % int(round(sp1))))
		return rows
	# 普通攻击塔：伤害 / 攻速 / 射程 + 分支特有效果（最多 3 行）
	var d0: float = float(c0.get("damage", 0.0))
	var d1: float = float(c1.get("damage", 0.0))
	rows.append(_cmp_row("伤害", d0, d1, _cfg_dmg_str(d0), _cfg_dmg_str(d1)))
	var aps0: float = 1.0 / maxf(0.01, float(c0.get("cooldown", 1.0)))
	var aps1: float = 1.0 / maxf(0.01, float(c1.get("cooldown", 1.0)))
	rows.append(_cmp_row("攻速", aps0, aps1, "%.1f/s" % aps0, "%.1f/s" % aps1))
	var g0: float = float(c0.get("range", 0.0))
	var g1: float = float(c1.get("range", 0.0))
	rows.append(_cmp_row("射程", g0, g1, "%d" % int(round(g0)), "%d" % int(round(g1))))
	var specials: Array = []
	if c0.has("burst") or c1.has("burst"):
		var b0: float = float(c0.get("burst", 1))
		var b1: float = float(c1.get("burst", 1))
		if absf(b1 - b0) > 0.001:
			specials.append(_cmp_row("连发", b0, b1, "%d发" % int(round(b0)), "%d发" % int(round(b1))))
	if c0.has("chain_count") or c1.has("chain_count"):
		var ch0: float = float(c0.get("chain_count", 0))
		var ch1: float = float(c1.get("chain_count", 0))
		if absf(ch1 - ch0) > 0.001:
			specials.append(_cmp_row("连锁", ch0, ch1, "%d" % int(round(ch0)), "%d" % int(round(ch1))))
	if c0.has("slow_factor") or c1.has("slow_factor"):
		var sl0: float = float(c0.get("slow_factor", 0.0)) * 100.0
		var sl1: float = float(c1.get("slow_factor", 0.0)) * 100.0
		if absf(sl1 - sl0) > 0.5:
			specials.append(_cmp_row("减速", sl0, sl1, "%d%%" % int(round(sl0)), "%d%%" % int(round(sl1))))
	for dd in [["腐蚀", "pool_dps"], ["中毒", "poison_dps"], ["灼烧", "burn_dps"]]:
		var fld: String = str(dd[1])
		if c0.has(fld) or c1.has(fld):
			var v0: float = float(c0.get(fld, 0.0))
			var v1: float = float(c1.get(fld, 0.0))
			if absf(v1 - v0) > 0.001:
				specials.append(_cmp_row(str(dd[0]), v0, v1, "%d/s" % int(round(v0)), "%d/s" % int(round(v1))))
	if c0.has("vulnerable_bonus") or c1.has("vulnerable_bonus"):
		var vb0: float = float(c0.get("vulnerable_bonus", 0.0)) * 100.0
		var vb1: float = float(c1.get("vulnerable_bonus", 0.0)) * 100.0
		if absf(vb1 - vb0) > 0.5:
			specials.append(_cmp_row("易伤", vb0, vb1, "+%d%%" % int(round(vb0)), "+%d%%" % int(round(vb1))))
	if c0.has("execute_mult") or c1.has("execute_mult"):
		var ex0: float = float(c0.get("execute_mult", 1.0))
		var ex1: float = float(c1.get("execute_mult", 1.0))
		if absf(ex1 - ex0) > 0.001:
			specials.append(_cmp_row("处决", ex0, ex1, "×%.1f" % ex0, "×%.1f" % ex1))
	if c0.has("boss_bonus") or c1.has("boss_bonus"):
		var bb0: float = float(c0.get("boss_bonus", 1.0))
		var bb1: float = float(c1.get("boss_bonus", 1.0))
		if absf(bb1 - bb0) > 0.001:
			specials.append(_cmp_row("首领", bb0, bb1, "×%.1f" % bb0, "×%.1f" % bb1))
	for si in range(mini(3, specials.size())):
		rows.append(specials[si])
	return rows


func _short_cmp_label(label: String) -> String:
	match label:
		"伤害":
			return "伤"
		"攻速":
			return "速"
		"射程":
			return "程"
		"光环半径":
			return "径"
		"伤害加成":
			return "伤"
		"射程加成":
			return "程"
		"攻速加成":
			return "速"
		"连锁":
			return "链"
		"减速":
			return "缓"
		"腐蚀":
			return "腐"
		"中毒":
			return "毒"
		"灼烧":
			return "燃"
		"易伤":
			return "脆"
		"处决":
			return "决"
		"首领":
			return "领"
		"连发":
			return "连"
	return label


func _compact_row_fragment(row: Dictionary) -> String:
	return "%s%s→%s" % [_short_cmp_label(str(row.get("label", ""))), str(row.get("from", "")), str(row.get("to", ""))]


## 按钮内紧凑对比文案（保证不超过 max_w，溢出时退回只显示第一条）
func compact_compare_text(type_key: String, level: int, branch_key: String, target_branch: String, max_w: float = 114.0) -> String:
	var rows: Array = upgrade_compare_rows(type_key, level, branch_key, target_branch)
	if rows.is_empty():
		return ""
	var first: String = _compact_row_fragment(rows[0])
	var second_idx: int = 1
	for i in range(3, rows.size()):
		if int(rows[i].get("up", 0)) != 0:
			second_idx = i
			break
	if second_idx < rows.size():
		var cand: String = "%s %s" % [first, _compact_row_fragment(rows[second_idx])]
		if u._text_w(cand, 9) <= max_w:
			return cand
	return first


func _draw_compare_cell(x: float, baseline_y: float, row: Dictionary, max_w: float = 120.0) -> void:
	var pal: Dictionary = Data.PALETTE
	var label: String = str(row.get("label", ""))
	var lfs: int = 10
	var from_s: String = str(row.get("from", ""))
	var to_s: String = str(row.get("to", ""))
	var up: int = int(row.get("up", 0))
	var lw: float = u._text_w(label, lfs)
	var fs: int = 10
	var ts: int = 11
	var total_w: float = lw + 4.0 + u._text_w(from_s, fs) + u._text_w("→", fs) + u._text_w(to_s, ts) + 12.0
	while ts > 8 and total_w > max_w:
		fs -= 1
		ts -= 1
		total_w = lw + 4.0 + u._text_w(from_s, fs) + u._text_w("→", fs) + u._text_w(to_s, ts) + 10.0
	u._text(Vector2(x, baseline_y), label, lfs, UI.C.text_sub)
	var vx: float = x + lw + 4.0
	u._text(Vector2(vx, baseline_y), from_s, fs, u._a(UI.C.text, 0.72))
	vx += u._text_w(from_s, fs)
	u._text(Vector2(vx, baseline_y), "→", fs, u._a(UI.C.text_sub, 0.9))
	vx += u._text_w("→", fs)
	var delta: float = float(row.get("to_num", 0.0)) - float(row.get("from_num", 0.0))
	var to_col: Color = UI.delta_color(delta)
	if absf(delta) <= 0.0001:
		to_col = UI.C.text
	u._text_bold(Vector2(vx, baseline_y), to_s, ts, to_col, 1)
	vx += u._text_w(to_s, ts) + 3.0
	if up != 0:
		var ic: Vector2 = Vector2(vx + 5.0, baseline_y - 4.0)
		UI.draw_icon(u, "arrow_up" if up > 0 else "arrow_down", ic, 9.0, Color(to_col.r, to_col.g, to_col.b, to_col.a * u._cur_alpha))


func _draw_selected_panel() -> void:
	var pal: Dictionary = Data.PALETTE
	var c: Dictionary = UI.C
	var rect: Rect2 = u.selected_panel_rect()
	# v5：160ms 淡入 + 上滑（只影响视觉，命中矩形仍是 selected_panel_rect() 系）
	u._cur_alpha = u._hud_view._anim_alpha("selected")
	u.draw_set_transform(Vector2(0.0, u._hud_view._anim_slide("selected")))
	var t: Dictionary = u.selected_tower
	var key: String = _tower_key(t)
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var col: Color = def.color
	var acc: Color = def.accent
	# v20：用当前细胞专属主题色渲染精密光学玻璃浮卡（顶部柔和荧光晕染 + 悬浮落影）
	UI.draw_panel(u, rect, {"radius": 14, "level": 0, "accent": col, "alpha": u._cur_alpha})
	# v19：塔旁智能锚定视觉牵引细线（从浮卡靠塔一侧连向塔身边缘，一眼锁定归属）
	var tp_v = t.get("pos", null)
	if tp_v is Vector2:
		var tp: Vector2 = tp_v
		var edge_x: float = rect.position.x if rect.position.x > tp.x else rect.end.x
		var edge_y: float = clampf(tp.y, rect.position.y + 20.0, rect.end.y - 20.0)
		var anchor_p := Vector2(edge_x, edge_y)
		var dvec: Vector2 = anchor_p - tp
		var dlen: float = dvec.length()
		if dlen > 26.0:
			var from_p: Vector2 = tp + (dvec / dlen) * 24.0
			u.draw_line(from_p, anchor_p, u._a(col, 0.34), 3.4, true)
			u.draw_line(from_p, anchor_p, u._a(acc, 0.85), 1.4, true)
			u.draw_circle(anchor_p, 3.2, u._a(acc, 0.92))
			u.draw_circle(from_p, 2.4, u._a(acc, 0.78))
	var is_aura: bool = str(def.get("shape", "")) == "aura"
	var level: int = clampi(int(t.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	var branch_key: String = str(t.get("branch", ""))
	var branch: Dictionary = Data.tower_branch(key, branch_key) if branch_key != "" else {}
	var branches: Array = def.get("branches", [])
	var kills: int = int(t.get("kills", 0))

	# 顶部塔色流光装饰线 + 标题头微晕底条
	u.draw_rect(Rect2(rect.position.x + 20, rect.position.y + 1, rect.size.x - 40, 2), u._a(col.lightened(0.20), 0.90))
	UI.draw_vgrad_rect(u, Rect2(rect.position.x + 6.0, rect.position.y + 3.0, rect.size.x - 12.0, 34.0), u._a(col, 0.12), u._a(col, 0.0))

	# 标题行：头像（素材/程序化回退） + 名称 + 分支徽章 + 等级胶囊
	_draw_tower_avatar(Vector2(rect.position.x + 25, rect.position.y + 21), 12.5, key, 1.0, col, branch_key, level)
	var name_x: float = rect.position.x + 44.0
	var name_base: float = rect.position.y + 27.0
	var tower_name: String = str(def.name)
	var lv_txt: String = "Lv.%d/%d" % [level, Data.MAX_TOWER_LEVEL]
	var lv_w: float = u._text_w(lv_txt, 11) + 12.0
	var badge_txt: String = str(branch.get("name", branch_key)) if (level >= 2 and not branch.is_empty()) else ""
	var badge_w: float = (u._text_w(badge_txt, 11) + 16.0 + 6.0) if badge_txt != "" else 0.0
	var name_max: float = rect.position.x + rect.size.x - 12.0 - lv_w - 6.0 - name_x - badge_w
	var fitted_name: Array = u._fit_text(tower_name, 15, maxf(40.0, name_max))
	var fit_name: String = str(fitted_name[0])
	var fit_size: int = int(fitted_name[1])
	u._text_bold(Vector2(name_x, name_base), fit_name, fit_size, c.text, 1)
	var name_w: float = u._text_w(fit_name, fit_size)
	if badge_txt != "":
		_draw_branch_badge(Vector2(name_x + name_w + 8.0, rect.position.y + 12.0), badge_txt, col, acc)
	var lv_pill := Rect2(rect.end.x - 12.0 - lv_w, rect.position.y + 12.0, lv_w, 18.0)
	u.draw_style_box(u._make_sb(Color(col.r * 0.22 + 0.02, col.g * 0.22 + 0.03, col.b * 0.22 + 0.08, 0.85 * u._cur_alpha), u._a(col, 0.65), 7, 1), lv_pill)
	u._text_center_mid(lv_pill.position.x + lv_w * 0.5, lv_pill.position.y + 9.0, lv_txt, 11, col.lerp(Color(1, 1, 1, 1), 0.45), true)
	u.draw_line(Vector2(rect.position.x + 14, rect.position.y + 38), Vector2(rect.position.x + rect.size.x - 14, rect.position.y + 38), UI.a(c.border, 0.30), 1.0)
	# v20：内凹深玻属性读数槽，让数值对比与实时属性一目了然
	var stats_well := Rect2(rect.position.x + 10.0, rect.position.y + 41.0, rect.size.x - 20.0, 41.0)
	u.draw_style_box(u._make_sb(Color(0.015, 0.028, 0.078, 0.72 * u._cur_alpha), Color(col.r, col.g, col.b, 0.18 * u._cur_alpha), 8, 1), stats_well)

	var c1: float = rect.position.x + 14.0
	var c2: float = rect.position.x + 142.0
	var row1_y: float = rect.position.y + 57.0
	var row2_y: float = rect.position.y + 77.0

	# 升级前对比：Lv.1 悬停分支按钮时显示该分支 Lv.2 对比；Lv.2 始终显示沿当前分支升 Lv.3 的对比
	var compare_rows: Array = []
	if level <= 1:
		var hb_prev: int = _hovered_branch_index()
		if hb_prev >= 0 and hb_prev < branches.size():
			var pb_key: String = str(branches[hb_prev].get("key", ""))
			if pb_key != "":
				compare_rows = upgrade_compare_rows(key, 1, "", pb_key)
	elif level == 2:
		if branch_key != "":
			compare_rows = upgrade_compare_rows(key, 2, branch_key, branch_key)

	if not compare_rows.is_empty():
		for ci in range(mini(6, compare_rows.size())):
			var cell_x: float = c1 if (ci % 2) == 0 else c2
			var cell_y: float = rect.position.y + 52.0 + float(ci >> 1) * 15.0
			_draw_compare_cell(cell_x, cell_y, compare_rows[ci], 122.0)
	else:
		if is_aura:
			# 光环塔：不显示“伤害 0 / 击杀 0”，改为展示光环半径与增益百分比
			var cfg: Dictionary = Data.tower_config(key, level, branch_key)
			var radius: int = int(round(float(cfg.get("range", def.get("range", 0.0)))))
			var dmg_pct: int = int(round((float(cfg.get("damage_mult", 1.0)) - 1.0) * 100.0))
			var rng_pct: int = int(round((float(cfg.get("range_mult", 1.0)) - 1.0) * 100.0))
			var cd_mult: float = float(cfg.get("cd_mult", 1.0))
			var spd_pct: int = int(round((1.0 / maxf(0.01, cd_mult) - 1.0) * 100.0))
			var buff_col: Color = Color(1.0, 0.92, 0.62)
			var dim_col: Color = u._a(pal.text_dim, 0.85)
			_draw_stat(c1, row1_y, "光环半径", "%d" % radius, buff_col, 54.0)
			_draw_stat(c2, row1_y, "伤害", "+%d%%" % dmg_pct, buff_col if dmg_pct > 0 else dim_col)
			_draw_stat(c1, row2_y, "射程", "+%d%%" % rng_pct, buff_col if rng_pct > 0 else dim_col)
			_draw_stat(c2, row2_y, "攻速", "+%d%%" % spd_pct, buff_col if spd_pct > 0 else dim_col)
		else:
			# 普通塔：优先用 game.tower_effective_stats（含树突细胞光环加成）
			var fallback: Dictionary = _tower_effective_stats(t, key, level)
			var eff: Dictionary = {}
			if u.game != null and u.game.has_method("tower_effective_stats"):
				eff = u.game.tower_effective_stats(t)
			var dmg: float = float(eff.get("damage", fallback["damage"]))
			var rng: float = float(eff.get("range", fallback["range"]))
			var cd: float = maxf(0.01, float(eff.get("cooldown", fallback["cooldown"])))
			var aps: float = 1.0 / cd
			var buffed: bool = bool(eff.get("buffed", false))
			var val_col: Color = Color(1.0, 0.92, 0.62) if buffed else pal.text
			_draw_stat(c1, row1_y, "伤害", "%d" % int(round(dmg)), val_col)
			_draw_stat(c2, row1_y, "射程", "%d" % int(round(rng)), val_col)
			_draw_stat(c1, row2_y, "攻速", "%.1f/s" % aps, val_col)
			_draw_stat(c2, row2_y, "击杀", "%d" % kills, val_col)
			if buffed:
				var pill_w: float = 56.0
				var pill := Rect2(rect.position.x + rect.size.x - 14.0 - pill_w, rect.position.y + 45.0, pill_w, 17.0)
				var bcol: Color = Color(1.0, 0.86, 0.45)
				u.draw_style_box(u._make_sb(u._a(bcol, 0.20), u._a(bcol, 0.85), 8, 1), pill)
				u._text_center_mid(pill.position.x + pill_w * 0.5, pill.position.y + pill.size.y * 0.5, "光环加成", 10, Color(1.0, 0.95, 0.72), true)

	# 说明行：1 级显示分支提示（悬停分支按钮时改为该分支说明）；2 级显示当前分支说明；3 级显示已满级
	var desc_text: String = ""
	var desc_col: Color = u._a(pal.text_dim, 0.95)
	if level <= 1:
		# v11：删去默认废话提示（“升到 Lv.2 选择一条分支/强化或急速”）；仅悬停分支按钮时显示该分支说明
		var hb: int = _hovered_branch_index()
		if hb >= 0 and hb < branches.size():
			desc_text = "Lv.2「%s」：%s" % [str(branches[hb].get("name", "分支")), str(branches[hb].get("desc", ""))]
			desc_col = u._a(acc, 0.98)
	elif level == 2:
		if u._hover_id == "upgrade":
			desc_text = "升到 Lv.3 沿「%s」继续强化" % str(branch.get("name", "分支"))
			desc_col = u._a(acc, 0.98)
		else:
			var bdesc: String = str(branch.get("desc", "沿当前分支继续强化"))
			desc_text = ("预览 Lv.3 · %s" % bdesc) if not compare_rows.is_empty() else bdesc
	else:
		desc_text = "已达最高等级"
		desc_col = u._a(pal.gold, 0.85)
	# v7：非光环塔普通属性态在说明行右侧展示累计伤害胶囊「输出 1.2k」
	var show_dmg_pill: bool = (not is_aura) and compare_rows.is_empty()
	var desc_max_w: float = rect.size.x - 28.0
	if show_dmg_pill:
		var dmg_val: float = float(t.get("damage_dealt", 0.0))
		var dmg_txt: String = "输出 " + format_damage_value(dmg_val)
		var pill_w: float = u._text_w(dmg_txt, 10) + 16.0
		var pill_h: float = 17.0
		var out_pill := Rect2(rect.end.x - 14.0 - pill_w, rect.position.y + 84.0, pill_w, pill_h)
		u._chip(out_pill, acc, false, false, false, 8)
		u._text_center_mid(out_pill.position.x + pill_w * 0.5, out_pill.position.y + pill_h * 0.5, dmg_txt, 10, acc.lerp(Color(1, 1, 1, 1), 0.45), true)
		desc_max_w = maxf(60.0, rect.size.x - 28.0 - pill_w - 8.0)
	if desc_text != "":
		u._draw_text_fit(Vector2(rect.position.x + 14.0, rect.position.y + 97.0), desc_text, 10, desc_col, desc_max_w)

	# 操作区
	if level <= 1:
		for i in range(2):
			_draw_branch_button(i, key, col, acc, t, branches)
	elif level == 2:
		_draw_upgrade_button(key, branch_key, t)
	else:
		_draw_maxed_label(col)

	if not is_aura:
		_draw_target_button(t)
	_draw_sell_button(t)
	u._cur_alpha = 1.0
	u.draw_set_transform(Vector2.ZERO)


## v6：索敌优先级切换胶囊（非光环塔）：左侧策略色圆点 +「目标:最前」+ 右侧 [T] 角标；
## 悬停时在面板下方展示一行策略说明。命中矩形始终是 selected_target_rect()。
func _draw_target_button(t: Dictionary) -> void:
	var rect: Rect2 = u.selected_target_rect()
	var hovered: bool = u._hover_id == "target_mode"
	var mode: String = str(t.get("target_mode", "first"))
	if not Data.TARGET_PRIORITIES.has(mode):
		mode = Data.TARGET_PRIORITIES[0]
	var mcol: Color = Data.target_priority_color(mode)
	var state: String = u._btn_state("target_mode", hovered)
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	elif hovered:
		vr.position.y -= 1.0
	u._chip(vr, mcol, false, hovered, hovered, 9)
	# 左侧策略色圆点（带柔光底）
	var dot := Vector2(vr.position.x + 12.0, vr.position.y + vr.size.y * 0.5)
	u.draw_circle(dot, 4.4, u._a(mcol, 0.26))
	u.draw_circle(dot, 2.7, mcol)
	# 主文案
	var label: String = "目标:" + Data.target_priority_name(mode)
	var hk: String = "[T]"
	var hk_w: float = u._text_w(hk, 9)
	u._draw_text_fit(Vector2(vr.position.x + 22.0, vr.position.y + vr.size.y * 0.5 + 3.5), label, 11, Color(0.94, 0.98, 1.0, 0.97), vr.size.x - 22.0 - hk_w - 16.0, true)
	u._text_right(vr.end.x - 8.0, vr.position.y + vr.size.y * 0.5 + 3.0, hk, 9, UI.a(mcol, 0.90), true)
	# 悬停：面板下方显示简短策略说明
	if hovered:
		var desc: String = Data.target_priority_desc(mode)
		var dfs: int = 10
		var dw: float = u._text_w(desc, dfs) + 24.0
		var pr: Rect2 = u.selected_panel_rect()
		var dr := Rect2(pr.end.x - dw, pr.end.y + 4.0, dw, 24.0)
		u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0, u._a(mcol, 0.22), 8, Vector2(0, 1)), dr)
		u.draw_style_box(u._make_sb(Color(0.035, 0.055, 0.105, 0.96 * u._cur_alpha), u._a(mcol, 0.80), 8, 1, Color(0, 0, 0, 0.32 * u._cur_alpha), 4, Vector2(0, 2)), dr)
		u.draw_circle(Vector2(dr.position.x + 12.0, dr.position.y + 12.0), 2.4, mcol)
		u._text_left_mid(dr.position.x + 19.0, dr.position.y + 12.0, desc, dfs, Color(0.93, 0.97, 1.0, 0.97))


func branch_hotkey_text(index: int) -> String:
	return "U" if index == 0 else ""


## v7：分支按钮右上角紧凑快捷键角标（左 U / 右 I）；与 branch_hotkey_text 分开以兼容旧断言
func branch_badge_text(index: int) -> String:
	return "U" if index == 0 else "I"


## v7：分支标题统一只显示分支名，快捷键改由右上角 [U] / [I] 角标呈现（避免 “连发 (U) [U]” 重复）
func branch_button_title(_index: int, name: String) -> String:
	return name


func upgrade_hotkey_text() -> String:
	return "U"


func sell_hotkey_text() -> String:
	return "S"


func upgrade_button_label(cost: int) -> String:
	var base: String = ("升级 Lv.3 · %d 金" % cost) if cost >= 0 else "升级 Lv.3"
	return "%s (%s)" % [base, upgrade_hotkey_text()]


## v17/v19：未开火新塔一键原价撤回；已开火塔二次确认态显示警示红「确认出售 +xxx 金」
func sell_button_label(refund: int, is_fresh: bool = false, confirm_armed: bool = false) -> String:
	if is_fresh:
		return "撤回 (%s) +%d 金" % [sell_hotkey_text(), refund]
	if confirm_armed:
		return "确认出售 +%d 金" % refund
	return "出售 (%s) +%d 金" % [sell_hotkey_text(), refund]


func _draw_branch_button(index: int, key: String, col: Color, acc: Color, t: Dictionary, branches: Array) -> void:
	var rect: Rect2 = u.selected_branch_rect(index)
	if index < 0 or index >= branches.size():
		return
	var branch_id: String = "branch_%d" % index
	rect.position.x += u._hud_view._shake_offset(branch_id)
	var b: Dictionary = branches[index]
	var bkey: String = str(b.get("key", ""))
	var hovered: bool = u._hover_id == branch_id
	var cost: int = _upgrade_cost_for(t, key, bkey, 0)
	var afford: bool = cost >= 0 and int(u.game.gold) >= cost
	var state: String = u._btn_state(branch_id, hovered, not afford)
	var vr: Rect2 = _draw_tinted_button(rect, state, acc, 10)
	if u._hud_view._is_shaking(branch_id):
		u._hud_view._draw_shake_highlight(vr, 10)
	var cx: float = vr.position.x + vr.size.x * 0.5
	# v7/v19：分支按钮三层直观信息（名称+[U]/[I] · 定位标签 · 造价），手机/触屏零悬停也能一眼懂！
	var badge_txt: String = branch_badge_text(index)
	var badge_w: float = maxf(21.0, u._text_w("[%s]" % badge_txt, 8) + 8.0)
	var pad_x: float = 6.0
	var badge_rect := Rect2(vr.end.x - badge_w - pad_x, vr.position.y + 4.0, badge_w, 14.0)
	var title_x0: float = vr.position.x + pad_x
	var title_x1: float = badge_rect.position.x - 3.0
	var title_cx: float = (title_x0 + title_x1) * 0.5
	var title: String = branch_button_title(index, str(b.get("name", bkey)))
	var title_col: Color = Color(0.62, 0.68, 0.78, 0.85) if not afford else (acc.lerp(Color(1, 1, 1, 1), 0.30) if (hovered or state == "pressed") else Color(0.96, 0.99, 1.0))
	u._draw_text_fit_center(title_cx, vr.position.y + 15.5, title, 12, title_col, maxf(30.0, title_x1 - title_x0), true)
	u._chip(badge_rect, acc if afford else UI.a(acc, 0.45), false, false, false, 5)
	u._text_center_mid(badge_rect.position.x + badge_w * 0.5, badge_rect.position.y + badge_rect.size.y * 0.5, "[%s]" % badge_txt, 8, Color(0.94, 0.99, 1.0, 0.95 if afford else 0.55), true)
	var role_tag: String = _branch_short_tag(bkey)
	if role_tag != "":
		var role_col: Color = acc.lerp(Color(1, 1, 1, 1), 0.42) if afford else Color(0.60, 0.66, 0.76, 0.72)
		u._draw_text_fit_center(cx, vr.position.y + 31.5, role_tag, 9, role_col, vr.size.x - pad_x * 2.0)
	var cost_txt: String = ("Lv.2 · %d 金" % cost) if cost >= 0 else "Lv.2"
	var cost_col: Color = UI.C.gold if afford else Color(1.0, 0.42, 0.45, 0.90)
	u._draw_text_fit_center(cx, vr.position.y + 47.0, cost_txt, 10, cost_col, vr.size.x - pad_x * 2.0, true)


func _draw_upgrade_button(key: String, branch_key: String, t: Dictionary) -> void:
	var rect: Rect2 = u.selected_upgrade_rect()
	rect.position.x += u._hud_view._shake_offset("upgrade")
	var hovered: bool = u._hover_id == "upgrade"
	var cost: int = _upgrade_cost_for(t, key, branch_key, 1)
	var afford: bool = cost >= 0 and int(u.game.gold) >= cost
	var state: String = u._btn_state("upgrade", hovered, not afford)
	var vr: Rect2 = u._glass_button(rect, state, "primary" if afford else "default", 10)
	if u._hud_view._is_shaking("upgrade"):
		u._hud_view._draw_shake_highlight(vr, 10)
	var cx: float = vr.position.x + vr.size.x * 0.5
	var fitted_lbl: Array = u._fit_text(upgrade_button_label(cost), 13, vr.size.x - 16.0)
	var ltxt: String = str(fitted_lbl[0])
	var lfs: int = int(fitted_lbl[1])
	var micro: String = compact_compare_text(key, 2, branch_key, branch_key, vr.size.x - 16.0) if branch_key != "" else ""
	var sc: Dictionary = UI.state_colors(state, "primary" if afford else "default")
	if afford:
		u._text_center(cx, vr.position.y + 22.0, ltxt, lfs, sc["text"], true)
		if micro != "":
			u._draw_text_fit_center(cx, vr.position.y + 41.0, micro, 10, Color(0.88, 1.0, 0.93, 0.94), vr.size.x - 16.0)
	else:
		u._text_center(cx, vr.position.y + 22.0, ltxt, lfs, Color(sc["text"].r, sc["text"].g, sc["text"].b, sc["text"].a * (0.86 if hovered else 0.72)), true)
		if micro != "":
			u._draw_text_fit_center(cx, vr.position.y + 41.0, micro, 10, UI.a(UI.C.text_sub, 0.80 if not hovered else 0.68), vr.size.x - 16.0)


func _draw_maxed_label(col: Color) -> void:
	var rect: Rect2 = u.selected_maxed_rect()
	var cy: float = rect.position.y + rect.size.y * 0.5
	u._glass_panel(rect, {"radius": 10, "level": 1, "accent": col, "glow": false})
	u.draw_circle(Vector2(rect.position.x + 22.0, cy), 4.0, u._a(col, 0.85))
	u._text_left_mid(rect.position.x + 34.0, cy, "已满级", 14, UI.a(UI.C.text_sub, 0.92), true)
	u._text_right(rect.position.x + rect.size.x - 14.0, cy + 4.0, "已达最高等级", 11, UI.a(UI.C.text_dim, 0.90))


func _draw_sell_button(t: Dictionary) -> void:
	var rect: Rect2 = u.selected_sell_rect()
	var hovered: bool = u._hover_id == "sell"
	var refund: int = int(u.game.tower_sell_value(t))
	var is_fresh: bool = bool(t.get("fresh", false))
	var armed: bool = (not is_fresh) and is_sell_confirm_armed()
	var state: String = u._btn_state("sell", hovered)
	# v17/v19：未开火新塔青绿一键撤回；已开火塔首点切换警示红二段确认防误卖
	var vr: Rect2
	if armed:
		vr = _draw_tinted_button(rect, state, Color(1.0, 0.24, 0.28), 9)
		var pulse: float = 0.55 + 0.45 * sin(u._time * 10.0)
		u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), Color(1.0, 0.36, 0.40, 0.92 * pulse * u._cur_alpha), 9, 2), vr)
	else:
		vr = u._glass_button(rect, state, "primary" if is_fresh else "gold", 9)
	var fitted_sell: Array = u._fit_text(sell_button_label(refund, is_fresh, armed), 11, vr.size.x - 10.0)
	var tcol: Color = Color(1.0, 0.94, 0.94, 1.0) if armed else (Color(0.86, 1.0, 0.94, 0.98) if is_fresh else Color(1.0, 0.90, 0.62))
	u._text_center_mid(vr.position.x + vr.size.x * 0.5, vr.position.y + vr.size.y * 0.5, str(fitted_sell[0]), int(fitted_sell[1]), tcol, true)


# ── 准备阶段：波次预告横幅（支持无尽波次与 6 种敌人自适应）──
