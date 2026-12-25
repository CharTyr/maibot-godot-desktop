# MaiValley · 实现进度与验收账本

> 当前基线：PR #3（`874c616`，Legacy V2 291 文件清理、WS 中继与存档/UGC/着色器/MultiMesh/DB 全面加固、`7/7` 机械契约门禁 `M1..M8`）+ 同局官方桌宠模式、MaiBot 伴随、r33 17 项实测修复（含 `MV-03` 相机跟随与离屏主角指示）+ **公共海港（`海港`）Phase 1–5 全量服务端、客户端多人与港湾建筑/咖啡馆闭环落地**。玩法规则见 [maivalley-gameplay.md](maivalley-gameplay.md)，待修与清理项见 [TODO.md](TODO.md)。

## 双人居住地的第一天

2026-12-18 首批落地，经后续提交演进至 `bf8a557`。新存档通过正常登记进入；已有存档保留原居民和开局进度。`--isle-skip-onboarding` 与 `--isle-layout=<n>` 仍创建旧版测试场景。

- **到达**：登记时选择海岛或湖区（各 4 种布局），填写家园名（≤12 字）、主角名（≤10 字）与搭档名（≤12 字，默认「搭档」），搭档外形支持 7 款预设或自定义。主角在码头见到搭档，对话结束一次性交付帐篷包、行军床、露营灯，以及尚未安放时的搭档小屋选址包（无移居费）。手机与地形规划当天开放。帐篷与搭档小屋均用鼠标直接选址（幽灵预览，左键放下、右键或「取消」退出，顶栏提示不可放原因），选址同时检查首间 3×3 住宅地基、邻屋间距及与广场外扩 10×9 范围的距离（沙滩不能作地基）。
- **搭档小屋**：不预先生成。可放在广场中央 `2×2` 或平整草地 `3×3`，落成后可在「家园管理」迁移。落成前搭档在广场等候，存档一致性校验要求口袋恰好含 1 个选址包。
- **生活**：常驻名册仅主角 `clover` 与搭档 `starter_uchi`（无旧露营地/招募宅地，限时来访独立保留）。搭档执行 **单身唯一存在 24 小时作息**（`6eab947`；白昼 08:00–20:00 在小屋值班，其余时间外出）。点搭档打开交谈菜单：搭档小屋选址、家园管理（含公共建设、住宅改建、小屋迁移、终端机、工作台、出行）、出售物品 / 订购目录 / 进货簿（后三项仅店内）、送礼物、节庆、操作指南、角色与档案、打个招呼。手机「伙伴」应用仅一张搭档卡，显示当前状态与「赠送礼物」。赠礼直接进对方背包，保留元数据，不累计好感或生成回礼。
- **建设**：公共建设在搭帐篷前即开放。搭好帐篷后可在改建工坊设计住宅或审核主角草案，确认立项后分批备款备料（全款或首付 ≥30% 无息差额贷款），离线计入工期，仓储可单独扩容。地形规划不再要求三星和首演，施工许可仍走原有兑换。
- **验证**：`isle_m1_arrival_check.gd`（独立存档、固定时钟）覆盖保存失败、重试、换日、赠礼、桥梁立项、搭帐篷、首次建房、摇树上限与崖跳。

## 双人居住地的日常

2026-12-18 落地，2026-12-23 同步。

- **地图与边界**：海岛沙滩东西约 8–10 格、南侧约 9–12 格，北侧有海湾。湖区南面临淡水湖，东/西/北三面山脊限制通行和改造，树木目标翻倍，湖岸钓淡水鱼、不生成海贝、不能潜海；湖区在商店轮换、兑换与穿戴入口全链路过滤潜水服。
- **角色与档案**：点击搭档 →「角色与档案」修改两人名字、外形和 Markdown 档案（上限 `8,192` 字）。仅玩家与对应 Agent 可写（`document.revision` 并发校验）；本地模拟不改写主观内容。
- **搭档小屋五室与库存**：前厅 `main`（`16×18m`，收银台）、家具区 `left`、服装区 `clothes`（7 座浅桦木服装模特 `MannequinRig` + 7 座胡桃木配饰展座 `AccessoryRig`，共 `14` 件实体 3D 穿戴陈列，悬浮价签标明部位徽标并支持点色豆联动 3D 变色与一键带款进试衣间；红帘试衣间 `booth` 默认展示当日现货与全高全身 3D 试衣镜，买服饰直入 `IsleCloset` 不占口袋）、工具与杂货区 `right`（侧厅各 `26×20m`）、二楼生活区 `upstairs`（`14×10m`）。收银账本分出售（可多选整摞结算，禁售帐篷包和选址包）、订购目录、只读进货簿三页。`26a8252` 将总目录由 `84` 扩至 `186` SKU（补齐 32 件家具/地毯/12 张黑胶、51 件服饰配饰、24 色孟德尔基础花种与硬木/雪松树苗/椰子），`7e03f84` 拆出 5 条裙装至 `191` SKU，随后新增 **31 款零重复 3D 独立廓形服饰与多镜型**（上装/连体 8 + 下装 6 + 头饰 6 + 鞋履 4 + 背饰 4 + 镜饰 3，16 款日常素体进初始衣橱、15 款风格款进商店）以及 **23 款独立 3D 模块化发型部件与 15 色快捷发色**（前发 6 + 侧发 5 + 后发 5 + 发束 7，`VoxelPaintBook v8` 无损兼容 `v1–v7`；全冠头饰自动隐藏高盘丸子/双芽呆毛/头顶揪揪防穿模）后现为 **`222` 种 SKU**；共用 `40` 个实体陈列点（家具/地毯/黑胶 20、模特 7、配饰展座 7、右翼 6 个货架/展柜）承载 `58` 个目录展位（工具 8、花种轮换 8、作物/水果/树苗 8），新店备货 `9` 件，仓库 `200` 件（下单即预留），每日晨船共用 `24` 船位；每天最多轮换家具 6 / 服装 5 / 配饰 5 / 花种 3 / 果苗 2，首日补 5 款、日常补缺货外最多再抽 10 款，店内有人时暂缓轮换；黑胶价签显示 `genre · BPM [· 已收录]`。旧版独立商店/访客/演出/咖啡角弹窗已于 `c65c4e6` 物理删除。
- **衣柜、梳妆台、图案工坊与自由木雕工坊**：开档初始自动习得 `diy_wardrobe`（原木衣柜，木材×12）与 `diy_vanity_mirror_desk`（三折镜面梳妆台，木材×5 + 硬木材×3 + 铁矿石×1）工作台配方。三端共享嵌入式 3D 旋转试衣台 `IsleVoxelFittingStage`（360° 拖拽旋转、8 向步进、`MIRROR_PITCH_DEG = -16.5`、部位推镜、背饰自动转至 `148°`）与 `VoxelActorRig.trigger_fitting_reaction` 部位微动作反馈：① 衣柜 `IsleTailorModal("wardrobe")` 负责日常换装、连衣裙与下装智能记忆及 5 个 `DESIGNABLE_SLOTS`（`outfit`/`bottom`/`hat`/`shoes`/`back`）自制印花直贴；② 梳妆台与主角档案 `ValleyCharacterStudio`（`vanity`/`hero`）隐藏穿搭页签并将手绘层收敛为 `face`/`skin`/`hair`（开局登记与搭档编辑仍开放完整 4 页签）；③ 图案工坊 `IsleDesignModal` 专注像素绘制、3D 衣服打样、铺地与设岛旗；④ 全屏 3D 体素自由木雕工坊（`isle_custom_woodcraft.gd` + `isle_woodcraft_studio_modal.gd`，`f2b7208` 取代 `ef15570` 三工位草案，从 DIY 工作台顶栏 `[自由木雕]` 进入）支持 `8×8×8`（`0.14m`）/`12×12×12`（`0.15m`）落地与挂墙网格、5 种木工体素形状（`box`/`cyl`/`wedge`/`arch`/`niche`）、10 种结构材质 + 4 种功能魂核（坐/桌/灯/植）、6 种雕刻工具、Amanatides & Woo 3D DDA 拾取、3 种对称模式、32 步撤销、6 套起手蓝图、`72` 图元上限与按格数计材（`clampi(ceil(n/14),1,10)`），与 Agent 共享 `IsleUgcRegistry`（`256` 定义 / `24` 草图），玩家不占每日 `3/day` 配额。
- **3 槽存档、迁移与合并写盘**：固定 `slot_1`–`slot_3`（`CURRENT_VERSION = 8`，38 持久化 + 3 临时模块）。启动进选档页，展示 3D 体素头像、地貌、季节、天数、资金与时间，背景码头实景随地貌切换。旧 `default` 槽自动迁入 `slot_1`，`homestead_*` 按最近活跃/时间顺序填入剩余空槽；3 槽已满时，备份恢复与 `.mvsave.json` 导入均直接返回 `slots_full`，不会写入不可见槽或覆盖既有档。支持热切槽、两步删档、手机「存档」手动保存、损坏只读打开与 `.bak` 恢复、导出/导入 SHA-256 校验（`isle_save_system_check.gd`）。高频低风险操作（采矿/挖铲/砍树/拾取/摇树/切工具/窗帘/顶灯/户外摆放）走 `committed_deferred`，每 `45s` 或关装修、切室内外、关窗/失焦/暂停/开存档管理时刷盘；「已自动保存」提示冷却 `25s`；外岛出游期间禁止保存。
- **接入 Agent**：`clover` 与 `starter_uchi` 分别认证；`observe()["isle"]` 提供档案、陈列、价格、状态与 `life_marks`（`0d65dda` 已移除 `island_stars` / `hha_last_rank`）；`sell_pocket` 仅限前厅 `main`，`buy_display` 须在商品所在展厅并支持可选 `to_closet?: bool, dye?: int, wear_now?: bool`；搭档可 `order_display` / `arrange_display` 及户外活动，双角色均可 `create_ugc_item`（Agent 仍限 `3/day`）。详见 [角色接入说明](../tools/resident_agent/README.md)。
- **验证**：`isle_household_check.gd`、`isle_save_system_check.gd`、`isle_voxel_wardrobe_check.gd`、`isle_woodcraft_studio_check.gd`、`isle_agent_handoff_check.gd`。

