# 05 · Agent 接入：世界接口 + MaiBot / Hermes 适配

> 已定：初版接入 **MaiBot** 和 **Hermes Agent** 两种后端。重点是**游戏内的事件、交互、场景情况**要能以结构化方式提供给 Agent，Agent 也要能以受控的方式「做事」。
> 设计原则：**游戏是身体，Agent 是灵魂**。走路、碰撞、动画永远由本地负责；Agent 只表达「意图」，由游戏校验后执行。

## 1. 总体架构

```mermaid
flowchart LR
  subgraph Game["网页游戏（身体）"]
    SIM["本地模拟<br/>状态机 / 日程 / 物理"]
    WI["世界接口 World Interface<br/>感知 + 事件 + 行动"]
    BR["Brain 调度器<br/>触发时机 / 预算 / 回退"]
    RB["RuleBrain<br/>离线兜底"]
    SIM <--> WI
    WI <--> BR
    BR --> RB
  end
  BR <--> MA["MaiBot 适配器"]
  BR <--> HA["Hermes 适配器"]
  MA <-->|"桌宠式远端协议<br/>WebSocket + HTTP"| MB["MaiBot WebUI / Bot"]
  HA <-->|"OpenAI 兼容 API<br/>（可选 MCP 桥）"| HE["Hermes gateway"]
```

- **世界接口**是这次要补的核心，和具体后端无关。它负责三件事：生成**场景快照**、整理**事件流**、校验并执行**行动**。
- **适配器**只负责把世界接口的数据翻译成各家协议。
- 任何时候连接失败、超时或返回不合格，**立即回退到 RuleBrain**，游戏不卡、不空白。

---

## 2. 感知：场景快照（Snapshot）

每次调用 Agent 时附带一份**精简快照**，约 300–600 token，按需裁剪。

```json
{
  "time": { "clock": "07:42", "day": 12, "season": "spring", "weather": "light_rain", "daylight": "morning" },
  "self": {
    "id": "clover", "name": "小苜", "traits": ["爱读书", "怕冷"],
    "mood": 0.72, "energy": 0.55, "stars": 5,
    "location": { "scene": "indoor", "house": "stone_library#2", "near": "fireplace" },
    "pose": "sit", "holding": null, "inventory": ["apple", "pinecone"]
  },
  "nearby_furniture": [
    { "id": "f_armchair_1", "kind": "armchair", "affords": ["sit", "nap"], "state": "free" },
    { "id": "f_kettle_1", "kind": "kettle", "affords": ["brew_tea"], "state": "cold" },
    { "id": "f_book_3", "kind": "book", "affords": ["read"], "state": "open_p42" }
  ],
  "nearby_residents": [
    { "id": "whale", "name": "小鲸", "relation": "好朋友", "doing": "watering_flowers", "distance": "outside" }
  ],
  "player": { "focus_session": { "active": true, "elapsed_min": 18, "planned_min": 25 }, "last_interaction_min_ago": 40 },
  "shop_today": ["lantern_paper", "teacup_blue", "rug_round"],
  "recent_events_summary": "早上下起小雨；你送的苹果还在包里；小鲸昨天说想一起看星星。"
}
```

**裁剪规则**
- 只放「附近」的家具和居民（同一个房间，或户外半径 N 格以内）。
- 家具只给 `id`、`kind`、`affords`、`state`。`affords` 来自家具行为元数据，这就是她的**行动空间**。
- `player.focus_session.active` 为真时，提示 Agent「用户正在专注，保持安静陪伴」。
- 只提供游戏内数据。**桌宠协议里的截屏、读取运行中应用这两项在网页版一律不支持**。

---

## 3. 事件流（Events）

游戏里发生的事统一写成事件，并按重要度分级：

| 分级 | 处理方式 | 例子 |
|---|---|---|
| **P0 立即** | 立刻触发一次 Agent 调用 | 用户戳她、和她聊天、送礼、投喂、帮她收拾小包、换装 |
| **P1 汇总** | 存进待发队列，在下一次规划或互动调用时一起带上（去重、合并） | 买到东西、和某人坐在一起、关系升级、彩虹或流星、天气变化、小摊上新、星星入账、专注结束 |
| **P2 仅本地** | 不发给 Agent，只写进当天日志（日记和离线补算会用到） | 走路、普通地坐下或起身、日常使用家具 |

