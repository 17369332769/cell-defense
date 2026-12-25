extends RefCounted
## 核心子模块 · 波次导演：敌人移动、刷怪队列、分裂/召唤、Boss 变体与技能、漏怪、呼波、波次日志与结算（由 scripts/game.gd 门面持有）。
const Data := preload("res://scripts/data.gd")

var g  # 宿主 scripts/game.gd 实例


func _init(host = null) -> void:
	g = host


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
	g.health = maxi(0, g.health - int(e.leak))
	g.stats.leaks += 1
	g.event.emit("leak", {"pos": e.pos, "kind": e.kind, "leak": e.leak})
	g.sfx.emit("leak")
	g._combat._remove_enemy(e)
	if g.health <= 0:
		g.health = 0
		g.state = "lost"
		g._save.clear_run_autosave()
		_finish(false)
		g.event.emit("lost", {})
		g.sfx.emit("lost")
		return true
	return false


## 结算：计算星级/评级、更新最高分与 result。won 仅在普通模式通关时为 true。
func _finish(won: bool) -> void:
	_log_current_wave()
	var stars: int = 1
	var grade: String = "C"
	if g.mode == "normal":
		if won:
			if g.stats.leaks <= 3:
				stars = 3
			elif g.stats.leaks <= 8:
				stars = 2
			else:
				stars = 1
			if stars == 3 and g.stats.leaks == 0:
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
		if g.wave >= endless_a:
			stars = 3
		elif g.wave >= endless_b:
			stars = 2
		else:
			stars = 1
		if g.wave >= endless_s:
			grade = "S"
		elif g.wave >= endless_a:
			grade = "A"
		elif g.wave >= endless_b:
			grade = "B"
		else:
			grade = "C"
	var key: String = "%s|%s|%s" % [str(g.map.id), str(g.difficulty.key), g.mode]
	var prev = g.highscores.get(key, {}) if g.highscores is Dictionary else {}
	var prev_score: int = 0
	var prev_wave: int = 0
	var prev_stars: int = 0
	if prev is Dictionary:
		prev_score = int(prev.get("score", 0))
		prev_wave = int(prev.get("wave", 0))
		prev_stars = int(prev.get("stars", 0))
	var score_refreshed: bool = g.score > prev_score
	var new_record: bool = score_refreshed or (g.mode == "endless" and g.wave > prev_wave)
	var best_score: int = prev_score
	var best_wave: int = prev_wave
	if new_record:
		best_score = maxi(g.score, prev_score)
		best_wave = maxi(g.wave, prev_wave)
		var stars_val: int = stars if score_refreshed else prev_stars
		g.highscores[key] = {"score": best_score, "wave": best_wave, "stars": stars_val}
		g._save._save_highscores()
	g.rating_stars = stars
	g.rating_grade = grade
	var wl: Array = []
	if g.stats.has("wave_log") and g.stats["wave_log"] is Array:
		wl = (g.stats["wave_log"] as Array).duplicate(true)
	g.result = {
		"score": g.score,
		"stars": stars,
		"grade": grade,
		"new_record": new_record,
		"best_score": best_score,
		"best_wave": best_wave,
		"map_id": str(g.map.id),
		"map_name": str(g.map.name),
		"difficulty_key": str(g.difficulty.key),
		"difficulty_name": str(g.difficulty.name),
		"mode": g.mode,
		"won": won,
		"time": g.elapsed_time,
		"max_combo": int(g.stats.get("max_combo", 0)),
		"wave_log": wl,
		"damage_by_tower": (g.stats.get("damage_by_tower", {}) as Dictionary).duplicate(true),
		"mvp_tower": g._combat.get_mvp_tower(),
	}


## 结束当前进行中的波并追加一条波次成绩（wave_log）；重复调用不重复追加。
func _log_current_wave() -> void:
	if not g._wave_active:
		return
	g._wave_active = false
	if not g.stats.has("wave_log") or not (g.stats["wave_log"] is Array):
		g.stats["wave_log"] = []
	var entry: Dictionary = {
		"wave": g.wave,
		"score": g.score - g._wave_snap_score,
		"kills": int(g.stats.get("kills", 0)) - g._wave_snap_kills,
		"leaks": int(g.stats.get("leaks", 0)) - g._wave_snap_leaks,
		"mutation": g._wave_snap_mutation,
	}
	(g.stats["wave_log"] as Array).append(entry)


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
			g.event.emit("boss_skill", {"skill": "enrage", "pos": e.pos, "variant": str(e.get("boss_variant", ""))})
			g.sfx.emit("boss_skill")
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
		var exit_pos: Vector2 = Data.cell_center(g.map.exit)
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
	if e.target_cell == e.cell or not g._path._can_step(e.cell, e.target_cell):
		e.target_cell = g._path._next_hop(e.cell)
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
			if e.cell == g.map.exit:
				break
			e.remaining = g._path._flow_dist(e.cell)
			e.target_cell = g._path._next_hop(e.cell)
		else:
			e.pos = e.pos.move_toward(target_pos, move)
			e.progress += move
			move = 0.0
	# 6. 漏怪
	if e.cell == g.map.exit:
		return _handle_leak(e)
	return false


