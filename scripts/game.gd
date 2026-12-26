extends RefCounted
## 细胞阵地 v3 —— 玩法核心（纯逻辑，不绘制任何东西）：迷宫塔防。
## 26×11 格网；入口→出口 8 邻域流场寻路；放塔/卖塔实时改变路线；飞行敌人直线飞向出口；
## 6 种防御塔（含 NK 扇形喷吐、树突细胞光环）与 2 级分支；护盾/冲刺/分裂/召唤/狂暴/灼烧；
## 3 档难度、普通/无尽模式、得分/星级/评级与本地最高分。
## 用法：const GameCoreScript := preload("res://scripts/game.gd")，然后 GameCoreScript.new()。

const Data := preload("res://scripts/data.gd")
const PathfindingScript := preload("res://scripts/core/pathfinding.gd")
const CombatScript := preload("res://scripts/core/combat.gd")
const WaveDirectorScript := preload("res://scripts/core/wave_director.gd")
const SaveStoreScript := preload("res://scripts/core/save_store.gd")
const SkillsScript := preload("res://scripts/core/skills.gd")

signal sfx(sound_name: String)
signal event(kind: String, data: Dictionary)

const INF_DIST := 1e9
# v23：炮塔索敌节流 —— 射程内无目标时每 0.1s 才重扫一次敌人（原每帧全塔 × 全敌扫描）
const TARGET_SCAN_RETRY_INTERVAL := 0.1
# 固定顺序：先 4 个正交，再 4 个对角（_next_hop 并列时优先正交、再按此顺序）
const NEIGHBORS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

# ── 状态字段（renderer / ui / main 直接读取，名字必须稳定）──
var state: String = "menu"  # menu | ready | fighting | won | lost
var paused: bool = false
var speed: float = 1.0
var gold: int = 0
var health: int = Data.MAX_HEALTH
var wave: int = 0
var ready_timer: float = 0.0
var map_index: int = 0
var map: Dictionary = {}
var difficulty_index: int = 1
var difficulty: Dictionary = {}
var mode: String = "normal"  # normal | endless
var score: int = 0
var rating_stars: int = 0
var rating_grade: String = ""
var result: Dictionary = {}
var highscores: Dictionary = {}
var highscores_path: String = Data.HIGHSCORES_PATH
var autosave_path: String = SaveStoreScript.DEFAULT_AUTOSAVE_PATH
var wave_auto_mode: String = "auto"  # auto(4s) | fast(0.85s连波+首领/低血停顿) | manual(手动开波)
var auto_wave_brake: String = ""     # "" | "boss" | "low_hp"
var enemies: Array = []
var towers: Array = []
var spawn_queue: Array = []
var zones: Array = []
var route: Array = []
var route_length: float = 0.0
var route_base: float = 0.0
var route_ratio: float = 1.0
var route_gold_bonus: float = 0.0
var wave_mutation: String = ""
var wave_mutation_info: Dictionary = {}
var elapsed_time: float = 0.0
var combo: int = 0
# v18：局内主动技能（Q 低温细胞因子 / E 免疫过载）
var skill_cooldowns: Dictionary = {"cryo_pulse": 0.0, "overdrive": 0.0}
var overdrive_timer: float = 0.0
var stats: Dictionary = {
	"kills": 0,
	"gold_earned": 0,
	"towers_built": 0,
	"damage_dealt": 0.0,
	"leaks": 0,
	"max_combo": 0,
	"wave_log": [],
	"damage_by_tower": {},
}

# ── 内部状态 ──
var spawn_timer: float = 0.0
var _next_id: int = 1
var _wave_hp_scale: float = 1.0
var _dot_timer: float = 0.0
var _combo_timer: float = 0.0
var _wave_active: bool = false
var _wave_snap_score: int = 0
var _wave_snap_kills: int = 0
var _wave_snap_leaks: int = 0
var _wave_snap_mutation: String = ""
var _flow: PackedFloat32Array = PackedFloat32Array()
var _wall: PackedByteArray = PackedByteArray()
var _base_wall: PackedByteArray = PackedByteArray()
var _tower_cells: Array = []
# 已出售塔的摘要记录（用于本局 MVP 评选，卖塔后仍保留战绩）
var _sold_tower_records: Array = []
# v12 性能：塔布局版本号（渲染器悬停寻路/路线缓存失效键，单调递增）
var layout_version: int = 0
# v12 性能：光环有效属性缓存（tower_id -> 有效数值条目）
var _aura_dirty: bool = true
var _aura_cache_count: int = -1
var _aura_cache: Dictionary = {}
var _aura_sig: Array = []
var _aura_refs: Array = []
var _aura_indices: Array = []
# 塔 id -> 塔字典引用（快速判断来源塔是否仍在场）
var _tower_by_id: Dictionary = {}
# v23：索敌节流状态（tower_id -> 剩余等待秒数）
var _target_retry: Dictionary = {}
var _target_scan_enemy_count: int = -1
var _target_retry_layout_version: int = -1
var _target_scan_count: int = 0
# Phase 3a：核心子模块（各自持有 self 引用，直接读写本实例状态字段）
var _path
var _combat
var _wave
var _save
var _skills


