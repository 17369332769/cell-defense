extends Node
## 细胞阵地 —— 音频模块：负责全部音效与循环背景音乐。
## 用法：main.gd 中 new() 并 add_child；信号 game.sfx 连到 play()；M 键调用 toggle_mute()。
## 不依赖其他模块，也不依赖导入缓存：音频直接用 AudioStreamWAV.load_from_file 读取 audio/*.wav。
##
## v4 改动：
##   1. 响度统一在 wav 生成阶段完成（tests/gen_audio.py 的 TARGET_RMS_DB，RMS 目标写进每个 wav），
##      SFX_VOLUME_TRIM 只保留 Boss 家族 +2~+3 dB 层次，其余为 0。
##   2. play("boss") / play("boss_kill") 触发音乐 ducking：0.15s 内平滑压低 7 dB，
##      保持约 1.4s 后 0.45s 平滑恢复（由 _process 驱动；静音期间冻结状态不破坏）。
##   3. hit 等高频重复音效在 play() 中做确定性音高轮换（0.94 / 1.0 / 1.06）。
##
## v5 改动：新增 4 个显微荧光 UI 交互音效（hover / select / panel_open / panel_close），
##   合计 33 个音效；响度由 wav 目标表统一（hover -23 / panel_open·close -16 / select -15）。
##
## v6 改动：
##   1. 新增 combo（连击里程碑提示）与 execute（杀伤T 处决重击）音效，合计 35 个；
##      execute 额外 +1.5 dB trim 强化处决重击层次。
##   2. 确定性音高轮换扩展到 hit 与 kill：hit 用 0.94/1.0/1.06，kill 用 0.96/1.0/1.05/1.10。
##   3. 音乐 ducking 分级：boss/boss_kill 强压低 -7.0 dB 保持 1.4s；
##      wave_start/wave_clear/won/lost 轻压低 -3.5 dB 保持 0.55s；
##      轻压低不会拉浅正在进行的 deeper ducking（目标取更深值、保持时间取更长值）。
##
## v7 改动：
##   1. 分轨音量 music_volume / sfx_volume（0..1）+ JSON 持久化（settings_path 可覆盖，便于测试隔离）。
##      1.0 时偏移 0 dB（与原响度一致）；<= 0.001 时 -80 dB 静音；与 muted / ducking 正交。
##   2. Boss 高压音乐变体 music_boss.wav：与常规音乐双轨同相起播，
##      boss_intensity 驱动 _boss_mix 平滑交叉淡化（进入 0.8s / 退出 1.2s），等功率曲线。
##
## v8 改动：新增两个主动技能音效 skill_cryo（Q 低温细胞因子脉冲）/ skill_overdrive（E 免疫过载爆发），
##   合计 37 个音效；trim 分别 +1.5 / +2.5 dB（最终播放音量 -4.5 / -3.5 dB），并轻压低 BGM。
##
## v20 改动：
##   1. muted 随分轨音量一起写入 audio_settings.json（{"music_volume", "sfx_volume", "muted"}），
##      toggle_mute() 自动持久化，load_settings() 恢复静音态（Master bus 静音 + 两轨暂停，_ready 时不自动起播）。
##   2. 网页版首次手势起播 BGM：Web 导出受浏览器自动播放策略限制，_ready 时不启动两轨音乐，
##      由首个按键/鼠标/触摸/手柄按下手势（_input → notify_user_gesture）再起播；桌面端行为不变。
##   3. 两首 BGM 由 20s（5 小节）扩长为 40s（10 小节，A/B 双乐句），Boss 高压轨叠加底鼓重拍、
##      噪声军鼓切分与高八度不谐和声层，与常规轨层次区分更明显。

const Data := preload("res://scripts/data.gd")
const AUDIO_DIR := "res://audio/"
const MUSIC_NAME := "music"
const MUSIC_BOSS_NAME := Data.MUSIC_BOSS_NAME
const MIN_VOLUME := 0.001          # <= 该值视为静音（-80 dB）
const SILENCE_DB := -80.0
const BOSS_MIX_IN_SEC := 0.8       # _boss_mix 0 -> 1 所需时间
const BOSS_MIX_OUT_SEC := 1.2      # _boss_mix 1 -> 0 所需时间

