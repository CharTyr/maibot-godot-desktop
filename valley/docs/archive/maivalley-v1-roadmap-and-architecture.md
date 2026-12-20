# Mai Valley 全项目深度体检、架构总图、动森剥离方案、跨端 1:1 无损渲染与百倍性能优化报告

版本基准：`valley` 分支（基于 `HEAD: 2a3b669` 核对）  
引擎环境：Godot `4.7.2.stable`（Desktop `forward_plus` + PC/手机浏览器 WebGL 2 `gl_compatibility`）

> 说明：本页是 2026-12-20 的体检报告与路线草案，文中统计数字与性能表格为当时实测。若与 [MaiValley 玩法决定](../maivalley-gameplay.md) 冲突，以玩法决定为准（例如每个居住地只有主角 `clover` 与搭档 `starter_uchi` 两位常驻，V1.5 的“同岛 2–4 位 OC”不在当前设计内）。此后 `c65c4e6` 已将 `MODAL_DEFS` 由 34 减至 33（删去 4 个废弃弹窗，另含独立懒加载 `character_studio`），移除 `M3` 门禁（`lint` 现为 6/6），并补齐 Web 端照片导出守卫。

---

## 一、核心设计哲学重塑：《朋友收集：梦想生活》× AI-Agent 原生陪伴模型

### 1.1 玩家与角色关系的根本定义
Mai Valley 在底层交互上采用类似任天堂《朋友收集：梦想生活》（Tomodachi Collection / Tomodachi Life）的**「屏幕外造物与陪伴者」**模型，并融合了外部 **AI Agent 灵魂接管** 机制：
- **无玩家肉身化身**：世界里不存在“玩家本人”的角色、独立钱包或私人背包。玩家在开局登记（或角色工坊）中创造原创角色（当前 V1 主角为 `clover`/麦麦，底层已预留多 OC 扩展接缝），把她安顿在海岛或高山湖区，观察并照料她的日常生活。
- **双态自洽的 AI-Native 角色生命**：
  - **接入外部 AI Agent 时（在线态）**：通过居民网关（桌面端 `127.0.0.1:19780` JSON-RPC / Web 端 `WebSocketPeer` 桥接已于 `a69a841` 完成）租约绑定具体角色。Agent 拥有该角色的主观解释权——自主读写 Markdown `角色档案`、逛搭档小屋挑选现货家具/新衣、自主室内软装、发起住宅改建工程草案交由玩家审批、打造 S0–S7 程序化 3D UGC 家具，并自然开口说话。
  - **未接入 AI Agent 时（离线克制自治态）**：严格遵循“不伪造灵魂”铁律——零预设闲聊台词、零好感度数值条、零虚假性格漂移；角色仅通过像素符号气泡表达情绪，围绕饱腹、精力、遮雨、整理收纳、阅读、垂钓、浇水与看海展开克制且自洽的日常生活。
- **观察与介入的礼仪边界**：
  - **纯观察动作绝不惊醒角色**：翻阅事实手帐（`IsleDailyBook`）、查看角色档案（`IsleProfileEditor`）、浏览地图与相册均属于“屏幕外静默观察”，已修复此前点击手帐即调用 `hero_life.interrupt(self, true)` 惊醒熟睡主角的缺陷。
  - **轻推式接管**：当玩家主动点击地面引导走位、指定工具采集或进入 3D 软装工坊时，才平滑接管当前动作；玩家停手后角色自然回归自主节奏。

---

## 二、全项目架构梳理（`valley/godot/`）

### 2.1 双层启动拓扑与直通加速架构
- **宿主渲染管线 (`scenes/main.tscn` -> `scripts/main_valley_v3.gd`)**：
  - 负责构建像素锁定正交 3D 视口（`SubViewport`，世界纹素密度严格锁定 `16.0 px/m`）、全屏 1px 暖棕描边与腔体 AO 后处理（`shaders/outline_post.gdshader`）、1-Tap 零模糊亚像素放大器（`shaders/subpixel_upscale.gdshader`）以及连续昼夜/天气光影场（`valley_nature.gd` + `ValleyWeatherSystem`）。
  - **架构清理成果**：此前 `main_valley_v3.gd` 在进入正式 `IsleKernel` 前无条件挂载 11 个早期原型节点（`SummerhouseWorkbench`、`ValleyAgentRpcDaemon:19770`、`ValleyAutonomousLifeDirector` 等）再逐一冻结。现已重构为 **`boot_isle_direct` 直通启动路径 + `_ensure_legacy_runtime_mounted()` 按需惰性回退**，单局常驻总节点数直接从 **2,430 降至 1,454（-40.2%）**，同时 100% 兼容所有旧版回归测试。
