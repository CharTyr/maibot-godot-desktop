# MaiValley 角色接入包

在运行游戏的电脑上使用 Python 3.9 及以上版本（仅依赖标准库），走本机回环 TCP 与 MCP stdio（`serverInfo.version = "1.4.0"`）。支持单角色隔离模式（`clover` 或 `starter_uchi`）或单进程双角色模式（`MAIVALLEY_RESIDENT=both`）。

打包清单（`python3 valley/tools/build_resident_agent.py` → `valley/dist/MaiValley-Agent.zip`）：`mai_valley_mcp.py`、`mai_valley_resident_sdk.py`、`mai_valley_ws_relay.py`、`README.md`、`mcp.example.json`（均扁平放在 `MaiValley-Agent/` 下，不含任何凭证或存档）。

切换到桌宠模式后，岛上的时间、居民活动和现有 Agent 连接继续运行。`look` 仍按需返回所控制居民看到的岛屿画面，桌面窗口不在取景范围内。

接管主角时，本地临时安排的看花、观察鱼虫等短活动会让出控制权。这些动作不写手帐。正在执行的正式休闲路线会保留，接管后可用 `observe` 查看当前活动，再决定继续或取消。

> **MaiBot 伴随模式说明**：若通过 MaiBot 同步聊天并按权限短时执行岛上行动，推荐使用仓库配套的 [MaiBot 1.x 扩展插件](../maibot_plugin/maivalley_companion/README.md)，或在接入本 MCP 服务时设置 `MAIVALLEY_COMPANION_MODE=1`（`observe`/`shop`/`wait_action` 走 `acquire_lease=false, client_kind="maibot_companion"` 绝不占租约，`act` 短时申请 `<=15s` 伴随租约并在单次调用后立即释放，且需在游戏「掌机 → 系统设置 → 麦麦接入」显式开启行动授权）。

## 实时串门

出行、开门与授权仅由玩家手动操作。做客时只有本机 clover 可以接受行动指令；不能操控房主或其他旅人。observe.isle.home_visit 提供 mode、zone、tier、speech_gen 与听觉范围内的近期发言。observe.isle.bulletin_notes 仅含本地屏蔽过滤后的公告便签，不含收件箱。发言继续遵守玩家抢占；桌游沿用 tabletop，不新增出行指令。

## 连接与鉴权

1. 进入双人居住地存档，在游戏「设置 → 伙伴接入」选主角（`clover`）或搭档（`starter_uchi`），点「签发令牌」。令牌 SHA-256 哈希立即随当前存档原子落盘（重启游戏无需重签）；明文复制到剪贴板，无剪贴板或 headless 时写入 `user://issued_token_<角色>.txt`（Web 端禁用）。
2. 将令牌写入本机权限受限文件（搭档文件名改为 `starter_uchi.token`）：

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
     - `MAIVALLEY_RESIDENT`：默认 `clover`，可选 `clover` / `starter_uchi` / `both`。
     - `MAIVALLEY_PORT`：仅在需要强制指定端口时设置（填纯数字会跳过自动发现）；未设置时调 `discover_local_port(19780)`，读取 `MAI_VALLEY_RESIDENT_PORT` 或 Godot `app_userdata/*/resident_gateway_port.json` 中最新的 `updated_unix`。
     - 令牌按顺序查找：`MAIVALLEY_TOKEN_FILE_<UPPER>` → `MAIVALLEY_TOKEN_<UPPER>` →（仅单角色模式）`MAIVALLEY_TOKEN_FILE` / `MAIVALLEY_TOKEN` →（仅 `both` 模式）`~/.config/maivalley/<cid>.token`。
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
   - **Web / 远程 WebSocket 中继**：先运行 `python3 mai_valley_ws_relay.py --ws-port 19781 --tcp-port 19780`（默认均绑定 `127.0.0.1`；支持 `--ws-token` 鉴权与 `Origin` CSWSH 校验，空 `Origin` 亦会被拦截）。游戏侧按 `--resident-ws=<ws://...>` → `MAI_VALLEY_RESIDENT_WS` → `user://audio_settings.json` 的 `resident_ws_url` 连接（仅 Isle 内核读取 `audio_settings.json`；切槽位时 `main_valley_v3.gd` 会自动透传 `--resident-ws=`）。走中继时桌面端可加 `--no-resident-gateway` 避免占本地 TCP 端口（PR #3 起出站 WS 中继与禁用本地 TCP 监听完全兼容）。断线后 `2.5s` 自动重连；中继仅接受 1 条活跃游戏 WS，且 WS 断开会关闭全部本地 TCP 客户端；强制 `8 MiB` 分片帧与 SDK 单行上限、慢 TCP 隔离（`2 MiB` 缓冲 / `1.5s` 排空超时）、建流互斥锁及 MCP `waits_lock` 线程安全。
