extends RefCounted
## 战斗特效渲染图层：冲击波环、全 12 分支攻击光束/扇面/闪电/抛物弹、多材质粒子与伤害飘字。

var r  # host Renderer (Node2D)
var b  # BatchCanvas


func setup(host) -> void:
	r = host
	b = host._batch


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


func draw_rings() -> void:
	if r._rings.is_empty() and r._death_bursts.is_empty():
		return
	var now: float = r._time
	# 多环同屏时大面积实心圆盘降透（保留清晰锐利边缘细环）
	var ring_dim: float = clampf(8.0 / maxf(float(r._rings.size()), 8.0), 0.28, 1.0)
	b.begin()
	# 细胞裂解死亡瞬间残影（与冲击波同批绘制，0 额外 DrawCall）
	for db in r._death_bursts:
		var dur_d: float = maxf(float(db["dur"]), 0.01)
		var kd: float = clampf(float(db["t"]) / dur_d, 0.0, 1.0)
		var ed: float = 1.0 - pow(1.0 - kd, 2.6)
		var dp: Vector2 = db["pos"]
		var dr: float = float(db["r"])
		var dcol: Color = db["col"]
		var dacc: Color = db["accent"]
		var is_b: bool = bool(db["is_boss"])
		var sd: float = float(db["seed"])
		var fade_d: float = (1.0 - kd) * (1.0 - 0.3 * kd)
		# 1. 初瞬膨胀闪白膜核（裂解爆破感）
		if kd < 0.45:
			var fk: float = 1.0 - kd / 0.45
			var flash_r: float = dr * (0.95 + 0.55 * (1.0 - fk))
			b.disc(dp, flash_r, Color(1.0, 0.98, 0.94, fk * fk * (0.62 if is_b else 0.48)))
			b.disc(dp, flash_r * 1.28, Color(dacc.r, dacc.g, dacc.b, fk * 0.32))
		# 2. 破裂细胞膜瓣向外崩解飞散
		var petals: int = 8 if is_b else 6
		var spread: float = dr * (0.35 + (1.55 if is_b else 1.25) * ed)
		var psize: float = dr * (0.42 if is_b else 0.46) * (1.0 - 0.68 * kd)
		for pi in range(petals):
			var pa: float = sd + float(pi) * TAU / float(petals) + 0.18 * sin(sd + float(pi) * 2.1)
			var pdir := Vector2(cos(pa), sin(pa))
			var pp: Vector2 = dp + pdir * spread
			var pc: Color = dcol if (pi % 2 == 0) else dacc
			b.diamond(pp, pdir, psize * 1.15, psize * 0.52, Color(pc.r, pc.g, pc.b, fade_d * 0.72))
			b.disc(pp, psize * 0.38, Color(1.0, 0.96, 0.90, fade_d * 0.48))
		# 3. 柔和胞质消融外晕
		b.ring_ribbon(dp, dr * (0.85 + 1.15 * ed), 0.0, TAU, 16, maxf(1.2, (3.6 if is_b else 2.2) * (1.0 - kd)), Color(dcol.r, dcol.g, dcol.b, fade_d * 0.55))
	for rg in r._rings:
		var dur: float = maxf(float(rg["dur"]), 0.01)
		var k: float = clampf(float(rg["t"]) / dur, 0.0, 1.0)
		var e: float = 1.0 - pow(1.0 - k, 3.0)
		var rad: float = lerpf(float(rg["r0"]), float(rg["r1"]), e)
		var a: float = (1.0 - k) * (1.0 - 0.35 * k)
		var c: Color = rg["col"]
		var pos: Vector2 = rg["pos"]
		var w: float = float(rg["w"])
		var seg_main: int = clampi(int(rad * 0.45), 14, 36)
		var seg_sub: int = clampi(int(rad * 0.35), 12, 28)
		match str(rg["kind"]):
			"splash":
				b.disc(pos, rad, Color(c.r, c.g, c.b, a * 0.08 * ring_dim))
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_main, maxf(1.2, w * (1.0 - 0.65 * k)), Color(c.r, c.g, c.b, a * 0.9))
				b.ring_ribbon(pos, rad * 0.72, 0.0, TAU, seg_sub, maxf(1.0, w * 0.5 * (1.0 - k)), Color(1.0, 0.95, 0.85, a * 0.5))
			"toxin":
				var cl: Color = c.lightened(0.3)
				b.disc(pos, rad, Color(c.r, c.g, c.b, a * 0.065 * ring_dim))
				b.disc(pos, rad * 0.66, Color(c.r, c.g, c.b, a * 0.05 * ring_dim))
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.2, w * 0.5 * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.55))
				b.ring_ribbon(pos, rad * 0.6, now * 1.5, now * 1.5 + PI * 1.2, 10, maxf(1.0, w * 0.35), Color(cl.r, cl.g, cl.b, a * 0.45))
			"shield":
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(2.0, w * 1.8 * (1.0 - k)), Color(c.r, c.g, c.b, a * 0.22))
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.4, w * (1.0 - 0.5 * k)), Color(0.85, 0.98, 1.0, a * 0.9))
				var srad: float = 3.2 * (1.0 - 0.5 * k)
				var scol := Color(0.9, 0.99, 1.0, a * 0.9)
				for i in range(6):
					var sa: float = float(i) * TAU / 6.0 + k * 1.2
					b.disc(pos + Vector2(cos(sa), sin(sa)) * rad, srad, scol)
			"split":
				b.disc(pos, rad, Color(c.r, c.g, c.b, a * 0.07 * ring_dim))
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.2, w * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.85))
				b.ring_ribbon(pos, rad * 0.7, 0.0, TAU, 14, maxf(1.0, w * 0.5), Color(1.0, 1.0, 0.9, a * 0.5))
			"fill":
				b.disc(pos, rad, Color(c.r, c.g, c.b, a * 0.14 * ring_dim))
			"warp":
				var wob: float = sin(k * PI)
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_main, maxf(1.2, w * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.42))
				b.ring_ribbon(pos + Vector2(3.0 * wob, -2.0 * wob), rad * 0.92, 0.0, TAU, seg_sub, maxf(1.0, w * 0.8), Color(c.r, c.g, c.b, a * 0.30))
				b.ring_ribbon(pos - Vector2(3.0 * wob, -2.0 * wob), rad * 1.06, 0.0, TAU, seg_sub, maxf(1.0, w * 0.7), Color(1.0, 0.82, 0.62, a * 0.26))
			"pulse":
				b.disc(pos, rad, Color(c.r, c.g, c.b, a * 0.03 * ring_dim))
				b.ring_ribbon(pos, rad, 0.0, TAU, 44, maxf(1.6, w * (1.0 - 0.55 * k)), Color(c.r, c.g, c.b, a * 0.42))
				b.ring_ribbon(pos, rad * 0.90, 0.0, TAU, 36, maxf(1.0, w * 0.5 * (1.0 - 0.4 * k)), Color(c.r, c.g, c.b, a * 0.22))
			"combo":
				b.disc(pos, rad, Color(c.r, c.g, c.b, a * 0.06 * ring_dim))
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_main, maxf(1.4, w * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.85))
				b.ring_ribbon(pos, rad * 0.78, 0.0, TAU, seg_sub, maxf(1.0, w * 0.4 * (1.0 - 0.5 * k)), Color(1.0, 1.0, 1.0, a * 0.35))
			_:
				b.ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.0, w * (1.0 - 0.55 * k) + 0.4), Color(c.r, c.g, c.b, a))
	b.flush(r)


