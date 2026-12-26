extends RefCounted
## 细胞阵地 —— 菜单与主流程视图（v15 极简主屏 + 单图轮播备战弹窗 + 输入/帧更新调度）。
const Data := preload("res://scripts/data.gd")
const UI := preload("res://scripts/ui_theme.gd")

var u  # host UI (scripts/ui.gd Node2D)



func _init(host = null) -> void:
	u = host

func select_build(type_key: String) -> void:
	if not Data.TOWERS.has(type_key):
		return
	u.selected_build_type = type_key
	u.selected_tower = {}
	u._sell_confirm_tid = -1
	u._sell_confirm_t = 0.0
	u._flash_press("card_%d" % Data.TOWER_ORDER.find(type_key))
	u._sfx("select")


## v19：退出建造模式进入「空手浏览态」（光标无建塔虚影，点击空地绝不误建）
func clear_build_selection() -> void:
	if u.selected_build_type == "":
		return
	u.selected_build_type = ""
	u._sfx("click")


## v17：顶栏暂停按钮 / P 键 = 纯战术暂停（冻结敌人与倒计时，不弹全屏遮罩）；菜单弹窗开启时则关闭并继续战斗
func toggle_pause() -> void:
	if u.game == null:
		return
	if u.game.state != "ready" and u.game.state != "fighting":
		return
	if u.pause_menu_open:
		u._flash_press("pause")
		close_pause_menu(true)
		return
	u.game.paused = not bool(u.game.paused)
	if not u.game.paused:
		u._pause_drag = ""
	u._flash_press("pause")
	u._sfx("click")


## v17：设置 / 菜单弹窗（与战术暂停解耦）
func is_pause_menu_open() -> bool:
	return u.pause_menu_open


func open_pause_menu() -> void:
	if u.game == null:
		return
	if u.game.state != "ready" and u.game.state != "fighting":
		return
	if u.pause_menu_open:
		return
	u._paused_before_menu = bool(u.game.paused)
	u.pause_menu_open = true
	u.game.paused = true
	u.selected_tower = {}
	u._pause_drag = ""
	u._panel_anim_t["pause"] = 0.0
	u._panel_flags["pause"] = true
	u._sfx("panel_open")


## 关闭菜单弹窗：resume_game=true 强制恢复战斗；否则恢复到打开菜单前的暂停状态
func close_pause_menu(resume_game: bool = false) -> void:
	if u.game == null:
		return
	if not u.pause_menu_open:
		u._pause_drag = ""
		return
	u.pause_menu_open = false
	u._panel_flags["pause"] = false
	u._panel_anim_t["pause"] = 0.0
	u.game.paused = false if resume_game else u._paused_before_menu
	u._paused_before_menu = false
	u._pause_drag = ""
	u._sfx("panel_close")


func toggle_pause_menu() -> void:
	if u.pause_menu_open:
		close_pause_menu(true)
	else:
		open_pause_menu()


## v18：读取技能状态（兼容核心 game.skill_state 的 cd/cooldown/active_t/duration 与旧 MockGame 字段）
func _normalize_skill_state(raw: Dictionary, key: String) -> Dictionary:
	var def: Dictionary = Data.skill_def(key)
	var cd: float = 0.0
	var cd_max: float = float(def.get("cooldown", 1.0))
	if raw.has("cd"):
		cd = maxf(0.0, float(raw.get("cd", 0.0)))
		cd_max = maxf(0.1, float(raw.get("cooldown", raw.get("cooldown_max", cd_max))))
	else:
		cd = maxf(0.0, float(raw.get("cooldown", raw.get("cooldown_left", 0.0))))
		cd_max = maxf(0.1, float(raw.get("cooldown_max", cd_max)))
	var dur_max: float = maxf(0.1, float(raw.get("duration_max", raw.get("duration", def.get("duration", 1.0)))))
	var dur_left: float = maxf(0.0, float(raw.get("active_t", raw.get("duration_left", raw.get("active_left", raw.get("remaining_active", 0.0))))))
	return {
		"cooldown": cd, "cooldown_max": cd_max,
		"active": bool(raw.get("active", dur_left > 0.0)),
		"duration_left": dur_left, "duration_max": dur_max,
		"can_cast": bool(raw.get("can_cast", raw.get("ready", false))),
	}


func _skill_state(key: String) -> Dictionary:
	var def: Dictionary = Data.skill_def(key)
	if u.game == null:
		return {"cooldown": 0.0, "cooldown_max": float(def.get("cooldown", 1.0)), "active": false, "duration_left": 0.0, "duration_max": float(def.get("duration", 1.0)), "can_cast": false}
	if u.game.has_method("skill_state"):
		var raw = u.game.skill_state(key)
		if raw is Dictionary:
			var out: Dictionary = _normalize_skill_state(raw, key)
			out["can_cast"] = bool(out["can_cast"]) and not bool(u.game.paused)
			return out
	# 回退：读取 skill_cooldowns / overdrive_timer（无 skill_state 的旧 mock）
	var cd: float = 0.0
	var cds = u.game.get("skill_cooldowns")
	if cds is Dictionary:
		cd = maxf(0.0, float((cds as Dictionary).get(key, 0.0)))
	var dur_max: float = float(def.get("duration", 1.0))
	var od_raw = u.game.get("overdrive_timer")
	var od_left: float = maxf(0.0, float(od_raw)) if od_raw != null else 0.0
	var active: bool = key == "overdrive" and od_left > 0.0
	var dur_left: float = od_left if active else 0.0
	var can: bool = false
	if u.game.has_method("can_cast_skill"):
		can = bool(u.game.can_cast_skill(key))
	else:
		can = str(u.game.state) == "fighting" and cd <= 0.0 and not bool(u.game.paused)
	can = can and not bool(u.game.paused)
	return {"cooldown": cd, "cooldown_max": float(def.get("cooldown", 1.0)), "active": active, "duration_left": dur_left, "duration_max": dur_max, "can_cast": can}


## v18：释放主动技能（main 的 Q/E 与鼠标点击技能槽共用）——成功按下反馈；失败轻抖动 + error + 简短漂浮提示
func trigger_skill(key: String) -> bool:
	var idx: int = Data.SKILL_ORDER.find(key)
	if idx < 0 or u.game == null:
		return false
	var btn_id: String = "skill_%d" % idx
	var state: String = str(u.game.state)
	if state == "fighting" and not bool(u.game.paused) and u.game.has_method("cast_skill") and bool(u.game.cast_skill(key)):
		u._flash_press(btn_id)
		return true
	# 失败反馈：轻抖动 + error 音 + 上方简短漂浮提示
	u._shake_id = btn_id
	u._shake_t = u.SHAKE_DUR
	u._sfx("error")
	var st: Dictionary = _skill_state(key)
	var tip: String = ""
	if state != "ready" and state != "fighting":
		tip = "战斗开始后可用"
	elif bool(u.game.paused):
		tip = "暂停中"
	elif float(st.get("cooldown", 0.0)) > 0.0:
		tip = "冷却中 %ds" % int(ceil(float(st.get("cooldown", 0.0))))
	elif state == "ready":
		tip = "战斗开始后可用"
	elif key == "cryo_pulse" and u.game.has_method("enemy_count_remaining") and int(u.game.enemy_count_remaining()) <= 0:
		tip = "场上暂无病原体"
	else:
		tip = "当前无法释放"
	var rect: Rect2 = u.skill_rect(idx)
	var anchor := Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y - 6.0)
	var half_w: float = (u._text_w(tip, 12) + 24.0) * 0.5
	anchor.x = clampf(anchor.x, 8.0 + half_w, Data.VIEW_SIZE.x - 8.0 - half_w)
	anchor.y = clampf(anchor.y, 30.0, Data.VIEW_SIZE.y - 12.0)
	u._toast_text = tip
	u._toast_t = u.TOAST_DUR
	u._toast_pos = anchor
	return false


func cycle_speed() -> void:
	if u.game == null:
		return
	if u.game.state != "ready" and u.game.state != "fighting":
		return
	if u.game.speed < 1.5:
		u.game.speed = 2.0
	elif u.game.speed < 2.5:
		u.game.speed = 3.0
	else:
		u.game.speed = 1.0
	u._flash_press("speed")
	u._sfx("click")


