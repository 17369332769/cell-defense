extends RefCounted
## 细胞阵地 v3 —— 玩法核心（纯逻辑，不绘制任何东西）：迷宫塔防。
## 26×11 格网；入口→出口 8 邻域流场寻路；放塔/卖塔实时改变路线；飞行敌人直线飞向出口；
## 6 种防御塔（含 NK 扇形喷吐、树突细胞光环）与 2 级分支；护盾/冲刺/分裂/召唤/狂暴/灼烧；
## 3 档难度、普通/无尽模式、得分/星级/评级与本地最高分。
## 用法：const GameCoreScript := preload("res://scripts/game.gd")，然后 GameCoreScript.new()。

const Data := preload("res://scripts/data.gd")

signal sfx(sound_name: String)
signal event(kind: String, data: Dictionary)

const INF_DIST := 1e9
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


func _init() -> void:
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
	_rebuild_flow()
	_load_highscores()


# ── 菜单选择：地图 / 难度 / 模式 ────────────────────────
func select_map(index: int) -> void:
	if state != "menu":
		return
	if index < 0 or index >= Data.MAPS.size():
		return
	_apply_map_meta(index)
	zones.clear()
	_rebuild_flow()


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


# ── 开局 / 重开 / 回菜单 ────────────────────────────────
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
	score = 0
	rating_stars = 0
	rating_grade = ""
	result = {}
	_reset_runtime()
	_rebuild_flow()
	event.emit("restart", {})


func restart() -> void:
	start_game(-1)


func back_to_menu() -> void:
	_apply_map_meta(map_index)
	state = "menu"
	paused = false
	speed = 1.0
	gold = int(map.start_gold)
	health = Data.MAX_HEALTH
	wave = 0
	ready_timer = 0.0
	score = 0
	rating_stars = 0
	rating_grade = ""
	result = {}
	_reset_runtime()
	_rebuild_flow()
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
	# v12：重置布局版本与光环缓存
	layout_version += 1
	_aura_dirty = true
	_aura_cache_count = -1
	_aura_cache.clear()
	_aura_sig.clear()
	_aura_refs.clear()
	_aura_indices.clear()
	_tower_by_id.clear()


