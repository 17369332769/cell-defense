extends RefCounted
## 细胞阵地 v5 —— 全局数据表（布局、地图、难度/模式、防御塔与分支、敌人能力、波次、配色）
## v5：配色更新为「显微荧光」方向，界面/渲染统一取 Data.UI_THEME（scripts/ui_theme.gd）里的设计令牌。
## 用法：const Data := preload("res://scripts/data.gd")，然后 Data.XXX / Data.静态函数(...)。
# 设计令牌：Data.UI_THEME.C（颜色）/ Data.UI_THEME.FONT_SIZE / SPACE / RADIUS / state_colors() / draw_panel() / art_tex() 等。
## 玩法：迷宫塔防 —— 空地上自由放塔，地面敌人沿当前最短路线绕开塔走向出口器官；放塔/卖塔实时改道；
## 飞行敌人（flying）不受迷宫影响，从入口直飞出口。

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
const ENEMY_ORDER := ["virus", "bacteria", "spore", "sprinter", "shield", "splitter", "aerosol", "phage", "boss"]
const CODEX_TABS := [
	{"key": "towers", "name": "免疫防塔"},
	{"key": "enemies", "name": "入侵病原体"},
	{"key": "mutations", "name": "病原体变异"},
]
const ENEMY_ROLE_DESCS := {
	"virus": "标准地面入侵者，均衡血速，受迷宫绕路影响。",
	"bacteria": "高血慢速肉盾，适合腐蚀池、虚弱与杀伤T集火。",
	"spore": "高速脆皮蜂群，数量密集，怕 NK 扇形与浆细胞扩散。",
	"sprinter": "周期冲刺提速，靠迷宫弯道与冰霜减速拦截。",
	"shield": "自带蓝色吸收护盾，破盾前免疫扣血，靠高频或高伤击穿。",
	"splitter": "死亡后分裂为多只孢子，注意提前留范围火力收尾。",
	"aerosol": "空中飞行单位，无视迷宫直飞出口，建议切「对空」拦截。",
	"phage": "重型飞行单位，血量厚且直飞器官，需要杀伤T/浆细胞防空。",
	"boss": "超级细菌首领：自带护盾、血量阈值召唤援军，残血狂暴加速。",
}

static func enemy_role_desc(kind: String) -> String:
	return str(ENEMY_ROLE_DESCS.get(kind, ""))

# ── 难度与模式 ────────────────────────────────────────
const DIFFICULTIES := [
	{
		"key": "easy", "name": "简单",
		"desc": "敌人血量 -15%，开局金币 +50",
		"hp_mult": 0.85, "reward_mult": 1.0, "gold_add": 50,
	},
	{
		"key": "normal", "name": "普通",
		"desc": "标准体验",
		"hp_mult": 1.0, "reward_mult": 1.0, "gold_add": 0,
	},
	{
		"key": "hard", "name": "困难",
		"desc": "敌人血量 +30%，赏金 +10%",
		"hp_mult": 1.30, "reward_mult": 1.10, "gold_add": 0,
	},
]

const MODES := [
	{"key": "normal", "name": "普通模式", "desc": "守住 20 波即胜利"},
	{"key": "endless", "name": "无尽模式", "desc": "无限波次，冲击最高分"},
]

# ── 地图（4 张，开局可选）──────────────────────────────
# entry / exit 为格坐标；blocked 为不可建造的障碍格；hp_mult 乘到敌人血量，gold_mult 乘到击杀赏金。
const MAPS := [
	{
		"id": "petri",
		"name": "培养皿",
		"subtitle": "入门 · 开阔场地",
		"desc": "视野开阔、路线最短，适合熟悉铺塔与绕路。",
		"difficulty": 1,
		"bg_style": "petri",
		"accent": Color(0.35, 0.85, 0.95, 1.0),
		"entry": Vector2i(0, 5),
		"exit": Vector2i(24, 5),
		"blocked": [
			Vector2i(7, 2), Vector2i(7, 8), Vector2i(17, 2), Vector2i(17, 8),
		],
		"start_gold": 150,
		"hp_mult": 1.0,
		"gold_mult": 1.0,
	},
	{
		"id": "vessel",
		"name": "血管迷宫",
		"subtitle": "进阶 · 曲折通道",
		"desc": "血栓把通道切成蛇形，善用天然弯道拉长敌人路线。",
		"difficulty": 2,
		"bg_style": "vessel",
		"accent": Color(1.0, 0.52, 0.58, 1.0),
		"entry": Vector2i(0, 1),
		"exit": Vector2i(24, 9),
		"blocked": [
			Vector2i(5, 0), Vector2i(5, 1), Vector2i(5, 2), Vector2i(5, 3),
			Vector2i(5, 4), Vector2i(5, 5), Vector2i(5, 6), Vector2i(5, 7),
			Vector2i(10, 3), Vector2i(10, 4), Vector2i(10, 5), Vector2i(10, 6),
			Vector2i(10, 7), Vector2i(10, 8), Vector2i(10, 9), Vector2i(10, 10),
			Vector2i(15, 0), Vector2i(15, 1), Vector2i(15, 2), Vector2i(15, 3),
			Vector2i(15, 4), Vector2i(15, 5), Vector2i(15, 6), Vector2i(15, 7),
			Vector2i(20, 3), Vector2i(20, 4), Vector2i(20, 5), Vector2i(20, 6),
			Vector2i(20, 7), Vector2i(20, 8), Vector2i(20, 9), Vector2i(20, 10),
		],
		"start_gold": 150,
		"hp_mult": 1.12,
		"gold_mult": 1.0,
	},
	{
		"id": "marrow",
		"name": "骨髓禁区",
		"subtitle": "困难 · 敌强我寡",
		"desc": "骨片密布、敌人更硬更快；只有真正的迷宫大师能守住。",
		"difficulty": 3,
		"bg_style": "marrow",
		"accent": Color(1.0, 0.80, 0.40, 1.0),
		"entry": Vector2i(1, 0),
		"exit": Vector2i(24, 10),
		"blocked": [
			Vector2i(7, 2), Vector2i(7, 3), Vector2i(7, 4), Vector2i(8, 2), Vector2i(8, 3), Vector2i(8, 4),
			Vector2i(17, 6), Vector2i(17, 7), Vector2i(17, 8), Vector2i(18, 6), Vector2i(18, 7), Vector2i(18, 8),
			Vector2i(12, 4), Vector2i(13, 4), Vector2i(12, 6), Vector2i(13, 6),
			Vector2i(3, 8), Vector2i(4, 8), Vector2i(21, 1), Vector2i(22, 1),
		],
		"start_gold": 150,
		"hp_mult": 1.25,
		"gold_mult": 1.1,
	},
	{
		"id": "lymph",
		"name": "淋巴结要塞",
		"subtitle": "极难 · 滤泡屏障",
		"desc": "滤泡屏障层层设卡，敌人更硬、赏金更高；长线迷宫的高手战场。",
		"difficulty": 3,
		"bg_style": "lymph",
		"accent": Color(0.42, 0.95, 0.66, 1.0),
		"entry": Vector2i(0, 0),
		"exit": Vector2i(24, 10),
		"blocked": [
			Vector2i(4, 0), Vector2i(4, 1), Vector2i(4, 2), Vector2i(4, 3),
			Vector2i(4, 4), Vector2i(4, 5), Vector2i(4, 6), Vector2i(4, 7),
			Vector2i(9, 3), Vector2i(9, 4), Vector2i(9, 5), Vector2i(9, 6),
			Vector2i(9, 7), Vector2i(9, 8), Vector2i(9, 9), Vector2i(9, 10),
			Vector2i(14, 0), Vector2i(14, 1), Vector2i(14, 2), Vector2i(14, 3),
			Vector2i(14, 4), Vector2i(14, 5), Vector2i(14, 6), Vector2i(14, 7),
			Vector2i(19, 3), Vector2i(19, 4), Vector2i(19, 5), Vector2i(19, 6),
			Vector2i(19, 7), Vector2i(19, 8), Vector2i(19, 9), Vector2i(19, 10),
			Vector2i(6, 5), Vector2i(7, 5), Vector2i(11, 6), Vector2i(12, 6),
			Vector2i(16, 4), Vector2i(17, 4), Vector2i(22, 4), Vector2i(22, 5),
		],
		"start_gold": 150,
		"hp_mult": 1.38,
		"gold_mult": 1.15,
	},
]