func request_restart() -> void:
	if u.game == null:
		return
	u.game.restart()
	u.selected_tower = {}
	u.selected_build_type = "neutrophil"
	u._boss_warn_t = 0.0
	u._boss_warn_variant = ""
	u._banner_dismissed_wave = -1
	u.pause_menu_open = false
	u._paused_before_menu = false
	u._panel_flags["pause"] = false
	u._panel_anim_t["pause"] = 0.0
	u.menu_prep_open = false
	u.codex_open = false
	u.damage_drawer_open = false
	u.result_tab = "waves"
	u._pause_drag = ""
	u._clear_feedback_state()
	u.game.emit_sfx("click")


## v16：手动点 × 收起本准备期的波次预告条（记录当前 wave，下一波准备期自动恢复）
func dismiss_ready_banner() -> void:
	if u.game == null:
		return
	u._banner_dismissed_wave = int(u.game.wave)


## main 把 game.event 转发到这里：boss_spawn 触发警告横幅（v14b 记录变体 key），restart 清掉残留状态，其余安全忽略。
func on_event(kind: String, data: Dictionary) -> void:
	if kind == "boss_spawn":
		u._boss_warn_t = u.BOSS_WARN_DURATION
		u._boss_warn_variant = str(data.get("variant", ""))
		# 兼容旧事件不带 variant：按当前波次推导（仅当 game 存在且波次 > 0）
		if u._boss_warn_variant == "" and u.game != null:
			var cur_wave: int = int(_game_get("wave", 0))
			if cur_wave > 0:
				u._boss_warn_variant = str(Data.boss_variant_for_wave(cur_wave).get("key", ""))
	elif kind == "restart":
		u._boss_warn_t = 0.0
		u._boss_warn_variant = ""
		u._banner_dismissed_wave = -1
		u.pause_menu_open = false
		u._paused_before_menu = false
		u._panel_flags["pause"] = false
		u._panel_anim_t["pause"] = 0.0
		u.menu_prep_open = false
		u.codex_open = false
		u.result_tab = "waves"
		u._pause_drag = ""
		u._clear_feedback_state()
	elif kind == "wave_start":
		u._banner_dismissed_wave = -1


## v15：备战弹窗点击处理（关闭 / 左右切图 / 圆点直达 / 难度 / 模式 / 进入战场 / 点面板外关闭）
func _handle_prep_click(pos: Vector2) -> void:
	if u.prep_close_rect().has_point(pos):
		u._flash_press("prep_close")
		u.close_menu_prep()
		return
	if u.prep_prev_map_rect().has_point(pos):
		_prep_cycle_map(-1)
		return
	if u.prep_next_map_rect().has_point(pos):
		_prep_cycle_map(1)
		return
	for i in range(Data.MAPS.size()):
		if map_dot_rect(i).has_point(pos):
			u._flash_press("map_dot_%d" % i)
			if i != _current_map_index():
				u.game.select_map(i)
				u._sfx("select")
			return
	for i in range(Data.DIFFICULTIES.size()):
		if u.difficulty_rect(i).has_point(pos):
			u._flash_press("diff_%d" % i)
			u.game.select_difficulty(i)
			u._sfx("select")
			return
	for i in range(Data.MODES.size()):
		if u.mode_rect(i).has_point(pos):
			u._flash_press("mode_%d" % i)
			u.game.select_mode(str(Data.MODES[i]["key"]))
			u._sfx("select")
			return
	if u.prep_start_rect().has_point(pos):
		start_from_prep()
		return
	if not u.PREP_PANEL_RECT.has_point(pos):
		u.close_menu_prep()
		return
	# 面板内空白：只消费，不穿透


func handle_click(pos: Vector2) -> bool:
	if u.game == null:
		return false
	u._overlay_view._ensure_tutorial_loaded()
	var state: String = u.game.state

	# 0. v7 免疫手册打开时优先处理，绝不穿透到底层按钮/战场
	if u.codex_open:
		u._codex_view._handle_codex_click(pos)
		return true

	# 0b. 新手引导：只有“跳过引导”按钮消费点击，面板其余区域照常透传
	if u._overlay_view._tutorial_visible_for_state() and u.tutorial_skip_rect().has_point(pos):
		u._overlay_view.skip_tutorial()
		u._flash_press("tutorial_skip")
		u._sfx("click")
		return true

	# 1. 标题页：地图卡 / 难度 / 模式 / 开始按钮，其余点击也整页消费
	if state == "menu":
		if u.menu_prep_open:
			_handle_prep_click(pos)
			return true
		# 极简主屏：只响应 开始防御 / 演武场 / 免疫手册；点击空白只消费不误触
		if u.showcase_button_rect().has_point(pos):
			u._flash_press("showcase_btn")
			u._sfx("select")
			u.showcase_requested.emit()
			return true
		if u.codex_button_rect().has_point(pos):
			u._flash_press("codex_btn")
			u.open_codex()
			return true
		if u.MENU_START_RECT.has_point(pos):
			u._flash_press("start")
			u.open_menu_prep()
		elif _has_run_autosave() and u.menu_resume_clear_rect().has_point(pos):
			if u.game.has_method("clear_run_autosave"):
				u.game.clear_run_autosave()
			u._flash_press("menu_resume_clear")
			u._sfx("click")
		elif _has_run_autosave() and u.menu_resume_rect().has_point(pos):
			u._flash_press("menu_resume")
			resume_from_menu()
		return true

	# 2. 结算页：整页消费（再来一局 / 更换地图·难度 / 标签切换）
	if state == "won" or state == "lost":
		if u.RESULT_RESTART_RECT.has_point(pos):
			u._flash_press("again")
			request_restart()
		elif u.RESULT_MENU_RECT.has_point(pos):
			u._flash_press("to_menu")
			_back_to_menu()
		else:
			for i in range(2):
				if u.result_tab_rect(i).has_point(pos):
					u.result_tab = "waves" if i == 0 else "damage"
					u._flash_press("result_tab_%d" % i)
					u._sfx("select")
					break
		return true

	# 3. 设置/菜单弹窗（v17：仅 pause_menu_open 时弹出并拦截；战术暂停 game.paused 不拦截）
	if u.pause_menu_open:
		if u.PAUSE_RESUME_RECT.has_point(pos):
			u._flash_press("resume")
			close_pause_menu(true)
		elif u.PAUSE_RESTART_RECT.has_point(pos):
			u._flash_press("pause_restart")
			request_restart()
		elif u.PAUSE_BACK_RECT.has_point(pos):
			u._flash_press("pause_back")
			_back_to_menu()
		elif u.codex_button_rect().has_point(pos):
			u._flash_press("codex_btn")
			u.open_codex()
		elif u.pause_music_slider_rect().has_point(pos):
			u._pause_drag = "music"
			u._overlay_view._apply_volume_from_x("music", pos.x, false)
		elif u.pause_sfx_slider_rect().has_point(pos):
			u._pause_drag = "sfx"
			u._overlay_view._apply_volume_from_x("sfx", pos.x, true)
		else:
			var handled_pref: bool = false
			var dmg_keys: Array = ["all", "heavy", "off"]
			var wave_keys: Array = ["auto", "fast", "manual"]
			for pi in range(3):
				if u.pause_dmg_mode_rect(pi).has_point(pos):
					u.damage_number_mode = str(dmg_keys[pi])
					u.save_ui_prefs()
					u._flash_press("pause_dmg_%d" % pi)
					u._sfx("select")
					handled_pref = true
					break
				if u.pause_wave_mode_rect(pi).has_point(pos):
					if u.game.has_method("set_wave_auto_mode"):
						u.game.set_wave_auto_mode(str(wave_keys[pi]))
					u.save_ui_prefs()
					u._flash_press("pause_wave_%d" % pi)
					u._sfx("select")
					handled_pref = true
					break
			if not handled_pref and not u.PAUSE_PANEL_RECT.has_point(pos):
				# 点弹窗外遮罩：关闭并恢复到打开菜单前的暂停状态
				close_pause_menu()
		return true

	if state != "ready" and state != "fighting":
		return false

	# 3b. v16 波次预告细条：仅右侧 × 按钮消费点击，正文完全穿透战场
	if u._overlay_view.ready_banner_visible() and u.ready_banner_close_rect().has_point(pos):
		dismiss_ready_banner()
		u._sfx("select")
		u._flash_press("ready_banner_close")
		return true

	# 3c. v18 左下主动技能槽（战术暂停下可点但不释放、不耗冷却；菜单弹窗打开时已在上面拦截）
	for i in range(Data.SKILL_ORDER.size()):
		if u.skill_rect(i).has_point(pos):
			trigger_skill(Data.SKILL_ORDER[i])
			return true
	# 3d. v19 右下局内实时伤害统计折叠开关与展开面板
	if u.damage_drawer_toggle_rect().has_point(pos):
		u.toggle_damage_drawer()
		return true
	if u.damage_drawer_open and u.damage_drawer_rect().has_point(pos):
		return true

	# 4. 顶部栏：整条消费
	if pos.y <= Data.FIELD_TOP:
		if state == "ready" and u.call_wave_rect().has_point(pos):
			u._flash_press("call_wave")
			# v19：准备期战术暂停下点「召唤下一波」自动解除暂停并立刻开波
			if bool(u.game.paused):
				u.game.paused = false
			if u.game.call_next_wave():
				u._sfx("click")
		elif u.speed_rect().has_point(pos):
			u._flash_press("speed")
			cycle_speed()
		elif u.pause_rect().has_point(pos):
			u._flash_press("pause")
			toggle_pause()
		elif u.mute_rect().has_point(pos):
			u._flash_press("mute")
			u.emit_signal("mute_requested")
			u._sfx("click")
		elif u.menu_button_rect().has_point(pos):
			u._flash_press("menu_btn")
			open_pause_menu()
		return true

	# 5. 底部建造栏：整条消费
	if pos.y >= Data.FIELD_BOTTOM:
		for i in range(Data.TOWER_ORDER.size()):
			if u.card_rect(i).has_point(pos):
				var type_key: String = Data.TOWER_ORDER[i]
				select_build(type_key)
				var cost: int = int(Data.TOWERS.get(type_key, {}).get("cost", 0))
				if int(u.game.gold) < cost:
					u._hud_view.notify_insufficient_gold("card_%d" % i, cost - int(u.game.gold), u.card_rect(i).get_center() - Vector2(0, 46))
				break
		return true

	# 6. 已选塔详情面板：整个面板内点击都消费（分支按钮 / 升级 / 出售）
	if not u.selected_tower.is_empty() and u.selected_panel_rect().has_point(pos):
		u._panel_view._handle_panel_click(pos)
		return true

	# 7. 战场区域：点战场空白/格子时自动收起展开的伤害榜浮层，并把点击透传给 main
	if u.damage_drawer_open:
		u.damage_drawer_open = false
	return false


