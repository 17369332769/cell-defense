extends Node2D
## 细胞阵地 —— 主协调器：串联玩法核心(game)、渲染(renderer)、界面(ui)、音频(audio)。
## 操作：1-6 选塔，左键空地放置 / 点击已放塔查看，右键取消选中，空格召唤下一波，
## P/Esc 暂停，F 切换倍速，M 静音，U 升级(左分支) / I 升右分支 / S 出售 / T 切目标，H 免疫手册，R 结算后重开。

const Data := preload("res://scripts/data.gd")
const GameCoreScript := preload("res://scripts/game.gd")
const RendererScript := preload("res://scripts/renderer.gd")
const UIScript := preload("res://scripts/ui.gd")
const AudioScript := preload("res://scripts/audio.gd")
const ShowcaseScript := preload("res://scripts/showcase.gd")

var game
var renderer
var ui
var audio
var showcase
var _touch_mode: bool = false
var _pending_touch_cell := Vector2i(-99, -99)

func _ready() -> void:
	_touch_mode = DisplayServer.is_touchscreen_available()
	game = GameCoreScript.new()
	renderer = RendererScript.new()
	renderer.game = game
	add_child(renderer)
	ui = UIScript.new()
	ui.game = game
	add_child(ui)
	audio = AudioScript.new()
	add_child(audio)
	game.sfx.connect(Callable(audio, "play"))
	game.event.connect(Callable(renderer, "on_event"))
	game.event.connect(Callable(ui, "on_event"))
	# v4：UI 顶栏的静音按钮点击后发 mute_requested 信号，由这里转给音频模块
	if ui.has_signal("mute_requested"):
		ui.connect("mute_requested", Callable(audio, "toggle_mute"))
	# v7：UI 暂停页分轨音量调节信号接到音频模块（UI 不直接依赖 audio）
	if ui.has_signal("music_volume_changed") and audio.has_method("set_music_volume"):
		ui.connect("music_volume_changed", Callable(audio, "set_music_volume"))
	if ui.has_signal("sfx_volume_changed") and audio.has_method("set_sfx_volume"):
		ui.connect("sfx_volume_changed", Callable(audio, "set_sfx_volume"))
	# v14c：特效演武场（默认关闭零开销；仅从标题页入口打开）
	showcase = ShowcaseScript.new()
	showcase.z_index = 200
	add_child(showcase)
	if ui.has_signal("showcase_requested"):
		ui.connect("showcase_requested", Callable(self, "_open_showcase"))
	if showcase.has_signal("closed"):
		showcase.connect("closed", Callable(self, "_on_showcase_closed"))
	if showcase.has_signal("sfx_requested"):
		showcase.connect("sfx_requested", Callable(audio, "play"))
	_sync_audio_to_ui()

func _showcase_open() -> bool:
	return showcase != null and showcase.has_method("is_open") and bool(showcase.is_open())

func _open_showcase() -> void:
	if showcase == null or _showcase_open():
		return
	if _codex_open() and ui.has_method("close_codex"):
		ui.close_codex()
	renderer.visible = false
	renderer.set_process(false)
	ui.visible = false
	ui.set_process(false)
	showcase.open()

func _on_showcase_closed() -> void:
	renderer.visible = true
	renderer.set_process(true)
	ui.visible = true
	ui.set_process(true)
	renderer.queue_redraw()
	ui.queue_redraw()

func _select_next_upgradeable_tower() -> void:
	if game == null or not (game.towers is Array) or game.towers.is_empty():
		return
	var candidates: Array = []
	for t in game.towers:
		if not (t is Dictionary):
			continue
		var lvl: int = int(t.get("level", 1))
		if lvl >= Data.MAX_TOWER_LEVEL:
			continue
		var min_cost: int = -1
		if lvl == 1:
			for br in Data.TOWERS.get(str(t.get("type", "")), {}).get("branches", []):
				if br is Dictionary:
					var c1: int = int(game.tower_upgrade_cost(t, str(br.get("key", ""))))
					if c1 > 0 and (min_cost < 0 or c1 < min_cost):
						min_cost = c1
		else:
			min_cost = int(game.tower_upgrade_cost(t))
		if min_cost > 0 and int(game.gold) >= min_cost:
			candidates.append(t)
	if candidates.is_empty():
		return
	var cur_idx: int = -1
	if not ui.selected_tower.is_empty():
		var cid: int = int(ui.selected_tower.get("id", -1))
		for i in range(candidates.size()):
			if int(candidates[i].get("id", -2)) == cid:
				cur_idx = i
				break
	ui.selected_tower = candidates[(cur_idx + 1) % candidates.size()]
	game.emit_sfx("select")


func _sync_audio_to_ui() -> void:
	ui.set("muted", audio.muted)
	var mv = audio.get("music_volume")
	if mv != null:
		ui.set("music_volume", float(mv))
	var sv = audio.get("sfx_volume")
	if sv != null:
		ui.set("sfx_volume", float(sv))

func _boss_alive() -> bool:
	if game == null or game.state != "fighting":
		return false
	if game.has_method("has_boss_alive"):
		return bool(game.has_boss_alive())
	for e in game.enemies:
		if e is Dictionary and str(e.get("kind", "")) == "boss":
			return true
	return false