func _init() -> void:
	_path = PathfindingScript.new(self)
	_combat = CombatScript.new(self)
	_wave = WaveDirectorScript.new(self)
	_save = SaveStoreScript.new(self)
	_skills = SkillsScript.new(self)
	state = "menu"
	paused = false
	speed = 1.0
	wave = 0
	ready_timer = 0.0
	health = Data.MAX_HEALTH
	difficulty_index = 1
	difficulty = Data.DIFFICULTIES[1]
	mode = "normal"
	score = 0
	rating_stars = 0
	rating_grade = ""
	result = {}
	highscores_path = Data.HIGHSCORES_PATH
	_apply_map_meta(0)
	gold = int(map.start_gold)
	_reset_runtime()
	_path._rebuild_flow()
	_save._load_highscores()


func select_map(index: int) -> void:
	if state != "menu":
		return
	if index < 0 or index >= Data.MAPS.size():
		return
	_apply_map_meta(index)
	zones.clear()
	_path._rebuild_flow()


func select_difficulty(index: int) -> void:
	if state != "menu":
		return
	if index < 0 or index >= Data.DIFFICULTIES.size():
		return
	difficulty_index = index
	difficulty = Data.DIFFICULTIES[index]


func select_mode(mode_str: String) -> void:
	if state != "menu":
		return
	if mode_str != "normal" and mode_str != "endless":
		return
	mode = mode_str


func start_game(idx: int = -1) -> void:
	if idx >= 0 and idx < Data.MAPS.size():
		_apply_map_meta(idx)
	else:
		_apply_map_meta(map_index)
	state = "ready"
	paused = false
	speed = 1.0
	gold = int(map.start_gold) + int(difficulty.get("gold_add", 0))
	health = Data.MAX_HEALTH
	wave = 0
	ready_timer = Data.AUTO_WAVE_DELAY
	auto_wave_brake = ""
	score = 0
	rating_stars = 0
	rating_grade = ""
	result = {}
	_reset_runtime()
	_path._rebuild_flow()
	_save.clear_run_autosave()
	event.emit("restart", {})


func restart() -> void:
	start_game(-1)


func back_to_menu() -> void:
	if state == "ready" and wave >= 1 and health > 0:
		_save.save_run_autosave()
	_apply_map_meta(map_index)
	state = "menu"
	paused = false
	speed = 1.0
	gold = int(map.start_gold)
	health = Data.MAX_HEALTH
	wave = 0
	ready_timer = 0.0
	auto_wave_brake = ""
	score = 0
	rating_stars = 0
	rating_grade = ""
	result = {}
	_reset_runtime()
	_path._rebuild_flow()
	event.emit("restart", {})


func _apply_map_meta(index: int) -> void:
	map_index = index
	map = Data.MAPS[index]
	var cols: int = Data.GRID_COLS
	var rows: int = Data.GRID_ROWS
	var n: int = cols * rows
	_base_wall = PackedByteArray()
	_base_wall.resize(n)
	_base_wall.fill(0)
	for b in map.get("blocked", []):
		var bc: Vector2i = b
		if Data.cell_in_bounds(bc):
			_base_wall[bc.y * cols + bc.x] = 1
	var entry_cell: Vector2i = map.entry
	var exit_cell: Vector2i = map.exit
	_base_wall[entry_cell.y * cols + entry_cell.x] = 0
	_base_wall[exit_cell.y * cols + exit_cell.x] = 0
	_wall = _base_wall.duplicate()
	_tower_cells.clear()


