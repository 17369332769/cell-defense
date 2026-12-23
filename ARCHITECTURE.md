# 《细胞阵地》代码架构说明（ARCHITECTURE）

> **文档导航**：项目介绍见 [`README.md`](README.md) · 本文为工程分层与模块地图 · 跨层事件/存档/素材契约见 [`docs/CONTRACTS.md`](docs/CONTRACTS.md) · 版本历史见 [`CHANGELOG.md`](CHANGELOG.md)。

本工程采用**严格单向分层 + 门面组合（Facade）**的模块化架构，确保在持续扩充地图、防御塔、病原体、主动技能或新模式时，各层职责清晰、单个文件体积可控、多人 / 多 Agent 可零冲突并行开发。

---

## 1. 分层依赖红线

```text
main.gd（场景入口 / 帧驱动 / 键鼠分发）
  ├── scripts/core/*   ← scripts/game.gd（纯玩法逻辑，零渲染/UI 依赖）
  ├── scripts/render/* ← scripts/renderer.gd（只读渲染与 GPU 合批）
  ├── scripts/ui/*     ← scripts/ui.gd（界面视图与交互）
  ├── scripts/audio.gd（事件音效与双轨 BGM）
  └── scripts/showcase.gd（特效演武场，只消费 core + render）
            │
            ▼（全部单向依赖）
  scripts/data/*       ← scripts/data.gd（静态配置表与纯公式）
  scripts/ui_theme.gd  （显微荧光设计令牌与共享绘制原语）
```

**自动化架构守卫**：`python3 tests/check_architecture.py --strict`（已接入 `./release.sh --tests-only` 与 CI）：
- 禁止 `data/` 依赖任何上层脚本或反向依赖 `data.gd`；
- 禁止 `core/` 依赖 `render/`、`ui/`、`audio.gd`、`showcase.gd`；
- 禁止 `render/` 依赖 `ui/`、`audio.gd`、`showcase.gd`、`game.gd`；
- 禁止 `ui/` 依赖 `render/`、`audio.gd`、`showcase.gd`；
- 单文件体积上限 **1,500 行**（新增/重构模块均需遵守，防止再次膨胀）。

---

## 2. 目录与模块职责

### 2.1 配置数据层：`scripts/data.gd` + `scripts/data/`
`scripts/data.gd`（~226 行）作为聚合门面透传全部 `Data.*` 常量与公式，业务侧无需关心子表拆分：
- `scripts/data/towers.gd`：防御塔定义、12 条进化分支、索敌优先级表与属性公式
- `scripts/data/enemies.gd`：9 种病原体、4 档 Boss 变体、6 种波次变异与图鉴文案
- `scripts/data/maps.gd`：4 张战场地图、3 档难度、2 种模式与格网阻挡判定
- `scripts/data/waves.gd`：20 波编排、无尽模式缩放与变异分配规则

### 2.2 玩法核心层：`scripts/game.gd` + `scripts/core/`
`scripts/game.gd`（~700 行）持有全局对局状态与 `event` / `sfx` 信号，核心逻辑委托给 4 个无渲染 `RefCounted` 子模块：
- `scripts/core/pathfinding.gd`：八向流场 Dijkstra、路线追踪、可达性检查、放塔/拆塔预览指标与路线（**唯一寻路真相**）
- `scripts/core/combat.gd`：光环缓存、索敌优先级、开火分派、护盾/处决/DoT/伤害结算、MVP 塔统计
- `scripts/core/wave_director.gd`：敌人沿流场移动、刷怪队列、分裂召唤、Boss 变体技能、呼波/无尽衔接、波次日志与结算
- `scripts/core/save_store.gd`：最高分 JSON 持久化与查询

