extends Node2D
## 细胞阵地 v2 —— 战场渲染器（纯程序化绘制，不依赖任何外部图片素材）。
## 迷宫塔防：26×11 格网、3 张主题地图、障碍格、路线预览、持续区域、分支塔、敌人能力与状态。
## 由 main.gd 实例化并每帧同步属性；只读取 game 的契约字段；对未知事件/缺省字段保持安全。

const Data := preload("res://scripts/data.gd")
const PALETTE := Data.PALETTE
const UITheme := preload("res://scripts/ui_theme.gd")
const AssetCacheScript := preload("res://scripts/render/asset_cache.gd")
const BatchCanvasScript := preload("res://scripts/render/batch_canvas.gd")
const EnemyLayerScript := preload("res://scripts/render/enemy_layer.gd")
const MapLayerScript := preload("res://scripts/render/map_layer.gd")
const PreviewLayerScript := preload("res://scripts/render/preview_layer.gd")
const TowerLayerScript := preload("res://scripts/render/tower_layer.gd")
const UnitFallback := preload("res://scripts/render/unit_fallback.gd")

# ── 接口契约（由 main 每帧设置）──────────────────────────
var game
var build_type: String = "neutrophil"
var selected_tower: Dictionary = {}
var mouse_pos: Vector2 = Vector2.ZERO
var hover_enabled: bool = false

# ── 常量 ──────────────────────────────────────────────────
const VIEW_W := 1152.0
const VIEW_H := 648.0
const MAX_PARTICLES := 700
const MAX_FLOATERS := 64
const MAX_BEAMS := 64
const MAX_RINGS := 64
const FLASH_TIME := 0.12

# ── 运行时状态 ────────────────────────────────────────────
var _time: float = 0.0
var _font: Font = null
var _initialized: bool = false
var _pill_box: StyleBoxFlat = null
var _map_layer = MapLayerScript.new()
var _preview_layer = PreviewLayerScript.new()
var _tower_layer = TowerLayerScript.new()
var _enemy_layer = EnemyLayerScript.new()

# 特效容器
var _particles: Array = []
var _beams: Array = []
var _rings: Array = []
var _floaters: Array = []
var _tower_mem: Dictionary = {}
var _enemy_dirs: Dictionary = {}

# 屏幕震动 / 全屏提示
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

# v4：Boss 转阶段演出 / 召唤前摇预警 / 路线预览统计
var _telegraphs: Array = []        # 召唤落地前摇标记 {pos, r, t, dur, col}
var _boss_fx_t: float = 0.0        # 全屏压暗 + 扭曲余时
var _boss_fx_dur: float = 0.5
var _boss_fx_kind: String = ""
var _boss_fx_pos: Vector2 = Vector2.ZERO
var _boss_fx_col: Color = Color(1.0, 0.42, 0.28)
var _warp_t: float = 0.0
var _warp_dur: float = 0.5
var _warp_pos: Vector2 = Vector2.ZERO
var _warp_col: Color = Color(1.0, 0.42, 0.28)
var _preview_stats: Dictionary = {}
var _preview_valid: bool = false
var _preview_route: Array = []
var _route_annotation_drawn: bool = false   # 本帧是否绘制了路线金币加成自由文字（预览胶囊存在时应为 false）
var _preview_capsule_drawn: bool = false    # 本帧是否绘制了预览统计胶囊

# v12b：高精抗锯齿矢量形状图集与 GPU 批处理画布（委托 BatchCanvas）
const ATLAS_UV_ARC_HALF := BatchCanvasScript.ATLAS_UV_ARC_HALF
const ATLAS_UV_ARC_DUAL := BatchCanvasScript.ATLAS_UV_ARC_DUAL
const ATLAS_UV_ARC_TRI := BatchCanvasScript.ATLAS_UV_ARC_TRI
const ATLAS_UV_LV1_HOLO := BatchCanvasScript.ATLAS_UV_LV1_HOLO
const SHAPE_K_ARC := BatchCanvasScript.SHAPE_K_ARC
static var _shared_shape_atlas: ImageTexture = null
var _batch = BatchCanvasScript.new()
var _tw_cache: Dictionary = {}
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
# v12d：静态世界层 / 加法线层缓存（仅布局或切图变化时重建）
var _vignette_mesh: ArrayMesh = null
var _add_line_mesh: ArrayMesh = null
var _v12_eff_calls: int = 0        # 本帧 tower_effective_stats 调用次数（测试/调试）
var _v12_preview_calls: int = 0    # 本帧预览寻路调用次数（测试/调试）

# v5：显微荧光（地图背景素材 / 氛围 / 场景淡入过渡）
const FADE_DUR := 0.28
const AMBIENT_MOTES := 18
var _fade_t: float = 0.0
var _fade_dur: float = FADE_DUR
var _last_map_key: String = ""
var _assets = AssetCacheScript.new()
var _bg_tex_cache: Dictionary:
	get:
		return _assets.bg_tex_cache
var _bg_tex_override_enabled: bool = false   # 测试/调试：强制指定背景纹理（含 null 回退）
var _bg_tex_override: Texture2D = null
var _bg_tex_source: String = "none"          # 最近一帧背景来源："art" / "fallback"

const AURA_BREATH_SPEED := 2.6

# v6：打击感分级 / 连击里程碑 / 索敌角标 / Boss 脉冲
# 震动强度分级：普通重击 < 处决 < 漏怪 < Boss 技能/登场 < Boss 击破
const SHAKE_HEAVY_AMP := 1.8
const SHAKE_HEAVY_DUR := 0.08
const SHAKE_EXECUTE_AMP := 3.8
const SHAKE_EXECUTE_DUR := 0.14
const SHAKE_LEAK_AMP := 5.0
const SHAKE_LEAK_DUR := 0.25
const SHAKE_BOSS_SUMMON_AMP := 6.2
const SHAKE_BOSS_SUMMON_DUR := 0.30
const SHAKE_BOSS_SPAWN_AMP := 6.5
const SHAKE_BOSS_SPAWN_DUR := 0.32
const SHAKE_BOSS_ENRAGE_AMP := 7.2
const SHAKE_BOSS_ENRAGE_DUR := 0.35
const SHAKE_BOSS_KILL_AMP := 9.0
const SHAKE_BOSS_KILL_DUR := 0.42
const EXECUTE_MAGENTA := Color(1.0, 0.28, 0.72, 1.0)
const EXECUTE_AMBER := Color(1.0, 0.80, 0.34, 1.0)
const COMBO_CYAN := Color(0.36, 0.95, 1.0, 1.0)
const BOSS_PULSE_MAGENTA := Color(1.0, 0.34, 0.72, 1.0)
const BOSS_PULSE_GOLD := Color(1.0, 0.80, 0.38, 1.0)
const BOSS_PULSE_RADIUS := 520.0
const TARGET_BADGE_RADIUS := 7.5
var _target_badges_drawn: Array = []   # 本帧实际绘制的索敌角标 mode 列表（测试/调试用）

# v7：战场 MVP 皇冠标记 / Boss 高压战场氛围联动
const MVP_CROWN_MIN_DAMAGE := 100.0
const MVP_CROWN_OFFSET_Y := -29.0
const BOSS_AURA_IN_TIME := 0.6
const BOSS_AURA_OUT_TIME := 0.9
const BOSS_AURA_MAX_ALPHA := 0.13
const BOSS_AURA_PULSE_PERIOD := 2.2
const BOSS_AURA_BAND_LAYERS := 6
const BOSS_AURA_BAND_WIDTH := 14.0
var _boss_aura_alpha: float = 0.0
var _mvp_tower_id: int = -1                 # 本帧选中的 MVP 塔 id（-1 = 未选出；测试/调试用）
var _mvp_crown_drawn: bool = false          # 本帧是否绘制了皇冠
var _mvp_crown_pos: Vector2 = Vector2.ZERO  # 本帧皇冠绘制中心
var _boss_aura_drawn: bool = false          # 本帧是否绘制了 Boss 警报暗角
var _boss_aura_draw_alpha: float = 0.0      # 本帧 Boss 警报暗角峰值透明度

# v8：Blender 3D 动画精灵 / 流体通道 / Additive 发光层
const V8_TOWER_FPS := 6.5
const V8_ENEMY_FPS := 8.0
const V8_SPRINTER_FPS := 14.0
const V8_PROP_FPS := 7.0
const V8_TOWER_SPRITE_SIZE := 48.0
const V8_BOSS_SPRITE_SIZE := 74.0
const V8_ENEMY_SIZE_MULT := 2.6
var _add_layer: Node2D = null
var _add_mat: CanvasItemMaterial = null
var _art_force_fallback: bool = false       # 测试/调试：强制 v8 贴图返回 null，验证程序化回退
var _add_layer_draws: int = 0               # 本帧加法层绘制次数（测试/调试）
var _preview_ghost_used_tex: bool = false   # 本帧悬停预览塔幽灵是否走了 3D 贴图路径（测试/调试）


class AddGlowLayer extends Node2D:
	var host = null
	func _draw() -> void:
		if host != null:
			host._draw_add_layer(self)


func _init() -> void:
	_map_layer.setup(self)
	_preview_layer.setup(self)
	_tower_layer.setup(self)
	_enemy_layer.setup(self)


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


# v8/v9：安全贴图读取委托 AssetCache（缺图或 fallback 模式返回 null）
func _tower_sheet_tex(type_key: String) -> Texture2D:
	return _assets.tower_sheet_tex(type_key, _art_force_fallback)


func _tower_evo_tex(type_key: String, branch_key: String, level: int) -> Texture2D:
	return _assets.tower_evo_tex(type_key, branch_key, level, _art_force_fallback)


func _enemy_sheet_tex(kind: String) -> Texture2D:
	return _assets.enemy_sheet_tex(kind, _art_force_fallback)


func _prop_sheet_tex(key: String) -> Texture2D:
	return _assets.prop_sheet_tex(key, _art_force_fallback)


func _prop_art_tex(key: String) -> Texture2D:
	return _assets.prop_art_tex(key, _art_force_fallback)


func _fx_tex(key: String) -> Texture2D:
	return _assets.fx_tex(key, _art_force_fallback)


# ══════════════════════════════════════════════════════════
# v12b：程序化抗锯齿形状图集 + 零 transform 旋转 Quad 批处理（转发 BatchCanvas）
# ══════════════════════════════════════════════════════════

func _ensure_shape_atlas() -> void:
	_batch.ensure_atlas()
	_shared_shape_atlas = _batch.shape_atlas


func _batch_reserve(add_quads: int) -> void:
	_batch.reserve(add_quads)


func _batch_begin() -> void:
	_batch.begin()


func _batch_quad0(cx: float, cy: float, hx: float, hy: float, u0: float, v0: float, u1: float, v1: float, col: Color) -> void:
	_batch.quad0(cx, cy, hx, hy, u0, v0, u1, v1, col)


func _batch_quad(cx: float, cy: float, hx: float, hy: float, rot: float, uv: Rect2, col: Color) -> void:
	_batch.quad(cx, cy, hx, hy, rot, uv, col)


func _batch_quad_cs(cx: float, cy: float, hx: float, hy: float, c: float, s: float, uv: Rect2, col: Color) -> void:
	_batch.quad_cs(cx, cy, hx, hy, c, s, uv, col)


func _batch_tri(p0: Vector2, p1: Vector2, p2: Vector2, col: Color) -> void:
	_batch.tri(p0, p1, p2, col)


func _batch_poly(pts: PackedVector2Array, col: Color) -> void:
	_batch.poly(pts, col)


func _batch_polyline(pts: PackedVector2Array, width: float, col: Color, closed: bool = false) -> void:
	_batch.polyline(pts, width, col, closed)


func _batch_ring_ribbon(pos: Vector2, r: float, a0: float, a1: float, segs: int, width: float, col: Color) -> void:
	_batch.ring_ribbon(pos, r, a0, a1, segs, width, col)


func _batch_ribbon_polyline(pts: PackedVector2Array, width: float, col: Color, closed: bool = false) -> void:
	_batch.ribbon_polyline(pts, width, col, closed)


func _batch_quad0_uv(cx: float, cy: float, hx: float, hy: float, uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2, col: Color) -> void:
	_batch.quad0_uv(cx, cy, hx, hy, uv0, uv1, uv2, uv3, col)


func _batch_disc(pos: Vector2, r: float, col: Color) -> void:
	_batch.disc(pos, r, col)


func _batch_ellipse(pos: Vector2, rx: float, ry: float, col: Color) -> void:
	_batch.ellipse(pos, rx, ry, col)


func _batch_rect(rect: Rect2, col: Color) -> void:
	_batch.rect(rect, col)


func _batch_ring(pos: Vector2, r: float, col: Color, thick: bool = false) -> void:
	_batch.ring(pos, r, col, thick)


func _batch_arc_tile(pos: Vector2, r: float, rot: float, tile_uv: Rect2, col: Color) -> void:
	_batch.arc_tile(pos, r, rot, tile_uv, col)


func _batch_line(p0: Vector2, p1: Vector2, width: float, col: Color) -> void:
	_batch.line(p0, p1, width, col)


func _batch_arc_stroke(pos: Vector2, r: float, a0: float, a1: float, width: float, col: Color) -> void:
	_batch.arc_stroke(pos, r, a0, a1, width, col)


func _batch_diamond(pos: Vector2, dir: Vector2, sl: float, sw: float, col: Color) -> void:
	_batch.diamond(pos, dir, sl, sw, col)


func _batch_upload_to(mesh: ArrayMesh) -> void:
	_batch.upload_to(mesh)


func _batch_finish_static(mesh: ArrayMesh) -> ArrayMesh:
	return _batch.finish_static(mesh)


func _batch_flush() -> void:
	_batch.flush(self)


# ══════════════════════════════════════════════════════════
# 初始化 / 每帧更新
# ══════════════════════════════════════════════════════════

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

	# 粒子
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

	# 冲刺敌人的拖尾粒子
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

	# 光束
	for i in range(_beams.size() - 1, -1, -1):
		var b: Dictionary = _beams[i]
		var bt: float = float(b["t"]) + dt
		b["t"] = bt
		if bt >= float(b["dur"]):
			_beams.remove_at(i)

	# 光环
	for i in range(_rings.size() - 1, -1, -1):
		var rg: Dictionary = _rings[i]
		var rt: float = float(rg["t"]) + dt
		rg["t"] = rt
		if rt >= float(rg["dur"]):
			_rings.remove_at(i)

	# 召唤前摇预警圈 / Boss 转阶段计时
	for i in range(_telegraphs.size() - 1, -1, -1):
		var tg: Dictionary = _telegraphs[i]
		var tt: float = float(tg["t"]) + dt
		if tt >= float(tg["dur"]):
			_telegraphs.remove_at(i)
			continue
		tg["t"] = tt

	# 飘字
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

	# 塔升级动画计时
	if not _tower_mem.is_empty():
		for key in _tower_mem.keys():
			var m: Dictionary = _tower_mem[key]
			var up: float = float(m.get("up", 0.0)) - dt
			if up <= 0.0:
				_tower_mem.erase(key)
			else:
				m["up"] = up

	# 敌人朝向记忆防膨胀
	if _enemy_dirs.size() > 400:
		_enemy_dirs.clear()

	# 屏幕效果计时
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
	# v7：Boss 高压氛围透明度平滑（存活约 0.6s 升到 1，离场/死亡/非战斗约 0.9s 淡出到 0）
	if _is_boss_alive():
		_boss_aura_alpha = minf(1.0, _boss_aura_alpha + dt / BOSS_AURA_IN_TIME)
	else:
		_boss_aura_alpha = maxf(0.0, _boss_aura_alpha - dt / BOSS_AURA_OUT_TIME)
	queue_redraw()
	if _add_layer != null and is_instance_valid(_add_layer):
		_add_layer.queue_redraw()


# v7：防御性数值读取（缺字段 / null / 非数字都回退默认值）
func _as_num_float(v, fallback: float = 0.0) -> float:
	if v is float or v is int:
		return float(v)
	return fallback


func _as_num_int(v, fallback: int = 0) -> int:
	if v is int or v is float:
		return int(v)
	return fallback


# v7：场上是否存在存活 Boss（优先用 game.has_boss_alive()，否则回退遍历 enemies）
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


# v7：MVP 塔查找与皇冠绘制（转发 TowerLayer）
func _find_mvp_tower() -> Dictionary:
	return _tower_layer.find_mvp_tower()


func _draw_mvp_crown(pos: Vector2) -> void:
	_tower_layer.draw_mvp_crown(pos)


# ══════════════════════════════════════════════════════════
# 事件入口
# ══════════════════════════════════════════════════════════

