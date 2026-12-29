# MaiValley 待办

2026-12-29 · 对齐 `valley` 1.0 主线。全局红线保持 **`IsleSave v9`（`34` 持久化模块 + `5` 临时模块）**、`MODAL_DEFS <= 34`、`APPS == 16`、`-28.5°` 面南舞台与可穿行规则、`forward_plus` / `gl_compatibility` 1:1 对齐及 `lint_valley_contracts.py` `7/7` 全绿。

---

## 已完工里程碑索引

| 里程碑 | 状态 | 规格与验收记录 |
| --- | --- | --- |
| **家园营造（岛建）批次 A–D**（6 布局/地貌参数、造陆、自由镜头耗材施工、5 桥 4 坡家具化、连墙栅栏门、室外桌面、10 款景观件、树龄定格/灌木/岩石园、个人庭院与规划雷达） | 已完成 | [家园营造规格](island-building-spec.md) · [验收账本](acnh_phase_progress.md#家园营造) |
| **多人联机「前往他人家园（实时串门）」批次 V1–V4**（`home-<CODE>` 迎客房、白名单公开快照分块与 `/blobs/missing`、单客三档权限、搭档小屋孤品交易与前厅收购、家园桌游与广场公告栏留言） | 已完成 | [实时串门规格](homestead-visiting-spec.md) · [wire 协议](../godot/home_visit_protocol.md) · [验收账本](acnh_phase_progress.md#实时串门-v1v4) |
| **多角色独立操控与多住宅（Phase 1–5）**（最多 8 位常驻居民 / 8 栋住宅、`IsleSave v9`、合住合资与桌宠/MaiBot/海港/串门三向解耦） | 已完成 | [改造记录](plans/multi-resident.md) · [验收账本](acnh_phase_progress.md#世界操作与表现) |
| **联排建筑与 1m 方块砌筑 / 自由创菜 / MC 皮肤直导 / 复古主界面与卡带选档** | 已完成 | [玩法决定](maivalley-gameplay.md) · [验收账本](acnh_phase_progress.md#世界操作与表现) |
| **1.0 美学基线、双层级像素图标、触感动效、热点性能、高可用/减压与永久 M6/M8 门禁** | 已完成 | [美学规范](aesthetic-foundation.md) · [验收账本](acnh_phase_progress.md#10-视觉规范性能与高可用收口2026-12-30) |

---

## 1.0 实机与远期跟踪项

- [ ] **实机多设备帧率与高刷验收**：按 [待讨论的玩法](maivalley-open-questions.md#仍需实机确认的体验目标) 补录 60 FPS 基础目标与 120 FPS 高刷设备的首访、复走、缩放及一分钟长测数据（`benchmark_desktop.gd` / `benchmark_web.py`）。
- [ ] **远期 · 主人离线异步快照参观**（Post-1.0）：待实机验证实时串门留存后再决定是否引入离线异步家园快照与持久化云端对象存储。
- [ ] **远期 · 居民主动分享、邀约与异地物种图鉴边界**（Post-1.0）：细节追踪见 [待讨论的玩法](maivalley-open-questions.md)。
