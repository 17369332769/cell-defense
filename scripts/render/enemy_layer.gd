extends RefCounted
## 病原体与首领渲染图层：3D 分组精灵、4 档 Boss 变体身份光环、状态环、变异徽记、狂化残影与血盾条。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE
const BatchCanvasScript := preload("res://scripts/render/batch_canvas.gd")
const UnitFallback := preload("res://scripts/render/unit_fallback.gd")

const ATLAS_UV_ARC_DUAL := BatchCanvasScript.ATLAS_UV_ARC_DUAL
const ATLAS_UV_ARC_TRI := BatchCanvasScript.ATLAS_UV_ARC_TRI
const V8_ENEMY_FPS := 8.0
const V8_SPRINTER_FPS := 14.0
const V8_BOSS_SPRITE_SIZE := 88.0
const V8_ENEMY_SIZE_MULT := 2.75

var r  # host Renderer (Node2D)
var b  # BatchCanvas


func setup(host) -> void:
	r = host
	b = host._batch


static func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


func enemy_dir(e: Dictionary, pos: Vector2) -> Vector2:
	var eid: int = int(e.get("id", 0))
	var kind: String = str(e.get("kind", "virus"))
	var def: Dictionary = Data.ENEMIES.get(kind, {})
	if bool(def.get("flying", false)) and r.game != null:
		var gm = r.game.get("map")
		if gm is Dictionary and gm.has("exit"):
			var ex = gm["exit"]
			if ex is Vector2i and Data.cell_in_bounds(ex):
				var ed: Vector2 = Data.cell_center(ex) - pos
				if ed.length_squared() > 9.0:
					var edn: Vector2 = ed.normalized()
					r._enemy_dirs[eid] = edn
					return edn
	var tc_v = e.get("target_cell", null)
	if tc_v is Vector2i:
		var tc: Vector2i = tc_v
		if Data.cell_in_bounds(tc):
			var tp: Vector2 = Data.cell_center(tc)
			var d: Vector2 = tp - pos
			if d.length_squared() > 16.0:
				var dn: Vector2 = d.normalized()
				r._enemy_dirs[eid] = dn
				return dn
	var mem = r._enemy_dirs.get(eid, null)
	if mem is Vector2:
		return mem
	return Vector2.RIGHT


static func _loco_turn_speed(kind: String, is_boss: bool) -> float:
	if is_boss:
		return 5.0
	match kind:
		"sprinter":
			return 12.5
		"spore", "aerosol":
			return 10.0
		"bacteria", "splitter":
			return 8.5
		_:
			return 7.5


func update_enemy_loco(dt: float) -> void:
	if r.game == null:
		return
	var enemies = r.game.enemies
	if not (enemies is Array):
		return
	var paused: bool = str(r.game.get("state")) == "paused"
	var alive: Dictionary = {}
	for e in enemies:
		if not (e is Dictionary):
			continue
		var eid: int = int(e.get("id", 0))
		alive[eid] = true
		var kind: String = str(e.get("kind", "virus"))
		var def: Dictionary = Data.ENEMIES.get(kind, {})
		var is_boss: bool = bool(def.get("is_boss", false))
		var radius: float = maxf(float(e.get("radius", def.get("radius", 12.0))), 6.0)
		var pos: Vector2 = e.get("pos", Vector2.ZERO)
		var raw_dir: Vector2 = enemy_dir(e, pos)
		var prog: float = float(e.get("progress", -1.0))
		var st = r._enemy_loco.get(eid, null)
		if not (st is Dictionary):
			var init_ang: float = raw_dir.angle() if raw_dir.length_squared() > 0.01 else 0.0
			var init_dist: float = prog if prog >= 0.0 else 0.0
			r._enemy_loco[eid] = {
				"pos": pos,
				"heading": init_ang,
				"dist": init_dist,
				"roll": fposmod(float(eid) * 1.37, TAU),
				"roll_dir": -1.0 if raw_dir.x < -0.1 else 1.0,
				"step_t": 0.0,
				"speed_blend": 1.0,
				"last_prog": prog,
			}
			continue
		if paused:
			continue
		var prev_pos: Vector2 = st["pos"]
		var dp: Vector2 = pos - prev_pos
		var moved: float = dp.length()
		var dist_step: float = moved
		if prog >= 0.0:
			var lp: float = float(st["last_prog"])
			if lp >= 0.0 and prog >= lp:
				dist_step = maxf(moved, prog - lp)
			st["last_prog"] = prog
		var target_dir: Vector2 = dp.normalized() if moved > 0.04 else raw_dir
		var target_ang: float = target_dir.angle() if target_dir.length_squared() > 0.01 else float(st["heading"])
		var cur_ang: float = float(st["heading"])
		var diff: float = angle_difference(cur_ang, target_ang)
		var max_turn: float = _loco_turn_speed(kind, is_boss) * dt
		if absf(diff) <= max_turn:
			cur_ang = target_ang
		else:
			cur_ang += signf(diff) * max_turn
		st["heading"] = wrapf(cur_ang, -PI, PI)
		st["pos"] = pos
		st["dist"] = float(st["dist"]) + dist_step
		var rdir: float = float(st["roll_dir"])
		if dp.x < -0.08:
			rdir = -1.0
		elif dp.x > 0.08:
			rdir = 1.0
		st["roll_dir"] = rdir
		st["roll"] = wrapf(float(st["roll"]) + (dist_step * rdir) / maxf(radius * 0.90, 7.0), -TAU, TAU)
		var target_blend: float = 1.0 if moved > 0.02 else 0.0
		st["speed_blend"] = lerpf(float(st["speed_blend"]), target_blend, clampf(dt * 8.0, 0.0, 1.0))
	if r._enemy_loco.size() > alive.size():
		for k in r._enemy_loco.keys():
			if not alive.has(k):
				r._enemy_loco.erase(k)


