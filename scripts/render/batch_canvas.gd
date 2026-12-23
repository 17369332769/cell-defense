extends RefCounted
## 程序化抗锯齿形状图集 + 零 transform 旋转 Quad GPU 批处理画布（v12b/v12d）。
## 从 renderer.gd 抽离的底层渲染原语，可供任意 CanvasItem 或渲染图层直接调用。

const SHAPE_ATLAS_W := 256
const SHAPE_ATLAS_H := 128
const SHAPE_TILE := 64.0
const SHAPE_COLS := 4
const SHAPE_ROWS := 2
const SHAPE_AA := 1.2

const ATLAS_UV_DISC := Rect2(0.0, 0.0, 0.25, 0.5)
const ATLAS_UV_RING_THIN := Rect2(0.25, 0.0, 0.25, 0.5)
const ATLAS_UV_RING_MED := Rect2(0.5, 0.0, 0.25, 0.5)
const ATLAS_UV_ARC_HALF := Rect2(0.75, 0.0, 0.25, 0.5)
const ATLAS_UV_ARC_DUAL := Rect2(0.0, 0.5, 0.25, 0.5)
const ATLAS_UV_ARC_TRI := Rect2(0.25, 0.5, 0.25, 0.5)
const ATLAS_UV_LV1_HOLO := Rect2(0.5, 0.5, 0.25, 0.5)
const ATLAS_UV_LINE := Rect2(0.75, 0.5, 0.25, 0.5)
const ATLAS_UV_POINT := Vector2(32.5 / 256.0, 32.5 / 128.0)

const SHAPE_K_DISC := 32.0 / 28.0
const SHAPE_K_RING_THIN := 32.0 / 26.0
const SHAPE_K_RING_MED := 32.0 / 24.0
const SHAPE_K_ARC := 32.0 / 25.0
const SHAPE_K_LV1 := 32.0 / 26.0

const ATLAS_RIBBON_U := 224.5 / 256.0
const ATLAS_RIBBON_V0 := 92.4 / 128.0
const ATLAS_RIBBON_V1 := 99.6 / 128.0

const UV_DISC_0 := Vector2(0.0, 0.0)
const UV_DISC_1 := Vector2(0.25, 0.0)
const UV_DISC_2 := Vector2(0.25, 0.5)
const UV_DISC_3 := Vector2(0.0, 0.5)
const UV_RING_THIN_0 := Vector2(0.25, 0.0)
const UV_RING_THIN_1 := Vector2(0.5, 0.0)
const UV_RING_THIN_2 := Vector2(0.5, 0.5)
const UV_RING_THIN_3 := Vector2(0.25, 0.5)
const UV_RING_MED_0 := Vector2(0.5, 0.0)
const UV_RING_MED_1 := Vector2(0.75, 0.0)
const UV_RING_MED_2 := Vector2(0.75, 0.5)
const UV_RING_MED_3 := Vector2(0.5, 0.5)
const UV_RIBBON_IN := Vector2(ATLAS_RIBBON_U, ATLAS_RIBBON_V0)
const UV_RIBBON_OUT := Vector2(ATLAS_RIBBON_U, ATLAS_RIBBON_V1)

static var _shared_shape_atlas: ImageTexture = null
static var _shared_quad_idx := PackedInt32Array()

var shape_atlas: ImageTexture = null
var meshes: Array = []
var mesh_cursor: int = 0
var verts := PackedVector2Array()
var uvs := PackedVector2Array()
var cols := PackedColorArray()
var cap_quads: int = 0
var v_cursor: int = 0
var quad_n: int = 0
var flush_count: int = 0
var quad_count: int = 0


func ensure_atlas() -> ImageTexture:
	if shape_atlas != null:
		return shape_atlas
	if _shared_shape_atlas == null:
		_shared_shape_atlas = _build_shape_atlas()
	shape_atlas = _shared_shape_atlas
	return shape_atlas


static func _sd_arc(x: float, y: float, radius: float, hw: float, c0: float, c1: float) -> float:
	var r: float = sqrt(x * x + y * y)
	var ang: float = atan2(y, x)
	var mid: float = (c0 + c1) * 0.5
	var hs: float = (c1 - c0) * 0.5
	var da: float = wrapf(ang - mid, -PI, PI)
	if absf(da) <= hs:
		return absf(r - radius) - hw
	var ea: float = mid + (hs if da > 0.0 else -hs)
	var ex: float = cos(ea) * radius
	var ey: float = sin(ea) * radius
	return sqrt((x - ex) * (x - ex) + (y - ey) * (y - ey)) - hw


