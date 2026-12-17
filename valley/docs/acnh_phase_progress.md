# MaiValley × ACNH 100% 完整玩法基线 · 总进度账本

> **旧自创玩法归档锚点**：branch `archive/custom-gameplay-stage8` / tag `archive-pre-acnh-stage8` @ `306f9b1`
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
| **Archive** | ✅ 完成 | — | `306f9b1` | 全部旧套件全绿 | 旧玩法完整归档 |
| **M0 绞杀者底座** | ✅ 完成 | [M0.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M0.md) | `2cf784a` | `m0_check 32/32`, `lint 7/7` | 4 张 Metal 原图 `pure_black_px=0`，45° 倒角 SDF 河岸实机验证通过 |
| **M1 登岛头几天 & 正式切换** | ✅ 完成 | [M1.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M1.md) | `40c4cf5` | `m1_check 100/100`, `lint 7/7` | **GPT-6.3 Astra 终验 PASS**：16 张 Metal 原图 `pure_black_px=0`，圆润千禧 UI + 3D 模型缩略图 + 对称双屏翻盖掌机（280ms 动效） |
| **M2 工具、DIY、岩石化石与生物图鉴** | ✅ 完成 | [M2.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M2.md) | 提交中 | `m2_check 63/63`, `m1 100/100`, `m0 32/32`, `lint 7/7` | 8 张 Metal 原图 `pure_black_px=0`（157 件 3D 模型缩略图），全套圆润千禧 UI 实机目视核验通过 |
| **M3 经济、房贷、商店与大头菜** | 🔄 进行中 | [M3.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M3.md) | — | 开发中 | 计划含 10 万次大头菜统计回归 + Metal 双分辨率 + **GPT-6.3 Astra M3 审查** |
| **M4 村民生态、服务处升级与水上航空** | ⬜ 待开始 | `M4.md` | — | — | 待拍片 |
| **M5 每周访客、完整博物馆、裁缝店、设计画板与潜水** | ⬜ 待开始 | `M5.md` | — | — | 计划含 Astra 审查 |
| **M6 1–5 星评价、广场演唱会与快乐家协会** | ⬜ 待开始 | `M6.md` | — | — | 待拍片 |
| **M7 岛屿创作家 & 2.0 烹饪/作物/陶俑/咖啡馆** | ⬜ 待开始 | `M7.md` | — | — | 待拍片 |
| **M8 季节活动、540×360 全适配与终验加固** | ⬜ 待开始 | `M8.md` | — | — | 计划含 Astra 终极总审 |

---

## 已完成里程碑速览

- **M0 (`2cf784a`)**：绞杀者底座、`IsleSave`/`IsleSession` 原子事务与安全存档、42-acre 45° 倒角地形与 2.5D A* 寻路、直控玩家与像素锁镜头。
- **M1 (`40c4cf5`, Astra PASS)**：原创角色/物品/里程碑目录、05:00 换日与 30 日补跑、20→40 栈式口袋、露营登岛 7 阶段、圆润千禧硬件 UI + 双色像素图标 + 真实 3D 模型缩略图 + 对称 NDS Lite 翻盖双屏掌机（280ms 动效）。
- **M2 (本次提交)**：36 DIY 配方 + 32 季节鱼 + 30 程序化 3D 昆虫 + 24 化石 + 157 件实机 3D 缩略图；8 格工具轮盘与精确有效耐久；原子满包 DIY 手作台与批量 `×1..×5`；每日漂流瓶与 5 分钟气球；6 岩石（精确 16,100 铃钱石 8 连击 + 水果碎石次日再生）、发光坑摇钱树、4 星星化石、砍树/树桩、撑杆跳河与梯子爬崖；多栖息地钓鱼与程序化振翅昆虫；博物馆帐篷与馆长墨羽批量鉴定/捐赠（15 件主馆前置）；`IsleSave` v1→v2 迁移链。

## 当前活跃阶段摘要：M3（经济、房贷与 6 房间住宅、5000 格仓库、商店 T1、千禧终端机、大头菜股市与 DIY 改造）

- **正在做**：编写 `M3.md` 并实现 `IsleHome`（5,000 里数移居贷→6 阶段 98k..2,498k 铃钱房贷→6 间可进入 3D 房间与 80→5,000 格仓库+室内网格装修）、`IsleShop`（栗子&松果商店 T1、每日轮换陈列、当日高价热卖 200%、24h 收购箱 80% 次日入 ABD）、`IsleNookStop`（千禧终端机：连续 7 日登录里数、里数兑换含 30/40 口袋与工具轮盘/工具进阶、Nook 网购每日 5 件次日邮寄信箱、ABD 存取款与月息+还贷）、`IsleTurnipMarket`（周日菜芽购入 + 精确 4 种模式波形与马尔可夫转移 + 周日/回拨腐烂 + 10 万次统计测试）、`IsleCustomization`（改色包改造家具/工具刷新耐久），配套全套圆润千禧 UI、实机 Metal 抓拍及 **GPT-6.3 Astra M3 审查**。