# ── 最高分存取 ──────────────────────────────────────────
func _load_highscores() -> void:
	highscores = {}
	if highscores_path == "":
		return
	if not FileAccess.file_exists(highscores_path):
		return
	var f: FileAccess = FileAccess.open(highscores_path, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return
	var parsed = json.data
	if not (parsed is Dictionary):
		return
	var clean: Dictionary = {}
	for k in parsed.keys():
		if not (k is String):
			continue
		var v = parsed[k]
		if not (v is Dictionary):
			continue
		var sc = v.get("score", 0)
		var wv = v.get("wave", 0)
		var st = v.get("stars", 0)
		if not ((sc is int or sc is float) and (wv is int or wv is float) and (st is int or st is float)):
			continue
		clean[k] = {"score": int(sc), "wave": int(wv), "stars": int(st)}
	highscores = clean


func _save_highscores() -> void:
	if highscores_path == "":
		return
	var f: FileAccess = FileAccess.open(highscores_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(highscores))
	f.close()


func get_best(map_id: String, difficulty_key: String, mode_str: String) -> Dictionary:
	var key: String = "%s|%s|%s" % [map_id, difficulty_key, mode_str]
	var entry = highscores.get(key, {}) if highscores is Dictionary else {}
	if not (entry is Dictionary):
		return {"score": 0, "wave": 0, "stars": 0}
	return {
		"score": int(entry.get("score", 0)),
		"wave": int(entry.get("wave", 0)),
		"stars": int(entry.get("stars", 0)),
	}


# ── 主循环 ──────────────────────────────────────────────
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
		ready_timer -= dt
		if ready_timer <= 0.0:
			call_next_wave()

	if state != "fighting":
		return

	# ① 刷怪
	if not spawn_queue.is_empty():
		spawn_timer -= dt
		if spawn_timer <= 0.0:
			var entry: Dictionary = spawn_queue.pop_front()
			_spawn_from_queue(str(entry.kind))
			spawn_timer = float(entry.delay)

	# ② 敌人移动与计时（含漏怪/失败）
	for e in enemies.duplicate():
		if bool(e.get("_dead", false)):
			continue
		if _update_enemy_movement(e, dt):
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
			if not zones.is_empty() and not _is_flying(e.kind):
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
				var kill_src = src if (src is Dictionary and _is_tower_present(src)) else null
				_damage(e, dps * Data.DOT_TICK, kill_src, true, false, src_type)

	# ④ 塔攻击（v12d：循环前统一校验一次光环缓存，避免 120 次重复扫光环塔）
	_ensure_aura_cache()
	for t in towers:
		t.cooldown = maxf(0.0, t.cooldown - dt)
		if str(Data.TOWERS[t.type].shape) == "aura":
			# 光环塔不攻击：冷却保持 0，朝向缓慢旋转
			t.cooldown = 0.0
			t.aim_angle = wrapf(t.aim_angle + dt * 0.8, -PI, PI)
			continue
		if t.cooldown > 0.0:
			continue
		var eff: Dictionary = _tower_effective_stats_unchecked(t)
		var attack_range: float = float(eff.range)
		var target: Dictionary = _find_target(t.pos, attack_range, t.type == "killer_t", str(t.get("target_mode", "first")))
		if target.is_empty():
			continue
		t.aim_angle = (target.pos - t.pos).angle()
		t.fire_flash = 0.12
		t.cooldown = float(eff.cooldown)
		_fire_tower(t, target, eff)

	# ⑤ 清波判定
	if state == "fighting" and spawn_queue.is_empty() and enemies.is_empty():
		var bonus: int = Data.WAVE_CLEAR_BASE_BONUS + wave * Data.WAVE_CLEAR_PER_WAVE
		gold += bonus
		stats.gold_earned += bonus
		score += Data.SCORE_PER_WAVE * wave
		zones.clear()
		_log_current_wave()
		event.emit("wave_clear", {"wave": wave, "bonus": bonus})
		sfx.emit("wave_clear")
		if mode == "normal" and wave >= Data.TOTAL_WAVES:
			state = "won"
			_finish(true)
			event.emit("won", {})
			sfx.emit("won")
		else:
			state = "ready"
			ready_timer = Data.AUTO_WAVE_DELAY


func _is_flying(kind: String) -> bool:
	if not Data.ENEMIES.has(kind):
		return false
	return bool(Data.ENEMIES[kind].get("flying", false))


## v14b：取敌人的 Boss 变体定义；普通敌人（boss_variant 为空）O(1) 跳过，缺失/未知 key 返回 {}。
func _boss_variant_of(e: Dictionary) -> Dictionary:
	var vkey: String = str(e.get("boss_variant", ""))
	if vkey == "":
		return {}
	return Data.boss_variant_def(vkey)


## 处理漏怪（地面/飞行共用）。返回 true 表示已判负（调用方应立即 return）。
func _handle_leak(e: Dictionary) -> bool:
	health = maxi(0, health - int(e.leak))
	stats.leaks += 1
	event.emit("leak", {"pos": e.pos, "kind": e.kind, "leak": e.leak})
	sfx.emit("leak")
	_remove_enemy(e)
	if health <= 0:
		health = 0
		state = "lost"
		_finish(false)
		event.emit("lost", {})
		sfx.emit("lost")
		return true
	return false


## 结算：计算星级/评级、更新最高分与 result。won 仅在普通模式通关时为 true。
func _finish(won: bool) -> void:
	_log_current_wave()
	var stars: int = 1
	var grade: String = "C"
	if mode == "normal":
		if won:
			if stats.leaks <= 3:
				stars = 3
			elif stats.leaks <= 8:
				stars = 2
			else:
				stars = 1
			if stars == 3 and stats.leaks == 0:
				grade = "S"
			elif stars == 3:
				grade = "A"
			elif stars == 2:
				grade = "B"
			else:
				grade = "C"
		else:
			stars = 1
			grade = "C"
	else:
		var endless_b: int = Data.TOTAL_WAVES + 2
		var endless_a: int = Data.TOTAL_WAVES + 6
		var endless_s: int = Data.TOTAL_WAVES + 10
		if wave >= endless_a:
			stars = 3
		elif wave >= endless_b:
			stars = 2
		else:
			stars = 1
		if wave >= endless_s:
			grade = "S"
		elif wave >= endless_a:
			grade = "A"
		elif wave >= endless_b:
			grade = "B"
		else:
			grade = "C"
	var key: String = "%s|%s|%s" % [str(map.id), str(difficulty.key), mode]
	var prev = highscores.get(key, {}) if highscores is Dictionary else {}
	var prev_score: int = 0
	var prev_wave: int = 0
	var prev_stars: int = 0
	if prev is Dictionary:
		prev_score = int(prev.get("score", 0))
		prev_wave = int(prev.get("wave", 0))
		prev_stars = int(prev.get("stars", 0))
	var score_refreshed: bool = score > prev_score
	var new_record: bool = score_refreshed or (mode == "endless" and wave > prev_wave)
	var best_score: int = prev_score
	var best_wave: int = prev_wave
	if new_record:
		best_score = maxi(score, prev_score)
		best_wave = maxi(wave, prev_wave)
		var stars_val: int = stars if score_refreshed else prev_stars
		highscores[key] = {"score": best_score, "wave": best_wave, "stars": stars_val}
		_save_highscores()
	rating_stars = stars
	rating_grade = grade
	var wl: Array = []
	if stats.has("wave_log") and stats["wave_log"] is Array:
		wl = (stats["wave_log"] as Array).duplicate(true)
	result = {
		"score": score,
		"stars": stars,
		"grade": grade,
		"new_record": new_record,
		"best_score": best_score,
		"best_wave": best_wave,
		"map_id": str(map.id),
		"map_name": str(map.name),
		"difficulty_key": str(difficulty.key),
		"difficulty_name": str(difficulty.name),
		"mode": mode,
		"won": won,
		"time": elapsed_time,
		"max_combo": int(stats.get("max_combo", 0)),
		"wave_log": wl,
		"damage_by_tower": (stats.get("damage_by_tower", {}) as Dictionary).duplicate(true),
		"mvp_tower": get_mvp_tower(),
	}


## 结束当前进行中的波并追加一条波次成绩（wave_log）；重复调用不重复追加。
func _log_current_wave() -> void:
	if not _wave_active:
		return
	_wave_active = false
	if not stats.has("wave_log") or not (stats["wave_log"] is Array):
		stats["wave_log"] = []
	var entry: Dictionary = {
		"wave": wave,
		"score": score - _wave_snap_score,
		"kills": int(stats.get("kills", 0)) - _wave_snap_kills,
		"leaks": int(stats.get("leaks", 0)) - _wave_snap_leaks,
		"mutation": _wave_snap_mutation,
	}
	(stats["wave_log"] as Array).append(entry)


## 单个敌人的移动（地面沿流场格心 / 飞行直线飞向出口）+ 冲刺/狂暴/漏怪。
## 返回 true 表示已判负（调用方应立即 return）。
func _update_enemy_movement(e: Dictionary, dt: float) -> bool:
	var def: Dictionary = Data.ENEMIES[e.kind]
	var mut_key: String = str(e.get("mutation", ""))
	var mdef: Dictionary = Data.mutation_def(mut_key) if mut_key != "" else {}
	var bv: Dictionary = _boss_variant_of(e)
	# 1. 冲刺计时
	if def.has("sprint"):
		var sdef: Dictionary = def.sprint
		e.sprint_timer = maxf(0.0, e.sprint_timer - dt)
		e.sprint_cd -= dt
		if e.sprint_timer <= 0.0 and e.sprint_cd <= 0.0:
			e.sprint_timer = float(sdef.duration)
			e.sprint_cd = float(sdef.cd)
	# 2. 狂暴（Boss 变体可覆写阈值与倍率）
	var enrage_threshold = bv.get("enrage_threshold", def.get("enrage_threshold", null))
	if enrage_threshold != null:
		var was: bool = e.enraged
		e.enraged = (e.hp / e.max_hp) <= float(enrage_threshold)
		if e.enraged and not was:
			event.emit("boss_skill", {"skill": "enrage", "pos": e.pos, "variant": str(e.get("boss_variant", ""))})
			sfx.emit("boss_skill")
	# 2b. 狂化变异：血量比例 ≤ 阈值后进入 frenzy
	if mdef.has("enrage_threshold"):
		e["frenzy"] = (float(e.hp) / float(e.max_hp)) <= float(mdef.enrage_threshold) if float(e.max_hp) > 0.0 else false
	else:
		e["frenzy"] = false
	# 3. 实际速度
	var sp: float = e.speed
	if e.slow_timer > 0.0:
		var slow_mult: float = float(mdef.get("slow_mult", 1.0))
		sp *= maxf(0.0, 1.0 - float(e.slow_factor) * slow_mult)
	if def.has("sprint") and e.sprint_timer > 0.0:
		sp *= float(def.sprint.mult)
	# Boss 狂暴与狂化变异可能同时触发：取较大倍率，不叠乘
	var enrage_mult: float = 1.0
	if e.enraged:
		var enrage_base: float = float(bv.get("enrage_mult", def.get("enrage_mult", 1.0)))
		enrage_mult = maxf(enrage_mult, enrage_base)
	if bool(e.get("frenzy", false)) and mdef.has("enrage_speed_mult"):
		enrage_mult = maxf(enrage_mult, float(mdef.enrage_speed_mult))
	sp *= enrage_mult
	# 4. 飞行：无视迷宫/障碍，直线飞向出口
	if _is_flying(e.kind):
		var exit_pos: Vector2 = Data.cell_center(map.exit)
		var to_exit: Vector2 = exit_pos - e.pos
		var dist_to_exit: float = to_exit.length()
		var fmove: float = sp * dt
		if dist_to_exit <= 0.000001 or dist_to_exit <= fmove:
			e.pos = exit_pos
			e.progress += dist_to_exit
			return _handle_leak(e)
		var fdir: Vector2 = to_exit / dist_to_exit
		e.pos += fdir * fmove
		e.progress += fmove
		e.remaining = e.pos.distance_to(exit_pos) / Data.GRID
		var pc: Vector2i = Data.pos_to_cell(e.pos)
		e.cell = Vector2i(clampi(pc.x, 0, Data.GRID_COLS - 1), clampi(pc.y, 0, Data.GRID_ROWS - 1))
		e.target_cell = e.cell
		return false
	# 5. 地面：沿格心推进
	var move: float = sp * dt
	if e.target_cell == e.cell or not _can_step(e.cell, e.target_cell):
		e.target_cell = _next_hop(e.cell)
	var hops: int = 0
	while move > 0.0 and hops < 4:
		hops += 1
		if e.target_cell == e.cell:
			break
		var target_pos: Vector2 = Data.cell_center(e.target_cell)
		var dist_to: float = e.pos.distance_to(target_pos)
		if dist_to <= move:
			e.progress += dist_to
			e.pos = target_pos
			e.cell = e.target_cell
			move -= dist_to
			if e.cell == map.exit:
				break
			e.remaining = _flow_dist(e.cell)
			e.target_cell = _next_hop(e.cell)
		else:
			e.pos = e.pos.move_toward(target_pos, move)
			e.progress += move
			move = 0.0
	# 6. 漏怪
	if e.cell == map.exit:
		return _handle_leak(e)
	return false


func _spawn_from_queue(kind: String) -> void:
	var def: Dictionary = Data.ENEMIES[kind]
	var mut: String = _enemy_mutation(kind)
	var mdef: Dictionary = Data.mutation_def(mut) if mut != "" else {}
	var hp: float = float(def.hp) * _wave_hp_scale
	var spd: float = float(def.speed) * (1.0 + Data.ENEMY_SPEED_PER_WAVE * float(wave - 1)) * float(mdef.get("speed_mult", 1.0))
	var reward: int = int(round(float(def.reward) * float(map.gold_mult) * float(difficulty.reward_mult)))
	var cell: Vector2i = map.entry
	var pos: Vector2 = Data.cell_center(cell)
	var shield: float = float(def.get("shield", 0.0))
	# v14b：Boss 变体倍率（仅首领；普通敌人 boss_variant 为空串）
	var boss_vkey: String = ""
	var bv: Dictionary = {}
	if bool(def.get("is_boss", false)):
		bv = Data.boss_variant_for_wave(wave)
		boss_vkey = str(bv.get("key", ""))
		hp *= float(bv.get("hp_mult", 1.0))
		spd *= float(bv.get("speed_mult", 1.0))
		shield *= float(bv.get("shield_mult", 1.0))
	if wave > Data.TOTAL_WAVES and shield > 0.0:
		shield *= pow(Data.ENDLESS_SHIELD_GROWTH, float(wave - Data.TOTAL_WAVES))
	var flying: bool = _is_flying(kind)
	var target_cell: Vector2i = cell if flying else _next_hop(cell)
	var remaining: float = pos.distance_to(Data.cell_center(map.exit)) / Data.GRID if flying else _flow_dist(cell)
	var id: int = _next_id
	_next_id += 1
	var e: Dictionary = {
		"id": id,
		"kind": kind,
		"pos": pos,
		"hp": hp,
		"max_hp": hp,
		"speed": spd,
		"radius": float(def.radius),
		"cell": cell,
		"target_cell": target_cell,
		"progress": 0.0,
		"remaining": remaining,
		"slow_timer": 0.0,
		"slow_factor": 0.0,
		"flash": 0.0,
		"leak": int(def.leak),
		"reward": reward,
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
		"mutation": mut,
		"frenzy": false,
		"regen_pause": 0.0,
		"boss_variant": boss_vkey,
		"shield_pulsed": false,
		"_dead": false,
	}
	enemies.append(e)
	if def.is_boss:
		event.emit("boss_spawn", {"pos": pos, "id": id, "variant": boss_vkey, "name": str(bv.get("name", def.name))})
		sfx.emit("boss")


## 该种敌人在当前波是否带变异（变异为空或 applies_to 不含该 kind 时为空串）。
func _enemy_mutation(kind: String) -> String:
	if wave_mutation == "":
		return ""
	if not Data.mutation_applies(wave_mutation, kind):
		return ""
	return wave_mutation


## 在 parent 位置/格/进度上生成 count 个 kind 敌人（Boss 召唤 / 分裂）。
func _summon_children(parent: Dictionary, kind: String, count: int, hp_ratio: float = 1.0, speed_mult: float = 1.0) -> void:
	var child_def: Dictionary = Data.ENEMIES[kind]
	var child_mut: String = _enemy_mutation(kind)
	var child_mdef: Dictionary = Data.mutation_def(child_mut) if child_mut != "" else {}
	var child_flying: bool = _is_flying(kind)
	var child_hp: float = float(child_def.hp) * _wave_hp_scale * hp_ratio
	var child_speed: float = float(child_def.speed) * (1.0 + Data.ENEMY_SPEED_PER_WAVE * float(wave - 1)) * float(child_mdef.get("speed_mult", 1.0)) * speed_mult
	var child_reward: int = int(round(float(child_def.reward) * float(map.gold_mult) * float(difficulty.reward_mult)))
	var child_shield: float = float(child_def.get("shield", 0.0))
	if wave > Data.TOTAL_WAVES and child_shield > 0.0:
		child_shield *= pow(Data.ENDLESS_SHIELD_GROWTH, float(wave - Data.TOTAL_WAVES))
	var child_sprint_cd: float = float(child_def.sprint.cd) if child_def.has("sprint") else 0.0
	var step: float = TAU / float(maxi(1, count))
	var parent_cell: Vector2i = parent.cell
	var parent_target: Vector2i = parent.target_cell
	if not child_flying:
		if parent_target == parent_cell or not _is_walkable_cell(parent_target):
			parent_target = _next_hop(parent_cell)
	var parent_remaining: float = _flow_dist(parent_cell)
	var exit_pos: Vector2 = Data.cell_center(map.exit)
	for i in range(count):
		var id: int = _next_id
		_next_id += 1
		var ang: float = step * float(i) + 0.35
		var offset: Vector2 = Vector2(cos(ang), sin(ang)) * 16.0
		var cpos: Vector2 = parent.pos + offset
		var child: Dictionary = {
			"id": id,
			"kind": kind,
			"pos": cpos,
			"hp": child_hp,
			"max_hp": child_hp,
			"speed": child_speed,
			"radius": float(child_def.radius),
			"cell": parent_cell,
			"target_cell": parent_cell if child_flying else parent_target,
			"progress": parent.progress,
			"remaining": cpos.distance_to(exit_pos) / Data.GRID if child_flying else parent_remaining,
			"slow_timer": 0.0,
			"slow_factor": 0.0,
			"flash": 0.0,
			"leak": int(child_def.leak),
			"reward": child_reward,
			"age": 0.0,
			"shield": child_shield,
			"shield_max": child_shield,
			"sprint_timer": 0.0,
			"sprint_cd": child_sprint_cd,
			"poison_timer": 0.0,
			"poison_dps": 0.0,
			"burn_timer": 0.0,
			"burn_dps": 0.0,
			"vulnerable_timer": 0.0,
			"vulnerable_bonus": 0.0,
			"enraged": false,
			"summoned": 0,
			"mutation": child_mut,
			"frenzy": false,
			"regen_pause": 0.0,
			"boss_variant": "",
			"shield_pulsed": false,
			"_dead": false,
		}
		enemies.append(child)


# ── 波次 ────────────────────────────────────────────────
func call_next_wave() -> bool:
	if state != "ready":
		return false
	if ready_timer > 0.05:
		var bonus: int = Data.EARLY_CALL_BASE + int(ceil(ready_timer)) * Data.EARLY_CALL_PER_SEC
		gold += bonus
		stats.gold_earned += bonus
		event.emit("early_bonus", {"amount": bonus})
	wave += 1
	var wave_def: Dictionary = Data.wave_def(wave)
	wave_mutation = str(wave_def.get("mutation", ""))
	var minfo = wave_def.get("mutation_info", {})
	wave_mutation_info = minfo if (minfo is Dictionary) else {}
	_wave_hp_scale = float(wave_def.hp_scale) * float(map.hp_mult) * float(difficulty.hp_mult)
	_wave_snap_score = score
	_wave_snap_kills = int(stats.get("kills", 0))
	_wave_snap_leaks = int(stats.get("leaks", 0))
	_wave_snap_mutation = wave_mutation
	_wave_active = true
	for group in wave_def.groups:
		var count: int = int(group.count)
		for i in range(count):
			var delay: float = float(group.interval)
			if i == count - 1:
				delay += float(group.gap)
			spawn_queue.append({"kind": group.kind, "delay": delay})
	spawn_timer = 0.0
	ready_timer = 0.0
	state = "fighting"
	event.emit("wave_start", {"wave": wave, "mutation": wave_mutation})
	sfx.emit("wave_start")
	if wave_mutation != "":
		sfx.emit(Data.MUTATION_SFX)
	return true


func get_wave_preview(wave_index: int) -> Dictionary:
	if wave_index < 0:
		return {}
	return Data.wave_def(wave_index + 1)


func enemy_count_remaining() -> int:
	return enemies.size() + spawn_queue.size()


func emit_sfx(sound_name: String) -> void:
	sfx.emit(sound_name)


# ── 流场寻路 ────────────────────────────────────────────
func _compute_flow(extra_idx: int = -1) -> PackedFloat32Array:
	return _compute_flow_with_walls(_wall, extra_idx)


## 用给定墙表算从各格到出口的最短距离（8 邻域 + 对角不切墙角，正交 1 / 对角 DIAG_COST）。
func _compute_flow_with_walls(walls: PackedByteArray, extra_idx: int = -1) -> PackedFloat32Array:
	var cols: int = Data.GRID_COLS
	var rows: int = Data.GRID_ROWS
	var n: int = cols * rows
	var dist := PackedFloat32Array()
	dist.resize(n)
	dist.fill(INF_DIST)
	var exit_cell: Vector2i = map.exit
	var exit_idx: int = exit_cell.y * cols + exit_cell.x
	if exit_idx == extra_idx:
		return dist
	dist[exit_idx] = 0.0
	var heap: Array = [Vector2(0.0, float(exit_idx))]
	var diag_step: float = float(Data.DIAG_COST)
	while not heap.is_empty():
		var top: Vector2 = _heap_pop(heap)
		var d: float = top.x
		var idx: int = int(top.y)
		if d > dist[idx]:
			continue
		var c: int = idx % cols
		var r: int = int(float(idx) / float(cols))
		for i in range(8):
			var dir: Vector2i = NEIGHBORS[i]
			var nc: int = c + dir.x
			var nr: int = r + dir.y
			if nc < 0 or nc >= cols or nr < 0 or nr >= rows:
				continue
			var nidx: int = nr * cols + nc
			if walls[nidx] != 0 or nidx == extra_idx:
				continue
			var step: float = 1.0
			if i >= 4:
				# 对角：相邻两个正交格都必须可走，禁止切墙角
				var i1: int = r * cols + nc
				var i2: int = nr * cols + c
				if walls[i1] != 0 or i1 == extra_idx or walls[i2] != 0 or i2 == extra_idx:
					continue
				step = diag_step
			var nd: float = d + step
			if nd < dist[nidx]:
				dist[nidx] = nd
				_heap_push(heap, Vector2(nd, float(nidx)))
	return dist


func _heap_push(heap: Array, item: Vector2) -> void:
	heap.append(item)
	var i: int = heap.size() - 1
	while i > 0:
		var p: int = (i - 1) >> 1
		if heap[p].x <= item.x:
			break
		heap[i] = heap[p]
		i = p
	heap[i] = item


func _heap_pop(heap: Array) -> Vector2:
	var top: Vector2 = heap[0]
	var last: Vector2 = heap.pop_back()
	if heap.is_empty():
		return top
	var n: int = heap.size()
	var i: int = 0
	while true:
		var l: int = i * 2 + 1
		if l >= n:
			break
		var r: int = l + 1
		var s: int = l
		if r < n and heap[r].x < heap[l].x:
			s = r
		if heap[s].x >= last.x:
			break
		heap[i] = heap[s]
		i = s
	heap[i] = last
	return top


func _flow_dist(cell: Vector2i) -> float:
	if not Data.cell_in_bounds(cell):
		return INF_DIST
	return _flow[cell.y * Data.GRID_COLS + cell.x]


func _is_walkable_cell(cell: Vector2i) -> bool:
	if not Data.cell_in_bounds(cell):
		return false
	return _wall[cell.y * Data.GRID_COLS + cell.x] == 0


## 相邻格之间能否直接走（含对角不切墙角规则）。
func _can_step(from_cell: Vector2i, to_cell: Vector2i) -> bool:
	var dx: int = to_cell.x - from_cell.x
	var dy: int = to_cell.y - from_cell.y
	if absi(dx) > 1 or absi(dy) > 1 or (dx == 0 and dy == 0):
		return false
	if not _is_walkable_cell(to_cell):
		return false
	if dx != 0 and dy != 0:
		if not _is_walkable_cell(Vector2i(from_cell.x + dx, from_cell.y)) or not _is_walkable_cell(Vector2i(from_cell.x, from_cell.y + dy)):
			return false
	return true


func _next_hop(cell: Vector2i) -> Vector2i:
	return _next_hop_with(cell, _wall, _flow)


func _next_hop_with(cell: Vector2i, walls: PackedByteArray, flow: PackedFloat32Array) -> Vector2i:
	if not Data.cell_in_bounds(cell):
		return cell
	var cols: int = Data.GRID_COLS
	var rows: int = Data.GRID_ROWS
	var c: int = cell.x
	var r: int = cell.y
	var best: Vector2i = cell
	var best_cost: float = INF_DIST
	var best_flow: float = INF_DIST
	for i in range(8):
		var dir: Vector2i = NEIGHBORS[i]
		var nc: int = c + dir.x
		var nr: int = r + dir.y
		if nc < 0 or nc >= cols or nr < 0 or nr >= rows:
			continue
		var nidx: int = nr * cols + nc
		if walls[nidx] != 0:
			continue
		if i >= 4:
			if walls[r * cols + nc] != 0 or walls[nr * cols + c] != 0:
				continue
		var f: float = flow[nidx]
		if f >= INF_DIST:
			continue
		var step: float = float(Data.DIAG_COST) if i >= 4 else 1.0
		var cost: float = step + f
		# 只在最短路边上选下一跳；同代价时取流场距离最小者（优先对角推进）
		if cost < best_cost - 0.001 or (absf(cost - best_cost) <= 0.001 and f < best_flow):
			best_cost = cost
			best_flow = f
			best = Vector2i(nc, nr)
	return best


func _trace_route_with(walls: PackedByteArray, flow: PackedFloat32Array) -> Array:
	var start_cell: Vector2i = map.entry
	var goal_cell: Vector2i = map.exit
	if not Data.cell_in_bounds(start_cell) or not Data.cell_in_bounds(goal_cell):
		return []
	if flow[start_cell.y * Data.GRID_COLS + start_cell.x] >= INF_DIST:
		return []
	var out: Array = []
	var cell: Vector2i = start_cell
	out.append(cell)
	var guard: int = 0
	while cell != goal_cell and guard < 400:
		guard += 1
		var nxt: Vector2i = _next_hop_with(cell, walls, flow)
		if nxt == cell:
			return []
		out.append(nxt)
		cell = nxt
	if cell != goal_cell:
		return []
	return out


func _rebuild_flow() -> void:
	layout_version += 1
	_aura_dirty = true
	var cols: int = Data.GRID_COLS
	_wall = _base_wall.duplicate()
	_tower_cells.clear()
	for t in towers:
		var tc: Vector2i = t.cell
		_tower_cells.append(tc)
		_wall[tc.y * cols + tc.x] = 1
	var en: Vector2i = map.entry
	var ex: Vector2i = map.exit
	_wall[en.y * cols + en.x] = 0
	_wall[ex.y * cols + ex.x] = 0
	_flow = _compute_flow(-1)
	_rebuild_route()
	_compute_route_metrics()
	for e in enemies:
		if _is_flying(e.kind):
			continue  # 飞行敌人不走流场
		var ecell: Vector2i = e.cell
		e.remaining = _flow_dist(ecell)
		if e.target_cell == ecell or not _can_step(ecell, e.target_cell) or _flow_dist(e.target_cell) >= INF_DIST:
			e.target_cell = _next_hop(ecell)


func _rebuild_route() -> void:
	route = _trace_route_with(_wall, _flow)


## 当前迷宫路线的可见化指标：沿 route 相邻格心累计长度（格）、直线基准、绕行系数与金币加成。
func _compute_route_metrics() -> void:
	route_length = 0.0
	for i in range(1, route.size()):
		var a: Vector2i = route[i - 1]
		var b: Vector2i = route[i]
		if a.x != b.x and a.y != b.y:
			route_length += float(Data.DIAG_COST)
		else:
			route_length += 1.0
	route_base = Vector2(map.exit - map.entry).length()
	if route.is_empty() or route_base <= 0.0:
		route_ratio = 1.0
	else:
		route_ratio = route_length / route_base
	route_gold_bonus = Data.route_gold_bonus_for_ratio(route_ratio)


## 预览：假设在 cell 放塔（remove=false）或拆掉已有塔（remove=true）后的路线指标。
## 返回 {valid, length, ratio, bonus, delta_length, delta_bonus}；无效/不可达时 valid=false 且数值为 0。
func preview_route_stats(cell: Vector2i, remove: bool = false) -> Dictionary:
	var zero: Dictionary = {
		"valid": false,
		"length": 0.0,
		"ratio": 0.0,
		"bonus": 0.0,
		"delta_length": 0.0,
		"delta_bonus": 0.0,
	}
	if not Data.cell_in_bounds(cell):
		return zero
	var cols: int = Data.GRID_COLS
	var idx: int = cell.y * cols + cell.x
	var walls: PackedByteArray = _wall.duplicate()
	if remove:
		var found: bool = false
		for t in towers:
			if t.cell == cell:
				found = true
				break
		if not found:
			return zero
		walls[idx] = 0
	else:
		if cell == map.entry or cell == map.exit or walls[idx] != 0:
			return zero
		walls[idx] = 1
	var flow: PackedFloat32Array = _compute_flow_with_walls(walls, -1)
	var entry_cell: Vector2i = map.entry
	var d: float = flow[entry_cell.y * cols + entry_cell.x]
	if d >= INF_DIST:
		return zero
	var ratio: float = d / route_base if route_base > 0.0 else 1.0
	var bonus: float = Data.route_gold_bonus_for_ratio(ratio)
	return {
		"valid": true,
		"length": d,
		"ratio": ratio,
		"bonus": bonus,
		"delta_length": d - route_length,
		"delta_bonus": bonus - route_gold_bonus,
	}


## 预览：假设在 cell 放塔（remove=false）或拆塔（remove=true）后的完整路线格序列。
## 与 _rebuild_flow/_rebuild_route 共用同一套流场与 _next_hop_with 步进规则，保证预览虚线与真实放塔路线 100% 一致。
func preview_route_path(cell: Vector2i, remove: bool = false) -> Array:
	if not Data.cell_in_bounds(cell):
		return []
	var cols: int = Data.GRID_COLS
	var idx: int = cell.y * cols + cell.x
	var walls: PackedByteArray = _wall.duplicate()
	if remove:
		var found: bool = false
		for t in towers:
			if t.cell == cell:
				found = true
				break
		if not found:
			return []
		walls[idx] = 0
	else:
		if cell == map.entry or cell == map.exit or walls[idx] != 0:
			return []
		walls[idx] = 1
	var flow: PackedFloat32Array = _compute_flow_with_walls(walls, -1)
	return _trace_route_with(walls, flow)


# ── 放置与合法性 ────────────────────────────────────────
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
		if _is_flying(e.kind):
			continue  # 飞行敌人不阻挡放塔
		if e.cell == cell or e.target_cell == cell:
			return "enemy"
	var extra_idx: int = cell.y * Data.GRID_COLS + cell.x
	if not _can_reach_with_extra(extra_idx):
		return "path"
	if gold < int(Data.TOWERS[type_key].cost):
		return "gold"
	return ""


## 假设 extra_idx 再被堵上后，入口与所有存活地面敌人所在格是否仍能连通到出口。
## 只需连通性，用与流场相同通行规则（8 邻域 + 对角不切墙角）的 BFS，比整张 Dijkstra 更快。
func _can_reach_with_extra(extra_idx: int) -> bool:
	var cols: int = Data.GRID_COLS
	var rows: int = Data.GRID_ROWS
	var walls: PackedByteArray = _wall
	var exit_cell: Vector2i = map.exit
	var exit_idx: int = exit_cell.y * cols + exit_cell.x
	if exit_idx == extra_idx:
		return false
	var targets: Dictionary = {}
	var entry_cell: Vector2i = map.entry
	targets[entry_cell.y * cols + entry_cell.x] = true
	for e in enemies:
		if _is_flying(e.kind):
			continue  # 飞行敌人不受迷宫影响
		var ec: Vector2i = e.cell
		if Data.cell_in_bounds(ec):
			targets[ec.y * cols + ec.x] = true
	var remaining: int = targets.size()
	if targets.has(exit_idx):
		remaining -= 1
		if remaining == 0:
			return true
	var visited := PackedByteArray()
	visited.resize(cols * rows)
	visited.fill(0)
	visited[exit_idx] = 1
	var queue := PackedInt32Array()
	queue.append(exit_idx)
	var head: int = 0
	while head < queue.size():
		var idx: int = queue[head]
		head += 1
		var c: int = idx % cols
		var r: int = int(float(idx) / float(cols))
		for i in range(8):
			var dir: Vector2i = NEIGHBORS[i]
			var nc: int = c + dir.x
			var nr: int = r + dir.y
			if nc < 0 or nc >= cols or nr < 0 or nr >= rows:
				continue
			var nidx: int = nr * cols + nc
			if visited[nidx] != 0 or walls[nidx] != 0 or nidx == extra_idx:
				continue
			if i >= 4:
				var i1: int = r * cols + nc
				var i2: int = nr * cols + c
				if walls[i1] != 0 or i1 == extra_idx or walls[i2] != 0 or i2 == extra_idx:
					continue
			visited[nidx] = 1
			if targets.has(nidx):
				remaining -= 1
				if remaining == 0:
					return true
			queue.append(nidx)
	return false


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
	}
	towers.append(tower)
	_tower_by_id[id] = tower
	layout_version += 1
	_aura_dirty = true
	gold -= int(def.cost)
	stats.towers_built += 1
	_rebuild_flow()
	event.emit("place", {"pos": center, "type": type_key})
	sfx.emit("place")
	return true


