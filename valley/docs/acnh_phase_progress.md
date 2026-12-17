# MaiValley × ACNH 100% 完整玩法基线 · 总进度账本

> **旧自创玩法归档锚点**：branch `archive/custom-gameplay-stage8` / tag `archive-pre-acnh-stage8` @ `306f9b1`（原 Stage 1–8 完整存档，永不丢失）
> **当前开发分支**：`valley`（本地按阶段提交，未推送）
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
| **M0 绞杀者底座** | ✅ 完成 | [M0.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M0.md) | `2cf784a` | `m0_check 32/32`, `lint 7/7` | 4 张 Metal 原图 `pure_black_px=0`，45° 倒角 SDF 河岸实机验证通过 |
| **M1 登岛头几天 & 正式切换** | ✅ 完成 | [M1.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M1.md) | 待记（本次提交） | `m1_check 100/100`, `m0_check 32/32`, `lint 7/7` | **GPT-6.3 Astra 终验 PASS**：16 张 Metal 原图 `pure_black_px=0`，圆润千禧 UI + 3D 模型缩略图 + 对称双屏翻盖掌机（280ms 动效）+ 全链路存档防覆写 |
| **M2 工具、DIY、岩石化石与生物图鉴** | 🔄 进行中 | [M2.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M2.md) | — | 开发中 | 计划全量圆润千禧 UI + 实机 Metal 双分辨率抓拍 |
| **M3 经济、房贷、商店与大头菜** | ⬜ 待开始 | `M3.md` | — | — | 计划含 Astra 审查 |
| **M4 村民生态、服务处升级与水上航空** | ⬜ 待开始 | `M4.md` | — | — | 待拍片 |
| **M5 每周访客、完整博物馆、裁缝店、设计画板与潜水** | ⬜ 待开始 | `M5.md` | — | — | 计划含 Astra 审查 |
| **M6 1–5 星评价、广场演唱会与快乐家协会** | ⬜ 待开始 | `M6.md` | — | — | 待拍片 |
| **M7 岛屿创作家 & 2.0 烹饪/作物/陶俑/咖啡馆** | ⬜ 待开始 | `M7.md` | — | — | 待拍片 |
| **M8 季节活动、540×360 全适配与终验加固** | ⬜ 待开始 | `M8.md` | — | — | 计划含 Astra 终极总审 |

---

## 已完成里程碑速览

- **M0 绞杀者底座 (`2cf784a`)**：升级 `lint_valley_contracts.py` M1/M2/M5/M6 递归覆盖 `scripts/isle/**`；落盘安全存档 `IsleSave` 与原子事务 `IsleSession`；落盘 `112×96` (42-acre) 分块 HD-2D 地形与 45° 倒角连续距离场水岸 + 解析 2.5D A* 寻路 + 4 套海岛生成器；完成玩家直控 `State.DRIVEN` + 像素锁跟随镜头 + WASD/高层悬崖精确射线点地寻路。
- **M1 登岛头几天 & 正式切换 (Astra PASS)**：落盘全原创 MaiValley 角色/道具/里程碑目录；实现 05:00 换日与 30 日离线补跑、20→40 栈式口袋（原子替换、铃钱袋拆分）、摇树/拔草/拾贝/吃果体力、5 档集章里程碑与每日 Miles+ 暖金卡、完整露营登岛 7 阶段状态机；建立圆润化 MaiBot 千禧硬件设计系统（`IsleMillenniumTheme` + 双色点缀图标 + `IsleItemModelForge`/`IsleItemThumbBaker` 实机 3D 模型缩略图 + 对称 NDS Lite 翻盖双屏掌机 280ms 动效）；切换 `main_valley_v3.gd` 默认正式入口并通过 Astra 6 轮严格安全与像素终验。

## 当前活跃阶段摘要：M2（工具环、DIY、6 岩石、化石、完整钓鱼、程序化昆虫与博物馆帐篷）

- **正在做**：
  1. 扩充 `items_core.json`、`IsleContentDB`、`IsleItemModelForge` 覆盖 M2 全系标准/金色工具、鱼饵、蛤蜊、未鉴定/24 种化石、32 种鱼类、30 种昆虫与 DIY 家具/栅栏（全部具备真实 3D 模型缩略图）；
  2. 落地核心系统：`IsleToolRing`、`IsleDiy`（原子满包合成 + 批量 1–5）、`IsleSkyGifts`（漂流瓶 + 5 分钟气球）、`IsleRocksAndDig`（6 岩石 8 连击 + 16,100 铃钱石 + 发光钱坑/摇钱树 + 4 化石 + 砍树/挖树 + 撑杆跳河/梯子爬崖）、`IsleFishing`、`IsleBugs` & `IsleBugGenerator`（程序化 3D 振翅昆虫）、`IsleCritterpedia`、`IsleMuseum`（5 生物解锁博物馆帐篷 + 馆长墨羽批量鉴定/捐赠）；
  3. 落地全套圆润千禧风 M2 UI：`IsleToolRingUi`、`IsleDiyModal`、`IsleCritterpediaModal`、`IsleMuseumModal`，接入 `IsleNookPhone` 解锁图鉴与 DIY 应用并同步 `IsleWorldProps` 渲染；
  4. 跑通 `isle_m2_activities_check.gd`、`lint 7/7`、实机 Metal 双分辨率抓拍验收并本地提交。
