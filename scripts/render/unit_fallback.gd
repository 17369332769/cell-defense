extends RefCounted
## 防御塔与病原体的纯矢量程序化回退绘制（无 3D 精灵贴图或开启 fallback 开关时启用）。
## 无状态静态工具：接收 CanvasItem 与当前时间 now，仅执行局部坐标系矢量绘制。


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


static func draw_tower_body(ci: CanvasItem, now: float, type_key: String, branch: String, level: int, aim: float, col: Color, accent: Color, fire: float, phase: float, alpha: float) -> void:
	match type_key:
		"macrophage":
			_tower_macrophage(ci, branch, level, aim, col, accent, fire, phase, alpha)
		"plasma":
			_tower_plasma(ci, now, branch, level, aim, col, accent, fire, phase, alpha)
		"killer_t":
			_tower_killer_t(ci, branch, level, aim, col, accent, fire, phase, alpha)
		"nk":
			_tower_nk(ci, now, branch, level, aim, col, accent, fire, phase, alpha)
		"dendritic":
			_tower_dendritic(ci, branch, level, aim, col, accent, fire, phase, alpha)
		_:
			_tower_neutrophil(ci, now, branch, level, aim, col, accent, fire, phase, alpha)


static func draw_enemy_body(ci: CanvasItem, kind: String, r: float, col: Color, accent: Color, t: float, alpha: float, dir: Vector2, sprint_t: float, shield_ratio: float, enraged: bool) -> void:
	match kind:
		"bacteria":
			_enemy_bacteria_body(ci, r, col, accent, t, alpha)
		"spore":
			_enemy_spore_body(ci, r, col, accent, t, alpha, dir)
		"sprinter":
			_enemy_sprinter_body(ci, r, col, accent, t, alpha, sprint_t > 0.0)
		"shield":
			_enemy_shield_body(ci, r, col, accent, t, alpha, shield_ratio)
		"splitter":
			_enemy_splitter_body(ci, r, col, accent, t, alpha)
		"aerosol":
			_enemy_aerosol_body(ci, r, col, accent, t, alpha, dir)
		"phage":
			_enemy_phage_body(ci, r, col, accent, t, alpha)
		"boss":
			_enemy_boss_body(ci, r, col, accent, t, alpha, shield_ratio, enraged)
		_:
			_enemy_virus_body(ci, r, col, accent, t, alpha)


static func _tower_neutrophil(ci: CanvasItem, now: float, branch: String, level: int, aim: float, col: Color, accent: Color, fire: float, phase: float, alpha: float) -> void:
	var dk: Color = col.darkened(0.66)
	dk.a = alpha
	var dk2: Color = col.darkened(0.45)
	dk2.a = alpha
	var dir := Vector2(cos(aim), sin(aim))
	var perp := Vector2(-dir.y, dir.x)
	ci.draw_circle(Vector2.ZERO, 36.0, _with_a(col, 0.050 * alpha))
	ci.draw_circle(Vector2.ZERO, 24.0, _with_a(col, 0.125 * alpha))
	for i in range(4):
		var a: float = phase * 0.5 + float(i) * TAU / 4.0 + 0.4
		ci.draw_circle(Vector2(cos(a), sin(a)) * 15.0, 5.0, dk)
	ci.draw_circle(Vector2.ZERO, 17.2, dk)
	ci.draw_circle(Vector2.ZERO, 15.0, _with_a(col, alpha))
	ci.draw_circle(Vector2(-5.0, -6.0), 5.2, _with_a(accent, 0.42 * alpha))
	ci.draw_circle(Vector2(-6.4, -7.4), 2.1, Color(1.0, 1.0, 1.0, 0.45 * alpha))
	ci.draw_circle(Vector2(-4.5, 1.5), 5.0, dk2)
	ci.draw_circle(Vector2(3.4, -2.8), 4.3, dk2)
	ci.draw_circle(Vector2(3.8, 4.0), 3.7, dk2)
	ci.draw_circle(Vector2(-4.0, 1.0), 2.1, _with_a(col, 0.75 * alpha))
	match branch:
		"burst":
			var cnt: int = 3 if level <= 2 else 5
			var fan_w: float = 0.56 if cnt <= 3 else 0.42
			for i in range(cnt):
				var off: float = (float(i) - float(cnt - 1) * 0.5) * fan_w
				var ba: float = aim + off + 0.05 * sin(now * 22.0 + float(i) * 1.3)
				var dv := Vector2(cos(ba), sin(ba))
				var ln: float = (21.0 + 2.5 * sin(now * 18.0 + float(i) * 1.7) + 3.0 * float(level - 2)) - 5.0 * fire
				ci.draw_line(dv * 9.0, dv * ln, dk, 5.4, true)
				ci.draw_line(dv * 9.0, dv * (ln - 1.0), _with_a(col.lightened(0.12), alpha), 3.0, true)
				ci.draw_circle(dv * ln, 3.4, dk)
				ci.draw_circle(dv * ln, 2.2, _with_a(accent, alpha))
				if fire > 0.05:
					ci.draw_circle(dv * (ln + 2.0), 1.8 + 2.2 * fire, Color(1.0, 1.0, 1.0, 0.50 * fire * alpha))
			ci.draw_arc(Vector2.ZERO, 20.5, aim - 0.75, aim + 0.75, 12, _with_a(accent, 0.42 * alpha), 1.6, true)
		"laser":
			var c2 := Color(0.80, 0.98, 1.0, alpha)
			var ln2: float = (42.0 + 8.0 * float(level - 2)) - 8.0 * fire
			ci.draw_line(dir * 8.0, dir * ln2, dk, 8.8, true)
			ci.draw_line(dir * 8.0, dir * (ln2 - 2.0), _with_a(col.lightened(0.12), alpha), 5.0, true)
			var crystal := PackedVector2Array([
				dir * 13.0 + perp * 4.6,
				dir * (ln2 - 4.0) + perp * 3.4,
				dir * (ln2 + 2.0),
				dir * (ln2 - 4.0) - perp * 3.4,
				dir * 13.0 - perp * 4.6,
			])
			ci.draw_colored_polygon(crystal, _with_a(c2, 0.42 * alpha))
			ci.draw_line(dir * 14.0, dir * (ln2 + 4.0), Color(1.0, 1.0, 1.0, 0.85 * alpha), 1.8, true)
			for k in range(2):
				var kp: Vector2 = dir * (20.0 + float(k) * 9.0) + perp * (3.4 - 6.8 * float(k))
				ci.draw_circle(kp, 1.9 + 0.5 * sin(now * 8.0 + float(k)), _with_a(accent, 0.9 * alpha))
			ci.draw_circle(dir * ln2, 5.6, dk)
			ci.draw_circle(dir * ln2, 3.8, _with_a(accent, alpha))
			ci.draw_circle(dir * ln2, 1.7, Color(1.0, 1.0, 1.0, 0.9 * alpha))
			if level >= 3:
				ci.draw_line(dir * 3.0 + perp * 6.2, dir * (ln2 - 4.0) + perp * 6.2, _with_a(accent, 0.35 * alpha), 1.6, true)
				ci.draw_line(dir * 3.0 - perp * 6.2, dir * (ln2 - 4.0) - perp * 6.2, _with_a(accent, 0.35 * alpha), 1.6, true)
			if fire > 0.05:
				ci.draw_circle(dir * (ln2 + 3.0), 3.5 + 5.0 * fire, Color(0.85, 0.98, 1.0, 0.55 * fire * alpha))
		_:
			var tip_d: float = 25.0 - 6.0 * fire
			ci.draw_line(dir * 8.0, dir * tip_d, dk, 7.2, true)
			ci.draw_line(dir * 8.0, dir * (tip_d - 1.0), _with_a(col.lightened(0.12), alpha), 4.2, true)
			ci.draw_circle(dir * tip_d, 4.6, dk)
			ci.draw_circle(dir * tip_d, 3.1, _with_a(accent, alpha))
			if fire > 0.05:
				ci.draw_circle(dir * (tip_d + 2.0), 3.0 + 4.0 * fire, Color(1.0, 1.0, 1.0, 0.50 * fire * alpha))