## 设置单塔索敌优先级（光环塔不可设置）。成功返回 true。
func set_tower_target_mode(tower: Dictionary, mode_key: String) -> bool:
	if tower.is_empty() or _find_tower(tower) < 0:
		return false
	var type_key: String = str(tower.get("type", ""))
	if not Data.TOWERS.has(type_key) or str(Data.TOWERS[type_key].shape) == "aura":
		return false
	if not Data.TARGET_PRIORITIES.has(mode_key):
		return false
	tower["target_mode"] = mode_key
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
	if tower.is_empty() or _find_tower(tower) < 0:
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
	if tower.is_empty() or _find_tower(tower) < 0:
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
		layout_version += 1
		_aura_dirty = true
		event.emit("upgrade", {"pos": tower.pos, "type": type_key, "level": 3, "branch": br})
		sfx.emit("upgrade")
		return true
	return false


func tower_sell_value(tower: Dictionary) -> int:
	if tower.is_empty() or not tower.has("spent"):
		return 0
	return int(round(float(tower.spent) * Data.SELL_REFUND_RATIO))


func sell_tower(tower: Dictionary) -> bool:
	if tower.is_empty():
		return false
	var idx: int = _find_tower(tower)
	if idx < 0:
		return false
	var refund: int = tower_sell_value(tower)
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
	_rebuild_flow()
	event.emit("sell", {"pos": tower.pos, "type": tower.type, "refund": refund})
	sfx.emit("sell")
	return true