func on_event(kind: String, data: Dictionary) -> void:
	_ensure_init()
	if data == null:
		data = {}
	match kind:
		"shot":
			_event_shot(data)
		"splash":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var radius: float = float(data.get("radius", 58.0))
			var branch: String = str(data.get("branch", ""))
			var col: Color = data.get("color", Color(1.0, 0.62, 0.25))
			match branch:
				"pool":
					var acid := Color(0.68, 0.95, 0.28)
					_add_ring(pos, 8.0, radius, acid, 0.36, 5.5, "splash")
					_add_ring(pos, 4.0, radius * 0.8, acid.lightened(0.3), 0.26, 3.0, "fill")
					_spawn_burst(pos, acid, 12, 60.0, 190.0, 1.8, 4.0, 0.28, 0.55, true, 160.0, 1.8)
					_spawn_burst(pos, acid.lightened(0.35), 5, 30.0, 110.0, 1.4, 2.8, 0.22, 0.45, false, 100.0, 2.0)
				"toxin":
					var tc := Color(0.78, 0.96, 0.38)
					_add_ring(pos, 10.0, radius, tc, 0.55, 4.0, "toxin")
					_add_ring(pos, 4.0, radius * 0.7, tc.lightened(0.2), 0.35, 2.5, "fill")
					_spawn_burst(pos, tc, 14, 20.0, 80.0, 3.0, 6.5, 0.45, 0.9, false, -30.0, 1.2)
					_spawn_burst(pos, tc.lightened(0.3), 6, 40.0, 120.0, 1.4, 2.6, 0.25, 0.5, false, 0.0, 1.6)
				_:
					_add_ring(pos, 8.0, radius, col, 0.34, 6.0, "splash")
					_add_ring(pos, 4.0, radius * 0.8, col.lightened(0.35), 0.24, 3.0, "fill")
					_spawn_burst(pos, col, 10, 50.0, 170.0, 1.6, 3.6, 0.22, 0.5, false, 60.0, 2.0)
					_spawn_burst(pos, col.lightened(0.4), 4, 30.0, 100.0, 1.2, 2.4, 0.2, 0.4, false, 40.0, 2.0)
		"hit":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var amount: float = float(data.get("amount", 0.0))
			var col: Color = data.get("color", Color(1.0, 0.95, 0.85))
			if not (col is Color):
				col = Color(1.0, 0.95, 0.85)
			var is_execute: bool = bool(data.get("execute", false))
			var is_heavy: bool = bool(data.get("heavy", false))
			var txt: String = str(int(round(amount)))
			var big: bool = amount >= 40.0 or is_heavy or is_execute
			var c: Color = col.lerp(Color(1.0, 1.0, 1.0), 0.35)
			var fsize: int = 24 if is_execute else (22 if big else 16)
			_add_floater(pos + Vector2(randf_range(-7.0, 7.0), -6.0), txt, c, fsize, 0.62, -36.0, randf_range(-10.0, 10.0))
			if is_execute:
				_hit_execute_fx(pos, col)
			elif is_heavy:
				_hit_heavy_fx(pos, col)
			else:
				_hit_feedback(pos, c)
		"combo_milestone":
			var cpos: Vector2 = data.get("pos", Vector2.ZERO)
			var combo: int = int(data.get("combo", 0))
			var mult: float = float(data.get("mult", Data.combo_score_mult(combo)))
			_combo_milestone_fx(cpos, combo, mult)
		"target_mode":
			var tmpos: Vector2 = data.get("pos", Vector2.ZERO)
			var tmode: String = str(data.get("mode", "first"))
			_target_mode_fx(tmpos, tmode)
		"kill":
			_event_kill(data)
		"leak":
			var leak: int = int(data.get("leak", 1))
			_add_shake(SHAKE_LEAK_AMP, SHAKE_LEAK_DUR)
			_hurt_t = maxf(_hurt_t, 0.3)
			var op: Vector2 = _exit_center(_get_map())
			_add_ring(op, 10.0, 52.0, Color(1.0, 0.32, 0.36), 0.4, 6.0, "ring")
			_add_ring(op, 5.0, 34.0, Color(1.0, 0.8, 0.8), 0.25, 3.0, "fill")
			_spawn_burst(op, Color(1.0, 0.3, 0.35), 16, 60.0, 220.0, 2.0, 4.5, 0.3, 0.6, true, 40.0, 2.0)
			_add_floater(op + Vector2(-4.0, -36.0), "-%d" % leak, Color(1.0, 0.38, 0.42), 22, 0.9, -40.0, 0.0)
		"shield_break":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			_add_shake(2.2, 0.12)
			_add_ring(pos, 8.0, 40.0, Color(0.45, 0.88, 1.0), 0.36, 4.0, "shield")
			_add_ring(pos, 4.0, 26.0, Color(0.86, 0.98, 1.0), 0.26, 2.5, "ring")
			_spawn_burst(pos, Color(0.55, 0.92, 1.0), 16, 70.0, 220.0, 1.8, 3.8, 0.25, 0.5, true, 40.0, 1.8)
			_spawn_burst(pos, Color(0.90, 0.99, 1.0), 8, 40.0, 140.0, 1.4, 2.6, 0.2, 0.4, false, 20.0, 2.0)
			# v14：6 片沿六边形径向飞散的青白护盾棱片（清脆炸裂）
			_spawn_ring_particles(pos, Color(0.70, 0.96, 1.0), 6, 12.0, 120.0, 220.0, 3.0, 4.6, 0.24, 0.45, "shard")
		"split":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var col: Color = Color(0.30, 0.90, 0.66)
			_add_ring(pos + Vector2(-7.0, -1.5), 4.0, 26.0, col, 0.38, 2.6, "split")
			_add_ring(pos + Vector2(7.0, 1.5), 4.0, 24.0, col.lightened(0.3), 0.34, 2.2, "split")
			_spawn_burst(pos, col, 8, 40.0, 130.0, 1.6, 3.2, 0.25, 0.5, false, 20.0, 2.0)
			_spawn_burst(pos, col.lightened(0.4), 5, 25.0, 90.0, 2.0, 4.0, 0.22, 0.45, false, -20.0, 1.6)
		"boss_skill":
			_event_boss_skill(data)
		"place":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var type_key: String = str(data.get("type", "neutrophil"))
			var td: Dictionary = Data.TOWERS.get(type_key, {})
			var col: Color = td.get("color", Color(0.4, 0.85, 1.0))
			var accent: Color = td.get("accent", Color(0.85, 0.96, 1.0))
			_add_ring(pos, 8.0, 44.0, col, 0.5, 4.0, "ring")
			_add_ring(pos, 4.0, 30.0, accent, 0.35, 2.5, "ring")
			_spawn_burst(pos, col, 10, 40.0, 140.0, 1.5, 3.2, 0.3, 0.6, false, -20.0, 2.0)
			_spawn_burst(pos, accent, 5, 30.0, 100.0, 1.2, 2.4, 0.25, 0.5, false, -30.0, 2.0)
		"upgrade":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var type_key: String = str(data.get("type", "neutrophil"))
			var level: int = int(data.get("level", 1))
			var branch: String = str(data.get("branch", ""))
			var bcol: Color = _branch_color(type_key, branch)
			_add_ring(pos, 12.0, 46.0, PALETTE.gold, 0.55, 4.5, "ring")
			_add_ring(pos, 8.0, 36.0, bcol, 0.45, 3.0, "ring")
			_spawn_burst(pos, PALETTE.gold, 10, 30.0, 110.0, 1.5, 3.2, 0.4, 0.8, false, -90.0, 1.2)
			_spawn_burst(pos, bcol, 8, 20.0, 80.0, 1.2, 2.4, 0.35, 0.7, false, -70.0, 1.2)
			_add_floater(pos + Vector2(0.0, -30.0), "Lv.%d" % level, PALETTE.gold, 17, 0.8, -32.0, 0.0)
			if game != null and game.towers is Array:
				for tw in game.towers:
					if tw is Dictionary:
						var tp: Vector2 = tw.get("pos", Vector2.INF)
						if tp.distance_to(pos) < 3.0:
							_tower_mem[int(tw.get("id", -1))] = {"up": 0.7, "col": bcol}
							break
		"sell":
			var pos: Vector2 = data.get("pos", Vector2.ZERO)
			var type_key: String = str(data.get("type", "neutrophil"))
			var refund: int = int(data.get("refund", 0))
			var td: Dictionary = Data.TOWERS.get(type_key, {})
			var col: Color = td.get("color", Color(0.6, 0.8, 1.0))
			_add_ring(pos, 8.0, 40.0, col, 0.4, 3.5, "ring")
			_spawn_burst(pos, col, 12, 40.0, 150.0, 1.5, 3.4, 0.3, 0.6, false, -10.0, 2.2)
			_spawn_burst(pos, PALETTE.gold, 6, 30.0, 110.0, 1.4, 2.8, 0.3, 0.55, false, -30.0, 2.0)
			_add_floater(pos + Vector2(0.0, -22.0), "+%d" % refund, PALETTE.gold, 17, 0.8, -36.0, 0.0)
		"wave_start":
			_pulse_t = 0.55
			_pulse_col = Color(0.35, 0.85, 0.95)
		"early_bonus":
			var amount: int = int(data.get("amount", 0))
			_add_floater(Vector2(576.0, 96.0), "+%d 金" % amount, PALETTE.gold, 20, 1.0, -26.0, 0.0)
		"boss_spawn":
			var map: Dictionary = _get_map()
			var ec: Vector2 = _entry_center(map)
			var dp: Vector2 = data.get("pos", ec)
			if dp.x >= 0.0 and dp.x <= VIEW_W and dp.y >= Data.FIELD_TOP and dp.y <= Data.FIELD_BOTTOM:
				ec = dp
			_alarm_t = 0.95
			_add_shake(SHAKE_BOSS_SPAWN_AMP, SHAKE_BOSS_SPAWN_DUR)
			# v14b：按 Boss 变体着色（无变体/未知 key 保持原红金配色）
			var sp_col := Color(1.0, 0.28, 0.32)
			var sp_mid := Color(1.0, 0.52, 0.40)
			var sp_hi := Color(1.0, 0.82, 0.42)
			var sp_fill := Color(1.0, 0.84, 0.55)
			var sp_p1 := Color(1.0, 0.36, 0.28)
			var sp_p2 := Color(1.0, 0.84, 0.42)
			var svk: String = str(data.get("variant", ""))
			var svd: Dictionary = Data.boss_variant_def(svk) if svk != "" else {}
			if not svd.is_empty():
				var svc = svd.get("color", sp_col)
				if svc is Color:
					sp_col = svc
					sp_mid = svc.lerp(Color(1.0, 1.0, 1.0), 0.28)
					sp_p1 = svc
				var sva = svd.get("accent", sp_hi)
				if sva is Color:
					sp_hi = sva
					sp_fill = sva.lerp(Color(1.0, 1.0, 1.0), 0.35)
					sp_p2 = sva
			_add_ring(ec, 10.0, 50.0, sp_col, 0.55, 5.5, "ring")
			_add_ring(ec, 8.0, 74.0, sp_mid, 0.75, 3.6, "ring")
			_add_ring(ec, 6.0, 98.0, sp_hi, 0.95, 2.6, "ring")
			_add_ring(ec, 4.0, 40.0, sp_fill, 0.36, 3.2, "fill")
			_spawn_burst(ec, sp_p1, 22, 70.0, 240.0, 2.0, 4.6, 0.35, 0.75, true, 50.0, 1.8)
			_spawn_burst(ec, sp_p2, 14, 40.0, 170.0, 1.8, 3.4, 0.40, 0.85, false, 30.0, 1.6)
		"wave_clear":
			_pulse_t = 0.45
			_pulse_col = Color(0.45, 0.95, 0.72)
			_add_ring(_exit_center(_get_map()), 16.0, 78.0, Color(0.45, 0.95, 0.72), 0.6, 3.0, "ring")
		"won":
			_won_t = 2.2
			_add_shake(4.0, 0.3)
			var op: Vector2 = _exit_center(_get_map())
			_add_ring(op, 10.0, 96.0, Color(1.0, 0.85, 0.4), 0.9, 5.0, "ring")
			_add_ring(op, 6.0, 64.0, Color(0.45, 0.95, 0.72), 0.7, 3.0, "ring")
			_spawn_burst(op, PALETTE.gold, 26, 50.0, 200.0, 2.0, 4.5, 0.5, 1.1, false, -70.0, 1.2)
			_spawn_burst(op, Color(0.45, 0.95, 0.72), 14, 40.0, 160.0, 1.6, 3.4, 0.45, 0.9, false, -50.0, 1.4)
		"lost":
			_add_shake(9.0, 0.45)
			var op: Vector2 = _exit_center(_get_map())
			_add_ring(op, 12.0, 104.0, Color(1.0, 0.25, 0.3), 0.8, 6.0, "ring")
			_add_ring(op, 8.0, 64.0, Color(1.0, 0.6, 0.6), 0.5, 3.5, "ring")
			_spawn_burst(op, Color(1.0, 0.28, 0.34), 34, 60.0, 260.0, 2.0, 5.5, 0.4, 1.0, true, 60.0, 1.8)
			_spawn_burst(op, Color(0.25, 0.05, 0.08), 14, 30.0, 140.0, 2.0, 4.5, 0.4, 0.9, false, 50.0, 1.6)
		"restart":
			_reset_fx()
		_:
			pass


func _event_shot(data: Dictionary) -> void:
	var type_key: String = str(data.get("type", "neutrophil"))
	var branch: String = str(data.get("branch", ""))
	var shape: String = str(data.get("shape", "single"))
	var from: Vector2 = data.get("from", Vector2.ZERO)
	var targets_val = data.get("targets", [])
	if not (targets_val is Array):
		return
	var targets: Array = targets_val
	if targets.is_empty():
		return
	var col = data.get("color", Color(0.6, 0.9, 1.0))
	if not (col is Color):
		col = Color(0.6, 0.9, 1.0)
	var dur: float = 0.14
	match shape:
		"single":
			dur = 0.12
		"laser":
			dur = 0.13
		"rail":
			dur = 0.24
		"chain":
			dur = 0.24
		"splash":
			dur = 0.14
		"sniper":
			dur = 0.22
		"cone":
			dur = 0.20
		_:
			dur = 0.15
	if shape == "rail":
		_add_shake(2.4, 0.13)
	if _beams.size() >= MAX_BEAMS:
		_beams.pop_front()
	_beams.append({
		"type": type_key,
		"branch": branch,
		"shape": shape,
		"from": from,
		"targets": targets.duplicate(),
		"col": col,
		"t": 0.0,
		"dur": dur,
		"burst": int(data.get("burst", 1)),
		"cone_deg": float(data.get("cone_deg", 60.0)),
		"seed": _fx_seq,
	})
	_fx_seq += 1
	var muzzle_col: Color = col
	if shape == "splash":
		if branch == "pool":
			muzzle_col = Color(0.70, 0.95, 0.30)
		elif branch == "toxin":
			muzzle_col = Color(0.80, 0.96, 0.40)
	elif shape == "cone":
		if branch == "flame":
			muzzle_col = Color(1.0, 0.58, 0.22)
		elif branch == "frost":
			muzzle_col = Color(0.68, 0.92, 1.0)
	elif branch == "weaken":
		muzzle_col = Color(1.0, 0.58, 0.84)
	elif branch == "execute":
		muzzle_col = Color(1.0, 0.42, 0.42)
	if shape == "cone":
		# 扇形喷吐：按方向在扇面中段撒出相应粒子
		var tgt0 = targets[0]
		var cdir := Vector2.RIGHT
		var clen: float = 0.0
		if tgt0 is Vector2:
			var tv0: Vector2 = tgt0
			var d0: Vector2 = tv0 - from
			clen = d0.length()
			if clen > 0.5:
				cdir = d0 / clen
		var midp: Vector2 = from + cdir * clen * 0.60
		if branch == "flame":
			_spawn_burst(midp, Color(1.0, 0.62, 0.24), 8, 20.0, 80.0, 1.6, 3.0, 0.35, 0.7, false, -70.0, 1.3)
			_spawn_burst(midp, Color(1.0, 0.88, 0.45), 4, 15.0, 60.0, 1.2, 2.2, 0.25, 0.5, false, -50.0, 1.5)
		elif branch == "frost":
			_spawn_burst(midp, Color(0.78, 0.95, 1.0), 9, 20.0, 75.0, 1.6, 3.0, 0.4, 0.85, false, 22.0, 1.2)
			_spawn_burst(midp, Color(1.0, 1.0, 1.0), 5, 10.0, 50.0, 1.2, 2.2, 0.3, 0.6, false, 10.0, 1.4)
		else:
			_spawn_burst(midp, col.lightened(0.25), 7, 30.0, 110.0, 1.6, 3.0, 0.25, 0.5, false, 10.0, 1.8)
		_spawn_burst(from + cdir * 16.0, muzzle_col.lightened(0.25), 3, 30.0, 90.0, 1.2, 2.4, 0.14, 0.26, false, 0.0, 2.0)
		return
	_spawn_burst(from, muzzle_col.lightened(0.25), 2, 30.0, 90.0, 1.0, 2.2, 0.12, 0.22, false, 0.0, 2.0)


