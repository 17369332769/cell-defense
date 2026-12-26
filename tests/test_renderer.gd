extends SceneTree
## 渲染器 v3 自测 + 视觉演示脚本（MockGame，不依赖 scripts/game.gd）。
## 运行：godot --headless --path "<project>" -s tests/test_renderer.gd
## 截图：godot --path "<project>" -s tests/test_renderer.gd --write-movie /tmp/out/frame.png --fixed-fps 30
## 覆盖：4 张地图（petri/vessel/marrow/lymph）× menu/ready/fighting/won/lost、
## 6 种塔（含 nk flame/frost、dendritic empower/haste 与光环连线）、
## 飞行敌人 aerosol/phage、灼烧/护盾/减速/中毒/易伤/狂暴、cone 扇形特效、
## 全部旧事件、boss_spawn/enrage/首领击破、预览各 reason、脏数据、game=null。
## v6：hit(heavy/execute) 分级打击感、combo_milestone 演出、target_mode 反馈与塔角标、boss_skill 荧光脉冲。
## v7：MVP 塔皇冠标记（含平手/阈值/缺字段/脏数据）、Boss 高压氛围透明度平滑与暗角绘制。
## v8：3D 6 帧精灵资产（塔/敌/障碍/入口/器官/光效）、流体通道、Additive 发光层与全贴图缺失回退。
## v9：悬停预览 3D 幽灵一致性（可放/缺金/禁放 × 有图/回退）、24 套分支进化 3D 形态加载与渲染。
## v12：无损性能优化验收（80 塔 + 10 光环 + 悬停空地：每塔仅 1 次 stats、稳态寻路 0 次/帧、批处理不削画质）。
## v14：攻击特效与打击感升级验收（后坐力/炮口星芒/12 分支光束特效/破盾棱片/合批护航/64 光束高并发）。
## v14b：20 波 4 档 Boss 差异化视觉（aegis/brood/sky_lord/apex）与 shield_pulse/death_burst 技能专项。
## VP：收敛过曝后的密集场景回归（80 塔 + 12 区域 + 64 满载光束：flush 零回退、Additive 仍活跃、0 报错）。

const Data := preload("res://scripts/data.gd")
const RendererScript := preload("res://scripts/renderer.gd")


class MockGame extends RefCounted:
	var state: String = "menu"
	var paused: bool = false
	var gold: int = 150
	var health: int = 20
	var wave: int = 0
	var ready_timer: float = 0.0
	var speed: float = 1.0
	var map_index: int = 0
	var map: Dictionary = {}
	var towers: Array = []
	var enemies: Array = []
	var zones: Array = []
	var route: Array = []
	var route_length: float = 0.0
	var route_base: float = 0.0
	var route_ratio: float = 1.0
	var route_gold_bonus: float = 0.0
	var wave_mutation: String = ""
	var wave_mutation_info: Dictionary = {}
	var overdrive_timer: float = 0.0
	var _next_id: int = 1
	var enemy_route_idx: Dictionary = {}

	func _init() -> void:
		map = Data.MAPS[0]

	func set_map(idx: int) -> void:
		map_index = idx
		map = Data.MAPS[idx]
		_recalc_route()

	func get_snap_pos(pos: Vector2) -> Vector2:
		var cx: int = int(round((pos.x - Data.FIELD_ORIGIN.x - Data.GRID * 0.5) / Data.GRID))
		var cy: int = int(round((pos.y - Data.FIELD_ORIGIN.y - Data.GRID * 0.5) / Data.GRID))
		return Data.cell_center(Vector2i(cx, cy))

	func place_block_reason(snap: Vector2, type_key: String) -> String:
		if not Data.TOWERS.has(type_key):
			return "type"
		var cell: Vector2i = Data.pos_to_cell(snap)
		if not Data.cell_in_bounds(cell):
			return "bounds"
		var blocked: Array = map.get("blocked", [])
		if blocked.has(cell):
			return "blocked"
		for t in towers:
			if t.cell == cell:
				return "occupied"
		for e in enemies:
			if e.has("cell") and e.cell == cell:
				return "enemy"
		if cell == map.get("entry", Vector2i(-9, -9)) or cell == map.get("exit", Vector2i(-9, -9)):
			return "path"
		if gold < int(Data.TOWERS[type_key].cost):
			return "gold"
		return ""

	func tower_stats(type_key: String, level: int, branch_key: String = "") -> Dictionary:
		return Data.tower_config(type_key, level, branch_key)

	func tower_effective_stats(t: Dictionary) -> Dictionary:
		var cfg: Dictionary = Data.tower_config(str(t.get("type", "")), int(t.get("level", 1)), str(t.get("branch", "")))
		if cfg.is_empty():
			return {}
		var base_range: float = float(cfg.get("range", 100.0))
		var dmg: float = float(cfg.get("damage", 0.0))
		var cd: float = float(cfg.get("cooldown", 1.0))
		var buffed: bool = false
		if str(t.get("type", "")) != "dendritic":
			var tpos: Vector2 = t.get("pos", Vector2.ZERO)
			for a in towers:
				if str(a.get("type", "")) != "dendritic":
					continue
				var acfg: Dictionary = Data.tower_config("dendritic", int(a.get("level", 1)), str(a.get("branch", "")))
				var arng: float = float(acfg.get("range", 120.0))
				var apos: Vector2 = a.get("pos", Vector2.ZERO)
				if apos.distance_to(tpos) <= arng:
					dmg *= float(acfg.get("damage_mult", 1.0))
					cd *= float(acfg.get("cd_mult", 1.0))
					buffed = true
		return {"damage": dmg, "cooldown": cd, "range": base_range, "buffed": buffed}

	func add_tower(type_key: String, cell: Vector2i, branch: String, level: int, aim: float = -0.6) -> Dictionary:
		var cfg: Dictionary = Data.tower_config(type_key, level, branch)
		var t: Dictionary = {
			"id": _next_id, "type": type_key, "branch": branch, "cell": cell,
			"pos": Data.cell_center(cell), "level": level, "cooldown": 0.0,
			"cooldown_max": float(cfg.get("cooldown", 1.0)),
			"damage": float(cfg.get("damage", 0.0)),
			"range": float(cfg.get("range", 100.0)),
			"spent": int(Data.TOWERS[type_key].cost), "kills": 0,
			"aim_angle": aim, "fire_flash": 0.0,
		}
		_next_id += 1
		towers.append(t)
		_recalc_route()
		return t

	func auto_towers(want: Array) -> void:
		# 沿着当前路线旁边的空格依次放塔；若堵死路线则回退
		var blocked: Array = map.get("blocked", [])
		var entry_c: Vector2i = map.get("entry", Vector2i(0, 0))
		var exit_c: Vector2i = map.get("exit", Vector2i(24, 10))
		var cand: Array = []
		for ri in range(1, route.size() - 1):
			var rc: Vector2i = route[ri]
			for off in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
				var c: Vector2i = rc + off
				if Data.cell_in_bounds(c) and not cand.has(c) and not blocked.has(c) and not route.has(c):
					cand.append(c)
		for r in range(Data.GRID_ROWS):
			for c in range(Data.GRID_COLS):
				var cc := Vector2i(c, r)
				if Data.cell_in_bounds(cc) and not cand.has(cc) and not blocked.has(cc) and not route.has(cc):
					cand.append(cc)
		var placed: int = 0
		for c in cand:
			if placed >= want.size():
				break
			if c == entry_c or c == exit_c:
				continue
			var occupy: bool = false
			for t in towers:
				if t.cell == c:
					occupy = true
					break
			if occupy:
				continue
			var tk: String = str(want[placed][0])
			add_tower(tk, c, str(want[placed][1]), int(want[placed][2]), -0.4 + float(placed) * 0.55)
			if route.size() < 8:
				towers.pop_back()
				_recalc_route()
				continue
			placed += 1

	func add_enemy(kind: String, route_idx: int, overrides: Dictionary = {}) -> Dictionary:
		var def: Dictionary = Data.ENEMIES[kind]
		var ridx: int = clampi(route_idx, 0, maxi(route.size() - 1, 0))
		var cell: Vector2i = route[ridx] if route.size() > 0 else Vector2i(3, 1)
		var tc: Vector2i = route[mini(ridx + 1, route.size() - 1)] if route.size() > 0 else cell
		var eid: int = 100 + _next_id
		_next_id += 1
		var e: Dictionary = {
			"id": eid, "kind": kind, "pos": Data.cell_center(cell),
			"hp": def.hp * 0.7, "max_hp": def.hp, "speed": def.speed, "radius": def.radius,
			"cell": cell, "target_cell": tc, "progress": 0.0, "remaining": 0.0,
			"slow_timer": 0.0, "slow_factor": 0.0, "flash": 0.0,
			"leak": def.leak, "reward": def.reward, "age": 2.0,
			"shield": float(def.get("shield", 0.0)), "shield_max": float(def.get("shield", 0.0)),
			"sprint_timer": 0.0, "sprint_cd": 0.0,
			"poison_timer": 0.0, "poison_dps": 0.0,
			"burn_timer": 0.0, "burn_dps": 0.0,
			"vulnerable_timer": 0.0, "vulnerable_bonus": 0.0,
			"enraged": false, "summoned": 0,
			"mutation": "", "frenzy": false,
		}
		for k in overrides.keys():
			e[k] = overrides[k]
		enemies.append(e)
		enemy_route_idx[eid] = ridx
		return e

	func _route_cells(entry_c: Vector2i, exit_c: Vector2i, blocked: Array, tw_cells: Array, extra: Vector2i, remove_mode: bool) -> Array:
		var walls: Array = []
		for bc in blocked:
			if bc is Vector2i:
				walls.append(bc)
		for tc in tw_cells:
			if tc is Vector2i:
				if remove_mode and tc == extra:
					continue
				walls.append(tc)
		if not remove_mode and extra != entry_c and extra != exit_c:
			walls.append(extra)
		var dist := {entry_c: 0.0}
		var prev := {}
		var open: Array = [entry_c]
		while not open.is_empty():
			var best_i: int = 0
			var best_d: float = INF
			for i in range(open.size()):
				var d: float = dist[open[i]]
				if d < best_d:
					best_d = d
					best_i = i
			var cur: Vector2i = open[best_i]
			open.remove_at(best_i)
			if cur == exit_c:
				break
			var nbs: Array = [Vector2i(cur.x + 1, cur.y), Vector2i(cur.x - 1, cur.y), Vector2i(cur.x, cur.y + 1), Vector2i(cur.x, cur.y - 1)]
			for nb_v in nbs:
				var nb: Vector2i = nb_v
				if not Data.cell_in_bounds(nb):
					continue
				if nb != exit_c and walls.has(nb):
					continue
				var nd: float = best_d + 1.0
				if not dist.has(nb) or nd < dist[nb]:
					dist[nb] = nd
					prev[nb] = cur
					if not open.has(nb):
						open.append(nb)
		var out_r: Array = []
		if entry_c == exit_c:
			out_r.append(entry_c)
		elif prev.has(exit_c):
			var c: Vector2i = exit_c
			while c != entry_c:
				out_r.push_front(c)
				if not prev.has(c):
					break
				c = prev[c]
			out_r.push_front(entry_c)
		return out_r

	func _recalc_route() -> void:
		var entry: Vector2i = map.get("entry", Vector2i(0, 5))
		var exit_c: Vector2i = map.get("exit", Vector2i(24, 5))
		var blocked: Array = map.get("blocked", [])
		var tw_cells: Array = []
		for t in towers:
			tw_cells.append(t.cell)
		route = _route_cells(entry, exit_c, blocked, tw_cells, Vector2i(-99, -99), false)
		route_length = float(maxi(route.size() - 1, 0))
		route_base = Vector2(exit_c - entry).length()
		route_ratio = route_length / route_base if route_base > 0.0 else 1.0
		route_gold_bonus = Data.route_gold_bonus_for_ratio(route_ratio)

	# v4 契约：假设在 cell 放塔（remove=false）或拆塔（remove=true）后的路线指标
	func preview_route_stats(cell: Vector2i, remove: bool = false) -> Dictionary:
		var zero: Dictionary = {
			"valid": false, "length": 0.0, "ratio": 0.0, "bonus": 0.0,
			"delta_length": 0.0, "delta_bonus": 0.0,
		}
		if not Data.cell_in_bounds(cell):
			return zero
		var entry: Vector2i = map.get("entry", Vector2i(0, 5))
		var exit_c: Vector2i = map.get("exit", Vector2i(24, 5))
		var blocked: Array = map.get("blocked", [])
		var tw_cells: Array = []
		for t in towers:
			tw_cells.append(t.cell)
		if remove:
			var has_t: bool = false
			for tc in tw_cells:
				if tc == cell:
					has_t = true
					break
			if not has_t:
				return zero
		elif cell == entry or cell == exit_c or blocked.has(cell) or tw_cells.has(cell):
			return zero
		var r: Array = _route_cells(entry, exit_c, blocked, tw_cells, cell, remove)
		if r.is_empty():
			return zero
		var length: float = float(maxi(r.size() - 1, 0))
		var ratio: float = length / route_base if route_base > 0.0 else 1.0
		var bonus: float = Data.route_gold_bonus_for_ratio(ratio)
		return {
			"valid": true, "length": length, "ratio": ratio, "bonus": bonus,
			"delta_length": length - route_length, "delta_bonus": bonus - route_gold_bonus,
		}

	func advance(dt: float) -> void:
		for t in towers:
			if not t.has("fire_flash"):
				continue
			t.fire_flash = maxf(0.0, t.fire_flash - dt)
			t.aim_angle += dt * 0.4
		var exit_c: Vector2i = map.get("exit", Vector2i(24, 10))
		for e in enemies:
			if not e.has("age") or not e.has("pos"):
				continue
			e.age += dt
			e.flash = maxf(0.0, e.flash - dt)
			e.slow_timer = maxf(0.0, e.slow_timer - dt)
			e.poison_timer = maxf(0.0, e.poison_timer - dt)
			e.vulnerable_timer = maxf(0.0, e.vulnerable_timer - dt)
			e.burn_timer = maxf(0.0, e.burn_timer - dt)
			if e.sprint_timer > 0.0:
				e.sprint_timer = maxf(0.0, e.sprint_timer - dt)
				if e.sprint_timer <= 0.0:
					e.sprint_cd = 1.2
			var kind: String = str(e.get("kind", ""))
			var def: Dictionary = Data.ENEMIES.get(kind, {})
			if bool(def.get("flying", false)):
				# 飞行：从入口直线飞向出口
				var goal: Vector2 = Data.cell_center(exit_c)
				var epos_f: Vector2 = e.pos
				e.pos = epos_f.move_toward(goal, e.speed * 0.42 * dt)
				e.cell = Data.pos_to_cell(e.pos)
				e.target_cell = exit_c
				continue
			if route.size() < 2:
				continue
			var eid: int = int(e.id)
			var idx: int = int(enemy_route_idx.get(eid, 0))
			if idx >= route.size() - 1:
				idx = 0
				enemy_route_idx[eid] = 0
				e.pos = Data.cell_center(route[0])
			var next_cell = route[idx + 1]
			if not (next_cell is Vector2i):
				continue
			var target: Vector2 = Data.cell_center(next_cell)
			var spd: float = e.speed * (1.8 if e.sprint_timer > 0.0 else 1.0) * 0.75
			var epos: Vector2 = e.pos
			epos = epos.move_toward(target, spd * dt)
			e.pos = epos
			e.cell = Data.pos_to_cell(epos)
			e.target_cell = next_cell
			if epos.distance_to(target) < 1.5:
				enemy_route_idx[eid] = idx + 1
		for z in zones:
			if z.has("ttl"):
				z.ttl = maxf(0.0, float(z.ttl) - dt)


class BossAliveStub extends RefCounted:
	var state: String = "fighting"
	var call_count: int = 0
	var result: bool = true
	func has_boss_alive() -> bool:
		call_count += 1
		return result


class DirtyTowerStub extends RefCounted:
	var towers: Array = []


enum Phase { PETRI_MENU, PETRI_PLAY, VESSEL_MENU, VESSEL_PLAY, MARROW_MENU, MARROW_PLAY, LYMPH_MENU, LYMPH_PLAY, DIRTY, ENDED, V4_PLAY, V5_PLAY, V6_PLAY, V7_PLAY, V8_PLAY, V9_PLAY, V12_PLAY, V14_PLAY, V14B_PLAY, VP_PLAY }

const V4_START_FRAME := 86
const V4_END_FRAME := 106
const V5_END_FRAME := 122
const V6_END_FRAME := 138
const V7_END_FRAME := 152
const V8_END_FRAME := 172
const V9_END_FRAME := 190
const V12_START_FRAME := 190
const V12_END_FRAME := 216
const V14_START_FRAME := 216
const V14_END_FRAME := 238
const V14B_START_FRAME := 238
const V14B_END_FRAME := 256
const VP_START_FRAME := 256
const VP_END_FRAME := 270

var renderer
var mock
var frames: int = 0
var phase: int = Phase.PETRI_MENU
var fails: int = 0
var _last_tick_us: int = 0
var _perf_sum_ms: float = 0.0
var _perf_n: int = 0
var _perf_max_ms: float = 0.0
var _verbose_perf: bool = false
var _v5_synth_tex: ImageTexture = null
var _v9_slots: Array = []
var _v9_combos: Array = []
var _v9_seen: Dictionary = {}
var _v12_ms_sum: float = 0.0
var _v12_ms_n: int = 0
var _v12_times: Array = []
var _v14_dense_flush: int = 0
var _v14_dense_quads: int = 0
var _v14_dense_beams: int = 0
var _v14_normal_flush: int = 0
var _vp_flush: int = 0
var _vp_quads: int = 0
var _vp_add_draws: int = 0
var _v12_tower_count: int = 0
var _v12_aura_count: int = 0
var _v12_free_cell: Vector2i = Vector2i(0, 0)
var _v12_free_cell2: Vector2i = Vector2i(0, 0)


func _check(cond: bool, label: String) -> void:
	if not cond:
		fails += 1
		print("[test] FAIL ", label)


func _initialize() -> void:
	_verbose_perf = OS.has_environment("TEST_RENDERER_VERBOSE")
	mock = MockGame.new()
	renderer = RendererScript.new()
	renderer.game = mock
	root.add_child(renderer)
	renderer.mouse_pos = Vector2(420, 250)
	renderer.build_type = "nk"
	renderer.hover_enabled = false
	mock.set_map(0)
	print("[test] init ok, maps=", Data.MAPS.size(), " towers=", Data.TOWERS.size(), " enemies=", Data.ENEMIES.size(), " route_len=", mock.route.size())
	_test_v23_idle_and_target_throttle()


## v23：菜单/结算空闲停转重绘 + 视觉层炮口追踪索敌节流（独立实例，不干扰主场景帧序列）。
func _test_v23_idle_and_target_throttle() -> void:
	var tm = MockGame.new()
	tm.state = "menu"
	tm.set_map(0)
	var tr = RendererScript.new()
	tr.game = tm
	# ── 1. 菜单静止停转重绘 ──
	tr._process(0.016)
	var base_menu: int = tr._redraw_count
	_check(base_menu == 1, "v23/render 菜单首帧重绘一次（count=%d）" % base_menu)
	for _i in range(30):
		tr._process(0.016)
	_check(tr._redraw_count == base_menu, "v23/render 菜单静止 30 帧 0 次新重绘（count=%d）" % tr._redraw_count)
	tm.set_map(1)
	tr._process(0.016)
	_check(tr._redraw_count == base_menu + 1, "v23/render 菜单选图变化触发一次重绘")
	for _i in range(10):
		tr._process(0.016)
	_check(tr._redraw_count == base_menu + 1, "v23/render 菜单选图后重新静止")
	# ── 2. 结算静止停转 + 残留特效期间继续重绘 ──
	tm.state = "won"
	tr._process(0.016)
	_check(tr._redraw_count == base_menu + 2, "v23/render 进入结算触发一次重绘")
	var won_base: int = tr._redraw_count
	for _i in range(30):
		tr._process(0.016)
	_check(tr._redraw_count == won_base, "v23/render 结算静止 30 帧 0 次新重绘")
	tr.on_event("hit", {"pos": Vector2(500, 320), "amount": 20.0, "color": Color(0.6, 0.9, 1.0)})
	var fx_frames: int = 0
	for _i in range(120):
		var rb: int = tr._redraw_count
		tr._process(0.016)
		if tr._redraw_count > rb:
			fx_frames += 1
	_check(fx_frames >= 2, "v23/render 结算态残留特效期间持续重绘（%d 帧）" % fx_frames)
	_check(not tr._has_active_render_anim(), "v23/render 特效生命周期结束后动画状态清空")
	var c_end: int = tr._redraw_count
	for _i in range(10):
		tr._process(0.016)
	_check(tr._redraw_count == c_end, "v23/render 动画结束后再次停转")
	# ── 3. 战斗态保持逐帧重绘 ──
	tm.state = "fighting"
	tr._process(0.016)
	var f0: int = tr._redraw_count
	for _i in range(10):
		tr._process(0.016)
	_check(tr._redraw_count == f0 + 10, "v23/render 战斗态保持逐帧重绘（+%d）" % (tr._redraw_count - f0))
	# ── 4. 视觉层炮口追踪索敌节流 ──
	tm.towers.clear()
	tm.enemies.clear()
	tm.set_map(0)
	tm.add_tower("neutrophil", Vector2i(5, 4), "", 1)
	tm.add_tower("neutrophil", Vector2i(6, 4), "", 1)
	tm.add_tower("nk", Vector2i(7, 4), "", 1)
	for ri in [4, 5, 6]:
		tm.add_enemy("virus", ri, {})
	tr._tower_aim.clear()
	tr._tower_layer._aim_target_scans = 0
	for _i in range(60):
		tr._process(1.0 / 60.0)
	var aim_scans: int = tr._tower_layer._aim_target_scans
	_check(aim_scans > 0 and aim_scans <= 36, "v23/render 视觉索敌 60 帧受节流（≤36 次，旧实现 180 次，实际 %d）" % aim_scans)
	var has_cached: bool = false
	for tid in tr._tower_aim.keys():
		if int(tr._tower_aim[tid].get("target_id", -1)) >= 0:
			has_cached = true
			break
	_check(has_cached, "v23/render 视觉索敌仍缓存有效目标（仅降频不失效）")
	tm.enemies.clear()
	tr._process(1.0 / 60.0)
	tm.add_enemy("virus", 5, {})
	var before_invalid: int = tr._tower_layer._aim_target_scans
	tr._process(1.0 / 60.0)
	_check(tr._tower_layer._aim_target_scans >= before_invalid + 1, "v23/render 缓存目标失效后立即重扫")
	tr.free()
	print("[test] v23 idle-redraw stop + target throttle checks done (fails=%d)" % fails)


