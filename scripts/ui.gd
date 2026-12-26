extends Node2D
## 细胞阵地 v3 —— 界面层（顶部 HUD / 6 卡建造栏 / 塔详情与分支升级 / 标题页选图选难度选模式 / 暂停 / 结算 / 波次预告 / Boss 警告）
## 全部用 _draw() 程序化绘制，不依赖外部图片素材。
## 用法：main 设置 ui.game 后 add_child(ui)，并把 game.event 连到 on_event；
## 每帧读取 selected_build_type / selected_tower，鼠标点击先交给 handle_click(pos)。

const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")
const MenuViewScript := preload("res://scripts/ui/menu_view.gd")
const CodexViewScript := preload("res://scripts/ui/codex_view.gd")
const HudViewScript := preload("res://scripts/ui/hud_view.gd")
const OverlayViewScript := preload("res://scripts/ui/overlay_view.gd")
const PanelViewScript := preload("res://scripts/ui/panel_view.gd")

## 顶栏静音按钮点击时发出；main.gd 把它接到 audio.toggle_mute()（UI 不直接依赖音频模块）。
signal mute_requested
## v7：暂停页分轨音量滑条；main.gd 分别接到 audio.set_music_volume / set_sfx_volume。
signal music_volume_changed(value: float)
signal sfx_volume_changed(value: float)
## v14c：标题页「演武场」入口点击时发出；main.gd 接到 showcase.open()（UI 不直接依赖 showcase.gd）。
signal showcase_requested

# ── 布局常量（绘制与点击命中共用同一套，避免错位）──────
# v22：底部居中轻量悬浮 Dock（255..897，总宽 642×68）—— 2 枚技能方钮 | 6 张紧凑塔卡
const DOCK_RECT := Rect2(255, 572, 642, 68)
const CARD_SIZE := Vector2(78, 56)
const CARD_GAP := 5.0
const CARD_X0 := 394.0
const CARD_Y := 578.0
# v15 方案 A：极简主屏（单主按钮 + 两枚次按钮）+ 备战配置弹窗
const MENU_START_RECT := Rect2(446, 326, 260, 56)
const MAP_CARD_SIZE := Vector2(246, 110)   # 旧常量保留（外部可能引用），主屏不再画 4 图墙
const MAP_CARD_GAP := 12.0
const MAP_CARD_Y := 186.0
const MENU_SHOWCASE_RECT := Rect2(446, 398, 124, 38)
const MENU_CODEX_RECT := Rect2(582, 398, 124, 38)
const MENU_RESUME_RECT := Rect2(446, 450, 260, 42)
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
const PAUSE_PANEL_RECT := Rect2(376, 124, 400, 476)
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
const SELL_CONFIRM_DUR := 2.6     # v19：已开火/升级塔出售二次确认有效期（秒）
const PANEL_W := 280.0
const PANEL_H := 214.0
const MENU_HOTKEY_HINT := "左键放塔 · 1-6 选塔 · 空格 召唤 · F 倍速 · P 暂停 · H 免疫手册"
const PAUSE_HOTKEY_HINT := "P / Esc 继续 · F 倍速 · U/I 升级 · S 出售 · T 切目标 · H 手册"
const PREP_HOTKEY_HINT := "←/→ 切图 · ↑/↓ 难度 · Tab 模式 · Enter 出击 · Esc 关闭"

var game
var selected_build_type: String = "neutrophil"   # 当前待放置的塔类型 key（main 每帧读取）
var selected_tower: Dictionary = {}              # 当前选中的已放置塔（game.towers 里的同一引用）