static func _compute_loco(kind: String, bvar: String, flying: bool, radius: float, dir: Vector2, heading: float, dist: float, roll_ang: float, t: float, eid: int, sprint_t: float, slow: float) -> Dictionary:
	var seed: float = float(eid % 97) * 0.6180339887 * TAU
	var hdir := Vector2(cos(heading), sin(heading))
	var perp := Vector2(-hdir.y, hdir.x)
	var offset := Vector2.ZERO
	var rot: float = 0.0
	var scl := Vector2.ONE
	var sh_scale := Vector2.ONE
	var sh_alpha: float = 1.0
	var sh_off := Vector2.ZERO
	var stomp_ripple: float = -1.0
	var wake: float = 0.0
	var slow_damp: float = 0.72 if slow > 0.0 else 1.0

	if kind == "boss":
		match bvar:
			"sky_lord":
				# 空袭噬菌王：前螯严格对准行进航向（模型 -Y 为机头 -> +PI/2），4 翼后掠节律振翅悬掠
				var wf: float = t * (3.6 if slow > 0.0 else 4.8) + seed
				var flap: float = sin(wf)
				var flare: float = cos(wf)
				offset = perp * (sin(wf * 0.5) * 2.4) + Vector2(0.0, -7.5 + flap * 5.0)
				rot = wrapf(heading + PI * 0.5 + sin(wf * 0.5) * 0.09, -PI, PI)
				scl = Vector2(1.0 + 0.14 * flare, 1.0 - 0.08 * flare)
				var alt: float = clampf((-offset.y) / 12.5, 0.0, 1.0)
				sh_scale = Vector2(0.96 - 0.20 * alt, 0.96 - 0.20 * alt)
				sh_alpha = 0.88 - 0.26 * alt
				sh_off = Vector2(offset.x * 0.45, 10.0)
			"brood":
				# 增殖母体：厚重蠕动搏动前涌 + 孢子黏液尾迹
				var ph_b: float = dist * 0.095 + seed
				var heave: float = sin(ph_b)
				offset = hdir * (-cos(ph_b) * 3.4 * slow_damp) + Vector2(0.0, -absf(sin(ph_b * 0.5)) * 3.2)
				rot = sin(ph_b * 0.5) * 0.10
				scl = Vector2(1.0 + 0.13 * heave, 1.0 - 0.10 * heave)
				sh_scale = Vector2(1.0 + 0.10 * heave, 1.0 - 0.05 * heave)
				sh_off = Vector2(offset.x * 0.55, 0.0)
				wake = 0.80
			"apex":
				# 终极耐药体：掠食巨兽沉重交替大步 + 落脚压扁顿挫 + 震地微纹
				var cyc_a: float = dist * 0.044 + seed * 0.15915
				var step_u: float = fposmod(cyc_a, 1.0)
				var side_a: float = 1.0 if (int(floor(cyc_a)) % 2 == 0) else -1.0
				var lift_a: float = sin(step_u * PI)
				var imp_a: float = pow(maxf(0.0, 1.0 - step_u * 3.4), 2.0)
				offset = hdir * (lift_a * 3.2 * slow_damp) + Vector2(side_a * lift_a * 1.8, -lift_a * 6.4 + imp_a * 2.8)
				rot = side_a * (0.145 * lift_a - 0.05 * imp_a) + clampf(hdir.x, -1.0, 1.0) * 0.06
				scl = Vector2(1.0 + 0.13 * imp_a - 0.04 * lift_a, 1.0 - 0.12 * imp_a + 0.06 * lift_a)
				sh_scale = Vector2(1.0 + 0.16 * imp_a - 0.12 * lift_a, 1.0 + 0.14 * imp_a - 0.12 * lift_a)
				sh_alpha = 1.0 + 0.28 * imp_a - 0.18 * lift_a
				sh_off = Vector2(offset.x * 0.45, 0.0)
				if step_u < 0.62:
					stomp_ripple = step_u / 0.62
			_:
				# 重盾超级细菌（及默认 Boss）：巨像重甲交替重踏 + 震地微纹
				var cyc_g: float = dist * 0.042 + seed * 0.15915
				var step_g: float = fposmod(cyc_g, 1.0)
				var side_g: float = 1.0 if (int(floor(cyc_g)) % 2 == 0) else -1.0
				var lift_g: float = sin(step_g * PI)
				var imp_g: float = pow(maxf(0.0, 1.0 - step_g * 3.6), 2.0)
				offset = Vector2(side_g * lift_g * 2.2, -lift_g * 5.8 + imp_g * 2.6)
				rot = side_g * (0.14 * lift_g - 0.045 * imp_g)
				scl = Vector2(1.0 + 0.125 * imp_g - 0.04 * lift_g, 1.0 - 0.115 * imp_g + 0.055 * lift_g)
				sh_scale = Vector2(1.0 + 0.16 * imp_g - 0.11 * lift_g, 1.0 + 0.14 * imp_g - 0.11 * lift_g)
				sh_alpha = 1.0 + 0.28 * imp_g - 0.18 * lift_g
				if step_g < 0.60:
					stomp_ripple = step_g / 0.60
	elif flying:
		if kind == "phage":
			# 噬菌体：掠食俯冲滑翔 + 航向压弯
			var sw_f: float = t * (2.8 if slow > 0.0 else 3.8) + seed
			var swoop: float = sin(sw_f)
			offset = Vector2(cos(sw_f * 0.5) * 1.8, -7.2 + swoop * 4.2)
			rot = clampf(hdir.x, -1.0, 1.0) * 0.17 + sin(sw_f * 0.7) * 0.09
			scl = Vector2(1.0 - 0.06 * swoop, 1.0 + 0.07 * swoop)
			var alt_p: float = clampf((-offset.y) / 12.0, 0.0, 1.0)
			sh_scale = Vector2(0.92 - 0.16 * alt_p, 0.92 - 0.16 * alt_p)
			sh_alpha = 0.92 - 0.22 * alt_p
		else:
			# 飞沫：轻柔气流双频浮沉 + 微旋
			var dr_f: float = t * (2.0 if slow > 0.0 else 2.8) + seed
			var bob: float = sin(dr_f)
			offset = Vector2(cos(dr_f * 0.65) * 2.2, -5.8 + bob * 3.8)
			rot = wrapf(t * 0.35 + sin(dr_f * 0.5) * 0.22 + seed, -TAU, TAU)
			scl = Vector2(1.0 + 0.06 * cos(dr_f), 1.0 - 0.06 * cos(dr_f))
			var alt_a: float = clampf((-offset.y) / 10.0, 0.0, 1.0)
			sh_scale = Vector2(0.90 - 0.15 * alt_a, 0.90 - 0.15 * alt_a)
			sh_alpha = 0.90 - 0.20 * alt_a
	else:
		match kind:
			"virus":
				# 病毒：棘突抓地顺向滚动 + 滚过棘突时清晰颠簸微弹与接地压缩
				rot = roll_ang
				var bump: float = absf(sin(roll_ang * 2.5))
				offset = Vector2(0.0, -bump * 3.5 * slow_damp)
				var comp: float = 0.5 - bump
				scl = Vector2(1.0 + 0.10 * comp, 1.0 - 0.10 * comp)
				sh_scale = Vector2(1.0 + 0.10 * comp, 1.0 + 0.08 * comp)
				sh_alpha = 1.0 + 0.14 * comp
			"bacteria":
				# 耐药杆菌：沿行进方向蠕动伸展—收腹前涌（蚯蚓/毛毛虫式爬行）
				var ph_ba: float = dist * 0.145 + seed
				var wave_ba: float = sin(ph_ba)
				var surge_ba: float = -cos(ph_ba) * 2.5 * slow_damp
				var sway_ba: float = sin(ph_ba * 0.5) * 1.4
				offset = hdir * surge_ba + perp * sway_ba
				rot = heading + sin(ph_ba) * 0.11
				scl = Vector2(1.0 + 0.16 * wave_ba, 1.0 - 0.11 * wave_ba)
				var ax_ba: float = absf(hdir.x)
				var ay_ba: float = absf(hdir.y)
				sh_scale = Vector2(1.0 + (0.12 * ax_ba - 0.05 * ay_ba) * wave_ba, 1.0 + (0.12 * ay_ba - 0.05 * ax_ba) * wave_ba)
				sh_off = offset * 0.55
				wake = 0.52
			"spore":
				# 毒性孢子：轻快弹性小跳步（落地蓄力压扁 → 蹬起拉长腾空 + 影随高度缩胀）
				var hop_u: float = fposmod(dist * 0.028 + seed * 0.15915, 1.0)
				if hop_u < 0.22:
					var coil: float = sin((hop_u / 0.22) * PI)
					offset = Vector2(0.0, coil * 1.1)
					rot = clampf(dir.x, -1.0, 1.0) * (0.08 * coil)
					scl = Vector2(1.0 + 0.18 * coil, 1.0 - 0.16 * coil)
					sh_scale = Vector2(1.0 + 0.14 * coil, 1.0 + 0.12 * coil)
					sh_alpha = 1.0 + 0.20 * coil
				else:
					var u_air: float = (hop_u - 0.22) / 0.78
					var arc: float = sin(u_air * PI)
					offset = Vector2(0.0, -arc * 7.0 * slow_damp)
					rot = clampf(dir.x, -1.0, 1.0) * (0.22 * cos(u_air * PI))
					scl = Vector2(1.0 - 0.11 * arc, 1.0 + 0.13 * arc)
					sh_scale = Vector2(1.0 - 0.30 * arc, 1.0 - 0.30 * arc)
					sh_alpha = 1.0 - 0.36 * arc
			"sprinter":
				# 鞭毛菌：平滑摆头 S 形蛇游 + 甩尾脉冲加速推进
				var sp_on: bool = sprint_t > 0.0
				var ph_sp: float = dist * (0.175 if sp_on else 0.15) + seed
				var yaw_sp: float = sin(ph_sp) * (0.19 if sp_on else 0.13)
				var kick_sp: float = sin(ph_sp * 2.0)
				offset = hdir * (kick_sp * (2.6 if sp_on else 1.7) * slow_damp) + perp * (sin(ph_sp - 0.7) * (2.6 if sp_on else 1.9))
				rot = heading + yaw_sp
				var base_sx: float = 1.15 if sp_on else 1.04
				var base_sy: float = 0.87 if sp_on else 0.96
				scl = Vector2(base_sx + 0.09 * kick_sp, base_sy - 0.06 * kick_sp)
				sh_scale = Vector2(1.06 + 0.08 * kick_sp, 0.92)
				sh_off = offset * 0.55
				wake = 0.85 if sp_on else 0.55
			"shield":
				# 护盾菌：厚重左右摇摆重踏步（扛甲交替落脚 + 顿挫下压 + 轻踏地纹）
				var ph_sh: float = dist * 0.125 + seed
				var wad: float = sin(ph_sh)
				var lift_sh: float = absf(wad)
				var imp_sh: float = pow(1.0 - lift_sh, 2.2)
				offset = Vector2(wad * 2.2, -lift_sh * 4.5 * slow_damp + imp_sh * 1.6)
				rot = wad * 0.215
				scl = Vector2(1.0 + 0.12 * imp_sh - 0.05 * lift_sh, 1.0 - 0.11 * imp_sh + 0.06 * lift_sh)
				sh_scale = Vector2(1.0 + 0.14 * imp_sh - 0.12 * lift_sh, 1.0 + 0.12 * imp_sh - 0.10 * lift_sh)
				sh_alpha = 1.0 + 0.24 * imp_sh - 0.16 * lift_sh
				sh_off = Vector2(wad * 1.2, 0.0)
				if imp_sh > 0.22:
					stomp_ripple = clampf((1.0 - imp_sh) * 0.9, 0.0, 0.85)
			"splitter":
				# 分裂菌：沿行进方向双叶交替牵拉爬行（有丝分裂拉扯感）
				var ph_sl: float = dist * 0.132 + seed
				var tug: float = sin(ph_sl)
				offset = hdir * (-cos(ph_sl) * 2.3 * slow_damp) + perp * (sin(ph_sl * 0.5) * 1.7)
				rot = heading + tug * 0.16
				scl = Vector2(1.0 + 0.17 * tug, 1.0 - 0.11 * tug)
				var ax_sl: float = absf(hdir.x)
				var ay_sl: float = absf(hdir.y)
				sh_scale = Vector2(1.0 + (0.13 * ax_sl - 0.05 * ay_sl) * tug, 1.0 + (0.13 * ay_sl - 0.05 * ax_sl) * tug)
				sh_off = offset * 0.55
				wake = 0.45
			_:
				var ph_df: float = dist * 0.12 + seed
				offset = Vector2(0.0, -absf(sin(ph_df)) * 2.4)
				rot = sin(ph_df) * 0.08
	return {
		"offset": offset,
		"rot": rot,
		"scale": scl,
		"sh_scale": sh_scale,
		"sh_alpha": sh_alpha,
		"sh_off": sh_off,
		"stomp_ripple": stomp_ripple,
		"wake": wake,
		"hdir": hdir,
		"dist": dist,
	}


