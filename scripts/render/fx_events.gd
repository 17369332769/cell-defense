extends RefCounted
## 战斗事件特效派发器：响应 game 发出的 shot/hit/kill/splash/boss_skill/upgrade/combo 等事件，
## 写入 renderer 的粒子/光束/波纹/飘字/震屏/预警状态容器。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE

const VIEW_W := 1152.0
const MAX_PARTICLES := 700
const MAX_FLOATERS := 64
const MAX_BEAMS := 64
const MAX_RINGS := 64

const SHAKE_HEAVY_AMP := 1.8
const SHAKE_HEAVY_DUR := 0.08
const SHAKE_EXECUTE_AMP := 3.8
const SHAKE_EXECUTE_DUR := 0.14
const SHAKE_LEAK_AMP := 5.0
const SHAKE_LEAK_DUR := 0.25
const SHAKE_BOSS_SUMMON_AMP := 6.2
const SHAKE_BOSS_SUMMON_DUR := 0.30
const SHAKE_BOSS_SPAWN_AMP := 6.5
const SHAKE_BOSS_SPAWN_DUR := 0.32
const SHAKE_BOSS_ENRAGE_AMP := 7.2
const SHAKE_BOSS_ENRAGE_DUR := 0.35
const SHAKE_BOSS_KILL_AMP := 9.0
const SHAKE_BOSS_KILL_DUR := 0.42
const EXECUTE_MAGENTA := Color(1.0, 0.28, 0.72, 1.0)
const EXECUTE_AMBER := Color(1.0, 0.80, 0.34, 1.0)
const COMBO_CYAN := Color(0.36, 0.95, 1.0, 1.0)
const BOSS_PULSE_MAGENTA := Color(1.0, 0.34, 0.72, 1.0)
const BOSS_PULSE_GOLD := Color(1.0, 0.80, 0.38, 1.0)
const BOSS_PULSE_RADIUS := 520.0

var r  # host Renderer (Node2D)


func setup(host) -> void:
	r = host


static func combo_milestone_text(combo: int, mult: float) -> String:
	var label: String = str(Data.combo_tier_label(combo))
	if label == "":
		label = "×" + str(snappedf(mult, 0.01))
	return "%d 连击! %s" % [combo, label]


static func branch_color(type_key: String, branch: String) -> Color:
	match branch:
		"burst":
			return Color(0.55, 0.88, 1.0)
		"laser":
			return Color(0.55, 0.95, 1.0)
		"pool":
			return Color(0.72, 0.95, 0.32)
		"toxin":
			return Color(0.82, 0.96, 0.42)
		"storm":
			return Color(0.86, 0.62, 1.0)
		"weaken":
			return Color(1.0, 0.58, 0.84)
		"execute":
			return Color(1.0, 0.42, 0.42)
		"rail":
			return Color(0.62, 1.0, 0.86)
		"flame":
			return Color(1.0, 0.55, 0.22)
		"frost":
			return Color(0.62, 0.90, 1.0)
		"empower":
			return Color(1.0, 0.86, 0.42)
		"haste":
			return Color(0.42, 0.95, 0.66)
	var td: Dictionary = Data.TOWERS.get(type_key, {})
	var c = td.get("color", Color(0.6, 0.85, 1.0))
	return c if c is Color else Color(0.6, 0.85, 1.0)


static func _debris_shape_for_kind(kind_name: String) -> String:
	match kind_name:
		"virus", "shield", "phage", "boss":
			return "shard"
		"bacteria", "splitter":
			return "glob"
		"spore", "aerosol":
			return "dust"
		"sprinter":
			return "drop"
		_:
			return ""


