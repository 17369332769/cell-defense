extends RefCounted
## 细胞阵地 v5 —— 全局数据聚合门面（布局、规则数值、音频/连击/绕行、设计令牌、共享工具函数）。
## 具体领域配置表拆分在 scripts/data/：towers.gd（防御塔）/ enemies.gd（病原体/Boss 变体/变异）/
## maps.gd（地图/难度/模式）/ waves.gd（波次/无尽/变异抽取），全部同名透传，外部 `Data.XXX` 零改动。
## 用法：const Data := preload("res://scripts/data.gd")，然后 Data.XXX / Data.静态函数(...)。
# 设计令牌：Data.UI_THEME.C（颜色）/ Data.UI_THEME.FONT_SIZE / SPACE / RADIUS / state_colors() / draw_panel() / art_tex() 等。
## 玩法：迷宫塔防 —— 空地上自由放塔，地面敌人沿当前最短路线绕开塔走向出口器官；放塔/卖塔实时改道；
## 飞行敌人（flying）不受迷宫影响，从入口直飞出口。

const TowersData := preload("res://scripts/data/towers.gd")
const EnemiesData := preload("res://scripts/data/enemies.gd")
const MapsData := preload("res://scripts/data/maps.gd")
const WavesData := preload("res://scripts/data/waves.gd")
const SkillsData := preload("res://scripts/data/skills.gd")

# ── 布局（26×11 格网）──────────────────────────────────
const VIEW_SIZE := Vector2(1152, 648)
const GRID := 44.0
const GRID_COLS := 26
const GRID_ROWS := 11
const FIELD_ORIGIN := Vector2(4.0, 66.0)    # 格网左上角（第 0 列 / 第 0 行格子的左上角）
const TOP_BAR_HEIGHT := 56.0
const BUILD_BAR_HEIGHT := 88.0
const FIELD_TOP := 56.0                     # 战场可见上边界（顶部 HUD 以下）
const FIELD_BOTTOM := 560.0                 # 战场可见下边界（底部建造栏以上）

# 格坐标 → 格子中心（世界/屏幕坐标）；中心范围 x: 26..1126，y: 88..528
static func cell_center(cell: Vector2i) -> Vector2:
	return Vector2(
		FIELD_ORIGIN.x + float(cell.x) * GRID + GRID * 0.5,
		FIELD_ORIGIN.y + float(cell.y) * GRID + GRID * 0.5
	)

# 格坐标 → 格子矩形
static func cell_rect(cell: Vector2i) -> Rect2:
	return Rect2(FIELD_ORIGIN.x + float(cell.x) * GRID, FIELD_ORIGIN.y + float(cell.y) * GRID, GRID, GRID)

static func cell_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < GRID_COLS and cell.y >= 0 and cell.y < GRID_ROWS

# 屏幕坐标 → 所在格坐标（地板除法，可能越界，用 cell_in_bounds 判）
static func pos_to_cell(pos: Vector2) -> Vector2i:
	return Vector2i(
		int(floor((pos.x - FIELD_ORIGIN.x) / GRID)),
		int(floor((pos.y - FIELD_ORIGIN.y) / GRID))
	)

# ── 规则数值 ──────────────────────────────────────────
const MAX_HEALTH := 20
const TOTAL_WAVES := 20
const AUTO_WAVE_DELAY := 4.0        # 清波后自动开始下一波的倒计时（秒）
const EARLY_CALL_BASE := 5          # 提前召唤奖励基础金币
const EARLY_CALL_PER_SEC := 2       # 提前召唤每剩余 1 秒额外奖励
const WAVE_CLEAR_BASE_BONUS := 20   # 清波奖励 = BASE + wave * PER_WAVE
const WAVE_CLEAR_PER_WAVE := 3
const ENEMY_SPEED_PER_WAVE := 0.012 # 每波敌人速度 +1.2%
const MAX_TOWER_LEVEL := 3
const SELL_REFUND_RATIO := 0.65     # 出售返还累计投入的比例
const DOT_TICK := 0.3               # 持续伤害（毒/灼烧/腐蚀池）每 0.3 秒结算一次
const DIAG_COST := 1.41421356       # 八向寻路对角步代价
const SCORE_PER_GOLD := 10          # 击杀得分 = 赏金 × 10
const SCORE_PER_WAVE := 150         # 清波得分 = 150 × 波次
const HIGHSCORES_PATH := "user://highscores.json"
# ── v7：音频分轨设置与免疫手册契约 ───────────────────────
const AUDIO_SETTINGS_PATH := "user://audio_settings.json"
const DEFAULT_MUSIC_VOLUME := 1.0
const DEFAULT_SFX_VOLUME := 1.0
const MUSIC_BOSS_NAME := "music_boss"
const CODEX_TABS := [
	{"key": "towers", "name": "免疫防塔"},
	{"key": "enemies", "name": "入侵病原体"},
	{"key": "mutations", "name": "病原体变异"},
]