4. 启动服务并调用 `observe`。工具发现不占角色；首次调用自动连接，每 `4s` 心跳续租，默认租约 **`60s`**（范围 `400ms..180s`）。退出、`release` 或失效后由本地生活接续（搭档离场宽限 `30s`）。

### 网关负载与超时

- 游戏端轮转处理 TCP 与中继请求，每次轮询共用 64 行和 2 毫秒预算，在请求间检查耗时。单次最多接入 4 条 TCP 连接。单个入站请求上限为 1 MiB。
- 中继为每条 TCP 连接独立排队，最多积压 128 行。空队列可接受单条 8 MiB 响应，已有积压时连同传输缓冲合计上限 2 MiB。超限或写入等待超过 1.5 秒时记录日志并断开该连接。
- SDK 与桥接客户端按调用截止时间分段读取，收到部分数据不会延长等待。响应单行超过 8 MiB 时关闭连接并报错。

## MCP 工具清单

| 工具 | 适用角色 | 说明 |
| --- | --- | --- |
| `observe` | 全部 | 连接角色并观察当前生活（MCP 将网关 `obs["isle"]` 常用字段拍平到顶层；含 `life_marks`、`tabletop` 桌游摘要与心跳期间保留的 `notifications` 队列（最多 24 条 `tabletop_*`/`table_*`/`harbor_*` 事件）；已于 `0d65dda` 移除 `island_stars` / `hha_last_rank`；`recap` 首连最多 8 条，`journal` 最多 32 条，`recent` 最多 5 条）。 |
| `look` | 全部 | 按需渲染 `576×360` PNG 与左上原点 `markers`（含人物、家具、鱼影或户外 `targets` 像素坐标；仅看游戏世界，不扰动玩家镜头）。冷却 `700ms`，按票据分帧准备场景，票据 `4s` 过期；无图形设备返回 `render_unavailable`，搭档不在当前场景返回 `resident_not_in_scene`。 |
| `shop` | 全部 | 聚合 `observe["isle"]` 返回真实库存、价格、在途商品与搭档可用展位（注：Python SDK 无 `shop()` 方法，直接读 `observe()["isle"]`）。 |
| `act` | 全部 | 提交动词 `{"verb", "args", "request_id?"}`；`both` 模式支持可选 `resident` 参数。 |
| `release` | 全部 | 释放租约，交回本地自主生活。 |
| `try_on` | `clover` | 在服装间传 `item_id` 与 `stock_id` 返回正/侧/背三视图，不扣款不改穿搭。`both` 模式下 `resident` 参数限制为 `enum: ["clover"]`（缺省 `clover`；传 `"starter_uchi"` 会直接返回 `wrong_role` 且不建立连接或获取租约，非法的 schema 参数仍返回 `-32602`）。 |
| `wait_action` | `clover` | 等到 `action_id` 结束或到达 `phase`（`seconds`: `0..60`，默认 `15`）。超时保留活动。`both` 模式下 `resident` 参数限制为 `enum: ["clover"]`（缺省 `clover`；传 `"starter_uchi"` 会直接返回 `wrong_role` 且不建立连接或获取租约，非法的 schema 参数仍返回 `-32602`）。 |

