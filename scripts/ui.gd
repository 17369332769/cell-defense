extends Node2D
## 细胞阵地 v3 —— 界面层（顶部 HUD / 6 卡建造栏 / 塔详情与分支升级 / 标题页选图选难度选模式 / 暂停 / 结算 / 波次预告 / Boss 警告）
## 全部用 _draw() 程序化绘制，不依赖外部图片素材。
## 用法：main 设置 ui.game 后 add_child(ui)，并把 game.event 连到 on_event；
## 每帧读取 selected_build_type / selected_tower，鼠标点击先交给 handle_click(pos)。

const Data := preload("res://scripts/data.gd")

## 顶栏静音按钮点击时发出；main.gd 把它接到 audio.toggle_mute()（UI 不直接依赖音频模块）。
signal mute_requested

# ── 布局常量（绘制与点击命中共用同一套，避免错位）──────
const CARD_SIZE := Vector2(168, 72)
const CARD_GAP := 6.0
const CARD_Y := 568.0
const MENU_START_RECT := Rect2(456, 400, 240, 52)
const MAP_CARD_SIZE := Vector2(246, 110)
const MAP_CARD_GAP := 12.0
const MAP_CARD_Y := 186.0
const PAUSE_PANEL_RECT := Rect2(376, 158, 400, 332)
const PAUSE_RESUME_RECT := Rect2(426, 270, 300, 48)
const PAUSE_RESTART_RECT := Rect2(426, 330, 300, 48)
const PAUSE_BACK_RECT := Rect2(426, 390, 300, 48)
const RESULT_PANEL_RECT := Rect2(296, 122, 560, 404)
const RESULT_RESTART_RECT := Rect2(369, 444, 200, 46)
const RESULT_MENU_RECT := Rect2(583, 444, 200, 46)
const BOSS_WARN_RECT := Rect2(346, 76, 460, 60)
const BOSS_WARN_DURATION := 2.6

var game
var selected_build_type: String = "neutrophil"   # 当前待放置的塔类型 key（main 每帧读取）
var selected_tower: Dictionary = {}              # 当前选中的已放置塔（game.towers 里的同一引用）

var _time: float = 0.0
var _mouse_pos: Vector2 = Vector2.ZERO
var _hover_id: String = ""
var _cursor_pointing: bool = false
var _boss_warn_t: float = 0.0                    # Boss 警告横幅剩余显示时间（秒）

# ── v4：静音状态（main 每帧同步 audio.muted 到 muted）────────
var muted: bool = false

# ── v4：新手三步引导（首次进入标题页/游戏时出现，可跳过，完成后持久化）──
var tutorial_path: String = "user://tutorial.cfg"  # 可覆盖以便测试隔离
var tutorial_active: bool = false                  # 当前是否正在显示引导
var tutorial_step: int = 0                         # 1/2/3 = 当前步骤；0 = 未激活
var tutorial_done: bool = false                    # 是否已完成/跳过（持久化）
var _tutorial_loaded: bool = false
var _tutorial_loaded_path: String = ""


# ── 公共接口 ────────────────────────────────────────────

func _ready() -> void:
	# 只在已绑定 game 时读取引导存档（独立 UI 实例 game==null 时不触碰 user:// 文件）
	if game != null:
		_ensure_tutorial_loaded()


func select_build(type_key: String) -> void:
	if not Data.TOWER_ORDER.has(type_key):
		return
	selected_build_type = type_key
	selected_tower = {}
	if game != null:
		game.emit_sfx("click")


func toggle_pause() -> void:
	if game == null:
		return
	if game.state != "ready" and game.state != "fighting":
		return
	game.paused = not game.paused
	game.emit_sfx("click")


func cycle_speed() -> void:
	if game == null:
		return
	if game.state != "ready" and game.state != "fighting":
		return
	if game.speed < 1.5:
		game.speed = 2.0
	elif game.speed < 2.5:
		game.speed = 3.0
	else:
		game.speed = 1.0
	game.emit_sfx("click")


## v4：快捷键 U / S。无选中塔时静默返回；Lv.1 → 第一条分支升 Lv.2；Lv.2 → 沿当前分支升 Lv.3；
## 成功发 click，失败或已满级发 error。
func handle_key_upgrade() -> void:
	if game == null or selected_tower.is_empty():
		return
	var level: int = clampi(int(selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	if level <= 1:
		var key: String = _tower_key(selected_tower)
		var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
		var branches: Array = def.get("branches", [])
		if branches.is_empty() or str(branches[0].get("key", "")) == "":
			game.emit_sfx("error")
			return
		_handle_branch_click(0)
	elif level == 2:
		_handle_upgrade_click()
	else:
		game.emit_sfx("error")


## v4：快捷键 S → 等价点击出售按钮
func handle_key_sell() -> void:
	if game == null:
		return
	_handle_sell_click()


func request_restart() -> void:
	if game == null:
		return
	game.restart()
	selected_tower = {}
	selected_build_type = "neutrophil"
	_boss_warn_t = 0.0
	game.emit_sfx("click")


## main 把 game.event 转发到这里：boss_spawn 触发警告横幅，restart 清掉残留计时，其余安全忽略。
func on_event(kind: String, data: Dictionary) -> void:
	if kind == "boss_spawn":
		_boss_warn_t = BOSS_WARN_DURATION
	elif kind == "restart":
		_boss_warn_t = 0.0


func handle_click(pos: Vector2) -> bool:
	if game == null:
		return false
	_ensure_tutorial_loaded()
	var state: String = game.state

	# 0. 新手引导：只有“跳过引导”按钮消费点击，面板其余区域照常透传
	if _tutorial_visible_for_state() and tutorial_skip_rect().has_point(pos):
		skip_tutorial()
		game.emit_sfx("click")
		return true

	# 1. 标题页：地图卡 / 难度 / 模式 / 开始按钮，其余点击也整页消费
	if state == "menu":
		for i in range(Data.MAPS.size()):
			if map_card_rect(i).has_point(pos):
				game.select_map(i)
				game.emit_sfx("click")
				return true
		for i in range(Data.DIFFICULTIES.size()):
			if difficulty_rect(i).has_point(pos):
				game.select_difficulty(i)
				game.emit_sfx("click")
				return true
		for i in range(Data.MODES.size()):
			if mode_rect(i).has_point(pos):
				game.select_mode(str(Data.MODES[i]["key"]))
				game.emit_sfx("click")
				return true
		if MENU_START_RECT.has_point(pos):
			selected_tower = {}
			selected_build_type = "neutrophil"
			_boss_warn_t = 0.0
			game.start_game()
			game.emit_sfx("click")
		return true

	# 2. 结算页：整页消费（再来一局 / 更换地图·难度）
	if state == "won" or state == "lost":
		if RESULT_RESTART_RECT.has_point(pos):
			request_restart()
		elif RESULT_MENU_RECT.has_point(pos):
			_back_to_menu()
		return true

	# 3. 暂停：只响应暂停面板上的三个按钮，其余点击全部吞掉
	if game.paused:
		if PAUSE_RESUME_RECT.has_point(pos):
			toggle_pause()
		elif PAUSE_RESTART_RECT.has_point(pos):
			request_restart()
		elif PAUSE_BACK_RECT.has_point(pos):
			_back_to_menu()
		return true

	if state != "ready" and state != "fighting":
		return false

	# 4. 顶部栏：整条消费
	if pos.y <= Data.FIELD_TOP:
		if state == "ready" and call_wave_rect().has_point(pos):
			if game.call_next_wave():
				game.emit_sfx("click")
		elif speed_rect().has_point(pos):
			cycle_speed()
		elif pause_rect().has_point(pos):
			toggle_pause()
		elif mute_rect().has_point(pos):
			emit_signal("mute_requested")
			game.emit_sfx("click")
		return true

	# 5. 底部建造栏：整条消费
	if pos.y >= Data.FIELD_BOTTOM:
		for i in range(Data.TOWER_ORDER.size()):
			if card_rect(i).has_point(pos):
				select_build(Data.TOWER_ORDER[i])
				break
		return true

	# 6. 已选塔详情面板：整个面板内点击都消费（分支按钮 / 升级 / 出售）
	if not selected_tower.is_empty() and selected_panel_rect().has_point(pos):
		_handle_panel_click(pos)
		return true

	# 7. 战场区域：交给 main 处理放置 / 选塔
	return false


func is_over_ui(pos: Vector2) -> bool:
	if game == null:
		return false
	var state: String = game.state
	if state == "menu" or state == "won" or state == "lost" or game.paused:
		return true
	if state != "ready" and state != "fighting":
		return false
	if _tutorial_visible_for_state() and tutorial_skip_rect().has_point(pos):
		return true
	if pos.y <= Data.FIELD_TOP or pos.y >= Data.FIELD_BOTTOM:
		return true
	if not selected_tower.is_empty() and selected_panel_rect().has_point(pos):
		return true
	return false


# ── 公开的布局矩形（绘制、点击命中、测试共用）──────────

func call_wave_rect() -> Rect2:
	return Rect2(788, 6, 198, 44)


func speed_rect() -> Rect2:
	return Rect2(990, 11, 48, 34)


func pause_rect() -> Rect2:
	return Rect2(1044, 11, 48, 34)


func mute_rect() -> Rect2:
	return Rect2(1098, 11, 42, 34)


func card_rect(index: int) -> Rect2:
	var count: int = Data.TOWER_ORDER.size()
	var total_w: float = float(count) * CARD_SIZE.x + float(maxi(0, count - 1)) * CARD_GAP
	var x0: float = (Data.VIEW_SIZE.x - total_w) * 0.5
	return Rect2(x0 + float(index) * (CARD_SIZE.x + CARD_GAP), CARD_Y, CARD_SIZE.x, CARD_SIZE.y)


func map_card_rect(index: int) -> Rect2:
	var count: int = Data.MAPS.size()
	var total_w: float = float(count) * MAP_CARD_SIZE.x + float(maxi(0, count - 1)) * MAP_CARD_GAP
	var x0: float = (Data.VIEW_SIZE.x - total_w) * 0.5
	return Rect2(x0 + float(index) * (MAP_CARD_SIZE.x + MAP_CARD_GAP), MAP_CARD_Y, MAP_CARD_SIZE.x, MAP_CARD_SIZE.y)


func difficulty_rect(index: int) -> Rect2:
	return Rect2(332.0 + float(index) * 84.0, 309.0, 78.0, 30.0)


func mode_rect(index: int) -> Rect2:
	return Rect2(638.0 + float(index) * 110.0, 309.0, 104.0, 30.0)


## 已选塔详情面板：Rect2(860, 66, 280, 196) = (VIEW.x - 292, FIELD_TOP + 10, 280, 196)
func selected_panel_rect() -> Rect2:
	return Rect2(Data.VIEW_SIZE.x - 292.0, Data.FIELD_TOP + 10.0, 280.0, 196.0)


## 1 级塔的两个分支按钮（左右并排，各 124×44，间距 8）
func selected_branch_rect(index: int) -> Rect2:
	var p: Rect2 = selected_panel_rect()
	var i: int = clampi(index, 0, 1)
	return Rect2(p.position.x + 12.0 + float(i) * 132.0, p.position.y + 104.0, 124.0, 44.0)


## 2 级塔的升级按钮（160×40）
func selected_upgrade_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 106.0, 160.0, 40.0)


## 3 级塔的满级禁用标签（整行宽 256×40）
func selected_maxed_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 106.0, p.size.x - 24.0, 40.0)


## 出售按钮（右下方，98×28）
func selected_sell_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + p.size.x - 12.0 - 98.0, p.position.y + 156.0, 98.0, 28.0)


func boss_warn_rect() -> Rect2:
	return BOSS_WARN_RECT


func menu_start_rect() -> Rect2:
	return MENU_START_RECT


func pause_resume_rect() -> Rect2:
	return PAUSE_RESUME_RECT


func pause_restart_rect() -> Rect2:
	return PAUSE_RESTART_RECT


func pause_back_rect() -> Rect2:
	return PAUSE_BACK_RECT


func result_restart_rect() -> Rect2:
	return RESULT_RESTART_RECT


func result_menu_rect() -> Rect2:
	return RESULT_MENU_RECT


## 新手引导面板（不消费点击；只有跳过按钮消费）与跳过按钮矩形
func tutorial_panel_rect() -> Rect2:
	if game != null and str(game.state) == "menu":
		return Rect2(16, 464, 316, 108)
	return Rect2(16, 462, 316, 90)


func tutorial_skip_rect() -> Rect2:
	var p: Rect2 = tutorial_panel_rect()
	return Rect2(p.position.x + p.size.x - 88.0, p.position.y + 8.0, 78.0, 22.0)


# ── 点击内部处理 ────────────────────────────────────────