static func hp_color(ratio: float) -> Color:
	var good: Color = PALETTE.good
	var gold: Color = Color(1.0, 0.82, 0.35)
	var danger: Color = PALETTE.danger
	if ratio > 0.5:
		return gold.lerp(good, (ratio - 0.5) * 2.0)
	return danger.lerp(gold, clampf(ratio * 2.0, 0.0, 1.0))


func draw_bars(pos: Vector2, radius: float, hp_ratio: float, shield_ratio: float, show_shield: bool, is_boss: bool, alpha: float) -> void:
	var w: float = radius * (3.4 if is_boss else 2.4)
	var h: float = 6.0 if is_boss else 3.6
	var x: float = pos.x - w * 0.5
	var y: float = pos.y - radius - (24.0 if is_boss else 10.0)
	# 血条深色底框加深，混战中一眼可见残血状态
	r.draw_rect(Rect2(x - 1.4, y - 1.4, w + 2.8, h + 2.8), Color(0.0, 0.015, 0.03, 0.92 * alpha))
	r.draw_rect(Rect2(x - 0.6, y - 0.6, w + 1.2, h + 1.2), Color(0.0, 0.02, 0.04, 0.86 * alpha))
	var c: Color = hp_color(hp_ratio)
	r.draw_rect(Rect2(x, y, maxf(1.0, w * hp_ratio), h), _with_a(c, alpha))
	if is_boss:
		r.draw_rect(Rect2(x, y, maxf(1.0, w * hp_ratio), h * 0.4), Color(1.0, 1.0, 1.0, 0.22 * alpha))
	if show_shield and shield_ratio > 0.001:
		var sy: float = y - (5.2 if is_boss else 3.8)
		var sh: float = 3.0 if is_boss else 2.2
		r.draw_rect(Rect2(x - 1.2, sy - 1.2, w + 2.4, sh + 2.4), Color(0.0, 0.02, 0.05, 0.90 * alpha))
		r.draw_rect(Rect2(x, sy, maxf(1.0, w * shield_ratio), sh), Color(0.42, 0.88, 1.0, alpha))


