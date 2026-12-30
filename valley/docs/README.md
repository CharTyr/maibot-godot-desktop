# Mai Valley 文档总索引

> **当前玩法设计**见 [MaiValley 原创玩法决定](maivalley-gameplay.md)；[待讨论的玩法](maivalley-open-questions.md) 记录未拍板远期议题；[待办](TODO.md) 记录 1.0 收尾与后续跟踪项。
>
> **现行实现与详细规格**见 [phase_progress.md](phase_progress.md)（对齐 `valley` 1.0 主线：`IsleSave v9` 多角色与多住宅全栈、联排建筑与 1m 方块砌筑、3D 转盘自由创菜、体素角色皮肤 PNG 直导、复古主界面与卡带选档、家园营造 A–D、实时串门 V1–V4、公共海港 Phase 1–6、UGC 棋牌桌游、官方同局桌宠/MaiBot 伴随及 WebGL2 分片构建）。**网页版部署**见 [web/README.md](../web/README.md)；**外部 Agent 接入**见 [tools/resident_agent/README.md](../tools/resident_agent/README.md)；**MaiBot 伴随插件**见 [tools/maibot_plugin/maivalley_companion/README.md](../tools/maibot_plugin/maivalley_companion/README.md)；**海港与串门房间服**见 [harbor-worker/README.md](../harbor-worker/README.md)。

## 一、现行文档（`valley/docs/` 顶层共 8 份）