func _nearest_enemy_kind(pos: Vector2) -> String:
	if game == null:
		return ""
	var en = game.get("enemies")
	if not (en is Array):
		return ""
	var best_d: float = 900.0
	var best_kind: String = ""
	for e in en:
		if not (e is Dictionary):
			continue
		var ep = e.get("pos", null)
		if not (ep is Vector2):
			continue
		var d: float = pos.distance_squared_to(ep)
		var rr: float = float(e.get("radius", 12.0)) + 14.0
		if d <= rr * rr and d < best_d:
			best_d = d
			best_kind = str(e.get("kind", ""))
	return best_kind


func _debris_shape_for_kind(kind_name: String) -> String:
	match kind_name:
		"virus", "shield", "phage", "boss":
			return "shard"
		"bacteria", "splitter":
			return "glob"
		"spore", "aerosol":
			return "dust"
		"sprinter":
			return "drop"
		_:
			return ""


# 受击残影：按材料喷 2-3 颗与击杀同材质的碎屑（轻量，避免每击都放通用爆炸）
func _hit_feedback(pos: Vector2, c: Color) -> void:
	# v14：高并发护航——粒子池接近上限时普通受击碎屑让位给重击/处决/破盾/击杀/Boss 演出
	if _particles.size() >= 500:
		return
	var kind_name: String = _nearest_enemy_kind(pos)
	match kind_name:
		"virus", "phage":
			_spawn_burst(pos, c, 3, 40.0, 120.0, 1.4, 2.4, 0.14, 0.28, false, 30.0, 2.0, "shard")
		"shield":
			_spawn_burst(pos, Color(0.74, 0.95, 1.0, c.a), 3, 45.0, 130.0, 1.6, 2.6, 0.16, 0.30, false, 24.0, 2.0, "shard")
		"bacteria", "splitter":
			_spawn_burst(pos, c, 3, 30.0, 95.0, 1.6, 2.8, 0.18, 0.34, false, 90.0, 2.2, "glob")
		"spore", "aerosol":
			_spawn_burst(pos, c, 3, 18.0, 65.0, 1.6, 2.8, 0.24, 0.42, false, -12.0, 1.6, "dust")
		"sprinter":
			_spawn_burst(pos, c, 2, 50.0, 140.0, 1.2, 2.2, 0.12, 0.24, true, 0.0, 2.2)
		"boss":
			_spawn_burst(pos, c, 3, 50.0, 150.0, 1.8, 3.0, 0.16, 0.32, false, 20.0, 1.8, "shard")
		_:
			_spawn_burst(pos, c, 2, 30.0, 90.0, 1.0, 2.2, 0.12, 0.24, true, 0.0, 2.0)


# v6：重击（非处决）——更亮的高初速碎屑 + 小冲击波环 + 轻度微震
func _hit_heavy_fx(pos: Vector2, col: Color) -> void:
	var bright: Color = col.lerp(Color(1.0, 1.0, 1.0), 0.55)
	var shape: String = _debris_shape_for_kind(_nearest_enemy_kind(pos))
	_spawn_burst(pos, bright, 6, 150.0, 330.0, 1.8, 3.2, 0.16, 0.32, true, 20.0, 1.8, shape)
	_spawn_burst(pos, Color(1.0, 1.0, 1.0), 4, 90.0, 220.0, 1.2, 2.2, 0.12, 0.24, false, 0.0, 1.8)
	_add_ring(pos, 6.0, 30.0, bright, 0.24, 3.2, "ring")
	_add_shake(SHAKE_HEAVY_AMP, SHAKE_HEAVY_DUR)


# v6：处决——品红 + 琥珀金双层冲击波环 + 十字斩发光粒子 + 金色飘字 + 重击级震动
func _hit_execute_fx(pos: Vector2, col: Color) -> void:
	_add_ring(pos, 8.0, 66.0, EXECUTE_MAGENTA, 0.42, 5.5, "ring")
	_add_ring(pos, 5.0, 44.0, EXECUTE_AMBER, 0.32, 3.8, "ring")
	_add_ring(pos, 4.0, 28.0, Color(1.0, 0.92, 0.72), 0.22, 2.6, "fill")
	# 十字斩发光粒子：6~10 颗高速飞溅
	var slash_col: Color = col.lerp(EXECUTE_AMBER, 0.55).lightened(0.25)
	_spawn_burst(pos, slash_col, 8, 180.0, 380.0, 4.2, 6.2, 0.22, 0.42, false, 0.0, 2.4, "slash")
	_spawn_burst(pos, EXECUTE_MAGENTA.lightened(0.2), 4, 120.0, 260.0, 2.0, 3.4, 0.20, 0.36, true, 0.0, 2.4)
	_spawn_burst(pos, Color(1.0, 0.95, 0.82), 4, 80.0, 200.0, 1.4, 2.4, 0.18, 0.30, false, 0.0, 2.0)
	_add_floater(pos + Vector2(0.0, -30.0), "处决!", EXECUTE_AMBER, 28, 1.05, -42.0, 0.0)
	_add_shake(SHAKE_EXECUTE_AMP, SHAKE_EXECUTE_DUR)


# v6：连击里程碑文案（优先用 Data.combo_tier_label；无对应档位则用 mult 格式化）
func _combo_milestone_text(combo: int, mult: float) -> String:
	var label: String = str(Data.combo_tier_label(combo))
	if label == "":
		label = "×" + str(snappedf(mult, 0.01))
	return "%d 连击! %s" % [combo, label]


# v6：连击里程碑演出——霓虹青/金大号飘字 + 扩散荧光环 + 环状星尘
func _combo_milestone_fx(pos: Vector2, combo: int, mult: float) -> void:
	var gold: Color = PALETTE.gold
	var text: String = _combo_milestone_text(combo, mult)
	var p: Vector2 = pos + Vector2(0.0, -34.0)
	# 青色偏移底字 + 金色主字，做霓虹描边感
	_add_floater(p + Vector2(1.4, 1.6), text, COMBO_CYAN, 26, 1.15, -30.0, 0.0)
	_add_floater(p, text, gold, 26, 1.15, -30.0, 0.0)
	_add_ring(pos, 10.0, 92.0, COMBO_CYAN, 0.55, 4.5, "combo")
	_add_ring(pos, 6.0, 64.0, gold, 0.45, 3.2, "ring")
	_spawn_ring_particles(pos, COMBO_CYAN, 14, 26.0, 70.0, 170.0, 1.6, 3.0, 0.34, 0.62)
	_spawn_ring_particles(pos, gold, 10, 20.0, 50.0, 130.0, 1.4, 2.6, 0.30, 0.56)


# 环状星尘：粒子沿圆周均布、沿径向向外飞散
func _spawn_ring_particles(center: Vector2, col: Color, count: int, radius: float, spd_min: float, spd_max: float, size_min: float, size_max: float, life_min: float, life_max: float, shape: String = "") -> void:
	for i in range(count):
		if _particles.size() >= MAX_PARTICLES:
			break
		var ang: float = TAU * float(i) / float(maxi(count, 1)) + randf_range(-0.12, 0.12)
		var dir := Vector2(cos(ang), sin(ang))
		var lf: float = randf_range(life_min, life_max)
		_particles.append({
			"p": center + dir * radius * randf_range(0.86, 1.04),
			"v": dir * randf_range(spd_min, spd_max),
			"life": lf, "max": lf,
			"size": randf_range(size_min, size_max),
			"col": col, "grav": 0.0, "damp": 2.4, "streak": true, "shape": shape,
		})


# v6：索敌切换反馈——按优先级配色的闪现光环 + 简短飘字
func _target_mode_fx(pos: Vector2, mode: String) -> void:
	var c = Data.target_priority_color(mode)
	if not (c is Color):
		c = PALETTE.accent
	var cc: Color = c
	_add_ring(pos, 8.0, 46.0, cc, 0.42, 4.0, "ring")
	_add_ring(pos, 4.0, 30.0, cc.lightened(0.35), 0.30, 2.4, "fill")
	_add_floater(pos + Vector2(0.0, -30.0), "目标: " + Data.target_priority_name(mode), cc.lightened(0.18), 16, 0.9, -34.0, 0.0)


func _target_mode_badge_char(mode: String) -> String:
	return TowerLayerScript.target_mode_badge_char(mode)


func _draw_target_badge(pos: Vector2, mode: String) -> void:
	_tower_layer.draw_target_badge(pos, mode)


func _event_kill(data: Dictionary) -> void:
	var pos: Vector2 = data.get("pos", Vector2.ZERO)
	var kind_name: String = str(data.get("kind", "virus"))
	var reward: int = int(data.get("reward", 0))
	var def: Dictionary = Data.ENEMIES.get(kind_name, {})
	if def.is_empty():
		def = Data.ENEMIES["boss"] if kind_name == "boss" else Data.ENEMIES["virus"]
	var col = def.get("color", Color(1.0, 0.5, 0.5))
	if not (col is Color):
		col = Color(1.0, 0.5, 0.5)
	var accent = def.get("accent", Color(1.0, 0.9, 0.9))
	if not (accent is Color):
		accent = Color(1.0, 0.9, 0.9)
	var is_boss: bool = kind_name == "boss" or bool(def.get("is_boss", false))
	var rad: float = float(def.get("radius", 12.0))
	if is_boss:
		# 首领击破：大型多环爆炸 + 晶体碎片 + 火屑 + 强震屏 + 大字（v14b：支持变体配色与名称）
		_add_shake(SHAKE_BOSS_KILL_AMP, SHAKE_BOSS_KILL_DUR)
		var kcol: Color = col
		var kacc: Color = accent
		var kvname: String = ""
		var kvkey: String = str(data.get("variant", ""))
		var kvdef: Dictionary = Data.boss_variant_def(kvkey) if kvkey != "" else {}
		if not kvdef.is_empty():
			var kvc = kvdef.get("color", kcol)
			var kva = kvdef.get("accent", kacc)
			if kvc is Color:
				kcol = kvc
			if kva is Color:
				kacc = kva
			kvname = str(kvdef.get("name", ""))
		_add_ring(pos, 10.0, 64.0, kcol, 0.50, 6.0, "ring")
		_add_ring(pos, 14.0, 104.0, kcol, 0.68, 5.0, "ring")
		_add_ring(pos, 8.0, 84.0, kacc, 0.52, 3.6, "ring")
		_add_ring(pos, 6.0, 56.0, kacc.lerp(Color(1.0, 0.92, 0.65), 0.5), 0.36, 4.0, "fill")
		_spawn_burst(pos, kcol, 16, 70.0, 260.0, 2.0, 5.0, 0.45, 1.0, true, 40.0, 1.8)
		_spawn_burst(pos, kacc, 18, 60.0, 230.0, 2.0, 4.4, 0.50, 1.10, false, 30.0, 1.6, "shard")
		_spawn_burst(pos, kacc.lerp(Color(1.0, 0.70, 0.34), 0.5), 14, 40.0, 180.0, 1.6, 3.4, 0.35, 0.75, false, -30.0, 1.4, "dust")
		_spawn_burst(pos, Color(1.0, 0.95, 0.80), 10, 50.0, 190.0, 1.8, 3.4, 0.25, 0.55, true, 0.0, 2.0)
		var ktxt: String = ("%s 击破  +%d 金" % [kvname, reward]) if kvname != "" else ("首领击破  +%d 金" % reward)
		_add_floater(pos + Vector2(0.0, -26.0), ktxt, PALETTE.gold, 24, 1.5, -30.0, 0.0)
		return

	match kind_name:
		"virus":
			# 病毒：尖刺碎片炸开 + 少量拖尾
			_spawn_burst(pos, accent, 10, 60.0, 210.0, 1.8, 3.4, 0.28, 0.58, false, 60.0, 1.9, "shard")
			_spawn_burst(pos, col, 6, 45.0, 170.0, 1.4, 2.8, 0.24, 0.48, true, 30.0, 2.0)
			_add_ring(pos, 6.0, rad * 2.3, col, 0.28, 2.6, "ring")
		"bacteria":
			# 细菌：黏液滴四溅（较重、带下坠）
			_spawn_burst(pos, col, 11, 40.0, 150.0, 1.8, 3.8, 0.32, 0.62, false, 150.0, 2.2, "glob")
			_spawn_burst(pos, accent, 5, 30.0, 110.0, 1.4, 2.6, 0.26, 0.50, false, 120.0, 2.0, "drop")
			_add_ring(pos, 6.0, rad * 2.0, col, 0.26, 2.4, "split")
		"spore":
			# 孢子：轻粉尘雾团，缓慢扩散
			_spawn_burst(pos, col.lightened(0.15), 12, 14.0, 70.0, 2.4, 4.2, 0.40, 0.85, false, -16.0, 1.4, "dust")
			_spawn_burst(pos, accent, 6, 10.0, 50.0, 1.6, 3.0, 0.35, 0.70, false, -22.0, 1.2, "dust")
			_add_ring(pos, 4.0, rad * 1.9, accent, 0.26, 1.8, "ring")
		"sprinter":
			# 冲刺体：向前拉长的液滴 + 速度拖尾
			_spawn_burst(pos, col, 9, 70.0, 220.0, 1.6, 3.0, 0.18, 0.36, true, 0.0, 2.4)
			_spawn_burst(pos, accent, 5, 40.0, 130.0, 1.4, 2.4, 0.20, 0.38, false, 60.0, 2.0, "drop")
			_add_ring(pos, 5.0, rad * 2.1, col, 0.24, 2.2, "ring")
		"shield":
			# 护盾：玻璃六边形碎片（青白晶体）
			_spawn_burst(pos, Color(0.72, 0.95, 1.0), 13, 70.0, 230.0, 1.8, 3.6, 0.34, 0.68, false, 70.0, 1.8, "shard")
			_spawn_burst(pos, Color(0.92, 0.99, 1.0), 5, 40.0, 140.0, 1.4, 2.4, 0.22, 0.42, true, 20.0, 2.0)
			_add_ring(pos, 6.0, 34.0, Color(0.45, 0.88, 1.0), 0.32, 3.0, "shield")
		"splitter":
			# 分裂菌：浓稠浆液团 + 分裂双环
			_spawn_burst(pos, col, 12, 35.0, 140.0, 2.0, 4.0, 0.34, 0.68, false, 110.0, 2.0, "glob")
			_spawn_burst(pos, accent, 6, 25.0, 100.0, 1.4, 2.8, 0.28, 0.52, false, 80.0, 2.0, "drop")
			_add_ring(pos + Vector2(-7.0, -1.5), 4.0, 26.0, col, 0.38, 2.6, "split")
			_add_ring(pos + Vector2(7.0, 1.5), 4.0, 24.0, accent, 0.34, 2.2, "split")
		"aerosol":
			# 气溶胶：水雾粉尘 + 小液滴
			_spawn_burst(pos, col.lightened(0.2), 10, 18.0, 85.0, 2.2, 4.0, 0.36, 0.75, false, -24.0, 1.3, "dust")
			_spawn_burst(pos, accent, 4, 35.0, 110.0, 1.4, 2.6, 0.26, 0.48, false, 50.0, 1.8, "drop")
			_add_ring(pos, 4.0, rad * 2.0, col, 0.26, 2.0, "ring")
		"phage":
			# 噬菌体：晶体晶壳碎片 + 少量尾丝感拖尾
			_spawn_burst(pos, accent, 9, 60.0, 200.0, 1.8, 3.4, 0.28, 0.56, false, 40.0, 1.8, "shard")
			_spawn_burst(pos, col, 5, 40.0, 150.0, 1.4, 2.6, 0.20, 0.40, true, 10.0, 2.0)
			_add_ring(pos, 5.0, 28.0, col, 0.30, 2.4, "ring")
		_:
			# 未知/兜底：轻量碎屑（不再用大通用爆炸）
			_spawn_burst(pos, col, 8, 45.0, 160.0, 1.6, 3.2, 0.26, 0.52, false, 40.0, 2.0, _debris_shape_for_kind(kind_name))
			_spawn_burst(pos, accent, 4, 30.0, 110.0, 1.2, 2.4, 0.22, 0.42, false, 20.0, 2.0)
			_add_ring(pos, 5.0, rad * 2.0, col, 0.28, 2.4, "ring")
	_add_floater(pos + Vector2(0.0, -14.0), "+%d" % reward, PALETTE.gold, 15, 0.75, -34.0, 0.0)


func _add_telegraph(pos: Vector2, radius: float, dur: float, col: Color) -> void:
	if _telegraphs.size() >= 16:
		_telegraphs.pop_front()
	_telegraphs.append({"pos": pos, "r": maxf(radius, 10.0), "t": 0.0, "dur": maxf(dur, 0.2), "col": col})


func _start_boss_fx(kind: String, pos: Vector2, col: Color, dim_dur: float, warp_dur: float) -> void:
	_boss_fx_kind = kind
	_boss_fx_pos = pos
	_boss_fx_col = col
	_boss_fx_dur = maxf(dim_dur, 0.05)
	_boss_fx_t = _boss_fx_dur
	_warp_dur = maxf(warp_dur, 0.05)
	_warp_t = _warp_dur
	_warp_pos = pos
	_warp_col = col