func is_over_ui(pos: Vector2) -> bool:
	if u.game == null:
		return false
	if u.codex_open:
		return true
	var state: String = u.game.state
	if state == "menu" or state == "won" or state == "lost" or u.pause_menu_open:
		return true
	if state != "ready" and state != "fighting":
		return false
	if u._overlay_view._tutorial_visible_for_state() and u.tutorial_skip_rect().has_point(pos):
		return true
	# v16：预告细条仅 × 按钮算 UI 命中，正文穿透（不影响建塔预览/选塔）
	if u._overlay_view.ready_banner_visible() and u.ready_banner_close_rect().has_point(pos):
		return true
	# v18：左下技能槽算 UI 命中
	for i in range(Data.SKILL_ORDER.size()):
		if u.skill_rect(i).has_point(pos):
			return true
	# v19：右下实时伤害榜按钮与展开抽屉算 UI 命中
	if u.damage_drawer_toggle_rect().has_point(pos):
		return true
	if u.damage_drawer_open and u.damage_drawer_rect().has_point(pos):
		return true
	if pos.y <= Data.FIELD_TOP or pos.y >= Data.FIELD_BOTTOM:
		return true
	if not u.selected_tower.is_empty() and u.selected_panel_rect().has_point(pos):
		return true
	return false


# ── 公开的布局矩形（绘制、点击命中、测试共用）──────────

## 4 个轮播圆点指示器（y 中心 348；当前选中拉长为 26px 胶囊，其余 10px 小圆点，间距 8）
func map_dot_rect(index: int) -> Rect2:
	var n: int = Data.MAPS.size()
	if index < 0 or index >= n:
		return Rect2()
	var cur: int = _current_map_index()
	var ws: Array = []
	var total_w: float = 0.0
	for i in range(n):
		var w: float = 26.0 if i == cur else 10.0
		ws.append(w)
		total_w += w
	total_w += 8.0 * float(maxi(0, n - 1))
	var x: float = Data.VIEW_SIZE.x * 0.5 - total_w * 0.5
	for i in range(n):
		var ww: float = float(ws[i])
		if i == index:
			return Rect2(x, u.PREP_DOT_CY - 5.0, ww, 10.0)
		x += ww + 8.0
	return Rect2()


## 进入战场：关闭备战窗，清空选中/警告状态（与旧主屏「开始防御」开场流程一致）
func start_from_prep() -> void:
	if u.game == null:
		return
	u.menu_prep_open = false
	u.selected_tower = {}
	u.selected_build_type = "neutrophil"
	u._boss_warn_t = 0.0
	u._boss_warn_variant = ""
	u._banner_dismissed_wave = -1
	u.pause_menu_open = false
	u._paused_before_menu = false
	u._panel_flags["pause"] = false
	u._panel_anim_t["pause"] = 0.0
	u.codex_open = false
	u.result_tab = "waves"
	u._pause_drag = ""
	u._flash_press("prep_start")
	u.game.start_game()
	u._sfx("click")


## 备战窗键盘：Esc 关闭；←/A 上一张图、→/D 下一张图；↑/W 上一档难度、↓/S 下一档难度；
## 1-3 直达难度；Tab 切换模式；Enter/小键盘 Enter/空格 进入战场
func handle_prep_key(keycode: int) -> bool:
	if u.game == null or not u.menu_prep_open or str(u.game.state) != "menu":
		return false
	match keycode:
		KEY_ESCAPE:
			u.close_menu_prep()
			return true
		KEY_LEFT, KEY_A:
			_prep_cycle_map(-1)
			return true
		KEY_RIGHT, KEY_D:
			_prep_cycle_map(1)
			return true
		KEY_UP, KEY_W:
			_prep_cycle_difficulty(-1)
			return true
		KEY_DOWN, KEY_S:
			_prep_cycle_difficulty(1)
			return true
		KEY_1, KEY_2, KEY_3:
			var di: int = keycode - KEY_1
			if di >= 0 and di < Data.DIFFICULTIES.size():
				_prep_select_difficulty(di)
				return true
		KEY_TAB:
			_prep_cycle_mode(1)
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			start_from_prep()
			return true
	return false


## 循环切换当前地图（delta = -1 上一张 / +1 下一张），发 select 音效
func _prep_cycle_map(delta: int) -> void:
	if u.game == null:
		return
	var n: int = Data.MAPS.size()
	if n <= 0:
		return
	var nxt: int = posmod(_current_map_index() + delta, n)
	u.game.select_map(nxt)
	u._flash_press("prep_prev" if delta < 0 else "prep_next")
	u._sfx("select")


## 备战窗：切换难度（delta = -1 更简单 / +1 更难），循环并同步按钮按下反馈
func _prep_cycle_difficulty(delta: int) -> void:
	if u.game == null:
		return
	var n: int = Data.DIFFICULTIES.size()
	if n <= 0:
		return
	_prep_select_difficulty(posmod(_current_difficulty_index() + delta, n))


## 备战窗：直达指定难度（键盘 ↑/↓ 与 1-3 共用）
func _prep_select_difficulty(idx: int) -> void:
	if u.game == null:
		return
	if idx < 0 or idx >= Data.DIFFICULTIES.size():
		return
	u.game.select_difficulty(idx)
	u._flash_press("diff_%d" % idx)
	u._sfx("select")


## 备战窗：循环切换模式（普通 / 无尽），同步按钮按下反馈
func _prep_cycle_mode(delta: int) -> void:
	if u.game == null:
		return
	var n: int = Data.MODES.size()
	if n <= 0:
		return
	var nxt: int = posmod(_mode_index(_current_mode()) + delta, n)
	u.game.select_mode(str(Data.MODES[nxt].get("key", "")))
	u._flash_press("mode_%d" % nxt)
	u._sfx("select")


