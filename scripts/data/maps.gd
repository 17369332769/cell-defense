extends RefCounted
## 数据子表 · 地图与规则：3 档难度、2 种模式、4 张地图与格网阻挡判断（由 scripts/data.gd 聚合门面透传）。
## 只读静态配置；禁止反向依赖 scripts/data.gd 或渲染/UI/核心层。

# 格网尺寸与 scripts/data.gd 的 GRID_COLS / GRID_ROWS 保持一致（本子表不可反向 preload data.gd）
const _GRID_COLS := 26
const _GRID_ROWS := 11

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

static func map_cell_blocked(map: Dictionary, cell: Vector2i) -> bool:
	return (map.get("blocked", []) as Array).has(cell)

# 某格在网格寻路中的静态阻挡判断：越界 / 障碍格 / 被塔占用 / 额外临时阻挡
static func cell_is_wall(map: Dictionary, cell: Vector2i, tower_cells: Array, extra: Vector2i = Vector2i(-99, -99)) -> bool:
	if cell.x < 0 or cell.x >= _GRID_COLS or cell.y < 0 or cell.y >= _GRID_ROWS:
		return true
	if cell == extra:
		return true
	if map_cell_blocked(map, cell):
		return true
	if tower_cells.has(cell):
		return true
	return false
