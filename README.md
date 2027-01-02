<div align="center">

<img src="docs/assets/maivalley_readme_wordmark.png" alt="MaiValley" width="444" height="140" />

### 麦麦谷 · MaiValley

**基于 Godot 4.7.2 构建的 AI-Native HD-2D 像素海岛与湖区共居世界**

[玩法设计](docs/maivalley-gameplay.md) · [视觉与交互规范](docs/aesthetic-foundation.md) · [系统规格账本](docs/phase_progress.md) · [外部 Agent 接入](tools/resident_agent/README.md) · [MaiBot 伴随插件](tools/maibot_plugin/maivalley_companion/README.md) · [联机房间服](harbor-worker/README.md) · [网页版构建](web/README.md) · [文档与测试索引](docs/README.md)

</div>

---

在 **MaiValley** 里，玩家没有绑定的个人替身、专属钱包或私人口袋——你是**屏幕外的陪伴者**。

每座家园从主角与搭档两位居民起步，最多可扩展至 **8 位常驻可控居民**与 **32 栋自由建筑**（含住宅与空置公共场所、自营小店及户外摊位，配套全家园共享仓库与冰箱、右侧双联结伴头像栏、6 项长期分工与避开私宅的渡口游客）。你可以随时接管任意一位居民去挥铲、垂钓、创菜、砌筑街巷，也可以松开手，让外部 **AI Agent** 或 **MaiBot** 住进他们的日常；工作时还能从翻盖掌机一键切入透明置顶的**同局桌宠模式**，让世界在屏幕一角安静运转。

---

## 核心理念

- **同角色三态共生，零戏精打扰**
  控制权严格遵循 `玩家 > 在线 Agent > 本地自治` 单调抢占。你上手时 `140ms` 输入缓冲与 `0ms` 高频快捷键即刻响应；AI 在线时自主起居、社交、记手帐与布置庭院；无 AI 接入时保持克制静默（绝不刷预设口水台词泡）；游戏关闭后仅推进日历、天气与作物生长，不扣饱腹、不腐坏食物。
- **零耐久、零评比、零债务压力**
  全部 `18` 种工具永不磨损，帐篷可以一直住下去。没有家装星级打分、没有移居债务锁、没有角色好感数值条——切磋与建造只服从你自己的节奏。
- **晴空整数像素箱庭与物理声景**
  主世界恒锁 `16.0 px/m` 正方形整数像素与 `#422A2D` `1px` 选择性描边，全画面零纯黑死块（`#000000 == 0`），桌面 `Forward+` 与网页/移动端 `gl_compatibility` 跨端视觉对齐；配合室内外门窗与 `1m` 体素墙体实时低通**声音遮挡**、**5 级音频优先级混音**与无弹窗情境化**隐形引导**。

---

## 世界概览

### 1. 双地貌家园、联排街巷与 1m 方块砌筑
- **海岛与湖区双地貌**：各含 `6` 种有机水岸布局（`112×96` 格），首日全图可达并保底成片临水宅地与开阔草甸；漫步时遵循 **40 秒微好奇心节拍**，自然浮现潮间带、林冠与邻里微互动。
- **自由镜头直刷营造**：铺路、造陆、筑崖、水系改造与 `5` 桥 `4` 坡建设支持 `64` 步撤销/重做，材料按「口袋优先、家仓补齐」自动联扣；个人庭院归属随房屋搬迁动态划分，放弃草案保留 `30s` 持久反悔期。
- **联排建筑与天台登顶**：住宅与街铺支持东西向 `0` 格共墙联排（室内共墙自动收起外窗转为暖光拱龛）、南北 `6` 档阳光退台，平顶围栏户型支持室内天窗登顶布置空中花园。
- **首日开放 `224×192×12` 全岛 `1m` 方块砌筑**：`9` 种材质 × `10` 种形态与 `6×6×6` 结构印章，`U` 键开启坡顶阁楼圈梁与方块屋顶透视，`V` 键切换 `-75°` 垂直营造俯视。

