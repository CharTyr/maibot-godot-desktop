# Mai Valley

基于 **Godot 4.7.2**（桌面 `forward_plus` / Web 与移动端 `gl_compatibility`）的 **AI-Native HD-2D 像素轻休闲原创角色（OC）海岛与湖区共居生活世界**。

当前主线采用「屏幕外的陪伴者」双人常驻模式（主角 `clover` + 搭档 `starter_uchi`），支持**外部 AI Agent 实时共居（含程序化创造 3D 家具与自主设计/游玩桌游）+ 官方同局桌宠 / MaiBot 伴随 + 公共海港多人联机（Phase 1–6）+ 家园/海港通用 UGC 棋牌桌游 + 离线克制自治**。

- 玩法决定：[docs/maivalley-gameplay.md](docs/maivalley-gameplay.md)
- 实现进度与详细规格：[docs/acnh_phase_progress.md](docs/acnh_phase_progress.md)
- 文档总索引与测试矩阵：[docs/README.md](docs/README.md)
- 网页版与 Cloudflare Pages 构建：[web/README.md](web/README.md)
- 公共海港房间服：[harbor-worker/README.md](harbor-worker/README.md)
- 外部 Agent 接入：[tools/resident_agent/README.md](tools/resident_agent/README.md) · [MaiBot 1.x 伴随插件](tools/maibot_plugin/maivalley_companion/README.md)

## 启动方式

用 Godot 4.7.2 打开 `valley/godot/project.godot`，或在仓库根目录运行：

```sh
# 正式游玩（进入 3 槽选档页；新档走实时 3D 海港/湖畔船票登记）
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot

# 临时沙盒试玩（不写入磁盘正式存档）
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot -- --volatile-world

# 跳过新档引导，加载旧版测试布局
/Applications/Godot.app/Contents/MacOS/Godot --path valley/godot -- --volatile-world --isle-skip-onboarding
```

常用参数：`--isle-slot=<id>`、`--isle-layout=<n>`（自动跳过引导）、`--isle-seed=<n>`、`--isle-hemi=north|south`、`--isle-sim-utc=<sec>`、`--no-resident-gateway`、`--resident-port=<port>`、`--resident-ws=<ws://...>`、`--harbor-url=<url>`、`--free-wardrobe`（开发选项「全服饰选搭（开发）」）、`--no-startup-save-select`、`--dev-mode`、`--dev-scene=<n>`。

## 概览

