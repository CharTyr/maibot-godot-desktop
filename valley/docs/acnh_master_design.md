# MaiValley × 《集合啦！动物森友会》100% 完整玩法基线 · 总体设计文档

> **战略锚点**：旧自创玩法已完整封存于 Git 分支 `archive/custom-gameplay-stage8` 与标签 `archive-pre-acnh-stage8`（commit `306f9b1`）。
> 本基线在 `valley` 分支上**完全对标《集合啦！动物森友会》（ACNH 1.0–2.0 免费更新全量玩法与 UI 交互）**，同时 **100% 保留 MaiValley 的暖羊皮纸 HD-2D 像素美学**，一切缺失的建筑、生物、家具、道具、NPC 与村民统一走**程序化生成（Procedural Generation）**实现。
> 顾问团队：总架构 **Claude Opus 5.5** · 美学/UI **Gemini 4 Carbon** · 后端/像素终验 **GPT-6.3 Astra**。

---

## 1. 不可妥协铁律（每阶段门禁）

1. **美学与千禧硬件 UI 零妥协（M1–M3, M6）**：
   - `pure_black_px == 0`（最深暖墨 `#231918` / `#2F2B25`，严禁 `#000000`）。
   - **MaiBot 千禧（Millennium）实体硬件 UI 体系**（参考 MaiBot WebUI `millennium.css` 三重材质语言）：
     1. **米色注塑塑料机壳**（`#DDD4BF` / `#EBE4D2` + 5px 塑料微颗粒质感 + `2px #5A544A` 硬边框 + `2px #F6F1E3` 左上高光 / `#BDB39C` 右下倒角 + `6px` 实心偏移投影 + 丝印凹槽横线 + 四色复古条徽章 + `||||||` 散热百叶 + 绿色硬件 LED `#4FD07A` + 分段进度条 `#3FAE72`）。
     2. **深陷点阵 LCD 屏与深色示波器屏**（浅色 `#FBF9F0` 3px 内嵌阴影 + 微格网；深色示波器 `#403C37` + `#5A554D` 栅格 + `#8FD6A0` 荧光薄荷读数）。
     3. **厚实立体机械键帽**（`#F3EEE1` 常规 / `#8FD6A0` 薄荷激活 / `#F08A5D` 珊瑚单焦点主按钮（每页最多 1 个），`5px` 立体下壁与 `2px` 按下行程）。
   - **真实 3D 物品模型缩略图**（用户明确指示）：口袋、工具轮盘、DIY、商店、图鉴、仓库等所有物品格必须展示 `IsleItemModelForge` + `IsleItemThumbBaker` 烘焙的 **真实 3D 等轴模型外观**（`32×32` `TEXTURE_FILTER_NEAREST` + `1px #422A2D` 像素描边），严禁退化为统一平面类型图标。
   - 字体严格锁定 `fusion-pixel-12px-zh_hans.ttf` 的 `12px` 或 `24px` 整数倍，`TEXTURE_FILTER_NEAREST`，锐利 `0px` 硬件直角。
   - **零开发杂项**：屏幕绝不出现 `[Space]`/`[E]`/`[Tab]`/`[Esc]`、`#uid`、`res://`、调试倍速。
   - **双视口零溢出**：所有新 UI 均须通过 `1320×828` 与 `540×360` 零裁切校验与实机 Metal 截图复核。
2. **拒绝壳子与敷衍**：每项系统必须做到可玩闭环 + 确定性自动化测试 + 实机 macOS Metal Forward+ 像素验收（关键里程碑交由 GPT-6.3 Astra 终验）。
3. **架构卫生**：严禁继续向旧 `ValleyGameplayRuntime`（3606 行）和旧 `valley_pocket_hud.gd`（5033 行）堆叠新玩法；新体系全部位于 `valley/godot/scripts/isle/` 下，由轻量 `IsleKernel`（≤600 行）编排，单一向下依赖，同层通过 `IsleEventBus` 通信。
4. **存档安全与隔离**：
   - 新架构使用独立存档目录 `user://isles/<slot>/isle.json` 与独立信封 `schema = "mai_valley_isle"`，从 v1 起内置显式 `MIGRATIONS` 链与原子写 + 损坏零覆写（主档损坏但备份可读时只读恢复，绝不静默覆写原档）。
   - 修复嵌套事务 `rollback_only`、持久化物品 `next_seq` 水位，绝不复用历史 ID。
