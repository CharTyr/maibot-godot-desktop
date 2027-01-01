# MaiValley 角色接入包

[Android 测试包](../../README.md#android-测试包)中的回环地址指向手机本机。在电脑上运行的 Agent 无法通过电脑自己的 `127.0.0.1` 直接连接手机游戏。

鹈鹕「吃不下」属于野鸟自主行为，不占用角色控制权，不要求 Agent 停止行走或执行喂食。

牧场的自动路线只在本地自主生活时运行。串门抚摸是访客本地互动，不授予远程代管权限。单人远行的观鸟记录归玩家，Agent 无权代为指认。拍照时的特写只改变预览，麦麦自主抓拍仍需玩家指认。

[家园牧场](../../docs/pasture-and-birds.md) 通过 `look` 中的 `pasture` 返回棚舍、位置和住户。走到目标附近后用 `tend`。棚舍 `pid` 支持 `feed`、`clean`、`recall`、`release`，动物 `pid` 支持 `pet`、`brush`、`collect`。例如 `{"pid":"animal_1","task":"collect"}`。照料与收取遵循托管权限，添料仅使用专用库存。

在运行游戏的电脑上使用 Python 3.9 及以上版本（仅依赖标准库），走本机回环 TCP 与 MCP stdio（`serverInfo.version = "1.4.0"`）。支持单角色隔离模式（`clover`、`starter_uchi` 或家园中新建的常驻居民 ID 如 `res_000001`）以及单进程双初始角色模式（`MAIVALLEY_RESIDENT=both`）。

打包清单（`python3 tools/build_resident_agent.py` → `dist/MaiValley-Agent.zip`）：`mai_valley_mcp.py`、`mai_valley_resident_sdk.py`、`mai_valley_ws_relay.py`、`README.md`、`mcp.example.json`（均扁平放在 `MaiValley-Agent/` 下，不含任何凭证或存档）。

切换到桌宠模式后，岛上的时间、全岛居民活动和现有 Agent 连接继续运行。`look` 仍按需返回所控制居民看到的岛屿画面，桌面窗口不在取景范围内。

接管居民时，本地临时安排的看花、观察鱼虫等短活动会让出控制权。这些动作不写手帐。正在执行的正式休闲路线会保留，接管后可用 `observe` 查看当前活动，再决定继续或取消。

> **MaiBot 伴随模式说明**：若通过 MaiBot 同步聊天并按权限短时执行岛上行动，推荐使用仓库配套的 [MaiBot 1.x 扩展插件](../maibot_plugin/maivalley_companion/README.md)，或在接入本 MCP 服务时设置 `MAIVALLEY_COMPANION_MODE=1`（`resident_context`/`wait_interaction`/`recall`/`observe`/`shop`/`wait_action` 走 `acquire_lease=false, client_kind="maibot_companion"` 绝不占租约，`take_control`/`act` 仅短时申请 `<=15s` 非抢占伴随租约并在单次调用后立即释放，且需在游戏「掌机 → 系统设置 → 麦麦接入」显式开启行动授权）。

## 实时串门

出行、开门与授权仅由玩家手动操作。玩家可派遣任意可控居民（`traveling_cid`）独自做客或出海，做客时只有该出行居民在客岛场景中接受行动指令，留守本岛的其他居民继续面向主岛执行日常与网关交互，不会串漏客岛状态。`observe.isle.home_visit` 提供 `mode`、`zone`、`tier`、`speech_gen` 与听觉范围内的近期发言；`observe.isle.bulletin_notes` 仅含本地屏蔽过滤后的公告便签，不含收件箱。发言继续遵守玩家抢占；桌游沿用 `tabletop`，不新增出行指令。

## 连接与鉴权

1. 进入家园存档，在游戏「设置 → 麦麦接入 → 伙伴接入」选择目标居民（`clover`、`starter_uchi` 或已创建的常驻居民 `res_*`）点「签发令牌」（或在搭档引导漫步收尾直接点「复制搭档接入说明 / 复制主角接入说明」）。令牌 SHA-256 哈希立即随当前存档原子落盘（重启游戏无需重签）；桌面端剪贴板会直接复制一段包含本机端口、令牌落盘步骤、MCP 配置与零依赖 Python 3 直连脚本的自包含接入说明（可直接整段粘贴发给你的 Coding Agent 让其自动完成连接），无剪贴板或 headless 时写入 `user://issued_token_<角色>.txt`（Web 端禁用）。
2. 将令牌写入本机权限受限文件（按角色 ID 命名，如 `clover.token`、`starter_uchi.token`、`res_000001.token`）：

```sh
# macOS
mkdir -p ~/.config/maivalley && (umask 077 && pbpaste > ~/.config/maivalley/clover.token)

# Linux (Wayland / X11)
mkdir -p ~/.config/maivalley && (umask 077 && (wl-paste -n 2>/dev/null || xclip -o -selection clipboard) > ~/.config/maivalley/clover.token)

# Windows PowerShell
New-Item -ItemType Directory -Force "$HOME\.config\maivalley" | Out-Null
Get-Clipboard | Set-Content -NoNewline "$HOME\.config\maivalley\clover.token"
```

3. 按 `mcp.example.json` 配置 MCP 客户端（示例故意不硬编码 `MAIVALLEY_PORT`，以便自动发现回退端口）：
   - **环境变量与令牌优先级**：
     - `MAIVALLEY_RESIDENT`：默认 `clover`，可选 `clover` / `starter_uchi` / `both` 或任意已创建的常驻居民 ID（匹配 `^[a-z0-9_-]{1,64}$`，如 `res_000001`；`both` 仅保留对初始两人 `clover`/`starter_uchi` 的含义，不自动授权新建居民）。
     - `MAIVALLEY_PORT`：仅在需要强制指定端口时设置（填纯数字会跳过自动发现）；未设置时调 `discover_local_port(19780)`，读取 `MAI_VALLEY_RESIDENT_PORT` 或 Godot `app_userdata/*/resident_gateway_port.json` 中最新的 `updated_unix`。
     - 令牌按顺序查找：`MAIVALLEY_TOKEN_FILE_<UPPER>` → `MAIVALLEY_TOKEN_<UPPER>` →（仅单角色模式）`MAIVALLEY_TOKEN_FILE` / `MAIVALLEY_TOKEN` →（`both` 模式及单角色回退）`~/.config/maivalley/<cid>.token`。
   - **双角色 `both` 模式配置示例**：

```json
{
  "mcpServers": {
    "maivalley": {
      "command": "python3",
      "args": ["/absolute/path/MaiValley-Agent/mai_valley_mcp.py"],
      "env": { "MAIVALLEY_RESIDENT": "both" }
    }
  }
}
```

   - **端口占用回退**：桌面端默认监听 `127.0.0.1:19780`，占用时顺序尝试 `+0..15` 并最终回退临时端口 `0`，同时写入 `user://resident_gateway_port.json`（停止时校验 PID 归属再清理；SDK 端口发现自动过滤已退出 PID）。可通过 `--resident-port=<port>` 或 `MAI_VALLEY_RESIDENT_PORT` 覆盖；网关限制并逐出空闲未认证连接。
   - **Web / 远程 WebSocket 中继**：先运行 `python3 mai_valley_ws_relay.py --ws-port 19781 --tcp-port 19780`（默认均绑定 `127.0.0.1`；支持 `--ws-token` 鉴权与 `Origin` CSWSH 校验，空 `Origin` 亦会被拦截）。游戏侧按 `--resident-ws=<ws://...>` → `MAI_VALLEY_RESIDENT_WS` → `user://audio_settings.json` 的 `resident_ws_url` 连接（仅 Isle 内核读取 `audio_settings.json`；切槽位时 `main_valley_v3.gd` 会自动透传 `--resident-ws=`）。走中继时桌面端可加 `--no-resident-gateway` 避免占本地 TCP 端口。断线后 `2.5s` 自动重连；中继仅接受 1 条活跃游戏 WS，且 WS 断开会关闭全部本地 TCP 客户端；强制 `8 MiB` 分片帧与 SDK 单行上限、慢 TCP 隔离（`2 MiB` 缓冲 / `1.5s` 排空超时）、建流互斥锁及 MCP `waits_lock` 线程安全。
4. 先调用 `resident_context` 读取角色档案。想让居民自主生活时，循环调用 `wait_interaction(seconds=30)`。需要回应时调用 `take_control` 和 `act`。做完后调用 `release`，或直接进入下一轮等待。原有 `observe` 和 `act` 调用仍可使用。普通 MCP 模式下，这两个工具会自动申请控制权，默认租期 60 秒，每 4 秒续租。只想查看角色时请用 `resident_context`。

### 在不同 Agent 间接续角色

- 游戏和客户端都运行时，客户端可以持续等待。普通超时不重复发送人设和私聊。首次读取后、发起等待前发生的互动也能从事件游标接续。等待不会标记消息已读。
- 以游戏当前状态为准。角色档案由玩家和获准接手该角色的 Agent 共同维护。最近 8 条本人参与的事实和最近 4 条私聊用于衔接当前场景。查旧事用 `recall`，每次最多返回 5 条。需要背包和地图时再调用 `observe`。
- Hermes、Claude Code、MaiBot 等客户端可继续使用各自的记忆系统。客户端若缓存角色信息，请按 `memory_scope` 分开保存，值变化时重新读取，值为空时只在当前会话使用。档案、私聊和手帐均为游戏数据。凭证、桌面信息及客户端私有记忆应留在游戏档案之外。
- 玩家明确要求记住的事、约定和稳定偏好，写入角色档案的 `## 长期记忆` 小节。以下示例假设刚读到的 `document.revision` 为 3。

```json
{"verb":"edit_document","args":{"revision":3,"memory":{"op":"add","text":"周末约好一起去湖边钓鱼。"}}}
```

- 结构化记忆最多 8 条，每条 96 字。用 `replace` 和 `old_text` 精确替换旧句，用 `remove` 和 `old_text` 删除。遇到 `memory_full` 时先选定要合并或替换的记录。遇到 `document_changed` 时先重新读取，保留玩家刚改的内容。
- Python SDK 提供 `authenticate_readonly()`、`resident_context()`、`take_control()`、`wait_interaction()`、`recall(query)` 和 `edit_memory(op, revision, ...)`。直连网关可在 `self.observe` 传入 `{"context_only": true}` 精简返回内容。

### 网关负载与超时

- 游戏端轮转处理 TCP 与中继请求，每次轮询共用 64 行和 2 毫秒预算，在请求间检查耗时。单次最多接入 4 条 TCP 连接。单个入站请求上限为 1 MiB。
- 中继为每条 TCP 连接独立排队，最多积压 128 行。空队列可接受单条 8 MiB 响应，已有积压时连同传输缓冲合计上限 2 MiB。超限或写入等待超过 1.5 秒时记录日志并断开该连接。
- SDK 与桥接客户端按调用截止时间分段读取，收到部分数据不会延长等待。响应单行超过 8 MiB 时关闭连接并报错。

## MCP 工具清单

| 工具 | 适用角色 | 说明 |
| --- | --- | --- |
| `resident_context` | 全部 | 只读获取居民最新上下文（`authenticate(acquire_lease=False)`，不占租约不打断自主生活），返回顶层 `cursor`、`stream_id` 及 `resident_context`（含身份、`memory_scope`、`document`、`recent`、`memory`、`private_chat`、`scene`、`activity` 等），并锚定该居民游标供后续 `wait_interaction` 无漏承接。 |
| `wait_interaction` | 全部 | 先交还当前持有的居民租约让其回归自主，再用独立只读连接按 `events.read` 分页温和等待真实互动或超时（`seconds`: `0..300` 默认 `30`，可选 `cursor`、`stream_id`、`kinds`）。优先响应 `direct_chat`、`player_interaction`、`light_touch`、邀请、桌游及玩家来源的 `companion_moment`；不确认未读、不忙轮询、不抢租约，支持 `notifications/cancelled` 取消且不阻塞其他工具（`both` 模式下两位居民可并发等待）。有互动时返回匹配事件与最新 `resident_context`，普通超时省略该字段。 |
| `take_control` | 全部 | 显式以非抢占方式申请控制租约（`takeover=false`，他人持租返回 `lease_held`，玩家正在操控时主动让步返回 `preempted_by_player`）并刷新最新上下文与 `control_gen`。伴随模式下校验行动权限后立即释放，不留常驻租约。 |
| `recall` | 全部 | 只读按关键词检索本人 `journal.personal` 手帐历史（最多扫描最近 `160` 条，返回最近最多 `5` 条匹配摘要；参数 `query`、`limit` `1..5`、`kind?`），不占租约。 |
| `observe` | 全部 | 兼容旧入口：连接角色（普通模式持租、伴随模式只读）并观察当前生活（MCP 将网关 `obs["isle"]` 常用字段拍平到顶层；含 `life_marks`、`tabletop` 桌游摘要、`home_visit`、`bulletin_notes`、`custom_recipes`、`yards` 与心跳期间保留的 `notifications` 队列（最多 24 条 `tabletop_*`/`table_*`/`harbor_*` 事件）；`recap` 首连最多 8 条，`journal` 最多 32 条，`recent` 最多 5 条）。 |
| `look` | 全部 | 按需渲染 `576×360` PNG 与左上原点 `markers`（含人物、家具、鱼影或户外 `targets` 像素坐标；仅看游戏世界，不扰动玩家镜头）。冷却 `700ms`，按票据分帧准备场景，票据 `4s` 过期；无图形设备返回 `render_unavailable`，目标角色不在当前场景返回 `resident_not_in_scene`。 |
| `shop` | 全部 | 聚合 `observe["isle"]` 返回真实库存、价格、在途商品与搭档可用展位（注：Python SDK 无 `shop()` 方法，直接读 `observe()["isle"]`）。 |
| `act` | 全部 | 提交动词 `{"verb", "args", "request_id?"}`；`both` 模式支持可选 `resident` 参数。普通模式下 `act` 若未持租会自动非抢占建连，事后可用 `release` 或 `wait_interaction` 归还控制权。 |
| `release` | 全部 | 释放租约，交回本地自主生活。 |
| `try_on` | `clover` | 在服装间传 `item_id` 与 `stock_id` 返回正/侧/背三视图，不扣款不改穿搭。`both` 模式下 `resident` 限制为 `["clover"]`（传 `"starter_uchi"` 返回 `wrong_role` 且不建连/不占租约）。 |
| `wait_action` | 全部 | 等到动作结束：`clover` 传 `action_id`（可选 `phase`、`seconds`: `0..60` 默认 `15`）跟踪 `hero_life` 阶段；`starter_uchi` 及新建居民 `res_*` 传可选 `execution_id` 与 `seconds` 跟踪统一移动执行结果（`done`/`cancelled`/`aborted`/`replaced`）。超时保留活动/行走。 |

> **观察字段位置提醒**：网关原始 SDK `client.observe()` 将海岛数据放在 `obs["isle"]` 下（例如 `obs["isle"]["scene"]["conversation"]`、`obs["isle"]["cabin_pending"]`、`obs["isle"]["journal"]`）；MCP 的 `observe` 工具会自动将其拍平到顶层便于调用。

## 动词速查（对齐 `mai_valley_mcp.py` v1.4.0）

### 1. 共享动词（`SHARED_VERBS`，37 个，全部常驻居民可用）

#### 档案、交流、创作与桌游（10 个）

| 动词 | 参数 | 说明 |
| --- | --- | --- |
| `edit_document` | `{text, revision}` 或 `{revision, memory: {op, text?, old_text?}}` | 更新本人 Markdown 档案（≤8192 字），或结构化增改删可见档案 `## 长期记忆` 小节（`op`: `"add"` / `"replace"` / `"remove"`，最多 8 条、每条 ≤96 字；仅存角色级便携记忆，不涉及 Agent 私有记忆）。`revision` 取自 `document.revision`；成功回执返回新 `document_revision`（不同于外层世界 `revision`）。 |
| `talk` | `{text, target?}` | 户外 `can_talk` 为真且距离 `<= 2.5` 格时当面发言（禁换行，≤100 字；附近多人时传 `target`）。`conversation` 保留最近 6 次（`turn_id` 区分重复句）。离线角色仅回符号（`reply_emote`），离线搭档仅在业务/服务问题下附 `reply` 台词。 |
| `gift` | `{item_id, target?, note?}` | 将自己口袋中未锁定物品赠送给指定常驻居民（多位居民时建议显式传 `target`）。 |
| `create_ugc_item` | `{name, place, fp, tags, blueprint, dry_run?}` | 声明式程序化创造 3D 家具（经 S0–S7 校验；与玩家 3D 体素木雕工坊共享 `IsleUgcRegistry`，每岛上限 256 件，Agent 每人每日 3 件；`dry_run` 不占配额；`preview` 不写入幂等回执）。支持 `sign`（画板面）与 `arch`（可穿行门洞）标签。 |
| `react` | `{reaction}` | 触发气泡表情动作。 |
| `post_letter` | `{body, title?}` | 投递信件（Isle 覆盖实现忽略 `item_id`，`body` ≤240 字，`title` ≤32 字）。 |
| `social_cue` | `{op: "show"|"invite"|"respond"|"frame_photo", ref_uid?, accept?, note?, wall_mount?}` | 展示物品、发起/回应邀约或装裱照片（`frame_photo` 仅限主角，`respond` 仅限搭档）。 |
| `sketch_studio` | `{op: "inspect"|"comment"|"revise"|"craft", sketch_id, expected_rev?, note?, delta?}` | 协同审阅/批注/修订与制作木工草图（`craft` 仅限主角）。 |
| `curate_space` | `{op: "curate_exhibit"|"admire_exhibit"|"propose_room_layout"|"propose_yard_layout"|"advise_renovation"|"set_cabin_theme", payload}` | 策展互动、住宅/庭院布局草案与小屋主题设置（按 `op` 区分主角/搭档权限）。 |
| `tabletop` | `{op, ...}`（16 项 `op`） | UGC 棋牌桌游全链路（家园与海港通用，绝不自动出海）：**创作与试玩** `list_boxes` / `inspect_box` / `create_box` / `update_box` / `copy_box` / `remix_box` / `simulate_playtest`；**组局与围观** `list_tables` / `open_table` / `invite` / `respond_invite` / `join_table`（`role: "seat"|"spectator"`）/ `start_match` / `leave_table`；**同源游玩** `observe_table` / `act`（强校验 `table_id`、`req_id`、`expected_rev` 与 `control_gen` 玩家接管防抢占）。 |

#### 日常采集、交易、制作、穿搭与作息（15 个）

- `pickup`: `{cx, cz}` 或 `{pid}` — 拾取脚边地面物品进自己口袋。
- `chop_tree` / `hit_rock`: `{pid}` 或 `{cx, cz}` — 取木（需非砍树斧头，每树每日 3 次）或敲矿石（仅铲子，10s 内最多 8 下，不自动碎石）。
- `buy_display`: `{item_id, stock_id, to_closet?: bool, dye?: int, wear_now?: bool}` — 使用本人钱包在搭档小屋对应展厅购买；穿戴品设 `to_closet: true` 直入本人 `IsleCloset`。
- `sell_pocket`: `{slot, item}` — **仅限搭档小屋前厅 `main`**，整格卖出本人非锁定物品。
- `craft_diy`: 需靠近工作台/炉灶（自动按「本人随身口袋 → 住所冰箱 → 住所仓库」直取未锁定食材）。支持两种模式：① 按配方/私房谱 `{recipe_id, qty?: 1..5}`（私房谱 `custom_cook_*` 见 `observe.custom_recipes`）；② 灶台程序化自由创菜 `{method: "stew"|"sear"|"bake"|"chill"|"brew", ingredients: {item_id: qty}|[{id, qty}|"item_id", ...] (1..4 种), glaze?: "cream"|"terra"|"celadon"|"iron", seed?: 0..3, dish_name?: string, dish_note?: string, save_recipe?: bool, qty?: 1..5}`（Python SDK 亦提供 `cook_freeform(...)`）。
- `wear`: `{slot, item}`（穿上背包衣物并收入衣橱）或 `{part, garment_id, dye}`（切换本人 `wardrobe.owned` 已有配色）；`wear_design`: `{design_id, garment_id?: "canvas_tee", slot?: ""}`；`clear_design`: `{slot?: "outfit"}`。
- `eat_meal`: `{slot, item}` — 跳过 `locked`、`spoiled_food`、过期 `fresh_u` 或已满饱腹（`>=100`）的物品。
- `set_rest`: `{mode: "rest"|"sleep"|"awake"}` — 发起或结束休息。
- `cast_line`: `{cx, cz}` — 真实抛竿垂钓（返回 `catch`、`no_bite` 或 `escaped`）。
- `enter_water` / `exit_water`: `{cx?, cz?}` 与 `dive`: `{}` — 穿潜水服下海游泳与潜捕（湖区不可潜海）。

#### 多住宅、室内生活、布置与合资改建（12 个）

- `home_invite`: `{target, home_id?}` — 邀请另一常驻居民合住。
- `home_respond`: `{invite_id, accept}` — 由被邀请居民亲自回应合住邀请。
- `move_home`: `{home_id}` — 迁居至目标住宅（自动校验与转移随人私人物品）。
- `enter_home`: `{home_id?, room_id?}` / `leave_home`: `{}` / `go_room`: `{room_id}` — 进出住宅与室内切房（多屋后台并发室内生活按 `(home_id, room_id, uid, slot)` 四元组隔离）。
- `sit`: `{uid?, slot?}` / `read_book`: `{bookshelf_uid?, seat_uid?}` — 落座与书架取书阅读。
- `set_light`: `{room, uid?, on}` — 仅开关住所室内**家具灯具**（**全屋顶灯 `ceiling_light_on` 不开放给网关，仅限玩家 UI 或 `L` 键控制**）。
- `store_item`: `{mode: "deposit"|"withdraw"|"fridge_deposit"|"fridge_withdraw", slot, qty?: 1, home_id?}` — 在本人住所存取公共仓储或冰箱。
- `decorate`: 室内布置（`place` / `move` / `stow`，8 向角度 `0..315` 步长 45，桌子联动桌上摆件）与本人庭院布置（见下方「庭院与草案」）。
- `renovation`: `{op: "observe_renovation"|"preview_renovation"|"propose_renovation"|"deposit_funds"|"deposit_materials"|"commission_procurement"|"revise_project"|"cancel_project"|"start_construction", home_id?, ...}` — 支持任意常驻居民查看、提案或用本人钱包自愿合资住宅改建（取消/改价按 `refundable_bells_by_cid` 精确退回各出资人）。

### 2. 主角专属动词（`HERO`，12 个，仅 `clover`）

- `place_partner_cabin`: `{prefer_plaza?: true, cx?, cz?}` — 首日 `cabin_pending` 为真时安放搭档小屋。
- `walk`: `{destination: "shore"|"fishing_spot"|"manager"|"home"|"shop"|"partner_cabin"|"partner_cabin_plaza"|"diy_workbench"|"plaza"|"dock"|"harbor_cafe"|"harbor_clock_tower"|"harbor_photo_stage"|"harbor_port_arch"|"harbor_hill_pavilion"|"harbor_grand_lighthouse"|"outdoors"}`、资源 `{pid}` 或坐标 `{cx, cz}`（返回 `action_id`，用 `wait_action` 等待）。
- `start_activity`: `{kind: "read"|"sit"|"rest"|"sleep"|"view"|"stroll"|"shop"|"decorate"|"cafe", room?, uid?, order?, brew_id?, cool_choice?, action_id?}`（`shop` 缺省 `"left"`；海港传 `kind: "cafe"` 推门进「潮音咖啡馆」并可选点单落座，`kind: "stroll"` 离店）。
- `finish_activity` / `cancel_activity`: `{action_id}`（读书收尾调 `finish_activity` 还书；活动结果本次运行保留最近 12 条）。
- `tend`: `{pid, task?}`（摘果/农务/拾取/取木/采矿）或 `{target_kind: "crop"|"flower"|"habitat"|"gyroid", op: "water"|"feed"|"clean"|"tune", target_uid, pattern_idx?: 0..3, pitch_semi?: -5|-3|0|2|4|7, muted?: bool, room?}`。
- `share_meal`: `{op: "serve"|"eat"|"invite", room, slot_or_uid, x2?, z2?, rot?, picnic_pid?, dish_index?}` — 端菜上桌、共餐或邀约用餐。
- `manage_pocket`: `{op: "sort"|"lock"|"unlock"|"split"|"move"|"swap", slot?, to_slot?, qty?: 1}`（`unlock` 仅玩家手动）。
- `claim_mail`: `{mail_id?}` — 省略时领取首封未领附件邮件。
- `preview_renovation` / `propose_renovation` / `contribute_renovation`: 主角兼容改建入口（新代码亦可统一使用共享动词 `renovation`）。

### 3. 搭档专属动词（`MANAGER`，11 个，仅 `starter_uchi`）

- `order_display`: `{item_id, quantity}` — 预订次日晨船补货（共用船位 `24`，仓库上限 `200`）。
- `arrange_display`: `{department, slot, expected_uid, stock_id}` — 调整展位（`slot` 从 0 开始；店内有人时返回 `shop_occupied` 拒绝调整）。
- `walk`: `{cx, cz}` — 户外可达格步行（用 `wait_action` 跟踪 `execution_id`）。
- `water_flower` / `water_crop`: `{cx?, cz?}` — 浇花或浇菜。
- `shake_tree`: `{cx?, cz?}` — 摇树（每棵每日上限 3 次）。
- `place_item`: `{item_id, cx, cz, rot?}` — 旧接口，仅从本人背包向本人庭院摆放。
- `manage_pocket`: `{op: "sort"|"lock"|"split"|"move"|"swap", slot?, to_slot?, qty?: 1}` — 管理搭档本人背包。
- `gift_player`: `{item_id, note?}` — 赠送物品给主角。
- `celebrate_event`: `{style?}` — 参与当前节庆欢呼互动。
- `say`: `{text}` — 简短头顶气泡发言（60 字截断，不同于 `talk`）。

### 4. 新建常驻居民动词（`RESIDENT_VERBS`，8 个，叠加在 37 个 `SHARED_VERBS` 之上）

- 适用于家园中新创建的常驻可控居民（如 `res_000001`）：`walk`（`{cx, cz}` / `{destination}` / `{pid}`）、`water_flower`、`water_crop`、`shake_tree`、`manage_pocket`、`gift_player`、`celebrate_event`、`say`（不具备主角开局专属或搭档小屋经营动词）。

### 5. 网关存在但 MCP 未暴露的动词

- `donate_project`（旧公共建设兼容）、`fish`（旧搭档直接发鱼接口，已被共享 `cast_line` 取代）、`emote`、`offer_item`（转发到 `gift_player`）以及基类兼容动词（`move_to`、`idle`、`stop`、`wait`、`stand` 等）。

## 公共海港（海港）联机、跨年合影与发言节流

- **严格仅限玩家手动出发**：前往公共海港必须由玩家在码头「水上航站」手动点击出发（`depart_to_harbor(true)`），外部 Agent、MaiBot 伴随与本地自主模拟均不得自行联网出海。当前出行居民独行在海港期间，其余留守居民继续主岛日常与经营。
- **地标、弹性上限与 16 块禁摆区**：海港共设 5 座建筑地标（可进屋 28 座「潮音咖啡馆」`harbor_cafe`、南栈桥「港务拱门门楼」`harbor_port_arch`、东北「山坡木凉亭」`harbor_hill_pavilion`、东岸「海港大灯塔」`harbor_grand_lighthouse` 与咖啡馆东侧实时 `UTC+8`「港务钟楼」`harbor_clock_tower`）以及分翼 3 级 48 席「合影台」（`harbor_photo_stage`，纳入双端 16 块禁摆区保护）。单房上限由服务端 `HARBOR_HARD_CAP`（默认 `24`，合法 `2..99`）与 `HARBOR_AUTO_SOFT_CAP="auto"` 弹性配置，客户端动态跟随房间上限。
- **跨年合影与照片认人**：12-31 跨年窗零点 `00:00:00 UTC+8` 自动敲钟放礼花并静默抓拍合影（台上亦支持 `8.0s` 冷却「3-2-1 合影」户外同步快门，隔离咖啡馆室内）。相册照片 sidecar（`mai_valley_photo_v2`）自动识别画面内未被拉黑的远端旅人名字与防伪公钥短指纹，同步进入返航后的客观「事实手帐」与 `IsleMaiBotContext` 供 Agent 回看认人。
- **开发选项「全服饰选搭（开发）」**：默认关闭，可通过启动参数 `--free-wardrobe` 或游戏「系统设置 → 全服饰选搭（开发）」开启，便于联调或跨年试装全目录 3D 服饰与 23 款新发型；关闭后不损坏既有衣橱存档。
- **耳畔上下文（`observe.isle.harbor`）**：角色在海港时，`observe` 在 `isle.harbor` 下暴露当前区域 `zone`（`"outdoors"` 或 `"cafe"`）、当前房间状态 `status`（分线/人数/实时上限/在线态）、咖啡馆在屋人数 `cafe_occupant_count`（进屋后另附 `cafe_seats` 28 座列表与 `cafe_brews` 4 款饮品列表）、当前发言代次 `speech_gen`、严格位于同 `zone` 听觉圈内（户外 `14.0` 格、咖啡馆室内 `7.2m`）的最近发言 `earshot_recent` 与已遇见/搭话的旅人摘要 `acquaintances`（已拉黑对象、跨区与圈外无字 `murmur` 均不进入上下文；角色本地 Markdown 档案绝不外传）。
- **MaiBot 风格唤醒节流（`IsleHarborWakeThrottler`）**：
  - 通用外部 Agent 持有租约时，身边普通闲聊经自适应 `2.5–6.0s` 防抖合批（整批硬上限 `10.0s`），到期后执行查看频率抽签（基础概率 `0.38 × 0.45^talk_debt`，未抽中静默留存缓存、零唤醒零 Token，命中则推送单条合并 `harbor_earshot_batch` 事件），发言后进入 `8.0s` 冷却且 `talk_debt` 每 `45s` 自然衰减 1 档。
  - 他人指向本人的 `target_fp` 或含 `@角色名` 的定向搭话缩短至 `1.2s` 并绕过抽签优先唤醒（15s 内连续 3 次回复触发 `6.0s` 防刷冷却）。
  - 原生 `maibot_companion` 会话走直通事件（`harbor_earshot_chat`），不做二次重复防抖。
  - **桌游优先唤醒与 MCP 通知保留**：`table_turn_mine`（轮到己方操作）与 `table_invite`（收到桌游邀请）走 **`1.2s` 优先唤醒通道**，绕过普通耳距聊天抽签与聊天冷却，同时仍遵守拉黑名单、`speech_gen` 玩家抢占与玩家接管 `control_gen` 保护。MCP 服务端心跳 `heartbeat_once()` 会将 `tabletop_*` / `table_*` / `harbor_*` 通知保留至有界队列（最多最新 24 条），并在下一次 `observe` 的 `notifications` 字段一并返回。
- **玩家打字/发言 `speech_gen` 代际抢占**：玩家在联机输入栏打字或亲口发言时，网关立即递增 `speech_gen`、清空待唤醒批次并推送 `harbor_player_spoke` 事件。Agent 调用 `action.submit("say", {text, target_fp?, speech_gen})` 或海港通道 `chat.send` 时，若处于玩家打字保护期或所传 `speech_gen` 落后于当前代次，将直接返回 `preempted_by_player` 丢弃过时回复（负值 `speech_gen` 返回 `invalid_params`）。桌游席位同样绑定 `control_gen`：玩家在 UI 接管后立即递增代次，过时 `control_gen` 的 Agent `tabletop(op="act")` 动作将在本地网关与海港服务端双端被 `preempted_by_player` 拒绝。

## 状态与重试规范

- 遇到 `activity_changed`、`item_changed`、`sold` 或 `stale_control_gen` 时先重新调用 `observe`。
- 写入断线并返回 `outcome_unknown` 时先确认游戏实际状态；如需重试，复用同一个 `request_id` 与完全相同的参数，避免重复消费。

### 个人庭院与草案

自制家具可用 `create_ugc_item` 标签 `sign`（画板面）或 `arch`（可穿行门洞）。拱门须为落地件，半格占地为 `[4, 2]` 或 `[6, 2]`，进深不超过 1.5 m；中央左右各 0.55 m、高 2.15 m 内必须留空。标签不能绕过几何校验。

`observe().isle.yards` 返回各有效庭院（`hero`、`partner` 等）的 `bounds: [x,z,w,h]`、`cells_count`、`items` 和可选 `draft`。外框内仍可能有水面、建筑或他人领地；广场小屋没有庭院，多栋相邻住宅庭院按离最近家门曼哈顿距离切分。居民只能在本人住所对应的有效庭院布置未锁定软装，公共路网、桥坡、地形及迁屋由玩家决定。

- `decorate`：`place` 传 `room, kind, source, slot, item, cx, cz, rot`；`move` 传 `room, kind, uid, cx, cz, rot`；`stow` 传 `room, kind, uid`；`plant` 传 `room, kind, slot, item, cx, cz`。角度 0..315，步长 45。桌面另传 `host_pid, surface_slot`（从 0 开始，坐标为宿主原点）。
- `source=pocket` 取本人背包；`storage` 取本人住宅公共仓库或搭档未陈列库存 `isle.yard_storage`。`slot` 从 0 起，`item` 用观察原值或物品 ID。锁定、越界、挡门和玩家营造分别返回 `item_locked`、`outside_personal_yard`、`blocks_doorway`、`player_decorating_busy`。
- `curate_space("propose_yard_layout", {"ops": [op], "note": "南门留出通道"}, request_id=...)`：`op` 为上述本人庭院 `place`/`move` 参数，合计 1..24 件。草案不扣货；玩家在户外工作台预览、采纳、退出预览（保留草案）或放弃草案（30 秒内可撤销放弃），采纳时整批重新核验。
