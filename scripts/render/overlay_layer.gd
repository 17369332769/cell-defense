extends RefCounted
## 全屏叠加与加法发光层：暗角、Boss 高压暗角/转阶段压暗扭曲、胜负边光、淡入遮罩与 Additive 分桶发光。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE
const UITheme := preload("res://scripts/ui_theme.gd")

const VIEW_W := 1152.0
const VIEW_H := 648.0
const BOSS_AURA_MAX_ALPHA := 0.13
const BOSS_AURA_PULSE_PERIOD := 2.2
const BOSS_AURA_BAND_LAYERS := 6
const BOSS_AURA_BAND_WIDTH := 14.0

var r  # host Renderer (Node2D)
var b  # BatchCanvas

var vignette_mesh: ArrayMesh = null
var add_line_mesh: ArrayMesh = null


func setup(host) -> void:
	r = host
	b = host._batch


func draw_border_glow(c: Color, strength: float, _bands: int = 6) -> void:
	var bw: float = 10.0
	var n: int = 10
	for i in range(n):
		var f: float = 1.0 - float(i) / float(n)
		var a: float = clampf(strength * f * f * 0.5, 0.0, 1.0)
		if a <= 0.001:
			continue
		var off: float = float(i) * bw
		var col := Color(c.r, c.g, c.b, a)
		r.draw_rect(Rect2(off, off, VIEW_W - off * 2.0, bw), col)
		r.draw_rect(Rect2(off, VIEW_H - off - bw, VIEW_W - off * 2.0, bw), col)
		r.draw_rect(Rect2(off, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), col)
		r.draw_rect(Rect2(VIEW_W - off - bw, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), col)


func draw_vignette() -> void:
	if vignette_mesh == null:
		var saved_q: int = b.quad_count
		b.begin()
		var alphas: Array = [0.22, 0.14, 0.085, 0.045, 0.02]
		var bw: float = 26.0
		for i in range(5):
			var a: float = alphas[i]
			var off: float = float(i) * bw
			var vc := Color(0.012, 0.006, 0.035, a)
			b.rect(Rect2(off, off, VIEW_W - off * 2.0, bw), vc)
			b.rect(Rect2(off, VIEW_H - off - bw, VIEW_W - off * 2.0, bw), vc)
			b.rect(Rect2(off, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), vc)
			b.rect(Rect2(VIEW_W - off - bw, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), vc)
		vignette_mesh = b.finish_static(vignette_mesh)
		b.quad_count = saved_q
	r.draw_mesh(vignette_mesh, b.shape_atlas)


func _add_glow_at(ci: CanvasItem, tex: Texture2D, pos: Vector2, radius: float, col: Color) -> void:
	if radius <= 0.5 or col.a <= 0.004:
		return
	if tex != null:
		ci.draw_texture_rect(tex, Rect2(pos.x - radius, pos.y - radius, radius * 2.0, radius * 2.0), false, col)
	else:
		ci.draw_circle(pos, radius * 0.72, Color(col.r, col.g, col.b, col.a * 0.65))
		ci.draw_circle(pos, radius * 0.42, Color(col.r, col.g, col.b, col.a))
	r._add_layer_draws += 1


func _add_ring_tex_at(ci: CanvasItem, tex: Texture2D, pos: Vector2, radius: float, col: Color) -> void:
	if radius <= 0.5 or col.a <= 0.004:
		return
	if tex != null:
		ci.draw_texture_rect(tex, Rect2(pos.x - radius, pos.y - radius, radius * 2.0, radius * 2.0), false, col)
	else:
		ci.draw_arc(pos, radius * 0.72, 0.0, TAU, 28, col, maxf(1.2, radius * 0.07), true)
	r._add_layer_draws += 1


func _add_cloud_at(ci: CanvasItem, tex: Texture2D, pos: Vector2, half_w: float, half_h: float, col: Color, rot: float = 0.0) -> void:
	if col.a <= 0.004 or half_w <= 1.0 or half_h <= 1.0:
		return
	if tex != null:
		if absf(rot) > 0.001:
			ci.draw_set_transform(pos + r._shake, rot, Vector2.ONE)
			ci.draw_texture_rect(tex, Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), false, col)
			ci.draw_set_transform(r._shake, 0.0, Vector2.ONE)
		else:
			ci.draw_texture_rect(tex, Rect2(pos.x - half_w, pos.y - half_h, half_w * 2.0, half_h * 2.0), false, col)
	else:
		ci.draw_circle(pos, minf(half_w, half_h) * 0.9, Color(col.r, col.g, col.b, col.a * 0.8))
	r._add_layer_draws += 1


