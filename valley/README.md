# Mai Valley

基于 **Godot 4.7.2 Forward+** 的 **AI-Native HD-2D 像素轻休闲原创角色（OC）海岛共居生活世界**。

当前 `valley` 主线以《集合啦！动物森友会》完整核心生活玩法回环作为 **MaiValley 的玩法地基**（M0–M9 全量闭环），100% 保留 MaiValley 原生暖色羊皮纸 HD-2D 像素美学、类 RimWorld 自由镜头与智能纯点击交互、程序化 2D/3D 生成管线，以及**外部 AI Agent 实时共居 + AI 程序化创造 3D 家具 + 离线自主生活**双模能力。

## 启动方式

用 Godot 4.7.2 打开 `valley/godot/project.godot`，或在仓库根目录运行：

```sh
# 正式游玩（新档默认进入实时 3D 海港水上飞机登岛船票值机流，存档落盘 user://isles/default/isle.json）
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot

# 临时沙盒试玩（不写入磁盘正式存档）
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot -- --volatile-world

# 直接跳过新档登岛引导进入已落成海岛（配合临时沙盒快速体验）
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot -- --volatile-world --isle-skip-onboarding
```

## 核心玩法地基与工艺特性

- **实时 3D 海港登岛船票与角色自定义**：新档悬浮在实时运转的南岸海港闸楼、立体木栈桥、双浮筒水上飞机与自然斜滩涌浪实景上办理 4 步登岛船票（支持南北半球实时 3D 季节预览与 4 套 `112×96` 候选海岛小地图挑选）。默认搭载唯一橙发初始形象**「麦麦」**（`clover`），搭档（`starter_uchi`）默认名**「搭档」**，登记时可从 7 个预设选外形并改名（≤12 字）。角色本体使用 3D 体素骨架 `VoxelActorRig`（旧 2D 立绘仅作兼容、不渲染）；可在船票、衣柜或梳妆镜打开**「角色自定义」**工作室（`valley_character_studio.gd`：3D 体素实时展示台，8 个朝向、6 种姿势，基础/发型/穿搭/手绘四个页签，手绘支持 8 图层与 PNG 导入导出），并实时烘焙衣橱服饰、自制像素衫与节庆头饰。
- **类 RimWorld 自由漫游镜头与智能点击交互**：镜头默认自由漫游（`WASD`/方向键/鼠标中键平移、`Q`/`E` 或右键拖拽 `±18°` 左右斜看、滚轮缩放，绝不死锁角色）；左键空地 A* 寻路移动；**单选项非交易目标左键直接交互**，多选项目标与交易确认在点击处弹跳双色图标胶囊；室内外统一走精确 3D 射线包围盒最近深度拾取，进屋强制走建筑南侧正门。撑杆可直接跨 1–4 格水面过河；L1↔L2、L2↔L3 的 1 阶崖可免工具直接跳上跳下，1 阶落差已无需梯子。
- **零耐久工具、真实生态采集与 3D/2D 混合资产**：全系工具永不损坏（`durability_max = 0`）；采矿（敲石头）仅限铲子，斧头只用于取木/砍树；气球与弹弓已于 `1dfbb29` 下线（移除 `diy_slingshot`/`diy_golden_slingshot` 配方、工具轮盘禁绑弹弓、商店弹弓位改为 `tool_shovel`、删除气球逻辑）。完整实现动森式 DDA 视线鱼影试探/咬钩垂钓（复用 `ValleyFishGenerator` 多花色程序化 2D 像素鱼）、潜行捕虫/黄蜂群与吃药/狼蛛红绿灯、32 种深海生物潜水（`glsl-studies` 双层 Voronoi 像素焦散 + 海獭浪哲扇贝换珍珠）、矿石 8 连敲与发光洞摇钱树、8 物种孟德尔花卉基因杂交（含真蓝玫瑰 `2220` 与金玫瑰）、6 种农作物与 16 道热气腾腾的厨房料理、9 族雨后音乐陶俑；手持工具、节庆手持道具与雨伞均为 3D 体素模型（`IsleVoxelToolForge`，右手握持），昆虫、海产与环境鸟/蝴蝶为程序化 3D 模型，仅鱼类与衣物图标为 2D 面片。
- **舒展真 3D 室内、可开关布艺窗帘与室内外双 3D 软装工坊**：从露营帐篷一路扩建至 6 房间双层/地下室住宅与 5,000 格仓库，配备后/左/右三面墙可点击开关的 `ValleyCurtains` 布艺窗帘与动态窗格阳光光束/浮尘；支持室内（桌面叠放原子联动移动/收起 + 撤销栈）与室外（`IsleOutdoorDecorUi`）双 3D 幽灵网格选位软装。双人居住地中，**搭档小屋**由玩家用选址包安放（广场中央 `2×2` 或草地 `3×3`，可迁移），共五室：一楼前厅 `main`（`16×18m`，收银柜台）、左门家具区 `left`、右侧服装区 `clothes`、右侧工具与杂货区 `right`（侧厅各 `26×20m`）与二楼搭档生活区 `upstairs`（`14×10m`），使用实体展柜、货架托盘与收银账本；旧版纯 UI 商店/访客/演出/咖啡角弹窗已从 UI 树摘除（`isle_ui_root.gd:544-547`）。
- **自然斜滩湿沙涌浪、镜头跟随天气与鲜活四季庆典**：海岸采用细分斜坡湿沙过渡、浅滩碧水与双层 Voronoi 涌浪泡沫，高崖采用扇形自然轮廓；`weather_particle.gdshader` 实时跟随相机焦点包裹全岛雨雪落叶花瓣，搭配程序化 3D 鸣禽/蝴蝶/蜻蜓、广场酣睡三花猫与地形材质脚步声；重点覆盖**跨年倒计时**与**春节「迎春灯会」**（舞狮牌楼、压岁红封、手持发光宫灯、全岛拜年作揖、年货抽签与除夕焰火），并配备**每日晨报**。
- **极简克制的游戏 UI 与通用名词体系**：采用圆润千禧硬件质感（`draw_tinted_keycap` 原生圆角按钮着色零直角溢出、顶栏充足呼吸间距）与实时烘焙 `48×48` 真实 3D 模型缩略图（含咖啡角 4 款堂食与 4 款外带独立 3D 杯具），全游戏 UI 彻底剔除解释性副标题、操作提示行与开发注释废话；剥离动森专有名词，全游戏货币统一为 **`G`**（配套 `G 钱袋`、`金币兑换券`、`商业繁荣条例`，并由契约门禁强制保障），严格适配 `1320×828`、`800×500` 与 `540×360` 桌面陪伴小窗零裁切。

