extends SceneTree
## 无头测试：scripts/game.gd（v3 迷宫塔防玩法核心）
## 运行：godot --headless --path "/Users/czy/Desktop/细胞阵地" --script res://tests/test_game.gd

const GameCore := preload("res://scripts/game.gd")
const Data := preload("res://scripts/data.gd")

const ALLOWED_SFX := [
	"shoot_neutrophil", "shoot_macrophage", "shoot_plasma", "shoot_killer",
	"shoot_laser", "shoot_toxin", "shoot_weaken", "shoot_rail",
	"shoot_nk", "shoot_frost", "boss_kill",
	"hit", "kill", "splash", "leak", "place", "upgrade", "sell",
	"wave_start", "wave_clear", "won", "lost", "click", "error",
	"boss", "shield_break", "split", "boss_skill", "mutation",
	"combo", "execute", "select", "skill_cryo", "skill_overdrive",
]
const ALLOWED_EVENTS := [
	"restart", "wave_start", "early_bonus", "boss_spawn", "shot", "splash",
	"hit", "kill", "leak", "place", "upgrade", "sell", "wave_clear", "won", "lost",
	"shield_break", "split", "boss_skill", "combo_milestone", "target_mode", "skill_cast",
]
const EVENT_REQUIRED_KEYS := {
	"restart": [],
	"wave_start": ["wave", "mutation"],
	"early_bonus": ["amount"],
	"boss_spawn": ["pos", "id", "variant", "name"],
	"shot": ["type", "branch", "shape", "from", "targets", "color", "burst"],
	"splash": ["pos", "radius", "color", "branch"],
	"hit": ["pos", "amount", "color", "heavy", "execute"],
	"kill": ["pos", "kind", "reward", "gold", "combo", "combo_mult", "variant"],
	"leak": ["pos", "kind", "leak"],
	"place": ["pos", "type"],
	"upgrade": ["pos", "type", "level", "branch"],
	"sell": ["pos", "type", "refund", "full_refund"],
	"wave_clear": ["wave", "bonus"],
	"won": [],
	"lost": [],
	"shield_break": ["pos"],
	"split": ["pos", "kind"],
	"boss_skill": ["skill", "pos"],
	"combo_milestone": ["combo", "mult", "pos"],
	"target_mode": ["pos", "mode"],
	"skill_cast": ["key", "name", "color", "accent", "hits", "duration"],
}
const ENEMY_KEYS := [
	"id", "kind", "pos", "hp", "max_hp", "speed", "radius", "cell", "target_cell",
	"progress", "remaining", "slow_timer", "slow_factor", "flash", "leak", "reward",
	"age", "shield", "shield_max", "sprint_timer", "sprint_cd", "poison_timer",
	"poison_dps", "burn_timer", "burn_dps", "vulnerable_timer", "vulnerable_bonus",
	"enraged", "summoned", "mutation", "frenzy", "regen_pause",
]
const TOWER_KEYS := [
	"id", "type", "cell", "pos", "branch", "level", "cooldown", "cooldown_max",
	"damage", "range", "spent", "kills", "aim_angle", "fire_flash",
]
const ZONE_KEYS := ["pos", "radius", "ttl", "ttl_max", "kind", "color", "dps"]

var _pass := 0
var _fail := 0
var sfx_log: Array = []
var events: Array = []
var _all_sfx_seen: Dictionary = {}
var _all_events_seen: Dictionary = {}
var _tmp_score_default := ""
var _tmp_files: Array = []


func _initialize() -> void:
	_tmp_score_default = OS.get_temp_dir().path_join("cell_field_v3_test_default_%d.json" % OS.get_process_id())
	_remove_file(_tmp_score_default)
	_test_01_init_map_select_start()
	_test_02_placement_legality()
	_test_03_maze_pathfinding()
	_test_04_waves_pause_speed_lost()
	_test_05_upgrade_branches()
	_test_06_branch_mechanics()
	_test_07_enemy_abilities()
	_test_08_full_playthrough()
	_test_11_flying()
	_test_12_nk()
	_test_13_dendritic()
	_test_14_difficulty_mode_waves()
	_test_15_score_rating_highscores()
	_test_16_back_to_menu_maps()
	_test_17_v4_mutations()
	_test_18_v4_maze_route()
	_test_19_v4_settlement()
	_test_20_v6_tactics_and_juice()
	_test_21_v7_damage_stats_and_boss()
	_test_22_v12_perf_and_layout()
	_test_23_v14b_boss_variants()
	_test_24_v15b_fresh_towers_and_boss_bar()
	_test_25_v18_skills_and_path_changed()
	_test_26_v23_target_throttle()
	_test_09_allowlists_payloads()
	_test_10_perf_smoke()
	_remove_file(_tmp_score_default)
	for p in _tmp_files:
		_remove_file(str(p))
	print("SUMMARY: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


# ── 基础设施 ────────────────────────────────────────────
func check(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS " + name)
	else:
		_fail += 1
		print("FAIL " + name + (" :: " + detail if detail != "" else ""))


func approx(a: float, b: float, eps: float = 0.0001) -> bool:
	return absf(a - b) <= eps


func _clear_logs() -> void:
	sfx_log.clear()
	events.clear()


func _on_sfx(sound_name: String) -> void:
	sfx_log.append(sound_name)
	_all_sfx_seen[sound_name] = true
	if not ALLOWED_SFX.has(sound_name):
		check(false, "sfx 不在允许名单内", sound_name)


func _on_event(kind: String, data: Dictionary) -> void:
	events.append({"kind": kind, "data": data})
	_all_events_seen[kind] = true
	if not ALLOWED_EVENTS.has(kind):
		check(false, "event kind 不在允许名单内", kind)
		return
	for k in EVENT_REQUIRED_KEYS.get(kind, []):
		if not data.has(k):
			check(false, "event payload 缺少键：%s.%s" % [kind, str(k)], str(data))
	if kind == "boss_skill" and str(data.get("skill", "")) == "summon" and not data.has("kind"):
		check(false, "boss_skill summon 缺少 kind 键", str(data))
	if (kind == "restart" or kind == "won" or kind == "lost") and not data.is_empty():
		check(false, "空 payload 事件带多余键：" + kind, str(data))
	if data.has("pos") and not (data["pos"] is Vector2):
		check(false, "event pos 不是 Vector2：" + kind, str(data))
	if kind == "shot":
		if not (data["targets"] is Array) or int(data["burst"]) < 1 or not (data["color"] is Color):
			check(false, "shot payload 类型异常", str(data))
		if str(data["shape"]) == "cone" and (not data.has("cone_deg") or not (data["cone_deg"] is float)):
			check(false, "cone shot 缺少 cone_deg 键", str(data))


func _watch(g) -> void:
	g.sfx.connect(_on_sfx)
	g.event.connect(_on_event)


func _remove_file(path: String) -> void:
	if path == "":
		return
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


## 生成本次运行的独立临时最高分文件路径（先删除旧文件），并登记到清理列表。
func _fresh_tmp_path(tag: String) -> String:
	var p: String = OS.get_temp_dir().path_join("cell_field_v3_test_%s_%d.json" % [tag, OS.get_process_id()])
	_remove_file(p)
	_tmp_files.append(p)
	return p


## 新游戏：默认把最高分读写重定向到本次测试的临时文件，避免污染真实 user://highscores.json。
## 传入 scores_path 时会设路径、清空并调用 _load_highscores()（便于验证读档逻辑）。
func _new_game(map_i: int = 0, announce: bool = true, scores_path: String = ""):
	var g = GameCore.new()
	_watch(g)
	if scores_path != "":
		g.highscores_path = scores_path
		g.highscores = {}
		g._load_highscores()
	else:
		g.highscores_path = _tmp_score_default
		g.highscores = {}
	if announce:
		g.start_game(map_i)
	return g


func _events_of(kind: String) -> Array:
	var out: Array = []
	for ev in events:
		if ev.kind == kind:
			out.append(ev.data)
	return out


func _count_events(kind: String) -> int:
	return _events_of(kind).size()


func _count_sfx(sound_name: String) -> int:
	var n := 0
	for s in sfx_log:
		if s == sound_name:
			n += 1
	return n


func _has_sfx(sound_name: String) -> bool:
	return sfx_log.has(sound_name)


func _center(c: int, r: int) -> Vector2:
	return Data.cell_center(Vector2i(c, r))


## 开第 1 波（无提前奖励）并清空刷怪队列，便于手工摆敌人做确定性战斗测试。
func _start_clean_wave(g) -> void:
	g.ready_timer = 0.0
	g.call_next_wave()
	g.spawn_queue.clear()


## 造一个测试敌人（默认静止 speed=0，放在指定格心）。飞行敌人默认 target_cell=所在格、remaining=到出口格数。
func _make_enemy(g, kind: String, cell: Vector2i, opts: Dictionary = {}) -> Dictionary:
	var def: Dictionary = Data.ENEMIES[kind]
	var flying: bool = bool(def.get("flying", false))
	var max_hp: float = float(opts.get("max_hp", def.hp))
	var hp: float = float(opts.get("hp", max_hp))
	var shield: float = float(opts.get("shield", 0.0))
	var id: int = g._next_id
	g._next_id += 1
	var pos: Vector2 = opts.get("pos", Data.cell_center(cell))
	var target_cell: Vector2i = opts.get("target_cell", cell if flying else g._next_hop(cell))
	var remaining: float = float(opts.get("remaining", pos.distance_to(Data.cell_center(g.map.exit)) / Data.GRID if flying else g._flow_dist(cell)))
	var e: Dictionary = {
		"id": id,
		"kind": kind,
		"pos": pos,
		"hp": hp,
		"max_hp": max_hp,
		"speed": float(opts.get("speed", 0.0)),
		"radius": float(def.radius),
		"cell": cell,
		"target_cell": target_cell,
		"progress": float(opts.get("progress", 0.0)),
		"remaining": remaining,
		"slow_timer": 0.0,
		"slow_factor": 0.0,
		"flash": 0.0,
		"leak": int(def.leak),
		"reward": int(round(float(def.reward) * float(g.map.gold_mult) * float(g.difficulty.reward_mult))),
		"age": 0.0,
		"shield": shield,
		"shield_max": shield,
		"sprint_timer": 0.0,
		"sprint_cd": float(def.sprint.cd) if def.has("sprint") else 0.0,
		"poison_timer": 0.0,
		"poison_dps": 0.0,
		"burn_timer": 0.0,
		"burn_dps": 0.0,
		"vulnerable_timer": 0.0,
		"vulnerable_bonus": 0.0,
		"enraged": false,
		"summoned": 0,
		"mutation": str(opts.get("mutation", "")),
		"frenzy": bool(opts.get("frenzy", false)),
		"regen_pause": float(opts.get("regen_pause", 0.0)),
		"_dead": false,
	}
	g.enemies.append(e)
	return e


func _place_upgraded(g, cell: Vector2i, type_key: String, level: int = 1, branch: String = ""):
	if not g.try_place_tower(Data.cell_center(cell), type_key):
		return {}
	var t: Dictionary = g.towers[g.towers.size() - 1]
	if level >= 2 and not g.upgrade_tower(t, branch):
		return {}
	if level >= 3 and not g.upgrade_tower(t):
		return {}
	return t


## 新游戏 → 放一座指定等级/分支的塔 → 开干净的第 1 波（无奖励）。
func _combat_game(type_key: String, tower_cell: Vector2i, level: int, branch: String) -> Array:
	var g = _new_game(0, true)
	g.gold = 1000000
	var t = _place_upgraded(g, tower_cell, type_key, level, branch)
	_start_clean_wave(g)
	return [g, t]


func _route_valid(g) -> bool:
	var r: Array = g.route
	if r.is_empty():
		return false
	if r[0] != g.map.entry or r[r.size() - 1] != g.map.exit:
		return false
	for i in range(r.size()):
		var c: Vector2i = r[i]
		if not Data.cell_in_bounds(c):
			return false
		if Data.map_cell_blocked(g.map, c):
			return false
		for t in g.towers:
			if t.cell == c:
				return false
		if i > 0:
			var prev: Vector2i = r[i - 1]
			var dx: int = absi(c.x - prev.x)
			var dy: int = absi(c.y - prev.y)
			if dx > 1 or dy > 1 or (dx == 0 and dy == 0):
				return false
			if dx == 1 and dy == 1:
				var mid1 := Vector2i(prev.x + (c.x - prev.x), prev.y)
				var mid2 := Vector2i(prev.x, prev.y + (c.y - prev.y))
				if Data.map_cell_blocked(g.map, mid1) or Data.map_cell_blocked(g.map, mid2):
					return false
				for t in g.towers:
					if t.cell == mid1 or t.cell == mid2:
						return false
	return true


func _seg_dist_2d(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


# ── 1. 初始化 / select_map / start_game / restart ────────
func _test_01_init_map_select_start() -> void:
	_clear_logs()
	var g = GameCore.new()
	_watch(g)
	check(g.state == "menu", "初始 state == menu")
	check(g.paused == false and g.speed == 1.0, "初始 paused/speed")
	check(g.map_index == 0 and g.map == Data.MAPS[0], "初始 map_index=0 且 map == MAPS[0]")
	check(g.gold == int(Data.MAPS[0].start_gold) and g.health == Data.MAX_HEALTH, "初始 gold/health 取自 map")
	check(g.wave == 0 and g.ready_timer == 0.0, "初始 wave=0, ready_timer=0")
	check(g.enemies.is_empty() and g.towers.is_empty() and g.spawn_queue.is_empty() and g.zones.is_empty(), "初始数组为空")
	check(g.stats.kills == 0 and g.stats.gold_earned == 0 and g.stats.towers_built == 0 and g.stats.damage_dealt == 0.0 and g.stats.leaks == 0, "初始 stats 归零")
	check(g.difficulty_index == 1 and g.difficulty == Data.DIFFICULTIES[1], "初始 difficulty_index=1 且 difficulty == DIFFICULTIES[1]")
	check(g.mode == "normal" and g.score == 0, "初始 mode=normal, score=0")
	check(g.rating_stars == 0 and g.rating_grade == "" and g.result.is_empty(), "初始评级/result 为空")
	check(g.highscores_path == Data.HIGHSCORES_PATH and g.highscores is Dictionary, "初始 highscores_path == HIGHSCORES_PATH，highscores 为字典")
	check(g._next_id == 1 and approx(g._wave_hp_scale, 1.0) and approx(g._dot_timer, 0.0) and approx(g.spawn_timer, 0.0), "内部状态初始化")
	check(sfx_log.is_empty() and events.is_empty(), "_init 不发信号")
	check(not g.route.is_empty() and g.route[0] == Data.MAPS[0].entry and g.route[g.route.size() - 1] == Data.MAPS[0].exit, "空场地已建 route（首尾正确）")
	check(g.route.size() == 25, "map 0 空场地最短路线 25 格（24 步直线）", "size=%d" % g.route.size())
	var straight := true
	for c in g.route:
		if c.y != 5:
			straight = false
	check(straight, "map 0 空场地 route 沿第 5 行直线")
	check(_route_valid(g), "map 0 初始 route 每步相邻可走")

	# 4 张地图在菜单中切换（含新增的淋巴结要塞）
	check(Data.MAPS.size() == 4 and Data.MAPS[3].id == "lymph", "v3 共 4 张地图，第 4 张为淋巴结要塞")
	var route_sizes: Array = []
	for idx in range(Data.MAPS.size()):
		var gm = GameCore.new()
		_watch(gm)
		_clear_logs()
		gm.select_map(idx)
		check(gm.map_index == idx and gm.map == Data.MAPS[idx], "select_map(%d) 切换 map_index/map" % idx)
		check(gm.state == "menu", "select_map 不改变 state")
		var m: Dictionary = Data.MAPS[idx]
		var entry_c: Vector2i = m.entry
		var exit_c: Vector2i = m.exit
		check(Data.cell_in_bounds(entry_c) and Data.cell_in_bounds(exit_c) and not Data.map_cell_blocked(m, entry_c) and not Data.map_cell_blocked(m, exit_c), "map %d 入口/出口在界内且可走" % idx)
		check(gm._is_walkable_cell(entry_c) and gm._is_walkable_cell(exit_c) and gm._flow_dist(entry_c) < 1e9, "map %d 入口/出口无阻挡且有通路" % idx)
		check(not gm.route.is_empty() and gm.route[0] == m.entry and gm.route[gm.route.size() - 1] == m.exit, "map %d route 首尾 == entry/exit" % idx)
		check(_route_valid(gm), "map %d route 每步相邻且可走" % idx)
		# route 沿流场严格递减（对每一步都是最短路）
		var dist_ok := true
		for i in range(gm.route.size()):
			var cell: Vector2i = gm.route[i]
			if gm._flow_dist(cell) >= 1e9:
				dist_ok = false
			if i + 1 < gm.route.size():
				var nxt: Vector2i = gm.route[i + 1]
				var step_cost: float = Data.DIAG_COST if (nxt.x != cell.x and nxt.y != cell.y) else 1.0
				if not approx(gm._flow_dist(cell), gm._flow_dist(nxt) + step_cost, 0.001):
					dist_ok = false
		check(dist_ok, "map %d route 每步沿流场代价严格递减" % idx)
		check(sfx_log.is_empty() and events.is_empty(), "select_map 不发信号")
		# 障碍格数据检查
		var blocked_list: Array = m.get("blocked", [])
		var blocked_ok: bool = not blocked_list.is_empty()
		var seen_b := {}
		for b in blocked_list:
			var bc: Vector2i = b
			if not Data.cell_in_bounds(bc) or bc == entry_c or bc == exit_c or seen_b.has(bc):
				blocked_ok = false
			seen_b[bc] = true
		check(blocked_ok, "map %d 障碍格均在界内、不重复且不压入口/出口（%d 格）" % [idx, blocked_list.size()])
		route_sizes.append(gm.route.size())
	check(route_sizes[1] > route_sizes[0] and route_sizes[3] > route_sizes[0] and route_sizes[2] != route_sizes[0], "不同地图路线不同（血管迷宫/淋巴结要塞更长，骨髓禁区含斜走）", str(route_sizes))

	# select_map 非法下标 / 非 menu 状态忽略
	var gm2 = _new_game(0, true)
	_clear_logs()
	gm2.select_map(-1)
	gm2.select_map(3)
	gm2.select_map(99)
	check(gm2.map_index == 0 and gm2.map == Data.MAPS[0] and gm2.state == "ready", "select_map 非法下标 / 非 menu 状态忽略")
	check(events.is_empty(), "忽略的 select_map 不发信号")
	gm2.select_map(2)
	check(gm2.map_index == 0, "游戏中 select_map 不生效")

	# start_game(map_index)
	var gs = _new_game(0, false)
	_clear_logs()
	gs.start_game(2)
	check(gs.map_index == 2 and gs.map == Data.MAPS[2], "start_game(2) 切换地图")
	check(gs.state == "ready" and gs.paused == false and gs.speed == 1.0, "start_game 后 ready/未暂停/1x")
	check(gs.gold == int(Data.MAPS[2].start_gold) and gs.health == Data.MAX_HEALTH, "start_game 后 gold=map.start_gold, health 满")
	check(gs.wave == 0 and approx(gs.ready_timer, Data.AUTO_WAVE_DELAY), "start_game 后 wave=0, ready_timer=AUTO_WAVE_DELAY")
	check(_route_valid(gs), "start_game(2) 后 route 合法且对应地图 2")
	check(_count_events("restart") == 1 and _events_of("restart")[0].is_empty(), "start_game 发 restart 事件")
	check(gs.try_place_tower(Data.cell_center(Vector2i(3, 0)), "neutrophil"), "start_game 后可放置塔")
	check(gs.towers[0].id == 1, "start_game 重置 _next_id = 1")

	# restart 保留当前地图并完整复位
	gs.gold = 3
	gs.health = 1
	gs.wave = 5
	gs.state = "lost"
	gs.paused = true
	gs.speed = 3.0
	gs.zones.append({"pos": Vector2.ZERO, "radius": 10.0, "ttl": 1.0, "ttl_max": 1.0, "kind": "pool", "color": Color.WHITE, "dps": 1.0})
	gs.stats.kills = 9
	gs.spawn_queue.append({"kind": "virus", "delay": 0.5})
	_clear_logs()
	gs.restart()
	check(gs.map_index == 2 and gs.map == Data.MAPS[2], "restart 保留当前地图")
	check(gs.state == "ready" and gs.paused == false and gs.speed == 1.0, "restart 复位 state/paused/speed")
	check(gs.gold == int(Data.MAPS[2].start_gold) and gs.health == Data.MAX_HEALTH, "restart 复位 gold/health")
	check(gs.wave == 0 and approx(gs.ready_timer, Data.AUTO_WAVE_DELAY), "restart 复位 wave/ready_timer")
	check(gs.towers.is_empty() and gs.enemies.is_empty() and gs.spawn_queue.is_empty() and gs.zones.is_empty(), "restart 清空数组")
	check(gs.stats.kills == 0 and gs.stats.gold_earned == 0 and gs.stats.towers_built == 0 and gs.stats.damage_dealt == 0.0 and gs.stats.leaks == 0, "restart 重置 stats")
	check(_route_valid(gs), "restart 后 route 合法")
	check(_count_events("restart") == 1, "restart 发 restart 事件")

	# start_game(-1) / 非法下标沿用当前地图
	gs.start_game(-1)
	check(gs.map_index == 2, "start_game(-1) 沿用当前地图 2")
	gs.start_game(7)
	check(gs.map_index == 2 and gs.map == Data.MAPS[2], "start_game(非法下标) 沿用当前地图")
	gs.start_game(1)
	check(gs.map_index == 1 and gs.map == Data.MAPS[1], "start_game(1) 切换地图 1")
	# 菜单中 select_map 后 start_game(-1) 使用所选地图
	var gm3 = GameCore.new()
	_watch(gm3)
	gm3.select_map(2)
	gm3.start_game(-1)
	check(gm3.map_index == 2 and gm3.map == Data.MAPS[2] and gm3.state == "ready", "select_map 后 start_game(-1) 用所选地图")


# ── 2. 放置合法性 ───────────────────────────────────────
func _test_02_placement_legality() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	_clear_logs()

	# 合法放置
	var cell := Vector2i(3, 0)
	var pos: Vector2 = Data.cell_center(cell)
	check(g.place_block_reason(pos, "neutrophil") == "", "合法格 place_block_reason == 空串")
	check(g.can_place_at(g.get_snap_pos(pos), "neutrophil"), "合法格 can_place_at == true")
	check(g.try_place_tower(pos, "neutrophil"), "合法格 try_place_tower == true")
	check(g.towers.size() == 1 and g.gold == 150 - 50, "放置扣 50 金币并入列")
	check(g.stats.towers_built == 1, "stats.towers_built == 1")
	var t: Dictionary = g.towers[0]
	check(t.id == 1 and t.type == "neutrophil" and t.cell == cell and t.pos == pos, "塔 id/type/cell/pos 正确")
	check(t.branch == "" and t.level == 1 and t.spent == 50, "1 级塔 branch 空、level 1、spent=cost")
	var cfg1: Dictionary = Data.tower_config("neutrophil", 1, "")
	check(approx(t.damage, cfg1.damage) and approx(t.cooldown_max, cfg1.cooldown) and approx(t.range, cfg1.range), "1 级塔数值取自 tower_config")
	check(t.cooldown == 0.0 and t.kills == 0 and t.aim_angle == 0.0 and t.fire_flash == 0.0, "塔初始冷却/kills/朝向/闪光归零")
	var all_keys := true
	for k in TOWER_KEYS:
		if not t.has(k):
			all_keys = false
	check(all_keys, "塔字典包含全部契约字段")
	check(_count_events("place") == 1, "触发 place 事件")
	var pev: Dictionary = _events_of("place")[0]
	check(pev.pos == pos and pev.type == "neutrophil", "place 事件 payload 正确")
	check(_count_sfx("place") == 1, "触发 place 音效")
	check(_route_valid(g), "放塔后 route 仍合法")
	check(_count_sfx("shoot_neutrophil") == 0 and _count_events("shot") == 0, "放塔不会开火")

	# tower_at
	check(is_same(g.tower_at(pos), t), "tower_at 命中该格返回同一座塔")
	check(is_same(g.tower_at(pos + Vector2(15, 15)), t), "tower_at 同格偏移仍命中")
	check(g.tower_at(Data.cell_center(Vector2i(4, 0))) == null, "tower_at 空格返回 null")
	check(not (g.tower_at(Data.cell_center(Vector2i(-5, 0))) is Dictionary), "tower_at 越界返回 null")

	# 典型原因断言（每个用例用新游戏，避免互相干扰）
	var cases := [
		["合法", Vector2i(3, 0), "neutrophil", ""],
		["非法 type", Vector2i(3, 0), "laser", "type"],
		["非法 type 优先", Vector2i(-5, -5), "nope", "type"],
		["越界左", Vector2i(-1, 0), "neutrophil", "bounds"],
		["越界右", Vector2i(26, 0), "neutrophil", "bounds"],
		["越界上", Vector2i(5, -1), "neutrophil", "bounds"],
		["越界下", Vector2i(5, 11), "neutrophil", "bounds"],
		["障碍格 1", Vector2i(7, 2), "neutrophil", "blocked"],
		["障碍格 2", Vector2i(17, 8), "neutrophil", "blocked"],
		["入口格", Vector2i(0, 5), "neutrophil", "blocked"],
		["出口格", Vector2i(24, 5), "neutrophil", "blocked"],
	]
	for c in cases:
		var gg = _new_game(0, true)
		_clear_logs()
		var p: Vector2 = Data.cell_center(c[1])
		var reason: String = gg.place_block_reason(p, c[2])
		check(reason == c[3], "place_block_reason %s → \"%s\"" % [c[0], c[3]], "got=\"%s\"" % reason)
		var can: bool = gg.can_place_at(gg.get_snap_pos(p), c[2])
		check(can == (reason == "" or reason == "gold"), "can_place_at 与 reason 一致：%s" % c[0])
		var placed: bool = gg.try_place_tower(p, c[2])
		check(placed == (reason == ""), "try_place_tower 与 reason 一致：%s" % c[0])
		if c[3] == "":
			check(gg.towers.size() == 1 and gg.gold == 150 - 50 and _route_valid(gg), "合法放置成功并重算 route：%s" % c[0])
		else:
			check(gg.towers.is_empty() and gg.gold == 150 and gg.stats.towers_built == 0, "非法放置不扣钱不入列：%s" % c[0])

	# 未对齐坐标：按最近格心吸附后判定
	var gu = _new_game(0, true)
	check(gu.place_block_reason(Data.cell_center(Vector2i(3, 0)) + Vector2(15, -12), "neutrophil") == "", "未对齐坐标吸附到合法格")
	check(gu.try_place_tower(Data.cell_center(Vector2i(3, 0)) + Vector2(18, 18), "neutrophil"), "未对齐坐标放置成功")
	check(gu.towers[0].cell == Vector2i(3, 0) and gu.towers[0].pos == Data.cell_center(Vector2i(3, 0)), "未对齐坐标吸附到格心")
	check(gu.get_snap_pos(Data.cell_center(Vector2i(3, 0)) + Vector2(18, 18)) == Data.cell_center(Vector2i(3, 0)), "get_snap_pos 返回最近格心")
	check(gu.get_snap_pos(Vector2(-50, -50)) == Data.cell_center(Vector2i(-2, -3)), "get_snap_pos 可为越界格", str(gu.get_snap_pos(Vector2(-50, -50))))

	# occupied
	var go = _new_game(0, true)
	go.try_place_tower(Data.cell_center(Vector2i(3, 0)), "neutrophil")
	check(go.place_block_reason(Data.cell_center(Vector2i(3, 0)), "plasma") == "occupied", "已占用格 → occupied")
	check(not go.can_place_at(Data.cell_center(Vector2i(3, 0)), "plasma"), "已占用格 can_place_at false")
	check(not go.try_place_tower(Data.cell_center(Vector2i(3, 0)), "plasma"), "已占用格 try_place_tower false")

	# enemy（敌人所在格与目标格）
	var ge = _new_game(0, true)
	var en = _make_enemy(ge, "virus", Vector2i(5, 3), {"target_cell": Vector2i(6, 3)})
	check(ge.place_block_reason(Data.cell_center(Vector2i(5, 3)), "neutrophil") == "enemy", "敌人所在格 → enemy")
	check(ge.place_block_reason(Data.cell_center(Vector2i(6, 3)), "neutrophil") == "enemy", "敌人目标格 → enemy")
	check(not ge.can_place_at(Data.cell_center(Vector2i(5, 3)), "neutrophil"), "敌人所在格 can_place_at false")
	check(not ge.try_place_tower(Data.cell_center(Vector2i(5, 3)), "neutrophil"), "敌人所在格 try_place_tower false")
	check(not ge.try_place_tower(Data.cell_center(Vector2i(6, 3)), "neutrophil"), "敌人目标格 try_place_tower false")
	check(ge.place_block_reason(Data.cell_center(Vector2i(6, 4)), "neutrophil") != "enemy", "其他格子不算 enemy")
	en.cell = Vector2i(5, 3)
	ge.enemies.clear()
	check(ge.place_block_reason(Data.cell_center(Vector2i(5, 3)), "neutrophil") == "", "敌人移除后该格可放")

	# gold
	var ggold = _new_game(0, true)
	ggold.gold = 10
	check(ggold.place_block_reason(Data.cell_center(Vector2i(4, 0)), "neutrophil") == "gold", "金币不足 → gold")
	check(ggold.can_place_at(Data.cell_center(Vector2i(4, 0)), "neutrophil"), "can_place_at 忽略金币：金币不足仍返回 true")
	check(not ggold.try_place_tower(Data.cell_center(Vector2i(4, 0)), "neutrophil"), "金币不足 try_place_tower false")
	check(ggold.towers.is_empty() and ggold.gold == 10, "金币不足不改状态")
	ggold.gold = 50
	check(ggold.place_block_reason(Data.cell_center(Vector2i(4, 0)), "neutrophil") == "", "金币恰好等于造价 → 可放")
	check(ggold.try_place_tower(Data.cell_center(Vector2i(4, 0)), "neutrophil") and ggold.gold == 0, "恰好够钱放置成功并扣到 0")
	ggold.gold = 89
	check(ggold.place_block_reason(Data.cell_center(Vector2i(5, 0)), "macrophage") == "gold", "金币差 1 买巨噬细胞 → gold")

	# path（map 1 天然墙：第 5 列 rows 0..7 是障碍，只剩 8/9/10 三个缺口）
	var gp = _new_game(1, true)
	gp.gold = 100000
	check(gp.try_place_tower(Data.cell_center(Vector2i(5, 8)), "neutrophil"), "path 测试：先堵缺口 (5,8)")
	check(gp.try_place_tower(Data.cell_center(Vector2i(5, 9)), "neutrophil"), "path 测试：再堵缺口 (5,9)，仍留 (5,10)")
	check(gp.place_block_reason(Data.cell_center(Vector2i(5, 10)), "neutrophil") == "path", "堵最后缺口 → path")
	check(not gp.can_place_at(Data.cell_center(Vector2i(5, 10)), "neutrophil"), "堵死路线的格 can_place_at false")
	var gold_before: int = gp.gold
	check(not gp.try_place_tower(Data.cell_center(Vector2i(5, 10)), "neutrophil"), "堵死路线的格 try_place_tower false")
	check(gp.towers.size() == 2 and gp.gold == gold_before, "path 拒绝不改状态")
	check(gp.place_block_reason(Data.cell_center(Vector2i(5, 10)), "nope") == "type", "类型错误优先于 path")
	gp.gold = 0
	check(gp.place_block_reason(Data.cell_center(Vector2i(5, 10)), "neutrophil") == "path", "path 检查优先于 gold")


# ── 3. 迷宫寻路 ─────────────────────────────────────────
func _test_03_maze_pathfinding() -> void:
	_clear_logs()
	# A. 入口旁筑墙（第 1 列 rows 0..9），只留 (1,10)
	var g = _new_game(0, true)
	g.gold = 100000
	check(_route_valid(g) and g.route.size() == 25, "筑墙前：route 25 格直线")
	_clear_logs()
	var wall_ok := true
	for r in range(10):
		if not g.try_place_tower(Data.cell_center(Vector2i(1, r)), "neutrophil"):
			wall_ok = false
	check(wall_ok, "第 1 列 rows 0..9 依次放塔全部成功")
	check(g.towers.size() == 10, "墙上 10 座塔")
	check(_route_valid(g), "筑墙后 route 合法")
	# 斜走 + 禁止切墙角：绕到 (0,10)→(1,10)→(2,10) 后沿对角上到 (7,5) 再直行：29 步 30 格
	var expect_route_dist: float = 24.0 + 5.0 * float(Data.DIAG_COST)
	check(g.route.size() == 30, "筑墙后 route 绕行到 30 格（从 25 变长）", "size=%d" % g.route.size())
	check(g.route.has(Vector2i(1, 10)), "绕行路线经过唯一缺口 (1,10)")
	var hits_wall := false
	for c in g.route:
		if c.x == 1 and c.y < 10:
			hits_wall = true
	check(not hits_wall, "绕行路线不经过墙格")
	check(approx(g._flow_dist(Vector2i(0, 5)), expect_route_dist, 0.001), "入口流场距离 = 24 + 5*DIAG ≈ 31.07", "dist=%f" % g._flow_dist(Vector2i(0, 5)))
	check(g.route.has(Vector2i(0, 10)) and g.route.has(Vector2i(7, 5)) and g.route.has(Vector2i(24, 5)), "绕行路线经 (0,10)→缺口→(7,5)→(24,5)")

	# 试图堵死最后缺口
	var gold_before: int = g.gold
	check(g.place_block_reason(Data.cell_center(Vector2i(1, 10)), "neutrophil") == "path", "堵最后缺口 → path")
	check(not g.can_place_at(Data.cell_center(Vector2i(1, 10)), "neutrophil"), "最后缺口 can_place_at false")
	check(not g.try_place_tower(Data.cell_center(Vector2i(1, 10)), "neutrophil"), "最后缺口放置被拒绝")
	check(g.towers.size() == 10 and g.gold == gold_before, "被拒绝后 towers/gold 不变")
	check(g.route.size() == 30, "被拒绝后 route 不变")

	# B. 敌人实际沿新路线走到出口并漏怪
	_start_clean_wave(g)
	for t in g.towers:
		t.cooldown = 1e9
	var e = _make_enemy(g, "virus", Vector2i(0, 5), {"speed": 300.0})
	check(e.cell == Vector2i(0, 5) and e.target_cell == Vector2i(0, 6), "敌人在入口，下一跳指向 (0,6)")
	check(approx(e.remaining, expect_route_dist, 0.001), "敌人 remaining = dist[entry] ≈ 31.07")
	_clear_logs()
	var visited: Array = [e.cell]
	var prev_progress: float = e.progress
	var last_progress: float = 0.0
	var invariants_ok := true
	var progress_ok := true
	var seg_ok := true
	var cells_ok := true
	var guard := 0
	while g.enemies.has(e) and guard < 3000:
		guard += 1
		var prev_cell: Vector2i = e.cell
		g.update(0.05)
		if not g.enemies.has(e):
			last_progress = prev_progress
			break
		last_progress = e.progress
		if e.progress < prev_progress - 0.00001:
			progress_ok = false
		prev_progress = e.progress
		if not approx(e.remaining, g._flow_dist(e.cell), 0.001):
			invariants_ok = false
		if not Data.cell_in_bounds(e.cell) or Data.map_cell_blocked(g.map, e.cell):
			cells_ok = false
		for t in g.towers:
			if t.cell == e.cell:
				cells_ok = false
		if e.target_cell != e.cell:
			var ca: Vector2 = Data.cell_center(e.cell)
			var cb: Vector2 = Data.cell_center(e.target_cell)
			if _seg_dist_2d(e.pos, ca, cb) > 0.02:
				seg_ok = false
			var dx: int = absi(e.target_cell.x - e.cell.x)
			var dy: int = absi(e.target_cell.y - e.cell.y)
			if dx > 1 or dy > 1 or (dx == 0 and dy == 0):
				seg_ok = false
		if e.cell != prev_cell:
			visited.append(e.cell)
			# 换格时：已到达格心附近（单帧位移上限 = 300*0.05 = 15px）
			if e.pos.distance_to(Data.cell_center(e.cell)) > 15.01:
				seg_ok = false
	check(not g.enemies.has(e), "敌人沿迷宫路线走到出口并被移除", "guard=%d" % guard)
	if not visited.has(Vector2i(24, 5)):
		visited.append(Vector2i(24, 5))  # 漏怪移除发生在抵达出口同一帧
	check(cells_ok, "敌人全程不在墙格/障碍/越界格")
	check(progress_ok, "progress 单调递增")
	check(seg_ok, "pos 始终在当前格与目标格格心连线上；换格时已抵达格心")
	check(invariants_ok, "remaining 始终 == dist[cell]")
	check(visited == g.route, "敌人实际经过的格子序列 == route", "visited=%s" % str(visited))
	check(visited.has(Vector2i(1, 10)) and not visited.has(Vector2i(1, 9)), "敌人经缺口 (1,10) 绕行")
	check(approx(last_progress, expect_route_dist * 44.0, 16.0), "走到终点时 progress ≈ 流场距离*44 ≈ 1367px", "progress=%f" % last_progress)
	check(g.health == Data.MAX_HEALTH - 1 and g.stats.leaks == 1, "漏怪扣 1 血、leaks=1")
	check(_count_events("leak") == 1, "发 leak 事件")
	var lev: Dictionary = _events_of("leak")[0]
	check(lev.pos == Data.cell_center(Vector2i(24, 5)) and lev.kind == "virus" and lev.leak == 1, "leak 事件 pos=出口格心")
	check(_has_sfx("leak"), "发 leak 音效")
	check(g.state == "ready", "场上清空后回到 ready 并清波")

	# C. 卖塔后 route 恢复更短
	_clear_logs()
	var t_gap: Dictionary = g.tower_at(Data.cell_center(Vector2i(1, 5)))
	check(t_gap != null, "找到挡在直线路径上的塔 (1,5)")
	var gold_b: int = g.gold
	check(g.sell_tower(t_gap), "卖掉 (1,5) 的塔")
	check(g.towers.size() == 9, "卖塔后 towers 少一座")
	check(g.gold == gold_b + int(round(50 * Data.SELL_REFUND_RATIO)), "卖塔返还 round(50*0.65)=33")
	check(_count_events("sell") == 1 and _has_sfx("sell"), "卖塔发 sell 事件/音效")
	check(_route_valid(g), "卖塔后 route 合法")
	check(g.route.size() == 25, "卖塔后 route 恢复 25 格直线", "size=%d" % g.route.size())
	check(approx(g._flow_dist(Vector2i(0, 5)), 24.0, 0.001), "卖塔后入口流场距离恢复 24")

	# D. 提前把敌人围在墙后（敌人所在格会被封死）→ path（入口仍可达）
	var g2 = _new_game(0, true)
	g2.gold = 100000
	# 敌人位于 (5,0)，目标格 (5,1)；口袋边界 7 格，先堵 6 格，最后 (5,2) 会封死口袋
	var en2 = _make_enemy(g2, "virus", Vector2i(5, 0), {"target_cell": Vector2i(5, 1)})
	check(en2.cell == Vector2i(5, 0) and en2.target_cell == Vector2i(5, 1), "准备：敌人位于 (5,0)，目标 (5,1)")
	var boundary := [Vector2i(4, 0), Vector2i(6, 0), Vector2i(4, 1), Vector2i(6, 1), Vector2i(4, 2), Vector2i(6, 2)]
	var boundary_ok := true
	for bc in boundary:
		if not g2.try_place_tower(Data.cell_center(bc), "neutrophil"):
			boundary_ok = false
	check(boundary_ok and g2.towers.size() == 6, "围困：6 座边界塔放好，仅留 (5,2) 缺口")
	check(g2.place_block_reason(Data.cell_center(Vector2i(5, 2)), "neutrophil") == "path", "封死敌人所在口袋最后一个出口 → path")
	var df: PackedFloat32Array = g2._compute_flow(2 * Data.GRID_COLS + 5)
	check(df[5 * Data.GRID_COLS + 0] < 1e9, "对照：假设堵 (5,2) 后入口仍可达出口")
	check(df[0 * Data.GRID_COLS + 5] >= 1e9, "封死原因：敌人所在格 (5,0) 不可达")
	check(not g2.can_place_at(Data.cell_center(Vector2i(5, 2)), "neutrophil"), "封死敌人的格 can_place_at false")
	check(not g2.try_place_tower(Data.cell_center(Vector2i(5, 2)), "neutrophil"), "封死敌人的格 try_place_tower false")
	check(g2.towers.size() == 6, "拒绝后仍只有 6 座塔")
	# 卖掉 (4,1) 后敌人恢复可达，(5,2) 可放
	var t41: Dictionary = g2.tower_at(Data.cell_center(Vector2i(4, 1)))
	check(g2.sell_tower(t41), "卖掉 (4,1) 给敌人放出一条路")
	check(g2.place_block_reason(Data.cell_center(Vector2i(5, 2)), "neutrophil") == "", "卖掉一塔后 (5,2) 可放")
	check(g2.try_place_tower(Data.cell_center(Vector2i(5, 2)), "neutrophil"), "(5,2) 放置成功")
	check(en2.target_cell == Vector2i(5, 1) and g2._can_step(en2.cell, en2.target_cell), "放置后敌人目标仍合法（不切墙角）")

	# E. 对角不切墙角：两堵斜对角的塔之间不能穿过去
	var g3 = _new_game(0, true)
	g3.gold = 100000
	check(g3.try_place_tower(Data.cell_center(Vector2i(2, 3)), "neutrophil"), "斜角测试：放 (2,3)")
	check(g3.try_place_tower(Data.cell_center(Vector2i(3, 4)), "neutrophil"), "斜角测试：放 (3,4)")
	var hop: Vector2i = g3._next_hop(Vector2i(2, 4))
	check(hop != Vector2i(3, 3), "(2,4) 不能对角切墙角到 (3,3)", "hop=%s" % str(hop))
	check(hop == Vector2i(2, 5), "(2,4) 绕行走 (2,5)", "hop=%s" % str(hop))

	# F. 放塔实时改变路线（中途放塔，敌人重定向）
	var g4 = _new_game(0, true)
	g4.gold = 100000
	var mover = _make_enemy(g4, "virus", Vector2i(0, 5), {"speed": 62.0})
	g4.update(0.1)
	check(mover.cell == Vector2i(0, 5) and mover.target_cell == Vector2i(1, 5), "准备：敌人正走向 (1,5)")
	check(g4.try_place_tower(Data.cell_center(Vector2i(1, 6)), "neutrophil"), "在 (1,6) 放塔（不挡当前目标）")
	check(mover.target_cell == Vector2i(1, 5), "未挡目标时 target_cell 不变")
	# 用墙把 (1,5) 前路封死留到 (1,10)？——直接检查放置合法性：在 (1,5) 放塔会被 enemy 规则拦截
	check(g4.place_block_reason(Data.cell_center(Vector2i(1, 5)), "neutrophil") == "enemy", "敌人当前目标格不可放塔（enemy 规则）")


# ── 4. 波次 / 暂停 / 倍速 / 失败 ────────────────────────
func _test_04_waves_pause_speed_lost() -> void:
	_clear_logs()
	# 手动提前开波：提前奖励 5 + ceil(4)*2 = 13
	var g = _new_game(0, true)
	_clear_logs()
	check(g.call_next_wave(), "ready 状态 call_next_wave 返回 true")
	check(g.wave == 1 and g.state == "fighting", "开波后 wave=1, state=fighting")
	check(g.spawn_queue.size() == 8 and g.enemy_count_remaining() == 8, "第 1 波队列 8 只")
	check(g.spawn_queue[0].kind == "virus" and approx(g.spawn_queue[0].delay, 0.62), "刷怪项 kind/delay 正确")
	var qlast: Dictionary = g.spawn_queue[7]
	check(approx(qlast.delay, 0.62), "第 1 波末项 delay = interval + gap(0)")
	check(_count_events("early_bonus") == 1 and _events_of("early_bonus")[0].amount == 13, "early_bonus = 5 + ceil(4.0)*2 = 13")
	check(g.gold == 150 + 13 and g.stats.gold_earned == 13, "提前奖励入账并计入 stats.gold_earned")
	check(_count_events("wave_start") == 1 and _events_of("wave_start")[0].wave == 1, "wave_start{wave:1}")
	check(_has_sfx("wave_start"), "wave_start 音效")
	check(g.ready_timer == 0.0, "开波后 ready_timer=0")
	check(not g.call_next_wave(), "fighting 状态 call_next_wave 返回 false")
	var pv0: Dictionary = g.get_wave_preview(0)
	var pv_last: Dictionary = g.get_wave_preview(Data.TOTAL_WAVES - 1)
	check(approx(float(pv0.hp_scale), float(Data.WAVES[0].hp_scale)) and pv0.groups == Data.WAVES[0].groups and approx(float(pv_last.hp_scale), float(Data.WAVES[Data.TOTAL_WAVES - 1].hp_scale)) and pv_last.groups == Data.WAVES[Data.TOTAL_WAVES - 1].groups, "get_wave_preview 合法下标（hp_scale/groups 同 WAVES）")
	check(g.get_wave_preview(-1).is_empty(), "get_wave_preview(-1) 返回 {}")
	check(g.get_wave_preview(Data.TOTAL_WAVES) == Data.wave_def(Data.TOTAL_WAVES + 1) and not g.get_wave_preview(Data.TOTAL_WAVES).is_empty(), "v13：get_wave_preview(20) 返回无尽第 21 波（Data.wave_def(21)）")

	# 刷第一只怪
	g.update(0.0001)
	check(g.enemies.size() == 1 and g.spawn_queue.size() == 7, "update 刷出第 1 只敌人")
	check(approx(g.spawn_timer, 0.62), "spawn_timer 设为该条目 delay")
	var e: Dictionary = g.enemies[0]
	var keys_ok := true
	for k in ENEMY_KEYS:
		if not e.has(k):
			keys_ok = false
	check(keys_ok, "敌人字典包含全部契约字段")
	check(e.id == 1 and e.kind == "virus", "敌人 id/kind 正确")
	check(approx(e.hp, 58.0) and approx(e.max_hp, 58.0), "map0 第 1 波 virus hp = 58*1.0*1.0")
	check(approx(e.speed, 62.0), "速度 = 62 * (1 + 0.012*(1-1))")
	check(e.cell == Vector2i(0, 5) and e.target_cell == Vector2i(1, 5), "从入口格出发，目标为下一跳")
	check(approx(e.pos.x, 26.0 + 62.0 * 0.0001) and approx(e.pos.y, 308.0), "pos 沿格心连线前进了 dt 距离")
	check(approx(e.progress, 62.0 * 0.0001) and approx(e.remaining, 24.0), "progress 累加；remaining=dist[entry]=24")
	check(approx(e.radius, 12.0) and e.leak == 1 and e.reward == 10, "radius/leak/reward 取自 def")
	check(e.slow_timer == 0.0 and e.slow_factor == 0.0 and e.flash == 0.0 and e.age == 0.0, "初始状态字段归零")
	check(e.shield == 0.0 and e.shield_max == 0.0 and e.sprint_timer == 0.0 and e.sprint_cd == 0.0, "shield/sprint 字段初始为 0")
	check(e.poison_timer == 0.0 and e.poison_dps == 0.0 and e.vulnerable_timer == 0.0 and e.vulnerable_bonus == 0.0, "poison/vulnerable 字段初始为 0")
	check(e.enraged == false and e.summoned == 0, "enraged=false, summoned=0")

	# 放足够塔清掉第 1 波
	g.gold = 5000
	var spots := [Vector2i(2, 4), Vector2i(5, 4), Vector2i(8, 4), Vector2i(11, 4), Vector2i(14, 4), Vector2i(17, 4), Vector2i(20, 4), Vector2i(23, 4)]
	var placed := 0
	for c in spots:
		if g.try_place_tower(Data.cell_center(c), "neutrophil"):
			placed += 1
	check(placed == spots.size(), "第 1 波防守阵容全部放置成功", "placed=%d" % placed)
	var gold_after_build: int = g.gold
	check(gold_after_build == 5000 - placed * 50, "建塔扣费正确")
	_clear_logs()
	var guard := 0
	while g.state == "fighting" and guard < 20000:
		g.update(0.05)
		guard += 1
	check(g.state == "ready", "打完第 1 波回到 ready", "state=%s guard=%d" % [g.state, guard])
	check(g.wave == 1, "清波后 wave 仍为 1")
	check(g.spawn_queue.is_empty() and g.enemies.is_empty(), "清波后队列/敌人清空")
	check(approx(g.ready_timer, Data.AUTO_WAVE_DELAY), "清波后 ready_timer == AUTO_WAVE_DELAY")
	check(_count_events("wave_clear") == 1, "发 wave_clear 事件")
	var wc: Dictionary = _events_of("wave_clear")[0]
	var expected_bonus: int = Data.WAVE_CLEAR_BASE_BONUS + 1 * Data.WAVE_CLEAR_PER_WAVE
	check(wc.wave == 1 and wc.bonus == expected_bonus, "wave_clear bonus = 20 + 1*3 = 23")
	check(_has_sfx("wave_clear"), "发 wave_clear 音效")
	check(g.stats.kills == 8 and g.stats.leaks == 0 and g.health == Data.MAX_HEALTH, "第 1 波 8 杀 0 漏怪")
	var expected_gold: int = gold_after_build + 8 * 10 + expected_bonus
	check(g.gold == expected_gold, "金币 = 建塔后 + 8*10 + 23", "gold=%d expected=%d" % [g.gold, expected_gold])
	check(g.stats.gold_earned == 13 + 80 + 23, "stats.gold_earned 累计正确")
	check(g.stats.damage_dealt > 0.0, "stats.damage_dealt > 0")
	var tk_sum := 0
	for t in g.towers:
		tk_sum += int(t.kills)
	check(tk_sum == 8, "塔 kills 合计 == 8")
	check(_count_events("kill") == 8 and _count_events("hit") > 0, "8 次 kill、有 hit")
	check(_count_events("won") == 0 and _count_events("lost") == 0, "第 1 波后未结算")

	# ready_timer 耗尽后自动开第 2 波且无提前奖励
	_clear_logs()
	var gold_before_auto: int = g.gold
	var guard2 := 0
	while g.wave < 2 and guard2 < 200:
		g.update(0.05)
		guard2 += 1
	check(g.wave == 2 and g.state == "fighting", "ready_timer 耗尽自动开第 2 波", "guard2=%d" % guard2)
	check(g.ready_timer == 0.0, "自动开波后 ready_timer=0")
	check(_count_events("early_bonus") == 0, "自动开波不发 early_bonus")
	check(g.gold == gold_before_auto, "自动开波不额外加金币")
	check(_count_events("wave_start") == 1 and _events_of("wave_start")[0].wave == 2, "自动开波发 wave_start{wave:2}")
	check(g.enemy_count_remaining() == 16, "第 2 波共 10 virus + 6 spore = 16 只", "remaining=%d" % g.enemy_count_remaining())
	var kinds := {}
	for entry in g.spawn_queue:
		kinds[entry.kind] = kinds.get(entry.kind, 0) + 1
	for e2 in g.enemies:
		kinds[e2.kind] = kinds.get(e2.kind, 0) + 1
	check(kinds.get("virus", 0) == 10 and kinds.get("spore", 0) == 6, "第 2 波怪物种类数量正确")
	var last_virus_idx := -1
	for i in range(g.spawn_queue.size()):
		if g.spawn_queue[i].kind == "virus":
			last_virus_idx = i
	var q_ok := true
	for i in range(g.spawn_queue.size()):
		var entry2: Dictionary = g.spawn_queue[i]
		var expect_delay: float = 0.32
		if entry2.kind == "virus":
			expect_delay = 1.32 if i == last_virus_idx else 0.52
		if not approx(entry2.delay, expect_delay):
			q_ok = false
	check(q_ok, "第 2 波队列 delay 符合 interval/gap 规则", str(g.spawn_queue))
	check(last_virus_idx >= 0 and approx(g.spawn_queue[last_virus_idx].delay, 1.32), "virus 组末项 delay = 0.52+0.8 = 1.32")
	check(g.spawn_queue[g.spawn_queue.size() - 1].kind == "spore" and approx(g.spawn_queue[g.spawn_queue.size() - 1].delay, 0.32), "spore 组末项 delay = 0.32")

	# 提前奖励边界
	var g3 = _new_game(0, true)
	g3.ready_timer = 0.04
	g3.gold = 100
	_clear_logs()
	check(g3.call_next_wave() and _count_events("early_bonus") == 0 and g3.gold == 100, "ready_timer=0.04 不给提前奖励")
	var g4 = _new_game(0, true)
	g4.ready_timer = 0.06
	g4.gold = 100
	_clear_logs()
	g4.call_next_wave()
	check(_count_events("early_bonus") == 1 and _events_of("early_bonus")[0].amount == 7 and g4.gold == 107, "ready_timer=0.06 → bonus=5+ceil(0.06)*2=7")
	var g5 = _new_game(0, true)
	g5.ready_timer = 2.01
	g5.gold = 100
	_clear_logs()
	g5.call_next_wave()
	check(_events_of("early_bonus")[0].amount == 11, "ready_timer=2.01 → ceil=3 → bonus=11")

	# update 自动开波（无提前奖励）+ 同帧刷怪移动
	var ga = _new_game(0, true)
	_clear_logs()
	ga.update(4.0)
	check(ga.state == "fighting" and ga.wave == 1, "update(4.0) 耗尽 ready_timer 自动开第 1 波")
	check(_count_events("early_bonus") == 0 and ga.gold == 150, "自动开波无提前奖励")
	check(_count_events("wave_start") == 1 and _events_of("wave_start")[0].wave == 1, "自动开波发 wave_start")
	check(ga.enemies.size() == 1 and ga.spawn_queue.size() == 7, "自动开波同帧刷出第一只")
	var ae: Dictionary = ga.enemies[0]
	# 单帧推进循环上限 4 次：dt=4.0 速度 62 → move=248px，但最多走 4 格（4*44=176px）
	check(ae.cell == Vector2i(4, 5) and ae.target_cell == Vector2i(5, 5), "dt=4.0 单帧最多走 4 格：停在 (4,5)，目标 (5,5)", "cell=%s target=%s" % [str(ae.cell), str(ae.target_cell)])
	check(approx(ae.progress, 176.0) and approx(ae.pos.x, 202.0, 0.01) and approx(ae.pos.y, 308.0, 0.01), "progress=4*44=176px, pos=格心(4,5)=(202,308)")
	check(approx(ae.remaining, 20.0), "到达 (4,5) 后 remaining=20")
	ga.update(0.1)
	check(ae.cell == Vector2i(4, 5) and approx(ae.progress, 176.0 + 6.2, 0.01) and approx(ae.pos.x, 208.2, 0.01), "下一帧继续沿格心连线前进 6.2px")

	# 暂停
	var gp = _new_game(0, true)
	_clear_logs()
	gp.paused = true
	gp.update(1.0)
	gp.update(1.0)
	check(approx(gp.ready_timer, 4.0) and gp.state == "ready" and events.is_empty() and sfx_log.is_empty(), "ready 状态暂停不推进、不发信号")
	gp.paused = false
	gp.update(1.0)
	check(approx(gp.ready_timer, 3.0), "取消暂停后 ready_timer 正常推进")

	var gpf = _new_game(0, true)
	_start_clean_wave(gpf)
	var pe = _make_enemy(gpf, "virus", Vector2i(0, 5), {"speed": 62.0})
	gpf.update(0.05)
	var snap_pos: Vector2 = pe.pos
	var snap_prog: float = pe.progress
	var snap_age: float = pe.age
	var snap_timer: float = gpf.spawn_timer
	_clear_logs()
	gpf.paused = true
	for _i in range(5):
		gpf.update(0.5)
	check(pe.pos == snap_pos and approx(pe.progress, snap_prog) and approx(pe.age, snap_age), "fighting 暂停：敌人不移动、age 不变")
	check(approx(gpf.spawn_timer, snap_timer) and gpf.enemies.size() == 1 and gpf.spawn_queue.is_empty(), "fighting 暂停：不刷怪")
	check(events.is_empty() and sfx_log.is_empty(), "fighting 暂停：无事件/音效")
	gpf.paused = false
	gpf.update(0.05)
	check(pe.progress > snap_prog, "取消暂停后继续移动")
	gpf.speed = 3.0
	gpf.paused = true
	gpf.update(1.0)
	check(approx(gpf.spawn_timer, snap_timer), "暂停优先于倍速")

	# 倍速
	var gs1 = _new_game(0, true)
	_start_clean_wave(gs1)
	var es1 = _make_enemy(gs1, "virus", Vector2i(0, 5), {"speed": 62.0})
	gs1.update(0.2)
	var p1: float = es1.progress
	check(approx(p1, 62.0 * 0.2), "1x：update(0.2) 前进 12.4px")
	var gs2 = _new_game(0, true)
	gs2.speed = 2.0
	_start_clean_wave(gs2)
	var es2 = _make_enemy(gs2, "virus", Vector2i(0, 5), {"speed": 62.0})
	gs2.update(0.2)
	var p2: float = es2.progress
	check(approx(p2, 62.0 * 0.4), "2x：update(0.2) 前进 24.8px")
	check(approx(p2, p1 * 2.0), "2x 位移是 1x 的两倍")
	var gs3 = _new_game(0, true)
	gs3.speed = 3.0
	_start_clean_wave(gs3)
	var es3 = _make_enemy(gs3, "virus", Vector2i(0, 5), {"speed": 62.0})
	gs3.update(0.2)
	check(approx(es3.progress, 62.0 * 0.6), "3x：update(0.2) 前进 37.2px")
	var gs4 = _new_game(0, true)
	gs4.speed = 2.0
	gs4.update(1.0)
	check(approx(gs4.ready_timer, 2.0), "2x 时 ready_timer 按 2 倍递减")
	# delta <= 0 不推进
	var gs5 = _new_game(0, true)
	_clear_logs()
	gs5.update(0.0)
	gs5.update(-1.0)
	check(approx(gs5.ready_timer, 4.0) and events.is_empty(), "delta <= 0 不推进")

	# 漏怪到 0 → lost，且当帧不再开枪
	var gl = _new_game(0, true)
	gl.gold = 100000
	check(gl.try_place_tower(Data.cell_center(Vector2i(23, 4)), "killer_t"), "准备：在出口旁放狙击塔")
	_start_clean_wave(gl)
	gl.health = 1
	var leaker = _make_enemy(gl, "virus", Vector2i(23, 5), {"speed": 62.0, "target_cell": Vector2i(24, 5), "remaining": 1.0})
	_clear_logs()
	gl.update(1.0)
	check(gl.state == "lost" and gl.health == 0, "漏怪扣光生命 → state=lost, health=0")
	check(_count_events("lost") == 1 and _events_of("lost")[0].is_empty(), "发 lost 事件（空 payload）")
	check(_has_sfx("lost"), "发 lost 音效")
	check(_count_events("leak") == 1 and gl.stats.leaks == 1, "先发 leak 并计 leaks")
	check(not gl.enemies.has(leaker), "漏怪被移除")
	check(_count_events("shot") == 0 and _count_events("hit") == 0, "判负当帧立即停止：塔未开火")
	check(_count_events("wave_clear") == 0, "判负当帧不判清波")
	_clear_logs()
	var ev_n: int = events.size()
	var sfx_n: int = sfx_log.size()
	for _i in range(5):
		gl.update(0.5)
	check(events.size() == ev_n and sfx_log.size() == sfx_n and gl.state == "lost", "lost 状态 update 为空操作")

	# health 2 被 boss leak 5 扣到 0
	var gl2 = _new_game(0, true)
	_start_clean_wave(gl2)
	gl2.health = 2
	var bl = _make_enemy(gl2, "boss", Vector2i(23, 5), {"speed": 27.0, "target_cell": Vector2i(24, 5), "remaining": 1.0, "shield": 0.0})
	_clear_logs()
	gl2.update(2.0)
	check(gl2.health == 0 and gl2.state == "lost", "health 2 被 boss leak 5 钳到 0 并判负")
	check(_events_of("leak")[0].leak == 5 and _events_of("leak")[0].kind == "boss", "boss leak 事件 leak=5")
	check(not gl2.enemies.has(bl), "boss 被移除")


# ── 5. 升级与 12 条分支（6 种塔 × 2 分支）────────────────
func _test_05_upgrade_branches() -> void:
	var branches := [
		["neutrophil", "burst"], ["neutrophil", "laser"],
		["macrophage", "pool"], ["macrophage", "toxin"],
		["plasma", "storm"], ["plasma", "weaken"],
		["killer_t", "execute"], ["killer_t", "rail"],
		["nk", "flame"], ["nk", "frost"],
		["dendritic", "empower"], ["dendritic", "haste"],
	]
	for pair in branches:
		var type_key: String = pair[0]
		var branch_key: String = pair[1]
		_clear_logs()
		var g = _new_game(0, true)
		g.gold = 10000
		var def: Dictionary = Data.TOWERS[type_key]
		var b: Dictionary = Data.tower_branch(type_key, branch_key)
		var cfg1: Dictionary = Data.tower_config(type_key, 1, "")
		var cfg2: Dictionary = Data.tower_config(type_key, 2, branch_key)
		var cfg3: Dictionary = Data.tower_config(type_key, 3, branch_key)
		var cell := Vector2i(3, 0)
		check(g.try_place_tower(Data.cell_center(cell), type_key), "[%s/%s] 放置 1 级塔" % [type_key, branch_key])
		var t: Dictionary = g.towers[0]
		_clear_logs()
		check(t.level == 1 and t.branch == "" and t.spent == int(def.cost), "[%s/%s] 初始 level=1 branch=\"\" spent=cost" % [type_key, branch_key])
		check(approx(t.damage, cfg1.damage) and approx(t.cooldown_max, cfg1.cooldown) and approx(t.range, cfg1.range), "[%s/%s] 1 级数值 == tower_config(L1)" % [type_key, branch_key])
		var s1: Dictionary = g.tower_stats(type_key, 1, "")
		check(approx(s1.damage, cfg1.damage) and approx(s1.cooldown, cfg1.cooldown) and approx(s1.range, cfg1.range), "[%s/%s] tower_stats(L1) 正确" % [type_key, branch_key])

		# 价格表
		check(g.tower_upgrade_cost(t, branch_key) == int(b.upgrade_cost[0]), "[%s/%s] L1→L2 价格 == %d" % [type_key, branch_key, int(b.upgrade_cost[0])])
		check(g.tower_upgrade_cost(t, "nope") == -1, "[%s/%s] 非法分支价格为 -1" % [type_key, branch_key])
		check(g.tower_upgrade_cost(t) == -1, "[%s/%s] L1 不传分支价格为 -1" % [type_key, branch_key])
		check(g.tower_upgrade_cost(t, "") == -1, "[%s/%s] L1 空分支价格为 -1" % [type_key, branch_key])

		# 非法分支 / 不传分支 / 金币不足
		var gold_snap: int = g.gold
		check(not g.upgrade_tower(t, "nope"), "[%s/%s] 非法分支升级失败" % [type_key, branch_key])
		check(not g.upgrade_tower(t), "[%s/%s] L1 不传分支升级失败" % [type_key, branch_key])
		check(g.gold == gold_snap and t.level == 1 and t.branch == "", "[%s/%s] 失败升级不改状态" % [type_key, branch_key])
		var cost1: int = int(b.upgrade_cost[0])
		g.gold = cost1 - 1
		check(not g.upgrade_tower(t, branch_key), "[%s/%s] 金币差 1 升级失败" % [type_key, branch_key])
		check(g.gold == cost1 - 1 and t.level == 1, "[%s/%s] 金币不足不改状态" % [type_key, branch_key])

		# 升到 L2
		g.gold = 10000
		_clear_logs()
		check(g.upgrade_tower(t, branch_key), "[%s/%s] L1→L2 升级成功" % [type_key, branch_key])
		check(g.gold == 10000 - cost1, "[%s/%s] L2 扣款 %d" % [type_key, branch_key, cost1])
		check(t.level == 2 and t.branch == branch_key and t.spent == int(def.cost) + cost1, "[%s/%s] level=2, branch 记录, spent 累加" % [type_key, branch_key])
		check(approx(t.damage, cfg2.damage) and approx(t.cooldown_max, cfg2.cooldown) and approx(t.range, cfg2.range), "[%s/%s] L2 数值 == tower_config(L2)" % [type_key, branch_key])
		var s2: Dictionary = g.tower_stats(type_key, 2, branch_key)
		check(approx(s2.damage, cfg2.damage) and approx(s2.cooldown, cfg2.cooldown) and approx(s2.range, cfg2.range), "[%s/%s] tower_stats(L2) 正确" % [type_key, branch_key])
		check(_count_events("upgrade") == 1 and _has_sfx("upgrade"), "[%s/%s] L2 发 upgrade 事件/音效" % [type_key, branch_key])
		var uev: Dictionary = _events_of("upgrade")[0]
		check(uev.pos == Data.cell_center(cell) and uev.type == type_key and uev.level == 2 and uev.branch == branch_key, "[%s/%s] L2 upgrade payload 正确" % [type_key, branch_key])
		check(g.tower_upgrade_cost(t) == int(b.upgrade_cost[1]), "[%s/%s] L2→L3 价格 == %d" % [type_key, branch_key, int(b.upgrade_cost[1])])
		check(g.tower_upgrade_cost(t, "other") == int(b.upgrade_cost[1]), "[%s/%s] L2 价格忽略传入 branch_key，用 tower.branch" % [type_key, branch_key])

		# 升到 L3（含 cooldown 截断）
		var cost2: int = int(b.upgrade_cost[1])
		t.cooldown = 0.9
		g.gold = cost2 - 1
		check(not g.upgrade_tower(t), "[%s/%s] L2→L3 金币差 1 失败" % [type_key, branch_key])
		g.gold = cost2
		_clear_logs()
		check(g.upgrade_tower(t), "[%s/%s] L2→L3 升级成功" % [type_key, branch_key])
		check(g.gold == 0, "[%s/%s] L3 扣款 %d" % [type_key, branch_key, cost2])
		check(t.level == 3 and t.branch == branch_key and t.spent == int(def.cost) + cost1 + cost2, "[%s/%s] level=3, spent 累计" % [type_key, branch_key])
		check(approx(t.damage, cfg3.damage) and approx(t.cooldown_max, cfg3.cooldown) and approx(t.range, cfg3.range), "[%s/%s] L3 数值 == tower_config(L3)" % [type_key, branch_key])
		check(approx(t.cooldown, minf(0.9, float(cfg3.cooldown))), "[%s/%s] 升级后 cooldown 截断为 min(旧, 新)" % [type_key, branch_key])
		var s3: Dictionary = g.tower_stats(type_key, 3, branch_key)
		check(approx(s3.damage, cfg3.damage) and approx(s3.cooldown, cfg3.cooldown) and approx(s3.range, cfg3.range), "[%s/%s] tower_stats(L3) 正确" % [type_key, branch_key])
		check(_count_events("upgrade") == 1, "[%s/%s] L3 发 upgrade 事件" % [type_key, branch_key])
		var uev3: Dictionary = _events_of("upgrade")[0]
		check(uev3.level == 3 and uev3.branch == branch_key and uev3.type == type_key, "[%s/%s] L3 upgrade payload 正确" % [type_key, branch_key])
		check(g.tower_upgrade_cost(t) == -1 and g.tower_upgrade_cost(t, branch_key) == -1, "[%s/%s] L3 满级价格 -1" % [type_key, branch_key])
		check(not g.upgrade_tower(t) and t.level == 3, "[%s/%s] 满级升级失败" % [type_key, branch_key])

		# 出售
		var expected_refund: int = int(round(float(t.spent) * Data.SELL_REFUND_RATIO))
		check(g.tower_sell_value(t) == expected_refund, "[%s/%s] 出售价 = round(spent*0.65) = %d" % [type_key, branch_key, expected_refund])
		_clear_logs()
		check(g.sell_tower(t), "[%s/%s] 出售成功" % [type_key, branch_key])
		check(g.towers.is_empty() and g.gold == expected_refund, "[%s/%s] 出售移除塔并返还金币" % [type_key, branch_key])
		check(_count_events("sell") == 1 and _has_sfx("sell"), "[%s/%s] 发 sell 事件/音效" % [type_key, branch_key])
		var sev: Dictionary = _events_of("sell")[0]
		check(sev.pos == Data.cell_center(cell) and sev.type == type_key and sev.refund == expected_refund, "[%s/%s] sell payload 正确" % [type_key, branch_key])
		check(not g.sell_tower(t) and g.tower_upgrade_cost(t) == -1, "[%s/%s] 已售塔不可再售/再升级" % [type_key, branch_key])
		check(_route_valid(g), "[%s/%s] 卖塔后 route 合法" % [type_key, branch_key])

	# 副本（非 towers 成员）不可升级/出售
	_clear_logs()
	var gc = _new_game(0, true)
	gc.gold = 10000
	gc.try_place_tower(Data.cell_center(Vector2i(3, 0)), "neutrophil")
	var real_t: Dictionary = gc.towers[0]
	var copy_t: Dictionary = real_t.duplicate(true)
	check(not gc.upgrade_tower(copy_t, "burst"), "不在 towers 里的副本不可升级")
	check(not gc.sell_tower(copy_t), "不在 towers 里的副本不可出售")
	check(gc.tower_upgrade_cost(copy_t, "burst") == -1, "不在 towers 里的副本升级价格为 -1")
	check(real_t.level == 1 and gc.towers.size() == 1, "副本操作不影响真实塔")
	check(gc.upgrade_tower(real_t, "burst") and real_t.level == 2 and real_t.branch == "burst", "真实塔可升级")
	check(gc.upgrade_tower(real_t, "laser") and real_t.level == 3 and real_t.branch == "burst", "L2 后传入其他分支被忽略，仍沿已选分支 burst 升到 L3")
	check(gc.tower_stats("nope", 1).is_empty(), "tower_stats 非法类型返回 {}")


# ── 6. 8 条分支机制 + 基础塔回归 ────────────────────────
func _test_06_branch_mechanics() -> void:
	_test_burst()
	_test_laser()
	_test_rail()
	_test_pool()
	_test_toxin()
	_test_storm()
	_test_weaken()
	_test_execute()
	_test_base_towers()


func _test_burst() -> void:
	_clear_logs()
	var cg = _combat_game("neutrophil", Vector2i(5, 4), 2, "burst")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[burst] 准备 L2 burst 塔")
	var e = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[burst] 开火 1 次")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "neutrophil" and shot.branch == "burst" and shot.shape == "single", "[burst] shot type/branch/shape")
	check(shot.targets.size() == 1 and shot.targets[0] == Data.cell_center(Vector2i(5, 5)), "[burst] shot.targets = [目标位置]")
	check(shot.burst == 3, "[burst] shot.burst == 3")
	check(shot.from == Data.cell_center(Vector2i(5, 4)) and shot.color == Data.TOWERS["neutrophil"].color, "[burst] shot.from/color 正确")
	check(_count_sfx("shoot_neutrophil") == 1 and _count_sfx("hit") == 3, "[burst] 一次开火 1 次音效、3 次命中")
	check(_count_events("hit") == 3, "[burst] 3 次 hit 事件")
	check(approx(e.hp, 100.0 - 5.5 * 3), "[burst] L2 一轮伤害 5.5*3 = 16.5", "hp=%f" % e.hp)
	check(approx(t.cooldown, 0.40) and t.fire_flash == 0.12, "[burst] cooldown=0.40, fire_flash=0.12")
	check(approx(t.aim_angle, (Data.cell_center(Vector2i(5, 5)) - Data.cell_center(Vector2i(5, 4))).angle()), "[burst] aim_angle 指向目标")
	g.update(0.001)
	check(_count_events("shot") == 1, "[burst] 冷却中不重复开火")

	# 目标中途死亡：连发提前 break
	t.cooldown = 0.0
	e.hp = 10.0
	g.gold = 1000
	g.stats.kills = 0
	g.stats.gold_earned = 0
	t.kills = 0
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1 and _events_of("shot")[0].burst == 3, "[burst] 目标死亡帧仍发完整 shot（burst=3）")
	check(_count_events("hit") == 2, "[burst] 第 2 发击杀后 break，只命中 2 次", "hits=%d" % _count_events("hit"))
	check(not g.enemies.has(e), "[burst] 目标被击杀移除")
	check(g.gold == 1000 + 10 + 23 and g.stats.kills == 1 and t.kills == 1, "[burst] 击杀结算（+10 与清波 23）", "gold=%d" % g.gold)
	check(_count_events("kill") == 1 and _has_sfx("kill"), "[burst] kill 事件/音效")

	# L3 burst = 5 发
	var cg3 = _combat_game("neutrophil", Vector2i(5, 4), 3, "burst")
	var g3 = cg3[0]
	var t3: Dictionary = cg3[1]
	var e3 = _make_enemy(g3, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g3.update(0.001)
	check(_events_of("shot")[0].burst == 5 and _count_events("hit") == 5, "[burst] L3 连发 5 次")
	check(approx(e3.hp, 100.0 - 5.5 * 5), "[burst] L3 一轮伤害 27.5")
	check(approx(t3.cooldown_max, 0.34) and approx(t3.range, 142.0), "[burst] L3 cooldown=0.34, range=142")


func _test_laser() -> void:
	_clear_logs()
	var cg = _combat_game("neutrophil", Vector2i(5, 4), 2, "laser")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[laser] 准备 L2 laser 塔")
	var target = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var line6 = _make_enemy(g, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0})
	var line7 = _make_enemy(g, "virus", Vector2i(5, 7), {"hp": 100.0, "remaining": 21.0})
	var far8 = _make_enemy(g, "virus", Vector2i(5, 8), {"hp": 100.0, "remaining": 22.0})
	var off45 = _make_enemy(g, "virus", Vector2i(4, 5), {"hp": 100.0, "remaining": 23.0})
	var off46 = _make_enemy(g, "virus", Vector2i(4, 6), {"hp": 100.0, "remaining": 24.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[laser] 开火 1 次")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "neutrophil" and shot.branch == "laser" and shot.shape == "laser", "[laser] shot type/branch/shape")
	var expect_end := Data.cell_center(Vector2i(5, 4)) + Vector2(0, 1) * 145.0
	check(shot.targets.size() == 1 and shot.targets[0].distance_to(expect_end) < 0.001, "[laser] targets = [tower.pos + dir*range] = (246,409)", "got=%s" % str(shot.targets))
	check(shot.burst == 1, "[laser] burst == 1")
	check(_count_sfx("shoot_laser") == 1 and _count_sfx("shoot_neutrophil") == 0, "[laser] 音效 shoot_laser")
	check(_count_sfx("hit") == 3 and _count_events("hit") == 3, "[laser] 命中 3 个共线敌人")
	check(approx(target.hp, 85.0) and approx(line6.hp, 85.0) and approx(line7.hp, 85.0), "[laser] 共线 3 个各受 15 伤害")
	check(approx(far8.hp, 100.0), "[laser] 超出射线末端（(5,8) 距端点 31 > 11）不受伤")
	check(approx(off45.hp, 100.0) and approx(off46.hp, 100.0), "[laser] 线外敌人（横向偏 44 > 11）不受伤")
	check(approx(t.cooldown, 0.62) and t.fire_flash == 0.12, "[laser] cooldown=0.62")
	check(approx(t.aim_angle, PI / 2.0), "[laser] aim_angle 指向目标")

	# L3：width 26（half 13）、damage 22、range 165
	var cg3 = _combat_game("neutrophil", Vector2i(5, 4), 3, "laser")
	var g3 = cg3[0]
	var t3: Dictionary = cg3[1]
	var tgt3 = _make_enemy(g3, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var near_in = _make_enemy(g3, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0, "pos": Vector2(246.0 + 12.0, 352.0)})
	var near_out = _make_enemy(g3, "virus", Vector2i(5, 7), {"hp": 100.0, "remaining": 21.0, "pos": Vector2(246.0 - 14.0, 396.0)})
	_clear_logs()
	g3.update(0.001)
	var shot3: Dictionary = _events_of("shot")[0]
	var expect_end3 := Data.cell_center(Vector2i(5, 4)) + Vector2(0, 1) * 165.0
	check(shot3.targets[0].distance_to(expect_end3) < 0.001, "[laser] L3 射线长度 165")
	check(approx(tgt3.hp, 78.0) and approx(near_in.hp, 78.0), "[laser] L3 伤害 22，横向偏 12 <= 13 命中")
	check(approx(near_out.hp, 100.0), "[laser] L3 横向偏 14 > 13 不命中", "hp=%f" % near_out.hp)
	check(approx(t3.cooldown_max, 0.52), "[laser] L3 cooldown=0.52")


func _test_rail() -> void:
	_clear_logs()
	var cg = _combat_game("killer_t", Vector2i(5, 4), 2, "rail")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[rail] 准备 L2 rail 塔")
	var boss = _make_enemy(g, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 10.0})
	var v6 = _make_enemy(g, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0})
	var v7 = _make_enemy(g, "virus", Vector2i(5, 7), {"hp": 100.0, "remaining": 21.0})
	var v8 = _make_enemy(g, "virus", Vector2i(5, 8), {"hp": 100.0, "remaining": 22.0})
	var v9 = _make_enemy(g, "virus", Vector2i(5, 9), {"hp": 100.0, "remaining": 23.0})
	var v10 = _make_enemy(g, "virus", Vector2i(5, 10), {"hp": 100.0, "remaining": 24.0})
	var off = _make_enemy(g, "virus", Vector2i(4, 5), {"hp": 100.0, "remaining": 25.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[rail] 开火 1 次")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "killer_t" and shot.branch == "rail" and shot.shape == "rail", "[rail] shot type/branch/shape")
	var expect_end := Data.cell_center(Vector2i(5, 4)) + Vector2(0, 1) * 225.0
	check(shot.targets.size() == 1 and shot.targets[0].distance_to(expect_end) < 0.001, "[rail] targets = [tower.pos + dir*range] = (246,489)", "got=%s" % str(shot.targets))
	check(_count_sfx("shoot_rail") == 1 and _count_sfx("shoot_killer") == 0, "[rail] 音效 shoot_rail")
	check(_count_events("hit") == 5 and _count_sfx("hit") == 5, "[rail] 射线命中 5 个（含 boss）")
	check(approx(boss.hp, 950.0 - 55.0 * 1.4), "[rail] boss 伤害 = 55*1.4 = 77", "hp=%f" % boss.hp)
	check(approx(v6.hp, 45.0) and approx(v7.hp, 45.0) and approx(v8.hp, 45.0) and approx(v9.hp, 45.0), "[rail] 共线普通怪各受 55")
	check(approx(v10.hp, 100.0), "[rail] 超出射线末端 (5,10) 不受伤")
	check(approx(off.hp, 100.0), "[rail] 线外 (4,5) 不受伤")
	check(boss.summoned == 0 and not boss.enraged, "[rail] boss 未越阈值不触发技能")
	check(approx(t.cooldown, 1.6), "[rail] L2 cooldown=1.6")

	# L3 rail：damage 80, boss_bonus 1.6, width 32
	var cg3 = _combat_game("killer_t", Vector2i(5, 4), 3, "rail")
	var g3 = cg3[0]
	var boss3 = _make_enemy(g3, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 10.0})
	var v3 = _make_enemy(g3, "virus", Vector2i(5, 6), {"hp": 200.0, "remaining": 20.0})
	_clear_logs()
	g3.update(0.001)
	check(approx(boss3.hp, 950.0 - 80.0 * 1.6), "[rail] L3 boss 伤害 = 80*1.6 = 128", "hp=%f" % boss3.hp)
	check(approx(v3.hp, 120.0), "[rail] L3 普通怪伤害 80")


func _test_pool() -> void:
	_clear_logs()
	var cg = _combat_game("macrophage", Vector2i(5, 4), 2, "pool")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[pool] 准备 L2 pool 塔")
	var target = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 500.0, "remaining": 10.0})
	var ally = _make_enemy(g, "virus", Vector2i(6, 5), {"hp": 500.0, "remaining": 20.0})
	var far = _make_enemy(g, "virus", Vector2i(7, 5), {"hp": 500.0, "remaining": 30.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[pool] 开火")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "macrophage" and shot.branch == "pool" and shot.shape == "splash", "[pool] shot type/branch/shape")
	check(shot.targets.size() == 1 and shot.targets[0] == Data.cell_center(Vector2i(5, 5)), "[pool] targets = [目标位置]")
	check(_count_sfx("shoot_macrophage") == 1 and _count_sfx("splash") == 1, "[pool] 音效 shoot_macrophage + splash")
	check(_count_events("splash") == 1, "[pool] 发 splash 事件")
	var sp: Dictionary = _events_of("splash")[0]
	check(sp.pos == Data.cell_center(Vector2i(5, 5)) and approx(sp.radius, 56.0) and sp.branch == "pool" and sp.color == Data.TOWERS["macrophage"].color, "[pool] splash payload 正确")
	check(g.zones.size() == 1, "[pool] 生成 1 个腐蚀池")
	var z: Dictionary = g.zones[0]
	var zkeys := true
	for k in ZONE_KEYS:
		if not z.has(k):
			zkeys = false
	check(zkeys, "[pool] zone 包含全部契约字段")
	check(z.pos == Data.cell_center(Vector2i(5, 5)) and approx(z.radius, 60.0), "[pool] zone pos/radius=60")
	check(approx(z.ttl, 3.0) and approx(z.ttl_max, 3.0), "[pool] zone ttl=ttl_max=3.0")
	check(z.kind == "pool" and approx(z.dps, 14.0) and z.color == Color(0.55, 1.0, 0.35, 1.0), "[pool] zone kind/dps/color 正确")
	check(approx(target.hp, 500.0 - 26.0) and approx(ally.hp, 474.0), "[pool] 范围内 2 个敌人各受 26")
	check(approx(far.hp, 500.0), "[pool] 范围外敌人不受伤")
	check(approx(target.slow_timer, 1.6) and approx(target.slow_factor, 0.45) and approx(ally.slow_timer, 1.6), "[pool] 范围减速 1.6s / 0.45")
	check(far.slow_timer == 0.0, "[pool] 范围外不减速")
	check(target.poison_timer == 0.0 and target.poison_dps == 0.0, "[pool] 不上毒")
	check(approx(t.cooldown, 1.2), "[pool] L2 cooldown=1.2")
	check(_count_events("hit") == 2, "[pool] 2 次 hit 事件")

	# 腐蚀池持续伤害（静默）+ ttl 到期移除
	t.cooldown = 1e9
	var hits_after_shot: int = _count_events("hit")
	var sfx_hits_after_shot: int = _count_sfx("hit")
	for _i in range(30):
		g.update(0.05)
	check(g.zones.size() == 1 and approx(g.zones[0].ttl, 1.5, 0.01) and approx(g.zones[0].ttl_max, 3.0), "[pool] 1.5s 后 zone ttl≈1.5，ttl_max 不变")
	var expire_guard := 0
	while not g.zones.is_empty() and expire_guard < 100:
		g.update(0.05)
		expire_guard += 1
	check(g.zones.is_empty(), "[pool] ttl 到期后 zone 被移除")
	check(_count_events("hit") == hits_after_shot and _count_sfx("hit") == sfx_hits_after_shot, "[pool] 池伤害是静默的：不产生额外 hit 事件/音效")
	var target_drop: float = 474.0 - target.hp
	var ticks: int = int(round(target_drop / 4.2))
	check(ticks >= 9 and ticks <= 10, "[pool] 3 秒内结算 9~10 跳，每跳 14*0.3 = 4.2", "ticks=%d drop=%f" % [ticks, target_drop])
	check(approx(ally.hp, target.hp), "[pool] 池内另一敌人受到相同持续伤害")
	check(approx(far.hp, 500.0), "[pool] 池外敌人不持续掉血")

	# 清波时清空 zones
	var cg2 = _combat_game("macrophage", Vector2i(5, 4), 2, "pool")
	var g2 = cg2[0]
	var t2: Dictionary = cg2[1]
	var lone = _make_enemy(g2, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	g2.update(0.001)
	check(g2.zones.size() == 1, "[pool] 清波测试：先产生 zone")
	t2.cooldown = 1e9
	g2._damage(lone, 1000.0, null, true)
	_clear_logs()
	g2.update(0.001)
	check(g2.zones.is_empty() and _count_events("wave_clear") == 1, "[pool] 清波时 zones 被清空")


func _test_toxin() -> void:
	_clear_logs()
	var cg = _combat_game("macrophage", Vector2i(5, 4), 2, "toxin")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[toxin] 准备 L2 toxin 塔")
	var target = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var ally = _make_enemy(g, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 20.0})
	var outside = _make_enemy(g, "virus", Vector2i(7, 5), {"hp": 100.0, "remaining": 30.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[toxin] 开火")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "macrophage" and shot.branch == "toxin" and shot.shape == "splash", "[toxin] shot type/branch/shape")
	check(_count_events("splash") == 1 and _events_of("splash")[0].branch == "toxin" and approx(_events_of("splash")[0].radius, 68.0), "[toxin] splash 事件 branch=toxin radius=68")
	check(_count_sfx("shoot_toxin") == 1, "[toxin] 音效 shoot_toxin")
	check(_count_sfx("shoot_macrophage") == 0, "[toxin] 不发 shoot_macrophage")
	check(_count_sfx("splash") == 0, "[toxin] 不发 splash 音效")
	check(g.zones.is_empty(), "[toxin] 不生成腐蚀池")
	check(approx(target.hp, 80.0) and approx(ally.hp, 80.0) and approx(outside.hp, 100.0), "[toxin] 范围 2 个受伤 20，范围外不受伤")
	check(approx(target.slow_timer, 2.0) and approx(target.slow_factor, 0.5), "[toxin] 减速 2.0s / 0.5")
	check(approx(target.poison_timer, 3.0) and approx(target.poison_dps, 10.0), "[toxin] 命中附加中毒 3.0s / 10dps")
	check(approx(ally.poison_timer, 3.0) and approx(ally.poison_dps, 10.0), "[toxin] 范围其他敌人同样中毒")
	check(outside.poison_timer == 0.0 and outside.poison_dps == 0.0 and outside.slow_timer == 0.0, "[toxin] 范围外不中毒不减速")
	check(_count_events("hit") == 2, "[toxin] 2 次 hit 事件")

	# 中毒持续掉血（静默），timer 到期清零
	t.cooldown = 1e9
	for _i in range(64):
		g.update(0.05)
	check(target.poison_timer == 0.0 and target.poison_dps == 0.0, "[toxin] 3 秒后 poison_timer/poison_dps 归零")
	check(target.slow_timer == 0.0 and target.slow_factor == 0.0, "[toxin] 2 秒后 slow 清零")
	var poison_drop: float = 80.0 - target.hp
	var ticks: int = int(round(poison_drop / 3.0))
	check(ticks >= 9 and ticks <= 10, "[toxin] 3 秒内 9~10 跳，每跳 10*0.3 = 3.0", "ticks=%d drop=%f" % [ticks, poison_drop])
	check(_count_events("hit") == 2 and _count_sfx("hit") == 2, "[toxin] 毒伤静默：无额外 hit 事件/音效")
	check(approx(ally.hp, target.hp) and approx(outside.hp, 100.0), "[toxin] 中毒的都在掉血，范围外不受影响")
	var hp_before: float = target.hp
	for _i in range(20):
		g.update(0.05)
	check(approx(target.hp, hp_before), "[toxin] 毒结束后不再掉血")

	# 精确验证单跳与到期：poison_timer=0.5, dps=10
	var g2 = _new_game(0, true)
	_start_clean_wave(g2)
	var e2 = _make_enemy(g2, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	e2.poison_timer = 0.5
	e2.poison_dps = 10.0
	_clear_logs()
	g2.update(0.3)
	check(approx(e2.hp, 97.0) and approx(e2.poison_timer, 0.2), "[toxin] DoT 跳伤：0.3s 掉 10*0.3=3.0，timer 剩 0.2")
	check(_count_events("hit") == 0 and _count_sfx("hit") == 0, "[toxin] DoT 跳跃无 hit 事件/音效")
	check(approx(g2.stats.damage_dealt, 3.0), "[toxin] DoT 伤害计入 stats.damage_dealt")
	g2.update(0.3)
	check(approx(e2.hp, 97.0) and e2.poison_timer == 0.0 and e2.poison_dps == 0.0, "[toxin] timer 归零当帧不再掉血且 dps 清零")
	g2.update(0.3)
	check(approx(e2.hp, 97.0), "[toxin] 毒结束后不再掉血")


func _test_storm() -> void:
	_clear_logs()
	var cg = _combat_game("plasma", Vector2i(5, 4), 2, "storm")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[storm] 准备 L2 storm 塔")
	var es: Array = []
	for i in range(6):
		es.append(_make_enemy(g, "virus", Vector2i(5 + i, 5), {"hp": 100.0, "remaining": 10.0 + i * 10.0}))
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[storm] 开火")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "plasma" and shot.branch == "storm" and shot.shape == "chain", "[storm] shot type/branch/shape")
	check(shot.targets.size() == 5, "[storm] L2 连锁 5 个目标", "size=%d" % shot.targets.size())
	var tgt_ok := true
	for i in range(5):
		if shot.targets[i] != Data.cell_center(Vector2i(5 + i, 5)):
			tgt_ok = false
	check(tgt_ok, "[storm] 连锁顺序为 5 个相邻目标")
	check(_count_sfx("shoot_plasma") == 1 and _count_events("splash") == 0, "[storm] 音效 shoot_plasma，无 splash")
	check(_count_events("hit") == 5, "[storm] 5 次 hit")
	var dmg_ok := true
	var d0: float = 19.0
	for i in range(5):
		var expect_hp: float = 100.0 - d0 * pow(0.85, float(i))
		if not approx(es[i].hp, expect_hp, 0.001):
			dmg_ok = false
	check(dmg_ok, "[storm] 伤害按 19 * 0.85^i 衰减", "hp=%s" % str([es[0].hp, es[1].hp, es[2].hp, es[3].hp, es[4].hp]))
	check(approx(es[5].hp, 100.0), "[storm] 第 6 个敌人不受影响")
	check(approx(t.cooldown, 0.85), "[storm] L2 cooldown=0.85")

	# L3 storm：7 目标、falloff 0.88、damage 24
	var cg3 = _combat_game("plasma", Vector2i(5, 4), 3, "storm")
	var g3 = cg3[0]
	var es3: Array = []
	for i in range(8):
		es3.append(_make_enemy(g3, "virus", Vector2i(5 + i, 5), {"hp": 100.0, "remaining": 10.0 + i * 10.0}))
	_clear_logs()
	g3.update(0.001)
	var shot3: Dictionary = _events_of("shot")[0]
	check(shot3.targets.size() == 7, "[storm] L3 连锁 7 个目标", "size=%d" % shot3.targets.size())
	check(approx(es3[0].hp, 76.0) and approx(es3[1].hp, 100.0 - 24.0 * 0.88, 0.001) and approx(es3[7].hp, 100.0), "[storm] L3 伤害 24，衰减 0.88，第 8 个不受影响")


func _test_weaken() -> void:
	_clear_logs()
	var cg = _combat_game("plasma", Vector2i(5, 4), 2, "weaken")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[weaken] 准备 L2 weaken 塔")
	# A 最靠前（rem 16），B 相邻（rem 17），C 较后（rem 19）；chain_count=2 → 命中 A、B
	var ea = _make_enemy(g, "virus", Vector2i(8, 5), {"hp": 100.0})
	var eb = _make_enemy(g, "virus", Vector2i(7, 5), {"hp": 100.0})
	var ec = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0})
	check(approx(ea.remaining, 16.0) and approx(eb.remaining, 17.0), "[weaken] 准备：A/B remaining 16/17")
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[weaken] 开火")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "plasma" and shot.branch == "weaken" and shot.shape == "chain", "[weaken] shot branch/shape")
	check(shot.targets.size() == 2, "[weaken] L2 chain_count=2")
	check(shot.targets[0] == Data.cell_center(Vector2i(8, 5)) and shot.targets[1] == Data.cell_center(Vector2i(7, 5)), "[weaken] 目标顺序 A→B")
	check(_count_sfx("shoot_weaken") == 1 and _count_sfx("shoot_plasma") == 0, "[weaken] 音效 shoot_weaken")
	check(approx(ea.hp, 100.0 - 15.0), "[weaken] A 本次伤害 15（先伤害，不吃脆弱加成）", "hp=%f" % ea.hp)
	check(approx(eb.hp, 100.0 - 15.0 * 0.85), "[weaken] B 本次伤害 15*0.85=12.75（同样不吃加成）", "hp=%f" % eb.hp)
	check(approx(ec.hp, 100.0), "[weaken] C 未被连锁")
	check(approx(ea.vulnerable_timer, 3.0) and approx(ea.vulnerable_bonus, 0.30), "[weaken] 命中后 A vulnerable_timer=3.0 / bonus=0.30")
	check(approx(eb.vulnerable_timer, 3.0) and approx(eb.vulnerable_bonus, 0.30), "[weaken] 命中后 B 同样脆弱")
	check(ec.vulnerable_timer == 0.0 and ec.vulnerable_bonus == 0.0, "[weaken] C 不脆弱")
	check(_count_events("hit") == 2, "[weaken] 2 次 hit")

	# 后续伤害 ×(1+0.30)：放一座白细胞在 (8,6) 打最靠前的 A
	t.cooldown = 1e9
	g.gold = 100000
	check(g.try_place_tower(Data.cell_center(Vector2i(8, 6)), "neutrophil"), "[weaken] 准备：在 (8,6) 放白细胞")
	var nt: Dictionary = g.towers[1]
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1 and _events_of("shot")[0].type == "neutrophil", "[weaken] 白细胞开火")
	check(_count_events("hit") == 1, "[weaken] 1 次 hit")
	check(approx(_events_of("hit")[0].amount, 11.0 * 1.3), "[weaken] 脆弱目标受伤 ×1.3 → hit.amount = 14.3", "amount=%f" % _events_of("hit")[0].amount)
	check(approx(ea.hp, 85.0 - 11.0 * 1.3), "[weaken] A 扣 14.3 血", "hp=%f" % ea.hp)
	check(approx(eb.hp, 87.25) and approx(ec.hp, 100.0), "[weaken] B/C 未被该塔命中")

	# 脆弱到期后不再加成
	nt.cooldown = 1e9
	for _i in range(7):
		g.update(0.5)
	check(ea.vulnerable_timer == 0.0 and ea.vulnerable_bonus == 0.0, "[weaken] 3 秒后脆弱到期清零")
	check(eb.vulnerable_timer == 0.0 and eb.vulnerable_bonus == 0.0, "[weaken] B 脆弱同样到期清零")
	nt.cooldown = 0.0
	_clear_logs()
	g.update(0.001)
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 11.0), "[weaken] 到期后伤害恢复 11.0")
	check(approx(ea.hp, 85.0 - 14.3 - 11.0), "[weaken] A 血量累计正确")

	# L3 weaken：3 目标、bonus 0.4
	var cg3 = _combat_game("plasma", Vector2i(5, 4), 3, "weaken")
	var g3 = cg3[0]
	for cell_x in [8, 7, 6, 5]:
		_make_enemy(g3, "virus", Vector2i(cell_x, 5), {"hp": 100.0})
	_clear_logs()
	g3.update(0.001)
	var shot3: Dictionary = _events_of("shot")[0]
	check(shot3.branch == "weaken" and shot3.targets.size() == 3, "[weaken] L3 连锁 3 个目标")
	var vulnerable_any := false
	for ee in g3.enemies:
		if ee.cell == Vector2i(8, 5) and approx(ee.vulnerable_bonus, 0.40) and approx(ee.vulnerable_timer, 3.5):
			vulnerable_any = true
	check(vulnerable_any, "[weaken] L3 施加脆弱 bonus=0.40, time=3.5")


func _test_execute() -> void:
	_clear_logs()
	# L2：伤害 85，阈值 0.25，倍率 3.0
	var cg = _combat_game("killer_t", Vector2i(5, 4), 2, "execute")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[execute] 准备 L2 execute 塔")
	var e = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 600.0, "max_hp": 2000.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[execute] 开火")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "killer_t" and shot.branch == "execute" and shot.shape == "sniper", "[execute] shot type/branch/shape")
	check(shot.targets.size() == 1 and shot.targets[0] == Data.cell_center(Vector2i(5, 5)), "[execute] targets = [目标位置]")
	check(_count_sfx("shoot_killer") == 1, "[execute] 音效 shoot_killer")
	check(approx(e.hp, 600.0 - 85.0), "[execute] 30% 血（阈值以上）不放大：伤害 85", "hp=%f" % e.hp)
	check(approx(_events_of("hit")[0].amount, 85.0), "[execute] hit.amount = 85")
	check(approx(t.cooldown, 1.45), "[execute] L2 cooldown=1.45")

	t.cooldown = 0.0
	e.hp = 400.0  # 20% <= 25%
	_clear_logs()
	g.update(0.001)
	check(approx(e.hp, 400.0 - 85.0 * 3.0), "[execute] 20% 血触发处决：85*3 = 255", "hp=%f" % e.hp)
	check(approx(_events_of("hit")[0].amount, 255.0), "[execute] hit.amount = 255")

	# 正好 25% 边界 → 触发处决
	t.cooldown = 0.0
	e.hp = 500.0  # 500/2000 == 0.25
	_clear_logs()
	g.update(0.001)
	check(approx(e.hp, 500.0 - 255.0), "[execute] 恰好 25% 边界也触发处决（<=）", "hp=%f" % e.hp)
	check(approx(_events_of("hit")[0].amount, 255.0), "[execute] 边界 hit.amount = 255")

	# 非 boss 不吃 boss_bonus；boss 触发处决时同时吃 boss_bonus 与 enrage 检查
	var cg_boss = _combat_game("killer_t", Vector2i(5, 4), 2, "execute")
	var gb = cg_boss[0]
	var tb: Dictionary = cg_boss[1]
	var boss = _make_enemy(gb, "boss", Vector2i(5, 5), {"hp": 2500.0, "max_hp": 10000.0, "shield": 0.0, "remaining": 10.0})
	_clear_logs()
	gb.update(0.001)
	# 85 * 1.8 (boss) * 3 (execute) = 459；boss 血量 25% → 移动步先触发 enrage
	check(approx(boss.hp, 2500.0 - 85.0 * 1.8 * 3.0), "[execute] boss 处决伤害 = 85*1.8*3 = 459", "hp=%f" % boss.hp)
	check(boss.enraged and _count_events("boss_skill") >= 1 and _events_of("boss_skill")[0].skill == "enrage", "[execute] boss 低于 30% 先触发 enrage")
	check(approx(tb.cooldown, 1.45), "[execute] 正常进入冷却")

	# L3：伤害 120，阈值 0.30，倍率 4.0
	var cg3 = _combat_game("killer_t", Vector2i(5, 4), 3, "execute")
	var g3 = cg3[0]
	var t3: Dictionary = cg3[1]
	var e3 = _make_enemy(g3, "virus", Vector2i(5, 5), {"hp": 800.0, "max_hp": 3000.0, "remaining": 10.0})
	_clear_logs()
	g3.update(0.001)
	check(approx(e3.hp, 800.0 - 120.0 * 4.0), "[execute] L3 26.7%（<=30% 阈值）触发处决：120*4 = 480", "hp=%f" % e3.hp)
	check(approx(t3.cooldown_max, 1.30), "[execute] L3 cooldown=1.30")
	t3.cooldown = 0.0
	e3.hp = 1000.0
	_clear_logs()
	g3.update(0.001)
	check(approx(e3.hp, 1000.0 - 120.0), "[execute] L3 33% 血不放大：伤害 120", "hp=%f" % e3.hp)


func _test_base_towers() -> void:
	# 基础 single
	_clear_logs()
	var cg = _combat_game("neutrophil", Vector2i(5, 4), 1, "")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[base/single] 准备 L1 白细胞")
	var e = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "neutrophil" and shot.branch == "" and shot.shape == "single" and shot.burst == 1, "[base/single] shot type/branch/shape/burst")
	check(shot.targets.size() == 1 and shot.targets[0] == Data.cell_center(Vector2i(5, 5)), "[base/single] targets = [目标位置]")
	check(shot.from == Data.cell_center(Vector2i(5, 4)) and shot.color == Data.TOWERS["neutrophil"].color, "[base/single] from/color")
	check(_count_sfx("shoot_neutrophil") == 1 and _count_sfx("hit") == 1, "[base/single] 音效 shoot_neutrophil + hit")
	check(approx(e.hp, 89.0), "[base/single] 伤害 11")
	check(approx(t.cooldown, 0.42) and t.fire_flash == 0.12 and approx(t.aim_angle, PI / 2.0), "[base/single] cooldown 0.42 / fire_flash 0.12 / aim_angle PI/2")
	check(approx(e.flash, 0.1), "[base/single] 受击 flash=0.1")
	g.update(0.05)
	check(_count_events("shot") == 1 and approx(t.fire_flash, 0.07) and approx(e.flash, 0.05), "[base/single] 冷却中不开火；flash 逐帧衰减")
	g.update(0.1)
	g.update(0.1)
	check(t.fire_flash == 0.0 and e.flash == 0.0, "[base/single] flash 衰减到 0 不为负")
	check(approx(t.aim_angle, PI / 2.0), "[base/single] 无目标时 aim_angle 保持上次")

	# 非 killer_t 不优先 boss
	var cg_nb = _combat_game("neutrophil", Vector2i(5, 4), 1, "")
	var gnb = cg_nb[0]
	var boss_nb = _make_enemy(gnb, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 30.0})
	var virus_nb = _make_enemy(gnb, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	gnb.update(0.001)
	check(_events_of("shot")[0].targets[0] == Data.cell_center(Vector2i(6, 5)), "[base/single] 普通塔按 remaining 最小索敌，不优先 boss")
	check(approx(virus_nb.hp, 89.0) and approx(boss_nb.hp, 950.0), "[base/single] 只命中病毒")

	# 基础 splash
	_clear_logs()
	var cg2 = _combat_game("macrophage", Vector2i(5, 4), 1, "")
	var g2 = cg2[0]
	var t2: Dictionary = cg2[1]
	check(not t2.is_empty(), "[base/splash] 准备 L1 巨噬细胞")
	var s_tgt = _make_enemy(g2, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var s_near = _make_enemy(g2, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 20.0})
	var s_far = _make_enemy(g2, "virus", Vector2i(7, 5), {"hp": 100.0, "remaining": 30.0})
	_clear_logs()
	g2.update(0.001)
	var shot2: Dictionary = _events_of("shot")[0]
	check(shot2.type == "macrophage" and shot2.branch == "" and shot2.shape == "splash" and shot2.burst == 1, "[base/splash] shot type/branch/shape/burst")
	check(shot2.targets.size() == 1 and shot2.targets[0] == Data.cell_center(Vector2i(5, 5)), "[base/splash] targets = [目标位置]")
	check(_count_sfx("shoot_macrophage") == 1 and _count_sfx("splash") == 1, "[base/splash] 音效 shoot_macrophage + splash")
	check(_count_events("splash") == 1, "[base/splash] 发 splash 事件")
	var sp2: Dictionary = _events_of("splash")[0]
	check(sp2.pos == Data.cell_center(Vector2i(5, 5)) and approx(sp2.radius, 58.0) and sp2.branch == "", "[base/splash] splash payload")
	check(approx(s_tgt.hp, 76.0) and approx(s_near.hp, 76.0) and approx(s_far.hp, 100.0), "[base/splash] 半径 58 内 2 个各受 24，半径外不受")
	check(approx(s_tgt.slow_timer, 1.6) and approx(s_tgt.slow_factor, 0.45) and approx(s_near.slow_timer, 1.6), "[base/splash] 范围内减速 1.6s/0.45")
	check(s_far.slow_timer == 0.0 and g2.zones.is_empty(), "[base/splash] 范围外不减速、无腐蚀池")
	check(_count_events("hit") == 2 and approx(t2.cooldown, 1.15), "[base/splash] 2 次 hit，cooldown=1.15")

	# 基础 chain
	_clear_logs()
	var cg3 = _combat_game("plasma", Vector2i(5, 4), 1, "")
	var g3 = cg3[0]
	var t3: Dictionary = cg3[1]
	check(not t3.is_empty(), "[base/chain] 准备 L1 浆细胞")
	var c_es: Array = []
	for i in range(4):
		c_es.append(_make_enemy(g3, "virus", Vector2i(5 + i, 5), {"hp": 100.0, "remaining": 10.0 + i * 10.0}))
	_clear_logs()
	g3.update(0.001)
	var shot3: Dictionary = _events_of("shot")[0]
	check(shot3.type == "plasma" and shot3.branch == "" and shot3.shape == "chain" and shot3.burst == 1, "[base/chain] shot type/branch/shape/burst")
	check(shot3.targets.size() == 3, "[base/chain] 连锁 3 个目标")
	check(shot3.targets[0] == Data.cell_center(Vector2i(5, 5)) and shot3.targets[1] == Data.cell_center(Vector2i(6, 5)) and shot3.targets[2] == Data.cell_center(Vector2i(7, 5)), "[base/chain] 目标顺序正确")
	check(_count_sfx("shoot_plasma") == 1 and _count_events("splash") == 0, "[base/chain] 音效 shoot_plasma，无 splash")
	check(approx(c_es[0].hp, 82.0) and approx(c_es[1].hp, 85.6) and approx(c_es[2].hp, 88.48) and approx(c_es[3].hp, 100.0), "[base/chain] 伤害 18 / 14.4 / 11.52，第 4 个不受")
	check(approx(t3.cooldown, 0.9), "[base/chain] cooldown=0.9")

	# 基础 sniper + 优先 boss
	_clear_logs()
	var cg4 = _combat_game("killer_t", Vector2i(5, 4), 1, "")
	var g4 = cg4[0]
	var t4: Dictionary = cg4[1]
	check(not t4.is_empty(), "[base/sniper] 准备 L1 杀伤T细胞")
	var sn_boss = _make_enemy(g4, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 20.0})
	var sn_virus = _make_enemy(g4, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g4.update(0.001)
	var shot4: Dictionary = _events_of("shot")[0]
	check(shot4.type == "killer_t" and shot4.branch == "" and shot4.shape == "sniper" and shot4.burst == 1, "[base/sniper] shot type/branch/shape/burst")
	check(shot4.targets.size() == 1 and shot4.targets[0] == Data.cell_center(Vector2i(5, 5)), "[base/sniper] killer_t 优先选射程内 boss（无视更靠前普通怪）")
	check(_count_sfx("shoot_killer") == 1, "[base/sniper] 音效 shoot_killer")
	check(approx(sn_boss.hp, 950.0 - 68.0 * 1.6), "[base/sniper] boss 伤害 = 68*1.6 = 108.8", "hp=%f" % sn_boss.hp)
	check(approx(sn_virus.hp, 100.0), "[base/sniper] 普通怪未被攻击")
	check(approx(t4.cooldown, 1.6), "[base/sniper] cooldown=1.6")

	# 对普通怪无 boss_bonus；多 boss 选最靠前的 boss
	var cg5 = _combat_game("killer_t", Vector2i(5, 4), 1, "")
	var g5 = cg5[0]
	var v5 = _make_enemy(g5, "virus", Vector2i(5, 5), {"hp": 200.0, "remaining": 10.0})
	_clear_logs()
	g5.update(0.001)
	check(approx(v5.hp, 200.0 - 68.0), "[base/sniper] 对普通怪伤害 68（无加成）")
	var cg6 = _combat_game("killer_t", Vector2i(5, 4), 1, "")
	var g6 = cg6[0]
	var b6a = _make_enemy(g6, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 30.0})
	var b6b = _make_enemy(g6, "boss", Vector2i(6, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 20.0})
	_clear_logs()
	g6.update(0.001)
	check(_events_of("shot")[0].targets[0] == Data.cell_center(Vector2i(6, 5)), "[base/sniper] 多 boss 时选 remaining 最小的 boss")
	check(approx(b6b.hp, 950.0 - 108.8) and approx(b6a.hp, 950.0), "[base/sniper] 只伤害选中的 boss")

	# remaining 并列取 progress 最大
	var cg7 = _combat_game("neutrophil", Vector2i(5, 4), 1, "")
	var g7 = cg7[0]
	var p_lo = _make_enemy(g7, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0, "progress": 100.0})
	var p_hi = _make_enemy(g7, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 10.0, "progress": 200.0})
	_clear_logs()
	g7.update(0.001)
	check(_events_of("shot")[0].targets[0] == Data.cell_center(Vector2i(6, 5)), "[base/single] remaining 并列时选 progress 最大者")
	check(approx(p_hi.hp, 89.0) and approx(p_lo.hp, 100.0), "[base/single] 只命中 progress 最大者")


# ── 7. 敌人能力 ─────────────────────────────────────────
func _test_07_enemy_abilities() -> void:
	_test_spawn_fields()
	_test_shield()
	_test_sprinter()
	_test_splitter()
	_test_boss_summon()
	_test_boss_enrage()


func _test_spawn_fields() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.wave = 1
	g._wave_hp_scale = 1.0
	_clear_logs()
	g._spawn_from_queue("boss")
	check(g.enemies.size() == 1, "[spawn] 刷出 boss")
	var b: Dictionary = g.enemies[0]
	check(b.kind == "boss" and approx(b.hp, 950.0) and approx(b.max_hp, 950.0), "[spawn] boss hp=950")
	check(approx(b.speed, 27.0) and b.reward == 90 and b.leak == 5 and approx(b.radius, 24.0), "[spawn] boss speed/reward/leak/radius")
	check(approx(b.shield, 150.0 * 1.15) and approx(b.shield_max, 150.0 * 1.15), "[spawn] 第 1 波 aegis boss shield=shield_max=150*1.15=172.5")
	check(str(b.get("boss_variant", "")) == "aegis" and b.get("shield_pulsed", true) == false, "[spawn] boss 带 boss_variant=aegis / shield_pulsed=false")
	check(b.cell == Vector2i(0, 5) and b.target_cell == Vector2i(1, 5) and b.pos == Data.cell_center(Vector2i(0, 5)), "[spawn] boss 从入口格心出发")
	check(approx(b.remaining, 24.0) and b.progress == 0.0 and b.age == 0.0, "[spawn] 初始 remaining/progress/age")
	check(b.sprint_timer == 0.0 and b.sprint_cd == 0.0, "[spawn] boss 无冲刺计时")
	check(b.poison_timer == 0.0 and b.vulnerable_timer == 0.0 and b.enraged == false and b.summoned == 0, "[spawn] 技能状态初始为 0/false")
	check(_count_events("boss_spawn") == 1 and _count_sfx("boss") == 1, "[spawn] boss 刷出发 boss_spawn + boss 音效")
	var bsp: Dictionary = _events_of("boss_spawn")[0]
	check(bsp.pos == Data.cell_center(Vector2i(0, 5)) and bsp.id == b.id and bsp.get("variant", "") == "aegis" and bsp.get("name", "") == "重盾超级细菌", "[spawn] boss_spawn payload {pos,id,variant,name}")

	g._spawn_from_queue("sprinter")
	var sp: Dictionary = g.enemies[1]
	check(sp.kind == "sprinter" and approx(sp.speed, 66.0) and approx(sp.sprint_cd, 4.2) and sp.sprint_timer == 0.0, "[spawn] sprinter sprint_cd=4.2, sprint_timer=0")
	g._spawn_from_queue("shield")
	var sh: Dictionary = g.enemies[2]
	check(approx(sh.shield, 80.0) and approx(sh.shield_max, 80.0) and approx(sh.hp, 95.0), "[spawn] shield 敌人 shield=80")
	g._spawn_from_queue("splitter")
	var sl: Dictionary = g.enemies[3]
	check(approx(sl.hp, 130.0) and sl.shield == 0.0 and sl.reward == 20, "[spawn] splitter 字段正确")
	# 速度波次成长
	g.wave = 3
	g._spawn_from_queue("virus")
	var v3: Dictionary = g.enemies[4]
	check(approx(v3.speed, 62.0 * (1.0 + Data.ENEMY_SPEED_PER_WAVE * 2.0)), "[spawn] 第 3 波速度 = 62*(1+0.012*2)")


func _test_shield() -> void:
	_clear_logs()
	var cg = _combat_game("neutrophil", Vector2i(5, 4), 1, "")
	var g = cg[0]
	var t: Dictionary = cg[1]
	var e = _make_enemy(g, "shield", Vector2i(5, 5), {"hp": 95.0, "max_hp": 95.0, "shield": 80.0, "remaining": 10.0})
	check(approx(e.shield_max, 80.0), "[shield] 准备：shield_max=80")
	_clear_logs()
	g.update(0.001)
	check(approx(e.shield, 69.0) and approx(e.hp, 95.0), "[shield] 第一击 11 全被护盾吸收：shield 69, hp 95")
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 11.0), "[shield] hit 事件仍发（amount=11）")
	check(_count_sfx("hit") == 1 and g.stats.damage_dealt == 0.0, "[shield] hit 音效 1 次；未扣血不计入 damage_dealt")
	check(_count_events("shield_break") == 0, "[shield] 盾未破不发 shield_break")

	# 再打 6 发：shield 69→3
	for _i in range(6):
		t.cooldown = 0.0
		g.update(0.001)
	check(approx(e.shield, 3.0) and approx(e.hp, 95.0), "[shield] 共 7 发后 shield=3, hp 仍 95")
	check(_count_events("shield_break") == 0, "[shield] 7 发后仍未破盾")

	# 第 8 发：吸收 3，溢出 8 扣血，盾破一次
	t.cooldown = 0.0
	_clear_logs()
	g.update(0.001)
	check(e.shield == 0.0 and approx(e.hp, 87.0), "[shield] 第 8 发破盾：溢出 8 扣血 → hp 87, shield 0")
	check(_count_events("shield_break") == 1 and _has_sfx("shield_break"), "[shield] 发一次 shield_break 事件/音效")
	var sbev: Dictionary = _events_of("shield_break")[0]
	check(sbev.pos == Data.cell_center(Vector2i(5, 5)), "[shield] shield_break payload pos 正确")
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 11.0), "[shield] 破盾那击 hit.amount = 3吸收+8伤害 = 11")
	check(approx(g.stats.damage_dealt, 8.0), "[shield] damage_dealt 只计溢出 8")

	# 第 9 发：盾已破，正常扣血 11，不再发 shield_break
	t.cooldown = 0.0
	_clear_logs()
	g.update(0.001)
	check(approx(e.hp, 76.0) and e.shield == 0.0, "[shield] 盾破后正常扣血 11 → hp 76")
	check(_count_events("shield_break") == 0 and _count_sfx("shield_break") == 0, "[shield] shield_break 只发一次")
	check(approx(g.stats.damage_dealt, 8.0 + 11.0), "[shield] damage_dealt 累计 19")
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 11.0), "[shield] 盾破后 hit.amount=11")

	# 护盾与脆弱叠加：先脆弱再打盾（amount 先乘 1.5，再被盾吸收）
	var cg2 = _combat_game("neutrophil", Vector2i(5, 4), 1, "")
	var g2 = cg2[0]
	var t2: Dictionary = cg2[1]
	var e2 = _make_enemy(g2, "shield", Vector2i(5, 5), {"hp": 95.0, "max_hp": 95.0, "shield": 10.0, "remaining": 10.0})
	e2.vulnerable_timer = 5.0
	e2.vulnerable_bonus = 0.5
	_clear_logs()
	g2.update(0.001)
	# 11 * 1.5 = 16.5 → 吸收 10，溢出 6.5
	check(e2.shield == 0.0 and approx(e2.hp, 95.0 - 6.5), "[shield] 脆弱放大后先扣盾：16.5 → 吸收 10 溢出 6.5", "hp=%f" % e2.hp)
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 16.5), "[shield] hit.amount = absorbed + amount = 16.5")


func _test_sprinter() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	_start_clean_wave(g)
	var e = _make_enemy(g, "sprinter", Vector2i(0, 5), {"speed": 66.0})
	check(approx(e.sprint_cd, 4.2) and e.sprint_timer == 0.0, "[sprinter] 初始 sprint_cd=4.2, sprint_timer=0")
	var prev_progress: float = e.progress
	var pre_deltas: Array = []
	var sprint_deltas: Array = []
	var trigger_frames: Array = []
	var was_sprinting := false
	var leaked := false
	for f in range(0, 100):
		g.update(0.1)
		if not g.enemies.has(e):
			leaked = true
			break
		var dp: float = e.progress - prev_progress
		prev_progress = e.progress
		var now_sprinting: bool = e.sprint_timer > 0.0
		if now_sprinting:
			if not was_sprinting:
				trigger_frames.append(f)
			sprint_deltas.append(dp)
		else:
			if trigger_frames.is_empty():
				pre_deltas.append(dp)
		was_sprinting = now_sprinting
		# 冲刺速度上限检查：不超过基础*1.9
		if dp > 66.0 * 1.9 * 0.1 + 0.001:
			check(false, "[sprinter] 单帧位移超过冲刺速度上限", "dp=%f" % dp)
	check(not leaked, "[sprinter] 10 秒内未漏怪")
	check(trigger_frames.size() >= 1, "[sprinter] 至少触发一次冲刺")
	check(trigger_frames[0] >= 41 and trigger_frames[0] <= 42, "[sprinter] 首次冲刺在 cd 4.2s 后触发（约第 42 帧）", "frame=%d" % trigger_frames[0])
	var pre_ok := true
	for d in pre_deltas:
		if not approx(d, 6.6, 0.001):
			pre_ok = false
	check(pre_ok and pre_deltas.size() > 0, "[sprinter] 未冲刺时每 0.1s 位移 66*0.1 = 6.6px")
	check(sprint_deltas.size() >= 24 and sprint_deltas.size() <= 26, "[sprinter] 两次冲刺各约 12 帧（1.2s，浮点余量 +1 帧）", "frames=%d" % sprint_deltas.size())
	var sp_ok := true
	for d in sprint_deltas:
		if not approx(d, 66.0 * 1.9 * 0.1, 0.001):
			sp_ok = false
	check(sp_ok, "[sprinter] 冲刺时每 0.1s 位移 66*1.9*0.1 = 12.54px")
	check(approx(66.0 * 1.9 / 66.0, 1.9), "[sprinter] 冲刺倍率 1.9x")
	# 冲刺结束后回到基础速度
	check(e.sprint_timer == 0.0 or e.sprint_timer <= 1.2, "[sprinter] 冲刺计时合理")
	# 下个冲刺间隔 ≈ 4.2s（42 帧）
	check(trigger_frames.size() >= 2, "[sprinter] 冷却结束后再次冲刺", "triggers=%s" % str(trigger_frames))
	if trigger_frames.size() >= 2:
		var gap: int = int(trigger_frames[1]) - int(trigger_frames[0])
		check(gap >= 41 and gap <= 42, "[sprinter] 两次冲刺间隔 ≈ 4.2s（42 帧）", "gap=%d" % gap)

	# 非冲刺敌人不享受冲刺加速
	var g2 = _new_game(0, true)
	_start_clean_wave(g2)
	var v = _make_enemy(g2, "virus", Vector2i(0, 5), {"speed": 62.0})
	g2.update(0.1)
	check(approx(v.progress, 6.2), "[sprinter] 普通病毒无冲刺：0.1s 走 6.2px")


func _test_splitter() -> void:
	_clear_logs()
	var cg = _combat_game("killer_t", Vector2i(5, 4), 1, "")
	var g = cg[0]
	var t: Dictionary = cg[1]
	var gold_before: int = g.gold
	var parent = _make_enemy(g, "splitter", Vector2i(5, 5), {"hp": 50.0, "max_hp": 130.0, "remaining": 10.0, "progress": 123.0})
	_clear_logs()
	g.update(0.001)
	check(not g.enemies.has(parent), "[splitter] 死亡后本体移除")
	check(g.stats.kills == 1 and g.stats.gold_earned == 20 and t.kills == 1, "[splitter] 击杀统计：kills=1, gold_earned=20, tower.kills=1")
	check(_count_events("kill") == 1 and _events_of("kill")[0].kind == "splitter" and _events_of("kill")[0].reward == 20, "[splitter] kill 事件 kind/reward 正确")
	check(_count_events("split") == 1 and _has_sfx("split"), "[splitter] 发 split 事件与音效")
	var sp_ev: Dictionary = _events_of("split")[0]
	check(sp_ev.pos == Data.cell_center(Vector2i(5, 5)) and sp_ev.kind == "spore", "[splitter] split 事件 {pos, kind: spore}")
	check(g.enemies.size() == 2, "[splitter] 死亡生成 2 个子体", "size=%d" % g.enemies.size())
	var expect_child_hp: float = 26.0 * 1.0 * 0.8
	var child_ids := {}
	for i in range(g.enemies.size()):
		var c: Dictionary = g.enemies[i]
		check(c.kind == "spore", "[splitter] 子体种类 spore #%d" % i)
		check(approx(c.hp, expect_child_hp) and approx(c.max_hp, expect_child_hp), "[splitter] 子体 hp = 26*1.0*0.8 = 20.8 #%d" % i)
		check(c.cell == Vector2i(5, 5) and c.target_cell == Vector2i(6, 5), "[splitter] 子体继承 cell/target_cell #%d" % i)
		check(approx(c.progress, 123.0) and approx(c.remaining, 19.0), "[splitter] 子体继承 progress=123 / remaining=dist[5,5]=19 #%d" % i)
		check(approx(c.speed, 98.0) and c.reward == 6 and c.leak == 1 and approx(c.radius, 8.5), "[splitter] 子体 speed/reward/leak/radius #%d" % i)
		check(c.id != parent.id and not child_ids.has(c.id), "[splitter] 子体 id 唯一且为新 id #%d" % i)
		check(c.pos.distance_to(Data.cell_center(Vector2i(5, 5))) <= 20.0, "[splitter] 子体围绕死亡位置小偏移 #%d" % i)
		child_ids[c.id] = true
	check(g.towers[0].cooldown > 0.0, "[splitter] 塔进入冷却")

	# 子体继续走向出口并漏怪（关掉塔避免击杀）
	t.cooldown = 1e9
	var kid1: Dictionary = g.enemies[0]
	var last_prog: float = 0.0
	var prev_prog: float = kid1.progress
	var guard := 0
	while not g.enemies.is_empty() and guard < 3000:
		guard += 1
		g.update(0.05)
		if not g.enemies.is_empty():
			last_prog = g.enemies[0].progress
			if g.enemies[0].progress < prev_prog - 0.00001:
				check(false, "[splitter] 子体 progress 应单调递增")
			prev_prog = g.enemies[0].progress
	check(g.enemies.is_empty(), "[splitter] 两个子体都走到出口", "guard=%d" % guard)
	check(g.stats.leaks == 2 and g.health == Data.MAX_HEALTH - 2, "[splitter] 2 个子体各漏 1 → health 18, leaks 2")
	check(_count_events("leak") == 2, "[splitter] 2 次 leak 事件")
	var leak_kinds_ok := true
	for lev in _events_of("leak"):
		if lev.kind != "spore" or lev.leak != 1 or lev.pos != Data.cell_center(Vector2i(24, 5)):
			leak_kinds_ok = false
	check(leak_kinds_ok, "[splitter] leak 事件均为 spore、leak=1、pos=出口格心")
	check(last_prog > 123.0, "[splitter] 子体确实从死亡位置继续前进")
	check(g.state == "ready" and _count_events("wave_clear") == 1, "[splitter] 清空后清波回 ready")
	check(g.gold == gold_before + 20 + 23, "[splitter] 金币 = 基础 + 击杀 20 + 清波 23", "gold=%d before=%d" % [g.gold, gold_before])
	check(g.stats.kills == 1 and g.stats.gold_earned == 20 + 23, "[splitter] kills=1, gold_earned=43")


func _test_boss_summon() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.wave = 1
	g._wave_hp_scale = 1.5
	var boss = _make_enemy(g, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 10.0, "progress": 33.0})
	check(boss.summoned == 0, "[summon] 初始 summoned=0")

	# 高于 66% 阈值：不召唤（950 → 636.5 = 67%）
	g._damage(boss, 950.0 - 636.5, null, true)
	check(approx(boss.hp, 636.5) and boss.summoned == 0 and g.enemies.size() == 1, "[summon] 67% 血（>66%）不召唤")
	check(_count_events("boss_skill") == 0, "[summon] 未越阈值无 boss_skill")

	# 越过 66%：召唤 2 只 bacteria
	_clear_logs()
	g._damage(boss, 10.0, null, true)
	check(approx(boss.hp, 626.5) and boss.summoned == 1, "[summon] 越过 66% → summoned=1")
	check(g.enemies.size() == 3, "[summon] 场上 1 boss + 2 bacteria")
	check(_count_events("boss_skill") == 1 and _has_sfx("boss_skill"), "[summon] 发 boss_skill 事件与音效")
	var ev1: Dictionary = _events_of("boss_skill")[0]
	check(ev1.skill == "summon" and ev1.kind == "bacteria" and ev1.pos == Data.cell_center(Vector2i(5, 5)), "[summon] boss_skill payload {skill:summon, kind:bacteria, pos}")
	var bacterias: Array = []
	for e in g.enemies:
		if e.kind == "bacteria":
			bacterias.append(e)
	check(bacterias.size() == 2, "[summon] 生成 2 只 bacteria")
	var bac_ok := true
	for b in bacterias:
		if not approx(b.hp, 150.0 * 1.5) or not approx(b.max_hp, 225.0):
			bac_ok = false
		if b.cell != Vector2i(5, 5) or b.target_cell != Vector2i(6, 5) or not approx(b.progress, 33.0):
			bac_ok = false
		if not approx(b.remaining, 19.0) or b.speed != 36.0 or b.leak != 2 or b.reward != 16:
			bac_ok = false
		if b.pos.distance_to(Data.cell_center(Vector2i(5, 5))) > 20.0:
			bac_ok = false
	check(bac_ok, "[summon] bacteria 子体 hp=150*1.5=225、继承 cell/target/progress/remaining")
	check(bacterias[0].id != bacterias[1].id and bacterias[0].id != boss.id, "[summon] 子体 id 唯一")

	# 不重复触发
	g._damage(boss, 1.0, null, true)
	check(boss.summoned == 1 and _count_events("boss_skill") == 1 and g.enemies.size() == 3, "[summon] 66% 阈值只触发一次")

	# 高于 33% 不触发第二档
	g._damage(boss, 625.5 - 323.0, null, true)
	check(approx(boss.hp, 323.0) and boss.summoned == 1 and g.enemies.size() == 3, "[summon] 34% 血（>33%）不召唤第二档")

	# 越过 33%：召唤 4 只 spore
	_clear_logs()
	g._damage(boss, 10.0, null, true)
	check(approx(boss.hp, 313.0) and boss.summoned == 2, "[summon] 越过 33% → summoned=2")
	check(g.enemies.size() == 7, "[summon] 场上 1 boss + 2 bacteria + 4 spore")
	check(_count_events("boss_skill") == 1 and _events_of("boss_skill")[0].kind == "spore", "[summon] 第二次 boss_skill kind=spore")
	check(_count_sfx("boss_skill") == 1, "[summon] 每次召唤各发一次 boss_skill 音效")
	var spores: Array = []
	for e in g.enemies:
		if e.kind == "spore":
			spores.append(e)
	check(spores.size() == 4, "[summon] 生成 4 只 spore")
	var spore_ok := true
	for s in spores:
		if not approx(s.hp, 26.0 * 1.5) or not approx(s.max_hp, 39.0) or s.reward != 6:
			spore_ok = false
	check(spore_ok, "[summon] spore 子体 hp = 26*1.5 = 39")
	g._damage(boss, 10.0, null, true)
	check(boss.summoned == 2 and _count_events("boss_skill") == 1 and g.enemies.size() == 7, "[summon] 33% 阈值只触发一次")

	# 一次伤害同时跨过两个阈值 → 两档都触发（顺序 66% 再 33%）
	var g2 = _new_game(0, true)
	var boss2 = _make_enemy(g2, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 10.0})
	_clear_logs()
	g2._damage(boss2, 700.0, null, true)
	check(boss2.summoned == 2 and g2.enemies.size() == 7, "[summon] 一击跨两档 → 两档都召唤（7 个单位）", "enemies=%d" % g2.enemies.size())
	var skills: Array = _events_of("boss_skill")
	check(skills.size() == 2 and skills[0].kind == "bacteria" and skills[1].kind == "spore", "[summon] 召唤顺序：先 bacteria 后 spore")

	# 死亡时不再召唤
	var g3 = _new_game(0, true)
	var boss3 = _make_enemy(g3, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 10.0})
	g3.gold = 0
	_clear_logs()
	g3._damage(boss3, 2000.0, null, true)
	check(g3.enemies.is_empty() and boss3.summoned == 0, "[summon] 被一击击杀不召唤（无子体）")
	check(_count_events("boss_skill") == 0, "[summon] 死亡不触发 boss_skill")
	check(g3.gold == 90 and g3.stats.kills == 1, "[summon] 仍正常结算击杀 +90")
	check(_count_events("kill") == 1 and _events_of("kill")[0].kind == "boss" and _events_of("kill")[0].reward == 90, "[summon] kill 事件 boss/reward=90")

	# 护盾先吸收：boss 带盾时 hp 不降，不越阈值
	var g4 = _new_game(0, true)
	var boss4 = _make_enemy(g4, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 150.0, "remaining": 10.0})
	g4._damage(boss4, 100.0, null, true)
	check(approx(boss4.shield, 50.0) and approx(boss4.hp, 950.0) and boss4.summoned == 0, "[summon] 护盾吸收期间 hp 不变、不触发召唤")


func _test_boss_enrage() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	_start_clean_wave(g)
	var boss = _make_enemy(g, "boss", Vector2i(0, 5), {"hp": 294.5, "max_hp": 950.0, "shield": 0.0, "speed": 27.0})
	check(approx(boss.hp / boss.max_hp, 0.31, 0.0001), "[enrage] 准备：血量 31%")
	_clear_logs()
	g.update(0.05)
	check(not boss.enraged and _count_events("boss_skill") == 0, "[enrage] 31% 血（>30%）不狂暴")
	check(approx(boss.progress, 27.0 * 0.05), "[enrage] 未狂暴速度 27 → 0.05s 走 1.35px")
	check(approx(boss.pos.x, 26.0 + 1.35) and approx(boss.pos.y, 308.0), "[enrage] 位置沿格心连线移动")

	# 跌破 30%：狂暴一次，速度 ×1.45
	boss.hp = 275.5
	_clear_logs()
	var prev_progress: float = boss.progress
	g.update(0.05)
	check(boss.enraged, "[enrage] 29% 血 → enraged=true")
	check(_count_events("boss_skill") == 1 and _has_sfx("boss_skill"), "[enrage] 发一次 boss_skill 事件与音效")
	var ev: Dictionary = _events_of("boss_skill")[0]
	check(ev.skill == "enrage" and ev.has("pos") and not ev.has("kind"), "[enrage] payload {skill:enrage, pos}，不带 kind")
	check(approx(ev.pos.x, 27.35, 0.01), "[enrage] 事件 pos 为触发时位置")
	check(approx(boss.progress - prev_progress, 27.0 * 1.45 * 0.05, 0.001), "[enrage] 狂暴速度 27*1.45 → 0.05s 走 1.9575px", "delta=%f" % (boss.progress - prev_progress))

	# 不重复触发
	_clear_logs()
	prev_progress = boss.progress
	g.update(0.05)
	check(boss.enraged and _count_events("boss_skill") == 0, "[enrage] 已狂暴不再发事件")
	check(approx(boss.progress - prev_progress, 27.0 * 1.45 * 0.05, 0.001), "[enrage] 狂暴速度持续生效")

	# 正好 30% 边界：<= 触发
	var g2 = _new_game(0, true)
	_start_clean_wave(g2)
	var boss2 = _make_enemy(g2, "boss", Vector2i(0, 5), {"hp": 285.0, "max_hp": 950.0, "shield": 0.0, "speed": 27.0})
	_clear_logs()
	g2.update(0.05)
	check(boss2.enraged and _count_events("boss_skill") == 1, "[enrage] 恰好 30% 血也触发狂暴（<=）")
	check(approx(boss2.progress, 27.0 * 1.45 * 0.05, 0.001), "[enrage] 触发当帧即按狂暴速度移动")

	# 普通敌人不会狂暴
	var g3 = _new_game(0, true)
	_start_clean_wave(g3)
	var v = _make_enemy(g3, "virus", Vector2i(0, 5), {"hp": 5.0, "max_hp": 58.0, "speed": 62.0})
	_clear_logs()
	g3.update(0.05)
	check(not v.enraged and _count_events("boss_skill") == 0, "[enrage] 非 boss 无狂暴")
	check(approx(v.progress, 62.0 * 0.05), "[enrage] 普通敌人速度不变")


# ── 8. 完整通关 20 波 ───────────────────────────────────
func _expected_base_enemies() -> int:
	var total := 0
	for w in Data.WAVES:
		for grp in w.groups:
			total += int(grp.count)
	return total


func _expected_split_children() -> int:
	var total := 0
	for wi in range(Data.TOTAL_WAVES):
		var w: Dictionary = Data.wave_def(wi + 1)
		var split_count: int = int(Data.ENEMIES["splitter"].split.count)
		if str(w.get("mutation", "")) == "split_boost" and Data.mutation_applies("split_boost", "splitter"):
			split_count = int(Data.MUTATIONS["split_boost"].split_count)
		# v14b：Boss 变体 66% 阈值召唤的分裂菌（如 W12 brood 召唤 2 只 splitter）死亡后也会分裂
		var bv: Dictionary = Data.boss_variant_for_wave(wi + 1)
		var summoned_splitters_per_boss: int = 0
		for s in bv.get("summon", []):
			if str(s.kind) == "splitter":
				summoned_splitters_per_boss += int(s.count)
		for grp in w.groups:
			if grp.kind == "splitter":
				total += int(grp.count) * split_count
			elif grp.kind == "boss" and summoned_splitters_per_boss > 0:
				total += int(grp.count) * summoned_splitters_per_boss * split_count
	return total


func _expected_summon_children() -> int:
	var total := 0
	for wi in range(Data.TOTAL_WAVES):
		var w: Dictionary = Data.wave_def(wi + 1)
		var bv: Dictionary = Data.boss_variant_for_wave(wi + 1)
		var per_boss: int = 0
		for s in bv.get("summon", Data.ENEMIES["boss"].get("summon", [])):
			per_boss += int(s.count)
		if bv.has("death_burst"):
			per_boss += int(bv.death_burst.count)
		for grp in w.groups:
			if grp.kind == "boss":
				total += int(grp.count) * per_boss
	return total


func _test_08_full_playthrough() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	var combo := [
		["plasma", "storm"], ["killer_t", "execute"], ["neutrophil", "laser"], ["macrophage", "toxin"],
	]
	var cells: Array = []
	for col in range(1, 24):
		cells.append([Vector2i(col, 4), 0])
		cells.append([Vector2i(col, 6), 1])
	var placed := 0
	var upgraded := 0
	var idx := 0
	for entry in cells:
		var c: Vector2i = entry[0]
		var pick: Array = combo[idx % combo.size()]
		idx += 1
		if g.try_place_tower(Data.cell_center(c), pick[0]):
			placed += 1
			var t: Dictionary = g.towers[g.towers.size() - 1]
			if g.upgrade_tower(t, pick[1]):
				upgraded += 1
				if g.upgrade_tower(t):
					upgraded += 1
	check(placed == cells.size(), "通关阵容 46 座塔全部放置成功", "placed=%d/%d" % [placed, cells.size()])
	check(upgraded == cells.size() * 2, "全部塔升到 L3（76 次升级）", "upgraded=%d" % upgraded)
	var all_l3 := true
	for t in g.towers:
		if t.level != 3:
			all_l3 = false
	check(all_l3, "所有塔等级 == 3")
	check(_route_valid(g), "阵容布置后 route 仍合法")

	_clear_logs()
	var guard := 0
	while g.state != "won" and g.state != "lost" and guard < 200000:
		guard += 1
		if g.state == "ready":
			g.call_next_wave()
		g.update(0.05)
	check(g.state == "won", "20 波全部打完 state == won", "state=%s wave=%d guard=%d hp=%d leaks=%d" % [g.state, g.wave, guard, g.health, g.stats.leaks])
	check(g.wave == Data.TOTAL_WAVES, "最终 wave == TOTAL_WAVES (20)")
	check(_count_events("won") == 1 and _events_of("won")[0].is_empty(), "发一次 won 事件（空 payload）")
	check(_has_sfx("won"), "发 won 音效")
	check(_count_events("lost") == 0 and not _has_sfx("lost"), "通关过程无 lost")
	check(g.health > 0, "通关时生命 > 0", "hp=%d" % g.health)
	check(g.enemies.is_empty() and g.spawn_queue.is_empty() and g.zones.is_empty(), "通关后无敌人/队列/区域残留")
	check(_count_events("wave_clear") == Data.TOTAL_WAVES, "20 波各发一次 wave_clear", "count=%d" % _count_events("wave_clear"))
	var clear_waves := {}
	for ev in _events_of("wave_clear"):
		clear_waves[ev.wave] = ev.bonus
	check(clear_waves.get(Data.TOTAL_WAVES, -1) == Data.WAVE_CLEAR_BASE_BONUS + Data.TOTAL_WAVES * Data.WAVE_CLEAR_PER_WAVE, "第 20 波清波奖励 = 20 + 20*3 = 80")
	check(_count_events("boss_spawn") == 8 and _has_sfx("boss"), "8 只 boss（W6×1/W12×2/W16×2/W20×3）刷出并触发 boss 音效", "boss_spawn=%d" % _count_events("boss_spawn"))
	check(g.stats.leaks == 0, "强阵容零漏怪", "leaks=%d health=%d" % [g.stats.leaks, g.health])
	var expected_total: int = _expected_base_enemies() + _expected_split_children() + _expected_summon_children()
	check(g.stats.kills == expected_total, "击杀数 == 基础敌人 + 分裂子体 + 召唤子体 = %d" % expected_total, "kills=%d" % g.stats.kills)
	check(g.stats.towers_built == cells.size() and g.stats.gold_earned > 0 and g.stats.damage_dealt > 0.0, "stats 统计合理")
	check(_count_events("split") == 64, "64 只分裂菌全部触发分裂（60 基础 + W12 增殖母体召唤 4 只）", "split=%d" % _count_events("split"))
	check(_count_events("boss_skill") > 0, "通关过程触发过 Boss 技能")

	# map.hp_mult / map.gold_mult 生效
	var gm1 = _new_game(1, true)
	gm1.ready_timer = 0.0
	gm1.call_next_wave()
	gm1.update(0.0001)
	var e1: Dictionary = gm1.enemies[0]
	check(approx(e1.hp, 58.0 * 1.12) and approx(e1.max_hp, 58.0 * 1.12), "map 1 hp_mult=1.12 生效：virus hp=64.96")
	check(e1.reward == 10, "map 1 gold_mult=1.0：reward=10")

	var gm2 = _new_game(2, true)
	gm2.ready_timer = 0.0
	gm2.call_next_wave()
	gm2.update(0.0001)
	var e2: Dictionary = gm2.enemies[0]
	check(approx(e2.hp, 58.0 * 1.25) and approx(e2.max_hp, 72.5), "map 2 hp_mult=1.25 生效：virus hp=72.5")
	check(e2.reward == 11, "map 2 gold_mult=1.1 生效：virus reward=round(10*1.1)=11")

	# 波次 hp_scale 与地图倍率叠乘（map 2 第 3 波：hp_scale 1.05 → 1.05*1.25）
	var gm3 = _new_game(2, true)
	gm3.ready_timer = 0.0
	gm3.call_next_wave()
	gm3.spawn_queue.clear()
	gm3.enemies.clear()
	gm3.state = "ready"
	gm3.wave = 2
	gm3.ready_timer = 0.0
	check(gm3.call_next_wave() and gm3.wave == 3, "准备：跳到第 3 波")
	check(approx(gm3._wave_hp_scale, 1.05 * 1.25), "第 3 波 _wave_hp_scale = 1.05 * 1.25 = 1.3125")
	gm3.update(0.0001)
	var e3: Dictionary = gm3.enemies[0]
	check(e3.kind == "bacteria" and approx(e3.hp, 150.0 * 1.05 * 1.25), "第 3 波 bacteria hp = 150*1.05*1.25 = 196.875", "hp=%f" % e3.hp)
	check(e3.reward == 18, "第 3 波 bacteria reward = round(16*1.1) = 18")


# ── 20. v6：索敌优先级 / 持续伤害闭环 / 连击阶梯 / 无尽护盾 ──
func _test_20_v6_tactics_and_juice() -> void:
	_test_20a_target_priority()
	_test_20b_dot_aura_attribution_pool_cap()
	_test_20c_combo_tiers_milestones_heavy_execute()
	_test_20d_endless_shield_scaling()


func _test_20a_target_priority() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v6/target] 放置白细胞")
	var t: Dictionary = g.towers[0]
	check(str(t.get("target_mode", "")) == "first", "[v6/target] 新塔默认 target_mode=first")
	check(g.try_place_tower(Data.cell_center(Vector2i(4, 4)), "dendritic"), "[v6/target] 放置树突细胞（光环）")
	var aura: Dictionary = g.towers[1]

	# set_tower_target_mode 校验
	_clear_logs()
	check(g.set_tower_target_mode({}, "strong") == false, "[v6/target] 空字典设置失败")
	var fake: Dictionary = {"type": "neutrophil", "pos": t.pos, "target_mode": "first"}
	check(g.set_tower_target_mode(fake, "strong") == false, "[v6/target] 不在场塔（副本）设置失败")
	check(g.set_tower_target_mode(t, "boss") == false, "[v6/target] 非法模式设置失败")
	check(str(t.target_mode) == "first", "[v6/target] 失败不改原值")
	check(g.set_tower_target_mode(aura, "strong") == false, "[v6/target] 光环塔不可设置索敌")
	check(g.set_tower_target_mode(t, "strong") == true, "[v6/target] 合法设置 strong 成功")
	check(str(t.target_mode) == "strong", "[v6/target] target_mode 更新为 strong")
	check(_count_events("target_mode") == 1 and _events_of("target_mode")[0].mode == "strong" and _events_of("target_mode")[0].pos == t.pos, "[v6/target] 发 target_mode 事件 {pos, mode}")
	check(_count_sfx("select") == 1, "[v6/target] 设置成功发 select 音效")

	# cycle_tower_target_mode 循环顺序
	_clear_logs()
	check(g.cycle_tower_target_mode(t) == "weak", "[v6/target] strong → weak")
	check(g.cycle_tower_target_mode(t) == "flying", "[v6/target] weak → flying")
	check(g.cycle_tower_target_mode(t) == "first", "[v6/target] flying → first")
	check(g.cycle_tower_target_mode(t) == "strong", "[v6/target] first → strong")
	check(g.cycle_tower_target_mode(aura) == "", "[v6/target] 光环塔 cycle 返回空串")
	check(g.cycle_tower_target_mode(fake) == "", "[v6/target] 不在场塔 cycle 返回空串")
	check(str(t.target_mode) == "strong" and _count_events("target_mode") == 4 and _count_sfx("select") == 4, "[v6/target] 4 次切换各发 1 事件 1 音效")
	check(g.set_tower_target_mode(t, "first") == true, "[v6/target] 复位 first")

	# _find_target 四种模式
	var g2 = _new_game(0, true)
	g2.gold = 1000000
	_start_clean_wave(g2)
	var tp: Vector2 = Data.cell_center(Vector2i(5, 4))
	g2.try_place_tower(tp, "neutrophil")
	var e_first = _make_enemy(g2, "virus", Vector2i(5, 5), {"hp": 100.0, "max_hp": 100.0, "remaining": 5.0, "progress": 10.0})
	var e_strong = _make_enemy(g2, "virus", Vector2i(5, 3), {"hp": 250.0, "max_hp": 250.0, "shield": 30.0, "remaining": 20.0, "progress": 0.0})
	var e_weak = _make_enemy(g2, "virus", Vector2i(6, 4), {"hp": 20.0, "max_hp": 200.0, "remaining": 30.0, "progress": 0.0})
	var e_fly = _make_enemy(g2, "aerosol", Vector2i(4, 4), {"hp": 100.0, "max_hp": 100.0, "remaining": 40.0, "progress": 0.0})
	check(is_same(g2._find_target(tp, 96.0, false), e_first), "[v6/target] 缺省（first）选最靠前")
	check(is_same(g2._find_target(tp, 96.0, false, "first"), e_first), "[v6/target] first 选 remaining 最小")
	check(is_same(g2._find_target(tp, 96.0, false, "strong"), e_strong), "[v6/target] strong 选 hp+shield 最大（250+30）")
	check(is_same(g2._find_target(tp, 96.0, false, "weak"), e_weak), "[v6/target] weak 选血量比例最小（20/200=0.1）")
	check(is_same(g2._find_target(tp, 96.0, false, "flying"), e_fly), "[v6/target] flying 选飞行敌人")
	check(is_same(g2._find_target(tp, 96.0, false, "unknown"), e_first), "[v6/target] 未知模式回退 first")
	g2._remove_enemy(e_fly)
	check(is_same(g2._find_target(tp, 96.0, false, "flying"), e_first), "[v6/target] 射程内无飞行 → flying 回退最靠前")
	check(g2._find_target(tp, 10.0, false, "strong").is_empty(), "[v6/target] 射程内无敌人返回空字典")

	# 平手规则：strong/weak 同值时 remaining 小优先，再比 progress 大
	var gt = _new_game(0, true)
	_start_clean_wave(gt)
	var tpt: Vector2 = Data.cell_center(Vector2i(5, 4))
	var ta = _make_enemy(gt, "virus", Vector2i(4, 4), {"hp": 100.0, "max_hp": 100.0, "remaining": 20.0, "progress": 0.0})
	var tb = _make_enemy(gt, "virus", Vector2i(6, 4), {"hp": 100.0, "max_hp": 100.0, "remaining": 10.0, "progress": 0.0})
	check(is_same(gt._find_target(tpt, 200.0, false, "strong"), tb), "[v6/target] strong 同值：remaining 小优先")
	check(is_same(gt._find_target(tpt, 200.0, false, "weak"), tb), "[v6/target] weak 同比例：remaining 小优先")
	var tc = _make_enemy(gt, "virus", Vector2i(5, 5), {"hp": 100.0, "max_hp": 100.0, "remaining": 10.0, "progress": 7.0})
	check(is_same(gt._find_target(tpt, 200.0, false, "strong"), tc), "[v6/target] strong 同值同 remaining：progress 大优先")
	check(is_same(gt._find_target(tpt, 200.0, false, "weak"), tc), "[v6/target] weak 同比例同 remaining：progress 大优先")
	# "first" 模式 prefer_boss 仍生效
	var gb = _new_game(0, true)
	_start_clean_wave(gb)
	var bpt: Vector2 = Data.cell_center(Vector2i(5, 4))
	var b_normal = _make_enemy(gb, "virus", Vector2i(5, 5), {"hp": 100.0, "max_hp": 100.0, "remaining": 2.0, "progress": 10.0})
	var b_boss = _make_enemy(gb, "boss", Vector2i(5, 3), {"hp": 100.0, "max_hp": 100.0, "remaining": 20.0, "progress": 0.0})
	check(is_same(gb._find_target(bpt, 96.0, true, "first"), b_boss), "[v6/target] first + prefer_boss 优先首领")
	# weak + prefer_boss 不强制首领，按残血比例
	b_normal.hp = 10.0
	b_boss.hp = 100.0
	check(is_same(gb._find_target(bpt, 96.0, true, "weak"), b_normal), "[v6/target] weak + prefer_boss：严格按残血比例选普通怪")

	# 攻击循环把 target_mode 传入：strong 改打硬目标，weak 改打残血目标
	var cg = _combat_game("neutrophil", Vector2i(5, 4), 1, "")
	var ga = cg[0]
	var tower: Dictionary = cg[1]
	var a = _make_enemy(ga, "virus", Vector2i(5, 5), {"hp": 500.0, "max_hp": 500.0, "remaining": 5.0, "progress": 10.0})
	var b = _make_enemy(ga, "virus", Vector2i(5, 3), {"hp": 800.0, "max_hp": 800.0, "remaining": 20.0, "progress": 0.0})
	_clear_logs()
	ga.update(0.001)
	check(_count_events("shot") == 1 and _events_of("shot")[0].targets[0] == a.pos, "[v6/target] 塔开火默认 first 打最靠前")
	tower.cooldown = 0.0
	g_set_mode(ga, tower, "strong")
	_clear_logs()
	ga.update(0.001)
	check(_count_events("shot") == 1 and _events_of("shot")[0].targets[0] == b.pos, "[v6/target] 切 strong 后开火打血更厚的 b")
	tower.cooldown = 0.0
	a.hp = 40.0
	g_set_mode(ga, tower, "weak")
	_clear_logs()
	ga.update(0.001)
	check(_count_events("shot") == 1 and _events_of("shot")[0].targets[0] == a.pos, "[v6/target] 切 weak 后开火打残血的 a")


func g_set_mode(g, tower: Dictionary, mode_key: String) -> void:
	g.set_tower_target_mode(tower, mode_key)


func _test_20b_dot_aura_attribution_pool_cap() -> void:
	# 毒雾：树突光环增伤 ×1.10 → poison_dps 10*1.1=11，记录来源塔
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	_start_clean_wave(g)
	g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	g.try_place_tower(Data.cell_center(Vector2i(6, 4)), "macrophage")
	var tox: Dictionary = g.towers[1]
	check(g.upgrade_tower(tox, "toxin"), "[v6/dot] 准备 L2 毒素巨噬细胞")
	var e_tox = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 500.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	check(approx(e_tox.poison_dps, 11.0, 0.001) and approx(e_tox.poison_timer, 3.0), "[v6/dot] 毒素受光环加成：poison_dps=10*1.1=11", "dps=%f" % e_tox.poison_dps)
	check(is_same(e_tox.get("poison_source", null), tox), "[v6/dot] 敌人记录 poison_source 为施毒塔")
	check(approx(e_tox.hp, 500.0 - 20.0 * 1.1, 0.001), "[v6/dot] 毒素直伤同样吃光环：20*1.1=22", "hp=%f" % e_tox.hp)
	tox.cooldown = 1e9
	var hp_before_tick: float = e_tox.hp
	g.update(0.3)
	check(approx(hp_before_tick - e_tox.hp, 11.0 * 0.3, 0.001), "[v6/dot] 毒跳伤按加成后 dps 结算：11*0.3=3.3", "drop=%f" % (hp_before_tick - e_tox.hp))

	# 无光环时倍率 1.0，旧数值不变，且毒伤击杀归属施毒塔
	var cg = _combat_game("macrophage", Vector2i(5, 4), 2, "toxin")
	var gk = cg[0]
	var tk: Dictionary = cg[1]
	var ek = _make_enemy(gk, "virus", Vector2i(5, 5), {"hp": 1000.0, "remaining": 10.0})
	_clear_logs()
	gk.update(0.001)
	check(approx(ek.poison_dps, 10.0) and is_same(ek.get("poison_source", null), tk), "[v6/dot] 无光环 poison_dps=10 且记录来源")
	tk.cooldown = 1e9
	ek.hp = 1.0
	for _i in range(8):
		if gk._find_enemy(ek) >= 0:
			gk.update(0.05)
	check(gk._find_enemy(ek) < 0 and tk.kills == 1 and int(gk.stats.kills) == 1, "[v6/dot] 毒伤击杀归属来源塔：tower.kills=1", "kills=%d stats=%d" % [tk.kills, int(gk.stats.kills)])

	# 出售来源塔后：毒伤仍结算，击杀不归属、不报错
	var cs = _combat_game("macrophage", Vector2i(5, 4), 2, "toxin")
	var gs = cs[0]
	var ts: Dictionary = cs[1]
	var es = _make_enemy(gs, "virus", Vector2i(5, 5), {"hp": 1000.0, "remaining": 10.0})
	_clear_logs()
	gs.update(0.001)
	check(is_same(es.get("poison_source", null), ts) and approx(es.poison_dps, 10.0), "[v6/dot] 出售前记录来源塔")
	check(gs.sell_tower(ts), "[v6/dot] 卖掉来源塔")
	es.hp = 1.0
	for _i in range(8):
		if gs._find_enemy(es) >= 0:
			gs.update(0.05)
	check(gs._find_enemy(es) < 0 and int(gs.stats.kills) == 1 and ts.kills == 0, "[v6/dot] 来源塔已卖：毒伤照常击杀，不归属已卖塔、不报错", "kills=%d" % ts.kills)

	# 灼烧：树突光环 ×1.10 → burn_dps 8*1.1=8.8，记录 burn_source
	_clear_logs()
	var gf = _new_game(0, true)
	gf.gold = 1000000
	_start_clean_wave(gf)
	check(gf.try_place_tower(Data.cell_center(Vector2i(6, 4)), "dendritic"), "[v6/dot] 准备光环塔")
	check(gf.try_place_tower(Data.cell_center(Vector2i(5, 4)), "nk"), "[v6/dot] 准备 NK 塔")
	var nk: Dictionary = gf.towers[1]
	check(gf.upgrade_tower(nk, "flame"), "[v6/dot] 升级烈焰分支")
	var ef = _make_enemy(gf, "virus", Vector2i(5, 5), {"hp": 500.0, "remaining": 10.0})
	_clear_logs()
	gf.update(0.001)
	check(approx(ef.burn_dps, 8.0 * 1.1, 0.001) and approx(ef.burn_timer, 3.0), "[v6/dot] 烈焰受光环加成：burn_dps=8*1.1=8.8", "dps=%f" % ef.burn_dps)
	check(is_same(ef.get("burn_source", null), nk), "[v6/dot] 敌人记录 burn_source 为烈焰塔")
	nk.cooldown = 1e9
	var hp_before_burn: float = ef.hp
	gf.update(0.3)
	check(approx(hp_before_burn - ef.hp, 8.8 * 0.3, 0.001), "[v6/dot] 灼烧跳伤按加成后 dps 结算：8.8*0.3=2.64", "drop=%f" % (hp_before_burn - ef.hp))

	# 腐蚀池：光环加成到 pool_dps，记录 source；池伤击杀归属来源塔
	var cp = _new_game(0, true)
	cp.gold = 1000000
	_start_clean_wave(cp)
	cp.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	cp.try_place_tower(Data.cell_center(Vector2i(6, 4)), "macrophage")
	var pm: Dictionary = cp.towers[1]
	cp.upgrade_tower(pm, "pool")
	var ep = _make_enemy(cp, "virus", Vector2i(5, 5), {"hp": 1000.0, "remaining": 10.0})
	_clear_logs()
	cp.update(0.001)
	check(cp.zones.size() == 1 and approx(cp.zones[0].dps, 14.0 * 1.1, 0.001), "[v6/dot] 腐蚀池 dps 吃光环：14*1.1=15.4", "dps=%f" % (cp.zones[0].dps if cp.zones.size() > 0 else -1.0))
	check(cp.zones.size() == 1 and is_same(cp.zones[0].get("source", null), pm), "[v6/dot] 腐蚀池记录 source 为来源塔")
	pm.cooldown = 1e9
	ep.hp = 1.0
	for _i in range(8):
		if cp._find_enemy(ep) >= 0:
			cp.update(0.05)
	check(cp._find_enemy(ep) < 0 and pm.kills == 1, "[v6/dot] 腐蚀池伤害击杀归属来源塔", "kills=%d" % pm.kills)

	# 腐蚀池叠层上限：同点最多 3 个，第 4 次只刷新 TTL 最短的池子
	var ccap = _combat_game("macrophage", Vector2i(6, 4), 2, "pool")
	var gc = ccap[0]
	var tc: Dictionary = ccap[1]
	var ec = _make_enemy(gc, "virus", Vector2i(5, 5), {"hp": 100000.0, "max_hp": 100000.0, "remaining": 10.0})
	_clear_logs()
	tc.cooldown = 0.0
	gc.update(0.001)
	tc.cooldown = 0.0
	gc.update(0.001)
	tc.cooldown = 0.0
	gc.update(0.001)
	check(gc.zones.size() == 3, "[v6/pool] 同点连续命中 3 次生成 3 个腐蚀池")
	gc.zones[0].ttl = 0.4
	gc.zones[0].ttl_max = 3.0
	gc.zones[0].dps = 5.0
	gc.zones[0].radius = 30.0
	gc.zones[1].ttl = 2.2
	gc.zones[2].ttl = 2.8
	tc.cooldown = 0.0
	gc.update(0.001)
	check(gc.zones.size() == 3, "[v6/pool] 第 4 次命中不新增池子（上限 3）")
	check(approx(gc.zones[0].ttl, 3.0, 0.01) and approx(gc.zones[0].ttl_max, 3.0, 0.01), "[v6/pool] 刷新 TTL 最短的池子：ttl/ttl_max 回到 3.0", "ttl=%f" % gc.zones[0].ttl)
	check(approx(gc.zones[0].dps, 14.0, 0.001) and approx(gc.zones[0].radius, 60.0, 0.001), "[v6/pool] 刷新池子取 max(dps)/max(radius)", "dps=%f r=%f" % [gc.zones[0].dps, gc.zones[0].radius])
	check(approx(gc.zones[1].ttl, 2.2, 0.01) and approx(gc.zones[2].ttl, 2.8, 0.01), "[v6/pool] 其余池子不被打扰")
	check(is_same(gc.zones[0].source, tc), "[v6/pool] 刷新后 source 指向本次来源塔")

	# 非重叠池不计数：远处已有一个池子 → 同点仍可再放 3 个
	var cfar = _combat_game("macrophage", Vector2i(6, 4), 2, "pool")
	var gfz = cfar[0]
	var tfz: Dictionary = cfar[1]
	var far_pos: Vector2 = Data.cell_center(Vector2i(6, 4)) + Vector2(100.0, 0.0)
	gfz.zones.append({"pos": far_pos, "radius": 60.0, "ttl": 2.9, "ttl_max": 3.0, "kind": "pool", "color": Color(0.55, 1.0, 0.35, 1.0), "dps": 14.0})
	_make_enemy(gfz, "virus", Vector2i(5, 5), {"hp": 100000.0, "max_hp": 100000.0, "remaining": 10.0})
	for _i in range(4):
		tfz.cooldown = 0.0
		gfz.update(0.001)
	check(gfz.zones.size() == 4, "[v6/pool] 距离 > 32 的池子不占叠层名额：远处 1 + 同点 3 = 4", "zones=%d" % gfz.zones.size())
	check(approx(gfz.zones[0].ttl, 2.9, 0.01), "[v6/pool] 远处池子不被刷新")


func _test_20c_combo_tiers_milestones_heavy_execute() -> void:
	# 连击阶梯得分：1~4 杀 ×1.0，5 杀 ×1.10，10 杀 ×1.25，20 杀 ×1.50
	var g = _new_game(0, true)
	_start_clean_wave(g)
	g.score = 0
	var mobs: Array = []
	for _i in range(20):
		mobs.append(_make_enemy(g, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0}))
	_clear_logs()
	g._damage(mobs[0], 100.0, null, false)
	g._damage(mobs[1], 100.0, null, false)
	g._damage(mobs[2], 100.0, null, false)
	g._damage(mobs[3], 100.0, null, false)
	check(g.combo == 4 and g.score == 400, "[v6/combo] 1~4 杀倍率 ×1.0：每杀 100 分", "combo=%d score=%d" % [g.combo, g.score])
	g._damage(mobs[4], 100.0, null, false)
	check(g.combo == 5 and g.score == 400 + 110, "[v6/combo] 第 5 杀 ×1.10：+110（round(100*1.1)）", "score=%d" % g.score)
	var kills5: Array = _events_of("kill")
	check(kills5.size() == 5 and int(kills5[4].combo) == 5 and approx(float(kills5[4].combo_mult), 1.10, 0.001), "[v6/combo] kill 事件带 combo=5 / combo_mult=1.10")
	check(int(kills5[0].combo) == 1 and approx(float(kills5[0].combo_mult), 1.0, 0.001), "[v6/combo] kill 事件带 combo=1 / combo_mult=1.0")
	var ms5: Array = _events_of("combo_milestone")
	check(ms5.size() == 1 and int(ms5[0].combo) == 5 and approx(float(ms5[0].mult), 1.10, 0.001) and ms5[0].pos is Vector2, "[v6/combo] 5 连里程碑事件 {combo, mult, pos}")
	check(_count_sfx("combo") == 1, "[v6/combo] 5 连里程碑发 combo 音效")
	for i in range(5, 9):
		g._damage(mobs[i], 100.0, null, false)
	check(g.combo == 9 and g.score == 510 + 4 * 110, "[v6/combo] 6~9 杀仍 ×1.10：每次 +110", "score=%d" % g.score)
	g._damage(mobs[9], 100.0, null, false)
	check(g.combo == 10 and g.score == 950 + 125, "[v6/combo] 第 10 杀 ×1.25：+125", "score=%d" % g.score)
	check(_events_of("combo_milestone").size() == 2 and int(_events_of("combo_milestone")[1].combo) == 10 and approx(float(_events_of("combo_milestone")[1].mult), 1.25, 0.001), "[v6/combo] 10 连里程碑 mult=1.25")
	for i in range(10, 19):
		g._damage(mobs[i], 100.0, null, false)
	check(g.combo == 19 and g.score == 1075 + 9 * 125, "[v6/combo] 11~19 杀 ×1.25：每次 +125", "score=%d" % g.score)
	g._damage(mobs[19], 100.0, null, false)
	check(g.combo == 20 and g.score == 2200 + 150, "[v6/combo] 第 20 杀 ×1.50：+150", "score=%d" % g.score)
	var ms_all: Array = _events_of("combo_milestone")
	check(ms_all.size() == 3 and int(ms_all[2].combo) == 20 and approx(float(ms_all[2].mult), 1.50, 0.001), "[v6/combo] 20 连里程碑 mult=1.50")
	check(_count_sfx("combo") == 3, "[v6/combo] 里程碑共 3 次 combo 音效")
	var k20: Array = _events_of("kill")
	check(int(k20[19].combo) == 20 and approx(float(k20[19].combo_mult), 1.50, 0.001), "[v6/combo] 第 20 杀 kill 事件 combo=20 / combo_mult=1.50")
	check(int(g.stats.max_combo) == 20 and _count_events("combo_milestone") == 3, "[v6/combo] max_combo=20，非里程碑连击不发事件")
	# 连击窗口超时后回到 ×1.0
	g.update(2.6)
	check(g.combo == 0, "[v6/combo] 2.6s 后 combo 归零")

	# hit 重击/处决标记
	var gh = _new_game(0, true)
	var eh = _make_enemy(gh, "virus", Vector2i(5, 5), {"hp": 10000.0, "max_hp": 10000.0})
	_clear_logs()
	gh._damage(eh, 54.0, null, false)
	gh._damage(eh, 55.0, null, false)
	gh._damage(eh, 30.0, null, false)
	gh._damage(eh, 30.0, null, false, true)
	var hits: Array = _events_of("hit")
	check(hits.size() == 4 and hits[0].heavy == false and hits[0].execute == false, "[v6/hit] 54 伤：heavy=false execute=false")
	check(hits[1].heavy == true and hits[1].execute == false, "[v6/hit] 55 伤（阈值边界）：heavy=true execute=false")
	check(hits[2].heavy == false and hits[2].execute == false, "[v6/hit] 30 伤：heavy=false")
	check(hits[3].heavy == true and hits[3].execute == true, "[v6/hit] 处决：heavy=true execute=true")
	check(_count_sfx("execute") == 1, "[v6/hit] 处决发 execute 音效")
	# 护盾吸收计入重击判定：absorbed + amount
	var eh2 = _make_enemy(gh, "virus", Vector2i(6, 5), {"hp": 10000.0, "max_hp": 10000.0, "shield": 60.0})
	_clear_logs()
	gh._damage(eh2, 50.0, null, false)
	gh._damage(eh2, 60.0, null, false)
	var shits: Array = _events_of("hit")
	check(shits.size() == 2 and approx(shits[0].amount, 50.0) and shits[0].heavy == false, "[v6/hit] 50 伤全吃盾：amount=50 heavy=false")
	check(approx(eh2.shield, 0.0) and approx(eh2.hp, 9950.0), "[v6/hit] 第二击 60：吸收 10 + 扣血 50")
	check(approx(shits[1].amount, 60.0) and shits[1].heavy == true, "[v6/hit] 护盾吸收计入重击：absorbed(10)+amount(50)=60 ≥ 55 → heavy=true")
	check(_count_sfx("execute") == 0, "[v6/hit] 非处决不额外发 execute 音效")

	# 杀伤 T 处决路径端到端：execute 标记与音效由塔开火触发
	var cg = _combat_game("killer_t", Vector2i(5, 4), 2, "execute")
	var ge = cg[0]
	var te: Dictionary = cg[1]
	var ee = _make_enemy(ge, "virus", Vector2i(5, 5), {"hp": 400.0, "max_hp": 2000.0, "remaining": 10.0})
	_clear_logs()
	ge.update(0.001)
	check(_count_events("hit") == 1 and _events_of("hit")[0].execute == true and _events_of("hit")[0].heavy == true, "[v6/hit] 杀伤 T 处决：hit.execute=true heavy=true")
	check(_count_sfx("execute") == 1, "[v6/hit] 杀伤 T 处决发 execute 音效")
	te.cooldown = 0.0
	ee.hp = 600.0
	_clear_logs()
	ge.update(0.001)
	check(_count_events("hit") == 1 and _events_of("hit")[0].execute == false and _events_of("hit")[0].heavy == true, "[v6/hit] 未达处决阈值：execute=false，伤害 85 ≥ 55 仍 heavy=true")
	check(_count_sfx("execute") == 0, "[v6/hit] 未处决不触发 execute 音效")


func _test_20d_endless_shield_scaling() -> void:
	var g = _new_game(0, true)
	_start_clean_wave(g)
	# 20 波及之前：护盾完全不变
	g.wave = Data.TOTAL_WAVES
	g._spawn_from_queue("shield")
	var s20: Dictionary = g.enemies[g.enemies.size() - 1]
	check(approx(s20.shield, 80.0) and approx(s20.shield_max, 80.0), "[v6/endless] 第 20 波护盾不变：80")
	# 第 21 波：80 * 1.10^1 = 88
	g.wave = Data.TOTAL_WAVES + 1
	g._spawn_from_queue("shield")
	var s21: Dictionary = g.enemies[g.enemies.size() - 1]
	check(approx(s21.shield, 88.0, 0.001) and approx(s21.shield_max, 88.0, 0.001), "[v6/endless] 第 21 波护盾 80*1.1=88", "shield=%f" % s21.shield)
	# 第 23 波：80 * 1.10^3 = 106.48
	g.wave = Data.TOTAL_WAVES + 3
	g._spawn_from_queue("shield")
	var s23: Dictionary = g.enemies[g.enemies.size() - 1]
	check(approx(s23.shield, 80.0 * pow(1.10, 3.0), 0.001) and approx(s23.shield_max, 80.0 * pow(1.10, 3.0), 0.001), "[v6/endless] 第 23 波护盾 80*1.1^3=106.48", "shield=%f" % s23.shield)
	# 无盾敌人不受影响
	g._spawn_from_queue("virus")
	var v23: Dictionary = g.enemies[g.enemies.size() - 1]
	check(v23.shield == 0.0 and v23.shield_max == 0.0, "[v6/endless] 无盾敌人护盾仍为 0")
	# 第 20 波：保持不变
	g.wave = Data.TOTAL_WAVES
	g._spawn_from_queue("boss")
	var b20: Dictionary = g.enemies[g.enemies.size() - 1]
	check(approx(b20.shield, 150.0 * 1.35) and approx(b20.shield_max, 150.0 * 1.35) and str(b20.get("boss_variant", "")) == "apex", "[v6/endless] 第 20 波 apex boss 护盾 = 150*1.35=202.5（不再有 150 旧值）", "shield=%f" % b20.shield)

	# _summon_children 同步缩放：wave 22 → 80 * 1.10^2 = 96.8
	var parent: Dictionary = s21
	g.wave = Data.TOTAL_WAVES + 2
	var before_n: int = g.enemies.size()
	g._summon_children(parent, "shield", 2)
	check(g.enemies.size() == before_n + 2, "[v6/endless] _summon_children 生成 2 个盾兵")
	var c0: Dictionary = g.enemies[before_n]
	var c1: Dictionary = g.enemies[before_n + 1]
	check(approx(c0.shield, 80.0 * pow(1.10, 2.0), 0.001) and approx(c1.shield_max, 80.0 * pow(1.10, 2.0), 0.001), "[v6/endless] 召唤盾兵护盾按波次缩放：80*1.1^2=96.8", "shield=%f" % c0.shield)
	g.wave = Data.TOTAL_WAVES
	var before_n2: int = g.enemies.size()
	g._summon_children(parent, "shield", 1)
	var c20: Dictionary = g.enemies[before_n2]
	check(approx(c20.shield, 80.0), "[v6/endless] 第 20 波召唤盾兵护盾不变：80")
	g.wave = Data.TOTAL_WAVES + 2
	var before_n3: int = g.enemies.size()
	g._summon_children(parent, "virus", 1)
	var cv: Dictionary = g.enemies[before_n3]
	check(cv.shield == 0.0 and cv.shield_max == 0.0, "[v6/endless] 无尽波召唤无盾敌人不受影响")


# ── 21. v7：单塔伤害统计 / 分塔种伤害构成 / MVP / Boss 存活 ──
func _sum_damage_by_tower(g) -> float:
	var total: float = 0.0
	var dbt: Dictionary = g.stats.get("damage_by_tower", {})
	for k in dbt.keys():
		total += float(dbt[k])
	return total


func _test_21_v7_damage_stats_and_boss() -> void:
	_test_21a_init_reset_and_direct()
	_test_21b_dot_attribution_and_shield()
	_test_21c_sell_mvp_and_result()
	_test_21d_has_boss_alive()


func _test_21a_init_reset_and_direct() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	check(g.stats.has("damage_by_tower") and g.stats["damage_by_tower"] is Dictionary and (g.stats["damage_by_tower"] as Dictionary).is_empty(), "[v7/dmg] 开局 stats.damage_by_tower 为空字典")
	check(g.get_mvp_tower().is_empty(), "[v7/dmg] 无伤害时 get_mvp_tower 返回 {}")
	g.gold = 100000
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v7/dmg] 放置白细胞")
	var t: Dictionary = g.towers[0]
	check(t.has("damage_dealt") and approx(float(t.get("damage_dealt", -1.0)), 0.0), "[v7/dmg] 新建塔 damage_dealt 初始为 0.0")
	check(g.get_mvp_tower().is_empty(), "[v7/dmg] 塔零伤害时 MVP 仍为空")

	# 直击伤害累加
	_start_clean_wave(g)
	var e = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 1000.0, "max_hp": 1000.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	check(approx(t.damage_dealt, 11.0, 0.001) and approx(float(g.stats["damage_by_tower"].get("neutrophil", 0.0)), 11.0, 0.001), "[v7/dmg] 直击 11 伤害累加到单塔与 damage_by_tower['neutrophil']", "tower=%f by=%s" % [t.damage_dealt, str(g.stats["damage_by_tower"])])
	check(approx(g.stats.damage_dealt, 11.0, 0.001) and approx(_sum_damage_by_tower(g), g.stats.damage_dealt, 0.001), "[v7/dmg] 分塔种伤害之和 == stats.damage_dealt")

	# restart 重置
	g.restart()
	check((g.stats["damage_by_tower"] as Dictionary).is_empty() and approx(g.stats.damage_dealt, 0.0), "[v7/dmg] restart 重置 stats.damage_by_tower 与 damage_dealt")
	check(g.get_mvp_tower().is_empty(), "[v7/dmg] restart 后 MVP 为空")
	# 再制造一点伤害，再 back_to_menu 重置
	g.gold = 100000
	g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	_start_clean_wave(g)
	var e2 = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 1000.0, "max_hp": 1000.0, "remaining": 10.0})
	g.update(0.001)
	check(not (g.stats["damage_by_tower"] as Dictionary).is_empty(), "[v7/dmg] 准备：back_to_menu 前已有伤害记录")
	g.back_to_menu()
	check((g.stats["damage_by_tower"] as Dictionary).is_empty() and approx(g.stats.damage_dealt, 0.0), "[v7/dmg] back_to_menu 重置 stats.damage_by_tower")
	check(g.get_mvp_tower().is_empty() and g._sold_tower_records.is_empty(), "[v7/dmg] back_to_menu 清空 MVP 与已售塔记录")


func _test_21b_dot_attribution_and_shield() -> void:
	# 毒素（树突光环 ×1.1）：直击 22 + 毒跳 11*0.3=3.3，全部计入 macrophage
	_clear_logs()
	var gt = _new_game(0, true)
	gt.gold = 1000000
	_start_clean_wave(gt)
	gt.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	gt.try_place_tower(Data.cell_center(Vector2i(6, 4)), "macrophage")
	var tox: Dictionary = gt.towers[1]
	gt.upgrade_tower(tox, "toxin")
	var et = _make_enemy(gt, "virus", Vector2i(5, 5), {"hp": 5000.0, "max_hp": 5000.0, "remaining": 10.0})
	_clear_logs()
	gt.update(0.001)
	check(approx(tox.damage_dealt, 22.0, 0.001) and approx(float(gt.stats["damage_by_tower"].get("macrophage", 0.0)), 22.0, 0.001), "[v7/dmg] 毒素直击 22 计入单塔与 damage_by_tower")
	tox.cooldown = 1e9
	gt.update(0.3)
	check(approx(tox.damage_dealt, 22.0 + 3.3, 0.001), "[v7/dmg] 毒跳 3.3 累加到施毒塔 damage_dealt", "tower=%f" % tox.damage_dealt)
	check(approx(float(gt.stats["damage_by_tower"].get("macrophage", 0.0)), 25.3, 0.001), "[v7/dmg] 毒跳 3.3 累加到 damage_by_tower['macrophage']", str(gt.stats["damage_by_tower"]))
	check(approx(gt.stats.damage_dealt, 25.3, 0.001) and approx(_sum_damage_by_tower(gt), gt.stats.damage_dealt, 0.001), "[v7/dmg] 毒：分塔种伤害之和 == stats.damage_dealt")
	var mv_t: Dictionary = gt.get_mvp_tower()
	check(int(mv_t.get("id", -1)) == int(tox.id) and str(mv_t.get("type", "")) == "macrophage" and str(mv_t.get("branch", "")) == "toxin" and int(mv_t.get("level", 0)) == 2 and approx(float(mv_t.get("damage", 0.0)), 25.3, 0.001), "[v7/dmg] MVP 为毒素巨噬细胞（id/type/branch/level/damage）", str(mv_t))

	# 烈焰（树突光环 ×1.1）：直击 14*1.1=15.4 + 灼烧 8.8*0.3=2.64，计入 nk
	_clear_logs()
	var gf = _new_game(0, true)
	gf.gold = 1000000
	_start_clean_wave(gf)
	gf.try_place_tower(Data.cell_center(Vector2i(6, 4)), "dendritic")
	gf.try_place_tower(Data.cell_center(Vector2i(5, 4)), "nk")
	var nk: Dictionary = gf.towers[1]
	gf.upgrade_tower(nk, "flame")
	var ef = _make_enemy(gf, "virus", Vector2i(5, 5), {"hp": 5000.0, "max_hp": 5000.0, "remaining": 10.0})
	_clear_logs()
	gf.update(0.001)
	check(approx(nk.damage_dealt, 14.0 * 1.1, 0.001), "[v7/dmg] 烈焰直击 15.4 计入单塔", "tower=%f" % nk.damage_dealt)
	nk.cooldown = 1e9
	gf.update(0.3)
	check(approx(nk.damage_dealt, 15.4 + 8.8 * 0.3, 0.001), "[v7/dmg] 灼烧跳伤 2.64 累加到烈焰塔", "tower=%f" % nk.damage_dealt)
	check(approx(float(gf.stats["damage_by_tower"].get("nk", 0.0)), 15.4 + 8.8 * 0.3, 0.001), "[v7/dmg] 灼烧伤害累加到 damage_by_tower['nk']", str(gf.stats["damage_by_tower"]))
	check(approx(gf.stats.damage_dealt, 15.4 + 2.64, 0.001) and approx(_sum_damage_by_tower(gf), gf.stats.damage_dealt, 0.001), "[v7/dmg] 灼烧：分塔种伤害之和 == stats.damage_dealt")

	# 腐蚀池（树突光环 ×1.1）：直击 26*1.1=28.6 + 池跳 15.4*0.3=4.62，计入 macrophage
	_clear_logs()
	var gp = _new_game(0, true)
	gp.gold = 1000000
	_start_clean_wave(gp)
	gp.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	gp.try_place_tower(Data.cell_center(Vector2i(6, 4)), "macrophage")
	var pm: Dictionary = gp.towers[1]
	gp.upgrade_tower(pm, "pool")
	var ep = _make_enemy(gp, "virus", Vector2i(5, 5), {"hp": 5000.0, "max_hp": 5000.0, "remaining": 10.0})
	_clear_logs()
	gp.update(0.001)
	check(approx(pm.damage_dealt, 26.0 * 1.1, 0.001), "[v7/dmg] 腐蚀池直击 28.6 计入单塔", "tower=%f" % pm.damage_dealt)
	pm.cooldown = 1e9
	gp.update(0.3)
	check(approx(pm.damage_dealt, 28.6 + 14.0 * 1.1 * 0.3, 0.001), "[v7/dmg] 腐蚀池跳伤 4.62 累加到单塔", "tower=%f" % pm.damage_dealt)
	check(approx(float(gp.stats["damage_by_tower"].get("macrophage", 0.0)), 28.6 + 4.62, 0.001), "[v7/dmg] 腐蚀池伤害累加到 damage_by_tower['macrophage']", str(gp.stats["damage_by_tower"]))
	check(approx(gp.stats.damage_dealt, 28.6 + 4.62, 0.001) and approx(_sum_damage_by_tower(gp), gp.stats.damage_dealt, 0.001), "[v7/dmg] 腐蚀池：分塔种伤害之和 == stats.damage_dealt")

	# 护盾吸收不污染 stats.damage_dealt / 单塔 damage_dealt / damage_by_tower
	var gs = _new_game(0, true)
	gs.gold = 100000
	_start_clean_wave(gs)
	gs.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	var ts: Dictionary = gs.towers[0]
	var es = _make_enemy(gs, "virus", Vector2i(5, 5), {"hp": 1000.0, "max_hp": 1000.0, "shield": 50.0, "remaining": 10.0})
	_clear_logs()
	gs.update(0.001)
	check(approx(es.shield, 39.0) and approx(es.hp, 1000.0), "[v7/dmg] 准备：11 伤害全被护盾吸收")
	check(approx(ts.damage_dealt, 0.0) and approx(gs.stats.damage_dealt, 0.0), "[v7/dmg] 全吸收时单塔与全局 damage_dealt 保持 0")
	check(approx(float(gs.stats["damage_by_tower"].get("neutrophil", 0.0)), 0.0), "[v7/dmg] 全吸收时 damage_by_tower 不增加")
	es.shield = 5.0
	ts.cooldown = 0.0
	gs.update(0.001)
	check(approx(es.shield, 0.0) and approx(es.hp, 994.0), "[v7/dmg] 第二击：吸收 5 + 扣血 6")
	check(approx(ts.damage_dealt, 6.0) and approx(gs.stats.damage_dealt, 6.0) and approx(float(gs.stats["damage_by_tower"].get("neutrophil", 0.0)), 6.0), "[v7/dmg] 护盾吸收不计入：只累计溢出伤害 6.0", "tower=%f stats=%f" % [ts.damage_dealt, gs.stats.damage_dealt])
	check(approx(_sum_damage_by_tower(gs), gs.stats.damage_dealt, 0.001), "[v7/dmg] 护盾场景：分塔种伤害之和 == stats.damage_dealt")


func _test_21c_sell_mvp_and_result() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 100000
	_start_clean_wave(g)
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v7/mvp] 放置高输出塔（id 1）")
	check(g.try_place_tower(Data.cell_center(Vector2i(10, 4)), "neutrophil"), "[v7/mvp] 放置低输出塔（id 2，远离敌人）")
	var t_hi: Dictionary = g.towers[0]
	var t_lo: Dictionary = g.towers[1]
	_make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100000.0, "max_hp": 100000.0, "remaining": 10.0})
	_clear_logs()
	for _i in range(3):
		t_hi.cooldown = 0.0
		g.update(0.001)
	check(approx(t_hi.damage_dealt, 33.0, 0.001) and approx(t_lo.damage_dealt, 0.0, 0.001), "[v7/mvp] 高输出塔打出 33，低输出塔 0")
	check(approx(float(g.get_mvp_tower().get("damage", 0.0)), 33.0, 0.001) and int(g.get_mvp_tower().get("id", -1)) == int(t_hi.id), "[v7/mvp] 卖塔前 MVP 为高输出塔")
	# 卖掉高输出塔
	var hi_id: int = int(t_hi.id)
	check(g.sell_tower(t_hi), "[v7/mvp] 卖掉高输出塔")
	check(g._sold_tower_records.size() == 1 and int(g._sold_tower_records[0].id) == hi_id and str(g._sold_tower_records[0].type) == "neutrophil" and approx(float(g._sold_tower_records[0].damage), 33.0, 0.001) and int(g._sold_tower_records[0].kills) == 0, "[v7/mvp] 卖塔记录摘要 {id,type,branch,level,damage,kills}", str(g._sold_tower_records[0]))
	check(approx(float(g.stats["damage_by_tower"].get("neutrophil", 0.0)), 33.0, 0.001), "[v7/mvp] 卖塔后 damage_by_tower 保留该塔种伤害（不回扣）")
	# 低输出塔再打 2 次共 22
	var e_lo = _make_enemy(g, "virus", Vector2i(10, 5), {"hp": 100000.0, "max_hp": 100000.0, "remaining": 10.0})
	for _i in range(2):
		t_lo.cooldown = 0.0
		g.update(0.001)
	check(approx(t_lo.damage_dealt, 22.0, 0.001) and approx(float(g.stats["damage_by_tower"].get("neutrophil", 0.0)), 55.0, 0.001), "[v7/mvp] 出售后在场塔继续累计：单塔 22、塔种合计 55", "lo=%f by=%s" % [t_lo.damage_dealt, str(g.stats["damage_by_tower"])])
	var mvp: Dictionary = g.get_mvp_tower()
	check(int(mvp.get("id", -1)) == hi_id and approx(float(mvp.get("damage", 0.0)), 33.0, 0.001) and str(mvp.get("type", "")) == "neutrophil" and int(mvp.get("level", 0)) == 1, "[v7/mvp] 已卖高输出塔仍被评为 MVP（33 > 22）", str(mvp))
	check(mvp.has("id") and mvp.has("type") and mvp.has("branch") and mvp.has("level") and mvp.has("damage") and mvp.has("kills") and mvp.size() == 6, "[v7/mvp] MVP 字典恰好 6 个字段")

	# _finish 产出 result 含 damage_by_tower 与 mvp_tower（深拷贝）
	g._finish(true)
	check(g.result.has("damage_by_tower") and g.result.has("mvp_tower"), "[v7/mvp] result 含 damage_by_tower 与 mvp_tower")
	check(g.result["damage_by_tower"] is Dictionary and approx(float((g.result["damage_by_tower"] as Dictionary).get("neutrophil", 0.0)), 55.0, 0.001), "[v7/mvp] result.damage_by_tower 数值正确")
	check(g.result["mvp_tower"] is Dictionary and int((g.result["mvp_tower"] as Dictionary).get("id", -1)) == hi_id and approx(float((g.result["mvp_tower"] as Dictionary).get("damage", 0.0)), 33.0, 0.001), "[v7/mvp] result.mvp_tower 为已卖出的高输出塔", str(g.result["mvp_tower"]))
	(g.result["damage_by_tower"] as Dictionary)["neutrophil"] = 0.0
	(g.result["mvp_tower"] as Dictionary)["damage"] = 0.0
	check(approx(float(g.stats["damage_by_tower"].get("neutrophil", 0.0)), 55.0, 0.001) and approx(float(g.get_mvp_tower().get("damage", 0.0)), 33.0, 0.001), "[v7/mvp] result 中两字段为深拷贝，改动不影响 stats / 当前塔")

	# 平手规则：伤害同 → kills 高优先，再 → id 小优先
	var gtie = _new_game(0, true)
	gtie._sold_tower_records = [
		{"id": 5, "type": "a", "branch": "", "level": 1, "damage": 50.0, "kills": 2},
		{"id": 3, "type": "b", "branch": "", "level": 2, "damage": 50.0, "kills": 1},
		{"id": 2, "type": "c", "branch": "", "level": 1, "damage": 50.0, "kills": 2},
	]
	check(int(gtie.get_mvp_tower().get("id", -1)) == 2 and str(gtie.get_mvp_tower().get("type", "")) == "c", "[v7/mvp] 平手：kills 高优先，再按 id 小优先", str(gtie.get_mvp_tower()))
	gtie._sold_tower_records = [{"id": 1, "type": "a", "branch": "", "level": 1, "damage": 0.0, "kills": 9}]
	check(gtie.get_mvp_tower().is_empty(), "[v7/mvp] 全部 0 伤害（即使有击杀）MVP 返回 {}")
	# 在场塔与已售塔混合：在场塔伤害更高时在场塔胜出
	var gm = _new_game(0, true)
	gm.gold = 100000
	gm.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	var tm: Dictionary = gm.towers[0]
	var em = _make_enemy(gm, "virus", Vector2i(5, 5), {"hp": 1000.0, "max_hp": 1000.0, "remaining": 10.0})
	gm._damage(em, 80.0, tm)
	gm._sold_tower_records = [{"id": 99, "type": "x", "branch": "", "level": 1, "damage": 60.0, "kills": 5}]
	check(int(gm.get_mvp_tower().get("id", -1)) == int(tm.id) and approx(float(gm.get_mvp_tower().get("damage", 0.0)), 80.0, 0.001), "[v7/mvp] 在场塔(80) 胜过已售塔(60)")
	tm["damage_dealt"] = 10.0
	check(int(gm.get_mvp_tower().get("id", -1)) == 99, "[v7/mvp] 已售塔(60) 胜过在场塔(10)")

	# 零伤害时 result.mvp_tower 为空字典 + restart 清空已售记录
	var gz = _new_game(0, true)
	gz._finish(false)
	check(gz.result.has("damage_by_tower") and (gz.result["damage_by_tower"] as Dictionary).is_empty() and gz.result.has("mvp_tower") and (gz.result["mvp_tower"] as Dictionary).is_empty(), "[v7/mvp] 零伤害结算：damage_by_tower={}、mvp_tower={}")
	gz._sold_tower_records.append({"id": 1, "type": "x", "branch": "", "level": 1, "damage": 10.0, "kills": 0})
	gz.restart()
	check(gz._sold_tower_records.is_empty() and gz.get_mvp_tower().is_empty(), "[v7/mvp] restart 清空 _sold_tower_records")


func _test_21d_has_boss_alive() -> void:
	var g = _new_game(0, true)
	check(g.has_boss_alive() == false, "[v7/boss] 空场 has_boss_alive=false")
	_make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0})
	check(g.has_boss_alive() == false, "[v7/boss] 只有普通敌人 has_boss_alive=false")
	var boss = _make_enemy(g, "boss", Vector2i(5, 3), {"hp": 950.0, "max_hp": 950.0})
	check(g.has_boss_alive() == true, "[v7/boss] Boss 存活 has_boss_alive=true")
	g._damage(boss, 900.0, null, false)
	check(g._find_enemy(boss) >= 0 and g.has_boss_alive() == true, "[v7/boss] Boss 残血仍存活 has_boss_alive=true")
	g._damage(boss, 9999.0, null, false)
	check(g._find_enemy(boss) < 0 and g.has_boss_alive() == false, "[v7/boss] Boss 被击杀后 has_boss_alive=false")
	_make_enemy(g, "boss", Vector2i(5, 3), {"hp": 0.0, "max_hp": 950.0})
	check(g.has_boss_alive() == false, "[v7/boss] hp<=0 的 Boss 不算存活")
	# 场上同时有多个 Boss：只死一个仍为 true
	var g2 = _new_game(0, true)
	var ba = _make_enemy(g2, "boss", Vector2i(5, 3), {"hp": 100.0, "max_hp": 100.0})
	_make_enemy(g2, "boss", Vector2i(6, 3), {"hp": 100.0, "max_hp": 100.0})
	g2._damage(ba, 500.0, null, false)
	check(g2._find_enemy(ba) < 0 and g2.has_boss_alive() == true, "[v7/boss] 多个 Boss 死 1 个仍返回 true")


# ── 22. v12：无损性能优化（layout_version / 光环缓存 / 缓存一致性 / 性能回归）──
## 独立基准：不经过任何缓存，按原始规则即时计算有效属性。
func _oracle_effective_stats(g, t: Dictionary) -> Dictionary:
	var raw: Dictionary = {
		"damage": float(t.get("damage", 0.0)),
		"cooldown": float(t.get("cooldown_max", 0.0)),
		"range": float(t.get("range", 0.0)),
		"buffed": false,
	}
	var ttype: String = str(t.get("type", ""))
	if not Data.TOWERS.has(ttype) or str(Data.TOWERS[ttype].shape) == "aura":
		return raw
	var dmg_mult: float = 1.0
	var rng_mult: float = 1.0
	var cd_mult: float = 1.0
	for ot in g.towers:
		if is_same(ot, t):
			continue
		var otype: String = str(ot.get("type", ""))
		if not Data.TOWERS.has(otype) or str(Data.TOWERS[otype].shape) != "aura":
			continue
		var cfg_a: Dictionary = Data.tower_config(otype, int(ot.level), str(ot.branch))
		if t.pos.distance_to(ot.pos) <= float(cfg_a.range):
			dmg_mult = maxf(dmg_mult, float(cfg_a.get("damage_mult", 1.0)))
			rng_mult = maxf(rng_mult, float(cfg_a.get("range_mult", 1.0)))
			cd_mult = minf(cd_mult, float(cfg_a.get("cd_mult", 1.0)))
	return {
		"damage": float(t.damage) * dmg_mult,
		"cooldown": float(t.cooldown_max) * cd_mult,
		"range": float(t.range) * rng_mult,
		"buffed": dmg_mult != 1.0 or rng_mult != 1.0 or cd_mult != 1.0,
	}


func _eff_consistent(g, t: Dictionary) -> bool:
	var got: Dictionary = g.tower_effective_stats(t)
	var exp: Dictionary = _oracle_effective_stats(g, t)
	return got.size() == 4 and approx(float(got.damage), float(exp.damage), 0.0001) and approx(float(got.cooldown), float(exp.cooldown), 0.0001) and approx(float(got.range), float(exp.range), 0.0001) and bool(got.buffed) == bool(exp.buffed)


func _test_22_v12_perf_and_layout() -> void:
	_test_22a_layout_version_and_aura_cache()
	_test_22b_effective_stats_perf()


func _test_22a_layout_version_and_aura_cache() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	var v0: int = g.layout_version
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic"), "[v12/layout] 放光环塔")
	var v1: int = g.layout_version
	check(v1 > v0, "[v12/layout] 建塔后 layout_version 递增", "%d → %d" % [v0, v1])
	var aura: Dictionary = g.towers[0]
	check(g.try_place_tower(Data.cell_center(Vector2i(6, 4)), "neutrophil"), "[v12/layout] 放白细胞")
	var v2: int = g.layout_version
	check(v2 > v1, "[v12/layout] 再建塔 layout_version 继续递增")
	var neu: Dictionary = g.towers[1]
	check(_eff_consistent(g, neu) and approx(float(g.tower_effective_stats(neu).damage), 11.0 * 1.10, 0.001), "[v12/cache] 光环 L1：白细胞有效伤害 12.1 与基准一致")
	# 失败的建塔/升级不改变 layout_version
	check(not g.try_place_tower(Data.cell_center(Vector2i(6, 4)), "neutrophil"), "[v12/layout] 已占用格建塔失败")
	check(g.layout_version == v2, "[v12/layout] 建塔失败不改 layout_version")
	check(not g.upgrade_tower(neu, "no_such_branch"), "[v12/layout] 非法分支升级失败")
	check(g.layout_version == v2, "[v12/layout] 升级失败不改 layout_version")

	check(g.upgrade_tower(aura, "empower"), "[v12/layout] 光环升 L2 强化")
	var v3: int = g.layout_version
	check(v3 > v2, "[v12/layout] 升级 L2 后 layout_version 递增")
	check(_eff_consistent(g, neu) and approx(float(g.tower_effective_stats(neu).damage), 11.0 * 1.25, 0.001), "[v12/cache] 光环升 L2：有效伤害 13.75 与基准一致")
	check(g.upgrade_tower(aura), "[v12/layout] 光环升 L3")
	var v4: int = g.layout_version
	check(v4 > v3, "[v12/layout] 升级 L3 后 layout_version 递增")
	check(_eff_consistent(g, neu) and approx(float(g.tower_effective_stats(neu).range), 122.0 * 1.22, 0.001), "[v12/cache] 光环升 L3：有效射程 148.84 与基准一致")
	check(_eff_consistent(g, aura) and bool(g.tower_effective_stats(aura).buffed) == false, "[v12/cache] 光环塔自身仍为原始值 buffed=false")
	# 卖光环塔 → 加成立即消失
	check(g.sell_tower(aura), "[v12/layout] 卖掉光环塔")
	var v5: int = g.layout_version
	check(v5 > v4, "[v12/layout] 卖塔后 layout_version 递增")
	check(_eff_consistent(g, neu) and bool(g.tower_effective_stats(neu).buffed) == false and approx(float(g.tower_effective_stats(neu).damage), 11.0, 0.001), "[v12/cache] 卖光环后白细胞恢复原始 11/0.42/122 且基准一致")
	# 再放新光环塔进入范围（在已有塔之后建光环）
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic"), "[v12/cache] 重新放光环塔")
	var aura2: Dictionary = g.towers[g.towers.size() - 1]
	var v6: int = g.layout_version
	check(v6 > v5, "[v12/layout] 重建光环后 layout_version 递增")
	check(_eff_consistent(g, neu) and bool(g.tower_effective_stats(neu).buffed) == true, "[v12/cache] 已有塔进入新光环范围：缓存即时生效且与基准一致")
	# 卖普通塔 + restart / back_to_menu 递增
	check(g.sell_tower(neu), "[v12/layout] 卖掉普通塔")
	var v7: int = g.layout_version
	check(v7 > v6, "[v12/layout] 卖普通塔后 layout_version 递增")
	g.restart()
	var v8: int = g.layout_version
	check(v8 > v7 and g.towers.is_empty() and g._aura_cache.is_empty(), "[v12/layout] restart 后 layout_version 递增且缓存清空", "v=%d" % v8)
	g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	var v9: int = g.layout_version
	g.back_to_menu()
	var v10: int = g.layout_version
	check(v9 > v8 and v10 > v9, "[v12/layout] back_to_menu 后 layout_version 递增")
	check(g.towers.is_empty() and g._aura_cache.is_empty(), "[v12/cache] back_to_menu 清空光环缓存")

	# 缓存一致性：升级/卖光环、新塔入范围、副本查询、直接篡改字段
	var g2 = _new_game(0, true)
	g2.gold = 1000000
	g2.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	var a2: Dictionary = g2.towers[0]
	g2.try_place_tower(Data.cell_center(Vector2i(6, 4)), "neutrophil")
	var n_in: Dictionary = g2.towers[1]
	g2.try_place_tower(Data.cell_center(Vector2i(8, 4)), "neutrophil")
	var n_edge: Dictionary = g2.towers[2]
	check(_eff_consistent(g2, n_in) and _eff_consistent(g2, n_edge), "[v12/cache] 初始：范围内/外两塔均与基准一致")
	check(bool(g2.tower_effective_stats(n_in).buffed) == true and bool(g2.tower_effective_stats(n_edge).buffed) == false, "[v12/cache] 初始：范围 44 buffed / 距离 132 未 buffed")
	# 副本（同 id 非成员）退回原始值，且不污染真实塔缓存
	var n_copy: Dictionary = n_in.duplicate(true)
	var copy_eff: Dictionary = g2.tower_effective_stats(n_copy)
	check(approx(float(copy_eff.damage), 11.0) and approx(float(copy_eff.cooldown), 0.42) and approx(float(copy_eff.range), 122.0) and copy_eff.buffed == false, "[v12/cache] 未入场副本返回原始值 buffed=false")
	check(_eff_consistent(g2, n_in) and bool(g2.tower_effective_stats(n_in).buffed) == true and approx(float(g2.tower_effective_stats(n_in).damage), 11.0 * 1.10, 0.001), "[v12/cache] 查询副本后真实塔缓存未被污染")
	# 虚假 id 的未入场字典
	var ghost: Dictionary = {"id": 99999, "type": "neutrophil", "damage": 11.0, "cooldown_max": 0.42, "range": 122.0, "pos": Data.cell_center(Vector2i(6, 4))}
	var ghost_eff: Dictionary = g2.tower_effective_stats(ghost)
	check(approx(float(ghost_eff.damage), 11.0) and ghost_eff.buffed == false, "[v12/cache] 未入场新 id 字典返回原始值 buffed=false")
	check(_eff_consistent(g2, n_in) and bool(g2.tower_effective_stats(n_in).buffed) == true, "[v12/cache] 查询未入场字典后真实塔缓存不受影响")
	# 升级光环 L2 强化（范围 130）：132 仍在外； L3（142）进入范围
	g2.upgrade_tower(a2, "empower")
	check(_eff_consistent(g2, n_edge) and bool(g2.tower_effective_stats(n_edge).buffed) == false, "[v12/cache] 光环 L2 范围 130：距离 132 仍未 buffed")
	g2.upgrade_tower(a2)
	check(_eff_consistent(g2, n_edge) and bool(g2.tower_effective_stats(n_edge).buffed) == true and approx(float(g2.tower_effective_stats(n_edge).damage), 11.0 * 1.40, 0.001), "[v12/cache] 光环 L3 范围 142：距离 132 进入光环 → 15.4 与基准一致")
	check(_eff_consistent(g2, n_in), "[v12/cache] L3：范围内塔仍与基准一致")
	# 直接篡改普通塔基础字段：缓存自动失效并重算
	n_in.damage = 30.0
	check(_eff_consistent(g2, n_in) and approx(float(g2.tower_effective_stats(n_in).damage), 30.0 * 1.40, 0.001) and bool(g2.tower_effective_stats(n_in).buffed) == true, "[v12/cache] 篡改塔 damage=30 → 自动重算 30*1.40=42", str(g2.tower_effective_stats(n_in)))
	n_in.range = 200.0
	check(_eff_consistent(g2, n_in) and approx(float(g2.tower_effective_stats(n_in).range), 200.0 * 1.22, 0.001), "[v12/cache] 篡改塔 range=200 → 自动重算 244")
	n_in.pos = Data.cell_center(Vector2i(15, 4))
	check(_eff_consistent(g2, n_in) and bool(g2.tower_effective_stats(n_in).buffed) == false, "[v12/cache] 篡改塔 pos 移出光环 → 自动重算 unbuffed")
	n_in.damage = 11.0
	n_in.range = 122.0
	n_in.pos = Data.cell_center(Vector2i(6, 4))
	check(_eff_consistent(g2, n_in) and bool(g2.tower_effective_stats(n_in).buffed) == true, "[v12/cache] 恢复字段后与基准一致")
	# 直接篡改光环塔字段（pos / level）：签名校验自动失效
	a2.pos = Data.cell_center(Vector2i(20, 0))
	check(_eff_consistent(g2, n_in) and _eff_consistent(g2, n_edge) and bool(g2.tower_effective_stats(n_in).buffed) == false and bool(g2.tower_effective_stats(n_edge).buffed) == false, "[v12/cache] 篡改光环 pos 远离 → 两塔均自动失效为 unbuffed 且与基准一致")
	a2.pos = Data.cell_center(Vector2i(5, 4))
	check(_eff_consistent(g2, n_in) and _eff_consistent(g2, n_edge) and bool(g2.tower_effective_stats(n_in).buffed) == true, "[v12/cache] 光环 pos 复原 → 两塔恢复加成且与基准一致")
	a2.level = 1
	check(_eff_consistent(g2, n_edge) and bool(g2.tower_effective_stats(n_edge).buffed) == false, "[v12/cache] 篡改光环 level=1（范围 120）→ 自动失效，距离 132 unbuffed")
	a2.level = 3
	check(_eff_consistent(g2, n_edge) and bool(g2.tower_effective_stats(n_edge).buffed) == true, "[v12/cache] 光环 level 复原 3 → 恢复 1.40 加成")
	# 卖光环 → 全部恢复原始
	check(g2.sell_tower(a2), "[v12/cache] 卖掉 L3 光环")
	check(_eff_consistent(g2, n_in) and _eff_consistent(g2, n_edge) and bool(g2.tower_effective_stats(n_in).buffed) == false and bool(g2.tower_effective_stats(n_edge).buffed) == false, "[v12/cache] 卖光环后两塔均恢复原始且与基准一致")
	# 战斗中连续开火数值不退化：同一塔两次查询返回相同数值
	var cg = _combat_game("neutrophil", Vector2i(5, 4), 1, "")
	var cg_t: Dictionary = cg[1]
	check(_eff_consistent(cg[0], cg_t) and approx(float(cg[0].tower_effective_stats(cg_t).damage), 11.0), "[v12/cache] 无光环场景与基准一致")


func _test_22b_effective_stats_perf() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 10000000
	var placed: int = 0
	var aura_n: int = 0
	for r in range(0, 4):
		for col in range(0, 22):
			if placed >= 80:
				break
			var cell := Vector2i(col, r)
			if Data.map_cell_blocked(g.map, cell):
				continue
			var kind: String = "dendritic" if placed % 10 == 0 else "neutrophil"
			if g.try_place_tower(Data.cell_center(cell), kind):
				placed += 1
				if kind == "dendritic":
					aura_n += 1
	check(placed == 80 and g.towers.size() == 80, "[v12/perf] 准备 80 座塔", "placed=%d" % placed)
	check(aura_n == 8, "[v12/perf] 其中 8 座树突光环", "aura=%d" % aura_n)
	var all_ok := true
	for t in g.towers:
		if not _eff_consistent(g, t):
			all_ok = false
	check(all_ok, "[v12/perf] 80 座塔首次有效属性全部与无缓存基准一致")
	check(g._aura_dirty == false and g._aura_cache.size() == 80, "[v12/perf] 缓存已建立：80 条目、非脏")
	# 80 塔 × 200 轮 = 16000 次 tower_effective_stats（每轮 80 座塔各查一次）
	var t0: int = Time.get_ticks_usec()
	var acc: float = 0.0
	for _round in range(200):
		for t in g.towers:
			acc += float(g.tower_effective_stats(t).damage)
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("PERF tower_effective_stats 80x200: %.2f ms（平均 %.4f ms/次）" % [elapsed_ms, elapsed_ms / 16000.0])
	check(acc > 0.0, "[v12/perf] 16000 次查询结果非零")
	check(elapsed_ms < 800.0, "[v12/perf] 80 塔 × 200 轮 tower_effective_stats 耗时 < 800ms（实测 %.2f ms）" % elapsed_ms)
	check(g._aura_dirty == false and g._aura_cache.size() == 80, "[v12/perf] 查询过程保持缓存命中未重建")


# ── 23. v14b：20 波 4 档 Boss 变体（aegis / brood / sky_lord / apex）──
func _spawn_boss_at(g, wave_num: int, hp_scale: float = 1.0) -> Dictionary:
	g.wave = wave_num
	g._wave_hp_scale = hp_scale
	g._spawn_from_queue("boss")
	return g.enemies[g.enemies.size() - 1]


func _boss_skill_events(skill: String) -> Array:
	var out: Array = []
	for ev in _events_of("boss_skill"):
		if str(ev.get("skill", "")) == skill:
			out.append(ev)
	return out


func _test_23_v14b_boss_variants() -> void:
	_test_23a_variant_mapping_and_spawn()
	_test_23b_aegis_shield_pulse()
	_test_23c_brood_summon_and_death_burst()
	_test_23d_sky_lord_flying_and_enrage()
	_test_23e_apex_full_kit()
	_test_23f_raw_boss_fallback()


func _test_23a_variant_mapping_and_spawn() -> void:
	_clear_logs()
	# W1/W6 aegis，W7/W12 brood，W13/W16 sky_lord，W17/W20 apex；无尽 W24/28/32/36 与 W40 循环
	var cases := [
		[1, "aegis"], [6, "aegis"], [7, "brood"], [12, "brood"],
		[13, "sky_lord"], [16, "sky_lord"], [17, "apex"], [20, "apex"],
		[24, "aegis"], [28, "brood"], [32, "sky_lord"], [36, "apex"], [40, "aegis"],
	]
	var map_ok := true
	for c in cases:
		var bv: Dictionary = Data.boss_variant_for_wave(int(c[0]))
		if str(bv.get("key", "")) != str(c[1]):
			map_ok = false
			check(false, "[v14b/map] W%d 期望 %s" % [int(c[0]), str(c[1])], str(bv))
	check(map_ok, "[v14b/map] boss_variant_for_wave 确定性映射：W6 aegis / W12 brood / W16 sky_lord / W20 apex，无尽 W24/28/32/36/40 循环")
	check(str(Data.boss_variant_def("aegis").get("name", "")) == "重盾超级细菌" and str(Data.boss_variant_def("nope").get("key", "")) == "", "[v14b/map] boss_variant_def 名称与未知 key 返回 {}")

	# 非 Boss 敌人不带变体
	var gn = _new_game(0, true)
	_start_clean_wave(gn)
	gn._spawn_from_queue("virus")
	var vn: Dictionary = gn.enemies[gn.enemies.size() - 1]
	check(str(vn.get("boss_variant", "x")) == "" and vn.get("shield_pulsed", true) == false, "[v14b/spawn] 普通敌人 boss_variant=\"\"、shield_pulsed=false")
	check(gn._boss_variant_of(vn).is_empty(), "[v14b/spawn] 普通敌人 _boss_variant_of 返回 {}（O(1) 跳过）")

	# W6 aegis：HP×1.00 / 移速×1.00 / 护盾×1.15
	var g6 = _new_game(0, true)
	_start_clean_wave(g6)
	_clear_logs()
	var b6 = _spawn_boss_at(g6, 6)
	var exp_speed6: float = 27.0 * (1.0 + 0.012 * 5.0) * 1.0
	check(str(b6.boss_variant) == "aegis" and approx(b6.hp, 950.0) and approx(b6.max_hp, 950.0), "[v14b/spawn] W6 aegis hp=950（×1.00）")
	check(approx(b6.shield, 150.0 * 1.15) and approx(b6.shield_max, 150.0 * 1.15), "[v14b/spawn] W6 aegis shield=shield_max=150*1.15=172.5", "shield=%f" % b6.shield)
	check(approx(b6.speed, exp_speed6), "[v14b/spawn] W6 aegis 移速 = 27*(1+0.012*5)*1.00", "speed=%f" % b6.speed)
	check(b6.shield_pulsed == false, "[v14b/spawn] 新 Boss shield_pulsed=false")
	var sp6: Dictionary = _events_of("boss_spawn")[0]
	check(sp6.pos == Data.cell_center(Vector2i(0, 5)) and sp6.id == b6.id and str(sp6.variant) == "aegis" and str(sp6.name) == "重盾超级细菌", "[v14b/spawn] boss_spawn payload 带 variant=aegis / name=重盾超级细菌")

	# W16 sky_lord：HP×1.05 / 移速×1.15 / 护盾×1.05
	var g16 = _new_game(0, true)
	_start_clean_wave(g16)
	_clear_logs()
	var b16 = _spawn_boss_at(g16, 16)
	check(str(b16.boss_variant) == "sky_lord" and approx(b16.hp, 950.0 * 1.05) and approx(b16.max_hp, 950.0 * 1.05), "[v14b/spawn] W16 sky_lord hp=max_hp=950*1.05=997.5")
	check(approx(b16.shield, 150.0 * 1.05) and approx(b16.speed, 27.0 * (1.0 + 0.012 * 15.0) * 1.15), "[v14b/spawn] W16 sky_lord 护盾×1.05=157.5 / 移速×1.15", "shield=%f speed=%f" % [b16.shield, b16.speed])
	var sp16: Dictionary = _events_of("boss_spawn")[0]
	check(str(sp16.variant) == "sky_lord" and str(sp16.name) == "空袭噬菌王", "[v14b/spawn] W16 boss_spawn variant/name 正确")

	# W20 apex：HP×1.15 / 护盾×1.35 / 移速×1.05
	var g20 = _new_game(0, true)
	_start_clean_wave(g20)
	_clear_logs()
	var b20 = _spawn_boss_at(g20, 20)
	check(str(b20.boss_variant) == "apex" and approx(b20.hp, 950.0 * 1.15) and approx(b20.max_hp, 950.0 * 1.15), "[v14b/spawn] W20 apex hp=max_hp=950*1.15=1092.5")
	check(approx(b20.shield, 150.0 * 1.35) and approx(b20.shield_max, 150.0 * 1.35), "[v14b/spawn] W20 apex shield=shield_max=150*1.35=202.5", "shield=%f" % b20.shield)
	check(approx(b20.speed, 27.0 * (1.0 + 0.012 * 19.0) * 1.05), "[v14b/spawn] W20 apex 移速 = 27*(1+0.012*19)*1.05", "speed=%f" % b20.speed)
	var sp20: Dictionary = _events_of("boss_spawn")[0]
	check(str(sp20.variant) == "apex" and str(sp20.name) == "终极耐药体", "[v14b/spawn] W20 boss_spawn variant/name 正确")

	# 无尽波次：先乘变体倍率，再乘 ENDLESS_SHIELD_GROWTH
	var g24 = _new_game(0, true)
	_start_clean_wave(g24)
	var b24 = _spawn_boss_at(g24, 24)
	check(str(b24.boss_variant) == "aegis" and approx(b24.shield, 150.0 * 1.15 * pow(Data.ENDLESS_SHIELD_GROWTH, 4.0), 0.001) and approx(b24.shield_max, 150.0 * 1.15 * pow(Data.ENDLESS_SHIELD_GROWTH, 4.0), 0.001), "[v14b/spawn] 无尽 W24 aegis：护盾 = 150*1.15*1.10^4（变体倍率先乘、再无尽成长）", "shield=%f" % b24.shield)
	check(approx(b24.hp, 950.0 * 1.0), "[v14b/spawn] 无尽 W24 aegis hp=950*1.00")
	var g28 = _new_game(0, true)
	_start_clean_wave(g28)
	var b28 = _spawn_boss_at(g28, 28)
	check(str(b28.boss_variant) == "brood" and approx(b28.hp, 950.0 * 1.05) and approx(b28.shield, 150.0 * 0.90 * pow(Data.ENDLESS_SHIELD_GROWTH, 8.0), 0.001), "[v14b/spawn] 无尽 W28 brood：hp=950*1.05 / 护盾=150*0.90*1.10^8", "shield=%f" % b28.shield)


func _test_23b_aegis_shield_pulse() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	_start_clean_wave(g)
	var boss = _spawn_boss_at(g, 6)
	boss.summoned = 2  # 隔离召唤事件，只验证护盾脉冲
	boss.shield = 0.0
	boss.hp = boss.max_hp * 0.52
	_clear_logs()
	g._damage(boss, boss.max_hp * 0.01, null, true)  # 51% 血：未到 50%
	check(not bool(boss.shield_pulsed) and _boss_skill_events("shield_pulse").is_empty() and approx(boss.shield, 0.0), "[v14b/aegis] 51% 血未触发护盾脉冲")
	_clear_logs()
	g._damage(boss, boss.max_hp * 0.02, null, true)  # 49% 血：跨过 50%
	var exp_add: float = boss.shield_max * 0.55
	check(bool(boss.shield_pulsed) and approx(boss.shield, exp_add, 0.001) and approx(exp_add, 172.5 * 0.55, 0.001), "[v14b/aegis] 49% 血触发一次护盾脉冲：恢复 172.5*0.55=94.875 护盾", "shield=%f" % boss.shield)
	var pevs: Array = _boss_skill_events("shield_pulse")
	check(pevs.size() == 1 and approx(float(pevs[0].amount), exp_add, 0.001) and str(pevs[0].variant) == "aegis" and pevs[0].pos == boss.pos, "[v14b/aegis] boss_skill{skill:shield_pulse, amount:94.875, variant:aegis, pos}")
	check(_has_sfx("boss_skill"), "[v14b/aegis] 护盾脉冲发 boss_skill 音效")
	# 不重复触发：再次受伤只扣现有护盾，不再补盾
	_clear_logs()
	var sh_before: float = boss.shield
	var hp_before: float = boss.hp
	g._damage(boss, 10.0, null, true)
	check(_boss_skill_events("shield_pulse").is_empty() and approx(boss.shield, sh_before - 10.0) and approx(boss.hp, hp_before), "[v14b/aegis] 护盾脉冲只触发一次（再次受伤仅扣盾 10，不重复补盾）", "shield=%f" % boss.shield)
	# 补盾不超过 shield_max
	boss.shield_pulsed = false
	boss.shield = boss.shield_max * 0.9
	boss.hp = boss.max_hp * 0.49
	_clear_logs()
	g._damage(boss, 1.0, null, true)  # 已有 90% 盾 + 脉冲 55% → 封顶 100%
	check(bool(boss.shield_pulsed) and approx(boss.shield, boss.shield_max), "[v14b/aegis] 脉冲补盾封顶 shield_max（90% + 55% → 100%）", "shield=%f" % boss.shield)
	# 死亡时不触发
	var gd = _new_game(0, true)
	_start_clean_wave(gd)
	var bd = _spawn_boss_at(gd, 6)
	bd.summoned = 2
	bd.shield = 0.0
	bd.hp = 10.0
	_clear_logs()
	gd._damage(bd, 1000.0, null, false)
	check(gd._find_enemy(bd) < 0 and not bool(bd.shield_pulsed) and _boss_skill_events("shield_pulse").is_empty(), "[v14b/aegis] 死亡时不触发护盾脉冲")


func _test_23c_brood_summon_and_death_burst() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	_start_clean_wave(g)
	var boss = _spawn_boss_at(g, 12)
	check(str(boss.boss_variant) == "brood" and approx(boss.hp, 950.0 * 1.05) and approx(boss.shield, 150.0 * 0.90) and approx(boss.speed, 27.0 * (1.0 + 0.012 * 11.0) * 0.96), "[v14b/brood] W12 生成：HP×1.05 / 护盾×0.90 / 移速×0.96", "hp=%f shield=%f speed=%f" % [boss.hp, boss.shield, boss.speed])
	boss.shield = 0.0
	boss.hp = boss.max_hp * 0.67
	_clear_logs()
	g._damage(boss, boss.max_hp * 0.02, null, true)  # 65% 血：跨过 66%
	check(int(boss.summoned) == 1 and g.enemies.size() == 3, "[v14b/brood] 65% 血触发召唤（Boss + 2 子体）", "summoned=%d n=%d" % [int(boss.summoned), g.enemies.size()])
	var ch1: Dictionary = g.enemies[1]
	var ch2: Dictionary = g.enemies[2]
	check(str(ch1.kind) == "splitter" and str(ch2.kind) == "splitter", "[v14b/brood] 66% 召唤 2 只 splitter（增殖母体专属召唤表）")
	var sevs: Array = _boss_skill_events("summon")
	check(sevs.size() == 1 and str(sevs[0].kind) == "splitter" and str(sevs[0].variant) == "brood" and sevs[0].pos == boss.pos, "[v14b/brood] boss_skill{skill:summon, kind:splitter, variant:brood, pos}")
	check(str(ch1.boss_variant) == "" and ch1.shield_pulsed == false, "[v14b/brood] 召唤子体 boss_variant=\"\"、shield_pulsed=false")
	# 击杀 Boss：死亡触发 death_burst 爆出 4 只 spore + 击杀事件带 variant
	boss.hp = 10.0
	_clear_logs()
	g._damage(boss, 100000.0, null, false)
	check(g._find_enemy(boss) < 0, "[v14b/brood] Boss 被击杀并移除")
	var db_children: Array = []
	for e in g.enemies:
		if str(e.kind) == "spore":
			db_children.append(e)
	check(db_children.size() == 4 and str(db_children[0].kind) == "spore" and str(db_children[3].kind) == "spore", "[v14b/brood] 亡语裂解：爆出 4 只 spore", "n=%d" % db_children.size())
	check(g.enemies.size() == 6, "[v14b/brood] 场上剩余 2 只召唤 splitter + 4 只亡语 spore", "enemies=%d" % g.enemies.size())
	var dbevs: Array = _boss_skill_events("death_burst")
	check(dbevs.size() == 1 and str(dbevs[0].kind) == "spore" and str(dbevs[0].variant) == "brood" and dbevs[0].pos == boss.pos, "[v14b/brood] boss_skill{skill:death_burst, kind:spore, variant:brood, pos}")
	var kevs: Array = _events_of("kill")
	check(kevs.size() == 1 and str(kevs[0].kind) == "boss" and str(kevs[0].get("variant", "")) == "brood", "[v14b/brood] kill 事件保留原字段并带 variant=brood")
	check(_has_sfx("boss_kill") and _has_sfx("boss_skill"), "[v14b/brood] 击杀发 boss_kill 音效 + 亡语发 boss_skill 音效")
	check(db_children[0].has("boss_variant") and str(db_children[0].boss_variant) == "" and db_children[0].shield_pulsed == false, "[v14b/brood] 亡语子体不带变体（boss_variant=\"\"、shield_pulsed=false）")
	# 33% 阈值：spore ×5（同时设置 summoned=1 隔离第一档）
	var g2 = _new_game(0, true)
	_start_clean_wave(g2)
	var boss2 = _spawn_boss_at(g2, 12)
	boss2.summoned = 1
	boss2.shield = 0.0
	boss2.hp = boss2.max_hp * 0.34
	_clear_logs()
	g2._damage(boss2, boss2.max_hp * 0.02, null, true)  # 32% 血
	check(int(boss2.summoned) == 2 and g2.enemies.size() == 6, "[v14b/brood] 32% 血触发第二档召唤：spore ×5", "n=%d" % g2.enemies.size())
	var spore_n := 0
	for e in g2.enemies:
		if str(e.kind) == "spore":
			spore_n += 1
	check(spore_n == 5, "[v14b/brood] 33% 阈值召唤 5 只 spore", "spore=%d" % spore_n)


func _test_23d_sky_lord_flying_and_enrage() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	_start_clean_wave(g)
	var boss = _spawn_boss_at(g, 16)
	boss.shield = 0.0
	boss.hp = boss.max_hp * 0.67
	_clear_logs()
	g._damage(boss, boss.max_hp * 0.02, null, true)  # 65% 血
	var kids: Array = g.enemies.slice(1)
	check(int(boss.summoned) == 1 and kids.size() == 2 and str(kids[0].kind) == "phage" and str(kids[1].kind) == "phage", "[v14b/sky_lord] 66% 召唤飞行 phage ×2", "n=%d" % kids.size())
	var sevs: Array = _boss_skill_events("summon")
	check(sevs.size() == 1 and str(sevs[0].kind) == "phage" and str(sevs[0].variant) == "sky_lord", "[v14b/sky_lord] summon 事件 kind=phage / variant=sky_lord")
	var exit_pos: Vector2 = Data.cell_center(g.map.exit)
	var fly_ok := true
	for k in kids:
		if not g._is_flying(str(k.kind)):
			fly_ok = false
		if k.cell != boss.cell or k.target_cell != k.cell:
			fly_ok = false
		if not approx(float(k.remaining), k.pos.distance_to(exit_pos) / Data.GRID, 0.001):
			fly_ok = false
	check(fly_ok, "[v14b/sky_lord] 飞行子体参数正确：cell=target_cell=父格、remaining=直线距离/GRID、_is_flying=true")
	# 飞行逻辑：直线飞向出口（不受地面流场/格子限制），remaining 按新位置更新
	var ph: Dictionary = kids[0]
	ph.speed = 100.0
	ph.slow_timer = 0.0
	var dist_before: float = ph.pos.distance_to(exit_pos)
	g.update(0.05)
	var dist_after: float = ph.pos.distance_to(exit_pos)
	check(approx(dist_before - dist_after, 100.0 * 0.05, 0.01), "[v14b/sky_lord] 召唤 phage 按飞行逻辑直线逼近出口：0.05s 前进 5px", "delta=%f" % (dist_before - dist_after))
	check(approx(float(ph.remaining), dist_after / Data.GRID, 0.001) and ph.target_cell == ph.cell, "[v14b/sky_lord] 飞行移动后 remaining 按到出口直线距离更新、target_cell 跟随所在格")

	# 35% 提前狂暴 + 移速 ×1.55
	var ge = _new_game(0, true)
	_start_clean_wave(ge)
	var be = _spawn_boss_at(ge, 16)
	be.summoned = 2
	be.shield = 0.0
	be.hp = be.max_hp * 0.36
	_clear_logs()
	var prev_p: float = be.progress
	ge.update(0.05)
	check(not be.enraged and _boss_skill_events("enrage").is_empty() and approx(be.progress - prev_p, 27.0 * (1.0 + 0.012 * 15.0) * 1.15 * 0.05, 0.001), "[v14b/sky_lord] 36% 血（>35%）不狂暴，按变体基础速度移动", "delta=%f" % (be.progress - prev_p))
	be.hp = be.max_hp * 0.34
	_clear_logs()
	prev_p = be.progress
	ge.update(0.05)
	check(be.enraged and _has_sfx("boss_skill"), "[v14b/sky_lord] 34% 血（<=35%）提前进入狂暴并发 boss_skill")
	var eevs: Array = _boss_skill_events("enrage")
	check(eevs.size() == 1 and str(eevs[0].variant) == "sky_lord" and not eevs[0].has("kind"), "[v14b/sky_lord] enrage 事件带 variant=sky_lord、不带 kind")
	check(approx(be.progress - prev_p, 27.0 * (1.0 + 0.012 * 15.0) * 1.15 * 1.55 * 0.05, 0.001), "[v14b/sky_lord] 狂暴速度 = 基础(27*1.18*1.15) × 1.55", "delta=%f" % (be.progress - prev_p))


func _test_23e_apex_full_kit() -> void:
	# 召唤两档：66% shield×2 / 33% phage×2
	_clear_logs()
	var gs = _new_game(0, true)
	_start_clean_wave(gs)
	var bs = _spawn_boss_at(gs, 20)
	bs.shield = 0.0
	bs.hp = bs.max_hp * 0.67
	_clear_logs()
	gs._damage(bs, bs.max_hp * 0.02, null, true)  # 65%
	var k1: Array = gs.enemies.slice(1)
	check(int(bs.summoned) == 1 and k1.size() == 2 and str(k1[0].kind) == "shield" and str(k1[1].kind) == "shield", "[v14b/apex] 66% 召唤 shield ×2", "n=%d" % k1.size())
	check(approx(k1[0].shield, 80.0) and str(k1[0].boss_variant) == "", "[v14b/apex] 召唤盾兵护盾 80（第 20 波不乘无尽成长）、无变体 key")
	var sevs: Array = _boss_skill_events("summon")
	check(sevs.size() == 1 and str(sevs[0].kind) == "shield" and str(sevs[0].variant) == "apex", "[v14b/apex] 第一档 summon 事件 kind=shield / variant=apex")
	bs.shield_pulsed = true  # 隔离护盾脉冲，只验证第二档召唤
	bs.hp = bs.max_hp * 0.34
	var before_n: int = gs.enemies.size()
	_clear_logs()
	gs._damage(bs, bs.max_hp * 0.02, null, true)  # 32%
	var k2: Array = gs.enemies.slice(before_n)
	check(int(bs.summoned) == 2 and k2.size() == 2 and str(k2[0].kind) == "phage" and str(k2[1].kind) == "phage", "[v14b/apex] 33% 召唤 phage ×2（飞行）", "n=%d" % k2.size())
	sevs = _boss_skill_events("summon")
	check(sevs.size() == 1 and str(sevs[0].kind) == "phage" and str(sevs[0].variant) == "apex", "[v14b/apex] 第二档 summon 事件 kind=phage / variant=apex")
	check(gs._is_flying(str(k2[0].kind)) and k2[0].target_cell == k2[0].cell and approx(float(k2[0].remaining), k2[0].pos.distance_to(Data.cell_center(gs.map.exit)) / Data.GRID, 0.001), "[v14b/apex] 33% 召唤的 phage 飞行参数正确")

	# 50% 护盾脉冲（ratio 0.50）+ 不重复
	var gp = _new_game(0, true)
	_start_clean_wave(gp)
	var bp = _spawn_boss_at(gp, 20)
	bp.summoned = 2
	bp.shield = 0.0
	bp.hp = bp.max_hp * 0.51
	_clear_logs()
	gp._damage(bp, bp.max_hp * 0.02, null, true)  # 49%
	var exp_add: float = bp.shield_max * 0.50
	check(bool(bp.shield_pulsed) and approx(bp.shield, exp_add, 0.001) and approx(exp_add, 202.5 * 0.50, 0.001), "[v14b/apex] 50% 血触发护盾脉冲：恢复 202.5*0.50=101.25 护盾", "shield=%f" % bp.shield)
	var pevs: Array = _boss_skill_events("shield_pulse")
	check(pevs.size() == 1 and approx(float(pevs[0].amount), exp_add, 0.001) and str(pevs[0].variant) == "apex", "[v14b/apex] boss_skill{skill:shield_pulse, amount:101.25, variant:apex}")
	_clear_logs()
	gp._damage(bp, 10.0, null, true)
	check(_boss_skill_events("shield_pulse").is_empty() and approx(bp.shield, exp_add - 10.0, 0.001), "[v14b/apex] 护盾脉冲只触发一次")

	# 35% 狂暴 ×1.60
	var ge = _new_game(0, true)
	_start_clean_wave(ge)
	var be = _spawn_boss_at(ge, 20)
	be.summoned = 2
	be.shield = 0.0
	be.shield_pulsed = true
	be.hp = be.max_hp * 0.36
	_clear_logs()
	var prev_p: float = be.progress
	ge.update(0.05)
	check(not be.enraged and _boss_skill_events("enrage").is_empty() and approx(be.progress - prev_p, 27.0 * (1.0 + 0.012 * 19.0) * 1.05 * 0.05, 0.001), "[v14b/apex] 36% 血（>35%）不狂暴", "delta=%f" % (be.progress - prev_p))
	be.hp = be.max_hp * 0.34
	_clear_logs()
	prev_p = be.progress
	ge.update(0.05)
	var eevs: Array = _boss_skill_events("enrage")
	check(be.enraged and eevs.size() == 1 and str(eevs[0].variant) == "apex" and not eevs[0].has("kind"), "[v14b/apex] 34% 血（<=35%）狂暴，enrage 事件带 variant=apex、不带 kind")
	check(approx(be.progress - prev_p, 27.0 * (1.0 + 0.012 * 19.0) * 1.05 * 1.60 * 0.05, 0.001), "[v14b/apex] 狂暴速度 = 基础(27*1.228*1.05) × 1.60", "delta=%f" % (be.progress - prev_p))


func _test_23f_raw_boss_fallback() -> void:
	# 手写 Boss 字典（不含 boss_variant / shield_pulsed）：全部技能回退 Data.ENEMIES["boss"] 默认逻辑
	_clear_logs()
	var g = _new_game(0, true)
	_start_clean_wave(g)
	var rb = _make_enemy(g, "boss", Vector2i(5, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 150.0, "remaining": 10.0})
	check(not rb.has("boss_variant") and not rb.has("shield_pulsed"), "[v14b/compat] 手写 Boss 字典不含 boss_variant/shield_pulsed 键")
	check(g._boss_variant_of(rb).is_empty(), "[v14b/compat] 无变体 Boss _boss_variant_of 返回 {}，走默认逻辑")
	_clear_logs()
	g._damage(rb, 650.0, null, true)  # 650 伤害：盾吸 150，扣血 500 → hp 450 (47.4%)
	check(approx(rb.shield, 0.0) and approx(rb.hp, 450.0), "[v14b/compat] 准备：护盾吸收 150、扣血 500 → hp 450", "shield=%f hp=%f" % [rb.shield, rb.hp])
	var sevs: Array = _boss_skill_events("summon")
	check(sevs.size() == 1 and str(sevs[0].kind) == "bacteria" and str(sevs[0].variant) == "" and int(rb.summoned) == 1, "[v14b/compat] 默认召唤：66% 阈值召唤 bacteria ×2（事件 variant 为空串）")
	check(_boss_skill_events("shield_pulse").is_empty() and not rb.has("shield_pulsed"), "[v14b/compat] 无变体 Boss 不触发护盾脉冲、不写入 shield_pulsed")
	# 击杀：无 death_burst，kill 事件 variant 为空串
	rb.hp = 10.0
	_clear_logs()
	g._damage(rb, 1000.0, null, true)
	var kevs: Array = _events_of("kill")
	check(g._find_enemy(rb) < 0 and kevs.size() == 1 and str(kevs[0].get("variant", "x")) == "" and _boss_skill_events("death_burst").is_empty(), "[v14b/compat] 无变体 Boss 击杀：无亡语裂解，kill.variant 为空串")
	check(not _has_sfx("boss_skill"), "[v14b/compat] 无变体 Boss 击杀不额外发 boss_skill 音效")


# ── 24. v15b：未开火新塔原价撤回 + 主 Boss 顶部血条数据 ──
func _test_24_v15b_fresh_towers_and_boss_bar() -> void:
	_test_24a_fresh_sell_and_upgrade()
	_test_24b_fresh_fire_wave_and_undo()
	_test_24c_primary_boss()


func _test_24a_fresh_sell_and_upgrade() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v15b/fresh] 放 L1 白细胞")
	var t: Dictionary = g.towers[0]
	check(bool(t.get("fresh", false)) == true, "[v15b/fresh] 新放 L1 塔 fresh=true")
	check(g.tower_sell_value(t) == 50 and int(Data.TOWERS["neutrophil"].cost) == 50, "[v15b/fresh] 未开火 L1 售价 = 100% 原价 50")
	var gold_before: int = g.gold
	check(g.sell_tower(t), "[v15b/fresh] 原价撤回成功")
	check(g.gold == gold_before + 50, "[v15b/fresh] 金币 +50（非 33）", "gold=%d" % g.gold)
	var sev: Dictionary = _events_of("sell")[0]
	check(sev.refund == 50 and sev.full_refund == true and sev.pos == Data.cell_center(Vector2i(5, 4)) and sev.type == "neutrophil", "[v15b/fresh] sell 事件 refund=50 / full_refund=true", str(sev))
	# 升级到 L2 后 lose fresh：回归常规 65%
	var g2 = _new_game(0, true)
	g2.gold = 1000
	check(g2.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v15b/fresh] 准备升级塔")
	var t2: Dictionary = g2.towers[0]
	var cost1: int = int(Data.tower_branch("neutrophil", "burst").upgrade_cost[0])
	check(g2.upgrade_tower(t2, "burst") and t2.level == 2, "[v15b/fresh] 升级到 L2")
	check(bool(t2.get("fresh", true)) == false, "[v15b/fresh] 升级 L2 后 fresh=false")
	var spent2: int = int(t2.spent)
	var expect2: int = int(round(float(spent2) * Data.SELL_REFUND_RATIO))
	check(g2.tower_sell_value(t2) == expect2 and expect2 < spent2, "[v15b/fresh] 升级后售价回归 65%%：round(%d*0.65)=%d" % [spent2, expect2], "val=%d spent=%d" % [g2.tower_sell_value(t2), spent2])
	_clear_logs()
	var gold2: int = g2.gold
	check(g2.sell_tower(t2), "[v15b/fresh] 卖出升级塔")
	check(g2.gold == gold2 + expect2 and _events_of("sell")[0].full_refund == false, "[v15b/fresh] 升级塔出售 full_refund=false 返还 %d" % expect2)


func _test_24b_fresh_fire_wave_and_undo() -> void:
	# 战斗中刚放的 L1 塔：开火前 fresh=true，开火后立刻失效
	_clear_logs()
	var gf = _new_game(0, true)
	gf.gold = 1000
	_start_clean_wave(gf)
	check(gf.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v15b/fresh] 战斗中放白细胞")
	var tf: Dictionary = gf.towers[0]
	check(bool(tf.get("fresh", false)) == true, "[v15b/fresh] 战斗中刚放未开火 fresh=true")
	_make_enemy(gf, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	gf.update(0.001)
	check(_count_events("shot") == 1, "[v15b/fresh] 塔开火一次")
	check(bool(tf.get("fresh", true)) == false, "[v15b/fresh] 开火后立即 fresh=false")
	check(gf.tower_sell_value(tf) == int(round(50.0 * Data.SELL_REFUND_RATIO)), "[v15b/fresh] 开火后售价回归 65%=33", "val=%d" % gf.tower_sell_value(tf))

	# 准备期放的塔：call_next_wave 开波后全部失效（含光环塔）
	var gw = _new_game(0, true)
	gw.gold = 1000
	check(gw.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v15b/fresh] 准备期放白细胞")
	check(gw.try_place_tower(Data.cell_center(Vector2i(5, 6)), "dendritic"), "[v15b/fresh] 准备期放树突细胞")
	check(gw.try_place_tower(Data.cell_center(Vector2i(7, 4)), "killer_t"), "[v15b/fresh] 准备期放杀伤T")
	var t_n: Dictionary = gw.towers[0]
	var t_a: Dictionary = gw.towers[1]
	var t_k: Dictionary = gw.towers[2]
	check(bool(t_n.get("fresh", false)) and bool(t_a.get("fresh", false)) and bool(t_k.get("fresh", false)), "[v15b/fresh] 准备期三塔均 fresh=true")
	gw.ready_timer = 0.0
	_clear_logs()
	check(gw.call_next_wave(), "[v15b/fresh] 开第 1 波")
	check(not bool(t_n.get("fresh", true)) and not bool(t_a.get("fresh", true)) and not bool(t_k.get("fresh", true)), "[v15b/fresh] call_next_wave 后全场塔 fresh=false（含光环塔）")
	check(gw.tower_sell_value(t_n) == int(round(50.0 * Data.SELL_REFUND_RATIO)) and gw.tower_sell_value(t_a) == int(round(100.0 * Data.SELL_REFUND_RATIO)), "[v15b/fresh] 开波后售价回归 65%（33 / 65）", "%d / %d" % [gw.tower_sell_value(t_n), gw.tower_sell_value(t_a)])

	# undo_last_fresh_tower：从末尾向前连续撤回
	var gu = _new_game(0, true)
	gu.gold = 10000
	var g0: int = gu.gold
	var c_n: int = int(Data.TOWERS["neutrophil"].cost)
	var c_m: int = int(Data.TOWERS["macrophage"].cost)
	var c_k: int = int(Data.TOWERS["nk"].cost)
	check(gu.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v15b/undo] 放塔 n")
	check(gu.try_place_tower(Data.cell_center(Vector2i(6, 4)), "macrophage"), "[v15b/undo] 放塔 m")
	check(gu.try_place_tower(Data.cell_center(Vector2i(7, 4)), "nk"), "[v15b/undo] 放塔 k")
	var u_n: Dictionary = gu.towers[0]
	var u_m: Dictionary = gu.towers[1]
	var u_k: Dictionary = gu.towers[2]
	var n_id: int = int(u_n.id)
	var m_id: int = int(u_m.id)
	var k_id: int = int(u_k.id)
	_clear_logs()
	var r1: Dictionary = gu.undo_last_fresh_tower()
	check(not r1.is_empty() and int(r1.get("id", -1)) == k_id and str(r1.get("type", "")) == "nk" and gu.towers.size() == 2 and not gu.towers.has(u_k), "[v15b/undo] 撤回最近新塔 nk（从末尾向前）", str(r1))
	check(gu.gold == g0 - c_n - c_m, "[v15b/undo] 撤回 nk 原价返还 %d" % c_k, "gold=%d" % gu.gold)
	check(_count_events("sell") == 1 and int(_events_of("sell")[0].refund) == c_k and _events_of("sell")[0].full_refund == true, "[v15b/undo] 撤回发 sell 事件 refund=%d / full_refund=true" % c_k)
	var r2: Dictionary = gu.undo_last_fresh_tower()
	check(not r2.is_empty() and int(r2.get("id", -1)) == m_id and gu.towers.size() == 1 and is_same(gu.towers[0], u_n), "[v15b/undo] 再撤回 macrophage")
	var r3: Dictionary = gu.undo_last_fresh_tower()
	check(not r3.is_empty() and int(r3.get("id", -1)) == n_id and gu.towers.is_empty() and gu.gold == g0, "[v15b/undo] 连续撤回三塔金币完全回本", "gold=%d/%d" % [gu.gold, g0])
	_clear_logs()
	var r4: Dictionary = gu.undo_last_fresh_tower()
	check(r4.is_empty() and gu.towers.is_empty() and gu.gold == g0 and _count_events("sell") == 0, "[v15b/undo] 无 fresh 塔时安全返回 {} 且不发事件")

	# 跳过已升级（非 fresh）的末尾塔，撤回更早的 fresh 塔
	var gu2 = _new_game(0, true)
	gu2.gold = 10000
	gu2.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	gu2.try_place_tower(Data.cell_center(Vector2i(6, 4)), "killer_t")
	var f1: Dictionary = gu2.towers[0]
	var f2: Dictionary = gu2.towers[1]
	var f2_id: int = int(f2.id)
	var branch_k: String = str(Data.TOWERS["killer_t"].branches[0].key)
	check(gu2.upgrade_tower(f2, branch_k) and not bool(f2.get("fresh", true)), "[v15b/undo] 末尾杀伤T 升级后 fresh=false")
	var rr: Dictionary = gu2.undo_last_fresh_tower()
	check(not rr.is_empty() and int(rr.get("id", -1)) == int(f1.id) and gu2.towers.size() == 1 and is_same(gu2.towers[0], f2) and int(gu2.towers[0].id) == f2_id, "[v15b/undo] 跳过末尾已升级塔，撤回更早的 fresh 白细胞")
	check(gu2.undo_last_fresh_tower().is_empty(), "[v15b/undo] 剩余仅非 fresh 塔时返回 {}")


func _test_24c_primary_boss() -> void:
	_clear_logs()
	var gn = _new_game(0, true)
	check(gn.get_primary_boss().is_empty(), "[v15b/bossbar] 无 Boss 返回 {}")
	_make_enemy(gn, "virus", Vector2i(5, 5), {"hp": 50.0})
	check(gn.get_primary_boss().is_empty(), "[v15b/bossbar] 仅普通敌人返回 {}")
	_make_enemy(gn, "boss", Vector2i(5, 3), {"hp": 0.0, "max_hp": 950.0})
	check(gn.get_primary_boss().is_empty(), "[v15b/bossbar] hp<=0 的 Boss 不计入、返回 {}")

	# 单 Boss：W6 aegis
	var g1 = _new_game(0, true)
	_start_clean_wave(g1)
	var b6 = _spawn_boss_at(g1, 6)
	var p6: Dictionary = g1.get_primary_boss()
	check(not p6.is_empty() and int(p6.id) == int(b6.id) and int(p6.count) == 1 and str(p6.variant) == "aegis" and str(p6.name) == "重盾超级细菌", "[v15b/bossbar] 单 Boss aegis：id/count=1/variant/name", str(p6))
	check(approx(float(p6.hp), 950.0) and approx(float(p6.max_hp), 950.0) and approx(float(p6.shield), 172.5) and approx(float(p6.max_shield), 172.5), "[v15b/bossbar] aegis hp/max_hp/shield/max_shield=172.5")
	var th6: Array = p6.summon_thresholds
	check(th6.size() == 2 and approx(float(th6[0]), 0.66) and approx(float(th6[1]), 0.33), "[v15b/bossbar] aegis 召唤阈值 [0.66, 0.33]", str(th6))
	check(approx(float(p6.enrage_threshold), 0.30) and p6.enraged == false, "[v15b/bossbar] aegis 狂暴阈值 0.30 / enraged=false")
	check(p6.color == Data.BOSS_VARIANTS["aegis"].color and p6.accent == Data.BOSS_VARIANTS["aegis"].accent, "[v15b/bossbar] aegis color/accent 取变体定义")

	# 单 Boss：W20 apex
	var g20 = _new_game(0, true)
	_start_clean_wave(g20)
	_spawn_boss_at(g20, 20)
	var p20: Dictionary = g20.get_primary_boss()
	check(str(p20.variant) == "apex" and str(p20.name) == "终极耐药体" and approx(float(p20.shield), 202.5) and approx(float(p20.max_shield), 202.5) and approx(float(p20.enrage_threshold), 0.35) and (p20.summon_thresholds as Array).size() == 2, "[v15b/bossbar] apex：name/shield 202.5/狂暴阈值 0.35/2 档召唤阈值", str(p20))
	check(p20.color == Data.BOSS_VARIANTS["apex"].color and p20.accent == Data.BOSS_VARIANTS["apex"].accent, "[v15b/bossbar] apex color/accent 取变体定义")

	# 双 Boss：W12 brood ×2，按剩余路程/进度/id 选最靠前者
	var g2 = _new_game(0, true)
	_start_clean_wave(g2)
	var b1 = _spawn_boss_at(g2, 12)
	var b2 = _spawn_boss_at(g2, 12)
	check(str(b1.boss_variant) == "brood" and str(b2.boss_variant) == "brood" and not is_same(b1, b2), "[v15b/bossbar] 准备：W12 双 brood Boss")
	b1.remaining = 8.0
	b1.progress = 2.0
	b2.remaining = 6.0
	b2.progress = 1.0
	var p2: Dictionary = g2.get_primary_boss()
	check(int(p2.count) == 2 and int(p2.id) == int(b2.id) and str(p2.variant) == "brood" and str(p2.name) == "增殖母体", "[v15b/bossbar] 双 Boss：count=2、选 remaining 最小者 b2", str(p2))
	check(approx(float(p2.hp), float(b2.hp)) and approx(float(p2.max_hp), float(b2.max_hp)) and approx(float(p2.shield), 135.0) and approx(float(p2.max_shield), 135.0), "[v15b/bossbar] 双 Boss：取 b2 的 hp/shield=135")
	var th2: Array = p2.summon_thresholds
	check(th2.size() == 2 and approx(float(th2[0]), 0.66) and approx(float(th2[1]), 0.33) and approx(float(p2.enrage_threshold), 0.30), "[v15b/bossbar] brood 召唤阈值 [0.66,0.33]/狂暴阈值 0.30")
	b2.remaining = 8.0
	b2.progress = 3.0
	p2 = g2.get_primary_boss()
	check(int(p2.id) == int(b2.id), "[v15b/bossbar] remaining 相同 → progress 大者 b2 优先")
	b2.progress = 2.0
	p2 = g2.get_primary_boss()
	check(int(p2.id) == int(b1.id), "[v15b/bossbar] remaining/progress 均同 → id 小者 b1 优先")
	b1.hp = 0.0
	p2 = g2.get_primary_boss()
	check(int(p2.count) == 1 and int(p2.id) == int(b2.id), "[v15b/bossbar] Boss hp=0 不计入 count=1，选中存活 b2")

	# 无变体手写 Boss：回退默认数据与阈值
	var gr = _new_game(0, true)
	_start_clean_wave(gr)
	_make_enemy(gr, "boss", Vector2i(5, 5), {"hp": 500.0, "max_hp": 950.0, "shield": 80.0, "remaining": 2.0})
	var pr: Dictionary = gr.get_primary_boss()
	var thr: Array = pr.summon_thresholds
	check(not pr.is_empty() and str(pr.variant) == "" and str(pr.name) == "超级细菌" and approx(float(pr.hp), 500.0) and approx(float(pr.max_hp), 950.0) and approx(float(pr.shield), 80.0) and approx(float(pr.max_shield), 80.0), "[v15b/bossbar] 无变体手写 Boss：variant 空 / 默认名 / hp / shield")
	check(thr.size() == 2 and approx(float(thr[0]), 0.66) and approx(float(thr[1]), 0.33) and approx(float(pr.enrage_threshold), 0.30), "[v15b/bossbar] 无变体回退默认召唤/狂暴阈值 0.66/0.33/0.30")
	check(pr.color == Data.ENEMIES["boss"].color and pr.accent == Data.ENEMIES["boss"].accent, "[v15b/bossbar] 无变体回退默认 color/accent")


# ── 25. v18：局内主动技能（低温细胞因子 / 免疫过载）+ 等长改道 path_changed ──
func _test_25_v18_skills_and_path_changed() -> void:
	_test_25a_skill_initial_and_cryo()
	_test_25b_overdrive()
	_test_25c_path_changed()


func _test_25a_skill_initial_and_cryo() -> void:
	_clear_logs()
	var g0 = _new_game(0, true)
	check(approx(float(g0.skill_cooldowns.get("cryo_pulse", -1.0)), 0.0) and approx(float(g0.skill_cooldowns.get("overdrive", -1.0)), 0.0) and approx(g0.overdrive_timer, 0.0), "[v18/skill] 初始 skill_cooldowns 全 0 / overdrive_timer=0")
	check(g0.can_cast_skill("cryo_pulse") == false and g0.cast_skill("cryo_pulse") == false, "[v18/skill] ready 状态不可放低温")
	check(g0.can_cast_skill("overdrive") == false and g0.can_cast_skill("nope") == false and g0.cast_skill("nope") == false, "[v18/skill] ready/未知 key 不可放")
	_make_enemy(g0, "virus", Vector2i(5, 5), {"hp": 100.0})
	check(g0.can_cast_skill("cryo_pulse") == false, "[v18/skill] ready 即使有怪也不可放")
	g0.skill_cooldowns["cryo_pulse"] = 10.0
	g0.update(1.0)
	check(approx(float(g0.skill_cooldowns["cryo_pulse"]), 10.0) and g0.state == "ready", "[v18/skill] ready 状态 update 不推进冷却（仍 10.0）")

	# 战斗中有怪才可放低温；暂停中不可放且冷却不推进
	var g = _new_game(0, true)
	_start_clean_wave(g)
	check(g.state == "fighting" and g.can_cast_skill("cryo_pulse") == false and g.cast_skill("cryo_pulse") == false, "[v18/cryo] fighting 无怪不可放")
	check(g.can_cast_skill("overdrive") == false, "[v18/skill] fighting 无塔不可放过载")
	var e_sh = _make_enemy(g, "virus", Vector2i(6, 5), {"hp": 200.0, "max_hp": 200.0, "shield": 200.0, "remaining": 10.0})
	var e_hp = _make_enemy(g, "virus", Vector2i(7, 5), {"hp": 200.0, "max_hp": 200.0, "remaining": 12.0})
	var e_brk = _make_enemy(g, "virus", Vector2i(8, 5), {"hp": 100.0, "max_hp": 100.0, "shield": 0.01, "remaining": 14.0})
	var e_weak = _make_enemy(g, "virus", Vector2i(9, 5), {"hp": 100.0, "max_hp": 100.0, "remaining": 16.0})
	var e_strong = _make_enemy(g, "virus", Vector2i(10, 5), {"hp": 100.0, "max_hp": 100.0, "remaining": 18.0})
	e_weak.slow_timer = 0.5
	e_weak.slow_factor = 0.20
	e_strong.slow_timer = 1.0
	e_strong.slow_factor = 0.60
	var e_boss = _make_enemy(g, "boss", Vector2i(11, 5), {"hp": 950.0, "max_hp": 950.0, "shield": 0.0, "remaining": 20.0})
	g.paused = true
	check(g.can_cast_skill("cryo_pulse") == false and g.cast_skill("cryo_pulse") == false and approx(float(g.skill_cooldowns["cryo_pulse"]), 0.0), "[v18/cryo] 暂停中不可放且不进冷却")
	g.update(1.0)
	check(approx(float(g.skill_cooldowns["cryo_pulse"]), 0.0), "[v18/skill] 暂停 update 不推进冷却")
	g.paused = false
	check(g.can_cast_skill("cryo_pulse") == true, "[v18/cryo] fighting 有怪且未暂停可放")

	_clear_logs()
	check(g.cast_skill("cryo_pulse") == true, "[v18/cryo] 释放低温细胞因子成功")
	check(approx(float(g.skill_cooldowns["cryo_pulse"]), 28.0), "[v18/cryo] 进入 28s 冷却", "cd=%f" % float(g.skill_cooldowns["cryo_pulse"]))
	# 削盾 50% + 冻伤 18：e_sh 200 盾削到 100 再被 18 冻伤吸收 → 82；e_hp 无盾 200→182
	check(approx(e_sh.shield, 82.0, 0.001) and approx(e_sh.hp, 200.0) and approx(e_sh.shield_max, 200.0), "[v18/cryo] 护盾削 50%：200→100，再吸收 18 冻伤 → 盾 82 / 血 200", "sh=%f hp=%f" % [e_sh.shield, e_sh.hp])
	check(approx(e_hp.hp, 182.0) and approx(e_hp.shield, 0.0), "[v18/cryo] 无盾敌人吃冻伤 18：hp 200→182", "hp=%f" % e_hp.hp)
	check(approx(e_brk.shield, 0.0) and approx(e_brk.hp, 82.0), "[v18/cryo] 残盾 0.01 削后 <=0.01 → 清盾并继续吃冻伤：hp 100→82", "sh=%f hp=%f" % [e_brk.shield, e_brk.hp])
	var sb_evs: Array = _events_of("shield_break")
	check(sb_evs.size() == 1 and sb_evs[0].pos == e_brk.pos, "[v18/cryo] 破盾发 shield_break 事件（仅残盾敌人 1 次）", str(sb_evs))
	# 强减速 4s / factor 0.45；已有更强/更弱减速的合并
	check(approx(e_hp.slow_timer, 4.0) and approx(e_hp.slow_factor, 0.45), "[v18/cryo] 强减速：slow_timer=4.0 / slow_factor=0.45", "t=%f f=%f" % [e_hp.slow_timer, e_hp.slow_factor])
	check(approx(e_weak.slow_timer, 4.0) and approx(e_weak.slow_factor, 0.45), "[v18/cryo] 已有较弱减速(0.20/0.5s) → 提升为 0.45 / 4.0s", "t=%f f=%f" % [e_weak.slow_timer, e_weak.slow_factor])
	check(approx(e_strong.slow_timer, 4.0) and approx(e_strong.slow_factor, 0.60), "[v18/cryo] 已有更强减速(0.60/1.0s) → 保留更强 0.60 / 延时 4.0s", "t=%f f=%f" % [e_strong.slow_timer, e_strong.slow_factor])
	check(approx(e_boss.slow_factor, 0.225) and approx(e_boss.slow_timer, 4.0) and approx(e_boss.hp, 932.0), "[v18/cryo] Boss 减速效果减半 0.225 / 4.0s，冻伤 18 → hp 932", "f=%f t=%f hp=%f" % [e_boss.slow_factor, e_boss.slow_timer, e_boss.hp])
	# 静默冻伤：无 hit 事件/音效；发 skill_cryo 音效与 skill_cast 事件
	check(_count_events("hit") == 0 and _count_sfx("hit") == 0, "[v18/cryo] 冻伤静默：不产生 hit 事件/音效")
	check(_has_sfx("skill_cryo"), "[v18/cryo] 发 skill_cryo 音效")
	var cevs: Array = _events_of("skill_cast")
	check(cevs.size() == 1 and str(cevs[0].key) == "cryo_pulse" and str(cevs[0].name) == "低温细胞因子" and int(cevs[0].hits) == 6 and approx(float(cevs[0].duration), 4.0) and cevs[0].color == Data.SKILLS["cryo_pulse"].color and cevs[0].accent == Data.SKILLS["cryo_pulse"].accent, "[v18/cryo] skill_cast 事件 payload（cryo_pulse/低温细胞因子/hits=6/duration=4/color/accent）", str(cevs))
	check(g.can_cast_skill("cryo_pulse") == false and g.cast_skill("cryo_pulse") == false, "[v18/cryo] 冷却中不可重复释放")
	var st: Dictionary = g.skill_state("cryo_pulse")
	check(str(st.key) == "cryo_pulse" and st.ready == false and approx(float(st.cd), 28.0) and approx(float(st.cooldown), 28.0) and st.active == false and approx(float(st.active_t), 0.0) and approx(float(st.duration), 4.0) and st.can_cast == false, "[v18/skill] cryo skill_state：cd=28/cooldown=28/ready=false/active=false/can_cast=false", str(st))
	# 冷却只在 fighting 且未暂停时推进
	_clear_logs()
	g.update(0.5)
	check(approx(float(g.skill_cooldowns["cryo_pulse"]), 27.5), "[v18/skill] fighting update(0.5) 推进冷却到 27.5", "cd=%f" % float(g.skill_cooldowns["cryo_pulse"]))
	g.paused = true
	g.update(1.0)
	check(approx(float(g.skill_cooldowns["cryo_pulse"]), 27.5), "[v18/skill] 暂停 update 不推进冷却")
	g.paused = false
	g.update(27.5)
	check(approx(float(g.skill_cooldowns["cryo_pulse"]), 0.0) and g.skill_state("cryo_pulse").ready == true and g.can_cast_skill("cryo_pulse") == true, "[v18/skill] 冷却走完恢复 ready 且可再次释放", "cd=%f" % float(g.skill_cooldowns["cryo_pulse"]))


func _test_25b_overdrive() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 10000
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v18/overdrive] 放白细胞")
	var t: Dictionary = g.towers[0]
	check(g.can_cast_skill("overdrive") == false and g.cast_skill("overdrive") == false, "[v18/overdrive] ready 不可放")
	_start_clean_wave(g)
	_make_enemy(g, "virus", Vector2i(23, 10), {"hp": 99999.0, "max_hp": 99999.0, "speed": 0.0, "remaining": 100.0})
	var e0: Dictionary = g.tower_effective_stats(t)
	check(approx(float(e0.damage), 11.0, 0.001) and approx(float(e0.cooldown), 0.42, 0.001) and e0.buffed == false, "[v18/overdrive] 激活前原始数值 11 / 0.42")
	check(g.can_cast_skill("overdrive") == true, "[v18/overdrive] fighting 有塔可放")
	_clear_logs()
	check(g.cast_skill("overdrive") == true, "[v18/overdrive] 释放免疫过载成功")
	check(approx(g.overdrive_timer, 5.0) and approx(float(g.skill_cooldowns["overdrive"]), 32.0), "[v18/overdrive] 持续 5s / 进入 32s 冷却")
	check(g.can_cast_skill("overdrive") == false and g.cast_skill("overdrive") == false, "[v18/overdrive] 激活期间不可重复释放")
	var exp_dmg: float = 11.0 * 1.20
	var exp_cd: float = 0.42 / 1.45
	var e1: Dictionary = g.tower_effective_stats(t)
	check(approx(float(e1.damage), exp_dmg, 0.001) and approx(float(e1.cooldown), exp_cd, 0.001), "[v18/overdrive] 激活期间 damage×1.20=13.2 / cooldown÷1.45≈0.2897", str(e1))
	var ec: Dictionary = g.tower_effective_stats_cached(t)
	check(approx(float(ec.damage), exp_dmg, 0.001) and approx(float(ec.cooldown), exp_cd, 0.001), "[v18/overdrive] tower_effective_stats_cached 同样应用加成", str(ec))
	var cevs: Array = _events_of("skill_cast")
	check(cevs.size() == 1 and str(cevs[0].key) == "overdrive" and str(cevs[0].name) == "免疫系统过载" and int(cevs[0].hits) == 1 and approx(float(cevs[0].duration), 5.0) and cevs[0].color == Data.SKILLS["overdrive"].color and cevs[0].accent == Data.SKILLS["overdrive"].accent, "[v18/overdrive] skill_cast 事件 payload（overdrive/免疫系统过载/hits=1/duration=5/color/accent）", str(cevs))
	check(_has_sfx("skill_overdrive") and not _has_sfx("skill_cryo"), "[v18/overdrive] 发 skill_overdrive 音效")
	var st: Dictionary = g.skill_state("overdrive")
	check(str(st.key) == "overdrive" and st.ready == false and approx(float(st.cd), 32.0) and approx(float(st.cooldown), 32.0) and st.active == true and approx(float(st.active_t), 5.0) and approx(float(st.duration), 5.0) and st.can_cast == false, "[v18/overdrive] skill_state：active=true/active_t=5/cd=32/cooldown=32", str(st))
	# 2s 后仍激活
	g.update(2.0)
	check(approx(g.overdrive_timer, 3.0) and approx(float(g.skill_cooldowns["overdrive"]), 30.0), "[v18/overdrive] 2s 后剩余 3s / 冷却剩 30s", "timer=%f cd=%f" % [g.overdrive_timer, g.skill_cooldowns["overdrive"]])
	check(approx(float(g.tower_effective_stats(t).damage), exp_dmg, 0.001), "[v18/overdrive] 激活中伤害保持 13.2")
	var st_mid: Dictionary = g.skill_state("overdrive")
	check(st_mid.active == true and approx(float(st_mid.active_t), 3.0) and approx(float(st_mid.cd), 30.0) and approx(float(st_mid.cooldown), 32.0), "[v18/overdrive] 激活中 skill_state active_t=3 / cd=30 / cooldown=32")
	# 暂停不推进
	g.paused = true
	g.update(1.0)
	check(approx(g.overdrive_timer, 3.0) and approx(float(g.skill_cooldowns["overdrive"]), 30.0), "[v18/overdrive] 暂停不推进过载/冷却")
	g.paused = false
	# 3s 后到期自动恢复原值
	g.update(3.0)
	check(approx(g.overdrive_timer, 0.0) and approx(float(g.skill_cooldowns["overdrive"]), 27.0), "[v18/overdrive] 5s 到期：overdrive_timer 归零 / 冷却剩 27s", "timer=%f cd=%f" % [g.overdrive_timer, g.skill_cooldowns["overdrive"]])
	var e2: Dictionary = g.tower_effective_stats(t)
	check(approx(float(e2.damage), 11.0, 0.001) and approx(float(e2.cooldown), 0.42, 0.001), "[v18/overdrive] 到期后自动恢复原始 11 / 0.42", str(e2))
	var st_end: Dictionary = g.skill_state("overdrive")
	check(st_end.active == false and approx(float(st_end.active_t), 0.0) and st_end.ready == false and st_end.can_cast == false, "[v18/overdrive] 到期后 active=false/active_t=0，冷却中不可放")
	# 重开清零
	g.restart()
	check(approx(float(g.skill_cooldowns.get("cryo_pulse", -1.0)), 0.0) and approx(float(g.skill_cooldowns.get("overdrive", -1.0)), 0.0) and approx(g.overdrive_timer, 0.0), "[v18/overdrive] restart 清零技能冷却与过载计时")
	check(g.skill_state("overdrive").ready == true and g.skill_state("cryo_pulse").ready == true, "[v18/skill] restart 后 skill_state ready=true")
	# 直接改写 overdrive_timer 也能自动失效缓存（健壮性）
	var gd = _new_game(0, true)
	gd.gold = 10000
	gd.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	var td: Dictionary = gd.towers[0]
	var bd: Dictionary = gd.tower_effective_stats(td)
	check(approx(float(bd.damage), 11.0), "[v18/overdrive] 直接改写前基准 11")
	gd.overdrive_timer = 1.0
	var ed: Dictionary = gd.tower_effective_stats(td)
	check(approx(float(ed.damage), 13.2, 0.001) and approx(float(ed.cooldown), 0.42 / 1.45, 0.001), "[v18/overdrive] 直接设置 overdrive_timer=1.0 也自动刷新缓存（×1.20 / ÷1.45）", str(ed))


func _test_25c_path_changed() -> void:
	_clear_logs()
	# Map 1（血管迷宫）等长改道：放 (1,1) 路线长度不变但路径不同
	var g = _new_game(1, true)
	g.gold = 1000
	var old_route: Array = g.route.duplicate()
	var old_len: float = g.route_length
	var p: Dictionary = g.preview_route_stats(Vector2i(1, 1), false)
	check(p.valid and absf(float(p.delta_length)) < 0.05 and p.get("path_changed", false) == true, "[v18/path] 等长改道：|delta_length|<0.05 且 path_changed=true", str(p))
	var pv: Array = g.preview_route_path(Vector2i(1, 1), false)
	check(pv != old_route and pv.size() == old_route.size(), "[v18/path] 预览路径与旧路线不同但长度一致", "size=%d/%d" % [pv.size(), old_route.size()])
	check(g.try_place_tower(Data.cell_center(Vector2i(1, 1)), "neutrophil"), "[v18/path] 等长改道格可放塔")
	check(g.route == pv and g.route != old_route and absf(g.route_length - old_len) < 0.05, "[v18/path] 实放后 route == 预览路线且长度基本不变", "len=%f/%f" % [g.route_length, old_len])

	# Map 0（培养皿）：无关空位不改道；路线上的位置真正变长
	var g0 = _new_game(0, true)
	g0.gold = 1000
	var q: Dictionary = g0.preview_route_stats(Vector2i(5, 4), false)
	check(q.valid and approx(float(q.delta_length), 0.0) and q.get("path_changed", true) == false, "[v18/path] 无关空位 (5,4)：delta_length=0 且 path_changed=false", str(q))
	check(g0.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil"), "[v18/path] 无关空位放塔")
	var qr: Dictionary = g0.preview_route_stats(Vector2i(5, 4), true)
	check(qr.valid and qr.get("path_changed", true) == false and approx(float(qr.delta_length), 0.0), "[v18/path] 拆无关塔预览 path_changed=false / delta=0", str(qr))
	var pon: Dictionary = g0.preview_route_stats(Vector2i(5, 5), false)
	check(pon.valid and float(pon.delta_length) > 0.05 and pon.get("path_changed", false) == true, "[v18/path] 路线上的 (5,5)：delta_length>0 且 path_changed=true", str(pon))
	var pinv: Dictionary = g0.preview_route_stats(Vector2i(-1, 0), false)
	check(not pinv.valid and pinv.has("path_changed") and pinv.path_changed == false, "[v18/path] 无效格返回 zero 也带 path_changed=false")
	var pdead: Dictionary = g0.preview_route_stats(Vector2i(5, 6), true)  # 拆无塔格 invalid
	check(not pdead.valid and pdead.get("path_changed", true) == false, "[v18/path] 拆无塔格 invalid 返回 path_changed=false")


# ── 9. 白名单 / payload / 覆盖度 ────────────────────────
func _test_09_allowlists_payloads() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.emit_sfx("click")
	g.emit_sfx("error")
	check(_has_sfx("click") and _has_sfx("error") and sfx_log.size() == 2, "emit_sfx 原样转发 click/error", str(sfx_log))

	var sfx_ok := true
	for s in _all_sfx_seen.keys():
		if not ALLOWED_SFX.has(s):
			sfx_ok = false
			check(false, "全程 sfx 白名单", s)
	check(sfx_ok, "所有发出的 sfx 名字都在允许名单内（%d 种）" % _all_sfx_seen.size())
	var ev_ok := true
	for k in _all_events_seen.keys():
		if not ALLOWED_EVENTS.has(k):
			ev_ok = false
			check(false, "全程 event 白名单", k)
	check(ev_ok, "所有发出的 event kind 都在允许名单内（%d 种）" % _all_events_seen.size())

	var missing_sfx: Array = []
	for s in ALLOWED_SFX:
		if not _all_sfx_seen.has(s):
			missing_sfx.append(s)
	check(missing_sfx.is_empty(), "34 个允许音效全部被触发过", "missing=%s" % str(missing_sfx))
	var missing_ev: Array = []
	for k in ALLOWED_EVENTS:
		if not _all_events_seen.has(k):
			missing_ev.append(k)
	check(missing_ev.is_empty(), "21 个允许事件全部被触发过", "missing=%s" % str(missing_ev))

	# 抽检部分关键事件 payload 内容
	var shot_ok := true
	for ev in _events_of("shot"):
		if ev.shape == "single":
			if ev.targets.size() < 1:
				shot_ok = false
		elif ev.shape == "laser" or ev.shape == "rail":
			if ev.targets.size() != 1:
				shot_ok = false
		elif ev.shape == "splash" or ev.shape == "sniper" or ev.shape == "cone":
			if ev.targets.size() != 1:
				shot_ok = false
			if ev.shape == "cone":
				if not ev.has("cone_deg") or not (float(ev.cone_deg) > 0.0):
					shot_ok = false
			elif ev.has("cone_deg"):
				shot_ok = false
		elif ev.shape == "chain":
			if ev.targets.size() < 1:
				shot_ok = false
		if not (ev.from is Vector2) or not (ev.color is Color):
			shot_ok = false
	check(shot_ok, "所有 shot 事件 payload 结构合理（cone 带 cone_deg，其余不带）")
	var upgrade_ok := true
	for ev in _events_of("upgrade"):
		if ev.level != 2 and ev.level != 3:
			upgrade_ok = false
		if not (ev.branch is String) or not (ev.pos is Vector2) or not (ev.type is String):
			upgrade_ok = false
	check(upgrade_ok, "所有 upgrade 事件带 level/branch/pos/type")


# ── 10. 性能冒烟 ────────────────────────────────────────
func _test_10_perf_smoke() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 100000
	# 一些已有塔，增加流场重算的真实性（但仍然只查 path）
	g.try_place_tower(Data.cell_center(Vector2i(4, 4)), "neutrophil")
	g.try_place_tower(Data.cell_center(Vector2i(9, 5)), "neutrophil")
	g.try_place_tower(Data.cell_center(Vector2i(14, 6)), "neutrophil")
	var t0: int = Time.get_ticks_usec()
	var probes := 0
	for i in range(200):
		var c := Vector2i(1 + (i % 24), (i * 3) % 4)
		g.place_block_reason(Data.cell_center(c), "neutrophil")
		probes += 1
	var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	print("PERF place_block_reason x%d: %.2f ms（平均 %.3f ms/次）" % [probes, elapsed_ms, elapsed_ms / float(probes)])
	check(probes == 200, "性能冒烟：200 次 place_block_reason 完成")
	check(elapsed_ms < 2000.0, "性能冒烟：200 次 place_block_reason 耗时 < 2000ms（实测 %.2f ms）" % elapsed_ms)
	# 同时冒烟一次 update 循环（200 帧空场景）
	var t1: int = Time.get_ticks_usec()
	for _i in range(200):
		g.update(0.016)
	var upd_ms: float = float(Time.get_ticks_usec() - t1) / 1000.0
	print("PERF update x200: %.2f ms" % upd_ms)
	check(upd_ms < 2000.0, "性能冒烟：200 次 update 耗时 < 2000ms（实测 %.2f ms）" % upd_ms)


# ════════════════════════════════════════════════════════
# v3 新增测试
# ════════════════════════════════════════════════════════

## 在 map 0 第 4/6 行铺 46 座 L3 塔的强阵容（返回 [placed, upgraded, total]）。
func _build_strong_lineup(g) -> Array:
	var combo := [
		["plasma", "storm"], ["killer_t", "execute"], ["neutrophil", "laser"], ["macrophage", "toxin"],
	]
	var cells: Array = []
	for col in range(1, 24):
		cells.append(Vector2i(col, 4))
		cells.append(Vector2i(col, 6))
	var placed := 0
	var upgraded := 0
	var idx := 0
	for c in cells:
		var pick: Array = combo[idx % combo.size()]
		idx += 1
		if g.try_place_tower(Data.cell_center(c), pick[0]):
			placed += 1
			var t: Dictionary = g.towers[g.towers.size() - 1]
			if g.upgrade_tower(t, pick[1]):
				upgraded += 1
				if g.upgrade_tower(t):
					upgraded += 1
	return [placed, upgraded, cells.size()]


## 立即触发一次漏怪判负（通用地图：把病毒放在出口相邻格并冲向出口）。
func _trigger_lost(g, wave_num: int, score_val: int) -> void:
	g.state = "fighting"
	g.wave = wave_num
	g.paused = false
	g.speed = 1.0
	g.score = score_val
	g.health = 1
	g.spawn_queue.clear()
	g.enemies.clear()
	g.zones.clear()
	var exit_c: Vector2i = g.map.exit
	var prev_c: Vector2i = Vector2i(exit_c.x - 1, exit_c.y) if exit_c.x > 0 else Vector2i(exit_c.x + 1, exit_c.y)
	_make_enemy(g, "virus", prev_c, {"speed": 500.0, "target_cell": exit_c, "remaining": 1.0})
	g.update(2.0)


## 普通模式 map 0：布强阵容 → 预设 stats.leaks → 只打第 20 波并通关结算。
func _finish_normal_with_leaks(leaks: int, scores_path: String):
	var g = _new_game(0, false, scores_path)
	g.start_game(0)
	g.gold = 1000000
	_build_strong_lineup(g)
	g.state = "ready"
	g.wave = Data.TOTAL_WAVES - 1
	g.ready_timer = 0.0
	g.stats.leaks = leaks
	g.score = 0
	g.health = Data.MAX_HEALTH
	_clear_logs()
	g.call_next_wave()
	var guard := 0
	while g.state != "won" and g.state != "lost" and guard < 50000:
		guard += 1
		g.update(0.05)
	return g


# ── 11. 飞行敌人 ────────────────────────────────────────
func _test_11_flying() -> void:
	_test_11a_flying_spawn_wave3()
	_test_11b_flying_wall_flight()
	_test_11c_flying_placement_rules()
	_test_11d_flying_dot()
	_test_11e_flying_targeting_kill()


func _test_11a_flying_spawn_wave3() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	check(g._is_flying("aerosol") and g._is_flying("phage") and not g._is_flying("virus"), "飞行判定：aerosol/phage 飞行，virus 不飞行")
	# 跳到第 3 波验证 aerosol 出现
	g.ready_timer = 0.0
	g.call_next_wave()
	g.spawn_queue.clear()
	g.enemies.clear()
	g.state = "ready"
	g.wave = 2
	g.ready_timer = 0.0
	check(g.call_next_wave() and g.wave == 3, "准备：跳到第 3 波")
	var kinds3 := {}
	for e in g.spawn_queue:
		kinds3[e.kind] = kinds3.get(e.kind, 0) + 1
	check(kinds3.get("aerosol", 0) == 5 and kinds3.get("bacteria", 0) == 4 and kinds3.get("virus", 0) == 10, "第 3 波开始出现 5 只飞沫 aerosol（含 bacteria 4 / virus 10）", str(kinds3))
	check(g.spawn_queue.size() == 19, "第 3 波队列共 19 只")
	var last_bac := -1
	var last_vir := -1
	for i in range(g.spawn_queue.size()):
		if g.spawn_queue[i].kind == "bacteria":
			last_bac = i
		if g.spawn_queue[i].kind == "virus":
			last_vir = i
	check(last_bac >= 0 and approx(float(g.spawn_queue[last_bac].delay), 0.9 + 0.8), "第 3 波 bacteria 组末项 delay = 0.9+0.8 = 1.7")
	check(last_vir >= 0 and approx(float(g.spawn_queue[last_vir].delay), 0.48 + 0.6), "第 3 波 virus 组末项 delay = 0.48+0.6 = 1.08")
	check(g.spawn_queue[g.spawn_queue.size() - 1].kind == "aerosol" and approx(float(g.spawn_queue[g.spawn_queue.size() - 1].delay), 0.55), "第 3 波 aerosol 组末项 delay = 0.55")

	# 直接刷飞行敌人验证字段
	g.spawn_queue.clear()
	g.enemies.clear()
	g._wave_hp_scale = 1.0
	g.wave = 3
	g._spawn_from_queue("aerosol")
	var fa: Dictionary = g.enemies[0]
	check(fa.kind == "aerosol" and approx(fa.hp, 34.0) and approx(fa.max_hp, 34.0), "aerosol 血量 34 * hp_scale(1.0)")
	check(approx(fa.speed, 92.0 * (1.0 + Data.ENEMY_SPEED_PER_WAVE * 2.0)), "aerosol 速度 = 92 * (1 + 0.012*(3-1))")
	check(fa.cell == Vector2i(0, 5) and fa.target_cell == Vector2i(0, 5), "飞行敌人初始 cell == target_cell == entry")
	check(fa.pos == Data.cell_center(Vector2i(0, 5)) and fa.progress == 0.0, "飞行敌人初始在入口格心、progress=0")
	check(approx(fa.remaining, 1056.0 / 44.0), "飞行敌人 remaining = 到出口像素距离/44 = 24.0", "remaining=%f" % fa.remaining)
	check(fa.burn_timer == 0.0 and fa.burn_dps == 0.0 and fa.poison_timer == 0.0 and fa.shield == 0.0, "飞行敌人 burn/poison/shield 初始为 0")
	var keys_ok := true
	for k in ENEMY_KEYS:
		if not fa.has(k):
			keys_ok = false
	check(keys_ok, "飞行敌人具备全部契约字段")
	g._spawn_from_queue("phage")
	var fp: Dictionary = g.enemies[1]
	check(fp.kind == "phage" and approx(fp.hp, 130.0) and fp.leak == 2 and fp.reward == 18 and approx(fp.radius, 14.5), "phage 字段：hp 130 / leak 2 / reward 18 / radius 14.5")
	check(fp.cell == Vector2i(0, 5) and fp.target_cell == Vector2i(0, 5) and approx(fp.remaining, 24.0), "phage 初始 cell/target_cell=entry、remaining=24")
	check(ENEMY_KEYS.has("burn_timer") and ENEMY_KEYS.has("burn_dps") and ENEMY_KEYS.has("mutation") and ENEMY_KEYS.has("frenzy") and ENEMY_KEYS.has("regen_pause") and ENEMY_KEYS.size() == 32, "ENEMY_KEYS 共 32 个字段（含 burn_timer/burn_dps 与 v4 mutation/frenzy/regen_pause）")


func _test_11b_flying_wall_flight() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 100000
	for r in range(10):
		g.try_place_tower(Data.cell_center(Vector2i(1, r)), "neutrophil")
	check(g.route.size() == 30, "准备：第 1 列筑墙后地面路线绕行到 30 格")
	_start_clean_wave(g)
	for t in g.towers:
		t.cooldown = 1e9
	var fe = _make_enemy(g, "aerosol", Vector2i(0, 5), {"speed": 92.0})
	check(fe.cell == Vector2i(0, 5) and fe.target_cell == Vector2i(0, 5), "飞行敌人出生：cell/target_cell == entry")
	check(approx(fe.remaining, 24.0), "飞行敌人出生 remaining = 1056/44 = 24")
	_clear_logs()
	var exit_pos: Vector2 = Data.cell_center(Vector2i(24, 5))
	var straight_ok := true
	var remain_ok := true
	var cells_ok := true
	var prog_ok := true
	var prev_prog: float = fe.progress
	var guard := 0
	var crossed_cells := {}
	while g.enemies.has(fe) and guard < 2000:
		guard += 1
		g.update(0.05)
		if not g.enemies.has(fe):
			break
		if absf(fe.pos.y - 308.0) > 0.001:
			straight_ok = false
		if not approx(fe.remaining, fe.pos.distance_to(exit_pos) / Data.GRID, 0.001):
			remain_ok = false
		var pc: Vector2i = Data.pos_to_cell(fe.pos)
		var ec: Vector2i = Vector2i(clampi(pc.x, 0, Data.GRID_COLS - 1), clampi(pc.y, 0, Data.GRID_ROWS - 1))
		if fe.cell != ec or fe.target_cell != fe.cell:
			cells_ok = false
		crossed_cells[fe.cell] = true
		if fe.progress < prev_prog - 0.00001:
			prog_ok = false
		prev_prog = fe.progress
	check(not g.enemies.has(fe), "飞行敌人沿直线飞到出口并漏怪", "guard=%d" % guard)
	check(straight_ok, "飞行敌人全程沿入口→出口直线（y=308），无视挡路塔墙")
	check(remain_ok, "飞行中 remaining 始终 = 到出口像素距离 / 44")
	check(cells_ok, "飞行中 cell 为 pos 所在格（clamp 到格网）且 target_cell == cell")
	check(prog_ok and approx(prev_prog, 1056.0, 10.0), "飞行 progress 累计 ≈ 1056px 直线距离", "progress=%f" % prev_prog)
	check(crossed_cells.has(Vector2i(10, 5)) and crossed_cells.has(Vector2i(14, 5)), "飞行敌人直线飞越 (10,5)/(14,5)（地面路线此时绕行其它行）")
	check(g.health == Data.MAX_HEALTH - 1 and g.stats.leaks == 1, "漏飞沫扣 1 血、leaks=1")
	check(_count_events("leak") == 1, "发 leak 事件")
	var lev: Dictionary = _events_of("leak")[0]
	check(lev.pos == exit_pos and lev.kind == "aerosol" and lev.leak == 1, "飞行 leak 事件 pos=出口格心、kind=aerosol、leak=1")
	check(_has_sfx("leak"), "发 leak 音效")
	check(g.state == "ready", "清空后清波回 ready")

	# phage：从接近出口处直线飞出，漏 2 血
	var g2 = _new_game(0, true)
	_start_clean_wave(g2)
	var fp = _make_enemy(g2, "phage", Vector2i(20, 5), {"speed": 52.0})
	check(approx(fp.remaining, 176.0 / 44.0), "phage 在 (20,5) 时 remaining = 176/44 = 4.0")
	_clear_logs()
	var guard2 := 0
	while g2.enemies.has(fp) and guard2 < 500:
		guard2 += 1
		g2.update(0.1)
	check(not g2.enemies.has(fp), "phage 直线飞向出口并漏怪")
	check(g2.health == Data.MAX_HEALTH - 2 and g2.stats.leaks == 1, "漏噬菌体扣 2 血")
	var lev2: Dictionary = _events_of("leak")[0]
	check(lev2.kind == "phage" and lev2.leak == 2 and lev2.pos == Data.cell_center(Vector2i(24, 5)), "phage leak 事件 kind/leak/pos 正确")


func _test_11c_flying_placement_rules() -> void:
	# 飞行敌人不阻挡放塔（enemy 规则只看地面敌人）
	var g = _new_game(0, true)
	g.gold = 100000
	_make_enemy(g, "aerosol", Vector2i(5, 0), {"target_cell": Vector2i(5, 0)})
	check(g.place_block_reason(Data.cell_center(Vector2i(5, 0)), "neutrophil") == "", "飞行敌人所在格不触发 enemy 拒绝")
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 0)), "neutrophil"), "可在飞行敌人所在格放塔")
	# 地面敌人同格仍触发 enemy
	var g_ground = _new_game(0, true)
	_make_enemy(g_ground, "virus", Vector2i(5, 0), {"target_cell": Vector2i(5, 1)})
	check(g_ground.place_block_reason(Data.cell_center(Vector2i(5, 0)), "neutrophil") == "enemy", "对照：地面敌人所在格仍触发 enemy")
	# 飞行敌人被封在口袋也不触发 path
	var g2 = _new_game(0, true)
	g2.gold = 100000
	_make_enemy(g2, "aerosol", Vector2i(5, 0), {"target_cell": Vector2i(5, 0)})
	for bc in [Vector2i(4, 0), Vector2i(6, 0), Vector2i(4, 1), Vector2i(6, 1), Vector2i(4, 2), Vector2i(6, 2)]:
		g2.try_place_tower(Data.cell_center(bc), "neutrophil")
	check(g2.towers.size() == 6, "准备：围出只留 (5,2) 缺口的口袋（内有飞行敌人）")
	check(g2.place_block_reason(Data.cell_center(Vector2i(5, 2)), "neutrophil") == "", "封死飞行敌人所在口袋不触发 path")
	check(g2.can_place_at(Data.cell_center(Vector2i(5, 2)), "neutrophil"), "该格 can_place_at true")
	check(g2.try_place_tower(Data.cell_center(Vector2i(5, 2)), "neutrophil"), "该格放置成功（path 检查忽略飞行敌人）")
	# 对照：口袋内是地面敌人时 → path（v2 语义保留）
	var g3 = _new_game(0, true)
	g3.gold = 100000
	var ge = _make_enemy(g3, "virus", Vector2i(5, 0), {"target_cell": Vector2i(5, 1)})
	for bc in [Vector2i(4, 0), Vector2i(6, 0), Vector2i(4, 1), Vector2i(6, 1), Vector2i(4, 2), Vector2i(6, 2)]:
		g3.try_place_tower(Data.cell_center(bc), "neutrophil")
	check(g3.place_block_reason(Data.cell_center(Vector2i(5, 2)), "neutrophil") == "path", "对照：口袋内是地面敌人时封口 → path")


func _test_11d_flying_dot() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	_start_clean_wave(g)
	var fly_pool = _make_enemy(g, "aerosol", Vector2i(5, 5), {"hp": 200.0, "max_hp": 200.0})
	var ground_pool = _make_enemy(g, "virus", Vector2i(6, 5), {"hp": 200.0, "max_hp": 200.0, "remaining": 10.0})
	g.zones.append({"pos": Data.cell_center(Vector2i(5, 5)), "radius": 80.0, "ttl": 5.0, "ttl_max": 5.0, "kind": "pool", "color": Color(0.55, 1.0, 0.35, 1.0), "dps": 14.0})
	_clear_logs()
	g.update(0.3)
	check(approx(fly_pool.hp, 200.0), "腐蚀池不伤飞行敌人", "hp=%f" % fly_pool.hp)
	check(approx(ground_pool.hp, 200.0 - 14.0 * 0.3), "腐蚀池仍伤同距离内的地面敌人（-4.2）", "hp=%f" % ground_pool.hp)
	check(_count_events("hit") == 0, "池伤害静默（无 hit 事件）")
	# 毒 + 灼烧对飞行敌人生效，合并为同一次 _damage（先清掉地面敌人，避免池伤害混入本次统计）
	g.enemies.clear()
	var fly_dot = _make_enemy(g, "aerosol", Vector2i(8, 5), {"hp": 200.0, "max_hp": 200.0})
	fly_dot.poison_timer = 0.5
	fly_dot.poison_dps = 10.0
	fly_dot.burn_timer = 0.5
	fly_dot.burn_dps = 10.0
	var dmg_before: float = g.stats.damage_dealt
	_clear_logs()
	g.update(0.3)
	check(approx(fly_dot.hp, 200.0 - (10.0 + 10.0) * 0.3), "毒 + 灼烧对飞行敌人生效且合并一跳 = 6.0", "hp=%f" % fly_dot.hp)
	check(approx(g.stats.damage_dealt - dmg_before, 6.0), "毒+灼烧合并为同一次 _damage（damage_dealt +6.0）", "delta=%f" % (g.stats.damage_dealt - dmg_before))
	check(_count_events("hit") == 0 and _count_sfx("hit") == 0, "DoT 静默：无 hit 事件/音效")
	check(approx(fly_dot.poison_timer, 0.2, 0.001) and approx(fly_dot.burn_timer, 0.2, 0.001), "毒/灼烧 timer 各剩 0.2")
	g.update(0.3)
	check(approx(fly_dot.hp, 194.0) and fly_dot.poison_timer == 0.0 and fly_dot.poison_dps == 0.0 and fly_dot.burn_timer == 0.0 and fly_dot.burn_dps == 0.0, "计时归零后不再掉血，poison/burn dps 清零")
	g.update(0.3)
	check(approx(fly_dot.hp, 194.0), "毒/灼烧结束后不再掉血")


func _test_11e_flying_targeting_kill() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 100000
	g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	_start_clean_wave(g)
	var g_enemy = _make_enemy(g, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0})
	var f_enemy = _make_enemy(g, "aerosol", Vector2i(5, 5), {"hp": 34.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "塔对飞行敌人开火")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.targets.size() == 1 and shot.targets[0] == Data.cell_center(Vector2i(5, 5)), "飞行敌人可作为『最靠前』（remaining 最小）目标被索敌")
	check(approx(f_enemy.hp, 34.0 - 11.0) and approx(g_enemy.hp, 100.0), "命中飞行敌人扣 11 血，更靠后的地面敌人未受伤")
	var t5: Dictionary = g.towers[0]
	g.gold = 0
	g.score = 0
	g.stats.kills = 0
	g.stats.gold_earned = 0
	_clear_logs()
	for _i in range(5):
		t5.cooldown = 0.0
		g.update(0.001)
		if not g.enemies.has(f_enemy):
			break
	check(not g.enemies.has(f_enemy), "飞行敌人可被塔击杀")
	check(g.stats.kills == 1 and g.gold == 7 and g.score == 70 and t5.kills == 1, "击杀飞沫：赏金 7、得分 70、tower.kills=1", "gold=%d score=%d" % [g.gold, g.score])
	check(_count_events("kill") == 1 and _events_of("kill")[0].kind == "aerosol" and _has_sfx("kill") and not _has_sfx("boss_kill"), "kill 事件 kind=aerosol + 普通 kill 音效（非 boss_kill）")
	check(approx(g_enemy.hp, 100.0), "地面敌人仍未被攻击")


# ── 12. NK 细胞（扇形喷吐：基础 / 烈焰 / 冰霜）──────────
func _test_12_nk() -> void:
	_test_12a_nk_base()
	_test_12b_nk_flame()
	_test_12c_nk_frost()


func _test_12a_nk_base() -> void:
	_clear_logs()
	var cg = _combat_game("nk", Vector2i(5, 4), 1, "")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty(), "[nk] 准备 L1 NK 塔")
	check(t.type == "nk" and t.branch == "" and approx(t.damage, 11.0) and approx(t.cooldown_max, 0.55) and approx(t.range, 92.0), "[nk] L1 数值 damage 11 / cooldown 0.55 / range 92")
	var target = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var ahead = _make_enemy(g, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0})
	var side_r = _make_enemy(g, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 30.0})
	var side_l = _make_enemy(g, "virus", Vector2i(4, 5), {"hp": 100.0, "remaining": 40.0})
	var behind = _make_enemy(g, "virus", Vector2i(5, 3), {"hp": 100.0, "remaining": 50.0})
	var out_range = _make_enemy(g, "virus", Vector2i(6, 6), {"hp": 100.0, "remaining": 60.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1, "[nk] 开火 1 次")
	var shot: Dictionary = _events_of("shot")[0]
	check(shot.type == "nk" and shot.branch == "" and shot.shape == "cone", "[nk] shot type=nk / branch=\"\" / shape=cone")
	check(int(shot.burst) == 1, "[nk] shot.burst == 1")
	check(shot.has("cone_deg") and approx(float(shot.cone_deg), 60.0), "[nk] shot 带 cone_deg=60.0")
	var tower_pos: Vector2 = Data.cell_center(Vector2i(5, 4))
	check(shot.from == tower_pos and shot.color == Data.TOWERS["nk"].color, "[nk] shot.from/color 正确")
	check(shot.targets.size() == 1 and shot.targets[0].distance_to(tower_pos + Vector2(0, 1) * 92.0) < 0.001, "[nk] shot.targets = [塔位置 + 朝向*range] = (246,356)", "got=%s" % str(shot.targets))
	check(_count_sfx("shoot_nk") == 1 and _count_sfx("shoot_frost") == 0, "[nk] 基础音效 shoot_nk")
	check(_count_events("hit") == 2 and _count_sfx("hit") == 2, "[nk] 只命中扇形内 2 个目标")
	check(approx(target.hp, 89.0) and approx(ahead.hp, 89.0), "[nk] 正前方 2 个各受 11 伤害")
	check(approx(side_r.hp, 100.0) and approx(side_l.hp, 100.0), "[nk] 两侧 45° 超出 60° 扇形（±30°）不命中")
	check(approx(behind.hp, 100.0), "[nk] 背后 180° 不命中")
	check(approx(out_range.hp, 100.0), "[nk] 角度内（26.6°）但距离 98.4 > 92 超程不命中")
	check(approx(t.cooldown, 0.55) and t.fire_flash == 0.12, "[nk] cooldown=0.55, fire_flash=0.12")
	check(approx(t.aim_angle, PI / 2.0), "[nk] aim_angle 指向目标")
	g.update(0.001)
	check(_count_events("shot") == 1, "[nk] 冷却中不重复开火")


func _test_12b_nk_flame() -> void:
	_clear_logs()
	var cg = _combat_game("nk", Vector2i(5, 4), 2, "flame")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty() and t.branch == "flame", "[nk/flame] 准备 L2 flame 塔")
	check(approx(t.damage, 14.0) and approx(t.cooldown_max, 0.50) and approx(t.range, 96.0), "[nk/flame] L2 数值 14 / 0.50 / 96")
	var ft = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var fa = _make_enemy(g, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0})
	var fout = _make_enemy(g, "virus", Vector2i(5, 7), {"hp": 100.0, "remaining": 30.0})
	var fside = _make_enemy(g, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 40.0})
	ft.burn_timer = 1.0
	ft.burn_dps = 12.0  # 已有更强灼烧：验证取最大规则
	_clear_logs()
	g.update(0.001)
	var shot2: Dictionary = _events_of("shot")[0]
	check(shot2.type == "nk" and shot2.branch == "flame" and shot2.shape == "cone" and shot2.has("cone_deg") and approx(float(shot2.cone_deg), 64.0), "[nk/flame] shot type/branch/shape/cone_deg=64")
	var tp2: Vector2 = Data.cell_center(Vector2i(5, 4))
	check(shot2.targets.size() == 1 and shot2.targets[0].distance_to(tp2 + Vector2(0, 1) * 96.0) < 0.001, "[nk/flame] targets = 塔位置 + 朝向*96 = (246,360)")
	check(_count_sfx("shoot_nk") == 1 and _count_sfx("shoot_frost") == 0, "[nk/flame] 音效 shoot_nk")
	check(_count_events("hit") == 2, "[nk/flame] 命中扇形内 2 个（(5,5)/(5,6)），(5,7) 超程、(6,5) 超角度")
	check(approx(ft.hp, 86.0) and approx(fa.hp, 86.0), "[nk/flame] 各受 14 伤害")
	check(approx(fout.hp, 100.0) and approx(fside.hp, 100.0), "[nk/flame] 超程/扇形外不受伤、不燃烧")
	check(approx(ft.burn_timer, 3.0, 0.01) and approx(ft.burn_dps, 12.0), "[nk/flame] 已有灼烧取最大：timer=max(旧,3.0)=3.0、dps=max(12,8)=12", "timer=%f dps=%f" % [ft.burn_timer, ft.burn_dps])
	check(approx(fa.burn_timer, 3.0) and approx(fa.burn_dps, 8.0), "[nk/flame] 新目标被点燃：burn_timer=3.0, burn_dps=8")
	check(fout.burn_timer == 0.0 and fout.burn_dps == 0.0 and fside.burn_timer == 0.0 and fside.burn_dps == 0.0, "[nk/flame] 未命中不上 burn")
	check(approx(t.cooldown, 0.50) and approx(t.aim_angle, PI / 2.0), "[nk/flame] cooldown=0.50, aim_angle 指向目标")

	# 灼烧周期掉血（静默）+ 到期清零
	t.cooldown = 1e9
	_clear_logs()
	for _i in range(64):
		g.update(0.05)
	check(fa.burn_timer == 0.0 and fa.burn_dps == 0.0 and ft.burn_timer == 0.0 and ft.burn_dps == 0.0, "[nk/flame] 3 秒后 burn_timer/burn_dps 归零")
	var fa_drop: float = 86.0 - fa.hp
	var ft_drop: float = 86.0 - ft.hp
	var fa_ticks: int = int(round(fa_drop / (8.0 * 0.3)))
	var ft_ticks: int = int(round(ft_drop / (12.0 * 0.3)))
	check(fa_ticks >= 9 and fa_ticks <= 10 and approx(fa_drop, float(fa_ticks) * 2.4, 0.01), "[nk/flame] 8dps 灼烧 3 秒共 9~10 跳、每跳 2.4", "ticks=%d drop=%f" % [fa_ticks, fa_drop])
	check(ft_ticks >= 9 and ft_ticks <= 10 and approx(ft_drop, float(ft_ticks) * 3.6, 0.01), "[nk/flame] 12dps 灼烧 3 秒共 9~10 跳、每跳 3.6", "ticks=%d drop=%f" % [ft_ticks, ft_drop])
	check(_count_events("hit") == 0 and _count_sfx("hit") == 0, "[nk/flame] 灼烧伤害静默：无额外 hit 事件/音效")
	var hp_before: float = fa.hp
	for _i in range(20):
		g.update(0.05)
	check(approx(fa.hp, hp_before), "[nk/flame] 灼烧结束后不再掉血")
	# 已有灼烧 dt=0.001 后的第二帧计时：已在上方覆盖；精确单跳（burn_timer=0.5, dps=10 → 0.3s 掉 3.0）
	var ge = _new_game(0, true)
	_start_clean_wave(ge)
	var e_burn = _make_enemy(ge, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	e_burn.burn_timer = 0.5
	e_burn.burn_dps = 10.0
	_clear_logs()
	ge.update(0.3)
	check(approx(e_burn.hp, 97.0) and approx(e_burn.burn_timer, 0.2, 0.001), "[flame] 单跳：0.3s 掉 10*0.3=3.0，burn_timer 剩 0.2")
	check(_count_events("hit") == 0 and _count_sfx("hit") == 0, "[flame] 灼烧跳跃无 hit 事件/音效")
	ge.update(0.3)
	check(approx(e_burn.hp, 97.0) and e_burn.burn_timer == 0.0 and e_burn.burn_dps == 0.0, "[flame] burn_timer 归零当帧不再掉血且 burn_dps 清零")


func _test_12c_nk_frost() -> void:
	_clear_logs()
	var cg = _combat_game("nk", Vector2i(5, 4), 2, "frost")
	var g = cg[0]
	var t: Dictionary = cg[1]
	check(not t.is_empty() and t.branch == "frost", "[nk/frost] 准备 L2 frost 塔")
	check(approx(t.damage, 10.0) and approx(t.cooldown_max, 0.60) and approx(t.range, 96.0), "[nk/frost] L2 数值 10 / 0.60 / 96")
	var st = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var sa = _make_enemy(g, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0})
	var sside = _make_enemy(g, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 30.0})
	var soff = _make_enemy(g, "virus", Vector2i(5, 7), {"hp": 100.0, "remaining": 40.0})
	st.slow_timer = 5.0
	st.slow_factor = 0.75  # 已有更强减速
	sa.slow_timer = 0.5
	sa.slow_factor = 0.20  # 已有较弱减速
	_clear_logs()
	g.update(0.001)
	var shot3: Dictionary = _events_of("shot")[0]
	check(shot3.type == "nk" and shot3.branch == "frost" and shot3.shape == "cone" and shot3.has("cone_deg") and approx(float(shot3.cone_deg), 70.0), "[nk/frost] shot branch/shape/cone_deg=70")
	check(_count_sfx("shoot_frost") == 1 and _count_sfx("shoot_nk") == 0, "[nk/frost] 音效 shoot_frost（不发 shoot_nk）")
	var tp3: Vector2 = Data.cell_center(Vector2i(5, 4))
	check(shot3.targets.size() == 1 and shot3.targets[0].distance_to(tp3 + Vector2(0, 1) * 96.0) < 0.001, "[nk/frost] targets = 塔位置 + 朝向*96 = (246,360)")
	check(_count_events("hit") == 2, "[nk/frost] 命中扇形内 2 个")
	check(approx(st.hp, 90.0) and approx(sa.hp, 90.0), "[nk/frost] 各受 10 伤害")
	check(approx(soff.hp, 100.0) and approx(sside.hp, 100.0), "[nk/frost] 超程/扇形外不受伤不减速")
	check(approx(st.slow_timer, 5.0, 0.01) and approx(st.slow_factor, 0.75), "[nk/frost] 已有更强减速保留：timer≈5.0 / factor=0.75", "t=%f f=%f" % [st.slow_timer, st.slow_factor])
	check(approx(sa.slow_timer, 2.2) and approx(sa.slow_factor, 0.60), "[nk/frost] 新目标减速 2.2s / 0.60", "t=%f f=%f" % [sa.slow_timer, sa.slow_factor])
	check(soff.slow_timer == 0.0 and sside.slow_timer == 0.0 and soff.slow_factor == 0.0, "[nk/frost] 未命中不减速")
	check(sa.burn_timer == 0.0 and sa.poison_timer == 0.0, "[nk/frost] 不上 burn/poison")
	check(approx(t.cooldown, 0.60) and approx(t.aim_angle, PI / 2.0), "[nk/frost] cooldown=0.60, aim_angle 指向目标")

	# L3 frost：cone_deg 80 / range 105 / damage 15 / slow 0.72, 2.6
	var cg4 = _combat_game("nk", Vector2i(5, 4), 3, "frost")
	var g4 = cg4[0]
	var e4 = _make_enemy(g4, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	var e4b = _make_enemy(g4, "virus", Vector2i(5, 6), {"hp": 100.0, "remaining": 20.0})
	_clear_logs()
	g4.update(0.001)
	var shot4: Dictionary = _events_of("shot")[0]
	var tp4: Vector2 = Data.cell_center(Vector2i(5, 4))
	check(approx(float(shot4.cone_deg), 80.0) and shot4.targets[0].distance_to(tp4 + Vector2(0, 1) * 105.0) < 0.001, "[nk/frost] L3 cone_deg=80, range=105（targets 端点 (246,369)）")
	check(approx(e4.hp, 85.0) and approx(e4b.hp, 85.0) and approx(e4.slow_factor, 0.72) and approx(e4.slow_timer, 2.6), "[nk/frost] L3 伤害 15 / 减速 0.72 / 2.6")


# ── 13. 树突细胞光环 ────────────────────────────────────
func _test_13_dendritic() -> void:
	_test_13a_aura_no_attack()
	_test_13b_aura_stats_and_rules()
	_test_13c_aura_in_fire()
	_test_13d_aura_level_range()


func _test_13a_aura_no_attack() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	_start_clean_wave(g)
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic"), "[aura] 放置树突细胞 (5,4)")
	var aura: Dictionary = g.towers[0]
	check(aura.type == "dendritic" and aura.branch == "" and aura.level == 1, "[aura] 初始 type=dendritic / level=1 / branch=\"\"")
	check(approx(aura.damage, 0.0) and approx(aura.cooldown_max, 1.0) and approx(aura.range, 120.0), "[aura] L1 数值 damage 0 / cooldown 1.0 / range 120")
	var target = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	for _i in range(8):
		g.update(0.05)
	check(_count_events("shot") == 0 and _count_events("hit") == 0, "[aura] 树突细胞不产生 shot 事件、不造成伤害")
	check(approx(target.hp, 100.0) and aura.cooldown == 0.0 and aura.fire_flash == 0.0, "[aura] 敌人不掉血，aura cooldown 保持 0、fire_flash 保持 0")
	check(approx(g.stats.damage_dealt, 0.0) and aura.kills == 0, "[aura] damage_dealt 为 0、kills 为 0")
	var aeff: Dictionary = g.tower_effective_stats(aura)
	check(approx(aeff.damage, 0.0) and approx(aeff.cooldown, 1.0) and approx(aeff.range, 120.0) and aeff.buffed == false, "[aura] aura 自身 tower_effective_stats 返回原始值且 buffed=false")


func _test_13b_aura_stats_and_rules() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	_start_clean_wave(g)
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic"), "[aura] 放基础光环 (5,4)")
	var aura1: Dictionary = g.towers[0]
	check(g.try_place_tower(Data.cell_center(Vector2i(6, 4)), "neutrophil"), "[aura] 放白细胞 (6,4)，距光环 44")
	var neu: Dictionary = g.towers[1]
	# 单基础光环 L1：damage_mult 1.10, range_mult 1.05, cd_mult 1.0
	var e1: Dictionary = g.tower_effective_stats(neu)
	check(approx(e1.damage, 11.0 * 1.10) and approx(e1.cooldown, 0.42 * 1.0) and approx(e1.range, 122.0 * 1.05) and e1.buffed == true, "[aura] 单光环 L1 加成：damage 12.1 / cooldown 0.42 / range 128.1 / buffed=true", str(e1))
	check(e1.has("damage") and e1.has("cooldown") and e1.has("range") and e1.has("buffed") and e1.size() == 4, "[aura] tower_effective_stats 返回恰好 4 个契约键")
	# 再放急速 L3 光环（range 142, dmg 1.15, rng 1.10, cd 0.75）：多光环取最强不叠乘
	var aura2 = _place_upgraded(g, Vector2i(7, 4), "dendritic", 3, "haste")
	check(not aura2.is_empty(), "[aura] 放急速 L3 光环 (7,4)")
	var e2: Dictionary = g.tower_effective_stats(neu)
	check(approx(e2.damage, 11.0 * 1.15), "[aura] 双光环伤害取 max(1.10,1.15)=1.15 → 12.65（不叠乘 1.10*1.15）", "dmg=%f" % e2.damage)
	check(approx(e2.range, 122.0 * 1.10), "[aura] 双光环射程取 max(1.05,1.10)=1.10 → 134.2", "range=%f" % e2.range)
	check(approx(e2.cooldown, 0.42 * 0.75), "[aura] 双光环冷却取 min(1.0,0.75)=0.75 → 0.315", "cd=%f" % e2.cooldown)
	check(e2.buffed == true, "[aura] buffed=true")
	check(not approx(e2.damage, 11.0 * 1.10 * 1.15), "[aura] 明确不叠乘（非 13.915）")
	# 自身 / 其他光环塔不加成
	var a1e: Dictionary = g.tower_effective_stats(aura1)
	var a2e: Dictionary = g.tower_effective_stats(aura2)
	check(approx(a1e.damage, 0.0) and approx(a1e.cooldown, 1.0) and approx(a1e.range, 120.0) and a1e.buffed == false, "[aura] 基础光环自身不加成：原始 0/1.0/120, buffed=false")
	check(approx(a2e.damage, 0.0) and approx(a2e.cooldown, 1.0) and approx(a2e.range, 142.0) and a2e.buffed == false, "[aura] 急速 L3 光环自身不加成：原始 0/1.0/142, buffed=false")
	# 范围外塔不加成
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 0)), "neutrophil"), "[aura] 放范围外白细胞 (5,0)（距两个光环 176 / 196.8）")
	var neu_far: Dictionary = g.towers[3]
	var e_far: Dictionary = g.tower_effective_stats(neu_far)
	check(approx(e_far.damage, 11.0) and approx(e_far.cooldown, 0.42) and approx(e_far.range, 122.0) and e_far.buffed == false, "[aura] 范围外塔不加成：raw 11/0.42/122, buffed=false")
	# 不在 towers 中的副本：退回读自身字段且 buffed=false
	var copy: Dictionary = neu.duplicate(true)
	var e_copy: Dictionary = g.tower_effective_stats(copy)
	check(approx(e_copy.damage, 11.0) and approx(e_copy.cooldown, 0.42) and approx(e_copy.range, 122.0) and e_copy.buffed == false, "[aura] 非成员副本退回原始字段且 buffed=false")
	check(g.tower_effective_stats({}).buffed == false, "[aura] 空字典不崩溃，buffed=false")
	# 射程边界：光环范围正好 120（基础 L1）→ 距离 132 处不加成
	var g2 = _new_game(0, true)
	g2.gold = 1000000
	_start_clean_wave(g2)
	g2.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	g2.try_place_tower(Data.cell_center(Vector2i(8, 4)), "neutrophil")  # 距离 132 > 120
	var e_edge: Dictionary = g2.tower_effective_stats(g2.towers[1])
	check(approx(e_edge.damage, 11.0) and e_edge.buffed == false, "[aura] 距离 132 > 基础光环范围 120 → 不加成")


func _test_13c_aura_in_fire() -> void:
	# 基础光环：实际伤害 11*1.10=12.1，冷却 0.42
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	_start_clean_wave(g)
	g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	g.try_place_tower(Data.cell_center(Vector2i(6, 4)), "neutrophil")
	var t: Dictionary = g.towers[1]
	var e = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("shot") == 1 and _events_of("shot")[0].type == "neutrophil" and _events_of("shot")[0].from == Data.cell_center(Vector2i(6, 4)), "[aura] 只有被加成的白细胞开火（光环塔不发 shot）")
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 11.0 * 1.10, 0.001), "[aura] 开火实际伤害使用加成：hit.amount = 12.1", "amount=%f" % _events_of("hit")[0].amount)
	check(approx(e.hp, 100.0 - 12.1, 0.001), "[aura] 敌人扣 12.1 血（而非 11）")
	check(approx(t.cooldown, 0.42) and approx(t.cooldown_max, 0.42) and t.fire_flash == 0.12, "[aura] 基础光环 cd_mult=1.0：cooldown=0.42、cooldown_max 仍 0.42")
	var aura: Dictionary = g.towers[0]
	check(aura.fire_flash == 0.0 and aura.cooldown == 0.0, "[aura] 光环塔 fire_flash/cooldown 保持 0")

	# 急速 L3：实际伤害 11*1.15=12.65，冷却 0.42*0.75=0.315；cooldown_max 保持 0.42
	_clear_logs()
	var g2 = _new_game(0, true)
	g2.gold = 1000000
	_start_clean_wave(g2)
	_place_upgraded(g2, Vector2i(5, 4), "dendritic", 3, "haste")
	g2.try_place_tower(Data.cell_center(Vector2i(6, 4)), "neutrophil")
	var t2: Dictionary = g2.towers[1]
	var e2 = _make_enemy(g2, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g2.update(0.001)
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 11.0 * 1.15, 0.001), "[aura/haste] 实际伤害 12.65", "amount=%f" % _events_of("hit")[0].amount)
	check(approx(e2.hp, 100.0 - 12.65, 0.001), "[aura/haste] 敌人扣 12.65 血")
	check(approx(t2.cooldown, 0.42 * 0.75, 0.0001), "[aura/haste] 开火后 cooldown = 0.42*0.75 = 0.315", "cd=%f" % t2.cooldown)
	check(approx(t2.cooldown_max, 0.42), "[aura/haste] tower.cooldown_max 仍存自身等级数值 0.42")
	g2.update(0.314)
	check(_count_events("shot") == 1, "[aura/haste] 0.314s 时冷却未到（0.001 > 0）未开火")
	g2.update(0.002)
	check(_count_events("shot") == 2 and _count_events("hit") == 2, "[aura/haste] 加速后约 0.315s 即可再次开火")
	check(approx(e2.hp, 100.0 - 2.0 * 12.65, 0.001), "[aura/haste] 第二击再扣 12.65")

	# 强化 L3：射程加成 122*1.22=148.84 让原本 132 外的目标进入射程
	_clear_logs()
	var g3 = _new_game(0, true)
	g3.gold = 1000000
	_start_clean_wave(g3)
	g3.try_place_tower(Data.cell_center(Vector2i(6, 4)), "neutrophil")
	var t3: Dictionary = g3.towers[0]
	var e3 = _make_enemy(g3, "virus", Vector2i(6, 7), {"hp": 100.0, "remaining": 10.0})  # 距塔 132 > 122
	_clear_logs()
	g3.update(0.001)
	check(_count_events("shot") == 0 and approx(e3.hp, 100.0), "[aura/empower] 无光环时距离 132 > 122 不在射程，不开火")
	check(not _place_upgraded(g3, Vector2i(5, 4), "dendritic", 3, "empower").is_empty(), "[aura/empower] 放强化 L3 光环 (5,4)")
	_clear_logs()
	g3.update(0.001)
	check(_count_events("shot") == 1 and _count_events("hit") == 1, "[aura/empower] 光环射程加成后目标进入射程（132 <= 148.84）开火")
	check(approx(_events_of("hit")[0].amount, 11.0 * 1.40, 0.001), "[aura/empower] 伤害 11*1.40 = 15.4")
	check(approx(e3.hp, 100.0 - 15.4, 0.001), "[aura/empower] 敌人扣 15.4 血")
	check(approx(t3.cooldown, 0.42), "[aura/empower] cd_mult=1.0 → cooldown=0.42")

	# 激光分支：end_pos 用 eff.range（145*1.22=176.9），伤害用 eff.damage（15*1.40=21）
	_clear_logs()
	var g4 = _new_game(0, true)
	g4.gold = 1000000
	_start_clean_wave(g4)
	_place_upgraded(g4, Vector2i(5, 4), "dendritic", 3, "empower")
	_place_upgraded(g4, Vector2i(6, 4), "neutrophil", 2, "laser")
	var e4 = _make_enemy(g4, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g4.update(0.001)
	var shot4: Dictionary = _events_of("shot")[0]
	var expect_end4: Vector2 = Data.cell_center(Vector2i(6, 4)) + Vector2(0, 1) * (145.0 * 1.22)
	check(shot4.shape == "laser" and shot4.targets[0].distance_to(expect_end4) < 0.001, "[aura/laser] 光束长度用 eff.range：145*1.22 = 176.9，端点 (290,440.9)", "got=%s" % str(shot4.targets))
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 15.0 * 1.40, 0.001), "[aura/laser] 光束伤害用 eff.damage：15*1.40 = 21")
	check(approx(e4.hp, 79.0, 0.001), "[aura/laser] 敌人扣 21 血")
	# 连锁分支也吃 eff.damage：storm L2 (19) * 1.40 = 26.6
	_clear_logs()
	var g5 = _new_game(0, true)
	g5.gold = 1000000
	_start_clean_wave(g5)
	_place_upgraded(g5, Vector2i(5, 4), "dendritic", 3, "empower")
	_place_upgraded(g5, Vector2i(6, 4), "plasma", 2, "storm")
	var e5 = _make_enemy(g5, "virus", Vector2i(6, 5), {"hp": 100.0, "remaining": 10.0})
	_clear_logs()
	g5.update(0.001)
	check(_count_events("hit") == 1 and approx(_events_of("hit")[0].amount, 19.0 * 1.40, 0.001), "[aura/chain] 连锁伤害用 eff.damage：19*1.40 = 26.6")


func _test_13d_aura_level_range() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	_start_clean_wave(g)
	g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "dendritic")
	var aura: Dictionary = g.towers[0]
	g.try_place_tower(Data.cell_center(Vector2i(8, 4)), "neutrophil")  # 距离 3 格 = 132
	var neu: Dictionary = g.towers[1]
	check(g.tower_effective_stats(neu).buffed == false, "[aura/lv] L1 光环范围 120：距离 132 不加成")
	check(g.upgrade_tower(aura, "empower"), "[aura/lv] 光环升 L2 强化")
	check(approx(g.tower_effective_stats(neu).range, 122.0) and g.tower_effective_stats(neu).buffed == false, "[aura/lv] L2 强化范围 130：距离 132 仍不加成")
	check(g.upgrade_tower(aura), "[aura/lv] 光环升 L3 强化")
	var eff: Dictionary = g.tower_effective_stats(neu)
	check(eff.buffed == true and approx(eff.damage, 11.0 * 1.40) and approx(eff.range, 122.0 * 1.22) and approx(eff.cooldown, 0.42), "[aura/lv] L3 强化范围 142：距离 132 进入光环 → 伤害 1.40× / 射程 1.22× / buffed=true", str(eff))
	check(approx(g.towers[0].range, 142.0) and approx(g.towers[0].damage, 0.0), "[aura/lv] 光环塔自身数值随升级更新（range 142, damage 0）")


# ── 14. 难度 / 模式 / 无尽波次 ──────────────────────────
func _test_14_difficulty_mode_waves() -> void:
	_test_14a_difficulty()
	_test_14b_wave_def()
	_test_14c_endless()


func _test_14a_difficulty() -> void:
	_clear_logs()
	var gm = _new_game(0, false)
	check(gm.state == "menu" and gm.difficulty_index == 1 and gm.difficulty == Data.DIFFICULTIES[1], "菜单默认 difficulty_index=1（normal）")
	check(gm.mode == "normal", "菜单默认 mode=normal")
	_clear_logs()
	gm.select_difficulty(0)
	check(gm.difficulty_index == 0 and gm.difficulty == Data.DIFFICULTIES[0] and gm.difficulty.key == "easy", "菜单 select_difficulty(0) 生效")
	gm.select_difficulty(2)
	check(gm.difficulty_index == 2 and gm.difficulty == Data.DIFFICULTIES[2] and gm.difficulty.key == "hard", "菜单 select_difficulty(2) 生效")
	check(sfx_log.is_empty() and events.is_empty(), "select_difficulty 不发信号")
	gm.select_difficulty(-1)
	gm.select_difficulty(3)
	gm.select_difficulty(99)
	check(gm.difficulty_index == 2 and gm.difficulty == Data.DIFFICULTIES[2], "select_difficulty 非法下标忽略")
	gm.select_mode("endless")
	check(gm.mode == "endless", "菜单 select_mode(\"endless\") 生效")
	check(sfx_log.is_empty() and events.is_empty(), "select_mode 不发信号")
	gm.select_mode("bogus")
	gm.select_mode("")
	check(gm.mode == "endless", "select_mode 非法值忽略")
	# 菜单选择后 start_game：easy 金币 +50
	gm.select_difficulty(0)
	gm.select_mode("normal")
	_clear_logs()
	gm.start_game(0)
	check(gm.difficulty_index == 0 and gm.difficulty == Data.DIFFICULTIES[0] and gm.mode == "normal", "start_game 保留所选难度/模式")
	check(gm.gold == 200, "easy 开局金币 = 150 + 50 = 200", "gold=%d" % gm.gold)
	# 游戏中 select_difficulty / select_mode 忽略
	gm.select_difficulty(2)
	gm.select_mode("endless")
	check(gm.difficulty_index == 0 and gm.difficulty == Data.DIFFICULTIES[0] and gm.mode == "normal", "非 menu 状态 select_difficulty/select_mode 忽略")
	# restart 保留难度与模式
	gm.restart()
	check(gm.difficulty_index == 0 and gm.mode == "normal" and gm.gold == 200, "restart 保留难度/模式，easy 金币仍 200")

	# easy 血量 ×0.85：同波同敌人对比 normal / hard
	var ge = _new_game(0, false)
	ge.select_difficulty(0)
	ge.start_game(0)
	ge.ready_timer = 0.0
	ge.call_next_wave()
	ge.update(0.0001)
	var ee: Dictionary = ge.enemies[0]
	check(ee.kind == "virus" and approx(ee.hp, 58.0 * 0.85) and approx(ee.max_hp, 58.0 * 0.85), "easy 敌人血量 ×0.85：virus max_hp = 49.3", "hp=%f" % ee.max_hp)
	check(ee.reward == 10, "easy reward_mult=1.0：reward=10")
	check(approx(ge._wave_hp_scale, 0.85), "easy _wave_hp_scale = 1.0 * 1.0 * 0.85")

	var gn = _new_game(0, false)
	gn.select_difficulty(1)
	gn.start_game(0)
	gn.ready_timer = 0.0
	gn.call_next_wave()
	gn.update(0.0001)
	var en: Dictionary = gn.enemies[0]
	check(gn.gold == 150 and approx(en.hp, 58.0) and en.reward == 10, "normal：金币 150、virus hp 58、reward 10")

	var gh = _new_game(0, false)
	gh.select_difficulty(2)
	gh.start_game(0)
	check(gh.gold == 150, "hard 开局金币 150（gold_add 0）")
	gh.ready_timer = 0.0
	gh.call_next_wave()
	check(approx(gh._wave_hp_scale, 1.30), "hard _wave_hp_scale = 1.0 * 1.0 * 1.30")
	gh.update(0.0001)
	var eh: Dictionary = gh.enemies[0]
	check(approx(eh.hp, 58.0 * 1.30) and approx(eh.max_hp, 75.4), "hard 敌人血量 ×1.30：virus max_hp = 75.4", "hp=%f" % eh.max_hp)
	check(eh.reward == 11, "hard 赏金 ×1.1：reward = round(10*1.1) = 11")
	gh.gold = 0
	gh.score = 0
	gh.stats.gold_earned = 0
	gh._damage(eh, 1000.0, null, true)
	check(gh.gold == 11 and gh.stats.gold_earned == 11 and gh.score == 110, "hard 击杀结算：金币 +11、gold_earned +11、score +110", "gold=%d score=%d" % [gh.gold, gh.score])
	# 难度 hp_mult 与地图 hp_mult 叠乘：hard on map 1 (1.12)
	var gm1 = _new_game(1, false)
	gm1.select_difficulty(2)
	gm1.start_game(1)
	gm1.ready_timer = 0.0
	gm1.call_next_wave()
	gm1.update(0.0001)
	var em: Dictionary = gm1.enemies[0]
	check(approx(em.hp, 58.0 * 1.12 * 1.30) and em.reward == 11, "hard × map1：hp = 58*1.12*1.30 = 84.448", "hp=%f" % em.hp)


func _test_14b_wave_def() -> void:
	check(Data.TOTAL_WAVES == 20 and Data.WAVES.size() == 20, "v13: TOTAL_WAVES == 20 且 WAVES 长度为 20")
	var prefix_ok := true
	for i in range(1, Data.TOTAL_WAVES + 1):
		var wd: Dictionary = Data.wave_def(i)
		if not approx(float(wd.hp_scale), float(Data.WAVES[i - 1].hp_scale)) or wd.groups != Data.WAVES[i - 1].groups:
			prefix_ok = false
	check(prefix_ok, "Data.wave_def(1..20) 的 hp_scale/groups 同原表 WAVES[0..19]")

	# 第 6/12/16/20 波 Boss 阶梯校验，其余波无 Boss
	var boss_waves: Array[int] = []
	for i in range(1, Data.TOTAL_WAVES + 1):
		var has_b := false
		for grp in Data.wave_def(i).groups:
			if str(grp.kind) == "boss":
				has_b = true
				break
		if has_b:
			boss_waves.append(i)
	check(boss_waves == [6, 12, 16, 20], "v13: 普通 20 波 Boss 阶梯为第 6/12/16/20 波", "got=%s" % str(boss_waves))

	# 1..30 波血量单调不降（含 W20 → W21 平滑衔接）
	var mono_ok := true
	var prev_hp: float = 0.0
	for i in range(1, 31):
		var cur_hp: float = float(Data.wave_def(i).hp_scale)
		if cur_hp < prev_hp:
			mono_ok = false
		prev_hp = cur_hp
	check(mono_ok, "v13: W1..W30 hp_scale 单调递增，W20→W21 无断崖跌落")

	var base20: float = float(Data.WAVES[Data.TOTAL_WAVES - 1].hp_scale)
	var tpl21: Dictionary = Data.WAVES[Data.ENDLESS_TEMPLATE_INDICES[0]]
	var w21: Dictionary = Data.wave_def(21)
	check(approx(float(w21.hp_scale), base20 * Data.ENDLESS_HP_GROWTH), "wave_def(21).hp_scale = W20(3.55) * 1.14")
	check(float(w21.hp_scale) > base20, "wave_def(21).hp_scale 严格大于第 20 波终局强度")
	check(w21.groups.size() == tpl21.groups.size(), "wave_def(21) 沿用后期模板 W13 组数（21 非 4 倍数，不追加 boss）")
	var w21_ok := true
	for gi in range(w21.groups.size()):
		var g21: Dictionary = w21.groups[gi]
		var gt: Dictionary = tpl21.groups[gi]
		if g21.kind != gt.kind or int(g21.count) != int(gt.count):
			w21_ok = false
		if not approx(float(g21.interval), maxf(0.18, float(gt.interval) * 0.97)):
			w21_ok = false
		if not approx(float(g21.gap), float(gt.gap)):
			w21_ok = false
	check(w21_ok, "wave_def(21) 各组 kind/count/gap 同 W13 模板，interval = template*0.97")

	var tpl24: Dictionary = Data.WAVES[Data.ENDLESS_TEMPLATE_INDICES[3]]
	var w24: Dictionary = Data.wave_def(24)
	check(approx(float(w24.hp_scale), base20 * pow(Data.ENDLESS_HP_GROWTH, 4.0)), "wave_def(24).hp_scale = W20 * 1.14^4")
	check(w24.groups.size() == tpl24.groups.size() + 1, "wave_def(24)（4 的倍数）追加 1 个 boss 组")
	var b24: Dictionary = w24.groups[w24.groups.size() - 1]
	check(b24.kind == "boss" and int(b24.count) == 3 + int(4 / 12) and approx(float(b24.interval), 1.4) and approx(float(b24.gap), 0.8), "wave_def(24) boss 组 count=3, interval=1.4, gap=0.8")
	check(approx(float(w24.groups[0].interval), float(tpl24.groups[0].interval) * pow(0.97, 4.0)), "wave_def(24) 模板组 interval = template * 0.97^4")

	var w32: Dictionary = Data.wave_def(32)
	check(approx(float(w32.hp_scale), base20 * pow(Data.ENDLESS_HP_GROWTH, 12.0)), "wave_def(32).hp_scale = W20 * 1.14^12")
	var b32: Dictionary = w32.groups[w32.groups.size() - 1]
	check(b32.kind == "boss" and int(b32.count) == 3 + int(12 / 12), "wave_def(32) boss count = 3 + int(12/12) = 4")

	# W30 (extra=10 → tpl idx 3 = W17, spore interval 0.22*0.97^10 = 0.162 → 钳到 0.18)
	var w30: Dictionary = Data.wave_def(30)
	var w30_spore: Dictionary = w30.groups[1]
	check(w30_spore.kind == "spore" and int(w30_spore.count) == 26 and approx(float(w30_spore.interval), 0.18), "wave_def(30) W17 模板 spore interval 0.22*0.97^10 被下限钳到 0.18", "interval=%f" % float(w30_spore.interval))
	check(approx(float(w30.hp_scale), base20 * pow(Data.ENDLESS_HP_GROWTH, 10.0)), "wave_def(30).hp_scale = W20 * 1.14^10")

	# get_wave_preview 0 基语义（负数 {}，>=20 返回无尽生成波）
	_clear_logs()
	var g = _new_game(0, true)
	check(g.get_wave_preview(-1).is_empty(), "get_wave_preview(-1) 返回 {}")
	check(approx(float(g.get_wave_preview(0).hp_scale), float(Data.WAVES[0].hp_scale)) and g.get_wave_preview(0).groups == Data.WAVES[0].groups and approx(float(g.get_wave_preview(19).hp_scale), float(Data.WAVES[19].hp_scale)) and g.get_wave_preview(19).groups == Data.WAVES[19].groups, "get_wave_preview(0/19) 的 hp_scale/groups 同 WAVES[0/19]")
	check(g.get_wave_preview(20) == Data.wave_def(21) and approx(float(g.get_wave_preview(20).hp_scale), base20 * Data.ENDLESS_HP_GROWTH), "get_wave_preview(20) 返回 Data.wave_def(21)")
	check(g.get_wave_preview(23) == Data.wave_def(24) and g.get_wave_preview(100) == Data.wave_def(101), "get_wave_preview(23/100) 返回对应无尽波定义")


func _test_14c_endless() -> void:
	_clear_logs()
	var p = _fresh_tmp_path("endless_flow")
	var g = _new_game(0, false, p)
	g.select_mode("endless")
	check(g.mode == "endless", "菜单 select_mode(endless) 生效")
	g.start_game(0)
	check(g.mode == "endless" and g.state == "ready" and g.gold == 150, "start_game 保留 endless 模式")
	g.select_mode("normal")
	check(g.mode == "endless", "非 menu 状态 select_mode 忽略")
	g.gold = 1000000
	_build_strong_lineup(g)
	# 直接打第 20 波
	g.state = "ready"
	g.wave = Data.TOTAL_WAVES - 1
	g.ready_timer = 0.0
	g.stats.kills = 0
	g.stats.leaks = 0
	g.stats.gold_earned = 0
	g.score = 0
	_clear_logs()
	check(g.call_next_wave() and g.wave == Data.TOTAL_WAVES, "无尽模式：跳到第 20 波")
	check(approx(g._wave_hp_scale, float(Data.WAVES[Data.TOTAL_WAVES - 1].hp_scale)), "第 20 波 _wave_hp_scale = 3.55")
	var guard := 0
	while g.state == "fighting" and guard < 80000:
		guard += 1
		g.update(0.05)
	check(g.state == "ready", "无尽模式打完第 20 波回到 ready（不是 won）", "state=%s guard=%d" % [g.state, guard])
	check(g.wave == Data.TOTAL_WAVES, "无尽模式清波后 wave 仍为 20")
	check(_count_events("won") == 0 and _count_events("lost") == 0, "无尽模式不发 won/lost 事件")
	check(_count_events("wave_clear") == 1 and _events_of("wave_clear")[0].wave == Data.TOTAL_WAVES, "无尽模式正常发 wave_clear{wave:20}")
	check(g.result.is_empty() and g.rating_stars == 0 and g.rating_grade == "" and g.state == "ready", "无尽模式未结算：result 空、评级 0/\"\"")
	check(approx(g.ready_timer, Data.AUTO_WAVE_DELAY), "无尽模式清波后 ready_timer = AUTO_WAVE_DELAY")
	check(g.score >= Data.SCORE_PER_WAVE * Data.TOTAL_WAVES, "第 20 波清波得分已计入（score >= 150*20）", "score=%d" % g.score)
	# 开第 21 波（平滑衔接无尽）
	var score_before_21: int = g.score
	_clear_logs()
	check(g.call_next_wave() and g.wave == 21, "无尽模式 call_next_wave 开第 21 波")
	check(g.state == "fighting", "第 21 波进入 fighting")
	var hp21: float = float(Data.wave_def(21).hp_scale)
	check(approx(g._wave_hp_scale, hp21), "第 21 波 _wave_hp_scale = wave_def(21).hp_scale", "scale=%f" % g._wave_hp_scale)
	check(_count_events("wave_start") == 1 and _events_of("wave_start")[0].wave == 21, "发 wave_start{wave:21}")
	check(_count_events("early_bonus") == 1 and _events_of("early_bonus")[0].amount == 13, "ready_timer=4.0 提前开第 21 波给提前奖励 13")
	var tpl21: Dictionary = Data.WAVES[Data.ENDLESS_TEMPLATE_INDICES[0]]
	var expected_q21: int = 0
	for grp in tpl21.groups:
		expected_q21 += int(grp.count)
	check(g.spawn_queue.size() == expected_q21, "第 21 波沿用后期模板 W13 总刷怪数 = %d" % expected_q21, "got=%d" % g.spawn_queue.size())
	check(g.spawn_queue[0].kind == str(tpl21.groups[0].kind) and approx(float(g.spawn_queue[0].delay), float(tpl21.groups[0].interval) * 0.97), "第 21 波首个刷怪间隔 = template*0.97", "delay=%f" % float(g.spawn_queue[0].delay))
	g.update(0.0001)
	check(g.enemies.size() == 1, "第 21 波刷出第一只敌人")
	var e21: Dictionary = g.enemies[0]
	var e21_base: Dictionary = Data.ENEMIES[str(tpl21.groups[0].kind)]
	check(e21.kind == str(tpl21.groups[0].kind) and approx(e21.hp, float(e21_base.hp) * hp21) and approx(e21.max_hp, float(e21_base.hp) * hp21), "第 21 波首怪血量按 W20*1.14 承接", "hp=%f" % e21.hp)
	check(approx(e21.speed, float(e21_base.speed) * (1.0 + Data.ENEMY_SPEED_PER_WAVE * 20.0)), "第 21 波速度按 wave=21 成长")
	check(g.score == score_before_21, "开第 21 波本身不加分")

	# 无尽模式自动开波（ready_timer 耗尽）→ wave 22
	g.state = "ready"
	g.wave = 21
	g.ready_timer = 0.0
	g.enemies.clear()
	g.spawn_queue.clear()
	_clear_logs()
	g.update(0.05)
	check(g.wave == 22 and g.state == "fighting", "无尽模式 ready 自动开下一波（wave 22）")
	check(_count_events("early_bonus") == 0, "自动开波无提前奖励")
	check(approx(g._wave_hp_scale, float(Data.wave_def(22).hp_scale)), "第 22 波 _wave_hp_scale = wave_def(22).hp_scale")


# ── 15. 得分 / 评级 / 最高分 ────────────────────────────
func _test_15_score_rating_highscores() -> void:
	_test_15a_score()
	_test_15b_normal_ratings()
	_test_15c_endless_ratings()
	_test_15d_highscores()


func _test_15a_score() -> void:
	_clear_logs()
	var g = _new_game(0, true, _fresh_tmp_path("score_calc"))
	check(g.score == 0, "开局 score = 0")
	g.gold = 100000
	g.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	_start_clean_wave(g)
	_clear_logs()
	var e1 = _make_enemy(g, "virus", Vector2i(5, 5), {"hp": 5.0, "remaining": 10.0})
	g.gold = 0
	g.score = 0
	g.stats.gold_earned = 0
	g.stats.kills = 0
	_clear_logs()
	g.update(0.001)
	check(g.stats.kills == 1 and g.gold == 10 + 23, "击杀病毒 +10 金币；第 1 波清波 +23")
	check(_count_events("wave_clear") == 1 and _events_of("wave_clear")[0].wave == 1, "清第 1 波发 wave_clear")
	check(g.score == 10 * Data.SCORE_PER_GOLD + Data.SCORE_PER_WAVE * 1, "score = 击杀 10*10 + 清波 150*1 = 250", "score=%d" % g.score)
	check(g.score == 250, "得分常量：SCORE_PER_GOLD=10, SCORE_PER_WAVE=150")
	check(g.highscores.is_empty(), "普通清波不写最高分（只结算时写）")
	# 第 2 波再清：击杀 +100、清波 +150*2=300
	var t0: Dictionary = g.towers[0]
	g.state = "ready"
	g.wave = 1
	g.ready_timer = 0.0
	check(g.call_next_wave() and g.wave == 2, "准备：开第 2 波")
	g.spawn_queue.clear()
	t0.cooldown = 0.0
	_make_enemy(g, "virus", Vector2i(5, 5), {"hp": 5.0, "remaining": 10.0})
	_clear_logs()
	g.update(0.001)
	check(_count_events("wave_clear") == 1 and _events_of("wave_clear")[0].wave == 2, "清第 2 波")
	check(g.score == 250 + 10 * 10 + 150 * 2, "score 累计 650（再 +击杀 100 + 清波 300）", "score=%d" % g.score)
	# 分裂子体 / 召唤物也按各自 reward * 10 计分
	var g2 = _new_game(0, true, _fresh_tmp_path("score_child"))
	g2.gold = 100000
	g2.try_place_tower(Data.cell_center(Vector2i(5, 4)), "killer_t")
	_start_clean_wave(g2)
	g2.score = 0
	g2.gold = 0
	var sp = _make_enemy(g2, "splitter", Vector2i(5, 5), {"hp": 5.0, "max_hp": 130.0, "remaining": 10.0})
	g2.update(0.001)
	check(g2.enemies.size() == 2 and g2.score == 20 * 10, "击杀分裂菌本身得分 20*10=200（子体尚未击杀）", "score=%d" % g2.score)
	var t2: Dictionary = g2.towers[0]
	t2.cooldown = 0.0
	var spore: Dictionary = g2.enemies[0]
	spore.hp = 1.0
	g2.update(0.001)
	check(g2.score == 20 * 10 + 6 * 10, "击杀分裂子体 spore 追加 6*10=60 分", "score=%d" % g2.score)


func _test_15b_normal_ratings() -> void:
	# leaks=0 → 3 星 S；leaks=2 → 3 星 A；leaks=3 边界 → 3 星 A；leaks=4 → 2 星 B；leaks=8 → 2 星 B；leaks=9 → 1 星 C
	var cases := [
		[0, 3, "S"],
		[2, 3, "A"],
		[3, 3, "A"],
		[4, 2, "B"],
		[8, 2, "B"],
		[9, 1, "C"],
	]
	for c in cases:
		var leaks: int = int(c[0])
		var expect_stars: int = int(c[1])
		var expect_grade: String = str(c[2])
		var g = _finish_normal_with_leaks(leaks, _fresh_tmp_path("rate_n_%d" % leaks))
		check(g.state == "won", "normal 通关（预设 leaks=%d）state == won" % leaks, "state=%s" % g.state)
		check(g.wave == Data.TOTAL_WAVES, "normal 通关 wave == 20")
		check(g.stats.leaks == leaks, "预设 leaks=%d 未被实战漏怪改变（强阵容零漏怪）" % leaks, "leaks=%d" % g.stats.leaks)
		check(g.rating_stars == expect_stars and g.rating_grade == expect_grade, "normal 胜利 leaks=%d → %d 星 %s" % [leaks, expect_stars, expect_grade], "got %d 星 %s" % [g.rating_stars, g.rating_grade])
		check(g.result.stars == expect_stars and g.result.grade == expect_grade and g.result.won == true, "result 星级/评级/won 与结算一致（leaks=%d）" % leaks)

	# 详细检查 leaks=0（S）的 result 字段完整性 + 最高分写入
	var p_s = _fresh_tmp_path("rate_detail")
	var gs = _finish_normal_with_leaks(0, p_s)
	check(gs.result.size() == 17, "result 恰好 17 个契约键", "size=%d keys=%s" % [gs.result.size(), str(gs.result.keys())])
	var req := ["score", "stars", "grade", "new_record", "best_score", "best_wave", "map_id", "map_name", "difficulty_key", "difficulty_name", "mode", "won", "time", "max_combo", "wave_log", "damage_by_tower", "mvp_tower"]
	var all_req := true
	for k in req:
		if not gs.result.has(k):
			all_req = false
	check(all_req, "result 包含全部 17 个字段")
	check(gs.result.score == gs.score and gs.score > 0, "result.score == 当前 score > 0", "score=%d" % gs.score)
	check(gs.result.stars == 3 and gs.result.grade == "S" and gs.result.won == true, "leaks=0 通关：3 星 S、won=true")
	check(gs.result.new_record == true and gs.result.best_score == gs.score and gs.result.best_wave == Data.TOTAL_WAVES, "首次记录：new_record=true, best_score=score, best_wave=20")
	check(gs.result.map_id == "petri" and gs.result.map_name == "培养皿", "result map_id/map_name 正确")
	check(gs.result.difficulty_key == "normal" and gs.result.difficulty_name == "普通", "result difficulty_key/difficulty_name 正确")
	check(gs.result.mode == "normal", "result.mode == normal")
	check(gs.rating_stars == 3 and gs.rating_grade == "S", "字段 rating_stars/rating_grade 与 result 同步")
	check(gs.highscores.has("petri|normal|normal") and gs.highscores["petri|normal|normal"] == {"score": gs.score, "wave": Data.TOTAL_WAVES, "stars": 3}, "highscores['petri|normal|normal'] 写入 {score, wave:20, stars:3}")
	check(gs.get_best("petri", "normal", "normal") == {"score": gs.score, "wave": Data.TOTAL_WAVES, "stars": 3}, "get_best 返回已保存记录")
	check(FileAccess.file_exists(p_s), "新纪录写入 highscores_path 文件")

	# 失败（normal）：1 星 C，result.won=false
	_clear_logs()
	var pf = _fresh_tmp_path("rate_fail")
	var gf = _new_game(0, false, pf)
	gf.start_game(0)
	_trigger_lost(gf, 4, 500)
	check(gf.state == "lost" and gf.rating_stars == 1 and gf.rating_grade == "C", "normal 失败 → 1 星 C")
	check(gf.result.won == false and gf.result.stars == 1 and gf.result.grade == "C" and gf.result.mode == "normal", "normal 失败 result.won=false / 1 星 C")
	check(gf.result.size() == 17 and gf.result.score == 500 and gf.result.new_record == true and gf.result.best_score == 500 and gf.result.best_wave == 4, "失败 result 字段齐全：score 500 / new_record / best 500/4")
	check(gf.result.map_id == "petri" and gf.result.map_name == "培养皿" and gf.result.difficulty_key == "normal" and gf.result.difficulty_name == "普通", "失败 result 的 map/difficulty 字段正确")
	check(gf.highscores["petri|normal|normal"] == {"score": 500, "wave": 4, "stars": 1}, "失败也按 score 写入最高分（key 含 map/difficulty/mode）")


func _test_15c_endless_ratings() -> void:
	# 无尽模式只可能 lost：按 wave 档位给星与 grade（TOTAL_WAVES+2=22 → B, +6=26 → A, +10=30 → S）
	var cases := [
		[21, 1, "C"],
		[22, 2, "B"],
		[25, 2, "B"],
		[26, 3, "A"],
		[29, 3, "A"],
		[30, 3, "S"],
		[40, 3, "S"],
	]
	for c in cases:
		var wv: int = int(c[0])
		var expect_stars: int = int(c[1])
		var expect_grade: String = str(c[2])
		var p = _fresh_tmp_path("rate_e_%d" % wv)
		var g = _new_game(0, false, p)
		g.select_mode("endless")
		g.start_game(0)
		_trigger_lost(g, wv, 100 + wv)
		check(g.state == "lost", "无尽模式 wave=%d 判负 → lost" % wv)
		check(g.rating_stars == expect_stars and g.rating_grade == expect_grade, "无尽 wave=%d → %d 星 %s" % [wv, expect_stars, expect_grade], "got %d 星 %s" % [g.rating_stars, g.rating_grade])
		check(g.result.mode == "endless" and g.result.won == false and g.result.stars == expect_stars and g.result.grade == expect_grade, "无尽 result.mode=endless / won=false / 星与评级正确（wave=%d）" % wv)
		check(g.result.score == 100 + wv and g.result.best_score == 100 + wv and g.result.best_wave == wv, "无尽 result.score/best_score/best_wave 正确（wave=%d）" % wv)
		check(g.highscores.has("petri|normal|endless") and g.highscores["petri|normal|endless"].wave == wv and g.highscores["petri|normal|endless"].stars == expect_stars, "无尽成绩写入 petri|normal|endless 键（wave=%d）" % wv)
		check(not g.highscores.has("petri|normal|normal"), "无尽成绩不污染 normal 模式键（wave=%d）" % wv)


func _test_15d_highscores() -> void:
	_clear_logs()
	var p = _fresh_tmp_path("hs_persist")
	var g1 = _new_game(0, false, p)
	check(g1.highscores.is_empty(), "最高分文件不存在时 highscores 为空字典，不报错")
	check(g1.get_best("petri", "normal", "normal") == {"score": 0, "wave": 0, "stars": 0}, "无记录 get_best 返回全 0 字典")
	g1.start_game(0)
	_trigger_lost(g1, 9, 888)
	check(g1.state == "lost" and g1.result.new_record == true, "首次记录 new_record == true")
	check(g1.result.best_score == 888 and g1.result.best_wave == 9, "首次记录 best_score=888, best_wave=9")
	check(g1.highscores["petri|normal|normal"] == {"score": 888, "wave": 9, "stars": 1}, "highscores 写入 petri|normal|normal 键")
	check(FileAccess.file_exists(p), "写档到 highscores_path 指向的文件")
	var best1: Dictionary = g1.get_best("petri", "normal", "normal")
	best1.score = 99999
	best1.wave = 99
	check(g1.get_best("petri", "normal", "normal").score == 888 and g1.get_best("petri", "normal", "normal").wave == 9, "get_best 返回副本，修改返回值不影响内部记录")

	# 同路径新实例读档（_load_highscores 走文件）→ 低分不覆盖
	var g2 = _new_game(0, false, p)
	check(g2.highscores.has("petri|normal|normal") and g2.highscores["petri|normal|normal"] == {"score": 888, "wave": 9, "stars": 1}, "新实例 _load_highscores 从文件读回记录")
	check(g2.get_best("petri", "normal", "normal") == {"score": 888, "wave": 9, "stars": 1}, "读档后 get_best 正确")
	g2.start_game(0)
	_trigger_lost(g2, 11, 500)
	check(g2.result.new_record == false and g2.result.best_score == 888 and g2.result.best_wave == 9, "同配置低分：new_record=false，best 保持 888/9")
	check(g2.highscores["petri|normal|normal"] == {"score": 888, "wave": 9, "stars": 1}, "低分不覆盖最高分")
	# 同分不算新纪录
	var g2b = _new_game(0, false, p)
	g2b.start_game(0)
	_trigger_lost(g2b, 12, 888)
	check(g2b.result.new_record == false and g2b.result.best_score == 888 and g2b.result.best_wave == 9, "同分不算新纪录（仅 score > prev_score）")
	# 更高分刷新
	var g2c = _new_game(0, false, p)
	g2c.start_game(0)
	_trigger_lost(g2c, 12, 999)
	check(g2c.result.new_record == true and g2c.result.best_score == 999 and g2c.result.best_wave == 12, "更高分刷新纪录 best 999/12")
	check(g2c.highscores["petri|normal|normal"] == {"score": 999, "wave": 12, "stars": 1}, "新高分写回")
	# 不同 difficulty 键独立
	var g3 = _new_game(0, false, p)
	g3.select_difficulty(0)
	g3.start_game(0)
	_trigger_lost(g3, 3, 100)
	check(g3.result.new_record == true and g3.result.best_score == 100 and g3.result.difficulty_key == "easy", "不同难度键独立：easy 首次记录 new_record=true")
	check(g3.get_best("petri", "easy", "normal") == {"score": 100, "wave": 3, "stars": 1}, "easy 键写入")
	check(g3.get_best("petri", "normal", "normal") == {"score": 999, "wave": 12, "stars": 1}, "easy 记录不影响 normal 键")
	# 不同 mode 键独立
	var g4 = _new_game(0, false, p)
	g4.select_mode("endless")
	g4.start_game(0)
	_trigger_lost(g4, 5, 200)
	check(g4.result.new_record == true and g4.result.mode == "endless" and g4.get_best("petri", "normal", "endless") == {"score": 200, "wave": 5, "stars": 1}, "不同 mode 键独立：petri|normal|endless 写入 200/5/1")
	check(g4.get_best("petri", "normal", "normal").score == 999, "endless 记录不影响 normal 键")
	# 不同 map 键独立
	var g5 = _new_game(1, false, p)
	g5.start_game(1)
	_trigger_lost(g5, 5, 300)
	check(g5.result.new_record == true and g5.result.map_id == "vessel" and g5.get_best("vessel", "normal", "normal") == {"score": 300, "wave": 5, "stars": 1}, "不同 map 键独立：vessel|normal|normal 写入 300/5/1")
	check(g5.get_best("petri", "normal", "normal").score == 999, "vessel 记录不影响 petri 键")
	check(g5.get_best("vessel", "hard", "endless") == {"score": 0, "wave": 0, "stars": 0}, "未记录的键返回全 0")

	# 损坏 / 类型不对的文件容错
	var p_bad = _fresh_tmp_path("hs_bad")
	var fw = FileAccess.open(p_bad, FileAccess.WRITE)
	fw.store_string("{not valid json!!")
	fw.close()
	var gb = _new_game(0, false, p_bad)
	check(gb.highscores.is_empty() and gb.difficulty_index == 1 and gb.state == "menu", "损坏 JSON 文件 → highscores 空字典不报错")
	var p_arr = _fresh_tmp_path("hs_arr")
	fw = FileAccess.open(p_arr, FileAccess.WRITE)
	fw.store_string("[1, 2, 3]")
	fw.close()
	var gba = _new_game(0, false, p_arr)
	check(gba.highscores.is_empty(), "JSON 根不是对象 → highscores 空字典")
	var p_badval = _fresh_tmp_path("hs_badval")
	fw = FileAccess.open(p_badval, FileAccess.WRITE)
	fw.store_string("{\"petri|normal|normal\": \"oops\", \"petri|hard|normal\": {\"score\": \"abc\", \"wave\": [], \"stars\": null}, \"petri|easy|normal\": {\"score\": 12.0, \"wave\": 3.0, \"stars\": 2.0}}")
	fw.close()
	var gbv = _new_game(0, false, p_badval)
	check(gbv.highscores.size() == 1 and gbv.get_best("petri", "easy", "normal") == {"score": 12, "wave": 3, "stars": 2}, "类型不对的条目被忽略，合法条目正常读入（12/3/2）", str(gbv.highscores))
	check(gbv.get_best("petri", "normal", "normal") == {"score": 0, "wave": 0, "stars": 0} and gbv.get_best("petri", "hard", "normal") == {"score": 0, "wave": 0, "stars": 0}, "坏条目对应 get_best 返回全 0")
	# 写档失败静默容错
	gbv.highscores_path = "/nonexistent_dir_cellfield_xyz/nope.json"
	gbv.start_game(0)
	_trigger_lost(gbv, 1, 1)
	check(gbv.state == "lost" and gbv.result.new_record == true and gbv.result.best_score == 1, "写档路径不可写时静默容错：结算仍正常完成")


# ── 16. back_to_menu / 菜单切换 / 4 图 ──────────────────
func _test_16_back_to_menu_maps() -> void:
	_clear_logs()
	var p = _fresh_tmp_path("btm")
	var g = _new_game(2, false, p)
	g.select_difficulty(0)
	g.select_mode("endless")
	g.start_game(2)
	check(g.map_index == 2 and g.difficulty_index == 0 and g.mode == "endless", "准备：map=2, easy, endless")
	g.gold = 5000
	g.try_place_tower(Data.cell_center(Vector2i(3, 0)), "neutrophil")
	_trigger_lost(g, 4, 321)
	check(g.state == "lost" and g.rating_stars > 0 and not g.result.is_empty(), "准备：已结算 lost（带评级与 result）")
	check(g.highscores.has("marrow|easy|endless"), "准备：已写入 marrow|easy|endless 最高分")
	_clear_logs()
	g.back_to_menu()
	check(g.state == "menu" and g.paused == false and g.speed == 1.0, "back_to_menu → state=menu / 未暂停 / 1x")
	check(g.map_index == 2 and g.map == Data.MAPS[2], "back_to_menu 保留 map_index/map（2）")
	check(g.difficulty_index == 0 and g.difficulty == Data.DIFFICULTIES[0], "back_to_menu 保留 difficulty_index/difficulty（easy）")
	check(g.mode == "endless", "back_to_menu 保留 mode（endless）")
	check(g.gold == int(Data.MAPS[2].start_gold) and g.health == Data.MAX_HEALTH, "back_to_menu 重置 gold=map.start_gold / health 满")
	check(g.wave == 0 and g.ready_timer == 0.0, "back_to_menu 重置 wave=0 / ready_timer=0")
	check(g.score == 0 and g.rating_stars == 0 and g.rating_grade == "" and g.result.is_empty(), "back_to_menu 清空 score/rating/result")
	check(g.enemies.is_empty() and g.towers.is_empty() and g.spawn_queue.is_empty() and g.zones.is_empty(), "back_to_menu 清空 enemies/towers/spawn_queue/zones")
	check(g.stats.kills == 0 and g.stats.gold_earned == 0 and g.stats.towers_built == 0 and g.stats.damage_dealt == 0.0 and g.stats.leaks == 0, "back_to_menu 重置 stats")
	check(g._next_id == 1 and approx(g._wave_hp_scale, 1.0) and approx(g._dot_timer, 0.0) and approx(g.spawn_timer, 0.0), "back_to_menu 重置内部状态")
	check(_route_valid(g) and g.route[0] == Data.MAPS[2].entry and g.route[g.route.size() - 1] == Data.MAPS[2].exit, "back_to_menu 重建流场与 route（对应地图 2）")
	check(_count_events("restart") == 1 and _events_of("restart")[0].is_empty(), "back_to_menu 发 restart 事件（空 payload）")
	check(g.highscores.has("marrow|easy|endless"), "back_to_menu 不清空 highscores")
	# 回菜单后重新选择均生效
	g.select_map(0)
	check(g.map_index == 0 and g.map == Data.MAPS[0], "回菜单后 select_map(0) 生效")
	g.select_difficulty(1)
	check(g.difficulty_index == 1 and g.difficulty == Data.DIFFICULTIES[1], "回菜单后 select_difficulty(1) 生效")
	g.select_mode("normal")
	check(g.mode == "normal", "回菜单后 select_mode(\"normal\") 生效")
	_clear_logs()
	g.update(1.0)
	check(g.state == "menu" and g.ready_timer == 0.0 and events.is_empty(), "菜单状态 update 空操作")
	_clear_logs()
	g.start_game()
	check(g.map_index == 0 and g.difficulty_index == 1 and g.mode == "normal", "菜单选择后 start_game() 使用新配置")
	check(g.gold == int(Data.MAPS[0].start_gold) and g.state == "ready", "normal 新开局 gold=150, state=ready")
	check(_route_valid(g) and g.route.size() == 25, "新开局 route 为 map0 直线 25 格")
	# 第 4 张地图（淋巴结要塞）：菜单可选、开局后可用、route 合法
	g.back_to_menu()
	g.select_map(3)
	check(g.map_index == 3 and g.map == Data.MAPS[3] and g.map.id == "lymph", "菜单选择第 4 张地图 lymph")
	check(_route_valid(g) and g.route.size() > 25 and g.route[0] == Data.MAPS[3].entry and g.route[g.route.size() - 1] == Data.MAPS[3].exit, "lymph 初始 route 合法且因滤泡屏障绕行（> 25 格）", "size=%d" % g.route.size())
	_clear_logs()
	g.start_game()
	check(g.map_index == 3 and g.state == "ready" and g.gold == int(Data.MAPS[3].start_gold) and _route_valid(g), "start_game() 在 lymph 开局成功，restart 已发")
	check(_count_events("restart") == 1, "back_to_menu + start_game 各自发 restart")
	# 第 4 张地图实际可放塔 / 刷怪（轻量冒烟）
	g.gold = 50000
	check(g.try_place_tower(Data.cell_center(Vector2i(2, 1)), "neutrophil"), "lymph 上可放塔")
	g.ready_timer = 0.0
	check(g.call_next_wave() and g.wave == 1, "lymph 上可开第 1 波")
	g.update(0.0001)
	check(g.enemies.size() == 1 and approx(g.enemies[0].max_hp, 58.0 * float(Data.MAPS[3].hp_mult)), "lymph 第 1 波 virus max_hp = 58 * 1.38 = 80.04", "max_hp=%f" % g.enemies[0].max_hp)
	check(g.enemies[0].kind == "virus" and g.enemies[0].cell == Vector2i(0, 0), "lymph 第 1 波从入口 (0,0) 刷出")
	check(g.enemies[0].reward == int(round(10.0 * float(Data.MAPS[3].gold_mult))), "lymph 赏金 round(10*1.15) = 12")


# ════════════════════════════════════════════════════════
# v4 新增测试：变异 / 迷宫可见化 / 结算数据
# ════════════════════════════════════════════════════════

func _test_17_v4_mutations() -> void:
	_clear_logs()
	# 变异轮转确定性（普通 1..20：1-2 无；3-20 恰好完整 3 轮 6 种变异）
	var expect_normal := [
		"", "",
		"armored", "insulated", "swift", "frenzy", "regen", "split_boost",
		"armored", "insulated", "swift", "frenzy", "regen", "split_boost",
		"armored", "insulated", "swift", "frenzy", "regen", "split_boost",
	]
	var rot_ok := true
	for i in range(1, Data.TOTAL_WAVES + 1):
		var wd: Dictionary = Data.wave_def(i)
		if Data.mutation_for_wave(i) != expect_normal[i - 1] or str(wd.mutation) != expect_normal[i - 1]:
			rot_ok = false
		if expect_normal[i - 1] == "":
			if not wd.mutation_info.is_empty():
				rot_ok = false
		elif str(wd.mutation_info.get("key", "")) != expect_normal[i - 1]:
			rot_ok = false
	check(rot_ok, "普通 1..20 波变异轮转：1-2 无 → 3 轮完整 甲壳/隔热/迅捷/狂化/再生/增殖")
	# 无尽模式同规则（21..32：26/32 波落到含分裂菌的 W19 模板，完整 6 变异循环）
	var expect_endless := [
		"armored", "insulated", "swift", "frenzy", "regen", "split_boost",
		"armored", "insulated", "swift", "frenzy", "regen", "split_boost",
	]
	var rot_e_ok := true
	for i in range(21, 33):
		if Data.mutation_for_wave(i) != expect_endless[i - 21] or str(Data.wave_def(i).mutation) != expect_endless[i - 21]:
			rot_e_ok = false
	check(rot_e_ok, "无尽 21..32 波变异轮转确定：2 轮完整 6 变异（26/32 波均含分裂菌→增殖）")
	check(Data.mutation_for_wave(0) == "" and Data.mutation_for_wave(-3) == "", "mutation_for_wave(<=0) 返回空")
	check(Data.mutation_applies("split_boost", "splitter") and not Data.mutation_applies("split_boost", "spore") and not Data.mutation_applies("split_boost", "virus"), "split_boost 只作用于 splitter")
	check(Data.mutation_applies("armored", "virus") and Data.mutation_applies("armored", "boss") and not Data.mutation_applies("", "virus") and not Data.mutation_applies("bogus", "virus"), "applies_to 为空 = 全体；未知/空 key 不生效")

	# 开局/重启清空变异；第 1 波无变异、无 mutation 音效
	var g0 = _new_game(0, true)
	check(g0.wave_mutation == "" and g0.wave_mutation_info.is_empty(), "开局 wave_mutation 为空、info 为 {}")
	_clear_logs()
	check(g0.call_next_wave() and g0.wave == 1, "准备：开第 1 波")
	var ws1: Dictionary = _events_of("wave_start")[0]
	check(g0.wave_mutation == "" and ws1.mutation == "" and _count_sfx("mutation") == 0, "第 1 波无变异：wave_start.mutation 为空、不发 mutation 音效")
	# 跳到第 3 波：甲壳硬化
	g0.spawn_queue.clear(); g0.enemies.clear(); g0.state = "ready"; g0.wave = 2; g0.ready_timer = 0.0
	_clear_logs()
	check(g0.call_next_wave() and g0.wave == 3, "准备：跳到第 3 波")
	check(g0.wave_mutation == "armored" and str(g0.wave_mutation_info.get("key", "")) == "armored" and str(g0.wave_mutation_info.get("name", "")) == "甲壳硬化", "第 3 波 wave_mutation=armored 且 info 指向 MUTATIONS.armored")
	check(_events_of("wave_start")[0].mutation == "armored", "wave_start 事件带 mutation=armored")
	check(_count_sfx("mutation") == 1 and _count_sfx("wave_start") == 1, "有变异波播 wave_start + mutation 音效")
	# 第 3 波生成敌人带 mutation 标记
	g0.spawn_queue.clear()
	g0._spawn_from_queue("virus")
	g0._spawn_from_queue("bacteria")
	var ev: Dictionary = g0.enemies[0]
	var eb: Dictionary = g0.enemies[1]
	check(ev.mutation == "armored" and eb.mutation == "armored", "甲壳波生成的 virus/bacteria 带 mutation=armored（applies_to 空=全体）")
	check(ev.has("frenzy") and not ev.frenzy and approx(float(ev.regen_pause), 0.0), "新敌人字段 frenzy=false / regen_pause=0")
	# 第 8 波 split_boost 只标记分裂菌本体
	g0.state = "ready"; g0.wave = 7; g0.ready_timer = 0.0; g0.enemies.clear(); g0.spawn_queue.clear()
	check(g0.call_next_wave() and g0.wave == 8 and g0.wave_mutation == "split_boost", "准备：第 8 波 split_boost")
	g0.spawn_queue.clear()
	g0._spawn_from_queue("splitter")
	g0._spawn_from_queue("spore")
	check(g0.enemies[0].mutation == "split_boost" and g0.enemies[1].mutation == "", "split_boost 只挂分裂菌本体，孢子无变异标记")
	# 回菜单清空变异
	g0.back_to_menu()
	check(g0.wave_mutation == "" and g0.wave_mutation_info.is_empty(), "back_to_menu 清空 wave_mutation/info")

	# 迅捷：生成移速 ×1.28；减速减半
	g0.wave_mutation = "swift"; g0.wave = 1; g0.enemies.clear(); g0.spawn_queue.clear()
	g0._spawn_from_queue("virus")
	check(approx(float(g0.enemies[0].speed), 62.0 * 1.28), "迅捷：virus 生成速度 62*1.28=79.36")
	var gs = _new_game(0, true)
	_start_clean_wave(gs)
	var es = _make_enemy(gs, "virus", Vector2i(0, 5), {"speed": 100.0, "mutation": "swift", "remaining": 24.0})
	es.slow_timer = 1.0
	es.slow_factor = 0.5
	gs.update(0.1)
	check(approx(es.progress, 100.0 * (1.0 - 0.5 * 0.5) * 0.1), "迅捷：减速 0.5 减半为 0.25 → 速度 75，0.1s 走 7.5px", "progress=%f" % es.progress)
	check(approx(es.slow_factor, 0.5) and es.slow_timer > 0.0, "迅捷不修改 enemy.slow_factor 本身")
	var gn = _new_game(0, true)
	_start_clean_wave(gn)
	var en = _make_enemy(gn, "virus", Vector2i(0, 5), {"speed": 100.0, "remaining": 24.0})
	en.slow_timer = 1.0
	en.slow_factor = 0.5
	gn.update(0.1)
	check(approx(en.progress, 100.0 * 0.5 * 0.1), "无变异：同条件减速 0.5 → 速度 50，0.1s 走 5px")

	# 甲壳硬化 / 隔热膜：直伤与 DoT 倍率（先乘脆弱）
	var gd = _new_game(0, true)
	var ea = _make_enemy(gd, "virus", Vector2i(5, 5), {"mutation": "armored", "hp": 100.0, "max_hp": 100.0})
	gd._damage(ea, 20.0, null, false)
	check(approx(ea.hp, 85.0), "甲壳硬化：直接伤害 20 → 15（×0.75）", "hp=%f" % ea.hp)
	gd._damage(ea, 20.0, null, true)
	check(approx(ea.hp, 65.0), "甲壳硬化：持续伤害 20 不受影响", "hp=%f" % ea.hp)
	var ei = _make_enemy(gd, "virus", Vector2i(5, 5), {"mutation": "insulated", "hp": 100.0, "max_hp": 100.0})
	gd._damage(ei, 20.0, null, false)
	check(approx(ei.hp, 80.0), "隔热膜：直接伤害 20 不受影响", "hp=%f" % ei.hp)
	gd._damage(ei, 20.0, null, true)
	check(approx(ei.hp, 72.0), "隔热膜：持续伤害 20 → 8（×0.40）", "hp=%f" % ei.hp)
	var evul = _make_enemy(gd, "virus", Vector2i(5, 5), {"mutation": "armored", "hp": 100.0, "max_hp": 100.0})
	evul.vulnerable_timer = 1.0
	evul.vulnerable_bonus = 0.5
	gd._damage(evul, 20.0, null, false)
	check(approx(evul.hp, 77.5), "甲壳 + 脆弱：20*1.5*0.75 = 22.5 → hp 77.5", "hp=%f" % evul.hp)
	var esh = _make_enemy(gd, "virus", Vector2i(5, 5), {"mutation": "armored", "hp": 100.0, "max_hp": 100.0, "shield": 10.0})
	gd._damage(esh, 20.0, null, false)
	check(approx(esh.shield, 0.0) and approx(esh.hp, 95.0), "甲壳 + 护盾：先按 15 吸收护盾 10，剩余 5 扣血", "shield=%f hp=%f" % [esh.shield, esh.hp])
	var ez = _make_enemy(gd, "virus", Vector2i(5, 5), {"hp": 100.0, "max_hp": 100.0})
	gd._damage(ez, 20.0, null, false)
	check(approx(ez.hp, 80.0), "无变异：直接伤害 20 原样扣血", "hp=%f" % ez.hp)

	# 狂化：hp/max_hp <= 0.5 时移速 ×1.45；Boss 狂暴与狂化不叠乘
	var gf = _new_game(0, true)
	_start_clean_wave(gf)
	var ef = _make_enemy(gf, "virus", Vector2i(0, 5), {"speed": 100.0, "mutation": "frenzy", "hp": 50.0, "max_hp": 100.0})
	gf.update(0.1)
	check(ef.frenzy and approx(ef.progress, 100.0 * 1.45 * 0.1), "狂化：50% 血触发移速 ×1.45，0.1s 走 14.5px", "frenzy=%s progress=%f" % [str(ef.frenzy), ef.progress])
	ef.hp = 60.0
	gf.update(0.1)
	check(not ef.frenzy and approx(ef.progress, 14.5 + 100.0 * 0.1), "狂化：回到 60% 血解除，速度恢复 100", "frenzy=%s progress=%f" % [str(ef.frenzy), ef.progress])
	var gb = _new_game(0, true)
	_start_clean_wave(gb)
	var eboss = _make_enemy(gb, "boss", Vector2i(0, 5), {"speed": 100.0, "mutation": "frenzy", "hp": 25.0, "max_hp": 100.0, "shield": 0.0})
	gb.update(0.1)
	check(eboss.enraged and eboss.frenzy, "Boss 25% 血：狂暴与狂化同时触发（enraged=true, frenzy=true）")
	check(approx(eboss.progress, 100.0 * 1.45 * 0.1), "Boss 狂暴 1.45 与狂化 1.45 取较大倍率不叠乘（0.1s 走 14.5px）", "progress=%f" % eboss.progress)

	# 再生：受伤暂停 1.5s；每秒回 1.5% 最大生命；计入战斗 dt；不增加 damage_dealt
	var gr = _new_game(0, true)
	_start_clean_wave(gr)
	var er = _make_enemy(gr, "virus", Vector2i(0, 5), {"mutation": "regen", "hp": 50.0, "max_hp": 100.0})
	gr.stats.damage_dealt = 0.0
	gr._damage(er, 10.0, null, true)
	check(approx(er.hp, 40.0) and approx(float(er.regen_pause), 1.5), "再生：受伤后 hp=40、regen_pause=1.5", "pause=%f" % float(er.regen_pause))
	gr.update(1.0)
	check(approx(er.hp, 40.0) and approx(float(er.regen_pause), 0.5), "再生：暂停 1.0s 后仍不回血（regen_pause=0.5）", "hp=%f pause=%f" % [er.hp, float(er.regen_pause)])
	gr.update(0.4)
	check(approx(er.hp, 40.0), "再生：暂停 1.4s 后仍不回血", "hp=%f" % er.hp)
	gr.update(0.1)
	check(approx(er.hp, 40.15) and approx(float(er.regen_pause), 0.0), "再生：1.5s 到点当帧开始回血 +100*1.5%*0.1=0.15", "hp=%f" % er.hp)
	gr.update(1.0)
	check(approx(er.hp, 41.65), "再生：健康 1s 回血 +1.5 → 41.65", "hp=%f" % er.hp)
	check(approx(gr.stats.damage_dealt, 10.0), "再生回血不计入 damage_dealt")
	gr.speed = 2.0
	gr.update(0.5)
	check(approx(er.hp, 43.15), "再生：倍速 2x 下 update(0.5) 用战斗 dt=1.0 回血 +1.5", "hp=%f" % er.hp)
	er.hp = 99.5
	er.regen_pause = 0.0
	gr.speed = 1.0
	gr.update(1.0)
	check(approx(er.hp, 100.0), "再生：回血不超过 max_hp", "hp=%f" % er.hp)
	var ers = _new_game(0, true)
	_start_clean_wave(ers)
	var eshield = _make_enemy(ers, "virus", Vector2i(0, 5), {"mutation": "regen", "hp": 40.0, "max_hp": 100.0, "shield": 20.0})
	ers._damage(eshield, 10.0, null, false)
	check(approx(eshield.hp, 40.0) and approx(eshield.shield, 10.0) and approx(float(eshield.regen_pause), 1.5), "再生：全被护盾吸收也算受伤 → 暂停 1.5s", "pause=%f" % float(eshield.regen_pause))
	var er2 = _make_enemy(gr, "virus", Vector2i(10, 5), {"mutation": "regen", "hp": 99.9, "max_hp": 100.0})
	gr.update(0.1)
	check(approx(er2.hp, 100.0), "再生：暂停 0 时每帧自然回血，钳到 max_hp", "hp=%f" % er2.hp)

	# 增殖：分裂菌死亡分裂 4 只孢子（hp_ratio 1.0），子体移速 ×1.15；子体无变异标记
	var gsp = _new_game(0, true)
	_start_clean_wave(gsp)
	gsp.wave_mutation = "split_boost"
	var esp = _make_enemy(gsp, "splitter", Vector2i(5, 5), {"mutation": "split_boost", "hp": 5.0, "max_hp": 130.0, "remaining": 10.0, "progress": 10.0})
	gsp._damage(esp, 1000.0, null, false)
	check(gsp.enemies.size() == 4, "增殖：分裂菌死亡生成 4 只孢子", "size=%d" % gsp.enemies.size())
	var sp_ok := true
	for c in gsp.enemies:
		if c.kind != "spore" or not approx(float(c.hp), 26.0) or not approx(float(c.max_hp), 26.0):
			sp_ok = false
		if not approx(float(c.speed), 98.0 * 1.15):
			sp_ok = false
		if c.mutation != "" or not c.has("frenzy") or not c.has("regen_pause"):
			sp_ok = false
	check(sp_ok, "增殖子体：4 只 spore，hp=26*1.0、speed=98*1.15=112.7、mutation 为空")
	# 旧存档缺字段容错：update 初始化安全
	var old_enemy = _make_enemy(gsp, "virus", Vector2i(10, 5), {"speed": 10.0})
	old_enemy.erase("mutation")
	old_enemy.erase("frenzy")
	old_enemy.erase("regen_pause")
	gsp.update(0.01)
	check(old_enemy.has("mutation") and old_enemy.has("frenzy") and old_enemy.has("regen_pause"), "缺失变异字段的旧敌人 update 后补全默认值")


func _test_18_v4_maze_route() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	check(approx(g.route_base, 24.0) and approx(g.route_length, 24.0) and approx(g.route_ratio, 1.0) and approx(g.route_gold_bonus, 0.0), "map0 初始：route_base=24, length=24, ratio=1, bonus=0")
	# 预览放塔：单格障碍（最优绕行 24+2*(sqrt2-1)≈24.8284）
	var p1: Dictionary = g.preview_route_stats(Vector2i(5, 5), false)
	check(p1.valid and approx(float(p1.length), 24.828427, 0.001) and approx(float(p1.length) / 24.0, float(p1.ratio), 0.0001) and approx(float(p1.bonus), 0.0) and approx(float(p1.delta_length), 0.828427, 0.001) and approx(float(p1.delta_bonus), 0.0), "预览在 (5,5) 放塔：length≈24.8284 (+0.8284), ratio≈1.0345, bonus 0（绕行<10%）", str(p1))
	var pinv: Dictionary = g.preview_route_stats(Vector2i(-1, 0), false)
	check(not pinv.valid and approx(float(pinv.length), 0.0) and approx(float(pinv.ratio), 0.0) and approx(float(pinv.bonus), 0.0) and approx(float(pinv.delta_length), 0.0) and approx(float(pinv.delta_bonus), 0.0), "预览越界格 → valid=false 且数值全 0")
	var pblock: Dictionary = g.preview_route_stats(Vector2i(7, 2), false)
	check(not pblock.valid, "预览已存在的障碍格 (7,2) → valid=false")
	var pent: Dictionary = g.preview_route_stats(Vector2i(0, 5), false)
	check(not pent.valid, "预览入口格 → valid=false")
	var prem: Dictionary = g.preview_route_stats(Vector2i(5, 5), true)
	check(not prem.valid, "预览拆无塔格 → valid=false")
	# 实际放塔后指标更新
	g.gold = 10000
	check(g.try_place_tower(Data.cell_center(Vector2i(5, 5)), "neutrophil"), "在 (5,5) 放塔")
	check(approx(g.route_length, 24.828427, 0.001) and approx(g.route_length / 24.0, g.route_ratio, 0.0001) and approx(g.route_gold_bonus, 0.0), "放塔后 route_length≈24.8284, ratio≈1.0345, bonus=0")
	# 预览拆塔恢复直线
	var pr: Dictionary = g.preview_route_stats(Vector2i(5, 5), true)
	check(pr.valid and approx(float(pr.length), 24.0, 0.001) and approx(float(pr.delta_length), -0.828427, 0.001) and approx(float(pr.ratio), 1.0, 0.0001) and approx(float(pr.bonus), 0.0) and approx(float(pr.delta_bonus), 0.0), "预览拆 (5,5)：length 24, delta_length≈-0.8284, bonus=0", str(pr))
	g.sell_tower(g.towers[0])
	check(approx(g.route_length, 24.0) and approx(g.route_ratio, 1.0) and approx(g.route_gold_bonus, 0.0), "卖塔后 route_length 回到 24, ratio=1, bonus=0")

	# 放塔变长 / 预览与实放一致 / 绕行超阈值出现金币加成：竖墙 (5,3..6) + 预览补 (5,7)
	var g2 = _new_game(0, true)
	g2.gold = 10000
	for c in [Vector2i(5, 5), Vector2i(5, 4), Vector2i(5, 6), Vector2i(5, 3)]:
		check(g2.try_place_tower(Data.cell_center(c), "neutrophil"), "竖墙放塔 %s" % str(c))
	check(approx(g2.route_length, 25.656854, 0.001) and approx(g2.route_gold_bonus, 0.0), "竖墙 4 塔后 route_length≈25.6569, bonus=0")
	var p2: Dictionary = g2.preview_route_stats(Vector2i(5, 7), false)
	var bonus_add: float = Data.route_gold_bonus_for_ratio(27.071068 / 24.0)
	check(p2.valid and approx(float(p2.length), 27.071068, 0.001) and approx(float(p2.delta_length), 1.414214, 0.001) and approx(float(p2.bonus), bonus_add, 0.0001) and approx(float(p2.delta_bonus), bonus_add, 0.0001), "预览补 (5,7)：length≈27.0711 (+1.4142), bonus≈0.00979", str(p2))
	check(g2.try_place_tower(Data.cell_center(Vector2i(5, 7)), "neutrophil"), "在 (5,7) 再放塔")
	check(approx(g2.route_length, 27.071068, 0.001) and approx(g2.route_ratio, 27.071068 / 24.0, 0.0001) and approx(g2.route_gold_bonus, bonus_add, 0.0001), "实放 (5,7) 后 route_length/ratio/bonus 与预览一致")
	# 入口被围死 → 不可达 valid=false
	var gt = _new_game(0, true)
	gt.gold = 10000
	check(gt.try_place_tower(Data.cell_center(Vector2i(0, 4)), "neutrophil"), "放置 (0,4)")
	check(gt.try_place_tower(Data.cell_center(Vector2i(1, 5)), "neutrophil"), "放置 (1,5)")
	var pdead: Dictionary = gt.preview_route_stats(Vector2i(0, 6), false)
	check(not pdead.valid and approx(float(pdead.length), 0.0) and approx(float(pdead.bonus), 0.0) and approx(float(pdead.delta_length), 0.0), "预览堵死入口最后一格 → valid=false 且数值 0", str(pdead))
	check(gt.place_block_reason(Data.cell_center(Vector2i(0, 6)), "neutrophil") == "path", "实际在 (0,6) 放塔被 path 拒绝")
	# 金币加成公式边界与上限
	check(approx(Data.route_gold_bonus_for_ratio(1.0), 0.0) and approx(Data.route_gold_bonus_for_ratio(1.10), 0.0) and approx(Data.route_gold_bonus_for_ratio(1.5), 0.14) and approx(Data.route_gold_bonus_for_ratio(10.0), 0.40), "route_gold_bonus_for_ratio：<1.10=0，1.5→0.14，超上限钳 0.40")
	# 蛇形墙 → 绕行触发加成上限；击杀金币按加成结算
	var gm = _new_game(0, true)
	gm.gold = 100000
	var walls: Array = []
	for r in range(0, 10):
		walls.append(Vector2i(6, r))
	for r in range(1, 11):
		walls.append(Vector2i(12, r))
	for r in range(0, 10):
		walls.append(Vector2i(18, r))
	for r in range(1, 11):
		walls.append(Vector2i(22, r))
	var placed_walls := 0
	for wc in walls:
		if gm.try_place_tower(Data.cell_center(wc), "neutrophil"):
			placed_walls += 1
	check(placed_walls == walls.size(), "蛇形墙 %d 座塔全部放置成功" % walls.size(), "placed=%d" % placed_walls)
	check(gm.route_ratio > 2.24 and approx(gm.route_gold_bonus, 0.40), "长迷宫绕行触发金币加成上限 0.40", "ratio=%f bonus=%f length=%f" % [gm.route_ratio, gm.route_gold_bonus, gm.route_length])
	check(approx(gm.route_length, gm.route_ratio * gm.route_base), "route_ratio = route_length / route_base")
	gm.state = "ready"; gm.wave = 0; gm.ready_timer = 0.0
	gm.call_next_wave(); gm.spawn_queue.clear(); gm.enemies.clear()
	var ek = _make_enemy(gm, "virus", Vector2i(1, 5), {"hp": 1.0, "max_hp": 10.0})
	gm.gold = 0; gm.score = 0; gm.stats.gold_earned = 0
	_clear_logs()
	gm._damage(ek, 1000.0, null, false)
	check(gm.gold == 14 and gm.stats.gold_earned == 14 and gm.score == 140, "加成上限击杀 virus：基础 10 → 14 金、score +140", "gold=%d score=%d" % [gm.gold, gm.score])
	check(ek.reward == 10, "enemy.reward 仍存基础赏金 10")
	check(_events_of("kill")[0].get("gold", -1) == 14 and _events_of("kill")[0].reward == 10, "kill 事件 gold=14、reward=10")

	# 预览路线与真实落塔路线严格一致（含骨髓禁区等长最短路平手场景，不出现预览虚线与真实落塔路线不一致）
	var gp = _new_game(2, true) # map 2 = marrow（骨髓禁区）
	gp.gold = 10000
	var base_route: Array = gp.route.duplicate()
	var far_cell := Vector2i(1, 9) # 远离路径且非障碍格
	var pv_far: Array = gp.preview_route_path(far_cell, false)
	check(pv_far == base_route, "marrow 悬停无关空位 (1,9)：preview_route_path 与当前真实 route 完全一致（不跳变）")
	check(gp.try_place_tower(Data.cell_center(far_cell), "neutrophil"), "marrow (1,9) 落塔成功")
	check(gp.route == pv_far, "marrow (1,9) 落塔后真实 route == preview_route_path")
	var corner_cell := Vector2i(6, 6) # 紧贴路径斜角：无论是否等长微调，预览必须与真实落塔 100% 一致
	var pv_corner: Array = gp.preview_route_path(corner_cell, false)
	check(gp.try_place_tower(Data.cell_center(corner_cell), "neutrophil"), "marrow (6,6) 落塔成功")
	check(gp.route == pv_corner, "marrow (6,6) 落塔后真实 route == preview_route_path")
	var on_cell: Vector2i = gp.route[mini(6, gp.route.size() - 2)]
	var pv_on: Array = gp.preview_route_path(on_cell, false)
	check(pv_on.size() >= 2 and not pv_on.has(on_cell), "marrow 悬停路径格：preview_route_path 合法绕开该格")
	check(gp.try_place_tower(Data.cell_center(on_cell), "neutrophil"), "marrow 路径格落塔成功")
	check(gp.route == pv_on, "marrow 路径格落塔后真实 route == preview_route_path")
	var pv_rm: Array = gp.preview_route_path(on_cell, true)
	var tw_rm: Dictionary = gp.towers[gp.towers.size() - 1]
	gp.sell_tower(tw_rm)
	check(gp.route == pv_rm, "marrow 拆塔后真实 route == preview_route_path(remove=true)")


func _test_19_v4_settlement() -> void:
	_clear_logs()
	# elapsed_time：非暂停累加真实 delta（不乘倍速）；开局/重启/回菜单归零
	var g = _new_game(0, true)
	check(g.elapsed_time == 0.0 and g.combo == 0, "开局 elapsed_time=0, combo=0")
	g.update(0.5)
	check(approx(g.elapsed_time, 0.5), "update(0.5) elapsed_time += 0.5（ready 状态也计时）")
	g.paused = true
	g.update(1.0)
	check(approx(g.elapsed_time, 0.5), "暂停时不累计 elapsed_time")
	g.paused = false
	g.speed = 3.0
	g.update(0.2)
	check(approx(g.elapsed_time, 0.7), "3x 倍速 update(0.2) elapsed_time 只加真实 0.2", "elapsed=%f" % g.elapsed_time)
	g.restart()
	check(g.elapsed_time == 0.0 and g.combo == 0, "restart 重置 elapsed_time/combo")
	g.update(0.25)
	g.back_to_menu()
	check(g.elapsed_time == 0.0, "back_to_menu 重置 elapsed_time")

	# 连击：COMBO_WINDOW=2.5 内连续击杀递增，超时归零；max_combo 记最高
	var gc = _new_game(0, true)
	_start_clean_wave(gc)
	var c1 = _make_enemy(gc, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	var c2 = _make_enemy(gc, "virus", Vector2i(6, 5), {"hp": 1.0, "remaining": 10.0})
	gc._damage(c1, 100.0, null, false)
	check(gc.combo == 1 and int(gc.stats.max_combo) == 1, "第 1 杀 combo=1, max_combo=1")
	gc._damage(c2, 100.0, null, false)
	check(gc.combo == 2 and int(gc.stats.max_combo) == 2, "2.5s 内第 2 杀 combo=2, max_combo=2")
	check(approx(gc._combo_timer, Data.COMBO_WINDOW), "击杀后连击计时重置为 COMBO_WINDOW")
	gc.update(1.0)
	check(gc.combo == 2 and approx(gc._combo_timer, 1.5), "update(1.0) 后计时 1.5、combo 仍 2")
	var c3 = _make_enemy(gc, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gc._damage(c3, 100.0, null, false)
	check(gc.combo == 3 and int(gc.stats.max_combo) == 3, "窗口内第 3 杀 combo=3, max_combo=3")
	gc.update(2.5)
	check(gc.combo == 0 and float(gc._combo_timer) <= 0.0 and int(gc.stats.max_combo) == 3, "超过 2.5s 后 combo 归零，max_combo 保持 3")
	var c4 = _make_enemy(gc, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gc._damage(c4, 100.0, null, false)
	check(gc.combo == 1 and int(gc.stats.max_combo) == 3, "超时后重新计数 combo=1，max_combo 不被覆盖")
	gc.restart()
	check(gc.combo == 0 and int(gc.stats.max_combo) == 0 and (gc.stats.wave_log as Array).is_empty(), "restart 重置 combo/max_combo/wave_log")
	# 倍速下连击计时用战斗 dt
	var gcs = _new_game(0, true)
	_start_clean_wave(gcs)
	gcs.speed = 2.0
	var cs1 = _make_enemy(gcs, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gcs._damage(cs1, 100.0, null, false)
	gcs.update(1.0)
	check(gcs.combo == 1 and approx(gcs._combo_timer, 0.5), "2x 倍速 update(1.0) 连击计时 2.5-2.0=0.5")
	gcs.update(0.25)
	check(gcs.combo == 0, "倍速下计时到 0 → combo 归零")

	# wave_log：每波净增 score/kills/leaks 与 mutation，每个开始的波恰好一条
	var gw = _new_game(0, true)
	_clear_logs()
	gw.ready_timer = 0.0
	check(gw.call_next_wave() and gw.wave == 1, "波次日志：开第 1 波")
	gw.spawn_queue.clear()
	var w1a = _make_enemy(gw, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	var w1b = _make_enemy(gw, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gw._damage(w1a, 100.0, null, false)
	gw._damage(w1b, 100.0, null, false)
	gw.update(0.001)
	check(gw.state == "ready" and int(gw.stats.wave_log.size()) == 1, "清第 1 波追加 1 条 wave_log")
	var l1: Dictionary = gw.stats.wave_log[0]
	check(int(l1.wave) == 1 and int(l1.score) == 200 + 150 and int(l1.kills) == 2 and int(l1.leaks) == 0 and str(l1.mutation) == "", "wave_log[1]：score=击杀 200+清波 150, kills=2, leaks=0, mutation 空", str(l1))
	gw.ready_timer = 0.0
	check(gw.call_next_wave() and gw.wave == 2, "开第 2 波")
	gw.spawn_queue.clear()
	var w2 = _make_enemy(gw, "spore", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gw._damage(w2, 100.0, null, false)
	var w2leak = _make_enemy(gw, "virus", Vector2i(23, 5), {"hp": 100.0, "remaining": 1.0})
	gw._handle_leak(w2leak)
	gw.update(0.001)
	check(int(gw.stats.wave_log.size()) == 2, "清第 2 波再追加 1 条（共 2 条）")
	var l2: Dictionary = gw.stats.wave_log[1]
	check(int(l2.wave) == 2 and int(l2.score) == 60 + Data.SCORE_PER_WAVE * 2 and int(l2.kills) == 1 and int(l2.leaks) == 1 and str(l2.mutation) == "", "wave_log[2]：score=击杀 60+清波 300, kills=1, leaks=1, mutation 空", str(l2))
	gw.ready_timer = 0.0
	check(gw.call_next_wave() and gw.wave == 3 and gw.wave_mutation == "armored", "开第 3 波（甲壳硬化）")
	gw.spawn_queue.clear()
	var w3 = _make_enemy(gw, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gw._damage(w3, 100.0, null, false)
	gw.update(0.001)
	var l3: Dictionary = gw.stats.wave_log[2]
	check(int(gw.stats.wave_log.size()) == 3 and int(l3.wave) == 3 and str(l3.mutation) == "armored" and int(l3.score) == 100 + Data.SCORE_PER_WAVE * 3 and int(l3.kills) == 1 and int(l3.leaks) == 0, "wave_log[3]：mutation=armored，净增 score=100+450, kills=1, leaks=0", str(l3))

	# 中途失败：为进行中的波补一条 + result 新字段（time/max_combo/wave_log）
	var gl = _new_game(0, true)
	gl.ready_timer = 0.0
	gl.call_next_wave()
	gl.spawn_queue.clear()
	_make_enemy(gl, "virus", Vector2i(10, 5), {"hp": 100.0, "remaining": 10.0})
	gl.update(0.25)
	check(approx(gl.elapsed_time, 0.25), "战斗中 elapsed_time 累加 0.25")
	var lk = _make_enemy(gl, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gl._damage(lk, 100.0, null, false)
	gl.health = 1
	var fatal = _make_enemy(gl, "virus", Vector2i(23, 5), {"remaining": 1.0})
	gl._handle_leak(fatal)
	check(gl.state == "lost" and int(gl.stats.wave_log.size()) == 1, "中途失败也为进行中的波补 1 条 wave_log")
	var lf: Dictionary = gl.stats.wave_log[0]
	check(int(lf.wave) == 1 and int(lf.score) == 100 and int(lf.kills) == 1 and int(lf.leaks) == 1 and str(lf.mutation) == "", "失败波日志：净增 score=100, kills=1, leaks=1", str(lf))
	check(approx(float(gl.result.time), 0.25) and int(gl.result.max_combo) == 1 and (gl.result.wave_log as Array).size() == 1, "result：time=0.25、max_combo=1、wave_log 含失败波 1 条")
	gl._finish(false)
	check(int(gl.stats.wave_log.size()) == 1, "重复 _finish(false) 不重复追加 wave_log")
	(gl.result.wave_log as Array).clear()
	check(int(gl.stats.wave_log.size()) == 1, "result.wave_log 是深拷贝，改动不影响 stats.wave_log")
	# 通关结算 result 字段
	var gz = _new_game(0, true)
	gz.gold = 1000000
	gz.ready_timer = 0.0
	gz.call_next_wave()
	gz.spawn_queue.clear()
	gz.stats.kills = 0
	gz.health = 1
	var zfatal = _make_enemy(gz, "virus", Vector2i(23, 5), {"remaining": 1.0})
	_make_enemy(gz, "virus", Vector2i(5, 5), {"hp": 1.0, "remaining": 10.0})
	gz._damage(gz.enemies[1], 100.0, null, false)
	gz.update(0.4)
	gz._handle_leak(zfatal)
	check(gz.state == "lost" and gz.result.has("time") and approx(float(gz.result.time), 0.4) and int(gz.result.max_combo) == 1 and (gz.result.wave_log as Array).size() == 1, "失败结算 result 带 time=0.4 / max_combo=1 / wave_log 1 条", str(gz.result.keys()))

	# 无尽最佳波数独立刷新 + 合并写回
	var pe = _fresh_tmp_path("v4_endless_best")
	var ge = _new_game(0, false, pe)
	ge.select_mode("endless")
	ge.start_game(0)
	_trigger_lost(ge, 10, 5000)
	check(ge.result.new_record and ge.result.best_score == 5000 and ge.result.best_wave == 10 and ge.highscores["petri|normal|endless"] == {"score": 5000, "wave": 10, "stars": 1}, "无尽首局：5000 分 / 第 10 波 写入记录", str(ge.highscores))
	var ge2 = _new_game(0, false, pe)
	ge2.select_mode("endless")
	ge2.start_game(0)
	_trigger_lost(ge2, 14, 4000)
	check(ge2.result.new_record and ge2.result.best_score == 5000 and ge2.result.best_wave == 14, "无尽：波数更高但分数更低 → 仍算新纪录，best 合并为 5000/14", "best=%d/%d" % [ge2.result.best_score, ge2.result.best_wave])
	check(ge2.highscores["petri|normal|endless"] == {"score": 5000, "wave": 14, "stars": 1}, "写回条目：score 取 max=5000，wave 取 max=14，stars 沿用上次（本次未刷新分数）", str(ge2.highscores["petri|normal|endless"]))
	var ge3 = _new_game(0, false, pe)
	ge3.select_mode("endless")
	ge3.start_game(0)
	_trigger_lost(ge3, 23, 6000)
	check(ge3.result.new_record and ge3.result.best_score == 6000 and ge3.result.best_wave == 23 and ge3.highscores["petri|normal|endless"] == {"score": 6000, "wave": 23, "stars": 2}, "无尽：分数与波数都刷新 → 6000/23/2 星", str(ge3.highscores["petri|normal|endless"]))
	var ge4 = _new_game(0, false, pe)
	ge4.select_mode("endless")
	ge4.start_game(0)
	_trigger_lost(ge4, 8, 1000)
	check(not ge4.result.new_record and ge4.result.best_score == 6000 and ge4.result.best_wave == 23 and ge4.highscores["petri|normal|endless"] == {"score": 6000, "wave": 23, "stars": 2}, "无尽：分数与波数都更低 → 不算新纪录，记录不变")
	var pn = _fresh_tmp_path("v4_normal_best")
	var gn1 = _new_game(0, false, pn)
	gn1.start_game(0)
	_trigger_lost(gn1, 4, 500)
	var gn2 = _new_game(0, false, pn)
	gn2.start_game(0)
	_trigger_lost(gn2, 8, 500)
	check(not gn2.result.new_record and gn2.result.best_score == 500 and gn2.result.best_wave == 4 and gn2.highscores["petri|normal|normal"] == {"score": 500, "wave": 4, "stars": 1}, "普通模式：同分更高波不算新纪录（只看 score > prev）")
	var gn3 = _new_game(0, false, pn)
	gn3.start_game(0)
	_trigger_lost(gn3, 3, 600)
	check(gn3.result.new_record and gn3.result.best_score == 600 and gn3.result.best_wave == 4 and gn3.highscores["petri|normal|normal"] == {"score": 600, "wave": 4, "stars": 1}, "普通模式：更高分算新纪录，写回 wave 取 max(3,4)=4", str(gn3.highscores["petri|normal|normal"]))

	# v19：3 档出波节奏 + 断点自动存档/续关完整往返
	var pa: String = _fresh_tmp_path("v19_autosave")
	var ga = _new_game(1, false)
	ga.autosave_path = pa
	ga.select_difficulty(2)
	ga.select_mode("endless")
	ga.start_game(1)
	ga.set_wave_auto_mode("manual")
	var rt0: float = ga.ready_timer
	ga.update(2.0)
	check(ga.state == "ready" and approx(ga.ready_timer, rt0), "v19 手动开波模式：ready_timer 不自动倒计时")
	ga.set_wave_auto_mode("fast")
	ga.gold = 999
	var tpos: Vector2 = Data.cell_center(Vector2i(6, 2))
	check(ga.try_place_tower(tpos, "neutrophil"), "v19 准备：放白细胞塔")
	check(ga.upgrade_tower(ga.towers[0], "laser"), "v19 准备：升激光分支")
	ga.call_next_wave()
	ga.spawn_queue.clear()
	ga.enemies.clear()
	ga.update(0.05)
	check(ga.state == "ready" and ga.wave == 1 and ga.ready_timer <= 0.9, "v19 极速连波：清第 1 波后倒计时缩至 0.85s")
	check(ga.has_run_autosave(), "v19 清波后自动写入断点存档")
	var ga2 = _new_game(0, false)
	ga2.autosave_path = pa
	var asum: Dictionary = ga2.get_run_autosave_summary()
	check(int(asum.get("wave", 0)) == 1 and str(asum.get("mode", "")) == "endless" and int(asum.get("towers_count", 0)) == 1, "v19 摘要读取正确")
	check(ga2.resume_autosave(), "v19 断点续关成功")
	check(ga2.state == "ready" and ga2.wave == 1 and ga2.map_index == 1 and ga2.difficulty_index == 2 and ga2.mode == "endless" and ga2.towers.size() == 1 and str(ga2.towers[0].branch) == "laser" and int(ga2.towers[0].level) == 2, "v19 续关精确还原地图/难度/模式/塔等级与分支")
	ga2.clear_run_autosave()
	check(not ga2.has_run_autosave(), "v19 清除断点存档生效")


## v23：炮塔索敌节流 —— 射程内无目标时降低全场扫描频率，新敌人入场立即恢复响应。
func _test_26_v23_target_throttle() -> void:
	_clear_logs()
	var g = _new_game(0, true)
	g.gold = 1000000
	_start_clean_wave(g)
	for c in [Vector2i(5, 4), Vector2i(6, 4), Vector2i(7, 4), Vector2i(5, 6), Vector2i(6, 6), Vector2i(7, 6)]:
		g.try_place_tower(Data.cell_center(c), "neutrophil")
	check(g.towers.size() == 6, "v23/target 准备 6 座塔")
	# 敌人在远处且静止（不在任何塔射程内）
	_make_enemy(g, "virus", Vector2i(23, 10), {"hp": 1000.0, "remaining": 100.0, "speed": 0.0})
	g._target_scan_count = 0
	for _i in range(60):
		g.update(1.0 / 60.0)
	var scans: int = g._target_scan_count
	check(scans > 0, "v23/target 无目标时仍会周期性重扫（scans=%d）" % scans)
	check(scans <= 90, "v23/target 无目标 1s：6 塔扫描受节流 ≤90 次（旧实现 360 次，实际 %d）" % scans)
	check(_count_events("shot") == 0, "v23/target 无目标时不开火")
	check(g._target_retry.size() == 6, "v23/target 6 座塔均处于重试等待（%d）" % g._target_retry.size())

	# 新敌人入场（数量变化）立即解除等待并开火（单塔独测，精确断言伤害）
	var g2 = _new_game(0, true)
	g2.gold = 1000000
	_start_clean_wave(g2)
	g2.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	_make_enemy(g2, "virus", Vector2i(23, 10), {"hp": 1000.0, "remaining": 100.0, "speed": 0.0})
	for _i in range(3):
		g2.update(1.0 / 60.0)
	check(not g2._target_retry.is_empty(), "v23/target 单塔射程内无目标进入重试等待")
	var e_near = _make_enemy(g2, "virus", Vector2i(5, 5), {"hp": 100.0, "remaining": 10.0, "speed": 0.0})
	_clear_logs()
	g2.update(0.001)
	check(_count_events("shot") == 1 and _events_of("shot")[0].type == "neutrophil", "v23/target 新敌人入场立即解除节流并开火")
	check(approx(e_near.hp, 89.0), "v23/target 新目标立即受击 11 血", "hp=%f" % e_near.hp)
	check(approx(g2.towers[0].cooldown, 0.42), "v23/target 开火后正常进入冷却 0.42")
	# 冷却中不扫描；冷却归零且有目标时正常连射
	g2._target_scan_count = 0
	g2.towers[0].cooldown = 0.0
	_clear_logs()
	g2.update(0.001)
	check(_count_events("shot") == 1 and g2._target_scan_count == 1, "v23/target 冷却归零后正常开火并仅扫描 1 次")

	# 射程内目标随敌人移动离开后：缓存重试不阻塞后续重扫（敌人仍在场、计数不变）
	var g3 = _new_game(0, true)
	g3.gold = 1000000
	_start_clean_wave(g3)
	g3.try_place_tower(Data.cell_center(Vector2i(5, 4)), "neutrophil")
	var mover = _make_enemy(g3, "virus", Vector2i(5, 5), {"hp": 1000.0, "max_hp": 1000.0, "remaining": 10.0, "speed": 0.0})
	_clear_logs()
	g3.update(0.001)
	check(_count_events("shot") == 1, "v23/target 场上目标正常开火")
	# 移出射程（不改变敌人数量）
	mover.pos = Data.cell_center(Vector2i(23, 10))
	mover.remaining = 100.0
	g3.towers[0].cooldown = 0.0
	var scan_before: int = g3._target_scan_count
	g3.update(0.001)
	check(g3._target_scan_count == scan_before + 1, "v23/target 目标移出射程后扫描一次并判定无目标")
	check(g3._target_retry.has(int(g3.towers[0].id)), "v23/target 目标丢失后进入重试等待")
	var scan_wait: int = g3._target_scan_count
	g3.update(0.01)
	check(g3._target_scan_count == scan_wait, "v23/target 重试等待期内不重复扫描")
	g3.update(0.1)
	check(g3._target_scan_count == scan_wait + 1, "v23/target 等待期满后重新扫描一次")

	# restart / back_to_menu 重置节流状态
	g3.restart()
	check(g3._target_retry.is_empty() and g3._target_scan_enemy_count == -1 and g3._target_retry_layout_version == -1 and g3._target_scan_count == 0, "v23/target restart 重置节流状态")