## 音效名全集（与 audio/<name>.wav 一一对应，共 37 个：v5 的 33 个 + v6 的 combo/execute + v8 的主动技能）
const SFX_NAMES: Array[String] = [
	"shoot_neutrophil", "shoot_macrophage", "shoot_plasma", "shoot_killer",
	"shoot_laser", "shoot_toxin", "shoot_weaken", "shoot_rail",
	"shoot_nk", "shoot_frost",
	"hit", "kill", "splash", "leak", "place", "upgrade", "sell",
	"wave_start", "wave_clear", "won", "lost", "click", "error", "boss",
	"shield_break", "split", "boss_skill", "boss_kill",
	"mutation",
	"hover", "select", "panel_open", "panel_close",
	"combo", "execute",
	"skill_cryo", "skill_overdrive",
]

const POOL_SIZE := 12              # 同时可叠加的音效播放器数量
const MIN_INTERVAL_MSEC := 35      # 同一音效的最小触发间隔（避免连发叠成噪音）
const SFX_BASE_DB := -6.0          # 音效基础音量
const MUSIC_DB := -17.0            # 背景音乐音量（明显低于音效）

## 个体音量微调（dB）。wav 本身已按感知响度统一（见 tests/gen_audio.py 的 TARGET_RMS_DB）：
##   塔射击 -16 / 击杀·战斗·UI·select -15 / panel_open·close -16 / 波次·全局·变异·combo -14 /
##   execute·skill_overdrive -13 / skill_cryo -13.5 / Boss 三件套 -12.5 / hit -19 / click -20 / hover -23。
## 这里给 Boss 家族 +2~+3 dB、给 execute +1.5 dB 强化重击层次；主动技能适中音量：
##   skill_cryo +1.5 dB（最终 -4.5 dB）/ skill_overdrive +2.5 dB（最终 -3.5 dB）；其余音效 trim 均为 0。
const SFX_VOLUME_TRIM := {
	"boss": 2.0,
	"boss_kill": 3.0,
	"boss_skill": 2.0,
	"execute": 1.5,
	"skill_cryo": 1.5,
	"skill_overdrive": 2.5,
}

## 高频重复音效的确定性音高轮换（避免机械重复）；未列出的音效 pitch_scale 恒为 1.0。
const PITCH_VARY_NAMES: Array[String] = ["hit", "kill"]
const PITCH_CYCLE := [0.94, 1.0, 1.06]
const KILL_PITCH_CYCLE := [0.96, 1.0, 1.05, 1.10]

## 音乐 ducking：Boss 出场/击杀强压低；波次/胜负节点轻压低
const DUCK_DB := -7.0              # Boss 强压低幅度
const DUCK_DOWN_SEC := 0.15        # 从 MUSIC_DB 压到目标所需时间（按最大幅度折算速率）
const DUCK_HOLD_SEC := 1.4         # Boss 触发后保持压低的总时长（含下降段，之后开始恢复）
const DUCK_UP_SEC := 0.45          # 从压低平滑恢复到 MUSIC_DB 所需时间
const DUCK_TRIGGER_NAMES: Array[String] = ["boss", "boss_kill"]
const LIGHT_DUCK_DB := -3.5        # 节奏节点轻压低幅度
const LIGHT_DUCK_HOLD_SEC := 0.55  # 轻压低保持时长
const LIGHT_DUCK_TRIGGER_NAMES: Array[String] = ["wave_start", "wave_clear", "won", "lost", "skill_cryo", "skill_overdrive"]

var muted: bool = false
var music_volume: float = Data.DEFAULT_MUSIC_VOLUME
var sfx_volume: float = Data.DEFAULT_SFX_VOLUME
var settings_path: String = Data.AUDIO_SETTINGS_PATH
var boss_intensity: bool = false

