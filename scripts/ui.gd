extends Node2D
## 细胞阵地 v3 —— 界面层（顶部 HUD / 6 卡建造栏 / 塔详情与分支升级 / 标题页选图选难度选模式 / 暂停 / 结算 / 波次预告 / Boss 警告）
## 全部用 _draw() 程序化绘制，不依赖外部图片素材。
## 用法：main 设置 ui.game 后 add_child(ui)，并把 game.event 连到 on_event；
## 每帧读取 selected_build_type / selected_tower，鼠标点击先交给 handle_click(pos)。

const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")

## 顶栏静音按钮点击时发出；main.gd 把它接到 audio.toggle_mute()（UI 不直接依赖音频模块）。
signal mute_requested
## v7：暂停页分轨音量滑条；main.gd 分别接到 audio.set_music_volume / set_sfx_volume。
signal music_volume_changed(value: float)
signal sfx_volume_changed(value: float)
## v14c：标题页「演武场」入口点击时发出；main.gd 接到 showcase.open()（UI 不直接依赖 showcase.gd）。
signal showcase_requested

# ── 布局常量（绘制与点击命中共用同一套，避免错位）──────
const CARD_SIZE := Vector2(168, 72)
const CARD_GAP := 6.0
const CARD_Y := 568.0
# v15 方案 A：极简主屏（单主按钮 + 两枚次按钮）+ 备战配置弹窗
const MENU_START_RECT := Rect2(446, 326, 260, 56)
const MAP_CARD_SIZE := Vector2(246, 110)   # 旧常量保留（外部可能引用），主屏不再画 4 图墙
const MAP_CARD_GAP := 12.0
const MAP_CARD_Y := 186.0
const MENU_SHOWCASE_RECT := Rect2(446, 398, 124, 38)
const MENU_CODEX_RECT := Rect2(582, 398, 124, 38)
const PREP_PANEL_RECT := Rect2(256, 76, 640, 496)
const PREP_CLOSE_RECT := Rect2(852, 90, 30, 30)
const PREP_PREV_RECT := Rect2(276, 206, 38, 64)
const PREP_NEXT_RECT := Rect2(838, 206, 38, 64)
const PREP_MAP_CARD_RECT := Rect2(326, 138, 500, 198)
const PREP_START_RECT := Rect2(446, 486, 260, 50)
const PREP_CFG_SLOT_RECT := Rect2(284, 372, 584, 92)
const PREP_DIFF_X0 := 348.0
const PREP_DIFF_W := 82.0
const PREP_DIFF_GAP := 6.0
const PREP_DIFF_Y := 384.0
const PREP_MODE_X0 := 348.0
const PREP_MODE_W := 108.0
const PREP_MODE_GAP := 8.0
const PREP_MODE_Y := 424.0
const PREP_DOT_CY := 348.0
const PAUSE_PANEL_RECT := Rect2(376, 124, 400, 422)
const PAUSE_RESUME_RECT := Rect2(426, 270, 300, 48)
const PAUSE_RESTART_RECT := Rect2(426, 330, 300, 48)
const PAUSE_BACK_RECT := Rect2(426, 390, 300, 48)
# v10：结算弹窗舒展放大（600×476，垂直居中于 1152×648）；内部层次见下方 RESULT_* 常量
const RESULT_PANEL_RECT := Rect2(276, 86, 600, 476)
const RESULT_RESTART_RECT := Rect2(366, 484, 204, 44)
const RESULT_MENU_RECT := Rect2(582, 484, 204, 44)
const RESULT_SCORE_CARD_RECT := Rect2(340, 180, 220, 64)
const RESULT_RATING_CARD_RECT := Rect2(592, 180, 220, 64)
const RESULT_STATS_GRID_RECT := Rect2(316, 256, 520, 56)     # v11：1 排 4 张舒展大卡（124×56，间距 8）
const RESULT_MID_RECT := Rect2(316, 324, 520, 144)           # 每波成绩 / 伤害构成 玻璃子容器
const RESULT_TAB_W := 84.0
const RESULT_TAB_H := 22.0
const RESULT_TAB_Y := 332.0
const RESULT_WAVE_MARKER_Y := 369.0                          # 变异波圆点行（tab 底 354 + 15 留白）
const RESULT_WAVE_TRACK_TOP := 379.0
const RESULT_WAVE_TRACK_H := 54.0
const RESULT_WAVE_LABEL_Y := 450.0
const BOSS_WARN_RECT := Rect2(346, 76, 460, 60)
const BOSS_WARN_DURATION := 2.6
# v10：顶栏带角标图标按钮（如倍速 ×1/×2/×3）的图标+文字排版常量
const ICON_BTN_EXTRA_ICON := 11.0
const ICON_BTN_EXTRA_GAP := 3.0
const ICON_BTN_EXTRA_FONT := 11
# ── v6：手感反馈计时常量 ───────────────────────────────
const SHAKE_DUR := 0.28           # 缺金抖动时长（秒）
const TOAST_DUR := 1.15           # 缺金差额漂浮提示时长（秒）
const GOLD_POP_DUR := 0.24        # 顶栏金币弹跳高亮时长（秒）
const HP_FLASH_DUR := 0.36        # 器官掉血红闪时长（秒）
const COMBO_FADE_IN := 0.10       # 连击胶囊淡入时长（秒）
const COMBO_FADE_OUT := 0.16      # 连击归零后淡出时长（秒）
const MENU_HOTKEY_HINT := "左键放塔 · 1-6 选塔 · 空格 召唤 · F 倍速 · P 暂停 · H 免疫手册"
const PAUSE_HOTKEY_HINT := "P / Esc 继续 · F 倍速 · U/I 升级 · S 出售 · T 切目标 · H 手册"

var game
var selected_build_type: String = "neutrophil"   # 当前待放置的塔类型 key（main 每帧读取）
var selected_tower: Dictionary = {}              # 当前选中的已放置塔（game.towers 里的同一引用）

var _time: float = 0.0
var _mouse_pos: Vector2 = Vector2.ZERO
var _hover_id: String = ""
var _cursor_pointing: bool = false
var _boss_warn_t: float = 0.0                    # Boss 警告横幅剩余显示时间（秒）
var _boss_warn_variant: String = ""              # v14b：当前警告横幅的 Boss 变体 key（"" = 旧版默认超级细菌）
var _cur_alpha: float = 1.0                      # 面板入场淡入用的当前绘制透明度
var _panel_flags: Dictionary = {"selected": false, "pause": false, "result": false, "tutorial": false, "prep": false}
var _panel_anim_t: Dictionary = {"selected": 0.0, "pause": 0.0, "result": 0.0, "tutorial": 0.0, "prep": 0.0}
var _prev_selected_ref = null                    # 上一帧选中的塔引用（用于“选中已放塔”音效去抖）
var _press_id: String = ""                       # 正在播放按下动效的按钮 id
var _press_t: float = 0.0

# ── v6：实时战斗反馈状态 ────────────────────────────────
var _shake_id: String = ""                       # 正在抖动/红闪的控件 id（card_N / branch_N / upgrade）
var _shake_t: float = 0.0
var _toast_text: String = ""                     # 缺金差额漂浮提示文案
var _toast_t: float = 0.0
var _toast_pos: Vector2 = Vector2.ZERO           # 提示锚点（已钳制在屏幕内）
var _gold_pop_t: float = 0.0                     # 顶栏金币弹跳高亮剩余时间
var _hp_flash_t: float = 0.0                     # 顶栏器官掉血红闪剩余时间
var _gold_baseline: int = -1                     # 上一帧金币（-1 = 尚未同步，首帧不触发弹跳）
var _hp_baseline: int = -1                       # 上一帧器官血量（-1 = 尚未同步）
var _combo_alpha: float = 0.0                    # 连击胶囊当前透明度（淡入/快速淡出用）
var _combo_display: int = 0                      # 正在展示的连击数（淡出期间保留）

# ── v4：静音状态（main 每帧同步 audio.muted 到 muted）────────
var muted: bool = false

# ── v7：免疫手册 / 结算页标签 / 分轨音量 ─────────────────
var menu_prep_open: bool = false                 # v15：标题页「作战配置」备战弹窗是否打开
var codex_open: bool = false                     # 免疫手册弹窗是否打开
var codex_tab: String = "towers"                 # 当前标签：towers / enemies / mutations
var result_tab: String = "waves"                 # 结算页标签：waves（每波成绩） / damage（伤害构成）
var music_volume: float = Data.DEFAULT_MUSIC_VOLUME
var sfx_volume: float = Data.DEFAULT_SFX_VOLUME
var _pause_drag: String = ""                     # 正在拖动的音量条："music" / "sfx" / ""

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
	_flash_press("card_%d" % Data.TOWER_ORDER.find(type_key))
	_sfx("select")


func toggle_pause() -> void:
	if game == null:
		return
	if game.state != "ready" and game.state != "fighting":
		return
	game.paused = not game.paused
	if not game.paused:
		_pause_drag = ""
	_flash_press("pause")
	_sfx("click")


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
	_flash_press("speed")
	_sfx("click")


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


## v7：快捷键 I → Lv.1 塔升级第 2 条分支；Lv.2/Lv.3 或无第 2 分支发 error
func handle_key_upgrade_right() -> void:
	if game == null or selected_tower.is_empty():
		return
	var level: int = clampi(int(selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	if level <= 1:
		var key: String = _tower_key(selected_tower)
		var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
		var branches: Array = def.get("branches", [])
		if branches.size() >= 2 and str(branches[1].get("key", "")) != "":
			_handle_branch_click(1)
			return
	game.emit_sfx("error")


## v4：快捷键 S → 等价点击出售按钮
func handle_key_sell() -> void:
	if game == null:
		return
	_handle_sell_click()


## v6：快捷键 T / 点击「目标」胶囊 → 循环切换已选塔的索敌优先级（光环塔不支持）
func handle_key_target_mode() -> void:
	if game == null or selected_tower.is_empty():
		return
	if _selected_is_aura():
		return
	_flash_press("target_mode")
	if game.has_method("cycle_tower_target_mode"):
		game.cycle_tower_target_mode(selected_tower)
	else:
		# 旧 mock / 旧 game 兼容回退：直接改塔字典并播放选中音
		var cur: String = str(selected_tower.get("target_mode", "first"))
		selected_tower["target_mode"] = Data.next_target_priority(cur)
		_sfx("select")


## v6：缺金手感反馈 —— 对应按钮抖动 + 红边高光 + 差额漂浮提示。
## target_id: card_N / branch_N / upgrade；anchor_pos 为零向量时取对应按钮上方居中。
func notify_insufficient_gold(target_id: String, missing_gold: int, anchor_pos: Vector2 = Vector2.ZERO) -> void:
	var txt: String = "还差 %d 金" % maxi(1, missing_gold)
	var pos: Vector2 = anchor_pos
	if pos == Vector2.ZERO:
		pos = _gold_toast_anchor(target_id)
	# 钳制在屏幕可视区内（按提示胶囊半宽 + 边距）
	var half_w: float = (_text_w(txt, 12) + 24.0) * 0.5
	pos.x = clampf(pos.x, 8.0 + half_w, Data.VIEW_SIZE.x - 8.0 - half_w)
	pos.y = clampf(pos.y, 30.0, Data.VIEW_SIZE.y - 12.0)
	_shake_id = target_id
	_shake_t = SHAKE_DUR
	_toast_text = txt
	_toast_t = TOAST_DUR
	_toast_pos = pos


## 缺金提示默认锚点：对应按钮上方居中
func _gold_toast_anchor(target_id: String) -> Vector2:
	if target_id.begins_with("card_"):
		var ci: int = int(target_id.substr(5))
		if ci >= 0 and ci < Data.TOWER_ORDER.size():
			var cr: Rect2 = card_rect(ci)
			return Vector2(cr.position.x + cr.size.x * 0.5, cr.position.y - 6.0)
	if target_id == "upgrade":
		var ur: Rect2 = selected_upgrade_rect()
		return Vector2(ur.position.x + ur.size.x * 0.5, ur.position.y - 4.0)
	if target_id.begins_with("branch_"):
		var bi: int = int(target_id.substr(7))
		var br: Rect2 = selected_branch_rect(bi)
		return Vector2(br.position.x + br.size.x * 0.5, br.position.y - 4.0)
	if target_id == "target_mode":
		var tr: Rect2 = selected_target_rect()
		return Vector2(tr.position.x + tr.size.x * 0.5, tr.position.y - 4.0)
	return Vector2(Data.VIEW_SIZE.x * 0.5, Data.FIELD_TOP + 34.0)


func _clear_feedback_state() -> void:
	_shake_id = ""
	_shake_t = 0.0
	_toast_text = ""
	_toast_t = 0.0
	_toast_pos = Vector2.ZERO
	_gold_pop_t = 0.0
	_hp_flash_t = 0.0
	_gold_baseline = -1
	_hp_baseline = -1
	_combo_alpha = 0.0
	_combo_display = 0


func request_restart() -> void:
	if game == null:
		return
	game.restart()
	selected_tower = {}
	selected_build_type = "neutrophil"
	_boss_warn_t = 0.0
	_boss_warn_variant = ""
	menu_prep_open = false
	codex_open = false
	result_tab = "waves"
	_pause_drag = ""
	_clear_feedback_state()
	game.emit_sfx("click")


## main 把 game.event 转发到这里：boss_spawn 触发警告横幅（v14b 记录变体 key），restart 清掉残留状态，其余安全忽略。
func on_event(kind: String, data: Dictionary) -> void:
	if kind == "boss_spawn":
		_boss_warn_t = BOSS_WARN_DURATION
		_boss_warn_variant = str(data.get("variant", ""))
		# 兼容旧事件不带 variant：按当前波次推导（仅当 game 存在且波次 > 0）
		if _boss_warn_variant == "" and game != null:
			var cur_wave: int = int(_game_get("wave", 0))
			if cur_wave > 0:
				_boss_warn_variant = str(Data.boss_variant_for_wave(cur_wave).get("key", ""))
	elif kind == "restart":
		_boss_warn_t = 0.0
		_boss_warn_variant = ""
		menu_prep_open = false
		codex_open = false
		result_tab = "waves"
		_pause_drag = ""
		_clear_feedback_state()


## v15：备战弹窗点击处理（关闭 / 左右切图 / 圆点直达 / 难度 / 模式 / 进入战场 / 点面板外关闭）
func _handle_prep_click(pos: Vector2) -> void:
	if prep_close_rect().has_point(pos):
		_flash_press("prep_close")
		close_menu_prep()
		return
	if prep_prev_map_rect().has_point(pos):
		_prep_cycle_map(-1)
		return
	if prep_next_map_rect().has_point(pos):
		_prep_cycle_map(1)
		return
	for i in range(Data.MAPS.size()):
		if map_dot_rect(i).has_point(pos):
			_flash_press("map_dot_%d" % i)
			if i != _current_map_index():
				game.select_map(i)
				_sfx("select")
			return
	for i in range(Data.DIFFICULTIES.size()):
		if difficulty_rect(i).has_point(pos):
			_flash_press("diff_%d" % i)
			game.select_difficulty(i)
			_sfx("select")
			return
	for i in range(Data.MODES.size()):
		if mode_rect(i).has_point(pos):
			_flash_press("mode_%d" % i)
			game.select_mode(str(Data.MODES[i]["key"]))
			_sfx("select")
			return
	if prep_start_rect().has_point(pos):
		start_from_prep()
		return
	if not PREP_PANEL_RECT.has_point(pos):
		close_menu_prep()
		return
	# 面板内空白：只消费，不穿透


func handle_click(pos: Vector2) -> bool:
	if game == null:
		return false
	_ensure_tutorial_loaded()
	var state: String = game.state

	# 0. v7 免疫手册打开时优先处理，绝不穿透到底层按钮/战场
	if codex_open:
		_handle_codex_click(pos)
		return true

	# 0b. 新手引导：只有“跳过引导”按钮消费点击，面板其余区域照常透传
	if _tutorial_visible_for_state() and tutorial_skip_rect().has_point(pos):
		skip_tutorial()
		_flash_press("tutorial_skip")
		_sfx("click")
		return true

	# 1. 标题页：地图卡 / 难度 / 模式 / 开始按钮，其余点击也整页消费
	if state == "menu":
		if menu_prep_open:
			_handle_prep_click(pos)
			return true
		# 极简主屏：只响应 开始防御 / 演武场 / 免疫手册；点击空白只消费不误触
		if showcase_button_rect().has_point(pos):
			_flash_press("showcase_btn")
			_sfx("select")
			showcase_requested.emit()
			return true
		if codex_button_rect().has_point(pos):
			_flash_press("codex_btn")
			open_codex()
			return true
		if MENU_START_RECT.has_point(pos):
			_flash_press("start")
			open_menu_prep()
		return true

	# 2. 结算页：整页消费（再来一局 / 更换地图·难度 / 标签切换）
	if state == "won" or state == "lost":
		if RESULT_RESTART_RECT.has_point(pos):
			_flash_press("again")
			request_restart()
		elif RESULT_MENU_RECT.has_point(pos):
			_flash_press("to_menu")
			_back_to_menu()
		else:
			for i in range(2):
				if result_tab_rect(i).has_point(pos):
					result_tab = "waves" if i == 0 else "damage"
					_flash_press("result_tab_%d" % i)
					_sfx("select")
					break
		return true

	# 3. 暂停：暂停面板按钮 / 手册入口 / 分轨音量滑条，其余点击全部吞掉
	if game.paused:
		if PAUSE_RESUME_RECT.has_point(pos):
			_flash_press("resume")
			toggle_pause()
		elif PAUSE_RESTART_RECT.has_point(pos):
			_flash_press("pause_restart")
			request_restart()
		elif PAUSE_BACK_RECT.has_point(pos):
			_flash_press("pause_back")
			_back_to_menu()
		elif codex_button_rect().has_point(pos):
			_flash_press("codex_btn")
			open_codex()
		elif pause_music_slider_rect().has_point(pos):
			_pause_drag = "music"
			_apply_volume_from_x("music", pos.x, false)
		elif pause_sfx_slider_rect().has_point(pos):
			_pause_drag = "sfx"
			_apply_volume_from_x("sfx", pos.x, true)
		return true

	if state != "ready" and state != "fighting":
		return false

	# 4. 顶部栏：整条消费
	if pos.y <= Data.FIELD_TOP:
		if state == "ready" and call_wave_rect().has_point(pos):
			_flash_press("call_wave")
			if game.call_next_wave():
				_sfx("click")
		elif speed_rect().has_point(pos):
			_flash_press("speed")
			cycle_speed()
		elif pause_rect().has_point(pos):
			_flash_press("pause")
			toggle_pause()
		elif mute_rect().has_point(pos):
			_flash_press("mute")
			emit_signal("mute_requested")
			_sfx("click")
		return true

	# 5. 底部建造栏：整条消费
	if pos.y >= Data.FIELD_BOTTOM:
		for i in range(Data.TOWER_ORDER.size()):
			if card_rect(i).has_point(pos):
				var type_key: String = Data.TOWER_ORDER[i]
				select_build(type_key)
				var cost: int = int(Data.TOWERS.get(type_key, {}).get("cost", 0))
				if int(game.gold) < cost:
					notify_insufficient_gold("card_%d" % i, cost - int(game.gold), card_rect(i).get_center() - Vector2(0, 46))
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
	if codex_open:
		return true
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


## v10：倍速按钮放宽为 48×36，给「图标 + ×N」留出左右呼吸留白
func speed_rect() -> Rect2:
	return Rect2(1004.0, 10.0, 48.0, UI.ICON_BUTTON_SIZE)


func pause_rect() -> Rect2:
	return Rect2(1060.0, 10.0, UI.ICON_BUTTON_SIZE, UI.ICON_BUTTON_SIZE)


func mute_rect() -> Rect2:
	return Rect2(1104.0, 10.0, UI.ICON_BUTTON_SIZE, UI.ICON_BUTTON_SIZE)


## v10：倍速按钮内「图标 + ×N」整体宽度（测试用；须严格小于 speed_rect().size.x - 6）
func icon_button_extra_width(extra_label: String) -> float:
	return ICON_BTN_EXTRA_ICON + ICON_BTN_EXTRA_GAP + _text_w(extra_label, ICON_BTN_EXTRA_FONT)


func card_rect(index: int) -> Rect2:
	var count: int = Data.TOWER_ORDER.size()
	var total_w: float = float(count) * CARD_SIZE.x + float(maxi(0, count - 1)) * CARD_GAP
	var x0: float = (Data.VIEW_SIZE.x - total_w) * 0.5
	return Rect2(x0 + float(index) * (CARD_SIZE.x + CARD_GAP), CARD_Y, CARD_SIZE.x, CARD_SIZE.y)


# ── v15：备战配置弹窗公开几何 ─────────────────────────────

func prep_map_card_rect() -> Rect2:
	return PREP_MAP_CARD_RECT


func prep_close_rect() -> Rect2:
	return PREP_CLOSE_RECT


func prep_prev_map_rect() -> Rect2:
	return PREP_PREV_RECT


func prep_next_map_rect() -> Rect2:
	return PREP_NEXT_RECT


func prep_start_rect() -> Rect2:
	return PREP_START_RECT


## 4 个轮播圆点指示器（y 中心 348；当前选中拉长为 26px 胶囊，其余 10px 小圆点，间距 8）
func map_dot_rect(index: int) -> Rect2:
	var n: int = Data.MAPS.size()
	if index < 0 or index >= n:
		return Rect2()
	var cur: int = _current_map_index()
	var ws: Array = []
	var total_w: float = 0.0
	for i in range(n):
		var w: float = 26.0 if i == cur else 10.0
		ws.append(w)
		total_w += w
	total_w += 8.0 * float(maxi(0, n - 1))
	var x: float = Data.VIEW_SIZE.x * 0.5 - total_w * 0.5
	for i in range(n):
		var ww: float = float(ws[i])
		if i == index:
			return Rect2(x, PREP_DOT_CY - 5.0, ww, 10.0)
		x += ww + 8.0
	return Rect2()


## 旧 4 图墙接口兼容：仅在备战弹窗内对「当前选中的地图」返回中央大卡矩形，其余情况返回空矩形
func map_card_rect(index: int) -> Rect2:
	if game != null and str(game.state) == "menu" and menu_prep_open and index == _current_map_index():
		return PREP_MAP_CARD_RECT
	return Rect2()


## 备战弹窗难度按钮（82×30，间距 6，起点 x=348，y=384）
func difficulty_rect(index: int) -> Rect2:
	return Rect2(PREP_DIFF_X0 + float(index) * (PREP_DIFF_W + PREP_DIFF_GAP), PREP_DIFF_Y, PREP_DIFF_W, 30.0)


## 备战弹窗模式按钮（108×30，间距 8，起点 x=348，y=424）
func mode_rect(index: int) -> Rect2:
	return Rect2(PREP_MODE_X0 + float(index) * (PREP_MODE_W + PREP_MODE_GAP), PREP_MODE_Y, PREP_MODE_W, 30.0)


## 已选塔详情面板：Rect2(860, 66, 280, 208) = (VIEW.x - 292, FIELD_TOP + 10, 280, 208)
## v11：分支按钮删去第三行后高度收紧（216 → 208），保持不贴底、不溢出
func selected_panel_rect() -> Rect2:
	return Rect2(Data.VIEW_SIZE.x - 292.0, Data.FIELD_TOP + 10.0, 280.0, 208.0)


## 1 级塔的两个分支按钮（左右并排，各 124×48，间距 8；只展示分支名 + 价格两行）
func selected_branch_rect(index: int) -> Rect2:
	var p: Rect2 = selected_panel_rect()
	var i: int = clampi(index, 0, 1)
	return Rect2(p.position.x + 12.0 + float(i) * 132.0, p.position.y + 106.0, 124.0, 48.0)


## 2 级塔的升级按钮（160×44）
func selected_upgrade_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 108.0, 160.0, 44.0)


## 3 级塔的满级禁用标签（整行宽 256×44）
func selected_maxed_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 108.0, p.size.x - 24.0, 44.0)


## 出售按钮（右下方，98×30）
func selected_sell_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + p.size.x - 12.0 - 98.0, p.position.y + 166.0, 98.0, 30.0)


## v6/v11：索敌优先级切换胶囊（面板底行左侧，148×30；与出售按钮间距 10）
func selected_target_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 166.0, 148.0, 30.0)


## v6：实时连击胶囊（战场左上，严格位于路线加成胶囊下方；不消费点击）
func combo_badge_rect() -> Rect2:
	var route_end_y: float = _route_chip_rect().end.y
	return Rect2(14.0, maxf(102.0, route_end_y + 8.0), 176.0, 28.0)


## 顶栏 36×36 图标按钮的 Tooltip 文案（非图标按钮返回空）
func top_icon_tooltip_text(btn_id: String) -> String:
	if game == null:
		return ""
	match btn_id:
		"speed":
			return "倍速 ×%d [F]" % int(round(float(game.speed)))
		"pause":
			return "继续 [P]" if bool(game.paused) else "暂停 [P]"
		"mute":
			return "取消静音 [M]" if muted else "静音 [M]"
		_:
			return ""