### 主角的自主生活

正常登记的双人存档保存主角的饱腹度、精力与手帐（旧双人档首次读入默认饱腹度 75、精力 90、空手帐）。

- **本地节奏**：启动先静候 `5` 分钟；之后主动安排间隔 `35–55` 分钟（无合适活动或看景至少 `15` 分钟）；`22:00–06:00` 暂停一般活动。户外空闲 `45s` 优先处理饥饿、疲劳和口袋仅剩 1 格等需要（室内 `45s` 也能吃饭）。打开手帐/档案等观察行为不惊醒角色。Agent 上线后暂停本地选新行动，保留在途休闲路线。
- **身体状态与恢复**：饱腹度 `<=36` 吃口袋未受保护且未变质的食物（缺食物才买现货且付得起的水果）；精力 `<=28` 或夜间 `<80`（今晚未睡）回家找床休息。入睡每秒恢复 `1.5` 精力（关机期间按经过时间同率结算，满值醒）；小憩在家 `0.75/s`、在外 `0.50/s`（至 88 或饱腹 `<12`）。唤醒后 `3` 分钟内不自动补觉。
- **入座、读书与居家**：沙发/长凳支持左右座位轻跳落座，床铺跨房寻找并记录房间/实例/床位，读档精确恢复。读书从主厅或已解锁房间书架取书、找座阅读、结束还书，共用一次活动编号。居家可按已解锁食谱做饭（跳过受保护食材），优先用现有种苗在家旁空草地种植（缺苗且买后仍留 `2,400 G` 才购置）。
- **背包与仓库整理**：保留口粮、材料、锁定物、礼物、纪念品、稀有花纹鱼与手持工具；口袋剩 3 格内时整理目标空出 5 格，优先存普通鱼/材料/贝壳；无空仓位时可按低价先卖多余普通鱼。帐篷阶段已通过储物家具支持 `40` 格储物（`6eab947`），仓库与冰箱均按**占用格数**而非堆叠数量计数（`dabf8ad`）。
- **取木、采矿与收入**：取木仅用不砍树的斧头（每树每日 3 份），采矿仅用铲子（10s 内最多 8 下，钱石与有碎石力气时跳过）。未接入 Agent 时取木与采矿各最多每日 1 次，备料目标各 3 份（筹备住宅期间按缺口备料，买简陋工具后需留 `2,400 G`）。钓鱼与玩家共用每日上限。
- **手帐与灯光**：左上角「角色状态」切换主角/搭档/共同三视角，全存档滚动保留 `160` 条事实（`observe.isle.journal` 返回最近 32 条，`recap` 首连 8 条）。自家室内总灯按房间保存（默认开），顶栏按钮或 `L` 键触发，已在 `c65c4e6` 改为 **commit-first**（只读存档直接拒绝，先 `session.commit_op` 落盘再切换视觉与音效；不开放给网关）。
- **当面交流**：离线主角仅用符号；离线搭档平时仅用符号，办理业务或点「交谈」首句时可用口语开场白。
- **离线微剧场与双人共居（`0e249c0` / `37f1acb` / `9045cba`）**：包含 11 套 3D 体素微动作（`stretch_yawn`、`sip_drink`、`turn_page`、`swing_legs`、`doze_nod`、`hum_sway`、`warm_hands`、`admire_mirror`、`sketch_paint`、`play_instrument`、`sky_gaze_wish`）、平滑好奇视线跟随、离线雨伞/夜灯自动切换与即时打断、多房间爱好场景发现、广场长椅双人共坐、互相挥手、门廊茶歇和店内微动作。`37f1acb` 与 `9045cba` 新增 `isle_personality_quirks.gd`（只读解析 Markdown 档案推导 `lively`/`dreamy`/`thinker`/`cool` 四类气质，**绝不改写档案**）、打破第四面墙看镜头互动、登门拜访、双人小游戏、更接地气的日常目标与静候期微动作。验证：`isle_nintendo_autonomy_check.gd`。

## 世界、操作与表现

截至 `bf8a557` + 2026-12-23 清理：

