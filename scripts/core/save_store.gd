extends RefCounted
## 核心子模块 · 最高分存档：本地 JSON 读写与按地图/难度/模式查询（由 scripts/game.gd 门面持有）。
const Data := preload("res://scripts/data.gd")

var g  # 宿主 scripts/game.gd 实例


func _init(host = null) -> void:
	g = host


func _load_highscores() -> void:
	g.highscores = {}
	if g.highscores_path == "":
		return
	if not FileAccess.file_exists(g.highscores_path):
		return
	var f: FileAccess = FileAccess.open(g.highscores_path, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return
	var parsed = json.data
	if not (parsed is Dictionary):
		return
	var clean: Dictionary = {}
	for k in parsed.keys():
		if not (k is String):
			continue
		var v = parsed[k]
		if not (v is Dictionary):
			continue
		var sc = v.get("score", 0)
		var wv = v.get("wave", 0)
		var st = v.get("stars", 0)
		if not ((sc is int or sc is float) and (wv is int or wv is float) and (st is int or st is float)):
			continue
		clean[k] = {"score": int(sc), "wave": int(wv), "stars": int(st)}
	g.highscores = clean


func _save_highscores() -> void:
	if g.highscores_path == "":
		return
	var f: FileAccess = FileAccess.open(g.highscores_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(g.highscores))
	f.close()


func get_best(map_id: String, difficulty_key: String, mode_str: String) -> Dictionary:
	var key: String = "%s|%s|%s" % [map_id, difficulty_key, mode_str]
	var entry = g.highscores.get(key, {}) if g.highscores is Dictionary else {}
	if not (entry is Dictionary):
		return {"score": 0, "wave": 0, "stars": 0}
	return {
		"score": int(entry.get("score", 0)),
		"wave": int(entry.get("wave", 0)),
		"stars": int(entry.get("stars", 0)),
	}


# ── v19：对局断点自动存档与续关 ──────────────────────────────

const DEFAULT_AUTOSAVE_PATH := "user://run_autosave.json"


func _effective_autosave_path() -> String:
	var ap: String = str(g.autosave_path)
	if ap == "":
		return ""
	# 测试隔离：当测试改写了 highscores_path 但未显式指定 autosave_path 时，不触碰真实用户存档
	if ap == DEFAULT_AUTOSAVE_PATH and str(g.highscores_path) != Data.HIGHSCORES_PATH:
		return ""
	return ap


func save_run_autosave() -> bool:
	var path: String = _effective_autosave_path()
	if path == "":
		return false
	if int(g.wave) < 1 or (str(g.state) != "ready" and str(g.state) != "fighting"):
		return false
	var tlist: Array = []
	for t in g.towers:
		if not (t is Dictionary):
			continue
		var c: Vector2i = t.get("cell", Vector2i(-1, -1))
		tlist.append({
			"type": str(t.get("type", "neutrophil")),
			"cx": c.x, "cy": c.y,
			"level": clampi(int(t.get("level", 1)), 1, Data.MAX_TOWER_LEVEL),
			"branch": str(t.get("branch", "")),
			"spent": int(t.get("spent", 0)),
			"kills": int(t.get("kills", 0)),
			"damage_dealt": float(t.get("damage_dealt", 0.0)),
			"target_mode": str(t.get("target_mode", "first")),
			"fresh": bool(t.get("fresh", false)),
		})
	var payload: Dictionary = {
		"version": 1,
		"map_index": int(g.map_index),
		"difficulty_index": int(g.difficulty_index),
		"mode": str(g.mode),
		"wave": int(g.wave),
		"gold": int(g.gold),
		"health": int(g.health),
		"score": int(g.score),
		"elapsed_time": float(g.elapsed_time),
		"wave_auto_mode": str(g.wave_auto_mode),
		"skill_cooldowns": (g.skill_cooldowns as Dictionary).duplicate(true),
		"towers": tlist,
		"stats": (g.stats as Dictionary).duplicate(true),
	}
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload))
	f.close()
	return true


func clear_run_autosave() -> void:
	var path: String = _effective_autosave_path()
	if path == "":
		return
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func load_run_autosave_raw() -> Dictionary:
	var path: String = _effective_autosave_path()
	if path == "" or not FileAccess.file_exists(path):
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt: String = f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(txt) != OK:
		return {}
	var d = json.data
	if not (d is Dictionary):
		return {}
	var wv: int = int(d.get("wave", 0))
	var mi: int = int(d.get("map_index", -1))
	var hp: int = int(d.get("health", 0))
	if wv < 1 or hp <= 0 or mi < 0 or mi >= Data.MAPS.size():
		return {}
	return d


