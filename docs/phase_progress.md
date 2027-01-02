# MaiValley · 实现进度与验收账本

> **当前基线**：`valley` 1.0 主线（`2026-12-31`）—— **`IsleSave v9`（`34` 持久化模块 + `5` 临时模块）** · **`MODAL_DEFS == 34`** · **`APPS == 16`** · **`lint_valley_contracts.py` `7/7` 机械契约全绿** · **`116 / 116` 套 Godot 专项回归全通** · **桌面 `Forward+` 与桌面/网页 `gl_compatibility`（WebGL2）双渲染器明度等价且 `pure_black_px == 0`**。  
> 现行玩法规则见 [maivalley-gameplay.md](maivalley-gameplay.md)；视觉与交互基线见 [aesthetic-foundation.md](aesthetic-foundation.md)；三大项目工程技能见 [design-principles](../.agents/skills/design-principles/SKILL.md)、[project-goals](../.agents/skills/project-goals/SKILL.md) 与 [empirical-research](../.agents/skills/empirical-research/SKILL.md)；待补录多机基准与远期议题见 [TODO.md](TODO.md)。2026-12-20 至 2026-12-29 的分轮审查修复与逐提交流水已归档至 [archive/pre-v1-changelog-2026-12.md](archive/pre-v1-changelog-2026-12.md)。

---

## 全局配表、资产与代码规模总账（2026-12-30 实测）

| 维度 | 现行真实定容与规模 |
| --- | --- |
| **存档与 UI 定容** | `IsleSave v9`：`34` 持久化模块 + `5` 临时模块（固定 `slot_1..slot_3`，满槽导入返 `slots_full`）；`IsleUiRoot.MODAL_DEFS = 34`（外加独立懒加载 `character_studio` 与 `_tabletop_modal`，非模态 `IsleHarborOverlay` 不占槽）；`IsleNookPhone.APPS = 16`（`8 + 8`，第 2 页含 `专注` 与 `桌宠`，底栏仅居中 `聊天`） |
| **核心数据表（`16` JSON）** | `items_core` **`201` 项**（含 **`18` 件零耐久工具**，`durability_max == 0`，梯子与弹弓已退役）· `recipes_diy` **`81` 条**（含初始 `diy_wardrobe` / `diy_vanity_mirror_desk` / 基础桥坡）· 搭档小屋 **`236` 种 SKU**（`58` 展位 / `40` 实体陈列 / `200` 仓容 / 每日 `24` 船位）· `clothing_m5` **`120` 件服饰**（9 色染，120 件全独立无复用 3D 廓形/镜饰，含 39 款扩展造型）+ **`23` 款模块化 3D 发型部件**（15 发色，`VoxelPaintBook v9`）· 鱼 `36`（2D `24..56px`）/ 虫 `38` / 海产 `32`（非鱼全 3D `ArrayMesh`）· 经典食谱 `32` 道 + 自由创菜 `pc1|`（私房谱 `<= 48`）· 作物 `6` / 花种 `8` / 陶俑 `9` 族 / 节庆 `9` 项 · `nook_miles` v3（`6 / 28 / 23`，`MILES_CATALOG` **`21` 项**全 `0 G`） |
| **音频与示范资产** | `assets/ambience/` **`35` 条**互质零接缝 Ogg 自然音景（`3.12 MiB`，风声 `<200 Hz` 能量 `~2.3%`，晴/雪夜零常驻风噪）· `assets/footsteps/` **`15` 组**无损 Zstd-19 `.fstep`（`2.234 MiB`，`-46.54%`，冷首步 `< 0.75 ms`）· `assets/interactions/` **`41` 条** PCM16 WAV（23 世界拟音 + 18 UI 音效）+ `12` 条前端 + `5` 组开机声 + `play_slider_tick` 音高刻度声 · `assets/music/` `3` 首环境 + `12` 首黑胶 `.mid`（`48,004 B`）· `starter_tidebridge.json` 内置示范桌游盒 · 预烘静态缩略图 **`58` 枚**；双层像素图标 `ICONS_20 = 84` / `ICONS_12 = 163` / `ICON_DUOTONE = 167` |
| **代码与测试规模** | `godot/` 共 **`415` 个 `.gd`**（`scripts/` **`283`** 个：顶层 `46`、`scripts/isle/` `227` 含 `tabletop/` `5`、`voxel_character/` `10`；`godot/tools/` **`132`** 个：含 **`110` 套 `isle_*_check.gd` + `7` 套专项/压测检查 = `117` 套全接入 `build_all.sh --full`**）· `harbor-worker/` Cloudflare Workers + SQLite DO 房间服（**`8` 测试文件 / `79` 项测试**） |

---

## 1.0 视觉规范、性能与高可用收口（2026-12-30）

- **美学规范、结构反 Slop 与双层像素图标**：通过 [aesthetic-foundation.md](aesthetic-foundation.md) 锁定千禧三材质（`#EDE4D3` / `#F5EFE0` / `#FCF9F1`）、逻辑 `uipx` 四档画布（`660×414..440×276 uipx`）、同心阶梯圆角（`4→3→2→1 uipx`）、唯一品牌标识 **`MaiValley`** 与双层像素图标（清零 `12→24` 粗块 Mixel、原生未换肤控件、`StyleBoxFlat` 与系统 `tooltip_text`）。移除静息/离线冗余状态胶囊（如海港离线态不显示 `海港 · 单人漫步`），海港发言栏默认收折为紧凑 `[发言]` 键或按 `Enter` 开启（`Esc`/点世界即收起归还 `WASD` 镜头焦点），同维多档选项收敛为单键循环 Toggle 或可拖动 Slider（单次拖拽松手仅记 `1` 步 Undo）；完整守护 `IsleTitleScreen` 千禧显示器 `2.90 s` 冷启动 → 无框 `222×51` 字标 + 3D 栖息知更鸟 `IsleTitlePerchRobin` → 焦点槽真值同步码头 → 3 槽金手指卡带选档仪式；全仓文档与界面清零第三方作品/主机/厂商比附字眼。
- **建筑阁楼「透视屋顶」、单击直入与双渲染器等价**：`OutdoorBuildingBuilder` 将 7 类坡顶/穹顶与烟囱归入 `BuildingRoofGroup`（保留 `flat_parapet` 可行走天台底座），开启「透视屋顶」（`U` 键或步入自砌封顶空间）后显露 **`0.18 m` 深木圈梁 + 下沉暖橡木阁楼封板**，`IsleVoxelBlocks` 对切面下 1m 墙顶补齐 `+Y` 实心封口面；7 类非自家建筑与他户住宅统一支持**左键单击直入正南前门**（右键呼出 `进入 / 街坊风貌改造`）；退役树木「定格树形 / 恢复生长」开关（保持 4 阶每日自然生长）；主世界与全部 5 大嵌入式 `own_world_3d` 舞台（含亮暖奶油 `#F2ECE0` 料理转盘）严格按 `RenderingServer.get_current_rendering_method()` 执行 `gl_compatibility` 环境光补偿（`0.05× / 0.08× / 1.08×`），室外 `toon_palette_opaque.gdshader` 与 `toon_palette.gdshader` 1:1 同步，48 帧 Metal 双渲染器 + 13 帧 Chrome WebGL2 实测 `pure_black_px == 0`、日间与工坊 `|ΔLuma| <= 2.63`。
- **热点性能、高可用（HA-1..HA-8）与减压收口（ZP-1..ZP-3）**：27 个全屏不透明弹窗调用 `set_modal_3d_paused(true)` 冻结后台主 3D 视口（削减 `-99.2%..-99.7%` 背景三角面），前台漫游保持稳定 `60 FPS`（无 `0.16s` 跳帧冻结，失焦 `30 FPS`，桌宠静置 `12 FPS`）；小地图闪烁拆入独立 `MinimapPingLayer` 实现静止 HUD `0/s` 全属性脏检重绘；海港旅人朝向同步提速 `1,403×`（`0.01 ms`）、小地图局部补丁 `88.7×`（`0.18 ms`）、地形局部补丁 `11–30×`、湖区/海港远景林木三区合批削减 `-97.4% / -96.7%` 图元、《潮桥湾》3D 棋盘 `MultiMesh` `198 → 17` 节点；全仓 21 份脚本只读路径改为 `_has_live_interior_stage()` / `_interior_stage` 清零 `116` 处惰性建房泄漏；补齐鱼竿远水自动走岸、烹饪满包自动入冰箱/家仓、15s 敲石窗口与 12 格掉落净空，以及 `.agents/skills/` 三份项目技能固化。
- **验证**：`lint_valley_contracts.py --with-godot`（`7/7`）、`isle_v1_ha_cozy_polish_check.gd`、`isle_ui_text_truncation_check.gd`（`170/170`）、`isle_thumb_cache_check.gd`、`isle_perf_smoke_check.gd`（`22/22`）、`web_shell_check.cjs`。

