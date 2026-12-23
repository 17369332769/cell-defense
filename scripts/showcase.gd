extends Node2D
## 细胞阵地 v14c —— 特效演武场 / 实机预览室
## 在游戏内直接点选 30 个防御塔形态（6 基础 + 12 分支 × Lv.2/Lv.3）、9 种病原体、
## 4 档 Boss 变体与 6 种变异，用真实 Game + Renderer 实例实时演示 3D 外观、后坐力、
## 炮口星芒、攻击弹道、状态效果与 Boss 技能演出。
## 设计铁律：默认关闭零开销（懒初始化、不处理、不绘制）；仅在 open() 后运行。

signal closed
signal sfx_requested(name: String)

const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")
const GameCoreScript := preload("res://scripts/game.gd")
const RendererScript := preload("res://scripts/renderer.gd")

const TAB_KEYS: Array[String] = ["towers", "enemies", "bosses", "mutations"]
const TAB_LABELS: Array[String] = ["防御塔", "病原体", "4档首领", "6种变异"]
const RESPAWN_DELAY := 1.4
const DUMMY_MAX_HP := 50000.0
const ENTITY_MAX_HP := 5000.0
const EXECUTE_RATIO := 0.22
const SHIELD_REGEN_DELAY := 1.5
const BOSS_WAVES := {"aegis": 6, "brood": 12, "sky_lord": 16, "apex": 20}
const PATROL_SPEED := 108.0
const KEY_TAB_MAP := {KEY_1: 0, KEY_2: 1, KEY_3: 2, KEY_4: 3}


class ShowcaseOverlay extends Node2D:
	var host = null

	func _draw() -> void:
		if host != null:
			host._draw_overlay(self)


# ── 运行状态 ──────────────────────────────────────────────
var _open: bool = false
var _loaded: bool = false
var _tab: String = "towers"
var _tower_type: String = "neutrophil"
var _tower_level: int = 1
var _tower_branch: String = ""
var _aura_buff: bool = false
var _enemy_kind: String = "virus"
var _boss_variant: String = "aegis"
var _mutation_key: String = "armored"
var _demo_speed: float = 1.0
var _sfx_enabled: bool = true
var _time: float = 0.0

var _demo_game = null
var _demo_renderer = null
var _overlay = null

var _main_tower: Dictionary = {}
var _main_recs: Array = []
var _dummy_recs: Array = []
var _extra_entities: Array = []
var _shield_watch: Array = []
var _execute_primary: Dictionary = {}
var _respawn_t: float = 0.0
var _boss_summon_cycle: int = 0
var _boss_enrage_lock: bool = false

var _press_key: String = ""
var _press_t: float = 0.0


func _init() -> void:
	visible = false
	set_process(false)


func _ready() -> void:
	if not _open:
		visible = false
		set_process(false)


# ══════════════════════════════════════════════════════════
# 公开接口契约
# ══════════════════════════════════════════════════════════

func is_open() -> bool:
	return _open


func open() -> void:
	if _open:
		return
	_ensure_demo()
	_open = true
	visible = true
	set_process(true)
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.visible = true
		_overlay.queue_redraw()
	if _demo_renderer != null and is_instance_valid(_demo_renderer):
		_demo_renderer.visible = true
		_demo_renderer.set_process(true)
		_demo_renderer._fade_t = 0.0
		_demo_renderer.queue_redraw()
	_rebuild_scene(true)


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	set_process(false)
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.visible = false
	if _demo_renderer != null and is_instance_valid(_demo_renderer):
		_demo_renderer._reset_fx()
		_demo_renderer.set_process(false)
		_demo_renderer.visible = false
	if _demo_game != null:
		_demo_game.enemies.clear()
		_demo_game.towers.clear()
		_demo_game.zones.clear()
		_demo_game.spawn_queue.clear()
		_demo_game.state = "menu"
	_main_tower = {}
	_main_recs.clear()
	_dummy_recs.clear()
	_extra_entities.clear()
	_shield_watch.clear()
	_execute_primary = {}
	_respawn_t = 0.0
	closed.emit()


func set_tab(tab_key: String) -> void:
	if not TAB_KEYS.has(tab_key):
		return
	_tab = tab_key
	if _open:
		_rebuild_scene(true)


func select_tower(type_key: String, level: int = 1, branch_key: String = "") -> void:
	if not Data.TOWERS.has(type_key):
		return
	var lv: int = clampi(level, 1, 3)
	var br: String = ""
	if lv >= 2:
		var branches: Array = Data.TOWERS[type_key].get("branches", [])
		var keys: Array = []
		for b in branches:
			if b is Dictionary:
				keys.append(str(b.get("key", "")))
		if keys.has(branch_key):
			br = branch_key
		elif not keys.is_empty():
			br = str(keys[0])
	_tower_type = type_key
	_tower_level = lv
	_tower_branch = br
	_tab = "towers"
	if _open:
		_rebuild_scene(true)


func select_enemy(kind: String) -> void:
	if not Data.ENEMIES.has(kind):
		return
	_enemy_kind = kind
	_tab = "enemies"
	if _open:
		_rebuild_scene(true)


func select_boss(variant_key: String) -> void:
	if not Data.BOSS_VARIANTS.has(variant_key):
		return
	_boss_variant = variant_key
	_tab = "bosses"
	if _open:
		_rebuild_scene(true)


func select_mutation(mkey: String) -> void:
	if not Data.MUTATIONS.has(mkey):
		return
	_mutation_key = mkey
	_tab = "mutations"
	if _open:
		_rebuild_scene(true)


func handle_click(pos: Vector2) -> bool:
	if not _open:
		return false
	if close_button_rect().has_point(pos):
		_flash_press("close")
		close()
		return true
	if sfx_button_rect().has_point(pos):
		_flash_press("sfx")
		_sfx_enabled = not _sfx_enabled
		return true
	if speed_button_rect().has_point(pos):
		_flash_press("speed")
		_cycle_speed()
		return true
	for i in range(TAB_KEYS.size()):
		if tab_rect(i).has_point(pos):
			_flash_press("tab_%d" % i)
			set_tab(TAB_KEYS[i])
			return true
	match _tab:
		"towers":
			for i in range(Data.TOWER_ORDER.size()):
				if list_item_rect(i).has_point(pos):
					_flash_press("tower_%d" % i)
					_click_tower_card(str(Data.TOWER_ORDER[i]))
					return true
			for i in range(3):
				if level_button_rect(i).has_point(pos):
					_flash_press("level_%d" % i)
					_click_level(i + 1)
					return true
			if _tower_level >= 2:
				var branches: Array = Data.TOWERS.get(_tower_type, {}).get("branches", [])
				for i in range(branches.size()):
					if branch_button_rect(i).has_point(pos):
						_flash_press("branch_%d" % i)
						var bk: String = str(branches[i].get("key", ""))
						if bk != _tower_branch:
							_tower_branch = bk
							_rebuild_scene(true)
						return true
			if aura_button_rect().has_point(pos):
				_flash_press("aura")
				_aura_buff = not _aura_buff
				_rebuild_scene(true)
				return true
		"enemies":
			for i in range(Data.ENEMY_ORDER.size()):
				if list_item_rect(i).has_point(pos):
					_flash_press("enemy_%d" % i)
					select_enemy(str(Data.ENEMY_ORDER[i]))
					return true
		"bosses":
			for i in range(Data.BOSS_VARIANT_ORDER.size()):
				if list_item_rect(i).has_point(pos):
					_flash_press("boss_%d" % i)
					select_boss(str(Data.BOSS_VARIANT_ORDER[i]))
					return true
		"mutations":
			for i in range(Data.MUTATION_ORDER.size()):
				if list_item_rect(i).has_point(pos):
					_flash_press("mut_%d" % i)
					select_mutation(str(Data.MUTATION_ORDER[i]))
					return true
	var acts: Array = _actions_for_tab()
	for i in range(acts.size()):
		if action_button_rect(i).has_point(pos):
			var akey: String = str(acts[i].get("key", ""))
			_flash_press("act_" + akey)
			trigger_action(akey)
			return true
	# 演武场打开时吃掉其余点击，避免穿透到战场
	return true


func handle_key(keycode: int) -> bool:
	if not _open:
		return false
	if keycode == KEY_ESCAPE or keycode == KEY_G:
		close()
		return true
	if keycode == KEY_SPACE:
		_flash_press("act_primary")
		_trigger_primary_action()
		return true
	if KEY_TAB_MAP.has(keycode):
		set_tab(TAB_KEYS[int(KEY_TAB_MAP[keycode])])
		return true
	if keycode == KEY_LEFT or keycode == KEY_UP:
		_cycle_list_selection(-1)
		return true
	if keycode == KEY_RIGHT or keycode == KEY_DOWN:
		_cycle_list_selection(1)
		return true
	return false


# ── 几何查询辅助（绘制与点击共用，防错位）──────────────────
func top_bar_rect() -> Rect2:
	return Rect2(8.0, 4.0, 1136.0, 48.0)


func left_panel_rect() -> Rect2:
	return Rect2(8.0, 64.0, 240.0, 488.0)


func action_bar_rect() -> Rect2:
	return Rect2(8.0, 560.0, 1136.0, 80.0)


func stage_info_rect() -> Rect2:
	return Rect2(272.0, 68.0, 856.0, 46.0)


func boss_banner_rect() -> Rect2:
	return Rect2(368.0, 122.0, 664.0, 34.0)


func close_button_rect() -> Rect2:
	return Rect2(948.0, 11.0, 188.0, 36.0)


func sfx_button_rect() -> Rect2:
	return Rect2(668.0, 11.0, 116.0, 36.0)


func speed_button_rect() -> Rect2:
	return Rect2(792.0, 11.0, 148.0, 36.0)


func tab_rect(idx: int) -> Rect2:
	if idx < 0 or idx >= TAB_KEYS.size():
		return Rect2()
	return Rect2(190.0 + float(idx) * 116.0, 11.0, 108.0, 36.0)