> **观察字段位置提醒**：网关原始 SDK `client.observe()` 将海岛数据放在 `obs["isle"]` 下（例如 `obs["isle"]["scene"]["conversation"]`、`obs["isle"]["cabin_pending"]`、`obs["isle"]["journal"]`）；MCP 的 `observe` 工具会自动将其拍平到顶层便于调用。

## 动词速查

### 1. 共享动词（`SHARED_VERBS`，9 个）

| 动词 | 参数 | 说明 |
| --- | --- | --- |
| `edit_document` | `{text, revision}` | 更新本人 Markdown 档案（≤8192 字）。`revision` 取自 `document.revision`；成功回执返回新 `document_revision`（不同于外层世界 `revision`）。 |
| `talk` | `{text}` | 户外 `can_talk` 为真且距离 `<= 2.5` 格时当面发言（禁换行，≤100 字）。`conversation` 保留最近 6 次（`turn_id` 区分重复句）。离线主角仅回符号（`reply_emote`），离线搭档仅在业务/服务问题下附 `reply` 台词。 |
| `create_ugc_item` | `{name, place, fp, tags, blueprint, dry_run?}` | 声明式程序化创造 3D 家具（经 S0–S7 校验；与玩家 3D 体素木雕工坊共享 `IsleUgcRegistry`，每岛上限 256 件，Agent 每人每日 3 件；`dry_run` 不占配额；`preview` 不写入幂等回执）。主角成品入袋或家庭仓库，搭档入个人背包（上限 8）。 |
| `react` | `{reaction}` | 触发气泡表情动作。 |
| `post_letter` | `{body, title?}` | 投递信件（Isle 覆盖实现忽略 `item_id`，`body` ≤240 字，`title` ≤32 字）。 |
| `social_cue` | `{op: "show"|"invite"|"respond"|"frame_photo", ref_uid?, accept?, note?, wall_mount?}` | 展示物品、发起/回应邀约或装裱照片（`frame_photo` 仅限主角）。 |
| `sketch_studio` | `{op: "inspect"|"comment"|"revise"|"craft", sketch_id, expected_rev?, note?, delta?}` | 协同审阅/批注/修订与制作木工草图（`craft` 仅限主角）。 |
| `curate_space` | `{op: "curate_exhibit"|"admire_exhibit"|"propose_room_layout"|"propose_yard_layout"|"advise_renovation"|"set_cabin_theme", payload}` | 策展互动、住宅布局/改建建议与小屋主题设置（按 `op` 区分主角/搭档权限）。 |
| `tabletop` | `{op, ...}`（16 项 `op`） | UGC 棋牌桌游全链路（家园与海港通用，绝不自动出海）：**创作与试玩** `list_boxes` / `inspect_box`（按许可剥离 `play_only` 编辑源）/ `create_box`（含 `<=24 KB` 分包与可选 S0–S7 可携带木盒）/ `update_box`（仅原作者）/ `copy_box` / `remix_box`（继承 `allow_remix`、不可篡改署名链与直系父版 Blob）/ `simulate_playtest`（沙箱零改写原作）；**组局与围观** `list_tables` / `open_table`（自动适配家园或海港咖啡馆口袋，独立选 `game_id` 与 `play_mode: "free"|"rules"`）/ `invite` / `respond_invite` / `join_table`（`role: "seat"|"spectator"`）/ `start_match` / `leave_table`；**同源游玩** `observe_table`（单次返回说明书、阶段/回合、己方私有手牌、实时骰面概率与 `legal_actions`）/ `act`（强校验 `table_id`、`req_id` 幂等、`expected_rev` 与 `control_gen` 玩家接管防抢占）。 |

### 2. 主角动词（`HERO`，24 个，仅 `clover`）

