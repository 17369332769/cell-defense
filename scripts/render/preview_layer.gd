extends RefCounted
## 放塔 / 拆塔悬停预览图层：预览路径、射程圈、3D/矢量幽灵、布局缓存与变化胶囊。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE

const VIEW_W := 1152.0
const V8_TOWER_FPS := 6.5
const V8_TOWER_SPRITE_SIZE := 48.0

var r  # host Renderer (Node2D)
var b  # BatchCanvas

var static_cache: Dictionary = {}
var reason_cache: Dictionary = {}
var frame_data: Dictionary = {}
var frame_ready: bool = false
var frame_state: String = ""
var frame_capsule: bool = false


func setup(host) -> void:
	r = host
	b = host._batch


func reset_cache() -> void:
	static_cache.clear()
	reason_cache.clear()
	frame_data = {}
	frame_ready = false
	frame_state = ""
	frame_capsule = false


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


static func reason_text(reason: String) -> String:
	match reason:
		"gold":
			return "金币不足"
		"path":
			return "会堵死路线"
		"enemy":
			return "有敌人"
		"blocked":
			return "不可建造"
		"occupied":
			return "已有防御塔"
		_:
			return "不可放置"


static func format_preview_stats(stats: Dictionary) -> String:
	if stats.is_empty():
		return ""
	if not bool(stats.get("valid", false)):
		return "路线将堵死"
	var dl: float = float(stats.get("delta_length", 0.0))
	var db: float = float(stats.get("delta_bonus", 0.0))
	var dl_txt: String
	if absf(dl) < 0.05:
		# 等长但路径不同（改道）与真正路线不变区分开；未提供 path_changed 时保持旧文案
		if bool(stats.get("path_changed", false)):
			dl_txt = "路线改道 · 等长"
		else:
			dl_txt = "路线不变"
	else:
		var rv: float = round(dl)
		if absf(dl - rv) < 0.05:
			dl_txt = "路线 %+d 格" % int(rv)
		else:
			dl_txt = "路线 %+.1f 格" % dl
	var db_pp: int = int(round(db * 100.0))
	var seg2: String = ""
	if db_pp > 0:
		seg2 = "击杀金币 +%d%%" % db_pp
	elif db_pp < 0:
		seg2 = "金币加成 %d%%" % db_pp
	if seg2 == "":
		return dl_txt
	return dl_txt + " · " + seg2


static func preview_stats_color(stats: Dictionary) -> Color:
	if not bool(stats.get("valid", false)):
		return Color(1.0, 0.36, 0.40)
	var dl: float = float(stats.get("delta_length", 0.0))
	var db: float = float(stats.get("delta_bonus", 0.0))
	if dl > 0.05:
		return Color(0.52, 0.95, 0.58).lerp(Color(1.0, 0.85, 0.40), 0.28 if db > 0.005 else 0.0)
	if dl < -0.05:
		return Color(1.0, 0.42, 0.44)
	if absf(dl) < 0.05 and bool(stats.get("path_changed", false)):
		return Color(0.45, 0.86, 1.0)
	if db > 0.005:
		return Color(0.80, 0.95, 0.55)
	if db < -0.005:
		return Color(1.0, 0.45, 0.46)
	return Color(0.55, 0.88, 0.98)


static func _pq_push(heap: Array, item: Vector2) -> void:
	heap.append(item)
	var i: int = heap.size() - 1
	while i > 0:
		var p: int = (i - 1) >> 1
		if heap[p].x <= item.x:
			break
		heap[i] = heap[p]
		i = p
	heap[i] = item


static func _pq_pop(heap: Array) -> Vector2:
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
		var rr: int = l + 1
		var s: int = l
		if rr < n and heap[rr].x < heap[l].x:
			s = rr
		if heap[s].x >= last.x:
			break
		heap[i] = heap[s]
		i = s
	heap[i] = last
	return top