### 2. 二头身体素衣橱、皮肤直导与手作工坊
- **职责分明的形象体系**：家用衣柜负责日常换装与印花叠印（`120` 件服饰、`31` 款独立 3D 廓形、`9` 色染制），梳妆台负责容貌与模块化 3D 发型（`23` 款四槽发型、`15` 色发染），图案工坊负责 `16×16` / `32×32` 绘制，修容绝不覆盖身上穿搭。
- **体素皮肤 PNG 拖入直导**：直接拖入标准 `64×64` / `64×32`（含高清双层）体素角色皮肤 PNG，自动映射二头身肤色眉眼、立体发饰并量化生成可复用的服装贴花。
- **实体逛店与木雕创作**：五房间**搭档小屋**陈列 `236` 款立体商品，支持原地点击实物价签购买与步入式试衣间整套结算；DIY 工作台可进入全屏 **3D 体素木雕工坊**。

### 3. 四季生态、系统性化学反应与 3D 自由创菜
- **跨系统自然联动**：`38` 种昆虫、`32` 种海产与飞鸟均为 3D 有机雕塑，鱼类采用动态 2D 侧视剪影；`1` 阶矮崖免工具直跳，持铲首下清采地表野花、次下挖坑；`1m` 体素屋檐与天幕真实挡雨护住干土，露天降雨自动润土浇灌农田。
- **3D 灶火转盘自由创菜**：除 `32` 道经典食谱外，灶台默认开放自由创菜——`5` 种烹饪手法 × `4` 种器皿釉色 × `4` 种摆盘 × `1–4` 样食材（跨口袋/冰箱/仓库直取），自动涌现 `10` 类有真实内腔壁厚的立体盛具与热菜香气场（雨天屋檐下香气聚拢并吸引附近居民驻足反应），可收录 `48` 道私房菜谱。

### 4. AI Agent 共居、MaiBot 伴随与同局桌宠
- **外部 AI Agent 原生网关**：内置回环 TCP（`127.0.0.1:19780`）、WebSocket 中继（`19781`）、Python SDK 与 **stdio MCP `1.4.0`**，玩家与 Agent 共用同一套底层寻路、物理与库存规则；提供按需 `576×360` 第一视角 `look` 截图与每位居民独立的 `<= 8,192` 字主观 Markdown 档案。
- **MaiBot 伴随接入**：「系统设置 → 麦麦接入」直连 MaiBot WebUI 与 Remote Desktop Pet v1 协议，按存档槽与居民硬隔离；桌面读屏与应用感知默认关闭，发送前强制预览确认，撤权即时作废在途任务，密码与凭据零落盘。
- **同局透明桌宠**：从翻盖掌机第 2 页「桌宠」一键化为无边框置顶像素窗（`6` 档整数缩放，自带独立轮廓描边与右键聊天抽屉），后台自动冻结主岛 3D 视口渲染并在静置 `1.8s` 后降至 `12 FPS`，同局模拟、AI 租约与自动存档持续运行。

### 5. 公共海港、家园实时串门与 UGC 棋牌桌游
- **公共海港**：派遣任意可控居民出海（留守居民继续本岛生活）。[harbor-worker/](harbor-worker/README.md) 基于 Cloudflare Workers + SQLite Durable Objects 构建，支持 `2..99` 人弹性分流房间（默认 `24` 人、`50s` 断线保位）、可步入的 `26×20m`「潮音咖啡馆」（`28` 座）、`48` 席跨年合影台同步倒数快门、近场空间听觉与 `0 G` 署名赠礼。
- **家园实时串门**：屋主开门接待最多 `8` 位访客，采用 `< 2 KB` 根清单与白名单分块公开快照（零私仓/档案/钱包泄漏），支持单客 `默认 / 协助 / 完全` 三档权限、搭档小屋孤品抢购与广场公告栏留言，断线或崩溃重启均由服务端双阶段收据对账保护。
- **通用 UGC 桌游盒**：可随身携带、摆放或赠送的独立桌游盒，支持一盒多玩法、自由/规则双模式、`64` 步原子回退与 3D 微缩棋盘；内置示范盒**《潮桥湾》**（「潮汐航标赛」与真暗牌「海湾暗牌局」），联机时由服务端权威裁定并按席位裁剪私有底牌，AI Agent 可通过 `tabletop` 动词同台创作者试玩或组局对弈。

---

## 快速启动

