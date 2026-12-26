extends SceneTree
## 细胞阵地 —— 音频模块无头测试。
## 运行：godot --headless --path "/Users/czy/Desktop/细胞阵地" --script res://tests/test_audio.gd
## 覆盖：39 个 wav 存在且有效、37 个音效全部加载并播放（含 v4 mutation、v5 四个 UI 音效、v6 combo/execute、v8 主动技能）、
##       未知名字安全忽略、静音切换、音乐自动循环播放、同名音效节流、播放器池、
##       v4 新增：响度目标命中（RMS 区间 + 同类差异 <= 1 dB）、hit vs kill 等听感区分、
##       hit 确定性音高轮换、Boss 出场/击杀音乐 ducking（下降/保持/恢复/静音冻结/重播保持音量）、
##       v5 新增：hover/select/panel_open/panel_close 存在可加载可播放、响度（hover 明显轻于 click）、
##       panel_open 上扬 / panel_close 下落听感区分、不触发 ducking、不继承 pitch 轮换、
##       v6 新增：combo/execute 存在可加载可播放与听感区分、execute +1.5 dB trim、kill 音高轮换、
##       分级 ducking（boss/boss_kill 强压低 -7 dB/1.4s；wave_start/wave_clear/won/lost 轻压低 -3.5 dB/0.55s；
##       轻压低不拉浅更深压低、不缩短其保持时间；轻->强可升级）、
##       v7 新增：music_boss.wav 存在/时长/接缝/响度/循环与双轨同步；分轨音量钳制与 dB 换算（含 muted/ducking 正交）、
##       JSON 持久化往返与损坏回退、Boss 高压交叉淡化 0->1->0 与缺失流回退、
##       v8 新增：skill_cryo（Q）/ skill_overdrive（E）可加载、播放、节流、音量 trim 与轻压低 BGM、冷暖听感区分。
##       v20 新增：muted 随音量持久化（JSON 往返 / 旧文件缺键回退 / 冷启动静音不自动起播）、
##       Web 首次手势起播 BGM（等待期不自动播放、非按压/回显输入不触发、按键/鼠标/触摸/手柄按下触发、
##       静音下只解除等待）、两首 BGM 扩长到 40s（A/B 双乐句不同）+ 接缝不超自然斜率 + Boss 打击层动态明显更强。
## 注：v2 的 25 + v3 的 3 + v4 的 1 + v5 的 4 + v6 的 2 + v8 的 2 = 37 个音效，加 music.wav、music_boss.wav 共 39 个 wav。

const AudioScript := preload("res://scripts/audio.gd")
const DataScript := preload("res://scripts/data.gd")
const TMP_SETTINGS_PATH := "user://__test_audio_settings_v7__.json"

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
const ALL_FILES: Array[String] = [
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
	"music",
	"music_boss",
]
## 时长允许区间（秒），与需求表一致
const DUR_RANGES := {
	"shoot_neutrophil": [0.07, 0.10],
	"shoot_macrophage": [0.16, 0.22],
	"shoot_plasma": [0.13, 0.18],
	"shoot_killer": [0.22, 0.30],
	"hit": [0.03, 0.05],
	"kill": [0.12, 0.18],
	"splash": [0.18, 0.25],
	"leak": [0.25, 0.35],
	"place": [0.12, 0.18],
	"upgrade": [0.30, 0.40],
	"sell": [0.16, 0.22],
	"wave_start": [0.35, 0.45],
	"wave_clear": [0.35, 0.45],
	"won": [1.0, 1.4],
	"lost": [1.0, 1.4],
	"click": [0.03, 0.05],
	"error": [0.10, 0.15],
	"boss": [0.7, 0.9],
	"shoot_laser": [0.12, 0.16],
	"shoot_toxin": [0.20, 0.26],
	"shoot_weaken": [0.16, 0.20],
	"shoot_rail": [0.28, 0.34],
	"shield_break": [0.22, 0.28],
	"split": [0.16, 0.20],
	"boss_skill": [0.45, 0.55],
	"shoot_nk": [0.16, 0.22],
	"shoot_frost": [0.16, 0.22],
	"boss_kill": [0.60, 0.85],
	"mutation": [0.38, 0.46],
	"hover": [0.04, 0.08],
	"select": [0.10, 0.18],
	"panel_open": [0.16, 0.24],
	"panel_close": [0.14, 0.22],
	"combo": [0.25, 0.31],
	"execute": [0.31, 0.37],
	"skill_cryo": [0.55, 0.75],
	"skill_overdrive": [0.55, 0.75],
	"music": [32.0, 48.0],
	"music_boss": [32.0, 48.0],
}
## v4 响度目标表（RMS dBFS）：与 tests/gen_audio.py 的 TARGET_RMS_DB 保持一致。
## 实测值（gen_audio.py 输出）全部精确命中目标；测试容差 ±0.5 dB。
const TARGET_RMS_DB := {
	"shoot_neutrophil": -16.0,
	"shoot_macrophage": -16.0,
	"shoot_plasma": -16.0,
	"shoot_killer": -16.0,
	"shoot_laser": -16.0,
	"shoot_toxin": -16.0,
	"shoot_weaken": -16.0,
	"shoot_rail": -16.0,
	"shoot_nk": -16.0,
	"shoot_frost": -16.0,
	"hit": -19.0,
	"click": -20.0,
	"kill": -15.0,
	"splash": -15.0,
	"split": -15.0,
	"shield_break": -15.0,
	"place": -15.0,
	"upgrade": -15.0,
	"sell": -15.0,
	"error": -15.0,
	"wave_start": -14.0,
	"wave_clear": -14.0,
	"leak": -14.0,
	"won": -14.0,
	"lost": -14.0,
	"mutation": -14.0,
	"boss": -12.5,
	"boss_skill": -12.5,
	"boss_kill": -12.5,
	"hover": -23.0,
	"select": -15.0,
	"panel_open": -16.0,
	"panel_close": -16.0,
	"combo": -14.0,
	"execute": -13.0,
	"skill_cryo": -13.5,
	"skill_overdrive": -13.0,
	"music": -17.3,
	"music_boss": -17.3,
}
const RMS_TOL_DB := 0.5

const TOWER_SHOTS := [
	"shoot_neutrophil", "shoot_macrophage", "shoot_plasma", "shoot_killer",
	"shoot_laser", "shoot_toxin", "shoot_weaken", "shoot_rail",
	"shoot_nk", "shoot_frost",
]
const COMBAT_GROUP := ["kill", "splash", "split", "shield_break"]
const UI_GROUP := ["place", "upgrade", "sell", "error", "select"]
const PANEL_GROUP := ["panel_open", "panel_close"]
const V5_UI_NAMES := ["hover", "select", "panel_open", "panel_close"]
const V6_NAMES := ["combo", "execute"]
const V8_NAMES := ["skill_cryo", "skill_overdrive"]
const WAVE_GROUP := ["wave_start", "wave_clear", "leak", "won", "lost", "mutation"]
const BOSS_GROUP := ["boss", "boss_kill", "boss_skill"]
const LIGHT_DUCK_TRIGGER_NAMES := ["wave_start", "wave_clear", "won", "lost", "skill_cryo", "skill_overdrive"]

var _passed := 0
var _failed := 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("PASS " + label)
	else:
		_failed += 1
		print("FAIL " + label)


func _initialize() -> void:
	_run.call_deferred()


func _any_player_playing(audio) -> bool:
	for p in audio._players:
		if p.playing:
			return true
	return false


func _count_playing(audio) -> int:
	var c := 0
	for p in audio._players:
		if p.playing:
			c += 1
	return c


## 统计 16-bit PCM 的 RMS / 峰值 / 时长 / 过零率 / 频谱重心近似（一阶差分能量比）。
## 返回 {rms, rms_db, peak, dur, zcr, centroid}。
func _stream_stats(stream: AudioStreamWAV) -> Dictionary:
	var data: PackedByteArray = stream.data
	var n: int = data.size() / 2
	var sum_sq := 0.0
	var diff_sq := 0.0
	var peak := 0
	var prev := 0
	var zc := 0
	for i in range(n):
		var v: int = data.decode_s16(i * 2)
		sum_sq += float(v) * float(v)
		if i > 0:
			var d: float = float(v - prev)
			diff_sq += d * d
			if (prev < 0 and v >= 0) or (prev >= 0 and v < 0):
				zc += 1
		prev = v
		var a: int = absi(v)
		if a > peak:
			peak = a
	var rms := 0.0
	if n > 0:
		rms = sqrt(sum_sq / float(n)) / 32768.0
	var rms_db := -120.0
	if rms > 1e-9:
		rms_db = 20.0 * log(rms) / log(10.0)
	var dur := stream.get_length()
	var zcr := 0.0
	if dur > 0.0:
		zcr = float(zc) / dur
	var centroid := 0.0
	if sum_sq > 0.0:
		centroid = sqrt(diff_sq / sum_sq) * stream.mix_rate / (2.0 * PI)
	return {
		"rms": rms, "rms_db": rms_db, "peak": float(peak) / 32768.0,
		"dur": dur, "zcr": zcr, "centroid": centroid, "frames": n,
	}


## 50ms 短时帧 RMS 的变异系数（标准差/均值）：衡量节奏脉冲动态（Boss 变体应明显更大）。
func _frame_rms_dynamics(stream: AudioStreamWAV, frame_sec: float = 0.05, max_sec: float = 8.0) -> float:
	var data: PackedByteArray = stream.data
	var total: int = data.size() / 2
	var frame_len: int = int(round(frame_sec * stream.mix_rate))
	var limit: int = mini(total, int(round(max_sec * stream.mix_rate)))
	var values: Array[float] = []
	var i := 0
	while i + frame_len <= limit:
		var sum_sq := 0.0
		for k in range(frame_len):
			var v: int = data.decode_s16((i + k) * 2)
			sum_sq += float(v) * float(v)
		values.append(sqrt(sum_sq / float(frame_len)))
		i += frame_len
	if values.is_empty():
		return 0.0
	var mean := 0.0
	for r in values:
		mean += r
	mean /= float(values.size())
	if mean <= 0.0:
		return 0.0
	var var_sum := 0.0
	for r in values:
		var_sum += (r - mean) * (r - mean)
	return sqrt(var_sum / float(values.size())) / mean