func draw_enemies() -> void:
	var enemies = r.game.enemies
	if not (enemies is Array):
		return
	var datas: Array = []
	var groups: Dictionary = {}
	var group_keys: Array = []
	for e in enemies:
		if not (e is Dictionary):
			continue
		var d: Dictionary = enemy_stage_data(e)
		datas.append(d)
		var k: String = str(d["kind"])
		var vk: String = str(d.get("boss_variant", "")) if bool(d.get("is_boss", false)) else ""
		var gkey: String = ("boss:" + vk) if (k == "boss" and vk != "") else k
		if not groups.has(gkey):
			groups[gkey] = []
			group_keys.append(gkey)
		var gl: Array = groups[gkey]
		gl.append(d)
	b.begin()
	for d in datas:
		draw_enemy_shadow_glow(d)
	b.flush(r)
	for gkey in group_keys:
		var ia: Array = groups[gkey]
		var gstr: String = str(gkey)
		var etex: Texture2D = null
		var has_dedicated_boss: bool = false
		if gstr.begins_with("boss:"):
			var bvkey: String = gstr.substr(5)
			etex = r._boss_variant_sheet_tex(bvkey)
			has_dedicated_boss = r._has_boss_variant_tex(bvkey)
		else:
			etex = r._enemy_sheet_tex(gstr)
		if etex != null:
			var fn: int = Data.UI_THEME.sheet_frame_count(etex)
			var fw: float = float(etex.get_width()) / float(maxi(fn, 1))
			var fh: float = float(etex.get_height())
			for d in ia:
				draw_enemy_sprite_tex(d, etex, fn, fw, fh, has_dedicated_boss)
		else:
			for d in ia:
				draw_enemy_sprite(d)
	b.begin()
	for d in datas:
		draw_enemy_top(d)
		draw_enemy_batch_extras(d)
	b.flush(r)
	for d in datas:
		draw_enemy_bars(d)
	for d in datas:
		draw_enemy_name(d)


func draw_one_enemy(e: Dictionary) -> void:
	var d: Dictionary = enemy_stage_data(e)
	b.begin()
	draw_enemy_shadow_glow(d)
	b.flush(r)
	draw_enemy_sprite(d)
	b.begin()
	draw_enemy_top(d)
	draw_enemy_batch_extras(d)
	b.flush(r)
	draw_enemy_bars(d)
	draw_enemy_name(d)


func draw_enemy_batch_extras(d: Dictionary) -> void:
	var mkey: String = d["mkey"]
	var is_boss: bool = d["is_boss"]
	var ar: float = float(d["radius"]) * float(d["appear"])
	if mkey != "" and Data.MUTATIONS.has(mkey):
		batch_mutation_mark(d["draw_pos"], ar, mkey, float(d["t"]), float(d["alpha"]), is_boss)
	if bool(d["frenzy_on"]):
		batch_frenzy_fx(d["draw_pos"], ar, float(d["t"]), float(d["alpha"]), d["dir"], is_boss)


func enemy_stage_data(e: Dictionary) -> Dictionary:
	var kind: String = str(e.get("kind", "virus"))
	var def: Dictionary = Data.ENEMIES.get(kind, {})
	if def.is_empty():
		def = Data.ENEMIES["virus"]
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	var radius: float = float(e.get("radius", def.get("radius", 12.0)))
	var hp: float = float(e.get("hp", 1.0))
	var max_hp: float = maxf(float(e.get("max_hp", 1.0)), 0.001)
	var age: float = float(e.get("age", 1.0))
	var flash: float = float(e.get("flash", 0.0))
	var slow: float = float(e.get("slow_timer", 0.0))
	var eid: int = int(e.get("id", 0))
	var t: float = r._time + float(eid) * 0.731
	var dir: Vector2 = enemy_dir(e, pos)
	var shield: float = float(e.get("shield", 0.0))
	var shield_max: float = float(e.get("shield_max", 0.0))
	var shield_ratio: float = clampf(shield / maxf(shield_max, 0.001), 0.0, 1.0) if shield_max > 0.0 else 0.0
	var sprint_t: float = float(e.get("sprint_timer", 0.0))
	var vuln_t: float = float(e.get("vulnerable_timer", 0.0))
	var poison_t: float = float(e.get("poison_timer", 0.0))
	var enraged: bool = bool(e.get("enraged", false))
	var burn_t: float = float(e.get("burn_timer", 0.0))
	var flying: bool = bool(def.get("flying", false))
	var appear: float = 1.0
	var alpha: float = 1.0
	if age < 0.35:
		var k: float = clampf(age / 0.35, 0.0, 1.0)
		appear = 0.35 + 0.65 * (1.0 - pow(1.0 - k, 3.0))
		alpha = k
	var col = def.get("color", Color(1.0, 0.4, 0.45))
	if not (col is Color):
		col = Color(1.0, 0.4, 0.45)
	var accent = def.get("accent", Color(1.0, 0.85, 0.85))
	if not (accent is Color):
		accent = Color(1.0, 0.85, 0.85)
	var is_boss: bool = bool(def.get("is_boss", false))
	var vkey: String = ""
	var vname: String = "超级细菌"
	var vtint := Color.WHITE
	if is_boss:
		vkey = str(e.get("boss_variant", ""))
		var vdef: Dictionary = Data.boss_variant_def(vkey) if vkey != "" else {}
		if not vdef.is_empty():
			var vc = vdef.get("color", col)
			if vc is Color:
				col = vc
			var va = vdef.get("accent", accent)
			if va is Color:
				accent = va
			vname = str(vdef.get("name", "超级细菌"))
			var vt = vdef.get("tint", Color.WHITE)
			if vt is Color:
				vtint = vt
		else:
			vkey = ""
	var fa: float = clampf(flash / 0.10, 0.0, 1.0)
	if fa > 0.0:
		col = col.lerp(Color(1.0, 1.0, 1.0), 0.45 * fa)
		accent = accent.lerp(Color(1.0, 1.0, 1.0), 0.45 * fa)
	if sprint_t > 0.0:
		col = col.lerp(Color(1.0, 1.0, 0.85), 0.25)
		accent = accent.lerp(Color(1.0, 1.0, 1.0), 0.30)
	var loco_st = r._enemy_loco.get(eid, null)
	var heading: float = float(loco_st["heading"]) if (loco_st is Dictionary) else (dir.angle() if dir.length_squared() > 0.01 else 0.0)
	var dist_traveled: float = float(loco_st["dist"]) if (loco_st is Dictionary) else maxf(float(e.get("progress", 0.0)), 0.0)
	var roll_ang: float = float(loco_st["roll"]) if (loco_st is Dictionary) else fposmod(dist_traveled / maxf(radius * 1.08, 8.0) + float(eid) * 1.37, TAU)
	var loco: Dictionary = _compute_loco(kind, vkey, flying, radius, dir, heading, dist_traveled, roll_ang, t, eid, sprint_t, slow)
	var draw_pos: Vector2 = pos + loco["offset"]
	return {
		"e": e, "kind": kind, "def": def, "pos": pos, "radius": radius, "hp": hp, "max_hp": max_hp,
		"slow": slow, "t": t, "dir": dir, "shield_ratio": shield_ratio, "shield_max": shield_max, "sprint_t": sprint_t,
		"vuln_t": vuln_t, "poison_t": poison_t, "enraged": enraged, "burn_t": burn_t,
		"flying": flying, "appear": appear, "alpha": alpha, "col": col, "accent": accent,
		"is_boss": is_boss, "fa": fa, "draw_pos": draw_pos,
		"boss_variant": vkey, "boss_name": vname, "boss_tint": vtint,
		"mkey": str(e.get("mutation", "")), "frenzy_on": bool(e.get("frenzy", false)),
		"loco": loco,
	}


