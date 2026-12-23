"""
检查项目全部 GDScript 字符串字面量中的字符是否 100% 被 fonts/NotoSansSC.otf 覆盖。
用法：python3 tests/check_font_coverage.py
返回码：0 = 全部覆盖（0 缺字）；1 = 存在缺字（打印每个缺失字符与源码位置）。
"""
import glob
import os
import re
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT_PATH = os.path.join(ROOT, "fonts", "NotoSansSC.otf")


def get_otf_codepoints(path):
    data = open(path, "rb").read()
    num_tables = struct.unpack(">H", data[4:6])[0]
    cmap_off = None
    for i in range(num_tables):
        tag = data[12 + i * 16 : 16 + i * 16]
        off = struct.unpack(">I", data[20 + i * 16 : 24 + i * 16])[0]
        if tag == b"cmap":
            cmap_off = off
            break
    if cmap_off is None:
        raise RuntimeError("No cmap table found in " + path)
    cps = set()
    num_sub = struct.unpack(">H", data[cmap_off + 2 : cmap_off + 4])[0]
    for i in range(num_sub):
        _, _, sub_off = struct.unpack(">HHI", data[cmap_off + 4 + i * 8 : cmap_off + 12 + i * 8])
        st = cmap_off + sub_off
        fmt = struct.unpack(">H", data[st : st + 2])[0]
        if fmt == 4:
            seg_count = struct.unpack(">H", data[st + 6 : st + 8])[0] // 2
            end_codes = struct.unpack(f">{seg_count}H", data[st + 14 : st + 14 + seg_count * 2])
            start_codes = struct.unpack(f">{seg_count}H", data[st + 16 + seg_count * 2 : st + 16 + seg_count * 4])
            for s, e in zip(start_codes, end_codes):
                if s != 0xFFFF:
                    for cp in range(s, e + 1):
                        cps.add(cp)
        elif fmt == 12:
            n_groups = struct.unpack(">I", data[st + 12 : st + 16])[0]
            for g in range(n_groups):
                s, e, _ = struct.unpack(">III", data[st + 16 + g * 12 : st + 28 + g * 12])
                for cp in range(s, e + 1):
                    cps.add(cp)
    return cps


def main():
    if not os.path.exists(FONT_PATH):
        print(f"[font-check] FAIL: missing {FONT_PATH}")
        return 1
    cps = get_otf_codepoints(FONT_PATH)
    files = sorted(glob.glob(os.path.join(ROOT, "scripts", "**", "*.gd"), recursive=True) + [os.path.join(ROOT, "main.gd")])
    missing = {}
    for p in files:
        rel = os.path.relpath(p, ROOT)
        for li, line in enumerate(open(p, encoding="utf-8").read().splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', line):
                s = m.group(1)
                for ch in s:
                    cp = ord(ch)
                    if cp < 32:
                        continue
                    if cp not in cps:
                        missing.setdefault(ch, []).append(f"{rel}:{li}")
    if missing:
        print(f"[font-check] FAIL: {len(missing)} characters missing from fonts/NotoSansSC.otf:")
        for ch, locs in sorted(missing.items(), key=lambda kv: ord(kv[0])):
            print(f"  U+{ord(ch):04X} ({repr(ch)}) at {', '.join(locs[:4])}")
        return 1
    print(f"[font-check] PASS: all script literals covered by fonts/NotoSansSC.otf ({len(cps)} glyphs)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