static func _shape_tile_sd(tile: int, x: float, y: float) -> float:
	match tile:
		0:
			return sqrt(x * x + y * y) - 28.0
		1:
			return absf(sqrt(x * x + y * y) - 26.0) - 1.05
		2:
			return absf(sqrt(x * x + y * y) - 24.0) - 2.4
		3:
			return _sd_arc(x, y, 25.0, 2.2, 0.0, deg_to_rad(210.0))
		4:
			return minf(_sd_arc(x, y, 25.0, 2.2, 0.0, deg_to_rad(108.0)), _sd_arc(x, y, 25.0, 2.2, PI, PI + deg_to_rad(108.0)))
		5:
			var d5: float = _sd_arc(x, y, 25.0, 2.6, -deg_to_rad(21.0), deg_to_rad(21.0))
			d5 = minf(d5, _sd_arc(x, y, 25.0, 2.6, TAU / 3.0 - deg_to_rad(21.0), TAU / 3.0 + deg_to_rad(21.0)))
			d5 = minf(d5, _sd_arc(x, y, 25.0, 2.6, 2.0 * TAU / 3.0 - deg_to_rad(21.0), 2.0 * TAU / 3.0 + deg_to_rad(21.0)))
			return d5
		6:
			var d6: float = _sd_arc(x, y, 26.0, 1.35, 0.0, deg_to_rad(240.0))
			d6 = minf(d6, _sd_arc(x, y, 22.0, 1.0, PI, PI + deg_to_rad(120.0)))
			for i in range(6):
				var a: float = float(i) * TAU / 6.0
				var ca: float = cos(a)
				var sa: float = sin(a)
				var proj: float = clampf(x * ca + y * sa, 24.2, 27.6)
				var dx: float = x - ca * proj
				var dy: float = y - sa * proj
				d6 = minf(d6, sqrt(dx * dx + dy * dy) - 0.8)
			return d6
		_:
			var qx: float = maxf(absf(x) - 26.0, 0.0)
			return sqrt(qx * qx + y * y) - 2.5


static func _build_shape_atlas() -> ImageTexture:
	var w: int = SHAPE_ATLAS_W
	var h: int = SHAPE_ATLAS_H
	var data := PackedByteArray()
	data.resize(w * h * 4)
	data.fill(0)
	var aa: float = SHAPE_AA
	for ty in range(SHAPE_ROWS):
		for tx in range(SHAPE_COLS):
			var tile: int = ty * SHAPE_COLS + tx
			for py in range(64):
				var yy: float = float(py) + 0.5 - 32.0
				var row_off: int = (ty * 64 + py) * w
				for px in range(64):
					var xx: float = float(px) + 0.5 - 32.0
					var sd: float = _shape_tile_sd(tile, xx, yy)
					var a: float = clampf(0.5 - sd / aa, 0.0, 1.0)
					if a <= 0.0:
						continue
					var idx: int = (row_off + tx * 64 + px) * 4
					data[idx] = 255
					data[idx + 1] = 255
					data[idx + 2] = 255
					data[idx + 3] = int(round(a * 255.0))
	var img: Image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data)
	return ImageTexture.create_from_image(img)


static func _ensure_shared_quad_idx(need_quads: int) -> void:
	var cur_quads: int = _shared_quad_idx.size() / 6
	if cur_quads >= need_quads:
		return
	var cap: int = maxi(4096, cur_quads * 2)
	while cap < need_quads:
		cap *= 2
	_shared_quad_idx.resize(cap * 6)
	for q in range(cur_quads, cap):
		var b: int = q << 2
		var j: int = q * 6
		_shared_quad_idx[j] = b
		_shared_quad_idx[j + 1] = b + 1
		_shared_quad_idx[j + 2] = b + 2
		_shared_quad_idx[j + 3] = b
		_shared_quad_idx[j + 4] = b + 2
		_shared_quad_idx[j + 5] = b + 3


func reset_frame() -> void:
	mesh_cursor = 0
	flush_count = 0
	quad_count = 0
	begin()