func on_event(kind: String, data: Dictionary) -> void:
	if data == null:
		data = {}
	match kind:
		"shot":
			_event_shot(data)
		"splash":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var radius: float = float(data.get("radius", 58.0))
			var branch: String = str(data.get("branch", ""))
			var col: Color = data.get("color", Color(1.0, 0.62, 0.25))
			match branch:
				"pool":
					var acid := Color(0.68, 0.95, 0.28)
					add_ring(pos, 8.0, radius, acid, 0.36, 5.5, "splash")
					add_ring(pos, 4.0, radius * 0.8, acid.lightened(0.3), 0.26, 3.0, "fill")
					spawn_burst(pos, acid, 12, 60.0, 190.0, 1.8, 4.0, 0.28, 0.55, true, 160.0, 1.8)
					spawn_burst(pos, acid.lightened(0.35), 5, 30.0, 110.0, 1.4, 2.8, 0.22, 0.45, false, 100.0, 2.0)
				"toxin":
					var tc := Color(0.78, 0.96, 0.38)
					add_ring(pos, 10.0, radius, tc, 0.55, 4.0, "toxin")
					add_ring(pos, 4.0, radius * 0.7, tc.lightened(0.2), 0.35, 2.5, "fill")
					spawn_burst(pos, tc, 14, 20.0, 80.0, 3.0, 6.5, 0.45, 0.9, false, -30.0, 1.2)
					spawn_burst(pos, tc.lightened(0.3), 6, 40.0, 120.0, 1.4, 2.6, 0.25, 0.5, false, 0.0, 1.6)
				_:
					add_ring(pos, 8.0, radius, col, 0.34, 6.0, "splash")
					add_ring(pos, 4.0, radius * 0.8, col.lightened(0.35), 0.24, 3.0, "fill")
					spawn_burst(pos, col, 10, 50.0, 170.0, 1.6, 3.6, 0.22, 0.5, false, 60.0, 2.0)
					spawn_burst(pos, col.lightened(0.4), 4, 30.0, 100.0, 1.2, 2.4, 0.2, 0.4, false, 40.0, 2.0)
		"hit":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var amount: float = float(data.get("amount", 0.0))
			var col: Color = data.get("color", Color(1.0, 0.95, 0.85))
			if not (col is Color):
				col = Color(1.0, 0.95, 0.85)
			var is_execute: bool = bool(data.get("execute", false))
			var is_heavy: bool = bool(data.get("heavy", false))
			var txt: String = str(int(round(amount)))
			var big: bool = amount >= 40.0 or is_heavy or is_execute
			var c: Color = col.lerp(Color(1.0, 1.0, 1.0), 0.35)
			var fsize: int = 24 if is_execute else (22 if big else 16)
			var dm_mode: String = str(r.damage_number_mode)
			if dm_mode == "all" or (dm_mode == "heavy" and big):
				add_floater(pos + Vector2(randf_range(-7.0, 7.0), -6.0), txt, c, fsize, 0.62, -36.0, randf_range(-10.0, 10.0))
			if is_execute:
				_hit_execute_fx(pos, col)
			elif is_heavy:
				_hit_heavy_fx(pos, col)
			else:
				_hit_feedback(pos, c)
		"combo_milestone":
			var cpos: Vector2 = data.get("pos", Vector2.ZERO)
			var combo: int = int(data.get("combo", 0))
			var mult: float = float(data.get("mult", Data.combo_score_mult(combo)))
			_combo_milestone_fx(cpos, combo, mult)
		"target_mode":
			var tmpos: Vector2 = data.get("pos", Vector2.ZERO)
			var tmode: String = str(data.get("mode", "first"))
			_target_mode_fx(tmpos, tmode)
		"kill":
			_event_kill(data)
		"leak":
			var leak: int = int(data.get("leak", 1))
			add_shake(SHAKE_LEAK_AMP, SHAKE_LEAK_DUR)
			r._hurt_t = maxf(r._hurt_t, 0.3)
			var op: Vector2 = r._exit_center(r._get_map())
			add_ring(op, 10.0, 52.0, Color(1.0, 0.32, 0.36), 0.4, 6.0, "ring")
			add_ring(op, 5.0, 34.0, Color(1.0, 0.8, 0.8), 0.25, 3.0, "fill")
			spawn_burst(op, Color(1.0, 0.3, 0.35), 16, 60.0, 220.0, 2.0, 4.5, 0.3, 0.6, true, 40.0, 2.0)
			add_floater(op + Vector2(-4.0, -36.0), "-%d" % leak, Color(1.0, 0.38, 0.42), 22, 0.9, -40.0, 0.0)
		"shield_break":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			add_shake(2.2, 0.12)
			add_ring(pos, 8.0, 40.0, Color(0.45, 0.88, 1.0), 0.36, 4.0, "shield")
			add_ring(pos, 4.0, 26.0, Color(0.86, 0.98, 1.0), 0.26, 2.5, "ring")
			spawn_burst(pos, Color(0.55, 0.92, 1.0), 16, 70.0, 220.0, 1.8, 3.8, 0.25, 0.5, true, 40.0, 1.8)
			spawn_burst(pos, Color(0.90, 0.99, 1.0), 8, 40.0, 140.0, 1.4, 2.6, 0.2, 0.4, false, 20.0, 2.0)
			spawn_ring_particles(pos, Color(0.70, 0.96, 1.0), 6, 12.0, 120.0, 220.0, 3.0, 4.6, 0.24, 0.45, "shard")
		"split":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var col: Color = Color(0.30, 0.90, 0.66)
			add_ring(pos + Vector2(-7.0, -1.5), 4.0, 26.0, col, 0.38, 2.6, "split")
			add_ring(pos + Vector2(7.0, 1.5), 4.0, 24.0, col.lightened(0.3), 0.34, 2.2, "split")
			spawn_burst(pos, col, 8, 40.0, 130.0, 1.6, 3.2, 0.25, 0.5, false, 20.0, 2.0)
			spawn_burst(pos, col.lightened(0.4), 5, 25.0, 90.0, 2.0, 4.0, 0.22, 0.45, false, -20.0, 1.6)
		"boss_skill":
			_event_boss_skill(data)
		"place":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var type_key: String = str(data.get("type", "neutrophil"))
			var td: Dictionary = Data.TOWERS.get(type_key, {})
			var col: Color = td.get("color", Color(0.4, 0.85, 1.0))
			var accent: Color = td.get("accent", Color(0.85, 0.96, 1.0))
			add_ring(pos, 8.0, 44.0, col, 0.5, 4.0, "ring")
			add_ring(pos, 4.0, 30.0, accent, 0.35, 2.5, "ring")
			spawn_burst(pos, col, 10, 40.0, 140.0, 1.5, 3.2, 0.3, 0.6, false, -20.0, 2.0)
			spawn_burst(pos, accent, 5, 30.0, 100.0, 1.2, 2.4, 0.25, 0.5, false, -30.0, 2.0)
		"upgrade":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var type_key: String = str(data.get("type", "neutrophil"))
			var level: int = int(data.get("level", 1))
			var branch: String = str(data.get("branch", ""))
			var bcol: Color = branch_color(type_key, branch)
			add_ring(pos, 12.0, 46.0, PALETTE.gold, 0.55, 4.5, "ring")
			add_ring(pos, 8.0, 36.0, bcol, 0.45, 3.0, "ring")
			spawn_burst(pos, PALETTE.gold, 10, 30.0, 110.0, 1.5, 3.2, 0.4, 0.8, false, -90.0, 1.2)
			spawn_burst(pos, bcol, 8, 20.0, 80.0, 1.2, 2.4, 0.35, 0.7, false, -70.0, 1.2)
			add_floater(pos + Vector2(0.0, -30.0), "Lv.%d" % level, PALETTE.gold, 17, 0.8, -32.0, 0.0)
			if r.game != null and r.game.towers is Array:
				for tw in r.game.towers:
					if tw is Dictionary:
						var tp: Vector2 = tw.get("pos", Vector2.INF)
						if tp.distance_to(pos) < 3.0:
							r._tower_mem[int(tw.get("id", -1))] = {"up": 0.7, "col": bcol}
							break
		"sell":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var type_key: String = str(data.get("type", "neutrophil"))
			var refund: int = int(data.get("refund", 0))
			var td: Dictionary = Data.TOWERS.get(type_key, {})
			var col: Color = td.get("color", Color(0.6, 0.8, 1.0))
			add_ring(pos, 8.0, 40.0, col, 0.4, 3.5, "ring")
			spawn_burst(pos, col, 12, 40.0, 150.0, 1.5, 3.4, 0.3, 0.6, false, -10.0, 2.2)
			spawn_burst(pos, PALETTE.gold, 6, 30.0, 110.0, 1.4, 2.8, 0.3, 0.55, false, -30.0, 2.0)
			add_floater(pos + Vector2(0.0, -22.0), "+%d" % refund, PALETTE.gold, 17, 0.8, -36.0, 0.0)
		"wave_start":
			r._pulse_t = 0.55
			r._pulse_col = Color(0.35, 0.85, 0.95)
		"early_bonus":
			var amount: int = int(data.get("amount", 0))
			add_floater(Vector2(576.0, _next_banner_floater_y(96.0)), "+%d 金" % amount, PALETTE.gold, 20, 1.0, -26.0, 0.0)
		"boss_spawn":
			var map: Dictionary = r._get_map()
			var ec: Vector2 = r._entry_center(map)
			var dp: Vector2 = data.get("pos", ec)
			if dp.x >= 0.0 and dp.x <= VIEW_W and dp.y >= Data.FIELD_TOP and dp.y <= Data.FIELD_BOTTOM:
				ec = dp
			r._alarm_t = 0.95
			add_shake(SHAKE_BOSS_SPAWN_AMP, SHAKE_BOSS_SPAWN_DUR)
			var sp_col := Color(1.0, 0.28, 0.32)
			var sp_mid := Color(1.0, 0.52, 0.40)
			var sp_hi := Color(1.0, 0.82, 0.42)
			var sp_fill := Color(1.0, 0.84, 0.55)
			var sp_p1 := Color(1.0, 0.36, 0.28)
			var sp_p2 := Color(1.0, 0.84, 0.42)
			var svk: String = str(data.get("variant", ""))
			var svd: Dictionary = Data.boss_variant_def(svk) if svk != "" else {}
			if not svd.is_empty():
				var svc = svd.get("color", sp_col)
				if svc is Color:
					sp_col = svc
					sp_mid = svc.lerp(Color(1.0, 1.0, 1.0), 0.28)
					sp_p1 = svc
				var sva = svd.get("accent", sp_hi)
				if sva is Color:
					sp_hi = sva
					sp_fill = sva.lerp(Color(1.0, 1.0, 1.0), 0.35)
					sp_p2 = sva
			add_ring(ec, 10.0, 50.0, sp_col, 0.55, 5.5, "ring")
			add_ring(ec, 8.0, 74.0, sp_mid, 0.75, 3.6, "ring")
			add_ring(ec, 6.0, 98.0, sp_hi, 0.95, 2.6, "ring")
			add_ring(ec, 4.0, 40.0, sp_fill, 0.36, 3.2, "fill")
			spawn_burst(ec, sp_p1, 22, 70.0, 240.0, 2.0, 4.6, 0.35, 0.75, true, 50.0, 1.8)
			spawn_burst(ec, sp_p2, 14, 40.0, 170.0, 1.8, 3.4, 0.40, 0.85, false, 30.0, 1.6)
		"wave_clear":
			r._pulse_t = 0.45
			r._pulse_col = Color(0.45, 0.95, 0.72)
			add_ring(r._exit_center(r._get_map()), 16.0, 78.0, Color(0.45, 0.95, 0.72), 0.6, 3.0, "ring")
		"won":
			r._won_t = 2.2
			add_shake(4.0, 0.3)
			var op: Vector2 = r._exit_center(r._get_map())
			add_ring(op, 10.0, 96.0, Color(1.0, 0.85, 0.4), 0.9, 5.0, "ring")
			add_ring(op, 6.0, 64.0, Color(0.45, 0.95, 0.72), 0.7, 3.0, "ring")
			spawn_burst(op, PALETTE.gold, 26, 50.0, 200.0, 2.0, 4.5, 0.5, 1.1, false, -70.0, 1.2)
			spawn_burst(op, Color(0.45, 0.95, 0.72), 14, 40.0, 160.0, 1.6, 3.4, 0.45, 0.9, false, -50.0, 1.4)
		"lost":
			add_shake(9.0, 0.45)
			var op: Vector2 = r._exit_center(r._get_map())
			add_ring(op, 12.0, 104.0, Color(1.0, 0.25, 0.3), 0.8, 6.0, "ring")
			add_ring(op, 8.0, 64.0, Color(1.0, 0.6, 0.6), 0.5, 3.5, "ring")
			spawn_burst(op, Color(1.0, 0.28, 0.34), 34, 60.0, 260.0, 2.0, 5.5, 0.4, 1.0, true, 60.0, 1.8)
			spawn_burst(op, Color(0.25, 0.05, 0.08), 14, 30.0, 140.0, 2.0, 4.5, 0.4, 0.9, false, 50.0, 1.6)
		"skill_cast":
			_event_skill_cast(data)
		"restart":
			r._reset_fx()
		_:
			pass