## 按住音量滑条拖动调节（松开左键 / 离开暂停页自动结束拖动）
func _input(event: InputEvent) -> void:
	if u._pause_drag == "":
		return
	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			u._pause_drag = ""
		return
	if event is InputEventMouseMotion:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			u._pause_drag = ""
			return
		if u.game == null or not u.pause_menu_open:
			u._pause_drag = ""
			return
		var kind: String = u._pause_drag
		u._overlay_view._apply_volume_from_x(kind, float(event.position.x), false)


# ── 点击内部处理 ────────────────────────────────────────

## 返回标题页（保留地图/难度/模式选择）：清空选中与待建塔，发 click
func _back_to_menu() -> void:
	if u.game == null:
		return
	u.selected_tower = {}
	u.selected_build_type = "neutrophil"
	u._boss_warn_t = 0.0
	u._boss_warn_variant = ""
	u._banner_dismissed_wave = -1
	u.pause_menu_open = false
	u._paused_before_menu = false
	u._panel_flags["pause"] = false
	u._panel_anim_t["pause"] = 0.0
	u.menu_prep_open = false
	u.codex_open = false
	u.damage_drawer_open = false
	u.result_tab = "waves"
	u._pause_drag = ""
	u._clear_feedback_state()
	if u.game.has_method("back_to_menu"):
		u.game.back_to_menu()
	u.game.emit_sfx("click")


# ── 帧更新：状态自清理 + Boss 计时 + 悬停 + 重绘 ────────

func _process(delta: float) -> void:
	u._time += delta
	if u._press_t > 0.0:
		u._press_t = maxf(0.0, u._press_t - delta)
		if u._press_t <= 0.0:
			u._press_id = ""
	if u._shake_t > 0.0:
		u._shake_t = maxf(0.0, u._shake_t - delta)
		if u._shake_t <= 0.0:
			u._shake_id = ""
	if u._toast_t > 0.0:
		u._toast_t = maxf(0.0, u._toast_t - delta)
	if u._gold_pop_t > 0.0:
		u._gold_pop_t = maxf(0.0, u._gold_pop_t - delta)
	if u._hp_flash_t > 0.0:
		u._hp_flash_t = maxf(0.0, u._hp_flash_t - delta)
	if u._sell_confirm_t > 0.0:
		u._sell_confirm_t = maxf(0.0, u._sell_confirm_t - delta)
		if u._sell_confirm_t <= 0.0:
			u._sell_confirm_tid = -1
	if u.game == null:
		return
	u._overlay_view._ensure_tutorial_loaded()
	u._overlay_view._tick_tutorial()
	if u._boss_warn_t > 0.0:
		u._boss_warn_t = maxf(0.0, u._boss_warn_t - delta)
	var state: String = u.game.state
	if state != "menu":
		u.menu_prep_open = false
	if state != "ready" and state != "fighting":
		u.selected_tower = {}
		u._boss_warn_t = 0.0
		u._boss_warn_variant = ""
		if u.pause_menu_open:
			u.pause_menu_open = false
			u._panel_flags["pause"] = false
			u._panel_anim_t["pause"] = 0.0
		u._paused_before_menu = false
	elif not u.selected_tower.is_empty():
		# 只认引用身份：被卖掉 / 重开后的旧引用要清掉
		var alive: bool = false
		for t in u.game.towers:
			if is_same(t, u.selected_tower):
				alive = true
				break
		if not alive:
			u.selected_tower = {}
	# 选中已放塔的音效（main 直接把塔赋给 selected_tower，这里按引用变化去抖触发）
	if not u.selected_tower.is_empty():
		if not is_same(u.selected_tower, u._prev_selected_ref):
			u._sell_confirm_tid = -1
			u._sell_confirm_t = 0.0
			if state == "ready" or state == "fighting":
				if not u.pause_menu_open:
					u._sfx("select")
		u._prev_selected_ref = u.selected_tower
	else:
		u._prev_selected_ref = null
		u._sell_confirm_tid = -1
		u._sell_confirm_t = 0.0
	if not u.pause_menu_open:
		u._pause_drag = ""
	u._hud_view._update_panel_transitions(delta)
	u._hud_view._sync_hud_feedback(delta)
	u._update_hover()
	_update_hovered_enemy(state)
	if u._hud_view._ui_needs_redraw(delta, state):
		u.queue_redraw()


## v19：检测战场鼠标悬停的病原体（不拦截点击，供轻量浮窗显示血盾与变异说明）
func _update_hovered_enemy(state: String) -> void:
	if u.game == null or state != "fighting" or u.pause_menu_open or u.codex_open:
		u._hovered_enemy = {}
		return
	var mp: Vector2 = u._mouse_pos
	if mp.y <= Data.FIELD_TOP or mp.y >= Data.FIELD_BOTTOM or is_over_ui(mp):
		u._hovered_enemy = {}
		return
	var enemies = u.game.get("enemies")
	if not (enemies is Array) or enemies.is_empty():
		u._hovered_enemy = {}
		return
	var best: Dictionary = {}
	var best_d2: float = INF
	for ev in enemies:
		if not (ev is Dictionary) or bool(ev.get("_dead", false)):
			continue
		var ep_v = ev.get("pos", null)
		if not (ep_v is Vector2):
			continue
		var ep: Vector2 = ep_v
		var hit_r: float = maxf(20.0, float(ev.get("radius", 12.0)) + 9.0)
		var d2: float = mp.distance_squared_to(ep)
		if d2 <= hit_r * hit_r and d2 < best_d2:
			best_d2 = d2
			best = ev
	u._hovered_enemy = best



func hover_at(pos: Vector2) -> String:
	if u.game == null:
		return ""
	u._overlay_view._ensure_tutorial_loaded()
	if u.codex_open:
		return u._codex_view._codex_hover_at(pos)
	var state: String = u.game.state
	if u._overlay_view._tutorial_visible_for_state() and u.tutorial_skip_rect().has_point(pos):
		return "tutorial_skip"
	if state == "menu":
		if u.menu_prep_open:
			if u.prep_close_rect().has_point(pos):
				return "prep_close"
			if u.prep_prev_map_rect().has_point(pos):
				return "prep_prev"
			if u.prep_next_map_rect().has_point(pos):
				return "prep_next"
			for i in range(Data.MAPS.size()):
				if map_dot_rect(i).has_point(pos):
					return "map_dot_%d" % i
			for i in range(Data.DIFFICULTIES.size()):
				if u.difficulty_rect(i).has_point(pos):
					return "diff_%d" % i
			for i in range(Data.MODES.size()):
				if u.mode_rect(i).has_point(pos):
					return "mode_%d" % i
			if u.prep_start_rect().has_point(pos):
				return "prep_start"
			return ""
		if u.showcase_button_rect().has_point(pos):
			return "showcase_btn"
		if u.codex_button_rect().has_point(pos):
			return "codex_btn"
		if _has_run_autosave():
			if u.menu_resume_clear_rect().has_point(pos):
				return "menu_resume_clear"
			if u.menu_resume_rect().has_point(pos):
				return "menu_resume"
		return "start" if u.MENU_START_RECT.has_point(pos) else ""
	if state == "won" or state == "lost":
		if u.RESULT_RESTART_RECT.has_point(pos):
			return "again"
		if u.RESULT_MENU_RECT.has_point(pos):
			return "to_menu"
		for i in range(2):
			if u.result_tab_rect(i).has_point(pos):
				return "result_tab_%d" % i
		return ""
	if u.pause_menu_open:
		if u.PAUSE_RESUME_RECT.has_point(pos):
			return "resume"
		if u.PAUSE_RESTART_RECT.has_point(pos):
			return "pause_restart"
		if u.PAUSE_BACK_RECT.has_point(pos):
			return "pause_back"
		if u.codex_button_rect().has_point(pos):
			return "codex_btn"
		if u.pause_music_slider_rect().has_point(pos):
			return "music_slider"
		if u.pause_sfx_slider_rect().has_point(pos):
			return "sfx_slider"
		for pi in range(3):
			if u.pause_dmg_mode_rect(pi).has_point(pos):
				return "pause_dmg_%d" % pi
			if u.pause_wave_mode_rect(pi).has_point(pos):
				return "pause_wave_%d" % pi
		return ""
	if state != "ready" and state != "fighting":
		return ""
	# v16：预告细条仅 × 按钮有悬停，正文区域返回空
	if u._overlay_view.ready_banner_visible() and u.ready_banner_close_rect().has_point(pos):
		return "ready_banner_close"
	# v18：左下技能槽悬停
	for i in range(Data.SKILL_ORDER.size()):
		if u.skill_rect(i).has_point(pos):
			return "skill_%d" % i
	if u.damage_drawer_toggle_rect().has_point(pos):
		return "damage_drawer_toggle"
	if pos.y <= Data.FIELD_TOP:
		if state == "ready" and u.call_wave_rect().has_point(pos):
			return "call_wave"
		if u.speed_rect().has_point(pos):
			return "speed"
		if u.pause_rect().has_point(pos):
			return "pause"
		if u.mute_rect().has_point(pos):
			return "mute"
		if u.menu_button_rect().has_point(pos):
			return "menu_btn"
		return ""
	if pos.y >= Data.FIELD_BOTTOM:
		for i in range(Data.TOWER_ORDER.size()):
			if u.card_rect(i).has_point(pos):
				return "card_%d" % i
		return ""
	if not u.selected_tower.is_empty() and u.selected_panel_rect().has_point(pos):
		var level: int = clampi(int(u.selected_tower.get("level", 1)), 1, Data.MAX_TOWER_LEVEL)
		if level <= 1:
			for i in range(2):
				if u.selected_branch_rect(i).has_point(pos):
					return "branch_%d" % i
		elif level == 2:
			if u.selected_upgrade_rect().has_point(pos):
				return "upgrade"
		if not u._panel_view._selected_is_aura() and u.selected_target_rect().has_point(pos):
			return "target_mode"
		if u.selected_sell_rect().has_point(pos):
			return "sell"
	return ""


