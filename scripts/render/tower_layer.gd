extends RefCounted
## 防御塔与光环渲染图层：树突细胞光环/增益连线、静态底座/星点合批、3D 分支进化精灵、射程圈、索敌角标与 MVP 皇冠。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE
const BatchCanvasScript := preload("res://scripts/render/batch_canvas.gd")

const ATLAS_UV_ARC_HALF := BatchCanvasScript.ATLAS_UV_ARC_HALF
const ATLAS_UV_ARC_DUAL := BatchCanvasScript.ATLAS_UV_ARC_DUAL
const ATLAS_UV_LV1_HOLO := BatchCanvasScript.ATLAS_UV_LV1_HOLO
const SHAPE_K_ARC := BatchCanvasScript.SHAPE_K_ARC

const FLASH_TIME := 0.12
const AURA_BREATH_SPEED := 2.6
const MVP_CROWN_MIN_DAMAGE := 100.0
const MVP_CROWN_OFFSET_Y := -29.0
const TARGET_BADGE_RADIUS := 7.5
const V8_TOWER_FPS := 6.5
const V8_TOWER_SPRITE_SIZE := 48.0
# v23：视觉层炮口追踪索敌节流（缓存当前目标，每 0.12s 重评一次；目标失效立即重扫）
const AIM_TARGET_SCAN_INTERVAL := 0.12

var r  # host Renderer (Node2D)
var b  # BatchCanvas

var static_base_mesh: ArrayMesh = null
var static_top_mesh: ArrayMesh = null
var static_key: String = ""
var aura_links_cache: Dictionary = {}
var aura_links_key: String = ""
var bcol_cache: Dictionary = {}
var upgrade_hints_drawn: int = 0   # 本帧绘制的可升级小徽记数量（测试/调试）
var _aim_target_scans: int = 0     # v23：视觉追踪索敌扫描次数（测试/诊断）


func setup(host) -> void:
	r = host
	b = host._batch


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


static func tower_rotates(type_key: String) -> bool:
	return type_key != "dendritic"


static func tower_turn_speed(type_key: String) -> float:
	match type_key:
		"neutrophil":
			return 14.5
		"nk":
			return 13.0
		"plasma":
			return 10.5
		"killer_t":
			return 8.8
		"macrophage":
			return 7.8
		_:
			return 11.0


static func tower_muzzle_radius(type_key: String, lv_scale: float) -> float:
	match type_key:
		"killer_t":
			return 22.0 * lv_scale
		"neutrophil":
			return 21.0 * lv_scale
		"plasma":
			return 20.0 * lv_scale
		"macrophage":
			return 20.0 * lv_scale
		"nk":
			return 19.5 * lv_scale
		_:
			return 20.5 * lv_scale


func default_lane_angle(pos: Vector2) -> float:
	if r.game != null:
		var rv = r.game.get("route")
		if rv is Array and not rv.is_empty():
			var best_d: float = INF
			var best_p := Vector2.ZERO
			var found: bool = false
			for cell_v in rv:
				if not (cell_v is Vector2i):
					continue
				var cp: Vector2 = Data.cell_center(cell_v)
				var d: float = pos.distance_squared_to(cp)
				if d > 1.0 and d < best_d:
					best_d = d
					best_p = cp
					found = true
			if found:
				return (best_p - pos).angle()
	var ep: Vector2 = r._entry_center(r._get_map())
	var d0: Vector2 = ep - pos
	return d0.angle() if d0.length_squared() > 1.0 else 0.0


static func _track_earlier(a: Dictionary, b_e: Dictionary) -> bool:
	var ra: float = float(a.get("remaining", INF))
	var rb: float = float(b_e.get("remaining", INF))
	if ra != rb:
		return ra < rb
	return float(a.get("progress", 0.0)) > float(b_e.get("progress", 0.0))


func _pick_track_target(t: Dictionary, tpos: Vector2, rng: float, type_key: String, enemies: Array) -> Dictionary:
	if enemies.is_empty() or rng <= 1.0:
		return {}
	var rng_sq: float = rng * rng
	var px: float = tpos.x
	var py: float = tpos.y
	var mode: String = str(t.get("target_mode", "first"))
	var prefer_boss: bool = (type_key == "killer_t")
	if mode == "first" or not Data.TARGET_PRIORITIES.has(mode):
		var best: Dictionary = {}
		var best_rem: float = INF
		var best_prog: float = -INF
		var best_boss: Dictionary = {}
		var best_brem: float = INF
		var best_bprog: float = -INF
		for ev in enemies:
			if not (ev is Dictionary) or bool(ev.get("_dead", false)):
				continue
			var ep_v = ev.get("pos", null)
			if not (ep_v is Vector2):
				continue
			var ep: Vector2 = ep_v
			var dx: float = ep.x - px
			var dy: float = ep.y - py
			if dx * dx + dy * dy > rng_sq:
				continue
			var erem: float = float(ev.get("remaining", 0.0))
			var eprog: float = float(ev.get("progress", 0.0))
			if erem < best_rem or (erem == best_rem and eprog > best_prog):
				best = ev
				best_rem = erem
				best_prog = eprog
			if prefer_boss:
				var ek: String = str(ev.get("kind", ""))
				if Data.ENEMIES.has(ek) and bool(Data.ENEMIES[ek].get("is_boss", false)):
					if erem < best_brem or (erem == best_brem and eprog > best_bprog):
						best_boss = ev
						best_brem = erem
						best_bprog = eprog
		return best_boss if not best_boss.is_empty() else best
	var picked: Dictionary = {}
	for ev in enemies:
		if not (ev is Dictionary) or bool(ev.get("_dead", false)):
			continue
		var ep_v = ev.get("pos", null)
		if not (ep_v is Vector2):
			continue
		var ep: Vector2 = ep_v
		var dx: float = ep.x - px
		var dy: float = ep.y - py
		if dx * dx + dy * dy > rng_sq:
			continue
		if picked.is_empty():
			picked = ev
			continue
		var better: bool = false
		match mode:
			"strong":
				var ve: float = float(ev.get("hp", 0.0)) + float(ev.get("shield", 0.0))
				var vp: float = float(picked.get("hp", 0.0)) + float(picked.get("shield", 0.0))
				better = (ve > vp) if ve != vp else _track_earlier(ev, picked)
			"weak":
				var re: float = float(ev.get("hp", 1.0)) / maxf(float(ev.get("max_hp", 1.0)), 0.001)
				var rp: float = float(picked.get("hp", 1.0)) / maxf(float(picked.get("max_hp", 1.0)), 0.001)
				better = (re < rp) if re != rp else _track_earlier(ev, picked)
			"flying":
				var ke: String = str(ev.get("kind", ""))
				var kp: String = str(picked.get("kind", ""))
				var fe: bool = Data.ENEMIES.has(ke) and bool(Data.ENEMIES[ke].get("flying", false))
				var fp: bool = Data.ENEMIES.has(kp) and bool(Data.ENEMIES[kp].get("flying", false))
				better = fe if fe != fp else _track_earlier(ev, picked)
		if better:
			picked = ev
	return picked


