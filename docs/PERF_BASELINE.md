# 性能基线（PERF_BASELINE）

> 用途：记录无头回归测试中的渲染性能实测值，供后续优化对比是否回退。
> 数据全部来自真实命令输出，未做二次修饰。

## 基线 1（v19.2）

- **日期**：2026-12-26
- **基线提交**：`bcc7ddd`（main，v19.2 极简悬浮 HUD）
- **机器**：Apple M1 Pro · 32 GB · macOS 27.2（26B123）
- **Godot**：`4.8.stable.official.6b1d9928d`（`/opt/homebrew/bin/godot`）

### 1. 全套门禁耗时

```sh
/usr/bin/time -p env GODOT_BIN=/opt/homebrew/bin/godot ./release.sh --tests-only
```

| 套件 | 通过数 | 结果 |
|---|---|---|
| `test_game.gd` | `SUMMARY: 2077 passed, 0 failed` | 通过 |
| `test_ui.gd` | `PASS=2426 FAIL=0` | 通过 |
| `test_renderer.gd` | `PASS frames=270 fails=0` | 通过 |
| `test_audio.gd` | `PASS 195, FAIL 0` | 通过 |
| `test_showcase.gd` | `PASS=1183 FAIL=0` | 通过 |
| 字体覆盖 | `4132 glyphs` 全覆盖 | 通过 |
| 分层架构 | 33 个脚本 / 21871 行，0 违规 | 通过 |

- 总耗时：`real 35.55s` / `user 16.74s` / `sys 0.99s`
- 文档口径漂移守卫：`python3 tests/check_docs_drift.py`，19 项校验，`real ~0.05s`（只读、不启动 Godot，未接入 `release.sh`）

### 2. 渲染性能（`TEST_RENDERER_VERBOSE=1`）

```sh
TEST_RENDERER_VERBOSE=1 /opt/homebrew/bin/godot --headless --path . --script res://tests/test_renderer.gd
```

| 指标 | 实测值 | 测试阈值/说明 |
|---|---|---|
| 全局 `perf avg_ms` | **8.21 ms** | 265 个采样帧（整场测试所有帧求和求均值） |
| 全局 `perf max_ms` | **68.05 ms** | 单帧峰值（含无头首帧/GC 抖动；另见 `slow frame=257 ms=66.44`） |
| `perf samples` | 265 | 采样帧数 |
| `v12 80-tower` avg | **8.11 ms** | 23 帧采样，80 塔 + 10 光环；门槛 `avg <= 9.5 ms`（`test_renderer.gd:2506`），并打印 trimmed 7.78 ms |
| `v12b` 合批 flush / quads / meshes | **6 / 479 / 12** | 门槛 flush 3~9、quads ≥ 250、mesh 池 ≤ 18 |
| `v14` 64 光束密集 flush / quads / beams / normal_flush | **8 / 2208 / 64 / 8** | 门槛 flush 1~10 |
| `v14b` 4 档 Boss flush / quads | **6 / 479** | bosses=5 |
| `visual` 80 塔 + 64 光束 flush / quads / add_draws | **8 / 2634 / 237** | 门槛 flush 1~10、add_draws ≥ 20 |

- 测试结果：`PASS frames=270 fails=0`（退出码 0）
- 备注：`slow frame` 日志中多为无头模式下偶发 9~35 ms 单帧；`max_ms` 受单次 66~68 ms 尖峰拉高，与长稳平均（8.1~8.2 ms）差异明显，对比基线时优先看 `avg_ms` 与 flush/quads 数。