func _event_boss_skill(data: Dictionary) -> void:
	var skill: String = str(data.get("skill", ""))
	var pos: Vector2 = data.get("pos", Vector2.ZERO)
	if pos == Vector2.ZERO:
		pos = _exit_center(_get_map())
	# v14b：通用全屏荧光脉冲突显变体主色（无变体时保持品红 + 金）
	var bvkey: String = str(data.get("variant", ""))
	var bvdef: Dictionary = Data.boss_variant_def(bvkey) if bvkey != "" else {}
	var pulse_c1: Color = BOSS_PULSE_MAGENTA
	var pulse_c2: Color = BOSS_PULSE_GOLD
	if not bvdef.is_empty():
		var pv1 = bvdef.get("color", pulse_c1)
		var pv2 = bvdef.get("accent", pulse_c2)
		if pv1 is Color:
			pulse_c1 = pv1
		if pv2 is Color:
			pulse_c2 = pv2
	_add_ring(pos, 18.0, BOSS_PULSE_RADIUS, pulse_c1, 0.72, 6.0, "pulse")
	_add_ring(pos, 10.0, BOSS_PULSE_RADIUS - 90.0, pulse_c2, 0.58, 4.2, "pulse")
	match skill:
		"summon":
			# 打召唤：全屏轻压暗 + 落点前摇预警圈（0.65 秒）+ 能量聚拢
			var scol := Color(1.0, 0.52, 0.26)
			_start_boss_fx("summon", pos, scol, 0.42, 0.50)
			_add_telegraph(pos, 64.0, 0.65, scol)
			for k in range(3):
				var ang: float = _time * 0.6 + float(k) * TAU / 3.0
				_add_telegraph(pos + Vector2(cos(ang), sin(ang)) * 48.0, 17.0, 0.65, Color(1.0, 0.78, 0.42))
			_add_ring(pos, 10.0, 76.0, scol, 0.62, 5.0, "ring")
			_add_ring(pos, 6.0, 52.0, Color(1.0, 0.76, 0.36), 0.46, 3.2, "ring")
			_add_shake(SHAKE_BOSS_SUMMON_AMP, SHAKE_BOSS_SUMMON_DUR)
			_spawn_burst(pos, scol, 14, 40.0, 160.0, 1.8, 3.8, 0.32, 0.68, true, 30.0, 1.8)
			_spawn_burst(pos, Color(1.0, 0.85, 0.45), 7, 25.0, 100.0, 1.5, 2.8, 0.28, 0.58, false, 10.0, 1.6, "shard")
		"enrage":
			var ecol := Color(1.0, 0.28, 0.24)
			# 狂暴：更强全屏压暗/暗角脉冲 + 扭曲冲击波 + 残影感
			_start_boss_fx("enrage", pos, ecol, 0.55, 0.62)
			_add_ring(pos, 14.0, 126.0, ecol, 0.58, 6.5, "ring")
			_add_ring(pos, 8.0, 80.0, Color(1.0, 0.52, 0.26), 0.44, 3.8, "ring")
			_add_ring(pos, 6.0, 56.0, Color(1.0, 0.82, 0.45), 0.32, 3.4, "fill")
			_add_ring(pos, 22.0, 170.0, ecol, 0.62, 3.0, "warp")
			_add_shake(SHAKE_BOSS_ENRAGE_AMP, SHAKE_BOSS_ENRAGE_DUR)
			_alarm_t = maxf(_alarm_t, 0.65)
			_spawn_burst(pos, ecol, 18, 60.0, 240.0, 2.0, 4.6, 0.30, 0.68, true, 40.0, 1.8)
			_spawn_burst(pos, Color(1.0, 0.62, 0.30), 9, 30.0, 140.0, 1.6, 3.2, 0.30, 0.62, false, 20.0, 1.8, "shard")
		"shield_pulse":
			# v14b：重盾 Boss 护盾再生——冰青 + 变体 accent 双层聚能扩盾波环 + 12 颗环状星尘
			var sh_c := Color(0.56, 0.92, 1.0)
			var sh_a := Color(0.86, 0.99, 1.0)
			if not bvdef.is_empty():
				var sva2 = bvdef.get("accent", sh_a)
				if sva2 is Color:
					sh_a = sva2
			_add_ring(pos, 12.0, 88.0, sh_c, 0.56, 5.5, "shield")
			_add_ring(pos, 8.0, 66.0, sh_a, 0.48, 3.6, "ring")
			_add_ring(pos, 6.0, 46.0, sh_a.lerp(Color(1.0, 1.0, 1.0), 0.4), 0.34, 2.6, "fill")
			_spawn_ring_particles(pos, Color(0.62, 0.95, 1.0), 12, 14.0, 80.0, 180.0, 2.0, 3.4, 0.30, 0.55, "shard")
			_add_shake(3.0, 0.16)
			_add_floater(pos + Vector2(0.0, -34.0), "护盾再生!", sh_a, 20, 0.95, -34.0, 0.0)
		"death_burst":
			# v14b：增殖母体击破裂解——翠毒绿孢子爆裂双环 + 14 颗 dust/glob 荧光毒雾
			var dg_c := Color(0.30, 0.90, 0.56)
			var dg_a := Color(0.78, 1.0, 0.40)
			if not bvdef.is_empty():
				var dvc = bvdef.get("color", dg_c)
				var dva = bvdef.get("accent", dg_a)
				if dvc is Color:
					dg_c = dvc
				if dva is Color:
					dg_a = dva
			_add_ring(pos, 12.0, 78.0, dg_c, 0.55, 5.5, "split")
			_add_ring(pos, 8.0, 62.0, dg_a, 0.50, 4.0, "toxin")
			_spawn_burst(pos, dg_c, 8, 30.0, 130.0, 2.4, 4.4, 0.35, 0.75, false, -20.0, 1.4, "dust")
			_spawn_burst(pos, dg_a, 6, 35.0, 140.0, 2.2, 3.8, 0.30, 0.60, false, 90.0, 1.8, "glob")
			_add_shake(3.4, 0.18)
			_add_floater(pos + Vector2(0.0, -34.0), "母体裂解!", dg_a, 20, 0.95, -34.0, 0.0)
		_:
			pass


func _reset_fx() -> void:
	_particles.clear()
	_beams.clear()
	_rings.clear()
	_floaters.clear()
	_tower_mem.clear()
	_enemy_dirs.clear()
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
	# v5：重开/切场景淡入
	_fade_t = _fade_dur


func _add_shake(amp: float, dur: float) -> void:
	var remaining: float = maxf(0.0, _shake_dur - _shake_t)
	if remaining <= 0.02 or amp >= _shake_amp:
		_shake_amp = amp
		_shake_dur = dur
		_shake_t = 0.0


func _add_ring(pos: Vector2, r0: float, r1: float, col: Color, dur: float, width: float = 3.0, kind: String = "ring") -> void:
	if _rings.size() >= MAX_RINGS:
		_rings.pop_front()
	_rings.append({
		"pos": pos, "r0": r0, "r1": r1, "col": col,
		"t": 0.0, "dur": maxf(dur, 0.05), "w": width, "kind": kind,
	})


func _add_floater(pos: Vector2, text: String, col: Color, size: int = 16, dur: float = 0.7, vy: float = -36.0, vx: float = 0.0) -> void:
	if _floaters.size() >= MAX_FLOATERS:
		_floaters.pop_front()
	# v12d：按 (文本, 字号) 缓存字符串宽度，消除高频伤害数字每帧重复字体排版测量
	var base_tw: float = 0.0
	if _font != null:
		var twk: String = "%s|%d" % [text, size]
		if _tw_cache.has(twk):
			base_tw = float(_tw_cache[twk])
		else:
			if _tw_cache.size() >= 512:
				_tw_cache.clear()
			base_tw = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			_tw_cache[twk] = base_tw
	_floaters.append({
		"pos": pos, "text": text, "col": col, "size": size,
		"t": 0.0, "dur": maxf(dur, 0.1), "v": Vector2(vx, vy), "base_tw": base_tw,
	})


func _spawn_burst(pos: Vector2, col: Color, count: int, spd_min: float, spd_max: float, size_min: float, size_max: float, life_min: float, life_max: float, streak: bool = false, gravity: float = 0.0, damp: float = 2.0, shape: String = "") -> void:
	if col.a <= 0.0:
		col.a = 1.0
	for _i in range(count):
		if _particles.size() >= MAX_PARTICLES:
			break
		var ang: float = randf() * TAU
		var spd: float = randf_range(spd_min, spd_max)
		var lf: float = randf_range(life_min, life_max)
		_particles.append({
			"p": pos + Vector2(randf_range(-3.0, 3.0), randf_range(-3.0, 3.0)),
			"v": Vector2(cos(ang), sin(ang)) * spd,
			"life": lf, "max": lf,
			"size": randf_range(size_min, size_max),
			"col": col, "grav": gravity, "damp": damp, "streak": streak, "shape": shape,
		})


func _branch_color(type_key: String, branch: String) -> Color:
	match branch:
		"burst":
			return Color(0.55, 0.88, 1.0)
		"laser":
			return Color(0.55, 0.95, 1.0)
		"pool":
			return Color(0.72, 0.95, 0.32)
		"toxin":
			return Color(0.82, 0.96, 0.42)
		"storm":
			return Color(0.86, 0.62, 1.0)
		"weaken":
			return Color(1.0, 0.58, 0.84)
		"execute":
			return Color(1.0, 0.42, 0.42)
		"rail":
			return Color(0.62, 1.0, 0.86)
		"flame":
			return Color(1.0, 0.55, 0.22)
		"frost":
			return Color(0.62, 0.90, 1.0)
		"empower":
			return Color(1.0, 0.86, 0.42)
		"haste":
			return Color(0.42, 0.95, 0.66)
	var td: Dictionary = Data.TOWERS.get(type_key, {})
	var c = td.get("color", Color(0.6, 0.85, 1.0))
	return c if c is Color else Color(0.6, 0.85, 1.0)


# ══════════════════════════════════════════════════════════
# 地图辅助
# ══════════════════════════════════════════════════════════

func _get_map() -> Dictionary:
	return _map_layer.get_map()


func _map_accent(map: Dictionary) -> Color:
	return MapLayerScript.map_accent(map)


func _map_cell(map: Dictionary, key: String, fallback: Vector2i) -> Vector2i:
	return MapLayerScript.map_cell(map, key, fallback)


func _entry_center(map: Dictionary) -> Vector2:
	return MapLayerScript.entry_center(map)


func _exit_center(map: Dictionary) -> Vector2:
	return MapLayerScript.exit_center(map)


func _route_end_dir(map: Dictionary, at_exit: bool) -> Vector2:
	return _map_layer.route_end_dir(map, at_exit)


func _cell_hash(cell: Vector2i) -> int:
	return MapLayerScript.cell_hash(cell)


func _hashf(h: int, salt: float) -> float:
	return MapLayerScript.hashf(h, salt)


# ══════════════════════════════════════════════════════════
# 绘制主入口
# ══════════════════════════════════════════════════════════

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
	_prepare_preview_frame(state)
	var map: Dictionary = _get_map()
	var style: String = str(map.get("bg_style", "petri"))
	var theme: Dictionary = _map_layer.themes.get(style, _map_layer.themes["petri"])
	var accent: Color = _map_accent(map)

	# v5：切换地图（场景）时触发淡入过渡（与重开事件共用计时）
	var map_key: String = _map_art_key(map, style)
	if _last_map_key == "":
		_last_map_key = map_key
		_fade_t = maxf(_fade_t, _fade_dur)
	elif map_key != _last_map_key:
		_last_map_key = map_key
		_fade_t = maxf(_fade_t, _fade_dur)

	# ① 背景（不随震动）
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
	_draw_rings()
	_draw_beams()
	_draw_particles()
	_draw_floaters()

	# ③ 屏幕层（不随震动）
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_preview_layer.draw_preview(state)
	_draw_overlays(state)
	# v8：加法层随主画面淡入同步透明（避免在淡入遮罩之上过亮）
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


func _with_a(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


# ══════════════════════════════════════════════════════════
# 主题背景（转发 AssetCache / MapLayer）
# ══════════════════════════════════════════════════════════

func _map_art_key(map: Dictionary, style: String) -> String:
	return AssetCacheScript.map_art_key(map, style)


func _bg_texture_for(key: String) -> Texture2D:
	return _assets.bg_texture_for(key, _bg_tex_override_enabled, _bg_tex_override)


func _cover_src_rect(tex_size: Vector2, dst_size: Vector2) -> Rect2:
	return AssetCacheScript.cover_src_rect(tex_size, dst_size)


func _map_veil_alpha(key: String) -> float:
	return AssetCacheScript.map_veil_alpha(key)


# ══════════════════════════════════════════════════════════
# 防御塔与病原体（转发 TowerLayer / EnemyLayer）
# ══════════════════════════════════════════════════════════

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


# ══════════════════════════════════════════════════════════
# 特效绘制
# ══════════════════════════════════════════════════════════

func _draw_rings() -> void:
	if _rings.is_empty():
		return
	# v12d：全部冲击波环（含大半径 pulse/warp/splash）通过锐利 AA 带状圆环合并为 1 DC
	_batch_begin()
	for rg in _rings:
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
				_batch_disc(pos, rad, Color(c.r, c.g, c.b, a * 0.16))
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_main, maxf(1.2, w * (1.0 - 0.65 * k)), Color(c.r, c.g, c.b, a * 0.9))
				_batch_ring_ribbon(pos, rad * 0.72, 0.0, TAU, seg_sub, maxf(1.0, w * 0.5 * (1.0 - k)), Color(1.0, 0.95, 0.85, a * 0.5))
			"toxin":
				var cl: Color = c.lightened(0.3)
				_batch_disc(pos, rad, Color(c.r, c.g, c.b, a * 0.14))
				_batch_disc(pos, rad * 0.66, Color(c.r, c.g, c.b, a * 0.12))
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.2, w * 0.5 * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.55))
				_batch_ring_ribbon(pos, rad * 0.6, _time * 1.5, _time * 1.5 + PI * 1.2, 10, maxf(1.0, w * 0.35), Color(cl.r, cl.g, cl.b, a * 0.45))
			"shield":
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(2.0, w * 1.8 * (1.0 - k)), Color(c.r, c.g, c.b, a * 0.22))
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.4, w * (1.0 - 0.5 * k)), Color(0.85, 0.98, 1.0, a * 0.9))
				var srad: float = 3.2 * (1.0 - 0.5 * k)
				var scol := Color(0.9, 0.99, 1.0, a * 0.9)
				for i in range(6):
					var sa: float = float(i) * TAU / 6.0 + k * 1.2
					_batch_disc(pos + Vector2(cos(sa), sin(sa)) * rad, srad, scol)
			"split":
				_batch_disc(pos, rad, Color(c.r, c.g, c.b, a * 0.14))
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.2, w * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.85))
				_batch_ring_ribbon(pos, rad * 0.7, 0.0, TAU, 14, maxf(1.0, w * 0.5), Color(1.0, 1.0, 0.9, a * 0.5))
			"fill":
				_batch_disc(pos, rad, Color(c.r, c.g, c.b, a * 0.30))
			"warp":
				var wob: float = sin(k * PI)
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_main, maxf(1.2, w * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.42))
				_batch_ring_ribbon(pos + Vector2(3.0 * wob, -2.0 * wob), rad * 0.92, 0.0, TAU, seg_sub, maxf(1.0, w * 0.8), Color(c.r, c.g, c.b, a * 0.30))
				_batch_ring_ribbon(pos - Vector2(3.0 * wob, -2.0 * wob), rad * 1.06, 0.0, TAU, seg_sub, maxf(1.0, w * 0.7), Color(1.0, 0.82, 0.62, a * 0.26))
			"pulse":
				_batch_disc(pos, rad, Color(c.r, c.g, c.b, a * 0.045))
				_batch_ring_ribbon(pos, rad, 0.0, TAU, 44, maxf(1.6, w * (1.0 - 0.55 * k)), Color(c.r, c.g, c.b, a * 0.42))
				_batch_ring_ribbon(pos, rad * 0.90, 0.0, TAU, 36, maxf(1.0, w * 0.5 * (1.0 - 0.4 * k)), Color(c.r, c.g, c.b, a * 0.22))
			"combo":
				_batch_disc(pos, rad, Color(c.r, c.g, c.b, a * 0.10))
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_main, maxf(1.4, w * (1.0 - 0.5 * k)), Color(c.r, c.g, c.b, a * 0.85))
				_batch_ring_ribbon(pos, rad * 0.78, 0.0, TAU, seg_sub, maxf(1.0, w * 0.4 * (1.0 - 0.5 * k)), Color(1.0, 1.0, 1.0, a * 0.35))
			_:
				_batch_ring_ribbon(pos, rad, 0.0, TAU, seg_sub, maxf(1.0, w * (1.0 - 0.55 * k) + 0.4), Color(c.r, c.g, c.b, a))
	_batch_flush()


