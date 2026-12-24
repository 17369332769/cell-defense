extends RefCounted
## 核心子模块 · 局内主动技能：低温细胞因子（cryo_pulse）与免疫过载（overdrive）。
## 冷却推进、释放校验、效果结算与状态查询；由 scripts/game.gd 门面持有。
const Data := preload("res://scripts/data.gd")

var g  # 宿主 scripts/game.gd 实例


func _init(host = null) -> void:
	g = host


## 战斗 dt 推进（仅由 game.update 在 state=="fighting" 且未暂停时调用）：
## 冷却递减；免疫过载计时结束的瞬间标记光环/有效属性缓存失效，恢复原始数值。
func tick(dt: float) -> void:
	if dt <= 0.0:
		return
	var cds: Dictionary = g.skill_cooldowns
	for k in cds.keys():
		cds[k] = maxf(0.0, float(cds[k]) - dt)
	if float(g.overdrive_timer) > 0.0:
		g.overdrive_timer = maxf(0.0, float(g.overdrive_timer) - dt)
		if float(g.overdrive_timer) <= 0.0:
			g.overdrive_timer = 0.0
			g._aura_dirty = true


## 释放前校验：合法技能、战斗中、未暂停、冷却归零；低温需场上有怪，过载需有塔且未激活。
func can_cast_skill(key: String) -> bool:
	if not Data.SKILLS.has(key):
		return false
	if g.state != "fighting" or bool(g.paused):
		return false
	if float(g.skill_cooldowns.get(key, 0.0)) > 0.001:
		return false
	if key == "cryo_pulse":
		if g.enemies.is_empty():
			return false
	elif key == "overdrive":
		if g.towers.is_empty() or float(g.overdrive_timer) > 0.001:
			return false
	return true


## 释放主动技能；不可释放返回 false。成功进入对应冷却并结算效果。
func cast_skill(key: String) -> bool:
	if not can_cast_skill(key):
		return false
	var def: Dictionary = Data.skill_def(key)
	if def.is_empty():
		return false
	g.skill_cooldowns[key] = float(def.cooldown)
	if key == "cryo_pulse":
		_cast_cryo_pulse(def)
	elif key == "overdrive":
		g.overdrive_timer = float(def.duration)
		g._aura_dirty = true
		g.sfx.emit(str(def.sfx))
		g.event.emit("skill_cast", {"key": "overdrive", "name": str(def.full_name), "color": def.color, "accent": def.accent, "hits": g.towers.size(), "duration": float(def.duration)})
	return true


## 低温细胞因子：全屏削盾、强减速与小额真实冻伤（静默扣血，避免同时爆数十声 hit）。
func _cast_cryo_pulse(def: Dictionary) -> void:
	var hits: int = 0
	var shield_cut: float = float(def.shield_cut)
	var slow_dur: float = float(def.slow_dur)
	var slow_base: float = float(def.slow_factor)
	var dmg: float = maxf(float(def.base_damage), float(def.base_damage) * float(g._wave_hp_scale))
	for e in g.enemies.duplicate():
		if not g._combat._is_enemy_alive(e):
			continue
		hits += 1
		# 1) 护盾削减：削去当前护盾的 shield_cut；削后归零/破盾则清盾并广播破盾事件
		var cur_shield: float = float(e.get("shield", 0.0))
		if cur_shield > 0.0:
			var after: float = cur_shield - cur_shield * shield_cut
			if after <= 0.01:
				e["shield"] = 0.0
				g.event.emit("shield_break", {"pos": e.pos})
			else:
				e["shield"] = after
		# 2) 强减速：Boss 效果减半；迅捷变异的减半由 _update_enemy_movement 的 slow_mult 自动生效，不重复折半
		var applied_factor: float = slow_base
		if bool(Data.ENEMIES.get(str(e.get("kind", "")), {}).get("is_boss", false)):
			applied_factor = slow_base * 0.5
		var prev_factor: float = float(e.get("slow_factor", 0.0)) if float(e.get("slow_timer", 0.0)) > 0.0 else 0.0
		e.slow_timer = maxf(float(e.get("slow_timer", 0.0)), slow_dur)
		e.slow_factor = maxf(prev_factor, applied_factor)
		# 3) 冻伤：静默真实扣血（计入击杀/伤害统计但不发 hit 事件与音效）
		g._combat._damage(e, dmg, null, true, false, "")
	g.sfx.emit(str(def.sfx))
	g.event.emit("skill_cast", {"key": "cryo_pulse", "name": str(def.full_name), "color": def.color, "accent": def.accent, "hits": hits, "duration": float(def.duration)})


## 技能状态查询：冷却（当前 cd / 上限 cooldown）、是否就绪/可放、过载激活与剩余时间。
func skill_state(key: String) -> Dictionary:
	var def: Dictionary = Data.skill_def(key)
	var cd: float = float(g.skill_cooldowns.get(key, 0.0)) if g.skill_cooldowns is Dictionary else 0.0
	var active: bool = key == "overdrive" and float(g.overdrive_timer) > 0.0
	var active_t: float = float(g.overdrive_timer) if active else 0.0
	return {
		"key": key,
		"ready": cd <= 0.001,
		"cd": cd,
		"cooldown": float(def.get("cooldown", 0.0)),
		"active": active,
		"active_t": active_t,
		"duration": float(def.get("duration", 0.0)),
		"can_cast": can_cast_skill(key),
	}