func _draw() -> void:
	if u.game == null:
		return
	u._cur_alpha = 1.0
	u.draw_set_transform(Vector2.ZERO)
	u._overlay_view._ensure_tutorial_loaded()
	var state: String = u.game.state
	if state == "menu":
		_draw_menu()
	elif state == "won" or state == "lost":
		u._overlay_view._draw_result(state)
	elif state == "ready" or state == "fighting":
		u._hud_view._draw_hud(state)
		u._hud_view._draw_build_bar()
		u._hud_view._draw_skill_bar()
		u._hud_view._draw_damage_drawer()
		if u._combo_alpha > 0.0 and u._combo_display >= 3 and not u.game.paused:
			u._hud_view._draw_combo_badge()
		# v17：Boss 顶部大血条（仅战斗中、无警报、未开菜单/手册时显示；点击穿透）
		if u._overlay_view.boss_bar_visible():
			u._overlay_view._draw_boss_bar()
		if u._overlay_view.ready_banner_visible():
			u._overlay_view._draw_ready_banner()
		if not u.pause_menu_open and not u.selected_tower.is_empty():
			u._panel_view._draw_selected_panel()
		# v19：战场悬停敌人实时信息卡（含变异效果与血盾详情，点击完全穿透）
		if not u.pause_menu_open and not u.codex_open and not u._hovered_enemy.is_empty():
			u._hud_view._draw_enemy_hover_pill()
		if u._boss_warn_t > 0.0 and not u.pause_menu_open:
			u._overlay_view._draw_boss_warning()
		if not u.pause_menu_open and u._hover_id.begins_with("card_"):
			var idx: int = int(u._hover_id.substr(5))
			if idx >= 0 and idx < Data.TOWER_ORDER.size():
				u._hud_view._draw_build_tooltip(idx)
		if not u.pause_menu_open and (u._hover_id == "speed" or u._hover_id == "pause" or u._hover_id == "damage_drawer_toggle" or u._hover_id == "mute" or u._hover_id == "menu_btn"):
			u._hud_view._draw_top_tooltip()
		if u._toast_t > 0.0 and not u.pause_menu_open:
			u._hud_view._draw_gold_toast()
		# v17：战术暂停轻量提示胶囊（点击穿透）
		if bool(u.game.paused) and not u.pause_menu_open and not u.codex_open:
			u._overlay_view._draw_tactical_pause_pill()
		if u.pause_menu_open:
			u._overlay_view._draw_pause_overlay()
	if u._overlay_view._tutorial_visible_for_state():
		u._overlay_view._draw_tutorial()
	if u.codex_open:
		u._codex_view._draw_codex()


# ── 基础绘制工具 ────────────────────────────────────────

## 安全读取 game 上的属性（W1 并行实现期间字段可能尚未出现，返回 fallback 而不报错）
func _game_get(key: String, fallback = null):
	if u.game == null:
		return fallback
	var v = u.game.get(key)
	return fallback if v == null else v


func _game_towers_size() -> int:
	var raw = _game_get("towers", null)
	if raw is Array:
		return (raw as Array).size()
	return 0


func _early_call_reward() -> int:
	if u.game == null:
		return 0
	var t: float = float(u.game.ready_timer)
	if t > 0.05:
		return Data.EARLY_CALL_BASE + int(ceil(t)) * Data.EARLY_CALL_PER_SEC
	return 0


func _current_map_index() -> int:
	if u.game == null:
		return 0
	return clampi(int(u.game.map_index), 0, Data.MAPS.size() - 1)


func _current_map() -> Dictionary:
	if u.game == null:
		return Data.MAPS[0]
	var m = u.game.map
	if m is Dictionary and not (m as Dictionary).is_empty():
		return m
	return Data.MAPS[_current_map_index()]


func _current_difficulty_index() -> int:
	if u.game == null:
		return 1
	return clampi(int(u.game.difficulty_index), 0, Data.DIFFICULTIES.size() - 1)


func _current_difficulty() -> Dictionary:
	if u.game == null:
		return Data.DIFFICULTIES[1]
	var d = u.game.difficulty
	if d is Dictionary and not (d as Dictionary).is_empty():
		return d
	return Data.DIFFICULTIES[_current_difficulty_index()]


func _current_mode() -> String:
	if u.game == null:
		return "normal"
	return "endless" if str(u.game.mode) == "endless" else "normal"


func _mode_index(mode_key: String) -> int:
	for i in range(Data.MODES.size()):
		if str(Data.MODES[i].get("key", "")) == mode_key:
			return i
	return 0


func _mode_label(mode_key: String) -> String:
	var idx: int = clampi(_mode_index(mode_key), 0, Data.MODES.size() - 1)
	return str(Data.MODES[idx].get("name", "普通模式"))


# ── v4：变异 / 迷宫路线 / 敌人能力 文案与布局辅助 ──────────

func _get_best(map_id: String, diff_key: String, mode_key: String) -> Dictionary:
	if u.game != null and u.game.has_method("get_best"):
		var b = u.game.get_best(map_id, diff_key, mode_key)
		if b is Dictionary:
			return b
	return {}


## 千分位格式化：12340 → "12,340"
func _fmt_num(n: int) -> String:
	var s: String = str(maxi(0, n))
	var out: String = ""
	var count: int = 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return out


func _grade_color(grade: String) -> Color:
	match grade.to_upper():
		"S":
			return Color(1.0, 0.84, 0.36)
		"A":
			return Color(0.42, 0.93, 0.64)
		"B":
			return Color(0.42, 0.85, 0.98)
		"C":
			return Color(0.74, 0.79, 0.85)
		_:
			return Color(0.60, 0.68, 0.76)