func _event_shot(data: Dictionary) -> void:
	var type_key: String = str(data.get("type", "neutrophil"))
	var branch: String = str(data.get("branch", ""))
	var shape: String = str(data.get("shape", "single"))
	var from: Vector2 = data.get("from", Vector2.ZERO)
	var targets_val = data.get("targets", [])
	if not (targets_val is Array):
		return
	var targets: Array = targets_val
	if targets.is_empty():
		return
	var col = data.get("color", Color(0.6, 0.9, 1.0))
	if not (col is Color):
		col = Color(0.6, 0.9, 1.0)
	var dur: float = 0.14
	match shape:
		"single":
			dur = 0.12
		"laser":
			dur = 0.13
		"rail":
			dur = 0.24
		"chain":
			dur = 0.24
		"splash":
			dur = 0.14
		"sniper":
			dur = 0.22
		"cone":
			dur = 0.20
		_:
			dur = 0.15
	if shape == "rail":
		add_shake(2.4, 0.13)
	if r._beams.size() >= MAX_BEAMS:
		r._beams.pop_front()
	r._beams.append({
		"type": type_key,
		"branch": branch,
		"level": clampi(int(data.get("level", 1)), 1, Data.MAX_TOWER_LEVEL),
		"shape": shape,
		"from": from,
		"targets": targets.duplicate(),
		"col": col,
		"t": 0.0,
		"dur": dur,
		"burst": int(data.get("burst", 1)),
		"cone_deg": float(data.get("cone_deg", 60.0)),
		"seed": r._fx_seq,
	})
	r._fx_seq += 1
	var muzzle_col: Color = col
	if shape == "splash":
		if branch == "pool":
			muzzle_col = Color(0.70, 0.95, 0.30)
		elif branch == "toxin":
			muzzle_col = Color(0.80, 0.96, 0.40)
	elif shape == "cone":
		if branch == "flame":
			muzzle_col = Color(1.0, 0.58, 0.22)
		elif branch == "frost":
			muzzle_col = Color(0.68, 0.92, 1.0)
	elif branch == "weaken":
		muzzle_col = Color(1.0, 0.58, 0.84)
	elif branch == "execute":
		muzzle_col = Color(1.0, 0.42, 0.42)
	if shape == "cone":
		var tgt0 = targets[0]
		var cdir := Vector2.RIGHT
		var clen: float = 0.0
		if tgt0 is Vector2:
			var tv0: Vector2 = tgt0
			var d0: Vector2 = tv0 - from
			clen = d0.length()
			if clen > 0.5:
				cdir = d0 / clen
		var midp: Vector2 = from + cdir * clen * 0.60
		if branch == "flame":
			spawn_burst(midp, Color(1.0, 0.62, 0.24), 8, 20.0, 80.0, 1.6, 3.0, 0.35, 0.7, false, -70.0, 1.3)
			spawn_burst(midp, Color(1.0, 0.88, 0.45), 4, 15.0, 60.0, 1.2, 2.2, 0.25, 0.5, false, -50.0, 1.5)
		elif branch == "frost":
			spawn_burst(midp, Color(0.78, 0.95, 1.0), 9, 20.0, 75.0, 1.6, 3.0, 0.4, 0.85, false, 22.0, 1.2)
			spawn_burst(midp, Color(1.0, 1.0, 1.0), 5, 10.0, 50.0, 1.2, 2.2, 0.3, 0.6, false, 10.0, 1.4)
		else:
			spawn_burst(midp, col.lightened(0.25), 7, 30.0, 110.0, 1.6, 3.0, 0.25, 0.5, false, 10.0, 1.8)
		spawn_burst(from + cdir * 16.0, muzzle_col.lightened(0.25), 3, 30.0, 90.0, 1.2, 2.4, 0.14, 0.26, false, 0.0, 2.0)
		return
	var muzzle_p: Vector2 = from
	var first_t = targets[0]
	if first_t is Vector2:
		var md: Vector2 = (first_t as Vector2) - from
		var mlen: float = md.length()
		if mlen > 4.0:
			var lv_s: float = 0.96 + 0.16 * float(clampi(int(data.get("level", 1)), 1, Data.MAX_TOWER_LEVEL) - 1)
			muzzle_p = from + (md / mlen) * minf(20.5 * lv_s, mlen * 0.38)
	spawn_burst(muzzle_p, muzzle_col.lightened(0.25), 2, 30.0, 90.0, 1.0, 2.2, 0.12, 0.22, false, 0.0, 2.0)