func preview_route_path(place_cell: Vector2i, remove: bool) -> Array:
	if r.game == null:
		return []
	if r.game.has_method("preview_route_path"):
		var res = r.game.preview_route_path(place_cell, remove)
		return res if res is Array else []
	var map: Dictionary = r._get_map()
	var cols: int = Data.GRID_COLS
	var rows: int = Data.GRID_ROWS
	var n: int = cols * rows
	var entry_v = map.get("entry", null)
	var exit_v = map.get("exit", null)
	if not (entry_v is Vector2i) or not (exit_v is Vector2i):
		return []
	var entry_c: Vector2i = entry_v
	var exit_c: Vector2i = exit_v
	if not Data.cell_in_bounds(entry_c) or not Data.cell_in_bounds(exit_c):
		return []
	var walls := PackedByteArray()
	walls.resize(n)
	walls.fill(0)
	var blocked = map.get("blocked", [])
	if blocked is Array:
		for bc in blocked:
			if bc is Vector2i and Data.cell_in_bounds(bc):
				walls[bc.y * cols + bc.x] = 1
	var towers = r.game.get("towers")
	if towers is Array:
		for tw in towers:
			if tw is Dictionary:
				var tc = tw.get("cell", null)
				if tc is Vector2i and Data.cell_in_bounds(tc):
					walls[tc.y * cols + tc.x] = 1
	if Data.cell_in_bounds(place_cell):
		walls[place_cell.y * cols + place_cell.x] = 0 if remove else 1
	walls[entry_c.y * cols + entry_c.x] = 0
	walls[exit_c.y * cols + exit_c.x] = 0
	var neigh: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]
	var flow := PackedFloat32Array()
	flow.resize(n)
	flow.fill(INF)
	var x_idx: int = exit_c.y * cols + exit_c.x
	flow[x_idx] = 0.0
	var heap: Array = [Vector2(0.0, float(x_idx))]
	var diag: float = float(Data.DIAG_COST)
	while not heap.is_empty():
		var top: Vector2 = _pq_pop(heap)
		var d: float = top.x
		var idx: int = int(top.y)
		if d > flow[idx]:
			continue
		var c: int = idx % cols
		var row: int = int(float(idx) / float(cols))
		for i in range(8):
			var dir: Vector2i = neigh[i]
			var nc: int = c + dir.x
			var nr: int = row + dir.y
			if nc < 0 or nc >= cols or nr < 0 or nr >= rows:
				continue
			var nidx: int = nr * cols + nc
			if walls[nidx] != 0:
				continue
			var step: float = 1.0
			if i >= 4:
				if walls[row * cols + nc] != 0 or walls[nr * cols + c] != 0:
					continue
				step = diag
			var nd: float = d + step
			if nd < flow[nidx]:
				flow[nidx] = nd
				_pq_push(heap, Vector2(nd, float(nidx)))
	if flow[entry_c.y * cols + entry_c.x] >= INF:
		return []
	var out: Array = [entry_c]
	var cur: Vector2i = entry_c
	var guard: int = 0
	while cur != exit_c and guard < 400:
		guard += 1
		var best: Vector2i = cur
		var best_cost: float = INF
		var best_flow: float = INF
		for i in range(8):
			var dir: Vector2i = neigh[i]
			var nc: int = cur.x + dir.x
			var nr: int = cur.y + dir.y
			if nc < 0 or nc >= cols or nr < 0 or nr >= rows:
				continue
			var nidx: int = nr * cols + nc
			if walls[nidx] != 0:
				continue
			if i >= 4 and (walls[cur.y * cols + nc] != 0 or walls[nr * cols + cur.x] != 0):
				continue
			var f: float = flow[nidx]
			if f >= INF:
				continue
			var cost: float = (diag if i >= 4 else 1.0) + f
			if cost < best_cost - 0.001 or (absf(cost - best_cost) <= 0.001 and f < best_flow):
				best_cost = cost
				best_flow = f
				best = Vector2i(nc, nr)
		if best == cur:
			return []
		out.append(best)
		cur = best
	return out if cur == exit_c else []