- **搭档小屋与外出**：
  - `place_partner_cabin`: `{prefer_plaza?: true, cx?, cz?}` — 首日 `cabin_pending` 为真时安放小屋。
  - `walk`: `{destination: "shore"|"fishing_spot"|"manager"|"home"|"shop"|"partner_cabin"|"partner_cabin_plaza"|"diy_workbench"|"plaza"|"dock"|"harbor_cafe"|"harbor_clock_tower"|"harbor_photo_stage"|"harbor_port_arch"|"harbor_hill_pavilion"|"harbor_grand_lighthouse"|"outdoors"}`、资源 `{pid}` 或坐标 `{cx, cz}`（返回 `action_id`，用 `wait_action` 等待；`manager` 会唤出白昼值守搭档并给 `45s` 宽限；在海港咖啡馆内传 `"plaza"`/`"outdoors"` 等户外目的地会自动推门离店）。
  - `cast_line`: `{cx, cz}` — 取 `fishing_spot` 到达结果中的 `water` 坐标抛竿；返回 `catch`、`no_bite` 或 `escaped`。
  - `tend`: `{pid, task?}` — 摘果/农务/拾取可只传 `pid`；取木传 `task: "chop_tree"`（需非砍树斧头，每树每日 3 次），采矿传 `task: "hit_rock"`（仅铲子，10s 内最多 8 次，有碎石力气或钱石时跳过）。
- **商店交易（须在对应展厅）**：
  - 搭档小屋房间：`main`（前厅收银台）、`left`（家具区）、`clothes`（服装与配饰区）、`right`（工具与花种/种苗区）、`upstairs`（二楼生活区）。
  - `buy_display`: `{item_id, stock_id, to_closet?: bool, dye?: int, wear_now?: bool}` — 须在 `sales_rooms` 指示的展厅购买；穿戴品设 `to_closet: true` 时经 `buy_wearable_to_closet()` 直入 `IsleCloset`（不占背包，可选指定合法染色与立即穿戴）。
  - `sell_pocket`: `{slot, item}` — **仅限前厅 `main`**，整格卖出非锁定物品。
- **生活、背包、仓储与邮箱**：
  - `eat_meal`: `{slot, item}` — 跳过 `locked`、`spoiled_food`、过期 `fresh_u`、已满饱腹（`>=100`）或不适用的物品。
  - `share_meal`: `{op: "serve"|"eat"|"invite", room, slot_or_uid, x2?, z2?, rot?, picnic_pid?, dish_index?}` — 端菜上桌、共餐或邀约用餐。
  - `set_rest`: `{mode: "rest"|"sleep"|"awake"}` — 发起或结束休息。
  - `manage_pocket`: `{op: "sort"|"lock"|"unlock"|"split"|"move"|"swap", slot?, to_slot?, qty?: 1}`。
  - `store_item`: `{mode: "deposit"|"withdraw"|"fridge_deposit"|"fridge_withdraw", slot, qty?: 1}` — 须在家中 `home:player`。
  - `craft_diy`: 需靠近工作台/炉灶（广场工作台 5 格内、其他户外 4 格内，或室内含对应设施；烹饪自动按「随身口袋 → 家用冰箱 → 家庭仓库」直取未锁定食材）。支持两种模式：① 按配方或私房食谱 `{recipe_id, qty?: 1..5}`（私房食谱 `custom_cook_*` 见 `observe.isle.custom_recipes` / MCP `observe.custom_recipes`）；② 灶台程序化自由创菜 `{method: "stew"|"sear"|"bake"|"chill"|"brew", ingredients: {item_id: qty}|[{id, qty}|"item_id", ...] (1..4 种), glaze?: "cream"|"terra"|"celadon"|"iron", seed?: 0..3, dish_name?: string, dish_note?: string, save_recipe?: bool, qty?: 1..5}`（Python SDK 亦提供 `cook_freeform(...)`），产出带规范视觉 DNA `variant`（`pc1|...`）的 `dish_custom`。
  - `claim_mail`: `{mail_id?}` — 省略时领取首封未领附件邮件。