## 累加某塔种造成的实际扣血伤害（本局累计，卖塔不回扣）。
func _add_damage_by_tower(t_type: String, amount: float) -> void:
	if not stats.has("damage_by_tower") or not (stats["damage_by_tower"] is Dictionary):
		stats["damage_by_tower"] = {}
	var dbt: Dictionary = stats["damage_by_tower"]
	dbt[t_type] = float(dbt.get(t_type, 0.0)) + amount


## 本局 MVP 塔：当前在场塔与已售塔中伤害最高者（平手比 kills 高、再比 id 小）。
## 零有效伤害时返回空字典。
func get_mvp_tower() -> Dictionary:
	var best: Dictionary = {}
	for t in towers:
		var rec: Dictionary = {
			"id": int(t.get("id", 0)),
			"type": str(t.get("type", "")),
			"branch": str(t.get("branch", "")),
			"level": int(t.get("level", 1)),
			"damage": float(t.get("damage_dealt", 0.0)),
			"kills": int(t.get("kills", 0)),
		}
		if float(rec.damage) > 0.0 and (best.is_empty() or _mvp_better(rec, best)):
			best = rec
	for sr in _sold_tower_records:
		if not (sr is Dictionary):
			continue
		var rec2: Dictionary = {
			"id": int(sr.get("id", 0)),
			"type": str(sr.get("type", "")),
			"branch": str(sr.get("branch", "")),
			"level": int(sr.get("level", 1)),
			"damage": float(sr.get("damage", 0.0)),
			"kills": int(sr.get("kills", 0)),
		}
		if float(rec2.damage) > 0.0 and (best.is_empty() or _mvp_better(rec2, best)):
			best = rec2
	return best