var _boss_mix: float = 0.0          # 0.0 = 纯常规音乐，1.0 = 纯 Boss 高压音乐
var _streams: Dictionary = {}       # sound_name -> AudioStreamWAV
var _music_stream: AudioStreamWAV = null
var _music_boss_stream: AudioStreamWAV = null
var _music_player: AudioStreamPlayer = null
var _music_boss_player: AudioStreamPlayer = null
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _last_play_msec: Dictionary = {}
var _master_bus_idx: int = -1

var _music_duck_db: float = 0.0     # 当前音乐压低量（DUCK_DB..0）
var _music_duck_target_db: float = 0.0
var _music_duck_hold_left: float = 0.0  # 触发后剩余保持时间
var _pitch_index: Dictionary = {}   # sound_name -> 已播放次数（用于确定性音高轮换）
var _last_player: AudioStreamPlayer = null  # 最近一次 play() 选中的播放器（便于调试/测试）
var _last_pitch_scale: float = 1.0
var _web_bgm_pending: bool = false  # 网页版：等待用户首次手势后再起播 BGM


func _ready() -> void:
	_master_bus_idx = AudioServer.get_bus_index("Master")
	load_settings()
	_load_streams()
	_build_sfx_pool()
	_setup_music()


func _process(delta: float) -> void:
	_update_ducking(delta)
	_update_boss_mix(delta)
	_apply_music_volume()


## 加载全部音效与音乐（缺文件时跳过，不报错）。
func _load_streams() -> void:
	_streams.clear()
	_music_stream = null
	_music_boss_stream = null
	for sound_name in SFX_NAMES:
		var stream := _load_wav(AUDIO_DIR + sound_name + ".wav")
		if stream != null:
			_streams[sound_name] = stream
	_music_stream = _load_wav(AUDIO_DIR + MUSIC_NAME + ".wav")
	_music_boss_stream = _load_wav(AUDIO_DIR + MUSIC_BOSS_NAME + ".wav")
	_configure_music_loop()


## 读取 wav 为 AudioStreamWAV：桌面端直接从磁盘读原始文件（不依赖 .import 缓存）；
## 网页版（Web 导出）没有真实文件系统，改为加载导出包内已导入的资源。
func _load_wav(path: String) -> AudioStreamWAV:
	if OS.has_feature("web"):
		if ResourceLoader.exists(path):
			return load(path) as AudioStreamWAV
		return null
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		return AudioStreamWAV.load_from_file(abs_path)
	if ResourceLoader.exists(path):
		return load(path) as AudioStreamWAV
	return null


func _configure_music_loop() -> void:
	_configure_loop_for(_music_stream)
	_configure_loop_for(_music_boss_stream)


func _configure_loop_for(stream: AudioStreamWAV) -> void:
	if stream == null:
		return
	var loop_end_frames: int = int(stream.get_length() * stream.mix_rate)
	if stream.data.size() > 0:
		var bytes_per_frame: int = 2 * (2 if stream.stereo else 1)
		if stream.format == AudioStreamWAV.FORMAT_16_BITS and bytes_per_frame > 0:
			loop_end_frames = stream.data.size() / bytes_per_frame
	if loop_end_frames <= 0:
		return
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = loop_end_frames


func _build_sfx_pool() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SfxPlayer%d" % i
		player.volume_db = _sfx_player_db(0.0)
		add_child(player)
		_players.append(player)


func _setup_music() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	add_child(_music_player)
	if _music_stream != null:
		_music_player.stream = _music_stream
		_music_player.finished.connect(_on_music_finished)
	# Boss 高压变体：与常规音乐同帧起播，保持两轨相位对齐
	_music_boss_player = AudioStreamPlayer.new()
	_music_boss_player.name = "MusicBossPlayer"
	add_child(_music_boss_player)
	if _music_boss_stream != null:
		_music_boss_player.stream = _music_boss_stream
		_music_boss_player.finished.connect(_on_music_finished)
	_apply_music_volume()
	_apply_mute_state()
	# 网页版浏览器自动播放策略要求先有用户手势，因此 _ready 只装载不起播，等首个手势再开始
	_web_bgm_pending = OS.has_feature("web")
	if _web_bgm_pending:
		return
	_start_music()


