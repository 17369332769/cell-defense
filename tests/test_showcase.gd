extends SceneTree
## 细胞阵地 v14c —— 特效演武场（scripts/showcase.gd）无头自测
## 运行：godot --headless --path "/Users/czy/Desktop/细胞阵地" --script res://tests/test_showcase.gd
## 覆盖：默认关闭零开销、懒初始化、布局不重叠、30 塔形态（6 基础 + 12 分支 × Lv.2/Lv.3）、
## 9 病原体 + 状态/击杀动作、4 档 Boss 变体 + 6 技能动作、6 种变异 + 4 动作、
## 倍速/光环/音效开关、键盘快捷键、全部按钮点击、关闭/重开生命周期。
## 全过 quit(0)，失败 quit(1)。

const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")
const ShowcaseScript := preload("res://scripts/showcase.gd")

var _pass: int = 0
var _fail: int = 0
var _sc
var _closed_count: int = 0
var _sfx_log: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  ", label)


func _eq(actual, expected, label: String) -> void:
	if actual == expected:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  %s  (期望=%s 实际=%s)" % [label, str(expected), str(actual)])


func _approx(actual: float, expected: float, eps: float, label: String) -> void:
	if absf(actual - expected) <= eps:
		_pass += 1
		print("  PASS  ", label)
	else:
		_fail += 1
		print("  FAIL  %s  (期望≈%.4f 实际=%.4f)" % [label, expected, actual])


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _drive(frames: int, dt: float = 0.05) -> void:
	for _i in range(frames):
		if _sc != null and _sc.is_open():
			_sc._process(dt)
		await process_frame


func _on_closed() -> void:
	_closed_count += 1


func _on_sfx(sound_name: String) -> void:
	_sfx_log.append(sound_name)


func _alive_main(kind: String = "") -> Dictionary:
	for rec in _sc._main_recs:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			continue
		if kind == "" or str(e.get("kind", "")) == kind:
			return e
	return {}


func _dummy_kinds() -> Array:
	var kinds: Array = []
	for rec in _sc._dummy_recs:
		kinds.append(str(rec["e"].get("kind", "")))
	return kinds


func _count_enemies_kind(kind: String) -> int:
	var n: int = 0
	for e in _sc._demo_game.enemies:
		if e is Dictionary and not bool(e.get("_dead", false)) and str(e.get("kind", "")) == kind:
			n += 1
	return n


func _all_rects_in(rects: Array, outer: Rect2) -> bool:
	for r in rects:
		var rr: Rect2 = r
		if rr.size.x <= 0.0 or rr.size.y <= 0.0:
			return false
		if not outer.encloses(rr):
			return false
	return true


func _rects_disjoint(rects: Array) -> bool:
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			if (rects[i] as Rect2).intersects(rects[j] as Rect2):
				return false
	return true


func _run() -> void:
	print("=== test_showcase v14c 开始 ===")
	_sc = ShowcaseScript.new()
	root.add_child(_sc)
	_sc.closed.connect(_on_closed)
	_sc.sfx_requested.connect(_on_sfx)
	await _wait_frames(2)

	_check(_sc.has_method("open"), "接口：open 方法存在")
	_check(_sc.has_signal("closed"), "接口：声明 closed 信号")
	_check(_sc.has_signal("sfx_requested"), "接口：声明 sfx_requested 信号")
	for m in ["is_open", "close", "handle_click", "handle_key", "set_tab", "select_tower", "select_enemy", "select_boss", "select_mutation", "trigger_action", "close_button_rect", "tab_rect", "list_item_rect", "action_button_rect", "open"]:
		_check(_sc.has_method(m), "接口：方法 %s 存在" % m)

	await _test_initial_closed()
	await _test_open_and_layout()
	await _test_tower_forms()
	await _test_tower_controls()
	await _test_layout_all_tabs()
	await _test_enemies()
	await _test_bosses()
	await _test_mutations()
	await _test_controls()
	await _test_click_all_buttons()
	await _test_close_lifecycle()

	print("=== test_showcase v14c 结束：PASS=%d FAIL=%d ===" % [_pass, _fail])
	root.remove_child(_sc)
	_sc.queue_free()
	await process_frame
	quit(0 if _fail == 0 else 1)


# ── 1. 初始关闭态 & 零开销 ────────────────────────────────
func _test_initial_closed() -> void:
	print("-- 初始关闭态与懒初始化 --")
	_eq(_sc.is_open(), false, "初始 is_open == false")
	_eq(_sc.visible, false, "初始 visible == false")
	_eq(_sc.is_processing(), false, "初始 is_processing == false")
	_eq(_sc._demo_game, null, "懒初始化：open 前 _demo_game == null")
	_eq(_sc._demo_renderer, null, "懒初始化：open 前 _demo_renderer == null")
	_eq(_sc._overlay, null, "懒初始化：open 前 _overlay == null")
	_eq(_sc.handle_click(Vector2(600, 300)), false, "关闭时 handle_click 返回 false")
	_eq(_sc.handle_key(KEY_SPACE), false, "关闭时 handle_key(Space) 返回 false")
	_eq(_sc.handle_key(KEY_ESCAPE), false, "关闭时 handle_key(Esc) 返回 false")
	_eq(_sc.handle_key(KEY_1), false, "关闭时 handle_key(1) 返回 false")
	# 关闭状态下几何查询安全且仍在屏内
	_check(_sc.close_button_rect().size.x > 0.0, "关闭时 close_button_rect 可查询")
	_eq(_sc.tab_rect(-1), Rect2(), "tab_rect(-1) 返回空矩形")
	_eq(_sc.tab_rect(4), Rect2(), "tab_rect(4) 返回空矩形")
	_eq(_sc.list_item_rect(-1), Rect2(), "list_item_rect(-1) 返回空矩形")
	_eq(_sc.action_button_rect(99), Rect2(), "action_button_rect(99) 返回空矩形")
	# 关闭态手动调用 _process 安全无副作用
	_sc._process(0.05)
	_eq(_sc.is_open(), false, "关闭态手动 _process 不改变打开状态")
	_check(_sc._demo_game == null, "关闭态手动 _process 不触发懒初始化")
	# open 前选择接口可安全缓存
	_sc.select_tower("plasma", 2, "storm")
	_sc.select_enemy("shield")
	_sc.select_boss("brood")
	_sc.select_mutation("frenzy")
	_sc.set_tab("towers")
	await _wait_frames(1)
	_eq(_sc._tab, "towers", "open 前 set_tab/select 只记录不报错")
	_eq(_sc._demo_game, null, "open 前 select_* 仍不创建 Game 实例")