func draw_beams() -> void:
	var dense_beams: bool = r._beams.size() > 36
	# 高密衰减：光束越多，外晕/宽拖尾越收敛（高光芯与清晰弹道保持锐利）
	var b_dim: float = clampf(18.0 / maxf(float(r._beams.size()), 18.0), 0.45, 1.0)
	var now: float = r._time
	b.begin()
	for bm in r._beams:
		var dur: float = maxf(float(bm["dur"]), 0.01)
		var k: float = clampf(float(bm["t"]) / dur, 0.0, 1.0)
		var col: Color = bm["col"]
		var branch: String = str(bm.get("branch", ""))
		var shape: String = str(bm.get("shape", "single"))
		var lv_bm: int = clampi(int(bm.get("level", 1)), 1, 3)
		var lv_sc: float = 0.96 + 0.16 * float(lv_bm - 1)
		var muzzle_reach: float = 20.5 * lv_sc
		var from: Vector2 = bm["from"]
		var targets: Array = bm["targets"]
		if targets.is_empty():
			continue
		match shape:
			"laser":
				var a: float = 1.0 - k * k
				var p: Vector2 = targets[0]
				var diff: Vector2 = p - from
				var dist: float = diff.length()
				if dist < 0.01:
					continue
				var dir: Vector2 = diff / dist
				var perp := Vector2(-dir.y, dir.x)
				var muzzle: Vector2 = from + dir * minf(muzzle_reach, dist * 0.38) if dist > 4.0 else from
				b.line(muzzle, p, 14.0, Color(0.45, 0.90, 1.0, 0.10 * a * b_dim))
				b.line(muzzle, p, 7.0, Color(0.62, 0.96, 1.0, 0.85 * a))
				b.line(muzzle, p, 2.6, Color(1.0, 1.0, 1.0, 0.95 * a))
				b.disc(muzzle, 7.0 + 4.0 * a, Color(0.62, 0.96, 1.0, 0.50 * a))
				b.ring(muzzle, 9.0 + 5.0 * a, Color(0.80, 0.98, 1.0, 0.65 * a), true)
				b.disc(muzzle, 3.0, Color(1.0, 1.0, 1.0, 0.75 * a))
				if not dense_beams:
					var seed_l: float = float(int(bm.get("seed", 0)) % 11)
					var prev_h: Vector2 = muzzle
					for s in range(1, 7):
						var f: float = float(s) / 6.0
						var bp: Vector2 = muzzle.lerp(p, f)
						var offs: float = sin(now * 28.0 + f * 12.0 + seed_l) * sin(f * PI) * 8.0
						var hp: Vector2 = bp + perp * offs
						if s > 1:
							b.line(prev_h, hp, 1.8, Color(0.72, 0.98, 1.0, 0.62 * a))
						prev_h = hp
				b.ring(p, 9.0 + 8.0 * k, Color(0.75, 0.98, 1.0, 0.60 * a), true)
				b.disc(p, 11.0 + 6.0 * k, Color(0.62, 0.96, 1.0, 0.32 * a))
				b.disc(p, 5.0, Color(1.0, 1.0, 1.0, 0.78 * a))
				var rot_l: float = now * 5.0 + k * 3.0
				var cs: float = 8.0 + 5.0 * k
				var star_c := Color(1.0, 0.98, 0.86, 0.88 * a)
				for q in range(2):
					var ra: float = rot_l + float(q) * PI * 0.5 + PI * 0.25
					var rdir := Vector2(cos(ra), sin(ra))
					b.diamond(p + rdir * (cs * 0.55), rdir, cs, 2.0, star_c)
					b.diamond(p - rdir * (cs * 0.55), -rdir, cs, 2.0, star_c)
			"rail":
				var a: float = 1.0 - k
				var p: Vector2 = targets[0]
				var diff: Vector2 = p - from
				var dist: float = diff.length()
				if dist < 0.001:
					continue
				var dir: Vector2 = diff / dist
				var perp := Vector2(-dir.y, dir.x)
				var rc := Color(0.70, 1.0, 0.88)
				var muzzle: Vector2 = from + dir * minf(muzzle_reach + 1.5, dist * 0.38) if dist > 4.0 else from
				if dense_beams:
					if dist > 28.0:
						var cp0: Vector2 = from + dir * 28.0
						var rq0: float = 12.0 + 10.0 * k
						var eq0: float = 3.0 + 2.0 * k
						var cq0 := Color(0.70, 1.0, 0.88, 0.55 * a)
						b.line(cp0 + perp * rq0, cp0 + dir * eq0, 2.2, cq0)
						b.line(cp0 + perp * rq0, cp0 - dir * eq0, 2.2, cq0)
						b.line(cp0 - perp * rq0, cp0 + dir * eq0, 2.2, cq0)
						b.line(cp0 - perp * rq0, cp0 - dir * eq0, 2.2, cq0)
				else:
					for q in range(3):
						var dq: float = 14.0 * float(q + 1)
						if dq >= dist:
							continue
						var cp: Vector2 = from + dir * dq
						var rq: float = (11.0 + 2.0 * float(q)) * (1.0 + 1.4 * k)
						var eq: float = 2.8 + 2.0 * k
						var cq := Color(0.70, 1.0, 0.88, (0.72 - 0.16 * float(q)) * a)
						b.line(cp + perp * rq, cp + dir * eq, 2.2, cq)
						b.line(cp + perp * rq, cp - dir * eq, 2.2, cq)
						b.line(cp - perp * rq, cp + dir * eq, 2.2, cq)
						b.line(cp - perp * rq, cp - dir * eq, 2.2, cq)
						b.disc(cp + perp * rq, 2.0, Color(0.86, 1.0, 0.94, 0.75 * a))
						b.disc(cp - perp * rq, 2.0, Color(0.86, 1.0, 0.94, 0.75 * a))
				b.line(muzzle, p, 24.0 * (0.5 + 0.5 * a), Color(0.45, 1.0, 0.75, 0.09 * a * b_dim))
				b.line(muzzle + perp * 4.2, p + perp * 4.2, 3.6, _with_a(rc, 0.82 * a))
				b.line(muzzle - perp * 4.2, p - perp * 4.2, 3.6, _with_a(rc, 0.82 * a))
				b.line(muzzle, muzzle.lerp(p, 0.4), 5.0, _with_a(rc.lightened(0.25), 0.42 * a))
				b.line(muzzle, p, 2.4, Color(1.0, 1.0, 1.0, 0.95 * a))
				b.line(muzzle, muzzle.lerp(p, 0.35), 12.0, _with_a(rc, 0.24 * a * b_dim))
				b.disc(muzzle, 3.0 + 10.0 * a, _with_a(rc, 0.60 * a))
				b.disc(p, 11.0 + 10.0 * k, _with_a(rc.lightened(0.3), 0.75 * a))
				b.ring(p, 16.0 + 22.0 * k, _with_a(rc, 0.62 * a), true)
				b.ring(muzzle, 10.0 + 14.0 * k, _with_a(rc, 0.50 * a), true)
				var blen: float = 12.0 + 16.0 * k
				var rc_hot := Color(0.84, 1.0, 0.94, 0.88 * a)
				for q in range(4):
					var ba: float = float(q) * PI * 0.5 + 0.3
					var bdv := Vector2(cos(ba), sin(ba))
					b.diamond(p + bdv * (blen * 0.85), bdv, blen, 2.8, rc_hot)
			"sniper":
				var a: float = 1.0 - k
				var p: Vector2 = targets[0]
				var diff: Vector2 = p - from
				var dist: float = diff.length()
				if dist < 0.001:
					continue
				var dir: Vector2 = diff / dist
				var perp := Vector2(-dir.y, dir.x)
				var sc: Color = col
				if branch == "execute":
					sc = col.lerp(Color(1.0, 0.34, 0.38), 0.55)
				var muzzle: Vector2 = from + dir * minf(muzzle_reach + 1.5, dist * 0.38) if dist > 4.0 else from
				b.line(muzzle, p, 16.0 * (0.4 + 0.6 * a), _with_a(sc, 0.09 * a * b_dim))
				b.line(muzzle, p, 4.2, _with_a(sc.lightened(0.25), 0.90 * a))
				b.line(muzzle, p, 1.7, Color(1.0, 1.0, 1.0, 0.95 * a))
				b.line(muzzle + perp * 5.0, p + perp * 5.0, 1.2, _with_a(sc, 0.35 * a))
				b.line(muzzle - perp * 5.0, p - perp * 5.0, 1.2, _with_a(sc, 0.35 * a))
				if not dense_beams:
					var mcol_q := _with_a(sc.lightened(0.35), 0.55 * a)
					for q in range(2):
						var fq: float = 0.28 if q == 0 else 0.62
						var mq: Vector2 = muzzle.lerp(p, fq)
						var rr: float = (10.0 + 16.0 * k) * (0.72 + 0.28 * float(q) + 0.35 * float(q) * k)
						b.line(mq - dir * 5.0, mq + perp * rr + dir * 4.0, 2.0, mcol_q)
						b.line(mq - dir * 5.0, mq - perp * rr + dir * 4.0, 2.0, mcol_q)
						b.disc(mq, 2.2, Color(1.0, 1.0, 1.0, 0.60 * a))
				b.disc(muzzle, 2.0 + 9.0 * a, _with_a(sc.lightened(0.3), 0.60 * a))
				b.disc(p, 10.0 + 8.0 * k, _with_a(sc.lightened(0.4), 0.70 * a))
				b.ring(p, 14.0 + 16.0 * k, _with_a(sc.lightened(0.3), 0.60 * a), true)
				var r_lock: float = 18.0 + 10.0 * k
				var rot_s: float = now * 2.5 + 0.4
				for q in range(4):
					var la: float = rot_s + float(q) * PI * 0.5
					var ldv := Vector2(cos(la), sin(la))
					b.line(p + ldv * r_lock, p + ldv * (r_lock + 7.0), 2.0, _with_a(sc.lightened(0.35), 0.85 * a))
				if branch == "execute":
					var gold_c := Color(1.0, 0.80, 0.34)
					b.line(muzzle, p, 2.0, Color(gold_c.r, gold_c.g, gold_c.b, 0.75 * a))
					var slash_len: float = 26.0 + 16.0 * k
					b.diamond(p, dir.rotated(0.6), slash_len, 4.2, Color(1.0, 0.36, 0.40, 0.90 * a))
					b.diamond(p, dir.rotated(-0.6), slash_len, 4.2, Color(gold_c.r, gold_c.g, gold_c.b, 0.90 * a))
					b.diamond(p, dir.rotated(0.6), slash_len * 0.55, 1.6, Color(1.0, 1.0, 0.95, 0.90 * a))
					var box_r: float = lerpf(26.0, 12.0, k)
					for q in range(4):
						var sx: float = 1.0 if (q == 0 or q == 3) else -1.0
						var sy: float = -1.0 if q < 2 else 1.0
						var corner: Vector2 = p + Vector2(sx * box_r, sy * box_r)
						b.line(corner, corner - Vector2(sx * 6.0, 0.0), 2.0, Color(gold_c.r, gold_c.g, gold_c.b, 0.85 * a))
						b.line(corner, corner - Vector2(0.0, sy * 6.0), 2.0, Color(1.0, 0.38, 0.42, 0.85 * a))
			"chain":
				var a: float = 1.0 - k * k
				var cc: Color = col
				var wm: float = 1.0
				if branch == "weaken":
					cc = Color(1.0, 0.56, 0.84)
					wm = 0.85
				elif branch == "storm":
					cc = Color(0.86, 0.62, 1.0)
					wm = 1.35
				var seed_i: float = float(int(bm["seed"]) % 7)
				var t0: Vector2 = targets[0]
				var d0: Vector2 = t0 - from
				var d0l: float = d0.length()
				var start_c: Vector2 = from
				if d0l > 4.0:
					start_c = from + d0 / d0l * minf(muzzle_reach, d0l * 0.38)
				var pts := PackedVector2Array()
				pts.append(start_c)
				var prev: Vector2 = start_c
				for i in range(targets.size()):
					var tv: Vector2 = targets[i]
					var seg: Vector2 = tv - prev
					if seg.length_squared() > 0.01:
						var sdir: Vector2 = seg.normalized()
						var sp := Vector2(-sdir.y, sdir.x)
						for s in range(1, 4):
							var f: float = float(s) / 4.0
							var jitter: float = sin(now * 70.0 + float(s) * 2.3 + float(i) * 1.7 + seed_i) * 7.5 * wm
							pts.append(prev + seg * f + sp * jitter)
					pts.append(tv)
					prev = tv
				b.polyline(pts, 10.0 * wm, _with_a(cc, 0.14 * a * b_dim))
				b.polyline(pts, 4.0 * wm, _with_a(cc.lightened(0.2), 0.85 * a))
				b.polyline(pts, 1.6 * wm, Color(1.0, 0.95, 1.0, 0.90 * a))
				if not dense_beams:
					var prev2: Vector2 = start_c
					var sub_c := _with_a(cc.lightened(0.1), 0.35 * a)
					for i in range(targets.size()):
						var tv2: Vector2 = targets[i]
						var seg2: Vector2 = tv2 - prev2
						if seg2.length_squared() > 0.01:
							var sdir2: Vector2 = seg2.normalized()
							var sp2 := Vector2(-sdir2.y, sdir2.x)
							var pp2: Vector2 = prev2
							for s in range(1, 4):
								var f2: float = float(s) / 4.0
								var j2: float = sin(now * 58.0 + float(s) * 2.7 + float(i) * 1.9 + seed_i * 0.7 + 2.1) * 6.0 * wm
								var pc2: Vector2 = prev2 + seg2 * f2 + sp2 * j2
								b.line(pp2, pc2, 1.4, sub_c)
								pp2 = pc2
							b.line(pp2, tv2, 1.4, sub_c)
						prev2 = tv2
				var prev_n: Vector2 = start_c
				var rot_y: float = now * 3.0 + k * 4.0
				for i in range(targets.size()):
					var tp: Vector2 = targets[i]
					if branch == "weaken":
						var bead_f: float = clampf(k * 1.6 - float(i) * 0.12, 0.0, 1.0)
						var bead: Vector2 = prev_n.lerp(tp, bead_f)
						b.disc(bead, 5.5, _with_a(cc.lightened(0.25), 0.40 * a))
						b.disc(bead, 3.0, Color(1.0, 0.96, 1.0, 0.95 * a))
						b.disc(tp, 6.0, _with_a(cc, 0.30 * a))
						var rr2: float = lerpf(16.0, 8.0, k)
						var wc := Color(1.0, 0.66, 0.90, 0.85 * a)
						b.line(tp + Vector2(rr2, 0.0), tp + Vector2(0.0, rr2), 2.0, wc)
						b.line(tp + Vector2(0.0, rr2), tp + Vector2(-rr2, 0.0), 2.0, wc)
						b.line(tp + Vector2(-rr2, 0.0), tp + Vector2(0.0, -rr2), 2.0, wc)
						b.line(tp + Vector2(0.0, -rr2), tp + Vector2(rr2, 0.0), 2.0, wc)
						b.disc(tp, 2.6, Color(1.0, 0.94, 1.0, 0.90 * a))
					else:
						b.disc(tp, 8.0, _with_a(cc, 0.35 * a))
						b.disc(tp, 4.0, _with_a(cc.lightened(0.4), a))
						for q in range(3):
							var ya: float = rot_y + float(q) * TAU / 3.0
							var ydv := Vector2(cos(ya), sin(ya))
							b.line(tp + ydv * 4.0, tp + ydv * 10.5, 1.8, Color(1.0, 0.98, 0.90, 0.85 * a))
							b.disc(tp + ydv * 11.0, 1.6, _with_a(cc.lightened(0.45), 0.90 * a))
					prev_n = tp
			"splash":
				var a: float = 1.0 - k * k
				var p0: Vector2 = targets[0]
				var dist: float = from.distance_to(p0)
				var dir_s: Vector2 = (p0 - from) / dist if dist > 0.001 else Vector2.RIGHT
				var m_off_s: float = minf(muzzle_reach, dist * 0.38) if dist > 4.0 else 0.0
				var src_s: Vector2 = from + dir_s * m_off_s
				var arc_h: float = minf(46.0, dist * 0.28)
				var cur: Vector2 = src_s.lerp(p0, k) + Vector2(0.0, -sin(k * PI) * arc_h)
				var pk: float = maxf(0.0, k - 0.12)
				var prev: Vector2 = src_s.lerp(p0, pk) + Vector2(0.0, -sin(pk * PI) * arc_h)
				var bc: Color = col
				if branch == "pool":
					bc = Color(0.70, 0.95, 0.30)
				elif branch == "toxin":
					bc = Color(0.80, 0.96, 0.40)
				var ground_p: Vector2 = from.lerp(p0, k)
				var hgt: float = sin(k * PI)
				var sh_r: float = 9.0 - 3.5 * hgt
				b.ellipse(ground_p, sh_r, sh_r * 0.42, Color(0.0, 0.01, 0.03, (0.34 - 0.16 * hgt) * a))
				# 吐出初段：从巨噬炮口拉出柔和弹性酸液黏丝 + 喷吐微囊，消除“半路凭空冒绿球”
				if k < 0.42:
					var sp_f: float = 1.0 - k / 0.42
					b.line(src_s, cur, 5.2 * sp_f + 1.4, _with_a(bc, 0.42 * sp_f * a))
					b.line(src_s, cur, 2.2 * sp_f + 0.8, _with_a(bc.lightened(0.32), 0.75 * sp_f * a))
					b.disc(src_s, 6.8 * sp_f + 2.0, _with_a(bc.lightened(0.20), 0.56 * sp_f * a))
				for t_i in range(3):
					var kk_t: float = maxf(0.0, k - 0.06 * float(t_i + 1))
					if kk_t <= 0.0:
						continue
					var tp_d: Vector2 = src_s.lerp(p0, kk_t) + Vector2(0.0, -sin(kk_t * PI) * arc_h)
					var dr: float = 4.6 - 0.9 * float(t_i)
					b.disc(tp_d, dr + 1.6, _with_a(bc, 0.24 * a))
					b.disc(tp_d, dr, _with_a(bc.lightened(0.15), 0.75 * a))
				if branch == "toxin":
					b.disc(cur, 13.0, _with_a(bc, 0.16 * a))
					var rot_t: float = now * 5.0 + k * 6.0
					for q in range(2):
						var da: float = rot_t + float(q) * PI
						var cp_t: Vector2 = cur + Vector2(cos(da), sin(da)) * 7.0
						b.disc(cp_t, 5.5, _with_a(bc.lightened(0.2), 0.34 * a))
						b.disc(cp_t, 2.6, Color(1.0, 1.0, 0.85, 0.50 * a))
				elif branch == "pool":
					b.ring(cur + Vector2(-3.0, 2.0), 3.2 + 2.0 * sin(now * 18.0), Color(0.86, 1.0, 0.52, 0.55 * a), true)
					b.disc(cur + Vector2(-2.0, 1.0), 2.0, Color(0.90, 1.0, 0.60, 0.70 * a))
				b.line(prev, cur, 9.0, _with_a(bc, 0.22 * a * b_dim))
				b.line(prev, cur, 4.5, _with_a(bc.lightened(0.25), 0.85 * a))
				b.disc(cur, 9.0, _with_a(bc, 0.30 * a))
				b.disc(cur, 5.5, _with_a(bc.lightened(0.2), a))
				b.disc(cur + Vector2(-1.5, -1.5), 2.2, Color(1.0, 1.0, 0.9, 0.8 * a))
				if k > 0.78:
					var kk2: float = (k - 0.78) / 0.22
					b.disc(p0, 8.0 + 14.0 * kk2, _with_a(bc.lightened(0.3), 0.4 * (1.0 - kk2)))
					for q in range(4):
						var ang_f: float = -PI * 0.5 + (float(q) - 1.5) * 0.55
						var fdir := Vector2(cos(ang_f), sin(ang_f))
						var rad0: float = 6.0 + 14.0 * kk2
						var rad1: float = rad0 + 7.0 + 4.0 * kk2
						var fa_s: float = 0.75 * (1.0 - kk2 * 0.7) * a
						b.line(p0 + fdir * rad0, p0 + fdir * rad1, 2.4, _with_a(bc.lightened(0.25), fa_s))
						b.disc(p0 + fdir * rad1, 2.0, _with_a(bc.lightened(0.35), fa_s + 0.08))
			"cone":
				var p: Vector2 = targets[0]
				var diff: Vector2 = p - from
				var clen: float = diff.length()
				if clen < 1.0:
					continue
				var cdir_k: Vector2 = diff / clen
				var cone_off: float = minf(14.0 * lv_sc, clen * 0.25)
				_batch_cone_fx(from + cdir_k * cone_off, diff.angle(), deg_to_rad(float(bm.get("cone_deg", 60.0)) * 0.5), maxf(clen - cone_off, 12.0), branch, k, int(bm["seed"]), dense_beams, now, b_dim)
			"single":
				var p: Vector2 = targets[0]
				var diff: Vector2 = p - from
				var dist: float = diff.length()
				var dir: Vector2 = diff / dist if dist > 0.001 else Vector2.RIGHT
				var perp := Vector2(-dir.y, dir.x)
				var m_off: float = minf(muzzle_reach, dist * 0.38) if dist > 4.0 else 0.0
				var muzzle: Vector2 = from + dir * m_off
				var flen: float = maxf(dist - m_off, 1.0)
				var burst: int = clampi(int(bm.get("burst", 1)), 1, 5)
				if burst > 1:
					var raw_step: float = 0.085
					var raw_base: float = k * 1.55
					for i in range(burst):
						var raw_i: float = raw_base - float(i) * raw_step
						var ai: float = clampf(1.0 - maxf(0.0, raw_i - 1.0) / 0.24, 0.0, 1.0)
						if raw_i <= 0.0 or ai <= 0.01:
							continue
						var head_k: float = minf(1.0, raw_i * 1.45)
						var tail_k: float = maxf(0.0, head_k - 0.42)
						var side_off: float = (float(i) - float(burst - 1) * 0.5) * 4.6
						var head: Vector2 = muzzle + dir * (flen * head_k) + perp * (side_off + sin(head_k * PI) * side_off * 0.55)
						var tail: Vector2 = muzzle + dir * (flen * tail_k) + perp * (side_off + sin(tail_k * PI) * side_off * 0.55)
						b.line(tail, head, 7.0, _with_a(col, 0.18 * ai * b_dim))
						b.line(tail, head, 2.6, _with_a(col.lightened(0.35), 0.85 * ai))
						b.line(tail.lerp(head, 0.4), head, 1.2, Color(1.0, 1.0, 1.0, 0.80 * ai))
						b.diamond(head, dir, 7.5, 3.0, _with_a(col.lightened(0.25), 0.95 * ai))
						b.diamond(head, dir, 4.2, 1.5, Color(1.0, 1.0, 1.0, 0.92 * ai))
						b.disc(head, 4.6, _with_a(col.lightened(0.4), 0.40 * ai))
						b.disc(muzzle, 5.5, _with_a(col.lightened(0.35), 0.30 * ai * (1.0 - head_k * 0.7)))
						if head_k >= 0.85:
							var hk: float = clampf((head_k - 0.85) / 0.15, 0.0, 1.0)
							b.disc(p, 6.0 + 6.0 * hk, _with_a(col.lightened(0.4), 0.45 * ai))
							b.diamond(p, dir, 9.0 + 4.0 * hk, 2.2, Color(1.0, 1.0, 1.0, 0.85 * ai))
							b.diamond(p, perp, 7.0 + 4.0 * hk, 2.0, _with_a(col.lightened(0.35), 0.85 * ai))
				else:
					var raw_s: float = k * 1.45
					var ai_s: float = clampf(1.0 - maxf(0.0, raw_s - 1.0) / 0.45, 0.0, 1.0)
					if raw_s > 0.0 and ai_s > 0.01:
						var head_k: float = minf(1.0, raw_s)
						var tail_k: float = maxf(0.0, head_k - 0.42)
						var head: Vector2 = muzzle + dir * (flen * head_k)
						var tail: Vector2 = muzzle + dir * (flen * tail_k)
						b.line(tail, head, 7.0, _with_a(col, 0.18 * ai_s * b_dim))
						b.line(tail, head, 2.6, _with_a(col.lightened(0.35), 0.85 * ai_s))
						b.line(tail.lerp(head, 0.4), head, 1.2, Color(1.0, 1.0, 1.0, 0.80 * ai_s))
						b.diamond(head, dir, 7.5, 3.0, _with_a(col.lightened(0.25), 0.95 * ai_s))
						b.diamond(head, dir, 4.2, 1.5, Color(1.0, 1.0, 1.0, 0.92 * ai_s))
						b.disc(head, 4.6, _with_a(col.lightened(0.4), 0.40 * ai_s))
						b.disc(muzzle, 5.5, _with_a(col.lightened(0.35), 0.30 * ai_s * (1.0 - head_k * 0.7)))
						if head_k >= 0.85:
							var hk2: float = clampf((head_k - 0.85) / 0.15, 0.0, 1.0)
							b.disc(p, 6.0 + 6.0 * hk2, _with_a(col.lightened(0.4), 0.45 * ai_s))
							b.diamond(p, dir, 9.0 + 4.0 * hk2, 2.2, Color(1.0, 1.0, 1.0, 0.85 * ai_s))
							b.diamond(p, perp, 7.0 + 4.0 * hk2, 2.0, _with_a(col.lightened(0.35), 0.85 * ai_s))
			_:
				var a: float = 1.0 - k
				for tv in targets:
					var tp: Vector2 = tv
					b.line(from, tp, 2.5, _with_a(col, a))
	b.flush(r)


