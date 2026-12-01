# 07 · 初版玩法架构与 Agent 世界接口指南

> 本文梳理 Mai Valley v1 的核心玩法闭环（[src/gameplay.js](../src/gameplay.js)、[src/world-data.js](../src/world-data.js)、[src/save-system.js](../src/save-system.js)）、多房型切面室内架构（[src/indoor-renderer.js](../src/indoor-renderer.js)）以及完整的 **Agent 世界接口与 MaiBot / Hermes 接入方案**（[src/agent-brain.js](../src/agent-brain.js)、[tools/hermes_mcp_bridge.mjs](../tools/hermes_mcp_bridge.mjs)）。

---

## 一、核心玩法架构与温柔闭环（`src/gameplay.js`）

Mai Valley 的身份定位是**无化身看护者（Caretaker）**与**有自主灵魂的岛屿居民（最多同住 4 位）**：你随时可以「接管操控」陪她逛岛、打理菜园，也可以随时「放手陪伴」看她们按性格自主生活、串门喝茶与写日记。

```mermaid
flowchart LR
  A["专注陪伴<br/>沙漏/蜡烛/番茄钟"] --> B["星星罐入账<br/>每日上限 8 颗"]
  B --> C["岛上小摊<br/>每日刷新 6 件货"]
  C --> D["她按性格自主买下<br/>你可贴心愿签建议"]
  D --> E["布置主屋与居民小屋<br/>44 家具 + 12 墙地"]
  E --> F["居民使用家具<br/>舒适度与心情提升"]
  F --> G["居民 4 级关系互动<br/>串门 / 互赠纪念礼"]
  G --> H["夜晚台灯日记<br/>照片墙 & 新居民入住信"]
  H --> A
```

### 1. 三套预设开局模式与 8 步可跳过引导
- **`fresh_new_island`（`?mode=new`）**：1 位初遇居民从码头提箱登岛，串联 [src/ui-hud.js](../src/ui-hud.js) 中的 `ONBOARDING_STEPS`（共 8 步，每步皆可单步跳过或一键结束引导）。
- **`playable_slice_p55`（`?mode=slice`）**：P5.5 可玩切片——2 位居民、2 种房型与精选家具，快速体验「专注 → 星星 → 自主购物 → 摆放 → 日记」完整闭环。
- **`full_cozy_island`（`?mode=full`）**：4 位预设伙伴（`marina`、`asya`、`clover`、`whale`）覆盖全部 **8 种性格标签**（`爱读书`、`贪吃`、`好动`、`怕冷`、`浪漫`、`整洁`、`迷糊`、`热心`），完整入住 4 座特色小屋。

### 2. 场景化专注陪伴与「星星由她自己花」规则
- **专注计时（`startFocusSession` / `tickFocusSession` / `completeFocusSession`）**：
  - 使用真实挂钟时间戳计算（浏览器标签页切后台后仍按真实流逝时长结算）；进入专注后外围 HUD 自动隐去，仅保留角落轻柔退出与轻戳入口，**无焦虑倒计时数字**。
  - 计时同步映射到场景内的 `hourglass_wood`（落沙进度）、`candle_timer`（蜂蜡融化）、`clock_tomato`（指针转角）与 `star_jar`（瓶内闪烁星粒）；中段休息时 `kettle_copper` 自动切换至 `steaming` 冒出热气。
  - 星星每日上限 **`FOCUS_DAILY_STAR_CAP = 8`**，提前结束绝不扣星。
- **自主小摊（`residentBrowseShop` / `suggestShopItem`）**：
  - 每日按日期确定性刷新 6 件货（家具与礼物）。看护者直接购买会被引擎以 `RESIDENT_ONLY_PURCHASE` 温柔拦截，只允许贴上「心愿签」提建议；居民会根据个人性格偏好、心愿签软加权以及是否想给好朋友挑礼物，自主决定用自己的星星买下什么。

### 3. 采集、6 块菜园、10 款茶点与 12 + 13 互动体系
- **采集与菜园**：摇树落果、采摘野花与收集木石枝（15 种采集物）；岛上 6 块翻土菜园支持种植 `strawberry` / `tomato` / `mint` / `pumpkin` / `chamomile` / `carrot`（4 个生长阶段，**永不枯萎**），配合 `RECIPES_CATALOG` 制作 5 款花果茶与 5 款烘焙点心（可投喂、赠礼或少量换星）。
- **看护者 → 居民（12 种 `CARETAKER_INTERACTIONS`）**：摸头、聊聊天、投喂茶点、送礼物、接管/放手、一起专注、建议日程、收拾出门小包、哄睡/叫醒、换装造型、拍拍立得纪念照、读夜晚日记、布置小屋（摆放后触发性格点评）。
- **居民 ↔ 居民（13 种 `RESIDENT_INTERACTIONS`）**：按 `认识 → 熟悉 → 好朋友 → 挚友` 4 级关系解锁打招呼、并排坐、一起喝茶、串门拜访、互送签名纪念礼（摆上 `gift_shelf`）、一起看星星/彩虹等事件。
- **存档与离线补算（[src/save-system.js](../src/save-system.js)）**：持久化至 `localStorage`（键名 `mai_valley_save_v1`），支持带校验和的 JSON 导入/导出；回归时由 `computeOfflineCatchUp` 推进作物成熟、刷新每日小摊，并按性格生成温暖的「你不在岛上的时候…」明信片回忆。