# ── 防御塔与升级分支 ──────────────────────────────────
# 1 级用塔本体字段；升到 2 级时在两条分支（branches[i].key）中二选一，3 级沿该分支继续强化。
# branches[i].levels[0] 是 2 级数值，levels[1] 是 3 级数值；upgrade_cost[0]/[1] 是对应升级价格。
# 形状 shape：single(单体/连发) / splash(范围) / chain(连锁) / sniper(狙击) / laser(直线贯穿) /
#            rail(射线贯穿) / cone(扇形喷射，NK 细胞) / aura(光环辅助，树突细胞，不攻击)。
const TOWER_ORDER := ["neutrophil", "macrophage", "plasma", "killer_t", "nk", "dendritic"]

const TOWERS := {
	"neutrophil": {
		"name": "白细胞",
		"tag": "NEUTROPHIL",
		"desc": "高速单体射击",
		"cost": 50,
		"shape": "single",
		"damage": 11.0,
		"cooldown": 0.42,
		"range": 122.0,
		"color": Color(0.31, 0.76, 1.0, 1.0),
		"accent": Color(0.78, 0.94, 1.0, 1.0),
		"branches": [
			{
				"key": "burst", "name": "连发", "desc": "每次攻击连射多发",
				"upgrade_cost": [45, 80],
				"levels": [
					{"shape": "single", "damage": 5.5, "cooldown": 0.40, "range": 132.0, "burst": 3},
					{"shape": "single", "damage": 5.5, "cooldown": 0.34, "range": 142.0, "burst": 5},
				],
			},
			{
				"key": "laser", "name": "激光", "desc": "直线贯穿一列敌人",
				"upgrade_cost": [50, 90],
				"levels": [
					{"shape": "laser", "damage": 15.0, "cooldown": 0.62, "range": 145.0, "beam_width": 22.0},
					{"shape": "laser", "damage": 22.0, "cooldown": 0.52, "range": 165.0, "beam_width": 26.0},
				],
			},
		],
	},
	"macrophage": {
		"name": "巨噬细胞",
		"tag": "MACROPHAGE",
		"desc": "范围吞噬 + 减速",
		"cost": 90,
		"shape": "splash",
		"damage": 24.0,
		"cooldown": 1.15,
		"range": 108.0,
		"splash_radius": 58.0,
		"slow_factor": 0.45,
		"slow_time": 1.6,
		"color": Color(1.0, 0.62, 0.25, 1.0),
		"accent": Color(1.0, 0.88, 0.62, 1.0),
		"branches": [
			{
				"key": "pool", "name": "腐蚀池", "desc": "留下持续腐蚀的酸池",
				"upgrade_cost": [75, 130],
				"levels": [
					{"shape": "splash", "damage": 26.0, "cooldown": 1.20, "range": 112.0, "splash_radius": 56.0, "slow_factor": 0.45, "slow_time": 1.6, "pool_radius": 60.0, "pool_duration": 3.0, "pool_dps": 14.0},
					{"shape": "splash", "damage": 34.0, "cooldown": 1.10, "range": 120.0, "splash_radius": 62.0, "slow_factor": 0.50, "slow_time": 1.8, "pool_radius": 70.0, "pool_duration": 3.5, "pool_dps": 24.0},
				],
			},
			{
				"key": "toxin", "name": "毒雾", "desc": "更大范围，命中附加中毒",
				"upgrade_cost": [80, 140],
				"levels": [
					{"shape": "splash", "damage": 20.0, "cooldown": 1.25, "range": 115.0, "splash_radius": 68.0, "slow_factor": 0.50, "slow_time": 2.0, "poison_dps": 10.0, "poison_time": 3.0},
					{"shape": "splash", "damage": 24.0, "cooldown": 1.15, "range": 125.0, "splash_radius": 78.0, "slow_factor": 0.55, "slow_time": 2.4, "poison_dps": 16.0, "poison_time": 3.5},
				],
			},
		],
	},
	"plasma": {
		"name": "浆细胞",
		"tag": "PLASMA CELL",
		"desc": "抗体弹射连锁 3 人",
		"cost": 120,
		"shape": "chain",
		"damage": 18.0,
		"cooldown": 0.9,
		"range": 140.0,
		"chain_count": 3,
		"chain_range": 95.0,
		"chain_falloff": 0.8,
		"color": Color(0.72, 0.45, 1.0, 1.0),
		"accent": Color(0.92, 0.80, 1.0, 1.0),
		"branches": [
			{
				"key": "storm", "name": "扩散", "desc": "抗体弹射到更多目标",
				"upgrade_cost": [100, 170],
				"levels": [
					{"shape": "chain", "damage": 19.0, "cooldown": 0.85, "range": 145.0, "chain_count": 5, "chain_range": 105.0, "chain_falloff": 0.85},
					{"shape": "chain", "damage": 24.0, "cooldown": 0.75, "range": 155.0, "chain_count": 7, "chain_range": 115.0, "chain_falloff": 0.88},
				],
			},
			{
				"key": "weaken", "name": "虚弱", "desc": "命中使敌人脆弱，受伤提高",
				"upgrade_cost": [105, 180],
				"levels": [
					{"shape": "chain", "damage": 15.0, "cooldown": 0.85, "range": 145.0, "chain_count": 2, "chain_range": 95.0, "chain_falloff": 0.85, "vulnerable_bonus": 0.30, "vulnerable_time": 3.0},
					{"shape": "chain", "damage": 20.0, "cooldown": 0.75, "range": 155.0, "chain_count": 3, "chain_range": 105.0, "chain_falloff": 0.90, "vulnerable_bonus": 0.40, "vulnerable_time": 3.5},
				],
			},
		],
	},
	"killer_t": {
		"name": "杀伤T细胞",
		"tag": "KILLER T",
		"desc": "超远狙击 · 克首领",
		"cost": 160,
		"shape": "sniper",
		"damage": 68.0,
		"cooldown": 1.6,
		"range": 205.0,
		"boss_bonus": 1.6,
		"color": Color(0.35, 0.95, 0.62, 1.0),
		"accent": Color(0.80, 1.0, 0.88, 1.0),
		"branches": [
			{
				"key": "execute", "name": "处决", "desc": "对残血目标造成成倍伤害",
				"upgrade_cost": [130, 220],
				"levels": [
					{"shape": "sniper", "damage": 85.0, "cooldown": 1.45, "range": 215.0, "boss_bonus": 1.8, "execute_threshold": 0.25, "execute_mult": 3.0},
					{"shape": "sniper", "damage": 120.0, "cooldown": 1.30, "range": 230.0, "boss_bonus": 2.2, "execute_threshold": 0.30, "execute_mult": 4.0},
				],
			},
			{
				"key": "rail", "name": "穿刺", "desc": "贯穿射线上的所有敌人",
				"upgrade_cost": [140, 240],
				"levels": [
					{"shape": "rail", "damage": 55.0, "cooldown": 1.60, "range": 225.0, "boss_bonus": 1.4, "beam_width": 26.0},
					{"shape": "rail", "damage": 80.0, "cooldown": 1.45, "range": 245.0, "boss_bonus": 1.6, "beam_width": 32.0},
				],
			},
		],
	},
	"nk": {
		"name": "NK细胞",
		"tag": "NATURAL KILLER",
		"desc": "短程扇形喷吐",
		"cost": 110,
		"shape": "cone",
		"damage": 11.0,
		"cooldown": 0.55,
		"range": 92.0,
		"cone_deg": 60.0,
		"color": Color(0.98, 0.42, 0.55, 1.0),
		"accent": Color(1.0, 0.82, 0.86, 1.0),
		"branches": [
			{
				"key": "flame", "name": "烈焰", "desc": "灼烧：命中附加持续燃烧",
				"upgrade_cost": [85, 150],
				"levels": [
					{"shape": "cone", "damage": 14.0, "cooldown": 0.50, "range": 96.0, "cone_deg": 64.0, "burn_dps": 8.0, "burn_time": 3.0},
					{"shape": "cone", "damage": 20.0, "cooldown": 0.45, "range": 105.0, "cone_deg": 72.0, "burn_dps": 14.0, "burn_time": 3.5},
				],
			},
			{
				"key": "frost", "name": "冰霜", "desc": "霜冻：大范围减速冻伤",
				"upgrade_cost": [90, 160],
				"levels": [
					{"shape": "cone", "damage": 10.0, "cooldown": 0.60, "range": 96.0, "cone_deg": 70.0, "slow_factor": 0.60, "slow_time": 2.2},
					{"shape": "cone", "damage": 15.0, "cooldown": 0.55, "range": 105.0, "cone_deg": 80.0, "slow_factor": 0.72, "slow_time": 2.6},
				],
			},
		],
	},
	"dendritic": {
		"name": "树突细胞",
		"tag": "DENDRITIC CELL",
		"desc": "光环强化附近友方塔",
		"cost": 100,
		"shape": "aura",
		"damage": 0.0,
		"cooldown": 1.0,
		"range": 120.0,
		"damage_mult": 1.10,
		"range_mult": 1.05,
		"cd_mult": 1.0,
		"color": Color(0.95, 0.82, 0.36, 1.0),
		"accent": Color(1.0, 0.94, 0.70, 1.0),
		"branches": [
			{
				"key": "empower", "name": "强化", "desc": "光环大幅提高伤害与射程",
				"upgrade_cost": [90, 160],
				"levels": [
					{"shape": "aura", "damage": 0.0, "cooldown": 1.0, "range": 130.0, "damage_mult": 1.25, "range_mult": 1.15, "cd_mult": 1.0},
					{"shape": "aura", "damage": 0.0, "cooldown": 1.0, "range": 142.0, "damage_mult": 1.40, "range_mult": 1.22, "cd_mult": 1.0},
				],
			},
			{
				"key": "haste", "name": "急速", "desc": "光环提高攻速并小幅增伤",
				"upgrade_cost": [90, 160],
				"levels": [
					{"shape": "aura", "damage": 0.0, "cooldown": 1.0, "range": 130.0, "damage_mult": 1.10, "range_mult": 1.08, "cd_mult": 0.85},
					{"shape": "aura", "damage": 0.0, "cooldown": 1.0, "range": 142.0, "damage_mult": 1.15, "range_mult": 1.10, "cd_mult": 0.75},
				],
			},
		],
	},
}