func _draw_beams() -> void:
	# v14：全 12 分支专属攻击特效（弹头/流光/星花/双螺旋/马赫锥/加速环/免疫 Y 标记等），全部写入同一图集合批
	var dense_beams: bool = _beams.size() > 36
	_batch_begin()
	for b in _beams:
		var dur: float = maxf(float(b["dur"]), 0.01)
		var k: float = clampf(float(b["t"]) / dur, 0.0, 1.0)
		var col: Color = b["col"]
		var branch: String = str(b.get("branch", ""))
		var shape: String = str(b.get("shape", "single"))
		var from: Vector2 = b["from"]
		var targets: Array = b["targets"]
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
				var muzzle: Vector2 = from + dir * minf(16.0, dist * 0.35) if dist > 4.0 else from
				# 高能聚焦光柱（外晕/主体/白芯）
				_batch_line(muzzle, p, 14.0, Color(0.45, 0.90, 1.0, 0.20 * a))
				_batch_line(muzzle, p, 7.0, Color(0.62, 0.96, 1.0, 0.85 * a))
				_batch_line(muzzle, p, 2.6, Color(1.0, 1.0, 1.0, 0.95 * a))
				# 炮口聚焦光圈 + 亮核
				_batch_disc(muzzle, 7.0 + 4.0 * a, Color(0.62, 0.96, 1.0, 0.50 * a))
				_batch_ring(muzzle, 9.0 + 5.0 * a, Color(0.80, 0.98, 1.0, 0.65 * a), true)
				_batch_disc(muzzle, 3.0, Color(1.0, 1.0, 1.0, 0.75 * a))
				# 缠绕能量丝（高并发时省略次级装饰）
				if not dense_beams:
					var seed_l: float = float(int(b.get("seed", 0)) % 11)
					var prev_h: Vector2 = muzzle
					for s in range(1, 7):
						var f: float = float(s) / 6.0
						var bp: Vector2 = muzzle.lerp(p, f)
						var offs: float = sin(_time * 28.0 + f * 12.0 + seed_l) * sin(f * PI) * 8.0
						var hp: Vector2 = bp + perp * offs
						if s > 1:
							_batch_line(prev_h, hp, 1.8, Color(0.72, 0.98, 1.0, 0.62 * a))
						prev_h = hp
				# 末端旋转炽热十字星花 + 扩张焦灼环
				_batch_ring(p, 9.0 + 8.0 * k, Color(0.75, 0.98, 1.0, 0.60 * a), true)
				_batch_disc(p, 11.0 + 6.0 * k, Color(0.62, 0.96, 1.0, 0.32 * a))
				_batch_disc(p, 5.0, Color(1.0, 1.0, 1.0, 0.78 * a))
				var rot_l: float = _time * 5.0 + k * 3.0
				var cs: float = 8.0 + 5.0 * k
				var star_c := Color(1.0, 0.98, 0.86, 0.88 * a)
				for q in range(2):
					var ra: float = rot_l + float(q) * PI * 0.5 + PI * 0.25
					var rdir := Vector2(cos(ra), sin(ra))
					_batch_diamond(p + rdir * (cs * 0.55), rdir, cs, 2.0, star_c)
					_batch_diamond(p - rdir * (cs * 0.55), -rdir, cs, 2.0, star_c)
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
				var muzzle: Vector2 = from + dir * minf(16.0, dist * 0.35) if dist > 4.0 else from
				# 3 级电磁加速环（14/28/44px；高并发时仅保留 1 枚）
				if dense_beams:
					if dist > 28.0:
						var cp0: Vector2 = from + dir * 28.0
						var rq0: float = 12.0 + 10.0 * k
						var eq0: float = 3.0 + 2.0 * k
						var cq0 := Color(0.70, 1.0, 0.88, 0.55 * a)
						_batch_line(cp0 + perp * rq0, cp0 + dir * eq0, 2.2, cq0)
						_batch_line(cp0 + perp * rq0, cp0 - dir * eq0, 2.2, cq0)
						_batch_line(cp0 - perp * rq0, cp0 + dir * eq0, 2.2, cq0)
						_batch_line(cp0 - perp * rq0, cp0 - dir * eq0, 2.2, cq0)
				else:
					for q in range(3):
						var dq: float = 14.0 * float(q + 1)
						if dq >= dist:
							continue
						var cp: Vector2 = from + dir * dq
						var rq: float = (11.0 + 2.0 * float(q)) * (1.0 + 1.4 * k)
						var eq: float = 2.8 + 2.0 * k
						var cq := Color(0.70, 1.0, 0.88, (0.72 - 0.16 * float(q)) * a)
						_batch_line(cp + perp * rq, cp + dir * eq, 2.2, cq)
						_batch_line(cp + perp * rq, cp - dir * eq, 2.2, cq)
						_batch_line(cp - perp * rq, cp + dir * eq, 2.2, cq)
						_batch_line(cp - perp * rq, cp - dir * eq, 2.2, cq)
						_batch_disc(cp + perp * rq, 2.0, Color(0.86, 1.0, 0.94, 0.75 * a))
						_batch_disc(cp - perp * rq, 2.0, Color(0.86, 1.0, 0.94, 0.75 * a))
				# 双轨高压电浆 + 白热中芯
				_batch_line(muzzle, p, 24.0 * (0.5 + 0.5 * a), Color(0.45, 1.0, 0.75, 0.16 * a))
				_batch_line(muzzle + perp * 4.2, p + perp * 4.2, 3.6, _with_a(rc, 0.82 * a))
				_batch_line(muzzle - perp * 4.2, p - perp * 4.2, 3.6, _with_a(rc, 0.82 * a))
				_batch_line(muzzle, muzzle.lerp(p, 0.4), 5.0, _with_a(rc.lightened(0.25), 0.42 * a))
				_batch_line(muzzle, p, 2.4, Color(1.0, 1.0, 1.0, 0.95 * a))
				_batch_line(muzzle, muzzle.lerp(p, 0.35), 12.0, _with_a(rc, 0.35 * a))
				_batch_disc(muzzle, 3.0 + 10.0 * a, _with_a(rc, 0.60 * a))
				# 命中冲击环 + 4 向贯穿爆裂星芒
				_batch_disc(p, 11.0 + 10.0 * k, _with_a(rc.lightened(0.3), 0.75 * a))
				_batch_ring(p, 16.0 + 22.0 * k, _with_a(rc, 0.62 * a), true)
				_batch_ring(muzzle, 10.0 + 14.0 * k, _with_a(rc, 0.50 * a), true)
				var blen: float = 12.0 + 16.0 * k
				var rc_hot := Color(0.84, 1.0, 0.94, 0.88 * a)
				for q in range(4):
					var ba: float = float(q) * PI * 0.5 + 0.3
					var bdv := Vector2(cos(ba), sin(ba))
					_batch_diamond(p + bdv * (blen * 0.85), bdv, blen, 2.8, rc_hot)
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
				var muzzle: Vector2 = from + dir * minf(16.0, dist * 0.35) if dist > 4.0 else from
				# 超高速穿甲光针
				_batch_line(muzzle, p, 16.0 * (0.4 + 0.6 * a), _with_a(sc, 0.16 * a))
				_batch_line(muzzle, p, 4.2, _with_a(sc.lightened(0.25), 0.90 * a))
				_batch_line(muzzle, p, 1.7, Color(1.0, 1.0, 1.0, 0.95 * a))
				_batch_line(muzzle + perp * 5.0, p + perp * 5.0, 1.2, _with_a(sc, 0.35 * a))
				_batch_line(muzzle - perp * 5.0, p - perp * 5.0, 1.2, _with_a(sc, 0.35 * a))
				# 音爆马赫锥环（28% / 62%，高并发时省略）
				if not dense_beams:
					var mcol_q := _with_a(sc.lightened(0.35), 0.55 * a)
					for q in range(2):
						var fq: float = 0.28 if q == 0 else 0.62
						var mq: Vector2 = muzzle.lerp(p, fq)
						var rr: float = (10.0 + 16.0 * k) * (0.72 + 0.28 * float(q) + 0.35 * float(q) * k)
						_batch_line(mq - dir * 5.0, mq + perp * rr + dir * 4.0, 2.0, mcol_q)
						_batch_line(mq - dir * 5.0, mq - perp * rr + dir * 4.0, 2.0, mcol_q)
						_batch_disc(mq, 2.2, Color(1.0, 1.0, 1.0, 0.60 * a))
				# 炮口 + 命中锁定准星
				_batch_disc(muzzle, 2.0 + 9.0 * a, _with_a(sc.lightened(0.3), 0.60 * a))
				_batch_disc(p, 10.0 + 8.0 * k, _with_a(sc.lightened(0.4), 0.70 * a))
				_batch_ring(p, 14.0 + 16.0 * k, _with_a(sc.lightened(0.3), 0.60 * a), true)
				var r_lock: float = 18.0 + 10.0 * k
				var rot_s: float = _time * 2.5 + 0.4
				for q in range(4):
					var la: float = rot_s + float(q) * PI * 0.5
					var ldv := Vector2(cos(la), sin(la))
					_batch_line(p + ldv * r_lock, p + ldv * (r_lock + 7.0), 2.0, _with_a(sc.lightened(0.35), 0.85 * a))
				if branch == "execute":
					# 绯红-琥珀金双色 + 交叉斩击双锐利菱刃 + 收缩红金锁定四角框
					var gold_c := Color(1.0, 0.80, 0.34)
					_batch_line(muzzle, p, 2.0, Color(gold_c.r, gold_c.g, gold_c.b, 0.75 * a))
					var slash_len: float = 26.0 + 16.0 * k
					_batch_diamond(p, dir.rotated(0.6), slash_len, 4.2, Color(1.0, 0.36, 0.40, 0.90 * a))
					_batch_diamond(p, dir.rotated(-0.6), slash_len, 4.2, Color(gold_c.r, gold_c.g, gold_c.b, 0.90 * a))
					_batch_diamond(p, dir.rotated(0.6), slash_len * 0.55, 1.6, Color(1.0, 1.0, 0.95, 0.90 * a))
					var box_r: float = lerpf(26.0, 12.0, k)
					for q in range(4):
						var sx: float = 1.0 if (q == 0 or q == 3) else -1.0
						var sy: float = -1.0 if q < 2 else 1.0
						var corner: Vector2 = p + Vector2(sx * box_r, sy * box_r)
						_batch_line(corner, corner - Vector2(sx * 6.0, 0.0), 2.0, Color(gold_c.r, gold_c.g, gold_c.b, 0.85 * a))
						_batch_line(corner, corner - Vector2(0.0, sy * 6.0), 2.0, Color(1.0, 0.38, 0.42, 0.85 * a))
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
				var seed_i: float = float(int(b["seed"]) % 7)
				var t0: Vector2 = targets[0]
				var d0: Vector2 = t0 - from
				var d0l: float = d0.length()
				var start_c: Vector2 = from
				if d0l > 4.0:
					start_c = from + d0 / d0l * minf(16.0, d0l * 0.35)
				# 主锯齿电弧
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
							var jitter: float = sin(_time * 70.0 + float(s) * 2.3 + float(i) * 1.7 + seed_i) * 7.5 * wm
							pts.append(prev + seg * f + sp * jitter)
					pts.append(tv)
					prev = tv
				_batch_polyline(pts, 10.0 * wm, _with_a(cc, 0.22 * a))
				_batch_polyline(pts, 4.0 * wm, _with_a(cc.lightened(0.2), 0.85 * a))
				_batch_polyline(pts, 1.6 * wm, Color(1.0, 0.95, 1.0, 0.90 * a))
				# 低透明度错相位副电花（高并发时省略）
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
								var j2: float = sin(_time * 58.0 + float(s) * 2.7 + float(i) * 1.9 + seed_i * 0.7 + 2.1) * 6.0 * wm
								var pc2: Vector2 = prev2 + seg2 * f2 + sp2 * j2
								_batch_line(pp2, pc2, 1.4, sub_c)
								pp2 = pc2
							_batch_line(pp2, tv2, 1.4, sub_c)
						prev2 = tv2
				# 节点标记 / 虚弱破防光珠与收缩菱形框
				var prev_n: Vector2 = start_c
				var rot_y: float = _time * 3.0 + k * 4.0
				for i in range(targets.size()):
					var tp: Vector2 = targets[i]
					if branch == "weaken":
						var bead_f: float = clampf(k * 1.6 - float(i) * 0.12, 0.0, 1.0)
						var bead: Vector2 = prev_n.lerp(tp, bead_f)
						_batch_disc(bead, 5.5, _with_a(cc.lightened(0.25), 0.40 * a))
						_batch_disc(bead, 3.0, Color(1.0, 0.96, 1.0, 0.95 * a))
						_batch_disc(tp, 6.0, _with_a(cc, 0.30 * a))
						var rr2: float = lerpf(16.0, 8.0, k)
						var wc := Color(1.0, 0.66, 0.90, 0.85 * a)
						_batch_line(tp + Vector2(rr2, 0.0), tp + Vector2(0.0, rr2), 2.0, wc)
						_batch_line(tp + Vector2(0.0, rr2), tp + Vector2(-rr2, 0.0), 2.0, wc)
						_batch_line(tp + Vector2(-rr2, 0.0), tp + Vector2(0.0, -rr2), 2.0, wc)
						_batch_line(tp + Vector2(0.0, -rr2), tp + Vector2(rr2, 0.0), 2.0, wc)
						_batch_disc(tp, 2.6, Color(1.0, 0.94, 1.0, 0.90 * a))
					else:
						_batch_disc(tp, 8.0, _with_a(cc, 0.35 * a))
						_batch_disc(tp, 4.0, _with_a(cc.lightened(0.4), a))
						# 免疫抗体 Y 形三叉荧光标记（旋转）
						for q in range(3):
							var ya: float = rot_y + float(q) * TAU / 3.0
							var ydv := Vector2(cos(ya), sin(ya))
							_batch_line(tp + ydv * 4.0, tp + ydv * 10.5, 1.8, Color(1.0, 0.98, 0.90, 0.85 * a))
							_batch_disc(tp + ydv * 11.0, 1.6, _with_a(cc.lightened(0.45), 0.90 * a))
					prev_n = tp
			"splash":
				var a: float = 1.0 - k * k
				var p0: Vector2 = targets[0]
				var dist: float = from.distance_to(p0)
				var dir_s: Vector2 = (p0 - from) / dist if dist > 0.001 else Vector2.RIGHT
				var m_off_s: float = minf(16.0, dist * 0.35) if dist > 4.0 else 0.0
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
				# 地面投影（高度越高越小越淡）
				var ground_p: Vector2 = from.lerp(p0, k)
				var hgt: float = sin(k * PI)
				var sh_r: float = 9.0 - 3.5 * hgt
				_batch_ellipse(ground_p, sh_r, sh_r * 0.42, Color(0.0, 0.01, 0.03, (0.34 - 0.16 * hgt) * a))
				# 3 颗落后渐小的尾滴
				for t_i in range(3):
					var kk_t: float = maxf(0.0, k - 0.06 * float(t_i + 1))
					if kk_t <= 0.0:
						continue
					var tp_d: Vector2 = src_s.lerp(p0, kk_t) + Vector2(0.0, -sin(kk_t * PI) * arc_h)
					var dr: float = 4.6 - 0.9 * float(t_i)
					_batch_disc(tp_d, dr + 1.6, _with_a(bc, 0.24 * a))
					_batch_disc(tp_d, dr, _with_a(bc.lightened(0.15), 0.75 * a))
				# 分支专属：腐蚀池酸绿核+冒泡 / 毒雾外晕+旋转双毒云团
				if branch == "toxin":
					_batch_disc(cur, 13.0, _with_a(bc, 0.16 * a))
					var rot_t: float = _time * 5.0 + k * 6.0
					for q in range(2):
						var da: float = rot_t + float(q) * PI
						var cp_t: Vector2 = cur + Vector2(cos(da), sin(da)) * 7.0
						_batch_disc(cp_t, 5.5, _with_a(bc.lightened(0.2), 0.34 * a))
						_batch_disc(cp_t, 2.6, Color(1.0, 1.0, 0.85, 0.50 * a))
				elif branch == "pool":
					_batch_ring(cur + Vector2(-3.0, 2.0), 3.2 + 2.0 * sin(_time * 18.0), Color(0.86, 1.0, 0.52, 0.55 * a), true)
					_batch_disc(cur + Vector2(-2.0, 1.0), 2.0, Color(0.90, 1.0, 0.60, 0.70 * a))
				# 立体抛物线弹体
				_batch_line(prev, cur, 9.0, _with_a(bc, 0.35 * a))
				_batch_line(prev, cur, 4.5, _with_a(bc.lightened(0.25), 0.85 * a))
				_batch_disc(cur, 9.0, _with_a(bc, 0.30 * a))
				_batch_disc(cur, 5.5, _with_a(bc.lightened(0.2), a))
				_batch_disc(cur + Vector2(-1.5, -1.5), 2.2, Color(1.0, 1.0, 0.9, 0.8 * a))
				# 落地溅射水花（4 条斜上飞溅短液线）
				if k > 0.78:
					var kk2: float = (k - 0.78) / 0.22
					_batch_disc(p0, 8.0 + 14.0 * kk2, _with_a(bc.lightened(0.3), 0.4 * (1.0 - kk2)))
					for q in range(4):
						var ang_f: float = -PI * 0.5 + (float(q) - 1.5) * 0.55
						var fdir := Vector2(cos(ang_f), sin(ang_f))
						var rad0: float = 6.0 + 14.0 * kk2
						var rad1: float = rad0 + 7.0 + 4.0 * kk2
						var fa_s: float = 0.75 * (1.0 - kk2 * 0.7) * a
						_batch_line(p0 + fdir * rad0, p0 + fdir * rad1, 2.4, _with_a(bc.lightened(0.25), fa_s))
						_batch_disc(p0 + fdir * rad1, 2.0, _with_a(bc.lightened(0.35), fa_s + 0.08))
			"cone":
				var p: Vector2 = targets[0]
				var diff: Vector2 = p - from
				var clen: float = diff.length()
				if clen < 1.0:
					continue
				_batch_cone_fx(from, diff.angle(), deg_to_rad(float(b.get("cone_deg", 60.0)) * 0.5), clen, branch, k, int(b["seed"]), dense_beams)
			"single":
				var p: Vector2 = targets[0]
				var diff: Vector2 = p - from
				var dist: float = diff.length()
				var dir: Vector2 = diff / dist if dist > 0.001 else Vector2.RIGHT
				var perp := Vector2(-dir.y, dir.x)
				var m_off: float = minf(16.0, dist * 0.35) if dist > 4.0 else 0.0
				var muzzle: Vector2 = from + dir * m_off
				var flen: float = maxf(dist - m_off, 1.0)
				var burst: int = clampi(int(b.get("burst", 1)), 1, 5)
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
						_batch_line(tail, head, 7.0, _with_a(col, 0.26 * ai))
						_batch_line(tail, head, 2.6, _with_a(col.lightened(0.35), 0.85 * ai))
						_batch_line(tail.lerp(head, 0.4), head, 1.2, Color(1.0, 1.0, 1.0, 0.80 * ai))
						_batch_diamond(head, dir, 7.5, 3.0, _with_a(col.lightened(0.25), 0.95 * ai))
						_batch_diamond(head, dir, 4.2, 1.5, Color(1.0, 1.0, 1.0, 0.92 * ai))
						_batch_disc(head, 4.6, _with_a(col.lightened(0.4), 0.40 * ai))
						_batch_disc(muzzle, 5.5, _with_a(col.lightened(0.35), 0.30 * ai * (1.0 - head_k * 0.7)))
						if head_k >= 0.85:
							var hk: float = clampf((head_k - 0.85) / 0.15, 0.0, 1.0)
							_batch_disc(p, 6.0 + 6.0 * hk, _with_a(col.lightened(0.4), 0.45 * ai))
							_batch_diamond(p, dir, 9.0 + 4.0 * hk, 2.2, Color(1.0, 1.0, 1.0, 0.85 * ai))
							_batch_diamond(p, perp, 7.0 + 4.0 * hk, 2.0, _with_a(col.lightened(0.35), 0.85 * ai))
				else:
					var raw_s: float = k * 1.45
					var ai_s: float = clampf(1.0 - maxf(0.0, raw_s - 1.0) / 0.45, 0.0, 1.0)
					if raw_s > 0.0 and ai_s > 0.01:
						var head_k: float = minf(1.0, raw_s)
						var tail_k: float = maxf(0.0, head_k - 0.42)
						var head: Vector2 = muzzle + dir * (flen * head_k)
						var tail: Vector2 = muzzle + dir * (flen * tail_k)
						_batch_line(tail, head, 7.0, _with_a(col, 0.26 * ai_s))
						_batch_line(tail, head, 2.6, _with_a(col.lightened(0.35), 0.85 * ai_s))
						_batch_line(tail.lerp(head, 0.4), head, 1.2, Color(1.0, 1.0, 1.0, 0.80 * ai_s))
						_batch_diamond(head, dir, 7.5, 3.0, _with_a(col.lightened(0.25), 0.95 * ai_s))
						_batch_diamond(head, dir, 4.2, 1.5, Color(1.0, 1.0, 1.0, 0.92 * ai_s))
						_batch_disc(head, 4.6, _with_a(col.lightened(0.4), 0.40 * ai_s))
						_batch_disc(muzzle, 5.5, _with_a(col.lightened(0.35), 0.30 * ai_s * (1.0 - head_k * 0.7)))
						if head_k >= 0.85:
							var hk2: float = clampf((head_k - 0.85) / 0.15, 0.0, 1.0)
							_batch_disc(p, 6.0 + 6.0 * hk2, _with_a(col.lightened(0.4), 0.45 * ai_s))
							_batch_diamond(p, dir, 9.0 + 4.0 * hk2, 2.2, Color(1.0, 1.0, 1.0, 0.85 * ai_s))
							_batch_diamond(p, perp, 7.0 + 4.0 * hk2, 2.0, _with_a(col.lightened(0.35), 0.85 * ai_s))
			_:
				var a: float = 1.0 - k
				for tv in targets:
					var tp: Vector2 = tv
					_batch_line(from, tp, 2.5, _with_a(col, a))
	_batch_flush()