## 循环接缝质量：返回 {seam, p95}。seam 为首尾相邻采样跳变，p95 为全曲相邻采样步长 95 分位；
## 接缝跳变不超过自然波形斜率（且 <= 0.02 满刻度）即视为无“咔哒”爆音。
func _seam_stats(stream: AudioStreamWAV) -> Dictionary:
	var data: PackedByteArray = stream.data
	var n: int = data.size() / 2
	var seam_amp: float = absf(float(data.decode_s16(0) - data.decode_s16((n - 1) * 2))) / 32768.0
	var steps: Array[float] = []
	var prev: int = data.decode_s16(0)
	for i in range(1, n):
		var v: int = data.decode_s16(i * 2)
		steps.append(absf(float(v - prev)) / 32768.0)
		prev = v
	steps.sort()
	var p95: float = steps[int(steps.size() * 0.95)] if not steps.is_empty() else 0.0
	return {"seam": seam_amp, "p95": p95}


## 前半段与后半段（按偏移半段）的平均逐采样差异：> 0 表示 B 段不是 A 段的原样重复。
func _halves_mean_abs_diff(stream: AudioStreamWAV) -> float:
	var data: PackedByteArray = stream.data
	var n: int = data.size() / 2
	var half: int = n / 2
	if half <= 0:
		return 0.0
	var sum := 0.0
	var count := 0
	var i := 0
	while i < half:
		sum += absf(float(data.decode_s16(i * 2) - data.decode_s16((i + half) * 2))) / 32768.0
		count += 1
		i += 20
	return sum / float(maxi(count, 1))


## 组内最大-最小 RMS 差（dB）。
func _group_spread_db(stats: Dictionary, names: Array) -> float:
	var lo := 1e9
	var hi := -1e9
	for n in names:
		var db: float = float(stats[n]["rms_db"])
		lo = min(lo, db)
		hi = max(hi, db)
	return hi - lo


## 有效听感电平（dB）：wav RMS + SFX_BASE_DB + SFX_VOLUME_TRIM。
func _effective_db(audio, stats: Dictionary, sound_name: String) -> float:
	return float(stats[sound_name]["rms_db"]) + float(audio.SFX_BASE_DB) + float(audio.SFX_VOLUME_TRIM.get(sound_name, 0.0))


## 等待到距上次同名播放超过 gap_ms 真实毫秒（无头环境帧计时与真实毫秒不同步，不能用 create_timer 代替）。
func _wait_until_playable(audio, sound_name: String, gap_ms: int = 45) -> void:
	var guard := 0
	while Time.get_ticks_msec() - int(audio._last_play_msec.get(sound_name, 0)) <= gap_ms and guard < 200000:
		guard += 1
		await process_frame


func _reset_duck(audio) -> void:
	audio._music_duck_db = 0.0
	audio._music_duck_target_db = 0.0
	audio._music_duck_hold_left = 0.0
	audio._music_player.volume_db = audio.MUSIC_DB