func _menu_backdrop(pal: Dictionary, cx: float) -> void:
	var view: Rect2 = Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y)
	var w: float = view.size.x
	var h: float = view.size.y
	var bg_tex: Texture2D = UI.title_bg_art()
	if bg_tex != null:
		u._draw_tex_cover(bg_tex, view, Color(1, 1, 1, 1))
		# v15：加深暗蓝靛幕（中心略透）+ 上下柔和暗角，烘托主视觉而不抢文字
		u.draw_rect(view, Color(0.025, 0.032, 0.10, 0.62))
		u.draw_circle(Vector2(cx, 250.0), 270.0, Color(0.35, 0.62, 1.0, 0.035))
		for i in range(8):
			var t: float = float(i) / 7.0
			var a: float = lerpf(0.40, 0.0, t)
			var band_h: float = 26.0
			u.draw_rect(Rect2(0.0, float(i) * band_h, w, band_h + 1.0), Color(0.012, 0.018, 0.065, a))
			u.draw_rect(Rect2(0.0, h - float(i + 1) * band_h, w, band_h + 1.0), Color(0.012, 0.018, 0.065, a))
	else:
		# 无 title_bg 素材时的程序化回退：深蓝紫渐变 + 柔和呼吸光环
		u.draw_rect(view, Color(0.040, 0.035, 0.115, 1.0))
		for i in range(10):
			var t: float = float(i) / 9.0
			var c: Color = Color(0.075, 0.060, 0.20).lerp(Color(0.095, 0.040, 0.16), t)
			u.draw_rect(Rect2(0.0, h * t, w, h / 9.0 + 1.0), Color(c.r, c.g, c.b, 0.88))
		u._hud_view._coverage_overlay(0.50, 0.35)
		for i in range(3):
			var rr: float = 72.0 + float(i) * 28.0 + sin(u._time * 0.8 + float(i) * 1.3) * 4.0
			u.draw_arc(Vector2(cx, 212.0), rr, 0.0, TAU, 96, u._a(pal.accent, 0.07 - float(i) * 0.016), 1.4, true)
	u._hud_view._draw_particles()


## 主屏底部极淡摘要：当前已选配置（单行低对比度微字）
func _current_config_summary() -> String:
	var map_name: String = str(_current_map().get("name", ""))
	var diff_name: String = str(_current_difficulty().get("name", ""))
	var mode_name: String = _mode_label(_current_mode())
	return "当前战场：%s · %s · %s" % [map_name, diff_name, mode_name]


func _draw_menu() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	u._cur_alpha = 1.0
	u.draw_set_transform(Vector2.ZERO)
	_menu_backdrop(pal, cx)
	if u.menu_prep_open:
		_draw_menu_prep()
		return

	# ── 极简主屏：只保留 3 个居中视觉层次 ──
	# 1) 主标题区：发光大标题 y=212 + 副标题 y=252 + 极细短渐变荧光装饰线（160px）
	UI.draw_title(u, cx, 212.0, "细胞阵地", 62, u._time)
	UI.draw_spaced_center(u, cx, 252.0, "CELL DEFENSE · 微观免疫塔防", 16, Color(0.62, 0.94, 1.0, 0.96), 2.2)
	var ly: float = 278.0
	u.draw_line(Vector2(cx - 80.0, ly), Vector2(cx - 8.0, ly), u._a(pal.accent, 0.10), 1.4, true)
	u.draw_line(Vector2(cx - 80.0, ly), Vector2(cx - 34.0, ly), u._a(pal.accent, 0.48), 1.4, true)
	u.draw_line(Vector2(cx + 8.0, ly), Vector2(cx + 80.0, ly), u._a(pal.accent, 0.10), 1.4, true)
	u.draw_line(Vector2(cx + 34.0, ly), Vector2(cx + 80.0, ly), u._a(pal.accent, 0.48), 1.4, true)
	u.draw_colored_polygon(u._ngon_points(Vector2(cx, ly), 4.2, 4, 0.0), u._a(pal.accent, 0.90))

	# 2) 主操作区：260px 同宽居中（大主按钮 + 下方并排两枚 124×38 次按钮，间距 12）
	var rect: Rect2 = u.MENU_START_RECT
	var hovered: bool = u._hover_id == "start"
	var pulse: float = 0.5 + 0.5 * sin(u._time * 2.6)
	var state: String = u._btn_state("start", hovered)
	var vr: Rect2 = u._glass_button(rect, state, "primary", 14, pulse)
	var sc: Dictionary = UI.state_colors(state, "primary")
	u._draw_text_fit_center(vr.position.x + vr.size.x * 0.5, vr.position.y + vr.size.y * 0.5 + 24.0 * 0.35, "开始防御", 24, sc["text"], vr.size.x - 24.0, true)
	_draw_showcase_button(u.showcase_button_rect())
	_draw_codex_button(u.codex_button_rect())
	if _has_run_autosave():
		_draw_menu_resume_button()

	# 3) 最底部极淡单行摘要（y=596，alpha 0.50）
	u._draw_text_fit_center(cx, 596.0, _current_config_summary(), 11, u._a(pal.text_dim, 0.50), 760.0)


func _has_run_autosave() -> bool:
	return u.game != null and u.game.has_method("has_run_autosave") and bool(u.game.has_run_autosave())


func resume_from_menu() -> void:
	if u.game == null or not u.game.has_method("resume_autosave"):
		return
	if u.game.resume_autosave():
		u.menu_prep_open = false
		u.selected_tower = {}
		u.selected_build_type = "neutrophil"
		u._boss_warn_t = 0.0
		u._boss_warn_variant = ""
		u._banner_dismissed_wave = -1
		u.pause_menu_open = false
		u._paused_before_menu = false
		u.codex_open = false
		u._clear_feedback_state()
		u._sfx("click")


func _draw_menu_resume_button() -> void:
	var sum: Dictionary = u.game.get_run_autosave_summary() if u.game.has_method("get_run_autosave_summary") else {}
	if sum.is_empty():
		return
	var r: Rect2 = u.menu_resume_rect()
	var hovered: bool = u._hover_id == "menu_resume"
	var acc: Color = UI.C.mint
	u._chip(r, acc, true, hovered, true, 11)
	var cy: float = r.position.y + r.size.y * 0.5
	UI.draw_icon(u, "play", Vector2(r.position.x + 17.0, cy), 11.0, Color(0.70, 1.0, 0.86, 0.98))
	var wv: int = int(sum.get("wave", 1))
	var mname: String = str(sum.get("map_name", ""))
	var main_t: String = "继续上次对局 · 第 %d 波" % wv
	u._draw_text_fit(Vector2(r.position.x + 29.0, r.position.y + 18.0), main_t, 12, Color(0.95, 1.0, 0.98, 0.98), r.size.x - 62.0, true)
	var sub_t: String = "%s · 器官 %d · %d 金" % [mname, int(sum.get("health", 20)), int(sum.get("gold", 0))]
	u._draw_text_fit(Vector2(r.position.x + 29.0, r.position.y + 33.5), sub_t, 9, Color(0.68, 0.90, 0.82, 0.90), r.size.x - 62.0, false)
	var cr: Rect2 = u.menu_resume_clear_rect()
	var chov: bool = u._hover_id == "menu_resume_clear"
	u._text_center(cr.position.x + cr.size.x * 0.5, cr.position.y + cr.size.y * 0.5 + 4.0, "×", 13, Color(1.0, 0.55, 0.58, 0.96) if chov else Color(0.70, 0.82, 0.90, 0.65), true)


## v14c/v15：演武场入口按钮（星形图标 + 名称 + [G] 角标；青/紫荧光点缀）
func _draw_showcase_button(rect: Rect2) -> void:
	if rect.size.x <= 0.0:
		return
	var hovered: bool = u._hover_id == "showcase_btn"
	var state: String = u._btn_state("showcase_btn", hovered)
	var acc: Color = Color(0.72, 0.55, 1.0, 1.0)
	var cyan: Color = UI.C.cyan
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	u._chip(vr, acc, false, hovered, hovered, 10)
	# 青/紫荧光点缀：左上角一丝青色微光
	u.draw_circle(Vector2(vr.position.x + 14.0, vr.position.y + 6.0), 1.6, u._a(cyan, 0.85 if hovered else 0.55))
	var cy: float = vr.position.y + vr.size.y * 0.5
	var icol: Color = Color(0.97, 0.99, 1.0, 0.98) if not hovered else Color(1, 1, 1, 1)
	UI.draw_icon(u, "star", Vector2(vr.position.x + 17.0, cy), 13.0, UI.a(acc.lerp(cyan, 0.35).lerp(Color(1, 1, 1, 1), 0.25), 0.98))
	var hk: String = "[G]"
	var hkw: float = u._text_w(hk, 9)
	var show_hk: bool = vr.size.x > 28.0 + u._text_w("演武场", 11) + hkw + 18.0
	var label_w: float = vr.size.x - 28.0 - 8.0 - ((hkw + 6.0) if show_hk else 0.0)
	u._draw_text_fit(Vector2(vr.position.x + 28.0, cy + 11.0 * 0.36), "演武场", 11, icol, maxf(30.0, label_w), true)
	if show_hk:
		u._text_right(vr.end.x - 8.0, cy + 3.0, hk, 9, UI.a(cyan.lerp(acc, 0.45), 0.92), true)


