# Mai Valley 文档总索引

> **当前玩法设计**见 [MaiValley 原创玩法决定](maivalley-gameplay.md)。[待讨论的玩法](maivalley-open-questions.md) 记录未拍板问题；[待办](TODO.md) 记录当前代码差异与清理项。
>
> **现行实现与详细规格**见 [acnh_phase_progress.md](acnh_phase_progress.md)（已同步至 `bf8a557`）。**外部 Agent 接入**见 [tools/resident_agent/README.md](../tools/resident_agent/README.md)。

## 一、现行文档（`valley/docs/` 顶层仅保留 5 份）

- [工程准则与门禁红线](../AGENTS.md) — 跨会话必须遵守的设计、交互、渲染、文案、存档与验证规范。
- [MaiValley 原创玩法决定](maivalley-gameplay.md) — 双人常驻、「屏幕外的陪伴者」、海岛/湖区、住宅改建、搭档小屋、档案与成长规则。
- [待讨论的玩法](maivalley-open-questions.md) — 两人相处、异地出行、公共广场（先做主角发言与 Agent 听见）与新手指南取舍。
- [实现进度与规格账本](acnh_phase_progress.md) — 现行系统数值、新开局、双人日常、主角自主生活、世界操作与表现（含 `c65c4e6`–`bf8a557`）以及性能/M0–M9 摘要。
- [待办](TODO.md) — 审计发现的缺陷、接口差异与清理项。
- [角色接入说明](../tools/resident_agent/README.md) · [MCP 配置示例](../tools/resident_agent/mcp.example.json) — 网关、SDK、MCP `1.4.0` 与 WebSocket 中继（被 `build_resident_agent.py` 直接打包）。
- [脚步与划水录音说明](../godot/assets/footsteps/README.md) — 15 个 CC0 1.0 WAV 银行（13 材质 + 水膜/拂叶）的切片规范与 27 份 Freesound 来源。

## 二、历史归档（`valley/docs/archive/`）

- [acnh_master_design.md](archive/acnh_master_design.md) — M0–M9 总体架构、D1–D13 决策与演进接缝。
- [acnh-m0-m9-baseline.md](archive/acnh-m0-m9-baseline.md) — 原 `acnh_phases/M0.md`–`M9.md` 合并归档。
- [maivalley-v1-roadmap-and-architecture.md](archive/maivalley-v1-roadmap-and-architecture.md) — 2026-12-20 架构、跨端渲染、显存/性能压缩与 Agent 审计报告。
- [2026-12-18-prototype-audit.md](archive/2026-12-18-prototype-audit.md) — 2026-12-18 原型对照与复用实验合并归档（基准 `5a92550` / `306f9b1`）。
- [gameplay-foundation.md](archive/gameplay-foundation.md) · [gameplay-phase-1.md](archive/gameplay-phase-1.md) — Pre-ACNH Stage 1–8 早期设计记录（对应分支 `archive/custom-gameplay-stage8`）。

## 三、自动化验证矩阵

> 备注：`character_validator.gd` 与旧 `M3` 契约门禁已于 `c65c4e6` 移除；`lint_valley_contracts.py` 当前共 **6 项**门禁（`M1`、`M2`、`M4` 含 `M4b`、`M5`、`M6`、`M7`）。`valley/tools/build_all.sh` 已升级为现行一键验收与打包流水线（运行 `lint_valley_contracts.py --with-godot`、21 套核心 `isle_*_check.gd`、`umbrella_check.gd`、`desktop_pet_check.gd` 及 `build_resident_agent.py`，支持 `--full` 跑全量检查与 Agent 端到端）。`isle_nintendo_pathfinding_check.gd` 与 `isle_m0_foundation_check.gd` 已改为 `dt` 驱动，无需再强制加 `--fixed-fps 60`。

```sh
# 0. 一键跑契约门禁 + 核心回归 + 重新打包角色接入包（可加 --full 跑全量检查）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./valley/tools/build_all.sh

# 1. 全仓库机械契约门禁（6/6：M1 纯黑底线、M2 像素视口与字体、M4/M4b 资产与 RPC/SDK/MCP 动词对齐、M5 UID/编译/模块/禁词、M6 UI 规范、M7 拓扑预算）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 2. M0–M9 里程碑基线回归（共 15 套；已按 c65c4e6 与 0d65dda 对齐）
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m0_foundation_check.gd -- --no-resident-gateway
for t in \
  isle_m1_arrival_check isle_m2_activities_check isle_m3_economy_check \
  isle_m4_community_check isle_m5_couture_check isle_m5_ocean_check \
  isle_m5_visitors_check isle_m6_rating_check isle_m6_hha_concert_check \
  isle_m7_terraforming_check isle_m7_genetics_farm_check isle_m7_gyroids_cafe_check \
  isle_m8_soak_events_check isle_m9_heritage_polish_check
do
  /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s "tools/${t}.gd" -- --no-resident-gateway
done

# 3. 双人主线、3D 体素、木雕工坊、音景、寻路与专项回归（其余 21 套，合计 36 套 isle_*_check.gd）
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_nintendo_pathfinding_check.gd -- --no-resident-gateway
for t in \
  isle_household_check isle_daily_life_check isle_gathering_check isle_nintendo_autonomy_check \
  isle_ambient_soundscape_check isle_woodcraft_studio_check \
  isle_seating_check isle_home_routine_check isle_resident_edges_check isle_agent_handoff_check \
  isle_voxel_wardrobe_check isle_save_system_check isle_collision_overlap_check \
  isle_pickup_interaction_anim_check isle_house_renovation_check isle_passport_booklet_check \
  isle_boundary_streaming_check isle_ecology_check isle_tree_grounding_check
do
  /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s "tools/${t}.gd" -- --no-resident-gateway
done
# 全天/七天经济与节奏回归（支持 --tent / --week / --week --island）
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd -- --tent
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd -- --week
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd -- --week --island
# 配套非 isle 前缀专项检查
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/character_maker_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/nature_check.gd -- --dev-scene=0
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/midi_sequencer_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/desktop_pet_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/pocket_hud_check.gd -- --volatile-world
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/umbrella_check.gd

# 4. 外部 AI 居民网关（默认 19780 / WebSocket 中继 19781）与 MCP 端到端
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_agent.py          # 可加 --rendered 检查离屏 look
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_m4_sdk.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_agent_overhaul_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_resident_protocol.py   # 测 19780 网关并断言消费端不绑旧 19770
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/demo_ai_resident_life.py      # 动态端口（内嵌默认 19788）

# 5. 旧版 v3 导演守护进程契约（端口 19770，仅 --rpc-daemon-test / --legacy-world）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_sdk_contract.py
```