func draw_add_layer(ci: CanvasItem) -> void:
	r._add_layer_draws = 0
	if r.game == null:
		return
	r._ensure_init()
	ci.draw_set_transform(r._shake, 0.0, Vector2.ONE)
	var tm: float = r._time
	var glow_tex: Texture2D = r._fx_tex("glow_soft")
	var ring_tex: Texture2D = r._fx_tex("ring_soft")
	var cloud_tex: Texture2D = r._fx_tex("noise_cloud")

	var q_rings: Array = []
	var q_clouds: Array = []
	var q_lines: Array = []

	var towers = r.game.get("towers")
	if towers is Array:
		# 收敛后期过曝：塔越多，常驻底光越淡（40~80 塔不叠成白雾）
		var tower_dim: float = clampf(14.0 / maxf(float(towers.size()), 14.0), 0.35, 1.0)
		for tw in towers:
			if not (tw is Dictionary):
				continue
			var tp = tw.get("pos", null)
			if not (tp is Vector2):
				continue
			var tk: String = str(tw.get("type", "neutrophil"))
			var td: Dictionary = Data.TOWERS.get(tk, {})
			var tc = td.get("color", Color(0.4, 0.85, 1.0))
			if not (tc is Color):
				tc = Color(0.4, 0.85, 1.0)
			var lvl: int = clampi(r._as_num_int(tw.get("level", 1), 1), 1, 3)
			var tid_i: int = r._as_num_int(tw.get("id", 0), 0)
			var pr: float = 0.5 + 0.5 * sin(tm * 2.2 + float(tid_i) * 0.9)
			var rad: float = 20.0 + float(lvl - 1) * 4.0 + 1.5 * pr
			var al: float = 0.055 + 0.018 * float(lvl - 1) + 0.016 * pr
			if str(td.get("shape", "")) == "aura":
				al *= 0.65
			al *= tower_dim
			_add_glow_at(ci, glow_tex, tp, rad, Color(tc.r, tc.g, tc.b, al))
	var map: Dictionary = r._get_map()
	var entry_c: Vector2 = r._entry_center(map)
	var exit_c: Vector2 = r._exit_center(map)
	var pink: Color = UITheme.C.pink
	var cyan: Color = UITheme.C.cyan
	_add_glow_at(ci, glow_tex, entry_c, 26.0 + 1.5 * sin(tm * 3.0), Color(pink.r, pink.g, pink.b, 0.12))
	_add_glow_at(ci, glow_tex, entry_c, 18.0, Color(cyan.r, cyan.g, cyan.b, 0.075))
	var health_v = r.game.get("health")
	var health_ratio: float = clampf(r._as_num_float(health_v, float(Data.MAX_HEALTH)) / float(Data.MAX_HEALTH), 0.0, 1.0)
	var beat: float = pow(maxf(0.0, sin(tm * lerpf(8.5, 3.4, health_ratio))), 5.0)
	var org_col: Color = PALETTE.organ.lerp(Color(0.34, 0.10, 0.12), (1.0 - health_ratio) * 0.85)
	_add_glow_at(ci, glow_tex, exit_c, 29.0 + 4.0 * beat, Color(org_col.r, org_col.g, org_col.b, 0.135 + 0.075 * beat))

	var zs = r.game.get("zones")
	if zs is Array:
		# 区域密度衰减：多个腐蚀池/毒雾同屏时保持清透贴地
		var zone_dim: float = clampf(3.0 / maxf(float(zs.size()), 3.0), 0.45, 1.0)
		for z in zs:
			if not (z is Dictionary):
				continue
			var zpos = z.get("pos", null)
			if not (zpos is Vector2):
				continue
			var zr: float = maxf(r._as_num_float(z.get("radius", 48.0), 48.0), 8.0)
			var zttl: float = r._as_num_float(z.get("ttl", 1.0), 1.0)
			var ztmax: float = maxf(r._as_num_float(z.get("ttl_max", zttl), zttl), 0.001)
			var zfade: float = clampf(zttl / maxf(ztmax * 0.28, 0.05), 0.0, 1.0)
			var zkind: String = str(z.get("kind", "pool"))
			var zc: Color = Color(0.68, 0.95, 0.28)
			if zkind == "pool":
				zc = Color(0.62, 0.95, 0.30)
			elif zkind == "toxin":
				zc = Color(0.80, 0.98, 0.40)
			else:
				var zraw = z.get("color", null)
				if zraw is Color:
					zc = zraw
			var zpulse: float = 0.5 + 0.5 * sin(tm * 2.0 + float(zpos.x) * 0.03)
			var csz: float = zr * (1.18 + 0.06 * zpulse)
			_add_glow_at(ci, glow_tex, zpos, zr * 0.72, Color(zc.r, zc.g, zc.b, 0.045 * zfade * zone_dim))
			q_clouds.append([zpos, csz, csz * 0.92, Color(zc.r, zc.g, zc.b, (0.085 + 0.03 * zpulse) * zfade * zone_dim), 0.0])

	var dense_add: bool = r._beams.size() > 36
	# 光束密度衰减：开火越多，单发光球/光芯越收敛
	var beam_dim: float = clampf(10.0 / maxf(float(r._beams.size()), 10.0), 0.25, 1.0)
	for bm in r._beams:
		if not (bm is Dictionary):
			continue
		var bdur: float = maxf(r._as_num_float(bm.get("dur", 0.1), 0.1), 0.01)
		var bk: float = clampf(r._as_num_float(bm.get("t", 0.0), 0.0) / bdur, 0.0, 1.0)
		var bshape: String = str(bm.get("shape", "single"))
		var bcol_raw = bm.get("col", Color(0.6, 0.9, 1.0))
		var bcol: Color = bcol_raw if bcol_raw is Color else Color(0.6, 0.9, 1.0)
		var tgs = bm.get("targets", [])
		if not (tgs is Array) or tgs.is_empty():
			continue
		var bfrom_raw = bm.get("from", Vector2.ZERO)
		if not (bfrom_raw is Vector2):
			continue
		var from_v: Vector2 = bfrom_raw
		var ba: float = (1.0 - bk) * (1.0 - bk)
		if ba <= 0.004:
			continue
		var core_col: Color = bcol.lightened(0.45)
		match bshape:
			"single":
				var tp0 = tgs[0]
				if tp0 is Vector2:
					var tp_v: Vector2 = tp0
					var sdiff: Vector2 = tp_v - from_v
					var sdist: float = sdiff.length()
					var sdir: Vector2 = sdiff / sdist if sdist > 0.001 else Vector2.RIGHT
					var sm_off: float = minf(16.0, sdist * 0.35) if sdist > 4.0 else 0.0
					var smuzzle: Vector2 = from_v + sdir * sm_off
					var sflen: float = maxf(sdist - sm_off, 1.0)
					var sburst: int = clampi(int(bm.get("burst", 1)), 1, 5)
					var head_k: float = minf(1.0, bk * (1.55 if sburst > 1 else 1.45) * 1.45)
					var shead: Vector2 = smuzzle + sdir * (sflen * head_k)
					if sburst > 1:
						var sperp := Vector2(-sdir.y, sdir.x)
						var sside: float = (0.0 - float(sburst - 1) * 0.5) * 4.6
						shead += sperp * (sside + sin(head_k * PI) * sside * 0.55)
					_add_glow_at(ci, glow_tex, shead, 10.0 + 4.0 * ba, Color(core_col.r, core_col.g, core_col.b, 0.19 * ba * beam_dim))
					q_rings.append([tp_v, 12.0 + 12.0 * bk, Color(core_col.r, core_col.g, core_col.b, 0.16 * ba * beam_dim)])
					q_lines.append([smuzzle, shead, 2.2, Color(core_col.r, core_col.g, core_col.b, 0.20 * ba * beam_dim)])
			"laser", "rail", "sniper":
				var tp0 = tgs[0]
				if tp0 is Vector2:
					var tp_v: Vector2 = tp0
					_add_glow_at(ci, glow_tex, tp_v, 11.0 + 6.0 * ba, Color(core_col.r, core_col.g, core_col.b, 0.18 * ba * beam_dim))
					_add_glow_at(ci, glow_tex, from_v, 10.0, Color(core_col.r, core_col.g, core_col.b, 0.14 * ba * beam_dim))
					if (bshape == "rail" or bshape == "sniper") and not dense_add:
						_add_glow_at(ci, glow_tex, from_v.lerp(tp_v, 0.5), 10.0, Color(core_col.r, core_col.g, core_col.b, 0.10 * ba * beam_dim))
					q_rings.append([tp_v, 16.0 + 18.0 * bk, Color(core_col.r, core_col.g, core_col.b, 0.18 * ba * beam_dim)])
					q_lines.append([from_v, tp_v, 2.2, Color(core_col.r, core_col.g, core_col.b, 0.20 * ba * beam_dim)])
			"chain":
				var prev: Vector2 = from_v
				var first_ch = tgs[0]
				if first_ch is Vector2:
					var dch: Vector2 = first_ch - from_v
					var dlch: float = dch.length()
					if dlch > 4.0:
						prev = from_v + dch / dlch * minf(16.0, dlch * 0.35)
				var ch_col := Color(1.0, 0.92, 1.0, 0.18 * ba * beam_dim)
				var gl_col := Color(bcol.r, bcol.g, bcol.b, 0.18 * ba * beam_dim)
				for tv in tgs:
					if tv is Vector2:
						var tvv: Vector2 = tv
						_add_glow_at(ci, glow_tex, tvv, 9.5, gl_col)
						q_lines.append([prev, tvv, 2.0, ch_col])
						prev = tvv
			"cone":
				var tp1 = tgs[0]
				if tp1 is Vector2:
					var cdir: Vector2 = tp1 - from_v
					var clen_c: float = cdir.length()
					if clen_c > 4.0:
						var cbr: String = str(bm.get("branch", ""))
						var ccol: Color = bcol
						if cbr == "flame":
							ccol = Color(1.0, 0.58, 0.24)
						elif cbr == "frost":
							ccol = Color(0.66, 0.92, 1.0)
						q_clouds.append([from_v + cdir * 0.52, clen_c * 0.48, minf(clen_c * 0.48, 40.0), Color(ccol.r, ccol.g, ccol.b, 0.12 * (1.0 - bk * 0.55) * beam_dim), cdir.angle()])
			"splash":
				var tp2 = tgs[0]
				if tp2 is Vector2:
					var p0_v: Vector2 = tp2
					var ds: float = from_v.distance_to(p0_v)
					var dir_s: Vector2 = (p0_v - from_v) / ds if ds > 0.001 else Vector2.RIGHT
					var m_off_s: float = minf(16.0, ds * 0.35) if ds > 4.0 else 0.0
					var src_s: Vector2 = from_v + dir_s * m_off_s
					var arc_h_s: float = minf(46.0, ds * 0.28)
					var cur_s: Vector2 = src_s.lerp(p0_v, bk) + Vector2(0.0, -sin(bk * PI) * arc_h_s)
					_add_glow_at(ci, glow_tex, cur_s, 13.0 + 4.0 * ba, Color(bcol.r, bcol.g, bcol.b, 0.16 * ba * beam_dim))

	# 波纹密度衰减：多环同屏时收紧地面受光与 ring_soft 强度
	var ring_dim: float = clampf(8.0 / maxf(float(r._rings.size()), 8.0), 0.28, 1.0)
	for rg in r._rings:
		if not (rg is Dictionary):
			continue
		var rkind: String = str(rg.get("kind", "ring"))
		if rkind == "fill" or rkind == "toxin":
			continue
		var rdur: float = maxf(r._as_num_float(rg.get("dur", 0.3), 0.3), 0.01)
		var rk: float = clampf(r._as_num_float(rg.get("t", 0.0), 0.0) / rdur, 0.0, 1.0)
		if rk >= 0.94:
			continue
		var rpos = rg.get("pos", null)
		if not (rpos is Vector2):
			continue
		var rcol_raw = rg.get("col", Color(1.0, 1.0, 1.0))
		var rc: Color = rcol_raw if rcol_raw is Color else Color(1.0, 1.0, 1.0)
		var r0: float = r._as_num_float(rg.get("r0", 4.0), 4.0)
		var r1: float = r._as_num_float(rg.get("r1", 40.0), 40.0)
		var re: float = 1.0 - pow(1.0 - rk, 3.0)
		var rrad: float = lerpf(r0, r1, re)
		var ra: float = (1.0 - rk) * (1.0 - rk)
		var rpos_v: Vector2 = rpos
		_add_glow_at(ci, glow_tex, rpos_v, minf(rrad * 1.25 + 8.0, 56.0), Color(rc.r, rc.g, rc.b, 0.065 * ra * ring_dim))
		if rkind == "pulse":
			q_rings.append([rpos_v, minf(rrad * 1.12, 560.0), Color(rc.r, rc.g, rc.b, 0.13 * ra * ring_dim)])
		elif rkind == "combo" or rkind == "ring" or rkind == "shield":
			q_rings.append([rpos_v, rrad * 1.2 + 4.0, Color(rc.r, rc.g, rc.b, 0.10 * ra * ring_dim)])

	for qr in q_rings:
		_add_ring_tex_at(ci, ring_tex, qr[0], float(qr[1]), qr[2])

	var q_clouds_rot: Array = []
	for qc in q_clouds:
		if absf(float(qc[4])) <= 0.001:
			_add_cloud_at(ci, cloud_tex, qc[0], float(qc[1]), float(qc[2]), qc[3], 0.0)
		else:
			q_clouds_rot.append(qc)
	for qcr in q_clouds_rot:
		_add_cloud_at(ci, cloud_tex, qcr[0], float(qcr[1]), float(qcr[2]), qcr[3], float(qcr[4]))

	if not q_lines.is_empty():
		var saved_q: int = b.quad_count
		b.begin()
		for ql in q_lines:
			b.line(ql[0], ql[1], float(ql[2]), ql[3])
		add_line_mesh = b.finish_static(add_line_mesh)
		b.quad_count = saved_q
		if add_line_mesh.get_surface_count() > 0:
			ci.draw_mesh(add_line_mesh, b.shape_atlas)
			r._add_layer_draws += q_lines.size()