- **双地貌开局与分职穿搭体系**：支持海岛/湖区（各 4 种布局），3D 体素骨架 `VoxelActorRig`；日常换装与图案叠印走家用衣柜（`IsleTailorModal` + `IsleVoxelFittingStage`），容貌发型走梳妆台（`ValleyCharacterStudio` 精简模式），纹样绘制走图案工坊（`IsleDesignModal`）。涵盖 `120` 件服饰（含 31 款零重复 3D 廓形/镜饰）与 23 款模块化 3D 发型（`VoxelPaintBook v8`），另提供默认关闭的开发选项**「全服饰选搭（开发）」**（系统设置 / 登记页 / `--free-wardrobe` / Web `?free_wardrobe=1`）。
- **全屏 3D 体素木雕工坊**：从 DIY 工作台进入（`IsleWoodcraftStudioModal`），提供 `8×8×8` / `12×12×12` 双体素网格、5 种木工造型、10 材质 + 4 功能体素（坐垫/台面/暖灯/花簇）与 3D DDA 雕刻工具，成品接入 `IsleUgcRegistry`。
- **操作、寻路、镜头与 r34 体验打磨**：类 RimWorld 自由漫游镜头（`WASD`/方向键/中键平移、`Q`/`E`/`,`/`.`/右键 `±18°` 斜看、滚轮与触控板双指纵滑/捏合缩放、`Home` 回中，含 `MV-03` 跟随键帽、暖奶油离屏主角方向指示器与 12s 自动回跟）；轻快模式（`turbo`）静止稳定 `60 FPS`（后台失焦 `30 FPS`、进出桌宠不泄漏 `Engine.max_fps`）；五层语义寻路与窄桥礼让、左键单选项直触 / 快速双击（`400ms` / `24px`）直达首项互动（含防误砍树与价签/确认弹窗保护）、3D 包围盒拾取、口袋拖出面板直接丢弃/海港赠礼，以及覆盖印记/护照/聊天/信箱/桌宠抽屉的可拖动滑条（`IsleScrollbarDrag`）。
- **核心生态、家园与双屏掌机**：零耐久工具手持使用（`items_core` `170` 项含 `18` 工具、`recipes_diy` `54` 条；气球/弹弓/工作台改色/星级与风水评分/博物馆/大头菜/化石/掌机指南/梯子/「设为观赏」/「心仪兑换签」已移除，1 阶高崖免工具直跳，持铲先清采集地表草花再挖坑，岩石可直接挖除，农作物具备干/湿土 3D 视觉区分且液态雨天自动浇水）；蓝图 v2 任天堂尺度室内（支持屋顶镶边色与按占用格计费的储物/冰箱）、三面墙交互窗帘、五房间搭档小屋（`222` SKU / `200` 仓容 / `24` 船位 / `58` 展位 / `40` 实体陈列，含 `clothes` 区 14 实体展位 + 步入式试衣间）；固定 3 槽 `.mvsave.json` 存档与 `45s` 合并写盘；双屏掌机共 **16 个应用**（第 1 页 8 个、第 2 页 8 个含「专注」与「桌宠」，底栏居中保留「聊天」），左上 HUD 仅留图标+顶层瞬时浮签（「状态」改为纯心形图标）；`生活印记` v3（`6/28/23`、19 项兑换目录）与纯单页 ABD 储蓄终端。
- **公共海港多人联机（Phase 1–6 全量落地）**：永久 `harbor_pass` 解锁免费无限次独行出海；`valley/harbor-worker/` 提供 Cloudflare Workers + SQLite Durable Objects（`LobbyDO` / `RoomDO` / 休眠 WS / `/blob/:hash`）弹性房间服（`HARBOR_HARD_CAP` `2..99` 默认 `24`，自动 75% 分流，支持切线 `1..99`、暗号私密房与 `50s` 保区重连，离线自动退回单人漫步）；含 5 座建筑地标——唯一可进屋 `26.0m × 20.0m` 28 座**「潮音咖啡馆」**（`zone: "cafe"` 隔离、屋外「屋内 N 人」木牌、8 款 3D 咖啡杯）与港务拱门门楼、山坡木凉亭、海港大灯塔、实时 `UTC+8` 港务钟楼——及分翼 3 级 48 席「合影台」（16 块双端禁摆区）、12-31 跨年零点礼花自动合影与防伪短指纹认人、14 格空间听觉与 MaiBot 式唤醒节流、共享家具共坐与 `0 G` 署名赠礼。
- **官方同局桌宠、MaiBot 伴随与 AI-Native 共居**：从掌机第 2 页末位「桌宠」进入透明置顶窗口（`IsleDesktopPetMode` 独立像素化管线与后台降频，同局仿真/Agent/自动存档不中断）；「系统设置 → 麦麦接入」接入真实 MaiBot WebUI 与 Remote Desktop Pet v1 WS（含已接线的 `ValleyDesktopCaps` 桌面读屏/应用感知与发前预览确认，默认关闭）；外部 Agent 走回环 TCP `127.0.0.1:19780`（含端口自动发现）、`WebSocketPeer` 中继（`19781`）与 stdio MCP `1.4.0`（支持 `clover` / `starter_uchi` / `both` 与 `MAIVALLEY_COMPANION_MODE=1`）；未接入 Agent 或麦麦时角色保持静默（无自动气泡与自动未读随记），离线维持克制自治、只读气质衍生与 11 套体素微剧场动作。
- **音景拟音、SMF `.mid` 音乐与定稿版动效**：35 个互质周期零接缝 Ogg 自然音景（含平滑阵风包络与室内窗帘/炉火声学）+ 15 个 CC0 真实录音 WAV 脚步/划水银行（13 材质 + 水膜/拂叶）+ **41 个 PCM16 44.1kHz WAV 世界拟音与 UI 音效**（`assets/interactions/`：23 世界 + 18 UI，失焦自动压低 `SFX` 保留自然白噪音）+ `ValleyMidiSequencer` 直读的 3 首环境 `.mid` 与 12 首四声部黑胶 `.mid`；`IsleMotion` 保留掌机翻盖、工具轮盘、表情轮盘与施工工具栏鲜明动效，其余克制利落、像素锁整、`Tween.EASE_IN == 0`、零空闲重绘并支持 `reduced_motion` 降级。
- **UGC 棋牌桌游系统（家园与海港通用）**：以可携带、收藏、赠送的独立桌游盒承载作品（一盒多玩法、共用棋具、各自配置初始布局/规则/说明书），独立选择「自由模式」或「规则模式」（声明式 `事件→条件→效果` 规则、世界事件联动且遵守可见性与权限、单步 64 步预算原子回退、实时真实骰面有效概率），支持平面与体素木工 3D 微缩棋盘与三档授权（「仅供游玩」「允许复制」「允许二创」，二创自动继承开放二创、不可篡改署名链与直系父版 Blob 持久/自动上传/随礼传递）。内置示范盒**《潮桥湾》**（17 份木作图纸、198 立体实例、16 落子位）提供「潮汐航标赛」与真暗牌「海湾暗牌局」双玩法；海港由 `RoomDO` SQLite 服务端权威裁定与按席位严格裁剪底牌（支持潮音咖啡馆口袋开桌、全包 HTTP 200 上传确认与断网重启可恢复赠礼）；外部 Agent 经共享动词 `tabletop`（16 项 `op`）同源创作、沙箱试玩、组局、围观与游玩（1.2s 优先唤醒、玩家随时接管 `control_gen` 抢占）。
- **性能、内存卫生与第一/二梯队分发优化**：修复切档 `IsleSession`/`IsleTileMap` 强引用泄漏（6 轮切档残留 `12 → 0`）；接入 15m 镜头前瞻地形分帧预生成并与椰树/树根首次建模预热严格共享单帧预算（0 同帧叠加，Metal 420 帧 `>50 ms` 清零、最慢帧 `58.25 → 36.63 ms`）；湖区与海港边界林木按 `west`/`north`/`east` 三区分区合批（湖区默认机位图元 **`-97.4%`**、海港 **`-96.7%`**）；启动脚本预热收敛至 10 核心模块（`prewarm+kernel` `-801 ms`、`FIRST_DRAW` `-707 ms`、峰值内存 `-46.8 MiB`）；冬季/跨季按最终视觉季节一次性初始化物件（冷启 `-45.2%`）、植被候选格前置筛（`-58%`）、桌游布局增量打包（`~200 → 12.09 ms`）、选档单次缓存；15 组脚步声无损压缩为 16-bit 平面差分 + Zstd-19 `.fstep`（`4.179 → 2.234 MiB`、`-46.54%`，冷首步 `< 0.75 ms`，逐字节无损）；Web 端升级 v3 预压缩 gzip-9 `.gzp` + 浏览器原生 `DecompressionStream('gzip')`（首次下载 `~59 → ~25 MiB`，补齐 `*.mid,*.fstep`，1 年 `immutable` 缓存与两代保留）；配备定制精简 Godot 4.7.2 模板构建（`.github/workflows/build-custom-godot-templates.yml`）与 GitHub Releases 桌面多架构（macOS `arm64`/`x86_64` + Windows `x86_64` + 独立 `.pck` 增量包）自动发版流水线；开档选人界面左侧复用换装 3D 舞台（`IsleVoxelFittingStage`）并修复右下角小地图 `112:96` 等比显示、清理搭档残留「操作指南」。具体数值与近期提交统一维护在 [docs/acnh_phase_progress.md](docs/acnh_phase_progress.md)。

## 快速验证

```sh
# 一键契约门禁 + 核心回归 + 重新打包角色接入包（--full 可跑全量）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./valley/tools/build_all.sh

# 契约门禁（7 项：M1、M2、M4 含 M4b、M5、M6、M7、M8）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 外部 AI 网关、MCP、公共海港多人与 UGC 桌游三进程联机端到端
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_agent.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_maibot_companion_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_harbor_multiplayer_e2e.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_tabletop_harbor_e2e.py
```

完整 **67 套** `isle_*_check.gd` 与端到端验证矩阵见 [docs/README.md](docs/README.md)。