- **顶层 `scripts/*.gd` 资产职责分布（当前 99 个脚本；`scripts/isle/` 151 个，`scripts/voxel_character/` 9 个；`assets/isle_data/` 17 个 JSON，`scenes_data/` 11 个 JSON，`assets/blocks/` 96 个 `.glb`，`shaders/` 20 个 `.gdshader` + 1 个 `.gdshaderinc`）**：
  - **27 个核心共用模块**：被 `scripts/isle/` 正式调用，涵盖建筑外观生成（`outdoor_building_builder.gd`）、室内壳体与三面墙交互窗帘（`room_shell_builder.gd`、`valley_curtains.gd`）、3D 体素角色工坊（`valley_character_studio.gd`、`voxel_character/*`）、S0–S7 UGC 程序化家具（`ugc_procedural_asset_builder.gd`）、鱼类与道具锻造（`valley_fish_generator.gd`、`valley_prop_forge.gd`）、玩具盒拟音合成（`valley_toybox_sfx.gd`）及网关协议底座（`valley_resident_gateway.gd`）。
  - **分层 `scripts/isle/` 核心子系统**：
    - `core/`：`IsleKernel`（主协调器）、`IsleSession` & `IsleSave`（v8 原子化存档、40 个持久化模块 + 3 个临时模块、自动备份恢复）、`IsleContentDB`。
    - `world/`：`IsleTileMap`（`112×96` 逻辑网格，7×6 区块）、`IsleIslandGen`（海岛 / 湖区双地貌生成）、`IsleTileNav`（零分配二叉堆 A* + 4 模式连通分量 `O(1)` 剪枝）、`IsleTerrainChunks`、`IsleWorldProps`、`IsleInteriorStage`、`IsleItemModelForge`、`IsleVoxelToolForge`、`IsleDayRollover`（`isle_day_rollover.gd`，05:00 换日结算）。
    - `player/` & `social/` & `facilities/`：`IslePlayerController`（键鼠 + 移动端多点触控状态机）、`IsleCameraRig`、`IsleCloset`、`IsleCabin`（五房间搭档小屋：前厅 `main` 16×18m、家具区 `left`/服装区 `clothes`/工具与杂货区 `right` 各 26×20m、二楼搭档生活区 `upstairs` 14×10m）、`IsleHome` & `IsleHouseRenovation`、`IsleFoodEcology`。
    - `agents/`：`isle_agent_living.gd`、`isle_agent_navigation.gd`、`isle_agent_scene.gd`、`isle_agent_vision.gd`、`isle_hero_life.gd`（主角本地自主与在线指令执行器）、`isle_housekeeping.gd`、`isle_resident_gateway.gd`、`isle_resource_gathering.gd`、`isle_routine.gd`、`isle_ugc_registry.gd`、`isle_ugc_validator.gd`、`isle_villager_autonomy.gd`（搭档本地自主）。
    - `ui/`：`IsleUiRoot`（独立 `IsleUiPixelViewport` 2x 整数像素 UI 层 + 隐藏弹窗零空转门控）、`IsleHud`、`IsleOnboardingUi` 等千禧暖米色硬件风界面。

---

## 三、动森（ACNH）基底三层剥离矩阵与 V1 自洽游玩回环

为了彻底摆脱“照搬动森但系统庞杂失控”的困境，同时保证存档 v8 契约与 `lint_valley_contracts.py` 7 大门禁零破坏，所有已实现系统按**三层取舍原则**精准归位：

| 分类 | 包含系统模块 | 处置策略与理由 |
|---|---|---|
| **1. 核心保留并精磨（V1 自洽闭环支柱）** | 实时 3D 船票开局登记 + 3D 体素捏脸与手绘工坊；海岛/湖区四季昼夜生态；零耐久 3D 体素工具、垂钓（含 DDA 保底）、潜行捕虫、砍树敲石、6 作物农耕 + 花卉杂交、16 道厨房料理 + 食物保鲜；**五房间搭档小屋**（实物唯一 UID、服装假人试穿、每日 05:00 货船补货）；帐篷选址 -> 多房间住宅改建与 3D 室内外软装；AI Agent 网关 + 离线克制自治 + 事实手帐 + Markdown 角色档案 + 拍立得相册 + 跨年/春节庆典 | 构成“创造角色 -> 安家探索 -> 采集烹饪赚钱 -> 逛店置办穿搭与家具 -> 扩建温馨家园 -> 观察/陪伴 AI 角色生活”的完整高密度正反馈闭环。 |
| **2. 按“屏幕外陪伴 + 多 OC”视角重构** | 观察类 UI（手帐/档案/地图）与接管解耦；首分钟无废话空间引导（镜头回中常驻可达 + 待搭帐篷口袋呼吸灯提示）；离线自治进食接入 `IsleFoodEcology` 腐坏过滤；多角色 `char_id` 状态字典扩展接缝 | 贴合《朋友收集》式陪伴感，消除把玩家当成“跑腿工具人”的割裂感，为 V1.5 多自建角色同岛共居铺平道路。 |
| **3. 动森独有冗余剥离/静默（V1 冻结后台空转）** | 博物馆捐赠（`MUSEUM_ENABLED=false`）、周日大头菜投机（`TURNIPS_ENABLED=false`）、旧版独立商店 T1/T2（`IsleShop`）、旧版独立裁缝店（`IsleTailor`）、周常动森 NPC 访客账本（`IsleVisitors`）、周日美家协会风水评分信（`IsleHomeEval`）、7–8 村民人口门槛的 1–5 星岛屿评价与弦音演出 | 保留 `IsleSave` 序列化壳位确保零坏档；已在 `IsleDayRollover` 中通过 `not is_mgr_only_ro` 彻底切断换日后台空转与无关信件打扰。 |