- **树木、石头与手持工具规则**：树菜单含「取木」（每日 ≤3 份）与「砍断」（自动连挥间隔 `0.44s`，掉剩余木材与果子留树桩；树桩 3 天长回，斧砍 45% 出硬木，铲子永久铲除）；每树每日摇 3 次（掉物才计）。石头仅限手持铲子敲击（有体力一击碎石，否则 10s 最多 8 下），且 `break_rock`（`45bd2b7`）支持手持铲子在 0 体力或次数耗尽时直接挖除岩石（掉落 1 石头）。工具操作严格要求手持对应工具，且角色间已开启物理碰撞（`45bd2b7`）。开局广场周围散落树枝 6 / 石子 5 / 杂草 4 + 岩石旁石子 3；每日补石子到 6、树枝上限 15；广场周围 `18×16` 格不长树。
- **已下线内容**：气球与弹弓已于 `1dfbb29` / `c65c4e6` 移除，2026-12-23 已彻底清除 `VOXEL_TOOL_IDS` 及全链路 3D/图标/动作残余定义（仅保留旧档配方/放置物过滤）。**DIY 工作台改色页签**已于 `45bd2b7` 下线（`IsleDiyModal` 现为 6 页签：全部/工具/家具/小物/栅栏/料理，顶栏新增 `[自由木雕]` 入口），工作台 3D 模型已于 `7cbc0bf` 重建（木工台钳、洞洞板工具与蓝图）。**住宅评鉴（HHA）与家园星级（1–5★）**已于 `0d65dda` 下线（`home_eval`/`island_eval` 仅作 v6–v8 存档兼容容器，`HomeModal` 3 页签、`TownHallModal` 4 页签，设计师/演出/咖啡角改为 `home.stage >= 1 or town_hall.stage >= 1` 解锁，铃兰为 `90` 朵盛开花、金水壶为 `110` 朵或已有铃兰）。**博物馆、大头菜股市、化石机制与掌机「指南（`guide`）」应用**已于 2026-12-23 完整移除（物理删除 `isle_museum.gd` / `isle_museum_modal.gd` / `isle_turnip_market.gd` / `fossils.json`，不留存档兼容壳）。`1d1964c` 已提交 `isle_terraforming.gd` 山脊保护 `is_boundary_ridge` 及 5 个默认不自动加载的 `dev_presets/` 角色包。
- **过河与崖跳**：手持撑杆可跨 1–4 格水面（`0.56s`），寻路自动走撑杆边；L1↔L2、L2↔L3 的 1 阶崖免工具直跳（上 `0.30s` / 下 `0.26s`），沙滩与 L1 为斜坡。
- **钓鱼**：按住蓄力（`0.22–1.0`），抛距 `1.95–8.40m`。全图最多 4 条鱼影、每视野（12 格）最多 2 条、间距 ≥`6.5` 格；附近无鱼每 `2.5s` 补 1 条，否则 `6s`；自然日上限 20 条（外岛 10 条），钓起后 `8m` 内冷却 `28s`。
- **休息限制**：休息/睡觉期间只能唤醒，其余点击、菜单、摆放、装修、工具轮盘、选址与出门均提示「需先起身」；蓄力、选址、施工帽、坐姿与崖跳时不能入睡。
- **出行**：海岛乘机、湖区乘船（码头收窄至 3 格），每次 1 张远行券（`1,200` 印记，`sell_price = 0` 禁售换 `G`）。共 6 种外岛岛型（`coastal_reef_isle` 固定海岛、`pine_mist_lake_isle` 固定湖区，其余 4 种按种子各半随机），搭档同行。外岛不写主岛存档，不可保存或选址。
- **公共海港 Phase 1–5 全量闭环（`海港` / `harbor_bay` + `valley/harbor-worker/`）**：
  - **Phase 1 · 地貌底座、密钥身份与单机进出**：新增半海半山地貌 `harbor_bay`（`IsleTileMap.is_harbor_bay() == true`、`is_lake() == false`，`IsleTerrainChunks` 北/西松林山脉与瀑布溪潭 + 南/东潮汐海湾与双泊位木栈桥）；`IsleHarborGen` 构建确定性固定海港地图（紧凑中央广场 + 5 处清静角落 + 真实可坐设施 + 纯坐标 `15` 个 `NO_PLACE_RECTS` / `is_harbor_no_place_cell` 与服务端 `HARBOR_NO_PLACE_ZONES` 10,752 格 1:1 一致）；`IsleHarborIdentity` 在既有 v8 `nook_miles` 模块内按需惰性持久化 WebCrypto 兼容 RSA-2048 密钥、`hb_<16hex>` 指纹、鉴权签名校验与拉黑列表（保持 `IsleSave v8` **38** 持久化模块零新增）；永久 `harbor_pass`（`1,500` 印记，`sell_price = 0`）解锁 `IsleAirportModal` 免费无限次独自往返且严格限定仅玩家手动 UI 触发（外部 Agent、MaiBot 伴随与 `IsleHeroLife` 不可出发）；`IsleHarborExcursion` 保障主角独行（搭档留守家园）、`main_tile_map.write_fence` 校验快照、延迟至返航执行的 `05:00` 跨日、独立于主岛的 `UTC+8` 统一时钟/季节/天气/月相/44714s 潮汐（`seed = 20261225`）、桌宠模式兼容与共享主岛日上限的海/淡双水域垂钓，返航向 `IsleDailyLife` 写单条客观摘要（含熟人列表与鱼获）且绝不修改 `villagers.documents`。
  - **Phase 2 · Cloudflare Workers DO 房间服与 24 人同屏同步**：服务端 `valley/harbor-worker/` 基于 Cloudflare Workers + SQLite Durable Objects（`LobbyDO`、`RoomDO`、WebSocket Hibernation API、免唤醒 `{"t":"ping"}`→`{"t":"pong"}`、`PUT/GET /blob/:hash` 内容寻址边缘缓存 `<=24 KB` / 蓝图 `<=8 KB`）实现 24 人硬上限、18 人活跃优先自动分流、手动切线 `1..99`、暗号私密房 `code-<PASSCODE>`、`50s` 原位保位重连、显式 `bye` 零幽灵占位与连接/发言/操作速率桶。客户端新增 `IsleHarborNetClient`（HTTP/WS 传输、时钟校准与单人漫步降级）、`IsleHarborPeers`（至多 23 名远端 `VoxelActorRig`、距镜头由近到远 `<=2/帧` 分帧外观水合、屏外与跨区骨骼休眠、接入 `IsleWorldBubbleOverlay` 室内外统一像素气泡防遮挡、实时拉黑退回素体、L0/L1 水面精准浮漂与鱼线同步、并排钓鱼与共坐状态同步）及非模态 `IsleHarborOverlay`（直挂 `ui_sub_viewport`，不占 `MODAL_DEFS = 34` / `APPS = 15`，通过 4 档视口零溢出零重叠审计与聊天框键盘焦点守卫）；`IslePassportModal` 新增双皮面远端旅人公开名片（海岛深蓝 / 湖区松林绿、实时 3D 证件照、只读称号牌、「近处听到的对话」、「对 Ta 说话」与一键「屏蔽此人」）。
  - **Phase 3 · 14.0 格空间听觉与 MaiBot 风格唤醒节流**：`RoomDO` 严格按同 `zone` 听觉半径裁剪文字下发（户外 `14.0` 格、咖啡馆室内 `7.2m`，圈外降级无文本 `murmur`，0 文本泄漏）；客户端新增 `IsleHarborWakeThrottler` 并接入 `IsleResidentGateway`：通用 Agent 走自适应 `2.5–6.0s` 防抖合批（硬上限 `10.0s`）+ 查看抽签（`0.38 * 0.45^talk_debt`，未抽中零唤醒零 Token）+ `8.0s` 冷却与 `45s` 欠债衰减，定向 `@名字`/`target_fp` 走 `1.2s` 优先通道（带 15s 内 3 连发 `6.0s` 防刷熔断），原生 `maibot_companion` 走直通零重复防抖；玩家打字或发言递增 `speech_gen`（内核与网关严格对齐）、清空待唤醒批次、推送 `harbor_player_spoke` 事件并以 `preempted_by_player` 拦截旧代次 Agent 发言。
  - **Phase 4 · 共享家具同坐与地面礼物原子认领**：客户端 `IsleHarborSharedItems` 在 `nook_miles.harbor_escrow` 持久化崩溃安全托管（空时省略保持零存档 diff，崩溃重启/返航/切房自动核对，满包满仓安全回落 `home.storage` / `migration_overflow`）：共享家具限摆 `<=2` 件、遵守栈桥/主干道/4 处建筑/海面禁摆且室内严格禁摆禁丢、支持远端 `ugc_*` 蓝图本地 `IsleUgcValidator`（S0–S7）复核与 256 上限保护、支持 `"furn:<uid>:<slot>"` 多人共坐（含落座合并原子 `send_state` 防 `state_ack` 竞态）与物主专属收回（收回时坐客自动平滑起身）；地面礼物（`harbor_drop`）严禁钱袋/券/通行证/套件/锁定与已装备物品，`RoomDO` 单条 SQLite 原子 `item_claim`（`<=5.0` 格）保证并发抢夺仅唯一赢家获赠带 `harbor_gift: true, gift_from_*, sell_price_override: 0` 的纪念物（商店柜台/收购箱/赛事箱全链路恒为 `0 G` 且禁与自产物合堆洗白，室内外摆收不丢标记），物主托管自动核销（返航绝不重复退回刷物）。
  - **Phase 5 · 1 栋可进屋「潮音咖啡馆」与 3 处户外地标（含防遮挡与 `26×20m` 28 座返工）**：① 确立 `-28.5°` 朝北固定镜头户外带顶建筑通用原则——凡供角色走入/落座的带顶结构均须按面南敞开的舞台布景设计（行走/落座位严格落在南檐可视带：站立 `<=1.5m`、落座 `<=2.9m`，深顶仅作禁入布景，禁用整顶淡出/抖动与超 4 焦点 X-Ray）；② 中心广场正北侧新增唯一可进屋核心建筑**「潮音咖啡馆」**（`harbor_cafe`），门头条纹雨棚仅覆门窗条带、移除檐下遮阳伞并改为雨棚以南青石前庭（`cz=54`）两组真实可坐露天餐桌椅；室内扩容至 **`26.0m × 20.0m`**（经 `shop_framing` 在 `1320×828` 单屏完整呈现全厅，前后端校验范围 1:1 对齐 `[-14.5..14.5, -11.5..11.5]`、`DEFAULT_CAFE_SPAWN=(0.0, 8.6)`）：北中加宽胡桃木虹吸吧台 `6` 座 + 中央长条公共木桌 `8` 座 + 西侧窗边小桌与卡座 `8` 座 + 东侧石砌壁炉沙发角与东窗卡座 `6` 座，共 **`28` 个可达固定座位**（`cafe:<uid>:<slot>` 多人共坐与 `seat_occupied`/`invalid_seat_zone` 守卫）、店员「焙豆」（不刷自家岛屿客串居民）、10 扇三面交互窗帘与海港天时阳光光束、`WsAttachment`/`PeerWireState` 轻量 `zone: "cafe"` 空间隔离（`50s` 重连保区保座、退屋与 `reconcile(true)` 零释放远端 `ValleyResidentActor`）与室内严格禁摆禁丢红线；屋外有人时双窗亮暖琥珀光并在门楣实时显示高清暖木牌**「屋内 N 人」**（`CafeOccupancyPlaque` + `IsleWorldBubbleOverlay`）；沿用本地钱包 `200 G` 堂食与海港**首日直开 `300 G` 外带**（3 口、每日上限 3 杯、赠礼 `0 G` 回收价，兼容 `home cafe.is_open == false` 零校验错），8 款 3D 手持咖啡杯经 `held_tool` 跨室内外全海港同步，外部 Agent 支持 `start_activity(kind="cafe", order?, brew_id?, cool_choice?, uid?)` 幂等进店点单落座与 `walk(destination="plaza"|"harbor_cafe"|...)` 出入；③ 新增 3 处纯户外建筑地标并双端同步 **`15` 块** `NO_PLACE_RECTS` / `HARBOR_NO_PLACE_ZONES`——南栈桥浅进深可穿行**「港务拱门门楼」**（`harbor_port_arch`，`pass_through_arch` 压薄至 `depth_m=1.42m <= 1.5m`，穿行 `<0.5s`，横向 `gable_wide` 屋顶、灯笼与风向标）、东北 L2 花庭面南敞亭**「山坡木凉亭」**（`harbor_hill_pavilion`，浅 `hip_pavilion` 亭顶北移覆盖禁入花窗背墙与茶台布景，南檐可视带 `cz=31..33` 排布面南长椅与石桌石凳全员零遮挡）与东岸观海角石基**「海港大灯塔」**（`harbor_grand_lighthouse`，~10.8m 高塔灯室与暖光灯火）；④ `IsleHarborPeers` 为视野内唤醒的户外远端旅人同步启用 `voxel_occlusion.gdshader` 遮挡轮廓（屏外休眠与室内立即关闭，零额外绘制开销）。
  - **验证**：`isle_harbor_phase1_check.gd`、`isle_harbor_wave2a_social_econ_check.gd`、`isle_harbor_wave2b_multiplayer_check.gd`、`isle_harbor_phase5_buildings_check.gd`、`valley/harbor-worker` `npm run typecheck && npm test`、`python3 valley/tools/verify_harbor_multiplayer_e2e.py`（并发真实 Godot × 本地 Wrangler 全链路）及 `python3 valley/tools/record_harbor_multiplayer_qa.py` 实机 Metal `Forward+` `1320×828` 4 镜多人视频（`430` 帧 `PURE_BLACK_PX = 0`，关键帧目视核验通过）。