## 每帧推进活体炮台的平滑追踪朝向与趋化锁定度（仅视觉层，零干扰战斗逻辑与测试确定性）。
func update_turret_aim(dt: float) -> void:
	if r.game == null or dt <= 0.0:
		return
	var towers = r.game.get("towers")
	if not (towers is Array):
		return
	var state: String = str(r.game.state)
	var paused: bool = bool(r.game.paused)
	var fighting: bool = (state == "fighting")
	var spd_mult: float = clampf(r._as_num_float(r.game.get("speed"), 1.0), 0.5, 4.0)
	var eff_dt: float = dt * spd_mult
	var enemies_v = r.game.get("enemies") if fighting else null
	var enemies: Array = enemies_v if (enemies_v is Array) else []
	var has_eff: bool = r.game.has_method("tower_effective_stats")
	var has_fast_eff: bool = has_eff and r.game.has_method("ensure_aura_cache") and r.game.has_method("tower_effective_stats_cached")
	if fighting and not enemies.is_empty() and has_fast_eff:
		r.game.ensure_aura_cache()

	var aim_map: Dictionary = r._tower_aim
	var alive_ids: Dictionary = {}
	var alive_by_id: Dictionary = {}
	if fighting and not enemies.is_empty():
		for ev in enemies:
			if not (ev is Dictionary) or bool(ev.get("_dead", false)):
				continue
			alive_by_id[int(ev.get("id", 0))] = ev
	var need_prune: bool = aim_map.size() > towers.size() + 8
	for tv in towers:
		if not (tv is Dictionary):
			continue
		var type_key: String = str(tv.get("type", "neutrophil"))
		if not tower_rotates(type_key):
			continue
		var tid: int = int(tv.get("id", -1))
		if tid < 0:
			continue
		if need_prune:
			alive_ids[tid] = true
		var tpos: Vector2 = tv.get("pos", Vector2.ZERO)
		var raw_aim: float = float(tv.get("aim_angle", 0.0))
		var fire_f: float = float(tv.get("fire_flash", 0.0))
		var st: Dictionary
		if aim_map.has(tid):
			st = aim_map[tid]
		else:
			var init_ang: float = raw_aim
			if absf(raw_aim) <= 0.0001 and fire_f <= 0.0 and bool(tv.get("fresh", false)):
				init_ang = default_lane_angle(tpos)
			st = {"angle": init_ang, "lock": 0.0, "last_fire": fire_f}
			aim_map[tid] = st
		if paused:
			continue
		var cur_ang: float = float(st["angle"])
		var cur_lock: float = float(st["lock"])
		var prev_fire: float = float(st["last_fire"])
		var want_ang: float = cur_ang
		var has_target: bool = false
		var just_fired: bool = (fire_f > prev_fire + 0.015) or (fire_f >= FLASH_TIME * 0.85)
		if just_fired:
			# 开火瞬间 100% 对齐精确出弹角，彻底杜绝杀伤 T 晶矛/激光炮口侧偏
			cur_ang = raw_aim
			want_ang = raw_aim
			has_target = true
			cur_lock = 1.0
		elif fire_f > 0.02:
			cur_ang = lerp_angle(cur_ang, raw_aim, 0.85)
			want_ang = raw_aim
			has_target = true
		elif fighting and not enemies.is_empty():
			var mode: String = str(tv.get("target_mode", "first"))
			var scan_cd: float = float(st.get("scan_cd", 0.0)) - dt
			var cached_tid: int = int(st.get("target_id", -1))
			var scan_rng: float = float(st.get("scan_rng", -1.0))
			var tgt: Dictionary = {}
			var cached_ok: bool = false
			if cached_tid >= 0 and alive_by_id.has(cached_tid):
				var cand = alive_by_id.get(cached_tid, null)
				if cand is Dictionary and not bool(cand.get("_dead", false)):
					var cpos_v = cand.get("pos", null)
					if cpos_v is Vector2 and scan_rng > 0.0 and (cpos_v as Vector2).distance_squared_to(tpos) <= scan_rng * scan_rng:
						tgt = cand
						cached_ok = true
			# 节流：扫描冷却未到且模式/射程未变时复用缓存目标；缓存目标失效则立刻重扫
			var need_scan: bool = scan_cd <= 0.0 or str(st.get("scan_mode", "")) != mode or scan_rng <= 0.0
			if not need_scan and cached_tid >= 0 and not cached_ok:
				need_scan = true
			if need_scan:
				var td: Dictionary = Data.TOWERS.get(type_key, {})
				var eff_rng: float = float(tv.get("range", td.get("range", 100.0)))
				if has_eff:
					var est = r.game.tower_effective_stats_cached(tv) if has_fast_eff else r.game.tower_effective_stats(tv)
					if est is Dictionary and est.has("range"):
						eff_rng = float(est["range"])
				tgt = _pick_track_target(tv, tpos, eff_rng, type_key, enemies)
				_aim_target_scans += 1
				st["scan_cd"] = AIM_TARGET_SCAN_INTERVAL
				st["scan_mode"] = mode
				st["scan_rng"] = eff_rng
				st["target_id"] = int(tgt.get("id", -1)) if not tgt.is_empty() else -1
			else:
				st["scan_cd"] = maxf(0.0, scan_cd)
			if not tgt.is_empty():
				want_ang = ((tgt["pos"] as Vector2) - tpos).angle()
				has_target = true
		if has_target:
			var turn_spd: float = tower_turn_speed(type_key)
			var diff: float = wrapf(want_ang - cur_ang, -PI, PI)
			var max_step: float = turn_spd * eff_dt
			if absf(diff) <= 0.008 or absf(diff) <= max_step * 0.25:
				cur_ang = want_ang
			else:
				var step: float = clampf(diff * minf(1.0, turn_spd * 0.88 * eff_dt), -max_step, max_step)
				var min_step: float = minf(absf(diff), max_step * 0.42)
				if absf(step) < min_step:
					step = signf(diff) * min_step
				cur_ang = wrapf(cur_ang + step, -PI, PI)
			cur_lock = minf(1.0, cur_lock + dt * 6.5)
		else:
			cur_lock = maxf(0.0, cur_lock - dt * 2.2)
		st["angle"] = cur_ang
		st["lock"] = cur_lock
		st["last_fire"] = fire_f

	if need_prune:
		for k in aim_map.keys():
			if not alive_ids.has(k):
				aim_map.erase(k)


