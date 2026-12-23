extends RefCounted
## 数据子表 · 防御塔：6 种塔本体、升级分支、索敌优先级与属性配置解析（由 scripts/data.gd 聚合门面透传）。
## 只读静态配置；禁止反向依赖 scripts/data.gd 或渲染/UI/核心层。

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