static func _tower_macrophage(ci: CanvasItem, branch: String, _level: int, aim: float, col: Color, accent: Color, fire: float, phase: float, alpha: float) -> void:
	var dk: Color = col.darkened(0.60)
	dk.a = alpha
	var dk2: Color = col.darkened(0.42)
	dk2.a = alpha
	var dir := Vector2(cos(aim), sin(aim))
	var perp := Vector2(-dir.y, dir.x)
	ci.draw_circle(Vector2.ZERO, 41.0, _with_a(col, 0.045 * alpha))
	ci.draw_circle(Vector2.ZERO, 28.0, _with_a(col, 0.115 * alpha))
	var toxin := Color(0.78, 0.96, 0.36)
	if branch == "toxin":
		for i in range(4):
			var a: float = phase * 0.45 + float(i) * TAU / 4.0
			var rr: float = 27.0 + 3.0 * sin(phase * 1.3 + float(i) * 1.5)
			var pp: Vector2 = Vector2(cos(a), sin(a)) * rr
			var ta: float = (0.15 + 0.09 * sin(phase * 1.8 + float(i))) * alpha
			ci.draw_circle(pp, 7.5, _with_a(toxin, ta))
			ci.draw_circle(pp + Vector2(-1.5, -1.5), 3.6, _with_a(toxin.lightened(0.3), ta * 1.4))
	var pts_out := PackedVector2Array()
	var pts_in := PackedVector2Array()
	for i in range(16):
		var a: float = float(i) * TAU / 16.0
		var rr: float = 23.0 + 2.6 * sin(a * 3.0 + phase * 0.9) + 1.8 * sin(a * 5.0 - phase * 0.7)
		var dv := Vector2(cos(a), sin(a))
		pts_out.append(dv * rr)
		pts_in.append(dv * (rr - 3.2))
	ci.draw_colored_polygon(pts_out, dk)
	ci.draw_colored_polygon(pts_in, _with_a(col, alpha))
	ci.draw_arc(Vector2(-1.0, -1.0), 15.0, -2.7, -1.35, 8, _with_a(accent, 0.55 * alpha), 3.0, true)
	ci.draw_circle(Vector2(-7.0, 3.0), 4.6, dk2)
	ci.draw_circle(Vector2(-6.0, 2.0), 2.9, _with_a(accent, 0.45 * alpha))
	ci.draw_circle(Vector2(6.0, 7.0), 3.6, dk2)
	ci.draw_circle(Vector2(5.0, 6.3), 2.1, _with_a(accent, 0.48 * alpha))
	ci.draw_circle(Vector2(7.0, -6.0), 3.0, dk2)
	ci.draw_circle(Vector2(6.2, -6.6), 1.7, _with_a(accent, 0.48 * alpha))
	ci.draw_circle(Vector2(-2.5, -2.0), 6.0, dk2)
	ci.draw_circle(Vector2(-3.5, -3.0), 2.9, _with_a(col, 0.85 * alpha))
	var open: float = 9.0 + 4.0 * sin(phase * 1.3) + 5.0 * fire
	var tip: float = 26.0 + 6.0 * fire
	var tip_col: Color = col.lightened(0.10)
	var knob_col: Color = accent
	if branch == "pool":
		knob_col = Color(0.72, 0.95, 0.32).lerp(accent, 0.35)
	elif branch == "toxin":
		knob_col = Color(0.78, 0.96, 0.36).lerp(accent, 0.30)
	var b1: Vector2 = dir * 15.0 + perp * 5.0
	var b2: Vector2 = dir * 15.0 - perp * 5.0
	var t1: Vector2 = dir * tip + perp * open
	var t2: Vector2 = dir * tip - perp * open
	ci.draw_line(b1, t1, dk, 7.0, true)
	ci.draw_line(b2, t2, dk, 7.0, true)
	ci.draw_line(b1, t1, _with_a(tip_col, alpha), 4.0, true)
	ci.draw_line(b2, t2, _with_a(tip_col, alpha), 4.0, true)
	ci.draw_circle(t1, 3.6, _with_a(knob_col, alpha))
	ci.draw_circle(t2, 3.6, _with_a(knob_col, alpha))
	match branch:
		"pool":
			var acid := Color(0.68, 0.95, 0.28)
			var acid_d := Color(0.30, 0.50, 0.10)
			ci.draw_arc(Vector2(0.0, 3.0), 22.0, 0.18 * PI, 0.82 * PI, 12, _with_a(acid, 0.16 * alpha), 8.0, true)
			ci.draw_arc(Vector2(0.0, 3.0), 22.0, 0.18 * PI, 0.82 * PI, 12, _with_a(acid, 0.62 * alpha), 2.8, true)
			for i in range(4):
				var ba: float = lerpf(0.28, 0.72, float(i) / 3.0) * PI
				var bob: float = sin(phase * 2.0 + float(i) * 1.7) * 1.6
				var bp: Vector2 = Vector2(cos(ba), sin(ba)) * (22.5 + bob)
				ci.draw_circle(bp, 3.6, _with_a(acid_d, alpha))
				ci.draw_circle(bp, 2.5, _with_a(acid, alpha))
				ci.draw_circle(bp + Vector2(-0.8, -0.8), 0.9, Color(1.0, 1.0, 0.85, 0.85 * alpha))
			var dry: float = 26.0 + 5.0 * absf(sin(phase * 1.1))
			ci.draw_circle(Vector2(5.0 * sin(phase * 0.7), dry), 2.3, _with_a(acid, 0.9 * alpha))
		"toxin":
			for i in range(3):
				var pa: float = 0.6 + float(i) * 2.1
				var pore: Vector2 = Vector2(cos(pa), sin(pa)) * 12.5
				ci.draw_circle(pore, 2.8, Color(0.16, 0.30, 0.08, 0.9 * alpha))
				ci.draw_arc(pore, 2.8, 0.0, TAU, 10, _with_a(toxin, 0.7 * alpha), 1.2, true)
	if fire > 0.05:
		ci.draw_circle(dir * (tip - 4.0), 5.0 + 7.0 * fire, Color(1.0, 0.92, 0.65, 0.30 * fire * alpha))
		ci.draw_arc(Vector2.ZERO, 28.0 + 8.0 * (1.0 - fire), 0.0, TAU, 32, _with_a(accent, 0.36 * fire * alpha), 3.0, true)