- **口袋、生活印记与一键番茄专注**：口袋容量 `20/30/40`（`3,000 / 5,000` 印记），支持拖拽移位/合并/交换与数量拆分。广场终端机（`IsleNookStopModal`）剥离签到与兑换，纯作单页储蓄终端（ABD，`checkin_retired`，月息 `0.05%`）。掌机「生活印记」（`nook_miles.json` v3：`6/25/19`）统一承接初到随记（6 步共 `1,500` 印记）、每日 3 张应季风物笺（19 种天气/生态加权模板，每张 `200` 印记、领完即止不补牌、集齐加盖 `PLUS_FULL_CLEAR_BONUS = 100` 尾章，每日 `700` 印记封顶 + `MAX_DAILY_REROLLS = 1` 免费换笺）、印章册（25 个防刷里程碑）和兑换目录（`MILES_CATALOG` 14 项：移除金币券与冗余工具包，10 项地形许可合并为 4 项打包许可，新增 `reaction_pack_daily` 解锁 `cheer/sing/sweat/idea` 4 个进阶表情）。`lint_valley_contracts.py` 已新增禁用 `里数`/`里程+`/`里程兑换` 门禁。左上角关闭常驻红点，主角入睡或 `05:00` 跨日自动静默归档未盖印记并向 `observe.isle.life_marks` 只读暴露；顶栏新增零交互一键「专注」键帽（`15/25/45` 分钟 → `150/300/550` 印记，持久化于 `nook_miles` 且不干扰 `hero_life`）。
- **屋顶镶边色、湖区漂流瓶与可滚动对话（`26a8252` / `fc14179`）**：住宅改建「外观」页新增「镶边」（`exterior.roof_alt_color`，主题默认 + 6 色共 7 色块），覆盖全部 7 种屋顶与侧翼屋脊。湖区 4 种布局补齐南岸 BFS 可达的每日配方漂流瓶回退；`IsleDialogueBox` 支持 `>=24px` 可滚动选项窗口（`540×360..1320×828`）。
- **官方同局桌宠模式与 MaiBot 伴随（`IsleDesktopPetMode` / `IsleMaiBotCompanion`）**：登岛后从掌机第 2 页末位「桌宠」一键进入透明无边框置顶窗口，复用同局 `IsleKernel` 只读镜像主角姿态、换装、手持工具与头顶气泡，走独立透明安全像素化管线（`desktop_pet_pixel_post.gdshader` + `desktop_pet_pixel_upscale.gdshader`，6 档整数缩放 `180×204..520×660`，默认 `348×444`），挂起主岛/UI `SubViewport` 持续渲染（`UPDATE_DISABLED` 并在桌宠态缩至 `2×2`、返回小岛时将 `_pet_viewport` 缩至 `2×2`；同步暂停主岛/UI/世界装饰与室内外 `UgcContextChemistry` 纯视觉 `_process`；卸载已关闭的重型非驻留弹窗、`_character_studio` 与 `IsleItemThumbBaker` 内存缩略图缓存并在打开时无损懒重建；静默 `1.8s` 后自动从 `30 FPS` 降频至 `12 FPS` 且点击/悬停/行走/对话瞬间唤醒），而昼夜/生长/自主生活/Agent `look`/自动存档不中断。掌机「系统设置 → 麦麦接入」对接真实 MaiBot WebUI 与 Remote Desktop Pet v1 WS（按 `(save_slot, resident_id)` 隔离且不落盘密码/Cookie，桌面读屏与运行应用感知 `ValleyDesktopCaps` 默认关闭且支持 Windows/macOS/Linux X11 诚实上报、macOS CoreGraphics 窗口标题、多屏选择、发前缩略图/应用列表预览确认 `IsleDesktopConfirmOverlay` 与桌宠确认卡、30s 读屏看门狗、`WorkerThreadPool` 后台截屏编码与进程扫描（带撤权代数失效保护）、主动分享运行应用 `[桌面应用]`、macOS 录屏权限跳转与即时撤销），掌机底部「聊天」（`IsleCompanionChatModal`，不阻断 `hero_life`）与桌宠右键抽屉共用同一会话；伴随插件（`valley/tools/maibot_plugin/maivalley_companion/`）与 MCP `MAIVALLEY_COMPANION_MODE=1` 走只读不占租约（`acquire_lease=false`）及受控短租约（`<=30s`, `takeover=false`, `client_kind="maibot_companion"`），网关 `observe.isle.scene` 保留结构化 `activity` 字典并新增可读 `activity_label` 字符串。验证：`isle_desktop_pet_mode_check.gd`（`66/66`）、`desktop_pet_check.gd`（`52/52`）、`isle_maibot_companion_check.gd`（`133/133`）、`verify_maibot_companion_e2e.py`（`38/38`）与插件单测（`5/5`）。
- **r33 17 项实测打磨与 `MV-03` 相机跟随系统**：完成 `MV-01`（面对面谈话距离与防遮挡站位）、`MV-02`（室内外座椅重叠/空位解析与 `get_pick_aabb()`）、`MV-03`（左上角回中键帽 `mint`+LED 状态同步与原地解锁、户外自由镜头暖奶油离屏主角方向指示器 `>14px`/`>18px` 迟滞与含地形施工栏/色板的障碍避让、12s 无操作柔和自动回跟且区分玩家操作与自主行走/钓鱼，`isle_mv03_camera_follow_check.gd` `76/76`）、`MV-04`/`MV-05`（搭档交谈分层菜单「店务管理」「家园管理」「一起坐下」）、`MV-06`（存档管理严格单 Coral 主按钮）、`MV-07`（选址/户外摆放精确报错原因与成功后立即清提示）、`MV-08`（初到随记床灯判定 `home_bed_lamp_placed`）、`MV-09`（木雕工坊 `Esc` 还原来源 DIY 视图）、`MV-10`（锁定/装备物品全链路禁消耗禁出售禁赠礼保护）、`MV-11`（货架购买即时反馈）、`MV-12`（已解锁印记兑换卡隐藏赤字红字并显示下一步）、`MV-13`（DIY 可制筛选精准空态文案）、`MV-15`（外岛全图 `tile_map` 同步）、`MV-16`（手帐补齐首次捕获与外岛里程碑图标）、`MV-19`（晨报实时天气/雪季文案一致）、`MV-20`（首开弹窗可见缩略图插队预热与冷启动 `is_inside_tree()` 音效守卫）。
- **相册导出（`c65c4e6`）**：原生像素整帧保存，导出 2–4× 最近邻放大；桌面端优先系统另存对话框（回退 `图片/MaiValley`），Web 端通过 `OS.has_feature("web")` 走 `JavaScriptBridge.download_buffer` 下载 PNG。
- **护照册（`591dc28`）**：双生态皮面 hardcover（湖区松林绿 `#2F5240` + 古铜金 / 海岛港湾深蓝 `#2A4A66` + 香槟贝金），内嵌独立正交 `SubViewport` 实时 3D 体素证件照（拖拽/点击 5 档角度旋转），金箔称号牌切换前缀×后缀双列直选并支持滚轮与触控板双指滑动。
- **手势、4px 间距 UI 与 HUD 对齐（`aa4a081` / `d3ce23c` / `be29ebc` / `6a45263` / `54aa2f3`）**：相机、拍照与室内外装修支持触控板捏合缩放；相机与 6 个可滚动弹窗及 `SubViewport` 支持触控板双指纵向滑动（含捏合后 `150ms` 抑抖）；左上角 HUD 按钮与体力条高度统一为 `24px`（小窗）/ `30px`（紧凑）/ `36px`（桌面）。`IsleMillenniumTheme` 统一 4px 基准间距（`SP_4`–`SP_48`）、标准键帽高度（`24/28/36px`）与 `48px` 桌面 / `36px` 紧凑模块顶栏。`4831129` 新增自定义金额 ABD 存取款并缩短掌机提示；`54aa2f3` 延迟模拟触屏左键点击以区分轻点与平移/捏合（手势取消钓鱼蓄力）、跨双视口保护 `LineEdit`/`TextEdit` 焦点免误触 WASD、修复室外装修双倍平移、加固室内撤销栈并节流空闲重绘。
- **任天堂级五层寻路与礼仪移动系统**：① 语义代价与多目标单遍 A*（`IsleTileNav._cost_buf`：铺装路 `1.00`、草地/土地 `1.20`、花丛 `2.95` + 边缘净空偏置 `0.08`，二进制 `_walkable_bits` 保持零变更；`find_path_to_any_cell` 将寻找移动角色周围站位从 16–24 次 A* 合并为单遍搜索）；② 室内外任意角度拉绳平滑与同连通分量投影（室外保留桥/坡/跳崖/撑杆与 `>=45%` 铺路轮廓锚点并自动对正桥头轴线，室内 `IsleInteriorWalk` 升级为零分配 8 向 Octile A* + `0.36m` 家具转角安全拉绳；点击水边/崖外地面通过 `resolve_reachable_world_goal` 投影至同连通岸边并面向落点）；③ Pure-Pursuit 连续前瞻（带 $O(1)$ 转角防切边守卫）、到点平滑减速、角速度转向（`15.5 / 26.5 rad/s`）、8 向扇区迟滞与 `0.24s` 3D 挑檐微重算；④ 双向窄桥礼让与错身礼仪（`ResidentPassing.guide_isle_driven`：平地靠右弧线错身，`7.8m` 内窄桥/坡道低优先级角色退至桥头侧移 `0.94m` 驻足并好奇注视高优先级角色通过，发呆挡路自动礼貌侧让）。验证：`isle_nintendo_pathfinding_check.gd`（已改为 `dt` 驱动，不依赖 `--fixed-fps 60`）。
- **铺路无缝贴合（`d9ea560`）**：`op == "path"` 放宽广场护裙、机场/码头/海滩外围、河口岸边、桥头/坡道引道与南门前 2 格限制，仅保护建筑/设施本体；`meadow_grass.gdshader` 同高下铺路与石堤/广场/码头无缝相连不留草缝。
- **空间环境音景与后台白噪音陪伴**：`valley/tools/bake_nature_audio.py` 基于圆周 FFT + C1 零交接缝生成 35 个 Ogg Vorbis 音景资产（11 条 `19s–47s` 互质长周期环境底噪 + 24 条虫鸣/鸟啭/蛙声/水滴/林鸮短句，全链路施加 `3.65 kHz` Fletcher-Munson 耳道舒适凹槽，高频 `>3.5 kHz` 底噪占比 `<1.2%`、接缝跳变 `<0.001`）。户外空间听点绑定自由镜头焦点（`camera_rig.locked_target_pos`），按真实海岸/湖岸边缘（8 邻域交界）与瀑布/溪流/树冠距离驱动独立立体声子总线（海岛 `ocean_surf.ogg` 47s 复节奏涌浪 vs 湖区 `lake_lap.ogg` 34s 雪松栈桥拍水、`brook.ogg` 37s、`waterfall_mist.ogg` 19s，耳麦安全声像 `±0.22..±0.28`）。室内剖面联动 `get_open_window_ratio()` 与 `has_lit_hearth()`：拉合窗帘低通 `2150 Hz`、拉开窗帘放宽至 `3450 Hz` 并透入微弱室外雨声/水声（帐篷帆布 `2750 Hz`），点亮壁炉/炉灶叠加 `26s` `hearth_ember.ogg` 暖炉底声。居民脚步声与 3D 体素步态相位（`_voxel_stride_phase`）1:1 锁定并严格左右脚交替，支持室内外 13 种材质音色（草地 `grass`、泥土路/自然缓坡 `dirt`、干沙滩 `sand`、海岸湿沙 `wet_sand`、青石路/石桥石阶 `stone`、广场红砖/红砖桥阶 `brick`、实木地板/庭院木道 `wood`、码头栈桥/原木吊桥 `dock_wood`、织物地毯 `rug`、露营帐篷蔺草席 `mat`、红陶/石板地砖 `tile`、冬日积雪 `snow`、海面游弋 `swim`）及雨天水膜层与花丛拂叶层叠加，按角色独立冷却（零疾跑漏步、零双人互吞）并按距镜头焦点 3D 距离平滑衰减与微立体声偏置（`SFXStepL`/`SFXStepR`）；窗口失焦挂在后台时自动将 `SFX` 总线压低 `-7.5 dB` 并施加 `2450 Hz` 柔化低通，`Ambience` 保持 100% 饱满自然白噪音。13 种材质使用 [208 个实录片段](../godot/assets/footsteps/README.md)，每种分为 8 个步行、4 个奔跑和 4 个轻步片段。水中按慢游、快划、潜水选片，水膜与拂叶各有 8 个独立叠加片段。验证：`isle_ambient_soundscape_check.gd`（`92/92`）、`nature_check.gd`（`127/127`）。
- **稀疏环境 BGM 与 SMF `.mid` 音序器（`ValleyMidiSequencer`，`5c491d0` / `54aa2f3` / `26a8252` / `1d1964c`）**：直读标准 MIDI 并在 `Music` 总线以 5 个八度（`C2..C6`）纯谐波 `SWAR` 波表合成（`felt_piano`、`warm_strings`、`celesta_box`、`spruce_guitar`、`woodwind_flute`、`kalimba_noteblock`、`acoustic_bass`）。`1d1964c` 已移除 `starlight_over_quiet_water.mid`，现留 **3** 首内置环境配乐（`harbor_morning_breeze.mid` 3,583 B、`raindrops_on_the_eaves.mid` 3,576 B、`sunlight_through_the_pines.mid` 4,429 B）及 `user://music` 有效 MIDI，每轮各播一次且跨轮避重；另有 **12** 首黑胶四声部 `.mid`（`records/song_01..12.mid`，合计 15 个 `.mid` / `48,004 B`），留声机经 `step_16_pulsed` 驱动室内陶俑 16 步伴奏，隔壁房间过门施加 `2800 Hz` LPF + `-8.0 dB` 闷音（未闷音 `7600 Hz`），收起最后一台留声机自动停播。选档和报到期间不计时，进入日常生活等待 `90–180s`，曲间留 `7–14 分钟` 环境声，交互结束后等 `6s` 起曲；首曲按清晨（`05:12–11:00`）/白天/夜间（`19:30–05:12`）/雨天选曲（雨天八音盒、夜间吉他）；`6s` 渐入、末尾 `4s` 收声、演出/唱片/岛歌打断 `1.6s` 淡出，开曲不足 `45s` 被打断重用首曲等待，演出后至少 `60s` 起曲，桌面端经 `WorkerThreadPool` 后台预热波表。
- **资产与室内光照**：角色、26 项体素工具/节庆道具/雨伞定义（雨伞已恢复大号尺寸匹配 `umbrella_check.gd`）、昆虫、海产与环境鸟/蝴蝶均为 3D；仅鱼类、战利品鱼与衣物图标保留 2D 面片（`54aa2f3` 在 3D `voxel_rig` 空闲时短路隐藏 2D 精灵刷新）。无未拉窗帘窗户的房间隔绝室外昼夜光（帐篷始终按无窗处理）；室内相机保持统一像素参考尺度（`camera_zoom: 1.0`），扩建时房间真实变宽变深。帐篷花盆与信箱收束进 `3×3`（`±3.0m`）占地，并补齐 `furn_hay_bed` 坐卧高度与朝向。
- **着色器与跨端/网关加固（`54aa2f3`）**：`meadow_grass.gdshader` 移除有符号 `pow(x, 2.0)` 防止 WebGL2 NaN 黑点；`fireworks_sky.gdshader` 预计算 `TAIL_FALLOFF` 查找表消除每像素 88 次 `pow()`；`acnh_water` / `resident_occlusion` 补齐除零与零向量守卫；篝火火星共享网格材质并改为逆序就地回收。WS 中继加 `8 MiB` 分片帧上限、`2 MiB` / `1.5s` 慢 TCP 隔离与建流互斥锁；SDK 加 `8 MiB` 行上限、陈旧 PID 端口发现过滤、`JSONDecodeError` 保护及 `start_activity(room=None)` 内核默认透传；MCP 加 `waits_lock` 线程安全与 `both` 模式 `try_on`/`wait_action` 可选 `resident` 参数校验；切槽位已透传 `--resident-ws=`；网关清理 `resident_gateway_port.json` 前校验 PID 归属、限制/逐出空闲未认证连接、重置/停止时释放 `IsleAgentVision` 视口并在 `APPLICATION_PAUSED` 推进 `hero_life`。
- **住宅规格与核心配表**：玩家帐篷 `10.4×8.0m`（储物家具开 `40` 格）；蓝图 v2 任天堂尺度房间（`0d65dda`，全部 `camera_zoom: 1.0`，墙高 `5.6–6.3m`，夹紧 `w:[8,24] d:[6.5,17] wh:[5.0,6.6]`）：`fp_3x3` 主厅 `13.2×9.8`/侧室 `11.4×8.8`/2F&B `14.0×10.0`、`fp_4x3` 主厅 `16.0×11.6`/侧室 `12.8×9.6`/2F&B `16.0×11.0`/2F 侧室 `11.8×9.0`、`fp_4x4` 主厅 `18.4×13.0`/侧室 `14.2×10.6`/2F&B `18.0×12.2`、`fp_5x4` 主厅 `21.0×14.6`/侧室 `15.6×11.6`/2F&B `20.0×13.4`；旧版兼容 S1 `13.0×9.6m`（80）、S2 `16.0×11.6m`（120）、S3–S5 侧室各 `12.6×9.4m`（240/320/400）、S6–S7 二楼/地下室各 `16.0×10.8m`（800/1,600，扩容至 `5,000`），冰箱 `40`（所有储物家具均按占用格数计算）。配表（`assets/isle_data/` 共 16 JSON）：`items_core` 169 项（19 件零耐久工具）、`recipes_diy` 55 条（含开档初始 `diy_wardrobe` 与 `diy_vanity_mirror_desk`）、`critters_fish` 36 种、`critters_bugs` 30 种、`critters_sea` 32 种、`clothing_m5` 89 件服饰（`stall_daily_catalog` 63，原双件套全部拆分）、`cooking_recipes` 22 道、`crops` 6 种、`flower_species` 8 种、`gyroids` 9 族、`seasonal_events` 9 项、`nook_miles` v3（`6/25/19`）。音频与脚本规模：`assets/ambience/` 35 个 Ogg Vorbis 音景、`assets/footsteps/` 15 个 CC0 WAV（`4,382,436 B`）、`assets/music/` 3 个环境 `.mid` + `records/` 12 个黑胶 `.mid`（`48,004 B`）；PR #3 清理 Legacy V2 291 文件并合入公共海港 Phase 1–5 后，当前 `scripts/` 顶层 `45`、`scripts/isle/` `171`、`scripts/voxel_character/` `9`；`godot/tools/` `65` 个 `.gd`（含 `52` 套 `isle_*_check.gd`），另新增 `valley/harbor-worker/` Cloudflare Worker 房间服源码与测试。
- **掌机与 UI 架构**：上下对称翻盖双屏掌机共 **15 个应用**（第 1 页 8 个、第 2 页 7 个，末位为「桌宠 / 桌面陪伴」，底部硬件键区含「聊天」入口，已删除 `guide` 应用并支持非满页右键跨页回绕）。`MODAL_DEFS` 共 **34 项**按需懒加载（含 `companion_chat_modal` 及独立懒加载 `character_studio`）。`lint_valley_contracts.py` 现行共 **7 项**机械门禁（`M1`、`M2`、`M4`、`M5`、`M6`、`M7`、`M8`）。