# ── 2. 打开 + 基础布局不重叠 ──────────────────────────────
func _test_open_and_layout() -> void:
	print("-- open 初始化与布局 --")
	_sc.set_tab("towers")
	_sc.select_tower("neutrophil", 1, "")
	_sc.open()
	await _wait_frames(2)
	_eq(_sc.is_open(), true, "open 后 is_open == true")
	_eq(_sc.visible, true, "open 后 visible == true")
	_eq(_sc.is_processing(), true, "open 后 is_processing == true")
	_check(_sc._demo_game != null, "open 后懒创建 _demo_game")
	_check(_sc._demo_renderer != null, "open 后懒创建 _demo_renderer")
	_check(_sc._overlay != null, "open 后创建 _overlay")
	_eq(_sc._demo_renderer.get_parent(), _sc, "_demo_renderer 挂在 showcase 下")
	_eq(_sc._overlay.get_parent(), _sc, "_overlay 挂在 showcase 下")
	_eq(_sc._demo_renderer.z_index, 0, "_demo_renderer.z_index == 0")
	_eq(_sc._overlay.z_index, 20, "_overlay.z_index == 20")
	_eq(_sc._demo_renderer.game, _sc._demo_game, "renderer 驱动同一真实 Game 实例")
	_eq(_sc._demo_renderer.visible, true, "open 后 _demo_renderer.visible == true")
	_eq(_sc._demo_renderer.is_processing(), true, "open 后 _demo_renderer 处理中")
	_eq(_sc._demo_renderer.hover_enabled, false, "演武场禁用悬停建造预览")
	_check(_sc._demo_renderer._add_layer != null, "Renderer 真实 Additive 发光层已创建")

	# 顶栏几何
	var screen := Rect2(0.0, 0.0, 1152.0, 648.0)
	var top_bar: Rect2 = _sc.top_bar_rect()
	var tabs: Array = []
	for i in range(4):
		tabs.append(_sc.tab_rect(i))
	_check(_all_rects_in(tabs, top_bar), "4 个分页标签都在顶栏内")
	_check(_rects_disjoint(tabs), "4 个分页标签互不重叠")
	_check((tabs[0] as Rect2).position.x >= 152.0, "标题「特效演武场」与首个标签不重叠（标签起点 ≥ 152）")
	var top_right: Array = [_sc.sfx_button_rect(), _sc.speed_button_rect(), _sc.close_button_rect()]
	_check(_all_rects_in(top_right, top_bar), "音效/倍速/返回按钮都在顶栏内")
	_check(_rects_disjoint(top_right), "音效/倍速/返回按钮互不重叠")
	_check((tabs[3] as Rect2).end.x <= (top_right[0] as Rect2).position.x, "分页标签与右侧按钮不重叠")
	_eq(_sc.close_button_rect().end.x, 1136.0, "返回按钮右边界贴合顶栏内边距")

	# 舞台信息条与 Boss 横幅不挡中央演示区
	var info: Rect2 = _sc.stage_info_rect()
	var central := Rect2(272.0, 180.0, 856.0, 280.0)
	_check(info.position.y >= 64.0 and info.end.y <= 180.0, "舞台信息条位于中央演示区之上（end.y ≤ 180）")
	_check(not info.intersects(central), "舞台信息条不遮挡中央演示区 y=180..460")
	_check(info.position.x >= 256.0 and info.end.x <= 1144.0, "舞台信息条在右侧舞台 x=256..1144 内")
	var banner: Rect2 = _sc.boss_banner_rect()
	_check(not banner.intersects(central), "Boss 警告横幅不遮挡中央演示区")
	_check(banner.position.y >= info.end.y, "Boss 警告横幅在信息条下方不重叠")
	_check(screen.encloses(banner), "Boss 警告横幅在屏幕内")
	_check(screen.encloses(_sc.left_panel_rect()), "左侧选择面板在屏幕内")
	_check(screen.encloses(_sc.action_bar_rect()), "底部快捷动作栏在屏幕内")
	# 左面板与舞台不越界
	_eq(_sc.left_panel_rect().end.x, 248.0, "左侧面板右边界 == 248（不压舞台 x≥256）")

	# towers 页左栏内部几何
	var panel: Rect2 = _sc.left_panel_rect()
	var items: Array = []
	for i in range(Data.TOWER_ORDER.size()):
		items.append(_sc.list_item_rect(i))
	_check(_all_rects_in(items, panel), "6 张防御塔卡片都在左面板内")
	_check(_rects_disjoint(items), "6 张防御塔卡片互不重叠")
	_check((items[5] as Rect2).end.y < _sc.level_button_rect(0).position.y, "塔卡片列表在等级区之上")
	var lvs: Array = []
	for i in range(3):
		lvs.append(_sc.level_button_rect(i))
	_check(_all_rects_in(lvs, panel), "3 个等级按钮在左面板内")
	_check(_rects_disjoint(lvs), "3 个等级按钮互不重叠")
	_check(_sc.level_button_rect(0).end.y < _sc.branch_button_rect(0).position.y, "等级区在分支区之上")
	var brs: Array = [_sc.branch_button_rect(0), _sc.branch_button_rect(1)]
	_check(_all_rects_in(brs, panel), "2 个分支按钮在左面板内")
	_check(_rects_disjoint(brs), "2 个分支按钮互不重叠")
	_check((brs[1] as Rect2).end.y < _sc.aura_button_rect().position.y, "分支区在光环开关之上")
	_check(panel.encloses(_sc.aura_button_rect()), "光环增益开关在左面板内")
	_check(_sc.aura_button_rect().end.y < panel.end.y, "光环增益开关不越出左面板下边界")

	# towers 初始演示布景真实放置
	_eq(_sc._demo_game.towers.size(), 1, "默认 Lv.1 白细胞仅放置 1 座塔")
	_eq(str(_sc._demo_game.towers[0].get("type", "")), "neutrophil", "演示塔类型 == neutrophil")
	_eq(int(_sc._demo_game.towers[0].get("level", 0)), 1, "演示塔等级 == 1")
	_eq(_sc._demo_game.enemies.size(), 4, "默认白细胞布景 4 个木桩靶子")
	var has_shield: bool = false
	var has_fly: bool = false
	for rec in _sc._dummy_recs:
		var e: Dictionary = rec["e"]
		_eq(float(e.get("max_hp", 0.0)), 50000.0, "木桩 max_hp == 50000 (%s)" % str(e.get("kind", "")))
		if str(e.get("kind", "")) == "shield":
			has_shield = true
		if str(e.get("kind", "")) == "aerosol":
			has_fly = true
	_check(has_shield, "靶子混入 1 个带护盾 shield")
	_check(has_fly, "靶子混入 1 个飞行 aerosol")
	await _wait_frames(2)


# ── 3. 30 个塔形态 ────────────────────────────────────────
func _test_tower_forms() -> void:
	print("-- 全部 30 个防御塔形态 --")
	_sc.set_tab("towers")
	var forms: Array = []
	for type_key in Data.TOWER_ORDER:
		forms.append({"type": str(type_key), "level": 1, "branch": ""})
		var branches: Array = Data.TOWERS[type_key].get("branches", [])
		for b in branches:
			var bk: String = str(b.get("key", ""))
			forms.append({"type": str(type_key), "level": 2, "branch": bk})
			forms.append({"type": str(type_key), "level": 3, "branch": bk})
	_eq(forms.size(), 30, "塔形态清单共 30 个（6 基础 + 12 分支 × Lv.2/Lv.3）")

	for form in forms:
		var type_key: String = str(form["type"])
		var lv: int = int(form["level"])
		var bk: String = str(form["branch"])
		var label: String = "%s Lv.%d%s" % [type_key, lv, ("/" + bk) if bk != "" else ""]
		_sc.select_tower(type_key, lv, bk)
		_eq(_sc._tab, "towers", "%s: 切回 towers 页签" % label)
		_eq(_sc._tower_type, type_key, "%s: 选中塔类型一致" % label)
		_eq(_sc._tower_level, lv, "%s: 选中等级一致" % label)
		_eq(_sc._tower_branch, bk, "%s: 选中分支一致" % label)
		_check(not _sc._main_tower.is_empty(), "%s: 主塔已真实放置" % label)
		_eq(str(_sc._main_tower.get("type", "")), type_key, "%s: 游戏塔 type 一致" % label)
		_eq(int(_sc._main_tower.get("level", 0)), lv, "%s: 游戏塔 level 一致" % label)
		if lv >= 2:
			_eq(str(_sc._main_tower.get("branch", "")), bk, "%s: 游戏塔 branch 一致" % label)
		# 靶子布局
		_check(_sc._dummy_recs.size() >= 4, "%s: 至少 4 个木桩靶子" % label)
		var kinds: Array = _dummy_kinds()
		_check(kinds.has("shield"), "%s: 靶子含 shield" % label)
		_check(kinds.has("aerosol"), "%s: 靶子含飞行 aerosol" % label)
		if type_key == "dendritic":
			_check(_sc._demo_game.towers.size() >= 4, "%s: 树突细胞周围自动放置 3 座输出塔" % label)
			var has_out: bool = false
			for t in _sc._demo_game.towers:
				if str(t.get("type", "")) != "dendritic":
					has_out = true
			_check(has_out, "%s: 含输出塔用于展示光环连线" % label)
			_sc._demo_game.ensure_aura_cache()
			var buffed_found: bool = false
			for t in _sc._demo_game.towers:
				if str(t.get("type", "")) == "dendritic":
					continue
				var st: Dictionary = _sc._demo_game.tower_effective_stats_cached(t)
				if bool(st.get("buffed", false)):
					buffed_found = true
			_check(buffed_found, "%s: 光环内输出塔获得真实光环增幅" % label)
		else:
			_eq(_sc._demo_game.towers.size(), 1, "%s: 输出塔模式仅 1 座塔" % label)
		if bk == "execute":
			_check(not _sc._execute_primary.is_empty(), "%s: 已标记处决主靶" % label)
			_approx(float(_sc._execute_primary.get("hp", 0.0)) / float(_sc._execute_primary.get("max_hp", 1.0)), 0.22, 0.003, "%s: 主靶初始血线 22%%" % label)
		# 跑若干帧（含真实 update + 渲染）
		_sc._step_game(0.016)
		await process_frame
		await process_frame
		if type_key != "dendritic":
			_check(_sc._demo_renderer._beams.size() > 0, "%s: 真实触发攻击弹道/光束" % label)
		else:
			_check(_sc._demo_game.towers.size() >= 4, "%s: 树突细胞光环布景持续有效" % label)
		if bk == "execute":
			_approx(float(_sc._execute_primary.get("hp", 0.0)) / float(_sc._execute_primary.get("max_hp", 1.0)), 0.22, 0.003, "%s: 跑帧后主靶仍保持 22%% 触发处决" % label)
		else:
			# 木桩血量安全线：不被自动打死
			for rec in _sc._dummy_recs:
				var de: Dictionary = rec["e"]
				if bool(de.get("_dead", false)):
					_fail += 1
					print("  FAIL  %s: 木桩被自动打死" % label)
					break
			_pass += 1
		await _wait_frames(1)
		# 重置执行标记，避免跨形态串扰
		_sc._execute_primary = {}
	print("  · 30 塔形态遍历完成")