func _mvp_better(a: Dictionary, b: Dictionary) -> bool:
	var da: float = float(a.get("damage", 0.0))
	var db: float = float(b.get("damage", 0.0))
	if da != db:
		return da > db
	var ka: int = int(a.get("kills", 0))
	var kb: int = int(b.get("kills", 0))
	if ka != kb:
		return ka > kb
	return int(a.get("id", 0)) < int(b.get("id", 0))


## 场上是否有存活 Boss（供 Boss 音乐/表现联动）。
func has_boss_alive() -> bool:
	for e in enemies:
		if str(e.get("kind", "")) == "boss" and float(e.get("hp", 0.0)) > 0.0:
			return true
	return false


# ── 光环与有效数值 ──────────────────────────────────────
## 收集对 tower 生效的光环倍率（多光环不叠乘：伤害/射程取最大，冷却取最小）。
func _aura_mult_for(tower: Dictionary) -> Dictionary:
	var dmg_mult: float = 1.0
	var rng_mult: float = 1.0
	var cd_mult: float = 1.0
	var tpos: Vector2 = tower.pos
	for ot in towers:
		if is_same(ot, tower):
			continue
		if str(Data.TOWERS[ot.type].shape) != "aura":
			continue
		var cfg_a: Dictionary = Data.tower_config(ot.type, int(ot.level), str(ot.branch))
		var ar: float = float(cfg_a.range)
		if tpos.distance_squared_to(ot.pos) <= ar * ar:
			dmg_mult = maxf(dmg_mult, float(cfg_a.get("damage_mult", 1.0)))
			rng_mult = maxf(rng_mult, float(cfg_a.get("range_mult", 1.0)))
			cd_mult = minf(cd_mult, float(cfg_a.get("cd_mult", 1.0)))
	return {"damage_mult": dmg_mult, "range_mult": rng_mult, "cd_mult": cd_mult}


## 塔字典是否仍在场（优先 O(1) 按 id 查引用，异常兜底线性查找）。
func _is_tower_present(tower) -> bool:
	if not (tower is Dictionary) or tower.is_empty():
		return false
	var tid: int = int(tower.get("id", -1))
	if tid >= 0 and _tower_by_id.has(tid):
		return is_same(_tower_by_id[tid], tower)
	return _find_tower(tower) >= 0


## v12：确保光环有效属性缓存与当前塔布局一致（脏标记 / 数量 / 光环签名三项校验）。
func _ensure_aura_cache() -> void:
	if _aura_dirty or towers.size() != _aura_cache_count or _aura_refs.size() != _aura_sig.size():
		_rebuild_aura_cache()
		return
	# 快速命中路径：只校验缓存的极少数光环塔（位置/等级/分支/基础字段被外部篡改则失效）
	for i in range(_aura_refs.size()):
		var idx: int = int(_aura_indices[i])
		if idx < 0 or idx >= towers.size() or not is_same(towers[idx], _aura_refs[i]):
			_rebuild_aura_cache()
			return
		var ot: Dictionary = _aura_refs[i]
		var s: Array = _aura_sig[i]
		if str(ot.get("type", "")) != str(s[0]) or ot.get("pos", Vector2.ZERO) != s[1] or int(ot.get("level", 0)) != int(s[2]) or str(ot.get("branch", "")) != str(s[3]) or float(ot.get("damage", 0.0)) != float(s[4]) or float(ot.get("cooldown_max", 0.0)) != float(s[5]) or float(ot.get("range", 0.0)) != float(s[6]):
			_rebuild_aura_cache()
			return