func find_mvp_tower() -> Dictionary:
	if r.game == null:
		return {}
	var towers = r.game.get("towers")
	if not (towers is Array):
		return {}
	var best: Dictionary = {}
	var best_dmg: float = 0.0
	var best_kills: int = 0
	var best_id: int = 0
	for t in towers:
		if not (t is Dictionary):
			continue
		var type_key: String = str(t.get("type", ""))
		var td: Dictionary = Data.TOWERS.get(type_key, {})
		if str(td.get("shape", "")) == "aura":
			continue
		var dmg: float = r._as_num_float(t.get("damage_dealt", 0.0), 0.0)
		if dmg < MVP_CROWN_MIN_DAMAGE:
			continue
		var kills: int = r._as_num_int(t.get("kills", 0), 0)
		var tid: int = r._as_num_int(t.get("id", 0), 0)
		var better: bool = false
		if best.is_empty():
			better = true
		elif dmg > best_dmg + 0.0001:
			better = true
		elif absf(dmg - best_dmg) <= 0.0001:
			if kills > best_kills:
				better = true
			elif kills == best_kills and tid < best_id:
				better = true
		if better:
			best = t
			best_dmg = dmg
			best_kills = kills
			best_id = tid
	return best


func draw_mvp_crown(pos: Vector2) -> void:
	var now: float = r._time
	var cy: float = pos.y + MVP_CROWN_OFFSET_Y + sin(now * 3.0) * 1.0
	var cp := Vector2(pos.x, cy)
	cp.y = maxf(cp.y, Data.FIELD_TOP + 10.0)
	var breath: float = 0.5 + 0.5 * sin(now * 3.4)
	r.draw_circle(cp, 12.5, Color(1.0, 0.76, 0.28, 0.08 + 0.05 * breath))
	r.draw_circle(cp, 8.5, Color(1.0, 0.82, 0.36, 0.10 + 0.06 * breath))
	r.draw_arc(cp, 11.5, 0.0, TAU, 20, Color(1.0, 0.82, 0.36, 0.26 + 0.14 * breath), 1.2, true)
	Data.UI_THEME.draw_icon(r, "crown", cp, 11.0, Color(1.0, 0.84, 0.34, 0.96))
	r.draw_circle(cp + Vector2(-2.1, -2.9), 1.2, Color(1.0, 0.99, 0.90, 0.88))
	r._mvp_crown_pos = cp
	r._mvp_crown_drawn = true


static func target_mode_badge_char(mode: String) -> String:
	match mode:
		"strong":
			return "硬"
		"weak":
			return "残"
		"flying":
			return "空"
		_:
			return ""


func draw_target_badge(pos: Vector2, mode: String) -> void:
	var ch: String = target_mode_badge_char(mode)
	if ch == "" or r._font == null:
		return
	var c = Data.target_priority_color(mode)
	if not (c is Color):
		c = PALETTE.accent
	var cc: Color = c
	var bp: Vector2 = pos + Vector2(12.0, 12.0)
	r.draw_circle(bp, TARGET_BADGE_RADIUS, Color(0.03, 0.07, 0.16, 0.88))
	r.draw_arc(bp, TARGET_BADGE_RADIUS, 0.0, TAU, 20, Color(cc.r, cc.g, cc.b, 0.95), 1.6, true)
	var fs: int = 9
	var tw: float = r._font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var asc: float = r._font.get_ascent(fs)
	var desc: float = r._font.get_descent(fs)
	r.draw_string(r._font, Vector2(bp.x - tw * 0.5, bp.y + (asc - desc) * 0.5), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 1.0, 1.0, 0.96))
	r._target_badges_drawn.append(mode)


func tower_range(t: Dictionary, td: Dictionary) -> float:
	if r.game != null and r.game.has_method("tower_effective_stats"):
		var st = r.game.tower_effective_stats(t)
		if st is Dictionary:
			var rv = st.get("range", null)
			if rv != null:
				return float(rv)
	return float(t.get("range", td.get("range", 100.0)))


func tower_buffed(t: Dictionary) -> bool:
	if r.game != null and r.game.has_method("tower_effective_stats"):
		var st = r.game.tower_effective_stats(t)
		if st is Dictionary:
			return bool(st.get("buffed", false))
	return false


func tower_in_aura(t: Dictionary, _fallback_geometry: bool) -> bool:
	if r.game != null and r.game.has_method("tower_effective_stats"):
		var st = r.game.tower_effective_stats(t)
		if st is Dictionary and st.has("buffed"):
			return bool(st.get("buffed", false))
	return true