# ── 4. towers 页交互控件 ──────────────────────────────────
func _test_tower_controls() -> void:
	print("-- 防御塔页：等级/分支/光环增益/卡片点击 --")
	_sc.set_tab("towers")
	_sc.select_tower("neutrophil", 1, "")
	await _wait_frames(1)
	# 点 Lv.2
	_check(_sc.handle_click(_sc.level_button_rect(1).get_center()), "点击 Lv.2 按钮返回 true")
	_eq(_sc._tower_level, 2, "点击 Lv.2 后等级 == 2")
	_eq(_sc._tower_branch, "burst", "Lv.2 默认选中第一条分支 burst")
	_eq(int(_sc._main_tower.get("level", 0)), 2, "真实塔升到 Lv.2")
	_eq(str(_sc._main_tower.get("branch", "")), "burst", "真实塔分支 == burst")
	await _wait_frames(1)
	# 切到右分支 laser
	_check(_sc.handle_click(_sc.branch_button_rect(1).get_center()), "点击右分支按钮返回 true")
	_eq(_sc._tower_branch, "laser", "分支切到 laser")
	_eq(str(_sc._main_tower.get("branch", "")), "laser", "真实塔分支 == laser")
	_approx(float(_sc._tower_cfg().get("range", 0.0)), 145.0, 0.01, "laser Lv.2 射程 == 145")
	await _wait_frames(1)
	# 点 Lv.3
	_check(_sc.handle_click(_sc.level_button_rect(2).get_center()), "点击 Lv.3 按钮返回 true")
	_eq(_sc._tower_level, 3, "等级 == 3")
	_eq(_sc._tower_branch, "laser", "升 Lv.3 保留分支 laser")
	_eq(int(_sc._main_tower.get("level", 0)), 3, "真实塔升到 Lv.3")
	_approx(float(_sc._main_tower.get("range", 0.0)), 165.0, 0.01, "laser Lv.3 真实射程 == 165")
	await _wait_frames(1)
	# 回 Lv.1 清空分支
	_check(_sc.handle_click(_sc.level_button_rect(0).get_center()), "点击 Lv.1 按钮返回 true")
	_eq(_sc._tower_level, 1, "回 Lv.1")
	_eq(_sc._tower_branch, "", "Lv.1 分支为空")
	_eq(str(_sc._main_tower.get("branch", "x")), "", "Lv.1 真实塔 branch 为空")
	await _wait_frames(1)
	# 再点 Lv.2 时恢复默认第一分支
	_sc.handle_click(_sc.level_button_rect(1).get_center())
	_eq(_sc._tower_branch, "burst", "Lv.1 再切 Lv.2 自动回第一分支 burst")

	# 光环增益开关
	_sc.select_tower("neutrophil", 3, "burst")
	await _wait_frames(1)
	_eq(_sc._aura_buff, false, "光环增益初始关闭")
	var base_dmg: float = float(_sc._main_tower.get("damage", 0.0))
	_check(_sc.handle_click(_sc.aura_button_rect().get_center()), "点击光环增益开关返回 true")
	_eq(_sc._aura_buff, true, "光环增益已开启")
	_eq(_sc._demo_game.towers.size(), 2, "开启后在塔旁放置 1 座树突细胞")
	var aura_t: Dictionary = {}
	for t in _sc._demo_game.towers:
		if str(t.get("type", "")) == "dendritic":
			aura_t = t
	_check(not aura_t.is_empty(), "光环塔类型 == dendritic")
	_eq(int(aura_t.get("level", 0)), 3, "光环塔为满级 Lv.3")
	_sc._demo_game.ensure_aura_cache()
	var buffed_stats: Dictionary = _sc._demo_game.tower_effective_stats_cached(_sc._main_tower)
	_check(bool(buffed_stats.get("buffed", false)), "主塔获得真实光环增益")
	_check(float(buffed_stats.get("damage", 0.0)) > base_dmg, "光环增益后主塔有效伤害提高")
	await _wait_frames(2)
	# 关闭光环增益
	_check(_sc.handle_click(_sc.aura_button_rect().get_center()), "再次点击光环开关返回 true")
	_eq(_sc._aura_buff, false, "光环增益已关闭")
	_eq(_sc._demo_game.towers.size(), 1, "关闭后移除树突细胞，仅剩主塔")
	await _wait_frames(1)
	# 树突细胞 + 光环开关（追加输出塔）
	_sc.select_tower("dendritic", 3, "empower")
	await _wait_frames(1)
	_eq(_sc._demo_game.towers.size(), 4, "树突细胞 Lv.3 默认带 3 座输出塔")
	_sc.handle_click(_sc.aura_button_rect().get_center())
	_eq(_sc._demo_game.towers.size(), 5, "树突细胞开光环增益追加第 4 座输出塔")
	_sc.handle_click(_sc.aura_button_rect().get_center())
	_eq(_sc._demo_game.towers.size(), 4, "再关恢复 4 座")
	await _wait_frames(1)

	# 点击 6 张塔卡片
	for i in range(Data.TOWER_ORDER.size()):
		var tk: String = str(Data.TOWER_ORDER[i])
		_check(_sc.handle_click(_sc.list_item_rect(i).get_center()), "点击塔卡片 %d (%s) 返回 true" % [i, tk])
		_eq(_sc._tower_type, tk, "选中塔切换为 %s" % tk)
		await _wait_frames(1)
	# 无效参数安全
	var before_type: String = _sc._tower_type
	_sc.select_tower("not_a_tower", 2, "x")
	_eq(_sc._tower_type, before_type, "无效塔 key 被忽略")
	_sc.select_tower("neutrophil", 99, "bad")
	_eq(_sc._tower_level, 3, "非法等级 99 夹紧到 3")
	_eq(_sc._tower_branch, "burst", "非法分支回退第一条分支")
	_sc.select_tower("neutrophil", 0, "")
	_eq(_sc._tower_level, 1, "非法等级 0 夹紧到 1")
	await _wait_frames(1)
	# towers 动作按钮点击
	for i in range(_sc._actions_for_tab().size()):
		var key: String = str(_sc._actions_for_tab()[i]["key"])
		_check(_sc.handle_click(_sc.action_button_rect(i).get_center()), "点击 towers 动作 %s 返回 true" % key)
		await _wait_frames(1)
	_sc._execute_primary = {}