func reserve(add_quads: int) -> void:
	var need: int = quad_n + add_quads
	if need <= cap_quads:
		return
	var cap: int = maxi(2048, cap_quads * 2)
	while cap < need:
		cap *= 2
	cap_quads = cap
	var vcap: int = cap << 2
	verts.resize(vcap)
	uvs.resize(vcap)
	cols.resize(vcap)
	_ensure_shared_quad_idx(cap)


func begin() -> void:
	if cap_quads < 2048:
		reserve(2048)
	v_cursor = 0
	quad_n = 0


func quad0(cx: float, cy: float, hx: float, hy: float, u0: float, v0: float, u1: float, v1: float, col: Color) -> void:
	if quad_n >= cap_quads:
		reserve(1)
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = Vector2(cx - hx, cy - hy)
	verts[b + 1] = Vector2(cx + hx, cy - hy)
	verts[b + 2] = Vector2(cx + hx, cy + hy)
	verts[b + 3] = Vector2(cx - hx, cy + hy)
	uvs[b] = Vector2(u0, v0)
	uvs[b + 1] = Vector2(u1, v0)
	uvs[b + 2] = Vector2(u1, v1)
	uvs[b + 3] = Vector2(u0, v1)
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func quad(cx: float, cy: float, hx: float, hy: float, rot: float, uv: Rect2, col: Color) -> void:
	if col.a <= 0.002 or absf(hx) <= 0.01 or absf(hy) <= 0.01:
		return
	if rot == 0.0:
		quad0(cx, cy, hx, hy, uv.position.x, uv.position.y, uv.end.x, uv.end.y, col)
		return
	if quad_n >= cap_quads:
		reserve(1)
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	var c: float = cos(rot)
	var s: float = sin(rot)
	var ax: float = hx * c
	var ay: float = hx * s
	var bx: float = -hy * s
	var by: float = hy * c
	verts[b] = Vector2(cx - ax - bx, cy - ay - by)
	verts[b + 1] = Vector2(cx + ax - bx, cy + ay - by)
	verts[b + 2] = Vector2(cx + ax + bx, cy + ay + by)
	verts[b + 3] = Vector2(cx - ax + bx, cy - ay + by)
	var u0: float = uv.position.x
	var v0: float = uv.position.y
	var u1: float = uv.end.x
	var v1: float = uv.end.y
	uvs[b] = Vector2(u0, v0)
	uvs[b + 1] = Vector2(u1, v0)
	uvs[b + 2] = Vector2(u1, v1)
	uvs[b + 3] = Vector2(u0, v1)
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func quad_cs(cx: float, cy: float, hx: float, hy: float, c: float, s: float, uv: Rect2, col: Color) -> void:
	if col.a <= 0.002 or absf(hx) <= 0.01 or absf(hy) <= 0.01:
		return
	if quad_n >= cap_quads:
		reserve(1)
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	var ax: float = hx * c
	var ay: float = hx * s
	var bx: float = -hy * s
	var by: float = hy * c
	verts[b] = Vector2(cx - ax - bx, cy - ay - by)
	verts[b + 1] = Vector2(cx + ax - bx, cy + ay - by)
	verts[b + 2] = Vector2(cx + ax + bx, cy + ay + by)
	verts[b + 3] = Vector2(cx - ax + bx, cy - ay + by)
	var u0: float = uv.position.x
	var v0: float = uv.position.y
	var u1: float = uv.end.x
	var v1: float = uv.end.y
	uvs[b] = Vector2(u0, v0)
	uvs[b + 1] = Vector2(u1, v0)
	uvs[b + 2] = Vector2(u1, v1)
	uvs[b + 3] = Vector2(u0, v1)
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func tri(p0: Vector2, p1: Vector2, p2: Vector2, col: Color) -> void:
	if col.a <= 0.002:
		return
	if quad_n >= cap_quads:
		reserve(1)
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = p0
	verts[b + 1] = p1
	verts[b + 2] = p2
	verts[b + 3] = p2
	uvs[b] = ATLAS_UV_POINT
	uvs[b + 1] = ATLAS_UV_POINT
	uvs[b + 2] = ATLAS_UV_POINT
	uvs[b + 3] = ATLAS_UV_POINT
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func poly(pts: PackedVector2Array, col: Color) -> void:
	if col.a <= 0.002 or pts.size() < 3:
		return
	var p0: Vector2 = pts[0]
	var n: int = pts.size()
	var i: int = 1
	while i + 2 < n:
		if quad_n >= cap_quads:
			reserve(1)
		var b: int = v_cursor
		v_cursor = b + 4
		quad_n += 1
		verts[b] = p0
		verts[b + 1] = pts[i]
		verts[b + 2] = pts[i + 1]
		verts[b + 3] = pts[i + 2]
		uvs[b] = ATLAS_UV_POINT
		uvs[b + 1] = ATLAS_UV_POINT
		uvs[b + 2] = ATLAS_UV_POINT
		uvs[b + 3] = ATLAS_UV_POINT
		cols[b] = col
		cols[b + 1] = col
		cols[b + 2] = col
		cols[b + 3] = col
		quad_count += 1
		i += 2
	if i + 1 < n:
		tri(p0, pts[i], pts[i + 1], col)