## 启动双轨 BGM（已静音或网页版尚在等待首个手势时安全跳过）。
func _start_music() -> void:
	if muted or _web_bgm_pending:
		return
	if _music_player != null and _music_stream != null and not _music_player.playing:
		_music_player.play()
	if _music_boss_player != null and _music_boss_stream != null and not _music_boss_player.playing:
		_music_boss_player.play()


## 网页版首个用户手势到达时调用（_input 自动检测按键/鼠标/触摸/手柄按下）。
## 解除等待并起播双轨 BGM（若当前静音则只清除等待，取消静音时再起播）；返回是否解除了等待。
func notify_user_gesture() -> bool:
	if not _web_bgm_pending:
		return false
	_web_bgm_pending = false
	_start_music()
	return true


## 检测用户手势输入：网页版等待起播期间，任意按下类事件即触发 notify_user_gesture()。
func _input(event: InputEvent) -> void:
	if not _web_bgm_pending:
		return
	var gesture := false
	if event is InputEventMouseButton:
		gesture = event.pressed
	elif event is InputEventScreenTouch:
		gesture = event.pressed
	elif event is InputEventKey:
		gesture = event.pressed and not event.echo
	elif event is InputEventJoypadButton:
		gesture = event.pressed
	if gesture:
		notify_user_gesture()


func _on_music_finished() -> void:
	# 兜底：若环境未按 LOOP_FORWARD 循环，则手动重播；重播时保持当前目标音量（可能正在 ducking）
	if muted or _web_bgm_pending or _music_player == null:
		return
	_apply_music_volume()
	_start_music()


## 统一计算两轨音乐音量：基准 MUSIC_DB + 分轨音量偏移 + ducking + 等功率交叉淡化增益。
## 常规轨 gain = cos(mix * PI/2)，Boss 轨 gain = sin(mix * PI/2)；端点严格 1.0 / 0.0。
func _apply_music_volume() -> void:
	if _music_player == null:
		return
	if music_volume <= MIN_VOLUME:
		_music_player.volume_db = SILENCE_DB
		if _music_boss_player != null:
			_music_boss_player.volume_db = SILENCE_DB
		return
	var base_db: float = MUSIC_DB + linear_to_db(music_volume) + _music_duck_db
	var boss_ready: bool = _music_boss_stream != null and _music_boss_player != null
	var mix: float = clampf(_boss_mix, 0.0, 1.0) if boss_ready else 0.0
	var normal_gain: float = clampf(cos(mix * PI * 0.5), 0.0, 1.0)
	var boss_gain: float = clampf(sin(mix * PI * 0.5), 0.0, 1.0)
	_music_player.volume_db = SILENCE_DB if normal_gain <= MIN_VOLUME else base_db + linear_to_db(normal_gain)
	if _music_boss_player != null:
		_music_boss_player.volume_db = SILENCE_DB if boss_gain <= MIN_VOLUME else base_db + linear_to_db(boss_gain)


## 每帧推进 Boss 高压交叉淡化：进入 0.8s（0->1），退出 1.2s（1->0）；静音冻结，缺失 boss 流恒为 0。
func _update_boss_mix(delta: float) -> void:
	if _music_boss_stream == null:
		_boss_mix = 0.0
		return
	if muted:
		return
	if boss_intensity:
		_boss_mix = minf(1.0, _boss_mix + delta / BOSS_MIX_IN_SEC)
	else:
		_boss_mix = maxf(0.0, _boss_mix - delta / BOSS_MIX_OUT_SEC)


## 设置 Boss 高压音乐目标态；实际交叉淡化由 _process 驱动。
func set_boss_intensity(active: bool) -> void:
	boss_intensity = active


## 音效播放器最终 dB：1.0 时为 SFX_BASE_DB + trim（与旧响度完全一致）；<=0.001 时 -80 dB。
func _sfx_player_db(trim_db: float) -> float:
	if sfx_volume <= MIN_VOLUME:
		return SILENCE_DB
	return SFX_BASE_DB + trim_db + linear_to_db(sfx_volume)


