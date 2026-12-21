extends Node
## 细胞阵地 —— 音频模块：负责全部音效与循环背景音乐。
## 用法：main.gd 中 new() 并 add_child；信号 game.sfx 连到 play()；M 键调用 toggle_mute()。
## 不依赖其他模块，也不依赖导入缓存：音频直接用 AudioStreamWAV.load_from_file 读取 audio/*.wav。

const AUDIO_DIR := "res://audio/"
const MUSIC_NAME := "music"

## 音效名全集（与 audio/<name>.wav 一一对应，共 28 个）
const SFX_NAMES: Array[String] = [
	"shoot_neutrophil", "shoot_macrophage", "shoot_plasma", "shoot_killer",
	"shoot_laser", "shoot_toxin", "shoot_weaken", "shoot_rail",
	"shoot_nk", "shoot_frost",
	"hit", "kill", "splash", "leak", "place", "upgrade", "sell",
	"wave_start", "wave_clear", "won", "lost", "click", "error", "boss",
	"shield_break", "split", "boss_skill", "boss_kill",
]

const POOL_SIZE := 12              # 同时可叠加的音效播放器数量
const MIN_INTERVAL_MSEC := 35      # 同一音效的最小触发间隔（避免连发叠成噪音）
const SFX_BASE_DB := -6.0          # 音效基础音量
const MUSIC_DB := -17.0            # 背景音乐音量（明显低于音效）
## 个别音效的额外音量微调（dB）：本身就该小声的再压低一些
const SFX_VOLUME_TRIM := {
	"hit": -8.0,
	"click": -9.0,
	"shoot_neutrophil": -2.0,
	"kill": -2.0,
	"shoot_laser": -2.0,
	"shoot_toxin": -1.0,
	"shoot_weaken": -1.0,
	"shoot_rail": 1.0,
	"shield_break": -1.0,
	"split": -1.0,
	"boss_skill": 1.0,
	"shoot_nk": -1.0,
	"shoot_frost": -1.0,
	"boss_kill": 3.0,
}

var muted: bool = false

var _streams: Dictionary = {}       # sound_name -> AudioStreamWAV
var _music_stream: AudioStreamWAV = null
var _music_player: AudioStreamPlayer = null
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _last_play_msec: Dictionary = {}
var _master_bus_idx: int = -1


func _ready() -> void:
	_master_bus_idx = AudioServer.get_bus_index("Master")
	_load_streams()
	_build_sfx_pool()
	_setup_music()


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
	_music_player.volume_db = MUSIC_DB
	add_child(_music_player)
	if _music_stream != null:
		_music_player.stream = _music_stream
		_music_player.finished.connect(_on_music_finished)
		if not muted:
			_music_player.play()


func _on_music_finished() -> void:
	# 兜底：若环境未按 LOOP_FORWARD 循环，则手动重播
	if muted or _music_player == null or _music_player.stream == null:
		return
	_music_player.play()


## 播放音效。未知名字安全忽略；静音时不播；同名 35ms 内节流。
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
	var player := _pick_player()
	if player == null:
		return
	player.stream = stream
	player.volume_db = SFX_BASE_DB + float(SFX_VOLUME_TRIM.get(sound_name, 0.0))
	player.play()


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
func toggle_mute() -> bool:
	muted = not muted
	if _master_bus_idx >= 0:
		AudioServer.set_bus_mute(_master_bus_idx, muted)
	if _music_player != null:
		_music_player.stream_paused = muted
		if not muted and _music_player.stream != null and not _music_player.playing:
			_music_player.play()
	if muted:
		for player in _players:
			if player.playing:
				player.stop()
	return muted