func _handle_panel_click(pos: Vector2) -> void:
	if selected_tower.is_empty():
		return
	var level: int = clampi(int(selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	if level <= 1:
		for i in range(2):
			if selected_branch_rect(i).has_point(pos):
				_handle_branch_click(i)
				return
	elif level == 2:
		if selected_upgrade_rect().has_point(pos):
			_handle_upgrade_click()
			return
	# 3 级升级区域为禁用态：只消费、不操作
	if selected_sell_rect().has_point(pos):
		_handle_sell_click()


## 1 级塔：选择分支升到 Lv.2
func _handle_branch_click(branch_index: int) -> void:
	if selected_tower.is_empty():
		return
	var key: String = _tower_key(selected_tower)
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var branches: Array = def.get("branches", [])
	if branch_index < 0 or branch_index >= branches.size():
		return
	var branch_key: String = str(branches[branch_index].get("key", ""))
	if branch_key == "":
		return
	var ok: bool = bool(game.upgrade_tower(selected_tower, branch_key))
	if ok:
		# 字典被原地修改，selected_tower 引用保持不变
		game.emit_sfx("click")
	else:
		# 金币不足 / 其他失败原因
		game.emit_sfx("error")


## 2 级塔：沿当前分支升到 Lv.3
func _handle_upgrade_click() -> void:
	if selected_tower.is_empty():
		return
	if int(selected_tower.get("level", 1)) != 2:
		return
	var branch_key: String = str(selected_tower.get("branch", ""))
	var ok: bool = bool(game.upgrade_tower(selected_tower, branch_key))
	if ok:
		game.emit_sfx("click")
	else:
		game.emit_sfx("error")


func _handle_sell_click() -> void:
	if selected_tower.is_empty():
		return
	var ok: bool = bool(game.sell_tower(selected_tower))
	selected_tower = {}
	if ok:
		game.emit_sfx("click")
	else:
		game.emit_sfx("error")


## 返回标题页（保留地图/难度/模式选择）：清空选中与待建塔，发 click
func _back_to_menu() -> void:
	if game == null:
		return
	selected_tower = {}
	selected_build_type = "neutrophil"
	_boss_warn_t = 0.0
	if game.has_method("back_to_menu"):
		game.back_to_menu()
	game.emit_sfx("click")


# ── 帧更新：状态自清理 + Boss 计时 + 悬停 + 重绘 ────────

func _process(delta: float) -> void:
	_time += delta
	if game == null:
		return
	_ensure_tutorial_loaded()
	_tick_tutorial()
	if _boss_warn_t > 0.0:
		_boss_warn_t = maxf(0.0, _boss_warn_t - delta)
	var state: String = game.state
	if state != "ready" and state != "fighting":
		selected_tower = {}
		_boss_warn_t = 0.0
	elif not selected_tower.is_empty():
		# 只认引用身份：被卖掉 / 重开后的旧引用要清掉
		var alive: bool = false
		for t in game.towers:
			if is_same(t, selected_tower):
				alive = true
				break
		if not alive:
			selected_tower = {}
	_update_hover()
	queue_redraw()


func hover_at(pos: Vector2) -> String:
	if game == null:
		return ""
	_ensure_tutorial_loaded()
	var state: String = game.state
	if _tutorial_visible_for_state() and tutorial_skip_rect().has_point(pos):
		return "tutorial_skip"
	if state == "menu":
		for i in range(Data.MAPS.size()):
			if map_card_rect(i).has_point(pos):
				return "map_%d" % i
		for i in range(Data.DIFFICULTIES.size()):
			if difficulty_rect(i).has_point(pos):
				return "diff_%d" % i
		for i in range(Data.MODES.size()):
			if mode_rect(i).has_point(pos):
				return "mode_%d" % i
		return "start" if MENU_START_RECT.has_point(pos) else ""
	if state == "won" or state == "lost":
		if RESULT_RESTART_RECT.has_point(pos):
			return "again"
		if RESULT_MENU_RECT.has_point(pos):
			return "to_menu"
		return ""
	if game.paused:
		if PAUSE_RESUME_RECT.has_point(pos):
			return "resume"
		if PAUSE_RESTART_RECT.has_point(pos):
			return "pause_restart"
		if PAUSE_BACK_RECT.has_point(pos):
			return "pause_back"
		return ""
	if state != "ready" and state != "fighting":
		return ""
	if pos.y <= Data.FIELD_TOP:
		if state == "ready" and call_wave_rect().has_point(pos):
			return "call_wave"
		if speed_rect().has_point(pos):
			return "speed"
		if pause_rect().has_point(pos):
			return "pause"
		if mute_rect().has_point(pos):
			return "mute"
		return ""
	if pos.y >= Data.FIELD_BOTTOM:
		for i in range(Data.TOWER_ORDER.size()):
			if card_rect(i).has_point(pos):
				return "card_%d" % i
		return ""
	if not selected_tower.is_empty() and selected_panel_rect().has_point(pos):
		var level: int = clampi(int(selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
		if level <= 1:
			for i in range(2):
				if selected_branch_rect(i).has_point(pos):
					return "branch_%d" % i
		elif level == 2:
			if selected_upgrade_rect().has_point(pos):
				return "upgrade"
		if selected_sell_rect().has_point(pos):
			return "sell"
	return ""


func _update_hover() -> void:
	_mouse_pos = get_global_mouse_position()
	var prev: String = _hover_id
	_hover_id = hover_at(_mouse_pos)
	if _hover_id != prev:
		var want_point: bool = _hover_id != ""
		if want_point != _cursor_pointing:
			_cursor_pointing = want_point
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if want_point else Input.CURSOR_ARROW)


# ── 主绘制入口 ──────────────────────────────────────────

func _draw() -> void:
	if game == null:
		return
	_ensure_tutorial_loaded()
	var state: String = game.state
	if state == "menu":
		_draw_menu()
	elif state == "won" or state == "lost":
		_draw_result(state)
	elif state == "ready" or state == "fighting":
		_draw_hud(state)
		_draw_build_bar()
		if not game.paused and not selected_tower.is_empty():
			_draw_selected_panel()
		if ready_banner_visible():
			_draw_ready_banner()
		if _boss_warn_t > 0.0 and not game.paused:
			_draw_boss_warning()
		if not game.paused and _hover_id.begins_with("card_"):
			var idx: int = int(_hover_id.substr(5))
			if idx >= 0 and idx < Data.TOWER_ORDER.size():
				_draw_build_tooltip(idx)
		if game.paused:
			_draw_pause_overlay()
	if _tutorial_visible_for_state():
		_draw_tutorial()


# ── 基础绘制工具 ────────────────────────────────────────

func _a(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha)


func _make_sb(bg: Color, border: Color, radius: int = 8, border_w: int = 1, shadow_col: Color = Color(0, 0, 0, 0), shadow_size: int = 0, shadow_off: Vector2 = Vector2.ZERO) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.shadow_color = shadow_col
	sb.shadow_size = shadow_size
	sb.shadow_offset = shadow_off
	sb.anti_aliasing = true
	return sb


var _ui_font_cache: Font = null

## 优先用项目内置的中文字体（网页版没有系统字体）；加载失败回退引擎默认字体。
func _ui_font() -> Font:
	if _ui_font_cache == null:
		_ui_font_cache = load("res://fonts/NotoSansSC.otf") as Font
		if _ui_font_cache == null:
			_ui_font_cache = ThemeDB.fallback_font
	return _ui_font_cache


func _text(pos: Vector2, text: String, size: int, color: Color) -> void:
	draw_string(_ui_font(), pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _text_bold(pos: Vector2, text: String, size: int, color: Color, ol: int = 1) -> void:
	var font: Font = _ui_font()
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, ol, color)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _text_w(text: String, size: int) -> float:
	return _ui_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _text_center(cx: float, baseline_y: float, text: String, size: int, color: Color, bold: bool = false) -> void:
	var w: float = _text_w(text, size)
	if bold:
		_text_bold(Vector2(cx - w * 0.5, baseline_y), text, size, color)
	else:
		_text(Vector2(cx - w * 0.5, baseline_y), text, size, color)


func _text_center_mid(cx: float, cy: float, text: String, size: int, color: Color, bold: bool = false) -> void:
	_text_center(cx, cy + float(size) * 0.35, text, size, color, bold)


func _text_right(right_x: float, baseline_y: float, text: String, size: int, color: Color, bold: bool = false) -> void:
	var w: float = _text_w(text, size)
	if bold:
		_text_bold(Vector2(right_x - w, baseline_y), text, size, color)
	else:
		_text(Vector2(right_x - w, baseline_y), text, size, color)


func _text_left_mid(x: float, cy: float, text: String, size: int, color: Color, bold: bool = false) -> void:
	var pos := Vector2(x, cy + float(size) * 0.35)
	if bold:
		_text_bold(pos, text, size, color)
	else:
		_text(pos, text, size, color)


## 按最大宽度自适应：先逐级缩小字号（最小 8），仍超宽则截断加省略号。返回 [文本, 字号]。
func _fit_text(text: String, size: int, max_w: float) -> Array:
	var fs: int = maxi(8, size)
	while fs > 8 and _text_w(text, fs) > max_w:
		fs -= 1
	var out: String = text
	if _text_w(out, fs) > max_w:
		while out.length() > 1 and _text_w(out + "…", fs) > max_w:
			out = out.substr(0, out.length() - 1)
		out += "…"
	return [out, fs]


func _draw_text_fit(pos: Vector2, text: String, size: int, color: Color, max_w: float, bold: bool = false) -> void:
	var fitted: Array = _fit_text(text, size, max_w)
	var out: String = str(fitted[0])
	var fs: int = int(fitted[1])
	if bold:
		_text_bold(pos, out, fs, color)
	else:
		_text(pos, out, fs, color)


func _draw_text_fit_center(cx: float, baseline_y: float, text: String, size: int, color: Color, max_w: float, bold: bool = false) -> void:
	var fitted: Array = _fit_text(text, size, max_w)
	var out: String = str(fitted[0])
	var fs: int = int(fitted[1])
	_text_center(cx, baseline_y, out, fs, color, bold)


func _spaced_width(text: String, size: int, spacing: float) -> float:
	var font: Font = _ui_font()
	var total: float = 0.0
	for i in range(text.length()):
		total += font.get_string_size(text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	total += spacing * maxf(0.0, float(text.length() - 1))
	return total


func _text_spaced_left(x: float, baseline_y: float, text: String, size: int, color: Color, spacing: float = 2.0) -> void:
	var font: Font = _ui_font()
	var cx: float = x
	for i in range(text.length()):
		var ch: String = text[i]
		var w: float = font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string(font, Vector2(cx, baseline_y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
		cx += w + spacing


func _text_spaced_center(cx: float, baseline_y: float, text: String, size: int, color: Color, spacing: float = 2.0) -> void:
	var total: float = _spaced_width(text, size, spacing)
	_text_spaced_left(cx - total * 0.5, baseline_y, text, size, color, spacing)


func _coverage_overlay(a_top: float, a_bottom: float) -> void:
	var bands: int = 28
	var h: float = Data.VIEW_SIZE.y / float(bands)
	for i in range(bands):
		var t: float = float(i) / float(bands - 1)
		var a: float = lerpf(a_top, a_bottom, t)
		draw_rect(Rect2(0.0, float(i) * h, Data.VIEW_SIZE.x, h + 1.0), Color(0.012, 0.030, 0.058, a))


func _ngon_points(center: Vector2, radius: float, sides: int, rotation: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		var ang: float = rotation + float(i) * TAU / float(sides)
		pts.append(center + Vector2(cos(ang), sin(ang)) * radius)
	return pts


func _health_color(ratio: float) -> Color:
	var r: float = clampf(ratio, 0.0, 1.0)
	var red := Color(1.0, 0.36, 0.40)
	var amber := Color(0.95, 0.75, 0.30)
	var green := Color(0.35, 0.90, 0.58)
	if r >= 0.5:
		return amber.lerp(green, (r - 0.5) / 0.5)
	return red.lerp(amber, r / 0.5)


## 安全读取 game 上的属性（W1 并行实现期间字段可能尚未出现，返回 fallback 而不报错）
func _game_get(key: String, fallback = null):
	if game == null:
		return fallback
	var v = game.get(key)
	return fallback if v == null else v


func _game_towers_size() -> int:
	var raw = _game_get("towers", null)
	if raw is Array:
		return (raw as Array).size()
	return 0


func _early_call_reward() -> int:
	if game == null:
		return 0
	var t: float = float(game.ready_timer)
	if t > 0.05:
		return Data.EARLY_CALL_BASE + int(ceil(t)) * Data.EARLY_CALL_PER_SEC
	return 0


func _current_map_index() -> int:
	if game == null:
		return 0
	return clampi(int(game.map_index), 0, Data.MAPS.size() - 1)


func _current_map() -> Dictionary:
	if game == null:
		return Data.MAPS[0]
	var m = game.map
	if m is Dictionary and not (m as Dictionary).is_empty():
		return m
	return Data.MAPS[_current_map_index()]


func _current_difficulty_index() -> int:
	if game == null:
		return 1
	return clampi(int(game.difficulty_index), 0, Data.DIFFICULTIES.size() - 1)


func _current_difficulty() -> Dictionary:
	if game == null:
		return Data.DIFFICULTIES[1]
	var d = game.difficulty
	if d is Dictionary and not (d as Dictionary).is_empty():
		return d
	return Data.DIFFICULTIES[_current_difficulty_index()]


func _current_mode() -> String:
	if game == null:
		return "normal"
	return "endless" if str(game.mode) == "endless" else "normal"


func _mode_index(mode_key: String) -> int:
	for i in range(Data.MODES.size()):
		if str(Data.MODES[i].get("key", "")) == mode_key:
			return i
	return 0


func _mode_label(mode_key: String) -> String:
	var idx: int = clampi(_mode_index(mode_key), 0, Data.MODES.size() - 1)
	return str(Data.MODES[idx].get("name", "普通模式"))


# ── v4：变异 / 迷宫路线 / 敌人能力 文案与布局辅助 ──────────

## 下一波的完整预告数据（绘制横幅与测试共用）
func _next_wave_preview() -> Dictionary:
	var next_n: int = (int(_game_get("wave", 0)) + 1) if game != null else 1
	var wdef: Dictionary = Data.wave_def(next_n)
	var mkey: String = str(wdef.get("mutation", ""))
	var raw_minfo = wdef.get("mutation_info", {})
	var minfo: Dictionary = raw_minfo if raw_minfo is Dictionary else {}
	if not wdef.has("mutation"):
		mkey = Data.mutation_for_wave(next_n)
	if minfo.is_empty() and mkey != "":
		minfo = Data.mutation_def(mkey)
	if mkey == "" and not minfo.is_empty():
		mkey = str(minfo.get("key", ""))
	var has_boss: bool = false
	var kinds: Array = []
	for g in wdef.get("groups", []):
		var kind: String = str(g.get("kind", ""))
		if not kinds.has(kind):
			kinds.append(kind)
		if bool(Data.ENEMIES.get(kind, {}).get("is_boss", false)) or kind == "boss":
			has_boss = true
	var is_final: bool = _current_mode() == "normal" and next_n == Data.TOTAL_WAVES
	var warn_text: String = ""
	if is_final:
		warn_text = "最终波 · 首领来袭！" if has_boss else "最终波 · 最后一战！"
	elif has_boss:
		warn_text = "首领波 · 首领来袭！"
	var mutation_label: String = ""
	if mkey != "" and not minfo.is_empty():
		var mname: String = str(minfo.get("name", mkey))
		var mshort: String = str(minfo.get("short", ""))
		mutation_label = "变异 · %s：%s" % [mname, mshort] if mshort != "" else "变异 · %s" % mname
	var counter_text: String = str(minfo.get("counter", ""))
	if counter_text != "":
		counter_text = "应对：" + counter_text
	var mcolor: Color = minfo.get("color", Data.PALETTE["accent"]) if not minfo.is_empty() else Data.PALETTE["accent"]
	return {
		"wave": next_n,
		"wdef": wdef,
		"kinds": kinds,
		"mutation_key": mkey,
		"mutation_info": minfo,
		"mutation_color": mcolor,
		"mutation_label": mutation_label,
		"counter_text": counter_text,
		"has_boss": has_boss,
		"is_final": is_final,
		"warning_text": warn_text,
		"ability_line": _banner_ability_line(kinds),
	}


## 预告横幅矩形：宽度固定 520，高度随变异 / 最终波提示 / 能力行自适应
func ready_banner_rect() -> Rect2:
	var pv: Dictionary = _next_wave_preview()
	var h: float = 84.0
	if str(pv.get("warning_text", "")) != "":
		h += 19.0
	if str(pv.get("mutation_label", "")) != "":
		h += 24.0
		if str(pv.get("counter_text", "")) != "":
			h += 15.0
	if str(pv.get("ability_line", "")) != "":
		h += 14.0
	return Rect2(316, 74, 520, h)


## Boss 警告显示期间让位隐藏 ready 横幅，避免两块横幅叠在一起
func ready_banner_visible() -> bool:
	if game == null:
		return false
	return str(game.state) == "ready" and not bool(_game_get("paused", false)) and _boss_warn_t <= 0.0


## 敌人能力白话标签（单一主标签；boss 的护盾标签见 enemy_ability_tags）
func enemy_ability_tag(kind: String) -> String:
	match kind:
		"aerosol", "phage":
			return "飞行"
		"shield":
			return "护盾"
		"splitter":
			return "分裂"
		"sprinter":
			return "冲刺"
		"boss":
			return "首领·召唤·狂暴"
	return ""


## 敌人全部能力标签（boss 同时拥有护盾）
func enemy_ability_tags(kind: String) -> Array:
	match kind:
		"aerosol", "phage":
			return ["飞行"]
		"shield":
			return ["护盾"]
		"splitter":
			return ["分裂"]
		"sprinter":
			return ["冲刺"]
		"boss":
			return ["护盾", "首领·召唤·狂暴"]
	return []


## 预告条底部紧凑能力图例：例如 “飞行：飞沫、噬菌体 · 护盾：护盾菌、超级细菌 · 首领·召唤·狂暴：超级细菌”
func _banner_ability_line(kinds: Array) -> String:
	var tag_order: Array = ["飞行", "护盾", "分裂", "冲刺", "首领·召唤·狂暴"]
	var by_tag: Dictionary = {}
	for t in tag_order:
		by_tag[t] = []
	for kind in kinds:
		var k: String = str(kind)
		var nm: String = str(Data.ENEMIES.get(k, {}).get("name", k))
		for tg in enemy_ability_tags(k):
			var tkey: String = str(tg)
			if not by_tag.has(tkey):
				by_tag[tkey] = []
			if not (by_tag[tkey] as Array).has(nm):
				(by_tag[tkey] as Array).append(nm)
	var parts: Array = []
	for t in tag_order:
		var names: Array = by_tag.get(t, [])
		if not names.is_empty():
			parts.append("%s：%s" % [t, "、".join(names)])
	return " · ".join(parts)


## 当前波变异（战斗中显示；字段缺失时按波次号回退推导）
func _current_mutation_info() -> Dictionary:
	if game == null:
		return {}
	var raw_key = game.get("wave_mutation")
	var raw_info = game.get("wave_mutation_info")
	var key: String = str(raw_key) if raw_key != null else ""
	if raw_key == null:
		key = Data.mutation_for_wave(int(_game_get("wave", 0)))
	var info: Dictionary = raw_info if raw_info is Dictionary else {}
	if info.is_empty() and key != "":
		info = Data.mutation_def(key)
	return info


## 当前波变异短标签 “名字 · short”（无变异返回空串）
func current_mutation_short_text() -> String:
	var info: Dictionary = _current_mutation_info()
	if info.is_empty():
		return ""
	var nm: String = str(info.get("name", info.get("key", "")))
	var sh: String = str(info.get("short", ""))
	if sh != "":
		return "%s · %s" % [nm, sh]
	return nm


func _route_values() -> Dictionary:
	var ratio: float = float(_game_get("route_ratio", 0.0))
	var bonus: float = float(_game_get("route_gold_bonus", 0.0))
	if ratio <= 0.0:
		var length: int = int(_game_get("route_length", 0))
		var base: int = int(_game_get("route_base", 0))
		if length > 0 and base > 0:
			ratio = float(length) / float(base)
			bonus = Data.route_gold_bonus_for_ratio(ratio)
		else:
			ratio = 1.0
			bonus = 0.0
	return {"ratio": ratio, "bonus": bonus}


## HUD 路线加成文案，如 “绕行 ×1.35 · 金币 +9%”
func route_bonus_text() -> String:
	var rv: Dictionary = _route_values()
	var ratio: float = float(rv["ratio"])
	var bonus_pct: int = int(round(float(rv["bonus"]) * 100.0))
	return "绕行 ×%.2f · 金币 +%d%%" % [ratio, bonus_pct]


func _get_best(map_id: String, diff_key: String, mode_key: String) -> Dictionary:
	if game != null and game.has_method("get_best"):
		var b = game.get_best(map_id, diff_key, mode_key)
		if b is Dictionary:
			return b
	return {}


## 千分位格式化：12340 → "12,340"
func _fmt_num(n: int) -> String:
	var s: String = str(maxi(0, n))
	var out: String = ""
	var count: int = 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return out


func _grade_color(grade: String) -> Color:
	match grade.to_upper():
		"S":
			return Color(1.0, 0.84, 0.36)
		"A":
			return Color(0.42, 0.93, 0.64)
		"B":
			return Color(0.42, 0.85, 0.98)
		"C":
			return Color(0.74, 0.79, 0.85)
		_:
			return Color(0.60, 0.68, 0.76)


## 按像素宽度贪心换行；两行时做均衡折行（优先在标点后换行），超过 max_lines 截断加省略号。
func _wrap_text_lines(text: String, size: int, max_width: float, max_lines: int = 2) -> Array:
	var all: Array = []
	var cur: String = ""
	for i in range(text.length()):
		var ch: String = text[i]
		if ch == "\n":
			all.append(cur)
			cur = ""
			continue
		if cur != "" and _text_w(cur + ch, size) > max_width:
			all.append(cur)
			cur = ""
		cur += ch
	if cur != "" or all.is_empty():
		all.append(cur)
	if all.size() == 2 and max_lines >= 2:
		# 两行均衡折行：在宽度中点附近切分，优先在标点后换行，避免第二行只剩一两个字
		var combined: String = str(all[0]) + str(all[1])
		var total_w: float = _text_w(combined, size)
		if total_w <= max_width:
			return [combined]
		var target_w: float = total_w * 0.5
		var cut: int = 1
		while cut < combined.length() and _text_w(combined.substr(0, cut), size) < target_w:
			cut += 1
		while cut > 1 and _text_w(combined.substr(0, cut), size) > max_width:
			cut -= 1
		var punct_cut: int = -1
		var best_dist: int = 999
		for i in range(maxi(0, cut - 6), mini(combined.length() - 1, cut + 6)):
			if "，、；。：！？".contains(combined[i]):
				var c: int = i + 1
				if c >= 2 and c <= combined.length() - 2:
					var wpre: float = _text_w(combined.substr(0, c), size)
					var wsuf: float = _text_w(combined.substr(c), size)
					if wpre <= max_width and wsuf <= max_width and wpre >= max_width * 0.30:
						var dist: int = absi(c - cut)
						if dist < best_dist:
							best_dist = dist
							punct_cut = c
		if punct_cut > 0:
			cut = punct_cut
		var first: String = combined.substr(0, cut)
		var second: String = combined.substr(cut)
		if second != "" and _text_w(first, size) <= max_width and _text_w(second, size) <= max_width:
			return [first, second]
		return all
	if all.size() <= max_lines:
		return all
	var out: Array = []
	for i in range(max_lines):
		out.append(str(all[i]))
	var rest: String = ""
	for i in range(max_lines - 1, all.size()):
		rest += str(all[i])
	var last: String = ""
	for i in range(rest.length()):
		if _text_w(last + rest[i] + "…", size) > max_width:
			break
		last += rest[i]
	out[max_lines - 1] = last + "…"
	return out


# ── 程序化图标 ──────────────────────────────────────────

func _draw_coin(center: Vector2, r: float) -> void:
	draw_circle(center, r + 1.6, Color(0.45, 0.30, 0.06, 0.85))
	draw_circle(center, r, Color(1.0, 0.82, 0.35, 1.0))
	draw_circle(center, r * 0.68, Color(1.0, 0.90, 0.55, 1.0))
	draw_arc(center, r * 0.68, 0.0, TAU, 20, Color(0.82, 0.58, 0.14, 0.9), 1.2, true)
	draw_circle(center + Vector2(-r * 0.30, -r * 0.32), r * 0.22, Color(1, 1, 1, 0.7))


func _draw_heart(center: Vector2, s: float, col: Color) -> void:
	draw_circle(center + Vector2(-s * 0.42, -s * 0.18), s * 0.48, col)
	draw_circle(center + Vector2(s * 0.42, -s * 0.18), s * 0.48, col)
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-s * 0.88, s * 0.02),
		center + Vector2(s * 0.88, s * 0.02),
		center + Vector2(0.0, s * 0.92),
	]), col)
	draw_circle(center + Vector2(-s * 0.42, -s * 0.30), s * 0.16, Color(1, 1, 1, 0.45))


func _draw_star(center: Vector2, r_out: float, r_in: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(10):
		var ang: float = -PI / 2.0 + float(i) * PI / 5.0
		var rr: float = r_out if i % 2 == 0 else r_in
		pts.append(center + Vector2(cos(ang), sin(ang)) * rr)
	draw_colored_polygon(pts, color)


func _draw_warn_triangle(center: Vector2, s: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0.0, -s),
		center + Vector2(s * 0.98, s * 0.82),
		center + Vector2(-s * 0.98, s * 0.82),
	]), color)
	# 内部感叹号（深色）
	var ex: Color = Color(0.22, 0.03, 0.05, color.a)
	draw_rect(Rect2(center.x - s * 0.11, center.y - s * 0.42, s * 0.22, s * 0.72), ex)
	draw_circle(Vector2(center.x, center.y + s * 0.56), s * 0.14, ex)


func _draw_tower_icon(center: Vector2, r: float, key: String, alpha: float = 1.0) -> void:
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var col: Color = def.color
	var acc: Color = def.accent
	var shape: String = str(def.get("shape", "single"))
	draw_circle(center, r * 1.26, _a(col, 0.14 * alpha))
	match shape:
		"single":
			draw_circle(center, r * 0.76, _a(col, alpha))
			draw_arc(center, r * 0.76, 0.0, TAU, 28, _a(acc, 0.55 * alpha), maxf(1.5, r * 0.10), true)
			draw_circle(center + Vector2(-r * 0.28, -r * 0.28), r * 0.30, _a(acc, 0.85 * alpha))
			draw_circle(center + Vector2(r * 0.36, -r * 0.36), r * 0.13, _a(acc, 0.90 * alpha))
			draw_circle(center + Vector2(r * 0.42, r * 0.34), r * 0.10, _a(acc, 0.70 * alpha))
		"splash":
			var pts: PackedVector2Array = _ngon_points(center, r * 0.86, 6, PI / 6.0)
			draw_colored_polygon(pts, _a(col, alpha))
			var loop: PackedVector2Array = pts.duplicate()
			loop.append(pts[0])
			draw_polyline(loop, _a(acc, 0.60 * alpha), maxf(1.5, r * 0.09), true)
			draw_circle(center, r * 0.36, _a(acc, 0.85 * alpha))
			for i in range(3):
				var ang: float = -0.8 + float(i) * 2.1 + _time * 0.6
				draw_circle(center + Vector2(cos(ang), sin(ang)) * r * 0.55, r * 0.10, _a(acc, 0.75 * alpha))
		"chain":
			var base: Vector2 = center + Vector2(0.0, r * 0.22)
			draw_circle(base, r * 0.42, _a(col, alpha))
			draw_arc(base, r * 0.42, 0.0, TAU, 22, _a(acc, 0.60 * alpha), maxf(1.5, r * 0.09), true)
			var fork: Vector2 = center + Vector2(0.0, r * 0.02)
			var p1: Vector2 = center + Vector2(-r * 0.62, -r * 0.62)
			var p2: Vector2 = center + Vector2(r * 0.62, -r * 0.62)
			draw_line(fork, p1, _a(col, alpha), maxf(2.5, r * 0.20), true)
			draw_line(fork, p2, _a(col, alpha), maxf(2.5, r * 0.20), true)
			draw_circle(p1, r * 0.22, _a(acc, 0.95 * alpha))
			draw_circle(p2, r * 0.22, _a(acc, 0.95 * alpha))
		"sniper":
			var dp := PackedVector2Array([
				center + Vector2(0.0, -r * 0.92),
				center + Vector2(r * 0.64, 0.0),
				center + Vector2(0.0, r * 0.92),
				center + Vector2(-r * 0.64, 0.0),
			])
			draw_colored_polygon(dp, _a(col, alpha))
			var dloop: PackedVector2Array = dp.duplicate()
			dloop.append(dp[0])
			draw_polyline(dloop, _a(acc, 0.55 * alpha), maxf(1.5, r * 0.09), true)
			draw_line(center + Vector2(-r * 1.02, 0.0), center + Vector2(r * 1.02, 0.0), _a(acc, 0.75 * alpha), maxf(1.5, r * 0.08), true)
			draw_line(center + Vector2(0.0, -r * 1.02), center + Vector2(0.0, r * 1.02), _a(acc, 0.75 * alpha), maxf(1.5, r * 0.08), true)
			draw_circle(center, r * 0.26, _a(acc, 0.90 * alpha))
		"cone":
			# 扇形喷吐（NK 细胞）：向上张开的扇面 + 喷口核心
			var cone_pts := PackedVector2Array([center + Vector2(0.0, r * 0.34)])
			for i in range(9):
				var ang2: float = -PI * 0.5 + (float(i) / 8.0 - 0.5) * PI * 0.85
				cone_pts.append(center + Vector2(cos(ang2), sin(ang2)) * r * 0.95)
			draw_colored_polygon(cone_pts, _a(col, 0.80 * alpha))
			draw_circle(center + Vector2(0.0, r * 0.28), r * 0.42, _a(col, alpha))
			draw_circle(center + Vector2(0.0, r * 0.28), r * 0.22, _a(acc, 0.92 * alpha))
			for i in range(3):
				var ang3: float = -PI * 0.5 + (float(i) - 1.0) * 0.42
				draw_circle(center + Vector2(cos(ang3), sin(ang3)) * r * 0.74, r * 0.09, _a(acc, 0.85 * alpha))
		"aura":
			# 放射状树突 + 中心光核（树突细胞）
			for i in range(8):
				var ang4: float = float(i) * TAU / 8.0 + _time * 0.25
				var tip: Vector2 = center + Vector2(cos(ang4), sin(ang4)) * r * 0.90
				draw_line(center, tip, _a(col, 0.80 * alpha), maxf(1.5, r * 0.13), true)
				draw_circle(tip, r * 0.17, _a(acc, 0.95 * alpha))
			draw_circle(center, r * 0.46, _a(col, alpha))
			draw_circle(center, r * 0.26, _a(acc, 0.92 * alpha))
		_:
			draw_circle(center, r * 0.76, _a(col, alpha))


# ── 顶部 HUD ────────────────────────────────────────────

func _draw_hud(state: String) -> void:
	var pal: Dictionary = Data.PALETTE
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.TOP_BAR_HEIGHT), Color(0.031, 0.066, 0.108, 0.97))
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, 20), _a(pal.accent, 0.045))
	draw_rect(Rect2(0, Data.TOP_BAR_HEIGHT - 1.0, Data.VIEW_SIZE.x, 1.0), _a(pal.accent, 0.55))
	draw_rect(Rect2(0, Data.TOP_BAR_HEIGHT, Data.VIEW_SIZE.x, 5.0), _a(pal.accent, 0.05))

	# 标题 + 副标题
	_text_bold(Vector2(14, 29), "细胞阵地", 21, pal.text, 1)
	_text_spaced_left(15, 45, "CELL DEFENSE", 10, _a(pal.accent, 0.80), 1.6)
	draw_line(Vector2(124, 14), Vector2(124, 42), _a(pal.panel_border, 0.70), 1.0)

	# 金币
	_draw_coin(Vector2(138, 28), 8.0)
	_text_bold(Vector2(154, 34), "金币 %d" % int(game.gold), 16, pal.gold, 1)
	draw_line(Vector2(226, 14), Vector2(226, 42), _a(pal.panel_border, 0.35), 1.0)

	# 器官血量
	var hp: int = int(game.health)
	var max_hp: int = Data.MAX_HEALTH
	var ratio: float = clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var hcol: Color = _health_color(ratio)
	var low_pulse: float = 0.0
	if ratio <= 0.25:
		low_pulse = 0.5 + 0.5 * sin(_time * 6.0)
	_draw_heart(Vector2(250, 27), 9.0 + low_pulse * 1.2, hcol)
	_text(Vector2(266, 26), "器官 %d/%d" % [hp, max_hp], 14, pal.text)
	var hp_bar := Rect2(266, 32, 96, 8)
	draw_style_box(_make_sb(Color(0.015, 0.035, 0.060, 0.95), _a(pal.panel_border, 0.55), 4, 1), hp_bar)
	if ratio > 0.0:
		var fill_w: float = maxf(2.0, (hp_bar.size.x - 2.0) * ratio)
		draw_style_box(_make_sb(hcol, _a(hcol, 0.90), 3, 0), Rect2(hp_bar.position.x + 1.0, hp_bar.position.y + 1.0, fill_w, hp_bar.size.y - 2.0))
	draw_line(Vector2(374, 14), Vector2(374, 42), _a(pal.panel_border, 0.35), 1.0)

	# 波次（普通：X/12；无尽：X · 无尽）
	var wv: int = int(game.wave)
	var endless: bool = _current_mode() == "endless"
	if endless:
		_text_bold(Vector2(388, 26), "波次 %d · 无尽" % wv, 15, pal.accent, 1)
	else:
		_text_bold(Vector2(388, 26), "波次 %d/%d" % [wv, Data.TOTAL_WAVES], 15, pal.accent, 1)
	if state == "fighting":
		var remain: int = 0
		if game.has_method("enemy_count_remaining"):
			remain = int(game.enemy_count_remaining())
		_text(Vector2(388, 45), "剩余 %d" % remain, 11, pal.text_dim)
	else:
		_text(Vector2(388, 45), "准备中…", 11, pal.text_dim)
	draw_line(Vector2(502, 14), Vector2(502, 42), _a(pal.panel_border, 0.35), 1.0)

	# 得分
	_text(Vector2(514, 30), "得分", 12, pal.text_dim)
	var score_txt: String = _fmt_num(int(game.score))
	var score_size: int = 16
	if _text_w(score_txt, score_size) > 72.0:
		score_size = 14
	if _text_w(score_txt, score_size) > 72.0:
		score_size = 12
	_text_bold(Vector2(543, 30), score_txt, score_size, Color(1.0, 0.90, 0.56), 1)
	draw_line(Vector2(624, 14), Vector2(624, 42), _a(pal.panel_border, 0.35), 1.0)

	# 当前地图 + 难度徽章
	_draw_map_badge(pal)

	# 右侧按钮区
	if state == "ready":
		_draw_call_button()
	else:
		_draw_fighting_capsule()
	var speed_lv: int = 1
	if game.speed >= 2.5:
		speed_lv = 3
	elif game.speed >= 1.5:
		speed_lv = 2
	_draw_small_button(speed_rect(), "×%d" % speed_lv, _hover_id == "speed", speed_lv > 1, pal.gold, pal, 14)
	_draw_small_button(pause_rect(), "继续" if game.paused else "暂停", _hover_id == "pause", game.paused, pal.accent, pal, 13)
	_draw_small_button(mute_rect(), "已静音" if muted else "静音", _hover_id == "mute", muted, pal.danger, pal, 10 if muted else 12)
	_draw_status_strip()


