extends RefCounted
## 数据子表 · 波次：20 波编排、无尽模板、变异抽取与波次生成公式（由 scripts/data.gd 聚合门面透传）。
## 单向只读依赖 scripts/data/enemies.gd（读取 MUTATION_ORDER / MUTATIONS）；禁止反向依赖 scripts/data.gd。

const EnemiesData := preload("res://scripts/data/enemies.gd")

# ── v4：病原体变异 + 迷宫可见化 规则常数 ────────────────
# 变异：第 MUTATION_START_WAVE 波起每波抽 1 个变异株（前两波教学不出）；详细表见 MUTATIONS。
const MUTATION_START_WAVE := 3
const MUTATION_SFX := "mutation"     # 有变异的波开始时的提示音（audio.gd 的 SFX 名）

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
const ENDLESS_SHIELD_GROWTH := 1.10 # 无尽波次（wave > TOTAL_WAVES）护盾每波温和缩放

# 取第 wave_number 波（1 基）的波次定义：1..20 用 WAVES（第 6/12/16/20 波首领阶梯）；
# 21+ 为无尽模式程序生成（承接第 20 波血量基线单调递增、循环后期编组并加快刷怪、每 4 波追加首领）。
# v4：返回值额外包含 "mutation"（变异 key，""=无）与 "mutation_info"（变异表条目，无则 {}）。
# 注意：每次返回新字典（不要直接与 Data.WAVES[i] 做整字典 == 比较，应比较 hp_scale/groups 等字段）。
static func wave_def(wave_number: int) -> Dictionary:
	var w: Dictionary = _wave_base(wave_number)
	var mkey: String = _pick_mutation(wave_number, w)
	w["mutation"] = mkey
	w["mutation_info"] = EnemiesData.MUTATIONS[mkey] if mkey != "" else {}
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
	var pool_n: int = EnemiesData.MUTATION_ORDER.size()
	var base_idx: int = (wave_number - MUTATION_START_WAVE) % pool_n
	for off in range(pool_n):
		var key: String = str(EnemiesData.MUTATION_ORDER[(base_idx + off) % pool_n])
		var ap: Array = EnemiesData.MUTATIONS[key].get("applies_to", [])
		if ap.is_empty():
			return key
		for k in ap:
			if kinds.has(str(k)):
				return key
	return ""