## AI-Native 外部 Agent 接入与离线自主生活

正式世界内置 `IsleResidentGateway`（默认本地 TCP `127.0.0.1:19780`）、`WebSocketPeer` 外连桥接（`a69a841` 已完成，配合 `valley/tools/mai_valley_ws_relay.py`，默认 `--ws-port 19781 --tcp-port 19780`；走中继时游戏加 `--no-resident-gateway --resident-ws=ws://127.0.0.1:19781/game`）、Python SDK（`valley/tools/mai_valley_resident_sdk.py`）与 MCP 服务（`serverInfo.version = 1.4.0`，支持 `MAIVALLEY_RESIDENT=both` 单进程双角色）：

- **控制权优先级**：`玩家直接操作 > 外部 AI Agent 租约 (control_gen) > 本地离线自治`（主角由 `isle_hero_life.gd` 负责，搭档由 `isle_villager_autonomy.gd` 负责）。
- **可视化令牌管理**：可在游戏内「手机 → 设置 → 伙伴接入」一键查看端口状态、为主角（`clover`）或搭档（`starter_uchi`）签发令牌（自动复制至剪贴板）或吊销令牌。
- **AI 程序化创造 3D 物品与家具**：外部 AI Agent 可提交声明式 3D 蓝图调用 `create_ugc_item`，经 S0–S7 八道安全与美学门禁校验后生成 3D 家具（每人每日配额 3 件；主角成品入袋或存入家庭仓库，搭档成品存入个人背包）。
- **离线标准生活与常驻规模**：每个居住地只有主角（`clover`）与搭档（`starter_uchi`）两位常驻角色；旧「10 位原创岛民」只属于 M4 基线和旧测试场景。外部 AI 离线而游戏运行时，两位常驻维持作息、雨天撑伞、夜提暖灯、长椅小坐、浇花、读书与赏鱼。MCP 出售 `sell_pocket` 须在前厅 `main` 调用，`start_activity` 支持 `read`/`sit`/`rest`/`sleep`/`stroll`/`view`/`shop`/`decorate`。

## 自动化验证与门禁

```sh
# 1. 全仓库机械契约总门禁（M1–M7：零纯黑、像素字体、角色表、RPC/SDK 对齐、编译/UID、极简 UI 文案、拓扑预算）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 2. 核心里程碑无头回归（M0..M9 共 16 套，示例）
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m1_arrival_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m8_soak_events_check.gd -- --no-resident-gateway
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s tools/isle_m9_heritage_polish_check.gd -- --no-resident-gateway

# 3. 外部 AI 居民 SDK 契约与实时 TCP 生活演示
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_m4_sdk.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/demo_ai_resident_life.py
```

完整架构总纲、范围取舍与 M0–M9 阶段档案详见 [valley/docs/README.md](docs/README.md) 与 [valley/docs/acnh_master_design.md](docs/acnh_master_design.md)。