# ── 防御塔（scripts/data/towers.gd）────────────────────
const TOWER_ORDER := TowersData.TOWER_ORDER
const TOWERS := TowersData.TOWERS
const TARGET_PRIORITIES: Array[String] = TowersData.TARGET_PRIORITIES
const TARGET_PRIORITY_NAMES := TowersData.TARGET_PRIORITY_NAMES
const TARGET_PRIORITY_DESCS := TowersData.TARGET_PRIORITY_DESCS
const TARGET_PRIORITY_COLORS := TowersData.TARGET_PRIORITY_COLORS

static func tower_branch(type_key: String, branch_key: String) -> Dictionary:
	return TowersData.tower_branch(type_key, branch_key)

static func tower_config(type_key: String, level: int, branch_key: String = "") -> Dictionary:
	return TowersData.tower_config(type_key, level, branch_key)

static func next_target_priority(current: String) -> String:
	return TowersData.next_target_priority(current)

static func target_priority_name(key: String) -> String:
	return TowersData.target_priority_name(key)

static func target_priority_desc(key: String) -> String:
	return TowersData.target_priority_desc(key)

static func target_priority_color(key: String) -> Color:
	return TowersData.target_priority_color(key)


# ── 病原体 / Boss 变体 / 变异（scripts/data/enemies.gd）──
const ENEMY_ORDER := EnemiesData.ENEMY_ORDER
const ENEMY_ROLE_DESCS := EnemiesData.ENEMY_ROLE_DESCS
const ENEMIES := EnemiesData.ENEMIES
const BOSS_VARIANT_ORDER: Array[String] = EnemiesData.BOSS_VARIANT_ORDER
const BOSS_VARIANTS := EnemiesData.BOSS_VARIANTS
const MUTATION_ORDER := EnemiesData.MUTATION_ORDER
const MUTATIONS := EnemiesData.MUTATIONS

static func enemy_role_desc(kind: String) -> String:
	return EnemiesData.enemy_role_desc(kind)

static func boss_variant_def(key: String) -> Dictionary:
	return EnemiesData.boss_variant_def(key)

static func boss_variant_for_wave(wave_number: int) -> Dictionary:
	return EnemiesData.boss_variant_for_wave(wave_number)

static func mutation_def(key: String) -> Dictionary:
	return EnemiesData.mutation_def(key)

static func mutation_applies(key: String, kind: String) -> bool:
	return EnemiesData.mutation_applies(key, kind)


# ── 地图 / 难度 / 模式（scripts/data/maps.gd）──────────
const DIFFICULTIES := MapsData.DIFFICULTIES
const MODES := MapsData.MODES
const MAPS := MapsData.MAPS

static func map_cell_blocked(map: Dictionary, cell: Vector2i) -> bool:
	return MapsData.map_cell_blocked(map, cell)

static func cell_is_wall(map: Dictionary, cell: Vector2i, tower_cells: Array, extra: Vector2i = Vector2i(-99, -99)) -> bool:
	return MapsData.cell_is_wall(map, cell, tower_cells, extra)


# ── 波次 / 无尽 / 变异抽取（scripts/data/waves.gd）─────
const WAVES := WavesData.WAVES
const ENDLESS_HP_GROWTH := WavesData.ENDLESS_HP_GROWTH
const ENDLESS_TEMPLATE_INDICES: Array[int] = WavesData.ENDLESS_TEMPLATE_INDICES
const ENDLESS_SHIELD_GROWTH := WavesData.ENDLESS_SHIELD_GROWTH
const MUTATION_START_WAVE := WavesData.MUTATION_START_WAVE
const MUTATION_SFX := WavesData.MUTATION_SFX

static func wave_def(wave_number: int) -> Dictionary:
	return WavesData.wave_def(wave_number)

static func _wave_base(wave_number: int) -> Dictionary:
	return WavesData._wave_base(wave_number)

static func mutation_for_wave(wave_number: int) -> String:
	return WavesData.mutation_for_wave(wave_number)

static func _pick_mutation(wave_number: int, wdef: Dictionary) -> String:
	return WavesData._pick_mutation(wave_number, wdef)


# ── 迷宫绕行金币加成 / 连击阶梯（v4 / v6 全局规则）──────
# 迷宫可见化：击杀金币加成 = clamp((绕行系数 - MIN_RATIO) * PER_RATIO, 0, MAX)
# 绕行系数 = 当前地面最短路长度（格）/ 入口→出口直线距离（格）。
const ROUTE_BONUS_MIN_RATIO := 1.10  # 绕行 <10% 不给加成
const ROUTE_BONUS_PER_RATIO := 0.35  # 每多绕 1 倍直线距离 +35% 击杀金币
const ROUTE_BONUS_MAX := 0.40        # 上限 +40%，防刷
# 连击：两次击杀间隔 ≤ COMBO_WINDOW 秒算连击（统计最高连击 max_combo）
const COMBO_WINDOW := 2.5

