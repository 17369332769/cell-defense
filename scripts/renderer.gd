extends Node2D
## 细胞阵地 —— 战场渲染器总控门面（模块化分层：scripts/render/*）。
## 负责生命周期、每帧特效粒子推进、绘制层级编排与对外契约；
## 具体绘制与合批由 BatchCanvas / AssetCache / MapLayer / TowerLayer / EnemyLayer / FxEvents / FxLayer / PreviewLayer / OverlayLayer 协作完成。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE
const UITheme := preload("res://scripts/ui_theme.gd")
const AssetCacheScript := preload("res://scripts/render/asset_cache.gd")
const BatchCanvasScript := preload("res://scripts/render/batch_canvas.gd")
const EnemyLayerScript := preload("res://scripts/render/enemy_layer.gd")
const FxEventsScript := preload("res://scripts/render/fx_events.gd")
const FxLayerScript := preload("res://scripts/render/fx_layer.gd")
const MapLayerScript := preload("res://scripts/render/map_layer.gd")
const OverlayLayerScript := preload("res://scripts/render/overlay_layer.gd")
const PreviewLayerScript := preload("res://scripts/render/preview_layer.gd")
const TowerLayerScript := preload("res://scripts/render/tower_layer.gd")
const UnitFallback := preload("res://scripts/render/unit_fallback.gd")

# ── 接口契约（由 main 每帧设置）──────────────────────────
var game
var build_type: String = "neutrophil"
var selected_tower: Dictionary = {}
var mouse_pos: Vector2 = Vector2.ZERO
var hover_enabled: bool = false
var allow_paused_hover: bool = false
var touch_confirm_active: bool = false
var upgrade_preview_info: Dictionary = {}
var damage_number_mode: String = "all"  # "all" | "heavy" | "off"

# ── 共享常量 ──────────────────────────────────────────────
const VIEW_W := 1152.0
const VIEW_H := 648.0
const MAX_PARTICLES := FxEventsScript.MAX_PARTICLES
const MAX_FLOATERS := FxEventsScript.MAX_FLOATERS
const MAX_BEAMS := FxEventsScript.MAX_BEAMS
const MAX_RINGS := FxEventsScript.MAX_RINGS
const FADE_DUR := 0.28
const BOSS_AURA_IN_TIME := 0.6
const BOSS_AURA_OUT_TIME := 0.9
const BOSS_AURA_MAX_ALPHA := OverlayLayerScript.BOSS_AURA_MAX_ALPHA
const TARGET_BADGE_RADIUS := TowerLayerScript.TARGET_BADGE_RADIUS
const V8_TOWER_FPS := TowerLayerScript.V8_TOWER_FPS
const V8_ENEMY_FPS := EnemyLayerScript.V8_ENEMY_FPS
const SHAKE_HEAVY_AMP := FxEventsScript.SHAKE_HEAVY_AMP
const SHAKE_HEAVY_DUR := FxEventsScript.SHAKE_HEAVY_DUR
const SHAKE_EXECUTE_AMP := FxEventsScript.SHAKE_EXECUTE_AMP
const SHAKE_EXECUTE_DUR := FxEventsScript.SHAKE_EXECUTE_DUR
const SHAKE_LEAK_AMP := FxEventsScript.SHAKE_LEAK_AMP
const SHAKE_BOSS_SUMMON_AMP := FxEventsScript.SHAKE_BOSS_SUMMON_AMP
const SHAKE_BOSS_SPAWN_AMP := FxEventsScript.SHAKE_BOSS_SPAWN_AMP
const SHAKE_BOSS_ENRAGE_AMP := FxEventsScript.SHAKE_BOSS_ENRAGE_AMP
const SHAKE_BOSS_KILL_AMP := FxEventsScript.SHAKE_BOSS_KILL_AMP
const EXECUTE_MAGENTA := FxEventsScript.EXECUTE_MAGENTA
const EXECUTE_AMBER := FxEventsScript.EXECUTE_AMBER

