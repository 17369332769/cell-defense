# 《细胞阵地》跨层契约参考（CONTRACTS）

> **用途**：记录 `core` / `render` / `ui` / `audio` / `assets` 之间必须严格遵守的接口与数据格式。新增功能或派发 Agent 协作时，**以本文件与对应源码为唯一契约**，避免猜字段名或破坏兼容性。

---

## 1. 核心事件总线契约（`game.event`）

`scripts/game.gd` 声明信号 `signal event(kind: String, data: Dictionary)`，由 `main.gd` 转发给 `renderer.on_event(kind, data)` 与 `ui.on_event(kind, data)`（渲染层与 UI 层**禁止反向修改** `game` 状态，仅做视觉反馈）。

| `kind` | 触发位置 | `data` 负载字段 | 消费方 |
|---|---|---|---|
| `restart` | `game.gd`（开局/重开/返主屏） | `{}` | 渲染器清特效池、UI 清横幅/反馈 |
| `wave_start` | `core/wave_director.gd` | `{"wave": int, "mutation": String}` | 渲染器、UI 切波状态 |
| `wave_clear` | `game.gd` | `{"wave": int, "bonus": int}` | 渲染器飘字/粒子 |
| `early_bonus` | `core/wave_director.gd` | `{"amount": int}` | 渲染器提前呼波金币飘字 |
| `won` / `lost` | `game.gd` / `wave_director.gd` | `{}` | 渲染器胜利/失败演出 |
| `place` | `game.gd` | `{"pos": Vector2, "type": String}` | 渲染器落塔光环与粒子 |
| `upgrade` | `game.gd` | `{"pos": Vector2, "type": String, "level": int, "branch": String}` | 渲染器升级爆发波纹 |
| `sell` | `game.gd` | `{"pos": Vector2, "type": String, "refund": int}` | 渲染器出售粒子与返金飘字 |
| `target_mode` | `game.gd` | `{"pos": Vector2, "mode": String}` | 渲染器切索敌提示飘字 |
| `shot` | `core/combat.gd` | `{"type", "branch", "shape", "from": Vector2, "targets": Array, "color": Color, "burst": int, ...extra}` | 渲染器 12 分支攻击光束/锥形/链电 |
| `splash` | `core/combat.gd` | `{"pos": Vector2, "radius": float, "color": Color, "branch": String}` | 渲染器范围爆炸/毒雾/酸池波纹 |
| `hit` | `core/combat.gd` | `{"pos": Vector2, "amount": float, "color": Color, "heavy": bool, "execute": bool}` | 渲染器受击粒子/重击震屏/处决闪光 |
| `shield_break` | `core/combat.gd` | `{"pos": Vector2}` | 渲染器破盾蓝环与碎片 |
| `kill` | `core/combat.gd` | `{"pos": Vector2, "kind": String, "reward": int, "gold": int, "combo": int, "combo_mult": float, "variant": String}` | 渲染器击杀爆炸、金币飘字、Boss 变体击破播报 |
| `combo_milestone` | `core/combat.gd` | `{"combo": int, "mult": float, "pos": Vector2}` | 渲染器连击里程碑光环与横幅飘字 |
| `split` | `core/combat.gd` | `{"pos": Vector2, "kind": String}` | 渲染器分裂菌裂解粒子 |
| `leak` | `core/wave_director.gd` | `{"pos": Vector2, "kind": String, "leak": int}` | 渲染器器官受击红闪与震屏 |
| `boss_spawn` | `core/wave_director.gd` | `{"pos": Vector2, "id": int, "variant": String, "name": String}` | 渲染器变体登场冲击波、UI Boss 警报横幅 |
| `boss_skill` | `wave_director.gd` / `combat.gd` | `{"skill": "summon"\|"enrage"\|"shield_pulse"\|"death_burst", "pos": Vector2, "variant": String, ...}` | 渲染器对应技能波纹、护盾回复数字或裂解爆发 |

> **兼容约定**：消费者读取 `data` 字段时必须使用 `data.get("key", default)`，容忍缺省/旧版调用与空字典（回归测试会专门投喂脏数据）。

---

## 2. 音频信号契约（`game.sfx`）

- `game.gd` 声明 `signal sfx(sound_name: String)`，`main.gd` 直连 `audio.play(sound_name)`；
- 音频文件全部位于 `audio/*.wav`（37 个音效 + `music.wav` + `music_boss.wav`，共 39 个），全部为 22050 Hz / 16-bit / 单声道 PCM WAV，由 `python3 tests/gen_audio.py` 确定性生成；
- 两首 BGM 均为 40 秒无缝循环（A/B 双乐句、同调同拍，便于双轨交叉淡化）：`music.wav` 为常规轨；`music_boss.wav` 为 Boss 高压变体，额外叠加底鼓重拍、噪声军鼓/踩镲切分，B 段再加密脉冲贝斯并叠加三全音持续张力铺底；
- 网页版（`OS.has_feature("web")`）受浏览器自动播放策略限制，`audio.gd` 在 `_ready` 只装载不起播两轨 BGM，由首个用户手势（`_input` 捕获按键/鼠标/触摸/手柄按下 → `notify_user_gesture()`）再起播；桌面端行为不变；
- 缺失音频文件时 `audio.gd` 必须安全返回 `null` 而不报错。

---

## 3. 本地持久化存档契约（`user://`）

所有存档读写均允许在测试中通过路径字段重定向，且当宿主绑定 `game == null` 时不触碰磁盘：