## 顶栏下方左侧的路线加成状态胶囊（纯展示，不拦截战场点击）
func _draw_status_strip() -> void:
	if game == null:
		return
	var pal: Dictionary = Data.PALETTE
	var txt: String = route_bonus_text()
	var fs: int = 11
	var tw: float = _text_w(txt, fs)
	var pill := Rect2(10, 58, tw + 16.0, 17.0)
	draw_style_box(_make_sb(Color(0.035, 0.075, 0.12, 0.86), _a(pal.accent, 0.42), 8, 1), pill)
	_text_left_mid(pill.position.x + 8.0, pill.position.y + 8.5, txt, fs, Color(0.86, 0.95, 1.0, 0.95))


func _draw_map_badge(pal: Dictionary) -> void:
	var map: Dictionary = _current_map()
	var mname: String = str(map.get("name", ""))
	if mname == "":
		return
	var macc: Color = map.get("accent", pal.accent)
	var diff: Dictionary = _current_difficulty()
	var dname: String = str(diff.get("name", ""))
	var dkey: String = str(diff.get("key", "normal"))
	var dcol: Color = pal.accent
	match dkey:
		"easy":
			dcol = pal.good
		"hard":
			dcol = Color(1.0, 0.56, 0.48)
	var name_w: float = _text_w(mname, 13)
	var sep_w: float = _text_w(" · ", 11) if dname != "" else 0.0
	var diff_w: float = _text_w(dname, 11) if dname != "" else 0.0
	var pill_w: float = 23.0 + name_w + sep_w + diff_w + 10.0
	var call_x: float = call_wave_rect().position.x
	var x: float = clampf(705.0 - pill_w * 0.5, 630.0, call_x - 8.0 - pill_w)
	var rect := Rect2(x, 14, pill_w, 28)
	draw_style_box(_make_sb(Color(0.055, 0.105, 0.16, 0.90), _a(macc, 0.45), 14, 1), rect)
	draw_circle(Vector2(x + 14.0, 28.0), 4.0, macc)
	draw_circle(Vector2(x + 12.8, 26.8), 1.4, Color(1, 1, 1, 0.55))
	_text_bold(Vector2(x + 23.0, 32.5), mname, 13, Color(0.94, 0.98, 1.0, 0.98), 1)
	if dname != "":
		var sep_x: float = x + 23.0 + name_w
		_text(Vector2(sep_x, 32.0), " · ", 11, _a(pal.text_dim, 0.95))
		_text(Vector2(sep_x + sep_w, 32.0), dname, 11, dcol)


func _draw_call_button() -> void:
	var rect: Rect2 = call_wave_rect()
	var hovered: bool = _hover_id == "call_wave"
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.2)
	var bg: Color = Color(0.14, 0.58, 0.40) if not hovered else Color(0.21, 0.78, 0.53)
	var border: Color = Color(0.62, 1.0, 0.82, 0.85 + 0.15 * pulse)
	var shadow: Color = Color(0.25, 0.95, 0.60, 0.20 + 0.16 * pulse)
	draw_style_box(_make_sb(bg, border, 10, 2, shadow, 10 + int(4.0 * pulse), Vector2(0, 2)), rect)
	draw_line(Vector2(rect.position.x + 18, rect.position.y + 3.5), Vector2(rect.position.x + rect.size.x - 18, rect.position.y + 3.5), Color(1, 1, 1, 0.16), 1.5, true)
	var cx: float = rect.position.x + rect.size.x * 0.5
	var next_n: int = int(game.wave) + 1
	_text_center(cx, rect.position.y + 22.0, "召唤第 %d 波" % next_n, 16, Color(0.97, 1.0, 0.98), true)
	var timer: float = float(game.ready_timer)
	var reward: int = _early_call_reward()
	if reward > 0:
		var t1: String = "%.1fs 后自动 · " % timer
		var t2: String = "奖励 +%d 金" % reward
		var w1: float = _text_w(t1, 10)
		var w2: float = _text_w(t2, 10)
		var x0: float = cx - (w1 + w2) * 0.5
		_text(Vector2(x0, rect.position.y + 36.5), t1, 10, Color(0.84, 1.0, 0.91, 0.95))
		_text_bold(Vector2(x0 + w1, rect.position.y + 36.5), t2, 10, Color(1.0, 0.90, 0.50), 1)
	else:
		_text_center(cx, rect.position.y + 36.5, "即将开始…", 10, Color(0.84, 1.0, 0.91, 0.95))