# ── 5. 其余页签的列表/动作栏几何 ──────────────────────────
func _test_layout_all_tabs() -> void:
	print("-- 全部页签列表与动作按钮几何 --")
	var panel: Rect2 = _sc.left_panel_rect()
	var action_bar: Rect2 = _sc.action_bar_rect()
	var expected_counts := {"towers": 5, "enemies": 7, "bosses": 6, "mutations": 4}
	var expected_items := {"towers": 6, "enemies": 9, "bosses": 4, "mutations": 6}
	for tab_key in _sc.TAB_KEYS:
		_sc.set_tab(tab_key)
		var items: Array = []
		for i in range(int(expected_items[tab_key])):
			var r: Rect2 = _sc.list_item_rect(i)
			_check(r.size.x > 0.0 and r.size.y > 0.0, "%s: 列表项 %d 有效" % [tab_key, i])
			items.append(r)
		_check(_all_rects_in(items, panel), "%s: 全部列表项都在左面板内" % tab_key)
		_check(_rects_disjoint(items), "%s: 全部列表项互不重叠" % tab_key)
		_eq(_sc.list_item_rect(int(expected_items[tab_key])), Rect2(), "%s: 越界列表项返回空矩形" % tab_key)
		var acts: Array = _sc._actions_for_tab()
		_eq(acts.size(), int(expected_counts[tab_key]), "%s: 动作按钮数量 == %d" % [tab_key, int(expected_counts[tab_key])])
		var rects: Array = []
		for i in range(acts.size()):
			var ar: Rect2 = _sc.action_button_rect(i)
			_check(ar.position.x >= 8.0 and ar.end.x <= 1144.0 and ar.position.y >= 560.0 and ar.end.y <= 640.0, "%s: 动作按钮 %d (%s) 在底部动作栏内" % [tab_key, i, str(acts[i]["key"])])
			rects.append(ar)
		_check(_rects_disjoint(rects), "%s: 动作按钮互不重叠" % tab_key)
		_check(_all_rects_in(rects, action_bar), "%s: 动作按钮全部位于动作栏面板内" % tab_key)
		_eq(_sc.action_button_rect(acts.size()), Rect2(), "%s: 越界动作按钮返回空矩形" % tab_key)
		await _wait_frames(1)
	_sc.set_tab("towers")
	await _wait_frames(1)


# ── 6. 9 种病原体 + 状态/动作 ─────────────────────────────
func _test_enemies() -> void:
	print("-- 全部 9 种病原体 --")
	for kind in Data.ENEMY_ORDER:
		var k: String = str(kind)
		_sc.select_enemy(k)
		_eq(_sc._tab, "enemies", "%s: 切到 enemies 页签" % k)
		_eq(_sc._enemy_kind, k, "%s: 当前选中一致" % k)
		_eq(_sc._main_recs.size(), 1, "%s: 舞台生成 1 个实体" % k)
		var e: Dictionary = _alive_main()
		_check(not e.is_empty(), "%s: 实体存活" % k)
		_eq(str(e.get("kind", "")), k, "%s: 游戏敌 kind 一致" % k)
		_eq(str(e.get("boss_variant", "")), "", "%s: 普通敌人无 Boss 变体" % k)
		# 初始位置在中央 (15,5)
		var c0: Vector2 = Data.cell_center(Vector2i(15, 5))
		_approx(e.get("pos", Vector2.ZERO).distance_to(c0), 0.0, 0.5, "%s: 初始生成在舞台中央 (15,5)" % k)
		await _drive(4, 0.03)
		e = _alive_main()
		_check(not e.is_empty(), "%s: 跑帧后仍存活（不自动死亡/不漏怪）" % k)
		var p: Vector2 = e.get("pos", Vector2.ZERO)
		var x0: float = Data.cell_center(Vector2i(12, 5)).x
		var x1: float = Data.cell_center(Vector2i(18, 5)).x
		_check(p.x >= x0 - 1.0 and p.x <= x1 + 1.0, "%s: 在格 (12,5)↔(18,5) 范围内巡航" % k)
		_approx(p.y, c0.y, 1.0, "%s: 巡航 y 保持在中央行" % k)
		# 不会漏怪扣血
		_eq(_sc._demo_game.health, Data.MAX_HEALTH, "%s: 演示中生命值保持满" % k)
	await _wait_frames(1)

	# 状态与动作（以 bacteria 为演示载体）
	print("-- 病原体状态/动作触发 --")
	_sc.select_enemy("bacteria")
	await _wait_frames(1)
	var e: Dictionary = _alive_main()
	_sc.trigger_action("slow")
	_check(float(e.get("slow_timer", 0.0)) > 0.0, "减速：slow_timer > 0")
	_check(float(e.get("slow_factor", 0.0)) > 0.0, "减速：slow_factor > 0")
	await _wait_frames(1)
	_sc.trigger_action("poison")
	_check(float(e.get("poison_timer", 0.0)) > 0.0, "中毒：poison_timer > 0")
	_approx(float(e.get("poison_dps", 0.0)), 9.0, 0.01, "中毒：poison_dps 写入")
	await _wait_frames(1)
	_sc.trigger_action("burn")
	_check(float(e.get("burn_timer", 0.0)) > 0.0, "灼烧：burn_timer > 0")
	_approx(float(e.get("burn_dps", 0.0)), 9.0, 0.01, "灼烧：burn_dps 写入")
	await _wait_frames(1)
	_sc.trigger_action("weaken")
	_check(float(e.get("vulnerable_timer", 0.0)) > 0.0, "虚弱：vulnerable_timer > 0")
	_approx(float(e.get("vulnerable_bonus", 0.0)), 0.35, 0.001, "虚弱：vulnerable_bonus == 0.35")
	await _wait_frames(2)
	# 处决受击
	_sc.select_enemy("bacteria")
	await _wait_frames(1)
	e = _alive_main()
	var hp0: float = float(e.get("hp", 0.0))
	_sc._demo_renderer._floaters.clear()
	_sc.trigger_action("execute_hit")
	_check(float(e.get("hp", 0.0)) < hp0, "处决受击：真实扣血")
	_check(not bool(e.get("_dead", false)), "处决受击：高血演示体存活")
	_check(_sc._demo_renderer._floaters.size() > 0, "处决受击：Renderer 产生处决飘字/特效")
	await _wait_frames(1)
	# 破盾
	_sc.select_enemy("shield")
	await _wait_frames(1)
	e = _alive_main()
	_check(float(e.get("shield", 0.0)) > 0.0, "护盾菌初始有盾")
	_sc._demo_renderer._rings.clear()
	_sc.trigger_action("shield_break")
	_eq(float(e.get("shield", 0.0)), 0.0, "破盾：shield 清 0")
	_check(_sc._demo_renderer._rings.size() > 0, "破盾：Renderer 产生破盾环/棱片")
	await _drive(3, 0.05)
	# 护盾 1.5s 后自动重补（用大 dt 驱赶计时）
	await _drive(22, 0.1)
	e = _alive_main()
	_check(float(e.get("shield", 0.0)) > 0.0, "破盾后延迟自动重补护盾")
	await _wait_frames(1)
	# 击杀 / 分裂 + 1.4s 重生
	_sc.select_enemy("splitter")
	await _wait_frames(1)
	_sc._demo_renderer._rings.clear()
	_sc.trigger_action("kill")
	_check(bool(_sc._main_recs[0]["e"].get("_dead", false)), "击杀：分裂菌死亡")
	_eq(_count_enemies_kind("spore"), 2, "击杀分裂菌：真实分裂出 2 只孢子")
	_approx(_sc._respawn_t, 1.4, 0.05, "击杀：进入 1.4s 重生倒计时")
	_check(_sc._demo_renderer._rings.size() > 0, "击杀：Renderer 产生击杀特效")
	await _drive(16, 0.1)
	_eq(_sc._respawn_t, 0.0, "1.4s 后重生倒计时归零")
	var re: Dictionary = _alive_main()
	_check(not re.is_empty() and str(re.get("kind", "")) == "splitter", "1.4s 后在舞台中央重新生成所选实体")
	await _wait_frames(1)
	# 点击全部 7 个动作按钮
	for i in range(7):
		var act_key: String = str(_sc._actions_for_tab()[i]["key"])
		_check(_sc.handle_click(_sc.action_button_rect(i).get_center()), "点击 enemies 动作 %s 返回 true" % act_key)
		await _wait_frames(1)
		if _sc._respawn_t > 0.0:
			await _drive(16, 0.1)
	# 恢复
	_sc.select_enemy("bacteria")
	await _wait_frames(1)