func polyline(pts: PackedVector2Array, width: float, col: Color, closed: bool = false) -> void:
	if pts.size() < 2 or col.a <= 0.002:
		return
	for i in range(pts.size() - 1):
		line(pts[i], pts[i + 1], width, col)
	if closed:
		line(pts[pts.size() - 1], pts[0], width, col)


func ring_ribbon(pos: Vector2, r: float, a0: float, a1: float, segs: int, width: float, col: Color) -> void:
	if r <= 0.1 or col.a <= 0.002 or segs < 2:
		return
	var span: float = a1 - a0
	if absf(span) < 0.0001:
		return
	reserve(segs)
	var hh: float = maxf(width, 0.8) * 0.5 + 1.05
	var r_in: float = maxf(0.0, r - hh)
	var r_out: float = r + hh
	var step: float = span / float(segs)
	var dc: float = cos(step)
	var ds: float = sin(step)
	var ux: float = cos(a0)
	var uy: float = sin(a0)
	var px: float = pos.x
	var py: float = pos.y
	var in_x: float = px + ux * r_in
	var in_y: float = py + uy * r_in
	var out_x: float = px + ux * r_out
	var out_y: float = py + uy * r_out
	var b: int = v_cursor
	for _i in range(segs):
		var nx: float = ux * dc - uy * ds
		var ny: float = ux * ds + uy * dc
		ux = nx
		uy = ny
		var nin_x: float = px + ux * r_in
		var nin_y: float = py + uy * r_in
		var nout_x: float = px + ux * r_out
		var nout_y: float = py + uy * r_out
		verts[b] = Vector2(in_x, in_y)
		verts[b + 1] = Vector2(out_x, out_y)
		verts[b + 2] = Vector2(nout_x, nout_y)
		verts[b + 3] = Vector2(nin_x, nin_y)
		uvs[b] = UV_RIBBON_IN
		uvs[b + 1] = UV_RIBBON_OUT
		uvs[b + 2] = UV_RIBBON_OUT
		uvs[b + 3] = UV_RIBBON_IN
		cols[b] = col
		cols[b + 1] = col
		cols[b + 2] = col
		cols[b + 3] = col
		b += 4
		in_x = nin_x
		in_y = nin_y
		out_x = nout_x
		out_y = nout_y
	v_cursor = b
	quad_n += segs
	quad_count += segs


func ribbon_polyline(pts: PackedVector2Array, width: float, col: Color, closed: bool = false) -> void:
	var n: int = pts.size()
	if n < 2 or col.a <= 0.002:
		return
	var segs: int = n if closed else (n - 1)
	reserve(segs)
	var hh: float = maxf(width, 0.8) * 0.5 + 1.05
	var b: int = v_cursor
	for i in range(segs):
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % n]
		var d: Vector2 = p1 - p0
		var l: float = d.length()
		if l < 0.001:
			continue
		var nx: float = -d.y / l * hh
		var ny: float = d.x / l * hh
		verts[b] = Vector2(p0.x - nx, p0.y - ny)
		verts[b + 1] = Vector2(p0.x + nx, p0.y + ny)
		verts[b + 2] = Vector2(p1.x + nx, p1.y + ny)
		verts[b + 3] = Vector2(p1.x - nx, p1.y - ny)
		uvs[b] = UV_RIBBON_IN
		uvs[b + 1] = UV_RIBBON_OUT
		uvs[b + 2] = UV_RIBBON_OUT
		uvs[b + 3] = UV_RIBBON_IN
		cols[b] = col
		cols[b + 1] = col
		cols[b + 2] = col
		cols[b + 3] = col
		b += 4
		quad_n += 1
		quad_count += 1
	v_cursor = b


