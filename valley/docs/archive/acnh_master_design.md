# MaiValley × 《集合啦！动物森友会》核心玩法地基 · 总体架构与设计总纲

> 本页保留阶段基线（`2026-12-18`）。**后续演进标注（至 `bf8a557`）**：① 运行代码与配表已清零「晴风」旧名；② `c65c4e6` 删除 `isle_shop_modal.gd` / `isle_visitor_modal.gd` / `isle_concert_modal.gd` / `isle_cafe_modal.gd` 四个旧弹窗及 `character_validator.gd`，并移除旧 `M3` 契约门禁（`lint_valley_contracts.py` 现为 6 项，里程碑基线回归 15 套，全仓 `isle_*_check.gd` 共 36 套）；③ 角色、工具/节庆道具/雨伞（28 项定义）、虫、海产与环境鸟/蝴蝶已改为 3D 体素/程序化建模，仅鱼类与衣物图标保持 2D；④ 现行掌机 `APPS` 15 项（`guide` 未解锁），`MODAL_DEFS` 34 项（含 `woodcraft_studio_modal`）+ 独立 `character_studio`；⑤ 数据表当前为 `items_core` 172 项（19 工具）、`recipes_diy` 55 条、`clothing_m5` 89 件（63 目录）、`nook_miles` v3（6/25/19）、`critters_fish` 36 种、`cooking_recipes` 22 道，搭档小屋 `191` SKU / `160` 仓容；⑥ `0d65dda` 退场星级与风水评分并升级蓝图 v2 任天堂尺度室内（`1ff0997` 以 `印记` 取代 `里数/里程+` 并加入 1 键番茄钟，`f2b7208` 新增全屏 3D 体素木雕工坊，`bf8a557` 加入陪伴聊天表现与 `ValleyDesktopCaps`）；⑦ 现行双人设计以 [maivalley-gameplay.md](../maivalley-gameplay.md) 为准。