5. **本地提交纪律**：每阶段验收全绿后立即落盘更新总进度与阶段文档，并做本地 `git commit`（严禁擅自 `git push`，严禁暂存 `.DS_Store`）。

---

## 2. 已锁定的 5 项顶层决策（均可逆）

| # | 决策项 | 锁定方案 | 理由与可逆方式 |
|---|---|---|---|
| D1 | 岛屿与格尺 | **1 tile = 2.0m**（32px），整岛 **112×96 tile = 7×6 (42) acres**（每 acre 16×16 tile），玩家周围 **3×3 acre** 流式激活 | 与现有 `ValleyTerrainGrid` 2.0m 单元和 46px 角色 100% 对齐；分块重建单 acre ≤ 50ms，完整容纳 ACNH 全部设施与 10 位村民 |
| D2 | 物品与容器模型 | **新建值类型 `IsleStack` + `IslePlacement` + 统一 `IsleContainer`**（口袋 20→30→40、房屋仓库 0→80..5000、信箱、回收箱） | 原生支持堆叠上限、独立工具耐久、原子预留与转移；旧 `valley_item_ledger.gd` 降级隔离不污染新路径 |
| D3 | 新动作表现与 M3 | 保持所有角色 100% 符合 M3 13 槽位规范；工具挥动/垂钓/捕虫/挖掘/撑杆/梯子/游泳采用 `DRIVEN` 姿态偏移 + `ValleyPropForge` 程序化 3D 工具与弧光/水花粒子 | 零破坏 M3 静态门禁，零人工切图依赖，100% 程序化一致画风 |
| D4 | 时间与 05:00 日结 | 1:1 真实时间 + **05:00 换日** + `IsleDayRollover` 幂等确定性管线（分批离线推进）+ 回拨检测 `rollback_event_id` 触发大头菜腐烂 | 完美还原动森现实时间流逝与防大头菜回拨作弊，支持 headless 确定性快进 |
| D5 | 角色与文案（用户明确指示） | **绝不照抄动森角色**！玩法与 UI 交互 100% 对标动森，但全部常驻 NPC、每周旅人与 8 性格村民均采用 **MaiValley 原创角色**（复用四叶/玛丽娜/阿霞/鲸鲸 + `ValleyCharacterMaker` 程序化原创角色：麦叔/小葵/栗子与松果/墨羽馆长/织云与绣岚/云翼与风舵/菜芽/朝霞/阿奔/青禾/星澜/弦/醇），集中于 `assets/isle_data/localization_zh.json` | 兼具 100% 完整动森玩法与 100% 原生 MaiValley 世界观和零版权风险 |
| D6 | UI 材质与背包图标（用户明确指示） | 全面采用 **MaiBot WebUI 千禧（Millennium）实体硬件主题**（`IsleMillenniumTheme` + `IsleMillenniumButton`），并用 `IsleItemModelForge` + `IsleItemThumbBaker` 为全部物品实时烘焙 **真实 3D 模型缩略图** | 彻底告别单调扁平框体与抽象类型图标，让复古掌机/台式硬件质感与 HD-2D 像素海岛完美统一 |

---

## 3. L0–L7 系统分层架构