func quad0_uv(cx: float, cy: float, hx: float, hy: float, uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2, col: Color) -> void:
	if quad_n >= cap_quads:
		reserve(1)
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = Vector2(cx - hx, cy - hy)
	verts[b + 1] = Vector2(cx + hx, cy - hy)
	verts[b + 2] = Vector2(cx + hx, cy + hy)
	verts[b + 3] = Vector2(cx - hx, cy + hy)
	uvs[b] = uv0
	uvs[b + 1] = uv1
	uvs[b + 2] = uv2
	uvs[b + 3] = uv3
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func disc(pos: Vector2, r: float, col: Color) -> void:
	if r <= 0.05 or col.a <= 0.002:
		return
	if quad_n >= cap_quads:
		reserve(1)
	var h: float = r * SHAPE_K_DISC
	var cx: float = pos.x
	var cy: float = pos.y
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = Vector2(cx - h, cy - h)
	verts[b + 1] = Vector2(cx + h, cy - h)
	verts[b + 2] = Vector2(cx + h, cy + h)
	verts[b + 3] = Vector2(cx - h, cy + h)
	uvs[b] = UV_DISC_0
	uvs[b + 1] = UV_DISC_1
	uvs[b + 2] = UV_DISC_2
	uvs[b + 3] = UV_DISC_3
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func ellipse(pos: Vector2, rx: float, ry: float, col: Color) -> void:
	if rx <= 0.05 or ry <= 0.05 or col.a <= 0.002:
		return
	if quad_n >= cap_quads:
		reserve(1)
	var hx: float = rx * SHAPE_K_DISC
	var hy: float = ry * SHAPE_K_DISC
	var cx: float = pos.x
	var cy: float = pos.y
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = Vector2(cx - hx, cy - hy)
	verts[b + 1] = Vector2(cx + hx, cy - hy)
	verts[b + 2] = Vector2(cx + hx, cy + hy)
	verts[b + 3] = Vector2(cx - hx, cy + hy)
	uvs[b] = UV_DISC_0
	uvs[b + 1] = UV_DISC_1
	uvs[b + 2] = UV_DISC_2
	uvs[b + 3] = UV_DISC_3
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func rect(r: Rect2, col: Color) -> void:
	if col.a <= 0.002:
		return
	if quad_n >= cap_quads:
		reserve(1)
	var x0: float = r.position.x
	var y0: float = r.position.y
	var x1: float = x0 + r.size.x
	var y1: float = y0 + r.size.y
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = Vector2(x0, y0)
	verts[b + 1] = Vector2(x1, y0)
	verts[b + 2] = Vector2(x1, y1)
	verts[b + 3] = Vector2(x0, y1)
	uvs[b] = ATLAS_UV_POINT
	uvs[b + 1] = ATLAS_UV_POINT
	uvs[b + 2] = ATLAS_UV_POINT
	uvs[b + 3] = ATLAS_UV_POINT
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func ring(pos: Vector2, r: float, col: Color, thick: bool = false) -> void:
	if r <= 0.05 or col.a <= 0.002:
		return
	if quad_n >= cap_quads:
		reserve(1)
	var cx: float = pos.x
	var cy: float = pos.y
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	var h: float = r * (SHAPE_K_RING_MED if thick else SHAPE_K_RING_THIN)
	verts[b] = Vector2(cx - h, cy - h)
	verts[b + 1] = Vector2(cx + h, cy - h)
	verts[b + 2] = Vector2(cx + h, cy + h)
	verts[b + 3] = Vector2(cx - h, cy + h)
	if thick:
		uvs[b] = UV_RING_MED_0
		uvs[b + 1] = UV_RING_MED_1
		uvs[b + 2] = UV_RING_MED_2
		uvs[b + 3] = UV_RING_MED_3
	else:
		uvs[b] = UV_RING_THIN_0
		uvs[b + 1] = UV_RING_THIN_1
		uvs[b + 2] = UV_RING_THIN_2
		uvs[b + 3] = UV_RING_THIN_3
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func arc_tile(pos: Vector2, r: float, rot: float, tile_uv: Rect2, col: Color) -> void:
	if r <= 0.05 or col.a <= 0.002:
		return
	var h: float = r * (SHAPE_K_LV1 if tile_uv == ATLAS_UV_LV1_HOLO else SHAPE_K_ARC)
	quad(pos.x, pos.y, h, h, rot, tile_uv, col)