func draw_auras(infos: Array) -> Dictionary:
	var buff_map: Dictionary = {}
	var now: float = r._time
	var breath: float = 0.5 + 0.5 * sin(now * AURA_BREATH_SPEED)
	var order: Array = []
	var sel_aura_id: int = -1
	for info in infos:
		if not info["aura"]:
			continue
		if bool(info["is_sel"]):
			sel_aura_id = int(info["id"])
			order.push_front(info)
		else:
			order.append(info)
	if order.is_empty():
		return buff_map
	var lkey: String = "%s|%d|%d|%d" % [r._scene_layout_key(), infos.size(), order.size(), sel_aura_id]
	if aura_links_key != lkey:
		aura_links_cache.clear()
		var total_links: int = 0
		for info in order:
			var aid: int = int(info["id"])
			var pos: Vector2 = info["pos"]
			var rng: float = float(info["range"])
			var rng2: float = (rng + 1.0) * (rng + 1.0)
			var max_keep: int = mini(12, maxi(0, 26 - total_links))
			var cd: Array = []
			var ci: Array = []
			var nkeep: int = 0
			for other in infos:
				if other["aura"]:
					continue
				if bool(other.get("has_eff", false)) and not bool(other.get("buffed", false)):
					continue
				var d: float = pos.distance_squared_to(other["pos"])
				if d > rng2 or d <= 1.0:
					continue
				if nkeep >= max_keep:
					if max_keep <= 0 or d >= float(cd[nkeep - 1]):
						continue
					cd.pop_back()
					ci.pop_back()
					nkeep -= 1
				var j: int = nkeep
				cd.append(d)
				ci.append(other)
				while j > 0 and d < float(cd[j - 1]):
					cd[j] = cd[j - 1]
					ci[j] = ci[j - 1]
					j -= 1
				cd[j] = d
				ci[j] = other
				nkeep += 1
			var entries: Array = []
			for k in range(nkeep):
				var oi: Dictionary = ci[k]
				entries.append([int(oi["id"]), oi["pos"]])
			aura_links_cache[aid] = entries
			total_links += nkeep
		aura_links_key = lkey
	b.begin()
	for info in order:
		var pos: Vector2 = info["pos"]
		var rng: float = float(info["range"])
		var branch: String = info["branch"]
		var tid: int = int(info["id"])
		var hot: bool = bool(info["is_sel"]) or bool(info["hovered"])
		var acol: Color = Color(0.42, 0.95, 0.66) if branch == "haste" else Color(1.0, 0.84, 0.40)
		if branch == "":
			acol = Color(1.0, 0.88, 0.55)
		# 树突细胞全面克制为「生物突触」：常态只留细丝连线 + 信号囊泡点；
		# 仅选中/悬停时显示克制虚线范围圈与极淡底面，彻底移除粗光晕/实线大圈/旋转亮弧/扩散波纹。
		if hot:
			b.disc(pos, rng, _with_a(acol, 0.035))
			var off: float = now * (0.55 if branch == "haste" else -0.32)
			var n: int = 22
			var step: float = TAU / float(n)
			var dash_col: Color = _with_a(acol, 0.92)
			for i in range(n):
				var a0: float = off + float(i) * step
				b.ring_ribbon(pos, rng, a0, a0 + step * 0.55, 3, 1.8, dash_col)
		var entries: Array = aura_links_cache.get(tid, [])
		var link_a: float = (0.34 + 0.24 * breath) if hot else (0.20 + 0.12 * breath)
		var link_col: Color = _with_a(acol, link_a)
		var dot_col: Color = _with_a(acol.lightened(0.32), (0.72 + 0.26 * breath) if hot else (0.56 + 0.28 * breath))
		var halo_col: Color = _with_a(acol, (0.24 + 0.12 * breath) if hot else (0.16 + 0.10 * breath))
		var link_w: float = 2.4 if hot else 1.5
		var dot_r: float = 2.7 if hot else 2.1
		var dots: int = 3 if hot else 2
		for k in range(entries.size()):
			var ent: Array = entries[k]
			var oid: int = int(ent[0])
			var opos: Vector2 = ent[1]
			b.line(pos, opos, link_w, link_col)
			for kk in range(dots):
				var f: float = fposmod(now * 0.75 + float(kk) / float(dots) + float(k) * 0.19, 1.0)
				var dp_l: Vector2 = pos.lerp(opos, f)
				b.disc(dp_l, dot_r * 1.75, halo_col)
				b.disc(dp_l, dot_r, dot_col)
			if not buff_map.has(oid):
				buff_map[oid] = acol
	b.flush(r)
	for info in infos:
		if info["aura"]:
			continue
		var oid2: int = int(info["id"])
		if buff_map.has(oid2):
			continue
		if not bool(info.get("buffed", false)):
			continue
		var opos2: Vector2 = info["pos"]
		var best_col := Color(1.0, 0.84, 0.40)
		var best_d: float = INF
		for ainfo in infos:
			if not ainfo["aura"]:
				continue
			var dd: float = opos2.distance_squared_to(ainfo["pos"])
			if dd < best_d:
				best_d = dd
				best_col = Color(0.42, 0.95, 0.66) if str(ainfo["branch"]) == "haste" else Color(1.0, 0.84, 0.40)
		buff_map[oid2] = best_col
	return buff_map