# ── 子模块组合 ────────────────────────────────────────────
static var _shared_shape_atlas: ImageTexture = null
var _batch = BatchCanvasScript.new()
var _assets = AssetCacheScript.new()
var _map_layer = MapLayerScript.new()
var _preview_layer = PreviewLayerScript.new()
var _tower_layer = TowerLayerScript.new()
var _enemy_layer = EnemyLayerScript.new()
var _fx_events = FxEventsScript.new()
var _fx_layer = FxLayerScript.new()
var _overlay_layer = OverlayLayerScript.new()

# ── 运行时状态与特效容器（与测试契约保持同引用）──────────
var _time: float = 0.0
var _font: Font = null
var _initialized: bool = false
var _pill_box: StyleBoxFlat = null
var _tw_cache: Dictionary = {}

var _particles: Array = []
var _beams: Array = []
var _rings: Array = []
var _death_bursts: Array = []
var _floaters: Array = []
var _tower_mem: Dictionary = {}
var _tower_aim: Dictionary = {}
var _enemy_dirs: Dictionary = {}
var _enemy_loco: Dictionary = {}

# 屏幕震动 / 全屏提示 / Boss 演出状态
var _shake := Vector2.ZERO
var _shake_amp: float = 0.0
var _shake_dur: float = 0.0
var _shake_t: float = 0.0
var _alarm_t: float = 0.0
var _hurt_t: float = 0.0
var _pulse_t: float = 0.0
var _pulse_col: Color = Color(0.35, 0.85, 0.95)
var _won_t: float = 0.0
var _fx_seq: int = 0
var _telegraphs: Array = []
var _boss_fx_t: float = 0.0
var _boss_fx_dur: float = 0.5
var _boss_fx_kind: String = ""
var _boss_fx_pos: Vector2 = Vector2.ZERO
var _boss_fx_col: Color = Color(1.0, 0.42, 0.28)
var _warp_t: float = 0.0
var _warp_dur: float = 0.5
var _warp_pos: Vector2 = Vector2.ZERO
var _warp_col: Color = Color(1.0, 0.42, 0.28)

# 预览 / 诊断 / 氛围状态（测试与调优读口）
var _preview_stats: Dictionary = {}
var _preview_valid: bool = false
var _preview_route: Array = []
var _route_annotation_drawn: bool = false
var _preview_capsule_drawn: bool = false
var _v12_eff_calls: int = 0
var _v12_preview_calls: int = 0
var _fade_t: float = 0.0
var _fade_dur: float = FADE_DUR
var _last_map_key: String = ""
var _bg_tex_override_enabled: bool = false
var _bg_tex_override: Texture2D = null
var _bg_tex_source: String = "none"
var _target_badges_drawn: Array = []
var _boss_aura_alpha: float = 0.0
var _mvp_tower_id: int = -1
var _mvp_crown_drawn: bool = false
var _mvp_crown_pos: Vector2 = Vector2.ZERO
var _boss_aura_drawn: bool = false
var _boss_aura_draw_alpha: float = 0.0
var _add_layer: Node2D = null
var _add_mat: CanvasItemMaterial = null
var _art_force_fallback: bool = false
var _add_layer_draws: int = 0
var _preview_ghost_used_tex: bool = false
# v23：空闲态（菜单 / 结算）停转重绘签名与计数（测试/诊断）
var _idle_render_sig: String = ""
var _redraw_count: int = 0

# 兼容属性转发（指向 BatchCanvas / AssetCache）
var _shape_atlas: ImageTexture:
	get:
		return _batch.shape_atlas
var _batch_meshes: Array:
	get:
		return _batch.meshes
var _batch_mesh_cursor: int:
	get:
		return _batch.mesh_cursor
	set(v):
		_batch.mesh_cursor = v