func line(p0: Vector2, p1: Vector2, width: float, col: Color) -> void:
	if col.a <= 0.002:
		return
	var dx: float = p1.x - p0.x
	var dy: float = p1.y - p0.y
	var l2: float = dx * dx + dy * dy
	var w: float = width if width > 0.6 else 0.6
	if l2 < 0.0025:
		disc(p0, w * 0.5, col)
		return
	if quad_n >= cap_quads:
		reserve(1)
	var l: float = sqrt(l2)
	var c: float = dx / l
	var s: float = dy / l
	var hx: float = (l + w) * (32.0 / 57.0)
	var hy: float = w * (32.0 / 5.0)
	var cx: float = (p0.x + p1.x) * 0.5
	var cy: float = (p0.y + p1.y) * 0.5
	var ax: float = hx * c
	var ay: float = hx * s
	var bx: float = -hy * s
	var by: float = hy * c
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = Vector2(cx - ax - bx, cy - ay - by)
	verts[b + 1] = Vector2(cx + ax - bx, cy + ay - by)
	verts[b + 2] = Vector2(cx + ax + bx, cy + ay + by)
	verts[b + 3] = Vector2(cx - ax + bx, cy - ay + by)
	uvs[b] = Vector2(0.75, 0.5)
	uvs[b + 1] = Vector2(1.0, 0.5)
	uvs[b + 2] = Vector2(1.0, 1.0)
	uvs[b + 3] = Vector2(0.75, 1.0)
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func arc_stroke(pos: Vector2, r: float, a0: float, a1: float, width: float, col: Color) -> void:
	if r <= 0.05 or col.a <= 0.002:
		return
	var span: float = a1 - a0
	if absf(span) >= TAU - 0.001:
		ring(pos, r, col, width >= 3.5)
		return
	var step_max: float = 2.0 * acos(clampf(1.0 - 0.35 / maxf(r, 0.35), -1.0, 1.0))
	var segs: int = clampi(int(ceil(absf(span) / maxf(step_max, 0.01))), 2, 20)
	ring_ribbon(pos, r, a0, a1, segs, width, col)


func diamond(pos: Vector2, dir: Vector2, sl: float, sw: float, col: Color) -> void:
	if col.a <= 0.002:
		return
	var d: Vector2 = dir.normalized() if dir.length_squared() > 0.0001 else Vector2.RIGHT
	var nrm: Vector2 = Vector2(-d.y, d.x)
	if quad_n >= cap_quads:
		reserve(1)
	var b: int = v_cursor
	v_cursor = b + 4
	quad_n += 1
	verts[b] = pos + d * sl
	verts[b + 1] = pos + nrm * sw
	verts[b + 2] = pos - d * sl * 0.55
	verts[b + 3] = pos - nrm * sw
	uvs[b] = ATLAS_UV_POINT
	uvs[b + 1] = ATLAS_UV_POINT
	uvs[b + 2] = ATLAS_UV_POINT
	uvs[b + 3] = ATLAS_UV_POINT
	cols[b] = col
	cols[b + 1] = col
	cols[b + 2] = col
	cols[b + 3] = col
	quad_count += 1


func upload_to(mesh: ArrayMesh) -> void:
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts.slice(0, v_cursor)
	arr[Mesh.ARRAY_TEX_UV] = uvs.slice(0, v_cursor)
	arr[Mesh.ARRAY_COLOR] = cols.slice(0, v_cursor)
	arr[Mesh.ARRAY_INDEX] = _shared_quad_idx.slice(0, quad_n * 6)
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


func finish_static(mesh: ArrayMesh) -> ArrayMesh:
	var target: ArrayMesh = mesh if mesh != null else ArrayMesh.new()
	if quad_n > 0:
		upload_to(target)
	else:
		target.clear_surfaces()
	begin()
	return target


func flush(ci: CanvasItem) -> void:
	if quad_n <= 0:
		return
	var mesh: ArrayMesh
	if mesh_cursor < meshes.size():
		mesh = meshes[mesh_cursor]
	else:
		mesh = ArrayMesh.new()
		meshes.append(mesh)
	mesh_cursor += 1
	upload_to(mesh)
	ci.draw_mesh(mesh, shape_atlas)
	flush_count += 1
	begin()