var _time: float = 0.0
var _mouse_pos: Vector2 = Vector2.ZERO
var _hover_id: String = ""
var _cursor_pointing: bool = false
var _boss_warn_t: float = 0.0                    # Boss 警告横幅剩余显示时间（秒）
var _boss_warn_variant: String = ""              # v14b：当前警告横幅的 Boss 变体 key（"" = 旧版默认超级细菌）
var _banner_dismissed_wave: int = -1             # v16：本准备期手动点 × 收起预告条的波次（-1 = 未收起）
var _cur_alpha: float = 1.0                      # 面板入场淡入用的当前绘制透明度
var _panel_flags: Dictionary = {"selected": false, "pause": false, "result": false, "tutorial": false, "prep": false}
var _panel_anim_t: Dictionary = {"selected": 0.0, "pause": 0.0, "result": 0.0, "tutorial": 0.0, "prep": 0.0}
var _prev_selected_ref = null                    # 上一帧选中的塔引用（用于“选中已放塔”音效去抖）
var _press_id: String = ""                       # 正在播放按下动效的按钮 id
var _press_t: float = 0.0
var _sell_confirm_tid: int = -1                  # v19：待二次确认出售的塔 id
var _sell_confirm_t: float = 0.0                 # v19：出售二次确认剩余秒数
var _hovered_enemy: Dictionary = {}              # v19：战场悬停敌人实时查看（不拦截点击）
var damage_number_mode: String = "all"           # v19：伤害飘字模式 all | heavy | off
var damage_drawer_open: bool = false             # v19：局内实时伤害统计折叠面板开关
var prefs_path: String = "user://ui_prefs.json"  # v19：飘字/出波节奏本地偏好存档路径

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
var pause_menu_open: bool = false                # v17：设置/菜单弹窗是否打开（与战术暂停解耦）
var _paused_before_menu: bool = false            # v17：打开菜单弹窗前的战术暂停状态（点遮罩关闭时恢复）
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


var _sb_cache: Dictionary = {}
var _tw_ui_cache: Dictionary = {}
var _ui_font_cache: Font = null

# ── 拆分视图模块（Phase 2：scripts/ui/*）───────────────
var _menu_view
var _codex_view
var _hud_view
var _overlay_view
var _panel_view


func _init() -> void:
	_menu_view = MenuViewScript.new(self)
	_codex_view = CodexViewScript.new(self)
	_hud_view = HudViewScript.new(self)
	_overlay_view = OverlayViewScript.new(self)
	_panel_view = PanelViewScript.new(self)

func _ready() -> void:
	# 只在已绑定 game 时读取引导与偏好存档（独立 UI 实例 game==null 时不触碰 user:// 文件）
	if game != null:
		_overlay_view._ensure_tutorial_loaded()
		load_ui_prefs()


func _effective_prefs_path() -> String:
	if prefs_path == "":
		return ""
	if prefs_path == "user://ui_prefs.json":
		if game == null:
			return ""
		var hp = game.get("highscores_path")
		if hp != null and str(hp) != Data.HIGHSCORES_PATH:
			return ""
	return prefs_path


func load_ui_prefs() -> void:
	var p: String = _effective_prefs_path()
	if p == "" or not FileAccess.file_exists(p):
		return
	var f: FileAccess = FileAccess.open(p, FileAccess.READ)
	if f == null:
		return
	var txt: String = f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(txt) != OK or not (json.data is Dictionary):
		return
	var d: Dictionary = json.data
	var dm: String = str(d.get("damage_number_mode", "all"))
	if dm == "all" or dm == "heavy" or dm == "off":
		damage_number_mode = dm
	var wm: String = str(d.get("wave_auto_mode", "auto"))
	if (wm == "auto" or wm == "fast" or wm == "manual") and game != null and game.has_method("set_wave_auto_mode"):
		game.set_wave_auto_mode(wm)


func save_ui_prefs() -> void:
	var p: String = _effective_prefs_path()
	if p == "":
		return
	var wm: String = str(_menu_view._game_get("wave_auto_mode", "auto"))
	var payload: Dictionary = {
		"damage_number_mode": damage_number_mode,
		"wave_auto_mode": wm,
	}
	var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(payload))
	f.close()


func toggle_damage_drawer() -> void:
	damage_drawer_open = not damage_drawer_open
	_flash_press("damage_drawer_toggle")
	_sfx("panel_open" if damage_drawer_open else "panel_close")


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
	_sell_confirm_tid = -1
	_sell_confirm_t = 0.0
	_hovered_enemy = {}


