# MaiValley 待办

2026-12-26 · 基于本地 `valley` 合流主线（在 PR #3 `874c616`、官方桌宠/MaiBot 伴随/r33、公共海港 Phase 1–6、WebGL2 预压缩分片构建、`eafbc62e` 音频拟音与定稿动效、r34 15 项改造、UGC 棋牌桌游系统全栈落地及性能/分发优化之上），已先后拍板 **家园营造（岛建）系统完整升级方案** 与 **多人联机「前往他人家园（实时串门）」方案**。

完整工程规格与数据契约见：
- **[家园营造（岛建）系统完整实现规格书](island-building-spec.md)**
- **[多人联机「前往他人家园（实时串门）」实现规格书](homestead-visiting-spec.md)**（排在岛建数据结构定型后推进，避免家园公开快照二次迁移）

（全局红线：保持 `IsleSave v8` 38 个持久化模块零新增、`MODAL_DEFS <= 34`、`APPS == 16`、`-28.5°` 面南舞台与可穿行规则、`forward_plus` / `gl_compatibility` 1:1 对齐及 `lint_valley_contracts.py` `7/7` 全绿。）

---

## 家园营造（岛建）验收清单（A–D 已完成）

2026-12-26 · Godot 4.7.2：`./valley/tools/build_all.sh --full` 通过，机械门禁 7/7；另跑开局 432 组参数矩阵及 Metal Forward+ 敞亭与拱门穿行录屏。详见[实现进度与验收账本](acnh_phase_progress.md#家园营造)。

### 批次 A · 地图四档参数、小群岛造陆与自由镜头耗材施工（[规格书 §1](island-building-spec.md#1-地图生成参数小群岛模板与填水造陆系统)）

- [x] **开局地图生成参数与群岛模板（§1.1）**：保持底层 `112×96`（42 acre）画布不变，海岛/湖区各扩充至 **6 套模板**（新增 `珊瑚群礁 · 散落星屿`、`双湾长堤 · 潟湖沙洲`、`千岛松汀`、`叠翠半岛`），在 `IsleOnboardingUi` Step 3 与 `IsleIslandGen.generate_island` 接入 `gen_params`（`land_scale: mini/small/medium/large`、`relief: flat/balanced/alpine`、`water_density: sparse/balanced/abundant`，存于 `tile_map.landmarks["gen_params"]`），落实主岛连通域、首日双 `3×3` 草地与群岛 `2..4` 格跨水保底校验。
- [x] **向水面填地块造陆与开凿海湾/湖道（§1.2）**：解除一刀切 `coastal_boundary_locked`，保留外框 `6` 格、南航站码头进出港航道、海岛/湖区木栈桥泊位光环与秘密海滩北航道保护；支持 `permit_waterscaping` 下的 **草地造陆（`SEA → L1 GRASS`）**、**滩岸造陆（`SEA → L0 BEACH / ROCK_SHORE`）** 与 **开凿海湾/湖道（`→ SEA`）**；动态重算 `river_mouths`，即时刷新 `water_depth_tex` 与 `IsleSeaField`，并将撑杆跳（`IsleTileNav` & `tool_vault_pole`）扩展至可跨 `1..4` 格 `SEA` 群岛海峡。
- [x] **自由镜头直刷、连铺锁层、64 步 Undo/Redo 与资源联扣（§1.3）**：支持快捷键 `B` 与营造栏 `[道路][水陆][悬崖][圆角][摆设][撤销][重做][收工]` 一体切换；全面改为自由镜头光标直刷 + Bresenham 按住拖拽连刷（堆/拆崖单笔锁定起笔层防连跳两层、`chamfer` 按格内四象限精准切角、开启 `meadow_grass.gdshader` `show_build_grid`）；按规格表自动联扣 **`pockets` + `home.storage_items`（非锁定项）** 材料（匠造路面擦除对称返材，造陆/堆崖靠 64 步按笔 Undo 无损原路退材，防挖空天然岛刷 `G`）。
- [x] **现存地形缺陷清理（§1.4）**：修复湖区初始坡道 `"natural_dirt_ramp" → "natural_ramp"` 样式失配、广场 `8×7` 对称保护框、自定义图案铺地单轨化与 `2.00×2.00 m` 无缝贴地、`isle_nook_stop.gd` `VALID_PERMIT_IDS` 拼写及清空 `m7_flora_farm_cafe.json` 废弃单买许可残留。
- [x] **验收**：新增 `godot/tools/isle_archipelago_reclamation_check.gd` 并通过全套既有地形/存档回归。

### 批次 B · 桥坡家具化（工作台直造直摆）、5 款 3D 桥型与住宅自由搬迁（[规格书 §2.1](island-building-spec.md#21-桥梁5-款与坡道4-款家具及-diy-配方规格) & [§3.3](island-building-spec.md#33-主角住宅自由搬迁与外观庭院门补完)）

- [x] **桥坡改为 DIY 工作台可造家具（§2.1.1）**：在 `items_core.json` + `recipes_diy.json` 落地 5 款桥（`furn_bridge_log/suspension/wooden_plank/stone/brick`）与 4 款坡道（`furn_incline_natural/log/stone/brick`），基础 3 款 `starter: true` 开局可做，进阶 6 款通过 `MILES_CATALOG` 新增 `bridge_incline_recipe_book`（`1,800` 印记）一次性解锁；DIY 工作台制作材料同步支持 `pockets + home.storage_items` 自动联扣；DIY 与户外工作台分类页签升级为 `营造`。
- [x] **户外工作台 3D 桥坡动态跨度摆放、挪动与收回（§2.1.2）**：单件桥梁在 `IsleOutdoorDecorUi` 自动探测 `span = 2..5` 格（通配内河与群岛 `SEA` 海峡，上限 `16` 座），坡道智能吸附崖边（上限 `16` 条）；原子双写 `placements`（`bridge_furniture` / `incline_furniture`, `blocking: false`）与 `tile_map.bridges` / `ramps`，完整保留 `IsleTileNav` 与窄桥错身礼让；支持自由拖拽移位、收回入袋/入仓、64 步 Undo/Redo 与桥上在途角色保护；修复 5 款桥各自的独立 3D 程序化结构（解除单模 `wood_bridge_3m.glb` 覆盖）。
- [x] **旧公共募捐工程退役与无损存档迁移（§2.1.3）**：修正初始桥 `span` 含岸格偏差；旧档加载时幂等为既有 `bridges` / `ramps` 补建对应家具 placement，自动清理未完工 `construction_site` 募捐桩并将已捐 `G` 全额退入 `wallet.abd_bells`；移除旧募捐建桥 UI，解除双人模式（`manager_only`）下 `IsleTownHall` 家园条例对 `villager_count >= 3` 的死锁。
- [x] **主角住宅自由搬迁与室外细节补完（§3.3）**：新增主角住宅/帐篷免费即时 3D 幽灵搬迁模式，补齐 `rear_t` 北翼碰撞校验、`garden_door` 室外侧院木门渲染及搭档小屋广场 `2×2` 模型收束（`3.76×3.60 m`）。
- [x] **验收**：新增 `godot/tools/isle_craftable_bridge_incline_check.gd`，同步更新 `isle_m4_community_check.gd` / `isle_m1_arrival_check.gd`。

### 批次 C · 户外工作台联仓、室外桌面叠放、智能连墙栅栏门、日常景观件与植物岩石精控（[规格书 §2.2](island-building-spec.md#22-户外摆设工作台升级室外桌面叠放与智能连墙栅栏)、[§3.1–3.2](island-building-spec.md#31-日常岛建景观构件10-款严守--285-面南舞台与可穿行规则) & [§4](island-building-spec.md#4-植被农畦与岩石园石头阵造景精控)）

- [x] **户外自由工作台补完与物品锁定（§2.2.1）**：正式接线 `IsleOutdoorDecorUi.open_workbench()`，打通 `pockets + home.storage_items` 5 页签合并货架，补齐 Redo、围栏/汀步按住连铺以及户外已摆家具/栅栏/花株一键 **`[锁定/解锁]`**（`meta.locked`）。
- [x] **室外桌面承物系统（§2.2.2）**：将室内 `surface_planes` 承物机制扩展至全部户外桌台与木雕「台面」宿主（`1..4` 子槽位，`meta.host_pid` 关联，挪动/旋转/收回桌子时联动处理桌上全部 83 类 `surface` 小物与桌游盒）。
- [x] **四邻自动连墙栅栏（7 款）与感应通行栅栏门（2 款）（§2.2.3）**：渲染与碰撞按四邻 `N/E/S/W` 位掩码自动生成直线、L 转角、T 三通、十字与端柱；新增 `fence_hedge_bush`（四季变色绿篱）、`fence_bamboo_lattice`、`fence_harbor_white`、`fence_wrought_iron`、`fence_moss_stone` 及可自动旋开穿行/可插销锁闭的 `fence_gate_wood`、`fence_gate_iron`。
- [x] **10 款日常岛建微建筑与 UGC 门洞穿行/图案贴牌（§3.1–3.2）**：落地藤蔓木拱门、青石拱门（`<=1.5 m` 双柱复合碰撞可穿行）、面南庭院木敞亭、紫藤花廊、双层石喷泉（池沿可坐）、青苔古井、竹筒石钵、可换棚布图案且带 2 桌面槽的露天市集摊台、像素画板木路标与立式展示牌（进阶配方由 `MILES_CATALOG` 新增 `homestead_landscape_recipe_book` `2,000` 印记解锁）；为自由木雕（含 `16×8×16` 拱门画布与 `sign_canvas` 画板面）及 Agent `create_ugc_item` 开放 `"arch"` 复合穿行碰撞与 `"sign"` 图案贴牌，修复 `ugc_context_chemistry.gd` 真实雨天传入。
- [x] **植被、耕土农畦与石头园精控（§4）**：支持水果直种果树、4 阶树龄生长 + 一键**「定格树形 / 恢复生长」**（`meta.growth_locked`）；新增 4 款四季开花灌木苗（山茶/杜鹃/绣球/金桂）；允许农作物直接种在 `PathKind.DARK_DIRT` 深土菜畦上；锁定花株自动防失控克隆蔓延；移除 0 体力敲石默认误碎机制（改为有体力碎石或菜单显式确认「凿碎移位」），跨日补石增加确定性全图洗牌兜底。
- [x] **验收**：新增 `godot/tools/isle_outdoor_landscaping_craft_check.gd` + Metal `Forward+` 实机录屏核验 `-28.5°` 敞亭/拱门零遮挡。

### 批次 D · 双人个人庭院（Yard）、AI Agent 共建与家园规划雷达图（[规格书 §5](island-building-spec.md#5-双人个人庭院yardai-agent-共建与家园规划雷达图)）

- [x] **个人庭院划界与随屋整体搬迁（§5.1）**：派生主角住宅 `yard:hero` 与草地搭档小屋 `yard:partner` 合法同层庭院格（仅营造态与地图可选虚线显示）；迁屋默认勾选 `[✓ 连同庭院移走]`，自动平移庭院家具（含桌上物）、围栏与种植花木，地形冲突项无损退入 `home.renovation.temp_escrow_items`。
- [x] **Agent 庭院共建动词与草案协同（§5.2，`M4b` 三端同步）**：扩展网关/SDK/MCP `decorate` 支持 `"yard:hero"` / `"yard:partner"`（`place / move / stow / plant`，强校验庭院边界、`meta.locked` 禁动、南门通道可达与玩家营造抢占让路），在 `curate_space` 新增 `propose_yard_layout` 3D 幽灵草案预览采纳，向 `observe.isle.yards` 暴露庭院快照，并修复搭档离线 `water_garden` 真实浇水。
- [x] **家园地图升级为规划雷达（§5.3）**：`IsleMapModal` 雷达纹理补绘桥梁、坡道、庭院框与户外地标，支持**左键点击地图任意格直接平移自由镜头定位**，并新增 `16×16` Acre 区块参考线开关。
- [x] **验收与总账同步**：新增 `godot/tools/isle_personal_yard_co_build_check.gd`，重打 `MaiValley-Agent.zip`，全量跑通 `./valley/tools/build_all.sh` 后将已完成事实同步写入 [AGENTS.md](../AGENTS.md)、[maivalley-gameplay.md](maivalley-gameplay.md)、[acnh_phase_progress.md](acnh_phase_progress.md)、[README.md](README.md) 与 [resident_agent/README.md](../tools/resident_agent/README.md)。

---

## 多人联机「前往他人家园（实时串门）」验收清单（V1–V4 已收口通过）

2026-12-27 · 12 项已完成本地验收、源码审计收口与四轮独立审查闭环（补齐跨时区潜海个人日与异地防重键隔离、海港赠礼公开投影 `protected` 与房主权威拦截、室内外锁桌/占用整组双向保护与 `RoomDO` 完整旋转矩形反向承托及跨区全区活跃桌游同步、迎客期房主本地室内外装修/房间与庭院草案/外接 Agent `decorate` 全入口整组桌游与远端占座拦截、斜向 `45°` 长方家具快照导出 `bw`/`bh` 精确转正校验、切区自动推送 `table_list`、快照更新按有效哈希增量清理规则、`hb:` 户外座位前缀拦截、`完全` 档户外协同布置只读预览与室内访客 90° 旋转步进及 `req_id` 异步冻结与代次防误清、室内菜单隐藏使用中「收回」、幽灵材质释放前安全解绑、房主跨 `05:00` 临时潜海刷新与连接中未换图本岛时钟保护、海獭异地交易与返航海域状态归零、搭档小屋回滚不漏写 `购物` 事实、潜海满包提示及 `MaiValley-Agent.zip` 重打；线上 Worker `/blobs/missing` 已就绪）。详见[验证记录](acnh_phase_progress.md#实时串门-v1v4)。

> 完整设计边界与协议规格见 **[多人联机「前往他人家园（实时串门）」实现规格书](homestead-visiting-spec.md)**（首版聚焦主人在家开门迎客的实时串门，零 R2 云存储依赖；共用永久 `harbor_pass`，最多接待 `8` 位客人，客人独行、主人主角 + 搭档在岛可见，单客 `默认 / 协助 / 完全` 三档权限，搭档小屋孤品买走即空架 + 前厅收购，广场公告栏 `furn_bulletin_board` 留言）。

### 批次 V1 · 联机会话通用化与动态多区域房间底座（[规格书 §1](homestead-visiting-spec.md#1-房间模型动态多区域multi-zone与客户端会话解耦)）

- [x] **`harbor-worker` 迎客房与多 `zone` 扩展（§1.1–1.2）**：在 `protocol.ts` / `lobby_do.ts` / `room_do.ts` 新增 `home-<CODE>` 迎客房路由（`cap = 9` 玩家主角、绑定 `host_fp`、`50s` 房主保位重连、关岛与请离），维护单客权限表 `guest_tiers`，并将硬编码 `"outdoors" | "cafe"` 泛化为家园动态多区域（`outdoors`、`home:*`、`cabin:*`、`cafe_shop`）坐标校验与空间听觉隔离。
- [x] **客户端 `is_on_harbor()` 解耦（§1.3）**：将 `IsleKernel`、`IsleHarborNetClient`、`IsleHarborPeers`、`IsleHarborSharedItems` 抽象为通用联机会话（`HARBOR` / `HOST_HOME` / `VISIT_HOME`），把海港专属禁摆区与跨年合影台逻辑下沉为海港场景策略。
- [x] **验收**：扩充 `valley/harbor-worker` 单测，新增 `godot/tools/isle_home_visit_session_check.gd` 并确保既有海港与桌游回归全绿。

### 批次 V2 · 白名单公开家园快照分块同步、航站迎客与主人搭档同步（[规格书 §2](homestead-visiting-spec.md#2-白名单公开家园快照分块传输与主人搭档同步)）

- [x] **白名单公开视图提取与 `<= 24 KB` 分块传输（§2.1–2.2）**：构建严格白名单的家园公开快照提取器（物理剥离 RSA 私钥、`villagers.documents` 主观档案、仓库/冰箱/背包/钱包、私人信件与网关令牌），将 `112×96` 地形 RLE 压缩及户外/室内/商店陈列拆分为 `<= 24 KB` 内容寻址块走现有 `/blob/:hash`。
- [x] **水上航站开门/串门与主人搭档同步（§2.3）**：在 `IsleAirportModal` 复用 `harbor_pass` 接入「开门迎客（生成暗号）/ 前往他人家园（输入暗号）」（仅玩家手动 UI 触发）；打通访客 `is_ephemeral_scene` 原地换图、对齐主人岛地区/半球/天时，并由房主端实时同步常驻搭档 `starter_uchi` 的区域、移动、落座与气泡。
- [x] **验收**：新增 `godot/tools/isle_home_visit_snapshot_privacy_check.gd`（强断言私钥/档案/仓库/私信零外泄）。

### 批次 V3 · 单客三档权限（`默认 / 协助 / 完全`）与房主权威世界变更（[规格书 §3](homestead-visiting-spec.md#3-单客三档权限与主人端权威世界变更)）

- [x] **护照名片单客三档授权与熟人记忆（§3.1）**：在 `IslePassportModal`（房主视角）落地 `[默认] [协助] [完全]` 三档切换与 `[请离]`，按 `fp_id` 持久化熟人档位于既有 `nook_miles` 联机子结构（零新增存档模块与弹窗）。
- [x] **跨岛生态互补与房主权威世界变更（§3.2）**：开放访客钓鱼/捕虫/海岛潜海（计入访客本人捕获图鉴）；实装经房主客户端 `session.commit_op` 权威结算并广播增量的帮忙浇水、`协助` 档进入私人房间与果蔬木石采收（禁伐树碎石）、`完全` 档未锁定软装与花草共摆（死守 `meta.locked` 保护与迎客期主人大施工暂停）。
- [x] **验收**：新增 `godot/tools/isle_home_visit_permissions_check.gd`。

### 批次 V4 · 搭档小屋孤品交易、家园桌游、广场公告栏留言与全链路验收（[规格书 §4](homestead-visiting-spec.md#4-搭档小屋孤品交易家园桌游广场公告栏留言与-agent-协同)）

- [x] **搭档小屋跨岛消费与前厅收购（§4.1）**：打通访客试衣间买衣入自家 `IsleCloset`、一楼家具/杂货实体孤品两阶段托管扣架（**买走即空架**，防断网吞钱与并发双买），以及前厅 `sell_pocket` 出售换 `G`（同享主人岛「商业繁荣条例」加成，严格拦截 `0 G` 外来赠礼防刷钱）。
- [x] **家园室内外桌游、广场公告栏留言与双向手帐（§4.2–4.4）**：放开 `RoomDO` 桌游引擎的家园室内外 `zone`；复用广场木制公告栏 `furn_bulletin_board` 与 `IsleMailboxModal` 新增访客隔离的 `家园留言` 页签（隐藏主人私密 `收件箱`，存入 `mailbox.bulletin_notes` 并暴露给 `observe`）；补齐送客/返航主客双向 `IsleDailyLife` 客观事实手帐。
- [x] **全链路验收与总账同步**：新增 `godot/tools/isle_home_visit_commerce_bulletin_check.gd` 与 `python3 valley/tools/verify_home_visit_multiplayer_e2e.py`（多 Godot × 本地 Wrangler 全链路 + Metal `Forward+` 实机视频 QA），跑通 `./valley/tools/build_all.sh` 后将已完成事实同步写入 `AGENTS.md`、`maivalley-gameplay.md`、`acnh_phase_progress.md` 与 `README.md`。

---

其他未拍板远期议题（如主人离线时的异步快照参观）仍见 [待讨论的玩法](maivalley-open-questions.md)。