var _batch_flush_count: int:
	get:
		return _batch.flush_count
	set(v):
		_batch.flush_count = v
var _batch_quad_count: int:
	get:
		return _batch.quad_count
	set(v):
		_batch.quad_count = v
var _bg_tex_cache: Dictionary:
	get:
		return _assets.bg_tex_cache


class AddGlowLayer extends Node2D:
	var host = null
	func _draw() -> void:
		if host != null:
			host._draw_add_layer(self)


# ══════════════════════════════════════════════════════════
# 生命周期与主循环
# ══════════════════════════════════════════════════════════

func _init() -> void:
	_map_layer.setup(self)
	_preview_layer.setup(self)
	_tower_layer.setup(self)
	_enemy_layer.setup(self)
	_fx_events.setup(self)
	_fx_layer.setup(self)
	_overlay_layer.setup(self)


func _ready() -> void:
	_ensure_init()
	_ensure_add_layer()
	set_process(true)
	queue_redraw()


func _ensure_add_layer() -> void:
	if _add_layer != null and is_instance_valid(_add_layer):
		return
	_add_mat = CanvasItemMaterial.new()
	_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var layer := AddGlowLayer.new()
	layer.host = self
	layer.name = "AddGlowLayer"
	layer.z_index = 0
	layer.material = _add_mat
	add_child(layer)
	_add_layer = layer


func _ensure_shape_atlas() -> void:
	_batch.ensure_atlas()
	_shared_shape_atlas = _batch.shape_atlas


func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_font = load("res://fonts/NotoSansSC.otf") as Font
	if _font == null:
		_font = ThemeDB.fallback_font
	_ensure_shape_atlas()
	_map_layer.init_static()
	_pill_box = StyleBoxFlat.new()
	_pill_box.bg_color = Color(0.03, 0.04, 0.07, 0.86)
	_pill_box.border_color = Color(1.0, 0.4, 0.44, 0.6)
	_pill_box.set_border_width_all(1)
	_pill_box.set_corner_radius_all(6)
	_pill_box.anti_aliasing = true