## v22：顶部右侧悬浮控制簇 —— 召唤胶囊 756..924 + 倍速/暂停/伤害榜/静音/设置 紧凑排列（间距 4px）
func call_wave_rect() -> Rect2:
	return Rect2(756.0, 9.0, 168.0, 38.0)


## v22：倍速按钮 48×36（932..980）
func speed_rect() -> Rect2:
	return Rect2(932.0, 10.0, 48.0, UI.ICON_BUTTON_SIZE)


func pause_rect() -> Rect2:
	return Rect2(984.0, 10.0, UI.ICON_BUTTON_SIZE, UI.ICON_BUTTON_SIZE)


## v22：顶栏右上「伤害榜 [D]」迷你图标按钮（36×36，不再在底栏占大卡）
func damage_drawer_toggle_rect() -> Rect2:
	return Rect2(1024.0, 10.0, UI.ICON_BUTTON_SIZE, UI.ICON_BUTTON_SIZE)


func mute_rect() -> Rect2:
	return Rect2(1064.0, 10.0, UI.ICON_BUTTON_SIZE, UI.ICON_BUTTON_SIZE)


## v22：顶栏最右侧「菜单 / 设置」按钮（Esc）
func menu_button_rect() -> Rect2:
	return Rect2(1104.0, 10.0, UI.ICON_BUTTON_SIZE, UI.ICON_BUTTON_SIZE)


## v22：底部居中 Dock 左侧主动技能方钮（54×56，间距 6，彻底退出战场区域）
func skill_rect(index: int) -> Rect2:
	var i: int = clampi(index, 0, maxi(0, Data.SKILL_ORDER.size() - 1))
	return Rect2(265.0 + float(i) * 60.0, CARD_Y, 54.0, CARD_SIZE.y)


## v22：底部居中轻量悬浮 Dock 整体外框（测试与绘制共用）
func dock_rect() -> Rect2:
	return DOCK_RECT


## v22：展开态轻量化实时伤害浮层（紧贴右上控制簇下方、按实际有输出的塔行数自适应收缩）
func damage_drawer_rect() -> Rect2:
	var rows: int = _hud_view._damage_drawer_row_count() if _hud_view != null else 0
	var h: float = 72.0 if rows <= 0 else (38.0 + float(rows) * 20.0)
	var w: float = 218.0
	return Rect2(1140.0 - w, 54.0, w, h)


## v10：倍速按钮内「图标 + ×N」整体宽度（测试用；须严格小于 speed_rect().size.x - 6）
func icon_button_extra_width(extra_label: String) -> float:
	return ICON_BTN_EXTRA_ICON + ICON_BTN_EXTRA_GAP + _text_w(extra_label, ICON_BTN_EXTRA_FONT)


func card_rect(index: int) -> Rect2:
	return Rect2(CARD_X0 + float(index) * (CARD_SIZE.x + CARD_GAP), CARD_Y, CARD_SIZE.x, CARD_SIZE.y)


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


## v19：已选塔智能就近锚定悬浮面板（280×214）：默认贴在塔右侧（鼠标仅移 ~40px），
## 右边空间不足则自动翻到塔左侧；垂直居中于塔身并自动避开顶栏、建造栏与左下 Q/E 技能槽。
## 未选塔或测试 mock 无 pos 时，回退右上角默认位置 (860, 66, 280, 214)。
func selected_panel_rect() -> Rect2:
	var def_r := Rect2(Data.VIEW_SIZE.x - 292.0, Data.FIELD_TOP + 10.0, PANEL_W, PANEL_H)
	if selected_tower.is_empty():
		return def_r
	var p_v = selected_tower.get("pos", null)
	if not (p_v is Vector2):
		return def_r
	var tp: Vector2 = p_v
	var gap: float = 36.0
	var x: float = tp.x + gap
	if x + PANEL_W > Data.VIEW_SIZE.x - 10.0:
		x = tp.x - gap - PANEL_W
	x = clampf(x, 10.0, Data.VIEW_SIZE.x - 10.0 - PANEL_W)
	var y: float = tp.y - PANEL_H * 0.5
	var max_y: float = Data.FIELD_BOTTOM - 10.0 - PANEL_H
	y = clampf(y, Data.FIELD_TOP + 10.0, max_y)
	return Rect2(round(x), round(y), PANEL_W, PANEL_H)