```
L7 UI       : IsleHud / IsleNookPhone / IsleToolRing / IslePocketModal / IsleDialogueBox /
              IsleDiyModal / IsleNookStopModal / IsleCritterpediaModal / IsleNookMilesModal /
              IsleShopCounterModal / IsleFittingRoomModal / IsleCustomDesignModal /
              IsleIslandDesignerBar / IsleReactionRing
L6 Social   : IsleVillagerRoster (8性格×6爱好) / IsleVillagerRoutine / IsleVillagerRequests /
              IsleMoveInOut / IsleVisitorScheduler (12位每周访客) / IsleRating (1-5星) / IsleHha
L5 Economy  : IsleWallet (铃钱+ABD+里程) / IsleTurnips (4走势+腐烂) / IsleNookShop (T1/T2+收购箱+热卖) /
              IsleAbleSisters / IsleMuseum (4展馆+鉴定+鸽巢) / IsleHousing (帐篷→6房+仓库) /
              IsleResidentServices (升级+西施惠+4条例) / IsleConstruction (5桥+4坡道) /
              IsleAirport (Dodo素材岛) / IsleCampsite / IsleMailbox
L4 Activity : IsleTools (耐久+金工具) / IsleFishing / IsleBugCatching / IsleDiving /
              IsleDigging (岩石×6+金钱石+发光金洞+摇钱树+4化石+陶俑) / IsleTrees (摇树/砍树/果体力) /
              IsleFlora (8花孟德尔杂交+6作物+杂草) / IsleDiy / IsleCustomize / IsleCooking / IsleBalloons
L3 WorldSim : IsleDayRollover (11步有序插件) / IsleCalendar (南北半球+节日) / IsleWeatherV2 / IsleCritterSpawner
L2 Player   : IslePlayerController (WASD+点地) / IsleMotor / IsleTraversal (撑杆/梯子/游泳/进出门) /
              IsleInteractionResolver (A键上下文优先级) / IslePockets / IsleToolRing / IsleStamina / IsleCameraRig
L1 Core     : IsleKernel (≤600行) / IsleSession (原子事务+rollback_only) / IsleSave (v1+MIGRATIONS) /
              IsleRng (分域确定性流) / IsleEventBus / IsleTileMap (112×96) / IsleTerrainChunks (42-acre) /
              IsleTileNav (解析寻路+工具门控边) / IsleChunkStreamer (3×3 acre) / IsleContentDB / IsleContentForge
L0 Engine   : 保留 MaiValley HD-2D 像素管线 / Shaders / ValleyCatalog / OutdoorBuildingBuilder /
              RoomShellBuilder / ValleyPropForge / ValleyCharacterMaker / UgcThumbnailBaker /
              ValleyPhysicsContract / ValleyPocketUiTheme / ValleyToyboxSfx / ValleyNature
```

---

## 4. M0–M8 垂直切片路线图（每阶段均为完整可玩闭环）