static func _tower_plasma(ci: CanvasItem, now: float, branch: String, level: int, aim: float, col: Color, accent: Color, fire: float, phase: float, alpha: float) -> void:
	var dk: Color = col.darkened(0.62)
	dk.a = alpha
	var dk2: Color = col.darkened(0.42)
	dk2.a = alpha
	var dir := Vector2(cos(aim), sin(aim))
	var perp := Vector2(-dir.y, dir.x)
	ci.draw_circle(Vector2.ZERO, 36.0, _with_a(col, 0.050 * alpha))
	ci.draw_circle(Vector2.ZERO, 24.0, _with_a(col, 0.125 * alpha))
	var pink := Color(1.0, 0.56, 0.82)
	if branch == "weaken":
		for i in range(3):
			var a0: float = phase * 0.6 + float(i) * TAU / 3.0
			ci.draw_arc(Vector2.ZERO, 25.0, a0, a0 + TAU / 3.0 * 0.62, 10, _with_a(pink, 0.18 * alpha), 6.0, true)
			ci.draw_arc(Vector2.ZERO, 25.0, a0, a0 + TAU / 3.0 * 0.62, 10, _with_a(pink, 0.78 * alpha), 2.4, true)
	var epts := PackedVector2Array()
	var ein := PackedVector2Array()
	for i in range(18):
		var a: float = float(i) * TAU / 18.0 + phase * 0.12
		epts.append(Vector2(cos(a) * 21.5, sin(a) * 18.0))
		ein.append(Vector2(cos(a) * 18.9, sin(a) * 15.6))
	ci.draw_colored_polygon(epts, dk)
	ci.draw_colored_polygon(ein, _with_a(col, alpha))
	ci.draw_arc(Vector2.ZERO, 13.5, 0.35, 2.3, 10, _with_a(accent, 0.32 * alpha), 2.0, true)
	ci.draw_arc(Vector2.ZERO, 10.5, 3.5, 5.5, 10, _with_a(accent, 0.28 * alpha), 2.0, true)
	var ax := dir
	var ap := perp
	var stem0: Vector2 = -ax * 7.5
	var stem1: Vector2 = ax * 1.0
	var arm1: Vector2 = ax * 11.0 + ap * 8.0
	var arm2: Vector2 = ax * 11.0 - ap * 8.0
	ci.draw_line(stem0, stem1, dk2, 6.2, true)
	ci.draw_line(stem1, arm1, dk2, 6.2, true)
	ci.draw_line(stem1, arm2, dk2, 6.2, true)
	ci.draw_line(stem0, stem1, _with_a(accent, alpha), 3.2, true)
	ci.draw_line(stem1, arm1, _with_a(accent, alpha), 3.2, true)
	ci.draw_line(stem1, arm2, _with_a(accent, alpha), 3.2, true)
	ci.draw_circle(arm1, 3.2, _with_a(accent, alpha))
	ci.draw_circle(arm2, 3.2, _with_a(accent, alpha))
	ci.draw_circle(Vector2(-8.0, -7.5), 4.0, Color(1.0, 1.0, 1.0, 0.22 * alpha))
	match branch:
		"storm":
			var cnt: int = 4 if level <= 2 else 6
			var arc_col := Color(0.88, 0.66, 1.0)
			var tips: Array = []
			for i in range(cnt):
				var off: float = (float(i) - float(cnt - 1) * 0.5) * (0.36 if cnt <= 4 else 0.30)
				var ba: float = aim + off
				var dv := Vector2(cos(ba), sin(ba))
				var ln: float = 26.5 + 2.0 * sin(phase * 4.0 + float(i) * 1.4) - 4.0 * fire
				var tipv: Vector2 = dv * ln
				ci.draw_line(dv * 14.0, tipv, dk, 4.4, true)
				ci.draw_line(dv * 14.0, tipv, _with_a(accent, alpha), 2.4, true)
				ci.draw_circle(tipv, 2.8, dk)
				ci.draw_circle(tipv, 2.0, _with_a(arc_col, alpha))
				tips.append(tipv)
			for i in range(cnt - 1):
				if sin(now * 17.0 + float(i) * 2.3) < 0.05:
					continue
				var p0: Vector2 = tips[i]
				var p1: Vector2 = tips[i + 1]
				var mid: Vector2 = (p0 + p1) * 0.5 + dir * (3.0 + 2.5 * sin(now * 26.0 + float(i) * 1.9))
				var arcp := PackedVector2Array([p0, mid, p1])
				ci.draw_polyline(arcp, _with_a(arc_col, 0.55 * alpha), 1.5, true)
			ci.draw_circle(Vector2.ZERO, 4.0 + 1.0 * sin(now * 9.0), Color(1.0, 0.95, 1.0, 0.5 * alpha))
		"weaken":
			for i in range(3):
				var ma: float = -phase * 0.7 + float(i) * TAU / 3.0
				var mdv := Vector2(cos(ma), sin(ma))
				var mperp := Vector2(-mdv.y, mdv.x)
				var mpos: Vector2 = mdv * (26.5 + 1.5 * sin(now * 4.0 + float(i)))
				var tri := PackedVector2Array([
					mpos - mdv * 4.4,
					mpos + mdv * 2.4 + mperp * 3.2,
					mpos + mdv * 2.4 - mperp * 3.2,
				])
				ci.draw_colored_polygon(tri, Color(1.0, 0.86, 0.94, 0.9 * alpha))
		_:
			ci.draw_circle(dir * 16.5, 4.6, dk)
			ci.draw_circle(dir * 16.5, 2.9 + 1.4 * fire, _with_a(accent, alpha))
	if fire > 0.05:
		ci.draw_circle(dir * 20.0, 3.5 + 5.0 * fire, Color(0.92, 0.82, 1.0, 0.45 * fire * alpha))