## 1 级塔的两个分支按钮（左右并排，各 124×56，间距 8；自带分支定位标签，无需悬停即可看懂）
func selected_branch_rect(index: int) -> Rect2:
	var p: Rect2 = selected_panel_rect()
	var i: int = clampi(index, 0, 1)
	return Rect2(p.position.x + 12.0 + float(i) * 132.0, p.position.y + 104.0, 124.0, 56.0)


## v19：2 级塔升级按钮铺满面板内宽（256×52），消除右侧空白割裂
func selected_upgrade_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 106.0, p.size.x - 24.0, 52.0)


## 3 级塔的满级禁用标签（整行宽 256×52）
func selected_maxed_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 106.0, p.size.x - 24.0, 52.0)


## 出售 / 撤回按钮（右下方，108×32；预留宽度完整显示「确认出售 +xxx金」）
func selected_sell_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + p.size.x - 12.0 - 108.0, p.position.y + 170.0, 108.0, 32.0)


## v6/v19：索敌优先级切换胶囊（面板底行左侧，140×32；与出售按钮间距 8）
func selected_target_rect() -> Rect2:
	var p: Rect2 = selected_panel_rect()
	return Rect2(p.position.x + 12.0, p.position.y + 170.0, 140.0, 32.0)


## v22：实时连击轻量悬浮胶囊（紧随顶部左上状态胶囊右侧 y=13..43，不连击完全隐藏，0 遮挡战场）
func combo_badge_rect() -> Rect2:
	return Rect2(298.0, 13.0, 112.0, 30.0)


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


## v19：暂停页伤害飘字 / 出波节奏 3 段式切换按钮几何（不改动已有任何按钮/滑条矩形）
func pause_dmg_mode_rect(index: int) -> Rect2:
	var i: int = clampi(index, 0, 2)
	return Rect2(490.0 + float(i) * 78.0, 512.0, 72.0, 22.0)


func pause_wave_mode_rect(index: int) -> Rect2:
	var i: int = clampi(index, 0, 2)
	return Rect2(490.0 + float(i) * 78.0, 542.0, 72.0, 22.0)


func menu_resume_rect() -> Rect2:
	return MENU_RESUME_RECT


func menu_resume_clear_rect() -> Rect2:
	var r: Rect2 = MENU_RESUME_RECT
	return Rect2(r.end.x - 28.0, r.position.y + 8.0, 22.0, 26.0)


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
## v19：战斗中上移至 y=408..498，严格避开左下 Q/E 技能槽（y=512..554）
func tutorial_panel_rect() -> Rect2:
	if game != null and str(game.state) == "menu":
		return Rect2(16, 464, 316, 108)
	return Rect2(16, 408, 316, 90)


func tutorial_skip_rect() -> Rect2:
	var p: Rect2 = tutorial_panel_rect()
	return Rect2(p.position.x + p.size.x - 88.0, p.position.y + 8.0, 78.0, 22.0)


# ── v7：免疫手册与音量交互内部处理 ──────────────────────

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

func _a(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha * _cur_alpha)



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


