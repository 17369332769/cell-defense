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

var r  # host Renderer (Node2D)
var b  # BatchCanvas

var static_base_mesh: ArrayMesh = null
var static_top_mesh: ArrayMesh = null
var static_key: String = ""
var aura_links_cache: Dictionary = {}
var aura_links_key: String = ""
var bcol_cache: Dictionary = {}


func setup(host) -> void:
	r = host
	b = host._batch


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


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
		var fpos: Vector2 = info["pos"]
		var frng: float = float(info["range"])
		var fbranch: String = info["branch"]
		var fhot: bool = bool(info["is_sel"]) or bool(info["hovered"])
		var facol: Color = Color(0.42, 0.95, 0.66) if fbranch == "haste" else Color(1.0, 0.84, 0.40)
		if fbranch == "":
			facol = Color(1.0, 0.88, 0.55)
		b.disc(fpos, frng, _with_a(facol, (0.060 + 0.030 * breath) if fhot else (0.038 + 0.024 * breath)))
	for info in order:
		var pos: Vector2 = info["pos"]
		var rng: float = float(info["range"])
		var branch: String = info["branch"]
		var tid: int = int(info["id"])
		var hot: bool = bool(info["is_sel"]) or bool(info["hovered"])
		var acol: Color = Color(0.42, 0.95, 0.66) if branch == "haste" else Color(1.0, 0.84, 0.40)
		if branch == "":
			acol = Color(1.0, 0.88, 0.55)
		b.ring_ribbon(pos, rng, 0.0, TAU, 36, 9.0, _with_a(acol, (0.14 + 0.10 * breath) if hot else (0.075 + 0.065 * breath)))
		var off: float = now * (0.55 if branch == "haste" else -0.32)
		if hot:
			var n: int = 22
			var step: float = TAU / float(n)
			var dash_col: Color = _with_a(acol, 0.92)
			for i in range(n):
				var a0: float = off + float(i) * step
				b.ring_ribbon(pos, rng, a0, a0 + step * 0.55, 3, 2.2, dash_col)
		else:
			b.ring_ribbon(pos, rng, 0.0, TAU, 36, 1.9, _with_a(acol, 0.34 + 0.14 * breath))
			var arc_col: Color = _with_a(acol, 0.62 + 0.22 * breath)
			b.ring_ribbon(pos, rng, off, off + PI * 0.5, 10, 2.4, arc_col)
			b.ring_ribbon(pos, rng, off + PI, off + PI * 1.5, 10, 2.4, arc_col)
		var ph: float = fposmod(now * 0.55 + float(tid) * 0.17, 1.0)
		b.ring_ribbon(pos, rng * (0.86 + 0.13 * ph), 0.0, TAU, 32, 2.0, _with_a(acol, (1.0 - ph) * ((0.26 + 0.14 * breath) if hot else (0.12 + 0.10 * breath))))
		if branch == "empower":
			b.ring_ribbon(pos, rng * 0.96, now * 0.4, now * 0.4 + PI * 0.7, 12, 2.4, _with_a(Color(1.0, 0.92, 0.60), (0.30 + 0.18 * breath) if hot else (0.16 + 0.14 * breath)))
		var entries: Array = aura_links_cache.get(tid, [])
		var link_a: float = (0.24 + 0.24 * breath) if hot else (0.08 + 0.14 * breath)
		var link_col: Color = _with_a(acol, link_a)
		var dot_col: Color = _with_a(acol.lightened(0.25), (0.55 + 0.40 * breath) if hot else (0.35 + 0.45 * breath))
		var link_w: float = 2.4 if hot else 1.6
		var dot_r: float = 3.0 if hot else 2.2
		var dots: int = 3 if hot else 1
		for k in range(entries.size()):
			var ent: Array = entries[k]
			var oid: int = int(ent[0])
			var opos: Vector2 = ent[1]
			b.line(pos, opos, link_w, link_col)
			for kk in range(dots):
				var f: float = fposmod(now * 0.7 + float(kk) / float(dots) + float(k) * 0.19, 1.0)
				b.disc(pos.lerp(opos, f), dot_r, dot_col)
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
	var mvp_t: Dictionary = find_mvp_tower()
	var towers = r.game.get("towers")
	if not (towers is Array):
		return
	var sel_id: int = -1
	if r.selected_tower is Dictionary and not r.selected_tower.is_empty():
		sel_id = int(r.selected_tower.get("id", -1))
	var hover_cell := Vector2i(-99, -99)
	var can_hover: bool = (state == "ready" or state == "fighting") and not bool(r.game.paused) and r.hover_enabled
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
	var tsig_parts: int = 0
	for info in infos:
		tower_derive(info)
		tsig_parts = (tsig_parts * 31 + int(info["_tid"]) * 7 + int(info["_level"]) * 3 + (1 if bool(info["_buffed"]) else 0)) & 0x3fffffff
	var tkey: String = "%s|%d|%d" % [r._scene_layout_key(), infos.size(), tsig_parts]
	if static_base_mesh == null or static_top_mesh == null or static_key != tkey:
		var saved_q: int = b.quad_count
		b.begin()
		var sh_col := Color(0.0, 0.01, 0.03, 0.38)
		for info in infos:
			var sp: Vector2 = info["pos"]
			b.ellipse(sp + Vector2(1.5, 5.5), 21.0, 21.0 * 0.42, sh_col)
		static_base_mesh = b.finish_static(static_base_mesh)
		b.begin()
		var bar_col := Color(0.02, 0.05, 0.08, 0.72)
		for info in infos:
			var tp: Vector2 = info["pos"]
			var lv: int = int(info["_level"])
			var acc: Color = info["td"].accent
			var py: float = tp.y + 25.0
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
		draw_tower_top(info, true)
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
	var aim: float = float(t.get("aim_angle", 0.0))
	var level: int = clampi(int(t.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	var fire: float = clampf(float(t.get("fire_flash", 0.0)) / FLASH_TIME, 0.0, 1.0)
	var tid: int = int(t.get("id", 0))
	var now: float = r._time
	var phase: float = now * 1.7 + float(tid) * 0.93
	var lv_scale: float = 1.0 + 0.08 * float(level - 1)
	var breath: float = 0.5 + 0.5 * sin(now * AURA_BREATH_SPEED)
	var buffed: bool = info.has("buff_col")
	var buff_col: Color = info.get("buff_col", Color(1.0, 0.84, 0.40))
	if buffed:
		var bk: float = 0.10 + 0.20 * breath
		base_col = base_col.lerp(buff_col.lightened(0.55), bk)
		accent = accent.lerp(Color(1.0, 1.0, 1.0), 0.05 + 0.15 * breath)
	var sc: float = lv_scale * (1.0 + 0.035 * sin(phase) + 0.14 * fire + (0.035 * breath if buffed else 0.0))
	var mem: Dictionary = r._tower_mem.get(tid, {})
	var up: float = float(mem.get("up", 0.0))
	info["_level"] = level
	info["_aim"] = aim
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
	info["_recoil"] = Vector2(-cos(aim), -sin(aim)) * kick


func draw_tower_base(info: Dictionary, skip_static: bool = false) -> void:
	var pos: Vector2 = info["pos"]
	var hovered: bool = info["hovered"]
	var accent: Color = info["_accent"]
	var tid: int = int(info["_tid"])
	var level: int = int(info["_level"])
	var breath: float = float(info["_breath"])
	var buffed: bool = bool(info["_buffed"])
	var buff_col: Color = info["_buff_col"]
	var bcol: Color = info["_bcol"]
	var bc_pack: Array = info["_bcol_pack"]
	var holo_col: Color = info["_holo_col"]
	var glow_col: Color = info["_holo_glow_col"]
	var glow_k: float = float(info["_glow_k"])
	var up: float = float(info["_up"])
	var uk: float = float(info["_uk"])
	var now: float = r._time

	if not skip_static:
		b.ellipse(pos + Vector2(1.5, 5.5), 21.0, 21.0 * 0.42, Color(0.0, 0.01, 0.03, 0.38))
	b.disc(pos, 23.0, Color(glow_col.r, glow_col.g, glow_col.b, 0.04 + 0.025 * glow_k + (0.04 * breath if buffed else 0.0)))
	if level >= 2:
		b.disc(pos, 26.0 + 1.5 * glow_k, Color(bcol.r, bcol.g, bcol.b, 0.075 if level == 2 else 0.10 + 0.05 * breath))
	if level <= 1:
		var a1: float = now * 0.55 + float(tid) * 0.7
		b.arc_tile(pos, 23.5, a1, ATLAS_UV_LV1_HOLO, Color(holo_col.r, holo_col.g, holo_col.b, 0.32))
	elif level == 2:
		var a2: float = now * 0.75 + float(tid) * 0.9
		var ca2: float = cos(a2)
		var sa2: float = sin(a2)
		var h2o: float = 27.5 * SHAPE_K_ARC
		b.quad_cs(pos.x, pos.y, h2o, h2o, ca2, sa2, ATLAS_UV_ARC_DUAL, Color(bcol.r, bcol.g, bcol.b, 0.46))
		b.quad_cs(pos.x, pos.y, h2o, h2o, -ca2, -sa2, ATLAS_UV_ARC_DUAL, Color(holo_col.r, holo_col.g, holo_col.b, 0.36))
		var b2: float = -now * 0.95 + float(tid) * 0.4
		var cb2: float = cos(b2)
		var sb2: float = sin(b2)
		var h2i: float = 22.0 * SHAPE_K_ARC
		var bl25: Color = bc_pack[2]
		b.quad_cs(pos.x, pos.y, h2i, h2i, cb2, sb2, ATLAS_UV_ARC_DUAL, Color(bl25.r, bl25.g, bl25.b, 0.34))
		b.quad_cs(pos.x, pos.y, h2i, h2i, -cb2, -sb2, ATLAS_UV_ARC_DUAL, Color(holo_col.r, holo_col.g, holo_col.b, 0.28))
		var dx2: float = ca2 * 27.5
		var dy2: float = sa2 * 27.5
		var bl30: Color = bc_pack[3]
		var dc2 := Color(bl30.r, bl30.g, bl30.b, 0.50)
		b.disc(Vector2(pos.x + dx2, pos.y + dy2), 1.6, dc2)
		b.disc(Vector2(pos.x - dy2, pos.y + dx2), 1.6, dc2)
		b.disc(Vector2(pos.x - dx2, pos.y - dy2), 1.6, dc2)
		b.disc(Vector2(pos.x + dy2, pos.y - dx2), 1.6, dc2)
	else:
		var a3: float = now * 0.85 + float(tid) * 0.6
		var p3: float = 0.5 + 0.5 * sin(now * 3.2 + float(tid))
		b.disc(pos, 32.0 + 2.0 * p3, Color(bcol.r, bcol.g, bcol.b, 0.08 + 0.04 * p3))
		var ca3: float = cos(a3)
		var sa3: float = sin(a3)
		var h3o: float = (31.0 + 0.8 * p3) * SHAPE_K_ARC
		var bl15: Color = bc_pack[1]
		b.quad_cs(pos.x, pos.y, h3o, h3o, ca3, sa3, ATLAS_UV_ARC_HALF, Color(bl15.r, bl15.g, bl15.b, 0.52))
		b.quad_cs(pos.x, pos.y, h3o, h3o, -ca3, -sa3, ATLAS_UV_ARC_HALF, Color(accent.r, accent.g, accent.b, 0.40))
		var a3m: float = -a3 * 1.2
		var cm3: float = cos(a3m)
		var sm3: float = sin(a3m)
		var h3m: float = 26.5 * SHAPE_K_ARC
		b.quad_cs(pos.x, pos.y, h3m, h3m, cm3, sm3, ATLAS_UV_ARC_DUAL, Color(PALETTE.gold.r, PALETTE.gold.g, PALETTE.gold.b, 0.40 + 0.15 * p3))
		b.quad_cs(pos.x, pos.y, h3m, h3m, -cm3, -sm3, ATLAS_UV_ARC_DUAL, Color(holo_col.r, holo_col.g, holo_col.b, 0.32))
		var bl35: Color = bc_pack[4]
		b.arc_tile(pos, 21.5, a3 * 0.8, ATLAS_UV_ARC_DUAL, Color(bl35.r, bl35.g, bl35.b, 0.34))
		var sa3_0: float = a3 * 1.1
		var sdx: float = cos(sa3_0) * 35.0
		var sdy: float = sin(sa3_0) * 35.0
		var bl45: Color = bc_pack[5]
		var sc0 := Color(bcol.r, bcol.g, bcol.b, 0.18)
		var sc1 := Color(bl45.r, bl45.g, bl45.b, 0.90)
		var sc2 := Color(1.0, 1.0, 1.0, 0.85)
		var p_s0 := Vector2(pos.x + sdx, pos.y + sdy)
		var p_s1 := Vector2(pos.x - sdy, pos.y + sdx)
		var p_s2 := Vector2(pos.x - sdx, pos.y - sdy)
		var p_s3 := Vector2(pos.x + sdy, pos.y - sdx)
		b.disc(p_s0, 3.8, sc0); b.disc(p_s0, 1.9, sc1); b.disc(p_s0, 0.9, sc2)
		b.disc(p_s1, 3.8, sc0); b.disc(p_s1, 1.9, sc1); b.disc(p_s1, 0.9, sc2)
		b.disc(p_s2, 3.8, sc0); b.disc(p_s2, 1.9, sc1); b.disc(p_s2, 0.9, sc2)
		b.disc(p_s3, 3.8, sc0); b.disc(p_s3, 1.9, sc1); b.disc(p_s3, 0.9, sc2)
	if buffed:
		b.disc(pos, 24.0 + 3.0 * breath, Color(buff_col.r, buff_col.g, buff_col.b, 0.05 + 0.10 * breath))
		b.ring(pos, 26.0 + 1.6 * breath, Color(buff_col.r, buff_col.g, buff_col.b, 0.20 + 0.28 * breath), false)
	var mem: Dictionary = info.get("_mem", {})
	if up > 0.0:
		var uy: float = -22.0 * (1.0 - uk)
		var ucol = mem.get("col", info["_bcol"])
		if not (ucol is Color):
			ucol = accent
		b.ring(pos + Vector2(0.0, uy), 28.0 + 10.0 * (1.0 - uk), Color(1.0, 0.85, 0.40, 0.8 * uk), false)
		b.ring(pos + Vector2(0.0, uy * 0.5), 22.0 + 6.0 * (1.0 - uk), _with_a(ucol, 0.7 * uk), false)
	if hovered:
		b.ring(pos, 29.0 + 1.5 * sin(now * 5.0), _with_a(accent, 0.50), false)


func draw_tower_sprite_tex(info: Dictionary, ttex: Texture2D, fn: int, fw: float, fh: float) -> void:
	var pos: Vector2 = info["pos"]
	var recoil: Vector2 = info.get("_recoil", Vector2.ZERO)
	var pos_r: Vector2 = pos + recoil
	var tid: int = int(info["_tid"])
	var sc: float = float(info["_sc"])
	var fire: float = float(info["_fire"])
	var breath: float = float(info["_breath"])
	var buffed: bool = bool(info["_buffed"])
	var uk: float = float(info["_uk"])
	var tsize: float = V8_TOWER_SPRITE_SIZE * sc
	var half: float = tsize * 0.5
	var fidx: int = int(floor(r._time * V8_TOWER_FPS + float(tid) * 1.37))
	var bright: float = 1.0 + 0.55 * fire
	var mod_col := Color(bright, bright, bright, 1.0)
	if buffed:
		mod_col = mod_col.lerp(Color(1.25, 1.12, 0.86, 1.0), 0.18 + 0.10 * breath)
	if uk > 0.0:
		var white_k: float = pow(uk, 1.6) * 0.62
		mod_col = mod_col.lerp(Color(1.9, 1.82, 1.55, 1.0), white_k)
	var dest := Rect2(pos_r.x - half, pos_r.y - half, tsize, tsize)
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


func draw_tower_top(info: Dictionary, skip_static: bool = false) -> void:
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
	if str(td.get("shape", "")) != "aura":
		var adir := Vector2(cos(aim), sin(aim))
		var mp: Vector2 = pos + adir * (23.5 * lv_scale + 2.0 * fire)
		var mcol: Color = accent.lerp(base_col, 0.25).lightened(0.2)
		b.disc(mp, 4.2 + 2.8 * fire, Color(mcol.r, mcol.g, mcol.b, 0.24 + 0.28 * fire))
		b.disc(mp, 2.0 + 1.2 * fire, Color(1.0, 1.0, 1.0, 0.78))
		if fire > 0.06:
			var wk: Color = Color(1.0, 1.0, 1.0, 0.88 * fire)
			b.diamond(mp + adir * (3.5 * fire), adir, 7.0 + 7.0 * fire, 2.2 + 2.4 * fire, _with_a(mcol.lightened(0.25), 0.85 * fire))
			b.diamond(mp + adir * (2.0 * fire), adir, 4.0 + 4.0 * fire, 1.2 + 1.2 * fire, wk)
			var mperp := Vector2(-adir.y, adir.x)
			var cross_l: float = 6.5 + 5.0 * fire
			b.line(mp - mperp * cross_l, mp + mperp * cross_l, 1.8 + 1.2 * fire, _with_a(mcol.lightened(0.35), 0.75 * fire))
			b.line(mp - adir * 2.0, mp + adir * (5.0 + 4.0 * fire), 1.6, wk)
		b.ring_ribbon(mp, 5.2 + 3.0 * fire, aim - 0.9, aim + 0.9, 4, 1.3, _with_a(mcol, 0.55))
	if not skip_static:
		var py: float = pos.y + 25.0
		var bw: float = float(level) * 8.0 + 4.0
		b.rect(Rect2(pos.x - bw * 0.5, py - 3.2, bw, 6.4), Color(0.02, 0.05, 0.08, 0.72))
		for i in range(level):
			var px: float = pos.x - float(level - 1) * 4.0 + float(i) * 8.0
			var pc: Color = PALETTE.gold if level >= 3 else accent
			b.disc(Vector2(px, py), 2.3, pc)
	if is_sel:
		var pr: float = 29.0 + 1.5 * sin(now * 4.5)
		b.ring(pos, pr, Color(accent.r, accent.g, accent.b, 0.18), true)
		b.ring(pos, pr, _with_a(accent, 0.95), false)
		var a0: float = now * 0.8
		var dx: float = cos(a0) * (pr + 4.0)
		var dy: float = sin(a0) * (pr + 4.0)
		var sc_sel: Color = _with_a(accent, 0.9)
		b.disc(Vector2(pos.x + dx, pos.y + dy), 2.6, sc_sel)
		b.disc(Vector2(pos.x - dy, pos.y + dx), 2.6, sc_sel)
		b.disc(Vector2(pos.x - dx, pos.y - dy), 2.6, sc_sel)
		b.disc(Vector2(pos.x + dy, pos.y - dx), 2.6, sc_sel)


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