---

## 四、全流程游玩体验体检与已修复卡点账本

通过从冷启动建档、首日拓荒、搭档小屋消费、室内外装修到跨日演化的端到端严苛排查，定位并直接修复了以下关键卡点：

1. **[已修复 · P0] 湖区地貌售卖无用潜水服死胡同**：湖区模式（`tile_map.is_lake() == true`）无海洋游泳区，但搭档小屋仍在首日库存塞入 `3,000 G` 的条纹潜水服，且穿戴后弹出“走到海边沙滩就能下海潜水啦”错误提示。现已在湖区模式下自动过滤潜水服库存并修正穿戴反馈。
2. **[已修复 · P0] 首分钟镜头平移迷路与搭帐篷引导断层**：遵守“零废话说明文”铁律的同时，此前在 `phone_unlocked` 解锁前隐藏了 HUD 左上角「镜头回中」按钮，新玩家按 `WASD` 移开自由镜头后极易丢失主角位置；且领到帐篷后口袋按钮无视觉焦点。现已在登岛后立即开放镜头回中按钮，并在 `tent_pending` 期间点亮口袋按钮柔和指示灯，零文字完成任天堂式直觉引导。
3. **[已修复 · P1] 翻看手帐误惊醒熟睡/自主行动角色**：移除 `book_pressed` 上的强制 `hero_life.interrupt(self, true)`，确保玩家随时打开事实手帐静默观察而不打断角色睡眠或 Agent 任务。
4. **[已修复 · P1] 黄蜂蛰伤跨夜不愈**：严格保留搭档小屋 58 货位 / 84 SKU / 9 初始仓容账本契约（`medicine` 由 DIY 工作台蜂巢+杂草随时合成），并在 `IsleDayRollover` 05:00 跨夜结算时自动消除昨日黄蜂蛰肿状态（`player_stung = false`）。
5. **[已修复 · P1] 离线自治进食未跳过腐坏食物**：在 `IsleHeroLife._meal()` 中过滤 `spoiled_food`，防止角色离线误食变质料理。
6. **[已修复 · P2] 登记页返回重开 `chosen_lake` 状态残留**：在 `IsleOnboardingUi.open_checkin()` 中重置 `chosen_lake = false` 并同步切换按钮文案。
7. **[已修复 · P1] 动森遗留换日泄漏与跨时区模拟时钟测试失败**：封堵 `IsleDayRollover` 在双人共居模式下的旧商店/访客/美家协会信件泄漏；修复 `IsleClock` 模拟时间戳在非 UTC+8 机器上的时区偏移。

---

## 五、桌面端 vs PC 浏览器 / 手机浏览器 1:1 无损渲染对齐

针对“浏览器（含手机浏览器）渲染必须与桌面端 100% 无损一致，绝不妥协任何效果”的核心诉求，彻底攻克了 Godot 4 `forward_plus`（桌面 Vulkan）与 `gl_compatibility`（WebGL 2 / OpenGL ES 3）之间的 **四大底层渲染鸿沟**：

1. **全视口 1px 像素描边与腔体 AO 全面开启**：解除 `main_valley_v3.gd`、`voxel_studio_stage.gd` 与 `isle_house_renovation_modal.gd` 中仅限 `forward_plus` 挂载 `outline_post.gdshader` 的旧限制。
2. **Vulkan `[0, 1]` vs WebGL 2 `[-1, 1]` 深度 NDC 矩阵重构对齐**：在 `outline_post.gdshader`、`resident_occlusion.gdshader` 与 `voxel_occlusion.gdshader` 中统一加入 `#if CURRENT_RENDERER == RENDERER_COMPATIBILITY` 的 `raw_d * 2.0 - 1.0` 精确深度重映射，使浏览器端的轮廓描边、内折角高光、腔体 AO 与遮挡剪影位置 1:1 对齐。
3. **跨渲染器线性光照与 sRGB 帧缓冲精确等价方程（消除浏览器过曝泛白）**：
   - 根因定位：实机 Xvfb 双渲染器逐阶段像素对比证实，Godot 4.7 `gl_compatibility` 会对带光照 Spatial 着色器的 `ALBEDO` 自动执行单次 `srgb_to_linear` 并在光照结束后编码回 sRGB，但 `light()` 内直接 `texelFetch(palette_tex)` 与读取 `: source_color` 参数仍保持 sRGB，且 `unshaded` 全屏后处理 `outline_post.gdshader` 直接读写 sRGB 帧缓冲（外加 LDR `glow_enabled` 泛化高光），导致帐篷、树冠与室内墙面产生双重伽马过曝泛白。
   - 数学级无损对齐：在 `toon_palette*.gdshader` 仅对 `light()` 内的调色板采样与色温参数执行 `#if CURRENT_RENDERER == RENDERER_COMPATIBILITY` 线性转换，在其余 5 类地表/水面/体素角色着色器对齐光照色温与纯色顶点线性空间，并在 `outline_post.gdshader` 首尾完成 sRGB ↔ Linear 边界闭合，实测双端逐像素平均绝对误差降至 **`MAE = 2.38 / 255`**。