func level_button_rect(lv_idx: int) -> Rect2:
	if lv_idx < 0 or lv_idx >= 3:
		return Rect2()
	return Rect2(16.0 + float(lv_idx) * 76.0, 358.0, 72.0, 30.0)


func branch_button_rect(b_idx: int) -> Rect2:
	if b_idx < 0 or b_idx >= 2:
		return Rect2()
	return Rect2(16.0, 410.0 + float(b_idx) * 42.0, 224.0, 36.0)


func aura_button_rect() -> Rect2:
	return Rect2(16.0, 500.0, 224.0, 36.0)


func list_item_rect(idx: int) -> Rect2:
	if idx < 0:
		return Rect2()
	match _tab:
		"towers":
			if idx >= Data.TOWER_ORDER.size():
				return Rect2()
			return Rect2(16.0, 94.0 + float(idx) * 40.0, 224.0, 36.0)
		"enemies":
			if idx >= Data.ENEMY_ORDER.size():
				return Rect2()
			return Rect2(16.0, 94.0 + float(idx) * 50.0, 224.0, 44.0)
		"bosses":
			if idx >= Data.BOSS_VARIANT_ORDER.size():
				return Rect2()
			return Rect2(16.0, 94.0 + float(idx) * 110.0, 224.0, 102.0)
		"mutations":
			if idx >= Data.MUTATION_ORDER.size():
				return Rect2()
			return Rect2(16.0, 94.0 + float(idx) * 74.0, 224.0, 66.0)
	return Rect2()


func action_button_rect(idx: int) -> Rect2:
	var acts: Array = _actions_for_tab()
	if idx < 0 or idx >= acts.size():
		return Rect2()
	var n: int = acts.size()
	var gap: float = 10.0
	var w: float = (1120.0 - gap * float(maxi(n - 1, 0))) / float(maxi(n, 1))
	return Rect2(16.0 + float(idx) * (w + gap), 582.0, w, 44.0)


# ══════════════════════════════════════════════════════════
# 懒初始化与生命周期
# ══════════════════════════════════════════════════════════

func _ensure_demo() -> void:
	if _loaded:
		return
	_loaded = true
	_demo_game = GameCoreScript.new()
	_demo_game.highscores_path = ""
	_demo_game.highscores = {}
	_demo_game.start_game(0)
	_demo_game.mode = "endless"
	_demo_game.state = "fighting"
	_demo_game.paused = false
	_demo_game.speed = 1.0
	_demo_game.wave = 1
	_demo_game.gold = 999999
	_demo_game.spawn_queue.clear()
	_demo_renderer = RendererScript.new()
	_demo_renderer.name = "DemoRenderer"
	_demo_renderer.game = _demo_game
	_demo_renderer.z_index = 0
	_demo_renderer.hover_enabled = false
	_demo_renderer.selected_tower = {}
	_demo_renderer.mouse_pos = Vector2(-1000.0, -1000.0)
	add_child(_demo_renderer)
	_demo_renderer._ensure_init()
	_demo_renderer._ensure_add_layer()
	_demo_game.event.connect(Callable(_demo_renderer, "on_event"))
	_demo_game.sfx.connect(_on_demo_sfx)
	_overlay = ShowcaseOverlay.new()
	_overlay.name = "ShowcaseOverlay"
	_overlay.host = self
	_overlay.z_index = 20
	add_child(_overlay)


func _on_demo_sfx(sound_name: String) -> void:
	if _sfx_enabled:
		sfx_requested.emit(sound_name)


func _process(delta: float) -> void:
	if not _open:
		return
	var raw: float = clampf(delta, 0.0, 0.1)
	_time += raw
	if _press_t > 0.0:
		_press_t = maxf(0.0, _press_t - raw)
	var waiting: bool = _tab != "towers" and _respawn_t > 0.0
	if waiting:
		_respawn_t -= raw
		_bump_enemy_ages(raw)
		if _respawn_t <= 0.0:
			_respawn_t = 0.0
			_rebuild_scene(false)
	else:
		var dt: float = clampf(delta, 0.0, 0.05)
		if dt > 0.0:
			_step_game(dt, raw)
		if _tab != "towers":
			_check_respawn()
	if _demo_renderer != null and is_instance_valid(_demo_renderer):
		_demo_renderer.hover_enabled = false
		_demo_renderer.selected_tower = {}
		_demo_renderer.mouse_pos = Vector2(-1000.0, -1000.0)
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_redraw()


func _bump_enemy_ages(dt: float) -> void:
	if _demo_game == null:
		return
	for e in _demo_game.enemies:
		if e is Dictionary:
			e["age"] = float(e.get("age", 0.0)) + dt


func _step_game(dt: float, tick_dt: float = -1.0) -> void:
	if _demo_game == null:
		return
	_demo_game.state = "fighting"
	_demo_game.paused = false
	_demo_game.speed = 1.0
	_demo_game.gold = 999999
	_demo_game.wave = 1
	_demo_game.spawn_queue.clear()
	if _tab == "towers":
		_pre_tick_towers()
	else:
		_pre_tick_entities()
	_demo_game.update(dt * _demo_speed)
	_demo_game.health = Data.MAX_HEALTH
	_demo_game.state = "fighting"
	_demo_game.spawn_queue.clear()
	_demo_game.gold = 999999
	if _tab == "towers":
		_post_tick_towers()
	else:
		_post_tick_entities()
	_tick_shield_watch(tick_dt if tick_dt >= 0.0 else dt)


# ══════════════════════════════════════════════════════════
# 场景布置
# ══════════════════════════════════════════════════════════

func _rebuild_scene(emit_entrance: bool = true) -> void:
	if not _loaded or _demo_game == null:
		return
	_respawn_t = 0.0
	_boss_summon_cycle = 0
	_boss_enrage_lock = false
	_execute_primary = {}
	_main_tower = {}
	_main_recs.clear()
	_dummy_recs.clear()
	_extra_entities.clear()
	_shield_watch.clear()
	_demo_game._reset_runtime()
	_demo_game.gold = 999999
	_demo_game.wave = 1
	_demo_game.mode = "endless"
	_demo_game.state = "fighting"
	_demo_game.paused = false
	_demo_game.speed = 1.0
	_demo_game.health = Data.MAX_HEALTH
	_demo_game.spawn_queue.clear()
	_demo_game.wave_mutation = _mutation_key if _tab == "mutations" else ""
	_demo_game._rebuild_flow()
	if _demo_renderer != null and is_instance_valid(_demo_renderer):
		_demo_renderer._reset_fx()
		_demo_renderer.selected_tower = {}
		_demo_renderer.hover_enabled = false
		_demo_renderer.mouse_pos = Vector2(-1000.0, -1000.0)
		_demo_renderer._fade_t = 0.0
	match _tab:
		"towers":
			_build_towers_scene()
		"enemies":
			_build_entity_scene()
		"bosses":
			_build_boss_scene(emit_entrance)
		"mutations":
			_build_mutations_scene()
	_press_key = ""
	_press_t = 0.0


func _build_towers_scene() -> void:
	var main_cell := Vector2i(15, 5) if _tower_type == "dendritic" else Vector2i(12, 5)
	var main_branch: String = _tower_branch if _tower_level >= 2 else ""
	_main_tower = _place_demo_tower(_tower_type, _tower_level, main_branch, main_cell)
	if _tower_type == "dendritic":
		_place_demo_tower("neutrophil", 3, "burst", Vector2i(13, 4))
		_place_demo_tower("plasma", 3, "storm", Vector2i(13, 6))
		_place_demo_tower("killer_t", 3, "execute", Vector2i(17, 4))
		if _aura_buff:
			_place_demo_tower("nk", 3, "flame", Vector2i(15, 3))
		_spawn_dendritic_dummies()
	else:
		if _aura_buff:
			_place_demo_tower("dendritic", 3, "empower", Vector2i(10, 5))
		_spawn_tower_dummies()


func _place_demo_tower(type_key: String, level: int, branch_key: String, cell: Vector2i) -> Dictionary:
	if _demo_game == null or not Data.TOWERS.has(type_key):
		return {}
	_demo_game.gold = 999999
	var pos: Vector2 = Data.cell_center(cell)
	if not _demo_game.try_place_tower(pos, type_key):
		return {}
	var t: Dictionary = _demo_game.towers[_demo_game.towers.size() - 1]
	var lv: int = clampi(level, 1, 3)
	if lv >= 2:
		var br: String = branch_key
		if br == "" or Data.tower_branch(type_key, br).is_empty():
			var bs: Array = Data.TOWERS[type_key].get("branches", [])
			if not bs.is_empty():
				br = str(bs[0].get("key", ""))
		_demo_game.gold = 999999
		_demo_game.upgrade_tower(t, br)
		if lv >= 3:
			_demo_game.gold = 999999
			_demo_game.upgrade_tower(t, "")
	return t


func _spawn_dummy_rec(kind: String, pos: Vector2, ratio: float, priority: bool = false, execute: bool = false) -> Dictionary:
	var cell: Vector2i = Data.pos_to_cell(pos)
	var e: Dictionary = _spawn_demo_enemy(kind, pos, cell, DUMMY_MAX_HP, ratio, "", "", 0.0)
	if e.is_empty():
		return {}
	if priority or execute:
		e["remaining"] = -1.0
		e["progress"] = 1000000.0
	if execute:
		_execute_primary = e
	var rec: Dictionary = {
		"e": e, "home": pos, "cell": cell, "ratio": ratio,
		"priority": priority or execute, "execute": execute,
	}
	_dummy_recs.append(rec)
	_register_shield_watch(e, SHIELD_REGEN_DELAY)
	return rec