func draw_enemy_shadow_glow(d: Dictionary) -> void:
	var pos: Vector2 = d["pos"]
	var radius: float = d["radius"]
	var alpha: float = d["alpha"]
	var col: Color = d["col"]
	var accent: Color = d["accent"]
	var draw_pos: Vector2 = d["draw_pos"]
	var flying: bool = d["flying"]
	var is_boss: bool = d["is_boss"]
	var appear: float = d["appear"]
	var loco: Dictionary = d["loco"]
	var sh_scl: Vector2 = loco["sh_scale"]
	var sh_a: float = float(loco["sh_alpha"])
	var sh_off: Vector2 = loco["sh_off"]
	var foot_pos: Vector2 = pos + Vector2(0.0, radius * (0.95 if flying else 0.90) + (14.0 if flying else 0.0)) + sh_off
	# 1. 重型 Boss / 护盾菌踏地微纹（合批 0 额外 DC）
	var srp: float = float(loco["stomp_ripple"])
	if srp >= 0.0 and srp < 1.0 and appear > 0.5:
		var rrad: float = radius * ((0.76 + 1.08 * srp) if is_boss else (0.72 + 0.65 * srp)) * appear
		var rcol: Color = accent.lerp(col, 0.38)
		var r_amp: float = 0.58 if is_boss else 0.34
		b.ring(foot_pos, rrad, Color(rcol.r, rcol.g, rcol.b, (1.0 - srp) * (1.0 - srp) * r_amp * alpha), false)
		if is_boss and srp > 0.14:
			var srp2: float = clampf((srp - 0.14) / 0.86, 0.0, 1.0)
			b.ring(foot_pos, radius * (0.62 + 0.78 * srp2) * appear, Color(accent.r, accent.g, accent.b, (1.0 - srp2) * 0.32 * alpha), false)
	# 2. 爬行 / 游动类生物尾后流体微滴尾迹（合批 0 额外 DC）
	var wake: float = float(loco["wake"])
	if wake > 0.01 and appear > 0.5:
		var hdir: Vector2 = loco["hdir"]
		var back: Vector2 = -hdir
		var dist_w: float = float(loco["dist"])
		var n_dots: int = 3 if is_boss else 2
		for wi in range(n_dots):
			var wu: float = fposmod(dist_w * 0.045 + float(wi) / float(n_dots), 1.0)
			var wp: Vector2 = pos + Vector2(0.0, radius * 0.32) + back * (radius * (0.65 + 1.08 * wu))
			var wr: float = radius * (0.21 - 0.11 * wu)
			b.disc(wp, wr, Color(col.r, col.g, col.b, (1.0 - wu) * 0.30 * wake * alpha))
			b.disc(wp, wr * 0.48, Color(accent.r, accent.g, accent.b, (1.0 - wu) * 0.24 * wake * alpha))
	# 3. 随步态 / 跳高 / 踏地动态缩胀的接触影
	if flying:
		var sr: float = radius * 0.88 * appear
		b.ellipse(foot_pos, sr * sh_scl.x, sr * 0.36 * sh_scl.y, Color(0.0, 0.01, 0.02, clampf(0.28 * sh_a, 0.05, 0.48) * alpha))
	else:
		var sr2: float = radius * 1.04 * appear
		b.ellipse(foot_pos, sr2 * sh_scl.x, sr2 * 0.40 * sh_scl.y, Color(0.0, 0.01, 0.02, clampf(0.38 * sh_a, 0.08, 0.58) * alpha))
	var g_rad: float = radius * appear
	if g_rad > 1.0:
		# 深色高对比背衬柔影贴近地面参考中心（仅随本体抬升 30%），让重踏/跳步的离地与落脚反差更强
		var back_pos: Vector2 = pos.lerp(draw_pos, 0.30 if (is_boss and not flying) else 0.72)
		b.disc(back_pos, g_rad * (1.34 if is_boss else 1.28) + 2.0, Color(0.015, 0.022, 0.055, 0.52 * alpha))
		b.disc(draw_pos, g_rad * (1.34 if is_boss else 1.44), Color(col.r, col.g, col.b, (0.12 if is_boss else 0.085) * alpha))
		b.disc(draw_pos, g_rad * 1.10, Color(accent.r, accent.g, accent.b, 0.065 * alpha))


func draw_enemy_sprite_tex(d: Dictionary, etex: Texture2D, fn: int, fw: float, fh: float, dedicated_boss_tex: bool = false) -> void:
	var kind: String = d["kind"]
	var radius: float = d["radius"]
	var alpha: float = d["alpha"]
	var t: float = d["t"]
	var sprint_t: float = d["sprint_t"]
	var slow: float = d["slow"]
	var is_boss: bool = d["is_boss"]
	var fa: float = d["fa"]
	var draw_pos: Vector2 = d["draw_pos"]
	var appear: float = d["appear"]
	var loco: Dictionary = d["loco"]
	var dist_f: float = float(loco["dist"])
	# 序列帧播放速度与真实行进距离联动：减速时步频变慢、冲刺时尾鞭加速，杜绝“滑冰脱节”
	var efidx: int
	if kind == "sprinter":
		var sp_mul: float = 0.16 if sprint_t > 0.0 else 0.11
		efidx = int(floor(t * (4.5 if sprint_t > 0.0 else 2.6) + dist_f * sp_mul))
	elif is_boss:
		efidx = int(floor(t * (2.6 if slow > 0.0 else 3.8) + dist_f * 0.085))
	elif bool(d["flying"]):
		efidx = int(floor(t * (5.0 if slow > 0.0 else 7.5) + dist_f * 0.04))
	else:
		efidx = int(floor(t * (2.0 if slow > 0.0 else 3.0) + dist_f * 0.105))
	var esize: float = V8_BOSS_SPRITE_SIZE if is_boss else radius * V8_ENEMY_SIZE_MULT
	var eh: float = esize * 0.5
	var erot: float = float(loco["rot"])
	var lscl: Vector2 = loco["scale"]
	var fscl := Vector2(appear * lscl.x, appear * lscl.y)
	var ecol_mod := Color(1.0, 1.0, 1.0, alpha)
	if fa > 0.0:
		var ob: float = 1.0 + 1.3 * fa
		ecol_mod = Color(ob, ob, ob, alpha)
	if is_boss and not dedicated_boss_tex:
		var bt: Color = d.get("boss_tint", Color.WHITE)
		ecol_mod = Color(ecol_mod.r * bt.r, ecol_mod.g * bt.g, ecol_mod.b * bt.b, ecol_mod.a)
	var dest2 := Rect2(-eh, -eh, esize, esize)
	r._set_local(draw_pos, erot, fscl)
	if fn <= 1:
		r.draw_texture_rect(etex, dest2, false, ecol_mod)
	else:
		r.draw_texture_rect_region(etex, dest2, Rect2(fw * float(posmod(efidx, fn)), 0.0, fw, fh), ecol_mod)
	r._reset_local()