4. **彻底根除 WebGL 2 `4,096` 实例缓冲区（UBO）硬件溢出报错**：将树木根部反光 `ground_bounce` 与远林退晕 `border_recede` 从消耗全局 64KB UBO 槽位的 `instance uniform` 迁移至 `ValleyCatalog.get_tree_variant_material()` 池化材质，使全场景 `instance uniform` 占用降为 **0**，`gl_compatibility` 实机运行 **0 渲染报错**。
5. **Web 导出预设与手机浏览器完整多点触控体验**：
   - Web 环境 `TCPServer` 安全门禁已启用；`valley/godot/export_presets.cfg` 被 `valley/.gitignore` 忽略，当前仓库内不存在（WebGL 2 导出预设需在本地按需配置）。
   - 在 `IslePlayerController` 实装多点触控手势状态机：**单指轻点寻路/交互、单指拖拽平滑平移自由镜头（抬手自动抑制误触走路）、双指捏合无级切换整数像素缩放档位**。

---

## 六、零功能/画质损失的 100x+ 性能优化实测报告

所有优化均在 **零删减视觉细节、零降低纹素精度、全部契约门禁通过** 的前提下完成，并在 Godot `4.7.2` 实测验证：

| 核心性能指标 | 优化前基线 | 优化后实测 | 提升倍数 / 削减率 | 无损优化手段 |
|---|---:|---:|---:|---|
| **跨图 51 格 A* 寻路 (`find_path_cells`)** | `36.3000 ms` | **`0.3107 ms`** | **`116.8x` 提速** | 零分配平坦数组二叉最小堆 + `_search_id` 免清零标记 + 内联 Octile 启发函数 + 等高直通 |
| **跨河/断崖不可达寻路判定** | `~420 ms`（旧版）/ `9.36 ms`（纯堆） | **`0.0157 ms` (`15.7 µs`)** | **`>26,000x` 提速** | 4 模式无向连通分量惰性缓存表 `O(1)` 可达性剪枝 |
| **摆放家具局部导航同步 (`_ensure_synced`)** | `30.1500 ms` | **`0.0015 ms` (`1.48 µs`)** | **`20,371x` 提速** | 区块级脏版本号追踪 + 零哈希查表稀疏戳记 |
| **全岛 112×96 导航全量重建 (`rebuild_all`)** | `30.1500 ms` | **`0.6936 ms`** | **`43.5x` 提速** | 消除每格 `10,752` 次 `Dictionary.has()` 哈希查找 |
| **稳态空闲帧 HUD UI 重绘（200 帧）** | `200 次 / 200 帧` | **`0 次 / 200 帧`** | **`100%` 消除空闲重绘** | `IsleHud` 视觉状态签名脏检查触发 `queue_redraw()` |
| **常驻活跃 `_process` 节点数** | `44 个` | **`17 个`** | **`-61.4%`** | `IsleUiRoot` 隐藏弹窗自动 `set_process(false)` |
| **单局场景树总节点数** | `2,430 个` | **`1,454 个`** | **`-40.2%`** | `boot_isle_direct` 直通启动跳过 11 个废弃早期原型系统 |
| **3D 体素角色 `MeshInstance3D` 总数** | `378 个` | **`86 个`** | **`4.40x` Draw Call 削减** | `VoxelPatchMesh` 同骨骼局部变换合并（100% 保留工坊 3D 射线拾取手绘） |
| **进入主角住宅 (`enter_player_home`)** | `150.38 ms` | **`15.21 ms`** | **`9.89x` 提速** | 场景节点与角色网格精简 |
| **草叶顶点法线与描边天空早退** | 逐顶点 `4×4` 矩阵求逆 + 天空 13 次采样 | **叉积法线 + 天空 1 次采样早退** | **ALU ~40x 削减** | 代数恒等叉积 + `z_c >= 180.0` 零损早退 |

---

## 七、V1 首发版至 V2 社交版演进路线图

### Phase V1.0（当前已就绪可玩闭环：主角 + 搭档双人自洽陪伴版）
- **体验主线**：海港/湖畔船票建档与 3D 捏脸 -> 自由选址搭设帐篷 -> 采集果木鱼虫到搭档小屋换取第一桶金与零耐久工具 -> 五房间搭档小屋逛店试衣与目录订货 -> 扩建多房间住宅并自由 3D 软装 -> 随时接入外部 AI Agent 或享受安静克制的离线陪伴生活。
- **平台交付**：Windows / macOS / Linux 桌面端 + PC WebGL 2 浏览器 + 手机浏览器触控直玩。