func _sector_pts(center: Vector2, ang: float, half: float, radius: float, steps: int = 10) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.append(center)
	for i in range(steps + 1):
		var a: float = ang - half + (2.0 * half) * float(i) / float(steps)
		out.append(center + Vector2(cos(a), sin(a)) * radius)
	return out


func _batch_cone_fx(from: Vector2, ang: float, half: float, length: float, branch: String, k: float, seed_i: int, dense: bool = false) -> void:
	var a: float = (1.0 - k) * (1.0 - 0.35 * k)
	var grow: float = 1.0 - pow(1.0 - minf(k * 2.2, 1.0), 3.0)
	var rad: float = length * (0.42 + 0.58 * grow)
	var fwd := Vector2(cos(ang), sin(ang))
	match branch:
		"flame":
			var c_out := Color(1.0, 0.30, 0.10)
			var c_mid := Color(1.0, 0.58, 0.20)
			var c_in := Color(1.0, 0.88, 0.46)
			_batch_poly(_sector_pts(from, ang, half, rad, 12), Color(c_out.r, c_out.g, c_out.b, 0.20 * a))
			_batch_poly(_sector_pts(from, ang, half * 0.86, rad * 0.84, 10), Color(c_mid.r, c_mid.g, c_mid.b, 0.24 * a))
			_batch_poly(_sector_pts(from, ang, half * 0.66, rad * 0.60, 8), Color(c_in.r, c_in.g, c_in.b, 0.30 * a))
			_batch_ring_ribbon(from, rad * 0.96, ang - half, ang + half, 14, 3.0, Color(c_out.r, c_out.g, c_out.b, 0.55 * a))
			# 滚烫前锋弧（亮橙白外缘）
			_batch_ring_ribbon(from, rad * 0.99, ang - half * 0.96, ang + half * 0.96, 14, 1.8, Color(1.0, 0.86, 0.55, 0.55 * a))
			# 拉长菱形火舌（沿径向前冲，替代呆板直线）
			var flame_n: int = 5 if dense else 7
			for i in range(flame_n):
				var f: float = float(i) / float(maxi(flame_n - 1, 1))
				var ra: float = ang - half * 0.82 + half * 1.64 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var rl: float = rad * (0.68 + 0.28 * sin(_time * 17.0 + float(i) * 1.3 + float(seed_i) * 0.7))
				var r0: float = 9.0 + 3.0 * float(i % 2)
				var rseg: float = rl - r0
				if rseg > 2.0:
					var fsw: float = 2.6 + 1.2 * sin(_time * 19.0 + float(i) * 1.9)
					_batch_diamond(from + rdv * (r0 + rseg * 0.55), rdv, rseg * 0.55, fsw, Color(1.0, 0.56, 0.18, 0.74 * a))
					_batch_diamond(from + rdv * (r0 + rseg * 0.45), rdv, rseg * 0.32, fsw * 0.52, Color(1.0, 0.90, 0.52, 0.72 * a))
			# 炮口炽热火球核
			_batch_disc(from + fwd * 12.0, 9.0 + 5.0 * a, Color(1.0, 0.60, 0.22, 0.50 * a))
			_batch_disc(from + fwd * 12.0, 5.5 + 3.0 * a, Color(1.0, 0.88, 0.50, 0.72 * a))
			_batch_disc(from + fwd * 12.0, 2.8, Color(1.0, 0.98, 0.88, 0.9 * a))
		"frost":
			var f_out := Color(0.48, 0.82, 1.0)
			var f_mid := Color(0.74, 0.93, 1.0)
			var f_in := Color(0.95, 1.0, 1.0)
			_batch_poly(_sector_pts(from, ang, half, rad, 12), Color(f_out.r, f_out.g, f_out.b, 0.17 * a))
			_batch_poly(_sector_pts(from, ang, half * 0.86, rad * 0.84, 10), Color(f_mid.r, f_mid.g, f_mid.b, 0.21 * a))
			_batch_poly(_sector_pts(from, ang, half * 0.64, rad * 0.58, 8), Color(f_in.r, f_in.g, f_in.b, 0.26 * a))
			_batch_ring_ribbon(from, rad * 0.96, ang - half, ang + half, 14, 2.6, Color(f_out.r, f_out.g, f_out.b, 0.62 * a))
			_batch_ring_ribbon(from, rad * 0.99, ang - half * 0.94, ang + half * 0.94, 14, 1.6, Color(0.94, 0.99, 1.0, 0.48 * a))
			var fl_n: int = 4 if dense else 7
			for i in range(fl_n):
				var f: float = float(i) / float(maxi(fl_n - 1, 1))
				var ra: float = ang - half * 0.86 + half * 1.72 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var rl: float = rad * (0.72 + 0.24 * sin(_time * 15.0 + float(i) * 1.7 + float(seed_i)))
				_batch_line(from + rdv * 10.0, from + rdv * rl, 1.8, Color(0.86, 0.98, 1.0, 0.55 * a))
			# 6 芒晶莹冰晶雪花
			var snow_n: int = 3 if dense else 4
			for i in range(snow_n):
				var ha: float = ang + (float(i) / 3.0 - 0.5) * half * 1.45
				var hd: float = rad * (0.46 + 0.42 * fposmod(float(i) * 0.37 + float(seed_i) * 0.13, 1.0))
				var hp: Vector2 = from + Vector2(cos(ha), sin(ha)) * hd + Vector2(sin(_time * 3.0 + float(i)) * 3.0, cos(_time * 2.6 + float(i)) * 2.0)
				var hs: float = 3.6 + 1.0 * sin(_time * 8.0 + float(i) * 1.3)
				for q in range(3):
					var sa: float = float(q) * PI / 3.0 + _time * 0.8 + float(i) * 0.4
					var sdv := Vector2(cos(sa), sin(sa))
					_batch_line(hp - sdv * hs, hp + sdv * hs, 1.5, Color(0.95, 1.0, 1.0, 0.85 * a))
				_batch_disc(hp, 1.7, Color(0.92, 0.99, 1.0, 0.90 * a))
			# 沿径向刺出的锐利冰棱尖刺
			var spike_n: int = 3 if dense else 5
			for i in range(spike_n):
				var sa2: float = ang + (float(i) / float(maxi(spike_n - 1, 1)) - 0.5) * half * 1.5
				var sdv2 := Vector2(cos(sa2), sin(sa2))
				var slen: float = rad * (0.44 + 0.34 * fposmod(float(i) * 0.29 + float(seed_i) * 0.11, 1.0))
				_batch_diamond(from + sdv2 * slen, sdv2, 10.0 + 5.0 * a, 2.4, Color(0.86, 0.98, 1.0, 0.76 * a))
				_batch_diamond(from + sdv2 * slen, sdv2, 6.0 + 3.0 * a, 1.2, Color(1.0, 1.0, 1.0, 0.80 * a))
			_batch_disc(from + fwd * 12.0, 6.5 + 3.0 * a, Color(0.80, 0.96, 1.0, 0.50 * a))
		_:
			var n_col := Color(1.0, 0.52, 0.62)
			var n_acc := Color(1.0, 0.86, 0.90)
			_batch_poly(_sector_pts(from, ang, half, rad, 12), Color(n_col.r, n_col.g, n_col.b, 0.15 * a))
			_batch_poly(_sector_pts(from, ang, half * 0.82, rad * 0.78, 10), Color(n_acc.r, n_acc.g, n_acc.b, 0.16 * a))
			_batch_ring_ribbon(from, rad * 0.96, ang - half, ang + half, 12, 2.2, Color(n_col.r, n_col.g, n_col.b, 0.45 * a))
			_batch_ring_ribbon(from, rad * 0.99, ang - half * 0.92, ang + half * 0.92, 12, 1.6, Color(1.0, 0.88, 0.92, 0.50 * a))
			var n_sp: int = 5 if dense else 8
			for i in range(n_sp):
				var f: float = (float(i) + 0.5) / float(n_sp)
				var ra: float = ang - half * 0.86 + half * 1.72 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var dist: float = rad * (0.55 + 0.42 * fposmod(float(i) * 0.37 + float(seed_i) * 0.17, 1.0))
				var pp: Vector2 = from + rdv * dist
				_batch_diamond(pp, rdv, 8.5 + 2.0 * sin(_time * 20.0 + float(i)), 2.2, Color(n_acc.r, n_acc.g, n_acc.b, 0.85 * a))
				_batch_disc(pp - rdv * 3.0, 2.4, Color(n_acc.r, n_acc.g, n_acc.b, 0.80 * a))
			_batch_disc(from + fwd * 14.0, 7.5, Color(n_acc.r, n_acc.g, n_acc.b, 0.60 * a))