func fade_alpha() -> float:
	if r._fade_t <= 0.0:
		return 0.0
	var k: float = clampf(r._fade_t / maxf(r._fade_dur, 0.01), 0.0, 1.0)
	return 0.92 * k * k * (3.0 - 2.0 * k)


func draw_boss_aura() -> void:
	r._boss_aura_drawn = false
	r._boss_aura_draw_alpha = 0.0
	if r._boss_aura_alpha <= 0.01:
		return
	r._boss_aura_drawn = true
	var pulse: float = 0.5 + 0.5 * sin(r._time * TAU / BOSS_AURA_PULSE_PERIOD)
	var peak: float = BOSS_AURA_MAX_ALPHA * r._boss_aura_alpha * (0.72 + 0.28 * pulse)
	r._boss_aura_draw_alpha = peak
	var fx: float = 0.0
	var fy: float = Data.FIELD_TOP
	var fw: float = Data.VIEW_SIZE.x
	var fh: float = Data.FIELD_BOTTOM - Data.FIELD_TOP
	var layers: int = BOSS_AURA_BAND_LAYERS
	var band: float = BOSS_AURA_BAND_WIDTH
	var edge_h: float = float(layers) * band
	for i in range(layers):
		var k: float = 1.0 - float(i) / float(layers)
		var a: float = peak * k * k
		if a <= 0.001:
			continue
		var d0: float = float(i) * band
		var col := Color(0.90, 0.16, 0.36, a)
		r.draw_rect(Rect2(fx, fy + d0, fw, band), col)
		r.draw_rect(Rect2(fx, fy + fh - d0 - band, fw, band), col)
		if edge_h < fh * 0.5:
			var vh: float = fh - edge_h * 2.0
			r.draw_rect(Rect2(fx + d0, fy + edge_h, band, vh), col)
			r.draw_rect(Rect2(fx + fw - d0 - band, fy + edge_h, band, vh), col)


