extends RefCounted
## 核心子模块 · 战斗结算：光环有效属性缓存、索敌优先级、开火分派、DoT/护盾/处决伤害与 MVP 统计（由 scripts/game.gd 门面持有）。
const Data := preload("res://scripts/data.gd")

var g  # 宿主 scripts/game.gd 实例
# 最近一次构建缓存时的过载激活态（外部直接改 overdrive_timer 时也能自动失效缓存）
var _ov_active_cache: bool = false


func _init(host = null) -> void:
	g = host


## 收集对 tower 生效的光环倍率（多光环不叠乘：伤害/射程取最大，冷却取最小）。
func _aura_mult_for(tower: Dictionary) -> Dictionary:
	var dmg_mult: float = 1.0
	var rng_mult: float = 1.0
	var cd_mult: float = 1.0
	var tpos: Vector2 = tower.pos
	for ot in g.towers:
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
	if tid >= 0 and g._tower_by_id.has(tid):
		return is_same(g._tower_by_id[tid], tower)
	return _find_tower(tower) >= 0


## v12：确保光环有效属性缓存与当前塔布局一致（脏标记 / 数量 / 光环签名三项校验）。
func _ensure_aura_cache() -> void:
	var refs: Array = g._aura_refs
	var sigs: Array = g._aura_sig
	var towers_ref: Array = g.towers
	var ov_on: bool = float(g.overdrive_timer) > 0.0
	if g._aura_dirty or towers_ref.size() != g._aura_cache_count or refs.size() != sigs.size() or ov_on != _ov_active_cache:
		_rebuild_aura_cache()
		return
	# 快速命中路径：只校验缓存的极少数光环塔（位置/等级/分支/基础字段被外部篡改则失效）
	var indices: Array = g._aura_indices
	var n: int = refs.size()
	for i in range(n):
		var idx: int = int(indices[i])
		var ot: Dictionary = refs[i]
		if idx < 0 or idx >= towers_ref.size() or not is_same(towers_ref[idx], ot):
			_rebuild_aura_cache()
			return
		var s: Array = sigs[i]
		if str(ot.get("type", "")) != str(s[0]) or ot.get("pos", Vector2.ZERO) != s[1] or int(ot.get("level", 0)) != int(s[2]) or str(ot.get("branch", "")) != str(s[3]) or float(ot.get("damage", 0.0)) != float(s[4]) or float(ot.get("cooldown_max", 0.0)) != float(s[5]) or float(ot.get("range", 0.0)) != float(s[6]):
			_rebuild_aura_cache()
			return