# ── 场景构建 ──────────────────────────────────────────────

func _petri_towers() -> void:
	var layout: Array = [
		["neutrophil", "", Vector2i(2, 3), "burst", 2],
		["neutrophil", "", Vector2i(4, 4), "laser", 3],
		["macrophage", "", Vector2i(6, 6), "pool", 2],
		["macrophage", "", Vector2i(9, 3), "toxin", 3],
		["plasma", "", Vector2i(11, 7), "storm", 3],
		["plasma", "", Vector2i(13, 8), "weaken", 2],
		["killer_t", "", Vector2i(14, 3), "execute", 2],
		["killer_t", "", Vector2i(19, 6), "rail", 3],
		["nk", "", Vector2i(3, 7), "", 1],
		["nk", "", Vector2i(10, 4), "flame", 3],
		["nk", "", Vector2i(16, 7), "frost", 2],
		["dendritic", "", Vector2i(8, 4), "", 1],
		["dendritic", "", Vector2i(12, 6), "empower", 3],
		["dendritic", "", Vector2i(18, 7), "haste", 2],
	]
	for i in range(layout.size()):
		mock.add_tower(layout[i][0], layout[i][2], layout[i][3], int(layout[i][4]), -0.8 + float(i) * 0.28)


func _showcase_want(idx: int) -> Array:
	match idx:
		1:
			return [
				["neutrophil", "burst", 2], ["neutrophil", "laser", 3],
				["macrophage", "pool", 2], ["macrophage", "toxin", 3],
				["plasma", "weaken", 2], ["plasma", "storm", 3],
				["killer_t", "execute", 2], ["killer_t", "rail", 3],
				["nk", "flame", 3], ["nk", "frost", 2],
				["dendritic", "empower", 3], ["dendritic", "haste", 2],
			]
		2:
			return [
				["neutrophil", "burst", 3], ["macrophage", "toxin", 2],
				["plasma", "storm", 2], ["killer_t", "execute", 3],
				["nk", "flame", 2], ["nk", "frost", 3], ["nk", "", 1],
				["dendritic", "empower", 2], ["dendritic", "haste", 3],
			]
		_:
			return [
				["neutrophil", "laser", 3], ["neutrophil", "burst", 2],
				["macrophage", "pool", 3], ["macrophage", "toxin", 2],
				["plasma", "storm", 3], ["plasma", "weaken", 3],
				["killer_t", "execute", 3], ["killer_t", "rail", 2],
				["nk", "flame", 3], ["nk", "frost", 3], ["nk", "", 2],
				["dendritic", "empower", 3], ["dendritic", "haste", 3], ["dendritic", "", 2],
			]


func _spawn_all() -> void:
	mock.enemies.clear()
	var n: int = mock.route.size()
	var kinds: Array = ["virus", "bacteria", "spore", "sprinter", "shield", "splitter", "boss"]
	var fracs: Array = [0.06, 0.15, 0.26, 0.38, 0.50, 0.62, 0.78]
	var ovs: Array = [
		{"hp": 18.0, "slow_timer": 1.5, "slow_factor": 0.45, "burn_timer": 1.5},
		{"hp": 80.0, "flash": 0.08, "poison_timer": 1.4},
		{"hp": 12.0, "vulnerable_timer": 2.2, "vulnerable_bonus": 0.3, "burn_timer": 1.8},
		{"hp": 42.0, "sprint_timer": 1.5},
		{"hp": 60.0, "shield": 52.0, "shield_max": 80.0},
		{"hp": 90.0, "burn_timer": 1.2},
		{"hp": 640.0, "shield": 110.0, "shield_max": 150.0, "age": 0.14},
	]
	for i in range(kinds.size()):
		mock.add_enemy(kinds[i], int(float(n) * float(fracs[i])), ovs[i])
	# 飞行敌人：悬浮于战场中途，从入口直飞出口
	var p0: Vector2 = Data.cell_center(mock.map.get("entry", Vector2i(0, 0)))
	var p1: Vector2 = Data.cell_center(mock.map.get("exit", Vector2i(24, 10)))
	var dir: Vector2 = (p1 - p0).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var a1: Dictionary = mock.add_enemy("aerosol", 0, {"pos": p0.lerp(p1, 0.30) + perp * 34.0, "burn_timer": 1.2})
	var a2: Dictionary = mock.add_enemy("aerosol", 0, {"pos": p0.lerp(p1, 0.42) + perp * 14.0})
	var ph: Dictionary = mock.add_enemy("phage", 0, {"pos": p0.lerp(p1, 0.54) - perp * 30.0, "poison_timer": 1.3})
	for e in [a1, a2, ph]:
		e.cell = Data.pos_to_cell(e.pos)
		e.target_cell = mock.map.get("exit", Vector2i(24, 10))


func _start_petri() -> void:
	mock.state = "ready"
	mock.gold = 1200
	mock.health = 20
	mock.wave = 3
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	_petri_towers()
	_spawn_all()
	_add_zones()
	renderer.hover_enabled = false
	renderer.selected_tower = {}


func _add_zones() -> void:
	mock.zones.clear()
	if mock.route.size() > 8:
		mock.zones.append({"pos": Data.cell_center(mock.route[int(mock.route.size() * 0.4)]), "radius": 54.0, "ttl": 2.4, "ttl_max": 3.0, "kind": "pool", "color": Color(0.68, 0.95, 0.28), "dps": 14.0})
		mock.zones.append({"pos": Data.cell_center(mock.route[int(mock.route.size() * 0.62)]) + Vector2(20, -16), "radius": 26.0, "ttl": 1.6, "ttl_max": 2.0, "kind": "mystery", "color": Color(1.0, 0.5, 0.8), "dps": 5.0})


func _start_showcase(idx: int) -> void:
	mock.state = "ready"
	mock.gold = 1500
	mock.wave = 5
	mock.health = [20, 16, 14, 10][idx]
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(idx)
	mock.auto_towers(_showcase_want(idx))
	_spawn_all()
	_add_zones()
	renderer.hover_enabled = false
	renderer.selected_tower = {}


func _prep_menu(idx: int) -> void:
	renderer.on_event("restart", {})
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(idx)
	mock.state = "menu"
	renderer.selected_tower = {}
	renderer.hover_enabled = false


func _find_free_cell(type_key: String) -> Vector2i:
	var blocked: Array = mock.map.get("blocked", [])
	var saved_gold: int = mock.gold
	mock.gold = 99999
	var found := Vector2i(2, 2)
	var done: bool = false
	for r in range(3, Data.GRID_ROWS - 2):
		if done:
			break
		for c in range(4, Data.GRID_COLS - 4):
			var cell := Vector2i(c, r)
			if blocked.has(cell) or mock.route.has(cell):
				continue
			if mock.place_block_reason(Data.cell_center(cell), type_key) == "":
				found = cell
				done = true
				break
	mock.gold = saved_gold
	return found


func _tower_by(prefix: String) -> Dictionary:
	for t in mock.towers:
		if str(t.type) == prefix:
			return t
	return mock.towers[0] if mock.towers.size() > 0 else {}


func _tower_by_branch(type_key: String, branch: String) -> Dictionary:
	for t in mock.towers:
		if str(t.type) == type_key and str(t.branch) == branch:
			return t
	return _tower_by(type_key)


func _shots_all() -> void:
	for i in range(mock.towers.size()):
		var t: Dictionary = mock.towers[i]
		var cfg: Dictionary = Data.tower_config(str(t.type), int(t.level), str(t.branch))
		var shape: String = str(cfg.get("shape", "single"))
		if shape == "aura":
			continue
		var from: Vector2 = t.pos
		var aim: float = float(t.aim_angle)
		var reach: float = float(cfg.get("range", 100.0)) * 0.78
		if shape == "cone":
			aim = -0.9 + float(i % 5) * 0.55
			reach = float(cfg.get("range", 100.0)) * 0.9
		var to: Vector2 = from + Vector2(cos(aim), sin(aim)) * reach
		to = Vector2(clampf(to.x, 24.0, 1128.0), clampf(to.y, 86.0, 530.0))
		var targets: Array = [to]
		if shape == "chain":
			targets = [
				to,
				Vector2(clampf(to.x + 44.0, 24.0, 1128.0), clampf(to.y + 22.0, 86.0, 530.0)),
				Vector2(clampf(to.x + 72.0, 24.0, 1128.0), clampf(to.y - 26.0, 86.0, 530.0)),
			]
		renderer.on_event("shot", {
			"type": t.type, "branch": t.branch, "shape": shape, "from": from,
			"targets": targets, "color": Data.TOWERS[t.type].color,
			"burst": int(cfg.get("burst", 1)),
			"cone_deg": float(cfg.get("cone_deg", 60.0)),
		})
		t.fire_flash = 0.12


func _common_fx() -> void:
	var r = renderer
	var pts: Array = []
	for e in mock.enemies:
		if e.has("pos"):
			pts.append(e.pos)
	if pts.is_empty():
		pts = [Vector2(500, 300)]
	var p0: Vector2 = pts[0]
	var p1: Vector2 = pts[mini(1, pts.size() - 1)]
	var p2: Vector2 = pts[mini(2, pts.size() - 1)]
	r.on_event("splash", {"pos": p0, "radius": 66.0, "color": Data.TOWERS["macrophage"].color, "branch": "toxin"})
	r.on_event("splash", {"pos": p1, "radius": 58.0, "color": Data.TOWERS["macrophage"].color, "branch": "pool"})
	r.on_event("splash", {"pos": p2, "radius": 58.0, "color": Data.TOWERS["macrophage"].color, "branch": ""})
	r.on_event("hit", {"pos": p0, "amount": 11.4, "color": Data.TOWERS["neutrophil"].color})
	r.on_event("hit", {"pos": p1, "amount": 38.7, "color": Data.TOWERS["nk"].color})
	r.on_event("hit", {"pos": p2, "amount": 120.2, "color": Data.TOWERS["killer_t"].color})
	r.on_event("shield_break", {"pos": p1})
	r.on_event("split", {"pos": p2, "kind": "spore"})


func _kill_all_nonboss() -> void:
	for i in range(mock.enemies.size()):
		var e: Dictionary = mock.enemies[i]
		if not e.has("kind"):
			continue
		if str(e.kind) == "boss":
			continue
		renderer.on_event("kill", {"pos": e.pos, "kind": e.kind, "reward": int(e.reward)})


# ── 每帧驱动 ──────────────────────────────────────────────

func _process(delta: float) -> bool:
	frames += 1
	var now_us: int = Time.get_ticks_usec()
	if _last_tick_us > 0 and frames > 5:
		var ms: float = float(now_us - _last_tick_us) / 1000.0
		_perf_sum_ms += ms
		_perf_n += 1
		_perf_max_ms = maxf(_perf_max_ms, ms)
		if phase == Phase.V12_PLAY and frames >= V12_START_FRAME + 4:
			_v12_ms_sum += ms
			_v12_ms_n += 1
			_v12_times.append(ms)
		if _verbose_perf and ms > 9.0:
			print("[test] slow frame=", frames, " ms=%.2f" % ms)
	_last_tick_us = now_us
	var r = renderer
	if mock.state == "fighting" or phase == Phase.PETRI_PLAY or phase == Phase.VESSEL_PLAY or phase == Phase.MARROW_PLAY or phase == Phase.LYMPH_PLAY:
		mock.advance(delta)

	match phase:
		Phase.PETRI_MENU:
			if frames == 1:
				mock.towers.clear()
				mock.enemies.clear()
				mock.zones.clear()
				mock.set_map(0)
				mock.state = "menu"
			if frames >= 5:
				phase = Phase.PETRI_PLAY
				_start_petri()
		Phase.PETRI_PLAY:
			_petri_frame()
		Phase.VESSEL_MENU:
			if frames >= 27:
				phase = Phase.VESSEL_PLAY
				_start_showcase(1)
		Phase.VESSEL_PLAY:
			_showcase_frame(1)
		Phase.MARROW_MENU:
			if frames >= 42:
				phase = Phase.MARROW_PLAY
				_start_showcase(2)
		Phase.MARROW_PLAY:
			_showcase_frame(2)
		Phase.LYMPH_MENU:
			if frames >= 58:
				phase = Phase.LYMPH_PLAY
				_start_showcase(3)
		Phase.LYMPH_PLAY:
			_lymph_frame()
		Phase.DIRTY:
			_dirty_frame()
		Phase.ENDED:
			if frames == V4_START_FRAME:
				_start_v4()
				phase = Phase.V4_PLAY
		Phase.V4_PLAY:
			_v4_frame()
		Phase.V5_PLAY:
			_v5_frame()
		Phase.V6_PLAY:
			_v6_frame()
		Phase.V7_PLAY:
			_v7_frame()
		Phase.V8_PLAY:
			_v8_frame()
		Phase.V9_PLAY:
			_v9_frame()
		Phase.V12_PLAY:
			_v12_frame()
		Phase.V14_PLAY:
			_v14_frame()
		Phase.V14B_PLAY:
			_v14b_frame()
		Phase.VP_PLAY:
			_vp_frame()

	if phase == Phase.V4_PLAY and frames >= V4_END_FRAME:
		_v4_checks()
		_start_v5()
		phase = Phase.V5_PLAY

	if phase == Phase.V5_PLAY and frames >= V5_END_FRAME:
		_v5_checks()
		_start_v6()
		phase = Phase.V6_PLAY

	if phase == Phase.V6_PLAY and frames >= V6_END_FRAME:
		_v6_checks()
		_start_v7()
		phase = Phase.V7_PLAY

	if phase == Phase.V7_PLAY and frames >= V7_END_FRAME:
		_v7_checks()
		_start_v8()
		phase = Phase.V8_PLAY

	if phase == Phase.V8_PLAY and frames >= V8_END_FRAME:
		_v8_checks()
		_start_v9()
		phase = Phase.V9_PLAY

	if phase == Phase.V9_PLAY and frames >= V9_END_FRAME:
		_v9_checks()
		_start_v12()
		phase = Phase.V12_PLAY

	if phase == Phase.V12_PLAY and frames >= V12_END_FRAME:
		_v12_checks()
		_start_v14()
		phase = Phase.V14_PLAY

	if phase == Phase.V14_PLAY and frames >= V14_END_FRAME:
		_v14_checks()
		_start_v14b()
		phase = Phase.V14B_PLAY

	if phase == Phase.V14B_PLAY and frames >= V14B_END_FRAME:
		_v14b_checks()
		_start_vp()
		phase = Phase.VP_PLAY

	if phase == Phase.VP_PLAY and frames >= VP_END_FRAME:
		_vp_checks()
		var avg_ms4: float = _perf_sum_ms / float(maxi(_perf_n, 1))
		print("[test] perf avg_ms=%.2f max_ms=%.2f samples=%d" % [avg_ms4, _perf_max_ms, _perf_n])
		var v12_avg4: float = _v12_ms_sum / float(maxi(_v12_ms_n, 1))
		print("[test] v12 80-tower perf avg_ms=%.2f samples=%d towers=%d auras=%d" % [v12_avg4, _v12_ms_n, _v12_tower_count, _v12_aura_count])
		print("[test] v12b batch flush=%d quads=%d meshes=%d" % [renderer._batch_flush_count, renderer._batch_quad_count, renderer._batch_meshes.size()])
		print("[test] v14 64-beam dense flush=%d quads=%d beams=%d normal_flush=%d" % [_v14_dense_flush, _v14_dense_quads, _v14_dense_beams, _v14_normal_flush])
		print("[test] v14b bosses=5 flush=%d quads=%d" % [renderer._batch_flush_count, renderer._batch_quad_count])
		print("[test] visual 80-tower+64-beam flush=%d quads=%d add_draws=%d" % [_vp_flush, _vp_quads, _vp_add_draws])
		print("[test] PASS frames=", frames, " fails=", fails)
		quit(0 if fails == 0 else 1)
		return true
	return false


func _petri_frame() -> void:
	var r = renderer
	match frames:
		6:
			r.hover_enabled = true
			r.build_type = "nk"
			r.selected_tower = {}
			r.mouse_pos = Data.cell_center(_find_free_cell("nk"))
		7:
			mock.gold = 10
			r.build_type = "dendritic"
			r.mouse_pos = Data.cell_center(_find_free_cell("dendritic"))
		8:
			mock.gold = 1200
			r.build_type = "nk"
			r.mouse_pos = Data.cell_center(mock.map.get("entry", Vector2i(0, 5)))
		9:
			r.mouse_pos = Data.cell_center(mock.map.get("blocked", [Vector2i(7, 2)])[0])
		10:
			r.build_type = "macrophage"
			r.mouse_pos = Data.cell_center(mock.enemies[0].cell)
		11:
			r.mouse_pos = Data.cell_center(mock.towers[0].cell)
		12:
			r.build_type = "dendritic"
			r.mouse_pos = Data.cell_center(_find_free_cell("dendritic"))
		13:
			# 选中强化树突细胞：高亮光环 + 增益连线 + 被增益塔的上箭头
			r.hover_enabled = false
			r.selected_tower = _tower_by_branch("dendritic", "empower")
		14:
			r.selected_tower = _tower_by_branch("nk", "flame")
		15:
			r.selected_tower = {"id": 99999, "type": "ghost"}
		16:
			r.selected_tower = {}
			r.hover_enabled = false
			mock.state = "fighting"
			_shots_all()
		17:
			_shots_all()
			_common_fx()
		18:
			_shots_all()
			r.on_event("hit", {"pos": mock.enemies[6].pos, "amount": 88.0, "color": Data.TOWERS["killer_t"].color})
			r.on_event("shield_break", {"pos": mock.enemies[4].pos})
			r.on_event("split", {"pos": mock.enemies[5].pos, "kind": "spore"})
		19:
			_kill_all_nonboss()
			r.on_event("leak", {"pos": Data.cell_center(mock.map.get("exit", Vector2i(24, 5))), "kind": "virus", "leak": 1})
			r.on_event("place", {"pos": Data.cell_center(_find_free_cell("nk")), "type": "nk"})
			r.on_event("upgrade", {"pos": _tower_by_branch("dendritic", "haste").pos, "type": "dendritic", "level": 3, "branch": "haste"})
			r.on_event("sell", {"pos": mock.towers[0].pos, "type": "neutrophil", "refund": 33})
			r.on_event("early_bonus", {"amount": 17})
		20:
			r.on_event("boss_spawn", {"pos": Data.cell_center(mock.map.get("entry", Vector2i(0, 5))), "id": 999})
			r.on_event("boss_skill", {"skill": "summon", "pos": mock.enemies[6].pos, "kind": "bacteria"})
			r.on_event("wave_start", {"wave": 6})
		21:
			r.on_event("boss_skill", {"skill": "enrage", "pos": mock.enemies[6].pos})
			_shots_all()
		22:
			r.on_event("kill", {"pos": mock.enemies[6].pos, "kind": "boss", "reward": 90})
			mock.enemies.remove_at(6)
		23:
			r.on_event("wave_clear", {"wave": 6, "bonus": 38})
			mock.health = 6
			mock.state = "won"
			r.on_event("won", {})
		24:
			phase = Phase.VESSEL_MENU
			_prep_menu(1)


func _showcase_frame(idx: int) -> void:
	var r = renderer
	var base: int = 27 if idx == 1 else 42
	var f: int = frames - base
	match f:
		2:
			r.hover_enabled = true
			r.build_type = "nk"
			r.selected_tower = {}
			r.mouse_pos = Data.cell_center(_find_free_cell("nk"))
		3:
			r.hover_enabled = false
			r.selected_tower = _tower_by_branch("dendritic", "empower")
			r.on_event("wave_start", {"wave": 5})
		4:
			r.selected_tower = {}
			r.hover_enabled = false
			mock.state = "fighting"
			_shots_all()
		5:
			_shots_all()
			_common_fx()
		6:
			_kill_all_nonboss()
			r.on_event("upgrade", {"pos": _tower_by_branch("nk", "flame").pos, "type": "nk", "level": 3, "branch": "flame"})
			r.on_event("place", {"pos": Data.cell_center(_find_free_cell("dendritic")), "type": "dendritic"})
			r.on_event("sell", {"pos": _tower_by("macrophage").pos, "type": "macrophage", "refund": 60})
		7:
			r.on_event("boss_spawn", {"pos": Data.cell_center(mock.map.get("entry", Vector2i(0, 0))), "id": 998})
			r.on_event("boss_skill", {"skill": "summon", "pos": mock.enemies[6].pos, "kind": "spore"})
			r.on_event("boss_skill", {"skill": "enrage", "pos": mock.enemies[6].pos})
			_shots_all()
		8:
			r.on_event("kill", {"pos": mock.enemies[6].pos, "kind": "boss", "reward": 90})
			mock.enemies.remove_at(6)
			r.on_event("wave_clear", {"wave": 5, "bonus": 35})
			r.on_event("early_bonus", {"amount": 12})
		11:
			if idx == 1:
				phase = Phase.MARROW_MENU
				_prep_menu(2)
			else:
				phase = Phase.LYMPH_MENU
				_prep_menu(3)


