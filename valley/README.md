# Mai Valley

基于 **Godot 4.7.2**（桌面 `forward_plus` / Web 与移动端 `gl_compatibility`）的 **AI-Native HD-2D 像素轻休闲原创角色（OC）海岛与湖区共居生活世界**。

采用「屏幕外的陪伴者」设计：每个家园从主角（`clover`）与搭档（`starter_uchi`）起步，支持扩展至最多 **8 位常驻可控居民**与 **8 栋玩家住宅**（`IsleSave v9`），集**外部 AI Agent 实时共居 + 官方同局桌宠 / MaiBot 伴随 + 公共海港多人联机与实时串门 + 家园/海港通用 UGC 棋牌桌游 + 联排建筑与 1m 方块砌筑 + 离线克制自治**于一体。

- 项目设计铁律、量化指标与实证工作流：[../.agents/skills/design-principles/SKILL.md](../.agents/skills/design-principles/SKILL.md) · [../.agents/skills/project-goals/SKILL.md](../.agents/skills/project-goals/SKILL.md) · [../.agents/skills/empirical-research/SKILL.md](../.agents/skills/empirical-research/SKILL.md)
- 美学与像素视觉规范：[docs/aesthetic-foundation.md](docs/aesthetic-foundation.md)
- 玩法决定：[docs/maivalley-gameplay.md](docs/maivalley-gameplay.md)
- 实现进度与详细规格：[docs/phase_progress.md](docs/phase_progress.md) · 待办与远期议题：[docs/TODO.md](docs/TODO.md)
- 文档总索引与测试矩阵：[docs/README.md](docs/README.md)
- 网页版与 Cloudflare Pages 构建：[web/README.md](web/README.md)
- 公共海港与串门房间服：[harbor-worker/README.md](harbor-worker/README.md)
- 外部 Agent 接入：[tools/resident_agent/README.md](tools/resident_agent/README.md) · [MaiBot 1.x 伴随插件](tools/maibot_plugin/maivalley_companion/README.md)

## 启动方式

用 Godot 4.7.2 打开 `valley/godot/project.godot`，或在仓库根目录运行：

```sh
# 正式游玩（千禧显示器开机 → 3D 港湾主界面 → 3 槽卡带选档；新档衔接码头实时 3D 登记）
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot

# 临时沙盒试玩（不写入磁盘正式存档）
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot -- --volatile-world

# 跳过新档引导，加载旧版测试布局
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot -- --volatile-world --isle-skip-onboarding
```

常用参数：`--isle-slot=<id>`、`--isle-layout=<n>`（自动跳过引导）、`--isle-seed=<n>`、`--isle-hemi=north|south`、`--isle-sim-utc=<sec>`、`--no-resident-gateway`、`--resident-port=<port>`、`--resident-ws=<ws://...>`、`--harbor-url=<url>`、`--free-wardrobe`（开发选项「全服饰选搭（开发）」）、`--no-startup-save-select`、`--dev-mode`、`--dev-scene=<n>`。

## 概览