func draw_enemy_sprite(d: Dictionary) -> void:
	var kind: String = d["kind"]
	var radius: float = d["radius"]
	var alpha: float = d["alpha"]
	var t: float = d["t"]
	var dir: Vector2 = d["dir"]
	var sprint_t: float = d["sprint_t"]
	var col: Color = d["col"]
	var accent: Color = d["accent"]
	var draw_pos: Vector2 = d["draw_pos"]
	var appear: float = d["appear"]
	var shield_ratio: float = d["shield_ratio"]
	var enraged: bool = d["enraged"]
	var rot: float = dir.angle() if (kind == "bacteria" or kind == "sprinter" or kind == "splitter" or kind == "phage") else 0.0
	var vk: String = str(d.get("boss_variant", "")) if bool(d.get("is_boss", false)) else ""
	var has_dedicated: bool = (kind == "boss" and vk != "" and r._has_boss_variant_tex(vk))
	var etex: Texture2D = r._boss_variant_sheet_tex(vk) if (kind == "boss" and vk != "") else r._enemy_sheet_tex(kind)
	if etex != null:
		var fn: int = Data.UI_THEME.sheet_frame_count(etex)
		draw_enemy_sprite_tex(d, etex, fn, float(etex.get_width()) / float(maxi(fn, 1)), float(etex.get_height()), has_dedicated)
	else:
		var loco_fb: Dictionary = d["loco"]
		var ls_fb: Vector2 = loco_fb["scale"]
		var rot_fb: float = float(loco_fb["rot"]) if (kind != "virus") else rot
		r._set_local(draw_pos, rot_fb, Vector2(appear * ls_fb.x, appear * ls_fb.y))
		UnitFallback.draw_enemy_body(r, kind, radius, col, accent, t, alpha, dir, sprint_t, shield_ratio, enraged)
		r._reset_local()