## 顶栏图标 Tooltip 矩形（按钮正下方，右边缘钳制 <= 1144；无文案返回空矩形）
func top_icon_tooltip_rect(btn_id: String) -> Rect2:
	var txt: String = top_icon_tooltip_text(btn_id)
	if txt == "":
		return Rect2()
	var btn: Rect2 = Rect2()
	match btn_id:
		"speed":
			btn = speed_rect()
		"pause":
			btn = pause_rect()
		"mute":
			btn = mute_rect()
		_:
			return Rect2()
	var fs: int = 11
	var w: float = _text_w(txt, fs) + 22.0
	var h: float = 26.0
	var x: float = clampf(btn.position.x + btn.size.x * 0.5 - w * 0.5, 8.0, 1144.0 - w)
	var y: float = maxf(btn.end.y + 6.0, Data.TOP_BAR_HEIGHT + 2.0)
	return Rect2(x, y, w, h)


# ── v7：免疫手册公开 API 与几何 ─────────────────────────

func is_codex_open() -> bool:
	return codex_open


## 打开免疫手册；tab_key 非空且有效时同时切到该标签（播 panel_open）
func open_codex(tab_key: String = "") -> void:
	menu_prep_open = false
	if tab_key != "":
		for t in Data.CODEX_TABS:
			if str(t.get("key", "")) == tab_key:
				codex_tab = tab_key
				break
	codex_open = true
	_pause_drag = ""
	_sfx("panel_open")


func close_codex() -> void:
	if not codex_open:
		return
	codex_open = false
	_sfx("panel_close")


func toggle_codex() -> void:
	if codex_open:
		close_codex()
	else:
		open_codex()


# ── v15：备战配置弹窗（单图轮播 + 难度/模式两行 + 进入战场）────

func is_menu_prep_open() -> bool:
	return menu_prep_open


func open_menu_prep() -> void:
	if game == null or str(game.state) != "menu":
		return
	menu_prep_open = true
	_panel_anim_t["prep"] = 0.0
	_sfx("panel_open")


func close_menu_prep() -> void:
	if not menu_prep_open:
		return
	menu_prep_open = false
	_sfx("panel_close")


## 进入战场：关闭备战窗，清空选中/警告状态（与旧主屏「开始防御」开场流程一致）
func start_from_prep() -> void:
	if game == null:
		return
	menu_prep_open = false
	selected_tower = {}
	selected_build_type = "neutrophil"
	_boss_warn_t = 0.0
	_boss_warn_variant = ""
	codex_open = false
	result_tab = "waves"
	_pause_drag = ""
	_flash_press("prep_start")
	game.start_game()
	_sfx("click")


## 备战窗键盘：Esc 关闭；←/A 上一张图、→/D 下一张图；Enter/小键盘 Enter/空格 进入战场
func handle_prep_key(keycode: int) -> bool:
	if game == null or not menu_prep_open or str(game.state) != "menu":
		return false
	match keycode:
		KEY_ESCAPE:
			close_menu_prep()
			return true
		KEY_LEFT, KEY_A:
			_prep_cycle_map(-1)
			return true
		KEY_RIGHT, KEY_D:
			_prep_cycle_map(1)
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			start_from_prep()
			return true
	return false


## 循环切换当前地图（delta = -1 上一张 / +1 下一张），发 select 音效
func _prep_cycle_map(delta: int) -> void:
	if game == null:
		return
	var n: int = Data.MAPS.size()
	if n <= 0:
		return
	var nxt: int = posmod(_current_map_index() + delta, n)
	game.select_map(nxt)
	_flash_press("prep_prev" if delta < 0 else "prep_next")
	_sfx("select")


## v14c/v15：演武场入口按钮 —— 极简主屏「开始防御」下方左侧次按钮（备战弹窗打开或非 menu 返回空）
func showcase_button_rect() -> Rect2:
	if game != null and str(game.state) == "menu" and not menu_prep_open:
		return MENU_SHOWCASE_RECT
	return Rect2()


## 手册入口按钮：极简主屏「开始防御」下方右侧次按钮；暂停时仍在暂停面板顶部右上角；备战弹窗打开时隐藏
func codex_button_rect() -> Rect2:
	if game == null:
		return Rect2()
	if str(game.state) == "menu":
		if menu_prep_open:
			return Rect2()
		return MENU_CODEX_RECT
	if bool(game.paused):
		return Rect2(628, 134, 136, 28)
	return Rect2()


func codex_panel_rect() -> Rect2:
	return Rect2(136, 62, 880, 524)


func codex_tab_rect(index: int) -> Rect2:
	var p: Rect2 = codex_panel_rect()
	var i: int = clampi(index, 0, maxi(0, Data.CODEX_TABS.size() - 1))
	return Rect2(p.position.x + 24.0 + float(i) * 168.0, p.position.y + 50.0, 160.0, 32.0)


func codex_close_rect() -> Rect2:
	var p: Rect2 = codex_panel_rect()
	return Rect2(p.end.x - 42.0, p.position.y + 14.0, 28.0, 28.0)


## v7/v10：结算页标签（0 = 每波成绩，1 = 伤害构成）：位于中部子容器顶部栏，高 22、宽 84、间距 8
func result_tab_rect(index: int) -> Rect2:
	var mid: Rect2 = RESULT_MID_RECT
	var i: int = clampi(index, 0, 1)
	return Rect2(mid.position.x + 12.0 + float(i) * (RESULT_TAB_W + 8.0), RESULT_TAB_Y, RESULT_TAB_W, RESULT_TAB_H)


## v10：结算页内部层级几何（绘制与防重叠测试共用）
func result_score_card_rect() -> Rect2:
	return RESULT_SCORE_CARD_RECT


func result_rating_card_rect() -> Rect2:
	return RESULT_RATING_CARD_RECT


func result_stats_grid_rect() -> Rect2:
	return RESULT_STATS_GRID_RECT


func result_mid_container_rect() -> Rect2:
	return RESULT_MID_RECT


func result_wave_marker_y() -> float:
	return RESULT_WAVE_MARKER_Y


func result_wave_bars_rect() -> Rect2:
	return Rect2(RESULT_MID_RECT.position.x, RESULT_WAVE_TRACK_TOP, RESULT_MID_RECT.size.x, RESULT_WAVE_TRACK_H)


## v7：暂停页分轨音量滑条（可点击/拖动区域）
func pause_music_slider_rect() -> Rect2:
	return Rect2(490, 452, 190, 20)


func pause_sfx_slider_rect() -> Rect2:
	return Rect2(490, 482, 190, 20)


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


# ── v7：免疫手册与音量交互内部处理 ──────────────────────

func _codex_hover_at(pos: Vector2) -> String:
	if codex_close_rect().has_point(pos):
		return "codex_close"
	for i in range(Data.CODEX_TABS.size()):
		if codex_tab_rect(i).has_point(pos):
			return "codex_tab_%d" % i
	return ""


## 手册打开时的点击：切标签 / 关闭按钮 / 点面板外遮罩关闭；面板内消费点击
func _handle_codex_click(pos: Vector2) -> void:
	if codex_close_rect().has_point(pos):
		_flash_press("codex_close")
		close_codex()
		_sfx("click")
		return
	for i in range(Data.CODEX_TABS.size()):
		if codex_tab_rect(i).has_point(pos):
			var key: String = str(Data.CODEX_TABS[i].get("key", "towers"))
			codex_tab = key
			_flash_press("codex_tab_%d" % i)
			_sfx("select")
			return
	if not codex_panel_rect().has_point(pos):
		close_codex()
		return
	# 面板空白处：只消费


## 由滑条水平位置换算音量（两端 4px 吸附 0/1，中间保留 2 位小数）并发出对应信号
func _apply_volume_from_x(kind: String, x: float, preview_sfx: bool) -> void:
	var rect: Rect2 = pause_music_slider_rect() if kind == "music" else pause_sfx_slider_rect()
	var v: float = clampf((x - rect.position.x) / maxf(1.0, rect.size.x), 0.0, 1.0)
	if x <= rect.position.x + 4.0:
		v = 0.0
	elif x >= rect.end.x - 4.0:
		v = 1.0
	else:
		v = snappedf(v, 0.01)
	if kind == "music":
		music_volume = v
		music_volume_changed.emit(music_volume)
	else:
		sfx_volume = v
		sfx_volume_changed.emit(sfx_volume)
		if preview_sfx:
			_sfx("click")


## 按住音量滑条拖动调节（松开左键 / 离开暂停页自动结束拖动）
func _input(event: InputEvent) -> void:
	if _pause_drag == "":
		return
	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_pause_drag = ""
		return
	if event is InputEventMouseMotion:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_pause_drag = ""
			return
		if game == null or not bool(game.paused):
			_pause_drag = ""
			return
		var kind: String = _pause_drag
		_apply_volume_from_x(kind, float(event.position.x), false)


# ── 点击内部处理 ────────────────────────────────────────

func _handle_panel_click(pos: Vector2) -> void:
	if selected_tower.is_empty():
		return
	if not _selected_is_aura() and selected_target_rect().has_point(pos):
		handle_key_target_mode()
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
	_flash_press("branch_%d" % branch_index)
	var ok: bool = bool(game.upgrade_tower(selected_tower, branch_key))
	if ok:
		# 字典被原地修改，selected_tower 引用保持不变
		game.emit_sfx("click")
	else:
		# 金币不足 / 其他失败原因
		var bcost: int = _upgrade_cost_for(selected_tower, key, branch_key, 0)
		if bcost >= 0 and int(game.gold) < bcost:
			notify_insufficient_gold("branch_%d" % branch_index, bcost - int(game.gold))
		game.emit_sfx("error")


## 2 级塔：沿当前分支升到 Lv.3
func _handle_upgrade_click() -> void:
	if selected_tower.is_empty():
		return
	if int(selected_tower.get("level", 1)) != 2:
		return
	var branch_key: String = str(selected_tower.get("branch", ""))
	var key: String = _tower_key(selected_tower)
	_flash_press("upgrade")
	var ok: bool = bool(game.upgrade_tower(selected_tower, branch_key))
	if ok:
		game.emit_sfx("click")
	else:
		var ucost: int = _upgrade_cost_for(selected_tower, key, branch_key, 1)
		if ucost >= 0 and int(game.gold) < ucost:
			notify_insufficient_gold("upgrade", ucost - int(game.gold))
		game.emit_sfx("error")


func _handle_sell_click() -> void:
	if selected_tower.is_empty():
		return
	_flash_press("sell")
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
	_boss_warn_variant = ""
	menu_prep_open = false
	codex_open = false
	result_tab = "waves"
	_pause_drag = ""
	_clear_feedback_state()
	if game.has_method("back_to_menu"):
		game.back_to_menu()
	game.emit_sfx("click")


# ── 帧更新：状态自清理 + Boss 计时 + 悬停 + 重绘 ────────

func _process(delta: float) -> void:
	_time += delta
	if _press_t > 0.0:
		_press_t = maxf(0.0, _press_t - delta)
		if _press_t <= 0.0:
			_press_id = ""
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		if _shake_t <= 0.0:
			_shake_id = ""
	if _toast_t > 0.0:
		_toast_t = maxf(0.0, _toast_t - delta)
	if _gold_pop_t > 0.0:
		_gold_pop_t = maxf(0.0, _gold_pop_t - delta)
	if _hp_flash_t > 0.0:
		_hp_flash_t = maxf(0.0, _hp_flash_t - delta)
	if game == null:
		return
	_ensure_tutorial_loaded()
	_tick_tutorial()
	if _boss_warn_t > 0.0:
		_boss_warn_t = maxf(0.0, _boss_warn_t - delta)
	var state: String = game.state
	if state != "menu":
		menu_prep_open = false
	if state != "ready" and state != "fighting":
		selected_tower = {}
		_boss_warn_t = 0.0
		_boss_warn_variant = ""
	elif not selected_tower.is_empty():
		# 只认引用身份：被卖掉 / 重开后的旧引用要清掉
		var alive: bool = false
		for t in game.towers:
			if is_same(t, selected_tower):
				alive = true
				break
		if not alive:
			selected_tower = {}
	# 选中已放塔的音效（main 直接把塔赋给 selected_tower，这里按引用变化去抖触发）
	if not selected_tower.is_empty():
		if not is_same(selected_tower, _prev_selected_ref):
			if state == "ready" or state == "fighting":
				if not bool(_game_get("paused", false)):
					_sfx("select")
		_prev_selected_ref = selected_tower
	else:
		_prev_selected_ref = null
	if not bool(game.paused):
		_pause_drag = ""
	_update_panel_transitions(delta)
	_sync_hud_feedback(delta)
	_update_hover()
	if _ui_needs_redraw(delta, state):
		queue_redraw()


var _ui_dirty_sig: String = ""
var _ui_pulse_acc: float = 0.0

func _ui_needs_redraw(delta: float, state: String) -> bool:
	# 非战斗态（菜单/结算/暂停/手册/教程）或任何反馈动画进行中：每帧即时重绘
	if state != "fighting" and state != "ready":
		_ui_dirty_sig = ""
		return true
	if bool(game.paused) or codex_open or _tutorial_visible_for_state():
		_ui_dirty_sig = ""
		return true
	if _press_t > 0.0 or _shake_t > 0.0 or _toast_t > 0.0 or _gold_pop_t > 0.0 or _hp_flash_t > 0.0 or _boss_warn_t > 0.0 or _combo_alpha > 0.001:
		_ui_dirty_sig = ""
		return true
	if not selected_tower.is_empty():
		var st_t: float = float(_panel_anim_t.get("selected", UI.DUR_PANEL))
		if st_t < UI.DUR_PANEL:
			_ui_dirty_sig = ""
			return true
	var sel_id: int = int(selected_tower.get("id", -1)) if (selected_tower is Dictionary and not selected_tower.is_empty()) else -1
	var sel_lvl: int = int(selected_tower.get("level", 0)) if sel_id >= 0 else 0
	var sel_dmg: int = int(selected_tower.get("damage_dealt", 0.0)) if sel_id >= 0 else 0
	var rem: int = game.enemy_count_remaining() if game.has_method("enemy_count_remaining") else game.enemies.size()
	var sig: String = "%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%s|%.1f|%s" % [
		state, int(game.gold), int(game.health), int(game.wave), int(game.score), rem,
		selected_build_type, sel_id, sel_lvl, sel_dmg, _hover_id, float(game.speed), str(muted)
	]
	if sig != _ui_dirty_sig:
		_ui_dirty_sig = sig
		_ui_pulse_acc = 0.0
		return true
	# 画面状态未变时以 ~15Hz 驱动选中卡片微弱呼吸光，省去 75% 无用 HUD 重绘 CPU
	_ui_pulse_acc += delta
	if _ui_pulse_acc >= 0.066:
		_ui_pulse_acc = 0.0
		return true
	return false


## v6：监测金币/器官血量变化触发顶栏弹跳/红闪，并推进连击胶囊淡入淡出
func _sync_hud_feedback(delta: float) -> void:
	var g: int = int(game.gold)
	var h: int = int(game.health)
	if _gold_baseline < 0 or _hp_baseline < 0:
		# 首次同步 / 重开 / 返回标题后只记录基线，不触发闪动
		_gold_baseline = g
		_hp_baseline = h
	else:
		if g > _gold_baseline:
			_gold_pop_t = GOLD_POP_DUR
		if h < _hp_baseline:
			_hp_flash_t = HP_FLASH_DUR
		_gold_baseline = g
		_hp_baseline = h
	var state: String = str(game.state)
	var in_battle: bool = state == "ready" or state == "fighting"
	var combo_now: int = int(_game_get("combo", 0))
	if in_battle and not bool(game.paused) and combo_now >= 3:
		_combo_display = combo_now
		_combo_alpha = minf(1.0, _combo_alpha + delta / COMBO_FADE_IN)
	else:
		_combo_alpha = maxf(0.0, _combo_alpha - delta / COMBO_FADE_OUT)
		if _combo_alpha <= 0.0:
			_combo_display = 0


## 统一的音效出口（W4 新增 hover/select/panel_open/panel_close；game==null 安全）
func _sfx(sound_name: String) -> void:
	if game != null and game.has_method("emit_sfx"):
		game.emit_sfx(sound_name)


func _flash_press(btn_id: String) -> void:
	_press_id = btn_id
	_press_t = UI.DUR_FAST


## 按钮四态：pressed（刚点下短暂下沉）> disabled > hover > normal
func _btn_state(btn_id: String, hovered: bool, disabled: bool = false) -> String:
	if _press_t > 0.0 and _press_id == btn_id:
		return "pressed"
	if disabled:
		return "disabled"
	if hovered:
		return "hover"
	return "normal"


## 当前活跃面板：详情面板 / 暂停 / 结算 / 引导
func _panel_active_flags() -> Dictionary:
	var state: String = str(_game_get("state", ""))
	var paused: bool = bool(_game_get("paused", false))
	return {
		"selected": (state == "ready" or state == "fighting") and not paused and not selected_tower.is_empty(),
		"pause": paused,
		"result": state == "won" or state == "lost",
		"tutorial": _tutorial_visible_for_state(),
		"prep": menu_prep_open and state == "menu",
	}


## 面板出现/关闭只触发一次 panel_open/panel_close，并推进 160ms 淡入/上滑计时
func _update_panel_transitions(delta: float) -> void:
	var flags: Dictionary = _panel_active_flags()
	var any_closed: bool = false
	var any_opened: bool = false
	for key in ["selected", "pause", "result", "tutorial"]:
		var now_on: bool = bool(flags.get(key, false))
		var was_on: bool = bool(_panel_flags.get(key, false))
		if now_on:
			if not was_on:
				_panel_anim_t[key] = 0.0
				if key == "result":
					result_tab = "waves"
				any_opened = true
			else:
				_panel_anim_t[key] = minf(UI.DUR_PANEL, float(_panel_anim_t.get(key, 0.0)) + delta)
		else:
			if was_on:
				any_closed = true
			_panel_anim_t[key] = 0.0
		_panel_flags[key] = now_on
	if any_closed:
		_sfx("panel_close")
	if any_opened:
		_sfx("panel_open")
	# v15：备战弹窗入场滑入计时（开关音效由 open_menu_prep / close_menu_prep 自行发出，避免重复）
	if bool(flags.get("prep", false)):
		_panel_anim_t["prep"] = minf(UI.DUR_PANEL, float(_panel_anim_t.get("prep", 0.0)) + delta)
	else:
		_panel_anim_t["prep"] = 0.0


func _anim_elapsed(key: String) -> float:
	return clampf(float(_panel_anim_t.get(key, 0.0)), 0.0, UI.DUR_PANEL)


func _anim_alpha(key: String) -> float:
	return UI.appear_alpha(_anim_elapsed(key))


func _anim_slide(key: String) -> float:
	return UI.appear_slide(_anim_elapsed(key))


func hover_at(pos: Vector2) -> String:
	if game == null:
		return ""
	_ensure_tutorial_loaded()
	if codex_open:
		return _codex_hover_at(pos)
	var state: String = game.state
	if _tutorial_visible_for_state() and tutorial_skip_rect().has_point(pos):
		return "tutorial_skip"
	if state == "menu":
		if menu_prep_open:
			if prep_close_rect().has_point(pos):
				return "prep_close"
			if prep_prev_map_rect().has_point(pos):
				return "prep_prev"
			if prep_next_map_rect().has_point(pos):
				return "prep_next"
			for i in range(Data.MAPS.size()):
				if map_dot_rect(i).has_point(pos):
					return "map_dot_%d" % i
			for i in range(Data.DIFFICULTIES.size()):
				if difficulty_rect(i).has_point(pos):
					return "diff_%d" % i
			for i in range(Data.MODES.size()):
				if mode_rect(i).has_point(pos):
					return "mode_%d" % i
			if prep_start_rect().has_point(pos):
				return "prep_start"
			return ""
		if showcase_button_rect().has_point(pos):
			return "showcase_btn"
		if codex_button_rect().has_point(pos):
			return "codex_btn"
		return "start" if MENU_START_RECT.has_point(pos) else ""
	if state == "won" or state == "lost":
		if RESULT_RESTART_RECT.has_point(pos):
			return "again"
		if RESULT_MENU_RECT.has_point(pos):
			return "to_menu"
		for i in range(2):
			if result_tab_rect(i).has_point(pos):
				return "result_tab_%d" % i
		return ""
	if game.paused:
		if PAUSE_RESUME_RECT.has_point(pos):
			return "resume"
		if PAUSE_RESTART_RECT.has_point(pos):
			return "pause_restart"
		if PAUSE_BACK_RECT.has_point(pos):
			return "pause_back"
		if codex_button_rect().has_point(pos):
			return "codex_btn"
		if pause_music_slider_rect().has_point(pos):
			return "music_slider"
		if pause_sfx_slider_rect().has_point(pos):
			return "sfx_slider"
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
		if not _selected_is_aura() and selected_target_rect().has_point(pos):
			return "target_mode"
		if selected_sell_rect().has_point(pos):
			return "sell"
	return ""


func _update_hover() -> void:
	_mouse_pos = get_global_mouse_position()
	_apply_hover(hover_at(_mouse_pos))


## 统一更新悬停目标：目标变化时改鼠标指针，并在进入可交互目标时播放 hover 音效
func _apply_hover(new_id: String) -> void:
	var prev: String = _hover_id
	if new_id == prev:
		return
	_hover_id = new_id
	var want_point: bool = new_id != ""
	if want_point != _cursor_pointing:
		_cursor_pointing = want_point
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if want_point else Input.CURSOR_ARROW)
	if new_id != "":
		_sfx("hover")


# ── 主绘制入口 ──────────────────────────────────────────

func _draw() -> void:
	if game == null:
		return
	_cur_alpha = 1.0
	draw_set_transform(Vector2.ZERO)
	_ensure_tutorial_loaded()
	var state: String = game.state
	if state == "menu":
		_draw_menu()
	elif state == "won" or state == "lost":
		_draw_result(state)
	elif state == "ready" or state == "fighting":
		_draw_hud(state)
		_draw_build_bar()
		if _combo_alpha > 0.0 and _combo_display >= 3 and not game.paused:
			_draw_combo_badge()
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
		if not game.paused and (_hover_id == "speed" or _hover_id == "pause" or _hover_id == "mute"):
			_draw_top_tooltip()
		if _toast_t > 0.0 and not game.paused:
			_draw_gold_toast()
		if game.paused:
			_draw_pause_overlay()
	if _tutorial_visible_for_state():
		_draw_tutorial()
	if codex_open:
		_draw_codex()


# ── 基础绘制工具 ────────────────────────────────────────

func _a(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha * _cur_alpha)


var _sb_cache: Dictionary = {}
var _tw_ui_cache: Dictionary = {}
var _grad_pill_mesh: ArrayMesh = null

func _make_sb(bg: Color, border: Color, radius: int = 8, border_w: int = 1, shadow_col: Color = Color(0, 0, 0, 0), shadow_size: int = 0, shadow_off: Vector2 = Vector2.ZERO) -> StyleBoxFlat:
	var bg_c: Color = bg
	var bd_c: Color = border
	var sh_c: Color = shadow_col
	if _cur_alpha < 0.999:
		bg_c = Color(bg_c.r, bg_c.g, bg_c.b, bg_c.a * _cur_alpha)
		bd_c = Color(bd_c.r, bd_c.g, bd_c.b, bd_c.a * _cur_alpha)
		sh_c = Color(sh_c.r, sh_c.g, sh_c.b, sh_c.a * _cur_alpha)
	var key: String = "%d|%d|%d|%d|%d|%d|%.1f|%.1f" % [
		bg_c.to_rgba32(), bd_c.to_rgba32(), radius, border_w, sh_c.to_rgba32(), shadow_size, shadow_off.x, shadow_off.y
	]
	if _sb_cache.has(key):
		return _sb_cache[key]
	if _sb_cache.size() >= 256:
		_sb_cache.clear()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_c
	sb.border_color = bd_c
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.shadow_color = sh_c
	sb.shadow_size = shadow_size
	sb.shadow_offset = shadow_off
	sb.anti_aliasing = true
	_sb_cache[key] = sb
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
	var col: Color = Color(color.r, color.g, color.b, color.a * _cur_alpha)
	draw_string(_ui_font(), pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _text_bold(pos: Vector2, text: String, size: int, color: Color, ol: int = 1) -> void:
	var font: Font = _ui_font()
	var col: Color = Color(color.r, color.g, color.b, color.a * _cur_alpha)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, ol, col)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _text_w(text: String, size: int) -> float:
	var k: String = "%s|%d" % [text, size]
	if _tw_ui_cache.has(k):
		return float(_tw_ui_cache[k])
	if _tw_ui_cache.size() >= 512:
		_tw_ui_cache.clear()
	var w: float = _ui_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	_tw_ui_cache[k] = w
	return w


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


# ── v5：统一玻璃/发光/素材绘制封装（全部令牌取 UI = scripts/ui_theme.gd）──

func _glass_panel(rect: Rect2, opts: Dictionary = {}) -> void:
	var o: Dictionary = opts.duplicate()
	o["alpha"] = float(o.get("alpha", 1.0)) * _cur_alpha
	UI.draw_panel(self, rect, o)