func _draw_cone_fx(from: Vector2, ang: float, half: float, length: float, branch: String, k: float, seed_i: int) -> void:
	var a: float = (1.0 - k) * (1.0 - 0.35 * k)
	var grow: float = 1.0 - pow(1.0 - minf(k * 2.2, 1.0), 3.0)
	var rad: float = length * (0.42 + 0.58 * grow)
	match branch:
		"flame":
			var c_out := Color(1.0, 0.30, 0.10)
			var c_mid := Color(1.0, 0.58, 0.20)
			var c_in := Color(1.0, 0.88, 0.46)
			draw_colored_polygon(_sector_pts(from, ang, half, rad, 12), Color(c_out.r, c_out.g, c_out.b, 0.20 * a))
			draw_colored_polygon(_sector_pts(from, ang, half * 0.86, rad * 0.84, 10), Color(c_mid.r, c_mid.g, c_mid.b, 0.24 * a))
			draw_colored_polygon(_sector_pts(from, ang, half * 0.66, rad * 0.60, 8), Color(c_in.r, c_in.g, c_in.b, 0.30 * a))
			draw_arc(from, rad * 0.96, ang - half, ang + half, 18, Color(c_out.r, c_out.g, c_out.b, 0.55 * a), 3.0, true)
			for i in range(7):
				var f: float = float(i) / 6.0
				var ra: float = ang - half * 0.82 + half * 1.64 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var rl: float = rad * (0.68 + 0.28 * sin(_time * 17.0 + float(i) * 1.3 + float(seed_i) * 0.7))
				draw_line(from + rdv * 9.0, from + rdv * rl, Color(1.0, 0.56, 0.18, 0.72 * a), 3.0, true)
				draw_line(from + rdv * 10.0, from + rdv * rl * 0.72, Color(1.0, 0.88, 0.48, 0.70 * a), 1.5, true)
			draw_circle(from + Vector2(cos(ang), sin(ang)) * 12.0, 8.0 + 4.0 * a, Color(1.0, 0.78, 0.35, 0.55 * a))
		"frost":
			var f_out := Color(0.48, 0.82, 1.0)
			var f_mid := Color(0.74, 0.93, 1.0)
			var f_in := Color(0.95, 1.0, 1.0)
			draw_colored_polygon(_sector_pts(from, ang, half, rad, 12), Color(f_out.r, f_out.g, f_out.b, 0.17 * a))
			draw_colored_polygon(_sector_pts(from, ang, half * 0.86, rad * 0.84, 10), Color(f_mid.r, f_mid.g, f_mid.b, 0.21 * a))
			draw_colored_polygon(_sector_pts(from, ang, half * 0.64, rad * 0.58, 8), Color(f_in.r, f_in.g, f_in.b, 0.26 * a))
			draw_arc(from, rad * 0.96, ang - half, ang + half, 18, Color(f_out.r, f_out.g, f_out.b, 0.62 * a), 2.6, true)
			for i in range(7):
				var f: float = float(i) / 6.0
				var ra: float = ang - half * 0.86 + half * 1.72 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var rl: float = rad * (0.72 + 0.24 * sin(_time * 15.0 + float(i) * 1.7 + float(seed_i)))
				draw_line(from + rdv * 10.0, from + rdv * rl, Color(0.86, 0.98, 1.0, 0.55 * a), 1.8, true)
			for i in range(4):
				var ha: float = ang + (float(i) / 3.0 - 0.5) * half * 1.45
				var hd: float = rad * (0.46 + 0.42 * fposmod(float(i) * 0.37 + float(seed_i) * 0.13, 1.0))
				var hp: Vector2 = from + Vector2(cos(ha), sin(ha)) * hd + Vector2(sin(_time * 3.0 + float(i)) * 3.0, cos(_time * 2.6 + float(i)) * 2.0)
				var hs: float = 3.6 + 1.0 * sin(_time * 8.0 + float(i) * 1.3)
				draw_line(hp - Vector2(hs, 0.0), hp + Vector2(hs, 0.0), Color(1.0, 1.0, 1.0, 0.85 * a), 1.6, true)
				draw_line(hp - Vector2(0.0, hs), hp + Vector2(0.0, hs), Color(1.0, 1.0, 1.0, 0.85 * a), 1.6, true)
				draw_circle(hp, 1.7, Color(0.92, 0.99, 1.0, 0.9 * a))
		_:
			var n_col := Color(1.0, 0.52, 0.62)
			var n_acc := Color(1.0, 0.86, 0.90)
			draw_colored_polygon(_sector_pts(from, ang, half, rad, 12), Color(n_col.r, n_col.g, n_col.b, 0.15 * a))
			draw_colored_polygon(_sector_pts(from, ang, half * 0.82, rad * 0.78, 10), Color(n_acc.r, n_acc.g, n_acc.b, 0.16 * a))
			draw_arc(from, rad * 0.96, ang - half, ang + half, 16, Color(n_col.r, n_col.g, n_col.b, 0.45 * a), 2.2, true)
			for i in range(8):
				var f: float = (float(i) + 0.5) / 8.0
				var ra: float = ang - half * 0.86 + half * 1.72 * f
				var rdv := Vector2(cos(ra), sin(ra))
				var dist: float = rad * (0.55 + 0.42 * fposmod(float(i) * 0.37 + float(seed_i) * 0.17, 1.0))
				var pp: Vector2 = from + rdv * dist
				draw_line(pp - rdv * 9.0, pp, Color(n_col.r, n_col.g, n_col.b, 0.45 * a), 2.2, true)
				draw_circle(pp, 3.0 + 0.8 * sin(_time * 20.0 + float(i)), Color(n_acc.r, n_acc.g, n_acc.b, 0.88 * a))
			draw_circle(from + Vector2(cos(ang), sin(ang)) * 14.0, 7.5, Color(n_acc.r, n_acc.g, n_acc.b, 0.6 * a))


func _draw_particles() -> void:
	# v12b：全部粒子写入形状图集合批，1 个 DrawCall 画完（形状/颜色/动画与原绘制一致）
	_batch_begin()
	for p in _particles:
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
					# 晶体/玻璃碎片：沿速度方向的细长菱形 + 高光
					var v: Vector2 = p["v"]
					var d: Vector2 = v.normalized() if v.length_squared() > 0.01 else Vector2.RIGHT
					var sl: float = maxf(1.4, sz * (0.55 + 0.75 * k))
					var sw: float = maxf(0.8, sz * 0.42 * (0.35 + 0.65 * k))
					_batch_diamond(pp, d, sl, sw, Color(c.r, c.g, c.b, a))
					_batch_line(pp - d * sl * 0.2, pp + d * sl, 1.0, Color(1.0, 1.0, 1.0, a * 0.55))
				"drop":
					# 液滴：圆头 + 速度拖尾 + 高光
					var v2: Vector2 = p["v"]
					var rr: float = maxf(0.6, sz * (0.42 + 0.58 * k))
					if v2.length_squared() > 1.0:
						_batch_line(pp, pp - v2 * 0.045, maxf(0.8, rr * 0.9), Color(c.r, c.g, c.b, a * 0.50))
					_batch_disc(pp, rr, Color(c.r, c.g, c.b, a))
					_batch_disc(pp + Vector2(-rr * 0.28, -rr * 0.30), rr * 0.30, Color(1.0, 1.0, 1.0, a * 0.55))
				"dust":
					# 孢子/雾气粉尘：随时间膨胀变淡的双层软团
					var grow: float = 1.0 + (1.0 - k) * 0.85
					_batch_disc(pp, maxf(0.8, sz * grow), Color(c.r, c.g, c.b, a * 0.58))
					_batch_disc(pp, maxf(0.4, sz * grow * 0.46), Color(c.r, c.g, c.b, a * 0.55))
				"glob":
					# 黏液团：深色外膜 + 亮面高光
					var gr: float = maxf(0.7, sz * (0.40 + 0.60 * k))
					_batch_disc(pp, gr * 1.24, Color(c.r * 0.42, c.g * 0.42, c.b * 0.42, a * 0.88))
					_batch_disc(pp, gr, Color(c.r, c.g, c.b, a))
					_batch_disc(pp + Vector2(-gr * 0.30, -gr * 0.32), gr * 0.32, Color(1.0, 1.0, 0.92, a * 0.60))
				"feather":
					# 羽状轻片：细轴 + 侧羽
					var v3: Vector2 = p["v"]
					var d3: Vector2 = v3.normalized() if v3.length_squared() > 0.01 else Vector2.UP
					var n3 := Vector2(-d3.y, d3.x)
					var fl: float = maxf(1.5, sz * (0.75 + 0.55 * k))
					_batch_line(pp - d3 * fl, pp + d3 * fl, maxf(0.8, sz * 0.42), Color(c.r, c.g, c.b, a * 0.85))
					_batch_line(pp, pp + n3 * fl * 0.75 - d3 * fl * 0.25, maxf(0.6, sz * 0.30), Color(c.r, c.g, c.b, a * 0.62))
				"slash":
					# v6：十字斩发光粒子——沿速度方向的亮白长刃 + 垂直短刃 + 中心光核
					var v4: Vector2 = p["v"]
					var d4: Vector2 = v4.normalized() if v4.length_squared() > 0.01 else Vector2.RIGHT
					var n4 := Vector2(-d4.y, d4.x)
					var arm: float = maxf(2.0, sz * (0.55 + 0.65 * k))
					_batch_line(pp - d4 * arm, pp + d4 * arm, maxf(2.0, sz * 0.72 * k), Color(c.r, c.g, c.b, a * 0.38))
					_batch_line(pp - d4 * arm, pp + d4 * arm, maxf(1.0, sz * 0.34 * k + 0.5), Color(1.0, 1.0, 0.96, a * 0.95))
					_batch_line(pp - n4 * arm * 0.62, pp + n4 * arm * 0.62, maxf(1.0, sz * 0.26 * k + 0.4), Color(1.0, 0.94, 0.80, a * 0.9))
					_batch_disc(pp, maxf(0.8, sz * 0.28 * k), Color(1.0, 1.0, 0.95, a * 0.9))
				_:
					_batch_disc(pp, maxf(0.5, sz * (0.35 + 0.65 * k)), Color(c.r, c.g, c.b, a))
		elif bool(p.get("streak", false)):
			var v: Vector2 = p["v"]
			_batch_line(pp, pp - v * 0.05, maxf(1.0, sz * (0.35 + 0.65 * k)), Color(c.r, c.g, c.b, a))
		else:
			_batch_disc(pp, maxf(0.5, sz * (0.35 + 0.65 * k)), Color(c.r, c.g, c.b, a))
	_batch_flush()


func _draw_floaters() -> void:
	if _font == null:
		return
	for f in _floaters:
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
			# v12：缩放回归基础字号后直接复用预测量宽度（与重新测量数值一致）
			tw = float(f["base_tw"])
		else:
			tw = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		var origin := Vector2(p.x - tw * 0.5, p.y)
		draw_string(_font, origin + Vector2(1.5, 2.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(0.0, 0.01, 0.03, 0.72 * a))
		draw_string(_font, origin, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(col.r, col.g, col.b, a))


# ══════════════════════════════════════════════════════════
# 放置预览
# ══════════════════════════════════════════════════════════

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


func _prepare_preview_frame(state: String) -> void:
	_preview_layer.prepare_frame(state)


func _preview_capsule_pending(state: String) -> bool:
	return _preview_layer.capsule_pending(state)


# ══════════════════════════════════════════════════════════
# 全屏叠加：暗角 / 警报 / 脉冲
# ══════════════════════════════════════════════════════════

func _draw_border_glow(c: Color, strength: float, _bands: int = 6) -> void:
	# 由外向内 10 圈渐隐的边框光（每圈 10px，二次衰减到 0）
	var bw: float = 10.0
	var n: int = 10
	for i in range(n):
		var f: float = 1.0 - float(i) / float(n)
		var a: float = clampf(strength * f * f * 0.5, 0.0, 1.0)
		if a <= 0.001:
			continue
		var off: float = float(i) * bw
		var col := Color(c.r, c.g, c.b, a)
		draw_rect(Rect2(off, off, VIEW_W - off * 2.0, bw), col)
		draw_rect(Rect2(off, VIEW_H - off - bw, VIEW_W - off * 2.0, bw), col)
		draw_rect(Rect2(off, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), col)
		draw_rect(Rect2(VIEW_W - off - bw, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), col)


func _draw_vignette() -> void:
	# v12d：20 条暗角边缘条烘焙为常驻 ArrayMesh（1 DC / 0 CPU）
	if _vignette_mesh == null:
		var saved_q: int = _batch_quad_count
		_batch_begin()
		var alphas: Array = [0.22, 0.14, 0.085, 0.045, 0.02]
		var bw: float = 26.0
		for i in range(5):
			var a: float = alphas[i]
			var off: float = float(i) * bw
			var vc := Color(0.012, 0.006, 0.035, a)
			_batch_rect(Rect2(off, off, VIEW_W - off * 2.0, bw), vc)
			_batch_rect(Rect2(off, VIEW_H - off - bw, VIEW_W - off * 2.0, bw), vc)
			_batch_rect(Rect2(off, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), vc)
			_batch_rect(Rect2(VIEW_W - off - bw, off + bw, bw, VIEW_H - off * 2.0 - bw * 2.0), vc)
		_vignette_mesh = _batch_finish_static(_vignette_mesh)
		_batch_quad_count = saved_q
	draw_mesh(_vignette_mesh, _shape_atlas)


# ══════════════════════════════════════════════════════════
# v8：Additive 加法发光层（纯绘制子节点，材质/贴图全部缓存复用）
# ══════════════════════════════════════════════════════════

func _add_glow_at(ci: CanvasItem, tex: Texture2D, pos: Vector2, radius: float, col: Color) -> void:
	if radius <= 0.5 or col.a <= 0.004:
		return
	if tex != null:
		ci.draw_texture_rect(tex, Rect2(pos.x - radius, pos.y - radius, radius * 2.0, radius * 2.0), false, col)
	else:
		ci.draw_circle(pos, radius * 0.72, Color(col.r, col.g, col.b, col.a * 0.65))
		ci.draw_circle(pos, radius * 0.42, Color(col.r, col.g, col.b, col.a))
	_add_layer_draws += 1


func _add_ring_tex_at(ci: CanvasItem, tex: Texture2D, pos: Vector2, radius: float, col: Color) -> void:
	if radius <= 0.5 or col.a <= 0.004:
		return
	if tex != null:
		ci.draw_texture_rect(tex, Rect2(pos.x - radius, pos.y - radius, radius * 2.0, radius * 2.0), false, col)
	else:
		ci.draw_arc(pos, radius * 0.72, 0.0, TAU, 28, col, maxf(1.2, radius * 0.07), true)
	_add_layer_draws += 1


func _add_cloud_at(ci: CanvasItem, tex: Texture2D, pos: Vector2, half_w: float, half_h: float, col: Color, rot: float = 0.0) -> void:
	if col.a <= 0.004 or half_w <= 1.0 or half_h <= 1.0:
		return
	if tex != null:
		if absf(rot) > 0.001:
			ci.draw_set_transform(pos + _shake, rot, Vector2.ONE)
			ci.draw_texture_rect(tex, Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), false, col)
			ci.draw_set_transform(_shake, 0.0, Vector2.ONE)
		else:
			ci.draw_texture_rect(tex, Rect2(pos.x - half_w, pos.y - half_h, half_w * 2.0, half_h * 2.0), false, col)
	else:
		ci.draw_circle(pos, minf(half_w, half_h) * 0.9, Color(col.r, col.g, col.b, col.a * 0.8))
	_add_layer_draws += 1