func draw_enemy_top(d: Dictionary) -> void:
	var radius: float = d["radius"]
	var alpha: float = d["alpha"]
	var t: float = d["t"]
	var accent: Color = d["accent"]
	var is_boss: bool = d["is_boss"]
	var fa: float = d["fa"]
	var draw_pos: Vector2 = d["draw_pos"]
	var appear: float = d["appear"]
	var slow: float = d["slow"]
	var vuln_t: float = d["vuln_t"]
	var poison_t: float = d["poison_t"]
	var burn_t: float = d["burn_t"]
	var ar: float = radius * appear
	if fa > 0.0:
		b.disc(draw_pos, ar * 0.95, Color(1.0, 1.0, 1.0, 0.35 * fa * alpha))
		b.ring(draw_pos, ar + 2.5 + 3.0 * fa, Color(1.0, 1.0, 1.0, 0.50 * fa * alpha), false)
	if slow > 0.0:
		var sa: float = clampf(slow / 0.25, 0.0, 1.0)
		var sr: float = ar + 5.0 + 1.4 * sin(t * 6.0)
		b.ring(draw_pos, sr, Color(0.55, 0.90, 1.0, 0.68 * sa), false)
		for k2 in range(3):
			var fang: float = t * 1.6 + float(k2) * TAU / 3.0
			var fp: Vector2 = draw_pos + Vector2(cos(fang), sin(fang)) * sr
			b.disc(fp, 2.2, Color(0.86, 0.97, 1.0, 0.80 * sa))
	if vuln_t > 0.0:
		var va: float = clampf(vuln_t / 0.3, 0.0, 1.0)
		var vp: float = 0.65 + 0.35 * sin(t * 7.0)
		var vcol := Color(1.0, 0.62, 0.86)
		b.arc_tile(draw_pos, ar + 6.5, -t * 1.6 + 0.36, ATLAS_UV_ARC_TRI, Color(vcol.r, vcol.g, vcol.b, 0.85 * va))
		for i in range(3):
			var ma: float = t * 1.6 + float(i) * TAU / 3.0 + 0.5
			b.disc(draw_pos + Vector2(cos(ma), sin(ma)) * (ar + 6.5), 1.9, Color(1.0, 0.88, 0.95, 0.9 * va * vp))
	if poison_t > 0.0:
		var pa: float = clampf(poison_t / 0.3, 0.0, 1.0)
		var pcol := Color(0.62, 0.95, 0.35)
		b.ring(draw_pos, ar + 4.0, Color(pcol.r, pcol.g, pcol.b, 0.28 * pa), false)
		for i in range(2):
			var ba: float = t * 2.2 + float(i) * PI
			var bp: Vector2 = draw_pos + Vector2(cos(ba), sin(ba)) * (ar + 5.0) + Vector2(0.0, -2.5 * sin(t * 3.0 + float(i)))
			b.disc(bp, 2.4, Color(pcol.r, pcol.g, pcol.b, 0.80 * pa))
			b.disc(bp + Vector2(-0.7, -0.7), 0.9, Color(1.0, 1.0, 0.82, 0.85 * pa))
	if burn_t > 0.0:
		var bna: float = clampf(burn_t / 0.3, 0.0, 1.0)
		b.disc(draw_pos, ar * 0.98, Color(1.0, 0.34, 0.12, 0.18 * bna))
		for i in range(2):
			var fxi: float = (float(i) - 0.5) * ar * 0.95 + sin(t * 9.0 + float(i) * 2.4) * 2.0
			var fyi: float = -ar * (0.62 + 0.18 * float(i)) - 2.0 * sin(t * 11.0 + float(i) * 1.7)
			var bpt: Vector2 = draw_pos + Vector2(fxi, fyi + ar * 0.34)
			var tpt: Vector2 = draw_pos + Vector2(fxi + sin(t * 12.0 + float(i) * 2.3) * 2.4, fyi - ar * 0.64)
			b.line(bpt, tpt, 4.4, Color(1.0, 0.46, 0.15, 0.80 * bna))
			b.disc(bpt.lerp(tpt, 0.55), 2.4, Color(1.0, 0.86, 0.38, 0.94 * bna))
			b.disc(tpt, 1.7, Color(1.0, 0.90, 0.52, 0.88 * bna))
	var bvar: String = str(d.get("boss_variant", ""))
	if is_boss and bvar != "":
		var bcol_b: Color = d["col"]
		var bacc_b: Color = d["accent"]
		if r._has_boss_variant_tex(bvar):
			# 4 档 Boss 已拥有独立 3D 雕塑形态：仅点缀 4 颗极克制的游离生物微光尘，绝不画粗硬光环/假翅遮挡本体
			var bpulse: float = 0.5 + 0.5 * sin(t * 2.8)
			for q in range(4):
				var ma_b: float = t * (0.95 if (q % 2 == 0) else -0.75) + float(q) * TAU / 4.0
				var mr_b: float = ar * (1.42 + 0.08 * bpulse) + 2.2 * sin(t * 3.6 + float(q) * 1.4)
				var mp_b: Vector2 = draw_pos + Vector2(cos(ma_b), sin(ma_b)) * mr_b
				b.disc(mp_b, 3.6, Color(bcol_b.r, bcol_b.g, bcol_b.b, 0.22 * alpha))
				b.disc(mp_b, 1.6, Color(bacc_b.r, bacc_b.g, bacc_b.b, 0.72 * alpha))
		else:
			match bvar:
				"aegis":
					b.arc_tile(draw_pos, ar * 1.36, t * 0.85, ATLAS_UV_ARC_DUAL, Color(0.56, 0.92, 1.0, 0.62 * alpha))
					b.arc_tile(draw_pos, ar * 1.46, -t * 0.65 + PI * 0.5, ATLAS_UV_ARC_DUAL, Color(0.34, 0.74, 1.0, 0.46 * alpha))
					var n0: float = t * 1.1
					for q in range(2):
						var na: float = n0 + float(q) * PI
						var np: Vector2 = draw_pos + Vector2(cos(na), sin(na)) * (ar * 1.36)
						b.disc(np, 6.8, Color(0.56, 0.92, 1.0, 0.26 * alpha))
						b.disc(np, 4.0, Color(0.72, 0.97, 1.0, 0.85 * alpha))
						b.diamond(np, Vector2(cos(na + PI * 0.5), sin(na + PI * 0.5)), 5.2, 2.2, Color(0.90, 0.99, 1.0, 0.85 * alpha))
				"brood":
					var bpulse2: float = 0.5 + 0.5 * sin(t * 3.4)
					for q in range(4):
						var sa_b: float = t * 1.25 + float(q) * TAU / 4.0
						var sr_b: float = ar * (1.28 + 0.10 * bpulse2) + 2.0 * sin(t * 4.2 + float(q) * 1.3)
						var sp_b: Vector2 = draw_pos + Vector2(cos(sa_b), sin(sa_b)) * sr_b
						var srad: float = 4.6 + 1.2 * bpulse2
						b.disc(sp_b, srad * 1.7, Color(bcol_b.r, bcol_b.g, bcol_b.b, 0.26 * alpha))
						b.disc(sp_b, srad, Color(bacc_b.r, bacc_b.g, bacc_b.b, 0.88 * alpha))
						b.disc(sp_b, srad * 0.42, Color(1.0, 1.0, 0.88, 0.90 * alpha))
				"sky_lord":
					var flap: float = sin(t * 4.2) * 0.22
					for side_i in range(2):
						var sgn: float = -1.0 if side_i == 0 else 1.0
						var wbase: Vector2 = draw_pos + Vector2(sgn * ar * 0.92, -ar * 0.06)
						for j in range(3):
							var spread: float = (-0.58 + 0.46 * float(j)) + flap * (0.55 + 0.35 * float(j))
							var wdir := Vector2(sgn * cos(spread), sin(spread))
							var wlen: float = ar * (1.05 + 0.28 * float(j)) + 4.0 * sin(t * 5.0 + float(j) * 1.2)
							b.diamond(wbase + wdir * (wlen * 0.52), wdir, wlen * 0.56, 3.4, Color(0.70, 0.46, 1.0, 0.52 * alpha))
							b.diamond(wbase + wdir * (wlen * 0.48), wdir, wlen * 0.40, 1.9, Color(bacc_b.r, bacc_b.g, bacc_b.b, 0.85 * alpha))
							b.line(wbase + wdir * (wlen * 0.18), wbase + wdir * wlen, 1.6, Color(0.90, 0.82, 1.0, 0.70 * alpha))
							b.disc(wbase + wdir * wlen, 2.2, Color(0.84, 0.96, 1.0, 0.85 * alpha))
				"apex":
					b.ring(draw_pos, ar * 1.40, Color(0.96, 0.20, 0.34, 0.50 * alpha), false)
					b.arc_tile(draw_pos, ar * 1.54, t * 0.95, ATLAS_UV_ARC_DUAL, Color(1.0, 0.78, 0.28, 0.72 * alpha))
					b.arc_tile(draw_pos, ar * 1.54, -t * 1.15 + PI * 0.5, ATLAS_UV_ARC_DUAL, Color(0.98, 0.24, 0.36, 0.62 * alpha))
					var st_rot: float = t * 0.7
					for q in range(4):
						var st_a: float = st_rot + float(q) * PI * 0.5
						var st_dv := Vector2(cos(st_a), sin(st_a))
						var st_p: Vector2 = draw_pos + st_dv * (ar * 1.62)
						b.disc(st_p, 5.6, Color(1.0, 0.76, 0.26, 0.30 * alpha))
						b.diamond(st_p, st_dv, 6.8, 2.2, Color(1.0, 0.86, 0.42, 0.92 * alpha))
						b.disc(st_p, 1.9, Color(1.0, 0.98, 0.88, 0.92 * alpha))
	var mkey: String = d["mkey"]
	if mkey != "" and Data.MUTATIONS.has(mkey):
		var md = Data.MUTATIONS.get(mkey, null)
		if md is Dictionary:
			var mc = md.get("color", Color(0.8, 0.9, 1.0))
			if not (mc is Color):
				mc = Color(0.8, 0.9, 1.0)
			var pulse_m: float = 0.5 + 0.5 * sin(t * 3.2)
			var ring_r: float = ar + 2.2 if not is_boss else ar * 1.20
			var ring_a: float = (0.52 + 0.28 * pulse_m) * alpha
			b.arc_tile(draw_pos, ring_r, t * 0.9, ATLAS_UV_ARC_DUAL, Color(mc.r, mc.g, mc.b, ring_a))


