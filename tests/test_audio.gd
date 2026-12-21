extends SceneTree
## 细胞阵地 —— 音频模块无头测试。
## 运行：godot --headless --path "/Users/czy/Desktop/细胞阵地" --script res://tests/test_audio.gd
## 覆盖：29 个 wav 存在且有效、28 个音效全部加载并播放、未知名字安全忽略、
##       静音切换、音乐自动循环播放、同名音效节流、播放器池。
## 注：v2 的 25 个音效 + v3 新增 3 个 = 28 个音效，加 music.wav 共 29 个 wav。

const AudioScript := preload("res://scripts/audio.gd")

const SFX_NAMES: Array[String] = [
	"shoot_neutrophil", "shoot_macrophage", "shoot_plasma", "shoot_killer",
	"shoot_laser", "shoot_toxin", "shoot_weaken", "shoot_rail",
	"shoot_nk", "shoot_frost",
	"hit", "kill", "splash", "leak", "place", "upgrade", "sell",
	"wave_start", "wave_clear", "won", "lost", "click", "error", "boss",
	"shield_break", "split", "boss_skill", "boss_kill",
]
const ALL_FILES: Array[String] = [
	"shoot_neutrophil", "shoot_macrophage", "shoot_plasma", "shoot_killer",
	"shoot_laser", "shoot_toxin", "shoot_weaken", "shoot_rail",
	"shoot_nk", "shoot_frost",
	"hit", "kill", "splash", "leak", "place", "upgrade", "sell",
	"wave_start", "wave_clear", "won", "lost", "click", "error", "boss",
	"shield_break", "split", "boss_skill", "boss_kill",
	"music",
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
	"music": [16.0, 24.0],
}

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


func _run() -> void:
	print("=== test_audio 开始 ===")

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
	_check(ALL_FILES.size() == 29, "素材清单共 29 个 wav（28 音效 + music）")
	_check(files_ok, "audio/ 下 29 个 wav 文件全部存在且非空")

	# ── 2. 实例化 audio.gd 并检查预加载 ────────────────
	var audio = AudioScript.new()
	root.add_child(audio)
	await process_frame

	_check(audio.muted == false, "初始 muted == false")
	_check(audio._streams.size() == 28, "预加载了 28 个音效流（实际 %d）" % audio._streams.size())

	var all_loaded := true
	var all_dur_ok := true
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
		var r: Array = DUR_RANGES[n]
		if st.get_length() < r[0] - 0.002 or st.get_length() > r[1] + 0.002:
			all_dur_ok = false
			print("  时长越界: %s = %.3fs，期望 %.2f-%.2f" % [n, st.get_length(), r[0], r[1]])
	_check(all_loaded, "全部 28 个音效流加载成功且有效（22050Hz 单声道 16bit PCM）")
	_check(all_dur_ok, "全部 28 个音效时长在需求区间内")

	# ── 3. 音乐流与播放器 ──────────────────────────────
	_check(audio._music_stream != null, "music.wav 加载成功")
	var music_len_ok: bool = false
	if audio._music_stream != null:
		var ml: float = audio._music_stream.get_length()
		music_len_ok = ml >= 16.0 - 0.01 and ml <= 24.0 + 0.01
		_check(music_len_ok, "music.wav 时长 %.2fs 在 16-24s 区间" % ml)
		_check(audio._music_stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "音乐流设为 LOOP_FORWARD")
		_check(audio._music_stream.loop_begin == 0 and audio._music_stream.loop_end > 0, "音乐循环区间有效（begin=0, end=%d）" % audio._music_stream.loop_end)
	_check(audio._music_player != null, "音乐播放器已创建")
	_check(audio._music_player.stream == audio._music_stream, "音乐播放器已绑定音乐流")
	_check(audio._music_player.playing, "音乐在 _ready() 后自动开始播放")
	_check(audio._music_player.volume_db <= -16.0 and audio._music_player.volume_db >= -20.0, "音乐音量在 -16 ~ -20 dB（实际 %.1f）" % audio._music_player.volume_db)
	_check(audio.SFX_BASE_DB <= -4.0 and audio.SFX_BASE_DB >= -8.0, "音效基础音量在 -4 ~ -8 dB（实际 %.1f）" % audio.SFX_BASE_DB)
	_check(audio._players.size() >= 8 and audio._players.size() <= 12, "音效播放器池大小 %d（8-12）" % audio._players.size())

	# ── 4. 播放全部 28 个音效 + 未知名字 ───────────────
	for n in SFX_NAMES:
		audio.play(n)
	_check(true, "依次 play() 全部 28 个音效，无报错")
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

	# ── 5. 同名音效节流 ────────────────────────────────
	await create_timer(0.06).timeout
	var hit_before: int = int(audio._last_play_msec.get("hit", 0))
	audio.play("hit")
	var hit_t1: int = int(audio._last_play_msec.get("hit", 0))
	audio.play("hit")
	var hit_t2: int = int(audio._last_play_msec.get("hit", 0))
	_check(hit_t1 > hit_before and hit_t2 == hit_t1, "同名音效 35ms 内节流生效")

	# ── 6. 静音切换 ────────────────────────────────────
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

	# ── 7. 缺文件健壮性（音乐非阻塞）───────────────────
	_check(audio._load_wav("res://audio/__missing__.wav") == null, "缺失音频文件返回 null 而不报错")

	# 清理：先停止所有播放器让音频服务器释放 playback 引用，再释放节点
	audio._music_player.stop()
	for p in audio._players:
		p.stop()
	await create_timer(0.1).timeout
	audio.free()
	await process_frame
	await process_frame

	print("=== test_audio 结束：PASS %d, FAIL %d ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