**事件格式**
```json
{ "t": "day12 07:30", "type": "gift_received", "level": "P0",
  "actor": "player", "target": "clover", "data": { "item": "teacup_blue" },
  "text": "你送了她一只蓝色茶杯" }
```
每个事件都带一句 `text`，供不支持结构化输入的后端（比如 MaiBot 的临时方案）直接使用。

**事件类型清单（初版）**

| 类别 | 类型 |
|---|---|
| 用户互动 | `poked`、`chat`、`gift_received`、`fed`、`outfit_changed`、`suggestion`（建议今天做什么）、`bag_packed`、`photo_taken` |
| 社交 | `met`、`sat_together`、`gift_exchanged`、`visited`、`relation_up` |
| 环境 | `weather_changed`、`rainbow`、`meteor_shower`、`sunrise`、`sunset` |
| 经济 | `stars_earned`、`shop_restocked`、`purchased` |
| 生活 | `woke_up`、`went_to_bed`、`used_furniture`（只记 P1 级的特殊使用）、`moved_in` |
| 专注 | `focus_started`、`focus_break`、`focus_ended` |

---

## 4. 行动：Agent 能做什么（Actions）

Agent 只能从**白名单动作**里选。游戏校验后交给本地状态机执行（寻路、动画、碰撞全在本地）。

| 动作 | 参数 | 校验 / 说明 |
|---|---|---|
| `say` | `text`（≤ 60 字）、`emote?` | 显示成头顶对话气泡，写进对话本；专注期间自动降级为表情 |
| `emote` | `type`：开心 / 害羞 / 困 / 生气 / 爱心 / 问号 / 音符 | — |
| `go_to` | `target`：家具 id、居民 id 或地点名 | 目标必须存在且可达 |
| `use` | `furniture_id`、`action` | `action` 必须在该家具的 `affords` 里，且家具空闲 |
| `buy` | `item_id` | 必须在今日货架上，星星足够，**只有她自己能买**（玩家只能建议） |
| `gift` | `item_id`、`to` | 物品在背包里，目标居民在附近 |
| `visit` | `resident_id` | 按关系等级解锁（好朋友以上） |
| `set_plan` | `blocks[]`：`{from, to, activity, target?}` | 早上规划用；本地按计划执行，冲突时本地裁决 |
| `write_diary` | `text`（≤ 300 字）、`mood` | 晚上用；写进日记本 |
| `remember_line` | `key`、`text` | 缓存口头禅和对某物的评价，供本地日常复用（省 token） |
| `ignore` | — | 她可以选择不回应（MaiBot 本身就会决定要不要回复） |

**校验失败**时把错误原因返回给 Agent（如果后端支持多轮或工具调用），否则直接丢弃这个动作，由本地兜底。
**限流**：每次调用最多执行 3 个动作；`say` 每分钟最多 2 次。

---

## 5. 什么时候调用（成本控制）

| 时机 | 输入 | 期望输出 | 频率 |
|---|---|---|---|
| **早上规划** | 快照 + 昨天的 P1 汇总 + 今日货架 | `set_plan`（可以含 `buy`）+ 一句早安 `say` | 每位接入的居民每天 1 次 |
| **晚上日记** | 当天日志（P1 + 部分 P2 摘要） | `write_diary` + 若干 `remember_line` | 每天 1 次 |
| **用户互动** | 快照 + P0 事件 + 队列里的 P1 | `say` / `emote` / `use`… | 按需，有每日上限 |
| **居民相遇** | 双方简况 + 地点 | 一次调用生成整段互动（几句对白、是否送礼、关系变化） | 每对居民每天最多 2 次 |
| **重要事件** | 彩虹、流星、乔迁等 | 一句反应或一个动作 | 偶发 |

- **每日预算**：超出后她会说「今天有点累了」，然后由 RuleBrain 接管到第二天。
- **专注期间**：除非用户主动互动，否则不调用。

---

## 6. MaiBot 适配器

**复用桌宠的远端协议**（参考 `MaiBot.Connection/DesktopPet/DesktopPetConnection.cs`）：
- 连接：WebUI 密码登录 → 选择 Bot → WebSocket `api/host/bots/{botId}/proxy/api/webui/desktop-pet/remote/ws`。
- 握手：`hello`（带 `version`、`client_id`、`capabilities`）→ `ready`；按服务端给的 `heartbeat_interval` 发 ping 和 pong；断线后按 1→30 秒指数退避重连。
- MaiBot 发来的每条指令都要回 `ack`；遇到不支持的指令回错误（和桌宠的 `default` 分支一样）。

**指令映射**