func _draw_fighting_capsule() -> void:
	var pal: Dictionary = Data.PALETTE
	var rect := Rect2(788, 12, 198, 32)
	var pulse: float = 0.5 + 0.5 * sin(_time * 4.0)
	draw_style_box(_make_sb(Color(0.055, 0.11, 0.17, 0.94), _a(pal.accent, 0.45), 16, 1), rect)
	var remain: int = 0
	if game.has_method("enemy_count_remaining"):
		remain = int(game.enemy_count_remaining())
	var txt: String = "作战中… · 剩余 %d" % remain
	var cx: float = rect.position.x + rect.size.x * 0.5
	var mtext: String = current_mutation_short_text()
	if mtext == "":
		var w: float = _text_w(txt, 13)
		var tx: float = cx - (w + 14.0) * 0.5 + 14.0
		var cy: float = rect.position.y + rect.size.y * 0.5
		draw_circle(Vector2(tx - 11.0, cy), 4.0, _a(pal.accent, 0.35 + 0.65 * pulse))
		_text_left_mid(tx, cy, txt, 13, pal.text)
		return
	# 战斗中带当前变异：胶囊两行显示，避免玩家忘记本波变异株
	var w2: float = _text_w(txt, 11)
	var tx2: float = cx - (w2 + 12.0) * 0.5 + 12.0
	draw_circle(Vector2(tx2 - 9.0, rect.position.y + 10.5), 3.0, _a(pal.accent, 0.35 + 0.65 * pulse))
	_text_left_mid(tx2, rect.position.y + 10.5, txt, 11, pal.text)
	var minfo: Dictionary = _current_mutation_info()
	var mcol: Color = minfo.get("color", pal.accent) if not minfo.is_empty() else pal.accent
	_draw_text_fit_center(cx, rect.position.y + 25.5, mtext, 10, mcol.lightened(0.30), rect.size.x - 12.0, true)


func _draw_small_button(rect: Rect2, label: String, hovered: bool, active: bool, active_col: Color, pal: Dictionary, font_size: int = 14) -> void:
	var bg := Color(0.075, 0.14, 0.21, 0.95)
	var border: Color = _a(pal.panel_border, 0.90)
	var bw: int = 1
	var shadow: Color = Color(0, 0, 0, 0)
	var shadow_size: int = 0
	if active:
		bg = bg.lerp(active_col, 0.26)
		border = _a(active_col, 0.95)
		bw = 2
		shadow = _a(active_col, 0.22)
		shadow_size = 8
	if hovered:
		bg = bg.lightened(0.16)
		border = _a(pal.accent, 1.0)
		bw = 2
		shadow = _a(pal.accent, 0.30)
		shadow_size = 8
	draw_style_box(_make_sb(bg, border, 8, bw, shadow, shadow_size), rect)
	if hovered:
		draw_line(Vector2(rect.position.x + 6.0, rect.position.y + 2.5), Vector2(rect.end.x - 6.0, rect.position.y + 2.5), Color(1, 1, 1, 0.20), 1.5, true)
	var tc: Color = Color(1, 1, 1, 1) if active else pal.text
	_text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, label, font_size, tc, true)


# ── 底部建造栏（6 张塔卡）──────────────────────────────

func _draw_build_bar() -> void:
	var pal: Dictionary = Data.PALETTE
	var top: float = Data.FIELD_BOTTOM
	draw_rect(Rect2(0, top, Data.VIEW_SIZE.x, Data.BUILD_BAR_HEIGHT), Color(0.031, 0.066, 0.108, 0.97))
	draw_rect(Rect2(0, top - 5, Data.VIEW_SIZE.x, 5), _a(pal.accent, 0.05))
	draw_rect(Rect2(0, top, Data.VIEW_SIZE.x, 1), _a(pal.accent, 0.55))
	for i in range(Data.TOWER_ORDER.size()):
		_draw_card(i)


func _draw_card(index: int) -> void:
	var pal: Dictionary = Data.PALETTE
	var order: Array = Data.TOWER_ORDER
	if index < 0 or index >= order.size():
		return
	var key: String = order[index]
	var def: Dictionary = Data.TOWERS[key]
	var col: Color = def.color
	var acc: Color = def.accent
	var rect: Rect2 = card_rect(index)
	var is_sel: bool = selected_build_type == key
	var is_hover: bool = _hover_id == ("card_%d" % index)
	var cost: int = int(def.cost)
	var afford: bool = int(game.gold) >= cost

	var base_bg := Color(0.075, 0.140, 0.210, 0.94)
	var bg: Color = base_bg
	var border: Color = _a(pal.panel_border, 0.80)
	var bw: int = 1
	var shadow_col := Color(0, 0, 0, 0)
	var shadow_size: int = 0
	if is_sel:
		bg = base_bg.lerp(col, 0.22)
		border = _a(col, 0.95)
		bw = 2
		shadow_col = _a(col, 0.32 + 0.10 * sin(_time * 4.0))
		shadow_size = 10
	elif is_hover:
		bg = base_bg.lerp(col, 0.12)
		border = _a(pal.accent, 0.85)
	if not afford:
		bg = bg.darkened(0.22)
	draw_style_box(_make_sb(bg, border, 10, bw, shadow_col, shadow_size, Vector2(0, 3)), rect)
	if is_sel:
		draw_style_box(_make_sb(_a(col, 0.95), _a(col, 0.0), 2, 0), Rect2(rect.position.x + 5, rect.position.y + 9, 3, rect.size.y - 18))

	var dim: float = 1.0 if afford else 0.5
	_draw_tower_icon(Vector2(rect.position.x + 30, rect.position.y + 38), 14.0, key, dim)

	# 热键徽章 1..6
	var badge := Rect2(rect.position.x + 5, rect.position.y + 6, 16, 16)
	draw_style_box(_make_sb(Color(0.02, 0.05, 0.09, 0.92), _a(col, 0.65 * dim), 5, 1), badge)
	_text_center_mid(badge.position.x + 8, badge.position.y + 8, str(index + 1), 10, _a(acc, 0.95 if afford else 0.55), true)

	var tx: float = rect.position.x + 56.0
	var name_col: Color = Color(pal.text.r, pal.text.g, pal.text.b, 0.96 if afford else 0.52)
	_text_bold(Vector2(tx, rect.position.y + 29), str(def.name), 14, name_col, 1)
	var cost_col: Color = pal.gold if afford else Color(1.0, 0.42, 0.45, 0.85)
	_text_right(rect.position.x + rect.size.x - 6, rect.position.y + 29, "%d 金" % cost, 12, cost_col, true)
	_text(Vector2(tx, rect.position.y + 51), str(def.desc), 10, _a(pal.text_dim, 0.95 if afford else 0.50))


func _tower_special_text(def: Dictionary) -> String:
	match str(def.get("shape", "")):
		"splash":
			return "范围 %d · 减速 %d%%" % [int(def.get("splash_radius", 0.0)), int(round(float(def.get("slow_factor", 0.0)) * 100.0))]
		"chain":
			return "连锁 %d 目标" % int(def.get("chain_count", 0))
		"sniper":
			return "对首领 ×%.1f" % float(def.get("boss_bonus", 1.0))
		"cone":
			return "扇形 %d° · 范围 %d" % [int(round(float(def.get("cone_deg", 0.0)))), int(round(float(def.get("range", 0.0))))]
		"aura":
			var s: String = "光环 半径 %d · 伤+%d%% 程+%d%%" % [
				int(round(float(def.get("range", 0.0)))),
				int(round((float(def.get("damage_mult", 1.0)) - 1.0) * 100.0)),
				int(round((float(def.get("range_mult", 1.0)) - 1.0) * 100.0)),
			]
			var cdm: float = float(def.get("cd_mult", 1.0))
			if cdm < 0.999:
				s += " 速+%d%%" % int(round((1.0 / maxf(0.01, cdm) - 1.0) * 100.0))
			return s
		_:
			return "单体目标 · 快速射击"


func _draw_build_tooltip(index: int) -> void:
	var pal: Dictionary = Data.PALETTE
	var key: String = Data.TOWER_ORDER[index]
	var def: Dictionary = Data.TOWERS[key]
	var col: Color = def.color
	var acc: Color = def.accent
	var shape: String = str(def.get("shape", ""))
	var card: Rect2 = card_rect(index)
	var tw: float = 230.0
	var th: float = 96.0
	var tx: float = clampf(card.position.x + card.size.x * 0.5 - tw * 0.5, 8.0, Data.VIEW_SIZE.x - tw - 8.0)
	var ty: float = Data.FIELD_BOTTOM - 104.0
	var rect := Rect2(tx, ty, tw, th)
	var cxc: float = card.position.x + card.size.x * 0.5
	if cxc > tx + 16.0 and cxc < tx + tw - 16.0:
		draw_colored_polygon(PackedVector2Array([
			Vector2(cxc - 7.0, ty + th - 1.0),
			Vector2(cxc + 7.0, ty + th - 1.0),
			Vector2(cxc, ty + th + 8.0),
		]), Color(0.028, 0.062, 0.105, 0.97))
	draw_style_box(_make_sb(Color(0.028, 0.062, 0.105, 0.97), _a(col, 0.75), 10, 1, Color(0, 0, 0, 0.50), 14, Vector2(0, 4)), rect)

	_text_bold(Vector2(tx + 12, ty + 22), str(def.name), 15, col, 1)
	_text_right(tx + tw - 12, ty + 22, "%d 金" % int(def.cost), 13, pal.gold, true)
	draw_line(Vector2(tx + 12, ty + 30), Vector2(tx + tw - 12, ty + 30), _a(pal.panel_border, 0.55), 1.0)

	if shape == "aura":
		# 光环塔：不显示“伤害 0 / DPS 0”，改为展示光环数值
		_text(Vector2(tx + 12, ty + 47), _tower_special_text(def), 11, Color(acc.r, acc.g, acc.b, 0.98))
		_text(Vector2(tx + 12, ty + 64), "光环辅助 · 不主动攻击", 11, pal.text)
		_text_right(tx + tw - 12, ty + 64, "Lv.1 基础光环", 11, _a(pal.text_dim, 0.90))
		_text(Vector2(tx + 12, ty + 83), "Lv.2 可选强化/急速分支 · 点击卡片选择", 10, _a(pal.text_dim, 0.80))
		return

	var base: Dictionary = {}
	if game != null and game.has_method("tower_stats"):
		base = game.tower_stats(key, 1, "")
	if base.is_empty():
		base = Data.tower_config(key, 1, "")
	var dmg: float = float(base.get("damage", def.get("damage", 0.0)))
	var cd: float = maxf(0.01, float(base.get("cooldown", def.get("cooldown", 1.0))))
	var rng: float = float(base.get("range", def.get("range", 0.0)))
	var aps: float = 1.0 / cd
	var dps: float = dmg * aps
	_text(Vector2(tx + 12, ty + 47), "伤害 %d · 攻速 %.1f/s · 射程 %d" % [int(round(dmg)), aps, int(round(rng))], 11, pal.text)
	_text_bold(Vector2(tx + 12, ty + 64), "DPS %.1f" % dps, 11, pal.gold, 1)
	_text_right(tx + tw - 12, ty + 64, _tower_special_text(def), 11, _a(acc, 0.95))
	_text(Vector2(tx + 12, ty + 83), "Lv.2 可选升级分支 · 点击卡片选择", 10, _a(pal.text_dim, 0.80))


# ── 已选塔详情面板（含分支升级 / 光环属性 / 光环加成）──

func _tower_key(t: Dictionary) -> String:
	for k in ["type", "type_key", "key", "kind", "id"]:
		if t.has(k) and Data.TOWERS.has(str(t[k])):
			return str(t[k])
	return "neutrophil"


func _hovered_branch_index() -> int:
	if _hover_id == "branch_0":
		return 0
	if _hover_id == "branch_1":
		return 1
	return -1


## 升级价格：优先问 game，再回退到 Data 表。tier 0 → 升 Lv.2，tier 1 → 升 Lv.3。
func _upgrade_cost_for(t: Dictionary, key: String, branch_key: String, tier: int) -> int:
	var cost: int = -1
	if game != null and game.has_method("tower_upgrade_cost"):
		cost = int(game.tower_upgrade_cost(t, branch_key))
	if cost < 0:
		var bdef: Dictionary = Data.tower_branch(key, branch_key)
		var costs: Array = bdef.get("upgrade_cost", [])
		if costs.size() > tier:
			cost = int(costs[tier])
	return cost


func _tower_effective_stats(t: Dictionary, key: String, level: int) -> Dictionary:
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var branch: String = str(t.get("branch", ""))
	var dmg: float = float(t.get("damage", 0.0))
	var rng: float = float(t.get("range", 0.0))
	var cd: float = float(t.get("cooldown_max", 0.0))
	if dmg <= 0.0 or rng <= 0.0 or cd <= 0.0:
		var s: Dictionary = {}
		if game != null and game.has_method("tower_stats"):
			s = game.tower_stats(key, level, branch)
		if s.is_empty():
			s = Data.tower_config(key, level, branch)
		if dmg <= 0.0:
			dmg = float(s.get("damage", def.get("damage", 0.0)))
		if rng <= 0.0:
			rng = float(s.get("range", def.get("range", 0.0)))
		if cd <= 0.0:
			cd = float(s.get("cooldown", def.get("cooldown", 0.01)))
	if cd <= 0.0:
		cd = 0.01
	return {"damage": dmg, "range": rng, "cooldown": cd}


func _draw_stat(x: float, baseline_y: float, label: String, value: String, value_col: Color, val_offset: float = 30.0) -> void:
	var pal: Dictionary = Data.PALETTE
	_text(Vector2(x, baseline_y), label, 12, pal.text_dim)
	_text_bold(Vector2(x + val_offset, baseline_y), value, 14, value_col, 1)


func _draw_branch_badge(pos: Vector2, text: String, col: Color, acc: Color) -> void:
	var tw: float = _text_w(text, 11)
	var rect := Rect2(pos.x, pos.y, tw + 16.0, 18.0)
	draw_style_box(_make_sb(_a(col, 0.22), _a(col, 0.85), 9, 1), rect)
	_text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, text, 11, Color(acc.r, acc.g, acc.b, 0.98), true)


# ── v4：升级前数值对比（当前 → 升级后，取 Data.tower_config 字段）──────

func _cfg_dmg_str(v: float) -> String:
	if absf(v - round(v)) < 0.05:
		return "%d" % int(round(v))
	return "%.1f" % v


func _cmp_row(label: String, from_num: float, to_num: float, from_str: String, to_str: String) -> Dictionary:
	var up: int = 0
	if to_num > from_num + 0.0001:
		up = 1
	elif to_num < from_num - 0.0001:
		up = -1
	return {"label": label, "from": from_str, "to": to_str, "up": up, "from_num": from_num, "to_num": to_num}