# ── 敌人与能力 ────────────────────────────────────────
# flying: true 的敌人无视迷宫与障碍，从入口直线飞向出口；腐蚀池只伤害地面敌人。
# 能力：sprint 周期冲刺；shield 护盾先吸收伤害；split 死亡分裂；summon/enrage Boss 技能。
const ENEMIES := {
	"virus": {
		"name": "病毒",
		"hp": 58.0,
		"speed": 62.0,
		"reward": 10,
		"leak": 1,
		"radius": 12.0,
		"is_boss": false,
		"color": Color(1.0, 0.36, 0.45, 1.0),
		"accent": Color(1.0, 0.76, 0.80, 1.0),
	},
	"bacteria": {
		"name": "细菌",
		"hp": 150.0,
		"speed": 36.0,
		"reward": 16,
		"leak": 2,
		"radius": 15.0,
		"is_boss": false,
		"color": Color(0.72, 0.42, 1.0, 1.0),
		"accent": Color(0.90, 0.80, 1.0, 1.0),
	},
	"spore": {
		"name": "孢子",
		"hp": 26.0,
		"speed": 98.0,
		"reward": 6,
		"leak": 1,
		"radius": 8.5,
		"is_boss": false,
		"color": Color(0.50, 0.95, 0.45, 1.0),
		"accent": Color(0.85, 1.0, 0.70, 1.0),
	},
	"sprinter": {
		"name": "鞭毛菌",
		"hp": 72.0,
		"speed": 66.0,
		"reward": 14,
		"leak": 1,
		"radius": 11.5,
		"is_boss": false,
		"color": Color(1.0, 0.80, 0.28, 1.0),
		"accent": Color(1.0, 0.95, 0.72, 1.0),
		"sprint": {"cd": 4.2, "duration": 1.2, "mult": 1.9},
	},
	"shield": {
		"name": "护盾菌",
		"hp": 95.0,
		"speed": 42.0,
		"reward": 18,
		"leak": 2,
		"radius": 14.5,
		"is_boss": false,
		"color": Color(0.30, 0.72, 1.0, 1.0),
		"accent": Color(0.82, 0.95, 1.0, 1.0),
		"shield": 80.0,
	},
	"splitter": {
		"name": "分裂菌",
		"hp": 130.0,
		"speed": 40.0,
		"reward": 20,
		"leak": 2,
		"radius": 15.0,
		"is_boss": false,
		"color": Color(0.25, 0.85, 0.62, 1.0),
		"accent": Color(0.80, 1.0, 0.90, 1.0),
		"split": {"into": "spore", "count": 2, "hp_ratio": 0.8},
	},
	"aerosol": {
		"name": "飞沫",
		"hp": 34.0,
		"speed": 92.0,
		"reward": 7,
		"leak": 1,
		"radius": 9.0,
		"is_boss": false,
		"flying": true,
		"color": Color(0.72, 0.95, 1.0, 1.0),
		"accent": Color(0.95, 1.0, 1.0, 1.0),
	},
	"phage": {
		"name": "噬菌体",
		"hp": 130.0,
		"speed": 52.0,
		"reward": 18,
		"leak": 2,
		"radius": 14.5,
		"is_boss": false,
		"flying": true,
		"color": Color(0.56, 0.52, 1.0, 1.0),
		"accent": Color(0.86, 0.86, 1.0, 1.0),
	},
	"boss": {
		"name": "超级细菌",
		"hp": 950.0,
		"speed": 27.0,
		"reward": 90,
		"leak": 5,
		"radius": 24.0,
		"is_boss": true,
		"color": Color(1.0, 0.20, 0.35, 1.0),
		"accent": Color(1.0, 0.85, 0.40, 1.0),
		"shield": 150.0,
		"summon": [
			{"threshold": 0.66, "kind": "bacteria", "count": 2},
			{"threshold": 0.33, "kind": "spore", "count": 4},
		],
		"enrage_threshold": 0.30,
		"enrage_mult": 1.45,
	},
}