func _reset_runtime() -> void:
	enemies.clear()
	towers.clear()
	spawn_queue.clear()
	zones.clear()
	if stats == null or not (stats is Dictionary):
		stats = {"kills": 0, "gold_earned": 0, "towers_built": 0, "damage_dealt": 0.0, "leaks": 0, "max_combo": 0, "wave_log": [], "damage_by_tower": {}}
	else:
		stats.kills = 0
		stats.gold_earned = 0
		stats.towers_built = 0
		stats.damage_dealt = 0.0
		stats.leaks = 0
		stats["max_combo"] = 0
		stats["wave_log"] = []
		stats["damage_by_tower"] = {}
	_sold_tower_records.clear()
	_target_retry.clear()
	_target_scan_enemy_count = -1
	_target_retry_layout_version = -1
	_target_scan_count = 0
	_next_id = 1
	_wave_hp_scale = 1.0
	_dot_timer = 0.0
	spawn_timer = 0.0
	_tower_cells.clear()
	wave_mutation = ""
	wave_mutation_info = {}
	elapsed_time = 0.0
	combo = 0
	_combo_timer = 0.0
	_wave_active = false
	_wave_snap_score = 0
	_wave_snap_kills = 0
	_wave_snap_leaks = 0
	_wave_snap_mutation = ""
	# v18：重置主动技能冷却与过载计时
	if skill_cooldowns == null or not (skill_cooldowns is Dictionary):
		skill_cooldowns = {}
	skill_cooldowns.clear()
	for sk in Data.SKILL_ORDER:
		skill_cooldowns[sk] = 0.0
	overdrive_timer = 0.0
	# v12：重置布局版本与光环缓存
	layout_version += 1
	_aura_dirty = true
	_aura_cache_count = -1
	_aura_cache.clear()
	_aura_sig.clear()
	_aura_refs.clear()
	_aura_indices.clear()
	_tower_by_id.clear()