## 统一玻璃按钮底；返回实际绘制矩形（已应用 hover 上浮 / pressed 下沉，文字按返回值定位）
func _glass_button(rect: Rect2, state: String, variant: String = "default", radius: int = UI.RADIUS.md, pulse: float = 0.0) -> Rect2:
	return UI.draw_button(self, rect, state, {"variant": variant, "radius": radius, "alpha": _cur_alpha, "pulse": pulse})


## 带自定义强调色的四态玻璃按钮（塔卡/分支按钮等需要按塔色/分支色发光时用）
func _draw_tinted_button(rect: Rect2, state: String, accent: Color, radius: int = 10) -> Rect2:
	var sc: Dictionary = UI.state_colors(state, "default")
	var lift: float = float(sc["lift"])
	var vr := Rect2(rect.position.x, rect.position.y + (lift if state != "disabled" else 0.0), rect.size.x, rect.size.y)
	var am: float = _cur_alpha
	if state == "disabled":
		draw_style_box(_make_sb(Color(0.11765, 0.14510, 0.23529, 0.62 * am), Color(0.49, 0.54, 0.65, 0.26 * am), radius, 1), vr)
		return vr
	if int(sc["glow_size"]) > 0:
		draw_style_box(_make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, UI.a(sc["glow"], am), int(sc["glow_size"]), Vector2(0, 2)), vr)
	var bg: Color = sc["bg"]
	if state == "normal":
		bg = bg.lerp(accent, 0.20)
	elif state == "hover" or state == "selected":
		bg = bg.lerp(accent, 0.30)
	else:
		bg = bg.lerp(accent, 0.16).darkened(0.18)
	var border: Color = sc["border"]
	if state == "normal":
		border = border.lerp(accent, 0.65)
	draw_style_box(_make_sb(Color(bg.r, bg.g, bg.b, 0.93 * am), Color(border.r, border.g, border.b, border.a * am), radius, int(sc["border_w"]), Color(0, 0, 0, 0.30 * am), int(sc["shadow_size"]), Vector2(0, 2)), vr)
	UI.draw_top_highlight(self, vr, radius, 0.7 * am)
	return vr


func _chip(rect: Rect2, accent: Color, selected: bool = false, hovered: bool = false, glow: bool = false, radius: int = -1) -> void:
	var r: int = radius if radius >= 0 else int(rect.size.y * 0.5)
	UI.draw_chip(self, rect, accent, {"selected": selected, "hovered": hovered, "glow": glow, "alpha": _cur_alpha, "radius": r})


## 统一小标签/badge 组件（敌人能力标签、变异标签、分支徽章、状态胶囊共用）
func _badge(pos: Vector2, text: String, accent: Color, font_size: int = 11, selected: bool = false, glow: bool = false, pad_x: float = 8.0, height: float = -1.0) -> Rect2:
	var h: float = height if height > 0.0 else float(font_size) + 7.0
	var w: float = _text_w(text, font_size) + pad_x * 2.0
	var rect := Rect2(pos.x, pos.y, w, h)
	_chip(rect, accent, selected, false, glow, int(h * 0.5))
	_text_center_mid(rect.position.x + w * 0.5, rect.position.y + h * 0.5, text, font_size, Color(accent.r, accent.g, accent.b, 1.0).lerp(Color(1, 1, 1, 1), 0.55), true)
	return rect


## 居中标签条：用于预告横幅的能力标签行等（超宽自动缩字，不溢出）
func _badge_line_center(cx: float, baseline_y: float, text: String, accent: Color, font_size: int = 9, max_w: float = 480.0) -> void:
	if text == "":
		return
	var fitted: Array = _fit_text(text, font_size, max_w - 22.0)
	var out_txt: String = str(fitted[0])
	var fs: int = int(fitted[1])
	var w: float = _text_w(out_txt, fs) + 20.0
	var h: float = float(fs) + 7.0
	var rect := Rect2(cx - w * 0.5, baseline_y - float(fs) - 1.0, w, h)
	_chip(rect, accent, false, false, false, int(h * 0.5))
	_text_center_mid(cx, rect.position.y + h * 0.5, out_txt, fs, Color(accent.r, accent.g, accent.b, 1.0).lerp(Color(1, 1, 1, 1), 0.55))


## 贴图 cover 绘制（保持比例裁切填满 rect；没有贴图时静默跳过，由调用方回退）
func _draw_tex_cover(tex: Texture2D, rect: Rect2, tint: Color = Color(1, 1, 1, 1)) -> void:
	if tex == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var ts: Vector2 = tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var src: Rect2
	if ts.x / ts.y > rect.size.x / rect.size.y:
		var sw: float = ts.y * (rect.size.x / rect.size.y)
		src = Rect2((ts.x - sw) * 0.5, 0.0, sw, ts.y)
	else:
		var sh: float = ts.x / (rect.size.x / rect.size.y)
		src = Rect2(0.0, (ts.y - sh) * 0.5, ts.x, sh)
	draw_texture_rect_region(tex, rect, src, Color(tint.r, tint.g, tint.b, tint.a * _cur_alpha))


## 方形头像：优先 assets/art/towers/*.png，缺图回退程序化 _draw_tower_icon
func _draw_tower_avatar(center: Vector2, radius: float, key: String, alpha: float = 1.0, frame_col: Color = Color(0, 0, 0, 0), branch_key: String = "", level: int = 1) -> void:
	var def: Dictionary = Data.TOWERS.get(key, Data.TOWERS["neutrophil"])
	var col: Color = frame_col if frame_col.a > 0.0 else def.color
	var acc: Color = def.get("accent", col)
	var r: float = maxf(radius, 4.0)
	# v9：Lv.2 / Lv.3 且已选分支时，优先使用 6 帧进化序列图的第 0 帧作为高清进化头像
	var evo_tex: Texture2D = null
	if level >= 2 and branch_key != "":
		evo_tex = UI.tower_evo_sheet_art(key, branch_key, level)
	if evo_tex != null:
		var evo_ring: Color = acc.lerp(Color(1.0, 0.86, 0.45), 0.42)
		# 分支进化形态：圆形玻璃托底 + 分支强调色/金色柔晕
		draw_circle(center, r * 1.44, _a(evo_ring, 0.11 * alpha))
		draw_circle(center, r * 1.23, _a(evo_ring, 0.18 * alpha))
		draw_circle(center, r * 1.05, Color(0.024, 0.040, 0.105, 0.92 * alpha * _cur_alpha))
		draw_circle(center + Vector2(-r * 0.20, -r * 0.28), r * 0.62, Color(0.50, 0.78, 1.0, 0.06 * alpha * _cur_alpha))
		var se: float = r * 2.04
		var erect := Rect2(center.x - se * 0.5, center.y - se * 0.5, se, se)
		UI.draw_sheet_frame(self, evo_tex, erect, 0, Color(1.10, 1.08, 1.10, alpha * _cur_alpha))
		# 进化圆框：强化描边（Lv.3 略粗）+ 顶部高光弧
		var ring_w: float = 2.0 if level >= 3 else 1.7
		draw_arc(center, r * 1.03, 0.0, TAU, 32, _a(evo_ring, 0.92 * alpha), ring_w, true)
		draw_arc(center, r * 1.03, PI * 1.08, PI * 1.72, 12, Color(1, 1, 1, 0.36 * alpha * _cur_alpha), 1.2, true)
		return
	var tex: Texture2D = UI.tower_art(key)
	if tex != null:
		# v8：透明 RGBA 3D 细胞头像 → 深蓝荧光圆形玻璃托底（塔色柔晕 + 细腻描边），不再用方形底框
		draw_circle(center, r * 1.36, _a(col, 0.09 * alpha))
		draw_circle(center, r * 1.19, _a(col, 0.15 * alpha))
		draw_circle(center, r * 1.05, Color(0.024, 0.040, 0.105, 0.92 * alpha * _cur_alpha))
		# 上半部玻璃反光
		draw_circle(center + Vector2(-r * 0.20, -r * 0.28), r * 0.62, Color(0.50, 0.78, 1.0, 0.06 * alpha * _cur_alpha))
		# 贴图按 radius * 2.15 居中绘制：精灵主体约占圆框 86%~92%，6 张塔视觉大小统一
		var s: float = r * 2.15
		var trect := Rect2(center.x - s * 0.5, center.y - s * 0.5, s, s)
		draw_texture_rect(tex, trect, false, Color(1.08, 1.08, 1.12, alpha * _cur_alpha))
		# 压在贴图前缘的细腻圆框描边，保持圆形轮廓清晰（主题色细环 + 顶部高光弧）
		draw_arc(center, r * 1.03, 0.0, TAU, 32, _a(col, 0.80 * alpha), 1.5, true)
		draw_arc(center, r * 1.03, PI * 1.08, PI * 1.72, 12, Color(1, 1, 1, 0.30 * alpha * _cur_alpha), 1.1, true)
	else:
		# 缺图 / 无缓存环境：回退程序化增强图标
		_draw_tower_icon(center, r * 0.94, key, alpha)
		draw_arc(center, r + 1.5, 0.0, TAU, 28, _a(acc, 0.42), 1.2, true)


## v8：病原体头像（免疫手册图鉴用）——深蓝玻璃圆底 + 主题色荧光外晕 + 3D 透明精灵；
## 缺图 / 无缓存环境平滑回退为原程序化彩色徽章。
func _draw_enemy_avatar(center: Vector2, radius: float, kind: String, tint_col: Color = Color(0, 0, 0, 0)) -> void:
	var def: Dictionary = Data.ENEMIES.get(kind, {})
	var col: Color = tint_col if tint_col.a > 0.0 else def.get("color", Data.PALETTE["accent"])
	var acc: Color = def.get("accent", col)
	var r: float = maxf(radius, 4.0)
	# 底层：柔和深色圆形玻璃托底 + 主题色荧光外晕环
	draw_circle(center, r * 1.36, _a(col, 0.09))
	draw_circle(center, r * 1.19, _a(col, 0.17))
	draw_circle(center, r * 1.05, Color(0.022, 0.038, 0.100, 0.92 * _cur_alpha))
	draw_circle(center + Vector2(-r * 0.20, -r * 0.28), r * 0.62, Color(0.50, 0.78, 1.0, 0.06 * _cur_alpha))
	var tex: Texture2D = UI.enemy_art(kind)
	if tex != null:
		var s: float = r * 2.15
		var trect := Rect2(center.x - s * 0.5, center.y - s * 0.5, s, s)
		draw_texture_rect(tex, trect, false, Color(1.07, 1.07, 1.11, _cur_alpha))
		# 圆框描边清晰，避免透明精灵边缘融入深底
		draw_arc(center, r * 1.03, 0.0, TAU, 32, _a(col, 0.82), 1.5, true)
		draw_arc(center, r * 1.03, PI * 1.08, PI * 1.72, 12, Color(1, 1, 1, 0.30 * _cur_alpha), 1.1, true)
	else:
		# 缺图回退：原程序化彩色徽章（圆底 + 外环 + 高光）
		draw_circle(center, r * 0.64, _a(col, 0.95))
		draw_arc(center, r * 0.64, 0.0, TAU, 24, _a(acc, 0.78), 1.4, true)
		draw_circle(center + Vector2(-r * 0.20, -r * 0.20), r * 0.16, Color(1, 1, 1, 0.45 * _cur_alpha))
		draw_arc(center, r * 1.03, 0.0, TAU, 32, _a(col, 0.55), 1.3, true)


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
	# v14b：首领波按波次取 4 档 Boss 变体（非 Boss 波为空字典）
	var boss_variant: Dictionary = Data.boss_variant_for_wave(next_n) if has_boss else {}
	var boss_variant_name: String = str(boss_variant.get("name", "超级细菌"))
	var warn_text: String = ""
	if is_final:
		if has_boss:
			warn_text = "最终波 · 首领「%s」来袭！" % boss_variant_name
		else:
			warn_text = "最终波 · 最后一战！"
	elif has_boss:
		warn_text = "首领波 · 「%s」来袭！" % boss_variant_name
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
		"boss_variant": boss_variant,
		"is_final": is_final,
		"warning_text": warn_text,
		"ability_line": _banner_ability_line(kinds),
	}


## 预告横幅矩形：宽度固定 520，高度随变异 / 最终波提示 / 能力行自适应
## v11：波次预告横幅 3 层精简版高度（标题 → 变异应对 → 敌人构成；删倒计时奖励与能力长句）
func _ready_banner_height(pv: Dictionary) -> float:
	var h: float = 8.0                 # 顶部留白
	h += 32.0                          # 标题（含首领/最终波徽标）
	if str(pv.get("warning_text", "")) != "":
		h += 28.0
	if str(pv.get("mutation_label", "")) != "":
		h += 28.0
		if str(pv.get("counter_text", "")) != "":
			h += 20.0
	h += 30.0                          # 下一波敌人构成（3D 图标 × 数量）
	h += 8.0                           # 底部留白
	return h


func ready_banner_rect() -> Rect2:
	var pv: Dictionary = _next_wave_preview()
	return Rect2(316, 74, 520, _ready_banner_height(pv))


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
	# v5：缺图回退时增强为“显微荧光”质感 —— 多层外发光 + 深色玻璃圆底 + 荧光核心 + 高光点
	draw_circle(center, r * 1.62, _a(col, 0.07 * alpha))
	draw_circle(center, r * 1.30, _a(col, 0.13 * alpha))
	draw_circle(center, r * 1.08, _a(acc, 0.10 * alpha))
	# 所有程序化头像共用的深色玻璃圆底（与两张 PNG 头像的暗底荧光细胞分量接近）
	draw_circle(center, r * 0.99, Color(0.030, 0.040, 0.115, 0.90 * alpha))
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
			# 浆细胞：深色玻璃圆底 + 紫色多层细胞膜 + Y 形抗体 + 颗粒
			draw_circle(center, r * 0.98, Color(0.038, 0.028, 0.125, 0.94 * alpha))
			draw_arc(center, r * 0.98, 0.0, TAU, 32, _a(col, 0.62 * alpha), maxf(1.2, r * 0.075), true)
			var bc: Vector2 = center + Vector2(0.0, r * 0.10)
			draw_circle(bc, r * 0.68, _a(col.darkened(0.40), alpha))
			draw_circle(bc + Vector2(-r * 0.06, -r * 0.06), r * 0.55, _a(col.darkened(0.10), alpha))
			draw_circle(bc + Vector2(-r * 0.14, -r * 0.16), r * 0.34, _a(col.lightened(0.30), 0.88 * alpha))
			draw_circle(bc + Vector2(-r * 0.21, -r * 0.23), r * 0.13, Color(1, 1, 1, 0.30 * alpha))
			draw_arc(bc, r * 0.68, -2.55, -0.55, 18, _a(acc, 0.62 * alpha), maxf(1.2, r * 0.085), true)
			# Y 形抗体：柔光底 + 亮芯 + 端点
			var fork: Vector2 = center + Vector2(0.0, r * 0.12)
			var p1: Vector2 = center + Vector2(-r * 0.56, -r * 0.50)
			var p2: Vector2 = center + Vector2(r * 0.56, -r * 0.50)
			var stem: Vector2 = center + Vector2(0.0, r * 0.62)
			var lw: float = maxf(2.2, r * 0.17)
			draw_line(fork, p1, _a(acc, 0.32 * alpha), lw * 1.9, true)
			draw_line(fork, p2, _a(acc, 0.32 * alpha), lw * 1.9, true)
			draw_line(fork, stem, _a(acc, 0.32 * alpha), lw * 1.9, true)
			draw_line(fork, p1, _a(Color(0.94, 0.88, 1.0), alpha), lw, true)
			draw_line(fork, p2, _a(Color(0.94, 0.88, 1.0), alpha), lw, true)
			draw_line(fork, stem, _a(Color(0.86, 0.76, 1.0), alpha), lw * 0.9, true)
			draw_circle(p1, r * 0.19, _a(acc, 0.95 * alpha))
			draw_circle(p2, r * 0.19, _a(acc, 0.95 * alpha))
			draw_circle(p1 + Vector2(-r * 0.05, -r * 0.05), r * 0.07, Color(1, 1, 1, 0.65 * alpha))
			draw_circle(p2 + Vector2(-r * 0.05, -r * 0.05), r * 0.07, Color(1, 1, 1, 0.65 * alpha))
			draw_circle(fork, r * 0.14, _a(Color(1.0, 0.92, 1.0), 0.95 * alpha))
			draw_circle(center + Vector2(-r * 0.46, r * 0.36), r * 0.095, _a(acc, 0.85 * alpha))
			draw_circle(center + Vector2(r * 0.48, r * 0.24), r * 0.085, _a(acc, 0.80 * alpha))
			draw_circle(center + Vector2(-r * 0.22, r * 0.50), r * 0.07, _a(acc, 0.72 * alpha))
		"sniper":
			# 杀伤 T 细胞：深色玻璃圆底 + 青绿双层膜 + 十字准星 / 穿刺光刃
			draw_circle(center, r * 0.98, Color(0.022, 0.065, 0.075, 0.94 * alpha))
			draw_arc(center, r * 0.98, 0.0, TAU, 32, _a(col, 0.64 * alpha), maxf(1.2, r * 0.075), true)
			draw_circle(center, r * 0.66, _a(col.darkened(0.44), alpha))
			draw_circle(center + Vector2(-r * 0.04, -r * 0.04), r * 0.53, _a(col.darkened(0.08), alpha))
			draw_circle(center + Vector2(-r * 0.12, -r * 0.13), r * 0.32, _a(col.lightened(0.28), 0.85 * alpha))
			draw_arc(center, r * 0.66, PI * 0.15, PI * 0.95, 14, _a(acc, 0.60 * alpha), maxf(1.1, r * 0.08), true)
			draw_line(center + Vector2(-r * 0.92, 0.0), center + Vector2(r * 0.92, 0.0), _a(acc, 0.45 * alpha), maxf(1.2, r * 0.065), true)
			draw_line(center + Vector2(0.0, -r * 0.94), center + Vector2(0.0, r * 0.94), _a(acc, 0.95 * alpha), maxf(2.2, r * 0.16), true)
			draw_line(center + Vector2(0.0, -r * 0.94), center + Vector2(0.0, r * 0.94), _a(Color(0.86, 1.0, 0.90), 0.88 * alpha), maxf(1.0, r * 0.06), true)
			var blade := PackedVector2Array([
				center + Vector2(0.0, -r * 0.86),
				center + Vector2(r * 0.27, 0.0),
				center + Vector2(0.0, r * 0.86),
				center + Vector2(-r * 0.27, 0.0),
			])
			draw_colored_polygon(blade, _a(Color(0.88, 1.0, 0.92), 0.88 * alpha))
			draw_polyline(PackedVector2Array([blade[0], blade[1], blade[2], blade[3], blade[0]]), _a(acc, 0.95 * alpha), maxf(1.2, r * 0.07), true)
			draw_circle(center, r * 0.20, _a(col, 0.95 * alpha))
			draw_circle(center + Vector2(-r * 0.05, -r * 0.05), r * 0.08, Color(1, 1, 1, 0.75 * alpha))
			draw_line(center + Vector2(-r * 0.62, -r * 0.42), center + Vector2(-r * 0.42, -r * 0.22), _a(acc, 0.80 * alpha), maxf(1.2, r * 0.09), true)
			draw_line(center + Vector2(r * 0.62, r * 0.42), center + Vector2(r * 0.42, r * 0.22), _a(acc, 0.80 * alpha), maxf(1.2, r * 0.09), true)
		"cone":
			# NK 细胞：深色玻璃圆底 + 粉红扇形喷吐粒子雾 + 颗粒细胞体
			draw_circle(center, r * 0.98, Color(0.095, 0.030, 0.075, 0.94 * alpha))
			draw_arc(center, r * 0.98, 0.0, TAU, 32, _a(col, 0.62 * alpha), maxf(1.2, r * 0.075), true)
			var apex: Vector2 = center + Vector2(0.0, r * 0.42)
			var fan_outer := PackedVector2Array([apex])
			var fan_inner := PackedVector2Array([apex])
			for i in range(13):
				var a_off: float = (float(i) / 12.0 - 0.5) * PI * 0.86
				var ang: float = -PI * 0.5 + a_off
				fan_outer.append(center + Vector2(cos(ang), sin(ang)) * r * (0.94 - 0.10 * absf(a_off)))
				if i % 2 == 0:
					fan_inner.append(center + Vector2(cos(ang), sin(ang)) * r * 0.72)
			draw_colored_polygon(fan_outer, _a(col, 0.42 * alpha))
			if fan_inner.size() >= 3:
				draw_colored_polygon(fan_inner, _a(acc, 0.48 * alpha))
			var nb: Vector2 = center + Vector2(0.0, r * 0.34)
			draw_circle(nb, r * 0.52, _a(col.darkened(0.40), alpha))
			draw_circle(nb + Vector2(-r * 0.05, -r * 0.06), r * 0.40, _a(col, alpha))
			draw_circle(nb + Vector2(-r * 0.12, -r * 0.14), r * 0.22, _a(acc, 0.84 * alpha))
			draw_arc(nb, r * 0.52, -2.5, -0.6, 14, _a(Color(1.0, 0.84, 0.93), 0.65 * alpha), maxf(1.1, r * 0.08), true)
			for i in range(5):
				var pa: float = -PI * 0.5 + (float(i) - 2.0) * 0.32
				var pd: float = r * (0.46 + 0.10 * float(i % 3))
				draw_circle(center + Vector2(cos(pa), sin(pa)) * pd + Vector2(0.0, r * 0.12), r * (0.10 - 0.012 * float(i % 2)), _a(Color(1.0, 0.88, 0.96), 0.92 * alpha))
			draw_circle(center + Vector2(0.0, -r * 0.50), r * 0.09, _a(acc, 0.85 * alpha))
		"aura":
			# 树突细胞：深色玻璃圆底 + 金色树突触角分叉 + 发光核心
			draw_circle(center, r * 0.98, Color(0.090, 0.066, 0.022, 0.94 * alpha))
			draw_arc(center, r * 0.98, 0.0, TAU, 32, _a(col, 0.64 * alpha), maxf(1.2, r * 0.075), true)
			for i in range(8):
				var ang4: float = float(i) * TAU / 8.0 + _time * 0.22
				var dir: Vector2 = Vector2(cos(ang4), sin(ang4))
				var tip: Vector2 = center + dir * r * 0.86
				draw_line(center, tip, _a(acc, 0.30 * alpha), maxf(2.2, r * 0.20), true)
				draw_line(center, tip, _a(col.lightened(0.24), alpha), maxf(1.2, r * 0.085), true)
				draw_circle(tip, r * 0.17, _a(col, alpha))
				draw_circle(tip + Vector2(-r * 0.05, -r * 0.05), r * 0.07, Color(1, 1, 1, 0.65 * alpha))
				var side: Vector2 = Vector2(-dir.y, dir.x)
				var fork_p: Vector2 = center + dir * r * 0.56
				draw_line(fork_p, fork_p + (dir * 0.72 + side * 0.55).normalized() * r * 0.30, _a(col, 0.78 * alpha), maxf(1.0, r * 0.06), true)
				draw_line(fork_p, fork_p + (dir * 0.72 - side * 0.55).normalized() * r * 0.30, _a(col, 0.78 * alpha), maxf(1.0, r * 0.06), true)
			draw_circle(center, r * 0.44, _a(col.darkened(0.34), alpha))
			draw_circle(center, r * 0.33, _a(col, alpha))
			draw_circle(center, r * 0.20, _a(acc, 0.95 * alpha))
			draw_circle(center + Vector2(-r * 0.09, -r * 0.10), r * 0.10, Color(1, 1, 1, 0.55 * alpha))
		_:
			draw_circle(center, r * 0.76, _a(col, alpha))
	# 统一顶部高光 + 外圈荧光描边，让程序化图标与素材头像质感一致
	draw_arc(center, r * 0.98, -PI * 0.95, -PI * 0.25, 14, _a(acc, 0.60 * alpha), maxf(1.0, r * 0.075), true)
	draw_circle(center + Vector2(-r * 0.30, -r * 0.34), maxf(0.8, r * 0.12), Color(1, 1, 1, 0.34 * alpha))

# ── 顶部 HUD（v5：玻璃条 + 荧光数据 + 36×36 图标按钮）──────────