# 绕行系数 → 击杀金币加成比例（0..ROUTE_BONUS_MAX）。所有模块统一用这个函数。
static func route_gold_bonus_for_ratio(ratio: float) -> float:
	return clampf((ratio - ROUTE_BONUS_MIN_RATIO) * ROUTE_BONUS_PER_RATIO, 0.0, ROUTE_BONUS_MAX)

const COMBO_TIERS := [
	{"min": 20, "mult": 1.50, "label": "×1.5"},
	{"min": 10, "mult": 1.25, "label": "×1.25"},
	{"min": 5, "mult": 1.10, "label": "×1.1"},
]
const COMBO_MILESTONES: Array[int] = [5, 10, 20, 30, 50]
const COMBO_SFX := "combo"
const EXECUTE_SFX := "execute"
const HEAVY_HIT_THRESHOLD := 55.0   # 单次命中（含护盾吸收）>= 55 触发重击视觉反馈
const MAX_OVERLAP_POOLS := 3        # 同一点附近最多叠加 3 个腐蚀池，防止无限叠层刷伤
const POOL_OVERLAP_DIST := 32.0

static func combo_score_mult(c: int) -> float:
	for tier in COMBO_TIERS:
		if c >= int(tier["min"]):
			return float(tier["mult"])
	return 1.0

static func combo_tier_label(c: int) -> String:
	for tier in COMBO_TIERS:
		if c >= int(tier["min"]):
			return str(tier["label"])
	return ""

static func is_combo_milestone(c: int) -> bool:
	return COMBO_MILESTONES.has(c)

# ── 局内主动技能（Q / E）─────────────────────────────────
const SKILL_ORDER := SkillsData.SKILL_ORDER
const SKILLS := SkillsData.SKILLS

static func skill_def(key: String) -> Dictionary:
	return SkillsData.skill_def(key)


# ── v5：设计令牌入口（scripts/ui_theme.gd，方向 A · 显微荧光）──────
# 颜色 / 字号 / 间距 / 圆角 / 动效 / 按钮四态 / 玻璃面板绘制 / 矢量图标 / 素材安全加载都在 UI_THEME 里。
# ui.gd / renderer.gd 用 `const Theme := Data.UI_THEME` 即可访问；素材缺失时 art_tex() 返回 null，调用方回退。
const UI_THEME := preload("res://scripts/ui_theme.gd")

# ── 配色（v5：深靛蓝 / 暗紫组织 + 荧光染色 + 玻璃质感霓虹；与 UI_THEME.C 保持一致）──
const PALETTE := {
	"bg": Color(0.03137, 0.04706, 0.10980, 1.0),      # #080C1C 深靛蓝底
	"bg2": Color(0.04706, 0.07059, 0.18824, 1.0),    # #0C1230 暗蓝紫底
	"field": Color(0.03922, 0.06275, 0.15686, 1.0),  # 战场底（暗靛蓝）
	"grid": Color(0.30980, 0.89020, 0.87843, 0.07),  # 青色网格
	"path": Color(0.11765, 0.09412, 0.29020, 1.0),   # 深紫通道
	"path_edge": Color(0.56, 0.78, 0.98, 0.55),
	"path_glow": Color(0.42, 0.72, 1.0, 0.18),
	"organ": Color(1.0, 0.42, 0.55, 1.0),            # 品红器官
	"organ_glow": Color(1.0, 0.42, 0.56, 0.28),
	"panel": Color(0.05490, 0.08627, 0.20392, 0.82),      # 玻璃面板底 rgba(14,22,52,0.82)
	"panel_light": Color(0.09412, 0.14118, 0.31373, 0.78),
	"panel_border": Color(0.30980, 0.89020, 0.87843, 0.55), # 青色描边 #4FE3E0
	"text": Color(0.91765, 0.94902, 1.0, 1.0),       # #EAF2FF
	"text_dim": Color(0.62353, 0.69020, 0.81569, 1.0), # #9FB0D0
	"gold": Color(1.0, 0.78431, 0.34118, 1.0),       # #FFC857 琥珀金
	"health": Color(1.0, 0.36078, 0.54118, 1.0),     # #FF5C8A 品红
	"good": Color(0.23137, 0.90980, 0.69020, 1.0),   # #3BE8B0 薄荷绿
	"danger": Color(1.0, 0.30196, 0.36863, 1.0),     # #FF4D5E 危险红
	"accent": Color(0.30980, 0.89020, 0.87843, 1.0), # #4FE3E0 青
}
