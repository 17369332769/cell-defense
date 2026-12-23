extends RefCounted
## 战场地图图层：主题背景、显微景深/氛围、静态合批格网、障碍物、流场路线、持续区域、预警与出入口/器官核心。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE
const UITheme := preload("res://scripts/ui_theme.gd")

const VIEW_W := 1152.0
const VIEW_H := 648.0
const AMBIENT_MOTES := 18
const V8_PROP_FPS := 7.0

var r  # host Renderer (Node2D)
var b  # BatchCanvas

var themes: Dictionary = {}
var grid_lines := PackedVector2Array()
var grid_mesh: ArrayMesh = null
var grid_mesh_key: String = ""
var blocked_shadow_mesh: ArrayMesh = null
var blocked_sprite_mesh: ArrayMesh = null
var blocked_mesh_key: String = ""
var route_cache_pts := PackedVector2Array()
var route_cache_cum := PackedFloat32Array()
var route_cache_sig: String = ""


func setup(host) -> void:
	r = host
	b = host._batch


func init_static() -> void:
	build_grid()
	build_themes()


func reset_cache() -> void:
	route_cache_pts = PackedVector2Array()
	route_cache_cum = PackedFloat32Array()
	route_cache_sig = ""


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


func build_grid() -> void:
	var pts := PackedVector2Array()
	var fx: float = Data.FIELD_ORIGIN.x
	var fy: float = Data.FIELD_ORIGIN.y
	var fw: float = float(Data.GRID_COLS) * Data.GRID
	var fh: float = float(Data.GRID_ROWS) * Data.GRID
	for c in range(Data.GRID_COLS + 1):
		var x: float = fx + float(c) * Data.GRID + 0.5
		pts.append(Vector2(x, fy))
		pts.append(Vector2(x, fy + fh))
	for row in range(Data.GRID_ROWS + 1):
		var y: float = fy + float(row) * Data.GRID + 0.5
		pts.append(Vector2(fx, y))
		pts.append(Vector2(fx + fw, y))
	grid_lines = pts


func build_themes() -> void:
	var rng := RandomNumberGenerator.new()

	rng.seed = 20261218
	var cols_p: Array = [
		Color(0.35, 0.85, 0.95), Color(0.35, 0.95, 0.62), Color(0.72, 0.55, 1.0),
		Color(1.0, 0.62, 0.45), Color(0.45, 0.75, 1.0),
	]
	var bp: Array = []
	for i in range(48):
		var big: bool = (i % 4 == 0)
		bp.append({
			"x": rng.randf_range(0.0, VIEW_W + 80.0), "y": rng.randf_range(0.0, VIEW_H + 80.0),
			"r": rng.randf_range(10.0, 24.0) if big else rng.randf_range(1.8, 5.5),
			"vx": rng.randf_range(-6.0, 6.0), "vy": rng.randf_range(-8.0, 4.0),
			"a": rng.randf_range(0.022, 0.055) if big else rng.randf_range(0.07, 0.19),
			"col": cols_p[i % cols_p.size()], "kind": "ring" if big else "dot",
			"ph": rng.randf_range(0.0, TAU),
		})
	themes["petri"] = {
		"bg": Color(0.024, 0.055, 0.094), "bloom": Color(0.105, 0.225, 0.305),
		"bokeh": bp, "rock": "agar", "decor": Color(0.45, 0.85, 0.95),
	}

	rng.seed = 20261219
	var cols_v: Array = [
		Color(1.0, 0.35, 0.38), Color(1.0, 0.55, 0.55), Color(0.85, 0.22, 0.30),
		Color(1.0, 0.66, 0.45), Color(0.72, 0.32, 0.52),
	]
	var bv: Array = []
	for i in range(40):
		var big: bool = (i % 3 == 0)
		bv.append({
			"x": rng.randf_range(0.0, VIEW_W + 80.0), "y": rng.randf_range(0.0, VIEW_H + 80.0),
			"r": rng.randf_range(6.0, 14.0) if big else rng.randf_range(1.5, 4.0),
			"vx": rng.randf_range(-12.0, 12.0), "vy": rng.randf_range(-7.0, 7.0),
			"a": rng.randf_range(0.05, 0.10) if big else rng.randf_range(0.06, 0.15),
			"col": cols_v[i % cols_v.size()], "kind": "rbc" if big else "dot",
			"ph": rng.randf_range(0.0, TAU),
		})
	themes["vessel"] = {
		"bg": Color(0.070, 0.020, 0.032), "bloom": Color(0.300, 0.095, 0.120),
		"bokeh": bv, "rock": "clot", "decor": Color(0.95, 0.42, 0.45),
	}

	rng.seed = 20261220
	var cols_m: Array = [
		Color(1.0, 0.80, 0.42), Color(1.0, 0.66, 0.28), Color(0.74, 0.54, 0.86),
		Color(1.0, 0.92, 0.70), Color(0.85, 0.60, 0.34),
	]
	var bm: Array = []
	for i in range(48):
		var big: bool = (i % 4 == 0)
		bm.append({
			"x": rng.randf_range(0.0, VIEW_W + 80.0), "y": rng.randf_range(0.0, VIEW_H + 80.0),
			"r": rng.randf_range(6.0, 18.0) if big else rng.randf_range(1.2, 3.6),
			"vx": rng.randf_range(-5.0, 5.0), "vy": rng.randf_range(-9.0, 2.0),
			"a": rng.randf_range(0.04, 0.085) if big else rng.randf_range(0.08, 0.22),
			"col": cols_m[i % cols_m.size()], "kind": "droplet" if big else "dot",
			"ph": rng.randf_range(0.0, TAU),
		})
	themes["marrow"] = {
		"bg": Color(0.072, 0.050, 0.056), "bloom": Color(0.275, 0.185, 0.130),
		"bokeh": bm, "rock": "bone", "decor": Color(1.0, 0.78, 0.42),
	}

	rng.seed = 20261221
	var cols_l: Array = [
		Color(0.45, 0.95, 0.68), Color(0.62, 1.0, 0.82), Color(0.35, 0.85, 0.78),
		Color(0.85, 1.0, 0.60), Color(0.55, 0.90, 0.95),
	]
	var bl: Array = []
	for i in range(46):
		var big: bool = (i % 3 == 0)
		bl.append({
			"x": rng.randf_range(0.0, VIEW_W + 80.0), "y": rng.randf_range(0.0, VIEW_H + 80.0),
			"r": rng.randf_range(7.0, 15.0) if big else rng.randf_range(1.5, 4.2),
			"vx": rng.randf_range(-7.0, 7.0), "vy": rng.randf_range(-8.0, 3.0),
			"a": rng.randf_range(0.045, 0.09) if big else rng.randf_range(0.06, 0.16),
			"col": cols_l[i % cols_l.size()], "kind": "lymphocyte" if big else "dot",
			"ph": rng.randf_range(0.0, TAU),
		})
	themes["lymph"] = {
		"bg": Color(0.012, 0.050, 0.038), "bloom": Color(0.068, 0.230, 0.165),
		"bokeh": bl, "rock": "follicle", "decor": Color(0.42, 0.95, 0.66),
	}


func get_map() -> Dictionary:
	if r.game != null:
		var m = r.game.map
		if m is Dictionary and not m.is_empty():
			return m
	if Data.MAPS.size() > 0:
		return Data.MAPS[0]
	return {}


static func map_accent(map: Dictionary) -> Color:
	var a = map.get("accent", PALETTE.accent)
	return a if a is Color else PALETTE.accent


static func map_cell(map: Dictionary, key: String, fallback: Vector2i) -> Vector2i:
	var v = map.get(key, fallback)
	var cell: Vector2i = fallback
	if v is Vector2i:
		cell = v
	return Vector2i(clampi(cell.x, 0, Data.GRID_COLS - 1), clampi(cell.y, 0, Data.GRID_ROWS - 1))


static func entry_center(map: Dictionary) -> Vector2:
	return Data.cell_center(map_cell(map, "entry", Vector2i(0, 5)))


static func exit_center(map: Dictionary) -> Vector2:
	return Data.cell_center(map_cell(map, "exit", Vector2i(24, 5)))


func route_end_dir(_map: Dictionary, at_exit: bool) -> Vector2:
	var have_first: bool = false
	var have_second: bool = false
	var first := Vector2.ZERO
	var second := Vector2.ZERO
	var prev := Vector2.ZERO
	var last := Vector2.ZERO
	if r.game != null:
		var rv = r.game.get("route")
		if rv is Array:
			for c in rv:
				if not (c is Vector2i and Data.cell_in_bounds(c)):
					continue
				var p: Vector2 = Data.cell_center(c)
				if not have_first:
					first = p
					prev = p
					last = p
					have_first = true
				elif not have_second:
					if p.distance_to(first) > 1.0:
						second = p
						prev = first
						last = p
						have_second = true
				elif p.distance_to(last) > 1.0:
					prev = last
					last = p
	if have_second:
		var dv: Vector2 = (last - prev) if at_exit else (second - first)
		if dv.length_squared() > 0.01:
			return dv.normalized()
	return Vector2.RIGHT