> 新开局和旧存档的区别见[双人居住地的第一天](../acnh_phase_progress.md#双人居住地的第一天)，湖区、多房间搭档小屋、展台试穿、采购、仓储、轮换与角色接管见[双人居住地的日常](../acnh_phase_progress.md#双人居住地的日常)。本地活动间隔、取木采矿、七天收支验证、物资留用、住宅收纳、烹饪、休闲与事实手帐见[主角的自主生活](../acnh_phase_progress.md#主角的自主生活)。

住宅和户外使用同一套家具坐标。手动入座和自主活动都按模型的座位、坐垫顶面与实际朝向定位。取书、阅读、还书共用一次活动安排。休息时保存房间、床的实例编号和床位。详见[入座和休息](acnh-m0-m9-baseline.md#入座和休息)。

两位常住角色可以当面交谈。离线主角只用符号回应，离线管理者只在办理具体业务时使用口语台词。主角可按自己的审美试穿、换装和布置已解锁的住宅房间。主角在工坊里使用[衣橱里已有的衣物](acnh-m0-m9-baseline.md#体素角色与衣橱)。预览与实穿共用角色生成器，家具摆放与玩家共用通行和占地校验。

Agent 平时从角色观察中读取附近地形、行动和库存，需要辨认场景时再看一帧角色周围的游戏画面。取景独立于玩家镜头。步行到达、换房和鱼获都以游戏实际进度为准。

逛店后，主角可以沿实际路径回家摆放刚买的家具、开灯或上床休息。玩家可以从书架发起读书。主角、本地模拟和外部 Agent 共用寻路、取还书与落座过程。接入时先观察，角色原本在做的休闲活动可以持续到自然结束。玩家点选新行动时优先响应。身体状态用日常语言描述，物品、库存和余额保留实数，经历按本人手帐回顾。见[角色接入和交接](acnh-m0-m9-baseline.md#角色接入和交接)。

> **战略定位（为什么先做动森玩法基线）**：
> 旧自创原型已完整封存于 Git 分支 `archive/custom-gameplay-stage8`（tag `archive-pre-acnh-stage8`，commit `306f9b1`）。
> 本轮 M0–M9 工程的核心目的，是**以《集合啦！动物森友会》（ACNH 1.0–2.0）经过验证的核心生活玩法闭环作为 MaiValley 的坚实玩法地基**——在 **100% 保留并融合 MaiValley 原生暖羊皮纸 HD-2D 像素美学、类 RimWorld 自由镜头与纯点击交互、程序化 2D/3D 生成管线以及 AI-Native 外部 Agent + 离线自治双模灵魂**的前提下，先把采集、垂钓、捕虫、潜水、手作/料理、农耕/花卉杂交、居家扩建与室内外 3D 软装、商店/衣坊/咖啡角、地形改造、10 位伙伴共居与跨年/新春庆典全部打磨成高完成度可玩闭环，后续再在此地基之上迭代演进 MaiValley 独创玩法。
>
> **明确范围取舍**：
> - **暂缓不纳入当前地基**：大头菜期货市场、博物馆展馆（用户明确指示“大头菜和博物馆可以先不做”，代码通过 `MUSEUM_ENABLED = false` / `TURNIPS_ENABLED = false` 干净隔离），以及动森过度衍生的次要洋节；节庆重心优先打磨**跨年倒计时**与**春节「晴风迎春灯会」**。
> - **顾问治理**：总体架构 **Claude Opus 5.5**（额度耗尽时由 **Gemini 4 Carbon** 接棒）· 美学与 UI 工艺 **Gemini 4 Carbon** · 后端安全与实机像素终验 **GPT-6.3 Astra** · 大规模并行考古与精修子代理 **Gemini 4 Neon (XHigh)**。

---

## 1. 不可妥协工艺铁律（每阶段硬门禁）

1. **全量复用并升华 MaiValley 原生精品资产（M0–M9 永恒生效）**：
   - **原生 ±18° 左右斜看自由镜头 + 3× 亚像素无发糊上采样**（`IsleCameraRig`：`WASD`/方向键/中键平滑漫游、`Q`/`E` 与右键拖拽 `±18°` 左右斜看、滚轮缩放、绝不锁死在角色身上；`IsleCameraMode` 内开放自由构图与 `F3` 非破坏性 5 档太阳时刻预览）。
   - **46px 纹素锁步多向角色系统 + 实时穿搭烘焙**（唯一橙发初始角色**「麦麦」** `clover` + 28 键**「角色自定义」**工作室 `ValleyCharacterStudio` + `IsleCloset.bake_live_player_record` 实时合成衣橱服饰、自制像素衫与 4 顶节庆帽的 7 朝向与眨眼帧；严禁把早期开发演示预设角色直接塞进正式游戏）。
   - **全量生物与角色随身资产 2D 程序化始终面向摄像机**（`IsleCritterSpriteForge` + `ValleyFishGenerator`：全部鱼类、昆虫、海产、环境鸣禽/蝴蝶/蜻蜓/三花猫、手持工具、节庆宫灯/荧光棒及鱼缸展示统一为 `#422A2D`/`#231918` 暖描边 2D 像素纸片，经 `resident_sprite3d.gdshader` 始终朝向摄像机，零纯黑、零生硬方块 3D 模型）。
   - **自然斜坡湿沙海岸线、双层涌浪白沫与扇形自然崖边**（`IsleTerrainChunks` 4×4 细分海岸斜滩 + 水下延伸沙裙 + `acnh_water.gdshader` 浅滩碧水与双层 Voronoi 涌浪泡沫 + `meadow_grass.gdshader` 干金沙→潮润琥珀沙→湿沙天光反射与退潮沫迹；彻底消除笔直生硬的垂直暗色挡墙与草沙割裂边，所有高崖边缘采用世界坐标确定性扇形自然起伏）。
   - **144+ 调色板 `.glb` 建筑/家具组件 + `UgcProceduralAssetBuilder` 声明式 3D 锻造 + 三面墙可交互 `ValleyCurtains` 布艺窗帘与热菜蒸汽特效**。
2. **极简克制的游戏 UI 文案与千禧（Millennium）圆润硬件质感**：
   - `pure_black_px == 0`（全画面与全 UI 最深暖墨 `#231918`，严禁 `#000000`）。
   - **全游戏 UI 零解释副标题、零操作说明行、零注释废话**：彻底清除诸如“同步真实历法 · 选择海岛半球”“挑选一座合眼缘的海岛地形”“点击伙伴…”“（+1好感）”等一切开发味描述行、副标题与注释胶囊；只保留核心名称、图标、真实 3D 缩略图、像素图案预览、数值价格与 2–4 字干练按钮词。
   - **唯一货币单位 `G` 与去动森专有名词化**：全游戏货币统一由动森专有词剥离为通用 **`G`**（配套 `G 钱袋`、`金币兑换券`、`金币石`、`商业繁荣条例`，并由 `lint_valley_contracts.py` 机械门禁永久拦截动森专有货币词），后续持续以通用名词承载玩法系统。
   - **圆角键帽原生着色与顶栏呼吸间距**：自定义色块按钮（如手机 14 应用图标、包装礼盒格、选中/装备插槽）统一通过 `IsleMillenniumTheme.draw_tinted_keycap` 与圆角内槽绘制（严禁在圆角按钮上叠画直角 `draw_rect` 造成四角溢出）；所有带 `draw_module_header` 顶部分隔槽线的弹窗强制保留充足上下呼吸间距；`IsleCafeModal` 收紧为紧凑匀称比例，并为 4 款堂食与 4 款外带饮品分别雕刻独立 3D 杯具模型与缩略图。
   - **像素排版光学居中与呼吸留白**：全量 `>=12px` Zpix 非抗锯齿点阵字（M2 契约），统一使用 `IsleMillenniumTheme.text_baseline_y` 光学垂直居中、同排激活态齐平不塌陷、三分辨率（`1320×828`、`800×500`、`540×360`）零溢出零重叠。
   - **实时 3D 海港水上飞机登岛船票实景 (`IsleOnboardingUi`)**：登岛船票采用柔和暖光晕影框景，直接悬浮于实时运转的 3D 南岸海港闸楼、立体木栈桥、随风飘动风向袋、海面摇曳双浮筒水上飞机与涌浪沙滩微缩实景之上（支持半球季节实时 3D 切换预览）。
3. **零工具耐久**：全部工具（简陋/标准/金色工具、撑杆、梯子、星星棒）永不磨损、永不损坏（`durability_max = 0`），UI 零耐久条。
4. **类 RimWorld 智能点击与精确 3D 体积拾取**：
   - 单选项非交易目标左键点击直接寻路并执行（无需二次点单选项菜单）；多选项目标与明确确认型交易（如浪哲换扇贝）在点击处弹跳带双色图标的交互胶囊。
   - 室内外统一采用**精确 3D 射线对真实网格包围盒 (`mi.mesh.get_aabb()`) 最近深度 `t` 拾取**，彻底消除 `-28.5°` 俯角投影错位；进入任何建筑强制寻路至**南侧正门**（绝不绕到屋后）。
5. **AI-Native 外部 Agent + AI 程序化创造 3D 家具 + 离线自主生活**：
   - `IsleResidentGateway`（默认本地 TCP `127.0.0.1:19780`，兼容 `mai_valley_resident_sdk.py`）：支持独立居民令牌签发/吊销（可在 `IsleSettingsModal` 可视化管理）、租约心跳、写围栏隔离、20+ 海岛生活动作与 `craft_ugc_item` 声明式 3D 家具/物品程序化创造（S0–S7 八道安全校验 + 持久化幂等回执）。
   - 外部 AI 离线时，`IsleVillagerAutonomy` 自动无缝接管（`player > agent > autonomy`，`control_gen` 代次防冲突），驱动 10 位伙伴（注：属 M4 基线，现行双人常驻 `clover` 与 `starter_uchi` 见 [maivalley-gameplay.md](../maivalley-gameplay.md)）按性格作息散步、撑伞、夜提暖灯、长椅小坐、浇花、看书、赏鱼与社交。
6. **原子存档安全（`IsleSave` v1→v8 + `IsleSession`）**：
   - 独立存档 `user://isles/<slot>/isle.json`（`schema = "mai_valley_isle"`，`FORMAT_VERSION = 8`），完整 `v1..v8` 无损迁移链、嵌套事务 `rollback_only` 保护、跨模块双向一致性校验、损坏零覆写只读恢复与单调 UTC 防回拨高水位守卫。

---

## 2. 核心设计决策总表（D1–D13）

| 编号 | 决策域 | 落地方案 |
|---|---|---|
| **D1** | 岛屿尺度与流式分块 | `1 tile = 2.0m`，整岛 `112×96 tiles = 7×6 (42) acres`（每 acre `16×16`），相机/玩家周围 `3×3 acres` 流式激活，单 acre 增量重建 `< 25ms` |
| **D2** | 容器与物品账本 | 口袋 `20 → 30 → 40` 格、居家仓库 `80 → 5,000` 格、信箱与赛会保温箱；原子预留/回滚，单调递增序号防重放 |
| **D3** | 零工具耐久 | 全系工具 `durability_max = 0`，永久耐用，支持工作台刷漆改色与工具轮盘快捷切换 |
| **D4** | 现实时钟与 05:00 换日 | 1:1 本地时间同步 + `05:00` 幂等日结（`IsleDayRollover`）+ 单调 UTC 高水位防回拨校验 |
| **D5** | 原创角色与通用名词体系 | 唯一默认初始角色**「麦麦」** + **「角色自定义」** 28 键外观定制与像素手绘；100% 原创角色（零任天堂命名命中）；全游戏货币统一为 **`G`**（剥离动森专有名词，配套通用 `G 钱袋` / `金币兑换券` / `金币石` / `商业繁荣条例`，写入机械门禁） |
| **D6** | 千禧圆润 UI 与独立 3D 缩略图 | `IsleMillenniumTheme` 圆角机壳 + `draw_tinted_keycap` 原生圆角着色（零直角色块溢出）+ `IsleItemThumbBaker` 实时烘焙全道具及 4 堂食/4 外带独立咖啡杯具 `48×48` 3D 缩略图 |
| **D7** | 极简游戏化 UI 文案 | 全套弹窗与 HUD 零解释性副标题、零操作说明行、零注释胶囊，全部文字 `>=12px` Zpix 光学居中 |
| **D8** | RimWorld 自由镜头与点击 | 自由漫游镜头 + 单选项左键直达 / 多选项图标胶囊 + 室内外真 3D 射线包围盒最近深度拾取 + 建筑强制南门寻路 |
| **D9** | 2D 面向摄像机生物与随身物 | 鱼（复用 `ValleyFishGenerator` 形态/花色，缓存精度 `×10000`）、虫、海产、环境鸟猫及手持工具/灯笼/雨伞统一为 2D 暖描边像素纸片 |
| **D10** | 舒展室内与统一墙饰锚定 | 帐篷 `9.6×7.4m`、一阶屋 `12.4×9.2m`、二至七阶主厅 `15.6×11.2m`（最多 6 房间）；三面墙可开关 `ValleyCurtains` 窗帘；室内外双 3D 幽灵软装工坊 |
| **D11** | 自然斜滩浪花与实时海港船票 | 海岸 4×4 斜坡湿沙过渡 + 双层 Voronoi 涌浪泡沫 + 扇形自然高崖边；登岛船票叠加实时 3D 海港栈桥、水上飞机与四季海岸微风实景 |
| **D12** | AI-Native 共居与程序化 UGC | `IsleResidentGateway` TCP JSON-RPC + Python SDK + `IsleUgcValidator/Registry` (S0–S7) 程序化创造 3D 家具 + 离线 `IsleVillagerAutonomy` |
| **D13** | 节庆聚焦与范围收敛 | 重点打磨跨年倒计时与春节「晴风迎春灯会」（舞狮牌楼、压岁红封、宫灯、拜年作揖、年货抽签与除夕焰火），同步支持樱花/钓虫赛/夏夜花火等；暂缓大头菜与博物馆 |

---

## 3. L0–L7 生产代码分层拓扑（`valley/godot/scripts/isle/`）

```text
L7 UI (scripts/isle/ui/ + valley_character_studio.gd)
   ├── IsleUiRoot / IsleHud / IsleContextMenu / IsleDialogueBox / IsleOnboardingUi (实时3D海港船票)
   ├── IslePocketModal / IsleToolRingUi / IsleReactionsUi / IsleNookPhone (14应用双屏掌机)
   ├── IsleDiyModal / IsleShopModal / IsleNookStopModal / IsleHomeModal / IsleMailboxModal (收件箱+晴风晨报)
   ├── IsleTownHallModal / IsleVillagerModal / IsleGiftPickerModal / IsleAirportModal / IsleVisitorModal
   ├── IsleTailorModal / IsleDesignModal / IsleConcertModal / IsleCafeModal / IsleEventModal
   ├── IsleTerraformingBar / IsleInteriorDecorUi / IsleOutdoorDecorUi
   └── IsleCameraMode (自由构图+F3光影预览) / IslePhotoAlbumModal / IsleSettingsModal / ValleyCharacterStudio

L6 Social & Meta (scripts/isle/social/ + scripts/isle/meta/ + scripts/isle/agents/)
   ├── IsleVillagers (8性格×6爱好×解包版好感与相框) / IsleVillagerHouses (10栋独立3D室内)
   ├── IsleVillagerAutonomy (离线日程+雨伞/夜灯/落座+control_gen交接)
   ├── IsleResidentGateway / IsleUgcValidator (S0-S7) / IsleUgcRegistry (AI程序化3D创造)
   └── IsleNookMiles / IsleCritterpedia / IsleMailbox / IsleIslandEval (1-5星) / IsleHomeEval (风水评鉴) / IsleStarlight

L5 Facilities (scripts/isle/facilities/)
   ├── IsleOnboarding / IsleHome (帐篷→6房间+5000格仓库+窗帘状态) / IsleShop (T1/T2+热卖+收购箱)
   ├── IsleNookStop (签到/ABD/房贷/里数兑换/网购) / IsleTownHall (岛歌/岛旗/4条例) / IsleConstruction (5桥4坡道)
   └── IsleMysteryTour (素材离岛写围栏) / IsleTailor / IsleVisitors / IsleConcert / IsleCafe / IsleSeasonalEvents

L4 Activities (scripts/isle/activities/)
   ├── IsleFishing (DDA视线+鱼影试探咬钩) / IsleBugs (潜行/黄蜂群/狼蛛红绿灯) / IsleDiving (32海产+浪哲换珍珠)
   ├── IsleTrees (摇树/砍树/移栽) / IsleRocksAndDig (8连敲矿石/发光洞摇钱树/竹笋) / IsleSkyGifts (昼夜风向气球；气球与弹弓已于 1dfbb29 下线)
   ├── IsleDiy / IsleCustomization / IsleDesigns (16×16 & 32×32像素图案)
   └── IsleTerraforming (铺路/垒崖/开河瀑布/10类安全守卫) / IsleFlowerGenetics (8物种孟德尔杂交) / IsleFarming / IsleGyroids

L2–L3 World & Player (scripts/isle/world/ + scripts/isle/player/)
   ├── IsleClock / IsleDayRollover / IsleWeather / IsleTileMap (112×96) / IsleIslandGen (4候选岛型)
   ├── IsleTerrainChunks (42-acre分块+斜坡湿沙海岸+扇形崖边+水面涟漪) / IsleTileNav (A*寻路) / IsleSeaField
   ├── IsleWorldProps / IsleInteriorStage / IsleRoomLayout / IsleItemModelForge / IsleItemThumbBaker / IsleCritterSpriteForge
   └── IsleCameraRig / IslePlayerController / IsleMotor / IsleSwimState / IsleSwimMotor / IsleWallet / IsleStamina / IslePockets / IsleToolRing / IsleCloset

L0–L1 Core & Engine (scripts/isle/core/ + scripts/valley_*.gd + shaders/)
   ├── IsleKernel / IsleSession (原子事务) / IsleSave (v1→v8迁移) / IsleContentDB / IsleRng / IsleEventBus
   └── main_valley_v3 / ValleyCatalog / OutdoorBuildingBuilder / RoomShellBuilder / ValleyCurtains /
       ValleyCharacterMaker / ValleyFishGenerator / ValleyWeatherSystem / ValleyFauna / ValleyNature / ValleyToyboxSfx
```

---

## 4. M0–M9 完整里程碑交付矩阵

| 里程碑 | 核心机制交付 | 自动化门禁与实机验收 |
|---|---|---|
| **M0 底座** | `IsleSave`/`IsleSession` 原子事务与损坏只读保护、`112×96` `IsleTileMap`、42-acre `IsleTerrainChunks`、A* `IsleTileNav`、自由相机与纹素锁步移动 | `isle_m0_foundation_check.gd` (`32/32`) |
| **M1 登岛** | 4 套候选岛型生成、登岛船票（唯一初始形象「麦麦」+「角色自定义」+ 实时 3D 海港水上飞机背景）、搭帐篷、篝火命名、05:00 日结、口袋/里程/地图/护照/相机 | `isle_m1_arrival_check.gd` (`100/100`) |
| **M2 采集与生物** | 零耐久工具轮盘、DIY 手作与改色、6 矿石 8 连敲与摇钱树、真实动森 DDA 钓鱼与潜行捕虫（全 2D 面向摄像机生物）、气球礼物（已于 `1dfbb29` 下线）、活态生物图鉴 | `isle_m2_activities_check.gd` (`79/79`) |
| **M3 经济与居家** | 帐篷→6 房间住宅扩建与 5,000 格仓库、舒展真 3D 室内与家具互动、杂货铺 T1/热卖/收购箱、终端机 ABD/里数兑换/网购次日达、信箱 | `isle_m3_economy_check.gd` (`79/79`) |
| **M4 社区与 AI-Native** | `IsleResidentGateway` (19780) + Python SDK + S0–S7 AI 程序化 3D 家具创造 + `IsleVillagerAutonomy` 离线自治；10 位原创岛民与 3D 村民屋、市政厅（岛歌/岛旗/4 条例）、5 桥 4 坡道、素材离岛、表情轮盘 | `isle_m4_community_check.gd` (`108/108`) + `verify_isle_m4_sdk.py` (`11/11`) |
| **M5 衣坊、潜水与访客** | 云锦衣坊与衣柜、16×16/32×32 图案工坊、32 种海产潜水（双层 Voronoi 焦散 + 海獭浪哲）、5 位周常访客 + 星语流星夜许愿、杂货铺 T2 | `isle_m5_couture/ocean/visitors_check.gd` (`413/413`) |
| **M6 星级、音乐会与评鉴** | 1–5 星双轴岛屿评价（5★ 悬崖铃兰与金水壶）、周六弦音木吉他广场夜演与 12 张黑胶唱机、周日美家风水评鉴与奖杯 | `isle_m6_rating/hha_concert_check.gd` (`215/215`) |
| **M7 岛建、遗传、农耕与咖啡** | 岛屿规划师（铺路/垒崖/开河四向瀑布/10 类安全预检）、8 物种孟德尔花卉遗传（真蓝玫瑰 `2220` 与金玫瑰）、6 作物与 16 道厨房料理、9 族雨后音乐陶俑、3★ 潮音咖啡角（焙豆手冲与外带杯） | `isle_m7_terraforming/genetics_farm/gyroids_cafe_check.gd` (`223/223`) |
| **M8 新春跨年、2D 资产与压测** | 春节「晴风迎春灯会」& 跨年倒计时双旗舰节庆（含夏夜图案焰火/钓虫大赛/秋收冬夜）、全量角色随身资产 2D 化、单选项直触与真 3D 体积拾取、南门寻路、365 日长稳与故障注入压测、实时 TCP AI 伙伴生活演示 | `isle_m8_soak_events_check.gd` (`169/169`) + `demo_ai_resident_life.py` (`8/8`) |
| **M9 归档工艺融合与海岸/UI 精修** | 接回 28 键 `ValleyCharacterStudio`（「角色自定义」）、实时穿搭/节庆帽/图案衫烘焙、实时 3D 海港水上飞机登岛船票实景、相机自由构图+`F3` 光影预览+软木板相册、三面墙交互 `ValleyCurtains`（根治日光泄漏）、桌面原子搬运与室外 3D 软装工坊、跟随镜头雨雪落叶 Shader+水波纹+2D 飞鸟三花猫+材质脚步声、晴风晨报、设置与网关台、**海岸斜坡湿沙与双层涌浪过渡 + 圆角按钮原生着色 + 咖啡角堂食/外带各 4 款独立 3D 杯具 + 全游戏 UI 注释文案清零 + 全局货币统一为 `G`** | `isle_m9_heritage_polish_check.gd` (`245/245`) + `lint_valley_contracts.py --with-godot` (`7/7`) + Metal 三分辨率截图与 `.mp4` `pure_black_px == 0` |

---

## 5. 从动森基线向 MaiValley 原创玩法演进的接缝与去专有名词规范

当前 M0–M9（基线提交 `e52ec8f`）已完成“把动森核心生活玩法回环吸收为 MaiValley 稳固地基”的阶段使命。后续在此地基之上改造与叠加 MaiValley 原创玩法时，遵循以下规范与模块接缝：

1. **去动森专有名词进度与后续剥离索引**：
   - **已完成剥离并由机械门禁锁定**：
     - **货币体系**：全面剥离动森专有词，统一使用 **`G`**（钱袋：`1,000 / 10,000 / 99,000 G 钱袋`；礼券：`金币兑换券`；矿石：`金币石 / 金币巨岩`；市政条例：`商业繁荣条例`；里程碑称号：`海岛小金库 / 腰缠万贯的`），由 `lint_valley_contracts.py` M5/M6 永久拦截回退。
     - **角色与设定**：100% 原创阵容（唯一初始角色**「麦麦」** + **「角色自定义」**，无任何任天堂角色/组织命名命中）。
   - **后续改玩法时可继续剥离/替换的表层术语点位**（内部存档键名保持不变以确保旧档无损兼容，仅调整 UI/本地化展示层）：
     - `ABD`（现位于 `isle_nook_stop_modal.gd` / `isle_nook_stop.gd` / `isle_shop.gd` 信件与提示文案）→ 可统一替换为通用词**「储蓄终端 / 银行账户」**；
     - `里数 / 里程+`（`isle_nook_miles_modal.gd` / `nook_miles.json`）→ 可随原创目标系统演进为 MaiValley 专属生活点数或心愿印章；
     - `摇钱树 / 陶俑 / 风水评鉴` 等机制名词 → 可按 MaiValley 世界观自由重塑表层包装与规则。
2. **四大无损演进架构接缝**：
   - **存档演进接缝（`IsleSave` + `IsleSession`）**：当前 `CURRENT_VERSION = 8`（含早期 `v1` 登岛前旧档自动归一化兼容）；新增原创模块只需在 `IsleSave._init()` 追加 `register_migration(8, ...)` 并在 `IsleKernel.boot()` 注册模块，`lint_valley_contracts.py` M5 Gate A 会自动校验迁移链完整性。
   - **数据驱动配表接缝（`assets/isle_data/*.json` → `IsleContentDB`）**：物品、配方、生物、花卉基因、农耕料理、咖啡单品、岛民性格与节庆日历全部外置为纯 JSON 数据表，调整经济曲线或扩充新物种无需侵入底层状态机。
   - **AI-Native 共居与程序化创造接缝（`IsleResidentGateway` + `IsleUgcValidator/Registry` + `IsleVillagerAutonomy`）**：外部 AI Agent 动作集由 `ISLE_VERBS`、`isle_resident_gateway.gd` 与 `mai_valley_resident_sdk.py` 三方对齐（M4b 门禁自动校验）；新增原创玩法动作可同步暴露给外部 Agent 与本地离线自治日程。
   - **暂缓模块干净隔离**：`TURNIPS_ENABLED = false` 与 `MUSEUM_ENABLED = false` 已将期货与展馆入口彻底隔离，后续可直接移除或替换为 MaiValley 原创收藏、委托或邻里交换系统。

---

## 6. 文档真理源索引

- **总体架构与设计总纲**：[valley/docs/acnh_master_design.md](acnh_master_design.md)
- **全阶段推进与验收账本**：[valley/docs/acnh_phase_progress.md](../acnh_phase_progress.md)
- **分阶段设计与实施档案**：[M0.md](acnh-m0-m9-baseline.md#m0) · [M1.md](acnh-m0-m9-baseline.md#m1) · [M2.md](acnh-m0-m9-baseline.md#m2) · [M3.md](acnh-m0-m9-baseline.md#m3) · [M4.md](acnh-m0-m9-baseline.md#m4) · [M5.md](acnh-m0-m9-baseline.md#m5) · [M6.md](acnh-m0-m9-baseline.md#m6) · [M7.md](acnh-m0-m9-baseline.md#m7) · [M8.md](acnh-m0-m9-baseline.md#m8) · [M9.md](acnh-m0-m9-baseline.md#m9)
- **工程准则与门禁红线**：[valley/AGENTS.md](../../AGENTS.md)
- 后续在此地基之上新增或改造 MaiValley 原创玩法时，同步更新本总纲与阶段账本，保持“代码实现 = 自动化门禁 = 文档真理源”三位一体。
