# MaiValley ACNH 全量玩法推进日志（防压缩持久索引）

> **铁律**：每推进完一个阶段或关键重构节点，立即更新本文件与对应 `valley/docs/acnh_phases/M*.md` 及 Artifact 镜像，确保上下文压缩后零偏航、零降级、零返工。

## 当前进度总览

| 阶段 | 范围 | 本地 Commit | 自动化门禁 | 顾问审查状态 |
|---|---|---|---|---|
| Pre-ACNH 归档 | 原自定义玩法 Stage 8 封存 | `306f9b1` (`archive/custom-gameplay-stage8`) | — | 已归档 |
| **M0** | Strangler 底座、递归 lint、TileMap、Chunk、Save v1 | `2cf784a` | `lint 7/7`, `M0 32/32` | ✅ PASS |
| **M1** | 登岛引导、圆润千禧 UI、48×48 缩略图、DS 双屏掌机 | `40c4cf5` | `lint 7/7`, `M1 100/100` | ✅ Astra v6 PASS |
| **M2** | 工具、DIY、6 岩石、化石、钓鱼、程序化 3D 虫、博物馆帐篷 | `3d010d9` | `lint 7/7`, `M2 63/63` | ✅ PASS |
| **M3** | 经济核心、真 3D 室内（帐篷+6 房间+真实家具互动）、实时 3D 软装、144 `.glb` 接回、6 手持工具零耐久、类 RimWorld 自由镜头+点击弹跳气泡、真实动森钓鱼（复用 `valley_fish_generator` + Amanatides-Woo DDA）/捕虫（潜行+黄蜂群+吃药+狼蛛红绿灯）/岩石后坐力/摇钱树直点埋钱/整树移栽/气球昼夜风向、`$animate` 动效与动态视频自检（大头菜/博物馆按指示暂缓） | `4d087a3` | `lint 7/7`, `M0 32/32`, `M1 100/100`, `M2 79/79`, `M3 79/79` | ✅ **Astra v6 PASS**（24 图 `pure_black=0` + 237 帧 `.mp4` 审看通过） |
| **M4** | **AI-Native 外部 Agent 网关 (`IsleResidentGateway` + AI 程序化创造 3D 物品/家具 `IsleUgcValidator/IsleUgcRegistry` S0–S7) + 离线自主生活 (`IsleVillagerAutonomy` `control_gen` 租约交接)** + 10 位原创岛民（8 性格×解包版好感/包装+1/≥750 相框 RNG+10 栋可步入 3D 村民屋）+ 露营地 + 市政厅/小葵/16 拍岛歌/16×16 岛旗/4 条例 + 5 桥 4 坡道真实可走 3D 建设 + NMT 素材离岛 (`write_fence` 隔离) + 8 槽表情轮盘 + 温润 AI 伙伴名录/丝带赠礼卡 + `IsleSave` v1→v4 迁移 | `40b02cb` | `lint 7/7`, `M0..M3` 全绿, `M4 108/108`, `SDK E2E 10/10` | ✅ **Astra v5 PASS**（24 图 `pure_black=0` + 120 帧 `.mp4` 审看通过） |
| **M5** | 云锦衣坊/家用衣柜（`IsleCloset` 独立隔离 + 试衣间与小摊防重复购入 + 繁荣条例标价一致）+ 16×16/32×32 自制图案像素工坊（手机默认解锁 `designs`）+ 32 种深海生物潜水（`IsleSeaField` 四邻接上下水 + `glsl-studies` 双层 Voronoi 像素焦散/水下滤镜 + 仰泳海獭浪哲跨回滚/重载恢复 + 珍珠满包防吞）+ 5 位原创周常访客（纺纱/绒砂/蝉鸣/浪花/鸥鸣，确定性回溯零撞周）& 观星者星语（19:00 自动现身 + 流星许愿 + 可拾取 `star_shard`）+ 杂货铺 T2 双层扩建 + `IsleSave` v4→v5 迁移 | `d35f894` | `lint 7/7`, `M0..M4` 全绿, `M5 413/413` (`ocean 113 + couture 80 + visitors 220`), `SDK 10/10` | ✅ **Astra v4 PASS**（20 图 `pure_black=0` + 120 帧 `.mp4` 审看通过） |
| **M6** | 1–5 星岛屿评价（`IsleIslandEval` 整数厘分双轴 + 8×8 区块去重 + 5★ 悬崖铃兰 & 金水壶零耐久防旁路 + 8 物种原生花挖取）+ 周六广场原声吉他夜演（`IsleConcert` 原创乐手「弦音」`musician_xian` + 12 首 64 步五声木吉他曲 + 同日回拨单调 `high_water_utc_sec` 守卫 + 跨日锁曲谢幕 + 黑胶与居家唱机）+ 周日 05:00 晴风美家评鉴会（`IsleHomeEval` 东红/西黄/南绿风水 + 地下室排除 + 真实 `apply_interior_op` 挂墙/面墙校验 + 7 阶渐进纪念奖杯）+ `IsleSave` v5→v6 迁移 | `c79dc8f` | `lint 7/7`, `M0..M5` 全绿, `M6 215/215` (`rating 98 + hha_concert 117`), `SDK 10/10`（总计 `1,036/1,036`） | ✅ **Astra v4 PASS**（18 图 `14,281,920 px pure_black=0` + 120 帧 `.mp4` 审看通过） |
| **M7** | 晴风岛屿规划师 3D 地形改造（7 标准路面+自定义地砖与 8 槽分页/3 层悬崖与 45° 倒角/四向瀑布与 `glsl-studies` 飞沫水雾/10 类禁区守卫/`<50ms` 重建）+ 8 物种孟德尔花卉遗传（8-bit 基因打包、真蓝玫瑰 `2220`、金水壶 3×3 黑玫瑰产金玫瑰、铃兰与金玫瑰严格不育、AI 居民 5× 浇水加成）+ 2.0 农耕（6 作物 4d/2d 再生与 1/2/3 产量）& 厨房料理（16 道配方 `+5` 体力）+ 雨天音乐陶俑（9 族与室内唱机零漂移合奏 + 浇水体素蒸汽）+ 3★「潮音咖啡角」海滨独立木屋（焙豆 `barista_beidou` 28 键配方、热咖啡蒸汽 Shader、防回拨 7 阶常客里程碑）+ `IsleSave` v6→v7 迁移 | `c46441b` | `lint 7/7`, `M0..M6` 全绿, `M7 223/223` (`terraforming 94 + genetics_farm 56 + gyroids_cafe 73`), `SDK 11/11`（总计 `1,260/1,260`） | ✅ **Astra v5 PASS**（20 图 `19,163,520 px pure_black=0` + 120 帧 `.mp4` 审看通过） |
| **M8（终版完成 ✅）** | 全年 9 大原创节庆（**春节「晴风迎春灯会」& 跨年倒计时 `2027` 双旗舰** + 樱花祭/钓鱼大会/捕虫大会/仲夏花火大会+自定义图案礼花 Shader/秋夜南瓜节/丰收感恩宴/冬夜赠礼节）+ **全量生物与角色随身资产 2D 程序化始终面向摄像机管线 (`IsleCritterSpriteForge`)** + **5 项实机体验修复**（单选项直触+浪哲交易确认守卫、真 3D 网格包围盒拾取与跨类别深度排序、室内全面扩容+移除帐篷穿模门板+旧档墙饰自动回锚、建筑强制南侧正门寻路、11 大 UI 极克制文案与 `>=12px` Zpix 排版）+ `IsleEventModal` 三分辨率零溢出 + `celebrate_event` 三方 AI SDK + `IsleSave v7→v8` + 365 日长稳/故障注入压测 + AI 居民实时 TCP 演示 | 已本地提交（见 `git log`） | `lint 7/7`, `M0..M8` 全绿 **14/14 套件 `1,418/1,418`** (`M8 169/169`), `SDK 11/11`, `AI Demo 8/8`（总计 `1,437/1,437`） | ✅ **Astra v7 PASS**（28 图 `24,724,160 px pure_black=0` + 192 帧 `.mp4` 审看通过） |