---

## 二、多房型数据与切面室内渲染架构（`world-data.js` + `indoor-renderer.js`）

所有建筑外观与室内布局均以数据驱动统一声明在 `HOUSE_TYPES` 中，外观精灵来自 [src/sprites-houses.js](../src/sprites-houses.js)（整栋精灵 + `zoneId 1..4` 调色板换色 + 夜晚窗光遮罩），切面室内由 [src/indoor-renderer.js](../src/indoor-renderer.js) 渲染：

| 房型 ID | 名称 | 室内轮廓 (`roomShape`) | 特色建筑结构与固定设施 | 预设配色变体（共 21 套） |
| :--- | :--- | :--- | :--- | :--- |
| `main_house` | 岛屿主屋（Lv1–3） | `rect`（逐级扩宽） | 露明木梁、挂钟、红砖壁炉；Lv2–3 增设晴日茶水吧台与彩旗；Lv3 升级拱形三窗 | `classic` / `meadow` / `harbor` |
| `wood_cottage` | 暖阳木屋 | `rect` | 切面圆木榫头、居中石砌烟囱壁炉、垂挂干香草束、靠窗拼布床 | `terracotta` / `moss` / `slate` |
| `stone_library` | 石砌书屋 | `rect` | 青苔石砌拱框、顶天立地嵌入式整墙书架与黄铜滑轨、左侧拱窗阅读角地毯 | `slate` / `moss` / `lavender` |
| `mushroom_house` | 童话蘑菇屋 | `round`（真圆形裁剪） | 厚重波点蘑菇伞盖切面拱顶、弧形菌褶、双圆舷窗、星点木饰与圆形地板纹饰 | `berry` / `sky` / `lavender` |
| `tree_house` | 林间树屋 | `two_floor`（双层） | 楼下起居 + 木爬梯通向二层睡眠阁楼、Y 排序木栏杆、穿屋古橡树干与窗外树冠 | `moss` / `thatch` / `berry` |
| `windmill_tower` | 晴空风车塔 | `tall_narrow`（窄高） | 旋转黄铜风车齿轮、西墙曲线螺旋木梯、东墙嵌入式石窗龛、飘过北侧飘窗与光束的风车翼投影 | `slate` / `terracotta` / `lavender` |
| `caravan_wagon` | 旅行篷车 | `compact`（紧凑拱顶） | 弧形拱顶木肋、烟囱筒、发光彩灯串、内置拼布沙发小床、折叠煮茶台与底部露出木轮 | `teal` / `berry` / `sage` |

### 室内渲染与交互要点
- **主题联动（`resolveIndoorThemes`）**：优先采用玩家自定义的 `wallpaperId` / `floorId`，否则自动映射当前房屋 `colorSchemeId` 对应的墙纸、地板与屋顶/门框点缀色阶，并调用 `renderWallFloorTheme` 绘制。
- **防遮挡智能 Y-Sort**：`floor` 层（地毯/坐垫）先画 → `wall` 层（挂画/照片墙）→ 窗光光束 → `solid` / `tabletop` / 树屋阁楼栏杆 / 居民严格按纵坐标排序：
  - `tabletop` 摆件（星星罐、沙漏、地球仪、茶壶、音乐盒等）自动识别下方承托桌台，抬升排序深度使其稳坐桌面之上；
  - `isSeatFurniture` 坐具排序略低于落座锚点，保证坐下的角色完整坐于坐垫之上而非被椅垫遮挡。
- **HD-2D 点光源输出**：`renderHouseInteriorScene` 统一以 `#171210` 填充切面外虚空（对齐 `shaders.js` 的 `roomInteriorMask` 阈值），并汇总壁炉、台灯、灯笼、星星罐、篷车串灯与天色窗户为最多 16 盏室内 `pointLights`，直接交给 `createHd2dPipeline(gl).render(...)` 渲染暖色光池与泛光。
- **交互命中与摆放预览**：`hitTestIndoorScene(px, py, sceneParams)` 按 `exit_mat → tree_ladder → placed furniture（含最近座位） → fixed features → walkable floor/loft` 优先级返回命中对象；传入 `placementPreview` 即可渲染兼容矩形/圆形/双层区域的摆放网格与半透合法性预览。

