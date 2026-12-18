# MaiValley × 动森核心玩法地基 · 全阶段推进与验收账本（持久索引）

> **铁律**：每推进完一个阶段或关键体验精修节点，立即同步本文件、对应 `valley/docs/acnh_phases/M*.md` 与 Artifact 镜像，确保跨会话零偏航、零降级、零返工。

## 当前进度总览（M0–M9 全量闭环 ✅）

| 阶段 | 核心范围与关键工艺 | 本地基线 Commit | 自动化门禁 | 审查与视觉验收 |
|---|---|---|---|---|
| **Pre-ACNH 归档** | 早期自创玩法 Stage 1–8 完整封存 | `306f9b1` (`archive/custom-gameplay-stage8`) | — | 已归档，精品工艺已于 M9 全量接回 |
| **M0** | Strangler 底座、递归契约门禁、`IsleSave`/`IsleSession` 原子事务、`112×96` `IsleTileMap`、42-acre 分块、A* 寻路 | `2cf784a` | `lint 7/7`, `M0 32/32` | ✅ PASS |
| **M1** | 4 候选岛型生成、登岛船票（唯一初始形象「麦麦」+「角色自定义」+ 实时 3D 海港水上飞机实景）、搭帐篷、篝火命名、圆润千禧 UI、48×48 真实 3D 缩略图、双屏掌机 | `40c4cf5` | `lint 7/7`, `M1 100/100` | ✅ Astra v6 PASS |
| **M2** | 零耐久工具轮盘、DIY 手作与改色、6 矿石 8 连敲与摇钱树、真实动森 DDA 钓鱼与潜行捕虫、气球礼物、活态生物图鉴 | `3d010d9` | `lint 7/7`, `M2 79/79` | ✅ PASS |
| **M3** | 帐篷→6 房间住宅扩建与 5,000 格仓库、舒展真 3D 室内与家具互动、144 `.glb` 接回、杂货铺 T1/热卖/收购箱、终端机 ABD/里数兑换/网购、信箱、类 RimWorld 自由镜头+智能点击、`$animate` 动效（暂缓大头菜/博物馆） | `4d087a3` | `lint 7/7`, `M0..M3` 全绿 | ✅ **Astra v6 PASS**（24 图 `pure_black=0` + 237 帧 `.mp4`） |
| **M4** | **AI-Native `IsleResidentGateway` (`19780`) + AI 程序化创造 3D 家具 (`IsleUgcValidator/Registry` S0–S7) + 离线自治 (`IsleVillagerAutonomy` `control_gen` 交接)** + 10 位原创岛民与 3D 村民屋 + 露营地 + 市政厅（岛歌/岛旗/4 条例）+ 5 桥 4 坡道 + 素材离岛 (`write_fence`) + 表情轮盘 + `IsleSave` v1→v4 | `40b02cb` | `lint 7/7`, `M4 108/108`, `SDK 11/11` | ✅ **Astra v5 PASS**（24 图 `pure_black=0` + 120 帧 `.mp4`） |
| **M5** | 云锦衣坊与家用衣柜、16×16/32×32 图案工坊、32 种海产潜水（`glsl-studies` 双层 Voronoi 焦散 + 海獭浪哲）、5 位周常访客 & 星语流星许愿、杂货铺 T2 双层扩建、`IsleSave` v4→v5 | `d35f894` | `lint 7/7`, `M5 413/413` | ✅ **Astra v4 PASS**（20 图 `pure_black=0` + 120 帧 `.mp4`） |
| **M6** | 1–5 星双轴岛屿评价（5★ 悬崖铃兰与金水壶）、周六弦音木吉他广场夜演与 12 张黑胶唱机、周日美家风水评鉴与 7 阶奖杯、`IsleSave` v5→v6 | `c79dc8f` | `lint 7/7`, `M6 215/215` | ✅ **Astra v4 PASS**（18 图 `pure_black=0` + 120 帧 `.mp4`） |
| **M7** | 岛屿规划师 3D 地形改造（铺路/垒崖/四向瀑布/10 类安全守卫）、8 物种孟德尔花卉杂交（蓝玫瑰 `2220` 与金玫瑰）、6 作物农耕与 16 道厨房料理、9 族雨后音乐陶俑、3★ 潮音咖啡角（焙豆手冲与外带杯）、`IsleSave` v6→v7 | `c46441b` | `lint 7/7`, `M7 223/223` | ✅ **Astra v5 PASS**（20 图 `pure_black=0` + 120 帧 `.mp4`） |
| **M8** | 春节「晴风迎春灯会」& 跨年倒计时双旗舰节庆（含夏夜图案礼花与四季赛会）、全量生物与角色随身资产 2D 始终面向摄像机管线、单选项直触与真 3D 射线包围盒最近深度拾取、建筑强制南门寻路、365 日长稳与故障注入压测、AI 伙伴实时 TCP 演示、`IsleSave` v7→v8 | `7ee7ff3` | `lint 7/7`, `M8 169/169`, `AI Demo 8/8` | ✅ **Astra v7 PASS**（28 图 `pure_black=0` + 192 帧 `.mp4`） |
| **M9 + 体验终磨** | 唯一初始形象「麦麦」+ 28 键「角色自定义」(`ValleyCharacterStudio`)、实时穿搭/4 节庆帽/图案衫烘焙、**实时 3D 海港栈桥与水上飞机登岛船票实景**、**海岸 4×4 斜坡湿沙过渡与双层 Voronoi 涌浪白沫 + 扇形自然崖边**、**全游戏 UI 解释副标题与注释废话彻底清零**、**全局货币剥离动森词统一为 `G`（写入机械门禁）**、**圆角按钮原生着色 (`draw_tinted_keycap`) 零直角溢出 & 顶栏充足间距 & 咖啡角 4 堂食/4 外带独立 3D 杯具紧凑布局**、早期 `v1` 登岛前旧档自动归一化兼容、拍立得自由构图+`F3` 光影预览+软木板相册、三面墙交互 `ValleyCurtains`（根治日光泄漏）、桌面原子搬运与室外 3D 软装工坊、镜头跟随天气 Shader/水波纹/2D 飞鸟三花猫/材质脚步声、晴风晨报、设置与伙伴网关台 | `d8552a7` → `e52ec8f` | `lint 7/7`, **16/16 套 Godot 无头回归 `1,667/1,667`** (`M9 245/245`), `SDK 11/11`, `AI Demo 8/8` | ✅ **三端 (`1320×828` / `800×500` / `540×360`) Metal 实机图 + 动态 `.mp4` 全部 `pure_black=0`、零溢出、零注释废话** |