## M3 三方顾问评审核心归档（2026-12-17）
- **Astra M3 首审（FAIL）**：10×P1（钱包溢丢、同日回拨/丢地/周日抢买绕过大头菜腐烂、网购重放、v2→v3 同日迁移空店、建店/3D 布置/改造缺入口、5 大弹窗无分页、缩窗误售隐藏格、夜箱绕营业时间）+ 13×P2 + 4 像素排版 + 13 测试缺口。
- **Opus 室内接缝方案**：`IsleOutdoorRoot / IsleInteriorRoot / IslePlayerAvatar` 三分树；`IsleRoomLayout` + `IsleInteriorSpecs` + `IsleInteriorWalk` + `IsleInteriorStage`；`IsleHome` `_v=2` 含 `x2/z2/meta` 保持 `IsleSave` v3 兼容；UTC 高水位时钟；`wallet.credit_bells`/`spend_any`。
- **Carbon 60KB 工艺复用总纲**：完整核查 144 件 `.glb`/UGC 与 18 张实机截图；明确要求 100% 接回 `RoomShellBuilder`、`valley_owned_decor.gd`、`OutdoorBuildingBuilder`、`block_catalog.json` 27 项家具映射、`ValleyCharacterMaker.from_seed()`、`ValleyPropForge` 6 工具与 13 表情气泡、`ValleyWorldVisuals` 鱼线/红旗/落果，修复信箱吞字「下」、冬日小地图、大头菜坐标图与拍立得滤镜。
- 详细执行清单见 [M3.md](file:///Users/char/projects/MaiValley/valley/docs/acnh_phases/M3.md)。