需安装 **Godot `4.7.2-stable`**（桌面端默认 `Forward+`，网页与移动端 `gl_compatibility`）。用编辑器直接打开 [`godot/project.godot`](godot/project.godot)，或在仓库根目录通过命令行启动：

```sh
# macOS 示例（Linux / Windows 请替换为本机 godot 可执行文件路径）
export GODOT_BIN="/Applications/Godot.app/Contents/MacOS/Godot"

# 1. 正式游玩（千禧显示器开机自检 → 实时 3D 码头标题页 → 3 槽卡带选档）
"$GODOT_BIN" --path godot

# 2. 临时沙盒试玩（内存态运行，不写入磁盘正式存档）
"$GODOT_BIN" --path godot -- --volatile-world

# 3. 快速直达测试岛（跳过新档登记引导）
"$GODOT_BIN" --path godot -- --volatile-world --isle-skip-onboarding
```

<details>
<summary><strong>常用命令行启动参数速查</strong></summary>

| 参数 | 说明 |
| :--- | :--- |
| `--isle-slot=<slot_1\|slot_2\|slot_3>` | 指定加载或写入的存档槽位 |
| `--isle-layout=<0..5>` / `--isle-seed=<n>` | 指定开局地貌布局（自动跳过引导）与随机种子 |
| `--isle-hemi=north\|south` / `--isle-sim-utc=<sec>` | 覆盖南北半球或模拟时钟基准 |
| `--free-wardrobe` | 开启开发选项「全服饰选搭（开发）」（等同 Web `?free_wardrobe=1`） |
| `--resident-port=<port>` / `--resident-ws=<ws://...>` | 指定外部 Agent 回环 TCP 端口（默认 `19780`）或 WS 中继地址 |
| `--no-resident-gateway` | 关闭本地外部 Agent 网关监听 |
| `--harbor-url=<url>` | 指定自定义公共海港与串门 Worker 服务地址 |
| `--no-startup-save-select` / `--dev-mode` | 跳过启动选档页或启用开发调试入口 |

</details>

## Android 测试包

使用 Godot 4.7.2 和对应的官方导出模板，在编辑器的 Android 导出设置中指定 JDK 和 Android SDK。首次签名需要能通过 `JAVA_HOME` 或 `PATH` 找到 `keytool`。在仓库根目录运行以下命令，可用 `--godot` 指定编辑器路径。

```sh
python tools/build_android_test.py
adb -s <设备序列号> install -r dist/android/MaiValley-Android-test.apk
```

测试包为横屏版，含 ARM64 和 x86_64，包名为 `com.maivalley.game.test`。构建脚本使用本机 `~/.android/maivalley-test.keystore`，仅供测试。覆盖安装需要沿用这份签名，卸载会移除本机存档。脚本会临时写入并恢复导出预设，请勿与其他平台同时导出。

安卓优先使用 Vulkan Mobile，先显示选档界面，再加载岛屿。地面根据附近的树冠和建筑占地绘制固定方向的像素投影，暂时关闭方向光实时阴影贴图和植被自动摆动。保留踩踏和摇树动画。雪地与水深色阶使用固定在地图上的抖色纹理。岸线位置固定，浪花缓慢变亮变暗，保留互动涟漪。桌宠悬浮窗和桌面感知在安卓不可用。

轻点有多个操作的物件即可展开菜单。空手轻点可摇的成年果树即可摇树。装备斧头后可选「取木」。只有一项普通操作时，轻点直接执行。

在安卓端点左上角齿轮，再点设置左上角的「界面大小」，可循环切换标准、放大和紧凑。选择保存在本机，独立于家园存档。单指拖动平移，双指捏合缩放，双指旋转可在限定角度内斜看。长按地面或物件打开互动菜单，持竿时长按蓄力。掌机应用区和多页货架可左右滑动翻页。安卓返回键沿用当前界面的取消操作。

---

## 操控速查

MaiValley 采用**自由漫游镜头 + 鼠标点击寻路**设计（键盘方向键用于平移视野，不绑死角色移动）：