func _nearest_enemy_kind(pos: Vector2) -> String:
	if r.game == null:
		return ""
	var en = r.game.get("enemies")
	if not (en is Array):
		return ""
	var best_d: float = 900.0
	var best_kind: String = ""
	for e in en:
		if not (e is Dictionary):
			continue
		var ep = e.get("pos", null)
		if not (ep is Vector2):
			continue
		var d: float = pos.distance_squared_to(ep)
		var rr: float = float(e.get("radius", 12.0)) + 14.0
		if d <= rr * rr and d < best_d:
			best_d = d
			best_kind = str(e.get("kind", ""))
	return best_kind


func _hit_feedback(pos: Vector2, c: Color) -> void:
	if r._particles.size() >= 500:
		return
	var kind_name: String = _nearest_enemy_kind(pos)
	match kind_name:
		"virus", "phage":
			spawn_burst(pos, c, 3, 40.0, 120.0, 1.4, 2.4, 0.14, 0.28, false, 30.0, 2.0, "shard")
		"shield":
			spawn_burst(pos, Color(0.74, 0.95, 1.0, c.a), 3, 45.0, 130.0, 1.6, 2.6, 0.16, 0.30, false, 24.0, 2.0, "shard")
		"bacteria", "splitter":
			spawn_burst(pos, c, 3, 30.0, 95.0, 1.6, 2.8, 0.18, 0.34, false, 90.0, 2.2, "glob")
		"spore", "aerosol":
			spawn_burst(pos, c, 3, 18.0, 65.0, 1.6, 2.8, 0.24, 0.42, false, -12.0, 1.6, "dust")
		"sprinter":
			spawn_burst(pos, c, 2, 50.0, 140.0, 1.2, 2.2, 0.12, 0.24, true, 0.0, 2.2)
		"boss":
			spawn_burst(pos, c, 3, 50.0, 150.0, 1.8, 3.0, 0.16, 0.32, false, 20.0, 1.8, "shard")
		_:
			spawn_burst(pos, c, 2, 30.0, 90.0, 1.0, 2.2, 0.12, 0.24, true, 0.0, 2.0)