func update(delta: float) -> void:
	if state == "menu" or state == "won" or state == "lost":
		return
	if paused or delta <= 0.0:
		return
	elapsed_time += delta
	var dt: float = delta * speed
	# 连击计时（战斗 dt，倍速缩放后）
	if _combo_timer > 0.0:
		_combo_timer = maxf(0.0, _combo_timer - dt)
		if _combo_timer <= 0.0:
			combo = 0

	# 每帧衰减 + 敌人计时
	for t in towers:
		t.fire_flash = maxf(0.0, t.fire_flash - dt)
	for e in enemies:
		if not e.has("mutation"):
			e["mutation"] = ""
		if not e.has("frenzy"):
			e["frenzy"] = false
		if not e.has("regen_pause"):
			e["regen_pause"] = 0.0
		e.flash = maxf(0.0, e.flash - dt)
		e.age += dt
		if e.slow_timer > 0.0:
			e.slow_timer = maxf(0.0, e.slow_timer - dt)
			if e.slow_timer <= 0.0:
				e.slow_factor = 0.0
		if e.vulnerable_timer > 0.0:
			e.vulnerable_timer = maxf(0.0, e.vulnerable_timer - dt)
			if e.vulnerable_timer <= 0.0:
				e.vulnerable_bonus = 0.0
		if e.poison_timer > 0.0:
			e.poison_timer = maxf(0.0, e.poison_timer - dt)
			if e.poison_timer <= 0.0:
				e.poison_dps = 0.0
		if e.burn_timer > 0.0:
			e.burn_timer = maxf(0.0, e.burn_timer - dt)
			if e.burn_timer <= 0.0:
				e.burn_dps = 0.0
		# 再生变异：受伤后暂停，计时结束且未满血时按最大生命百分比回血
		var mkey: String = str(e["mutation"])
		if mkey != "":
			var mdef: Dictionary = Data.mutation_def(mkey)
			if mdef.has("regen_pct"):
				e["regen_pause"] = maxf(0.0, float(e["regen_pause"]) - dt)
				if float(e["regen_pause"]) <= 0.0 and float(e.hp) > 0.0 and float(e.hp) < float(e.max_hp):
					e.hp = minf(float(e.max_hp), float(e.hp) + float(e.max_hp) * float(mdef.regen_pct) * dt)

	# 区域 TTL
	for i in range(zones.size() - 1, -1, -1):
		zones[i].ttl -= dt
		if zones[i].ttl <= 0.0:
			zones.remove_at(i)

	if state == "ready":
		if wave_auto_mode == "manual":
			pass
		elif wave_auto_mode == "fast" and auto_wave_brake != "":
			pass
		else:
			ready_timer -= dt
			if ready_timer <= 0.0:
				auto_wave_brake = ""
				_wave.call_next_wave()

	if state != "fighting":
		return

	# 主动技能计时（冷却 / 过载持续时间；仅 fighting 且未暂停时推进）
	_skills.tick(dt)

	# ① 刷怪
	if not spawn_queue.is_empty():
		spawn_timer -= dt
		if spawn_timer <= 0.0:
			var entry: Dictionary = spawn_queue.pop_front()
			_wave._spawn_from_queue(str(entry.kind))
			spawn_timer = float(entry.delay)

	# ② 敌人移动与计时（含漏怪/失败）
	for e in enemies.duplicate():
		if bool(e.get("_dead", false)):
			continue
		if _wave._update_enemy_movement(e, dt):
			return

	# ③ 持续伤害（毒 + 灼烧 + 腐蚀池；腐蚀池只伤地面敌人）
	_dot_timer += dt
	while _dot_timer >= Data.DOT_TICK:
		_dot_timer -= Data.DOT_TICK
		for e in enemies.duplicate():
			if bool(e.get("_dead", false)):
				continue
			var dps: float = 0.0
			var src = null
			var top_dps: float = 0.0
			if e.poison_timer > 0.0:
				dps += e.poison_dps
				if e.poison_dps > top_dps:
					top_dps = e.poison_dps
					src = e.get("poison_source", null)
			if e.burn_timer > 0.0:
				dps += e.burn_dps
				if e.burn_dps > top_dps:
					top_dps = e.burn_dps
					src = e.get("burn_source", null)
			if not zones.is_empty() and not _wave._is_flying(e.kind):
				for z in zones:
					var zr: float = float(z.radius)
					if e.pos.distance_squared_to(z.pos) <= zr * zr:
						dps += z.dps
						if z.dps > top_dps:
							top_dps = z.dps
							src = z.get("source", null)
			if dps > 0.0:
				# 击杀归属：来源塔仍在场才计入 kills，已卖则传 null（不报错、不归属）；
				# 伤害统计仍按来源塔类型记入 damage_by_tower（即使塔已卖）
				var src_type: String = str(src.get("type", "")) if src is Dictionary else ""
				var kill_src = src if (src is Dictionary and _combat._is_tower_present(src)) else null
				_combat._damage(e, dps * Data.DOT_TICK, kill_src, true, false, src_type)

	# ④ 塔攻击（v12d：循环前统一校验一次光环缓存，避免 120 次重复扫光环塔）
	_combat._ensure_aura_cache()
	# v23：敌人数量变化（入场 / 击杀）或塔布局变化（射程光环变化）立即解除轮空重试，保证即时响应
	if enemies.size() != _target_scan_enemy_count or layout_version != _target_retry_layout_version:
		_target_scan_enemy_count = enemies.size()
		_target_retry_layout_version = layout_version
		_target_retry.clear()
	var has_enemies: bool = not enemies.is_empty()
	for t in towers:
		t.cooldown = maxf(0.0, t.cooldown - dt)
		if str(Data.TOWERS[t.type].shape) == "aura":
			# 光环塔不攻击：冷却保持 0，朝向缓慢旋转
			t.cooldown = 0.0
			t.aim_angle = wrapf(t.aim_angle + dt * 0.8, -PI, PI)
			continue
		if t.cooldown > 0.0 or not has_enemies:
			continue
		var tid: int = int(t.id)
		if not _target_retry.is_empty():
			var wait_t: float = float(_target_retry.get(tid, 0.0))
			if wait_t > 0.0:
				wait_t = maxf(0.0, wait_t - dt)
				if wait_t > 0.0:
					_target_retry[tid] = wait_t
					continue
				_target_retry.erase(tid)
		var eff: Dictionary = _combat._tower_effective_stats_unchecked(t)
		var attack_range: float = float(eff.range)
		_target_scan_count += 1
		var target: Dictionary = _combat._find_target(t.pos, attack_range, t.type == "killer_t", str(t.get("target_mode", "first")))
		if target.is_empty():
			_target_retry[tid] = TARGET_SCAN_RETRY_INTERVAL
			continue
		t.aim_angle = (target.pos - t.pos).angle()
		t.fire_flash = 0.12
		t.cooldown = float(eff.cooldown)
		_combat._fire_tower(t, target, eff)

	# ⑤ 清波判定
	if state == "fighting" and spawn_queue.is_empty() and enemies.is_empty():
		var bonus: int = Data.WAVE_CLEAR_BASE_BONUS + wave * Data.WAVE_CLEAR_PER_WAVE
		gold += bonus
		stats.gold_earned += bonus
		score += Data.SCORE_PER_WAVE * wave
		zones.clear()
		_wave._log_current_wave()
		event.emit("wave_clear", {"wave": wave, "bonus": bonus})
		sfx.emit("wave_clear")
		if mode == "normal" and wave >= Data.TOTAL_WAVES:
			state = "won"
			_save.clear_run_autosave()
			_wave._finish(true)
			event.emit("won", {})
			sfx.emit("won")
		else:
			state = "ready"
			auto_wave_brake = ""
			if wave_auto_mode == "fast":
				var nw: Dictionary = Data.wave_def(wave + 1)
				var next_boss: bool = false
				for ng in nw.get("groups", []):
					var nk: String = str(ng.get("kind", ""))
					if nk == "boss" or bool(Data.ENEMIES.get(nk, {}).get("is_boss", false)):
						next_boss = true
						break
				if next_boss:
					auto_wave_brake = "boss"
					ready_timer = Data.AUTO_WAVE_DELAY
				elif health <= 4:
					auto_wave_brake = "low_hp"
					ready_timer = Data.AUTO_WAVE_DELAY
				else:
					ready_timer = 0.85
			else:
				ready_timer = Data.AUTO_WAVE_DELAY
			_save.save_run_autosave()