| 操作 | 功能 |
| :--- | :--- |
| `WASD` / `方向键` / `鼠标中键拖动` | 自由平移镜头（静止 `12s` 后柔和回跟当前角色，`Home` 键立即回中切换跟随） |
| `Q` `E` / `,` `.` / `鼠标右键拖动` | `±18°` 左右斜看窥视屋檐与街巷纵深 |
| `滚轮` / `触控板双指捏合与纵滑` | 视野缩放与列表滚动 |
| `鼠标左键` | 地面 A* 寻路移动；单选项目标一键直触；非自家建筑一键进正南门；快速双击（`400ms`）直达首项非破坏互动 |
| `Tab` / `I` / `M` / `R` | 打开翻盖掌机（`16` 款应用） / 口袋背包 / 地图 / 表情轮盘 |
| `B` / `U` / `V` | 开关家园营造与 `1m` 砌筑栏 / 透视屋顶（`KEY_U`） / `-75°` 垂直营造视角（`KEY_V`） |
| `Ctrl+Z` / `Ctrl+Y` | 地形、室外摆设与室内装修撤销 / 重做（上限 `64` 步） |

---

## 仓库结构

```text
MaiValley/
├── godot/                 # Godot 4.7.2 客户端主工程（279 个业务脚本、双卡通着色器、体素/音频资产与 131 个引擎工具脚本）
├── harbor-worker/         # Cloudflare Workers + SQLite Durable Objects 公共海港与实时串门权威房间服
├── web/                   # WebGL2 单线程 .gzp 预压缩流式加载壳层（shell.html）与 Cloudflare Pages 配置
├── tools/                 # 7 项机械契约门禁、全量回归调度器、外部 Agent SDK / MCP 1.4.0、MaiBot 插件与多端发版脚本
├── blender/ & assets_raw/ # 程序化 3D 建筑/器物套件生成与 39 色带调色板烘焙流水线
├── docs/                  # 玩法决定、美学规范、系统规格账本与历史方案归档
└── .agents/skills/        # 项目核心工程技能（design-principles / project-goals / empirical-research）
```

> 动手开发、重构或做性能优化前，请先阅读三大项目工程技能：
> [`design-principles`](.agents/skills/design-principles/SKILL.md)（8 条设计铁律与历次踩坑红线） · [`project-goals`](.agents/skills/project-goals/SKILL.md)（全局与 9 大子系统实测指标账本） · [`empirical-research`](.agents/skills/empirical-research/SKILL.md)（最小隔离探针实证流程）

---

## 自动化门禁与实测验证

全仓配备 **7 项机械契约门禁**（`M1` 纯黑底线、`M2` 像素视口与跨端着色器、`M4/M4b` 资产与三端动词对齐、`M5` 编译/UID/34 模块定容、`M6` 反 Slop 排印与双层图标、`M7` 场景拓扑预算、`M8` 配表与 Web 原生守卫）、**116 套 Godot 引擎级回归与属性/破坏压力测试**，以及 **79 项 Harbor Worker 单元与真机 Durable Objects 测试**。

```sh
export GODOT_BIN="/Applications/Godot.app/Contents/MacOS/Godot"

# 1. 机械契约门禁（7/7：M1、M2、M4 含 M4b、M5、M6、M7、M8）
python3 tools/lint_valley_contracts.py --with-godot

# 2. 一键核心构建与回归（加 --full 跑满全部 116 套引擎检查，含 10,000 破坏机器人、1,050 场桌游博弈与 200 礼炮车压测）
./tools/build_all.sh
SKIP_BLENDER=1 ./tools/build_all.sh --full

# 3. 外部 AI 网关、MaiBot 伴随、公共海港、UGC 桌游与实时串门多进程联机端到端验收
python3 tools/verify_isle_agent.py
python3 tools/verify_maibot_companion_e2e.py
python3 tools/verify_harbor_multiplayer_e2e.py
python3 tools/verify_tabletop_harbor_e2e.py
python3 tools/verify_home_visit_multiplayer_e2e.py
```

完整的分模块测试命令与 Harbor Worker 隔离测试说明详见 [`docs/README.md`](docs/README.md)。

---

<sub>早期独立 `.NET` 版 `MaiBot.Godot` 桌宠工程已归档至 <a href="archive/legacy-dotnet-pet/"><code>archive/legacy-dotnet-pet/</code></a>。</sub>