# ── 7. 4 档 Boss 变体 + 6 个 Boss 动作 ────────────────────
func _test_bosses() -> void:
	print("-- 全部 4 档 Boss 变体 --")
	for vkey in Data.BOSS_VARIANT_ORDER:
		var vk: String = str(vkey)
		_sc.select_boss(vk)
		_eq(_sc._tab, "bosses", "%s: 切到 bosses 页签" % vk)
		_eq(_sc._boss_variant, vk, "%s: 选中变体一致" % vk)
		_eq(_sc._main_recs.size(), 1, "%s: 舞台生成 1 个 Boss" % vk)
		var e: Dictionary = _alive_main()
		_expect_boss_fields(e, vk)
		_check(_sc._demo_renderer._rings.size() > 0, "%s: 出场演出触发真实 boss_spawn 特效" % vk)
		_check(_sc._demo_renderer._alarm_t > 0.0, "%s: 出场演出触发屏幕警报计时" % vk)
		var c0: Vector2 = Data.cell_center(Vector2i(15, 5))
		_approx(e.get("pos", Vector2.ZERO).distance_to(c0), 0.0, 0.5, "%s: Boss 生成于舞台中央" % vk)
		await _drive(4, 0.03)
		e = _alive_main()
		_check(not e.is_empty(), "%s: 跑帧后 Boss 存活" % vk)
		var x0: float = Data.cell_center(Vector2i(12, 5)).x
		var x1: float = Data.cell_center(Vector2i(18, 5)).x
		_check(e.get("pos", Vector2.ZERO).x >= x0 - 1.0 and e.get("pos", Vector2.ZERO).x <= x1 + 1.0, "%s: Boss 在 (12,5)↔(18,5) 巡航" % vk)
		_check(bool(e.get("enraged", false)) == false, "%s: 默认未狂暴" % vk)
		await _wait_frames(1)

		# 6 个 Boss 动作逐项验证
		_sc._demo_renderer._rings.clear()
		_sc.trigger_action("boss_spawn")
		_check(_sc._demo_renderer._alarm_t > 0.0 and _sc._demo_renderer._rings.size() > 0, "%s: 动作 出场演出" % vk)
		await _wait_frames(1)

		_sc._demo_renderer._telegraphs.clear()
		_sc.trigger_action("boss_summon")
		_check(_sc._extra_entities.size() > 0, "%s: 动作 召唤援军生成真实随从" % vk)
		_check(_sc._demo_game.enemies.size() > 1, "%s: 随从已加入真实战场" % vk)
		_check(_sc._demo_renderer._telegraphs.size() > 0, "%s: 召唤触发落点前摇预警圈" % vk)
		await _drive(2, 0.03)

		var boss_now: Dictionary = _alive_main()
		var shmax: float = float(boss_now.get("shield_max", 0.0))
		_check(shmax > 0.0, "%s: Boss 拥有真实护盾上限" % vk)
		_sc.trigger_action("shield_break")
		_eq(float(boss_now.get("shield", 0.0)), 0.0, "%s: 可触发破盾" % vk)
		_sc._demo_renderer._rings.clear()
		_sc.trigger_action("boss_shield")
		_approx(float(boss_now.get("shield", 0.0)), shmax, 0.01, "%s: 动作 护盾再生恢复护盾上限" % vk)
		_check(_sc._demo_renderer._rings.size() > 0, "%s: 护盾再生触发特效环" % vk)
		await _wait_frames(1)

		_sc.trigger_action("boss_enrage")
		boss_now = _alive_main()
		_check(bool(boss_now.get("enraged", false)), "%s: 动作 触发狂暴进入真实狂暴态" % vk)
		var thr: float = float(Data.boss_variant_def(vk).get("enrage_threshold", 0.3))
		_check(float(boss_now.get("hp", 0.0)) / float(boss_now.get("max_hp", 1.0)) <= thr + 0.001, "%s: 狂暴血量低于阈值" % vk)
		_check(_sc._demo_renderer._boss_fx_t > 0.0, "%s: 狂暴触发全屏压暗/扭曲演出" % vk)
		await _wait_frames(1)

		_sc._demo_renderer._rings.clear()
		_sc.trigger_action("boss_death_burst")
		_check(_sc._extra_entities.size() >= 4, "%s: 动作 母体裂解爆出孢子潮" % vk)
		_check(_sc._demo_renderer._rings.size() > 0, "%s: 母体裂解触发特效环" % vk)
		await _wait_frames(1)

		# 击杀后 1.4s 自动重生
		_sc._demo_renderer._rings.clear()
		_sc.trigger_action("boss_kill")
		_check(bool(e.get("_dead", false)), "%s: 动作 首领击破击杀 Boss" % vk)
		_check(_sc._respawn_t > 0.0, "%s: 击破后进入重生倒计时" % vk)
		_check(_sc._demo_renderer._rings.size() > 0, "%s: 首领击破触发大型击破特效" % vk)
		await _drive(16, 0.1)
		var born: Dictionary = _alive_main()
		_expect_boss_fields(born, vk)
		_check(_sc._demo_game.enemies.size() == 1, "%s: 重生后仅 1 个 Boss（旧随从已清理）" % vk)
		await _wait_frames(1)

		# 点击全部 6 个 Boss 动作按钮
		for i in range(6):
			var act_key: String = str(_sc._actions_for_tab()[i]["key"])
			_check(_sc.handle_click(_sc.action_button_rect(i).get_center()), "点击 bosses 动作 %s 返回 true" % act_key)
			await _wait_frames(1)
			if _sc._respawn_t > 0.0:
				await _drive(16, 0.1)
	# 无效变体忽略
	_sc.select_boss("brood")
	var keep_variant: String = _sc._boss_variant
	_sc.select_boss("no_such_boss")
	_eq(_sc._boss_variant, keep_variant, "无效 Boss 变体 key 被忽略")
	await _wait_frames(1)


func _expect_boss_fields(e: Dictionary, vk: String) -> void:
	_check(not e.is_empty(), "%s: Boss 实体存在" % vk)
	if e.is_empty():
		return
	_eq(str(e.get("kind", "")), "boss", "%s: 实体 kind == boss" % vk)
	_eq(str(e.get("boss_variant", "")), vk, "%s: boss_variant == %s" % [vk, vk])
	_eq(float(e.get("max_hp", 0.0)), 5000.0, "%s: 演示 Boss max_hp == 5000" % vk)
	_check(float(e.get("shield_max", 0.0)) > 0.0, "%s: Boss 带护盾" % vk)


