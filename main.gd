extends Node2D
## 细胞阵地 —— 主协调器：串联玩法核心(game)、渲染(renderer)、界面(ui)、音频(audio)。
## 操作：1-6 选塔，左键空地放置 / 点击已放塔查看，右键取消选中，空格召唤下一波，
## P/Esc 暂停，F 切换倍速，M 静音，U 升级选中塔 / S 出售选中塔，R 结算后重开。

const Data := preload("res://scripts/data.gd")
const GameCoreScript := preload("res://scripts/game.gd")
const RendererScript := preload("res://scripts/renderer.gd")
const UIScript := preload("res://scripts/ui.gd")
const AudioScript := preload("res://scripts/audio.gd")

var game
var renderer
var ui
var audio

func _ready() -> void:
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

func _process(delta: float) -> void:
	game.update(delta)
	# v4：把静音状态同步给 UI（W3 在 ui.gd 定义 muted 字段；M 键或点击按钮切换后按钮显示同步）
	ui.set("muted", audio.muted)
	var mouse := get_global_mouse_position()
	var in_game: bool = game.state == "ready" or game.state == "fighting"
	renderer.build_type = ui.selected_build_type
	renderer.selected_tower = ui.selected_tower
	renderer.mouse_pos = mouse
	renderer.hover_enabled = in_game and not game.paused and ui.selected_tower.is_empty() and not ui.is_over_ui(mouse)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event.keycode)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(get_global_mouse_position())
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if not ui.selected_tower.is_empty():
				ui.selected_tower = {}

func _handle_left_click(pos: Vector2) -> void:
	if ui.handle_click(pos):
		return
	if game.paused:
		return
	if game.state != "ready" and game.state != "fighting":
		return
	if pos.y <= Data.FIELD_TOP or pos.y >= Data.FIELD_BOTTOM:
		return
	var tower = game.tower_at(pos)
	if tower != null:
		ui.selected_tower = tower
		game.emit_sfx("click")
		return
	ui.selected_tower = {}
	if not game.try_place_tower(pos, ui.selected_build_type):
		if game.place_block_reason(pos, ui.selected_build_type) == "gold" and ui.has_method("notify_insufficient_gold"):
			var cost: int = int(Data.TOWERS.get(ui.selected_build_type, {}).get("cost", 0))
			var missing: int = maxi(0, cost - int(game.gold))
			var card_idx: int = Data.TOWER_ORDER.find(ui.selected_build_type)
			ui.notify_insufficient_gold("card_%d" % card_idx, missing, pos)
		game.emit_sfx("error")

func _handle_key(keycode: int) -> void:
	match keycode:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
			var idx: int = keycode - KEY_1
			if idx < Data.TOWER_ORDER.size() and _in_game() and not game.paused:
				ui.select_build(Data.TOWER_ORDER[idx])
		KEY_SPACE:
			if game.state == "ready" and not game.paused:
				game.call_next_wave()
		KEY_P, KEY_ESCAPE:
			if _in_game():
				ui.toggle_pause()
		KEY_F:
			if _in_game():
				ui.cycle_speed()
		KEY_M:
			audio.toggle_mute()
		KEY_U:
			# v4：选中塔快捷升级（Lv.1→第一条分支，Lv.2→沿当前分支升 Lv.3），由 ui.gd 实现
			if _in_game() and not game.paused and not ui.selected_tower.is_empty() and ui.has_method("handle_key_upgrade"):
				ui.handle_key_upgrade()
		KEY_S:
			# v4：选中塔快捷出售，由 ui.gd 实现
			if _in_game() and not game.paused and not ui.selected_tower.is_empty() and ui.has_method("handle_key_sell"):
				ui.handle_key_sell()
		KEY_T:
			# v6：选中非光环塔快捷循环切换索敌优先级，由 ui.gd 实现
			if _in_game() and not game.paused and not ui.selected_tower.is_empty() and ui.has_method("handle_key_target_mode"):
				ui.handle_key_target_mode()
		KEY_R:
			if game.state == "won" or game.state == "lost":
				ui.request_restart()

func _in_game() -> bool:
	return game.state == "ready" or game.state == "fighting"