# ── v14b：20 波 4 档 Boss 变体（第 6 / 12 / 16 / 20 波，无尽 24/28/32/36… 循环）──
# 每档变体覆写外观配色、召唤编组、狂暴阈值/倍率，并附带专属机制（护盾再生脉冲 / 亡语裂解孢子）。
const BOSS_VARIANT_ORDER: Array[String] = ["aegis", "brood", "sky_lord", "apex"]
const BOSS_VARIANTS := {
	"aegis": {
		"key": "aegis",
		"tier": 1,
		"name": "重盾超级细菌",
		"subtitle": "半血触发护盾再生脉冲，召唤重甲援军",
		"counter": "留高频/破盾火力，半血补盾时持续集火",
		"color": Color(1.0, 0.24, 0.42, 1.0),
		"accent": Color(0.38, 0.90, 1.0, 1.0),
		"tint": Color(1.02, 0.96, 1.08, 1.0),
		"hp_mult": 1.00,
		"speed_mult": 1.00,
		"shield_mult": 1.15,
		"summon": [
			{"threshold": 0.66, "kind": "bacteria", "count": 2},
			{"threshold": 0.33, "kind": "spore", "count": 4},
		],
		"shield_pulse": {"threshold": 0.50, "ratio": 0.55},
		"enrage_threshold": 0.30,
		"enrage_mult": 1.45,
	},
	"brood": {
		"key": "brood",
		"tier": 2,
		"name": "增殖母体",
		"subtitle": "召唤分裂菌群，击破时爆裂释放孢子潮",
		"counter": "提前配 NK 扇形或浆细胞扩散防分裂与亡语",
		"color": Color(0.24, 0.90, 0.56, 1.0),
		"accent": Color(0.78, 1.0, 0.40, 1.0),
		"tint": Color(0.72, 1.18, 0.78, 1.0),
		"hp_mult": 1.05,
		"speed_mult": 0.96,
		"shield_mult": 0.90,
		"summon": [
			{"threshold": 0.66, "kind": "splitter", "count": 2},
			{"threshold": 0.33, "kind": "spore", "count": 5},
		],
		"death_burst": {"kind": "spore", "count": 4},
		"enrage_threshold": 0.30,
		"enrage_mult": 1.45,
	},
	"sky_lord": {
		"key": "sky_lord",
		"tier": 3,
		"name": "空袭噬菌王",
		"subtitle": "高速突进并召唤空中护卫，35% 血疾风狂暴",
		"counter": "备好对空塔（杀伤T/浆细胞切「对空」）拦截飞行护卫",
		"color": Color(0.68, 0.36, 1.0, 1.0),
		"accent": Color(0.52, 0.92, 1.0, 1.0),
		"tint": Color(0.88, 0.74, 1.24, 1.0),
		"hp_mult": 1.05,
		"speed_mult": 1.15,
		"shield_mult": 1.05,
		"summon": [
			{"threshold": 0.66, "kind": "phage", "count": 2},
			{"threshold": 0.33, "kind": "aerosol", "count": 5},
		],
		"enrage_threshold": 0.35,
		"enrage_mult": 1.55,
	},
	"apex": {
		"key": "apex",
		"tier": 4,
		"name": "终极耐药体",
		"subtitle": "重盾脉冲 + 精英空地混编护卫 + 35% 终极狂暴",
		"counter": "满配光环 + 虚弱破防 + 杀伤T处决/穿刺集火斩杀",
		"color": Color(1.0, 0.18, 0.38, 1.0),
		"accent": Color(1.0, 0.84, 0.28, 1.0),
		"tint": Color(1.16, 0.94, 0.72, 1.0),
		"hp_mult": 1.15,
		"speed_mult": 1.05,
		"shield_mult": 1.35,
		"summon": [
			{"threshold": 0.66, "kind": "shield", "count": 2},
			{"threshold": 0.33, "kind": "phage", "count": 2},
		],
		"shield_pulse": {"threshold": 0.50, "ratio": 0.50},
		"enrage_threshold": 0.35,
		"enrage_mult": 1.60,
	},
}