func _draw_hud(state: String) -> void:
	var c: Dictionary = UI.C
	var pal: Dictionary = Data.PALETTE
	# 玻璃顶栏：深蓝半透明底 + 顶部高光 + 青色描边 + 下缘柔光
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.TOP_BAR_HEIGHT), Color(c.glass_deep.r, c.glass_deep.g, c.glass_deep.b, 0.93))
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, 20), Color(1, 1, 1, 0.035))
	draw_rect(Rect2(0, Data.TOP_BAR_HEIGHT - 1.0, Data.VIEW_SIZE.x, 1.0), UI.a(c.cyan, 0.42))
	draw_rect(Rect2(0, Data.TOP_BAR_HEIGHT, Data.VIEW_SIZE.x, 5.0), UI.a(c.cyan, 0.05))
	draw_line(Vector2(0, Data.TOP_BAR_HEIGHT + 5.0), Vector2(Data.VIEW_SIZE.x, Data.TOP_BAR_HEIGHT + 5.0), UI.a(c.bg_purple, 0.35), 1.0)

	# 标题 + 副标题（荧光徽标）
	_text_bold(Vector2(14, 27), "细胞阵地", 20, c.text, 1)
	_text_spaced_left(15, 44, "CELL DEFENSE", 9, UI.a(c.cyan, 0.78), 1.6)
	draw_line(Vector2(124, 14), Vector2(124, 42), UI.a(c.border, 0.55), 1.0)

	# 金币（v6：上涨时弹跳提亮 + 琥珀外光）
	_draw_coin(Vector2(138, 28), 8.0)
	_draw_hud_gold()
	draw_line(Vector2(226, 14), Vector2(226, 42), UI.a(c.border_soft, 1.0), 1.0)

	# 器官血量（薄荷绿→金→红 + 玻璃进度条；v6：掉血红闪）
	_draw_hud_health()
	draw_line(Vector2(374, 14), Vector2(374, 42), UI.a(c.border_soft, 1.0), 1.0)

	# 波次（普通：X/20；无尽：X · 无尽）
	var wv: int = int(game.wave)
	var endless: bool = _current_mode() == "endless"
	if endless:
		_text_bold(Vector2(388, 26), "波次 %d · 无尽" % wv, 15, c.cyan, 1)
	else:
		_text_bold(Vector2(388, 26), "波次 %d/%d" % [wv, Data.TOTAL_WAVES], 15, c.cyan, 1)
	if state == "fighting":
		var remain: int = 0
		if game.has_method("enemy_count_remaining"):
			remain = int(game.enemy_count_remaining())
		_text(Vector2(388, 45), "剩余 %d" % remain, 11, c.text_sub)
	else:
		_text(Vector2(388, 45), "准备中…", 11, c.text_sub)
	draw_line(Vector2(502, 14), Vector2(502, 42), UI.a(c.border_soft, 1.0), 1.0)

	# 得分
	_text(Vector2(514, 30), "得分", 11, c.text_sub)
	var score_txt: String = _fmt_num(int(game.score))
	var score_size: int = 16
	if _text_w(score_txt, score_size) > 72.0:
		score_size = 14
	if _text_w(score_txt, score_size) > 72.0:
		score_size = 12
	_text_bold(Vector2(543, 30), score_txt, score_size, c.gold, 1)
	draw_line(Vector2(624, 14), Vector2(624, 42), UI.a(c.border_soft, 1.0), 1.0)

	# 当前地图 + 难度胶囊
	_draw_map_badge(pal)

	# 右侧按钮区：召唤/战斗胶囊 + 36×36 图标按钮
	if state == "ready":
		_draw_call_button()
	else:
		_draw_fighting_capsule()
	var speed_lv: int = 1
	if game.speed >= 2.5:
		speed_lv = 3
	elif game.speed >= 1.5:
		speed_lv = 2
	_draw_icon_button_v5(speed_rect(), "speed", "speed", speed_lv > 1, c.gold, "×%d" % speed_lv)
	_draw_icon_button_v5(pause_rect(), "pause", "play" if bool(game.paused) else "pause", bool(game.paused), c.cyan, "")
	_draw_icon_button_v5(mute_rect(), "mute", "mute" if muted else "sound", muted, c.red, "")
	_draw_status_strip()


## 36×36 顶栏图标按钮：玻璃底四态 + active 高亮 + 矢量图标（倍速可叠加 ×N 角标）
func _draw_icon_button_v5(rect: Rect2, btn_id: String, icon_name: String, active: bool, accent: Color, extra_label: String = "") -> void:
	var hovered: bool = _hover_id == btn_id
	var state: String = _btn_state(btn_id, hovered)
	UI.draw_icon_button(self, rect, state, active, {"accent": accent, "radius": 10, "alpha": _cur_alpha})
	var eff_state: String = "hover" if (active and state == "normal") else state
	var lift: float = float(UI.state_colors(eff_state, "default")["lift"])
	var rr := Rect2(rect.position.x, rect.position.y + lift, rect.size.x, rect.size.y)
	var icol: Color = Color(accent.r, accent.g, accent.b, 1.0) if active else (UI.C.text if not hovered else Color(1, 1, 1, 1))
	if state == "pressed":
		icol = UI.C.text
	var cy: float = rr.position.y + rr.size.y * 0.5
	if extra_label != "":
		# v10：图标 + ×N 作为整体在按钮内水平居中（48px 宽时左右各有 ≈8px 留白）
		var total_w: float = icon_button_extra_width(extra_label)
		var x0: float = rr.position.x + (rr.size.x - total_w) * 0.5
		UI.draw_icon(self, icon_name, Vector2(x0 + ICON_BTN_EXTRA_ICON * 0.5, cy), ICON_BTN_EXTRA_ICON, Color(icol.r, icol.g, icol.b, icol.a * _cur_alpha))
		_text_left_mid(x0 + ICON_BTN_EXTRA_ICON + ICON_BTN_EXTRA_GAP, cy, extra_label, ICON_BTN_EXTRA_FONT, icol, true)
	else:
		UI.draw_icon(self, icon_name, Vector2(rr.position.x + rr.size.x * 0.5, cy), 17.0, Color(icol.r, icol.g, icol.b, icol.a * _cur_alpha))


## v11：路线加成胶囊仅在金币加成 > 0 时显示（无加成完全隐藏，不占位不误触）
func route_chip_visible() -> bool:
	if game == null:
		return false
	var rv: Dictionary = _route_values()
	return float(rv.get("bonus", 0.0)) > 0.00001


## 顶栏下方左侧路线加成胶囊的矩形（隐藏时返回空矩形；连击胶囊仍固定在 max(102, ...)）
func _route_chip_rect() -> Rect2:
	if not route_chip_visible():
		return Rect2()
	var txt: String = route_bonus_text()
	var fs: int = 11
	var tw: float = _text_w(txt, fs)
	return Rect2(10, 58, tw + 20.0, 19.0)


## 顶栏下方左侧的路线加成 chip（纯展示，不拦截战场点击；无加成时完全隐藏）
func _draw_status_strip() -> void:
	if game == null:
		return
	if not route_chip_visible():
		return
	var c: Dictionary = UI.C
	var txt: String = route_bonus_text()
	var fs: int = 11
	var pill: Rect2 = _route_chip_rect()
	_chip(pill, c.cyan, false, false, true, 9)
	draw_circle(Vector2(pill.position.x + 10.0, pill.position.y + 9.5), 2.4, c.mint)
	_text_left_mid(pill.position.x + 16.0, pill.position.y + 9.5, txt, fs, Color(0.88, 0.97, 1.0, 0.96))


## v6：顶栏金币弹跳高亮（上涨时轻微提亮 + 琥珀外光）
func _draw_hud_gold() -> void:
	var c: Dictionary = UI.C
	var gold_txt: String = "金币 %d" % int(game.gold)
	var gold_col: Color = c.gold
	if _gold_pop_t > 0.0:
		var gp: float = clampf(_gold_pop_t / GOLD_POP_DUR, 0.0, 1.0)
		gold_col = c.gold.lerp(Color(1.0, 0.97, 0.80), 0.55 * gp)
		UI.draw_text_glow(self, Vector2(154, 34), gold_txt, 16, Color(gold_col.r, gold_col.g, gold_col.b, _cur_alpha), Color(1.0, 0.80, 0.32, 0.78 * gp * _cur_alpha), 5)
	_text_bold(Vector2(154, 34), gold_txt, 16, gold_col, 1)


## v6：器官掉血红闪（短暂红色脉动：心形/文字/血条一起染红 + 顶栏红边）
func _draw_hud_health() -> void:
	var c: Dictionary = UI.C
	var hp: int = int(game.health)
	var max_hp: int = Data.MAX_HEALTH
	var ratio: float = clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var hcol: Color = UI.health_color(ratio)
	var low_pulse: float = 0.0
	if ratio <= 0.25:
		low_pulse = 0.5 + 0.5 * sin(_time * 6.0)
	var flash: float = 0.0
	if _hp_flash_t > 0.0:
		var hpk: float = clampf(_hp_flash_t / HP_FLASH_DUR, 0.0, 1.0)
		flash = hpk * (0.55 + 0.45 * sin(_time * 30.0))
	var flash_col: Color = Color(1.0, 0.24, 0.30)
	if flash > 0.001:
		var area := Rect2(236.0, 8.0, 132.0, 42.0)
		draw_style_box(_make_sb(Color(flash_col.r, flash_col.g, flash_col.b, 0.16 * flash), Color(flash_col.r, flash_col.g, flash_col.b, 0.85 * flash), 8, 1, Color(0, 0, 0, 0), 0), area)
	_draw_heart(Vector2(250, 26), 8.5 + low_pulse * 1.2 + flash * 1.5, hcol.lerp(flash_col, flash * 0.85))
	_text(Vector2(266, 25), "器官 %d/%d" % [hp, max_hp], 13, c.text.lerp(Color(1.0, 0.62, 0.62), flash * 0.9))
	var hp_bar := Rect2(266, 32, 96, 9)
	UI.draw_bar(self, hp_bar, ratio, hcol.lerp(Color(1.0, 0.30, 0.35), flash * 0.85), {"radius": 5, "alpha": _cur_alpha})


## v6：顶栏 36×36 图标按钮悬停 Tooltip（按钮正下方，右边缘钳制 <= 1144）
func _draw_top_tooltip() -> void:
	var txt: String = top_icon_tooltip_text(_hover_id)
	if txt == "":
		return
	var rect: Rect2 = top_icon_tooltip_rect(_hover_id)
	var accent: Color = UI.C.cyan
	var btn: Rect2 = speed_rect()
	match _hover_id:
		"speed":
			accent = UI.C.gold
			btn = speed_rect()
		"pause":
			accent = UI.C.cyan
			btn = pause_rect()
		"mute":
			accent = UI.C.red
			btn = mute_rect()
	draw_style_box(_make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0, _a(accent, 0.25), 8, Vector2(0, 1)), rect)
	draw_style_box(_make_sb(Color(0.030, 0.052, 0.100, 0.97 * _cur_alpha), _a(accent, 0.82), 8, 1, Color(0, 0, 0, 0.35 * _cur_alpha), 5, Vector2(0, 2)), rect)
	# 指向按钮的小三角
	var ax: float = clampf(btn.position.x + btn.size.x * 0.5, rect.position.x + 10.0, rect.end.x - 10.0)
	draw_colored_polygon(PackedVector2Array([
		Vector2(ax - 5.0, rect.position.y + 1.0),
		Vector2(ax + 5.0, rect.position.y + 1.0),
		Vector2(ax, rect.position.y - 4.5),
	]), Color(0.030, 0.052, 0.100, 0.97 * _cur_alpha))
	_text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, txt, 11, Color(0.95, 0.98, 1.0, 0.98), true)


## v6：缺金差额漂浮提示（短暂上浮 + 淡出，不消费点击）
func _draw_gold_toast() -> void:
	if _toast_text == "":
		return
	var age: float = TOAST_DUR - _toast_t
	var fade_in: float = clampf(age / 0.08, 0.0, 1.0)
	var fade_out: float = clampf(_toast_t / 0.35, 0.0, 1.0)
	var fade: float = fade_in * fade_out
	var rise: float = 14.0 * clampf(age / TOAST_DUR, 0.0, 1.0)
	var fs: int = 12
	var w: float = _text_w(_toast_text, fs) + 24.0
	var h: float = 24.0
	var top: float = _toast_pos.y - h - 4.0 - rise
	var rect := Rect2(_toast_pos.x - w * 0.5, top, w, h)
	var red: Color = Color(1.0, 0.36, 0.40)
	draw_style_box(_make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 12, 0, Color(red.r, red.g, red.b, 0.30 * fade), 8, Vector2(0, 1)), rect)
	draw_style_box(_make_sb(Color(0.13, 0.035, 0.055, 0.94 * fade), Color(red.r, red.g, red.b, 0.90 * fade), 12, 1, Color(0, 0, 0, 0.30 * fade), 4, Vector2(0, 2)), rect)
	_text_center_mid(rect.position.x + w * 0.5, rect.position.y + h * 0.5, _toast_text, fs, Color(1.0, 0.88, 0.78, fade), true)


## v6：实时连击胶囊显隐条件（供绘制与测试共用）
func combo_badge_visible() -> bool:
	if game == null:
		return false
	var state: String = str(game.state)
	if state != "ready" and state != "fighting":
		return false
	if bool(game.paused):
		return false
	return _combo_alpha > 0.01 and _combo_display >= 3


## v6：连击胶囊文案（如 “5 连击 · 得分 ×1.1”）
func combo_badge_text() -> String:
	var c: int = _combo_display
	if c < 3:
		return ""
	var txt: String = "%d 连击" % c
	var label: String = Data.combo_tier_label(c)
	if label != "":
		txt += " · 得分 " + label
	return txt


## 圆角矩形轮廓点（顺时针，用于渐变描边）
func _rounded_rect_points(rect: Rect2, radius: float, segments: int = 6) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var r: float = minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
	var centers: Array = [
		Vector2(rect.end.x - r, rect.position.y + r),
		Vector2(rect.end.x - r, rect.end.y - r),
		Vector2(rect.position.x + r, rect.end.y - r),
		Vector2(rect.position.x + r, rect.position.y + r),
	]
	var starts: Array = [-PI * 0.5, 0.0, PI * 0.5, PI]
	for ci in range(4):
		var center: Vector2 = centers[ci]
		var a0: float = float(starts[ci])
		for i in range(segments + 1):
			var ang: float = a0 + (PI * 0.5) * float(i) / float(segments)
			pts.append(center + Vector2(cos(ang), sin(ang)) * r)
	return pts


## 圆角胶囊渐变描边（上琥珀金 → 下青；v12d：合并为 1 个 ArrayMesh，56 DC → 1 DC）
func _draw_gradient_pill_border(rect: Rect2, radius: float, col_top: Color, col_bot: Color, width: float, alpha: float) -> void:
	var outer: PackedVector2Array = _rounded_rect_points(rect, radius, 6)
	var inner: PackedVector2Array = _rounded_rect_points(rect.grow(-width), maxf(0.0, radius - width), 6)
	var n: int = outer.size()
	if inner.size() != n or n < 4:
		return
	var cy: float = rect.position.y + rect.size.y * 0.5
	var half_h: float = maxf(1.0, rect.size.y * 0.5)
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.resize(n * 2)
	cols.resize(n * 2)
	idx.resize(n * 6)
	for i in range(n):
		var p: Vector2 = outer[i]
		var k: float = clampf((p.y - cy) / half_h * 0.5 + 0.5, 0.0, 1.0)
		var cc: Color = col_top.lerp(col_bot, k)
		var col := Color(cc.r, cc.g, cc.b, cc.a * alpha)
		verts[i * 2] = p
		verts[i * 2 + 1] = inner[i]
		cols[i * 2] = col
		cols[i * 2 + 1] = col
		var j: int = (i + 1) % n
		var o0: int = i * 2
		var i0: int = o0 + 1
		var o1: int = j * 2
		var i1: int = o1 + 1
		var ii: int = i * 6
		idx[ii] = o0
		idx[ii + 1] = o1
		idx[ii + 2] = i1
		idx[ii + 3] = o0
		idx[ii + 4] = i1
		idx[ii + 5] = i0
	if _grad_pill_mesh == null:
		_grad_pill_mesh = ArrayMesh.new()
	else:
		_grad_pill_mesh.clear_surfaces()
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	_grad_pill_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	draw_mesh(_grad_pill_mesh, null)


## v6：实时连击胶囊（琥珀金/青渐变边框 + 连击数 + 阶梯倍率）
func _draw_combo_badge() -> void:
	var rect: Rect2 = combo_badge_rect()
	var a: float = _combo_alpha * _cur_alpha
	if a <= 0.001:
		return
	var gold_col: Color = Color(1.0, 0.78, 0.34, 1.0)
	var cyan_col: Color = Color(0.31, 0.89, 0.92, 1.0)
	var pulse: float = 0.5 + 0.5 * sin(_time * 5.0)
	# 外发光 + 深色玻璃底
	draw_style_box(_make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 14, 0, Color(gold_col.r, gold_col.g, gold_col.b, (0.18 + 0.12 * pulse) * a), 12, Vector2(0, 1)), rect)
	draw_style_box(_make_sb(Color(0.062, 0.055, 0.115, 0.92 * a), Color(0, 0, 0, 0), 14, 0, Color(0, 0, 0, 0.30 * a), 4, Vector2(0, 2)), rect)
	_draw_gradient_pill_border(rect, 14.0, gold_col, cyan_col, 1.8, 0.95 * a)
	# 左侧火苗小圆点（连击越高越亮）
	var dot_c: Vector2 = Vector2(rect.position.x + 16.0, rect.position.y + rect.size.y * 0.5)
	draw_circle(dot_c, 5.6, Color(gold_col.r, gold_col.g, gold_col.b, (0.22 + 0.16 * pulse) * a))
	draw_circle(dot_c, 3.0, Color(1.0, 0.86, 0.48, a))
	# 文案
	var txt: String = combo_badge_text()
	if txt == "":
		return
	var tx_cx: float = rect.position.x + 24.0 + (rect.size.x - 30.0) * 0.5
	var tcol: Color = Color(1.0, 0.94, 0.80, a)
	_draw_text_fit_center(tx_cx, rect.position.y + rect.size.y * 0.5 + 4.0, txt, 13, tcol, rect.size.x - 40.0, true)


func _draw_map_badge(pal: Dictionary) -> void:
	var c: Dictionary = UI.C
	var map: Dictionary = _current_map()
	var mname: String = str(map.get("name", ""))
	if mname == "":
		return
	var macc: Color = map.get("accent", c.cyan)
	var diff: Dictionary = _current_difficulty()
	var dname: String = str(diff.get("name", ""))
	var dkey: String = str(diff.get("key", "normal"))
	var dcol: Color = c.cyan
	match dkey:
		"easy":
			dcol = c.mint
		"hard":
			dcol = c.red
	var name_w: float = _text_w(mname, 13)
	var sep_w: float = _text_w(" · ", 11) if dname != "" else 0.0
	var diff_w: float = _text_w(dname, 11) if dname != "" else 0.0
	var pill_w: float = 26.0 + name_w + sep_w + diff_w + 10.0
	var call_x: float = call_wave_rect().position.x
	var x: float = clampf(705.0 - pill_w * 0.5, 630.0, call_x - 8.0 - pill_w)
	var rect := Rect2(x, 14, pill_w, 28)
	_chip(rect, macc, false, false, false, 14)
	draw_circle(Vector2(x + 14.0, 28.0), 4.0, macc)
	draw_circle(Vector2(x + 12.8, 26.8), 1.4, Color(1, 1, 1, 0.55))
	_text_bold(Vector2(x + 24.0, 32.5), mname, 13, Color(0.94, 0.98, 1.0, 0.98), 1)
	if dname != "":
		var sep_x: float = x + 24.0 + name_w
		_text(Vector2(sep_x, 32.0), " · ", 11, UI.a(c.text_sub, 0.95))
		_text_bold(Vector2(sep_x + sep_w, 32.0), dname, 11, dcol, 1)


func _draw_call_button() -> void:
	var c: Dictionary = UI.C
	var rect: Rect2 = call_wave_rect()
	var hovered: bool = _hover_id == "call_wave"
	var pulse: float = 0.5 + 0.5 * sin(_time * 2.4)
	var state: String = _btn_state("call_wave", hovered)
	var vr: Rect2 = _glass_button(rect, state, "primary", 13, pulse)
	var sc: Dictionary = UI.state_colors(state, "primary")
	draw_line(Vector2(vr.position.x + 18, vr.position.y + 3.5), Vector2(vr.position.x + vr.size.x - 18, vr.position.y + 3.5), Color(1, 1, 1, 0.18), 1.5, true)
	var cx: float = vr.position.x + vr.size.x * 0.5
	var next_n: int = int(game.wave) + 1
	# 小播放/召唤图标 + 文案
	var label: String = "召唤第 %d 波" % next_n
	var lf: Array = _fit_text(label, 16, vr.size.x - 44.0)
	var ltxt: String = str(lf[0])
	var lfs: int = int(lf[1])
	var lw: float = _text_w(ltxt, lfs)
	UI.draw_icon(self, "play", Vector2(cx - lw * 0.5 - 9.0, vr.position.y + 16.0), 11.0, Color(sc["text"].r, sc["text"].g, sc["text"].b, _cur_alpha))
	_text_center(cx + 4.0, vr.position.y + 22.0, ltxt, lfs, sc["text"], true)
	var timer: float = float(game.ready_timer)
	var reward: int = _early_call_reward()
	if reward > 0:
		var t1: String = "%.1fs 后自动 · " % timer
		var t2: String = "奖励 +%d 金" % reward
		var w1: float = _text_w(t1, 10)
		var w2: float = _text_w(t2, 10)
		if w1 + w2 <= vr.size.x - 20.0:
			var x0: float = cx - (w1 + w2) * 0.5
			_text(Vector2(x0, vr.position.y + 36.5), t1, 10, Color(0.84, 1.0, 0.91, 0.95))
			_text_bold(Vector2(x0 + w1, vr.position.y + 36.5), t2, 10, c.gold, 1)
		else:
			_draw_text_fit_center(cx, vr.position.y + 36.5, t1 + t2, 9, Color(0.84, 1.0, 0.91, 0.95), vr.size.x - 20.0)
	else:
		_draw_text_fit_center(cx, vr.position.y + 36.5, "即将开始…", 10, Color(0.84, 1.0, 0.91, 0.95), vr.size.x - 20.0)


func _draw_fighting_capsule() -> void:
	var c: Dictionary = UI.C
	var rect := Rect2(788, 12, 198, 32)
	var pulse: float = 0.5 + 0.5 * sin(_time * 4.0)
	var minfo_pre: Dictionary = _current_mutation_info()
	var has_m: bool = current_mutation_short_text() != ""
	var mcol: Color = minfo_pre.get("color", c.cyan) if not minfo_pre.is_empty() else c.cyan
	_chip(rect, mcol if has_m else c.cyan, has_m, false, true, 16)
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
		draw_circle(Vector2(tx - 11.0, cy), 4.0, UI.a(c.cyan, 0.35 + 0.65 * pulse))
		_text_left_mid(tx, cy, txt, 13, c.text)
		return
	# 战斗中带当前变异：胶囊两行显示，避免玩家忘记本波变异株
	var w2: float = _text_w(txt, 11)
	var tx2: float = cx - (w2 + 12.0) * 0.5 + 12.0
	draw_circle(Vector2(tx2 - 9.0, rect.position.y + 10.5), 3.0, UI.a(c.cyan, 0.35 + 0.65 * pulse))
	_text_left_mid(tx2, rect.position.y + 10.5, txt, 11, c.text)
	_draw_text_fit_center(cx, rect.position.y + 25.5, mtext, 10, mcol.lerp(Color(1, 1, 1, 1), 0.35), rect.size.x - 14.0, true)


## 兼容旧调用名：统一走玻璃按钮样式
func _draw_small_button(rect: Rect2, label: String, hovered: bool, active: bool, active_col: Color, pal: Dictionary, font_size: int = 14) -> void:
	var state: String = "hover" if hovered else ("selected" if active else "normal")
	var vr: Rect2 = _glass_button(rect, state, "cyan", 9)
	var tc: Color = active_col if active else UI.C.text
	_text_center_mid(vr.position.x + vr.size.x * 0.5, vr.position.y + vr.size.y * 0.5, label, font_size, tc, true)


# ── 底部建造栏（6 张塔卡，v5：玻璃卡片 + 素材头像/程序化增强回退）──

func _draw_build_bar() -> void:
	var c: Dictionary = UI.C
	var top: float = Data.FIELD_BOTTOM
	draw_rect(Rect2(0, top, Data.VIEW_SIZE.x, Data.BUILD_BAR_HEIGHT), Color(c.glass_deep.r, c.glass_deep.g, c.glass_deep.b, 0.94))
	draw_rect(Rect2(0, top, Data.VIEW_SIZE.x, 5), UI.a(c.cyan, 0.045))
	draw_rect(Rect2(0, top, Data.VIEW_SIZE.x, 1), UI.a(c.cyan, 0.48))
	draw_rect(Rect2(0, top + 1, Data.VIEW_SIZE.x, 1), Color(1, 1, 1, 0.05))
	for i in range(Data.TOWER_ORDER.size()):
		_draw_card(i)