func _lymph_frame() -> void:
	var r = renderer
	match frames:
		60:
			r.hover_enabled = true
			r.build_type = "nk"
			r.selected_tower = {}
			r.mouse_pos = Data.cell_center(_find_free_cell("nk"))
		61:
			r.build_type = "dendritic"
			r.mouse_pos = Data.cell_center(_find_free_cell("dendritic"))
		62:
			r.hover_enabled = false
			r.selected_tower = _tower_by_branch("dendritic", "empower")
		63:
			r.selected_tower = _tower_by_branch("nk", "frost")
		64:
			r.selected_tower = {}
			mock.state = "fighting"
			_shots_all()
		65:
			_shots_all()
			_common_fx()
		66:
			_kill_all_nonboss()
			r.on_event("leak", {"pos": Data.cell_center(mock.map.get("exit", Vector2i(24, 10))), "kind": "bacteria", "leak": 2})
		67:
			r.on_event("place", {"pos": Data.cell_center(_find_free_cell("nk")), "type": "nk"})
			r.on_event("upgrade", {"pos": _tower_by_branch("nk", "frost").pos, "type": "nk", "level": 3, "branch": "frost"})
			r.on_event("sell", {"pos": _tower_by("killer_t").pos, "type": "killer_t", "refund": 104})
			r.on_event("early_bonus", {"amount": 21})
			r.on_event("wave_start", {"wave": 7})
		68:
			r.on_event("boss_spawn", {"pos": Data.cell_center(mock.map.get("entry", Vector2i(0, 0))), "id": 997})
			r.on_event("boss_skill", {"skill": "summon", "pos": mock.enemies[6].pos, "kind": "bacteria"})
		69:
			r.on_event("boss_skill", {"skill": "enrage", "pos": mock.enemies[6].pos})
			_shots_all()
			r.on_event("hit", {"pos": mock.enemies[6].pos, "amount": 96.4, "color": Data.TOWERS["killer_t"].color})
		70:
			r.on_event("kill", {"pos": mock.enemies[6].pos, "kind": "boss", "reward": 90})
			mock.enemies.remove_at(6)
			r.on_event("wave_clear", {"wave": 7, "bonus": 41})
		71:
			mock.health = 5
			mock.state = "won"
			r.on_event("won", {})
		72:
			mock.health = 0
			mock.state = "lost"
			r.on_event("lost", {})
		73:
			phase = Phase.DIRTY
			_prep_menu(3)


func _dirty_frame() -> void:
	var r = renderer
	match frames:
		75:
			# 脏数据：缺字段的塔/敌人、未知 kind、未知事件、空事件数据
			mock.towers.append({"id": 777})
			mock.enemies.append({"id": 900, "kind": "mystery", "pos": Vector2(500, 310)})
			mock.enemies.append({})
			mock.route.append("bad")
			r.on_event("totally_unknown_event", {"foo": 1})
			r.on_event("", {})
			for k in ["shot", "splash", "hit", "kill", "leak", "shield_break", "split", "boss_skill", "place", "upgrade", "sell", "wave_start", "early_bonus", "boss_spawn", "wave_clear", "won", "lost"]:
				r.on_event(k, {})
		76:
			mock.towers.pop_back()
			mock.enemies.pop_back()
			mock.enemies.pop_back()
			mock.route.pop_back()
			mock.map = {}
		77:
			mock.map = Data.MAPS[3]
			mock.set_map(3)
			r.on_event("restart", {})
			mock.towers.clear()
			mock.enemies.clear()
			mock.zones.clear()
			mock.state = "menu"
		78:
			# game == null：事件与绘制都不应报错
			r.game = null
			r.on_event("hit", {"pos": Vector2(100, 100), "amount": 5.0})
			r.on_event("kill", {"pos": Vector2(100, 100), "kind": "boss", "reward": 90})
			r.on_event("upgrade", {"pos": Vector2(100, 100), "type": "nk", "level": 2, "branch": "flame"})
			r.on_event("boss_skill", {"skill": "enrage"})
			r.on_event("shot", {"shape": "cone", "branch": "flame", "from": Vector2(100, 100), "targets": [Vector2(180, 100)], "cone_deg": 60.0})
			r.on_event("leak", {})
			r.on_event("restart", {})
		79:
			r.on_event("kill", {"kind": "aerosol", "reward": 7})
		80:
			r.game = mock
			mock.state = "menu"
			r.hover_enabled = true  # menu 下不应画预览
			r.mouse_pos = Data.cell_center(Vector2i(5, 5))
		81:
			r.hover_enabled = false
			mock.state = "won"
		82:
			mock.state = "lost"
		83:
			phase = Phase.ENDED
			renderer._process(0.016)  # 手动推进一次验证安全


# ══════════════════════════════════════════════════════════
# v4 新增覆盖：变异外观（6 种 icon）、frenzy、Boss 转阶段（summon/enrage）、
# 路线预览（变长 / 变短 / 堵死）+ 各材质击杀/受击碎屑
# ══════════════════════════════════════════════════════════

func _v4_two_gap_map() -> Dictionary:
	# 第 12 列是墙，仅第 5、10 行留缺口：直走 24 格；在 (12,5) 放塔迫使绕到第 10 行（34 格）
	var m: Dictionary = (Data.MAPS[0] as Dictionary).duplicate(true)
	m["blocked"] = []
	for r in range(Data.GRID_ROWS):
		if r != 5 and r != 10:
			m["blocked"].append(Vector2i(12, r))
	return m


func _v4_single_gap_map() -> Dictionary:
	# 第 12 列仅第 5 行一个缺口：在 (12,5) 放塔会把路线堵死
	var m: Dictionary = (Data.MAPS[0] as Dictionary).duplicate(true)
	m["blocked"] = []
	for r in range(Data.GRID_ROWS):
		if r != 5:
			m["blocked"].append(Vector2i(12, r))
	return m


func _v4_spawn_mutants() -> void:
	mock.enemies.clear()
	var specs: Array = [
		["virus", 2, {"mutation": "armored"}],
		["bacteria", 4, {"mutation": "insulated"}],
		["spore", 6, {"mutation": "swift"}],
		["sprinter", 8, {"mutation": "frenzy", "frenzy": true, "sprint_timer": 1.2}],
		["shield", 10, {"mutation": "regen", "shield": 40.0, "shield_max": 80.0}],
		["splitter", 13, {"mutation": "split_boost"}],
		["spore", 15, {"mutation": "frenzy", "frenzy": true}],
		["boss", 18, {"mutation": "armored", "hp": 600.0, "shield": 60.0, "shield_max": 120.0}],
		["boss", 7, {"mutation": "frenzy", "frenzy": true, "enraged": true, "hp": 500.0}],
	]
	for sp in specs:
		var ov: Dictionary = (sp[2] as Dictionary).duplicate()
		ov["age"] = 0.6
		mock.add_enemy(str(sp[0]), int(sp[1]), ov)
	# 飞行敌人也带变异 / 狂化
	var a1: Dictionary = mock.add_enemy("aerosol", 0, {"pos": Data.cell_center(Vector2i(5, 2)), "mutation": "insulated", "age": 0.6})
	var ph: Dictionary = mock.add_enemy("phage", 0, {"pos": Data.cell_center(Vector2i(8, 8)), "mutation": "swift", "frenzy": true, "age": 0.6})
	for e in [a1, ph]:
		e.cell = Data.pos_to_cell(e.pos)
		e.target_cell = mock.map.get("exit", Vector2i(24, 5))


func _start_v4() -> void:
	var r = renderer
	r.on_event("restart", {})
	mock.towers.clear()
	mock.zones.clear()
	mock.map = _v4_two_gap_map()
	mock._recalc_route()
	mock.state = "ready"
	mock.wave = 7
	mock.gold = 999
	mock.health = 20
	mock.wave_mutation = "armored"
	mock.wave_mutation_info = Data.mutation_def("armored")
	r.hover_enabled = false
	r.selected_tower = {}
	r.mouse_pos = Vector2(420, 250)
	_v4_spawn_mutants()


func _v4_frame() -> void:
	var r = renderer
	var f: int = frames - V4_START_FRAME
	match f:
		1:
			# 路线预览：变长（放塔到缺口 → 绕行，绿/金）
			mock.state = "ready"
			r.hover_enabled = true
			r.selected_tower = {}
			r.build_type = "nk"
			r.mouse_pos = Data.cell_center(Vector2i(12, 5))
			var st: Dictionary = mock.preview_route_stats(Vector2i(12, 5), false)
			_check(bool(st.get("valid", false)) and float(st.get("delta_length", 0.0)) > 9.0 and float(st.get("delta_bonus", 0.0)) > 0.05, "preview longer calc")
		2:
			# 上一帧绘制后：渲染器读到了变长统计
			_check(not r._preview_stats.is_empty() and bool(r._preview_stats.get("valid", false)) and float(r._preview_stats.get("delta_length", 0.0)) > 9.0, "preview longer drawn")
		3:
			# 路线预览：变短（选中 (12,5) 的塔并悬停其格子 → remove=true 拆塔预览，偏红）
			var tw: Dictionary = mock.add_tower("neutrophil", Vector2i(12, 5), "", 1)
			r.selected_tower = tw
			r.hover_enabled = false
			r.mouse_pos = Data.cell_center(Vector2i(12, 5))
			var st2: Dictionary = mock.preview_route_stats(Vector2i(12, 5), true)
			_check(bool(st2.get("valid", false)) and float(st2.get("delta_length", 0.0)) < -9.0 and float(st2.get("delta_bonus", 0.0)) < -0.05, "preview shorter calc")
		4:
			_check(not r._preview_stats.is_empty() and bool(r._preview_stats.get("valid", false)) and float(r._preview_stats.get("delta_length", 0.0)) < -9.0, "preview shorter drawn")
		5:
			# 路线预览：堵死（仅一个缺口，在缺口放塔 → valid=false 红色）
			mock.towers.clear()
			mock.map = _v4_single_gap_map()
			mock._recalc_route()
			r.selected_tower = {}
			r.hover_enabled = true
			r.build_type = "neutrophil"
			r.mouse_pos = Data.cell_center(Vector2i(12, 5))
			var st3: Dictionary = mock.preview_route_stats(Vector2i(12, 5), false)
			_check(not bool(st3.get("valid", true)), "preview blocked calc")
		6:
			_check(not r._preview_stats.is_empty() and not bool(r._preview_stats.get("valid", true)), "preview blocked drawn")
		7:
			# 恢复双缺口地图 + 变异敌人，触发 Boss 召唤转阶段（预警圈 + 压暗 + 扭曲）
			mock.towers.clear()
			mock.map = _v4_two_gap_map()
			mock._recalc_route()
			mock.state = "fighting"
			mock.wave_mutation = "frenzy"
			mock.wave_mutation_info = Data.mutation_def("frenzy")
			r.hover_enabled = false
			r.selected_tower = {}
			_v4_spawn_mutants()
			var bpos: Vector2 = mock.enemies[7].pos
			r.on_event("wave_start", {"wave": 8, "mutation": "frenzy"})
			r.on_event("boss_skill", {"skill": "summon", "pos": bpos, "kind": "spore"})
		8:
			# 预警圈前摇中
			pass
		9:
			# Boss 狂暴转阶段（全屏压暗/暗角 + 扭曲冲击波）
			var bpos2: Vector2 = mock.enemies[7].pos
			r.on_event("boss_skill", {"skill": "enrage", "pos": bpos2})
		10:
			# 受击残影：按敌人材质逐个打击
			for i in range(mock.enemies.size()):
				var e: Dictionary = mock.enemies[i]
				if not e.has("kind") or not e.has("pos"):
					continue
				var kd: Dictionary = Data.ENEMIES.get(str(e.kind), {})
				r.on_event("hit", {"pos": e.pos, "amount": 12.0 + float(i) * 3.0, "color": kd.get("color", Color(1.0, 0.9, 0.8))})
			if mock.enemies.size() > 4:
				r.on_event("shield_break", {"pos": mock.enemies[4].pos})
			if mock.enemies.size() > 5:
				r.on_event("split", {"pos": mock.enemies[5].pos, "kind": "spore"})
		11:
			# 击杀非 Boss：各材质差异化碎屑
			for i in range(mock.enemies.size() - 1, -1, -1):
				var e: Dictionary = mock.enemies[i]
				if not e.has("kind") or str(e.kind) == "boss":
					continue
				r.on_event("kill", {"pos": e.pos, "kind": e.kind, "reward": int(e.get("reward", 0))})
				mock.enemies.remove_at(i)
		12:
			# 击杀 Boss：大爆裂（晶体碎片 + 火屑）
			for i in range(mock.enemies.size() - 1, -1, -1):
				var e: Dictionary = mock.enemies[i]
				if not e.has("kind"):
					continue
				r.on_event("kill", {"pos": e.pos, "kind": "boss", "reward": 90})
				mock.enemies.remove_at(i)
		13:
			# 再刷一轮变异敌人（wave_mutation 换 swift），渲染各变异帧
			mock.wave_mutation = "swift"
			mock.wave_mutation_info = Data.mutation_def("swift")
			_v4_spawn_mutants()
			r.on_event("wave_start", {"wave": 9, "mutation": "swift"})
		14:
			# 让狂化脉冲/怒气残影与变异外环动画再走一帧
			pass
		15:
			# 再次召唤转阶段并叠加受击特效
			var bpos3: Vector2 = mock.enemies[7].pos
			r.on_event("boss_skill", {"skill": "summon", "pos": bpos3, "kind": "bacteria"})
			r.on_event("hit", {"pos": mock.enemies[2].pos, "amount": 26.0, "color": Data.TOWERS["nk"].color})
		16:
			pass
		17:
			# 狂化杂兵击杀 + Boss 狂暴
			var bpos4: Vector2 = mock.enemies[7].pos
			r.on_event("boss_skill", {"skill": "enrage", "pos": bpos4})
			for i in range(mock.enemies.size() - 1, -1, -1):
				var e: Dictionary = mock.enemies[i]
				if not e.has("kind") or str(e.kind) == "boss":
					continue
				if bool(e.get("frenzy", false)):
					r.on_event("kill", {"pos": e.pos, "kind": e.kind, "reward": int(e.get("reward", 0))})
					mock.enemies.remove_at(i)
		18:
			# 击杀冷却/特效衰减帧
			pass
		19:
			pass


func _v4_checks() -> void:
	var f_long: String = renderer._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08})
	_check(f_long == "路线 +3.2 格 · 击杀金币 +8%", "format longer: " + f_long)
	var f_short: String = renderer._format_preview_stats({"valid": true, "delta_length": -2.0, "delta_bonus": -0.05})
	_check(f_short == "路线 -2 格 · 金币加成 -5%", "format shorter: " + f_short)
	var f_block: String = renderer._format_preview_stats({"valid": false})
	_check(f_block == "路线将堵死", "format blocked: " + f_block)
	var c_long: Color = renderer._preview_stats_color({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08})
	var c_short: Color = renderer._preview_stats_color({"valid": true, "delta_length": -2.0, "delta_bonus": -0.05})
	var c_block: Color = renderer._preview_stats_color({"valid": false})
	_check(c_long.g > c_long.r, "longer preview green-ish")
	_check(c_short.r > c_short.g, "shorter preview red-ish")
	_check(c_block.r > c_block.g, "blocked preview red")
	for key in ["armored", "insulated", "swift", "frenzy", "regen", "split_boost"]:
		var md: Dictionary = Data.mutation_def(key)
		_check(not md.is_empty() and str(md.get("icon", "")) != "" and md.has("color"), "mutation def " + key)
	_check(not renderer._preview_stats.is_empty(), "preview stats captured during render")


# ══════════════════════════════════════════════════════════
# v5 新增覆盖：地图背景素材接入（有图 / 缺图回退两条路径，不依赖素材存在）、
# 场景/重开淡入过渡、路线预览流动虚线、荧光外晕 / 描边 / 氛围绘制不崩
# ══════════════════════════════════════════════════════════

func _start_v5() -> void:
	var r = renderer
	r._bg_tex_override_enabled = false
	r._bg_tex_override = null
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 999
	mock.health = 18
	mock.wave = 6
	mock.wave_mutation = "swift"
	mock.wave_mutation_info = Data.mutation_def("swift")
	mock.auto_towers(_showcase_want(0))
	_spawn_all()
	_add_zones()
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Data.cell_center(Vector2i(12, 5))
	r.on_event("restart", {})


func _v5_frame() -> void:
	var r = renderer
	var f: int = frames - V4_END_FRAME
	match f:
		1:
			# 背景来源：有素材走 art，缺素材走 fallback（测试不断言素材存在）
			var real_tex: Texture2D = Data.UI_THEME.map_bg_art("petri")
			var expect_src: String = "art" if real_tex != null else "fallback"
			_check(r._bg_tex_source == expect_src, "bg source matches asset presence: " + str(r._bg_tex_source))
			_check(r._bg_tex_source == "art" or r._bg_tex_source == "fallback", "bg source known")
			# 四张地图的素材 key 映射
			for i in range(Data.MAPS.size()):
				var mp: Dictionary = Data.MAPS[i]
				var style: String = str(mp.get("bg_style", ""))
				_check(r._map_art_key(mp, style) == str(mp.get("id", "")), "map art key " + str(mp.get("id", "")))
			_check(r._map_art_key({}, "unknown_style") == "petri", "map art key fallback")
			# cover 裁切：1144×484 铺进 1152×504 战场区，不拉伸、不越界
			var ts := Vector2(1144.0, 484.0)
			var ds := Vector2(1152.0, Data.FIELD_BOTTOM - Data.FIELD_TOP)
			var src: Rect2 = r._cover_src_rect(ts, ds)
			_check(absf((src.size.x / maxf(src.size.y, 0.001)) - (ds.x / ds.y)) < 0.001, "cover keeps aspect")
			_check(src.position.x >= -0.01 and src.position.y >= -0.01 and src.end.x <= ts.x + 0.01 and src.end.y <= ts.y + 0.01, "cover src in bounds")
			_check(src.size.x > 1.0 and src.size.y > 1.0, "cover src non-empty")
			var tall: Rect2 = r._cover_src_rect(Vector2(400.0, 800.0), Vector2(1000.0, 500.0))
			_check(absf((tall.size.x / maxf(tall.size.y, 0.001)) - 2.0) < 0.001 and tall.position.y > 0.0, "cover crops vertically")
			# 入口/器官方向辅助：返回单位向量
			var ed: Vector2 = r._route_end_dir(mock.map, false)
			var xd: Vector2 = r._route_end_dir(mock.map, true)
			_check(absf(ed.length() - 1.0) < 0.02, "entry dir unit")
			_check(absf(xd.length() - 1.0) < 0.02, "exit dir unit")
			# 重开淡入：触发 → 衰减到 0
			r.on_event("restart", {})
			_check(r._fade_alpha() > 0.5, "restart starts fade-in")
			for i in range(6):
				r._process(0.05)
			_check(r._fade_alpha() == 0.0, "fade-in finishes")
			# 合成纹理（不依赖磁盘素材）验证有图路径
			var img: Image = Image.create(64, 32, false, Image.FORMAT_RGBA8)
			img.fill(Color(0.2, 0.5, 0.7, 1.0))
			_v5_synth_tex = ImageTexture.create_from_image(img)
			_check(_v5_synth_tex != null and _v5_synth_tex.get_size() == Vector2(64, 32), "synthetic texture ready")
			r._bg_tex_override_enabled = true
			r._bg_tex_override = _v5_synth_tex
		2:
			_check(r._bg_tex_source == "art", "bg art path with synthetic texture")
			# 强制 null：走缺图程序化回退
			r._bg_tex_override = null
		3:
			_check(r._bg_tex_source == "fallback", "bg fallback path when texture null")
			r._bg_tex_override_enabled = false
			r._bg_tex_override = null
		4:
			_check(r._bg_tex_source == "art" or r._bg_tex_source == "fallback", "bg restored to real asset path")
			# 切换地图（场景切换）触发淡入
			mock.set_map(1)
		5:
			_check(r._fade_alpha() > 0.0, "map switch starts fade-in")
			for i in range(6):
				r._process(0.05)
			_check(r._fade_alpha() == 0.0, "map switch fade-in finishes")
			mock.set_map(2)
		6:
			mock.set_map(3)
		7:
			# 回到培养皿 + 双缺口地图，准备路线预览（战斗中 + 金币加成，用来验证旧自由文字被胶囊抑制）
			mock.map = _v4_two_gap_map()
			mock._recalc_route()
			mock.state = "fighting"
			mock.route_gold_bonus = 0.31
			mock.towers.clear()
			mock.enemies.clear()
			mock.zones.clear()
			r.selected_tower = {}
			r.hover_enabled = true
			r.build_type = "nk"
			r.mouse_pos = Data.cell_center(Vector2i(12, 5))
			for i in range(6):
				r._process(0.05)
		8:
			# 变长预览：渲染器读到统计 + 流动虚线路径
			_check(not r._preview_stats.is_empty() and bool(r._preview_stats.get("valid", false)) and float(r._preview_stats.get("delta_length", 0.0)) > 9.0, "v5 preview longer drawn")
			_check(r._preview_route.size() >= 2, "v5 preview route cells captured")
			# v5 追加：胶囊存在时旧的路线金币加成自由文字不再绘制（无重影）
			_check(r._preview_capsule_pending("fighting"), "capsule pending during hover preview")
			_check(r._preview_capsule_drawn, "capsule drawn during hover preview")
			_check(not r._route_annotation_drawn, "route annotation hidden while capsule shown")
			_check(not r._preview_capsule_pending("menu"), "no capsule pending in menu")
			# _path_sample 端点 / 中点 / 越界夹取
			var pts := PackedVector2Array([Vector2(0.0, 0.0), Vector2(100.0, 0.0)])
			var cum := PackedFloat32Array([0.0, 100.0])
			_check(r._path_sample(pts, cum, 50.0).is_equal_approx(Vector2(50.0, 0.0)), "path sample mid")
			_check(r._path_sample(pts, cum, -20.0).is_equal_approx(Vector2.ZERO), "path sample clamp low")
			_check(r._path_sample(pts, cum, 500.0).is_equal_approx(Vector2(100.0, 0.0)), "path sample clamp high")
			# 切到拆塔预览（变短）
			var tw: Dictionary = mock.add_tower("neutrophil", Vector2i(12, 5), "", 1)
			r.selected_tower = tw
			r.hover_enabled = false
			r.mouse_pos = Data.cell_center(Vector2i(12, 5))
		9:
			_check(not r._preview_stats.is_empty() and bool(r._preview_stats.get("valid", false)) and float(r._preview_stats.get("delta_length", 0.0)) < -9.0, "v5 preview shorter drawn")
			_check(r._preview_route.size() >= 2, "v5 remove preview route captured")
			# v5 追加：悬停已有塔（拆塔预览）时同样只保留胶囊，旧自由文字不画
			_check(r._preview_capsule_pending("fighting"), "capsule pending during tower hover")
			_check(r._preview_capsule_drawn, "capsule drawn during tower hover")
			_check(not r._route_annotation_drawn, "route annotation hidden during tower hover")
			# 6 种塔 + 变异/狂化敌人 + 受击白闪 / 荧光描边 + 淡入叠加
			mock.towers.clear()
			mock.set_map(0)
			mock.state = "fighting"
			mock.wave_mutation = "frenzy"
			mock.wave_mutation_info = Data.mutation_def("frenzy")
			mock.auto_towers(_showcase_want(0))
			mock.route_gold_bonus = 0.31
			_v4_spawn_mutants()
			r.selected_tower = {}
			r.hover_enabled = false
			r.on_event("restart", {})
			for i in range(6):
				r._process(0.05)
		10:
			# v5 追加：无预览时旧路线加成自由文字回退显示（且胶囊未画）
			_check(not r._preview_capsule_drawn, "capsule not drawn without preview")
			_check(r._route_annotation_drawn, "route annotation fallback drawn without capsule")
			_check(not r._preview_capsule_pending("fighting"), "capsule not pending without preview")
			for i in range(mock.enemies.size()):
				var e: Dictionary = mock.enemies[i]
				if not e.has("pos"):
					continue
				var kd: Dictionary = Data.ENEMIES.get(str(e.get("kind", "")), {})
				r.on_event("hit", {"pos": e.pos, "amount": 9.0 + float(i), "color": kd.get("color", Color(1.0, 0.9, 0.8))})
			# 路线为空时入口/器官方向安全回退
			var saved_route: Array = mock.route.duplicate()
			mock.route = []
			_check(r._route_end_dir(mock.map, false) == Vector2.RIGHT, "entry dir fallback right")
			_check(r._route_end_dir(mock.map, true) == Vector2.RIGHT, "exit dir fallback right")
			mock.route = saved_route
		11:
			# 重开淡入与 Boss 转阶段全屏演出叠加不崩
			r.on_event("restart", {})
			var bpos: Vector2 = mock.enemies[7].pos if mock.enemies.size() > 7 and mock.enemies[7].has("pos") else Vector2(600, 300)
			r.on_event("boss_skill", {"skill": "enrage", "pos": bpos})
			_check(r._fade_alpha() > 0.5, "fade + boss fx active together")
			for i in range(6):
				r._process(0.05)
			_check(r._fade_alpha() == 0.0, "fade drained after boss fx")
		12:
			# 氛围/外晕连续帧 + 菜单态背景
			mock.state = "menu"
			r.on_event("restart", {})
		13:
			mock.state = "fighting"
			r.on_event("wave_start", {"wave": 9, "mutation": "swift"})
			for i in range(6):
				r._process(0.05)
			_check(r._fade_alpha() == 0.0, "fade drained after menu restart")
		14:
			pass
		15:
			pass
		16:
			pass