func _spawn_tower_dummies() -> void:
	var origin: Vector2 = Data.cell_center(Vector2i(12, 5))
	var cfg: Dictionary = Data.tower_config(_tower_type, _tower_level, _tower_branch if _tower_level >= 2 else "")
	var shape: String = str(cfg.get("shape", "single"))
	var branch: String = _tower_branch if _tower_level >= 2 else ""
	match shape:
		"chain":
			# 沿扇弧 6 靶，首靶（-75°）置顶为索敌起点，连锁沿弧依次弹射 5~6 次
			var rad: float = 130.0
			var angles: Array = [-75.0, -45.0, -15.0, 15.0, 45.0, 75.0]
			var kinds_c: Array = ["bacteria", "shield", "bacteria", "aerosol", "virus", "bacteria"]
			for i in range(angles.size()):
				var a: float = deg_to_rad(float(angles[i]))
				var p: Vector2 = origin + Vector2(cos(a), sin(a)) * rad
				_spawn_dummy_rec(str(kinds_c[i]), p, 0.80, i == 0)
		"laser":
			var offs_l: Array = [58.0, 86.0, 114.0, 142.0]
			var kinds_l: Array = ["bacteria", "shield", "aerosol", "virus"]
			for i in range(offs_l.size()):
				_spawn_dummy_rec(str(kinds_l[i]), origin + Vector2(float(offs_l[i]), 0.0), 0.80)
		"rail":
			var offs_r: Array = [70.0, 112.0, 154.0, 196.0]
			var kinds_r: Array = ["bacteria", "shield", "aerosol", "virus"]
			for i in range(offs_r.size()):
				_spawn_dummy_rec(str(kinds_r[i]), origin + Vector2(float(offs_r[i]), 0.0), 0.80)
		"cone":
			# 扇面内 4 靶：中心线双靶置顶为瞄准方向，两侧 ±22° 都在 60° 扇面内
			var pos_center_far: Vector2 = origin + Vector2(84.0, 0.0)
			var pos_center_near: Vector2 = origin + Vector2(60.0, 0.0)
			var a_side: float = deg_to_rad(22.0)
			var pos_side_a: Vector2 = origin + Vector2(cos(a_side), -sin(a_side)) * 80.0
			var pos_side_b: Vector2 = origin + Vector2(cos(a_side), sin(a_side)) * 80.0
			_spawn_dummy_rec("bacteria", pos_center_far, 0.80, true)
			_spawn_dummy_rec("shield", pos_center_near, 0.80)
			_spawn_dummy_rec("aerosol", pos_side_a, 0.80)
			_spawn_dummy_rec("virus", pos_side_b, 0.80)
		"splash":
			# 落点周边聚 4 靶，便于看清抛物线投影 / 腐蚀池 / 毒雾覆盖
			var center: Vector2 = origin + Vector2(78.0, 0.0)
			var offs_s: Array = [Vector2(0.0, 0.0), Vector2(-22.0, -18.0), Vector2(22.0, -18.0), Vector2(0.0, 24.0)]
			var kinds_s: Array = ["bacteria", "shield", "aerosol", "bacteria"]
			for i in range(offs_s.size()):
				_spawn_dummy_rec(str(kinds_s[i]), center + offs_s[i], 0.80)
		"sniper":
			var offs_n: Array = [70.0, 110.0, 150.0, 190.0]
			var kinds_n: Array = ["bacteria", "shield", "aerosol", "virus"]
			var is_exec: bool = branch == "execute"
			for i in range(offs_n.size()):
				var p2: Vector2 = origin + Vector2(float(offs_n[i]), 0.0)
				if is_exec and i == 0:
					_spawn_dummy_rec("bacteria", p2, EXECUTE_RATIO, true, true)
				else:
					_spawn_dummy_rec(str(kinds_n[i]), p2, 0.80)
		_:
			var offs_single: Array = [48.0, 72.0, 96.0, 120.0]
			var kinds_single: Array = ["bacteria", "shield", "aerosol", "virus"]
			for i in range(offs_single.size()):
				_spawn_dummy_rec(str(kinds_single[i]), origin + Vector2(float(offs_single[i]), 0.0), 0.80)


func _spawn_dendritic_dummies() -> void:
	var cells: Array = [Vector2i(16, 4), Vector2i(18, 5), Vector2i(19, 4), Vector2i(16, 6)]
	var kinds: Array = ["bacteria", "shield", "aerosol", "virus"]
	for i in range(cells.size()):
		var c: Vector2i = cells[i]
		_spawn_dummy_rec(str(kinds[i]), Data.cell_center(c), 0.80)


func _build_entity_scene() -> void:
	var center: Vector2 = Data.cell_center(Vector2i(15, 5))
	var def: Dictionary = Data.ENEMIES.get(_enemy_kind, {})
	if def.is_empty():
		return
	var e: Dictionary = _spawn_demo_enemy(_enemy_kind, center, Vector2i(15, 5), ENTITY_MAX_HP, 0.86, "", "", float(def.get("speed", 40.0)))
	if e.is_empty():
		return
	e["age"] = 0.6
	_main_recs.append({"e": e, "y": center.y, "phase": 0.0})
	_register_shield_watch(e, 2.0)


func _build_boss_scene(emit_entrance: bool) -> void:
	var center: Vector2 = Data.cell_center(Vector2i(15, 5))
	var base_speed: float = float(Data.ENEMIES["boss"].get("speed", 27.0))
	var bv: Dictionary = Data.boss_variant_def(_boss_variant)
	var e: Dictionary = _spawn_demo_enemy("boss", center, Vector2i(15, 5), ENTITY_MAX_HP, 0.90, "", _boss_variant, base_speed * float(bv.get("speed_mult", 1.0)))
	if e.is_empty():
		return
	_main_recs.append({"e": e, "y": center.y, "phase": 0.0})
	_register_shield_watch(e, 3.0)
	if emit_entrance:
		e["age"] = 0.0
		_emit_boss_spawn(e)


func _build_mutations_scene() -> void:
	var mkey: String = _mutation_key
	var center: Vector2 = Data.cell_center(Vector2i(15, 5))
	var ratio: float = 0.45 if mkey == "frenzy" else 0.86
	if mkey == "split_boost":
		var sp: Dictionary = _spawn_demo_enemy("splitter", center, Vector2i(15, 5), ENTITY_MAX_HP, ratio, "split_boost", "", float(Data.ENEMIES["splitter"].get("speed", 40.0)))
		if sp.is_empty():
			return
		sp["age"] = 0.6
		_main_recs.append({"e": sp, "y": center.y, "phase": 0.0})
		_register_shield_watch(sp, 2.0)
		return
	var p1: Vector2 = center
	var p2: Vector2 = center + Vector2(0.0, 54.0)
	var c1: Vector2i = Data.pos_to_cell(p1)
	var c2: Vector2i = Data.pos_to_cell(p2)
	var mut_b: String = mkey if Data.mutation_applies(mkey, "bacteria") else ""
	var mut_s: String = mkey if Data.mutation_applies(mkey, "splitter") else ""
	var e1: Dictionary = _spawn_demo_enemy("bacteria", p1, c1, ENTITY_MAX_HP, ratio, mut_b, "", float(Data.ENEMIES["bacteria"].get("speed", 36.0)))
	var e2: Dictionary = _spawn_demo_enemy("splitter", p2, c2, ENTITY_MAX_HP, ratio, mut_s, "", float(Data.ENEMIES["splitter"].get("speed", 40.0)))
	if not e1.is_empty():
		e1["age"] = 0.6
		_main_recs.append({"e": e1, "y": p1.y, "phase": 0.0})
		_register_shield_watch(e1, 2.0)
	if not e2.is_empty():
		e2["age"] = 0.6
		_main_recs.append({"e": e2, "y": p2.y, "phase": 132.0})
		_register_shield_watch(e2, 2.0)


func _spawn_demo_enemy(kind: String, pos: Vector2, cell: Vector2i, max_hp: float, hp_ratio: float, mutation: String = "", variant: String = "", speed: float = 0.0) -> Dictionary:
	if _demo_game == null or not Data.ENEMIES.has(kind):
		return {}
	var def: Dictionary = Data.ENEMIES[kind]
	var bv: Dictionary = Data.boss_variant_def(variant) if variant != "" else {}
	var shield: float = float(def.get("shield", 0.0))
	if not bv.is_empty():
		shield *= float(bv.get("shield_mult", 1.0))
	var id: int = int(_demo_game._next_id)
	_demo_game._next_id = id + 1
	var exit_pos: Vector2 = Data.cell_center(_demo_game.map.exit)
	var e: Dictionary = {
		"id": id, "kind": kind, "pos": pos,
		"hp": max_hp * hp_ratio, "max_hp": max_hp,
		"speed": speed, "radius": float(def.get("radius", 12.0)),
		"cell": cell, "target_cell": cell,
		"progress": 0.0,
		"remaining": pos.distance_to(exit_pos) / Data.GRID,
		"slow_timer": 0.0, "slow_factor": 0.0, "flash": 0.0,
		"leak": int(def.get("leak", 1)), "reward": int(def.get("reward", 0)),
		"age": 0.6, "shield": shield, "shield_max": shield,
		"sprint_timer": 0.0, "sprint_cd": float(def.sprint.cd) if def.has("sprint") else 0.0,
		"poison_timer": 0.0, "poison_dps": 0.0,
		"burn_timer": 0.0, "burn_dps": 0.0,
		"vulnerable_timer": 0.0, "vulnerable_bonus": 0.0,
		"enraged": false, "summoned": 0,
		"mutation": mutation, "frenzy": false, "regen_pause": 0.0,
		"boss_variant": variant if kind == "boss" else "",
		"shield_pulsed": false, "_dead": false,
	}
	_demo_game.enemies.append(e)
	return e


func _register_shield_watch(e: Dictionary, delay: float) -> void:
	if e.is_empty() or float(e.get("shield_max", 0.0)) <= 0.0:
		return
	_shield_watch.append({"e": e, "broken": false, "t": 0.0, "delay": delay})


# ══════════════════════════════════════════════════════════
# 每帧不变量（靶子恒定 / 实体巡航 / 护盾重补）
# ══════════════════════════════════════════════════════════

func _patrol_pos(rec: Dictionary, t: float) -> Vector2:
	var x0: float = Data.cell_center(Vector2i(12, 5)).x
	var x1: float = Data.cell_center(Vector2i(18, 5)).x
	var span: float = x1 - x0
	var cyc: float = span * 2.0
	var d: float = fposmod(t * PATROL_SPEED + float(rec.get("phase", 0.0)), cyc)
	var x: float = x0 + (d if d <= span else cyc - d)
	return Vector2(x, float(rec.get("y", 308.0)))