static func _path_sample(pts: PackedVector2Array, cum: PackedFloat32Array, d: float) -> Vector2:
	var n: int = pts.size()
	if n < 2:
		return pts[0] if n == 1 else Vector2.ZERO
	var total: float = cum[n - 1]
	d = clampf(d, 0.0, total)
	var lo: int = 0
	var hi: int = n - 2
	while lo < hi:
		var mid: int = (lo + hi) >> 1
		if cum[mid + 1] < d:
			lo = mid + 1
		else:
			hi = mid
	var seg: float = cum[lo + 1] - cum[lo]
	var f: float = 0.0 if seg <= 0.0001 else (d - cum[lo]) / seg
	return pts[lo].lerp(pts[lo + 1], f)


func draw_preview_route(cells: Array, col: Color) -> void:
	if cells.size() < 2:
		return
	var pts := PackedVector2Array()
	for c in cells:
		if c is Vector2i and Data.cell_in_bounds(c):
			pts.append(Data.cell_center(c))
	if pts.size() < 2:
		return
	var n: int = pts.size()
	var cum := PackedFloat32Array()
	cum.resize(n)
	cum[0] = 0.0
	for i in range(1, n):
		cum[i] = cum[i - 1] + pts[i - 1].distance_to(pts[i])
	var total: float = cum[n - 1]
	var now: float = r._time
	b.begin()
	b.ribbon_polyline(pts, 11.0, _with_a(col, 0.15), false)
	b.ribbon_polyline(pts, 5.0, _with_a(col, 0.10), false)
	var dash_col: Color = _with_a(col, 0.62)
	for i in range(n - 1):
		var a_pt: Vector2 = pts[i]
		var b_pt: Vector2 = pts[i + 1]
		var seg_d: float = a_pt.distance_to(b_pt)
		if seg_d < 0.5:
			continue
		var dir_s: Vector2 = (b_pt - a_pt) / seg_d
		var pos_d: float = 0.0
		while pos_d < seg_d:
			var end_d: float = minf(pos_d + 7.0, seg_d)
			b.line(a_pt + dir_s * pos_d, a_pt + dir_s * end_d, 2.4, dash_col)
			pos_d += 14.0
	if total > 1.0:
		var flow_speed: float = 118.0
		var pulse_len: float = 16.0
		var spacing: float = 88.0
		var pulses: int = maxi(1, int(total / spacing))
		var pcol: Color = _with_a(col.lerp(Color(1.0, 1.0, 1.0), 0.42), 0.94)
		for k in range(pulses):
			var d0: float = fposmod(now * flow_speed + float(k) * spacing, total)
			var d1: float = minf(total, d0 + pulse_len)
			if d1 - d0 < 2.0:
				continue
			b.line(_path_sample(pts, cum, d0), _path_sample(pts, cum, d1), 3.4, pcol)
		var arrow_step: float = 108.0
		var arrow_n: int = maxi(1, int(total / arrow_step))
		var acol: Color = _with_a(col.lightened(0.28), 0.96)
		for k in range(arrow_n):
			var ad: float = (float(k) + 0.5) * total / float(arrow_n)
			var ap: Vector2 = _path_sample(pts, cum, ad)
			var ap2: Vector2 = _path_sample(pts, cum, minf(total, ad + 4.0))
			var dirv: Vector2 = ap2 - ap
			if dirv.length_squared() < 0.01:
				continue
			dirv = dirv.normalized()
			var perp := Vector2(-dirv.y, dirv.x)
			var tip: Vector2 = ap + dirv * 6.8
			b.line(ap - dirv * 2.6 + perp * 5.4, tip, 2.5, acol)
			b.line(ap - dirv * 2.6 - perp * 5.4, tip, 2.5, acol)
	var dot_col: Color = _with_a(col, 0.94)
	for i in range(n):
		var end_pt: bool = (i == 0 or i == n - 1)
		b.disc(pts[i], 4.2 if end_pt else 2.3, dot_col)
	var ep: Vector2 = pts[n - 1]
	var ep_pulse: float = 0.5 + 0.5 * sin(now * 5.0)
	b.disc(ep, 8.5, _with_a(col, 0.10 + 0.08 * ep_pulse))
	b.ring_ribbon(ep, 8.5 + 1.5 * ep_pulse, 0.0, TAU, 20, 2.0, _with_a(col, 0.88))
	b.ring_ribbon(ep, 12.5 + 2.0 * ep_pulse, 0.0, TAU, 22, 1.4, _with_a(col, 0.28 * (1.0 - ep_pulse * 0.5)))
	b.flush(r)


