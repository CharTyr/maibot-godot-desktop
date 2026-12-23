# Mai Valley

基于 **Godot 4.7.2**（桌面 `forward_plus` / Web 与移动端 `gl_compatibility`）的 **AI-Native HD-2D 像素轻休闲原创角色（OC）海岛与湖区共居生活世界**。

当前主线采用「屏幕外的陪伴者」双人常驻模式（主角 `clover` + 搭档 `starter_uchi`），支持**外部 AI Agent 实时共居（含程序化创造 3D 家具）+ 离线克制自治**双模运行。

- 玩法决定：[docs/maivalley-gameplay.md](docs/maivalley-gameplay.md)
- 实现进度与详细规格：[docs/acnh_phase_progress.md](docs/acnh_phase_progress.md)
- 文档总索引与测试矩阵：[docs/README.md](docs/README.md)
- 外部 Agent 接入：[tools/resident_agent/README.md](tools/resident_agent/README.md)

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

常用参数：`--isle-slot=<id>`、`--isle-layout=<n>`（自动跳过引导）、`--isle-seed=<n>`、`--isle-hemi=north|south`、`--isle-sim-utc=<sec>`、`--no-resident-gateway`、`--resident-port=<port>`、`--resident-ws=<ws://...>`、`--no-startup-save-select`、`--legacy-world`、`--dev-mode`、`--dev-scene=<n>`。

## 概览

- **双地貌开局与分职穿搭体系**：支持海岛/湖区（各 4 种布局），3D 体素骨架 `VoxelActorRig`；日常换装与图案叠印走家用衣柜（`IsleTailorModal` + `IsleVoxelFittingStage`），容貌发型走梳妆台（`ValleyCharacterStudio` 精简模式），纹样绘制走图案工坊（`IsleDesignModal`）。
- **全屏 3D 体素木雕工坊**：从 DIY 工作台进入（`IsleWoodcraftStudioModal`），提供 `8×8×8` / `12×12×12` 双体素网格、5 种木工造型、10 材质 + 4 功能体素（坐垫/台面/暖灯/花簇）与 3D DDA 雕刻工具，成品接入 `IsleUgcRegistry`。
- **操作、寻路与镜头**：类 RimWorld 自由漫游镜头（`WASD`/方向键/中键平移、`Q`/`E`/`,`/`.`/右键 `±18°` 斜看、滚轮与触控板双指纵滑/捏合缩放、`Home` 回中）；五层语义寻路（路/花代价权重、多目标单遍 A*、任意角度拉绳平滑、Pure-Pursuit 与窄桥礼让）、角色碰撞、左键直触/多选项胶囊与 3D 包围盒拾取，手机浏览器单指拖拽/双指捏合。
- **核心生态、家园与界面**：零耐久工具手持使用（气球/弹弓/工作台改色/星级与风水评分/博物馆/大头菜/化石/掌机指南已移除，铲子可直接挖除岩石）；蓝图 v2 任天堂尺度室内（支持屋顶镶边色与按占用格计费的储物/冰箱）、三面墙交互窗帘、五房间搭档小屋（`191` SKU / `160` 仓容、`clothes` 区 14 实体展位 + 步入式试衣间）、固定 3 槽 `.mvsave.json` 存档与合并写盘；`印记` 存折（含 1 键番茄钟专注）、纯 ABD 储蓄终端与 4px 间距 EPD 掌机 UI。
- **音景与 SMF `.mid` 音乐**：35 个互质周期零接缝 Ogg 自然音景 + 15 个 CC0 真实录音 WAV 脚步/划水银行（13 材质 + 水膜/拂叶，失焦自动压低 `SFX` 保留白噪音），以及 `ValleyMidiSequencer` 直读的 3 首环境 `.mid` 与 12 首四声部黑胶 `.mid` 留声机。
- **AI-Native 双模共居**：默认回环 TCP `127.0.0.1:19780`（含 `user://resident_gateway_port.json` 自动发现）、`WebSocketPeer` 中继（`mai_valley_ws_relay.py`，默认 `19781`）与 stdio MCP（`1.4.0`，支持 `clover` / `starter_uchi` / `both`）；离线维持克制自治、只读气质衍生、11 套体素微剧场动作与双人小互动，并已合入陪伴聊天表现层（`ValleyPetPresenter` / `ValleyPetState`）与桌面能力助手（`ValleyDesktopCaps`，待接线）。具体数值与近期提交统一维护在 [docs/acnh_phase_progress.md](docs/acnh_phase_progress.md)。

## 快速验证

```sh
# 一键契约门禁 + 核心回归 + 重新打包角色接入包（--full 可跑全量）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot ./valley/tools/build_all.sh

# 契约门禁（6 项：M1、M2、M4 含 M4b、M5、M6、M7）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 外部 AI 网关与 MCP 端到端
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_agent.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_isle_m4_sdk.py
```

完整 36 套 `isle_*_check.gd` 清单见 [docs/README.md](docs/README.md)。
