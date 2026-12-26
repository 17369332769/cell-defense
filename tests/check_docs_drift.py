#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""细胞阵地 —— 文档口径漂移守卫（只读，仅使用 Python 标准库）。

校验 README.md / docs/CONTRACTS.md / release.sh / .github/workflows/ci.yml 中
写死的「数量/格式」口径与磁盘实际一致：
  - audio/*.wav 实际数量：总 WAV 数、音效数（总数 - 2 首 BGM）、BGM 是否存在；
  - 全部 WAV 的格式：22050 Hz / 16-bit / 单声道（wave 头实测，不靠文件名猜）；
  - 两首 BGM 实测时长（wave 帧数 / 采样率）与文档写明秒数一致；
  - scripts/audio.gd save_settings() 实际写入 JSON 的字段名与 CONTRACTS 契约一致；
  - 无头测试套数：tests/test_*.gd 实际文件 vs release.sh 中 run_test 列表；
  - 字体字形数：fonts/NotoSansSC.otf 的 cmap 覆盖码点数 vs 文档写明的「N 字形」。

不修改任何文件，不启动 Godot，耗时 < 0.1s。
用法：
  python3 tests/check_docs_drift.py
返回码：0 = 口径全部一致；1 = 存在漂移（逐条打印期望值与实际值/位置）。
"""
import glob
import os
import re
import struct
import sys
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AUDIO_DIR = os.path.join(ROOT, "audio")
TESTS_DIR = os.path.join(ROOT, "tests")
FONT_PATH = os.path.join(ROOT, "fonts", "NotoSansSC.otf")
AUDIO_CODE = os.path.join(ROOT, "scripts", "audio.gd")

BGM_NAMES = ("music.wav", "music_boss.wav")
EXPECTED_RATE = 22050
EXPECTED_BITS = 16
EXPECTED_CHANNELS = 1

DOCS = {
    "README": os.path.join(ROOT, "README.md"),
    "CONTRACTS": os.path.join(ROOT, "docs", "CONTRACTS.md"),
    "release": os.path.join(ROOT, "release.sh"),
    "ci": os.path.join(ROOT, ".github", "workflows", "ci.yml"),
}

errors = []
checks = 0


def fail(msg):
    errors.append(msg)


def ok(label):
    global checks
    checks += 1
    print("[docs-drift] ✓ " + label)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def scan_audio():
    files = sorted(os.path.basename(p) for p in glob.glob(os.path.join(AUDIO_DIR, "*.wav")))
    missing_bgm = [n for n in BGM_NAMES if n not in files]
    total = len(files)
    sfx = total - (len(BGM_NAMES) - len(missing_bgm))
    bad_fmt = []
    bgm_durations = {}
    for name in files:
        path = os.path.join(AUDIO_DIR, name)
        try:
            with wave.open(path, "rb") as w:
                fmt = (w.getframerate(), w.getsampwidth() * 8, w.getnchannels())
                if name in BGM_NAMES:
                    bgm_durations[name] = w.getnframes() / float(w.getframerate())
            if fmt != (EXPECTED_RATE, EXPECTED_BITS, EXPECTED_CHANNELS):
                bad_fmt.append((name, fmt))
        except Exception as exc:  # noqa: BLE001 - 损坏/非 PCM 都要报出来
            bad_fmt.append((name, "unreadable: %s" % exc))

    if files:
        ok("audio/*.wav 存在 %d 个（音效 %d + BGM %d）" % (total, sfx, total - sfx))
    else:
        fail("audio/*.wav 一个都没找到: %s" % AUDIO_DIR)
    if missing_bgm:
        fail("缺少 BGM 文件: %s" % ", ".join(missing_bgm))
    else:
        ok("BGM 文件齐全: %s" % ", ".join(BGM_NAMES))
    if bad_fmt:
        fail("WAV 格式不符合 %d Hz / %d-bit / %d 声道: %s" % (
            EXPECTED_RATE, EXPECTED_BITS, EXPECTED_CHANNELS, bad_fmt[:10]))
    else:
        ok("全部 %d 个 WAV 实测为 %d Hz / %d-bit / 单声道 PCM" % (
            total, EXPECTED_RATE, EXPECTED_BITS))
    bgm_sec = 0
    if bgm_durations and not missing_bgm:
        vals = list(bgm_durations.values())
        if max(vals) - min(vals) > 0.01:
            fail("两首 BGM 时长不一致: %s" % bgm_durations)
        else:
            bgm_sec = int(round(vals[0]))
            ok("两首 BGM 实测时长一致: %d 秒（%.3f s）" % (bgm_sec, vals[0]))
    return total, sfx, bgm_sec


def scan_settings_field_keys():
    """从 scripts/audio.gd 的 save_settings() 里提取实际写入 JSON 的字段名。"""
    if not os.path.exists(AUDIO_CODE):
        fail("缺少音频脚本: %s" % AUDIO_CODE)
        return set()
    txt = read(AUDIO_CODE)
    m = re.search(r"func save_settings\b.*?JSON\.stringify\(\{(.*?)\}\)", txt, flags=re.S)
    if not m:
        fail("scripts/audio.gd 中未解析到 save_settings() 的 JSON.stringify 字段")
        return set()
    keys = set(re.findall(r'"(\w+)"\s*:', m.group(1)))
    if not keys:
        fail("scripts/audio.gd save_settings() 未解析到任何字段名")
    return keys


def scan_suites():
    discovered = sorted(
        os.path.basename(p)[len("test_"):-len(".gd")]
        for p in glob.glob(os.path.join(TESTS_DIR, "test_*.gd"))
    )
    release_txt = read(DOCS["release"])
    declared = re.findall(r"^run_test\s+([A-Za-z0-9_]+)\b", release_txt, flags=re.M)
    if not declared:
        fail("release.sh 未解析到任何 run_test 调用")
    elif set(declared) != set(discovered) or len(declared) != len(set(declared)):
        fail("release.sh run_test 列表 %s 与 tests/test_*.gd 实际 %s 不一致" % (declared, discovered))
    else:
        ok("测试套数一致: %d 套（%s）" % (len(discovered), " / ".join("test_" + n for n in discovered)))
    return len(set(declared)), declared


def otf_codepoint_count(path):
    data = open(path, "rb").read()
    num_tables = struct.unpack(">H", data[4:6])[0]
    cmap_off = None
    for i in range(num_tables):
        if data[12 + i * 16:16 + i * 16] == b"cmap":
            cmap_off = struct.unpack(">I", data[20 + i * 16:24 + i * 16])[0]
            break
    if cmap_off is None:
        raise RuntimeError("No cmap table found in " + path)
    cps = set()
    num_sub = struct.unpack(">H", data[cmap_off + 2:cmap_off + 4])[0]
    for i in range(num_sub):
        _, _, sub_off = struct.unpack(">HHI", data[cmap_off + 4 + i * 8:cmap_off + 12 + i * 8])
        st = cmap_off + sub_off
        fmt = struct.unpack(">H", data[st:st + 2])[0]
        if fmt == 4:
            seg_count = struct.unpack(">H", data[st + 6:st + 8])[0] // 2
            ends = struct.unpack(">%dH" % seg_count, data[st + 14:st + 14 + seg_count * 2])
            starts = struct.unpack(">%dH" % seg_count,
                                   data[st + 16 + seg_count * 2:st + 16 + seg_count * 4])
            for s, e in zip(starts, ends):
                if s != 0xFFFF:
                    cps.update(range(s, e + 1))
        elif fmt == 12:
            n_groups = struct.unpack(">I", data[st + 12:st + 16])[0]
            for g in range(n_groups):
                s, e, _ = struct.unpack(">III", data[st + 16 + g * 12:st + 28 + g * 12])
                cps.update(range(s, e + 1))
    return len(cps)


def scan_font():
    if not os.path.exists(FONT_PATH):
        fail("缺少字体文件: %s" % FONT_PATH)
        return 0
    n = otf_codepoint_count(FONT_PATH)
    ok("NotoSansSC.otf cmap 覆盖 %d 字形" % n)
    return n


def check_pattern(text, doc_name, pattern, expected, label, require_at_least_one=True):
    matches = re.findall(pattern, text)
    if not matches:
        if require_at_least_one:
            fail("%s 中找不到「%s」口径（期望 %s）" % (doc_name, label, expected))
        return
    wrong = sorted({m for m in matches if m != str(expected)})
    if wrong:
        fail("%s 中「%s」写的是 %s，实际应为 %s" % (doc_name, label, ", ".join(wrong), expected))
    else:
        ok("%s「%s」= %s" % (doc_name, label, expected))


def main():
    total_wav, sfx_count, bgm_sec = scan_audio()
    suite_count, suite_names = scan_suites()
    glyph_count = scan_font()
    settings_keys = scan_settings_field_keys()

    docs = {k: read(v) for k, v in DOCS.items()}

    # README：测试套数、WAV 总数、音效数
    check_pattern(docs["README"], "README.md", r"(\d+)\s*套无头", suite_count, "N 套无头")
    check_pattern(docs["README"], "README.md", r"(\d+)\s*个音频 WAV", total_wav, "N 个音频 WAV")
    check_pattern(docs["README"], "README.md", r"(\d+)\s*个程序合成音效", sfx_count, "N 个程序合成音效")
    check_pattern(docs["README"], "README.md", r"(\d+)\s*音效池", sfx_count, "N 音效池")
    if bgm_sec > 0:
        check_pattern(docs["README"], "README.md", r"(\d+)\s*秒", bgm_sec, "N 秒（BGM）")

    # release.sh / ci.yml：测试套数
    check_pattern(docs["release"], "release.sh", r"(\d+)\s*套无头", suite_count, "N 套无头")
    check_pattern(docs["ci"], "ci.yml", r"(\d+)\s*套无头", suite_count, "N 套无头")

    # CONTRACTS：音效数、WAV 总数、采样格式、测试套数、五套测试名、字形数
    check_pattern(docs["CONTRACTS"], "docs/CONTRACTS.md", r"(\d+)\s*个音效", sfx_count, "N 个音效")
    check_pattern(docs["CONTRACTS"], "docs/CONTRACTS.md", r"共\s*(\d+)\s*个", total_wav, "共 N 个")
    check_pattern(docs["CONTRACTS"], "docs/CONTRACTS.md", r"(\d+)\s*Hz", EXPECTED_RATE, "N Hz")
    check_pattern(docs["CONTRACTS"], "docs/CONTRACTS.md", r"(\d+)\s*-bit", EXPECTED_BITS, "N-bit")
    check_pattern(docs["CONTRACTS"], "docs/CONTRACTS.md", r"(\d+)\s*套无头", suite_count, "N 套无头")
    check_pattern(docs["CONTRACTS"], "docs/CONTRACTS.md", r"(\d+)\s*字形", glyph_count, "N 字形")
    if bgm_sec > 0:
        check_pattern(docs["CONTRACTS"], "docs/CONTRACTS.md", r"(\d+)\s*秒", bgm_sec, "N 秒（BGM）")
    settings_row = next((ln for ln in docs["CONTRACTS"].splitlines() if "audio_settings.json" in ln), "")
    doc_settings_keys = set(re.findall(r'"(\w+)"\s*:', settings_row))
    if not settings_keys:
        pass
    elif doc_settings_keys != settings_keys:
        fail("docs/CONTRACTS.md audio_settings.json 字段 %s 与 scripts/audio.gd save_settings() 实际 %s 不一致" % (
            sorted(doc_settings_keys), sorted(settings_keys)))
    else:
        ok("docs/CONTRACTS.md audio_settings.json 字段与 audio.gd 一致: %s" % ", ".join(sorted(settings_keys)))
    if "单声道" not in docs["CONTRACTS"]:
        fail("docs/CONTRACTS.md 未写明音频声道数（单声道）")
    else:
        ok("docs/CONTRACTS.md 已写明「单声道」")
    missing_names = [n for n in suite_names if ("test_" + n) not in docs["CONTRACTS"]]
    if missing_names:
        fail("docs/CONTRACTS.md 未列出测试套件名: %s" % ", ".join("test_" + n for n in missing_names))
    else:
        ok("docs/CONTRACTS.md 已列出全部 %d 套测试名" % len(suite_names))

    if errors:
        print("[docs-drift] FAIL: 发现 %d 处口径漂移：" % len(errors))
        for e in errors:
            print("  - " + e)
        return 1
    print("[docs-drift] PASS: %d 项口径校验全部一致（WAV=%d，音效=%d，测试=%d 套，字形=%d）" % (
        checks, total_wav, sfx_count, suite_count, glyph_count))
    return 0


if __name__ == "__main__":
    sys.exit(main())
