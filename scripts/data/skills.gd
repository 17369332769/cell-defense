extends RefCounted
## 静态数据子表 · 局内主动技能（Q / E）：低温细胞因子（全屏破盾减速）与免疫过载（全塔短暂爆发）。
## 由 scripts/data.gd 聚合门面透传，严禁反向 preload data.gd 或任何上层脚本。

const SKILL_ORDER: Array[String] = ["cryo_pulse", "overdrive"]

const SKILLS := {
	"cryo_pulse": {
		"key": "cryo_pulse",
		"hotkey": "Q",
		"name": "低温脉冲",
		"full_name": "低温细胞因子",
		"short_desc": "全屏破盾 50% + 强减速 4s",
		"cooldown": 28.0,
		"duration": 4.0,
		"shield_cut": 0.50,
		"slow_factor": 0.45,
		"slow_dur": 4.0,
		"base_damage": 18.0,
		"sfx": "skill_cryo",
		"color": Color(0.32, 0.88, 1.0, 1.0),
		"accent": Color(0.76, 0.97, 1.0, 1.0),
	},
	"overdrive": {
		"key": "overdrive",
		"hotkey": "E",
		"name": "免疫过载",
		"full_name": "免疫系统过载",
		"short_desc": "5s 全塔攻速 +45%、伤害 +20%",
		"cooldown": 32.0,
		"duration": 5.0,
		"speed_mult": 1.45,
		"damage_mult": 1.20,
		"sfx": "skill_overdrive",
		"color": Color(1.0, 0.78, 0.24, 1.0),
		"accent": Color(1.0, 0.94, 0.68, 1.0),
	},
}


static func skill_def(key: String) -> Dictionary:
	return SKILLS.get(key, {})