func _hit_heavy_fx(pos: Vector2, col: Color) -> void:
	var bright: Color = col.lerp(Color(1.0, 1.0, 1.0), 0.55)
	var shape: String = _debris_shape_for_kind(_nearest_enemy_kind(pos))
	spawn_burst(pos, bright, 6, 150.0, 330.0, 1.8, 3.2, 0.16, 0.32, true, 20.0, 1.8, shape)
	spawn_burst(pos, Color(1.0, 1.0, 1.0), 4, 90.0, 220.0, 1.2, 2.2, 0.12, 0.24, false, 0.0, 1.8)
	add_ring(pos, 6.0, 30.0, bright, 0.24, 3.2, "ring")
	add_shake(SHAKE_HEAVY_AMP, SHAKE_HEAVY_DUR)


func _hit_execute_fx(pos: Vector2, col: Color) -> void:
	add_ring(pos, 8.0, 66.0, EXECUTE_MAGENTA, 0.42, 5.5, "ring")
	add_ring(pos, 5.0, 44.0, EXECUTE_AMBER, 0.32, 3.8, "ring")
	add_ring(pos, 4.0, 28.0, Color(1.0, 0.92, 0.72), 0.22, 2.6, "fill")
	var slash_col: Color = col.lerp(EXECUTE_AMBER, 0.55).lightened(0.25)
	spawn_burst(pos, slash_col, 8, 180.0, 380.0, 4.2, 6.2, 0.22, 0.42, false, 0.0, 2.4, "slash")
	spawn_burst(pos, EXECUTE_MAGENTA.lightened(0.2), 4, 120.0, 260.0, 2.0, 3.4, 0.20, 0.36, true, 0.0, 2.4)
	spawn_burst(pos, Color(1.0, 0.95, 0.82), 4, 80.0, 200.0, 1.4, 2.4, 0.18, 0.30, false, 0.0, 2.0)
	if str(r.damage_number_mode) != "off":
		add_floater(pos + Vector2(0.0, -30.0), "处决!", EXECUTE_AMBER, 28, 1.05, -42.0, 0.0)
	add_shake(SHAKE_EXECUTE_AMP, SHAKE_EXECUTE_DUR)


func _combo_milestone_fx(pos: Vector2, combo: int, mult: float) -> void:
	var gold: Color = PALETTE.gold
	var text: String = combo_milestone_text(combo, mult)
	var p: Vector2 = pos + Vector2(0.0, -34.0)
	add_floater(p + Vector2(1.4, 1.6), text, COMBO_CYAN, 26, 1.15, -30.0, 0.0)
	add_floater(p, text, gold, 26, 1.15, -30.0, 0.0)
	add_ring(pos, 10.0, 92.0, COMBO_CYAN, 0.55, 4.5, "combo")
	add_ring(pos, 6.0, 64.0, gold, 0.45, 3.2, "ring")
	spawn_ring_particles(pos, COMBO_CYAN, 14, 26.0, 70.0, 170.0, 1.6, 3.0, 0.34, 0.62)
	spawn_ring_particles(pos, gold, 10, 20.0, 50.0, 130.0, 1.4, 2.6, 0.30, 0.56)


func spawn_ring_particles(center: Vector2, col: Color, count: int, radius: float, spd_min: float, spd_max: float, size_min: float, size_max: float, life_min: float, life_max: float, shape: String = "") -> void:
	for i in range(count):
		if r._particles.size() >= MAX_PARTICLES:
			break
		var ang: float = TAU * float(i) / float(maxi(count, 1)) + randf_range(-0.12, 0.12)
		var dir := Vector2(cos(ang), sin(ang))
		var lf: float = randf_range(life_min, life_max)
		r._particles.append({
			"p": center + dir * radius * randf_range(0.86, 1.04),
			"v": dir * randf_range(spd_min, spd_max),
			"life": lf, "max": lf,
			"size": randf_range(size_min, size_max),
			"col": col, "grav": 0.0, "damp": 2.4, "streak": true, "shape": shape,
		})


func _target_mode_fx(pos: Vector2, mode: String) -> void:
	var c = Data.target_priority_color(mode)
	if not (c is Color):
		c = PALETTE.accent
	var cc: Color = c
	add_ring(pos, 8.0, 46.0, cc, 0.42, 4.0, "ring")
	add_ring(pos, 4.0, 30.0, cc.lightened(0.35), 0.30, 2.4, "fill")
	add_floater(pos + Vector2(0.0, -30.0), "目标: " + Data.target_priority_name(mode), cc.lightened(0.18), 16, 0.9, -34.0, 0.0)