func emit_sfx(sound_name: String) -> void:
	sfx.emit(sound_name)


func _snap_cell(pos: Vector2) -> Vector2i:
	return Vector2i(
		int(round((pos.x - Data.FIELD_ORIGIN.x - Data.GRID * 0.5) / Data.GRID)),
		int(round((pos.y - Data.FIELD_ORIGIN.y - Data.GRID * 0.5) / Data.GRID))
	)


func get_snap_pos(pos: Vector2) -> Vector2:
	return Data.cell_center(_snap_cell(pos))


func place_block_reason(pos: Vector2, type_key: String) -> String:
	if not Data.TOWERS.has(type_key):
		return "type"
	var cell: Vector2i = _snap_cell(pos)
	if not Data.cell_in_bounds(cell):
		return "bounds"
	if cell == map.entry or cell == map.exit or Data.map_cell_blocked(map, cell):
		return "blocked"
	for t in towers:
		if t.cell == cell:
			return "occupied"
	for e in enemies:
		if _wave._is_flying(e.kind):
			continue  # 飞行敌人不阻挡放塔
		if e.cell == cell or e.target_cell == cell:
			return "enemy"
	var extra_idx: int = cell.y * Data.GRID_COLS + cell.x
	if not _path._can_reach_with_extra(extra_idx):
		return "path"
	if gold < int(Data.TOWERS[type_key].cost):
		return "gold"
	return ""


func can_place_at(snapped_pos: Vector2, type_key: String) -> bool:
	var reason: String = place_block_reason(snapped_pos, type_key)
	return reason == "" or reason == "gold"


func try_place_tower(pos: Vector2, type_key: String) -> bool:
	var reason: String = place_block_reason(pos, type_key)
	if reason != "":
		return false
	var cell: Vector2i = _snap_cell(pos)
	var def: Dictionary = Data.TOWERS[type_key]
	var cfg: Dictionary = Data.tower_config(type_key, 1, "")
	var id: int = _next_id
	_next_id += 1
	var center: Vector2 = Data.cell_center(cell)
	var tower: Dictionary = {
		"id": id,
		"type": type_key,
		"cell": cell,
		"pos": center,
		"branch": "",
		"level": 1,
		"cooldown": 0.0,
		"cooldown_max": float(cfg.cooldown),
		"damage": float(cfg.damage),
		"range": float(cfg.range),
		"spent": int(def.cost),
		"kills": 0,
		"aim_angle": 0.0,
		"fire_flash": 0.0,
		"target_mode": "first",
		"damage_dealt": 0.0,
		"fresh": true,
	}
	towers.append(tower)
	_tower_by_id[id] = tower
	layout_version += 1
	_aura_dirty = true
	gold -= int(def.cost)
	stats.towers_built += 1
	_path._rebuild_flow()
	event.emit("place", {"pos": center, "type": type_key})
	sfx.emit("place")
	return true