static func _tower_killer_t(ci: CanvasItem, branch: String, level: int, aim: float, col: Color, accent: Color, fire: float, phase: float, alpha: float) -> void:
	var dk: Color = col.darkened(0.70)
	dk.a = alpha
	var dk2: Color = col.darkened(0.50)
	dk2.a = alpha
	var dir := Vector2(cos(aim), sin(aim))
	var perp := Vector2(-dir.y, dir.x)
	ci.draw_circle(Vector2.ZERO, 36.0, _with_a(col, 0.050 * alpha))
	ci.draw_circle(Vector2.ZERO, 24.0, _with_a(col, 0.125 * alpha))
	for i in range(8):
		var a: float = float(i) * TAU / 8.0 + phase * 0.28
		var dv := Vector2(cos(a), sin(a))
		var ln: float = 22.5 + 3.5 * sin(phase * 3.0 + float(i) * 1.1)
		var spike_c: Color = accent
		if branch == "execute":
			spike_c = accent.lerp(Color(1.0, 0.38, 0.40), 0.45)
		ci.draw_line(dv * 13.5, dv * ln, _with_a(spike_c, 0.85 * alpha), 2.6, true)
	ci.draw_circle(Vector2.ZERO, 18.5, dk)
	ci.draw_circle(Vector2.ZERO, 15.8, _with_a(col, alpha))
	ci.draw_circle(Vector2.ZERO, 10.8, dk2)
	ci.draw_circle(Vector2(-6.0, -4.0), 2.6, _with_a(accent, 0.82 * alpha))
	ci.draw_circle(Vector2(-3.0, 7.0), 2.2, _with_a(accent, 0.72 * alpha))
	ci.draw_circle(Vector2(5.0, 7.0), 2.4, _with_a(accent, 0.72 * alpha))
	ci.draw_circle(Vector2(-8.5, 4.0), 1.8, _with_a(accent, 0.62 * alpha))
	ci.draw_circle(Vector2(-5.5, -7.5), 3.1, Color(1.0, 1.0, 1.0, 0.30 * alpha))
	match branch:
		"execute":
			var red := Color(1.0, 0.34, 0.38)
			var red_l := Color(1.0, 0.72, 0.72)
			var ln2: float = (44.0 + 6.0 * float(level - 2)) - 10.0 * fire
			var blade_out := PackedVector2Array([dir * 8.0 + perp * 6.4, dir * (ln2 + 10.0), dir * 8.0 - perp * 6.4])
			ci.draw_colored_polygon(blade_out, dk)
			var blade_in := PackedVector2Array([dir * 10.0 + perp * 4.0, dir * (ln2 + 5.0), dir * 10.0 - perp * 4.0])
			ci.draw_colored_polygon(blade_in, _with_a(red.lerp(col, 0.25), alpha))
			ci.draw_line(dir * 13.0, dir * (ln2 + 2.0), _with_a(red_l, 0.9 * alpha), 1.8, true)
			var tipv: Vector2 = dir * ln2
			ci.draw_arc(tipv, 6.8, 0.0, TAU, 16, _with_a(red, 0.85 * alpha), 1.8, true)
			ci.draw_line(tipv + perp * 9.5, tipv - perp * 9.5, _with_a(red_l, 0.9 * alpha), 1.8, true)
			ci.draw_line(tipv - dir * 9.5, tipv + dir * 9.5, _with_a(red_l, 0.9 * alpha), 1.8, true)
			for k in range(2):
				var bp: Vector2 = dir * (16.0 + float(k) * 11.0)
				ci.draw_line(bp + perp * 4.0, bp + perp * 8.0 - dir * 3.0, _with_a(red, 0.8 * alpha), 2.0, true)
				ci.draw_line(bp - perp * 4.0, bp - perp * 8.0 - dir * 3.0, _with_a(red, 0.8 * alpha), 2.0, true)
			if fire > 0.05:
				ci.draw_circle(dir * (ln2 + 4.0), 4.5 + 7.0 * fire, Color(1.0, 0.85, 0.8, 0.50 * fire * alpha))
		"rail":
			var ln3: float = (48.0 + 9.0 * float(level - 2)) - 10.0 * fire
			var rail_c := Color(0.72, 1.0, 0.88)
			for sgn in [-1.0, 1.0]:
				var o: Vector2 = perp * 3.8 * sgn
				ci.draw_line(dir * 8.0 + o, dir * ln3 + o, dk, 5.6, true)
				ci.draw_line(dir * 8.0 + o, dir * (ln3 - 1.0) + o, _with_a(col.lightened(0.14), alpha), 3.0, true)
			for k in range(2):
				var cp: Vector2 = dir * (14.0 + float(k) * (ln3 - 24.0))
				ci.draw_line(cp + perp * 4.6, cp - perp * 4.6, dk, 4.4, true)
				ci.draw_line(cp + perp * 4.2, cp - perp * 4.2, _with_a(rail_c, 0.8 * alpha), 1.8, true)
			ci.draw_line(dir * 11.0, dir * (ln3 - 3.0), _with_a(rail_c, 0.55 * alpha), 1.6, true)
			for sgn in [-1.0, 1.0]:
				var tp: Vector2 = dir * ln3 + perp * 3.8 * sgn
				ci.draw_circle(tp, 4.0, dk)
				ci.draw_circle(tp, 2.6, _with_a(rail_c, alpha))
			if fire > 0.05:
				ci.draw_circle(dir * (ln3 + 4.0), 4.5 + 7.0 * fire, Color(0.85, 1.0, 0.92, 0.50 * fire * alpha))
		_:
			var tip: float = 37.0 - 10.0 * fire
			ci.draw_line(dir * 8.0, dir * tip, dk, 8.0, true)
			ci.draw_line(dir * 8.0, dir * (tip - 2.0), _with_a(col.lightened(0.12), alpha), 4.6, true)
			ci.draw_line(dir * 10.0, dir * (tip - 3.0), _with_a(accent, 0.80 * alpha), 1.8, true)
			ci.draw_circle(dir * (tip - 1.0), 4.8, dk)
			ci.draw_circle(dir * (tip - 1.0), 3.1, _with_a(accent, alpha))
			ci.draw_line(dir * tip + perp * 4.0, dir * (tip + 5.0) + perp * 6.0, _with_a(accent, alpha), 2.4, true)
			ci.draw_line(dir * tip - perp * 4.0, dir * (tip + 5.0) - perp * 6.0, _with_a(accent, alpha), 2.4, true)
			if fire > 0.05:
				ci.draw_circle(dir * (tip + 4.0), 4.0 + 6.0 * fire, Color(0.86, 1.0, 0.90, 0.50 * fire * alpha))


static func _tower_nk(ci: CanvasItem, now: float, branch: String, _level: int, aim: float, col: Color, accent: Color, fire: float, phase: float, alpha: float) -> void:
	var dk: Color = col.darkened(0.62)
	dk.a = alpha
	var dir := Vector2(cos(aim), sin(aim))
	var perp := Vector2(-dir.y, dir.x)
	var flame := Color(1.0, 0.55, 0.20)
	var ember := Color(1.0, 0.86, 0.42)
	var frost := Color(0.58, 0.88, 1.0)
	var ice_white := Color(0.92, 0.99, 1.0)
	ci.draw_circle(Vector2.ZERO, 38.0, _with_a(col, 0.050 * alpha))
	ci.draw_circle(Vector2.ZERO, 25.0, _with_a(col, 0.125 * alpha))
	if branch == "frost":
		ci.draw_arc(Vector2.ZERO, 21.5, 0.0, TAU, 32, _with_a(frost, 0.55 * alpha), 2.2, true)
		ci.draw_arc(Vector2.ZERO, 21.5, 0.0, TAU, 32, _with_a(frost, 0.16 * alpha), 7.0, true)
		for i in range(4):
			var ca: float = phase * 0.5 + float(i) * TAU / 4.0 + 0.3
			var cdv := Vector2(cos(ca), sin(ca))
			var cp: Vector2 = cdv * 21.5
			var tw: float = 0.72 + 0.28 * sin(phase * 3.0 + float(i) * 1.7)
			var cperp := Vector2(-cdv.y, cdv.x)
			var crystal := PackedVector2Array([
				cp + cdv * 6.5 * tw, cp + cperp * 3.0 * tw, cp - cdv * 3.5, cp - cperp * 3.0 * tw,
			])
			ci.draw_colored_polygon(crystal, _with_a(ice_white, 0.85 * alpha))
			ci.draw_line(cp - cdv * 3.0, cp + cdv * 5.0 * tw, _with_a(frost, 0.9 * alpha), 1.6, true)
	elif branch == "flame":
		ci.draw_circle(Vector2.ZERO, 25.5, _with_a(flame, 0.17 * alpha))
		ci.draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 32, _with_a(flame, 0.58 * alpha), 2.8, true)
		ci.draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 32, _with_a(flame, 0.18 * alpha), 8.0, true)
	ci.draw_circle(Vector2.ZERO, 18.6, dk)
	ci.draw_circle(Vector2.ZERO, 16.4, _with_a(col, alpha))
	var nuc_col: Color = col.darkened(0.38)
	nuc_col.a = alpha
	ci.draw_circle(Vector2(-3.6, 1.2), 6.6, nuc_col)
	ci.draw_circle(Vector2(2.2, -3.2), 4.6, nuc_col)
	ci.draw_circle(Vector2(-4.6, 0.4), 2.6, _with_a(col.lightened(0.15), 0.55 * alpha))
	for i in range(7):
		var ga: float = float(i) * TAU / 7.0 + phase * 0.25
		var gp: Vector2 = Vector2(cos(ga), sin(ga)) * 11.6
		var gr: float = 1.9 + 0.5 * sin(phase * 2.6 + float(i) * 1.3)
		if branch == "flame":
			ci.draw_circle(gp, gr + 0.7, _with_a(ember, 0.96 * alpha))
		elif branch == "frost":
			ci.draw_circle(gp, gr + 0.6, _with_a(ice_white, 0.95 * alpha))
		else:
			ci.draw_circle(gp, gr + 0.2, _with_a(accent, 0.88 * alpha))
	ci.draw_circle(Vector2(-7.0, -7.6), 3.4, Color(1.0, 1.0, 1.0, 0.36 * alpha))
	var mouth_d: float = 24.5 - 5.0 * fire
	var b1: Vector2 = dir * 11.5 + perp * 5.0
	var b2: Vector2 = dir * 11.5 - perp * 5.0
	var m1: Vector2 = dir * mouth_d + perp * 9.6
	var m2: Vector2 = dir * mouth_d - perp * 9.6
	ci.draw_colored_polygon(PackedVector2Array([b1, m1, m2, b2]), dk)
	ci.draw_colored_polygon(PackedVector2Array([
		b1.lerp(b2, 0.18), m1.lerp(m2, 0.14), m2.lerp(m1, 0.14), b2.lerp(b1, 0.18),
	]), _with_a(col.lightened(0.08), alpha))
	ci.draw_circle(m1, 3.0, dk)
	ci.draw_circle(m2, 3.0, dk)
	ci.draw_circle(m1, 1.9, _with_a(accent, alpha))
	ci.draw_circle(m2, 1.9, _with_a(accent, alpha))
	if branch == "flame":
		ci.draw_circle(dir * (mouth_d - 2.0), 7.8, _with_a(flame, 0.90 * alpha))
		ci.draw_circle(dir * (mouth_d - 2.0), 4.4, _with_a(ember, 0.97 * alpha))
		for i in range(3):
			var o: float = (float(i) - 1.0) * 5.2
			var la: float = 8.0 + 5.0 * sin(now * 11.0 + float(i) * 2.1)
			var base_p: Vector2 = dir * (mouth_d + 1.0) + perp * o
			var tip_p: Vector2 = dir * (mouth_d + 1.0 + la) + perp * o * 0.55
			ci.draw_line(base_p, tip_p, _with_a(flame, 0.90 * alpha), 5.2, true)
			ci.draw_line(base_p, base_p.lerp(tip_p, 0.62), _with_a(ember, 0.95 * alpha), 2.6, true)
			ci.draw_circle(tip_p, 1.8, _with_a(ember, 0.9 * alpha))
		for i in range(2):
			var es: float = 0.5 + 0.5 * sin(now * 5.0 + float(i) * 2.4)
			var ep: Vector2 = dir * (mouth_d + 3.0 + 5.0 * es) + perp * ((float(i) - 0.5) * 15.0)
			ci.draw_circle(ep, 1.9 - 0.6 * es, Color(1.0, 0.82, 0.40, 0.85 * alpha))
		if fire > 0.05:
			ci.draw_circle(dir * (mouth_d + 6.0), 4.5 + 6.5 * fire, Color(1.0, 0.62, 0.25, 0.5 * fire * alpha))
	elif branch == "frost":
		ci.draw_circle(dir * (mouth_d - 2.0), 6.0, _with_a(frost, 0.65 * alpha))
		ci.draw_circle(dir * (mouth_d - 2.0), 3.2, _with_a(ice_white, 0.9 * alpha))
		for i in range(2):
			var sdv: Vector2 = perp * (1.0 if i == 0 else -1.0)
			var sp: Vector2 = dir * (mouth_d - 1.0) + sdv * 10.5
			var shard := PackedVector2Array([
				sp + sdv * 6.5 + dir * 2.0, sp + dir * 3.4, sp - sdv * 2.6, sp - dir * 3.4,
			])
			ci.draw_colored_polygon(shard, _with_a(ice_white, 0.9 * alpha))
		ci.draw_line(m1, dir * (mouth_d + 5.0) + perp * 13.0, _with_a(ice_white, 0.8 * alpha), 1.8, true)
		ci.draw_line(m2, dir * (mouth_d + 5.0) - perp * 13.0, _with_a(ice_white, 0.8 * alpha), 1.8, true)
		if fire > 0.05:
			ci.draw_circle(dir * (mouth_d + 5.0), 4.0 + 6.0 * fire, Color(0.78, 0.95, 1.0, 0.5 * fire * alpha))
	else:
		if fire > 0.05:
			ci.draw_circle(dir * (mouth_d + 3.0), 3.0 + 5.0 * fire, Color(1.0, 0.85, 0.9, 0.5 * fire * alpha))