## 性能与跨端渲染基准摘要（2026-12-20 实测）

完整过程与方法见归档 [maivalley-v1-roadmap-and-architecture.md](archive/maivalley-v1-roadmap-and-architecture.md)：

| 指标 | 优化前 | 优化后 |
| --- | --- | --- |
| `gl_compatibility` vs `forward_plus` 逐像素误差 | 双重伽马过曝 + UBO 溢出 | `MAE = 2.38 / 255`（P95 `3.00`），`instance uniform = 0` |
| 跨图 51 格 A* 寻路 / 不可达剪枝 | `36.30 ms` / `~420 ms` | `0.31 ms`（116.8×）/ `15.7 µs` |
| 空闲帧 HUD 重绘（200 帧） | 200 次 | 0 次 |
| 3D 体素角色 `MeshInstance3D` | 378 | 86（4.40×） |
| 稳态户外净显存（GLES3） | `+100.7 MB` | `+7.2 MB`（14.0×） |
| 主场景加载 / 稳态户外净静态内存 | `+180.9 MB` / `+292.2 MB` | `+16.5 MB`（11.0×）/ `+93.0 MB`（3.14×） |
| 启动期离屏烘焙节点 / 预挂载模态树 | `4,427` / `34` | `0` / `0`（全按需懒加载） |