func _spawn_from_queue(kind: String) -> void:
	var def: Dictionary = Data.ENEMIES[kind]
	var mut: String = _enemy_mutation(kind)
	var mdef: Dictionary = Data.mutation_def(mut) if mut != "" else {}
	var hp: float = float(def.hp) * g._wave_hp_scale
	var spd: float = float(def.speed) * (1.0 + Data.ENEMY_SPEED_PER_WAVE * float(g.wave - 1)) * float(mdef.get("speed_mult", 1.0))
	var reward: int = int(round(float(def.reward) * float(g.map.gold_mult) * float(g.difficulty.reward_mult)))
	var cell: Vector2i = g.map.entry
	var pos: Vector2 = Data.cell_center(cell)
	var shield: float = float(def.get("shield", 0.0))
	# v14b：Boss 变体倍率（仅首领；普通敌人 boss_variant 为空串）
	var boss_vkey: String = ""
	var bv: Dictionary = {}
	if bool(def.get("is_boss", false)):
		bv = Data.boss_variant_for_wave(g.wave)
		boss_vkey = str(bv.get("key", ""))
		hp *= float(bv.get("hp_mult", 1.0))
		spd *= float(bv.get("speed_mult", 1.0))
		shield *= float(bv.get("shield_mult", 1.0))
	if g.wave > Data.TOTAL_WAVES and shield > 0.0:
		shield *= pow(Data.ENDLESS_SHIELD_GROWTH, float(g.wave - Data.TOTAL_WAVES))
	var flying: bool = _is_flying(kind)
	var target_cell: Vector2i = cell if flying else g._path._next_hop(cell)
	var remaining: float = pos.distance_to(Data.cell_center(g.map.exit)) / Data.GRID if flying else g._path._flow_dist(cell)
	var id: int = g._next_id
	g._next_id += 1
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
	g.enemies.append(e)
	if def.is_boss:
		g.event.emit("boss_spawn", {"pos": pos, "id": id, "variant": boss_vkey, "name": str(bv.get("name", def.name))})
		g.sfx.emit("boss")


## 该种敌人在当前波是否带变异（变异为空或 applies_to 不含该 kind 时为空串）。
func _enemy_mutation(kind: String) -> String:
	if g.wave_mutation == "":
		return ""
	if not Data.mutation_applies(g.wave_mutation, kind):
		return ""
	return g.wave_mutation


## 在 parent 位置/格/进度上生成 count 个 kind 敌人（Boss 召唤 / 分裂）。
func _summon_children(parent: Dictionary, kind: String, count: int, hp_ratio: float = 1.0, speed_mult: float = 1.0) -> void:
	var child_def: Dictionary = Data.ENEMIES[kind]
	var child_mut: String = _enemy_mutation(kind)
	var child_mdef: Dictionary = Data.mutation_def(child_mut) if child_mut != "" else {}
	var child_flying: bool = _is_flying(kind)
	var child_hp: float = float(child_def.hp) * g._wave_hp_scale * hp_ratio
	var child_speed: float = float(child_def.speed) * (1.0 + Data.ENEMY_SPEED_PER_WAVE * float(g.wave - 1)) * float(child_mdef.get("speed_mult", 1.0)) * speed_mult
	var child_reward: int = int(round(float(child_def.reward) * float(g.map.gold_mult) * float(g.difficulty.reward_mult)))
	var child_shield: float = float(child_def.get("shield", 0.0))
	if g.wave > Data.TOTAL_WAVES and child_shield > 0.0:
		child_shield *= pow(Data.ENDLESS_SHIELD_GROWTH, float(g.wave - Data.TOTAL_WAVES))
	var child_sprint_cd: float = float(child_def.sprint.cd) if child_def.has("sprint") else 0.0
	var step: float = TAU / float(maxi(1, count))
	var parent_cell: Vector2i = parent.cell
	var parent_target: Vector2i = parent.target_cell
	if not child_flying:
		if parent_target == parent_cell or not g._path._is_walkable_cell(parent_target):
			parent_target = g._path._next_hop(parent_cell)
	var parent_remaining: float = g._path._flow_dist(parent_cell)
	var exit_pos: Vector2 = Data.cell_center(g.map.exit)
	for i in range(count):
		var id: int = g._next_id
		g._next_id += 1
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
		g.enemies.append(child)