func _rebuild_aura_cache() -> void:
	_ov_active_cache = float(g.overdrive_timer) > 0.0
	g._aura_refs.clear()
	g._aura_indices.clear()
	g._aura_sig.clear()
	g._aura_cache.clear()
	var auras: Array = []
	for i in range(g.towers.size()):
		var ot = g.towers[i]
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
		g._aura_refs.append(ot)
		g._aura_indices.append(i)
		g._aura_sig.append([
			otype,
			ot.get("pos", Vector2.ZERO),
			int(ot.get("level", 1)),
			str(ot.get("branch", "")),
			float(ot.get("damage", 0.0)),
			float(ot.get("cooldown_max", 0.0)),
			float(ot.get("range", 0.0)),
		])
	for i in range(g.towers.size()):
		var t = g.towers[i]
		if t is Dictionary:
			_cache_effective_for(t, auras)
	g._aura_cache_count = g.towers.size()
	g._aura_dirty = false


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
	var out_dmg: float = base_dmg * dmg_mult
	var out_cd: float = base_cd * cd_mult
	# v18 免疫过载：激活期间全塔伤害 ×1.20、冷却 ÷1.45（下限 0.05s）；未激活时零改动
	if float(g.overdrive_timer) > 0.0:
		var ov_def: Dictionary = Data.skill_def("overdrive")
		out_dmg *= float(ov_def.get("damage_mult", 1.2))
		out_cd = maxf(0.05, out_cd / float(ov_def.get("speed_mult", 1.45)))
	var eff_stats: Dictionary = {
		"damage": out_dmg,
		"cooldown": out_cd,
		"range": base_rng * rng_mult,
		"buffed": dmg_mult != 1.0 or rng_mult != 1.0 or cd_mult != 1.0,
	}
	g._aura_cache[tid] = {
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
	if g._aura_dirty or g.towers.size() != g._aura_cache_count or (float(g.overdrive_timer) > 0.0) != _ov_active_cache:
		_ensure_aura_cache()
	var tid: int = int(tower.get("id", -1))
	if tid >= 0:
		var cache: Dictionary = g._aura_cache
		if cache.has(tid):
			var c: Dictionary = cache[tid]
			if is_same(c.ref, tower) and float(tower.get("damage", 0.0)) == float(c.base_dmg) and float(tower.get("cooldown_max", 0.0)) == float(c.base_cd) and float(tower.get("range", 0.0)) == float(c.base_rng) and tower.get("pos", Vector2.ZERO) == c.pos and str(tower.get("type", "")) == str(c.type_key):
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
		var cache: Dictionary = g._aura_cache
		if tid >= 0 and cache.has(tid):
			var c: Dictionary = cache[tid]
			if is_same(c.ref, tower) and float(tower.get("damage", 0.0)) == float(c.base_dmg) and float(tower.get("cooldown_max", 0.0)) == float(c.base_cd) and float(tower.get("range", 0.0)) == float(c.base_rng) and tower.get("pos", Vector2.ZERO) == c.pos and str(tower.get("type", "")) == str(c.type_key):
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
		g._aura_dirty = true
		rebuilt = true
	# 无缓存回退分支同样应用过载加成（未激活时保持原始值）
	var fb_dmg: float = float(tower.get("damage", 0.0))
	var fb_cd: float = float(tower.get("cooldown_max", 0.0))
	if float(g.overdrive_timer) > 0.0:
		var ov_fb: Dictionary = Data.skill_def("overdrive")
		fb_dmg *= float(ov_fb.get("damage_mult", 1.2))
		fb_cd = maxf(0.05, fb_cd / float(ov_fb.get("speed_mult", 1.45)))
	return {
		"damage": fb_dmg,
		"cooldown": fb_cd,
		"range": float(tower.get("range", 0.0)),
		"buffed": false,
	}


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
		for e in g.enemies:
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
	for e in g.enemies:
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
				var f_e: bool = g._wave._is_flying(str(e.kind))
				var f_p: bool = g._wave._is_flying(str(picked.kind))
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
		"level": int(tower.get("level", 1)),
		"shape": shape,
		"from": tower.pos,
		"targets": targets,
		"color": color,
		"burst": burst,
	}
	for k in extra.keys():
		payload[k] = extra[k]
	g.event.emit("shot", payload)


