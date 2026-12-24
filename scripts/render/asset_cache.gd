extends RefCounted
## 渲染贴图缓存与背景适配工具（从 renderer.gd 抽离，只读 UITheme 资源）。

const UITheme := preload("res://scripts/ui_theme.gd")

var bg_tex_cache: Dictionary = {}


func tower_sheet_tex(type_key: String, force_fallback: bool) -> Texture2D:
	if force_fallback:
		return null
	var tex: Texture2D = UITheme.tower_sheet_art(type_key)
	if tex == null:
		tex = UITheme.tower_art(type_key)
	return tex


func tower_evo_tex(type_key: String, branch_key: String, level: int, force_fallback: bool) -> Texture2D:
	if force_fallback:
		return null
	return UITheme.tower_evo_sheet_art(type_key, branch_key, level)


func enemy_sheet_tex(kind: String, force_fallback: bool) -> Texture2D:
	if force_fallback:
		return null
	var tex: Texture2D = UITheme.enemy_sheet_art(kind)
	if tex == null:
		tex = UITheme.enemy_art(kind)
	return tex


func boss_variant_sheet_tex(variant_key: String, force_fallback: bool) -> Texture2D:
	if force_fallback:
		return null
	if variant_key != "":
		var vtex: Texture2D = UITheme.art_tex("enemy_sheet:boss_" + variant_key)
		if vtex != null:
			return vtex
		var vstill: Texture2D = UITheme.art_tex("enemy:boss_" + variant_key)
		if vstill != null:
			return vstill
	return enemy_sheet_tex("boss", false)


func has_boss_variant_tex(variant_key: String, force_fallback: bool) -> bool:
	if force_fallback or variant_key == "":
		return false
	return UITheme.art_tex("enemy_sheet:boss_" + variant_key) != null or UITheme.art_tex("enemy:boss_" + variant_key) != null


func prop_sheet_tex(key: String, force_fallback: bool) -> Texture2D:
	if force_fallback:
		return null
	var tex: Texture2D = UITheme.prop_sheet_art(key)
	if tex == null:
		tex = UITheme.prop_art(key)
	return tex


func prop_art_tex(key: String, force_fallback: bool) -> Texture2D:
	if force_fallback:
		return null
	return UITheme.prop_art(key)


func fx_tex(key: String, force_fallback: bool) -> Texture2D:
	if force_fallback:
		return null
	return UITheme.fx_art(key)


static func map_art_key(map: Dictionary, style: String) -> String:
	var mid: String = str(map.get("id", style))
	if not UITheme.ART_FILES.has("map:" + mid):
		mid = style
	if not UITheme.ART_FILES.has("map:" + mid):
		mid = "petri"
	return mid


func bg_texture_for(key: String, override_enabled: bool, override_tex: Texture2D) -> Texture2D:
	if override_enabled:
		return override_tex
	if bg_tex_cache.has(key):
		return bg_tex_cache[key]
	var tex: Texture2D = UITheme.map_bg_art(key)
	bg_tex_cache[key] = tex
	return tex


static func cover_src_rect(tex_size: Vector2, dst_size: Vector2) -> Rect2:
	var ta: float = tex_size.x / maxf(tex_size.y, 0.001)
	var da: float = dst_size.x / maxf(dst_size.y, 0.001)
	if ta > da:
		var w: float = tex_size.y * da
		return Rect2((tex_size.x - w) * 0.5, 0.0, w, tex_size.y)
	var h: float = tex_size.x / maxf(da, 0.001)
	return Rect2(0.0, (tex_size.y - h) * 0.5, tex_size.x, h)


static func map_veil_alpha(key: String) -> float:
	match key:
		"vessel":
			return 0.48
		"lymph":
			return 0.34
		"marrow":
			return 0.32
		_:
			return 0.30