## v7/v15：免疫手册入口按钮（书本图标 + 名称 + [H] 角标）
func _draw_codex_button(rect: Rect2) -> void:
	if rect.size.x <= 0.0:
		return
	var hovered: bool = u._hover_id == "codex_btn"
	var state: String = u._btn_state("codex_btn", hovered)
	var acc: Color = UI.C.cyan
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	u._chip(vr, acc, false, hovered, hovered, 10)
	var cy: float = vr.position.y + vr.size.y * 0.5
	var icol: Color = Color(0.96, 0.99, 1.0, 0.98) if not hovered else Color(1, 1, 1, 1)
	UI.draw_icon(u, "book", Vector2(vr.position.x + 17.0, cy), 14.0, UI.a(acc.lerp(Color(1, 1, 1, 1), 0.25), 0.98))
	var hk: String = "[H]"
	var hkw: float = u._text_w(hk, 9)
	var show_hk: bool = vr.size.x > 28.0 + u._text_w("免疫手册", 11) + hkw + 18.0
	var label_w: float = vr.size.x - 28.0 - 8.0 - ((hkw + 6.0) if show_hk else 0.0)
	u._draw_text_fit(Vector2(vr.position.x + 28.0, cy + 11.0 * 0.36), "免疫手册", 11, icol, maxf(30.0, label_w), true)
	if show_hk:
		u._text_right(vr.end.x - 8.0, cy + 3.0, hk, 9, UI.a(acc, 0.90), true)


## v15：备战配置弹窗（单图轮播 + 难度/模式两行紧凑槽 + 进入战场）
func _draw_menu_prep() -> void:
	var pal: Dictionary = Data.PALETTE
	var cx: float = Data.VIEW_SIZE.x * 0.5
	var elapsed: float = u._hud_view._anim_elapsed("prep")
	var alpha: float = UI.appear_alpha(elapsed)
	u._cur_alpha = alpha
	# 半透深蓝暗幕覆盖全屏（点击面板外空白关闭）
	u.draw_rect(Rect2(0, 0, Data.VIEW_SIZE.x, Data.VIEW_SIZE.y), Color(0.012, 0.018, 0.055, 0.72 * alpha))
	u.draw_set_transform(Vector2(0.0, UI.appear_slide(elapsed)))

	var p: Rect2 = u.PREP_PANEL_RECT
	u._glass_panel(p, {"radius": 16, "level": 1, "accent": UI.C.cyan, "glow": true})
	# 顶部标题区（y=76..126）
	u._text_center(cx, 110.0, "作战配置", 20, Color(0.94, 0.98, 1.0), true)
	var cr: Rect2 = u.PREP_CLOSE_RECT
	var c_hov: bool = u._hover_id == "prep_close"
	var c_state: String = u._btn_state("prep_close", c_hov)
	var cvr: Rect2 = cr
	if c_state == "pressed":
		cvr.position.y += UI.PRESS_SINK
	u._chip(cvr, UI.C.red, false, c_hov, c_hov, 8)
	UI.draw_icon(u, "cross", cvr.get_center(), 10.0, Color(1.0, 0.86, 0.88, 0.98) if c_hov else Color(0.92, 0.95, 1.0, 0.92))
	u.draw_line(Vector2(p.position.x + 24.0, 126.0), Vector2(p.end.x - 24.0, 126.0), u._a(UI.C.border, 0.32), 1.0)

	# 单图轮播展示区（y=136..356）
	var cur_idx: int = _current_map_index()
	var map: Dictionary = _current_map()
	var acc: Color = map.get("accent", pal.accent)
	_draw_prep_arrow(u.PREP_PREV_RECT, "prep_prev", -1, acc)
	_draw_prep_arrow(u.PREP_NEXT_RECT, "prep_next", 1, acc)
	_draw_prep_map_card(map, acc, cur_idx)
	# 4 个圆点指示器（y=348）
	for i in range(Data.MAPS.size()):
		var dr: Rect2 = map_dot_rect(i)
		if dr.size.x <= 0.0:
			continue
		var dot_hov: bool = u._hover_id == ("map_dot_%d" % i)
		var dot_sel: bool = i == cur_idx
		var dot_acc: Color = Data.MAPS[i].get("accent", pal.accent) if i != cur_idx else acc
		if dot_sel:
			u._chip(dr, dot_acc, true, true, true, 5)
		else:
			var rr: float = 4.0 if not dot_hov else 4.8
			u.draw_circle(dr.get_center(), rr + 2.5, u._a(dot_acc, 0.16 if dot_hov else 0.08))
			u.draw_circle(dr.get_center(), rr, u._a(dot_acc, 0.85 if dot_hov else 0.42))

	# 难度与模式两行紧凑配置区（子槽 Rect2(284,372,584,92)）
	_draw_prep_config_slot(pal)

	# 底部主按钮：进入战场（y=486..536）
	var srect: Rect2 = u.PREP_START_RECT
	var s_hov: bool = u._hover_id == "prep_start"
	var s_pulse: float = 0.5 + 0.5 * sin(u._time * 2.6)
	var s_state: String = u._btn_state("prep_start", s_hov)
	var svr: Rect2 = u._glass_button(srect, s_state, "primary", 13, s_pulse)
	var ssc: Dictionary = UI.state_colors(s_state, "primary")
	u._draw_text_fit_center(svr.position.x + svr.size.x * 0.5, svr.position.y + svr.size.y * 0.5 + 22.0 * 0.35, "进入战场", 22, ssc["text"], svr.size.x - 24.0, true)
	# 键盘操作提示（难度 ↑/↓ · 模式 Tab · 切图 ←/→ · 出击 Enter）
	u._draw_text_fit_center(cx, 556.0, u.PREP_HOTKEY_HINT, 10, u._a(pal.text_dim, 0.82), 580.0)

	u.draw_set_transform(Vector2.ZERO)
	u._cur_alpha = 1.0


func _draw_prep_arrow(rect: Rect2, btn_id: String, dir: int, accent: Color) -> void:
	var hovered: bool = u._hover_id == btn_id
	var state: String = u._btn_state(btn_id, hovered)
	var vr: Rect2 = rect
	if state == "pressed":
		vr.position.y += UI.PRESS_SINK
	u._chip(vr, accent, false, hovered, hovered, 12)
	var cy: float = vr.position.y + vr.size.y * 0.5
	var mx: float = vr.position.x + vr.size.x * 0.5
	var ccol: Color = Color(0.97, 1.0, 1.0, 0.98) if hovered else Color(0.88, 0.95, 1.0, 0.90)
	var d: float = 5.5 * float(dir)
	u.draw_polyline(PackedVector2Array([
		Vector2(mx - d * 0.8, cy - 10.0),
		Vector2(mx + d * 0.8, cy),
		Vector2(mx - d * 0.8, cy + 10.0),
	]), ccol, 2.2, true)