## 设置单塔索敌优先级（光环塔不可设置）。成功返回 true。
func set_tower_target_mode(tower: Dictionary, mode_key: String) -> bool:
	if tower.is_empty() or _combat._find_tower(tower) < 0:
		return false
	var type_key: String = str(tower.get("type", ""))
	if not Data.TOWERS.has(type_key) or str(Data.TOWERS[type_key].shape) == "aura":
		return false
	if not Data.TARGET_PRIORITIES.has(mode_key):
		return false
	tower["target_mode"] = mode_key
	_target_retry.erase(int(tower.get("id", -1)))
	event.emit("target_mode", {"pos": tower.pos, "mode": mode_key})
	sfx.emit("select")
	return true


## 按 Data.TARGET_PRIORITIES 循环切换索敌优先级；失败返回空串。
func cycle_tower_target_mode(tower: Dictionary) -> String:
	var cur: String = str(tower.get("target_mode", "first")) if not tower.is_empty() else "first"
	var nxt: String = Data.next_target_priority(cur)
	if set_tower_target_mode(tower, nxt):
		return nxt
	return ""


func tower_at(pos: Vector2):
	var cell: Vector2i = Data.pos_to_cell(pos)
	for t in towers:
		if t.cell == cell:
			return t
	return null


func tower_stats(type_key: String, level: int, branch_key: String = "") -> Dictionary:
	var cfg: Dictionary = Data.tower_config(type_key, level, branch_key)
	if cfg.is_empty():
		return {}
	return {
		"damage": float(cfg.damage),
		"cooldown": float(cfg.cooldown),
		"range": float(cfg.range),
	}


func tower_upgrade_cost(tower: Dictionary, branch_key: String = "") -> int:
	if tower.is_empty() or _combat._find_tower(tower) < 0:
		return -1
	var lvl: int = int(tower.level)
	if lvl == 1:
		var b: Dictionary = Data.tower_branch(str(tower.type), branch_key)
		if b.is_empty():
			return -1
		return int(b.upgrade_cost[0])
	if lvl == 2:
		var b2: Dictionary = Data.tower_branch(str(tower.type), str(tower.branch))
		if b2.is_empty():
			return -1
		return int(b2.upgrade_cost[1])
	return -1


func upgrade_tower(tower: Dictionary, branch_key: String = "") -> bool:
	if tower.is_empty() or _combat._find_tower(tower) < 0:
		return false
	var lvl: int = int(tower.level)
	var type_key: String = str(tower.type)
	if lvl == 1:
		var b: Dictionary = Data.tower_branch(type_key, branch_key)
		if b.is_empty():
			return false
		var cost: int = int(b.upgrade_cost[0])
		if gold < cost:
			return false
		gold -= cost
		tower.spent += cost
		tower.level = 2
		tower.branch = branch_key
		var cfg: Dictionary = Data.tower_config(type_key, 2, branch_key)
		tower.damage = float(cfg.damage)
		tower.cooldown_max = float(cfg.cooldown)
		tower.range = float(cfg.range)
		tower.cooldown = minf(tower.cooldown, tower.cooldown_max)
		tower["fresh"] = false
		layout_version += 1
		_aura_dirty = true
		event.emit("upgrade", {"pos": tower.pos, "type": type_key, "level": 2, "branch": branch_key})
		sfx.emit("upgrade")
		return true
	if lvl == 2:
		var br: String = str(tower.branch)
		var b2: Dictionary = Data.tower_branch(type_key, br)
		if b2.is_empty():
			return false
		var cost2: int = int(b2.upgrade_cost[1])
		if gold < cost2:
			return false
		gold -= cost2
		tower.spent += cost2
		tower.level = 3
		var cfg2: Dictionary = Data.tower_config(type_key, 3, br)
		tower.damage = float(cfg2.damage)
		tower.cooldown_max = float(cfg2.cooldown)
		tower.range = float(cfg2.range)
		tower.cooldown = minf(tower.cooldown, tower.cooldown_max)
		tower["fresh"] = false
		layout_version += 1
		_aura_dirty = true
		event.emit("upgrade", {"pos": tower.pos, "type": type_key, "level": 3, "branch": br})
		sfx.emit("upgrade")
		return true
	return false


func tower_sell_value(tower: Dictionary) -> int:
	if tower.is_empty() or not tower.has("spent"):
		return 0
	# 未开火/未升级的新塔：100% 原价撤回；其余走常规 65% 返还
	if bool(tower.get("fresh", false)):
		return int(tower.get("spent", 0))
	return int(round(float(tower.get("spent", 0)) * Data.SELL_REFUND_RATIO))