func _pre_tick_towers() -> void:
	for rec in _dummy_recs:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			continue
		e["pos"] = rec["home"]
		e["cell"] = rec["cell"]
		e["target_cell"] = rec["cell"]
		e["speed"] = 0.0
		if bool(rec.get("execute", false)):
			e["hp"] = float(e.get("max_hp", DUMMY_MAX_HP)) * EXECUTE_RATIO
			e["remaining"] = -1.0
		elif bool(rec.get("priority", false)):
			e["remaining"] = -1.0


func _post_tick_towers() -> void:
	for rec in _dummy_recs:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			continue
		e["pos"] = rec["home"]
		e["cell"] = rec["cell"]
		e["target_cell"] = rec["cell"]
		e["speed"] = 0.0
		var max_hp: float = float(e.get("max_hp", DUMMY_MAX_HP))
		if bool(rec.get("execute", false)):
			e["hp"] = max_hp * EXECUTE_RATIO
			e["remaining"] = -1.0
		else:
			var floor_hp: float = max_hp * 0.45
			if float(e.get("hp", 0.0)) < floor_hp:
				e["hp"] = floor_hp
		if bool(rec.get("priority", false)):
			e["remaining"] = -1.0


func _pre_tick_entities() -> void:
	for rec in _main_recs:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			continue
		var p: Vector2 = _patrol_pos(rec, _time)
		e["pos"] = p
		var c: Vector2i = Data.pos_to_cell(p)
		e["cell"] = c
		e["target_cell"] = c
	var follow: Dictionary = _first_alive_main()
	for e in _extra_entities:
		if not (e is Dictionary) or bool(e.get("_dead", false)):
			continue
		e["speed"] = 0.0
		if not follow.is_empty() and e.has("_ex_ang"):
			var fpos: Vector2 = follow.get("pos", Vector2.ZERO)
			var ea: float = float(e.get("_ex_ang", 0.0)) + _time * 0.35
			var er: float = float(e.get("_ex_rad", 64.0))
			e["pos"] = fpos + Vector2(cos(ea), sin(ea)) * er
		var ec: Vector2i = Data.pos_to_cell(e.get("pos", Vector2.ZERO))
		e["cell"] = ec
		e["target_cell"] = ec


func _post_tick_entities() -> void:
	var frac_floor: float = 0.32
	if _tab == "bosses":
		frac_floor = 0.20 if _boss_enrage_lock else 0.40
	elif _tab == "mutations" and _mutation_key == "frenzy":
		frac_floor = 0.25
	for rec in _main_recs:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			continue
		var p: Vector2 = _patrol_pos(rec, _time)
		e["pos"] = p
		var c: Vector2i = Data.pos_to_cell(p)
		e["cell"] = c
		e["target_cell"] = c
		var max_hp: float = float(e.get("max_hp", ENTITY_MAX_HP))
		var floor_hp: float = max_hp * frac_floor
		if float(e.get("hp", 0.0)) < floor_hp:
			e["hp"] = floor_hp
		if float(e.get("hp", 0.0)) > max_hp:
			e["hp"] = max_hp
	var follow: Dictionary = _first_alive_main()
	for e in _extra_entities:
		if not (e is Dictionary) or bool(e.get("_dead", false)):
			continue
		e["speed"] = 0.0
		if not follow.is_empty() and e.has("_ex_ang"):
			var fpos: Vector2 = follow.get("pos", Vector2.ZERO)
			var ea: float = float(e.get("_ex_ang", 0.0)) + _time * 0.35
			var er: float = float(e.get("_ex_rad", 64.0))
			e["pos"] = fpos + Vector2(cos(ea), sin(ea)) * er
		var ec: Vector2i = Data.pos_to_cell(e.get("pos", Vector2.ZERO))
		e["cell"] = ec
		e["target_cell"] = ec
		if float(e.get("hp", 0.0)) < 1.0:
			e["hp"] = 1.0


func _tick_shield_watch(dt: float) -> void:
	for rec in _shield_watch:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			continue
		var sh: float = float(e.get("shield", 0.0))
		if sh <= 0.001:
			if not bool(rec.get("broken", false)):
				rec["broken"] = true
				rec["t"] = float(rec.get("delay", SHIELD_REGEN_DELAY))
			else:
				rec["t"] = float(rec.get("t", 0.0)) - dt
				if float(rec.get("t", 0.0)) <= 0.0:
					e["shield"] = float(e.get("shield_max", 0.0))
					rec["broken"] = false
		else:
			rec["broken"] = false


func _check_respawn() -> void:
	if _tab == "towers" or _main_recs.is_empty() or _respawn_t > 0.0:
		return
	for rec in _main_recs:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			_respawn_t = RESPAWN_DELAY
			return


func _first_alive_main() -> Dictionary:
	for rec in _main_recs:
		var e: Dictionary = rec["e"]
		if not bool(e.get("_dead", false)):
			return e
	return {}


func _first_shield_target() -> Dictionary:
	if _tab == "towers":
		for rec in _dummy_recs:
			var de: Dictionary = rec["e"]
			if not bool(de.get("_dead", false)) and float(de.get("shield_max", 0.0)) > 0.0:
				return de
	else:
		for rec in _main_recs:
			var me: Dictionary = rec["e"]
			if not bool(me.get("_dead", false)) and float(me.get("shield_max", 0.0)) > 0.0:
				return me
	return {}


func _clear_extras() -> void:
	for e in _extra_entities:
		if not (e is Dictionary):
			continue
		if not bool(e.get("_dead", false)):
			e["_dead"] = true
		for i in range(_demo_game.enemies.size() - 1, -1, -1):
			if is_same(_demo_game.enemies[i], e):
				_demo_game.enemies.remove_at(i)
	_extra_entities.clear()


func _track_extras(added: Array, center: Vector2) -> void:
	var n: int = maxi(added.size(), 1)
	for i in range(added.size()):
		var ce = added[i]
		if not (ce is Dictionary):
			continue
		var ang: float = TAU * float(i) / float(n) + 0.4
		var rad: float = 64.0 + 10.0 * float(i % 2)
		var p: Vector2 = center + Vector2(cos(ang), sin(ang)) * rad
		ce["pos"] = p
		var c: Vector2i = Data.pos_to_cell(p)
		ce["cell"] = c
		ce["target_cell"] = c
		ce["speed"] = 0.0
		ce["age"] = 0.6
		ce["flash"] = 0.0
		ce["_ex_ang"] = ang
		ce["_ex_rad"] = rad
		_extra_entities.append(ce)


func _emit_boss_spawn(e: Dictionary) -> void:
	if _demo_game == null or e.is_empty():
		return
	var bv: Dictionary = Data.boss_variant_def(_boss_variant)
	var nm: String = str(bv.get("name", "超级细菌"))
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	_demo_game.event.emit("boss_spawn", {"pos": pos, "id": int(e.get("id", 0)), "variant": _boss_variant, "name": nm})
	_demo_game.sfx.emit("boss")


# ══════════════════════════════════════════════════════════
# 快捷动作
# ══════════════════════════════════════════════════════════

func _actions_for_tab() -> Array:
	match _tab:
		"towers":
			return [
				{"key": "fire", "label": "立即开火 [Space]", "accent": UI.C.cyan},
				{"key": "execute", "label": "触发处决", "accent": UI.C.red},
				{"key": "shield_break", "label": "触发破盾", "accent": Color(0.45, 0.88, 1.0)},
				{"key": "upgrade_pulse", "label": "升级脉冲", "accent": UI.C.gold},
				{"key": "reset", "label": "重置靶子", "accent": UI.C.mint},
			]
		"enemies":
			return [
				{"key": "slow", "label": "减速", "accent": Color(0.55, 0.90, 1.0)},
				{"key": "poison", "label": "中毒", "accent": Color(0.62, 0.95, 0.35)},
				{"key": "burn", "label": "灼烧", "accent": Color(1.0, 0.56, 0.22)},
				{"key": "weaken", "label": "虚弱", "accent": UI.C.pink},
				{"key": "shield_break", "label": "破盾", "accent": Color(0.45, 0.88, 1.0)},
				{"key": "execute_hit", "label": "处决受击", "accent": UI.C.red},
				{"key": "kill", "label": "击杀/分裂", "accent": UI.C.red},
			]
		"bosses":
			return [
				{"key": "boss_spawn", "label": "出场演出", "accent": UI.C.gold},
				{"key": "boss_summon", "label": "召唤援军", "accent": Color(1.0, 0.62, 0.30)},
				{"key": "boss_shield", "label": "护盾再生", "accent": Color(0.45, 0.88, 1.0)},
				{"key": "boss_enrage", "label": "触发狂暴", "accent": UI.C.red},
				{"key": "boss_death_burst", "label": "母体裂解", "accent": Color(0.30, 0.90, 0.56)},
				{"key": "boss_kill", "label": "首领击破", "accent": UI.C.pink},
			]
		"mutations":
			return [
				{"key": "mut_hit", "label": "触发受击", "accent": UI.C.cyan},
				{"key": "mut_frenzy", "label": "半血狂化", "accent": UI.C.red},
				{"key": "mut_split", "label": "触发分裂", "accent": Color(0.90, 0.62, 1.0)},
				{"key": "mut_reset", "label": "重置演示", "accent": UI.C.mint},
			]
	return []