func scene_layout_key() -> String:
	var map: Dictionary = r._get_map()
	var tn: int = -1
	var lv_i: int = -1
	var rl_i: int = 0
	var rn: int = 0
	var rfirst: String = ""
	var rlast: String = ""
	if r.game != null:
		var towers = r.game.get("towers")
		if towers is Array:
			tn = towers.size()
		var lv = r.game.get("layout_version")
		if lv != null:
			lv_i = r._as_num_int(lv, -1)
		var rl = r.game.get("route_length")
		if rl != null:
			rl_i = int(round(r._as_num_float(rl, 0.0) * 100.0))
		var rv = r.game.get("route")
		if rv is Array:
			rn = rv.size()
			if rn > 0:
				rfirst = str(rv[0])
				rlast = str(rv[rn - 1])
	var blocked = map.get("blocked", [])
	var bn: int = blocked.size() if blocked is Array else -1
	return "%s|%s|%s|%d|%d|%d|%d|%s|%s" % [str(map.get("id", "")), str(map.get("entry", "")) + "/" + str(map.get("exit", "")), str(bn), tn, lv_i, rl_i, rn, rfirst, rlast]


func _preview_enemy_sig() -> int:
	if r.game == null:
		return 0
	var en = r.game.get("enemies")
	if not (en is Array):
		return 0
	var h: int = 0
	for e in en:
		if not (e is Dictionary):
			continue
		var k: String = str(e.get("kind", ""))
		var ed: Dictionary = Data.ENEMIES.get(k, {})
		if bool(ed.get("flying", false)):
			continue
		var c = e.get("cell", null)
		if c is Vector2i:
			h = (h * 31 + c.x * 73856093 + c.y * 19349663) & 0x7fffffff
		var tc = e.get("target_cell", null)
		if tc is Vector2i:
			h = (h * 31 + tc.x * 83492791 + tc.y * 29712153) & 0x7fffffff
	return h


func _preview_gold_enough(td: Dictionary) -> bool:
	var g = r.game.get("gold")
	return r._as_num_float(g, 0.0) >= float(td.get("cost", 0))


func prepare_frame(state: String) -> void:
	frame_data = compute_frame(state)
	frame_state = state
	frame_ready = true
	frame_capsule = bool(frame_data.get("capsule", false))


