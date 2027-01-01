# Mai Valley 文档总索引

[Android 测试包](../README.md#android-测试包) · 本地构建、覆盖安装与真机渲染限制。

[牧场与观鸟](pasture-and-birds.md) · 领养与繁育、归舍与托管、拍照快捷键、照片指认、远行观鸟、串门与实机验收。

[鸟类实拍参考](bird-model-references.md) · 23 种鸟的造型与动作。鹈鹕的隐藏互动见[观鸟场景](pasture-and-birds.md#在哪里等动作)。

> **三大项目技能（动手开发 / 审码 / 评估新想法前必读）**：  
> - [design-principles](../.agents/skills/design-principles/SKILL.md) — 全仓遵循的 **8 条真实设计铁律** 与历次开发/试玩高频踩坑红线  
> - [project-goals](../.agents/skills/project-goals/SKILL.md) — 全局与 9 大子系统 **当前实测值 / 目标值与零缺陷硬红线**  
> - [empirical-research](../.agents/skills/empirical-research/SKILL.md) — 双技能 10 问预检 + **`0.2–15 s` 最小规模隔离探针先行** 实证工作流
>
> **现行玩法与实现真相**：玩法规则见 [maivalley-gameplay.md](maivalley-gameplay.md)；视觉与交互基线见 [aesthetic-foundation.md](aesthetic-foundation.md)；现行系统规格与验收账本见 [phase_progress.md](phase_progress.md)；1.0 待补录基准与远期议题见 [TODO.md](TODO.md)。

---

## 一、现行核心文档

### 1. `docs/` 顶层现行文档（共 5 份，零重叠）

- [文档总索引与验证矩阵](README.md) — 全仓文档导航、契约门禁与分模块回归命令速查。
- [MaiValley 原创玩法决定](maivalley-gameplay.md) — 「屏幕外的陪伴者」、`1..8` 多角色自主生活/双联结伴与 `1..32` 自由建筑场所经营、全家园共享仓储、岛外游客、冷启动与 3 槽卡带选档、海岛/湖区地貌、联排与 1m 方块砌筑/透视屋顶/单击直入、3D 自由创菜、搭档小屋、公共海港、实时串门、UGC 棋牌桌游、同角色三态运行与 Markdown 角色档案。
- [美学与像素视觉规范](aesthetic-foundation.md) — 1.0 色彩令牌、逻辑 `uipx` 四档排版、结构反 Slop 减法、双层级像素图标、触感动效分级、`-28.5°` 面南舞台/凹腔壁厚/透视屋顶及 `Forward+` ↔ `gl_compatibility` 跨端等价契约。
- [实现进度与系统规格账本](phase_progress.md) — 对齐 `valley` 1.0 主线（`2026-12-30`）的子系统架构、配表/资产/脚本真实计数、家园营造、实时串门、公共海港、UGC 桌游、多角色 `IsleSave v9`、性能/分发实测基线与专项映射。
- [待办与远期议题](TODO.md) — 1.0 多设备高刷基准补录项与 Post-1.0 远期待拍板玩法议题。

### 2. 工程门禁与子系统专题文档

- [工程准则与门禁红线](../AGENTS.md) · [项目概览与启动参数](../README.md) — 跨会话工程规范、快速启动参数与按模块定位的回归矩阵。
- [网页版与 Cloudflare Pages 构建说明](../web/README.md) — Godot 4.7.2 WebGL2 单线程 v3 预压缩 `.gzp` + `DecompressionStream('gzip')` 流式加载、`mai-valley-idbfs` Web Locks 存档同步与 URL 参数覆盖。
- [公共海港与实时串门房间服（含 Homestead wire v1 协议）](../harbor-worker/README.md) — Cloudflare Workers + SQLite Durable Objects（`LobbyDO` / `RoomDO` / 休眠 WS / `/blob/:hash` + `/blobs/missing` / 权威桌游与串门 wire 协议）。
- [外部 AI 角色接入包说明](../tools/resident_agent/README.md) · [MCP 配置示例](../tools/resident_agent/mcp.example.json) — 网关、Python SDK、MCP `1.4.0`（支持 `clover` / `starter_uchi` / `both` / `res_*` 与 `MAIVALLEY_COMPANION_MODE=1`）与 WebSocket 中继。
- [MaiBot 1.x 伴随插件说明](../tools/maibot_plugin/maivalley_companion/README.md) — 免租约只读观察与受控短租约岛上行动桥接。
- [自定义精简 Godot 4.7.2 导出模板与桌面发版](../tools/godot_templates/README.md) — `custom.py` 裁剪审计表、GitHub Releases 桌面多架构与独立 `.pck` 增量更新包。
- [居民脚步与划水录音说明](../godot/assets/footsteps/README.md) — 15 组无损 `.fstep`（13 材质 + 水膜/拂叶）容器格式与 27 份 CC0 音源清单。

---

## 二、历史归档（`docs/archive/`，共 10 份，只读留存）

- [pre-v1-changelog-2026-12.md](archive/pre-v1-changelog-2026-12.md) — 2026-12-20 至 2026-12-29 期间的分轮审查修复流水、性能/分发优化过程表与逐提交记录。
- [multi-resident-plan.md](archive/multi-resident-plan.md) — 多角色独立操控与多住宅（Phase 1–5，`IsleSave v9`）分步改造方案归档。
- [island-building-spec.md](archive/island-building-spec.md) — 家园营造（岛建）批次 A–D 原始实现规格书归档。
- [homestead-visiting-spec.md](archive/homestead-visiting-spec.md) — 多人联机「前往他人家园（实时串门）」批次 V1–V4 原始实现规格书归档。
- [maivalley-v1-roadmap-and-architecture.md](archive/maivalley-v1-roadmap-and-architecture.md) — 2026-12-20 架构体检、Legacy V2 剥离、跨端渲染对齐与显存/性能压缩报告。
- [milestone_master_design.md](archive/milestone_master_design.md) — M0–M9 总体架构、D1–D13 决策与演进接缝。
- [m0-m9-baseline.md](archive/m0-m9-baseline.md) — 原 M0–M9 各阶段设计文档合并归档。
- [2026-12-18-prototype-audit.md](archive/2026-12-18-prototype-audit.md) — 2026-12-18 原型对照与「追踪一条鱼」实物守恒复用实验归档。
- [gameplay-foundation.md](archive/gameplay-foundation.md) · [gameplay-phase-1.md](archive/gameplay-phase-1.md) — 早期原型 Stage 1–8 设计记录（对应分支 `archive/custom-gameplay-stage8`）。

---

## 三、自动化验证矩阵

> 备注：`lint_valley_contracts.py` 现行共 **7 项**机械门禁（`M1`、`M2`、`M4` 含 `M4b`、`M5`、`M6`、`M7`、`M8`；旧 `M3` 与 Legacy V2 已物理清理）。全仓 `godot/tools/` 共 **131** 个 `.gd` 脚本，其中 **116 套** `*_check.gd`（`109` 套 `isle_*_check.gd` + `7` 套专项/压测检查）全部接入 `tools/build_all.sh --full`（无需 `--fixed-fps 60`）。实时串门 wire 协议见 [harbor-worker/README.md](../harbor-worker/README.md#homestead-wire-v1)，Web 交易持久化测试见 `tools/verify_home_visit_web.py`。

```sh
# 0. 一键跑契约门禁 + 核心回归 + 重新打包角色接入包（加 --full 跑全部 116 套检查）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./tools/build_all.sh

# 1. 全仓库机械契约门禁（7/7：M1 纯黑底线、M2 像素视口/字体/WebGL2 着色器、M4/M4b 资产与三端动词对齐、M5 UID/编译/34模块/禁词、M6 反Slop/排印/双层图标/零EASE_IN、M7 拓扑预算、M8 配表/零耐久/弹窗<=34/应用==16/Web原生API守卫）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/lint_valley_contracts.py --with-godot

# 2. Python / Node 单元测试与脚步声无损校验
python3 -m unittest tools/test_ws_relay_and_sdk.py tools/test_web_pages_chunk_cache.py tools/test_build_macos_app.py tools/test_build_desktop_release.py -v
python3 tools/pack_footsteps_zstd.py --verify
python3 -m unittest discover -s tools/maibot_plugin/maivalley_companion/tests -v
node tools/web_shell_check.cjs
# 海港与串门 Workers 后端（复制到 /tmp 临时目录并附带 tools/tabletop_parity_fixtures.json 与 godot/assets/tabletop/starter_tidebridge.json 执行，保持仓库零 node_modules / .wrangler）：
# npm run typecheck && npm test   # 8 文件 / 79 项测试

# 3. 核心专项回归示例（务必使用隔离 HOME 以免污染本地存档与 audio_settings.json）
TMP_HOME="$(mktemp -d)"
for t in \
  isle_v1_ha_cozy_polish_check isle_ui_text_truncation_check isle_thumb_cache_check \
  isle_multi_resident_phase1_check isle_multi_resident_phase2_check isle_multi_resident_phase3_check isle_multi_resident_phase4_check isle_multi_resident_phase5_check \
  isle_contiguous_buildings_check isle_voxel_blocks_check isle_procedural_cooking_check isle_title_screen_check mc_skin_import_check \
  isle_archipelago_reclamation_check isle_craftable_bridge_incline_check isle_outdoor_landscaping_craft_check isle_personal_yard_co_build_check \
  isle_home_visit_session_check isle_home_visit_snapshot_privacy_check isle_home_visit_permissions_check isle_home_visit_commerce_bulletin_check \
  isle_tabletop_core_check isle_tabletop_ui_and_harbor_check isle_tabletop_agent_check \
  isle_save_system_check isle_terrain_pregen_check isle_season_init_and_tree_prewarm_check \
  isle_lake_horizon_culling_check isle_boot_warmup_check isle_perf_smoke_check \
  desktop_pet_check isle_desktop_pet_mode_check isle_maibot_companion_check \
  isle_harbor_phase1_check isle_harbor_wave2a_social_econ_check isle_harbor_wave2b_multiplayer_check \
  isle_harbor_phase5_buildings_check isle_harbor_phase6_nye_photo_check \
  isle_web_runtime_check isle_ambient_soundscape_check isle_critter_pixel_clean_check isle_autonomy_pacing_check
do
  HOME="$TMP_HOME" XDG_DATA_HOME="$TMP_HOME/d" XDG_CONFIG_HOME="$TMP_HOME/c" XDG_CACHE_HOME="$TMP_HOME/k" \
    /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path godot -s "tools/${t}.gd" -- --no-resident-gateway
done
rm -rf "$TMP_HOME"

# 4. 外部 AI 居民网关、MaiBot 伴随、公共海港/UGC 桌游/实时串门多进程联机与 WebGL2 Pages 构建
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/verify_isle_agent.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/verify_isle_m4_sdk.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/verify_agent_overhaul_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/verify_maibot_companion_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/verify_harbor_multiplayer_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/verify_tabletop_harbor_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 tools/verify_home_visit_multiplayer_e2e.py
python3 tools/build_web_pages.py
```