---

## 三、Agent 世界接口架构（`src/agent-brain.js`）

核心设计原则：**游戏是身体，Agent 是灵魂**。寻路、防卡死碰撞、弹簧关节动画与渲染永远由本地引擎执行；外部 Agent 仅通过与后端无关的 **世界接口（`WorldInterface`）** 感知岛屿并返回白名单意图。

```mermaid
flowchart LR
  SIM["gameplay.js<br/>本地状态机与物理"] <--> WI["WorldInterface<br/>快照 / 事件流 / 动作校验"]
  WI <--> BS["BrainScheduler<br/>5 类时机 / 预算 / 20s 超时回退"]
  BS --> RB["RuleBrain<br/>离线性格规则 + LineCache"]
  BS <--> MB["MaiBotBrain<br/>远端桌宠 WS + HTTP"]
  BS <--> HB["HermesBrain<br/>OpenAI API / 本地 MCP 桥"]
```

### 1. 精简场景快照（`WorldInterface.snapshot(residentId)`）
每次调用附带约 **300–600 token** 的裁剪 JSON 快照，包含：`time`（时钟/天数/天气/光段）、`self`（性格/心情/精力/星星/位置/姿态/背包）、`nearby_furniture`（仅限当前房间或附近半径内，含 `id`/`kind`/`affords`/`state`）、`nearby_residents`、`player.focus_session`、`shop_today` 与 `recent_events_summary`。
> **隐私与安全边界**：绝不采集或上传宿主机截屏、剪贴板或运行中应用列表；仅传递麦麦谷岛内状态。

### 2. 三级事件流（28 种 `STANDARD_EVENT_TYPES`）
- **`P0`（立即触发）**：用户戳她（`poked`）、聊天（`chat`）、送礼（`gift_received`）、投喂（`fed`）、换装（`outfit_changed`）、日程建议（`suggestion`）、收拾小包（`bag_packed`）、拍照（`photo_taken`）。
- **`P1`（入队去重合并，随下次调用附带）**：购物、同坐、关系升级、彩虹/流星、天气变化、小摊上新、星星入账、专注起止、新居民入住等。
- **`P2`（仅写入本地当天日志）**：普通步行与常规使用家具，供夜晚写日记与离线补算汇总使用。
每条事件均自动生成自然中文 `text` 摘要（`formatEventText`），便于任意纯文本或桥接后端直接理解。

### 3. 11 个白名单行动与严格校验（`ActionValidator`）
单次调用最多执行 **3 个动作**，所有动作均经本地校验后执行：

| 动作 | 关键参数 | 校验与限流规则 |
| :--- | :--- | :--- |
| `say` | `text`, `emote?` | `text <= 60` 字；每分钟最多 2 次；**专注期间非直接聊天回复自动降级为安静 `emote`** |
| `emote` | `type` | 限 7 种：`开心` / `害羞` / `困` / `生气` / `爱心` / `问号` / `音符` |
| `go_to` | `target` | 目标家具 ID、居民 ID 或已知地点必须存在且可达 |
| `use` | `furniture_id`, `action` | `action` 必须属于该家具的 `affords` 列表且当前空闲 |
| `buy` | `item_id` | 必须在 `shop_today` 且该居民 `stars` 足够（**仅居民本人可买**） |
| `gift` | `item_id`, `to` | 物品在本人背包中且目标伙伴在附近 |
| `visit` | `resident_id` | 需双方关系达到 `好朋友` 或 `挚友` |
| `set_plan` | `blocks[]` | 早间日程规划，冲突时由本地状态机裁决 |
| `write_diary` | `text`, `mood` | 夜晚日记（`text <= 300` 字）与情绪标签 |
| `remember_line` | `key`, `text` | 写入 `LineCache` 持久化缓存，供 `RuleBrain` 在日常/离线时复用她的专属口吻 |
| `ignore` | `reason?` | 保持专注或安静发呆，不强制回复 |

### 4. 调用时机、预算与零卡顿回退（`BrainScheduler`）
- **5 类触发时机**：早上规划（每居民每日 1 次）、夜晚日记（每日 1 次）、用户互动（按需）、居民相遇（每对每日上限 2 次）、重要岛屿事件（彩虹/流星/乔迁）。
- **每日额度与保护**：达到每日调用预算后温柔收尾（`今天有点累啦，想早点歇会儿～`）并切换为 `RuleBrain`；专注模式期间除非用户主动聊天否则保持静默；任何网络超时（`20s AbortController`）、断线或非法 JSON 响应均**瞬时回退到 `RuleBrain`**。

---

## 四、外部 Agent 接入配置指南