## 当前等级（branch_key 为当前分支，Lv.1 传空）→ 升一级（target_branch）的关键数值行。
## 每行：{label, from, to, up, from_num, to_num}；up: 1 上升 / -1 下降 / 0 不变。
func upgrade_compare_rows(type_key: String, level: int, branch_key: String, target_branch: String) -> Array:
	var rows: Array = []
	if level >= Data.MAX_TOWER_LEVEL or not Data.TOWERS.has(type_key):
		return rows
	var from_branch: String = branch_key if level >= 2 else ""
	var c0: Dictionary = Data.tower_config(type_key, level, from_branch)
	var c1: Dictionary = Data.tower_config(type_key, level + 1, target_branch)
	if c0.is_empty() or c1.is_empty():
		return rows
	var shape: String = str(c1.get("shape", c0.get("shape", "")))
	if shape == "aura":
		var r0: float = float(c0.get("range", 0.0))
		var r1: float = float(c1.get("range", 0.0))
		rows.append(_cmp_row("光环半径", r0, r1, "%d" % int(round(r0)), "%d" % int(round(r1))))
		var dm0: float = (float(c0.get("damage_mult", 1.0)) - 1.0) * 100.0
		var dm1: float = (float(c1.get("damage_mult", 1.0)) - 1.0) * 100.0
		rows.append(_cmp_row("伤害加成", dm0, dm1, "+%d%%" % int(round(dm0)), "+%d%%" % int(round(dm1))))
		var rm0: float = (float(c0.get("range_mult", 1.0)) - 1.0) * 100.0
		var rm1: float = (float(c1.get("range_mult", 1.0)) - 1.0) * 100.0
		rows.append(_cmp_row("射程加成", rm0, rm1, "+%d%%" % int(round(rm0)), "+%d%%" % int(round(rm1))))
		var sp0: float = (1.0 / maxf(0.01, float(c0.get("cd_mult", 1.0))) - 1.0) * 100.0
		var sp1: float = (1.0 / maxf(0.01, float(c1.get("cd_mult", 1.0))) - 1.0) * 100.0
		rows.append(_cmp_row("攻速加成", sp0, sp1, "+%d%%" % int(round(sp0)), "+%d%%" % int(round(sp1))))
		return rows
	# 普通攻击塔：伤害 / 攻速 / 射程 + 分支特有效果（最多 3 行）
	var d0: float = float(c0.get("damage", 0.0))
	var d1: float = float(c1.get("damage", 0.0))
	rows.append(_cmp_row("伤害", d0, d1, _cfg_dmg_str(d0), _cfg_dmg_str(d1)))
	var aps0: float = 1.0 / maxf(0.01, float(c0.get("cooldown", 1.0)))
	var aps1: float = 1.0 / maxf(0.01, float(c1.get("cooldown", 1.0)))
	rows.append(_cmp_row("攻速", aps0, aps1, "%.1f/s" % aps0, "%.1f/s" % aps1))
	var g0: float = float(c0.get("range", 0.0))
	var g1: float = float(c1.get("range", 0.0))
	rows.append(_cmp_row("射程", g0, g1, "%d" % int(round(g0)), "%d" % int(round(g1))))
	var specials: Array = []
	if c0.has("burst") or c1.has("burst"):
		var b0: float = float(c0.get("burst", 1))
		var b1: float = float(c1.get("burst", 1))
		if absf(b1 - b0) > 0.001:
			specials.append(_cmp_row("连发", b0, b1, "%d发" % int(round(b0)), "%d发" % int(round(b1))))
	if c0.has("chain_count") or c1.has("chain_count"):
		var ch0: float = float(c0.get("chain_count", 0))
		var ch1: float = float(c1.get("chain_count", 0))
		if absf(ch1 - ch0) > 0.001:
			specials.append(_cmp_row("连锁", ch0, ch1, "%d" % int(round(ch0)), "%d" % int(round(ch1))))
	if c0.has("slow_factor") or c1.has("slow_factor"):
		var sl0: float = float(c0.get("slow_factor", 0.0)) * 100.0
		var sl1: float = float(c1.get("slow_factor", 0.0)) * 100.0
		if absf(sl1 - sl0) > 0.5:
			specials.append(_cmp_row("减速", sl0, sl1, "%d%%" % int(round(sl0)), "%d%%" % int(round(sl1))))
	for dd in [["腐蚀", "pool_dps"], ["中毒", "poison_dps"], ["灼烧", "burn_dps"]]:
		var fld: String = str(dd[1])
		if c0.has(fld) or c1.has(fld):
			var v0: float = float(c0.get(fld, 0.0))
			var v1: float = float(c1.get(fld, 0.0))
			if absf(v1 - v0) > 0.001:
				specials.append(_cmp_row(str(dd[0]), v0, v1, "%d/s" % int(round(v0)), "%d/s" % int(round(v1))))
	if c0.has("vulnerable_bonus") or c1.has("vulnerable_bonus"):
		var vb0: float = float(c0.get("vulnerable_bonus", 0.0)) * 100.0
		var vb1: float = float(c1.get("vulnerable_bonus", 0.0)) * 100.0
		if absf(vb1 - vb0) > 0.5:
			specials.append(_cmp_row("易伤", vb0, vb1, "+%d%%" % int(round(vb0)), "+%d%%" % int(round(vb1))))
	if c0.has("execute_mult") or c1.has("execute_mult"):
		var ex0: float = float(c0.get("execute_mult", 1.0))
		var ex1: float = float(c1.get("execute_mult", 1.0))
		if absf(ex1 - ex0) > 0.001:
			specials.append(_cmp_row("处决", ex0, ex1, "×%.1f" % ex0, "×%.1f" % ex1))
	if c0.has("boss_bonus") or c1.has("boss_bonus"):
		var bb0: float = float(c0.get("boss_bonus", 1.0))
		var bb1: float = float(c1.get("boss_bonus", 1.0))
		if absf(bb1 - bb0) > 0.001:
			specials.append(_cmp_row("首领", bb0, bb1, "×%.1f" % bb0, "×%.1f" % bb1))
	for si in range(mini(3, specials.size())):
		rows.append(specials[si])
	return rows


func _short_cmp_label(label: String) -> String:
	match label:
		"伤害":
			return "伤"
		"攻速":
			return "速"
		"射程":
			return "程"
		"光环半径":
			return "径"
		"伤害加成":
			return "伤"
		"射程加成":
			return "程"
		"攻速加成":
			return "速"
		"连锁":
			return "链"
		"减速":
			return "缓"
		"腐蚀":
			return "腐"
		"中毒":
			return "毒"
		"灼烧":
			return "燃"
		"易伤":
			return "脆"
		"处决":
			return "决"
		"首领":
			return "领"
		"连发":
			return "连"
	return label


func _compact_row_fragment(row: Dictionary) -> String:
	return "%s%s→%s" % [_short_cmp_label(str(row.get("label", ""))), str(row.get("from", "")), str(row.get("to", ""))]


## 按钮内紧凑对比文案（保证不超过 max_w，溢出时退回只显示第一条）
func compact_compare_text(type_key: String, level: int, branch_key: String, target_branch: String, max_w: float = 114.0) -> String:
	var rows: Array = upgrade_compare_rows(type_key, level, branch_key, target_branch)
	if rows.is_empty():
		return ""
	var first: String = _compact_row_fragment(rows[0])
	var second_idx: int = 1
	for i in range(3, rows.size()):
		if int(rows[i].get("up", 0)) != 0:
			second_idx = i
			break
	if second_idx < rows.size():
		var cand: String = "%s %s" % [first, _compact_row_fragment(rows[second_idx])]
		if _text_w(cand, 9) <= max_w:
			return cand
	return first


func _draw_compare_cell(x: float, baseline_y: float, row: Dictionary, max_w: float = 120.0) -> void:
	var pal: Dictionary = Data.PALETTE
	var label: String = str(row.get("label", ""))
	var lfs: int = 10
	var from_s: String = str(row.get("from", ""))
	var to_s: String = str(row.get("to", ""))
	var up: int = int(row.get("up", 0))
	var lw: float = _text_w(label, lfs)
	var fs: int = 10
	var ts: int = 11
	var total_w: float = lw + 4.0 + _text_w(from_s, fs) + _text_w("→", fs) + _text_w(to_s, ts) + 12.0
	while ts > 8 and total_w > max_w:
		fs -= 1
		ts -= 1
		total_w = lw + 4.0 + _text_w(from_s, fs) + _text_w("→", fs) + _text_w(to_s, ts) + 10.0
	_text(Vector2(x, baseline_y), label, lfs, pal.text_dim)
	var vx: float = x + lw + 4.0
	_text(Vector2(vx, baseline_y), from_s, fs, _a(pal.text, 0.72))
	vx += _text_w(from_s, fs)
	_text(Vector2(vx, baseline_y), "→", fs, _a(pal.text_dim, 0.9))
	vx += _text_w("→", fs)
	var to_col: Color = pal.good if up > 0 else (pal.danger if up < 0 else pal.text)
	_text_bold(Vector2(vx, baseline_y), to_s, ts, to_col, 1)
	vx += _text_w(to_s, ts) + 3.0
	if up != 0:
		var c: Vector2 = Vector2(vx + 3.0, baseline_y - 4.0)
		if up > 0:
			draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, -3.6), c + Vector2(3.2, 2.2), c + Vector2(-3.2, 2.2)]), to_col)
		else:
			draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, 3.6), c + Vector2(3.2, -2.2), c + Vector2(-3.2, -2.2)]), to_col)