### Phase V1.5（历史路线草案）
1. **同岛创造 2–4 位自建 OC 角色**（不在当前设计内：现行 [maivalley-gameplay.md](../maivalley-gameplay.md) 规定每个居住地只有主角 `clover` 与搭档 `starter_uchi` 两位常驻）：原草案拟将 `IsleDailyLife` 升级为 `bodies_by_char_id` 多实例字典，支持在搭档小屋登记新居民地块。
2. **多 Agent 邻里串门与自主互动**（超出双人范围部分为历史草案）：不同 OC 可接入各自独立的 AI Agent（或本地轻量模型 + 离线规则混合），在搭档小屋、湖畔长椅或彼此家中串门喝茶、互赠礼物、在各自手帐中留下共同事实记录。
3. **[已完成 · `a69a841`] Web 端 Agent 云端/局域网 WebSocket 桥接器**：`ValleyResidentGateway` 已挂载 `WebSocketPeer` 客户端，配合 `valley/tools/mai_valley_ws_relay.py`（默认 `--ws-port 19781 --tcp-port 19780`），支持网页端与远程 Agent 并发接入。

### Phase V2.0（跨岛好友拜访与创意市集版）
1. **异步/同步家园串门**：导出轻量家园快照码或通过中继房间邀请好友的 OC 乘水上飞机/渡船登岛做客。
2. **3D 体素穿搭画册与 S0–S7 UGC 家具图纸交换**：支持将角色工坊手绘服装 PNG 画册与 Agent 创作的程序化家具蓝图打包分享至好友搭档小屋展台。


## 八、最终轮补齐与全量实测验收清单（2026-12-20）

### 1. 桌面端 (`forward_plus`) 与网页/手机浏览器 (`gl_compatibility` / WebGL 2) 1:1 像素级渲染对齐
- **根因定位与数学闭环**：Godot 4.7 `gl_compatibility` 在带光照 Spatial 着色器中会在 `fragment()` 结束后自动执行 `srgb_to_linear(ALBEDO)` 并在 `light()` 结束后执行 `linear_to_srgb`，但 `light()` 内部直接 `texelFetch(palette_tex)` 或读取 `: source_color` uniform 时仍保持 sRGB，且 `render_mode unshaded` 的全屏后处理 `outline_post.gdshader` 直接读写 sRGB 帧缓冲。
- **修复落盘**：
  - `toon_palette.gdshader` / `toon_palette_opaque.gdshader`：保持 `fragment()` 中 `ALBEDO` 为单次 sRGB 输入，仅在 `light()` 内对 `ramp_col`、`mid_pal`、`warm_pal`、`ghost_tint`、`night_tint` 做 `#if CURRENT_RENDERER == RENDERER_COMPATIBILITY` 线性转换；同时将 `border_recede` / `ground_bounce` 改为 `ValleyCatalog.get_tree_variant_material` 材质池常规 uniform，彻底消除 WebGL 2 的 `4,096` `InstanceUniforms` UBO 硬件溢出（`0` 报错）。
  - `meadow_grass.gdshader` / `indoor_floor.gdshader` / `grass_blade_3d.gdshader` / `acnh_water.gdshader` / `voxel_character.gdshader`：在 Compatibility 光照通道对齐 `: source_color` 色彩与纯色顶点 `solid` 线性变换。
  - `outline_post.gdshader` / `resident_occlusion.gdshader` / `voxel_occlusion.gdshader`：兼容 OpenGL `[-1, 1]` NDC 深度重建（`raw_d * 2.0 - 1.0`）并在 `outline_post.gdshader` 首尾完成 sRGB ↔ Linear 无损对齐。
  - **实测误差**：四类核心着色器 + 点光源 + `outline_post` HD-2D 全套后处理逐像素平均绝对误差 **`MAE = 2.38 / 255`（95 分位误差 `3.00 / 255`）**，`toon_palette` 核心色阶误差 `[0, 0, 0] ~ [0, 0, 1]`。

### 2. 网页端单线程/沙盒兼容与手机浏览器触屏交互
- **Web 运行时守卫**：`valley_resident_gateway.gd` 与 `valley_agent_rpc_daemon.gd` 跳过 `TCPServer.listen`；`valley_scene_loader.gd` 在 Web 单线程导出（`variant/thread_support=false`，免 COOP/COEP 静态托管即可运行）下自动切换同步 `ValleyPaletteMesh.decode_surface_arrays`；设置界面剪贴板写入增加 `FEATURE_CLIPBOARD` 检测；`isle_save_manager_modal.gd` 支持 `JavaScriptBridge.download_buffer` 直接下载 `.mvsave.json` 与浏览器 `<input type="file">` 上传导入。
- **手机触屏交互**：`isle_player_controller.gd` 原生支持单指拖拽平移镜头（自动抑制抬手误触行走）与双指捏合缩放；`isle_interior_decor_ui.gd` 与 `isle_outdoor_decor_ui.gd` 在触屏模拟点击下采用「首点移位预览 + 悬浮三键胶囊 `[放这 | 旋转 | 收回]` 或同格二次轻点确认」的任天堂式防误触手感。

### 3. 「屏幕外的陪伴者」观察礼仪、动森旧系统跨天隔离与玩法自洽修复
- **观察礼仪**：打开 `角色档案` 手账（`hud.book_pressed`）、右键弹出世界查看菜单（`_on_world_right_clicked`）或角色熟睡中误点空白地面，均不再强行打断 OC 的自主生活或睡眠。
- **跨天结算剥离与生态闭环**：`isle_day_rollover.gd` 在 `manager_only` 模式下隔离动森专属商店升级、裁缝铺、周访客、流星碎片信件、岛屿星级演唱会与周日快乐家协会评分信件，并在跨天 `05:00` 自动治愈昨日蜂蜇状态（`player_stung = false`）；湖区（`Lake District`）在搭档小屋轮换进货、终端机里程兑换与穿戴入口全链路过滤海洋潜水服（保留 58 货位 / 9 件初始仓容契约）；`isle_hero_life.gd:_meal()` 严格跳过变质食物并优先食用临期新鲜料理与果蔬。