---

## 实时串门 V1–V4

原始批次规格见归档 [archive/homestead-visiting-spec.md](archive/homestead-visiting-spec.md)，权威通信协议见 [harbor-worker/README.md](../harbor-worker/README.md#homestead-wire-v1)。

- **会话架构与多角色出行**：客户端由 `IsleHomeVisit` 协调迎客（`HOST_HOME`）与做客（`VISIT_HOME`），`IsleHomeSnapshot` 生成严格白名单公开分片（根清单 `< 2,048 B`，地形 RLE + Acre 分带 `<= 24 KB` Blob，发布前经 `POST /blobs/missing` 每批 `<= 60` 哈希探测、`<= 4` 并发上传、`45s` 共享期限；`177/177` 隐私审计确保私钥、档案、仓库、冰箱、信箱与钱包零字节外泄；次宅仅导出 4 项公开外观字段），`IsleGuestScene` 隔离 `guest://` 临时地图与主岛 `write_fence`，`IsleHomeOps` 按 `owner_cid` 原子结算。共用永久 `harbor_pass`（`1,500` 印记，仅限玩家手动触发），单房最多接待 `8` 位访客（任意可控居民可作为 `traveling_cid` 出行，留守居民继续本岛生活；房主 `starter_uchi` 按 `4 Hz` 同步且不占客席，房主断线享 `50s` 保位重连）。
- **双时钟隔离、单客三档权限与共装归属**：做客仅借用房主时钟渲染与刷新潜海/天象，跨时区或跨 `05:00` 绝不改写访客本岛日历与当日捕获键（异地捕捞带 `visit:` 作用域前缀）。`IslePassportModal` 按 `fp_id` 切换并记忆 `默认 / 协助 / 完全` 三档权限（协助档持高阶斧亦强制非砍伐结算，绝不伐倒房主树）；共装执行**「屋主可删可挪全场入屋主仓，访客仅可收回本人 `placed_by_fp` 所摆回本人包（屋主零增减），含屋主物件/锁定物/活跃桌游的承载桌组跨区双向完整旋转矩形四入口全拦截」**，访客异步装修持 `req_id` 与 `_guest_selection_gen` 世代锁。
- **跨岛商业、限玩盒隔离与崩溃对账**：搭档小屋一楼开放跨岛买衣（直入访客 `IsleCloset`）、家具/杂货实体孤品 `tx_id` 两阶段预扣核销（买走即空架）与前厅收购（享房主条例加成，严格拦截 `harbor_gift` `0 G` 赠礼，隐藏房主专属订购/进货页）；场上或赠礼 `play_only` 桌游盒公开哈希仅指向剥离源的渲染视图（原哈希公开 CAS 恒 `404`，可执行规则仅私传 `RoomDO` 或唯一领礼回执）；广场 `furn_bulletin_board` 以公告栏模式打开 `IsleMailboxModal`（仅 `每日晨报 + 家园留言` 32 条滑窗，物理隐藏私密收件箱）；Web 端等 `IDBFS` 落盘后再发回执，双端 `SIGKILL` 强杀重启零丢物零重退。
- **验证**：`isle_home_visit_{session,snapshot_privacy,permissions,commerce_bulletin}_check.gd`（`47 / 177 / 250 / 134`）、`verify_home_visit_multiplayer_e2e.py`、`verify_home_visit_web.py`、`harbor-worker` `npm test`（`79/79`）。

---

## 家园营造

原始批次规格见归档 [archive/island-building-spec.md](archive/island-building-spec.md)。保持 `IsleSave v9` 顶层模块零新增，`MODAL_DEFS == 34`，`APPS == 16`。

- **432 组地貌矩阵、成片宅地保底与 60 天防搁浅刷新**：`112×96` 格（`2.0 m`/格，`L0..L3` 层高 `1.32 m`），海岛与湖区各 `6` 套模板 × `4` 档陆地占比（`mini 24..30%` / `small 38..45%` / `medium 56..64%` / `large 72..78%`）× `3` 档山势 × `3` 档水系（多种子 `1,296/1,296` 首日可达，`IsleGenerationBudget` 覆盖全水系/桥位后处理且支持中途 `cancel()`）。常规湖区采用月牙形湖湾岸线、双格沿湖泥土路、两块 `8×8`（群岛 `5×6`）临水无遮挡宅地与屋后 `16×12` 谷地草甸，「月湾湖」保留南伸半岛格局，「千岛松汀」采用非对称松洲群岛；海岛雕琢岩岬沙湾与顺直衔接栈桥的椰林入村路。跨日配额刷新（漂流瓶、贝壳、湖区 `13` 配额山货）锚定受保护不可摆物的渡口格，自动将失联搁浅物（`stranded`）原位迁回可达格，杜绝广场摆家具或长档不可达残留锁死刷新。
- **自由镜头耗材施工、家具化桥坡与室外桌面/栅栏**：按 `B` 开启营造底栏（`V` 键切 `-75.0°` 微倾垂直俯视，进出室内自动复位），自由镜头直刷/拖拽按笔锁层，保留 `64` 笔事务级 Undo/Redo；造陆与匠造砖石木路自动按「口袋未锁 → 家仓未锁」联扣（排除手持/锁定/`harbor_gift`/`0 G` 物，擦除匠造路返材，主动挖天然地貌不返材防刷钱，水陆拓扑变更当帧热刷水深浪花与 `IsleSeaField`，撑杆支持跨 `1..4` 格内河与群岛海峡）。`5` 款独立 3D 桥梁与 `4` 款坡道（各限 `16` 座，桥跨纯水面 `2..5` 格，旧档募捐工程自动退款并迁移为可挪可收家具）、`7` 款四邻自动拼接围栏 + `2` 款感应/插销栅栏门、`10` 款严守 `-28.5°` 面南舞台与双柱穿行拱门（`<= 1.5 m`）的庭院景观件、户外餐桌/摊台 `1..4` 子槽位承物联动搬运、`L` 键锁定花木防蔓延与 `0` 体力敲石防误碎均已闭环。
- **多户个人庭院与 30 秒持久撤销草案**：`IslePersonalYard.derive(tm, homes_store)` 按各住宅占地动态派生庭院（相邻多宅按最近正门曼哈顿距离切分，迁屋默认连同庭院原子平移，冲突物入暂存箱）；Agent 仅限在本人有效庭院布置未锁定软装或提交 `<= 24` 件 `propose_yard_layout` 草案；工作台物理分离 `退出预览` 与 `放弃草案`，放弃立即生效并在 `landmarks["yard_drafts_dismissed"]` 提供固定 **`30 s`** 跨重开持久撤销；家园地图渲染桥坡/庭院/区块线并支持点击跳镜。
- **验证**：`isle_archipelago_reclamation_check.gd`（加 `-- --matrix` 跑 432 组）、`isle_craftable_bridge_incline_check.gd`、`isle_outdoor_landscaping_craft_check.gd`、`isle_personal_yard_co_build_check.gd`、`isle_terraform_stock_check.gd`。

---

## 双人居住地的第一天

- **千禧显示器开机、主界面与码头实时入住**：冷启动经 `2.90 s` 千禧显示器自检与扫描线显影进入实时 3D 港湾主界面（`IsleTitleScreen`，无框 `MaiValley` 像素字标挂载按需渲染的实时 3D 知更鸟 `IsleTitlePerchRobin`；码头背景与当前焦点卡带槽真值同步，空槽回默认北半球 `0` 居民，有档展示全体常驻居民）。新建家园镜头平滑推向码头衔接 `IsleOnboardingUi`（Step 0/1/4 复用实时 3D 试衣舞台 `IsleVoxelFittingStage`），选定海岛/湖区参数、家园名（`<=12` 字）、主角名（`<=10` 字，唯一初始预设「麦麦」）与搭档名（`<=12` 字，默认「搭档」，7 款预设或自定义）后零移居债登岸，一次性交付帐篷包、行军床、露营灯与搭档小屋选址包，并由搭档以自然口吻询问是否先带主角顺着小路走一走（`IslePartnerStroll`，纯运行时协调器，零新增存档模块；可当场跳过，后续随时可在搭档交谈菜单点「带我四处走走」重走，室内发起自动一同出门，途中随时可点「先逛到这儿吧」交还自主日程；全程以搭档头顶内嵌像素键帽的 `IsleWorldBubbleOverlay` 发言气泡 + 顶栏 `IsleHud` 单行键帽轻提示驱动小径跟走、本土果树摇果拾取、广场木工台首件工具制作〔首次缺树枝由 `landmarks["partner_stroll_twig_topup_done"]` 一次性当面补齐防刷〕、无南向树冠遮挡的水岸试竿及安家/已安家分流收尾，未接入过 Agent 时收尾附带可选的 Coding Agent 体验邀请，支持经 `IsleAgentHandoff` 一键复制自包含接入说明发给自己的 Agent 自动连入）。
- **整块地基可视选址与原地升级兼容**：帐篷、搭档小屋（广场中央 `2×2` 收束宽 `3.76m` 或草地 `3×3`）与后续迁屋共用鼠标选址（同格按下并松开且地基四角完整在屏内才落位，移出窗口/失焦/缩放即清预览保选址包），且所有合法扎营地块 `100%` 兼容后续原地升级住宅；双选址完成前口袋亮提示灯、点击码头温和引导先选好址再远行。
- **验证**：`isle_title_screen_check.gd`、`isle_onboarding_3d_preview_check.gd`、`isle_m1_arrival_check.gd`、`isle_partner_stroll_check.gd`。

---

## 双人居住地的日常

- **多角色独立操控、多建筑与全家园共享仓储（`IsleSave v9`）**：改造档案见 [archive/multi-resident-plan.md](archive/multi-resident-plan.md)。全岛支持 `1..8` 位对等常驻居民（`IsleResidentsStore`）与 `1..32` 栋可建建筑（`IsleHomesStore.MAX_PLAYER_HOMES = 32`，建筑数量与居民人数解耦，支持任意可操控居民建造与管理 `0` 人入住的空置建筑）：统一 `IsleResidentMover` 逐帧运动栈，五元绑定（`controlled_cid` / `view_cid` / `pet_resident_id` / `bound_resident_id` / `traveling_cid`）完全解耦；每人拥有独立钱包、口袋、衣柜（支持整套穿搭锁与单部位锁 `outfit_locked` / `locked_slots`）、工具环、体力睡眠、ACP 鉴权令牌与 `<= 8,192` 字 Markdown 档案；储物柜与冰箱升级为**全家园共享视图**（`IsleHomesteadStorage`，底层保留各栋 `IsleHome` 存储数组，单键循环筛选 `来源:全部 / 各居民 / 未标记`，旧档未标记物品归入「未标记」，凭槽位身份指纹防并发取物下标漂移，共享储物访问权与房屋装修/改建管理权分离），工作台、灶台、自由创菜、木工、地形营造与改建统一按「当前背包 → 结伴帮手背包〔本地台站〕 → 共享冰箱〔烹饪〕 → 共享仓库」顺序扣取未锁材料；大额改建支持自愿合资（`refundable_bells_by_cid` 独立退费账本，搬家不改收款人）；室内生活严格分离「可见舞台 `is_interior_active` / 物理在屋 `is_indoors(cid)` / 镜头跟随 `view_cid`」并以 `(home_id, room_id, uid, slot)` 四元组隔离后台、前台与游客并发占座。
- **搭档小屋五室实体展厅与分职穿搭 / 皮肤直导 / 木雕工坊**：小屋含前厅 `main`（`16×18m`，`出售物品` 一级直达 + 订购目录/进货簿）、左家具厅、右工具杂货厅与服饰厅 `clothes`（各 `26×20m` 满铺地板，14 座立体木人台/配饰座支持原地直点价签变色试看与直购 + 红帘步入式多部位试衣间直入 `IsleCloset`）及二楼起居室（`14×10m`，搭档 08:00–20:00 单身唯一值班，店内有人暂缓轮换）。日常换装走家用衣柜 `IsleTailorModal`、容貌发型走梳妆台 `ValleyCharacterStudio`（`3/4` 立体体素零裁切缩略图）、纹样走图案工坊 `IsleDesignModal`（另配不灌档的开发选项「全服饰选搭（开发）」）；四处入口均支持标准 `64×64 / 64×32 / 128×128` 体素皮肤 PNG 直导（`VoxelMcSkinImporter`，IHDR 防炸弹、二头身五官发型映射、双层袖外侧展开 `IsleDesigns` `p32/s16` Bayer 量化贴花、联机外观包 `< 24 KB`）；DIY 工作台顶栏直通全屏 3D 体素自由木雕工坊（`72` 图元上限、5 形状、5 魂核含 `arch` 穿行门洞与 `sign` 画板面，与 Agent 共享 `256` 上限 `IsleUgcRegistry`）。
- **3D 转盘自由创菜与私房食谱（`IsleProceduralCooking` / `IsleCulinaryStage`）**：灶台直开单行集成顶栏 + 亮暖奶油 `#F2ECE0` 嵌入式 3D 转盘舞台（整数 `2×` 像素网格、`OutlinePostShader`、水密凹腔锅具、卡式炉/冰石底座、拖拽或抛物线入锅与 `[随手配]` 灵感）；`5` 手法 × `4` 釉色 × `4` 摆盘 × `1..4` 食材跨「口袋→冰箱→仓库」直取未锁料，生成纯视觉规范 DNA `pc1|...`（`<= 128` 字符，零外部 Blob），涌现 `10` 类立体构型、`17` 种母题、纯函数售价/`2..4` 份分餐/耐储果酱酥饼（`100h` 零腐坏）并严格传染 `harbor_gift` `0 G` 标记，`diy.custom_recipes` 内聚保存 `<= 48` 道私房谱，贯通离线即兴下厨与 Agent `craft_diy` / `cook_freeform`。
- **3 槽卡带存档、静态 Web `IDBFS` 与零宽容校验**：`IsleSave v9` 经 `IsleSession.commit_op` 原子提交（`touched_modules` 快照 + `256` 收据淘汰序完整回滚；高频低风险操作 `10s` 合并刷盘、`20/40/60s` 退避）；`from_dict` 对任何嵌套子字段缺失、大小写冲突/路径遍历 ID 或 `NaN/小数/负代际` 100% Fail-Closed 切 `read_only`；Web 端持 `mai-valley-idbfs` Web Lock 并由静态全局 `IsleSave._static_web_persist_ops` 单调 `write_token` 托管异步 `syncfs`（确认后才播卡带音效/解锁槽位，`close_modal()` 淡出前锁存 `_closing_confirmed_slot_id` 防跳档）。
- **验证**：`isle_multi_resident_phase1..5_check.gd`、`isle_household_check.gd`、`isle_save_system_check.gd`、`isle_p0_save_corruption_check.gd`、`isle_voxel_wardrobe_check.gd`、`` `mc_skin_import_check.gd` ``、`isle_woodcraft_studio_check.gd`、`isle_procedural_cooking_check.gd`、`isle_free_wardrobe_dev_check.gd`。

### 居民操控、结伴双联头像与长期分工

- **右侧常驻头像栏与结伴双联拼合卡槽（`IsleResidentRail`）**：展示 `1..8` 位常驻居民的 `11°/-5.5°` 纯头部完整特写（隐藏躯干、四边零裁切）。点头像一键接管并跟随，再点本人放手；操控期间点其他居民可切换操控或请求帮忙。结伴生效期间，帮手头像自动吸附至主控正下方并拼合为**千禧硬件双联卡槽**（主控薄荷绿上卡 + 帮手暖杏色下卡 + 中缝拼图咬合舌扣与对称磁吸搭扣，双列矮窗防跨列拆断）；直接切控到队内帮手时**无缝互换领队与帮手**而不解散，切换到队外第三人或放手时结束结伴并恢复原序。
- **临时结伴协作扩展（`IsleResidentTeam`）**：每次可邀一人同行，同步进出建筑与室内切房（严格保持单物理体唯一，且镜头纯旁观第三人室内绝不打断户外结伴）。户外摇果、采木、敲石与拾取野草贝壳时协同拾取未锁掉落物；主控浇水或采收成熟作物时，帮手分头浇灌邻近未浇株（需自备水壶）或采收另一成熟株（严格跳过锁定株）；主控抛竿或落座时，帮手在邻近水岸陪伴垂钓（不抢鱼影）或在相邻空位并排小坐。本地工作台、木工工坊与灶台在结伴期间按「主控背包 → 帮手未锁可共享原料 → 共享冰箱/共享仓库」联动取材，成品归主控，严格保护锁定物、个人工具与 `0 G` 赠礼标记。
- **六项长期分工（`IslePersonalLife`）**：居民名录与档案属性面板提供 `农作 / 园艺 / 料理 / 采集 / 制作 / 经营` 6 项分工多选键帽，经纯运行期统一占位中心 `IsleReservations` 的单调递增预约令牌与抵达后全量复核（复核清醒状态、分工开启、令牌归属、工具持有、锁定标记、台站存续与 `>= 8` 基础材料保底），多人同分工自动分头不抢占，产出精确单件归入全家园共享冰箱或共享仓库。
- 回归检查见 `isle_resident_rail_check.gd`、`isle_resident_team_check.gd`、`isle_team_materials_check.gd`、`isle_shared_storage_check.gd`、`isle_phase2c_and_phase3_life_check.gd`。

### 居民自主生活与 Agent 接手

- **同角色三态边界与全员生活对等**：① **Agent 在线**可自主日常消费、布置未锁个人空间、提改建草案与向已批工程储备金存钱（立项/贷款/迁屋/公共建设/出海归玩家确认）；② **本地自主生活**全员拥有对等的独立饱腹/精力消耗与真实进食（取消非主角静坐自动回饱腹；满包饥饿时自动先将未锁公共产出归仓，全锁满包仍可原子直食共享冰箱料理防死锁；外出留守采用单源差值计时防双倍推进）、全员夜间在家睡眠保持至天亮（接管/短租约零惊醒，玩家与 Agent 随时可显式唤醒，离线重开补算全员睡眠恢复）、舒缓生活流节奏（户外小动作 `10–20s` 含 `~40%` 静默留白、停留 `20–45s`、坐下 `40–90s`、发呆泡 `70–140s`、去换目标气泡、整点不强拉坐姿起立；室内主爱好 `45–120s`、节拍 `10–16s`；可选休闲外出设 `3.5–7` 分钟呼吸窗与每小时软上限 `<= 6` 次且不阻挡分工与店长补货；近镜头盯视共享克制的分钟级 `look_at_curiosity` 轻抬头、零浮夸动作与气泡）、天气/爱好驱动的自主换装（严格跳过已锁部位与整套锁）、个人钱包理性消费（保底 `price + 2400 G` 缓冲、每日 `< 1` 次跨重开持久化）与低频自宅轻布置，以及全居民自主社交（防穿模 `|Δx| >= 1.15m` 像素符号偶遇、邻座并排小坐、步行至正南门的邻里/场所串门、`1:1` 食物守恒分享），可控居民**零预设台词/零生理文字泡**（气泡底层硬拦截），离线搭档后台漫游与快捷打招呼仅用符号，仅在业务交付、环岛漫步（`IslePartnerStroll`）及玩家主动在交谈菜单点「随便聊聊」（`IslePartnerSmallTalk`，`29` 条结合天气/时段/海岛湖区/安家阶段的内嵌像素键帽生活小贴士，纯运行期去重、零新增存档模块，搭档接入在线 Agent 或 MaiBot 时自动让位）时使用自然口语，断连即弃过期在途回包；③ **游戏关闭**仅推进日历、天气、生长、工期、配送与已入睡精力恢复，停止一切劳动、收支、饱腹消耗与食物腐坏。
- **纯运行期 AI 三模块底座（零新增 `IsleSave v9` 模块）**：`IsleReservations` 统一托管户外座位、室内四元组座位、分工目标与鱼影占位（支持 `evict_seat` 联动驱逐游客并消除跨模块内部字典直改）；`IsleLifePicker` 统一收口主角室内外消遣、居民可选外出、室内小剧场与户外语义目标的加权前三挑选、腻度衰减与环境气泡节流；`IsleActivitySlot` 为每位居民提供单一活动退场清理出口；`M5` 门禁新增静态扫描，禁止 `scripts/isle/agents/*.gd` 按物品 ID 子串匹配用途。
- **性格、爱好与作息**由玩家在居民名录或角色档案里直接选择（16 项互斥性格词条最多选 5 项、20 项爱好最多选 5 项、3 档作息 `早起 / 普通 / 夜猫子`）。档案正文留给玩家和 Agent。搭档保留小屋工作时段，所有常驻居民的起居节律、户外去处、兴趣活动与社交倾向均受所选词条影响，桌宠模式沿用同一套模拟。
- **自主用餐**优先消耗本人口袋中的未锁食物，其次从全家园共享冰箱按 FIFO 保鲜顺序取食料理或水果。玩家和 Agent 接手期间暂停相应角色的自主用餐。进食和手帐同一事务保存。
- **接入和记忆**通过 `resident_context` 只读查看本人档案、近 8 条事实和近 4 条私聊。`wait_interaction` 交还控制并等待（仅在收尾观察确认成功后才提交游标防丢事件），客户端收到互动后可用 `take_control` 接手。长期记忆存入可编辑的档案，结构化操作限 8 条、每条 96 字。按 `memory_scope` 区分存档与角色。旧事通过 `recall` 检索，客户端私有记忆由客户端管理。
- **手帐首次记忆与灯光事务**：「角色状态」滚动保留 `160` 条客观事实（冷却绑游戏模拟时钟），「首次落座/体验」独立持久化于 `landmarks` 并严格校验 `placed_by == "player"` 正向溯源与方位消歧；房间总灯按房间 `commit-first` 落盘（不开放网关）。
- **验证**包括 `python3 tools/verify_resident_standby.py --strict`、`isle_offline_resident_life_check.gd`、`isle_resident_traits_check.gd`、`isle_resident_standby_check.gd`、`isle_autonomy_pacing_check.gd`、`isle_daily_life_check.gd`、`isle_nintendo_autonomy_check.gd`、`isle_resident_edges_check.gd`、`isle_full_day_check.gd`。

### 自由场所挂牌、商品经营与岛外游客

- **空置建筑与场所挂牌（`IsleHouseRenovationModal` `场所` 页签 / `OutdoorBuildingBuilder`）**：住宅改建工坊内置第 5 页签 `场所`（`MODAL_DEFS` 恒为 `34`，任意可操控居民均可装修、改建与挂牌管理空置建筑），支持自定义建筑场所名称、指派主理人，并在一楼南立面配置 `无 / 墙挂 / 侧悬 / 立牌` 3D 自定义图案店招（`IsleDesigns` 等比最近邻贴图、纯黑像素自动抬升至 `#141012`）与暖光 `VenueManagerLamp`（主理人在建筑任意室内房间或正南门廊 `<= 4.2m` 内时自动亮起，离开即灭且零网格重建）。场所不锁死分类标签，由 `IsleVenueSemantics` 按室内真实摆放家具自然涌现用餐、阅读、手作、烹饪、桌游、音乐、服饰展陈与商品经营能力，吸引对应爱好的居民自主进店消遣。
- **室内场所与户外摊位统一经营（`IslePlayerCommerce`）**：室内展台与户外摊桌摆放物品可经世界内轻量标价托盘（`IsleCabinShelfTray` 扩展标价与摊位配置子模式，零新增模态框）一键上架、调价与开启「售罄留位」，户外木招牌/市集摊台/黑板立牌可命名摊位、挂图案并关联 `<= 6.0m` 内展品且附带 `StallManagerLamp`。统一支持三类实物守恒交易模式：`consumable`（料理含 `pc1|` 自由创菜与农产消耗）、`sample`（保留陈列样品、实扣共享仓库同款未锁非赠品库存）与 `replica`（保留图案展示母本或 `allow_copy`/`allow_remix` 桌游盒母本，交付给常驻居民的复制品强制烙印 `0 G` `harbor_gift` / `commerce_replica` 禁二次套利）；严格拦截 `0 G` 赠礼、锁定物、个人工具、`play_only` 桌游盒与非空承载桌。最近定价（LRU `<= 256`）与售罄留位（`<= 128`）内聚于 `landmarks["commerce_v1"]`（空态省略、坏档 Fail-Closed、串门快照 `IsleHomeSnapshot` 全量剥离）。主理人不在场照常自动收款入主理人（或上架者）个人钱包；主理人及带 `经营` 分工的居民会按招牌锚点边界与留位优先自动步行巡店亮灯，并从共享冰箱/仓库按原 SKU 与原价补货。
- **岛外渡口临时游客（`IsleIslandTourists`）**：单机运行期间每 `10..20` 分钟有 `1..3` 位随机体素外观的岛外游客从码头乘船抵岸（全岛峰值 `<= 8` 人，停留 `15..30` 分钟后步行回码头离岛，切档/出海/串门时零残留清理）。游客全程仅用像素符号气泡（零预设台词），真实步行抵达户外摊位与空置公共场所游览、按独立预算购货（直付收款居民钱包，溢入银行）并在室内外空位真实落座用餐（经公开接口统一接入 `IsleReservations` 共用占座中心，椅具挪收自动驱逐起身）；通过语义过滤、目标校验与进入门禁**三重防护 100% 绕开一切有人居住的住宅室内场景**。
- **验证**：`isle_venue_foundation_check.gd`、`isle_venue_renovation_and_world_check.gd`、`isle_player_commerce_engine_check.gd`、`isle_phase4_and_phase5_e2e_check.gd`。

---

## 世界、操作与表现

- **联排街屋、1m 方块自由砌筑与天台/壁龛（`IsleVoxelBlocks` / `IsleHouseBlueprint`）**：支持住宅与街坊建筑东西向 `0` 格贴邻/共墙（自动生成 `SharedStreetPlinth` 石砌共基座与 `EaveSeamJoiner` 檐缝花池，南北向执行 `1F/2F × dlv=0/1/2` 6 档视线退台 `3/4`、`2/3`、`1/2` 格防挡门脸；共墙侧室外切齐 `±half_plot` 封火墙，**室内同步收起外窗转为暖光拱形书龛**，迁屋幽灵与刷路 `Preview == Built` 当帧热刷新）。首日免许可 `[砌筑]` 在 `224×192×12` 1m 细网格（存于 `landmarks["voxel_blocks_v1"]` + `<=6×6×6` `voxel_stamps_v1`，基座只读纯地形 `voxel_terrain_datum_y`）提供 9 材质 × 10 形态（含可步行跨河拱桥/崖梯、门扉、可坐石凳、吐水口与图案匾额）；`flat_parapet` 平顶住宅支持门前舱口或贴墙 1m 楼梯真实登顶摆家具与建阳光花房。验证：`isle_contiguous_buildings_check.gd`、`isle_voxel_blocks_check.gd`。
- **体素角色、有机雕塑生物、树木生根与真实网格坐面**：角色 `VoxelActorRig` 锁 `UNIT_M = 0.125 m`（`2.0 px/voxel`）、6 档头身比 `1:1.00..1:1.25`、行走八向锁角 `{0°, ±36°, ±68°, ±135°, ±180°}`（正侧头回转 `-14°`）、发壳 `0.10u` 防闪、多层外裙法向外扩 `>= 0.32u`、右手 3D 体素工具（`26` 项定义）；鱼类为 `24..56px` 2D 侧视动态画布，非鱼生物（`38` 虫 / `32` 海产 / `3` 鸟）与作物花卉全为纯 `ArrayMesh` 3D 有机雕塑（野外与摆放活体均驱步态/待机动画，同屏虫 `<= 4`）；`14` 种湖/海分型树木根部入地 `<= -0.04 m` 配地面树坑与抱根草叶；所有座椅与床铺 `socket.offset.y` 经真实加载 3D 网格向下射线校准（误差 `< 0.001 m`）；进入室内归零室外风摆与天气粒子，关灯/熄火同步灭 `OmniLight3D` + 自发光 `emission` + 粒子。验证：`character_maker_check.gd`、`isle_critter_pixel_clean_check.gd`、`isle_tree_grounding_check.gd`、`isle_seating_check.gd`。
- **镜头、五层寻路、安全手势与生活印记**：`WASD` 恒归自由平移镜头（配 `MV-03` 离屏方向标与 `12s` 柔和回跟、触控板双指捏合缩放与垂直滚动、户外对话横向错位 `|Δx| >= 1.15m`）；五层语义寻路含铺路权重、单遍多目标 A*、室内外任意角拉绳平滑、Pure-Pursuit 与 `7.8m` 窄桥错身礼让；快速双击（`400ms/24px`）直达首项非确认互动（永久豁免伐倒整树等破坏/交易/离岛项）；口袋支持拖出面板丢弃/海港赠礼；持铲首铲采集地表野花、次铲挖坑，农畦具深褐湿土视觉且仅液态降雨自动浇湿；掌机「生活印记」整合初到 6 步、每日 3 张直白风物笺（上限 `700` 印记）、28 印章、21 项 `0 G` 兑换与第 2 页「专注」番茄钟，广场终端纯作单页 ABD（月息 `0.05%`）。验证：`isle_nintendo_pathfinding_check.gd`、`isle_mv03_camera_follow_check.gd`、`isle_hud_phone_dblclick_r34_check.gd`、`isle_miles_and_scrollbar_ux_check.gd`、`isle_r34_gameplay_ecology_check.gd`。
- **公共海港 Phase 1–6 全量闭环（`harbor_bay` + `harbor-worker/`）**：确定性半山半海地图含 **5 座地标**（南栈桥 `<=1.42m` 穿行「港务拱门门楼」、东北面南敞亭「山坡木凉亭」、东岸「海港大灯塔」、北广场单屏全景 `26×20m` `28/28` 座射线可达「潮音咖啡馆」及东侧实时 `UTC+8`「港务钟楼」）与分翼 3 级 **48 席「合影台」**（双端 `16` 块禁摆区 `10,752/10,752` 格 1:1 对齐）。服务端支持 `HARBOR_HARD_CAP` `2..99`（默认 `24`，75% 自动分流，联动同 IP 限流与客户端同伴池，准入前保护 `50s` `grace_sessions`）、免唤醒 `ping/pong`、户外 `14.0` 格 / 咖啡馆 `7.2m` 空间听觉隔离、`IsleHarborWakeThrottler` 防抖抽签与玩家打字 `speech_gen` 抢占、`harbor_escrow` 崩溃安全共享家具（`<=2` 件/人）与原子 `0 G` 署名地上赠礼、跨年零点礼花（`7.6–9.0m` 全机位不裁边）与 `3-2-1` 合影短指纹认人。验证：`isle_harbor_phase1_check.gd`、`isle_harbor_wave2a_social_econ_check.gd`、`isle_harbor_wave2b_multiplayer_check.gd`、`isle_harbor_phase5_buildings_check.gd`、`isle_harbor_phase6_nye_photo_check.gd`、`verify_harbor_multiplayer_e2e.py`。
- **官方同局桌宠、MaiBot 伴随与空间音景 / `.mid` 配乐**：掌机「桌宠」进入 6 档整数像素透明置顶窗（`180×204..520×660`，可随时切换镜像任一在屋/留守居民，主视口缩 `2×2` + `1.8s` 静置降 `12 FPS`，离树待机演员子道具显式释放 `0` 泄漏）；「麦麦接入」按 `(save_slot, resident_id)` 隔离会话（密码/Cookie 零落盘，桌面读屏/应用感知默认关闭、走 `WorkerThreadPool` 后台线程 + 发前预览确认 + 代际撤权令牌 + `30s` 看门狗 + `<=30s` 受控伴随短租约）。空间音景绑定自由镜头焦点，联动室内窗帘开合（`2150 / 3450 Hz` 低通）与炉火底声，失焦压低 `SFX -7.5 dB` 保自然白噪音；`ValleyMidiSequencer` 以 `90–180s` 首候、`7–14m` 曲间留白播放 3 首环境 `.mid` 与 12 首四声部黑胶 `.mid`（过门 `2800 Hz / -8 dB` 闷音）。验证：`isle_desktop_pet_mode_check.gd`、`desktop_pet_check.gd`、`isle_maibot_companion_check.gd`、`verify_maibot_companion_e2e.py`、`isle_ambient_soundscape_check.gd`、`nature_check.gd`、`midi_sequencer_check.gd`。

---

## UGC 棋牌桌游系统（家园与海港全栈闭环）

- **声明式引擎、3D 棋盘与双端黄金回放**：`scripts/isle/tabletop/` 5 模块 + 独立懒加载 `IsleTabletopModal` 与 `harbor-worker/src/tabletop_engine.ts` 共用 `tabletop_parity_fixtures.json`（`6/6` 黄金回放逐帧 100% 一致，挂载真实 UI 窗口联机 E2E `31/31` 全绿）。支持一盒 `<= 8` 玩法、`free / rules` 双独立模式、实时真实骰面概率（拒绝零总重）、单步 `64` 级联原子回滚、嵌入式正交 3D 体素棋盘与内置双玩法示范盒《潮桥湾》（分包均 `<= 24 KB`，`198` 件冷打包 `12.09 ms`）。
- **三档授权、两阶段持久防丢礼与 Agent 同源游玩**：支持 `play_only`（剥离编辑源）、`allow_copy` 与 `allow_remix`（持久化直系父版 Blob，纳入存档 GC / `.bak` / 导出导入三链）；收礼方在 `drop_claimed` 时先原子落盘 `nook_miles.pending_tabletop_gifts` 待交付表再下载分包，断网重启零蒸发且永不退化木凳；Agent 通过三端对齐的 `tabletop` 动词（`16` 项 `op`、`1.2s` 回合/邀请优先唤醒、MCP `24` 条通知保留与 `control_gen` 玩家抢占）同源创作、组局与对弈。
- **验证**：`isle_tabletop_{core,ui_and_harbor,agent}_check.gd`、`verify_tabletop_harbor_e2e.py`。

---

## 当前加载、渲染与缓存

- **分阶段启动与单帧协作流式预算**：原生路径仅预热 `7` 个核心架构脚本（首绘 `-707 ms`、内存 `-46.8 MiB`；6 轮切档解绑 `nook_miles.bind_session(null)` 后 `WeakRef` 残留 `0`、净增 `+0.022 MiB`）；Web 端先开放主界面与选档交互，再分帧检查 `13` 个候选脚本并在入岛时以 `8×8` 离屏视口一次性预编译室外材质着色器。主相机调度严格按「可见地形 `2.2 ms` → 物件锚点 `1.4 ms` → `15m` 前瞻地形（`<=1` 块/帧）与椰树/树根网格预热共享预算（0 同帧叠加）」协作推进，读档直接按最终季节/半球一次性建景（冬季冗余双建 `0 ms`）。
- WebGL2 导出使用 Godot 4.7.2 单线程定制模板（`lto=full`、`stack_size=2048`、`accesskit=no`、`graphite=no`、`deprecated=no`、`module_regex_enabled=no`、`builtin_certs=False`、388 类禁用清单保留 `PopupMenu`/`TextServerExtension`、HarfBuzz/ICU/FreeType 精简、`iconv`/`PhysicsServer3DWrapMT` 绕过），将未执行且能无损还原的函数指令压到 16 位并改用精确适配 `TightLocalVector`、`ReloadParserGuard` 去重编译与 `active_reloads` 归零破环释放、封顶 WebGL2 2D 环形缓冲并改用 buffer orphaning、链接后释放临时着色器、零分配批量 `AudioWorklet` 传输，配合 `PagedPCKFS`（真正进岛并静默后再 `ArrayBuffer.transfer(0)` 释放启动全包 + 严格 HTTP 206 `Content-Range` 按需分页与 `ErrnoError` 保护）、等价 OTF 子程序化像素字体与地形 `BoxShape3D` 共享。M4、Chrome 159、1320×828、50 Mbps、40 ms，固定岛屿连续移镜 60 秒，渲染进程物理内存中位数 **315.5 → 298.9 → 239.2 MB**（`-59.7 MB / -20.0%` vs `50c39d33`；WASM 容量 `101.13 → 82.75 MiB`，`.wasm` 体积 `22.37 → 17.56 MiB`，`.pck` 体积 `22.48 → 21.30 MiB`），启动至进岛两轮平均峰值 **381.2 → 363.8 → 307.0 MB**，保持 `60.0 FPS` 与 `0` 次 >50 ms 卡顿。用 `tools/benchmark_web.py --profile --minute --seed 20261223` 复测。导出保留 `*.mid,*.fstep`，小于 24 MiB 的 WASM 使用带指纹的单文件，高压缩率资源包按实际 gzip 收益选择直传或压缩，保留上代分片。桌面端支持定制精简 Godot `4.7.2` 模板自动探测回退、macOS `arm64` 单架构瘦身包（`79 MiB`，`-51%`）、Windows `x86_64` 与独立 `.pck` 增量更新包直发 GitHub Releases。
- **验证**：`isle_boot_warmup_check.gd`、`isle_staged_startup_check.gd`、`isle_terrain_pregen_check.gd`、`isle_season_init_and_tree_prewarm_check.gd`、`isle_lake_horizon_culling_check.gd`、`isle_web_runtime_check.gd`、`test_web_pages_chunk_cache.py`、`test_build_macos_app.py`、`test_build_desktop_release.py`。

---

## M0–M9 基线阶段总表（2026-12-18 历史验收快照）

> 下表仅保留 2026-12-18 阶段封存快照（其中 M6 评分、M5 周常独立摊点等后续退役项以本页上方现行规格为准）；各阶段历史设计全文见 [archive/m0-m9-baseline.md](archive/m0-m9-baseline.md)。

| 阶段 | 核心范围 | 历史 Commit | 当时快照 |
| --- | --- | --- | --- |
| 早期原型归档 | Stage 1–8 原型封存 | `306f9b1` | — |
| [M0](archive/m0-m9-baseline.md#m0) | 底座、原子事务、`112×96` 分块、A* 寻路 | `2cf784a` | `M0 32/32` |
| [M1](archive/m0-m9-baseline.md#m1) | 初版岛型、开局登记、双屏掌机、千禧 UI | `40c4cf5` | `M1 100/100` |
| [M2](archive/m0-m9-baseline.md#m2) | 工具轮盘、DIY、岩石/果树、钓鱼捕虫、图鉴 | `3d010d9` | `M2 79/79` |
| [M3](archive/m0-m9-baseline.md#m3) | 住宅扩建、3D 室内软装、经济循环、自由镜头 | `4d087a3` | `M3 79/79` |
| [M4](archive/m0-m9-baseline.md#m4) | `IsleResidentGateway` (`19780`)、S0–S7 UGC、离线自治、桥坡/外岛 | `40b02cb` | `M4 108/108`, `SDK 11/11` |
| [M5](archive/m0-m9-baseline.md#m5) | 衣坊、图案工坊、32 种潜水、流星夜 | `d35f894` | `M5 413/413` |
| [M6](archive/m0-m9-baseline.md#m6) | 早期评价与演出实验（星级与室内打分已于 `0d65dda` 退役） | `c79dc8f` | `M6 215/215` |
| [M7](archive/m0-m9-baseline.md#m7) | 地形改造、孟德尔花卉、农耕料理、陶俑 | `c46441b` | `M7 223/223` |
| [M8](archive/m0-m9-baseline.md#m8) | 春节/跨年节庆、365 日压测、AI 演示 | `7ee7ff3` | `M8 169/169` |
| [M9](archive/m0-m9-baseline.md#m9) | 角色工坊、窗帘、室外软装、晨报、海岸湿沙与统一货币 `G` | `e52ec8f` | 16 套 `1,667/1,667` |

## Android 与牧场分支记录

Android `0.1.0-test10` 的岸距和水深色阶共用同一份深度采样。安卓按像素对应的地图坐标读取四个相邻深度值，给每个抖色点的换色阈值留窄过渡。图形回归覆盖倾斜湿沙、涨落潮、河流、树下和屋檐投影。

NX737J 覆盖安装并读档后，Test 9 和 Test 10 各取码头附近静止镜头 8 帧。按 2688×1216 截图左上角为原点，取三块矩形（左、上、宽、高）`(20,796,904,208)`、`(568,1004,348,212)`、`(1440,1004,616,208)`，共 389936 像素。7 次帧间比较中任一 RGB 通道绝对变化超过 12 且出现至少 3 次的像素数从 2320 降至 0。两次视角略有偏移，结果只代表所测水域，不含移动镜头和其他天气。

Android `0.1.0-test9` 将海面水深和岸线裁切与浪花动画分开，湿沙与泡沫按固定像素缓慢改变明暗。恢复四档雪色、五档水色和树影抖色，地表用树冠与建筑占地模拟固定方向投影。NX737J 读档后可见雪地颗粒和树影，码头附近的连续帧仍有部分水深分界点跳色。

Android `0.1.0-test8` 固定河床色阶输入，降低水面短线亮度。海岸的浪花和潮水仍会改变整段浅海的颜色。

Android `0.1.0-test7` 将细草和水面随机纹理改为整数网格采样，固定水中树影位置，水深色阶边缘平滑过渡。回归脚本增加树下积雪和河岸样本。

Android `0.1.0-test6` 的触摸抬手事件直接打开多选菜单，保留鼠标长按与双击逻辑。真机验证果树菜单和苹果掉落。积雪使用预生成噪声，减少雪粒并暂停植被自动摆动，河面保留涟漪并降低高光。真机仍有细草和河流阴影闪烁反馈。

Android 测试版 `0.1.0-test5` 固定草地色阶分界与地表细草，风和云影改用连续明暗变化，保留脚印和踩踏。地表像素采样增加边界容差。图形回归 `isle_android_ground_check.gd` 用 Vulkan Mobile 单独渲染草地和积雪，在奇偶两种宽度下测试静止与平移，不包含天气粒子和后处理。仍需在真机上检查完整场景。

Android 测试版 `0.1.0-test4` 按屏幕安全区域独立缩放界面，支持三档设备偏好、双指旋转、长按互动、掌机和货架横滑翻页。设置不写入家园存档。镜头回归覆盖四组分辨率、三档缩放以及触摸坐标往返。详见[移动操作](../README.md#android-测试包)。

Android 测试版 `0.1.0-test3` 使用 Vulkan Mobile、ETC2/ASTC 导入、横屏和分阶段选档。在 Android 16 的 NX737J 上，OpenGL ES 首次渲染曾在 Adreno 驱动中崩溃。切换 Vulkan 后，关闭方向光实时投影减轻了雪地及树冠的三角形斑块，静止镜头仍有地表闪烁反馈。已验证覆盖安装和读档。x86_64 模拟器关闭 Swappy，避免 Vulkan 提交失败。见[构建步骤](../README.md#android-测试包)。

野鸟惊飞沿 8 秒弧线往返，常规飞行按当次行为的剩余时间走完轨迹。海鸥和燕鸥各保留最多约 1.52 秒的悬停拍摄窗口。观鸟动作跟踪选中个体的身体与头部位置。麦麦转身举机，背面视角改用肩侧持机，拍照模式保留即时快门。鸟照随相纸从 −7.5° 转到 −2.4°，纸框沿用界面的像素阶梯角、硬边投影和像素字体，直边按窗口分辨率平滑绘制，相纸原本需放大超过 3 倍时，追加同帧正交特写，每格宽 3 个界面像素。原片和大鸟预览保留原有采样。点选时按相同的网格换算回原片坐标。测试覆盖长时间盘旋、惊飞、食台等候和相纸坐标。

鹈鹕「吃不下」是额外的近岸互动。生态检查覆盖张嘴、冒汗、游回原处、每次来访只尝试一次和麦麦离开时中断。原有 69 个行为格保持不变。

[牧场与观鸟](pasture-and-birds.md) 接入已有 farming 存档、相机、相册与生物图鉴。4 类家畜、最多 28 床、23 种野鸟、每种 3 个行为。家园逻辑和渲染验收脚本分别为 `isle_pasture_check.gd` 与 `isle_pasture_live_check.gd`。

23 种鸟使用[分物种的立体造型](bird-model-references.md)，共用家园和图鉴的关节动画。飞行朝向跟随实际位移，燕子沿弧线掠水折返。验收覆盖 69 个行为、展翅与收翅、姿态复位、幼鸭列队和逐帧飞行朝向。

按 `C` 切换拍照模式。相纸按快门时的可见模型范围取景，点选个体优先，其次选最靠近画面中心的鸟。相册保留原生像素全图。特写点击按裁切区域换算回原图坐标，旧照片可按原有指认点和半径生成特写。

`isle_pasture_ecology_check.gd` 在临时世界验证 28 床归舍与放牧、四季与桌宠后台模拟、送养纪念照、访客本地抚摸和单人远行往返。家园快照仅附公开造型，访客不写入照料状态。