func draw_towers(state: String) -> void:
	r._mvp_tower_id = -1
	r._mvp_crown_drawn = false
	r._v12_eff_calls = 0
	upgrade_hints_drawn = 0
	var mvp_t: Dictionary = find_mvp_tower()
	var towers = r.game.get("towers")
	if not (towers is Array):
		return
	var sel_id: int = -1
	if r.selected_tower is Dictionary and not r.selected_tower.is_empty():
		sel_id = int(r.selected_tower.get("id", -1))
	var hover_cell := Vector2i(-99, -99)
	var can_hover: bool = (state == "ready" or state == "fighting") and (not bool(r.game.paused) or bool(r.allow_paused_hover)) and r.hover_enabled
	if can_hover:
		hover_cell = Data.pos_to_cell(r.mouse_pos)
	var has_eff: bool = r.game.has_method("tower_effective_stats")
	var has_fast_eff: bool = has_eff and r.game.has_method("ensure_aura_cache") and r.game.has_method("tower_effective_stats_cached")
	if has_fast_eff:
		r.game.ensure_aura_cache()
	var infos: Array = []
	for t in towers:
		if not (t is Dictionary):
			continue
		var type_key: String = str(t.get("type", "neutrophil"))
		if not Data.TOWERS.has(type_key):
			type_key = "neutrophil"
		var td: Dictionary = Data.TOWERS[type_key]
		var branch: String = str(t.get("branch", ""))
		if branch != "" and Data.tower_branch(type_key, branch).is_empty():
			branch = ""
		var pos: Vector2 = t.get("pos", Data.cell_center(Vector2i(0, 0)))
		var tid: int = int(t.get("id", -1))
		var is_sel: bool = (sel_id >= 0 and tid == sel_id)
		var hovered: bool = false
		if can_hover and not is_sel:
			var tc = t.get("cell", null)
			if tc is Vector2i:
				hovered = (tc == hover_cell)
			else:
				hovered = pos.distance_to(r.mouse_pos) < 22.0
		var eff_range: float = float(t.get("range", td.get("range", 100.0)))
		var eff_buffed: bool = false
		if has_eff:
			r._v12_eff_calls += 1
			var st = r.game.tower_effective_stats_cached(t) if has_fast_eff else r.game.tower_effective_stats(t)
			if st is Dictionary:
				var rv = st.get("range", null)
				if rv != null:
					eff_range = float(rv)
				eff_buffed = bool(st.get("buffed", false))
		infos.append({
			"t": t, "type": type_key, "branch": branch, "td": td, "pos": pos,
			"id": tid, "is_sel": is_sel, "hovered": hovered,
			"aura": type_key == "dendritic", "range": eff_range,
			"buffed": eff_buffed, "has_eff": has_eff,
		})
	var buff_map: Dictionary = draw_auras(infos)
	for info in infos:
		if info["aura"]:
			continue
		var bid_t: int = int(info["id"])
		if buff_map.has(bid_t):
			info["buff_col"] = buff_map[bid_t]
	for info in infos:
		if info["is_sel"] and not info["aura"]:
			draw_range(info["pos"], float(info["range"]), info["td"].color, 0.070, true)
	# v19：悬停升级/分支按钮时，在战场叠画「升级后新射程」柔和金色虚线预览圈（光环塔额外标记新纳入的友方塔）
	if r.upgrade_preview_info is Dictionary and not r.upgrade_preview_info.is_empty():
		var up_id: int = int(r.upgrade_preview_info.get("tower_id", -1))
		var up_r: float = float(r.upgrade_preview_info.get("range", 0.0))
		var up_cur: float = float(r.upgrade_preview_info.get("cur_range", 0.0))
		var up_p = r.upgrade_preview_info.get("pos", null)
		var up_c = r.upgrade_preview_info.get("color", Color(1.0, 0.86, 0.36))
		if up_id >= 0 and up_id == sel_id and up_r > 1.0 and up_p is Vector2 and up_c is Color:
			var up_pos: Vector2 = up_p
			if absf(up_r - up_cur) > 2.0:
				draw_range(up_pos, up_r, up_c, 0.032, true)
				if bool(r.upgrade_preview_info.get("is_aura", false)) and up_r > up_cur:
					b.begin()
					var cur2: float = up_cur * up_cur
					var nxt2: float = up_r * up_r
					for oinfo in infos:
						if oinfo["aura"] or int(oinfo["id"]) == up_id:
							continue
						var opos: Vector2 = oinfo["pos"]
						var dd2: float = up_pos.distance_squared_to(opos)
						if dd2 > cur2 and dd2 <= nxt2:
							b.ring(opos, 28.0 + 1.6 * sin(r._time * 6.0), _with_a(up_c, 0.82), true)
							b.line(up_pos, opos, 1.4, _with_a(up_c, 0.36))
					b.flush(r)
	var tsig_parts: int = 0
	for info in infos:
		tower_derive(info)
		tsig_parts = (tsig_parts * 31 + int(info["_tid"]) * 7 + int(info["_level"]) * 3 + (1 if bool(info["_buffed"]) else 0)) & 0x3fffffff
	var tkey: String = "%s|%d|%d" % [r._scene_layout_key(), infos.size(), tsig_parts]
	if static_base_mesh == null or static_top_mesh == null or static_key != tkey:
		var saved_q: int = b.quad_count
		b.begin()
		for info in infos:
			var sp: Vector2 = info["pos"]
			var lvs: float = float(info["_lv_scale"])
			# 双层生物贴地接触阴影：外层柔和环境遮蔽扩散影 + 内层紧实核心接触影（随等级体量放大加深）
			b.ellipse(sp + Vector2(1.5, 6.5 * lvs), 22.0 * lvs, 10.5 * lvs, Color(0.0, 0.008, 0.024, 0.28))
			b.ellipse(sp + Vector2(1.0, 4.5 * lvs), 15.0 * lvs, 7.0 * lvs, Color(0.0, 0.005, 0.018, 0.44))
		static_base_mesh = b.finish_static(static_base_mesh)
		b.begin()
		var bar_col := Color(0.02, 0.05, 0.08, 0.72)
		for info in infos:
			var tp: Vector2 = info["pos"]
			var lv: int = int(info["_level"])
			var acc: Color = info["td"].accent
			var py: float = tp.y + 22.0 + float(lv - 1) * 3.0
			var bw: float = float(lv) * 8.0 + 4.0
			b.rect(Rect2(tp.x - bw * 0.5, py - 3.2, bw, 6.4), bar_col)
			for i in range(lv):
				var px: float = tp.x - float(lv - 1) * 4.0 + float(i) * 8.0
				var pc: Color = PALETTE.gold if lv >= 3 else acc
				b.disc(Vector2(px, py), 2.3, pc)
		static_top_mesh = b.finish_static(static_top_mesh)
		static_key = tkey
		b.quad_count = saved_q
	if static_base_mesh.get_surface_count() > 0:
		r.draw_mesh(static_base_mesh, b.shape_atlas)
	b.begin()
	for info in infos:
		draw_tower_base(info, true)
	b.flush(r)
	var groups: Array = []
	var gmap: Dictionary = {}
	for info in infos:
		var gk: String = "%s|%s|%d" % [str(info["type"]), str(info["branch"]), int(info["_level"])]
		if not gmap.has(gk):
			gmap[gk] = groups.size()
			groups.append([])
		var gl: Array = groups[int(gmap[gk])]
		gl.append(info)
	for g in groups:
		var ga: Array = g
		var first_info: Dictionary = ga[0]
		var gtex: Texture2D = r._tower_evo_tex(str(first_info["type"]), str(first_info["branch"]), int(first_info["_level"]))
		if gtex != null:
			var fn: int = Data.UI_THEME.sheet_frame_count(gtex)
			var fw: float = float(gtex.get_width()) / float(maxi(fn, 1))
			var fh: float = float(gtex.get_height())
			for info in ga:
				draw_tower_sprite_tex(info, gtex, fn, fw, fh)
		else:
			for info in ga:
				draw_tower_sprite(info)
	if static_top_mesh.get_surface_count() > 0:
		r.draw_mesh(static_top_mesh, b.shape_atlas)
	b.begin()
	for info in infos:
		draw_tower_top(info, true, state)
	b.flush(r)
	for info in infos:
		draw_tower_badge(info)
	var now: float = r._time
	var breath: float = 0.5 + 0.5 * sin(now * AURA_BREATH_SPEED)
	b.begin()
	for info in infos:
		if info["aura"]:
			continue
		var tid2: int = int(info["id"])
		if not buff_map.has(tid2):
			continue
		var bcol: Color = buff_map[tid2]
		var pos2: Vector2 = info["pos"]
		var by: float = clampf(pos2.y - 30.0 - 1.5 * sin(now * 4.0 + float(tid2) * 0.7), Data.FIELD_TOP + 12.0, Data.FIELD_BOTTOM - 12.0)
		b.tri(Vector2(pos2.x, by - 6.0), Vector2(pos2.x - 5.2, by + 1.0), Vector2(pos2.x + 5.2, by + 1.0), _with_a(bcol, 0.58 + 0.36 * breath))
		b.line(Vector2(pos2.x, by + 3.1), Vector2(pos2.x, by + 4.3), 3.2, _with_a(bcol, 0.50 + 0.38 * breath))
	b.flush(r)
	if not mvp_t.is_empty():
		var mpos = mvp_t.get("pos", null)
		if mpos is Vector2:
			r._mvp_tower_id = r._as_num_int(mvp_t.get("id", -1), -1)
			draw_mvp_crown(mpos)


func draw_one_tower(info: Dictionary) -> void:
	upgrade_hints_drawn = 0
	tower_derive(info)
	b.begin()
	draw_tower_base(info)
	b.flush(r)
	draw_tower_sprite(info)
	b.begin()
	draw_tower_top(info)
	b.flush(r)
	draw_tower_badge(info)