func get_run_autosave_summary() -> Dictionary:
	var d: Dictionary = load_run_autosave_raw()
	if d.is_empty():
		return {}
	var mi: int = clampi(int(d.get("map_index", 0)), 0, Data.MAPS.size() - 1)
	var di: int = clampi(int(d.get("difficulty_index", 1)), 0, Data.DIFFICULTIES.size() - 1)
	var mode_s: String = "endless" if str(d.get("mode", "normal")) == "endless" else "normal"
	return {
		"wave": int(d.get("wave", 1)),
		"map_index": mi,
		"map_name": str(Data.MAPS[mi].get("name", "")),
		"difficulty_name": str(Data.DIFFICULTIES[di].get("name", "")),
		"mode": mode_s,
		"health": int(d.get("health", Data.MAX_HEALTH)),
		"gold": int(d.get("gold", 0)),
		"towers_count": (d.get("towers", []) as Array).size() if (d.get("towers", null) is Array) else 0,
	}


func resume_run_autosave() -> bool:
	var d: Dictionary = load_run_autosave_raw()
	if d.is_empty():
		return false
	var mi: int = clampi(int(d.get("map_index", 0)), 0, Data.MAPS.size() - 1)
	var di: int = clampi(int(d.get("difficulty_index", 1)), 0, Data.DIFFICULTIES.size() - 1)
	var mode_s: String = "endless" if str(d.get("mode", "normal")) == "endless" else "normal"
	g.difficulty_index = di
	g.difficulty = Data.DIFFICULTIES[di]
	g.mode = mode_s
	g._apply_map_meta(mi)
	g._reset_runtime()
	g.state = "ready"
	g.paused = false
	g.speed = 1.0
	g.wave = maxi(1, int(d.get("wave", 1)))
	g.gold = maxi(0, int(d.get("gold", 0)))
	g.health = clampi(int(d.get("health", Data.MAX_HEALTH)), 1, Data.MAX_HEALTH)
	g.score = maxi(0, int(d.get("score", 0)))
	g.elapsed_time = maxf(0.0, float(d.get("elapsed_time", 0.0)))
	g.ready_timer = Data.AUTO_WAVE_DELAY
	g.auto_wave_brake = ""
	var wam: String = str(d.get("wave_auto_mode", "auto"))
	if wam == "auto" or wam == "fast" or wam == "manual":
		g.wave_auto_mode = wam
	var scd = d.get("skill_cooldowns", null)
	if scd is Dictionary:
		for sk in Data.SKILL_ORDER:
			g.skill_cooldowns[sk] = maxf(0.0, float(scd.get(sk, 0.0)))
	var st_raw = d.get("stats", null)
	if st_raw is Dictionary:
		g.stats["kills"] = int(st_raw.get("kills", 0))
		g.stats["gold_earned"] = int(st_raw.get("gold_earned", 0))
		g.stats["towers_built"] = int(st_raw.get("towers_built", 0))
		g.stats["damage_dealt"] = float(st_raw.get("damage_dealt", 0.0))
		g.stats["leaks"] = int(st_raw.get("leaks", 0))
		g.stats["max_combo"] = int(st_raw.get("max_combo", 0))
		if st_raw.get("wave_log", null) is Array:
			g.stats["wave_log"] = (st_raw["wave_log"] as Array).duplicate(true)
		if st_raw.get("damage_by_tower", null) is Dictionary:
			g.stats["damage_by_tower"] = (st_raw["damage_by_tower"] as Dictionary).duplicate(true)
	var tlist = d.get("towers", null)
	if tlist is Array:
		for tr in tlist:
			if not (tr is Dictionary):
				continue
			var tk: String = str(tr.get("type", ""))
			if not Data.TOWERS.has(tk):
				continue
			var cell := Vector2i(int(tr.get("cx", -1)), int(tr.get("cy", -1)))
			if not Data.cell_in_bounds(cell) or cell == g.map.entry or cell == g.map.exit or Data.map_cell_blocked(g.map, cell):
				continue
			var lvl: int = clampi(int(tr.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
			var br: String = str(tr.get("branch", "")) if lvl >= 2 else ""
			var cfg: Dictionary = Data.tower_config(tk, lvl, br)
			var def: Dictionary = Data.TOWERS[tk]
			var tid: int = g._next_id
			g._next_id += 1
			var tm: String = str(tr.get("target_mode", "first"))
			if not Data.TARGET_PRIORITIES.has(tm):
				tm = "first"
			var tw: Dictionary = {
				"id": tid,
				"type": tk,
				"cell": cell,
				"pos": Data.cell_center(cell),
				"branch": br,
				"level": lvl,
				"cooldown": 0.0,
				"cooldown_max": float(cfg.cooldown),
				"damage": float(cfg.damage),
				"range": float(cfg.range),
				"spent": maxi(int(def.cost), int(tr.get("spent", int(def.cost)))),
				"kills": maxi(0, int(tr.get("kills", 0))),
				"aim_angle": 0.0,
				"fire_flash": 0.0,
				"target_mode": tm,
				"damage_dealt": maxf(0.0, float(tr.get("damage_dealt", 0.0))),
				"fresh": bool(tr.get("fresh", false)),
			}
			g.towers.append(tw)
			g._tower_by_id[tid] = tw
	g.layout_version += 1
	g._aura_dirty = true
	g._path._rebuild_flow()
	g.event.emit("restart", {})
	return true