func trigger_action(action_key: String) -> void:
	if not _loaded or _demo_game == null:
		return
	match action_key:
		"fire":
			_action_fire()
		"execute":
			_action_execute()
		"shield_break":
			_action_shield_break()
		"upgrade_pulse":
			_action_upgrade_pulse()
		"reset":
			_rebuild_scene(true)
		"slow":
			_action_status("slow")
		"poison":
			_action_status("poison")
		"burn":
			_action_status("burn")
		"weaken":
			_action_status("weaken")
		"execute_hit":
			_action_execute_hit()
		"kill":
			_action_enemy_kill()
		"boss_spawn":
			_action_boss_spawn()
		"boss_summon":
			_action_boss_summon()
		"boss_shield":
			_action_boss_shield()
		"boss_enrage":
			_action_boss_enrage()
		"boss_death_burst":
			_action_boss_death_burst()
		"boss_kill":
			_action_boss_kill()
		"mut_hit":
			_action_mut_hit()
		"mut_frenzy":
			_action_mut_frenzy()
		"mut_split":
			_action_mut_split()
		"mut_reset":
			_rebuild_scene(true)
		_:
			pass


func _trigger_primary_action() -> void:
	match _tab:
		"towers":
			trigger_action("fire")
		"enemies":
			trigger_action("execute_hit")
		"bosses":
			trigger_action("boss_spawn")
		"mutations":
			trigger_action("mut_hit")


func _action_fire() -> void:
	if _demo_game == null:
		return
	for t in _demo_game.towers:
		if t is Dictionary:
			t["cooldown"] = 0.0
	_step_game(0.0001)


func _action_execute() -> void:
	if _demo_game == null:
		return
	var target: Dictionary = {}
	if not _execute_primary.is_empty() and not bool(_execute_primary.get("_dead", false)):
		target = _execute_primary
	if target.is_empty():
		for rec in _dummy_recs:
			var de: Dictionary = rec["e"]
			if not bool(de.get("_dead", false)):
				target = de
				break
	if not target.is_empty():
		target["hp"] = float(target.get("max_hp", DUMMY_MAX_HP)) * EXECUTE_RATIO
		target["remaining"] = -1.0
		target["progress"] = 1000000.0
	for t in _demo_game.towers:
		if t is Dictionary:
			t["cooldown"] = 0.0
	_step_game(0.0001)


func _action_shield_break() -> void:
	var e: Dictionary = _first_shield_target()
	if e.is_empty():
		e = _first_alive_main()
	if e.is_empty() and not _dummy_recs.is_empty():
		e = _dummy_recs[0]["e"]
	if e.is_empty():
		return
	_shield_force_break(e)


func _shield_force_break(e: Dictionary) -> void:
	if e.is_empty() or bool(e.get("_dead", false)):
		return
	e["shield"] = 0.0
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	_demo_game.event.emit("shield_break", {"pos": pos})
	_demo_game.sfx.emit("shield_break")
	for rec in _shield_watch:
		if is_same(rec["e"], e):
			rec["broken"] = true
			rec["t"] = float(rec.get("delay", SHIELD_REGEN_DELAY))
			break


func _action_upgrade_pulse() -> void:
	if _demo_game == null:
		return
	var t: Dictionary = _main_tower
	var found: bool = false
	for tw in _demo_game.towers:
		if is_same(tw, t):
			found = true
			break
	if not found:
		t = _demo_game.towers[0] if not _demo_game.towers.is_empty() else {}
	if t.is_empty():
		return
	_demo_game.event.emit("upgrade", {
		"pos": t.get("pos", Vector2.ZERO),
		"type": str(t.get("type", "neutrophil")),
		"level": int(t.get("level", 1)),
		"branch": str(t.get("branch", "")),
	})
	_demo_game.sfx.emit("upgrade")


func _action_status(status_key: String) -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	match status_key:
		"slow":
			e["slow_timer"] = 4.0
			e["slow_factor"] = 0.65
			_demo_game.sfx.emit("shoot_frost")
		"poison":
			e["poison_timer"] = 5.0
			e["poison_dps"] = 9.0
		"burn":
			e["burn_timer"] = 5.0
			e["burn_dps"] = 9.0
		"weaken":
			e["vulnerable_timer"] = 5.0
			e["vulnerable_bonus"] = 0.35


func _action_execute_hit() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	_demo_game._damage(e, 320.0, null, false, true)


func _action_enemy_kill() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	_demo_game._damage(e, float(e.get("hp", 0.0)) + float(e.get("shield", 0.0)) + 100000.0, null)
	_check_respawn()


func _action_boss_spawn() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	e["age"] = 0.0
	_emit_boss_spawn(e)


func _action_boss_summon() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	var bv: Dictionary = Data.boss_variant_def(_boss_variant)
	var groups: Array = bv.get("summon", Data.ENEMIES["boss"].get("summon", []))
	if groups.is_empty():
		return
	_clear_extras()
	var grp: Dictionary = groups[_boss_summon_cycle % groups.size()]
	_boss_summon_cycle += 1
	var kind: String = str(grp.get("kind", "bacteria"))
	var count: int = int(grp.get("count", 2))
	var before: int = _demo_game.enemies.size()
	_demo_game._summon_children(e, kind, count)
	var added: Array = []
	for i in range(before, _demo_game.enemies.size()):
		added.append(_demo_game.enemies[i])
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	_track_extras(added, pos)
	_demo_game.event.emit("boss_skill", {"skill": "summon", "pos": pos, "kind": kind, "variant": _boss_variant})
	_demo_game.sfx.emit("boss_skill")


func _action_boss_shield() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	var shm: float = float(e.get("shield_max", 0.0))
	e["shield"] = shm
	e["shield_pulsed"] = true
	for rec in _shield_watch:
		if is_same(rec["e"], e):
			rec["broken"] = false
			break
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	_demo_game.event.emit("boss_skill", {"skill": "shield_pulse", "pos": pos, "amount": shm, "variant": _boss_variant})
	_demo_game.sfx.emit("boss_skill")


func _action_boss_enrage() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	e["hp"] = float(e.get("max_hp", ENTITY_MAX_HP)) * 0.24
	e["enraged"] = false
	_boss_enrage_lock = true
	_step_game(0.0001)


func _action_boss_death_burst() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	var bv: Dictionary = Data.boss_variant_def(_boss_variant)
	var db: Dictionary = bv.get("death_burst", {"kind": "spore", "count": 4})
	var kind: String = str(db.get("kind", "spore"))
	var count: int = int(db.get("count", 4))
	_clear_extras()
	var before: int = _demo_game.enemies.size()
	_demo_game._summon_children(e, kind, count)
	var added: Array = []
	for i in range(before, _demo_game.enemies.size()):
		added.append(_demo_game.enemies[i])
	var pos: Vector2 = e.get("pos", Vector2.ZERO)
	_track_extras(added, pos)
	_demo_game.event.emit("boss_skill", {"skill": "death_burst", "pos": pos, "kind": kind, "variant": _boss_variant})
	_demo_game.sfx.emit("boss_skill")


func _action_boss_kill() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	_clear_extras()
	_demo_game._damage(e, float(e.get("hp", 0.0)) + float(e.get("shield", 0.0)) + 100000.0, null)
	_check_respawn()


func _action_mut_hit() -> void:
	var e: Dictionary = _first_alive_main()
	if e.is_empty():
		return
	_demo_game._damage(e, 260.0, null)


func _action_mut_frenzy() -> void:
	for rec in _main_recs:
		var e: Dictionary = rec["e"]
		if bool(e.get("_dead", false)):
			continue
		e["hp"] = float(e.get("max_hp", ENTITY_MAX_HP)) * 0.45
		e["flash"] = 0.1
	_step_game(0.0001)


func _action_mut_split() -> void:
	var target: Dictionary = {}
	for rec in _main_recs:
		var e: Dictionary = rec["e"]
		if not bool(e.get("_dead", false)) and str(e.get("kind", "")) == "splitter":
			target = e
			break
	if target.is_empty():
		target = _first_alive_main()
	if target.is_empty():
		return
	_demo_game._damage(target, float(target.get("hp", 0.0)) + float(target.get("shield", 0.0)) + 100000.0, null)
	_check_respawn()


# ══════════════════════════════════════════════════════════
# 选择与导航
# ══════════════════════════════════════════════════════════

func _flash_press(key: String) -> void:
	_press_key = key
	_press_t = 0.12


func _cycle_speed() -> void:
	if _demo_speed < 0.75:
		_demo_speed = 1.0
	elif _demo_speed < 1.5:
		_demo_speed = 2.0
	else:
		_demo_speed = 0.5


func _click_tower_card(type_key: String) -> void:
	if not Data.TOWERS.has(type_key):
		return
	if type_key == _tower_type:
		return
	_tower_type = type_key
	if _tower_level >= 2:
		var bs: Array = Data.TOWERS[type_key].get("branches", [])
		var keys: Array = []
		for b in bs:
			if b is Dictionary:
				keys.append(str(b.get("key", "")))
		if not keys.has(_tower_branch):
			_tower_branch = str(keys[0]) if not keys.is_empty() else ""
	else:
		_tower_branch = ""
	_rebuild_scene(true)


func _click_level(lv: int) -> void:
	lv = clampi(lv, 1, 3)
	_tower_level = lv
	if lv == 1:
		_tower_branch = ""
	else:
		var bs: Array = Data.TOWERS.get(_tower_type, {}).get("branches", [])
		var keys: Array = []
		for b in bs:
			if b is Dictionary:
				keys.append(str(b.get("key", "")))
		if not keys.has(_tower_branch):
			_tower_branch = str(keys[0]) if not keys.is_empty() else ""
	_rebuild_scene(true)


func _cycle_list_selection(step: int) -> void:
	match _tab:
		"towers":
			var idx: int = Data.TOWER_ORDER.find(_tower_type)
			var nxt: int = posmod(idx + step, Data.TOWER_ORDER.size())
			_click_tower_card(str(Data.TOWER_ORDER[nxt]))
		"enemies":
			var idx_e: int = Data.ENEMY_ORDER.find(_enemy_kind)
			var nxt_e: int = posmod(idx_e + step, Data.ENEMY_ORDER.size())
			select_enemy(str(Data.ENEMY_ORDER[nxt_e]))
		"bosses":
			var idx_b: int = Data.BOSS_VARIANT_ORDER.find(_boss_variant)
			var nxt_b: int = posmod(idx_b + step, Data.BOSS_VARIANT_ORDER.size())
			select_boss(str(Data.BOSS_VARIANT_ORDER[nxt_b]))
		"mutations":
			var idx_m: int = Data.MUTATION_ORDER.find(_mutation_key)
			var nxt_m: int = posmod(idx_m + step, Data.MUTATION_ORDER.size())
			select_mutation(str(Data.MUTATION_ORDER[nxt_m]))