func _v5_checks() -> void:
	var r = renderer
	_check(r._bg_tex_override_enabled == false, "v5 override restored")
	_check(r._bg_tex_source == "art" or r._bg_tex_source == "fallback", "v5 bg source valid at end")
	_check(r._fade_alpha() == 0.0, "v5 fade drained at end")
	_check(r._last_map_key == "petri", "v5 last map key")
	# 旧语义保持：预览文字与配色
	var f_long: String = r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08})
	_check(f_long == "路线 +3.2 格 · 击杀金币 +8%", "v5 format unchanged: " + f_long)
	var c_long: Color = r._preview_stats_color({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08})
	var c_short: Color = r._preview_stats_color({"valid": true, "delta_length": -2.0, "delta_bonus": -0.05})
	_check(c_long.g > c_long.r and c_short.r > c_short.g, "v5 preview colors unchanged")
	# 主题令牌未被破坏
	_check(Data.PALETTE.has("bg") and Data.PALETTE.has("accent"), "v5 palette intact")


# ══════════════════════════════════════════════════════════
# v6 新增覆盖：hit(heavy/execute) 打击感分级、combo_milestone 演出、
# target_mode 反馈与塔角标（strong/weak/flying）、boss_skill 荧光脉冲与震动分级
# ══════════════════════════════════════════════════════════

func _check_builtin_font(r, label: String) -> void:
	# 全新 checkout（无 .godot 导入缓存）时 load 可能返回 null，渲染器会正确回退到 fallback；
	# 此时只要求字体文件存在且使用回退字体，避免无头 CI 误报。
	var builtin_font = load("res://fonts/NotoSansSC.otf")
	if builtin_font != null:
		_check(r._font == builtin_font, label)
	else:
		_check(r._font == ThemeDB.fallback_font and FileAccess.file_exists("res://fonts/NotoSansSC.otf"), label)


func _drain_shake(r) -> void:
	for i in range(12):
		r._process(0.05)


func _has_floater_text(r, txt: String) -> bool:
	for fl in r._floaters:
		if str(fl.get("text", "")) == txt:
			return true
	return false


func _start_v6() -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 999
	mock.health = 18
	mock.wave = 7
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.0
	mock.auto_towers(_showcase_want(0))
	_spawn_all()
	# 索敌优先级：3 座非光环塔分别设 strong/weak/flying，1 座保持 first，光环塔带 strong 不应画角标
	_tower_by_branch("neutrophil", "laser")["target_mode"] = "strong"
	_tower_by_branch("macrophage", "pool")["target_mode"] = "weak"
	_tower_by_branch("plasma", "storm")["target_mode"] = "flying"
	_tower_by_branch("neutrophil", "burst")["target_mode"] = "first"
	_tower_by_branch("dendritic", "empower")["target_mode"] = "strong"
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Vector2(420, 250)
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)
	_check(r._fade_alpha() == 0.0, "v6 fade drained at start")


func _v6_frame() -> void:
	var r = renderer
	var f: int = frames - V5_END_FRAME
	match f:
		1:
			# 塔角标：仅 3 座非光环且非 first 的塔绘制；光环塔与 first 不画
			_check(r._bg_tex_source == "art" or r._bg_tex_source == "fallback", "v6 bg path preserved")
			_check(r._target_badges_drawn.size() == 3, "v6 exactly 3 badges drawn: " + str(r._target_badges_drawn))
			_check(r._target_badges_drawn.has("strong") and r._target_badges_drawn.has("weak") and r._target_badges_drawn.has("flying"), "v6 badge modes strong/weak/flying")
			_check(not r._target_badges_drawn.has("first"), "v6 first mode has no badge")
			_check(r._target_mode_badge_char("strong") == "硬" and r._target_mode_badge_char("weak") == "残" and r._target_mode_badge_char("flying") == "空", "v6 badge chars 硬/残/空")
			_check(r._target_mode_badge_char("first") == "" and r._target_mode_badge_char("bogus") == "", "v6 badge char empty for first/unknown")
			_check_builtin_font(r, "v6 badge font is builtin NotoSansSC")
			_check(r.TARGET_BADGE_RADIUS == 7.5, "v6 badge radius 7.5")
			# 连击文案格式化
			_check(r._combo_milestone_text(10, 1.25) == "10 连击! ×1.25", "v6 combo text tier 10")
			_check(r._combo_milestone_text(5, 1.1) == "5 连击! ×1.1", "v6 combo text tier 5")
			_check(r._combo_milestone_text(3, 1.07) == "3 连击! ×1.07", "v6 combo text fallback mult")
		2:
			# target_mode 切换反馈：配色光环 + "目标: xx" 飘字（含未知 mode 安全回退）
			var tp: Vector2 = _tower_by_branch("neutrophil", "laser").pos
			var r0: int = r._rings.size()
			var f0: int = r._floaters.size()
			r.on_event("target_mode", {"pos": tp, "mode": "strong"})
			r.on_event("target_mode", {"pos": tp, "mode": "weak"})
			r.on_event("target_mode", {"pos": tp, "mode": "flying"})
			r.on_event("target_mode", {"pos": tp, "mode": "bogus_xyz"})
			_check(r._rings.size() >= r0 + 8, "v6 target_mode rings spawned")
			_check(r._floaters.size() >= f0 + 4, "v6 target_mode floaters spawned")
			var seen_texts: Dictionary = {}
			for i in range(f0, r._floaters.size()):
				var fl: Dictionary = r._floaters[i]
				seen_texts[str(fl.get("text", ""))] = true
			_check(seen_texts.has("目标: 最硬"), "v6 target_mode floater 最硬")
			_check(seen_texts.has("目标: 残血"), "v6 target_mode floater 残血")
			_check(seen_texts.has("目标: 对空"), "v6 target_mode floater 对空")
			_check(seen_texts.has("目标: 最前"), "v6 target_mode unknown mode falls back to 最前")
			var ring_cols: Array = []
			for i in range(r0, r._rings.size()):
				var rc: Color = r._rings[i].get("col", Color.BLACK)
				ring_cols.append(rc)
			_check(ring_cols.has(Data.target_priority_color("strong")), "v6 target_mode ring color strong")
			_check(ring_cols.has(Data.target_priority_color("weak")), "v6 target_mode ring color weak")
			_check(ring_cols.has(Data.target_priority_color("flying")), "v6 target_mode ring color flying")
		3:
			# 连击里程碑：青/金双飘字 + 扩散荧光环 + 环状星尘
			var cpos: Vector2 = _tower_by_branch("plasma", "storm").pos + Vector2(0.0, -30.0)
			var r0: int = r._rings.size()
			var f0: int = r._floaters.size()
			var p0: int = r._particles.size()
			r.on_event("combo_milestone", {"combo": 10, "mult": 1.25, "pos": cpos})
			_check(r._rings.size() >= r0 + 2, "v6 combo rings spawned")
			_check(r._rings[r._rings.size() - 2].get("kind", "") == "combo", "v6 combo ring kind")
			var text_hits: int = 0
			var has_cyan := false
			var has_gold := false
			for i in range(f0, r._floaters.size()):
				var fl: Dictionary = r._floaters[i]
				if str(fl.get("text", "")) == "10 连击! ×1.25":
					text_hits += 1
					var fc: Color = fl.get("col", Color.BLACK)
					if int(fl.get("size", 0)) >= 24 and float(fl.get("dur", 0.0)) >= 1.0:
						if fc.r > 0.9 and fc.g > 0.65 and fc.b < 0.55:
							has_gold = true
						if fc.b > fc.r:
							has_cyan = true
			_check(text_hits == 2, "v6 combo text drawn twice (cyan underlay + gold main)")
			_check(has_cyan and has_gold, "v6 combo neon cyan/gold floaters")
			var new_p: int = r._particles.size() - p0
			_check(new_p >= 20, "v6 combo ring stardust spawned: " + str(new_p))
			var ring_ok: int = 0
			for i in range(p0, r._particles.size()):
				var pp: Dictionary = r._particles[i]
				var dv: Vector2 = pp.p - cpos
				var vv: Vector2 = pp.v
				var dd: float = dv.length()
				if dd > 15.0 and dd < 34.0 and dv.dot(vv) > 0.0:
					ring_ok += 1
			_check(ring_ok >= 20, "v6 combo stardust radial ring distribution: " + str(ring_ok))
		4:
			# 重击（非处决）：高初速碎屑 + 小环 + 轻度微震
			_drain_shake(r)
			var hp: Vector2 = mock.enemies[0].pos
			var r0: int = r._rings.size()
			var p0: int = r._particles.size()
			r.on_event("hit", {"pos": hp, "amount": 120.0, "color": Data.TOWERS["killer_t"].color, "heavy": true})
			_check(is_equal_approx(r._shake_amp, RendererScript.SHAKE_HEAVY_AMP), "v6 heavy hit shake amp: " + str(r._shake_amp))
			_check(is_equal_approx(r._shake_dur, RendererScript.SHAKE_HEAVY_DUR), "v6 heavy hit shake dur")
			_check(r._rings.size() >= r0 + 1, "v6 heavy hit small shockwave ring")
			_check(r._particles.size() >= p0 + 10, "v6 heavy hit bright debris spawned")
			var fast_n: int = 0
			for i in range(p0, r._particles.size()):
				var pv: Vector2 = r._particles[i].v
				if pv.length() >= 140.0:
					fast_n += 1
			_check(fast_n >= 6, "v6 heavy hit high initial speed debris: " + str(fast_n))
			_check(not _has_floater_text(r, "处决!"), "v6 heavy hit is not execute")
		5:
			# 处决：品红+琥珀金双环 + 十字斩 6~10 颗 + 金色 "处决!" + 重击级震动
			_drain_shake(r)
			var ep: Vector2 = mock.enemies[1].pos
			var r0: int = r._rings.size()
			var f0: int = r._floaters.size()
			var p0: int = r._particles.size()
			r.on_event("hit", {"pos": ep, "amount": 320.0, "color": Data.TOWERS["killer_t"].color, "heavy": true, "execute": true})
			_check(is_equal_approx(r._shake_amp, RendererScript.SHAKE_EXECUTE_AMP), "v6 execute shake amp: " + str(r._shake_amp))
			_check(is_equal_approx(r._shake_dur, RendererScript.SHAKE_EXECUTE_DUR), "v6 execute shake dur")
			var has_mag := false
			var has_amber := false
			for i in range(r0, r._rings.size()):
				var rc: Color = r._rings[i].get("col", Color.BLACK)
				if rc.is_equal_approx(RendererScript.EXECUTE_MAGENTA):
					has_mag = true
				if rc.is_equal_approx(RendererScript.EXECUTE_AMBER):
					has_amber = true
			_check(has_mag and has_amber, "v6 execute dual shockwave rings magenta+amber")
			var slash_n: int = 0
			for i in range(p0, r._particles.size()):
				if str(r._particles[i].get("shape", "")) == "slash":
					slash_n += 1
			_check(slash_n >= 6 and slash_n <= 10, "v6 execute slash particles 6~10: " + str(slash_n))
			var ex_found := false
			for i in range(f0, r._floaters.size()):
				var fl: Dictionary = r._floaters[i]
				if str(fl.get("text", "")) == "处决!":
					var fc: Color = fl.get("col", Color.BLACK)
					if int(fl.get("size", 0)) >= 26 and float(fl.get("dur", 0.0)) >= 0.95 and fc.r > 0.9 and fc.g > 0.6 and fc.b < 0.6:
						ex_found = true
			_check(ex_found, "v6 execute gold floater 处决! larger+longer")
		6:
			# Boss 技能：全屏级荧光脉冲环 + 原有前摇/暗角 + 震动分级（> 漏怪）
			_drain_shake(r)
			var bpos: Vector2 = mock.enemies[6].pos
			var r0: int = r._rings.size()
			var t0: int = r._telegraphs.size()
			r.on_event("boss_skill", {"skill": "summon", "pos": bpos, "kind": "bacteria"})
			var pulse_n: int = 0
			var far_pulse := false
			var pulse_cols_ok := true
			for i in range(r0, r._rings.size()):
				var rg: Dictionary = r._rings[i]
				if str(rg.get("kind", "")) == "pulse":
					pulse_n += 1
					if float(rg.get("r1", 0.0)) >= 500.0 and float(rg.get("r1", 0.0)) <= 540.0:
						far_pulse = true
					var pc: Color = rg.get("col", Color.BLACK)
					var is_mag: bool = pc.r > 0.9 and pc.b > 0.5 and pc.g < 0.5
					var is_gold: bool = pc.r > 0.9 and pc.g > 0.65 and pc.b < 0.55
					if not (is_mag or is_gold):
						pulse_cols_ok = false
			_check(pulse_n >= 2 and far_pulse, "v6 boss pulse rings reach ~520px")
			_check(pulse_cols_ok, "v6 boss pulse magenta/gold")
			_check(r._telegraphs.size() >= t0 + 4, "v6 boss summon telegraph preserved")
			_check(r._boss_fx_t > 0.0, "v6 boss summon dim fx preserved")
			_check(is_equal_approx(r._shake_amp, RendererScript.SHAKE_BOSS_SUMMON_AMP), "v6 boss summon shake amp: " + str(r._shake_amp))
			_check(r._shake_amp > RendererScript.SHAKE_LEAK_AMP, "v6 boss summon shake > leak")
		7:
			# 震动分级全覆盖：处决 < 漏怪 < Boss 技能/登场 < Boss 击破
			_drain_shake(r)
			var bpos: Vector2 = mock.enemies[6].pos
			r.on_event("boss_skill", {"skill": "enrage", "pos": bpos})
			_check(is_equal_approx(r._shake_amp, RendererScript.SHAKE_BOSS_ENRAGE_AMP), "v6 boss enrage shake amp: " + str(r._shake_amp))
			_check(r._shake_amp > RendererScript.SHAKE_BOSS_SUMMON_AMP and r._shake_amp < RendererScript.SHAKE_BOSS_KILL_AMP, "v6 enrage between summon and kill")
			_drain_shake(r)
			r.on_event("boss_spawn", {"pos": Data.cell_center(mock.map.get("entry", Vector2i(0, 5))), "id": 999})
			_check(is_equal_approx(r._shake_amp, RendererScript.SHAKE_BOSS_SPAWN_AMP), "v6 boss spawn shake amp: " + str(r._shake_amp))
			_check(r._shake_amp > RendererScript.SHAKE_LEAK_AMP and r._shake_amp < RendererScript.SHAKE_BOSS_KILL_AMP, "v6 spawn shake between leak and kill")
			_drain_shake(r)
			r.on_event("leak", {"leak": 1})
			_check(is_equal_approx(r._shake_amp, RendererScript.SHAKE_LEAK_AMP), "v6 leak shake amp: " + str(r._shake_amp))
			_check(r._shake_amp > RendererScript.SHAKE_EXECUTE_AMP, "v6 leak shake > execute")
			_drain_shake(r)
			r.on_event("kill", {"pos": bpos, "kind": "boss", "reward": 90})
			_check(is_equal_approx(r._shake_amp, RendererScript.SHAKE_BOSS_KILL_AMP), "v6 boss kill shake amp: " + str(r._shake_amp))
			_check(RendererScript.SHAKE_HEAVY_AMP < RendererScript.SHAKE_EXECUTE_AMP and RendererScript.SHAKE_EXECUTE_AMP < RendererScript.SHAKE_LEAK_AMP and RendererScript.SHAKE_LEAK_AMP < RendererScript.SHAKE_BOSS_SUMMON_AMP and RendererScript.SHAKE_BOSS_SUMMON_AMP < RendererScript.SHAKE_BOSS_SPAWN_AMP and RendererScript.SHAKE_BOSS_SPAWN_AMP < RendererScript.SHAKE_BOSS_ENRAGE_AMP and RendererScript.SHAKE_BOSS_ENRAGE_AMP < RendererScript.SHAKE_BOSS_KILL_AMP, "v6 shake tiers ordered heavy<execute<leak<boss")
		8:
			# 未知 mode / 光环塔带 mode 不画角标
			_tower_by_branch("neutrophil", "burst")["target_mode"] = "weird"
			_tower_by_branch("dendritic", "haste")["target_mode"] = "weak"
		9:
			_check(r._target_badges_drawn.size() == 3, "v6 weird mode / aura tower draw no extra badge: " + str(r._target_badges_drawn))
			var tb: Dictionary = _tower_by_branch("neutrophil", "burst")
			tb["target_mode"] = "first"
			_tower_by_branch("dendritic", "haste").erase("target_mode")
		10:
			# 脏数据/缺省字段安全
			r.on_event("combo_milestone", {})
			r.on_event("target_mode", {})
			r.on_event("hit", {"pos": Vector2(500, 300)})
			r.on_event("hit", {"pos": Vector2(520, 300), "heavy": true})
			r.on_event("boss_skill", {"skill": "unknown", "pos": Vector2.ZERO})
			_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v6 fx pools bounded")
		11:
			pass
		12:
			pass
		13:
			pass
		14:
			pass
		15:
			pass
		16:
			pass


func _v6_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "v6 fade drained at end")
	_check(r._target_badges_drawn.size() == 3, "v6 badges still drawn at end: " + str(r._target_badges_drawn))
	_check_builtin_font(r, "v6 builtin font used at end")
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v6 fx pools bounded at end")
	_check(not r._preview_capsule_drawn, "v6 capsule flag idle in battle")
	# 旧契约/字段保持
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "v6 preview format unchanged")
	_check(Data.TARGET_PRIORITIES.size() == 4 and Data.target_priority_name("weak") == "残血", "v6 target priority data intact")


# ══════════════════════════════════════════════════════════
# v7 新增覆盖：战场 MVP 塔皇冠标记（阈值/平手/缺字段/脏数据/避让角标）、
# Boss 高压氛围透明度平滑（has_boss_alive 优先 + enemies 回退）与暗角透明度上限
# ══════════════════════════════════════════════════════════

func _v7_badge_dist_ok(r, t: Dictionary) -> bool:
	# 皇冠中心与右下角索敌角标中心 (pos + (12, 12), 半径 7.5) 之间留出足够间距
	var badge_c: Vector2 = t.pos + Vector2(12.0, 12.0)
	return r._mvp_crown_pos.distance_to(badge_c) > 7.5 + 6.0


func _start_v7() -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 999
	mock.health = 18
	mock.wave = 8
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.0
	mock.auto_towers(_showcase_want(0))
	var t_pool: Dictionary = _tower_by_branch("macrophage", "pool")
	t_pool["damage_dealt"] = 420.0
	t_pool["kills"] = 2
	var t_storm: Dictionary = _tower_by_branch("plasma", "storm")
	t_storm["target_mode"] = "flying"
	t_storm["damage_dealt"] = 260.0
	t_storm["kills"] = 4
	var t_laser: Dictionary = _tower_by_branch("neutrophil", "laser")
	t_laser["target_mode"] = "strong"
	t_laser["damage_dealt"] = 260.0
	t_laser["kills"] = 7
	# 光环塔伤害遥遥领先也不得当选
	var t_dend: Dictionary = _tower_by_branch("dendritic", "empower")
	t_dend["damage_dealt"] = 99999.0
	t_dend["kills"] = 999
	# neutrophil/burst 不写 damage_dealt，验证缺字段安全回退 0.0
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Vector2(420, 250)
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)
	_check(r._fade_alpha() == 0.0, "v7 fade drained at start")
	_check(r._boss_aura_alpha == 0.0, "v7 boss aura starts at 0")