func _run() -> void:
	print("=== test_audio 开始 ===")
	# v7：测试使用临时设置文件隔离，避免读写真实 user://audio_settings.json
	var tmp_abs := ProjectSettings.globalize_path(TMP_SETTINGS_PATH)
	if FileAccess.file_exists(tmp_abs):
		DirAccess.remove_absolute(tmp_abs)

	# ── 1. 文件存在且非空 ──────────────────────────────
	var files_ok := true
	for f in ALL_FILES:
		var abs_path := ProjectSettings.globalize_path("res://audio/" + f + ".wav")
		var exists := FileAccess.file_exists(abs_path)
		var size := 0
		if exists:
			var fa := FileAccess.open(abs_path, FileAccess.READ)
			if fa != null:
				size = fa.get_length()
				fa.close()
		if not exists or size <= 44:
			files_ok = false
			print("  缺失或为空: audio/%s.wav (size=%d)" % [f, size])
	_check(ALL_FILES.size() == 39, "素材清单共 39 个 wav（37 音效 + music + music_boss）")
	_check(files_ok, "audio/ 下 39 个 wav 文件全部存在且非空")
	_check(FileAccess.file_exists(ProjectSettings.globalize_path("res://audio/mutation.wav")), "v4 新增的 mutation.wav 存在")
	var v5_files_ok := true
	for n in V5_UI_NAMES:
		if not FileAccess.file_exists(ProjectSettings.globalize_path("res://audio/" + n + ".wav")):
			v5_files_ok = false
			print("  v5 缺失: audio/%s.wav" % n)
	_check(v5_files_ok, "v5 新增的 4 个 UI 音效 wav 全部存在（hover/select/panel_open/panel_close）")
	var v6_files_ok := true
	for n in V6_NAMES:
		if not FileAccess.file_exists(ProjectSettings.globalize_path("res://audio/" + n + ".wav")):
			v6_files_ok = false
			print("  v6 缺失: audio/%s.wav" % n)
	_check(v6_files_ok, "v6 新增的 combo.wav / execute.wav 存在")
	var v8_files_ok := true
	for n in V8_NAMES:
		if not FileAccess.file_exists(ProjectSettings.globalize_path("res://audio/" + n + ".wav")):
			v8_files_ok = false
			print("  v8 缺失: audio/%s.wav" % n)
	_check(v8_files_ok, "v8 新增的 skill_cryo.wav / skill_overdrive.wav 存在")

	# ── 2. 实例化 audio.gd 并检查预加载 ────────────────
	var audio = AudioScript.new()
	audio.settings_path = TMP_SETTINGS_PATH
	root.add_child(audio)
	await process_frame

	_check(audio.muted == false, "初始 muted == false")
	_check(audio.settings_path == TMP_SETTINGS_PATH and DataScript.AUDIO_SETTINGS_PATH == "user://audio_settings.json", "settings_path 可覆盖为临时路径，默认仍为 Data.AUDIO_SETTINGS_PATH")
	_check(is_equal_approx(audio.music_volume, DataScript.DEFAULT_MUSIC_VOLUME) and is_equal_approx(audio.sfx_volume, DataScript.DEFAULT_SFX_VOLUME), "初始分轨音量默认 1.0 / 1.0")
	var v5_names_ok := true
	for n in V5_UI_NAMES:
		if not audio.SFX_NAMES.has(n):
			v5_names_ok = false
	_check(audio.SFX_NAMES.size() == 37 and audio.SFX_NAMES.has("mutation"), "SFX_NAMES 共 37 个且包含 mutation")
	_check(v5_names_ok, "SFX_NAMES 包含 v5 的 hover/select/panel_open/panel_close")
	_check(audio._streams.size() == 37, "预加载了 37 个音效流（实际 %d）" % audio._streams.size())
	_check(audio._streams.has("mutation"), "mutation 音效流已加载")
	var v5_streams_ok := true
	for n in V5_UI_NAMES:
		if not audio._streams.has(n) or audio._streams[n] == null or audio._streams[n].data.size() == 0:
			v5_streams_ok = false
	_check(v5_streams_ok, "v5 四个 UI 音效流全部加载成功")
	var v6_names_ok := true
	var v6_streams_ok := true
	for n in V6_NAMES:
		if not audio.SFX_NAMES.has(n):
			v6_names_ok = false
		if not audio._streams.has(n) or audio._streams[n] == null or audio._streams[n].data.size() == 0:
			v6_streams_ok = false
	_check(v6_names_ok, "SFX_NAMES 包含 v6 的 combo/execute")
	_check(v6_streams_ok, "v6 combo/execute 音效流全部加载成功")
	var v8_names_ok := true
	var v8_streams_ok := true
	for n in V8_NAMES:
		if not audio.SFX_NAMES.has(n):
			v8_names_ok = false
		if not audio._streams.has(n) or audio._streams[n] == null or audio._streams[n].data.size() == 0:
			v8_streams_ok = false
	_check(v8_names_ok, "SFX_NAMES 包含 v8 主动技能 skill_cryo / skill_overdrive")
	_check(v8_streams_ok, "v8 skill_cryo / skill_overdrive 音效流全部加载成功")

	var all_loaded := true
	var all_dur_ok := true
	var stats: Dictionary = {}
	for n in SFX_NAMES:
		if not audio._streams.has(n):
			all_loaded = false
			print("  未加载: " + n)
			continue
		var st: AudioStreamWAV = audio._streams[n]
		if st == null or st.data.size() == 0 or st.get_length() <= 0.0 or st.mix_rate != 22050 or st.stereo:
			all_loaded = false
			print("  流无效: " + n)
			continue
		stats[n] = _stream_stats(st)
		var r: Array = DUR_RANGES[n]
		if st.get_length() < r[0] - 0.002 or st.get_length() > r[1] + 0.002:
			all_dur_ok = false
			print("  时长越界: %s = %.3fs，期望 %.2f-%.2f" % [n, st.get_length(), r[0], r[1]])
	_check(all_loaded, "全部 37 个音效流加载成功且有效（22050Hz 单声道 16bit PCM）")
	_check(all_dur_ok, "全部 37 个音效时长在需求区间内")

	# ── 3. 音乐流与播放器 ──────────────────────────────
	_check(audio._music_stream != null, "music.wav 加载成功")
	if audio._music_stream != null:
		var ml: float = audio._music_stream.get_length()
		_check(absf(ml - 40.0) <= 0.01, "v20 music.wav 扩长为 40s（实际 %.2fs）" % ml)
		_check(ml >= 32.0 - 0.01 and ml <= 48.0 + 0.01, "music.wav 时长 %.2fs 在 32-48s 区间" % ml)
		_check(audio._music_stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "音乐流设为 LOOP_FORWARD")
		_check(audio._music_stream.loop_begin == 0 and audio._music_stream.loop_end > 0, "音乐循环区间有效（begin=0, end=%d）" % audio._music_stream.loop_end)
		var ms := _stream_stats(audio._music_stream)
		_check(absf(float(ms["rms_db"]) - float(TARGET_RMS_DB["music"])) <= RMS_TOL_DB, "music RMS 命中目标 %.1f dB（实际 %.1f）" % [TARGET_RMS_DB["music"], ms["rms_db"]])
		var m_seam := _seam_stats(audio._music_stream)
		_check(float(m_seam["seam"]) <= 0.02 and float(m_seam["seam"]) <= float(m_seam["p95"]), "v20 music 首尾接缝无爆音（跳变 %.5f <= 0.02 且 <= 自然步长 p95 %.5f）" % [m_seam["seam"], m_seam["p95"]])
		var m_half_diff: float = _halves_mean_abs_diff(audio._music_stream)
		_check(m_half_diff > 0.002, "v20 music 40s 为 A/B 双乐句（后半段非前半段原样重复，平均差异 %.4f）" % m_half_diff)
	_check(audio._music_player != null, "音乐播放器已创建")
	_check(audio._music_player.stream == audio._music_stream, "音乐播放器已绑定音乐流")
	_check(audio._music_player.playing, "音乐在 _ready() 后自动开始播放")
	_check(audio._music_player.volume_db <= -16.0 and audio._music_player.volume_db >= -20.0, "音乐音量在 -16 ~ -20 dB（实际 %.1f）" % audio._music_player.volume_db)

	# v7：Boss 高压音乐变体 music_boss.wav 与双轨播放器
	_check(audio._music_boss_stream != null, "music_boss.wav 加载成功")
	if audio._music_boss_stream != null:
		var bl: float = audio._music_boss_stream.get_length()
		_check(absf(bl - 40.0) <= 0.01, "v20 music_boss.wav 扩长为 40s 且与 music 同长（%.2fs）" % bl)
		_check(audio._music_boss_stream.mix_rate == 22050 and not audio._music_boss_stream.stereo, "music_boss 采样率 22050Hz 16bit 单声道")
		_check(audio._music_boss_stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and audio._music_boss_stream.loop_begin == 0 and audio._music_stream != null and audio._music_boss_stream.loop_end == audio._music_stream.loop_end, "music_boss 循环配置与 music 一致（LOOP_FORWARD，loop_end=%d）" % audio._music_boss_stream.loop_end)
		var bs := _stream_stats(audio._music_boss_stream)
		_check(absf(float(bs["rms_db"]) - float(TARGET_RMS_DB["music_boss"])) <= RMS_TOL_DB, "music_boss RMS 命中目标 %.1f dB（实际 %.1f）" % [TARGET_RMS_DB["music_boss"], bs["rms_db"]])
		var bd: PackedByteArray = audio._music_boss_stream.data
		var b_seam := _seam_stats(audio._music_boss_stream)
		_check(float(b_seam["seam"]) <= 0.02 and float(b_seam["seam"]) <= float(b_seam["p95"]), "v20 music_boss 首尾接缝无爆音（跳变 %.5f <= 0.02 且 <= 自然步长 p95 %.5f）" % [b_seam["seam"], b_seam["p95"]])
		_check(audio._music_stream == null or bd != audio._music_stream.data, "music_boss.wav 与 music.wav 内容不同（独立变体）")
		var b_half_diff: float = _halves_mean_abs_diff(audio._music_boss_stream)
		_check(b_half_diff > 0.002, "v20 music_boss 40s 为 A/B 双乐句（后半段含加密打击与三全音张力层，平均差异 %.4f）" % b_half_diff)
		var b_dyn: float = _frame_rms_dynamics(audio._music_boss_stream)
		var m_dyn: float = _frame_rms_dynamics(audio._music_stream) if audio._music_stream != null else 0.0
		_check(b_dyn > m_dyn * 1.15, "music_boss 律动脉冲动态强于常规音乐（50ms 帧 RMS 变异 %.3f vs %.3f）" % [b_dyn, m_dyn])
		_check(b_dyn > m_dyn * 1.4, "v20 Boss 专属底鼓/军鼓打击层使节奏动态显著高于常规轨（%.3f >= 1.4 × %.3f）" % [b_dyn, m_dyn])
	_check(audio._music_boss_player != null, "Boss 音乐播放器已创建")
	_check(audio._music_boss_player.stream == audio._music_boss_stream, "Boss 音乐播放器已绑定 music_boss 流")
	_check(audio._music_boss_player.playing, "Boss 音乐与常规音乐同步起播")
	_check(audio._music_boss_stream != null and audio._music_stream != null and absf(audio._music_boss_stream.get_length() - audio._music_stream.get_length()) <= 0.001, "两轨音乐等长，循环相位对齐")
	_check(audio.SFX_BASE_DB <= -4.0 and audio.SFX_BASE_DB >= -8.0, "音效基础音量在 -4 ~ -8 dB（实际 %.1f）" % audio.SFX_BASE_DB)
	_check(audio._players.size() >= 8 and audio._players.size() <= 12, "音效播放器池大小 %d（8-12）" % audio._players.size())
	_check(audio.DUCK_DB <= -5.0 and audio.DUCK_DB >= -10.0, "ducking 压低幅度在 -5 ~ -10 dB（实际 %.1f）" % audio.DUCK_DB)
	_check(audio.DUCK_HOLD_SEC >= 1.2 and audio.DUCK_HOLD_SEC <= 1.6, "ducking 保持时长在 1.2 ~ 1.6s（实际 %.2f）" % audio.DUCK_HOLD_SEC)

	# ── 4. 响度统一检查（v4）──────────────────────────
	var rms_target_ok := true
	var peak_ok := true
	for n in SFX_NAMES:
		if not stats.has(n):
			continue
		var s: Dictionary = stats[n]
		var diff: float = absf(float(s["rms_db"]) - float(TARGET_RMS_DB[n]))
		if diff > RMS_TOL_DB:
			rms_target_ok = false
			print("  响度偏离: %s = %.2f dB，目标 %.1f dB（差 %.2f）" % [n, s["rms_db"], TARGET_RMS_DB[n], diff])
		if float(s["peak"]) > 0.96 or float(s["peak"]) < 0.05:
			peak_ok = false
			print("  峰值异常: %s = %.3f" % [n, s["peak"]])
	_check(rms_target_ok, "全部 37 个音效 wav RMS 命中各自目标（±%.1f dB），含 mutation、v5 UI、v6 combo/execute 与 v8 主动技能" % RMS_TOL_DB)
	_check(peak_ok, "全部音效峰值在 0.05 ~ 0.96 之间（无削波、无静音）")

	var tower_spread: float = _group_spread_db(stats, TOWER_SHOTS)
	var combat_spread: float = _group_spread_db(stats, COMBAT_GROUP)
	var ui_spread: float = _group_spread_db(stats, UI_GROUP)
	var wave_spread: float = _group_spread_db(stats, WAVE_GROUP)
	var boss_spread: float = _group_spread_db(stats, BOSS_GROUP)
	var panel_spread: float = _group_spread_db(stats, PANEL_GROUP)
	_check(tower_spread <= 1.0, "10 个塔射击音效同类差异 %.2f dB（<= 1 dB）" % tower_spread)
	_check(combat_spread <= 1.0, "击杀/战斗类（kill/splash/split/shield_break）差异 %.2f dB（<= 1 dB）" % combat_spread)
	_check(ui_spread <= 1.0, "UI 类（place/upgrade/sell/error/select）差异 %.2f dB（<= 1 dB）" % ui_spread)
	_check(panel_spread <= 1.0, "面板开合类（panel_open/panel_close）差异 %.2f dB（<= 1 dB）" % panel_spread)
	_check(wave_spread <= 1.0, "波次/全局/变异类差异 %.2f dB（<= 1 dB）" % wave_spread)
	_check(boss_spread <= 1.0, "Boss 三件套 wav 差异 %.2f dB（<= 1 dB）" % boss_spread)

	# 明确回归：之前偏响的 shoot_weaken / split 与其他同类对齐
	_check(absf(float(stats["shoot_weaken"]["rms_db"]) - float(stats["shoot_neutrophil"]["rms_db"])) <= 0.5, "shoot_weaken 与同级塔音效对齐（差异 %.2f dB）" % absf(float(stats["shoot_weaken"]["rms_db"]) - float(stats["shoot_neutrophil"]["rms_db"])))
	_check(absf(float(stats["split"]["rms_db"]) - float(stats["kill"]["rms_db"])) <= 0.5, "split 与 kill 同级对齐（差异 %.2f dB）" % absf(float(stats["split"]["rms_db"]) - float(stats["kill"]["rms_db"])))
	# 之前偏小的 hit / click 已抬升：比击杀类低 3~6 dB（仍轻但不至于听不见）
	var hit_minus_kill: float = float(stats["kill"]["rms_db"]) - float(stats["hit"]["rms_db"])
	var click_minus_kill: float = float(stats["kill"]["rms_db"]) - float(stats["click"]["rms_db"])
	_check(hit_minus_kill >= 3.0 and hit_minus_kill <= 5.0, "hit 比 kill 轻 %.1f dB（3~5 dB，已从 -23.3 抬升）" % hit_minus_kill)
	_check(click_minus_kill >= 4.0 and click_minus_kill <= 6.0, "click 比 kill 轻 %.1f dB（4~6 dB，已从 -24.7 抬升）" % click_minus_kill)

	# Boss 家族有效电平（wav RMS + BASE + TRIM）明显高于普通音效
	# execute 与 v8 主动技能属于独立的重击/技能档（与 Boss 同级或略低），不计入普通音效比较
	var boss_min_eff := 1e9
	for n in BOSS_GROUP:
		boss_min_eff = min(boss_min_eff, _effective_db(audio, stats, n))
	var normal_max_eff := -1e9
	for n in SFX_NAMES:
		if BOSS_GROUP.has(n) or n == "hit" or n == "click" or n == "execute" or V8_NAMES.has(n):
			continue
		normal_max_eff = max(normal_max_eff, _effective_db(audio, stats, n))
	_check(boss_min_eff - normal_max_eff >= 2.0, "Boss 音效有效电平至少比普通音效高 %.1f dB（>= 2 dB）" % (boss_min_eff - normal_max_eff))
	var execute_eff_tier: float = _effective_db(audio, stats, "execute")
	_check(execute_eff_tier > normal_max_eff and boss_min_eff - execute_eff_tier >= 0.5, "execute 处于普通音效与 Boss 之间的重击档（比普通高 %.1f dB，比 Boss 低 %.1f dB）" % [execute_eff_tier - normal_max_eff, boss_min_eff - execute_eff_tier])
	_check(float(audio.SFX_VOLUME_TRIM.get("boss_kill", 0.0)) > float(audio.SFX_VOLUME_TRIM.get("boss_skill", 0.0)), "boss_kill 的 trim 高于 boss_skill（击杀重音层次）")

	# v5 UI 音效响度与听感：hover 明显轻于 click（>= 2 dB），panel_open 上扬 / panel_close 下落
	var click_minus_hover: float = float(stats["click"]["rms_db"]) - float(stats["hover"]["rms_db"])
	_check(click_minus_hover >= 2.0, "hover 比 click 轻 %.1f dB（>= 2 dB，实测目标 -23 vs -20）" % click_minus_hover)
	_check(float(stats["hover"]["dur"]) <= 0.08, "hover 保持短小（%.3fs <= 0.08s）" % stats["hover"]["dur"])
	_check(float(stats["select"]["rms_db"]) <= float(stats["click"]["rms_db"]) + 6.0, "select 响度与 UI 类同档（%.1f dB）" % stats["select"]["rms_db"])
	_check(float(stats["panel_open"]["centroid"]) > float(stats["panel_close"]["centroid"]), "panel_open 频谱重心 %.0fHz 高于 panel_close %.0fHz（上扬 vs 下落）" % [stats["panel_open"]["centroid"], stats["panel_close"]["centroid"]])
	var v5_short_ok := true
	for n in V5_UI_NAMES:
		if float(stats[n]["dur"]) > 0.25:
			v5_short_ok = false
	_check(v5_short_ok, "v5 UI 音效全部短小（<= 0.25s，实测 hover %.2fs / select %.2fs / panel_open %.2fs / panel_close %.2fs）" % [stats["hover"]["dur"], stats["select"]["dur"], stats["panel_open"]["dur"], stats["panel_close"]["dur"]])

	# v6 combo / execute：时长、响度、execute +1.5 dB trim 层次
	_check(float(stats["combo"]["dur"]) >= 0.25 and float(stats["combo"]["dur"]) <= 0.31, "combo 时长约 0.28s（实际 %.3fs）" % stats["combo"]["dur"])
	_check(float(stats["execute"]["dur"]) >= 0.31 and float(stats["execute"]["dur"]) <= 0.37, "execute 时长约 0.34s（实际 %.3fs）" % stats["execute"]["dur"])
	_check(absf(float(audio.SFX_VOLUME_TRIM.get("execute", 0.0)) - 1.5) <= 0.0001, "execute 的 SFX_VOLUME_TRIM == 1.5（强化处决重击）")
	_check(absf(float(stats["combo"]["rms_db"]) - (-14.0)) <= RMS_TOL_DB, "combo RMS 命中 -14.0 dB（实际 %.1f）" % stats["combo"]["rms_db"])
	_check(absf(float(stats["execute"]["rms_db"]) - (-13.0)) <= RMS_TOL_DB, "execute RMS 命中 -13.0 dB（实际 %.1f）" % stats["execute"]["rms_db"])
	var combo_eff: float = _effective_db(audio, stats, "combo")
	var execute_eff: float = _effective_db(audio, stats, "execute")
	_check(execute_eff - combo_eff >= 2.0, "execute 有效电平比 combo 高 %.1f dB（>= 2 dB）" % (execute_eff - combo_eff))
	_check(float(stats["execute"]["centroid"]) > float(stats["hit"]["centroid"]) * 0.5, "execute 含高频切片瞬态（频谱重心 %.0fHz）" % stats["execute"]["centroid"])

	# v8 主动技能：时长 0.55~0.75s、适中音量（-4.5 / -3.5 dB）、冷 vs 暖听感区分
	for n in V8_NAMES:
		var d_ok: bool = float(stats[n]["dur"]) >= 0.55 and float(stats[n]["dur"]) <= 0.75
		_check(d_ok, "%s 时长在 0.55~0.75s（实际 %.3fs）" % [n, stats[n]["dur"]])
	_check(absf(audio.SFX_BASE_DB + float(audio.SFX_VOLUME_TRIM.get("skill_cryo", 0.0)) - (-4.5)) <= 0.01, "skill_cryo 播放音量 = %.2f dB（SFX_BASE_DB + 1.5 trim）" % (audio.SFX_BASE_DB + float(audio.SFX_VOLUME_TRIM.get("skill_cryo", 0.0))))
	_check(absf(audio.SFX_BASE_DB + float(audio.SFX_VOLUME_TRIM.get("skill_overdrive", 0.0)) - (-3.5)) <= 0.01, "skill_overdrive 播放音量 = %.2f dB（SFX_BASE_DB + 2.5 trim）" % (audio.SFX_BASE_DB + float(audio.SFX_VOLUME_TRIM.get("skill_overdrive", 0.0))))
	_check(absf(float(stats["skill_cryo"]["rms_db"]) - (-13.5)) <= RMS_TOL_DB, "skill_cryo RMS 命中 -13.5 dB（实际 %.1f）" % stats["skill_cryo"]["rms_db"])
	_check(absf(float(stats["skill_overdrive"]["rms_db"]) - (-13.0)) <= RMS_TOL_DB, "skill_overdrive RMS 命中 -13.0 dB（实际 %.1f）" % stats["skill_overdrive"]["rms_db"])
	var cryo_eff: float = _effective_db(audio, stats, "skill_cryo")
	var overdrive_eff: float = _effective_db(audio, stats, "skill_overdrive")
	_check(cryo_eff > normal_max_eff and overdrive_eff > cryo_eff, "技能有效电平高于普通音效，overdrive 高于 cryo（%.1f / %.1f dB）" % [cryo_eff, overdrive_eff])
	_check(float(stats["skill_cryo"]["centroid"]) >= float(stats["skill_overdrive"]["centroid"]) * 1.4 and float(stats["skill_cryo"]["zcr"]) > float(stats["skill_overdrive"]["zcr"]), "skill_cryo 冰晶高频透亮（重心 %.0fHz / 过零 %.0f）vs skill_overdrive 暖色和弦（%.0fHz / %.0f）" % [stats["skill_cryo"]["centroid"], stats["skill_cryo"]["zcr"], stats["skill_overdrive"]["centroid"], stats["skill_overdrive"]["zcr"]])

	# ── 5. 受击/击杀音效听感区分（v4）─────────────────
	var hit_s: Dictionary = stats["hit"]
	var kill_s: Dictionary = stats["kill"]
	_check(float(hit_s["dur"]) <= 0.06 and float(kill_s["dur"]) >= 0.12, "hit 极短（%.3fs）而 kill 明显更长（%.3fs）" % [hit_s["dur"], kill_s["dur"]])
	_check(float(hit_s["centroid"]) >= float(kill_s["centroid"]) * 1.5, "hit 频谱重心 %.0fHz 明显高于 kill %.0fHz（>= 1.5x）" % [hit_s["centroid"], kill_s["centroid"]])
	_check(float(hit_s["zcr"]) > float(kill_s["zcr"]), "hit 过零率 %.0f/s 高于 kill %.0f/s" % [hit_s["zcr"], kill_s["zcr"]])
	for other in ["kill", "boss_kill", "shield_break", "split"]:
		var os: Dictionary = stats[other]
		var rms_gap: float = float(os["rms_db"]) - float(hit_s["rms_db"])
		_check(rms_gap >= 3.0 and float(os["dur"]) > float(hit_s["dur"]) * 2.5, "%s 与 hit 区分明显（长 %.2f 倍、响 %.1f dB）" % [other, float(os["dur"]) / float(hit_s["dur"]), rms_gap])
	# 击杀类之间也各不相同：shield_break 高频碎裂、boss_kill 最长
	_check(float(stats["shield_break"]["centroid"]) >= float(kill_s["centroid"]) * 2.0, "shield_break 高频碎裂感区别于 kill（%.0fHz vs %.0fHz）" % [stats["shield_break"]["centroid"], kill_s["centroid"]])
	_check(float(stats["boss_kill"]["dur"]) >= 0.6 and float(stats["kill"]["dur"]) < float(stats["split"]["dur"]) and float(stats["split"]["dur"]) < float(stats["shield_break"]["dur"]), "kill < split < shield_break < boss_kill 的时长层次")

	# ── 6. 播放全部 37 个音效 + 未知名字 ───────────────
	for n in SFX_NAMES:
		audio.play(n)
	_check(true, "依次 play() 全部 37 个音效，无报错")
	# v5 UI 音效逐个可播放：绑定正确流、无变调、不触发 ducking
	var v5_play_ok := true
	for n in V5_UI_NAMES:
		await _wait_until_playable(audio, n)
		audio.play(n)
		if audio._last_player.stream != audio._streams[n] or absf(audio._last_player.pitch_scale - 1.0) > 0.0001:
			v5_play_ok = false
			print("  v5 播放异常: " + n)
	_check(v5_play_ok, "v5 四个 UI 音效逐个 play() 成功、绑定正确流且 pitch_scale == 1.0")
	# v6 combo / execute 逐个可播放，绑定正确流、不变调、不触发 ducking
	_reset_duck(audio)
	var v6_play_ok := true
	for n in V6_NAMES:
		await _wait_until_playable(audio, n)
		audio.play(n)
		if audio._last_player.stream != audio._streams[n] or absf(audio._last_player.pitch_scale - 1.0) > 0.0001:
			v6_play_ok = false
			print("  v6 播放异常: " + n)
	_check(v6_play_ok, "v6 combo/execute 逐个 play() 成功、绑定正确流且 pitch_scale == 1.0")
	_check(is_equal_approx(audio._music_duck_target_db, 0.0) and is_equal_approx(audio._music_duck_db, 0.0), "v6 combo/execute 不触发 ducking")

	# v8 主动技能逐个可播放：绑定正确流、音高 1.0、音量为 SFX_BASE_DB + trim，并轻压低 BGM
	_reset_duck(audio)
	var v8_play_ok := true
	for n in V8_NAMES:
		await _wait_until_playable(audio, n)
		audio.play(n)
		var expected_db: float = audio.SFX_BASE_DB + float(audio.SFX_VOLUME_TRIM.get(n, 0.0))
		if audio._last_player.stream != audio._streams[n] or absf(audio._last_player.pitch_scale - 1.0) > 0.0001 or not is_equal_approx(audio._last_player.volume_db, expected_db):
			v8_play_ok = false
			print("  v8 播放异常: %s (volume=%.2f, 期望 %.2f)" % [n, audio._last_player.volume_db, expected_db])
	_check(v8_play_ok, "v8 skill_cryo/skill_overdrive 逐个 play() 成功、绑定正确流、pitch 1.0 且音量为 SFX_BASE_DB + trim")
	_check(is_equal_approx(audio._music_duck_target_db, audio.LIGHT_DUCK_DB), "v8 技能音效触发轻压低 BGM（目标 %.1f dB）" % audio._music_duck_target_db)
	# 同名技能 35ms 内重复触发被节流
	await _wait_until_playable(audio, "skill_cryo")
	audio.play("skill_cryo")
	var cryo_t1: int = int(audio._last_play_msec.get("skill_cryo", 0))
	audio.play("skill_cryo")
	var cryo_t2: int = int(audio._last_play_msec.get("skill_cryo", 0))
	_check(cryo_t1 > 0 and cryo_t2 == cryo_t1, "skill_cryo 35ms 内重复触发被节流")
	await _wait_until_playable(audio, "skill_overdrive")
	audio.play("skill_overdrive")
	var over_t1: int = int(audio._last_play_msec.get("skill_overdrive", 0))
	audio.play("skill_overdrive")
	var over_t2: int = int(audio._last_play_msec.get("skill_overdrive", 0))
	_check(over_t1 > 0 and over_t2 == over_t1, "skill_overdrive 35ms 内重复触发被节流")
	_reset_duck(audio)
	_check(_any_player_playing(audio), "播放后至少有播放器处于 playing 状态（%d/%d）" % [_count_playing(audio), audio._players.size()])

	audio.play("nope")
	audio.play("")
	audio.play("music")
	audio.play("click_")
	_check(not audio._streams.has("nope") and not audio._streams.has("music"), "未知名字不被注册为音效，调用安全忽略")

	# 全部 12 个播放器同时叠加
	await create_timer(0.06).timeout
	for i in range(audio._players.size()):
		audio.play(SFX_NAMES[i % SFX_NAMES.size()])
	_check(_count_playing(audio) >= 2, "支持多个音效同时叠加播放（当前 %d 个在播）" % _count_playing(audio))

	# ── 7. 同名音效节流 ────────────────────────────────
	await _wait_until_playable(audio, "hit")
	var hit_before: int = int(audio._last_play_msec.get("hit", 0))
	audio.play("hit")
	var hit_t1: int = int(audio._last_play_msec.get("hit", 0))
	audio.play("hit")
	var hit_t2: int = int(audio._last_play_msec.get("hit", 0))
	_check(hit_t1 > hit_before and hit_t2 == hit_t1, "同名音效 35ms 内节流生效")

	# ── 8. hit 音高轮换 + 非轮换音效恒为 1.0（v4）─────
	await _wait_until_playable(audio, "hit")
	audio._pitch_index.clear()
	var expected_pitch := [0.94, 1.0, 1.06, 0.94]
	var pitch_got: Array = []
	var hit_player_ok := true
	for i in range(expected_pitch.size()):
		await _wait_until_playable(audio, "hit")
		audio.play("hit")
		pitch_got.append(audio._last_player.pitch_scale)
		if audio._last_player.stream != audio._streams["hit"]:
			hit_player_ok = false
	var pitch_match := true
	for i in range(expected_pitch.size()):
		if absf(float(pitch_got[i]) - float(expected_pitch[i])) > 0.0001:
			pitch_match = false
			print("  pitch[%d] = %.3f，期望 %.2f" % [i, pitch_got[i], expected_pitch[i]])
	_check(hit_player_ok, "hit 播放时选中的播放器绑定了 hit 流")
	_check(pitch_match, "hit 的 pitch_scale 确定性轮换 0.94 / 1.0 / 1.06 / 0.94（实际 %s）" % str(pitch_got))
	_check(audio.PITCH_CYCLE.size() == 3 and audio.PITCH_VARY_NAMES.has("hit"), "PITCH_CYCLE 三档且 hit 在轮换名单中")

	# v6：kill 加入确定性音高轮换 [0.96, 1.0, 1.05, 1.10]
	audio._pitch_index.clear()
	var kill_expected := [0.96, 1.0, 1.05, 1.10, 0.96]
	var kill_got: Array = []
	var kill_player_ok := true
	for i in range(kill_expected.size()):
		await _wait_until_playable(audio, "kill")
		audio.play("kill")
		kill_got.append(audio._last_player.pitch_scale)
		if audio._last_player.stream != audio._streams["kill"]:
			kill_player_ok = false
	var kill_pitch_match := true
	for i in range(kill_expected.size()):
		if absf(float(kill_got[i]) - float(kill_expected[i])) > 0.0001:
			kill_pitch_match = false
			print("  kill pitch[%d] = %.3f，期望 %.2f" % [i, kill_got[i], kill_expected[i]])
	_check(kill_player_ok, "kill 播放时选中的播放器绑定了 kill 流")
	_check(kill_pitch_match, "kill 的 pitch_scale 确定性轮换 0.96 / 1.0 / 1.05 / 1.10 / 0.96（实际 %s）" % str(kill_got))
	_check(audio.PITCH_VARY_NAMES.has("kill") and audio.PITCH_VARY_NAMES.has("hit") and audio.KILL_PITCH_CYCLE.size() == 4, "PITCH_VARY_NAMES 含 hit 与 kill，KILL_PITCH_CYCLE 四档")

	# 非轮换音效（如 splash）恒为 1.0，不继承上一次 hit/kill 的变调
	await _wait_until_playable(audio, "splash")
	audio.play("splash")
	_check(absf(audio._last_player.pitch_scale - 1.0) <= 0.0001, "非轮换音效 splash 的 pitch_scale 恒为 1.0（不会继承上一次 hit/kill 的变调）")

	# ── 9. 静音切换 ────────────────────────────────────
	var master_idx: int = AudioServer.get_bus_index("Master")
	_check(master_idx >= 0, "Master bus 存在（index=%d）" % master_idx)
	var click_stamp: int = int(audio._last_play_msec.get("click", 0))

	var r1: bool = audio.toggle_mute()
	_check(r1 == true and audio.muted == true, "toggle_mute() 第一次调用返回 true 且 muted == true")
	_check(AudioServer.is_bus_mute(master_idx), "静音时 Master bus 被静音")
	_check(audio._music_player.stream_paused == true, "静音时音乐暂停")
	audio.play("click")
	audio.play("nope")
	_check(int(audio._last_play_msec.get("click", 0)) == click_stamp, "静音期间 play() 直接忽略（不更新节流时间戳）")
	_check(_count_playing(audio) == 0, "静音时已停止所有音效播放器")

	var r2: bool = audio.toggle_mute()
	_check(r2 == false and audio.muted == false, "toggle_mute() 第二次调用返回 false 且 muted == false")
	_check(not AudioServer.is_bus_mute(master_idx), "取消静音后 Master bus 解除静音")
	_check(audio._music_player.playing and audio._music_player.stream_paused == false, "取消静音后音乐恢复播放")

	await create_timer(0.06).timeout
	audio.play("click")
	_check(int(audio._last_play_msec.get("click", 0)) != click_stamp, "取消静音后 play() 恢复正常")
	_check(_any_player_playing(audio), "取消静音后音效播放器重新开始播放")

	# 第三次切换确认可反复翻转
	var r3: bool = audio.toggle_mute()
	_check(r3 == true and audio.muted == true, "再次 toggle_mute() 仍能正确翻转为 true")
	var r4: bool = audio.toggle_mute()
	_check(r4 == false and audio.muted == false, "再次 toggle_mute() 翻回 false，最终恢复非静音")
	_check(not AudioServer.is_bus_mute(master_idx), "测试结束时 Master bus 未静音")

	# ── 10. Boss ducking（v4）──────────────────────────
	_reset_duck(audio)
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB), "重置后音乐音量 == MUSIC_DB（%.1f dB）" % audio._music_player.volume_db)
	_check(is_equal_approx(audio._music_duck_target_db, 0.0), "初始 ducking 目标为 0 dB")
	# boss_skill 不应触发 ducking
	await _wait_until_playable(audio, "boss_skill")
	audio.play("boss_skill")
	_check(is_equal_approx(audio._music_duck_target_db, 0.0) and is_equal_approx(audio._music_duck_db, 0.0), "play(\"boss_skill\") 不触发 ducking")
	await create_timer(0.05).timeout

	await _wait_until_playable(audio, "boss")
	audio.play("boss")
	_check(is_equal_approx(audio._music_duck_target_db, audio.DUCK_DB) and audio._music_duck_hold_left > 0.0, "play(\"boss\") 触发 ducking 目标 %.1f dB" % audio._music_duck_target_db)
	await create_timer(0.22).timeout
	var ducked_db: float = audio._music_player.volume_db
	_check(ducked_db <= audio.MUSIC_DB + audio.DUCK_DB + 0.2 and ducked_db >= audio.MUSIC_DB + audio.DUCK_DB - 0.2, "boss 后约 0.2s 音乐平滑压到 %.2f dB（目标 %.1f）" % [ducked_db, audio.MUSIC_DB + audio.DUCK_DB])
	_check(audio._music_duck_db <= audio.DUCK_DB + 0.2 and audio._music_duck_db >= audio.DUCK_DB - 0.01, "压低量到达 %.2f dB" % audio._music_duck_db)

	# 保持阶段：约 0.8s 时仍在压低
	await create_timer(0.55).timeout
	_check(audio._music_duck_db <= audio.DUCK_DB + 0.05, "约 0.8s 时仍保持压低（%.2f dB）" % audio._music_duck_db)

	# 重播（_on_music_finished）保持当前目标音量
	var vol_before: float = audio._music_player.volume_db
	audio._music_player.stop()
	audio._on_music_finished()
	_check(audio._music_player.playing and is_equal_approx(audio._music_player.volume_db, vol_before), "_on_music_finished 重播时保持当前 ducking 音量（%.2f dB）" % audio._music_player.volume_db)

	# 静音期间 duck 状态冻结不破坏
	var duck_snapshot: float = audio._music_duck_db
	var hold_snapshot: float = audio._music_duck_hold_left
	audio.toggle_mute()
	await create_timer(0.30).timeout
	_check(audio._music_duck_db == duck_snapshot and audio._music_duck_hold_left == hold_snapshot, "静音期间 ducking 状态冻结不变")
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB + audio._music_duck_db), "静音期间音乐音量仍与当前 duck 量一致")
	audio.toggle_mute()
	_check(not audio.muted and audio._music_player.playing, "ducking 测试中取消静音后音乐恢复播放")

	# 等待保持结束 + 平滑恢复
	await create_timer(1.6).timeout
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB) and is_equal_approx(audio._music_duck_db, 0.0), "经过保持时间后音乐平滑恢复到 MUSIC_DB（实际 %.2f dB）" % audio._music_player.volume_db)

	# boss_kill 同样触发 ducking，且立刻可再次触发（缩短已保持的计时）
	_reset_duck(audio)
	await _wait_until_playable(audio, "boss_kill")
	await create_timer(0.05).timeout
	audio.play("boss_kill")
	_check(is_equal_approx(audio._music_duck_target_db, audio.DUCK_DB) and audio._music_duck_hold_left >= audio.DUCK_HOLD_SEC - 0.05, "play(\"boss_kill\") 同样触发 ducking（保持 %.2fs）" % audio._music_duck_hold_left)
	await create_timer(0.20).timeout
	_check(audio._music_player.volume_db <= audio.MUSIC_DB + audio.DUCK_DB + 0.25, "boss_kill 后音乐被压低（%.2f dB）" % audio._music_player.volume_db)
	_reset_duck(audio)

	# v5 UI 音效不触发 ducking，也不受 ducking 影响（出现在 Boss 压低期间也能正常播）
	_reset_duck(audio)
	await create_timer(0.05).timeout
	for n in V5_UI_NAMES:
		await _wait_until_playable(audio, n)
		audio.play(n)
	_check(is_equal_approx(audio._music_duck_target_db, 0.0) and is_equal_approx(audio._music_duck_db, 0.0), "v5 UI 音效（hover/select/panel_open/panel_close）不触发 ducking")
	# hover 悬停音在 35ms 内连发同样被节流
	_reset_duck(audio)

	# ── 10b. v6 分级 ducking ────────────────────────────
	_check(is_equal_approx(audio.DUCK_DB, -7.0) and is_equal_approx(audio.DUCK_HOLD_SEC, 1.4), "强压低参数：DUCK_DB=-7.0 / DUCK_HOLD_SEC=1.4")
	_check(is_equal_approx(audio.LIGHT_DUCK_DB, -3.5) and is_equal_approx(audio.LIGHT_DUCK_HOLD_SEC, 0.55), "轻压低参数：LIGHT_DUCK_DB=-3.5 / LIGHT_DUCK_HOLD_SEC=0.55")

	# wave_start / wave_clear / won / lost 均触发轻压低
	for n in LIGHT_DUCK_TRIGGER_NAMES:
		_reset_duck(audio)
		await _wait_until_playable(audio, n)
		audio.play(n)
		_check(is_equal_approx(audio._music_duck_target_db, audio.LIGHT_DUCK_DB) and audio._music_duck_hold_left > audio.LIGHT_DUCK_HOLD_SEC - 0.06, "play(\"%s\") 触发轻压低 %.1f dB（保持 %.2fs）" % [n, audio._music_duck_target_db, audio._music_duck_hold_left])

	# 轻压低包络：0.15s 内压到 -3.5 dB，保持约 0.55s 后 0.45s 恢复
	_reset_duck(audio)
	await _wait_until_playable(audio, "wave_start")
	audio.play("wave_start")
	await create_timer(0.20).timeout
	var light_db: float = audio._music_player.volume_db
	_check(light_db <= audio.MUSIC_DB + audio.LIGHT_DUCK_DB + 0.2 and light_db >= audio.MUSIC_DB + audio.LIGHT_DUCK_DB - 0.3, "wave_start 后约 0.2s 音乐平滑压到 %.2f dB（目标 %.1f）" % [light_db, audio.MUSIC_DB + audio.LIGHT_DUCK_DB])
	await create_timer(0.20).timeout
	_check(audio._music_duck_hold_left > 0.0 and audio._music_duck_db <= audio.LIGHT_DUCK_DB + 0.05, "约 0.4s 时仍保持轻压低（%.2f dB）" % audio._music_duck_db)
	await create_timer(0.60).timeout
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB) and is_equal_approx(audio._music_duck_db, 0.0), "轻压低保持结束后恢复 MUSIC_DB（实际 %.2f dB）" % audio._music_player.volume_db)

	# Boss 强压低期间触发 wave_start：不得拉浅目标、不得缩短保持时间
	_reset_duck(audio)
	await _wait_until_playable(audio, "wave_start")
	await _wait_until_playable(audio, "boss")
	audio.play("boss")
	audio.play("wave_start")
	_check(is_equal_approx(audio._music_duck_target_db, audio.DUCK_DB), "强压低期间触发 wave_start 不拉浅目标（仍为 %.1f dB）" % audio._music_duck_target_db)
	_check(audio._music_duck_hold_left > audio.LIGHT_DUCK_HOLD_SEC + 0.3, "强压低期间触发 wave_start 不缩短保持（剩余 %.2fs > 0.55s）" % audio._music_duck_hold_left)
	await create_timer(0.75).timeout
	_check(audio._music_duck_hold_left > 0.0 and is_equal_approx(audio._music_duck_target_db, audio.DUCK_DB) and audio._music_player.volume_db <= audio.MUSIC_DB + audio.DUCK_DB + 0.25, "约 0.75s 时仍按强压低保持（%.2f dB，剩余 %.2fs）" % [audio._music_player.volume_db, audio._music_duck_hold_left])
	_reset_duck(audio)

	# 轻压低期间触发 Boss：升级为强压低并延长保持
	_reset_duck(audio)
	await _wait_until_playable(audio, "wave_start")
	audio.play("wave_start")
	_check(is_equal_approx(audio._music_duck_target_db, audio.LIGHT_DUCK_DB), "轻压低先触发（目标 %.1f dB）" % audio._music_duck_target_db)
	await _wait_until_playable(audio, "boss")
	audio.play("boss")
	_check(is_equal_approx(audio._music_duck_target_db, audio.DUCK_DB) and audio._music_duck_hold_left >= audio.DUCK_HOLD_SEC - 0.02, "轻压低期间触发 boss 升级为强压低 %.1f dB（保持 %.2fs）" % [audio._music_duck_target_db, audio._music_duck_hold_left])
	_reset_duck(audio)

	# ── 10c. v7 分轨音量（钳制 / dB 换算 / 与 muted/ducking 正交）──
	_reset_duck(audio)
	audio.set_boss_intensity(false)
	audio._boss_mix = 0.0
	audio.set_music_volume(1.0, false)
	audio.set_sfx_volume(1.0, false)
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB), "音量 1.0 时常规轨音量精确等于 MUSIC_DB（偏移 0 dB，%.2f）" % audio._music_player.volume_db)
	_check(is_equal_approx(audio._music_boss_player.volume_db, audio.SILENCE_DB), "纯常规态 Boss 轨为 -80.0 dB")

	var rv_m: float = audio.set_music_volume(-0.5, false)
	_check(rv_m == 0.0 and audio.music_volume == 0.0, "set_music_volume(-0.5) 钳制为 0.0 并返回 0.0")
	_check(is_equal_approx(audio._music_player.volume_db, audio.SILENCE_DB) and is_equal_approx(audio._music_boss_player.volume_db, audio.SILENCE_DB), "音乐音量 0 时两轨均为 -80.0 dB")
	rv_m = audio.set_music_volume(1.5, false)
	_check(rv_m == 1.0 and audio.music_volume == 1.0, "set_music_volume(1.5) 钳制为 1.0 并返回 1.0")
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB), "音乐音量回到 1.0 时恢复 MUSIC_DB（%.2f dB）" % audio._music_player.volume_db)
	rv_m = audio.set_music_volume(0.5, false)
	_check(absf(rv_m - 0.5) <= 0.0001 and is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB + linear_to_db(0.5)), "音乐音量 0.5 时音量 = MUSIC_DB + linear_to_db(0.5)（%.2f dB）" % audio._music_player.volume_db)

	# 与 ducking 正交叠加
	audio._music_duck_db = audio.DUCK_DB
	audio._apply_music_volume()
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB + linear_to_db(0.5) + audio.DUCK_DB), "分轨音量 0.5 与 ducking 正交叠加（%.2f dB）" % audio._music_player.volume_db)
	_reset_duck(audio)

	# 与 muted 正交：静音期间改音量仍记录并正确换算，取消静音后保持新值
	audio.set_music_volume(0.25, false)
	audio.toggle_mute()
	audio.set_music_volume(0.75, false)
	_check(audio.muted and is_equal_approx(audio.music_volume, 0.75) and is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB + linear_to_db(0.75)), "静音期间修改音乐音量仍记录并正确换算（%.2f dB）" % audio._music_player.volume_db)
	audio.toggle_mute()
	_check(not audio.muted and audio._music_player.playing and audio._music_boss_player.playing and is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB + linear_to_db(0.75)), "取消静音后保持新音乐音量并恢复两轨播放")
	audio.set_music_volume(1.0, false)

	# 音效分轨音量
	for p in audio._players:
		p.stop()
	var rv_s: float = audio.set_sfx_volume(-2.0, false)
	_check(rv_s == 0.0 and audio.sfx_volume == 0.0, "set_sfx_volume(-2.0) 钳制为 0.0")
	var all_silent := true
	for p in audio._players:
		if not is_equal_approx(p.volume_db, audio.SILENCE_DB):
			all_silent = false
	_check(all_silent, "音效音量 0 时所有音效播放器为 -80.0 dB")
	await _wait_until_playable(audio, "click")
	var click_ts_before: int = int(audio._last_play_msec.get("click", 0))
	audio.play("click")
	_check(int(audio._last_play_msec.get("click", 0)) == click_ts_before and not _any_player_playing(audio), "音效音量为 0 时 play() 直接跳过（不播放、不更新时间戳）")
	rv_s = audio.set_sfx_volume(1.5, false)
	_check(rv_s == 1.0 and audio.sfx_volume == 1.0, "set_sfx_volume(1.5) 钳制为 1.0")
	await _wait_until_playable(audio, "boss_kill")
	audio.play("boss_kill")
	_check(is_equal_approx(audio._last_player.volume_db, audio.SFX_BASE_DB + 3.0), "音效音量 1.0 时 boss_kill 音量 = SFX_BASE_DB + 3.0 trim（%.2f dB）" % audio._last_player.volume_db)
	audio.set_sfx_volume(0.5, false)
	_check(is_equal_approx(audio._last_player.volume_db, audio.SFX_BASE_DB + 3.0 + linear_to_db(0.5)), "set_sfx_volume(0.5) 同步更新在播播放器音量（含 trim，%.2f dB）" % audio._last_player.volume_db)
	await _wait_until_playable(audio, "click")
	audio.play("click")
	_check(is_equal_approx(audio._last_player.volume_db, audio.SFX_BASE_DB + linear_to_db(0.5)), "新播放音效使用当前 sfx_volume（click 无 trim，%.2f dB）" % audio._last_player.volume_db)
	audio.set_sfx_volume(1.0, false)
	_reset_duck(audio)

	# ── 10d. v7 分轨设置持久化（临时路径隔离）────────────
	audio.settings_path = TMP_SETTINGS_PATH
	if FileAccess.file_exists(tmp_abs):
		DirAccess.remove_absolute(tmp_abs)
	_check(not audio.load_settings(), "缺少设置文件时 load_settings() 返回 false")
	_check(is_equal_approx(audio.music_volume, 1.0) and is_equal_approx(audio.sfx_volume, 1.0), "缺文件安全回退默认分轨音量 1.0 / 1.0")
	audio.set_music_volume(0.35, true)
	audio.set_sfx_volume(0.6, true)
	_check(FileAccess.file_exists(tmp_abs), "set_*_volume(persist=true) 写入 settings_path 临时文件")
	# 打乱内存值后从文件往返恢复
	audio.music_volume = 1.0
	audio.sfx_volume = 1.0
	audio._apply_music_volume()
	audio._update_sfx_players_volume()
	var load_ok: bool = audio.load_settings()
	_check(load_ok and absf(audio.music_volume - 0.35) <= 0.001 and absf(audio.sfx_volume - 0.6) <= 0.001, "save_settings / load_settings 往返正确（music=%.2f, sfx=%.2f）" % [audio.music_volume, audio.sfx_volume])
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB + linear_to_db(0.35)), "load_settings() 读取后立即应用到音乐播放器（%.2f dB）" % audio._music_player.volume_db)
	# 损坏 JSON 安全回退默认值
	var bad_f := FileAccess.open(TMP_SETTINGS_PATH, FileAccess.WRITE)
	bad_f.store_string("{ this is not valid json ]]")
	bad_f.close()
	_check(not audio.load_settings() and is_equal_approx(audio.music_volume, 1.0) and is_equal_approx(audio.sfx_volume, 1.0), "损坏 JSON 安全回退默认 1.0 / 1.0 且不报错")
	var sfx_default_ok := true
	for p in audio._players:
		if not is_equal_approx(p.volume_db, audio.SFX_BASE_DB + float(p.get_meta("trim_db", 0.0))):
			sfx_default_ok = false
	_check(sfx_default_ok and is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB), "损坏回退后播放器音量同步回默认（音乐 %.2f dB）" % audio._music_player.volume_db)
	# 非 JSON 对象（如数组）同样安全回退
	var arr_f := FileAccess.open(TMP_SETTINGS_PATH, FileAccess.WRITE)
	arr_f.store_string("[1, 2, 3]")
	arr_f.close()
	_check(not audio.load_settings() and is_equal_approx(audio.music_volume, 1.0) and is_equal_approx(audio.sfx_volume, 1.0), "非对象 JSON 安全回退默认 1.0 / 1.0")
	# 显式 save_settings()
	audio.set_music_volume(0.8, false)
	var save_ok: bool = audio.save_settings()
	_check(save_ok and FileAccess.file_exists(tmp_abs), "save_settings() 显式写入成功")
	audio.set_music_volume(1.0, false)
	audio.set_sfx_volume(1.0, false)
	DirAccess.remove_absolute(tmp_abs)

	# ── 10e. v7 Boss 高压音乐交叉淡化 ────────────────────
	_reset_duck(audio)
	audio.set_music_volume(1.0, false)
	audio.set_sfx_volume(1.0, false)
	audio.set_boss_intensity(false)
	audio._boss_mix = 0.0
	audio._apply_music_volume()
	_check(audio.boss_intensity == false and is_equal_approx(audio._boss_mix, 0.0), "初始 boss_intensity == false 且 _boss_mix == 0.0")
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB) and is_equal_approx(audio._music_boss_player.volume_db, audio.SILENCE_DB), "纯常规态：常规轨 MUSIC_DB、Boss 轨 -80.0 dB")
	# 0 -> 1（约 0.8s）
	audio.set_boss_intensity(true)
	_check(audio.boss_intensity == true, "set_boss_intensity(true) 更新目标态")
	await create_timer(0.40).timeout
	_check(audio._boss_mix > 0.25 and audio._boss_mix < 0.85, "0.4s 时 _boss_mix 处于交叉过渡中（%.2f）" % audio._boss_mix)
	_check(audio._music_boss_player.volume_db > audio.SILENCE_DB and audio._music_player.volume_db < audio.MUSIC_DB, "过渡中常规轨下降、Boss 轨上升（%.2f / %.2f dB）" % [audio._music_player.volume_db, audio._music_boss_player.volume_db])
	await create_timer(0.55).timeout
	_check(is_equal_approx(audio._boss_mix, 1.0), "约 0.95s 后 _boss_mix 到达 1.0（实际 %.3f）" % audio._boss_mix)
	_check(is_equal_approx(audio._music_player.volume_db, audio.SILENCE_DB) and is_equal_approx(audio._music_boss_player.volume_db, audio.MUSIC_DB), "纯 Boss 态：常规轨 -80.0 dB、Boss 轨 MUSIC_DB（%.2f dB）" % audio._music_boss_player.volume_db)

	# 静音期间冻结 _boss_mix，取消静音后继续 1 -> 0（约 1.2s）
	audio.set_boss_intensity(false)
	await create_timer(0.30).timeout
	var mix_snap: float = audio._boss_mix
	_check(mix_snap > 0.0 and mix_snap < 1.0, "退出高压态后 _boss_mix 开始平滑回落（%.2f）" % mix_snap)
	audio.toggle_mute()
	await create_timer(0.30).timeout
	_check(audio._boss_mix == mix_snap and audio._music_boss_player.stream_paused == true, "静音期间 _boss_mix 冻结且 Boss 轨暂停")
	audio.toggle_mute()
	_check(not audio.muted and audio._music_player.playing and audio._music_boss_player.playing, "取消静音后两轨恢复播放")
	await create_timer(1.5).timeout
	_check(is_equal_approx(audio._boss_mix, 0.0), "退出高压态后 _boss_mix 平滑回落到 0.0（%.3f）" % audio._boss_mix)
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB) and is_equal_approx(audio._music_boss_player.volume_db, audio.SILENCE_DB), "回到纯常规音乐态（%.2f / %.2f dB）" % [audio._music_player.volume_db, audio._music_boss_player.volume_db])

	# 音量 + 交叉淡化 + ducking 三者正交叠加
	audio.set_music_volume(0.5, false)
	audio.boss_intensity = true
	audio._boss_mix = 1.0
	audio._music_duck_db = audio.DUCK_DB
	audio._apply_music_volume()
	_check(is_equal_approx(audio._music_boss_player.volume_db, audio.MUSIC_DB + linear_to_db(0.5) + audio.DUCK_DB) and is_equal_approx(audio._music_player.volume_db, audio.SILENCE_DB), "分轨音量 / Boss 混合 / ducking 三者叠加正确（Boss 轨 %.2f dB）" % audio._music_boss_player.volume_db)
	audio._music_duck_db = 0.0
	audio._music_duck_target_db = 0.0
	audio._music_duck_hold_left = 0.0
	audio._boss_mix = 0.0
	audio.set_boss_intensity(false)
	audio.set_music_volume(1.0, false)
	audio._apply_music_volume()

	# 缺失 Boss 音乐流时安全回退：_boss_mix 恒为 0，常规音乐照常
	var saved_boss_stream: AudioStreamWAV = audio._music_boss_stream
	audio._music_boss_stream = null
	audio.set_boss_intensity(true)
	audio._boss_mix = 0.5
	await create_timer(0.15).timeout
	_check(is_equal_approx(audio._boss_mix, 0.0), "缺失 Boss 音乐流时 _boss_mix 保持 0.0（安全回退）")
	_check(is_equal_approx(audio._music_player.volume_db, audio.MUSIC_DB) and is_equal_approx(audio._music_boss_player.volume_db, audio.SILENCE_DB), "缺失 Boss 流时常规轨正常、Boss 轨 -80.0 dB")
	audio._music_boss_stream = saved_boss_stream
	audio.set_boss_intensity(false)
	audio._boss_mix = 0.0
	audio._apply_music_volume()

	# ── 10f. v20 muted 持久化 ────────────────────────────
	audio.settings_path = TMP_SETTINGS_PATH
	if FileAccess.file_exists(tmp_abs):
		DirAccess.remove_absolute(tmp_abs)
	_reset_duck(audio)
	audio.set_music_volume(1.0, false)
	audio.set_sfx_volume(1.0, false)
	if audio.muted:
		audio.toggle_mute()
	audio.toggle_mute()
	_check(audio.muted and FileAccess.file_exists(tmp_abs), "toggle_mute() 自动持久化设置文件")
	var mute_f := FileAccess.open(TMP_SETTINGS_PATH, FileAccess.READ)
	var mute_data: Variant = JSON.parse_string(mute_f.get_as_text()) if mute_f != null else null
	if mute_f != null:
		mute_f.close()
	_check(typeof(mute_data) == TYPE_DICTIONARY and mute_data.get("muted") == true and mute_data.has("music_volume") and mute_data.has("sfx_volume"), "设置 JSON 同时保存 muted=true 与两轨音量")
	# 内存态打乱后由 load_settings() 恢复静音态
	audio.muted = false
	audio._music_player.stream_paused = false
	audio._music_boss_player.stream_paused = false
	AudioServer.set_bus_mute(master_idx, false)
	var ok_mute: bool = audio.load_settings()
	_check(ok_mute and audio.muted and AudioServer.is_bus_mute(master_idx) and audio._music_player.stream_paused and audio._music_boss_player.stream_paused, "load_settings() 恢复 muted=true（Master bus 静音 + 两轨暂停）")
	audio.toggle_mute()
	_check(not audio.muted and not AudioServer.is_bus_mute(master_idx) and audio._music_player.playing and not audio._music_player.stream_paused and audio._music_boss_player.playing, "取消静音后恢复两轨播放")
	var mute_f2 := FileAccess.open(TMP_SETTINGS_PATH, FileAccess.READ)
	var mute_data2: Variant = JSON.parse_string(mute_f2.get_as_text()) if mute_f2 != null else null
	if mute_f2 != null:
		mute_f2.close()
	_check(typeof(mute_data2) == TYPE_DICTIONARY and mute_data2.get("muted") == false, "取消静音后 JSON muted=false")
	# 旧版设置文件（只有音量，没有 muted 键）：安全回退未静音且保留音量
	var old_f := FileAccess.open(TMP_SETTINGS_PATH, FileAccess.WRITE)
	old_f.store_string('{"music_volume": 0.7, "sfx_volume": 0.8}')
	old_f.close()
	audio.muted = true
	_check(audio.load_settings() and audio.muted == false and absf(audio.music_volume - 0.7) <= 0.001 and absf(audio.sfx_volume - 0.8) <= 0.001, "旧版无 muted 键的文件回退未静音并保留音量")
	# muted 字段类型非法（非 bool）：安全忽略并回退 false
	var bad_mute_f := FileAccess.open(TMP_SETTINGS_PATH, FileAccess.WRITE)
	bad_mute_f.store_string('{"music_volume": 1.0, "sfx_volume": 1.0, "muted": "yes"}')
	bad_mute_f.close()
	audio.muted = true
	_check(audio.load_settings() and audio.muted == false, "muted 非布尔值时安全忽略并回退未静音")
	audio.set_music_volume(1.0, false)
	audio.set_sfx_volume(1.0, false)
	DirAccess.remove_absolute(tmp_abs)

	# ── 10g. v20 Web 首次手势起播 BGM ────────────────────
	_reset_duck(audio)
	audio.set_boss_intensity(false)
	audio._boss_mix = 0.0
	audio._apply_music_volume()
	audio._music_player.stop()
	audio._music_boss_player.stop()
	audio._web_bgm_pending = true
	_check(not audio._music_player.playing and not audio._music_boss_player.playing, "模拟 Web 首屏：等待手势期间两轨 BGM 未起播")
	var motion := InputEventMouseMotion.new()
	audio._input(motion)
	var key_up := InputEventKey.new()
	key_up.pressed = false
	audio._input(key_up)
	var key_echo := InputEventKey.new()
	key_echo.pressed = true
	key_echo.echo = true
	audio._input(key_echo)
	var mouse_up := InputEventMouseButton.new()
	mouse_up.pressed = false
	mouse_up.button_index = MOUSE_BUTTON_LEFT
	audio._input(mouse_up)
	_check(audio._web_bgm_pending and not audio._music_player.playing and not audio._music_boss_player.playing, "鼠标移动 / 松开按键 / 回显键 / 松开鼠标不触发起播")
	# 等待期间 _on_music_finished 兜底不强行播放
	audio._on_music_finished()
	_check(not audio._music_player.playing and audio._web_bgm_pending, "等待手势期间 _on_music_finished 不抢跑起播")
	# 首次按键按下 → 立刻起播两轨
	var key_down := InputEventKey.new()
	key_down.pressed = true
	audio._input(key_down)
	_check(not audio._web_bgm_pending and audio._music_player.playing and audio._music_boss_player.playing, "首次按键按下手势后 Web 立即起播两轨 BGM")
	_check(audio.notify_user_gesture() == false and audio._music_player.playing, "已解除等待后 notify_user_gesture() 返回 false 且不重复起播")
	# 鼠标左键按下同样触发
	audio._music_player.stop()
	audio._music_boss_player.stop()
	audio._web_bgm_pending = true
	var mouse_down := InputEventMouseButton.new()
	mouse_down.pressed = true
	mouse_down.button_index = MOUSE_BUTTON_LEFT
	audio._input(mouse_down)
	_check(not audio._web_bgm_pending and audio._music_player.playing and audio._music_boss_player.playing, "首次鼠标左键按下手势后 Web 立即起播两轨 BGM")
	# 触摸按下与手柄按下同样触发
	audio._music_player.stop()
	audio._music_boss_player.stop()
	audio._web_bgm_pending = true
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	audio._input(touch)
	_check(not audio._web_bgm_pending and audio._music_player.playing and audio._music_boss_player.playing, "首次触摸按下手势后 Web 立即起播两轨 BGM")
	audio._music_player.stop()
	audio._music_boss_player.stop()
	audio._web_bgm_pending = true
	var pad := InputEventJoypadButton.new()
	pad.pressed = true
	audio._input(pad)
	_check(not audio._web_bgm_pending and audio._music_player.playing and audio._music_boss_player.playing, "首次手柄按下手势后 Web 立即起播两轨 BGM")
	# 等待手势期间处于静音：手势只解除等待不起播，取消静音后再起播
	audio._music_player.stop()
	audio._music_boss_player.stop()
	audio._web_bgm_pending = true
	audio.toggle_mute()
	_check(audio.muted and audio._web_bgm_pending, "Web 等待手势期间切静音不清除等待状态")
	_check(audio.notify_user_gesture() == true and not audio._music_player.playing, "静音下首个手势只解除等待不强行出声")
	audio.toggle_mute()
	_check(not audio.muted and audio._music_player.playing and audio._music_boss_player.playing, "取消静音后（手势已到达）立即起播两轨 BGM")
	# 非 Web 平台默认不进入等待态
	_check(audio._web_bgm_pending == false, "非 Web 平台默认无手势等待（_web_bgm_pending == false）")
	_reset_duck(audio)
	if FileAccess.file_exists(tmp_abs):
		DirAccess.remove_absolute(tmp_abs)

	# ── 11. 缺文件健壮性（音乐非阻塞）───────────────────
	_check(audio._load_wav("res://audio/__missing__.wav") == null, "缺失音频文件返回 null 而不报错")

	# 清理：先停止所有播放器让音频服务器释放 playback 引用，再释放节点
	audio._music_player.stop()
	if audio._music_boss_player != null:
		audio._music_boss_player.stop()
	for p in audio._players:
		p.stop()
	await create_timer(0.1).timeout
	audio.free()
	if FileAccess.file_exists(tmp_abs):
		DirAccess.remove_absolute(tmp_abs)
	await process_frame
	await process_frame

	# ── 12. v20 冷启动读取已持久化的静音态（真实 _ready 链路）──
	var cold_f := FileAccess.open(TMP_SETTINGS_PATH, FileAccess.WRITE)
	cold_f.store_string('{"music_volume": 0.8, "sfx_volume": 0.9, "muted": true}')
	cold_f.close()
	var audio2 = AudioScript.new()
	audio2.settings_path = TMP_SETTINGS_PATH
	root.add_child(audio2)
	await process_frame
	_check(audio2.muted == true and AudioServer.is_bus_mute(master_idx), "冷启动读取 muted=true：Master bus 静音")
	_check(not audio2._music_player.playing and not audio2._music_boss_player.playing, "冷启动 muted=true：两轨 BGM 不自动起播")
	_check(absf(audio2.music_volume - 0.8) <= 0.001 and absf(audio2.sfx_volume - 0.9) <= 0.001, "冷启动同时恢复分轨音量（%.2f / %.2f）" % [audio2.music_volume, audio2.sfx_volume])
	audio2.toggle_mute()
	_check(not audio2.muted and not AudioServer.is_bus_mute(master_idx) and audio2._music_player.playing and audio2._music_boss_player.playing, "冷启动后取消静音：两轨恢复播放")
	audio2._music_player.stop()
	audio2._music_boss_player.stop()
	for p in audio2._players:
		p.stop()
	await create_timer(0.1).timeout
	audio2.free()
	if FileAccess.file_exists(tmp_abs):
		DirAccess.remove_absolute(tmp_abs)
	await process_frame

	print("=== test_audio v20 结束：PASS %d, FAIL %d ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