# ══════════════════════════════════════════════════════════
# 文本数据（舞台信息条 / 左侧面板）
# ══════════════════════════════════════════════════════════

func _tab_accent(tab_key: String = "") -> Color:
	var k: String = tab_key if tab_key != "" else _tab
	match k:
		"towers":
			return UI.C.cyan
		"enemies":
			return UI.C.pink
		"bosses":
			return UI.C.gold
		"mutations":
			return UI.C.mint
	return UI.C.cyan


func _tab_label() -> String:
	var idx: int = TAB_KEYS.find(_tab)
	if idx < 0 or idx >= TAB_LABELS.size():
		return ""
	return TAB_LABELS[idx]


func _left_header() -> String:
	match _tab:
		"towers":
			return "防御塔（30 形态）"
		"enemies":
			return "病原体（9 种）"
		"bosses":
			return "首领变体（4 档）"
		"mutations":
			return "变异类型（6 种）"
	return ""


func _selected_color() -> Color:
	match _tab:
		"towers":
			var def: Dictionary = Data.TOWERS.get(_tower_type, {})
			return def.get("color", UI.C.cyan)
		"enemies":
			var edef: Dictionary = Data.ENEMIES.get(_enemy_kind, {})
			return edef.get("color", UI.C.pink)
		"bosses":
			var bv: Dictionary = Data.BOSS_VARIANTS.get(_boss_variant, {})
			return bv.get("color", UI.C.gold)
		"mutations":
			var md: Dictionary = Data.MUTATIONS.get(_mutation_key, {})
			return md.get("color", UI.C.mint)
	return UI.C.cyan


func _tower_cfg() -> Dictionary:
	if not Data.TOWERS.has(_tower_type):
		return {}
	var lv: int = clampi(_tower_level, 1, 3)
	var br: String = _tower_branch if lv >= 2 else ""
	return Data.tower_config(_tower_type, lv, br)


func _selected_title() -> String:
	match _tab:
		"towers":
			var def: Dictionary = Data.TOWERS.get(_tower_type, {})
			var s: String = "%s · Lv.%d" % [str(def.get("name", "")), _tower_level]
			if _tower_level >= 2:
				var b: Dictionary = Data.tower_branch(_tower_type, _tower_branch)
				if not b.is_empty():
					s += " · " + str(b.get("name", ""))
			if _tower_type != "dendritic" and _aura_buff:
				s += " · 光环增幅"
			return s
		"enemies":
			var edef: Dictionary = Data.ENEMIES.get(_enemy_kind, {})
			return "%s · %s" % [str(edef.get("name", "")), _enemy_tags(_enemy_kind)]
		"bosses":
			var bv: Dictionary = Data.BOSS_VARIANTS.get(_boss_variant, {})
			return "T%d %s · 出现波次 W%d" % [int(bv.get("tier", 1)), str(bv.get("name", "")), _boss_wave(_boss_variant)]
		"mutations":
			var md: Dictionary = Data.MUTATIONS.get(_mutation_key, {})
			return "%s · 变异演示" % str(md.get("name", ""))
	return ""


func _selected_stats() -> String:
	match _tab:
		"towers":
			var cfg: Dictionary = _tower_cfg()
			var shape: String = str(cfg.get("shape", "single"))
			if shape == "aura":
				return "光环半径 %d · 伤害 x%.2f · 射程 x%.2f · 攻速 x%.2f" % [
					int(round(float(cfg.get("range", 0.0)))),
					float(cfg.get("damage_mult", 1.0)),
					float(cfg.get("range_mult", 1.0)),
					float(cfg.get("cd_mult", 1.0)),
				]
			var dmg: String = "伤害 %.1f" % float(cfg.get("damage", 0.0))
			if cfg.has("burst") and int(cfg.get("burst", 1)) > 1:
				dmg += " x%d" % int(cfg.get("burst", 1))
			return "%s · 射程 %d · 间隔 %.2fs" % [dmg, int(round(float(cfg.get("range", 0.0)))), float(cfg.get("cooldown", 1.0))]
		"enemies":
			var edef: Dictionary = Data.ENEMIES.get(_enemy_kind, {})
			return "血量 %.0f · 速度 %.0f · 漏怪 -%d" % [float(edef.get("hp", 0.0)), float(edef.get("speed", 0.0)), int(edef.get("leak", 1))]
		"bosses":
			var bv: Dictionary = Data.BOSS_VARIANTS.get(_boss_variant, {})
			return "血量 x%.2f · 移速 x%.2f · 护盾 x%.2f" % [float(bv.get("hp_mult", 1.0)), float(bv.get("speed_mult", 1.0)), float(bv.get("shield_mult", 1.0))]
		"mutations":
			var md: Dictionary = Data.MUTATIONS.get(_mutation_key, {})
			return str(md.get("short", ""))
	return ""


func _selected_desc() -> String:
	match _tab:
		"towers":
			var def: Dictionary = Data.TOWERS.get(_tower_type, {})
			var cfg: Dictionary = _tower_cfg()
			var s: String = str(def.get("desc", ""))
			var tag: String = _tower_feature_tag(cfg)
			if tag != "":
				s += " · " + tag
			if _tower_type == "dendritic":
				s += " · 已放置 3 座输出塔演示光环连线"
			elif _aura_buff:
				s += " · 已放置 Lv.3 树突细胞增幅本塔"
			else:
				s += " · 可开「光环增益」对比增幅"
			return s
		"enemies":
			return "%s · 底部按钮可触发状态与击杀" % Data.enemy_role_desc(_enemy_kind)
		"bosses":
			var bv: Dictionary = Data.BOSS_VARIANTS.get(_boss_variant, {})
			return "机制：%s · 应对：%s" % [str(bv.get("subtitle", "")), str(bv.get("counter", ""))]
		"mutations":
			var md: Dictionary = Data.MUTATIONS.get(_mutation_key, {})
			return "%s · 应对：%s" % [str(md.get("desc", "")), str(md.get("counter", ""))]
	return ""


func _boss_wave(vkey: String) -> int:
	return int(BOSS_WAVES.get(vkey, 0))


func _enemy_tags(kind: String) -> String:
	var def: Dictionary = Data.ENEMIES.get(kind, {})
	if def.is_empty():
		return ""
	var tags: Array = []
	if bool(def.get("flying", false)):
		tags.append("飞行")
	if def.has("shield"):
		tags.append("护盾")
	if def.has("split"):
		tags.append("分裂")
	if def.has("sprint"):
		tags.append("冲刺")
	if bool(def.get("is_boss", false)):
		tags.append("首领")
	if tags.is_empty():
		tags.append("地面")
	var out: String = ""
	for i in range(tags.size()):
		if i > 0:
			out += " · "
		out += str(tags[i])
	return out


func _tower_feature_tag(cfg: Dictionary) -> String:
	var shape: String = str(cfg.get("shape", "single"))
	match shape:
		"aura":
			return "强化附近友方塔"
		"sniper":
			if cfg.has("execute_threshold"):
				return "处决 ≤%d%% 血 · 伤害 x%.1f · 对首领 x%.1f" % [
					int(round(float(cfg.get("execute_threshold", 0.25)) * 100.0)),
					float(cfg.get("execute_mult", 1.0)),
					float(cfg.get("boss_bonus", 1.0)),
				]
			return "超远狙击 · 对首领 x%.1f" % float(cfg.get("boss_bonus", 1.0))
		"rail":
			return "直线贯穿 %.0f 宽 · 对首领 x%.1f" % [float(cfg.get("beam_width", 26.0)), float(cfg.get("boss_bonus", 1.0))]
		"laser":
			return "直线贯穿 %.0f 宽" % float(cfg.get("beam_width", 22.0))
		"chain":
			var s: String = "弹射 %d 次 · 连锁 %.0f" % [int(cfg.get("chain_count", 3)), float(cfg.get("chain_range", 95.0))]
			if cfg.has("vulnerable_bonus"):
				s += " · 虚弱 +%d%%" % int(round(float(cfg.get("vulnerable_bonus", 0.0)) * 100.0))
			return s
		"cone":
			var s2: String = "扇形 %d°" % int(round(float(cfg.get("cone_deg", 60.0))))
			if cfg.has("burn_dps"):
				s2 += " · 灼烧 %.0f/s" % float(cfg.get("burn_dps", 0.0))
			if cfg.has("slow_factor"):
				s2 += " · 减速 %d%%" % int(round(float(cfg.get("slow_factor", 0.0)) * 100.0))
			return s2
		"splash":
			var s3: String = "范围 %.0f · 减速 %d%%" % [float(cfg.get("splash_radius", 58.0)), int(round(float(cfg.get("slow_factor", 0.45)) * 100.0))]
			if cfg.has("pool_dps"):
				s3 += " · 腐蚀池 %.0f/s" % float(cfg.get("pool_dps", 0.0))
			if cfg.has("poison_dps"):
				s3 += " · 附毒 %.0f/s" % float(cfg.get("poison_dps", 0.0))
			return s3
		"single":
			if cfg.has("burst") and int(cfg.get("burst", 1)) > 1:
				return "连射 x%d" % int(cfg.get("burst", 1))
			return "高速单体射击"
	return ""


func _speed_text() -> String:
	if _demo_speed < 0.75:
		return "倍速: 0.5x"
	if _demo_speed < 1.5:
		return "倍速: 1x"
	return "倍速: 2x"


# ══════════════════════════════════════════════════════════
# 覆盖层绘制（玻璃拟态顶栏 / 左栏 / 信息条 / 底部动作栏）
# ══════════════════════════════════════════════════════════

