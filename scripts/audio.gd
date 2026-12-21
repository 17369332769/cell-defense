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

const AUDIO_DIR := "res://audio/"
const MUSIC_NAME := "music"

## 音效名全集（与 audio/<name>.wav 一一对应，共 35 个：v5 的 33 个 + v6 的 combo / execute）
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
]

const POOL_SIZE := 12              # 同时可叠加的音效播放器数量
const MIN_INTERVAL_MSEC := 35      # 同一音效的最小触发间隔（避免连发叠成噪音）
const SFX_BASE_DB := -6.0          # 音效基础音量
const MUSIC_DB := -17.0            # 背景音乐音量（明显低于音效）

## 个体音量微调（dB）。wav 本身已按感知响度统一（见 tests/gen_audio.py 的 TARGET_RMS_DB）：
##   塔射击 -16 / 击杀·战斗·UI·select -15 / panel_open·close -16 / 波次·全局·变异·combo -14 /
##   execute -13 / Boss 三件套 -12.5 / hit -19 / click -20 / hover -23（明显轻于 click）。
## 这里给 Boss 家族 +2~+3 dB、给 execute +1.5 dB 强化重击层次；其余音效（含 v5 UI 音效）trim 均为 0。
const SFX_VOLUME_TRIM := {
	"boss": 2.0,
	"boss_kill": 3.0,
	"boss_skill": 2.0,
	"execute": 1.5,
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
const LIGHT_DUCK_TRIGGER_NAMES: Array[String] = ["wave_start", "wave_clear", "won", "lost"]

var muted: bool = false

var _streams: Dictionary = {}       # sound_name -> AudioStreamWAV
var _music_stream: AudioStreamWAV = null
var _music_player: AudioStreamPlayer = null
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


func _ready() -> void:
	_master_bus_idx = AudioServer.get_bus_index("Master")
	_load_streams()
	_build_sfx_pool()
	_setup_music()


func _process(delta: float) -> void:
	_update_ducking(delta)


## 加载全部音效与音乐（缺文件时跳过，不报错）。
func _load_streams() -> void:
	_streams.clear()
	_music_stream = null
	for sound_name in SFX_NAMES:
		var stream := _load_wav(AUDIO_DIR + sound_name + ".wav")
		if stream != null:
			_streams[sound_name] = stream
	_music_stream = _load_wav(AUDIO_DIR + MUSIC_NAME + ".wav")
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
	if _music_stream == null:
		return
	var loop_end_frames: int = int(_music_stream.get_length() * _music_stream.mix_rate)
	if _music_stream.data.size() > 0:
		var bytes_per_frame: int = 2 * (2 if _music_stream.stereo else 1)
		if _music_stream.format == AudioStreamWAV.FORMAT_16_BITS and bytes_per_frame > 0:
			loop_end_frames = _music_stream.data.size() / bytes_per_frame
	if loop_end_frames <= 0:
		return
	_music_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_music_stream.loop_begin = 0
	_music_stream.loop_end = loop_end_frames


func _build_sfx_pool() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SfxPlayer%d" % i
		player.volume_db = SFX_BASE_DB
		add_child(player)
		_players.append(player)


func _setup_music() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.volume_db = MUSIC_DB + _music_duck_db
	add_child(_music_player)
	if _music_stream != null:
		_music_player.stream = _music_stream
		_music_player.finished.connect(_on_music_finished)
		if not muted:
			_music_player.play()


func _on_music_finished() -> void:
	# 兜底：若环境未按 LOOP_FORWARD 循环，则手动重播；重播时保持当前目标音量（可能正在 ducking）
	if muted or _music_player == null or _music_player.stream == null:
		return
	_apply_music_volume()
	_music_player.play()


## 把当前音乐音量（基准 + ducking 偏移）写到音乐播放器。
func _apply_music_volume() -> void:
	if _music_player == null:
		return
	_music_player.volume_db = MUSIC_DB + _music_duck_db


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
	_apply_music_volume()


## 播放音效。未知名字安全忽略；静音时不播；同名 35ms 内节流。
## "boss" / "boss_kill" 触发强 ducking；wave_start / wave_clear / won / lost 触发轻 ducking；
## hit / kill 做确定性音高轮换。
func play(sound_name: String) -> void:
	if muted:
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
	player.stream = stream
	player.volume_db = SFX_BASE_DB + float(SFX_VOLUME_TRIM.get(sound_name, 0.0))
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


## 切换静音并返回新的 muted 值；同时静音 Master bus 与暂停/恢复音乐。
## ducking 状态（当前压低量/保持计时）保持不变，取消静音后从原处继续。
func toggle_mute() -> bool:
	muted = not muted
	if _master_bus_idx >= 0:
		AudioServer.set_bus_mute(_master_bus_idx, muted)
	if _music_player != null:
		_music_player.stream_paused = muted
		if not muted:
			_apply_music_volume()
			if _music_player.stream != null and not _music_player.playing:
				_music_player.play()
	if muted:
		for player in _players:
			if player.playing:
				player.stop()
	return muted