func call_next_wave() -> bool:
	if g.state != "ready":
		return false
	g.auto_wave_brake = ""
	if g.ready_timer > 0.05:
		var bonus: int = Data.EARLY_CALL_BASE + int(ceil(g.ready_timer)) * Data.EARLY_CALL_PER_SEC
		g.gold += bonus
		g.stats.gold_earned += bonus
		g.event.emit("early_bonus", {"amount": bonus})
	g.wave += 1
	# 新一波开波：场上所有塔失去「未开火新塔」原价撤回资格（防跨波白嫖）
	for t in g.towers:
		if t is Dictionary:
			t["fresh"] = false
	var wave_def: Dictionary = Data.wave_def(g.wave)
	g.wave_mutation = str(wave_def.get("mutation", ""))
	var minfo = wave_def.get("mutation_info", {})
	g.wave_mutation_info = minfo if (minfo is Dictionary) else {}
	g._wave_hp_scale = float(wave_def.hp_scale) * float(g.map.hp_mult) * float(g.difficulty.hp_mult)
	g._wave_snap_score = g.score
	g._wave_snap_kills = int(g.stats.get("kills", 0))
	g._wave_snap_leaks = int(g.stats.get("leaks", 0))
	g._wave_snap_mutation = g.wave_mutation
	g._wave_active = true
	for group in wave_def.groups:
		var count: int = int(group.count)
		for i in range(count):
			var delay: float = float(group.interval)
			if i == count - 1:
				delay += float(group.gap)
			g.spawn_queue.append({"kind": group.kind, "delay": delay})
	g.spawn_timer = 0.0
	g.ready_timer = 0.0
	g.state = "fighting"
	g.event.emit("wave_start", {"wave": g.wave, "mutation": g.wave_mutation})
	g.sfx.emit("wave_start")
	if g.wave_mutation != "":
		g.sfx.emit(Data.MUTATION_SFX)
	return true


func get_wave_preview(wave_index: int) -> Dictionary:
	if wave_index < 0:
		return {}
	return Data.wave_def(wave_index + 1)


func enemy_count_remaining() -> int:
	return g.enemies.size() + g.spawn_queue.size()


## 场上是否有存活 Boss（供 Boss 音乐/表现联动）。
func has_boss_alive() -> bool:
	for e in g.enemies:
		if str(e.get("kind", "")) == "boss" and float(e.get("hp", 0.0)) > 0.0:
			return true
	return false


## 主 Boss 顶部血条数据：最靠前的存活 Boss（remaining 最小 → progress 最大 → id 最小）及其变体信息。
## 无存活 Boss 返回 {}；summon_thresholds 取变体/默认召唤阈值（过滤 0..1）。
func get_primary_boss() -> Dictionary:
	var boss_count: int = 0
	var best: Dictionary = {}
	var best_remaining: float = INF
	var best_progress: float = -INF
	var best_id: int = 0x7fffffff
	for e in g.enemies:
		if str(e.get("kind", "")) != "boss" or float(e.get("hp", 0.0)) <= 0.0:
			continue
		boss_count += 1
		var erem: float = float(e.get("remaining", INF))
		var eprog: float = float(e.get("progress", 0.0))
		var eid: int = int(e.get("id", 0))
		var better: bool = false
		if best.is_empty():
			better = true
		elif erem != best_remaining:
			better = erem < best_remaining
		elif eprog != best_progress:
			better = eprog > best_progress
		else:
			better = eid < best_id
		if better:
			best = e
			best_remaining = erem
			best_progress = eprog
			best_id = eid
	if best.is_empty():
		return {}
	var def: Dictionary = Data.ENEMIES.get("boss", {})
	var bv: Dictionary = _boss_variant_of(best)
	var summon_thresholds: Array = []
	var summons: Array = bv.get("summon", def.get("summon", []))
	for s in summons:
		if s is Dictionary:
			var hr: float = float(s.get("hp_ratio", s.get("threshold", 0.0)))
			if hr > 0.0 and hr < 1.0:
				summon_thresholds.append(hr)
	var enrage_threshold: float = float(bv.get("enrage_ratio", bv.get("enrage_threshold", def.get("enrage_ratio", def.get("enrage_threshold", 0.30)))))
	return {
		"id": int(best.get("id", -1)),
		"count": boss_count,
		"variant": str(best.get("boss_variant", "")),
		"name": str(bv.get("name", def.get("name", "超级细菌"))),
		"hp": float(best.get("hp", 0.0)),
		"max_hp": maxf(1.0, float(best.get("max_hp", 1.0))),
		"shield": float(best.get("shield", 0.0)),
		"max_shield": float(best.get("max_shield", best.get("shield_max", 0.0))),
		"enraged": bool(best.get("enraged", false)),
		"summon_thresholds": summon_thresholds,
		"enrage_threshold": enrage_threshold,
		"color": bv.get("color", def.get("color", Color(1.0, 0.25, 0.35))),
		"accent": bv.get("accent", def.get("accent", Color(1.0, 0.60, 0.65))),
	}