static func boss_variant_def(key: String) -> Dictionary:
	return BOSS_VARIANTS.get(key, {})

# 按波次号（1 基）返回该波首领变体定义：W1..6 aegis / W7..12 brood / W13..16 sky_lord / W17..20 apex；
# 无尽 21+ 波每 4 波（W24/28/32/36…）按 4 档顺次循环。
static func boss_variant_for_wave(wave_number: int) -> Dictionary:
	if wave_number <= 6:
		return BOSS_VARIANTS["aegis"]
	if wave_number <= 12:
		return BOSS_VARIANTS["brood"]
	if wave_number <= 16:
		return BOSS_VARIANTS["sky_lord"]
	if wave_number <= 20:
		return BOSS_VARIANTS["apex"]
	var idx: int = int((wave_number - 21) / 4) % BOSS_VARIANT_ORDER.size()
	return BOSS_VARIANTS[BOSS_VARIANT_ORDER[idx]]

# ── 波次 ──────────────────────────────────────────────
# groups: 每组按顺序刷怪。count 数量、interval 每只间隔秒、gap 组末尾额外停顿。
# hp_scale 乘到该波所有敌人基础血量上（再乘地图 hp_mult 与难度 hp_mult）；速度按 ENEMY_SPEED_PER_WAVE 成长。
const WAVES := [
	{
		"hp_scale": 1.0,
		"groups": [
			{"kind": "virus", "count": 8, "interval": 0.62, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.0,
		"groups": [
			{"kind": "virus", "count": 10, "interval": 0.52, "gap": 0.8},
			{"kind": "spore", "count": 6, "interval": 0.32, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.05,
		"groups": [
			{"kind": "bacteria", "count": 4, "interval": 0.9, "gap": 0.8},
			{"kind": "virus", "count": 10, "interval": 0.48, "gap": 0.6},
			{"kind": "aerosol", "count": 5, "interval": 0.55, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.1,
		"groups": [
			{"kind": "spore", "count": 12, "interval": 0.28, "gap": 0.9},
			{"kind": "sprinter", "count": 4, "interval": 0.7, "gap": 0.6},
			{"kind": "aerosol", "count": 6, "interval": 0.5, "gap": 0.6},
			{"kind": "virus", "count": 8, "interval": 0.48, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.16,
		"groups": [
			{"kind": "bacteria", "count": 5, "interval": 0.85, "gap": 0.8},
			{"kind": "sprinter", "count": 6, "interval": 0.6, "gap": 0.6},
			{"kind": "shield", "count": 3, "interval": 1.1, "gap": 0.8},
			{"kind": "phage", "count": 3, "interval": 1.0, "gap": 0.6},
			{"kind": "virus", "count": 6, "interval": 0.45, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.22,
		"groups": [
			{"kind": "boss", "count": 1, "interval": 1.4, "gap": 1.4},
			{"kind": "virus", "count": 10, "interval": 0.45, "gap": 0.8},
			{"kind": "spore", "count": 8, "interval": 0.30, "gap": 0.6},
			{"kind": "aerosol", "count": 8, "interval": 0.45, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.32,
		"groups": [
			{"kind": "splitter", "count": 4, "interval": 1.0, "gap": 0.8},
			{"kind": "sprinter", "count": 8, "interval": 0.55, "gap": 0.6},
			{"kind": "bacteria", "count": 6, "interval": 0.80, "gap": 0.6},
			{"kind": "phage", "count": 3, "interval": 0.95, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.4,
		"groups": [
			{"kind": "spore", "count": 20, "interval": 0.22, "gap": 0.8},
			{"kind": "shield", "count": 5, "interval": 1.0, "gap": 0.8},
			{"kind": "splitter", "count": 4, "interval": 0.95, "gap": 0.6},
			{"kind": "aerosol", "count": 10, "interval": 0.40, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.5,
		"groups": [
			{"kind": "virus", "count": 16, "interval": 0.38, "gap": 0.8},
			{"kind": "sprinter", "count": 8, "interval": 0.50, "gap": 0.6},
			{"kind": "shield", "count": 5, "interval": 1.0, "gap": 0.6},
			{"kind": "phage", "count": 4, "interval": 0.90, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.6,
		"groups": [
			{"kind": "splitter", "count": 6, "interval": 0.90, "gap": 0.8},
			{"kind": "bacteria", "count": 8, "interval": 0.75, "gap": 0.6},
			{"kind": "spore", "count": 14, "interval": 0.25, "gap": 0.6},
			{"kind": "sprinter", "count": 8, "interval": 0.50, "gap": 0.6},
			{"kind": "aerosol", "count": 12, "interval": 0.40, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.72,
		"groups": [
			{"kind": "sprinter", "count": 10, "interval": 0.46, "gap": 0.7},
			{"kind": "shield", "count": 5, "interval": 0.95, "gap": 0.7},
			{"kind": "aerosol", "count": 12, "interval": 0.38, "gap": 0.6},
			{"kind": "phage", "count": 5, "interval": 0.85, "gap": 0.6},
			{"kind": "virus", "count": 14, "interval": 0.38, "gap": 0.0},
		],
	},
	{
		"hp_scale": 1.86,
		"groups": [
			{"kind": "spore", "count": 16, "interval": 0.24, "gap": 0.8},
			{"kind": "splitter", "count": 6, "interval": 0.85, "gap": 0.8},
			{"kind": "boss", "count": 2, "interval": 1.8, "gap": 1.0},
			{"kind": "shield", "count": 6, "interval": 0.95, "gap": 0.6},
			{"kind": "aerosol", "count": 10, "interval": 0.40, "gap": 0.6},
			{"kind": "phage", "count": 4, "interval": 0.90, "gap": 0.0},
		],
	},
	{
		"hp_scale": 2.00,
		"groups": [
			{"kind": "bacteria", "count": 10, "interval": 0.70, "gap": 0.8},
			{"kind": "shield", "count": 7, "interval": 0.90, "gap": 0.7},
			{"kind": "phage", "count": 6, "interval": 0.82, "gap": 0.6},
			{"kind": "virus", "count": 18, "interval": 0.34, "gap": 0.0},
		],
	},
	{
		"hp_scale": 2.16,
		"groups": [
			{"kind": "splitter", "count": 8, "interval": 0.82, "gap": 0.8},
			{"kind": "spore", "count": 24, "interval": 0.22, "gap": 0.7},
			{"kind": "sprinter", "count": 10, "interval": 0.45, "gap": 0.6},
			{"kind": "aerosol", "count": 14, "interval": 0.36, "gap": 0.0},
		],
	},
	{
		"hp_scale": 2.34,
		"groups": [
			{"kind": "shield", "count": 8, "interval": 0.88, "gap": 0.7},
			{"kind": "bacteria", "count": 10, "interval": 0.68, "gap": 0.7},
			{"kind": "phage", "count": 7, "interval": 0.80, "gap": 0.6},
			{"kind": "sprinter", "count": 12, "interval": 0.44, "gap": 0.6},
			{"kind": "aerosol", "count": 12, "interval": 0.36, "gap": 0.0},
		],
	},
	{
		"hp_scale": 2.54,
		"groups": [
			{"kind": "boss", "count": 2, "interval": 1.6, "gap": 1.0},
			{"kind": "shield", "count": 8, "interval": 0.88, "gap": 0.7},
			{"kind": "splitter", "count": 7, "interval": 0.80, "gap": 0.7},
			{"kind": "phage", "count": 6, "interval": 0.80, "gap": 0.6},
			{"kind": "spore", "count": 22, "interval": 0.22, "gap": 0.6},
			{"kind": "aerosol", "count": 14, "interval": 0.35, "gap": 0.0},
		],
	},
	{
		"hp_scale": 2.76,
		"groups": [
			{"kind": "sprinter", "count": 14, "interval": 0.42, "gap": 0.7},
			{"kind": "spore", "count": 26, "interval": 0.22, "gap": 0.7},
			{"kind": "aerosol", "count": 16, "interval": 0.34, "gap": 0.6},
			{"kind": "phage", "count": 8, "interval": 0.76, "gap": 0.6},
			{"kind": "shield", "count": 7, "interval": 0.86, "gap": 0.0},
		],
	},
	{
		"hp_scale": 3.00,
		"groups": [
			{"kind": "bacteria", "count": 12, "interval": 0.65, "gap": 0.7},
			{"kind": "splitter", "count": 9, "interval": 0.78, "gap": 0.7},
			{"kind": "shield", "count": 9, "interval": 0.84, "gap": 0.6},
			{"kind": "phage", "count": 8, "interval": 0.75, "gap": 0.6},
			{"kind": "sprinter", "count": 12, "interval": 0.42, "gap": 0.0},
		],
	},
	{
		"hp_scale": 3.26,
		"groups": [
			{"kind": "shield", "count": 10, "interval": 0.82, "gap": 0.7},
			{"kind": "bacteria", "count": 12, "interval": 0.64, "gap": 0.7},
			{"kind": "splitter", "count": 8, "interval": 0.76, "gap": 0.6},
			{"kind": "phage", "count": 9, "interval": 0.74, "gap": 0.6},
			{"kind": "aerosol", "count": 16, "interval": 0.34, "gap": 0.6},
			{"kind": "sprinter", "count": 12, "interval": 0.40, "gap": 0.0},
		],
	},
	{
		"hp_scale": 3.55,
		"groups": [
			{"kind": "spore", "count": 24, "interval": 0.22, "gap": 0.7},
			{"kind": "splitter", "count": 8, "interval": 0.76, "gap": 0.7},
			{"kind": "boss", "count": 3, "interval": 1.6, "gap": 1.0},
			{"kind": "shield", "count": 10, "interval": 0.82, "gap": 0.6},
			{"kind": "aerosol", "count": 16, "interval": 0.34, "gap": 0.6},
			{"kind": "phage", "count": 8, "interval": 0.74, "gap": 0.0},
		],
	},
]

# 无尽模式（wave > TOTAL_WAVES）平滑衔接参数：
# - 血量从终局波（第 20 波 hp_scale=3.55）基线单调递增（每波 ×1.14），避免跌回第 1 波造成难度断崖；
# - 刷怪模板循环后期 6 个非首领高强度编组（W13/14/15/17/18/19），其中第 6 项 W19 含分裂菌，
#   使无尽模式每 6 波一次的「增殖」变异与第 24/28/32... 每 4 波一次的首领波都能无缝轮转。
const ENDLESS_HP_GROWTH := 1.14
const ENDLESS_TEMPLATE_INDICES: Array[int] = [12, 13, 14, 16, 17, 18]

# 取第 wave_number 波（1 基）的波次定义：1..20 用 WAVES（第 6/12/16/20 波首领阶梯）；
# 21+ 为无尽模式程序生成（承接第 20 波血量基线单调递增、循环后期编组并加快刷怪、每 4 波追加首领）。
# v4：返回值额外包含 "mutation"（变异 key，""=无）与 "mutation_info"（变异表条目，无则 {}）。
# 注意：每次返回新字典（不要直接与 Data.WAVES[i] 做整字典 == 比较，应比较 hp_scale/groups 等字段）。
static func wave_def(wave_number: int) -> Dictionary:
	var w: Dictionary = _wave_base(wave_number)
	var mkey: String = _pick_mutation(wave_number, w)
	w["mutation"] = mkey
	w["mutation_info"] = MUTATIONS[mkey] if mkey != "" else {}
	return w

# 不含变异字段的原始波次定义（内部与测试用）。
static func _wave_base(wave_number: int) -> Dictionary:
	var n: int = WAVES.size()
	if wave_number <= n:
		return (WAVES[clampi(wave_number - 1, 0, n - 1)] as Dictionary).duplicate(true)
	var extra: int = wave_number - n
	var tpl_idx: int = ENDLESS_TEMPLATE_INDICES[(extra - 1) % ENDLESS_TEMPLATE_INDICES.size()]
	var template: Dictionary = WAVES[tpl_idx]
	var base_hp: float = float(WAVES[n - 1].get("hp_scale", 1.0))
	var groups: Array = []
	for g in template.get("groups", []):
		var ng: Dictionary = g.duplicate()
		ng["interval"] = maxf(0.18, float(g.get("interval", 0.5)) * pow(0.97, float(extra)))
		groups.append(ng)
	if wave_number % 4 == 0:
		groups.append({
			"kind": "boss",
			"count": 3 + int(extra / 12),
			"interval": 1.4,
			"gap": 0.8,
		})
	return {
		"hp_scale": base_hp * pow(ENDLESS_HP_GROWTH, float(extra)),
		"groups": groups,
	}

# 第 wave_number 波的变异 key（""=无变异）。纯函数：只看波次号与该波刷怪列表，方便测试复现。
# 规则：wave < MUTATION_START_WAVE → ""；否则从 MUTATION_ORDER[(wave - START) % 6] 开始，
# 按顺序向后找第一个“可用”变异（applies_to 为空 = 全体可用；否则该波刷怪列表须含对应 kind）。
# 普通 20 波结果：1-2 无；3-8 / 9-14 / 15-20 恰好完整轮转 3 轮 6 种变异（8/14/20 波均含分裂菌）；
# 无尽 21+ 波同规则循环（第 26/32/38... 增殖波落到含分裂菌的 W19 模板，同样无缝轮转）。
static func mutation_for_wave(wave_number: int) -> String:
	if wave_number < 1:
		return ""
	return _pick_mutation(wave_number, _wave_base(wave_number))

static func _pick_mutation(wave_number: int, wdef: Dictionary) -> String:
	if wave_number < MUTATION_START_WAVE:
		return ""
	var kinds: Dictionary = {}
	for g in wdef.get("groups", []):
		kinds[str(g.get("kind", ""))] = true
	var pool_n: int = MUTATION_ORDER.size()
	var base_idx: int = (wave_number - MUTATION_START_WAVE) % pool_n
	for off in range(pool_n):
		var key: String = str(MUTATION_ORDER[(base_idx + off) % pool_n])
		var ap: Array = MUTATIONS[key].get("applies_to", [])
		if ap.is_empty():
			return key
		for k in ap:
			if kinds.has(str(k)):
				return key
	return ""

# 变异定义（未知/空 key 返回 {}）。
static func mutation_def(key: String) -> Dictionary:
	return MUTATIONS.get(key, {})

# 该变异是否作用于 kind 这种敌人（applies_to 为空 = 全体）。
static func mutation_applies(key: String, kind: String) -> bool:
	if key == "" or not MUTATIONS.has(key):
		return false
	var ap: Array = MUTATIONS[key].get("applies_to", [])
	return ap.is_empty() or ap.has(kind)

# 绕行系数 → 击杀金币加成比例（0..ROUTE_BONUS_MAX）。所有模块统一用这个函数。
static func route_gold_bonus_for_ratio(ratio: float) -> float:
	return clampf((ratio - ROUTE_BONUS_MIN_RATIO) * ROUTE_BONUS_PER_RATIO, 0.0, ROUTE_BONUS_MAX)

# ── v4：病原体变异 + 迷宫可见化 规则常数 ────────────────
# 变异：第 MUTATION_START_WAVE 波起每波抽 1 个变异株（前两波教学不出）；详细表见 MUTATIONS。
const MUTATION_START_WAVE := 3
const MUTATION_SFX := "mutation"     # 有变异的波开始时的提示音（audio.gd 的 SFX 名）
# 迷宫可见化：击杀金币加成 = clamp((绕行系数 - MIN_RATIO) * PER_RATIO, 0, MAX)
# 绕行系数 = 当前地面最短路长度（格）/ 入口→出口直线距离（格）。
const ROUTE_BONUS_MIN_RATIO := 1.10  # 绕行 <10% 不给加成
const ROUTE_BONUS_PER_RATIO := 0.35  # 每多绕 1 倍直线距离 +35% 击杀金币
const ROUTE_BONUS_MAX := 0.40        # 上限 +40%，防刷
# 连击：两次击杀间隔 ≤ COMBO_WINDOW 秒算连击（统计最高连击 max_combo）
const COMBO_WINDOW := 2.5

# ── v6：单塔索敌优先级 / 连击阶梯与里程碑 / 打击感与无尽平衡 ────
const TARGET_PRIORITIES: Array[String] = ["first", "strong", "weak", "flying"]
const TARGET_PRIORITY_NAMES := {
	"first": "最前",
	"strong": "最硬",
	"weak": "残血",
	"flying": "对空",
}
const TARGET_PRIORITY_DESCS := {
	"first": "优先最接近出口",
	"strong": "优先血量+护盾最高",
	"weak": "优先残血（配处决）",
	"flying": "优先飞行敌人",
}
const TARGET_PRIORITY_COLORS := {
	"first": Color(0.31, 0.89, 0.88, 1.0),   # 青
	"strong": Color(1.0, 0.72, 0.30, 1.0),   # 琥珀橙
	"weak": Color(1.0, 0.36, 0.54, 1.0),     # 品红
	"flying": Color(0.56, 0.78, 1.0, 1.0),   # 亮天蓝
}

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
const ENDLESS_SHIELD_GROWTH := 1.10 # 无尽波次（wave > TOTAL_WAVES）护盾每波温和缩放

static func next_target_priority(current: String) -> String:
	var idx: int = TARGET_PRIORITIES.find(current)
	if idx < 0:
		return TARGET_PRIORITIES[0]
	return TARGET_PRIORITIES[(idx + 1) % TARGET_PRIORITIES.size()]

static func target_priority_name(key: String) -> String:
	return str(TARGET_PRIORITY_NAMES.get(key, TARGET_PRIORITY_NAMES["first"]))

static func target_priority_desc(key: String) -> String:
	return str(TARGET_PRIORITY_DESCS.get(key, TARGET_PRIORITY_DESCS["first"]))

static func target_priority_color(key: String) -> Color:
	return TARGET_PRIORITY_COLORS.get(key, TARGET_PRIORITY_COLORS["first"])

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

# ── 病原体变异表（v4）─────────────────────────────────
# 每条变异字段：
#   key/name/icon/color/short/desc/counter —— 展示用（icon 是给渲染器/UI 画标记的 key；
#       short 是预告条/状态栏的一句话短标签；desc 是完整效果；counter 是应对提示）。
#   applies_to: Array[String] —— 空数组 = 本波所有敌人；否则只影响列出的敌人种类，
#       且只有该波刷怪列表里出现这些种类时才会抽到（见 mutation_for_wave）。
#   direct_taken_mult: 非持续伤害（塔的直接攻击）承伤倍率，默认 1.0
#   dot_taken_mult: 持续伤害（毒/灼烧/腐蚀池）承伤倍率，默认 1.0
#   speed_mult: 基础移速倍率，默认 1.0
#   slow_mult: 减速效果（slow_factor）倍率，默认 1.0（0.5 = 减速减半）
#   enrage_threshold / enrage_speed_mult: 血量比例 ≤ 阈值后移速额外 × 倍率（默认不启用）
#   regen_pct / regen_delay: 每秒回复最大生命比例；受伤后 regen_delay 秒内暂停回血
#   split_count / split_hp_ratio / split_speed_mult: 覆盖分裂菌的 split（数量/血量比例/子体移速倍率）
const MUTATION_ORDER := ["armored", "insulated", "swift", "frenzy", "regen", "split_boost"]
const MUTATIONS := {
	"armored": {
		"key": "armored", "name": "甲壳硬化", "icon": "armor",
		"color": Color(0.72, 0.84, 1.0, 1.0),
		"short": "直接伤害 -25%",
		"desc": "甲壳硬化：直接攻击伤害 -25%，持续伤害不受影响",
		"counter": "用腐蚀池、毒雾、烈焰等持续伤害绕过甲壳",
		"applies_to": [],
		"direct_taken_mult": 0.75,
	},
	"insulated": {
		"key": "insulated", "name": "隔热膜", "icon": "insulated",
		"color": Color(1.0, 0.68, 0.36, 1.0),
		"short": "持续伤害 -60%",
		"desc": "隔热膜：灼烧/毒/腐蚀池伤害 -60%，直接攻击不受影响",
		"counter": "改用连发、激光、浆细胞、杀伤T细胞等直接伤害塔",
		"applies_to": [],
		"dot_taken_mult": 0.40,
	},
	"swift": {
		"key": "swift", "name": "迅捷", "icon": "swift",
		"color": Color(0.45, 1.0, 0.85, 1.0),
		"short": "移速 +28% · 减速减半",
		"desc": "迅捷：移速 +28%，受到的减速效果减半",
		"counter": "靠迷宫绕路拉长路线，并堆高爆发输出",
		"applies_to": [],
		"speed_mult": 1.28, "slow_mult": 0.5,
	},
	"frenzy": {
		"key": "frenzy", "name": "狂化", "icon": "frenzy",
		"color": Color(1.0, 0.45, 0.48, 1.0),
		"short": "残血移速 +45%",
		"desc": "狂化：血量降到 50% 以下后移速 +45%",
		"counter": "用杀伤T细胞「处决」或集中爆发在残血阶段速杀",
		"applies_to": [],
		"enrage_threshold": 0.5, "enrage_speed_mult": 1.45,
	},
	"regen": {
		"key": "regen", "name": "再生", "icon": "regen",
		"color": Color(0.55, 0.95, 0.50, 1.0),
		"short": "每秒回血 1.5%",
		"desc": "再生：每秒回复 1.5% 最大生命，受伤后 1.5 秒内不回血",
		"counter": "保持持续火力覆盖，或用高爆发在回血前击杀",
		"applies_to": [],
		"regen_pct": 0.015, "regen_delay": 1.5,
	},
	"split_boost": {
		"key": "split_boost", "name": "增殖", "icon": "split",
		"color": Color(0.90, 0.62, 1.0, 1.0),
		"short": "分裂 4 只 · 更快",
		"desc": "增殖：分裂菌死亡后分裂出 4 只孢子，子体血量不变、移速 +15%",
		"counter": "用 NK 细胞或浆细胞「扩散」范围清场",
		"applies_to": ["splitter"],
		"split_count": 4, "split_hp_ratio": 1.0, "split_speed_mult": 1.15,
	},
}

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

# ── 共享工具函数 ──────────────────────────────────────

static var _tower_cfg_cache: Dictionary = {}

# 按 key 查某条升级分支
static func tower_branch(type_key: String, branch_key: String) -> Dictionary:
	var def: Dictionary = TOWERS.get(type_key, {})
	for b in def.get("branches", []):
		if str(b.get("key", "")) == branch_key:
			return b
	return {}

# 解析防御塔在该等级/分支下的完整数值配置（1 级用本体；2/3 级用分支 levels[0]/[1] 覆盖本体字段）
# 返回只读缓存字典（避免每帧高频查询重复 duplicate）
static func tower_config(type_key: String, level: int, branch_key: String = "") -> Dictionary:
	var cache_key: String = "%s|%d|%s" % [type_key, level, branch_key]
	if _tower_cfg_cache.has(cache_key):
		return _tower_cfg_cache[cache_key]
	var def: Dictionary = TOWERS.get(type_key, {})
	if def.is_empty():
		return {}
	var cfg: Dictionary = def.duplicate()
	if level >= 2:
		var b: Dictionary = tower_branch(type_key, branch_key)
		var levels: Array = b.get("levels", [])
		if not levels.is_empty():
			var lv: Dictionary = levels[clampi(level - 2, 0, levels.size() - 1)]
			for k in lv.keys():
				cfg[k] = lv[k]
	_tower_cfg_cache[cache_key] = cfg
	return cfg

static func map_cell_blocked(map: Dictionary, cell: Vector2i) -> bool:
	return (map.get("blocked", []) as Array).has(cell)

# 某格在网格寻路中的静态阻挡判断：越界 / 障碍格 / 被塔占用 / 额外临时阻挡
static func cell_is_wall(map: Dictionary, cell: Vector2i, tower_cells: Array, extra: Vector2i = Vector2i(-99, -99)) -> bool:
	if not cell_in_bounds(cell):
		return true
	if cell == extra:
		return true
	if map_cell_blocked(map, cell):
		return true
	if tower_cells.has(cell):
		return true
	return false