func _draw_add_layer(ci: CanvasItem) -> void:
	_add_layer_draws = 0
	if game == null:
		return
	_ensure_init()
	ci.draw_set_transform(_shake, 0.0, Vector2.ONE)
	var tm: float = _time
	var glow_tex: Texture2D = _fx_tex("glow_soft")
	var ring_tex: Texture2D = _fx_tex("ring_soft")
	var cloud_tex: Texture2D = _fx_tex("noise_cloud")

	# v12d：加法混合天然满足交换律（A+B=B+A），按贴图分 4 组连续提交，消除交替切贴图打断合批（~250 DC → ~5 DC）
	var q_rings: Array = []   # [pos, rad, col]
	var q_clouds: Array = []  # [pos, hw, hh, col, rot]
	var q_lines: Array = []   # [p0, p1, w, col]

	# ── 桶 ①：全部 glow_soft 贴图（塔底座 + 入口/器官 + 腐蚀池 + 光束端耀斑 + 冲击波地面光晕）──
	var towers = game.get("towers")
	if towers is Array:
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
			var lvl: int = clampi(_as_num_int(tw.get("level", 1), 1), 1, 3)
			var tid_i: int = _as_num_int(tw.get("id", 0), 0)
			var pr: float = 0.5 + 0.5 * sin(tm * 2.2 + float(tid_i) * 0.9)
			var rad: float = 34.0 + float(lvl - 1) * 7.0 + 2.0 * pr
			var al: float = 0.14 + 0.05 * float(lvl - 1) + 0.04 * pr
			if str(td.get("shape", "")) == "aura":
				al *= 0.7
			_add_glow_at(ci, glow_tex, tp, rad, Color(tc.r, tc.g, tc.b, al))
	var map: Dictionary = _get_map()
	var entry_c: Vector2 = _entry_center(map)
	var exit_c: Vector2 = _exit_center(map)
	var pink: Color = UITheme.C.pink
	var cyan: Color = UITheme.C.cyan
	_add_glow_at(ci, glow_tex, entry_c, 34.0 + 2.0 * sin(tm * 3.0), Color(pink.r, pink.g, pink.b, 0.16))
	_add_glow_at(ci, glow_tex, entry_c, 24.0, Color(cyan.r, cyan.g, cyan.b, 0.10))
	var health_v = game.get("health")
	var health_ratio: float = clampf(_as_num_float(health_v, float(Data.MAX_HEALTH)) / float(Data.MAX_HEALTH), 0.0, 1.0)
	var beat: float = pow(maxf(0.0, sin(tm * lerpf(8.5, 3.4, health_ratio))), 5.0)
	var org_col: Color = PALETTE.organ.lerp(Color(0.34, 0.10, 0.12), (1.0 - health_ratio) * 0.85)
	_add_glow_at(ci, glow_tex, exit_c, 38.0 + 5.0 * beat, Color(org_col.r, org_col.g, org_col.b, 0.18 + 0.10 * beat))

	var zs = game.get("zones")
	if zs is Array:
		for z in zs:
			if not (z is Dictionary):
				continue
			var zpos = z.get("pos", null)
			if not (zpos is Vector2):
				continue
			var zr: float = maxf(_as_num_float(z.get("radius", 48.0), 48.0), 8.0)
			var zttl: float = _as_num_float(z.get("ttl", 1.0), 1.0)
			var ztmax: float = maxf(_as_num_float(z.get("ttl_max", zttl), zttl), 0.001)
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
			_add_glow_at(ci, glow_tex, zpos, zr * 0.9, Color(zc.r, zc.g, zc.b, 0.10 * zfade))
			q_clouds.append([zpos, csz, csz * 0.92, Color(zc.r, zc.g, zc.b, (0.20 + 0.07 * zpulse) * zfade), 0.0])

	var dense_add: bool = _beams.size() > 36
	for b in _beams:
		if not (b is Dictionary):
			continue
		var bdur: float = maxf(_as_num_float(b.get("dur", 0.1), 0.1), 0.01)
		var bk: float = clampf(_as_num_float(b.get("t", 0.0), 0.0) / bdur, 0.0, 1.0)
		var bshape: String = str(b.get("shape", "single"))
		var bcol_raw = b.get("col", Color(0.6, 0.9, 1.0))
		var bcol: Color = bcol_raw if bcol_raw is Color else Color(0.6, 0.9, 1.0)
		var tgs = b.get("targets", [])
		if not (tgs is Array) or tgs.is_empty():
			continue
		var bfrom_raw = b.get("from", Vector2.ZERO)
		if not (bfrom_raw is Vector2):
			continue
		var from_v: Vector2 = bfrom_raw
		var ba: float = (1.0 - bk) * (1.0 - bk)
		if ba <= 0.004:
			continue
		var core_col: Color = bcol.lightened(0.45)
		match bshape:
			"single":
				# v14：高亮辉光点跟随飞行弹头实时位置（连发时跟随主前锋弹头），不再固定在终点
				var tp0 = tgs[0]
				if tp0 is Vector2:
					var tp_v: Vector2 = tp0
					var sdiff: Vector2 = tp_v - from_v
					var sdist: float = sdiff.length()
					var sdir: Vector2 = sdiff / sdist if sdist > 0.001 else Vector2.RIGHT
					var sm_off: float = minf(16.0, sdist * 0.35) if sdist > 4.0 else 0.0
					var smuzzle: Vector2 = from_v + sdir * sm_off
					var sflen: float = maxf(sdist - sm_off, 1.0)
					var sburst: int = clampi(int(b.get("burst", 1)), 1, 5)
					var head_k: float = minf(1.0, bk * (1.55 if sburst > 1 else 1.45) * 1.45)
					var shead: Vector2 = smuzzle + sdir * (sflen * head_k)
					if sburst > 1:
						var sperp := Vector2(-sdir.y, sdir.x)
						var sside: float = (0.0 - float(sburst - 1) * 0.5) * 4.6
						shead += sperp * (sside + sin(head_k * PI) * sside * 0.55)
					_add_glow_at(ci, glow_tex, shead, 15.0 + 8.0 * ba, Color(core_col.r, core_col.g, core_col.b, 0.42 * ba))
					q_rings.append([tp_v, 16.0 + 18.0 * bk, Color(core_col.r, core_col.g, core_col.b, 0.38 * ba)])
					q_lines.append([smuzzle, shead, 3.0, Color(core_col.r, core_col.g, core_col.b, 0.42 * ba)])
			"laser", "rail", "sniper":
				var tp0 = tgs[0]
				if tp0 is Vector2:
					var tp_v: Vector2 = tp0
					_add_glow_at(ci, glow_tex, tp_v, 16.0 + 10.0 * ba, Color(core_col.r, core_col.g, core_col.b, 0.36 * ba))
					_add_glow_at(ci, glow_tex, from_v, 16.0, Color(core_col.r, core_col.g, core_col.b, 0.30 * ba))
					if (bshape == "rail" or bshape == "sniper") and not dense_add:
						# v14：rail / sniper 中段追加耀斑（同一 glow 桶，0 新增 DC）
						_add_glow_at(ci, glow_tex, from_v.lerp(tp_v, 0.5), 14.0, Color(core_col.r, core_col.g, core_col.b, 0.22 * ba))
					q_rings.append([tp_v, 16.0 + 18.0 * bk, Color(core_col.r, core_col.g, core_col.b, 0.42 * ba)])
					q_lines.append([from_v, tp_v, 3.0, Color(core_col.r, core_col.g, core_col.b, 0.42 * ba)])
			"chain":
				var prev: Vector2 = from_v
				var first_ch = tgs[0]
				if first_ch is Vector2:
					var dch: Vector2 = first_ch - from_v
					var dlch: float = dch.length()
					if dlch > 4.0:
						prev = from_v + dch / dlch * minf(16.0, dlch * 0.35)
				var ch_col := Color(1.0, 0.92, 1.0, 0.32 * ba)
				var gl_col := Color(bcol.r, bcol.g, bcol.b, 0.42 * ba)
				for tv in tgs:
					if tv is Vector2:
						var tvv: Vector2 = tv
						_add_glow_at(ci, glow_tex, tvv, 14.0, gl_col)
						q_lines.append([prev, tvv, 2.6, ch_col])
						prev = tvv
			"cone":
				var tp1 = tgs[0]
				if tp1 is Vector2:
					var cdir: Vector2 = tp1 - from_v
					var clen_c: float = cdir.length()
					if clen_c > 4.0:
						var cbr: String = str(b.get("branch", ""))
						var ccol: Color = bcol
						if cbr == "flame":
							ccol = Color(1.0, 0.58, 0.24)
						elif cbr == "frost":
							ccol = Color(0.66, 0.92, 1.0)
						q_clouds.append([from_v + cdir * 0.52, clen_c * 0.48, minf(clen_c * 0.48, 40.0), Color(ccol.r, ccol.g, ccol.b, 0.30 * (1.0 - bk * 0.55)), cdir.angle()])
			"splash":
				# v14：发光球跟随抛物线实时坐标，自带荧光体积感
				var tp2 = tgs[0]
				if tp2 is Vector2:
					var p0_v: Vector2 = tp2
					var ds: float = from_v.distance_to(p0_v)
					var dir_s: Vector2 = (p0_v - from_v) / ds if ds > 0.001 else Vector2.RIGHT
					var m_off_s: float = minf(16.0, ds * 0.35) if ds > 4.0 else 0.0
					var src_s: Vector2 = from_v + dir_s * m_off_s
					var arc_h_s: float = minf(46.0, ds * 0.28)
					var cur_s: Vector2 = src_s.lerp(p0_v, bk) + Vector2(0.0, -sin(bk * PI) * arc_h_s)
					_add_glow_at(ci, glow_tex, cur_s, 20.0 + 6.0 * ba, Color(bcol.r, bcol.g, bcol.b, 0.34 * ba))

	for rg in _rings:
		if not (rg is Dictionary):
			continue
		var rkind: String = str(rg.get("kind", "ring"))
		if rkind == "fill" or rkind == "toxin":
			continue
		var rdur: float = maxf(_as_num_float(rg.get("dur", 0.3), 0.3), 0.01)
		var rk: float = clampf(_as_num_float(rg.get("t", 0.0), 0.0) / rdur, 0.0, 1.0)
		if rk >= 0.94:
			continue
		var rpos = rg.get("pos", null)
		if not (rpos is Vector2):
			continue
		var rcol_raw = rg.get("col", Color(1.0, 1.0, 1.0))
		var rc: Color = rcol_raw if rcol_raw is Color else Color(1.0, 1.0, 1.0)
		var r0: float = _as_num_float(rg.get("r0", 4.0), 4.0)
		var r1: float = _as_num_float(rg.get("r1", 40.0), 40.0)
		var re: float = 1.0 - pow(1.0 - rk, 3.0)
		var rrad: float = lerpf(r0, r1, re)
		var ra: float = (1.0 - rk) * (1.0 - rk)
		var rpos_v: Vector2 = rpos
		_add_glow_at(ci, glow_tex, rpos_v, minf(rrad * 1.25 + 8.0, 120.0), Color(rc.r, rc.g, rc.b, 0.16 * ra))
		if rkind == "pulse":
			q_rings.append([rpos_v, minf(rrad * 1.12, 560.0), Color(rc.r, rc.g, rc.b, 0.26 * ra)])
		elif rkind == "combo" or rkind == "ring" or rkind == "shield":
			q_rings.append([rpos_v, rrad * 1.2 + 4.0, Color(rc.r, rc.g, rc.b, 0.20 * ra)])

	# ── 桶 ②：全部 ring_soft 贴图（1 DC）──
	for qr in q_rings:
		_add_ring_tex_at(ci, ring_tex, qr[0], float(qr[1]), qr[2])

	# ── 桶 ③：全部 noise_cloud 贴图（先无旋转区域 1 DC，再旋转锥体）──
	var q_clouds_rot: Array = []
	for qc in q_clouds:
		if absf(float(qc[4])) <= 0.001:
			_add_cloud_at(ci, cloud_tex, qc[0], float(qc[1]), float(qc[2]), qc[3], 0.0)
		else:
			q_clouds_rot.append(qc)
	for qcr in q_clouds_rot:
		_add_cloud_at(ci, cloud_tex, qcr[0], float(qcr[1]), float(qcr[2]), qcr[3], float(qcr[4]))

	# ── 桶 ④：全部光束高亮光芯合并为 1 个 ArrayMesh（1 DC）──
	if not q_lines.is_empty():
		var saved_q: int = _batch_quad_count
		_batch_begin()
		for ql in q_lines:
			_batch_line(ql[0], ql[1], float(ql[2]), ql[3])
		_add_line_mesh = _batch_finish_static(_add_line_mesh)
		_batch_quad_count = saved_q
		if _add_line_mesh.get_surface_count() > 0:
			ci.draw_mesh(_add_line_mesh, _shape_atlas)
			_add_layer_draws += q_lines.size()


func _fade_alpha() -> float:
	# v5：淡入遮罩透明度（0 = 无遮罩；重开 / 切图时从 ~0.92 平滑淡出）
	if _fade_t <= 0.0:
		return 0.0
	var k: float = clampf(_fade_t / maxf(_fade_dur, 0.01), 0.0, 1.0)
	return 0.92 * k * k * (3.0 - 2.0 * k)


func _draw_boss_aura() -> void:
	# v7：Boss 存活时的战场四边内缘警报暗角（品红/暗红呼吸脉动，低透明度不遮挡战场）
	_boss_aura_drawn = false
	_boss_aura_draw_alpha = 0.0
	if _boss_aura_alpha <= 0.01:
		return
	_boss_aura_drawn = true
	var pulse: float = 0.5 + 0.5 * sin(_time * TAU / BOSS_AURA_PULSE_PERIOD)
	var peak: float = BOSS_AURA_MAX_ALPHA * _boss_aura_alpha * (0.72 + 0.28 * pulse)
	_boss_aura_draw_alpha = peak
	var fx: float = 0.0
	var fy: float = Data.FIELD_TOP
	var fw: float = Data.VIEW_SIZE.x
	var fh: float = Data.FIELD_BOTTOM - Data.FIELD_TOP
	var layers: int = BOSS_AURA_BAND_LAYERS
	var band: float = BOSS_AURA_BAND_WIDTH
	var edge_h: float = float(layers) * band
	# 由外向内逐层衰减，四边各画一次不重叠，单像素透明度不超过 peak
	for i in range(layers):
		var k: float = 1.0 - float(i) / float(layers)
		var a: float = peak * k * k
		if a <= 0.001:
			continue
		var d0: float = float(i) * band
		var col := Color(0.90, 0.16, 0.36, a)
		draw_rect(Rect2(fx, fy + d0, fw, band), col)
		draw_rect(Rect2(fx, fy + fh - d0 - band, fw, band), col)
		if edge_h < fh * 0.5:
			var vh: float = fh - edge_h * 2.0
			draw_rect(Rect2(fx + d0, fy + edge_h, band, vh), col)
			draw_rect(Rect2(fx + fw - d0 - band, fy + edge_h, band, vh), col)


func _draw_overlays(state: String) -> void:
	_draw_boss_aura()
	_draw_vignette()

	# v4：Boss 转阶段演出 —— 短暂全屏压暗 + 暗角脉冲 + 缓慢扭曲弧线（纯视觉，不改游戏速度）
	if _boss_fx_t > 0.0:
		var dk: float = clampf(_boss_fx_t / maxf(_boss_fx_dur, 0.05), 0.0, 1.0)
		var prog: float = 1.0 - dk
		var env: float = pow(dk, 0.62) * (0.86 + 0.14 * sin(prog * PI * 4.0))
		var bc: Color = _boss_fx_col
		var dim_col := Color(0.012 + 0.05 * bc.r, 0.014 + 0.02 * bc.g, 0.028 + 0.02 * bc.b, 0.42 * env)
		draw_rect(Rect2(0.0, 0.0, VIEW_W, VIEW_H), dim_col)
		# 暗角脉冲（由外向内 6 圈渐隐）
		var vn: int = 6
		for i in range(vn):
			var f: float = 1.0 - float(i) / float(vn)
			var va: float = 0.46 * env * f * f
			if va <= 0.002:
				continue
			var bw: float = 36.0 + float(i) * 22.0
			var vcol := Color(0.02, 0.01, 0.03, va)
			draw_rect(Rect2(0.0, 0.0, VIEW_W, bw), vcol)
			draw_rect(Rect2(0.0, VIEW_H - bw, VIEW_W, bw), vcol)
			draw_rect(Rect2(0.0, bw, bw, VIEW_H - bw * 2.0), vcol)
			draw_rect(Rect2(VIEW_W - bw, bw, bw, VIEW_H - bw * 2.0), vcol)
		# 边缘色光脉冲（召唤偏暖橙，狂暴偏红）
		_draw_border_glow(bc, 0.40 * env)
		if _boss_fx_kind == "summon" and _font != null:
			var stxt: String = "首领召唤"
			var sfs: int = 15
			var stw: float = _font.get_string_size(stxt, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
			draw_string(_font, Vector2(VIEW_W * 0.5 - stw * 0.5, Data.FIELD_TOP + 36.0), stxt, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(1.0, 0.78, 0.48, 0.82 * env))

	if _warp_t > 0.0 and not _warp_pos.is_equal_approx(Vector2.ZERO):
		var wk: float = clampf(_warp_t / maxf(_warp_dur, 0.05), 0.0, 1.0)
		var wenv: float = pow(wk, 1.25)
		var wcol: Color = _warp_col
		var wp: float = 1.0 - wk
		# 围绕 Boss 缓慢扩散的偏心弧环（空间扭曲 / 凝滞感）
		for i in range(3):
			var rr: float = 44.0 + float(i) * 32.0 + 30.0 * (1.0 - wk * wk)
			var off: float = wp * 0.55 + float(i) * 0.85
			draw_arc(_warp_pos, rr, off, off + PI * 0.82, 20, Color(wcol.r, wcol.g, wcol.b, 0.40 * wenv), 2.6, true)
			draw_arc(_warp_pos + Vector2(2.5 * wk, -1.8 * wk), rr * 0.93, off + PI, off + PI * 1.68, 20, Color(1.0, 0.88, 0.72, 0.26 * wenv), 1.8, true)
		# 缓慢漂移的放射速度线（拉长画面时间感，无游戏性影响）
		for i in range(16):
			var ang: float = float(i) * TAU / 16.0 + 0.19
			var dv := Vector2(cos(ang), sin(ang))
			var r0: float = 200.0 + 70.0 * fposmod(float(i) * 0.37 + wp * 0.30, 1.0)
			var r1: float = r0 + 62.0 + 28.0 * sin(float(i) * 1.7)
			draw_line(_warp_pos + dv * r0, _warp_pos + dv * r1, Color(wcol.r, wcol.g, wcol.b, 0.16 * wenv), 1.6, true)

	if _pulse_t > 0.0:
		var k: float = clampf(_pulse_t / 0.55, 0.0, 1.0)
		var sy: float = lerpf(Data.FIELD_TOP, Data.FIELD_BOTTOM, 1.0 - k)
		draw_rect(Rect2(0.0, sy - 18.0, VIEW_W, 36.0), Color(_pulse_col.r, _pulse_col.g, _pulse_col.b, 0.035 * k))
		draw_rect(Rect2(0.0, sy - 1.2, VIEW_W, 2.4), Color(_pulse_col.r, _pulse_col.g, _pulse_col.b, 0.30 * k))
		_draw_border_glow(_pulse_col, 0.22 * k)

	if _alarm_t > 0.0:
		var ap: float = 0.55 + 0.45 * sin(_time * 18.0)
		_draw_border_glow(Color(1.0, 0.22, 0.28), 0.62 * ap * clampf(_alarm_t / 0.9, 0.0, 1.0))

	if _hurt_t > 0.0:
		_draw_border_glow(Color(1.0, 0.18, 0.22), 0.70 * clampf(_hurt_t / 0.3, 0.0, 1.0))

	if state == "won" and _won_t > 0.0:
		var wp: float = 0.7 + 0.3 * sin(_time * 5.0)
		_draw_border_glow(Color(1.0, 0.85, 0.40), 0.48 * wp * clampf(_won_t / 1.5, 0.0, 1.0))
	elif state == "lost":
		_draw_border_glow(Color(0.90, 0.12, 0.18), 0.52)

	# v5：场景切换 / 重开淡入（仅渲染层全屏遮罩；UI 绘制在渲染器之上，不会被挡住，也不拦截输入）
	var fade_a: float = _fade_alpha()
	if fade_a > 0.001:
		var deep: Color = UITheme.C.bg_deep
		draw_rect(Rect2(0.0, 0.0, VIEW_W, VIEW_H), Color(deep.r, deep.g, deep.b, fade_a))
		# 淡入初期叠一层极淡青色荧光边光，和显微主题呼应
		if fade_a > 0.35:
			_draw_border_glow(UITheme.C.cyan, 0.18 * (fade_a - 0.35) / 0.57)
