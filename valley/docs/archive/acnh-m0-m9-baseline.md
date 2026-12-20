# MaiValley × ACNH M0–M9 里程碑基线归档

> 合并自原 `acnh_phases/M0.md`–`M9.md`（保留历史实施明细与后续变更标注；总体架构见 [acnh_master_design.md](acnh_master_design.md)，现行实现见 [acnh_phase_progress.md](../acnh_phase_progress.md)）。

目录：[M0](#m0) · [M1](#m1) · [M2](#m2) · [M3](#m3) · [M4](#m4) · [M5](#m5) · [M6](#m6) · [M7](#m7) · [M8](#m8) · [M9](#m9)


---

## M0

**M0 阶段实施文档 · 绞杀者底座（Strangler Foundation）**

> **前置依赖**：旧自创玩法已归档至 `archive/custom-gameplay-stage8` (`306f9b1`)
> **主线演进对齐说明（必读）**：本阶段早期用于验证底层移动的 `WASD` 直控角色与锁定跟随镜头，已在 M3+ 主线升级为**类 RimWorld 自由漫游镜头**（`WASD`/方向键/中键平移镜头、`Q`/`E`/`,`/`.` 或右键 `±18°` 斜看，左键点击地面 A* 寻路移动，严禁将 `WASD` 绑回角色移动），海岸与高崖亦已在 M9 升级为 `4×4` 斜坡湿沙涌浪过渡与扇形自然崖边；`c65c4e6` 移除旧 `M3` 门禁后，`lint_valley_contracts.py` 现为 6 项门禁。
> **目标**：在不破坏现有旧场景运行的前提下，搭好全套 ACNH 底层骨架（`--isle` 模式）：递归 lint 门禁、独立安全存档与原子事务、`112×96` (42-acre) 分块地形与解析寻路、纹素锁步玩家角色与自由镜头底座，让玩家能在完整 `112×96` 海岛上零抖动自由漫游、上下崖、跨区流式加载并进出房屋。

---

### 交付清单

- [x] **M0.1 机械契约门禁升级 (`valley/tools/lint_valley_contracts.py`)**
  - M1 (`pure_black_floor`)、M2 (`pixel_viewport_and_font_contract`)、M5 (`gdscript_compile_and_uid_gate`) 升级为 `rglob("*.gd")` 递归扫描 `valley/godot/scripts/` 与 `valley/godot/tools/`，确保 `scripts/isle/**` 全量受检；
  - M6 (`consumer_ui_anti_slop_and_keycaps`) 自动递归扫描 `scripts/isle/ui/**/*.gd`，杜绝遗漏新 UI；
  - 验证 `GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot` 保持 **7/7 PASS**。

- [x] **M0.2 核心内核与安全存档 (`valley/godot/scripts/isle/core/`)**
  - `isle_rng.gd` (+ `.uid`): 分域确定性流 `stream(domain, day_key, extra)`，支持加权抽取与稳定排序，零 `randi()`；
  - `isle_event_bus.gd` (+ `.uid`): 类型化域间事件总线（`day_rolled_over`, `pockets_changed`, `wallet_changed`, `tiles_changed`, `player_moved_acre`, `dialogue_requested`, `toast_requested`, `app_unlocked`, `facility_changed`, `critter_caught`, `rating_updated`）；
  - `isle_save.gd` (+ `.uid`): 独立目录 `user://isles/<slot>/isle.json`、独立信封 `schema = "mai_valley_isle", version = 1`、显式 `MIGRATIONS` 链、原子 `.tmp` → 校验 → `.bak` → rename → readback、**损坏主档恢复默认只读（绝不覆写损坏主档）**、`commit_unknown` 写锁保护、与 `user://worlds/` 双向拒绝互读；
  - `isle_session.gd` (+ `.uid`): 唯一写入口 `commit_op(actor_id, op_name, fn, request_id)`，支持快照回滚、嵌套事务 **`rollback_only` 防外层吞错**、持久化单调 `next_seq` 分配器、请求去重与参数冲突拒绝 (`request_id_conflict`)。

- [x] **M0.3 112×96 (42-acre) 岛屿地图、分块地形与解析寻路 (`valley/godot/scripts/isle/world/`)**
  - `isle_tile_map.gd` (+ `.uid`): 112×96 tile（2.0m/格，7×6 = 42 acres，每 acre 16×16），存储 `ground`（sea/beach/rock_shore/grass/river/pond/waterfall/plaza）、`height`（0..3 崖层，每层 1.32m）、`path`（none/dirt/dark_dirt/sand/stone/brick/wood/terracotta/custom）、`chamfer`（4角倒角掩码）、`ramps`（坡道）、`bridges`（桥梁）、`placements`（稀疏多格物体/建筑/树/花/洞占位表），支持 base64 `PackedByteArray` 高效序列化；
  - `isle_terrain_chunks.gd` (+ `.uid`): 复用 `ValleyCatalog` 调色板与 `meadow_grass`/`acnh_water` 着色器，按 `16×16` acre 分块构建草地/沙滩/岩岸/3层悬崖/45°倒角/河海湖水面/跌水瀑布/坡道网格与静态碰撞体，提供 `rebuild_acre(ax, az)`（硬目标单 acre `< 50 ms`）与 `set_active_window(center_acre, radius=1)`（3×3 acre 活跃池）；
  - `isle_tile_nav.gd` (+ `.uid`): 直接从 `IsleTileMap` 解析生成 A* 邻接（零物理射线全岛重烘！），支持同层步行、坡道/桥梁连通、工具门控边（`vault` 跨河、`ladder` 上下崖）、`patch_acre(ax, az)` 增量刷新（`< 20 ms`）以及严格入口可达性校验（不误吸附到墙外）；
  - `isle_island_gen.gd` (+ `.uid`): 确定性种子生成 4 套不同风格 112×96 ACNH 完整海岛（南+东双河口 / 双南河口 / 南+西双河口 / 弯月高崖），包含四周海域、沙滩、北侧岩岸与秘密海滩、南侧机场码头、中央服务处广场、1 个高崖池塘、2 层与 3 层瀑布高地、初始果树与初始建筑留空区。

- [x] **M0.4 玩家直控主角色与像素锁跟随镜头 (`valley/godot/scripts/isle/player/`)**
  - `valley_resident_actor.gd` 最小增量改动：新增 `State.DRIVEN` 与 `apply_driven_motion(new_anchor, facing_xz, moved_m)`，复用既有 5 档朝向、步幅曲线与脚步声，零改动旧状态；
  - `isle_camera_rig.gd` (+ `.uid`): 像素量化（`1/16m` texel grid）平滑跟随主角 + 移动方向轻前瞻（≤1.2m）+ 抬头看天偏移 + ±yaw peek，零 ±1px 相对抖动；
  - `isle_motor.gd` (+ `.uid`): WASD/方向键 8 向移动（走 4.4 m/s，Shift/B 跑 ×1.75）走 `ValleyPhysicsContract.sweep_actor_step_move`，附带悬崖边界防跌落与河岸阻挡；
  - `isle_player_controller.gd` (+ `.uid`): 统一仲裁 WASD 直驱与鼠标左键点地寻路（使用 Layer `4|64` 物理射线，彻底修复旧 `y=0` 悬崖偏移 bug）+ 进出门户；
  - `isle_kernel.gd` (+ `.uid`): ≤600 行组合根，挂接 `--isle` 启动路径到 `main_valley_v3.gd`（同时保留旧模式无损运行直至 M1 末尾统一切换）。

- [x] **M0.5 门禁验证与实机 Metal 验收**
  - 编写 `valley/godot/tools/isle_m0_foundation_check.gd` (+ `.uid`)：**32/32 PASS**（0 报错）；
  - 实机 macOS Metal Forward+ 抓取 `1320×828` 与 `540×360` 4 张原图，完成 45° 倒角河岸右手系绕向与 `acnh_water.gdshader` 倒角距离场升级，全部 `pure_black_px == 0`；
  - `GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot`：**7/7 PASS**。


---

## M1

**M1 阶段实施文档 · 登岛头几天、栈式口袋、双屏掌机、千禧圆润 UI 与正式切换**

> 本页保留阶段基线。**后续变更标注（至 `d9ea560`）**：双屏掌机 `APPS` 已增至 15 项（第 1 页 8 / 第 2 页 7，其中 `guide` 当前未解锁）；登记名长度限制为主角 ≤10 字、搭档与家园 ≤12 字；`c65c4e6` 后 `lint_valley_contracts.py` 为 6 项门禁。码头交付、帐篷选址和原址建房检查见[双人居住地的第一天](../acnh_phase_progress.md#双人居住地的第一天)。海岛与湖区选择、两人自定义见[双人居住地的日常](../acnh_phase_progress.md#双人居住地的日常)。

> **前置依赖**：M0 绞杀者底座已验收提交（`2cf784a`）
> **状态**：✅ 已验收通过（**GPT-6.3 Astra 终验 PASS** · `lint 7/7` · `M0 32/32` · `M1 100/100` · `16/16` 实机 Metal 原图 `pure_black_px == 0`）
> **目标**：打造开箱即玩的完整 ACNH 登岛头几天体验与正式默认入口，严格遵循 **100% 动森完整玩法与 UI 交互 + 100% MaiValley 原创角色与 HD-2D 像素美学 + 圆润化 MaiBot 千禧硬件 UI + 双色点缀像素图标 + 真实 3D 物品模型缩略图 + 对称双屏翻盖掌机**。

---

### 交付清单

- [x] **M1.1 原创数据与中文本地化 (`valley/godot/assets/isle_data/`)**
  - `localization_zh.json`：原创海岛居民与职能 NPC 名录（麦叔、栗子、松果、小葵、墨羽、星澜、云翼、风舵、青禾、菜芽、弦、织云、绣岚、2 名初始同伴朝霞/阿奔）与全套登岛剧情文案（零任天堂角色名）；
  - `items_core.json`：水果（6 种，本土 100 / 外来 500 `G`）、素材（树枝/杂草/木材/矿石/贝壳）、`G 钱袋`、露营道具、基础家具与全系零耐久工具权威定义表；
  - `nook_miles.json`：16 组 5 档集章里程碑（含护照称号词条解锁）+ 12 种每日里程+ 任务模板。

- [x] **M1.2 时间、日结、钱包、体力、栈式口袋与世界采集 (`valley/godot/scripts/isle/`)**
  - `core/isle_content_db.gd` (+ `.uid`)：权威只读内容目录加载器；
  - `world/isle_clock.gd` (+ `.uid`)：05:00 换日边界、高水位、回拨事件 ID（回拨防刷倍率）、南北半球季节与昼夜光照段；
  - `world/isle_day_rollover.gd` (+ `.uid`)：与时钟水位在单次 `IsleSession.commit_op` 内原子提交的跨日结算（30 日逐日 + 超 30 日封顶补跑：杂草封顶 150、3 日果树再生、每日 2 家具树/5 蜂巢树/10 硬币树、海岸贝壳与树枝补给、Miles+ 翻倍重置）；
  - `player/isle_wallet.gd` (+ `.uid`)：随身货币 `G`（上限 99,999）、储蓄账户（ABD）存款、总里数；
  - `player/isle_stamina.gd` (+ `.uid`)：0..10 水果体力系统；
  - `player/isle_pockets.gd` (+ `.uid`)：20→30→40 可堆叠口袋（原子替换预演 `can_replace_items`、合并堆叠、整理保手持变体、分出 1 个、`G 钱袋`拆分/存入、手持槽绑定）；
  - `activities/isle_trees.gd` (+ `.uid`)：摇树掉果/树枝/硬币（满包入 ABD 零吞钱）/家具（落点受阻保资格）/蜂巢、拾取地面物（防丢弃再捡刷里程）、拔草、拾贝、放置/丢下、吃水果加体力；
  - `meta/isle_nook_miles.gd` (+ `.uid`)：5 档印章里程碑追踪/领奖/护照称号持久化恢复与防重领 + 5 张每日里程+ 暖金卡（首轮 ×5/×2 翻倍，领取即刻补发新卡）；
  - `facilities/isle_onboarding.gd` (+ `.uid`)：完整动森露营登岛状态机（海运船票 4 选 1 岛型 + 半球 + 形象 → 机场栈道着陆 → 领帐篷自选落位搭建 → 拾 10 树枝 + 6 果子篝火派对 → 岛屿命名 → 帐篷入睡迎来第 2 天 + 获赠双屏掌机与移居账单）。

- [x] **M1.3 程序化 3D 地标、物品模型工坊与实机 3D 缩略图烘焙 (`valley/godot/scripts/isle/world/`)**
  - `isle_item_model_forge.gd` (+ `.uid`)：为全量道具雕刻辨识度模型（6 种水果、6 种贝壳、`G 钱袋`、露营装备、家具等；M8 起全部生物与手持工具统一升级为 `IsleCritterSpriteForge` 2D 面向摄像机像素纸片）；
  - `isle_item_thumb_baker.gd` (+ `.uid`)：启动时用离屏 3D `SubViewport` 与 2D 锻造器为全量物品烘焙 `48×48` / `32×32` `TEXTURE_FILTER_NEAREST` + `1px #422A2D` 暖墨轮廓真实缩略图；
  - `isle_world_props.gd` (+ `.uid`)：程序化生成机场木栈道与水上飞机、服务处帆布帐篷与广场篝火/DIY 树桩、玩家与 2 名初始居民露营帐篷、带果实簇的果树摇晃表现、地面可拾取物模型以及麦叔/栗子/松果/朝霞/阿奔 5 名 3D 角色。

- [x] **M1.4 圆润化 MaiBot 千禧（Millennium）硬件 UI & 对称双屏掌机 (`valley/godot/scripts/isle/ui/`)**
  - `isle_millennium_theme.gd` (+ `.uid`) & `isle_millennium_button.gd` (+ `.uid`)：圆润 4px 阶梯像素米白塑料外壳、2px 切角点阵 LCD / 深色示波器、立体机械键帽、4 色复古徽标、绿色 LED 与精选双色点缀像素图标（`get_duotone_icon`）；
  - `isle_hud.gd` (+ `.uid`)：>95% 无遮挡动森四角 HUD（左上掌机键 + 仅 >0 时弹出的水果体力、左下时钟日期、右下实时像素小地图 + 口袋/工具双微键 + 贴近实物上下文提示胶囊，540×360 隐藏小地图并支持 5s 静默淡隐）；
  - `isle_dialogue_box.gd` (+ `.uid`)：底部圆润千禧对话盒 + 角色配色悬浮名牌 + 逐字打出 + 跳动珊瑚续读三角 + 右侧悬浮分支选项框；
  - `isle_pocket_modal.gd` (+ `.uid`)：10×2/3/4 堆叠网格，每格渲染真实物品缩略图，模型区与右下数量角标严格分区实现 `540×360` 40 格零遮挡、`G 钱袋`拆分与快捷操作弹出菜单；
  - `isle_nook_phone.gd` (+ `.uid`)：对称式翻盖双屏掌机（上下屏等宽精准对齐、上屏实时预览小岛雷达/实时穿搭头像/`G` 与里程余额、下屏 14 应用原生圆角着色 `draw_tinted_keycap` 触控格与 3 枚硬件快捷键、**280ms 翻盖展开 + LCD 背光唤醒动画**，适配 `1320×828`、`800×500`、`540×360` 零溢出）；
  - `isle_nook_miles_modal.gd` (+ `.uid`)：5 张并排每日里程+ 暖金卡 + 5 档集章卡；
  - `isle_map_modal.gd` (+ `.uid`)：实时全岛像素地图 + 地标/居民图例 + 小地图显示模式切换；
  - `isle_passport_modal.gd` (+ `.uid`)：岛民护照 + 称号词条自定义（10 字长岛名零溢出）；
  - `isle_onboarding_ui.gd` (+ `.uid`)：暖奶油双栏登岛船票（唯一初始形象「麦麦」+「角色自定义」入口 + 实时 3D 海港栈桥与水上飞机透景框景 + 南北半球实时 3D 季节预览 + 4 岛型实时小地图选择）+ 篝火命名弹窗。

- [x] **M1.5 存档安全加固、默认入口切换与终验签字**
  - `main_valley_v3.gd` 默认正常启动直入新 ACNH Isle 主模式（旧场景仅通过 `--legacy-world` / `--dev-scene` 访问）；
  - `IsleSave` / `IsleSession` / `IsleKernel` 全链路安全加固：拒绝非法/负数/小数 `generation`、运行期主档丢失/损坏/代际偏离拒写、`.bak` 逐字节校验、`.tmp` 与写后读回代际+校验和校验、跨模块阶段与帐篷入口越界校验、拍照 PNG 落盘成功后才记数；
  - `isle_m1_arrival_check.gd` **100/100 PASS**，`isle_m0_foundation_check.gd` **32/32 PASS**，`lint_valley_contracts.py --with-godot` **7/7 PASS**；
  - 实机 Metal Forward+ 16 张原图（`12,994,560` 像素，`pure_black_px == 0`）+ 代码安全经 **GPT-6.3 Astra 终验正式签字 PASS**。


---

## M2

**M2 阶段实施文档 · 工具环、DIY、6 岩石、化石、完整钓鱼、程序化昆虫与博物馆帐篷**

> 双人存档的取木、采矿、寻找鱼影、抛竿、收竿与渔获去留见[主角的自主生活](../acnh_phase_progress.md#主角的自主生活)。
> **前置依赖**：M1 登岛头几天、圆润千禧 UI、对称双屏掌机与默认入口切换已获 Astra PASS 并提交（`40c4cf5`）
> **状态**：✅ 已验收通过（`lint 7/7` · `M0 32/32` · `M1 100/100` · `M2 79/79` · 实机 Metal 原图 `pure_black_px == 0`）
> **主线演进对齐说明（必读）**：① 工具体系永久锁定为**零耐久**（`durability_max = 0`，工具永不磨损损坏，UI 零耐久条）；② 博物馆按范围决策暂缓关闭（`MUSEUM_ENABLED = false`）；③ 鱼类与衣物图标保持 2D 像素管线，角色/工具/虫/海产已转为 3D；④ 货币单位统一为 **`G`**；⑤ 截至 `d9ea560`，`items_core.json` 为 172 项（19 工具）、`recipes_diy.json` 为 53 条（不含烹饪与弹弓）、`critters_fish.json` 为 36 种，气球与弹弓已于 `1dfbb29` / `c65c4e6` 下线（`VOXEL_TOOL_IDS` 尚余 2 条旧弹弓模型定义待清），`lint` 门禁现为 6 项。
> **目标**：把海岛日常采集劳动循环 100% 落地为真实可玩闭环——8 格零耐久工具轮盘、DIY 工作台与漂流瓶/气球礼物（气球与弹弓已于 `1dfbb29` 下线）、每日 6 岩石（8 连击定时 + `16,100 G` 金币石 + 水果碎石再生）、发光埋钱坑与摇钱树、每日 4 星星裂纹化石、完整多栖息地 DDA 钓鱼与潜行捕虫、3 页签活态生物图鉴 App、DIY 配方 App、撑杆跳河与梯子爬崖（现行：撑杆可跨 1–4 格水面，L1↔L2、L2↔L3 的 1 阶崖可免工具直接跳上跳下，1 阶落差已无需梯子）。

---

### 交付清单

- [x] **M2.1 权威内容数据表与全物品 3D 模型 (`valley/godot/assets/isle_data/` & `scripts/isle/world/`)**
  - `recipes_diy.json`：36 套 ACNH 全工具（简陋/普通/金色）、实用道具（鱼饵/药/篝火/工作台）、家具与栅栏 DIY 配方；
  - `critters_fish.json`：32 种分季节/分时段/分栖息地（溪流/悬崖河/河口/池塘/大海/栈桥）/分鱼影（1–7）鱼类及雨天腔棘鱼，自动按南半球 `+6` 月偏移；
  - `critters_bugs.json`：30 种分季节/分时段/分栖息地（花丛/飞行/树干/树桩/岩石/水面/地面）昆虫与程序化 3D 振翅原型；
  - `fossils.json`：24 件独立与多段拼接化石及馆长墨羽专属科普词条；
  - 扩充 `items_core.json`、`IsleContentDB`、`IsleItemModelForge` 与 `IsleBugGenerator`：全部 157 件物品自动在 Metal 上烘焙真实 3D 模型缩略图（含流线型鱼类、8 类 3D 振翅昆虫、胡桃木底座化石与全阶工具）；
  - 升级 `IsleSave` 至 `CURRENT_VERSION = 2`，内置 `v1 → v2` 迁移链无缝兼容旧 M1 存档同时保持 v2 缺模块严格拒载门禁。

- [x] **M2.2 工具轮盘、零耐久契约、DIY 工作台与漂流瓶/气球（气球与弹弓已于 `1dfbb29` 下线） (`valley/godot/scripts/isle/`)**
  - `player/isle_tool_ring.gd` (+ `.uid`)：8 格快捷工具绑定、自动填充最佳工具、全系工具永久耐用（`durability_max = 0`，零耐久损耗）；
  - `activities/isle_diy.gd` (+ `.uid`)：已学习配方册、工作台原子满包替换合成（`can_replace_items`）、学习漂流瓶配方卡、支持 `×1..×5` 批量合成；
  - `activities/isle_sky_gifts.gd` (+ `.uid`)：每日海滩 1 枚漂流瓶（优先未学 DIY 配方卡）+ 每 5 分钟整点横渡岛屿的彩色漂浮气球（3D 球体+礼物盒+地面瞄准阴影，手持弹弓击落，防落水判定，满包可拆礼物盒；**注**：气球与弹弓已于 `1dfbb29` 下线，配方 `diy_slingshot`/`diy_golden_slingshot` 移除、工具轮盘禁绑弹弓、商店弹弓位换为 `tool_shovel`、气球逻辑删除）。

- [x] **M2.3 每日 6 岩石、发光钱坑、摇钱树与 4 星星化石 (`valley/godot/scripts/isle/activities/`)**
  - `isle_rocks_and_dig.gd` (+ `.uid`)：
    - 6 块天然岩石：持铲/斧敲击 10 秒窗口最多 8 连击（现行：采矿仅限铲子，斧头只用于取木/砍树）；每日随机 1 块金币石 8 连击精确序列 `100 → 200 → 300 → 500 → 1000 → 2000 → 4000 → 8000 = 16,100 G`；食用水果碎石消耗 1 体力并在次日异地再生 1 块；
    - 每日 1 处发光地面：挖出 `1,000 G 钱袋`留下发光坑，埋入 `G 钱袋`（`<=10,000` 100% 结 3×；`>10,000` 30% 结 3× / 70% 结 3×10,000）3 天后长成摇钱树；
    - 每日 4 处星星裂纹化石 + 海岸喷水蛤蜊点 + 挖坑/填坑/铲树桩/体力连根挖树 + 石斧保树 3 击取木 vs 铁/金斧第 3 击伐树留树桩；
    - 撑杆跳河与梯子爬崖交互，解锁岛屿河对岸与二/三层高崖全图探索（现行：撑杆可直接跨 1–4 格水面过河，L1↔L2、L2↔L3 的 1 阶崖可免工具直接跳上跳下，1 阶落差已无需梯子）。

- [x] **M2.4 完整钓鱼、程序化 3D 昆虫与博物馆帐篷 (`valley/godot/scripts/isle/`)**
  - `activities/isle_fishing.gd` (+ `.uid`)：6 栖息地判定、鱼影刷新、撒鱼饲料即时刷鱼影、抛竿→1–3 次试探轻啄→重咬感叹号（1.15s 宽容窗口）→收杆（早拉/逃逸零扣耐久）、体型 cm 与 4 色花纹变异；
  - `activities/isle_bugs.gd` (+ `.uid`) & `world/isle_bug_generator.gd` (+ `.uid`)：8 类程序化 3D 振翅昆虫实时游荡与挥网捕获（空挥零扣耐久）；
  - `meta/isle_critterpedia.gd` (+ `.uid`)：三栖捕获记录、历史最大尺寸、首捕日期、4 色花纹与博物馆馆藏印章；
  - `facilities/isle_museum.gd` (+ `.uid`)：向麦叔交出 5 种生物后落成 3D 博物馆帐篷并迎来馆长 **墨羽**，支持一键批量鉴定化石（带专属科普词条）与勾选批量捐赠，满 15 件解锁宏伟主馆升级前置条件。

- [x] **M2.5 全套圆润千禧风 M2 UI (`valley/godot/scripts/isle/ui/`)**
  - `isle_tool_ring_ui.gd` (+ `.uid`)：8 格环形千禧工具轮盘（2D 像素工具缩略图 + 中央 LCD 预览，零耐久条）；
  - `isle_diy_modal.gd` (+ `.uid`)：双栏千禧 DIY 手作台（分类页签 + 仅可制开关 + 真实 3D 缩略图 + 原料对比 + `×1..×5` 批量 + 唯一珊瑚制作键与敲打进度条）；
  - `isle_critterpedia_modal.gd` (+ `.uid`)：三栖生物图鉴 App（鱼/虫/海产 3 页签 + 12 月份矩阵 + 24 小时活跃带与珊瑚红当前钟点针 + 金色博物馆印章 + 4 色花纹点）；
  - `isle_museum_modal.gd` (+ `.uid`)：馆长墨羽柜台（15 件主馆筹建进度条 + 批量鉴定 + 批量捐赠 3D 卡片网格）。

- [x] **M2.6 门禁验收与实机 Metal 抓拍**
  - `isle_m2_activities_check.gd` **79/79 PASS**，`isle_m1_arrival_check.gd` **100/100 PASS**，`isle_m0_foundation_check.gd` **32/32 PASS**，`lint_valley_contracts.py --with-godot` **7/7 PASS**；
  - 实机 Apple M4 Metal Forward+ 抓取 8 张双分辨率 M2 原图（`6,048,000` 像素，`pure_black_px == 0`，157 件 3D 模型缩略图烘焙完毕）并逐张目视修正鱼类模型与小窗间距后通过。


---

## M3

**M3 阶段实施与整改蓝图 — 经济核心、真 3D 室内软装与全量工艺回归**

> 双人存档的回家收纳、使用座椅与床铺见[主角的自主生活](../acnh_phase_progress.md#主角的自主生活)。
> 本页保留阶段基线。**后续变更标注（至 `d9ea560`）**：`isle_shop_modal.gd` 已于 `c65c4e6` 删除；玩家室内尺寸已更新为帐篷 `10.4×8.0m` / S1 `13.0×9.6m` / S2 `16.0×11.6m` / S3–S5 侧室 `12.6×9.4m` / S6–S7 二楼与地下室 `16.0×10.8m`（仓库 `80→5,000`，冰箱 `40`）；顶灯切换已于 `c65c4e6` 改为 commit-first。搭档小屋的房门连接、家具占地预览、展台购买、库存编号、仓库预留、展位轮换与共用船位见[双人居住地的日常](../acnh_phase_progress.md#双人居住地的日常)。

- **目标**：完整落地 M3 经济、6 房间住宅扩建、杂货铺/终端机、邮箱与家具改色闭环，**并 100% 接回 MaiValley 既有 30+ 轮打磨的精品 3D 资产与交互工艺**（零降级、零纯黑像素；注：大头菜与博物馆按范围决策由 `TURNIPS_ENABLED = false` / `MUSEUM_ENABLED = false` 暂缓隔离，手持工具于 M8 统一升级为 2D 面向摄像机像素管线，室内于 M8/M9 全面扩容并接回三面墙可交互 `ValleyCurtains` 窗帘与室外 `IsleOutdoorDecorUi`）。
- **三方顾问联合定调**：
  - **GPT-6.3 Astra（后端安全与 18 图像素审计）**：10 项 P1 + 13 项 P2 + 4 处像素布局缺陷 + 13 项测试覆盖缺口，全部闭环清零。
  - **Claude Opus 5.5（户外 ↔ 3D 室内统一架构接缝）**：三分节点树 `IsleOutdoorRoot / IsleInteriorRoot / IslePlayerAvatar`、`IsleRoomLayout + IsleInteriorSpecs + IsleInteriorWalk + IsleInteriorStage`、`IsleHome` 向后兼容 `_v=2` 坐标与 `meta` 保真、UTC 高水位时钟防夏令时误腐。
  - **Gemini 4 Carbon（复用 vs 另行打磨总纲 + 18 图美学严审）**：
    - `[直接复用]`：`RoomShellBuilder`（真 3D 露营帐篷 + 6 房间住宅 + 8 套主题 + 4 种拼花地板 + 动态窗光束）、`block_catalog.json` 全部 144 件调色板 `.glb`/UGC 资产、`OutdoorBuildingBuilder`（10 套带 0.56–0.68m 石基座参数化建筑）、`ValleyCharacterMaker.from_seed()`（彻底消灭主角撞脸）、`ValleyPropForge`（11×11 像素表情气泡 + 手持道具）、`ValleyWorldVisuals` 鱼线/浮漂/信箱红旗/落果弧线逻辑。
    - `[复用底座 + 融合打磨]`：`valley_owned_decor.gd` 实时 3D 装修交互（2.4m 局部沙地网格、2px 绿/红占地框+冲突抖动、0.88 虚影、悬浮三键胶囊、四时试光）换装为 `IsleMillenniumTheme` 圆润千禧键帽；全弹窗统一 `M.fit_text_px()` + `M.wrap_text_px()` + `M.draw_pagination_bar()`；`IsleDiyModal` 新增「改造配色」Tab；补齐 6 把 ACNH 手持 3D 工具；修复冬日小地图、大头菜坐标图、拍立得滤镜烘培与全部 18 图美学缺陷。

### 1. 后端安全与经济闭环整改（Astra 10×P1 + 13×P2）
1. **P1-01 资产守恒**：`IsleWallet` 新增 `credit_bells(amt, count_as_earned)`（超 99,999 自动顺延进 ABD，并严格校验上限，绝不静默丢钱）与 `spend_any(cost)`；商店出售、邮箱 `G` 附件、收购箱次日结算与月息全部接入。
2. **P1-02/03/04 大头菜防回拨全链路**：`IsleClock` 独立维护 UTC 高水位 `last_observed_unix_sec`（免疫夏令时 `-3600s`），每次经济操作与周期 tick 前强制校验；大头菜按批次在 `meta` 记录 `purchased_week_id` 与 `rollback_epoch`，地面放置/拾取保留完整 `meta`；腐烂扫描覆盖口袋 + 仓库 + 地面掉落 + 室内放置；周日买菜前先结算旧库存；周编号统一基于 05:00 游戏日。
3. **P1-05 网购防回拨重放**：`IsleNookStop` 5 单上限绑定世界高水位 `orders_high_water_day_key`，UI 与交易层同口径校验。
4. **P1-06 旧档同日迁移初始化**：`IsleKernel` 在 `open_or_create` 后执行幂等 `ensure_m3_bootstrap()`，无论当日是否触发跨日，确保商店限购/热卖、网购特卖、大头菜周价完整就绪且不重复发放每日奖励。
5. **P1-07 正式玩法入口全打通**：
   - 杂货铺 T1 建店材料捐赠（30 软木/普通木/硬木/铁矿，仅从口袋提交，与栗子/松果对话进入真实捐赠流；选址失败原子回滚不吞材料，标 `interior_site: "shop"`，重建导航与世界道具）；
   - 真 3D 自宅进入与实时 3D 家具摆放/移动/旋转/收回/换墙纸地板；
   - DIY 工作台第 6 标签页「改造配色」（校验合法配色，家具换色且标准工具刷新满耐久，室内摆收保留 `meta`）。
6. **P1-08/09/10 分页、选区一致与营业时间门禁**：邮箱、仓库、商店买/卖、网购、DIY 全部接入 `M.draw_pagination_bar` 与滚轮翻页；出售预览与提交共用同一选择集；22:00–08:00 闭店时交易层强校验营业时间，收购箱锁定 8 折寄售页签，与栗子/松果对话不绕过营业时间。
7. **P2 全清**：签到校验 `add_miles` 返回值；跨月模拟逐日取准确月份；大头菜 UI 跨午自动刷新；移居费同时支持 5,000 里数与 `49,800 G` 双入口；配方包在全配方已学会时拒扣费；邮箱 `read` 状态落盘并区分未读与未领；`from_dict`/`validate_state` 严格校验库存/价格/UID/住宅阶段一致性；相机滤镜真正烘培进保存的 PNG 像素。

### 2. 真 3D 室内与实时 3D 装修（替代平面 2D 网格）
- **新增模块**：
  - `scripts/isle/world/isle_room_layout.gd`：纯静态 0.5m 格位（`x2/z2`）、占地 `fp`、分层（`floor/rug/wall/surface`）、整数 AABB 碰撞与出门/连通门洪水填充可达性校验（预览与提交唯一真相）。
  - `scripts/isle/world/isle_interior_specs.gd`：`RoomShellBuilder` 规格映射（Stage 0 露营帐篷 + Stages 1–7 六房间 `main/back/left/right/upstairs/basement` + 8 主题/4 地板拼花 + 采光窗光束，预留 M4 村民屋与 M5 博物馆/裁缝店统一接口）。
  - `scripts/isle/world/isle_interior_walk.gd`：纯确定性室内可行走表面与半格 A*（杜绝首帧与 headless 物理竞态）。
  - `scripts/isle/world/isle_interior_stage.gd`：负责 `IsleOutdoorRoot` 隐藏与 `PROCESS_MODE_DISABLED` 碰撞彻底隔离、`IsleInteriorRoot` 搭建、`scene_loader.is_indoor_scene` 与天气/音效同步、`±12°/±14°` 室内斜视限幅、家具 diff 对齐、门口椰棕垫退回室外与多房间切换。
  - `scripts/isle/ui/isle_interior_decor_ui.gd`：融合 `valley_owned_decor.gd`（2.4m 局部沙地网格、2px 绿/红占地框+冲突轻抖、0.88 虚影、悬浮 `放这/旋转/收回` 三键胶囊与冲突轻签）与圆润千禧浮条（房间切换/壁纸地板切换/四时试光 `晨昼暮夜`/仓库+口袋合一分页 48×48 3D 货架）。

### 3. 144 件 `.glb` 资产接回、6 把手持 3D 工具与全岛视觉打磨
- 修复 `items_core.json` 全部 27 项真实 `block_id` 与 `variant`、`fp`、`place` 字段；反转 `IsleItemModelForge` 优先级先查 `block_catalog.json`；所有 `tool_*` 统一经 `ValleyPropForge.build_handheld_prop_node` 建模，确保手持 3D 与 48×48 图标 100% 同模同色。
- 在 `ValleyPropForge` 补齐 `bug_net`、`camp_axe`、`shovel`、`slingshot`（已于 `1dfbb29` 下线）、`vault_pole`、`ladder`（含简陋/石/铁/金变体）；装备栏切换即时调用 `player_actor.equip_handheld_prop`。
- 室外建筑全面改由 `OutdoorBuildingBuilder` 构建带 `0.56–0.68m` 石基座本体 + `1.0x` 门窗；帐篷改用 `prop_camp_tent` (`1.24x`)；果树恢复 `1.12x` 庇护尺度；门廊点光源改暖琥珀柔和衰减；写入 `bldg_rects`/`shelter_rects` 到 `meadow_grass.gdshader`；广场加 `stone_curb_4m` 缘石；禁路面刷杂草；NPC 改用 `ValleyCharacterMaker.from_seed()`；接入 3D 鱼线/浮漂水花、信箱红旗起落、摇树落果弧线、`show_pixel_bubble` 表情气泡与表面脚步声。

### 4. 验收门槛（严禁走捷径）
- `lint 7/7 PASS`、`M0 32/32`、`M1 100/100`、`M2 63/63`、`M3` 扩充全覆盖自动化测试（含 Astra 全部 13 个测试缺口 + Opus 3D 室内进出/行走/摆转收/换房/读档往返）100% PASS。
- 实机 Metal 双分辨率（`1320×828` + `540×360`，含晴冬 10:30 暖阳、3D 帐篷室内、3D 木屋室内+实时 3D 装修、手持工具+气泡、改造配色、分页商店/仓库/信箱、带坐标大头菜图、清透拍立得）全量 `pure_black_px == 0` 且亲自逐张目检通过。
- **GPT-6.3 Astra 六轮终验（`acnh-m3-astra-recheck-v6`）正式 PASS ✅**（`isle_m3_economy_check.gd 79/79`）后提交 M3（`4d087a3`），再进入 M4。

### 入座和休息

沙发、长凳、椅子和床共用 `IsleSeating`。在家具局部坐标中选取离点击处或角色最近的座位，再按摆放角度换算世界位置。沙发、扶手椅和木椅以坐垫或座板的顶面为准。[入座回归](../../godot/tools/isle_seating_check.gd)直接测量座位处的模型表面，并检查八个摆放方向。坐在宽床上时取床沿，躺下时以床垫中央为准。行军床两端都能当枕头，选择哪端，头就朝哪端。石凳和月牙椅使用程序模型的座面尺寸。

落座和起身沿用角色的轻跳动作。姿势切换时补偿脚底和坐姿锚点的高度差，跳跃期间可以移动镜头。起身时先以落地点计算路线，等角色落地再走。换场和读档直接恢复对应姿势。

自主读书从主厅书架取书，寻找可到达的座位，读完后送回原处。书是手持道具，取还过程不改变背包库存。休息保存房间、床的实例编号和座位序号。旧存档缺少这些信息时优先使用主厅现有的床。唤醒后清除床位。

运行 `godot/tools/isle_seating_check.gd` 检查四向定位和过渡帧，运行 `godot/tools/isle_home_routine_check.gd` 检查取还书、接管、跨房间找床及读档。


---

## M4

**M4 阶段实施蓝图 — AI-Native 活体世界、原创岛民社区、市政厅、3D 桥坡与素材离岛**

> **后续变更标注（至 `d9ea560`）**：`ISLE_VERBS` 已扩充至 35 项（加基类 `ALLOWED_VERBS` 24 项共 59 项），`LEASE_TTL_MS` 默认升至 `60000`（上限 `180000`），新增 `WebSocketPeer` 中继桥接与 `MAIVALLEY_RESIDENT=both` 单进程双角色 MCP（`serverInfo.version = "1.4.0"`），`c65c4e6` 后 `lint_valley_contracts.py` 为 6 项门禁。详见[角色接入说明](../../tools/resident_agent/README.md)。

### 角色接入和交接

在双人存档里，`self.observe` 的 `isle.scene` 提供当前时间、天气、地点、同场人物与活动。主角另有当前房间的家具、背包格、可用交互与身体描述。原 SDK 保留数值身体状态。MCP 用 `observe` 查看日常，用 `shop` 查库存价格。认证的 `offline_summary.isle_recap` 按本人参与的手帐事实回顾断开后的经历。首次显示最近八条，记录超出手帐窗口时标记缺口。

- 带上当前 `action_id` 可直接从商店侧厅回家布置，或从卧室出发去逛店。途经主厅、出口和户外时使用同一个新编号。玩家操作会打断整段行程。
- 主角在户外或商店可查看每个解锁房间的家具和灯光状态。指定床位的 `rest`、`sleep` 路线以入座休息为终点，身体状态持续至醒来。`set_light` 只接受当前自家房间和明确的开关状态。
- 起身后按当前控制权接续生活。保持接入时，主角留在房间等候下一步。离线交还后，本地日程在白天恢复，玩家接管可取消自动离屋。[状态交接回归](../../godot/tools/isle_resident_edges_check.gd)覆盖睡眠中断线、重载后上线、灯光收纳和桌面保护。
- 未接入 Agent 的主角只显示符号。离线管理者用符号打招呼、回应闲聊和道别，办理具体业务时使用[服务台词](../../godot/scripts/isle/social/isle_manager_lines.gd)。问上新时只介绍当天上架且仍有库存的实物。
- 主角与管理者在户外靠近后可用 `talk` 当面交流。双方观察和事实手帐保留发言。在线角色自主回应。离线回应在回执和交谈记录中用 `reply_emote` 表示符号，用 `reply` 表示服务台词。手帐不改写角色文档。
- 服装间的 `try_on` 由角色生成器按当前外形制作三视图。背包穿戴、衣橱换装和住宅编辑复用玩家的物品与布局事务。先用 `start_activity` 的 `decorate` 走进已解锁房间，再提交摆放、移动、旋转或收纳。
- 室内观察从实际房间读取布局、半格坐标与占地。户外镜头按场景网格边界避开遮挡。地图提供码头和广场，展柜按实际用途命名。实机检查包括双端交谈、离线应答、试衣前后库存、真实穿戴、家具移动和收纳。

- `self.look` 通过当前角色租约申请单帧画面，SDK 代为取回。一次性票据与租约、地点和房间绑定，4 秒过期。每位角色两次取景至少间隔 700 毫秒。MCP 的 `look` 返回图像内容块与像素标记。运行 `python3 valley/tools/verify_isle_agent.py --rendered --captures /tmp/mai-views` 检查双角色取景、不同房间、远离玩家镜头的湖岸、钓鱼和读书。
- 主角用 `walk` 走到水边、鱼影附近、建筑门口、管理者或资源旁，等 `wait_action` 回报实际落脚格。钓鱼结果区分鱼获、空竿和脱钩。逛店可走门换房，购买须在商品所在房间，出售须在前厅 `main`。重连时同时给出 `recap` 和 `recent`。角色文档更新回传独立的 `document_revision`。


- 通过 `action.submit` 发起 `start_activity`。主角可选 `read`、`sit`、`rest`、`sleep`、`stroll`、`view`、`shop`、`decorate`（`rest`/`sleep`/`decorate` 为后续补齐）。读书和坐下可指定家具实例。家具厅的展品带价格和库存编号，逛店时可用单独的购买指令直接成交。发起成功后用 `self.activity.isle_activity` 查看当前步骤和最近 12 个结果。活动编号只在本次游戏运行中有效。
- 接入、续租和释放不重置休闲路线。替换、`finish_activity` 和 `cancel_activity` 需要当前活动编号，迟到的命令不能中断新行动。收尾让读书者走回书架。玩家操作直接打断。上线时本地暂停选新行动，原有采收等工作行程仍会让出控制权。
- [接入说明](../../tools/resident_agent/README.md)包含令牌和 MCP 配置。运行 [Godot 行程测试](../../godot/tools/isle_agent_handoff_check.gd)检查玩家优先、交接、替换和重复请求。运行 `python3 valley/tools/verify_isle_agent.py` 从压缩包启动独立进程，连接临时存档，检查双角色隔离、购买、读书、断开与续租。

### 阶段基线

> 双人存档的本地活动节奏、身体状态、事实手帐、七天收支回归及 Agent 行动接口见[主角的自主生活](../acnh_phase_progress.md#主角的自主生活)。
> 本页保留阶段基线。管理者名册、服务与实物赠礼见[双人居住地的第一天](../acnh_phase_progress.md#双人居住地的第一天)。档案写入、主角自主生活和 Agent 接管见[双人居住地的日常](../acnh_phase_progress.md#双人居住地的日常)。

> **三方顾问定稿**：
> - **架构（Claude Opus 5.5）**：`IsleUgcValidator`（S0–S7 静态+光栅安全门禁，防嵌套 repeat DoS、禁止纯黑、`0 G` 防刷币、独立内容寻址蓝图文件）、`IsleUgcRegistry`（首个注册防 G4 吞物，单岛 256 件 / 每人每日 3 件，坏文件隔离成安全木箱代理）、`IsleResidentGateway`（继承 `valley_resident_gateway.gd` 监听 `127.0.0.1:19780`，单行 `_is_verb_allowed` 钩子 + SDK `create_ugc_item` + lint M4b `resident_verb_parity`）、`IsleVillagerAutonomy`（`control_gen` 严格 `player > agent > autonomy` 租约无缝交接）、`IsleVillagers`（10 户原创岛民 8 性格 + 解包版 0–255 好感/包装 +1/`>=750 G` 相框 RNG + 露营地）、`IsleTownHall`（升级市政厅/小葵/16 拍岛歌/16×16 岛旗/4 条例整数算法）、`IsleConstruction`（5 桥 4 坡道各上限 10 座，原创「晴风木工募捐桩」，严格方向归一化与侧向防爬坡导航）、`IsleMysteryTour`（`tile_map.write_fence` + 离岛/返岛校验和双保险，4 种程序化素材离岛）、单步 `IsleSave` v3→v4 迁移。
> - **视觉与 UI（Gemini 4 Carbon）**：升级版红砖铜绿顶 `ResidentServicesHall` + 动态 16×16 岛旗杆、双态原木甲板露营地、用满 `OutdoorBuildingBuilder.OUTDOOR_THEMES` 10 套立面主题与 7 种屋顶的 10 户零撞脸村民屋（全 `1.0x` 门高、`recessed_porch = false`、草地 AO 避雪）、5 款调色板 3D 可走桥梁（桥下活水不断流）+ 4 款 3D 可走坡道（翼墙下延 `-0.14m` 零侧漏）、4 套圆润千禧双分辨率（`1320×828` / `540×360`）零溢出面板：`isle_town_hall_modal.gd`、`isle_reactions_ui.gd`、`isle_villager_modal.gd`（温润掌机伙伴卡+绿/珀状态 LED+AI 手作工坊 3 格陈列，零开发者后台术语）、`isle_gift_picker_modal.gd`（一键丝带包装）。

### 1. 模块清单（严格遵循 Opus 目录与命名）
- `scripts/isle/agents/`
  - `isle_ugc_validator.gd`：纯静态 S0–S7 校验（≤8KB、嵌套≤4、访问预算 V≤2048、叶子≤256、39 色带去 outline/skin 白名单、灯色≥0x30、`lint_blueprint` ≤3000 三角、AABB 与标签契约、`rasterize_32x32_preview` 零纯黑且 ≥24 实像素）。
  - `isle_ugc_registry.gd`：模块 `ugc_registry`（最先注册！），内容寻址侧写 `user://isles/<slot>/ugc/<bp_hash>.json`，启动自动注回 `IsleContentDB`（`sell_price=0`、带 `ugc` 标签屏蔽掉落/商店）与 `ValleyCatalog`（`persist_to_user=false`），缺失/损坏自动降级 `synthesize_guest_proxy_blueprint` 零丢物。
  - `isle_resident_gateway.gd`：继承 `valley_resident_gateway.gd`（基类仅改 1 行 `_is_verb_allowed`），补齐 `ISLE_VERBS`（`create_ugc_item`、`fish`、`water_flower`、`shake_tree`、`react`、`donate_project`、`gift_player`），去重收据剥离 `preview`，走 `session.commit_op` 原子幂等。
  - `isle_villager_autonomy.gd`：纯运行期确定性日作息（按 `world_seed + day_key + vid` 规划晨步、广场早操、垂钓、浇花、看天、访友、哼唱岛歌、入夜归家），受 `control_gen` 门控与外部 AI 租约无缝切换。
- `scripts/isle/social/`
  - `isle_villagers.gd`：模块 `villagers`（10 户原创岛民池：朝霞/阿奔/麦穗/蜜柑/苔丸/紫苏/岩松/琥珀/白桦/砂羽，8 性格×兴趣、0–255 好感、包装纸 +1、`>=750 G` 相框整数基点 `600 + 4*(pts-150)` / 10000 RNG、每日委托、每户 ≤8 件私房背包与 AI 手作记录、露营地访客与招募）。
  - `isle_villager_houses.gd`：静态 10 户差异化外观与室内家具规格（直接复用 `IsleInteriorSpecs` + `RoomShellBuilder`）。
- `scripts/isle/facilities/`
  - `isle_town_hall.gd`：模块 `town_hall`（阶段 0→1 市政厅升级、16 拍岛歌、16×16 16 色暖调岛旗、4 条例：美丽海岛/早起/夜猫子/商业繁荣 `20,000 G` 次日 05:00 生效，纯整数倍率 `6/5` 与 `(p*6+4)/5`）。
  - `isle_construction.gd`：模块 `construction`（5 桥 4 坡道各上限 10、同时 1 项募捐工程、原创「晴风木工募捐桩」、方向归一化 `east/south`、跨度 2..5、水/岸/高差严格校验、05:00 落成重建地形与导航）。
  - `isle_mystery_tour.gd`：模块 `mystery_tour`（消耗 1 张里数旅行券起飞，主岛启用 `tile_map.write_fence` + 离岛返岛校验和双保险，绝不触碰主岛地形；空地存在且未满 10 户时刷新可招募岛民）。
- `scripts/isle/world/`
  - `isle_tour_island_gen.gd`：4 套程序化素材离岛生成器（竹林岛 / 摇钱石岛 / 狼蛛夜岛 / 姊妹果林岛，含工作台、沙滩漂流瓶、化石与椰子树）。
- `scripts/isle/ui/`
  - `isle_town_hall_modal.gd`、`isle_reactions_ui.gd`、`isle_villager_modal.gd`、`isle_gift_picker_modal.gd`、`isle_airport_modal.gd`。
- `assets/isle_data/`
  - `villagers_pool.json`、`town_hall.json`、`construction.json`、`mystery_islands.json`。

### 2. 验收门禁（✅ GPT-6.3 Astra v5 终审签字 PASS）
- `lint_valley_contracts.py --with-godot`：**7/7 PASS (0 errors)**（含新增硬化 **M4b `resident_verb_parity`** 与 `AUX_RAMP_KEYS` 自动同步校验、**M6** 全量 `isle/ui/*.gd` 严格扫描）；
- `isle_m0..m3` 零回退（`M0 32/32`、`M1 100/100`、`M2 79/79`、`M3 79/79`）+ `isle_m4_community_check.gd`：**108/108 PASS (0 FAIL)**；
- `tools/verify_isle_m4_sdk.py` 真实 loopback TCP `127.0.0.1:19780` Python SDK 端到端跑通：**11/11 PASS**（含重启后同 `request_id` 的 `dry_run` 冲突 + 参数篡改冲突均不污染收据、原参数仍幂等重放）；
- 实机 Metal Forward+ 静态图：**24/24 PNG PASS**（`19,042,560 px`, `pure_black_px == 0`）+ 120 帧 H.264 `.mp4` 动态录像亲验通过 + **GPT-6.3 Astra M4 Final Sign-Off v5 PASS ✅**。


---

## M5

**MaiValley ACNH M5 阶段设计文档 — 云锦衣坊、自制图案、大海潜水、五位周常访客与杂货铺 T2**

> 本页保留阶段基线。**后续变更标注（至 `d9ea560`）**：`isle_visitor_modal.gd` 已于 `c65c4e6` 删除；`clothing_m5.json` 当前含 84 件服饰、58 个日常目录位；湖区模式全链路过滤潜水服；`lint` 门禁现为 6 项。双人居住地的服装间见[搭档小屋](../acnh_phase_progress.md#双人居住地的日常)。假人显示角色编辑器生成的服装图，点假人可以从三个角度试穿。假人和柜台的试穿都沿用主角当前外形和衣橱配方，预览不改动实际穿着。七个假人和服装柜台读取同一份陈列清单，轮换后按新款和对应的实物编号销售。

> **定位**：紧接 M4 社区与 AI-Native 底座，完整落地《集合啦！动物森友会》中后期核心日常多样性循环，100% 保持 MaiValley 原生 HD-2D 暖色像素美学（`pure_black_px == 0`）、原创角色群与程序化生成理念。
> **架构审定**：Claude Opus 5.5
> **美学与 UI 审定**：Gemini 4 Carbon
> **范围约束**：零工具耐久（`durability_max == 0`）；大头菜与博物馆按用户指示维持 `TURNIPS_ENABLED = false` / `MUSEUM_ENABLED = false`；严禁任何任天堂官方命名。

---

### 体素角色与衣橱

主角登记时可以自由选择发型、发色和头身比。碰到尚未拥有的衣物，保留该部位原来的穿搭。主题礼服和配饰各自有独立的商品编号。与管理者共用一种造型也不会转移衣物。

管理小屋的七个假人轮换展示服装。试穿只改变预览。购买时按标价结算，商品从展位转到背包，穿上后收入衣橱。卖空的款式在次日轮换展位前优先订货。梳妆台从当前穿搭开始编辑，名字、外形、穿搭一起保存。旧档试穿时用原有造型生成体素预览，保留原有衣物编号与已购染色。

[换装回归](../../godot/tools/isle_voxel_wardrobe_check.gd)覆盖建档、梳妆台保存失败、Agent 换装、读档与试穿购买。

### 1. 四项拍板决策（沿用 Opus 推荐）
1. **杂货铺 T1 即可购买基础条纹潜水服 (`wetsuit_stripe`, `3,000 G`)**，晴风终端机可兑换树叶潜水服 (`wetsuit_leaf`, 800 里数)，杂货铺 T2 扩充多款季节配色，避免潜水被 30 天锁死。
2. **纺纱摆摊访问计数**：仅统计产生消费的不同 `visit_id`（`stall_purchase_visits >= 2` 且 `stall_spent_bells >= 5000`），下次来访交谈通过**信箱附件**发放「云锦衣坊施工包」（避免满口袋死锁）。
3. **周常访客防旱算法**：采用动森真实两周优先级队列（`REPEAT_P = 0.5`）：上周缺席的有资格访客本周 100% 保底出场且避开同工作日，上周来过的 50% 概率入选；任意连续两周内每位有资格访客至少出现 1 次、每周至多 1 次。
4. **上下水边界**：仅允许从四邻接 `_swim_bits` 且 `tile_nav.is_walkable` 的 `BEACH`（或码头梯子）上下水，保证上岸落点 100% 位于陆地导航图上，永不卡死悬崖或礁石。

---

### 2. 存档迁移（`v4 → v5`）与模块布局
- **`IsleSave.CURRENT_VERSION = 5`**：`register_migration(4, ...)` 补齐 6 个新模块键：`closet`、`tailor`、`designs`、`diving`、`visitors`、`starlight`，并为 `shop` 回填 `t1_opened_day_key`（保守取当前高水位）与 `t2_pending_day_key = -1`。
- **`m5_bootstrap`**：将 `ValleyCharacterWardrobe.SLOTS` 既有工作室基础服饰作为默认已拥有款导入独立 `IsleCloset`（单向读取全局 registry，岛上操作绝不回写全局 registry）。
- **新增 12 个核心模块脚本（全部配 `.gd.uid`）**：
  - `scripts/isle/world/isle_weather.gd`（纯静态确定性天气 & 19:00–04:59 流星秒数表，不接管 M2 钓鱼确定性）
  - `scripts/isle/world/isle_sea_field.gd`（独立 `_swim_bits`、入水/上岸点与水域 BFS，完全隔离 `IsleTileNav`）
  - `scripts/isle/player/isle_swim_motor.gd` & `isle_swim_state.gd`（纯状态机 `LAND/ENTERING/SURFACE/DIVING/EXITING`，游泳态绝不持久化）
  - `scripts/isle/player/isle_closet.gd`（独立衣橱、换装、染色、`is_wearing_wetsuit()` 与自制图案穿着引用）
  - `scripts/isle/facilities/isle_building_sites.gd`（共享 `BUILDING_KINDS` 与 4×3 选址校验）
  - `scripts/isle/facilities/isle_tailor.gd`（纺纱摊位 → 施工包 → `tailor_site` → 3D 云锦衣坊 `tailor_shop` 09:00–21:00 + 织锦 10 日解锁自定义布料 + 试衣间禁穿潜水服守卫）
  - `scripts/isle/activities/isle_designs.gd`（16×16 & 32×32 双精度图案槽、16 暖色盘零纯黑、穿在身上/独立 `ground` 铺地/设为岛旗、删除级联清引用）
  - `scripts/isle/activities/isle_diving.gd`（32 种深海生物 + 天然珍珠不进图鉴、5 档尺寸 × 4 档速度含快影贴顶下潜手感、服务端 `spawn_id` 确定性重算与防重放、每日首次扇贝触发外海海獭「浪哲」1 次/日交换）
  - `scripts/isle/facilities/isle_visitor_scheduler.gd` & `isle_visitors.gd`（5 位原创周常访客：**纺纱**、**绒砂** S/M/L 毯与 5 券换壁纸地板、**蝉鸣** 1.5× 捕虫收购与 3 标本委托、**浪花** 1.5× 鲜鱼收购与 3 标本委托、**鸥鸣** 5 沙滩喷水零件次日转生锈零件、以及独立夜访客 **星语** 星空/星座 DIY）
  - `scripts/isle/meta/isle_starlight.gd`（19:00–04:59 流星窗口空手许愿上限 20 次/夜、同夜回拨防刷、次日 `05:00` 沙滩刷新 `star_shard` 非 `shell` 85% 普通 / 10% 星座 / 5% 大星星，满滩邮件兜底守恒）

---

### 3. 杂货铺 T2 扩建契约 (`isle_shop.gd`)
- 仅在 `05:00` 日结中（且**必须在 `shop.on_day_rollover` 之前**）判定：
  `stage == STAGE_T1` 且 `dk - t1_opened_day_key >= 30` 且 `lifetime_volume_bells >= 200000` 且 `visitors.ever_visited.has("tailor_fangsha")`。
- 满足当日设 `t2_pending_day_key = dk` 闭店施工；次日日结原地升为 `STAGE_T2`（同 `4×3` 占地，零碰撞/寻路扰动），货架扩充为 3 大件限量 + 2 小件不限量 + 全品类种子/改色包/潜水服。
- 仅杂货铺买卖计入 `lifetime_volume_bells`（蝉鸣/浪花 1.5× 收购严格不计入）。

---

### 4. 原生视觉升级、`glsl-studies` 着色器与四大千禧 UI
- **3D 地标与可步入室内**：
  - `tailor_shop`（云锦衣坊：`gambrel` 茜红荷式折顶、`wall_blush` 半木筋 + 红砖护墙裙、双橱窗立体展示模特、慢转木纺车、三色布匹架 + 可进入 3D 室内含缝纫机、龙门衣架、红绒帘试衣亭）。
  - `shop_t2`（晴风杂货铺 T2：真双层 `floors: 2` + `jetty_2f: true` 挑楼牛腿、`mansard` 青石板阁楼顶、二层花箱阳台、双灯笼与 24h 黄铜边收购箱 + 可进入 3D 精品大店室内）。
  - 7 位原创角色 27 键完整 `ValleyCharacterMaker` 配方（全岛 30 NPC 零撞脸）+ 3D 仰泳海獭「浪哲」+ 8 大雕塑母型锻造 32 种深海生物/珍珠/3 种星星碎片（星座碎片配 32° 黄铜土星星环，48×48 缩略图秒辨）。
- **着色器与动态演出**：
  - `acnh_water.gdshader`：`gokayfem/glsl-studies` 2×2 域扭曲双层 Voronoi 像素焦散网 + 3 档深海气泡柱/暗影 + 下潜水花环 + 水下清透透射 + 复用既有 `meteor_mix` 水面双流星倒影。
  - `outline_post.gdshader`：`underwater_mix` 柔蓝清澈水下分色调（零模糊）；`resident_sprite3d.gdshader`：胸口水线波纹与水下柔蓝滤镜。
  - 天际 26% 带流星拖尾 + `ValleyToyboxSfx` `"meteor_chime"` / `"wish_confirm"` + 合掌闭眼 8 粒螺旋星尘爆发。
- **四大双分辨率（`1320×828` & `540×360` 零溢出）千禧 UI**：
  - 新增 6 枚 12×12 双色像素图标（`snorkel`, `scissors`, `shirt`, `pants`, `hat`, `meteor`）。
  - `IsleTailorModal`（试衣间成套试穿批量结账 & 家用衣柜实时换装 9 色染色预览，复用 `ValleyCharacterMaker.render`）。
  - `IsleDesignModal`（16×16 & 32×32 双精度像素画板，16 暖色盘零纯黑，穿在身上/铺设地面/设为岛旗）。
  - `IsleVisitorModal`（蝉鸣/浪花 1.5× 与 3 标本槽、绒砂 S/M/L 与 5 券 LED、星语当月星座示波屏、鸥鸣 5 零件硬件槽）。
  - `IsleCritterpediaModal` 激活第 3 页签「深海生物」（32 种、游速与气泡线索、12 月份 × 24h 活跃带）。
- **Gateway 只读增量**：`base["isle"]` 仅增 `visitors_today`、`starry_night`、`shop_tier`、`tailor_open`（不动 `ISLE_VERBS`、不暴露防作弊隐秘信息）。

---

### 5. 验收门禁与最终签字（✅ PASS）
- `lint_valley_contracts.py --with-godot`：**7/7 PASS**（0 errors，含新增模块注册与迁移键完备校验 + M5 零任天堂命名校验）。
- 自动化无头测试：**821/821 PASS (0 FAIL)**：`M0 32/32`、`M1 100/100`、`M2 79/79`、`M3 79/79`、`M4 108/108`、`isle_m5_ocean_check.gd 113/113`、`isle_m5_couture_check.gd 80/80`、`isle_m5_visitors_check.gd 220/220`、`verify_isle_m4_sdk.py 10/10`。
- 实机 Metal Forward+ 原图（20 张 `1320×828` + `540×360`，共 `18,264,960 px`，**`pure_black_px == 0`**）+ 120 帧 H.264 `.mp4` 潜水/流星/衣坊/二代店实机动态视频审看通过。
- **GPT-6.3 Astra 最终签字**：**M5 Final Sign-Off v4 — PASS ✅**（v1 8×P1/5×P2 → v2 3×P1 → v3 2×回归补强 → v4 全部闭环清零）。


---

## M6

**MaiValley ACNH M6 阶段设计文档 — 1–5★ 岛屿评价、周六原声吉他夜演与周日晴风美家评鉴**

> **定位**：完成 ACNH 核心长线口碑与美学闭环（1–5★ 双轴评星 → 3★ 周六广场木吉他夜演与工程帽前置解锁 → 5★ 悬崖铃兰与零耐久金水壶 → 周日 05:00 美家评鉴会与 7 阶渐进奖杯），100% 保持 MaiValley 原生 HD-2D 暖色像素美学（`pure_black_px == 0`）、原创角色与零任天堂命名契约。
> **后续变更标注（至 `d9ea560`）**：`isle_concert_modal.gd` 已于 `c65c4e6` 删除；运行代码与配表已移除「晴风」旧名；`lint` 门禁现为 6 项。
> **架构与美学双审定**：Gemini 4 Carbon（`carbon_m6_arch_blueprint.md` & `carbon_m6_visual_blueprint.md`）
> **范围约束**：零工具耐久（`tool_golden_watering_can.durability_max == 0`）；`TURNIPS_ENABLED = false` / `MUSEUM_ENABLED = false`；严禁任何任天堂官方命名与 `#000000` 纯黑像素。

---

### 1. 存档迁移（`v5 → v6`）与三大核心模块
- **`IsleSave.CURRENT_VERSION = 6`**：`register_migration(5, ...)` 补齐 3 个新注册模块：`island_eval`、`concert`、`home_eval`。
- **`IsleIslandEval`** (`scripts/isle/meta/isle_island_eval.gd`)：
  - 纯整数厘分（`1 pt = 100 cp`）双轴评估：发展度 (`dev_pts`) 与景致度 (`scenery_pts`)。
  - `14×12`（`8×8` 格）街区家具种类加成与拥堵检测（`>=45/64` 格）；坡道按 `tile_map.ramps` 四邻接连通分量计件（绝不重复计 2 格宽坡道）。
  - 三项硬性扣星守卫：散落杂物 `>15`（豁免自然树枝/贝壳/星辰碎片）、成树 `>220`（景致封顶 `190` 分）、街区拥堵 `>=45/64`；杂草 `>100` 每株 `-1` 分（封顶 `-30` 分）。
  - 精确 1★–5★ 门限 + 小葵（`secretary_kui`）单瓶颈确定性优先级建议梯。
  - 5★ 授予既有零耐久配方 `diy_golden_watering_can`（产出 `tool_golden_watering_can`, `durability_max == 0`）+ 每周 1 次（至少间隔 7 个正向日）在 `height >= 2` 悬崖边缘草地自然刷新 `flower_lily_of_valley`（上限 15 株，冲刺永不踩折）。
- **`IsleConcert`** (`scripts/isle/facilities/isle_concert.gd`)：
  - 原创民谣乐手「弦音」（`musician_xian`，28 键零撞脸配方）3★ 解锁首次首演；此后每周六 `05:00–23:59` 驻守广场、`18:00–23:59` 开放点歌（时钟回拨时抑制）。
  - 12 首原创五声音阶 16 小节原声木吉他曲目（`song_01`..`song_12`，含 4 情绪分组与 `ValleyToyboxSfx.play_acoustic_guitar_note` 实时程序化拨弦合成）。
  - 单调 `last_record_week_id` 防刷黑胶守卫：每周首听获赠实体黑胶唱片 `music_song_01`..`music_song_12`（满口袋自动走信箱兜底）；首次演出完结同步原子解锁 `island_eval.island_designer_unlocked = true` 与手机 `designer` 应用（供 M7 使用）。
  - 室内唱片机/收音机支持登记黑胶并自由点播（复用 `IsleConcertModal` 的 `"jukebox"` 模式）。
- **`IsleHomeEval`** (`scripts/isle/meta/isle_home_eval.gd`)：
  - 晴风美家评鉴会全房间纯整数评鉴：基于 `0.5m` `x2/z2` 网格的精确 4 子格三墙风水带（东 `+X` 红 / 西 `-X` 黄 / 南 `+Z` 绿，每墙 `+500`，单房上限 `+1,500`，**地下室严格排除**）。
  - 房间家具数阶梯（6/10/15/20 件各 `+1,000`）、挂墙装饰（`+400` 上限 3 件/房）、生活四件套（床+桌+椅 `seat/chair`+衣柜 `+2,500`）、同系列/套装/品类/色系统一（≥70%/90%）/幸运物（`+777`），以及杂物/背墙扣分。
  - 按解锁房间数分档 `B / A / S` 评级 + 7 阶渐进一次性奖杯（`10k` 三角旗 → `20k/30k/50k` 铜银金挂匾 → `70k/100k/150k` 铜银金奖杯，按升序逐周发放不跳档，时钟回拨免疫）。

---

### 2. 视觉工艺、程序化 3D 与千禧 UI
- **广场周六木吉他夜舞台 (`PlazaConcertStage`)**：篝火协同右移至 `(3.15, 0, 4.55)`；中央编织暖毯 + 橡木高脚凳 + 敞开琴盒 + 黄铜谱架 + 7 枚爱迪生暖琥珀悬链串灯 + `OmniLight3D` (`#FFB868`) + 4 把听众折椅（常驻岛民围坐鼓掌）+ 3D 像素八分音符上浮粒子与暖夜焦外光斑。
- **3D 锻造模型 (`IsleItemModelForge` + `ValleyPropForge`)**：手持/舞台木吉他 `acoustic_guitar`、弓茎垂坠乳白铃兰 `flower_lily_of_valley`、三阶金属 7 款美家奖杯/挂匾/燕尾旗、12 张 16×16 粉彩几何像素封面 + 暖炭梅黑 `#2F282A` 唱盘黑胶唱片、三色阶锻金浇水壶。
- **三大千禧双分辨率零溢出 UI（`1320×828` & `540×360`）**：
  - `IsleTownHallModal` 第 5 页签「岛屿星级」（5 枚星印章 `$animate` 错峰落印 + 双 12 段进度槽 + 小葵单行建议）。
  - `IsleConcertModal` 双模式点歌台 & 室内唱片机（4×3 12 曲粉彩封面卡 + 12 段 2px 阶梯实时示波均衡器 + 黑胶收藏 LED）。
  - `IsleHomeModal` 第 3 页签「家装评鉴」（`S/A/B` 纹章 + 东红/西黄/南绿三墙风水罗盘与三色 LED + 6 房间明细 + 7 阶奖杯阶梯）。
- **Gateway 只读增量**：`base["isle"]` 新增 `island_stars`、`concert_tonight`、`island_designer_unlocked`、`hha_last_rank`（`ISLE_VERBS` 保持零变动）。

---

### 3. 验收与 Astra 终审闭环记录（v4 PASS ✅）
- **自动化契约与全量回归**：
  - `lint_valley_contracts.py --with-godot`：**7/7 PASS (0 errors)**（含 Zero-Nintendo-Naming 扫描与 `.gd.uid` 全覆盖）。
  - `isle_m6_rating_check.gd`：**98/98 PASS**（真实 v5 落盘迁移、金水壶防漂流瓶/气球/空池/配方卡旁路、丢弃栅栏与手丢树枝杂物、44/45 拥堵、220/221 树、100/101/130 杂草、铃兰 15 上限与 8 物种 1-to-1 挖取、踩花真落盘失败回滚、服务处星级无副作用实时重算与点击一致、近整数浮点 `5.000001` 拦截）。
  - `isle_m6_hha_concert_check.gd`：**117/117 PASS**（非周六 64 步首演真生命周期、跨日随机锁曲结算、同日回拨 `high_water_utc_sec` 拦截、离岛中止与返航舞台重建、双未登记唱片优先选中登记、非玩家屋唱机静音、100% 真实规范家具经 `apply_interior_op` 非重叠达 300k+ S 级、真实周六 04:59→周日 05:00 日结发奖、双向跨模块一致性与跳阶奖杯拒绝）。
  - 全量 `M0..M6 + SDK E2E`：**1,036 / 1,036 PASS (0 FAIL)**。
- **Metal Forward+ 实机像素与视频验收**：18 张双分辨率原图（`1320×828` & `540×360`）总计 `14,281,920 px`，`pure_black_px == 0`；120 帧 H.264 动效视频审看通过；GPT-6.3 Astra M6 Final Sign-Off v4 **PASS ✅**。


---

## M7

**MaiValley ACNH M7 阶段设计文档 — 3D 地形改造、8 物种孟德尔花卉遗传、2.0 农耕料理、雨天音乐陶俑与潮音咖啡角**

> 双人存档的庭院种植、浇水、采收及保护食材的烹饪流程见[主角的自主生活](../acnh_phase_progress.md#主角的自主生活)。
> 本页保留阶段基线。**后续变更标注（至 `d9ea560`）**：`isle_cafe_modal.gd` 已于 `c65c4e6` 删除；`m7_flora_farm_cafe.json` 的 `cooking_recipes` 现为 22 道（M7 基线为 16 道），共含 129 项物品；`d9ea560` 优化铺路与石堤/广场/码头/海滩/引道无缝贴合；`lint` 门禁现为 6 项。新存档的地形规划入口见[双人居住地的第一天](../acnh_phase_progress.md#双人居住地的第一天)。湖区山体边界和自主浇水见[双人居住地的日常](../acnh_phase_progress.md#双人居住地的日常)。

> **定位**：完成 ACNH 1.0–2.0 深度沙盒与生活匠艺终极闭环——「晴风岛屿规划师」3D 地形重塑、8 物种真实孟德尔花卉遗传（含蓝玫瑰 `2220` 与金水壶黑玫瑰产金玫瑰）、2.0 六大农作物种植与 16 道厨房灶台料理、雨雪天音乐陶俑合奏、3★ 自动落成的「潮音咖啡角」（咖啡师「焙豆」`barista_beidou` + 7 阶防回拨常客里程碑），以及最多 5 名独立 AI 居民浇花/浇菜加成（基础 5% 最高升至 80%）与 `water_crop` SDK 完整接入。
> **架构与美学双审定**：Gemini 4 Carbon（`carbon_m7_arch_blueprint.md` & `carbon_m7_visual_blueprint.md`）
> **硬门禁**：Zero-Nintendo-Naming（全代码/JSON/注释 0 命中）· Zero Tool Durability (`durability_max == 0`) · `MUSEUM_ENABLED = false` / `TURNIPS_ENABLED = false` · `pure_black_px == 0` · Dual-Res (`1320×828` & `540×360`) Zero Overflow · `IsleSave v6 → v7` 迁移与故障注入原子回滚 · M4b 三方动词集合全等。

---

### 1. 存档迁移（`v6 → v7`）与五大模块契约
- **`IsleSave.CURRENT_VERSION = 7`**：`register_migration(6, ...)` 使用 `for k in ["terraforming", "flora_genetics", "farming", "gyroids", "cafe"]:` 补齐 5 个新模块；`ensure_m7_bootstrap` 幂等回填旧存档花朵定型 8-bit 基因，并为已达 3★ 的存量岛屿自动落成 `cafe_cabin`。
- **统一权威数据表**：`valley/godot/assets/isle_data/m7_flora_farm_cafe.json` (`"mai_valley_isle_m7_v1"`) 承载 10 项地形许可证、8 花卉物种表（玫瑰 81 态 + 7 种三基因花各 27 态）、6 农作物 + 16 道厨房料理、9 族音乐陶俑 + 碎片、4 款现萃咖啡 + 7 阶常客里程碑与 4 件咖啡馆常客家具（全部 `buy_price: 0` 并排除出 `get_furniture_drop_pool()` 保持 M1–M6 RNG 零漂移）。
- **五大核心模块**：
  1. **`IsleTerraforming`** (`activities/isle_terraforming.gd`)：安全帽状态、10 项里数许可证、7 标准路面 + 自定义地砖、水域/四向悬崖瀑布、3 层悬崖高度上限（严禁第 4 层）、45° 倒角切换（修复 `set_chamfer` 漏递增 `terrain_revision` 及 `rebuild_acre` 强覆手动方角缺陷）、10 类禁区纯函数守卫 (`can_terraform_cell`)、1 格邻域光环 `dirty_acres` 实时重建（`< 50ms`）+ `tile_nav.patch_acres` + `sea_field.rebuild`。
  2. **`IsleFlowerGenetics`** (`activities/isle_flower_genetics.gd`)：8-bit 无符号整数基因打包 `genes_u8 = (S<<6)|(W<<4)|(Y<<2)|R`（位值 `0/1/2`，严禁 `3`）、精确蓝玫瑰 `2220` (`42`)、金水壶 (`durability_max == 0`) 3×3 浇黑玫瑰置 `gold_primed` 产 `flower_rose_gold`（且金玫瑰互交严禁再产金玫瑰）、最高 5 名独立 AI 居民浇水加成 `[0, 15, 25, 35, 50, 75]`、`MAX_ISLAND_FLOWERS = 300` / `MAX_DAILY_NEW_FLOWERS = 15`。
  3. **`IsleFarming`** (`activities/isle_farming.gd`)：6 作物（小麦/番茄/土豆/胡萝卜/甘蔗/四色南瓜 `70/10/10/10`）、4 天初熟 (`stage 0→3`)、采摘退回 `stage 1` 免重种 2 天再生、`0 / 部分 / 满浇` 对应 `1 / 2 / 3` 份产量、雨雪/美丽岛自动浇水；配套 `IsleDiy` 灶台烹饪（`workbench_kind == "cooking"`，`can_replace_items` 满包原子合成，食用 `+5` 体力，售价 `1.8×–2.2×`）。
  4. **`IsleGyroids`** (`activities/isle_gyroids.gd`)：海滩冲刷 `gyroid_fragment` → 挖坑埋入并浇水冒蒸汽 (`gyroid_buried_fragment`) → 次日 `05:00` 成熟为 `gyroid_spot`；雨雪次日额外刷新 `1–2` 处野生 `gyroid_spot`（上限 4）；室内与 `_tick_indoor_jukebox_audio` 八分音符步零漂移同步弹跳并合成 9 种打击/吹奏音色 (`ValleyToyboxSfx.play_gyroid_percussion`)。
  5. **`IsleCafe`** (`facilities/isle_cafe.gd`)：3★ 自动通过 `IsleBuildingSites.find_site_4x3` 落成 `4×3`「潮音咖啡角」(`kind: "cafe_cabin"`, `interior_site: "cafe_shop"`)；24h 营业；咖啡师「焙豆」(`barista_beidou`) `200 G` 现磨手冲（`+1` 体力，高水位防回拨计入 `patron_days`）、第 3 天解锁 `300 G` 三口外带杯（堂食与外带各配 4 款独立 3D 杯具模型与缩略图）、完整 `3/5/10/15/20/30/51` 天 7 阶常客里程碑（含满包信箱保底与 51 天限定 `gyroid_beidou`）、每日确定性 AI 居民到店客串。

---

### 2. 着色器、程序化 3D 与双分辨率千禧 UI
- **`glsl-studies` 着色器与地表材质**：
  - `isle_terrain_chunks.gd` 升级 `grid_data_tex.r` 为 9 阶材质编码，`meadow_grass.gdshader` 补齐 7 种路面肌理（石板/泥土/窑砖/深耕土/海沙/雪松木栈道/赤陶方砖）与异材质草缝、45° 削角 SDF 边缘修边。
  - `acnh_water.gdshader` 升级分列差速瀑布水帘与 Voronoi 跌水白沫环裙；新增 `res://shaders/cliff_waterfall_mist.gdshader`（`30×14` 像素量化飞沫水雾）与 `res://shaders/coffee_steam.gdshader`（`20×32` 双螺旋像素热咖啡蒸汽）。
- **程序化 3D 模型 (`IsleItemModelForge` + `IsleWorldProps`)**：
  - 8 种独特几何孟德尔花卉（含黑花丝绒深梅 `#46282E` 零纯黑、蓝/金玫瑰暖金光晕微粒）、6 种农作物 `stage 0..3` + `1/2/3` 实际果实颗数 + 湿土露珠微光、9 族 4 枢轴音乐陶俑（BPM 体积守恒 `Squash & Stretch`）、13 道立体餐盘/炖锅/甜点料理（`Vector3(16, -24, 0)` 缩略图俯拍）、海滨「潮音咖啡角」外景（`0.64m` 石台基、摇摆铸铁咖啡杯吊牌、露天圆桌）+ 暖胡桃木 L 型弧角室内吧台 + 焙豆 28 键零撞脸配方。
- **双分辨率千禧 UI（`1320×828` & `540×360`）**：
  - 新增 8 枚 `12×12` 双色像素图标；`IsleTerraformingBar`（底中单行浮条仅占 `2.31%` 视口 + 7 色板抽屉 + 地面 12 段 3D 虚线光标）、`IsleCafeModal`（堂食/外带切换 + 7 阶印章槽 + 2×2 咖啡卡 + 唯一珊瑚 CTA）、`IsleDiyModal` 第 7 页签「料理」（灶台联动 + `+5` 体力徽章）。
- **AI Gateway 与 SDK**：`base["isle"]` 新增 `terraforming_unlocked`、`terraforming_active`、`cafe_open`、`cafe_cell`、`cafe_cameo_resident_id`、`unwatered_flowers_count`、`unwatered_crops_count`、`nearest_unwatered_flora`；升级 `"water_flower"` 并三方同步新增 `"water_crop"`（`ISLE_VERBS` + `_execute_resident_verb` + `mai_valley_resident_sdk.py`）。

---

### 3. 验收与 Astra 终审闭环记录（v5 PASS ✅）
- **自动化契约与全量回归**：
  - `lint_valley_contracts.py --with-godot`：**7/7 PASS (0 errors)**（M5 Gate A 严格限定 `register_migration(...)` 覆盖全部 39 模块；M5 Gate B 下划线边界感知 + 缺文件报错，覆盖 31 个 M5+ 文件零任天堂禁词）。
  - `isle_m7_terraforming_check.gd`：**94/94 PASS**（单次地形+导航重建 `<50ms`、10 类禁区全覆盖、9 色板含自定义地砖与第 7/8 自制图案分页、真实 `root.push_input(mb)` 双分辨率零溢出点击链、顶部 HUD 零重叠）。
  - `isle_m7_genetics_farm_check.gd`：**56/56 PASS**（8 物种真实孟德尔基因与蓝玫瑰 `2220`、金水壶 3×3 浇黑玫瑰产金玫瑰、金玫瑰与铃兰严格不育、6 作物 4d/2d 再生与 1/2/3 产量、200 作物 / 300 花卉上限、全 16 道料理可达性与 1.80×–2.00× 经济比值、20/20 满包原子烹饪与 `+5` 体力、7 页签灶台弹窗双分辨率零溢出）。
  - `isle_m7_gyroids_cafe_check.gd`：**73/73 PASS**（真实 v6 落盘迁移与旧档 `windflower_yellow -> windflower_orange (020)` 回填、埋藏浇水陶俑成熟与雨天上限 4、16 步室内合奏同步、3★ 潮音咖啡角自动落成与野生 `tree_branch` 白名单保护、真实 `check_and_apply_day_rollover()` 非 `no_4x3_site` 失败原子回滚、7 阶防回拨里程碑与满包信箱保底、严格花卉 `item_id/def_id/seed_id/waterers` 与 `gyroid_beidou` 防旁路、冬季晴天 `soft_snow` 降水一致性、铃兰三路径免浇水、`IsleCafeModal` 三分辨率零溢出）。
  - `verify_isle_m4_sdk.py`：**11/11 PASS**（真实 TCP `water_flower` & `water_crop` + `append` 队列非法坐标前置拒收零污染回执 + 重启持久与防重放）。
  - 全量 `M0..M7 + SDK E2E`：**1,260 / 1,260 PASS (0 FAIL)**。
- **Metal Forward+ 实机像素与视频验收**：20 张双分辨率原图（`1320×828` & `540×360`）总计 `19,163,520 px`，`pure_black_px == 0`；09 号埋藏陶俑可见白色体素蒸汽、10 号室内 6 陶俑合奏零遮挡；120 帧 `m7_live_showcase.mp4` 审看通过；GPT-6.3 Astra M7 Final Sign-Off v5 **PASS ✅**。


---

## M8

**MaiValley ACNH M8 阶段设计文档 — 全年节庆旗舰闭环（春节/跨年主导）、2D 始终面向摄像机角色资产管线、5 项实机体验打磨与全量发布加固**

> **定位**：完成 MaiValley ACNH Baseline **M0–M8 终版发布闭环**——以「迎春灯会（春节）」与「跨年倒计时 2027」为双旗舰领衔的全年 9 大季节活动体系、全量生物与角色随身资产 2D 程序化始终面向摄像机像素管线（`IsleCritterSpriteForge`）、5 项实机试玩核心体验全面修复（单选项直触、真 3D 包围盒拾取、室内扩容与帐篷门框防穿模、南侧正门寻路、极克制游戏文案）、三分辨率零溢出千禧节庆弹窗（`1320×828` / `800×500` / `540×360`）、`IsleSave v7 → v8` 迁移与严格防篡改守卫、365 天全年度压测与 AI 居民实时 TCP 共居演示。
> **后续变更标注（至 `d9ea560`）**：角色、手持工具/节庆道具/雨伞、虫、海产及环境鸟/蝴蝶已改为 3D 体素/程序化建模，仅鱼类与衣物图标保持 2D；`c65c4e6` 删除 `character_validator.gd` 与旧 `M3` 门禁（`lint` 现为 6 项，里程碑基线回归 15 套）；运行代码与配表已移除「晴风」旧名。
> **架构与美学审定**：Gemini 4 Carbon（M8 节庆架构与烟花着色器蓝图）
> **终验签字**：**GPT-6.3 Astra M8 Final Sign-Off v7 — PASS ✅**
> **硬门禁**：Zero-Nintendo-Naming（0 命中）· Zero Tool Durability (`durability_max == 0`) · `MUSEUM_ENABLED = false` / `TURNIPS_ENABLED = false` · `pure_black_px == 0`（`28/28 PNG`，`24,724,160 px`）· Tri-Res Zero Overflow · `IsleSave v7 → v8` 原子迁移与全模块跨校验 · 14 套 Godot 自动化套件 `1,418/1,418 PASS` + SDK `11/11` + AI Demo `8/8` + Contracts Lint `7/7`。

---

### 1. 存档迁移（`v7 → v8`）、全年 9 大节庆与安全守卫
- **`IsleSave.CURRENT_VERSION = 8`**：`register_migration(7, ...)` 严格补齐 `seasonal_events` 模块；`IsleSeasonalEvents` (`facilities/isle_seasonal_events.gd`) 配合 `valley/godot/assets/isle_data/m8_seasonal_events.json` 实现 100% 确定性节庆日历与经济守恒。
- **春节 & 跨年双旗舰 + 7 大经典节庆**：
  1. **晴风迎春灯会（春节，除夕 17:00–00:59 + 初一至初三）**：主理人「福圆」`host_fuyuan`、广场红金迎春灯亭、压岁红包与 2D 暖光手提宫灯（`item_spring_lantern_hand` + `OmniLight3D`）、全岛名册拜年领回礼与「拜年作揖」节庆表情、年货抽签（6 件奖品在 1.2× 商业繁荣条例下严格为 `G` 回流池，杜绝刷钱套利）。
  2. **跨年倒计时（12/31 05:00 → 01/01 00:59）**：麦叔与小葵双主持、广场 LED 倒计时牌与零点 `2027` 礼花盛典、跨年荧光棒（`item_glow_lightstick` + `OmniLight3D`）、举杯干杯与跨年里程碑。
  3. **仲夏花火大会（8 月每周日 19:00–23:59）**：支持从「自制图案工坊」实时编排 12 槽自定义礼花队列；新增 `valley/godot/shaders/fireworks_sky.gdshader`（`glsl-studies` 风格多星芒放射粒子 + 像素图案礼花绽放）。
  4. **樱花祭、钓鱼大会、捕虫大会、秋夜南瓜节、丰收感恩宴、冬夜赠礼节 & 12/25 长袜领奖**：完整支持跨年自动重置、40 格赛事鱼/虫箱多页展示与锁定按钮零信号守卫、丰收宴 4 道菜全完成双奖励独立去向（`0 / 1 / 2` 空槽口袋/信箱精准分流提示）、冬夜/春节全岛完成记录单调 `joined_seq`（同日完成后直接招募与离岛返程招募零误回滚）。
- **防篡改与一致性加固（Astra v1–v7 全部闭环）**：
  - `IsleSeasonalEvents.validate_state()` 与 `claim_dec25_stocking()` 强制校对完成日期（拒绝缺失与 `-1`）、完成年份不得超前时钟高水位、完成序号 `completed_join_seq` 严格受限于 `villagers.next_join_seq`。
  - `IsleVillagers.validate_state(clock_ref, tile_map_ref)` 启用后强制要求 `starter_uchi` 与 `starter_jock` 均存在，对 `villager_house`、`housing_plot`、`plots` 与 `roster.house_cell` 先做严格整数与地图边界解析（拒绝缺键、小数截断与越界），再执行三向双向一致校验。
  - 4 个节庆专属表情（`haunt`/`scare`/`cheers`/`bow_new_year`）标记 `seasonal_locked: true`，普通好感对话严格跳过；`IsleReactionsUi` 支持多页翻页使用已解锁节庆表情。

---

### 2. 2D 程序化始终面向摄像机角色资产管线（`IsleCritterSpriteForge`）
- **核心规范**：所有生物（32 鱼类复用 `ValleyFishGenerator` 轮廓与 5 变体、30 昆虫含双帧振翅、32 海洋生物）以及所有角色随身资产（26 种手持工具与节庆道具、3 款捕获鱼奖杯、全套服饰/帽子/潜水服）统一由 `valley/godot/scripts/isle/world/isle_critter_sprite_forge.gd` 程序化绘制为 `32×32` 清晰像素画（`#422A2D` 1px 暖描边、零纯黑像素），并通过 `resident_sprite3d.gdshader` 始终面向摄像机渲染，与 2.5D 纸片人角色画风 100% 统一。
- **零畸变像素对齐与高精度形态缓存**：`QuadMesh` 固定 `2.0m × 2.0m` 底中心对齐 + `mi.scale` 缩放匹配 Shader 整数纹素网格；纹理缓存键按 `×10000` 量化 `color_shift`、`body_scale_ratio`、`fin_scale_ratio`（精确保留 `0.001` 级个体体型差异）。
- **全链路 6 端贯通**：`IsleItemThumbBaker`（Metal 与 headless 即时生成像素缩略图）、`ValleyPropForge`、`ValleyResidentActor`（手持 2D 道具随步幅摆动 + 宫灯/荧光棒真实暖光 `OmniLight3D`）、`IsleItemModelForge`、`IsleWorldProps`（野外蝴蝶/黄蜂群实时朝向摄像机与振翅）、`IsleInteriorStage`（室内 2D 摆放物与 NPC 实时朝向同步）。

---

### 3. 5 项实机试玩体验修复（UX-1 ~ UX-5）
1. **UX-1 单选项直接交互 + 交易确认守卫**：`IsleKernel._on_world_left_clicked` 对单选项非交易交互（如终端机、工作台、商店/咖啡角正门、拾取、空地寻路）左键直接执行不再弹 1 条气泡菜单；所有多选项交互（`acts.size() >= 2`，含带铲子点击草地 `[走路, 挖坑]`、游泳点击海面 `[游到这里, 潜水]`）及交易类动作（`trade_otter` 送扇贝给浪哲，`confirm_menu: true`）均弹出图标胶囊菜单确认，杜绝误触消费。
2. **UX-2 精确 3D 射线包围盒拾取**：`main_valley_v3.gd:screen_to_sub_vp` 精确按 `upscaler_rect` 映射坐标；室外 `_pick_outdoor_volume_target` 覆盖气球、2.82m 角色、昆虫、全部建筑真实高度（S6/S7 两层住宅 `9.75m`、杂货铺 T2 `8.55m`、裁缝铺 `6.65m`、咖啡角 `6.55m`、村民屋 `6.05m`）与 4.45m 树冠；室内 `IsleInteriorStage.pick_placed_item_hit_by_ray` 递归读取 `mi.mesh.get_aabb()` 合并真实渲染网格包围盒（精准覆盖 4.76m 宽咖啡馆弧形吧台左右两端），并与 `pick_indoor_npc_by_ray` 跨类别按射线深度 `t` 统一最近命中排序，彻底消除 `-28.5°` 俯角点击偏移。
3. **UX-3 室内空间全面扩容与帐篷门框防穿模**：移除 `room_shell_builder.gd` 帐篷门前两块悬空斜插穿模木板并改用低矮平齐松木门槛柱；全面扩容所有室内空间以舒展匹配 2.875m 角色（露营帐篷 `5.4×4.6m → 9.6×7.4m`、住宅 S1 `12.4×9.2m`、S2+ `15.6×11.2m`、侧室 `12.0×9.0m`、二楼/地下室 `15.6×10.4m`、村民屋 `11.6×8.6m`、裁缝铺/咖啡馆 `13.2×9.2m`、杂货铺 T2 `14.8×10.2m`）；`IsleRoomLayout` 新增 `resolve_footprint_wall` + `compute_wall_world_pos` + `reanchor_detached_wall_item` 统一单源墙面判定，旧存档与房屋扩建后的挂墙饰物自动回锚贴墙零悬空。
4. **UX-4 建筑强制南侧正门寻路**：`IsleKernel._find_building_front_door_pos` 统一锁定建筑南侧门前格（`z = bz + bh` 或 `bz + bh + 1`），接入玩家帐篷/房屋、信箱、杂货铺、裁缝铺、咖啡角及全部村民屋，彻底杜绝绕到屋子背面进屋。
5. **UX-5 极克制游戏文案 + 千禧温润高密度排版**：清扫全部 11 个核心 UI 弹窗内的开发型描述与说明墙，图标与物品真实缩略图主导视觉；消除全部 `10px/11px` 小字（全量使用 `>=12px` Zpix 原生像素字号），图案选择按钮全面改用真实图案预览微缩画，节庆弹窗在 `1320×828`、`800×500`、`540×360` 三分辨率零溢出、零重叠、零截字。

---

### 4. 终验与回归账本（GPT-6.3 Astra v7 PASS ✅）
- **全量 14 套 Godot Headless 自动化回归**：**`1,418 / 1,418 PASS (0 FAIL)`**
  - M0 `32/32` · M1 `100/100` · M2 `79/79` · M3 `79/79` · M4 `108/108`
  - M5 Couture `80/80` · Ocean `113/113` · Visitors `220/220`
  - M6 Rating `98/98` · HHA & Concert `117/117`
  - M7 Terraforming `94/94` · Genetics & Farm `56/56` · Gyroids & Café `73/73`
  - **M8 Soak, Events & UX `169/169`**（含 365 日全年度跨年压测、故障注入原子回滚、春节/冬夜双矩阵同日招募+冷读档、严格整数与三向地块校验、丰收宴 0/1/2 空槽双奖励分流真实 UI 反馈、40/40 活动期锁定 CTA 零信号、2D 像素管线与 `1.041` vs `1.042` 锦鲤形态缓存差异、单选项 8 米真实步行打开终端机、多选项与浪哲交易防误触、S6 两层屋顶与咖啡吧台两端射线拾取、旧档帐篷挂钟迁移与多格旋转贴墙）。
- **外部 AI 居民 SDK 与实时 TCP 演示**：
  - `verify_isle_m4_sdk.py`：**`11 / 11 PASS`**
  - `demo_ai_resident_life.py`（含 `celebrate_event` 节庆联动 + AI 声明式创造 3D 物品 + 冷重启一致）：**`8 / 8 PASS`**
- **机械契约总闸 (`lint_valley_contracts.py --with-godot`)**：**`7 / 7 PASS (0 errors)`**
- **Metal Forward+ 实机像素与动态视频验收**：
  - `shots_v5/` 全部 **28 张原图**（覆盖 9 大节庆、三分辨率弹窗、手持暖光 2D 宫灯、扩容帐篷与住宅室内）：独立标准库 PNG 解码 **`24,724,160 px`，`pure_black_px == 0`**。
  - `m8_seasonal_showcase_v5.mp4`：**192 帧（8 秒）** 实机动态视频直接审看通过（±18° 平滑斜看、自定义图案礼花、跨年 2027 零点与手持宫灯均零穿帮零杂窗）。
- **顾问终验签字**：**GPT-6.3 Astra M8 Final Sign-Off v7 — PASS ✅**。


---

## M9

**MaiValley ACNH M9 阶段设计文档 — 归档精品资产全量融合、实时穿搭烘焙、室内外 3D 软装工坊、动态自然着色器与掌机触感精修**

> **定位**：在 M0–M8 完整动森玩法闭环与 AI-Native 双模底座之上，系统性盘点并全量接回 `archive/custom-gameplay-stage8`（`306f9b1`）与 `archive/mai-valley-v1-prototype` 中已高水准打磨的原生工艺系统——实现**唯一初始形象「麦麦」与 28 键「角色自定义」及实时穿搭/自制图案衫/4 顶节庆帽全姿态像素烘焙**、**实时 3D 海港栈桥与水上飞机登岛船票实景**、**海岸 `4×4` 斜坡湿沙与双层 Voronoi 涌浪过渡 + 扇形自然崖边**、**全游戏 UI 解释/注释废话清零与圆角按钮原生着色 + 咖啡角堂食/外带各 4 款独立 3D 杯具 + 全局货币剥离动森词统一为 `G`**、**三面墙可交互 `ValleyCurtains` 布艺窗帘与动态窗格日光/浮尘（彻底修复室外日光泄漏）**、**室内外统一 3D 幽灵预览与桌面叠放软装工坊**、**跟随镜头的 `weather_particle.gdshader` 雨雪落叶着色器与水面涟漪/2D 像素飞鸟蜻蜓三花猫生态**、**每日晨报双栏剪报、活态生物图鉴剪影与呼吸动画、拍立得快门相册软木板、系统设置与 AI 网关控制台**，以及全套千禧实体键帽悬停/按压微动效与材质脚步声效。
> **后续变更标注（至 `d9ea560`）**：`c65c4e6` 删除 `isle_cafe_modal.gd` 与 `character_validator.gd`，并移除旧 `M3` 门禁（`lint` 现为 6 项，里程碑基线回归 15 套）；角色工坊已演进为 3D 体素工作室 `valley_character_studio.gd`（4 页签、8 朝向、6 姿势、8 图层手绘）；掌机 `APPS` 增至 15 项（`guide` 未解锁）；`cooking_recipes` 现为 22 道；护照册已于 `591dc28` 重做为双生态皮面册与实时 3D 证件照；运行代码与配表已移除「晴风」旧名。
> **执行与终审**：Gemini 4 Carbon（总控编排与像素精修）+ **Gemini 4 Neon (XHigh)**（考古审计、4 轨并行实现、245 项无头验收套件、实机多分辨率与动态 `.mp4` 捕获、只读终审）
> **硬门禁**：Zero-Nintendo-Naming & Zero-ACNH-Currency-Term（统一为 `G`，0 命中）· Zero Tool Durability (`durability_max == 0`) · `pure_black_px == 0` · Tri-Res Zero Overflow (`1320×828` / `800×500` / `540×360`) · `v1..v8` 旧档无损向后兼容 · 16 套 Godot 无头回归 **`1,667/1,667 PASS`** + SDK `11/11` + AI Demo `8/8` + Contracts Lint `7/7`。

---

### 1. 唯一初始形象「麦麦」、28 键「角色自定义」工作室、实时穿搭/节庆帽/图案衫全姿态烘焙与海票登岛流
- **剥离开发演示角色 + 28 键角色自定义 (`ValleyCharacterStudio`) 全链路接通**：
  - 彻底移除早期开发演示用的 3 套测试预设角色，正式游戏仅保留唯一橙发初始形象**「麦麦」**（`clover`），玩家可在登岛船票、衣柜或室内外梳妆镜中点击**「角色自定义」**打开 `ValleyCharacterStudio` 自由定制专属外观。
  - `IsleOnboarding` 持久化可选 `player_recipe`（28 键完整配方，经 `ValleyCharacterMaker.read_recipe` 严格校验与净化）、`birth_month`、`birth_day`（按每月真实天数 `29/30/31` 严格校验，兼容 `v1..v8` 旧档自动回退，零迁移锁档）。
  - **实时 3D 海港栈桥与水上飞机登岛船票实景 (`IsleOnboardingUi` + `IsleWorldProps` + `IsleKernel`)**：撤除早期纯色矩形 2D 背景板，将暖奶油双栏「登岛船票」直接叠加在实时运转的 3D 南岸海港闸楼（风向标、暖灯、绣球花丛、候船长椅）、立体木纹栈桥与铜帽桩柱、救生圈立柱、随风飘动的条纹风向袋、海面摇曳双浮筒水上飞机（螺旋桨旋转与实时扩散水波纹）、远海航标浮标以及自然斜滩涌浪微缩实景之上；在半球选择页支持实时切换南北半球 3D 季节光影与地貌预览。
- **自然斜坡湿沙海岸线、双层涌浪白沫与扇形自然崖边 (`IsleTerrainChunks` + `acnh_water.gdshader` + `meadow_grass.gdshader`)**：
  - 海岸沙滩（`Ground.BEACH`）采用 `4×4` 细分斜坡前滩与水下延伸沙裙，消除笔直生硬的垂直暗色挡墙与草沙割裂边（`tilesConnectFlush` 沙滩/礁岸/木栈桥与水面无缝衔接）；结合世界坐标有机波形高度场与向内覆叠的水体涌浪带，由 3D 深度缓冲自然裁出蜿蜒起伏的潮线，呈现「干暖金沙 → 潮润琥珀沙 → 湿沙天光反射与退潮沫迹 → 浅滩清透碧水 → 双层滚动 Voronoi 浪花白沫」的层次过渡；全岛高崖草檐同步升级为确定性世界坐标扇形自然轮廓。
- **全游戏 UI 解释副标题与注释废话彻底清零、圆角键帽原生着色、咖啡角 4 款独立杯具与货币去动森化 (`G`)**：
  - 全量清理 26+ 个 UI 面板（登岛船票、双屏手机、服务处、居家/仓库/评鉴、终端机、杂货铺、手作/料理、图案工坊、航空港、护照、地图、里程、咖啡角、季节庆典、信箱/晨报、访客、伙伴名录、赠礼、衣坊/衣柜、相册、图鉴、音乐会、设置、口袋与角色自定义）中的解释性副标题、操作提示行与机制注释废话，只保留图标、真实 3D 缩略图、核心名称、数值价格与 2–4 字干练按钮词，并重平衡三端留白与光学居中。
  - 新增 `IsleMillenniumTheme.draw_tinted_keycap` 原生圆角按钮着色与圆角插槽内胆，消除手机 14 应用图标与选中格直角底色刺出圆角边框的问题；统一调优服务处、音乐会、伙伴名录、航空港、地图、里程、赠礼等弹窗顶部分隔槽线与页签/内容屏的呼吸间距。
  - 为潮音咖啡角 4 款堂食（深烘青瓷浓缩杯组、海盐燕麦三层拿铁高杯、晴风蜜柑琥珀手冲壶杯、蔗香奶油肉桂陶杯）与 4 款外带饮品分别锻造独立 3D 模型并预烘焙 `48×48` 缩略图，同步将 `IsleCafeModal` 收紧至匀称紧凑比例，彻底消除卡片大块空白。
  - 全游戏货币单位由动森专有词剥离并统一为 **`G`**（含 `G 钱袋`、`金币兑换券`、`金币石`、`商业繁荣条例`），同步写入 `lint_valley_contracts.py` 机械门禁防止回退。
- **实时衣橱穿搭 + 4 顶 M8 节庆帽 + 自制像素衫合成 (`IsleCloset.bake_live_player_record`)**：
  - 修复 `IsleCloset.from_dict()` 末尾误重置 `bootstrapped = false` 导致读档后重复塞入初始衣物的缺陷；修复 `_build_chest_pixel_overlay` 墨水坐标字典格式与 `ValleyCharacterMaker.POSES` 全朝向键名对齐，并将 `#000000` 自动抬升至暖墨 `#231918`。
  - `ValleyCharacterWardrobe` 与 `ValleyCharacterClothes` 原生扩展 4 顶节庆帽像素绘制（`bopper_star` 星芒发箍、`bopper_heart` 爱心发箍、`nye_silk_top` 跨年丝绒礼帽、`lion_dance_hood` 迎春醒狮头套），支持 7 朝向 + 眨眼帧实时烘焙并同步刷新 3D 玩家角色、`IslePassportModal` 护照立绘（含居中精排生日/特产/半球/资产四卡）与 `IsleNookPhone` 顶屏头像；`IsleTailorModal` 衣柜页支持一键卸下当前部位并实时预览立绘。

---

### 2. 拍立得取景工作室升级与软木板纪念相册 (`IsleCameraMode` + `IslePhotoAlbumModal`)
- **自由构图与非破坏性光影预览**：
  - 进入 `IsleCameraMode` 时启用 `player_controller.camera_framing_only = true`，保留 `WASD`/中键平移、右键 `±18°` 左右斜看与滚轮焦段构图，同时屏蔽地面误点击移动。
  - 支持胶片滤镜、5 档非破坏性 3D 太阳时刻预览（支持点击顶栏或 `F3` 快捷键切换，仅驱动 `set_solar_hour` 与大气着色器预览，绝不篡改 `IsleClock` 权威时间，退出相机立即恢复实时时刻）与「看镜头」集体表情摆拍联动。
- **快门落盘与软木板相册 (`IslePhotoAlbumModal`)**：
  - 按下快门生成拍立得显影相纸（左下 `-2.4°` 倾斜冲印动效）并同步落盘 `user://isles/photos/*.png` + 本地时刻 `.json` 元数据侧车；通过手机第 13 应用「岛屿相册」打开 3×2 软木板拍立得画廊，支持灯箱放大查看、纪念邮戳与连同侧车的安全删除。

---

### 3. 交互窗帘、日光泄漏根治、`.glb`/UGC 锻造升级、室内外 3D 软装工坊与鲜活岛民
- **日光泄漏根治与三面墙可交互 `ValleyCurtains`**：
  - 修复 `ValleyCatalog.clear_indoor_daylight_field()` 未清理 `_mat_pool` 与 `_mat_entries` 导致离开房屋后室外家具残留室内窗光的缺陷。
  - `IsleInteriorStage` 在后/左/右三面墙全量挂载 `ValleyCurtains` 布艺窗帘与逐窗柔光 `OmniLight3D`，状态持久化于 `IsleHome.rooms[room_id]["window_curtains"]`；支持直接点击窗户开关窗帘（参与跨类别最近射线深度 `t` 排序），实时联动 `curtain_open/close` 音效、斜射阳光光束、地板窗格光斑与室内白昼阳光浮尘；S6/S7 主厅新增真实可交互 2F 木楼梯。
- **`.glb` / `UgcProceduralAssetBuilder` 模型锻造与微特效 (`IsleItemModelForge`)**：
  - 优先复用 `block_catalog.json` `.glb` 调色板网格与 `UgcProceduralAssetBuilder` 多材质声明式模型；地毯铺设为扁平地面织物（不再被包进厚木底座）；16 道热菜与热饮家具自动挂载袅袅上升蒸汽微粒子；已捕获鱼类摆放展示为清透水箱内嵌 `IsleCritterSpriteForge` 2D 面向摄像机像素鱼。
- **室内拖拽/撤销升级 + 室外 3D 软装工作台 (`IsleInteriorDecorUi` + `IsleOutdoorDecorUi`)**：
  - 室内移动/收起桌子时**原子联动搬运或收起桌面全部叠放 `surface` 摆件**（背包/仓库容量不足时整单拒绝回滚，绝不丢物）；新增 `Ctrl/Cmd+Z` / `Y` 历史栈与左键按住直接拖拽已摆放家具。
  - 新增室外 `IsleOutdoorDecorUi`（口袋家具主推「3D 选位摆放」同时保留「原地摆放」兼容无头脚本，点击室外已摆家具支持「3D 挪位/旋转」），带 3D 半透明绿/珊瑚红合法性幽灵网格、`R` 旋转、`Esc`/右键取消，严格拦截离岛模式、玩家/NPC 站位重叠与建筑禁区，落位后增量刷新 `IsleTileNav.patch_acre`、`IsleSeaField.rebuild`（近岸判定）与 `IsleTerrainChunks.patch_grid_data_halo`（单次地形/占地刷新 `<20ms`）。
- **鲜活岛民日常 (`IsleVillagerAutonomy`)**：
  - 雨天户外散步自动撑起青色油纸伞（进屋或转晴自动收伞）；`18:30–05:30` 夜间漫步自动手提暖光小灯笼（含柔和 `OmniLight3D`，严格避让外部 AI Agent `control_gen` 接管态）；广场/户外长椅靠近自动落座休息，并周期触发浇花、读书、喝茶、赏鱼与晨练微动作。

---

### 4. 镜头跟随天气着色器、水面涟漪、2D 像素野生动物与材质脚步声效
- **镜头跟随天气粒子 (`weather_particle.gdshader` + `ValleyWeatherSystem`)**：
  - 新增 `uniform vec3 focus_origin` 与 `fract()` 环绕窗口（`±22m × ±16m`），`IsleKernel` 每帧将室外相机焦点同步至雨丝、雪花、落叶、花瓣与地面雨滴涟漪（远离 `(0,0)` 的全岛任意角落均满屏均匀包裹，同时在 `(0,0,0)` 完全兼容旧场景与室内居中浮尘）。
- **水面交互波纹与河海锚点 (`IsleTerrainChunks`)**：
  - 抛竿、鱼儿试探/咬钩、涉水上下岸与点击水面均实时向 `water.gdshader` 注入 `push_water_ripple` 扩散波纹；提取河道、池塘与海岸线世界锚点驱动环境蜻蜓、蝴蝶与林鸟栖息巡游。
- **全 2D 面向摄像机像素生态 (`ValleyFauna` + `IsleCritterSpriteForge` + `ValleyNature`)**：
  - 将环境蝴蝶、水黾/蜻蜓、3 种林间鸣禽（知更鸟/蓝鸟/麻雀，双帧栖息与展翅）及午后广场酣睡三花猫全部升级为 `IsleCritterSpriteForge` `32×32` 暖描边 2D 像素纸片（零纯黑、始终朝向摄像机），配合夜间 18 盏 `firefly.gdshader` 呼吸萤火虫、冷天屋顶石烟囱炊烟与四季昼夜白噪音环境混音。
- **材质脚步声与克制 UI 音效 (`ValleyResidentActor` + `ValleyToyboxSfx` + `ValleyPocketUiTheme`)**：
  - 角色行走步幅锁点自动按脚下地形播放草地、沙滩、木桥、石砖、雪地或水花轻柔脚步声；补齐 `shutter_click`、`curtain_open/close`、`newspaper_rustle`、`wardrobe_zip` 与 `80ms` 节流防刷屏 UI 触感音效。

---

### 5. 晴风晨报、活态生物图鉴、14 应用掌机、设置/AI 网关台与触感 UI 精修
- **晴风晨报 (`IsleMailboxModal` 双页签)**：保留默认 `收件箱` 页签（修复一键全领单数 `attachment` 字段投递），新增 `晴风晨报` 剪报页（虚线裁切线、今日与**明日确定性天气预报**、到访访客/节庆焦点、今日杂货铺精选缩略图与 `2×` 高价收购提示；`540×360` 紧凑顶栏采用 `[✉ 1]` / `[🎁 1]` 图标数字胶囊零截断）。
- **活态生物图鉴 (`IsleCritterpediaModal`)**：未捕获条目显示物种专属暖棕像素剪影与出没月份/时段提示，已捕获条目在详情屏内播放双帧振翅/游弋微动画与首次捕获纪要。
- **14 应用掌机与系统设置/AI 网关控制台 (`IsleNookPhone` + `IsleSettingsModal`)**：掌机扩展至 14 款应用（新增「海岛相册」与「系统设置」，顶屏集成实时穿搭头像与晴/雨/雪/夜天象）；`IsleSettingsModal` 提供自然环境/生活音效四档独立调节、画质切换，以及安全的**伙伴网关控制台**（实时端口 `19780` 监听态、伙伴选择、掩码令牌展示、一键签发复制令牌至剪贴板与吊销令牌）；HUD 左上设置键升级为标准双色 `sliders` 图标，左下时钟实时联动雨天 `rain` 图标。
- **全套像素排版光学居中、留白与千禧键帽触感 (`IsleMillenniumTheme` + `IsleMotion`)**：新增 `M.text_baseline_y` 汉字墨迹 `0px` 光学垂直居中公式，修复 `draw_badge_pill` 默认光学居中与 `6px` 图文间距，消除同排选中按钮误下沉 `2px` 错位，全面放宽卡片分割线与圆角胶囊内边距；全套弹窗接入 `KeycapState` 悬停高亮、手型光标与按压下沉反馈。

---

### 6. 验证与实机视觉账本（全绿闭环 ✅）
- **16 套 Godot Headless 自动化回归套件**：**`1,667 / 1,667 PASS (0 FAIL)`**
  - `character_validator` `4/4` · M0 `32/32` · M1 `100/100` · M2 `79/79` · M3 `79/79` · M4 `108/108`
  - M5 Couture `80/80` · Ocean `113/113` · Visitors `220/220`
  - M6 Rating `98/98` · HHA & Concert `117/117`
  - M7 Terraforming `94/94` (`<20ms` 增量重建) · Genetics & Farm `56/56` · Gyroids & Café `73/73`
  - M8 Soak, Events & UX `169/169`
  - **M9 Archive Heritage Polish `245/245`**（`valley/godot/tools/isle_m9_heritage_polish_check.gd`，全量覆盖实时穿搭/节庆帽/图案衫烘焙、唯一初始形象「麦麦」与 28 键「角色自定义」及实时 3D 海港登岛船票、相机自由构图与非破坏光影预览、快门侧车与软木板相册、跟随镜头天气着色器/水波纹/2D 野生动物/脚步声、三面墙窗帘与日光泄漏清理、桌面叠放原子移动/收起、室外 3D 软装工坊、晨报明日预报与信箱一键全领、活态图鉴、14 应用掌机与设置网关台，以及 `1320×828` / `800×500` / `540×360` 三分辨率零溢出审计）。
- **外部 AI 居民 SDK 与实时 TCP 演示**：`verify_isle_m4_sdk.py` **`11/11 PASS`** · `demo_ai_resident_life.py` **`8/8 PASS`**。
- **机械契约总门禁 (`lint_valley_contracts.py --with-godot`)**：**`7 / 7 PASS (0 errors)`**。
- **macOS Metal 4.0 Forward+ 20 镜多分辨率实机图 + 180 帧动态 `.mp4` 视频**：
  - 20 张实机截图（`01..20.png`，覆盖 `1320×828`、`800×500`、`540×360`）+ 18 张视频抽检帧共 **`39,042,400` 像素，`pure_black_px == 0`**，逐张人工审看零裁切、零穿模、零重叠。
  - `m9_heritage_reel.mp4`（`1320×828 @ 30fps`，180 帧 6 秒：暮色河岸 `.glb` 木桥与 2D 飞鸟水波 → 室内热菜蒸汽与闭合 `ValleyCurtains` 暖灯切换 → 星夜萤火虫提灯漫步与拍立得快门冲印）。
