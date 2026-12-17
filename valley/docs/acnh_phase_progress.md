# MaiValley × ACNH 100% 完整玩法基线 · 总进度账本

> **旧自创玩法归档锚点**：branch `archive/custom-gameplay-stage8` / tag `archive-pre-acnh-stage8` @ `306f9b1`（原 Stage 1–8 完整存档，永不丢失）
> **当前开发分支**：`valley`（本地提交，未推送）
> **总体设计文档**：[acnh_master_design.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_master_design.md)
> **顾问规范留档**：
> - Opus 5.5 架构：[maivalley_acnh_architecture.md](file:///Users/char/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/15a9d078-83e3-4cd3-96f3-d1a136f9a5d6/maivalley_acnh_architecture.md)
> - Carbon 美学与 UI：[carbon_aesthetic_ui_spec.md](file:///Users/char/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/354be2b0-aceb-4f36-9ee8-334c1e08a34d/scratch/advisor_specs/carbon_aesthetic_ui_spec.md)
> - Astra 后端契约：[astra_backend_spec.md](file:///Users/char/.t3/userdata/providers/antigravity/ac0a3dfd6dddb20962cecff6ee5fe65e19d3923be20e52c5ab52ff877f7e4c32/antigravity-acp/brain/354be2b0-aceb-4f36-9ee8-334c1e08a34d/scratch/advisor_specs/astra_backend_spec.md)

---

## 阶段总览（M0 → M8）

| 阶段 | 状态 | 阶段文档 | 本地 Commit | 自动化门禁 | 实机 Metal & 顾问验收 |
|---|---|---|---|---|---|
| **Archive** | ✅ 完成 | — | `306f9b1` (`archive-pre-acnh-stage8`) | 全部旧套件全绿 | 旧玩法完整归档 |
| **M0 绞杀者底座** | ✅ 完成 | [M0.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M0.md) | 即将写入 | `m0_check 32/32`, `lint 7/7` | 4张 Metal 原图 `pure_black_px=0`，45° 倒角 SDF 河岸实机验证通过 |
| **M1 登岛头几天 & 正式切换** | 🔄 进行中 | [M1.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M1.md) | — | 待运行 | 计划含 Metal 双分辨率 + Astra 审查 |
| **M2 工具、DIY、岩石化石与生物图鉴** | ⬜ 待开始 | `M2.md` | — | — | 待拍片 |
| **M3 经济、房贷、Nook 商店与大头菜** | ⬜ 待开始 | `M3.md` | — | — | 计划含 Astra 审查 |
| **M4 村民生态、服务处升级与 Dodo 航空** | ⬜ 待开始 | `M4.md` | — | — | 待拍片 |
| **M5 每周访客、完整博物馆、裁缝店、设计画板与潜水** | ⬜ 待开始 | `M5.md` | — | — | 计划含 Astra 审查 |
| **M6 1–5 星评价、K.K. 演唱会与快乐家协会** | ⬜ 待开始 | `M6.md` | — | — | 待拍片 |
| **M7 岛屿创作家 & 2.0 烹饪/作物/陶俑/鸽巢** | ⬜ 待开始 | `M7.md` | — | — | 待拍片 |
| **M8 季节活动、540×360 全适配与终验加固** | ⬜ 待开始 | `M8.md` | — | — | 计划含 Astra 终极总审 |

---

## 已完成里程碑速览

- **M0 绞杀者底座**：升级 `lint_valley_contracts.py` M1/M2/M5/M6 递归覆盖 `scripts/isle/**`；落盘安全存档 `IsleSave`（`mai_valley_isle` v1、迁移链、损坏零覆写、只读恢复、`commit_unknown` 锁）与原子事务 `IsleSession`（嵌套 `rollback_only`、持久化 `next_seq`、`request_id` 幂等/冲突拒绝）；落盘 `112×96` (42-acre) 分块 HD-2D 地形与 45° 倒角连续距离场水岸 + 解析 2.5D A* 寻路（支持撑杆/梯子门控边）+ 4 套完整海岛生成器；完成玩家直控 `State.DRIVEN` + 像素锁跟随镜头 + WASD/高层悬崖精确射线点地寻路。

## 当前活跃阶段摘要：M1（登岛头几天 & 正式模式切换）

- **正在做**：
  1. 建立原创 MaiValley 角色/道具/里程碑数据表（`assets/isle_data/localization_zh.json`、`items_core.json`、`nook_miles.json`），严格遵守“100% 动森完整玩法与 UI 交互 + 100% MaiValley 原创角色与 HD-2D 像素美学”；
  2. 实现 `IsleContentDB`、`IsleClock`（05:00 换日 + 确定性离线补跑 + 回拨检测）、`IsleDayRollover`、`IslePockets`（20→30→40 栈式堆叠 + 铃钱袋拆分 + 原子 `IsleItemTransfer`）、`IsleWallet`、`IsleStamina`、`IsleTrees`（摇树/树枝/果子/拾取/拔草/贝壳/吃果）、`IsleNookMiles`（5 档印章 + 5 张每日 Miles+ 卡）、`IsleOnboarding`（完整动森露营登岛 4 选 1 岛型 → 机场着陆 → 搭帐篷 → 篝火派对 → 岛屿命名 → 次日醒来）；
  3. 实现全套 Carbon 暖羊皮纸 HD-2D 像素 ACNH UI（`IsleHud`、`IsleDialogueBox`、`IslePocketModal`、`IsleNookPhone`、`IsleNookMilesModal`、`IsleMapModal`、`IslePassportModal`、`IsleOnboardingUi`），适配 `1320×828` 与 `540×360` 零溢出；
  4. 程序化搭建 3D 标志性建筑（机场木栈道、服务处帐篷、玩家露营帐篷、广场篝火与 DIY 树桩）；
  5. 将默认正式启动路径切换为新 ACNH Isle 主模式（旧场景仅通过 `--legacy-world` / `--dev-scene` 保留），跑通 `isle_m1_arrival_check.gd`、`lint 7/7`、双分辨率 Metal 抓拍并提交 **GPT-6.3 Astra M1 像素与代码审查**。