- **主界面、双地貌开局与分职穿搭体系**：冷启动呈现千禧显示器自检、实时 3D 港湾标题远景（3D 体素知更鸟停栖无框字标）与 3 槽金手指卡带选档页，新建家园镜头平滑推向码头衔接 3D 登记舞台。支持海岛/湖区（各 **6 种布局** × 4 档陆地 / 3 档山势 / 3 档水系，`112×96` 格）与 3D 体素骨架 `VoxelActorRig`；日常换装与印花叠印走家用衣柜（`IsleTailorModal` + `IsleVoxelFittingStage`），容貌发型走梳妆台（`ValleyCharacterStudio`），纹样绘制走图案工坊（`IsleDesignModal`），并支持 **标准 64×64 / 64×32 体素角色皮肤 PNG 直导**（Classic/Slim/旧版/高清自动转二头身面容、3D 发型配饰与「我的设计」印花）。涵盖 `120` 件服饰（9 色衣物染，含 31 款独立 3D 廓形/镜饰）与 `23` 款模块化 3D 发型（15 色发染，`VoxelPaintBook v8`），另提供默认关闭的开发选项「全服饰选搭（开发）」（系统设置 / 登记页 / `--free-wardrobe` / Web `?free_wardrobe=1`）。
- **多角色独立操控、多住宅与 1m 方块自由砌筑**：支持最多 `8` 位常驻可控居民与 `8` 栋玩家住宅（独立钱包/背包/衣柜/体力/档案、合住搬家、多居民合资改建与并发室内生活，操控角色 / 桌宠镜像 / MaiBot 绑定三向解耦）。家园营造支持自由镜头直刷铺路/造陆/筑崖/圆角（64 步 Undo/Redo、口袋+家仓自动联扣）、工作台直造 5 桥 4 坡与自动连墙栅栏门、个人庭院随屋搬迁、住宅联排共墙与天台登顶、首日开放的全岛 `224×192×12` **1m 方块砌筑**（9 材质 × 10 形态、`6×6×6` 结构印章、`U` 键透视屋顶（涵盖实体坡顶/穹顶屋舍阁楼透视与 1m 方块屋顶）、`V` 键 `-75°` 垂直营造视角），以及从 DIY 工作台进入的全屏 **3D 体素木雕工坊**（`IsleWoodcraftStudioModal`）。
- **核心生态、自由创菜与双屏掌机**：零耐久工具手持使用（`items_core` **`201`** 项含 `18` 工具、`recipes_diy` **`81`** 条，1 阶高崖免工具直跳，持铲先清采集地表草花再挖坑，农作物具干/湿土视觉且雨天自动浇水）；灶台除 32 道经典料理外默认开放 **3D 灶火转盘自由创菜**（`dish_custom`，5 手法 × 4 釉色 × 4 摆盘 × 1–4 食材跨口袋/冰箱/仓库直取，自动涌现 10 类立体器皿与耐储属性，支持 48 道私房食谱）；蓝图 v2 宽敞微缩室内（`7` 款玩家屋顶样式、屋顶镶边色与按占用格计费的储物/冰箱）、五房间搭档小屋（**`236`** SKU / `200` 仓容 / `24` 船位 / `58` 展位 / `40` 实体陈列，含步入式试衣间）；固定 3 槽 `.mvsave.json` 存档（**`IsleSave v9`**，`34` 持久化 + `5` 临时模块）；双屏掌机共 **16 个应用**（`MODAL_DEFS = 34`，第 2 页含「专注」与「桌宠」，底栏居中保留「聊天」），`生活印记` v3（`6/28/23`，`MILES_CATALOG` **`21`** 项）与纯单页 ABD 储蓄终端。
- **操作、寻路与镜头**：自由漫游镜头（`WASD`/方向键/中键平移、`Q`/`E`/`,`/`.`/右键 `±18°` 斜看、滚轮/触控板捏合与双指纵滑缩放、`Home` 回中，含离屏主角指示与 12s 自动回跟）；轻快模式静止稳定 `60 FPS`（后台失焦 `30 FPS`）；五层语义寻路与窄桥礼让、非本家建筑与他户住宅左键直入前门（右键弹出进屋/街坊风貌改造菜单）、单选项直触 / 快速双击（`400ms` / `24px`）直达首项互动、3D 包围盒拾取、口袋拖出面板直接丢弃/赠礼与可拖动滑条（`IsleScrollbarDrag`）。
- **公共海港（Phase 1–6）与实时串门（V1–V4）**：永久 `harbor_pass` 解锁免费无限次出海与开门迎客（严格仅限玩家手动点击 UI，支持派遣任意可控居民独行，留守居民继续本岛生活）。`valley/harbor-worker/` 提供 Cloudflare Workers + SQLite Durable Objects（`LobbyDO` / `RoomDO` / 休眠 WS / `/blob/:hash` + `/blobs/missing`）房间服：公共海港支持弹性人数上限（`2..99` 默认 `24`、75% 自动分流、切线/暗号房与 `50s` 保区重连）、5 座地标（含 `26×20m` 28 座可进屋「潮音咖啡馆」与实时 `UTC+8` 港务钟楼）、48 席跨年合影台与照片短指纹认人、14 格空间听觉与 `0 G` 署名赠礼；实时串门支持主人在家开门接待最多 `8` 位客人、白名单分块公开快照、单客 `默认/协助/完全` 三档权限、搭档小屋孤品交易与前厅收购、家园桌游及广场公告栏留言。
- **官方同局桌宠、MaiBot 伴随与 AI-Native 共居**：从掌机「桌宠」进入透明置顶窗口（独立像素化管线与后台降频，支持镜像任意居民，同局仿真/Agent/存档不中断）；「系统设置 → 麦麦接入」对接真实 MaiBot WebUI 与 Remote Desktop Pet v1 WS（按存档与居民隔离，桌面读屏/应用感知默认关闭并带发前预览确认）；外部 Agent 走回环 TCP `127.0.0.1:19780`（端口自动发现）、`WebSocketPeer` 中继（`19781`）与 stdio MCP `1.4.0`（支持 `clover` / `starter_uchi` / `both` / 新增居民 `res_*` 与 `MAIVALLEY_COMPANION_MODE=1`）；未接入 Agent 或麦麦时角色保持静默，离线维持克制自治与只读气质衍生。
- **音景拟音、SMF `.mid` 音乐与克制动效**：35 个互质周期零接缝 Ogg 自然音景 + 15 组无损 `.fstep` 脚步/划水银行（`-46.54%` 逐字节无损）+ **41 个 PCM16 WAV 世界拟音与 UI 音效**（23 世界 + 18 UI）+ 12 条标题/卡带程序化前端音效与 5 组开机音效 + `ValleyMidiSequencer` 直读的 3 首环境 `.mid` 与 12 首四声部黑胶 `.mid`；`IsleMotion` 保留掌机翻盖、工具轮盘、表情轮盘与施工工具栏鲜明动效，其余像素锁整、`Tween.EASE_IN == 0`、零空闲重绘并支持 `reduced_motion`。
- **UGC 棋牌桌游系统（家园与海港通用）**：独立可携带/收藏/赠送的桌游盒（一盒多玩法、共用棋具、自由/规则双模式、声明式规则 64 步原子回退、实时真实骰面概率、平面与体素 3D 微缩棋盘、三档授权与不可篡改二创署名链），内置示范盒**《潮桥湾》**（「潮汐航标赛」与真暗牌「海湾暗牌局」）；海港与串门由 `RoomDO` 服务端权威裁定并按席位裁剪私有底牌，外部 Agent 通过共享动词 `tabletop`（16 项 `op`）同源创作、试玩、组局、围观与游玩。
- **性能与跨端分发**：原生启动预热收敛至 `7` 核心模块（Web 分帧 `13` 独立脚本候选先放开选档交互）；15m 前瞻地形分帧预生成与椰树/树根共享单帧预算、湖区/海港边界林木三区分区合批（图元 `-97.4%` / `-96.7%`）；Web 端采用 v3 预压缩 gzip-9 `.gzp` + 原生 `DecompressionStream('gzip')`（`include_filter="*.mid,*.fstep"`、1 年 `immutable` 缓存与两代保留）；配备定制精简 Godot 4.7.2 模板（`.github/workflows/build-custom-godot-templates.yml`）与 GitHub Releases 桌面多架构（macOS `arm64`/`x86_64` + Windows `x86_64` + 独立 `.pck` 更新包）发版流水线。详见 [docs/phase_progress.md](docs/phase_progress.md)。

## 快速验证

```sh
# 一键契约门禁 + 核心回归 + 重新打包角色接入包（--full 可跑全量）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./valley/tools/build_all.sh

# 契约门禁（7 项：M1、M2、M4 含 M4b、M5、M6、M7、M8）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 外部 AI 网关、MCP、公共海港、UGC 桌游与实时串门多进程端到端
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_agent.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_maibot_companion_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_harbor_multiplayer_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_tabletop_harbor_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_home_visit_multiplayer_e2e.py
```

完整 **92 套** `isle_*_check.gd` + `6` 套专项检查（合计 **98 套**全接入 `build_all.sh --full`，`godot/tools/` 共 **113** 个 `.gd`）与端到端验证矩阵见 [docs/README.md](docs/README.md)。