- [未接入 Agent 时的日常](phase_progress.md#主角的自主生活) 介绍短活动、进食与休息、日程间隔和接管规则。
- [工程准则与门禁红线](../AGENTS.md) — 跨会话必须遵守的设计、交互、渲染、音景、动效、文案、存档与验证规范。
- [美学与像素视觉规范](aesthetic-foundation.md) — 1.0 色彩、千禧掌机 UI、图标、动效与 HD-2D 场景视觉基线。
- [MaiValley 原创玩法决定](maivalley-gameplay.md) — 「屏幕外的陪伴者」、多角色与多住宅、海岛/湖区、公共海港（Phase 1–6）、实时串门（V1–V4）、UGC 棋牌桌游盒、联排与 1m 方块砌筑、自由创菜、住宅改建、搭档小屋与成长规则。
- [待讨论的玩法](maivalley-open-questions.md) — 角色主动分享/邀约、异地物种采集归属、离线异步快照参观等远期议题。
- [实现进度与规格账本](phase_progress.md) — 现行系统数值、多角色 v9、联排/砌筑、自由创菜、体素角色皮肤 PNG 导入、主界面/卡带选档、实时串门 V1–V4、公共海港 Phase 1–6、UGC 桌游、性能/分发实测与 M0–M9 摘要。
- [家园营造规格](island-building-spec.md) — 海岛与湖区各六种布局、造陆与施工记账、桥坡家具、户外桌面与栅栏、植物和庭院共建的数据契约。
- [待办](TODO.md) — 已完工里程碑索引及 1.0 实机/远期跟踪项。操作方式见[营造、1m 方块砌筑与个人庭院](maivalley-gameplay.md#营造1m-方块砌筑与个人庭院)，回归入口见[验收账本](phase_progress.md#家园营造)。
- [多人联机「前往他人家园（实时串门）」实现规格书](homestead-visiting-spec.md) — 已接入的实时开门迎客（共用海港通行证、8 位客人上限、任意可控居民出行、主人主角+搭档在场）、白名单公开家园快照分块、单客 `默认/协助/完全` 三档授权、搭档小屋孤品交易与前厅收购、家园桌游及广场公告栏留言规格。
- [网页版与 Cloudflare Pages 构建说明](../web/README.md) — Godot 4.7.2 WebGL2 单线程 v3 预压缩 gzip-9 `.gzp` + `DecompressionStream('gzip')` 构建（`< 25 MiB`、`/chunks/*` 1 年 `immutable`、两代保留）、定制精简模板自动优先回退、`IndexedDB` 存档流转与运行时 URL 参数覆盖。
- [定制精简 Godot 模板与 GitHub Releases 桌面分发](../tools/godot_templates/README.md) — `custom.py` 裁剪审计表、按需模板构建与 GitHub Releases 桌面多架构（macOS `arm64`/`x86_64`、Windows `x86_64`、独立 `.pck` 更新包）说明。
- [海港与串门房间服说明](../harbor-worker/README.md) — Cloudflare Workers + SQLite Durable Objects（`LobbyDO`/`RoomDO`/休眠 WS/`/blob/:hash` + `/blobs/missing`/弹性容量/`zone`/权威 UGC 桌游与实时串门）多人房间后端。
- [角色接入说明](../tools/resident_agent/README.md) · [MCP 配置示例](../tools/resident_agent/mcp.example.json) — 网关、SDK、MCP `1.4.0`（支持 `clover` / `starter_uchi` / `both` / 新增居民 `res_*` 与 `MAIVALLEY_COMPANION_MODE=1`）与 WebSocket 中继（被 `build_resident_agent.py` 直接打包）。
- [MaiBot 1.x 伴随插件说明](../tools/maibot_plugin/maivalley_companion/README.md) — 通过只读观察与受控短租约将 MaiBot 接入岛上实况与行动。
- [脚步与划水录音说明](../godot/assets/footsteps/README.md) — 15 个无损 `.fstep` 录音银行（13 材质 + 水膜/拂叶）的容器规范与 27 份 Freesound 来源。

## 已落地改造设计记录

- [多角色与独立操控（Phase 1–5 已合入主线、`IsleSave v9`）](plans/multi-resident.md) — 分步实现多角色切换操控、多 Agent 并行、多住宅合住与桌宠/MaiBot/海港/串门隔离的设计与验收记录。

## 二、历史归档（`valley/docs/archive/`）

- [milestone_master_design.md](archive/milestone_master_design.md) — M0–M9 总体架构、D1–D13 决策与演进接缝。
- [m0-m9-baseline.md](archive/m0-m9-baseline.md) — 原 M0–M9 阶段设计文档合并归档。
- [maivalley-v1-roadmap-and-architecture.md](archive/maivalley-v1-roadmap-and-architecture.md) — 2026-12-20 架构、跨端渲染、显存/性能压缩与 Agent 审计报告。
- [2026-12-18-prototype-audit.md](archive/2026-12-18-prototype-audit.md) — 2026-12-18 原型对照与复用实验合并归档（基准 `5a92550` / `306f9b1`）。
- [gameplay-foundation.md](archive/gameplay-foundation.md) · [gameplay-phase-1.md](archive/gameplay-phase-1.md) — 早期原型 Stage 1–8 设计记录（对应分支 `archive/custom-gameplay-stage8`）。

## 三、自动化验证矩阵

- [实时串门协议](../godot/home_visit_protocol.md) — 清单确认、限玩桌游、联动物件与断线对账；运行 `python3 valley/tools/verify_home_visit_multiplayer_e2e.py` 验证本地三实例，以及隔离访客强杀后的双房对账。
- [Web 交易持久化专项](../tools/verify_home_visit_web.py) — 隔离导出与 Chrome 关页重启，参数见[验证矩阵](../AGENTS.md#targeted-verification-matrix)。

> 备注：`character_validator.gd` 与旧 `M3` 契约门禁已于 `c65c4e6` 移除，Legacy V2 引擎/旧场景/旧导演守护进程已于 PR #3（`874c616`）物理清理；`lint_valley_contracts.py` 当前共 **7 项**门禁（`M1`、`M2`、`M4` 含 `M4b`、`M5`、`M6`、`M7`、`M8`）。`valley/tools/build_all.sh` 为现行一键验收与打包流水线。`isle_nintendo_pathfinding_check.gd` 与 `isle_m0_foundation_check.gd` 已改为 `dt` 驱动，无需再强制加 `--fixed-fps 60`。全仓现行共 **92 套** `isle_*_check.gd`（另含 6 套非 `isle_*` 专项检查，**98 套全部接入 `build_all.sh --full`**，以及 15 个联机驱动/辅助脚本，合计 `godot/tools/` 下 **113** 个 `.gd` 脚本）。

```sh
# 0. 一键跑契约门禁 + 核心回归 + 重新打包角色接入包（可加 --full 跑全量检查）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./valley/tools/build_all.sh

# 1. 全仓库机械契约门禁（7/7：M1 纯黑底线、M2 像素视口/字体与 WebGL2 着色器、M4/M4b 资产与 RPC/SDK/MCP 动词对齐、M5 UID/编译/模块/禁词、M6 UI 规范、M7 拓扑预算、M8 配表与弹窗/应用上限）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 2. Python 单元测试（WS 中继/SDK + Web 预压缩/分片缓存 + macOS/桌面发版 + MaiBot 伴随插件）与脚步声无损校验
python3 -m unittest valley/tools/test_ws_relay_and_sdk.py valley/tools/test_web_pages_chunk_cache.py valley/tools/test_build_macos_app.py valley/tools/test_build_desktop_release.py -v
python3 valley/tools/pack_footsteps_zstd.py --verify
python3 -m unittest discover -s valley/tools/maibot_plugin/maivalley_companion/tests -v
node valley/tools/web_shell_check.cjs
# 海港与串门 Workers 后端（在临时副本执行并附带 tools/tabletop_parity_fixtures.json 与 godot/assets/tabletop/starter_tidebridge.json，保持仓库无 node_modules / .wrangler）：
# npm run typecheck && npm test   # 8 文件 / 79 项测试

# 3. 核心专项回归示例（含 1.0 高可用/UI 零截断、多角色、联排/砌筑、自由创菜、主界面、岛建、串门、桌游、性能、桌宠、海港与 WebGL2）
for t in \
  isle_v1_ha_cozy_polish_check isle_ui_text_truncation_check isle_thumb_cache_check \
  isle_multi_resident_phase1_check isle_multi_resident_phase2_check isle_multi_resident_phase3_check isle_multi_resident_phase4_check isle_multi_resident_phase5_check \
  isle_contiguous_buildings_check isle_voxel_blocks_check isle_procedural_cooking_check isle_title_screen_check mc_skin_import_check \
  isle_archipelago_reclamation_check isle_craftable_bridge_incline_check isle_outdoor_landscaping_craft_check isle_personal_yard_co_build_check \
  isle_home_visit_session_check isle_home_visit_snapshot_privacy_check isle_home_visit_permissions_check isle_home_visit_commerce_bulletin_check \
  isle_terraform_stock_check isle_habitat_ecology_check isle_gateway_backpressure_check \
  isle_tabletop_core_check isle_tabletop_ui_and_harbor_check isle_tabletop_agent_check \
  isle_save_system_check isle_terrain_pregen_check isle_flora_and_save_cache_check isle_season_init_and_tree_prewarm_check \
  isle_lake_horizon_culling_check isle_boot_warmup_check isle_onboarding_3d_preview_check isle_perf_smoke_check \
  desktop_pet_check isle_desktop_pet_mode_check isle_maibot_companion_check \
  isle_mv03_camera_follow_check isle_m9_heritage_polish_check \
  isle_harbor_phase1_check isle_harbor_wave2a_social_econ_check isle_harbor_wave2b_multiplayer_check \
  isle_harbor_phase5_buildings_check isle_harbor_phase6_nye_photo_check \
  isle_free_wardrobe_dev_check isle_web_runtime_check isle_ambient_soundscape_check \
  isle_hud_phone_dblclick_r34_check isle_miles_and_scrollbar_ux_check isle_r34_gameplay_ecology_check \
  isle_p0_save_corruption_check isle_p0_security_and_ugc_check \
  isle_agent_handoff_check
do
  /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s "tools/${t}.gd" -- --no-resident-gateway
done

# 4. 外部 AI 居民网关（默认 19780 / WebSocket 中继 19781）、MCP、MaiBot 伴随、公共海港/UGC 桌游/实时串门多进程联机与 WebGL2 Pages 构建
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_agent.py              # 可加 --rendered 检查离屏 look
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_maibot_companion_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_harbor_multiplayer_e2e.py # 并发 Godot × 本地 Wrangler 全链路含跨年彩排
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_tabletop_harbor_e2e.py    # 3 Godot × 本地 Wrangler 桌游与二创赠礼全链路
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_home_visit_multiplayer_e2e.py # 3 Godot × 本地 Wrangler 实时串门全链路
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/record_harbor_multiplayer_qa.py  # Phase 5 实机 Metal Forward+ 多人视频 QA
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/record_harbor_phase6_nye_qa.py   # Phase 6 实机 Metal Forward+ 跨年零点视频 QA
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_m4_sdk.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_agent_overhaul_e2e.py
python3 valley/tools/build_web_pages.py                                                                      # Cloudflare Pages < 25 MiB 内容指纹分片构建
```