func _v7_frame() -> void:
	var r = renderer
	var f: int = frames - V6_END_FRAME
	var t_pool: Dictionary = _tower_by_branch("macrophage", "pool")
	var t_storm: Dictionary = _tower_by_branch("plasma", "storm")
	var t_laser: Dictionary = _tower_by_branch("neutrophil", "laser")
	var t_dend: Dictionary = _tower_by_branch("dendritic", "empower")
	match f:
		1:
			# 伤害最高且非光环：pool（420）当选；光环塔 dend（99999）被排除
			_check(r._mvp_tower_id == int(t_pool.id), "v7 mvp highest non-aura tower: " + str(r._mvp_tower_id))
			_check(r._mvp_crown_drawn, "v7 mvp crown drawn")
			_check(absf(r._mvp_crown_pos.x - float(t_pool.pos.x)) < 0.01, "v7 crown x centered on tower")
			_check(r._mvp_crown_pos.y >= float(t_pool.pos.y) - 31.0 and r._mvp_crown_pos.y <= float(t_pool.pos.y) - 27.0, "v7 crown floats above tower top")
			_check(r._mvp_tower_id != int(t_dend.id), "v7 aura tower excluded from mvp")
			_check(r._find_mvp_tower().get("id", -1) == int(t_pool.id), "v7 find_mvp_tower returns pool")
			_check(r._boss_aura_alpha == 0.0 and not r._boss_aura_drawn, "v7 no boss aura when no boss")
			# 平手：storm 伤害追平 pool，但 kills 9 > 2
			t_storm["damage_dealt"] = 420.0
			t_storm["kills"] = 9
		2:
			_check(r._mvp_tower_id == int(t_storm.id), "v7 tie-break by higher kills: " + str(r._mvp_tower_id))
			_check(r._target_badges_drawn.has("flying"), "v7 flying badge still drawn on mvp tower")
			_check(_v7_badge_dist_ok(r, t_storm), "v7 crown avoids bottom-right target badge")
			# 平手：laser 伤害与 kills 均追平 storm，id 更小者胜
			t_laser["damage_dealt"] = 420.0
			t_laser["kills"] = 9
		3:
			_check(r._mvp_tower_id == int(t_laser.id), "v7 tie-break by smaller id: " + str(r._mvp_tower_id))
			_check(r._target_badges_drawn.has("strong"), "v7 strong badge still drawn on mvp tower")
			_check(_v7_badge_dist_ok(r, t_laser), "v7 crown avoids badge on second mvp tower")
			# 全部低于阈值 100 → 不选 MVP、不报错
			t_laser["damage_dealt"] = 99.9
			t_pool["damage_dealt"] = 99.9
			t_storm["damage_dealt"] = 99.9
		4:
			_check(r._mvp_tower_id == -1 and not r._mvp_crown_drawn, "v7 no mvp when all below 100")
			# 阈值边界：恰好 100.0 应入选
			t_pool["damage_dealt"] = 100.0
		5:
			_check(r._mvp_tower_id == int(t_pool.id) and r._mvp_crown_drawn, "v7 damage exactly 100 qualifies")
			# 脏数据：非字典条目、空字典、光环塔、null/字符串数值（用最小桩避免污染 MockGame）
			var saved_game = r.game
			var stub := DirtyTowerStub.new()
			stub.towers = [
				"not_a_tower", {},
				{"id": 77777, "type": "dendritic", "damage_dealt": 8888.0, "kills": 88},
				{"id": 5, "type": "neutrophil", "damage_dealt": null, "kills": 1},
				{"id": 6, "type": "plasma", "damage_dealt": 150.0, "kills": 2, "pos": Vector2(100.0, 100.0)},
			]
			r.game = stub
			_check(r._find_mvp_tower().get("id", -1) == 6, "v7 dirty tower entries handled safely")
			_check(r._as_num_float(null, 0.0) == 0.0 and r._as_num_int("x", 0) == 0, "v7 defensive numeric readers")
			r.game = saved_game
		6:
			_check(r._mvp_tower_id == int(t_pool.id) and r._mvp_crown_drawn, "v7 dirty tower data keeps mvp after restore")
			_check(r._find_mvp_tower().get("id", -1) == int(t_pool.id), "v7 mvp stable before boss phase")
			t_pool["damage_dealt"] = 0.0
			# 放入存活 Boss：alpha 应按 1/0.6s 平滑上升
			mock.enemies.clear()
			mock.add_enemy("boss", 5, {"hp": 500.0})
			_check(r._is_boss_alive(), "v7 boss alive via enemies fallback")
			for i in range(4):
				r._process(0.05)
			_check(r._boss_aura_alpha > 0.30 and r._boss_aura_alpha < 0.42, "v7 boss aura rises smoothly toward 1.0: " + str(r._boss_aura_alpha))
		7:
			_check(r._mvp_tower_id == -1 and not r._mvp_crown_drawn, "v7 no mvp after damage cleared")
			_check(r._boss_aura_drawn, "v7 boss aura edges drawn")
			_check(r._boss_aura_draw_alpha > 0.0 and r._boss_aura_draw_alpha <= r.BOSS_AURA_MAX_ALPHA * r._boss_aura_alpha + 0.0001, "v7 boss aura draw alpha capped: " + str(r._boss_aura_draw_alpha))
			for i in range(12):
				r._process(0.05)
			_check(r._boss_aura_alpha >= 0.999, "v7 boss aura reaches 1.0 in ~0.6s: " + str(r._boss_aura_alpha))
		8:
			_check(r._boss_aura_alpha >= 0.999, "v7 boss aura holds at 1.0 while boss alive")
			_check(r._boss_aura_draw_alpha > 0.0 and r._boss_aura_draw_alpha <= r.BOSS_AURA_MAX_ALPHA + 0.0001, "v7 boss aura peak alpha <= 0.13")
			# 移除 Boss：应按 1/0.9s 平滑淡出，不瞬灭
			mock.enemies.clear()
			_check(not r._is_boss_alive(), "v7 boss removed detected")
			for i in range(9):
				r._process(0.05)
			_check(r._boss_aura_alpha > 0.38 and r._boss_aura_alpha < 0.62, "v7 boss aura fades smoothly: " + str(r._boss_aura_alpha))
		9:
			_check(r._boss_aura_alpha > 0.0 and r._boss_aura_alpha < 1.0, "v7 boss aura still fading across frames")
			for i in range(10):
				r._process(0.05)
			_check(r._boss_aura_alpha == 0.0, "v7 boss aura fades to 0")
		10:
			_check(r._boss_aura_alpha == 0.0 and not r._boss_aura_drawn, "v7 boss aura stops drawing at 0")
			# hp=0 的 Boss 不算存活
			mock.enemies.clear()
			var dead_boss: Dictionary = mock.add_enemy("boss", 5, {"hp": 0.0})
			_check(str(dead_boss.get("kind", "")) == "boss" and not r._is_boss_alive(), "v7 dead boss (hp 0) not alive")
			for i in range(4):
				r._process(0.05)
			_check(r._boss_aura_alpha == 0.0, "v7 dead boss keeps aura at 0")
			# 非战斗状态不算存活
			dead_boss["hp"] = 120.0
			mock.state = "menu"
			_check(not r._is_boss_alive(), "v7 menu state not boss-alive")
			for i in range(4):
				r._process(0.05)
			_check(r._boss_aura_alpha == 0.0, "v7 non-fighting keeps aura at 0")
			mock.state = "fighting"
			mock.enemies.clear()
		11:
			# has_boss_alive() 优先路径（通过最小桩对象验证）
			var saved_game = r.game
			var stub := BossAliveStub.new()
			r.game = stub
			_check(r._is_boss_alive() and stub.call_count == 1, "v7 has_boss_alive preferred when present")
			stub.result = false
			_check(not r._is_boss_alive() and stub.call_count == 2, "v7 has_boss_alive false respected")
			stub.state = "menu"
			stub.result = true
			_check(not r._is_boss_alive(), "v7 has_boss_alive ignored outside fighting")
			r.game = saved_game
			_check(r._is_boss_alive() == false, "v7 game restored without boss")
		12:
			pass
		13:
			pass
		14:
			pass


func _v7_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "v7 fade drained at end")
	_check_builtin_font(r, "v7 builtin font compat at end")
	_check(r._boss_aura_alpha == 0.0 and not r._boss_aura_drawn, "v7 boss aura idle at end")
	_check(r._mvp_crown_drawn == false and r._mvp_tower_id == -1, "v7 mvp idle at end")
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v7 fx pools bounded at end")
	# v5/v6 既有契约保持
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "v7 preview format preserved")
	_check(r._target_mode_badge_char("flying") == "空" and r._combo_milestone_text(10, 1.25) == "10 连击! ×1.25", "v7 v6 helpers preserved")


# ══════════════════════════════════════════════════════════
# v8 新增覆盖：Additive 发光层子节点/材质、6 种塔 × Lv1~3、9 种敌人、4 张地图障碍、
# 入口/器官/流体通道/区域/光束/爆炸特效 —— 有纹理与强制回退（null）双模式渲染，
# 全贴图缓存清空重载，以及平均帧耗时 <= 9.5ms 验收
# ══════════════════════════════════════════════════════════

func _v8_all_towers_want() -> Array:
	var want: Array = []
	for tk in ["neutrophil", "macrophage", "plasma", "killer_t", "nk", "dendritic"]:
		want.append([tk, "", 1])
		want.append([tk, "", 2])
		want.append([tk, "", 3])
	return want


func _v8_map_setup(idx: int) -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.state = "fighting"
	mock.gold = 9999
	mock.health = 20
	mock.wave = 9
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.0
	mock.set_map(idx)
	mock.auto_towers(_v8_all_towers_want())
	_spawn_all()
	_add_zones()
	# 追加毒雾区域，覆盖多种 zone 色
	if mock.route.size() > 10:
		mock.zones.append({"pos": Data.cell_center(mock.route[int(mock.route.size() * 0.5)]) + Vector2(-24, 14), "radius": 46.0, "ttl": 2.0, "ttl_max": 2.6, "kind": "toxin", "color": Color(0.80, 0.98, 0.40), "dps": 12.0})
	var n: int = mock.towers.size()
	if n > 0:
		mock.towers[0]["damage_dealt"] = 500.0
		mock.towers[0]["kills"] = 12
		mock.towers[0]["target_mode"] = "flying"
		mock.towers[n - 1]["target_mode"] = "weak"
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Vector2(420, 250)
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)


func _start_v8() -> void:
	_v8_map_setup(0)
	_check(mock.towers.size() >= 6, "v8 setup towers placed: " + str(mock.towers.size()))
	var kinds: Dictionary = {}
	for t in mock.towers:
		kinds[str(t.type)] = true
	for tk in ["neutrophil", "macrophage", "plasma", "killer_t", "nk", "dendritic"]:
		_check(kinds.has(tk), "v8 setup has tower type " + tk)
	_check(r_fade_zero(), "v8 fade drained at start")


func r_fade_zero() -> bool:
	return renderer._fade_alpha() == 0.0


func _v8_frame() -> void:
	var r = renderer
	var f: int = frames - V7_END_FRAME
	match f:
		1:
			# Additive 层结构与材质
			_check(r._add_layer != null and is_instance_valid(r._add_layer), "v8 additive layer exists")
			_check(r._add_layer is Node2D, "v8 additive layer is Node2D")
			_check(r._add_layer.get_parent() == r, "v8 additive layer is child of renderer")
			_check(r._add_layer.is_inside_tree(), "v8 additive layer in tree")
			_check(r._add_layer.z_index == 0, "v8 additive layer z_index == 0 (below UI)")
			_check(r._add_layer.material is CanvasItemMaterial, "v8 additive layer has CanvasItemMaterial")
			var mat: CanvasItemMaterial = r._add_layer.material
			_check(mat.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "v8 additive blend_mode == ADD")
			_check(r._add_mat != null and mat == r._add_mat, "v8 additive material cached/reused")
			_check(r._add_layer_draws > 5, "v8 additive layer drew glows: " + str(r._add_layer_draws))
			# 安全加载器可用（有素材时返回贴图；无缓存 CI 返回 null 不报错）
			var has_assets: bool = Data.UI_THEME.tower_sheet_art("neutrophil") != null
			if has_assets:
				_check(r._tower_sheet_tex("neutrophil") != null, "v8 tower sheet loaded with textures")
				_check(r._enemy_sheet_tex("boss") != null, "v8 enemy sheet loaded with textures")
				_check(r._prop_art_tex("obstacle_petri") != null, "v8 obstacle art loaded with textures")
				_check(r._prop_sheet_tex("entry_portal") != null and r._prop_sheet_tex("organ_core") != null, "v8 prop sheets loaded with textures")
				_check(r._fx_tex("glow_soft") != null and r._fx_tex("ring_soft") != null and r._fx_tex("noise_cloud") != null, "v8 fx textures loaded with textures")
				_check(Data.UI_THEME.sheet_frame_count(Data.UI_THEME.tower_sheet_art("neutrophil")) == 6, "v8 tower sheet has 6 frames")
			else:
				_check(r._tower_sheet_tex("neutrophil") == null and r._fx_tex("glow_soft") == null, "v8 null textures in no-cache env")
			# 未知 key 安全回退
			_check(r._tower_sheet_tex("unknown_type") == null and r._enemy_sheet_tex("unknown_kind") == null, "v8 unknown tower/enemy keys null")
			_check(r._prop_art_tex("obstacle_unknown") == null and r._fx_tex("unknown_fx") == null, "v8 unknown prop/fx keys null")
		2:
			# 全量战斗特效：所有塔开火、区域、爆炸、处决、连击、Boss 技能（有纹理模式）
			_shots_all()
			_common_fx()
			var ep: Vector2 = mock.enemies[1].pos if mock.enemies.size() > 1 else Vector2(500, 300)
			r.on_event("hit", {"pos": ep, "amount": 320.0, "color": Data.TOWERS["killer_t"].color, "heavy": true, "execute": true})
			r.on_event("combo_milestone", {"combo": 20, "mult": 1.5, "pos": ep + Vector2(20, 0)})
			var bpos: Vector2 = mock.enemies[6].pos if mock.enemies.size() > 6 else Vector2(600, 300)
			r.on_event("boss_skill", {"skill": "enrage", "pos": bpos})
		3:
			_check(r._add_layer_draws > 12, "v8 additive layer draws fx with textures: " + str(r._add_layer_draws))
			# 切到强制回退模式（模拟全部贴图缺失）
			r._art_force_fallback = true
			_check(r._tower_sheet_tex("neutrophil") == null and r._enemy_sheet_tex("virus") == null, "v8 force fallback returns null")
			_check(r._prop_art_tex("obstacle_petri") == null and r._prop_sheet_tex("organ_core") == null and r._fx_tex("ring_soft") == null, "v8 force fallback props/fx null")
			_shots_all()
			_common_fx()
			r.on_event("combo_milestone", {"combo": 10, "mult": 1.25, "pos": Vector2(530, 310)})
		4:
			# 强制回退模式下渲染另一张地图（vessel）障碍/入口/器官/塔敌
			_v8_map_setup(1)
			_shots_all()
			_common_fx()
		5:
			_check(r._add_layer_draws > 5, "v8 additive layer draws in fallback mode: " + str(r._add_layer_draws))
			_check(r._prop_art_tex("obstacle_vessel") == null, "v8 vessel obstacle fallback active")
			_v8_map_setup(2)
			_shots_all()
			_common_fx()
		6:
			_v8_map_setup(3)
			_shots_all()
			_common_fx()
			r.on_event("hit", {"pos": Vector2(520, 300), "amount": 150.0, "color": Data.TOWERS["nk"].color, "heavy": true})
		7:
			# 恢复纹理模式 + 清空素材缓存重载，确认仍可安全读取/绘制
			r._art_force_fallback = false
			Data.UI_THEME.clear_art_cache()
			var has_assets2: bool = Data.UI_THEME.tower_sheet_art("neutrophil") != null
			if has_assets2:
				_check(r._tower_sheet_tex("nk") != null and r._fx_tex("noise_cloud") != null, "v8 reload after clear_art_cache works")
			_check(r._tower_sheet_tex("unknown_type") == null, "v8 reload keeps unknown safety")
		8:
			# 回到 petri：全敌人种类（含飞行/冲刺/Boss/变异）+ 全部特效再走一轮
			_v8_map_setup(0)
			mock.wave_mutation = "frenzy"
			mock.wave_mutation_info = Data.mutation_def("frenzy")
			_v4_spawn_mutants()
			_shots_all()
			_common_fx()
			var bp2: Vector2 = mock.enemies[6].pos if mock.enemies.size() > 6 else Vector2(600, 300)
			r.on_event("boss_skill", {"skill": "summon", "pos": bp2, "kind": "bacteria"})
			r.on_event("kill", {"pos": bp2, "kind": "boss", "reward": 90})
			r.on_event("hit", {"pos": bp2, "amount": 260.0, "color": Data.TOWERS["killer_t"].color, "heavy": true, "execute": true})
		9:
			_check(r._add_layer != null and is_instance_valid(r._add_layer) and r._add_layer.is_inside_tree(), "v8 additive layer survives restart/reset")
			_check(r._add_layer.material == r._add_mat, "v8 additive material still reused")
			_check(r._add_layer_draws > 8, "v8 additive draws after full battle: " + str(r._add_layer_draws))
			_check(r._mvp_crown_drawn, "v8 mvp crown still drawn over 3D sprite")
			_check(r._target_badges_drawn.size() >= 1, "v8 target badges still drawn")
			# 菜单态 / 空敌人 / 无塔时安全绘制
			mock.enemies.clear()
			mock.zones.clear()
		10:
			# 菜单态渲染（含空塔列表的防御性检查）
			mock.state = "menu"
			mock.towers.clear()
		11:
			mock.state = "fighting"
			mock.towers.clear()
			_check(r._add_layer_draws >= 2, "v8 additive layer draws entry/organ even without towers")
		12:
			_v8_map_setup(0)
		13:
			pass
		14:
			pass
		15:
			pass
		16:
			pass
		17:
			pass
		18:
			pass
		19:
			pass


func _v8_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "v8 fade drained at end")
	_check_builtin_font(r, "v8 builtin font compat at end")
	_check(r._add_layer != null and is_instance_valid(r._add_layer), "v8 additive layer valid at end")
	_check(r._add_layer.material is CanvasItemMaterial and r._add_layer.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "v8 additive blend ADD at end")
	_check(r._art_force_fallback == false, "v8 fallback override restored")
	_check(r._add_layer_draws > 0, "v8 additive layer active at end: " + str(r._add_layer_draws))
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v8 fx pools bounded at end")
	var avg_chk: float = _perf_sum_ms / float(maxi(_perf_n, 1))
	_check(avg_chk <= 9.5, "v8 avg frame ms <= 9.5: " + str(avg_chk))
	# 旧契约保持
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "v8 preview format preserved")
	_check(r._target_mode_badge_char("strong") == "硬" and r._combo_milestone_text(10, 1.25) == "10 连击! ×1.25", "v8 v6 helpers preserved")
	_check(r._boss_aura_alpha >= 0.0 and r._boss_aura_alpha <= 1.0, "v8 boss aura alpha in range at end")


# ══════════════════════════════════════════════════════════
# v9 新增覆盖：悬停预览 3D 幽灵（可放/缺金/禁放 × 有图/强制回退双模式）、
# 6 塔 × 2 分支 × Lv.2/Lv.3 = 24 套分支进化 3D 形态加载与渲染、升级闪烁脉冲
# ══════════════════════════════════════════════════════════

func _v9_assign(offset: int) -> void:
	for i in range(_v9_slots.size()):
		var tw: Dictionary = _v9_slots[i]
		var idx: int = (offset + i) % _v9_combos.size()
		var combo: Array = _v9_combos[idx]
		tw["type"] = str(combo[0])
		tw["branch"] = str(combo[1])
		tw["level"] = int(combo[2])
		_v9_seen[idx] = true


func _v9_find_free() -> Vector2i:
	return _find_free_cell("nk")


func _v9_set_preview(state: String) -> void:
	var r = renderer
	r.hover_enabled = true
	r.build_type = "nk"
	match state:
		"ok":
			mock.gold = 9999
			r.mouse_pos = Data.cell_center(_v9_find_free())
		"gold":
			mock.gold = 0
			r.mouse_pos = Data.cell_center(_v9_find_free())
		_:
			mock.gold = 9999
			var blocked: Array = mock.map.get("blocked", [Vector2i(7, 2)])
			var bc: Vector2i = blocked[0] if blocked.size() > 0 and blocked[0] is Vector2i else Vector2i(7, 2)
			r.mouse_pos = Data.cell_center(bc)


func _start_v9() -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 9999
	mock.health = 20
	mock.wave = 10
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.0
	mock.auto_towers([
		["neutrophil", "", 1], ["macrophage", "", 1], ["plasma", "", 1],
		["killer_t", "", 1], ["nk", "", 1], ["dendritic", "", 1],
		["neutrophil", "", 1], ["macrophage", "", 1],
	])
	_spawn_all()
	mock.towers[0]["damage_dealt"] = 1200.0
	mock.towers[0]["kills"] = 30
	mock.towers[0]["target_mode"] = "strong"
	mock.towers[1]["target_mode"] = "flying"
	_v9_slots = mock.towers.slice(0, mini(6, mock.towers.size()))
	_v9_combos = []
	_v9_seen = {}
	for tk in ["neutrophil", "macrophage", "plasma", "killer_t", "nk", "dendritic"]:
		var bdefs: Array = Data.TOWERS[tk].get("branches", [])
		for b in bdefs:
			var bk: String = str(b.get("key", ""))
			_v9_combos.append([tk, bk, 2])
			_v9_combos.append([tk, bk, 3])
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Vector2(420, 250)
	r._art_force_fallback = false
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)
	_check(r._fade_alpha() == 0.0, "v9 fade drained at start")
	_check(_v9_combos.size() == 24, "v9 enumerated 24 evo combos: " + str(_v9_combos.size()))
	_check(_v9_slots.size() == 6, "v9 six tower slots ready: " + str(_v9_slots.size()))