### 方案 A：接入 MaiBot（`MaiBotBrain`）
复用 MaiBot 桌宠远端协议（WebUI 认证 + WebSocket 代理通道）：
1. 在 **岛屿设置 → Agent 灵魂配置** 中将指定居民切为 `MaiBot 远端桌宠`，填入 MaiBot Host URL 与 WebUI 密码登录后选择目标 Bot。
2. 客户端自动连接 `ws(s)://<host>/api/host/bots/<botId>/proxy/api/webui/desktop-pet/remote/ws`，完成 `hello`（声明 `capabilities: { screen_read: false }`）→ `ready` 握手、`ping/pong` 心跳、`1..30s` 指数退避重连及指令 `ack` 回执，并在 UI 显示 5 种连接状态（`连接中 / 已连接 / 重连中 / 需要登录 / 被拒绝`）。
3. 协议双模式：
   - **`valley_ext`（推荐）**：当服务端支持 `capabilities.valley_ext` 时，走独立结构化 `world_snapshot` / `world_events` / `actions` 通道，不污染日常聊天记忆。
   - **`chat_bridge`（兼容模式）**：在未安装扩展插件时自动降级，通过 `POST .../chat/{requestId}`（携带 `X-Desktop-Pet-Connection` 请求头）发送带前缀的场景摘要并解析回复中的 `[动作:...]` 标记。
4. 网页端明确向 `capture_screen` 与 `applications` 指令回传拒绝 `ack`。若跨源部署，请在 MaiBot 端放行游戏页面所在 Origin 的 CORS，或将 `valley/` 静态挂载在 WebUI 同源路径下。

### 方案 B：接入 Hermes Agent（OpenAI 兼容 API）
1. 在 Hermes 的 `~/.hermes/.env` 中开启 API 服务并放行浏览器来源：
   ```dotenv
   API_SERVER_ENABLED=true
   API_SERVER_KEY=your-local-secret
   API_SERVER_CORS_ORIGINS=http://localhost:8080,http://127.0.0.1:8080
   ```
2. 启动网关 `hermes gateway`（默认监听 `http://127.0.0.1:8642/v1`；多位居民可分别运行 `hermes -p <resident> gateway` 隔离记忆）。
3. 在游戏 **岛屿设置 → Agent 灵魂配置** 中填入 Base URL、API Key 与 `X-Hermes-Session-Id`（API Key 仅保存于浏览器本地）。`HermesBrain` 会附带角色设定、场景快照与事件请求 JSON 动作数组，经 `extractActionsFromLLMText` 与 `ActionValidator` 校验后执行。

### 方案 C：Hermes 本地 MCP 桥接 + 居民技能（进阶推荐）
若希望 Hermes 主动调用工具「环顾四周、翻看小摊、检查关系」再做决定，可启用仓库自带的零依赖本地桥接器 [tools/hermes_mcp_bridge.mjs](../tools/hermes_mcp_bridge.mjs)：

```bash
# 1. 运行内置自检（验证 WS 握手 + 全部 16 个 MCP 工具 + 专注降级/频控/白名单校验）
node valley/tools/hermes_mcp_bridge.mjs --self-test

# 2. 启动本地 WebSocket <-> HTTP MCP 桥（同时支持 --stdio 模式）
node valley/tools/hermes_mcp_bridge.mjs --port 8765
```

在 Hermes 的 `config.yaml` 中添加本地 MCP Server，并安装居民行为技能 [tools/mai-valley-resident/SKILL.md](../tools/mai-valley-resident/SKILL.md)：

```yaml
mcp_servers:
  mai_valley:
    url: "http://127.0.0.1:8765/mcp"
```

桥接器暴露 **5 个只读感知工具**（`look_around`、`get_inventory`、`get_shop`、`get_relationships`、`get_today_log`）与 **11 个白名单行动工具**（`say`、`emote`、`go_to`、`use`、`buy`、`gift`、`visit`、`set_plan`、`write_diary`、`remember_line`、`ignore`），全部与 `agent-brain.js` 保持同一套校验与限流标准。

---

## 五、世界接口调试抽屉与自动化自测

- **内建调试抽屉**：点击 HUD 右上角 `调试` 打开可折叠的 **世界接口与调试面板**，实时观察 `WorldInterface.snapshot()` JSON、P0/P1/P2 事件流、原始 Agent 回复与 `ActionValidator` 校验结果、每日预算计数，并可一键触发晴昼/黄昏/月夜/细雨/雨后彩虹/流星雨、早安规划、夜晚日记与时间倍速。
- **离线自动化回归测试**：
  ```bash
  node valley/tools/test_agent_brain.mjs          # 12/12：Rule/Hermes/MaiBot 协议、限流、专注降级与超时回退
  node valley/tools/test_gameplay.mjs             # 10/10：专注、星星、小摊、装修、菜园、社交、存档与离线补算
  node valley/tools/hermes_mcp_bridge.mjs --self-test # 本地 WS <-> MCP 16 工具端到端自检
  ```