func tower_derive(info: Dictionary) -> void:
	var t: Dictionary = info["t"]
	var type_key: String = info["type"]
	var branch: String = info["branch"]
	var td: Dictionary = info["td"]
	var base_col: Color = td.color
	var accent: Color = td.accent
	var raw_aim: float = float(t.get("aim_angle", 0.0))
	var level: int = clampi(int(t.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	var fire: float = clampf(float(t.get("fire_flash", 0.0)) / FLASH_TIME, 0.0, 1.0)
	var tid: int = int(t.get("id", 0))
	var rotates: bool = tower_rotates(type_key)
	var vis_aim: float = raw_aim
	var lock: float = 0.0
	var aim_st = r._tower_aim.get(tid, null)
	if rotates and aim_st is Dictionary:
		vis_aim = float(aim_st.get("angle", raw_aim))
		lock = clampf(float(aim_st.get("lock", 0.0)), 0.0, 1.0)
	if rotates and fire > 0.0:
		lock = maxf(lock, fire)
	var aim: float = vis_aim
	var now: float = r._time
	var phase: float = now * 1.7 + float(tid) * 0.93
	# 彻底去掉外圈假光环后，把视觉空间还给 3D 细胞本体：Lv.1 0.96 / Lv.2 1.12 / Lv.3 1.28
	var lv_scale: float = 0.96 + 0.16 * float(level - 1)
	var breath: float = 0.5 + 0.5 * sin(now * AURA_BREATH_SPEED)
	var buffed: bool = info.has("buff_col")
	var buff_col: Color = info.get("buff_col", Color(1.0, 0.84, 0.40))
	if buffed:
		var bk: float = 0.10 + 0.20 * breath
		base_col = base_col.lerp(buff_col.lightened(0.55), bk)
		accent = accent.lerp(Color(1.0, 1.0, 1.0), 0.05 + 0.15 * breath)
	var sc: float = lv_scale * (1.0 + 0.035 * sin(phase) + 0.11 * fire + (0.035 * breath if buffed else 0.0))
	var mem: Dictionary = r._tower_mem.get(tid, {})
	var up: float = float(mem.get("up", 0.0))
	info["_level"] = level
	info["_aim"] = aim
	info["_rotates"] = rotates
	info["_lock"] = lock
	info["_fire"] = fire
	info["_tid"] = tid
	info["_phase"] = phase
	info["_lv_scale"] = lv_scale
	info["_breath"] = breath
	info["_buffed"] = buffed
	info["_buff_col"] = buff_col
	info["_base_col"] = base_col
	info["_accent"] = accent
	info["_sc"] = sc
	info["_mem"] = mem
	info["_up"] = up
	info["_uk"] = clampf(up / 0.7, 0.0, 1.0)
	var bk_c: String = "%s|%s" % [type_key, branch]
	var bc_pack: Array
	if bcol_cache.has(bk_c):
		bc_pack = bcol_cache[bk_c]
	else:
		var bc0: Color = r._branch_color(type_key, branch)
		bc_pack = [bc0, bc0.lightened(0.15), bc0.lightened(0.25), bc0.lightened(0.30), bc0.lightened(0.35), bc0.lightened(0.45)]
		bcol_cache[bk_c] = bc_pack
	info["_bcol"] = bc_pack[0]
	info["_bcol_pack"] = bc_pack
	info["_holo_col"] = accent.lerp(base_col, 0.35)
	info["_holo_glow_col"] = accent.lerp(base_col, 0.45)
	info["_glow_k"] = 0.5 + 0.5 * sin(phase * 0.9)
	var kick_max: float = 0.0
	if str(td.get("shape", "")) != "aura":
		match type_key:
			"killer_t":
				kick_max = 4.8
			"macrophage":
				kick_max = 3.4
			"nk":
				kick_max = 2.6
			"plasma":
				kick_max = 2.4
			"neutrophil":
				kick_max = 2.2
			_:
				kick_max = 0.0
	var kick: float = kick_max * fire * fire
	var rec_ang: float = vis_aim if (aim_st is Dictionary) else raw_aim
	info["_recoil"] = Vector2(-cos(rec_ang), -sin(rec_ang)) * kick
	var lean_px: float = (2.8 * lv_scale * lock * (1.0 - fire)) if rotates else 0.0
	info["_lean"] = Vector2(cos(vis_aim), sin(vis_aim)) * lean_px


func draw_tower_base(info: Dictionary, skip_static: bool = false) -> void:
	var pos: Vector2 = info["pos"]
	var hovered: bool = info["hovered"]
	var accent: Color = info["_accent"]
	var up: float = float(info["_up"])
	var uk: float = float(info["_uk"])
	var now: float = r._time

	if not skip_static:
		# 单塔独立绘制（含回退）时的双层生物贴地接触阴影，与静态批处理保持完全一致
		var lvs: float = float(info["_lv_scale"])
		b.ellipse(pos + Vector2(1.5, 6.5 * lvs), 22.0 * lvs, 10.5 * lvs, Color(0.0, 0.008, 0.024, 0.28))
		b.ellipse(pos + Vector2(1.0, 4.5 * lvs), 15.0 * lvs, 7.0 * lvs, Color(0.0, 0.005, 0.018, 0.44))
	# 升级瞬间短暂上升脉冲（唯一保留的塔脚光效）
	var mem: Dictionary = info.get("_mem", {})
	if up > 0.0:
		var uy: float = -22.0 * (1.0 - uk)
		var ucol = mem.get("col", info["_bcol"])
		if not (ucol is Color):
			ucol = accent
		b.ring(pos + Vector2(0.0, uy), 28.0 + 10.0 * (1.0 - uk), Color(1.0, 0.85, 0.40, 0.8 * uk), false)
		b.ring(pos + Vector2(0.0, uy * 0.5), 22.0 + 6.0 * (1.0 - uk), _with_a(ucol, 0.7 * uk), false)
	# 悬停时极克制细线指示（不刺眼）
	if hovered:
		b.ring(pos, 29.0 + 1.5 * sin(now * 5.0), _with_a(accent, 0.35), false)


func draw_tower_sprite_tex(info: Dictionary, ttex: Texture2D, fn: int, fw: float, fh: float) -> void:
	var pos: Vector2 = info["pos"]
	var lean: Vector2 = info.get("_lean", Vector2.ZERO)
	var recoil: Vector2 = info.get("_recoil", Vector2.ZERO)
	var pos_r: Vector2 = pos + lean + recoil
	var tid: int = int(info["_tid"])
	var sc: float = float(info["_sc"])
	var fire: float = float(info["_fire"])
	var breath: float = float(info["_breath"])
	var phase: float = float(info["_phase"])
	var buffed: bool = bool(info["_buffed"])
	var uk: float = float(info["_uk"])
	var rotates: bool = bool(info.get("_rotates", false))
	var aim: float = float(info.get("_aim", 0.0))
	var lock: float = float(info.get("_lock", 0.0))
	var fidx: int = int(floor(r._time * V8_TOWER_FPS + float(tid) * 1.37))
	var bright: float = 1.0 + 0.55 * fire
	var mod_col := Color(bright, bright, bright, 1.0)
	var now: float = r._time
	var ov_t: float = r._as_num_float(r.game.get("overdrive_timer"), 0.0) if r.game != null else 0.0
	var ov_on: bool = ov_t > 0.0
	if buffed:
		# 增益时仅温和提亮细胞本体（不再在细胞外叠光环）
		mod_col = mod_col.lerp(Color(1.22, 1.12, 0.90, 1.0), 0.16 + 0.10 * breath)
	if ov_on:
		# 免疫过载：全塔本体温和高频暖金生命力微提亮（不画大光圈）
		mod_col = mod_col.lerp(Color(1.26, 1.12, 0.78, 1.0), 0.16 + 0.08 * sin(now * 10.0))
	if uk > 0.0:
		var white_k: float = pow(uk, 1.6) * 0.62
		mod_col = mod_col.lerp(Color(1.9, 1.82, 1.55, 1.0), white_k)
	# 活体细胞有机呼吸 + 趋化极化伸展 + 顺炮轴弹性挤压回弹（保留 100% 真细胞软弹质感！）
	var sinp: float = sin(phase + (now * 2.1 if ov_on else 0.0))
	var sx: float = sc * (1.0 + 0.028 * sinp)
	var sy: float = sc * (1.0 - 0.022 * sinp)
	if rotates:
		# 趋化锁定：胞体沿瞄准方向微微拉长前探；开火瞬间沿炮轴向内挤压、横向微鼓
		var reach_k: float = lock * (1.0 - 0.65 * fire)
		sx *= 1.0 + 0.095 * reach_k
		sy *= 1.0 - 0.060 * reach_k
		if fire > 0.0:
			sx *= 1.0 - 0.11 * fire
			sy *= 1.0 + 0.09 * fire
	elif fire > 0.0:
		sx *= 1.0 + 0.10 * fire
		sy *= 1.0 - 0.06 * fire
	var w: float = V8_TOWER_SPRITE_SIZE * sx
	var h: float = V8_TOWER_SPRITE_SIZE * sy
	if rotates and absf(aim) > 0.0001:
		r._set_local(pos_r, aim, Vector2.ONE)
		var dest_r := Rect2(-w * 0.5, -h * 0.5, w, h)
		if fn <= 1:
			r.draw_texture_rect(ttex, dest_r, false, mod_col)
		else:
			var idx_r: int = posmod(fidx, fn)
			r.draw_texture_rect_region(ttex, dest_r, Rect2(fw * float(idx_r), 0.0, fw, fh), mod_col)
		r._reset_local()
	else:
		var dest := Rect2(pos_r.x - w * 0.5, pos_r.y - h * 0.5, w, h)
		if fn <= 1:
			r.draw_texture_rect(ttex, dest, false, mod_col)
		else:
			var idx: int = posmod(fidx, fn)
			r.draw_texture_rect_region(ttex, dest, Rect2(fw * float(idx), 0.0, fw, fh), mod_col)


func draw_tower_sprite(info: Dictionary) -> void:
	var type_key: String = info["type"]
	var branch: String = info["branch"]
	var pos: Vector2 = info["pos"]
	var accent: Color = info["_accent"]
	var base_col: Color = info["_base_col"]
	var aim: float = float(info["_aim"])
	var level: int = int(info["_level"])
	var fire: float = float(info["_fire"])
	var phase: float = float(info["_phase"])
	var sc: float = float(info["_sc"])
	var ttex: Texture2D = r._tower_evo_tex(type_key, branch, level)
	if ttex != null:
		var fn: int = Data.UI_THEME.sheet_frame_count(ttex)
		draw_tower_sprite_tex(info, ttex, fn, float(ttex.get_width()) / float(maxi(fn, 1)), float(ttex.get_height()))
	else:
		var pos_r: Vector2 = pos + (info.get("_recoil", Vector2.ZERO) as Vector2)
		r._set_local(pos_r, 0.0, Vector2(sc, sc))
		r._draw_tower_body(type_key, branch, level, aim, base_col, accent, fire, phase, 1.0)
		r._reset_local()


func _tower_min_upgrade_cost(t: Dictionary) -> int:
	if t.is_empty():
		return -1
	var type_key: String = str(t.get("type", ""))
	if not Data.TOWERS.has(type_key):
		return -1
	var lvl: int = int(t.get("level", 1))
	if lvl >= Data.MAX_TOWER_LEVEL:
		return -1
	if lvl == 1:
		var branches: Array = Data.TOWERS[type_key].get("branches", [])
		var best: int = -1
		for br in branches:
			if not (br is Dictionary):
				continue
			var bkey: String = str(br.get("key", ""))
			var c: int = -1
			if r.game != null and r.game.has_method("tower_upgrade_cost"):
				var v = r.game.tower_upgrade_cost(t, bkey)
				if v is int or v is float:
					c = int(v)
			if c <= 0:
				var uc = br.get("upgrade_cost", [])
				if uc is Array and uc.size() > 0:
					c = int(uc[0])
			if c > 0 and (best < 0 or c < best):
				best = c
		return best
	if lvl == 2:
		var c2: int = -1
		if r.game != null and r.game.has_method("tower_upgrade_cost"):
			var v2 = r.game.tower_upgrade_cost(t)
			if v2 is int or v2 is float:
				c2 = int(v2)
		if c2 <= 0:
			var bdef: Dictionary = Data.tower_branch(type_key, str(t.get("branch", "")))
			if not bdef.is_empty():
				var uc2 = bdef.get("upgrade_cost", [])
				if uc2 is Array and uc2.size() > 1:
					c2 = int(uc2[1])
		return c2 if c2 > 0 else -1
	return -1


func draw_tower_top(info: Dictionary, skip_static: bool = false, state: String = "") -> void:
	var pos: Vector2 = info["pos"]
	var td: Dictionary = info["td"]
	var accent: Color = info["_accent"]
	var base_col: Color = info["_base_col"]
	var aim: float = float(info["_aim"])
	var level: int = int(info["_level"])
	var fire: float = float(info["_fire"])
	var lv_scale: float = float(info["_lv_scale"])
	var is_sel: bool = info["is_sel"]
	var up: float = float(info["_up"])
	var uk: float = float(info["_uk"])
	var now: float = r._time
	if up > 0.0:
		var wg := Color(1.0, 0.95, 0.80)
		var fl_in: float = pow(uk, 2.0)
		b.disc(pos, 30.0 + 16.0 * (1.0 - uk), _with_a(wg, 0.28 * fl_in))
		b.disc(pos, 21.0 + 9.0 * (1.0 - uk), Color(1.0, 1.0, 1.0, 0.34 * fl_in))
		b.ring(pos, 30.0 + 16.0 * (1.0 - uk), _with_a(wg, 0.85 * fl_in), true)
		b.ring(pos, 20.0 + 24.0 * (1.0 - uk), Color(1.0, 1.0, 1.0, 0.55 * fl_in), false)
		for i in range(4):
			var fa2: float = float(i) * PI * 0.25 + PI * 0.25
			var fdv := Vector2(cos(fa2), sin(fa2))
			var flen: float = (28.0 + 16.0 * (1.0 - uk)) * fl_in
			b.line(pos - fdv * flen, pos + fdv * flen, 2.0, _with_a(wg, 0.55 * fl_in))
	# 索敌激活时的极克制「前缘免疫突触亮锋」：紧贴转动中的细胞前缘弧面（静置时 0 残留、同批 0 额外 DC）
	var rotates: bool = bool(info.get("_rotates", false))
	var lock: float = float(info.get("_lock", 0.0))
	var type_key: String = str(info.get("type", "neutrophil"))
	if rotates and (lock > 0.04 or fire > 0.04):
		var adir_l := Vector2(cos(aim), sin(aim))
		var pos_vis: Vector2 = pos + (info.get("_lean", Vector2.ZERO) as Vector2) + (info.get("_recoil", Vector2.ZERO) as Vector2)
		var rim_r: float = tower_muzzle_radius(type_key, lv_scale)
		var syn_k: float = clampf(maxf(lock, fire), 0.0, 1.0)
		var scol: Color = info["_bcol"].lerp(accent, 0.45).lightened(0.18)
		# 前缘双层柔光肌动蛋白弧（紧贴细胞膜边缘，随炮台平滑扫过目标方向）
		b.ring_ribbon(pos_vis, rim_r, aim - 0.60, aim + 0.60, 6, 4.0, _with_a(scol, 0.15 * syn_k))
		b.ring_ribbon(pos_vis, rim_r + 0.4, aim - 0.44, aim + 0.44, 5, 1.7, _with_a(scol.lightened(0.25), (0.44 + 0.24 * fire) * syn_k))
		# 前缘胞吐顶点聚光微珠 + 微细趋化尖芒（一眼看出细胞正盯向何方）
		var tip_p: Vector2 = pos_vis + adir_l * (rim_r + 1.2)
		b.disc(tip_p, 3.8 + 1.2 * fire, _with_a(scol, 0.24 * syn_k))
		b.diamond(tip_p + adir_l * 1.8, adir_l, 4.8 + 2.4 * fire, 1.7 + 0.6 * fire, _with_a(scol.lightened(0.32), (0.62 + 0.28 * fire) * syn_k))
		b.disc(tip_p, 1.6, Color(1.0, 1.0, 1.0, (0.68 + 0.24 * fire) * syn_k))
	# 仅在真实开火瞬间显示枪口闪光；静置/待机时塔身周边 100% 干净无漂浮圆点
	if str(td.get("shape", "")) != "aura" and fire > 0.06:
		var adir := Vector2(cos(aim), sin(aim))
		var pos_m: Vector2 = pos + (info.get("_lean", Vector2.ZERO) as Vector2) + (info.get("_recoil", Vector2.ZERO) as Vector2)
		var mp: Vector2 = pos_m + adir * (tower_muzzle_radius(type_key, lv_scale) + 2.2 * fire)
		var mcol: Color = accent.lerp(base_col, 0.25).lightened(0.2)
		b.disc(mp, 4.2 + 2.8 * fire, Color(mcol.r, mcol.g, mcol.b, 0.24 + 0.28 * fire))
		b.disc(mp, 2.0 + 1.2 * fire, Color(1.0, 1.0, 1.0, 0.78))
		var wk: Color = Color(1.0, 1.0, 1.0, 0.88 * fire)
		b.diamond(mp + adir * (3.5 * fire), adir, 7.0 + 7.0 * fire, 2.2 + 2.4 * fire, _with_a(mcol.lightened(0.25), 0.85 * fire))
		b.diamond(mp + adir * (2.0 * fire), adir, 4.0 + 4.0 * fire, 1.2 + 1.2 * fire, wk)
		var mperp := Vector2(-adir.y, adir.x)
		var cross_l: float = 6.5 + 5.0 * fire
		b.line(mp - mperp * cross_l, mp + mperp * cross_l, 1.8 + 1.2 * fire, _with_a(mcol.lightened(0.35), 0.75 * fire))
		b.line(mp - adir * 2.0, mp + adir * (5.0 + 4.0 * fire), 1.6, wk)
		b.ring_ribbon(mp, 5.2 + 3.0 * fire, aim - 0.9, aim + 0.9, 4, 1.3, _with_a(mcol, 0.55))
	if not skip_static:
		var py: float = pos.y + 22.0 + float(level - 1) * 3.0
		var bw: float = float(level) * 8.0 + 4.0
		b.rect(Rect2(pos.x - bw * 0.5, py - 3.2, bw, 6.4), Color(0.02, 0.05, 0.08, 0.72))
		for i in range(level):
			var px: float = pos.x - float(level - 1) * 4.0 + float(i) * 8.0
			var pc: Color = PALETTE.gold if level >= 3 else accent
			b.disc(Vector2(px, py), 2.3, pc)
	if is_sel:
		# 简洁细致的单环选中圈（去掉绕行科幻圆点）
		var pr: float = 31.0 + 1.2 * sin(now * 4.5)
		b.ring(pos, pr, _with_a(accent, 0.72), false)
	# 可升级塔克制小提示：仅在 ready/fighting、未满级且金币足够时，于塔身左下角画一枚精致上升徽记（同批 0 额外 DC）
	if (state == "ready" or state == "fighting") and level < Data.MAX_TOWER_LEVEL and r.game != null:
		var min_cost: int = _tower_min_upgrade_cost(info["t"])
		if min_cost > 0 and r._as_num_int(r.game.get("gold"), 0) >= min_cost:
			var tid_h: int = int(info["_tid"])
			var up_p: Vector2 = pos + Vector2(-13.5, 11.5 + sin(now * 3.6 + float(tid_h) * 0.8) * 0.9)
			var ring_c: Color = Color(0.28, 0.94, 0.72, 0.85) if level <= 1 else Color(1.0, 0.84, 0.36, 0.90)
			b.disc(up_p, 5.2, Color(0.02, 0.06, 0.12, 0.82))
			b.ring(up_p, 5.2, ring_c, true)
			b.tri(up_p + Vector2(0.0, -2.1), up_p + Vector2(-2.6, 2.1), up_p + Vector2(2.6, 2.1), ring_c)
			upgrade_hints_drawn += 1


func draw_tower_badge(info: Dictionary) -> void:
	var t: Dictionary = info["t"]
	var tmode: String = str(t.get("target_mode", "first"))
	if str(Data.TOWERS.get(info["type"], {}).get("shape", "")) != "aura" and tmode != "first":
		draw_target_badge(info["pos"], tmode)


func draw_range(center: Vector2, radius: float, col: Color, fill_alpha: float, dash: bool) -> void:
	if radius <= 1.0:
		return
	b.begin()
	b.disc(center, radius, _with_a(col, fill_alpha))
	b.ring_ribbon(center, radius, 0.0, TAU, 44, 10.0, _with_a(col, 0.17))
	if dash:
		var n: int = 28
		var off: float = r._time * 0.5
		var step: float = TAU / float(n)
		var dc: Color = _with_a(col, 0.95)
		for i in range(n):
			var a0: float = off + float(i) * step
			b.ring_ribbon(center, radius, a0, a0 + step * 0.55, 2, 2.4, dc)
	else:
		b.ring_ribbon(center, radius, 0.0, TAU, 44, 2.0, _with_a(col, 0.78))
	b.flush(r)