func _draw_card(index: int) -> void:
	var c: Dictionary = UI.C
	var pal: Dictionary = Data.PALETTE
	var order: Array = Data.TOWER_ORDER
	if index < 0 or index >= order.size():
		return
	var key: String = order[index]
	var def: Dictionary = Data.TOWERS[key]
	var col: Color = def.color
	var acc: Color = def.accent
	var rect: Rect2 = card_rect(index)
	var card_id: String = "card_%d" % index
	rect.position.x += _shake_offset(card_id)
	var is_sel: bool = selected_build_type == key
	var is_hover: bool = _hover_id == ("card_%d" % index)
	var cost: int = int(def.cost)
	var afford: bool = int(game.gold) >= cost

	# hover / 选中轻微上浮（仅视觉矩形，点击命中仍用 card_rect）
	var lift: float = 0.0
	if is_sel:
		lift = Theme_style_lift("selected")
	elif is_hover and afford:
		lift = Theme_style_lift("hover")
	var vr := Rect2(rect.position.x, rect.position.y + lift, rect.size.x, rect.size.y)
	var state: String = _btn_state("card_%d" % index, is_hover, not afford)
	if is_sel and state != "pressed":
		state = "selected"
	var pulse: float = round((0.5 + 0.5 * sin(_time * 3.6)) * 16.0) / 16.0
	if state == "disabled":
		UI.draw_panel(self, vr, {"radius": 12, "level": 1, "alpha": 0.62 * _cur_alpha, "shadow": false})
	elif state == "selected":
		draw_style_box(_make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 12, 0, _a(col, 0.22 + 0.10 * pulse), 12), vr)
		UI.draw_panel(self, vr, {"radius": 12, "level": 2, "accent": col, "alpha": _cur_alpha})
	elif state == "pressed":
		UI.draw_panel(self, vr, {"radius": 12, "level": 0, "accent": col, "alpha": 0.85 * _cur_alpha, "glow": false})
	elif state == "hover":
		UI.draw_panel(self, vr, {"radius": 12, "level": 0, "accent": col, "alpha": _cur_alpha})
	else:
		UI.draw_panel(self, vr, {"radius": 12, "level": 0, "accent": UI.a(col, 0.55), "alpha": _cur_alpha, "glow": false})
	if is_sel:
		draw_style_box(_make_sb(_a(col, 0.95), _a(col, 0.0), 2, 0), Rect2(vr.position.x + 4, vr.position.y + 10, 3, vr.size.y - 20))

	var dim: float = 1.0 if afford else 0.55
	_draw_tower_avatar(Vector2(vr.position.x + 30, vr.position.y + 38), 15.0, key, dim, col)
	if not afford:
		# 禁用态：整体轻微压暗罩，保证“买不起”一眼可辨
		draw_style_box(_make_sb(Color(0.02, 0.03, 0.07, 0.28), Color(0, 0, 0, 0), 12, 0), vr)

	# 热键徽章 1..6（统一 chip）
	var badge := Rect2(vr.position.x + 5, vr.position.y + 5, 17, 17)
	_chip(badge, col, false, false, false, 5)
	_text_center_mid(badge.position.x + 8.5, badge.position.y + 8.5, str(index + 1), 10, Color(1, 1, 1, 0.95 if afford else 0.5), true)

	var tx: float = vr.position.x + 54.0
	var name_col: Color = Color(c.text.r, c.text.g, c.text.b, 0.97 if afford else 0.50)
	var cost_txt: String = "%d 金" % cost
	var cost_w: float = _text_w(cost_txt, 11)
	var name_max: float = vr.position.x + vr.size.x - 8.0 - cost_w - 4.0 - tx
	_draw_text_fit(Vector2(tx, vr.position.y + 27), str(def.name), 14, name_col, maxf(40.0, name_max), true)
	var cost_col: Color = c.gold if afford else Color(1.0, 0.42, 0.45, 0.85)
	_text_right(vr.position.x + vr.size.x - 8, vr.position.y + 27, cost_txt, 11, cost_col, true)
	_draw_text_fit(Vector2(tx, vr.position.y + 48), str(def.desc), 10, UI.a(c.text_sub, 0.95 if afford else 0.5), vr.position.x + vr.size.x - tx - 8.0)
	# 已选中高亮小圆点
	if is_sel:
		draw_circle(Vector2(vr.position.x + vr.size.x - 12.0, vr.position.y + 12.0), 3.2, col)
		draw_circle(Vector2(vr.position.x + vr.size.x - 12.8, vr.position.y + 11.2), 1.1, Color(1, 1, 1, 0.7))
	# v6：缺金抖动红边高光
	if _is_shaking(card_id):
		_draw_shake_highlight(vr, 12)


## v6：缺金抖动的水平偏移量（正弦衰减；t 从 SHAKE_DUR 递减到 0）
func _shake_offset(control_id: String) -> float:
	if _shake_t <= 0.0 or _shake_id != control_id:
		return 0.0
	return sin(_shake_t * 48.0) * 4.5 * (_shake_t / SHAKE_DUR)


func _is_shaking(control_id: String) -> bool:
	return _shake_t > 0.0 and _shake_id == control_id


## 抖动中的控件红边高光
func _draw_shake_highlight(rect: Rect2, radius: int) -> void:
	var k: float = clampf(_shake_t / SHAKE_DUR, 0.0, 1.0)
	var red: Color = Color(1.0, 0.32, 0.36)
	draw_style_box(_make_sb(Color(0, 0, 0, 0), Color(red.r, red.g, red.b, 0.92 * k * _cur_alpha), radius, 2, Color(red.r, red.g, red.b, 0.32 * k * _cur_alpha), 8, Vector2(0, 0)), rect)


## 读取 UI 主题状态上浮量（保持与 UI.state_colors 一致）
func Theme_style_lift(state: String) -> float:
	return float(UI.state_colors(state, "default")["lift"])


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
	_glass_panel(rect, {"radius": 12, "level": 0, "accent": col})

	_text_bold(Vector2(tx + 12, ty + 22), str(def.name), 15, col, 1)
	_text_right(tx + tw - 12, ty + 22, "%d 金" % int(def.cost), 13, UI.C.gold, true)
	draw_line(Vector2(tx + 12, ty + 30), Vector2(tx + tw - 12, ty + 30), UI.a(UI.C.border, 0.45), 1.0)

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


## 当前选中的是否为光环塔（树突细胞）：光环塔不显示/不响应索敌优先级切换
func _selected_is_aura() -> bool:
	if selected_tower.is_empty():
		return false
	var key: String = _tower_key(selected_tower)
	return str(Data.TOWERS.get(key, {}).get("shape", "")) == "aura"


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


func _draw_branch_badge(pos: Vector2, text: String, col: Color, _acc: Color) -> void:
	_badge(pos, text, col, 11, false, false, 8.0, 18.0)


# ── v4：升级前数值对比（当前 → 升级后，取 Data.tower_config 字段）──────

## v7：累计伤害格式化 —— <1000 显示整数，>=1000 显示 1.2k
func format_damage_value(v: float) -> String:
	var n: float = maxf(0.0, v)
	if n < 1000.0:
		return "%d" % int(round(n))
	return "%.1fk" % (n / 1000.0)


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
	_text(Vector2(x, baseline_y), label, lfs, UI.C.text_sub)
	var vx: float = x + lw + 4.0
	_text(Vector2(vx, baseline_y), from_s, fs, _a(UI.C.text, 0.72))
	vx += _text_w(from_s, fs)
	_text(Vector2(vx, baseline_y), "→", fs, _a(UI.C.text_sub, 0.9))
	vx += _text_w("→", fs)
	var delta: float = float(row.get("to_num", 0.0)) - float(row.get("from_num", 0.0))
	var to_col: Color = UI.delta_color(delta)
	if absf(delta) <= 0.0001:
		to_col = UI.C.text
	_text_bold(Vector2(vx, baseline_y), to_s, ts, to_col, 1)
	vx += _text_w(to_s, ts) + 3.0
	if up != 0:
		var ic: Vector2 = Vector2(vx + 5.0, baseline_y - 4.0)
		UI.draw_icon(self, "arrow_up" if up > 0 else "arrow_down", ic, 9.0, Color(to_col.r, to_col.g, to_col.b, to_col.a * _cur_alpha))


func _draw_selected_panel() -> void:
	var pal: Dictionary = Data.PALETTE
	var c: Dictionary = UI.C
	var rect: Rect2 = selected_panel_rect()
	# v5：160ms 淡入 + 上滑（只影响视觉，命中矩形仍是 selected_panel_rect() 系）
	_cur_alpha = _anim_alpha("selected")
	draw_set_transform(Vector2(0.0, _anim_slide("selected")))
	UI.draw_panel(self, rect, {"radius": 14, "level": 0, "accent": c.cyan, "alpha": _cur_alpha})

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

	# 标题行：头像（素材/程序化回退） + 名称 + 分支徽章 + 等级
	_draw_tower_avatar(Vector2(rect.position.x + 25, rect.position.y + 21), 12.5, key, 1.0, col, branch_key, level)
	var name_x: float = rect.position.x + 44.0
	var name_base: float = rect.position.y + 27.0
	var tower_name: String = str(def.name)
	var lv_txt: String = "Lv.%d/%d" % [level, Data.MAX_TOWER_LEVEL]
	var lv_w: float = _text_w(lv_txt, 12)
	var badge_txt: String = str(branch.get("name", branch_key)) if (level >= 2 and not branch.is_empty()) else ""
	var badge_w: float = (_text_w(badge_txt, 11) + 16.0 + 6.0) if badge_txt != "" else 0.0
	var name_max: float = rect.position.x + rect.size.x - 12.0 - lv_w - 6.0 - name_x - badge_w
	var fitted_name: Array = _fit_text(tower_name, 15, maxf(40.0, name_max))
	var fit_name: String = str(fitted_name[0])
	var fit_size: int = int(fitted_name[1])
	_text_bold(Vector2(name_x, name_base), fit_name, fit_size, c.text, 1)
	var name_w: float = _text_w(fit_name, fit_size)
	if badge_txt != "":
		_draw_branch_badge(Vector2(name_x + name_w + 8.0, rect.position.y + 12.0), badge_txt, col, acc)
	_text_right(rect.position.x + rect.size.x - 12.0, name_base, lv_txt, 12, col, true)
	draw_line(Vector2(rect.position.x + 14, rect.position.y + 38), Vector2(rect.position.x + rect.size.x - 14, rect.position.y + 38), UI.a(c.border, 0.35), 1.0)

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
		# v11：删去默认废话提示（“升到 Lv.2 选择一条分支/强化或急速”）；仅悬停分支按钮时显示该分支说明
		var hb: int = _hovered_branch_index()
		if hb >= 0 and hb < branches.size():
			desc_text = "Lv.2「%s」：%s" % [str(branches[hb].get("name", "分支")), str(branches[hb].get("desc", ""))]
			desc_col = _a(acc, 0.98)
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
	# v7：非光环塔普通属性态在说明行右侧展示累计伤害胶囊「输出 1.2k」
	var show_dmg_pill: bool = (not is_aura) and compare_rows.is_empty()
	var desc_max_w: float = rect.size.x - 28.0
	if show_dmg_pill:
		var dmg_val: float = float(t.get("damage_dealt", 0.0))
		var dmg_txt: String = "输出 " + format_damage_value(dmg_val)
		var pill_w: float = _text_w(dmg_txt, 10) + 16.0
		var pill_h: float = 17.0
		var out_pill := Rect2(rect.end.x - 14.0 - pill_w, rect.position.y + 84.0, pill_w, pill_h)
		_chip(out_pill, acc, false, false, false, 8)
		_text_center_mid(out_pill.position.x + pill_w * 0.5, out_pill.position.y + pill_h * 0.5, dmg_txt, 10, acc.lerp(Color(1, 1, 1, 1), 0.45), true)
		desc_max_w = maxf(60.0, rect.size.x - 28.0 - pill_w - 8.0)
	if desc_text != "":
		_draw_text_fit(Vector2(rect.position.x + 14.0, rect.position.y + 97.0), desc_text, 10, desc_col, desc_max_w)

	# 操作区
	if level <= 1:
		for i in range(2):
			_draw_branch_button(i, key, col, acc, t, branches)
	elif level == 2:
		_draw_upgrade_button(key, branch_key, t)
	else:
		_draw_maxed_label(col)

	if not is_aura:
		_draw_target_button(t)
	_draw_sell_button(t)
	_cur_alpha = 1.0
	draw_set_transform(Vector2.ZERO)


## v6：索敌优先级切换胶囊（非光环塔）：左侧策略色圆点 +「目标:最前」+ 右侧 [T] 角标；
## 悬停时在面板下方展示一行策略说明。命中矩形始终是 selected_target_rect()。
func _draw_target_button(t: Dictionary) -> void:
	var rect: Rect2 = selected_target_rect()
	var hovered: bool = _hover_id == "target_mode"
	var mode: String = str(t.get("target_mode", "first"))
	if not Data.TARGET_PRIORITIES.has(mode):
		mode = Data.TARGET_PRIORITIES[0]
	var mcol: Color = Data.target_priority_color(mode)
	var state: String = _btn_state("target_mode", hovered)
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	elif hovered:
		vr.position.y -= 1.0
	_chip(vr, mcol, false, hovered, hovered, 9)
	# 左侧策略色圆点（带柔光底）
	var dot := Vector2(vr.position.x + 12.0, vr.position.y + vr.size.y * 0.5)
	draw_circle(dot, 4.4, _a(mcol, 0.26))
	draw_circle(dot, 2.7, mcol)
	# 主文案
	var label: String = "目标:" + Data.target_priority_name(mode)
	var hk: String = "[T]"
	var hk_w: float = _text_w(hk, 9)
	_draw_text_fit(Vector2(vr.position.x + 22.0, vr.position.y + vr.size.y * 0.5 + 3.5), label, 11, Color(0.94, 0.98, 1.0, 0.97), vr.size.x - 22.0 - hk_w - 16.0, true)
	_text_right(vr.end.x - 8.0, vr.position.y + vr.size.y * 0.5 + 3.0, hk, 9, UI.a(mcol, 0.90), true)
	# 悬停：面板下方显示简短策略说明
	if hovered:
		var desc: String = Data.target_priority_desc(mode)
		var dfs: int = 10
		var dw: float = _text_w(desc, dfs) + 24.0
		var pr: Rect2 = selected_panel_rect()
		var dr := Rect2(pr.end.x - dw, pr.end.y + 4.0, dw, 24.0)
		draw_style_box(_make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0, _a(mcol, 0.22), 8, Vector2(0, 1)), dr)
		draw_style_box(_make_sb(Color(0.035, 0.055, 0.105, 0.96 * _cur_alpha), _a(mcol, 0.80), 8, 1, Color(0, 0, 0, 0.32 * _cur_alpha), 4, Vector2(0, 2)), dr)
		draw_circle(Vector2(dr.position.x + 12.0, dr.position.y + 12.0), 2.4, mcol)
		_text_left_mid(dr.position.x + 19.0, dr.position.y + 12.0, desc, dfs, Color(0.93, 0.97, 1.0, 0.97))


func branch_hotkey_text(index: int) -> String:
	return "U" if index == 0 else ""


## v7：分支按钮右上角紧凑快捷键角标（左 U / 右 I）；与 branch_hotkey_text 分开以兼容旧断言
func branch_badge_text(index: int) -> String:
	return "U" if index == 0 else "I"


## v7：分支标题统一只显示分支名，快捷键改由右上角 [U] / [I] 角标呈现（避免 “连发 (U) [U]” 重复）
func branch_button_title(_index: int, name: String) -> String:
	return name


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
	var rect: Rect2 = selected_branch_rect(index)
	if index < 0 or index >= branches.size():
		return
	var branch_id: String = "branch_%d" % index
	rect.position.x += _shake_offset(branch_id)
	var b: Dictionary = branches[index]
	var bkey: String = str(b.get("key", ""))
	var hovered: bool = _hover_id == branch_id
	var cost: int = _upgrade_cost_for(t, key, bkey, 0)
	var afford: bool = cost >= 0 and int(game.gold) >= cost
	var state: String = _btn_state(branch_id, hovered, not afford)
	var vr: Rect2 = _draw_tinted_button(rect, state, acc, 10)
	if _is_shaking(branch_id):
		_draw_shake_highlight(vr, 10)
	var cx: float = vr.position.x + vr.size.x * 0.5
	# v7：右上角紧凑快捷键角标 [U] / [I]（标题区让出角标宽度，确保不与分支名/造价重叠）
	var badge_txt: String = branch_badge_text(index)
	var badge_w: float = maxf(21.0, _text_w("[%s]" % badge_txt, 8) + 8.0)
	# v11：分支按钮精简为两行（分支名 + [U]/[I] 角标 / 价格）；删去第 3 行属性对比小字（悬停时上方属性区已有对比）
	var pad_x: float = 6.0
	var badge_rect := Rect2(vr.end.x - badge_w - pad_x, vr.position.y + 5.0, badge_w, 14.0)
	var title_x0: float = vr.position.x + pad_x
	var title_x1: float = badge_rect.position.x - 3.0
	var title_cx: float = (title_x0 + title_x1) * 0.5
	var title: String = branch_button_title(index, str(b.get("name", bkey)))
	var title_col: Color = Color(0.62, 0.68, 0.78, 0.85) if not afford else (acc.lerp(Color(1, 1, 1, 1), 0.30) if (hovered or state == "pressed") else Color(0.96, 0.99, 1.0))
	_draw_text_fit_center(title_cx, vr.position.y + 17.0, title, 12, title_col, maxf(30.0, title_x1 - title_x0), true)
	_chip(badge_rect, acc if afford else UI.a(acc, 0.45), false, false, false, 5)
	_text_center_mid(badge_rect.position.x + badge_w * 0.5, badge_rect.position.y + badge_rect.size.y * 0.5, "[%s]" % badge_txt, 8, Color(0.94, 0.99, 1.0, 0.95 if afford else 0.55), true)
	var cost_txt: String = ("Lv.2 · %d 金" % cost) if cost >= 0 else "Lv.2"
	var cost_col: Color = UI.C.gold if afford else Color(1.0, 0.42, 0.45, 0.90)
	_draw_text_fit_center(cx, vr.position.y + 35.0, cost_txt, 10, cost_col, vr.size.x - pad_x * 2.0)


func _draw_upgrade_button(key: String, branch_key: String, t: Dictionary) -> void:
	var rect: Rect2 = selected_upgrade_rect()
	rect.position.x += _shake_offset("upgrade")
	var hovered: bool = _hover_id == "upgrade"
	var cost: int = _upgrade_cost_for(t, key, branch_key, 1)
	var afford: bool = cost >= 0 and int(game.gold) >= cost
	var state: String = _btn_state("upgrade", hovered, not afford)
	var vr: Rect2 = _glass_button(rect, state, "primary" if afford else "default", 10)
	if _is_shaking("upgrade"):
		_draw_shake_highlight(vr, 10)
	var cx: float = vr.position.x + vr.size.x * 0.5
	var fitted_lbl: Array = _fit_text(upgrade_button_label(cost), 12, vr.size.x - 12.0)
	var ltxt: String = str(fitted_lbl[0])
	var lfs: int = int(fitted_lbl[1])
	var micro: String = compact_compare_text(key, 2, branch_key, branch_key, vr.size.x - 12.0) if branch_key != "" else ""
	var sc: Dictionary = UI.state_colors(state, "primary" if afford else "default")
	if afford:
		_text_center(cx, vr.position.y + 19.0, ltxt, lfs, sc["text"], true)
		if micro != "":
			_draw_text_fit_center(cx, vr.position.y + 37.0, micro, 9, Color(0.88, 1.0, 0.93, 0.92), vr.size.x - 12.0)
	else:
		_text_center(cx, vr.position.y + 19.0, ltxt, lfs, Color(sc["text"].r, sc["text"].g, sc["text"].b, sc["text"].a * (0.86 if hovered else 0.72)), true)
		if micro != "":
			_draw_text_fit_center(cx, vr.position.y + 37.0, micro, 9, UI.a(UI.C.text_sub, 0.80 if not hovered else 0.68), vr.size.x - 12.0)


func _draw_maxed_label(col: Color) -> void:
	var rect: Rect2 = selected_maxed_rect()
	var cy: float = rect.position.y + rect.size.y * 0.5
	_glass_panel(rect, {"radius": 10, "level": 1, "accent": col, "glow": false})
	draw_circle(Vector2(rect.position.x + 22.0, cy), 4.0, _a(col, 0.85))
	_text_left_mid(rect.position.x + 34.0, cy, "已满级", 14, UI.a(UI.C.text_sub, 0.92), true)
	_text_right(rect.position.x + rect.size.x - 14.0, cy + 4.0, "已达最高等级", 11, UI.a(UI.C.text_dim, 0.90))


func _draw_sell_button(t: Dictionary) -> void:
	var rect: Rect2 = selected_sell_rect()
	var hovered: bool = _hover_id == "sell"
	var refund: int = int(game.tower_sell_value(t))
	var state: String = _btn_state("sell", hovered)
	var vr: Rect2 = _glass_button(rect, state, "gold", 9)
	var fitted_sell: Array = _fit_text(sell_button_label(refund), 11, vr.size.x - 12.0)
	_text_center_mid(vr.position.x + vr.size.x * 0.5, vr.position.y + vr.size.y * 0.5, str(fitted_sell[0]), int(fitted_sell[1]), Color(1.0, 0.90, 0.62), true)


# ── 准备阶段：波次预告横幅（支持无尽波次与 6 种敌人自适应）──

## v9：波次预告敌人构成行 —— 迷你头像直径（普通 15px / Boss 17px）
func _banner_enemy_icon_size(is_boss: bool) -> float:
	return 17.0 if is_boss else 15.0


## v9：波次预告敌人构成行自适应布局（绘制与测试共用；总宽始终 ≤ 492，落在 520 宽横幅内）
func banner_enemy_layout(segs: Array) -> Dictionary:
	var max_w: float = 492.0
	var cfgs: Array = [[13, 14, 22.0], [13, 14, 10.0], [11, 12, 8.0]]
	var fs: int = 13
	var bfs: int = 14
	var gap: float = 22.0
	var total_w: float = 0.0
	var fit_found: bool = false
	var last_ci: int = cfgs.size() - 1
	for ci in range(cfgs.size()):
		var c: Array = cfgs[ci]
		fs = int(c[0])
		bfs = int(c[1])
		gap = float(c[2])
		total_w = 0.0
		for sgi in segs:
			var boss: bool = bool(sgi.get("boss", false))
			total_w += _banner_enemy_icon_size(boss) + 5.0 + _text_w(str(sgi.get("text", "")), bfs if boss else fs)
		total_w += gap * maxf(0.0, float(segs.size() - 1))
		if total_w <= max_w or ci == last_ci:
			fit_found = total_w <= max_w
			break
	var n_show: int = segs.size()
	if not fit_found:
		total_w = 0.0
		n_show = 0
		for sgi in segs:
			var boss2: bool = bool(sgi.get("boss", false))
			var sw: float = _text_w(str(sgi.get("text", "")), bfs if boss2 else fs)
			var add_w: float = _banner_enemy_icon_size(boss2) + 5.0 + sw + (gap if n_show > 0 else 0.0)
			if total_w + add_w + gap + _text_w("…", fs) > max_w:
				break
			total_w += add_w
			n_show += 1
		if n_show == 0:
			n_show = 1
			var s0: Dictionary = segs[0]
			var b0: bool = bool(s0.get("boss", false))
			total_w = _banner_enemy_icon_size(b0) + 5.0 + _text_w(str(s0.get("text", "")), bfs if b0 else fs)
		total_w += gap + _text_w("…", fs)
	return {"total_w": minf(total_w, max_w), "n_show": n_show, "fs": fs, "bfs": bfs, "gap": gap, "fit": fit_found}


## v9：波次预告迷你 3D 敌人头像（深色圆托底 + 主题色细边 + 透明精灵；缺图回退彩色圆点）
func _draw_banner_enemy_icon(center: Vector2, radius: float, kind: String, col: Color, is_boss: bool = false) -> void:
	var r: float = maxf(radius, 4.0)
	if is_boss:
		# Boss：品红微光
		draw_circle(center, r * 1.48, Color(1.0, 0.30, 0.42, 0.20 * _cur_alpha))
		draw_circle(center, r * 1.20, Color(1.0, 0.30, 0.42, 0.20 * _cur_alpha))
	draw_circle(center, r * 1.06, Color(0.024, 0.040, 0.100, 0.92 * _cur_alpha))
	var tex: Texture2D = UI.enemy_art(kind)
	if tex != null:
		var s: float = r * 2.2
		var trect := Rect2(center.x - s * 0.5, center.y - s * 0.5, s, s)
		draw_texture_rect(tex, trect, false, Color(1.08, 1.08, 1.12, _cur_alpha))
		draw_arc(center, r * 1.04, 0.0, TAU, 24, _a(col, 0.86), 1.2, true)
	else:
		# 缺图 / 无缓存环境：回退原彩色小圆点
		draw_circle(center, r * 0.62, _a(col, 0.96))
		draw_circle(center + Vector2(-r * 0.22, -r * 0.22), r * 0.22, Color(1, 1, 1, 0.55 * _cur_alpha))
		draw_arc(center, r * 1.04, 0.0, TAU, 24, _a(col, 0.68), 1.2, true)


