# MaiValley 待办

2026-12-22 · 基于 `bf8a557` 复核。完成后删掉对应条目并同步[实现进度](acnh_phase_progress.md)。此前 2026-12-20 的审计待办已于 `c65c4e6` 清零。

## 缺陷 / 行为不一致

- **体素雨伞尺寸断言失败**：`valley/godot/tools/umbrella_check.gd:68,70` 实测 `EXIT=1`（`asya`/`marina` 伞盖宽 `2.0399`，断言要求 `(2.65, 3.05)` 且柄高 `> 2.80`）。
- **headless 回归需 `--fixed-fps 60`**：`isle_nintendo_pathfinding_check.gd` 与 `isle_m0_foundation_check.gd` 在不加 `--fixed-fps 60` 时会因帧步长过小误报失败（加 `--fixed-fps 60` 后分别为 `16/16` 与 `32/32`）。
- **掌机「指南」App 不可达**：`isle_nook_phone.gd:48` 包含 `guide`，但 `isle_onboarding.gd:376` 默认 `unlocked_apps` 与 `_is_app_unlocked()` 均未包含它，全仓库亦无 `unlock_app("guide")` 调用，正常存档中处于锁定态。且其教程文案与「不触发教程」规则的取舍仍挂在[待讨论的玩法](maivalley-open-questions.md)。
- **切槽位丢失 `--resident-ws=` 参数**：`main_valley_v3.gd:234-242` 的 `_extract_reusable_isle_args()` 透传了 `--no-resident-gateway` 与 `--resident-port=`，未透传 `--resident-ws=`。
- **SDK 默认逛店房间与内核不一致**：`mai_valley_resident_sdk.py:688` 的 `start_activity()` 默认 `room="main"`，内核对 `shop` 缺省 `"left"`。
- **MCP `both` 模式工具缺 `resident` 参数**：`mai_valley_mcp.py:91-94,222-225` 中 `both` 模式的 `try_on` 与 `wait_action` 不接受 `resident` 参数且设为 `additionalProperties: false`（固定走 `clover`）。
- **桌面能力助手尚未接线**：`valley_desktop_caps.gd`（`bf8a557`）目前仅由 `desktop_pet_check.gd` 调用，尚未接入网关或 HUD。
- **暂缓模块仅部分门控**：`isle_kernel.gd:84-85` 的 `MUSEUM_ENABLED = false` / `TURNIPS_ENABLED = false` 仅门控入口，但 `museum` 与 `turnips` 仍在 40 个持久化注册模块内（保留存档壳位兼容）。

## 测试与清理

- **体素工具表残留已下线定义**：`isle_voxel_tool_forge.gd` 的 `VOXEL_TOOL_IDS` 仍保留 `slingshot` 与 `slingshot_golden`（业务配表、配方、工具轮盘与商店均已清除）。
- **打包构建脚本滞后**：`valley/tools/build_all.sh` 仍停留在旧版 `r32.0-p2` 流水线，未接入 `lint_valley_contracts.py` 或任何 `isle_*_check.gd`。
- **源码头注释过期**：`isle_nook_phone.gd:12,42`（仍写 14/6，实为 15/7）、`valley_prop_forge.gd:637`（写 21 工具 + 5 节庆 + 伞，按表共 28 项）、`isle_critter_sprite_forge.gd:8-10`（残留全 2D 旧说明）、`isle_nook_miles_modal.gd` 头注释（写示波器倒计时，实绘 `MM:SS` + 分段进度条）、`isle_kernel.gd:5`（写 `under 500 lines`，实为 `12,714` 行）、`lint_valley_contracts.py:2,19,1578`（仍写 `M1–M7` / `14` 个 UI 脚本，实为 6 项门禁 / `14+48=62` 个 UI 目标）。
- **独立 Agent 压缩包待重建**：未跟踪的 `valley/dist/MaiValley-Agent.zip`（`Dec 20 09:49`）早于更新后的 `valley/tools/resident_agent/README.md` 与 `mcp.example.json`，对外分发前需重跑 `python3 valley/tools/build_resident_agent.py`。
