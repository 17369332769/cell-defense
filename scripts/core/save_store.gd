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