static func cell_hash(cell: Vector2i) -> int:
	return absi((cell.x * 73856093) ^ (cell.y * 19349663) ^ 0x5bd1e995)


static func hashf(h: int, salt: float) -> float:
	return fposmod(sin(float(h % 9973) + salt * 12.9898) * 43758.5453, 1.0)


static func bezier_pts(p0: Vector2, p1: Vector2, p2: Vector2, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		out.append(p0.lerp(p1, t).lerp(p1.lerp(p2, t), t))
	return out


func draw_background(theme: Dictionary, accent: Color, _map: Dictionary, map_key: String) -> void:
	var bg: Color = theme.get("bg", PALETTE.bg)
	var bloom: Color = theme.get("bloom", Color(0.105, 0.225, 0.305))
	var deep: Color = UITheme.C.bg_deep
	var now: float = r._time
	r.draw_rect(Rect2(0.0, 0.0, VIEW_W, VIEW_H), bg.lerp(deep, 0.38))

	var center := Vector2(VIEW_W * 0.5, 310.0)
	var tex: Texture2D = r._bg_texture_for(map_key)
	var art_drawn: bool = false
	if tex != null:
		var ts: Vector2 = tex.get_size()
		if ts.x > 1.0 and ts.y > 1.0:
			var dst := Rect2(0.0, Data.FIELD_TOP, VIEW_W, Data.FIELD_BOTTOM - Data.FIELD_TOP)
			r.draw_texture_rect_region(tex, dst, r._cover_src_rect(ts, dst.size))
			r.draw_rect(dst, Color(deep.r, deep.g, deep.b, r._map_veil_alpha(map_key)))
			r.draw_circle(center, 430.0, _with_a(UITheme.C.cyan.lerp(bloom, 0.55), 0.030))
			r.draw_circle(center, 250.0, _with_a(UITheme.C.cyan, 0.020))
			var edge_a: float = 0.85
			r.draw_rect(Rect2(0.0, 0.0, VIEW_W, Data.FIELD_TOP), Color(deep.r, deep.g, deep.b, edge_a))
			r.draw_rect(Rect2(0.0, Data.FIELD_BOTTOM, VIEW_W, VIEW_H - Data.FIELD_BOTTOM), Color(deep.r, deep.g, deep.b, edge_a))
			r.draw_rect(Rect2(0.0, Data.FIELD_TOP, VIEW_W, 3.0), _with_a(UITheme.C.cyan, 0.16))
			r.draw_rect(Rect2(0.0, Data.FIELD_BOTTOM - 3.0, VIEW_W, 3.0), _with_a(UITheme.C.pink, 0.14))
			art_drawn = true
			r._bg_tex_source = "art"

	if not art_drawn:
		r._bg_tex_source = "fallback"
		r.draw_circle(center, 800.0, _with_a(bloom, 0.12))
		r.draw_circle(center, 660.0, _with_a(bloom, 0.12))
		r.draw_circle(center, 530.0, _with_a(bloom, 0.12))
		r.draw_circle(center, 420.0, _with_a(bloom, 0.12))
		r.draw_circle(center, 325.0, _with_a(bloom, 0.12))
		r.draw_circle(center, 240.0, _with_a(bloom, 0.12))
		var b1: Vector2 = center + Vector2(cos(now * 0.11) * 280.0, sin(now * 0.17) * 110.0)
		var b2: Vector2 = center + Vector2(cos(now * 0.13 + 2.1) * 310.0, sin(now * 0.09 + 1.0) * 115.0)
		r.draw_circle(b1, 180.0, _with_a(accent.lerp(bloom, 0.55), 0.032))
		r.draw_circle(b2, 150.0, _with_a(bloom.lightened(0.28), 0.032))
		match str(theme.get("rock", "agar")):
			"clot":
				_decor_vessel(theme, now)
			"bone":
				_decor_marrow(theme, now)
			"follicle":
				_decor_lymph(accent, now)
			_:
				_decor_petri(accent, now)
		b.begin()
		_draw_bokeh(theme, now, 1, 1.0)
		_decor_atmosphere(accent, now)
		b.flush(r)
	else:
		b.begin()
		_draw_bokeh(theme, now, 3, 0.55)
		_decor_atmosphere(accent, now)
		b.flush(r)


func _draw_bokeh(theme: Dictionary, now: float, stride: int = 1, alpha_mul: float = 1.0) -> void:
	var list = theme.get("bokeh", [])
	if not (list is Array):
		return
	var idx: int = 0
	for bk in list:
		idx += 1
		if stride > 1 and idx % stride != 0:
			continue
		var bx: float = fposmod(float(bk["x"]) + now * float(bk["vx"]) + 40.0, VIEW_W + 80.0) - 40.0
		var by: float = fposmod(float(bk["y"]) + now * float(bk["vy"]) + 40.0, VIEW_H + 80.0) - 40.0
		var p := Vector2(bx, by)
		var col: Color = bk["col"]
		var rad: float = float(bk["r"])
		var a: float = float(bk["a"]) * (0.75 + 0.25 * sin(now * 0.7 + float(bk["ph"]))) * alpha_mul
		match str(bk["kind"]):
			"ring":
				b.disc(p, rad, Color(col.r, col.g, col.b, a * 0.55))
				b.ring(p, rad, Color(col.r, col.g, col.b, a * 1.5), false)
				b.disc(p, rad * 0.24, Color(col.r, col.g, col.b, a * 1.6))
			"rbc":
				b.disc(p, rad, Color(col.r, col.g, col.b, a * 0.95))
				b.disc(p, rad * 0.52, Color(col.r * 0.42, col.g * 0.30, col.b * 0.32, a * 0.95))
				b.ring(p, rad, Color(col.r, col.g, col.b, a * 1.6), false)
			"droplet":
				b.disc(p, rad, Color(col.r, col.g, col.b, a * 0.85))
				b.disc(p + Vector2(-rad * 0.3, -rad * 0.35), rad * 0.27, Color(1.0, 0.95, 0.80, a * 2.0))
				b.ring(p, rad, Color(col.r, col.g, col.b, a * 1.5), false)
			"lymphocyte":
				b.disc(p, rad, Color(col.r, col.g, col.b, a * 0.62))
				b.disc(p + Vector2(rad * 0.10, rad * 0.08), rad * 0.52, Color(col.r * 0.50, col.g * 0.70, col.b * 0.60, a * 1.60))
				b.disc(p + Vector2(-rad * 0.36, -rad * 0.38), rad * 0.2, Color(1.0, 1.0, 0.95, a * 1.7))
			_:
				b.disc(p, rad, Color(col.r, col.g, col.b, a))


func _decor_atmosphere(accent: Color, now: float) -> void:
	var cy: Color = UITheme.C.cyan
	var sl_col := Color(cy.r, cy.g, cy.b, 0.022)
	for i in range(6):
		b.rect(Rect2(0.0, Data.FIELD_TOP + 24.0 + float(i) * 84.0, VIEW_W, 1.0), sl_col)
	var field_h: float = Data.FIELD_BOTTOM - Data.FIELD_TOP
	var pk: Color = UITheme.C.pink
	for i in range(AMBIENT_MOTES):
		var fi: float = float(i)
		var base_x: float = fposmod(fi * 197.3 + 31.0, VIEW_W)
		var spd: float = 7.0 + fposmod(fi * 5.7, 9.0)
		var yy: float = Data.FIELD_BOTTOM - fposmod(fi * 83.1 + now * spd, field_h)
		var xx: float = base_x + sin(now * 0.35 + fi * 1.7) * 16.0
		var tw: float = 0.5 + 0.5 * sin(now * (0.8 + fposmod(fi * 0.13, 0.7)) + fi * 2.3)
		var rad: float = 1.0 + fposmod(fi * 0.37, 1.2)
		var mc: Color = accent.lerp(cy, 0.5) if (i % 3) != 0 else accent.lerp(pk, 0.45)
		b.disc(Vector2(xx, yy), rad, Color(mc.r, mc.g, mc.b, 0.06 + 0.10 * tw))
	var band_y: float = Data.FIELD_TOP + fposmod(now * 26.0, field_h)
	b.rect(Rect2(0.0, band_y, VIEW_W, 2.0), Color(cy.r, cy.g, cy.b, 0.035))


func _decor_petri(accent: Color, now: float) -> void:
	var center := Vector2(VIEW_W * 0.5, 306.0)
	var ring_col: Color = accent.lerp(Color(0.35, 0.80, 0.90), 0.5)
	for i in range(5):
		var rr: float = 112.0 + float(i) * 94.0 + sin(now * 0.25 + float(i) * 1.3) * 10.0
		var ra: float = 0.040 + 0.014 * sin(now * 0.4 + float(i) * 0.9)
		r.draw_arc(center, rr, 0.0, TAU, 48, Color(ring_col.r, ring_col.g, ring_col.b, ra), 1.3, true)
	var dish_c := Vector2(VIEW_W * 0.5, VIEW_H * 0.5)
	var glass := Color(0.72, 0.94, 1.0)
	r.draw_arc(dish_c, 600.0, 3.22, 3.82, 26, Color(glass.r, glass.g, glass.b, 0.10), 5.0, true)
	r.draw_arc(dish_c, 600.0, 3.22, 3.82, 26, Color(1.0, 1.0, 1.0, 0.065), 1.6, true)
	r.draw_arc(dish_c, 600.0, 0.24, 0.82, 26, Color(glass.r, glass.g, glass.b, 0.080), 4.0, true)
	for i in range(6):
		var a: float = lerpf(3.27, 3.77, float(i) / 5.0)
		var dv := Vector2(cos(a), sin(a))
		r.draw_line(dish_c + dv * 594.0, dish_c + dv * (604.0 + 7.0 * float(i % 2)), Color(glass.r, glass.g, glass.b, 0.10), 1.6, true)
	var drops: Array = [
		[Vector2(70.0, 96.0), 5.0], [Vector2(1084.0, 512.0), 6.2], [Vector2(984.0, 86.0), 4.0],
		[Vector2(44.0, 504.0), 4.4], [Vector2(612.0, 560.0), 3.2], [Vector2(430.0, 42.0), 3.0],
		[Vector2(1122.0, 188.0), 3.6],
	]
	for d in drops:
		var dp: Vector2 = d[0]
		var dr: float = float(d[1])
		r.draw_circle(dp, dr, Color(0.70, 0.92, 1.0, 0.07))
		r.draw_arc(dp, dr, 0.0, TAU, 12, Color(0.85, 0.98, 1.0, 0.22), 1.0, true)
		r.draw_circle(dp + Vector2(-dr * 0.32, -dr * 0.34), dr * 0.26, Color(1.0, 1.0, 1.0, 0.32))
	for i in range(4):
		var bx: float = 120.0 + float(i) * 285.0 + sin(now * 0.22 + float(i) * 1.9) * 18.0
		var by: float = fposmod(VIEW_H - (now * (9.0 + float(i) * 2.5) + float(i) * 97.0), VIEW_H + 40.0) - 20.0
		var br: float = 3.5 + float(i % 2) * 2.0
		r.draw_arc(Vector2(bx, by), br, 0.0, TAU, 12, Color(0.75, 0.94, 1.0, 0.16), 1.1, true)
		r.draw_circle(Vector2(bx - br * 0.3, by - br * 0.3), br * 0.28, Color(1.0, 1.0, 1.0, 0.22))


func _decor_vessel(theme: Dictionary, now: float) -> void:
	var dc: Color = theme.get("decor", Color(0.95, 0.42, 0.45))
	var wob: float = sin(now * 0.18) * 14.0
	var p1: PackedVector2Array = bezier_pts(Vector2(-60.0, 150.0 + wob), Vector2(300.0, 20.0 + wob), Vector2(640.0, 200.0 + wob), 12)
	var p2: PackedVector2Array = bezier_pts(Vector2(420.0, 680.0 - wob), Vector2(760.0, 400.0 - wob), Vector2(1220.0, 470.0 - wob), 12)
	var p3: PackedVector2Array = bezier_pts(Vector2(880.0, -20.0), Vector2(1000.0, 160.0), Vector2(1150.0, 330.0), 10)
	var p4: PackedVector2Array = bezier_pts(Vector2(60.0, 560.0 + wob * 0.6), Vector2(360.0, 660.0 - wob * 0.6), Vector2(700.0, 590.0), 10)
	for pts in [p1, p2, p3, p4]:
		var pv: PackedVector2Array = pts
		r.draw_polyline(pv, Color(dc.r, dc.g, dc.b, 0.042), 46.0, true)
		r.draw_polyline(pv, Color(dc.r * 0.65, dc.g * 0.65, dc.b * 0.65, 0.080), 14.0, true)
		r.draw_polyline(pv, Color(1.0, 0.78, 0.80, 0.060), 1.8, true)
	var wall_c := Vector2(VIEW_W * 0.5, VIEW_H * 0.5)
	r.draw_arc(wall_c, 520.0, 2.55, 3.35, 30, Color(dc.r, dc.g, dc.b, 0.035), 30.0, true)
	r.draw_arc(wall_c, 520.0, -0.55, 0.25, 30, Color(dc.r, dc.g, dc.b, 0.030), 26.0, true)
	var valves: Array = [[Vector2(336.0, 272.0), 26.0], [Vector2(792.0, 436.0), 30.0]]
	for v in valves:
		var vc: Vector2 = v[0]
		var vs: float = float(v[1])
		var top1: PackedVector2Array = bezier_pts(vc + Vector2(-vs, 0.0), vc + Vector2(-vs * 0.25, -vs * 0.62), vc, 6)
		var bot1: PackedVector2Array = bezier_pts(vc + Vector2(-vs, 0.0), vc + Vector2(-vs * 0.25, vs * 0.62), vc, 6)
		var top2: PackedVector2Array = bezier_pts(vc + Vector2(vs, 0.0), vc + Vector2(vs * 0.25, -vs * 0.62), vc, 6)
		var bot2: PackedVector2Array = bezier_pts(vc + Vector2(vs, 0.0), vc + Vector2(vs * 0.25, vs * 0.62), vc, 6)
		for lp in [top1, bot1, top2, bot2]:
			var pv: PackedVector2Array = lp
			r.draw_polyline(pv, Color(dc.r, dc.g, dc.b, 0.075), 2.6, true)
			r.draw_polyline(pv, Color(1.0, 0.74, 0.76, 0.055), 1.2, true)
		r.draw_line(vc + Vector2(0.0, -vs * 0.34), vc + Vector2(0.0, vs * 0.34), Color(0.10, 0.02, 0.03, 0.35), 2.0, true)


func _decor_marrow(theme: Dictionary, now: float) -> void:
	var dc: Color = theme.get("decor", Color(1.0, 0.78, 0.42))
	var s1: float = now * 0.15
	var strands: Array = [
		[Vector2(70.0, 86.0), Vector2(150.0, 132.0 + sin(s1) * 8.0), Vector2(255.0, 108.0)],
		[Vector2(118.0, 470.0), Vector2(200.0, 452.0), Vector2(305.0, 488.0 + sin(s1 + 1.0) * 8.0)],
		[Vector2(868.0, 92.0), Vector2(960.0, 140.0), Vector2(1088.0, 112.0 + sin(s1 + 2.0) * 8.0)],
		[Vector2(812.0, 486.0), Vector2(900.0, 440.0), Vector2(1040.0, 492.0 + sin(s1 + 3.0) * 8.0)],
		[Vector2(420.0, 82.0), Vector2(500.0, 118.0), Vector2(600.0, 86.0 + sin(s1 + 4.0) * 8.0)],
		[Vector2(330.0, 330.0), Vector2(400.0, 380.0), Vector2(520.0, 356.0 + sin(s1 + 5.0) * 8.0)],
		[Vector2(640.0, 560.0), Vector2(740.0, 500.0), Vector2(860.0, 548.0 + sin(s1 + 6.0) * 8.0)],
	]
	for st in strands:
		var pts: PackedVector2Array = bezier_pts(st[0], st[1], st[2], 8)
		r.draw_polyline(pts, Color(dc.r, dc.g, dc.b, 0.048), 9.0, true)
		r.draw_polyline(pts, Color(dc.r, dc.g, dc.b, 0.120), 1.6, true)
	var branches: Array = [
		[Vector2(150.0, 105.0), Vector2(176.0, 74.0)],
		[Vector2(200.0, 445.0), Vector2(228.0, 420.0)],
		[Vector2(960.0, 138.0), Vector2(986.0, 168.0)],
		[Vector2(900.0, 442.0), Vector2(922.0, 412.0)],
		[Vector2(400.0, 380.0), Vector2(372.0, 408.0)],
		[Vector2(400.0, 380.0), Vector2(436.0, 352.0)],
		[Vector2(740.0, 500.0), Vector2(770.0, 468.0)],
		[Vector2(740.0, 500.0), Vector2(704.0, 524.0)],
	]
	for br in branches:
		r.draw_line(br[0], br[1], Color(dc.r, dc.g, dc.b, 0.095), 5.0, true)
		r.draw_line(br[0], br[1], Color(dc.r, dc.g, dc.b, 0.15), 1.4, true)
	var fat: Array = [[Vector2(540.0, 210.0), 22.0], [Vector2(210.0, 540.0), 16.0], [Vector2(1010.0, 330.0), 18.0]]
	for f in fat:
		var fp: Vector2 = f[0]
		var fr: float = float(f[1]) + sin(s1 * 2.0 + fp.x * 0.01) * 1.5
		r.draw_circle(fp, fr, Color(1.0, 0.86, 0.50, 0.045))
		r.draw_arc(fp, fr, 0.0, TAU, 24, Color(1.0, 0.86, 0.50, 0.11), 1.5, true)
		r.draw_circle(fp + Vector2(-fr * 0.34, -fr * 0.36), fr * 0.2, Color(1.0, 0.96, 0.80, 0.22))
	for i in range(7):
		var sp: Vector2 = Vector2(80.0 + float(i) * 165.0, 120.0 + float((i * 137) % 440))
		r.draw_circle(sp, 1.6 + float(i % 2), Color(1.0, 0.86, 0.55, 0.13))


func _decor_lymph(accent: Color, now: float) -> void:
	var dc: Color = accent.lerp(Color(0.55, 1.0, 0.80), 0.35)
	var c := Vector2(VIEW_W * 0.5, VIEW_H * 0.5)
	r.draw_arc(c, 600.0, 3.22, 3.82, 26, Color(dc.r, dc.g, dc.b, 0.085), 5.0, true)
	r.draw_arc(c, 600.0, 3.22, 3.82, 26, Color(0.85, 1.0, 0.92, 0.055), 1.6, true)
	r.draw_arc(c, 600.0, 0.24, 0.82, 26, Color(dc.r, dc.g, dc.b, 0.070), 4.0, true)
	var wob: float = sin(now * 0.16) * 10.0
	var l1: PackedVector2Array = bezier_pts(Vector2(-40.0, 470.0 + wob), Vector2(300.0, 580.0 + wob), Vector2(640.0, 500.0 + wob), 10)
	var l2: PackedVector2Array = bezier_pts(Vector2(520.0, -20.0), Vector2(820.0, 90.0), Vector2(1200.0, 30.0 + wob), 10)
	for lp in [l1, l2]:
		var pv: PackedVector2Array = lp
		r.draw_polyline(pv, Color(dc.r, dc.g, dc.b, 0.038), 34.0, true)
		r.draw_polyline(pv, Color(dc.r, dc.g, dc.b, 0.080), 2.0, true)
	var foll: Array = [[Vector2(210.0, 190.0), 66.0], [Vector2(930.0, 430.0), 76.0], [Vector2(590.0, 112.0), 50.0]]
	for fo in foll:
		var fc: Vector2 = fo[0]
		var fr: float = float(fo[1])
		r.draw_circle(fc, fr, Color(dc.r, dc.g, dc.b, 0.028))
		r.draw_arc(fc, fr, 0.0, TAU, 40, Color(dc.r, dc.g, dc.b, 0.065), 1.8, true)
		r.draw_arc(fc, fr * 0.62, 0.0, TAU, 32, Color(dc.r, dc.g, dc.b, 0.048), 1.3, true)
		r.draw_circle(fc + Vector2(-fr * 0.16, -fr * 0.18), fr * 0.11, Color(dc.r, dc.g, dc.b, 0.070))
	for i in range(4):
		var vx: float = 120.0 + float(i) * 270.0 + sin(now * 0.2 + float(i)) * 12.0
		var vy: float = 88.0 if (i % 2) == 0 else 548.0
		r.draw_line(Vector2(vx - 14.0, vy + 5.0), Vector2(vx, vy), Color(dc.r, dc.g, dc.b, 0.11), 1.8, true)
		r.draw_line(Vector2(vx + 14.0, vy + 5.0), Vector2(vx, vy), Color(dc.r, dc.g, dc.b, 0.11), 1.8, true)


func draw_grid(accent: Color) -> void:
	var gkey: String = "%d|%d|%d" % [int(round(accent.r * 255.0)), int(round(accent.g * 255.0)), int(round(accent.b * 255.0))]
	if grid_mesh == null or grid_mesh_key != gkey:
		var saved_q: int = b.quad_count
		b.begin()
		var fx: float = Data.FIELD_ORIGIN.x
		var fy: float = Data.FIELD_ORIGIN.y
		var fw: float = float(Data.GRID_COLS) * Data.GRID
		var fh: float = float(Data.GRID_ROWS) * Data.GRID
		var field := Rect2(Data.FIELD_ORIGIN, Vector2(fw, fh))
		b.rect(field, Color(accent.r, accent.g, accent.b, 0.028))
		var chk: Color = Color(accent.r * 0.7 + 0.15, accent.g * 0.7 + 0.15, accent.b * 0.7 + 0.15, 0.018)
		for row in range(Data.GRID_ROWS):
			for c in range(Data.GRID_COLS):
				if (c + row) % 2 == 0:
					b.rect(Data.cell_rect(Vector2i(c, row)), chk)
		var gcol := Color(accent.r, accent.g, accent.b, 0.042)
		for c in range(Data.GRID_COLS + 1):
			var gx: float = fx + float(c) * Data.GRID
			b.rect(Rect2(gx, fy, 1.0, fh), gcol)
		for row in range(Data.GRID_ROWS + 1):
			var gy: float = fy + float(row) * Data.GRID
			b.rect(Rect2(fx, gy, fw, 1.0), gcol)
		var dot_col := Color(accent.r, accent.g, accent.b, 0.15)
		var cross_col := Color(accent.r, accent.g, accent.b, 0.20)
		for row in range(0, Data.GRID_ROWS + 1, 2):
			for c in range(0, Data.GRID_COLS + 1, 2):
				var p := Vector2(fx + float(c) * Data.GRID + 0.5, fy + float(row) * Data.GRID + 0.5)
				b.disc(p, 0.9, dot_col)
				if c % 4 == 0 and row % 4 == 0:
					b.rect(Rect2(p.x - 2.6, p.y - 0.5, 5.2, 1.0), cross_col)
					b.rect(Rect2(p.x - 0.5, p.y - 2.6, 1.0, 5.2), cross_col)
		var og := field.grow(3.0)
		var ocol := Color(accent.r, accent.g, accent.b, 0.05)
		b.rect(Rect2(og.position.x, og.position.y, og.size.x, 3.0), ocol)
		b.rect(Rect2(og.position.x, og.end.y - 3.0, og.size.x, 3.0), ocol)
		b.rect(Rect2(og.position.x, og.position.y + 3.0, 3.0, og.size.y - 6.0), ocol)
		b.rect(Rect2(og.end.x - 3.0, og.position.y + 3.0, 3.0, og.size.y - 6.0), ocol)
		var icol := Color(accent.r, accent.g, accent.b, 0.17)
		b.rect(Rect2(field.position.x - 0.8, field.position.y - 0.8, field.size.x + 1.6, 1.6), icol)
		b.rect(Rect2(field.position.x - 0.8, field.end.y - 0.8, field.size.x + 1.6, 1.6), icol)
		b.rect(Rect2(field.position.x - 0.8, field.position.y + 0.8, 1.6, field.size.y - 1.6), icol)
		b.rect(Rect2(field.end.x - 0.8, field.position.y + 0.8, 1.6, field.size.y - 1.6), icol)
		grid_mesh = b.finish_static(grid_mesh)
		grid_mesh_key = gkey
		b.quad_count = saved_q
	r.draw_mesh(grid_mesh, b.shape_atlas)


func draw_blocked(map: Dictionary, rock: String, accent: Color) -> void:
	var bl = map.get("blocked", [])
	if not (bl is Array) or bl.is_empty():
		return
	var map_key: String = r._map_art_key(map, str(map.get("bg_style", "petri")))
	var otex: Texture2D = r._prop_art_tex("obstacle_" + map_key)
	if otex != null:
		var bkey: String = "%s|%d|%d|%d|%d|%s" % [
			map_key, bl.size(),
			int(round(accent.r * 255.0)), int(round(accent.g * 255.0)), int(round(accent.b * 255.0)),
			str(bl[0]) + "|" + str(bl[bl.size() - 1]),
		]
		if blocked_shadow_mesh == null or blocked_sprite_mesh == null or blocked_mesh_key != bkey:
			var saved_q: int = b.quad_count
			b.begin()
			for c in bl:
				if not (c is Vector2i):
					continue
				var cell: Vector2i = c
				if not Data.cell_in_bounds(cell):
					continue
				var ctr: Vector2 = Data.cell_center(cell)
				b.ellipse(ctr + Vector2(0.0, 3.0), 21.0, 21.0 * 0.42, Color(0.0, 0.01, 0.03, 0.34))
				b.disc(ctr, 23.0, Color(accent.r, accent.g, accent.b, 0.085))
			blocked_shadow_mesh = b.finish_static(blocked_shadow_mesh)
			b.begin()
			var sp_col := Color(1.0, 1.0, 1.0, 0.98)
			for c in bl:
				if not (c is Vector2i):
					continue
				var cell2: Vector2i = c
				if not Data.cell_in_bounds(cell2):
					continue
				var ctr2: Vector2 = Data.cell_center(cell2)
				var h2: int = cell_hash(cell2)
				var rot_i: int = absi((cell2.x * 3 + cell2.y * 5 + h2) % 4)
				var flip: bool = ((h2 >> 2) & 1) == 1
				var sx: float = -23.0 if flip else 23.0
				var sy: float = 23.0
				var ang: float = float(rot_i) * PI * 0.5
				var ca: float = cos(ang)
				var sa: float = sin(ang)
				b.quad_cs(ctr2.x, ctr2.y, sx, sy, ca, sa, Rect2(0.0, 0.0, 1.0, 1.0), sp_col)
			blocked_sprite_mesh = b.finish_static(blocked_sprite_mesh)
			blocked_mesh_key = bkey
			b.quad_count = saved_q
		if blocked_shadow_mesh.get_surface_count() > 0:
			r.draw_mesh(blocked_shadow_mesh, b.shape_atlas)
		if blocked_sprite_mesh.get_surface_count() > 0:
			r.draw_mesh(blocked_sprite_mesh, otex)
		return
	for c in bl:
		if not (c is Vector2i):
			continue
		var cell: Vector2i = c
		if not Data.cell_in_bounds(cell):
			continue
		var ctr: Vector2 = Data.cell_center(cell)
		var h: int = cell_hash(cell)
		match rock:
			"clot":
				_block_vessel(ctr, h)
			"bone":
				_block_marrow(ctr, h)
			"follicle":
				_block_lymph(ctr, h)
			_:
				_block_petri(ctr, h, accent)


func _block_petri(ctr: Vector2, h: int, accent: Color) -> void:
	r.draw_circle(ctr + Vector2(1.5, 4.0), 19.0, Color(0.0, 0.02, 0.04, 0.30))
	var s: float = 18.0
	var rect := Rect2(ctr.x - s, ctr.y - s, s * 2.0, s * 2.0)
	var edge_col: Color = accent.lerp(Color(0.70, 0.94, 1.0), 0.55)
	r.draw_rect(rect, Color(0.52, 0.86, 0.96, 0.11))
	r.draw_rect(Rect2(rect.position.x, rect.position.y, s * 2.0, s * 0.72), Color(0.78, 0.96, 1.0, 0.10))
	r.draw_rect(Rect2(rect.position.x + 3.0, rect.position.y + 3.0, s * 2.0 - 6.0, 3.0), Color(0.85, 0.98, 1.0, 0.20))
	r.draw_rect(rect, Color(edge_col.r, edge_col.g, edge_col.b, 0.58), false, 1.8)
	r.draw_rect(rect.grow(-5.0), Color(0.80, 0.96, 1.0, 0.14), false, 1.2)
	r.draw_line(ctr + Vector2(-11.0, -3.0), ctr + Vector2(-3.0, -11.0), Color(1.0, 1.0, 1.0, 0.55), 2.4, true)
	r.draw_line(ctr + Vector2(-11.0, 2.5), ctr + Vector2(2.5, -11.0), Color(1.0, 1.0, 1.0, 0.28), 1.6, true)
	var bx: float = -7.0 + hashf(h, 1.0) * 14.0
	var by: float = -4.0 + hashf(h, 2.0) * 12.0
	r.draw_circle(ctr + Vector2(bx, by), 3.2, Color(0.75, 0.95, 1.0, 0.16))
	r.draw_arc(ctr + Vector2(bx, by), 3.2, 0.0, TAU, 12, Color(0.85, 0.98, 1.0, 0.48), 1.1, true)
	r.draw_circle(ctr + Vector2(bx + 6.0, by - 5.0), 1.8, Color(0.85, 0.98, 1.0, 0.35))


func _block_vessel(ctr: Vector2, h: int) -> void:
	r.draw_circle(ctr + Vector2(1.5, 4.0), 19.0, Color(0.02, 0.0, 0.01, 0.36))
	var n: int = 10
	var pts_out := PackedVector2Array()
	var pts_in := PackedVector2Array()
	var rot: float = hashf(h, 1.0) * TAU
	for i in range(n):
		var a: float = rot + float(i) * TAU / float(n)
		var rr: float = 17.0 + 2.4 * sin(a * 3.0 + float(h % 17)) + 1.4 * sin(a * 5.0 + float(h % 11))
		var dv := Vector2(cos(a), sin(a))
		pts_out.append(ctr + dv * rr)
		pts_in.append(ctr + dv * (rr - 4.0))
	r.draw_colored_polygon(pts_out, Color(0.16, 0.025, 0.045, 0.96))
	r.draw_colored_polygon(pts_in, Color(0.42, 0.085, 0.120, 0.95))
	r.draw_arc(ctr + Vector2(-2.0, 1.0), 9.5, rot, rot + 2.4, 8, Color(0.13, 0.02, 0.04, 0.85), 2.2, true)
	r.draw_arc(ctr + Vector2(3.0, -2.0), 6.0, rot + 2.6, rot + 4.9, 8, Color(0.13, 0.02, 0.04, 0.70), 1.8, true)
	r.draw_circle(ctr + Vector2(-6.0, -7.0), 2.6, Color(1.0, 0.5, 0.52, 0.35))
	r.draw_circle(ctr + Vector2(6.0, 5.0), 1.8, Color(1.0, 0.5, 0.52, 0.25))


func _block_marrow(ctr: Vector2, h: int) -> void:
	r.draw_circle(ctr + Vector2(1.5, 4.0), 18.0, Color(0.02, 0.01, 0.0, 0.36))
	var n: int = 6
	var rot: float = hashf(h, 1.0) * TAU
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in range(n):
		var a: float = rot + float(i) * TAU / 6.0 + (hashf(h, 10.0 + float(i)) - 0.5) * 0.35
		var rr: float = 16.5 + hashf(h, 20.0 + float(i)) * 3.0
		var dv := Vector2(cos(a), sin(a))
		outer.append(ctr + dv * rr)
		inner.append(ctr + Vector2(dv.x * (rr - 5.0), dv.y * (rr - 5.0) - 2.0))
	r.draw_colored_polygon(outer, Color(0.24, 0.19, 0.12, 0.96))
	r.draw_colored_polygon(inner, Color(0.64, 0.55, 0.40, 0.95))
	r.draw_line(inner[0].lerp(ctr, 0.15), inner[1].lerp(ctr, 0.15), Color(0.90, 0.82, 0.62, 0.62), 2.0, true)
	r.draw_line(inner[1].lerp(ctr, 0.15), inner[2].lerp(ctr, 0.15), Color(0.90, 0.82, 0.62, 0.34), 1.6, true)
	r.draw_arc(ctr + Vector2(-1.0, 0.0), 8.0, rot + 0.4, rot + 2.2, 7, Color(0.30, 0.23, 0.14, 0.82), 1.8, true)
	r.draw_line(ctr + Vector2(-6.0, 4.0), ctr + Vector2(-1.0, 1.0), Color(0.30, 0.23, 0.14, 0.72), 1.6, true)
	r.draw_circle(ctr + Vector2(-5.0, -6.0), 2.2, Color(1.0, 0.93, 0.72, 0.36))


func _block_lymph(ctr: Vector2, h: int) -> void:
	r.draw_circle(ctr + Vector2(1.5, 4.0), 19.0, Color(0.0, 0.02, 0.01, 0.32))
	var n: int = 9
	var rot: float = hashf(h, 1.0) * TAU
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in range(n):
		var a: float = rot + float(i) * TAU / float(n)
		var rr: float = 17.0 + 1.8 * sin(a * 3.0 + float(h % 13)) + 1.0 * sin(a * 2.0 + float(h % 7))
		var dv := Vector2(cos(a), sin(a))
		outer.append(ctr + dv * rr)
		inner.append(ctr + dv * (rr - 3.6))
	r.draw_colored_polygon(outer, Color(0.025, 0.14, 0.10, 0.96))
	r.draw_colored_polygon(inner, Color(0.10, 0.34, 0.24, 0.95))
	r.draw_arc(ctr + Vector2(-1.0, 0.5), 9.6, rot, rot + TAU * 0.86, 18, Color(0.36, 0.82, 0.60, 0.62), 2.0, true)
	r.draw_circle(ctr + Vector2(-1.5 + hashf(h, 2.0) * 3.0, 1.0), 5.2, Color(0.20, 0.56, 0.42, 0.85))
	r.draw_circle(ctr + Vector2(-6.5, -6.5), 2.6, Color(0.72, 1.0, 0.85, 0.42))


func draw_route(accent: Color) -> void:
	r._route_annotation_drawn = false
	if r.game == null:
		return
	var rv = r.game.route
	if not (rv is Array) or rv.size() < 2:
		return
	var rsig: String = r._scene_layout_key()
	if rsig != route_cache_sig or route_cache_pts.size() < 2:
		var npts := PackedVector2Array()
		for c in rv:
			if c is Vector2i:
				var rcell: Vector2i = c
				if Data.cell_in_bounds(rcell):
					npts.append(Data.cell_center(rcell))
		if npts.size() < 2:
			return
		var nn: int = npts.size()
		var ncum := PackedFloat32Array()
		ncum.resize(nn)
		ncum[0] = 0.0
		for i in range(1, nn):
			ncum[i] = ncum[i - 1] + npts[i - 1].distance_to(npts[i])
		route_cache_pts = npts
		route_cache_cum = ncum
		route_cache_sig = rsig
	var pts: PackedVector2Array = route_cache_pts
	var cum: PackedFloat32Array = route_cache_cum
	var n: int = pts.size()
	var total: float = cum[n - 1]
	if total < 1.0:
		return
	var now: float = r._time
	var line_col: Color = accent.lerp(Color(1.0, 1.0, 1.0), 0.32)
	var cyan: Color = UITheme.C.cyan
	var outer_col: Color = accent.lerp(Color(0.58, 0.46, 1.0), 0.28)
	var pulse_a: float = 0.12 + 0.018 * sin(now * 1.8)
	r.draw_polyline(pts, Color(outer_col.r, outer_col.g, outer_col.b, 0.055), 32.0, true)
	r.draw_polyline(pts, Color(outer_col.r, outer_col.g, outer_col.b, pulse_a), 22.0, true)
	var core_col: Color = cyan.lerp(accent, 0.30)
	r.draw_polyline(pts, Color(core_col.r, core_col.g, core_col.b, 0.16), 12.0, true)
	r.draw_polyline(pts, Color(core_col.r, core_col.g, core_col.b, 0.20), 9.0, true)
	r.draw_polyline(pts, Color(line_col.r, line_col.g, line_col.b, 0.14), 2.4, true)
	var count: int = clampi(int(total / 112.0), 4, 14)
	var flow_speed: float = 78.0
	b.begin()
	for k in range(count):
		var d: float = fposmod(float(k) * (total / float(count)) + now * flow_speed, total)
		var seg_i: int = 0
		while seg_i < n - 2 and cum[seg_i + 1] < d:
			seg_i += 1
		var seg: float = cum[seg_i + 1] - cum[seg_i]
		if seg <= 0.001:
			continue
		var f: float = clampf((d - cum[seg_i]) / seg, 0.0, 1.0)
		var p: Vector2 = pts[seg_i].lerp(pts[seg_i + 1], f)
		var dir: Vector2 = (pts[seg_i + 1] - pts[seg_i]) / seg
		var perp := Vector2(-dir.y, dir.x)
		var tw: float = 0.72 + 0.28 * sin(now * 4.0 + float(k) * 1.7)
		b.disc(p, 5.6 * tw, Color(core_col.r, core_col.g, core_col.b, 0.16))
		b.disc(p, 2.3, Color(1.0, 1.0, 1.0, 0.62))
		if k % 3 == 0:
			var tip: Vector2 = p + dir * 7.5
			var ac := Color(line_col.r, line_col.g, line_col.b, 0.40)
			b.disc(p + dir * 4.0, 6.0, Color(core_col.r, core_col.g, core_col.b, 0.07))
			b.line(p - dir * 2.5 + perp * 5.0, tip, 1.8, ac)
			b.line(p - dir * 2.5 - perp * 5.0, tip, 1.8, ac)
	b.flush(r)
	var gb = r.game.get("route_gold_bonus")
	var st = r.game.get("state")
	if gb != null and str(st) == "fighting" and float(gb) > 0.004 and not r._preview_capsule_pending(str(st)):
		r._route_annotation_drawn = true
		var bonus: float = clampf(float(gb), 0.0, Data.ROUTE_BONUS_MAX)
		var gcol := Color(1.0, 0.84, 0.40)
		r.draw_polyline(pts, Color(gcol.r, gcol.g, gcol.b, 0.035 + 0.045 * bonus / maxf(Data.ROUTE_BONUS_MAX, 0.001)), 13.0, true)
		if r._font != null:
			var rl = r.game.get("route_length")
			var txt: String = "金币 +%d%%" % int(round(bonus * 100.0))
			if rl != null and float(rl) > 0.0:
				txt = "路线 %.0f 格 · %s" % [float(rl), txt]
			var fs: int = 12
			var tw2: float = r._font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var mid_i: int = clampi(n / 2, 0, n - 1)
			var lp: Vector2 = pts[mid_i] + Vector2(-tw2 * 0.5, -16.0)
			lp.x = clampf(lp.x, 8.0, VIEW_W - tw2 - 8.0)
			lp.y = clampf(lp.y, Data.FIELD_TOP + 14.0, Data.FIELD_BOTTOM - 8.0)
			r.draw_string(r._font, lp + Vector2(1.2, 1.4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.0, 0.01, 0.03, 0.45))
			r.draw_string(r._font, lp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(gcol.r, gcol.g, gcol.b, 0.42))


func draw_telegraphs() -> void:
	if r._telegraphs.is_empty():
		return
	var now: float = r._time
	for tg in r._telegraphs:
		var pos: Vector2 = tg["pos"]
		var rad: float = float(tg["r"])
		var dur: float = maxf(float(tg["dur"]), 0.05)
		var k: float = clampf(float(tg["t"]) / dur, 0.0, 1.0)
		var col: Color = tg["col"]
		var pulse: float = 0.55 + 0.45 * sin(k * TAU * 2.0)
		r.draw_circle(pos, rad, Color(0.03, 0.01, 0.01, 0.22 + 0.14 * k))
		r.draw_circle(pos, rad, Color(col.r, col.g, col.b, 0.08 + 0.12 * k))
		r.draw_arc(pos, rad, 0.0, TAU, 40, Color(col.r, col.g, col.b, 0.66 + 0.32 * pulse), 3.2, true)
		r.draw_arc(pos, rad - 3.0, 0.0, TAU, 36, Color(1.0, 0.90, 0.68, 0.28 * pulse), 1.4, true)
		var in_r: float = rad * (1.0 - 0.74 * k)
		r.draw_arc(pos, maxf(in_r, 5.0), 0.0, TAU, 28, Color(1.0, 0.92, 0.72, 0.40 + 0.55 * k), 2.4, true)
		for i in range(4):
			var a: float = float(i) * PI * 0.5 + PI * 0.25
			var dv := Vector2(cos(a), sin(a))
			r.draw_line(pos + dv * rad * 0.72, pos + dv * rad * 1.14, Color(col.r, col.g, col.b, 0.86), 2.6, true)
		var cs: float = 5.0 + 3.0 * k
		r.draw_line(pos + Vector2(-cs, 0.0), pos + Vector2(cs, 0.0), Color(1.0, 0.92, 0.72, 0.92), 2.6, true)
		r.draw_line(pos + Vector2(0.0, -cs), pos + Vector2(0.0, cs), Color(1.0, 0.92, 0.72, 0.92), 2.6, true)
		r.draw_circle(pos, 2.4 + 2.0 * k, Color(1.0, 0.90, 0.62, 0.92))
		for i in range(4):
			var ra: float = now * 1.4 + float(i) * PI * 0.5
			r.draw_circle(pos + Vector2(cos(ra), sin(ra)) * rad * 0.62, 2.2, Color(1.0, 0.82, 0.52, 0.72))


func draw_zones() -> void:
	if r.game == null:
		return
	var zs = r.game.zones
	if not (zs is Array):
		return
	var items: Array = []
	for z in zs:
		if not (z is Dictionary):
			continue
		var zpos: Vector2 = z.get("pos", Vector2.ZERO)
		var zradius: float = maxf(float(z.get("radius", 50.0)), 4.0)
		var zttl: float = float(z.get("ttl", 1.0))
		var zttl_max: float = maxf(float(z.get("ttl_max", zttl)), 0.001)
		var zkind: String = str(z.get("kind", "pool"))
		var zc = z.get("color", Color(0.68, 0.95, 0.28))
		if not (zc is Color):
			zc = Color(0.68, 0.95, 0.28)
		var zfade: float = clampf(zttl / maxf(zttl_max * 0.28, 0.05), 0.0, 1.0)
		var zgrow: float = clampf((zttl_max - zttl) / 0.2, 0.0, 1.0)
		items.append({
			"pos": zpos, "radius": zradius, "rad": zradius * (0.82 + 0.18 * zgrow),
			"fade": zfade, "kind": zkind, "zc": zc,
		})
	if items.is_empty():
		return
	var now: float = r._time
	b.begin()
	var acid := Color(0.62, 0.92, 0.26)
	var acid_l := Color(0.86, 1.0, 0.52)
	for it in items:
		var pos: Vector2 = it["pos"]
		var rad: float = float(it["rad"])
		var fade: float = float(it["fade"])
		if it["kind"] == "pool":
			b.disc(pos, rad, Color(0.30, 0.50, 0.10, 0.14 * fade))
			var n: int = 30
			var poly := PackedVector2Array()
			poly.resize(n)
			for i in range(n):
				var a: float = float(i) * TAU / float(n)
				var wob: float = 1.0 + 0.032 * sin(a * 5.0 + now * 2.6 + pos.x * 0.02) + 0.018 * sin(a * 3.0 - now * 1.7 + pos.y * 0.013)
				poly[i] = pos + Vector2(cos(a), sin(a)) * (rad * wob)
			b.poly(poly, Color(acid.r, acid.g, acid.b, 0.14 * fade))
			b.ribbon_polyline(poly, 2.2, Color(acid_l.r, acid_l.g, acid_l.b, 0.58 * fade), true)
			b.ring(pos, rad * 0.66, Color(acid_l.r, acid_l.g, acid_l.b, 0.16 * fade), false)
			b.disc(pos, rad * 0.56, Color(acid.r, acid.g, acid.b, 0.12 * fade))
			for i in range(4):
				var hh: float = fposmod(now * (0.55 + 0.13 * float(i)) + float(i) * 0.27, 1.0)
				var ba: float = now * 0.6 + float(i) * 2.1
				var brad: float = rad * (0.18 + 0.55 * float(i % 2))
				var bp: Vector2 = pos + Vector2(cos(ba), sin(ba * 1.3)) * brad
				bp.y -= (hh - 0.5) * 10.0
				var bsz: float = 2.6 + 2.2 * hh
				b.disc(bp, bsz, Color(acid_l.r, acid_l.g, acid_l.b, (1.0 - hh) * 0.55 * fade))
				b.ring(bp, bsz, Color(1.0, 1.0, 0.85, (1.0 - hh) * 0.50 * fade), true)
		else:
			var zc0: Color = it["zc"]
			b.disc(pos, rad, Color(zc0.r, zc0.g, zc0.b, 0.18 * fade))
			b.ring(pos, rad, Color(zc0.r, zc0.g, zc0.b, 0.55 * fade), false)
	b.flush(r)


func draw_entry(map: Dictionary) -> void:
	var c: Vector2 = entry_center(map)
	var pink: Color = UITheme.C.pink
	var cyan: Color = UITheme.C.cyan
	var dir: Vector2 = route_end_dir(map, false)
	var perp := Vector2(-dir.y, dir.x)
	var now: float = r._time
	r.draw_colored_polygon(PackedVector2Array([
		c + perp * 7.0, c + dir * 30.0, c - perp * 7.0,
	]), Color(pink.r, pink.g, pink.b, 0.055 + 0.03 * sin(now * 3.0)))
	r.draw_circle(c, 26.0, Color(pink.r, pink.g, pink.b, 0.10))
	r.draw_circle(c, 18.0, Color(cyan.r, cyan.g, cyan.b, 0.07))
	var etex: Texture2D = r._prop_sheet_tex("entry_portal")
	if etex != null:
		var fidx: int = int(floor(now * V8_PROP_FPS))
		Data.UI_THEME.draw_sheet_frame(r, etex, Rect2(c.x - 29.0, c.y - 29.0, 58.0, 58.0), fidx, Color(1.0, 1.0, 1.0, 1.0))
		for i in range(2):
			var ephase: float = fposmod(now * 0.6 + float(i) * 0.5, 1.0)
			var erad: float = 23.0 + ephase * 9.0
			var erc: Color = pink if i == 0 else cyan
			r.draw_arc(c, erad, 0.0, TAU, 26, Color(erc.r, erc.g, erc.b, (1.0 - ephase) * 0.46), 1.8, true)
		var espin: float = now * 1.6
		for i in range(3):
			var ea: float = espin * 0.7 + float(i) * TAU / 3.0
			var err: float = 21.0 + 3.0 * sin(now * 2.0 + float(i) * 1.5)
			r.draw_circle(c + Vector2(cos(ea), sin(ea)) * err, 1.8, Color(1.0, 0.64, 0.76, 0.88))
	else:
		for i in range(2):
			var phase: float = fposmod(now * 0.6 + float(i) * 0.5, 1.0)
			var rad: float = 10.0 + phase * 10.5
			var rc: Color = pink if i == 0 else cyan
			r.draw_arc(c, rad, 0.0, TAU, 26, Color(rc.r, rc.g, rc.b, (1.0 - phase) * 0.58), 2.2, true)
		var spin: float = now * 1.6
		for i in range(3):
			var a0: float = spin + float(i) * TAU / 3.0
			r.draw_arc(c, 9.5, a0, a0 + 1.45, 10, Color(pink.r, pink.g, pink.b, 0.88), 2.6, true)
			r.draw_arc(c, 6.0, -a0 * 1.4, -a0 * 1.4 + 1.3, 8, Color(1.0, 0.66, 0.78, 0.78), 2.0, true)
		r.draw_circle(c, 6.6, Color(0.10, 0.02, 0.05, 0.95))
		r.draw_circle(c, 4.4 + 1.1 * sin(now * 4.0), Color(0.78, 0.14, 0.32, 0.95))
		r.draw_circle(c, 1.9 + 0.6 * sin(now * 5.0), Color(1.0, 0.60, 0.70, 0.95))
		for i in range(3):
			var a: float = spin * 0.7 + float(i) * TAU / 3.0
			var rr: float = 12.0 + 3.0 * sin(now * 2.0 + float(i) * 1.5)
			r.draw_circle(c + Vector2(cos(a), sin(a)) * rr, 1.8, Color(1.0, 0.64, 0.76, 0.88))
	for k in range(2):
		var base: Vector2 = c + dir * (27.0 + float(k) * 4.5)
		var tip: Vector2 = base + dir * 4.5
		var aa: float = (0.62 - 0.18 * float(k)) * (0.7 + 0.3 * sin(now * 4.0 - float(k) * 0.9))
		r.draw_line(base - perp * 4.2, tip, Color(pink.r, pink.g, pink.b, aa), 1.8, true)
		r.draw_line(base + perp * 4.2, tip, Color(pink.r, pink.g, pink.b, aa), 1.8, true)
	if r._font != null:
		var label: String = "入口"
		var fs: int = 11
		var tw: float = r._font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var lx: float = clampf(c.x, 22.0, VIEW_W - 22.0)
		var ly: float = clampf(c.y + 30.0, Data.FIELD_TOP + 16.0, Data.FIELD_BOTTOM - 8.0)
		r.draw_string(r._font, Vector2(lx - tw * 0.5 + 1.0, ly + 1.2), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.0, 0.0, 0.0, 0.78))
		r.draw_string(r._font, Vector2(lx - tw * 0.5, ly), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.74, 0.84, 0.96))