static func _tower_dendritic(ci: CanvasItem, branch: String, level: int, _aim: float, col: Color, accent: Color, _fire: float, phase: float, alpha: float) -> void:
	var dk: Color = col.darkened(0.58)
	dk.a = alpha
	var dk2: Color = col.darkened(0.40)
	dk2.a = alpha
	var teal := Color(0.42, 0.95, 0.66)
	var teal_l := Color(0.80, 1.0, 0.90)
	var gold_l := Color(1.0, 0.90, 0.50)
	ci.draw_circle(Vector2.ZERO, 40.0, _with_a(col, 0.050 * alpha))
	ci.draw_circle(Vector2.ZERO, 25.0, _with_a(col, 0.125 * alpha))
	if branch == "empower":
		ci.draw_circle(Vector2.ZERO, 25.0, _with_a(gold_l, 0.10 * alpha))
		ci.draw_arc(Vector2.ZERO, 22.5, 0.0, TAU, 30, _with_a(gold_l, 0.62 * alpha), 2.6, true)
		ci.draw_arc(Vector2.ZERO, 22.5, 0.0, TAU, 30, _with_a(gold_l, 0.16 * alpha), 8.0, true)
		for i in range(5):
			var ra: float = float(i) * TAU / 5.0 + phase * 0.35
			var rdv := Vector2(cos(ra), sin(ra))
			var rl: float = 24.5 + 3.0 * sin(phase * 3.0 + float(i) * 1.2) + 2.0 * float(level - 2)
			var rcol: Color = gold_l if (i % 2 == 0) else accent
			ci.draw_line(rdv * 22.0, rdv * rl, _with_a(rcol, 0.75 * alpha), 2.4, true)
			ci.draw_circle(rdv * rl, 2.2, _with_a(gold_l, 0.9 * alpha))
		for i in range(3):
			var ca: float = -PI * 0.5 + (float(i) - 1.0) * 0.62
			var cdv := Vector2(cos(ca), sin(ca))
			var cbase: Vector2 = cdv * 21.0
			var cperp := Vector2(-cdv.y, cdv.x)
			var crown := PackedVector2Array([
				cbase + cdv * 8.0, cbase + cperp * 3.4, cbase - cdv * 2.0, cbase - cperp * 3.4,
			])
			ci.draw_colored_polygon(crown, _with_a(gold_l, 0.92 * alpha))
	elif branch == "haste":
		ci.draw_circle(Vector2.ZERO, 25.0, _with_a(teal, 0.10 * alpha))
		for i in range(3):
			var rp: float = fposmod(phase * 0.22 + float(i) / 3.0, 1.0)
			var rr: float = 17.0 + rp * 11.0
			ci.draw_arc(Vector2.ZERO, rr, 0.0, TAU, 30, _with_a(teal_l, (1.0 - rp) * 0.62 * alpha), 2.2, true)
		ci.draw_arc(Vector2.ZERO, 22.0, phase * 0.8, phase * 0.8 + PI * 0.6, 12, _with_a(teal, 0.78 * alpha), 2.4, true)
		ci.draw_arc(Vector2.ZERO, 22.0, phase * 0.8 + PI, phase * 0.8 + PI * 1.6, 12, _with_a(teal, 0.78 * alpha), 2.4, true)
	var dend_col: Color = col
	var tip_col: Color = accent
	if branch == "haste":
		tip_col = teal_l
		dend_col = col.lerp(teal, 0.30)
	elif branch == "empower":
		tip_col = gold_l
	for i in range(6):
		var a: float = float(i) * TAU / 6.0 + 0.35 + 0.10 * sin(phase * 0.9 + float(i) * 1.7)
		var dv := Vector2(cos(a), sin(a))
		var dvp := Vector2(-dv.y, dv.x)
		var ln: float = 24.5 + 2.5 * sin(phase * 1.3 + float(i) * 2.1) + 1.5 * float(level - 1)
		var bend: float = 2.6 * sin(phase + float(i) * 1.9)
		var p0: Vector2 = dv * 10.5
		var pm: Vector2 = dv * (ln * 0.58) + dvp * bend
		var pt: Vector2 = dv * ln + dvp * bend * 0.4
		ci.draw_polyline(PackedVector2Array([p0, pm, pt]), dk, 4.4, true)
		ci.draw_polyline(PackedVector2Array([p0, pm, pt]), _with_a(dend_col, alpha), 2.6, true)
		if i % 2 == 0:
			var fork_dir: Vector2 = (pt - pm).normalized()
			var fperp := Vector2(-fork_dir.y, fork_dir.x)
			var fe: Vector2 = pm + (fork_dir * 0.7 + fperp * 0.7) * (ln * 0.28)
			ci.draw_line(pm, fe, _with_a(dend_col.darkened(0.15), alpha), 2.2, true)
		ci.draw_circle(pt, 2.6, _with_a(tip_col, 0.95 * alpha))
	ci.draw_circle(Vector2.ZERO, 14.8, dk)
	ci.draw_circle(Vector2.ZERO, 13.0, _with_a(col, alpha))
	ci.draw_circle(Vector2.ZERO, 8.6, dk2)
	ci.draw_circle(Vector2(-1.0, 0.5), 5.0, dk2)
	ci.draw_circle(Vector2(-2.2, -0.9), 2.2, _with_a(accent, 0.72 * alpha))
	ci.draw_circle(Vector2(-5.2, -5.8), 2.8, Color(1.0, 1.0, 0.92, 0.42 * alpha))
	if branch == "empower":
		ci.draw_circle(Vector2.ZERO, 3.2 + 0.8 * sin(phase * 3.0), _with_a(gold_l, 0.8 * alpha))
	elif branch == "haste":
		ci.draw_circle(Vector2.ZERO, 3.2 + 0.8 * sin(phase * 3.0), _with_a(teal_l, 0.8 * alpha))
	else:
		ci.draw_circle(Vector2.ZERO, 2.6 + 0.5 * sin(phase * 2.0), _with_a(accent, 0.55 * alpha))