func _process(delta: float) -> void:
	_ensure_init()
	var dt: float = clampf(delta, 0.0, 0.05)
	_time += dt

	for i in range(_particles.size() - 1, -1, -1):
		var p: Dictionary = _particles[i]
		var lf: float = float(p["life"]) - dt
		if lf <= 0.0:
			_particles.remove_at(i)
			continue
		p["life"] = lf
		var v: Vector2 = p["v"]
		v.y += float(p["grav"]) * dt
		v *= maxf(0.0, 1.0 - float(p["damp"]) * dt)
		p["v"] = v
		var pp: Vector2 = p["p"]
		p["p"] = pp + v * dt

	if game != null and _particles.size() < MAX_PARTICLES:
		var en = game.enemies
		if en is Array:
			for e in en:
				if not (e is Dictionary):
					continue
				if float(e.get("sprint_timer", 0.0)) > 0.0 and randf() < dt * 22.0:
					var ep: Vector2 = e.get("pos", Vector2.ZERO)
					var eid: int = int(e.get("id", 0))
					var ed = _enemy_dirs.get(eid, Vector2.RIGHT)
					var back: Vector2 = -(ed if ed is Vector2 else Vector2.RIGHT)
					var side := Vector2(-back.y, back.x) * randf_range(-14.0, 14.0)
					var lf2: float = randf_range(0.16, 0.3)
					_particles.append({
						"p": ep + side + Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0)),
						"v": back * randf_range(50.0, 110.0) + side * 2.0,
						"life": lf2, "max": lf2,
						"size": randf_range(1.6, 2.8),
						"col": Color(1.0, 0.88, 0.45),
						"grav": 0.0, "damp": 2.2, "streak": true,
					})

	for i in range(_beams.size() - 1, -1, -1):
		var bm: Dictionary = _beams[i]
		var bt: float = float(bm["t"]) + dt
		bm["t"] = bt
		if bt >= float(bm["dur"]):
			_beams.remove_at(i)

	for i in range(_rings.size() - 1, -1, -1):
		var rg: Dictionary = _rings[i]
		var rt: float = float(rg["t"]) + dt
		rg["t"] = rt
		if rt >= float(rg["dur"]):
			_rings.remove_at(i)

	for i in range(_death_bursts.size() - 1, -1, -1):
		var db: Dictionary = _death_bursts[i]
		var dbt: float = float(db["t"]) + dt
		db["t"] = dbt
		if dbt >= float(db["dur"]):
			_death_bursts.remove_at(i)

	for i in range(_telegraphs.size() - 1, -1, -1):
		var tg: Dictionary = _telegraphs[i]
		var tt: float = float(tg["t"]) + dt
		if tt >= float(tg["dur"]):
			_telegraphs.remove_at(i)
			continue
		tg["t"] = tt

	for i in range(_floaters.size() - 1, -1, -1):
		var f: Dictionary = _floaters[i]
		var ft: float = float(f["t"]) + dt
		if ft >= float(f["dur"]):
			_floaters.remove_at(i)
			continue
		f["t"] = ft
		var fv: Vector2 = f["v"]
		fv.y += 26.0 * dt
		fv.x *= maxf(0.0, 1.0 - 1.5 * dt)
		f["v"] = fv
		var fp: Vector2 = f["pos"]
		f["pos"] = fp + fv * dt

	if not _tower_mem.is_empty():
		for key in _tower_mem.keys():
			var m: Dictionary = _tower_mem[key]
			var up: float = float(m.get("up", 0.0)) - dt
			if up <= 0.0:
				_tower_mem.erase(key)
			else:
				m["up"] = up

	var state_now: String = str(game.get("state")) if game != null else ""
	if state_now == "fighting" or state_now == "ready" or _has_active_render_anim():
		_tower_layer.update_turret_aim(dt)
		_enemy_layer.update_enemy_loco(dt)

	if _enemy_dirs.size() > 400:
		_enemy_dirs.clear()

	_shake_t += dt
	if _alarm_t > 0.0:
		_alarm_t = maxf(0.0, _alarm_t - dt)
	if _hurt_t > 0.0:
		_hurt_t = maxf(0.0, _hurt_t - dt)
	if _pulse_t > 0.0:
		_pulse_t = maxf(0.0, _pulse_t - dt)
	if _won_t > 0.0:
		_won_t = maxf(0.0, _won_t - dt)
	if _boss_fx_t > 0.0:
		_boss_fx_t = maxf(0.0, _boss_fx_t - dt)
	if _warp_t > 0.0:
		_warp_t = maxf(0.0, _warp_t - dt)
	if _fade_t > 0.0:
		_fade_t = maxf(0.0, _fade_t - dt)
	if _is_boss_alive():
		_boss_aura_alpha = minf(1.0, _boss_aura_alpha + dt / BOSS_AURA_IN_TIME)
	else:
		_boss_aura_alpha = maxf(0.0, _boss_aura_alpha - dt / BOSS_AURA_OUT_TIME)
	# v23：菜单 / 结算不动屏空闲时停掉逐帧空转重绘（仅状态、选图、覆盖配置或残留动画变化时重绘）
	if _render_should_redraw():
		_redraw_count += 1
		queue_redraw()
		if _add_layer != null and is_instance_valid(_add_layer):
			_add_layer.queue_redraw()


## v23：空闲态仍有残留动画（淡入/震屏/粒子/光束/波纹/飘字/预警/Boss 氛围等）时保持逐帧刷新，
## 画面彻底静止后只在校验签名变化时重绘一次。
func _render_should_redraw() -> bool:
	if game == null:
		if _idle_render_sig != "null":
			_idle_render_sig = "null"
			return true
		return false
	var state: String = str(game.get("state"))
	if state == "fighting" or state == "ready":
		_idle_render_sig = ""
		return true
	if _has_active_render_anim():
		_idle_render_sig = ""
		return true
	var sig: String = _render_idle_sig(state)
	if sig != _idle_render_sig:
		_idle_render_sig = sig
		return true
	return false


