# MaiValley 家园营造（岛建）系统完整实现规格书

> 状态：**批次 A–D 已完成验收** · 2026-12-26（2026-12-29 同步主线基线；后续联排共墙、天台登顶与 `224×192×12` 1m 方块自由砌筑 `IsleVoxelBlocks` 演进见 [acnh_phase_progress.md](acnh_phase_progress.md#世界操作与表现)）
> 适用基线：`valley` 1.0 主线（现 `IsleSave v9` `34` 持久化模块 + `5` 临时模块、`MODAL_DEFS == 34`、`APPS == 16`、`lint_valley_contracts.py` `M1..M8` 7 项机械门禁；本规格首版在 v8 落地，随后随多角色 Phase 1–5 平滑升至 v9）  
> 关联文档：[工程准则](../AGENTS.md) · [原创玩法决定](maivalley-gameplay.md) · [实现进度账本](acnh_phase_progress.md) · [角色接入说明](../tools/resident_agent/README.md)

---

## 0. 核心拍板结论与全局硬约束（不可违背）

### 0.1 已锁定的四大产品决策

1. **画布与群岛造陆**：底层保持 **`112 × 96` 格**（`7 × 6 = 42` 个 `16 × 16` acre，单格 `2.0 m`，层高 `1.32 m`，高程 `L0..L3`）不变；开局提供**地貌（海岛 / 湖区，各 6 套模板）+ 有效陆地占比（迷你 / 小型 / 中型 / 大型 4 档）+ 山势起伏 + 水系丰沛度**生成参数；施工支持**向海面/湖面填地块造陆**与**挖陆成海/成湖**，小陆地占比存档天然呈现「小群岛」体验并允许玩家自由扩岛、连岛或切分群岛水道。
2. **自由镜头直刷 + 直接消耗资源施工**：开启营造模式后，全程采用 **RimWorld 自由漫游镜头 + 鼠标光标直刷 / 按住拖拽连铺 + 64 步事务级 Undo/Redo**（彻底取消“远距必须主角 A* 走过去逐格挥铲”的限制）；耗材类施工**直接从「主角随身口袋 + 家庭仓库（非锁定格）」自动扣减材料**，Undo 原路无损退回。
3. **印记解锁许可 + 桥坡彻底改为工作台家具**：保留掌机「生活印记」4 项地形打包许可（清理废弃的旧 10 项单买 JSON）；**桥梁（5 款）与坡道（4 款）彻底改为 DIY 工作台可制作、户外摆设工作台可直接 3D 预览摆放 / 旋转 / 拖拽挪动 / 收回的家具型物品**，废除旧版「木工募捐桩 + 次日 `05:00` 落成 + 自动盲拍选址」流程（旧存档无损自动迁移）。
4. **「公共格局归玩家，个人庭院可共建」**：地形水系、造陆、公共路网、桥坡、住宅搬迁严格仅限玩家操作；主角住宅与草地搭档小屋各自拥有固定划界、随屋迁移的**个人庭院（`yard:hero` / `yard:partner`）**，支持户外摆件一键**锁定（`locked`）**，外部 Agent / MaiBot 可在对应角色个人庭院内布置未锁定软装、照料花木或提交庭院草案。

### 0.2 架构与机械门禁红线（`lint_valley_contracts.py` M1–M8）

实现全过程必须 100% 遵守以下硬约束，严禁突破：

- **存档模块零新增（`M5 Gate A`）**：本功能不新增顶层存档模块（现主线随多角色 Phase 1–5 升至 `IsleSave v9`，固定 `34` 个持久化模块 + `5` 个临时模块）。保留 `"construction"` 模块槽位作为旧档迁移与兼容壳；新增状态全部内聚在既有 `tile_map`（`landmarks` / `placements` / `bridges` / `ramps`）、`homes`、`villagers`、`nook_miles`、`terraforming` 模块内。
- **弹窗与掌机应用上限不变（`M8`）**：`IsleUiRoot.MODAL_DEFS` 严格 **`<= 34`**，`IsleNookPhone.APPS` 严格 **`== 16`**。不新增弹窗类到 `MODAL_DEFS`，不新增掌机 App；统一复用掌机第 2 页既有 `designer`（「施工」）浮动底栏 `IsleTerraformingBar` 与既有全屏覆盖层 `IsleOutdoorDecorUi`。
- **固定镜头面南舞台铁律（`-28.5°` 朝北斜俯视）**：所有新增户外带顶建筑（凉亭、花廊、市集摊位）严禁整顶透明淡出/抖动，严禁突破 4 焦点 X-Ray 预算；可走入/可落座区必须位于南檐可视带内（站立 `<= 1.5 m`、落座 `<= 2.9 m`），可穿行拱门（`pass_through_arch`）进深必须 **`<= 1.5 m`** 且采用左右双柱复合碰撞盒。
- **跨端渲染与纯黑禁令（`M1` & `M2`）**：所有新 JSON 颜色、材质、Shader、UI 绘制严禁出现不透明纯黑 `#000000`；Shader 改动须同时兼容桌面 `forward_plus` 与 Web `gl_compatibility`（`instance uniform == 0`，无有符号负数底 `pow()`）。
- **零工具耐久与双币隔离（`M5` & `M8`）**：所有物品 `durability_max == 0`；货币仅用 **`G`** 与 **`印记`**（严禁出现 `铃钱`/`里数`/`里程+`/`里程兑换`）；凡挂入 `IsleNookStop.MILES_CATALOG` 的物品 `sell_price` 必须为 `0`，且可摆放家具不得带 `"unsellable"` 标签（用 `sell_price: 0` + `"no_sell"`）。
- **网关三端动词对齐（`M4b`）**：任何网关动词或参数扩展，必须同步更新 `isle_resident_gateway.gd`、`mai_valley_resident_sdk.py`、`mai_valley_mcp.py` 与 `valley/tools/resident_agent/README.md`，并重跑 `build_resident_agent.py`。

---

## 1. 地图生成参数、小群岛模板与「填水造陆」系统

### 1.1 开局地图生成参数规格（`IsleOnboardingUi` & `IsleIslandGen`）

#### 1.1.1 数据结构（存于 `tile_map.landmarks["gen_params"]`）

```json
{
  "region": "island",
  "layout_idx": 0,
  "land_scale": "medium",
  "relief": "balanced",
  "water_density": "balanced"
}
```

| 字段 | 合法枚举值 | 默认值（缺省回退） | 语义说明 |
|---|---|---|---|
| `region` | `"island"` \| `"lake"` | `"island"` | 海岛（四周环海 + 沙滩/礁石岸）或湖区（西/北/东三面山脊 + 南向淡水大湖） |
| `layout_idx` | `0..5` | `0` | 每种地貌提供 **6 套**候选布局（海岛 `0..3` 默认参数保留原河口方向，湖区六套共用岸线和高程生成流程） |
| `land_scale` | `"mini"` \| `"small"` \| `"medium"` \| `"large"` | `"medium"` | 可活动陆地占可用内圈面积目标比：`mini` `24%–30%`（小群岛）、`small` `38%–45%`、`medium` `56%–64%`、`large` `72%–78%` |
| `relief` | `"flat"` \| `"balanced"` \| `"alpine"` | `"balanced"` | `flat`：以 L1 为主、仅局部单层 L2；`balanced`：现行 L1/L2/L3 比例；`alpine`：扩大 L2/L3 阶梯台地与叠瀑落差 |
| `water_density` | `"sparse"` \| `"balanced"` \| `"abundant"` | `"balanced"` | 控制内陆河道分支数、池塘数量及群岛水道宽度（`abundant` + `mini/small` 生成多水道群岛） |

> **生成与读档**　`IsleIslandGen.generate_island` 保留末尾可选字典 `gen_params = {}`。新建海岛或湖区与登记预览共用同一套生成逻辑。海岛布局 0–3 的中型、均衡山势、均衡水系保留原河口、机场与广场位置，岸线和植被按新规则生成。已有海岛读档沿用保存的地形。已有 `lake_gen_v2` 湖区直接加载保存的地形。

#### 1.1.2 新增布局模板清单（`0..5`）

- **海岛 `LAYOUT_NAMES`**：
  - `0`: `"双南河口 · 经典地形"`（既有）
  - `1`: `"南东曲水 · 暖湾半岛"`（既有）
  - `2`: `"南西双崖 · 叠瀑林岛"`（既有）
  - `3`: `"月牙环心 · 星洲海岛"`（既有）
  - `4`: `"珊瑚群礁 · 散落星屿"`（**新增**：主岛居中偏南承接码头与广场，北/东/西散落 3–4 座由 `2–4` 格浅海水道分隔的独立珊瑚沙洲子岛）
  - `5`: `"双湾长堤 · 潟湖沙洲"`（**新增**：狭长沙堤环抱中央平静浅海潟湖，适合造桥连堤与水上聚落）
新海岛的南岸以水上飞机码头为中心，两侧沙湾深浅随模板变化。双排泥土路绕过海湾进入村落，椰树分列沙滩两侧。经典四套海岛分别保留双南河口、东向河口、西向河口和环心河道，外岸采用不同半径的岩岬和沙湾。群岛水道在撑杆落点附近保持直线，向远岸逐渐弯曲。珊瑚群礁以连续小岬分隔沙洲，双湾长堤保留北侧潟湖与南侧沙堤。

海岛广场南侧预留两处 `3×3` 宅地，各带一排入口。登记当天的刷新避开这两处用地和入口。初始树枝、石子、杂草、十枚贝壳和每日漂流瓶均按机场步行范围选点。之后贝壳可出现在能撑杆或跨一级岩壁抵达的沙滩。若地形改变导致天然贝壳无法抵达，跨日结算会在有空位时将其移回可达沙滩，保留编号和数量，玩家丢下的物品留在原地。群岛的钓鱼栈桥可设在子岛，椰树避开桥头。

- **湖区 `LAKE_NAMES`**：
  - `0`: `"松岚湖"`（西岸林塘和东侧高山塘分别汇入两处湖湾，清浅水系只保留东溪）
  - `1`: `"双溪湖"`（东西两溪夹着谷地，纵横水系在两侧增设支流）
  - `2`: `"枫林湖"`（中央台地的池水沿东侧溪谷流入湖湾）
  - `3`: `"月湾湖"`（西侧山溪注入弧形深湾，东侧山岬靠近渡口）
  - `4`: `"千岛松汀"`（**新增**：大湖向北深入森林腹地，形成 3–4 座松林湖心岛与苔石汀州）
  - `5`: `"叠翠半岛"`（**新增**：三层阶梯山涧自北向南注入狭长湖湾半岛，三面环湖水）

常规月牙湾湖区（中型、大型布局 `0、1、2、5`）以月牙形湖湾为构图主轴：渡口偏置在湾的一端，门楼净空随渡口移动，沿湖双格泥土小径串联偏侧家园广场、两处 `8×8` 临湖平地宅地（左右两端均满足帐篷与搭档小屋建址）与对侧钓鱼栈桥，屋后预留 `16×12` 格 `L1` 开阔谷地草场，均衡与层峦山势在临水山岬与屋后坡地生成针叶林。布局 `3`「月湾湖」保留南伸半岛山岬格局：南中渡口位于 `(55, 86)`，泥土小径沿东侧松林山岬弯向中央广场，广场南侧保留两处 `3×3` 宅地，北侧预留 `L1` 草场（迷你、小型 `8×5`，中型、大型 `10×10`）。迷你、小型和千岛松汀（`layout_idx == 4`）保留岛间水道、通往北岛的初始木桥与撑杆落点。登记选图切候选湖湾时，预加载窗口与 3D 实景镜头按当前布局自动对准沿湖弧线或半岛渡口。

登记当天，宅地和草场保持净空。八种初始采集物均可从渡口步行拾取，漂流木与河石落在临水石岸。之后的每日采集物可分布到撑杆能抵达的岛屿，漂流瓶始终要求步行可达。跨日结算会为不可达的自然采集物寻找可达空位，保留原编号和数量，玩家丢下的物品留在原地。

#### 1.1.3 小群岛与全档位开局必达性硬约束（Generation Invariants）

任意参数组合（尤其是 `land_scale = "mini"` 群岛模式）生成完毕后，生成器必须执行保底校验与自动修补：

1. **主岛核心连通域**：南侧航站码头 `AIRPORT_DOCK`（`3×4`）→ 门楼净空区（`3×3`）→ 家园广场 `PLAZA`（`6×5`，`L1`）必须处于同一陆地连通分量，无需撑杆即可步行直达。
2. **首日建房保底空地**：主岛连通分量在广场保护区外，必须至少包含 **2 块互不重叠的平整 `3×3` `L1 GRASS` 空地**（确保主角首日搭帐篷 + 搭档小屋选草地安放绝不卡死）。
3. **群岛子岛跨水可达性**：在 `mini` / `small` 或群岛模板（`layout_idx == 4`）下，相邻子岛之间的最窄水道跨度必须落在 **`2..4` 格** 之间——确保玩家首日做完初始 `diy_vault_pole`（撑杆跳杆，`1..4` 格跨水）或初始 `diy_bridge_log`（原木桥，`2..5` 格跨水）即可全图登岛采集。
4. **初始资源保底**：全图保底生成 `6` 块矿石（主岛核心连通域至少 `2` 块）、果树 `>= 14` 棵（主岛至少 `5` 棵本岛特产果树）、阔叶/针叶树合计 `>= 24` 棵；开局广场周边散落树枝 `6` / 石子 `5` / 杂草 `4` 不减量；海岛与湖区统一不再强制锁死“仅湖区送初始桥坡”（因桥坡基础款已作为开局初始 DIY 配方开放，湖区保留初始自然坡 `natural_ramp` 与初始木桥并修正样式名 Bug，见 §1.4）。
5. **开局 UI（`IsleOnboardingUi` Step 3）**：在地图选择页顶部或缩略图旁增设紧凑千禧风单行切换键帽组：`[地貌: 海岛/湖区]`、`[陆地: 迷你/小/中/大]`、`[山势: 平缓/均衡/层峦]`、`[水系: 清浅/均衡/纵横]`，地图 6 张候选缩略图与背景 3D 实景预览随参数实时刷新，跨 `1320×828..440×276` 零截断。

---

### 1.2 向水面填地块造陆（Reclamation）与开凿水体（Dredging）规则

#### 1.2.1 边界保护区（不可改造红线）

解除旧版 `isle_terraforming.gd` 中一刀切的 `coastal_boundary_locked`（原逻辑禁止触碰任何 `SEA / BEACH / ROCK_SHORE` 及其 8 邻域），替换为精确的**外框与航道保护区**：

1. **外框保留带（`BORDER_MARGIN = 6`）**：
   - **海岛**：`cx < 6 or cx >= 106 or cz < 6 or cz >= 90` 固定为外海保护圈，禁止填陆（确保海岛四周永远环海，衔接 `HorizonSkirt`）。
   - **湖区**：`tile_map.is_boundary_ridge(cx, cz)`（西、北、东各 `6` 格山脊）以及南侧深湖保留带 `cz >= 90` 锁定；内圈 `cx ∈ [6, 105], cz ∈ [6, 89]` 内的全部淡水湖面（`Ground.SEA`）、岸滩（`ROCK_SHORE`）与陆地均开放自由造陆与挖湖。
2. **航站码头与栈桥航道保护**：
   - **南航站码头（`airport_tile`）**：码头 `AIRPORT_DOCK` 本体、北侧 `3×3` `is_gatehouse_cell` 门楼通道，以及码头东西各外扩 `2` 格、向南直通地图南界的水上飞机/渡船进出港航道矩形 `Rect2i(airport_c.x - 3, airport_c.y - 1, 7, HEIGHT - airport_c.y + 1)` 严禁填陆或建桥封堵。
   - **东/西海湾木栈桥（`pier_tile`）与湖区钓鱼木栈桥（`lake_jetty_tile`）**：栈桥 `AIRPORT_DOCK` 本体、与岸衔接的根部 `1` 格，以及栈桥探入水面的外围 `1` 格 Chebyshev 水域光环（保护栈桥桩脚与垂钓水面，防止把栈桥围成旱地木板）全部纳入 `_get_lock_index` 保护。
   - **海岛北侧秘密海滩（`secret_beach_tile`）**：保留锚点周围 `3×2` 秘密沙滩与正北直通外海的 `3` 格宽水道不可封死。
3. **动态河口重算（取消死坐标锁）**：
   - 移除 `can_terraform_cell` 中的静态 `river_mouth_protected` 3×3 锁；
   - 当水陆拓扑变化导致 `RIVER` 与 `SEA` 交界改变时，自动调用动态聚类重算 `tile_map.landmarks["river_mouths"]`（与 `IsleIslandGen._detect_river_mouths` 同源：连通分量含内陆 `RIVER/WATERFALL` 且正交接触 `SEA` 的交界格聚类中心），保证河口专属鱼类刷新点自动跟随玩家新挖的入海口。
4. **家园广场对称保护框修正**：
   - `PLAZA` 实际尺寸为 `6 × 5`（`po.x .. po.x+5`, `po.y .. po.y+4`）。`op == "path"` 仅保护 `6 × 5` 广场本体（允许道路贴齐广场边缘）；非 `path` 地形水系操作保护外扩 `1` 格的精确对称矩形 `Rect2i(po.x - 1, po.y - 1, 8, 7)`（修正现行写死 `10 × 8` 导致东南多锁的缺陷）。

#### 1.2.2 水陆地形状态转移表（完整无歧义）

在 `IsleTerraforming` 中支持以下确定性状态变换（均需解锁对应印记许可，且目标格无建筑/桥坡/放置物/站立或游泳中的角色）：

| 工具动作 (`op`) | 所需许可 | 允许的起始格 `(ground, height)` | 变更后 `(ground, height, path)` | 几何邻域前置约束 |
|---|---|---|---|---|
| **草地造陆 (`reclaim_grass`)** | `permit_waterscaping` | `(SEA, 0)` / `(BEACH, 0)` / `(ROCK_SHORE, 0)` / `(RIVER, 1..3)` / `(POND, 1..3)` / `(WATERFALL, 2..3)` | 若原 `height <= 1` → `(GRASS, 1, NONE)`；若原为高台淡水 `height in {2,3}` → `(GRASS, height, NONE)` | 重置 `chamfer = 255`，清除自定义地面贴图，重分类四邻淡水连通域 |
| **滩岸造陆 (`reclaim_shore`)** | `permit_waterscaping` | `(SEA, 0)` 或 `(GRASS, 1)`（仅限四邻接触 `SEA / BEACH / ROCK_SHORE` 的 `L1` 岸边格） | 海岛默认选 `BEACH (h=0)` 或 `ROCK_SHORE (h=0)`；湖区默认选 `ROCK_SHORE (h=0)` 或 `BEACH (h=0)`（色板可切沙岸/苔石岸） | **高差守卫**：目标格设为 `height = 0` 时，其正交四邻**不得存在 `height >= 2` 的高崖或瀑布**（若有 L2/L3 悬崖须先削至 L1，防止出现 L2→L0 两层断崖穿帮） |
| **开凿海湾/湖道 (`carve_sea`)** | `permit_waterscaping` | `(BEACH, 0)` / `(ROCK_SHORE, 0)`，或正交邻接 `SEA` 的 `(GRASS, 1)` | `(SEA, 0, NONE)` | 正交四邻**必须至少有 1 格已是 `SEA`**（确保海水/大湖水系从外海/主湖自然引入，不在高台内陆挖出孤立海水格），且正交四邻**不得有 `height >= 2` 悬崖或同层 `RIVER/POND` 悬空失去挡水墙** |
| **开凿内河/池塘 (`carve_freshwater`)** | `permit_waterscaping` | `(GRASS, 1..3)` | `(RIVER / POND / WATERFALL, height, NONE)` | 保持现行瀑布判定（`height >= 2` 且正交邻接低 1 层陆地/水体且未倒角则生成 `WATERFALL`，落差 `>= 2` 拦截 `cliff_drop_too_steep`）；正交四邻若有 `height == 0` 的 `SEA/BEACH/ROCK_SHORE`，仅 `height == 1` 的草地可挖通入海形成新河口 |
| **堆崖 (`cliff_up`)** | `permit_cliff` | `(GRASS, 1)` → `2`；`(GRASS, 2)` → `3` | `(GRASS, height + 1, NONE)` | 四邻无 `WATERFALL`；正交四邻**不得有 `height == 0`（`SEA / BEACH / ROCK_SHORE`）**（保持海岸与 L2 悬崖间至少有 1 格 L1 缓冲，严禁 `|dh| >= 2` 直坠入海）；升 `L3` 须四邻均 `height >= 2` |
| **拆崖 (`cliff_down`)** | `permit_cliff` | `(GRASS, 3)` → `2`；`(GRASS, 2)` → `1` | `(GRASS, height - 1, NONE)` | 四邻无同高淡水（`water_retaining_wall` 挡水墙保护），四邻无更高层悬崖（`upper_cliff_supported` 支撑保护） |
| **圆角修边 (`chamfer`)** | `permit_cliff` 或 `permit_waterscaping` | `(GRASS, 1..3)` 的凸角 | 翻转指定象限 bit (`1=NW, 2=NE, 4=SE, 8=SW`) | 按鼠标落点在单格内的象限精准指定 `chamfer_bit`（不再写死传 `0` 盲切！），该角正交两侧须比自身低或为水体，且自身非 `WATERFALL` |
| **路面铺设 (`path`)** | `PathKind.NONE`: 免许可；`1..3`: `permit_pack_natural_paths`；`4..8`: `permit_pack_paved_paths` | `(GRASS, 1..3)`（以及 `PathKind.CUSTOM (8)` 额外允许铺在 `(BEACH, 0)` 沙滩野餐垫/沙画） | 更新 `path_arr`（及 `designs.ground`） | 统一收敛自定义图案铺地为单一路径（见 §1.4） |

#### 1.2.3 造陆后的渲染、游泳与跨海寻路同步契约

1. **水深贴图与浪花线即时热更新**：凡涉及 `SEA` 与非水体相互转换（`water_topology_changed == true`），`IsleTerrainChunks.patch_grid_data_halo` 必须立即调用 `_sync_water_depth_texture()`，使 `acnh_water.gdshader` 的浅滩渐变色、礁石泡沫和潮汐浪花拍岸线在当帧贴合新海岸线。
2. **游泳海域同步（`IsleSeaField`）**：在海岛地图中，凡 `SEA` 或 `BEACH` 发生变更，立即调用 `sea_field.rebuild(tile_map, tile_nav)` 刷新 `_swim_bits` 与沙滩上下水口 `_entry_cells`；若玩家或居民正处于目标水格（含游泳中），`can_terraform_cell` 返回 `actor_standing_on_cell` 拦截。
3. **群岛海峡撑杆跳连通（`IsleTileNav` & `IslePlayerController`）**：
   - 将 `IsleTileNav`（`_ensure_comp_table` 与 A* `allow_vault` 边扩展）以及玩家手持 `tool_vault_pole` 点击对岸的跨水判定，从原本仅允许 `Ground.RIVER / POND` **扩展为允许跨越 `1..4` 格宽的 `Ground.RIVER / POND / SEA`**（前提：起跳格与落点格均为 `height <= 1` 的可行走陆地，且中间 `1..4` 格水体不在码头禁航区或已有桥面下）。

---

### 1.3 自由镜头直刷、连铺、64 步 Undo/Redo 与资源消耗

#### 1.3.1 交互与控制流规范

- **统一营造入口**：
  - 打开方式：① 掌机第 2 页点「施工（`designer`）」；② 户外无弹窗且非聚焦输入框时按快捷键 **`B`**。
  - 底栏 `IsleTerraformingBar` 顶层模式键升级为一体式切换：**`[道路]` `[水陆]` `[悬崖]` `[圆角]` `[摆设]` `[撤销]` `[重做]` `[收工]`**（紧凑视口 `540×360` 自动切换纯图标键帽 + 悬停顶层浮签 `_hover_chip_layer`，严格零截断）。点击 **`[摆设]`** 无缝切入 `IsleOutdoorDecorUi.open_workbench()`，在户外摆设工作台顶栏亦提供一键切回 **`[地形施工]`** 按钮。
- **自由镜头直刷与按住拖拽连刷**：
  - 在营造模式下左键点击/按住拖动地面，**直接对鼠标命中的 3D 地形格 `(cx, cz)` 执行当前工具动作**，不再触发 `resolve_world_actions` 寻路走过去，也不再弹出 L2 悬崖二选一上下文菜单：
    - **悬崖操作左/右键或子模式明确分离**：`[悬崖]` 模式下色板/副键明确区分 **`筑高 (+1)`** 与 **`削平 (-1)`**（或按住 `Alt`/副键快速反向），同时彻底修复旧版底部按钮写死 `cliff_raise = true` 的 Bug。
    - **拖拽防误触锁层**：按住左键连续拖拽时，用 Bresenham 网格步进补齐鼠标快速划过的中间格；在 `筑高` 拖拽的一笔（同一次 `mouse_down → mouse_up`）内，记录起笔基准层 `stroke_start_lv`，**仅把 `height == stroke_start_lv` 的格子升至 `stroke_start_lv + 1`**，绝不在同一笔内把刚升起的崖连升两层；`削平` 同理仅削 `stroke_start_lv → stroke_start_lv - 1`。
    - **圆角象限预览**：`[圆角]` 模式下，`TerraformCursor3D` 按鼠标在目标格内的局部偏移 `( local_x < 0 / >= 0, local_z < 0 / >= 0 )` 高亮指向的具体象限角（`NW / NE / SE / SW`），点击精准切换该角。
  - **柔和施工网格**：`helmet_on == true` 或 `IsleOutdoorDecorUi.is_open == true` 期间，设置 `mat_ground.set_shader_parameter("show_build_grid", true)` 并实时更新 `hovered_cell_center`；关闭营造后立即恢复 `false`。

#### 1.3.2 施工资源消耗与自动扣退账本（防刷钱闭环）

- **自动联扣顺序**：施工扣材函数 `consume_build_materials(costs: Dictionary) -> Dictionary` 先扣主角 `pockets` 中 `locked == false` 的对应物品，余量不足时自动扣 `home.storage_items` 中 `locked == false` 的对应物品（原子校验：两处合计不足则分毫不扣，光标抖动 `0.22s` 并浮签提示 `"缺少 <材料名> ×N"`）。施工栏右侧/色板上方实时显示当前所选工具所需材料的 `口袋+仓` 可用总数。
- **单格资源消耗与主动拆除返还标准**：

| 操作 | 单格消耗材料 | 非 Undo 的主动擦除 / 下挖返还 | 设计依据 |
|---|---|---|---|
| 草地复原 (`PathKind.NONE`) / 自然步道 (`DIRT`, `DARK_DIRT`, `SAND`, `CUSTOM`) | **无（`0`）** | 若被擦除/覆盖的旧路面是匠造铺路（见下 3 行），**100% 返还旧路面对应 1 份材料**（先入袋、满入家仓） | 鼓励随时翻土改小径；匠造砖木铺路均可无损回收重铺 |
| 青石板路 (`STONE`) | `stone × 1` | 擦除或改铺其他路/挖水/堆崖时返还 `stone × 1` | 全岛初始无玩家石板路（广场锁死不可擦），100% 对称回收零刷钱漏洞 |
| 暖红窑砖 (`BRICK`) / 赤陶方砖 (`TERRACOTTA`) | `clay × 1` | 擦除或覆盖时返还 `clay × 1` | 同上 |
| 雪松木栈道 (`WOOD`) | `wood_soft × 1` | 擦除或覆盖时返还 `wood_soft × 1` | 固定单一木材 ID，回收 100% 确定 |
| 草地造陆 (`SEA → L1 GRASS`) | `stone × 1` + `clay × 1` | 不返材（**但 64 步 Undo 全额原路退回**） | 防止把天然初始岛屿挖空成海刷几千块免费石头黏土卖 `G` |
| 滩岸造陆 (`SEA → L0 BEACH / ROCK_SHORE`) | `stone × 1` | 不返材（64 步 Undo 全额退回） | 同上 |
| 滩岸抬升草地 (`L0 BEACH/ROCK_SHORE → L1 GRASS`) / 内陆填河填池 (`RIVER/POND → GRASS`) | `clay × 1` | 不返材（64 步 Undo 全额退回） | 同上 |
| 堆崖 (`L1 → L2` 或 `L2 → L3`) | `stone × 1` + `clay × 1` | 不返材（64 步 Undo 全额退回） | 同上 |
| 开凿内河/池塘 / 开凿海湾 / 拆崖 / 圆角修边 | **无（`0`）** | 无 | 开挖与修整零门槛不卡资源 |

- 施工栏按操作、地表、道路和库存版本复用材料数量。口袋与仓库分别计数，一次扫描统计全部所需材料。原地修改槽位及其元数据时调用 `edit_slots()` 或 `edit_storage()`，使对应计数失效。实际扣料重新核对两处库存，排除手持、锁定、海港赠礼和转售价标记为零的物品。回归见 `isle_terraform_stock_check.gd`。

- **64 步事务级 Undo / Redo 栈（`Ctrl/Cmd+Z` 与 `Ctrl/Cmd+Y` / `Ctrl/Cmd+Shift+Z`）**：
  - **按笔（Stroke）分组**：单次点击或一次按住拖拽（`mouse_down` 至 `mouse_up` 期间修改的 `1..K` 个格子）合并为 **1 条 `TerraformStroke`** 入栈（上限 `MAX_TERRAFORM_UNDO = 64` 笔，关闭营造栏清空会话栈）。
  - 每格快照精确记录：`{cx, cz, before: {ground, height, path, chamfer, design_id}, after: {...}, net_materials_spent: Dictionary}`。
  - 执行 **Undo** 时：逆序还原该笔全部格子的地形/路面/图案状态，若 `net_materials_spent` 为正消耗则原数退回口袋/家庭仓库；若该笔曾回收过铺路砖木（负消耗），Undo 还原路面时重新扣回该砖木（若已被玩家中途卖掉则跳过该格并提示材料不足）。**Redo** 对称重放并合并刷新受影响 `dirty_acres`、水深图、`IsleTileNav` 与 `IsleSeaField`，走 `committed_deferred` 合并落盘。

---

### 1.4 地形模块既有缺陷同步清理清单

实现本节时须一并清理以下现存代码不一致项：

1. **湖区初始坡道样式名修正**：`isle_island_gen.gd` 生成湖区初始坡道改为写入 `"natural_ramp"`，并在 `isle_terrain_chunks.gd:_emit_ramp` 兼容旧存档 `"natural_dirt_ramp"` 别名映射到 `"natural_ramp"`，恢复真实夯土草肩缓坡渲染。
2. **自定义图案铺地单轨化与无缝渲染**：
   - 图案工坊 `IsleDesignModal` 的「铺地面」按钮改为校验 `permit_path_custom`（属于 `permit_pack_paved_paths`）并在户外写入统一的 `designs.ground["cx,cz"]` + 草地同步 `path_arr = PathKind.CUSTOM`（沙滩保持 `Ground.BEACH` + `designs.ground` 沙地野餐垫模式）；
   - 将 `IsleWorldProps.sync_m5_world_effects` 中自定义地面贴图尺寸从 `1.92 × 1.92 m` 修正为精确 **`2.00 × 2.00 m`**（相邻同铺自制地砖零草缝，边缘带 `1px` 柔和圆角裁切，随昼夜/雨湿/积雪同步受光着色）。
3. **废弃许可表与拼写修复**：
   - 修复 `isle_nook_stop.gd` 中 `terraforming.get("VALID_PERMITS")` 为 `VALID_PERMIT_IDS`；
   - 清空 `m7_flora_farm_cafe.json` 中未被使用的 `"terraforming_permits": []` 数组并移除 `IsleContentDB.permits_by_id` 死字段，全项目唯一施工许可权威源锁定为 `IsleNookStop.MILES_CATALOG` 的 **4 项打包许可**（`permit_pack_natural_paths` `1,500`、`permit_pack_paved_paths` `2,500`、`permit_waterscaping` `2,500`、`permit_cliff` `2,500`，总计 `9,000` 印记）。

---

## 2. 桥坡家具化、工作台建造与户外摆设系统全面升级

### 2.1 桥梁（5 款）与坡道（4 款）家具及 DIY 配方规格

废除旧版 `IsleConstruction` 募捐桩立项/跨日完工模式，将 5 款桥与 4 款坡道正式定义为 **`items_core.json` 可摆放家具 + `recipes_diy.json` 工作台配方**。

#### 2.1.1 物品与配方定义表

所有桥坡物品统一满足：`category: "furniture"`, `place: "floor"`, `stack_limit: 1`, `buy_price: 0`；在 `IsleDiyModal` 与 `IsleOutdoorDecorUi` 中，将原第 5 页签 `栅栏` / 第 4 页签 `篱笆` 升级为 **`营造`**（涵盖全部围栏、栅栏门、桥梁、坡道与户外亭廊拱门）。

| 物品 ID | 中文名称 | `infra_kind` / `style` | 配方 ID | 解锁方式 | 工作台制作材料 | `sell_price` |
|---|---|---|---|---|---|---|
| `furn_bridge_log` | 野趣原木桥 | `bridge` / `log_bridge` | `diy_bridge_log` | **开局初始学会 (`starter: true`)** | `wood_normal: 12, wood_soft: 8, stone: 4` | `1,500 G` |
| `furn_bridge_suspension` | 溪谷绳索吊桥 | `bridge` / `suspension_bridge` | `diy_bridge_suspension` | 印记兑换《匠造桥坡图谱》 | `wood_hard: 10, wood_soft: 10, weed_clump: 15, iron_nugget: 2` | `2,100 G` |
| `furn_bridge_wooden_plank` | 海风木桩桥 | `bridge` / `wooden_plank_bridge` | `diy_bridge_wooden_plank` | 印记兑换《匠造桥坡图谱》 | `wood_hard: 14, wood_normal: 10, iron_nugget: 4` | `2,900 G` |
| `furn_bridge_stone` | 青石拱廊桥 | `bridge` / `stone_bridge` | `diy_bridge_stone` | 印记兑换《匠造桥坡图谱》 | `stone: 24, clay: 8, iron_nugget: 2` | `3,300 G` |
| `furn_bridge_brick` | 红砖市政桥 | `bridge` / `brick_bridge` | `diy_bridge_brick` | 印记兑换《匠造桥坡图谱》 | `clay: 20, stone: 12, iron_nugget: 4` | `4,400 G` |
| `furn_incline_natural` | 绿茵自然缓坡 | `incline` / `natural_ramp` | `diy_incline_natural` | **开局初始学会 (`starter: true`)** | `clay: 10, stone: 6, weed_clump: 10` | `1,550 G` |
| `furn_incline_log` | 林间原木台阶 | `incline` / `log_staircase` | `diy_incline_log` | **开局初始学会 (`starter: true`)** | `wood_hard: 12, wood_normal: 8, stone: 4` | `1,500 G` |
| `furn_incline_stone` | 青石砌筑石阶 | `incline` / `stone_staircase` | `diy_incline_stone` | 印记兑换《匠造桥坡图谱》 | `stone: 22, clay: 6` | `2,250 G` |
| `furn_incline_brick` | 红砖扶手阶梯 | `incline` / `brick_staircase` | `diy_incline_brick` | 印记兑换《匠造桥坡图谱》 | `clay: 18, stone: 8, iron_nugget: 4` | `3,900 G` |

- **印记目录解锁项**：在 `IsleNookStop.MILES_CATALOG` 新增 2 项一次性配方图谱兑换（并在 `lint_valley_contracts.py` M8 同步校验 `"recipes"` 列表内所有配方 ID 均存在于 `recipes_diy.json`）：
  1. `bridge_incline_recipe_book`（名称：**`匠造桥坡图谱（6 款进阶桥坡配方）`**，消耗 **`1,800` 印记**，`once: true`, `kind: "recipe_pack"`, `recipes: ["diy_bridge_suspension", "diy_bridge_wooden_plank", "diy_bridge_stone", "diy_bridge_brick", "diy_incline_stone", "diy_incline_brick"]`）。
  2. `homestead_landscape_recipe_book`（名称：**`庭院造景图谱（围栏门与亭廊水景配方）`**，消耗 **`2,000` 印记**，`once: true`, `kind: "recipe_pack"`, `recipes: ["diy_fence_bamboo_lattice", "diy_fence_harbor_white", "diy_fence_wrought_iron", "diy_fence_moss_stone", "diy_fence_gate_iron", "diy_stone_garden_arch", "diy_south_wood_gazebo", "diy_wisteria_pergola", "diy_plaza_stone_fountain", "diy_moss_stone_well", "diy_bamboo_water_spout"]`）。
- **工作台材料直连家庭仓库**：在室内或户外点击 DIY 工作台打开 `IsleDiyModal` 制作时，材料同样支持**「随身口袋 + 家庭仓库（`home.storage_items` 非锁定项）」合并计数与自动联扣**，成品优先入袋、袋满自动存入 `home.storage_items`（超容回退 `home.migration_overflow`）。

#### 2.1.2 桥坡在 `IsleOutdoorDecorUi` 的 3D 幽灵吸附、动态跨度、挪动与收回

1. **桥梁自适应跨度（单件物品通配 `span = 2..5` 格，支持内河与群岛海峡）**：
   - 桥宽固定 `2` 格（`4.0 m`）；按 `R` 键在 `east`（横跨 X 轴）与 `south`（纵跨 Z 轴）两向切换。
   - 鼠标指向水面或岸边时，自动沿选定轴探测 `span ∈ [2, 5]` 格连续水体：
     - 中间 `2 × span` 格必须全部为水体：`Ground.RIVER`、`Ground.POND` **或内圈可施工域内的 `Ground.SEA`**（禁止跨越 `WATERFALL`、禁止压码头禁航道、禁止重叠已有桥或水中障碍）；
     - 两端桥台锚点（`i = -1` 与 `i = span` 各 `2` 格，共 `4` 格）必须全部为**同一高程（`anchor_lv == 0` 滩岸低栈桥，或 `anchor_lv in {1,2,3}` 同层河岸/岛岸）的可行走陆地**，且无建筑、无坡道、无阻挡家具；当跨越 `Ground.SEA` 时，允许两端均为 `L0 BEACH/ROCK_SHORE` 或两端均为 `L1 GRASS`。
   - 3D 幽灵节点按探测到的当前 `span`（无合法水段时默认按 `span = 3` 显示红色非法幽灵并标注具体失败原因，如 `"需两岸同高平整陆地"` / `"水面跨度需在 2–5 格内"`）实时生成对应长度模型。
   - 全岛同时在场桥梁上限设为 **`MAX_BRIDGES = 16`**。
2. **坡道智能崖边吸附**：
   - 尺寸固定 `2` 格宽；按 `R` 键在 `north / east / south / west` 四向切换（当鼠标首次移近某处 `|dh| == 1` 崖边且玩家未手动按 `R` 时，自动吸附朝向高崖方向）。
   - 校验规格：2 格坡面（位于低层 `lv in {1, 2}`，或 `lv == 0` `BEACH/ROCK_SHORE` 接 `L1` 高岸）+ 坡底 `2` 格 `foot`（同高 `lv` 可行走无阻挡陆地）+ 坡顶 `2` 格 `top`（高一层 `lv + 1` 可行走无阻挡陆地），6 格均非水、非桥、非建筑、非既有坡道。
   - 全岛同时在场坡道上限设为 **`MAX_INCLINES = 16`**。
3. **底层存储与寻路/碰撞同步协议**：
   - **放置桥梁**：写入 `tile_map.placements[pid]`（`kind: "bridge_furniture"`, `item_id`, `cx, cz, w, h, rot`, `blocking: false`, `meta: {"bridge_id": pid, "dir": dir, "span": span, "style": style, "locked": false}`）**并原子同步调用** `tile_map.add_bridge(pid, cx, cz, dir, span, style)` → 刷新关联 `dirty_acres`、`IsleTerrainChunks`、`IsleTileNav`（保留 `_bridge_bits` 与 `ResidentPassing` 窄桥错身礼让）及 `IsleSeaField`（桥面格不计入游泳格）。
   - **放置坡道**：写入 `tile_map.placements[pid]`（`kind: "incline_furniture"`, `item_id`, `cx, cz, w, h, rot`, `blocking: false`, `meta: {"incline_id": pid, "dir": dir, "style": style, "cells": [[x0,z0],[x1,z1]], "locked": false}`）**并原子同步调用** `tile_map.set_ramp(...)` → 重建关联 `dirty_acres` 斜坡网格/碰撞体与 `IsleTileNav._ramp_bits`。
   - **拖拽挪动、收回与 Undo/Redo**：在 `IsleOutdoorDecorUi`（或右键世界已摆桥坡点「挪动 / 收回」）中与普通户外家具完全一致——可拖去新位置、可一键收回进口袋/家庭仓库、支持 64 步 Undo/Redo。**在途角色保护**：若任一居民当前位于该桥面或坡道 6 格范围内，拒绝移动/收回并提示 `"有人正在通行，请稍后再试"`；公共海港（`is_harbor_bay()`）禁止摆放桥坡家具。
4. **5 款桥梁独立 3D 程序化模型修复（`isle_world_props.gd:_build_3d_bridge_node`）**：
   - 移除“只要 `wood_bridge_3m.glb` 存在就强制所有桥款走单模换色”的短路分支；
   - 按 `style` 与动态 `span (2..5)` 程序化生成 5 种截然不同的立体构造：
     - `log_bridge`：去皮圆木并排横梁 + 两端野石桥台 + 麻绳绑扎矮木桩护栏；
     - `suspension_bridge`：四角高木塔柱 + 悬链双主缆与垂吊索 + 镂空木踏板；
     - `wooden_plank_bridge`：直插水底双排方木桥墩 + 宽橡木甲板 + 黄铜柱帽护栏；
     - `stone_bridge`：青石券拱桥腹 + 雕花青石栏板 + 四角暖光石庭灯（夜间自动亮起微光）；
     - `brick_bridge`：暖红窑砖拱券 + 米白隅石压顶 + 四角锻铁暖铜柱灯（夜间亮灯）。

#### 2.1.3 旧存档与旧公共建设无损迁移契约

1. **初始桥 `span` 语义修复**：修正 `IsleIslandGen` 生成湖区初始木桥时把两岸陆地计入 `span` 的缺陷，统一为 `span` 仅代表纯水面跨度格数。
2. **读档自动迁移（`IsleKernel` / `IsleSave` 加载钩子，幂等执行）**：
   - 遍历 `tile_map.bridges` 与 `tile_map.ramps`（按相邻成对坡道聚类）：凡尚未存在对应 `kind in ["bridge_furniture", "incline_furniture"]` placement 的旧桥/旧坡（含旧档募捐建成的桥坡与地图初始生成的桥坡），自动补建对应的 `placements` 项（样式映射回 `furn_bridge_*` / `furn_incline_*`），使旧档所有桥坡立即可被玩家选中挪动或收回。
   - 若旧档 `construction.active_project` 非空：自动清理地图上所有 `kind == "construction_site"` 募捐桩 placement；若 `donated > 0`，将已捐 `G` 全额退入 `wallet.abd_bells`（超出 `IsleWallet.ABD_CAP` 余量退入 `wallet.pocket_bells`）并在事实手帐记一条退款说明，随后清空 `active_project = {}`。
3. **UI 收敛**：移除搭档对话与 `IsleTownHallModal` 中的旧「募捐建桥/建坡」入口；解除双人模式（`villagers.manager_only == true`）下 `IsleTownHall` 家园条例对旧 `villager_count >= 3 && shop_stage >= 1` 的死锁，改为**搭好主角帐篷或安放搭档小屋后即开放家园条例、岛旗与岛歌**。

---

### 2.2 户外摆设工作台升级、室外桌面叠放与智能连墙栅栏

#### 2.2.1 户外摆设工作台（`IsleOutdoorDecorUi`）补完

1. **正式接线 `open_workbench()`**：可从营造栏 `[摆设]` 键、快捷键（营造态 Tab 切换，或对任意户外家具点「装修工作台」）直接进入全功能户外工作台，不再要求每次先回口袋点单件「摆放」。
2. **双源货架（口袋 + 家庭仓库直通）**：对齐室内 `IsleInteriorDecorUi`，底部货架合并展示主角**随身口袋 + 家庭仓库（`home.storage_items`）**中全部可户外摆放物品（5 页签：`全部` / `家具` / `摆件` / `营造`（围栏·桥坡·亭廊）/ `植物·生态`），收回家具时若口袋已满自动存入 `home.storage_items`。
3. **64 步 Undo + Redo & 连铺笔刷**：补齐 `Redo` 栈；当选中 `category == "fence"` 或汀步地垫类 `1×1` 物品时，支持**按住左键拖拽一笔连续摆放**。
4. **户外物品一键锁定（`L` 键或胶囊浮钮 `[锁定/解锁]`）**：选中已摆户外家具、栅栏或花株时，可一键切换 `entry.meta["locked"] = true/false`（锁定态在工作台内显示精致小铜锁角标，退出工作台后隐藏角标不污染画面；锁定物禁止任何 Agent 或自动逻辑移动、旋转、收回、采摘）。

#### 2.2.2 室外桌面承物系统（Outdoor Tabletop Surface Planes）

将现有的 83 件 `place == "surface"` 物品（茶具、料理、台灯、花瓶、收音机、生态小缸、**UGC 棋牌桌游盒**等）在户外彻底盘活：

- **宿主判定**：凡在户外摆放的 `place == "floor"` 家具，若带 `"table"` 标签或模型编译含 `surface_planes`（含橡木餐桌、原木小桌、天然石桌、野餐桌、市集摊台、花房育苗台以及含「台面」魂核的自制 3D 木雕），均作为户外承物宿主。
- **子槽位存储协议（零新模块，存于 `tile_map.placements`）**：
  - 桌上小物作为独立 placement 写入 `tile_map.placements[sub_pid]`，设 `blocking: false`（不写入 `_occ_by_cell` 亦不覆盖宿主的地面索引），携带 `meta: {"host_pid": host_pid, "surface_slot": slot_idx, "local_offset": [lx, ly, lz], "locked": false}`。
  - 每个宿主按台面有效面积自动划分 `1..4` 个子槽位（`1×1` 小几 1 槽、`2×1` 桌/摊台 2 槽、`2×2+` 大餐桌 4 槽）；在 `IsleOutdoorDecorUi` 中手持 `surface` 小物移至桌面时，自动吸附最近空闲子槽位并以桌面真实世界高度 `y_surface` 渲染幽灵；移到空草地时仍兼容直接放地面。
  - **联动搬运与收回**：对齐室内体验——在户外拖拽挪动或旋转宿主桌子时，其上所有子槽位摆件作为子节点**实时跟随平移与旋转**；收回宿主桌子时，将桌子与桌上全部未锁定小物一并收回口袋/家庭仓库（若桌上有 `locked` 小物，提示先解锁或单取桌上物）。
  - **户外交互拾取**：3D 射线拾取（Closest-`t` AABB）天然优先命中桌面上方的台灯（开关灯）、茶具/料理（品尝/端起）、收音机/留声机（切歌）或桌游盒（直接在庭院花园桌开局下棋！）。

#### 2.2.3 自动连墙栅栏（7 款）与可通行栅栏门（2 款）

- **四邻自动拼接机制（零存档膨胀）**：
  - 存档仍保持每格 `1×1` `kind: "fence"` placement。
  - `IsleWorldProps` 构建栅栏网格与碰撞体时，实时查询正交四邻 `(N=1, E=2, S=4, W=8)` 是否存在**同系列栅栏或任意栅栏门**，得出 `conn_mask ∈ 0..15`：
    - `0`：独立端柱 / 单景桩；
    - 单向（`1/2/4/8`）：端柱 + 半跨连梁收口；
    - 双向直线（`5` 南北 / `10` 东西）：贯通横梁 + 中柱；
    - 双向转角（`3/6/12/9`）：标准 `90°` L 型转角柱与双翼横梁；
    - 三通（`7/11/13/14`）与十字（`15`）：T 型 / 十字交汇立柱。
  - 某格新增、移动或拆除栅栏时，仅局部刷新自身及正交四邻最多 5 个栅栏节点。
- **围栏与栅栏门完整配表（全部放入 `items_core.json` + `recipes_diy.json`，每次制作产出 `10` 份围栏或 `1` 扇门）**：
  1. `fence_simple_wood`（朴素木栅栏，既有，`starter: true`，`wood_soft: 6 → ×10`）
  2. `fence_stone`（矮石围栏，既有，`stone: 4, clay: 4 → ×10`）
  3. `fence_hedge_bush`（四季绿篱围栏，**新增**，`starter: true`，`weed_clump: 10, tree_branch: 5 → ×10`；随当前季节自动切换春嫩绿小白花 / 夏深翠 / 秋暖金 / 冬覆薄雪）
  4. `fence_bamboo_lattice`（交织柴扉篱，**新增**，`wood_soft: 4, weed_clump: 6 → ×10`）
  5. `fence_harbor_white`（海湾白木围栏，**新增**，`wood_normal: 6, clay: 2 → ×10`）
  6. `fence_wrought_iron`（锻铁雕花围栏，**新增**，`iron_nugget: 3, stone: 2 → ×10`）
  7. `fence_moss_stone`（青苔山石矮墙，**新增**，`stone: 6, weed_clump: 4 → ×10`，绝配湖区生态）
  8. `fence_gate_wood`（原木庭院柴门，**新增**，`1×1` 门，`starter: true`，`wood_normal: 4, iron_nugget: 1 → ×1`）
  9. `fence_gate_iron`（锻铁花园拱门扉，**新增**，`1×1` 门，`iron_nugget: 3 → ×1`）
- **栅栏门通行与寻路规则**：
  - 栅栏门两侧门柱自动与左右（或上下，随连接轴自动旋转 `0°/90°`）邻接的任意款式栅栏无缝咬合；
  - 支持点击交互切换「常开 / 自动感应」：默认自动感应模式下，`IsleTileNav` 将栅栏门格标记为**可行走（`walkable = 1`，带轻微门洞穿过权重）**，角色走近 `1.4 m` 内双扇门叶自动平滑向外旋开 `85°` 并播放轻巧木栓音效，离开后自动合拢；若玩家将门设为「插销合拢」，则 `blocking = true` 阻断寻路，用于圈养/隔离动线。

---

## 3. 日常岛建微建筑包、UGC 穿行贴牌与住宅自由搬迁

### 3.1 日常岛建景观构件（10 款，严守 `-28.5°` 面南舞台与可穿行规则）

补齐日常非节庆造景核心组件（全部加入 `items_core.json` + `recipes_diy.json` `category: "fences"`（营造页签），基础 4 款 `starter: true` 开局可做，进阶 6 款随 `homestead_landscape_recipe_book` 解锁，同时纳入搭档小屋左厅现货轮换池）：

| 物品 ID | 名称 | `fp` 半格 / 户外占地 | 配方 ID & 解锁 & 材料 | 几何、碰撞与 `-28.5°` 镜头防遮挡规则 | 交互与氛围特性 |
|---|---|---|---|---|---|
| `furn_vine_wood_arch` | 藤蔓花架木拱门 | `[4, 2]` → `2×1` | `diy_vine_wood_arch`（**`starter: true`**：`wood_normal: 8, weed_clump: 6`） | 进深 `1.28 m <= 1.5 m`；**左右双立柱复合碰撞**，中央通道 `blocking: false` 角色与 A* 直线穿行（`< 0.4s`） | 拱顶垂挂随风微摆花藤，飞鸟偶驻 |
| `furn_stone_garden_arch` | 青石庭院拱门 | `[4, 2]` → `2×1` | `diy_stone_garden_arch`（造景图谱：`stone: 14, clay: 4`） | 进深 `1.34 m <= 1.5 m`；左右石墩复合碰撞，中央可穿行 | 两侧嵌夜间暖光小石龛灯 |
| `furn_south_wood_gazebo` | 面南庭院木敞亭 | `[6, 6]` → `3×3` | `diy_south_wood_gazebo`（造景图谱：`wood_hard: 16, wood_normal: 12, iron_nugget: 4`） | **面南舞台构造**：浅攒尖亭顶偏北覆盖北侧雕花木栏背墙（北排禁入阻挡），南檐可视带内设面南长椅 `2` 座 + 居中站位 | 入座与站立 100% 露脸零遮挡、零屋顶透明闪烁 |
| `furn_wisteria_pergola` | 紫藤花廊架 | `[6, 4]` → `3×2` | `diy_wisteria_pergola`（造景图谱：`wood_hard: 12, wood_soft: 8, weed_clump: 10`） | 镂空木横梁 + 浅垂紫藤花穗（梁底净高 `>= 2.95 m` 高于角色头顶），四角立柱碰撞，南北/东西均可穿行 | 廊下可放 `2×1` 长椅或小茶桌 |
| `furn_plaza_stone_fountain` | 双层石砌涌泉 | `[4, 4]` → `2×2` | `diy_plaza_stone_fountain`（造景图谱：`stone: 20, iron_nugget: 4`） | 圆盘石池（高 `0.55 m` 池沿可坐 `2` 席！）+ 中央涌泉柱 | 持续轻柔水花与近距喷泉空间水声 |
| `furn_moss_stone_well` | 青苔石砌古井 | `[4, 4]` → `2×2` | `diy_moss_stone_well`（造景图谱：`stone: 14, wood_hard: 4, weed_clump: 4`） | 石井圈 + 双柱窄木瓦顶（高窄横梁不挡后方视线） | 点击可摇辘轳提桶微互动音效 |
| `furn_bamboo_water_spout` | 竹筒添水石钵 | `[2, 2]` → `1×1` | `diy_bamboo_water_spout`（造景图谱：`stone: 6, wood_soft: 4`） | 苔石水钵 + 翘头木/竹筒（鹿威） | 周期性蓄水倾倒 + 清脆敲石拟音 |
| `furn_open_market_stall` | 露天木构市集摊台 | `[4, 2]` → `2×1` | `diy_open_market_stall`（**`starter: true`**：`wood_normal: 10, wood_soft: 4`） | 仅北侧 `0.95 m` 窄挑条纹布檐（**支持绑定玩家自定义图案换棚布花色！**），南侧敞开台面 | 台面自带 **`2` 个 `surface` 承物槽**，可摆咖啡、面包、手作或桌游盒 |
| `furn_wood_signpost` | 像素画板木路标 | `[2, 2]` → `1×1` | `diy_wood_signpost`（**`starter: true`**：`wood_normal: 3, wood_soft: 2`） | 单柱斜撑木牌，8 向旋转指路 | 点击「换图案」绑定 `IsleDesigns` 任意 `16×16`/`32×32` 图案实时贴面 |
| `furn_cafe_chalkboard_stand` | 立式木框展示牌 | `[2, 2]` → `1×1` | `diy_cafe_chalkboard_stand`（**`starter: true`**：`wood_soft: 4, clay: 1`） | A 字双面折叠木牌 | 支持绑定 `IsleDesigns` 自定义海报/菜单像素画 |

### 3.2 自由木雕（`IsleCustomWoodcraft`）与 Agent `create_ugc_item` 岛建增强

1. **复合门洞穿行能力（`"arch"` 标签 / 木雕「门洞」识别）**：
   - `IsleUgcValidator.VALID_TAGS` 扩展加入 `"arch"` 与 `"sign"`；
   - 当木雕（增设 `16×8×16` 窄长拱门画布档，`0.16 m/格` → 宽 `2.56 m` × 深 `1.28 m <= 1.5 m` × 高 `2.56 m`，保持 `<= 72` 图元与 `<= 1500` 三角面联机预算不变！）或 Agent `create_ugc_item`（`fp` 为 `[4, 2]` 或 `[6, 2]`）满足：中央 `X ∈ [-0.55m, +0.55m]`、`Y ∈ [0.0m, 2.15m]` 净空无几何阻挡时，自动标记为**可穿行拱门**：
     - 物理层生成**左柱 + 右柱 + 顶梁 3 个分离 `BoxShape3D`**（替代原本封死整件物品的单一 `AABB` 实心碰撞盒）；
     - 网格层仅左右两端柱格写入 `_occ_by_cell`（或单格中心放行 A*，对 `2×1`/`3×1` 拱门将中间格设为可行走穿行格），使玩家与居民能真正从自制拱门下穿行！
2. **自定义图案贴牌（`"sign"` 魂核面）**：
   - 木雕工坊新增第 5 种功能材质「画板面（`sign_canvas`）」：在户外/室内摆放后点击该木雕可选择「贴上图案」，将玩家绘制的像素图案渲染到该平整木板上，满足路牌、门牌、店铺招牌需求。
3. **户外氛围化学反应修复（`ugc_context_chemistry.gd`）**：
   - 修复 `isle_world_props.gd` 调用 `ugc_context_chemistry` 时硬编码 `is_rain = false` 的缺陷，传入真实实时天气状态。

### 3.3 主角住宅自由搬迁与外观/庭院门补完

1. **主角住宅（及帐篷）独立 3D 幽灵搬迁**：
   - 在搭档对话「家园管理」及 `IsleHouseRenovationModal` 顶栏新增**「住宅迁移」**按钮：无需改房间结构、**免费、零工期、即时 3D 幽灵选址落成**（与搭档小屋迁移体验完全对齐；正在进行结构扩建施工期间也可在完工后随时迁移，或筹备期同步更新目标 `origin`）。
   - 选址实时调用 `HouseBlueprint.check_outdoor_footprint_site` 校验当前住宅真实占地（`fp_3x3`–`fp_5x4`），**并补齐 `rear_t` 北向后翼外包络的北侧悬崖/水体/树木碰撞校验**。
   - **野生植被自动清理**：新宅基压住原生杂草/树枝/未标记 `player_planted` 的野生树时自动清理；压住玩家种的花树或户外家具时精确标红提示。
2. **室外视觉一致性修复**：
   - 补齐 `IsleHouseBlueprint.build_outdoor_render_plan()` 对已开启 `garden_door` 的左/右侧室绘制真实**室外侧院木门与踏石**；
   - 修复搭档小屋安放在广场中央 `2×2`（`4.0 × 4.0 m`）时的模型宽度收束（`on_plaza` 态缩至 `width_m = 3.76 m, depth_m = 3.60 m`），消除左右外溢 `0.62 m` 压住广场砖缝的问题；搭档小屋选草地 `3×3` 时同步补齐与邻近建筑至少 `1` 格净空与野生杂草自动清理。

---

## 4. 植被、农畦与岩石园（石头阵）造景精控

1. **水果直种果树 & 4 阶段树龄 + 一键定格树形**：
   - `IsleRocksAndDig.plant_from_pocket` 新增支持直接埋种 `fruit_apple / fruit_pear / fruit_peach / fruit_cherry / fruit_orange`（限 `GRASS`）与 `fruit_coconut`（限 `BEACH` 或 `PathKind.SAND`），种下生成对应果树幼苗。
   - **树木 4 阶真实生长**：所有新种树苗（`sapling_hardwood`、`sapling_cedar`、果树苗）写入 `growth_stage = 1`（`1: 幼苗 0.35x → 2: 小树 0.58x → 3: 中树 0.80x → 4: 成年大树 1.00x`；仅 `stage == 4` 结果实与可砍 3 次木材；连根移栽的 `potted_tree` 完整保留原 `growth_stage`）。每日 `05:00` 若周围 `3×3` 内无紧贴的其他 `stage >= 3` 大树则自动 `+1` 阶（若紧贴排种则自然停在 `stage 3` 防树冠重度穿模；种树预览时若 `3×3` 有大树显示柔和琥珀色提示但不禁止种下）。
   - **定格树形（造景核心痛点解决）**：点击任意树苗或树木的交互胶囊新增**「定格树形 / 恢复生长」**（切换 `placement.meta["growth_locked"] = true/false`，无需塞水果卡格子即可做出错落有致的矮树灌丛林带！）。
2. **4 款四季开花灌木苗（`1×1` 可移栽矮灌木）**：
   - 在 `items_core.json` 新增 4 款灌木苗（搭档小屋右翼花木架轮换售卖，`buy_price: 280 G, sell_price: 70 G`，种下 `3` 天成年，持铲可无需体力直接连根铲起移栽）：
     - `shrub_camellia`（山茶灌木：冬末至初春盛开暖红花朵，其余季节翠绿圆润叶丛）
     - `shrub_azalea`（杜鹃灌木：春季盛开粉白双色花簇）
     - `shrub_hydrangea`（绣球灌木：夏季盛开蓝紫/粉绣球花团）
     - `shrub_osmanthus`（金桂灌木：秋季盛开暖金桂花并散微粒清香）
3. **规整耕土农畦**：
   - `IsleFarming` 放宽种植地面条件为：`Ground.GRASS` 且 `path_kind in [PathKind.NONE, PathKind.DARK_DIRT]`，使玩家可以先用深褐耕土路（`DARK_DIRT`）刷出整齐的农田畦块，再在上面直接种 6 种农作物（湿土底环与深土路自然融合）。
4. **花卉防失控蔓延**：
   - 凡在户外工作台被玩家设为**「锁定（`meta.locked == true`）」**的地面花株，在 `IsleFlowerGenetics` 跨日繁殖判定中自动等效于 `contained = true`（仍正常呈现繁茂态与蝴蝶授粉观赏，但**不再向外克隆野生长出多余花株**，无需铺透明贴图围堵）。
5. **岩石园（控石阵）友好化与防误碎保护**：
   - **防 0 体力误碎石**：修改 `IsleRocksAndDig`——日常持铲直接点击矿石**仅执行连续敲击采矿（最多 8 下），当 `stamina == 0` 或敲满 8 下后绝不自动碎石**；仅当① 角色当前 `stamina > 0` 吃过食物大力一铲，或② 玩家点击岩石菜单显式选择**「凿碎移位」**（弹单步确认后即使 `0` 体力也可凿碎岩石令其次日换位重生）时才移除岩石。
   - **确定性补石兜底**：跨日补石（`TARGET_ROCKS = 6`，每日最多补 `1` 块）在 `160` 次随机采样未命中时，自动退化为全岛合法 `3×3` 空草地格的**确定性洗牌遍历**，确保玩家精心留好 6 个石阵空位后**绝不因随机抽样轮空而多日不出石**。

---

## 5. 双人个人庭院（Yard）、AI Agent 共建与家园规划雷达图

### 5.1 个人庭院动态划界与随屋整体搬迁

1. **庭院归属几何规则（纯函数实时派生 + 可选微调，零新存档模块）**：
   - **主角庭院 `yard:hero`**：取主角帐篷/住宅占地 `Rect2i(ox, oz, fw, fh)`，默认外扩框为 **`Rect2i(ox - 2, oz - 1, fw + 4, fh + 4)`**（左右各 `2` 格、屋后 `1` 格、南门前 `3` 格）；过滤保留其中**与宅基同层（或南门前一步相连 `L0` 岸滩）、非水体、非广场、非航站门楼、非其他建筑占地及他屋门前 2 格**的陆地格。
   - **搭档庭院 `yard:partner`**：当搭档小屋安放在**草地 `3×3`** 时，取 **`Rect2i(cx - 2, cz - 1, 7, 6)`** 按同规则过滤（若与 `yard:hero` 重叠，按距各自房门曼哈顿距离更近者归属，相等归 `yard:hero`）；当搭档小屋位于广场中央 `2×2` 时，`yard:partner` 为空集。
   - **视觉呈现**：日常游玩时**完全隐藏**庭院线（保持 95%+ 纯净自然画面）；仅在开启营造模式（地形施工 / 户外摆设 / 房屋选址）或打开家园地图勾选「显示庭院」时，以柔和暖奶油色（主角 `#F08A5D` / 搭档 `#5F8EA8`）像素虚线框标出庭院范围。
2. **随屋整体搬迁（Yard Co-Relocation）**：
   - 迁移主角住宅或草地搭档小屋时，选址顶栏默认勾选 **`[✓ 连同庭院移走]`**（可点击取消仅挪房子本体）。
   - 开启时：收集原庭院框内全部玩家/Agent 放置的**家具（含桌上子摆件）、围栏、花盆、玩家种的花株/作物/灌木/移栽树**（跳过矿石、桥坡与原生未动大树），按相对房屋原点偏移 `(dx, dz)` 映射到新宅基周围：
     - 新位置格合法且无冲突 → 原样连同旋转角度、`locked` 状态、花朵基因与桌上摆件一并原子平移；
     - 新位置格落在水里、悬崖上、锁边或其他建筑上 → 自动安全收起转入 `home.renovation.temp_escrow_items`（主角庭院）或 `home.storage_items` / `home.migration_overflow` 保底（搭档自购摆件退回搭档库存），绝不丢失任何单件物品或元数据，落成后浮签提示 `"已随屋迁入 M 件庭院陈设（N 件因地形限制已收入暂存箱）"`。

### 5.2 AI Agent / MaiBot 个人庭院共建与草案协议（`M4b` 三端对齐）

严格兑现 [maivalley-gameplay.md](maivalley-gameplay.md) 第 4 节边界：**Agent 只可调整本人室内软装与本人个人庭院软装/花草，严禁改地形、铺公共路、摆拆桥坡或搬迁建筑，严禁触碰任何 `locked` 物品**。

1. **扩展 `decorate` 动词支持个人庭院（`clover` → `"yard:hero"`，`starter_uchi` → `"yard:partner"`）**：
   - 搭档（`starter_uchi`）同步开放受控 `decorate` 权限（仅限 `room == "yard:partner"` 或其二楼生活区；主角 `clover` 限 `home:player` 各房间与 `"yard:hero"`）；同时废弃并兼容重定向旧版割裂的 `_exec_place_item`（修复原代码误扣搭档物品栏且缺 `rot` 的 Bug）。
   - 支持子操作：
     - `place`: `{room: "yard:hero"|"yard:partner", kind: "place", source: "pocket"|"storage", slot, item, cx, cz, rot, host_pid?, surface_slot?}`（`rot` 支持 8 向 `0..315`；搭档从自身个人背包/小屋陈列余量取物，主角从自身口袋/家仓非锁定物取物）
     - `move`: `{room, kind: "move", uid, cx, cz, rot, host_pid?, surface_slot?}`
     - `stow`: `{room, kind: "stow", uid}`
     - `plant`: `{room, kind: "plant", slot, item, cx, cz}`（在本人庭院空草地/深土菜畦种花、种灌木或种菜）
   - **网关强校验守卫**：
     - `(cx, cz)` 必须全部落在当前角色所属 `yard:*` 格集合内（越界返回 `outside_personal_yard`）；
     - 目标 `uid` 若 `meta.locked == true` 或 `Life.is_protected` 禁止收起/覆盖，直接返回 `item_locked`；
     - 放置或移动后必须保证房屋南门进出路径 `_find_building_front_door_pos` 与主广场连通（阻挡房门返回 `blocks_doorway`）；
     - 遵守 `player > agent > autonomy` 与 `control_gen` 抢占：当玩家本人正打开营造栏或户外摆设工作台时，Agent 户外 `decorate` 请求返回 `player_decorating_busy` 礼貌让路。
2. **庭院布置草案（`curate_space` 新增 `op: "propose_yard_layout"`）**：
   - 与室内 `propose_room_layout` 对称：Agent 可提交一套非破坏性的庭院摆设草案（`<= 24` 件已有库存/庭院未锁定家具的建议坐标与说明 `note`），不直接改动世界；玩家打开户外摆设工作台时顶栏显示「主角/搭档庭院方案」半透明 3D 幽灵预览，可一键**「采纳落位」**、**「退出预览」**（无损保留草案）或**「放弃草案」**（永久删除）。
3. **观察数据与离线自治补完**：
   - `observe()["isle"]` 新增只读 `yards: {"hero": {bounds, cells_count, items, draft?}, "partner": {bounds, cells_count, items, draft?}}`；
   - 修复 `IsleVillagerAutonomy` 中搭档离线 `water_garden` 行为，使其真实对 `yard:partner` 及广场周边的花草与作物执行浇水更新湿土状态。

### 5.3 家园地图（`IsleMapModal`）升级为「营造规划雷达」

不新增弹窗，直接在既有 [isle_map_modal.gd](../godot/scripts/isle/ui/isle_map_modal.gd) 上增强：

1. **完整地物像素渲染（`_pack_tile_map_rgba`）**：
   - 补绘 **桥梁**（按朝向与跨度绘制暖木 `#C89862` / 青石 `#9EA4A8` 桥面像素与深色护栏边）、**坡道**（阶梯条纹高亮像素）、**大型户外水景/亭廊地标**以及可选开关的**主角/搭档个人庭院虚线框**。
2. **点击地图自由跳镜（Click-to-Pan Camera）**：
   - 在户外（非对话/非阻塞过场）打开地图弹窗时，**左键点击雷达地图内任意格 `(cx, cz)`**，立即脱离 `camera_rig.follow_actor` 并将自由镜头平滑定位至该格世界坐标（若当前正处于地形营造或户外摆设模式，点击后自动收起地图直接在该处继续施工；普通游览态支持双击跳镜并关闭地图，单击在底栏预览该格坐标与地物名）。
3. **16×16 Acre 规划参考线开关**：
   - 右侧图例栏底部新增紧凑切换键 `[区块线: 关/开]`，开启后在雷达地图上叠加 `7 × 6` 柔和点阵区块线，方便玩家对齐全岛中轴大道与园区划分。

---

## 6. 建议实施拆分与自动化验收清单

交由实现侧推进时，建议按以下 **4 个独立可测 Worktree / PR 批次** 落地，每批合入前必须通过 `GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot`：

1. **批次 A · 地图四档参数、群岛造陆与自由镜头耗材施工（§1）**
   - 改动范围：`isle_island_gen.gd`、`isle_onboarding_ui.gd`、`isle_terraforming.gd`、`isle_terraforming_bar.gd`、`isle_terrain_chunks.gd`、`isle_sea_field.gd`、`isle_tile_nav.gd`、`isle_designs.gd`、`isle_nook_stop.gd`、`meadow_grass.gdshader`、`m7_flora_farm_cafe.json`。
   - 新增专项检查：`godot/tools/isle_archipelago_reclamation_check.gd`（覆盖 `mini..large` 4 档开局连通性、填海/填湖造陆→水深图与游泳口同步、群岛 `SEA` 海峡撑杆跳、口袋+家仓自动扣材、防刷钱校验、按笔拖拽锁层与 64 步 Undo/Redo 材料无损退回）。
2. **批次 B · 桥坡家具化、工作台直造直摆、5 款 3D 桥型与住宅自由搬迁（§2.1 + §3.3）**
   - 改动范围：`items_core.json`、`recipes_diy.json`、`isle_nook_stop.gd`、`isle_diy_modal.gd`、`isle_outdoor_decor_ui.gd`、`isle_world_props.gd`、`isle_construction.gd`、`isle_house_blueprint.gd`、`isle_house_renovation.gd`、`isle_house_renovation_modal.gd`、`isle_town_hall.gd`、`isle_villagers.gd`；同步更新旧募捐桥测试 `isle_m4_community_check.gd` / `isle_m1_arrival_check.gd`。
   - 新增专项检查：`godot/tools/isle_craftable_bridge_incline_check.gd`（覆盖工作台联仓制作 5 桥 4 坡、`2..5` 格内河与群岛海峡动态跨度摆放、挪动/收回与在途角色保护、旧存档桥坡与未完募捐款自动迁移、主角住宅免费即时搬迁、`rear_t` 与 `garden_door` 室外几何）。
3. **批次 C · 户外工作台联仓、室外桌面叠放、连墙栅栏门、10 款日常景观件与植物岩石精控（§2.2 + §3.1 + §3.2 + §4）**
   - 改动范围：`isle_outdoor_decor_ui.gd`、`isle_world_props.gd`、`items_core.json`、`recipes_diy.json`、`outdoor_building_builder.gd`、`isle_custom_woodcraft.gd`、`isle_ugc_validator.gd`、`ugc_context_chemistry.gd`、`isle_rocks_and_dig.gd`、`isle_farming.gd`、`isle_flower_genetics.gd`、`isle_tile_nav.gd`。
   - 新增专项检查：`godot/tools/isle_outdoor_landscaping_craft_check.gd`（覆盖 `open_workbench()` 联仓存取、户外餐桌/摊台叠放小物与联动挪移、7 款栅栏四邻位掩码拼接与栅栏门自动通行、可穿行拱门/木雕双柱复合碰撞、图案木路标、水果种树 + 4 阶树龄定格、4 季灌木、深土路种菜、锁定花株防蔓延、0 体力敲石防误碎与石头园确定性补石）+ Metal `Forward+` 实机录屏核验 `-28.5°` 敞亭/拱门零遮挡。
4. **批次 D · 双人个人庭院、随屋搬迁、Agent 庭院共建动词与地图规划雷达（§5 + 文档总账同步）**
   - 改动范围：`isle_resident_gateway.gd`、`isle_agent_living.gd`、`isle_villager_autonomy.gd`、`mai_valley_resident_sdk.py`、`mai_valley_mcp.py`、`isle_map_modal.gd`；全部验收通过后同步更新 `valley/AGENTS.md`、`valley/docs/maivalley-gameplay.md`、`valley/docs/acnh_phase_progress.md`、`valley/docs/README.md` 与 `valley/tools/resident_agent/README.md`。
   - 新增专项检查：`godot/tools/isle_personal_yard_co_build_check.gd`（覆盖 `yard:hero` / `yard:partner` 划界、迁屋连同庭院平移与冲突暂存箱、Agent 庭院 `decorate` 越界/`locked`/堵门/玩家施工抢占四重拦截、庭院布置草案预览采纳、搭档离线真实浇花、地图桥坡渲染与点击跳镜）。
