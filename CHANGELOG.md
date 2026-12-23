# 更新日志（CHANGELOG）

记录《细胞阵地》各版本核心里程碑与本地待发变更。当前线上最新正式版本为 **`v15.0`**；新改动统一在本地分支 `dev/local-polish` 攒批验证，攒够后再统一合入 `main` 发布。

---

## [Unreleased] — 本地分支 `dev/local-polish`

### 架构重构（Phase 0 ~ Phase 4）
- **渲染层模块化**：`scripts/renderer.gd`（7,125 → 630 行门面）拆分为 `scripts/render/` 下 10 个职责单一子模块（`batch_canvas` / `asset_cache` / `map_layer` / `preview_layer` / `tower_layer` / `enemy_layer` / `unit_fallback` / `fx_events` / `fx_layer` / `overlay_layer`），零性能/DrawCall 回退。
- **界面层模块化**：`scripts/ui.gd`（4,936 → 936 行门面）拆分为 `scripts/ui/` 下 5 个视图模块（`menu_view` / `hud_view` / `panel_view` / `overlay_view` / `codex_view`）。
- **玩法核心模块化**：`scripts/game.gd`（2,170 → 700 行门面）拆分为 `scripts/core/` 下 4 个无渲染子模块（`pathfinding` / `combat` / `wave_director` / `save_store`）。
- **静态配置模块化**：`scripts/data.gd`（1,120 → 226 行门面）拆分为 `scripts/data/` 下 4 张领域配置表（`towers` / `enemies` / `maps` / `waves`）。
- **工程护栏与文档体系**：
  - `tests/check_font_coverage.py` 升级为递归扫描 `scripts/**/*.gd`；
  - 新增 `tests/check_architecture.py`（单向分层依赖 + 1,500 行体量上限）并接入 `release.sh --tests-only`；
  - 新增 `ARCHITECTURE.md`、`docs/CONTRACTS.md`、`CHANGELOG.md` 并同步更新 `README.md`。

### Bug 修复
- **寻路预览一致性**：`game.gd` 抽取统一流场步进追踪接口 `preview_route_path()`，彻底消除等长最短路平手时「路线不变」却画出假改道虚线的问题。
- **翻转障碍物隐身修复**：修复 `scripts/render/batch_canvas.gd` 中 `quad()` / `quad_cs()` 使用 `hx <= 0.01` 而非 `absf(hx) <= 0.01` 导致骨髓禁区等水平镜像障碍物只剩阴影的问题，并补充回归断言。
- **UI 生命周期回归守卫**：修复重构中 `ui.gd` 漏转发 `_draw()` 的问题，在 `tests/test_ui.gd` 新增宿主 Control 生命周期回调断言。

---

## [v15.0] — 首页极简重设计（tag `v15.0` · `77d48f2`）
- 首页重构为 **极简电影主屏 + 单图轮播备战弹窗**：主屏仅留居中大标题、「开始防御」与对齐的「演武场 [G] / 免疫手册 [H]」，彻底消除信息过载。
- 点击「开始防御」弹出玻璃备战窗，单张大图轮播切换 4 张地图（支持 `← / →`、4 圆点、`Enter / Space` 出击、`Esc` / 右键关闭）与紧凑难度/模式选择。

## [v14.0] — 攻击特效、4 档首领、演武场与 PWA 打包（tag `v14.0` · `29754b4`）
- **全 12 分支独立攻击特效（v14）**：连发流光、激光光束、腐蚀池冒泡、毒雾云团、多跳链电、虚弱紫标、处决十字斩、穿刺射线、烈焰/冰霜锥形喷吐全面差异化呈现。
- **4 档差异化首领（v14b）**：第 6 / 12 / 16 / 20 波依次登场重盾超级细菌、增殖母体、空袭噬菌王、终极耐药体，各有独立光环配色、召唤编组与护盾再生 / 亡语裂解机制。
- **游戏内「特效演武场」（v14c）**：新增 `scripts/showcase.gd` 与 1,183 项测试，标题页按 `G` 可免对局慢放查看全 30 塔形态、9 病原体、4 档首领与 6 种变异。
- **专属游戏图标与 Web PWA 打包**：新增显微荧光专属图标（全端 PNG / ICO / ICNS）、深靛蓝 `#080E26` 启动加载页（消除进游戏白闪）与 Web PWA 清单/Service Worker。

## [v13.0] — 20 波完整战役与无尽平滑衔接（tag `v13.0` · `80165ab`）
- 普通模式由 12 波扩展至 20 波（第 6 / 12 / 16 / 20 波四档首领阶梯），无尽模式第 21 波起平滑承接终局强度并每 4 波循环首领。

## [v12] — 零画质损失无尽性能优化（`bf1129d`）
- 引入光环 O(1) 缓存、寻路状态缓存、程序化形状图集 GPU 顶点合批器与静态 Mesh 缓存，80 塔压测帧耗稳定在 ~6.7ms、合批 `flush=10`。

## [v10 ~ v11] — 中文字体零乱码门禁与界面减法（`2a31878` / `ef19a21`）
- 新增中文字体覆盖检查 `check_font_coverage.py`，精修全弹窗与按钮防溢出排版，清理波次预告/塔详情/结算页冗余信息。

## [v8 ~ v9] — Blender 3D 荧光精灵与 24 套分支进化形态（`c83c766` / `480b3aa`）
- 全套 21 个核心单位与场景物件升级为 Blender 3D 预渲染 6 帧循环动画精灵，并接入 Additive 加法发光层；v9 新增全 12 分支 Lv.2/Lv.3 共 24 套 3D 进化模型与 3D 放塔幽灵预览。

## [v5 ~ v7] — 显微荧光视觉、战术深化与复盘图鉴（`3dea090` / `16c4fbf` / `594f9ed`）
- 确立方向 A「显微荧光」玻璃霓虹设计语言（`ui_theme.gd`）；
- 新增单塔索敌优先级（最前/最硬/残血/对空）、连击倍率、伤害构成复盘、MVP 塔统计、免疫手册（`H`）与 35 音效 + Boss 变奏双轨音乐。

## [v3 ~ v4] — 核心原型、病原体变异与迷宫赏金（`f965a3d` / `43a830f`）
- 完成 26×11 八向流场迷宫塔防基础框架（4 图、6 塔 12 分支、9 敌、3 难度 + 无尽）、6 种病原体变异与绕行金币加成机制，并搭建 GitHub Pages 自动部署。