| MaiBot 指令 | 游戏里的表现 |
|---|---|
| `thinking` | 她头顶出现「…」思考气泡 |
| `thinking_caption` | 思考气泡里的小字 |
| `reply` / `notice` | 对话气泡，并写进对话本 |
| `idle` | 收起气泡 |
| `history` | 同步对话本 |
| `show` | 镜头移到她身上 |
| `skin` | 预留：换装 / 外观（可以和捏人系统打通） |
| `capture_screen` / `applications` | 网页版不支持，回错误 |

| 游戏事件 | 发给 MaiBot |
|---|---|
| 用户戳她 | `clicked`（协议已有） |
| 用户聊天 | `POST .../chat/{requestId}`，带请求头 `X-Desktop-Pet-Connection` |

**缺口与方案**（桌宠协议只支持聊天）
- **推荐：在 MaiBot 端做一个「valley」插件或协议扩展**，新增以下消息：
  - 游戏 → MaiBot：`world_snapshot`、`world_events`、`plan_request`、`diary_request`、`encounter_request`
  - MaiBot → 游戏：`actions`（结构同第 4 节）
  
  这样世界信息走独立通道，不会混进聊天记忆。
- **临时方案**（扩展做好之前）：把 P1 事件的 `text` 合并成一条带固定前缀的 notice 式聊天消息发过去，再从回复里解析 `[动作:...]` 标记。缺点是会混进她的聊天记忆，只能用于验证。
- **网页连接限制**：浏览器的 WebSocket 不能带自定义请求头，跨域 cookie 也受限。**推荐把游戏页面挂在 WebUI 同源下**，作为 WebUI 的一个页面；否则需要 MaiBot 端开放跨域（CORS）。
- **一个 Bot 同时只允许一个客户端**：初版只让「女儿」这一位居民接 MaiBot，其他居民用 RuleBrain。如果想多位居民都接，就开多个 Bot、建多条连接。

---

## 7. Hermes 适配器

Hermes Agent（Nous Research）提供两种接入方式：

**A. OpenAI 兼容 API（初版用这个）**
- 在 Hermes 的 `~/.hermes/.env` 里设置 `API_SERVER_ENABLED=true` 和 `API_SERVER_KEY=...`，然后运行 `hermes gateway`，默认监听 `http://127.0.0.1:8642/v1`。
- 浏览器直接调用时需要配置 `API_SERVER_CORS_ORIGINS=<游戏页面的源>`。
- 调用 `POST /v1/chat/completions`，请求头带 `Authorization: Bearer <key>`；用会话头（`X-Hermes-Session-Id`）保持同一位居民的上下文连续。
- System 消息写居民设定和规则；user 消息放「快照 + 事件 + 本次任务」；要求只返回 JSON 动作数组（第 4 节的格式），本地校验。
- **多位居民**：Hermes 支持多 profile（`hermes -p <name> gateway`），一位居民对应一个 profile、一个端口，各自独立记忆。

**B. MCP 工具（P 后期，可选）**
- 用一个本地小桥接进程（Node）：网页游戏通过 WebSocket 连上它，它再以 HTTP MCP Server 的形式暴露工具。
  - 查询类：`look_around`、`get_inventory`、`get_shop`、`get_relationships`、`get_today_log`
  - 行动类：第 4 节的全部动作
- 在 Hermes 的 `config.yaml` 里用 `mcp_servers` 接入。这样 Hermes 可以主动「看一看周围」再决定做什么，体验最接近「真的住在岛上」。
- 再配一个 `mai-valley-resident` 技能（Hermes 支持 agentskills.io 标准），写清楚「怎么当一个好居民」：别刷屏、专注时保持安静、按性格行事。

---

## 8. 本地侧必须具备的东西

- `WorldInterface`：`snapshot(residentId)`、`drainEvents(residentId, level)`、`applyActions(residentId, actions)` → 返回每个动作的执行结果。
- `BrainScheduler`：管理触发时机、每日预算、超时（例如 20 秒）、回退到 RuleBrain、在 UI 上显示连接状态（连接中 / 已连接 / 重连中 / 需要登录 / 被拒绝，沿用桌宠的五种状态）。
- `ActionValidator`：白名单、参数校验、限流。
- `LineCache`：`remember_line` 缓存，RuleBrain 日常优先复用这些台词。
- **设置页**：每位居民选后端（规则 / MaiBot / Hermes）和对应的连接参数。API key 只存在本地。
- **调试面板**（开发用）：查看最近一次的快照、事件队列、Agent 原始回复、校验结果。