func _has_active_render_anim() -> bool:
	if _fade_t > 0.0 or _boss_aura_alpha > 0.0:
		return true
	if _shake_dur > 0.0 and _shake_t < _shake_dur:
		return true
	if _alarm_t > 0.0 or _hurt_t > 0.0 or _pulse_t > 0.0 or _won_t > 0.0 or _boss_fx_t > 0.0 or _warp_t > 0.0:
		return true
	if not _particles.is_empty() or not _beams.is_empty() or not _rings.is_empty():
		return true
	if not _death_bursts.is_empty() or not _floaters.is_empty() or not _telegraphs.is_empty():
		return true
	if not _tower_mem.is_empty():
		return true
	return false


func _render_idle_sig(state: String) -> String:
	var map: Dictionary = _get_map()
	var style: String = str(map.get("bg_style", "petri"))
	var art_key: String = _map_art_key(map, style)
	var map_i: int = int(game.get("map_index")) if game != null else -1
	var ov_id: int = 0
	if _bg_tex_override_enabled and _bg_tex_override != null:
		ov_id = _bg_tex_override.get_instance_id()
	return "%s|%s|%d|%s|%d|%s" % [state, art_key, map_i, str(_bg_tex_override_enabled), ov_id, str(_art_force_fallback)]


func _draw() -> void:
	if game == null:
		return
	_ensure_init()
	_target_badges_drawn.clear()
	_batch.reset_frame()
	_update_shake()
	var state: String = str(game.state)
	_v12_preview_calls = 0
	_preview_layer.frame_ready = false
	_preview_layer.prepare_frame(state)
	var map: Dictionary = _get_map()
	var style: String = str(map.get("bg_style", "petri"))
	var theme: Dictionary = _map_layer.themes.get(style, _map_layer.themes["petri"])
	var accent: Color = _map_accent(map)

	var map_key: String = _map_art_key(map, style)
	if _last_map_key == "":
		_last_map_key = map_key
		_fade_t = maxf(_fade_t, _fade_dur)
	elif map_key != _last_map_key:
		_last_map_key = map_key
		_fade_t = maxf(_fade_t, _fade_dur)

	# ① 背景层（不随震动）
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_map_layer.draw_background(theme, accent, map, map_key)

	# ② 世界层（统一偏移震动）
	draw_set_transform(_shake, 0.0, Vector2.ONE)
	_map_layer.draw_grid(accent)
	_map_layer.draw_blocked(map, str(theme.get("rock", "agar")), accent)
	_map_layer.draw_route(accent)
	_map_layer.draw_zones()
	_map_layer.draw_telegraphs()
	_map_layer.draw_entry(map)
	_map_layer.draw_organ(map)
	_tower_layer.draw_towers(state)
	_enemy_layer.draw_enemies()
	_fx_layer.draw_rings()
	_fx_layer.draw_beams()
	_fx_layer.draw_particles()
	_fx_layer.draw_floaters()

	# ③ 屏幕层（不随震动）
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_preview_layer.draw_preview(state)
	_overlay_layer.draw_overlays(state)
	if _add_layer != null and is_instance_valid(_add_layer):
		_add_layer.modulate = Color(1.0, 1.0, 1.0, 1.0 - _fade_alpha())


func _update_shake() -> void:
	_shake = Vector2.ZERO
	if _shake_dur > 0.0 and _shake_t < _shake_dur:
		var k: float = 1.0 - _shake_t / _shake_dur
		var amp: float = _shake_amp * k * k
		_shake = Vector2(
			sin(_time * 137.0) * 0.7 + sin(_time * 211.0) * 0.3,
			cos(_time * 163.0) * 0.7 + cos(_time * 97.0) * 0.3
		) * amp