func _draw_selected_panel() -> void:
	var pal: Dictionary = Data.PALETTE
	var rect: Rect2 = selected_panel_rect()
	draw_style_box(_make_sb(Color(0.028, 0.060, 0.102, 0.93), _a(pal.panel_border, 0.90), 12, 1, Color(0, 0, 0, 0.42), 14, Vector2(0, 5)), rect)

	var t: Dictionary = selected_tower
	var key: String = _tower_key(t)
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var col: Color = def.color
	var acc: Color = def.accent
	var is_aura: bool = str(def.get("shape", "")) == "aura"
	var level: int = clampi(int(t.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	var branch_key: String = str(t.get("branch", ""))
	var branch: Dictionary = Data.tower_branch(key, branch_key) if branch_key != "" else {}
	var branches: Array = def.get("branches", [])
	var kills: int = int(t.get("kills", 0))

	# 顶部塔色装饰线
	draw_rect(Rect2(rect.position.x + 16, rect.position.y, rect.size.x - 32, 2), _a(col, 0.85))

	# 标题行：图标 + 名称 + 分支徽章 + 等级
	_draw_tower_icon(Vector2(rect.position.x + 24, rect.position.y + 23), 10.0, key, 1.0)
	var name_x: float = rect.position.x + 42.0
	var name_base: float = rect.position.y + 28.0
	var tower_name: String = str(def.name)
	_text_bold(Vector2(name_x, name_base), tower_name, 15, pal.text, 1)
	var name_w: float = _text_w(tower_name, 15)
	if level >= 2 and not branch.is_empty():
		_draw_branch_badge(Vector2(name_x + name_w + 8.0, rect.position.y + 14.0), str(branch.get("name", branch_key)), col, acc)
	_text_right(rect.position.x + rect.size.x - 12.0, name_base, "Lv.%d/%d" % [level, Data.MAX_TOWER_LEVEL], 13, col, true)
	draw_line(Vector2(rect.position.x + 14, rect.position.y + 38), Vector2(rect.position.x + rect.size.x - 14, rect.position.y + 38), _a(pal.panel_border, 0.50), 1.0)

	var c1: float = rect.position.x + 14.0
	var c2: float = rect.position.x + 142.0
	var row1_y: float = rect.position.y + 57.0
	var row2_y: float = rect.position.y + 77.0

	# 升级前对比：Lv.1 悬停分支按钮时显示该分支 Lv.2 对比；Lv.2 始终显示沿当前分支升 Lv.3 的对比
	var compare_rows: Array = []
	if level <= 1:
		var hb_prev: int = _hovered_branch_index()
		if hb_prev >= 0 and hb_prev < branches.size():
			var pb_key: String = str(branches[hb_prev].get("key", ""))
			if pb_key != "":
				compare_rows = upgrade_compare_rows(key, 1, "", pb_key)
	elif level == 2:
		if branch_key != "":
			compare_rows = upgrade_compare_rows(key, 2, branch_key, branch_key)

	if not compare_rows.is_empty():
		for ci in range(mini(6, compare_rows.size())):
			var cell_x: float = c1 if (ci % 2) == 0 else c2
			var cell_y: float = rect.position.y + 52.0 + float(ci >> 1) * 15.0
			_draw_compare_cell(cell_x, cell_y, compare_rows[ci], 122.0)
	else:
		if is_aura:
			# 光环塔：不显示“伤害 0 / 击杀 0”，改为展示光环半径与增益百分比
			var cfg: Dictionary = Data.tower_config(key, level, branch_key)
			var radius: int = int(round(float(cfg.get("range", def.get("range", 0.0)))))
			var dmg_pct: int = int(round((float(cfg.get("damage_mult", 1.0)) - 1.0) * 100.0))
			var rng_pct: int = int(round((float(cfg.get("range_mult", 1.0)) - 1.0) * 100.0))
			var cd_mult: float = float(cfg.get("cd_mult", 1.0))
			var spd_pct: int = int(round((1.0 / maxf(0.01, cd_mult) - 1.0) * 100.0))
			var buff_col: Color = Color(1.0, 0.92, 0.62)
			var dim_col: Color = _a(pal.text_dim, 0.85)
			_draw_stat(c1, row1_y, "光环半径", "%d" % radius, buff_col, 54.0)
			_draw_stat(c2, row1_y, "伤害", "+%d%%" % dmg_pct, buff_col if dmg_pct > 0 else dim_col)
			_draw_stat(c1, row2_y, "射程", "+%d%%" % rng_pct, buff_col if rng_pct > 0 else dim_col)
			_draw_stat(c2, row2_y, "攻速", "+%d%%" % spd_pct, buff_col if spd_pct > 0 else dim_col)
		else:
			# 普通塔：优先用 game.tower_effective_stats（含树突细胞光环加成）
			var fallback: Dictionary = _tower_effective_stats(t, key, level)
			var eff: Dictionary = {}
			if game != null and game.has_method("tower_effective_stats"):
				eff = game.tower_effective_stats(t)
			var dmg: float = float(eff.get("damage", fallback["damage"]))
			var rng: float = float(eff.get("range", fallback["range"]))
			var cd: float = maxf(0.01, float(eff.get("cooldown", fallback["cooldown"])))
			var aps: float = 1.0 / cd
			var buffed: bool = bool(eff.get("buffed", false))
			var val_col: Color = Color(1.0, 0.92, 0.62) if buffed else pal.text
			_draw_stat(c1, row1_y, "伤害", "%d" % int(round(dmg)), val_col)
			_draw_stat(c2, row1_y, "射程", "%d" % int(round(rng)), val_col)
			_draw_stat(c1, row2_y, "攻速", "%.1f/s" % aps, val_col)
			_draw_stat(c2, row2_y, "击杀", "%d" % kills, val_col)
			if buffed:
				var pill_w: float = 56.0
				var pill := Rect2(rect.position.x + rect.size.x - 14.0 - pill_w, rect.position.y + 45.0, pill_w, 17.0)
				var bcol: Color = Color(1.0, 0.86, 0.45)
				draw_style_box(_make_sb(_a(bcol, 0.20), _a(bcol, 0.85), 8, 1), pill)
				_text_center_mid(pill.position.x + pill_w * 0.5, pill.position.y + pill.size.y * 0.5, "光环加成", 10, Color(1.0, 0.95, 0.72), true)

	# 说明行：1 级显示分支提示（悬停分支按钮时改为该分支说明）；2 级显示当前分支说明；3 级显示已满级
	var desc_text: String = ""
	var desc_col: Color = _a(pal.text_dim, 0.95)
	if level <= 1:
		var hb: int = _hovered_branch_index()
		if hb >= 0 and hb < branches.size():
			desc_text = "Lv.2「%s」：%s" % [str(branches[hb].get("name", "分支")), str(branches[hb].get("desc", ""))]
			desc_col = _a(acc, 0.98)
		elif is_aura:
			desc_text = "升到 Lv.2 选择强化或急速"
		else:
			desc_text = "升到 Lv.2 选择一条分支"
	elif level == 2:
		if _hover_id == "upgrade":
			desc_text = "升到 Lv.3 沿「%s」继续强化" % str(branch.get("name", "分支"))
			desc_col = _a(acc, 0.98)
		else:
			var bdesc: String = str(branch.get("desc", "沿当前分支继续强化"))
			desc_text = ("预览 Lv.3 · %s" % bdesc) if not compare_rows.is_empty() else bdesc
	else:
		desc_text = "已达最高等级"
		desc_col = _a(pal.gold, 0.85)
	_draw_text_fit(Vector2(rect.position.x + 14.0, rect.position.y + 97.0), desc_text, 10, desc_col, rect.size.x - 28.0)

	# 操作区
	if level <= 1:
		for i in range(2):
			_draw_branch_button(i, key, col, acc, t, branches)
	elif level == 2:
		_draw_upgrade_button(key, branch_key, t)
	else:
		_draw_maxed_label(col)

	_draw_sell_button(t)


func branch_hotkey_text(index: int) -> String:
	return "U" if index == 0 else ""


func branch_button_title(index: int, name: String) -> String:
	var hk: String = branch_hotkey_text(index)
	return "%s (%s)" % [name, hk] if hk != "" else name


func upgrade_hotkey_text() -> String:
	return "U"


func sell_hotkey_text() -> String:
	return "S"


func upgrade_button_label(cost: int) -> String:
	var base: String = ("升级 Lv.3 · %d 金" % cost) if cost >= 0 else "升级 Lv.3"
	return "%s (%s)" % [base, upgrade_hotkey_text()]


func sell_button_label(refund: int) -> String:
	return "出售 (%s) +%d 金" % [sell_hotkey_text(), refund]


func _draw_branch_button(index: int, key: String, col: Color, acc: Color, t: Dictionary, branches: Array) -> void:
	var pal: Dictionary = Data.PALETTE
	var rect: Rect2 = selected_branch_rect(index)
	if index < 0 or index >= branches.size():
		return
	var b: Dictionary = branches[index]
	var bkey: String = str(b.get("key", ""))
	var hovered: bool = _hover_id == ("branch_%d" % index)
	var cost: int = _upgrade_cost_for(t, key, bkey, 0)
	var afford: bool = cost >= 0 and int(game.gold) >= cost
	var bg: Color
	var border: Color
	var bw: int = 1
	if hovered:
		bg = Color(0.055, 0.105, 0.16, 0.95).lerp(col, 0.24)
		border = _a(acc, 0.95)
		bw = 2
	else:
		bg = Color(0.050, 0.095, 0.145, 0.92).lerp(col, 0.10)
		border = _a(col, 0.60)
	var shadow: Color = _a(col, 0.28) if hovered else Color(0, 0, 0, 0)
	draw_style_box(_make_sb(bg, border, 9, bw, shadow, 10 if hovered else 0, Vector2(0, 2)), rect)
	var cx: float = rect.position.x + rect.size.x * 0.5
	var title: String = branch_button_title(index, str(b.get("name", bkey)))
	_draw_text_fit_center(cx, rect.position.y + 14.0, title, 12, acc if hovered else Color(0.96, 0.99, 1.0), rect.size.x - 8.0, true)
	var cost_txt: String = ("Lv.2 · %d 金" % cost) if cost >= 0 else "Lv.2"
	var cost_col: Color = pal.gold if afford else Color(1.0, 0.42, 0.45, 0.90)
	_draw_text_fit_center(cx, rect.position.y + 27.0, cost_txt, 10, cost_col, rect.size.x - 8.0)
	if bkey != "":
		var micro: String = compact_compare_text(key, 1, "", bkey, rect.size.x - 10.0)
		if micro != "":
			_draw_text_fit_center(cx, rect.position.y + 39.0, micro, 9, _a(acc, 0.88), rect.size.x - 10.0)


func _draw_upgrade_button(key: String, branch_key: String, t: Dictionary) -> void:
	var pal: Dictionary = Data.PALETTE
	var rect: Rect2 = selected_upgrade_rect()
	var hovered: bool = _hover_id == "upgrade"
	var cost: int = _upgrade_cost_for(t, key, branch_key, 1)
	var afford: bool = cost >= 0 and int(game.gold) >= cost
	var cx: float = rect.position.x + rect.size.x * 0.5
	var fitted_lbl: Array = _fit_text(upgrade_button_label(cost), 12, rect.size.x - 10.0)
	var ltxt: String = str(fitted_lbl[0])
	var lfs: int = int(fitted_lbl[1])
	var micro: String = compact_compare_text(key, 2, branch_key, branch_key, rect.size.x - 10.0) if branch_key != "" else ""
	if afford:
		var bg: Color = Color(0.15, 0.58, 0.40) if not hovered else Color(0.22, 0.76, 0.52)
		draw_style_box(_make_sb(bg, Color(0.62, 1.0, 0.82, 0.90), 9, 2 if hovered else 1, Color(0.25, 0.95, 0.60, 0.20 if hovered else 0.0), 10 if hovered else 0, Vector2(0, 2)), rect)
		_text_center(cx, rect.position.y + 16.0, ltxt, lfs, Color(0.97, 1.0, 0.98), true)
		if micro != "":
			_draw_text_fit_center(cx, rect.position.y + 32.0, micro, 9, Color(0.88, 1.0, 0.93, 0.92), rect.size.x - 10.0)
	else:
		var bg2: Color = Color(0.10, 0.13, 0.18, 0.95) if not hovered else Color(0.15, 0.19, 0.25, 0.98)
		draw_style_box(_make_sb(bg2, _a(pal.panel_border, 0.55 if not hovered else 0.90), 9, 1), rect)
		_text_center(cx, rect.position.y + 16.0, ltxt, lfs, _a(pal.text_dim, 0.85 if hovered else 0.72), true)
		if micro != "":
			_draw_text_fit_center(cx, rect.position.y + 32.0, micro, 9, _a(pal.text_dim, 0.80 if hovered else 0.68), rect.size.x - 10.0)


func _draw_maxed_label(col: Color) -> void:
	var pal: Dictionary = Data.PALETTE
	var rect: Rect2 = selected_maxed_rect()
	var cy: float = rect.position.y + rect.size.y * 0.5
	draw_style_box(_make_sb(Color(0.070, 0.095, 0.135, 0.90), _a(col, 0.35), 9, 1), rect)
	draw_circle(Vector2(rect.position.x + 22.0, cy), 4.0, _a(col, 0.85))
	_text_left_mid(rect.position.x + 34.0, cy, "已满级", 14, _a(pal.text_dim, 0.88), true)
	_text_right(rect.position.x + rect.size.x - 14.0, cy + 4.0, "已达最高等级", 11, _a(pal.text_dim, 0.65))


func _draw_sell_button(t: Dictionary) -> void:
	var pal: Dictionary = Data.PALETTE
	var rect: Rect2 = selected_sell_rect()
	var hovered: bool = _hover_id == "sell"
	var refund: int = int(game.tower_sell_value(t))
	var sbg: Color = Color(0.12, 0.16, 0.22, 0.95) if not hovered else Color(0.22, 0.24, 0.24, 0.98)
	draw_style_box(_make_sb(sbg, _a(pal.gold, 0.55 if not hovered else 0.95), 8, 2 if hovered else 1), rect)
	var fitted_sell: Array = _fit_text(sell_button_label(refund), 11, rect.size.x - 7.0)
	_text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, str(fitted_sell[0]), int(fitted_sell[1]), Color(1.0, 0.88, 0.58), true)


# ── 准备阶段：波次预告横幅（支持无尽波次与 6 种敌人自适应）──

func _draw_ready_banner() -> void:
	var pal: Dictionary = Data.PALETTE
	var pv: Dictionary = _next_wave_preview()
	var rect: Rect2 = ready_banner_rect()
	var glow: float = 0.5 + 0.5 * sin(_time * 2.4)
	draw_style_box(_make_sb(Color(0.030, 0.070, 0.120, 0.88), _a(pal.accent, 0.55), 14, 1, Color(0, 0, 0, 0.35), 14, Vector2(0, 5)), rect)
	draw_rect(Rect2(rect.position.x + 26, rect.position.y, rect.size.x - 52, 2), _a(pal.accent, 0.55 + 0.25 * glow))

	var cx: float = rect.position.x + rect.size.x * 0.5
	var next_n: int = int(pv.get("wave", int(game.wave) + 1))
	var cursor: float = rect.position.y
	# 第一行：标题
	_text_center(cx, cursor + 26.0, "第 %d 波即将来袭" % next_n, 21, Color(0.90, 0.98, 1.0), true)
	cursor += 30.0

	# 最终波 / 首领波：红字提示（只在 ready 横幅显示；Boss 警告期间整条横幅让位）
	var warn_text: String = str(pv.get("warning_text", ""))
	if warn_text != "":
		var fitted_warn: Array = _fit_text(warn_text, 15, rect.size.x - 56.0)
		var wtxt: String = str(fitted_warn[0])
		var ws: int = int(fitted_warn[1])
		var ww: float = _text_w(wtxt, ws)
		var total_warn_w: float = 18.0 + ww
		var wx0: float = cx - total_warn_w * 0.5
		draw_rect(Rect2(rect.position.x + 16.0, cursor + 0.5, rect.size.x - 32.0, 18.0), _a(pal.danger, 0.10))
		_draw_warn_triangle(Vector2(wx0 + 7.0, cursor + 9.0), 6.0, pal.danger)
		_text_bold(Vector2(wx0 + 18.0, cursor + 14.0), wtxt, ws, pal.danger, 1)
		cursor += 19.0

	# 变异株徽标：用 mutation.color 醒目显示 + 一行应对提示
	var mlabel: String = str(pv.get("mutation_label", ""))
	var mcol_raw = pv.get("mutation_color", pal.accent)
	var mcol: Color = mcol_raw if mcol_raw is Color else pal.accent
	if mlabel != "":
		var fitted_m: Array = _fit_text(mlabel, 12, rect.size.x - 64.0)
		var btxt: String = str(fitted_m[0])
		var bfs: int = int(fitted_m[1])
		var bw: float = _text_w(btxt, bfs) + 26.0
		var pill := Rect2(cx - bw * 0.5, cursor + 2.0, bw, 20.0)
		draw_style_box(_make_sb(_a(mcol, 0.20), _a(mcol, 0.90), 10, 1, _a(mcol, 0.20), 6), pill)
		draw_circle(Vector2(pill.position.x + 11.0, pill.position.y + 10.0), 3.4, mcol)
		_text_center_mid(cx + 3.0, pill.position.y + 10.0, btxt, bfs, Color(0.97, 1.0, 1.0, 1.0), true)
		cursor += 24.0
		var counter_text: String = str(pv.get("counter_text", ""))
		if counter_text != "":
			_draw_text_fit_center(cx, cursor + 11.0, counter_text, 10, _a(mcol, 0.92), rect.size.x - 36.0)
			cursor += 15.0

	# 倒计时 + 提前召唤奖励
	var timer: float = maxf(0.0, float(_game_get("ready_timer", 0.0)))
	var reward: int = _early_call_reward()
	var timer_baseline: float = cursor + 15.0
	if reward > 0:
		var t1: String = "%.1f 秒后自动开始 · 空格可提前召唤  " % timer
		var t2: String = "奖励 +%d 金" % reward
		var w1: float = _text_w(t1, 12)
		var w2: float = _text_w(t2, 12)
		var x0: float = cx - (w1 + w2) * 0.5
		_text(Vector2(x0, timer_baseline), t1, 12, pal.text_dim)
		_text_bold(Vector2(x0 + w1, timer_baseline), t2, 12, pal.gold, 1)
	else:
		_text_center(cx, timer_baseline, "%.1f 秒后自动开始 · 空格可提前召唤" % timer, 12, pal.text_dim)
	cursor += 22.0

	# 下一波敌人构成（Data.wave_def 同时支持普通波次与无尽生成波次）
	var wdef: Dictionary = pv.get("wdef", {})
	var groups: Array = wdef.get("groups", [])
	var order: Array = []
	var counts: Dictionary = {}
	for g in groups:
		var kind: String = str(g.get("kind", ""))
		if not counts.has(kind):
			counts[kind] = 0
			order.append(kind)
		counts[kind] = int(counts[kind]) + int(g.get("count", 0))
	if not order.is_empty():
		var segs: Array = []
		for kind2 in order:
			var edef: Dictionary = Data.ENEMIES.get(kind2, {})
			var nm: String = str(edef.get("name", kind2))
			var is_boss: bool = bool(edef.get("is_boss", false))
			var ecol: Color = edef.get("color", pal.text)
			if is_boss:
				ecol = pal.danger
			segs.append({"text": "%s ×%d" % [nm, int(counts[kind2])], "color": ecol, "boss": is_boss})

		# 自适应布局：依次尝试正常 / 压缩间距 / 缩小字号；仍超宽则截断并加省略号
		var max_w: float = 492.0
		var cfgs: Array = [[13, 14, 22.0, 4.0], [13, 14, 10.0, 4.0], [11, 12, 8.0, 3.5]]
		var fs: int = 13
		var bfs: int = 14
		var gap: float = 22.0
		var dot_r: float = 4.0
		var total_w: float = 0.0
		var fit_found: bool = false
		for ci in range(cfgs.size()):
			var c: Array = cfgs[ci]
			fs = int(c[0])
			bfs = int(c[1])
			gap = float(c[2])
			dot_r = float(c[3])
			total_w = 0.0
			for sgi in segs:
				total_w += dot_r * 2.0 + 6.0 + _text_w(str(sgi["text"]), bfs if bool(sgi["boss"]) else fs)
			total_w += gap * maxf(0.0, float(segs.size() - 1))
			if total_w <= max_w or ci == cfgs.size() - 1:
				fit_found = total_w <= max_w
				break
		var n_show: int = segs.size()
		if not fit_found:
			total_w = 0.0
			n_show = 0
			for sgi in segs:
				var sw: float = _text_w(str(sgi["text"]), bfs if bool(sgi["boss"]) else fs)
				var add_w: float = dot_r * 2.0 + 6.0 + sw + (gap if n_show > 0 else 0.0)
				if total_w + add_w + gap + _text_w("…", fs) > max_w:
					break
				total_w += add_w
				n_show += 1
			if n_show == 0:
				n_show = 1
				var s0: Dictionary = segs[0]
				total_w = dot_r * 2.0 + 6.0 + _text_w(str(s0["text"]), bfs if bool(s0["boss"]) else fs)
			total_w += gap + _text_w("…", fs)

		var x: float = cx - total_w * 0.5
		var base_y: float = cursor + 15.0
		for i in range(n_show):
			var sgi: Dictionary = segs[i]
			var sfs: int = bfs if bool(sgi["boss"]) else fs
			var scol: Color = sgi["color"]
			var stxt: String = str(sgi["text"])
			var sw2: float = _text_w(stxt, sfs)
			var cy: float = base_y - float(sfs) * 0.34
			draw_circle(Vector2(x + dot_r, cy), dot_r, scol)
			draw_circle(Vector2(x + dot_r - 1.2, cy - 1.2), dot_r * 0.38, Color(1, 1, 1, 0.55))
			var tx: float = x + dot_r * 2.0 + 6.0
			if bool(sgi["boss"]):
				_text_bold(Vector2(tx, base_y), stxt, sfs, scol, 1)
			else:
				_text(Vector2(tx, base_y), stxt, sfs, scol)
			x += dot_r * 2.0 + 6.0 + sw2 + gap
		if n_show < segs.size():
			_text(Vector2(x, base_y), "…", fs, pal.text_dim)
		cursor += 22.0
	else:
		cursor += 22.0

	# 敌人能力标签行（紧凑一行，超宽自动缩字/截断）
	var ability_line: String = str(pv.get("ability_line", ""))
	if ability_line != "":
		_draw_text_fit_center(cx, cursor + 10.0, ability_line, 9, _a(pal.text_dim, 0.96), rect.size.x - 28.0)


# ── Boss 警告横幅 ───────────────────────────────────────

func _draw_boss_warning() -> void:
	var rect: Rect2 = BOSS_WARN_RECT
	# 淡入 0.25s / 淡出 0.5s
	var elapsed: float = BOSS_WARN_DURATION - _boss_warn_t
	var env: float = clampf(elapsed / 0.25, 0.0, 1.0)
	if _boss_warn_t < 0.5:
		env = minf(env, clampf(_boss_warn_t / 0.5, 0.0, 1.0))
	if env <= 0.0:
		return
	var pulse: float = 0.5 + 0.5 * sin(_time * 8.0)
	draw_style_box(_make_sb(
		Color(0.24, 0.035, 0.055, 0.90 * env),
		Color(1.0, 0.36, 0.40, (0.65 + 0.35 * pulse) * env),
		14, 2,
		Color(1.0, 0.22, 0.28, (0.30 + 0.25 * pulse) * env),
		16 + int(6.0 * pulse), Vector2(0, 4)
	), rect)
	draw_rect(Rect2(rect.position.x + 26, rect.position.y, rect.size.x - 52, 2), Color(1.0, 0.50, 0.50, (0.45 + 0.40 * pulse) * env))

	var cx: float = rect.position.x + rect.size.x * 0.5
	var title := "超级细菌来袭！"
	var title_size: int = 25
	var tw: float = _text_w(title, title_size)
	var icon_w: float = 26.0
	var gap: float = 10.0
	var total_w: float = icon_w + gap + tw
	var start_x: float = cx - total_w * 0.5
	_draw_warn_triangle(Vector2(start_x + 12.0, rect.position.y + 22.0), 11.0, Color(1.0, 0.84, 0.42, env))
	var tx: float = start_x + icon_w + gap
	var font: Font = _ui_font()
	draw_string_outline(font, Vector2(tx, rect.position.y + 30.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 8, Color(1.0, 0.30, 0.35, 0.35 * env))
	_text_bold(Vector2(tx, rect.position.y + 30.0), title, title_size, Color(1.0, 0.92, 0.72, env), 2)
	_text_center(cx, rect.position.y + 49.0, "它会召唤援军，并在残血时狂暴", 12, Color(1.0, 0.82, 0.76, 0.94 * env))


# ── 标题页（4 地图 + 难度 + 模式 + 最高分）──────────────

func _draw_particles() -> void:
	var pal: Dictionary = Data.PALETTE
	for i in range(18):
		var spd: float = 5.0 + float(i % 4) * 3.0
		var x: float = fmod(float(i) * 71.0 + _time * spd, Data.VIEW_SIZE.x + 20.0) - 10.0
		var y: float = 70.0 + fmod(float(i) * 97.0, 510.0) + sin(_time * 0.7 + float(i)) * 14.0
		var r: float = 1.4 + float(i % 4) * 0.7
		var a: float = 0.10 + 0.07 * (0.5 + 0.5 * sin(_time * 1.1 + float(i) * 1.7))
		draw_circle(Vector2(x, y), r, _a(pal.accent, a))


func _draw_menu() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	# 遮罩略淡，让渲染器的地图背景能透出来（选图时能看到切换）
	_coverage_overlay(0.74, 0.52)

	# 背景呼吸光环 + 微粒
	for i in range(3):
		var rr: float = 68.0 + float(i) * 26.0 + sin(_time * 0.8 + float(i) * 1.3) * 4.0
		draw_arc(Vector2(cx, 84), rr, 0.0, TAU, 96, _a(pal.accent, 0.06 - float(i) * 0.014), 1.4, true)
	_draw_particles()

	_text_spaced_center(cx, 36, "MICRO IMMUNE DEFENSE", 9, _a(pal.accent, 0.62), 2.6)

	# 大标题（压缩版，给下方选图/难度/模式留空间）
	var title := "细胞阵地"
	var font: Font = _ui_font()
	var tw: float = _text_w(title, 50)
	var tx: float = cx - tw * 0.5
	draw_string(font, Vector2(tx + 2, 90), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, Color(0, 0, 0, 0.45))
	draw_string_outline(font, Vector2(tx, 86), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, 10, Color(0.25, 0.82, 0.96, 0.22))
	draw_string_outline(font, Vector2(tx, 86), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, 4, Color(0.45, 0.92, 1.0, 0.35))
	draw_string(font, Vector2(tx, 86), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, Color(0.92, 0.98, 1.0, 1.0))

	_text_spaced_center(cx, 114, "CELL DEFENSE · 微观免疫塔防", 16, Color(0.55, 0.92, 1.0, 0.95), 2.2)

	draw_line(Vector2(cx - 140, 128), Vector2(cx - 12, 128), _a(pal.accent, 0.38), 1.0)
	draw_line(Vector2(cx + 12, 128), Vector2(cx + 140, 128), _a(pal.accent, 0.38), 1.0)
	draw_colored_polygon(_ngon_points(Vector2(cx, 128), 4.5, 4, 0.0), _a(pal.accent, 0.85))

	_text_center(cx, 150, "病毒与细菌正沿着组织通道入侵器官。部署免疫细胞，守住最后的防线。", 14, Color(0.84, 0.92, 0.98, 0.97))

	# 选择战场
	_text_center(cx, 176, "选择战场", 12, _a(pal.accent, 0.95), true)
	draw_line(Vector2(cx - 108, 171), Vector2(cx - 34, 171), _a(pal.accent, 0.30), 1.0)
	draw_line(Vector2(cx + 34, 171), Vector2(cx + 108, 171), _a(pal.accent, 0.30), 1.0)

	for i in range(Data.MAPS.size()):
		_draw_map_card(i)

	_draw_menu_selectors(pal)
	_draw_menu_highscore(pal)

	# 主按钮（呼吸光效 + hover 提亮）
	var rect: Rect2 = MENU_START_RECT
	var hovered: bool = _hover_id == "start"
	var pulse: float = 0.5 + 0.5 * sin(_time * 2.6)
	var bg: Color = Color(0.14, 0.60, 0.42) if not hovered else Color(0.22, 0.80, 0.55)
	var border: Color = Color(0.62, 1.0, 0.84, 0.85 + 0.15 * pulse)
	var shadow: Color = Color(0.22, 0.95, 0.62, 0.22 + 0.20 * pulse)
	draw_style_box(_make_sb(bg, border, 14, 2, shadow, 16 + int(6.0 * pulse), Vector2(0, 4)), rect)
	draw_line(Vector2(rect.position.x + 22, rect.position.y + 4), Vector2(rect.position.x + rect.size.x - 22, rect.position.y + 4), Color(1, 1, 1, 0.20), 2.0, true)
	_text_center_mid(cx, rect.position.y + rect.size.y * 0.5, "开始防御", 24, Color(0.98, 1.0, 0.99), true)

	# 下方操作提示
	var hint_col: Color = _a(pal.text_dim, 0.90)
	_text_center(cx, 492, "左键空地放置防御塔 · 点击已放置的塔升级或出售 · 右键取消选中", 11, hint_col)
	_text_center(cx, 513, "数字键 1-6 切换塔 · 空格提前召唤下一波拿奖励 · F 倍速 · P 暂停 · M 静音", 11, hint_col)
	_text_center(cx, 534, "12 波入侵（含超级细菌首领）· 飞行敌人不受迷宫影响，需直线布防", 11, hint_col)
	_text_center(cx, 555, "树突细胞提供光环强化 · 防御塔升到 Lv.2 可选升级分支 · 提前召唤有金币奖励", 11, hint_col)
	_text_center(cx, 590, "按 空格 或 点击按钮开始 · 器官失守即失败", 10, _a(pal.text_dim, 0.60))


func _draw_map_card(index: int) -> void:
	var pal: Dictionary = Data.PALETTE
	if index < 0 or index >= Data.MAPS.size():
		return
	var map: Dictionary = Data.MAPS[index]
	var acc: Color = map.get("accent", pal.accent)
	var rect: Rect2 = map_card_rect(index)
	var selected: bool = index == _current_map_index()
	var hovered: bool = _hover_id == ("map_%d" % index)

	var base := Color(0.035, 0.075, 0.12)
	var bg: Color
	var border: Color
	var bw: int = 1
	var shadow_col := Color(0, 0, 0, 0)
	var shadow_size: int = 0
	if selected:
		var mixed: Color = base.lerp(acc, 0.16)
		bg = Color(mixed.r, mixed.g, mixed.b, 0.94)
		border = _a(acc, 0.95)
		bw = 2
		shadow_col = _a(acc, 0.28 + 0.10 * sin(_time * 3.6))
		shadow_size = 14
	elif hovered:
		var mixed2: Color = base.lerp(acc, 0.09)
		bg = Color(mixed2.r, mixed2.g, mixed2.b, 0.92)
		border = _a(acc, 0.78)
		shadow_col = _a(acc, 0.14)
		shadow_size = 10
	else:
		bg = Color(base.r, base.g, base.b, 0.88)
		border = _a(pal.panel_border, 0.80)
	draw_style_box(_make_sb(bg, border, 13, bw, shadow_col, shadow_size, Vector2(0, 4)), rect)

	# 顶部主题色条
	var strip_a: float = 0.95 if selected else (0.65 if hovered else 0.38)
	draw_rect(Rect2(rect.position.x + 14, rect.position.y + 1, rect.size.x - 28, 2), _a(acc, strip_a))

	# 地图名 + 难度星级（程序化五角星）
	_text_bold(Vector2(rect.position.x + 14, rect.position.y + 24), str(map.get("name", "")), 16, Color(0.95, 0.98, 1.0, 1.0), 1)
	var diff: int = clampi(int(map.get("difficulty", 1)), 1, 3)
	var star_r: float = 5.0
	var star_gap: float = 12.5
	var star_y: float = rect.position.y + 19.5
	for k in range(3):
		var sxc: float = rect.position.x + rect.size.x - 14.0 - star_r - float(2 - k) * star_gap
		var scol: Color = acc if k < diff else _a(pal.text_dim, 0.28)
		_draw_star(Vector2(sxc, star_y), star_r, star_r * 0.45, scol)
	_text_right(rect.position.x + rect.size.x - 14.0 - star_r * 2.0 - star_gap * 2.0 - 6.0, rect.position.y + 23, "难度", 9, _a(pal.text_dim, 0.80))

	# 副标题
	_text(Vector2(rect.position.x + 14, rect.position.y + 43), str(map.get("subtitle", "")), 11, Color(acc.r, acc.g, acc.b, 0.95))
	draw_line(Vector2(rect.position.x + 14, rect.position.y + 51), Vector2(rect.position.x + rect.size.x - 14, rect.position.y + 51), _a(pal.panel_border, 0.35), 1.0)

	# 描述（最多两行，自动均衡换行/省略）
	var lines: Array = _wrap_text_lines(str(map.get("desc", "")), 10, rect.size.x - 28.0, 2)
	for li in range(lines.size()):
		_text(Vector2(rect.position.x + 14, rect.position.y + 65 + li * 15), str(lines[li]), 10, Color(0.82, 0.89, 0.95, 0.94))

	# 右下角状态徽章
	if selected or hovered:
		var badge_w: float = 50.0
		var badge_rect := Rect2(rect.position.x + rect.size.x - 14.0 - badge_w, rect.position.y + 88.0, badge_w, 16.0)
		if selected:
			draw_style_box(_make_sb(_a(acc, 0.24), _a(acc, 0.88), 8, 1), badge_rect)
			_text_center_mid(badge_rect.position.x + badge_w * 0.5, badge_rect.position.y + 8.0, "已选择", 10, Color(0.96, 0.99, 1.0, 1.0), true)
		else:
			draw_style_box(_make_sb(Color(0.10, 0.16, 0.23, 0.75), _a(pal.accent, 0.55), 8, 1), badge_rect)
			_text_center_mid(badge_rect.position.x + badge_w * 0.5, badge_rect.position.y + 8.0, "点击选择", 10, _a(pal.text, 0.90))


func _draw_toggle_button(rect: Rect2, label: String, hovered: bool, selected: bool, sel_col: Color, pal: Dictionary, font_size: int = 12) -> void:
	var bg := Color(0.055, 0.105, 0.16, 0.92)
	var border: Color = _a(pal.panel_border, 0.80)
	var bw: int = 1
	var shadow_col := Color(0, 0, 0, 0)
	var shadow_size: int = 0
	if selected:
		bg = bg.lerp(sel_col, 0.28)
		border = _a(sel_col, 0.95)
		bw = 2
		shadow_col = _a(sel_col, 0.20 + 0.08 * sin(_time * 3.6))
		shadow_size = 8
	if hovered:
		bg = bg.lightened(0.10)
		if not selected:
			border = _a(pal.accent, 0.90)
			bw = 2
	draw_style_box(_make_sb(bg, border, 8, bw, shadow_col, shadow_size), rect)
	var tc: Color = Color(1, 1, 1, 1) if selected else _a(pal.text, 0.88)
	_text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, label, font_size, tc, true)


func _draw_menu_selectors(pal: Dictionary) -> void:
	var diff_idx: int = _current_difficulty_index()
	var mode_key: String = _current_mode()
	var d0: Rect2 = difficulty_rect(0)
	_text_right(d0.position.x - 8.0, d0.position.y + d0.size.y * 0.5 + 12.0 * 0.35, "难度", 12, _a(pal.text_dim, 0.95), true)
	for i in range(Data.DIFFICULTIES.size()):
		var d: Dictionary = Data.DIFFICULTIES[i]
		_draw_toggle_button(difficulty_rect(i), str(d.get("name", "")), _hover_id == ("diff_%d" % i), i == diff_idx, pal.gold, pal, 13)
	var m0: Rect2 = mode_rect(0)
	_text_right(m0.position.x - 8.0, m0.position.y + m0.size.y * 0.5 + 12.0 * 0.35, "模式", 12, _a(pal.text_dim, 0.95), true)
	for i in range(Data.MODES.size()):
		var m: Dictionary = Data.MODES[i]
		_draw_toggle_button(mode_rect(i), str(m.get("name", "")), _hover_id == ("mode_%d" % i), str(m.get("key", "")) == mode_key, pal.accent, pal, 12)
	# 选中项描述
	var diff: Dictionary = Data.DIFFICULTIES[clampi(diff_idx, 0, Data.DIFFICULTIES.size() - 1)]
	var mdef: Dictionary = Data.MODES[clampi(_mode_index(mode_key), 0, Data.MODES.size() - 1)]
	var desc: String = "难度：%s   ·   %s：%s" % [str(diff.get("desc", "")), str(mdef.get("name", "")), str(mdef.get("desc", ""))]
	_text_center(576.0, 356.0, desc, 11, _a(pal.text_dim, 0.92))


func _draw_menu_highscore(pal: Dictionary) -> void:
	var map: Dictionary = _current_map()
	var diff: Dictionary = _current_difficulty()
	var best: Dictionary = _get_best(str(map.get("id", "")), str(diff.get("key", "normal")), _current_mode())
	var best_score: int = int(best.get("score", 0))
	var best_wave: int = int(best.get("wave", 0))
	var has_record: bool = best_score > 0 or best_wave > 0
	var text: String = ""
	if has_record:
		text = "最高分 %s · 最佳波次 %d" % [_fmt_num(best_score), best_wave]
	else:
		text = "暂无记录 · 来创造第一个最高分吧"
	var tw: float = _text_w(text, 11)
	var pill_w: float = 46.0 + tw
	var rect := Rect2(576.0 - pill_w * 0.5, 365.0, pill_w, 24.0)
	var bg := Color(0.060, 0.105, 0.150, 0.88)
	var border: Color = _a(pal.gold, 0.50) if has_record else _a(pal.panel_border, 0.55)
	draw_style_box(_make_sb(bg, border, 12, 1), rect)
	var cy: float = rect.position.y + rect.size.y * 0.5
	_draw_star(Vector2(rect.position.x + 16.0, cy), 5.0, 2.3, pal.gold if has_record else _a(pal.text_dim, 0.55))
	var tx: float = rect.position.x + 32.0
	var baseline: float = cy + 11.0 * 0.35
	if has_record:
		_text_bold(Vector2(tx, baseline), text, 11, Color(1.0, 0.90, 0.58), 1)
	else:
		_text(Vector2(tx, baseline), text, 11, _a(pal.text_dim, 0.92))


# ── 暂停遮罩（继续 / 重新开始 / 返回标题）───────────────

func _draw_action_button(rect: Rect2, label: String, hovered: bool, primary: bool, font_size: int = 19) -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = rect.position.x + rect.size.x * 0.5
	var cy: float = rect.position.y + rect.size.y * 0.5
	if primary:
		var bg: Color = Color(0.14, 0.60, 0.42) if not hovered else Color(0.22, 0.80, 0.55)
		var border: Color = Color(0.62, 1.0, 0.84, 0.80 if not hovered else 1.0)
		var shadow: Color = Color(0.22, 0.95, 0.62, 0.22 if hovered else 0.10)
		draw_style_box(_make_sb(bg, border, 11, 2, shadow, 14 if hovered else 8, Vector2(0, 3)), rect)
		draw_line(Vector2(rect.position.x + 20, rect.position.y + 4), Vector2(rect.position.x + rect.size.x - 20, rect.position.y + 4), Color(1, 1, 1, 0.18), 1.5, true)
		_text_center_mid(cx, cy, label, font_size, Color(0.98, 1.0, 0.99), true)
	else:
		var bg2: Color = Color(0.075, 0.14, 0.21, 0.96) if not hovered else Color(0.12, 0.21, 0.30, 0.98)
		var border2: Color = _a(pal.panel_border, 0.85) if not hovered else _a(pal.accent, 0.95)
		draw_style_box(_make_sb(bg2, border2, 11, 2 if hovered else 1), rect)
		_text_center_mid(cx, cy, label, font_size, pal.text, true)


func _draw_pause_overlay() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y), Color(0.012, 0.028, 0.050, 0.62))
	draw_style_box(_make_sb(Color(0.035, 0.075, 0.125, 0.98), _a(pal.accent, 0.55), 16, 2, Color(0, 0, 0, 0.55), 26, Vector2(0, 10)), PAUSE_PANEL_RECT)
	draw_style_box(_make_sb(_a(pal.accent, 0.85), _a(pal.accent, 0.0), 2, 0), Rect2(cx - 24, PAUSE_PANEL_RECT.position.y + 14, 48, 4))
	_text_center(cx, 222, "已暂停", 32, Color(0.93, 0.98, 1.0), true)
	_text_center(cx, 248, "游戏已停止 · 随时可以继续", 12, pal.text_dim)
	_draw_action_button(PAUSE_RESUME_RECT, "继续 (P)", _hover_id == "resume", true, 19)
	_draw_action_button(PAUSE_RESTART_RECT, "重新开始", _hover_id == "pause_restart", false, 19)
	_draw_action_button(PAUSE_BACK_RECT, "返回标题", _hover_id == "pause_back", false, 19)
	_text_center(cx, 468, "P / Esc 继续 · F 切换倍速 · U 升级 · S 出售", 11, _a(pal.text_dim, 0.80))


