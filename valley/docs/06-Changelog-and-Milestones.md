# 06 · 版本演进里程碑与历史记录索引

本文档梳理 **Mai Valley v3** 从早期三维像素地基到 `r32.0-p2` 的核心架构演进脉络。各阶段的原始专项交接与实测记录均完整保留在 `docs/history/` 目录下备查。

## 1. 阶段演进总览

### `r32` 系列 · 单轨角色架构、六向非对称像素立绘与全链路完美像素（当前基线）
- **`r32.0-p2`（2026-12-13）** · [专项记录](history/r32_phase2.md)
  - 遵循不做局部眼球视线跟随的克制像素路线，为 `clover`、`whale`、`asya`、`marina` 补齐 **`90°` 纯正侧**（`side*`）与 **`45°` 3/4 微侧**（`diag*`）双档共 **32 张 `46px` 左右非对称立绘**，实现横走、斜走转弯滞回切换与面对面停步全身转向对谈。
  - 在 `resident_sprite3d.gdshader` 与 `resident_occlusion.gdshader` 实现**正交后仰立绘的竖直三维深度重建**与齐腰矮栏杆过滤，彻底解决木桥北侧让路时后围杆穿脸与前围杆闪烁黄斑。
  - 建立**全链路整数完美像素管线**：默认视口升级为 `440×276` 精确 `3×` 整数放大的 **`1320×828`** 并按物理像素步进量化 `subpixel_offset_uv`；角色、遮挡与 `12px` 气泡顶点级锁死子视口整数像素格点；显式关闭 UI 像素字体灰阶抗锯齿与亚像素定位。
  - 全面重构仓库 `README.md` 与 `docs/01..06` 模块化工程文档体系。
- **`r32.0-p1`（2026-12-13）** · [专项记录](history/r32_phase1.md)
  - 消除 5 处四角色硬编码，建立 `ValleyCharacterRegistry`（`guest > user > builtin`）单轨 `mai_valley_character_v2` 架构与 10 项 `46px` 自动化校验门禁（`ValleyCharacterValidator`）。
  - 支持 Tier 0/1/2 渐进式自定义 OC 包、串门内嵌角色沙箱与 `34×46` 旅人斗篷兜底像素代理，ACP JSON-RPC 2.0 扩充至 **61 项方法**。

### `r29` – `r31.2` 系列 · 位移步态、雨后山谷环境光影与多居民局部礼让
- **`r31.2`（2026-12-13）** · [专项记录](history/r31.2.md)：新增 `resident_passing.gd` 迎面/交叉/同向局部礼让与窄木桥分道错身（窄桥间距 `1.38m`、空地 `1.86m`），等候时双脚落地，超时回调 `resident_blocked` 并释放座位预留。
- **`r31.1`（2026-12-13）** · [专项记录](history/r31.1.md)：加固多航点寻路、动态座椅预留锁与目标椅移动/移除即时失效保护。
- **`r31`（2026-12-12）** · [专项记录](history/r31.md)：修复 `07` 瀑布山谷首帧寻路过早烘焙；实现赤陶砖连续干燥与檐下干爽遮蔽、雨后微返光、水面扩散雨纹、多居民踏草拨开与 `1.48s` 欠阻尼回弹、Forward+ 三维高程低洼晨雾。
- **`r29` / `r29.1` / `r29.2`** · [r29](history/r29.md) · [r29.1](history/r29.1.md) · [r29.2](history/r29.2.md)：确立真实地面位移驱动 12 相位步态（根绝滑步）、弯道平滑加减速与起停收脚契约。

### `r24` – `r28.1` 系列 · 自然气候层、室内空间叙事、声明式 UGC v2 与多层台面吸附
- **`r28` / `r28.1`** · [专项记录](history/r28.1.md)：新增参数化多翼楼宇（`L/T` 翼、连续斜面碰撞外梯）、多层货架/桌面级联吸附（`surface_binding`）及市集动线优化。
- **`r27`**：推出声明式 UGC 原语蓝图 v2（`ugc_declarative_v2.gd`）、二级可变参数检视器与 `blueprint.*` 远程校验注册接口。
- **`r26`** · [专项记录](history/r26.md)：完成 `02/03/04/09` 四大室内空间叙事构图重构、雨天步入店檐/摊棚自动收撑伞迟滞保护，以及 `nature.*` ACP 协议接入。
- **`r24` / `r25` / `r25.1`** · [r24](history/r24.md) · [r25](history/r25.md) · [r25.1](history/r25.1.md)：构建自动晴雨气候循环、水体鱼影与飞鸟/蝴蝶/萤火虫生态、6 轨立体声环境音及 `3.4m` 角色专属配色宽雨伞。

### `r4` – `r23.1` 系列 · SUMMERHOUSE 3D 像素地基、百倍性能架构与自主微生活
- **`r22` / `r23` / `r23.1`** · [专项记录](history/r23.1.md)：确立全部内置场景确定性 `inst_uid`、无上限 `R8` 地板分区贴图、16 窗全向室内采光、工作台历史与装修控制器解耦、屏幕投影防重叠像素气泡及零依赖 Python `MaiValleyClient` SDK。
- **`r20` / `r21`**：实现动森式 `45°` 八向家具摆放、`2×2` Bayer 遮挡镂空透视、`MultiMesh` 硬件合批等六大 `>100×` 性能支柱，以及 `ValleyAutonomousLifeDirector` 六类智能家具可供性自主微生活。
- **`r4` – `r13`** · [早期基线归档](history/00-Mai-Valley-v3-架构与SUMMERHOUSE管线基线.md)：确立 `1.0m = 16.0px` 正交像素管线、`39×5` 无纯黑阶梯色板、分层岛建悬崖瀑布地形与 `ValleyResidentActor` 呼吸眨眼/16 段折腰落座地基。

## 2. 历史原始文档归档目录（`docs/history/`）

- [`history/r32_phase2.md`](history/r32_phase2.md) — r32 Phase 2 四角色六向立绘、竖直深度与完美像素记录
- [`history/r32_phase1.md`](history/r32_phase1.md) — r32 Phase 1 单轨角色规范与 UGC 接入自审加固记录
- [`history/r31.2.md`](history/r31.2.md) — r31.2 居民局部让路与窄桥错身实测记录
- [`history/r31.1.md`](history/r31.1.md) — r31.1 寻路与座位预留复测说明
- [`history/r31.md`](history/r31.md) — r31 环境光影、湿地涟漪、踏草回弹与晨雾记录
- [`history/r29.2.md`](history/r29.2.md) / [`history/r29.1.md`](history/r29.1.md) / [`history/r29.md`](history/r29.md) — 位移步态与转弯加减速演进
- [`history/r28.1.md`](history/r28.1.md) — 二层外梯与多层台面 `surface_binding` 说明
- [`history/r26.md`](history/r26.md) — 四大室内构图重构、自动收撑伞与自然层 ACP 接入
- [`history/r25.1.md`](history/r25.1.md) / [`history/r25.md`](history/r25.md) / [`history/r24.md`](history/r24.md) — 宽雨伞、动态天气生态与环境音
- [`history/r23.1.md`](history/r23.1.md) — 会话草稿、隔墙交互拦截与屏幕投影气泡排版
- [`history/00-Mai-Valley-v3-架构与SUMMERHOUSE管线基线.md`](history/00-Mai-Valley-v3-架构与SUMMERHOUSE管线基线.md) — r4–r13 早期地基记录