func _rebuild_aura_cache() -> void:
	_aura_refs.clear()
	_aura_indices.clear()
	_aura_sig.clear()
	_aura_cache.clear()
	var auras: Array = []
	for i in range(towers.size()):
		var ot = towers[i]
		if not (ot is Dictionary):
			continue
		var otype: String = str(ot.get("type", ""))
		if not Data.TOWERS.has(otype) or str(Data.TOWERS[otype].shape) != "aura":
			continue
		var cfg_a: Dictionary = Data.tower_config(otype, int(ot.get("level", 1)), str(ot.get("branch", "")))
		var ar: float = float(cfg_a.range)
		auras.append({
			"ref": ot,
			"pos": ot.get("pos", Vector2.ZERO),
			"range_sq": ar * ar,
			"dmg": float(cfg_a.get("damage_mult", 1.0)),
			"rng": float(cfg_a.get("range_mult", 1.0)),
			"cd": float(cfg_a.get("cd_mult", 1.0)),
		})
		_aura_refs.append(ot)
		_aura_indices.append(i)
		_aura_sig.append([
			otype,
			ot.get("pos", Vector2.ZERO),
			int(ot.get("level", 1)),
			str(ot.get("branch", "")),
			float(ot.get("damage", 0.0)),
			float(ot.get("cooldown_max", 0.0)),
			float(ot.get("range", 0.0)),
		])
	for i in range(towers.size()):
		var t = towers[i]
		if t is Dictionary:
			_cache_effective_for(t, auras)
	_aura_cache_count = towers.size()
	_aura_dirty = false


## 计算单塔有效属性并写入缓存条目（只遍历光环塔列表，O(T × A)）。
func _cache_effective_for(t: Dictionary, auras: Array) -> void:
	var ttype: String = str(t.get("type", ""))
	var base_dmg: float = float(t.get("damage", 0.0))
	var base_cd: float = float(t.get("cooldown_max", 0.0))
	var base_rng: float = float(t.get("range", 0.0))
	var pos: Vector2 = t.get("pos", Vector2.ZERO)
	var is_aura: bool = Data.TOWERS.has(ttype) and str(Data.TOWERS[ttype].shape) == "aura"
	var dmg_mult: float = 1.0
	var rng_mult: float = 1.0
	var cd_mult: float = 1.0
	if not is_aura:
		for a in auras:
			if is_same(a.ref, t):
				continue
			if pos.distance_squared_to(a.pos) <= float(a.range_sq):
				if float(a.dmg) > dmg_mult:
					dmg_mult = float(a.dmg)
				if float(a.rng) > rng_mult:
					rng_mult = float(a.rng)
				if float(a.cd) < cd_mult:
					cd_mult = float(a.cd)
	var tid: int = int(t.get("id", -1))
	if tid < 0:
		return
	var eff_stats: Dictionary = {
		"damage": base_dmg * dmg_mult,
		"cooldown": base_cd * cd_mult,
		"range": base_rng * rng_mult,
		"buffed": dmg_mult != 1.0 or rng_mult != 1.0 or cd_mult != 1.0,
	}
	_aura_cache[tid] = {
		"damage": eff_stats["damage"],
		"cooldown": eff_stats["cooldown"],
		"range": eff_stats["range"],
		"buffed": eff_stats["buffed"],
		"stats": eff_stats,
		"ref": t,
		"base_dmg": base_dmg,
		"base_cd": base_cd,
		"base_rng": base_rng,
		"pos": pos,
		"type_key": ttype,
	}


func _tower_matches_cache(tower: Dictionary, c: Dictionary) -> bool:
	if float(tower.get("damage", 0.0)) != float(c.base_dmg):
		return false
	if float(tower.get("cooldown_max", 0.0)) != float(c.base_cd):
		return false
	if float(tower.get("range", 0.0)) != float(c.base_rng):
		return false
	if tower.get("pos", Vector2.ZERO) != c.pos:
		return false
	if str(tower.get("type", "")) != str(c.type_key):
		return false
	return true


## v12d：批量查询前调用一次，确保光环缓存最新。
func ensure_aura_cache() -> void:
	_ensure_aura_cache()


## v12d：假设调用方已在本帧调用过 ensure_aura_cache()，跳过重复光环扫描；字段被外部篡改时仍安全回退。
func _tower_effective_stats_unchecked(tower: Dictionary) -> Dictionary:
	var tid: int = int(tower.get("id", -1))
	if tid >= 0 and _aura_cache.has(tid):
		var c: Dictionary = _aura_cache[tid]
		if is_same(c.ref, tower) and _tower_matches_cache(tower, c):
			return c.stats
	return tower_effective_stats(tower)


## 供渲染器只读批量读取（同帧先调用 ensure_aura_cache() 一次，消除 O(T×A) 校验开销）。
func tower_effective_stats_cached(tower: Dictionary) -> Dictionary:
	return _tower_effective_stats_unchecked(tower)


func tower_effective_stats(tower: Dictionary) -> Dictionary:
	if tower.is_empty():
		return {
			"damage": float(tower.get("damage", 0.0)),
			"cooldown": float(tower.get("cooldown_max", 0.0)),
			"range": float(tower.get("range", 0.0)),
			"buffed": false,
		}
	var rebuilt: bool = false
	while true:
		_ensure_aura_cache()
		var tid: int = int(tower.get("id", -1))
		if tid >= 0 and _aura_cache.has(tid):
			var c: Dictionary = _aura_cache[tid]
			if is_same(c.ref, tower) and _tower_matches_cache(tower, c):
				return {
					"damage": float(c.damage),
					"cooldown": float(c.cooldown),
					"range": float(c.range),
					"buffed": bool(c.buffed),
				}
		if rebuilt:
			break
		# 缓存未命中或字段被外部改动：只在塔确实仍在场时重建一次缓存；副本/外部字典直接退回原始值
		if _find_tower(tower) < 0:
			break
		_aura_dirty = true
		rebuilt = true
	return {
		"damage": float(tower.get("damage", 0.0)),
		"cooldown": float(tower.get("cooldown_max", 0.0)),
		"range": float(tower.get("range", 0.0)),
		"buffed": false,
	}


# ── 塔攻击 ──────────────────────────────────────────────
func _find_target(pos: Vector2, attack_range: float, prefer_boss: bool, target_mode: String = "first") -> Dictionary:
	var range_sq: float = attack_range * attack_range
	var px: float = pos.x
	var py: float = pos.y
	if target_mode == "first" or not Data.TARGET_PRIORITIES.has(target_mode):
		var best: Dictionary = {}
		var best_remaining: float = INF
		var best_progress: float = -INF
		var best_boss: Dictionary = {}
		var best_boss_remaining: float = INF
		var best_boss_progress: float = -INF
		for e in enemies:
			var ep: Vector2 = e.pos
			var dx: float = ep.x - px
			var dy: float = ep.y - py
			if dx * dx + dy * dy > range_sq:
				continue
			var erem: float = e.remaining
			var eprog: float = e.progress
			if erem < best_remaining or (erem == best_remaining and eprog > best_progress):
				best = e
				best_remaining = erem
				best_progress = eprog
			if prefer_boss and Data.ENEMIES[e.kind].is_boss:
				if erem < best_boss_remaining or (erem == best_boss_remaining and eprog > best_boss_progress):
					best_boss = e
					best_boss_remaining = erem
					best_boss_progress = eprog
		if not best_boss.is_empty():
			return best_boss
		return best
	# 非 "first" 模式：直接单次遍历（不再白跑一遍 first 循环）
	var picked: Dictionary = {}
	for e in enemies:
		var ep: Vector2 = e.pos
		var dx: float = ep.x - px
		var dy: float = ep.y - py
		if dx * dx + dy * dy > range_sq:
			continue
		if picked.is_empty():
			picked = e
			continue
		var better: bool = false
		match target_mode:
			"strong":
				var v_e: float = float(e.hp) + float(e.shield)
				var v_p: float = float(picked.hp) + float(picked.shield)
				if v_e > v_p:
					better = true
				elif v_e == v_p:
					better = _target_earlier(e, picked)
			"weak":
				var r_e: float = float(e.hp) / maxf(float(e.max_hp), 0.001)
				var r_p: float = float(picked.hp) / maxf(float(picked.max_hp), 0.001)
				if r_e < r_p:
					better = true
				elif r_e == r_p:
					better = _target_earlier(e, picked)
			"flying":
				var f_e: bool = _is_flying(str(e.kind))
				var f_p: bool = _is_flying(str(picked.kind))
				if f_e != f_p:
					better = f_e
				else:
					better = _target_earlier(e, picked)
		if better:
			picked = e
	return picked