func _event_kill(data: Dictionary) -> void:
	var pos: Vector2 = data.get("pos", Vector2.ZERO)
	var kind_name: String = str(data.get("kind", "virus"))
	var reward: int = int(data.get("reward", 0))
	var def: Dictionary = Data.ENEMIES.get(kind_name, {})
	if def.is_empty():
		def = Data.ENEMIES["boss"] if kind_name == "boss" else Data.ENEMIES["virus"]
	var col = def.get("color", Color(1.0, 0.5, 0.5))
	if not (col is Color):
		col = Color(1.0, 0.5, 0.5)
	var accent = def.get("accent", Color(1.0, 0.9, 0.9))
	if not (accent is Color):
		accent = Color(1.0, 0.9, 0.9)
	var is_boss: bool = kind_name == "boss" or bool(def.get("is_boss", false))
	var rad: float = float(def.get("radius", 12.0))
	if is_boss:
		add_shake(SHAKE_BOSS_KILL_AMP, SHAKE_BOSS_KILL_DUR)
		var kcol: Color = col
		var kacc: Color = accent
		var kvname: String = ""
		var kvkey: String = str(data.get("variant", ""))
		var kvdef: Dictionary = Data.boss_variant_def(kvkey) if kvkey != "" else {}
		if not kvdef.is_empty():
			var kvc = kvdef.get("color", kcol)
			var kva = kvdef.get("accent", kacc)
			if kvc is Color:
				kcol = kvc
			if kva is Color:
				kacc = kva
			kvname = str(kvdef.get("name", ""))
		add_ring(pos, 10.0, 64.0, kcol, 0.50, 6.0, "ring")
		add_ring(pos, 14.0, 104.0, kcol, 0.68, 5.0, "ring")
		add_ring(pos, 8.0, 84.0, kacc, 0.52, 3.6, "ring")
		add_ring(pos, 6.0, 56.0, kacc.lerp(Color(1.0, 0.92, 0.65), 0.5), 0.36, 4.0, "fill")
		spawn_burst(pos, kcol, 16, 70.0, 260.0, 2.0, 5.0, 0.45, 1.0, true, 40.0, 1.8)
		spawn_burst(pos, kacc, 18, 60.0, 230.0, 2.0, 4.4, 0.50, 1.10, false, 30.0, 1.6, "shard")
		spawn_burst(pos, kacc.lerp(Color(1.0, 0.70, 0.34), 0.5), 14, 40.0, 180.0, 1.6, 3.4, 0.35, 0.75, false, -30.0, 1.4, "dust")
		spawn_burst(pos, Color(1.0, 0.95, 0.80), 10, 50.0, 190.0, 1.8, 3.4, 0.25, 0.55, true, 0.0, 2.0)
		var ktxt: String = ("%s 击破  +%d 金" % [kvname, reward]) if kvname != "" else ("首领击破  +%d 金" % reward)
		add_death_burst(pos, maxf(rad, 24.0), kcol, kacc, true)
		add_floater(pos + Vector2(0.0, -26.0), ktxt, PALETTE.gold, 24, 1.5, -30.0, 0.0)
		return

	add_death_burst(pos, rad, col, accent, false)
	match kind_name:
		"virus":
			spawn_burst(pos, accent, 10, 60.0, 210.0, 1.8, 3.4, 0.28, 0.58, false, 60.0, 1.9, "shard")
			spawn_burst(pos, col, 6, 45.0, 170.0, 1.4, 2.8, 0.24, 0.48, true, 30.0, 2.0)
			add_ring(pos, 6.0, rad * 2.3, col, 0.28, 2.6, "ring")
		"bacteria":
			spawn_burst(pos, col, 11, 40.0, 150.0, 1.8, 3.8, 0.32, 0.62, false, 150.0, 2.2, "glob")
			spawn_burst(pos, accent, 5, 30.0, 110.0, 1.4, 2.6, 0.26, 0.50, false, 120.0, 2.0, "drop")
			add_ring(pos, 6.0, rad * 2.0, col, 0.26, 2.4, "split")
		"spore":
			spawn_burst(pos, col.lightened(0.15), 12, 14.0, 70.0, 2.4, 4.2, 0.40, 0.85, false, -16.0, 1.4, "dust")
			spawn_burst(pos, accent, 6, 10.0, 50.0, 1.6, 3.0, 0.35, 0.70, false, -22.0, 1.2, "dust")
			add_ring(pos, 4.0, rad * 1.9, accent, 0.26, 1.8, "ring")
		"sprinter":
			spawn_burst(pos, col, 9, 70.0, 220.0, 1.6, 3.0, 0.18, 0.36, true, 0.0, 2.4)
			spawn_burst(pos, accent, 5, 40.0, 130.0, 1.4, 2.4, 0.20, 0.38, false, 60.0, 2.0, "drop")
			add_ring(pos, 5.0, rad * 2.1, col, 0.24, 2.2, "ring")
		"shield":
			spawn_burst(pos, Color(0.72, 0.95, 1.0), 13, 70.0, 230.0, 1.8, 3.6, 0.34, 0.68, false, 70.0, 1.8, "shard")
			spawn_burst(pos, Color(0.92, 0.99, 1.0), 5, 40.0, 140.0, 1.4, 2.4, 0.22, 0.42, true, 20.0, 2.0)
			add_ring(pos, 6.0, 34.0, Color(0.45, 0.88, 1.0), 0.32, 3.0, "shield")
		"splitter":
			spawn_burst(pos, col, 12, 35.0, 140.0, 2.0, 4.0, 0.34, 0.68, false, 110.0, 2.0, "glob")
			spawn_burst(pos, accent, 6, 25.0, 100.0, 1.4, 2.8, 0.28, 0.52, false, 80.0, 2.0, "drop")
			add_ring(pos + Vector2(-7.0, -1.5), 4.0, 26.0, col, 0.38, 2.6, "split")
			add_ring(pos + Vector2(7.0, 1.5), 4.0, 24.0, accent, 0.34, 2.2, "split")
		"aerosol":
			spawn_burst(pos, col.lightened(0.2), 10, 18.0, 85.0, 2.2, 4.0, 0.36, 0.75, false, -24.0, 1.3, "dust")
			spawn_burst(pos, accent, 4, 35.0, 110.0, 1.4, 2.6, 0.26, 0.48, false, 50.0, 1.8, "drop")
			add_ring(pos, 4.0, rad * 2.0, col, 0.26, 2.0, "ring")
		"phage":
			spawn_burst(pos, accent, 9, 60.0, 200.0, 1.8, 3.4, 0.28, 0.56, false, 40.0, 1.8, "shard")
			spawn_burst(pos, col, 5, 40.0, 150.0, 1.4, 2.6, 0.20, 0.40, true, 10.0, 2.0)
			add_ring(pos, 5.0, 28.0, col, 0.30, 2.4, "ring")
		_:
			spawn_burst(pos, col, 8, 45.0, 160.0, 1.6, 3.2, 0.26, 0.52, false, 40.0, 2.0, _debris_shape_for_kind(kind_name))
			spawn_burst(pos, accent, 4, 30.0, 110.0, 1.2, 2.4, 0.22, 0.42, false, 20.0, 2.0)
			add_ring(pos, 5.0, rad * 2.0, col, 0.28, 2.4, "ring")
	add_floater(pos + Vector2(0.0, -14.0), "+%d" % reward, PALETTE.gold, 15, 0.75, -34.0, 0.0)