# ── v4：新手三步引导（首次进入标题页/游戏时出现，可跳过，持久化到 tutorial_path）──

func _ensure_tutorial_loaded() -> void:
	if game == null:
		return
	if _tutorial_loaded and _tutorial_loaded_path == tutorial_path:
		return
	_tutorial_loaded = true
	_tutorial_loaded_path = tutorial_path
	tutorial_done = false
	tutorial_active = false
	tutorial_step = 0
	if tutorial_path != "" and FileAccess.file_exists(tutorial_path):
		var cfg := ConfigFile.new()
		if cfg.load(tutorial_path) == OK:
			tutorial_done = bool(cfg.get_value("tutorial", "done", false))
	if not tutorial_done:
		_activate_tutorial_for_state()


func _tutorial_state() -> String:
	if game == null:
		return ""
	return str(_game_get("state", ""))


func _activate_tutorial_for_state() -> void:
	if game == null or tutorial_done:
		tutorial_active = false
		tutorial_step = 0
		return
	var state: String = _tutorial_state()
	if state == "menu":
		tutorial_active = true
		tutorial_step = 1
	elif state == "ready":
		tutorial_active = true
		tutorial_step = 2
	elif state == "fighting":
		tutorial_active = true
		tutorial_step = 3
	else:
		tutorial_active = false
		tutorial_step = 0


func _tutorial_visible_for_state() -> bool:
	if game == null or tutorial_done or not tutorial_active:
		return false
	var state: String = _tutorial_state()
	if state == "menu":
		return tutorial_step == 1
	if state == "ready" or state == "fighting":
		if bool(_game_get("paused", false)):
			return false
		return tutorial_step >= 2
	return false


func _tick_tutorial() -> void:
	if game == null:
		return
	if tutorial_done:
		if tutorial_active or tutorial_step != 0:
			tutorial_active = false
			tutorial_step = 0
		return
	var state: String = _tutorial_state()
	if state != "menu" and state != "ready" and state != "fighting":
		return
	if bool(_game_get("paused", false)) and state != "menu":
		return
	if not tutorial_active:
		_activate_tutorial_for_state()
		return
	if tutorial_step <= 1:
		if state != "menu":
			tutorial_step = 2
			tutorial_active = true
	elif tutorial_step == 2:
		var towers_n: int = _game_towers_size()
		if state == "fighting" and int(_game_get("wave", 0)) > 0:
			_complete_tutorial()
		elif towers_n > 0:
			tutorial_step = 3
	elif tutorial_step >= 3:
		if state == "fighting" and int(_game_get("wave", 0)) > 0:
			_complete_tutorial()


func _save_tutorial_done() -> void:
	if tutorial_path == "":
		return
	var cfg := ConfigFile.new()
	cfg.set_value("tutorial", "done", true)
	cfg.save(tutorial_path)


func _complete_tutorial() -> void:
	tutorial_active = false
	tutorial_step = 0
	tutorial_done = true
	_save_tutorial_done()


## 公开：跳过新手引导（并持久化，之后不再出现）
func skip_tutorial() -> void:
	if game == null:
		# 未绑定 game 的独立 UI 实例：只改内存状态，不读写 user:// 文件
		tutorial_active = false
		tutorial_step = 0
		tutorial_done = true
		return
	_ensure_tutorial_loaded()
	_complete_tutorial()
	queue_redraw()