- **穿搭与图案**：
  - `wear`: `{slot, item}`（穿上背包衣物并收入衣橱）或 `{part, garment_id, dye}`（切换 `wardrobe.owned` 已有配色；空编号卸下配饰或回基础款）。
  - `wear_design`: `{design_id, garment_id?: "canvas_tee", slot?: ""}`（水中不可用）；`clear_design`: `{slot?: "outfit"}`。
- **室内布置与活动编排**：
  - `start_activity`: `{kind: "read"|"sit"|"rest"|"sleep"|"view"|"stroll"|"shop"|"decorate"|"cafe", room?, uid?, order?, brew_id?, cool_choice?, action_id?}`。**默认房间**：内核与 Python SDK `start_activity()` 对 `shop` 均缺省 `"left"`（若需其他展厅请显式传 `room`；居家活动默认当前所在房间）。**海港咖啡馆**：在海港时传 `kind: "cafe"` 可推门进入「潮音咖啡馆」并可选同时点单与落座——`order: "dine_in"|"takeout"`（堂食 `200 G` / 首日直开外带 `300 G` 共 3 口）、`brew_id: "cafe_blend_tide"|"cafe_oat_latte"|"cafe_citrus_brew"|"cafe_cane_mocha"`、`cool_choice: "hot"|"cool"`、`uid: "any"|<座位uid>`（如 `cf_stool1..6`/`cf_comm_chair1..8`/`cf_west_chair1..6`/`cf_west_booth1`/`cf_east_sofa`/`cf_east_arm1..2`/`cf_east_booth1`）；传 `kind: "stroll"` 可走出咖啡馆回到广场。替换活动、逛店跨厅或买完直接回家布置时，均需带上当前 `action_id`。
  - `finish_activity` / `cancel_activity`: `{action_id}`（读书收尾请在 `read` 阶段调 `finish_activity` 让角色还书）。活动结果仅在本次运行内保留最近 12 条。
  - 主角室内 `decorate`：需先进入 `decorate` 阶段并传当前 `room`：
    - `place`: `{room, kind: "place", source: "pocket"|"storage", slot, item, x2, z2, rot}`
    - `move`: `{room, kind: "move", uid, x2, z2, rot}`（桌子会联动桌上摆件）
    - `stow`: `{room, kind: "stow", uid}`
    - `rot` 支持 8 个角度：`0, 45, 90, 135, 180, 225, 270, 315`。
  - `set_light`: `{room, uid, on}` — 仅开关室内**家具灯具**（`true`/`false`）。**全屋顶灯（`ceiling_light_on`）不开放给网关，仅限玩家 UI 或 `L` 键控制。**
- **住宅改建**：
  - `preview_renovation`: `{blueprint?, style_family?, locks?, seed?: 101, count?: 1..6, preferred_origin?}`（只读预览报价，允许活动进行中）。
  - `propose_renovation`: `{blueprint, draft_id?, title?, note?, preferred_origin?}`（提交草案，需玩家审批，允许活动进行中）。
  - `contribute_renovation`: `{bells?|coins?|funds?, item_id?, qty?}`（仅筹备期可用）。

### 3. 搭档动词（`MANAGER`，10 个，仅 `starter_uchi`）

- `order_display`: `{item_id, quantity}` — 预订次日晨船补货（共用船位 `24`，仓库上限 `200`）。
- `arrange_display`: `{department, slot, expected_uid, stock_id}` — 调整展位（`slot` 从 0 开始；空位 `expected_uid` 传 `""`，下架 `stock_id` 传 `""`；店内有人时返回 `shop_occupied` 拒绝调整）。
- `walk`: `{cx, cz}` — 户外可达格步行。
- `fish`: `{}` — 垂钓。
- `water_flower` / `water_crop`: `{cx?, cz?}` — 浇花或浇菜。
- `shake_tree`: `{cx?, cz?}` — 摇树（每棵每日上限 3 次）。
- `place_item`: `{item_id, cx, cz, rot?}` — 旧接口，仅从本人背包向本人庭院摆放。
- `gift_player`: `{item_id, note?}` — 赠送物品给主角。
- `celebrate_event`: `{style?}` — 参与当前节庆欢呼互动。