func _draw_ready_banner() -> void:
	var pal: Dictionary = Data.PALETTE
	var pv: Dictionary = _next_wave_preview()
	var rect: Rect2 = ready_banner_rect()
	var glow: float = 0.5 + 0.5 * sin(_time * 2.4)
	_glass_panel(rect, {"radius": 14, "level": 1, "accent": pal.accent, "glow": true})
	draw_rect(Rect2(rect.position.x + 26, rect.position.y, rect.size.x - 52, 2), _a(pal.accent, 0.55 + 0.25 * glow))

	var cx: float = rect.position.x + rect.size.x * 0.5
	var next_n: int = int(pv.get("wave", int(game.wave) + 1))
	# v10：按块推进 cursor（每块间留 6~10px 呼吸空白，与 _ready_banner_height 一致）
	var cursor: float = rect.position.y + 8.0
	# 第一行：标题
	_text_center(cx, cursor + 24.0, "第 %d 波即将来袭" % next_n, 21, Color(0.90, 0.98, 1.0), true)
	cursor += 32.0

	# 最终波 / 首领波：红字提示（只在 ready 横幅显示；Boss 警告期间整条横幅让位）
	var warn_text: String = str(pv.get("warning_text", ""))
	if warn_text != "":
		var fitted_warn: Array = _fit_text(warn_text, 15, rect.size.x - 64.0)
		var wtxt: String = str(fitted_warn[0])
		var ws: int = int(fitted_warn[1])
		var ww: float = _text_w(wtxt, ws)
		var total_warn_w: float = 18.0 + ww
		var wx0: float = cx - total_warn_w * 0.5
		var wchip := Rect2(rect.position.x + 16.0, cursor + 3.0, rect.size.x - 32.0, 20.0)
		_chip(wchip, pal.danger, false, false, false, 7)
		_draw_warn_triangle(Vector2(wx0 + 7.0, cursor + 13.0), 6.0, pal.danger)
		_text_bold(Vector2(wx0 + 18.0, cursor + 18.0), wtxt, ws, Color(1.0, 0.72, 0.72), 1)
		cursor += 28.0

	# 变异株徽标：用 mutation.color 醒目显示 + 一行应对提示
	var mlabel: String = str(pv.get("mutation_label", ""))
	var mcol_raw = pv.get("mutation_color", pal.accent)
	var mcol: Color = mcol_raw if mcol_raw is Color else pal.accent
	if mlabel != "":
		var fitted_m: Array = _fit_text(mlabel, 12, rect.size.x - 72.0)
		var btxt: String = str(fitted_m[0])
		var bfs: int = int(fitted_m[1])
		var bw: float = _text_w(btxt, bfs) + 30.0
		var pill := Rect2(cx - bw * 0.5, cursor + 3.0, bw, 22.0)
		_chip(pill, mcol, true, false, true, 11)
		draw_circle(Vector2(pill.position.x + 12.0, pill.position.y + 11.0), 3.4, mcol)
		_text_center_mid(cx + 3.0, pill.position.y + 11.0, btxt, bfs, Color(0.97, 1.0, 1.0, 1.0), true)
		cursor += 28.0
		var counter_text: String = str(pv.get("counter_text", ""))
		if counter_text != "":
			_draw_text_fit_center(cx, cursor + 13.0, counter_text, 10, _a(mcol, 0.92), rect.size.x - 48.0)
			cursor += 20.0

	# v11：删除「倒计时 + 提前召唤奖励」行（与顶栏右上角召唤按钮重复）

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
		var raw_bv = pv.get("boss_variant", {})
		var bv: Dictionary = raw_bv if raw_bv is Dictionary else {}
		for kind2 in order:
			var edef: Dictionary = Data.ENEMIES.get(kind2, {})
			var nm: String = str(edef.get("name", kind2))
			var is_boss: bool = bool(edef.get("is_boss", false))
			var ecol: Color = edef.get("color", pal.text)
			if is_boss:
				ecol = pal.danger
				# v14b：Boss 条目显示变体名并使用变体主色（仍纳入 banner_enemy_layout 自适应）
				if not bv.is_empty():
					nm = str(bv.get("name", nm))
					var bvc = bv.get("color", null)
					if bvc is Color:
						ecol = bvc
			segs.append({"kind": kind2, "text": "%s ×%d" % [nm, int(counts[kind2])], "color": ecol, "boss": is_boss})

		# v9/v10：自适应布局（迷你 3D 头像替代纯色圆点）：正常 / 压缩间距 / 缩小字号；仍超宽则截断加省略号
		var lay: Dictionary = banner_enemy_layout(segs)
		var fs: int = int(lay["fs"])
		var bfs: int = int(lay["bfs"])
		var gap: float = float(lay["gap"])
		var total_w: float = float(lay["total_w"])
		var n_show: int = int(lay["n_show"])

		var x: float = cx - total_w * 0.5
		var row_cy: float = cursor + 15.0
		var base_y: float = row_cy + 4.5
		for i in range(n_show):
			var sgi: Dictionary = segs[i]
			var sboss: bool = bool(sgi.get("boss", false))
			var sfs: int = bfs if sboss else fs
			var scol: Color = sgi["color"]
			var stxt: String = str(sgi["text"])
			var sw2: float = _text_w(stxt, sfs)
			var icon_d: float = _banner_enemy_icon_size(sboss)
			_draw_banner_enemy_icon(Vector2(x + icon_d * 0.5, row_cy), icon_d * 0.5, str(sgi.get("kind", "")), scol, sboss)
			var tx: float = x + icon_d + 5.0
			if sboss:
				_text_bold(Vector2(tx, base_y), stxt, sfs, scol, 1)
			else:
				_text(Vector2(tx, base_y), stxt, sfs, scol)
			x += icon_d + 5.0 + sw2 + gap
		if n_show < segs.size():
			_text(Vector2(x, base_y), "…", fs, pal.text_dim)
		cursor += 30.0
	else:
		cursor += 30.0

	# v11：删除底部能力白话长句（飞行/护盾/分裂…），保持横幅只留 3 层信息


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
	# v14b：按 Boss 变体取主题色（缺省回退旧版红/金配色）
	var bv: Dictionary = Data.boss_variant_def(_boss_warn_variant)
	var main_col: Color = Color(1.0, 0.22, 0.30, 1.0)
	var accent_col: Color = Color(1.0, 0.50, 0.50, 1.0)
	if not bv.is_empty():
		var raw_main = bv.get("color", null)
		if raw_main is Color:
			main_col = raw_main
		var raw_acc = bv.get("accent", null)
		if raw_acc is Color:
			accent_col = raw_acc
	# 深色底框保持高对比度，仅叠入少量变体主色；边框 / 外发光 / 顶部高亮条融入变体配色
	var bg_col := Color(0.14 + main_col.r * 0.06, 0.028 + main_col.g * 0.02, 0.058 + main_col.b * 0.03, 0.93 * env)
	var warn_sb := UI.make_sb(
		bg_col,
		Color(main_col.r, main_col.g, main_col.b, (0.68 + 0.32 * pulse) * env),
		14, 2,
		Color(main_col.r, main_col.g, main_col.b, (0.28 + 0.24 * pulse) * env),
		14 + int(6.0 * pulse), Vector2(0, 4)
	)
	draw_style_box(warn_sb, rect)
	UI.draw_top_highlight(self, rect, 14, 0.55 * env)
	draw_rect(Rect2(rect.position.x + 26, rect.position.y, rect.size.x - 52, 2), Color(accent_col.r, accent_col.g, accent_col.b, (0.45 + 0.40 * pulse) * env))

	var cx: float = rect.position.x + rect.size.x * 0.5
	var bname: String = str(bv.get("name", "超级细菌")) if not bv.is_empty() else "超级细菌"
	var title: String = "%s来袭！" % bname
	var icon_w: float = 26.0
	var gap: float = 10.0
	var fitted_title: Array = _fit_text(title, 25, rect.size.x - icon_w - gap - 44.0)
	var title_txt: String = str(fitted_title[0])
	var title_size: int = int(fitted_title[1])
	var tw: float = _text_w(title_txt, title_size)
	var total_w: float = icon_w + gap + tw
	var start_x: float = cx - total_w * 0.5
	_draw_warn_triangle(Vector2(start_x + 12.0, rect.position.y + 22.0), 11.0, Color(accent_col.r, accent_col.g, accent_col.b, env))
	var tx: float = start_x + icon_w + gap
	var font: Font = _ui_font()
	draw_string_outline(font, Vector2(tx, rect.position.y + 30.0), title_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 8, Color(main_col.r, main_col.g, main_col.b, 0.38 * env))
	_text_bold(Vector2(tx, rect.position.y + 30.0), title_txt, title_size, Color(1.0, 0.92, 0.72, env), 2)
	# 副标题：变体机制一句（_fit_text 自适应，绝不越界）
	var sub_txt: String = str(bv.get("subtitle", "它会召唤援军，并在残血时狂暴")) if not bv.is_empty() else "它会召唤援军，并在残血时狂暴"
	_draw_text_fit_center(cx, rect.position.y + 49.0, sub_txt, 12, Color(1.0, 0.86, 0.80, 0.94 * env), rect.size.x - 40.0)


# ── 标题页（v15 方案 A：极简电影主屏 → 单图轮播备战弹窗）──────

func _draw_particles() -> void:
	var pal: Dictionary = Data.PALETTE
	# v15：8 颗极淡慢光尘（alpha 0.04~0.09），不再满屏乱飘
	for i in range(8):
		var spd: float = 3.0 + float(i % 3) * 2.0
		var x: float = fmod(float(i) * 137.0 + _time * spd, Data.VIEW_SIZE.x + 20.0) - 10.0
		var y: float = 84.0 + fmod(float(i) * 89.0, 486.0) + sin(_time * 0.5 + float(i) * 1.3) * 16.0
		var r: float = 1.0 + float(i % 3) * 0.35
		var a: float = 0.04 + 0.05 * (0.5 + 0.5 * sin(_time * 0.8 + float(i) * 1.7))
		draw_circle(Vector2(x, y), r, _a(pal.accent, a))


func _menu_backdrop(pal: Dictionary, cx: float) -> void:
	var view: Rect2 = Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y)
	var w: float = view.size.x
	var h: float = view.size.y
	var bg_tex: Texture2D = UI.title_bg_art()
	if bg_tex != null:
		_draw_tex_cover(bg_tex, view, Color(1, 1, 1, 1))
		# v15：加深暗蓝靛幕（中心略透）+ 上下柔和暗角，烘托主视觉而不抢文字
		draw_rect(view, Color(0.025, 0.032, 0.10, 0.62))
		draw_circle(Vector2(cx, 250.0), 270.0, Color(0.35, 0.62, 1.0, 0.035))
		for i in range(8):
			var t: float = float(i) / 7.0
			var a: float = lerpf(0.40, 0.0, t)
			var band_h: float = 26.0
			draw_rect(Rect2(0.0, float(i) * band_h, w, band_h + 1.0), Color(0.012, 0.018, 0.065, a))
			draw_rect(Rect2(0.0, h - float(i + 1) * band_h, w, band_h + 1.0), Color(0.012, 0.018, 0.065, a))
	else:
		# 无 title_bg 素材时的程序化回退：深蓝紫渐变 + 柔和呼吸光环
		draw_rect(view, Color(0.040, 0.035, 0.115, 1.0))
		for i in range(10):
			var t: float = float(i) / 9.0
			var c: Color = Color(0.075, 0.060, 0.20).lerp(Color(0.095, 0.040, 0.16), t)
			draw_rect(Rect2(0.0, h * t, w, h / 9.0 + 1.0), Color(c.r, c.g, c.b, 0.88))
		_coverage_overlay(0.50, 0.35)
		for i in range(3):
			var rr: float = 72.0 + float(i) * 28.0 + sin(_time * 0.8 + float(i) * 1.3) * 4.0
			draw_arc(Vector2(cx, 212.0), rr, 0.0, TAU, 96, _a(pal.accent, 0.07 - float(i) * 0.016), 1.4, true)
	_draw_particles()


## 主屏底部极淡摘要：当前已选配置（单行低对比度微字）
func _current_config_summary() -> String:
	var map_name: String = str(_current_map().get("name", ""))
	var diff_name: String = str(_current_difficulty().get("name", ""))
	var mode_name: String = _mode_label(_current_mode())
	return "当前战场：%s · %s · %s" % [map_name, diff_name, mode_name]


func _draw_menu() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	_cur_alpha = 1.0
	draw_set_transform(Vector2.ZERO)
	_menu_backdrop(pal, cx)
	if menu_prep_open:
		_draw_menu_prep()
		return

	# ── 极简主屏：只保留 3 个居中视觉层次 ──
	# 1) 主标题区：发光大标题 y=212 + 副标题 y=252 + 极细短渐变荧光装饰线（160px）
	UI.draw_title(self, cx, 212.0, "细胞阵地", 62, _time)
	UI.draw_spaced_center(self, cx, 252.0, "CELL DEFENSE · 微观免疫塔防", 16, Color(0.62, 0.94, 1.0, 0.96), 2.2)
	var ly: float = 278.0
	draw_line(Vector2(cx - 80.0, ly), Vector2(cx - 8.0, ly), _a(pal.accent, 0.10), 1.4, true)
	draw_line(Vector2(cx - 80.0, ly), Vector2(cx - 34.0, ly), _a(pal.accent, 0.48), 1.4, true)
	draw_line(Vector2(cx + 8.0, ly), Vector2(cx + 80.0, ly), _a(pal.accent, 0.10), 1.4, true)
	draw_line(Vector2(cx + 34.0, ly), Vector2(cx + 80.0, ly), _a(pal.accent, 0.48), 1.4, true)
	draw_colored_polygon(_ngon_points(Vector2(cx, ly), 4.2, 4, 0.0), _a(pal.accent, 0.90))

	# 2) 主操作区：260px 同宽居中（大主按钮 + 下方并排两枚 124×38 次按钮，间距 12）
	var rect: Rect2 = MENU_START_RECT
	var hovered: bool = _hover_id == "start"
	var pulse: float = 0.5 + 0.5 * sin(_time * 2.6)
	var state: String = _btn_state("start", hovered)
	var vr: Rect2 = _glass_button(rect, state, "primary", 14, pulse)
	var sc: Dictionary = UI.state_colors(state, "primary")
	_draw_text_fit_center(vr.position.x + vr.size.x * 0.5, vr.position.y + vr.size.y * 0.5 + 24.0 * 0.35, "开始防御", 24, sc["text"], vr.size.x - 24.0, true)
	_draw_showcase_button(showcase_button_rect())
	_draw_codex_button(codex_button_rect())

	# 3) 最底部极淡单行摘要（y=596，alpha 0.50）
	_draw_text_fit_center(cx, 596.0, _current_config_summary(), 11, _a(pal.text_dim, 0.50), 760.0)


## v14c/v15：演武场入口按钮（星形图标 + 名称 + [G] 角标；青/紫荧光点缀）
func _draw_showcase_button(rect: Rect2) -> void:
	if rect.size.x <= 0.0:
		return
	var hovered: bool = _hover_id == "showcase_btn"
	var state: String = _btn_state("showcase_btn", hovered)
	var acc: Color = Color(0.72, 0.55, 1.0, 1.0)
	var cyan: Color = UI.C.cyan
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	_chip(vr, acc, false, hovered, hovered, 10)
	# 青/紫荧光点缀：左上角一丝青色微光
	draw_circle(Vector2(vr.position.x + 14.0, vr.position.y + 6.0), 1.6, _a(cyan, 0.85 if hovered else 0.55))
	var cy: float = vr.position.y + vr.size.y * 0.5
	var icol: Color = Color(0.97, 0.99, 1.0, 0.98) if not hovered else Color(1, 1, 1, 1)
	UI.draw_icon(self, "star", Vector2(vr.position.x + 17.0, cy), 13.0, UI.a(acc.lerp(cyan, 0.35).lerp(Color(1, 1, 1, 1), 0.25), 0.98))
	var hk: String = "[G]"
	var hkw: float = _text_w(hk, 9)
	var show_hk: bool = vr.size.x > 28.0 + _text_w("演武场", 11) + hkw + 18.0
	var label_w: float = vr.size.x - 28.0 - 8.0 - ((hkw + 6.0) if show_hk else 0.0)
	_draw_text_fit(Vector2(vr.position.x + 28.0, cy + 11.0 * 0.36), "演武场", 11, icol, maxf(30.0, label_w), true)
	if show_hk:
		_text_right(vr.end.x - 8.0, cy + 3.0, hk, 9, UI.a(cyan.lerp(acc, 0.45), 0.92), true)


## v7/v15：免疫手册入口按钮（书本图标 + 名称 + [H] 角标）
func _draw_codex_button(rect: Rect2) -> void:
	if rect.size.x <= 0.0:
		return
	var hovered: bool = _hover_id == "codex_btn"
	var state: String = _btn_state("codex_btn", hovered)
	var acc: Color = UI.C.cyan
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	_chip(vr, acc, false, hovered, hovered, 10)
	var cy: float = vr.position.y + vr.size.y * 0.5
	var icol: Color = Color(0.96, 0.99, 1.0, 0.98) if not hovered else Color(1, 1, 1, 1)
	UI.draw_icon(self, "book", Vector2(vr.position.x + 17.0, cy), 14.0, UI.a(acc.lerp(Color(1, 1, 1, 1), 0.25), 0.98))
	var hk: String = "[H]"
	var hkw: float = _text_w(hk, 9)
	var show_hk: bool = vr.size.x > 28.0 + _text_w("免疫手册", 11) + hkw + 18.0
	var label_w: float = vr.size.x - 28.0 - 8.0 - ((hkw + 6.0) if show_hk else 0.0)
	_draw_text_fit(Vector2(vr.position.x + 28.0, cy + 11.0 * 0.36), "免疫手册", 11, icol, maxf(30.0, label_w), true)
	if show_hk:
		_text_right(vr.end.x - 8.0, cy + 3.0, hk, 9, UI.a(acc, 0.90), true)


## v15：备战配置弹窗（单图轮播 + 难度/模式两行紧凑槽 + 进入战场）
func _draw_menu_prep() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	var elapsed: float = _anim_elapsed("prep")
	var alpha: float = UI.appear_alpha(elapsed)
	_cur_alpha = alpha
	# 半透深蓝暗幕覆盖全屏（点击面板外空白关闭）
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y), Color(0.012, 0.018, 0.055, 0.72 * alpha))
	draw_set_transform(Vector2(0.0, UI.appear_slide(elapsed)))

	var p: Rect2 = PREP_PANEL_RECT
	_glass_panel(p, {"radius": 16, "level": 1, "accent": UI.C.cyan, "glow": true})
	# 顶部标题区（y=76..126）
	_text_center(cx, 110.0, "作战配置", 20, Color(0.94, 0.98, 1.0), true)
	var cr: Rect2 = PREP_CLOSE_RECT
	var c_hov: bool = _hover_id == "prep_close"
	var c_state: String = _btn_state("prep_close", c_hov)
	var cvr: Rect2 = cr
	if c_state == "pressed":
		cvr.position.y += UI.PRESS_SINK
	_chip(cvr, UI.C.red, false, c_hov, c_hov, 8)
	UI.draw_icon(self, "cross", cvr.get_center(), 10.0, Color(1.0, 0.86, 0.88, 0.98) if c_hov else Color(0.92, 0.95, 1.0, 0.92))
	draw_line(Vector2(p.position.x + 24.0, 126.0), Vector2(p.end.x - 24.0, 126.0), _a(UI.C.border, 0.32), 1.0)

	# 单图轮播展示区（y=136..356）
	var cur_idx: int = _current_map_index()
	var map: Dictionary = _current_map()
	var acc: Color = map.get("accent", pal.accent)
	_draw_prep_arrow(PREP_PREV_RECT, "prep_prev", -1, acc)
	_draw_prep_arrow(PREP_NEXT_RECT, "prep_next", 1, acc)
	_draw_prep_map_card(map, acc, cur_idx)
	# 4 个圆点指示器（y=348）
	for i in range(Data.MAPS.size()):
		var dr: Rect2 = map_dot_rect(i)
		if dr.size.x <= 0.0:
			continue
		var dot_hov: bool = _hover_id == ("map_dot_%d" % i)
		var dot_sel: bool = i == cur_idx
		var dot_acc: Color = Data.MAPS[i].get("accent", pal.accent) if i != cur_idx else acc
		if dot_sel:
			_chip(dr, dot_acc, true, true, true, 5)
		else:
			var rr: float = 4.0 if not dot_hov else 4.8
			draw_circle(dr.get_center(), rr + 2.5, _a(dot_acc, 0.16 if dot_hov else 0.08))
			draw_circle(dr.get_center(), rr, _a(dot_acc, 0.85 if dot_hov else 0.42))

	# 难度与模式两行紧凑配置区（子槽 Rect2(284,372,584,92)）
	_draw_prep_config_slot(pal)

	# 底部主按钮：进入战场（y=486..536）
	var srect: Rect2 = PREP_START_RECT
	var s_hov: bool = _hover_id == "prep_start"
	var s_pulse: float = 0.5 + 0.5 * sin(_time * 2.6)
	var s_state: String = _btn_state("prep_start", s_hov)
	var svr: Rect2 = _glass_button(srect, s_state, "primary", 13, s_pulse)
	var ssc: Dictionary = UI.state_colors(s_state, "primary")
	_draw_text_fit_center(svr.position.x + svr.size.x * 0.5, svr.position.y + svr.size.y * 0.5 + 22.0 * 0.35, "进入战场", 22, ssc["text"], svr.size.x - 24.0, true)

	draw_set_transform(Vector2.ZERO)
	_cur_alpha = 1.0


func _draw_prep_arrow(rect: Rect2, btn_id: String, dir: int, accent: Color) -> void:
	var hovered: bool = _hover_id == btn_id
	var state: String = _btn_state(btn_id, hovered)
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	_chip(vr, accent, false, hovered, hovered, 12)
	var cy: float = vr.position.y + vr.size.y * 0.5
	var mx: float = vr.position.x + vr.size.x * 0.5
	var ccol: Color = Color(0.97, 1.0, 1.0, 0.98) if hovered else Color(0.88, 0.95, 1.0, 0.90)
	var d: float = 5.5 * float(dir)
	draw_polyline(PackedVector2Array([
		Vector2(mx - d * 0.8, cy - 10.0),
		Vector2(mx + d * 0.8, cy),
		Vector2(mx - d * 0.8, cy + 10.0),
	]), ccol, 2.2, true)


func _draw_prep_map_card(map: Dictionary, acc: Color, idx: int) -> void:
	var pal: Dictionary = Data.PALETTE
	var card: Rect2 = PREP_MAP_CARD_RECT
	_glass_panel(card, {"radius": 14, "level": 0, "accent": acc, "glow": true})
	draw_style_box(_make_sb(Color(0, 0, 0, 0), _a(acc, 0.78), 14, 1), card)
	draw_rect(Rect2(card.position.x + 18.0, card.position.y, card.size.x - 36.0, 2.0), _a(acc, 0.75))

	# 左侧大预览图 216×174（圆角 10）
	var prev := Rect2(card.position.x + 14.0, card.position.y + 12.0, 216.0, 174.0)
	draw_style_box(_make_sb(Color(0.04, 0.05, 0.13, 0.95), _a(acc, 0.55), 10, 1), prev)
	var bg_tex: Texture2D = UI.map_bg_art(str(map.get("bg_style", map.get("id", ""))))
	var inner := prev.grow(-2.0)
	if bg_tex != null:
		_draw_tex_cover(bg_tex, inner, Color(1.18, 1.16, 1.24, 1.0))
		draw_rect(inner, Color(acc.r, acc.g, acc.b, 0.14))
		draw_circle(inner.position + inner.size * 0.5, inner.size.x * 0.40, _a(acc, 0.12))
		draw_rect(Rect2(inner.position.x, inner.position.y, inner.size.x, inner.size.y * 0.34), _a(acc, 0.12))
	else:
		var c_top: Color = acc.darkened(0.55)
		var c_bot: Color = Color(0.045, 0.05, 0.14)
		for si in range(8):
			var tt: float = float(si) / 7.0
			var cc: Color = c_top.lerp(c_bot, tt)
			draw_rect(Rect2(inner.position.x, inner.position.y + inner.size.y * tt, inner.size.x, inner.size.y / 7.0 + 1.0), _a(cc, 0.95))
		draw_circle(inner.position + Vector2(inner.size.x * 0.5, inner.size.y * 0.46), 26.0 + 2.0 * sin(_time * 1.6 + float(idx)), _a(acc, 0.30))
		draw_circle(inner.position + Vector2(inner.size.x * 0.5, inner.size.y * 0.46), 11.0, _a(acc, 0.72))
	UI.draw_top_highlight(self, prev, 10, 0.9)
	draw_style_box(_make_sb(Color(0, 0, 0, 0), _a(acc, 0.72), 10, 1), prev)

	# 右侧信息区
	var tx: float = prev.end.x + 18.0
	var right: float = card.end.x - 16.0
	var name_txt: String = str(map.get("name", ""))
	_draw_text_fit(Vector2(tx, card.position.y + 42.0), name_txt, 22, Color(0.96, 0.99, 1.0, 0.99), right - tx - 58.0, true)
	var diff: int = clampi(int(map.get("difficulty", 1)), 1, 3)
	var star_r: float = 5.6
	var star_gap: float = 15.0
	var star_y: float = card.position.y + 34.0
	for k in range(3):
		var sxc: float = right - star_r - float(2 - k) * star_gap
		var scol: Color = UI.C.gold if k < diff else UI.a(UI.C.text_dim, 0.28)
		_draw_star(Vector2(sxc, star_y), star_r, star_r * 0.45, scol)
	_draw_text_fit(Vector2(tx, card.position.y + 68.0), str(map.get("subtitle", "")), 12, Color(acc.r, acc.g, acc.b, 0.96), right - tx)
	draw_line(Vector2(tx, card.position.y + 80.0), Vector2(right, card.position.y + 80.0), _a(UI.C.border, 0.30), 1.0)
	var lines: Array = _wrap_text_lines(str(map.get("desc", "")), 11, right - tx, 2)
	for li in range(mini(2, lines.size())):
		_draw_text_fit(Vector2(tx, card.position.y + 100.0 + float(li) * 16.0), str(lines[li]), 11, Color(0.84, 0.90, 0.97, 0.94), right - tx)
	# 底部 1 行最高分状态
	var best: Dictionary = _get_best(str(map.get("id", "")), str(_current_difficulty().get("key", "normal")), _current_mode())
	var best_score: int = int(best.get("score", 0))
	var best_wave: int = int(best.get("wave", 0))
	var has_record: bool = best_score > 0 or best_wave > 0
	var by: float = card.end.y - 16.0
	if has_record:
		var btxt: String = "最高分 %s · 最佳波次 %d" % [_fmt_num(best_score), best_wave]
		_draw_star(Vector2(tx + 6.0, by - 4.0), 5.0, 2.3, UI.C.gold)
		_draw_text_fit(Vector2(tx + 16.0, by), btxt, 11, Color(1.0, 0.90, 0.62, 0.98), right - tx - 16.0, true)
	else:
		_draw_text_fit(Vector2(tx, by), "尚未通关 · 等待首胜", 11, _a(pal.text_dim, 0.82), right - tx)