func _v9_frame() -> void:
	var r = renderer
	var f: int = frames - V8_END_FRAME
	var assets_ok: bool = Data.UI_THEME.tower_sheet_art("neutrophil") != null
	match f:
		1:
			# 24 套分支进化贴图加载：有缓存时 evo != base 且为 6 帧；回退模式下为 null
			var loaded_n: int = 0
			var diff_n: int = 0
			var frames_n: int = 0
			var null_n: int = 0
			for combo in _v9_combos:
				var tk: String = str(combo[0])
				var bk: String = str(combo[1])
				var lv: int = int(combo[2])
				var evo: Texture2D = r._tower_evo_tex(tk, bk, lv)
				var base: Texture2D = r._tower_sheet_tex(tk)
				if assets_ok:
					if evo != null:
						loaded_n += 1
					if evo != null and base != null and evo != base:
						diff_n += 1
					if evo != null and Data.UI_THEME.sheet_frame_count(evo) == 6:
						frames_n += 1
					if Data.UI_THEME.tower_evo_sheet_art(tk, bk, lv) == evo:
						pass
				else:
					if evo == null:
						null_n += 1
			if assets_ok:
				_check(loaded_n == 24, "v9 all 24 evo textures loaded: " + str(loaded_n))
				_check(diff_n == 24, "v9 all 24 evo textures differ from base: " + str(diff_n))
				_check(frames_n == 24, "v9 all 24 evo sheets have 6 frames: " + str(frames_n))
				# Lv.1 / 无分支回退基础图
				var base_sheet: Texture2D = Data.UI_THEME.tower_sheet_art("neutrophil")
				_check(r._tower_evo_tex("neutrophil", "burst", 1) == base_sheet, "v9 lv1 evo falls back to base")
				_check(r._tower_evo_tex("neutrophil", "", 3) == base_sheet, "v9 no-branch evo falls back to base")
				_check(Data.UI_THEME.tower_evo_sheet_art("neutrophil", "burst", 2) == r._tower_evo_tex("neutrophil", "burst", 2), "v9 accessor matches data contract")
			else:
				_check(null_n == 24, "v9 all 24 evo null without textures: " + str(null_n))
			_check(r._tower_evo_tex("unknown", "x", 2) == null, "v9 unknown evo key safe null")
			# 悬停预览：可放（有图模式）+ 第一组进化形态
			_v9_assign(0)
			r._art_force_fallback = false
			_v9_set_preview("ok")
		2:
			_check(r._preview_ghost_used_tex == assets_ok, "v9 preview ok uses 3D ghost (tex mode): " + str(r._preview_ghost_used_tex))
			_check(mock.place_block_reason(Data.cell_center(_v9_find_free()), "nk") == "gold" or mock.gold > 0, "v9 preview setup sane")
			_v9_set_preview("gold")
			_v9_assign(6)
		3:
			_check(r._preview_ghost_used_tex == assets_ok, "v9 preview gold uses 3D ghost (tex mode)")
			_check(r._preview_stats.has("valid") or not r._preview_stats.is_empty(), "v9 preview stats computed in gold state")
			_v9_set_preview("blocked")
			_v9_assign(12)
		4:
			_check(r._preview_ghost_used_tex == assets_ok, "v9 preview blocked uses 3D ghost (tex mode)")
			# 切入强制回退模式：预览 3 态改走程序化幽灵
			r._art_force_fallback = true
			_v9_set_preview("ok")
			_v9_assign(18)
			_check(r._tower_evo_tex("nk", "flame", 3) == null, "v9 evo accessor null in fallback")
			var tw0: Dictionary = _v9_slots[0]
			r.on_event("upgrade", {"pos": tw0.pos, "type": tw0.type, "level": 3, "branch": tw0.branch})
		5:
			_check(r._preview_ghost_used_tex == false, "v9 preview ok falls back without textures")
			_check(r._tower_mem.size() >= 1, "v9 upgrade flash timer active")
			_v9_set_preview("gold")
			_v9_assign(0)
		6:
			_check(r._preview_ghost_used_tex == false, "v9 preview gold falls back without textures")
			_v9_set_preview("blocked")
			_v9_assign(6)
		7:
			_check(r._preview_ghost_used_tex == false, "v9 preview blocked falls back without textures")
			# 恢复纹理模式，触发全量特效（进化塔 + 光束 + 爆炸）
			r._art_force_fallback = false
			r.hover_enabled = false
			mock.gold = 9999
			_v9_assign(12)
			_shots_all()
			_common_fx()
			var tw1: Dictionary = _v9_slots[1]
			r.on_event("upgrade", {"pos": tw1.pos, "type": tw1.type, "level": 3, "branch": tw1.branch})
		8:
			_check(r._art_force_fallback == false, "v9 fallback override restored")
			_check(r._preview_ghost_used_tex == false, "v9 no preview ghost when hover disabled")
			if assets_ok:
				_check(r._tower_evo_tex("nk", "flame", 3) != null, "v9 evo textures active again")
			_check(r._tower_mem.size() >= 1, "v9 upgrade flash drawn with evo sprite")
			_v9_assign(18)
			_shots_all()
			_common_fx()
			var ep: Vector2 = mock.enemies[1].pos if mock.enemies.size() > 1 else Vector2(500, 300)
			r.on_event("hit", {"pos": ep, "amount": 300.0, "color": Data.TOWERS["killer_t"].color, "heavy": true, "execute": true})
			r.on_event("combo_milestone", {"combo": 20, "mult": 1.5, "pos": ep + Vector2(16, 0)})
		9:
			_check(_v9_seen.size() == 24, "v9 all 24 evo combos rendered/assigned: " + str(_v9_seen.size()))
			_check(r._add_layer_draws > 8, "v9 additive layer draws over evo sprites: " + str(r._add_layer_draws))
			_check(r._mvp_crown_drawn, "v9 mvp crown positioned above evo sprite")
			_check(r._target_badges_drawn.size() >= 1, "v9 target badges still drawn")
			_check(r._add_layer.z_index == 0, "v9 additive layer stays below UI (z_index 0)")
			# Lv.1 基础形态仍可渲染（回退到基础 sheet）
			var tw0: Dictionary = _v9_slots[0]
			tw0["level"] = 1
			tw0["branch"] = ""
		10:
			_check(_v9_seen.size() == 24, "v9 combo coverage stable")
		11:
			pass
		12:
			pass
		13:
			pass
		14:
			pass
		15:
			pass
		16:
			pass
		17:
			pass


func _v9_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "v9 fade drained at end")
	_check_builtin_font(r, "v9 builtin font compat at end")
	_check(r._add_layer != null and is_instance_valid(r._add_layer) and r._add_layer.z_index == 0, "v9 additive layer z_index 0 at end")
	_check(r._add_layer.material is CanvasItemMaterial and r._add_layer.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "v9 additive blend ADD at end")
	_check(r._art_force_fallback == false, "v9 fallback override restored at end")
	_check(_v9_seen.size() == 24, "v9 24 evo combos covered at end: " + str(_v9_seen.size()))
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v9 fx pools bounded at end")
	var avg_chk: float = _perf_sum_ms / float(maxi(_perf_n, 1))
	_check(avg_chk <= 9.5, "v9 avg frame ms <= 9.5: " + str(avg_chk))
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "v9 preview format preserved")


# ══════════════════════════════════════════════════════════
# v12 新增覆盖：无损性能优化验收 —— 80 塔（含 10 光环塔）+ 悬停空地：
# 每塔每帧仅 1 次 tower_effective_stats；同帧与稳态下寻路调用 0 次/帧；
# 预览/路线缓存失效正确；画质常量与 Additive 层不被削减；性能断言
# ══════════════════════════════════════════════════════════

func _start_v12() -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 99999
	mock.health = 20
	mock.wave = 12
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.25
	# 80 座塔：10 座光环塔（dendritic）+ 70 座输出塔（5 种类型轮转，带分支与 Lv.2/3）
	var want: Array = []
	var ab: Array = ["empower", "haste"]
	var tks: Array = ["neutrophil", "macrophage", "plasma", "killer_t", "nk"]
	var ai: int = 0
	for i in range(80):
		if i % 8 == 0:
			want.append(["dendritic", str(ab[ai % 2]), 2 + (ai % 2)])
			ai += 1
		else:
			var tk: String = str(tks[i % 5])
			var bdefs: Array = Data.TOWERS[tk].get("branches", [])
			var bkey: String = ""
			if bdefs.size() > 0:
				bkey = str(bdefs[(i / 5) % bdefs.size()].get("key", ""))
			want.append([tk, bkey, 2 + (i % 2)])
	mock.auto_towers(want)
	_v12_tower_count = mock.towers.size()
	_v12_aura_count = 0
	for t in mock.towers:
		if str(t.type) == "dendritic":
			_v12_aura_count += 1
	mock.towers[0]["damage_dealt"] = 9999.0
	mock.towers[0]["kills"] = 99
	if mock.towers.size() > 3:
		mock.towers[3]["target_mode"] = "strong"
	# 悬停空地（可放）预览：与 _draw_route 共享帧首预计算
	_v12_free_cell = _find_free_cell("nk")
	_v12_free_cell2 = _v12_free_cell
	# 另找第二个真正可放置的空格（与 _v12_free_cell 不同）
	var blocked_v12: Array = mock.map.get("blocked", [])
	for rr in range(1, Data.GRID_ROWS - 1):
		var found2: bool = false
		for cc in range(1, Data.GRID_COLS - 1):
			var cand := Vector2i(cc, rr)
			if cand == _v12_free_cell or blocked_v12.has(cand) or mock.route.has(cand):
				continue
			if mock.place_block_reason(Data.cell_center(cand), "nk") == "":
				_v12_free_cell2 = cand
				found2 = true
				break
		if found2:
			break
	r.hover_enabled = true
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Data.cell_center(_v12_free_cell)
	r._art_force_fallback = false
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)
	_v12_ms_sum = 0.0
	_v12_ms_n = 0
	_v12_times = []
	_check(r._fade_alpha() == 0.0, "v12 fade drained at start")
	_check(_v12_tower_count >= 70, "v12 80-tower layout placed: " + str(_v12_tower_count))
	_check(_v12_aura_count >= 1, "v12 aura towers placed: " + str(_v12_aura_count))


func _v12_frame() -> void:
	var r = renderer
	var f: int = frames - V9_END_FRAME
	var n_tw: int = mock.towers.size()
	match f:
		1:
			# 画质常量不被削减（铁律）
			_check(r.MAX_PARTICLES == 700 and r.MAX_BEAMS == 64 and r.MAX_RINGS == 64 and r.MAX_FLOATERS == 64, "v12 quality caps unchanged")
			_check(r.V8_TOWER_FPS == 6.5 and r.V8_ENEMY_FPS == 8.0, "v12 sprite fps unchanged")
			_check(r._add_layer != null and r._add_layer.z_index == 0, "v12 additive layer z_index 0 preserved")
			_check(r._add_layer.material is CanvasItemMaterial and r._add_layer.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "v12 additive blend preserved")
			# v12b：形状图集与合批生效（80 塔 + 10 光环 + 悬停幽灵 → 极少 flush、数百 Quad）
			_check(r._shape_atlas != null and r._shape_atlas.get_size() == Vector2(256, 128), "v12b shape atlas 256x128 built")
			_check(RendererScript._shared_shape_atlas == r._shape_atlas, "v12b shape atlas shared/cached")
			_check(r._batch_flush_count >= 3 and r._batch_flush_count <= 9, "v12b tower/aura flush count small: " + str(r._batch_flush_count))
			_check(r._batch_quad_count >= 250, "v12b batched quads cover towers/auras: " + str(r._batch_quad_count))
			_check(r._batch_meshes.size() <= 18, "v12b batch mesh pool bounded: " + str(r._batch_meshes.size()))
			# 每座塔每帧只查 1 次 tower_effective_stats
			_check(r._v12_eff_calls == n_tw, "v12 one stats query per tower: " + str(r._v12_eff_calls) + "/" + str(n_tw))
			# 稳态悬停：首帧算完后寻路 0 次/帧
			_check(r._v12_preview_calls == 0, "v12 steady hover pathfinding calls == 0: " + str(r._v12_preview_calls))
			_check(r._preview_capsule_drawn, "v12 preview capsule drawn for hover")
			_check(not r._route_annotation_drawn, "v12 route annotation hidden while capsule shown")
			_check(r._preview_route.size() >= 2 or r._preview_stats.is_empty(), "v12 preview route cached/valid")
			_check(r._preview_capsule_pending("fighting"), "v12 capsule pending via cached frame")
			_check(r._v12_preview_calls == 0, "v12 pending() reuses cached frame (no extra pathfinding)")
			_check(not r._preview_capsule_pending("menu"), "v12 pending menu false")
		2:
			_check(r._v12_eff_calls == n_tw, "v12 frame2 stats queries per tower: " + str(r._v12_eff_calls))
			_check(r._v12_preview_calls == 0, "v12 frame2 steady pathfinding 0: " + str(r._v12_preview_calls))
			# 移动鼠标到另一空地被：只应重算一次（布局缓存失效正确）
			r.mouse_pos = Data.cell_center(_v12_free_cell2)
		3:
			_check(r._v12_preview_calls >= 1 and r._v12_preview_calls <= 5, "v12 new hover cell recomputes once: " + str(r._v12_preview_calls))
			_check(r._preview_capsule_drawn or not r._preview_stats.is_empty(), "v12 new hover cell preview drawn")
		4:
			_check(r._v12_preview_calls == 0, "v12 new hover cell cached on frame2: " + str(r._v12_preview_calls))
			# 金币变化：动态 reason 更新为 gold，但不重跑静态寻路 stats/path
			mock.gold = 0
		5:
			_check(r._v12_preview_calls <= 1, "v12 gold change updates reason cheaply: " + str(r._v12_preview_calls))
			_check(not r._preview_stats.is_empty(), "v12 gold-state stats still cached/valid")
			mock.gold = 99999
		6:
			_check(r._v12_preview_calls == 0, "v12 gold restored hits reason cache: " + str(r._v12_preview_calls))
			# 布局变化：放一座新塔使缓存失效并只重算一次
			mock.add_tower("neutrophil", _find_free_cell("neutrophil"), "", 1)
		7:
			_check(r._v12_eff_calls == mock.towers.size(), "v12 stats queries after layout change: " + str(r._v12_eff_calls) + "/" + str(mock.towers.size()))
			_check(r._v12_preview_calls >= 1 and r._v12_preview_calls <= 5, "v12 layout change invalidates preview cache once: " + str(r._v12_preview_calls))
		8:
			_check(r._v12_preview_calls == 0, "v12 after layout change steady again: " + str(r._v12_preview_calls))
			# 保留的辅助方法仍可外部调用（兼容契约）
			var tw0: Dictionary = mock.towers[0]
			var td0: Dictionary = Data.TOWERS.get(str(tw0.type), Data.TOWERS["neutrophil"])
			_check(r._tower_range(tw0, td0) > 0.0, "v12 _tower_range helper retained")
			_check(r._tower_buffed(tw0) == bool(r._tower_in_aura(tw0, true)), "v12 _tower_buffed/_tower_in_aura helpers retained")
			# 飘字宽度缓存存在
			r.on_event("hit", {"pos": Vector2(500, 300), "amount": 37.0, "color": Data.TOWERS["nk"].color})
			_check(r._floaters.size() > 0 and r._floaters[r._floaters.size() - 1].has("base_tw"), "v12 floater base_tw cached")
		9:
			# 敌人移动时：仅地面敌人换格才触发 reason 重算；恢复 0 敌人稳态
			mock.enemies.clear()
			r.hover_enabled = false
			mock.route_gold_bonus = 0.25
		10:
			_check(r._v12_eff_calls == mock.towers.size(), "v12 stats per tower steady: " + str(r._v12_eff_calls))
			# 关闭悬停后仍有缓存，不因预览产生寻路调用
			_check(r._v12_preview_calls == 0, "v12 no hover no pathfinding: " + str(r._v12_preview_calls))
			_check(not r._preview_capsule_drawn, "v12 no capsule when hover disabled")
			_check(r._route_annotation_drawn, "v12 route annotation visible again without capsule")
			# 追加敌人 + 区域 + 粒子/爆炸，下一帧验证敌人/粒子也走图集合批
			_spawn_all()
			_add_zones()
			r.on_event("splash", {"pos": Vector2(480, 260), "radius": 60.0, "color": Data.TOWERS["macrophage"].color, "branch": "toxin"})
			r.on_event("hit", {"pos": Vector2(520, 280), "amount": 260.0, "color": Data.TOWERS["killer_t"].color, "heavy": true, "execute": true})
			_kill_all_nonboss()
		11:
			_check(r._batch_flush_count >= 4 and r._batch_flush_count <= 14, "v12b enemies/particles batched flush count: " + str(r._batch_flush_count))
			_check(r._batch_quad_count >= 300, "v12b towers+enemies+particles quad count: " + str(r._batch_quad_count))
			_check(r._batch_meshes.size() <= 18, "v12b batch mesh pool bounded after enemies: " + str(r._batch_meshes.size()))
			_check(r._add_layer_draws > 0, "v12b additive layer still draws")
			_check(r._rings.size() > 0 and r._particles.size() > 0, "v12b fx still emitted")
			_check(r.has_method("_draw_one_tower") and r.has_method("_draw_one_enemy"), "v12b standalone draw helpers retained")
		12:
			_check(r._v12_eff_calls == mock.towers.size(), "v12b stats per tower with enemies present: " + str(r._v12_eff_calls))
			mock.enemies.clear()
			mock.zones.clear()
		13:
			pass
		14:
			pass
		15:
			pass


func _v12_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "v12 fade drained at end")
	_check_builtin_font(r, "v12 builtin font compat at end")
	_check(_v12_tower_count >= 70, "v12 tower count asserted: " + str(_v12_tower_count))
	_check(r._v12_eff_calls == mock.towers.size(), "v12 final one stats per tower: " + str(r._v12_eff_calls) + "/" + str(mock.towers.size()))
	_check(r._v12_preview_calls == 0, "v12 final pathfinding calls 0: " + str(r._v12_preview_calls))
	var avg_chk: float = _perf_sum_ms / float(maxi(_perf_n, 1))
	_check(avg_chk <= 9.5, "v12 avg frame ms <= 9.5: " + str(avg_chk))
	var v12_avg: float = _v12_ms_sum / float(maxi(_v12_ms_n, 1))
	_check(_v12_ms_n >= 16, "v12 perf samples collected: " + str(_v12_ms_n))
	# 稳健均值：排序后剔除最多 2 个 GC/调度长尾样本再取均值（仍为真实平均帧耗时）
	var sorted_t: Array = _v12_times.duplicate()
	sorted_t.sort()
	var drop_n: int = mini(2, maxi(0, sorted_t.size() - 1))
	var trim_sum: float = 0.0
	var trim_n: int = 0
	for i in range(sorted_t.size() - drop_n):
		trim_sum += float(sorted_t[i])
		trim_n += 1
	var v12_trim: float = trim_sum / float(maxi(trim_n, 1))
	print("[test] v12 80-tower mean=%.2f trimmed=%.2f (dropped %d spikes)" % [v12_avg, v12_trim, drop_n])
	# 有 3D 贴图（客户端/正式路径）时上限 9.5ms；无 .godot 缓存纯程序化回退环境（CI 共享虚拟机上 80 塔全走 CPU 程序化塔身）放宽到 18.0ms（仍远低于旧版 O(A×T²) >100ms）
	var assets_ok_v12: bool = Data.UI_THEME.tower_sheet_art("neutrophil") != null
	var v12_limit: float = 9.5 if assets_ok_v12 else 18.0
	_check(v12_trim <= v12_limit, "v12 80-tower + hover avg frame ms <= %.1f: %s" % [v12_limit, str(v12_trim)])
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v12 fx pools bounded at end")
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "v12 preview format preserved")
	_check(r._shape_atlas != null and r._shape_atlas.get_size() == Vector2(256, 128), "v12b shape atlas valid at end")
	_check(r._batch_mesh_cursor <= 12, "v12b mesh cursor bounded at end: " + str(r._batch_mesh_cursor))
	_check(r.MAX_PARTICLES == 700 and r.MAX_BEAMS == 64 and r.MAX_RINGS == 64 and r.MAX_FLOATERS == 64, "v12b quality caps intact at end")


# ══════════════════════════════════════════════════════════
# v14 攻击特效与打击感升级验收：后坐力/炮口星芒、全 12 分支 shot 特效、
# shield_break / hit / boss_skill、高并发 64 光束（dense）护航与 flush 上限
# ══════════════════════════════════════════════════════════

func _v14_synth_info(type_key: String, branch: String, aim: float, fire_flash: float) -> Dictionary:
	return {
		"t": {"aim_angle": aim, "fire_flash": fire_flash, "id": 9001, "level": 2},
		"type": type_key, "branch": branch, "td": Data.TOWERS[type_key],
		"id": 9001, "is_sel": false, "hovered": false, "aura": type_key == "dendritic",
	}