func draw_organ(map: Dictionary) -> void:
	var state: String = str(r.game.state)
	var health: float = float(r.game.health)
	var ratio: float = clampf(health / float(Data.MAX_HEALTH), 0.0, 1.0)
	var c: Vector2 = exit_center(map)
	var now: float = r._time
	var rate: float = lerpf(8.5, 3.4, ratio)
	var ph: float = now * rate
	var beat: float = pow(maxf(0.0, sin(ph)), 5.0)
	var beat2: float = 0.45 * pow(maxf(0.0, sin(ph - 1.25)), 7.0)
	var pulse: float = 1.0 + 0.07 * (beat + beat2)
	var base: Color = PALETTE.organ.lerp(Color(0.34, 0.10, 0.12), (1.0 - ratio) * 0.85)
	var dim: float = lerpf(0.62, 1.0, ratio)
	var core_col: Color = map_accent(map)

	var fcyan: Color = UITheme.C.cyan
	var fpink: Color = UITheme.C.pink
	var fspin: float = now * 0.9
	r.draw_circle(c, 32.0 + 1.5 * beat, Color(fcyan.r, fcyan.g, fcyan.b, (0.055 + 0.045 * beat) * dim))
	r.draw_arc(c, 31.0, fspin, fspin + 1.3, 18, Color(fcyan.r, fcyan.g, fcyan.b, (0.30 + 0.24 * beat) * dim), 1.8, true)
	r.draw_arc(c, 31.0, fspin + PI, fspin + PI + 1.3, 18, Color(fcyan.r, fcyan.g, fcyan.b, (0.30 + 0.24 * beat) * dim), 1.8, true)
	r.draw_arc(c, 29.2 + 1.2 * beat, -fspin * 0.7, -fspin * 0.7 + TAU, 36, Color(fpink.r, fpink.g, fpink.b, (0.10 + 0.20 * beat) * dim), 1.4, true)
	var in_dir: Vector2 = route_end_dir(map, true)
	if in_dir.length_squared() > 0.25:
		var iperp := Vector2(-in_dir.y, in_dir.x)
		for k in range(2):
			var ebase: Vector2 = c - in_dir * (33.0 + float(k) * 5.0)
			var etip: Vector2 = ebase + in_dir * 5.0
			var aa: float = (0.55 - 0.22 * float(k)) * dim
			r.draw_line(ebase - iperp * 4.0, etip, Color(fcyan.r, fcyan.g, fcyan.b, aa), 1.8, true)
			r.draw_line(ebase + iperp * 4.0, etip, Color(fcyan.r, fcyan.g, fcyan.b, aa), 1.8, true)

	var glow: Color = PALETTE.organ_glow
	r.draw_circle(c, 26.0 * pulse, Color(glow.r, glow.g, glow.b, 0.19 * dim))

	var sh_col: Color = PALETTE.organ.lerp(core_col, 0.45)
	var spin: float = now * (1.1 if ratio >= 0.4 else 2.4)
	var sh_a: float = (0.36 + 0.22 * beat) * dim
	var otex: Texture2D = r._prop_sheet_tex("organ_core")
	if otex != null:
		var oidx: int = int(floor(now * V8_PROP_FPS))
		var oscale: float = 1.0 + 0.055 * (beat + beat2)
		var ohalf: float = 31.0 * oscale
		var tint_r: float = lerpf(1.0, 0.62, 1.0 - ratio)
		var tint_g: float = lerpf(1.0, 0.72, 1.0 - ratio)
		var tint_b: float = lerpf(1.0, 0.72, 1.0 - ratio)
		Data.UI_THEME.draw_sheet_frame(r, otex, Rect2(c.x - ohalf, c.y - ohalf, ohalf * 2.0, ohalf * 2.0), oidx, Color(tint_r, tint_g, tint_b, dim))
		r.draw_arc(c, 30.5, spin, spin + 1.15, 14, Color(sh_col.r, sh_col.g, sh_col.b, sh_a), 2.0, true)
		r.draw_arc(c, 30.5, spin + PI, spin + PI + 1.15, 14, Color(sh_col.r, sh_col.g, sh_col.b, sh_a), 2.0, true)
		r.draw_arc(c, 30.5, spin + PI * 0.5, spin + PI * 0.5 + 0.5, 8, Color(1.0, 0.86, 0.88, sh_a * 0.7), 1.4, true)
		r.draw_arc(c, 30.5, spin + PI * 1.5, spin + PI * 1.5 + 0.5, 8, Color(1.0, 0.86, 0.88, sh_a * 0.7), 1.4, true)
		for i in range(4):
			var pa: float = PI * 0.25 + float(i) * PI * 0.5
			var pdv := Vector2(cos(pa), sin(pa))
			r.draw_circle(c + pdv * 31.0, 2.3, Color(sh_col.r, sh_col.g, sh_col.b, (0.55 + 0.35 * beat) * dim))
	else:
		r.draw_circle(c, 23.5, Color(0.035, 0.050, 0.080, 0.90 * dim))
		r.draw_circle(c, 20.5, Color(0.062, 0.078, 0.108, 0.92 * dim))
		r.draw_arc(c, 23.0, 0.0, TAU, 36, Color(0.62, 0.52, 0.58, 0.55 * dim), 1.8, true)
		r.draw_arc(c, 26.8, spin, spin + 1.15, 14, Color(sh_col.r, sh_col.g, sh_col.b, sh_a), 2.0, true)
		r.draw_arc(c, 26.8, spin + PI, spin + PI + 1.15, 14, Color(sh_col.r, sh_col.g, sh_col.b, sh_a), 2.0, true)
		r.draw_arc(c, 26.8, spin + PI * 0.5, spin + PI * 0.5 + 0.5, 8, Color(1.0, 0.86, 0.88, sh_a * 0.7), 1.4, true)
		r.draw_arc(c, 26.8, spin + PI * 1.5, spin + PI * 1.5 + 0.5, 8, Color(1.0, 0.86, 0.88, sh_a * 0.7), 1.4, true)
		for i in range(4):
			var pa: float = PI * 0.25 + float(i) * PI * 0.5
			var pdv := Vector2(cos(pa), sin(pa))
			r.draw_line(c + pdv * 17.5, c + pdv * 23.5, Color(0.10, 0.09, 0.12, 0.95 * dim), 3.6, true)
			r.draw_line(c + pdv * 18.0, c + pdv * 22.5, Color(0.60, 0.54, 0.58, 0.75 * dim), 1.5, true)
			r.draw_circle(c + pdv * 24.2, 2.3, Color(sh_col.r, sh_col.g, sh_col.b, (0.55 + 0.35 * beat) * dim))
		var vcol := Color(0.56, 0.16, 0.22, dim)
		var vdark := Color(0.20, 0.04, 0.07, dim)
		var v_paths: Array = [
			bezier_pts(c + Vector2(-8.0, -4.0), c + Vector2(-15.0, -11.0), c + Vector2(-23.0, -9.0), 5),
			bezier_pts(c + Vector2(-9.0, 5.0), c + Vector2(-17.0, 10.0), c + Vector2(-24.0, 8.0), 5),
			bezier_pts(c + Vector2(6.0, -8.0), c + Vector2(14.0, -16.0), c + Vector2(22.0, -15.0), 5),
		]
		for vp in v_paths:
			var pts: PackedVector2Array = vp
			r.draw_polyline(pts, vdark, 3.2, true)
			r.draw_polyline(pts, vcol, 1.5, true)
		r.draw_circle(c, 20.5 * pulse, Color(glow.r, glow.g, glow.b, 0.16 * dim))
		var lobe_col: Color = base.darkened(0.22)
		r.draw_circle(c + Vector2(-8.0, -6.0) * pulse, 9.2 * pulse, lobe_col)
		r.draw_circle(c + Vector2(7.0, -8.0) * pulse, 8.2 * pulse, lobe_col)
		r.draw_circle(c + Vector2(0.5, 2.0) * pulse, 15.6 * pulse, base)
		r.draw_circle(c + Vector2(2.0, 4.0) * pulse, 11.0 * pulse, base.darkened(0.16))
		r.draw_arc(c + Vector2(1.0, 2.0) * pulse, 12.5 * pulse, -2.5, -1.2, 8, Color(0.35, 0.06, 0.10, 0.75 * dim), 1.8, true)
		r.draw_arc(c + Vector2(1.5, 2.5) * pulse, 8.6 * pulse, 0.5, 1.9, 8, Color(0.35, 0.06, 0.10, 0.65 * dim), 1.6, true)
		r.draw_circle(c + Vector2(-6.0, -6.0) * pulse, 3.8 * pulse, Color(1.0, 0.84, 0.86, 0.32 * dim))
		r.draw_circle(c + Vector2(-7.0, -7.0) * pulse, 1.6 * pulse, Color(1.0, 1.0, 1.0, 0.58 * dim))
		r.draw_circle(c + Vector2(7.0, -8.0) * pulse, 1.9 * pulse, Color(1.0, 0.84, 0.86, 0.24 * dim))
	r.draw_arc(c, 21.0 + 4.5 * beat + 1.5 * pulse, 0.0, TAU, 32, Color(PALETTE.organ.r, PALETTE.organ.g, PALETTE.organ.b, (0.10 + 0.36 * beat) * dim), 2.0, true)
	if ratio < 0.4 and state != "menu":
		var wa: float = 0.45 + 0.55 * absf(sin(now * lerpf(10.0, 5.0, ratio / 0.4)))
		r.draw_arc(c, 33.0 + 1.8 * sin(now * 9.0), 0.0, TAU, 32, Color(1.0, 0.28, 0.32, 0.62 * wa), 2.2, true)
	if r._font != null:
		var label: String = "器官"
		var fs: int = 11
		var tw: float = r._font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var ly: float = clampf(c.y + 34.0, Data.FIELD_TOP + 16.0, Data.FIELD_BOTTOM - 6.0)
		r.draw_string(r._font, Vector2(c.x - tw * 0.5 + 1.0, ly + 1.2), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.0, 0.0, 0.0, 0.78))
		r.draw_string(r._font, Vector2(c.x - tw * 0.5, ly), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.78, 0.86, 0.96))
