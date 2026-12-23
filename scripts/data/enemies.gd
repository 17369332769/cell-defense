extends RefCounted
## 数据子表 · 病原体：9 种敌人、图鉴角色说明、4 档 Boss 变体与 6 种变异表（由 scripts/data.gd 聚合门面透传）。
## 只读静态配置；禁止反向依赖 scripts/data.gd 或渲染/UI/核心层。

const ENEMY_ORDER := ["virus", "bacteria", "spore", "sprinter", "shield", "splitter", "aerosol", "phage", "boss"]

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

# 变异定义（未知/空 key 返回 {}）。
static func mutation_def(key: String) -> Dictionary:
	return MUTATIONS.get(key, {})

# 该变异是否作用于 kind 这种敌人（applies_to 为空 = 全体）。
static func mutation_applies(key: String, kind: String) -> bool:
	if key == "" or not MUTATIONS.has(key):
		return false
	var ap: Array = MUTATIONS[key].get("applies_to", [])
	return ap.is_empty() or ap.has(kind)