### 4. 网关存在但 MCP 未暴露的动词

- `donate_project`（每日预算上限 `2000`）、`say`（Isle 覆盖为 60 字截断、气泡显前 18 字停留 3s、不写入 `conversation` 与听觉记录，不同于 `talk`）、`emote`、`offer_item`（转发到 `gift_player`）以及基类兼容动词（`move_to`、`idle`、`stop`、`wait`、`stand` 等）。

## 公共海港（海港）联机、跨年合影与发言节流

- **严格仅限玩家手动出发**：前往公共海港必须由玩家在码头「水上航站」手动点击出发（`depart_to_harbor(true)`），外部 Agent、MaiBot 伴随与本地自主模拟均不得自行联网出海。主角独行在海港期间，搭档（`starter_uchi`）留守家园继续日常与经营。
- **地标、弹性上限与 16 块禁摆区**：海港共设 5 座建筑地标（可进屋 28 座「潮音咖啡馆」`harbor_cafe`、南栈桥「港务拱门门楼」`harbor_port_arch`、东北「山坡木凉亭」`harbor_hill_pavilion`、东岸「海港大灯塔」`harbor_grand_lighthouse` 与咖啡馆东侧实时 `UTC+8`「港务钟楼」`harbor_clock_tower`）以及分翼 3 级 48 席「合影台」（`harbor_photo_stage`，纳入双端 16 块禁摆区保护）。单房上限由服务端 `HARBOR_HARD_CAP`（默认 `24`，合法 `2..99`）与 `HARBOR_AUTO_SOFT_CAP="auto"` 弹性配置，客户端动态跟随房间上限。
- **跨年合影与照片认人**：12-31 跨年窗零点 `00:00:00 UTC+8` 自动敲钟放礼花并静默抓拍合影（台上亦支持 `8.0s` 冷却「3-2-1 合影」户外同步快门，隔离咖啡馆室内）。相册照片 sidecar（`mai_valley_photo_v2`）自动识别画面内未被拉黑的远端旅人名字与防伪公钥短指纹，同步进入返航后的客观「事实手帐」与 `IsleMaiBotContext` 供 Agent 回看认人。
- **开发选项「全服饰选搭（开发）」**：默认关闭，可通过启动参数 `--free-wardrobe` 或游戏「系统设置 → 全服饰选搭（开发）」开启，便于联调或跨年试装全目录 3D 服饰与 23 款新发型；关闭后不损坏既有衣橱存档。
- **耳畔上下文（`observe.isle.harbor`）**：主角在海港时，`observe` 在 `isle.harbor` 下暴露当前区域 `zone`（`"outdoors"` 或 `"cafe"`）、当前房间状态 `status`（分线/人数/实时上限/在线态）、咖啡馆在屋人数 `cafe_occupant_count`（进屋后另附 `cafe_seats` 28 座列表与 `cafe_brews` 4 款饮品列表）、当前发言代次 `speech_gen`、严格位于同 `zone` 听觉圈内（户外 `14.0` 格、咖啡馆室内 `7.2m`）的最近发言 `earshot_recent` 与已遇见/搭话的旅人摘要 `acquaintances`（已拉黑对象、跨区与圈外无字 `murmur` 均不进入上下文；角色本地 Markdown 档案绝不外传）。在咖啡馆内可直接通过 `start_activity(kind="cafe", ...)` 幂等点单落座（消费走 `IsleSession` `request_id` 持久防重放），并通过 `eat_meal` 品尝外带咖啡（3 口）。
- **MaiBot 风格唤醒节流（`IsleHarborWakeThrottler`）**：
  - 通用外部 Agent 持有 `clover` 租约时，身边普通闲聊经自适应 `2.5–6.0s` 防抖合批（整批硬上限 `10.0s`），到期后执行查看频率抽签（基础概率 `0.38 × 0.45^talk_debt`，未抽中静默留存缓存、零唤醒零 Token，命中则推送单条合并 `harbor_earshot_batch` 事件），发言后进入 `8.0s` 冷却且 `talk_debt` 每 `45s` 自然衰减 1 档。
  - 他人指向本人的 `target_fp` 或含 `@主角名` 的定向搭话缩短至 `1.2s` 并绕过抽签优先唤醒（15s 内连续 3 次回复触发 `6.0s` 防刷冷却）。
  - 原生 `maibot_companion` 会话走直通事件（`harbor_earshot_chat`），不做二次重复防抖。
  - **桌游优先唤醒与 MCP 通知保留**：`table_turn_mine`（轮到己方操作）与 `table_invite`（收到桌游邀请）走 **`1.2s` 优先唤醒通道**，绕过普通耳距聊天抽签与聊天冷却，同时仍遵守拉黑名单、`speech_gen` 玩家抢占与玩家接管 `control_gen` 保护。MCP 服务端心跳 `heartbeat_once()` 会将 `tabletop_*` / `table_*` / `harbor_*` 通知保留至有界队列（最多最新 24 条），并在下一次 `observe` 的 `notifications` 字段一并返回。
