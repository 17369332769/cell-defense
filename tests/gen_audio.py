#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""细胞阵地 —— 音频素材生成脚本（仅使用 Python 标准库，可复现）。

用法：
    python3 tests/gen_audio.py

输出：
    项目根目录 audio/ 下的 39 个 wav：
    37 个音效 + music.wav（常规 40 秒无缝循环背景音乐）+ music_boss.wav（Boss 高压 40 秒循环变体）。
    格式：22050 Hz / 16-bit PCM / 单声道。

v4 响度统一：每个 wav 不再按固定峰值归一化，而是按 TARGET_RMS_DB 表统一 RMS（感知响度近似）：
    - 同类音效（10 个塔射击 / 击杀类 / UI 类）目标完全一致，互相差异为 0 dB；
    - hit / click 这类高频短音效仍略轻（比击杀类低 4~5 dB），但不再小到听不见；
    - Boss 三件套整体最响，audio.gd 的 SFX_VOLUME_TRIM 再给 +2~+3 dB 层次；
    - v5 UI 音效：hover -23 dBFS（明显轻于 click 的 -20），select -15，panel_open/close -16；
    - 若按目标 RMS 放大后峰值超过 PEAK_CEIL，用软拐点限幅器压住峰值，仍保证 RMS 命中目标。
