#!/bin/bash
# 细胞阵地 v4 —— 一键发布脚本：无头测试 → 导入 → 导出 Web → 同步服务目录 → 健康检查。
# 用法：
#   ./release.sh                 # 完整流程（默认 macOS 本机路径）
#   ./release.sh --no-sync       # 只测试 + 导出（CI 用，不碰本机服务目录/健康检查）
#   ./release.sh --tests-only    # 只跑 4 套无头测试
# 环境变量：
#   GODOT_BIN   Godot 4.8 可执行文件（默认 macOS 路径；CI 传 linux 二进制）
#   WEB_DIR     Web 服务目录（默认 ~/Library/Application Support/cell-defense-web）
#   LOCAL_URL   本机健康检查地址（默认 http://127.0.0.1:8090/index.html）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
GODOT_BIN="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
WEB_DIR="${WEB_DIR:-$HOME/Library/Application Support/cell-defense-web}"
LOCAL_URL="${LOCAL_URL:-http://127.0.0.1:8090/index.html}"
NGROK_API="${NGROK_API:-http://127.0.0.1:4041/api/tunnels}"

TESTS_ONLY=0
NO_SYNC=0
for arg in "$@"; do
	case "$arg" in
		--tests-only) TESTS_ONLY=1 ;;
		--no-sync) NO_SYNC=1 ;;
		-h|--help) sed -n '2,13p' "$0"; exit 0 ;;
		*) echo "未知参数: $arg" >&2; exit 2 ;;
	esac
done

if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "[release] 找不到 Godot: ${GODOT_BIN}（可用 GODOT_BIN 覆盖）" >&2
	exit 1
fi

# ── 1. 4 套无头测试（退出码 + 输出关键字双重校验，防止测试脚本失败仍 quit(0)）──
run_test() {
	local name="$1" pattern="$2" out rc
	echo "[release] 测试 test_${name}.gd ..."
	set +e
	out="$("$GODOT_BIN" --headless --path "$ROOT" --script "res://tests/test_${name}.gd" 2>&1)"
	rc=$?
	set -e
	echo "$out" | tail -3
	if [ "$rc" -ne 0 ] || ! echo "$out" | grep -qE "$pattern"; then
		echo "[release] ✗ test_${name}.gd 失败（退出码 ${rc}，期望输出匹配 /$pattern/）" >&2
		echo "$out" | grep -E "FAIL|fails=[1-9]|failed" | head -20 >&2 || true
		exit 1
	fi
	echo "[release] ✓ test_${name}.gd"
}
run_test game 'SUMMARY: [0-9]+ passed, 0 failed'
run_test ui 'FAIL=0'
run_test renderer 'fails=0'
run_test audio 'FAIL 0'
run_test showcase 'FAIL=0'
echo "[release] 检查中文字体覆盖率 ..."
python3 "$ROOT/tests/check_font_coverage.py"
echo "[release] 检查单向分层架构与体量上限 ..."
python3 "$ROOT/tests/check_architecture.py" --strict
if [ "$TESTS_ONLY" -eq 1 ]; then
	echo "[release] 测试全部通过（--tests-only）"
	exit 0
fi

# ── 2. 导入资源 + 导出 Web ──────────────────────────────
echo "[release] import ..."
"$GODOT_BIN" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
echo "[release] export Web -> build/index.html ..."
mkdir -p "$ROOT/build"
"$GODOT_BIN" --headless --path "$ROOT" --export-release "Web" "$ROOT/build/index.html"
if [ ! -f "$ROOT/build/index.html" ] || [ ! -f "$ROOT/build/index.pck" ]; then
	echo "[release] ✗ 导出失败：build/index.html 或 build/index.pck 不存在" >&2
	exit 1
fi

if [ "$NO_SYNC" -eq 1 ]; then
	echo "[release] 导出完成（--no-sync，跳过同步与健康检查）"
	exit 0
fi

# ── 3. 同步到 Web 服务目录（保留 ngrok.yml 等 *.yml）─────
if [ ! -d "$WEB_DIR" ]; then
	echo "[release] 服务目录不存在: ${WEB_DIR}（用 WEB_DIR 指定）" >&2
	exit 1
fi
rsync -a --delete --exclude 'ngrok.yml' --exclude '*.yml' "$ROOT/build/" "$WEB_DIR/"
echo "[release] 已同步 build/ -> ${WEB_DIR}（保留 ngrok.yml）"

# ── 4. 健康检查 ────────────────────────────────────────
code="$(curl -s -o /dev/null -w '%{http_code}' "$LOCAL_URL" || true)"
if [ "$code" != "200" ]; then
	echo "[release] ✗ 本机服务健康检查失败：$LOCAL_URL 返回 $code" >&2
	exit 1
fi
echo "[release] ✓ 本机 $LOCAL_URL 200"
if command -v curl >/dev/null 2>&1; then
	public_url="$(curl -s --max-time 3 "$NGROK_API" 2>/dev/null | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin)
    print(d["tunnels"][0]["public_url"])
except Exception:
    pass' 2>/dev/null || true)"
	if [ -n "$public_url" ]; then
		# 本机到 ngrok 边缘的 TLS 偶发抖动，重试 3 次，任意一次 200 即通过
		pcode="000"
		for _try in 1 2 3; do
			pcode="$(curl -s -L -o /dev/null -w '%{http_code}' --max-time 20 -H 'ngrok-skip-browser-warning: 1' "$public_url/index.html" || true)"
			[ "$pcode" = "200" ] && break
			sleep 1
		done
		echo "[release] 公网 $public_url/index.html -> $pcode"
		[ "$pcode" = "200" ] || echo "[release] ! 公网返回 ${pcode}（ngrok/隧道/本机网络可能需检查）" >&2
	else
		echo "[release] ! 未读到 ngrok 隧道（${NGROK_API}），跳过公网检查" >&2
	fi
fi
echo "[release] 全部完成"