func _update_sfx_players_volume() -> void:
	for player in _players:
		player.volume_db = _sfx_player_db(float(player.get_meta("trim_db", 0.0)))


## 设置音乐分轨音量（钳制 0..1），立刻应用到音乐播放器并可选持久化，返回新值。
func set_music_volume(v: float, persist: bool = true) -> float:
	music_volume = clampf(v, 0.0, 1.0)
	_apply_music_volume()
	if persist:
		save_settings()
	return music_volume


## 设置音效分轨音量（钳制 0..1），同步更新在播与后续播放器并可选持久化，返回新值。
func set_sfx_volume(v: float, persist: bool = true) -> float:
	sfx_volume = clampf(v, 0.0, 1.0)
	_update_sfx_players_volume()
	if persist:
		save_settings()
	return sfx_volume


## 把分轨音量与静音状态写入 settings_path（JSON）；成功返回 true。
func save_settings() -> bool:
	if settings_path == "":
		return false
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"music_volume": music_volume, "sfx_volume": sfx_volume, "muted": muted}))
	f.close()
	return true


## 读取 settings_path 的分轨音量与静音状态；缺文件或损坏 JSON 时安全回退默认 1.0 / 1.0 / 未静音并返回 false。
func load_settings() -> bool:
	music_volume = clampf(Data.DEFAULT_MUSIC_VOLUME, 0.0, 1.0)
	sfx_volume = clampf(Data.DEFAULT_SFX_VOLUME, 0.0, 1.0)
	muted = false
	var loaded := false
	if settings_path != "" and FileAccess.file_exists(settings_path):
		var f := FileAccess.open(settings_path, FileAccess.READ)
		if f != null:
			var text := f.get_as_text()
			f.close()
			var parser := JSON.new()
			if parser.parse(text) == OK and typeof(parser.data) == TYPE_DICTIONARY:
				var d: Dictionary = parser.data
				var any_valid := false
				if d.has("music_volume"):
					var mv: Variant = d["music_volume"]
					if typeof(mv) == TYPE_FLOAT or typeof(mv) == TYPE_INT:
						music_volume = clampf(float(mv), 0.0, 1.0)
						any_valid = true
				if d.has("sfx_volume"):
					var sv: Variant = d["sfx_volume"]
					if typeof(sv) == TYPE_FLOAT or typeof(sv) == TYPE_INT:
						sfx_volume = clampf(float(sv), 0.0, 1.0)
						any_valid = true
				if d.has("muted") and typeof(d["muted"]) == TYPE_BOOL:
					muted = bool(d["muted"])
					any_valid = true
				loaded = any_valid
	_apply_mute_state()
	if _music_player != null:
		_apply_music_volume()
	if not _players.is_empty():
		_update_sfx_players_volume()
	return loaded


## 把 muted 状态应用到 Master bus、音乐暂停状态与音效播放器停止（不改变播放进度/duck 状态）。
func _apply_mute_state() -> void:
	if _master_bus_idx >= 0:
		AudioServer.set_bus_mute(_master_bus_idx, muted)
	if _music_player != null:
		_music_player.stream_paused = muted
	if _music_boss_player != null:
		_music_boss_player.stream_paused = muted
	if muted:
		for player in _players:
			if player.playing:
				player.stop()


## 触发/续期 ducking：depth_db 为压低幅度（负值，越负越深），hold_sec 为保持时长。
## 若当前已有更深的压低 / 更长的保持（如 Boss 期间触发 wave_start），不会被拉浅或缩短：
## 目标取更深值（minf），保持剩余时间取更大值（maxf）。
func _trigger_duck(depth_db: float = DUCK_DB, hold_sec: float = DUCK_HOLD_SEC) -> void:
	if _music_duck_hold_left > 0.0:
		_music_duck_target_db = minf(_music_duck_target_db, depth_db)
		_music_duck_hold_left = maxf(_music_duck_hold_left, hold_sec)
	else:
		_music_duck_target_db = depth_db
		_music_duck_hold_left = hold_sec