func sell_tower(tower: Dictionary) -> bool:
	if tower.is_empty():
		return false
	var idx: int = _combat._find_tower(tower)
	if idx < 0:
		return false
	var refund: int = tower_sell_value(tower)
	var full_refund: bool = bool(tower.get("fresh", false))
	_sold_tower_records.append({
		"id": int(tower.get("id", 0)),
		"type": str(tower.get("type", "")),
		"branch": str(tower.get("branch", "")),
		"level": int(tower.get("level", 1)),
		"damage": float(tower.get("damage_dealt", 0.0)),
		"kills": int(tower.get("kills", 0)),
	})
	gold += refund
	_tower_by_id.erase(int(tower.get("id", -1)))
	towers.remove_at(idx)
	layout_version += 1
	_aura_dirty = true
	_path._rebuild_flow()
	event.emit("sell", {"pos": tower.pos, "type": tower.type, "refund": refund, "full_refund": full_refund})
	sfx.emit("sell")
	return true


## 撤回最近一座「未开火/未升级」的新塔（原价返还）；没有可撤回的塔返回 {}。
func undo_last_fresh_tower() -> Dictionary:
	for i in range(towers.size() - 1, -1, -1):
		var t = towers[i]
		if t is Dictionary and bool(t.get("fresh", false)):
			if sell_tower(t):
				return t
			return {}
	return {}