func _set_local(pos: Vector2, rot: float, scl: Vector2) -> void:
	draw_set_transform(pos + _shake, rot, scl)


func _reset_local() -> void:
	draw_set_transform(_shake, 0.0, Vector2.ONE)


func _reset_fx() -> void:
	_particles.clear()
	_beams.clear()
	_rings.clear()
	_death_bursts.clear()
	_floaters.clear()
	_tower_mem.clear()
	_tower_aim.clear()
	_enemy_dirs.clear()
	_enemy_loco.clear()
	_shake = Vector2.ZERO
	_shake_amp = 0.0
	_shake_dur = 0.0
	_shake_t = 0.0
	_alarm_t = 0.0
	_hurt_t = 0.0
	_pulse_t = 0.0
	_won_t = 0.0
	_fx_seq = 0
	_telegraphs.clear()
	_boss_fx_t = 0.0
	_boss_fx_kind = ""
	_warp_t = 0.0
	_preview_stats = {}
	_preview_valid = false
	_preview_route.clear()
	_preview_layer.reset_cache()
	_map_layer.reset_cache()
	_target_badges_drawn.clear()
	_boss_aura_alpha = 0.0
	_mvp_tower_id = -1
	_mvp_crown_drawn = false
	_boss_aura_drawn = false
	_boss_aura_draw_alpha = 0.0
	_fade_t = _fade_dur


# ══════════════════════════════════════════════════════════
# 事件与子模块门面转发（保持对外与测试契约零破坏）
# ══════════════════════════════════════════════════════════

func on_event(kind: String, data: Dictionary) -> void:
	_ensure_init()
	_fx_events.on_event(kind, data)


func _as_num_float(v, fallback: float = 0.0) -> float:
	if v is float or v is int:
		return float(v)
	return fallback


func _as_num_int(v, fallback: int = 0) -> int:
	if v is int or v is float:
		return int(v)
	return fallback


func _is_boss_alive() -> bool:
	if game == null:
		return false
	var st = game.get("state")
	if str(st) != "fighting":
		return false
	if game.has_method("has_boss_alive"):
		return bool(game.has_boss_alive())
	var en = game.get("enemies")
	if not (en is Array):
		return false
	for e in en:
		if not (e is Dictionary):
			continue
		if str(e.get("kind", "")) == "boss" and _as_num_float(e.get("hp", 0.0)) > 0.0:
			return true
	return false


func _tower_sheet_tex(type_key: String) -> Texture2D:
	return _assets.tower_sheet_tex(type_key, _art_force_fallback)


func _tower_evo_tex(type_key: String, branch_key: String, level: int) -> Texture2D:
	return _assets.tower_evo_tex(type_key, branch_key, level, _art_force_fallback)


func _enemy_sheet_tex(kind: String) -> Texture2D:
	return _assets.enemy_sheet_tex(kind, _art_force_fallback)


func _boss_variant_sheet_tex(variant_key: String) -> Texture2D:
	return _assets.boss_variant_sheet_tex(variant_key, _art_force_fallback)


func _has_boss_variant_tex(variant_key: String) -> bool:
	return _assets.has_boss_variant_tex(variant_key, _art_force_fallback)


func _prop_sheet_tex(key: String) -> Texture2D:
	return _assets.prop_sheet_tex(key, _art_force_fallback)


func _prop_art_tex(key: String) -> Texture2D:
	return _assets.prop_art_tex(key, _art_force_fallback)


func _fx_tex(key: String) -> Texture2D:
	return _assets.fx_tex(key, _art_force_fallback)


func _map_art_key(map: Dictionary, style: String) -> String:
	return AssetCacheScript.map_art_key(map, style)


func _bg_texture_for(key: String) -> Texture2D:
	return _assets.bg_texture_for(key, _bg_tex_override_enabled, _bg_tex_override)