func _fire_tower(tower: Dictionary, target: Dictionary, eff: Dictionary) -> void:
	# 开火即失去「未开火新塔」原价撤回资格（含光环/未发射形态也一视同仁）
	tower["fresh"] = false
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
			g.sfx.emit("shoot_neutrophil")
			for _i in range(burst_n):
				if bool(target.get("_dead", false)):
					break
				_damage(target, base_dmg, tower)
		"laser":
			var ldir: Vector2 = (target.pos - tower.pos).normalized()
			var lend: Vector2 = tower.pos + ldir * eff_range
			shot_targets = [lend]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n)
			g.sfx.emit("shoot_laser")
			var lhalf: float = float(cfg.beam_width) * 0.5
			var lhalf_sq: float = lhalf * lhalf
			for le in g.enemies.duplicate():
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
			g.sfx.emit("shoot_rail")
			var rhalf: float = float(cfg.beam_width) * 0.5
			var rhalf_sq: float = rhalf * rhalf
			var boss_bonus: float = float(cfg.get("boss_bonus", 1.0))
			for re in g.enemies.duplicate():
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
			g.sfx.emit("shoot_killer")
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
				g.sfx.emit("shoot_toxin")
			else:
				g.sfx.emit("shoot_macrophage")
			var center: Vector2 = target.pos
			var sradius: float = float(cfg.splash_radius)
			var sradius_sq: float = sradius * sradius
			g.event.emit("splash", {"pos": center, "radius": sradius, "color": color, "branch": branch})
			var hit: Array = []
			for se in g.enemies.duplicate():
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
				for z in g.zones:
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
					g.zones.append({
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
				g.sfx.emit("splash")
		"cone":
			var cdir: Vector2 = (target.pos - tower.pos).normalized()
			var cend: Vector2 = tower.pos + cdir * eff_range
			var cone_deg: float = float(cfg.cone_deg)
			var half: float = deg_to_rad(cone_deg * 0.5)
			shot_targets = [cend]
			_emit_shot(tower, branch, shot_shape, shot_targets, color, burst_n, {"cone_deg": cone_deg})
			if branch == "frost":
				g.sfx.emit("shoot_frost")
			else:
				g.sfx.emit("shoot_nk")
			var hit_cone: Array = []
			var eff_range_sq: float = eff_range * eff_range
			for ce in g.enemies.duplicate():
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
				for ce in g.enemies:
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
				g.sfx.emit("shoot_weaken")
			else:
				g.sfx.emit("shoot_plasma")
			var falloff: float = float(cfg.chain_falloff)
			for hi in range(hit_list.size()):
				var ch: Dictionary = hit_list[hi]
				if bool(ch.get("_dead", false)):
					continue
				_damage(ch, base_dmg * pow(falloff, float(hi)), tower)
				if branch == "weaken" and not bool(ch.get("_dead", false)):
					ch.vulnerable_bonus = float(cfg.vulnerable_bonus)
					ch.vulnerable_timer = maxf(ch.vulnerable_timer, float(cfg.vulnerable_time))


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
			g.event.emit("shield_break", {"pos": enemy.pos})
			g.sfx.emit("shield_break")
	if amount + absorbed > 0.0 and mdef.has("regen_delay"):
		enemy["regen_pause"] = float(mdef.get("regen_delay", 0.0))
	if amount > 0.0:
		enemy.hp -= amount
		enemy.flash = 0.1
		g.stats.damage_dealt += amount
		# 单塔 & 分塔种伤害统计（只记实际扣血，不含护盾吸收）
		if tower != null and tower is Dictionary:
			tower["damage_dealt"] = float(tower.get("damage_dealt", 0.0)) + amount
			var t_type: String = str(tower.get("type", ""))
			if t_type != "":
				_add_damage_by_tower(t_type, amount)
		elif damage_type != "":
			_add_damage_by_tower(damage_type, amount)
	var def: Dictionary = Data.ENEMIES[enemy.kind]
	var bv: Dictionary = g._wave._boss_variant_of(enemy)
	if not silent:
		g.sfx.emit("hit")
		g.event.emit("hit", {
			"pos": enemy.pos,
			"amount": absorbed + amount,
			"color": def.color,
			"heavy": (absorbed + amount) >= Data.HEAVY_HIT_THRESHOLD or is_execute,
			"execute": is_execute,
		})
		if is_execute:
			g.sfx.emit(Data.EXECUTE_SFX)
	# Boss 召唤阈值（变体优先，无变体回退默认 Boss 召唤表）
	var summons: Array = bv.get("summon", def.get("summon", []))
	if enemy.hp > 0.0 and not summons.is_empty():
		while enemy.summoned < summons.size() and enemy.hp / enemy.max_hp <= float(summons[enemy.summoned].threshold):
			var grp: Dictionary = summons[enemy.summoned]
			enemy.summoned += 1
			g._wave._summon_children(enemy, str(grp.kind), int(grp.count))
			g.event.emit("boss_skill", {"skill": "summon", "pos": enemy.pos, "kind": str(grp.kind), "variant": str(enemy.get("boss_variant", ""))})
			g.sfx.emit("boss_skill")
	# Boss 半血护盾再生脉冲（变体专属；每只 Boss 仅触发一次，死亡时不触发）
	if enemy.hp > 0.0 and bv.has("shield_pulse") and not bool(enemy.get("shield_pulsed", false)):
		var sp_def: Dictionary = bv.shield_pulse
		if enemy.hp / enemy.max_hp <= float(sp_def.threshold):
			enemy["shield_pulsed"] = true
			var add_sh: float = 0.0
			if float(enemy.shield_max) > 0.0:
				add_sh = float(enemy.shield_max) * float(sp_def.ratio)
				enemy.shield = minf(float(enemy.shield_max), float(enemy.shield) + add_sh)
			g.event.emit("boss_skill", {"skill": "shield_pulse", "pos": enemy.pos, "amount": add_sh, "variant": str(enemy.get("boss_variant", ""))})
			g.sfx.emit("boss_skill")
	# 死亡
	if enemy.hp <= 0.0 and _is_enemy_alive(enemy):
		var rwd: int = int(round(float(enemy.reward) * (1.0 + g.route_gold_bonus)))
		g.gold += rwd
		g.stats.gold_earned += rwd
		g.stats.kills += 1
		if tower != null:
			tower.kills += 1
		# 连击：距上次击杀 ≤ COMBO_WINDOW 秒则递增
		if g._combo_timer > 0.0:
			g.combo += 1
		else:
			g.combo = 1
		g._combo_timer = Data.COMBO_WINDOW
		if g.combo > int(g.stats.get("max_combo", 0)):
			g.stats["max_combo"] = g.combo
		var cmult: float = Data.combo_score_mult(g.combo)
		g.score += int(round(float(rwd * Data.SCORE_PER_GOLD) * cmult))
		g.event.emit("kill", {"pos": enemy.pos, "kind": enemy.kind, "reward": enemy.reward, "gold": rwd, "combo": g.combo, "combo_mult": cmult, "variant": str(enemy.get("boss_variant", ""))})
		if bool(def.is_boss):
			g.sfx.emit("boss_kill")
		else:
			g.sfx.emit("kill")
		if Data.is_combo_milestone(g.combo):
			g.event.emit("combo_milestone", {"combo": g.combo, "mult": cmult, "pos": enemy.pos})
			g.sfx.emit(Data.COMBO_SFX)
		# Boss 亡语裂解（变体专属，如 brood 增殖母体：死亡时爆出孢子潮）
		if bv.has("death_burst"):
			var db: Dictionary = bv.death_burst
			g._wave._summon_children(enemy, str(db.kind), int(db.count))
			g.event.emit("boss_skill", {"skill": "death_burst", "pos": enemy.pos, "kind": str(db.kind), "variant": str(enemy.get("boss_variant", ""))})
			g.sfx.emit("boss_skill")
		if def.has("split"):
			var sp: Dictionary = def.split
			var split_count: int = int(sp.count)
			var split_ratio: float = float(sp.hp_ratio)
			var split_speed: float = 1.0
			if not mdef.is_empty() and mdef.has("split_count"):
				split_count = int(mdef.split_count)
				split_ratio = float(mdef.get("split_hp_ratio", split_ratio))
				split_speed = float(mdef.get("split_speed_mult", 1.0))
			g._wave._summon_children(enemy, str(sp.into), split_count, split_ratio, split_speed)
			g.event.emit("split", {"pos": enemy.pos, "kind": str(sp.into)})
			g.sfx.emit("split")
		_remove_enemy(enemy)


# ── 内部查找（按引用身份，避免深比较误命中副本）──


## 累加某塔种造成的实际扣血伤害（本局累计，卖塔不回扣）。
func _add_damage_by_tower(t_type: String, amount: float) -> void:
	if not g.stats.has("damage_by_tower") or not (g.stats["damage_by_tower"] is Dictionary):
		g.stats["damage_by_tower"] = {}
	var dbt: Dictionary = g.stats["damage_by_tower"]
	dbt[t_type] = float(dbt.get(t_type, 0.0)) + amount


## 本局 MVP 塔：当前在场塔与已售塔中伤害最高者（平手比 kills 高、再比 id 小）。
## 零有效伤害时返回空字典。
func get_mvp_tower() -> Dictionary:
	var best: Dictionary = {}
	for t in g.towers:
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
	for sr in g._sold_tower_records:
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
	for i in range(g.enemies.size()):
		if is_same(g.enemies[i], enemy):
			return i
	return -1


func _remove_enemy(enemy: Dictionary) -> void:
	if bool(enemy.get("_dead", false)):
		return
	var idx: int = -1
	for i in range(g.enemies.size()):
		if is_same(g.enemies[i], enemy):
			idx = i
			break
	enemy["_dead"] = true
	if idx >= 0:
		g.enemies.remove_at(idx)


func _find_tower(tower: Dictionary) -> int:
	for i in range(g.towers.size()):
		if is_same(g.towers[i], tower):
			return i
	return -1