| 阶段 | 核心交付 | 专属门禁与验证 |
|---|---|---|
| **M0 绞杀者底座** | 递归 lint M1/M2/M5 + M6 扩展；`IsleSave`/`IsleSession`（`mai_valley_isle` v1 + 迁移链 + 损坏零覆写 + `rollback_only`）；`IsleRng` / `IsleEventBus` / `IsleKernel`；`IsleCameraRig` 像素锁跟随；修好悬崖地面射线；`ValleyResidentActor` `DRIVEN` 状态 + `IslePlayerController` + `IsleMotor`（WASD+点地）；`IsleTileMap`（112×96）+ `IsleTerrainChunks`（42-acre 分块网格）+ `IsleTileNav`（解析寻路）；`--isle` 启动 | `lint 7/7`；`isle_m0_foundation_check.gd`（走遍 42 acre 无卡死、单 acre 重建 < 50ms、镜头 ±0px 抖动、存档损坏/嵌套失败回滚）；Metal 实机截图 |
| **M1 登岛头几天 & 切换正式入口** | `IsleIslandGen`（4 套 112×96 完整候选岛型：双河口/3层崖/沙滩/岩岸/秘密海滩/码头/机场/广场）+ 动森机场登岛流程（选岛型/半球/外观→落脚→搭帐篷→篝火命名）；05:00 换日 + 天气 v2；20 格堆叠口袋 + 动作气泡 + 铃钱袋分装；摇树/树枝/水果/体力 0..10/杂草/贝壳；服务处帐篷（狸克+豆狸收购/兑换）+ 底部动森名牌对话栏；NookPhone（地图/护照/里程 & 里程+/相机）+ 左下时钟/左上体力/右下小地图极简 HUD；**切为默认正式模式并清理旧玩法入口** | `lint 7/7`；`isle_m1_arrival_check.gd`（30 天快进刷新、口袋原子堆叠、旧档目录零触碰）；Metal `1320×828` & `540×360` 截图 + **Astra M1 审查** |
| **M2 工具、DIY、岩石化石与生物图鉴** | 8 格工具轮盘；全套工具（简陋→普通→金色：斧/铲/网/竿/壶/弹弓/撑杆/梯子）+ 精确耐久；DIY 工作台 UI + 配方表（工具/家具/栅栏/壁纸/杂项）+ 漂流瓶/气球礼物；6 块自然矿石岩石（8 连敲+金钱石 16,100）+ 发光金洞与摇钱树 + 4 化石星裂 + 蜜蜂窝；完整钓鱼 + 3D 程序化昆虫捕虫；博物馆帐篷（傅达批量鉴定与捐赠）；生物图鉴 App（12 月条 + 24h 带 + 猫头鹰章）+ DIY 手册 + 紧急救援；撑杆/梯子跨越河崖 | `lint 7/7`；`isle_m2_tools_critters_check.gd`（全工具耐久/不空扣、8连敲金额、摇钱树概率、化石/鱼/虫刷新覆盖率与图鉴捐赠）；Metal 实机截图 |
| **M3 经济、房贷、Nook 商店与大头菜** | 帐篷→房子→6 房扩建贷款链（5,000 里 → 98k..2,498k 铃钱）+ 房屋仓库（80→1,600→5,000）+ 室内网格装修模式；Nook 商店 T1（3D 程序化建筑+室内柜台+每日商品+热卖品 200%+24h 收购箱 80% 次日入账）；狸端机 Nook Stop ATM（里程兑换、口袋 30/40 格扩充、狸猫购物 5件/日 + 信箱次日到货、ABD 存取还贷）；大头菜市场（周日 05-12 曹卖 90-110 + 周一至六 AM/PM 4 走势曲线 + 周日/回拨腐烂）；改造工具组 | `lint 7/7`；`isle_m3_economy_home_check.gd`（10 万次大头菜走势统计验证、经济守恒、房贷与仓库升级、收购箱 80% 次日结）；Metal 截图 + **Astra M3 审查** |
| **M4 村民生态、服务处升级与 Dodo 航空** | 8 性格 × 6 爱好程序化村民名册（最多 10 位）+ 性格外观生成器 + 每日日程/爱好动作/好感等级（0–255+ 照片）/送礼/每日请求/冒泡；露营地 + 卖地建屋 + 搬入搬出；服务处砖木市政厅升级 + 实时钟楼 + 西施惠 + 4 项岛屿条例（早起/夜猫/美丽/富裕）；5 种桥梁 + 4 种坡道筹款施工；Dodo 航空码头+水上飞机 + NMT 里程券程序化素材岛 + 招募村民；表情轮盘（8 表情 + 附近村民回应） | `lint 7/7`；`isle_m4_villagers_services_check.gd`（10 村民 7 日日程无死锁、条例倍率/营业时间、桥坡导航更新、素材岛零主档污染）；Metal 截图 |
| **M5 每周访客、完整博物馆、裁缝店、设计画板与潜水** | 每周访客排班（狐利真伪画作/雕塑、龙克斯 1.5× 买虫+模型、俞司廷 1.5× 买鱼+模型、然然灌木/花种/作物苗、骆岚神秘地毯壁纸、傅珂流星 DIY、幽幽收集魂魄、吕游/海盗吕游、曹卖、K.K.）；博物馆古典石柱穹顶馆（鱼/虫/化石/艺术 4 展馆实景陈列）；刺猬姐妹裁缝店 + 试衣间多部位试穿换色；我的设计 16×16 像素画板（贴地/画架/上衣）；潜水服下海游泳 + 海面泡泡抓海产；Nook 商店 T2 双层升级 | `lint 7/7`；`isle_m5_visitors_museum_diving_check.gd`（周排班防连续重复、假画像素差异验证、4展馆陈列、试衣间结账、潜水抓捕）；Metal 截图 + **Astra M5 审查** |
| **M6 1–5 星评价、K.K. 演唱会与快乐家协会** | 精确 `IsleRating`（发展分 ≥ 665、景致分 ≥ 450、8×8 区块多样性、>220 树/>15 掉落物/>100 杂草扣分）+ 西施惠评价对话优先级；3 星触发 K.K. 演唱会完整演出 + 唱片赠送 + 解锁岛屿创作家 App；快乐家协会 HHA 周日评分（东红/南绿/西黄风水 + 套装 + 主题色）与周日评分信/奖杯 | `lint 7/7`；`isle_m6_rating_kk_hha_check.gd`（1–5 星边界与扣分逐项校验、3 星解锁 K.K. 闭环、HHA 风水算法）；Metal 截图 |
| **M7 岛屿创作家地形改造 & 2.0 烹饪/作物/陶俑/鸽巢** | 工程头盔模式（顶部微工具条 + 3D 镂空 L 形瞄准框）：7 种铺路 + 我的设计贴地、悬崖 1–3 层堆砌/铲平/45° 削角、河道开挖/填平/跌水瀑布、`TerrainEditService` 7 类安全预检（防封门/断桥/卡死）+ `IsleTileNav` 增量修补；8 种花卉孟德尔等位基因杂交；2.0 烹饪灶台 + 6 种作物（番茄/小麦/甘蔗/土豆/胡萝卜/南瓜）+ 浇水 1→3 增产；雨后陶俑碎片培育与音乐节拍联动；博物馆鸽巢咖啡厅（老板） | `lint 7/7`；`isle_m7_terraforming_20_check.gd`（地形安全 7 类拦截、单 acre 重建 ≤ 50ms、孟德尔基因概率、作物增产、烹饪预留回滚）；Metal 截图 |
| **M8 季节活动、小窗全适配与终验加固** | 全年季节活动日历（樱花季、钓鱼大赛、捕虫大会、烟花大会、万圣节、感恩节、平安夜、跨年倒数 + 季节材料与限定 DIY）；全部 UI `540×360` 桌面陪伴小窗零溢出复测与自动静默淡隐；365 天确定性跨年压测 + 故障注入存档安全压测 + 全量实机 Metal 展示拍片 + **GPT-6.3 Astra 终极全量像素与代码总审** | `lint 7/7`；`isle_m8_endgame_soak_check.gd`（365 天零异常、故障注入零损档、全 UI 1320 & 540 零溢出）；全套 Metal 截图 + **Astra 终验 PASS** |

---

## 5. 文档维护协议（防上下文压缩偏移）

- 本文件为全局真理源：`/Users/char/projects/MaiValley/valley/docs/acnh_master_design.md`（并镜像为 Artifact `acnh_master_design`）。
- 进度账本：`/Users/char/projects/MaiValley/valley/docs/acnh_phase_progress.md`（并镜像为 Artifact `acnh_phase_progress`）。
- 阶段执行单：`/Users/char/projects/MaiValley/valley/docs/acnh_phases/M0.md` ~ `M8.md`。
- 顾问原始规范留档：`scratch/advisor_specs/astra_backend_spec.md`、`carbon_aesthetic_ui_spec.md` 与 Opus 架构原文。
- **每次上下文恢复或进入新阶段前，必须先读取 `acnh_phase_progress.md` 与当前 `M*.md`；每次阶段收尾必须立即更新勾选、Commit SHA、验证数字与截图清单。**