func _draw_overlay(ci: CanvasItem) -> void:
	if not _open:
		return
	var mouse: Vector2 = get_local_mouse_position()
	_draw_top_bar(ci, mouse)
	_draw_left_panel(ci, mouse)
	_draw_stage_info(ci)
	_draw_boss_banner(ci)
	_draw_action_bar(ci, mouse)


func _draw_top_bar(ci: CanvasItem, mouse: Vector2) -> void:
	var bar: Rect2 = top_bar_rect()
	UI.draw_panel(ci, bar, {"radius": 14, "level": 0, "accent": UI.C.cyan, "alpha": 0.92, "glow": true})
	_draw_dot(ci, Vector2(bar.position.x + 20.0, bar.position.y + 24.0), UI.C.cyan, UI.C.white, 4.5)
	_text(ci, Vector2(bar.position.x + 30.0, bar.position.y + 32.0), "特效演武场", 22, UI.C.text)
	for i in range(TAB_KEYS.size()):
		var r: Rect2 = tab_rect(i)
		var tk: String = TAB_KEYS[i]
		var selected: bool = tk == _tab
		var hovered: bool = r.has_point(mouse)
		UI.draw_segment(ci, r, selected, hovered, _tab_accent(tk), 10)
		var tcol: Color = UI.C.white if selected else (UI.C.text if hovered else UI.C.text_sub)
		_center_text(ci, r, TAB_LABELS[i], 14, tcol)

	var srect: Rect2 = sfx_button_rect()
	var sstate: String = _btn_state("sfx", srect, mouse)
	var sdrawn: Rect2 = UI.draw_button(ci, srect, sstate, {"variant": "default", "radius": 10})
	_draw_dot(ci, Vector2(sdrawn.position.x + 18.0, sdrawn.get_center().y), (UI.C.mint if _sfx_enabled else UI.C.text_dim), UI.C.white, 4.0)
	_text(ci, Vector2(sdrawn.position.x + 30.0, sdrawn.position.y + 23.0), "音效: %s" % ("开" if _sfx_enabled else "关"), 13, UI.C.text if _sfx_enabled else UI.C.text_sub)

	var sprect: Rect2 = speed_button_rect()
	var spstate: String = _btn_state("speed", sprect, mouse)
	var spdrawn: Rect2 = UI.draw_button(ci, sprect, spstate, {"variant": "default", "radius": 10})
	_draw_dot(ci, Vector2(spdrawn.position.x + 18.0, spdrawn.get_center().y), UI.C.gold if _demo_speed != 1.0 else UI.C.text_dim, UI.C.white, 4.0)
	_text(ci, Vector2(spdrawn.position.x + 30.0, spdrawn.position.y + 23.0), _speed_text(), 13, UI.C.text)

	var crect: Rect2 = close_button_rect()
	var cstate: String = _btn_state("close", crect, mouse)
	var cdrawn: Rect2 = UI.draw_button(ci, crect, cstate, {"variant": "default", "radius": 10})
	_center_text(ci, cdrawn, "返回标题 [Esc]", 13, UI.C.text)


func _draw_left_panel(ci: CanvasItem, mouse: Vector2) -> void:
	var panel: Rect2 = left_panel_rect()
	UI.draw_panel(ci, panel, {"radius": 14, "level": 0, "accent": _tab_accent(), "alpha": 0.92, "glow": true})
	_text(ci, Vector2(panel.position.x + 12.0, panel.position.y + 22.0), _left_header(), 15, UI.C.text)
	ci.draw_line(Vector2(panel.position.x + 12.0, panel.position.y + 30.0), Vector2(panel.end.x - 12.0, panel.position.y + 30.0), Color(UI.C.border.r, UI.C.border.g, UI.C.border.b, 0.28), 1.0, true)
	match _tab:
		"towers":
			_draw_towers_panel(ci, mouse)
		"enemies":
			_draw_enemies_panel(ci, mouse)
		"bosses":
			_draw_bosses_panel(ci, mouse)
		"mutations":
			_draw_mutations_panel(ci, mouse)


func _draw_towers_panel(ci: CanvasItem, mouse: Vector2) -> void:
	for i in range(Data.TOWER_ORDER.size()):
		var type_key: String = str(Data.TOWER_ORDER[i])
		var def: Dictionary = Data.TOWERS[type_key]
		var rect: Rect2 = list_item_rect(i)
		var selected: bool = type_key == _tower_type
		var hovered: bool = rect.has_point(mouse)
		_draw_card(ci, rect, selected, hovered, def.get("color", UI.C.cyan))
		_draw_dot(ci, Vector2(rect.position.x + 14.0, rect.get_center().y), def.get("color", UI.C.cyan), def.get("accent", UI.C.white), 6.5)
		_text(ci, Vector2(rect.position.x + 28.0, rect.position.y + 15.0), str(def.get("name", "")), 14, UI.C.text)
		_text(ci, Vector2(rect.position.x + 28.0, rect.position.y + 29.0), str(def.get("desc", "")), 11, UI.C.text_sub)

	_text(ci, Vector2(28.0, 352.0), "等级", 12, UI.C.text_dim)
	for i in range(3):
		var lv_rect: Rect2 = level_button_rect(i)
		var lv: int = i + 1
		var sel: bool = _tower_level == lv
		var hov: bool = lv_rect.has_point(mouse)
		UI.draw_segment(ci, lv_rect, sel, hov, UI.C.cyan, 8)
		_center_text(ci, lv_rect, "Lv.%d" % lv, 13, UI.C.white if sel else (UI.C.text if hov else UI.C.text_sub))

	_text(ci, Vector2(28.0, 404.0), "进化分支", 12, UI.C.text_dim)
	if _tower_level >= 2:
		var branches: Array = Data.TOWERS.get(_tower_type, {}).get("branches", [])
		for i in range(mini(branches.size(), 2)):
			var b: Dictionary = branches[i]
			var bk: String = str(b.get("key", ""))
			var br_rect: Rect2 = branch_button_rect(i)
			var sel_b: bool = bk == _tower_branch
			var hov_b: bool = br_rect.has_point(mouse)
			var bstate: String = "selected" if sel_b else ("hover" if hov_b else "normal")
			var bdrawn: Rect2 = UI.draw_button(ci, br_rect, bstate, {"variant": "default" if not sel_b else "default", "radius": 9})
			var side: String = "左" if i == 0 else "右"
			_text(ci, Vector2(bdrawn.position.x + 10.0, bdrawn.position.y + 16.0), "%s · %s" % [side, str(b.get("name", ""))], 13, UI.C.white if sel_b else UI.C.text)
			_text(ci, Vector2(bdrawn.position.x + 10.0, bdrawn.position.y + 30.0), str(b.get("desc", "")), 10, UI.C.text_sub)
	else:
		var hr: Rect2 = Rect2(16.0, 410.0, 224.0, 78.0)
		UI.draw_panel(ci, hr, {"radius": 10, "level": 1, "accent": UI.C.gold, "glow": false, "shadow": false})
		_center_text_at(ci, hr.get_center().x, hr.position.y + 23.0, "当前为 Lv.1 基础形态", 12, UI.C.text_sub)
		_center_text_at(ci, hr.get_center().x, hr.position.y + 43.0, "切 Lv.2 / Lv.3 查看进化分支", 12, UI.C.gold)
		var bs0: Array = Data.TOWERS.get(_tower_type, {}).get("branches", [])
		var bnames: Array = []
		for bb in bs0:
			if bb is Dictionary:
				bnames.append(str(bb.get("name", "")))
		var btxt: String = "分支："
		for bi in range(bnames.size()):
			if bi > 0:
				btxt += " / "
			btxt += str(bnames[bi])
		_center_text_at(ci, hr.get_center().x, hr.position.y + 63.0, btxt, 10, UI.C.text_dim)

	var ar: Rect2 = aura_button_rect()
	var a_sel: bool = _aura_buff
	var a_hov: bool = ar.has_point(mouse)
	var a_state: String = "selected" if a_sel else ("hover" if a_hov else "normal")
	var a_drawn: Rect2 = UI.draw_button(ci, ar, a_state, {"variant": "default", "radius": 9})
	_draw_dot(ci, Vector2(a_drawn.position.x + 16.0, a_drawn.get_center().y), UI.C.gold, Color(1.0, 0.96, 0.78), 4.5)
	_text(ci, Vector2(a_drawn.position.x + 28.0, a_drawn.position.y + 23.0), "光环增益：%s" % ("开" if a_sel else "关"), 13, UI.C.white if a_sel else UI.C.text)
	_text_right(ci, a_drawn.end.x - 10.0, a_drawn.position.y + 23.0, ("追加输出塔" if _tower_type == "dendritic" else "树突细胞"), 10, UI.C.text_sub)


func _draw_enemies_panel(ci: CanvasItem, mouse: Vector2) -> void:
	for i in range(Data.ENEMY_ORDER.size()):
		var kind: String = str(Data.ENEMY_ORDER[i])
		var def: Dictionary = Data.ENEMIES[kind]
		var rect: Rect2 = list_item_rect(i)
		var selected: bool = kind == _enemy_kind
		var hovered: bool = rect.has_point(mouse)
		_draw_card(ci, rect, selected, hovered, def.get("color", UI.C.pink))
		_draw_dot(ci, Vector2(rect.position.x + 14.0, rect.get_center().y), def.get("color", UI.C.pink), def.get("accent", UI.C.white), 6.5)
		_text(ci, Vector2(rect.position.x + 28.0, rect.position.y + 19.0), str(def.get("name", "")), 14, UI.C.text)
		_text(ci, Vector2(rect.position.x + 28.0, rect.position.y + 34.0), _enemy_tags(kind), 11, UI.C.text_sub)