## 近期关键提交（`c65c4e6`–`bf8a557`）

| 提交 | 变更摘要 |
| --- | --- |
| `c65c4e6` | 清零 2026-12-20 TODO 审计：总灯 commit-first、3 槽满返回 `slots_full` 与 `homestead_*` 迁移、Web 照片导出守卫、删除 4 个废弃弹窗与 `character_validator.gd`、移除 `M3` 门禁（`lint` 变为 `6/6`）、清理弹弓残余定义与测试。 |
| `591dc28` | 住民护照重做为双生态皮面册 + 实时 3D 体素证件照 + 双列称号直选，新增 `isle_passport_booklet_check.gd`。 |
| `0e249c0` | 离线微剧场（11 套微动作、好奇视线、雨伞/夜灯自动切换、多房间爱好发现）与双人共居（长椅共坐、挥手、门廊茶歇、店内微动作），新增 `isle_nintendo_autonomy_check.gd`。 |
| `d3ce23c` | 触控板双指纵向滚动支持（继 `aa4a081` 捏合缩放后覆盖相机与 6 个弹窗）。 |
| `be29ebc` | 统一左上角 HUD 按钮与体力条高度，消除跨尺寸垂直错位。 |
| `d9ea560` | 铺路无缝贴合石堤、广场、码头、海滩与引道。 |
| `37f1acb` | 扩展离线生活：`isle_personality_quirks.gd` 只读气质衍生、看镜头第四面墙互动、登门拜访与双人小游戏。 |
| `e2920d2` | 35 个互质零接缝空间自然音景（`bake_nature_audio.py`）、室内窗帘/炉火声学与失焦白噪音伴随模式，新增 `isle_ambient_soundscape_check.gd`。 |
| `7cbc0bf` | 重建 DIY 工作台 3D 模型（木工台钳、洞洞板工具与蓝图）。 |
| `45bd2b7` | 开启角色间碰撞、强制手持对应工具、新增铲子直接挖除岩石（`break_rock`）、下线工作台改色页签。 |
| `4831129` | 修复改建弹窗解析错误、收束帐篷信箱与花盆、新增自定义 ABD 存取款并精简掌机提示。 |
| `6eab947` | 所有储物家具开启储物（帐篷 40 格）并实行搭档单身唯一存在 24h 作息。 |
| `dabf8ad` | 仓库与冰箱容量改为按占用格数而非堆叠数量计数。 |
| `5c491d0` | 新增 `ValleyMidiSequencer` 与 `sunlight_through_the_pines.mid`，按稀疏节奏播放 `SWAR` 背景音乐。 |
| `6a45263` | 统一 `4px` 基准间距系统（`SP_4`–`SP_48`）与 EPD 界面布局节奏。 |
| `ed75af9` | 13 材质相位锁定左右脚脚步声、雨天水膜与花丛拂叶叠加。 |
| `9045cba` | 优化无 Agent 常驻自主生活、接地气日常目标与静候期微动作。 |
| `0fa19df` | 五层语义寻路、室内外拉绳平滑、Pure-Pursuit 与窄桥礼让，新增 `isle_nintendo_pathfinding_check.gd`。 |
| `54aa2f3` | 全栈无损修复与加固：WebGL2 着色器 NaN/LUT、触屏防误触、双视口焦点守卫、撤销栈、空闲重绘节流及 WS 中继/SDK/MCP/网关安全上限。 |
| `26a8252` | 搭档小屋扩至 `186` SKU（`160` 仓容、`24` 色花种、12 张黑胶四声部 `.mid` 与 `step_16_pulsed`/2800Hz 过门低通）、湖区漂流瓶南岸回退、搭档辨认化石与 24 化石 3D 摆放、`IsleDialogueBox` 可滚动窗口。 |
| `a8b650b`–`d991c74` | 自由木雕演进：`a8b650b` 参数化初版 → `ef15570` 三工位草案 → `f2b7208` 重建为全屏 3D 体素自由木雕工坊（5 种形状、3D DDA、4 种功能魂核、72 图元、`IsleUgcRegistry`）→ `d991c74` 修复 `KeycapState` 点击响应。 |
| `a3c6bc1` / `7e03f84` | 穿搭三端分工（衣柜 `IsleTailorModal` + `IsleVoxelFittingStage`、梳妆台 `ValleyCharacterStudio`、图案工坊 `IsleDesignModal`），开档赠送衣柜/梳妆台配方（`recipes_diy` 55），拆分双件套裙装（`clothing_m5` 89/63，小屋 `191` SKU）并重建 `clothes` 区 14 实体 3D 展位。 |
| `1ff0997` | 生活印记存折 v3（`6/25/19`、3 笺/日、+100 尾章、14 项专属兑换与 `里数`/`里程+`/`里程兑换` 禁用门禁）、纯单页 ABD 终端（`0.05%`）与 1 键番茄专注（`15/25/45`m）。 |
| `fc14179` | 住宅改建「外观」页新增屋顶镶边色（`exterior.roof_alt_color`，7 色块），覆及全部 7 种屋顶与侧翼屋脊。 |
| `1d1964c` | 环境 BGM 调度重做并移除 `starlight_over_quiet_water.mid`（留 3 首环境 `.mid`）、15 个 CC0 WAV 脚步/游泳音色库、字体与许可证更新、提交 `is_boundary_ridge` 与未自动加载的 `dev_presets/`。 |
| `0d65dda` | 下线 HHA/1–5★ 评分（保留存档兼容壳与自然解锁条件），落地蓝图 v2 任天堂尺度房间（`fp_3x3`–`fp_5x4`，统一 `camera_zoom: 1.0`）。 |
| `bf8a557` | 新增 `ValleyPetState`/`ValleyPetPresenter`/`ValleyResidentActor` 陪伴姿态与泪滴（已接 `ValleyPocketHud`）、`ValleyDesktopCaps`（待接线）及 `desktop_pet_check.gd`。 |