func add_death_burst(pos: Vector2, rad: float, col: Color, accent: Color, is_boss: bool) -> void:
	if r._death_bursts.size() >= 48:
		r._death_bursts.pop_front()
	r._fx_seq += 1
	r._death_bursts.append({
		"pos": pos,
		"r": maxf(rad, 8.0),
		"col": col,
		"accent": accent,
		"is_boss": is_boss,
		"t": 0.0,
		"dur": 0.30 if is_boss else 0.18,
		"seed": float(r._fx_seq % 37) * 0.87,
	})


func add_telegraph(pos: Vector2, radius: float, dur: float, col: Color) -> void:
	if r._telegraphs.size() >= 16:
		r._telegraphs.pop_front()
	r._telegraphs.append({"pos": pos, "r": maxf(radius, 10.0), "t": 0.0, "dur": maxf(dur, 0.2), "col": col})


func start_boss_fx(kind: String, pos: Vector2, col: Color, dim_dur: float, warp_dur: float) -> void:
	r._boss_fx_kind = kind
	r._boss_fx_pos = pos
	r._boss_fx_col = col
	r._boss_fx_dur = maxf(dim_dur, 0.05)
	r._boss_fx_t = r._boss_fx_dur
	r._warp_dur = maxf(warp_dur, 0.05)
	r._warp_t = r._warp_dur
	r._warp_pos = pos
	r._warp_col = col


func _event_boss_skill(data: Dictionary) -> void:
	var skill: String = str(data.get("skill", ""))
	var pos: Vector2 = data.get("pos", Vector2.ZERO)
	if pos == Vector2.ZERO:
		pos = r._exit_center(r._get_map())
	var bvkey: String = str(data.get("variant", ""))
	var bvdef: Dictionary = Data.boss_variant_def(bvkey) if bvkey != "" else {}
	var pulse_c1: Color = BOSS_PULSE_MAGENTA
	var pulse_c2: Color = BOSS_PULSE_GOLD
	if not bvdef.is_empty():
		var pv1 = bvdef.get("color", pulse_c1)
		var pv2 = bvdef.get("accent", pulse_c2)
		if pv1 is Color:
			pulse_c1 = pv1
		if pv2 is Color:
			pulse_c2 = pv2
	add_ring(pos, 18.0, BOSS_PULSE_RADIUS, pulse_c1, 0.72, 6.0, "pulse")
	add_ring(pos, 10.0, BOSS_PULSE_RADIUS - 90.0, pulse_c2, 0.58, 4.2, "pulse")
	match skill:
		"summon":
			var scol := Color(1.0, 0.52, 0.26)
			start_boss_fx("summon", pos, scol, 0.42, 0.50)
			add_telegraph(pos, 64.0, 0.65, scol)
			for k in range(3):
				var ang: float = r._time * 0.6 + float(k) * TAU / 3.0
				add_telegraph(pos + Vector2(cos(ang), sin(ang)) * 48.0, 17.0, 0.65, Color(1.0, 0.78, 0.42))
			add_ring(pos, 10.0, 76.0, scol, 0.62, 5.0, "ring")
			add_ring(pos, 6.0, 52.0, Color(1.0, 0.76, 0.36), 0.46, 3.2, "ring")
			add_shake(SHAKE_BOSS_SUMMON_AMP, SHAKE_BOSS_SUMMON_DUR)
			spawn_burst(pos, scol, 14, 40.0, 160.0, 1.8, 3.8, 0.32, 0.68, true, 30.0, 1.8)
			spawn_burst(pos, Color(1.0, 0.85, 0.45), 7, 25.0, 100.0, 1.5, 2.8, 0.28, 0.58, false, 10.0, 1.6, "shard")
		"enrage":
			var ecol := Color(1.0, 0.28, 0.24)
			start_boss_fx("enrage", pos, ecol, 0.55, 0.62)
			add_ring(pos, 14.0, 126.0, ecol, 0.58, 6.5, "ring")
			add_ring(pos, 8.0, 80.0, Color(1.0, 0.52, 0.26), 0.44, 3.8, "ring")
			add_ring(pos, 6.0, 56.0, Color(1.0, 0.82, 0.45), 0.32, 3.4, "fill")
			add_ring(pos, 22.0, 170.0, ecol, 0.62, 3.0, "warp")
			add_shake(SHAKE_BOSS_ENRAGE_AMP, SHAKE_BOSS_ENRAGE_DUR)
			r._alarm_t = maxf(r._alarm_t, 0.65)
			spawn_burst(pos, ecol, 18, 60.0, 240.0, 2.0, 4.6, 0.30, 0.68, true, 40.0, 1.8)
			spawn_burst(pos, Color(1.0, 0.62, 0.30), 9, 30.0, 140.0, 1.6, 3.2, 0.30, 0.62, false, 20.0, 1.8, "shard")
		"shield_pulse":
			var sh_c := Color(0.56, 0.92, 1.0)
			var sh_a := Color(0.86, 0.99, 1.0)
			if not bvdef.is_empty():
				var sva2 = bvdef.get("accent", sh_a)
				if sva2 is Color:
					sh_a = sva2
			add_ring(pos, 12.0, 88.0, sh_c, 0.56, 5.5, "shield")
			add_ring(pos, 8.0, 66.0, sh_a, 0.48, 3.6, "ring")
			add_ring(pos, 6.0, 46.0, sh_a.lerp(Color(1.0, 1.0, 1.0), 0.4), 0.34, 2.6, "fill")
			spawn_ring_particles(pos, Color(0.62, 0.95, 1.0), 12, 14.0, 80.0, 180.0, 2.0, 3.4, 0.30, 0.55, "shard")
			add_shake(3.0, 0.16)
			add_floater(pos + Vector2(0.0, -34.0), "护盾再生!", sh_a, 20, 0.95, -34.0, 0.0)
		"death_burst":
			var dg_c := Color(0.30, 0.90, 0.56)
			var dg_a := Color(0.78, 1.0, 0.40)
			if not bvdef.is_empty():
				var dvc = bvdef.get("color", dg_c)
				var dva = bvdef.get("accent", dg_a)
				if dvc is Color:
					dg_c = dvc
				if dva is Color:
					dg_a = dva
			add_ring(pos, 12.0, 78.0, dg_c, 0.55, 5.5, "split")
			add_ring(pos, 8.0, 62.0, dg_a, 0.50, 4.0, "toxin")
			spawn_burst(pos, dg_c, 8, 30.0, 130.0, 2.4, 4.4, 0.35, 0.75, false, -20.0, 1.4, "dust")
			spawn_burst(pos, dg_a, 6, 35.0, 140.0, 2.2, 3.8, 0.30, 0.60, false, 90.0, 1.8, "glob")
			add_shake(3.4, 0.18)
			add_floater(pos + Vector2(0.0, -34.0), "母体裂解!", dg_a, 20, 0.95, -34.0, 0.0)
		_:
			pass