static func _sector_pts(center: Vector2, ang: float, half: float, radius: float, steps: int = 10) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.append(center)
	for i in range(steps + 1):
		var a: float = ang - half + (2.0 * half) * float(i) / float(steps)
		out.append(center + Vector2(cos(a), sin(a)) * radius)
	return out


func _batch_cone_fx(from: Vector2, ang: float, half: float, length: float, branch: String, k: float, seed_i: int, dense: bool, now: float, dim: float = 1.0) -> void:
	var a: float = (1.0 - k) * (1.0 - 0.35 * k)
	# 扇面实心填充透明度降约 30% 并随光束密度收敛，避免中后期糊住敌人
	var fill_k: float = 0.70 * dim
	var grow: float = 1.0 - pow(1.0 - minf(k * 2.2, 1.0), 3.0)
	var rad: float = length * (0.42 + 0.58 * grow)
	var fwd := Vector2(cos(ang), sin(ang))
	match branch:
		"flame":
			var c_out := Color(1.0, 0.30, 0.10)
			var c_mid := Color(1.0, 0.58, 0.20)
			var c_in := Color(1.0, 0.88, 0.46)
			# 去掉最外圈硬封口圆弧，改为多层柔光热浪 + 错落跃动有机火舌 + 前端火星迸溅
			b.poly(_sector_pts(from, ang, half * 0.96, rad * 0.92, 12), Color(c_out.r, c_out.g, c_out.b, 0.16 * a * fill_k))
			b.poly(_sector_pts(from, ang, half * 0.82, rad * 0.78, 10), Color(c_mid.r, c_mid.g, c_mid.b, 0.22 * a * fill_k))
			b.poly(_sector_pts(from, ang, half * 0.62, rad * 0.56, 8), Color(c_in.r, c_in.g, c_in.b, 0.30 * a * fill_k))
			var flame_n: int = 6 if dense else 9
			for i in range(flame_n):
				var f: float = float(i) / float(maxi(flame_n - 1, 1))
				var edge_taper: float = 1.0 - 0.24 * absf(f * 2.0 - 1.0)
				var ra: float = ang - half * 0.90 + half * 1.80 * f + 0.04 * sin(now * 21.0 + float(i) * 2.3)
				var rdv := Vector2(cos(ra), sin(ra))
				var rl: float = rad * edge_taper * (0.74 + 0.30 * sin(now * 17.0 + float(i) * 1.5 + float(seed_i) * 0.7))
				var r0: float = 8.0 + 3.0 * float(i % 2)
				var rseg: float = rl - r0
				if rseg > 2.0:
					var fsw: float = 3.2 + 1.5 * sin(now * 19.0 + float(i) * 1.9)
					b.diamond(from + rdv * (r0 + rseg * 0.56), rdv, rseg * 0.58, fsw, Color(1.0, 0.44, 0.12, 0.76 * a))
					b.diamond(from + rdv * (r0 + rseg * 0.46), rdv, rseg * 0.36, fsw * 0.56, Color(1.0, 0.86, 0.44, 0.78 * a))
				# 前端飞散炽热火星
				if not dense or (i % 2 == 0):
					var ep: Vector2 = from + rdv * (rl + 5.0 + 7.0 * k)
					b.disc(ep, 2.2 * (1.0 - 0.4 * k), Color(1.0, 0.78, 0.34, 0.78 * a))
			b.disc(from + fwd * 11.0, 10.0 + 5.5 * a, Color(1.0, 0.54, 0.18, 0.54 * a))
			b.disc(from + fwd * 11.0, 5.8 + 3.2 * a, Color(1.0, 0.88, 0.50, 0.76 * a))
			b.disc(from + fwd * 11.0, 2.8, Color(1.0, 0.98, 0.88, 0.92 * a))
		"frost":
			var f_out := Color(0.48, 0.82, 1.0)
			var f_mid := Color(0.74, 0.93, 1.0)
			var f_in := Color(0.95, 1.0, 1.0)
			b.poly(_sector_pts(from, ang, half, rad, 12), Color(f_out.r, f_out.g, f_out.b, 0.17 * a * fill_k))
			b.poly(_sector_pts(from, ang, half * 0.86, rad * 0.84, 10), Color(f_mid.r, f_mid.g, f_mid.b, 0.21 * a * fill_k))
			b.poly(_sector_pts(from, ang, half * 0.64, rad * 0.58, 8), Color(f_in.r, f_in.g, f_in.b, 0.26 * a * fill_k))
			b.ring_ribbon(from, rad * 0.96, ang - half, ang + half, 14, 2.6, Color(f_out.r, f_out.g, f_out.b, 0.62 * a))
			b.ring_ribbon(from, rad * 0.99, ang - half * 0.94, ang + half * 0.94, 14, 1.6, Color(0.94, 0.99, 1.0, 0.48 * a))
			var fl_n: int = 4 if dense else 7
			for i in range(fl_n):
				var f: float = float(i) / float(maxi(fl_n - 1, 1))
				var ra: float = ang - half * 0.86 + half * 1.72 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var rl: float = rad * (0.72 + 0.24 * sin(now * 15.0 + float(i) * 1.7 + float(seed_i)))
				b.line(from + rdv * 10.0, from + rdv * rl, 1.8, Color(0.86, 0.98, 1.0, 0.55 * a))
			var snow_n: int = 3 if dense else 4
			for i in range(snow_n):
				var ha: float = ang + (float(i) / 3.0 - 0.5) * half * 1.45
				var hd: float = rad * (0.46 + 0.42 * fposmod(float(i) * 0.37 + float(seed_i) * 0.13, 1.0))
				var hp: Vector2 = from + Vector2(cos(ha), sin(ha)) * hd + Vector2(sin(now * 3.0 + float(i)) * 3.0, cos(now * 2.6 + float(i)) * 2.0)
				var hs: float = 3.6 + 1.0 * sin(now * 8.0 + float(i) * 1.3)
				for q in range(3):
					var sa: float = float(q) * PI / 3.0 + now * 0.8 + float(i) * 0.4
					var sdv := Vector2(cos(sa), sin(sa))
					b.line(hp - sdv * hs, hp + sdv * hs, 1.5, Color(0.95, 1.0, 1.0, 0.85 * a))
				b.disc(hp, 1.7, Color(0.92, 0.99, 1.0, 0.90 * a))
			var spike_n: int = 3 if dense else 5
			for i in range(spike_n):
				var sa2: float = ang + (float(i) / float(maxi(spike_n - 1, 1)) - 0.5) * half * 1.5
				var sdv2 := Vector2(cos(sa2), sin(sa2))
				var slen: float = rad * (0.44 + 0.34 * fposmod(float(i) * 0.29 + float(seed_i) * 0.11, 1.0))
				b.diamond(from + sdv2 * slen, sdv2, 10.0 + 5.0 * a, 2.4, Color(0.86, 0.98, 1.0, 0.76 * a))
				b.diamond(from + sdv2 * slen, sdv2, 6.0 + 3.0 * a, 1.2, Color(1.0, 1.0, 1.0, 0.80 * a))
			b.disc(from + fwd * 12.0, 6.5 + 3.0 * a, Color(0.80, 0.96, 1.0, 0.50 * a))
		_:
			var n_col := Color(1.0, 0.52, 0.62)
			var n_acc := Color(1.0, 0.86, 0.90)
			b.poly(_sector_pts(from, ang, half, rad, 12), Color(n_col.r, n_col.g, n_col.b, 0.15 * a * fill_k))
			b.poly(_sector_pts(from, ang, half * 0.82, rad * 0.78, 10), Color(n_acc.r, n_acc.g, n_acc.b, 0.16 * a * fill_k))
			b.ring_ribbon(from, rad * 0.96, ang - half, ang + half, 12, 2.2, Color(n_col.r, n_col.g, n_col.b, 0.45 * a))
			b.ring_ribbon(from, rad * 0.99, ang - half * 0.92, ang + half * 0.92, 12, 1.6, Color(1.0, 0.88, 0.92, 0.50 * a))
			var n_sp: int = 5 if dense else 8
			for i in range(n_sp):
				var f: float = (float(i) + 0.5) / float(n_sp)
				var ra: float = ang - half * 0.86 + half * 1.72 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var dist: float = rad * (0.55 + 0.42 * fposmod(float(i) * 0.37 + float(seed_i) * 0.17, 1.0))
				var pp: Vector2 = from + rdv * dist
				b.diamond(pp, rdv, 8.5 + 2.0 * sin(now * 20.0 + float(i)), 2.2, Color(n_acc.r, n_acc.g, n_acc.b, 0.85 * a))
				b.disc(pp - rdv * 3.0, 2.4, Color(n_acc.r, n_acc.g, n_acc.b, 0.80 * a))
			b.disc(from + fwd * 14.0, 7.5, Color(n_acc.r, n_acc.g, n_acc.b, 0.60 * a))