---

## 基线收口结论与后续演进入口

- **基线闭环状态**：`M0`–`M9` 全部 16 套 Godot 无头回归（`1,667/1,667`）、外部 AI 居民 SDK 端到端契约（`11/11`）、实时 TCP AI 伙伴生活演示（`8/8`）及全仓库机械契约门禁（`7/7`）100% 绿灯闭环，远端 `origin/valley` 与 `upstream/valley` 已对齐至 `e52ec8f`。
- **下一阶段（MaiValley 原创玩法演进 & 持续去动森专有名词化）**：直接基于 [acnh_master_design.md 第 5 节](acnh_master_design.md) 所列四大模块接缝（`IsleSave v8→v9+`、`assets/isle_data/*.json`、`IsleResidentGateway` 动词扩展与暂缓模块替换点）以及剩余表层术语剥离索引推进。

## 阶段文档索引
- 总体架构与设计总纲：[acnh_master_design.md](acnh_master_design.md)
- 分阶段实施档案：[M0.md](acnh_phases/M0.md) · [M1.md](acnh_phases/M1.md) · [M2.md](acnh_phases/M2.md) · [M3.md](acnh_phases/M3.md) · [M4.md](acnh_phases/M4.md) · [M5.md](acnh_phases/M5.md) · [M6.md](acnh_phases/M6.md) · [M7.md](acnh_phases/M7.md) · [M8.md](acnh_phases/M8.md) · [M9.md](acnh_phases/M9.md)