func _draw_prep_config_slot(pal: Dictionary) -> void:
	var slot: Rect2 = PREP_CFG_SLOT_RECT
	_glass_panel(slot, {"radius": 12, "level": 0, "accent": UI.a(UI.C.border, 0.55), "glow": false, "shadow": false})
	# 行 1：难度（y=384）+ 同行说明
	_text_left_mid(300.0, PREP_DIFF_Y + 15.0, "难度", 12, _a(pal.text_dim, 0.95), true)
	var diff_idx: int = _current_difficulty_index()
	for i in range(Data.DIFFICULTIES.size()):
		var d: Dictionary = Data.DIFFICULTIES[i]
		var dr: Rect2 = difficulty_rect(i)
		var dh: bool = _hover_id == ("diff_%d" % i)
		var ds: bool = i == diff_idx
		_draw_toggle_button(dr, str(d.get("name", "")), dh, ds, UI.C.gold, pal, 12)
	var diff_def: Dictionary = Data.DIFFICULTIES[clampi(diff_idx, 0, Data.DIFFICULTIES.size() - 1)]
	_draw_text_fit(Vector2(620.0, PREP_DIFF_Y + 19.0), str(diff_def.get("desc", "")), 10, _a(pal.text_dim, 0.90), 238.0)
	# 行 2：模式（y=424）+ 同行说明
	_text_left_mid(300.0, PREP_MODE_Y + 15.0, "模式", 12, _a(pal.text_dim, 0.95), true)
	var mode_key: String = _current_mode()
	for i in range(Data.MODES.size()):
		var m: Dictionary = Data.MODES[i]
		var mr: Rect2 = mode_rect(i)
		var mh: bool = _hover_id == ("mode_%d" % i)
		var ms: bool = str(m.get("key", "")) == mode_key
		_draw_toggle_button(mr, str(m.get("name", "")), mh, ms, pal.accent, pal, 12)
	var mode_def: Dictionary = Data.MODES[clampi(_mode_index(mode_key), 0, Data.MODES.size() - 1)]
	_draw_text_fit(Vector2(586.0, PREP_MODE_Y + 19.0), str(mode_def.get("desc", "")), 10, _a(pal.text_dim, 0.90), 272.0)


func _draw_toggle_button(rect: Rect2, label: String, hovered: bool, selected: bool, sel_col: Color, pal: Dictionary, font_size: int = 12) -> void:
	UI.draw_segment(self, rect, selected, hovered, sel_col, 9, _cur_alpha)
	var tc: Color = Color(1.0, 1.0, 1.0, 1.0) if selected else (Color(0.92, 0.96, 1.0, 0.96) if hovered else UI.a(pal.text, 0.86))
	# v10：难度 / 模式按钮文字自适应缩放，左右留 ≥5px 内边距
	var fitted: Array = _fit_text(label, font_size, rect.size.x - 10.0)
	_text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, str(fitted[0]), int(fitted[1]), tc, selected or hovered)


# ── 暂停遮罩（继续 / 重新开始 / 返回标题）───────────────

func _draw_action_button(rect: Rect2, label: String, hovered: bool, primary: bool, font_size: int = 19, btn_id: String = "", icon_name: String = "") -> void:
	var state: String = _btn_state(btn_id, hovered)
	var variant: String = "primary" if primary else "default"
	var vr: Rect2 = _glass_button(rect, state, variant, 11)
	var sc: Dictionary = UI.state_colors(state, variant)
	var tc: Color = sc["text"]
	var cx: float = vr.position.x + vr.size.x * 0.5
	var cy: float = vr.position.y + vr.size.y * 0.5
	# v10：所有按钮文字统一走 _fit_text，保证左右内边距 ≥6px、不溢出按钮边框
	if icon_name != "":
		var icon_sz: float = clampf(float(vr.size.y) * 0.40, 14.0, 20.0)
		var fitted: Array = _fit_text(label, font_size, vr.size.x - icon_sz - 9.0 - 24.0)
		var ftxt: String = str(fitted[0])
		var ffs: int = int(fitted[1])
		var tw: float = _text_w(ftxt, ffs)
		var total_w: float = icon_sz + 9.0 + tw
		var x0: float = cx - total_w * 0.5
		UI.draw_icon(self, icon_name, Vector2(x0 + icon_sz * 0.5, cy), icon_sz, UI.a(tc, 0.95))
		_text_left_mid(x0 + icon_sz + 9.0, cy, ftxt, ffs, tc, true)
	else:
		var fitted2: Array = _fit_text(label, font_size, vr.size.x - 20.0)
		_text_center_mid(cx, cy, str(fitted2[0]), int(fitted2[1]), tc, true)


func _draw_pause_overlay() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y), Color(0.012, 0.020, 0.065, 0.66))
	_cur_alpha = _anim_alpha("pause")
	draw_set_transform(Vector2(0.0, _anim_slide("pause")))
	_glass_panel(PAUSE_PANEL_RECT, {"radius": 16, "level": 1, "accent": UI.C.cyan, "glow": true})
	var py: float = PAUSE_PANEL_RECT.position.y
	draw_style_box(_make_sb(_a(UI.C.cyan, 0.85), _a(UI.C.cyan, 0.0), 2, 0), Rect2(cx - 24, py + 14, 48, 3))
	# v10：顶部留白加大，右上角手册入口（y=134~162）与标题大字（基线 py+74）清晰分离
	UI.draw_icon(self, "pause", Vector2(cx - 70, py + 62), 18.0, UI.a(UI.C.cyan, 0.55))
	_text_center(cx, py + 74, "已暂停", UI.FONT_SIZE.panel_title + 10, Color(0.93, 0.98, 1.0), true)
	_text_center(cx, py + 98, "游戏已停止 · 随时可以继续", 12, UI.a(UI.C.text_sub, 0.92))
	_draw_codex_button(codex_button_rect())
	_draw_action_button(PAUSE_RESUME_RECT, "继续 (P)", _hover_id == "resume", true, 19, "resume", "play")
	_draw_action_button(PAUSE_RESTART_RECT, "重新开始", _hover_id == "pause_restart", false, 19, "pause_restart", "restart")
	_draw_action_button(PAUSE_BACK_RECT, "返回标题", _hover_id == "pause_back", false, 19, "pause_back", "home")
	# v7：分轨音量滑条
	_draw_volume_row(pause_music_slider_rect(), "背景音乐", music_volume, UI.C.cyan, "music", _pause_drag == "music")
	_draw_volume_row(pause_sfx_slider_rect(), "战斗音效", sfx_volume, UI.C.gold, "sfx", _pause_drag == "sfx")
	_draw_text_fit_center(cx, PAUSE_PANEL_RECT.end.y - 14.0, PAUSE_HOTKEY_HINT, 10, UI.a(UI.C.text_dim, 0.88), PAUSE_PANEL_RECT.size.x - 40.0)
	draw_set_transform(Vector2.ZERO)
	_cur_alpha = 1.0


## v7：一行暂停页音量滑条（左侧标签 + 轨道/填充/圆钮 + 右侧百分比）
func _draw_volume_row(rect: Rect2, label: String, value: float, accent: Color, slider_id: String, dragging: bool) -> void:
	var hovered: bool = _hover_id == slider_id or dragging
	var cy: float = rect.position.y + rect.size.y * 0.5
	var v: float = clampf(value, 0.0, 1.0)
	_text_left_mid(rect.position.x - 64.0, cy, label, 11, Color(0.86, 0.93, 1.0, 0.94), true)
	var track_h: float = 8.0
	var track := Rect2(rect.position.x, cy - track_h * 0.5, rect.size.x, track_h)
	draw_style_box(_make_sb(Color(0.03, 0.05, 0.13, 0.90 * _cur_alpha), Color(0.49, 0.60, 0.78, 0.32 * _cur_alpha), 4, 1, Color(0, 0, 0, 0.25 * _cur_alpha), 2, Vector2(0, 1)), track)
	if v > 0.001:
		var fill_w: float = maxf(track_h, track.size.x * v)
		var fill := Rect2(track.position.x, track.position.y + 1.0, fill_w, track.size.y - 2.0)
		draw_style_box(_make_sb(Color(accent.r, accent.g, accent.b, 0.30 * _cur_alpha), Color(0, 0, 0, 0), 3, 0, _a(accent, 0.22 + (0.16 if hovered else 0.0)), 6, Vector2(0, 0)), fill)
		draw_style_box(_make_sb(Color(accent.r, accent.g, accent.b, 0.88 * _cur_alpha), _a(accent.lerp(Color(1, 1, 1, 1), 0.35), 0.90), 3, 0), fill)
		if fill.size.y > 4.0:
			draw_line(Vector2(fill.position.x + 3.0, fill.position.y + 1.5), Vector2(fill.end.x - 3.0, fill.position.y + 1.5), Color(1, 1, 1, 0.30 * _cur_alpha), 1.0, true)
	var knob := Vector2(track.position.x + track.size.x * v, cy)
	var kr: float = 6.5 if hovered else 5.5
	draw_circle(knob, kr + 4.0, _a(accent, 0.16 + (0.14 if hovered else 0.0)))
	draw_circle(knob, kr, Color(0.96, 0.99, 1.0, 0.98 * _cur_alpha))
	draw_arc(knob, kr, 0.0, TAU, 24, _a(accent, 0.95), 1.8, true)
	var pct_txt: String = "%d%%" % int(round(v * 100.0))
	_text_right(rect.end.x + 46.0, cy + 4.0, pct_txt, 11, accent.lerp(Color(1, 1, 1, 1), 0.30 if hovered else 0.0), true)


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
		return tutorial_step == 1 and not menu_prep_open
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
	var accent: Color = UI.C.cyan
	var is_menu: bool = str(game.state) == "menu"
	_cur_alpha = _anim_alpha("tutorial")
	draw_set_transform(Vector2(0.0, _anim_slide("tutorial")))
	_glass_panel(p, {"radius": 12, "level": 1, "accent": accent, "glow": false})
	draw_rect(Rect2(p.position.x + 4.0, p.position.y + 10.0, 3.0, p.size.y - 20.0), _a(accent, 0.85))
	var step: int = clampi(tutorial_step, 1, 3)
	_text_bold(Vector2(p.position.x + 14.0, p.position.y + 21.0), "新手引导 %d/3" % step, 12, Color(0.90, 0.98, 1.0), 1)
	# 跳过按钮（只有它消费点击）
	var sr: Rect2 = tutorial_skip_rect()
	var hovered: bool = _hover_id == "tutorial_skip"
	var pressed: bool = _btn_state("tutorial_skip", hovered) == "pressed"
	_chip(sr, accent, false, hovered, hovered, 8)
	UI.draw_icon(self, "cross", Vector2(sr.position.x + 12.0, sr.position.y + sr.size.y * 0.5), 7.5, UI.a(accent, 0.95))
	_text_center_mid(sr.position.x + sr.size.x * 0.5 + 5.0, sr.position.y + sr.size.y * 0.5 + (1.0 if pressed else 0.0), "跳过引导", 9, Color(0.94, 0.98, 1.0), true)

	# 三个步骤小卡片：已完成（勾）/ 当前（高亮）/ 未到（压暗）
	var labels: Array = ["选战场", "放防御塔", "召唤开战"]
	var cards_y: float = p.position.y + 29.0
	var card_h: float = 22.0
	var gap: float = 5.0
	var card_w: float = (p.size.x - 24.0 - gap * 2.0) / 3.0
	for i in range(3):
		var cr := Rect2(p.position.x + 12.0 + float(i) * (card_w + gap), cards_y, card_w, card_h)
		var cnum: int = i + 1
		if cnum == step:
			_chip(cr, accent, true, false, true, 7)
		elif cnum < step:
			_chip(cr, UI.C.mint, false, false, false, 7)
		else:
			_chip(cr, pal.text_dim, false, false, false, 7)
		var icon_x: float = cr.position.x + 12.0
		var cy: float = cr.position.y + cr.size.y * 0.5
		if cnum < step:
			UI.draw_icon(self, "check", Vector2(icon_x, cy), 9.0, UI.C.mint)
		else:
			_text_center_mid(icon_x, cy, str(cnum), 9, Color(0.86, 0.95, 1.0, 0.95 if cnum <= step else 0.45), true)
		var label_col: Color = Color(1, 1, 1, 0.98) if cnum == step else (Color(0.82, 0.98, 0.90, 0.92) if cnum < step else UI.a(pal.text_dim, 0.60))
		_draw_text_fit(Vector2(cr.position.x + 22.0, cr.position.y + 15.0), str(labels[i]), 10, label_col, cr.size.x - 27.0, cnum == step)

	# 正文两行
	var lines: Array = _tutorial_text_lines(step)
	var ly: float = cards_y + card_h + 15.0
	for line in lines:
		_draw_text_fit(Vector2(p.position.x + 14.0, ly), str(line), 10, UI.a(pal.text, 0.96), p.size.x - 28.0)
		ly += 14.0
	if is_menu:
		_draw_text_fit(Vector2(p.position.x + 14.0, p.position.y + p.size.y - 9.0), "引导不挡操作 · 点击右上角可跳过", 9, UI.a(pal.text_dim, 0.72), p.size.x - 28.0)
	draw_set_transform(Vector2.ZERO)
	_cur_alpha = 1.0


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


