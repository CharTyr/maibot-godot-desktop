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

- **实时 3D 海港登岛船票与角色自定义**：新档悬浮在实时运转的南岸海港闸楼、立体木栈桥、双浮筒水上飞机与自然斜滩涌浪实景上办理 4 步登岛船票（支持南北半球实时 3D 季节预览与 4 套 `112×96` 候选海岛小地图挑选）。默认搭载唯一橙发初始形象**「麦麦」**，可在船票、衣柜或梳妆镜随时打开 28 键**「角色自定义」**工作室（`ValleyCharacterStudio`，含五官/发型/挑染/穿搭/7 朝向像素手绘与 `MVOC2.` 造型码分享），并实时烘焙全姿态衣橱服饰、自制像素衫与节庆头饰。
- **类 RimWorld 自由漫游镜头与智能点击交互**：镜头默认自由漫游（`WASD`/方向键/鼠标中键平移、`Q`/`E` 或右键拖拽 `±18°` 左右斜看、滚轮缩放，绝不死锁角色）；左键空地 A* 寻路移动；**单选项非交易目标左键直接交互**，多选项目标与交易确认在点击处弹跳双色图标胶囊；室内外统一走精确 3D 射线包围盒最近深度拾取，进屋强制走建筑南侧正门。
- **零耐久工具、真实生态采集与全 2D 面向摄像机生物**：全系工具永不损坏（`durability_max = 0`）；完整实现动森式 DDA 视线鱼影试探/咬钩垂钓（复用 `ValleyFishGenerator` 多花色程序化 2D 像素鱼）、潜行捕虫/黄蜂群与吃药/狼蛛红绿灯、32 种深海生物潜水（`glsl-studies` 双层 Voronoi 像素焦散 + 海獭浪哲扇贝换珍珠）、矿石 8 连敲与发光洞摇钱树、8 物种孟德尔花卉基因杂交（含真蓝玫瑰 `2220` 与金玫瑰）、6 种农作物与 16 道热气腾腾的厨房料理、9 族雨后音乐陶俑；所有生物与角色手持/随身道具统一为暖描边 2D 像素纸片并始终朝向摄像机。
- **舒展真 3D 室内、可开关布艺窗帘与室内外双 3D 软装工坊**：从露营帐篷一路扩建至 6 房间双层/地下室住宅与 5,000 格仓库，配备后/左/右三面墙可点击开关的 `ValleyCurtains` 布艺窗帘与动态窗格阳光光束/浮尘；支持室内（桌面叠放原子联动移动/收起 + 撤销栈）与室外（`IsleOutdoorDecorUi`）双 3D 幽灵网格选位软装，以及杂货铺 T1/T2、云锦衣坊、16×16/32×32 图案工坊、服务处市政厅（岛歌/岛旗/4 条例/5 桥 4 坡道/1–5 星评级）、周六弦音广场吉他音乐会与 3★ 潮音咖啡角。
- **自然斜滩湿沙涌浪、镜头跟随天气与鲜活四季庆典**：海岸采用细分斜坡湿沙过渡、浅滩碧水与双层 Voronoi 涌浪泡沫，高崖采用扇形自然轮廓；`weather_particle.gdshader` 实时跟随相机焦点包裹全岛雨雪落叶花瓣，搭配 2D 像素鸣禽/蝴蝶/蜻蜓/广场酣睡三花猫与地形材质脚步声；重点覆盖**跨年倒计时**与**春节「晴风迎春灯会」**（舞狮牌楼、压岁红封、手持发光宫灯、全岛拜年作揖、年货抽签与除夕焰火）。
- **极简克制的游戏 UI 与通用名词体系**：采用圆润千禧硬件质感（`draw_tinted_keycap` 原生圆角按钮着色零直角溢出、顶栏充足呼吸间距）与实时烘焙 `48×48` 真实 3D 模型缩略图（含咖啡角 4 款堂食与 4 款外带独立 3D 杯具），全游戏 UI 彻底剔除解释性副标题、操作提示行与开发注释废话；剥离动森专有名词，全游戏货币统一为 **`G`**（配套 `G 钱袋`、`金币兑换券`、`商业繁荣条例`，并由契约门禁强制保障），严格适配 `1320×828`、`800×500` 与 `540×360` 桌面陪伴小窗零裁切。

## AI-Native 外部 Agent 接入与离线自主生活

正式世界内置 `IsleResidentGateway`（默认本地 TCP `127.0.0.1:19780`）与 Python SDK（`valley/tools/mai_valley_resident_sdk.py`）：

- **控制权优先级**：`玩家直接操作 > 外部 AI Agent 租约 (control_gen) > 本地离线自治 (IsleVillagerAutonomy)`。
- **可视化令牌管理**：可在游戏内「手机 → 设置 → 伙伴网关」一键查看端口状态、为指定岛民签发令牌（自动复制至剪贴板）或吊销令牌。
- **AI 程序化创造 3D 物品与家具**：外部 AI Agent 可提交声明式 3D 蓝图调用 `craft_ugc_item`，经 S0–S7 八道安全与美学门禁校验后直接在岛上生成并摆放可交互的 3D 家具。
- **离线标准生活**：当外部 AI 离线而游戏运行时，10 位原创岛民保持完整的性格作息、雨天撑伞、夜提暖灯、长椅小坐、浇花、读书、赏鱼与节庆互动。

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