func _ngon_points(center: Vector2, radius: float, sides: int, rotation: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		var ang: float = rotation + float(i) * TAU / float(sides)
		pts.append(center + Vector2(cos(ang), sin(ang)) * radius)
	return pts



# ── 视图转发方法（公共接口 / 测试接口薄转发）───────────
func Theme_style_lift(state: String) -> float:
	return _hud_view.Theme_style_lift(state)

func _anim_alpha(key: String) -> float:
	return _hud_view._anim_alpha(key)

func _anim_elapsed(key: String) -> float:
	return _hud_view._anim_elapsed(key)

func _anim_slide(key: String) -> float:
	return _hud_view._anim_slide(key)

func _back_to_menu() -> void:
	_menu_view._back_to_menu()

func _banner_ability_line(kinds: Array) -> String:
	return _overlay_view._banner_ability_line(kinds)

func _cfg_dmg_str(v: float) -> String:
	return _panel_view._cfg_dmg_str(v)

func _cmp_row(label: String, from_num: float, to_num: float, from_str: String, to_str: String) -> Dictionary:
	return _panel_view._cmp_row(label, from_num, to_num, from_str, to_str)

func _current_map_index() -> int:
	return _menu_view._current_map_index()

func _draw_enemy_avatar(center: Vector2, radius: float, kind: String, tint_col: Color = Color(0, 0, 0, 0)) -> void:
	_hud_view._draw_enemy_avatar(center, radius, kind, tint_col)

func _fmt_num(n: int) -> String:
	return _menu_view._fmt_num(n)

func _fmt_time(seconds: float) -> String:
	return _overlay_view._fmt_time(seconds)

func _get_best(map_id: String, diff_key: String, mode_key: String) -> Dictionary:
	return _menu_view._get_best(map_id, diff_key, mode_key)

func _input(event: InputEvent) -> void:
	_menu_view._input(event)

func _next_wave_preview() -> Dictionary:
	return _overlay_view._next_wave_preview()

func _process(delta: float) -> void:
	_menu_view._process(delta)

func _draw() -> void:
	_menu_view._draw()

func _ready_banner_height(pv: Dictionary) -> float:
	return _overlay_view._ready_banner_height(pv)

func _result_max_combo(res: Dictionary, stats: Dictionary) -> int:
	return _overlay_view._result_max_combo(res, stats)

func _result_time_seconds(res: Dictionary) -> float:
	return _overlay_view._result_time_seconds(res)

func _result_wave_log(res: Dictionary, stats: Dictionary) -> Array:
	return _overlay_view._result_wave_log(res, stats)

func _route_chip_rect() -> Rect2:
	return _hud_view._route_chip_rect()

func _shake_offset(control_id: String) -> float:
	return _hud_view._shake_offset(control_id)

func _tower_key(t: Dictionary) -> String:
	return _panel_view._tower_key(t)

func _tower_special_text(def: Dictionary) -> String:
	return _hud_view._tower_special_text(def)

func _tutorial_text_lines(step: int) -> Array:
	return _overlay_view._tutorial_text_lines(step)

func _tutorial_visible_for_state() -> bool:
	return _overlay_view._tutorial_visible_for_state()

func _upgrade_cost_for(t: Dictionary, key: String, branch_key: String, tier: int) -> int:
	return _panel_view._upgrade_cost_for(t, key, branch_key, tier)

func _wave_log_window(log_arr: Array, max_n: int = 12) -> Array:
	return _overlay_view._wave_log_window(log_arr, max_n)

func banner_enemy_layout(segs: Array, max_w: float = 492.0) -> Dictionary:
	return _overlay_view.banner_enemy_layout(segs, max_w)

func branch_badge_text(index: int) -> String:
	return _panel_view.branch_badge_text(index)

func branch_button_title(_index: int, name: String) -> String:
	return _panel_view.branch_button_title(_index, name)

func branch_hotkey_text(index: int) -> String:
	return _panel_view.branch_hotkey_text(index)

func combo_badge_text() -> String:
	return _hud_view.combo_badge_text()

func combo_badge_visible() -> bool:
	return _hud_view.combo_badge_visible()

func compact_compare_text(type_key: String, level: int, branch_key: String, target_branch: String, max_w: float = 114.0) -> String:
	return _panel_view.compact_compare_text(type_key, level, branch_key, target_branch, max_w)

func current_mutation_short_text() -> String:
	return _overlay_view.current_mutation_short_text()

func cycle_speed() -> void:
	_menu_view.cycle_speed()

func enemy_ability_tag(kind: String) -> String:
	return _overlay_view.enemy_ability_tag(kind)

func enemy_ability_tags(kind: String) -> Array:
	return _overlay_view.enemy_ability_tags(kind)

func format_damage_value(v: float) -> String:
	return _panel_view.format_damage_value(v)

func handle_click(pos: Vector2) -> bool:
	return _menu_view.handle_click(pos)

func handle_key_sell() -> void:
	_panel_view.handle_key_sell()

func handle_key_target_mode() -> void:
	_panel_view.handle_key_target_mode()

func handle_key_upgrade() -> void:
	_panel_view.handle_key_upgrade()

func handle_key_upgrade_right() -> void:
	_panel_view.handle_key_upgrade_right()

func handle_prep_key(keycode: int) -> bool:
	return _menu_view.handle_prep_key(keycode)

func hover_at(pos: Vector2) -> String:
	return _menu_view.hover_at(pos)

func is_over_ui(pos: Vector2) -> bool:
	return _menu_view.is_over_ui(pos)

func map_dot_rect(index: int) -> Rect2:
	return _menu_view.map_dot_rect(index)

func notify_insufficient_gold(target_id: String, missing_gold: int, anchor_pos: Vector2 = Vector2.ZERO) -> void:
	_hud_view.notify_insufficient_gold(target_id, missing_gold, anchor_pos)

func on_event(kind: String, data: Dictionary) -> void:
	_menu_view.on_event(kind, data)

func ready_banner_rect() -> Rect2:
	return _overlay_view.ready_banner_rect()

func ready_banner_visible() -> bool:
	return _overlay_view.ready_banner_visible()

func ready_banner_close_rect() -> Rect2:
	return _overlay_view.ready_banner_close_rect()

func boss_bar_rect() -> Rect2:
	return _overlay_view.boss_bar_rect()

func boss_bar_visible() -> bool:
	return _overlay_view.boss_bar_visible()

func dismiss_ready_banner() -> void:
	_menu_view.dismiss_ready_banner()

func request_restart() -> void:
	_menu_view.request_restart()

func reset_tutorial_for_test() -> void:
	_overlay_view.reset_tutorial_for_test()

func result_damage_rows(res: Dictionary, stats: Dictionary) -> Array:
	return _overlay_view.result_damage_rows(res, stats)

func result_mvp_info(res: Dictionary, stats: Dictionary) -> Dictionary:
	return _overlay_view.result_mvp_info(res, stats)

func route_bonus_text() -> String:
	return _hud_view.route_bonus_text()

func route_chip_visible() -> bool:
	return _hud_view.route_chip_visible()

func select_build(type_key: String) -> void:
	_menu_view.select_build(type_key)

func clear_build_selection() -> void:
	_menu_view.clear_build_selection()

func hovered_upgrade_preview() -> Dictionary:
	return _panel_view.hovered_upgrade_preview()

func is_sell_confirm_armed() -> bool:
	return _panel_view.is_sell_confirm_armed()

func sell_button_label(refund: int, is_fresh: bool = false, confirm_armed: bool = false) -> String:
	return _panel_view.sell_button_label(refund, is_fresh, confirm_armed)

func sell_hotkey_text() -> String:
	return _panel_view.sell_hotkey_text()

func skip_tutorial() -> void:
	_overlay_view.skip_tutorial()

func start_from_prep() -> void:
	_menu_view.start_from_prep()

func toggle_pause() -> void:
	_menu_view.toggle_pause()

func is_pause_menu_open() -> bool:
	return _menu_view.is_pause_menu_open()

func open_pause_menu() -> void:
	_menu_view.open_pause_menu()

func close_pause_menu(resume_game: bool = false) -> void:
	_menu_view.close_pause_menu(resume_game)

func toggle_pause_menu() -> void:
	_menu_view.toggle_pause_menu()

func trigger_skill(key: String) -> bool:
	return _menu_view.trigger_skill(key)

func top_icon_tooltip_rect(btn_id: String) -> Rect2:
	return _hud_view.top_icon_tooltip_rect(btn_id)

func top_icon_tooltip_text(btn_id: String) -> String:
	return _hud_view.top_icon_tooltip_text(btn_id)

func upgrade_button_label(cost: int) -> String:
	return _panel_view.upgrade_button_label(cost)

func upgrade_compare_rows(type_key: String, level: int, branch_key: String, target_branch: String) -> Array:
	return _panel_view.upgrade_compare_rows(type_key, level, branch_key, target_branch)

func upgrade_hotkey_text() -> String:
	return _panel_view.upgrade_hotkey_text()