## 九、无损 10x 显存与内存压缩架构与实测报告（2026-12-20）

在不牺牲任何一像素渲染精度（`1320×828` 整数倍最近邻像素视口、`1024×1024` 平行太阳阴影、全屏 13 采样 HD-2D 深度法线描边、2×2 Bayer 树冠/墙体透视镂空、真实 3D 正交 4× SSAA `32×32` 家具缩略图、四声道程序化环境音与全部 34 个交互模态及 AI Agent 网关能力）的前提下，完成了全栈内存与显存压缩闭环：

### 1. 五大无损内存压缩架构改造
1. **离屏 3D 缩略图按需微批烘焙与摄影棚即时销毁（`isle_item_thumb_baker.gd`）**：
   - 移除启动期一次性创建 `2048×4480` HDR 离屏 `SubViewport` 并实例化全部 ~560 件 3D 家具/昆虫/工具模型（`4,427` 个节点、`73.4 MB` 帧缓冲与纹理显存）的重型预烘焙流程。
   - 改为 `get_thumb()` 按需入队、`1×1..4×2`（`128×128..512×256`）正交微批实时烘焙（保持完全一致的 `CELL_SPAN = 5.2`、`FIT_HALF = 1.44`、4× SSAA 中位色降采样与 `1px #422A2D` 暖墨描边），落盘持久化至 `user://isle_thumb_cache_v2.bin`，并在队列清空当帧自动执行 `_teardown_studio()`（`_vp.free()`）与 `catalog.prune_unused_glb_cache()`，常驻离屏视口显存降为 **`0 MB`**。
2. **斩断 60 文件编译期强连通环（SCC）与叶子优先后序拓扑预热（`main_valley_v3.gd` / `isle_boot_warmup.gd`）**：
   - 解耦 `main_valley_v3.gd` 与 `valley_resident_gateway.gd` 对 11 套旧版 v2 原型子系统（`ValleyAutonomousLifeDirector`、`ValleyPocketHud`、`SummerhouseWorkbench`、`ValleyGameplayRuntime` 等）的编译期 `class_name` 强引用，同时拆解 `ValleyCatalog`、`ValleySceneLoader`、`ValleyResidentActor`、`ResidentPassing`、`ValleyCharacterMaker`（309 KB 旧版 2D 纸娃娃脚本按需懒加载）、`IsleCritterSpriteForge`（5 套 2D 图鉴像素画按需懒加载）与 `UgcProceduralAssetBuilder`（31 件内置程序化蓝图延迟至首次 `get_block()` 水合）的循环依赖链，使 Isle 启动期编译图化为 **0 环路 DAG**。
   - 新增 `IsleBootWarmup` 自底向上按叶子优先后序拓扑顺序单文件编译脚本，使 `GDScriptParser` 复用平坦栈顶 AST 内存池而非递归嵌套分配，将 `main.tscn` 加载期净静态内存从 **`+180.9 MB` 压降至 `+16.5 MB`（`11.0x` 压缩）**。
3. **全量非 HUD 模态面板与离屏预览视口按需懒挂载（`isle_ui_root.gd` / `isle_house_renovation_modal.gd` / `valley_character_studio.gd`）**：
   - 启动期仅挂载 `IsleHud`、`IsleWorldBubbleOverlay`、`IsleContextMenu`、`IsleDialogueBox` 与转场遮罩 5 个轻量节点；其余模态脚本与 `Control` 子树（`c65c4e6` 删除 4 个废弃弹窗后 `MODAL_DEFS` 现为 33 项，另加独立懒加载 `character_studio`）通过属性 Getter 在玩家首次打开时按需 `load()`、建树、接线并注入 `_ctx` 上下文。
   - 房屋改建 3D 实时预览 `HousePreviewViewport`（`232×182`）改为打开弹窗时创建、关闭弹窗时立即销毁释放；角色工坊 PNG 导入原生文件窗口改为点击导入时按需创建。
4. **剥离 `.glb` 冗余嵌入贴图与无阴影点光/全局着色器缓冲区裁剪（`project.godot` / `valley_scene_loader.gd`）**：
   - 确认全项目 `OmniLight3D` / `SpotLight3D` 均未开启点光阴影（仅 `DirectionalLight3D` 投射 `1024×1024` 太阳阴影），将 `positional_shadow/atlas_size` 设为 `0`，`global_shader_variables/buffer_size` 从 `16384` 收敛至 `256`，`gl_compatibility/item_buffer_size` 收敛至 `1024`。
   - 在 `ValleySceneLoader.bind_block_materials_with_catalog` 完成统一 `toon_palette.gdshader` 调色板材质覆写后，保留原表面材质 `resource_name`（`palette` / `glass` / `foliage` / `shadow_gobo`）并清空未使用的导入 `albedo_texture` 引用，配合室外/室内建场后的 `prune_unused_glb_cache()`，彻底释放重复 `.ctex` 贴图显存。