## 索敌平手规则：remaining 更小（更靠近出口）优先；相同则 progress 更大优先。
func _target_earlier(a: Dictionary, b: Dictionary) -> bool:
	if a.remaining != b.remaining:
		return a.remaining < b.remaining
	return a.progress > b.progress


func _emit_shot(tower: Dictionary, branch: String, shape: String, targets: Array, color: Color, burst: int, extra: Dictionary = {}) -> void:
	var payload: Dictionary = {
		"type": tower.type,
		"branch": branch,
		"shape": shape,
		"from": tower.pos,
		"targets": targets,
		"color": color,
		"burst": burst,
	}
	for k in extra.keys():
		payload[k] = extra[k]
	event.emit("shot", payload)


func _fire_tower(tower: Dictionary, target: Dictionary, eff: Dictionary) -> void:
	var def: Dictionary = Data.TOWERS[tower.type]
	var cfg: Dictionary = Data.tower_config(tower.type, int(tower.level), str(tower.branch))
	var shape: String = str(cfg.shape)
	var branch: String = str(tower.branch)
	var shot_targets: Array = []
	var shot_shape: String = shape
	var burst_n: int = int(cfg.get("burst", 1))
	var color: Color = def.color
	var base_dmg: float = float(eff.damage)
	var eff_range: float = float(eff.range)
	# 光环增伤同样作用于持续伤害（无光环时为 1.0）
	var aura_dmg_mult: float = float(eff.damage) / float(tower.damage) if float(tower.damage) > 0.0 else 1.0

	match shape:
		"single":
			shot_targets = [target.pos]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n)
			sfx.emit("shoot_neutrophil")
			for _i in range(burst_n):
				if bool(target.get("_dead", false)):
					break
				_damage(target, base_dmg, tower)
		"laser":
			var ldir: Vector2 = (target.pos - tower.pos).normalized()
			var lend: Vector2 = tower.pos + ldir * eff_range
			shot_targets = [lend]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n)
			sfx.emit("shoot_laser")
			var lhalf: float = float(cfg.beam_width) * 0.5
			var lhalf_sq: float = lhalf * lhalf
			for le in enemies.duplicate():
				if bool(le.get("_dead", false)):
					continue
				var closest: Vector2 = Geometry2D.get_closest_point_to_segment(le.pos, tower.pos, lend)
				if le.pos.distance_squared_to(closest) <= lhalf_sq:
					_damage(le, base_dmg, tower)
		"rail":
			var rdir: Vector2 = (target.pos - tower.pos).normalized()
			var rend: Vector2 = tower.pos + rdir * eff_range
			shot_targets = [rend]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n)
			sfx.emit("shoot_rail")
			var rhalf: float = float(cfg.beam_width) * 0.5
			var rhalf_sq: float = rhalf * rhalf
			var boss_bonus: float = float(cfg.get("boss_bonus", 1.0))
			for re in enemies.duplicate():
				if bool(re.get("_dead", false)):
					continue
				var rclosest: Vector2 = Geometry2D.get_closest_point_to_segment(re.pos, tower.pos, rend)
				if re.pos.distance_squared_to(rclosest) <= rhalf_sq:
					var rdmg: float = base_dmg
					if Data.ENEMIES[re.kind].is_boss:
						rdmg *= boss_bonus
					_damage(re, rdmg, tower)
		"sniper":
			shot_targets = [target.pos]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n)
			sfx.emit("shoot_killer")
			var sdmg: float = base_dmg
			if Data.ENEMIES[target.kind].is_boss:
				sdmg *= float(cfg.get("boss_bonus", 1.0))
			var is_exec: bool = false
			if cfg.has("execute_threshold") and target.hp / target.max_hp <= float(cfg.execute_threshold):
				sdmg *= float(cfg.execute_mult)
				is_exec = true
			_damage(target, sdmg, tower, false, is_exec)
		"splash":
			shot_targets = [target.pos]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n)
			if branch == "toxin":
				sfx.emit("shoot_toxin")
			else:
				sfx.emit("shoot_macrophage")
			var center: Vector2 = target.pos
			var sradius: float = float(cfg.splash_radius)
			var sradius_sq: float = sradius * sradius
			event.emit("splash", {"pos": center, "radius": sradius, "color": color, "branch": branch})
			var hit: Array = []
			for se in enemies.duplicate():
				if not bool(se.get("_dead", false)) and se.pos.distance_squared_to(center) <= sradius_sq:
					hit.append(se)
			for he in hit:
				if bool(he.get("_dead", false)):
					continue
				he.slow_timer = maxf(he.slow_timer, float(cfg.slow_time))
				he.slow_factor = maxf(he.slow_factor if he.slow_timer > 0.0 else 0.0, float(cfg.slow_factor))
				if cfg.has("poison_dps"):
					he.poison_timer = maxf(he.poison_timer, float(cfg.poison_time))
					he.poison_dps = maxf(he.poison_dps if he.poison_timer > 0.0 else 0.0, float(cfg.poison_dps) * aura_dmg_mult)
					he["poison_source"] = tower
			if cfg.has("pool_radius"):
				var pool_radius: float = float(cfg.pool_radius)
				var pool_duration: float = float(cfg.pool_duration)
				var eff_pool_dps: float = float(cfg.pool_dps) * aura_dmg_mult
				var overlap_sq: float = Data.POOL_OVERLAP_DIST * Data.POOL_OVERLAP_DIST
				var near_pools: Array = []
				for z in zones:
					if str(z.get("kind", "")) == "pool" and z.pos.distance_squared_to(center) <= overlap_sq:
						near_pools.append(z)
				if near_pools.size() >= Data.MAX_OVERLAP_POOLS:
					# 叠加已达上限：不新增，只刷新 TTL 最短的池子
					var oldest: Dictionary = near_pools[0]
					for zp in near_pools:
						if float(zp.ttl) < float(oldest.ttl):
							oldest = zp
					oldest["ttl"] = pool_duration
					oldest["ttl_max"] = pool_duration
					oldest["dps"] = maxf(float(oldest.dps), eff_pool_dps)
					oldest["radius"] = maxf(float(oldest.radius), pool_radius)
					oldest["source"] = tower
				else:
					zones.append({
						"pos": center,
						"radius": pool_radius,
						"ttl": pool_duration,
						"ttl_max": pool_duration,
						"kind": "pool",
						"color": Color(0.55, 1.0, 0.35, 1.0),
						"dps": eff_pool_dps,
						"source": tower,
					})
			for de in hit:
				if not bool(de.get("_dead", false)):
					_damage(de, base_dmg, tower)
			if branch != "toxin":
				sfx.emit("splash")
		"cone":
			var cdir: Vector2 = (target.pos - tower.pos).normalized()
			var cend: Vector2 = tower.pos + cdir * eff_range
			var cone_deg: float = float(cfg.cone_deg)
			var half: float = deg_to_rad(cone_deg * 0.5)
			shot_targets = [cend]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n, {"cone_deg": cone_deg})
			if branch == "frost":
				sfx.emit("shoot_frost")
			else:
				sfx.emit("shoot_nk")
			var hit_cone: Array = []
			var eff_range_sq: float = eff_range * eff_range
			for ce in enemies.duplicate():
				if bool(ce.get("_dead", false)):
					continue
				if tower.pos.distance_squared_to(ce.pos) > eff_range_sq:
					continue
				var to_ce: Vector2 = ce.pos - tower.pos
				if to_ce.length_squared() <= 0.0000000001 or absf(cdir.angle_to(to_ce.normalized())) <= half + 0.0001:
					hit_cone.append(ce)
			for he in hit_cone:
				if bool(he.get("_dead", false)):
					continue
				if cfg.has("slow_time"):
					he.slow_timer = maxf(he.slow_timer, float(cfg.slow_time))
					he.slow_factor = maxf(he.slow_factor if he.slow_timer > 0.0 else 0.0, float(cfg.slow_factor))
				if cfg.has("burn_dps"):
					he.burn_timer = maxf(he.burn_timer, float(cfg.burn_time))
					he.burn_dps = maxf(he.burn_dps if he.burn_timer > 0.0 else 0.0, float(cfg.burn_dps) * aura_dmg_mult)
					he["burn_source"] = tower
				_damage(he, base_dmg, tower)
		"chain":
			var hit_list: Array = [target]
			var hit_ids: Array = [target.id]
			var chain_max: int = int(cfg.chain_count)
			var chain_range: float = float(cfg.chain_range)
			var chain_range_sq: float = chain_range * chain_range
			for _ci in range(chain_max - 1):
				var last_hit: Dictionary = hit_list[hit_list.size() - 1]
				var nearest: Dictionary = {}
				var nearest_d: float = INF
				for ce in enemies:
					if bool(ce.get("_dead", false)) or hit_ids.has(ce.id):
						continue
					var cd: float = last_hit.pos.distance_squared_to(ce.pos)
					if cd <= chain_range_sq and cd < nearest_d:
						nearest_d = cd
						nearest = ce
				if nearest.is_empty():
					break
				hit_list.append(nearest)
				hit_ids.append(nearest.id)
			for pe in hit_list:
				shot_targets.append(pe.pos)
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n)
			if branch == "weaken":
				sfx.emit("shoot_weaken")
			else:
				sfx.emit("shoot_plasma")
			var falloff: float = float(cfg.chain_falloff)
			for hi in range(hit_list.size()):
				var ch: Dictionary = hit_list[hi]
				if bool(ch.get("_dead", false)):
					continue
				_damage(ch, base_dmg * pow(falloff, float(hi)), tower)
				if branch == "weaken" and not bool(ch.get("_dead", false)):
					ch.vulnerable_bonus = float(cfg.vulnerable_bonus)
					ch.vulnerable_timer = maxf(ch.vulnerable_timer, float(cfg.vulnerable_time))


