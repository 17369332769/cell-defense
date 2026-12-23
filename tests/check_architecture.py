"""
《细胞阵地》架构静态守卫（Phase 0）：
1. 检查 scripts/ 下的单向分层依赖，防止循环引用或渲染/UI 反向污染核心层。
2. 统计各业务脚本行数，支持报告每个文件规模与 1500 行软预警。

用法：
  python3 tests/check_architecture.py          # 仅做依赖强校验 + 行数统计报告
  python3 tests/check_architecture.py --strict # 额外要求非豁免文件不超过 1500 行
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS_DIR = os.path.join(ROOT, "scripts")
LINE_LIMIT = 1500

# 分层规则：key 目录下禁止 preload/load 的前缀列表（相对于 res://scripts/）
FORBIDDEN_IMPORTS = {
    "data": ["core/", "render/", "ui/", "game.gd", "renderer.gd", "ui.gd", "audio.gd", "showcase.gd"],
    "core": ["render/", "ui/", "renderer.gd", "ui.gd", "audio.gd", "showcase.gd"],
    "render": ["ui/", "ui.gd", "audio.gd", "showcase.gd", "game.gd"],
    "ui": ["render/", "renderer.gd", "audio.gd", "showcase.gd"],
}

# 尚未完成拆分的遗留大文件白名单（Phase 2/3 完成后逐一移除）
LEGACY_SIZE_EXEMPT = {
    "scripts/ui.gd",
    "scripts/game.gd",
    "scripts/showcase.gd",
}

PRELOAD_RE = re.compile(r'(?:preload|load)\s*\(\s*"res://scripts/([^"]+)"\s*\)')


def layer_of(rel_path: str) -> str:
    # rel_path like "scripts/render/foo.gd" or "scripts/game.gd"
    parts = rel_path.replace("\\", "/").split("/")
    if len(parts) >= 3 and parts[0] == "scripts":
        return parts[1]
    return ""


def main() -> int:
    strict = "--strict" in sys.argv[1:]
    files = sorted(glob.glob(os.path.join(SCRIPTS_DIR, "**", "*.gd"), recursive=True))
    main_gd = os.path.join(ROOT, "main.gd")
    if os.path.exists(main_gd):
        files.append(main_gd)

    dep_errors = []
    size_warnings = []
    rows = []

    for path in files:
        rel = os.path.relpath(path, ROOT).replace("\\", "/")
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
        n = len(lines)
        rows.append((n, rel))

        layer = layer_of(rel)
        forbidden = FORBIDDEN_IMPORTS.get(layer, [])
        if forbidden:
            for li, line in enumerate(lines, 1):
                stripped = line.lstrip()
                if stripped.startswith("#"):
                    continue
                for m in PRELOAD_RE.finditer(line):
                    target = m.group(1)
                    for bad in forbidden:
                        if target == bad or target.startswith(bad):
                            dep_errors.append(
                                f"  [DEP] {rel}:{li} ({layer}/) 禁止依赖 res://scripts/{target}"
                            )

        if n > LINE_LIMIT:
            tag = "EXEMPT" if rel in LEGACY_SIZE_EXEMPT else "WARN"
            size_warnings.append((tag, n, rel))

    rows.sort(reverse=True)
    total = sum(n for n, _ in rows)
    print(f"[arch-check] 业务脚本共 {len(rows)} 个，总计 {total} 行：")
    for n, rel in rows[:15]:
        mark = " (!)" if n > LINE_LIMIT and rel not in LEGACY_SIZE_EXEMPT else ""
        print(f"  {n:5d}  {rel}{mark}")

    if dep_errors:
        print(f"[arch-check] FAIL: 发现 {len(dep_errors)} 处违反单向分层依赖：")
        for e in dep_errors:
            print(e)
        return 1

    non_exempt_big = [w for w in size_warnings if w[0] != "EXEMPT"]
    if non_exempt_big:
        print(f"[arch-check] 超过 {LINE_LIMIT} 行的非豁免文件 ({len(non_exempt_big)})：")
        for _, n, rel in non_exempt_big:
            print(f"  {n:5d}  {rel}")
        if strict:
            return 1

    print("[arch-check] PASS: 分层依赖校验通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