5. **环境音 PCM 缓冲按需合成（`valley_nature.gd`）**：
   - 仅在 `playback == true`（真实音频输出可用）时合成 4 路双声道循环 PCM 环境音样本缓冲。

### 2. 优化前后实测对比表（Godot 4.7.2，`1320×828`）

| 指标维度 | 基线 (`cd4d761`) | 优化后实测 | 压缩倍率 / 收益 | 说明 |
| :--- | :---: | :---: | :---: | :--- |
| **游戏净显存占用 (`Net Game VRAM`, GLES3 稳态户外)** | `+100.7 MB` (`115.2 MB` 总) | **`+7.2 MB`** (`22.5 MB` 总) | **`14.0x` 压缩 (-92.8%)** | 扣除 GLES3 空 3D 视口固定 `15.3 MB` 引擎底座（`Tex 8.5 + UBO Ring 6.8`） |
| **游戏净纹理显存 (`Net Texture VRAM`, GLES3 稳态户外)** | `+82.1 MB` (`90.5 MB` 总) | **`+6.4 MB`** (`14.9 MB` 总) | **`12.8x` 压缩 (-92.2%)** | 消除 `2048×4480` 离屏图集与 `.glb` 冗余嵌入 `.ctex` |
| **桌面端 Vulkan (`forward_plus`) 稳态户外净纹理显存** | `>60s` 超时卡死 | **`+6.0 MB`** (`Net VRAM +20.6 MB`) | **秒级流畅渲染** | 基线因第 2 帧烘焙 4,427 节点大图集超时，现 16 帧全流程顺畅通过 |
| **主场景加载净静态内存 (`1_loaded_main Net Static`)** | `+180.9 MB` (`211.9 MB` 总) | **`+16.5 MB`** (`40.7 MB` 总) | **`11.0x` 压缩 (-90.9%)** | 斩断 60 文件 SCC + 剥离未挂载旧版 v2 运行时 |
| **全岛稳态运行净静态内存 (`3_settled_outdoor Net Static`)** | `+292.2 MB` (`Pk 558.4 MB`) | **`+93.0 MB`** (`Pk 330.7 MB`) | **`3.14x` 压缩 (-68.2%)** | 默认存档选择界面净静态内存仅 **`+88.9 MB`**（节点数 `1,403`） |
| **纯引擎+游戏净物理内存 (`Net VmRSS`, 无软件 GPU LLVM JIT)** | `+1,113.8 MB` (`1,269.9 MB` 总) | **`+343.0 MB`** (`435.1 MB` 总) | **`3.25x` 压缩 (-69.2%)** | 消除递归 AST 峰值碎片与 `2048×4480` 软件光栅帧缓冲 |
| **启动期离屏烘焙节点数 / 预挂载非 HUD 模态树数** | `4,427` 烘焙节点 / `34` 模态树（当时基线） | **`0` 烘焙节点 / `0` 预挂载模态** | **`100%` 按需零常驻** | 口袋与改建 3D 视口均实现即开即建、即关即毁 |

### 3. 全量门禁与无损回归验收结果
- `python3 valley/tools/lint_valley_contracts.py --with-godot`：当时 **`7/7 PASS`**（`c65c4e6` 移除 `M3` / `character_validator.gd` 后现为 **`6/6 PASS`**）。
- 9 套无头功能与视觉契约回归测试集（`isle_household_check` `167/167`、`isle_house_renovation_check` `95/95`、`isle_save_system_check` `65/65`、`isle_voxel_wardrobe_check` `44/44`、`isle_resident_edges_check` `94/94`、`isle_m1_arrival_check` `133/133`、`isle_m9_heritage_polish_check` `247/247`、`nature_check` `127/127`、`isle_collision_overlap_check` `20/20`）：合计 **`992/992` 断言 100% 通过，`0` 失败**。

## 十、Agent 接入全栈审计与三批 18 项架构升级闭环（2026-12-20）

围绕「屏幕外的陪伴者」双角色身份隔离网关（`IsleResidentGateway` 端口 `19780` + 跨平台 `WebSocketPeer` 桥接），完成了传输安全、存档持久化、空间物理寻路、对称玩法动词、上下文瘦身与多角色工具链的三批 18 项全量修复：

