extends SceneTree
## 渲染器 v3 自测 + 视觉演示脚本（MockGame，不依赖 scripts/game.gd）。
## 运行：godot --headless --path "<project>" -s tests/test_renderer.gd
## 截图：godot --path "<project>" -s tests/test_renderer.gd --write-movie /tmp/out/frame.png --fixed-fps 30
## 覆盖：4 张地图（petri/vessel/marrow/lymph）× menu/ready/fighting/won/lost、
## 6 种塔（含 nk flame/frost、dendritic empower/haste 与光环连线）、
## 飞行敌人 aerosol/phage、灼烧/护盾/减速/中毒/易伤/狂暴、cone 扇形特效、
## 全部旧事件、boss_spawn/enrage/首领击破、预览各 reason、脏数据、game=null。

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
		}
		for k in overrides.keys():
			e[k] = overrides[k]
		enemies.append(e)
		enemy_route_idx[eid] = ridx
		return e

	func _recalc_route() -> void:
		var entry: Vector2i = map.get("entry", Vector2i(0, 5))
		var exit_c: Vector2i = map.get("exit", Vector2i(24, 5))
		var blocked: Array = map.get("blocked", [])
		var tw_cells: Array = []
		for t in towers:
			tw_cells.append(t.cell)
		var dist := {entry: 0}
		var prev := {}
		var open: Array = [entry]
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
				if nb != exit_c and (blocked.has(nb) or tw_cells.has(nb)):
					continue
				var nd: float = best_d + 1.0
				if not dist.has(nb) or nd < dist[nb]:
					dist[nb] = nd
					prev[nb] = cur
					if not open.has(nb):
						open.append(nb)
		var out_r: Array = []
		if entry == exit_c:
			out_r.append(entry)
		elif prev.has(exit_c):
			var c: Vector2i = exit_c
			while c != entry:
				out_r.push_front(c)
				if not prev.has(c):
					break
				c = prev[c]
			out_r.push_front(entry)
		route = out_r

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


enum Phase { PETRI_MENU, PETRI_PLAY, VESSEL_MENU, VESSEL_PLAY, MARROW_MENU, MARROW_PLAY, LYMPH_MENU, LYMPH_PLAY, DIRTY, ENDED }

var renderer
var mock
var frames: int = 0
var phase: int = Phase.PETRI_MENU
var fails: int = 0


func _initialize() -> void:
	mock = MockGame.new()
	renderer = RendererScript.new()
	renderer.game = mock
	root.add_child(renderer)
	renderer.mouse_pos = Vector2(420, 250)
	renderer.build_type = "nk"
	renderer.hover_enabled = false
	mock.set_map(0)
	print("[test] init ok, maps=", Data.MAPS.size(), " towers=", Data.TOWERS.size(), " enemies=", Data.ENEMIES.size(), " route_len=", mock.route.size())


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
			pass

	if frames >= 86:
		print("[test] PASS frames=", frames, " fails=", fails)
		quit(0)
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