## M0–M9 基线阶段总表（2026-12-18 历史验收快照）

> 下表保留 2026-12-18 收口时数字；其中 `lint 7/7` 与 `16 套` 为当时结果，`c65c4e6` 后现行门禁为 `6/6`、里程碑基线检查为 `15 套`（全部 `isle_*_check.gd` 共 `36 套`）。运行代码与配表中「晴风」旧名已清零。各阶段历史明细见合并归档 [acnh-m0-m9-baseline.md](archive/acnh-m0-m9-baseline.md)。

| 阶段 | 核心范围 | 历史 Commit | 当时门禁 |
| --- | --- | --- | --- |
| Pre-ACNH 归档 | 早期 Stage 1–8 封存 | `306f9b1` | — |
| [M0](archive/acnh-m0-m9-baseline.md#m0) | 底座、原子事务、`112×96` 分块、A* 寻路 | `2cf784a` | `lint 7/7`, `M0 32/32` |
| [M1](archive/acnh-m0-m9-baseline.md#m1) | 4 岛型、船票开局、双屏掌机、千禧 UI | `40c4cf5` | `lint 7/7`, `M1 100/100` |
| [M2](archive/acnh-m0-m9-baseline.md#m2) | 工具轮盘、DIY、岩石/摇钱树、钓鱼捕虫、图鉴 | `3d010d9` | `lint 7/7`, `M2 79/79` |
| [M3](archive/acnh-m0-m9-baseline.md#m3) | 住宅扩建、真 3D 室内软装、经济循环、自由镜头 | `4d087a3` | `lint 7/7`, `M3 79/79` |
| [M4](archive/acnh-m0-m9-baseline.md#m4) | `IsleResidentGateway` (`19780`)、S0–S7 UGC、离线自治、社区/市政厅/桥坡/离岛 | `40b02cb` | `lint 7/7`, `M4 108/108`, `SDK 11/11` |
| [M5](archive/acnh-m0-m9-baseline.md#m5) | 衣坊、图案工坊、32 种潜水、周常访客与流星夜 | `d35f894` | `lint 7/7`, `M5 413/413` |
| [M6](archive/acnh-m0-m9-baseline.md#m6) | 1–5★ 评价、吉他夜演、美家评鉴 | `c79dc8f` | `lint 7/7`, `M6 215/215` |
| [M7](archive/acnh-m0-m9-baseline.md#m7) | 地形改造、孟德尔花卉、农耕料理、陶俑、咖啡角 | `c46441b` | `lint 7/7`, `M7 223/223` |
| [M8](archive/acnh-m0-m9-baseline.md#m8) | 春节/跨年旗舰节庆、旧 2D 管线、365 日压测、AI 演示 | `7ee7ff3` | `lint 7/7`, `M8 169/169`, `Demo 8/8` |
| [M9](archive/acnh-m0-m9-baseline.md#m9) | 归档工艺融合、角色工坊、窗帘、室外软装、晨报、海岸湿沙与去动森货币 `G` | `d8552a7` → `e52ec8f` | `lint 7/7`, 16 套 `1,667/1,667`, `SDK 11/11`, `Demo 8/8` |