# ── 8. 6 种变异 + 动作 ────────────────────────────────────
func _test_mutations() -> void:
	print("-- 全部 6 种变异 --")
	for mkey in Data.MUTATION_ORDER:
		var mk: String = str(mkey)
		_sc.select_mutation(mk)
		_eq(_sc._tab, "mutations", "%s: 切到 mutations 页签" % mk)
		_eq(_sc._mutation_key, mk, "%s: 选中变异一致" % mk)
		_check(_sc._main_recs.size() >= 1, "%s: 舞台生成演示实体" % mk)
		if mk == "split_boost":
			_eq(_sc._main_recs.size(), 1, "split_boost: 自动用分裂菌作演示载体")
			var sp: Dictionary = _alive_main()
			_eq(str(sp.get("kind", "")), "splitter", "split_boost: 载体 kind == splitter")
			_eq(str(sp.get("mutation", "")), "split_boost", "split_boost: 载体携带变异")
		else:
			_eq(_sc._main_recs.size(), 2, "%s: 生成高血细菌 + 分裂菌双演示体" % mk)
			var has_b: bool = false
			var has_s: bool = false
			for rec in _sc._main_recs:
				var me: Dictionary = rec["e"]
				_eq(str(me.get("mutation", "")), mk, "%s: 演示体携带变异 %s" % [mk, str(me.get("kind", ""))])
				if str(me.get("kind", "")) == "bacteria":
					has_b = true
				if str(me.get("kind", "")) == "splitter":
					has_s = true
			_check(has_b, "%s: 含高血 bacteria" % mk)
			_check(has_s, "%s: 含 splitter 展示分裂" % mk)
		if mk == "frenzy":
			for rec in _sc._main_recs:
				var fe: Dictionary = rec["e"]
				_approx(float(fe.get("hp", 0.0)) / float(fe.get("max_hp", 1.0)), 0.45, 0.02, "frenzy: 默认血量设在 45%")
		await _drive(3, 0.04)
		var e0: Dictionary = _alive_main()
		_check(not e0.is_empty(), "%s: 跑帧后演示体存活" % mk)
		var x0: float = Data.cell_center(Vector2i(12, 5)).x
		var x1: float = Data.cell_center(Vector2i(18, 5)).x
		_check(e0.get("pos", Vector2.ZERO).x >= x0 - 1.0 and e0.get("pos", Vector2.ZERO).x <= x1 + 1.0, "%s: 演示体在 (12,5)↔(18,5) 巡航" % mk)
		if mk == "frenzy":
			_check(bool(e0.get("frenzy", false)), "frenzy: 真实触发狂化状态（红晕/火星）")
		if mk == "regen":
			_check(float(e0.get("hp", 0.0)) >= 0.44 * float(e0.get("max_hp", 1.0)), "regen: 再生机制生效不死亡")
		await _wait_frames(1)

	print("-- 变异动作触发 --")
	# 触发受击：验证甲壳硬化 -25% / 隔热膜不影响直接伤害
	_sc.select_mutation("armored")
	await _wait_frames(1)
	var eb: Dictionary = _alive_main()
	var hp_a0: float = float(eb.get("hp", 0.0))
	_sc.trigger_action("mut_hit")
	var delta_a: float = hp_a0 - float(eb.get("hp", 0.0))
	_approx(delta_a, 260.0 * 0.75, 0.01, "armored: 直接伤害 -25%%（实际 -%.2f）" % delta_a)
	_check(_sc._demo_renderer._floaters.size() > 0, "mut_hit: 触发真实受击飘字")
	await _wait_frames(1)

	_sc.select_mutation("insulated")
	await _wait_frames(1)
	var eb2: Dictionary = _alive_main()
	var hp_b0: float = float(eb2.get("hp", 0.0))
	_sc.trigger_action("mut_hit")
	var delta_b: float = hp_b0 - float(eb2.get("hp", 0.0))
	_approx(delta_b, 260.0, 0.01, "insulated: 直接攻击不受隔热膜影响（实际 -%.2f）" % delta_b)
	await _wait_frames(1)

	# 半血狂化
	_sc.select_mutation("frenzy")
	await _wait_frames(1)
	_sc.trigger_action("mut_frenzy")
	var ef: Dictionary = _alive_main()
	_approx(float(ef.get("hp", 0.0)) / float(ef.get("max_hp", 1.0)), 0.45, 0.01, "mut_frenzy: 血量设至 45%")
	_check(bool(ef.get("frenzy", false)), "mut_frenzy: 触发狂化状态")
	await _wait_frames(1)

	# 触发分裂：split_boost 载体分裂为 4 只孢子
	_sc.select_mutation("split_boost")
	await _wait_frames(1)
	var sp0: Dictionary = _alive_main()
	_sc._demo_renderer._rings.clear()
	_sc.trigger_action("mut_split")
	_check(bool(sp0.get("_dead", false)), "mut_split: 分裂菌被击破")
	_eq(_count_enemies_kind("spore"), 4, "mut_split: 增殖变异真实分裂 4 只孢子")
	_check(_sc._respawn_t > 0.0, "mut_split: 进入 1.4s 重生倒计时")
	_check(_sc._demo_renderer._rings.size() > 0, "mut_split: Renderer 产生分裂/击杀特效")
	await _drive(16, 0.1)
	var sp_back: Dictionary = _alive_main()
	_eq(str(sp_back.get("kind", "")), "splitter", "mut_split: 1.4s 后重新生成分裂菌")
	_approx(float(sp_back.get("hp", 0.0)) / float(sp_back.get("max_hp", 1.0)), 0.86, 0.02, "mut_split: 重生后血量复位 86%")
	await _wait_frames(1)

	# 重置演示
	_sc.select_mutation("regen")
	await _wait_frames(1)
	_sc.trigger_action("mut_hit")
	_sc.trigger_action("mut_reset")
	await _wait_frames(1)
	var er: Dictionary = _alive_main()
	_approx(float(er.get("hp", 0.0)) / float(er.get("max_hp", 1.0)), 0.86, 0.02, "mut_reset: 重置后血量恢复 86%")
	_eq(_sc._respawn_t, 0.0, "mut_reset: 无残留重生计时")

	# 点击全部 4 个变异动作按钮
	for i in range(4):
		var act_key: String = str(_sc._actions_for_tab()[i]["key"])
		_check(_sc.handle_click(_sc.action_button_rect(i).get_center()), "点击 mutations 动作 %s 返回 true" % act_key)
		await _wait_frames(1)
		if _sc._respawn_t > 0.0:
			await _drive(16, 0.1)
	# 无效变异忽略
	_sc.select_mutation("armored")
	_sc.select_mutation("not_a_mutation")
	_eq(_sc._mutation_key, "armored", "无效变异 key 被忽略")