static func _enemy_virus_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float) -> void:
	var spike_col: Color = _with_a(accent.lerp(col, 0.35), alpha * 0.95)
	var knob_col: Color = _with_a(accent, alpha)
	var rot: float = t * 0.55
	for i in range(6):
		var ang: float = rot + float(i) * TAU / 6.0
		var dv := Vector2(cos(ang), sin(ang))
		var outer: float = r * (1.42 + 0.13 * sin(t * 4.0 + float(i) * 1.7))
		ci.draw_line(dv * r * 0.85, dv * outer, spike_col, 2.4, true)
		if i % 2 == 0:
			ci.draw_circle(dv * outer, 2.3, knob_col)
	ci.draw_circle(Vector2.ZERO, r * 1.04, Color(0.20, 0.04, 0.08, alpha))
	ci.draw_circle(Vector2.ZERO, r * 0.92, _with_a(col, alpha))
	ci.draw_circle(Vector2.ZERO, r * 0.55, Color(0.50, 0.10, 0.17, alpha))
	ci.draw_circle(Vector2(-r * 0.28, -r * 0.30), r * 0.30, _with_a(accent, alpha * 0.55))
	ci.draw_circle(Vector2(r * 0.25, r * 0.28), r * 0.16, Color(0.75, 0.22, 0.30, alpha * 0.8))


static func _enemy_bacteria_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float) -> void:
	for i in range(2):
		var pts := PackedVector2Array()
		for k in range(5):
			var kf: float = float(k) / 4.0
			var x: float = -r * 1.0 - kf * r * 1.45
			var y: float = sin(t * 7.0 - kf * 3.4 + float(i) * 2.3) * r * 0.30 * (0.25 + kf) + (float(i) - 0.5) * r * 0.45 * kf
			pts.append(Vector2(x, y))
		ci.draw_polyline(pts, _with_a(accent, 0.62 * alpha), 1.8, true)
	var half_len: float = r * 1.42
	var w: float = r * 0.72
	var c: float = half_len - w
	var dark := Color(0.20, 0.09, 0.36, alpha)
	ci.draw_rect(Rect2(-c, -w * 1.06, c * 2.0, w * 2.12), dark)
	ci.draw_circle(Vector2(-c, 0.0), w * 1.06, dark)
	ci.draw_circle(Vector2(c, 0.0), w * 1.06, dark)
	ci.draw_rect(Rect2(-c, -w, c * 2.0, w * 2.0), _with_a(col, alpha))
	ci.draw_circle(Vector2(-c, 0.0), w, _with_a(col, alpha))
	ci.draw_circle(Vector2(c, 0.0), w, _with_a(col, alpha))
	ci.draw_circle(Vector2(-c * 0.45, w * 0.12), w * 0.26, _with_a(accent, 0.55 * alpha))
	ci.draw_circle(Vector2(c * 0.10, -w * 0.28), w * 0.22, _with_a(accent, 0.50 * alpha))
	ci.draw_circle(Vector2(c * 0.62, w * 0.18), w * 0.20, _with_a(accent, 0.50 * alpha))
	ci.draw_circle(Vector2(-c * 0.05, w * 0.05), w * 0.42, Color(0.34, 0.16, 0.58, alpha * 0.85))
	ci.draw_circle(Vector2(-c * 0.35, -w * 0.42), w * 0.30, Color(1.0, 1.0, 1.0, 0.26 * alpha))


static func _enemy_spore_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float, dir: Vector2) -> void:
	for i in range(3):
		var back: float = r * (1.35 + float(i) * 0.62) + 2.0 * sin(t * 9.0 + float(i) * 1.4)
		var side: Vector2 = Vector2(-dir.y, dir.x) * sin(t * 7.0 + float(i)) * 2.2
		ci.draw_circle(-dir * back + side, r * (0.48 - float(i) * 0.11), _with_a(accent, (0.38 - float(i) * 0.11) * alpha))
	ci.draw_circle(Vector2.ZERO, r * 1.08, Color(0.10, 0.30, 0.08, alpha))
	ci.draw_circle(Vector2.ZERO, r * 0.96, _with_a(col, alpha))
	ci.draw_circle(Vector2(-r * 0.28, -r * 0.30), r * 0.36, _with_a(accent, 0.78 * alpha))
	for i in range(2):
		var a: float = t * 3.6 + float(i) * PI
		ci.draw_circle(Vector2(cos(a), sin(a)) * r * 0.62, r * 0.25, _with_a(accent, 0.92 * alpha))


static func _enemy_sprinter_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float, sprinting: bool) -> void:
	var dk := Color(0.28, 0.16, 0.03, alpha)
	var dk2 := Color(0.50, 0.32, 0.08, alpha)
	var wave_speed: float = 15.0 if sprinting else 9.0
	for k in range(2):
		var pts := PackedVector2Array()
		for i in range(6):
			var f: float = float(i) / 5.0
			var x: float = -r * 0.72 - f * r * (2.1 if sprinting else 2.6)
			var y: float = (float(k) - 0.5) * r * 0.45 + sin(t * wave_speed - f * 4.6 + float(k) * 1.9) * (1.6 + 4.2 * f) * (0.55 + 0.45 * f)
			pts.append(Vector2(x, y))
		ci.draw_polyline(pts, _with_a(accent, 0.78 * alpha), 1.8 if not sprinting else 2.4, true)
	var out := PackedVector2Array()
	var inn := PackedVector2Array()
	for i in range(14):
		var a: float = float(i) * TAU / 14.0
		var cs: float = cos(a)
		var sn: float = sin(a)
		var taper: float = 0.62 + 0.38 * cs
		var bx: float = cs * r * 1.32
		var by: float = sn * r * 0.82 * taper
		out.append(Vector2(bx * 1.08, by * 1.10))
		inn.append(Vector2(bx * 0.94, by * 0.90))
	ci.draw_colored_polygon(out, dk)
	ci.draw_colored_polygon(inn, _with_a(col, alpha))
	ci.draw_circle(Vector2(r * 0.18, 0.0), r * 0.42, dk2)
	ci.draw_circle(Vector2(r * 0.10, -r * 0.06), r * 0.20, _with_a(accent, 0.70 * alpha))
	ci.draw_circle(Vector2(-r * 0.25, -r * 0.38), r * 0.22, Color(1.0, 1.0, 0.90, 0.50 * alpha))
	ci.draw_line(Vector2(-r * 0.95, 0.0), Vector2(-r * 1.55, 0.0), dk, 3.2, true)
	if sprinting:
		ci.draw_circle(Vector2.ZERO, r * 1.60, _with_a(col, 0.22 * alpha))
		for k in range(3):
			var yy: float = (float(k) - 1.0) * r * 0.62
			var x0: float = -r * (1.35 + 0.5 * float(k % 2))
			ci.draw_line(Vector2(x0, yy), Vector2(x0 - r * 1.45, yy), Color(1.0, 0.95, 0.70, 0.58 * alpha), 2.0, true)