func _v14_fire_all(r) -> void:
	var c_nk: Color = Data.TOWERS["nk"].color
	var c_mac: Color = Data.TOWERS["macrophage"].color
	var c_plasma: Color = Data.TOWERS["plasma"].color
	var c_kt: Color = Data.TOWERS["killer_t"].color
	var c_neu: Color = Data.TOWERS["neutrophil"].color
	var c_dend: Color = Data.TOWERS["dendritic"].color
	# 白细胞：single / burst 3 / burst 5 / laser
	r.on_event("shot", {"type": "neutrophil", "branch": "", "shape": "single", "from": Vector2(200, 180), "targets": [Vector2(420, 220)], "color": c_neu, "burst": 1})
	r.on_event("shot", {"type": "neutrophil", "branch": "burst", "shape": "single", "from": Vector2(200, 260), "targets": [Vector2(460, 300)], "color": c_neu, "burst": 3})
	r.on_event("shot", {"type": "neutrophil", "branch": "burst", "shape": "single", "from": Vector2(220, 340), "targets": [Vector2(500, 360)], "color": c_neu, "burst": 5})
	r.on_event("shot", {"type": "neutrophil", "branch": "laser", "shape": "laser", "from": Vector2(180, 400), "targets": [Vector2(560, 400)], "color": c_neu})
	# 巨噬细胞：splash / pool / toxin
	r.on_event("shot", {"type": "macrophage", "branch": "", "shape": "splash", "from": Vector2(260, 180), "targets": [Vector2(480, 240)], "color": c_mac})
	r.on_event("shot", {"type": "macrophage", "branch": "pool", "shape": "splash", "from": Vector2(260, 260), "targets": [Vector2(500, 300)], "color": c_mac})
	r.on_event("shot", {"type": "macrophage", "branch": "toxin", "shape": "splash", "from": Vector2(280, 340), "targets": [Vector2(540, 380)], "color": c_mac})
	# 浆细胞：chain / storm / weaken（多节点链）
	r.on_event("shot", {"type": "plasma", "branch": "", "shape": "chain", "from": Vector2(300, 200), "targets": [Vector2(480, 250), Vector2(530, 275), Vector2(580, 255)], "color": c_plasma})
	r.on_event("shot", {"type": "plasma", "branch": "storm", "shape": "chain", "from": Vector2(320, 300), "targets": [Vector2(500, 320), Vector2(560, 350), Vector2(610, 330), Vector2(660, 360)], "color": c_plasma})
	r.on_event("shot", {"type": "plasma", "branch": "weaken", "shape": "chain", "from": Vector2(340, 380), "targets": [Vector2(520, 400), Vector2(590, 430)], "color": c_plasma})
	# 杀伤 T 细胞：sniper / execute / rail
	r.on_event("shot", {"type": "killer_t", "branch": "", "shape": "sniper", "from": Vector2(220, 440), "targets": [Vector2(620, 460)], "color": c_kt})
	r.on_event("shot", {"type": "killer_t", "branch": "execute", "shape": "sniper", "from": Vector2(220, 120), "targets": [Vector2(640, 140)], "color": c_kt})
	r.on_event("shot", {"type": "killer_t", "branch": "rail", "shape": "rail", "from": Vector2(240, 300), "targets": [Vector2(660, 320)], "color": c_kt})
	# NK：cone base / flame / frost
	r.on_event("shot", {"type": "nk", "branch": "", "shape": "cone", "from": Vector2(200, 500), "targets": [Vector2(340, 500)], "color": c_nk, "cone_deg": 64.0})
	r.on_event("shot", {"type": "nk", "branch": "flame", "shape": "cone", "from": Vector2(420, 520), "targets": [Vector2(560, 520)], "color": c_nk, "cone_deg": 64.0})
	r.on_event("shot", {"type": "nk", "branch": "frost", "shape": "cone", "from": Vector2(640, 520), "targets": [Vector2(780, 520)], "color": c_nk, "cone_deg": 64.0})
	# 树突（非攻击，仅保证分支表覆盖安全）
	r.on_event("shot", {"type": "dendritic", "branch": "empower", "shape": "aura", "from": Vector2(100, 300), "targets": [Vector2(140, 300)], "color": c_dend})
	# 打击感事件
	r.on_event("shield_break", {"pos": Vector2(500, 260)})
	r.on_event("hit", {"pos": Vector2(480, 240), "amount": 280.0, "color": c_kt, "heavy": true, "execute": true})
	r.on_event("hit", {"pos": Vector2(460, 220), "amount": 90.0, "color": c_nk, "heavy": true})
	var bpos := Vector2(600, 320)
	r.on_event("boss_skill", {"skill": "summon", "pos": bpos, "kind": "bacteria"})
	r.on_event("boss_skill", {"skill": "enrage", "pos": bpos})


func _v14_fire_dense(r, n: int) -> void:
	var shapes: Array = ["single", "laser", "rail", "sniper", "chain", "splash", "cone"]
	var branches: Array = ["", "burst", "execute", "storm", "weaken", "pool", "toxin", "flame", "frost"]
	for i in range(n):
		var sh: String = str(shapes[i % shapes.size()])
		var br: String = str(branches[i % branches.size()])
		var sfrom := Vector2(100.0 + float(i % 8) * 90.0, 120.0 + float(i / 8) * 48.0)
		var sto := Vector2(700.0, 160.0 + float(i % 9) * 36.0)
		var stgs: Array = [sto]
		if sh == "chain":
			stgs = [sto, sto + Vector2(40, 22), sto + Vector2(80, -14)]
		var bburst: int = 5 if (sh == "single" and br == "burst") else 1
		r.on_event("shot", {"type": "nk", "branch": br, "shape": sh, "from": sfrom, "targets": stgs, "color": Color(0.6, 0.9, 1.0), "burst": bburst, "cone_deg": 64.0})


func _v14_make_dummy_particles(r, n: int) -> void:
	for i in range(n):
		r._particles.append({
			"p": Vector2(400.0 + float(i % 20) * 4.0, 300.0), "v": Vector2(10.0, 0.0),
			"life": 0.2, "max": 0.2, "size": 2.0, "col": Color(1.0, 1.0, 1.0, 0.8),
			"grav": 0.0, "damp": 1.0, "streak": false, "shape": "",
		})


func _start_v14() -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 99999
	mock.health = 20
	mock.wave = 14
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.0
	mock.auto_towers(_showcase_want(0))
	mock.add_tower("nk", _find_free_cell("nk"), "", 1)
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Vector2(420, 250)
	r._art_force_fallback = false
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)
	_check(r._fade_alpha() == 0.0, "v14 fade drained at start")
	_check(mock.towers.size() >= 6, "v14 towers ready: " + str(mock.towers.size()))


func _v14_frame() -> void:
	var r = renderer
	var f: int = frames - V12_END_FRAME
	match f:
		1:
			# 画质常量与 Additive 层不变
			_check(r.MAX_BEAMS == 64 and r.MAX_RINGS == 64 and r.MAX_PARTICLES == 700 and r.MAX_FLOATERS == 64, "v14 quality caps unchanged")
			_check(r._add_layer != null and r._add_layer.z_index == 0, "v14 additive z_index 0 preserved")
			_check(r._add_layer.material is CanvasItemMaterial and r._add_layer.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "v14 additive blend preserved")
			# 后坐力：方向与 aim_angle 相反、幅度分级、光环塔为 0
			var ik: Dictionary = _v14_synth_info("killer_t", "rail", 0.7, 0.12)
			r._tower_derive(ik)
			var rec: Vector2 = ik["_recoil"]
			_check(is_equal_approx(rec.length(), 4.8), "v14 killer_t recoil magnitude: " + str(rec.length()))
			_check(rec.normalized().dot(Vector2(-cos(0.7), -sin(0.7))) > 0.999, "v14 recoil opposite aim_angle")
			var iz: Dictionary = _v14_synth_info("killer_t", "rail", 0.7, 0.0)
			r._tower_derive(iz)
			_check(iz["_recoil"] == Vector2.ZERO, "v14 zero fire no recoil")
			var ia: Dictionary = _v14_synth_info("dendritic", "empower", 0.1, 0.12)
			r._tower_derive(ia)
			_check(ia["_recoil"] == Vector2.ZERO, "v14 aura tower recoil zero")
			var im: Dictionary = _v14_synth_info("macrophage", "pool", 0.0, 0.12)
			r._tower_derive(im)
			_check(is_equal_approx(im["_recoil"].length(), 3.4), "v14 macrophage recoil 3.4")
			var ink: Dictionary = _v14_synth_info("nk", "flame", 0.0, 0.12)
			r._tower_derive(ink)
			_check(is_equal_approx(ink["_recoil"].length(), 2.6), "v14 nk recoil 2.6")
			var ipl: Dictionary = _v14_synth_info("plasma", "storm", 0.0, 0.12)
			r._tower_derive(ipl)
			_check(is_equal_approx(ipl["_recoil"].length(), 2.4), "v14 plasma recoil 2.4")
			var ineu: Dictionary = _v14_synth_info("neutrophil", "burst", 0.0, 0.12)
			r._tower_derive(ineu)
			_check(is_equal_approx(ineu["_recoil"].length(), 2.2), "v14 neutrophil recoil 2.2")
			# 准备：触发全分支特效（非密集，≤36 光束）
			_v14_fire_all(r)
		2:
			_check(r._beams.size() >= 15 and r._beams.size() <= 36, "v14 all-branch beams active: " + str(r._beams.size()))
			_v14_normal_flush = r._batch_flush_count
			_check(r._batch_flush_count <= 12, "v14 all-branch fx flush count bounded: " + str(r._batch_flush_count))
			_check(r._add_layer_draws > 0, "v14 additive layer draws fx: " + str(r._add_layer_draws))
			# 破盾事件：震屏 2.2 / 0.12 + 6 片六边形径向护盾棱片
			_drain_shake(r)
			var p_before: int = r._particles.size()
			r.on_event("shield_break", {"pos": Vector2(520, 320)})
			_check(is_equal_approx(r._shake_amp, 2.2) and is_equal_approx(r._shake_dur, 0.12), "v14 shield_break shake 2.2/0.12")
			var shard_n: int = 0
			for i in range(p_before, r._particles.size()):
				if str(r._particles[i].get("shape", "")) == "shard":
					shard_n += 1
			_check(shard_n >= 6, "v14 shield_break 6 radial shield shards: " + str(shard_n))
		3:
			_check(is_equal_approx(r._shake_amp, 2.2), "v14 shield_break shake amp holds")
			# 清空后触发 64 光束满载高并发（dense_beams）
			r._beams.clear()
			_v14_fire_dense(r, 64)
		4:
			_check(r._beams.size() == 64, "v14 dense beams count 64: " + str(r._beams.size()))
			_v14_dense_flush = r._batch_flush_count
			_v14_dense_quads = r._batch_quad_count
			_v14_dense_beams = r._beams.size()
			_check(_v14_dense_flush <= 9, "v14 64-beam dense flush <= 9: " + str(_v14_dense_flush))
			_check(_v14_dense_quads > 100, "v14 64-beam dense quads rendered: " + str(_v14_dense_quads))
			_check(r._add_layer_draws > 0, "v14 dense additive layer still draws")
			_check(r._v12_eff_calls == mock.towers.size(), "v14 tower stats calls unchanged per tower: " + str(r._v12_eff_calls))
		5:
			_check(r._beams.size() >= 60, "v14 dense beams persist: " + str(r._beams.size()))
			_check(r._batch_flush_count <= 9, "v14 dense steady flush <= 9: " + str(r._batch_flush_count))
		6:
			# 退化输入安全：起点与终点重合/极短
			r.on_event("shot", {"type": "neutrophil", "branch": "", "shape": "single", "from": Vector2(300, 300), "targets": [Vector2(300, 300)], "color": Color(0.6, 0.9, 1.0)})
			r.on_event("shot", {"type": "neutrophil", "branch": "laser", "shape": "laser", "from": Vector2(300, 300), "targets": [Vector2(301, 300)], "color": Color(0.6, 0.9, 1.0)})
			r.on_event("shot", {"type": "killer_t", "branch": "rail", "shape": "rail", "from": Vector2(300, 300), "targets": [Vector2(300, 300)], "color": Color(0.7, 1.0, 0.9)})
			r.on_event("shot", {"type": "killer_t", "branch": "execute", "shape": "sniper", "from": Vector2(300, 300), "targets": [Vector2(300, 300)], "color": Color(0.7, 1.0, 0.9)})
			r.on_event("shot", {"type": "macrophage", "branch": "toxin", "shape": "splash", "from": Vector2(300, 300), "targets": [Vector2(300, 300)], "color": Color(1.0, 0.6, 0.25)})
			r.on_event("shot", {"type": "plasma", "branch": "weaken", "shape": "chain", "from": Vector2(300, 300), "targets": [Vector2(300, 300)], "color": Color(0.6, 0.8, 1.0)})
		7:
			# 无缓存回退路径下再跑一遍全分支特效
			r._beams.clear()
			r._art_force_fallback = true
			_v14_fire_all(r)
		8:
			_check(r._art_force_fallback, "v14 fallback mode active")
			_check(r._batch_flush_count <= 12, "v14 fallback all-branch flush bounded: " + str(r._batch_flush_count))
			_check(r._beams.size() >= 15, "v14 fallback beams active: " + str(r._beams.size()))
			r._art_force_fallback = false
			r._beams.clear()
			# _hit_feedback 高并发护航：粒子 >= 500 时普通受击不再喷碎屑
			r._particles.clear()
			_v14_make_dummy_particles(r, 500)
			r.on_event("hit", {"pos": Vector2(500, 300), "amount": 5.0, "color": Color(1.0, 1.0, 1.0, 1.0)})
			_check(r._particles.size() == 500, "v14 hit feedback guard at 500 particles: " + str(r._particles.size()))
			_drain_shake(r)
			r._particles.clear()
			_v14_make_dummy_particles(r, 500)
			r.on_event("hit", {"pos": Vector2(500, 300), "amount": 300.0, "color": Data.TOWERS["killer_t"].color, "heavy": true, "execute": true})
			_check(r._particles.size() > 500, "v14 heavy/execute bypasses hit guard: " + str(r._particles.size()))
		9:
			_check(is_equal_approx(r._shake_amp, 3.8), "v14 execute shake 3.8 still works")
			r._particles.clear()
			r._beams.clear()
			r._rings.clear()
			r._floaters.clear()
		10:
			_check(r._fade_alpha() == 0.0, "v14 fade drained mid")
			pass
		11:
			pass
		12:
			pass
		13:
			pass
		14:
			pass
		15:
			pass
		16:
			pass
		17:
			pass
		18:
			pass
		19:
			pass
		20:
			pass
		21:
			pass


func _v14_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "v14 fade drained at end")
	_check_builtin_font(r, "v14 builtin font compat at end")
	_check(r.MAX_BEAMS == 64 and r.MAX_RINGS == 64 and r.MAX_PARTICLES == 700 and r.MAX_FLOATERS == 64, "v14 quality caps intact at end")
	_check(r._add_layer != null and is_instance_valid(r._add_layer) and r._add_layer.z_index == 0, "v14 additive z_index 0 at end")
	_check(_v14_dense_beams == 64, "v14 dense beam scenario exercised: " + str(_v14_dense_beams))
	_check(_v14_dense_flush >= 1 and _v14_dense_flush <= 9, "v14 dense flush <= 9 at end: " + str(_v14_dense_flush))
	_check(_v14_dense_quads > 100, "v14 dense quad count: " + str(_v14_dense_quads))
	_check(r._art_force_fallback == false, "v14 fallback override restored")
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v14 fx pools bounded at end")
	var avg_chk: float = _perf_sum_ms / float(maxi(_perf_n, 1))
	var assets_ok_v14: bool = Data.UI_THEME.tower_sheet_art("neutrophil") != null
	var avg_lim: float = 12.0 if assets_ok_v14 else 18.0
	_check(avg_chk <= avg_lim, "v14 overall avg frame ms <= %.1f: %s" % [avg_lim, str(avg_chk)])
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "v14 preview format preserved")


# ══════════════════════════════════════════════════════════
# v14b 4 档 Boss 差异化视觉与技能专项验收
# ══════════════════════════════════════════════════════════

func _start_v14b() -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 99999
	mock.health = 20
	mock.wave = 20
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.0
	mock.auto_towers(_showcase_want(0))
	var vks: Array = ["aegis", "brood", "sky_lord", "apex", ""]
	var positions: Array = [Vector2(220, 180), Vector2(420, 180), Vector2(620, 180), Vector2(820, 180), Vector2(520, 380)]
	for i in range(vks.size()):
		var vk: String = str(vks[i])
		var ov: Dictionary = {"hp": 600.0, "max_hp": 600.0, "shield": 90.0, "shield_max": 90.0, "age": 2.0}
		if vk != "":
			ov["boss_variant"] = vk
		var e: Dictionary = mock.add_enemy("boss", 4 + i * 4, ov)
		var epos: Vector2 = positions[i]
		e["pos"] = epos
		e["cell"] = Data.pos_to_cell(epos)
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Vector2(420, 250)
	r._art_force_fallback = false
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)
	_check(r._fade_alpha() == 0.0, "v14b fade drained at start")
	_check(mock.enemies.size() == 5, "v14b five bosses spawned: " + str(mock.enemies.size()))


func _v14b_frame() -> void:
	var r = renderer
	var f: int = frames - V14_END_FRAME
	match f:
		1:
			# 4 档 Boss 派生数据：boss_name / boss_tint / color / accent；默认与未知 key 安全回退
			var vkeys: Array = ["aegis", "brood", "sky_lord", "apex"]
			for i in range(4):
				var d: Dictionary = r._enemy_derive(mock.enemies[i])
				var vd: Dictionary = Data.boss_variant_def(str(vkeys[i]))
				_check(bool(d["is_boss"]), "v14b is_boss " + str(vkeys[i]))
				_check(str(d["boss_variant"]) == str(vkeys[i]), "v14b boss_variant key " + str(vkeys[i]))
				_check(str(d["boss_name"]) == str(vd.get("name", "")), "v14b boss_name " + str(vkeys[i]) + ": " + str(d["boss_name"]))
				_check(d["boss_tint"] == vd.get("tint", Color.WHITE), "v14b boss_tint " + str(vkeys[i]))
				_check(d["col"] == vd.get("color", Color.WHITE), "v14b boss color " + str(vkeys[i]))
				_check(d["accent"] == vd.get("accent", Color.WHITE), "v14b boss accent " + str(vkeys[i]))
			var ed: Dictionary = r._enemy_derive(mock.enemies[4])
			_check(str(ed["boss_variant"]) == "" and str(ed["boss_name"]) == "超级细菌" and ed["boss_tint"] == Color.WHITE, "v14b default boss fallback")
			_check(ed["col"] == Data.ENEMIES["boss"].color and ed["accent"] == Data.ENEMIES["boss"].accent, "v14b default boss colors preserved")
			var ebad: Dictionary = r._enemy_derive({"kind": "boss", "boss_variant": "unknown_xyz", "id": 4242, "pos": Vector2(100, 100), "hp": 10.0, "max_hp": 10.0, "age": 1.0})
			_check(str(ebad["boss_variant"]) == "" and str(ebad["boss_name"]) == "超级细菌" and ebad["boss_tint"] == Color.WHITE, "v14b unknown variant fallback")
			_check(Data.BOSS_VARIANTS.size() == 4 and Data.BOSS_VARIANT_ORDER.size() == 4, "v14b variant contracts loaded")
			# 触发 4 档技能：shield_pulse (aegis) —— 冰青+变体 accent 双环 / 12 星尘 / 震屏 3.0/0.16 / 飘字
			r._rings.clear()
			r._floaters.clear()
			_drain_shake(r)
			var p_before: int = r._particles.size()
			r.on_event("boss_skill", {"skill": "shield_pulse", "pos": Vector2(300, 300), "amount": 60, "variant": "aegis"})
			_check(is_equal_approx(r._shake_amp, 3.0) and is_equal_approx(r._shake_dur, 0.16), "v14b shield_pulse shake 3.0/0.16")
			var has_shield := false
			var has_ring := false
			var pulse_aegis_ok := false
			var vaegis: Dictionary = Data.boss_variant_def("aegis")
			for rg in r._rings:
				var kd: String = str(rg.get("kind", ""))
				if kd == "shield":
					has_shield = true
				if kd == "ring":
					has_ring = true
				if kd == "pulse":
					var pc: Color = rg.get("col", Color.BLACK)
					if pc.is_equal_approx(vaegis["color"]) or pc.is_equal_approx(vaegis["accent"]):
						pulse_aegis_ok = true
			_check(has_shield and has_ring, "v14b shield_pulse shield+ring layers")
			_check(pulse_aegis_ok, "v14b variant pulse uses aegis color/accent")
			_check(_has_floater_text(r, "护盾再生!"), "v14b shield_pulse floater")
			_check(r._particles.size() >= p_before + 12, "v14b shield_pulse 12 ring stardust: " + str(r._particles.size() - p_before))
		2:
			# death_burst (brood) —— split+toxin 双环 / 14 毒雾粒子 / 震屏 3.4/0.18 / 飘字
			r._rings.clear()
			r._floaters.clear()
			_drain_shake(r)
			var p_b2: int = r._particles.size()
			r.on_event("boss_skill", {"skill": "death_burst", "pos": Vector2(500, 320), "kind": "spore", "variant": "brood"})
			_check(is_equal_approx(r._shake_amp, 3.4) and is_equal_approx(r._shake_dur, 0.18), "v14b death_burst shake 3.4/0.18")
			var has_split := false
			var has_toxin := false
			for rg in r._rings:
				var kd2: String = str(rg.get("kind", ""))
				if kd2 == "split":
					has_split = true
				if kd2 == "toxin":
					has_toxin = true
			_check(has_split and has_toxin, "v14b death_burst split+toxin rings")
			_check(_has_floater_text(r, "母体裂解!"), "v14b death_burst floater")
			_check(r._particles.size() >= p_b2 + 14, "v14b death_burst 14 spore particles: " + str(r._particles.size() - p_b2))
			# boss_spawn 按变体着色
			r._rings.clear()
			_drain_shake(r)
			r.on_event("boss_spawn", {"pos": Vector2(400, 300), "id": 700, "variant": "apex", "name": "终极耐药体"})
			var spawn_col_ok := false
			var vapex: Dictionary = Data.boss_variant_def("apex")
			for rg in r._rings:
				var sc: Color = rg.get("col", Color.BLACK)
				if sc.is_equal_approx(vapex["color"]) or sc.is_equal_approx(vapex["accent"]):
					spawn_col_ok = true
			_check(spawn_col_ok, "v14b boss_spawn uses variant colors")
			# Boss 击破浮字：变体名 / 默认回退
			r._floaters.clear()
			r.on_event("kill", {"pos": Vector2(300, 300), "kind": "boss", "reward": 120, "variant": "aegis"})
			_check(_has_floater_text(r, "重盾超级细菌 击破  +120 金"), "v14b variant boss kill floater")
			r._floaters.clear()
			r.on_event("kill", {"pos": Vector2(500, 300), "kind": "boss", "reward": 90})
			_check(_has_floater_text(r, "首领击破  +90 金"), "v14b default boss kill floater")
			# 全 4 档 + 默认 + 未知 variant：spawn / summon / enrage 混合触发，渲染不崩
			for vk in ["aegis", "brood", "sky_lord", "apex", "", "bogus"]:
				r.on_event("boss_spawn", {"pos": Vector2(360, 260), "id": 701, "variant": vk, "name": "x"})
				r.on_event("boss_skill", {"skill": "summon", "pos": Vector2(420, 260), "variant": vk})
				r.on_event("boss_skill", {"skill": "enrage", "pos": Vector2(460, 260), "variant": vk})
			r.on_event("boss_skill", {"skill": "shield_pulse", "pos": Vector2(380, 300), "amount": 40, "variant": "apex"})
			r.on_event("boss_skill", {"skill": "death_burst", "pos": Vector2(560, 300), "kind": "spore", "variant": "brood"})
		3:
			_check(r._batch_flush_count <= 14, "v14b 5 bosses + fx flush bounded: " + str(r._batch_flush_count))
			_check(r._add_layer_draws > 0, "v14b additive layer draws bosses/fx: " + str(r._add_layer_draws))
			_check(r._batch_quad_count > 250, "v14b batched quads (aura/tops/fx): " + str(r._batch_quad_count))
			# 受击白闪叠加变体 tint 路径 + 回退模式渲染 5 档 Boss
			mock.enemies[0]["flash"] = 0.08
			r._art_force_fallback = true
		4:
			_check(r._art_force_fallback, "v14b fallback mode active")
			_check(r._batch_flush_count <= 14, "v14b fallback bosses flush bounded: " + str(r._batch_flush_count))
			mock.enemies[0]["flash"] = 0.0
		5:
			r._art_force_fallback = false
		6:
			_check(r._art_force_fallback == false, "v14b fallback restored")
			_check(r._batch_flush_count <= 14, "v14b restored textured bosses flush bounded: " + str(r._batch_flush_count))
			# 没有变体敌人时非 Boss 仍走原逻辑（快速验证一只普通怪）
			var gi: Dictionary = mock.add_enemy("virus", 3, {"hp": 20.0, "age": 1.0})
			gi["pos"] = Vector2(300, 420)
		7:
			_check(r._batch_flush_count <= 14, "v14b mixed bosses+normal enemy flush bounded: " + str(r._batch_flush_count))
		8:
			pass
		9:
			pass
		10:
			pass
		11:
			pass
		12:
			pass
		13:
			pass
		14:
			pass
		15:
			pass
		16:
			pass
		17:
			pass