## v7：结算页 MVP / 伤害构成的原始数据解析（兼容缺失字段的旧 mock）
func _result_mvp_raw(res: Dictionary, stats: Dictionary) -> Dictionary:
	var raw = res.get("mvp_tower", null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		return raw
	var sv = stats.get("mvp_tower", null)
	if sv is Dictionary and not (sv as Dictionary).is_empty():
		return sv
	return {}


## MVP 塔详报：{} 表示无；否则含 type/name/branch_name/level/damage/kills/label
func result_mvp_info(res: Dictionary, stats: Dictionary) -> Dictionary:
	var raw: Dictionary = _result_mvp_raw(res, stats)
	if raw.is_empty():
		return {}
	var key: String = str(raw.get("type", ""))
	if not Data.TOWERS.has(key):
		for k in ["type_key", "key", "kind"]:
			if raw.has(k) and Data.TOWERS.has(str(raw[k])):
				key = str(raw[k])
				break
	var def: Dictionary = Data.TOWERS.get(key, {})
	var nm: String = str(def.get("name", key))
	if nm == "":
		nm = "未知塔"
	var branch: String = str(raw.get("branch", ""))
	var branch_name: String = ""
	if branch != "":
		var bdef: Dictionary = Data.tower_branch(key, branch) if Data.TOWERS.has(key) else {}
		branch_name = str(bdef.get("name", branch)) if not bdef.is_empty() else branch
	var level: int = clampi(int(raw.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
	var label: String = nm
	if branch_name != "":
		label += "·" + branch_name
	label += " Lv.%d" % level
	return {
		"type": key, "name": nm, "branch": branch, "branch_name": branch_name,
		"level": level, "damage": float(raw.get("damage", 0.0)), "kills": int(raw.get("kills", 0)),
		"label": label,
	}


func _compare_damage_rows(a, b) -> bool:
	var da: float = float(a.get("damage", 0.0))
	var db: float = float(b.get("damage", 0.0))
	if absf(da - db) > 0.0001:
		return da > db
	return Data.TOWER_ORDER.find(str(a.get("key", ""))) < Data.TOWER_ORDER.find(str(b.get("key", "")))


## 伤害构成行（按伤害降序；res.damage_by_tower 为空时回退 stats.damage_by_tower）
func result_damage_rows(res: Dictionary, stats: Dictionary) -> Array:
	var dbt: Dictionary = {}
	var raw = res.get("damage_by_tower", null)
	if raw is Dictionary and not (raw as Dictionary).is_empty():
		dbt = raw
	else:
		var sv = stats.get("damage_by_tower", null)
		if sv is Dictionary:
			dbt = sv
	var rows: Array = []
	var total: float = 0.0
	for k in dbt.keys():
		var val = dbt[k]
		var dmg: float = 0.0
		if val is float or val is int:
			dmg = maxf(0.0, float(val))
		if dmg <= 0.0:
			continue
		var key: String = str(k)
		var def: Dictionary = Data.TOWERS.get(key, {})
		var nm: String = str(def.get("name", key))
		var col: Color = def.get("color", UI.C.cyan)
		rows.append({"key": key, "name": nm, "color": col, "damage": dmg})
		total += dmg
	rows.sort_custom(Callable(self, "_compare_damage_rows"))
	for r in rows:
		r["pct"] = (float(r["damage"]) / total * 100.0) if total > 0.0 else 0.0
	return rows


## 结算页中部两个紧凑标签：每波成绩（默认原样）/ 伤害构成
func _draw_result_tabs(pal: Dictionary) -> void:
	var r0: Rect2 = result_tab_rect(0)
	var r1: Rect2 = result_tab_rect(1)
	var acc: Color = pal.accent
	var dmg_sel: bool = result_tab == "damage"
	var unsel_base: Color = Color(acc.r, acc.g, acc.b, 1.0).lerp(Color(1, 1, 1, 1), 0.62)
	# 每波成绩（默认选中）
	var sel0: bool = not dmg_sel
	var hov0: bool = _hover_id == "result_tab_0"
	_chip(r0, acc, sel0, hov0, sel0, 8)
	var c0: Color = Color(0.97, 1.0, 1.0, 0.98) if sel0 else unsel_base.lerp(Color(1, 1, 1, 1), 0.16 if hov0 else 0.0)
	_draw_text_fit_center(r0.position.x + r0.size.x * 0.5, r0.position.y + r0.size.y * 0.5 + 4.0, "每波成绩", 11, c0, r0.size.x - 16.0, sel0 or hov0)
	# 伤害构成
	var sel1: bool = dmg_sel
	var hov1: bool = _hover_id == "result_tab_1"
	_chip(r1, acc, sel1, hov1, sel1, 8)
	var c1: Color = Color(0.97, 1.0, 1.0, 0.98) if sel1 else unsel_base.lerp(Color(1, 1, 1, 1), 0.16 if hov1 else 0.0)
	_draw_text_fit_center(r1.position.x + r1.size.x * 0.5, r1.position.y + r1.size.y * 0.5 + 4.0, "伤害构成", 11, c1, r1.size.x - 16.0, sel1 or hov1)


## 结算页「伤害构成」：144px 玻璃子容器内 —— MVP 详报行（y≈368）+ 最多 6 行塔种霓虹条形占比
func _draw_result_damage_section(cx: float, res: Dictionary, stats: Dictionary, pal: Dictionary) -> void:
	var mid: Rect2 = RESULT_MID_RECT
	var rows: Array = result_damage_rows(res, stats)
	var mvp: Dictionary = result_mvp_info(res, stats)
	# 顶部栏右侧简洁说明（与左侧两个 tab 同一行）
	var nf: Array = _fit_text("按伤害降序", 9, 140.0)
	_text_right(mid.end.x - 12.0, 347.0, str(nf[0]), int(nf[1]), _a(pal.text_dim, 0.85))
	# MVP 详报行（y≈368）
	var has_mvp: bool = not mvp.is_empty()
	var mvp_txt: String = "MVP：%s 造成 %s 伤害 / %d 击杀" % [str(mvp["label"]), format_damage_value(float(mvp["damage"])), int(mvp["kills"])] if has_mvp else "MVP：暂无"
	UI.draw_icon(self, "crown", Vector2(mid.position.x + 20.0, 365.0), 11.0, UI.a(UI.C.gold, 0.95 if has_mvp else 0.42))
	_draw_text_fit(Vector2(mid.position.x + 30.0, 369.0), mvp_txt, 10, Color(1.0, 0.88, 0.56, 0.96) if has_mvp else _a(pal.text_dim, 0.85), mid.size.x - 42.0, has_mvp)
	if rows.is_empty():
		_text_center(cx, 416.0, "本局尚未产生伤害记录", 10, _a(pal.text_dim, 0.78))
		return
	var max_n: int = mini(rows.size(), 6)
	var row_h: float = 12.0
	var row_gap: float = 2.0
	var rows_y0: float = 380.0
	var track_x0: float = mid.position.x + 124.0
	var track_w: float = 208.0
	var pct_right: float = mid.position.x + 384.0
	var dmg_right: float = mid.end.x - 12.0
	var max_dmg: float = maxf(0.001, float(rows[0]["damage"]))
	for i in range(max_n):
		var r: Dictionary = rows[i]
		var row_top: float = rows_y0 + float(i) * (row_h + row_gap)
		var cy: float = row_top + row_h * 0.5
		var col: Color = r["color"]
		var dmg: float = float(r["damage"])
		var pct: float = float(r["pct"])
		# 塔色点 + 塔名
		draw_circle(Vector2(mid.position.x + 18.0, cy), 4.0, _a(col, 0.24))
		draw_circle(Vector2(mid.position.x + 18.0, cy), 2.5, col)
		_draw_text_fit(Vector2(mid.position.x + 28.0, cy + 3.5), str(r["name"]), 10, Color(0.90, 0.95, 1.0, 0.95), 88.0, true)
		# 进度条轨道 + 霓虹填充
		var track := Rect2(track_x0, cy - 4.0, track_w, 8.0)
		draw_style_box(_make_sb(Color(0.03, 0.05, 0.13, 0.86 * _cur_alpha), Color(0.49, 0.60, 0.78, 0.24 * _cur_alpha), 4, 1), track)
		var ratio: float = clampf(dmg / max_dmg, 0.0, 1.0)
		var fill_w: float = maxf(4.0, (track_w - 2.0) * ratio)
		var fill := Rect2(track_x0 + 1.0, track.position.y + 1.0, fill_w, 6.0)
		draw_style_box(_make_sb(_a(col, 0.26), Color(0, 0, 0, 0), 3, 0, _a(col, 0.30), 7, Vector2(0, 0)), fill)
		draw_style_box(_make_sb(_a(col, 0.92), _a(col.lerp(Color(1, 1, 1, 1), 0.35), 0.95), 3, 0), fill)
		if fill.size.x > 8.0:
			draw_line(Vector2(fill.position.x + 2.5, fill.position.y + 1.5), Vector2(fill.end.x - 2.5, fill.position.y + 1.5), Color(1, 1, 1, 0.32 * _cur_alpha), 1.0, true)
		# 百分比 + 格式化伤害
		_text_right(pct_right, cy + 3.5, "%d%%" % int(round(pct)), 9, Color(0.86, 0.93, 1.0, 0.92), true)
		_text_right(dmg_right, cy + 3.5, format_damage_value(dmg), 10, col.lerp(Color(1, 1, 1, 1), 0.35), true)


## 结算页「每波成绩」：144px 子容器内 —— 顶部栏 tab（332~354），变异圆点 369，柱条轨 379~433，波次数字 450
func _draw_result_wave_section(cx: float, log_arr: Array, is_endless: bool, pal: Dictionary) -> void:
	var mid: Rect2 = RESULT_MID_RECT
	var items: Array = _wave_log_window(log_arr, Data.TOTAL_WAVES)
	var total_count: int = 0
	for e in log_arr:
		if e is Dictionary:
			total_count += 1
	var note: String = ""
	if items.is_empty():
		note = "暂无每波记录"
	elif is_endless:
		note = "无尽 · 最近 %d 波（共 %d 波）· 顶部圆点=变异波" % [items.size(), total_count]
	else:
		note = "共 %d 波 · 顶部圆点=变异波" % total_count
	var nf: Array = _fit_text(note, 9, 296.0)
	_text_right(mid.end.x - 12.0, 347.0, str(nf[0]), int(nf[1]), _a(pal.text_dim, 0.90))
	if items.is_empty():
		_text_center(cx, 404.0, "打完一波后会在这里显示得分条", 10, _a(pal.text_dim, 0.72))
		return
	var max_score: int = 0
	for e in items:
		max_score = maxi(max_score, maxi(0, int(e.get("score", 0))))
	var n: int = items.size()
	var slot_w: float = 42.0 if n <= 12 else minf(42.0, (mid.size.x - 32.0) / float(n))
	var bar_w: float = 24.0 if n <= 12 else clampf(slot_w * 0.62, 12.0, 24.0)
	var total_w: float = float(n) * slot_w - (slot_w - bar_w)
	var x0: float = cx - total_w * 0.5
	var track_top: float = RESULT_WAVE_TRACK_TOP
	var track_h: float = RESULT_WAVE_TRACK_H
	var mark_y: float = RESULT_WAVE_MARKER_Y
	var label_y: float = RESULT_WAVE_LABEL_Y
	var bar_radius: int = 6 if bar_w >= 20.0 else 4
	var label_font: int = 9 if n <= 16 else 8
	for i in range(n):
		var e: Dictionary = items[i]
		var bx: float = x0 + float(i) * slot_w + (slot_w - bar_w) * 0.5
		var track := Rect2(bx, track_top, bar_w, track_h)
		UI.draw_chip(self, track, pal.accent, {"selected": false, "hovered": false, "alpha": _cur_alpha * 0.55, "radius": bar_radius, "bg_alpha": 0.10, "border_alpha": 0.30})
		var sc: int = maxi(0, int(e.get("score", 0)))
		var ratio: float = float(sc) / float(maxi(1, max_score))
		var bh: float = maxf(3.0, (track_h - 3.0) * ratio) if sc > 0 else 2.5
		var leaks: int = int(e.get("leaks", 0))
		var fill_col: Color = UI.C.gold if leaks <= 0 else Color(1.0, 0.58, 0.42)
		var fill := Rect2(bx + 1.5, track_top + track_h - 1.5 - bh, bar_w - 3.0, bh)
		draw_style_box(_make_sb(_a(fill_col, 0.90), _a(fill_col.lightened(0.30), 0.90), 3, 0, _a(fill_col, 0.20), 6, Vector2(0, 1)), fill)
		if fill.size.y > 5.0:
			draw_line(Vector2(fill.position.x + 3.0, fill.position.y + 1.5), Vector2(fill.end.x - 3.0, fill.position.y + 1.5), Color(1, 1, 1, 0.34), 1.0, true)
		var mkey: String = str(e.get("mutation", ""))
		var mdef: Dictionary = Data.mutation_def(mkey)
		if not mdef.is_empty():
			var mcol: Color = mdef.get("color", pal.accent)
			draw_circle(Vector2(bx + bar_w * 0.5, mark_y), 4.8, _a(mcol, 0.26))
			draw_circle(Vector2(bx + bar_w * 0.5, mark_y), 3.0, mcol)
			draw_circle(Vector2(bx + bar_w * 0.5 - 0.8, mark_y - 0.8), 1.0, Color(1, 1, 1, 0.65))
		var wnum: int = int(e.get("wave", i + 1))
		_text_center(bx + bar_w * 0.5, label_y, str(wnum), label_font, _a(pal.text_dim, 0.90))


func _draw_result(state: String) -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	_coverage_overlay(0.86, 0.72)
	_cur_alpha = _anim_alpha("result")
	draw_set_transform(Vector2(0.0, _anim_slide("result")))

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
		accent_col = UI.C.gold
	elif won:
		accent_col = UI.C.mint
	else:
		accent_col = UI.C.red
	var pr: Rect2 = RESULT_PANEL_RECT
	_glass_panel(pr, {"radius": 16, "level": 1, "accent": accent_col, "glow": true})
	var bar_col: Color = accent_col if (is_endless or not won) else UI.C.gold
	draw_style_box(_make_sb(_a(bar_col, 0.90), _a(bar_col, 0.0), 2, 0), Rect2(cx - 28.0, pr.position.y + 14.0, 56.0, 4.0))

	# ── 顶部标题区（y=86~168）：发光大标题 y≈134 + 副标题 y≈158 + 分割线 y≈170 ──
	var title: String = "无尽挑战结束" if is_endless else ("防线守住了！" if won else "器官失守…")
	var title_col: Color = Color(1.0, 0.88, 0.58) if is_endless else (Color(0.66, 1.0, 0.84) if won else Color(1.0, 0.52, 0.56))
	var font: Font = _ui_font()
	var title_size: int = 32
	var title_fit: Array = _fit_text(title, title_size, pr.size.x - 80.0)
	var title_txt: String = str(title_fit[0])
	title_size = int(title_fit[1])
	var tw: float = _text_w(title_txt, title_size)
	var title_x: float = cx - tw * 0.5
	var title_y: float = pr.position.y + 48.0
	draw_string_outline(font, Vector2(title_x, title_y), title_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 12, _a(title_col, 0.16))
	draw_string_outline(font, Vector2(title_x, title_y), title_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 5, _a(title_col, 0.30))
	_text_bold(Vector2(title_x, title_y), title_txt, title_size, title_col, 2)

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
	_draw_text_fit_center(cx, pr.position.y + 72.0, " · ".join(sub_parts), 13, UI.a(UI.C.text_sub, 0.95), pr.size.x - 80.0)
	draw_line(Vector2(pr.position.x + 40.0, pr.position.y + 84.0), Vector2(pr.end.x - 40.0, pr.position.y + 84.0), _a(UI.C.border, 0.55), 1.0)

	# ── 得分 + 评级双玻璃卡（y=180~244，高 64）──
	var score_card: Rect2 = RESULT_SCORE_CARD_RECT
	_glass_panel(score_card, {"radius": 12, "level": 0, "accent": UI.C.gold, "glow": false})
	_text_left_mid(score_card.position.x + 14.0, score_card.position.y + 18.0, "得分", 10, UI.a(pal.text_dim, 0.95), true)
	var score_txt: String = _fmt_num(maxi(0, score))
	var score_size: int = 26
	if _text_w(score_txt, score_size) > score_card.size.x - 28.0:
		score_size = 22
	if _text_w(score_txt, score_size) > score_card.size.x - 28.0:
		score_size = 18
	_text_right(score_card.end.x - 14.0, score_card.position.y + 52.0, score_txt, score_size, Color(1.0, 0.88, 0.50), true)

	if new_record:
		# 新纪录内嵌得分卡右上角（不再挤在卡片和统计网格之间）
		var pulse: float = 0.5 + 0.5 * sin(_time * 5.0)
		var nr_label: String = "新纪录！"
		var nr_w: float = _text_w(nr_label, 10) + 18.0
		var nr_rect := Rect2(score_card.end.x - 10.0 - nr_w, score_card.position.y + 8.0, nr_w, 18.0)
		_chip(nr_rect, UI.C.gold, true, false, true, 9)
		_text_center_mid(nr_rect.position.x + nr_w * 0.5, nr_rect.position.y + 9.0, nr_label, 10, Color(1.0, 0.96, 0.78), true)
	else:
		if res.is_empty() and best_score <= 0 and best_wave <= 0:
			var fb: Dictionary = _get_best(str(map_cur.get("id", "")), str(diff_cur.get("key", "normal")), mode_cur)
			best_score = int(fb.get("score", 0))
			best_wave = int(fb.get("wave", 0))
		var best_line: String = ""
		if best_score > 0 or best_wave > 0:
			best_line = "最高分 %s · 最佳第 %d 波" % [_fmt_num(best_score), best_wave]
		else:
			best_line = "继续挑战最高分吧"
		var bf: Array = _fit_text(best_line, 10, score_card.size.x - 68.0)
		_text_right(score_card.end.x - 12.0, score_card.position.y + 22.0, str(bf[0]), int(bf[1]), _a(pal.text_dim, 0.95))

	var rating_card: Rect2 = RESULT_RATING_CARD_RECT
	_glass_panel(rating_card, {"radius": 12, "level": 0, "accent": UI.C.cyan, "glow": false})
	_text_left_mid(rating_card.position.x + 14.0, rating_card.position.y + 18.0, "评级", 10, UI.a(pal.text_dim, 0.95), true)
	var gcol: Color = _grade_color(grade)
	var badge_c := Vector2(rating_card.position.x + 38.0, rating_card.position.y + 38.0)
	var badge_r: float = 15.0
	draw_circle(badge_c, badge_r + 4.0, _a(gcol, 0.12))
	draw_circle(badge_c, badge_r, _a(gcol, 0.22))
	draw_arc(badge_c, badge_r, 0.0, TAU, 40, _a(gcol, 0.95), 2.2, true)
	var letter: String = grade if grade != "" else "-"
	_text_center_mid(badge_c.x, badge_c.y, letter, 20, gcol if grade != "" else _a(pal.text_dim, 0.80), true)
	for k in range(3):
		var sxc: float = rating_card.position.x + 88.0 + float(k) * 22.0
		var on: bool = k < stars
		if on:
			draw_circle(Vector2(sxc, rating_card.position.y + 38.0), 10.5, _a(UI.C.gold, 0.14))
		_draw_star(Vector2(sxc, rating_card.position.y + 38.0), 9.5, 4.2, UI.C.gold if on else _a(pal.text_dim, 0.26))

	# ── v11：1 排 4 张舒展大卡（y=256~312，各 124×56、间距 8）：到达波次 / 击杀·连击 / 用时·漏怪 / 本局 MVP ──
	var leaks: int = int(stats.get("leaks", 0))
	var wave_txt: String = ("%d 波" % wave_n) if is_endless else ("%d / %d" % [clampi(wave_n, 0, Data.TOTAL_WAVES), Data.TOTAL_WAVES])
	var kills_combo_txt: String = "%d / %d" % [int(stats.get("kills", 0)), max_combo_val]
	var time_leak_txt: String = "%s / %d" % [time_txt, leaks]
	var stat_cards: Array = [
		["到达波次", wave_txt, pal.text, UI.C.cyan],
		["击杀 / 最高连击", kills_combo_txt, pal.text, UI.C.mint],
		["用时 / 漏怪", time_leak_txt, pal.danger if leaks > 0 else pal.text, UI.C.red if leaks > 0 else UI.C.cyan],
	]
	var grid: Rect2 = RESULT_STATS_GRID_RECT
	var grid_x0: float = grid.position.x
	var col_w: float = (grid.size.x - 3.0 * 8.0) / 4.0
	var card_h: float = grid.size.y
	for col_i in range(4):
		var card := Rect2(grid_x0 + float(col_i) * (col_w + 8.0), grid.position.y, col_w, card_h)
		if col_i < stat_cards.size():
			var item: Array = stat_cards[col_i]
			var item_acc: Color = item[3]
			_glass_panel(card, {"radius": 10, "level": 0, "accent": UI.a(item_acc, 0.7), "glow": false})
			_text_left_mid(card.position.x + 11.0, card.position.y + 15.0, str(item[0]), 10, UI.a(pal.text_dim, 0.94), true)
			var vfit: Array = _fit_text(str(item[1]), 17, card.size.x - 22.0)
			_text_right(card.end.x - 11.0, card.position.y + 44.0, str(vfit[0]), int(vfit[1]), item[2], true)
		else:
			# 本局 MVP 卡：皇冠 + 塔名 + 累计伤害（无 MVP 时显示暂无）
			var mvp_info: Dictionary = result_mvp_info(res, stats)
			if not mvp_info.is_empty():
				_glass_panel(card, {"radius": 10, "level": 0, "accent": UI.a(UI.C.gold, 0.95), "glow": true})
				_text_left_mid(card.position.x + 11.0, card.position.y + 15.0, "本局 MVP", 10, UI.a(UI.C.gold, 0.92), true)
				UI.draw_icon(self, "crown", Vector2(card.position.x + 16.5, card.position.y + 31.0), 11.0, UI.a(UI.C.gold, 0.98))
				_draw_text_fit(Vector2(card.position.x + 26.0, card.position.y + 35.5), str(mvp_info["name"]), 12, Color(1.0, 0.90, 0.62, 0.98), card.size.x - 36.0, true)
				_draw_text_fit(Vector2(card.position.x + 11.0, card.position.y + 49.5), "伤害 " + format_damage_value(float(mvp_info["damage"])), 10, Color(1.0, 0.88, 0.58, 0.92), card.size.x - 22.0)
			else:
				_glass_panel(card, {"radius": 10, "level": 0, "accent": UI.a(UI.C.gold, 0.45), "glow": false})
				_text_left_mid(card.position.x + 11.0, card.position.y + 15.0, "本局 MVP", 10, UI.a(pal.text_dim, 0.94), true)
				_text_left_mid(card.position.x + 11.0, card.position.y + 38.0, "暂无", 12, UI.a(pal.text_dim, 0.88))

	# ── 中部独立玻璃子容器（y=324~468，高 144）：每波成绩 / 伤害构成 ──
	var mid: Rect2 = RESULT_MID_RECT
	_glass_panel(mid, {"radius": 12, "level": 0, "accent": UI.a(accent_col, 0.55), "glow": false})
	_draw_result_tabs(pal)
	if result_tab == "damage":
		_draw_result_damage_section(cx, res, stats, pal)
	else:
		_draw_result_wave_section(cx, wave_log_arr, is_endless, pal)

	# ── v11：底部按钮区（y=484~528）—— 删除底部提示小字，快捷键直接写进按钮 ──
	_draw_action_button(RESULT_RESTART_RECT, "再来一局 (R)", _hover_id == "again", true, 19, "again", "restart")
	_draw_action_button(RESULT_MENU_RECT, "返回标题", _hover_id == "to_menu", false, 19, "to_menu", "home")
	draw_set_transform(Vector2.ZERO)
	_cur_alpha = 1.0


# ── v7：免疫手册 / 图鉴弹窗（标题页 & 暂停页入口 + H 键）──────────

func _draw_codex() -> void:
	var pal: Dictionary = Data.PALETTE
	_cur_alpha = 1.0
	draw_set_transform(Vector2.ZERO)
	# 全屏遮罩（点击面板外关闭）
	draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y), Color(0.012, 0.020, 0.055, 0.82))
	var p: Rect2 = codex_panel_rect()
	_glass_panel(p, {"radius": 16, "level": 1, "accent": UI.C.cyan, "glow": true})
	# 顶部标题栏
	var hx: float = p.position.x + 24.0
	UI.draw_icon(self, "book", Vector2(hx + 8.0, p.position.y + 30.0), 18.0, UI.a(UI.C.cyan, 0.95))
	_text_bold(Vector2(hx + 24.0, p.position.y + 37.0), "免疫手册", 20, Color(0.94, 0.98, 1.0), 1)
	_text(Vector2(hx + 124.0, p.position.y + 36.0), "MICRO IMMUNE CODEX", 9, UI.a(UI.C.cyan, 0.62))
	# 关闭按钮 [×]
	var cr: Rect2 = codex_close_rect()
	var c_hov: bool = _hover_id == "codex_close"
	var c_state: String = _btn_state("codex_close", c_hov)
	var cvr: Rect2 = cr
	if c_state == "pressed":
		cvr.position.y += UI.PRESS_SINK
	_chip(cvr, UI.C.red, false, c_hov, c_hov, 8)
	UI.draw_icon(self, "cross", Vector2(cvr.position.x + cvr.size.x * 0.5, cvr.position.y + cvr.size.y * 0.5), 10.0, Color(1.0, 0.86, 0.88, 0.98) if c_hov else Color(0.92, 0.95, 1.0, 0.92))
	draw_line(Vector2(p.position.x + 20.0, p.position.y + 46.0), Vector2(p.end.x - 20.0, p.position.y + 46.0), _a(UI.C.border, 0.35), 1.0)
	# 3 个标签
	for i in range(Data.CODEX_TABS.size()):
		var tab: Dictionary = Data.CODEX_TABS[i]
		var tkey: String = str(tab.get("key", ""))
		var trect: Rect2 = codex_tab_rect(i)
		var selected: bool = tkey == codex_tab
		var thov: bool = _hover_id == ("codex_tab_%d" % i)
		_chip(trect, UI.C.cyan, selected, thov, selected, 10)
		var tcol: Color = Color(0.97, 1.0, 1.0, 0.98) if selected else Color(0.78, 0.90, 1.0, 0.92 if thov else 0.78)
		_draw_text_fit_center(trect.position.x + trect.size.x * 0.5, trect.position.y + trect.size.y * 0.5 + 12.0 * 0.35, str(tab.get("name", tkey)), 12, tcol, trect.size.x - 20.0, selected or thov)
	# 内容区
	match codex_tab:
		"enemies":
			_draw_codex_enemies(pal)
		"mutations":
			_draw_codex_mutations(pal)
		_:
			_draw_codex_towers(pal)


func _codex_layout(p: Rect2, cols: int, rows: int) -> Dictionary:
	var x0: float = p.position.x + 24.0
	var y0: float = p.position.y + 96.0
	var w: float = p.size.x - 48.0
	var h: float = p.end.y - 12.0 - y0
	var gap: float = 10.0
	return {
		"x0": x0, "y0": y0, "gap": gap,
		"cw": (w - gap * float(cols - 1)) / float(cols),
		"ch": (h - gap * float(rows - 1)) / float(rows),
	}


func _codex_card(rect: Rect2, accent: Color) -> void:
	_glass_panel(rect, {"radius": 10, "level": 0, "accent": UI.a(accent, 0.72), "glow": false})
	draw_style_box(_make_sb(_a(accent, 0.85), _a(accent, 0.0), 2, 0), Rect2(rect.position.x + 4.0, rect.position.y + 12.0, 3.0, rect.size.y - 24.0))


func _draw_codex_towers(pal: Dictionary) -> void:
	var p: Rect2 = codex_panel_rect()
	var lay: Dictionary = _codex_layout(p, 2, 3)
	for i in range(Data.TOWER_ORDER.size()):
		var key: String = Data.TOWER_ORDER[i]
		var def: Dictionary = Data.TOWERS.get(key, {})
		var card: Rect2 = Rect2(
			float(lay["x0"]) + float(i % 2) * (float(lay["cw"]) + float(lay["gap"])),
			float(lay["y0"]) + float(i / 2) * (float(lay["ch"]) + float(lay["gap"])),
			float(lay["cw"]), float(lay["ch"]))
		var tcol: Color = def.get("color", pal.accent)
		var acc: Color = def.get("accent", tcol)
		_codex_card(card, tcol)
		_draw_tower_avatar(Vector2(card.position.x + 34.0, card.position.y + 30.0), 15.0, key, 1.0, tcol)
		_draw_text_fit(Vector2(card.position.x + 58.0, card.position.y + 26.0), str(def.get("name", key)), 14, Color(0.96, 0.99, 1.0, 0.98), card.size.x - 58.0 - 64.0, true)
		_text_right(card.end.x - 12.0, card.position.y + 26.0, "%d 金" % int(def.get("cost", 0)), 11, UI.C.gold, true)
		_draw_text_fit(Vector2(card.position.x + 58.0, card.position.y + 44.0), str(def.get("desc", "")), 10, _a(pal.text_dim, 0.95), card.size.x - 58.0 - 12.0)
		_draw_text_fit(Vector2(card.position.x + 58.0, card.position.y + 60.0), _tower_special_text(def), 9, Color(acc.r, acc.g, acc.b, 0.95), card.size.x - 58.0 - 12.0)
		draw_line(Vector2(card.position.x + 12.0, card.position.y + 72.0), Vector2(card.end.x - 12.0, card.position.y + 72.0), _a(UI.C.border, 0.25), 1.0)
		var branches: Array = def.get("branches", [])
		for bi in range(mini(2, branches.size())):
			var b: Dictionary = branches[bi]
			var by: float = card.position.y + 91.0 + float(bi) * 21.0
			draw_circle(Vector2(card.position.x + 18.0, by - 3.5), 2.6, tcol)
			var line: String = "Lv.2「%s」：%s" % [str(b.get("name", b.get("key", ""))), str(b.get("desc", ""))]
			_draw_text_fit(Vector2(card.position.x + 26.0, by), line, 10, Color(0.86, 0.93, 1.0, 0.92), card.size.x - 38.0)


func _draw_codex_enemies(pal: Dictionary) -> void:
	var p: Rect2 = codex_panel_rect()
	var lay: Dictionary = _codex_layout(p, 3, 3)
	for i in range(Data.ENEMY_ORDER.size()):
		var kind: String = Data.ENEMY_ORDER[i]
		var def: Dictionary = Data.ENEMIES.get(kind, {})
		var card: Rect2 = Rect2(
			float(lay["x0"]) + float(i % 3) * (float(lay["cw"]) + float(lay["gap"])),
			float(lay["y0"]) + float(i / 3) * (float(lay["ch"]) + float(lay["gap"])),
			float(lay["cw"]), float(lay["ch"]))
		var col: Color = def.get("color", pal.danger)
		_codex_card(card, col)
		# v8：3D 高清敌人头像（透明精灵 + 圆形玻璃托底；缺图回退程序化徽章）
		_draw_enemy_avatar(Vector2(card.position.x + 28.0, card.position.y + 27.0), 15.0, kind, col)
		_draw_text_fit(Vector2(card.position.x + 50.0, card.position.y + 25.0), str(def.get("name", kind)), 14, Color(0.96, 0.99, 1.0, 0.98), card.size.x - 50.0 - 12.0, true)
		# 核心数值：血 / 速 /（盾）/ 赏金
		var sp: Array = ["血 %d" % int(round(float(def.get("hp", 0.0)))), "速 %d" % int(round(float(def.get("speed", 0.0))))]
		if float(def.get("shield", 0.0)) > 0.0:
			sp.append("盾 %d" % int(round(float(def.get("shield", 0.0)))))
		sp.append("赏 %d" % int(def.get("reward", 0)))
		_draw_text_fit(Vector2(card.position.x + 50.0, card.position.y + 43.0), " · ".join(sp), 10, _a(pal.text_dim, 0.95), card.size.x - 50.0 - 12.0)
		# 能力白话标签（复用 enemy_ability_tags）
		var tx: float = card.position.x + 12.0
		var ty: float = card.position.y + 53.0
		for tg in enemy_ability_tags(kind):
			var tag_txt: String = str(tg)
			var tag_w: float = _text_w(tag_txt, 9) + 14.0
			if tx + tag_w > card.end.x - 12.0:
				break
			var br := Rect2(tx, ty, tag_w, 17.0)
			_chip(br, col, false, false, false, 8)
			_text_center_mid(tx + tag_w * 0.5, ty + 8.5, tag_txt, 9, Color(col.r, col.g, col.b, 1.0).lerp(Color(1, 1, 1, 1), 0.62), true)
			tx += tag_w + 4.0
		draw_line(Vector2(card.position.x + 12.0, card.position.y + 76.0), Vector2(card.end.x - 12.0, card.position.y + 76.0), _a(UI.C.border, 0.22), 1.0)
		# 定位简评（最多 2 行）
		var lines: Array = _wrap_text_lines(Data.enemy_role_desc(kind), 9, card.size.x - 24.0, 2)
		for li in range(mini(2, lines.size())):
			_draw_text_fit(Vector2(card.position.x + 12.0, card.position.y + 92.0 + float(li) * 14.0), str(lines[li]), 9, Color(0.82, 0.89, 0.98, 0.92), card.size.x - 24.0)


func _draw_codex_mutations(pal: Dictionary) -> void:
	var p: Rect2 = codex_panel_rect()
	var lay: Dictionary = _codex_layout(p, 2, 3)
	for i in range(Data.MUTATION_ORDER.size()):
		var key: String = Data.MUTATION_ORDER[i]
		var mdef: Dictionary = Data.mutation_def(key)
		if mdef.is_empty():
			continue
		var card: Rect2 = Rect2(
			float(lay["x0"]) + float(i % 2) * (float(lay["cw"]) + float(lay["gap"])),
			float(lay["y0"]) + float(i / 2) * (float(lay["ch"]) + float(lay["gap"])),
			float(lay["cw"]), float(lay["ch"]))
		var col: Color = mdef.get("color", pal.accent)
		_codex_card(card, col)
		var mc := Vector2(card.position.x + 26.0, card.position.y + 27.0)
		draw_circle(mc, 12.0, _a(col, 0.20))
		draw_circle(mc, 7.5, _a(col, 0.95))
		draw_circle(mc + Vector2(-2.4, -2.4), 2.0, Color(1, 1, 1, 0.50))
		_draw_text_fit(Vector2(card.position.x + 48.0, card.position.y + 26.0), str(mdef.get("name", key)), 14, Color(0.96, 0.99, 1.0, 0.98), card.size.x - 48.0 - 150.0, true)
		_text_right(card.end.x - 12.0, card.position.y + 26.0, str(mdef.get("short", "")), 11, col.lerp(Color(1, 1, 1, 1), 0.35), true)
		# 详细规则（最多 2 行）
		var dlines: Array = _wrap_text_lines(str(mdef.get("desc", "")), 10, card.size.x - 24.0, 2)
		for li in range(mini(2, dlines.size())):
			_draw_text_fit(Vector2(card.position.x + 12.0, card.position.y + 54.0 + float(li) * 15.0), str(dlines[li]), 10, Color(0.86, 0.92, 1.0, 0.94), card.size.x - 24.0)
		# 应对提示（薄荷绿）
		var ccol: Color = Color(0.42, 0.94, 0.78, 0.96)
		draw_circle(Vector2(card.position.x + 18.0, card.position.y + 92.0), 3.0, _a(ccol, 0.85))
		var ctxt: String = "应对：" + str(mdef.get("counter", ""))
		var clines: Array = _wrap_text_lines(ctxt, 9, card.size.x - 42.0, 2)
		for li in range(mini(2, clines.size())):
			_draw_text_fit(Vector2(card.position.x + 27.0, card.position.y + 95.0 + float(li) * 14.0), str(clines[li]), 9, ccol, card.size.x - 39.0)