# ── Phase 3a：核心子模块薄转发（保持全部既有内部/公共调用契约与测试兼容）──
# 寻路（scripts/core/pathfinding.gd）
func _compute_flow(extra_idx: int = -1) -> PackedFloat32Array: return _path._compute_flow(extra_idx)
func _compute_flow_with_walls(walls: PackedByteArray, extra_idx: int = -1) -> PackedFloat32Array: return _path._compute_flow_with_walls(walls, extra_idx)
func _heap_push(heap: Array, item: Vector2) -> void: return _path._heap_push(heap, item)
func _heap_pop(heap: Array) -> Vector2: return _path._heap_pop(heap)
func _flow_dist(cell: Vector2i) -> float: return _path._flow_dist(cell)
func _is_walkable_cell(cell: Vector2i) -> bool: return _path._is_walkable_cell(cell)
func _can_step(from_cell: Vector2i, to_cell: Vector2i) -> bool: return _path._can_step(from_cell, to_cell)
func _next_hop(cell: Vector2i) -> Vector2i: return _path._next_hop(cell)
func _next_hop_with(cell: Vector2i, walls: PackedByteArray, flow: PackedFloat32Array) -> Vector2i: return _path._next_hop_with(cell, walls, flow)
func _trace_route_with(walls: PackedByteArray, flow: PackedFloat32Array) -> Array: return _path._trace_route_with(walls, flow)
func _rebuild_flow() -> void: return _path._rebuild_flow()
func _rebuild_route() -> void: return _path._rebuild_route()
func _compute_route_metrics() -> void: return _path._compute_route_metrics()
func preview_route_stats(cell: Vector2i, remove: bool = false) -> Dictionary: return _path.preview_route_stats(cell, remove)
func preview_route_path(cell: Vector2i, remove: bool = false) -> Array: return _path.preview_route_path(cell, remove)
func _can_reach_with_extra(extra_idx: int) -> bool: return _path._can_reach_with_extra(extra_idx)
# 战斗（scripts/core/combat.gd）
func _aura_mult_for(tower: Dictionary) -> Dictionary: return _combat._aura_mult_for(tower)
func _is_tower_present(tower) -> bool: return _combat._is_tower_present(tower)
func _ensure_aura_cache() -> void: return _combat._ensure_aura_cache()
func _rebuild_aura_cache() -> void: return _combat._rebuild_aura_cache()
func _cache_effective_for(t: Dictionary, auras: Array) -> void: return _combat._cache_effective_for(t, auras)
func _tower_matches_cache(tower: Dictionary, c: Dictionary) -> bool: return _combat._tower_matches_cache(tower, c)
func ensure_aura_cache() -> void: return _combat.ensure_aura_cache()
func _tower_effective_stats_unchecked(tower: Dictionary) -> Dictionary: return _combat._tower_effective_stats_unchecked(tower)
func tower_effective_stats_cached(tower: Dictionary) -> Dictionary: return _combat.tower_effective_stats_cached(tower)
func tower_effective_stats(tower: Dictionary) -> Dictionary: return _combat.tower_effective_stats(tower)
func _find_target(pos: Vector2, attack_range: float, prefer_boss: bool, target_mode: String = "first") -> Dictionary: return _combat._find_target(pos, attack_range, prefer_boss, target_mode)
func _target_earlier(a: Dictionary, b: Dictionary) -> bool: return _combat._target_earlier(a, b)
func _emit_shot(tower: Dictionary, branch: String, shape: String, targets: Array, color: Color, burst: int, extra: Dictionary = {}) -> void: return _combat._emit_shot(tower, branch, shape, targets, color, burst, extra)
func _fire_tower(tower: Dictionary, target: Dictionary, eff: Dictionary) -> void: return _combat._fire_tower(tower, target, eff)
func _damage(enemy: Dictionary, amount: float, tower, silent: bool = false, is_execute: bool = false, damage_type: String = "") -> void: return _combat._damage(enemy, amount, tower, silent, is_execute, damage_type)
func _add_damage_by_tower(t_type: String, amount: float) -> void: return _combat._add_damage_by_tower(t_type, amount)
func get_mvp_tower() -> Dictionary: return _combat.get_mvp_tower()
func _mvp_better(a: Dictionary, b: Dictionary) -> bool: return _combat._mvp_better(a, b)
func _is_enemy_alive(enemy: Dictionary) -> bool: return _combat._is_enemy_alive(enemy)
func _find_enemy(enemy: Dictionary) -> int: return _combat._find_enemy(enemy)
func _remove_enemy(enemy: Dictionary) -> void: return _combat._remove_enemy(enemy)
func _find_tower(tower: Dictionary) -> int: return _combat._find_tower(tower)
# 波次导演（scripts/core/wave_director.gd）
func _is_flying(kind: String) -> bool: return _wave._is_flying(kind)
func _boss_variant_of(e: Dictionary) -> Dictionary: return _wave._boss_variant_of(e)
func _handle_leak(e: Dictionary) -> bool: return _wave._handle_leak(e)
func _finish(won: bool) -> void: return _wave._finish(won)
func _log_current_wave() -> void: return _wave._log_current_wave()
func _update_enemy_movement(e: Dictionary, dt: float) -> bool: return _wave._update_enemy_movement(e, dt)
func _spawn_from_queue(kind: String) -> void: return _wave._spawn_from_queue(kind)
func _enemy_mutation(kind: String) -> String: return _wave._enemy_mutation(kind)
func _summon_children(parent: Dictionary, kind: String, count: int, hp_ratio: float = 1.0, speed_mult: float = 1.0) -> void: return _wave._summon_children(parent, kind, count, hp_ratio, speed_mult)
func call_next_wave() -> bool: return _wave.call_next_wave()
func get_wave_preview(wave_index: int) -> Dictionary: return _wave.get_wave_preview(wave_index)
func enemy_count_remaining() -> int: return _wave.enemy_count_remaining()
func has_boss_alive() -> bool: return _wave.has_boss_alive()
func get_primary_boss() -> Dictionary: return _wave.get_primary_boss()
func set_wave_auto_mode(m: String) -> void:
	if m != "auto" and m != "fast" and m != "manual":
		return
	wave_auto_mode = m
	auto_wave_brake = ""
	if state == "ready" and m == "fast" and wave >= 1:
		ready_timer = minf(ready_timer, 0.85)


func has_run_autosave() -> bool:
	return not _save.get_run_autosave_summary().is_empty()


func get_run_autosave_summary() -> Dictionary:
	return _save.get_run_autosave_summary()


func resume_autosave() -> bool:
	return _save.resume_run_autosave()


func clear_run_autosave() -> void:
	_save.clear_run_autosave()


func can_cast_skill(key: String) -> bool: return _skills.can_cast_skill(key)
func cast_skill(key: String) -> bool: return _skills.cast_skill(key)
func skill_state(key: String) -> Dictionary: return _skills.skill_state(key)
# 存档（scripts/core/save_store.gd）
func _load_highscores() -> void: return _save._load_highscores()
func _save_highscores() -> void: return _save._save_highscores()
func get_best(map_id: String, difficulty_key: String, mode_str: String) -> Dictionary: return _save.get_best(map_id, difficulty_key, mode_str)