func _codex_open() -> bool:
	return ui != null and ui.has_method("is_codex_open") and bool(ui.is_codex_open())

func _menu_prep_open() -> bool:
	return ui != null and ui.has_method("is_menu_prep_open") and bool(ui.is_menu_prep_open())

func _pause_menu_open() -> bool:
	return ui != null and ui.has_method("is_pause_menu_open") and bool(ui.is_pause_menu_open())

func _field_interactive() -> bool:
	return _in_game() and not _pause_menu_open() and not _codex_open()

func _process(delta: float) -> void:
	if _showcase_open():
		if audio.has_method("set_boss_intensity"):
			audio.set_boss_intensity(false)
		return
	game.update(minf(delta, 0.05))
	_sync_audio_to_ui()
	# v7：Boss 战高压音乐联动
	if audio.has_method("set_boss_intensity"):
		audio.set_boss_intensity(_boss_alive())
	var mouse := get_global_mouse_position()
	var can_act: bool = _field_interactive()
	renderer.build_type = ui.selected_build_type
	renderer.selected_tower = ui.selected_tower
	renderer.set("allow_paused_hover", can_act)
	renderer.set("damage_number_mode", str(ui.get("damage_number_mode")) if ui.get("damage_number_mode") != null else "all")
	if ui.has_method("hovered_upgrade_preview"):
		renderer.set("upgrade_preview_info", ui.hovered_upgrade_preview())
	if _touch_mode and can_act and ui.selected_tower.is_empty() and ui.selected_build_type != "" and Data.cell_in_bounds(_pending_touch_cell):
		renderer.mouse_pos = Data.cell_center(_pending_touch_cell)
		renderer.hover_enabled = true
		renderer.set("touch_confirm_active", true)
	else:
		if not can_act or not ui.selected_tower.is_empty() or ui.selected_build_type == "":
			_pending_touch_cell = Vector2i(-99, -99)
		renderer.mouse_pos = mouse
		renderer.hover_enabled = can_act and ui.selected_tower.is_empty() and ui.selected_build_type != "" and not ui.is_over_ui(mouse)
		renderer.set("touch_confirm_active", false)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_touch_mode = true
		return
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if _touch_mode:
			_touch_mode = false
			_pending_touch_cell = Vector2i(-99, -99)
	if _showcase_open():
		if event is InputEventKey and event.pressed and not event.echo:
			showcase.handle_key(event.keycode)
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			showcase.handle_click(get_global_mouse_position())
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event.keycode)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(get_global_mouse_position())
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_pending_touch_cell = Vector2i(-99, -99)
			if _codex_open() and ui.has_method("close_codex"):
				ui.close_codex()
			elif _menu_prep_open() and ui.has_method("close_menu_prep"):
				ui.close_menu_prep()
			elif _pause_menu_open() and ui.has_method("close_pause_menu"):
				ui.close_pause_menu(false)
			elif not ui.selected_tower.is_empty():
				ui.selected_tower = {}
			elif ui.selected_build_type != "" and ui.has_method("clear_build_selection"):
				ui.clear_build_selection()

func _handle_left_click(pos: Vector2) -> void:
	if ui.handle_click(pos):
		# 点选底部建塔卡时保留触屏预选格，方便切换塔种对比预览；其他 UI 点击清除预选
		if pos.y < Data.FIELD_BOTTOM:
			_pending_touch_cell = Vector2i(-99, -99)
		return
	if not _field_interactive():
		return
	if pos.y <= Data.FIELD_TOP or pos.y >= Data.FIELD_BOTTOM:
		return
	var tower = game.tower_at(pos)
	if tower != null:
		_pending_touch_cell = Vector2i(-99, -99)
		ui.selected_tower = tower
		game.emit_sfx("click")
		return
	# 防误建：已选中防御塔时点空地仅取消选中；空手浏览态（selected_build_type == ""）点空地也不误造
	if not ui.selected_tower.is_empty():
		_pending_touch_cell = Vector2i(-99, -99)
		ui.selected_tower = {}
		game.emit_sfx("click")
		return
	if ui.selected_build_type == "":
		return
	# 触屏二段确认：首次轻点空地先预览范围与改道虚线，再次点同一格才真正扣钱放置
	if _touch_mode:
		var tap_cell: Vector2i = Data.pos_to_cell(pos)
		if Data.cell_in_bounds(tap_cell) and tap_cell != _pending_touch_cell:
			_pending_touch_cell = tap_cell
			game.emit_sfx("click")
			return
		_pending_touch_cell = Vector2i(-99, -99)
	if not game.try_place_tower(pos, ui.selected_build_type):
		if game.place_block_reason(pos, ui.selected_build_type) == "gold" and ui.has_method("notify_insufficient_gold"):
			var cost: int = int(Data.TOWERS.get(ui.selected_build_type, {}).get("cost", 0))
			var missing: int = maxi(0, cost - int(game.gold))
			var card_idx: int = Data.TOWER_ORDER.find(ui.selected_build_type)
			ui.notify_insufficient_gold("card_%d" % card_idx, missing, pos)
		game.emit_sfx("error")