func compute_frame(state: String) -> Dictionary:
	var out: Dictionary = {
		"active": false, "capsule": false, "cell": Vector2i(-999, -999), "removing": false,
		"reason": "", "ok": true, "can_route": false, "has_stats": false, "stats": {},
		"route_valid": true, "stats_text": "", "skey": "", "td": {},
	}
	if state != "ready" and state != "fighting":
		return out
	if r.game == null or (bool(r.game.get("paused")) and not bool(r.allow_paused_hover)):
		return out
	var td: Dictionary = Data.TOWERS.get(r.build_type, {})
	var snap: Vector2 = r.mouse_pos
	if r.game.has_method("get_snap_pos"):
		snap = r.game.get_snap_pos(r.mouse_pos)
	var cell: Vector2i = Data.pos_to_cell(snap)
	if not Data.cell_in_bounds(cell):
		return out
	var sel_active: bool = r.selected_tower is Dictionary and not r.selected_tower.is_empty()
	var removing: bool = false
	if sel_active:
		var sel_id: int = int(r.selected_tower.get("id", -1))
		var found: bool = false
		var towers_v = r.game.get("towers")
		if towers_v is Array:
			for tw in towers_v:
				if not (tw is Dictionary):
					continue
				var tc = tw.get("cell", null)
				var same_cell: bool = (tc == cell) if tc is Vector2i else (Data.pos_to_cell(tw.get("pos", Vector2.ZERO)) == cell)
				if same_cell and int(tw.get("id", -1)) == sel_id:
					found = true
					break
		if not found:
			return out
		removing = true
	else:
		if not r.hover_enabled or td.is_empty():
			return out
	var layout_key: String = scene_layout_key()
	var reason: String = ""
	var ok: bool = true
	if not removing:
		if r.game.has_method("place_block_reason"):
			var rkey: String = "%s|%d,%d|%s|%d|%d" % [layout_key, cell.x, cell.y, r.build_type, _preview_enemy_sig(), 1 if _preview_gold_enough(td) else 0]
			if reason_cache.has(rkey):
				reason = str(reason_cache[rkey])
			else:
				r._v12_preview_calls += 1
				if reason_cache.size() >= 96:
					reason_cache.clear()
				reason = str(r.game.place_block_reason(snap, r.build_type))
				reason_cache[rkey] = reason
		else:
			reason = "" if _preview_gold_enough(td) else "gold"
		ok = reason == ""
	var can_route: bool = removing or reason == "" or reason == "gold" or reason == "path"
	var skey: String = "%s|%d,%d|%d" % [layout_key, cell.x, cell.y, 1 if removing else 0]
	var ctx = static_cache.get(skey, null)
	if ctx == null:
		var stats_c: Dictionary = {}
		var has_c: bool = false
		if r.game.has_method("preview_route_stats"):
			r._v12_preview_calls += 1
			var st = r.game.preview_route_stats(cell, removing)
			if st is Dictionary:
				stats_c = st
				has_c = true
		ctx = {"stats": stats_c, "has_stats": has_c}
		if static_cache.size() >= 64:
			static_cache.clear()
		static_cache[skey] = ctx
	var stats: Dictionary = {}
	var has_stats: bool = false
	if can_route:
		if r.game.has_method("preview_route_stats"):
			stats = ctx["stats"]
			has_stats = bool(ctx["has_stats"])
		elif reason == "path" and not removing:
			stats = {"valid": false, "length": 0.0, "ratio": 0.0, "bonus": 0.0, "delta_length": 0.0, "delta_bonus": 0.0}
			has_stats = true
	var route_valid: bool = bool(stats.get("valid", false)) if has_stats else true
	# 等长预览若 stats 未带 path_changed，则按新最短路与当前路线比对补齐（缓存后稳态零寻路）
	if has_stats and absf(float(stats.get("delta_length", 0.0))) < 0.05 and not stats.has("path_changed"):
		var p_cells: Array = []
		var pctx = static_cache.get(skey, null)
		if pctx != null:
			if not pctx.has("path_cells"):
				r._v12_preview_calls += 1
				pctx["path_cells"] = preview_route_path(cell, removing)
			p_cells = pctx["path_cells"]
		else:
			r._v12_preview_calls += 1
			p_cells = preview_route_path(cell, removing)
		var cur_route = r.game.get("route")
		var p_changed: bool = false
		if cur_route is Array:
			var cr: Array = cur_route
			if p_cells.size() != cr.size():
				p_changed = true
			else:
				for ci in range(p_cells.size()):
					if p_cells[ci] != cr[ci]:
						p_changed = true
						break
		else:
			p_changed = true
		stats["path_changed"] = p_changed
	var stats_text: String = format_preview_stats(stats) if has_stats else ""
	var capsule: bool = has_stats and r._font != null and stats_text != ""
	out["active"] = true
	out["capsule"] = capsule
	out["cell"] = cell
	out["removing"] = removing
	out["reason"] = reason
	out["ok"] = ok
	out["can_route"] = can_route
	out["has_stats"] = has_stats
	out["stats"] = stats
	out["route_valid"] = route_valid
	out["stats_text"] = stats_text
	out["skey"] = skey
	out["td"] = td
	return out