func _event_skill_cast(data: Dictionary) -> void:
	var key: String = str(data.get("key", data.get("skill", "")))
	var center := Vector2(576.0, 308.0)
	match key:
		"cryo_pulse":
			# 低温细胞因子：清透冰青双波纹 + 24 冰晶闪粒 + 克制冰青边光
			var ice := Color(0.35, 0.90, 1.0)
			add_ring(center, 24.0, 580.0, ice, 0.85, 6.0, "pulse")
			add_ring(center, 16.0, 460.0, Color(0.72, 0.97, 1.0), 0.66, 4.0, "pulse")
			spawn_ring_particles(center, Color(0.62, 0.94, 1.0), 24, 36.0, 90.0, 240.0, 2.0, 3.6, 0.35, 0.7, "shard")
			add_shake(3.5, 0.18)
			add_floater(Vector2(576.0, _next_banner_floater_y(96.0)), "低温脉冲 · 全场破盾减速", Color(0.62, 0.95, 1.0), 20, 1.35, -22.0, 0.0)
			r._pulse_t = 0.38
			r._pulse_col = Color(0.32, 0.88, 1.0)
		"overdrive":
			# 免疫过载：暖金扩散波纹 + 克制暖金边光
			add_ring(center, 24.0, 580.0, Color(1.0, 0.80, 0.28), 0.78, 5.5, "pulse")
			add_shake(3.0, 0.16)
			add_floater(Vector2(576.0, _next_banner_floater_y(96.0)), "免疫过载 · 5秒全塔爆发", Color(1.0, 0.88, 0.48), 20, 1.35, -22.0, 0.0)
			r._pulse_t = 0.42
			r._pulse_col = Color(1.0, 0.78, 0.26)
		_:
			pass


func _next_banner_floater_y(base_y: float) -> float:
	var y: float = base_y
	for _step in range(4):
		var clash: bool = false
		for f in r._floaters:
			var fp: Vector2 = f.get("pos", Vector2.ZERO)
			if absf(fp.x - 576.0) < 40.0 and absf(fp.y - y) < 24.0:
				clash = true
				break
		if not clash:
			break
		y += 28.0
	return y


func add_shake(amp: float, dur: float) -> void:
	var remaining: float = maxf(0.0, r._shake_dur - r._shake_t)
	if remaining <= 0.02 or amp >= r._shake_amp:
		r._shake_amp = amp
		r._shake_dur = dur
		r._shake_t = 0.0


func add_ring(pos: Vector2, r0: float, r1: float, col: Color, dur: float, width: float = 3.0, kind: String = "ring") -> void:
	if r._rings.size() >= MAX_RINGS:
		r._rings.pop_front()
	r._rings.append({
		"pos": pos, "r0": r0, "r1": r1, "col": col,
		"t": 0.0, "dur": maxf(dur, 0.05), "w": width, "kind": kind,
	})


func add_floater(pos: Vector2, text: String, col: Color, size: int = 16, dur: float = 0.7, vy: float = -36.0, vx: float = 0.0) -> void:
	if r._floaters.size() >= MAX_FLOATERS:
		r._floaters.pop_front()
	var base_tw: float = 0.0
	if r._font != null:
		var twk: String = "%s|%d" % [text, size]
		if r._tw_cache.has(twk):
			base_tw = float(r._tw_cache[twk])
		else:
			if r._tw_cache.size() >= 512:
				r._tw_cache.clear()
			base_tw = r._font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			r._tw_cache[twk] = base_tw
	r._floaters.append({
		"pos": pos, "text": text, "col": col, "size": size,
		"t": 0.0, "dur": maxf(dur, 0.1), "v": Vector2(vx, vy), "base_tw": base_tw,
	})


func spawn_burst(pos: Vector2, col: Color, count: int, spd_min: float, spd_max: float, size_min: float, size_max: float, life_min: float, life_max: float, streak: bool = false, gravity: float = 0.0, damp: float = 2.0, shape: String = "") -> void:
	if col.a <= 0.0:
		col.a = 1.0
	for _i in range(count):
		if r._particles.size() >= MAX_PARTICLES:
			break
		var ang: float = randf() * TAU
		var spd: float = randf_range(spd_min, spd_max)
		var lf: float = randf_range(life_min, life_max)
		r._particles.append({
			"p": pos + Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0)),
			"v": Vector2(cos(ang), sin(ang)) * spd,
			"life": lf, "max": lf,
			"size": randf_range(size_min, size_max),
			"col": col, "grav": gravity, "damp": damp, "streak": streak, "shape": shape,
		})