func _draw_prep_map_card(map: Dictionary, acc: Color, idx: int) -> void:
	var pal: Dictionary = Data.PALETTE
	var card: Rect2 = u.PREP_MAP_CARD_RECT
	u._glass_panel(card, {"radius": 14, "level": 0, "accent": acc, "glow": true})
	u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), u._a(acc, 0.78), 14, 1), card)
	u.draw_rect(Rect2(card.position.x + 18.0, card.position.y, card.size.x - 36.0, 2.0), u._a(acc, 0.75))

	# 左侧大预览图 216×174（圆角 10）
	var prev := Rect2(card.position.x + 14.0, card.position.y + 12.0, 216.0, 174.0)
	u.draw_style_box(u._make_sb(Color(0.04, 0.05, 0.13, 0.95), u._a(acc, 0.55), 10, 1), prev)
	var bg_tex: Texture2D = UI.map_bg_art(str(map.get("bg_style", map.get("id", ""))))
	var inner := prev.grow(-2.0)
	if bg_tex != null:
		u._draw_tex_cover(bg_tex, inner, Color(1.18, 1.16, 1.24, 1.0))
		u.draw_rect(inner, Color(acc.r, acc.g, acc.b, 0.14))
		u.draw_circle(inner.position + inner.size * 0.5, inner.size.x * 0.40, u._a(acc, 0.12))
		u.draw_rect(Rect2(inner.position.x, inner.position.y, inner.size.x, inner.size.y * 0.34), u._a(acc, 0.12))
	else:
		var c_top: Color = acc.darkened(0.55)
		var c_bot: Color = Color(0.045, 0.05, 0.14)
		for si in range(8):
			var tt: float = float(si) / 7.0
			var cc: Color = c_top.lerp(c_bot, tt)
			u.draw_rect(Rect2(inner.position.x, inner.position.y + inner.size.y * tt, inner.size.x, inner.size.y / 7.0 + 1.0), u._a(cc, 0.95))
		u.draw_circle(inner.position + Vector2(inner.size.x * 0.5, inner.size.y * 0.46), 26.0 + 2.0 * sin(u._time * 1.6 + float(idx)), u._a(acc, 0.30))
		u.draw_circle(inner.position + Vector2(inner.size.x * 0.5, inner.size.y * 0.46), 11.0, u._a(acc, 0.72))
	UI.draw_top_highlight(u, prev, 10, 0.9)
	u.draw_style_box(u._make_sb(Color(0, 0, 0, 0), u._a(acc, 0.72), 10, 1), prev)

	# 右侧信息区
	var tx: float = prev.end.x + 18.0
	var right: float = card.end.x - 16.0
	var name_txt: String = str(map.get("name", ""))
	u._draw_text_fit(Vector2(tx, card.position.y + 42.0), name_txt, 22, Color(0.96, 0.99, 1.0, 0.99), right - tx - 58.0, true)
	var diff: int = clampi(int(map.get("difficulty", 1)), 1, 3)
	var star_r: float = 5.6
	var star_gap: float = 15.0
	var star_y: float = card.position.y + 34.0
	for k in range(3):
		var sxc: float = right - star_r - float(2 - k) * star_gap
		var scol: Color = UI.C.gold if k < diff else UI.a(UI.C.text_dim, 0.28)
		u._hud_view._draw_star(Vector2(sxc, star_y), star_r, star_r * 0.45, scol)
	u._draw_text_fit(Vector2(tx, card.position.y + 68.0), str(map.get("subtitle", "")), 12, Color(acc.r, acc.g, acc.b, 0.96), right - tx)
	u.draw_line(Vector2(tx, card.position.y + 80.0), Vector2(right, card.position.y + 80.0), u._a(UI.C.border, 0.30), 1.0)
	var lines: Array = u._hud_view._wrap_text_lines(str(map.get("desc", "")), 11, right - tx, 2)
	for li in range(mini(2, lines.size())):
		u._draw_text_fit(Vector2(tx, card.position.y + 100.0 + float(li) * 16.0), str(lines[li]), 11, Color(0.84, 0.90, 0.97, 0.94), right - tx)
	# 底部 1 行最高分状态
	var best: Dictionary = _get_best(str(map.get("id", "")), str(_current_difficulty().get("key", "normal")), _current_mode())
	var best_score: int = int(best.get("score", 0))
	var best_wave: int = int(best.get("wave", 0))
	var has_record: bool = best_score > 0 or best_wave > 0
	var by: float = card.end.y - 16.0
	if has_record:
		var btxt: String = "最高分 %s · 最佳波次 %d" % [_fmt_num(best_score), best_wave]
		u._hud_view._draw_star(Vector2(tx + 6.0, by - 4.0), 5.0, 2.3, UI.C.gold)
		u._draw_text_fit(Vector2(tx + 16.0, by), btxt, 11, Color(1.0, 0.90, 0.62, 0.98), right - tx - 16.0, true)
	else:
		u._draw_text_fit(Vector2(tx, by), "尚未通关 · 等待首胜", 11, u._a(pal.text_dim, 0.82), right - tx)


func _draw_prep_config_slot(pal: Dictionary) -> void:
	var slot: Rect2 = u.PREP_CFG_SLOT_RECT
	u._glass_panel(slot, {"radius": 12, "level": 0, "accent": UI.a(UI.C.border, 0.55), "glow": false, "shadow": false})
	# 行 1：难度（y=384）+ 同行说明
	u._text_left_mid(300.0, u.PREP_DIFF_Y + 15.0, "难度", 12, u._a(pal.text_dim, 0.95), true)
	var diff_idx: int = _current_difficulty_index()
	for i in range(Data.DIFFICULTIES.size()):
		var d: Dictionary = Data.DIFFICULTIES[i]
		var dr: Rect2 = u.difficulty_rect(i)
		var dh: bool = u._hover_id == ("diff_%d" % i)
		var ds: bool = i == diff_idx
		_draw_toggle_button(dr, str(d.get("name", "")), dh, ds, UI.C.gold, pal, 12)
	var diff_def: Dictionary = Data.DIFFICULTIES[clampi(diff_idx, 0, Data.DIFFICULTIES.size() - 1)]
	u._draw_text_fit(Vector2(620.0, u.PREP_DIFF_Y + 19.0), str(diff_def.get("desc", "")), 10, u._a(pal.text_dim, 0.90), 238.0)
	# 行 2：模式（y=424）+ 同行说明
	u._text_left_mid(300.0, u.PREP_MODE_Y + 15.0, "模式", 12, u._a(pal.text_dim, 0.95), true)
	var mode_key: String = _current_mode()
	for i in range(Data.MODES.size()):
		var m: Dictionary = Data.MODES[i]
		var mr: Rect2 = u.mode_rect(i)
		var mh: bool = u._hover_id == ("mode_%d" % i)
		var ms: bool = str(m.get("key", "")) == mode_key
		_draw_toggle_button(mr, str(m.get("name", "")), mh, ms, pal.accent, pal, 12)
	var mode_def: Dictionary = Data.MODES[clampi(_mode_index(mode_key), 0, Data.MODES.size() - 1)]
	u._draw_text_fit(Vector2(586.0, u.PREP_MODE_Y + 19.0), str(mode_def.get("desc", "")), 10, u._a(pal.text_dim, 0.90), 272.0)


func _draw_toggle_button(rect: Rect2, label: String, hovered: bool, selected: bool, sel_col: Color, pal: Dictionary, font_size: int = 12) -> void:
	UI.draw_segment(u, rect, selected, hovered, sel_col, 9, u._cur_alpha)
	var tc: Color = Color(1.0, 1.0, 1.0, 1.0) if selected else (Color(0.92, 0.96, 1.0, 0.96) if hovered else UI.a(pal.text, 0.86))
	# v10：难度 / 模式按钮文字自适应缩放，左右留 ≥5px 内边距
	var fitted: Array = u._fit_text(label, font_size, rect.size.x - 10.0)
	u._text_center_mid(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y * 0.5, str(fitted[0]), int(fitted[1]), tc, selected or hovered)


# ── 暂停遮罩（继续 / 重新开始 / 返回标题）───────────────

func _draw_action_button(rect: Rect2, label: String, hovered: bool, primary: bool, font_size: int = 19, btn_id: String = "", icon_name: String = "") -> void:
	var state: String = u._btn_state(btn_id, hovered)
	var variant: String = "primary" if primary else "default"
	var vr: Rect2 = u._glass_button(rect, state, variant, 11)
	var sc: Dictionary = UI.state_colors(state, variant)
	var tc: Color = sc["text"]
	var cx: float = vr.position.x + vr.size.x * 0.5
	var cy: float = vr.position.y + vr.size.y * 0.5
	# v10：所有按钮文字统一走 _fit_text，保证左右内边距 ≥6px、不溢出按钮边框
	if icon_name != "":
		var icon_sz: float = clampf(float(vr.size.y) * 0.40, 14.0, 20.0)
		var fitted: Array = u._fit_text(label, font_size, vr.size.x - icon_sz - 9.0 - 24.0)
		var ftxt: String = str(fitted[0])
		var ffs: int = int(fitted[1])
		var tw: float = u._text_w(ftxt, ffs)
		var total_w: float = icon_sz + 9.0 + tw
		var x0: float = cx - total_w * 0.5
		UI.draw_icon(u, icon_name, Vector2(x0 + icon_sz * 0.5, cy), icon_sz, UI.a(tc, 0.95))
		u._text_left_mid(x0 + icon_sz + 9.0, cy, ftxt, ffs, tc, true)
	else:
		var fitted2: Array = u._fit_text(label, font_size, vr.size.x - 20.0)
		u._text_center_mid(cx, cy, str(fitted2[0]), int(fitted2[1]), tc, true)