func draw_overlays(state: String) -> void:
	draw_boss_aura()
	draw_vignette()

	if r._boss_fx_t > 0.0:
		var dk: float = clampf(r._boss_fx_t / maxf(r._boss_fx_dur, 0.05), 0.0, 1.0)
		var prog: float = 1.0 - dk
		var env: float = pow(dk, 0.62) * (0.86 + 0.14 * sin(prog * PI * 4.0))
		var bc: Color = r._boss_fx_col
		var dim_col := Color(0.012 + 0.05 * bc.r, 0.014 + 0.02 * bc.g, 0.028 + 0.02 * bc.b, 0.42 * env)
		r.draw_rect(Rect2(0.0, 0.0, VIEW_W, VIEW_H), dim_col)
		var vn: int = 6
		for i in range(vn):
			var f: float = 1.0 - float(i) / float(vn)
			var va: float = 0.46 * env * f * f
			if va <= 0.002:
				continue
			var bw: float = 36.0 + float(i) * 22.0
			var vcol := Color(0.02, 0.01, 0.03, va)
			r.draw_rect(Rect2(0.0, 0.0, VIEW_W, bw), vcol)
			r.draw_rect(Rect2(0.0, VIEW_H - bw, VIEW_W, bw), vcol)
			r.draw_rect(Rect2(0.0, bw, bw, VIEW_H - bw * 2.0), vcol)
			r.draw_rect(Rect2(VIEW_W - bw, bw, bw, VIEW_H - bw * 2.0), vcol)
		draw_border_glow(bc, 0.40 * env)
		if r._boss_fx_kind == "summon" and r._font != null:
			var stxt: String = "首领召唤"
			var sfs: int = 15
			var stw: float = r._font.get_string_size(stxt, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
			r.draw_string(r._font, Vector2(VIEW_W * 0.5 - stw * 0.5, Data.FIELD_TOP + 36.0), stxt, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(1.0, 0.78, 0.48, 0.82 * env))

	if r._warp_t > 0.0 and not r._warp_pos.is_equal_approx(Vector2.ZERO):
		var wk: float = clampf(r._warp_t / maxf(r._warp_dur, 0.05), 0.0, 1.0)
		var wenv: float = pow(wk, 1.25)
		var wcol: Color = r._warp_col
		var wp: float = 1.0 - wk
		for i in range(3):
			var rr: float = 44.0 + float(i) * 32.0 + 30.0 * (1.0 - wk * wk)
			var off: float = wp * 0.55 + float(i) * 0.85
			r.draw_arc(r._warp_pos, rr, off, off + PI * 0.82, 20, Color(wcol.r, wcol.g, wcol.b, 0.40 * wenv), 2.6, true)
			r.draw_arc(r._warp_pos + Vector2(2.5 * wk, -1.8 * wk), rr * 0.93, off + PI, off + PI * 1.68, 20, Color(1.0, 0.88, 0.72, 0.26 * wenv), 1.8, true)
		for i in range(16):
			var ang: float = float(i) * TAU / 16.0 + 0.19
			var dv := Vector2(cos(ang), sin(ang))
			var r0: float = 200.0 + 70.0 * fposmod(float(i) * 0.37 + wp * 0.30, 1.0)
			var r1: float = r0 + 62.0 + 28.0 * sin(float(i) * 1.7)
			r.draw_line(r._warp_pos + dv * r0, r._warp_pos + dv * r1, Color(wcol.r, wcol.g, wcol.b, 0.16 * wenv), 1.6, true)

	if r._pulse_t > 0.0:
		var k: float = clampf(r._pulse_t / 0.55, 0.0, 1.0)
		var sy: float = lerpf(Data.FIELD_TOP, Data.FIELD_BOTTOM, 1.0 - k)
		r.draw_rect(Rect2(0.0, sy - 18.0, VIEW_W, 36.0), Color(r._pulse_col.r, r._pulse_col.g, r._pulse_col.b, 0.035 * k))
		r.draw_rect(Rect2(0.0, sy - 1.2, VIEW_W, 2.4), Color(r._pulse_col.r, r._pulse_col.g, r._pulse_col.b, 0.30 * k))
		draw_border_glow(r._pulse_col, 0.22 * k)

	if r._alarm_t > 0.0:
		var ap: float = 0.55 + 0.45 * sin(r._time * 18.0)
		draw_border_glow(Color(1.0, 0.22, 0.28), 0.62 * ap * clampf(r._alarm_t / 0.9, 0.0, 1.0))

	if r._hurt_t > 0.0:
		draw_border_glow(Color(1.0, 0.18, 0.22), 0.70 * clampf(r._hurt_t / 0.3, 0.0, 1.0))

	if state == "won" and r._won_t > 0.0:
		var wp2: float = 0.7 + 0.3 * sin(r._time * 5.0)
		draw_border_glow(Color(1.0, 0.85, 0.40), 0.48 * wp2 * clampf(r._won_t / 1.5, 0.0, 1.0))
	elif state == "lost":
		draw_border_glow(Color(0.90, 0.12, 0.18), 0.52)

	var fade_a: float = fade_alpha()
	if fade_a > 0.001:
		var deep: Color = UITheme.C.bg_deep
		r.draw_rect(Rect2(0.0, 0.0, VIEW_W, VIEW_H), Color(deep.r, deep.g, deep.b, fade_a))
		if fade_a > 0.35:
			draw_border_glow(UITheme.C.cyan, 0.18 * (fade_a - 0.35) / 0.57)