static func _enemy_shield_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float, sr: float) -> void:
	var dk := Color(0.04, 0.12, 0.24, alpha)
	var dk2 := Color(0.10, 0.28, 0.50, alpha)
	var hex_r: float = r * 1.95
	if sr > 0.005:
		var rot: float = t * 0.8
		var hp := PackedVector2Array()
		for i in range(6):
			var a: float = rot + float(i) * TAU / 6.0
			hp.append(Vector2(cos(a), sin(a)) * hex_r)
		ci.draw_colored_polygon(hp, Color(0.40, 0.84, 1.0, (0.05 + 0.06 * sr) * alpha))
		var hp_loop := hp.duplicate()
		hp_loop.append(hp[0])
		ci.draw_polyline(hp_loop, Color(0.40, 0.86, 1.0, 0.18 * sr * alpha), 6.0, true)
		for i in range(6):
			var seg: float = clampf(sr * 6.0 - float(i), 0.0, 1.0)
			if seg <= 0.03:
				continue
			var p0: Vector2 = hp[i]
			var p1: Vector2 = hp[(i + 1) % 6]
			var pe: Vector2 = p0.lerp(p1, seg)
			ci.draw_line(p0, pe, Color(0.86, 0.98, 1.0, 0.86 * alpha), 2.2, true)
			ci.draw_circle(p0, 2.3, Color(0.92, 0.99, 1.0, 0.92 * alpha))
		ci.draw_arc(Vector2.ZERO, hex_r + 2.5 + 1.2 * sin(t * 4.0), 0.0, TAU, 24, Color(0.50, 0.90, 1.0, 0.22 * sr * alpha), 1.3, true)
	ci.draw_circle(Vector2.ZERO, r * 1.06, dk)
	ci.draw_circle(Vector2.ZERO, r * 0.92, _with_a(col, alpha))
	ci.draw_circle(Vector2.ZERO, r * 0.56, dk2)
	ci.draw_circle(Vector2(-r * 0.28, -r * 0.30), r * 0.32, _with_a(accent, 0.72 * alpha))
	ci.draw_circle(Vector2(r * 0.22, r * 0.26), r * 0.16, Color(0.16, 0.42, 0.70, 0.8 * alpha))


static func _enemy_splitter_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float) -> void:
	var dk := Color(0.04, 0.22, 0.16, alpha)
	var dk2 := Color(0.09, 0.38, 0.28, alpha)
	var sq: float = 0.5 + 0.5 * sin(t * 3.2)
	var waist: float = lerpf(0.46, 0.74, sq)
	var l: float = r * 1.30 * (1.0 - 0.06 * sq)
	var w: float = r * 0.88
	var out := PackedVector2Array()
	var inn := PackedVector2Array()
	var n: int = 18
	for i in range(n):
		var a: float = float(i) * TAU / float(n)
		var ca: float = cos(a)
		var sa: float = sin(a)
		var pin: float = waist + (1.0 - waist) * pow(absf(ca), 1.6)
		var vx: float = ca * l
		var vy: float = sa * w * pin
		out.append(Vector2(vx * 1.07, vy * 1.09))
		inn.append(Vector2(vx * 0.94, vy * 0.91))
	ci.draw_colored_polygon(out, dk)
	ci.draw_colored_polygon(inn, _with_a(col, alpha))
	var crease: float = w * waist * 0.72
	ci.draw_line(Vector2(0.0, -crease), Vector2(0.0, crease), dk, 2.4, true)
	ci.draw_line(Vector2(-1.2, -crease * 0.6), Vector2(-1.2, crease * 0.6), Color(1.0, 1.0, 0.95, 0.28 * alpha), 1.4, true)
	for sgn in [-1.0, 1.0]:
		var nc: Vector2 = Vector2(sgn * l * 0.46, 0.0)
		ci.draw_circle(nc, r * 0.40, dk2)
		ci.draw_circle(nc + Vector2(-r * 0.08, -r * 0.10), r * 0.17, _with_a(accent, 0.72 * alpha))
	ci.draw_circle(Vector2(-l * 0.25, w * 0.42), 1.9, _with_a(accent, 0.70 * alpha))
	ci.draw_circle(Vector2(l * 0.30, -w * 0.40), 1.7, _with_a(accent, 0.60 * alpha))
	ci.draw_circle(Vector2(-l * 0.35, -w * 0.42), r * 0.16, Color(1.0, 1.0, 1.0, 0.34 * alpha))


static func _enemy_boss_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float, sr: float, enraged: bool) -> void:
	var aura_p: float = 0.5 + 0.5 * sin(t * (9.0 if enraged else 3.0))
	ci.draw_circle(Vector2.ZERO, r * 1.95 + 3.0 * aura_p, _with_a(Color(1.0, 0.42, 0.20) if enraged else col, (0.16 if enraged else 0.10) * alpha))
	ci.draw_arc(Vector2.ZERO, r * 1.58 + 2.5 * aura_p, 0.0, TAU, 40, Color(1.0, 0.48 if enraged else 0.30, 0.30, (0.32 + 0.30 * aura_p) * alpha), 2.5, true)
	var rot: float = t * (1.7 if enraged else 0.9)
	for i in range(8):
		var ang: float = rot + float(i) * TAU / 8.0
		var dv := Vector2(cos(ang), sin(ang))
		var gold: bool = (i % 2 == 0)
		var sc: Color = accent if gold else (Color(1.0, 0.50, 0.20) if enraged else Color(1.0, 0.34, 0.44))
		ci.draw_line(dv * r * 1.04, dv * r * (1.42 + 0.08 * sin(t * 5.0 + float(i))), _with_a(sc, alpha), 4.2 if gold else 3.0, true)
		if gold:
			ci.draw_circle(dv * r * 1.38, 3.4, _with_a(accent, alpha))
	ci.draw_circle(Vector2.ZERO, r * 1.12, Color(0.16, 0.02, 0.07, alpha))
	ci.draw_circle(Vector2.ZERO, r, _with_a(col, alpha))
	ci.draw_circle(Vector2.ZERO, r * 0.82, Color(0.52, 0.07, 0.15, alpha))
	ci.draw_arc(Vector2.ZERO, r * 0.82, -rot * 1.3, -rot * 1.3 + PI * 0.8, 16, _with_a(accent, 0.78 * alpha), 2.6, true)
	ci.draw_arc(Vector2.ZERO, r * 0.82, -rot * 1.3 + PI, -rot * 1.3 + PI * 1.8, 16, _with_a(accent, 0.78 * alpha), 2.6, true)
	ci.draw_arc(Vector2.ZERO, r * 0.62, rot * 0.8, rot * 0.8 + TAU, 24, Color(0.28, 0.03, 0.08, alpha), 2.4, true)
	ci.draw_circle(Vector2.ZERO, r * 0.42, Color(0.32, 0.03, 0.09, alpha))
	ci.draw_circle(Vector2.ZERO, r * 0.27 + 2.0 * sin(t * 5.0), Color(1.0, 0.62, 0.28, alpha * 0.95) if enraged else Color(1.0, 0.72, 0.34, alpha * 0.92))
	ci.draw_circle(Vector2(-r * 0.15, -r * 0.17), r * 0.19, Color(1.0, 0.93, 0.72, 0.40 * alpha))
	ci.draw_circle(Vector2(-r * 0.42, -r * 0.48), r * 0.26, Color(1.0, 1.0, 1.0, 0.20 * alpha))
	if sr > 0.005:
		var hrot: float = -t * 0.6
		var hr: float = r * 1.85
		var hp := PackedVector2Array()
		for i in range(6):
			var ha: float = hrot + float(i) * TAU / 6.0
			hp.append(Vector2(cos(ha), sin(ha)) * hr)
		var hp_loop := hp.duplicate()
		hp_loop.append(hp[0])
		ci.draw_polyline(hp_loop, Color(0.40, 0.86, 1.0, 0.18 * sr * alpha), 8.0, true)
		for i in range(6):
			var seg: float = clampf(sr * 6.0 - float(i), 0.0, 1.0)
			if seg <= 0.03:
				continue
			var p0: Vector2 = hp[i]
			var p1: Vector2 = hp[(i + 1) % 6]
			var pe: Vector2 = p0.lerp(p1, seg)
			ci.draw_line(p0, pe, Color(0.86, 0.98, 1.0, 0.85 * alpha), 3.0, true)
			ci.draw_circle(p0, 3.2, Color(0.92, 0.99, 1.0, 0.90 * alpha))
	if enraged:
		for i in range(6):
			var fa: float = -t * 2.4 + float(i) * TAU / 6.0
			var fdv := Vector2(cos(fa), sin(fa))
			var fl: float = r * (1.92 + 0.24 * sin(t * 12.0 + float(i) * 1.7))
			ci.draw_line(fdv * r * 1.45, fdv * fl, Color(1.0, 0.55, 0.22, 0.80 * alpha), 4.0, true)
			ci.draw_circle(fdv * fl, 2.6, Color(1.0, 0.86, 0.45, 0.90 * alpha))