## 每帧平滑推进 ducking。静音（音乐暂停）期间冻结计时与音量，不破坏状态。
func _update_ducking(delta: float) -> void:
	if muted or _music_player == null:
		return
	if _music_duck_hold_left > 0.0:
		_music_duck_hold_left = maxf(0.0, _music_duck_hold_left - delta)
		if _music_duck_hold_left <= 0.0:
			_music_duck_target_db = 0.0
	elif _music_duck_target_db != 0.0:
		_music_duck_target_db = 0.0
	if _music_duck_db > _music_duck_target_db:
		var rate_down: float = absf(DUCK_DB) / DUCK_DOWN_SEC
		_music_duck_db = maxf(_music_duck_target_db, _music_duck_db - rate_down * delta)
	elif _music_duck_db < _music_duck_target_db:
		var rate_up: float = absf(DUCK_DB) / DUCK_UP_SEC
		_music_duck_db = minf(_music_duck_target_db, _music_duck_db + rate_up * delta)


## 播放音效。未知名字、静音、音效音量为 0 时安全忽略；同名 35ms 内节流。
## "boss" / "boss_kill" 触发强 ducking；wave_start / wave_clear / won / lost 触发轻 ducking；
## hit / kill 做确定性音高轮换。
func play(sound_name: String) -> void:
	if muted or sfx_volume <= MIN_VOLUME:
		return
	if not _streams.has(sound_name):
		return
	var stream: AudioStreamWAV = _streams[sound_name]
	if stream == null:
		return
	var now: int = Time.get_ticks_msec()
	var last: int = int(_last_play_msec.get(sound_name, -1000000))
	if now - last < MIN_INTERVAL_MSEC:
		return
	_last_play_msec[sound_name] = now
	if DUCK_TRIGGER_NAMES.has(sound_name):
		_trigger_duck(DUCK_DB, DUCK_HOLD_SEC)
	elif LIGHT_DUCK_TRIGGER_NAMES.has(sound_name):
		_trigger_duck(LIGHT_DUCK_DB, LIGHT_DUCK_HOLD_SEC)
	var player := _pick_player()
	if player == null:
		return
	var trim_db: float = float(SFX_VOLUME_TRIM.get(sound_name, 0.0))
	player.set_meta("trim_db", trim_db)
	player.stream = stream
	player.volume_db = _sfx_player_db(trim_db)
	player.pitch_scale = _next_pitch_scale(sound_name)
	_last_player = player
	_last_pitch_scale = player.pitch_scale
	player.play()


## 确定性音高轮换：hit 按 0.94/1.0/1.06，kill 按 0.96/1.0/1.05/1.10 循环，其余恒为 1.0。
func _next_pitch_scale(sound_name: String) -> float:
	if not PITCH_VARY_NAMES.has(sound_name):
		return 1.0
	var cycle: Array = KILL_PITCH_CYCLE if sound_name == "kill" else PITCH_CYCLE
	var idx: int = int(_pitch_index.get(sound_name, 0))
	_pitch_index[sound_name] = idx + 1
	return float(cycle[idx % cycle.size()])


func _pick_player() -> AudioStreamPlayer:
	if _players.is_empty():
		return null
	# 优先找空闲播放器，避免打断正在响的音效
	for i in range(POOL_SIZE):
		var idx: int = (_next_player + i) % POOL_SIZE
		if not _players[idx].playing:
			_next_player = (idx + 1) % POOL_SIZE
			return _players[idx]
	# 全部在播时轮转抢占
	var chosen: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % POOL_SIZE
	return chosen


## 切换静音并返回新的 muted 值；同时静音 Master bus 与暂停/恢复两轨音乐，并持久化到 settings_path。
## ducking / boss 交叉淡化状态（当前压低量/保持计时/混合度）保持不变，取消静音后从原处继续。
func toggle_mute() -> bool:
	muted = not muted
	_apply_mute_state()
	if not muted:
		# 取消静音必来自用户手势（点击/按键），网页版也无需再等首个手势
		_web_bgm_pending = false
		_apply_music_volume()
		_start_music()
	save_settings()
	return muted
