extends RefCounted
## 核心子模块 · 流场寻路：八向流场 Dijkstra、路线追踪、路线指标与放塔/拆塔预览（由 scripts/game.gd 门面持有）。
const Data := preload("res://scripts/data.gd")
const INF_DIST := 1e9
# 固定顺序：先 4 个正交，再 4 个对角（_next_hop 并列时优先正交、再按此顺序）
const NEIGHBORS := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]

var g  # 宿主 scripts/game.gd 实例


func _init(host = null) -> void:
	g = host


func _compute_flow(extra_idx: int = -1) -> PackedFloat32Array:
	return _compute_flow_with_walls(g._wall, extra_idx)


## 用给定墙表算从各格到出口的最短距离（8 邻域 + 对角不切墙角，正交 1 / 对角 DIAG_COST）。
func _compute_flow_with_walls(walls: PackedByteArray, extra_idx: int = -1) -> PackedFloat32Array:
	var cols: int = Data.GRID_COLS
	var rows: int = Data.GRID_ROWS
	var n: int = cols * rows
	var dist := PackedFloat32Array()
	dist.resize(n)
	dist.fill(INF_DIST)
	var exit_cell: Vector2i = g.map.exit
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
	return g._flow[cell.y * Data.GRID_COLS + cell.x]


func _is_walkable_cell(cell: Vector2i) -> bool:
	if not Data.cell_in_bounds(cell):
		return false
	return g._wall[cell.y * Data.GRID_COLS + cell.x] == 0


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
	return _next_hop_with(cell, g._wall, g._flow)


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
	var start_cell: Vector2i = g.map.entry
	var goal_cell: Vector2i = g.map.exit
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
	g.layout_version += 1
	g._aura_dirty = true
	var cols: int = Data.GRID_COLS
	g._wall = g._base_wall.duplicate()
	g._tower_cells.clear()
	for t in g.towers:
		var tc: Vector2i = t.cell
		g._tower_cells.append(tc)
		g._wall[tc.y * cols + tc.x] = 1
	var en: Vector2i = g.map.entry
	var ex: Vector2i = g.map.exit
	g._wall[en.y * cols + en.x] = 0
	g._wall[ex.y * cols + ex.x] = 0
	g._flow = _compute_flow(-1)
	_rebuild_route()
	_compute_route_metrics()
	for e in g.enemies:
		if g._wave._is_flying(e.kind):
			continue  # 飞行敌人不走流场
		var ecell: Vector2i = e.cell
		e.remaining = _flow_dist(ecell)
		if e.target_cell == ecell or not _can_step(ecell, e.target_cell) or _flow_dist(e.target_cell) >= INF_DIST:
			e.target_cell = _next_hop(ecell)


func _rebuild_route() -> void:
	g.route = _trace_route_with(g._wall, g._flow)


## 当前迷宫路线的可见化指标：沿 route 相邻格心累计长度（格）、直线基准、绕行系数与金币加成。
func _compute_route_metrics() -> void:
	g.route_length = 0.0
	for i in range(1, g.route.size()):
		var a: Vector2i = g.route[i - 1]
		var b: Vector2i = g.route[i]
		if a.x != b.x and a.y != b.y:
			g.route_length += float(Data.DIAG_COST)
		else:
			g.route_length += 1.0
	g.route_base = Vector2(g.map.exit - g.map.entry).length()
	if g.route.is_empty() or g.route_base <= 0.0:
		g.route_ratio = 1.0
	else:
		g.route_ratio = g.route_length / g.route_base
	g.route_gold_bonus = Data.route_gold_bonus_for_ratio(g.route_ratio)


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
		"path_changed": false,
	}
	if not Data.cell_in_bounds(cell):
		return zero
	var cols: int = Data.GRID_COLS
	var idx: int = cell.y * cols + cell.x
	var walls: PackedByteArray = g._wall.duplicate()
	if remove:
		var found: bool = false
		for t in g.towers:
			if t.cell == cell:
				found = true
				break
		if not found:
			return zero
		walls[idx] = 0
	else:
		if cell == g.map.entry or cell == g.map.exit or walls[idx] != 0:
			return zero
		walls[idx] = 1
	var flow: PackedFloat32Array = _compute_flow_with_walls(walls, -1)
	var entry_cell: Vector2i = g.map.entry
	var d: float = flow[entry_cell.y * cols + entry_cell.x]
	if d >= INF_DIST:
		return zero
	var ratio: float = d / g.route_base if g.route_base > 0.0 else 1.0
	var bonus: float = Data.route_gold_bonus_for_ratio(ratio)
	# 等长但走向不同的改道也要能被提示：直接比对预览路线与当前真实路线
	var new_route: Array = _trace_route_with(walls, flow)
	var path_changed: bool = (new_route != g.route)
	return {
		"valid": true,
		"length": d,
		"ratio": ratio,
		"bonus": bonus,
		"delta_length": d - g.route_length,
		"delta_bonus": bonus - g.route_gold_bonus,
		"path_changed": path_changed,
	}


## 预览：假设在 cell 放塔（remove=false）或拆塔（remove=true）后的完整路线格序列。
## 与 _rebuild_flow/_rebuild_route 共用同一套流场与 _next_hop_with 步进规则，保证预览虚线与真实放塔路线 100% 一致。
func preview_route_path(cell: Vector2i, remove: bool = false) -> Array:
	if not Data.cell_in_bounds(cell):
		return []
	var cols: int = Data.GRID_COLS
	var idx: int = cell.y * cols + cell.x
	var walls: PackedByteArray = g._wall.duplicate()
	if remove:
		var found: bool = false
		for t in g.towers:
			if t.cell == cell:
				found = true
				break
		if not found:
			return []
		walls[idx] = 0
	else:
		if cell == g.map.entry or cell == g.map.exit or walls[idx] != 0:
			return []
		walls[idx] = 1
	var flow: PackedFloat32Array = _compute_flow_with_walls(walls, -1)
	return _trace_route_with(walls, flow)


## 假设 extra_idx 再被堵上后，入口与所有存活地面敌人所在格是否仍能连通到出口。
## 只需连通性，用与流场相同通行规则（8 邻域 + 对角不切墙角）的 BFS，比整张 Dijkstra 更快。
func _can_reach_with_extra(extra_idx: int) -> bool:
	var cols: int = Data.GRID_COLS
	var rows: int = Data.GRID_ROWS
	var walls: PackedByteArray = g._wall
	var exit_cell: Vector2i = g.map.exit
	var exit_idx: int = exit_cell.y * cols + exit_cell.x
	if exit_idx == extra_idx:
		return false
	var targets: Dictionary = {}
	var entry_cell: Vector2i = g.map.entry
	targets[entry_cell.y * cols + entry_cell.x] = true
	for e in g.enemies:
		if g._wave._is_flying(e.kind):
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