func draw_enemy_bars(d: Dictionary) -> void:
	draw_bars(d["pos"], float(d["radius"]), clampf(float(d["hp"]) / float(d["max_hp"]), 0.0, 1.0), float(d["shield_ratio"]), float(d["shield_max"]) > 0.0, bool(d["is_boss"]), float(d["alpha"]))


func draw_enemy_name(d: Dictionary) -> void:
	if not bool(d["is_boss"]) or r._font == null:
		return
	var pos: Vector2 = d["pos"]
	var radius: float = d["radius"]
	var alpha: float = d["alpha"]
	var label: String = str(d.get("boss_name", "超级细菌"))
	var bvar_n: String = str(d.get("boss_variant", ""))
	var ncol := Color(1.0, 0.86, 0.52, alpha)
	if bvar_n != "":
		var acc_n: Color = d["accent"]
		ncol = acc_n.lerp(Color(1.0, 1.0, 1.0), 0.45)
		ncol.a = alpha
	var fs: int = 13
	var tw: float = r._font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var ty: float = pos.y - radius - 37.0
	r.draw_string(r._font, Vector2(pos.x - tw * 0.5 + 1.2, ty + 1.4), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.0, 0.0, 0.0, 0.75 * alpha))
	r.draw_string(r._font, Vector2(pos.x - tw * 0.5, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ncol)


func batch_mutation_mark(pos: Vector2, ar: float, key: String, _t: float, alpha: float, is_boss: bool) -> void:
	var md = Data.MUTATIONS.get(key, null)
	if not (md is Dictionary):
		return
	var mc = md.get("color", Color(0.8, 0.9, 1.0))
	if not (mc is Color):
		mc = Color(0.8, 0.9, 1.0)
	var icon: String = str(md.get("icon", "armor"))
	var off_v: Vector2
	var br: float
	if is_boss:
		off_v = Vector2(ar * 0.70, -ar * 0.72)
		br = 7.6
	else:
		var o: float = ar * 0.74 + 1.5
		off_v = Vector2(o, -o)
		br = 5.8
	var bp: Vector2 = pos + off_v
	b.disc(bp, br + 1.8, Color(0.015, 0.03, 0.055, 0.90 * alpha))
	b.ring(bp, br + 1.0, Color(mc.r, mc.g, mc.b, 0.96 * alpha), true)
	var ic: Color = Color(mc.r, mc.g, mc.b, alpha)
	var hl: Color = Color(1.0, 1.0, 1.0, 0.85 * alpha)
	match icon:
		"armor":
			var hp := PackedVector2Array()
			for i in range(6):
				var a: float = float(i) * TAU / 6.0 - PI * 0.5
				hp.append(bp + Vector2(cos(a), sin(a)) * br * 0.66)
			b.poly(hp, Color(mc.r * 0.55, mc.g * 0.55, mc.b * 0.60, alpha * 0.95))
			b.polyline(hp, 1.7, ic, true)
			b.line(bp + Vector2(0.0, -br * 0.52), bp + Vector2(0.0, br * 0.52), 1.4, hl)
		"insulated":
			var q: float = br * 0.56
			var sq := PackedVector2Array([
				bp + Vector2(-q, -q), bp + Vector2(q, -q), bp + Vector2(q, q), bp + Vector2(-q, q),
			])
			b.polyline(sq, 1.7, ic, true)
			var prevp: Vector2 = bp + Vector2(-q * 0.82, 0.0)
			for i in range(1, 5):
				var f: float = float(i) / 4.0
				var curp: Vector2 = bp + Vector2(-q * 0.82 + f * q * 1.64, sin(f * TAU) * br * 0.20)
				b.line(prevp, curp, 1.6, ic)
				prevp = curp
		"swift":
			for k in range(2):
				var ox: float = -br * 0.36 + float(k) * br * 0.42
				var p0: Vector2 = bp + Vector2(ox - br * 0.20, -br * 0.46)
				var p1: Vector2 = bp + Vector2(ox + br * 0.22, 0.0)
				var p2: Vector2 = bp + Vector2(ox - br * 0.20, br * 0.46)
				b.line(p0, p1, 2.0, ic)
				b.line(p1, p2, 2.0, ic)
		"frenzy":
			var z0: Vector2 = bp + Vector2(br * 0.20, -br * 0.66)
			var z1: Vector2 = bp + Vector2(-br * 0.34, br * 0.04)
			var z2: Vector2 = bp + Vector2(br * 0.06, br * 0.04)
			var z3: Vector2 = bp + Vector2(-br * 0.20, br * 0.68)
			b.line(z0, z1, 2.0, ic)
			b.line(z1, z2, 2.0, ic)
			b.line(z2, z3, 2.0, ic)
		"regen":
			var l: float = br * 0.50
			b.line(bp + Vector2(-l, 0.0), bp + Vector2(l, 0.0), 2.3, ic)
			b.line(bp + Vector2(0.0, -l), bp + Vector2(0.0, l), 2.3, ic)
			b.disc(bp + Vector2(br * 0.42, -br * 0.42), 1.3, hl)
		"split":
			b.disc(bp + Vector2(-br * 0.34, 0.0), br * 0.34, ic)
			b.disc(bp + Vector2(br * 0.34, 0.0), br * 0.34, ic)
			b.line(bp + Vector2(0.0, -br * 0.50), bp + Vector2(0.0, br * 0.50), 1.5, Color(0.015, 0.03, 0.055, 0.9 * alpha))
		_:
			b.disc(bp, br * 0.42, ic)


func batch_frenzy_fx(pos: Vector2, ar: float, t: float, alpha: float, dir: Vector2, is_boss: bool) -> void:
	var fp: float = 0.5 + 0.5 * sin(t * 11.0)
	var red := Color(1.0, 0.24, 0.28)
	b.disc(pos, ar * 1.45 + 3.2 * fp, Color(red.r, red.g, red.b, (0.10 + 0.11 * fp) * alpha))
	var back: Vector2 = -dir if dir.length_squared() > 0.01 else Vector2.LEFT
	for k in range(2):
		var gp: Vector2 = pos + back * (ar * (0.48 + 0.34 * float(k)) + 2.5 * fp)
		b.ring(gp, ar * (0.94 - 0.16 * float(k)), Color(red.r, red.g, red.b, (0.38 - 0.15 * float(k)) * alpha), true)
	var n: int = 3 if not is_boss else 4
	for i in range(n):
		var ph: float = fposmod(t * 1.9 + float(i) * 0.37, 1.0)
		var ang: float = -PI * 0.5 + (float(i) - float(n - 1) * 0.5) * 0.62 + sin(t * 5.0 + float(i)) * 0.22
		var rr: float = ar * (0.92 + 0.35 * ph)
		var sp: Vector2 = pos + Vector2(cos(ang), sin(ang)) * rr
		b.disc(sp, (2.4 - 1.2 * ph) * (1.0 + (0.3 if is_boss else 0.0)), Color(1.0, 0.55, 0.38, (1.0 - ph * 0.7) * 0.88 * alpha))