# ── 统一伤害函数 ────────────────────────────────────────
func _damage(enemy: Dictionary, amount: float, tower, silent: bool = false, is_execute: bool = false, damage_type: String = "") -> void:
	if not _is_enemy_alive(enemy):
		return
	var mut_key: String = str(enemy.get("mutation", ""))
	var mdef: Dictionary = Data.mutation_def(mut_key) if mut_key != "" else {}
	if enemy.vulnerable_timer > 0.0:
		amount *= 1.0 + enemy.vulnerable_bonus
	if not mdef.is_empty():
		if silent:
			amount *= float(mdef.get("dot_taken_mult", 1.0))
		else:
			amount *= float(mdef.get("direct_taken_mult", 1.0))
	var absorbed: float = 0.0
	if enemy.shield > 0.0:
		absorbed = minf(enemy.shield, amount)
		enemy.shield -= absorbed
		amount -= absorbed
		if enemy.shield <= 0.0:
			enemy.shield = 0.0
			event.emit("shield_break", {"pos": enemy.pos})
			sfx.emit("shield_break")
	if amount + absorbed > 0.0 and mdef.has("regen_delay"):
		enemy["regen_pause"] = float(mdef.get("regen_delay", 0.0))
	if amount > 0.0:
		enemy.hp -= amount
		enemy.flash = 0.1
		stats.damage_dealt += amount
		# 单塔 & 分塔种伤害统计（只记实际扣血，不含护盾吸收）
		if tower != null and tower is Dictionary:
			tower["damage_dealt"] = float(tower.get("damage_dealt", 0.0)) + amount
			var t_type: String = str(tower.get("type", ""))
			if t_type != "":
				_add_damage_by_tower(t_type, amount)
		elif damage_type != "":
			_add_damage_by_tower(damage_type, amount)
	var def: Dictionary = Data.ENEMIES[enemy.kind]
	var bv: Dictionary = _boss_variant_of(enemy)
	if not silent:
		sfx.emit("hit")
		event.emit("hit", {
			"pos": enemy.pos,
			"amount": absorbed + amount,
			"color": def.color,
			"heavy": (absorbed + amount) >= Data.HEAVY_HIT_THRESHOLD or is_execute,
			"execute": is_execute,
		})
		if is_execute:
			sfx.emit(Data.EXECUTE_SFX)
	# Boss 召唤阈值（变体优先，无变体回退默认 Boss 召唤表）
	var summons: Array = bv.get("summon", def.get("summon", []))
	if enemy.hp > 0.0 and not summons.is_empty():
		while enemy.summoned < summons.size() and enemy.hp / enemy.max_hp <= float(summons[enemy.summoned].threshold):
			var grp: Dictionary = summons[enemy.summoned]
			enemy.summoned += 1
			_summon_children(enemy, str(grp.kind), int(grp.count))
			event.emit("boss_skill", {"skill": "summon", "pos": enemy.pos, "kind": str(grp.kind), "variant": str(enemy.get("boss_variant", ""))})
			sfx.emit("boss_skill")
	# Boss 半血护盾再生脉冲（变体专属；每只 Boss 仅触发一次，死亡时不触发）
	if enemy.hp > 0.0 and bv.has("shield_pulse") and not bool(enemy.get("shield_pulsed", false)):
		var sp_def: Dictionary = bv.shield_pulse
		if enemy.hp / enemy.max_hp <= float(sp_def.threshold):
			enemy["shield_pulsed"] = true
			var add_sh: float = 0.0
			if float(enemy.shield_max) > 0.0:
				add_sh = float(enemy.shield_max) * float(sp_def.ratio)
				enemy.shield = minf(float(enemy.shield_max), float(enemy.shield) + add_sh)
			event.emit("boss_skill", {"skill": "shield_pulse", "pos": enemy.pos, "amount": add_sh, "variant": str(enemy.get("boss_variant", ""))})
			sfx.emit("boss_skill")
	# 死亡
	if enemy.hp <= 0.0 and _is_enemy_alive(enemy):
		var rwd: int = int(round(float(enemy.reward) * (1.0 + route_gold_bonus)))
		gold += rwd
		stats.gold_earned += rwd
		stats.kills += 1
		if tower != null:
			tower.kills += 1
		# 连击：距上次击杀 ≤ COMBO_WINDOW 秒则递增
		if _combo_timer > 0.0:
			combo += 1
		else:
			combo = 1
		_combo_timer = Data.COMBO_WINDOW
		if combo > int(stats.get("max_combo", 0)):
			stats["max_combo"] = combo
		var cmult: float = Data.combo_score_mult(combo)
		score += int(round(float(rwd * Data.SCORE_PER_GOLD) * cmult))
		event.emit("kill", {"pos": enemy.pos, "kind": enemy.kind, "reward": enemy.reward, "gold": rwd, "combo": combo, "combo_mult": cmult, "variant": str(enemy.get("boss_variant", ""))})
		if bool(def.is_boss):
			sfx.emit("boss_kill")
		else:
			sfx.emit("kill")
		if Data.is_combo_milestone(combo):
			event.emit("combo_milestone", {"combo": combo, "mult": cmult, "pos": enemy.pos})
			sfx.emit(Data.COMBO_SFX)
		# Boss 亡语裂解（变体专属，如 brood 增殖母体：死亡时爆出孢子潮）
		if bv.has("death_burst"):
			var db: Dictionary = bv.death_burst
			_summon_children(enemy, str(db.kind), int(db.count))
			event.emit("boss_skill", {"skill": "death_burst", "pos": enemy.pos, "kind": str(db.kind), "variant": str(enemy.get("boss_variant", ""))})
			sfx.emit("boss_skill")
		if def.has("split"):
			var sp: Dictionary = def.split
			var split_count: int = int(sp.count)
			var split_ratio: float = float(sp.hp_ratio)
			var split_speed: float = 1.0
			if not mdef.is_empty() and mdef.has("split_count"):
				split_count = int(mdef.split_count)
				split_ratio = float(mdef.get("split_hp_ratio", split_ratio))
				split_speed = float(mdef.get("split_speed_mult", 1.0))
			_summon_children(enemy, str(sp.into), split_count, split_ratio, split_speed)
			event.emit("split", {"pos": enemy.pos, "kind": str(sp.into)})
			sfx.emit("split")
		_remove_enemy(enemy)


# ── 内部查找（按引用身份，避免深比较误命中副本）──
## 存活判定：已移除敌人带 _dead 标记（O(1)）；缺少标记的外部字典退回线性查找。
func _is_enemy_alive(enemy: Dictionary) -> bool:
	if bool(enemy.get("_dead", false)):
		return false
	if enemy.has("_dead"):
		return true
	return _find_enemy(enemy) >= 0


func _find_enemy(enemy: Dictionary) -> int:
	if bool(enemy.get("_dead", false)):
		return -1
	for i in range(enemies.size()):
		if is_same(enemies[i], enemy):
			return i
	return -1


func _remove_enemy(enemy: Dictionary) -> void:
	if bool(enemy.get("_dead", false)):
		return
	var idx: int = -1
	for i in range(enemies.size()):
		if is_same(enemies[i], enemy):
			idx = i
			break
	enemy["_dead"] = true
	if idx >= 0:
		enemies.remove_at(idx)


func _find_tower(tower: Dictionary) -> int:
	for i in range(towers.size()):
		if is_same(towers[i], tower):
			return i
	return -1
