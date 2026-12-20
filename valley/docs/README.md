# Mai Valley 文档总索引

> **当前玩法设计**见 [MaiValley 原创玩法决定](maivalley-gameplay.md)。玩家和 Agent 共同维护[角色档案](maivalley-gameplay.md#7-角色档案与成长)，[家园随生活需要发展](maivalley-gameplay.md#家园随生活需要发展)，对外交流拓展世界。下方 M0–M9 记录现有实现，早期原型单独归档。

[待讨论的玩法](maivalley-open-questions.md) · 两人日常、对外出行与公共广场。

[待办](TODO.md) · 违反规则的实现、已知缺陷和待清理的测试。

[新开局实现进度](acnh_phase_progress.md#双人居住地的第一天) · 登记搭档、码头领取物资、鼠标选址、搭档小屋安放和建设入口。

[双人居住地的日常](acnh_phase_progress.md#双人居住地的日常) · 湖区、角色自定义、搭档小屋实物买卖、3 槽存档、主角自主生活与 Agent 接管。

[世界、操作与表现](acnh_phase_progress.md#世界操作与表现) · 伐树与树桩、铲子采矿、撑杆过河与崖跳、蓄力钓鱼、出行、口袋与印记、体素动作、室内光照与掌机界面。

[V1 路线与架构体检](maivalley-v1-roadmap-and-architecture.md) · 2026-12-20 的架构、性能与路线草案。与玩法决定冲突时以玩法决定为准。

[角色接入说明](../tools/resident_agent/README.md) · Agent 接入包、MCP、WS 中继与动作参数。

> **M0–M9 实现基线**：以《集合啦！动物森友会》完整核心生活玩法回环作为 **MaiValley 的玩法地基**（M0–M9 全量闭环），100% 保留 MaiValley 原生 HD-2D 暖色像素美学、类 RimWorld 自由镜头与纯点击交互、程序化 2D/3D 生成管线以及 **AI-Native 外部 Agent + 离线自治双模系统**。早期自创原型已封存于 `archive/custom-gameplay-stage8`（`306f9b1`）。

[角色成长与现有实现对照](maivalley-baseline-review.md) · 两套运行路径、钓鱼与赠礼实测、旧规则冲突、设计建议。

[早期原型复用实验](maivalley-prototype-reuse.md) · 搭档小屋（原「管理小屋」）实物交易、角色经历、存档迁移和已知冲突。

## 一、核心玩法地基总纲与阶段档案（M0–M9）

- **[动森核心玩法地基 · 总体架构与设计总纲](acnh_master_design.md)**：战略定位、范围取舍（暂缓大头菜/博物馆、聚焦跨年与春节）、不可妥协工艺铁律、D1–D13 顶层决策、`scripts/isle/` L0–L7 分层拓扑，以及**向 MaiValley 原创玩法演进的架构接缝与去动森专有名词规范（货币统一为 `G`）**。
- **[全阶段推进与验收账本](acnh_phase_progress.md)**：M0–M9 各阶段 Commit、自动化门禁数字、顾问终审记录与视觉验收摘要。
- **分阶段设计与实施档案（`acnh_phases/`）**：
  - [M0.md](acnh_phases/M0.md)：绞杀者底座、`IsleSave`/`IsleSession` 原子事务、`112×96` 地图与 42-acre 分块、自由镜头与 A* 寻路。
  - [M1.md](acnh_phases/M1.md)：4 候选岛型生成、实时 3D 海港水上飞机登岛船票、唯一初始形象「麦麦」与「角色自定义」、搭帐篷与篝火命名、千禧硬件 UI 与双屏掌机。
  - [M2.md](acnh_phases/M2.md)：零耐久工具轮盘、DIY 手作与刷漆改色、矿石 8 连敲与摇钱树、DDA 钓鱼与潜行捕虫、活态生物图鉴（气球与弹弓已于 `1dfbb29` 下线）。
  - [M3.md](acnh_phases/M3.md)：帐篷→6 房间住宅扩建与 5,000 格仓库、舒展真 3D 室内与交互家具、杂货铺 T1/热卖/收购箱、终端机 ABD/里数兑换/网购与信箱。
  - [M4.md](acnh_phases/M4.md)：AI-Native `IsleResidentGateway`（端口 `19780`）+ S0–S7 AI 程序化 3D 家具创造 + `IsleVillagerAutonomy` 离线自治、10 位原创岛民（M4 基线，现行为双人）与 3D 村民屋、服务处市政厅（岛歌/岛旗/4 条例）、5 桥 4 坡道、素材离岛。
  - [M5.md](acnh_phases/M5.md)：云锦衣坊与家用衣柜、16×16 & 32×32 像素图案工坊、32 种深海生物潜水与 Voronoi 焦散、5 位周常访客与星语流星夜、杂货铺 T2。
  - [M6.md](acnh_phases/M6.md)：1–5 星双轴岛屿评价（5★ 悬崖铃兰与金水壶）、周六弦音木吉他广场夜演与黑胶唱机、周日美家风水评鉴。
  - [M7.md](acnh_phases/M7.md)：岛屿规划师地形改造（铺路/垒崖/开河瀑布/10 类安全守卫）、8 物种孟德尔花卉杂交、6 作物农耕与 16 道料理、9 族雨后音乐陶俑、3★ 潮音咖啡角。
  - [M8.md](acnh_phases/M8.md)：春节「迎春灯会」与跨年倒计时双旗舰节庆（含夏夜图案礼花与四季赛会）、全量生物与角色随身资产 2D 面向摄像机管线（现已改为 3D 体素，仅鱼保留 2D）、单选项直触与真 3D 体积拾取、365 日长稳与故障注入压测。
  - [M9.md](acnh_phases/M9.md)：归档精品资产全量融合（28 键「角色自定义」`ValleyCharacterStudio`、实时穿搭/节庆帽/图案衫烘焙、实时 3D 海港水上飞机登岛船票、自由构图拍立得+`F3` 光影预览+软木板相册、三面墙交互 `ValleyCurtains`、桌面原子搬运与室外 3D 软装工坊、镜头跟随天气 Shader/水面涟漪/2D 飞鸟三花猫/材质脚步声、每日晨报、设置与 AI 网关台、海岸斜坡湿沙涌浪过渡、圆角按钮原生着色、咖啡角堂食/外带各 4 款独立 3D 杯具、全游戏极简 UI 文案清零与货币统一为 `G`）。
- **[工程准则与门禁红线](../AGENTS.md)**：跨会话必须遵守的设计、交互、视觉、文案与验证规范。

## 二、历史归档参考（Pre-ACNH Stage 1–8）

- [早期基础玩法设计记录](gameplay-foundation.md) · [早期第一阶段拆解](gameplay-phase-1.md)（对应归档分支 `archive/custom-gameplay-stage8`，其中的角色工坊、窗帘光束、天气水体 Shader、飞鸟猫咪声景与相册等精品工艺已于 M9 全量升级合入 `scripts/isle/` 主线）。

## 三、主线自动化验证矩阵

```sh
# 1. 全仓库机械契约门禁（M1–M7：零纯黑、像素字体、角色规范、RPC/SDK 对齐、编译/UID、极简 UI 文案与禁词、拓扑预算）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 2. M0–M9 基线 16 套 Godot 无头回归（断言数以实际运行为准；isle_m2_activities_check 仍含已下线的气球与弹弓用例）
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/character_validator.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m0_foundation_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m1_arrival_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m2_activities_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m3_economy_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m4_community_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m5_couture_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m5_ocean_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m5_visitors_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m6_rating_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m6_hha_concert_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m7_terraforming_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m7_genetics_farm_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m7_gyroids_cafe_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m8_soak_events_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m9_heritage_polish_check.gd -- --no-resident-gateway

# 3. 双人主线回归（何时运行见 ../AGENTS.md）
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_household_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_daily_life_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_gathering_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd -- --tent
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd -- --week
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_full_day_check.gd -- --week --island
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_seating_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_home_routine_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_resident_edges_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_agent_handoff_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_voxel_wardrobe_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_save_system_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_collision_overlap_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_pickup_interaction_anim_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/umbrella_check.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/character_maker_check.gd

# 4. 外部 AI 居民网关（19780 / WebSocket 多路复用桥接）与 MCP 双角色端到端套件
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_agent.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_m4_sdk.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_resident_protocol.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_agent_overhaul_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/demo_ai_resident_life.py

# 5. 历史 V2 原型导演守护进程契约（端口 19770，仅 --rpc-daemon-test / --legacy-world 挂载，与主线 19780 身份隔离网关严格分离）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_sdk_contract.py
```