func _handle_key(keycode: int) -> void:
	# v7：免疫手册打开时，Esc / H 关闭手册，其余按键不穿透到战场
	if _codex_open():
		if (keycode == KEY_ESCAPE or keycode == KEY_H) and ui.has_method("close_codex"):
			ui.close_codex()
		return
	# v15：备战配置弹窗打开时，交给 ui.handle_prep_key 处理（Esc 关闭 / 左右切图 / 回车出击）
	if _menu_prep_open() and ui.has_method("handle_prep_key"):
		ui.handle_prep_key(keycode)
		return
	# 菜单/设置弹窗打开时：Esc 恢复进入前暂停态、P 关闭并继续、H 开关免疫手册
	if _pause_menu_open():
		if keycode == KEY_ESCAPE and ui.has_method("close_pause_menu"):
			ui.close_pause_menu(false)
		elif keycode == KEY_P and ui.has_method("close_pause_menu"):
			ui.close_pause_menu(true)
		elif keycode == KEY_H and ui.has_method("toggle_codex"):
			ui.toggle_codex()
		return
	match keycode:
		KEY_G:
			if game.state == "menu":
				_open_showcase()
		KEY_H:
			if ui.has_method("toggle_codex"):
				ui.toggle_codex()
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
			var idx: int = keycode - KEY_1
			if idx < Data.TOWER_ORDER.size() and _field_interactive():
				ui.select_build(Data.TOWER_ORDER[idx])
		KEY_SPACE:
			# v19：准备期即便处于战术暂停，按空格也自动解除暂停并立刻召唤下一波
			if game.state == "ready":
				if game.paused:
					game.paused = false
				game.call_next_wave()
		KEY_P:
			# 战术暂停：不弹菜单框，冻结战斗并允许自由布阵与升级
			if _in_game():
				ui.toggle_pause()
		KEY_ESCAPE:
			# 逐层退出：伤害榜浮层 → 已选塔 → 退出建造态（空手浏览）→ 打开菜单/设置弹窗
			if _in_game():
				if bool(ui.get("damage_drawer_open")):
					ui.damage_drawer_open = false
				elif not ui.selected_tower.is_empty():
					ui.selected_tower = {}
				elif ui.selected_build_type != "" and ui.has_method("clear_build_selection"):
					ui.clear_build_selection()
				elif ui.has_method("open_pause_menu"):
					ui.open_pause_menu()
		KEY_F:
			if _field_interactive():
				ui.cycle_speed()
		KEY_M:
			audio.toggle_mute()
		KEY_TAB:
			if _field_interactive():
				_select_next_upgradeable_tower()
		KEY_D:
			if _field_interactive() and ui.has_method("toggle_damage_drawer"):
				ui.toggle_damage_drawer()
		KEY_U:
			# v4：选中塔快捷升级（Lv.1→第一条分支，Lv.2→沿当前分支升 Lv.3），由 ui.gd 实现
			if _field_interactive() and not ui.selected_tower.is_empty() and ui.has_method("handle_key_upgrade"):
				ui.handle_key_upgrade()
		KEY_I:
			# v7：选中 Lv.1 塔快捷升级第二条分支（右分支），由 ui.gd 实现
			if _field_interactive() and not ui.selected_tower.is_empty() and ui.has_method("handle_key_upgrade_right"):
				ui.handle_key_upgrade_right()
		KEY_S:
			# v4：选中塔快捷出售/撤回，由 ui.gd 实现
			if _field_interactive() and not ui.selected_tower.is_empty() and ui.has_method("handle_key_sell"):
				ui.handle_key_sell()
		KEY_T:
			# v6：选中非光环塔快捷循环切换索敌优先级，由 ui.gd 实现
			if _field_interactive() and not ui.selected_tower.is_empty() and ui.has_method("handle_key_target_mode"):
				ui.handle_key_target_mode()
		KEY_Z:
			# 快捷撤回最后一座未开火新塔（100% 原价退还）
			if _field_interactive() and game.has_method("undo_last_fresh_tower"):
				var undone = game.undo_last_fresh_tower()
				if undone is Dictionary and not undone.is_empty():
					if not ui.selected_tower.is_empty() and int(ui.selected_tower.get("id", -1)) == int(undone.get("id", -2)):
						ui.selected_tower = {}
		KEY_Q:
			if _field_interactive() and not game.paused and ui.has_method("trigger_skill"):
				ui.trigger_skill("cryo_pulse")
			elif _field_interactive() and not game.paused and game.has_method("cast_skill"):
				game.cast_skill("cryo_pulse")
		KEY_E:
			if _field_interactive() and not game.paused and ui.has_method("trigger_skill"):
				ui.trigger_skill("overdrive")
			elif _field_interactive() and not game.paused and game.has_method("cast_skill"):
				game.cast_skill("overdrive")
		KEY_R:
			if game.state == "won" or game.state == "lost":
				ui.request_restart()

func _in_game() -> bool:
	return game.state == "ready" or game.state == "fighting"