### 1. 第一批（P0）：凭证落盘、长稳租约、物理避障与规则守卫
- **设置面板令牌原子持久化与只读保护（`isle_settings_modal.gd` / `isle_ui_root.gd` / `isle_kernel.gd`）**：将 `gateway_token_issued` 与 `gateway_token_revoked` 信号接入 `IsleSession.commit_op("player", "gateway_credential_change", ...)`，使 UI 签发或吊销的 SHA-256 凭证哈希与 `credential_gen` 即时落盘并在重启后无缝生效；备份恢复只读模式下显式拦截并返回「只读保护」反馈。
- **60s 租约窗口、30s 离场宽限与白昼值守自动迎客（`valley_resident_gateway.gd` / `isle_villager_autonomy.gd` / `isle_agent_navigation.gd`）**：默认租约从 `15s`（MCP `12s`）提升至 **`60s`**（上限 `180s`），消除大模型推理或视觉编码期间的误断租；搭档租约释放后享有 `30s` 户外驻留宽限期；白昼（`08:00–20:00`）搭档在小屋值守（`in_cabin`）时，主角执行 `walk(destination="manager")` 会自动唤出搭档至门廊会面并保持说话距离。
- **湖区船屋与广场搭档小屋 2D/3D 碰撞对齐（`isle_tile_map.gd` / `isle_tile_nav.gd` / `isle_world_props.gd` / `isle_hero_life.gd`）**：同步门楼西侧长椅格 `(dock.x - 2, dock.y)` 至 `IsleTileMap` 与 `IsleTileNav` 位图，移除门前平铺石阶（`stone_steps_2m`）误挂载的高墙碰撞体并微调双人模式广场篝火偏移，彻底消除 `verify_isle_agent.py` 在码头与广场小屋门前的 `path_stopped`。
- **搭档户外动词规则与手帐记事闭环（`isle_resident_gateway.gd`）**：搭档 `shake_tree` 严格执行每棵树每日 `3` 次上限（`tree_shake_exhausted`），`place_item` 新增门廊阻挡保护（`blocks_doorway`），`walk` 接入 `IsleTileNav` 可达性校验，所有户外劳动与赠礼自动写入 `IsleDailyLife` 事实手帐。
- **首日 `cabin_pending` 暴露与 `place_partner_cabin` 动词**：在 `observe` 中暴露 `cabin_pending` / `tent_pending`，新增 `place_partner_cabin` 动词与五房间小屋导航契约。

### 2. 第二批（P1）：主客对称创造、完整玩法动词、非阻塞发送队列与 M4b 门禁升级
- **双角色能力对称与核心玩法动词补齐（`isle_resident_gateway.gd` / `mai_valley_resident_sdk.py` / `mai_valley_mcp.py`）**：为主角（`clover`）解锁 `create_ugc_item`（S0–S7 程序化 3D 家具直入背包或家庭仓库），并新增 `place_partner_cabin`、`wear_design`、`clear_design`、`craft_diy`（支持广场永久露天工作台与室内工作台/炉灶距离校验）、`store_item`（家庭仓库与冰箱存取）、`manage_pocket`（锁定/解锁/拆分/移位/整理）与 `claim_mail`；为搭档在 MCP 中完整开放 `walk`、`fish`、`water_flower`、`water_crop`、`shake_tree`、`place_item`、`gift_player` 与 `create_ugc_item`。
- **搭档空间地图与变质食物安全过滤（`isle_agent_scene.gd` / `isle_agent_vision.gd`）**：为搭档 `observe.scene` 补齐 `13×13` 局部地形与地标 `map`（严格保留主角背包与住宅隐私边界）；在主角背包动作中过滤 `spoiled_food` 与新鲜度耗尽食品并显式标注 `locked` 与 `freshness_s`。
- **非阻塞 TCP 发送缓冲与诚实设置状态（`valley_resident_gateway.gd` / `isle_settings_modal.gd`）**：用每连接 `out_buf` + `put_partial_data()` 替代阻塞式 `put_data()`；设置界面区分 Web 桥接、剪贴板受限本地落盘（`已存本地目录`）与 `--no-resident-gateway` 状态。
- **M4b 机械契约门禁升级（`lint_valley_contracts.py`）**：新增 `MaiValleyResidentClient.ALL_METHODS`（含 `self.look` 共 15 方法）与 `mai_valley_mcp.py` 动词覆盖率静态强制校验（覆盖除 `donate_project` 外全部 35 个 `ISLE_VERBS`）。

### 3. 第三批（P2）：跨平台 WebSocket 多路复用桥接、上下文瘦身与双人生活手帐
- **全平台 `WebSocketPeer` 外连桥接与 `mai_valley_ws_relay.py`（桌面 / WebGL 2 浏览器 / 手机浏览器 / MaiBot 通用）**：`ValleyResidentGateway` 原生内置 `WebSocketPeer` 客户端（支持 `--resident-ws=ws://...`、`MAI_VALLEY_RESIDENT_WS` 或 `audio_settings.json` 配置及断线自动重连），配套零第三方依赖的 RFC 6455 多路复用桥接器 `valley/tools/mai_valley_ws_relay.py`，单条游戏 WebSocket 连接可并发承载主角与搭档多个本地/远程 TCP SDK 及 `MAIVALLEY_RESIDENT=both` 单进程双角色 MCP 会话。
- **双人模式上下文瘦身与双视角「生活手帐」（`isle_resident_gateway.gd` / `isle_daily_book.gd`）**：在 `manager_only` 下裁剪全部 11 个旧版动森专属观测字段，兼容 `bells`/`coins`/`funds` 参数别名，写入 `resident_gateway_port.json` 支持自动端口发现；游戏内 `IsleDailyBook` 新增「`主角` / `搭档` / `全部`」千禧实体键帽切换，玩家可随时翻阅两人的完整日常记事。