func _cover_src_rect(tex_size: Vector2, dst_size: Vector2) -> Rect2:
	return AssetCacheScript.cover_src_rect(tex_size, dst_size)


func _map_veil_alpha(key: String) -> float:
	return AssetCacheScript.map_veil_alpha(key)


func _get_map() -> Dictionary:
	return _map_layer.get_map()


func _map_accent(map: Dictionary) -> Color:
	return MapLayerScript.map_accent(map)


func _entry_center(map: Dictionary) -> Vector2:
	return MapLayerScript.entry_center(map)


func _exit_center(map: Dictionary) -> Vector2:
	return MapLayerScript.exit_center(map)


func _route_end_dir(map: Dictionary, at_exit: bool) -> Vector2:
	return _map_layer.route_end_dir(map, at_exit)


func _find_mvp_tower() -> Dictionary:
	return _tower_layer.find_mvp_tower()


func _draw_mvp_crown(pos: Vector2) -> void:
	_tower_layer.draw_mvp_crown(pos)


func _target_mode_badge_char(mode: String) -> String:
	return TowerLayerScript.target_mode_badge_char(mode)


func _draw_target_badge(pos: Vector2, mode: String) -> void:
	_tower_layer.draw_target_badge(pos, mode)


func _tower_range(t: Dictionary, td: Dictionary) -> float:
	return _tower_layer.tower_range(t, td)


func _tower_buffed(t: Dictionary) -> bool:
	return _tower_layer.tower_buffed(t)


func _tower_in_aura(t: Dictionary, fallback_geometry: bool) -> bool:
	return _tower_layer.tower_in_aura(t, fallback_geometry)


func _draw_one_tower(info: Dictionary) -> void:
	_tower_layer.draw_one_tower(info)


func _tower_derive(info: Dictionary) -> void:
	_tower_layer.tower_derive(info)


func _draw_range(center: Vector2, radius: float, col: Color, fill_alpha: float, dash: bool) -> void:
	_tower_layer.draw_range(center, radius, col, fill_alpha, dash)


func _draw_tower_body(type_key: String, branch: String, level: int, aim: float, col: Color, accent: Color, fire: float, phase: float, alpha: float) -> void:
	UnitFallback.draw_tower_body(self, _time, type_key, branch, level, aim, col, accent, fire, phase, alpha)


func _draw_one_enemy(e: Dictionary) -> void:
	_enemy_layer.draw_one_enemy(e)


func _enemy_derive(e: Dictionary) -> Dictionary:
	return _enemy_layer.enemy_stage_data(e)


func _combo_milestone_text(combo: int, mult: float) -> String:
	return FxEventsScript.combo_milestone_text(combo, mult)


func _branch_color(type_key: String, branch: String) -> Color:
	return FxEventsScript.branch_color(type_key, branch)


func _reason_text(reason: String) -> String:
	return PreviewLayerScript.reason_text(reason)


func _format_preview_stats(stats: Dictionary) -> String:
	return PreviewLayerScript.format_preview_stats(stats)


func _preview_stats_color(stats: Dictionary) -> Color:
	return PreviewLayerScript.preview_stats_color(stats)


func _preview_route_path(place_cell: Vector2i, remove: bool) -> Array:
	return _preview_layer.preview_route_path(place_cell, remove)


func _path_sample(pts: PackedVector2Array, cum: PackedFloat32Array, d: float) -> Vector2:
	return PreviewLayerScript._path_sample(pts, cum, d)


func _scene_layout_key() -> String:
	return _preview_layer.scene_layout_key()


func _preview_capsule_pending(state: String) -> bool:
	return _preview_layer.capsule_pending(state)


func _draw_add_layer(ci: CanvasItem) -> void:
	_overlay_layer.draw_add_layer(ci)


func _fade_alpha() -> float:
	return _overlay_layer.fade_alpha()