func capsule_pending(state: String) -> bool:
	if frame_ready and frame_state == state:
		return frame_capsule
	if state != "ready" and state != "fighting":
		return false
	if r.game == null or (bool(r.game.get("paused")) and not bool(r.allow_paused_hover)):
		return false
	if r._font == null:
		return false
	var fr: Dictionary = compute_frame(state)
	return bool(fr.get("capsule", false))


func draw_preview(state: String) -> void:
	r._preview_capsule_drawn = false
	r._preview_ghost_used_tex = false
	if not (frame_ready and frame_state == state):
		frame_data = compute_frame(state)
		frame_state = state
		frame_ready = true
		frame_capsule = bool(frame_data.get("capsule", false))
	var fr: Dictionary = frame_data
	if not bool(fr.get("active", false)):
		return
	var td: Dictionary = fr["td"]
	var cell: Vector2i = fr["cell"]
	var removing: bool = bool(fr["removing"])
	var reason: String = str(fr["reason"])
	var ok: bool = bool(fr["ok"])
	var can_route: bool = bool(fr["can_route"])
	var stats: Dictionary = fr["stats"]
	var has_stats: bool = bool(fr["has_stats"])
	var route_valid: bool = bool(fr["route_valid"])
	var stats_text: String = str(fr["stats_text"])
	r._preview_stats = stats
	var rcol: Color = preview_stats_color(stats) if has_stats else Color(0.55, 0.88, 0.98)

	var col: Color = td.get("color", Color(0.4, 0.85, 1.0))
	var accent: Color = td.get("accent", Color(0.85, 0.96, 1.0))
	if not removing:
		if reason == "gold":
			col = Color(1.0, 0.72, 0.26)
			accent = Color(1.0, 0.90, 0.62)
		elif not ok:
			col = Color(1.0, 0.36, 0.40)
			accent = Color(1.0, 0.75, 0.75)
		if has_stats:
			col = col.lerp(rcol, 0.38)
			accent = accent.lerp(rcol.lightened(0.35), 0.38)
	else:
		col = rcol
		accent = rcol.lightened(0.35)

	var now: float = r._time
	var ctr: Vector2 = Data.cell_center(cell)
	var cr: Rect2 = Data.cell_rect(cell)
	var half: float = Data.GRID * 0.5

	var ir: Rect2 = cr.grow(-2.0)
	var place_pulse: float = 0.5 + 0.5 * sin(now * 5.0)
	r.draw_circle(ctr, 22.0, _with_a(col, 0.055 + 0.045 * place_pulse))
	r.draw_arc(ctr, 22.5 + 1.2 * place_pulse, 0.0, TAU, 30, _with_a(col, 0.34 + 0.22 * place_pulse), 2.0, true)
	r.draw_arc(ctr, 19.0, 0.0, TAU, 28, _with_a(accent, 0.22), 1.2, true)
	r.draw_rect(ir, _with_a(col, 0.10 + 0.04 * place_pulse))
	r.draw_rect(ir, _with_a(col, 0.78), false, 1.8)
	var corner: float = 9.0
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var cp := Vector2(ctr.x + sx * (half - 4.0), ctr.y + sy * (half - 4.0))
			r.draw_line(cp, cp - Vector2(sx * corner, 0.0), _with_a(col, 0.95), 2.4, true)
			r.draw_line(cp, cp - Vector2(0.0, sy * corner), _with_a(col, 0.95), 2.4, true)

	var path_cells: Array = []
	if can_route and route_valid:
		var skey: String = str(fr["skey"])
		var pctx = static_cache.get(skey, null)
		if pctx != null:
			if not pctx.has("path_cells"):
				r._v12_preview_calls += 1
				pctx["path_cells"] = preview_route_path(cell, removing)
			path_cells = pctx["path_cells"]
		else:
			r._v12_preview_calls += 1
			path_cells = preview_route_path(cell, removing)
	r._preview_route = path_cells
	if path_cells.size() >= 2:
		draw_preview_route(path_cells, rcol)
	elif has_stats and not route_valid:
		var xp: float = 0.5 + 0.5 * sin(now * 7.0)
		r.draw_circle(ctr, 19.0, Color(1.0, 0.20, 0.26, 0.10 + 0.08 * xp))
		r.draw_arc(ctr, 20.0 + 1.0 * xp, 0.0, TAU, 26, Color(1.0, 0.32, 0.38, 0.55 + 0.30 * xp), 2.0, true)
		var xs: float = 10.5
		r.draw_line(ctr + Vector2(-xs, -xs), ctr + Vector2(xs, xs), Color(1.0, 0.30, 0.34, 0.34), 6.0, true)
		r.draw_line(ctr + Vector2(xs, -xs), ctr + Vector2(-xs, xs), Color(1.0, 0.30, 0.34, 0.34), 6.0, true)
		r.draw_line(ctr + Vector2(-xs, -xs), ctr + Vector2(xs, xs), Color(1.0, 0.38, 0.42, 0.96), 3.2, true)
		r.draw_line(ctr + Vector2(xs, -xs), ctr + Vector2(-xs, xs), Color(1.0, 0.38, 0.42, 0.96), 3.2, true)

	var reason_pill_y: float = -9999.0
	if not removing:
		r._draw_range(ctr, float(td.get("range", 100.0)), col, 0.06 if ok else 0.045, true)
		var bob: float = 1.0 + 0.03 * sin(now * 5.0)
		var ghost_aim: float = -PI * 0.5 + 0.28 * sin(now * 2.0)
		var gtex: Texture2D = r._tower_evo_tex(r.build_type, "", 1)
		if gtex != null:
			r._preview_ghost_used_tex = true
			var gmod := Color(1.05, 1.08, 1.15, 0.72)
			if reason == "gold":
				gmod = Color(1.12, 0.90, 0.48, 0.62)
			elif not ok:
				gmod = Color(1.15, 0.48, 0.50, 0.58)
			var ring_r: float = 23.5 + 0.8 * sin(now * 3.0)
			var ra0: float = now * 0.9
			r.draw_arc(ctr, ring_r, ra0, ra0 + PI * 1.4, 18, _with_a(accent, 0.34), 1.6, true)
			r.draw_arc(ctr, ring_r, ra0 + PI, ra0 + PI + PI * 0.7, 10, _with_a(col, 0.20), 1.2, true)
			for i in range(4):
				var ga: float = ra0 + float(i) * PI * 0.5
				r.draw_circle(ctr + Vector2(cos(ga), sin(ga)) * ring_r, 1.5, _with_a(accent, 0.48))
			var gsize: float = V8_TOWER_SPRITE_SIZE * bob
			var ghalf: float = gsize * 0.5
			var gfidx: int = int(floor(now * V8_TOWER_FPS))
			var grot: float = r._tower_layer.default_lane_angle(ctr) if r.build_type != "dendritic" else 0.0
			if absf(grot) > 0.0001:
				r.draw_set_transform(ctr, grot, Vector2.ONE)
				Data.UI_THEME.draw_sheet_frame(r, gtex, Rect2(-ghalf, -ghalf, gsize, gsize), gfidx, gmod)
				r.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			else:
				Data.UI_THEME.draw_sheet_frame(r, gtex, Rect2(ctr.x - ghalf, ctr.y - ghalf, gsize, gsize), gfidx, gmod)
		else:
			r.draw_set_transform(ctr - r._shake, 0.0, Vector2(bob, bob))
			r._draw_tower_body(r.build_type, "", 1, ghost_aim, col, accent, 0.0, now * 1.7, 0.68)
			r.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var bx: float = clampf(ctr.x, 44.0, VIEW_W - 44.0)
		var by: float = cr.position.y - 10.0
		if by < Data.FIELD_TOP + 16.0:
			by = cr.end.y + 16.0
		by = clampf(by, Data.FIELD_TOP + 16.0, Data.FIELD_BOTTOM - 14.0)
		var bp := Vector2(bx, by)
		var badge_ok: bool = ok and (not has_stats or route_valid)
		if badge_ok:
			r.draw_circle(bp, 10.0, Color(0.02, 0.05, 0.08, 0.85))
			r.draw_arc(bp, 10.0, 0.0, TAU, 20, _with_a(PALETTE.good, 0.95), 2.0, true)
			var ck := PackedVector2Array([bp + Vector2(-4.5, 0.0), bp + Vector2(-1.0, 3.8), bp + Vector2(5.0, -4.0)])
			r.draw_polyline(ck, PALETTE.good, 2.4, true)
		elif has_stats and not route_valid:
			reason_pill_y = bp.y
			r.draw_circle(bp, 10.0, Color(0.05, 0.02, 0.03, 0.88))
			r.draw_arc(bp, 10.0, 0.0, TAU, 20, _with_a(PALETTE.danger, 0.95), 2.0, true)
			r.draw_line(bp + Vector2(-3.8, -3.8), bp + Vector2(3.8, 3.8), PALETTE.danger, 2.4, true)
			r.draw_line(bp + Vector2(3.8, -3.8), bp + Vector2(-3.8, 3.8), PALETTE.danger, 2.4, true)
		else:
			reason_pill_y = bp.y
			var msg: String = reason_text(reason)
			var fs: int = 13
			var tw: float = 0.0 if r._font == null else r._font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var pill := Rect2(bp.x - tw * 0.5 - 9.0, bp.y - 11.0, tw + 18.0, 22.0)
			if r._pill_box != null:
				r._pill_box.bg_color = Color(0.03, 0.04, 0.07, 0.88)
				if reason == "gold":
					r._pill_box.border_color = Color(1.0, 0.74, 0.30, 0.75)
				else:
					r._pill_box.border_color = Color(1.0, 0.42, 0.46, 0.75)
				r.draw_style_box(r._pill_box, pill)
			else:
				r.draw_rect(pill, Color(0.03, 0.04, 0.07, 0.88))
			if r._font != null:
				var tc: Color = Color(1.0, 0.84, 0.55) if reason == "gold" else Color(1.0, 0.68, 0.70)
				r.draw_string(r._font, Vector2(bp.x - tw * 0.5, bp.y + 4.5), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)

	if (has_stats or bool(r.touch_confirm_active)) and r._font != null:
		var txt: String = stats_text
		if not removing and ok and (not has_stats or route_valid) and bool(r.touch_confirm_active):
			txt = (txt + " · 再点确认放置") if txt != "" else "再点确认放置"
		if txt != "":
			r._preview_capsule_drawn = true
			var fs2: int = 13
			var tw2: float = r._font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
			var tcol: Color = rcol.lightened(0.42)
			var lx: float = clampf(r.mouse_pos.x - tw2 * 0.5, tw2 * 0.5 + 12.0, VIEW_W - tw2 * 0.5 - 12.0)
			var ly: float = clampf(r.mouse_pos.y + 40.0, Data.FIELD_TOP + 20.0, Data.FIELD_BOTTOM - 18.0)
			if absf(ly - reason_pill_y) < 34.0:
				ly = reason_pill_y + 34.0 if reason_pill_y < ctr.y else reason_pill_y - 34.0
			ly = clampf(ly, Data.FIELD_TOP + 20.0, Data.FIELD_BOTTOM - 18.0)
			var pill2 := Rect2(lx - tw2 * 0.5 - 10.0, ly - 13.0, tw2 + 20.0, 26.0)
			if r._pill_box != null:
				r._pill_box.bg_color = Color(0.03, 0.04, 0.07, 0.94)
				r._pill_box.border_color = Color(rcol.r, rcol.g, rcol.b, 0.88)
				r.draw_style_box(r._pill_box, pill2)
			else:
				r.draw_rect(pill2, Color(0.03, 0.04, 0.07, 0.94))
			r.draw_string(r._font, Vector2(lx - tw2 * 0.5 + 1.2, ly + 5.9), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(0.0, 0.01, 0.03, 0.65))
			r.draw_string(r._font, Vector2(lx - tw2 * 0.5, ly + 4.6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, tcol)