- **玩家打字/发言 `speech_gen` 代际抢占**：玩家在海港输入栏打字或亲口发言时，网关立即递增 `speech_gen`、清空待唤醒批次并推送 `harbor_player_spoke` 事件。Agent 调用 `action.submit("say", {text, target_fp?, speech_gen})` 或海港通道 `chat.send` 时，若处于玩家打字保护期或所传 `speech_gen` 落后于当前代次，将直接返回 `preempted_by_player` 丢弃过时回复（负值 `speech_gen` 返回 `invalid_params`）。桌游席位同样绑定 `control_gen`：玩家在 UI 接管后立即递增代次，过时 `control_gen` 的 Agent `tabletop(op="act")` 动作将在本地网关与海港服务端双端被 `preempted_by_player` 拒绝。

## 状态与重试规范

- 遇到 `activity_changed`、`item_changed` 或 `sold` 时先重新调用 `observe`。
- 写入断线并返回 `outcome_unknown` 时先确认游戏实际状态；如需重试，复用同一个 `request_id` 与完全相同的参数，避免重复消费。


### 双人庭院与草案

自制家具可用 `create_ugc_item` 标签 `sign`（画板面）或 `arch`（可穿行门洞）。拱门须为落地件，半格占地为 `[4, 2]` 或 `[6, 2]`，进深不超过 1.5 m；中央左右各 0.55 m、高 2.15 m 内必须留空。标签不能绕过几何校验。

`observe().isle.yards.hero/partner` 返回 `bounds: [x,z,w,h]`、`cells_count`、`items` 和可选 `draft`。外框内仍可能有水面、建筑或他人领地；广场小屋没有庭院。主角只能布置 `yard:hero`，搭档只可布置 `yard:partner` 或二楼 `upstairs`（室内用 x2/z2，固定陈设不可取）。公共路网、桥坡、地形及迁屋由玩家决定。

- `decorate`：`place` 传 `room, kind, source, slot, item, cx, cz, rot`；`move` 传 `room, kind, uid, cx, cz, rot`；`stow` 传 `room, kind, uid`；`plant` 传 `room, kind, slot, item, cx, cz`。角度 0..315，步长 45。桌面另传 `host_pid, surface_slot`（从 0 开始，坐标为宿主原点）。
- `source=pocket` 取本人背包；`storage` 取主角家仓或搭档未陈列库存 `isle.yard_storage`。slot 从 0 起，item 用观察原值或物品 ID。锁定、越界、挡门和玩家营造分别返回 `item_locked`、`outside_personal_yard`、`blocks_doorway`、`player_decorating_busy`。
- `curate_space("propose_yard_layout", {"ops": [op], "note": "南门留出通道"}, request_id=...)`：op 为上述本人庭院 place/move 参数，合计 1..24 件。草案不扣货；玩家在户外工作台预览、采纳、退出预览（保留草案）或放弃草案，采纳时整批重新核验。