static func _enemy_aerosol_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float, dir: Vector2) -> void:
	var dk := Color(0.12, 0.26, 0.36, alpha)
	ci.draw_circle(Vector2.ZERO, r * 1.95, _with_a(col, 0.10 * alpha))
	var back: Vector2 = -dir
	for i in range(3):
		var bf: float = r * (1.25 + 0.62 * float(i)) + 2.5 * sin(t * 4.5 + float(i) * 1.6)
		var side: Vector2 = Vector2(-dir.y, dir.x) * sin(t * 3.6 + float(i) * 2.2) * (2.2 + float(i) * 1.4)
		ci.draw_circle(back * bf + side, r * (0.62 - 0.13 * float(i)), _with_a(col.lightened(0.2), (0.26 - 0.07 * float(i)) * alpha))
	var drops: Array = [
		[Vector2(-r * 0.86, r * 0.52), 0.52], [Vector2(r * 0.72, -r * 0.58), 0.48],
		[Vector2(r * 0.58, r * 0.72), 0.40], [Vector2(-r * 0.32, -r * 0.88), 0.36],
	]
	for i in range(drops.size()):
		var dp: Vector2 = drops[i][0] + Vector2(sin(t * 3.0 + float(i) * 1.7), cos(t * 2.6 + float(i) * 1.3)) * 1.4
		var dr: float = r * float(drops[i][1])
		ci.draw_circle(dp, dr * 1.08, dk)
		ci.draw_circle(dp, dr, _with_a(col, alpha))
		if i < 2:
			ci.draw_circle(dp + Vector2(-dr * 0.30, -dr * 0.32), dr * 0.34, Color(1.0, 1.0, 1.0, 0.72 * alpha))
	var sway: Vector2 = Vector2(sin(t * 2.4) * 1.2, cos(t * 2.0) * 1.0)
	ci.draw_circle(sway, r * 1.02, dk)
	ci.draw_circle(sway, r * 0.88, _with_a(col, alpha))
	ci.draw_circle(sway + Vector2(-r * 0.24, -r * 0.28), r * 0.34, _with_a(accent, 0.85 * alpha))
	ci.draw_circle(sway + Vector2(-r * 0.34, -r * 0.38), r * 0.15, Color(1.0, 1.0, 1.0, 0.85 * alpha))
	for i in range(2):
		var oa: float = t * 2.8 + float(i) * PI
		ci.draw_circle(Vector2(cos(oa), sin(oa)) * r * 1.15, r * 0.22, _with_a(accent, 0.70 * alpha))


static func _enemy_phage_body(ci: CanvasItem, r: float, col: Color, accent: Color, t: float, alpha: float) -> void:
	var dk := Color(0.12, 0.10, 0.30, alpha)
	ci.draw_circle(Vector2(r * 0.15, 0.0), r * 2.0, _with_a(col, 0.11 * alpha))
	ci.draw_circle(Vector2(r * 0.30, 0.0), r * 1.1, _with_a(col, 0.10 * alpha))
	for i in range(3):
		var sgn: float = 1.0 if (i % 2 == 0) else -1.0
		var kk: float = float(i >> 1)
		var base: Vector2 = Vector2(-r * 0.52, sgn * r * 0.12)
		var mid: Vector2 = Vector2(-r * (1.02 + 0.10 * kk), sgn * r * (0.34 + 0.26 * kk) + sin(t * 5.0 + float(i) * 1.8) * r * 0.22)
		var tip: Vector2 = Vector2(-r * (1.52 + 0.16 * kk) + sin(t * 4.2 + float(i) * 2.1) * r * 0.22, sgn * r * (0.72 + 0.34 * kk) + cos(t * 5.6 + float(i) * 1.4) * r * 0.28)
		ci.draw_polyline(PackedVector2Array([base, mid, tip]), dk, 3.4, true)
		ci.draw_polyline(PackedVector2Array([base, mid, tip]), _with_a(accent, 0.82 * alpha), 1.8, true)
		ci.draw_circle(tip, 2.0, _with_a(accent, 0.9 * alpha))
	ci.draw_line(Vector2(-r * 0.28, 0.0), Vector2(-r * 0.76, 0.0), dk, 4.6, true)
	ci.draw_line(Vector2(-r * 0.28, 0.0), Vector2(-r * 0.76, 0.0), _with_a(col.lightened(0.15), alpha), 2.6, true)
	ci.draw_circle(Vector2(-r * 0.30, 0.0), r * 0.28, dk)
	ci.draw_circle(Vector2(-r * 0.30, 0.0), r * 0.18, _with_a(accent, 0.9 * alpha))
	var hc: Vector2 = Vector2(r * 0.38, 0.0)
	var hr: float = r * 0.74
	var hrot: float = t * 0.35
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in range(6):
		var a: float = hrot + float(i) * TAU / 6.0 + PI / 6.0
		var dv := Vector2(cos(a), sin(a))
		outer.append(hc + dv * hr * 1.08)
		inner.append(hc + dv * hr)
	ci.draw_colored_polygon(outer, dk)
	ci.draw_colored_polygon(inner, _with_a(col, alpha))
	for i in range(3):
		ci.draw_line(hc, inner[i * 2], _with_a(accent, 0.42 * alpha), 1.5, true)
	ci.draw_circle(hc + Vector2(-hr * 0.10, -hr * 0.06), hr * 0.42, _with_a(accent, 0.36 * alpha))
	ci.draw_circle(hc + Vector2(-hr * 0.28, -hr * 0.32), hr * 0.20, Color(1.0, 1.0, 1.0, 0.62 * alpha))
	ci.draw_arc(hc, hr, hrot + PI * 0.9, hrot + PI * 1.6, 8, Color(1.0, 1.0, 1.0, 0.35 * alpha), 1.8, true)