| 路径 | 负责模块 | 格式与结构 |
|---|---|---|
| `user://highscores.json` | `scripts/core/save_store.gd`（可被 `game.highscores_path` 覆盖） | JSON 字典，键为 `"<map_id>|<difficulty_key>|<mode>"`，值为 `{"score": int, "wave": int, "stars": int}` |
| `user://audio_settings.json` | `scripts/audio.gd`（常量 `Data.AUDIO_SETTINGS_PATH`） | JSON 字典，`{"music_volume": float, "sfx_volume": float, "muted": bool}`（音量 0.0 ~ 1.0）；`toggle_mute()` 切换后即时写入，`load_settings()` 恢复静音态（Master bus 静音 + 两轨暂停，`_ready` 时不自动起播）；缺文件/缺键/损坏 JSON 时安全回退默认值（音量 1.0、未静音） |
| `user://tutorial.cfg` | `scripts/ui.gd` / `scripts/ui/overlay_view.gd`（可被 `ui.tutorial_path` 覆盖） | ConfigFile，记录新手三步引导是否完成/跳过 |

---

## 4. 视觉与 3D 精灵素材契约（`assets/art/`）

全部纹理必须通过 `Data.UI_THEME`（`scripts/ui_theme.gd`）安全加载，**禁止在业务脚本中直接 `preload` 贴图文件**；文件缺失或无 `.godot` 导入缓存时必须返回 `null` 并走程序化兜底绘制。

| 素材类别 | 路径约定 | 查询入口 | 帧数与回退规则 |
|---|---|---|---|
| 防御塔基础 6 帧序列图 | `assets/art/towers/<type>_sheet.png` | `UITheme.tower_sheet_art(type)` | 横向方形拼接（默认 6 帧，按 `width / height` 自动推断） |
| 防御塔分支进化 6 帧图 | `assets/art/towers/evo/<type>_<branch>_lv<2\|3>_sheet.png` | `UITheme.tower_evo_sheet_art(type, branch, lv)` | Lv.3 缺失→回退 Lv.2→回退基础 `tower_sheet_art`→回退静态图 |
| 病原体 6 帧序列图 | `assets/art/enemies/<kind>_sheet.png` | `UITheme.enemy_sheet_art(kind)` | 横向方形拼接，缺失回退 `enemy_art(kind)` 再回退矢量兜底 |
| 场景道具与障碍 | `assets/art/props/<key>.png` / `<key>_sheet.png` | `UITheme.prop_art(key)` / `prop_sheet_art(key)` | 障碍支持负半宽水平翻转（`batch_canvas.gd` 须用 `absf(hx)` 判零） |
| 战场背景与标题背景 | `assets/art/maps/bg_<map_id>.jpg` / `title_bg.jpg` | `UITheme.map_bg_art(id)` / `title_bg_art()` | 缺失回退深蓝荧光程序化渐变 |
| 加法发光贴图 | `assets/art/fx/{glow_soft,ring_soft,noise_cloud}.png` | `UITheme.fx_art(name)` | 供 `AddGlowLayer` 与毒雾/酸池使用 |

---

## 5. 坐标、视口与 Godot 节点生命周期契约

1. **标准逻辑分辨率**：`Data.VIEW_SIZE = Vector2(1152, 648)`；
   - 顶栏 `0 ~ 56`（`TOP_BAR_HEIGHT = 56.0`）
   - 战场可视区 `56 ~ 560`（格网 26×11，每格 44×44，`FIELD_ORIGIN = Vector2(4.0, 66.0)`）
   - 底部建造栏 `560 ~ 648`（`BUILD_BAR_HEIGHT = 88.0`）
2. **门面节点回调铁律**：凡是把实现拆分给 `RefCounted` 子模块的 `Node` / `Control` / `Node2D`（如 `scripts/ui.gd`、`scripts/renderer.gd`），**必须在宿主脚本自身保留 Godot 引擎生命周期回调**（`_ready`、`_process`、`_input`、`_draw`）并转发给子模块，且在 `_init()` 中完成子模块实例化（以兼容无头测试直接调用及子类继承如 `HoverUI extends "res://scripts/ui.gd"`）。
3. **寻路单一真相**：`renderer/preview_layer.gd` 预览放塔/拆塔路线必须优先调用 `game.preview_route_path()` 与 `game.preview_route_stats()`，不得维护另一套不同步的寻路规则。

---

## 6. 质量门禁（提交与发布前必过）

| 门禁 | 命令 | 通过标准 |
|---|---|---|
| 全 5 套无头测试（`test_game` / `test_ui` / `test_renderer` / `test_audio` / `test_showcase`） | `GODOT_BIN=/opt/homebrew/bin/godot ./release.sh --tests-only` | 5 套全部 `0 failed` / `0 SCRIPT ERROR` |
| 递归中文字体覆盖 | `python3 tests/check_font_coverage.py` | 扫描 `scripts/**/*.gd` 全部中文字面量 100% 命中 `NotoSansSC.otf`（当前 cmap 覆盖 4132 字形） |
| 单向分层架构守卫 | `python3 tests/check_architecture.py --strict` | 0 跨层逆向依赖，非豁免业务脚本全部 ≤ 1,500 行 |
| 文档口径漂移守卫（只读，手动运行） | `python3 tests/check_docs_drift.py` | README / CONTRACTS / release.sh / ci.yml 中的 WAV 数（39）、音效数（37）、BGM 时长（40 秒）、`audio_settings.json` 字段、测试套数（5）、字形数（4132）与磁盘/代码实际一致 |
| 实机视觉验收 | 改动渲染或 UI 时用 `godot --path . --script <capture.gd>` 拍图 | 真实窗口 0 报错、无遮挡/缺层/错位 |