# ── 9. 倍速 / 音效 / 键盘 / 悬停绘制 ──────────────────────
func _test_controls() -> void:
	print("-- 倍速/音效开关/键盘快捷键 --")
	_sc.set_tab("towers")
	_sc.select_tower("neutrophil", 1, "")
	await _wait_frames(1)
	_eq(_sc._demo_speed, 1.0, "倍速默认 1x")
	_check(_sc.handle_click(_sc.speed_button_rect().get_center()), "点击倍速按钮返回 true")
	_eq(_sc._demo_speed, 2.0, "倍速 1x → 2x")
	await _wait_frames(1)
	_check(_sc.handle_click(_sc.speed_button_rect().get_center()), "再次点击倍速返回 true")
	_eq(_sc._demo_speed, 0.5, "倍速 2x → 0.5x")
	await _wait_frames(1)
	_check(_sc.handle_click(_sc.speed_button_rect().get_center()), "第三次点击倍速返回 true")
	_eq(_sc._demo_speed, 1.0, "倍速 0.5x → 1x 循环")
	# 验证倍速真实作用到 update（0.5x 时冷却衰减更慢）
	_sc.select_tower("killer_t", 1, "")
	_sc._main_tower["cooldown"] = 0.0
	_sc._demo_speed = 0.5
	_sc._demo_renderer._reset_fx()
	_sc._step_game(0.05)
	_check(_sc._demo_renderer._beams.size() > 0, "0.5x 倍速正常驱动真实开火")
	_sc._main_tower["cooldown"] = 1.0
	_sc._step_game(0.1)
	var cd_half: float = float(_sc._main_tower.get("cooldown", 0.0))
	_sc.select_tower("killer_t", 1, "")
	_sc._main_tower["cooldown"] = 0.0
	_sc._demo_speed = 2.0
	_sc._demo_renderer._reset_fx()
	_sc._step_game(0.05)
	_check(_sc._demo_renderer._beams.size() > 0, "2x 倍速正常驱动真实开火")
	_sc._main_tower["cooldown"] = 1.0
	_sc._step_game(0.1)
	var cd_double: float = float(_sc._main_tower.get("cooldown", 0.0))
	_approx(cd_half, 0.95, 0.005, "0.5x 倍速：0.1s 真实时间仅推进 0.05s 冷却")
	_approx(cd_double, 0.80, 0.005, "2x 倍速：0.1s 真实时间推进 0.20s 冷却")
	_sc._demo_speed = 1.0
	await _wait_frames(1)

	# 音效开关：默认开 → 触发动作发 sfx_requested；静音后不发
	_eq(_sc._sfx_enabled, true, "音效开关默认开启")
	_sfx_log.clear()
	_sc.set_tab("towers")
	_sc.select_tower("neutrophil", 1, "")
	await _wait_frames(1)
	_sfx_log.clear()
	_sc.trigger_action("upgrade_pulse")
	_check(_sfx_log.has("upgrade"), "音效开：upgrade_pulse 转发 sfx_requested(upgrade)")
	_sfx_log.clear()
	var sc_before: bool = _sc._sfx_enabled
	_check(_sc.handle_click(_sc.sfx_button_rect().get_center()), "点击音效按钮返回 true")
	_eq(_sc._sfx_enabled, not sc_before, "点击音效按钮切换开关")
	_eq(_sc._sfx_enabled, false, "音效已静音")
	_sfx_log.clear()
	_sc.trigger_action("fire")
	_check(_sfx_log.is_empty(), "音效关：立即开火不转发任何 sfx_requested")
	await _wait_frames(1)
	_check(_sc.handle_click(_sc.sfx_button_rect().get_center()), "再次点击音效按钮返回 true")
	_eq(_sc._sfx_enabled, true, "音效恢复开启")
	_sfx_log.clear()
	_sc.trigger_action("upgrade_pulse")
	_check(_sfx_log.has("upgrade"), "音效恢复后重新转发 sfx_requested")
	await _wait_frames(1)

	# 键盘：1-4 切页签
	_check(_sc.handle_key(KEY_2), "KEY_2 返回 true")
	_eq(_sc._tab, "enemies", "KEY_2 → enemies 页签")
	_check(_sc.handle_key(KEY_3), "KEY_3 返回 true")
	_eq(_sc._tab, "bosses", "KEY_3 → bosses 页签")
	_check(_sc.handle_key(KEY_4), "KEY_4 返回 true")
	_eq(_sc._tab, "mutations", "KEY_4 → mutations 页签")
	_check(_sc.handle_key(KEY_1), "KEY_1 返回 true")
	_eq(_sc._tab, "towers", "KEY_1 → towers 页签")
	await _wait_frames(1)

	# 键盘：左右/上下切换当前列表项
	_sc.set_tab("towers")
	_sc.select_tower("neutrophil", 1, "")
	await _wait_frames(1)
	_check(_sc.handle_key(KEY_RIGHT), "KEY_RIGHT 返回 true")
	_eq(_sc._tower_type, "macrophage", "towers: KEY_RIGHT → 下一座塔")
	_check(_sc.handle_key(KEY_LEFT), "KEY_LEFT 返回 true")
	_eq(_sc._tower_type, "neutrophil", "towers: KEY_LEFT → 上一座塔")
	_check(_sc.handle_key(KEY_LEFT), "towers 首项 KEY_LEFT 返回 true")
	_eq(_sc._tower_type, "dendritic", "towers: KEY_LEFT 循环到末项 dendritic")
	_check(_sc.handle_key(KEY_DOWN), "KEY_DOWN 返回 true")
	_eq(_sc._tower_type, "neutrophil", "towers: KEY_DOWN 循环回首项")
	_check(_sc.handle_key(KEY_UP), "KEY_UP 返回 true")
	_eq(_sc._tower_type, "dendritic", "towers: KEY_UP → 上一项（循环）")
	await _wait_frames(1)
	_sc.set_tab("enemies")
	_sc.select_enemy("virus")
	await _wait_frames(1)
	_sc.handle_key(KEY_DOWN)
	_eq(_sc._enemy_kind, "bacteria", "enemies: KEY_DOWN → bacteria")
	_sc.handle_key(KEY_UP)
	_eq(_sc._enemy_kind, "virus", "enemies: KEY_UP → virus")
	_sc.set_tab("bosses")
	_sc.select_boss("aegis")
	await _wait_frames(1)
	_sc.handle_key(KEY_RIGHT)
	_eq(_sc._boss_variant, "brood", "bosses: KEY_RIGHT → brood")
	_sc.handle_key(KEY_LEFT)
	_eq(_sc._boss_variant, "aegis", "bosses: KEY_LEFT → aegis")
	_sc.set_tab("mutations")
	_sc.select_mutation("armored")
	await _wait_frames(1)
	_sc.handle_key(KEY_DOWN)
	_eq(_sc._mutation_key, "insulated", "mutations: KEY_DOWN → insulated")
	_sc.handle_key(KEY_UP)
	_eq(_sc._mutation_key, "armored", "mutations: KEY_UP → armored")
	await _wait_frames(1)

	# SPACE：立即开火/演示
	_sc.set_tab("towers")
	_sc.select_tower("killer_t", 3, "execute")
	await _wait_frames(1)
	_sc._demo_renderer._reset_fx()
	_check(_sc.handle_key(KEY_SPACE), "towers: KEY_SPACE 返回 true")
	_check(_sc._demo_renderer._beams.size() > 0, "towers: KEY_SPACE 触发立即开火")
	_approx(float(_sc._execute_primary.get("hp", 0.0)) / float(_sc._execute_primary.get("max_hp", 1.0)), 0.22, 0.003, "towers: SPACE 时处决主靶保持 22%")
	await _wait_frames(1)
	_sc.set_tab("enemies")
	_sc.select_enemy("bacteria")
	await _wait_frames(1)
	_sc._demo_renderer._floaters.clear()
	_check(_sc.handle_key(KEY_SPACE), "enemies: KEY_SPACE 返回 true")
	_check(_sc._demo_renderer._floaters.size() > 0, "enemies: KEY_SPACE 触发演示受击")
	await _wait_frames(1)
	_sc.set_tab("bosses")
	_sc.select_boss("sky_lord")
	await _wait_frames(1)
	_sc._demo_renderer._rings.clear()
	_check(_sc.handle_key(KEY_SPACE), "bosses: KEY_SPACE 返回 true")
	_check(_sc._demo_renderer._rings.size() > 0, "bosses: KEY_SPACE 触发 Boss 出场演出")
	await _wait_frames(1)
	_sc.set_tab("mutations")
	_sc.select_mutation("armored")
	await _wait_frames(1)
	_sc._demo_renderer._floaters.clear()
	var hp_m0: float = float(_alive_main().get("hp", 0.0))
	_check(_sc.handle_key(KEY_SPACE), "mutations: KEY_SPACE 返回 true")
	_check(float(_alive_main().get("hp", 0.0)) < hp_m0, "mutations: KEY_SPACE 触发演示受击")
	# 未绑定键不消费
	_eq(_sc.handle_key(KEY_F1), false, "未绑定键 KEY_F1 返回 false（不拦截其他快捷键）")
	await _wait_frames(2)


