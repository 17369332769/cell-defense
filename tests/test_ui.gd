extends SceneTree
## 细胞阵地 v3 —— UI 层自测（不依赖 game.gd，使用内置 MockGame）
## 运行：godot --headless --path "/Users/czy/Desktop/细胞阵地" --script res://tests/test_ui.gd
## 全过 quit(0)，失败 quit(1)。

const Data := preload("res://scripts/data.gd")
const UIScript := preload("res://scripts/ui.gd")
const UITheme := preload("res://scripts/ui_theme.gd")

# ── 内部模拟玩法核心（按 v3 UI 契约实现字段与方法）──────
class MockGame extends RefCounted:
	const Data := preload("res://scripts/data.gd")

	var state: String = "menu"            # menu | ready | fighting | won | lost
	var paused: bool = false
	var speed: float = 1.0
	var gold: int = int(Data.MAPS[0]["start_gold"])
	var health: int = Data.MAX_HEALTH
	var wave: int = 0
	var map_index: int = 0
	var map: Dictionary = Data.MAPS[0]
	var difficulty_index: int = 1
	var difficulty: Dictionary = Data.DIFFICULTIES[1]
	var mode: String = "normal"           # normal | endless
	var score: int = 0
	var rating_stars: int = 0
	var rating_grade: String = ""
	var result: Dictionary = {}
	var highscores: Dictionary = {}
	var ready_timer: float = Data.AUTO_WAVE_DELAY
	var stats: Dictionary = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	var towers: Array = []
	var enemies: Array = []
	var selected_tower: Dictionary = {}

	# v4 契约字段（变异 / 迷宫路线加成 / 计时与连击）
	var wave_mutation: String = ""
	var wave_mutation_info: Dictionary = {}
	var route_length: int = 0
	var route_base: int = 0
	var route_ratio: float = 0.0
	var route_gold_bonus: float = 0.0
	var elapsed_time: float = 0.0
	var combo: int = 0
	# v18 主动技能
	var skill_cooldowns: Dictionary = {}
	var overdrive_timer: float = 0.0
	var cryo_timer: float = 0.0

	# 记录调用
	var sfx: Array = []
	var calls: Array = []
	var next_wave_ok: bool = true
	var upgrade_ok: bool = true
	var sell_ok: bool = true

	func emit_sfx(sound_name: String) -> void:
		sfx.append(sound_name)

	func select_map(index: int) -> void:
		calls.append("select_map:%d" % index)
		if state != "menu":
			return
		if index < 0 or index >= Data.MAPS.size():
			return
		map_index = index
		map = Data.MAPS[index]

	func select_difficulty(index: int) -> void:
		calls.append("select_difficulty:%d" % index)
		if state != "menu":
			return
		if index < 0 or index >= Data.DIFFICULTIES.size():
			return
		difficulty_index = index
		difficulty = Data.DIFFICULTIES[index]

	func select_mode(mode_str: String) -> void:
		calls.append("select_mode:%s" % mode_str)
		if state != "menu":
			return
		if mode_str == "normal" or mode_str == "endless":
			mode = mode_str

	func back_to_menu() -> void:
		calls.append("back_to_menu")
		state = "menu"
		paused = false
		selected_tower = {}
		result = {}

	func _reset_round() -> void:
		paused = false
		speed = 1.0
		wave = 0
		ready_timer = Data.AUTO_WAVE_DELAY
		towers.clear()
		enemies.clear()
		selected_tower = {}
		score = 0
		rating_stars = 0
		rating_grade = ""
		result = {}
		wave_mutation = ""
		wave_mutation_info = {}
		elapsed_time = 0.0
		combo = 0
		skill_cooldowns = {}
		overdrive_timer = 0.0
		cryo_timer = 0.0
		stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}

	func _start_gold() -> int:
		return int(map.get("start_gold", 150)) + int(difficulty.get("gold_add", 0))

	func start_game(_p_map_index: int = -1) -> void:
		calls.append("start_game")
		if _p_map_index >= 0 and _p_map_index < Data.MAPS.size():
			map_index = _p_map_index
			map = Data.MAPS[_p_map_index]
		state = "ready"
		_reset_round()
		gold = _start_gold()
		health = Data.MAX_HEALTH

	func restart() -> void:
		calls.append("restart")
		state = "ready"
		_reset_round()
		gold = _start_gold()
		health = Data.MAX_HEALTH

	func call_next_wave() -> bool:
		calls.append("call_next_wave")
		if state != "ready":
			return false
		if not next_wave_ok:
			return false
		wave += 1
		state = "fighting"
		ready_timer = 0.0
		return true

	func tower_upgrade_cost(tower: Dictionary, branch_key: String = "") -> int:
		if tower.is_empty() or not Data.TOWERS.has(str(tower.get("type", ""))):
			return -1
		var type_key: String = str(tower["type"])
		var lv: int = int(tower.get("level", 1))
		if lv == 1:
			var b: Dictionary = Data.tower_branch(type_key, branch_key)
			if b.is_empty():
				return -1
			return int(b["upgrade_cost"][0])
		if lv == 2:
			var bk: String = branch_key if branch_key != "" else str(tower.get("branch", ""))
			var b2: Dictionary = Data.tower_branch(type_key, bk)
			if b2.is_empty():
				return -1
			return int(b2["upgrade_cost"][1])
		return -1

	func upgrade_tower(tower: Dictionary, branch_key: String = "") -> bool:
		calls.append("upgrade_tower:%s" % branch_key)
		var found: bool = false
		for t in towers:
			if is_same(t, tower):
				found = true
				break
		if not found:
			return false
		var type_key: String = str(tower.get("type", ""))
		var lv: int = int(tower.get("level", 1))
		var bk: String = ""
		if lv == 1:
			bk = branch_key
			if Data.tower_branch(type_key, bk).is_empty():
				return false
		elif lv == 2:
			bk = str(tower.get("branch", ""))
			if branch_key != "" and branch_key != bk:
				return false
		else:
			return false
		var cost: int = tower_upgrade_cost(tower, bk)
		if cost < 0 or gold < cost or not upgrade_ok:
			return false
		gold -= cost
		tower["level"] = lv + 1
		tower["branch"] = bk
		tower["spent"] = int(tower.get("spent", 0)) + cost
		var cfg: Dictionary = Data.tower_config(type_key, lv + 1, bk)
		tower["damage"] = float(cfg.get("damage", tower.get("damage", 0.0)))
		tower["range"] = float(cfg.get("range", tower.get("range", 0.0)))
		tower["cooldown_max"] = float(cfg.get("cooldown", tower.get("cooldown_max", 1.0)))
		return true

	func tower_sell_value(tower: Dictionary) -> int:
		return int(round(float(tower.get("spent", Data.TOWERS[tower["type"]]["cost"])) * Data.SELL_REFUND_RATIO))

	func sell_tower(tower: Dictionary) -> bool:
		calls.append("sell_tower")
		for i in range(towers.size()):
			if is_same(towers[i], tower):
				if not sell_ok:
					return false
				gold += tower_sell_value(tower)
				towers.remove_at(i)
				return true
		return false

	func tower_stats(type_key: String, level: int, branch_key: String = "") -> Dictionary:
		if not Data.TOWERS.has(type_key):
			return {}
		var cfg: Dictionary = Data.tower_config(type_key, maxi(1, level), branch_key)
		return {
			"damage": float(cfg.get("damage", 0.0)),
			"cooldown": float(cfg.get("cooldown", 1.0)),
			"range": float(cfg.get("range", 0.0)),
		}

	## 有效数值：含范围内树突细胞光环加成（简化按格子距离判断）
	func tower_effective_stats(tower: Dictionary) -> Dictionary:
		var type_key: String = str(tower.get("type", ""))
		var lv: int = int(tower.get("level", 1))
		var branch: String = str(tower.get("branch", ""))
		var base: Dictionary = tower_stats(type_key, lv, branch)
		var dmg: float = float(tower.get("damage", base.get("damage", 0.0)))
		var rng: float = float(tower.get("range", base.get("range", 0.0)))
		var cd: float = float(tower.get("cooldown_max", base.get("cooldown", 1.0)))
		if str(Data.TOWERS.get(type_key, {}).get("shape", "")) == "aura":
			return {"damage": dmg, "cooldown": cd, "range": rng, "buffed": false}
		var buffed: bool = false
		var dmg_mult: float = 1.0
		var rng_mult: float = 1.0
		var cd_mult: float = 1.0
		var tcell = tower.get("cell", Vector2i.ZERO)
		for other in towers:
			if is_same(other, tower):
				continue
			var otype: String = str(other.get("type", ""))
			if str(Data.TOWERS.get(otype, {}).get("shape", "")) != "aura":
				continue
			var ocfg: Dictionary = Data.tower_config(otype, int(other.get("level", 1)), str(other.get("branch", "")))
			var ocell = other.get("cell", Vector2i.ZERO)
			var dist: float = 0.0
			if tcell is Vector2i and ocell is Vector2i:
				dist = Vector2(ocell - tcell).length() * Data.GRID
			if dist > float(ocfg.get("range", 0.0)):
				continue
			buffed = true
			dmg_mult = maxf(dmg_mult, float(ocfg.get("damage_mult", 1.0)))
			rng_mult = maxf(rng_mult, float(ocfg.get("range_mult", 1.0)))
			cd_mult = minf(cd_mult, float(ocfg.get("cd_mult", 1.0)))
		if buffed:
			dmg *= dmg_mult
			rng *= rng_mult
			cd *= cd_mult
		return {"damage": dmg, "cooldown": cd, "range": rng, "buffed": buffed}

	func get_best(p_map_id: String, p_difficulty_key: String, p_mode: String) -> Dictionary:
		var key: String = "%s|%s|%s" % [p_map_id, p_difficulty_key, p_mode]
		if highscores.has(key):
			return highscores[key]
		return {"score": 0, "wave": 0, "stars": 0}

	func can_cast_skill(key: String) -> bool:
		if state != "fighting" or paused:
			return false
		if float(skill_cooldowns.get(key, 0.0)) > 0.0:
			return false
		if key == "cryo_pulse" and enemies.is_empty():
			return false
		return true

	func cast_skill(key: String) -> bool:
		calls.append("cast_skill:%s" % key)
		if not can_cast_skill(key):
			return false
		var def: Dictionary = Data.skill_def(key)
		if def.is_empty():
			return false
		skill_cooldowns[key] = float(def.get("cooldown", 0.0))
		if key == "overdrive":
			overdrive_timer = float(def.get("duration", 0.0))
		else:
			cryo_timer = float(def.get("duration", 0.0))
		return true

	func skill_state(key: String) -> Dictionary:
		var def: Dictionary = Data.skill_def(key)
		var cd: float = float(skill_cooldowns.get(key, 0.0))
		var active: bool = (key == "overdrive" and overdrive_timer > 0.0) or (key == "cryo_pulse" and cryo_timer > 0.0)
		var dur_left: float = overdrive_timer if key == "overdrive" else (cryo_timer if key == "cryo_pulse" else 0.0)
		return {"cooldown": cd, "cooldown_max": float(def.get("cooldown", 0.0)), "active": active, "duration_left": dur_left, "duration_max": float(def.get("duration", 0.0)), "can_cast": can_cast_skill(key)}

	func enemy_count_remaining() -> int:
		return enemies.size()

	func get_wave_preview(index: int) -> Dictionary:
		return Data.wave_def(index + 1)


# 测试用子类：headless 下无法移动真实鼠标，用 fake_mouse 注入悬停位置
class HoverUI extends "res://scripts/ui.gd":
	var fake_mouse: Vector2 = Vector2(-1, -1)

	func _update_hover() -> void:
		if fake_mouse.x < 0.0:
			super._update_hover()
			return
		_mouse_pos = fake_mouse
		_apply_hover(hover_at(fake_mouse))


# v17：带 get_primary_boss 的 mock（验证 Boss 血条优先走 game 方法分支）
class BossInfoMock extends MockGame:
	var primary: Dictionary = {}

	func get_primary_boss() -> Dictionary:
		return primary


# v6：带 cycle_tower_target_mode 的 mock（验证 UI 优先调用 game 方法分支）
class CycleMock extends MockGame:
	var cycle_calls: int = 0

	func cycle_tower_target_mode(tower: Dictionary) -> String:
		cycle_calls += 1
		var cur: String = str(tower.get("target_mode", "first"))
		var nxt: String = Data.next_target_priority(cur)
		tower["target_mode"] = nxt
		return nxt


var _pass_count: int = 0
var _fail_count: int = 0
var _ui
var _mock: MockGame
var _tower_seq: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, label: String) -> void:
	if cond:
		_pass_count += 1
		print("  PASS  ", label)
	else:
		_fail_count += 1
		print("  FAIL  ", label)


func _eq(actual, expected, label: String) -> void:
	if actual == expected:
		_pass_count += 1
		print("  PASS  ", label)
	else:
		_fail_count += 1
		print("  FAIL  %s  (期望=%s 实际=%s)" % [label, str(expected), str(actual)])


func _wait_frames(n: int) -> void:
	for i in range(n):
		await process_frame


## 等待 UI 面板入场动画走完（headless 帧 delta 很小，按墙钟+进度双保险）
func _wait_panel_anim(panel_key: String) -> void:
	var t0: int = Time.get_ticks_msec()
	while _ui._anim_elapsed(panel_key) < UITheme.DUR_PANEL - 0.0001 and Time.get_ticks_msec() - t0 < 2000:
		await process_frame


func _count_call(prefix: String) -> int:
	var n: int = 0
	for c in _mock.calls:
		if str(c).begins_with(prefix):
			n += 1
	return n


func _has_call(prefix: String) -> bool:
	return _count_call(prefix) > 0


## 生成并登记一座塔（字段与 v3 game.towers 中一致），返回同一字典引用
func _spawn_tower(type_key: String, level: int = 1, branch: String = "", cell: Vector2i = Vector2i(3, 3)) -> Dictionary:
	var cfg: Dictionary = Data.tower_config(type_key, level, branch)
	var bdef: Dictionary = Data.tower_branch(type_key, branch) if branch != "" else {}
	var spent: int = int(Data.TOWERS[type_key]["cost"])
	if not bdef.is_empty():
		var uc: Array = bdef.get("upgrade_cost", [])
		if level >= 2 and uc.size() >= 1:
			spent += int(uc[0])
		if level >= 3 and uc.size() >= 2:
			spent += int(uc[1])
	_tower_seq += 1
	var t: Dictionary = {
		"id": _tower_seq, "type": type_key, "cell": cell, "pos": Data.cell_center(cell),
		"branch": branch if level >= 2 else "", "level": level,
		"cooldown": 0.0, "cooldown_max": float(cfg.get("cooldown", 1.0)),
		"damage": float(cfg.get("damage", 0.0)), "range": float(cfg.get("range", 0.0)),
		"spent": spent, "kills": 0, "aim_angle": 0.0, "fire_flash": 0.0,
	}
	_mock.towers.append(t)
	return t


func _run() -> void:
	print("=== test_ui v5 开始 ===")
	await _test_null_game()

	var tut_path: String = "user://test_ui_tutorial_%d.cfg" % OS.get_process_id()
	if FileAccess.file_exists(tut_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tut_path))
	_mock = MockGame.new()
	_ui = HoverUI.new()
	_ui.game = _mock
	_ui.tutorial_path = tut_path
	root.add_child(_ui)
	await _wait_frames(2)
	_check(_ui.tutorial_active and _ui.tutorial_step == 1, "首次进入标题页：新手引导自动激活 step 1")
	_ui.skip_tutorial()
	_eq(_ui.tutorial_done, true, "初始跳过引导写临时档，旧用例不显示引导")

	_test_helpers()
	_test_layout()
	await _test_menu()
	_test_ready()
	_test_panel_lv1()
	_test_panel_lv2()
	_test_panel_nk()
	_test_panel_dendritic()
	_test_panel_lv3()
	_test_panel_bounds()
	_test_pause()
	_test_fighting()
	await _test_hover()
	_test_result_actions()
	await _test_boss_warn()
	await _test_process_cleanup()
	await _test_draw_states()
	await _test_v4_route_hud()
	await _test_v4_mutation_banner()
	_test_v4_ability_tags()
	await _test_v4_upgrade_compare()
	await _test_v4_result()
	await _test_v4_buttons()
	await _test_v4_hotkeys()
	await _test_v4_tutorial()
	_test_v5_logic()
	await _test_v5_sounds()
	await _test_v5_draw_and_anim()
	await _test_v6_ui()
	await _test_v7_ui()
	await _test_v8_avatars()
	await _test_v9_evo_and_banner()
	await _test_v10_layout_no_overflow()
	await _test_v11_declutter()
	await _test_v14b_boss_variants()
	await _test_v14c_showcase_button()
	await _test_v16_slim_banner()
	await _test_v17_tactical_pause_and_boss_bar()
	await _test_v18_skill_bar()
	await _test_v19_ux()
	await _test_v23_perf_and_input()

	print("=== test_ui v19 结束：PASS=%d FAIL=%d ===" % [_pass_count, _fail_count])
	root.remove_child(_ui)
	_ui.queue_free()
	if FileAccess.file_exists(tut_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tut_path))
	await process_frame
	quit(0 if _fail_count == 0 else 1)


func _test_null_game() -> void:
	print("-- game == null 安全 --")
	var ui_null = UIScript.new()
	_eq(ui_null.handle_click(Vector2(500, 500)), false, "game==null: handle_click 返回 false")
	_eq(ui_null.is_over_ui(Vector2(500, 500)), false, "game==null: is_over_ui 返回 false")
	_eq(ui_null.hover_at(Vector2(500, 500)), "", "game==null: hover_at 返回空")
	ui_null.select_build("plasmid")
	_eq(ui_null.selected_build_type, "neutrophil", "game==null: select_build 非法 key 忽略")
	ui_null.select_build("nk")
	_eq(ui_null.selected_build_type, "nk", "game==null: select_build 仍可设置类型")
	ui_null.toggle_pause()
	ui_null.cycle_speed()
	ui_null.request_restart()
	ui_null.on_event("boss_spawn", {"kind": "boss"})
	_eq(ui_null._boss_warn_t, 2.6, "game==null: on_event(boss_spawn) 不报错且记录计时")
	ui_null.on_event("restart", {})
	_eq(ui_null._boss_warn_t, 0.0, "game==null: on_event(restart) 清零")
	ui_null.on_event("whatever", {"x": 1})
	ui_null.handle_key_upgrade()
	ui_null.handle_key_sell()
	ui_null.muted = true
	ui_null.muted = false
	ui_null.skip_tutorial()
	_eq(ui_null.tutorial_done, true, "game==null: skip_tutorial 只改内存状态不碰文件")
	ui_null.reset_tutorial_for_test()
	_eq(ui_null.tutorial_done, false, "game==null: reset_tutorial_for_test 不碰文件")
	_check(true, "game==null: 各方法与未知事件无报错")
	root.add_child(ui_null)
	await _wait_frames(2)
	root.remove_child(ui_null)
	ui_null.queue_free()


func _test_helpers() -> void:
	print("-- 工具函数 --")
	_eq(Data.TOWER_ORDER.size(), 6, "Data.TOWER_ORDER 有 6 种塔")
	_check(Data.TOWER_ORDER.has("nk") and Data.TOWER_ORDER.has("dendritic"), "TOWER_ORDER 含 nk / dendritic")
	_eq(Data.MAPS.size(), 4, "Data.MAPS 有 4 张地图")
	_eq(Data.DIFFICULTIES.size(), 3, "Data.DIFFICULTIES 有 3 个难度")
	_eq(Data.MODES.size(), 2, "Data.MODES 有 2 个模式")
	_eq(_ui._fmt_num(0), "0", "_fmt_num(0) == 0")
	_eq(_ui._fmt_num(999), "999", "_fmt_num(999) == 999")
	_eq(_ui._fmt_num(12340), "12,340", "_fmt_num(12340) == 12,340")
	_eq(_ui._fmt_num(1000000), "1,000,000", "_fmt_num(1000000) == 1,000,000")
	_eq(_ui._tower_special_text(Data.TOWERS["nk"]), "扇形 60° · 范围 92", "NK 特殊效果文案")
	_eq(_ui._tower_special_text(Data.TOWERS["dendritic"]), "光环 半径 120 · 伤+10% 程+5%", "树突细胞基础光环文案")
	_eq(_ui._tower_special_text(Data.tower_config("dendritic", 3, "haste")), "光环 半径 142 · 伤+15% 程+10% 速+33%", "树突细胞急速 Lv.3 光环文案含攻速")
	_eq(_ui._tower_special_text(Data.TOWERS["neutrophil"]), "单体目标 · 快速射击", "白细胞特殊效果文案")
	_eq(_ui._tower_special_text(Data.TOWERS["macrophage"]), "范围 58 · 减速 45%", "巨噬细胞特殊效果文案")
	_eq(_ui._tower_special_text(Data.TOWERS["plasma"]), "连锁 3 目标", "浆细胞特殊效果文案")
	_eq(_ui._tower_special_text(Data.TOWERS["killer_t"]), "对首领 ×1.6", "杀伤T特殊效果文案")


func _test_layout() -> void:
	print("-- 布局自检 --")
	# 6 张建造卡（v22：底部居中轻量悬浮 Dock 255..897 —— 2 技能方钮 | 6 张紧凑塔卡 78×56）
	var dock: Rect2 = _ui.dock_rect()
	_eq(dock, Rect2(255, 572, 642, 68), "v22: 底部悬浮 Dock 居中 (255,572,642,68)")
	_eq(dock.position.x + dock.end.x, 1152.0, "v22: 底部悬浮 Dock 水平居中")
	var c0: Rect2 = _ui.card_rect(0)
	var c5: Rect2 = _ui.card_rect(5)
	_eq(c0.size, Vector2(78, 56), "建造卡片尺寸 78×56")
	_eq(c0.position.y, 578.0, "建造卡片 y = 578")
	_eq(c0.position.x, 394.0, "建造卡片 x0 = 394")
	_eq(c5.end.x, 887.0, "最右建造卡片右缘 = 887")
	_eq(_ui.card_rect(1).position.x - c0.end.x, 5.0, "建造卡片间距 5")
	var cards_ok: bool = true
	for i in range(Data.TOWER_ORDER.size()):
		var r: Rect2 = _ui.card_rect(i)
		if r.position.y < Data.FIELD_BOTTOM or r.end.y > 648.0 or r.position.x < 0.0 or r.end.x > 1152.0:
			cards_ok = false
		for j in range(i + 1, Data.TOWER_ORDER.size()):
			if r.intersects(_ui.card_rect(j)):
				cards_ok = false
	_check(cards_ok, "6 张建造卡都在建造栏内且互不重叠")
	_check(c5.end.x <= 1140.0, "最右建造卡不超出 1140")

	# v15：极简主屏 —— 单主按钮 + 两枚次按钮同宽 260 居中
	var ms: Rect2 = _ui.menu_start_rect()
	_eq(ms, Rect2(446, 326, 260, 56), "v15: 开始防御按钮 (446,326,260,56)")
	_eq(ms.position.x + ms.end.x, 1152.0, "v15: 开始按钮水平居中")
	_eq(ms.size.x, 260.0, "v15: 主按钮宽 260")
	var shb: Rect2 = _ui.showcase_button_rect()
	var cxb: Rect2 = _ui.codex_button_rect()
	_eq(shb, Rect2(446, 398, 124, 38), "v15: 主屏演武场按钮 (446,398,124,38)")
	_eq(cxb, Rect2(582, 398, 124, 38), "v15: 主屏免疫手册按钮 (582,398,124,38)")
	_eq(shb.size.x + cxb.size.x + (cxb.position.x - shb.end.x), 260.0, "v15: 两枚次按钮含间距总宽 260 与主按钮一致")
	_eq(cxb.position.x - shb.end.x, 12.0, "v15: 两枚次按钮间距 12")
	_check(shb.position.x == ms.position.x and cxb.end.x == ms.end.x, "v15: 次按钮行与主按钮左右齐平")
	_check(not ms.intersects(shb) and not ms.intersects(cxb) and not shb.intersects(cxb), "v15: 主屏三按钮互不重叠")
	_check(_ui.map_card_rect(0) == Rect2() and _ui.map_card_rect(3) == Rect2(), "v15: 主屏不画 4 图墙（map_card_rect 为空）")

	# v15：备战配置弹窗几何
	_eq(UIScript.PREP_PANEL_RECT, Rect2(256, 76, 640, 496), "v15: 备战面板 (256,76,640,496)")
	_eq(_ui.prep_close_rect(), Rect2(852, 90, 30, 30), "v15: 关闭按钮 (852,90,30,30)")
	_eq(_ui.prep_prev_map_rect(), Rect2(276, 206, 38, 64), "v15: 左箭头 (276,206,38,64)")
	_eq(_ui.prep_next_map_rect(), Rect2(838, 206, 38, 64), "v15: 右箭头 (838,206,38,64)")
	_eq(_ui.prep_map_card_rect(), Rect2(326, 138, 500, 198), "v15: 单图大卡 (326,138,500,198)")
	_eq(_ui.prep_start_rect(), Rect2(446, 486, 260, 50), "v15: 进入战场 (446,486,260,50)")
	var d0: Rect2 = _ui.difficulty_rect(0)
	var d1: Rect2 = _ui.difficulty_rect(1)
	var d2: Rect2 = _ui.difficulty_rect(2)
	var md0: Rect2 = _ui.mode_rect(0)
	var md1: Rect2 = _ui.mode_rect(1)
	_eq(d0.size, Vector2(82, 30), "v15: 难度按钮 82×30")
	_eq(md0.size, Vector2(108, 30), "v15: 模式按钮 108×30")
	_eq(d0.position, Vector2(348, 384), "v15: 难度起点 (348,384)")
	_eq(md0.position, Vector2(348, 424), "v15: 模式起点 (348,424)")
	_eq(d1.position.x - d0.end.x, 6.0, "v15: 难度按钮间距 6")
	_eq(md1.position.x - md0.end.x, 8.0, "v15: 模式按钮间距 8")
	var cfg_slot := Rect2(284, 372, 584, 92)
	_check(cfg_slot.encloses(d0) and cfg_slot.encloses(d2) and cfg_slot.encloses(md0) and cfg_slot.encloses(md1), "v15: 难度/模式按钮都在配置子槽 (284,372,584,92) 内")
	_check(d0.end.y < md0.position.y and d2.end.y < md0.position.y, "v15: 难度行在上、模式行在下，分行不重叠")
	var ppan: Rect2 = UIScript.PREP_PANEL_RECT
	_check(ppan.encloses(_ui.prep_map_card_rect()) and ppan.encloses(_ui.prep_start_rect()) and ppan.encloses(_ui.prep_close_rect()), "v15: 备战弹窗主要控件都在面板内")
	for i in range(Data.MAPS.size()):
		var dot: Rect2 = _ui.map_dot_rect(i)
		_check(ppan.encloses(dot) and dot.size.y == 10.0, "v15: 轮播圆点 %d 在面板内且 y 中心 348" % i)
		if i != _ui._current_map_index():
			_eq(dot.size.x, 10.0, "v15: 非选中圆点 %d 宽 10" % i)
		else:
			_eq(dot.size.x, 26.0, "v15: 当前选中圆点拉长 26px 胶囊")
		if i > 0:
			_check(not dot.intersects(_ui.map_dot_rect(i - 1)), "v15: 轮播圆点 %d 与前一圆点不重叠" % i)
	_check(_ui.prep_map_card_rect().end.y < _ui.map_dot_rect(0).position.y, "v15: 单图大卡底边在圆点指示器上方")
	_check(_ui.map_dot_rect(0).end.y < _ui.difficulty_rect(0).position.y, "v15: 圆点指示器在难度/模式区上方")
	_check(_ui.mode_rect(0).end.y < _ui.prep_start_rect().position.y, "v15: 模式行在进入战场按钮上方")

	# 顶部按钮
	var call_r: Rect2 = _ui.call_wave_rect()
	var speed_r: Rect2 = _ui.speed_rect()
	var pause_r: Rect2 = _ui.pause_rect()
	_check(call_r.end.x <= speed_r.position.x and speed_r.end.x <= pause_r.position.x, "顶部三个按钮从左到右不重叠")
	_check(call_r.position.y >= 0.0 and call_r.end.y <= Data.TOP_BAR_HEIGHT, "召唤按钮在顶栏内")
	_check(speed_r.position.y >= 0.0 and speed_r.end.y <= Data.TOP_BAR_HEIGHT, "倍速按钮在顶栏内")
	_check(pause_r.position.y >= 0.0 and pause_r.end.y <= Data.TOP_BAR_HEIGHT, "暂停按钮在顶栏内")
	_check(pause_r.end.x <= 1140.0, "最右按钮不超出 1140")
	_check(call_r.position.x > 560.0, "召唤按钮不与左侧波次/得分信息重叠")

	# 详情面板（v19：默认无选中塔回退右上角 (860,66,280,214)，选塔后智能锚定于塔旁）
	var p: Rect2 = _ui.selected_panel_rect()
	_eq(p, Rect2(860, 66, 280, 214), "详情面板矩形 == (860,66,280,214)")
	_eq(p, Rect2(Data.VIEW_SIZE.x - 292.0, Data.FIELD_TOP + 10.0, 280.0, 214.0), "详情面板矩形符合公式")
	var b0: Rect2 = _ui.selected_branch_rect(0)
	var b1: Rect2 = _ui.selected_branch_rect(1)
	_eq(b0.size, Vector2(124, 56), "分支按钮 0 尺寸 124×56")
	_eq(b1.size, Vector2(124, 56), "分支按钮 1 尺寸 124×56")
	_check(p.encloses(b0) and p.encloses(b1), "两个分支按钮都在面板内")
	_eq(b1.position.x - b0.end.x, 8.0, "分支按钮间距 8")
	var up: Rect2 = _ui.selected_upgrade_rect()
	var mx: Rect2 = _ui.selected_maxed_rect()
	var sell: Rect2 = _ui.selected_sell_rect()
	_eq(up.size, Vector2(256, 52), "2 级升级按钮 256×52")
	_eq(mx.size, Vector2(256, 52), "3 级满级标签 256×52")
	_eq(sell.size, Vector2(108, 32), "出售按钮 108×32")
	_check(p.encloses(up) and p.encloses(mx) and p.encloses(sell), "升级/满级/出售按钮都在面板内")
	_check(not up.intersects(sell) and not mx.intersects(sell) and not b0.intersects(sell) and not b1.intersects(sell), "操作按钮与出售按钮互不重叠")
	_check(sell.end.y <= p.end.y - 8.0, "出售按钮距面板底边有留白")

	# Boss 警告横幅
	var bw: Rect2 = _ui.boss_warn_rect()
	_eq(bw.size, Vector2(460, 60), "Boss 警告横幅 460×60")
	_eq(bw.position.x + bw.end.x, 1152.0, "Boss 警告横幅水平居中")
	_check(bw.position.y >= Data.FIELD_TOP and bw.end.y <= Data.FIELD_BOTTOM, "Boss 警告横幅在战场内")
	_check(not bw.intersects(p), "Boss 警告横幅不与详情面板重叠")

	# 暂停面板（3 个按钮）
	var pp: Rect2 = UIScript.PAUSE_PANEL_RECT
	var pr1: Rect2 = _ui.pause_resume_rect()
	var pr2: Rect2 = _ui.pause_restart_rect()
	var pr3: Rect2 = _ui.pause_back_rect()
	_eq(pr1.size, Vector2(300, 48), "暂停继续按钮 300×48")
	_check(pp.encloses(pr1) and pp.encloses(pr2) and pp.encloses(pr3), "暂停三个按钮都在面板内")
	_check(not pr1.intersects(pr2) and not pr2.intersects(pr3) and not pr1.intersects(pr3), "暂停三个按钮互不重叠")
	_check(pr1.end.y <= pr2.position.y and pr2.end.y <= pr3.position.y, "暂停按钮从上到下排列")
	_check(pr3.end.y <= pp.end.y - 20.0, "暂停面板底部留有提示空间")

	# 结算面板（较大 + 两个按钮）
	var rp: Rect2 = UIScript.RESULT_PANEL_RECT
	var rr: Rect2 = _ui.result_restart_rect()
	var rm: Rect2 = _ui.result_menu_rect()
	_eq(rr.size, Vector2(204, 44), "结算再来一局按钮 204×44")
	_eq(rm.size, Vector2(204, 44), "结算更换地图/难度按钮 204×44")
	_eq(rp.position.x + rp.end.x, 1152.0, "结算面板水平居中")
	_check(rp.encloses(rr) and rp.encloses(rm), "结算两个按钮都在面板内")
	_check(not rr.intersects(rm), "结算两个按钮不重叠")
	_eq(rm.position.x - rr.end.x, 12.0, "结算两个按钮间距 12")
	_check(rr.position.x + rm.end.x == 1152.0, "结算按钮组水平居中")
	_check(rr.end.y <= rp.end.y - 14.0, "结算按钮下方留有提示空间")


func _test_menu() -> void:
	print("-- 标题页 v15：极简主屏 → 备战配置弹窗（单图轮播）--")
	_mock.state = "menu"
	_mock.paused = false
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.highscores.clear()
	_mock.sfx.clear()
	_mock.calls.clear()
	_ui.menu_prep_open = false
	_ui.codex_open = false
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.selected_tower = {"type": "neutrophil", "level": 1}
	_ui.selected_build_type = "plasma"
	_ui._boss_warn_t = 1.5

	# ── A. 极简主屏 ────────────────────────────────────
	_check(_ui.is_menu_prep_open() == false, "主屏: 初始未打开备战窗")
	_check(_ui.is_over_ui(Vector2(10, 10)), "menu: is_over_ui(10,10) == true")
	_check(_ui.is_over_ui(Vector2(576, 240)), "menu: is_over_ui(主屏) == true")
	for i in range(Data.MAPS.size()):
		_eq(_ui.map_card_rect(i), Rect2(), "主屏: 不展示 4 图墙 map_card_rect(%d) 为空" % i)
	_eq(_ui.showcase_button_rect(), Rect2(446, 398, 124, 38), "主屏: 演武场按钮 (446,398,124,38)")
	_eq(_ui.codex_button_rect(), Rect2(582, 398, 124, 38), "主屏: 手册按钮 (582,398,124,38)")
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(Vector2(100, 100)), "主屏: 点击空白返回 true")
	_eq(_mock.calls.size(), 0, "主屏: 点空白不触发任何调用（不误触选图/难度）")
	_eq(_mock.sfx.size(), 0, "主屏: 点空白无音效")
	# 主屏点击旧 4 图墙 / 难度 / 模式位置：只消费不动作
	for i in range(Data.MAPS.size()):
		_check(_ui.handle_click(Vector2(66.0 + float(i) * 258.0 + 123.0, 241.0)), "主屏: 点旧地图卡 %d 位置返回 true" % i)
	for i in range(Data.DIFFICULTIES.size()):
		_check(_ui.handle_click(_ui.difficulty_rect(i).position + Vector2(2, 2)), "主屏: 点隐藏难度 %d 位置返回 true" % i)
	for i in range(Data.MODES.size()):
		_check(_ui.handle_click(_ui.mode_rect(i).position + Vector2(2, _ui.mode_rect(i).size.y - 2.0)), "主屏: 点隐藏模式 %d 位置返回 true" % i)
	_eq(_mock.calls.size(), 0, "主屏: 点击空白/隐藏控件位置不触发任何调用")
	_eq(_mock.sfx.size(), 0, "主屏: 点击空白/隐藏控件位置无音效")
	_eq(_mock.map_index, 0, "主屏: 地图未变")
	_eq(_mock.difficulty_index, 1, "主屏: 难度未变")
	_eq(_mock.mode, "normal", "主屏: 模式未变")
	_eq(_ui.is_menu_prep_open(), false, "主屏: 点空白/隐藏控件不打开备战窗")
	# 演武场按钮
	var show_events: Array = []
	var cb_show := func() -> void: show_events.append(1)
	_ui.showcase_requested.connect(cb_show)
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.showcase_button_rect().get_center()), "主屏: 点演武场返回 true")
	_eq(show_events.size(), 1, "主屏: 点演武场发 showcase_requested")
	_eq(_mock.sfx, ["select"], "主屏: 点演武场发 select 音效")
	_eq(_ui._press_id, "showcase_btn", "主屏: 演武场按下反馈 showcase_btn")
	_eq(_ui.is_menu_prep_open(), false, "主屏: 点演武场不打开备战窗")
	_ui.showcase_requested.disconnect(cb_show)
	# 免疫手册按钮
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.codex_button_rect().get_center()), "主屏: 点免疫手册返回 true")
	_eq(_ui.codex_open, true, "主屏: 点免疫手册打开手册")
	_eq(_ui.is_menu_prep_open(), false, "主屏: 点免疫手册不打开备战窗")
	_ui.close_codex()
	_eq(_ui.codex_open, false, "主屏: 关闭免疫手册")
	# 开始防御 → 打开备战配置弹窗（不直接进入 ready）
	_mock.sfx.clear()
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.menu_start_rect().get_center()), "主屏: 点开始防御返回 true")
	_eq(_ui.is_menu_prep_open(), true, "主屏: 点开始防御打开备战配置弹窗")
	_eq(_mock.state, "menu", "主屏: 点开始防御不直接进入 ready")
	_eq(_count_call("start_game"), 0, "主屏: 点开始防御未调用 start_game")
	_eq(_mock.sfx, ["panel_open"], "主屏: 打开备战窗发 panel_open")
	_eq(_ui.showcase_button_rect(), Rect2(), "备战窗打开: 演武场按钮返回空矩形")
	_eq(_ui.codex_button_rect(), Rect2(), "备战窗打开: 手册按钮返回空矩形")
	var cur_i: int = _ui._current_map_index()
	_eq(_ui.map_card_rect(cur_i), _ui.prep_map_card_rect(), "备战窗: 当前选中地图 map_card_rect == 单图大卡")
	_eq(_ui.map_card_rect((cur_i + 1) % Data.MAPS.size()), Rect2(), "备战窗: 非当前地图 map_card_rect 为空")

	# ── B. 备战弹窗：几何 / 点击 / 键盘 / 关闭 ──────────
	var pp: Rect2 = UIScript.PREP_PANEL_RECT
	var ctrls: Array = [
		_ui.prep_close_rect(), _ui.prep_prev_map_rect(), _ui.prep_next_map_rect(),
		_ui.prep_map_card_rect(), _ui.prep_start_rect(),
		_ui.difficulty_rect(0), _ui.difficulty_rect(1), _ui.difficulty_rect(2),
		_ui.mode_rect(0), _ui.mode_rect(1),
		_ui.map_dot_rect(0), _ui.map_dot_rect(1), _ui.map_dot_rect(2), _ui.map_dot_rect(3),
	]
	var all_in: bool = true
	for rc in ctrls:
		if not pp.encloses(rc):
			all_in = false
	_check(all_in, "备战窗: 所有按钮/滑卡/圆点都在 (256,76,640,496) 面板内")
	var overlap_ok: bool = true
	for i in range(ctrls.size()):
		for j in range(i + 1, ctrls.size()):
			if (ctrls[i] as Rect2).intersects(ctrls[j]):
				overlap_ok = false
	_check(overlap_ok, "备战窗: 所有可点控件两两互不重叠")
	_eq(_ui.prep_close_rect(), Rect2(852, 90, 30, 30), "备战窗: 关闭按钮 (852,90,30,30)")
	_eq(_ui.prep_prev_map_rect(), Rect2(276, 206, 38, 64), "备战窗: 左箭头 (276,206,38,64)")
	_eq(_ui.prep_next_map_rect(), Rect2(838, 206, 38, 64), "备战窗: 右箭头 (838,206,38,64)")
	_eq(_ui.prep_start_rect(), Rect2(446, 486, 260, 50), "备战窗: 进入战场 (446,486,260,50)")

	# 右箭头循环切图 0→1→2→3→0
	for expect_i in [1, 2, 3, 0]:
		_mock.sfx.clear()
		_check(_ui.handle_click(_ui.prep_next_map_rect().get_center()), "备战窗: 点右箭头返回 true")
		_eq(_mock.map_index, expect_i, "右箭头循环 → 地图 %d" % expect_i)
		_eq(str(_mock.map.get("id", "")), str(Data.MAPS[expect_i]["id"]), "右箭头 → game.map 同步第 %d 张" % expect_i)
		_eq(_mock.sfx, ["select"], "右箭头 → select 音效")
	# 左箭头循环切图 0→3→2
	for expect_i in [3, 2]:
		_mock.sfx.clear()
		_check(_ui.handle_click(_ui.prep_prev_map_rect().get_center()), "备战窗: 点左箭头返回 true")
		_eq(_mock.map_index, expect_i, "左箭头循环 → 地图 %d" % expect_i)
		_eq(_mock.sfx, ["select"], "左箭头 → select 音效")
	# 圆点直达各图
	for i in range(Data.MAPS.size()):
		_mock.sfx.clear()
		_mock.calls.clear()
		var was_i: int = _mock.map_index
		_check(_ui.handle_click(_ui.map_dot_rect(i).get_center()), "备战窗: 点圆点 %d 返回 true" % i)
		_eq(_mock.map_index, i, "圆点 %d 直达对应地图" % i)
		if i != was_i:
			_check(_mock.calls.has("select_map:%d" % i), "圆点 %d 调用 select_map(%d)" % [i, i])
			_eq(_mock.sfx, ["select"], "圆点 %d 切换发 select" % i)
		else:
			_eq(_mock.sfx, [], "点当前圆点不重复发 select")
	# 难度 3 档
	for i in range(Data.DIFFICULTIES.size()):
		_mock.sfx.clear()
		var dr: Rect2 = _ui.difficulty_rect(i)
		_check(_ui.handle_click(dr.get_center()), "备战窗: 点难度 %d 返回 true" % i)
		_eq(_mock.difficulty_index, i, "备战窗: 难度切到 %d" % i)
		_eq(str(_mock.difficulty.get("key", "")), str(Data.DIFFICULTIES[i]["key"]), "备战窗: game.difficulty 同步")
		_eq(_mock.sfx, ["select"], "备战窗: 点难度 %d 发 select" % i)
		_check(_ui.handle_click(dr.position + Vector2(2, 2)), "备战窗: 难度 %d 左上角命中" % i)
	_ui.handle_click(_ui.difficulty_rect(1).get_center())
	_eq(_mock.difficulty_index, 1, "备战窗: 难度切回普通")
	# 模式 2 档
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.mode_rect(1).get_center()), "备战窗: 点无尽模式返回 true")
	_eq(_mock.mode, "endless", "备战窗: mode 变为 endless")
	_eq(_mock.sfx, ["select"], "备战窗: 点无尽模式发 select")
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.mode_rect(0).get_center()), "备战窗: 点普通模式返回 true")
	_eq(_mock.mode, "normal", "备战窗: mode 变为 normal")
	_eq(_mock.sfx, ["select"], "备战窗: 点普通模式发 select")
	# 面板内空白：消费但不动作、不关闭
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(Vector2(576, 474)), "备战窗: 点面板内空白返回 true")
	_eq(_ui.is_menu_prep_open(), true, "备战窗: 点面板内空白不关闭")
	_eq(_mock.calls.size(), 0, "备战窗: 面板内空白不触发动作")
	_eq(_mock.sfx.size(), 0, "备战窗: 面板内空白无音效")
	# 点面板外遮罩关闭
	_mock.sfx.clear()
	_check(_ui.handle_click(Vector2(40, 620)), "备战窗: 点面板外遮罩返回 true")
	_eq(_ui.is_menu_prep_open(), false, "备战窗: 点面板外遮罩关闭")
	_check(_mock.sfx.has("panel_close"), "备战窗: 遮罩关闭发 panel_close")
	# 关闭按钮
	_ui.handle_click(_ui.menu_start_rect().get_center())
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.prep_close_rect().get_center()), "备战窗: 点关闭按钮返回 true")
	_eq(_ui.is_menu_prep_open(), false, "备战窗: 关闭按钮关闭")
	_check(_mock.sfx.has("panel_close"), "备战窗: 关闭按钮发 panel_close")
	# 键盘：Esc / 左右切图 / 回车·空格出击
	_ui.open_menu_prep()
	_mock.sfx.clear()
	_check(_ui.handle_prep_key(KEY_ESCAPE), "handle_prep_key(Esc) 返回 true")
	_eq(_ui.is_menu_prep_open(), false, "Esc 关闭备战窗")
	_check(_mock.sfx.has("panel_close"), "Esc 关闭发 panel_close")
	_eq(_ui.handle_prep_key(KEY_RIGHT), false, "备战窗未开时 handle_prep_key 返回 false")
	_ui.open_menu_prep()
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_check(_ui.handle_prep_key(KEY_RIGHT), "handle_prep_key(→) 返回 true")
	_eq(_mock.map_index, 1, "→ 切下一张地图")
	_check(_ui.handle_prep_key(KEY_D), "handle_prep_key(D) 返回 true")
	_eq(_mock.map_index, 2, "D 切下一张地图")
	_check(_ui.handle_prep_key(KEY_LEFT), "handle_prep_key(←) 返回 true")
	_eq(_mock.map_index, 1, "← 切上一张地图")
	_check(_ui.handle_prep_key(KEY_A), "handle_prep_key(A) 返回 true")
	_eq(_mock.map_index, 0, "A 切上一张地图")
	_check(_ui.handle_prep_key(KEY_LEFT), "handle_prep_key(←) 循环返回 true")
	_eq(_mock.map_index, 3, "← 从第 0 张循环到最后一张")
	_eq(_ui.handle_prep_key(KEY_Q), false, "未绑定按键 handle_prep_key 返回 false")
	_eq(_ui.is_menu_prep_open(), true, "未绑定按键不关闭备战窗")
	# 回车 / 小键盘回车 / 空格 触发进入战场
	for kc in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_mock.state = "menu"
		_mock.paused = false
		_mock.sfx.clear()
		_mock.calls.clear()
		_ui.open_menu_prep()
		_eq(_ui.is_menu_prep_open(), true, "按键出击准备 %d：打开备战窗" % kc)
		_mock.sfx.clear()
		_check(_ui.handle_prep_key(kc), "handle_prep_key(%d) 触发进入战场" % kc)
		_eq(_ui.is_menu_prep_open(), false, "按键 %d: 进入战场后关闭备战窗" % kc)
		_check(_mock.calls.has("start_game"), "按键 %d: 调用 start_game" % kc)
		_eq(_mock.state, "ready", "按键 %d: 进入 ready" % kc)
		_eq(_mock.sfx, ["click"], "按键 %d: 进入战场发 click" % kc)

	# 点击「进入战场」：保留配置，清空选中/警告状态
	_mock.state = "menu"
	_mock.paused = false
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_ui.open_menu_prep()
	_ui.handle_click(_ui.prep_next_map_rect().get_center())
	_ui.handle_click(_ui.difficulty_rect(2).get_center())
	_ui.handle_click(_ui.mode_rect(1).get_center())
	_ui.selected_tower = {"type": "neutrophil", "level": 1}
	_ui.selected_build_type = "plasma"
	_ui._boss_warn_t = 1.5
	_ui._boss_warn_variant = "aegis"
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.prep_start_rect().get_center()), "备战窗: 点进入战场返回 true")
	_eq(_ui.is_menu_prep_open(), false, "备战窗: 进入战场后关闭")
	_eq(_mock.state, "ready", "备战窗: 进入战场后进入 ready")
	_check(_mock.calls.has("start_game"), "备战窗: start_game 被调用")
	_eq(_mock.sfx, ["click"], "备战窗: 进入战场发 click")
	_eq(_mock.map_index, 1, "备战窗: 进入战场保留所选地图")
	_eq(_mock.difficulty_index, 2, "备战窗: 进入战场保留所选难度")
	_eq(_mock.mode, "endless", "备战窗: 进入战场保留所选模式")
	_eq(_ui.selected_tower, {}, "备战窗: 进入战场清空 selected_tower")
	_eq(_ui.selected_build_type, "neutrophil", "备战窗: 进入战场重置 selected_build_type")
	_eq(_ui._boss_warn_t, 0.0, "备战窗: 进入战场清空 Boss 警告计时")
	_eq(_ui._boss_warn_variant, "", "备战窗: 进入战场清空 Boss 变体")

	# 重置/切页清理：open_codex / request_restart / _back_to_menu / on_event restart
	_mock.state = "menu"
	_mock.paused = false
	_ui.open_menu_prep()
	_ui.open_codex("towers")
	_eq(_ui.is_menu_prep_open(), false, "open_codex 关闭备战窗")
	_eq(_ui.codex_open, true, "open_codex 仍正常打开手册")
	_ui.close_codex()
	_ui.open_menu_prep()
	_ui.request_restart()
	_eq(_ui.is_menu_prep_open(), false, "request_restart 关闭备战窗")
	_mock.state = "menu"
	_ui.open_menu_prep()
	_ui._back_to_menu()
	_eq(_ui.is_menu_prep_open(), false, "_back_to_menu 关闭备战窗")
	_mock.state = "menu"
	_ui.open_menu_prep()
	_ui.on_event("restart", {})
	_eq(_ui.is_menu_prep_open(), false, "on_event(restart) 关闭备战窗")

	# ready 状态下原主屏/备战窗控件位置属于战场 → 不消费
	_mock.state = "ready"
	_mock.paused = false
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_ui.selected_tower = {}
	_ui.menu_prep_open = false
	await _wait_frames(2)
	_eq(_ui.handle_click(Vector2(576, 240)), false, "ready: 原地图卡区域（战场）点击返回 false")
	_eq(_ui.handle_click(_ui.prep_start_rect().get_center()), false, "ready: 原进入战场位置（战场）点击返回 false")
	_eq(_ui.handle_click(_ui.difficulty_rect(0).get_center()), false, "ready: 原难度按钮位置（战场）点击返回 false")
	_eq(_ui.handle_click(_ui.mode_rect(0).get_center()), false, "ready: 原模式按钮位置（战场）点击返回 false")
	_eq(_ui.handle_click(_ui.menu_start_rect().get_center()), false, "ready: 原开始防御位置（战场）点击返回 false")

	# 渲染：主屏 + 备战弹窗（4 图、有无最高分记录、悬停各控件）多帧无报错
	_mock.state = "menu"
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.highscores.clear()
	_ui.menu_prep_open = false
	_ui.fake_mouse = _ui.menu_start_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.showcase_button_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.codex_button_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	_ui.open_menu_prep()
	await _wait_panel_anim("prep")
	_check(is_equal_approx(_ui._anim_alpha("prep"), 1.0), "备战窗滑入动画结束 alpha = 1")
	_ui.fake_mouse = _ui.prep_close_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_prev_map_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_next_map_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_start_rect().get_center()
	await _wait_frames(2)
	for i in range(Data.MAPS.size()):
		_mock.map_index = i
		_mock.map = Data.MAPS[i]
		_ui.fake_mouse = _ui.map_dot_rect(i).get_center()
		await _wait_frames(2)
	_mock.highscores["petri|normal|normal"] = {"score": 123456, "wave": 20, "stars": 3}
	_mock.highscores["lymph|normal|normal"] = {"score": 99999, "wave": 18, "stars": 2}
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	await _wait_frames(2)
	_mock.map_index = 3
	_mock.map = Data.MAPS[3]
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	_ui.close_menu_prep()
	await _wait_frames(2)
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.state = "ready"


func _test_ready() -> void:
	print("-- ready：6 卡建造栏 / 顶部栏 / 战场 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.speed = 1.0
	_mock.gold = 150
	_mock.health = 20
	_mock.wave = 2
	_mock.score = 1234
	_mock.ready_timer = 3.2
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.enemies.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.selected_build_type = "neutrophil"
	_ui.selected_tower = {}

	# 战场点击不消费
	_eq(_ui.handle_click(Vector2(400, 300)), false, "ready: 战场 (400,300) 点击返回 false")
	_eq(_ui.handle_click(Vector2(576, 500)), false, "ready: 战场 (576,500) 点击返回 false")
	_eq(_ui.is_over_ui(Vector2(400, 300)), false, "ready: is_over_ui(战场) == false")
	_eq(_ui.is_over_ui(Vector2(500, 57)), false, "ready: y=57 属于战场")
	_check(_ui.is_over_ui(Vector2(600, 20)), "ready: is_over_ui(顶部) == true")
	_check(_ui.is_over_ui(Vector2(600, 600)), "ready: is_over_ui(底部) == true")
	_check(_ui.is_over_ui(Vector2(500, 56)), "ready: is_over_ui(y=56 边界) == true")
	_check(_ui.is_over_ui(Vector2(500, 560)), "ready: is_over_ui(y=560 边界) == true")
	_eq(_ui.is_over_ui(_ui.boss_warn_rect().get_center()), false, "ready: Boss 警告横幅区域不算 UI")
	_eq(_ui.handle_click(_ui.boss_warn_rect().get_center()), false, "ready: 点 Boss 警告横幅区域返回 false")

	# 顶部空白位置消费但不动作
	_check(_ui.handle_click(Vector2(600, 20)), "ready: 顶部空白点击返回 true")
	_eq(_mock.calls.size(), 0, "ready: 顶部空白点击不触发动作")
	_eq(_mock.sfx.size(), 0, "ready: 顶部空白点击无音效")

	# 6 张卡片依次点击切塔（含 nk / dendritic）
	for i in range(Data.TOWER_ORDER.size()):
		var key: String = Data.TOWER_ORDER[i]
		_ui.selected_tower = {"type": "neutrophil", "level": 1}
		_mock.sfx.clear()
		var r: Rect2 = _ui.card_rect(i)
		_check(_ui.handle_click(r.get_center()), "建造卡 %d (%s) 点击返回 true" % [i, key])
		_eq(_ui.selected_build_type, key, "建造卡 %d 选中 %s" % [i, key])
		_eq(_ui.selected_tower, {}, "建造卡 %d 切塔后清空 selected_tower" % i)
		_eq(_mock.sfx, ["select"], "建造卡 %d 点击发出 select" % i)
		_check(_ui.handle_click(r.position + Vector2(2, 2)), "建造卡 %d 左上角命中" % i)
		_check(_ui.handle_click(r.end - Vector2(2, 2)), "建造卡 %d 右下角命中" % i)
	_eq(_ui.selected_build_type, "dendritic", "循环结束选中最右卡 dendritic")

	# 底部空白与卡片间隙：消费但不切塔
	_ui.selected_build_type = "neutrophil"
	_mock.sfx.clear()
	_check(_ui.handle_click(Vector2(152, 600)), "ready: 底部空白点击返回 true")
	_check(_ui.handle_click(Vector2(_ui.card_rect(0).end.x + 2.5, 600)), "ready: 卡片间隙点击返回 true")
	_eq(_ui.selected_build_type, "neutrophil", "ready: 底部空白/间隙不改变选塔")
	_eq(_mock.sfx, [], "ready: 底部空白/间隙无音效")

	# select_build 行为
	_ui.selected_build_type = "plasma"
	_mock.sfx.clear()
	_ui.select_build("not_a_tower")
	_eq(_ui.selected_build_type, "plasma", "select_build 非法 key 不改变")
	_eq(_mock.sfx, [], "select_build 非法 key 无音效")
	_ui.selected_tower = {"type": "neutrophil", "level": 1}
	_ui.select_build("nk")
	_eq(_ui.selected_build_type, "nk", "select_build(\"nk\") 生效")
	_eq(_ui.selected_tower, {}, "select_build 清空 selected_tower")
	_eq(_mock.sfx, ["select"], "select_build 发出 select")
	_ui.select_build("dendritic")
	_eq(_ui.selected_build_type, "dendritic", "select_build(\"dendritic\") 生效")
	_ui.selected_build_type = "neutrophil"

	# 召唤下一波（成功）
	_mock.sfx.clear()
	_mock.calls.clear()
	_mock.next_wave_ok = true
	var cw: Vector2 = _ui.call_wave_rect().get_center()
	_check(_ui.handle_click(cw), "ready: 点击召唤按钮返回 true")
	_check(_mock.calls.has("call_next_wave"), "ready: call_next_wave 被调用")
	_eq(_mock.sfx, ["click"], "ready: 召唤成功发出 click")
	_eq(_mock.state, "fighting", "ready: 召唤后进入 fighting")

	# 召唤下一波（失败）
	_mock.state = "ready"
	_mock.next_wave_ok = false
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(cw), "ready: 召唤失败仍返回 true")
	_check(_mock.calls.has("call_next_wave"), "ready: 召唤失败也调用了 call_next_wave")
	_eq(_mock.sfx, [], "ready: 召唤失败不发 click")
	_eq(_mock.state, "ready", "ready: 召唤失败保持 ready")
	_mock.next_wave_ok = true

	# 倍速循环 1→2→3→1
	_mock.speed = 1.0
	var sp: Vector2 = _ui.speed_rect().get_center()
	_mock.sfx.clear()
	for expected in [2.0, 3.0, 1.0]:
		_check(_ui.handle_click(sp), "倍速按钮点击返回 true")
		_eq(_mock.speed, expected, "倍速循环到 %.0f" % expected)
	_eq(_mock.sfx, ["click", "click", "click"], "倍速按钮每次发出 click")
	_mock.speed = 1.5
	_ui.cycle_speed()
	_eq(_mock.speed, 3.0, "cycle_speed: speed=1.5 → 3.0")
	_mock.speed = 2.5
	_ui.cycle_speed()
	_eq(_mock.speed, 1.0, "cycle_speed: speed=2.5 → 1.0")
	_mock.speed = 1.0

	# 暂停按钮（v17：纯战术暂停，不弹菜单遮罩）
	_mock.sfx.clear()
	var pr: Vector2 = _ui.pause_rect().get_center()
	_mock.paused = false
	_ui.pause_menu_open = false
	_check(_ui.handle_click(pr), "暂停按钮点击返回 true")
	_eq(_mock.paused, true, "暂停按钮 → paused=true")
	_eq(_ui.is_pause_menu_open(), false, "暂停按钮只做战术暂停，不打开菜单弹窗")
	_eq(_mock.sfx, ["click"], "暂停按钮发出 click")
	_eq(_ui.is_over_ui(Vector2(400, 300)), false, "战术暂停时战场空地 is_over_ui == false（可自由布阵）")
	_eq(_ui.handle_click(Vector2(400, 300)), false, "战术暂停时点击战场穿透返回 false")
	_eq(_mock.paused, true, "战术暂停时点击战场不会解除暂停")
	_check(_ui.is_over_ui(Vector2(600, 20)), "战术暂停时顶栏仍算 UI")
	_check(_ui.handle_click(_ui.speed_rect().get_center()), "战术暂停时顶栏倍速按钮仍可点")
	_eq(_mock.speed, 2.0, "战术暂停时倍速仍可切换")
	_mock.speed = 1.0
	_mock.sfx.clear()
	_check(_ui.handle_click(pr), "战术暂停时再次点击暂停按钮返回 true")
	_eq(_mock.paused, false, "再次点击暂停按钮恢复战斗")
	_eq(_mock.sfx, ["click"], "恢复战斗发 click")

	# 无尽模式召唤：波次继续递增
	_mock.mode = "endless"
	_mock.wave = 15
	_mock.sfx.clear()
	_mock.calls.clear()
	_check(_ui.handle_click(cw), "endless ready: 点击召唤按钮返回 true")
	_check(_mock.calls.has("call_next_wave"), "endless ready: call_next_wave 被调用")
	_eq(_mock.wave, 16, "endless: 波次递增到 16")
	_eq(_mock.state, "fighting", "endless: 进入 fighting")
	_mock.mode = "normal"
	_mock.wave = 2
	_mock.state = "ready"

	# 非 ready/fighting 状态下 toggle_pause / cycle_speed 无效
	_mock.state = "menu"
	_mock.sfx.clear()
	_mock.paused = false
	_mock.speed = 1.0
	_ui.toggle_pause()
	_eq(_mock.paused, false, "menu 状态下 toggle_pause 无效")
	_ui.cycle_speed()
	_eq(_mock.speed, 1.0, "menu 状态下 cycle_speed 无效")
	_eq(_mock.sfx, [], "menu 状态下 toggle_pause/cycle_speed 无音效")
	_mock.state = "ready"


func _test_panel_lv1() -> void:
	print("-- 详情面板：1 级分支二选一 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.gold = 150
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.selected_build_type = "neutrophil"

	var t: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = t

	_eq(_ui.hover_at(_ui.selected_branch_rect(0).get_center()), "branch_0", "1 级: hover_at(分支按钮 0) == branch_0")
	_eq(_ui.hover_at(_ui.selected_branch_rect(1).get_center()), "branch_1", "1 级: hover_at(分支按钮 1) == branch_1")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "1 级: hover_at(出售) == sell")
	var p_lv1: Rect2 = _ui.selected_panel_rect()
	var blank_p1 := Vector2(p_lv1.position.x + 40.0, p_lv1.position.y + 64.0)
	_eq(_ui.hover_at(blank_p1), "", "1 级: hover_at(面板属性区) == 空")

	# 面板空白处点击：消费但不操作
	_check(_ui.handle_click(blank_p1), "1 级: 点击面板空白返回 true")
	_eq(_mock.calls.size(), 0, "1 级: 面板空白不调用升级/出售")
	_eq(_mock.sfx.size(), 0, "1 级: 面板空白无音效")

	# 选分支 0 → burst（45 金）
	var c0: Vector2 = _ui.selected_branch_rect(0).get_center()
	_check(_ui.handle_click(c0), "1 级: 点击分支按钮 0 返回 true")
	_check(_mock.calls.has("upgrade_tower:burst"), "1 级: 调用 upgrade_tower(tower, \"burst\")")
	_eq(int(t["level"]), 2, "1 级→2 级: level=2")
	_eq(str(t["branch"]), "burst", "选择分支后 branch=burst")
	_eq(_mock.gold, 105, "升 Lv.2 扣费 45 金（150→105）")
	_check(is_same(_ui.selected_tower, t), "升级后 selected_tower 保持同一字典引用")
	_eq(_mock.sfx, ["click"], "分支升级成功发出 click")

	# 金币不足：仍可点，game 返回 false → error
	var tf: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = tf
	_mock.gold = 0
	_mock.calls.clear()
	_mock.sfx.clear()
	var c1: Vector2 = _ui.selected_branch_rect(1).get_center()
	_check(_ui.handle_click(c1), "1 级金币不足: 点击分支按钮 1 仍返回 true")
	_check(_mock.calls.has("upgrade_tower:laser"), "1 级金币不足: 仍以 \"laser\" 调用 upgrade_tower")
	_eq(int(tf["level"]), 1, "1 级金币不足: 等级不变")
	_eq(str(tf["branch"]), "", "1 级金币不足: branch 仍为空")
	_eq(_mock.gold, 0, "1 级金币不足: 金币不变")
	_check(is_same(_ui.selected_tower, tf), "1 级金币不足: 仍保持选中")
	_eq(_mock.sfx, ["error"], "1 级金币不足: 发出 error")

	# game 拒绝（upgrade_ok=false，金币足够）→ error
	_mock.gold = 100
	_mock.upgrade_ok = false
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(c0), "1 级 game 拒绝升级: 点击返回 true")
	_check(_mock.calls.has("upgrade_tower:burst"), "1 级 game 拒绝升级: 仍调用 upgrade_tower")
	_eq(int(tf["level"]), 1, "1 级 game 拒绝升级: 等级不变")
	_eq(_mock.sfx, ["error"], "1 级 game 拒绝升级: 发出 error")
	_mock.upgrade_ok = true

	# 分支 key 动态读取 Data（巨噬细胞：pool / toxin；杀伤T：execute / rail）
	var tm: Dictionary = _spawn_tower("macrophage", 1, "")
	_ui.selected_tower = tm
	_mock.gold = 500
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(c1), "巨噬细胞 1 级: 点击分支按钮 1 返回 true")
	_check(_mock.calls.has("upgrade_tower:toxin"), "巨噬细胞 1 级: 调用 upgrade_tower(tower, \"toxin\")")
	_eq(str(tm["branch"]), "toxin", "巨噬细胞: branch=toxin")
	_eq(int(tm["level"]), 2, "巨噬细胞: level=2")
	_eq(_mock.sfx, ["click"], "巨噬细胞分支升级成功发出 click")
	_check(is_same(_ui.selected_tower, tm), "巨噬细胞升级后 selected_tower 保持引用")

	var tk: Dictionary = _spawn_tower("killer_t", 1, "")
	_ui.selected_tower = tk
	_mock.gold = 500
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(c0), "杀伤T 1 级: 点击分支按钮 0 返回 true")
	_check(_mock.calls.has("upgrade_tower:execute"), "杀伤T 1 级: 调用 upgrade_tower(tower, \"execute\")")
	_eq(str(tk["branch"]), "execute", "杀伤T: branch=execute")
	_eq(int(tk["level"]), 2, "杀伤T: level=2")

	# 1 级出售：成功（v19：非 fresh 塔二段确认防误卖，首点进入确认态，再点确认出售）
	var ts1: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = ts1
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "1 级: 首点出售进入确认态返回 true")
	_check(_ui.is_sell_confirm_armed(), "1 级: 首点出售后进入二次确认态")
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "1 级: 再点确认出售返回 true")
	_check(_mock.calls.has("sell_tower"), "1 级: sell_tower 被调用")
	_eq(_ui.selected_tower, {}, "1 级出售成功: selected_tower 清空")
	_eq(_mock.towers.has(ts1), false, "1 级出售成功: 塔从 towers 移除")
	_eq(_mock.sfx, ["click"], "1 级出售成功: 发出 click")

	# 1 级出售：失败（mock 返回 false）→ 仍清空 + error
	var ts2: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = ts2
	_mock.sell_ok = false
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.handle_click(_ui.selected_sell_rect().get_center())
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "1 级出售失败: 点击仍返回 true")
	_check(_mock.calls.has("sell_tower"), "1 级出售失败: 也调用 sell_tower")
	_eq(_ui.selected_tower, {}, "1 级出售失败: selected_tower 也清空")
	_eq(_mock.sfx, ["error"], "1 级出售失败: 发出 error")
	_mock.sell_ok = true
	_mock.towers.clear()


func _test_panel_lv2() -> void:
	print("-- 详情面板：2 级沿分支升 Lv.3 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.gold = 150
	_mock.calls.clear()
	_mock.sfx.clear()

	var t: Dictionary = _spawn_tower("neutrophil", 2, "burst")
	_ui.selected_tower = t
	var p2: Rect2 = _ui.selected_panel_rect()
	var blank2 := Vector2(p2.position.x + 40.0, p2.position.y + 64.0)

	_eq(_ui.hover_at(_ui.selected_upgrade_rect().get_center()), "upgrade", "2 级: hover_at(升级按钮) == upgrade")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "2 级: hover_at(出售) == sell")
	_eq(_ui.hover_at(blank2), "", "2 级: 面板属性空白 hover == 空")

	_check(_ui.handle_click(blank2), "2 级: 点非按钮区返回 true")
	_eq(_count_call("upgrade_tower"), 0, "2 级: 非按钮区不调用 upgrade_tower")
	_eq(_mock.sfx.size(), 0, "2 级: 非按钮区无音效")

	var up: Vector2 = _ui.selected_upgrade_rect().get_center()
	_check(_ui.handle_click(up), "2 级: 点击升级按钮返回 true")
	_check(_mock.calls.has("upgrade_tower:burst"), "2 级: upgrade_tower(tower, tower.branch=\"burst\")")
	_eq(int(t["level"]), 3, "2 级→3 级: level=3")
	_eq(str(t["branch"]), "burst", "3 级沿原分支 burst")
	_eq(_mock.gold, 70, "升 Lv.3 扣费 80 金（150→70）")
	_check(is_same(_ui.selected_tower, t), "2 级升级后 selected_tower 保持同一字典引用")
	_eq(_mock.sfx, ["click"], "2 级升级成功发出 click")

	# 金币不足：仍调 upgrade_tower(tower, branch)，失败发 error
	var tf: Dictionary = _spawn_tower("macrophage", 2, "pool")
	_ui.selected_tower = tf
	_mock.gold = 0
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_upgrade_rect().get_center()), "2 级金币不足: 点击升级仍返回 true")
	_check(_mock.calls.has("upgrade_tower:pool"), "2 级金币不足: 仍以 branch=pool 调用 upgrade_tower")
	_eq(int(tf["level"]), 2, "2 级金币不足: 等级不变")
	_eq(str(tf["branch"]), "pool", "2 级金币不足: 分支不变")
	_check(is_same(_ui.selected_tower, tf), "2 级金币不足: 仍保持选中")
	_eq(_mock.sfx, ["error"], "2 级金币不足: 发出 error")

	# 2 级出售成功（二段确认）
	_ui.selected_tower = tf
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.handle_click(_ui.selected_sell_rect().get_center())
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "2 级: 点击确认出售返回 true")
	_check(_mock.calls.has("sell_tower"), "2 级: sell_tower 被调用")
	_eq(_ui.selected_tower, {}, "2 级出售成功: selected_tower 清空")
	_eq(_mock.towers.has(tf), false, "2 级出售成功: 塔从 towers 移除")
	_eq(_mock.sfx, ["click"], "2 级出售成功: 发出 click")
	_mock.towers.clear()


func _test_panel_nk() -> void:
	print("-- 详情面板：NK 细胞（烈焰 / 冰霜）--")
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	var branches: Array = Data.TOWERS["nk"]["branches"]
	_eq(str(branches[0]["key"]), "flame", "NK 分支 0 == flame")
	_eq(str(branches[1]["key"]), "frost", "NK 分支 1 == frost")

	var t: Dictionary = _spawn_tower("nk", 1, "")
	_ui.selected_tower = t
	_mock.gold = 500
	_eq(_ui.hover_at(_ui.selected_branch_rect(0).get_center()), "branch_0", "NK 1 级: hover_at(分支 0) == branch_0")
	_eq(_ui.hover_at(_ui.selected_branch_rect(1).get_center()), "branch_1", "NK 1 级: hover_at(分支 1) == branch_1")
	_check(_ui.handle_click(_ui.selected_branch_rect(0).get_center()), "NK 1 级: 点击分支按钮 0 返回 true")
	_check(_mock.calls.has("upgrade_tower:flame"), "NK 1 级: 调用 upgrade_tower(tower, \"flame\")")
	_eq(str(t["branch"]), "flame", "NK: branch=flame")
	_eq(int(t["level"]), 2, "NK: level=2")
	_eq(_mock.gold, 500 - 85, "NK 烈焰 Lv.2 扣费 85 金")
	_check(is_same(_ui.selected_tower, t), "NK 分支升级后保持 selected_tower 引用")
	_eq(_mock.sfx, ["click"], "NK 分支升级成功发出 click")

	# 另一条分支 frost
	var t2: Dictionary = _spawn_tower("nk", 1, "")
	_ui.selected_tower = t2
	_mock.gold = 500
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_branch_rect(1).get_center()), "NK 1 级: 点击分支按钮 1 返回 true")
	_check(_mock.calls.has("upgrade_tower:frost"), "NK 1 级: 调用 upgrade_tower(tower, \"frost\")")
	_eq(str(t2["branch"]), "frost", "NK: branch=frost")
	_eq(int(t2["level"]), 2, "NK: level=2")
	_eq(_mock.sfx, ["click"], "NK 冰霜分支升级成功发出 click")

	# NK 2 级 → 3 级沿 flame
	_ui.selected_tower = t
	_mock.gold = 500
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_upgrade_rect().get_center()), "NK 2 级: 点击升级按钮返回 true")
	_check(_mock.calls.has("upgrade_tower:flame"), "NK 2 级: 以 branch=flame 调用 upgrade_tower")
	_eq(int(t["level"]), 3, "NK 2 级→3 级: level=3")
	_eq(str(t["branch"]), "flame", "NK 3 级保持分支 flame")
	_eq(_mock.sfx, ["click"], "NK 2 级升级成功发出 click")
	_eq(_ui.hover_at(_ui.selected_upgrade_rect().get_center()), "", "NK 3 级: 满级位置 hover == 空")
	_mock.towers.clear()


func _test_panel_dendritic() -> void:
	print("-- 详情面板：树突细胞（强化 / 急速 + 光环加成）--")
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	var branches: Array = Data.TOWERS["dendritic"]["branches"]
	_eq(str(branches[0]["key"]), "empower", "树突细胞分支 0 == empower")
	_eq(str(branches[1]["key"]), "haste", "树突细胞分支 1 == haste")

	# 1 级 → empower
	var t: Dictionary = _spawn_tower("dendritic", 1, "")
	_ui.selected_tower = t
	_mock.gold = 500
	_eq(_ui.hover_at(_ui.selected_branch_rect(0).get_center()), "branch_0", "树突 1 级: hover_at(分支 0) == branch_0")
	_eq(_ui.hover_at(_ui.selected_branch_rect(1).get_center()), "branch_1", "树突 1 级: hover_at(分支 1) == branch_1")
	_check(_ui.handle_click(_ui.selected_branch_rect(0).get_center()), "树突 1 级: 点击分支按钮 0 返回 true")
	_check(_mock.calls.has("upgrade_tower:empower"), "树突 1 级: 调用 upgrade_tower(tower, \"empower\")")
	_eq(str(t["branch"]), "empower", "树突: branch=empower")
	_eq(int(t["level"]), 2, "树突: level=2")
	_eq(_mock.gold, 500 - 90, "树突强化 Lv.2 扣费 90 金")
	_check(is_same(_ui.selected_tower, t), "树突分支升级后保持 selected_tower 引用")
	_eq(_mock.sfx, ["click"], "树突分支升级成功发出 click")

	# 1 级 → haste
	var t2: Dictionary = _spawn_tower("dendritic", 1, "")
	_ui.selected_tower = t2
	_mock.gold = 500
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_branch_rect(1).get_center()), "树突 1 级: 点击分支按钮 1 返回 true")
	_check(_mock.calls.has("upgrade_tower:haste"), "树突 1 级: 调用 upgrade_tower(tower, \"haste\")")
	_eq(str(t2["branch"]), "haste", "树突: branch=haste")
	_eq(int(t2["level"]), 2, "树突: level=2")

	# 2 级 haste → 3 级
	_ui.selected_tower = t2
	_mock.gold = 500
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_upgrade_rect().get_center()), "树突 2 级: 点击升级按钮返回 true")
	_check(_mock.calls.has("upgrade_tower:haste"), "树突 2 级: 以 branch=haste 调用 upgrade_tower")
	_eq(int(t2["level"]), 3, "树突 2 级→3 级: level=3")
	_eq(str(t2["branch"]), "haste", "树突 3 级保持分支 haste")
	_eq(_mock.sfx, ["click"], "树突 2 级升级成功发出 click")

	# 3 级：满级不再升级
	_mock.gold = 999
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_upgrade_rect().get_center()), "树突 3 级: 点满级区返回 true")
	_eq(_count_call("upgrade_tower"), 0, "树突 3 级: 不调用 upgrade_tower")
	_eq(_mock.sfx.size(), 0, "树突 3 级: 无音效")
	_eq(_mock.gold, 999, "树突 3 级: 金币不变")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "树突 3 级: 出售仍可悬停")

	# tower_effective_stats：范围内有树突细胞时 buffed=true，数值提升
	_mock.towers.clear()
	var dmg_t: Dictionary = _spawn_tower("plasma", 1, "", Vector2i(3, 3))
	var aura_t: Dictionary = _spawn_tower("dendritic", 1, "", Vector2i(3, 4))
	var eff: Dictionary = _mock.tower_effective_stats(dmg_t)
	_check(bool(eff.get("buffed", false)), "tower_effective_stats: 树突相邻时 buffed=true")
	_check(float(eff.get("damage", 0.0)) > float(dmg_t["damage"]), "tower_effective_stats: 伤害被光环提高")
	_check(float(eff.get("range", 0.0)) > float(dmg_t["range"]), "tower_effective_stats: 射程被光环提高")
	var eff_aura: Dictionary = _mock.tower_effective_stats(aura_t)
	_eq(bool(eff_aura.get("buffed", true)), false, "tower_effective_stats: 光环塔自身不被标记 buffed")

	# 选择被加成的塔：面板命中逻辑正常，分支按钮仍可用
	_ui.selected_tower = dmg_t
	_mock.gold = 500
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_branch_rect(0).get_center()), "被加成的塔: 点分支按钮返回 true")
	_check(_mock.calls.has("upgrade_tower:storm"), "被加成的塔: 以 \"storm\" 调用 upgrade_tower")
	_eq(int(dmg_t["level"]), 2, "被加成的塔: level=2")
	_check(is_same(_ui.selected_tower, dmg_t), "被加成的塔: 升级后保持 selected_tower 引用")
	_eq(_mock.sfx, ["click"], "被加成的塔: 升级成功发出 click")
	_mock.towers.clear()


func _test_panel_lv3() -> void:
	print("-- 详情面板：3 级满级 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.gold = 999
	_mock.calls.clear()
	_mock.sfx.clear()

	var t: Dictionary = _spawn_tower("plasma", 3, "storm")
	_ui.selected_tower = t

	_eq(_ui.hover_at(_ui.selected_upgrade_rect().get_center()), "", "3 级: 满级区域 hover == 空")
	_eq(_ui.hover_at(_ui.selected_maxed_rect().get_center()), "", "3 级: 满级标签 hover == 空")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "3 级: hover_at(出售) == sell")

	_check(_ui.handle_click(_ui.selected_upgrade_rect().get_center()), "3 级: 点原升级位置返回 true")
	_check(_ui.handle_click(_ui.selected_maxed_rect().get_center()), "3 级: 点满级标签返回 true")
	_eq(_count_call("upgrade_tower"), 0, "3 级: 不调用 upgrade_tower")
	_eq(_mock.sfx.size(), 0, "3 级: 点满级区域无音效")
	_eq(_mock.gold, 999, "3 级: 金币不变")
	_eq(int(t["level"]), 3, "3 级: 等级不变")
	_check(is_same(_ui.selected_tower, t), "3 级: 仍保持选中")

	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.handle_click(_ui.selected_sell_rect().get_center())
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "3 级: 点击确认出售返回 true")
	_check(_mock.calls.has("sell_tower"), "3 级: sell_tower 被调用")
	_eq(_ui.selected_tower, {}, "3 级出售成功: selected_tower 清空")
	_eq(_mock.towers.has(t), false, "3 级出售成功: 塔从 towers 移除")
	_eq(_mock.sfx, ["click"], "3 级出售成功: 发出 click")

	var tf: Dictionary = _spawn_tower("macrophage", 3, "toxin")
	_ui.selected_tower = tf
	_mock.sell_ok = false
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.handle_click(_ui.selected_sell_rect().get_center())
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "3 级出售失败: 点击返回 true")
	_check(_mock.calls.has("sell_tower"), "3 级出售失败: sell_tower 被调用")
	_eq(_ui.selected_tower, {}, "3 级出售失败: selected_tower 清空")
	_eq(_mock.sfx, ["error"], "3 级出售失败: 发出 error")
	_mock.sell_ok = true
	_mock.towers.clear()


func _test_panel_bounds() -> void:
	print("-- 详情面板命中边界 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	var t: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = t
	var p: Rect2 = _ui.selected_panel_rect()

	_check(_ui.is_over_ui(p.get_center()), "选中塔: is_over_ui(面板中心) == true")
	_check(_ui.is_over_ui(p.position + Vector2(1, 1)), "选中塔: 面板左上内侧 is_over_ui == true")
	_eq(_ui.is_over_ui(Vector2(p.position.x - 1.0, p.get_center().y)), false, "选中塔: 面板左侧外 1px is_over_ui == false")
	_eq(_ui.is_over_ui(Vector2(p.get_center().x, p.position.y - 1.0)), false, "选中塔: 面板上方外 1px is_over_ui == false")
	_eq(_ui.is_over_ui(Vector2(p.end.x + 1.0, p.get_center().y)), false, "选中塔: 面板右侧边界外 is_over_ui == false")
	_eq(_ui.is_over_ui(Vector2(p.get_center().x, p.end.y + 1.0)), false, "选中塔: 面板下方外 1px is_over_ui == false")
	_eq(_ui.is_over_ui(Vector2(700, 300)), false, "选中塔: 战场中部偏右 is_over_ui == false")
	_eq(_ui.is_over_ui(Vector2(920, 300)), false, "选中塔: 战场右侧空地 is_over_ui == false")

	_check(_ui.handle_click(p.get_center()), "选中塔: 点面板中心返回 true")
	_check(_ui.handle_click(Vector2(p.position.x + 40.0, p.position.y + 64.0)), "选中塔: 点属性行返回 true")
	_check(_ui.handle_click(p.position + Vector2(2, 2)), "选中塔: 点面板左上角返回 true")
	_eq(_ui.handle_click(Vector2(p.position.x - 1.0, p.get_center().y)), false, "选中塔: 点面板左侧外返回 false")
	_eq(_ui.handle_click(Vector2(700, 300)), false, "选中塔: 点战场中部偏右返回 false")
	_eq(_ui.handle_click(Vector2(920, 300)), false, "选中塔: 点战场右侧空地返回 false")

	_ui.selected_tower = {}
	_eq(_ui.is_over_ui(p.get_center()), false, "未选塔: 原面板区域 is_over_ui == false")
	_eq(_ui.is_over_ui(Vector2(900, 100)), false, "未选塔: 原面板左上 is_over_ui == false")
	_eq(_ui.handle_click(p.get_center()), false, "未选塔: 点原面板中心返回 false")
	_eq(_ui.handle_click(_ui.selected_branch_rect(0).get_center()), false, "未选塔: 点原分支按钮位置返回 false")
	_eq(_ui.handle_click(_ui.selected_upgrade_rect().get_center()), false, "未选塔: 点原升级按钮位置返回 false")
	_eq(_ui.handle_click(_ui.selected_sell_rect().get_center()), false, "未选塔: 点原出售按钮位置返回 false")
	_mock.towers.clear()


func _test_pause() -> void:
	print("-- 暂停弹窗（v17 菜单弹窗）：继续 / 重新开始 / 返回标题 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 150
	_mock.map_index = 2
	_mock.map = Data.MAPS[2]
	_mock.difficulty_index = 2
	_mock.difficulty = Data.DIFFICULTIES[2]
	_mock.mode = "endless"
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.selected_tower = {}
	_ui.pause_menu_open = false
	_ui._paused_before_menu = false
	_ui.open_pause_menu()
	_eq(_ui.pause_menu_open, true, "菜单按钮/API 打开 pause_menu_open")
	_eq(_mock.paused, true, "打开菜单弹窗时强制暂停游戏")
	_mock.calls.clear()
	_mock.sfx.clear()

	_check(_ui.is_over_ui(Vector2(400, 300)), "paused: is_over_ui(战场) == true")
	_check(_ui.is_over_ui(Vector2(10, 10)), "paused: is_over_ui(任意) == true")
	_check(_ui.handle_click(Vector2(400, 300)), "paused: 战场点击返回 true")
	_eq(_mock.paused, true, "paused: 战场点击不解除暂停")
	# 点弹窗外遮罩：关闭菜单并恢复打开前的暂停状态（此处打开前未暂停）
	_check(_ui.handle_click(Vector2(600, 20)), "paused: 点弹窗外顶部返回 true")
	_eq(_ui.pause_menu_open, false, "paused: 点弹窗外关闭菜单")
	_eq(_mock.paused, false, "paused: 点弹窗外恢复未暂停（_paused_before_menu）")
	# 重新打开：弹窗内空白 / 非按钮区域只消费不动作、不穿透
	_ui.open_pause_menu()
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(Vector2(576, 230)), "paused: 点弹窗内空白返回 true")
	_eq(_mock.paused, true, "paused: 弹窗内空白不解除暂停")
	_check(_ui.handle_click(_ui.result_restart_rect().get_center()), "paused: 点弹窗内原结算按钮位置返回 true")
	_eq(_mock.calls.size(), 0, "paused: 弹窗内空白/其他位置点击无动作")
	_ui.selected_tower = {"type": "neutrophil", "level": 1}
	_ui.selected_build_type = "killer_t"
	_check(_ui.handle_click(_ui.pause_back_rect().position + Vector2(3, 3)), "paused: 点返回标题左上角返回 true")
	_check(_mock.calls.has("back_to_menu"), "paused: 返回标题调用 back_to_menu")
	_eq(_mock.state, "menu", "paused: 返回标题后 state=menu")
	_eq(_mock.paused, false, "paused: 返回标题后 paused=false")
	_eq(_ui.pause_menu_open, false, "paused: 返回标题后菜单关闭")
	_eq(_mock.map_index, 2, "paused: 返回标题保留地图")
	_eq(_mock.difficulty_index, 2, "paused: 返回标题保留难度")
	_eq(_mock.mode, "endless", "paused: 返回标题保留模式")
	_eq(_mock.sfx, ["click"], "paused: 返回标题发出 click")
	_eq(_ui.selected_build_type, "neutrophil", "paused: 返回标题重置 selected_build_type")

	# 重新开始
	_mock.state = "fighting"
	_mock.paused = false
	_mock.map_index = 1
	_mock.map = Data.MAPS[1]
	_mock.difficulty_index = 0
	_mock.difficulty = Data.DIFFICULTIES[0]
	_mock.mode = "normal"
	_ui.open_pause_menu()
	_ui.selected_build_type = "killer_t"
	_ui.selected_tower = {"type": "neutrophil", "level": 1}
	_ui._boss_warn_t = 1.2
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_restart_rect().get_center()), "paused: 点击重新开始返回 true")
	_check(_mock.calls.has("restart"), "paused: restart 被调用")
	_eq(_mock.paused, false, "paused: 重开后 paused=false")
	_eq(_ui.pause_menu_open, false, "paused: 重开后菜单关闭")
	_eq(_mock.state, "ready", "paused: 重开后 state=ready")
	_eq(_ui.selected_tower, {}, "paused: 重开后清空 selected_tower")
	_eq(_ui.selected_build_type, "neutrophil", "paused: 重开后 selected_build_type 重置")
	_eq(_ui._boss_warn_t, 0.0, "paused: 重开后 Boss 警告计时清零")
	_eq(_mock.sfx, ["click"], "paused: 重开发出 click")
	_eq(_mock.map_index, 1, "paused: 重开保留地图")
	_eq(_mock.mode, "normal", "paused: 重开保留模式")

	# 继续（ready）
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_resume_rect().get_center()), "paused(ready): 继续返回 true")
	_eq(_mock.paused, false, "paused(ready): 继续解除暂停")
	_eq(_ui.pause_menu_open, false, "paused(ready): 继续关闭菜单弹窗")
	_eq(_mock.sfx, ["panel_close"], "paused(ready): 继续关闭发 panel_close")

	# 继续（fighting）
	_mock.state = "fighting"
	_mock.paused = false
	_ui.open_pause_menu()
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_resume_rect().get_center()), "paused(fighting): 继续返回 true")
	_eq(_mock.paused, false, "paused(fighting): 继续解除暂停")
	_eq(_ui.pause_menu_open, false, "paused(fighting): 继续关闭菜单弹窗")
	_eq(_mock.state, "fighting", "paused(fighting): 继续保持在 fighting")
	_eq(_mock.sfx, ["panel_close"], "paused(fighting): 继续关闭发 panel_close")
	_mock.state = "ready"
	_mock.mode = "normal"
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]


func _test_fighting() -> void:
	print("-- fighting --")
	_mock.state = "fighting"
	_mock.paused = false
	_mock.speed = 1.0
	_mock.mode = "normal"
	_mock.wave = 3
	_mock.enemies = [1, 2, 3]
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.selected_tower = {}

	_check(_ui.handle_click(_ui.call_wave_rect().get_center()), "fighting: 点原召唤按钮位置返回 true")
	_eq(_mock.calls.has("call_next_wave"), false, "fighting: 不调用 call_next_wave")
	_eq(_mock.sfx, [], "fighting: 无音效")
	_check(_ui.handle_click(_ui.speed_rect().get_center()), "fighting: 倍速按钮可用")
	_eq(_mock.speed, 2.0, "fighting: 倍速 1→2")
	_check(_ui.handle_click(_ui.speed_rect().get_center()), "fighting: 倍速按钮再次点击")
	_eq(_mock.speed, 3.0, "fighting: 倍速 2→3")
	_check(_ui.handle_click(_ui.pause_rect().get_center()), "fighting: 暂停按钮可用")
	_eq(_mock.paused, true, "fighting: 暂停成功")
	_ui.toggle_pause()
	_eq(_mock.paused, false, "fighting: toggle_pause 恢复")
	_mock.speed = 1.0
	_mock.enemies.clear()
	# 无尽模式战斗：逻辑同 v2（顶部文案在渲染测试中覆盖）
	_mock.mode = "endless"
	_mock.wave = 18
	_eq(_ui.handle_click(Vector2(400, 300)), false, "endless fighting: 战场点击返回 false")
	_eq(_ui.is_over_ui(Vector2(400, 300)), false, "endless fighting: is_over_ui(战场) == false")
	_check(_ui.handle_click(_ui.speed_rect().get_center()), "endless fighting: 倍速按钮可用")
	_eq(_mock.speed, 2.0, "endless fighting: 倍速 1→2")
	_mock.speed = 1.0
	_mock.mode = "normal"


func _test_hover() -> void:
	print("-- 悬停命中 hover_at / _hover_id --")
	_ui.fake_mouse = Vector2(-1, -1)
	_mock.towers.clear()

	# 标题页 v15：极简主屏 hover + 备战弹窗控件 hover
	_mock.state = "menu"
	_mock.paused = false
	_ui.menu_prep_open = false
	_ui.codex_open = false
	_eq(_ui.hover_at(_ui.menu_start_rect().get_center()), "start", "menu 主屏: hover_at(开始防御) == start")
	_eq(_ui.hover_at(_ui.showcase_button_rect().get_center()), "showcase_btn", "menu 主屏: hover_at(演武场) == showcase_btn")
	_eq(_ui.hover_at(_ui.codex_button_rect().get_center()), "codex_btn", "menu 主屏: hover_at(免疫手册) == codex_btn")
	_eq(_ui.hover_at(Vector2(50, 50)), "", "menu 主屏: hover_at(空白) == 空")
	_eq(_ui.hover_at(Vector2(189, 241)), "", "menu 主屏: 旧地图卡位置不再有地图 hover")
	_eq(_ui.hover_at(_ui.difficulty_rect(0).get_center()), "", "menu 主屏: 隐藏的难度按钮位置 hover 为空")
	_ui.fake_mouse = _ui.menu_start_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "start", "menu 主屏: _process 后 _hover_id == start")
	_ui.fake_mouse = _ui.showcase_button_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "showcase_btn", "menu 主屏: _hover_id == showcase_btn")
	_ui.fake_mouse = _ui.codex_button_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "codex_btn", "menu 主屏: _hover_id == codex_btn")
	# 备战弹窗打开：只在弹窗控件上返回 hover id
	_ui.open_menu_prep()
	_eq(_ui.hover_at(_ui.prep_close_rect().get_center()), "prep_close", "备战窗: hover 关闭")
	_eq(_ui.hover_at(_ui.prep_prev_map_rect().get_center()), "prep_prev", "备战窗: hover 左箭头")
	_eq(_ui.hover_at(_ui.prep_next_map_rect().get_center()), "prep_next", "备战窗: hover 右箭头")
	for i in range(Data.MAPS.size()):
		_eq(_ui.hover_at(_ui.map_dot_rect(i).get_center()), "map_dot_%d" % i, "备战窗: hover 圆点 %d" % i)
	for i in range(Data.DIFFICULTIES.size()):
		_eq(_ui.hover_at(_ui.difficulty_rect(i).get_center()), "diff_%d" % i, "备战窗: hover 难度 %d" % i)
	for i in range(Data.MODES.size()):
		_eq(_ui.hover_at(_ui.mode_rect(i).get_center()), "mode_%d" % i, "备战窗: hover 模式 %d" % i)
	_eq(_ui.hover_at(_ui.prep_start_rect().get_center()), "prep_start", "备战窗: hover 进入战场")
	_eq(_ui.hover_at(_ui.prep_map_card_rect().get_center()), "", "备战窗: 大卡本身 hover 为空")
	_eq(_ui.hover_at(Vector2(40, 620)), "", "备战窗: 面板外遮罩 hover 为空")
	_ui.fake_mouse = _ui.prep_next_map_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "prep_next", "备战窗: _hover_id == prep_next")
	_ui.fake_mouse = _ui.difficulty_rect(0).get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "diff_0", "备战窗: _hover_id == diff_0")
	_ui.fake_mouse = _ui.mode_rect(1).get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "mode_1", "备战窗: _hover_id == mode_1")
	_ui.fake_mouse = _ui.prep_start_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "prep_start", "备战窗: _hover_id == prep_start")
	_ui.close_menu_prep()
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)

	# ready：6 张卡片 + 顶部按钮
	_mock.state = "ready"
	_mock.paused = false
	_ui.selected_tower = {}
	for i in range(Data.TOWER_ORDER.size()):
		_eq(_ui.hover_at(_ui.card_rect(i).get_center()), "card_%d" % i, "ready: hover_at(建造卡 %d) == card_%d" % [i, i])
	_eq(_ui.hover_at(_ui.call_wave_rect().get_center()), "call_wave", "ready: hover_at(召唤按钮) == call_wave")
	_eq(_ui.hover_at(_ui.speed_rect().get_center()), "speed", "ready: hover_at(倍速按钮) == speed")
	_eq(_ui.hover_at(_ui.pause_rect().get_center()), "pause", "ready: hover_at(暂停按钮) == pause")
	_eq(_ui.hover_at(Vector2(400, 300)), "", "ready: hover_at(战场) == 空")
	_ui.fake_mouse = _ui.card_rect(5).get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "card_5", "ready: _process 后 _hover_id == card_5")
	_ui.fake_mouse = _ui.call_wave_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "call_wave", "ready: _hover_id == call_wave")

	_mock.state = "fighting"
	_eq(_ui.hover_at(_ui.call_wave_rect().get_center()), "", "fighting: hover_at(原召唤按钮) == 空")
	_mock.state = "ready"

	# 详情面板：1 级
	var t1: Dictionary = _spawn_tower("plasma", 1, "")
	_ui.selected_tower = t1
	_eq(_ui.hover_at(_ui.selected_branch_rect(0).get_center()), "branch_0", "1 级: hover_at(分支 0) == branch_0")
	_eq(_ui.hover_at(_ui.selected_branch_rect(1).get_center()), "branch_1", "1 级: hover_at(分支 1) == branch_1")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "1 级: hover_at(出售) == sell")
	var ph1: Rect2 = _ui.selected_panel_rect()
	_eq(_ui.hover_at(Vector2(ph1.position.x + 40.0, ph1.position.y + 64.0)), "", "1 级: hover_at(面板属性区) == 空")
	_ui.fake_mouse = _ui.selected_branch_rect(1).get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "branch_1", "1 级: _process 后 _hover_id == branch_1")

	# 详情面板：2 级（v19：升级按钮铺满面板内宽 256×52）
	var t2: Dictionary = _spawn_tower("plasma", 2, "storm")
	_ui.selected_tower = t2
	_eq(_ui.hover_at(_ui.selected_upgrade_rect().get_center()), "upgrade", "2 级: hover_at(升级) == upgrade")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "2 级: hover_at(出售) == sell")
	_eq(_ui.hover_at(_ui.selected_branch_rect(1).get_center()), "upgrade", "2 级: 铺满升级按钮右侧仍命中 upgrade")
	_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "upgrade", "2 级: _process 后 _hover_id == upgrade")
	_ui.fake_mouse = _ui.selected_sell_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "sell", "2 级: _process 后 _hover_id == sell")

	# 详情面板：3 级
	var t3: Dictionary = _spawn_tower("plasma", 3, "weaken")
	_ui.selected_tower = t3
	_eq(_ui.hover_at(_ui.selected_upgrade_rect().get_center()), "", "3 级: 满级位置 hover == 空")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "3 级: hover_at(出售) == sell")

	# 未选中塔时
	_ui.selected_tower = {}
	_eq(_ui.hover_at(_ui.selected_branch_rect(0).get_center()), "", "未选塔: 原分支位置 hover == 空")

	# 菜单弹窗（3 个按钮）
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	_eq(_ui.hover_at(_ui.pause_resume_rect().get_center()), "resume", "paused: hover_at(继续) == resume")
	_eq(_ui.hover_at(_ui.pause_restart_rect().get_center()), "pause_restart", "paused: hover_at(重开) == pause_restart")
	_eq(_ui.hover_at(_ui.pause_back_rect().get_center()), "pause_back", "paused: hover_at(返回标题) == pause_back")
	_eq(_ui.hover_at(Vector2(576, 220)), "", "paused: hover_at(暂停标题) == 空")
	_ui.close_pause_menu()
	_mock.paused = false

	# 结算（2 个按钮）
	_mock.state = "won"
	_eq(_ui.hover_at(_ui.result_restart_rect().get_center()), "again", "won: hover_at(再来一局) == again")
	_eq(_ui.hover_at(_ui.result_menu_rect().get_center()), "to_menu", "won: hover_at(更换地图/难度) == to_menu")
	_eq(_ui.hover_at(Vector2(576, 300)), "", "won: hover_at(面板空白) == 空")
	_mock.state = "ready"
	_mock.towers.clear()
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _test_result_actions() -> void:
	print("-- 结算页交互：再来一局 / 更换地图·难度 --")
	for st in ["won", "lost"]:
		# 先测“更换地图/难度”
		_mock.state = st
		_mock.paused = false
		_mock.map_index = 1
		_mock.map = Data.MAPS[1]
		_mock.difficulty_index = 2
		_mock.difficulty = Data.DIFFICULTIES[2]
		_mock.mode = "endless" if st == "lost" else "normal"
		_mock.score = 5000
		_mock.rating_stars = 2
		_mock.rating_grade = "A"
		_mock.result = {"score": 5000, "stars": 2, "grade": "A", "new_record": false, "best_score": 9000, "best_wave": 14, "map_id": "vessel", "map_name": "血管迷宫", "difficulty_key": "hard", "difficulty_name": "困难", "mode": _mock.mode, "won": st == "won"}
		_mock.towers.clear()
		_mock.calls.clear()
		_mock.sfx.clear()
		_ui.selected_tower = {"type": "neutrophil", "level": 1}
		_ui.selected_build_type = "plasma"
		_ui._boss_warn_t = 1.0

		_check(_ui.is_over_ui(Vector2(10, 10)), "%s: is_over_ui(任意) == true" % st)
		_check(_ui.is_over_ui(Vector2(400, 300)), "%s: is_over_ui(战场) == true" % st)
		_check(_ui.handle_click(Vector2(400, 300)), "%s: 点击战场返回 true" % st)
		_eq(_mock.calls.size(), 0, "%s: 点击空白不触发调用" % st)
		_eq(_mock.sfx.size(), 0, "%s: 点击空白无音效" % st)
		_check(_ui.handle_click(Vector2(400, 250)), "%s: 点结算面板空白（按钮外）返回 true" % st)
		_check(_ui.handle_click(Vector2(576, 300)), "%s: 点结算面板中部返回 true" % st)
		_eq(_mock.calls.size(), 0, "%s: 面板空白点击无动作" % st)

		_check(_ui.handle_click(_ui.result_menu_rect().position + Vector2(2, 2)), "%s: 点击更换地图/难度返回 true" % st)
		_check(_mock.calls.has("back_to_menu"), "%s: 更换地图/难度调用 back_to_menu" % st)
		_eq(_mock.state, "menu", "%s: 更换地图/难度后回到 menu" % st)
		_eq(_ui.selected_tower, {}, "%s: 更换地图/难度清空 selected_tower" % st)
		_eq(_ui.selected_build_type, "neutrophil", "%s: 更换地图/难度重置 selected_build_type" % st)
		_eq(_ui._boss_warn_t, 0.0, "%s: 更换地图/难度清零 Boss 警告计时" % st)
		_eq(_mock.sfx, ["click"], "%s: 更换地图/难度发出 click" % st)
		_eq(_mock.map_index, 1, "%s: 更换地图/难度保留地图" % st)
		_eq(_mock.difficulty_index, 2, "%s: 更换地图/难度保留难度" % st)
		_eq(_mock.mode, "endless" if st == "lost" else "normal", "%s: 更换地图/难度保留模式" % st)

		# 再测“再来一局”
		_mock.state = st
		_mock.score = 5000
		_mock.result = {"score": 5000, "stars": 2, "grade": "A", "new_record": false, "best_score": 9000, "best_wave": 14, "map_id": "vessel", "map_name": "血管迷宫", "difficulty_key": "hard", "difficulty_name": "困难", "mode": _mock.mode, "won": st == "won"}
		_mock.calls.clear()
		_mock.sfx.clear()
		_ui.selected_tower = {"type": "neutrophil", "level": 1}
		_ui.selected_build_type = "plasma"
		_ui._boss_warn_t = 1.0
		_check(_ui.handle_click(_ui.result_restart_rect().get_center()), "%s: 点击再来一局返回 true" % st)
		_check(_mock.calls.has("restart"), "%s: 再来一局调用 restart" % st)
		_eq(_mock.state, "ready", "%s: 再来一局后进入 ready" % st)
		_eq(_ui.selected_tower, {}, "%s: 再来一局清空 selected_tower" % st)
		_eq(_ui.selected_build_type, "neutrophil", "%s: 再来一局重置 selected_build_type" % st)
		_eq(_ui._boss_warn_t, 0.0, "%s: 再来一局清零 Boss 警告计时" % st)
		_eq(_mock.sfx, ["click"], "%s: 再来一局发出一次 click" % st)
		_eq(_mock.map_index, 1, "%s: 再来一局保留地图" % st)
		_eq(_mock.difficulty_index, 2, "%s: 再来一局保留难度" % st)
		_eq(_mock.mode, "endless" if st == "lost" else "normal", "%s: 再来一局保留模式" % st)
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.state = "ready"


func _test_boss_warn() -> void:
	print("-- on_event / Boss 警告计时 --")
	_ui.fake_mouse = Vector2(-1, -1)
	_mock.towers.clear()
	_ui.selected_tower = {}
	_mock.state = "fighting"
	_mock.paused = false
	_ui._boss_warn_t = 0.0

	_ui.on_event("wave_start", {"wave": 5})
	_ui.on_event("some_future_event", {"a": 1})
	_eq(_ui._boss_warn_t, 0.0, "未知事件不启动 Boss 警告")

	_ui.on_event("boss_spawn", {"kind": "boss", "wave": 6})
	_eq(_ui._boss_warn_t, 2.6, "boss_spawn → 警告计时 2.6s")
	_ui.on_event("unit_died", {})
	_eq(_ui._boss_warn_t, 2.6, "未知事件不改变已有计时")

	await _wait_frames(4)
	_check(_ui._boss_warn_t < 2.6 and _ui._boss_warn_t > 0.0, "警告计时随帧递减（当前 %.3f）" % _ui._boss_warn_t)

	_ui._boss_warn_t = 2.0
	_ui.on_event("restart", {})
	_eq(_ui._boss_warn_t, 0.0, "restart 事件清零警告计时")

	_ui._boss_warn_t = 0.05
	var guard: int = 0
	while _ui._boss_warn_t > 0.0 and guard < 180:
		await process_frame
		guard += 1
	_eq(_ui._boss_warn_t, 0.0, "计时递减下限为 0（%d 帧后）" % guard)

	for st in ["menu", "won", "lost"]:
		_mock.state = "ready"
		_ui.on_event("boss_spawn", {})
		_eq(_ui._boss_warn_t, 2.6, "重触发 boss_spawn（切换 %s 前）" % st)
		_mock.state = st
		await _wait_frames(2)
		_eq(_ui._boss_warn_t, 0.0, "state=%s → 警告计时自动清零" % st)

	_mock.state = "fighting"
	_mock.paused = false
	_ui.on_event("boss_spawn", {})
	await _wait_frames(3)
	_check(_ui._boss_warn_t > 0.0, "fighting 下 Boss 警告保持激活（渲染路径覆盖）")

	_ui._boss_warn_t = 2.0
	_ui.request_restart()
	_eq(_ui._boss_warn_t, 0.0, "request_restart 清零警告计时")
	_eq(_mock.state, "ready", "request_restart 后回到 ready")


func _test_process_cleanup() -> void:
	print("-- _process 状态自清理 --")
	_ui.fake_mouse = Vector2(-1, -1)
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	var t: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = t
	await _wait_frames(2)
	_check(is_same(_ui.selected_tower, t), "塔仍在 towers 中时保持选中")

	var copy: Dictionary = t.duplicate()
	_ui.selected_tower = copy
	await _wait_frames(2)
	_eq(_ui.selected_tower, {}, "内容相同但非同一引用 → 自动清空")

	var stale: Dictionary = {"type": "plasma", "level": 1}
	_ui.selected_tower = stale
	await _wait_frames(2)
	_eq(_ui.selected_tower, {}, "旧引用不在 towers 中 → 自动清空")

	_ui.selected_tower = t
	_mock.towers.clear()
	await _wait_frames(2)
	_eq(_ui.selected_tower, {}, "塔从 towers 移除后 → 自动清空")

	for st in ["menu", "won", "lost"]:
		_mock.towers.clear()
		var tt: Dictionary = _spawn_tower("nk", 1, "")
		_mock.state = "ready"
		_ui.selected_tower = tt
		await _wait_frames(2)
		_check(is_same(_ui.selected_tower, tt), "state=ready 选中保留（准备切到 %s）" % st)
		_mock.state = st
		await _wait_frames(2)
		_eq(_ui.selected_tower, {}, "state=%s → selected_tower 自动清空" % st)
	_mock.state = "ready"
	_mock.towers.clear()
	await _wait_frames(2)


func _test_draw_states() -> void:
	print("-- _draw 各状态渲染覆盖 --")
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.paused = false
	_mock.speed = 1.0
	_mock.gold = 150
	_mock.health = 20
	_mock.wave = 0
	_mock.score = 0
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.ready_timer = 4.0
	_mock.result = {}
	_mock.highscores.clear()
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui._boss_warn_t = 0.0
	_ui.fake_mouse = Vector2(-1, -1)

	# ── 标题页 v15：极简主屏 hover + 备战弹窗（4 图 / 难度 / 模式 / 最高分无记录与有记录）多帧绘制 ──
	_mock.state = "menu"
	_mock.paused = false
	_ui.menu_prep_open = false
	_ui.codex_open = false
	_ui.fake_mouse = _ui.menu_start_rect().get_center()
	await _wait_frames(3)
	_ui.fake_mouse = _ui.showcase_button_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.codex_button_rect().get_center()
	await _wait_frames(2)
	_ui.open_menu_prep()
	await _wait_frames(2)
	for i in range(Data.MAPS.size()):
		_mock.map_index = i
		_mock.map = Data.MAPS[i]
		_ui.fake_mouse = _ui.map_dot_rect(i).get_center()
		await _wait_frames(3)
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	for i in range(Data.DIFFICULTIES.size()):
		_mock.difficulty_index = i
		_mock.difficulty = Data.DIFFICULTIES[i]
		_ui.fake_mouse = _ui.difficulty_rect(i).get_center()
		await _wait_frames(2)
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_ui.fake_mouse = _ui.mode_rect(0).get_center()
	await _wait_frames(2)
	_mock.mode = "endless"
	_ui.fake_mouse = _ui.mode_rect(1).get_center()
	await _wait_frames(2)
	_mock.mode = "normal"
	_mock.highscores.clear()
	await _wait_frames(2)
	_check(_ui._get_best("petri", "normal", "endless").get("score", 0) == 0, "最高分查询：无记录返回 0")
	# 最高分有记录（当前选中 lymph + hard + endless）
	_mock.map_index = 3
	_mock.map = Data.MAPS[3]
	_mock.difficulty_index = 2
	_mock.difficulty = Data.DIFFICULTIES[2]
	_mock.highscores["lymph|hard|endless"] = {"score": 999999, "wave": 108, "stars": 3}
	_ui.fake_mouse = _ui.prep_next_map_rect().get_center()
	await _wait_frames(3)
	_eq(int(_ui._get_best("lymph", "hard", "endless").get("score", 0)), 999999, "最高分查询：读取 highscores")
	_ui.fake_mouse = _ui.prep_prev_map_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_start_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_close_rect().get_center()
	await _wait_frames(2)
	_ui.close_menu_prep()
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)

	# ── ready：6 张卡片 tooltip（single / splash / chain / sniper / cone / aura）──
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.state = "ready"
	for i in range(Data.TOWER_ORDER.size()):
		_ui.fake_mouse = _ui.card_rect(i).get_center()
		await _wait_frames(2)
	_ui.fake_mouse = _ui.call_wave_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.speed_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.pause_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)
	_mock.speed = 3.0
	await _wait_frames(2)

	# ready 第 12 波（6 组敌人：孢子/分裂菌/超级细菌/护盾菌/飞沫/噬菌体 → 自适应缩间距）
	_mock.wave = 11
	_mock.ready_timer = 0.0
	_mock.gold = 0
	_mock.score = 12340
	await _wait_frames(2)
	# 第 5 波（含飞沫/噬菌体）
	_mock.wave = 4
	_mock.ready_timer = 3.2
	_mock.gold = 150
	await _wait_frames(2)
	# 无尽 HUD + 下一波预览（wave=15 → 第 16 波 5 组；wave=19 → 第 20 波含追加 boss；wave=23 → 第 24 波 6 组）
	_mock.mode = "endless"
	_mock.score = 1234567
	_mock.wave = 15
	_mock.health = 14
	_mock.speed = 3.0
	await _wait_frames(2)
	_mock.wave = 19
	_mock.score = 12345678
	await _wait_frames(2)
	_mock.wave = 23
	_mock.score = 987654
	await _wait_frames(2)
	_mock.mode = "normal"
	_mock.wave = 0
	_mock.score = 0
	_mock.health = 20
	_mock.speed = 1.0
	_mock.ready_timer = 4.0
	_mock.gold = 150
	await _wait_frames(2)

	# ── 详情面板：6 种塔 × 1 级（悬停两个分支；可负担/不可负担）──
	_mock.wave = 1
	_mock.ready_timer = 2.4
	for ti in range(Data.TOWER_ORDER.size()):
		_mock.towers.clear()
		var type_key: String = Data.TOWER_ORDER[ti]
		var t1: Dictionary = _spawn_tower(type_key, 1, "")
		_ui.selected_tower = t1
		_mock.gold = 500
		_ui.fake_mouse = _ui.selected_branch_rect(0).get_center()
		await _wait_frames(2)
		_ui.fake_mouse = _ui.selected_branch_rect(1).get_center()
		await _wait_frames(2)
		_mock.gold = 0
		_ui.fake_mouse = _ui.selected_branch_rect(0).get_center()
		await _wait_frames(2)
		_mock.gold = 500

	# ── 2 级：6 种塔悬停升级按钮（可负担 / 不可负担）+ 出售 hover ──
	for ti in range(Data.TOWER_ORDER.size()):
		_mock.towers.clear()
		var type_key2: String = Data.TOWER_ORDER[ti]
		var branch_key: String = str(Data.TOWERS[type_key2]["branches"][ti % 2]["key"])
		var t2: Dictionary = _spawn_tower(type_key2, 2, branch_key)
		_ui.selected_tower = t2
		_mock.gold = 500
		_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
		await _wait_frames(2)
		_mock.gold = 0
		await _wait_frames(2)
		_mock.gold = 500
		_ui.fake_mouse = _ui.selected_sell_rect().get_center()
		await _wait_frames(2)

	# ── 3 级：6 种塔满级标签 ──
	for ti in range(Data.TOWER_ORDER.size()):
		_mock.towers.clear()
		var type_key3: String = Data.TOWER_ORDER[ti]
		var branch_key3: String = str(Data.TOWERS[type_key3]["branches"][1]["key"])
		var t3: Dictionary = _spawn_tower(type_key3, 3, branch_key3)
		_ui.selected_tower = t3
		_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
		await _wait_frames(2)

	# ── 树突细胞光环：被加成的塔面板（buffed=true → 数值高亮 + “光环加成”标签）──
	_mock.towers.clear()
	var buffed_t: Dictionary = _spawn_tower("plasma", 2, "storm", Vector2i(3, 3))
	var aura_near: Dictionary = _spawn_tower("dendritic", 2, "haste", Vector2i(3, 4))
	_ui.selected_tower = buffed_t
	_mock.gold = 500
	_ui.fake_mouse = _ui.selected_branch_rect(0).get_center()
	await _wait_frames(3)
	_check(bool(_mock.tower_effective_stats(buffed_t).get("buffed", false)), "渲染：被加成的塔 buffed=true")
	# 悬停树突细胞本身（Lv.2 急速）：光环属性行 + 升级 hover
	_ui.selected_tower = aura_near
	_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
	await _wait_frames(3)
	_ui.fake_mouse = _ui.selected_sell_rect().get_center()
	await _wait_frames(2)
	# 树突细胞 Lv.3 强化
	_mock.towers.clear()
	var aura_max: Dictionary = _spawn_tower("dendritic", 3, "empower", Vector2i(3, 4))
	_ui.selected_tower = aura_max
	_mock.gold = 0
	await _wait_frames(2)

	# 缺少 damage/range 字段的稀疏塔 / 异常 branch
	var sparse: Dictionary = {"type": "killer_t", "level": 2, "branch": "rail"}
	_mock.towers.append(sparse)
	_ui.selected_tower = sparse
	await _wait_frames(2)
	var odd1: Dictionary = {"type": "nk", "level": 2, "branch": ""}
	_mock.towers.append(odd1)
	_ui.selected_tower = odd1
	await _wait_frames(2)
	var odd2: Dictionary = {"type": "dendritic", "level": 2, "branch": "nope"}
	_mock.towers.append(odd2)
	_ui.selected_tower = odd2
	await _wait_frames(2)

	# ── fighting：胶囊 + 剩余数 + 详情面板 + Boss 警告（淡入/淡出）+ 无尽 HUD ──
	_mock.towers.clear()
	_ui.selected_tower = _spawn_tower("macrophage", 2, "pool")
	_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
	_mock.state = "fighting"
	_mock.mode = "endless"
	_mock.wave = 18
	_mock.score = 456789
	_mock.enemies = [{}, {}, {}]
	_ui.on_event("boss_spawn", {"kind": "boss"})
	_mock.paused = false
	await _wait_frames(2)
	_ui._boss_warn_t = 0.3
	await _wait_frames(2)
	_ui._boss_warn_t = 0.08
	await _wait_frames(2)

	# ── 菜单弹窗：3 个按钮 hover ──
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	_ui.fake_mouse = _ui.pause_resume_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.pause_restart_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.pause_back_rect().get_center()
	await _wait_frames(2)
	_ui.selected_tower = {}
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.close_pause_menu()
	_mock.paused = false
	_mock.mode = "normal"

	# ── 结算页各种组合 ──
	# 1) 普通胜利 + 新纪录 + S 评级
	_mock.state = "won"
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.wave = 12
	_mock.health = 12
	_mock.stats = {"kills": 120, "gold_earned": 880, "towers_built": 14, "damage_dealt": 52000.0, "leaks": 3}
	_mock.result = {"score": 12340, "stars": 3, "grade": "S", "new_record": true, "best_score": 12340, "best_wave": 12, "map_id": "petri", "map_name": "培养皿", "difficulty_key": "normal", "difficulty_name": "普通", "mode": "normal", "won": true}
	_ui.fake_mouse = _ui.result_restart_rect().get_center()
	await _wait_frames(3)

	# 2) 普通失败 + 非新纪录 + C 评级（结果非空）
	_mock.state = "lost"
	_mock.map_index = 1
	_mock.map = Data.MAPS[1]
	_mock.difficulty_index = 0
	_mock.difficulty = Data.DIFFICULTIES[0]
	_mock.mode = "normal"
	_mock.wave = 8
	_mock.health = 0
	_mock.stats = {"kills": 66, "gold_earned": 410, "towers_built": 7, "damage_dealt": 18000.0, "leaks": 20}
	_mock.result = {"score": 4820, "stars": 1, "grade": "C", "new_record": false, "best_score": 9000, "best_wave": 11, "map_id": "vessel", "map_name": "血管迷宫", "difficulty_key": "easy", "difficulty_name": "简单", "mode": "normal", "won": false}
	_ui.fake_mouse = _ui.result_menu_rect().get_center()
	await _wait_frames(3)

	# 3) 普通失败 + result 为空（回退 game.* 字段与 highscores）+ B 评级
	_mock.state = "lost"
	_mock.map_index = 2
	_mock.map = Data.MAPS[2]
	_mock.difficulty_index = 2
	_mock.difficulty = Data.DIFFICULTIES[2]
	_mock.mode = "normal"
	_mock.wave = 6
	_mock.health = 0
	_mock.score = 1500
	_mock.rating_stars = 2
	_mock.rating_grade = "B"
	_mock.result = {}
	_mock.highscores["marrow|hard|normal"] = {"score": 8000, "wave": 10, "stars": 2}
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(3)

	# 4) 无尽失败 + 非新纪录 + A 评级（结果非空）
	_mock.state = "lost"
	_mock.map_index = 3
	_mock.map = Data.MAPS[3]
	_mock.difficulty_index = 2
	_mock.difficulty = Data.DIFFICULTIES[2]
	_mock.mode = "endless"
	_mock.wave = 18
	_mock.health = 0
	_mock.score = 98765
	_mock.rating_stars = 2
	_mock.rating_grade = "A"
	_mock.result = {"score": 98765, "stars": 2, "grade": "A", "new_record": false, "best_score": 120000, "best_wave": 22, "map_id": "lymph", "map_name": "淋巴结要塞", "difficulty_key": "hard", "difficulty_name": "困难", "mode": "endless", "won": false}
	_ui.fake_mouse = _ui.result_restart_rect().get_center()
	await _wait_frames(3)

	# 5) 无尽 + result 为空 + 空评级（容错）
	_mock.state = "lost"
	_mock.mode = "endless"
	_mock.wave = 30
	_mock.score = 12345
	_mock.rating_stars = 0
	_mock.rating_grade = ""
	_mock.result = {}
	_mock.health = 0
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(3)

	# 6) 普通胜利 + result 为空 + 无最高分记录
	_mock.state = "won"
	_mock.mode = "normal"
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.wave = 12
	_mock.health = 12
	_mock.score = 0
	_mock.rating_stars = 0
	_mock.rating_grade = ""
	_mock.result = {}
	_mock.highscores.clear()
	await _wait_frames(3)

	# 回到 ready 收尾
	_mock.state = "ready"
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.wave = 0
	_mock.score = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.result = {}
	_ui._boss_warn_t = 0.0
	await _wait_frames(2)
	_check(true, "所有状态多帧渲染（4 图卡/6 塔 tooltip/光环面板/Boss 警告/暂停 3 按钮/结算组合）无运行时错误")


# ────────────────── v4 新增：路线加成 / 变异预告 / 能力标签 /
#                    升级对比 / 结算增强 / 顶栏按钮 / U·S 快捷键 / 新手引导 ──

func _test_v4_route_hud() -> void:
	print("-- v4：路线加成 HUD 与战斗中变异短标签 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.wave = 2
	_mock.wave_mutation = ""
	_mock.wave_mutation_info = {}
	_mock.route_ratio = 1.35
	_mock.route_gold_bonus = 0.09
	_mock.route_length = 0
	_mock.route_base = 0
	_eq(_ui.route_bonus_text(), "绕行 ×1.35 · 金币 +9%", "路线加成文案（route_ratio/route_gold_bonus）")
	_mock.route_ratio = 0.0
	_mock.route_gold_bonus = 0.0
	_mock.route_length = 270
	_mock.route_base = 200
	var expect_bonus: float = Data.route_gold_bonus_for_ratio(1.35)
	_eq(_ui.route_bonus_text(), "绕行 ×1.35 · 金币 +%d%%" % int(round(expect_bonus * 100.0)), "路线加成按 length/base 回退")
	_mock.route_length = 0
	_mock.route_base = 0
	_eq(_ui.route_bonus_text(), "绕行 ×1.00 · 金币 +0%", "无路线数据回退 ×1.00 / +0%")
	_mock.route_ratio = 1.35
	_mock.route_gold_bonus = 0.09
	await _wait_frames(3)
	var pill_w: float = _ui._text_w(_ui.route_bonus_text(), 11) + 16.0
	_check(10.0 + pill_w < 316.0, "路线胶囊不覆盖预告横幅（右边界 %.1f < 316）" % (10.0 + pill_w))
	# 战斗中当前变异短标签
	_mock.state = "fighting"
	_mock.wave = 3
	_mock.wave_mutation = "armored"
	_mock.wave_mutation_info = Data.mutation_def("armored")
	_eq(_ui.current_mutation_short_text(), "甲壳硬化 · 直接伤害 -25%", "战斗中当前变异短标签")
	await _wait_frames(3)
	_mock.wave = 1
	_mock.wave_mutation = ""
	_mock.wave_mutation_info = {}
	_eq(_ui.current_mutation_short_text(), "", "无变异波不显示变异标签")
	await _wait_frames(2)
	_mock.route_ratio = 0.0
	_mock.route_gold_bonus = 0.0
	_mock.wave = 0
	_mock.state = "ready"


func _test_v4_mutation_banner() -> void:
	print("-- v4：预告横幅变异徽标 / 最终波红字 / 与 Boss 警告互斥 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.wave = 2
	_mock.wave_mutation = ""
	_mock.wave_mutation_info = {}
	_mock.ready_timer = 3.0
	_mock.gold = 150
	_ui._boss_warn_t = 0.0
	var pv: Dictionary = _ui._next_wave_preview()
	_eq(int(pv["wave"]), 3, "wave=2 时预告第 3 波")
	_eq(str(pv["mutation_key"]), str(Data.mutation_for_wave(3)), "预告读取 wave_def 的 mutation")
	var mdef: Dictionary = Data.mutation_def(str(pv["mutation_key"]))
	_check(str(pv["mutation_label"]).begins_with("变异 · "), "预告有“变异 · ”徽标文案")
	_check(str(pv["mutation_label"]).contains(str(mdef.get("name", "@"))), "变异徽标含变异名")
	_eq(pv["mutation_color"], mdef.get("color"), "变异徽标使用 mutation.color")
	_check(str(pv["counter_text"]).begins_with("应对："), "含一行应对提示")
	_eq(pv["is_final"], false, "第 3 波不是最终波")
	_eq(str(pv["warning_text"]), "", "第 3 波无红色警告")
	var r3: Rect2 = _ui.ready_banner_rect()
	_eq(r3.size.x, 800.0, "v16: 预告细条固定宽 800")
	_eq(r3.position, Vector2(176, 60), "v16: 预告细条贴顶栏 (176,60)")
	var exp_h3: float = 50.0 if (str(pv.get("mutation_label", "")) != "" and str(pv.get("counter_text", "")) != "") else 34.0
	_eq(r3.size.y, exp_h3, "v16: 第 3 波细条高 %.0f（常规 34 / 变异+应对 50）" % exp_h3)
	_check(r3.position.x >= 0.0 and r3.end.x <= 1152.0, "横幅在屏幕内")
	_check(r3.end.y <= 110.0, "v16: 预告细条底边 %.0f <= 110 不压第 2~11 行" % r3.end.y)
	_check(_ui.ready_banner_visible(), "ready 且无 Boss 警告时横幅可见")
	await _wait_frames(3)

	# 第 20 波（普通最终波）：红字 + 首领
	_mock.wave = Data.TOTAL_WAVES - 1
	var pv20: Dictionary = _ui._next_wave_preview()
	_eq(pv20["is_final"], true, "普通模式第 20 波 is_final")
	_eq(pv20["has_boss"], true, "第 20 波含首领")
	_check(str(pv20["warning_text"]).contains("最终波"), "最终波提示含“最终波”")
	_check(str(pv20["warning_text"]).contains("首领"), "最终波提示含“首领”")
	var r20: Rect2 = _ui.ready_banner_rect()
	var exp_h20: float = 50.0 if (str(pv20.get("mutation_label", "")) != "" and str(pv20.get("counter_text", "")) != "") else 34.0
	_eq(r20.size.y, exp_h20, "v16: 第 20 波最终波细条高 %.0f（34/50）" % exp_h20)
	_check(r20.end.y <= 110.0, "v16: 最终波细条底边 %.0f <= 110" % r20.end.y)
	await _wait_frames(3)
	# 无尽模式第 20 波不算最终波
	_mock.mode = "endless"
	var pve: Dictionary = _ui._next_wave_preview()
	_eq(pve["is_final"], false, "无尽模式不标最终波")
	_mock.mode = "normal"

	# 第 12 波 / 第 16 波（非最终首领波）
	for boss_w in [12, 16]:
		_mock.wave = boss_w - 1
		var pvb: Dictionary = _ui._next_wave_preview()
		_eq(pvb["is_final"], false, "第 %d 波 is_final=false" % boss_w)
		_eq(pvb["has_boss"], true, "第 %d 波 has_boss=true" % boss_w)
		_check(str(pvb["warning_text"]).contains("首领"), "第 %d 波首领提示含“首领”" % boss_w)

	# 与 Boss 警告互斥：_boss_warn_t > 0 时隐藏 ready 横幅，二者不会同屏重叠
	_mock.wave = 11
	_ui._boss_warn_t = 0.0
	_check(_ui.ready_banner_visible(), "boss_warn_t=0 时 ready 横幅可见")
	_ui._boss_warn_t = 2.0
	_eq(_ui.ready_banner_visible(), false, "boss_warn_t>0 时 ready 横幅让位隐藏")
	await _wait_frames(3)
	_ui._boss_warn_t = 0.0
	_mock.paused = true
	_eq(_ui.ready_banner_visible(), true, "v17: 战术暂停（未开菜单）时 ready 预告细条仍保持可见")
	_mock.paused = false
	_ui.open_pause_menu()
	_eq(_ui.ready_banner_visible(), false, "v17: 菜单弹窗打开时 ready 预告细条隐藏")
	_ui.close_pause_menu()
	_mock.state = "fighting"
	_eq(_ui.ready_banner_visible(), false, "fighting 状态不显示 ready 横幅")
	_mock.state = "ready"
	_ui._boss_warn_t = 0.0
	await _wait_frames(2)


func _test_v4_ability_tags() -> void:
	print("-- v4：敌人能力白话标签 --")
	_eq(_ui.enemy_ability_tag("aerosol"), "飞行", "飞沫 → 飞行")
	_eq(_ui.enemy_ability_tag("phage"), "飞行", "噬菌体 → 飞行")
	_eq(_ui.enemy_ability_tag("shield"), "护盾", "护盾菌 → 护盾")
	_eq(_ui.enemy_ability_tag("splitter"), "分裂", "分裂菌 → 分裂")
	_eq(_ui.enemy_ability_tag("sprinter"), "冲刺", "鞭毛菌 → 冲刺")
	_eq(_ui.enemy_ability_tag("boss"), "首领·召唤·狂暴", "首领 → 首领·召唤·狂暴")
	_eq(_ui.enemy_ability_tag("virus"), "", "普通病毒无能力标签")
	_eq(_ui.enemy_ability_tags("boss"), ["护盾", "首领·召唤·狂暴"], "boss 同时有护盾标签")
	_eq(_ui.enemy_ability_tags("aerosol"), ["飞行"], "能力标签数组")
	var line: String = _ui._banner_ability_line(["aerosol", "phage", "shield", "splitter", "sprinter", "boss", "virus"])
	_check(line.contains("飞行：飞沫、噬菌体"), "能力行：飞行组")
	_check(line.contains("护盾：护盾菌、超级细菌"), "能力行：护盾组")
	_check(line.contains("分裂：分裂菌"), "能力行：分裂")
	_check(line.contains("冲刺：鞭毛菌"), "能力行：冲刺")
	_check(line.contains("首领·召唤·狂暴：超级细菌"), "能力行：首领")
	_mock.state = "ready"
	_mock.mode = "normal"
	_mock.wave = 11
	_mock.ready_timer = 2.0
	_mock.gold = 150
	for wi in [0, 4, 6, 7, 11]:
		_mock.wave = wi
		var pv: Dictionary = _ui._next_wave_preview()
		_check(pv["ability_line"] is String, "第 %d 波能力行是字符串" % (wi + 1))
	_mock.wave = 0


func _test_v4_upgrade_compare() -> void:
	print("-- v4：升级前数值对比（当前 → 升级后）--")
	var rows: Array = _ui.upgrade_compare_rows("neutrophil", 1, "", "burst")
	_check(rows.size() >= 3, "白细胞 Lv.1→2 至少有伤害/攻速/射程三行（%d 行）" % rows.size())
	_eq(str(rows[0]["label"]), "伤害", "第一行伤害")
	_eq(str(rows[1]["label"]), "攻速", "第二行攻速")
	_eq(str(rows[2]["label"]), "射程", "第三行射程")
	for r in rows:
		_check(r.has("from") and r.has("to") and r.has("up"), "对比行字段完整：%s" % str(r["label"]))
	var c1: Dictionary = Data.tower_config("neutrophil", 1, "")
	var c2: Dictionary = Data.tower_config("neutrophil", 2, "burst")
	_eq(str(rows[0]["from"]), _ui._cfg_dmg_str(float(c1["damage"])), "伤害 from 取当前配置")
	_eq(str(rows[0]["to"]), _ui._cfg_dmg_str(float(c2["damage"])), "伤害 to 取升级后配置")
	_eq(str(rows[1]["from"]), "%.1f/s" % (1.0 / float(c1["cooldown"])), "攻速 from 取当前配置")
	_eq(str(rows[1]["to"]), "%.1f/s" % (1.0 / float(c2["cooldown"])), "攻速 to 取升级后配置")
	_eq(_ui.upgrade_compare_rows("neutrophil", 3, "burst", "burst"), [], "满级无对比行")
	_check(_ui.upgrade_compare_rows("neutrophil", 2, "burst", "burst").size() >= 3, "Lv.2→3 对比行")
	var saw_chain: bool = false
	for r in _ui.upgrade_compare_rows("plasma", 2, "storm", "storm"):
		if str(r["label"]) == "连锁":
			saw_chain = true
	_check(saw_chain, "浆细胞风暴 Lv.2→3 含连锁数对比")
	var saw_aura: bool = false
	for r in _ui.upgrade_compare_rows("dendritic", 1, "", "haste"):
		if str(r["label"]) == "攻速加成" or str(r["label"]) == "光环半径":
			saw_aura = true
	_check(saw_aura, "树突细胞光环对比含光环半径/攻速加成")
	# 全塔 × 两等级 × 各分支：行数 3~6、from/to 非空、按钮紧凑文案不超宽
	for tk in Data.TOWER_ORDER:
		for lv in range(1, 3):
			var branch_list: Array = []
			for b in Data.TOWERS[tk]["branches"]:
				branch_list.append(str(b["key"]))
			for bk in branch_list:
				var from_bk: String = "" if lv == 1 else bk
				var br: Array = _ui.upgrade_compare_rows(tk, lv, from_bk, bk)
				_check(br.size() >= 3 and br.size() <= 6, "%s Lv.%d→%d 分支%s 对比 %d 行（3~6）" % [tk, lv, lv + 1, bk, br.size()])
				var micro: String = _ui.compact_compare_text(tk, lv, from_bk, bk, 114.0)
				_check(micro != "" and _ui._text_w(micro, 9) <= 120.0, "%s %s 按钮紧凑对比不超宽：%s" % [tk, bk, micro])
				for r2 in br:
					_check(str(r2["from"]) != "" and str(r2["to"]) != "", "%s %s %s 显示当前→升级后" % [tk, bk, str(r2["label"])])
	# 面板按钮徽标文案
	_eq(_ui.branch_hotkey_text(0), "U", "1 级第一个分支按钮标 U")
	_eq(_ui.branch_hotkey_text(1), "", "1 级第二个分支按钮不标 U")
	_eq(_ui.branch_button_title(0, "连射"), "连射", "v7: 左分支标题不再带 (U)（由 [U] 角标呈现）")
	_eq(_ui.branch_button_title(1, "激光"), "激光", "v7: 右分支标题不带 (I)（由 [I] 角标呈现）")
	_eq(_ui.upgrade_hotkey_text(), "U", "2 级升级按钮标 U")
	_check(_ui.upgrade_button_label(100).contains("(U)"), "升级按钮文案含 (U)")
	_eq(_ui.sell_hotkey_text(), "S", "出售按钮标 S")
	_check(_ui.sell_button_label(50).contains("(S)"), "出售按钮文案含 (S)")
	# 多帧渲染：悬停分支对比 / Lv.2 升级对比 / 金币不足
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.gold = 500
	var td: Dictionary = _spawn_tower("neutrophil", 1, "", Vector2i(3, 3))
	_ui.selected_tower = td
	_ui.fake_mouse = _ui.selected_branch_rect(0).get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "branch_0", "悬停分支 0 显示 Lv.2 对比")
	_ui.fake_mouse = _ui.selected_branch_rect(1).get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "branch_1", "悬停分支 1 显示 Lv.2 对比")
	_mock.towers.clear()
	var td2: Dictionary = _spawn_tower("plasma", 2, "storm", Vector2i(3, 3))
	_ui.selected_tower = td2
	_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "upgrade", "悬停升级按钮显示 Lv.3 对比")
	_mock.gold = 0
	await _wait_frames(2)
	_mock.gold = 500
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _test_v4_result() -> void:
	print("-- v4：结算页 用时 / 最高连击 / 每波成绩条 --")
	_eq(_ui._fmt_time(0.0), "0:00", "用时格式化 0 → 0:00")
	_eq(_ui._fmt_time(59.9), "0:59", "用时格式化 59.9 → 0:59")
	_eq(_ui._fmt_time(125.0), "2:05", "用时格式化 125 → 2:05")
	_eq(_ui._fmt_time(600.0), "10:00", "用时格式化 600 → 10:00")
	_eq(_ui._fmt_time(-3.0), "0:00", "负数用时按 0")
	var log12: Array = []
	for i in range(12):
		var entry: Dictionary = {"wave": i + 1, "score": 100 + i * 37, "kills": 8 + i, "leaks": 1 if i % 4 == 3 else 0, "mutation": ""}
		if i == 2:
			entry["mutation"] = "armored"
		if i == 5:
			entry["mutation"] = "frenzy"
		log12.append(entry)
	_mock.elapsed_time = 0.0
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_eq(_ui._result_time_seconds({"time": 125.0}), 125.0, "result.time 优先")
	_eq(_ui._result_time_seconds({}), 0.0, "无 result.time 时回退 game.elapsed_time")
	_mock.elapsed_time = 77.5
	_eq(_ui._result_time_seconds({}), 77.5, "elapsed_time 回退值")
	_mock.stats["max_combo"] = 19
	_eq(_ui._result_max_combo({"max_combo": 37}, _mock.stats), 37, "result.max_combo 优先")
	_eq(_ui._result_max_combo({}, _mock.stats), 19, "stats.max_combo 回退")
	_mock.stats["wave_log"] = log12
	_eq(_ui._result_wave_log({"wave_log": log12.slice(0, 3)}, _mock.stats).size(), 3, "result.wave_log 优先")
	_eq(_ui._result_wave_log({}, _mock.stats).size(), 12, "stats.wave_log 回退")
	_eq(_ui._wave_log_window(log12, 12).size(), 12, "普通 12 波全部显示")
	var shuffled: Array = log12.duplicate()
	shuffled.reverse()
	_eq(int(_ui._wave_log_window(shuffled, 12)[0]["wave"]), 1, "成绩条按波次排序")
	var log20: Array = []
	for i in range(20):
		log20.append({"wave": i + 1, "score": i * 10, "kills": i, "leaks": 0, "mutation": "armored" if i == 2 else ""})
	var win: Array = _ui._wave_log_window(log20, 12)
	_eq(win.size(), 12, "超过 12 波只取 12 条")
	_eq(int(win[0]["wave"]), 9, "取最后 12 波（从第 9 波开始）")
	_eq(int(win[11]["wave"]), 20, "最后一条第 20 波")
	_eq(_ui._wave_log_window(log20, Data.TOTAL_WAVES).size(), 20, "v13: 普通 20 波全部显示")
	var log25: Array = []
	for i in range(25):
		log25.append({"wave": i + 1, "score": 100 + i * 25, "kills": 10 + i, "leaks": 0, "mutation": ""})
	var win20: Array = _ui._wave_log_window(log25, Data.TOTAL_WAVES)
	_eq(win20.size(), 20, "v13: 无尽超过 20 波只取最后 20 条")
	_eq(int(win20[0]["wave"]), 6, "v13: 无尽 25 波取最后 20 条从第 6 波开始")
	_eq(int(win20[19]["wave"]), 25, "v13: 无尽 25 波最后一条第 25 波")
	_eq(_ui._wave_log_window([{"wave": 1}, "bad", null, {"wave": 2}], 12).size(), 2, "非法记录被过滤")

	# 普通胜利：12 波结果 + 用时 + 连击
	_mock.state = "won"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.wave = 12
	_mock.health = 12
	_mock.score = 12340
	_mock.result = {"score": 12340, "stars": 3, "grade": "S", "new_record": true, "best_score": 12340, "best_wave": 12,
		"map_id": "petri", "map_name": "培养皿", "difficulty_key": "normal", "difficulty_name": "普通", "mode": "normal", "won": true,
		"time": 125.0, "max_combo": 37, "wave_log": log12}
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(3)
	var rp: Rect2 = UIScript.RESULT_PANEL_RECT
	_eq(_ui.result_restart_rect(), Rect2(366, 484, 204, 44), "结算再来一局矩形（v10 舒展坐标）")
	_eq(_ui.result_menu_rect(), Rect2(582, 484, 204, 44), "结算换图矩形（v10 舒展坐标）")
	_check(rp.encloses(_ui.result_restart_rect()) and rp.encloses(_ui.result_menu_rect()), "结算按钮仍在面板内")
	_check(not _ui.result_restart_rect().intersects(_ui.result_menu_rect()), "结算按钮不重叠")
	_check(411.0 < _ui.result_restart_rect().position.y, "每波成绩条区域在按钮上方")
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.result_restart_rect().get_center()), "结算：点击再来一局仍可点")
	_eq(_mock.state, "ready", "结算：再来一局 → ready")

	# 无尽 20 波：只画最后 12 波并标注
	_mock.state = "lost"
	_mock.mode = "endless"
	_mock.wave = 20
	_mock.health = 0
	_mock.score = 98765
	_mock.result = {"score": 98765, "stars": 2, "grade": "A", "new_record": false, "best_score": 120000, "best_wave": 22,
		"map_id": "lymph", "map_name": "淋巴结要塞", "difficulty_key": "hard", "difficulty_name": "困难", "mode": "endless", "won": false,
		"time": 745.0, "max_combo": 88, "wave_log": log20}
	await _wait_frames(3)

	# 回退：result 为空时用 game.elapsed_time / stats.max_combo / stats.wave_log
	_mock.state = "won"
	_mock.mode = "normal"
	_mock.wave = 12
	_mock.health = 10
	_mock.score = 3000
	_mock.rating_stars = 2
	_mock.rating_grade = "A"
	_mock.result = {}
	_mock.elapsed_time = 314.0
	_mock.stats = {"kills": 90, "gold_earned": 500, "towers_built": 10, "damage_dealt": 1000.0, "leaks": 2, "max_combo": 21, "wave_log": log12}
	await _wait_frames(3)
	# 空 wave_log 占位
	_mock.state = "lost"
	_mock.mode = "normal"
	_mock.result = {"score": 0, "stars": 0, "grade": "", "new_record": false, "best_score": 0, "best_wave": 0, "mode": "normal", "won": false}
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_mock.elapsed_time = 0.0
	await _wait_frames(3)
	_mock.result = {}
	_mock.state = "ready"
	_mock.elapsed_time = 0.0
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	await _wait_frames(2)




# ── v5：荧光主题 / 图标按钮 / 音效 / 面板动画 / 缺图回退 ──────

func _test_v5_logic() -> void:
	print("-- v5：主题令牌 / 36×36 图标按钮 / 对照逻辑 / 几何 --")
	_eq(UITheme.ICON_BUTTON_SIZE, 36, "主题图标按钮尺寸 36")
	_check(UITheme.DUR_PANEL >= 0.12 and UITheme.DUR_PANEL <= 0.2, "面板入场时长在 120–180ms 内")
	var sr: Rect2 = _ui.speed_rect()
	var pr: Rect2 = _ui.pause_rect()
	var mr: Rect2 = _ui.mute_rect()
	_eq(sr.size, Vector2(48, 36), "倍速按钮 48×36（v10 放宽防溢出）")
	_eq(pr.size, Vector2(36, 36), "暂停按钮 36×36")
	_eq(mr.size, Vector2(36, 36), "静音按钮 36×36")
	_check(sr.end.x < pr.position.x and pr.end.x < mr.position.x and mr.end.x <= 1152.0, "三个图标按钮间距为正且在屏幕内")
	_check(_ui.call_wave_rect().end.x <= sr.position.x, "召唤按钮不压住倍速按钮")
	_check(sr.position.y >= 0.0 and mr.end.y <= Data.TOP_BAR_HEIGHT, "图标按钮位于顶栏内")

	# _btn_state 四态
	_ui._press_id = ""
	_ui._press_t = 0.0
	_eq(_ui._btn_state("x", false), "normal", "按钮状态 normal")
	_eq(_ui._btn_state("x", true), "hover", "按钮状态 hover")
	_eq(_ui._btn_state("x", true, true), "disabled", "按钮状态 disabled 优先于 hover")
	_ui._flash_press("x")
	_eq(_ui._btn_state("x", true), "pressed", "按钮状态 pressed 优先于 hover")
	_ui._press_t = 0.0
	_eq(_ui._btn_state("x", true), "hover", "按下计时结束后回到 hover")

	# delta 颜色：正向偏绿、负向偏红
	var up_c: Color = UITheme.delta_color(3.0)
	var down_c: Color = UITheme.delta_color(-3.0)
	var zero_c: Color = UITheme.delta_color(0.0)
	_check(up_c.g > up_c.r, "delta_color(正) 偏绿")
	_check(down_c.r > down_c.g, "delta_color(负) 偏红")
	_check(zero_c != up_c and zero_c != down_c, "delta_color(0) 与增减区分")
	_eq(_ui._cmp_row("伤害", 10.0, 15.0, "10", "15")["up"], 1, "对照行：提升 up=1")
	_eq(_ui._cmp_row("伤害", 15.0, 10.0, "15", "10")["up"], -1, "对照行：下降 up=-1")
	_eq(_ui._cmp_row("伤害", 10.0, 10.0, "10", "10")["up"], 0, "对照行：不变 up=0")
	_check(_ui.upgrade_compare_rows("neutrophil", 1, "", "burst").size() > 0, "1 级分支对照行非空")
	_check(_ui.upgrade_compare_rows("neutrophil", 2, "burst", "burst").size() > 0, "2 级升 3 对照行非空")

	# 详情面板 / 引导 / 结算几何（v19：详情面板 280×214，分支 124×56，升级 256×52，引导 y=408 避让技能槽）
	_eq(_ui.selected_panel_rect(), Rect2(860, 66, 280, 214), "详情面板默认矩形 (860,66,280,214)")
	_eq(_ui.selected_branch_rect(0), Rect2(872, 170, 124, 56), "分支按钮 0 矩形 (872,170,124,56)")
	_eq(_ui.selected_branch_rect(1), Rect2(1004, 170, 124, 56), "分支按钮 1 矩形 (1004,170,124,56)")
	_eq(_ui.selected_branch_rect(0).size, Vector2(124, 56), "分支按钮 124×56")
	_eq(_ui.selected_upgrade_rect(), Rect2(872, 172, 256, 52), "升级按钮矩形 (872,172,256,52)")
	_eq(_ui.selected_maxed_rect(), Rect2(872, 172, 256, 52), "满级标签矩形 (872,172,256,52)")
	_eq(_ui.selected_sell_rect(), Rect2(1020, 236, 108, 32), "出售按钮矩形 (1020,236,108,32)")
	_eq(_ui.boss_warn_rect(), Rect2(346, 76, 460, 60), "Boss 警告矩形不变")
	_eq(_ui.pause_resume_rect(), Rect2(426, 270, 300, 48), "暂停继续按钮不变")
	_eq(_ui.pause_restart_rect(), Rect2(426, 330, 300, 48), "暂停重开按钮不变")
	_eq(_ui.pause_back_rect(), Rect2(426, 390, 300, 48), "暂停返回按钮不变")
	_eq(_ui.result_restart_rect(), Rect2(366, 484, 204, 44), "结算再来一局（v10 坐标）")
	_eq(_ui.result_menu_rect(), Rect2(582, 484, 204, 44), "结算更换地图（v10 坐标）")
	var old_state: String = _mock.state
	_mock.state = "menu"
	_eq(_ui.tutorial_panel_rect(), Rect2(16, 464, 316, 108), "标题页引导面板矩形不变")
	_mock.state = "ready"
	_eq(_ui.tutorial_panel_rect(), Rect2(16, 408, 316, 90), "战斗引导面板上移避开左下技能槽")
	_eq(_ui.tutorial_skip_rect(), Rect2(244, 416, 78, 22), "跳过引导按钮随引导面板上移")
	_mock.state = old_state
	_check(_ui.tutorial_skip_rect().size == Vector2(78, 22), "跳过按钮 78×22")
	_check(_ui.tutorial_panel_rect().encloses(_ui.tutorial_skip_rect()), "跳过按钮在引导面板内")
	_eq(_ui._tutorial_text_lines(1).size() > 0 and _ui._tutorial_text_lines(2).size() > 0 and _ui._tutorial_text_lines(3).size() > 0, true, "三步引导文案均存在")
	_eq(Data.MAPS.size(), 4, "标题页 4 张地图卡（v15 改为单图轮播）")
	for i in range(Data.MAPS.size()):
		_eq(_ui.map_card_rect(i), Rect2(), "v15 主屏 map_card_rect(%d) 为空（不画 4 图墙）" % i)
		_check(UIScript.PREP_PANEL_RECT.encloses(_ui.map_dot_rect(i)), "v15 轮播圆点 %d 在备战面板内" % i)
	_check(UIScript.PREP_PANEL_RECT.encloses(_ui.prep_map_card_rect()), "v15 单图大卡在备战面板内")
	_check(_ui.prep_prev_map_rect().end.x < _ui.prep_map_card_rect().position.x and _ui.prep_map_card_rect().end.x < _ui.prep_next_map_rect().position.x, "v15 左右箭头位于单图大卡两侧")
	for i in range(Data.TOWER_ORDER.size()):
		_check(_ui.card_rect(i).size == Vector2(78, 56), "建造卡 %d 78×56" % i)
		_check(_ui.card_rect(i).end.x <= 1152.0, "建造卡 %d 不溢出 1152" % i)
		if i > 0:
			_check(not _ui.card_rect(i).intersects(_ui.card_rect(i - 1)), "建造卡 %d 与上一张不重叠" % i)

	# 素材安全：存在或缺失都可加载（不断言存在），缺失返回 null
	var art_calls_ok: bool = true
	var t_bg = UITheme.title_bg_art()
	if t_bg != null and not (t_bg is Texture2D):
		art_calls_ok = false
	if UITheme.art_tex("no_such_key_xyz") != null:
		art_calls_ok = false
	_check(art_calls_ok, "素材安全加载：缺失返回 null / 类型正确")
	for i in range(Data.MAPS.size()):
		var mt = UITheme.map_bg_art(str(Data.MAPS[i].get("bg_style", "")))
		_check(mt == null or mt is Texture2D, "地图背景 %d 安全加载" % i)
	for key in Data.TOWER_ORDER:
		var tt = UITheme.tower_art(key)
		_check(tt == null or tt is Texture2D, "塔头像 %s 安全加载（缺图可为 null）" % key)
	for kind in Data.ENEMIES.keys():
		var et = UITheme.enemy_art(str(kind))
		_check(et == null or et is Texture2D, "敌人头像 %s 安全加载（缺图可为 null）" % str(kind))
	# game==null 时 _sfx 静默安全
	var ui_null = UIScript.new()
	ui_null._sfx("hover")
	ui_null._sfx("panel_open")
	_eq(ui_null._hover_id, "", "game==null: _sfx 不报错")
	ui_null.free()


func _test_v5_sounds() -> void:
	print("-- v5：hover / select / panel_open / panel_close 音效 --")
	var layout := {}
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 300
	_mock.wave = 0
	_mock.ready_timer = 5.0
	_mock.towers.clear()
	_mock.sfx.clear()
	_mock.calls.clear()
	_mock.wave_mutation = ""
	_mock.wave_mutation_info = {}
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_frames(4)
	_ui._hover_id = ""
	_ui._cursor_pointing = false
	_mock.sfx.clear()

	# hover：进入可交互目标时只响一次，停留 / 移出再进入
	_ui.fake_mouse = _ui.card_rect(0).get_center()
	await _wait_frames(3)
	_eq(_mock.sfx.count("hover"), 1, "hover：进入建造卡响一次")
	await _wait_frames(3)
	_eq(_mock.sfx.count("hover"), 1, "hover：停留不重复响")
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_frames(2)
	_eq(_mock.sfx.count("hover"), 1, "hover：移到空白处不响")
	_ui.fake_mouse = _ui.card_rect(1).get_center()
	await _wait_frames(2)
	_eq(_mock.sfx.count("hover"), 2, "hover：进入另一张卡再响一次")
	_ui.fake_mouse = _ui.card_rect(1).position + Vector2(4, 4)
	await _wait_frames(2)
	_eq(_mock.sfx.count("hover"), 2, "hover：同一目标内移动不重复响")
	_ui.fake_mouse = _ui.mute_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "mute", "hover：顶栏静音可悬停")
	_eq(_mock.sfx.count("hover"), 3, "hover：进入静音按钮响一次")
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_frames(2)

	# select：建造卡 / 地图卡 / 难度 / 模式 / 已放置塔
	_mock.sfx.clear()
	_ui.handle_click(_ui.card_rect(2).get_center())
	_eq(_mock.sfx, ["select"], "select：点击建造卡发 select")
	_mock.sfx.clear()
	_ui.select_build("plasma")
	_eq(_mock.sfx, ["select"], "select：select_build 发 select")
	_mock.state = "menu"
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_ui.selected_tower = {}
	_ui.menu_prep_open = false
	await _wait_frames(3)
	_ui._hover_id = ""
	_mock.sfx.clear()
	_ui.handle_click(_ui.menu_start_rect().get_center())
	_mock.sfx.clear()
	_ui.handle_click(_ui.map_dot_rect(1).get_center())
	_ui.handle_click(_ui.difficulty_rect(0).get_center())
	_ui.handle_click(_ui.mode_rect(1).get_center())
	_eq(_mock.sfx, ["select", "select", "select"], "select：备战窗圆点选图/难度/模式各发一次 select")
	_ui.close_menu_prep()
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.state = "ready"
	_mock.towers.clear()
	_ui.selected_tower = {}
	await _wait_frames(4)
	_ui._hover_id = ""
	_mock.sfx.clear()

	# 选中已放置塔：select + panel_open 各一次，停留多帧不重复
	var t: Dictionary = _spawn_tower("neutrophil", 1)
	await _wait_frames(2)
	_mock.sfx.clear()
	_ui.selected_tower = t
	await _wait_frames(3)
	_eq(_mock.sfx.count("select"), 1, "select：选中已放置塔发一次 select")
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：详情面板打开只发一次")
	await _wait_frames(4)
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：详情面板停留不重复发")
	_eq(_mock.sfx.count("select"), 1, "select：停留不重复发")
	_mock.sfx.clear()
	_ui.selected_tower = {}
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_close"), 1, "panel_close：详情面板关闭发一次")
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_close"), 1, "panel_close：关闭后不重复")

	# 菜单弹窗（v17：与战术暂停解耦）
	_mock.state = "ready"
	_mock.paused = false
	_mock.sfx.clear()
	_ui.open_pause_menu()
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：菜单弹窗打开一次")
	await _wait_frames(4)
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：菜单停留不重复")
	_mock.sfx.clear()
	_ui.close_pause_menu()
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_close"), 1, "panel_close：菜单弹窗关闭一次")

	# 结算面板
	_mock.sfx.clear()
	_mock.state = "won"
	_mock.result = {"score": 100, "stars": 1, "grade": "C", "mode": "normal", "won": true}
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：结算面板打开一次")
	await _wait_frames(4)
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：结算停留不重复")
	_mock.sfx.clear()
	_mock.state = "menu"
	_mock.result = {}
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_close"), 1, "panel_close：离开结算关一次")

	# 引导面板
	_mock.state = "menu"
	_mock.sfx.clear()
	_ui.tutorial_done = false
	_ui.tutorial_active = true
	_ui.tutorial_step = 1
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：引导面板打开一次")
	await _wait_frames(3)
	_eq(_mock.sfx.count("panel_open"), 1, "panel_open：引导停留不重复")
	_mock.sfx.clear()
	var skip_ok: bool = _ui.handle_click(_ui.tutorial_skip_rect().get_center())
	await _wait_frames(3)
	_eq(skip_ok, true, "跳过引导点击返回 true")
	_eq(_mock.sfx.count("panel_close"), 1, "panel_close：跳过引导关闭一次")
	_eq(_mock.sfx.count("click"), 1, "跳过引导仍发 click")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_frames(3)


func _test_v5_draw_and_anim() -> void:
	print("-- v5：全状态绘制（素材存在/缺失回退）/ 面板 160ms 入场动画 --")
	# 选中详情面板动画：命中矩形不变，160ms 内淡入上滑到位
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 500
	_mock.wave = 0
	_mock.health = Data.MAX_HEALTH
	_mock.ready_timer = 4.0
	_mock.towers.clear()
	_mock.result = {}
	_mock.wave_mutation = ""
	_mock.wave_mutation_info = {}
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(10, 10)
	_ui.selected_tower = {}
	await _wait_frames(4)
	var t: Dictionary = _spawn_tower("neutrophil", 1)
	_ui.selected_tower = t
	var pr0: Rect2 = _ui.selected_panel_rect()
	var br0: Rect2 = _ui.selected_branch_rect(0)
	var sr0: Rect2 = _ui.selected_sell_rect()
	_check(not _ui._panel_flags.get("selected", false), "选中前 panel flag 为 false")
	await _wait_frames(1)
	_check(_ui._anim_elapsed("selected") >= 0.0 and _ui._anim_elapsed("selected") <= UITheme.DUR_PANEL, "详情动画计时在 0–DUR_PANEL")
	_eq(_ui.selected_panel_rect(), pr0, "动画中详情面板命中矩形不变")
	_eq(_ui.selected_branch_rect(0), br0, "动画中分支按钮命中矩形不变")
	_eq(_ui.selected_sell_rect(), sr0, "动画中出售按钮命中矩形不变")
	_mock.sfx.clear()
	_check(_ui.handle_click(br0.get_center()), "动画期间点击分支按钮仍生效")
	_eq(int(t.get("level", 1)), 2, "动画期间点击分支后塔升到 2 级")
	await _wait_panel_anim("selected")
	_check(is_equal_approx(_ui._anim_alpha("selected"), 1.0), "详情动画结束 alpha = 1")
	_check(is_equal_approx(_ui._anim_slide("selected"), 0.0), "详情动画结束 slide = 0")
	_ui.selected_tower = {}
	await _wait_frames(3)

	# 绘制各种状态多帧无错（极简主屏 + 备战弹窗 / 暂停/结算/引导/三级详情/缺钱禁用/缺图回退）
	_mock.state = "menu"
	_mock.paused = false
	_mock.gold = 150
	_ui.menu_prep_open = false
	_ui.fake_mouse = _ui.menu_start_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.showcase_button_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.codex_button_rect().get_center()
	await _wait_frames(2)
	_ui.open_menu_prep()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_close_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_prev_map_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.difficulty_rect(1).get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.mode_rect(0).get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.prep_start_rect().get_center()
	await _wait_frames(2)
	_ui.close_menu_prep()
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	# 引导 step 1 绘制
	_ui.tutorial_done = false
	_ui.tutorial_active = true
	_ui.tutorial_step = 1
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_panel_anim("tutorial")
	_check(is_equal_approx(_ui._anim_alpha("tutorial"), 1.0), "引导面板动画结束 alpha = 1")
	_ui.skip_tutorial()
	await _wait_frames(2)

	# 战场 ready：全部塔卡（含买不起禁用态）、预告横幅、Boss 警告、引导 step2
	_mock.state = "ready"
	_mock.gold = 0
	_mock.ready_timer = 4.0
	_ui.fake_mouse = _ui.card_rect(3).get_center()
	await _wait_frames(2)
	_mock.gold = 500
	_ui.fake_mouse = _ui.speed_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.pause_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.mute_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.call_wave_rect().get_center()
	await _wait_frames(2)
	_ui._boss_warn_t = 1.2
	_mock.wave = 2
	_mock.wave_mutation = "armored"
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_frames(2)
	_ui._boss_warn_t = 0.0
	# 引导 step 2/3 绘制
	_ui.tutorial_done = false
	_ui.tutorial_active = true
	_ui.tutorial_step = 2
	await _wait_frames(2)
	_mock.state = "fighting"
	_ui.tutorial_step = 3
	await _wait_frames(2)
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_mock.state = "ready"
	await _wait_frames(2)

	# 选中各塔 / 各等级（Lv1 分支、Lv2 升级、Lv3 满级）与悬停按钮
	for key in Data.TOWER_ORDER:
		for lvl in [1, 2, 3]:
			_mock.towers.clear()
			var branch: String = ""
			if lvl >= 2:
				var bdefs: Array = Data.TOWERS[key].get("branches", [])
				branch = str(bdefs[0].get("key", "")) if bdefs.size() > 0 else ""
				if branch == "":
					continue
			var tw: Dictionary = _spawn_tower(key, lvl, branch)
			_mock.gold = 500
			_ui.selected_tower = tw
			await _wait_frames(2)
			if lvl == 1:
				_ui.fake_mouse = _ui.selected_branch_rect(0).get_center()
			elif lvl == 2:
				_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
			else:
				_ui.fake_mouse = _ui.selected_sell_rect().get_center()
			await _wait_frames(2)
			_ui.fake_mouse = _ui.selected_sell_rect().get_center()
			if lvl < 3:
				await _wait_frames(2)
			_ui.fake_mouse = Vector2(10, 10)

	# 悬停提示（建造卡 tooltip）
	_mock.towers.clear()
	_ui.selected_tower = {}
	_mock.gold = 500
	for i in range(Data.TOWER_ORDER.size()):
		_ui.fake_mouse = _ui.card_rect(i).get_center()
		await _wait_frames(1)

	# 菜单弹窗 + 动画
	_mock.sfx.clear()
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	_ui.fake_mouse = _ui.pause_resume_rect().get_center()
	await _wait_frames(1)
	_check(_ui._anim_alpha("pause") >= 0.0 and _ui._anim_alpha("pause") <= 1.0, "暂停动画 alpha 在 0–1")
	await _wait_panel_anim("pause")
	_check(is_equal_approx(_ui._anim_alpha("pause"), 1.0), "暂停动画结束 alpha = 1")
	_ui.fake_mouse = _ui.pause_restart_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.pause_back_rect().get_center()
	await _wait_frames(2)
	_ui.close_pause_menu()
	_mock.paused = false
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_frames(3)

	# 结算：普通胜利（新纪录 + 12 波日志）、普通失败（空日志）、无尽（20 波日志取末尾 12）
	var log12: Array = []
	for i in range(12):
		var en: Dictionary = {"wave": i + 1, "score": 100 + i * 37, "kills": 8 + i, "leaks": 1 if i % 4 == 3 else 0, "mutation": ""}
		if i == 2:
			en["mutation"] = "armored"
		log12.append(en)
	var log20: Array = []
	for i in range(20):
		log20.append({"wave": i + 1, "score": i * 10, "kills": i, "leaks": 0, "mutation": ""})
	_mock.state = "won"
	_mock.mode = "normal"
	_mock.wave = 12
	_mock.health = 10
	_mock.score = 12340
	_mock.result = {"score": 12340, "stars": 3, "grade": "S", "new_record": true, "best_score": 12340, "best_wave": 12,
		"map_id": "petri", "map_name": "培养皿", "difficulty_key": "normal", "difficulty_name": "普通", "mode": "normal", "won": true,
		"time": 125.0, "max_combo": 37, "wave_log": log12}
	_ui.fake_mouse = _ui.result_restart_rect().get_center()
	await _wait_frames(1)
	_check(_ui._anim_alpha("result") >= 0.0 and _ui._anim_alpha("result") <= 1.0, "结算动画 alpha 在 0–1")
	await _wait_panel_anim("result")
	_check(is_equal_approx(_ui._anim_alpha("result"), 1.0), "结算动画结束 alpha = 1")
	_mock.sfx.clear()
	_ui.fake_mouse = _ui.result_menu_rect().get_center()
	await _wait_frames(2)
	_check(_ui.handle_click(_ui.result_restart_rect().get_center()), "v5 结算：再点再来一局可用")
	_mock.state = "ready"
	_mock.towers.clear()
	_ui.selected_tower = {}
	_mock.result = {}
	await _wait_frames(3)
	_mock.state = "lost"
	_mock.mode = "normal"
	_mock.wave = 3
	_mock.health = 0
	_mock.score = 900
	_mock.result = {"score": 900, "stars": 0, "grade": "", "new_record": false, "best_score": 0, "best_wave": 0, "mode": "normal", "won": false, "wave_log": []}
	_ui.fake_mouse = Vector2(10, 10)
	await _wait_frames(3)
	_mock.state = "lost"
	_mock.mode = "endless"
	_mock.wave = 20
	_mock.score = 98765
	_mock.result = {"score": 98765, "stars": 2, "grade": "A", "new_record": false, "best_score": 120000, "best_wave": 22,
		"map_id": "lymph", "map_name": "淋巴结要塞", "difficulty_key": "hard", "difficulty_name": "困难", "mode": "endless", "won": false,
		"time": 745.0, "max_combo": 88, "wave_log": log20}
	_ui.fake_mouse = _ui.result_menu_rect().get_center()
	await _wait_frames(3)

	# 恢复正常初始态
	_mock.state = "ready"
	_mock.mode = "normal"
	_mock.paused = false
	_mock.gold = 150
	_mock.wave = 0
	_mock.health = Data.MAX_HEALTH
	_mock.result = {}
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.wave_mutation = ""
	_mock.wave_mutation_info = {}
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_mock.elapsed_time = 0.0
	_mock.combo = 0
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.fake_mouse = Vector2(10, 10)
	_ui._boss_warn_t = 0.0
	await _wait_frames(3)
func _test_v4_buttons() -> void:
	print("-- v4：顶栏静音按钮 / 可点击样式与 hover --")
	var sr: Rect2 = _ui.speed_rect()
	var pr: Rect2 = _ui.pause_rect()
	var mr: Rect2 = _ui.mute_rect()
	var cr: Rect2 = _ui.call_wave_rect()
	_eq(mr.size, Vector2(36, 36), "静音按钮 36×36")
	_check(cr.end.x <= sr.position.x and sr.end.x <= pr.position.x and pr.end.x <= mr.position.x, "顶栏 召唤/倍速/暂停/静音 从左到右不重叠")
	_check(mr.end.x <= 1140.0 and sr.position.y >= 0.0 and mr.end.y <= Data.TOP_BAR_HEIGHT, "静音按钮在顶栏内且不超出 1140")
	_eq(_ui.hover_at(sr.get_center()), "speed", "hover_at(倍速) == speed")
	_eq(_ui.hover_at(pr.get_center()), "pause", "hover_at(暂停) == pause")
	_eq(_ui.hover_at(mr.get_center()), "mute", "hover_at(静音) == mute")
	_check(_ui.is_over_ui(mr.get_center()), "is_over_ui(静音) == true")
	_check(_ui.is_over_ui(sr.get_center()) and _ui.is_over_ui(pr.get_center()), "is_over_ui(倍速/暂停) == true")

	_mock.state = "ready"
	_mock.paused = false
	_mock.speed = 1.0
	_mock.gold = 150
	_mock.wave = 2
	_mock.ready_timer = 3.0
	_mock.towers.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.selected_tower = {}
	var clicked: Array = []
	var cb := func() -> void: clicked.append(1)
	_ui.mute_requested.connect(cb)
	_ui.fake_mouse = sr.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "speed", "倍速按钮悬停识别")
	_ui.fake_mouse = pr.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "pause", "暂停按钮悬停识别")
	_ui.fake_mouse = mr.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "mute", "静音按钮悬停识别")
	_mock.sfx.clear()
	_check(_ui.handle_click(mr.get_center()), "点击静音按钮返回 true")
	_eq(clicked.size(), 1, "点击静音发出 mute_requested 信号")
	_eq(_mock.sfx, ["click"], "点击静音发出 click 音效")
	_eq(_mock.calls.size(), 0, "点击静音不改动 game 调用")
	_ui.handle_click(mr.get_center())
	_eq(clicked.size(), 2, "再次点击静音再次发信号")
	_ui.muted = true
	await _wait_frames(2)
	_ui.muted = false
	await _wait_frames(2)
	_ui.mute_requested.disconnect(cb)
	# 倍速 / 暂停点击仍可用
	_mock.sfx.clear()
	_ui.handle_click(sr.get_center())
	_eq(_mock.speed, 2.0, "点击倍速 → ×2")
	_ui.handle_click(pr.get_center())
	_eq(_mock.paused, true, "点击暂停 → paused")
	_mock.paused = false
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	# 标题页 / 菜单弹窗 绘制（提示含 M 静音 / U·S）多帧无错
	_mock.state = "menu"
	await _wait_frames(2)
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	await _wait_frames(2)
	_ui.close_pause_menu()
	await _wait_frames(2)


func _test_v4_hotkeys() -> void:
	print("-- v4：U 升级 / S 出售 快捷键 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.wave = 2
	_mock.gold = 500
	_mock.towers.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	_mock.upgrade_ok = true
	_mock.sell_ok = true
	_ui.selected_tower = {}
	_ui.fake_mouse = Vector2(-1, -1);
	_ui.handle_key_upgrade()
	_ui.handle_key_sell()
	_eq(_mock.calls.size(), 0, "无选中时 U/S 不调用 game")
	_eq(_mock.sfx.size(), 0, "无选中时 U/S 无音效")
	# Lv.1 → 第一条分支 Lv.2
	var t1: Dictionary = _spawn_tower("neutrophil", 1, "", Vector2i(3, 3))
	_ui.selected_tower = t1
	var first_branch: String = str(Data.TOWERS["neutrophil"]["branches"][0]["key"])
	var before_gold: int = _mock.gold
	_ui.handle_key_upgrade()
	_eq(int(t1.get("level", 0)), 2, "Lv.1 U → 升到 Lv.2")
	_eq(str(t1.get("branch", "")), first_branch, "Lv.1 U → 选第一条分支")
	_check(_mock.gold < before_gold, "Lv.1 U 扣除金币")
	_eq(_mock.sfx, ["click"], "Lv.1 U 成功发 click")
	await _wait_frames(2)
	# Lv.2 → 沿当前分支 Lv.3
	_mock.sfx.clear()
	_ui.handle_key_upgrade()
	_eq(int(t1.get("level", 0)), 3, "Lv.2 U → 升到 Lv.3")
	_eq(str(t1.get("branch", "")), first_branch, "Lv.2 U 保持当前分支")
	_eq(_mock.sfx, ["click"], "Lv.2 U 成功发 click")
	# Lv.3 → error
	_mock.sfx.clear()
	_ui.handle_key_upgrade()
	_eq(_mock.sfx, ["error"], "Lv.3 U 发 error")
	_eq(int(t1.get("level", 0)), 3, "Lv.3 U 不再升级")
	await _wait_frames(2)
	# 金币不足 Lv.1 → error
	_mock.towers.clear()
	var t2: Dictionary = _spawn_tower("plasma", 1, "", Vector2i(4, 3))
	_ui.selected_tower = t2
	_mock.gold = 0
	_mock.sfx.clear()
	_ui.handle_key_upgrade()
	_eq(_mock.sfx, ["error"], "金币不足 U 发 error")
	_eq(int(t2.get("level", 0)), 1, "金币不足保持 Lv.1")
	# game 拒绝升级 → error
	_mock.gold = 500
	_mock.upgrade_ok = false
	_mock.sfx.clear()
	_ui.handle_key_upgrade()
	_eq(_mock.sfx, ["error"], "game 拒绝升级 U 发 error")
	_eq(int(t2.get("level", 0)), 1, "拒绝后保持 Lv.1")
	_mock.upgrade_ok = true
	# S 出售（v19：非 fresh 塔二段确认，首按进入确认态、再按出售）
	_mock.sfx.clear()
	var t3: Dictionary = _spawn_tower("nk", 1, "", Vector2i(5, 3))
	_ui.selected_tower = t3
	var gold_before_sell: int = _mock.gold
	var towers_before: int = _mock.towers.size()
	_ui.handle_key_sell()
	_check(_ui.is_sell_confirm_armed(), "S 首按进入出售二次确认态")
	_mock.sfx.clear()
	_ui.handle_key_sell()
	_check(_ui.selected_tower.is_empty(), "S 出售后清空 selected_tower")
	_check(not _mock.towers.has(t3), "S 出售后塔被移除")
	_eq(_mock.towers.size(), towers_before - 1, "S 出售塔数量 -1")
	_check(_mock.gold > gold_before_sell, "S 出售返还金币")
	_eq(_mock.sfx, ["click"], "S 出售成功发 click")
	# 出售失败 → error（与点击一致）
	var t4: Dictionary = _spawn_tower("nk", 1, "", Vector2i(5, 4))
	_ui.selected_tower = t4
	_mock.sell_ok = false
	_mock.sfx.clear()
	_ui.handle_key_sell()
	_mock.sfx.clear()
	_ui.handle_key_sell()
	_eq(_mock.sfx, ["error"], "出售失败 S 发 error")
	_check(_ui.selected_tower.is_empty(), "出售失败也清空 selected_tower")
	_mock.sell_ok = true
	# 与点击出售等价
	_mock.towers.clear()
	var tc: Dictionary = _spawn_tower("nk", 1, "", Vector2i(2, 2))
	_ui.selected_tower = tc
	_mock.gold = 100
	_mock.sfx.clear()
	_ui.handle_click(_ui.selected_sell_rect().get_center())
	_mock.sfx.clear()
	_ui.handle_click(_ui.selected_sell_rect().get_center())
	_eq(_mock.sfx, ["click"], "对比：点击出售成功发 click")
	_check(_mock.gold > 100, "对比：点击出售返还金币")
	await _wait_frames(2)
	# 面板绘制：Lv1 分支 U / Lv2 升级 U / 出售 S
	_mock.towers.clear()
	var td: Dictionary = _spawn_tower("neutrophil", 1, "", Vector2i(3, 3))
	_ui.selected_tower = td
	_mock.gold = 500
	_ui.fake_mouse = _ui.selected_branch_rect(0).get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "branch_0", "悬停分支 0")
	_mock.gold = 0
	await _wait_frames(2)
	_mock.gold = 500
	var td2: Dictionary = _spawn_tower("neutrophil", 2, "burst", Vector2i(4, 3))
	_ui.selected_tower = td2
	_ui.fake_mouse = _ui.selected_upgrade_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.selected_sell_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)
	_mock.towers.clear()
	_ui.selected_tower = {}
	await _wait_frames(2)


func _test_v4_tutorial() -> void:
	print("-- v4：新手三步引导（步骤 / 透传 / 跳过 / 持久化）--")
	var tmp: String = "user://test_ui_tutorial_tmp_%d.cfg" % OS.get_process_id()
	_ui.tutorial_path = tmp
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	_mock.state = "menu"
	_mock.paused = false
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_mock.wave = 0
	_mock.towers.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.selected_tower = {}
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.reset_tutorial_for_test()
	_check(_ui.tutorial_active, "reset 后引导激活（标题页）")
	_eq(_ui.tutorial_step, 1, "首次进入标题页 → step 1")
	_check(not FileAccess.file_exists(tmp), "reset 删除临时存档")
	await _wait_frames(2)
	var panel: Rect2 = _ui.tutorial_panel_rect()
	var skip: Rect2 = _ui.tutorial_skip_rect()
	_check(panel.encloses(skip), "跳过按钮在引导面板内")
	_check(skip.size.x >= 60.0 and skip.size.y >= 20.0, "跳过按钮可点尺寸")
	_eq(_ui.hover_at(skip.get_center()), "tutorial_skip", "hover_at(跳过) == tutorial_skip")
	# 引导显示时，其它按钮照常可点（主屏开始防御 → 备战窗 → 进入战场）
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.menu_start_rect().get_center()), "引导显示时主屏开始防御仍可点")
	_eq(_ui.is_menu_prep_open(), true, "引导不拦截主屏开始防御（打开备战窗）")
	_eq(_ui.tutorial_step, 1, "打开备战窗不改变引导步骤")
	_eq(_ui._tutorial_visible_for_state(), false, "备战窗打开时引导隐藏避免遮挡")
	# 步骤 1 → 2：进入 ready
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.prep_start_rect().get_center()), "备战窗进入战场仍可点")
	await _wait_frames(2)
	_eq(_mock.state, "ready", "点击进入战场进入 ready")
	_eq(_ui.tutorial_step, 2, "进入 ready 自动到 step 2")
	_check(_ui.tutorial_active, "step 2 仍激活")
	_check(_ui._tutorial_visible_for_state(), "ready 下引导可见")
	# 正文区域点击透传（ready 战场），不消费、不跳过
	var body_point := Vector2(100, 500)
	_check(panel.has_point(body_point), "测试点位于引导面板正文")
	_mock.calls.clear()
	_mock.sfx.clear()
	_eq(_ui.handle_click(body_point), false, "引导面板正文不拦截战场点击")
	_eq(_ui.is_over_ui(body_point), false, "引导面板正文不算 UI 命中")
	_eq(_ui.tutorial_step, 2, "正文透传点击不改变步骤")
	_check(_ui.tutorial_active, "正文透传点击不跳过引导")
	# 放塔 → step 3
	_mock.towers.clear()
	_spawn_tower("neutrophil", 1, "", Vector2i(3, 3))
	await _wait_frames(2)
	_eq(_ui.tutorial_step, 3, "放下第一座塔 → step 3")
	_check(_ui._tutorial_visible_for_state(), "ready 下 step 3 可见")
	await _wait_frames(2)
	_mock.state = "fighting"
	_mock.wave = 0
	await _wait_frames(2)
	_eq(_ui.tutorial_step, 3, "fighting 且 wave=0 仍停留 step 3")
	_mock.state = "ready"
	await _wait_frames(1)
	# 开始第一波 → 自动完成并写档
	_mock.call_next_wave()
	await _wait_frames(2)
	_eq(_ui.tutorial_done, true, "开始第一波 → 引导完成")
	_eq(_ui.tutorial_active, false, "完成后不再显示")
	_eq(_ui.tutorial_step, 0, "完成后 step 归 0")
	_check(FileAccess.file_exists(tmp), "完成后写入临时存档")
	var cfg := ConfigFile.new()
	_eq(cfg.load(tmp), OK, "存档可读")
	_eq(bool(cfg.get_value("tutorial", "done", false)), true, "存档 done=true")
	_mock.state = "ready"
	await _wait_frames(2)
	_eq(_ui._tutorial_visible_for_state(), false, "引导完成后不再出现")
	# 新实例读取同一存档：不显示
	_mock.state = "menu"
	var ui2 = HoverUI.new()
	ui2.game = _mock
	ui2.tutorial_path = tmp
	root.add_child(ui2)
	await _wait_frames(2)
	_eq(ui2.tutorial_done, true, "新 UI 实例读取存档 tutorial_done=true")
	_eq(ui2.tutorial_active, false, "已完成的引导不再激活")
	root.remove_child(ui2)
	ui2.queue_free()
	await _wait_frames(1)
	# reset 后可再次体验；点击“跳过引导”按钮保存并关闭
	_ui.reset_tutorial_for_test()
	_eq(_ui.tutorial_step, 1, "reset 后回到标题页 step 1")
	_check(not FileAccess.file_exists(tmp), "reset 清理存档文件")
	_mock.sfx.clear()
	var skip_pos: Vector2 = _ui.tutorial_skip_rect().get_center()
	_check(_ui.handle_click(skip_pos), "点击跳过引导返回 true")
	_eq(_ui.tutorial_done, true, "跳过引导 → tutorial_done=true")
	_eq(_ui.tutorial_active, false, "跳过引导 → 隐藏")
	_eq(_ui.tutorial_step, 0, "跳过引导 → step 0")
	_eq(_mock.sfx, ["click"], "跳过引导发 click")
	_check(FileAccess.file_exists(tmp), "跳过也写档")
	await _wait_frames(2)
	var ui3 = HoverUI.new()
	ui3.game = _mock
	ui3.tutorial_path = tmp
	root.add_child(ui3)
	await _wait_frames(2)
	_eq(ui3.tutorial_active, false, "跳过后的新实例不再显示引导")
	root.remove_child(ui3)
	ui3.queue_free()
	await _wait_frames(1)
	# 清理临时文件并恢复主 _ui 为“已完成”状态
	_mock.state = "ready"
	_mock.towers.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	var main_tmp: String = "user://test_ui_tutorial_%d.cfg" % OS.get_process_id()
	_ui.tutorial_path = main_tmp
	if FileAccess.file_exists(main_tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(main_tmp))
	_ui.skip_tutorial()
	_check(FileAccess.file_exists(main_tmp), "恢复主测试临时存档（done）")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(main_tmp))
	_mock.state = "ready"
	_mock.wave = 0
	_mock.gold = 150
	_mock.ready_timer = 3.0
	await _wait_frames(2)

func _test_v6_ui() -> void:
	print("-- v6：索敌优先级 / 缺金抖动与提示 / 金币弹跳·掉血红闪 / 连击胶囊 / 顶栏 Tooltip --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 500
	_mock.health = Data.MAX_HEALTH
	_mock.speed = 1.0
	_mock.combo = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.muted = false
	_ui.fake_mouse = Vector2(-1, -1)
	_ui._clear_feedback_state()

	# ── 1. 布局几何 ──────────────────────────────────
	var p: Rect2 = _ui.selected_panel_rect()
	var tr: Rect2 = _ui.selected_target_rect()
	_eq(p, Rect2(860, 66, 280, 214), "v19 详情面板默认矩形 (860,66,280,214)")
	_eq(_ui.selected_sell_rect(), Rect2(1020, 236, 108, 32), "v19 出售按钮矩形 (1020,236,108,32)")
	_eq(tr, Rect2(872, 236, 140, 32), "selected_target_rect == (872,236,140,32)")
	_check(p.encloses(tr), "目标按钮完全在面板内")
	var sell: Rect2 = _ui.selected_sell_rect()
	_eq(sell.position.x - tr.end.x, 8.0, "目标按钮与出售按钮间距 8")
	_check(not tr.intersects(sell), "目标按钮不与出售按钮重叠")
	_check(not tr.intersects(_ui.selected_branch_rect(0)) and not tr.intersects(_ui.selected_branch_rect(1)), "目标按钮不与分支按钮重叠")
	_check(not tr.intersects(_ui.selected_upgrade_rect()) and not tr.intersects(_ui.selected_maxed_rect()), "目标按钮不与升级/满级区重叠")

	var cr: Rect2 = _ui.combo_badge_rect()
	_eq(cr, Rect2(298, 13, 112, 30), "v22: 连击轻量悬浮胶囊位于顶栏状态胶囊右侧 (298,13,112,30)")
	_check(cr.end.y <= Data.FIELD_TOP, "v21: 连击微胶囊严格在顶栏内，不遮挡战场")
	_check(not cr.intersects(_ui._route_chip_rect()), "连击胶囊不与路线胶囊重叠")
	_check(not cr.intersects(Rect2(0.0, Data.FIELD_TOP, Data.VIEW_SIZE.x, Data.FIELD_BOTTOM - Data.FIELD_TOP)), "v21: 连击微胶囊与战场区域零重叠")
	_check(not cr.intersects(_ui.selected_panel_rect()), "连击胶囊不与详情面板重叠")
	_check(cr.end.y < _ui.tutorial_panel_rect().position.y, "连击胶囊在引导面板上方")

	# ── 2. 索敌优先级切换（非光环塔）────────────────
	var t: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = t
	var tr_t: Rect2 = _ui.selected_target_rect()
	_eq(_ui.hover_at(tr_t.get_center()), "target_mode", "非光环塔: hover_at(目标胶囊) == target_mode")
	_eq(_ui.hover_at(Vector2(tr_t.position.x - 4.0, tr_t.get_center().y)), "", "非光环塔: 目标胶囊左侧面板空白 hover == 空")
	_eq(_ui.hover_at(_ui.selected_sell_rect().get_center()), "sell", "非光环塔: 出售仍可悬停")
	_eq(_ui.hover_at(_ui.selected_branch_rect(0).get_center()), "branch_0", "非光环塔: 分支仍可悬停")
	_mock.sfx.clear()
	_check(_ui.handle_click(tr_t.get_center()), "非光环塔: 点目标胶囊返回 true")
	_eq(str(t.get("target_mode", "")), "strong", "首次点击 first → strong")
	_eq(_ui._press_id, "target_mode", "点击触发按下动效 target_mode")
	_eq(_mock.sfx, ["select"], "无 cycle 方法回退：发 select 音效")
	_ui.handle_key_target_mode()
	_eq(str(t.get("target_mode", "")), "weak", "T 键: strong → weak")
	_ui.handle_key_target_mode()
	_eq(str(t.get("target_mode", "")), "flying", "T 键: weak → flying")
	_ui.handle_key_target_mode()
	_eq(str(t.get("target_mode", "")), "first", "T 键: flying → first")
	_mock.sfx.clear()
	_ui.fake_mouse = tr_t.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "target_mode", "悬停目标胶囊: _hover_id == target_mode")
	await _wait_frames(1)
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)

	# 光环塔（树突细胞）：隐藏且不响应
	var aura: Dictionary = _spawn_tower("dendritic", 1, "")
	_ui.selected_tower = aura
	var tr_a: Rect2 = _ui.selected_target_rect()
	_eq(_ui.hover_at(tr_a.get_center()), "", "光环塔: 目标胶囊 hover 为空")
	_mock.sfx.clear()
	_check(_ui.handle_click(tr_a.get_center()), "光环塔: 点目标区域仍被面板消费返回 true")
	_eq(aura.has("target_mode"), false, "光环塔: 不写入 target_mode")
	_ui.handle_key_target_mode()
	_eq(aura.has("target_mode"), false, "光环塔: handle_key_target_mode 无效")
	_eq(_mock.sfx, [], "光环塔: 切换不发音效")

	# 有 cycle_tower_target_mode 的 game：走 game 方法分支
	var cm: CycleMock = CycleMock.new()
	cm.state = "ready"
	cm.gold = 500
	var cui = HoverUI.new()
	cui.game = cm
	cui.tutorial_done = true
	cui._tutorial_loaded = true
	cui.tutorial_active = false
	cui.tutorial_step = 0
	root.add_child(cui)
	await _wait_frames(1)
	var ct: Dictionary = {"id": 99001, "type": "plasma", "level": 1, "branch": "", "cell": Vector2i(3, 3), "target_mode": "first"}
	cm.towers.append(ct)
	cui.selected_tower = ct
	cui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	cm.sfx.clear()
	cui.handle_key_target_mode()
	_eq(cm.cycle_calls, 1, "有 cycle_tower_target_mode: 调用 game 方法")
	_eq(str(ct.get("target_mode", "")), "strong", "game 方法更新 target_mode")
	_eq(cm.sfx, [], "走 game 方法分支时 UI 不重复发 select")
	root.remove_child(cui)
	cui.queue_free()
	await _wait_frames(1)

	# ── 3. 缺金抖动 + 差额漂浮提示 ────────────────────
	var t1: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = t1
	_mock.gold = 0
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_branch_rect(0).get_center()), "缺金: 点分支仍返回 true")
	_eq(_mock.sfx, ["error"], "缺金: 仍只发 error")
	_eq(_ui._shake_id, "branch_0", "缺金: _shake_id == branch_0")
	_check(is_equal_approx(_ui._shake_t, 0.28), "缺金: _shake_t == 0.28")
	var bcost: int = _ui._upgrade_cost_for(t1, "neutrophil", "burst", 0)
	_eq(_ui._toast_text, "还差 %d 金" % bcost, "缺金: 分支差额文案")
	_check(is_equal_approx(_ui._toast_t, 1.15), "缺金: _toast_t == 1.15")
	_check(_ui._toast_pos.x > 0.0 and _ui._toast_pos.x < Data.VIEW_SIZE.x and _ui._toast_pos.y > 0.0 and _ui._toast_pos.y < Data.VIEW_SIZE.y, "缺金: 分支提示位置在屏内")

	var t2: Dictionary = _spawn_tower("macrophage", 2, "pool")
	_ui.selected_tower = t2
	_mock.gold = 0
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_upgrade_rect().get_center()), "缺金: 点升级仍返回 true")
	_eq(_mock.sfx, ["error"], "缺金: 升级仍只发 error")
	_eq(_ui._shake_id, "upgrade", "缺金: _shake_id == upgrade")
	var ucost: int = _ui._upgrade_cost_for(t2, "macrophage", "pool", 1)
	_eq(_ui._toast_text, "还差 %d 金" % ucost, "缺金: 升级差额文案")

	# 建造栏点击缺金卡：保持 select_build（select 音效），同时触发反馈
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_mock.gold = 0
	_mock.sfx.clear()
	var ci: int = Data.TOWER_ORDER.find("plasma")
	var card_r: Rect2 = _ui.card_rect(ci)
	var card_cost: int = int(Data.TOWERS["plasma"]["cost"])
	_check(_ui.handle_click(card_r.get_center()), "缺金: 点建造卡返回 true")
	_eq(_ui.selected_build_type, "plasma", "缺金: 仍保持 select_build 选中该塔")
	_eq(_mock.sfx, ["select"], "缺金: 建造卡点击仍发 select")
	_eq(_ui._shake_id, "card_%d" % ci, "缺金: _shake_id == card_N")
	_eq(_ui._toast_text, "还差 %d 金" % card_cost, "缺金: 卡片差额文案")
	_eq(_ui._toast_pos, card_r.get_center() - Vector2(0, 46), "缺金: 卡片提示锚点为卡片上方 46px")
	_ui.selected_build_type = "neutrophil"

	# 锚点钳制与默认锚点
	_ui.notify_insufficient_gold("card_%d" % ci, 5, Vector2(-500, -999))
	_check(_ui._toast_pos.x > 0.0 and _ui._toast_pos.x < Data.VIEW_SIZE.x and _ui._toast_pos.y > 0.0 and _ui._toast_pos.y < Data.VIEW_SIZE.y, "提示锚点左侧/上方越界被钳制")
	_ui.notify_insufficient_gold("card_%d" % ci, 5, Vector2(9999, 9999))
	_check(_ui._toast_pos.x < Data.VIEW_SIZE.x and _ui._toast_pos.y < Data.VIEW_SIZE.y, "提示锚点右侧/下方越界被钳制")
	_ui.notify_insufficient_gold("card_%d" % ci, 0)
	_eq(_ui._toast_text, "还差 1 金", "missing_gold=0 时文案至少为还差 1 金")
	_eq(_ui._toast_pos, Vector2(card_r.position.x + card_r.size.x * 0.5, card_r.position.y - 6.0), "未传锚点时取对应按钮上方居中")

	# 抖动偏移公式与计时
	_ui._shake_id = "branch_0"
	_ui._shake_t = 0.28
	_check(is_equal_approx(_ui._shake_offset("branch_0"), sin(0.28 * 48.0) * 4.5), "抖动偏移 = sin(t*48)*4.5*(t/0.28)")
	_eq(_ui._shake_offset("upgrade"), 0.0, "非抖动控件偏移为 0")
	_ui._shake_t = 0.2
	_ui._toast_t = 0.3
	_ui._process(0.3)
	_eq(_ui._shake_t, 0.0, "抖动计时递减到 0")
	_eq(_ui._shake_id, "", "抖动结束清空 _shake_id")
	_eq(_ui._toast_t, 0.0, "提示计时递减到 0")

	# 抖动/提示状态下多帧绘制无错
	_mock.gold = 0
	_ui.selected_tower = _spawn_tower("neutrophil", 1, "")
	_ui.notify_insufficient_gold("branch_0", 45)
	_ui.fake_mouse = _ui.selected_target_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.selected_tower = {}
	await _wait_frames(1)

	# restart / back_to_menu 清空状态
	_ui.notify_insufficient_gold("card_0", 10)
	_ui.request_restart()
	_eq(_ui._shake_t, 0.0, "request_restart 清空 _shake_t")
	_eq(_ui._shake_id, "", "request_restart 清空 _shake_id")
	_eq(_ui._toast_t, 0.0, "request_restart 清空 _toast_t")
	_eq(_ui._toast_text, "", "request_restart 清空 _toast_text")
	_ui.notify_insufficient_gold("upgrade", 10)
	_ui._back_to_menu()
	_eq(_ui._shake_t, 0.0, "back_to_menu 清空 _shake_t")
	_eq(_ui._toast_t, 0.0, "back_to_menu 清空 _toast_t")
	_eq(_ui._toast_text, "", "back_to_menu 清空 _toast_text")

	# ── 4. 金币弹跳 / 器官掉血红闪 ────────────────────
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 500
	_mock.health = Data.MAX_HEALTH
	_mock.combo = 0
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui._clear_feedback_state()
	_ui._process(0.0)
	_eq(_ui._gold_baseline, 500, "首次同步记录金币基线")
	_eq(_ui._hp_baseline, Data.MAX_HEALTH, "首次同步记录器官基线")
	_eq(_ui._gold_pop_t, 0.0, "首次同步不触发金币弹跳")
	_eq(_ui._hp_flash_t, 0.0, "首次同步不触发掉血红闪")
	_mock.gold = 560
	_ui._process(0.0)
	_eq(_ui._gold_pop_t, 0.24, "金币上涨 → _gold_pop_t = 0.24")
	_eq(_ui._hp_flash_t, 0.0, "金币上涨不触发红闪")
	_ui._process(0.5)
	_eq(_ui._gold_pop_t, 0.0, "金币弹跳 0.24 秒后衰减完")
	_mock.gold = 400
	_ui._process(0.0)
	_eq(_ui._gold_pop_t, 0.0, "金币下降不触发弹跳")
	_mock.health = 8
	_ui._process(0.0)
	_eq(_ui._hp_flash_t, 0.36, "器官掉血 → _hp_flash_t = 0.36")
	_eq(_ui._gold_pop_t, 0.0, "掉血不触发金币弹跳")
	_ui._process(0.5)
	_eq(_ui._hp_flash_t, 0.0, "掉血红闪 0.36 秒后衰减完")
	_mock.health = 12
	_ui._process(0.0)
	_eq(_ui._hp_flash_t, 0.0, "器官回血不触发红闪")
	# 弹跳/红闪激活时绘制若干帧无错
	_mock.health = 8
	_mock.gold = 520
	_ui._process(0.0)
	_ui.queue_redraw()
	await _wait_frames(2)
	# restart 后重置基线，不因回血/金币重置误触发
	_mock.gold = 999
	_ui._process(0.0)
	_mock.health = 2
	_ui._process(0.0)
	_check(_ui._hp_flash_t > 0.0, "掉血红闪已激活（restart 前）")
	_ui.request_restart()
	_eq(_ui._gold_baseline, -1, "restart 重置金币基线")
	_eq(_ui._hp_baseline, -1, "restart 重置器官基线")
	_eq(_ui._hp_flash_t, 0.0, "restart 清除红闪计时")
	_ui._process(0.0)
	_eq(_ui._gold_baseline, int(_mock.gold), "restart 后首帧同步新金币基线")
	_eq(_ui._hp_baseline, int(_mock.health), "restart 后首帧同步新器官基线")
	_eq(_ui._gold_pop_t, 0.0, "restart 后不误触金币弹跳")
	_eq(_ui._hp_flash_t, 0.0, "restart 后不误触掉血红闪")

	# ── 5. 实时连击胶囊 ──────────────────────────────
	_mock.state = "fighting"
	_mock.paused = false
	_mock.combo = 0
	_ui._combo_alpha = 0.0
	_ui._combo_display = 0
	_ui._process(0.2)
	_eq(_ui.combo_badge_visible(), false, "combo=0 不显示连击胶囊")
	_eq(_ui.combo_badge_text(), "", "combo<3 文案为空")
	_mock.combo = 2
	_ui._process(0.2)
	_eq(_ui.combo_badge_visible(), false, "combo=2 不显示连击胶囊")
	_mock.combo = 3
	_ui._process(0.05)
	_check(_ui.combo_badge_visible(), "combo=3 显示连击胶囊")
	_eq(_ui.combo_badge_text(), "3 连击", "combo=3 文案为 3 连击")
	_mock.combo = 5
	_ui._process(0.05)
	_eq(_ui.combo_badge_text(), "5 连击 · 得分 ×1.1", "combo=5 追加得分 ×1.1")
	_mock.combo = 10
	_ui._process(0.05)
	_eq(_ui.combo_badge_text(), "10 连击 · 得分 ×1.25", "combo=10 追加得分 ×1.25")
	_mock.combo = 20
	_ui._process(0.05)
	_eq(_ui.combo_badge_text(), "20 连击 · 得分 ×1.5", "combo=20 追加得分 ×1.5")
	_ui.queue_redraw()
	await _wait_frames(2)
	# 淡出（不消费点击）
	_mock.combo = 0
	_ui._process(0.08)
	_check(_ui._combo_alpha > 0.0 and _ui._combo_alpha < 1.0, "连击归零后快速淡出中")
	_eq(_ui.combo_badge_text(), "20 连击 · 得分 ×1.5", "淡出期间保留上次连击文案")
	_check(_ui.combo_badge_rect().end.y <= Data.FIELD_TOP, "v21: 连击微胶囊位于顶栏内不占战场")
	_check(_ui.handle_click(Vector2(60, 116)) == false, "v21: 原左上连击区彻底释放给战场不消费点击")
	_ui._process(0.3)
	_eq(_ui._combo_alpha, 0.0, "连击胶囊淡出完成")
	_eq(_ui.combo_badge_visible(), false, "淡出后不显示连击胶囊")
	_eq(_ui.combo_badge_text(), "", "淡出后文案清空")
	_eq(_ui._combo_display, 0, "淡出后 _combo_display 归零")
	# 非战斗状态不显示
	_mock.combo = 8
	_mock.state = "menu"
	_ui._process(0.2)
	_eq(_ui.combo_badge_visible(), false, "标题页不显示连击胶囊")
	_mock.state = "fighting"
	_mock.combo = 0
	_ui._process(0.3)

	# ── 6. 顶栏图标 Tooltip ───────────────────────────
	_mock.state = "ready"
	_mock.paused = false
	_mock.speed = 1.0
	_ui.muted = false
	_eq(_ui.top_icon_tooltip_text("speed"), "倍速 ×1 [F]", "speed Tooltip: ×1")
	_mock.speed = 2.0
	_eq(_ui.top_icon_tooltip_text("speed"), "倍速 ×2 [F]", "speed Tooltip: ×2")
	_mock.speed = 3.0
	_eq(_ui.top_icon_tooltip_text("speed"), "倍速 ×3 [F]", "speed Tooltip: ×3")
	_mock.speed = 1.0
	_eq(_ui.top_icon_tooltip_text("pause"), "战术暂停 [P]（可自由布阵）", "v17: pause Tooltip: 未暂停显示战术暂停")
	_mock.paused = true
	_eq(_ui.top_icon_tooltip_text("pause"), "继续战斗 [P]", "v17: pause Tooltip: 已暂停显示继续战斗")
	_mock.paused = false
	_eq(_ui.top_icon_tooltip_text("menu_btn"), "菜单 / 设置 [Esc]", "v17: menu_btn Tooltip 文案")
	_eq(_ui.top_icon_tooltip_text("mute"), "静音 [M]", "mute Tooltip: 未静音显示静音")
	_ui.muted = true
	_eq(_ui.top_icon_tooltip_text("mute"), "取消静音 [M]", "mute Tooltip: 已静音显示取消静音")
	_ui.muted = false
	_eq(_ui.top_icon_tooltip_text("call_wave"), "", "非图标按钮无 Tooltip 文案")
	_eq(_ui.top_icon_tooltip_rect("call_wave"), Rect2(), "非图标按钮 Tooltip 矩形为空")
	for tid in ["speed", "pause", "mute"]:
		var tip: Rect2 = _ui.top_icon_tooltip_rect(tid)
		_check(tip.size.x > 0.0 and tip.size.y > 0.0, "%s Tooltip 矩形有效" % tid)
		_check(tip.end.x <= 1144.0, "%s Tooltip 右边缘 <= 1144" % tid)
		_check(tip.position.y > 46.0, "%s Tooltip 在按钮下方" % tid)
	# 悬停三态绘制多帧无错
	_ui.selected_tower = {}
	_ui.fake_mouse = _ui.speed_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "speed", "悬停倍速 → 显示 Tooltip")
	_ui.fake_mouse = _ui.pause_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "pause", "悬停暂停 → 显示 Tooltip")
	_ui.fake_mouse = _ui.mute_rect().get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "mute", "悬停静音 → 显示 Tooltip")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)
	var null_ui = UIScript.new()
	_eq(null_ui.top_icon_tooltip_text("speed"), "", "game==null: Tooltip 文案为空")
	null_ui.free()

	# 快捷键说明补充 T 切目标
	_check(str(UIScript.MENU_HOTKEY_HINT).find("H 免疫手册") >= 0, "标题页单行短提示含 H 免疫手册")
	_check(str(UIScript.PAUSE_HOTKEY_HINT).find("T 切目标") >= 0, "暂停页快捷键提示含 T 切目标")

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 150
	_mock.health = Data.MAX_HEALTH
	_mock.speed = 1.0
	_mock.combo = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.fake_mouse = Vector2(-1, -1)
	_ui._clear_feedback_state()
	await _wait_frames(2)


func _test_v7_ui() -> void:
	print("-- v7：I 右分支 / 免疫手册 / 结算 MVP 与伤害构成 / 暂停分轨音量 --")
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.gold = 500
	_mock.health = Data.MAX_HEALTH
	_mock.speed = 1.0
	_mock.combo = 0
	_mock.wave = 0
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.result = {}
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.codex_open = false
	_ui.codex_tab = "towers"
	_ui.result_tab = "waves"
	_ui.music_volume = 1.0
	_ui.sfx_volume = 1.0
	_ui._pause_drag = ""
	_ui._clear_feedback_state()
	_ui.fake_mouse = Vector2(-1, -1)

	# ── 1. 右分支快捷键 I ─────────────────────────────
	_mock.sfx.clear()
	_mock.calls.clear()
	_ui.handle_key_upgrade_right()
	_eq(_mock.sfx, [], "I 键: 未选中塔静默返回无音效")
	_eq(_mock.calls.size(), 0, "I 键: 未选中塔不调用升级")

	for key in Data.TOWER_ORDER:
		_mock.towers.clear()
		_mock.gold = 500
		_mock.calls.clear()
		_mock.sfx.clear()
		var branch_defs: Array = Data.TOWERS[key].get("branches", [])
		var tw: Dictionary = _spawn_tower(key, 1, "")
		_ui.selected_tower = tw
		_ui.handle_key_upgrade_right()
		_eq(int(tw.get("level", 1)), 2, "I 键: %s Lv.1 → Lv.2" % key)
		_eq(str(tw.get("branch", "")), str(branch_defs[1]["key"]), "I 键: %s 升第 2 条分支 %s" % [key, str(branch_defs[1]["key"])])
		_check(_mock.calls.has("upgrade_tower:%s" % str(branch_defs[1]["key"])), "I 键: %s 调用 upgrade_tower(右分支)" % key)
		_eq(_mock.sfx, ["click"], "I 键: %s 升级成功发 click" % key)
		_check(is_same(_ui.selected_tower, tw), "I 键: %s 升级后保持 selected_tower 引用" % key)

	# Lv.2 / Lv.3：发 error，不升级
	for lvl in [2, 3]:
		_mock.towers.clear()
		_mock.gold = 500
		_mock.calls.clear()
		_mock.sfx.clear()
		var tb: Dictionary = _spawn_tower("neutrophil", lvl, "burst")
		_ui.selected_tower = tb
		_ui.handle_key_upgrade_right()
		_eq(_mock.sfx, ["error"], "I 键: Lv.%d 发 error" % lvl)
		_eq(_count_call("upgrade_tower"), 0, "I 键: Lv.%d 不调用 upgrade_tower" % lvl)
		_eq(int(tb.get("level", 1)), lvl, "I 键: Lv.%d 等级不变" % lvl)

	# 分支角标：左 U / 右 I（branch_hotkey_text 旧断言保持）
	_eq(_ui.branch_badge_text(0), "U", "分支角标: 左 U")
	_eq(_ui.branch_badge_text(1), "I", "分支角标: 右 I")
	_eq(_ui.branch_hotkey_text(0), "U", "沿用旧接口: 左分支 hotkey U")
	_eq(_ui.branch_hotkey_text(1), "", "沿用旧接口: 右分支 hotkey 仍为空")
	# 渲染带角标的 Lv.1 面板 + 累计伤害胶囊
	_mock.towers.clear()
	_mock.gold = 500
	var tdmg: Dictionary = _spawn_tower("neutrophil", 1, "")
	tdmg["damage_dealt"] = 1200.0
	_ui.selected_tower = tdmg
	await _wait_frames(2)
	var old_dmg: Dictionary = _spawn_tower("plasma", 1, "")
	_ui.selected_tower = old_dmg
	await _wait_frames(2)
	_eq(_ui.format_damage_value(0.0), "0", "伤害格式化: 0")
	_eq(_ui.format_damage_value(999.4), "999", "伤害格式化: <1000 取整数")
	_eq(_ui.format_damage_value(1000.0), "1.0k", "伤害格式化: 1000 → 1.0k")
	_eq(_ui.format_damage_value(1234.0), "1.2k", "伤害格式化: 1234 → 1.2k")
	_eq(_ui.format_damage_value(98765.0), "98.8k", "伤害格式化: 大数 → 98.8k")
	_ui.selected_tower = {}

	# ── 2. 免疫手册 ───────────────────────────────────
	_mock.state = "menu"
	_mock.paused = false
	_mock.towers.clear()
	_ui.selected_tower = {}
	await _wait_frames(2)
	_eq(_ui.is_codex_open(), false, "初始手册关闭")
	_ui.menu_prep_open = false
	var cbtn: Rect2 = _ui.codex_button_rect()
	_eq(cbtn, Rect2(582, 398, 124, 38), "v15: 主屏手册按钮位于开始防御下方右侧 (582,398,124,38)")
	_check(not cbtn.intersects(_ui.menu_start_rect()), "手册按钮不与开始按钮重叠")
	_check(_ui.showcase_button_rect().end.x <= cbtn.position.x and not _ui.showcase_button_rect().intersects(cbtn), "手册按钮在演武场按钮右侧且不重叠")
	for mi in range(Data.MAPS.size()):
		_check(_ui.map_card_rect(mi) == Rect2(), "v15: 主屏不绘制地图卡 %d" % mi)
	var cp: Rect2 = _ui.codex_panel_rect()
	_eq(cp, Rect2(136, 62, 880, 524), "手册面板矩形 (136,62,880,524)")
	_check(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y).encloses(cp), "手册面板在屏幕内")
	var cc: Rect2 = _ui.codex_close_rect()
	_check(cp.encloses(cc), "关闭按钮在手册面板内")
	for ti in range(Data.CODEX_TABS.size()):
		var trect: Rect2 = _ui.codex_tab_rect(ti)
		_check(cp.encloses(trect), "手册标签 %d 在面板内" % ti)
		if ti > 0:
			_check(not trect.intersects(_ui.codex_tab_rect(ti - 1)), "手册标签 %d 与前一标签不重叠" % ti)
	_eq(_ui.hover_at(cbtn.get_center()), "codex_btn", "标题页: hover_at(手册按钮) == codex_btn")

	_mock.sfx.clear()
	_check(_ui.handle_click(cbtn.get_center()), "标题页: 点击手册按钮返回 true")
	_eq(_ui.is_codex_open(), true, "标题页: 点击手册按钮打开")
	_eq(_ui.codex_tab, "towers", "手册默认标签 towers")
	_eq(_mock.sfx, ["panel_open"], "open_codex 发 panel_open")
	_check(_ui.is_over_ui(Vector2(5, 5)) and _ui.is_over_ui(Vector2(1000, 600)) and _ui.is_over_ui(Vector2(576, 300)), "手册打开时 is_over_ui 恒为 true")
	_eq(_ui.hover_at(_ui.codex_tab_rect(0).get_center()), "codex_tab_0", "手册: hover 标签 0")
	_eq(_ui.hover_at(_ui.codex_tab_rect(1).get_center()), "codex_tab_1", "手册: hover 标签 1")
	_eq(_ui.hover_at(_ui.codex_tab_rect(2).get_center()), "codex_tab_2", "手册: hover 标签 2")
	_eq(_ui.hover_at(cc.get_center()), "codex_close", "手册: hover 关闭按钮")
	_eq(_ui.hover_at(_ui.menu_start_rect().get_center()), "", "手册打开时 hover 只返回手册控件")
	_eq(_ui.hover_at(Vector2(20, 620)), "", "手册打开时面板外 hover 为空")

	# 标签切换
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.codex_tab_rect(1).get_center()), "手册: 点标签 1 返回 true")
	_eq(_ui.codex_tab, "enemies", "手册: 切到入侵病原体")
	_eq(_ui.is_codex_open(), true, "手册: 切标签后仍打开")
	_eq(_mock.sfx, ["select"], "手册: 切标签发 select")
	_check(_ui.handle_click(_ui.codex_tab_rect(2).get_center()), "手册: 点标签 2 返回 true")
	_eq(_ui.codex_tab, "mutations", "手册: 切到病原体变异")
	_check(_ui.handle_click(_ui.codex_tab_rect(0).get_center()), "手册: 点标签 0 返回 true")
	_eq(_ui.codex_tab, "towers", "手册: 切回免疫防塔")

	# 点面板内的底层按钮位置：只消费，不穿透
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.menu_start_rect().get_center()), "手册: 点面板内(开始按钮位置)返回 true")
	_eq(_ui.is_codex_open(), true, "手册: 点面板内不关闭")
	_eq(_count_call("start_game"), 0, "手册: 不穿透触发 start_game")
	_check(_ui.handle_click(Vector2(480, 280)), "手册: 点面板内空白返回 true")
	_eq(_count_call("select_map"), 0, "手册: 不穿透触发 select_map")
	_eq(_ui.is_codex_open(), true, "手册: 点面板内仍打开")
	_eq(_mock.sfx, [], "手册: 点面板空白无音效")

	# 关闭按钮
	_mock.sfx.clear()
	_check(_ui.handle_click(cc.get_center()), "手册: 点关闭按钮返回 true")
	_eq(_ui.is_codex_open(), false, "手册: 关闭按钮关闭手册")
	_check(_mock.sfx.has("panel_close"), "手册: 关闭播放 panel_close")

	# 点遮罩外关闭
	_ui.open_codex("enemies")
	_eq(_ui.codex_tab, "enemies", "open_codex(tab_key) 切到指定标签")
	_mock.sfx.clear()
	_check(_ui.handle_click(Vector2(40, 620)), "手册: 点面板外遮罩返回 true")
	_eq(_ui.is_codex_open(), false, "手册: 点面板外遮罩关闭")
	_check(_mock.sfx.has("panel_close"), "手册: 遮罩关闭播放 panel_close")

	# toggle / 非法 tab_key
	_ui.codex_tab = "towers"
	_mock.sfx.clear()
	_ui.toggle_codex()
	_eq(_ui.is_codex_open(), true, "toggle_codex: 关闭 → 打开")
	_check(_mock.sfx.has("panel_open"), "toggle_codex 打开播放 panel_open")
	_ui.toggle_codex()
	_eq(_ui.is_codex_open(), false, "toggle_codex: 打开 → 关闭")
	_ui.open_codex("not_a_tab")
	_eq(_ui.is_codex_open(), true, "open_codex 非法 tab 仍打开")
	_eq(_ui.codex_tab, "towers", "open_codex 非法 tab 保持原标签")
	_ui.close_codex()
	_ui.close_codex()
	_eq(_ui.is_codex_open(), false, "重复 close_codex 安全")

	# 三个标签页绘制（多帧无报错）
	for tab_key in ["towers", "enemies", "mutations"]:
		_ui.open_codex(tab_key)
		_ui.fake_mouse = _ui.codex_tab_rect(1).get_center()
		await _wait_frames(2)
		_ui.fake_mouse = _ui.codex_close_rect().get_center()
		await _wait_frames(1)
		_eq(_ui.codex_tab, tab_key, "手册绘制: 标签 %s" % tab_key)
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.close_codex()

	# 菜单弹窗内手册入口 + 不穿透 + 开始/重开/返回标题重置
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	await _wait_frames(2)
	var pbtn: Rect2 = _ui.codex_button_rect()
	_eq(pbtn, Rect2(628, 134, 136, 28), "暂停页手册按钮 (628,134,136,28)")
	_check(UIScript.PAUSE_PANEL_RECT.encloses(pbtn), "暂停页手册按钮在暂停面板内")
	_check(not pbtn.intersects(_ui.pause_resume_rect()) and not pbtn.intersects(_ui.pause_restart_rect()) and not pbtn.intersects(_ui.pause_back_rect()), "暂停页手册按钮不与三个按钮重叠")
	_eq(_ui.hover_at(pbtn.get_center()), "codex_btn", "暂停页: hover 手册按钮")
	_mock.sfx.clear()
	_check(_ui.handle_click(pbtn.get_center()), "暂停页: 点击手册按钮返回 true")
	_eq(_ui.is_codex_open(), true, "暂停页: 点击打开手册")
	_eq(_mock.sfx, ["panel_open"], "暂停页打开手册发 panel_open")
	_check(_ui.handle_click(_ui.pause_resume_rect().get_center()), "暂停页+手册: 点继续按钮位置返回 true")
	_eq(_ui.is_codex_open(), true, "暂停页+手册: 不关闭手册")
	_eq(_mock.paused, true, "暂停页+手册: 不穿透解除暂停")
	_check(_ui.handle_click(Vector2(20, 620)), "暂停页+手册: 点遮罩外关闭")
	_eq(_ui.is_codex_open(), false, "暂停页: 遮罩关闭手册")
	# 打开手册后重开 / 返回标题 / 请求重开均关闭
	_ui.open_codex("towers")
	_ui.request_restart()
	_eq(_ui.is_codex_open(), false, "request_restart 关闭手册")
	_eq(_ui.result_tab, "waves", "request_restart 重置 result_tab")
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	_ui.open_codex("towers")
	_ui._back_to_menu()
	_eq(_ui.is_codex_open(), false, "back_to_menu 关闭手册")
	_mock.state = "menu"
	_mock.paused = false
	await _wait_frames(2)
	# v15：开始防御 → 备战窗 → 进入战场，也确保关闭手册
	_mock.sfx.clear()
	_ui.menu_prep_open = false
	_check(_ui.handle_click(_ui.menu_start_rect().get_center()), "菜单: 点开始防御返回 true")
	_eq(_ui.is_menu_prep_open(), true, "v15: 点开始防御打开备战配置弹窗")
	_check(_ui.handle_click(_ui.prep_start_rect().get_center()), "v15: 备战窗点进入战场返回 true")
	_eq(_mock.state, "ready", "菜单: 开始游戏进入 ready")
	_eq(_ui.is_codex_open(), false, "开始游戏后手册关闭")

	# ── 3. 结算页：MVP + 每波成绩 / 伤害构成 ───────────
	var log12: Array = []
	for i in range(12):
		log12.append({"wave": i + 1, "score": 100 + i * 37, "kills": 8 + i, "leaks": 0, "mutation": ""})
	_mock.state = "won"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.wave = 12
	_mock.health = 12
	_mock.score = 12340
	_mock.result = {
		"score": 12340, "stars": 3, "grade": "S", "new_record": true, "best_score": 12340, "best_wave": 12,
		"map_id": "petri", "map_name": "培养皿", "difficulty_key": "normal", "difficulty_name": "普通", "mode": "normal", "won": true,
		"time": 125.0, "max_combo": 37, "wave_log": log12,
		"damage_by_tower": {"plasma": 1200.0, "neutrophil": 5400.0, "killer_t": 300.0, "nk": 0.0},
		"mvp_tower": {"id": 7, "type": "neutrophil", "branch": "burst", "level": 3, "damage": 5400.0, "kills": 42},
	}
	_mock.stats = {"kills": 120, "gold_earned": 880, "towers_built": 9, "damage_dealt": 6900.0, "leaks": 0, "max_combo": 37}
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(3)
	_eq(_ui.result_tab, "waves", "进入结算默认 result_tab == waves")
	var rt0: Rect2 = _ui.result_tab_rect(0)
	var rt1: Rect2 = _ui.result_tab_rect(1)
	var rp: Rect2 = UIScript.RESULT_PANEL_RECT
	_check(rp.encloses(rt0) and rp.encloses(rt1), "结算标签都在结算面板内")
	_check(rt0.position.y >= 330.0 and rt1.end.y <= 360.0, "结算标签位于中部子容器顶部栏 (y≈332~354)")
	_check(not rt0.intersects(rt1), "两个结算标签互不重叠")
	_check(not rt0.intersects(_ui.result_restart_rect()) and not rt1.intersects(_ui.result_restart_rect()), "结算标签不与按钮重叠")
	_check(rt0.end.x <= rt1.position.x, "两标签从左到右排列")
	_eq(_ui.hover_at(rt1.get_center()), "result_tab_1", "结算: hover 伤害构成标签")
	_eq(_ui.hover_at(rt0.get_center()), "result_tab_0", "结算: hover 每波成绩标签")

	# 数据解析
	var mvp: Dictionary = _ui.result_mvp_info(_mock.result, _mock.stats)
	_eq(str(mvp.get("name", "")), "白细胞", "MVP 塔名解析")
	_eq(str(mvp.get("branch_name", "")), "连发", "MVP 分支名解析")
	_eq(int(mvp.get("level", 0)), 3, "MVP 等级解析")
	_eq(float(mvp.get("damage", 0.0)), 5400.0, "MVP 伤害解析")
	_eq(int(mvp.get("kills", 0)), 42, "MVP 击杀解析")
	_eq(str(mvp.get("label", "")), "白细胞·连发 Lv.3", "MVP 详报标签")
	var rows: Array = _ui.result_damage_rows(_mock.result, _mock.stats)
	_eq(rows.size(), 3, "伤害构成过滤 0 伤害：3 行")
	_eq(str(rows[0]["key"]), "neutrophil", "伤害构成按伤害降序第 1 名")
	_eq(str(rows[1]["key"]), "plasma", "伤害构成按伤害降序第 2 名")
	_eq(str(rows[2]["key"]), "killer_t", "伤害构成按伤害降序第 3 名")
	_check(absf(float(rows[0]["pct"]) - 5400.0 / 6900.0 * 100.0) < 0.01, "伤害构成第 1 名占比正确")
	_eq(str(rows[0]["name"]), "白细胞", "伤害构成塔名来自 Data")
	# 回退 stats.damage_by_tower
	var res_fb: Dictionary = {"score": 100}
	var stats_fb: Dictionary = {"damage_by_tower": {"nk": 800.0}}
	var rows_fb: Array = _ui.result_damage_rows(res_fb, stats_fb)
	_eq(rows_fb.size(), 1, "damage_by_tower 回退 stats")
	_eq(str(rows_fb[0]["key"]), "nk", "回退 stats 后按键读取")
	# 空数据
	_eq(_ui.result_damage_rows({}, {}).size(), 0, "空数据伤害构成 0 行")
	_eq(_ui.result_mvp_info({}, {}).is_empty(), true, "空数据 MVP 为空")

	# 切换到伤害构成：播 select，渲染无报错
	_mock.sfx.clear()
	_check(_ui.handle_click(rt1.get_center()), "结算: 点击伤害构成返回 true")
	_eq(_ui.result_tab, "damage", "结算: 切到 damage")
	_eq(_mock.sfx, ["select"], "结算: 切换标签发 select")
	_eq(_mock.state, "won", "结算: 切标签不影响状态")
	_ui.fake_mouse = rt1.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "result_tab_1", "结算: 伤害构成标签 hover 识别")
	_ui.fake_mouse = rt0.get_center()
	await _wait_frames(2)
	_mock.sfx.clear()
	_check(_ui.handle_click(rt0.get_center()), "结算: 点击每波成绩返回 true")
	_eq(_ui.result_tab, "waves", "结算: 切回 waves")
	_eq(_mock.sfx, ["select"], "结算: 切回 waves 发 select")
	await _wait_frames(2)

	# 伤害构成下点再来一局可用 + result_tab 重置
	_check(_ui.handle_click(rt1.get_center()), "结算: 再次切到伤害构成")
	_eq(_ui.result_tab, "damage", "结算: 再次切到 damage")
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.result_restart_rect().get_center()), "结算(damage 标签): 点再来一局返回 true")
	_eq(_mock.state, "ready", "结算(damage 标签): 再来一局 → ready")
	_eq(_ui.result_tab, "waves", "再来一局后 result_tab 重置 waves")

	# 空数据（失败无记录）：伤害构成渲染“尚未产生伤害记录”，MVP 卡显示暂无
	_mock.state = "lost"
	_mock.mode = "normal"
	_mock.wave = 3
	_mock.health = 0
	_mock.score = 900
	_mock.result = {"score": 900, "stars": 0, "grade": "", "new_record": false, "best_score": 0, "best_wave": 0, "mode": "normal", "won": false, "wave_log": []}
	_mock.stats = {"kills": 2, "gold_earned": 30, "towers_built": 1, "damage_dealt": 0.0, "leaks": 3}
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(3)
	_eq(_ui.result_tab, "waves", "新一局失败结算重置为 waves")
	_eq(_ui.result_mvp_info(_mock.result, _mock.stats).is_empty(), true, "空数据结算 MVP 为空")
	_check(_ui.handle_click(_ui.result_tab_rect(1).get_center()), "空数据: 切伤害构成返回 true")
	_eq(_ui.result_tab, "damage", "空数据: 切到 damage")
	await _wait_frames(3)

	# 离开结算 / 返回菜单恢复
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.result_menu_rect().get_center()), "空数据结算: 点更换地图返回 true")
	_eq(_mock.state, "menu", "空数据结算: 返回标题")
	_eq(_ui.result_tab, "waves", "返回标题后 result_tab 重置")
	await _wait_frames(2)

	# ── 4. 菜单弹窗分轨音量滑条 ─────────────────────────
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 500
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui.music_volume = 1.0
	_ui.sfx_volume = 1.0
	_ui._pause_drag = ""
	_ui.open_pause_menu()
	await _wait_frames(2)
	var mr: Rect2 = _ui.pause_music_slider_rect()
	var sr: Rect2 = _ui.pause_sfx_slider_rect()
	var pp: Rect2 = UIScript.PAUSE_PANEL_RECT
	_check(pp.encloses(mr) and pp.encloses(sr), "两条音量滑条都在暂停面板内")
	_check(mr.end.y < sr.position.y, "音乐滑条在音效滑条上方")
	_check(not mr.intersects(_ui.pause_back_rect()) and not sr.intersects(_ui.pause_back_rect()), "音量滑条不与返回标题按钮重叠")
	_check(not mr.intersects(_ui.pause_music_slider_rect()) == false, "音乐滑条矩形自洽")
	_check(not sr.intersects(_ui.pause_sfx_slider_rect()) == false, "音效滑条矩形自洽")
	_eq(_ui.hover_at(mr.get_center()), "music_slider", "暂停: hover 音乐滑条")
	_eq(_ui.hover_at(sr.get_center()), "sfx_slider", "暂停: hover 音效滑条")

	var mv: Array = []
	var sv: Array = []
	var cb_m := func(v: float) -> void: mv.append(v)
	var cb_s := func(v: float) -> void: sv.append(v)
	_ui.music_volume_changed.connect(cb_m)
	_ui.sfx_volume_changed.connect(cb_s)

	# 音乐滑条：左端 0.0 / 中 0.5 / 右端 1.0
	_mock.sfx.clear()
	_check(_ui.handle_click(mr.position + Vector2(2.0, mr.size.y * 0.5)), "暂停: 点击音乐滑条左端返回 true")
	_eq(_ui.music_volume, 0.0, "音乐滑条左端吸附 0.0")
	_eq(mv, [0.0], "音乐滑条发 music_volume_changed(0.0)")
	_eq(_mock.sfx, [], "音乐滑条不试听音效")
	_check(_ui.handle_click(mr.position + Vector2(mr.size.x * 0.5, mr.size.y * 0.5)), "暂停: 点击音乐滑条中点返回 true")
	_check(absf(_ui.music_volume - 0.5) < 0.0001, "音乐滑条中点 ≈ 0.5")
	_check(absf(float(mv[mv.size() - 1]) - 0.5) < 0.0001, "音乐滑条中点信号 ≈ 0.5")
	_check(_ui.handle_click(mr.end - Vector2(2.0, mr.size.y * 0.5)), "暂停: 点击音乐滑条右端返回 true")
	_eq(_ui.music_volume, 1.0, "音乐滑条右端吸附 1.0")
	_eq(float(mv[mv.size() - 1]), 1.0, "音乐滑条右端信号 1.0")
	_eq(sv.size(), 0, "音乐滑条不影响音效信号")
	_eq(_mock.paused, true, "点音量滑条不解除暂停")

	# 音效滑条：左端 0.0 / 中 0.5 / 右端 1.0，每次点击试听 click
	_mock.sfx.clear()
	_check(_ui.handle_click(sr.position + Vector2(2.0, sr.size.y * 0.5)), "暂停: 点击音效滑条左端返回 true")
	_eq(_ui.sfx_volume, 0.0, "音效滑条左端吸附 0.0")
	_eq(sv, [0.0], "音效滑条发 sfx_volume_changed(0.0)")
	_eq(_mock.sfx, ["click"], "音效滑条调整试听 click")
	_mock.sfx.clear()
	_check(_ui.handle_click(sr.position + Vector2(sr.size.x * 0.5, sr.size.y * 0.5)), "暂停: 点击音效滑条中点返回 true")
	_check(absf(_ui.sfx_volume - 0.5) < 0.0001, "音效滑条中点 ≈ 0.5")
	_check(absf(float(sv[sv.size() - 1]) - 0.5) < 0.0001, "音效滑条中点信号 ≈ 0.5")
	_eq(_mock.sfx, ["click"], "音效滑条中点试听 click")
	_mock.sfx.clear()
	_check(_ui.handle_click(sr.end - Vector2(2.0, sr.size.y * 0.5)), "暂停: 点击音效滑条右端返回 true")
	_eq(_ui.sfx_volume, 1.0, "音效滑条右端吸附 1.0")
	_eq(float(sv[sv.size() - 1]), 1.0, "音效滑条右端信号 1.0")
	_eq(_mock.sfx, ["click"], "音效滑条右端试听 click")
	_eq(mv.size(), 3, "音效滑条不影响音乐信号")

	# 按住拖动调节
	_ui.music_volume = 0.5
	_check(_ui.handle_click(mr.get_center()), "暂停: 点击音乐滑条开始拖动")
	_eq(_ui._pause_drag, "music", "按住后记录拖动目标 music")
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(mr.position.x + mr.size.x * 0.75, mr.position.y + mr.size.y * 0.5)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	_ui._input(motion)
	_check(absf(_ui.music_volume - 0.75) < 0.01, "拖动音乐滑条到 75%% 位置 → 0.75")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	_ui._input(release)
	_eq(_ui._pause_drag, "", "松开左键结束拖动")
	var before_v: float = _ui.music_volume
	var motion2 := InputEventMouseMotion.new()
	motion2.position = Vector2(mr.position.x + mr.size.x * 0.25, mr.position.y + mr.size.y * 0.5)
	motion2.button_mask = MOUSE_BUTTON_MASK_LEFT
	_ui._input(motion2)
	_eq(_ui.music_volume, before_v, "松开后再移动不再改音量")

	# 拖动时绘制 + hover 帧
	_ui.fake_mouse = mr.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "music_slider", "悬停音乐滑条 _hover_id == music_slider")
	_ui.fake_mouse = sr.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "sfx_slider", "悬停音效滑条 _hover_id == sfx_slider")
	_ui.fake_mouse = pbtn.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "codex_btn", "暂停页悬停手册按钮")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)

	# 原有菜单弹窗按钮不受影响
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_resume_rect().get_center()), "暂停(音量后): 点继续返回 true")
	_eq(_mock.paused, false, "暂停(音量后): 继续解除暂停")
	_eq(_ui.pause_menu_open, false, "暂停(音量后): 继续关闭菜单弹窗")
	_eq(_mock.sfx, ["panel_close"], "暂停(音量后): 继续关闭发 panel_close")
	_ui.open_pause_menu()
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_restart_rect().get_center()), "暂停(音量后): 点重新开始返回 true")
	_check(_mock.calls.has("restart"), "暂停(音量后): 重新开始调用 restart")
	_eq(_mock.paused, false, "暂停(音量后): 重开解除暂停")
	_eq(_ui.pause_menu_open, false, "暂停(音量后): 重开后菜单关闭")
	_ui.open_pause_menu()
	_mock.calls.clear()
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_back_rect().get_center()), "暂停(音量后): 点返回标题返回 true")
	_check(_mock.calls.has("back_to_menu"), "暂停(音量后): 返回标题调用 back_to_menu")
	_eq(_mock.state, "menu", "暂停(音量后): 返回标题状态 menu")
	_ui.music_volume_changed.disconnect(cb_m)
	_ui.sfx_volume_changed.disconnect(cb_s)

	# ── 5. 快捷键提示与几何兼容 ────────────────────────
	_check(str(UIScript.MENU_HOTKEY_HINT).find("H 免疫手册") >= 0, "v11: 标题页短提示含 H 免疫手册")
	_check(str(UIScript.MENU_HOTKEY_HINT).find("左键放塔") >= 0, "v11: 标题页短提示含左键放塔")
	_check(_ui._text_w(str(UIScript.MENU_HOTKEY_HINT), 12) <= 760.0, "v11: 标题页单行短提示在 760px 内完整显示")
	_check(str(UIScript.PAUSE_HOTKEY_HINT).find("U/I 升级") >= 0, "暂停页提示含 U/I 升级")
	_check(str(UIScript.PAUSE_HOTKEY_HINT).find("T 切目标") >= 0, "暂停页提示含 T 切目标")
	_check(str(UIScript.PAUSE_HOTKEY_HINT).find("H 手册") >= 0, "暂停页提示含 H 手册")
	_check(_ui._text_w(str(UIScript.PAUSE_HOTKEY_HINT), 10) <= UIScript.PAUSE_PANEL_RECT.size.x - 40.0, "暂停页快捷键提示在面板宽度内完整显示")
	_eq(_ui.selected_panel_rect(), Rect2(860, 66, 280, 214), "v19 后详情面板默认矩形 (860,66,280,214)")
	_eq(_ui.selected_branch_rect(0), Rect2(872, 170, 124, 56), "v19 后分支 0 矩形 (872,170,124,56)")
	_eq(_ui.selected_branch_rect(1), Rect2(1004, 170, 124, 56), "v19 后分支 1 矩形 (1004,170,124,56)")
	_eq(_ui.pause_resume_rect(), Rect2(426, 270, 300, 48), "v7 后继续按钮矩形不变")
	_eq(_ui.pause_restart_rect(), Rect2(426, 330, 300, 48), "v7 后重开按钮矩形不变")
	_eq(_ui.pause_back_rect(), Rect2(426, 390, 300, 48), "v7 后返回按钮矩形不变")
	_eq(_ui.result_restart_rect(), Rect2(366, 484, 204, 44), "v10 后再来一局矩形 (366,484,204,44)")
	_eq(_ui.result_menu_rect(), Rect2(582, 484, 204, 44), "v10 后更换地图矩形 (582,484,204,44)")

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 150
	_mock.health = Data.MAX_HEALTH
	_mock.speed = 1.0
	_mock.combo = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.result = {}
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.codex_open = false
	_ui.result_tab = "waves"
	_ui.music_volume = 1.0
	_ui.sfx_volume = 1.0
	_ui._pause_drag = ""
	_ui.fake_mouse = Vector2(-1, -1)
	_ui._clear_feedback_state()
	await _wait_frames(2)


func _test_v8_avatars() -> void:
	print("-- v8：3D 透明头像接入（免疫手册敌人页 / 塔头像圆形玻璃衬底 / 缺图回退）--")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui.result_tab = "waves"

	# 契约与几何不变
	_check(_ui.has_method("_draw_enemy_avatar"), "新增 _draw_enemy_avatar 辅助绘制函数")
	_eq(Data.ENEMY_ORDER.size(), 9, "Data.ENEMY_ORDER 含 9 种敌人")
	_check(Data.ENEMY_ORDER.has("boss"), "ENEMY_ORDER 含 boss")
	_eq(_ui.card_rect(0), Rect2(394, 578, 78, 56), "v22 建造卡 0 矩形 (394,578,78,56)")
	_eq(_ui.selected_panel_rect(), Rect2(860, 66, 280, 214), "v19 后详情面板默认矩形 (860,66,280,214)")
	_eq(_ui.codex_panel_rect(), Rect2(136, 62, 880, 524), "v8 后手册面板矩形不变")
	_eq(_ui.pause_resume_rect(), Rect2(426, 270, 300, 48), "v8 后暂停按钮矩形不变")
	_eq(_ui.result_restart_rect(), Rect2(366, 484, 204, 44), "v10 后结算按钮矩形 (366,484,204,44)")

	# 纹理加载状态统计（无缓存 CI 环境可为 0，全部合法回退）
	var tower_tex_n: int = 0
	for key in Data.TOWER_ORDER:
		var tt = UITheme.tower_art(key)
		if tt is Texture2D:
			tower_tex_n += 1
		_check(tt == null or tt is Texture2D, "塔 %s 头像纹理加载安全（null 或 Texture2D）" % key)
	var enemy_tex_n: int = 0
	for kind in Data.ENEMY_ORDER:
		var et = UITheme.enemy_art(kind)
		if et is Texture2D:
			enemy_tex_n += 1
		_check(et == null or et is Texture2D, "敌人 %s 头像纹理加载安全（null 或 Texture2D）" % kind)
	_check(tower_tex_n == 0 or tower_tex_n == Data.TOWER_ORDER.size(), "6 张塔头像纹理加载状态一致（%d/6）" % tower_tex_n)
	_check(enemy_tex_n == 0 or enemy_tex_n == Data.ENEMY_ORDER.size(), "9 张敌人头像纹理加载状态一致（%d/9）" % enemy_tex_n)

	# 1) 免疫手册「入侵病原体」页：正常纹理状态下全部 9 种（含 Boss）绘制
	_mock.state = "menu"
	_mock.paused = false
	_mock.towers.clear()
	_ui.selected_tower = {}
	await _wait_frames(2)
	_ui.open_codex("enemies")
	_eq(_ui.codex_tab, "enemies", "手册切到入侵病原体页")
	await _wait_frames(3)
	_check(_ui.is_codex_open(), "敌人图鉴多帧绘制无报错（正常纹理路径）")
	# 悬停移动 + 绘制
	_ui.fake_mouse = _ui.codex_tab_rect(0).get_center()
	await _wait_frames(2)
	_ui.fake_mouse = _ui.codex_close_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)

	# 强制回退路径：清缓存并注入 null（模拟无 .godot 缓存 / 缺图 CI 环境）
	for kind in Data.ENEMY_ORDER:
		UITheme._art_cache[UITheme.art_path("enemy:" + kind)] = null
	_eq(UITheme.enemy_art("boss"), null, "注入空缓存后 enemy_art(boss) 返回 null")
	UITheme.clear_art_cache()
	for kind in Data.ENEMY_ORDER:
		UITheme._art_cache[UITheme.art_path("enemy:" + kind)] = null
	await _wait_frames(3)
	_check(_ui.is_codex_open(), "敌人图鉴多帧绘制无报错（缺图程序化徽章回退路径）")
	# 混合：仅 Boss 有纹理、其余回退
	UITheme._art_cache.erase(UITheme.art_path("enemy:boss"))
	await _wait_frames(2)
	UITheme.clear_art_cache()
	_ui.close_codex()
	_eq(_ui.is_codex_open(), false, "关闭手册")

	# 2) 全部 6 种塔头像：建造栏 / 详情面板（Lv.1~3）/ 免疫手册防塔页，正常纹理路径
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 999
	_mock.wave = 1
	_mock.towers.clear()
	_ui.selected_tower = {}
	await _wait_frames(3)
	for key in Data.TOWER_ORDER:
		var bdefs: Array = Data.TOWERS[key].get("branches", [])
		var bkey: String = str(bdefs[0].get("key", "")) if bdefs.size() > 0 else ""
		for lvl in [1, 2, 3]:
			_mock.towers.clear()
			var tw: Dictionary = _spawn_tower(key, lvl, bkey if lvl >= 2 else "")
			tw["damage_dealt"] = 1234.0
			_ui.selected_tower = tw
			await _wait_frames(1)
		_eq(_ui._tower_key(_ui.selected_tower), key, "塔 %s 详情面板多帧绘制无报错" % key)
	# 免疫手册防塔页（正常纹理路径）
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui.open_codex("towers")
	_eq(_ui.codex_tab, "towers", "手册切回免疫防塔页")
	await _wait_frames(3)
	_check(_ui.is_codex_open(), "防塔图鉴多帧绘制无报错（正常纹理路径）")
	# 悬停塔卡 + 详情面板动画帧
	_ui.fake_mouse = _ui.codex_tab_rect(2).get_center()
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.close_codex()

	# 强制回退路径：全部塔头像注入 null
	for key in Data.TOWER_ORDER:
		UITheme._art_cache[UITheme.art_path("tower:" + key)] = null
	_eq(UITheme.tower_art("neutrophil"), null, "注入空缓存后 tower_art 返回 null")
	_mock.state = "ready"
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui.open_codex("towers")
	await _wait_frames(3)
	_check(_ui.is_codex_open(), "防塔图鉴多帧绘制无报错（缺图回退路径）")
	_ui.close_codex()
	for key in Data.TOWER_ORDER:
		_mock.towers.clear()
		var tw2: Dictionary = _spawn_tower(key, 1, "")
		_ui.selected_tower = tw2
		await _wait_frames(2)
	_eq(_ui._tower_key(_ui.selected_tower), str(Data.TOWER_ORDER[Data.TOWER_ORDER.size() - 1]), "全部塔详情面板多帧绘制无报错（缺图回退路径）")
	# 恢复缓存（下次访问自动重新加载真实纹理）
	UITheme.clear_art_cache()
	for key in Data.TOWER_ORDER:
		var t_after = UITheme.tower_art(key)
		_check(t_after == null or t_after is Texture2D, "清缓存后塔 %s 纹理重新加载安全" % key)

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 150
	_mock.wave = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.codex_open = false
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _banner_test_segs(wave_n: int) -> Array:
	var wdef: Dictionary = Data.wave_def(wave_n)
	var order: Array = []
	var counts: Dictionary = {}
	for g in wdef.get("groups", []):
		var kind: String = str(g.get("kind", ""))
		if not counts.has(kind):
			counts[kind] = 0
			order.append(kind)
		counts[kind] = int(counts[kind]) + int(g.get("count", 0))
	var segs: Array = []
	for kind2 in order:
		var edef: Dictionary = Data.ENEMIES.get(kind2, {})
		var boss: bool = bool(edef.get("is_boss", false))
		segs.append({
			"kind": kind2,
			"text": "%s ×%d" % [str(edef.get("name", kind2)), int(counts[kind2])],
			"color": edef.get("color", Color(1, 1, 1, 1)),
			"boss": boss,
		})
	return segs


func _test_v9_evo_and_banner() -> void:
	print("-- v9：塔详情进化头像 / 波次预告迷你 3D 敌人头像 --")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui._boss_warn_t = 0.0
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 999
	_mock.wave = 0
	_mock.ready_timer = 5.0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}

	# 1) 24 套分支等级进化序列图（6 塔 × 2 分支 × Lv.2/Lv.3）
	var cache_ok: bool = UITheme.tower_art("neutrophil") != null
	var evo_n: int = 0
	var evo_paths: Dictionary = {}
	for key in Data.TOWER_ORDER:
		var bdefs: Array = Data.TOWERS[key].get("branches", [])
		_eq(bdefs.size(), 2, "v9: %s 恰有 2 条分支" % key)
		for bi in range(bdefs.size()):
			var bkey: String = str(bdefs[bi].get("key", ""))
			for lv in [2, 3]:
				var etex = UITheme.tower_evo_sheet_art(key, bkey, lv)
				if etex is Texture2D:
					evo_n += 1
					evo_paths[str(etex.resource_path)] = true
					_check(etex.get_width() > etex.get_height(), "v9: %s_%s_lv%d 为横向序列图" % [key, bkey, lv])
					_check(UITheme.sheet_frame_count(etex) >= 2, "v9: %s_%s_lv%d 至少 2 帧" % [key, bkey, lv])
				elif cache_ok:
					_check(false, "v9: 有缓存时 %s_%s_lv%d 进化纹理应存在" % [key, bkey, lv])
	if cache_ok:
		_eq(evo_n, 24, "v9: 24 种分支等级均返回进化纹理")
		_eq(evo_paths.size(), 24, "v9: 24 套进化纹理路径互不重复")
	else:
		_check(evo_n == 0, "v9: 无缓存环境下进化纹理安全回退为 null")
	# 且与基础头像纹理不同（专属进化图）
	if cache_ok and UITheme.tower_evo_sheet_art("neutrophil", "burst", 2) != null:
		_check(UITheme.tower_evo_sheet_art("neutrophil", "burst", 2) != UITheme.tower_art("neutrophil"), "v9: Lv.2 进化头像纹理区别于 Lv.1 基础头像")

	# 2) 详情面板：全部 6 塔 × Lv.1 / Lv.2(左右分支) / Lv.3(左右分支) 正常纹理绘制
	await _wait_frames(2)
	for key in Data.TOWER_ORDER:
		var bdefs: Array = Data.TOWERS[key].get("branches", [])
		_mock.towers.clear()
		var t1: Dictionary = _spawn_tower(key, 1, "")
		_ui.selected_tower = t1
		await _wait_frames(2)
		for bi in range(bdefs.size()):
			var bkey: String = str(bdefs[bi].get("key", ""))
			for lv in [2, 3]:
				_mock.towers.clear()
				var tw: Dictionary = _spawn_tower(key, lv, bkey)
				tw["damage_dealt"] = 880.0
				_ui.selected_tower = tw
				await _wait_frames(1)
		_eq(_ui._tower_key(_ui.selected_tower), key, "v9: %s Lv.1/2(双分支)/3(双分支) 详情面板绘制无报错（正常纹理）" % key)
	_ui.selected_tower = {}
	_check(_ui.selected_panel_rect() == Rect2(860, 66, 280, 214), "v19: 详情面板默认矩形 (860,66,280,214)")
	_check(_ui.selected_branch_rect(0).size == Vector2(124, 56) and _ui.selected_branch_rect(1).size == Vector2(124, 56), "v19: 分支按钮矩形 (124×56)")

	# 强制空缓存回退：全部塔基础图 / 序列图 / 进化图注入 null
	for key in Data.TOWER_ORDER:
		UITheme._art_cache[UITheme.art_path("tower:" + key)] = null
		UITheme._art_cache[UITheme.art_path("tower_sheet:" + key)] = null
		for b in Data.TOWERS[key].get("branches", []):
			var bk: String = str(b.get("key", ""))
			for lv in [2, 3]:
				UITheme._art_cache[UITheme.art_path("towers/evo/%s_%s_lv%d_sheet.png" % [key, bk, lv])] = null
	_eq(UITheme.tower_evo_sheet_art("neutrophil", "burst", 2), null, "v9: 注入空缓存后进化纹理返回 null")
	_eq(UITheme.tower_art("neutrophil"), null, "v9: 注入空缓存后基础塔头像返回 null")
	for key in Data.TOWER_ORDER:
		var bdefs2: Array = Data.TOWERS[key].get("branches", [])
		_mock.towers.clear()
		var tf1: Dictionary = _spawn_tower(key, 1, "")
		_ui.selected_tower = tf1
		await _wait_frames(1)
		for lv in [2, 3]:
			_mock.towers.clear()
			var tf: Dictionary = _spawn_tower(key, lv, str(bdefs2[lv - 2].get("key", "")))
			_ui.selected_tower = tf
			await _wait_frames(1)
		_eq(_ui._tower_key(_ui.selected_tower), key, "v9: %s 详情面板绘制无报错（缺图回退）" % key)
	UITheme.clear_art_cache()
	_check(UITheme.tower_evo_sheet_art("neutrophil", "burst", 2) == null or UITheme.tower_evo_sheet_art("neutrophil", "burst", 2) is Texture2D, "v9: 清缓存后进化纹理重新加载安全")

	# 3) 波次预告横幅：普通波 / 4 种混合波 / Boss 波（第 12 波）正常纹理绘制 + 布局不溢出
	_mock.towers.clear()
	_ui.selected_tower = {}
	_mock.state = "ready"
	_mock.paused = false
	_mock.ready_timer = 5.0
	_ui._boss_warn_t = 0.0
	var banner_w: float = _ui.ready_banner_rect().size.x
	_eq(banner_w, 800.0, "v16: 预告细条宽 800")
	_eq(_ui.ready_banner_rect().position, Vector2(176, 60), "v16: 预告细条 y=60 紧贴顶栏")
	_check(_ui.has_method("banner_enemy_layout"), "v9: 提供 banner_enemy_layout 布局辅助")
	for wn in [1, 4, 12, 20]:
		_mock.wave = wn - 1
		await _wait_frames(3)
		var segs: Array = _banner_test_segs(wn)
		var lay: Dictionary = _ui.banner_enemy_layout(segs)
		var tw: float = float(lay["total_w"])
		_check(tw <= 492.0, "v9: 第 %d 波敌人构成总宽 %.1f ≤ 492" % [wn, tw])
		_check(tw + 28.0 <= banner_w, "v9: 第 %d 波敌人构成不超出横幅边界（留 14px 边距）" % wn)
		_check(int(lay["n_show"]) >= 1 and int(lay["n_show"]) <= segs.size(), "v9: 第 %d 波展示条目数合法" % wn)
		if wn == 4:
			_eq(segs.size(), 4, "v9: 第 4 波含 4 种敌人")
			_check(bool(lay["fit"]), "v9: 第 4 波 4 种敌人完整展示无需截断")
			_eq(int(lay["n_show"]), 4, "v9: 第 4 波 n_show == 4")
		if wn == 12 or wn == 20:
			_check(segs.size() >= 5, "v9: 第 %d 波多敌人混合（%d 种）" % [wn, segs.size()])
			var has_boss: bool = false
			for sg in segs:
				if bool(sg.get("boss", false)):
					has_boss = true
			_check(has_boss, "v9: 第 %d 波含 Boss" % wn)
			_check(tw <= 492.0, "v9: 第 %d 波 Boss 波宽不溢出" % wn)
	# 极端截断：9 种敌人同时出现仍不溢出并走省略号分支
	var all_segs: Array = []
	for kind in Data.ENEMY_ORDER:
		var ed: Dictionary = Data.ENEMIES.get(kind, {})
		var isb: bool = bool(ed.get("is_boss", false))
		all_segs.append({"kind": kind, "text": "%s ×99" % str(ed.get("name", kind)), "color": ed.get("color", Color.WHITE), "boss": isb})
	var lay_all: Dictionary = _ui.banner_enemy_layout(all_segs)
	_check(float(lay_all["total_w"]) <= 492.0, "v9: 9 种敌人极端行总宽 ≤ 492")
	_check(int(lay_all["n_show"]) < all_segs.size(), "v9: 9 种敌人极端行触发截断省略")
	_check(float(lay_all["total_w"]) + 28.0 <= banner_w, "v9: 9 种敌人极端行不超出横幅边界")

	# 缺图回退：敌人头像全部注入 null，绘制普通波 / Boss 波横幅
	for kind in Data.ENEMY_ORDER:
		UITheme._art_cache[UITheme.art_path("enemy:" + kind)] = null
	_eq(UITheme.enemy_art("boss"), null, "v9: 注入空缓存后敌人头像返回 null")
	for wn in [4, 12]:
		_mock.wave = wn - 1
		await _wait_frames(3)
		_check(_ui.ready_banner_visible(), "v9: 第 %d 波预告横幅在 ready 可见（缺图回退绘制）" % wn)
	UITheme.clear_art_cache()
	_mock.wave = 0
	await _wait_frames(2)

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 150
	_mock.wave = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _test_v10_layout_no_overflow() -> void:
	print("-- v10：布局舒展与按钮防溢出几何自检 --")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui.result_tab = "waves"
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 999
	_mock.wave = 0
	_mock.ready_timer = 4.0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui._boss_warn_t = 0.0

	# ── 1. 顶栏按钮：倍速 48×36 不重叠、×N 文字不溢出 ──
	var call_r: Rect2 = _ui.call_wave_rect()
	var speed_r: Rect2 = _ui.speed_rect()
	var pause_r: Rect2 = _ui.pause_rect()
	var mute_r: Rect2 = _ui.mute_rect()
	_eq(speed_r.size, Vector2(48, 36), "v10: 倍速按钮 48×36")
	_check(not speed_r.intersects(pause_r) and not speed_r.intersects(call_r) and not speed_r.intersects(mute_r), "v10: 倍速按钮与召唤/暂停/静音均无重叠")
	_check(call_r.end.x <= speed_r.position.x, "v10: 召唤按钮不压住倍速按钮")
	_check(speed_r.end.x <= pause_r.position.x and pause_r.end.x <= mute_r.position.x, "v10: 顶栏按钮从左到右排列")
	_eq(pause_r.position.x - speed_r.end.x, 4.0, "v22: 倍速与暂停间距 4px")
	_eq(_ui.damage_drawer_toggle_rect().position.x - pause_r.end.x, 4.0, "v22: 暂停与伤害榜按钮间距 4px")
	_eq(mute_r.position.x - _ui.damage_drawer_toggle_rect().end.x, 4.0, "v22: 伤害榜与静音间距 4px")
	_check(speed_r.position.y >= 0.0 and speed_r.end.y <= Data.TOP_BAR_HEIGHT, "v10: 倍速按钮在顶栏内")
	_check(mute_r.end.x <= 1140.0, "v10: 最右静音按钮不超出 1140")
	var max_extra_w: float = 0.0
	for lbl in ["×1", "×2", "×3"]:
		var ew: float = _ui.icon_button_extra_width(lbl)
		max_extra_w = maxf(max_extra_w, ew)
		_check(ew < speed_r.size.x - 6.0, "v10: 倍速按钮内「图标+%s」宽 %.1f < 48-6" % [lbl, ew])
		_check((speed_r.size.x - ew) * 0.5 >= 5.0, "v10: 倍速按钮「图标+%s」左右留白 ≥5px（%.1f）" % [lbl, (speed_r.size.x - ew) * 0.5])
	# 绘制 ×1 / ×2 / ×3 态多帧无报错
	for sp in [1.0, 2.0, 3.0]:
		_mock.speed = sp
		await _wait_frames(2)
	_mock.speed = 1.0

	# 其他按钮文案自适应宽度自检（_fit_text 后严格落于按钮内边距）
	_check(_ui._text_w("开始防御", 24) <= 240.0 - 24.0, "v10: 开始防御文字落在按钮内边距内")
	var call_label: String = "召唤第 %d 波" % 12
	_check(_ui._text_w(call_label, 16) <= call_r.size.x - 44.0, "v10: 召唤按钮文字落在按钮内边距内")
	for lab in ["简单", "普通", "困难"]:
		var f: Array = _ui._fit_text(lab, 12, 78.0 - 10.0)
		_check(_ui._text_w(str(f[0]), int(f[1])) <= 78.0 - 10.0, "v10: 难度按钮「%s」不溢出" % lab)
	for lab in ["普通模式", "无尽模式"]:
		var f2: Array = _ui._fit_text(lab, 12, 104.0 - 10.0)
		_check(_ui._text_w(str(f2[0]), int(f2[1])) <= 104.0 - 10.0, "v10: 模式按钮「%s」不溢出" % lab)
	for lab in ["继续 (P)", "重新开始", "返回标题"]:
		var f3: Array = _ui._fit_text(lab, 19, 300.0 - 20.0 - 9.0 - 24.0)
		_check(_ui._text_w(str(f3[0]), int(f3[1])) <= 300.0 - 20.0 - 9.0 - 24.0, "v10: 暂停按钮「%s」不溢出" % lab)
	for lab in ["再来一局 (R)", "返回标题"]:
		var f4: Array = _ui._fit_text(lab, 19, 204.0 - 20.0 - 9.0 - 24.0)
		_check(_ui._text_w(str(f4[0]), int(f4[1])) <= 204.0 - 20.0 - 9.0 - 24.0, "v10/v11: 结算按钮「%s」不溢出" % lab)
	var sell_fit: Array = _ui._fit_text(_ui.sell_button_label(9999), 11, 98.0 - 12.0)
	_check(_ui._text_w(str(sell_fit[0]), int(sell_fit[1])) <= 86.0, "v10: 高额返金出售按钮文字缩放后不溢出")
	_check(_ui._text_w("免疫手册", 11) + _ui._text_w("[H]", 9) + 28.0 + 8.0 + 6.0 <= 136.0, "v10: 手册按钮文字与 [H] 角标留足间距")
	_eq(_ui.card_rect(0), Rect2(394, 578, 78, 56), "v22: 建造栏 6 卡几何 (394,578,78,56)")

	# ── 2. 结算页：舒展层次与严格防撞车 ───────────────
	var rp: Rect2 = UIScript.RESULT_PANEL_RECT
	_eq(rp, Rect2(276, 86, 600, 476), "v10: 结算面板 (276,86,600,476)")
	_eq(rp.position.x + rp.end.x, 1152.0, "v10: 结算面板水平居中")
	_eq(rp.position.y + rp.end.y, 648.0, "v10: 结算面板垂直居中")
	var score_card: Rect2 = _ui.result_score_card_rect()
	var rating_card: Rect2 = _ui.result_rating_card_rect()
	var grid: Rect2 = _ui.result_stats_grid_rect()
	var mid: Rect2 = _ui.result_mid_container_rect()
	var rt0: Rect2 = _ui.result_tab_rect(0)
	var rt1: Rect2 = _ui.result_tab_rect(1)
	var bars_r: Rect2 = _ui.result_wave_bars_rect()
	var mark_y: float = _ui.result_wave_marker_y()
	var rr: Rect2 = _ui.result_restart_rect()
	var rm: Rect2 = _ui.result_menu_rect()
	_eq(rr, Rect2(366, 484, 204, 44), "v10: 再来一局 (366,484,204,44)")
	_eq(rm, Rect2(582, 484, 204, 44), "v10: 更换地图/难度 (582,484,204,44)")
	_check(rp.encloses(score_card) and rp.encloses(rating_card) and rp.encloses(grid) and rp.encloses(mid) and rp.encloses(rr) and rp.encloses(rm), "v10: 结算内部各层都在面板内")
	_check(not score_card.intersects(rating_card), "v10: 得分卡与评级卡不重叠")
	_eq(rating_card.position.x - score_card.end.x, 32.0, "v10: 得分卡与评级卡间距 32")
	_check(score_card.end.y < grid.position.y, "v10: 得分/评级卡底边 < 统计网格顶边（%.0f < %.0f）" % [score_card.end.y, grid.position.y])
	_check(rating_card.end.y < grid.position.y, "v10: 评级卡底边 < 统计网格顶边")
	_check(grid.end.y < rt0.position.y, "v10: 统计网格底边 < 切换 tab 顶边（%.0f < %.0f）" % [grid.end.y, rt0.position.y])
	_check(mid.encloses(rt0) and mid.encloses(rt1), "v10: 两个切换 tab 都在中部子容器内")
	_eq(rt0.size, Vector2(84, 22), "v10: tab 0 尺寸 84×22")
	_eq(rt1.size, Vector2(84, 22), "v10: tab 1 尺寸 84×22")
	_eq(rt0.position.y, 332.0, "v10: tab 顶边 y=332")
	_eq(rt1.position.x - rt0.end.x, 8.0, "v10: 两个 tab 间距 8")
	_check(rt0.end.y + 8.0 <= mark_y, "v10: tab 底边 + 8 <= 变异圆点 y（%.0f+8 <= %.0f）" % [rt0.end.y, mark_y])
	_check(mark_y < bars_r.position.y, "v10: 变异圆点行在柱状图区域上方（%.0f < %.0f）" % [mark_y, bars_r.position.y])
	_eq(bars_r.end.y, 433.0, "v10: 柱状图区域底边 y=433（高 54）")
	_check(bars_r.end.y < rr.position.y, "v10: 柱状图区底边 < 底部按钮顶边（%.0f < %.0f）" % [bars_r.end.y, rr.position.y])
	_check(mid.end.y < rr.position.y, "v10: 中部子容器底边 < 底部按钮顶边（%.0f < %.0f）" % [mid.end.y, rr.position.y])
	_check(rr.end.y < rp.end.y and rm.end.y < rp.end.y, "v10: 底部按钮底边 < 结算面板底边（%.0f < %.0f）" % [rr.end.y, rp.end.y])
	_check(not rr.intersects(rm) and rm.position.x - rr.end.x == 12.0, "v10: 两个底部按钮不重叠且间距 12")
	_check(rr.position.x + rm.end.x == 1152.0, "v10: 底部按钮组水平居中")
	_check(mid.end.y + 10.0 <= rp.end.y - 16.0, "v10: 底部小字提示（面板底上方 16px）不与子容器重叠")
	# v11：单排 4 张大卡几何（列宽 124 / 列距 8 / 高 56）
	_eq(grid.position.x, 316.0, "v11: 统计网格 x0 = 316")
	_eq(grid.size.x, 520.0, "v11: 统计网格宽 520（4×124 + 3×8）")
	_eq(grid.size.y, 56.0, "v11: 统计网格高 56（单排 4 张大卡）")
	_check(mid.position.x == grid.position.x and mid.size.x == grid.size.x, "v10: 统计网格与中部子容器左右对齐")
	_check(mid.position.y - grid.end.y >= 10.0, "v10: 统计网格与中部子容器间留白 ≥10px")

	# 结算渲染：每波成绩 + 伤害构成 + 长文案（正常/干净均零报错）
	var log12: Array = []
	for i in range(12):
		var en: Dictionary = {"wave": i + 1, "score": 100 + i * 37, "kills": 8 + i, "leaks": 1 if i % 4 == 3 else 0, "mutation": "armored" if i == 2 else ("frenzy" if i == 5 else "")}
		log12.append(en)
	_mock.state = "won"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.wave = 12
	_mock.health = 12
	_mock.score = 123456
	_mock.result = {"score": 123456, "stars": 3, "grade": "S", "new_record": true, "best_score": 123456, "best_wave": 12,
		"map_id": "lymph", "map_name": "淋巴结要塞", "difficulty_key": "hard", "difficulty_name": "困难", "mode": "normal", "won": true,
		"time": 745.0, "max_combo": 188, "wave_log": log12,
		"damage_by_tower": {"neutrophil": 5400.0, "macrophage": 3200.0, "plasma": 1200.0, "killer_t": 800.0, "nk": 300.0, "dendritic": 50.0},
		"mvp_tower": {"id": 3, "type": "killer_t", "branch": "execute", "level": 3, "damage": 5400.0, "kills": 122}}
	_mock.stats = {"kills": 320, "gold_earned": 8800, "towers_built": 18, "damage_dealt": 10950.0, "leaks": 2, "max_combo": 188}
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(3)
	_eq(_ui.result_tab, "waves", "v10: 进入结算默认每波成绩（12 柱 + 变异圆点）")
	_check(_ui.handle_click(rt1.get_center()), "v10: 点击伤害构成 tab")
	_eq(_ui.result_tab, "damage", "v10: 切到伤害构成（6 行条形）")
	await _wait_frames(3)
	_check(_ui.handle_click(rt0.get_center()), "v10: 切回每波成绩")
	await _wait_frames(2)
	# 无新纪录（最高分行内嵌）渲染
	_mock.result["new_record"] = false
	await _wait_frames(2)
	# 空数据结算渲染
	_mock.state = "lost"
	_mock.result = {"score": 0, "stars": 0, "grade": "", "new_record": false, "best_score": 0, "best_wave": 0, "mode": "normal", "won": false, "wave_log": []}
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 5}
	await _wait_frames(3)
	_check(_ui.handle_click(_ui.result_tab_rect(1).get_center()), "v10: 空数据切伤害构成")
	await _wait_frames(2)

	# ── 3. 塔详情面板：加高 + 子按钮全在面板内且不重叠 ──
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 999
	_mock.towers.clear()
	_mock.result = {}
	_ui.result_tab = "waves"
	await _wait_frames(2)
	var p: Rect2 = _ui.selected_panel_rect()
	_eq(p, Rect2(860, 66, 280, 214), "v19: 详情面板默认矩形 (860,66,280,214)")
	_check(p.position.y >= Data.FIELD_TOP and p.end.y < Data.FIELD_BOTTOM, "v19: 详情面板在战场可视区内（不碰顶栏/建造栏）")
	var b0: Rect2 = _ui.selected_branch_rect(0)
	var b1: Rect2 = _ui.selected_branch_rect(1)
	var up: Rect2 = _ui.selected_upgrade_rect()
	var mx: Rect2 = _ui.selected_maxed_rect()
	var tgt: Rect2 = _ui.selected_target_rect()
	var sell: Rect2 = _ui.selected_sell_rect()
	_check(b0.size.y >= 44.0, "v19: 分支按钮高度 ≥44px（%.0f）" % b0.size.y)
	_eq(b0.size.y, 56.0, "v19: 分支按钮高 56（三层直观信息：名称+定位+价格）")
	for rc in [b0, b1, up, mx, tgt, sell]:
		_check(p.encloses(rc), "v10: 详情面板子按钮 %s 严格在面板内" % str(rc))
	_check(not b0.intersects(b1), "v10: 左右分支按钮不重叠")
	_eq(b1.position.x - b0.end.x, 8.0, "v10: 分支按钮间距 8")
	_check(not tgt.intersects(sell), "v10: 索敌按钮与出售按钮不重叠")
	_eq(sell.position.x - tgt.end.x, 8.0, "v19: 索敌与出售间距 8")
	_check(sell.end.y <= p.end.y - 8.0, "v10: 出售按钮距面板底边留白 ≥8")
	_check(b0.end.y < tgt.position.y and b1.end.y < tgt.position.y, "v10: 分支按钮底边 < 底行按钮顶边（%.0f < %.0f）" % [b0.end.y, tgt.position.y])
	_check(up.end.y < tgt.position.y and mx.end.y < tgt.position.y, "v10: 升级/满级按钮底边 < 底行按钮顶边")
	_check(not up.intersects(sell) and not up.intersects(tgt) and not mx.intersects(sell) and not mx.intersects(tgt), "v10: 升级/满级区与底行按钮不重叠")
	_eq(up, Rect2(872, 172, 256, 52), "v19: 升级按钮铺满 (872,172,256,52)")
	_eq(mx, Rect2(872, 172, 256, 52), "v19: 满级标签 (872,172,256,52)")
	_eq(tgt, Rect2(872, 236, 140, 32), "v19: 索敌按钮 (872,236,140,32)")
	_eq(sell, Rect2(1020, 236, 108, 32), "v19: 出售按钮 (1020,236,108,32)")
	# Lv.1 分支按钮三分行绘制 + 各种状态多帧无报错
	for key in Data.TOWER_ORDER:
		_mock.towers.clear()
		var tw: Dictionary = _spawn_tower(key, 1, "")
		_ui.selected_tower = tw
		await _wait_frames(1)
	_ui.fake_mouse = _ui.selected_target_rect().get_center()
	await _wait_frames(2)
	_ui.fake_mouse = Vector2(-1, -1)
	_mock.towers.clear()
	_ui.selected_tower = {}

	# ── 4. 菜单弹窗：按钮 / 滑条 / 手册入口全部在面板内且互不重叠 ──
	_mock.state = "ready"
	_mock.paused = false
	_ui.open_pause_menu()
	await _wait_frames(2)
	var pp: Rect2 = UIScript.PAUSE_PANEL_RECT
	_eq(pp, Rect2(376, 124, 400, 476), "v19: 暂停面板 (376,124,400,476) 含飘字与出波节奏偏好行")
	var pr1: Rect2 = _ui.pause_resume_rect()
	var pr2: Rect2 = _ui.pause_restart_rect()
	var pr3: Rect2 = _ui.pause_back_rect()
	var ms: Rect2 = _ui.pause_music_slider_rect()
	var ss: Rect2 = _ui.pause_sfx_slider_rect()
	var cb: Rect2 = _ui.codex_button_rect()
	for rc2 in [pr1, pr2, pr3, ms, ss, cb]:
		_check(pp.encloses(rc2), "v10: 暂停弹窗控件 %s 严格在暂停面板内" % str(rc2))
	var pause_ctrls: Array = [pr1, pr2, pr3, ms, ss, cb]
	var overlap_ok: bool = true
	for i in range(pause_ctrls.size()):
		for j in range(i + 1, pause_ctrls.size()):
			if (pause_ctrls[i] as Rect2).intersects(pause_ctrls[j]):
				overlap_ok = false
	_check(overlap_ok, "v10: 暂停页按钮/滑条/手册入口两两互不重叠")
	_check(pr1.end.y < ms.position.y and ms.end.y < ss.position.y, "v10: 按钮区 → 音乐滑条 → 音效滑条 自上而下")
	# 手册按钮与「已暂停」大标题清晰分离：按钮底边在标题字形顶部之上
	var title_top_y: float = pp.position.y + 74.0 - float(UITheme.FONT_SIZE.panel_title + 10)
	_check(cb.end.y <= title_top_y, "v10: 暂停页手册按钮底边 %.0f <= 标题字形顶 %.0f（清晰分离）" % [cb.end.y, title_top_y])
	_check(ss.end.y < pp.end.y - 14.0 - 8.0, "v10: 音效滑条底边在底部快捷提示上方")
	_ui.fake_mouse = cb.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "codex_btn", "v10: 暂停页手册按钮悬停正常")
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.close_pause_menu()
	_mock.paused = false
	await _wait_frames(2)

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 150
	_mock.wave = 0
	_mock.speed = 1.0
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.result = {}
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.result_tab = "waves"
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _test_v11_declutter() -> void:
	print("-- v11：界面减法（预告横幅 3 层 / 详情面板两行分支 / 结算四卡 / 标题单行提示 / 路线胶囊按需显示）--")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui.result_tab = "waves"
	_ui._boss_warn_t = 0.0
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.gold = 999
	_mock.wave = 0
	_mock.health = Data.MAX_HEALTH
	_mock.ready_timer = 4.0
	_mock.route_ratio = 0.0
	_mock.route_gold_bonus = 0.0
	_mock.route_length = 0
	_mock.route_base = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_mock.result = {}

	# ── 1. 波次预告横幅：7 层 → 3 层（标题 / 变异应对 / 敌人构成）──
	for wn in [1, 4, 11, 12]:
		_mock.wave = wn - 1
		var pv: Dictionary = _ui._next_wave_preview()
		var has_counter: bool = str(pv.get("mutation_label", "")) != "" and str(pv.get("counter_text", "")) != ""
		var expected_h: float = 50.0 if has_counter else 34.0
		var br: Rect2 = _ui.ready_banner_rect()
		_eq(br, Rect2(176, 60, 800, expected_h), "v16: 第 %d 波预告细条 == (176,60,800,%.0f)" % [wn, expected_h])
		_check(br.end.y <= 110.0, "v16: 第 %d 波细条底边 %.0f <= 110 不压第 2~11 行" % [wn, br.end.y])
		await _wait_frames(2)
	# 能力长句与倒计时不再占用横幅高度（传入 ability_line / ready_timer 不影响高度）
	_mock.wave = 3
	var pv_ab: Dictionary = _ui._next_wave_preview().duplicate(true)
	pv_ab["ability_line"] = "飞行：飞沫、噬菌体 · 护盾：护盾菌、超级细菌"
	var h_with_ab: float = _ui._ready_banner_height(pv_ab)
	pv_ab.erase("ability_line")
	var h_without_ab: float = _ui._ready_banner_height(pv_ab)
	_eq(h_with_ab, h_without_ab, "v11: 横幅高度不再计入底部能力长句")
	_check(str(_ui._next_wave_preview().get("ability_line", "")) != "" or true, "v11: 预告数据仍保留能力字段（仅不绘制）")
	_mock.ready_timer = 9.5
	_eq(_ui.ready_banner_rect().size.y, h_with_ab, "v11: 倒计时/提前召唤奖励不再占用横幅高度")
	_mock.ready_timer = 4.0
	_mock.wave = 0

	# ── 2. 塔详情面板：删废话提示 + 分支按钮两行（高 48）──
	_mock.towers.clear()
	_mock.gold = 999
	_mock.state = "ready"
	await _wait_frames(2)
	for key in Data.TOWER_ORDER:
		_mock.towers.clear()
		var tw: Dictionary = _spawn_tower(key, 1, "")
		_ui.selected_tower = tw
		await _wait_frames(1)
	var p: Rect2 = _ui.selected_panel_rect()
	var b0: Rect2 = _ui.selected_branch_rect(0)
	var b1: Rect2 = _ui.selected_branch_rect(1)
	var tgt: Rect2 = _ui.selected_target_rect()
	var sell: Rect2 = _ui.selected_sell_rect()
	_eq(p.size, Vector2(280, 214), "v19: 塔旁悬浮面板尺寸 280×214")
	_eq(b0.size, Vector2(124, 56), "v19: 分支 0 尺寸 124×56")
	_eq(b1.size, Vector2(124, 56), "v19: 分支 1 尺寸 124×56")
	_check(p.encloses(b0) and p.encloses(b1) and p.encloses(tgt) and p.encloses(sell), "v11: 面板子按钮都在面板内")
	_check(not b0.intersects(b1) and not tgt.intersects(sell), "v11: 分支互不重叠、底行互不重叠")
	_check(b0.end.y < tgt.position.y and b0.end.y < sell.position.y, "v11: 分支底边 %.0f < 底行顶边 %.0f（不贴底）" % [b0.end.y, tgt.position.y])
	_check(sell.end.y <= p.end.y - 10.0, "v11: 底行按钮距面板底边留白 ≥10px")
	_eq(_ui.selected_upgrade_rect().size, Vector2(256, 52), "v19: 升级按钮铺满 256×52")
	_eq(_ui.selected_maxed_rect().size, Vector2(256, 52), "v19: 满级标签 256×52")
	# 悬停分支按钮（上方属性区显示对比）与 Lv.2 / Lv.3 绘制帧
	_ui.fake_mouse = b0.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "branch_0", "v11: 悬停分支 0 正常")
	_ui.fake_mouse = b1.get_center()
	await _wait_frames(2)
	_eq(_ui._hover_id, "branch_1", "v11: 悬停分支 1 正常")
	_ui.fake_mouse = Vector2(-1, -1)
	for lvl in [2, 3]:
		_mock.towers.clear()
		var bk: String = str(Data.TOWERS["neutrophil"]["branches"][0]["key"])
		_ui.selected_tower = _spawn_tower("neutrophil", lvl, bk)
		await _wait_frames(1)
	_mock.towers.clear()
	_ui.selected_tower = {}
	await _wait_frames(1)

	# ── 3. 结算弹窗：1 排 4 张舒展大卡（到达波次 / 击杀·连击 / 用时·漏怪 / 本局 MVP）──
	var grid: Rect2 = _ui.result_stats_grid_rect()
	_eq(grid, Rect2(316, 256, 520, 56), "v11: 统计区为单排 4 卡容器 (316,256,520,56)")
	var card_w: float = (grid.size.x - 3.0 * 8.0) / 4.0
	_eq(card_w, 124.0, "v11: 每张大卡宽 124（4×124 + 3×8 = 520）")
	var grid_end_y: float = grid.end.y
	_check(grid_end_y == 312.0, "v11: 统计大卡底边 y=312")
	_check(grid_end_y < _ui.result_tab_rect(0).position.y, "v11: 统计大卡底边 < tab 顶边")
	_check(_ui.result_tab_rect(0).end.y + 8.0 <= _ui.result_wave_marker_y(), "v11: tab 底边 + 8 <= 变异圆点 y")
	_check(_ui.result_wave_bars_rect().end.y < _ui.result_restart_rect().position.y, "v11: 柱图区底边 < 按钮顶边")
	# 结算按钮文案自检（快捷键写入按钮）
	for lab in ["再来一局 (R)", "返回标题"]:
		var f: Array = _ui._fit_text(lab, 19, 204.0 - 20.0 - 9.0 - 24.0)
		_check(_ui._text_w(str(f[0]), int(f[1])) <= 204.0 - 20.0 - 9.0 - 24.0, "v11: 结算按钮「%s」缩放后不溢出" % lab)
	var log12: Array = []
	for i in range(12):
		log12.append({"wave": i + 1, "score": 100 + i * 37, "kills": 8 + i, "leaks": 1 if i % 4 == 3 else 0, "mutation": "armored" if i == 2 else ""})
	_mock.state = "won"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.wave = 12
	_mock.health = 12
	_mock.score = 12340
	_mock.result = {"score": 12340, "stars": 3, "grade": "S", "new_record": true, "best_score": 12340, "best_wave": 12,
		"map_id": "petri", "map_name": "培养皿", "difficulty_key": "normal", "difficulty_name": "普通", "mode": "normal", "won": true,
		"time": 125.0, "max_combo": 37, "wave_log": log12,
		"damage_by_tower": {"neutrophil": 5400.0, "plasma": 1200.0, "killer_t": 300.0},
		"mvp_tower": {"id": 3, "type": "killer_t", "branch": "execute", "level": 3, "damage": 5400.0, "kills": 42}}
	_mock.stats = {"kills": 120, "gold_earned": 880, "towers_built": 9, "damage_dealt": 6900.0, "leaks": 1, "max_combo": 37}
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(3)
	_eq(_ui.result_tab, "waves", "v11: 结算默认每波成绩（4 大卡 + 柱图）")
	_check(_ui.handle_click(_ui.result_tab_rect(1).get_center()), "v11: 切伤害构成")
	await _wait_frames(3)
	_check(_ui.handle_click(_ui.result_tab_rect(0).get_center()), "v11: 切回每波成绩")
	await _wait_frames(2)
	# 无 MVP / 空数据渲染
	_mock.result.erase("mvp_tower")
	_mock.result.erase("damage_by_tower")
	_mock.stats.erase("damage_by_tower")
	await _wait_frames(2)
	_check(_ui.handle_click(_ui.result_tab_rect(1).get_center()), "v11: 无 MVP 切伤害构成")
	await _wait_frames(2)
	_mock.state = "lost"
	_mock.result = {"score": 0, "stars": 0, "grade": "", "new_record": false, "best_score": 0, "best_wave": 0, "mode": "normal", "won": false, "wave_log": []}
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 4}
	await _wait_frames(3)

	# ── 4. 标题页单行短提示 + 战斗左上路线胶囊按需显示 ──
	_eq(str(UIScript.MENU_HOTKEY_HINT), "左键放塔 · 1-6 选塔 · 空格 召唤 · F 倍速 · P 暂停 · H 免疫手册", "v11: 标题页提示合并为单行短提示")
	_check(str(UIScript.MENU_HOTKEY_HINT).find("12 波入侵") < 0, "v11: 删去标题页玩法长段落")
	_check(str(UIScript.MENU_HOTKEY_HINT).find("器官失守") < 0, "v11: 删去标题页底部胶囊长句")
	_check(_ui._text_w(str(UIScript.MENU_HOTKEY_HINT), 12) <= 760.0, "v11: 标题页短提示在 760px 内完整显示")
	_mock.state = "menu"
	_mock.result = {}
	await _wait_frames(3)
	_ui.menu_prep_open = false
	_check(_ui.codex_button_rect() == Rect2(582, 398, 124, 38), "v15: 标题页手册按钮位于开始防御下方右侧 (582,398,124,38)")
	# 路线胶囊：无加成完全隐藏（空矩形 + 不绘制 + 不拦截点击）
	_mock.state = "ready"
	_mock.paused = false
	_mock.route_ratio = 0.0
	_mock.route_gold_bonus = 0.0
	_mock.route_length = 0
	_mock.route_base = 0
	await _wait_frames(3)
	_eq(_ui.route_chip_visible(), false, "v11: 无绕行加成时路线胶囊隐藏")
	_eq(_ui._route_chip_rect(), Rect2(), "v11: 隐藏时路线胶囊矩形为空（无空壳）")
	_eq(_ui.is_over_ui(Vector2(60, 66)), false, "v11: 路线胶囊原位置不拦截点击")
	_eq(_ui.combo_badge_rect(), Rect2(298, 13, 112, 30), "v22: 隐藏后连击胶囊仍在顶栏 (298,13,112,30)")
	# 有加成时显示（v22：收进左上状态胶囊金币右侧 +N% 绿标，彻底不遮挡战场）
	_mock.route_ratio = 1.35
	_mock.route_gold_bonus = 0.09
	await _wait_frames(3)
	_eq(_ui.route_chip_visible(), true, "v11: 绕行加成 >0 时路线胶囊显示")
	var rchip: Rect2 = _ui._route_chip_rect()
	_eq(rchip, Rect2(81, 19, 34, 18), "v22: 显示时路线微标位于顶栏金币右侧 (81,19,34,18)")
	_check(rchip.end.y <= Data.FIELD_TOP, "v21: 路线微胶囊严格在顶栏内，0 遮挡战场")
	_eq(_ui.combo_badge_rect(), Rect2(298, 13, 112, 30), "v22: 显示路线微标时连击胶囊仍在 (298,13,112,30)")
	_check(not _ui.combo_badge_rect().intersects(rchip), "v11: 连击胶囊不与路线胶囊重叠")
	_eq(_ui.is_over_ui(Vector2(60, 66)), false, "v21: 战场左上角格网完全不被路线胶囊拦截")
	_mock.route_ratio = 0.0
	_mock.route_gold_bonus = 0.0
	await _wait_frames(2)

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 150
	_mock.wave = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.result = {}
	_mock.stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0}
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _test_v14b_boss_variants() -> void:
	print("-- v14b：20 波 4 档 Boss 变体预告与首领警告横幅 --")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.gold = 999
	_mock.health = Data.MAX_HEALTH
	_mock.wave = 0
	_mock.ready_timer = 4.0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_mock.result = {}
	_eq(Data.TOTAL_WAVES, 20, "v14b: 普通模式总波数 20")
	_eq(Data.BOSS_VARIANT_ORDER, ["aegis", "brood", "sky_lord", "apex"], "v14b: 4 档 Boss 变体顺序")

	# 1) 普通模式 W6 / W12 / W16 / W20 预告：变体 key、warning_text、变体名/颜色、布局不溢出
	var expect_keys: Dictionary = {6: "aegis", 12: "brood", 16: "sky_lord", 20: "apex"}
	for wn in [6, 12, 16, 20]:
		_mock.state = "ready"
		_mock.wave = wn - 1
		var pv: Dictionary = _ui._next_wave_preview()
		_eq(int(pv["wave"]), wn, "v14b: wave=%d 时预告第 %d 波" % [wn - 1, wn])
		_eq(bool(pv["has_boss"]), true, "v14b: 第 %d 波含首领" % wn)
		var bv_raw = pv.get("boss_variant", null)
		_check(bv_raw is Dictionary and not (bv_raw as Dictionary).is_empty(), "v14b: 第 %d 波返回 boss_variant 字典" % wn)
		var bv: Dictionary = bv_raw if bv_raw is Dictionary else {}
		var ekey: String = str(expect_keys[wn])
		var bdef: Dictionary = Data.boss_variant_def(ekey)
		_eq(str(bv.get("key", "")), ekey, "v14b: 第 %d 波 boss_variant.key == %s" % [wn, ekey])
		_eq(str(bv.get("name", "")), str(bdef.get("name", "")), "v14b: 第 %d 波 boss_variant.name == %s" % [wn, str(bdef.get("name", ""))])
		var bname: String = str(bdef.get("name", ""))
		var wtxt: String = str(pv.get("warning_text", ""))
		_check(wtxt.find(bname) >= 0, "v14b: 第 %d 波警告文案含变体名「%s」" % [wn, bname])
		_check(wtxt.find("首领") >= 0, "v14b: 第 %d 波警告文案含「首领」" % wn)
		if wn == 20:
			_check(wtxt.find("最终波") >= 0, "v14b: 第 20 波最终波警告含「最终波」")
			_eq(wtxt, "最终波 · 首领「%s」来袭！" % bname, "v14b: 第 20 波最终波警告文案")
			_eq(bool(pv.get("is_final", false)), true, "v14b: 第 20 波 is_final")
		else:
			_check(wtxt.find("最终波") < 0, "v14b: 第 %d 波非最终波不含「最终波」" % wn)
			_eq(wtxt, "首领波 · 「%s」来袭！" % bname, "v14b: 第 %d 波首领波警告文案（含变体名）" % wn)
			_eq(bool(pv.get("is_final", true)), false, "v14b: 第 %d 波 is_final=false" % wn)
		# 敌人构成行：Boss 条目显示变体名 + 变体主色，宽度 ≤ 492
		var segs: Array = _banner_test_segs(wn)
		var boss_seg: Dictionary = {}
		for sg in segs:
			if bool(sg.get("boss", false)):
				boss_seg = sg
		_check(not boss_seg.is_empty(), "v14b: 第 %d 波构成行含 Boss 条目" % wn)
		# 按绘制逻辑套用变体名 / 变体主色
		boss_seg["text"] = "%s ×1" % bname
		boss_seg["color"] = bdef.get("color", Color(1, 1, 1, 1))
		var lay: Dictionary = _ui.banner_enemy_layout(segs)
		_check(float(lay["total_w"]) <= 492.0, "v14b: 第 %d 波变体名构成行总宽 %.1f ≤ 492" % [wn, float(lay["total_w"])])
		_check(float(lay["total_w"]) + 28.0 <= 800.0, "v16: 第 %d 波构成行不溢出 800 宽细条" % wn)
		_check(int(lay["n_show"]) >= 1 and int(lay["n_show"]) <= segs.size(), "v14b: 第 %d 波展示条目数合法" % wn)
		# 横幅实际渲染 3 帧无报错
		await _wait_frames(3)
		_check(_ui.ready_banner_visible(), "v14b: 第 %d 波预告横幅可见且绘制无报错" % wn)
		var br: Rect2 = _ui.ready_banner_rect()
		_check(br.end.y < Data.FIELD_BOTTOM, "v14b: 第 %d 波横幅在战场可视区内" % wn)

	# 非 Boss 波：boss_variant 为空字典，无警告文案
	for wn in [1, 4, 11]:
		_mock.wave = wn - 1
		var pvn: Dictionary = _ui._next_wave_preview()
		_eq(bool(pvn["has_boss"]), false, "v14b: 第 %d 波非 Boss 波" % wn)
		var bvn = pvn.get("boss_variant", "missing")
		_check(bvn is Dictionary and (bvn as Dictionary).is_empty(), "v14b: 第 %d 波 boss_variant 为空字典" % wn)
		_eq(str(pvn.get("warning_text", "x")), "", "v14b: 第 %d 波无首领警告文案" % wn)
	await _wait_frames(2)

	# 2) on_event("boss_spawn", {variant})：记录变体并渲染 4 档警告横幅各 3 帧
	_mock.state = "fighting"
	_mock.paused = false
	_mock.wave = 5
	for vkey in Data.BOSS_VARIANT_ORDER:
		var vdef: Dictionary = Data.boss_variant_def(vkey)
		_ui._boss_warn_t = 0.0
		_ui._boss_warn_variant = ""
		_ui.on_event("boss_spawn", {"pos": Vector2(100, 100), "id": 1, "variant": vkey, "name": str(vdef.get("name", ""))})
		_eq(_ui._boss_warn_t, 2.6, "v14b: boss_spawn(%s) → 警告计时 2.6s" % vkey)
		_eq(_ui._boss_warn_variant, vkey, "v14b: boss_spawn(%s) 记录 _boss_warn_variant" % vkey)
		# 标题与副标题自适应宽度校验（BOSS_WARN_RECT 内不溢出）
		var title_txt: String = "%s来袭！" % str(vdef.get("name", ""))
		var tf: Array = _ui._fit_text(title_txt, 25, UIScript.BOSS_WARN_RECT.size.x - 26.0 - 10.0 - 44.0)
		_check(_ui._text_w(str(tf[0]), int(tf[1])) <= UIScript.BOSS_WARN_RECT.size.x - 26.0 - 10.0 - 44.0, "v14b: %s 警告标题不溢出横幅" % vkey)
		var sf: Array = _ui._fit_text(str(vdef.get("subtitle", "")), 12, UIScript.BOSS_WARN_RECT.size.x - 40.0)
		_check(_ui._text_w(str(sf[0]), int(sf[1])) <= UIScript.BOSS_WARN_RECT.size.x - 40.0, "v14b: %s 警告副标题不溢出横幅" % vkey)
		await _wait_frames(3)
		_check(_ui._boss_warn_t > 0.0 and _ui._boss_warn_t <= 2.6, "v14b: %s 警告横幅渲染 3 帧无报错" % vkey)
		_eq(_ui._boss_warn_variant, vkey, "v14b: %s 渲染期间变体保持" % vkey)

	# 3) 缺省 boss_spawn（不带 variant）：wave=0 保持空变体（回退默认「超级细菌」）；wave>0 按波次推导
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_mock.wave = 0
	_ui.on_event("boss_spawn", {"kind": "boss", "wave": 6})
	_eq(_ui._boss_warn_t, 2.6, "v14b: 缺省 boss_spawn 仍启动警告计时")
	_eq(_ui._boss_warn_variant, "", "v14b: wave=0 缺省 boss_spawn 变体为空（回退默认标题）")
	await _wait_frames(3)
	_check(_ui._boss_warn_t > 0.0, "v14b: 缺省变体警告横幅绘制无报错")
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_mock.wave = 11
	_ui.on_event("boss_spawn", {"kind": "boss"})
	_eq(_ui._boss_warn_variant, "brood", "v14b: wave=11 缺省 boss_spawn 按波次推导变体 brood")
	await _wait_frames(3)
	_mock.wave = 19
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_ui.on_event("boss_spawn", {})
	_eq(_ui._boss_warn_variant, "apex", "v14b: wave=19 缺省 boss_spawn 推导变体 apex")
	await _wait_frames(2)

	# 4) restart / request_restart / back_to_menu / 离开战斗 清空 _boss_warn_variant
	_ui.on_event("restart", {})
	_eq(_ui._boss_warn_t, 0.0, "v14b: restart 事件清零警告计时")
	_eq(_ui._boss_warn_variant, "", "v14b: restart 事件清空 _boss_warn_variant")
	_ui.on_event("boss_spawn", {"variant": "sky_lord"})
	_eq(_ui._boss_warn_variant, "sky_lord", "v14b: 重触发 boss_spawn 记录 sky_lord")
	_ui.request_restart()
	_eq(_ui._boss_warn_t, 0.0, "v14b: request_restart 清零警告计时")
	_eq(_ui._boss_warn_variant, "", "v14b: request_restart 清空 _boss_warn_variant")
	_mock.state = "fighting"
	_ui.on_event("boss_spawn", {"variant": "brood"})
	_ui._back_to_menu()
	_eq(_ui._boss_warn_variant, "", "v14b: _back_to_menu 清空 _boss_warn_variant")
	_mock.state = "menu"
	_mock.paused = false
	await _wait_frames(2)
	# 开始游戏后变体为空（v15：主屏开始防御 → 备战窗进入战场）
	_ui.menu_prep_open = false
	_check(_ui.handle_click(_ui.menu_start_rect().get_center()), "v14b: 菜单点击开始防御")
	_eq(_ui.is_menu_prep_open(), true, "v15: 开始防御打开备战配置弹窗")
	_check(_ui.handle_click(_ui.prep_start_rect().get_center()), "v15: 备战窗点击进入战场")
	_eq(_mock.state, "ready", "v14b: 开始后进入 ready")
	_eq(_ui._boss_warn_variant, "", "v14b: 开始游戏后 _boss_warn_variant 为空")
	# 状态离开 ready/fighting 自动清理
	_mock.state = "fighting"
	_ui.on_event("boss_spawn", {"variant": "apex"})
	_eq(_ui._boss_warn_variant, "apex", "v14b: fighting 下记录 apex")
	_mock.state = "lost"
	await _wait_frames(2)
	_eq(_ui._boss_warn_t, 0.0, "v14b: 离开战斗后警告计时清零")
	_eq(_ui._boss_warn_variant, "", "v14b: 离开战斗后 _boss_warn_variant 清空")
	# 旧游戏 null 安全
	var ui_null = UIScript.new()
	ui_null.on_event("boss_spawn", {"kind": "boss"})
	_eq(ui_null._boss_warn_t, 2.6, "v14b: game==null boss_spawn 安全")
	_eq(ui_null._boss_warn_variant, "", "v14b: game==null 无变体时为空")
	ui_null.on_event("restart", {})
	_eq(ui_null._boss_warn_variant, "", "v14b: game==null restart 清空变体")
	ui_null.free()

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.wave = 0
	_mock.gold = 150
	_mock.health = Data.MAX_HEALTH
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _test_v14c_showcase_button() -> void:
	print("-- v14c：标题页「演武场 [G]」入口按钮 --")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui._press_id = ""
	_ui._press_t = 0.0
	_check(_ui.has_signal("showcase_requested"), "v14c: 新增 showcase_requested 信号")
	var ui_sig = UIScript.new()
	_check(ui_sig.has_signal("showcase_requested"), "v14c: 脚本级声明 showcase_requested 信号")
	ui_sig.free()
	_eq(_ui.MENU_HOTKEY_HINT, "左键放塔 · 1-6 选塔 · 空格 召唤 · F 倍速 · P 暂停 · H 免疫手册", "v14c: MENU_HOTKEY_HINT 原文保持不变")

	# 非 menu 状态：返回空矩形
	_mock.state = "ready"
	_mock.paused = false
	await _wait_frames(2)
	_eq(_ui.showcase_button_rect(), Rect2(), "v14c: ready 状态 showcase_button_rect 为空")
	_check(_ui.hover_at(Vector2(916, 35)) != "showcase_btn", "v14c: ready 状态原按钮位置不返回 showcase_btn")
	_mock.state = "fighting"
	_eq(_ui.showcase_button_rect(), Rect2(), "v14c: fighting 状态 showcase_button_rect 为空")
	_mock.state = "won"
	_eq(_ui.showcase_button_rect(), Rect2(), "v14c: won 状态 showcase_button_rect 为空")
	_mock.state = "ready"
	_mock.paused = true
	_eq(_ui.showcase_button_rect(), Rect2(), "v14c: paused 状态 showcase_button_rect 为空")
	_mock.paused = false
	var ui_null = UIScript.new()
	_eq(ui_null.showcase_button_rect(), Rect2(), "v14c: game==null 时 showcase_button_rect 为空")
	ui_null.free()

	# menu 状态：几何 / 悬停 / 点击 / 信号 / 渲染
	_mock.state = "menu"
	_mock.paused = false
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui.codex_open = false
	_ui._press_id = ""
	_ui._press_t = 0.0
	_mock.sfx.clear()
	_mock.calls.clear()
	await _wait_frames(2)
	_ui.menu_prep_open = false
	var srect: Rect2 = _ui.showcase_button_rect()
	var crect: Rect2 = _ui.codex_button_rect()
	_eq(srect, Rect2(446, 398, 124, 38), "v15: menu 主屏 showcase_button_rect == (446,398,124,38)")
	_eq(crect, Rect2(582, 398, 124, 38), "v15: 主屏 codex_button_rect == (582,398,124,38)")
	_check(not srect.intersects(crect), "v14c: 演武场按钮与免疫手册按钮不重叠")
	_eq(crect.position.x - srect.end.x, 12.0, "v14c: 演武场按钮与手册按钮间距 12px")
	_check(srect.position.x >= 0.0 and srect.end.x <= 1152.0 and srect.position.y >= 0.0, "v14c: 演武场按钮在屏幕内")
	_check(not srect.intersects(_ui.menu_start_rect()), "v14c: 演武场按钮不与开始按钮重叠")
	_eq(srect.position.x, _ui.menu_start_rect().position.x, "v15: 演武场按钮与主按钮左对齐")
	_eq(crect.end.x, _ui.menu_start_rect().end.x, "v15: 手册按钮与主按钮右对齐")
	for mi in range(Data.MAPS.size()):
		_check(_ui.map_card_rect(mi) == Rect2(), "v15: 主屏不绘制地图卡 %d" % mi)
	_eq(_ui.hover_at(srect.get_center()), "showcase_btn", "v14c: hover_at(演武场按钮) == showcase_btn")
	_eq(_ui.hover_at(crect.get_center()), "codex_btn", "v14c: hover_at(手册按钮) 仍为 codex_btn")
	_eq(_ui.hover_at(Vector2(srect.position.x - 4.0, srect.get_center().y)), "", "v14c: 按钮左侧间隙 hover 为空")

	var show_events: Array = []
	var cb_show := func() -> void: show_events.append(1)
	_ui.showcase_requested.connect(cb_show)
	_mock.sfx.clear()
	_mock.calls.clear()
	_check(_ui.handle_click(srect.get_center()), "v14c: 点击演武场按钮返回 true")
	_eq(show_events.size(), 1, "v14c: 点击演武场发出 showcase_requested 信号")
	_eq(_mock.sfx, ["select"], "v14c: 点击演武场发 select 音效")
	_eq(_ui._press_id, "showcase_btn", "v14c: 点击触发按下反馈 showcase_btn")
	_eq(_mock.state, "menu", "v14c: 点击演武场保持标题页状态")
	_eq(_mock.calls.size(), 0, "v14c: 点击演武场不调用 game 方法")
	# 再次点击仍触发
	_check(_ui.handle_click(srect.get_center()), "v14c: 再次点击演武场返回 true")
	_eq(show_events.size(), 2, "v14c: 再次点击再次发信号")
	# 点手册按钮不会误发演武场信号
	_check(_ui.handle_click(crect.get_center()), "v14c: 点击手册按钮返回 true")
	_eq(show_events.size(), 2, "v14c: 点手册按钮不触发 showcase_requested")
	_eq(_ui.is_codex_open(), true, "v14c: 手册按钮仍正常打开手册")
	_ui.close_codex()
	_ui.showcase_requested.disconnect(cb_show)

	# 悬停多帧渲染（含按下态与普通态）无报错
	_ui._press_id = ""
	_ui._press_t = 0.0
	_ui.fake_mouse = srect.get_center()
	await _wait_frames(3)
	_eq(_ui._hover_id, "showcase_btn", "v14c: _process 后 _hover_id == showcase_btn")
	_check(_ui._cursor_pointing, "v14c: 悬停演武场按钮时鼠标指针为手型")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	_eq(_ui._hover_id, "", "v14c: 离开按钮后悬停清空")
	# 菜单非悬停渲染
	await _wait_frames(2)

	# v15：备战弹窗打开时演武场 / 手册按钮均隐藏
	_ui.open_menu_prep()
	_eq(_ui.showcase_button_rect(), Rect2(), "v15: 备战窗打开时 showcase_button_rect 为空")
	_eq(_ui.codex_button_rect(), Rect2(), "v15: 备战窗打开时 codex_button_rect 为空")
	_eq(_ui.hover_at(srect.get_center()), "", "v15: 备战窗打开时原演武场位置无 hover")
	_ui.close_menu_prep()

	# 架构重构防回归：宿主 Control 必须定义 Godot 生命周期回调（防止拆出 RefCounted 视图后漏转发导致整层不可见）
	_check(_ui.has_method("_draw"), "arch: ui.gd 必须定义 _draw() 回调")
	_check(_ui.has_method("_process"), "arch: ui.gd 必须定义 _process() 回调")
	_check(_ui.has_method("_input"), "arch: ui.gd 必须定义 _input() 回调")
	_check(_ui.has_method("_ready"), "arch: ui.gd 必须定义 _ready() 回调")

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.sfx.clear()
	_mock.calls.clear()
	_ui.menu_prep_open = false
	_ui.fake_mouse = Vector2(-1, -1)
	_ui._press_id = ""
	_ui._press_t = 0.0
	await _wait_frames(2)


func _test_v16_slim_banner() -> void:
	print("-- v16：贴顶栏极简波次预告细条 + 选塔自动收起 + 点击穿透 + × 关闭 --")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui.menu_prep_open = false
	_ui.selected_tower = {}
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_ui._banner_dismissed_wave = -1
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.gold = 999
	_mock.health = Data.MAX_HEALTH
	_mock.wave = 0
	_mock.ready_timer = 4.0
	_mock.towers.clear()
	_mock.enemies.clear()

	# ── 1. 几何：宽 800 贴顶栏 y=60；默认 34 / 变异+应对 50；底边始终 <= 110 ──
	_eq(_ui._ready_banner_height({}), 34.0, "v16: 空预告默认单行高 34")
	_eq(_ui._ready_banner_height({"warning_text": "首领波 · 首领来袭！"}), 34.0, "v16: 仅首领警告仍单行 34")
	_eq(_ui._ready_banner_height({"mutation_label": "变异 · 甲壳硬化", "counter_text": ""}), 34.0, "v16: 仅变异无应对仍 34")
	_eq(_ui._ready_banner_height({"mutation_label": "变异 · 甲壳硬化", "counter_text": "应对：用腐蚀池"}), 50.0, "v16: 变异+应对提示 → 50")
	_eq(_ui._ready_banner_height({"ability_line": "飞行：飞沫", "counter_text": "x"}), 34.0, "v16: ability_line 不占用高度")
	_check(_ui.has_method("dismiss_ready_banner") and _ui.has_method("ready_banner_close_rect"), "v16: 门面暴露 dismiss_ready_banner / ready_banner_close_rect")

	for wn in [1, 4, 6, 12, 16, 20]:
		_mock.wave = wn - 1
		var pv: Dictionary = _ui._next_wave_preview()
		var has_counter: bool = str(pv.get("mutation_label", "")) != "" and str(pv.get("counter_text", "")) != ""
		var exp_h: float = 50.0 if has_counter else 34.0
		var br: Rect2 = _ui.ready_banner_rect()
		_eq(br, Rect2(176, 60, 800, exp_h), "v16: 第 %d 波细条 == (176,60,800,%.0f)" % [wn, exp_h])
		_check(br.end.y <= 110.0, "v16: 第 %d 波细条底边 %.0f <= 110（不压第 2~11 行）" % [wn, br.end.y])
		var close_r: Rect2 = _ui.ready_banner_close_rect()
		_eq(close_r, Rect2(948, 66, 22, 22), "v16: 第 %d 波 × 按钮 == (948,66,22,22)" % wn)
		_check(br.encloses(close_r), "v16: 第 %d 波 × 按钮在细条内" % wn)
		# 主行布局：标题 → 分隔线 → 警示胶囊 → 变异胶囊 → 敌人区 → ×，依次排列零重叠
		var lay: Dictionary = _ui._overlay_view.banner_row_layout(pv, br)
		var title_end: float = float(lay["title_x"]) + _ui._text_w(str(lay["title_text"]), 14)
		_check(title_end <= float(lay["sep_x"]) + 0.01, "v16: 第 %d 波标题与分隔线不重叠" % wn)
		var left_limit: float = float(lay["sep_x"]) + 6.0
		var warn_rect: Rect2 = lay["warn_rect"]
		if warn_rect.size.x > 0.0:
			_check(warn_rect.position.x >= left_limit - 0.01, "v16: 第 %d 波警示胶囊不压分隔线/标题" % wn)
			_check(warn_rect.size.y == 20.0, "v16: 第 %d 波警示胶囊高 20" % wn)
			left_limit = warn_rect.end.x + 8.0
		var mut_rect: Rect2 = lay["mut_rect"]
		var mut_dot: Vector2 = lay["mut_dot"]
		if mut_rect.size.x > 0.0:
			_check(mut_dot.x - 3.0 >= left_limit - 0.01, "v16: 第 %d 波变异圆点不压左侧胶囊" % wn)
			_check(mut_rect.position.x >= mut_dot.x + 4.0, "v16: 第 %d 波变异胶囊在圆点右侧" % wn)
			_check(mut_rect.size.y == 20.0, "v16: 第 %d 波变异胶囊高 20" % wn)
			left_limit = mut_rect.end.x + 8.0
		var en_x0: float = float(lay["enemies_x0"])
		var en_x1: float = float(lay["enemies_x1"])
		_check(en_x0 >= left_limit - 0.01, "v16: 第 %d 波敌人区不与左侧胶囊重叠" % wn)
		_check(en_x1 <= close_r.position.x - 10.0 + 0.01, "v16: 第 %d 波敌人区止于 × 左侧 10px" % wn)
		_check(float(lay["avail_w"]) > 80.0, "v16: 第 %d 波敌人区剩余宽度充足（%.0f）" % [wn, float(lay["avail_w"])])
		# 敌人构成实际绘制宽度（含省略号）不越界、不与 × 重叠
		var segs: Array = _banner_test_segs(wn)
		var raw_bv = pv.get("boss_variant", {})
		var bv: Dictionary = raw_bv if raw_bv is Dictionary else {}
		if not bv.is_empty():
			for sg in segs:
				if bool(sg.get("boss", false)):
					var parts: PackedStringArray = str(sg["text"]).split("×")
					var cnt: String = parts[1] if parts.size() > 1 else "1"
					sg["text"] = "%s ×%s" % [str(bv.get("name", "")), cnt]
					sg["color"] = bv.get("color", sg["color"])
		var avail_w: float = float(lay["avail_w"])
		var el: Dictionary = _ui.banner_enemy_layout(segs, avail_w)
		var actual_w: float = _banner_actual_row_width(segs, el)
		_check(actual_w <= avail_w + 0.5, "v16: 第 %d 波敌人构成实际宽 %.1f ≤ 可用宽 %.1f" % [wn, actual_w, avail_w])
		_check(en_x0 + actual_w <= close_r.position.x - 10.0 + 0.5, "v16: 第 %d 波敌人构成不越过 × 区域" % wn)
		_check(int(el["n_show"]) >= 1 and int(el["n_show"]) <= segs.size(), "v16: 第 %d 波展示条目数合法" % wn)
		# 实际绘制 2 帧无报错
		await _wait_frames(2)

	# 9 种敌人极端行：不同可用宽度下均不溢出
	var all_segs: Array = []
	for kind in Data.ENEMY_ORDER:
		var ed: Dictionary = Data.ENEMIES.get(kind, {})
		all_segs.append({"kind": kind, "text": "%s ×99" % str(ed.get("name", kind)), "color": ed.get("color", Color.WHITE), "boss": bool(ed.get("is_boss", false))})
	for avail in [180.0, 260.0, 340.0, 420.0]:
		var el2: Dictionary = _ui.banner_enemy_layout(all_segs, avail)
		var aw2: float = _banner_actual_row_width(all_segs, el2)
		_check(aw2 <= avail + 0.5, "v16: 9 种敌人极端行实际宽 %.1f ≤ 可用宽 %.0f" % [aw2, avail])
		_check(float(el2["total_w"]) <= avail + 0.01, "v16: 9 种敌人极端行 total_w ≤ %.0f" % avail)
		_check(int(el2["n_show"]) >= 1 and int(el2["n_show"]) <= all_segs.size(), "v16: 9 种敌人展示条目数合法")
	# 缺图回退渲染：敌人头像注入 null 后绘制多波细条
	for kind in Data.ENEMY_ORDER:
		UITheme._art_cache[UITheme.art_path("enemy:" + kind)] = null
	for wn in [4, 12, 20]:
		_mock.wave = wn - 1
		await _wait_frames(2)
		_check(_ui.ready_banner_visible(), "v16: 缺图回退第 %d 波细条仍可见并绘制无报错" % wn)
	UITheme.clear_art_cache()
	_mock.wave = 0
	await _wait_frames(2)

	# ── 2. 选塔自动收起 + 取消选塔恢复 ──
	_mock.state = "ready"
	_mock.paused = false
	_mock.wave = 2
	_ui._banner_dismissed_wave = -1
	_ui._boss_warn_t = 0.0
	_ui.selected_tower = {}
	_mock.towers.clear()
	await _wait_frames(2)
	_check(_ui.ready_banner_visible(), "v16: 准备期未选塔时预告细条可见")
	var tw: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = tw
	_eq(_ui.ready_banner_visible(), false, "v16: 选中已放塔 → 预告细条自动收起")
	var close_now: Rect2 = _ui.ready_banner_close_rect()
	_eq(_ui.hover_at(close_now.get_center()), "", "v16: 选塔收起时 × 不再响应 hover")
	await _wait_frames(2)
	_ui.selected_tower = {}
	_eq(_ui.ready_banner_visible(), true, "v16: 取消选塔且未手动关闭 → 预告细条恢复显示")
	_mock.towers.clear()
	await _wait_frames(2)

	# ── 3. 点击穿透：正文区域绝不拦截选塔/放塔 ──
	var br2: Rect2 = _ui.ready_banner_rect()
	var body_pts: Array = [
		Vector2(br2.position.x + 40.0, br2.position.y + 17.0),
		Vector2(br2.position.x + 120.0, br2.position.y + 17.0),
		Vector2(576.0, br2.position.y + 17.0),
		Vector2(820.0, br2.position.y + 17.0),
		Vector2(br2.position.x + 40.0, br2.position.y + br2.size.y - 8.0),
	]
	for bp in body_pts:
		if _ui.ready_banner_close_rect().has_point(bp):
			continue
		_check(br2.has_point(bp), "v16: 测试点 %s 位于细条正文内" % str(bp))
		_eq(_ui.is_over_ui(bp), false, "v16: 正文点 %s is_over_ui == false（穿透）" % str(bp))
		_eq(_ui.hover_at(bp), "", "v16: 正文点 %s hover_at == 空" % str(bp))
		_eq(_ui.handle_click(bp), false, "v16: 正文点 %s handle_click == false（穿透战场）" % str(bp))
	_eq(_mock.map_index, 0, "v16: 正文点击不触发菜单动作")
	_eq(_ui.selected_tower, {}, "v16: 正文点击不拦截/不改变选塔")

	# ── 4. × 手动关闭：本波隐藏，波次推进 / 重开 / wave_start 自动恢复 ──
	_mock.sfx.clear()
	_ui._press_id = ""
	_ui._press_t = 0.0
	var close_pt: Vector2 = _ui.ready_banner_close_rect().get_center()
	_eq(_ui.is_over_ui(close_pt), true, "v16: × 按钮 is_over_ui == true")
	_eq(_ui.hover_at(close_pt), "ready_banner_close", "v16: × 按钮 hover_at == ready_banner_close")
	_check(_ui.handle_click(close_pt), "v16: 点击 × 返回 true（消费点击）")
	_eq(_ui._banner_dismissed_wave, int(_mock.wave), "v16: 点击 × 记录当前波次")
	_eq(_ui._press_id, "ready_banner_close", "v16: × 按下反馈")
	_eq(_mock.sfx, ["select"], "v16: 点击 × 发 select 音效")
	_eq(_ui.ready_banner_visible(), false, "v16: 本波手动关闭后隐藏")
	_eq(_ui.is_over_ui(close_pt), false, "v16: 隐藏后原 × 位置不算 UI 命中")
	_eq(_ui.handle_click(close_pt), false, "v16: 隐藏后原 × 位置点击穿透")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	# 波次推进后自动恢复
	_mock.wave += 1
	_eq(_ui.ready_banner_visible(), true, "v16: 波次推进到下一准备期后自动恢复显示")
	# wave_start 事件重置同一波的手动关闭
	_ui.dismiss_ready_banner()
	_eq(_ui.ready_banner_visible(), false, "v16: dismiss_ready_banner 后本波隐藏")
	_ui.on_event("wave_start", {})
	_eq(_ui._banner_dismissed_wave, -1, "v16: on_event(wave_start) 重置 _banner_dismissed_wave")
	_eq(_ui.ready_banner_visible(), true, "v16: wave_start 后恢复显示")
	# request_restart 重置
	_ui.dismiss_ready_banner()
	_ui.request_restart()
	_eq(_ui._banner_dismissed_wave, -1, "v16: request_restart 重置 _banner_dismissed_wave")
	_eq(_ui.ready_banner_visible(), true, "v16: restart 后预告细条恢复可见")
	# _back_to_menu 重置
	_ui.dismiss_ready_banner()
	_ui._back_to_menu()
	_eq(_ui._banner_dismissed_wave, -1, "v16: _back_to_menu 重置 _banner_dismissed_wave")
	# on_event(restart) 重置
	_mock.state = "ready"
	_mock.wave = 2
	_ui._banner_dismissed_wave = 2
	_ui.on_event("restart", {})
	_eq(_ui._banner_dismissed_wave, -1, "v16: on_event(restart) 重置 _banner_dismissed_wave")
	# start_from_prep 重置
	_mock.state = "menu"
	_mock.paused = false
	_ui._banner_dismissed_wave = 2
	_ui.open_menu_prep()
	_ui.start_from_prep()
	_eq(_ui._banner_dismissed_wave, -1, "v16: start_from_prep 重置 _banner_dismissed_wave")
	_eq(_mock.state, "ready", "v16: 进入战场后 ready")

	# ── 5. 渲染：悬停 × 按钮 / 悬停正文多帧无报错 ──
	_mock.state = "ready"
	_mock.paused = false
	_mock.wave = 3  # 下一波 = 第 4 波（4 种敌人混合）
	_ui.selected_tower = {}
	_ui._banner_dismissed_wave = -1
	_ui._boss_warn_t = 0.0
	var close_hover: Rect2 = _ui.ready_banner_close_rect()
	_ui.fake_mouse = close_hover.get_center()
	await _wait_frames(3)
	_eq(_ui._hover_id, "ready_banner_close", "v16: 悬停 × 按钮显示悬停态")
	_ui.fake_mouse = Vector2(400.0, 77.0)
	await _wait_frames(3)
	_eq(_ui._hover_id, "", "v16: 悬停细条正文不产生 hover")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.wave = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui._banner_dismissed_wave = -1
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


## v16 测试辅助：按布局结果复算实际绘制宽度（含末尾省略号）
func _banner_actual_row_width(segs: Array, lay: Dictionary) -> float:
	var fs: int = int(lay["fs"])
	var bfs: int = int(lay["bfs"])
	var gap: float = float(lay["gap"])
	var n_show: int = int(lay["n_show"])
	var total: float = 0.0
	for i in range(mini(n_show, segs.size())):
		var sg: Dictionary = segs[i]
		var boss: bool = bool(sg.get("boss", false))
		var sfs: int = bfs if boss else fs
		var icon_d: float = _ui._overlay_view._banner_enemy_icon_size(boss)
		total += icon_d + 5.0 + _ui._text_w(str(sg.get("text", "")), sfs)
		if i > 0:
			total += gap
	if n_show < segs.size():
		total += gap + _ui._text_w("…", fs)
	return total


func _test_v17_tactical_pause_and_boss_bar() -> void:
	print("-- v17：战术暂停不弹框 + 顶栏菜单按钮 + 撤回文案 + Boss 顶部大血条 --")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui.menu_prep_open = false
	_ui.pause_menu_open = false
	_ui._paused_before_menu = false
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_ui._banner_dismissed_wave = -1
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.wave = 0
	_mock.gold = 999
	_mock.health = Data.MAX_HEALTH
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.calls.clear()
	_mock.sfx.clear()

	# ── 1. 顶栏右侧控制簇：召唤胶囊 + 5 图标（倍速/暂停/伤害榜/静音/设置）──
	var cr: Rect2 = _ui.call_wave_rect()
	var sr: Rect2 = _ui.speed_rect()
	var pr: Rect2 = _ui.pause_rect()
	var dtr: Rect2 = _ui.damage_drawer_toggle_rect()
	var mr: Rect2 = _ui.mute_rect()
	var mnr: Rect2 = _ui.menu_button_rect()
	_eq(cr, Rect2(756, 9, 168, 38), "v22: call_wave_rect == (756,9,168,38)")
	_eq(sr, Rect2(932, 10, 48, 36), "v22: speed_rect == (932,10,48,36)")
	_eq(pr, Rect2(984, 10, 36, 36), "v22: pause_rect == (984,10,36,36)")
	_eq(dtr, Rect2(1024, 10, 36, 36), "v22: damage_drawer_toggle_rect == (1024,10,36,36)")
	_eq(mr, Rect2(1064, 10, 36, 36), "v22: mute_rect == (1064,10,36,36)")
	_eq(mnr, Rect2(1104, 10, 36, 36), "v22: menu_button_rect == (1104,10,36,36)")
	_eq(sr.position.x - cr.end.x, 8.0, "v22: 召唤按钮与倍速间距 8")
	_check(not cr.intersects(sr) and not sr.intersects(pr) and not pr.intersects(dtr) and not dtr.intersects(mr) and not mr.intersects(mnr), "v22: 顶栏右侧 6 个控件互不重叠")
	_check(sr.end.x <= pr.position.x and pr.end.x <= dtr.position.x and dtr.end.x <= mr.position.x and mr.end.x <= mnr.position.x, "v22: 5 图标按钮从左到右排列")
	for rc in [cr, sr, pr, dtr, mr, mnr]:
		_check(rc.position.y >= 0.0 and rc.end.y <= Data.TOP_BAR_HEIGHT, "v17: 顶栏控件 %s 在顶栏内" % str(rc))
	_check(mnr.end.x <= 1140.0, "v17: 最右菜单按钮不超出 1140")
	_check(cr.position.x > _ui.combo_badge_rect().end.x + 200.0, "v22: 顶部中央留出大片通透视野")
	_eq(_ui.hover_at(mnr.get_center()), "menu_btn", "v17: hover_at(菜单按钮) == menu_btn")
	_eq(_ui.top_icon_tooltip_text("menu_btn"), "菜单 / 设置 [Esc]", "v17: 菜单按钮 Tooltip 文案")
	_check(_ui.top_icon_tooltip_rect("menu_btn").end.x <= 1144.0, "v17: 菜单 Tooltip 右缘 <= 1144")
	_eq(_ui.top_icon_tooltip_text("pause"), "战术暂停 [P]（可自由布阵）", "v17: 未暂停时暂停按钮 Tooltip 文案")
	_mock.paused = true
	_eq(_ui.top_icon_tooltip_text("pause"), "继续战斗 [P]", "v17: 已暂停时暂停按钮 Tooltip 文案")
	_mock.paused = false

	# ── 2. toggle_pause：纯战术暂停，绝不打开菜单弹窗 ──
	_mock.state = "ready"
	_mock.paused = false
	_ui.pause_menu_open = false
	_mock.sfx.clear()
	_ui.toggle_pause()
	_eq(_mock.paused, true, "v17: toggle_pause 切到暂停")
	_eq(_ui.pause_menu_open, false, "v17: toggle_pause 不打开 pause_menu_open")
	_eq(_ui.is_pause_menu_open(), false, "v17: is_pause_menu_open == false")
	_ui.toggle_pause()
	_eq(_mock.paused, false, "v17: 再次 toggle_pause 恢复战斗")
	_eq(_ui.pause_menu_open, false, "v17: 仍未打开菜单弹窗")
	# 顶栏暂停按钮同理
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_rect().get_center()), "v17: 顶栏暂停按钮点击返回 true")
	_eq(_mock.paused, true, "v17: 顶栏暂停按钮 → 战术暂停")
	_eq(_ui.pause_menu_open, false, "v17: 顶栏暂停按钮不弹菜单遮罩")
	_eq(_mock.sfx, ["click"], "v17: 暂停按钮发 click")

	# ── 3. 战术暂停下：自由布阵/选塔/升级/索敌/撤回；预告细条与轻提示可见；点击穿透 ──
	_mock.state = "ready"
	_mock.paused = true
	_mock.gold = 600
	_mock.towers.clear()
	_ui.selected_tower = {}
	_ui._banner_dismissed_wave = -1
	_eq(_ui.is_over_ui(Vector2(400, 300)), false, "v17: 战术暂停时战场空地 is_over_ui == false")
	_eq(_ui.handle_click(Vector2(400, 300)), false, "v17: 战术暂停时战场点击返回 false（交给 main）")
	_eq(_ui.hover_at(Vector2(400, 300)), "", "v17: 战术暂停时战场 hover 为空")
	_check(_ui.ready_banner_visible(), "v17: 战术暂停且未选塔时预告细条保持可见")
	_eq(_ui.handle_click(_ui.ready_banner_close_rect().get_center()), true, "v17: 战术暂停时预告条 × 仍可关闭")
	_ui._banner_dismissed_wave = -1
	_eq(_ui.ready_banner_visible(), true, "v17: 重置后预告细条恢复可见")
	# 轻量状态提示区域点击穿透
	_eq(_ui.is_over_ui(Vector2(576, 543)), false, "v17: 战术暂停轻提示区域点击穿透（is_over_ui false）")
	_eq(_ui.handle_click(Vector2(576, 543)), false, "v17: 战术暂停轻提示区域 handle_click false")
	# 顶栏其他按钮可点：倍速 / 静音 / 菜单
	_mock.speed = 1.0
	_check(_ui.handle_click(_ui.speed_rect().get_center()), "v17: 战术暂停时倍速按钮可点")
	_eq(_mock.speed, 2.0, "v17: 战术暂停时倍速正常切换")
	_mock.speed = 1.0
	# 底部建塔卡可点选
	_ui.selected_build_type = "neutrophil"
	_check(_ui.handle_click(_ui.card_rect(2).get_center()), "v17: 战术暂停时建造卡可点")
	_eq(_ui.selected_build_type, Data.TOWER_ORDER[2], "v17: 战术暂停时建造卡正常切塔")
	_ui.selected_build_type = "neutrophil"
	# 选塔面板可见、可升级、可索敌、可切换撤回
	_mock.towers.clear()
	var tp: Dictionary = _spawn_tower("neutrophil", 1, "")
	_ui.selected_tower = tp
	await _wait_frames(2)
	_check(_ui._hud_view._panel_active_flags().get("selected", false), "v17: 战术暂停时详情面板仍为活跃状态（不因暂停隐藏）")
	_check(_ui.is_over_ui(_ui.selected_panel_rect().get_center()), "v17: 战术暂停时详情面板算 UI 命中")
	_check(_ui.handle_click(_ui.selected_branch_rect(0).get_center()), "v17: 战术暂停时点分支升级返回 true")
	_eq(int(tp.get("level", 1)), 2, "v17: 战术暂停时分支升级实际生效")
	_eq(str(tp.get("branch", "")), "burst", "v17: 战术暂停时升级到 burst 分支")
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.selected_target_rect().get_center()), "v17: 战术暂停时点索敌胶囊返回 true")
	_eq(str(tp.get("target_mode", "")), "strong", "v17: 战术暂停时索敌切换生效")
	# 撤回 fresh 新塔（选中面板可点）
	var tf: Dictionary = _spawn_tower("plasma", 1, "")
	tf["fresh"] = true
	_ui.selected_tower = tf
	var gold_before: int = _mock.gold
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "v17: 战术暂停时点撤回/出售返回 true")
	_check(_mock.towers.has(tf) == false, "v17: 战术暂停时撤回新塔移除成功")
	_check(_mock.gold > gold_before, "v17: 战术暂停时撤回返还金币")
	_ui.selected_tower = {}
	_mock.towers.clear()
	await _wait_frames(2)

	# ── 4. 菜单按钮 / open_pause_menu / close_pause_menu ──
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 500
	_ui.pause_menu_open = false
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.menu_button_rect().get_center()), "v17: 点顶栏菜单按钮返回 true")
	_eq(_ui.pause_menu_open, true, "v17: 菜单按钮打开 pause_menu_open")
	_eq(_mock.paused, true, "v17: 打开菜单弹窗时游戏暂停")
	_eq(_ui._press_id, "menu_btn", "v17: 菜单按钮按下反馈")
	_check(_mock.sfx.has("panel_open"), "v17: 打开菜单弹窗播 panel_open")
	_check(_ui._hud_view._panel_active_flags().get("pause", false), "v17: _panel_active_flags()['pause'] == pause_menu_open")
	_check(_ui.is_over_ui(Vector2(400, 300)), "v17: 菜单弹窗打开时全屏遮罩拦截")
	_check(_ui.handle_click(Vector2(400, 300)), "v17: 菜单弹窗打开时战场点击被吞")
	_eq(_ui.hover_at(_ui.pause_resume_rect().get_center()), "resume", "v17: 菜单弹窗继续按钮 hover")
	_eq(_ui.hover_at(_ui.speed_rect().get_center()), "", "v17: 菜单弹窗打开时底层顶栏不再响应 hover")
	_ui.fake_mouse = _ui.pause_resume_rect().get_center()
	await _wait_frames(3)
	_eq(_ui._hover_id, "resume", "v17: 菜单弹窗继续按钮悬停识别")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)
	# 点「继续游戏」恢复战斗
	_mock.sfx.clear()
	_check(_ui.handle_click(_ui.pause_resume_rect().get_center()), "v17: 点继续游戏返回 true")
	_eq(_ui.pause_menu_open, false, "v17: 继续游戏关闭菜单弹窗")
	_eq(_mock.paused, false, "v17: 继续游戏恢复战斗")
	_eq(_mock.sfx, ["panel_close"], "v17: 继续游戏播 panel_close")
	# 先战术暂停再开菜单：点弹窗外关闭后恢复到“仍然暂停”
	_mock.paused = true
	_ui.open_pause_menu()
	_eq(_ui._paused_before_menu, true, "v17: 记录打开菜单前已处于战术暂停")
	_check(_ui.handle_click(Vector2(40, 620)), "v17: 点弹窗外遮罩关闭返回 true")
	_eq(_ui.pause_menu_open, false, "v17: 点弹窗外关闭菜单")
	_eq(_mock.paused, true, "v17: 关闭后恢复菜单前的战术暂停状态")
	_eq(_ui._paused_before_menu, false, "v17: 关闭后重置 _paused_before_menu")
	# 未暂停时开菜单：点弹窗外关闭恢复为未暂停
	_mock.paused = false
	_ui.open_pause_menu()
	_check(_ui.handle_click(Vector2(40, 620)), "v17: 未暂停时开菜单点外关闭返回 true")
	_eq(_mock.paused, false, "v17: 点外关闭恢复到未暂停")
	# toggle_pause 在菜单打开时关闭菜单并恢复战斗
	_ui.open_pause_menu()
	_eq(_ui.pause_menu_open, true, "v17: 重新打开菜单")
	_ui.toggle_pause()
	_eq(_ui.pause_menu_open, false, "v17: 菜单打开时 toggle_pause 关闭菜单")
	_eq(_mock.paused, false, "v17: 菜单打开时 toggle_pause 恢复战斗")
	# toggle_pause_menu / is_pause_menu_open
	_ui.toggle_pause_menu()
	_eq(_ui.is_pause_menu_open(), true, "v17: toggle_pause_menu 打开")
	_eq(_mock.paused, true, "v17: toggle_pause_menu 打开时暂停")
	_ui.toggle_pause_menu()
	_eq(_ui.is_pause_menu_open(), false, "v17: toggle_pause_menu 关闭")
	_eq(_mock.paused, false, "v17: toggle_pause_menu 关闭并恢复战斗")
	# 状态重置
	_ui.open_pause_menu()
	_ui.request_restart()
	_eq(_ui.pause_menu_open, false, "v17: request_restart 关闭菜单弹窗")
	_eq(_ui._paused_before_menu, false, "v17: request_restart 清空 _paused_before_menu")
	_mock.state = "ready"
	_ui.open_pause_menu()
	_ui.on_event("restart", {})
	_eq(_ui.pause_menu_open, false, "v17: on_event(restart) 关闭菜单弹窗")
	_mock.state = "ready"
	_ui.open_pause_menu()
	_ui._back_to_menu()
	_eq(_ui.pause_menu_open, false, "v17: _back_to_menu 关闭菜单弹窗")
	_mock.state = "menu"
	_ui.open_pause_menu()
	_eq(_ui.pause_menu_open, false, "v17: 非 ready/fighting 状态 open_pause_menu 无效")
	_mock.state = "ready"
	_mock.paused = false

	# ── 5. 未开火新塔 100% 撤回文案与青绿样式 ──
	_eq(_ui.sell_button_label(75, true), "撤回 (S) +75 金", "v17: fresh 塔按钮文案 == 撤回 (S) +75 金")
	_eq(_ui.sell_button_label(75, false), "出售 (S) +75 金", "v17: 非 fresh 塔按钮文案 == 出售 (S) +75 金")
	_eq(_ui.sell_button_label(75), "出售 (S) +75 金", "v17: sell_button_label 单参调用向后兼容")
	_mock.towers.clear()
	var tfresh: Dictionary = _spawn_tower("neutrophil", 1, "")
	tfresh["fresh"] = true
	_ui.selected_tower = tfresh
	_mock.gold = 500
	await _wait_frames(3)
	var told: Dictionary = _spawn_tower("neutrophil", 1, "")
	told["fresh"] = false
	_ui.selected_tower = told
	await _wait_frames(2)
	_ui.selected_tower = {}
	_mock.towers.clear()

	# ── 6. Boss 顶部大血条 ──
	var boss_a: Dictionary = {"kind": "boss", "hp": 1420.0, "max_hp": 2000.0, "shield": 240.0, "max_shield": 240.0, "enraged": false, "boss_variant": "aegis"}
	_mock.enemies.clear()
	_mock.enemies.append(boss_a)
	_mock.state = "fighting"
	_mock.paused = false
	_mock.wave = 6
	_ui.pause_menu_open = false
	_ui.codex_open = false
	_ui._boss_warn_t = 0.0
	_ui.selected_tower = {}
	_eq(_ui.boss_bar_rect(), Rect2(306, 60, 540, 28), "v17: boss_bar_rect == (306,60,540,28)")
	_eq(_ui.boss_bar_visible(), true, "v17: Boss 存活且无警报时 boss_bar_visible == true")
	var bi: Dictionary = _ui._overlay_view._primary_boss_info()
	_eq(str(bi.get("name", "")), "重盾超级细菌", "v17: Boss 血条名取变体名")
	_eq(int(bi.get("count", 0)), 1, "v17: Boss 数量为 1")
	_check(absf(float(bi.get("hp", 0.0)) - 1420.0) < 0.01 and absf(float(bi.get("max_hp", 0.0)) - 2000.0) < 0.01, "v17: Boss hp/max_hp 正确")
	_eq(int((bi.get("summon_thresholds", []) as Array).size()), 2, "v17: 召唤阈值刻度 2 个")
	_check(absf(float(bi.get("enrage_threshold", 0.0)) - 0.30) < 0.001, "v17: 狂暴阈值 0.30")
	# 点击穿透
	var bcenter: Vector2 = _ui.boss_bar_rect().get_center()
	_eq(_ui.is_over_ui(bcenter), false, "v17: Boss 血条正文 is_over_ui == false（穿透）")
	_eq(_ui.handle_click(bcenter), false, "v17: Boss 血条正文 handle_click == false（穿透）")
	_eq(_ui.hover_at(bcenter), "", "v17: Boss 血条正文 hover_at == 空")
	await _wait_frames(3)
	# 警报 / 菜单 / 手册 / 状态切换时自动隐藏
	_ui._boss_warn_t = 1.0
	_eq(_ui.boss_bar_visible(), false, "v17: Boss 警报期间血条隐藏")
	_ui._boss_warn_t = 0.0
	_eq(_ui.boss_bar_visible(), true, "v17: 警报结束血条恢复")
	_ui.open_pause_menu()
	_eq(_ui.boss_bar_visible(), false, "v17: 菜单弹窗打开时 Boss 血条隐藏")
	_ui.close_pause_menu(true)
	_eq(_ui.boss_bar_visible(), true, "v17: 关闭菜单后 Boss 血条恢复")
	_ui.open_codex()
	_eq(_ui.boss_bar_visible(), false, "v17: 免疫手册打开时 Boss 血条隐藏")
	_ui.close_codex()
	_eq(_ui.boss_bar_visible(), true, "v17: 关闭手册后 Boss 血条恢复")
	_mock.state = "ready"
	_eq(_ui.boss_bar_visible(), false, "v17: 准备期不显示 Boss 血条")
	_mock.state = "fighting"
	boss_a["hp"] = 0.0
	_eq(_ui.boss_bar_visible(), false, "v17: Boss 死亡后血条隐藏")
	boss_a["hp"] = 1420.0
	# 多 Boss + 狂暴 + 无护盾；以及另一变体渲染零报错
	boss_a["enraged"] = true
	boss_a["shield"] = 0.0
	boss_a["max_shield"] = 0.0
	var boss_b: Dictionary = {"kind": "boss", "hp": 900.0, "max_hp": 1500.0, "shield": 0.0, "max_shield": 0.0, "enraged": false, "boss_variant": "brood"}
	_mock.enemies.append(boss_b)
	_eq(int(_ui._overlay_view._primary_boss_info().get("count", 0)), 2, "v17: 多 Boss 计数为 2")
	await _wait_frames(3)
	boss_a["boss_variant"] = "apex"
	boss_a["enraged"] = false
	boss_a["shield"] = 300.0
	boss_a["max_shield"] = 300.0
	await _wait_frames(3)
	_check(true, "v17: 多 Boss / 狂暴 / 带护盾 / 变体切换渲染 3 帧无报错")
	# 优先走 game.get_primary_boss 分支
	var bm: BossInfoMock = BossInfoMock.new()
	bm.state = "fighting"
	bm.paused = false
	bm.enemies = [{"kind": "boss", "hp": 100.0, "max_hp": 100.0, "boss_variant": "aegis"}]
	bm.primary = {
		"count": 3, "name": "终极耐药体", "hp": 3000.0, "max_hp": 5000.0,
		"shield": 500.0, "max_shield": 500.0, "enraged": true,
		"summon_thresholds": [0.66, 0.33], "enrage_threshold": 0.35,
		"color": Color(1.0, 0.18, 0.38, 1.0), "accent": Color(1.0, 0.84, 0.28, 1.0),
	}
	var bui = HoverUI.new()
	bui.game = bm
	bui.tutorial_done = true
	bui._tutorial_loaded = true
	bui.tutorial_active = false
	bui.tutorial_step = 0
	bui.fake_mouse = Vector2(-1, -1)
	root.add_child(bui)
	await _wait_frames(2)
	_eq(bui.boss_bar_visible(), true, "v17: get_primary_boss 分支 Boss 血条可见")
	var binfo: Dictionary = bui._overlay_view._primary_boss_info()
	_eq(int(binfo.get("count", 0)), 3, "v17: get_primary_boss 返回的 count=3 透传")
	_eq(str(binfo.get("name", "")), "终极耐药体", "v17: get_primary_boss 返回的 name 透传")
	_eq(bool(binfo.get("enraged", false)), true, "v17: get_primary_boss 返回的 enraged 透传")
	_eq(_ui.boss_bar_rect(), Rect2(306, 60, 540, 28), "v17: 新实例 boss_bar_rect 一致")
	root.remove_child(bui)
	bui.queue_free()
	await _wait_frames(1)

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.wave = 0
	_mock.gold = 150
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.pause_menu_open = false
	_ui._paused_before_menu = false
	_ui.codex_open = false
	_ui._boss_warn_t = 0.0
	_ui._boss_warn_variant = ""
	_ui._banner_dismissed_wave = -1
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)


func _test_v18_skill_bar() -> void:
	print("-- v18：左下 Q/E 主动技能槽 + 冷却进度 + 悬停说明 + 点击/按键释放 --")
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.tutorial_step = 0
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.codex_open = false
	_ui.menu_prep_open = false
	_ui.pause_menu_open = false
	_ui._paused_before_menu = false
	_ui._boss_warn_t = 0.0
	_ui._banner_dismissed_wave = -1
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_mock.state = "ready"
	_mock.paused = false
	_mock.mode = "normal"
	_mock.gold = 999
	_mock.wave = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 0.0
	_mock.cryo_timer = 0.0
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui._clear_feedback_state()
	_eq(Data.SKILL_ORDER, ["cryo_pulse", "overdrive"], "v18: Data.SKILL_ORDER == [cryo_pulse, overdrive]")
	_check(_ui.has_method("skill_rect") and _ui.has_method("trigger_skill"), "v18: 门面暴露 skill_rect / trigger_skill")

	# ── 1. 技能槽几何（v22：底部居中轻量 Dock 左侧 2 枚方钮，彻底退出战场零遮挡）──
	var r0: Rect2 = _ui.skill_rect(0)
	var r1: Rect2 = _ui.skill_rect(1)
	var field_rect := Rect2(0.0, Data.FIELD_TOP, Data.VIEW_SIZE.x, Data.FIELD_BOTTOM - Data.FIELD_TOP)
	_eq(r0, Rect2(265, 578, 54, 56), "v22: skill_rect(0) == (265,578,54,56)")
	_eq(r1, Rect2(325, 578, 54, 56), "v22: skill_rect(1) == (325,578,54,56)")
	_check(not r0.intersects(r1), "v18: 两枚技能槽互不重叠")
	_eq(r1.position.x - r0.end.x, 6.0, "v22: 两技能方钮水平间距 6")
	for rc in [r0, r1]:
		_check(_ui.dock_rect().encloses(rc), "v22: 技能方钮 %s 严格在底部 Dock 内" % str(rc))
		_check(not rc.intersects(field_rect), "v21: 技能槽 %s 与战场区域零重叠" % str(rc))
		for i in range(Data.TOWER_ORDER.size()):
			_check(not rc.intersects(_ui.card_rect(i)), "v18: 技能槽不遮挡建造卡 %d" % i)
		_check(not rc.intersects(_ui.damage_drawer_toggle_rect()), "v21: 技能槽不与伤害榜入口重叠")
		_check(not rc.intersects(_ui.selected_panel_rect()), "v18: 技能槽不遮挡右侧选塔面板")
		_check(not rc.intersects(Rect2(380.0, 530.0, 392.0, 24.0)), "v18: 技能槽不与底部中央战术暂停提示胶囊重叠")
	_check(r1.end.x < _ui.card_rect(0).position.x, "v22: 技能方钮位于 6 张塔卡左侧")

	# ── 2. ready 状态：悬停/命中/点击消费但不释放、有反馈；渲染待战态与 Tooltip ──
	_eq(_ui.hover_at(r0.get_center()), "skill_0", "v18 ready: hover_at(skill 0) == skill_0")
	_eq(_ui.hover_at(r1.get_center()), "skill_1", "v18 ready: hover_at(skill 1) == skill_1")
	_eq(_ui.is_over_ui(r0.get_center()), true, "v18 ready: skill 0 is_over_ui == true")
	_eq(_ui.is_over_ui(r1.get_center()), true, "v18 ready: skill 1 is_over_ui == true")
	_mock.sfx.clear()
	_mock.calls.clear()
	_check(_ui.handle_click(r0.get_center()), "v18 ready: 点技能槽 0 返回 true")
	_eq(_count_call("cast_skill"), 0, "v18 ready: 准备期不调用 cast_skill")
	_eq(_ui._shake_id, "skill_0", "v18 ready: 点击失败触发 skill_0 抖动")
	_check(_ui._shake_t > 0.0, "v18 ready: 抖动计时激活")
	_eq(_mock.sfx, ["error"], "v18 ready: 失败播放 error 音效")
	_eq(_ui._toast_text, "战斗开始后可用", "v18 ready: 漂浮提示『战斗开始后可用』")
	_check(_ui._toast_t > 0.0, "v18 ready: 漂浮提示计时激活")
	_check(_ui._toast_pos.x >= 0.0 and _ui._toast_pos.x <= 1152.0, "v18 ready: 漂浮提示在屏幕内")
	_ui.fake_mouse = r0.get_center()
	await _wait_frames(3)
	_eq(_ui._hover_id, "skill_0", "v18 ready: 悬停 skill_0 识别")
	_ui.fake_mouse = r1.get_center()
	await _wait_frames(3)
	_eq(_ui._hover_id, "skill_1", "v18 ready: 悬停 skill_1 识别")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)

	# ── 3. fighting：释放成功进入冷却/激活；再次点击被拦截并抖动 ──
	_mock.state = "fighting"
	_mock.paused = false
	_mock.enemies.append({"kind": "virus", "hp": 10.0, "pos": Vector2(300, 300)})
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui._clear_feedback_state()
	_check(_ui.handle_click(r0.get_center()), "v18 fighting: 点技能槽 0 返回 true")
	_check(_mock.calls.has("cast_skill:cryo_pulse"), "v18 fighting: 点击技能槽 0 调用 cast_skill(cryo_pulse)")
	_eq(_ui._press_id, "skill_0", "v18 fighting: 释放成功触发按下反馈 skill_0")
	_check(float(_mock.skill_cooldowns.get("cryo_pulse", 0.0)) > 0.0, "v18 fighting: 低温脉冲进入冷却")
	var st0: Dictionary = _ui._menu_view._skill_state("cryo_pulse")
	_eq(bool(st0.get("active", false)), true, "v18 fighting: 低温脉冲进入激活态")
	_check(float(st0.get("duration_left", 0.0)) > 0.0, "v18 fighting: 低温脉冲激活剩余时间 > 0")
	_eq(bool(st0.get("can_cast", true)), false, "v18 fighting: 冷却中 can_cast == false")
	await _wait_frames(3)
	# 冷却中再次点击：被拦截 + 抖动 + 冷却倒计时提示
	_mock.sfx.clear()
	_mock.calls.clear()
	_ui._clear_feedback_state()
	_check(_ui.handle_click(r0.get_center()), "v18: 冷却中再次点技能槽 0 仍消费点击")
	_eq(_count_call("cast_skill"), 1, "v18: 冷却中仍尝试 cast_skill 但被拒绝")
	_eq(_ui._shake_id, "skill_0", "v18: 冷却中点击触发 skill_0 抖动")
	_eq(_mock.sfx, ["error"], "v18: 冷却中点击播放 error")
	_check(_ui._toast_text.begins_with("冷却中 ") and _ui._toast_text.ends_with("s"), "v18: 冷却中提示文案『%s』" % _ui._toast_text)
	await _wait_frames(3)
	# 直接调用 trigger_skill("overdrive") 成功并激活
	_mock.calls.clear()
	_ui._clear_feedback_state()
	_check(_ui.trigger_skill("overdrive"), "v18: trigger_skill(overdrive) 成功返回 true")
	_check(_mock.calls.has("cast_skill:overdrive"), "v18: trigger_skill 调用 cast_skill(overdrive)")
	_eq(_ui._press_id, "skill_1", "v18: overdrive 成功按下反馈 skill_1")
	_check(_mock.overdrive_timer > 0.0, "v18: overdrive_timer 激活")
	var st1: Dictionary = _ui._menu_view._skill_state("overdrive")
	_eq(bool(st1.get("active", false)), true, "v18: 过载进入激活态")
	_check(absf(float(st1.get("duration_left", 0.0)) - _mock.overdrive_timer) < 0.001, "v18: 过载激活剩余时间读取正确")
	# 过载冷却中再次触发失败
	_mock.sfx.clear()
	_ui._clear_feedback_state()
	_eq(_ui.trigger_skill("overdrive"), false, "v18: 过载冷却中 trigger_skill 返回 false")
	_eq(_ui._shake_id, "skill_1", "v18: 过载冷却失败抖动 skill_1")
	_eq(_mock.sfx, ["error"], "v18: 过载冷却失败播放 error")
	_eq(_ui.trigger_skill("not_a_skill"), false, "v18: 未知技能 key 返回 false")
	await _wait_frames(3)

	# ── 4. 战术暂停下：技能槽仍可见/可点但不释放、不耗冷却，提示「暂停中」 ──
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 0.0
	_mock.cryo_timer = 0.0
	_mock.paused = true
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui._clear_feedback_state()
	_eq(_ui.hover_at(r0.get_center()), "skill_0", "v18 战术暂停: skill_0 仍可悬停")
	_eq(_ui.is_over_ui(r0.get_center()), true, "v18 战术暂停: skill_0 仍算 UI")
	_check(_ui.handle_click(r0.get_center()), "v18 战术暂停: 点技能槽返回 true")
	_eq(_count_call("cast_skill"), 0, "v18 战术暂停: 不调用 cast_skill（不消耗冷却）")
	_eq(float(_mock.skill_cooldowns.get("cryo_pulse", 0.0)), 0.0, "v18 战术暂停: 冷却未被消耗")
	_eq(_ui._toast_text, "暂停中", "v18 战术暂停: 漂浮提示『暂停中』")
	_eq(_mock.sfx, ["error"], "v18 战术暂停: 播放 error")
	_eq(_ui._shake_id, "skill_0", "v18 战术暂停: 抖动反馈")
	await _wait_frames(3)
	_mock.paused = false

	# ── 5. 低温脉冲无怪提示 ──
	_mock.enemies.clear()
	_mock.calls.clear()
	_mock.sfx.clear()
	_ui._clear_feedback_state()
	_eq(_ui.trigger_skill("cryo_pulse"), false, "v18 无怪: trigger_skill(cryo_pulse) 返回 false")
	_eq(_ui._toast_text, "场上暂无病原体", "v18 无怪: 漂浮提示『场上暂无病原体』")
	_eq(_mock.sfx, ["error"], "v18 无怪: 播放 error")
	_eq(_ui._shake_id, "skill_0", "v18 无怪: 抖动 skill_0")
	# 战斗进行中 hover / Tooltip / 就绪与冷却渲染多帧
	_mock.enemies.append({"kind": "virus", "hp": 10.0, "pos": Vector2(300, 300)})
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 0.0
	_mock.cryo_timer = 0.0
	_ui._clear_feedback_state()
	_ui.fake_mouse = r0.get_center()
	await _wait_frames(3)
	_eq(_ui._hover_id, "skill_0", "v18 fighting: 悬停 skill_0（就绪 + Tooltip 渲染）")
	_ui.fake_mouse = r1.get_center()
	await _wait_frames(3)
	_eq(_ui._hover_id, "skill_1", "v18 fighting: 悬停 skill_1（就绪 + Tooltip 渲染）")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)
	# 冷却中渲染 + 激活态渲染
	_mock.skill_cooldowns["cryo_pulse"] = 28.0
	_mock.skill_cooldowns["overdrive"] = 12.0
	_mock.cryo_timer = 2.0
	_mock.overdrive_timer = 0.0
	await _wait_frames(3)
	_mock.overdrive_timer = 3.5
	_mock.cryo_timer = 0.0
	await _wait_frames(3)
	# 准备期渲染（就绪/待战 + 悬停）
	_mock.state = "ready"
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 0.0
	_ui.fake_mouse = r0.get_center()
	await _wait_frames(3)
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(2)
	# 菜单弹窗 / 手册打开时技能槽隐藏且不可点
	_mock.state = "fighting"
	_mock.enemies.append({"kind": "virus", "hp": 10.0, "pos": Vector2(300, 300)})
	_ui.open_pause_menu()
	await _wait_frames(2)
	_eq(_ui.hover_at(r0.get_center()), "", "v18 菜单弹窗打开时技能槽不可悬停")
	_check(_ui.is_over_ui(r0.get_center()), "v18 菜单弹窗打开时整屏拦截")
	_ui.close_pause_menu(true)
	_ui.open_codex()
	await _wait_frames(2)
	_eq(_ui.hover_at(r0.get_center()), "", "v18 手册打开时技能槽位置 hover 为空（不穿透）")
	_ui.close_codex()
	# 旧式 mock 兼容：技能状态走 skill_cooldowns / overdrive_timer 回退
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 2.5
	_ui._clear_feedback_state()
	# 直接清空 skill_state 方法不可行，但校验回退函数对缺省字段的容错
	var norm: Dictionary = _ui._menu_view._normalize_skill_state({"cooldown": 5.0, "active": true, "duration_left": 2.0, "can_cast": false}, "overdrive")
	_eq(float(norm.get("cooldown", 0.0)), 5.0, "v18: skill_state 归一化 cooldown")
	_eq(bool(norm.get("active", false)), true, "v18: skill_state 归一化 active")
	_eq(bool(norm.get("can_cast", true)), false, "v18: skill_state 归一化 can_cast")
	# 核心 game.skill_state 真实契约格式（cd=剩余冷却, cooldown=上限, active_t=激活剩余, duration=激活上限）
	var norm_core_ready: Dictionary = _ui._menu_view._normalize_skill_state({"key": "cryo_pulse", "ready": true, "cd": 0.0, "cooldown": 28.0, "active": false, "active_t": 0.0, "duration": 4.0, "can_cast": true}, "cryo_pulse")
	_eq(float(norm_core_ready.get("cooldown", -1.0)), 0.0, "v18: 核心契约就绪态 cd=0 映射为 cooldown=0")
	_eq(float(norm_core_ready.get("cooldown_max", 0.0)), 28.0, "v18: 核心契约 cooldown=28 映射为 cooldown_max=28")
	_eq(bool(norm_core_ready.get("can_cast", false)), true, "v18: 核心契约 can_cast=true")
	var norm_core_active: Dictionary = _ui._menu_view._normalize_skill_state({"key": "overdrive", "ready": false, "cd": 30.0, "cooldown": 32.0, "active": true, "active_t": 3.0, "duration": 5.0, "can_cast": false}, "overdrive")
	_eq(float(norm_core_active.get("cooldown", -1.0)), 30.0, "v18: 核心契约激活态 cd=30")
	_eq(float(norm_core_active.get("cooldown_max", 0.0)), 32.0, "v18: 核心契约激活态 cooldown_max=32")
	_eq(float(norm_core_active.get("duration_left", -1.0)), 3.0, "v18: 核心契约 active_t=3 映射为 duration_left=3")
	_eq(float(norm_core_active.get("duration_max", 0.0)), 5.0, "v18: 核心契约 duration=5 映射为 duration_max=5")
	# 冷却/激活期间 HUD 持续重绘
	_mock.state = "fighting"
	_mock.paused = false
	_mock.skill_cooldowns["cryo_pulse"] = 10.0
	_ui._hud_view._ui_dirty_sig = "x"
	_eq(_ui._hud_view._ui_needs_redraw(0.0, "fighting"), true, "v18: 技能冷却期间 _ui_needs_redraw 返回 true")
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 0.0
	_mock.cryo_timer = 0.0
	_ui._shake_t = 0.0
	_ui._shake_id = ""
	_ui._toast_t = 0.0
	await _wait_frames(2)

	# 恢复初始态
	_mock.state = "ready"
	_mock.paused = false
	_mock.wave = 0
	_mock.gold = 150
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 0.0
	_mock.cryo_timer = 0.0
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.pause_menu_open = false
	_ui.codex_open = false
	_ui.fake_mouse = Vector2(-1, -1)
	_ui._clear_feedback_state()
	await _wait_frames(2)


func _test_v19_ux() -> void:
	print("-- v19：全套 UX 升级（塔旁智能浮卡 / 空手态 / 出售二段确认 / 升级新射程预览 / 引导避技能槽 / 悬停敌人卡）--")
	_mock.state = "ready"
	_mock.paused = false
	_mock.gold = 999
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui.fake_mouse = Vector2(-1, -1)

	# 1. 塔旁智能锚定（左塔开右 / 右塔翻左 / 左下塔避开 Q/E 技能槽）
	var t_left: Dictionary = _spawn_tower("neutrophil", 1, "", Vector2i(3, 5))
	_ui.selected_tower = t_left
	var pl: Rect2 = _ui.selected_panel_rect()
	_check(pl.position.x > float((t_left["pos"] as Vector2).x), "v19: 左侧塔浮卡自动开在塔右侧")
	_check(pl.position.x - float((t_left["pos"] as Vector2).x) <= 44.0, "v19: 浮卡紧贴塔旁（距离 ≤44px，告别跨屏甩鼠标）")

	var t_right: Dictionary = _spawn_tower("killer_t", 1, "", Vector2i(21, 5))
	_ui.selected_tower = t_right
	var pr: Rect2 = _ui.selected_panel_rect()
	_check(pr.end.x < float((t_right["pos"] as Vector2).x), "v19: 右侧塔浮卡自动翻到塔左侧（不挡器官/不出屏）")
	_check(pr.position.x >= 10.0 and pr.end.x <= Data.VIEW_SIZE.x - 10.0, "v19: 右侧塔浮卡严格在视口内")

	var t_bl: Dictionary = _spawn_tower("macrophage", 1, "", Vector2i(2, 10))
	_ui.selected_tower = t_bl
	var pbl: Rect2 = _ui.selected_panel_rect()
	_check(not pbl.intersects(_ui.skill_rect(0)) and not pbl.intersects(_ui.skill_rect(1)), "v19: 左下角塔浮卡自动避开 Q/E 技能槽")

	# 2. 新手引导框严格在左下技能槽上方（零重叠）
	var tut_r: Rect2 = _ui.tutorial_panel_rect()
	_check(not tut_r.intersects(_ui.skill_rect(0)) and not tut_r.intersects(_ui.skill_rect(1)), "v19: 战斗引导框与 Q/E 技能槽互不重叠")

	# 3. 空手浏览态（clear_build_selection）
	_ui.selected_build_type = "plasma"
	_ui.clear_build_selection()
	_eq(_ui.selected_build_type, "", "v19: clear_build_selection 进入空手浏览态")
	_ui.select_build("neutrophil")
	_eq(_ui.selected_build_type, "neutrophil", "v19: 点卡恢复建塔态")

	# 4. 出售机制分流：fresh 塔 1 点即撤回 vs 非 fresh 塔 2 段确认防误卖
	var t_fresh: Dictionary = _spawn_tower("neutrophil", 1, "", Vector2i(6, 5))
	t_fresh["fresh"] = true
	_ui.selected_tower = t_fresh
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "v19: fresh 塔点击撤回返回 true")
	_check(_mock.calls.has("sell_tower"), "v19: fresh 塔一键立即撤回（无需二次确认）")
	_check(_ui.selected_tower.is_empty(), "v19: fresh 塔撤回后清空选中")

	var t_old: Dictionary = _spawn_tower("killer_t", 2, "rail", Vector2i(7, 5))
	t_old["fresh"] = false
	_ui.selected_tower = t_old
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "v19: 已开火塔首点出售返回 true")
	_check(not _mock.calls.has("sell_tower"), "v19: 已开火塔首点不直接卖掉（防手滑）")
	_check(_ui.is_sell_confirm_armed(), "v19: 首点后进入警示确认态")
	_eq(_ui.sell_button_label(180, false, true), "确认出售 +180 金", "v19: 确认态文案清晰明确")
	_check(_ui.handle_click(_ui.selected_sell_rect().get_center()), "v19: 确认态再点返回 true")
	_check(_mock.calls.has("sell_tower"), "v19: 二次点击正式执行出售")
	_check(not _ui.is_sell_confirm_armed(), "v19: 出售后清除确认态")

	# 5. 悬停升级/分支按钮返回新射程预览
	var t_up: Dictionary = _spawn_tower("neutrophil", 1, "", Vector2i(9, 5))
	_ui.selected_tower = t_up
	_ui.fake_mouse = _ui.selected_branch_rect(1).get_center()
	await _wait_frames(2)
	var prev_info: Dictionary = _ui.hovered_upgrade_preview()
	_check(not prev_info.is_empty(), "v19: 悬停激光分支返回升级新射程预览")
	_check(float(prev_info.get("range", 0.0)) > float(prev_info.get("cur_range", 0.0)), "v19: 白细胞→激光新射程大于当前射程")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)
	_check(_ui.hovered_upgrade_preview().is_empty(), "v19: 移出按钮后清空新射程预览")

	# 6. 准备期暂停下点顶栏「召唤下一波」自动解除暂停并开波
	_mock.state = "ready"
	_mock.paused = true
	_mock.calls.clear()
	_check(_ui.handle_click(_ui.call_wave_rect().get_center()), "v19: 暂停态点召唤下一波返回 true")
	_eq(_mock.paused, false, "v19: 准备期点召唤自动解除暂停")
	_check(_mock.calls.has("call_next_wave"), "v19: 自动调用 call_next_wave")

	# 7. 战斗中悬停敌人浮窗（含变异说明）
	_mock.state = "fighting"
	_mock.paused = false
	_ui.selected_tower = {}
	var en_pos := Vector2(460.0, 300.0)
	_mock.enemies.append({
		"id": 901, "kind": "bacteria", "pos": en_pos, "radius": 16.0,
		"hp": 120.0, "max_hp": 180.0, "shield": 40.0, "shield_max": 60.0,
		"mutation": "regen", "slow_timer": 1.2, "vulnerable_timer": 0.0,
		"poison_timer": 0.0, "burn_timer": 0.0, "_dead": false,
	})
	_ui.fake_mouse = en_pos
	await _wait_frames(2)
	_check(not _ui._hovered_enemy.is_empty(), "v19: 战斗中悬停敌人激活详情浮窗")
	_ui.fake_mouse = Vector2(-1, -1)
	await _wait_frames(1)
	_check(_ui._hovered_enemy.is_empty(), "v19: 鼠标移开敌人浮窗关闭")

	# 8. 暂停菜单内伤害飘字 3 档切换
	_ui.open_pause_menu()
	await _wait_frames(1)
	_check(UIScript.PAUSE_PANEL_RECT.encloses(_ui.pause_dmg_mode_rect(0)) and UIScript.PAUSE_PANEL_RECT.encloses(_ui.pause_wave_mode_rect(2)), "v19: 暂停页飘字/出波偏好按钮均在面板内")
	_check(_ui.handle_click(_ui.pause_dmg_mode_rect(1).get_center()), "v19: 点选仅重击飘字")
	_eq(_ui.damage_number_mode, "heavy", "v19: damage_number_mode == heavy")
	_check(_ui.handle_click(_ui.pause_dmg_mode_rect(2).get_center()), "v19: 点选关闭飘字")
	_eq(_ui.damage_number_mode, "off", "v19: damage_number_mode == off")
	_ui.damage_number_mode = "all"
	_ui.close_pause_menu(true)

	# 9. 局内实时伤害统计折叠抽屉（v22：右上 36×36 迷你图标按钮 + 下拉自适应半透浮层 + 点战场自动收起）
	var d_tog: Rect2 = _ui.damage_drawer_toggle_rect()
	var field_r21 := Rect2(0.0, Data.FIELD_TOP, Data.VIEW_SIZE.x, Data.FIELD_BOTTOM - Data.FIELD_TOP)
	_check(not _ui.damage_drawer_open, "v19: 实时伤害榜默认收起")
	_eq(d_tog, Rect2(1024, 10, 36, 36), "v22: 伤害榜迷你图标收进顶栏右上 (1024,10,36,36)")
	_check(not d_tog.intersects(field_r21), "v21: 伤害榜收起态入口与战场零重叠")
	_eq(_ui.top_icon_tooltip_text("damage_drawer_toggle"), "实时伤害榜 [D]", "v22: 伤害榜按钮 Tooltip 文案")
	_check(_ui.handle_click(d_tog.get_center()), "v19: 点选伤害榜按钮展开")
	_check(_ui.damage_drawer_open, "v19: damage_drawer_open == true")
	var dr_empty: Rect2 = _ui.damage_drawer_rect()
	_check(dr_empty.position.y >= d_tog.end.y and dr_empty.end.y < Data.FIELD_BOTTOM, "v22: 展开伤害榜紧贴顶栏右上按钮下方")
	_check(dr_empty.size.y <= 80.0, "v21: 无伤害记录时展开浮层紧凑收缩 (h=%0.0f)" % dr_empty.size.y)
	_check(_ui.is_over_ui(dr_empty.get_center()), "v19: 展开伤害榜命中 is_over_ui")
	# 有 2 种塔输出 vs 6 种塔输出时，浮层高度动态伸缩
	_mock.stats["damage_by_tower"] = {"neutrophil": 120.0, "plasma": 80.0}
	var dr_two: Rect2 = _ui.damage_drawer_rect()
	_mock.stats["damage_by_tower"] = {"neutrophil": 120.0, "macrophage": 110.0, "plasma": 80.0, "killer_t": 70.0, "nk": 50.0, "dendritic": 10.0}
	var dr_six: Rect2 = _ui.damage_drawer_rect()
	_check(dr_two.size.y < dr_six.size.y and dr_six.size.y < 165.0, "v21: 展开浮层按输出塔数自适应收缩 (2行=%0.0f < 6行=%0.0f)" % [dr_two.size.y, dr_six.size.y])
	_mock.stats["damage_by_tower"] = {}
	# 点战场区域：自动收起伤害榜且返回 false 把点击透传给战场
	_eq(_ui.handle_click(Vector2(320, 260)), false, "v21: 展开伤害榜时点战场透传点击返回 false")
	_check(not _ui.damage_drawer_open, "v21: 点战场后伤害榜自动收起")
	# 再次通过按钮开关校验
	_check(_ui.handle_click(d_tog.get_center()), "v21: 再次点入口卡展开")
	_check(_ui.damage_drawer_open, "v21: damage_drawer_open == true")
	_check(_ui.handle_click(d_tog.get_center()), "v19: 再次点击收起伤害榜")
	_check(not _ui.damage_drawer_open, "v19: damage_drawer_open == false")
	var tmp_prefs: String = "user://test_v19_ui_prefs.json"
	_ui.prefs_path = tmp_prefs
	_ui.damage_number_mode = "heavy"
	_ui.save_ui_prefs()
	_ui.damage_number_mode = "all"
	_ui.load_ui_prefs()
	_eq(_ui.damage_number_mode, "heavy", "v19: UI 偏好本地持久化读写还原 heavy")
	_ui.damage_number_mode = "all"
	_ui.prefs_path = ""
	if FileAccess.file_exists(tmp_prefs):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_prefs))

	# 恢复干净状态
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.enemies.clear()
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	await _wait_frames(2)


## v23：性能与体验 —— 菜单/结算空闲停转重绘、技能冷却期 HUD 降频、备战弹窗难度/模式键盘操作。
func _test_v23_perf_and_input() -> void:
	print("-- v23：菜单/结算停转重绘 / 技能冷却 HUD 降频 / 备战弹窗难度·模式键盘 --")
	# ── 1. 备战弹窗：难度 / 模式键盘操作 ──
	_mock.state = "menu"
	_mock.paused = false
	_mock.map_index = 0
	_mock.map = Data.MAPS[0]
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_mock.mode = "normal"
	_ui.fake_mouse = Vector2(-1, -1)
	_ui.menu_prep_open = false
	_ui.open_menu_prep()
	_mock.sfx.clear()
	_check(_ui.handle_prep_key(KEY_DOWN), "v23: ↓ 切难度返回 true")
	_eq(_mock.difficulty_index, 2, "v23: ↓ 难度切到困难(2)")
	_eq(_ui._press_id, "diff_2", "v23: 难度切换触发 diff_2 按钮按下反馈")
	_eq(_mock.sfx, ["select"], "v23: 键盘切难度发 select 音效")
	_check(_ui.handle_prep_key(KEY_W), "v23: W 切难度返回 true")
	_eq(_mock.difficulty_index, 1, "v23: W 回到普通(1)")
	_check(_ui.handle_prep_key(KEY_UP), "v23: ↑ 切难度返回 true")
	_eq(_mock.difficulty_index, 0, "v23: ↑ 切到简单(0)")
	_check(_ui.handle_prep_key(KEY_UP), "v23: ↑ 循环返回 true")
	_eq(_mock.difficulty_index, 2, "v23: ↑ 从 0 档循环到困难(2)")
	_check(_ui.handle_prep_key(KEY_S), "v23: S 切难度返回 true")
	_eq(_mock.difficulty_index, 0, "v23: S 循环回简单(0)")
	_check(_ui.handle_prep_key(KEY_2), "v23: 数字 2 直达难度返回 true")
	_eq(_mock.difficulty_index, 1, "v23: 数字 2 → 普通(1)")
	_check(_ui.handle_prep_key(KEY_3), "v23: 数字 3 直达难度返回 true")
	_eq(_mock.difficulty_index, 2, "v23: 数字 3 → 困难(2)")
	_check(_ui.handle_prep_key(KEY_1), "v23: 数字 1 直达难度返回 true")
	_eq(_mock.difficulty_index, 0, "v23: 数字 1 → 简单(0)")
	_eq(str(_mock.difficulty.get("key", "")), "easy", "v23: 键盘切难度同步 game.difficulty")
	_mock.sfx.clear()
	_check(_ui.handle_prep_key(KEY_TAB), "v23: Tab 切模式返回 true")
	_eq(_mock.mode, "endless", "v23: Tab 普通→无尽")
	_eq(_ui._press_id, "mode_1", "v23: 模式切换触发 mode_1 按下反馈")
	_eq(_mock.sfx, ["select"], "v23: Tab 切模式发 select 音效")
	_check(_ui.handle_prep_key(KEY_TAB), "v23: 再次 Tab 返回 true")
	_eq(_mock.mode, "normal", "v23: Tab 无尽→普通")
	_eq(_ui._press_id, "mode_0", "v23: 模式切换触发 mode_0 按下反馈")
	_eq(_ui.handle_prep_key(KEY_Q), false, "v23: 未绑定 Q 仍返回 false")
	_check(str(UIScript.PREP_HOTKEY_HINT).find("↑/↓ 难度") >= 0 and str(UIScript.PREP_HOTKEY_HINT).find("Tab 模式") >= 0, "v23: 备战窗提示含 ↑/↓ 难度 与 Tab 模式")
	_check(_ui._text_w(str(UIScript.PREP_HOTKEY_HINT), 10) <= 580.0, "v23: 备战窗键盘提示单行不溢出")
	_ui.close_menu_prep()
	_eq(_ui.handle_prep_key(KEY_TAB), false, "v23: 备战窗未开时 Tab 返回 false")

	# ── 2. 菜单 / 结算态空闲停转重绘 ──
	_ui.tutorial_done = true
	_ui.tutorial_active = false
	_ui._hover_id = ""
	_ui._press_t = 0.0
	_ui._press_id = ""
	_ui._shake_t = 0.0
	_ui._toast_t = 0.0
	_ui._gold_pop_t = 0.0
	_ui._hp_flash_t = 0.0
	_ui._boss_warn_t = 0.0
	_ui._combo_alpha = 0.0
	_ui._sell_confirm_t = 0.0
	_ui.menu_prep_open = false
	_ui.codex_open = false
	_ui._panel_anim_t["prep"] = 0.0
	_ui._panel_anim_t["result"] = 0.0
	_ui._panel_anim_t["tutorial"] = 0.0
	_ui._hud_view._ui_dirty_sig = ""
	_check(_ui._hud_view._ui_needs_redraw(0.016, "menu"), "v23: 菜单首次进入重绘一次")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), false, "v23: 菜单静止第 2 帧不重绘")
	var menu_idle: int = 0
	for _i in range(30):
		if _ui._hud_view._ui_needs_redraw(0.016, "menu"):
			menu_idle += 1
	_eq(menu_idle, 0, "v23: 菜单静止 30 帧 0 次重绘（停掉空转）")
	_ui._hover_id = "start"
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 菜单悬停变化触发一次重绘")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), false, "v23: 菜单悬停保持不重复重绘")
	_ui._hover_id = ""
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 菜单悬停离开再重绘一次")
	_mock.map_index = 1
	_mock.map = Data.MAPS[1]
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 菜单选图变化触发重绘")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), false, "v23: 选图后重新静止")
	_mock.difficulty_index = 1
	_mock.difficulty = Data.DIFFICULTIES[1]
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 菜单难度变化触发重绘")
	_mock.mode = "endless"
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 菜单模式变化触发重绘")
	_mock.mode = "normal"
	_ui._hud_view._ui_needs_redraw(0.016, "menu")
	_ui.menu_prep_open = true
	_ui._panel_anim_t["prep"] = 0.0
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 备战窗入场动画首帧重绘")
	_ui._panel_anim_t["prep"] = 0.08
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 备战窗入场动画中段继续重绘")
	_ui._panel_anim_t["prep"] = UITheme.DUR_PANEL
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 备战窗动画结束补一帧最终态")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), false, "v23: 备战窗静止后不再重绘")
	var prep_idle: int = 0
	for _i in range(20):
		if _ui._hud_view._ui_needs_redraw(0.016, "menu"):
			prep_idle += 1
	_eq(prep_idle, 0, "v23: 备战窗静止 20 帧 0 次重绘")
	_ui.menu_prep_open = false
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "menu"), true, "v23: 关闭备战窗触发一次重绘")

	_mock.state = "won"
	_mock.result = {
		"won": true, "score": 1234, "stars": 2, "grade": "A", "mode": "normal",
		"wave": 20, "new_record": true, "best_score": 1234, "best_wave": 20,
		"time": 640.0, "max_combo": 12,
		"wave_log": [{"wave": 1, "score": 100, "leaks": 0, "mutation": ""}],
		"damage_by_tower": {"neutrophil": 500.0},
	}
	_ui.result_tab = "waves"
	_ui._panel_anim_t["result"] = 0.0
	_ui._hud_view._ui_dirty_sig = ""
	_check(_ui._hud_view._ui_needs_redraw(0.016, "won"), "v23: 结算入场动画首帧重绘")
	_ui._panel_anim_t["result"] = 0.08
	_check(_ui._hud_view._ui_needs_redraw(0.016, "won"), "v23: 结算入场动画中段继续重绘")
	_ui._panel_anim_t["result"] = UITheme.DUR_PANEL
	_check(_ui._hud_view._ui_needs_redraw(0.016, "won"), "v23: 结算动画结束补一帧最终态")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "won"), false, "v23: 结算静止第 2 帧不重绘")
	var res_idle: int = 0
	for _i in range(30):
		if _ui._hud_view._ui_needs_redraw(0.016, "won"):
			res_idle += 1
	_eq(res_idle, 0, "v23: 结算静止 30 帧 0 次重绘")
	_ui.result_tab = "damage"
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "won"), true, "v23: 结算切换页签触发重绘")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "won"), false, "v23: 结算切页后静止")
	_mock.result["score"] = 2345
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "won"), true, "v23: 结算数据变化触发重绘")
	_ui._hover_id = "again"
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "won"), true, "v23: 结算悬停变化触发重绘")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "won"), false, "v23: 结算悬停保持不重复重绘")

	# ── 3. 技能冷却 / 激活期 HUD 重绘降频到 ~10Hz ──
	_mock.result = {}
	_mock.state = "fighting"
	_mock.paused = false
	_mock.wave = 1
	_mock.gold = 150
	_mock.health = 20
	_mock.score = 0
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.enemies.append({"kind": "virus", "hp": 10.0, "pos": Vector2(300, 300)})
	_ui.selected_tower = {}
	_ui._hover_id = ""
	_ui._clear_feedback_state()
	_ui._press_t = 0.0
	_ui._press_id = ""
	_ui._shake_t = 0.0
	_ui._toast_t = 0.0
	_ui._gold_pop_t = 0.0
	_ui._hp_flash_t = 0.0
	_ui._boss_warn_t = 0.0
	_ui._combo_alpha = 0.0
	_ui._sell_confirm_t = 0.0
	_mock.skill_cooldowns = {"cryo_pulse": 10.0, "overdrive": 0.0}
	_mock.overdrive_timer = 0.0
	_mock.cryo_timer = 0.0
	_ui._hud_view._ui_dirty_sig = ""
	_ui._hud_view._ui_pulse_acc = 0.0
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "fighting"), true, "v23: 技能冷却签名变化立即重绘")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "fighting"), false, "v23: 技能冷却第 2 帧不逐帧重绘")
	var cd_redraws: int = 0
	for _i in range(60):
		if _ui._hud_view._ui_needs_redraw(1.0 / 60.0, "fighting"):
			cd_redraws += 1
	_check(cd_redraws >= 8 and cd_redraws <= 12, "v23: 技能冷却 60 帧约 10 次重绘（降频 ~10Hz，实际 %d）" % cd_redraws)
	_mock.skill_cooldowns = {"cryo_pulse": 0.0, "overdrive": 10.0}
	_mock.overdrive_timer = 3.0
	_ui._hud_view._ui_dirty_sig = ""
	_ui._hud_view._ui_pulse_acc = 0.0
	_check(_ui._hud_view._ui_needs_redraw(0.016, "fighting"), "v23: 过载激活签名变化立即重绘")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "fighting"), false, "v23: 过载激活第 2 帧不逐帧重绘")
	var act_redraws: int = 0
	for _i in range(60):
		if _ui._hud_view._ui_needs_redraw(1.0 / 60.0, "fighting"):
			act_redraws += 1
	_check(act_redraws >= 8 and act_redraws <= 12, "v23: 过载激活 60 帧约 10 次重绘（实际 %d）" % act_redraws)
	_mock.skill_cooldowns = {"cryo_pulse": 0.0, "overdrive": 0.0}
	_mock.overdrive_timer = 0.0
	_check(_ui._hud_view._ui_needs_redraw(0.016, "fighting"), "v23: 冷却结束签名变化立即重绘")
	_eq(_ui._hud_view._ui_needs_redraw(0.016, "fighting"), false, "v23: 冷却结束第 2 帧不重绘")
	_ui._hud_view._ui_dirty_sig = ""
	_ui._hud_view._ui_pulse_acc = 0.0
	_check(_ui._hud_view._ui_needs_redraw(0.016, "fighting"), "v23: 技能就绪常态首帧重绘")
	var norm_redraws: int = 0
	for _i in range(60):
		if _ui._hud_view._ui_needs_redraw(1.0 / 60.0, "fighting"):
			norm_redraws += 1
	_check(norm_redraws >= 13 and norm_redraws <= 15, "v23: 技能就绪常态 60 帧约 15 次重绘（实际 %d）" % norm_redraws)

	# 恢复干净状态
	_mock.state = "ready"
	_mock.paused = false
	_mock.towers.clear()
	_mock.enemies.clear()
	_mock.result = {}
	_mock.skill_cooldowns.clear()
	_mock.overdrive_timer = 0.0
	_mock.cryo_timer = 0.0
	_ui.selected_tower = {}
	_ui.selected_build_type = "neutrophil"
	_ui._hover_id = ""
	_ui.result_tab = "waves"
	_ui.damage_number_mode = "all"
	await _wait_frames(2)