func _draw_bosses_panel(ci: CanvasItem, mouse: Vector2) -> void:
	for i in range(Data.BOSS_VARIANT_ORDER.size()):
		var vkey: String = str(Data.BOSS_VARIANT_ORDER[i])
		var bv: Dictionary = Data.BOSS_VARIANTS[vkey]
		var rect: Rect2 = list_item_rect(i)
		var selected: bool = vkey == _boss_variant
		var hovered: bool = rect.has_point(mouse)
		_draw_card(ci, rect, selected, hovered, bv.get("color", UI.C.gold))
		_draw_dot(ci, Vector2(rect.position.x + 16.0, rect.position.y + 19.0), bv.get("color", UI.C.gold), bv.get("accent", UI.C.white), 6.5)
		var chip: Rect2 = Rect2(rect.position.x + 30.0, rect.position.y + 9.0, 26.0, 18.0)
		UI.draw_chip(ci, chip, bv.get("color", UI.C.gold), {"alpha": 1.0, "radius": 6})
		_center_text(ci, chip, "T%d" % int(bv.get("tier", 1)), 10, UI.C.white)
		_text(ci, Vector2(rect.position.x + 62.0, rect.position.y + 23.0), str(bv.get("name", "")), 14, UI.C.text)
		var wrect: Rect2 = Rect2(rect.end.x - 44.0, rect.position.y + 9.0, 36.0, 18.0)
		UI.draw_chip(ci, wrect, UI.C.gold, {"alpha": 1.0, "radius": 6})
		_center_text(ci, wrect, "W%d" % _boss_wave(vkey), 10, UI.C.gold)
		var lines: Array = _wrap_text_px(str(bv.get("subtitle", "")), 10, 206.0)
		var drawn_lines: int = mini(lines.size(), 2)
		for li in range(drawn_lines):
			var sub_line: String = str(lines[li])
			if li == drawn_lines - 1 and lines.size() > drawn_lines:
				sub_line = _fit_text(sub_line + "…", 10, 206.0)
			_text(ci, Vector2(rect.position.x + 10.0, rect.position.y + 43.0 + float(li) * 13.0), sub_line, 10, UI.C.text_sub)
		var counter_line: String = _fit_text("应对：" + str(bv.get("counter", "")), 10, 206.0)
		_text(ci, Vector2(rect.position.x + 10.0, rect.position.y + 48.0 + float(drawn_lines) * 13.0), counter_line, 10, UI.C.text_dim)


func _draw_mutations_panel(ci: CanvasItem, mouse: Vector2) -> void:
	for i in range(Data.MUTATION_ORDER.size()):
		var mkey: String = str(Data.MUTATION_ORDER[i])
		var md: Dictionary = Data.MUTATIONS[mkey]
		var rect: Rect2 = list_item_rect(i)
		var selected: bool = mkey == _mutation_key
		var hovered: bool = rect.has_point(mouse)
		var mcol: Color = md.get("color", UI.C.mint)
		_draw_card(ci, rect, selected, hovered, mcol)
		_draw_dot(ci, Vector2(rect.position.x + 14.0, rect.position.y + 19.0), mcol, mcol.lightened(0.4), 6.5)
		_text(ci, Vector2(rect.position.x + 28.0, rect.position.y + 21.0), str(md.get("name", "")), 14, UI.C.text)
		_text(ci, Vector2(rect.position.x + 28.0, rect.position.y + 38.0), str(md.get("short", "")), 11, mcol.lightened(0.25))
		var wl: Array = _wrap_text_px(str(md.get("desc", "")), 10, 202.0)
		if not wl.is_empty():
			var dline: String = str(wl[0])
			if wl.size() > 1:
				dline += "…"
			_text(ci, Vector2(rect.position.x + 10.0, rect.position.y + 54.0), _fit_text(dline, 10, 206.0), 10, UI.C.text_dim)


func _draw_stage_info(ci: CanvasItem) -> void:
	var r: Rect2 = stage_info_rect()
	var col: Color = _selected_color()
	UI.draw_panel(ci, r, {"radius": 12, "level": 0, "accent": col, "alpha": 0.93, "glow": true})
	_draw_dot(ci, Vector2(r.position.x + 16.0, r.position.y + 17.0), col, col.lightened(0.45), 5.0)
	_text(ci, Vector2(r.position.x + 28.0, r.position.y + 21.0), _selected_title(), 16, UI.C.text)
	_text_right(ci, r.end.x - 16.0, r.position.y + 20.0, _selected_stats(), 11, UI.C.text_sub)
	var desc_text: String = _fit_text(_selected_desc(), 11, r.size.x - 44.0)
	_text(ci, Vector2(r.position.x + 28.0, r.position.y + 38.0), desc_text, 11, UI.C.text_sub)


func _draw_boss_banner(ci: CanvasItem) -> void:
	if _tab != "bosses":
		return
	var boss: Dictionary = _first_alive_main()
	if boss.is_empty():
		return
	var bv: Dictionary = Data.boss_variant_def(_boss_variant)
	if bv.is_empty():
		return
	var r: Rect2 = boss_banner_rect()
	var col: Color = bv.get("color", UI.C.red)
	var acc: Color = bv.get("accent", UI.C.gold)
	var pulse: float = 0.5 + 0.5 * sin(_time * 6.0)
	UI.draw_panel(ci, r, {"radius": 10, "level": 2, "accent": col, "alpha": 0.92 + 0.06 * pulse, "glow": true})
	_draw_diamond(ci, Vector2(r.position.x + 20.0, r.get_center().y), 7.0 + 1.5 * pulse, col)
	_draw_diamond(ci, Vector2(r.end.x - 20.0, r.get_center().y), 7.0 + 1.5 * pulse, acc)
	var txt: String = "首领警报 · T%d %s · 狂暴阈值 %d%% 血" % [
		int(bv.get("tier", 1)), str(bv.get("name", "")), int(round(float(bv.get("enrage_threshold", 0.3)) * 100.0)),
	]
	_center_text(ci, r, txt, 13, col.lerp(UI.C.white, 0.42 + 0.26 * pulse))


func _draw_action_bar(ci: CanvasItem, mouse: Vector2) -> void:
	var bar: Rect2 = action_bar_rect()
	UI.draw_panel(ci, bar, {"radius": 14, "level": 0, "accent": _tab_accent(), "alpha": 0.92, "glow": true})
	_text(ci, Vector2(bar.position.x + 12.0, bar.position.y + 17.0), "快捷演示 · " + _tab_label(), 12, UI.C.text_dim)
	var acts: Array = _actions_for_tab()
	for i in range(acts.size()):
		var r: Rect2 = action_button_rect(i)
		var a: Dictionary = acts[i]
		var akey: String = str(a.get("key", ""))
		var state: String = _btn_state("act_" + akey, r, mouse)
		var accent: Color = a.get("accent", UI.C.cyan)
		var drawn: Rect2 = UI.draw_button(ci, r, state, {"variant": "default", "radius": 10})
		ci.draw_rect(Rect2(drawn.position.x + 1.0, drawn.position.y + 8.0, 3.0, drawn.size.y - 16.0), accent)
		var tcol: Color = UI.C.white if state == "pressed" else UI.C.text
		_center_text(ci, drawn, str(a.get("label", "")), 14, tcol)


# ── 绘制小工具 ────────────────────────────────────────────

func _btn_state(key: String, rect: Rect2, mouse: Vector2) -> String:
	if _press_t > 0.0 and _press_key == key:
		return "pressed"
	if rect.has_point(mouse):
		return "hover"
	return "normal"


func _draw_card(ci: CanvasItem, rect: Rect2, selected: bool, hovered: bool, accent: Color) -> void:
	if selected:
		UI.draw_panel(ci, rect, {"radius": 10, "level": 2, "accent": accent, "glow": true})
	else:
		UI.draw_panel(ci, rect, {"radius": 10, "level": 1, "accent": accent, "glow": false, "shadow": false})
		if hovered:
			UI.draw_style_box_simple(ci, rect, Color(accent.r, accent.g, accent.b, 0.10), Color(accent.r, accent.g, accent.b, 0.62), 10, 1, 1.0)


func _draw_dot(ci: CanvasItem, center: Vector2, col: Color, accent: Color, radius: float) -> void:
	ci.draw_circle(center, radius + 2.0, Color(col.r, col.g, col.b, 0.22))
	ci.draw_circle(center, radius, col)
	ci.draw_circle(center + Vector2(-radius * 0.28, -radius * 0.28), maxf(radius * 0.36, 1.0), accent)
	ci.draw_arc(center, radius + 2.5, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.75), 1.2, true)


func _draw_diamond(ci: CanvasItem, center: Vector2, radius: float, col: Color) -> void:
	var pts := PackedVector2Array([
		center + Vector2(0.0, -radius),
		center + Vector2(radius, 0.0),
		center + Vector2(0.0, radius),
		center + Vector2(-radius, 0.0),
	])
	ci.draw_colored_polygon(pts, col)


func _text(ci: CanvasItem, pos: Vector2, text: String, size: int, col: Color) -> void:
	ci.draw_string(UI.font(), pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _text_right(ci: CanvasItem, right_x: float, baseline: float, text: String, size: int, col: Color) -> void:
	var tw: float = UI.text_width(text, size)
	ci.draw_string(UI.font(), Vector2(right_x - tw, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _center_text(ci: CanvasItem, rect: Rect2, text: String, size: int, col: Color) -> void:
	_center_text_at(ci, rect.get_center().x, rect.position.y + rect.size.y * 0.5 + float(size) * 0.36, text, size, col)


func _center_text_at(ci: CanvasItem, cx: float, baseline: float, text: String, size: int, col: Color) -> void:
	var tw: float = UI.text_width(text, size)
	ci.draw_string(UI.font(), Vector2(cx - tw * 0.5, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _fit_text(text: String, size: int, max_w: float) -> String:
	if UI.text_width(text, size) <= max_w:
		return text
	var cur: String = text
	while cur.length() > 1 and UI.text_width(cur + "…", size) > max_w:
		cur = cur.substr(0, cur.length() - 1)
	return cur + "…"


func _wrap_text_px(text: String, size: int, max_w: float) -> Array:
	var out: Array = []
	var cur: String = ""
	for i in range(text.length()):
		var ch: String = text.substr(i, 1)
		var cand: String = cur + ch
		if cur != "" and UI.text_width(cand, size) > max_w:
			out.append(cur)
			cur = ch
		else:
			cur = cand
	if cur != "":
		out.append(cur)
	return out
