# MaiValley 待办

2026-12-21 · 基于 `d9ea560` 全量文档与代码核对新发现的事项如下；完成后删掉对应条目并同步[实现进度](acnh_phase_progress.md)。此前 2026-12-20 的审计待办已于 `c65c4e6` 清零。

## 缺陷 / 行为不一致

- **掌机「指南」App 不可达**：`isle_nook_phone.gd` `APPS` 包含 `guide`，但 `isle_onboarding.gd` 默认 `unlocked_apps` 与 `_is_app_unlocked()` 均未包含它，全仓库亦无 `unlock_app("guide")` 调用，正常存档中处于锁定态。且其弹窗内容与「不触发教程」规则的取舍仍挂在[待讨论的玩法](maivalley-open-questions.md)。
- **切槽位丢失 `--resident-ws=` 参数**：`main_valley_v3.gd` 的 `_extract_reusable_isle_args()` 透传了 `--no-resident-gateway` 与 `--resident-port=`，未透传 `--resident-ws=`。
- **SDK 默认逛店房间与内核不一致**：`mai_valley_resident_sdk.py` 的 `start_activity()` 默认 `room="main"`，内核对 `shop` 缺省 `"left"`。
- **MCP `both` 模式工具缺 `resident` 参数**：`mai_valley_mcp.py` 中 `both` 模式的 `try_on` 与 `wait_action` 不接受 `resident` 参数且设为 `additionalProperties: false`（固定走 `clover`）。
- **暂缓模块仅部分门控**：`isle_kernel.gd` 的 `MUSEUM_ENABLED = false` / `TURNIPS_ENABLED = false` 仅门控入口，但 `museum` 与 `turnips` 仍在 40 个持久化注册模块内（保留存档壳位兼容）。

## 测试与清理

- **体素工具表残留已下线定义**：`isle_voxel_tool_forge.gd` 的 `VOXEL_TOOL_IDS` 仍保留 `slingshot` 与 `slingshot_golden`（业务配表、配方、工具轮盘与商店均已清除）。
- **打包构建脚本滞后**：`valley/tools/build_all.sh` 仍停留在旧版 `r32.0-p2` 流水线，未接入 `lint_valley_contracts.py` 或任何 `isle_*_check.gd`。
- **源码头注释过期**：`isle_ui_root.gd:3`（写 34，实为 33 项 `MODAL_DEFS` + 独立 `character_studio`）、`isle_nook_phone.gd:10,42`（写 14/6，实为 15/7）、`valley_prop_forge.gd:637`（写 21 工具 + 5 节庆 + 伞，按表共 28 项）、`isle_critter_sprite_forge.gd:8-10`（残留全 2D 旧说明）、`isle_interior_specs.gd:275`（写 `16m×14m`，实为 `16×18m`）、`isle_kernel.gd:5`（写 `under 500 lines`）、`lint_valley_contracts.py:2,19,1578`（仍写 `M1–M7` / `14` 个 UI 脚本，实为 6 项门禁 / `14+46=60` 个 UI 目标）。
- **独立 Agent 压缩包待重建**：未跟踪的 `valley/dist/MaiValley-Agent.zip`（`Dec 20 09:49`）早于本次更新后的 `valley/tools/resident_agent/README.md` 与 `mcp.example.json`，对外分发前需重新执行 `python3 valley/tools/build_resident_agent.py`。