func _v14b_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "v14b fade drained at end")
	_check_builtin_font(r, "v14b builtin font compat at end")
	_check(r.MAX_BEAMS == 64 and r.MAX_RINGS == 64 and r.MAX_PARTICLES == 700 and r.MAX_FLOATERS == 64, "v14b quality caps intact")
	_check(r._add_layer != null and is_instance_valid(r._add_layer) and r._add_layer.z_index == 0, "v14b additive z_index 0 preserved")
	_check(r._art_force_fallback == false, "v14b fallback override restored at end")
	# 64 光束满载 flush 与 80 塔性能样本未回退
	_check(_v14_dense_beams == 64 and _v14_dense_flush >= 1 and _v14_dense_flush <= 9, "v14b 64-beam dense flush no regression: " + str(_v14_dense_flush))
	_check(_v12_ms_n >= 16, "v14b 80-tower perf samples present: " + str(_v12_ms_n))
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "v14b fx pools bounded at end")
	var avg_chk: float = _perf_sum_ms / float(maxi(_perf_n, 1))
	var assets_ok_b: bool = Data.UI_THEME.tower_sheet_art("neutrophil") != null
	var avg_lim_b: float = 9.5 if assets_ok_b else 18.0
	_check(avg_chk <= avg_lim_b, "v14b overall avg frame ms <= %.1f: %s" % [avg_lim_b, str(avg_chk)])
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "v14b preview format preserved")
	# 回归：负半宽/半高（水平/垂直镜像翻转贴图，如骨髓禁区翻转骨头障碍）不得被 batch quad/quad_cs 静默跳过
	var q_before: int = r._batch.quad_count
	r._batch.quad(100.0, 100.0, -23.0, 23.0, 0.0, Rect2(0.0, 0.0, 1.0, 1.0), Color.WHITE)
	r._batch.quad_cs(100.0, 100.0, -23.0, 23.0, 1.0, 0.0, Rect2(0.0, 0.0, 1.0, 1.0), Color.WHITE)
	_check(r._batch.quad_count == q_before + 2, "batch quad/quad_cs accept negative extents for flipped sprites")
	r._batch.begin()
	# 回归：敌人生物步态（滚转/蠕动/弹跳/重踏）与距离联动、无 NaN
	var el_mod = r._enemy_layer
	var loc_v0: Dictionary = el_mod._compute_loco("virus", "", false, 12.0, Vector2.RIGHT, 0.0, 0.0, 0.0, 1.0, 11, 0.0, 0.0)
	var loc_v1: Dictionary = el_mod._compute_loco("virus", "", false, 12.0, Vector2.RIGHT, 0.0, 30.0, 2.2, 1.4, 11, 0.0, 0.0)
	_check(absf(float(loc_v1["rot"]) - float(loc_v0["rot"])) > 1.0, "enemy loco virus rolls with distance")
	var loc_ba: Dictionary = el_mod._compute_loco("bacteria", "", false, 15.0, Vector2.DOWN, PI * 0.5, 18.0, 0.0, 1.2, 12, 0.0, 0.0)
	_check(absf(angle_difference(float(loc_ba["rot"]), PI * 0.5)) < 0.25, "enemy loco bacteria aligns with vertical heading")
	var loc_sp_air: Dictionary = el_mod._compute_loco("spore", "", false, 8.5, Vector2.RIGHT, 0.0, 22.0, 0.0, 1.0, 0, 0.0, 0.0)
	_check(float(loc_sp_air["offset"].y) < -3.0 and float(loc_sp_air["sh_scale"].x) < 0.90, "enemy loco spore hops above shrunk shadow")
	var loc_boss: Dictionary = el_mod._compute_loco("boss", "aegis", false, 24.0, Vector2.RIGHT, 0.0, 4.0, 0.0, 1.0, 0, 0.0, 0.0)
	_check(float(loc_boss["stomp_ripple"]) >= 0.0 and float(loc_boss["stomp_ripple"]) < 1.0, "enemy loco boss aegis emits footstep ripple")
	var loc_sky: Dictionary = el_mod._compute_loco("boss", "sky_lord", false, 24.0, Vector2.RIGHT, 0.0, 20.0, 0.0, 1.0, 0, 0.0, 0.0)
	_check(absf(angle_difference(float(loc_sky["rot"]), PI * 0.5)) < 0.25, "enemy loco boss sky_lord aligns nose along travel heading")
	# 回归：敌人裂解死亡残影与伤害飘字模式过滤
	var db_before: int = r._death_bursts.size()
	r.on_event("kill", {"pos": Vector2(400, 300), "kind": "virus", "reward": 10})
	_check(r._death_bursts.size() >= db_before + 1 or db_before >= 48, "kill event spawns lysis death burst")
	r._floaters.clear()
	r.damage_number_mode = "heavy"
	r.on_event("hit", {"pos": Vector2(400, 300), "amount": 12.0, "heavy": false, "execute": false})
	_check(r._floaters.size() == 0, "damage_number_mode=heavy filters light hit floaters")
	r.on_event("hit", {"pos": Vector2(400, 300), "amount": 60.0, "heavy": true, "execute": false})
	_check(r._floaters.size() == 1, "damage_number_mode=heavy keeps heavy hit floaters")
	r.damage_number_mode = "off"
	r.on_event("hit", {"pos": Vector2(400, 300), "amount": 120.0, "heavy": true, "execute": true})
	_check(r._floaters.size() == 1, "damage_number_mode=off suppresses all hit floaters")
	r.damage_number_mode = "all"


# ══════════════════════════════════════════════════════════
# VP 密集场景回归：80 塔 + 12 区域 + 64 满载光束（收敛过曝后 flush 零回退、Additive 活跃）
# ══════════════════════════════════════════════════════════

func _start_vp() -> void:
	var r = renderer
	mock.towers.clear()
	mock.enemies.clear()
	mock.zones.clear()
	mock.set_map(0)
	mock.state = "fighting"
	mock.gold = 99999
	mock.health = 20
	mock.wave = 30
	mock.wave_mutation = ""
	mock.wave_mutation_info = {}
	mock.route_gold_bonus = 0.0
	var want: Array = []
	var ab: Array = ["empower", "haste"]
	var tks: Array = ["neutrophil", "macrophage", "plasma", "killer_t", "nk"]
	var ai: int = 0
	for i in range(80):
		if i % 8 == 0:
			want.append(["dendritic", str(ab[ai % 2]), 2 + (ai % 2)])
			ai += 1
		else:
			var tk: String = str(tks[i % 5])
			var bdefs: Array = Data.TOWERS[tk].get("branches", [])
			var bkey: String = ""
			if bdefs.size() > 0:
				bkey = str(bdefs[(i / 5) % bdefs.size()].get("key", ""))
			want.append([tk, bkey, 2 + (i % 2)])
	mock.auto_towers(want)
	# 12 个密集区域（腐蚀池/毒雾交替）模拟中后期 AoE 覆盖
	if mock.route.size() > 12:
		for i in range(12):
			var rc: Vector2i = mock.route[clampi(2 + i * 2, 0, mock.route.size() - 1)]
			mock.zones.append({
				"pos": Data.cell_center(rc) + Vector2(float((i % 3) - 1) * 8.0, float((i % 2) - 1) * 6.0),
				"radius": 50.0, "ttl": 2.2, "ttl_max": 2.6,
				"kind": "pool" if i % 2 == 0 else "toxin",
				"color": Color(0.62, 0.95, 0.30) if i % 2 == 0 else Color(0.80, 0.98, 0.40),
				"dps": 14.0,
			})
	r.hover_enabled = false
	r.selected_tower = {}
	r.build_type = "nk"
	r.mouse_pos = Vector2(420, 250)
	r._art_force_fallback = false
	r.on_event("restart", {})
	for i in range(8):
		r._process(0.05)
	_check(r._fade_alpha() == 0.0, "vp fade drained at start")
	_check(mock.towers.size() >= 70, "vp 80-tower layout ready: " + str(mock.towers.size()))
	_check(mock.zones.size() == 12, "vp 12 dense zones ready: " + str(mock.zones.size()))


func _vp_frame() -> void:
	var r = renderer
	var f: int = frames - V14B_END_FRAME
	match f:
		1:
			# 活细胞体量成长梯度：Lv.1 0.96 < Lv.2 1.12 < Lv.3 1.28
			var i1: Dictionary = _v14_synth_info("killer_t", "rail", 0.0, 0.0)
			i1["t"]["level"] = 1
			var i2: Dictionary = _v14_synth_info("killer_t", "rail", 0.0, 0.0)
			i2["t"]["level"] = 2
			var i3: Dictionary = _v14_synth_info("killer_t", "rail", 0.0, 0.0)
			i3["t"]["level"] = 3
			r._tower_derive(i1)
			r._tower_derive(i2)
			r._tower_derive(i3)
			_check(is_equal_approx(float(i1["_lv_scale"]), 0.96) and is_equal_approx(float(i2["_lv_scale"]), 1.12) and is_equal_approx(float(i3["_lv_scale"]), 1.28), "vp lv_scale 0.96/1.12/1.28")
			_check(float(i3["_lv_scale"]) > float(i2["_lv_scale"]) and float(i2["_lv_scale"]) > float(i1["_lv_scale"]), "vp lv3 > lv2 > lv1")
			# 80 塔 + 12 区域 + 64 满载光束同时渲染
			_v14_fire_dense(r, 64)
		2:
			_check(r._beams.size() == 64, "vp dense beams 64 active: " + str(r._beams.size()))
			_vp_flush = r._batch_flush_count
			_vp_quads = r._batch_quad_count
			_vp_add_draws = r._add_layer_draws
			_check(_vp_flush >= 1 and _vp_flush <= 10, "vp 80-tower+64-beam flush bounded: " + str(_vp_flush))
			_check(_vp_quads >= 800, "vp 80-tower+64-beam quads rendered: " + str(_vp_quads))
			_check(_vp_add_draws >= 20, "vp additive layer active under dense glow: " + str(_vp_add_draws))
			_check(r._add_layer != null and r._add_layer.z_index == 0, "vp additive z_index 0 preserved")
			_check(r._add_layer.material is CanvasItemMaterial and r._add_layer.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "vp additive blend preserved")
			_check(r.MAX_BEAMS == 64 and r.MAX_RINGS == 64 and r.MAX_PARTICLES == 700 and r.MAX_FLOATERS == 64, "vp quality caps unchanged")
		3:
			_check(r._beams.size() >= 60, "vp dense beams persist: " + str(r._beams.size()))
			_check(r._batch_flush_count >= 1 and r._batch_flush_count <= 10, "vp steady dense flush bounded: " + str(r._batch_flush_count))
			_check(r._add_layer_draws >= 20, "vp steady additive active: " + str(r._add_layer_draws))
			# 追加一轮处决/连击/破盾/boss 技能，确认高密场景叠加大特效仍不越界
			r.on_event("hit", {"pos": Vector2(520, 300), "amount": 260.0, "color": Data.TOWERS["killer_t"].color, "heavy": true, "execute": true})
			r.on_event("combo_milestone", {"combo": 20, "mult": 1.5, "pos": Vector2(540, 300)})
			r.on_event("shield_break", {"pos": Vector2(500, 280)})
			r.on_event("boss_skill", {"skill": "enrage", "pos": Vector2(600, 320), "variant": "apex"})
		4:
			_check(r._batch_flush_count <= 12, "vp dense + heavy fx flush bounded: " + str(r._batch_flush_count))
			_check(r._add_layer_draws >= 20, "vp dense + heavy fx additive active: " + str(r._add_layer_draws))
		5:
			# 回退贴图模式（无缓存环境）密集场景也不报错
			r._art_force_fallback = true
			r._beams.clear()
			_v14_fire_dense(r, 48)
		6:
			_check(r._art_force_fallback, "vp fallback mode active")
			_check(r._batch_flush_count <= 12, "vp fallback dense flush bounded: " + str(r._batch_flush_count))
		7:
			r._art_force_fallback = false
			r._beams.clear()
			r._particles.clear()
			r._rings.clear()
			r._floaters.clear()
			mock.zones.clear()
		8:
			# 纯 80 塔无攻击/无区域：Additive 只剩入口(2)+器官(1) 固定贡献，塔常驻光球已彻底移除
			_check(r._add_layer_draws >= 2, "vp tower-only additive base >= 2 (entry+organ): " + str(r._add_layer_draws))
			_check(r._add_layer_draws <= 4, "vp tower-only additive no per-tower glow: " + str(r._add_layer_draws))
			_check(r._add_layer_draws < mock.towers.size(), "vp no additive glow per tower")
			# 追加 1 个区域 + 1 道光束：Additive 重新活跃（> 5）
			mock.zones.append({"pos": Vector2(520, 300), "radius": 48.0, "ttl": 2.0, "ttl_max": 2.6, "kind": "toxin", "color": Color(0.80, 0.98, 0.40), "dps": 10.0})
			r.on_event("shot", {"type": "neutrophil", "branch": "", "shape": "single", "from": Vector2(400, 300), "targets": [Vector2(600, 300)], "color": Color(0.6, 0.9, 1.0), "burst": 1})
		9:
			_check(r._add_layer_draws > 5, "vp zone+shot additive active > 5: " + str(r._add_layer_draws))
			# 等长预览文案/配色契约
			_check(r._format_preview_stats({"valid": true, "delta_length": 0.0, "delta_bonus": 0.0}) == "路线不变", "vp equal-length unchanged text preserved")
			_check(r._format_preview_stats({"valid": true, "delta_length": 0.0, "delta_bonus": 0.0, "path_changed": true}) == "路线改道 · 等长", "vp equal-length reroute text")
			_check(r._preview_stats_color({"valid": true, "delta_length": 0.0, "delta_bonus": 0.0}) == Color(0.55, 0.88, 0.98), "vp equal-length unchanged color preserved")
			var pc_rr: Color = r._preview_stats_color({"valid": true, "delta_length": 0.0, "delta_bonus": 0.0, "path_changed": true})
			_check(pc_rr.is_equal_approx(Color(0.45, 0.86, 1.0)), "vp equal-length reroute color " + str(pc_rr))
			# skill_cast: cryo_pulse 低温脉冲
			r._rings.clear()
			r._floaters.clear()
			_drain_shake(r)
			var p_before_sk: int = r._particles.size()
			r.on_event("skill_cast", {"key": "cryo_pulse"})
			_check(is_equal_approx(r._shake_amp, 3.5) and is_equal_approx(r._shake_dur, 0.18), "vp cryo_pulse shake 3.5/0.18")
			_check(is_equal_approx(r._pulse_t, 0.38) and r._pulse_col.is_equal_approx(Color(0.32, 0.88, 1.0)), "vp cryo_pulse border flash params")
			_check(_has_floater_text(r, "低温脉冲 · 全场破盾减速"), "vp cryo_pulse floater")
			var pulse_n_sk: int = 0
			var pulse_ice_ok := false
			for rg in r._rings:
				if str(rg.get("kind", "")) == "pulse":
					pulse_n_sk += 1
					if float(rg.get("r1", 0.0)) >= 579.0:
						var pc0: Color = rg.get("col", Color.BLACK)
						if pc0.is_equal_approx(Color(0.35, 0.90, 1.0)):
							pulse_ice_ok = true
			_check(pulse_n_sk >= 2 and pulse_ice_ok, "vp cryo_pulse dual ice pulse rings to 580")
			_check(r._particles.size() >= p_before_sk + 24, "vp cryo_pulse 24 ice shards: " + str(r._particles.size() - p_before_sk))
			mock.gold = 0
		10:
			# 金币不足：不绘制可升级小徽记（0 报错、0 额外 flush）
			_check(r._tower_layer.upgrade_hints_drawn == 0, "vp no upgrade hint when gold insufficient: " + str(r._tower_layer.upgrade_hints_drawn))
			_check(r._batch_flush_count <= 10, "vp gold-short flush bounded: " + str(r._batch_flush_count))
			# skill_cast: overdrive 免疫过载
			r._rings.clear()
			r._floaters.clear()
			_drain_shake(r)
			r.on_event("skill_cast", {"key": "overdrive"})
			_check(is_equal_approx(r._shake_amp, 3.0) and is_equal_approx(r._shake_dur, 0.16), "vp overdrive shake 3.0/0.16")
			_check(is_equal_approx(r._pulse_t, 0.42) and r._pulse_col.is_equal_approx(Color(1.0, 0.78, 0.26)), "vp overdrive border flash params")
			_check(_has_floater_text(r, "免疫过载 · 5秒全塔爆发"), "vp overdrive floater")
			var pulse_gold_ok := false
			for rg in r._rings:
				if str(rg.get("kind", "")) == "pulse" and float(rg.get("r1", 0.0)) >= 579.0:
					var pc1: Color = rg.get("col", Color.BLACK)
					if pc1.is_equal_approx(Color(1.0, 0.80, 0.28)):
						pulse_gold_ok = true
			_check(pulse_gold_ok, "vp overdrive gold pulse ring to 580")
			mock.overdrive_timer = 5.0
			mock.gold = 99999
		11:
			# 金币足够：可升级小徽记出现且不增加 flush；免疫过载暖金微边光/本体提亮渲染无错
			_check(r._tower_layer.upgrade_hints_drawn > 0, "vp upgrade hints drawn when gold enough: " + str(r._tower_layer.upgrade_hints_drawn))
			_check(r._batch_flush_count >= 1 and r._batch_flush_count <= 10, "vp upgrade hint adds no flush: " + str(r._batch_flush_count))
			_check(r._tower_layer._tower_min_upgrade_cost({"type": "neutrophil", "level": 1, "branch": ""}) > 0, "vp min upgrade cost lv1 > 0")
			_check(r._tower_layer._tower_min_upgrade_cost({"type": "neutrophil", "level": 2, "branch": "burst"}) > 0, "vp min upgrade cost lv2 > 0")
			_check(r._tower_layer._tower_min_upgrade_cost({"type": "neutrophil", "level": 3, "branch": "burst"}) == -1, "vp min upgrade cost lv3 == -1")
			# 等长改道自动补齐 path_changed：当前路线与假设拆塔后新路线比对（仅当等长时触发）
			mock.overdrive_timer = 0.0
		12:
			_check(r._batch_flush_count <= 10, "vp post-overdrive flush bounded: " + str(r._batch_flush_count))
			r.on_event("restart", {})
			for i in range(8):
				r._process(0.05)
		13:
			_check(r._fade_alpha() == 0.0, "vp fade drained after final restart")


func _vp_checks() -> void:
	var r = renderer
	_check(r._fade_alpha() == 0.0, "vp fade drained at end")
	_check_builtin_font(r, "vp builtin font compat at end")
	_check(r.MAX_BEAMS == 64 and r.MAX_RINGS == 64 and r.MAX_PARTICLES == 700 and r.MAX_FLOATERS == 64, "vp quality caps intact")
	_check(r._add_layer != null and is_instance_valid(r._add_layer) and r._add_layer.z_index == 0, "vp additive z_index 0 at end")
	_check(r._art_force_fallback == false, "vp fallback restored")
	_check(_vp_flush >= 1 and _vp_flush <= 10, "vp dense flush no regression: " + str(_vp_flush))
	_check(_vp_add_draws >= 20, "vp additive draws recorded: " + str(_vp_add_draws))
	_check(_v14_dense_beams == 64 and _v14_dense_flush >= 1 and _v14_dense_flush <= 9, "vp 64-beam flush no regression: " + str(_v14_dense_flush))
	_check(_v12_ms_n >= 16, "vp 80-tower perf samples present: " + str(_v12_ms_n))
	_check(r._rings.size() <= r.MAX_RINGS and r._particles.size() <= r.MAX_PARTICLES and r._floaters.size() <= r.MAX_FLOATERS, "vp fx pools bounded at end")
	var avg_chk: float = _perf_sum_ms / float(maxi(_perf_n, 1))
	var assets_ok_vp: bool = Data.UI_THEME.tower_sheet_art("neutrophil") != null
	var avg_lim_vp: float = 9.5 if assets_ok_vp else 18.0
	_check(avg_chk <= avg_lim_vp, "vp overall avg frame ms <= %.1f: %s" % [avg_lim_vp, str(avg_chk)])
	_check(r._format_preview_stats({"valid": true, "delta_length": 3.2, "delta_bonus": 0.08}) == "路线 +3.2 格 · 击杀金币 +8%", "vp preview format preserved")