# ── 10. 点击所有按钮区域不越界且无报错 ────────────────────
func _test_click_all_buttons() -> void:
	print("-- 点击全部页签/列表/控件/动作按钮 --")
	_sc.set_tab("towers")
	# 顶栏 4 页签 + 音效 + 倍速（返回按钮留到生命周期测试）
	for i in range(4):
		_check(_sc.handle_click(_sc.tab_rect(i).get_center()), "点击顶栏页签 %d 返回 true" % i)
		_eq(_sc._tab, _sc.TAB_KEYS[i], "顶栏页签 %d → %s" % [i, _sc.TAB_KEYS[i]])
		await _wait_frames(1)
	_sc.set_tab("towers")
	await _wait_frames(1)
	var sfx_before: bool = _sc._sfx_enabled
	_sc.handle_click(_sc.sfx_button_rect().get_center())
	_eq(_sc._sfx_enabled, not sfx_before, "顶栏音效按钮可点击切换")
	_sc.handle_click(_sc.sfx_button_rect().get_center())
	_eq(_sc._sfx_enabled, sfx_before, "顶栏音效按钮再次点击恢复")
	var sp_before: float = _sc._demo_speed
	_sc.handle_click(_sc.speed_button_rect().get_center())
	_check(_sc._demo_speed != sp_before, "顶栏倍速按钮可点击切换")
	await _wait_frames(1)
	# 各页签全部列表项
	var item_counts := {"towers": 6, "enemies": 9, "bosses": 4, "mutations": 6}
	for tab_key in _sc.TAB_KEYS:
		_sc.set_tab(tab_key)
		await _wait_frames(1)
		for i in range(int(item_counts[tab_key])):
			_check(_sc.handle_click(_sc.list_item_rect(i).get_center()), "%s: 点击列表项 %d 返回 true" % [tab_key, i])
			await _wait_frames(1)
		# 该页签全部动作按钮
		var acts: Array = _sc._actions_for_tab()
		for i in range(acts.size()):
			_check(_sc.handle_click(_sc.action_button_rect(i).get_center()), "%s: 点击动作按钮 %d 返回 true" % [tab_key, i])
			await _wait_frames(1)
			if _sc._respawn_t > 0.0:
				await _drive(16, 0.1)
	# towers 页全部分支/等级/光环控件（含 Lv.2/3 两分支）
	_sc.set_tab("towers")
	await _wait_frames(1)
	for lv_idx in range(3):
		_sc.handle_click(_sc.level_button_rect(lv_idx).get_center())
		await _wait_frames(1)
	for b_idx in range(2):
		_sc.select_tower("neutrophil", 2, "burst")
		await _wait_frames(1)
		_check(_sc.handle_click(_sc.branch_button_rect(b_idx).get_center()), "点击分支按钮 %d 返回 true" % b_idx)
		await _wait_frames(1)
	_check(_sc.handle_click(_sc.aura_button_rect().get_center()), "点击光环增益按钮返回 true")
	await _wait_frames(1)
	_check(_sc.handle_click(_sc.aura_button_rect().get_center()), "再次点击光环增益按钮返回 true")
	# 中央舞台空白点击被吃掉不穿透
	_check(_sc.handle_click(Vector2(700.0, 320.0)), "点击舞台空白区域返回 true（不穿透战场）")
	_check(_sc.handle_click(Vector2(60.0, 300.0)), "点击左面板空白区域返回 true")
	await _wait_frames(1)


# ── 11. 关闭 / 重开生命周期 ───────────────────────────────
func _test_close_lifecycle() -> void:
	print("-- 关闭与重开生命周期 --")
	_sc.set_tab("towers")
	_sc.select_tower("plasma", 3, "storm")
	_sc._step_game(0.05)
	await _wait_frames(2)
	_check(_sc._demo_renderer._beams.size() > 0 or _sc._demo_renderer._rings.size() > 0, "关闭前存在真实特效数据")

	_closed_count = 0
	_sc.close()
	await _wait_frames(2)
	_eq(_closed_count, 1, "close() 触发一次 closed 信号")
	_eq(_sc.is_open(), false, "close() 后 is_open == false")
	_eq(_sc.visible, false, "close() 后 visible == false")
	_eq(_sc.is_processing(), false, "close() 后 is_processing == false")
	_eq(_sc._demo_renderer.is_processing(), false, "close() 后 _demo_renderer 停止处理")
	_eq(_sc._demo_renderer.visible, false, "close() 后 _demo_renderer 隐藏")
	_eq(_sc._overlay.visible, false, "close() 后 _overlay 隐藏")
	_check(_sc._demo_renderer._beams.is_empty(), "close() 清理 _beams（_reset_fx）")
	_check(_sc._demo_renderer._particles.is_empty(), "close() 清理 _particles")
	_check(_sc._demo_renderer._rings.is_empty(), "close() 清理 _rings")
	_check(_sc._demo_renderer._floaters.is_empty(), "close() 清理 _floaters")
	_check(_sc._demo_game.enemies.is_empty(), "close() 后演示敌人清空")
	_check(_sc._demo_game.towers.is_empty(), "close() 后演示塔清空")
	_eq(_sc.handle_click(Vector2(600, 300)), false, "关闭后 handle_click 返回 false")
	_eq(_sc.handle_key(KEY_1), false, "关闭后 handle_key 返回 false")
	# 关闭态手动 _process 不产生副作用
	var t_before: float = _sc._time
	_sc._process(0.05)
	_approx(_sc._time, t_before, 0.0001, "关闭态手动 _process 不推进内部计时")
	# 再次 close 不重复发信号
	_sc.close()
	_eq(_closed_count, 1, "重复 close() 不重复触发 closed 信号")
	await _wait_frames(1)

	# 重开
	_sc.open()
	await _wait_frames(2)
	_eq(_sc.is_open(), true, "重开 open() 后 is_open == true")
	_eq(_sc.visible, true, "重开 open() 后 visible == true")
	_eq(_sc.is_processing(), true, "重开 open() 后 is_processing == true")
	_eq(_sc._demo_renderer.is_processing(), true, "重开 open() 后 _demo_renderer 恢复处理")
	_eq(_sc._demo_renderer.visible, true, "重开 open() 后 _demo_renderer 可见")
	_eq(_sc._overlay.visible, true, "重开 open() 后 _overlay 可见")
	_eq(_closed_count, 1, "重开不触发 closed 信号")
	_eq(_sc._tab, "towers", "重开保持上次页签")
	_eq(str(_sc._main_tower.get("type", "")), "plasma", "重开恢复所选塔演示")
	_eq(int(_sc._main_tower.get("level", 0)), 3, "重开恢复所选塔等级")
	await _drive(3, 0.03)
	_check(_sc._demo_renderer._beams.size() > 0, "重开后真实塔重新开火")

	# KEY_G 关闭
	_check(_sc.handle_key(KEY_G), "KEY_G 返回 true")
	_eq(_closed_count, 2, "KEY_G 触发 closed 信号")
	_eq(_sc.is_open(), false, "KEY_G 后 is_open == false")
	_eq(_sc._demo_renderer.is_processing(), false, "KEY_G 后 renderer 停止处理")
	await _wait_frames(1)

	# 重开 + 点击「返回标题 [Esc]」关闭
	_sc.open()
	await _wait_frames(2)
	_check(_sc.handle_click(_sc.close_button_rect().get_center()), "点击返回标题按钮返回 true")
	_eq(_closed_count, 3, "返回按钮触发 closed 信号")
	_eq(_sc.is_open(), false, "返回按钮后 is_open == false")
	_eq(_sc.visible, false, "返回按钮后 visible == false")
	_eq(_sc._demo_renderer.is_processing(), false, "返回按钮后 renderer 停止处理")
	await _wait_frames(1)

	# KEY_ESCAPE 关闭
	_sc.open()
	await _wait_frames(2)
	_check(_sc.handle_key(KEY_ESCAPE), "KEY_ESCAPE 返回 true")
	_eq(_closed_count, 4, "KEY_ESCAPE 触发 closed 信号")
	_eq(_sc.is_open(), false, "KEY_ESCAPE 后 is_open == false")
	_eq(_sc.is_processing(), false, "KEY_ESCAPE 后 showcase 停止处理")
	await _wait_frames(1)