## 公开：重置引导状态并删除存档文件（测试用；正常玩家不会调用）
func reset_tutorial_for_test() -> void:
	if game == null:
		tutorial_done = false
		tutorial_active = false
		tutorial_step = 0
		return
	if tutorial_path != "" and FileAccess.file_exists(tutorial_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tutorial_path))
	tutorial_done = false
	tutorial_active = false
	tutorial_step = 0
	_tutorial_loaded = true
	_tutorial_loaded_path = tutorial_path
	if game != null:
		_activate_tutorial_for_state()
	queue_redraw()


func _tutorial_text_lines(step: int) -> Array:
	match step:
		1:
			return ["在标题页选择地图、难度和模式，", "再点击「开始」进入战场。"]
		2:
			return ["点击底部卡片选择防御塔，", "再点击空地放下防御塔。"]
		_:
			return ["按空格或点击「召唤」按钮，", "开始抵御第一波入侵。"]


func _draw_tutorial() -> void:
	if game == null:
		return
	var pal: Dictionary = Data.PALETTE
	var p: Rect2 = tutorial_panel_rect()
	var accent: Color = Color(0.45, 0.86, 1.0)
	draw_style_box(_make_sb(Color(0.025, 0.060, 0.100, 0.96), _a(accent, 0.72), 12, 1, Color(0, 0, 0, 0.45), 14, Vector2(0, 6)), p)
	draw_rect(Rect2(p.position.x + 4.0, p.position.y + 10.0, 3.0, p.size.y - 20.0), _a(accent, 0.85))
	var step: int = clampi(tutorial_step, 1, 3)
	_text_bold(Vector2(p.position.x + 14.0, p.position.y + 23.0), "新手引导 %d/3" % step, 12, Color(0.86, 0.97, 1.0), 1)
	# 步骤进度圆点（标题右侧，避开跳过按钮）
	for i in range(3):
		var dc := Vector2(p.position.x + 100.0 + float(i) * 11.0, p.position.y + 19.0)
		if i + 1 == step:
			draw_circle(dc, 3.6, accent)
		elif i + 1 < step:
			draw_circle(dc, 3.0, Color(0.45, 0.95, 0.72))
		else:
			draw_circle(dc, 3.0, _a(pal.text_dim, 0.35))
	# 跳过按钮（只有它消费点击）
	var sr: Rect2 = tutorial_skip_rect()
	var hovered: bool = _hover_id == "tutorial_skip"
	var sb_bg: Color = Color(0.10, 0.19, 0.27, 0.98) if not hovered else Color(0.18, 0.32, 0.43, 0.98)
	draw_style_box(_make_sb(sb_bg, _a(accent, 0.80 if hovered else 0.45), 7, 1), sr)
	_text_center_mid(sr.position.x + sr.size.x * 0.5, sr.position.y + sr.size.y * 0.5, "跳过引导", 10, Color(0.90, 0.97, 1.0), true)
	# 正文两行
	var lines: Array = _tutorial_text_lines(step)
	var ly: float = p.position.y + 47.0
	for line in lines:
		_draw_text_fit(Vector2(p.position.x + 14.0, ly), str(line), 11, _a(pal.text, 0.96), p.size.x - 28.0)
		ly += 18.0
	# 底部小提示
	_draw_text_fit(Vector2(p.position.x + 14.0, p.position.y + p.size.y - 10.0), "引导不会挡住操作 · 可随时点右上角跳过", 9, _a(pal.text_dim, 0.72), p.size.x - 28.0)


# ── 胜利 / 失败结算（得分 / 星级 / 评级 / 用时 / 最高连击 / 每波成绩条 / 换图）──

## 秒 → m:ss（负数按 0 处理）
func _fmt_time(seconds: float) -> String:
	var total: int = maxi(0, int(floor(seconds)))
	var m: int = int(floor(float(total) / 60.0))
	var sec: int = total % 60
	return "%d:%02d" % [m, sec]


func _result_time_seconds(res: Dictionary) -> float:
	var v = res.get("time") if res.has("time") else null
	if v != null:
		return float(v)
	return float(_game_get("elapsed_time", 0.0))


func _result_max_combo(res: Dictionary, stats: Dictionary) -> int:
	var v = res.get("max_combo") if res.has("max_combo") else null
	if v != null:
		return maxi(0, int(v))
	return maxi(0, int(stats.get("max_combo", 0)))


func _result_wave_log(res: Dictionary, stats: Dictionary) -> Array:
	var v = res.get("wave_log") if res.has("wave_log") else null
	if v is Array:
		return v
	var sv = stats.get("wave_log", null)
	if sv is Array:
		return sv
	return []


func _compare_wave_log(a, b) -> bool:
	var wa: int = int(a.get("wave", 0)) if a is Dictionary else 0
	var wb: int = int(b.get("wave", 0)) if b is Dictionary else 0
	return wa < wb


## 结算页每波成绩窗口：过滤非法项、按波次升序，超过 max_n 时取最后 max_n 波（无尽模式标注）
func _wave_log_window(log_arr: Array, max_n: int = 12) -> Array:
	var items: Array = []
	for e in log_arr:
		if e is Dictionary:
			items.append(e)
	items.sort_custom(Callable(self, "_compare_wave_log"))
	if items.size() > max_n:
		var out: Array = []
		for i in range(items.size() - max_n, items.size()):
			out.append(items[i])
		return out
	return items


func _draw_result_wave_section(cx: float, log_arr: Array, is_endless: bool, pal: Dictionary) -> void:
	var items: Array = _wave_log_window(log_arr, 12)
	var total_count: int = 0
	for e in log_arr:
		if e is Dictionary:
			total_count += 1
	_text_bold(Vector2(cx - 252.0, 350.0), "每波成绩", 11, _a(pal.accent, 0.95), 1)
	var note: String = ""
	if items.is_empty():
		note = "暂无每波记录"
	elif is_endless:
		note = "无尽 · 最近 %d 波（共 %d 波）· 圆点=变异波" % [items.size(), total_count]
	else:
		note = "共 %d 波 · 圆点=变异波" % total_count
	_text_right(cx + 252.0, 350.0, note, 9, _a(pal.text_dim, 0.86))
	if items.is_empty():
		_text_center(cx, 390.0, "打完一波后会在这里显示得分条", 10, _a(pal.text_dim, 0.70))
		return
	var max_score: int = 0
	for e in items:
		max_score = maxi(max_score, maxi(0, int(e.get("score", 0))))
	var n: int = items.size()
	var slot_w: float = 42.0
	var bar_w: float = 24.0
	var total_w: float = float(n) * slot_w - (slot_w - bar_w)
	var x0: float = cx - total_w * 0.5
	var track_top: float = 364.0
	var track_h: float = 34.0
	var mark_y: float = 357.0
	var label_y: float = 411.0
	for i in range(n):
		var e: Dictionary = items[i]
		var bx: float = x0 + float(i) * slot_w + (slot_w - bar_w) * 0.5
		var track := Rect2(bx, track_top, bar_w, track_h)
		draw_style_box(_make_sb(Color(0.35, 0.85, 0.95, 0.05), _a(pal.panel_border, 0.35), 3, 1), track)
		var sc: int = maxi(0, int(e.get("score", 0)))
		var ratio: float = float(sc) / float(maxi(1, max_score))
		var bh: float = maxf(2.5, track_h * ratio) if sc > 0 else 2.0
		var leaks: int = int(e.get("leaks", 0))
		var fill_col: Color = pal.gold if leaks <= 0 else Color(1.0, 0.62, 0.40)
		var fill := Rect2(bx + 1.0, track_top + track_h - 1.0 - bh, bar_w - 2.0, bh)
		draw_style_box(_make_sb(_a(fill_col, 0.86), _a(fill_col, 0.95), 2, 0), fill)
		var mkey: String = str(e.get("mutation", ""))
		var mdef: Dictionary = Data.mutation_def(mkey)
		if not mdef.is_empty():
			var mcol: Color = mdef.get("color", pal.accent)
			draw_circle(Vector2(bx + bar_w * 0.5, mark_y), 3.0, mcol)
			draw_circle(Vector2(bx + bar_w * 0.5 - 0.8, mark_y - 0.8), 1.0, Color(1, 1, 1, 0.55))
		var wnum: int = int(e.get("wave", i + 1))
		_text_center(bx + bar_w * 0.5, label_y, str(wnum), 8, _a(pal.text_dim, 0.86))


func _draw_result(state: String) -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	_coverage_overlay(0.84, 0.68)

	var raw_res = _game_get("result", {})
	var res: Dictionary = raw_res if raw_res is Dictionary else {}
	var map_cur: Dictionary = _current_map()
	var diff_cur: Dictionary = _current_difficulty()
	var mode_cur: String = str(res.get("mode", _current_mode()))
	var is_endless: bool = mode_cur == "endless"
	var won: bool = bool(res.get("won", state == "won"))
	var raw_stats = _game_get("stats", {})
	var stats: Dictionary = raw_stats if raw_stats is Dictionary else {}

	var map_name: String = str(res.get("map_name", map_cur.get("name", "")))
	var diff_name: String = str(res.get("difficulty_name", diff_cur.get("name", "")))
	var score: int = int(res.get("score", _game_get("score", 0)))
	var stars: int = clampi(int(res.get("stars", _game_get("rating_stars", 0))), 0, 3)
	var grade: String = str(res.get("grade", _game_get("rating_grade", ""))).to_upper()
	var new_record: bool = bool(res.get("new_record", false))
	var best_score: int = int(res.get("best_score", 0))
	var best_wave: int = int(res.get("best_wave", 0))
	var wave_n: int = int(_game_get("wave", 0))
	var hp: int = int(_game_get("health", 0))
	var time_sec: float = _result_time_seconds(res)
	var time_txt: String = _fmt_time(time_sec)
	var max_combo_val: int = _result_max_combo(res, stats)
	var wave_log_arr: Array = _result_wave_log(res, stats)

	var accent_col: Color
	if is_endless:
		accent_col = Color(1.0, 0.82, 0.42)
	elif won:
		accent_col = Color(0.55, 0.98, 0.78)
	else:
		accent_col = Color(1.0, 0.42, 0.46)
	draw_style_box(_make_sb(Color(0.032, 0.070, 0.115, 0.98), _a(accent_col, 0.70), 16, 2, Color(0, 0, 0, 0.55), 30, Vector2(0, 12)), RESULT_PANEL_RECT)
	var bar_col: Color = accent_col if (is_endless or not won) else Color(0.95, 0.82, 0.40)
	draw_style_box(_make_sb(_a(bar_col, 0.90), _a(bar_col, 0.0), 2, 0), Rect2(cx - 28, RESULT_PANEL_RECT.position.y + 14, 56, 4))

	# 标题
	var title: String = "无尽挑战结束" if is_endless else ("防线守住了！" if won else "器官失守…")
	var title_col: Color = Color(1.0, 0.86, 0.50) if is_endless else (Color(0.60, 0.99, 0.80) if won else Color(1.0, 0.44, 0.48))
	var font: Font = _ui_font()
	var title_size: int = 32
	var tw: float = _text_w(title, title_size)
	draw_string_outline(font, Vector2(cx - tw * 0.5, 170), title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 10, _a(title_col, 0.22))
	_text_bold(Vector2(cx - tw * 0.5, 170), title, title_size, title_col, 2)

	# 副标题：地图名 · 难度名 · 模式 + 结果信息
	var sub_parts: Array = []
	if map_name != "":
		sub_parts.append(map_name)
	if diff_name != "":
		sub_parts.append(diff_name)
	sub_parts.append(_mode_label(mode_cur))
	if is_endless:
		sub_parts.append("坚持到第 %d 波" % wave_n)
	elif won:
		sub_parts.append("器官剩余 %d / %d" % [hp, Data.MAX_HEALTH])
	else:
		sub_parts.append("坚持到了第 %d 波" % wave_n)
	_text_center(cx, 192, " · ".join(sub_parts), 13, pal.text_dim)
	draw_line(Vector2(RESULT_PANEL_RECT.position.x + 40, 202), Vector2(RESULT_PANEL_RECT.position.x + RESULT_PANEL_RECT.size.x - 40, 202), _a(pal.panel_border, 0.55), 1.0)

	# ── 得分 + 评级 ──
	var left_cx: float = 460.0
	var right_cx: float = 700.0
	_text_center(left_cx, 219, "得分", 12, _a(pal.text_dim, 0.95), true)
	var score_txt: String = _fmt_num(maxi(0, score))
	var score_size: int = 28
	if _text_w(score_txt, score_size) > 230.0:
		score_size = 22
	if _text_w(score_txt, score_size) > 230.0:
		score_size = 18
	_text_center(left_cx, 251, score_txt, score_size, Color(1.0, 0.86, 0.42), true)

	if new_record:
		var pulse: float = 0.5 + 0.5 * sin(_time * 5.0)
		var nr_w: float = 92.0
		var nr_rect := Rect2(left_cx - nr_w * 0.5, 258, nr_w, 20)
		draw_style_box(_make_sb(
			Color(1.0, 0.82, 0.35, 0.22 + 0.10 * pulse),
			Color(1.0, 0.86, 0.45, 0.75 + 0.25 * pulse),
			10, 1,
			Color(1.0, 0.80, 0.30, 0.20 + 0.18 * pulse),
			8 + int(4.0 * pulse)
		), nr_rect)
		_text_center_mid(left_cx, 268, "新纪录！", 12, Color(1.0, 0.95, 0.72), true)
	else:
		if res.is_empty() and best_score <= 0 and best_wave <= 0:
			var fb: Dictionary = _get_best(str(map_cur.get("id", "")), str(diff_cur.get("key", "normal")), mode_cur)
			best_score = int(fb.get("score", 0))
			best_wave = int(fb.get("wave", 0))
		if best_score > 0 or best_wave > 0:
			_text_center(left_cx, 272, "最高分 %s · 最佳波次 %d" % [_fmt_num(best_score), best_wave], 10, _a(pal.text_dim, 0.95))
		else:
			_text_center(left_cx, 272, "继续挑战最高分吧", 10, _a(pal.text_dim, 0.85))

	# 评级：3 颗程序化五角星 + 等级字母徽章
	_text_center(right_cx, 219, "评级", 12, _a(pal.text_dim, 0.95), true)
	var gcol: Color = _grade_color(grade)
	var badge_c := Vector2(right_cx - 38.0, 248.0)
	var badge_r: float = 19.0
	draw_circle(badge_c, badge_r + 4.0, _a(gcol, 0.12))
	draw_circle(badge_c, badge_r, _a(gcol, 0.22))
	draw_arc(badge_c, badge_r, 0.0, TAU, 40, _a(gcol, 0.92), 2.2, true)
	var letter: String = grade if grade != "" else "-"
	_text_center_mid(badge_c.x, badge_c.y, letter, 23, gcol if grade != "" else _a(pal.text_dim, 0.80), true)
	for k in range(3):
		var sxc: float = right_cx + 8.0 + float(k) * 22.0
		var on: bool = k < stars
		_draw_star(Vector2(sxc, 248.0), 9.0, 4.0, Color(1.0, 0.84, 0.36) if on else _a(pal.text_dim, 0.24))
	draw_line(Vector2(RESULT_PANEL_RECT.position.x + 40, 286), Vector2(RESULT_PANEL_RECT.position.x + RESULT_PANEL_RECT.size.x - 40, 286), _a(pal.panel_border, 0.55), 1.0)

	# 统计 7 项（4 列 × 2 行：原有 5 项 + 本局用时 + 最高连击）
	var leaks: int = int(stats.get("leaks", 0))
	var wave_txt: String = ("%d 波" % wave_n) if is_endless else ("%d / %d" % [clampi(wave_n, 0, Data.TOTAL_WAVES), Data.TOTAL_WAVES])
	var stat_items: Array = [
		["到达波次", wave_txt, pal.text],
		["击杀敌人", "%d" % int(stats.get("kills", 0)), pal.text],
		["获得金币", "%d" % int(stats.get("gold_earned", 0)), pal.gold],
		["建造防御塔", "%d" % int(stats.get("towers_built", 0)), pal.text],
		["漏怪", "%d" % leaks, pal.danger if leaks > 0 else pal.text],
		["本局用时", time_txt, pal.text],
		["最高连击", "%d" % max_combo_val, pal.accent],
	]
	var grid_x0: float = 324.0
	var col_w: float = 126.0
	var row_y0: float = 308.0
	for row_i in range(2):
		var by: float = row_y0 + float(row_i) * 20.0
		if row_i % 2 == 0:
			draw_style_box(_make_sb(Color(0.35, 0.85, 0.95, 0.045), Color(0, 0, 0, 0), 8, 0), Rect2(grid_x0 - 6.0, by - 13.0, col_w * 4.0, 19.0))
		for col_i in range(4):
			var idx: int = row_i * 4 + col_i
			if idx >= stat_items.size():
				continue
			var item: Array = stat_items[idx]
			var ix: float = grid_x0 + float(col_i) * col_w
			_text(Vector2(ix, by), str(item[0]), 11, pal.text_dim)
			_text_right(ix + col_w - 8.0, by, str(item[1]), 13, item[2], true)

	# 每波成绩条（普通 12 波；无尽取最后 12 波并标注）
	_draw_result_wave_section(cx, wave_log_arr, is_endless, pal)

	# 按钮：再来一局 / 更换地图/难度 + 小字提示
	_draw_action_button(RESULT_RESTART_RECT, "再来一局", _hover_id == "again", true, 20)
	_draw_action_button(RESULT_MENU_RECT, "更换地图/难度", _hover_id == "to_menu", false, 18)
	_text_center(cx, 512, "按 R 也可重新开始 · U 升级 · S 出售", 11, _a(pal.text_dim, 0.85))