### 2.3 渲染层：`scripts/renderer.gd` + `scripts/render/`
`scripts/renderer.gd`（~630 行）只做帧推进、分层绘制调度与对外兼容门面，具体渲染拆为 10 个子模块：
- `scripts/render/batch_canvas.gd`：程序化形状图集 + GPU 四边形顶点合批器
- `scripts/render/asset_cache.gd`：精灵图与贴图资源缓存
- `scripts/render/map_layer.gd`：战场背景、流场路径、起终点与障碍物渲染
- `scripts/render/preview_layer.gd`：建塔/拆塔预览、范围圈、路线虚线与提示胶囊
- `scripts/render/tower_layer.gd`：防御塔精灵、光环连线、索敌角标与 MVP 皇冠
- `scripts/render/enemy_layer.gd`：病原体、4 档 Boss 光环、变异徽记与血条/护盾
- `scripts/render/unit_fallback.gd`：缺失贴图时的程序化矢量兜底绘制
- `scripts/render/fx_events.gd`：战斗事件到特效池（粒子/波纹/光束/飘字/震屏）的分发器
- `scripts/render/fx_layer.gd`：12 分支攻击光束/扇面/链电/腐蚀池、粒子与飘字绘制
- `scripts/render/overlay_layer.gd`：暗角、边框光晕、叠加发光层、Boss 氛围与过场遮罩

### 2.4 界面交互层：`scripts/ui.gd` + `scripts/ui/` + `scripts/ui_theme.gd`
`scripts/ui.gd`（~933 行）提供设计令牌封装、公共文字/玻璃面板原语、几何热区与对外门面，界面拆为 5 个视图模块：
- `scripts/ui/menu_view.gd`：极简主屏、单图轮播备战弹窗与主输入/渲染路由
- `scripts/ui/hud_view.gd`：顶栏信息、快捷键浮标、连击胶囊与底部建塔栏
- `scripts/ui/panel_view.gd`：选塔检视面板、升级/分支对比、出售与索敌切换
- `scripts/ui/overlay_view.gd`：暂停设置（音量滑块）、战报结算（波次曲线/伤害构成）、波次预告横幅、Boss 警报与新手引导
- `scripts/ui/codex_view.gd`：免疫手册 3 页签视图

### 2.5 音频与演武场
- `scripts/audio.gd`：35 种程序化音效 + 常规/Boss 双轨交叉淡入淡出 BGM
- `scripts/showcase.gd`：内置特效演武场（4 展区独立沙盒，复用 `game` + `renderer`）

---

## 3. 未来扩内容标准清单（How-To）

| 要新增的内容 | 只需修改/新增这些文件 |
|---|---|
| **新增一张战场地图** | `scripts/data/maps.gd` + `assets/art/maps/` +（可选）`scripts/render/map_layer.gd` 地图专属装饰 |
| **新增一座防御塔 / 新分支** | `scripts/data/towers.gd` + `scripts/core/combat.gd`（若含新攻击机制）+ `scripts/render/fx_layer.gd` + `assets/art/towers/` |
| **新增一种病原体 / 新 Boss** | `scripts/data/enemies.gd` + `scripts/data/waves.gd` + `scripts/core/wave_director.gd`（若含新技能）+ `scripts/render/enemy_layer.gd` |
| **新增局内主动技能（如 Q/E）** | `scripts/core/skills.gd`（新模块，挂到 `game.gd`）+ `scripts/render/fx_events.gd`/`fx_layer.gd` + `scripts/ui/hud_view.gd` 技能槽 + `main.gd` 快捷键 |
| **新增独立界面（科技树/商店/成就）** | 新建 `scripts/ui/<feature>_view.gd`，在 `scripts/ui.gd` 注册即可，无需膨胀旧视图 |

---

## 4. 本地自测命令

```bash
# 全 5 套无头测试 + 递归中文字体覆盖 + 架构分层守卫
GODOT_BIN=/opt/homebrew/bin/godot ./release.sh --tests-only

# 单独校验分层依赖与单文件体量
python3 tests/check_architecture.py --strict

# 单独校验全目录中文字形覆盖
python3 tests/check_font_coverage.py
```