music.wav 保持独立循环，不参与音效目标表。
"""

import array
import math
import os
import random
import sys
import wave

SR = 22050
TAU = 2.0 * math.pi
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "audio")

# 固定随机种子，保证每次生成的噪声完全一致
rng = random.Random(20261218)


# ── 基础工具 ──────────────────────────────────────────────

def new_buf(dur):
    return [0.0] * int(round(dur * SR))


def sweep(f0, f1, dur, curve=1.0):
    """指数插值扫频函数：从 f0 滑到 f1（curve>1 前慢后快，<1 前快后慢）。"""
    def f(t):
        x = t / dur
        if x < 0.0:
            x = 0.0
        elif x > 1.0:
            x = 1.0
        x = x ** curve
        return f0 * (f1 / f0) ** x
    return f


def envelope(t, dur, attack, release, decay):
    """余弦淡入 + 指数衰减 + 余弦淡出。"""
    e = 1.0
    if attack > 0.0 and t < attack:
        e *= 0.5 - 0.5 * math.cos(math.pi * t / attack)
    if decay > 0.0:
        e *= math.exp(-decay * t)
    rem = dur - t
    if release > 0.0 and rem < release:
        if rem < 0.0:
            rem = 0.0
        e *= 0.5 - 0.5 * math.cos(math.pi * rem / release)
    return e


def _osc(phase, kind, duty):
    if kind == "sine":
        return math.sin(phase)
    if kind == "triangle":
        x = ((phase / TAU) + 0.25) % 1.0
        return 4.0 * abs(x - 0.5) - 1.0
    if kind == "square":
        # 零均值脉冲方波：duty=0.5 时即 ±1，避免低通后残留直流偏移
        x = (phase / TAU) % 1.0
        return 2.0 * (1.0 - duty) if x < duty else -2.0 * duty
    if kind == "saw":
        x = (phase / TAU) % 1.0
        return 2.0 * x - 1.0
    return 0.0


def add_tone(buf, t0, dur, freq, kind="sine", amp=0.5, attack=0.004,
             release=0.015, decay=0.0, duty=0.5, vib_rate=0.0, vib_depth=0.0,
             am_rate=0.0, am_depth=0.0, lp=0.0, phase=0.0, circular=False):
    """往 buf 里叠加一个振荡器音符。freq 可以是数值或 f(t) 函数。"""
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    ph = phase
    filtered = 0.0
    is_fn = callable(freq)
    for i in range(count):
        t = i * inv
        f = freq(t) if is_fn else freq
        if vib_depth:
            f *= 1.0 + vib_depth * math.sin(TAU * vib_rate * t)
        ph += TAU * f * inv
        s = _osc(ph, kind, duty)
        e = envelope(t, dur, attack, release, decay)
        if am_depth:
            e *= 1.0 - am_depth * (0.5 - 0.5 * math.cos(TAU * am_rate * t))
        if lp:
            c = lp(t) if callable(lp) else lp
            filtered += c * (s - filtered)
            s = filtered
        idx = n0 + i
        if circular:
            buf[idx % n] += amp * s * e
        elif 0 <= idx < n:
            buf[idx] += amp * s * e


def add_noise(buf, t0, dur, amp=0.3, attack=0.002, release=0.01, decay=0.0,
              lp=0.3, am_rate=0.0, am_depth=0.0, circular=False):
    """叠加经过一阶低通的白噪声；lp 可以是常数或 coef(t) 函数。"""
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    filtered = 0.0
    for i in range(count):
        t = i * inv
        s = rng.uniform(-1.0, 1.0)
        c = lp(t) if callable(lp) else lp
        filtered += c * (s - filtered)
        e = envelope(t, dur, attack, release, decay)
        if am_depth:
            e *= 1.0 - am_depth * (0.5 - 0.5 * math.cos(TAU * am_rate * t))
        idx = n0 + i
        if circular:
            buf[idx % n] += amp * filtered * e
        elif 0 <= idx < n:
            buf[idx] += amp * filtered * e


def write_wav(name, buf):
    path = os.path.join(OUT_DIR, name + ".wav")
    pcm = array.array(
        "h",
        (max(-32767, min(32767, int(round(v * 32767.0)))) for v in buf),
    )
    if sys.byteorder == "big":
        pcm.byteswap()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# ── v4 响度目标（RMS dBFS，20*log10(rms)）──────────────────
# tests/test_audio.gd 里有同一份目标表，用来断言实际 wav 命中目标、同类差异 <= 1 dB。
# 说明：RMS 是感知响度的简化近似；同类音效目标完全一致（组内差异 0 dB）。
#   击杀/命中类（kill=-15, hit=-19）刻意相差 4 dB，听感上一个轻一个重；
#   click 比 UI 类低 5 dB（-20 vs -15），但仍比 v3 的 -24.7 dB 提升约 4.7 dB。
TARGET_RMS_DB = {
    # 塔射击（10 个，全部 -16.0）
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
    # 受击 / 点击：高频短音，比击杀类轻但清晰可闻
    "hit": -19.0,
    "click": -20.0,
    # v5 UI 交互：悬停很轻（明显低于 click），panel 开合同档
    "hover": -23.0,
    "select": -15.0,
    "panel_open": -16.0,
    "panel_close": -16.0,
    # 击杀 / 战斗反馈类（统一 -15.0）
    "kill": -15.0,
    "splash": -15.0,
    "split": -15.0,
    "shield_break": -15.0,
    # UI / 经济类（统一 -15.0）
    "place": -15.0,
    "upgrade": -15.0,
    "sell": -15.0,
    "error": -15.0,
    # 波次 / 全局提示 / 输赢（统一 -14.0）
    "wave_start": -14.0,
    "wave_clear": -14.0,
    "leak": -14.0,
    "won": -14.0,
    "lost": -14.0,
    "mutation": -14.0,
    # Boss 三件套（统一 -12.5，audio.gd 再各自 +2/+3/+2 dB）
    "boss": -12.5,
    "boss_skill": -12.5,
    "boss_kill": -12.5,
    # v6 战斗反馈：连击里程碑提示音 / 杀伤T 处决重击（audio.gd 再给 execute +1.5 dB）
    "combo": -14.0,
    "execute": -13.0,
    # v8 主动技能：低温细胞因子脉冲 / 免疫过载爆发（audio.gd 分别 +1.5 / +2.5 dB → -4.5 / -3.5 dB）
    "skill_cryo": -13.5,
    "skill_overdrive": -13.0,
    # 背景音乐单独定目标，保持与 v3 相同听感
    "music": -17.3,
    # v7 Boss 高压变体：与 music 同响度（交叉淡化时无电平跳变）
    "music_boss": -17.3,
}

PEAK_CEIL = 0.95     # 软限幅后的绝对峰值上限（避免 int16 削波）
SOFT_KNEE = 0.72     # 低于该幅值完全线性，不做任何染色


def _soft_limit(v, knee=SOFT_KNEE, ceiling=PEAK_CEIL):
    """软拐点限幅：|v| <= knee 原样通过；超过后平滑逼近 ceiling。"""
    a = abs(v)
    if a <= knee:
        return v
    y = knee + (ceiling - knee) * math.tanh((a - knee) / (ceiling - knee))
    return y if v >= 0.0 else -y


def _normalize_rms(buf, target_db):
    """缩放到目标 RMS（dBFS），峰值超限时用软限幅压住，迭代收敛使 RMS 精确命中。"""
    n = len(buf)
    if n == 0:
        return buf
    target = 10.0 ** (target_db / 20.0)
    rms = math.sqrt(sum(v * v for v in buf) / n)
    if rms < 1e-12:
        return buf
    gain = target / rms
    out = buf
    for _ in range(32):
        out = [_soft_limit(v * gain) for v in buf]
        r = math.sqrt(sum(v * v for v in out) / n)
        if r < 1e-12 or abs(r - target) <= target * 1e-4:
            break
        gain *= target / r
    return out


def finish(name, buf, fade_in=0.002, fade_out=0.008):
    """首尾淡入淡出 + 按 TARGET_RMS_DB 统一响度（软限幅保峰值）+ 写出 wav + 打印统计。"""
    n = len(buf)
    if fade_in > 0.0:
        k = min(n, int(round(fade_in * SR)))
        for i in range(k):
            buf[i] *= 0.5 - 0.5 * math.cos(math.pi * i / k)
    if fade_out > 0.0:
        k = min(n, int(round(fade_out * SR)))
        for i in range(k):
            buf[n - 1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / k)
    target_db = TARGET_RMS_DB[name]
    buf = _normalize_rms(buf, target_db)
    write_wav(name, buf)
    mx = max((abs(v) for v in buf), default=0.0)
    rms = math.sqrt(sum(v * v for v in buf) / n) if n else 0.0
    rms_db = 20.0 * math.log10(rms) if rms > 1e-12 else -120.0
    print("  %-20s %6.3fs  peak=%.3f  rms=%.3f (%6.1f dB, target %5.1f)  %6.1f KB" % (
        name + ".wav", n / SR, mx, rms, rms_db, target_db,
        os.path.getsize(os.path.join(OUT_DIR, name + ".wav")) / 1024.0))


# ── 音效 ──────────────────────────────────────────────────

def make_shoot_neutrophil():
    # 轻快短促的“biu”：上滑方波 + 正弦，高频低通柔化
    buf = new_buf(0.085)
    sw = sweep(640.0, 1320.0, 0.085, 0.85)
    add_tone(buf, 0.0, 0.085, sw, "square", amp=0.34, attack=0.002, release=0.014, decay=16.0, duty=0.5, lp=0.32)
    add_tone(buf, 0.0, 0.085, sw, "sine", amp=0.38, attack=0.002, release=0.014, decay=16.0)
    finish("shoot_neutrophil", buf)


def make_shoot_macrophage():
    # 低沉的“噗/咕嘟”下扫 + 低通噪声质感
    dur = 0.20
    buf = new_buf(dur)
    add_tone(buf, 0.0, dur, sweep(230.0, 62.0, dur, 0.8), "sine", amp=0.62, attack=0.004, release=0.035, decay=9.0)
    add_tone(buf, 0.0, dur, sweep(150.0, 48.0, dur, 0.8), "triangle", amp=0.30, attack=0.004, release=0.035, decay=11.0, lp=0.25)
    add_noise(buf, 0.0, 0.11, amp=0.55, attack=0.003, release=0.03, decay=20.0, lp=0.12)
    add_tone(buf, 0.03, 0.10, sweep(90.0, 150.0, 0.10), "sine", amp=0.16, attack=0.012, release=0.045, decay=12.0)
    finish("shoot_macrophage", buf)


def make_shoot_plasma():
    # 电弧“滋啦”：快速下行琶音 + 高频颤音噪声
    dur = 0.155
    buf = new_buf(dur)
    notes = [1975.5, 1760.0, 1568.0, 1318.5, 1174.7, 987.8, 880.0]
    step = 0.019
    for k, f in enumerate(notes):
        t0 = k * step
        d = step + 0.012
        add_tone(buf, t0, d, f, "square", amp=0.15, attack=0.001, release=0.008, decay=13.0, duty=0.25, lp=0.35)
        add_tone(buf, t0, d, f, "sine", amp=0.18, attack=0.001, release=0.008, decay=13.0, vib_rate=70.0, vib_depth=0.025)
    add_noise(buf, 0.0, dur, amp=0.42, attack=0.003, release=0.02, decay=6.0, lp=0.55, am_rate=95.0, am_depth=0.85)
    finish("shoot_plasma", buf)


def make_shoot_killer():
    # 干脆有力的“啪/啾”：高频亮头 + 下扫锯波/正弦 + 低频冲击
    dur = 0.26
    buf = new_buf(dur)
    add_noise(buf, 0.0, 0.02, amp=0.9, attack=0.0005, release=0.012, decay=60.0, lp=0.75)
    add_tone(buf, 0.0, 0.03, 2600.0, "sine", amp=0.35, attack=0.0008, release=0.02, decay=70.0)
    sw = sweep(1650.0, 240.0, dur - 0.005, 0.7)
    add_tone(buf, 0.005, dur - 0.005, sw, "saw", amp=0.30, attack=0.003, release=0.035, decay=11.0, lp=0.22)
    add_tone(buf, 0.005, dur - 0.005, sw, "sine", amp=0.44, attack=0.003, release=0.035, decay=10.0)
    add_tone(buf, 0.0, 0.10, sweep(170.0, 70.0, 0.10), "sine", amp=0.35, attack=0.002, release=0.04, decay=18.0)
    finish("shoot_killer", buf)


def make_hit():
    # 很轻的“嗒”：短促高频下点，音量偏小
    buf = new_buf(0.042)
    add_tone(buf, 0.0, 0.036, sweep(1450.0, 900.0, 0.036), "sine", amp=0.55, attack=0.001, release=0.012, decay=85.0)
    add_noise(buf, 0.0, 0.018, amp=0.5, attack=0.0005, release=0.008, decay=120.0, lp=0.6)
    finish("hit", buf, fade_in=0.001, fade_out=0.005)


def make_kill():
    # 轻快“啵”：气泡上升破裂 + 小下滑
    dur = 0.15
    buf = new_buf(dur)
    add_tone(buf, 0.0, 0.055, sweep(430.0, 1080.0, 0.055, 0.7), "sine", amp=0.62, attack=0.002, release=0.015, decay=14.0)
    add_noise(buf, 0.0, 0.02, amp=0.5, attack=0.0008, release=0.012, decay=70.0, lp=0.5)
    add_tone(buf, 0.05, 0.10, sweep(980.0, 520.0, 0.10), "triangle", amp=0.42, attack=0.004, release=0.035, decay=13.0, lp=0.4)
    add_tone(buf, 0.05, 0.10, sweep(980.0, 520.0, 0.10), "sine", amp=0.30, attack=0.004, release=0.035, decay=13.0)
    finish("kill", buf)


def make_splash():
    # 柔和的“呼”：扫频低通噪声 + 低频冲击
    dur = 0.22
    buf = new_buf(dur)
    add_noise(buf, 0.0, dur, amp=1.0, attack=0.025, release=0.07, decay=7.0,
              lp=lambda t: 0.05 + 0.45 * math.exp(-((t - 0.045) / 0.07) ** 2))
    add_tone(buf, 0.0, 0.19, sweep(95.0, 42.0, 0.19, 0.8), "sine", amp=0.75, attack=0.006, release=0.06, decay=10.0)
    add_tone(buf, 0.0, 0.09, sweep(150.0, 85.0, 0.09), "sine", amp=0.22, attack=0.004, release=0.04, decay=16.0)
    finish("splash", buf)


def make_leak():
    # 低沉警示“咚—嗡”，带小二度/三全音的不协和感
    dur = 0.31
    buf = new_buf(dur)
    add_tone(buf, 0.0, 0.16, sweep(105.0, 82.0, 0.16, 0.6), "sine", amp=0.72, attack=0.004, release=0.05, decay=9.0)
    add_tone(buf, 0.0, 0.16, 97.0, "triangle", amp=0.28, attack=0.004, release=0.05, decay=8.0, lp=0.25)
    add_tone(buf, 0.11, 0.20, 146.83, "triangle", amp=0.40, attack=0.025, release=0.07, decay=3.5, lp=0.3, vib_rate=6.0, vib_depth=0.008)
    add_tone(buf, 0.11, 0.20, 155.56, "sine", amp=0.36, attack=0.03, release=0.07, decay=3.5)
    add_tone(buf, 0.11, 0.20, 207.65, "sine", amp=0.22, attack=0.035, release=0.07, decay=4.0)
    finish("leak", buf)


def make_place():
    # 清脆“叮” + 轻微上滑
    dur = 0.15
    buf = new_buf(dur)
    add_tone(buf, 0.0, dur, 1046.5, "sine", amp=0.62, attack=0.002, release=0.05, decay=26.0)
    add_tone(buf, 0.0, dur, 1568.0, "sine", amp=0.20, attack=0.002, release=0.04, decay=34.0)
    add_tone(buf, 0.0, dur, 2093.0, "sine", amp=0.16, attack=0.002, release=0.04, decay=40.0)
    add_tone(buf, 0.0, 0.07, sweep(880.0, 1400.0, 0.07), "sine", amp=0.22, attack=0.003, release=0.02, decay=18.0)
    finish("place", buf)


def make_upgrade():
    # 明亮上行三连音 C5-E5-G5 + 高八度收尾
    dur = 0.36
    buf = new_buf(dur)
    for t0, f in [(0.0, 523.25), (0.075, 659.25), (0.15, 783.99)]:
        d = dur - t0
        add_tone(buf, t0, d, f, "sine", amp=0.42, attack=0.004, release=0.06, decay=8.0)
        add_tone(buf, t0, d, f * 2.0, "sine", amp=0.14, attack=0.004, release=0.06, decay=11.0)
        add_tone(buf, t0, d, f, "triangle", amp=0.18, attack=0.004, release=0.06, decay=8.0, lp=0.4)
    add_tone(buf, 0.22, 0.14, 1046.5, "sine", amp=0.36, attack=0.004, release=0.07, decay=10.0)
    add_tone(buf, 0.22, 0.14, 1568.0, "sine", amp=0.14, attack=0.004, release=0.07, decay=13.0)
    finish("upgrade", buf)


def make_sell():
    # 金币感：高频下行“叮铃”两音，金属泛音
    dur = 0.19
    buf = new_buf(dur)
    for t0, f, a, dec in [(0.0, 1760.0, 0.52, 30.0), (0.075, 1396.9, 0.58, 20.0)]:
        d = dur - t0
        add_tone(buf, t0, d, f, "sine", amp=a, attack=0.0015, release=0.035, decay=dec)
        add_tone(buf, t0, d, f * 2.76, "sine", amp=a * 0.22, attack=0.0015, release=0.03, decay=dec * 1.5)
        add_tone(buf, t0, d, f * 1.5, "sine", amp=a * 0.16, attack=0.0015, release=0.03, decay=dec * 1.3)
    finish("sell", buf)


def make_wave_start():
    # 低音号角/上扬扫频“呼—”，有压迫感
    dur = 0.42
    buf = new_buf(dur)
    sw = sweep(87.0, 174.6, dur, 0.85)
    add_tone(buf, 0.0, dur, sw, "saw", amp=0.42, attack=0.07, release=0.08, decay=1.2, lp=0.10, vib_rate=5.0, vib_depth=0.006)
    add_tone(buf, 0.0, dur, sweep(130.8, 261.6, dur, 0.85), "saw", amp=0.22, attack=0.08, release=0.08, decay=1.5, lp=0.10)
    add_tone(buf, 0.0, dur, sw, "sine", amp=0.42, attack=0.06, release=0.08, decay=1.0)
    add_noise(buf, 0.0, dur, amp=0.45, attack=0.12, release=0.1, decay=1.5, lp=lambda t: 0.03 + 0.10 * (t / dur))
    finish("wave_start", buf)


def make_wave_clear():
    # 愉悦的上行双音钟声 C5 -> G5
    dur = 0.42
    buf = new_buf(dur)
    for t0, f, a in [(0.0, 523.25, 0.52), (0.13, 783.99, 0.62)]:
        d = dur - t0
        add_tone(buf, t0, d, f, "sine", amp=a, attack=0.003, release=0.09, decay=6.5)
        add_tone(buf, t0, d, f * 2.0, "sine", amp=a * 0.28, attack=0.003, release=0.08, decay=9.0)
        add_tone(buf, t0, d, f * 3.0, "sine", amp=a * 0.10, attack=0.003, release=0.07, decay=12.0)
    add_tone(buf, 0.13, dur - 0.13, 1046.5, "sine", amp=0.20, attack=0.006, release=0.09, decay=7.0)
    finish("wave_clear", buf)


def make_won():
    # 明亮大调上行琶音 C-E-G-C + 和弦尾音衰减
    dur = 1.3
    buf = new_buf(dur)
    for t0, f in [(0.0, 523.25), (0.11, 659.25), (0.22, 783.99), (0.33, 1046.5)]:
        d = dur - t0
        add_tone(buf, t0, d, f, "sine", amp=0.40, attack=0.004, release=0.3, decay=2.4)
        add_tone(buf, t0, d, f * 2.0, "sine", amp=0.13, attack=0.004, release=0.25, decay=3.2)
        add_tone(buf, t0, d, f, "triangle", amp=0.16, attack=0.004, release=0.3, decay=2.4, lp=0.4)
    for f, a in [(523.25, 0.22), (659.25, 0.20), (783.99, 0.20), (1046.5, 0.26), (1318.5, 0.10)]:
        add_tone(buf, 0.44, dur - 0.44, f, "sine", amp=a, attack=0.02, release=0.32, decay=1.7)
        add_tone(buf, 0.44, dur - 0.44, f * 2.0, "sine", amp=a * 0.22, attack=0.02, release=0.25, decay=2.6)
    for t0, f in [(0.55, 1568.0), (0.68, 2093.0)]:
        add_tone(buf, t0, 0.3, f, "sine", amp=0.10, attack=0.005, release=0.15, decay=9.0)
    finish("won", buf)


def make_lost():
    # 低沉小调下行长音：E4 -> C4 -> A3 -> E3，叠低音持续
    dur = 1.3
    buf = new_buf(dur)
    for t0, f, d in [(0.0, 329.63, 0.34), (0.27, 261.63, 0.34), (0.54, 220.0, 0.36), (0.80, 164.81, 0.50)]:
        add_tone(buf, t0, d, f, "triangle", amp=0.40, attack=0.025, release=0.09, decay=1.3, lp=0.28)
        add_tone(buf, t0, d, f, "sine", amp=0.36, attack=0.025, release=0.09, decay=1.2)
        add_tone(buf, t0, d, f * 0.5, "sine", amp=0.28, attack=0.03, release=0.1, decay=1.4)
        add_tone(buf, t0, d, f * 1.003, "sine", amp=0.14, attack=0.03, release=0.1, decay=1.5)
    add_tone(buf, 0.0, dur, sweep(110.0, 82.41, dur, 1.0), "sine", amp=0.32, attack=0.08, release=0.35, decay=0.8)
    add_tone(buf, 0.80, 0.50, 82.41, "sine", amp=0.30, attack=0.04, release=0.28, decay=1.2)
    finish("lost", buf)


def make_click():
    # 很小的清脆“嗒”
    buf = new_buf(0.04)
    add_tone(buf, 0.0, 0.035, sweep(1900.0, 1300.0, 0.035), "sine", amp=0.6, attack=0.0008, release=0.012, decay=110.0)
    add_noise(buf, 0.0, 0.012, amp=0.45, attack=0.0004, release=0.007, decay=150.0, lp=0.7)
    finish("click", buf, fade_in=0.0008, fade_out=0.005)


def make_error():
    # 短促低沉“嘟嘟”两下
    dur = 0.13
    buf = new_buf(dur)
    for t0 in (0.0, 0.07):
        d = 0.055
        add_tone(buf, t0, d, 164.81, "square", amp=0.36, attack=0.004, release=0.015, decay=8.0, duty=0.5, lp=0.16)
        add_tone(buf, t0, d, 164.81, "triangle", amp=0.42, attack=0.004, release=0.015, decay=8.0, lp=0.3)
        add_tone(buf, t0, d, 123.47, "sine", amp=0.25, attack=0.004, release=0.015, decay=9.0)
    finish("error", buf)


def make_boss():
    # 深沉不祥的低频蜂鸣/铜管感渐强：低通锯波 + 拍频 + 次低音
    dur = 0.82
    buf = new_buf(dur)
    add_tone(buf, 0.0, dur, 55.0, "saw", amp=0.36, attack=0.38, release=0.14, lp=0.055, vib_rate=4.0, vib_depth=0.008)
    add_tone(buf, 0.0, dur, 55.6, "saw", amp=0.30, attack=0.40, release=0.14, lp=0.055)
    add_tone(buf, 0.0, dur, 82.41, "saw", amp=0.20, attack=0.42, release=0.14, lp=0.06)
    add_tone(buf, 0.0, dur, 77.78, "saw", amp=0.16, attack=0.44, release=0.14, lp=0.06)
    add_tone(buf, 0.0, dur, 27.5, "sine", amp=0.45, attack=0.30, release=0.16)
    add_tone(buf, 0.0, dur, 110.0, "saw", amp=0.14, attack=0.48, release=0.14, lp=0.07, vib_rate=5.5, vib_depth=0.01)
    finish("boss", buf)


# ── v2 新增音效（升级分支 / 特殊敌人 / Boss 技能）──────────

def make_shoot_laser():
    # 明亮清脆的高频“滋——/zin”：快速上滑后稳住 + 金属泛音 + 高频微颤
    dur = 0.14
    buf = new_buf(dur)

    def f(t):
        return 1400.0 * (2700.0 / 1400.0) ** min(1.0, t / 0.032)

    add_tone(buf, 0.0, dur, f, "sine", amp=0.50, attack=0.0015, release=0.025, decay=15.0)
    add_tone(buf, 0.0, dur, lambda t: f(t) * 2.0, "sine", amp=0.18, attack=0.0015, release=0.02, decay=20.0)
    add_tone(buf, 0.0, dur, lambda t: f(t) * 2.76, "sine", amp=0.14, attack=0.002, release=0.02, decay=24.0)
    add_tone(buf, 0.0, dur, lambda t: f(t) * 0.5, "saw", amp=0.16, attack=0.002, release=0.025, decay=13.0, lp=0.45, vib_rate=95.0, vib_depth=0.012)
    add_noise(buf, 0.0, dur, amp=0.28, attack=0.003, release=0.03, decay=12.0, lp=0.8, am_rate=120.0, am_depth=0.6)
    finish("shoot_laser", buf)


def make_shoot_toxin():
    # 气体喷涌“噗嘶”+ 低气球泡音，闷一点
    dur = 0.24
    buf = new_buf(dur)
    add_noise(buf, 0.0, dur, amp=1.0, attack=0.012, release=0.06, decay=9.0,
              lp=lambda t: 0.06 + 0.32 * math.exp(-t / 0.035))
    add_tone(buf, 0.015, 0.075, sweep(72.0, 135.0, 0.075, 0.7), "sine", amp=0.46, attack=0.006, release=0.025, decay=14.0)
    add_tone(buf, 0.085, 0.085, sweep(88.0, 160.0, 0.085, 0.7), "sine", amp=0.40, attack=0.008, release=0.03, decay=13.0)
    add_tone(buf, 0.0, 0.12, sweep(112.0, 56.0, 0.12, 0.8), "sine", amp=0.42, attack=0.006, release=0.05, decay=12.0)
    finish("shoot_toxin", buf)


def make_shoot_weaken():
    # 走调/下坠的“呜哇”电音：三路不同颤音的锯波/三角/正弦一起下行
    dur = 0.18
    buf = new_buf(dur)
    sw = sweep(760.0, 300.0, dur, 0.9)
    add_tone(buf, 0.0, dur, sw, "saw", amp=0.32, attack=0.006, release=0.03, decay=4.0, lp=0.22, vib_rate=27.0, vib_depth=0.055)
    add_tone(buf, 0.0, dur, lambda t: sw(t) * 1.06, "triangle", amp=0.36, attack=0.006, release=0.03, decay=4.0, lp=0.35, vib_rate=23.0, vib_depth=0.045)
    add_tone(buf, 0.0, dur, lambda t: sw(t) * 0.5, "sine", amp=0.34, attack=0.008, release=0.035, decay=5.0, vib_rate=18.0, vib_depth=0.04)
    finish("shoot_weaken", buf)


def make_shoot_rail():
    # 充能重击“咔—轰”：上膛点击 + 低频冲击 + 高频划破感
    dur = 0.32
    buf = new_buf(dur)
    # “咔”：0-0.04s 充能点击
    add_noise(buf, 0.0, 0.03, amp=0.7, attack=0.001, release=0.015, decay=60.0, lp=0.55)
    add_tone(buf, 0.0, 0.045, sweep(900.0, 2300.0, 0.04, 0.7), "square", amp=0.18, attack=0.001, release=0.012, decay=30.0, duty=0.5, lp=0.35)
    add_tone(buf, 0.0, 0.045, sweep(900.0, 2300.0, 0.04, 0.7), "sine", amp=0.22, attack=0.001, release=0.012, decay=30.0)
    # “轰”：0.04s 起爆
    t_hit = 0.04
    rem = dur - t_hit
    add_tone(buf, t_hit, rem, sweep(125.0, 38.0, rem, 0.75), "sine", amp=0.85, attack=0.003, release=0.11, decay=7.0)
    add_tone(buf, t_hit, rem, sweep(160.0, 52.0, rem, 0.75), "saw", amp=0.34, attack=0.003, release=0.1, decay=8.0, lp=0.12)
    add_noise(buf, t_hit, 0.14, amp=0.95, attack=0.004, release=0.09, decay=12.0, lp=0.10)
    # 高频划破
    add_noise(buf, t_hit, 0.12, amp=0.7, attack=0.0008, release=0.05, decay=22.0,
              lp=lambda t: 0.2 + 0.6 * math.exp(-t / 0.03))
    add_tone(buf, t_hit, 0.16, sweep(3400.0, 850.0, 0.16, 0.7), "sine", amp=0.24, attack=0.0015, release=0.05, decay=18.0)
    add_tone(buf, t_hit, 0.10, 48.0, "sine", amp=0.44, attack=0.006, release=0.05, decay=10.0)
    finish("shoot_rail", buf, fade_out=0.015)


def make_shield_break():
    # 玻璃/水晶碎裂 + 细碎高频下坠“叮铃铃”
    dur = 0.25
    buf = new_buf(dur)
    add_noise(buf, 0.0, 0.05, amp=0.95, attack=0.0006, release=0.025, decay=45.0, lp=0.9)
    add_noise(buf, 0.0, 0.16, amp=0.45, attack=0.002, release=0.06, decay=16.0, lp=0.7)
    # 水晶碎片：非谐高频短音，错落分布
    for t0, f, a, dec in [(0.005, 3120.0, 0.22, 42.0), (0.018, 3890.0, 0.18, 50.0), (0.032, 2710.0, 0.17, 38.0),
                          (0.050, 4460.0, 0.14, 55.0), (0.075, 3380.0, 0.12, 48.0), (0.100, 5040.0, 0.10, 60.0)]:
        add_tone(buf, t0, 0.09, f, "sine", amp=a, attack=0.001, release=0.02, decay=dec)
    # 下坠“叮铃铃”
    for t0, f in [(0.055, 2093.0), (0.105, 1760.0), (0.155, 1396.9), (0.200, 1046.5)]:
        add_tone(buf, t0, dur - t0, f, "sine", amp=0.26, attack=0.002, release=0.035, decay=24.0)
        add_tone(buf, t0, dur - t0, f * 2.0, "sine", amp=0.08, attack=0.002, release=0.03, decay=30.0)
    finish("shield_break", buf)


def make_split():
    # 气泡“啵—啵”两声连分：两段上扬短音，第二声更高
    dur = 0.18
    buf = new_buf(dur)
    add_tone(buf, 0.0, 0.062, sweep(380.0, 820.0, 0.062, 0.7), "sine", amp=0.60, attack=0.002, release=0.018, decay=12.0)
    add_noise(buf, 0.0, 0.016, amp=0.35, attack=0.0008, release=0.01, decay=80.0, lp=0.5)
    add_tone(buf, 0.075, 0.095, sweep(500.0, 1060.0, 0.095, 0.7), "sine", amp=0.64, attack=0.002, release=0.028, decay=11.0)
    add_tone(buf, 0.075, 0.095, sweep(500.0, 1060.0, 0.095, 0.7), "triangle", amp=0.20, attack=0.002, release=0.028, decay=12.0, lp=0.45)
    add_noise(buf, 0.075, 0.016, amp=0.35, attack=0.0008, release=0.01, decay=80.0, lp=0.5)
    finish("split", buf)


def make_boss_skill():
    # Boss 技能：低沉不祥的上涌号角 + 轻微震颤渐强（与 v1 boss.wav 的持续低频蜂鸣区分）
    dur = 0.50
    buf = new_buf(dur)
    add_tone(buf, 0.0, dur, sweep(65.4, 98.0, dur, 1.0), "saw", amp=0.40, attack=0.26, release=0.09, lp=0.06, vib_rate=7.0, vib_depth=0.012, am_rate=8.5, am_depth=0.30)
    add_tone(buf, 0.0, dur, sweep(98.0, 146.8, dur, 1.0), "saw", amp=0.22, attack=0.28, release=0.09, lp=0.07, am_rate=8.5, am_depth=0.28)
    add_tone(buf, 0.0, dur, sweep(92.5, 138.6, dur, 1.0), "saw", amp=0.15, attack=0.30, release=0.09, lp=0.07)
    add_tone(buf, 0.0, dur, sweep(32.7, 49.0, dur, 1.0), "sine", amp=0.50, attack=0.22, release=0.12)
    add_noise(buf, 0.0, dur, amp=0.65, attack=0.22, release=0.10, decay=1.0, lp=0.045, am_rate=8.5, am_depth=0.38)
    finish("boss_skill", buf)


# ── v3 新增音效（NK 细胞分支 / Boss 击杀演出）──────────────

def make_shoot_nk():
    # 短促有力的扇形喷吐“呼/噗”：带通感噪声快速扫频 + 暖噪噼啪 + 短低音冲击
    dur = 0.19
    buf = new_buf(dur)
    # 主体喷气：低通先亮后闷（0.08→0.53→快速收暗），并叠一层带通感中频
    add_noise(buf, 0.0, 0.17, amp=1.0, attack=0.006, release=0.07, decay=10.0,
              lp=lambda t: 0.08 + 0.45 * math.exp(-((t - 0.018) / 0.038) ** 2))
    add_noise(buf, 0.0, 0.14, amp=0.45, attack=0.004, release=0.05, decay=14.0, lp=0.16)
    # 烈焰暖噪/噼啪：中频噪声快速调幅
    add_noise(buf, 0.0, 0.13, amp=0.34, attack=0.004, release=0.05, decay=15.0, lp=0.34, am_rate=64.0, am_depth=0.82)
    # 短低音冲击
    add_tone(buf, 0.0, 0.16, sweep(155.0, 56.0, 0.16, 0.8), "sine", amp=0.62, attack=0.004, release=0.06, decay=11.0)
    add_tone(buf, 0.0, 0.12, sweep(92.0, 44.0, 0.12, 0.8), "triangle", amp=0.26, attack=0.005, release=0.05, decay=13.0, lp=0.3)
    finish("shoot_nk", buf)


def make_shoot_frost():
    # 冰冷寒气“咝—”：高频气声噪声 + 下行冰晶小音 + 轻微低频
    dur = 0.20
    buf = new_buf(dur)
    # 高频气声
    add_noise(buf, 0.0, 0.19, amp=0.62, attack=0.012, release=0.075, decay=10.0, lp=0.85)
    add_noise(buf, 0.0, 0.15, amp=0.28, attack=0.02, release=0.06, decay=12.0, lp=0.55, am_rate=38.0, am_depth=0.35)
    # 几个下行的高频玻璃/冰晶小音
    for t0, f, a in [(0.010, 4200.0, 0.28), (0.045, 3520.0, 0.26), (0.080, 2960.0, 0.24),
                     (0.115, 2349.0, 0.22), (0.148, 1760.0, 0.20)]:
        add_tone(buf, t0, 0.06, f, "sine", amp=a, attack=0.0015, release=0.02, decay=40.0)
        add_tone(buf, t0, 0.05, f * 2.2, "sine", amp=a * 0.28, attack=0.0015, release=0.015, decay=55.0)
    # 轻微低频冷气下压
    add_tone(buf, 0.0, 0.17, sweep(320.0, 175.0, 0.17, 0.8), "sine", amp=0.24, attack=0.012, release=0.06, decay=10.0)
    finish("shoot_frost", buf)


def make_boss_kill():
    # 全场最有分量的 Boss 爆炸：明亮“咔”头 + 宽频爆裂 + 60-90Hz 轰鸣 + 0.4s 余响尾音
    dur = 0.78
    buf = new_buf(dur)
    # 明亮高频“咔”头
    add_noise(buf, 0.0, 0.03, amp=1.0, attack=0.0005, release=0.02, decay=50.0, lp=0.9)
    add_tone(buf, 0.0, 0.05, sweep(3400.0, 1700.0, 0.05, 0.7), "sine", amp=0.26, attack=0.001, release=0.025, decay=40.0)
    add_tone(buf, 0.0, 0.09, sweep(2100.0, 380.0, 0.09, 0.7), "saw", amp=0.16, attack=0.001, release=0.04, decay=20.0, lp=0.4)
    # 宽频噪声爆裂冲击
    t_boom = 0.012
    add_noise(buf, t_boom, 0.30, amp=1.1, attack=0.002, release=0.15, decay=8.0, lp=0.5)
    add_noise(buf, t_boom, 0.12, amp=0.72, attack=0.001, release=0.06, decay=20.0, lp=0.85)
    add_noise(buf, t_boom, 0.36, amp=1.0, attack=0.004, release=0.18, decay=6.0, lp=0.07)
    # 60-90Hz 低沉轰鸣
    add_tone(buf, t_boom, 0.62, sweep(94.0, 58.0, 0.62, 0.8), "sine", amp=0.90, attack=0.005, release=0.26, decay=3.6)
    add_tone(buf, t_boom, 0.58, sweep(86.0, 46.0, 0.58, 0.8), "saw", amp=0.34, attack=0.006, release=0.24, decay=4.8, lp=0.09)
    add_tone(buf, t_boom, 0.66, sweep(72.0, 41.0, 0.66, 1.0), "sine", amp=0.55, attack=0.008, release=0.28, decay=3.0)
    # 0.4s 余响尾音：闷噪声 + 下沉低音共振
    add_noise(buf, 0.06, dur - 0.06, amp=0.55, attack=0.03, release=0.32, decay=4.6, lp=0.06)
    add_tone(buf, 0.08, dur - 0.08, sweep(112.0, 54.0, dur - 0.08, 0.9), "sine", amp=0.28, attack=0.03, release=0.32, decay=4.2)
    add_noise(buf, 0.10, 0.50, amp=0.22, attack=0.05, release=0.28, decay=5.5, lp=0.82, am_rate=17.0, am_depth=0.5)
    finish("boss_kill", buf, fade_out=0.02)


# ── v4 新增音效（变异波提示音）──────────────────────────────

def make_mutation():
    # 变异提示音：不祥的“基因畸变”嘶鸣（0.42s）
    # 起手：快速上滑的方波/正弦“变异咔哒” + 短噪声
    # 主体：两条相差三全音（×1.414）的拉扯音 + 半频底音 + 高八度颤音，
    #       用不规则颤音/调幅制造“不稳定”感；末尾撕裂噪声收尾。
    dur = 0.42
    buf = new_buf(dur)
    add_tone(buf, 0.0, 0.055, sweep(520.0, 1400.0, 0.055, 0.8), "square", amp=0.20, attack=0.002, release=0.014, decay=22.0, duty=0.5, lp=0.40)
    add_tone(buf, 0.0, 0.055, sweep(520.0, 1400.0, 0.055, 0.8), "sine", amp=0.28, attack=0.002, release=0.014, decay=24.0)
    add_noise(buf, 0.0, 0.030, amp=0.30, attack=0.001, release=0.015, decay=50.0, lp=0.7)
    t0 = 0.055
    rem = dur - t0
    base = sweep(330.0, 466.16, rem, 0.8)
    add_tone(buf, t0, rem, base, "saw", amp=0.34, attack=0.030, release=0.10, decay=2.6, lp=0.14, vib_rate=11.0, vib_depth=0.035, am_rate=17.0, am_depth=0.35)
    add_tone(buf, t0, rem, lambda t: base(t) * 1.4142, "triangle", amp=0.30, attack=0.035, release=0.10, decay=3.0, lp=0.30, vib_rate=13.5, vib_depth=0.045)
    add_tone(buf, t0, rem, lambda t: base(t) * 0.5, "sine", amp=0.34, attack=0.020, release=0.12, decay=2.2)
    add_tone(buf, t0, rem, lambda t: base(t) * 1.997, "sine", amp=0.14, attack=0.030, release=0.10, decay=3.5, vib_rate=19.0, vib_depth=0.06)
    add_noise(buf, dur - 0.13, 0.10, amp=0.28, attack=0.020, release=0.05, decay=14.0, lp=0.45, am_rate=31.0, am_depth=0.7)
    finish("mutation", buf)


# ── v5 新增音效（显微荧光 UI 交互：悬停 / 选择 / 面板开合）──────

def make_hover():
    # 很轻的玻璃悬停“嘀”（0.06s）：短促柔和的玻璃小音，目标 -23 dBFS（明显轻于 click）
    dur = 0.06
    buf = new_buf(dur)
    add_tone(buf, 0.0, dur, sweep(1480.0, 1660.0, dur, 0.8), "sine", amp=0.42, attack=0.004, release=0.022, decay=40.0)
    add_tone(buf, 0.0, 0.050, 2960.0, "sine", amp=0.12, attack=0.003, release=0.018, decay=60.0)
    add_tone(buf, 0.0, 0.040, 740.0, "triangle", amp=0.16, attack=0.004, release=0.018, decay=50.0, lp=0.5)
    finish("hover", buf, fade_in=0.001, fade_out=0.008)


def make_select():
    # 选择塔/地图/难度/模式（0.14s）：轻快玻璃双音上行 E6 -> A6 + 高八度荧光泛音
    dur = 0.14
    buf = new_buf(dur)
    for t0, f, a in [(0.0, 1318.5, 0.46), (0.055, 1760.0, 0.56)]:
        d = dur - t0
        add_tone(buf, t0, d, f, "sine", amp=a, attack=0.002, release=0.035, decay=22.0)
        add_tone(buf, t0, d, f * 2.0, "sine", amp=a * 0.22, attack=0.002, release=0.030, decay=32.0)
        add_tone(buf, t0, d, f * 0.5, "triangle", amp=a * 0.18, attack=0.003, release=0.030, decay=26.0, lp=0.45)
    add_noise(buf, 0.0, 0.012, amp=0.12, attack=0.0006, release=0.008, decay=120.0, lp=0.7)
    finish("select", buf)


def make_panel_open():
    # 面板出现（0.20s）：短促上扬的玻璃滑音 + 逐渐变亮的柔和噪声“唰” + 尾端高音闪光
    dur = 0.20
    buf = new_buf(dur)
    sw = sweep(587.33, 1568.0, dur, 0.70)
    add_tone(buf, 0.0, dur, sw, "sine", amp=0.42, attack=0.012, release=0.050, decay=7.0)
    add_tone(buf, 0.0, dur, lambda t: sw(t) * 2.0, "sine", amp=0.17, attack=0.012, release=0.045, decay=9.0)
    add_tone(buf, 0.0, dur, lambda t: sw(t) * 0.5, "triangle", amp=0.08, attack=0.014, release=0.050, decay=8.0, lp=0.4)
    add_noise(buf, 0.0, dur, amp=0.30, attack=0.020, release=0.060, decay=9.0,
              lp=lambda t: 0.18 + 0.52 * (t / dur) ** 1.2)
    add_tone(buf, dur - 0.09, 0.085, 2093.0, "sine", amp=0.17, attack=0.004, release=0.030, decay=26.0)
    finish("panel_open", buf)


def make_panel_close():
    # 面板关闭（0.17s）：短促下落滑音 + 低通收暗的柔和噪声
    dur = 0.17
    buf = new_buf(dur)
    sw = sweep(880.0, 293.66, dur, 0.85)
    add_tone(buf, 0.0, dur, sw, "sine", amp=0.46, attack=0.004, release=0.055, decay=8.0)
    add_tone(buf, 0.0, dur, lambda t: sw(t) * 0.5, "triangle", amp=0.24, attack=0.004, release=0.050, decay=9.0, lp=0.30)
    add_noise(buf, 0.0, dur, amp=0.26, attack=0.006, release=0.070, decay=15.0,
              lp=lambda t: 0.24 - 0.20 * (t / dur))
    finish("panel_close", buf, fade_out=0.012)


# ── v6 新增音效（连击里程碑提示 / 杀伤T 处决重击）────────────

def make_combo():
    # 连击里程碑提示音（0.28s）：清脆上行显微荧光三音玻璃和弦 C6 -> E6 -> G6
    # 每个音用正弦基频 + 高八度荧光泛音 + 半频三角柔垫，末音叠高八度闪光与细小玻璃噪声
    dur = 0.28
    buf = new_buf(dur)
    for t0, f, a in [(0.0, 1046.5, 0.40), (0.045, 1318.5, 0.46), (0.090, 1568.0, 0.54)]:
        d = dur - t0
        add_tone(buf, t0, d, f, "sine", amp=a, attack=0.002, release=0.055, decay=13.0)
        add_tone(buf, t0, d, f * 2.0, "sine", amp=a * 0.26, attack=0.002, release=0.045, decay=18.0)
        add_tone(buf, t0, d, f * 0.5, "triangle", amp=a * 0.18, attack=0.003, release=0.050, decay=14.0, lp=0.45)
    add_tone(buf, 0.09, 0.19, 3136.0, "sine", amp=0.16, attack=0.003, release=0.07, decay=22.0)
    add_noise(buf, 0.0, 0.018, amp=0.14, attack=0.0008, release=0.010, decay=100.0, lp=0.82)
    add_noise(buf, 0.09, 0.020, amp=0.12, attack=0.0008, release=0.012, decay=90.0, lp=0.85)
    finish("combo", buf)


def make_execute():
    # 杀伤T「处决」重击（0.34s）：锐利高频切片瞬态 + 饱满低频收束冲击
    # 0-0.07s 高频切片：极短亮噪声 + 多路快速下扫高频正弦/锯波（提升高频占比，避免被低频淹没）
    # 0.01s 起低频收束冲击：165->44Hz 下扫正弦 + 中低冲击噪声，尾段 55Hz 余震收束
    dur = 0.34
    buf = new_buf(dur)
    add_noise(buf, 0.0, 0.035, amp=1.0, attack=0.0004, release=0.018, decay=55.0,
              lp=lambda t: max(0.10, 0.95 - 24.0 * t))
    add_noise(buf, 0.0, 0.070, amp=0.85, attack=0.0006, release=0.030, decay=34.0, lp=0.86)
    add_tone(buf, 0.0, 0.050, sweep(3900.0, 1600.0, 0.050, 0.7), "sine", amp=0.48, attack=0.0008, release=0.022, decay=42.0)
    add_tone(buf, 0.0, 0.055, sweep(2800.0, 950.0, 0.055, 0.7), "saw", amp=0.24, attack=0.0008, release=0.030, decay=30.0, lp=0.40)
    add_tone(buf, 0.004, 0.045, sweep(5200.0, 2600.0, 0.045, 0.7), "sine", amp=0.26, attack=0.0008, release=0.020, decay=50.0)
    add_tone(buf, 0.005, 0.10, sweep(1500.0, 340.0, 0.10, 0.75), "saw", amp=0.30, attack=0.0015, release=0.040, decay=20.0, lp=0.32)
    t_imp = 0.010
    rem = dur - t_imp
    add_noise(buf, t_imp, 0.12, amp=0.60, attack=0.0015, release=0.060, decay=20.0, lp=0.45)
    add_tone(buf, t_imp, rem, sweep(165.0, 44.0, rem, 0.72), "sine", amp=0.72, attack=0.003, release=0.13, decay=6.5)
    add_tone(buf, t_imp, rem, sweep(120.0, 38.0, rem, 0.72), "triangle", amp=0.30, attack=0.004, release=0.12, decay=7.5, lp=0.22)
    add_tone(buf, 0.0, 0.14, sweep(200.0, 72.0, 0.14, 0.8), "sine", amp=0.38, attack=0.002, release=0.055, decay=18.0)
    add_noise(buf, t_imp, 0.15, amp=0.55, attack=0.002, release=0.080, decay=16.0, lp=0.12)
    add_tone(buf, 0.14, dur - 0.14, 55.0, "sine", amp=0.16, attack=0.020, release=0.12, decay=8.0)
    finish("execute", buf, fade_out=0.012)


# ── 背景音乐（40 秒无缝循环，A/B 双乐句）────────────────────
# 所有声部循环写入 40s 缓冲；首尾交叉淡化 + 周期 LFO + 量化频率，
# 接缝处波形连续，可无限循环。常规轨与 Boss 轨等长、同调、同节拍，便于双轨交叉淡化。

MUSIC_DUR = 40.0


def _q(f):
    """把频率量化到整段时长的整数周期，保证振荡器在循环点相位连续。"""
    return round(f * MUSIC_DUR) / MUSIC_DUR


def add_pad(buf, t0, dur, f, amp=0.05, attack=0.7, release=0.7):
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    w1 = TAU * (f - 0.1) * inv
    w2 = TAU * (f + 0.1) * inv
    w2h = TAU * (2.0 * f) * inv
    w3h = TAU * (3.0 * f) * inv
    for i in range(count):
        t = i * inv
        e = envelope(t, dur, attack, release, 0.0)
        s = (0.55 * math.sin(w1 * i) + 0.55 * math.sin(w2 * i)
             + 0.20 * math.sin(w2h * i + 0.4) + 0.07 * math.sin(w3h * i))
        buf[(n0 + i) % n] += amp * s * e


def add_bass(buf, t0, dur, f, amp=0.17):
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    w = TAU * f * inv
    w2 = TAU * (2.0 * f) * inv
    for i in range(count):
        t = i * inv
        e = envelope(t, dur, 0.45, 0.45, 0.55)
        s = math.sin(w * i) + 0.28 * math.sin(w2 * i)
        buf[(n0 + i) % n] += amp * s * e


def add_pluck(buf, t0, dur, f, amp):
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    w = TAU * f * inv
    w2 = TAU * (2.0 * f) * inv
    w3 = TAU * (3.0 * f) * inv
    for i in range(count):
        t = i * inv
        e = envelope(t, dur, 0.008, 0.06, 5.0)
        s = math.sin(w * i) + 0.32 * math.sin(w2 * i) + 0.10 * math.sin(w3 * i)
        buf[(n0 + i) % n] += amp * s * e


def make_music():
    n = int(round(MUSIC_DUR * SR))
    buf = [0.0] * n
    bar = 4.0  # 60 BPM，10 小节（A 段 0-4 铺陈，B 段 5-9 提亮）

    # A 小调进行：Am - Fmaj7 - Cmaj7 - G6 - Am(add9)，整段重复两遍形成 A/B 双乐句
    chords = [
        [110.00, 164.81, 220.00, 261.63, 329.63],
        [87.31, 130.81, 174.61, 220.00, 329.63],
        [65.41, 98.00, 130.81, 164.81, 246.94, 392.00],
        [98.00, 146.83, 196.00, 246.94, 329.63],
        [110.00, 164.81, 220.00, 246.94, 261.63, 329.63],
    ]
    for b in range(10):
        notes = chords[b % 5]
        t_start = b * bar - 0.35
        dur = bar + 0.7
        for f in notes:
            add_pad(buf, t_start, dur, _q(f), amp=0.050, attack=0.70, release=0.70)
        add_bass(buf, b * bar - 0.2, bar + 0.4, _q(notes[0]), amp=0.17)
        # B 段（后 5 小节）叠加高八度明亮铺底，让 40s 循环有推进层次
        if b >= 5:
            for f in (notes[1] * 2.0, notes[2] * 2.0):
                add_pad(buf, t_start, dur, _q(f), amp=0.020, attack=0.80, release=0.80)

    # 缓慢琶音（每小节 8 个 0.5s 步，带回声）；B 段换更高音区的变奏
    arp_bars = [
        [(0, 440.00), (1, 659.25), (2, 523.25), (4, 493.88), (5, 659.25), (6, 523.25), (7, 440.00)],
        [(0, 349.23), (1, 523.25), (2, 659.25), (3, 440.00), (5, 523.25), (6, 440.00), (7, 349.23)],
        [(0, 523.25), (1, 392.00), (2, 659.25), (3, 493.88), (5, 392.00), (6, 659.25), (7, 523.25)],
        [(0, 392.00), (1, 587.33), (2, 493.88), (3, 659.25), (5, 587.33), (6, 493.88), (7, 392.00)],
        [(0, 440.00), (1, 659.25), (2, 493.88), (3, 523.25), (5, 659.25), (6, 523.25), (7, 440.00)],
        [(0, 440.00), (1, 523.25), (2, 659.25), (3, 880.00), (5, 659.25), (6, 523.25), (7, 493.88)],
        [(0, 349.23), (1, 440.00), (2, 523.25), (3, 659.25), (5, 523.25), (6, 440.00), (7, 698.46)],
        [(0, 392.00), (1, 523.25), (2, 659.25), (3, 783.99), (5, 659.25), (6, 523.25), (7, 493.88)],
        [(0, 392.00), (1, 493.88), (2, 587.33), (3, 659.25), (5, 493.88), (6, 587.33), (7, 783.99)],
        [(0, 440.00), (1, 523.25), (2, 659.25), (3, 493.88), (5, 440.00), (6, 659.25), (7, 523.25)],
    ]
    step = 0.5
    for b, events in enumerate(arp_bars):
        for st, f in events:
            t0 = b * bar + st * step
            for delay, mul in [(0.0, 1.0), (0.5, 0.38), (1.0, 0.16)]:
                add_pluck(buf, t0 + delay, 0.55, _q(f), 0.105 * mul)

    # 高频微光：E6 / D6，慢 LFO（整段整数周期：0.1Hz / 0.15Hz）
    for f, amp, lfo_cycles, phase_off in [(1318.5, 0.016, 4.0, 0.0), (1174.66, 0.010, 6.0, 1.3)]:
        fq = _q(f)
        w = TAU * fq / SR
        lfo_w = TAU * lfo_cycles / MUSIC_DUR
        for i in range(n):
            t = i / SR
            lfo = 0.5 - 0.5 * math.cos(lfo_w * t + phase_off)
            buf[i] += amp * lfo * math.sin(w * i)

    # 接缝检查（归一化前）
    seam = abs(buf[0] - buf[-1])
    mx = max(abs(v) for v in buf)
    print("  music 接缝跳变(归一化前) = %.6f  (峰值 %.3f)" % (seam, mx))
    finish("music", buf, fade_in=0.0, fade_out=0.0)


# ── v7：Boss 高压音乐变体（v20 扩长为 40 秒无缝循环，与 music.wav 同长度/同节拍/同调）──

def add_pulse_bass(buf, t0, dur, f, amp=0.30, decay=10.0):
    """短促推进感低频脉冲贝斯：正弦基频 + 2/3 次泛音，快起快落包络。"""
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    w = TAU * f * inv
    w2 = TAU * (2.0 * f) * inv
    w3 = TAU * (3.0 * f) * inv
    for i in range(count):
        t = i * inv
        e = envelope(t, dur, 0.006, 0.040, decay)
        s = math.sin(w * i) + 0.45 * math.sin(w2 * i) + 0.22 * math.sin(w3 * i)
        buf[(n0 + i) % n] += amp * s * e


def add_metal_pulse(buf, t0, dur, f, amp=0.040, decay=18.0):
    """暗色金属泛音脉冲：基频 + 非谐 2.756x / 4.07x 高频短音。"""
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    f2 = _q(f * 2.756)
    f3 = _q(f * 4.07)
    w = TAU * f * inv
    w2 = TAU * f2 * inv
    w3 = TAU * f3 * inv
    for i in range(count):
        t = i * inv
        e = envelope(t, dur, 0.003, 0.050, decay)
        s = 0.60 * math.sin(w * i) + 0.28 * math.sin(w2 * i) + 0.12 * math.sin(w3 * i)
        buf[(n0 + i) % n] += amp * s * e


def add_kick(buf, t0, amp=0.30):
    """Boss 层专属底鼓重拍：120→42Hz 快速下滑正弦 + 指数衰减，循环写入保证接缝无缝。"""
    n = len(buf)
    n0 = int(round(t0 * SR))
    dur = 0.22
    count = int(round(dur * SR))
    inv = 1.0 / SR
    ph = 0.0
    for i in range(count):
        t = i * inv
        f = 42.0 + 90.0 * math.exp(-t * 28.0)
        ph += TAU * f * inv
        e = envelope(t, dur, 0.002, 0.040, 16.0)
        buf[(n0 + i) % n] += amp * math.sin(ph) * e


def make_music_boss():
    """Boss 高压变体：同 A 小调进行 / 60 BPM / 10 小节，40s 无缝循环（A/B 双乐句）。
    与常规 music.wav 层次对比：
      - 暗色低频铺底 + 2Hz 律动脉冲长音；
      - 八分/十六分切分脉冲贝斯（重音 + 上跳八度/五度；B 段加密 16 分弱拍）；
      - 紧张切分拨弦（加入导音/三全音色彩；B 段更密更高）；
      - 暗色金属非谐泛音脉冲点题；
      - v20 Boss 专属打击层：底鼓重拍 + 噪声军鼓/踩镲切分 + B 段三全音持续张力铺底。
    所有声部频率均 _q() 量化到整段整数周期、事件循环写入，保证接缝连续。
    """
    n = int(round(MUSIC_DUR * SR))
    buf = [0.0] * n
    bar = 4.0

    chords = [
        [110.00, 164.81, 220.00, 261.63, 329.63],
        [87.31, 130.81, 174.61, 220.00, 329.63],
        [65.41, 98.00, 130.81, 164.81, 246.94, 392.00],
        [98.00, 146.83, 196.00, 246.94, 329.63],
        [110.00, 164.81, 220.00, 246.94, 261.63, 329.63],
    ]

    # 暗色铺底：只取低中频和弦音，压低中高频亮度；根音低八度张力持续音
    for b in range(10):
        notes = chords[b % 5]
        t_start = b * bar - 0.35
        dur = bar + 0.7
        for f in notes[:4]:
            add_pad(buf, t_start, dur, _q(f), amp=0.028, attack=0.55, release=0.65)
        add_pad(buf, b * bar - 0.2, bar + 0.4, _q(notes[0] * 0.5), amp=0.050, attack=0.50, release=0.55)

    # 2Hz 律动暗色长音（55Hz，与 8 分音符脉动同步：整段整数周期）
    fq = _q(55.0)
    w = TAU * fq / SR
    lfo_w = TAU * (2.0 * MUSIC_DUR) / MUSIC_DUR
    for i in range(n):
        t = i / SR
        lfo = 0.5 - 0.5 * math.cos(lfo_w * t)
        buf[i] += 0.034 * (0.55 + 0.45 * lfo) * math.sin(w * i)

    # B 段三全音持续张力铺底（D#5 + G#4 低幅长音，与 A 小调形成不安半音/三全音色彩）
    for b in range(5, 10):
        add_pad(buf, b * bar - 0.35, bar + 0.7, _q(622.25), amp=0.016, attack=0.75, release=0.85)
        add_pad(buf, b * bar - 0.35, bar + 0.7, _q(415.30), amp=0.018, attack=0.75, release=0.85)

    # 脉冲贝斯：每小节 12 个切分重音（8 分主拍 + 16 分弱拍/上跳）；B 段额外加密 16 分弱拍
    bass_steps_a = [
        (0, 1.00, 1.0), (2, 0.55, 1.0), (3, 0.40, 2.0), (4, 0.85, 1.0),
        (6, 0.55, 1.0), (7, 0.42, 2.0), (8, 0.95, 1.0), (10, 0.55, 1.0),
        (11, 0.42, 1.5), (12, 0.85, 1.0), (14, 0.60, 1.0), (15, 0.45, 2.0),
    ]
    bass_steps_b = bass_steps_a + [
        (1, 0.34, 1.5), (5, 0.32, 2.0), (9, 0.34, 1.5), (13, 0.38, 1.0),
    ]
    for b in range(10):
        notes = chords[b % 5]
        root = notes[0]
        steps = bass_steps_b if b >= 5 else bass_steps_a
        for st, acc, mul in steps:
            add_pulse_bass(buf, b * bar + st * 0.25, 0.30, _q(root * mul), amp=0.30 * acc, decay=10.0)

    # 紧张切分拨弦（含导音/三全音色彩：G#、F#、B add9）；B 段更密更高
    pluck_bars_a = [
        [(0, 880.00, 0.085), (3, 659.25, 0.065), (6, 523.25, 0.070), (7, 440.00, 0.060),
         (10, 659.25, 0.075), (12, 830.61, 0.070), (14, 440.00, 0.060)],
        [(0, 698.46, 0.080), (2, 523.25, 0.060), (5, 440.00, 0.065), (7, 415.30, 0.060),
         (8, 349.23, 0.075), (11, 523.25, 0.065), (14, 392.00, 0.060)],
        [(0, 783.99, 0.080), (3, 659.25, 0.065), (4, 523.25, 0.070), (7, 493.88, 0.060),
         (10, 659.25, 0.070), (12, 739.99, 0.065), (15, 392.00, 0.060)],
        [(0, 587.33, 0.080), (2, 493.88, 0.060), (5, 392.00, 0.070), (7, 415.30, 0.060),
         (8, 493.88, 0.075), (11, 587.33, 0.065), (13, 739.99, 0.060), (14, 587.33, 0.060)],
        [(0, 880.00, 0.085), (2, 659.25, 0.060), (4, 523.25, 0.070), (6, 493.88, 0.065),
         (8, 659.25, 0.075), (10, 830.61, 0.065), (12, 523.25, 0.070), (14, 440.00, 0.060)],
    ]
    pluck_bars_b = [
        [(0, 880.00, 0.085), (1, 659.25, 0.055), (3, 1046.50, 0.070), (6, 523.25, 0.070), (7, 440.00, 0.060),
         (9, 659.25, 0.060), (10, 659.25, 0.075), (12, 830.61, 0.070), (14, 440.00, 0.060), (15, 659.25, 0.060)],
        [(0, 698.46, 0.080), (2, 523.25, 0.060), (4, 698.46, 0.055), (5, 440.00, 0.065), (7, 415.30, 0.060),
         (8, 349.23, 0.075), (10, 523.25, 0.055), (11, 523.25, 0.065), (13, 440.00, 0.060), (14, 392.00, 0.060)],
        [(0, 783.99, 0.080), (3, 659.25, 0.065), (4, 523.25, 0.070), (7, 493.88, 0.060), (8, 783.99, 0.055),
         (10, 659.25, 0.070), (12, 739.99, 0.065), (14, 523.25, 0.055), (15, 392.00, 0.060)],
        [(0, 587.33, 0.080), (2, 493.88, 0.060), (5, 392.00, 0.070), (7, 415.30, 0.060), (8, 493.88, 0.075),
         (10, 587.33, 0.055), (11, 587.33, 0.065), (13, 739.99, 0.060), (14, 587.33, 0.060)],
        [(0, 880.00, 0.085), (2, 659.25, 0.060), (4, 523.25, 0.070), (6, 493.88, 0.065), (7, 830.61, 0.055),
         (8, 659.25, 0.075), (10, 830.61, 0.065), (12, 523.25, 0.070), (14, 440.00, 0.060), (15, 880.00, 0.065)],
    ]
    pluck_bars = pluck_bars_a + pluck_bars_b
    for b, events in enumerate(pluck_bars):
        for st, f, a in events:
            t0 = b * bar + st * 0.25
            for delay, mul in [(0.0, 1.0), (0.25, 0.32), (0.50, 0.14)]:
                add_pluck(buf, t0 + delay, 0.30, _q(f), 0.90 * a * mul)

    # 暗色金属泛音脉冲：每小节 4 次切分点题；B 段加 2 次高频点题强化压迫感
    for b in range(10):
        for off, f in [(0.0, 1318.5), (1.75, 1975.5), (3.25, 1568.0), (3.75, 2349.3)]:
            add_metal_pulse(buf, b * bar + off, 0.16, _q(f), amp=0.040, decay=20.0)
        if b >= 5:
            for off, f in [(0.75, 1760.0), (2.50, 2637.0)]:
                add_metal_pulse(buf, b * bar + off, 0.14, _q(f), amp=0.032, decay=22.0)

    # v20 Boss 专属打击层：底鼓重拍（每小节 1/3 拍 + B 段 3.5 拍切分），强化律动与层次区分
    for b in range(10):
        add_kick(buf, b * bar + 0.0, amp=0.34)
        add_kick(buf, b * bar + 2.0, amp=0.26)
        if b >= 5:
            add_kick(buf, b * bar + 3.5, amp=0.20)

    # 噪声军鼓（2/4 拍）与八分弱拍踩镲；使用独立随机源，避免影响其他音效的固定噪声序列
    drum_rng = random.Random(20261226)
    for b in range(10):
        for t_beat in (1.0, 3.0):
            _add_drum_noise(buf, b * bar + t_beat, 0.12, 0.10, 0.5, 0.0015, 0.030, 26.0, drum_rng)
        for k in range(4):
            for off in (0.25, 0.75):
                _add_drum_noise(buf, b * bar + k + off, 0.045, 0.024, 0.78, 0.001, 0.016, 58.0, drum_rng)

    seam = abs(buf[0] - buf[-1])
    mx = max(abs(v) for v in buf)
    print("  music_boss 接缝跳变(归一化前) = %.6f  (峰值 %.3f)" % (seam, mx))
    finish("music_boss", buf, fade_in=0.0, fade_out=0.0)


def _add_drum_noise(buf, t0, dur, amp, lp, attack, release, decay, local_rng):
    """循环写入的低通白噪声打击（与 add_noise 同包络，但使用独立随机源保持其他音效确定性）。"""
    n = len(buf)
    n0 = int(round(t0 * SR))
    count = int(round(dur * SR))
    inv = 1.0 / SR
    filtered = 0.0
    for i in range(count):
        t = i * inv
        s = local_rng.uniform(-1.0, 1.0)
        filtered += lp * (s - filtered)
        e = envelope(t, dur, attack, release, decay)
        buf[(n0 + i) % n] += amp * filtered * e


# ── v8 新增音效（Q/E 主动技能：低温细胞因子脉冲 / 免疫过载爆发）────────

def make_skill_cryo():
    # Q 低温细胞因子脉冲（0.68s）：清脆透亮的冰晶扩散上扫 + 高频晶格泛音颤动 + 柔和低频脉冲底托
    # 全程使用平滑包络与适中的高频幅度，避免刺耳爆音
    dur = 0.68
    buf = new_buf(dur)
    # 冰晶扩散扫频：中频向高频展开（约 0.9k -> 3.5k），叠八度泛音与半频柔垫
    sw = sweep(920.0, 3520.0, 0.40, 0.75)
    add_tone(buf, 0.0, 0.40, sw, "sine", amp=0.42, attack=0.006, release=0.16, decay=4.5, vib_rate=9.0, vib_depth=0.006)
    add_tone(buf, 0.0, 0.40, lambda t: sw(t) * 2.0, "sine", amp=0.15, attack=0.010, release=0.15, decay=6.0)
    add_tone(buf, 0.0, 0.40, lambda t: sw(t) * 0.5, "triangle", amp=0.20, attack=0.012, release=0.14, decay=5.5, lp=0.45)
    # 高频晶格泛音颤动：非谐泛音叠慢起调幅闪烁
    add_tone(buf, 0.06, 0.58, 2637.0, "sine", amp=0.15, attack=0.08, release=0.20, decay=3.2, am_rate=22.0, am_depth=0.65)
    add_tone(buf, 0.10, 0.54, 3520.0, "sine", amp=0.10, attack=0.10, release=0.20, decay=3.8, am_rate=27.0, am_depth=0.70)
    add_tone(buf, 0.14, 0.48, 4186.0, "sine", amp=0.055, attack=0.12, release=0.18, decay=4.5, am_rate=17.0, am_depth=0.60)
    add_tone(buf, 0.30, 0.34, 2093.0, "sine", amp=0.09, attack=0.04, release=0.18, decay=6.0)
    # 轻柔玻璃颗粒点缀
    for t0, f, a in [(0.16, 3136.0, 0.065), (0.27, 3951.0, 0.050), (0.40, 4699.0, 0.036)]:
        add_tone(buf, t0, 0.12, f, "sine", amp=a, attack=0.002, release=0.05, decay=26.0)
    # 柔和低频脉冲底托（两下轻脉冲）
    add_tone(buf, 0.0, 0.30, sweep(120.0, 62.0, 0.30, 0.8), "sine", amp=0.34, attack=0.018, release=0.14, decay=6.0)
    add_tone(buf, 0.22, 0.34, sweep(96.0, 52.0, 0.34, 0.8), "sine", amp=0.22, attack=0.030, release=0.16, decay=5.0)
    # 极柔和冷气噪声铺层
    add_noise(buf, 0.0, 0.50, amp=0.16, attack=0.06, release=0.22, decay=3.0, lp=0.55)
    finish("skill_cryo", buf, fade_in=0.004, fade_out=0.05)


def make_skill_overdrive():
    # E 免疫过载爆发（0.66s）：0~0.26s 充能上扬蓄力 → 0.26s 暖亮大调和弦爆发 → 0.40s 节奏二次重音
    dur = 0.66
    buf = new_buf(dur)
    t_hit = 0.26
    # 充能上扬：频率与音量同步爬升（约 180 -> 1320Hz），暖色正弦 + 低通锯齿
    charge = sweep(180.0, 1320.0, t_hit, 1.35)
    add_tone(buf, 0.0, t_hit, charge, "sine", amp=0.36, attack=0.20, release=0.02, decay=0.0, vib_rate=14.0, vib_depth=0.014)
    add_tone(buf, 0.0, t_hit, lambda t: charge(t) * 0.5, "saw", amp=0.20, attack=0.21, release=0.02, decay=0.0, lp=0.22)
    add_tone(buf, 0.0, t_hit, lambda t: charge(t) * 2.0, "sine", amp=0.12, attack=0.22, release=0.02, decay=0.0)
    add_noise(buf, 0.0, t_hit, amp=0.30, attack=0.18, release=0.02, decay=0.0,
              lp=lambda t: 0.08 + 0.45 * (t / t_hit) ** 2)
    # 和弦爆发（C 大调 C5-E5-G5-C6，暖色加八度泛音与三角柔垫）+ 两次节奏重音
    for hit_t, hit_amp, hit_decay in [(t_hit, 1.0, 4.8), (t_hit + 0.14, 0.52, 6.5)]:
        d = dur - hit_t
        for f, a in [(523.25, 0.34), (659.25, 0.30), (783.99, 0.28), (1046.5, 0.24)]:
            add_tone(buf, hit_t, d, f, "sine", amp=a * hit_amp, attack=0.004, release=0.13, decay=hit_decay)
            add_tone(buf, hit_t, d, f * 2.0, "sine", amp=a * hit_amp * 0.28, attack=0.004, release=0.10, decay=hit_decay * 1.6)
            add_tone(buf, hit_t, d, f, "triangle", amp=a * hit_amp * 0.20, attack=0.004, release=0.12, decay=hit_decay * 1.2, lp=0.50)
        # 温暖低频收束
        low_d = min(d, 0.26)
        add_tone(buf, hit_t, low_d, sweep(150.0, 62.0, low_d, 0.8), "sine", amp=0.55 * hit_amp, attack=0.004, release=0.10, decay=9.0)
        add_tone(buf, hit_t, min(d, 0.20), 130.81, "triangle", amp=0.24 * hit_amp, attack=0.004, release=0.08, decay=8.0, lp=0.30)
        # 明亮闪光瞬态（短促柔和不刺耳）
        add_tone(buf, hit_t, 0.10, 2093.0, "sine", amp=0.12 * hit_amp, attack=0.002, release=0.04, decay=20.0)
        add_noise(buf, hit_t, 0.05, amp=0.22 * hit_amp, attack=0.001, release=0.025, decay=40.0, lp=0.75)
    finish("skill_overdrive", buf, fade_in=0.003, fade_out=0.04)


# ── 入口 ──────────────────────────────────────────────────

MAKERS = [
    make_shoot_neutrophil,
    make_shoot_macrophage,
    make_shoot_plasma,
    make_shoot_killer,
    make_hit,
    make_kill,
    make_splash,
    make_leak,
    make_place,
    make_upgrade,
    make_sell,
    make_wave_start,
    make_wave_clear,
    make_won,
    make_lost,
    make_click,
    make_error,
    make_boss,
    make_shoot_laser,
    make_shoot_toxin,
    make_shoot_weaken,
    make_shoot_rail,
    make_shield_break,
    make_split,
    make_boss_skill,
    make_shoot_nk,
    make_shoot_frost,
    make_boss_kill,
    make_mutation,
    make_hover,
    make_select,
    make_panel_open,
    make_panel_close,
    make_combo,
    make_execute,
    make_music,
    make_music_boss,
    make_skill_cryo,
    make_skill_overdrive,
]


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    print("生成音频到: %s" % OUT_DIR)
    for fn in MAKERS:
        fn()
    files = sorted(f for f in os.listdir(OUT_DIR) if f.endswith(".wav"))
    print("完成，共 %d 个 wav 文件。" % len(files))
    missing = [n for n in TARGET_RMS_DB if n + ".wav" not in files]
    if missing:
        print("警告：目标表中有未生成的音效: %s" % ", ".join(sorted(missing)))
        sys.exit(1)


if __name__ == "__main__":
    main()