func draw_particles() -> void:
	b.begin()
	for p in r._particles:
		var lf: float = float(p["life"])
		var mx: float = maxf(float(p["max"]), 0.001)
		var k: float = clampf(lf / mx, 0.0, 1.0)
		var c: Color = p["col"]
		var a: float = clampf(k * 1.35, 0.0, 1.0)
		var pp: Vector2 = p["p"]
		var sz: float = float(p["size"])
		var shape: String = str(p.get("shape", ""))
		if shape != "":
			match shape:
				"shard":
					var v: Vector2 = p["v"]
					var d: Vector2 = v.normalized() if v.length_squared() > 0.01 else Vector2.RIGHT
					var sl: float = maxf(1.4, sz * (0.55 + 0.75 * k))
					var sw: float = maxf(0.8, sz * 0.42 * (0.35 + 0.65 * k))
					b.diamond(pp, d, sl, sw, Color(c.r, c.g, c.b, a))
					b.line(pp - d * sl * 0.2, pp + d * sl, 1.0, Color(1.0, 1.0, 1.0, a * 0.55))
				"drop":
					var v2: Vector2 = p["v"]
					var rr: float = maxf(0.6, sz * (0.42 + 0.58 * k))
					if v2.length_squared() > 1.0:
						b.line(pp, pp - v2 * 0.045, maxf(0.8, rr * 0.9), Color(c.r, c.g, c.b, a * 0.50))
					b.disc(pp, rr, Color(c.r, c.g, c.b, a))
					b.disc(pp + Vector2(-rr * 0.28, -rr * 0.30), rr * 0.30, Color(1.0, 1.0, 1.0, a * 0.55))
				"dust":
					var grow: float = 1.0 + (1.0 - k) * 0.85
					b.disc(pp, maxf(0.8, sz * grow), Color(c.r, c.g, c.b, a * 0.58))
					b.disc(pp, maxf(0.4, sz * grow * 0.46), Color(c.r, c.g, c.b, a * 0.55))
				"glob":
					var gr: float = maxf(0.7, sz * (0.40 + 0.60 * k))
					b.disc(pp, gr * 1.24, Color(c.r * 0.42, c.g * 0.42, c.b * 0.42, a * 0.88))
					b.disc(pp, gr, Color(c.r, c.g, c.b, a))
					b.disc(pp + Vector2(-gr * 0.30, -gr * 0.32), gr * 0.32, Color(1.0, 1.0, 0.92, a * 0.60))
				"feather":
					var v3: Vector2 = p["v"]
					var d3: Vector2 = v3.normalized() if v3.length_squared() > 0.01 else Vector2.UP
					var n3 := Vector2(-d3.y, d3.x)
					var fl: float = maxf(1.5, sz * (0.75 + 0.55 * k))
					b.line(pp - d3 * fl, pp + d3 * fl, maxf(0.8, sz * 0.42), Color(c.r, c.g, c.b, a * 0.85))
					b.line(pp, pp + n3 * fl * 0.75 - d3 * fl * 0.25, maxf(0.6, sz * 0.30), Color(c.r, c.g, c.b, a * 0.62))
				"slash":
					var v4: Vector2 = p["v"]
					var d4: Vector2 = v4.normalized() if v4.length_squared() > 0.01 else Vector2.RIGHT
					var n4 := Vector2(-d4.y, d4.x)
					var arm: float = maxf(2.0, sz * (0.55 + 0.65 * k))
					b.line(pp - d4 * arm, pp + d4 * arm, maxf(2.0, sz * 0.72 * k), Color(c.r, c.g, c.b, a * 0.38))
					b.line(pp - d4 * arm, pp + d4 * arm, maxf(1.0, sz * 0.34 * k + 0.5), Color(1.0, 1.0, 0.96, a * 0.95))
					b.line(pp - n4 * arm * 0.62, pp + n4 * arm * 0.62, maxf(1.0, sz * 0.26 * k + 0.4), Color(1.0, 0.94, 0.80, a * 0.9))
					b.disc(pp, maxf(0.8, sz * 0.28 * k), Color(1.0, 1.0, 0.95, a * 0.9))
				_:
					b.disc(pp, maxf(0.5, sz * (0.35 + 0.65 * k)), Color(c.r, c.g, c.b, a))
		elif bool(p.get("streak", false)):
			var v: Vector2 = p["v"]
			b.line(pp, pp - v * 0.05, maxf(1.0, sz * (0.35 + 0.65 * k)), Color(c.r, c.g, c.b, a))
		else:
			b.disc(pp, maxf(0.5, sz * (0.35 + 0.65 * k)), Color(c.r, c.g, c.b, a))
	b.flush(r)


func draw_floaters() -> void:
	if r._font == null:
		return
	for f in r._floaters:
		var dur: float = maxf(float(f["dur"]), 0.01)
		var k: float = clampf(float(f["t"]) / dur, 0.0, 1.0)
		var a: float = 1.0
		if k > 0.65:
			a = 1.0 - (k - 0.65) / 0.35
		var sz: int = int(round(float(f["size"]) * (1.0 + 0.32 * maxf(0.0, 1.0 - float(f["t"]) * 14.0))))
		var txt: String = str(f["text"])
		var col: Color = f["col"]
		var p: Vector2 = f["pos"]
		var tw: float
		if sz == int(f["size"]) and f.has("base_tw"):
			tw = float(f["base_tw"])
		else:
			tw = r._font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		var origin := Vector2(p.x - tw * 0.5, p.y)
		r.draw_string(r._font, origin + Vector2(1.5, 2.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(0.0, 0.01, 0.03, 0.72 * a))
		r.draw_string(r._font, origin, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(col.r, col.g, col.b, a))
