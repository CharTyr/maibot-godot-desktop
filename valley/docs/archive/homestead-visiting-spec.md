# MaiValley 多人联机「前往他人家园（实时串门）」实现规格书

> **归档状态**：V1–V4 原始实施规格归档（现行多角色串门规则见 [../maivalley-gameplay.md](../maivalley-gameplay.md#实时串门) 与 [../phase_progress.md](../phase_progress.md#实时串门-v1v4)，权威 wire 协议已合并至 [../../harbor-worker/README.md](../../harbor-worker/README.md#homestead-wire-v1)）
> 适用基线：`valley` 1.0 主线（现 `IsleSave v9` `34` 持久化模块 + `5` 临时模块、`MODAL_DEFS == 34`、`APPS == 16`、`lint_valley_contracts.py` `M1..M8` 7 项机械门禁）  
> 前置衔接：建立在 [家园营造（岛建）系统完整实现规格书](island-building-spec.md) 与 [多角色 Phase 1–5](multi-resident-plan.md) 数据结构之上  
> 关联文档：[工程准则](../../AGENTS.md) · [原创玩法决定](../maivalley-gameplay.md) · [待讨论的玩法](../TODO.md) · [海港房间服说明](../../harbor-worker/README.md) · [wire 协议](../../harbor-worker/README.md#homestead-wire-v1)

---

## 0. 核心拍板结论与全局硬约束

### 0.1 已锁定的六项产品决策

1. **首版形态与航站门槛**：聚焦**「主人在家开门迎客的实时串门」**（暂不做主人离线时的异步快照参观，零 R2 长期云存储依赖）。码头「水上航站」（`IsleAirportModal`）直接**共用现有的永久「海港航线通行证」**（`1,500` 印记一次性兑换，`0 G` 不可出售）——解锁后即可无限次免费「开门迎客（生成暗号）」与「前往他人家园（输入暗号）」，不另设新通行证，也不消耗单次远行券；严格仅限玩家手动点击码头 UI 触发，外部 Agent、MaiBot 伴随与本地自主模拟均不得自行开门或串门。
2. **迎客规模与在场角色**：单次最多接待 **8 位客人**（房间玩家硬上限 `cap = 9` 名玩家可控角色 + 主人家的常驻搭档 `starter_uchi`，全岛至多 **`10` 个体素角色**同场，天然匹配单桌 `8` 人上限的 UGC 桌游 `MAX_TABLE_PLAYERS = 8`）。延续**「客人可派遣当前操控的任意常驻居民（`traveling_cid`）独自登门拜访（客人方其余居民与搭档留守各自本岛继续日常），主人家的在场角色 + 搭档均在岛上活动并对客人可见」**；主人的搭档继续由主人本机（本地自主模拟或主人的外接 Agent）唯一权威驱动，向访客实时同步所在区域、移动、落座与气泡。
3. **天时真源与会话生命周期**：全员统一对齐主人家园当下的地区（海岛 / 湖区）、半球、时钟与确定性天气/潮汐；客人外出期间本岛开启 `main_tile_map.write_fence = true` 并延后 `05:00` 跨日结算至返航执行，访客场景开启 `session.is_ephemeral_scene = true`（`guest://` 绝不改写访客本地主岛存档）。迎客期间主人暂停全岛地形水系施工与建筑搬迁；主人主动关岛或断线超过 `50s` 保位重连窗口未归时，房间关闭并礼貌送全体客人安全返航回自家码头（地面未领走的托管物照常按 `harbor_escrow` 对账归还）。
4. **单客三档权限（`默认 / 协助 / 完全`）**：不搞繁琐细碎的单项勾选框；主人在场点击任意客人的公开护照名片（`IslePassportModal`），即可按其不可伪造的 RSA-2048 公钥短指纹 `fp_id`（`hb_<16hex>`）单独切换 **`默认 / 协助 / 完全`** 三档权限（并附「请离家园」与既有「屏蔽此人」），按 `fp_id` 自动记住非默认档熟人（下次重访免重设）：
   - **`默认`**：逛户外与开放公共设施（搭档小屋一楼四厅、自家咖啡馆、广场公告栏）、钓鱼 / 捕虫 / 潜海（体验海岛与湖区生态互补）、帮忙浇水、落座聊天与合影、开玩 UGC 棋牌桌游、户外合法空地 `0 G` 署名赠礼。
   - **`协助`**：在 `默认` 基础上，可进入主人私人住宅各房间（及搭档小屋二楼私人起居室）、帮忙采收果树与成熟农作、进行常规木石采集（严禁伐倒树木、严禁凿碎岩石、严禁挪动或收回主人家具）。
   - **`完全`**：在 `协助` 基础上，可协同布置、旋转、挪动或收放未锁定（非 `meta.locked`）的软装与花草。
   - **底层绝对保护红线**：无论授予何档权限，带 `meta.locked` 锁定标志的家具与花株、礼物/纪念品、正在使用中的座位/台面、全岛地形水系造陆与建筑搬迁，以及私人仓库（`storage_items`）、冰箱（`fridge_items`）、私人信箱收件、ABD 账户与 `<= 8192` 字主观 Markdown 角色档案（`villagers.documents`）始终受严格保护，绝不对外开放。
5. **搭档小屋跨岛消费**：客人在主人家的「搭档小屋」一楼，可用自己的本地 `G` 钱包购买服饰（红帘试衣间多部位穿搭结账直入客人自家 `IsleCloset`）与一楼实体陈列商品（家具厅与工具杂货厅的**实体孤品经主人客户端 `session.commit_op` 权威扣架，买走即空架并全房广播**）；前厅（`main`）向搭档卖东西换 `G` 也对客人开放（照常适用主人岛营业时间与「商业繁荣条例」收购加成，同时严格保留外来赠礼 `harbor_gift: true` / `sell_price_override == 0` 的 `0 G` 防刷钱洗白拦截；亲自捕获的异地生物计入本人捕获图鉴，受赠生物可饲养但不计入本人捕获纪录）。
6. **家园桌游、广场公告栏留言与手帐留痕**：打通家园室内外（`home_outdoor` / `home_indoor`）UGC 棋牌桌游联机对局；直接复用广场现成木制公告栏 `furn_bulletin_board`（初始 `id: "plaza_bulletin"`）与 `IsleMailboxModal` 承载**「家园留言」**页签（从公告栏打开时仅展示 `每日晨报` + `家园留言`，对访客物理隐藏/禁用主人私密的 `收件箱`）；送客/返航时向主客双方的本地 `IsleDailyLife` 各写入一条客观事实手帐，主观感想留给各自外接 Agent 自行决定是否记入角色档案。

### 0.2 架构与机械门禁红线（`lint_valley_contracts.py` M1–M8）

- **存档模块零新增（`M5 Gate A`）**：本功能不新增顶层存档模块（现主线随多角色 Phase 1–5 升至 `IsleSave v9`，固定 **`34` 个持久化模块 + `5` 个临时模块**）。熟人单客权限记忆表与跨岛购物回执内聚在既有 `nook_miles` 联机子结构；广场公告栏便签列表 `bulletin_notes` 内聚在既有 `mailbox` 模块。
- **弹窗与掌机应用上限不变（`M8`）**：`IsleUiRoot.MODAL_DEFS` 严格 **`<= 34`**，`IsleNookPhone.APPS` 严格 **`== 16`**。全程复用 `IsleAirportModal`（开门/串门入口）、`IslePassportModal`（单客三档授权与请离）、`IsleMailboxModal`（公告栏留言页签）与非模态 `IsleHarborOverlay`（房间暗号、在场人数与空间听觉聊天条）。
- **视觉、渲染与文案红线（`M1` / `M2` / `M6`）**：严守 `-28.5°` 面南舞台规则、纯黑禁令（`#000000` == 0）、桌面 `forward_plus` 与 Web `gl_compatibility` 1:1 对齐，以及双币文案（仅用 **`G`** 与 **`印记`**）与掌机 UI `<= 2` 层嵌套约束。
- **UGC 安全校验**：访客与房主交互中接收的任何远端 UGC 木雕蓝图、自定义图案与桌游盒包，必须在本地重跑 `IsleUgcValidator`（`S0–S7`）校验并受单岛 `256` 蓝图上限与桌游三档许可（`play_only` / `allow_copy` / `allow_remix`）保护。

---

## 1. 房间模型、动态多区域（Multi-Zone）与客户端会话解耦

### 1.1 `harbor-worker` 房间路由与迎客生命周期

在保持公共海港 `pub-1..99` 与私密海港房 `code-<PASSCODE>` 100% 兼容的前提下，扩展家园迎客房命名空间（`valley/harbor-worker/src/protocol.ts`、`lobby_do.ts`、`room_do.ts`）：

- **房间标识与暗号路由**：
  - 新增家园房间 ID 格式 `home-<CODE>`（如 6–8 位大写字母数字邀约暗号，由 `LobbyDO` 在房主请求 `POST /host_open` 时分配并绑定 `host_fp` 与当前 `snapshot_manifest_hash`）。
  - 房主默认单房玩家容量 `cap = 9`（1 名房主主角 + 最多 8 名访客主角），不进入海港公共分线 `GET /channels` 与 `auto` 匹配列表。
- **主客握手与房间关闭**：
  - `RoomDO` 持久化 `room_meta` 中的 `room_kind = "homestead"`、`host_fp`、`snapshot_manifest_hash` 与单客权限映射 `guest_tiers`（`Record<fp_id, "default" | "assist" | "full">`）。
  - 仅 `att.fp === host_fp` 可更新 `snapshot_manifest_hash`、修改 `guest_tiers`（`set_guest_tier`）、请离指定访客（`kick_peer`）或主动关岛（`close_home`）。
  - 房主意外断线同样享有 **`50s` `grace_sessions` 保位重连窗口**（期间访客留在岛上等待，暂停需房主权威裁定的写操作）；若房主在 `50s` 内重连则无缝续接，若超时未归或主动发 `close_home`，`RoomDO` 向全体访客广播 `home_closed`（附未领掉落物退回清单）并优雅关闭房间。

### 1.2 动态多区域（`zone`）泛化与空间听觉隔离

解除现行 `HarborZone = "outdoors" | "cafe"` 的二元硬编码，改为受控的家园区域标识：

| `zone` 格式 | 对应空间 | 准入档位 | 听觉半径与边界规则 |
|---|---|---|---|
| `"outdoors"` | 家园 `112×96` 户外全域（含海岛泳区） | 全体（`默认` 及以上） | 户外 `14.0` 格空间听觉裁剪；圈外仅发 `murmur` |
| `"cabin:main"` / `"cabin:left"` / `"cabin:clothes"` / `"cabin:right"` | 搭档小屋一楼四厅（前厅 / 家具 / 服饰 / 工具杂货） | 全体（`默认` 及以上） | 室内 `7.2 m` 听觉裁剪；按既有搭档小屋固定房间尺寸校验坐标 |
| `"cabin:upstairs"` | 搭档小屋二楼私人起居室（`14×10 m`） | **`协助` / `完全`** | 室内 `7.2 m` 听觉裁剪；权限降回 `默认` 且仍在该区时礼貌退回户外门前 |
| `"home:main"` / `"home:back"` / `"home:left"` / `"home:right"` / `"home:upstairs"` / `"home:basement"` | 主人住宅各室（含帐篷或蓝图 v2 `fp_3x3`–`fp_5x4` 动态尺寸） | **`协助` / `完全`** | 室内 `7.2 m` 听觉裁剪；边界按房主快照声明的各室实际宽高校验 |
| `"cafe_shop"` | 主人家园已建成的咖啡馆室内 | 全体（`默认` 及以上） | 室内 `7.2 m` 听觉裁剪；复用 `26.0×20.0 m` 壳体边界 |

- **门外在场感知复用**：任一可进屋建筑内有人时，户外对应建筑窗户亮起暖光，门楣复用 `IsleWorldBubbleOverlay` 显示「屋内 N 人」。
- **室内私物红线**：访客在他人室内严禁随意丢弃地面物品；仅获 `完全` 档授权的客人可在允许协助软装的区域调整未锁定陈设。

### 1.3 客户端联机会话解耦（`IsleKernel` & `social/*`）

将客户端现行 `is_on_harbor()` 拆分为清晰的两层语义：
- `is_multiplayer_active()`：当前处于公共海港、自家开门迎客（`HOST_HOME`）或拜访他人家园（`VISIT_HOME`）任一联机态——统一驱动 `IsleHarborNetClient`、`IsleHarborPeers`、`IsleHarborOverlay` 与 `IsleHarborWakeThrottler`。
- `is_away_from_main_island()`：处于单人外岛、公共海港或 `VISIT_HOME`——启用主岛 `write_fence` 与跨日延后结算；而 **`HOST_HOME` 下主人仍留在本岛 `main_tile_map`**，仅挂上「迎客期禁止地形水系改造与迁屋」轻量门禁，日常走动、进屋、钓鱼、打桌游、收发权威变更正常落盘本岛 `IsleSession`。

---

## 2. 白名单公开家园快照、分块传输与主人搭档同步

### 2.1 严格白名单「公开家园视图投影」

房主客户端从本地 `IsleSession` 提取公开快照时，严禁整体序列化 `IsleSave`；必须通过显式白名单构造函数生成公开数据，物理阻断任何隐私与凭据外泄：

- **允许导出的公开字段（白名单）**：
  - 家园元信息：`island_name`、`hemisphere`、当前时钟偏移/季节快照与确定性天气种子、`landmarks`（含 `gen_params`、码头/广场/建筑锚点、动态 `river_mouths`）、`town_hall`（岛旗 `16×16` 像素、16 拍岛歌、当前生效条例 `active_ordinance`）。
  - 地形与基建：`112×96` 4 张网格（`ground` / `height` / `path` / `chamfer`）、`bridges`、`ramps`。
  - 建筑与室内：主角住宅外立面与各室公开布局（房间尺寸、壁纸地板、顶灯/窗帘开关、室内陈设列表并剥离储物柜内部物品）、搭档小屋位置/五室陈列架实时库存快照（含售罄状态与展位价格）、自家咖啡馆位置。
  - 户外物体与生态：`tile_map.placements`（户外家具、栅栏门开关态、`host_pid` 桌面承物子槽位、桥梁/坡道家具，保留 `meta.locked` 作为客户端只读提示）、`trees`（树种、4 阶树龄、挂果态）、`flora_genetics`（花色与湿润态）、`farming`（作物阶段与干湿土态）、`rocks_dig`（矿石位与 `cleared_ambient_flora`）、`gyroids`。
  - 创作与角色外观引用：场上实际引用到的 `designs`（铺地/岛旗/路标/摊棚图案）、`ugc_registry` 木雕蓝图哈希、`tabletop_boxes` 公开摘要哈希（若为 `play_only` 严格不传编辑源包）、房主主角与搭档的公开名片字段及 `VoxelPaintBook` 外观哈希。
  - 广场公告栏：`mailbox.bulletin_notes` 公开便签列表。
- **物理剔除字段（绝对黑名单）**：
  - `nook_miles.harbor_identity.priv_pem`（RSA-2048 私钥）、本地拉黑名单、`harbor_escrow`、`pending_tabletop_gifts`；
  - 主角与搭档的 `villagers.documents`（`<= 8192` 字主观 Markdown 档案）、私人身心内部计数、好感内部账本；
  - `home.storage_items`（家庭仓库）、`home.fridge_items`（冰箱）、`home.loan_balance`、`renovation.temp_escrow_items`、`migration_overflow`；
  - `pockets`、`tool_ring`、`wallet`、`mailbox.letters`（私人收件箱与附件）、`resident_gateway` 本地鉴权令牌及 MaiBot 伴随连接态。

### 2.2 `<= 24 KB` 内容寻址分块打包（复用 `/blob/:hash`）

为在不引入 R2、不突破现行 `MAX_BLOB_BYTES = 24,576 B`（`24 KB`）的前提下传输完整 `112×96` 家园，公开快照拆为 **1 份根清单（`HomeSnapshotManifest`）+ 若干内容寻址子块**：

1. **`terrain_chunk` Blob（`<= 24 KB`）**：对 `ground`、`height`、`path`、`chamfer` 四张 `10,752` 格字节表执行行优先行程编码（RLE）后打包为紧凑 JSON（同质草地/水面/高程连续段极长，RLE 后典型体积仅 `3–9 KB`），附带 `bridges`、`ramps` 与 `landmarks`。
2. **`outdoor_world_chunk` Blob（按需 `1..N` 块，每块 `<= 24 KB`）**：承载户外 `placements`、树木、花卉、农畦、岩石与已清地表草花；超出单块阈值时按 Acre 行带确定性切分。
3. **`interiors_and_shop_chunk` Blob（`<= 24 KB`）**：承载主角住宅外立面与各室公开陈设、搭档小屋当日展架清单及广场公告栏 `bulletin_notes`。
4. **细粒度资产 Blob（天然全局去重）**：角色 `VoxelPaintBook`、UGC 木雕蓝图（`<= 8 KB`）、自定义图案集与桌游盒包直接沿用各自既有 SHA-256 Blob，修改单件院落家具或更新售罄展位时仅需重传变动的子块与极小的根 Manifest（`< 2 KB`），无需重传地形或 UGC 资产。

### 2.3 主人常驻搭档（`starter_uchi`）同步

- 房主客户端在 `HOST_HOME` 会话中继续运行 `starter_uchi` 的本地日程/看店/外接 Agent 行为，并按与玩家相同的 `4 Hz` 航点节流（`peer_npc_move` / `peer_npc_state`）上报 `starter_uchi` 的 `zone`、坐标、航点、手持物、落座与气泡。
- `RoomDO` 将 `starter_uchi` 的紧凑状态保存在房主会话关联状态中（断线重连随房主恢复，不占 8 名访客席位），向同 `zone` 访客广播；访客端由 `IsleHarborPeers` 使用同一套分帧水合与屏外骨骼休眠机制渲染。

---

## 3. 单客三档权限与主人端权威世界变更

### 3.1 三档权限行为矩阵

| 交互类别 | `默认`（新客初访） | `协助`（熟人帮手） | `完全`（挚友共建） |
|---|---|---|---|
| 户外漫步、坐长椅、开关户外可互动小件、聊天、合影 | 允许 | 允许 | 允许 |
| 进入搭档小屋一楼四厅、自家咖啡馆、看广场公告栏与写留言 | 允许 | 允许 | 允许 |
| 并排钓鱼、捕虫、海岛潜海（计入访客本人捕获图鉴） | 允许 | 允许 | 允许 |
| 持水壶帮农畦与花株浇水、户外空地 `0 G` 署名地上赠礼、开玩 UGC 桌游 | 允许 | 允许 | 允许 |
| 搭档小屋一楼买服饰、买实体陈列孤品、前厅卖货换 `G` | 允许 | 允许 | 允许 |
| 推门进入主人私人住宅各室、搭档小屋二楼起居室 | 禁止（门前提示主人未开放） | **允许** | **允许** |
| 摇果树收果、收获成熟农作物、非破坏性砍木头（最多 3 斧不伐树）/ 敲矿石（不碎石） | 禁止 | **允许** | **允许** |
| 协同摆放、挪动、旋转或收回**未锁定**（`!meta.locked`）的软装与花草 | 禁止 | 禁止 | **允许** |
| 触碰 `meta.locked` 锁定物、伐倒树、凿碎石、改地形水系、搬建筑、读私信/仓库/冰箱/主观档案 | **永久禁止** | **永久禁止** | **永久禁止** |

- **UI 与持久化**：主人点开在场客人 `IslePassportModal` 时，显示紧凑三段式档位键帽 **`[默认] [协助] [完全]`** 与 **`[请离]`**；设为 `协助` 或 `完全` 的 `fp_id` 自动记入 `nook_miles` 内的 `trusted_guest_tiers`（LRU 上限 `128` 条，切回 `默认` 即移出以保持零冗余 diff），该客人下次凭暗号登门时自动恢复对应档位。

### 3.2 权威结算链路（防并发刷物与存档分叉）

- **自然生物捕获（本地生成 + 状态广播）**：钓鱼、捕虫、海岛潜海不消耗主人持久化存档中的固定资产；访客本地判定捕获入包，同时经 `RoomDO` 向同区玩家广播挥网/提竿展示动作。
- **修改主人存档的操作（房主客户端 `IsleSession` 唯一权威）**：
  1. 访客触发浇水、采收果蔬、敲石砍木或（`完全` 档）软装摆挪时，客户端不直接改本地状态，而是向 `RoomDO` 发送带 `req_id` 的 `home_op_req`。
  2. `RoomDO` 先行校验访客在场、同 `zone` 及 `guest_tiers[fp_id]` 档位合规（不合规则直接拒绝，零打扰房主），通过后转发给在线房主。
  3. 房主客户端二次校验目标存在、未锁定（`!meta.locked`）、未被占用且符合距离/状态约束，调用 `session.commit_op(guest_fp, ...)` 原子落盘：
     - 若产生收获物（如果实、农作、木材、矿石），由房主端裁定精确产出列表随 `home_op_ack` 发回该访客入包（访客侧做 `req_id` 幂等入包）；
     - 同时向房间广播轻量增量 `home_world_patch`（更新湿土、空果树、已收农畦或家具新位姿），并异步刷新变更子块 Blob 与 `snapshot_manifest_hash` 供晚到的新访客同步最新面貌。

---

## 4. 搭档小屋孤品交易、家园桌游、广场公告栏留言与 Agent 协同

### 4.1 搭档小屋跨岛购物与前厅收购

- **红帘试衣间选购（`cabin:clothes`）**：服饰与染色目录不限量，访客按主人店当日选品在本地扣减 `G` 后直接写入自家 `IsleCloset`。
- **一楼实体陈列孤品（`cabin:left` 家具厅 & `cabin:right` 工具杂货厅）**：
  - 采用带 `tx_id` 的两阶段防丢防重协议：访客点击购买时先在本地 `nook_miles` 联机交易托管槽记录预扣 `G` 并发出 `shop_buy_req(tx_id, unit_id, price_g)` → 房主客户端在 `session.commit_op` 中校验该 `unit_id` 仍在架且价格一致，将其原子标记为已售出空架并返回批准回执 → 访客收到批准后正式核销托管 `G`、物品入包，同时全房收到展位空架增量；若已被他人抢先买走或房主掉线超时，返回拒绝/超时回执，访客预扣 `G` 全额无损退回。
- **前厅出售换 `G`（`cabin:main`）**：
  - 访客在主人搭档小屋前厅可打开出售面板，收购单价按主人岛当前生效规则计算（若主人开启「商业繁荣条例」`bell_boom` 则同享 `+20%` 收购价）。
  - 严格复用防洗白校验：凡带 `harbor_gift: true` 或 `sell_price_override == 0` 的外来赠礼、锁定物品、纪念品、通行证、兑换券与选址套件一律禁售或 `0 G` 拦截。

### 4.2 家园室内外 UGC 棋牌桌游

- 扩展 `RoomDO` 桌游会话校验：在家园房间（`room_kind === "homestead"`）中允许在 `"outdoors"`、`"home:*"`、`"cabin:*"` 与 `"cafe_shop"` 开桌（衔接 `IsleTabletopWorldBridge` 已预留的 `home_outdoor` 与 `home_indoor` 场地），既可点选桌上/地面已摆出的桌游盒家具开局，也可从口袋直接开桌。
- 完整沿用 `RoomDO` 权威规则裁定、每席私有底牌裁剪、`ensure_blobs_uploaded` HTTP 200 门禁、三档授权（`play_only` / `allow_copy` / `allow_remix`）与 `control_gen` 玩家接管抢占。

### 4.3 广场公告栏留言（`furn_bulletin_board` × `IsleMailboxModal`）

- **复用现有实体与弹窗**：直接复用家园广场初始木制公告栏家具 `furn_bulletin_board`（`id: "plaza_bulletin"`，支持主人移位；若被主人收起未摆在户外则自然无入口）及现有 `IsleMailboxModal`（`MODAL_DEFS` 保持 `34` 不变）。
- **访客隐私隔离与便签结构**：
  - 从 `furn_bulletin_board` 交互进入时，`IsleMailboxModal` 以**公告栏模式**打开，仅呈现 **`每日晨报`** 与 **`家园留言`** 两个页签；在 `VISIT_HOME` 下物理隐藏并禁用 Tab 0 `收件箱`，且公开快照从源头不包含 `mailbox.letters`。
  - `IsleMailbox` 新增持久化数组 `bulletin_notes`（定长保留最新 `32` 条，单条正文 `<= 120` 字，剥离控制字符；字段含 `note_id`、`author_fp`、`author_name`、`author_home`、`utc_ms`、`game_date_label`、`text`）。
  - 主人与所有在场客人（`默认` 档即可）均可贴新便签（经 `RoomDO` 发言速率桶限流与黑名单校验后由房主端 `commit_op` 落盘并广播）；主人可删除任意便签，客人可删除自己留下的便签；本地被屏蔽的 `author_fp` 便签在渲染与 `observe` 中自动隐藏。
  - 主角与搭档既有散步至公告栏的 `"bulletin_read"` 行为保持兼容，并向 `IsleResidentGateway` 的 `observe.isle.bulletin_notes` 暴露最近便签供外接 Agent / MaiBot 感知。

### 4.4 AI Agent / MaiBot 协同与双向事实手帐

- **控制权隔离**：主客双方的外接 Agent / MaiBot 伴随各自仅能观察与操控自家角色（客人的 Agent 仅控客人 `clover`；主人的 Agent 分别控主人 `clover` 或 `starter_uchi`），统一复用 `IsleHarborWakeThrottler`（空间听觉裁剪、防抖合批、查看抽签、定向 `@名字` 优先唤醒与 `speech_gen` 玩家打字抢占）。
- **双向客观手帐**：串门结束（客人返航或主人关岛送客）时，客人与主人的 `IsleDailyLife` 分别浓缩写入 1 条客观事实记录（客人侧记「前往某某家园做客，见到谁、合影/收获/桌游/留言」；主人侧记「开门招待了哪几位客人、收送礼物/合影/新留言」），绝不自动改写 `villagers.documents` 主观档案。

---

## 5. 分批次推进与验收矩阵（Batch V1–V4）

1. **批次 V1 · 联机会话通用化与动态多区域房间底座**
   - `harbor-worker` 新增 `home-<CODE>` 迎客房路由、`host_fp` / `cap = 9` / `guest_tiers` / `close_home` / `kick_peer` 及动态多 `zone` 边界与空间听觉隔离；客户端将 `is_on_harbor()` 解耦为通用联机会话（`HARBOR` / `HOST_HOME` / `VISIT_HOME`）。
   - 验收：`valley/harbor-worker` 单测扩充 + `godot/tools/isle_home_visit_session_check.gd`（且既有海港 Phase 1–6 与桌游回归全绿）。
2. **批次 V2 · 白名单公开家园快照分块同步、航站迎客与搭档同步**
   - 实装白名单公开家园快照提取器（附隐私黑名单零泄漏断言）、地形 RLE + `<= 24 KB` `/blob/:hash` 分块上传拉取、`IsleAirportModal` 共用 `harbor_pass` 开门/输暗号登门、访客 `is_ephemeral_scene` 原地换图及主人 `starter_uchi` 实时同步。
   - 验收：`godot/tools/isle_home_visit_snapshot_privacy_check.gd`（强断言私钥/档案/仓库/私信零字节外泄）。
3. **批次 V3 · 单客三档权限（`默认 / 协助 / 完全`）与房主权威世界变更**
   - 在 `IslePassportModal` 落地单客三档切换、熟人 `fp_id` 记忆与请离；打通跨岛钓鱼/捕虫/潜海，以及经房主 `IsleSession` 权威裁定广播的浇水、协助采收与完全档未锁定软装共摆（含迎客期主人大施工暂停保护）。
   - 验收：`godot/tools/isle_home_visit_permissions_check.gd`。
4. **批次 V4 · 搭档小屋孤品交易、家园桌游、广场公告栏留言与全链路 E2E**
   - 打通搭档小屋跨岛买衣、一楼实体孤品两阶段扣架空架、前厅收购（含条例加成与 `0 G` 赠礼拦截）、家园室内外桌游开局、`furn_bulletin_board` × `IsleMailboxModal` 公告栏留言页签及主客双向 `IsleDailyLife` 手帐记录。
   - 验收：`godot/tools/isle_home_visit_commerce_bulletin_check.gd`、`python3 valley/tools/verify_home_visit_multiplayer_e2e.py`（多 Godot × 本地 Wrangler 全链路）+ Metal `Forward+` 实机视频 QA + `lint_valley_contracts.py --with-godot` `7/7` 全绿。
