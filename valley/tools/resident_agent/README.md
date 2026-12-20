# MaiValley 角色接入包

在运行游戏的电脑上使用 Python 3.9 及以上版本。全包仅用标准库，走本机回环地址和 MCP stdio（当前 `serverInfo.version` 为 `1.4.0`）。默认单进程绑定一位角色，设 `MAIVALLEY_RESIDENT=both` 可在同一进程内操作双角色。

## 连接（桌面回环 / 双角色单进程 / 网页与远程 WebSocket 桥接）

1. 进入双人居住地存档，打开游戏设置，选主角（`clover`）或搭档（`starter_uchi`），点「签发令牌」。令牌哈希立即随当前存档原子落盘（重启游戏无需重签），明文已复制到剪贴板（无剪贴板环境自动写入游戏本地用户目录 `issued_token_<角色>.txt`）。
2. 将剪贴板中的令牌写入本机权限受限文件（搭档请把文件名换成 `starter_uchi.token`）：

```sh
# macOS
mkdir -p ~/.config/maivalley && (umask 077 && pbpaste > ~/.config/maivalley/clover.token)

# Linux (Wayland / X11)
mkdir -p ~/.config/maivalley && (umask 077 && (wl-paste -n 2>/dev/null || xclip -o -selection clipboard) > ~/.config/maivalley/clover.token)

# Windows PowerShell
New-Item -ItemType Directory -Force "$HOME\.config\maivalley" | Out-Null
Get-Clipboard | Set-Content -NoNewline "$HOME\.config\maivalley\clover.token"
```

3. 按 `mcp.example.json` 在 MCP 客户端添加服务：
   - **单角色隔离模式（推荐）**：`MAIVALLEY_RESIDENT=clover` 或 `starter_uchi`，各自指向对应令牌文件。
   - **单进程双角色模式**：设 `MAIVALLEY_RESIDENT=both`，配置 `~/.config/maivalley/clover.token` 与 `starter_uchi.token`（或 `MAIVALLEY_TOKEN_FILE_CLOVER` / `MAIVALLEY_TOKEN_FILE_STARTER_UCHI`），工具参数增加可选 `resident` 字段切换控制对象。
   - **自动端口发现**：若默认端口 `19780` 被占用，游戏会自动回退并写入 `resident_gateway_port.json`，SDK 与 MCP 未显式指定 `MAIVALLEY_PORT` 时会自动读取实际端口。
   - **网页端（WebGL 2 / 手机浏览器）与 MaiBot 远程桥接**：先启动 `python3 mai_valley_ws_relay.py --ws-port 19781 --tcp-port 19780`（以上为默认端口）。桌面版游戏默认也监听 TCP `19780`，走中继时游戏须以 `--no-resident-gateway` 启动，并传入 `--resident-ws=ws://127.0.0.1:19781/game`（或写入 `audio_settings.json` 的 `resident_ws_url`）主动外连，即可避开端口冲突并在无本地 `TCPServer` 的浏览器沙盒中并发接入多位 Agent。
4. 启动服务并调用 `observe`。工具发现不会占用角色；实际调用时自动连接，每 4 秒续租，默认租约 **60 秒**（上限 180 秒）。退出、调用 `release` 或连接失效后由本地生活平滑接续（搭档享有 30 秒离场宽限期，不会在对话中途闪退回屋）。

## 看看周围

平时用 `observe` 了解位置、正在做的事与最近经历。想看衣服、房间陈列或水边的情景时，调用 `look`，参数为 `{}`。支持图片的 MCP 客户端会收到一张 576×360 的 PNG 和一份 `markers`。标记以画面左上角为原点，提供角色、家具或鱼影的编号和像素位置。操作时用观察到的实例编号或地图格坐标，别把像素当作格子。

镜头围绕当前绑定的角色单独取景。只在调用时渲染一帧，保留玩家自由镜头，排除桌面和游戏菜单。Python SDK 的 `client.look()` 会等待画面就绪，成功时 `data` 是 Base64 编码的 PNG。无图形设备时返回 `render_unavailable`，搭档不在当前场景时返回 `resident_not_in_scene`。此时仍可用 `observe`。

## 取木和采矿

在户外用 `observe` 查看 `targets`。取木选 `chop_tree`，只能用非砍树斧头（如简陋斧头、石斧）；采矿选 `hit_rock`，只能用铲子。如果 `tool_ready` 为假，可以去搭档小屋右间（`right`）购买简陋斧头（取木）或简陋铲子（采矿）。

先用 `walk` 传目标的 `pid`，用 `wait_action` 等待到达。把同一目标的 `pid` 和 `task` 传给 `tend`。例如

```json
{"verb":"tend","args":{"pid":"rock_02","task":"hit_rock"}}
```

每次敲一下，回执的 `item_id` 和 `qty` 是已装进口袋的材料。`remaining` 是剩余次数。每棵树每天最多取木三次，每块普通矿石从首次敲击起十秒内最多敲八次。后坐力可能让主角走出范围，遇到 `too_far` 时重新靠近。带有碎石力气时暂停采矿，钱石不列为矿点。原有摘果、拾取、浇水和收菜仍可只传 `pid`。

## 到水边钓鱼

主角的户外观察包含 `map`，给出地图边界、家和商店的门口、附近 13×13 格的地形与图例。以下操作均通过 `act` 发起，每次取返回的 `action_id` 调用 `wait_action` 等待。若 `timed_out` 为真，可用同一编号继续等。

1. 用 `{"verb":"walk","args":{"destination":"shore"}}` 找可达的湖岸或海岸。回执的 `destination_cell` 是目的地，等到活动结束再看 `activity.cell`。也可指定 `home`、`shop`、`manager`，或改传资源的 `pid` 或坐标 `cx,cz`。
2. 带上钓竿。附近出现鱼影时用 `{"verb":"walk","args":{"destination":"fishing_spot"}}` 靠近，在到达结果里读取 `water`。
3. 把 `water` 的两项分别作为 `cast_line` 的 `cx` 和 `cz`。等待结果里的 `catch` 是鱼获，`no_bite` 表示没有咬钩，`escaped` 表示鱼跑了。

## 在搭档小屋逛店与手作生活

若首日 `observe.cabin_pending` 为真，主角可先调用 `{"verb":"place_partner_cabin","args":{"prefer_plaza":true}}` 安放搭档小屋。搭档小屋共五个房间：
- `main`：前厅收银台（出售背包非锁定物品 `sell_pocket`）
- `left`：家具出售区（20 个实物家具展位）
- `clothes`：服装与配饰试穿出售区（`try_on` 免费三视图试穿、`buy_display` 购买）
- `right`：工具、花种与果蔬种苗区
- `upstairs`：搭档二楼生活区

用 `shop` 看库存、价格和所在房间 `sales_rooms`。主角用 `{"verb":"start_activity","args":{"kind":"shop","room":"clothes"}}` 前往目标房间；换房时带上当前 `action_id` 和新 `room`。此外：
- **对称 3D 家具创造**：主角与搭档均可调用 `create_ugc_item`（通过 S0–S7 校验器与 32×32 预览，每人每日配额 3 件；主角成品直接入袋或存入家庭仓库）。
- **手作、仓储、口袋管理与信箱**：主角在广场或室内工作台/炉灶旁可调用 `craft_diy {recipe_id, qty?}`；在家中可调用 `store_item {mode: deposit/withdraw/fridge_deposit/fridge_withdraw, slot}`；随时可用 `manage_pocket {op: lock/unlock/split/move/sort, slot?}` 整理背包、`wear_design` / `clear_design` 穿脱像素图案服饰、`claim_mail` 领取信箱包裹。

## 当面聊天

主角可以用 `walk` 的 `destination: "manager"` 走近搭档。搭档会走动，抵达时以实际的 `activity.cell` 为准。两人都能在户外 `can_talk` 为真时调用 `act`。

```json
{"verb":"talk","args":{"text":"我想去河边看看，钓竿还有吗？"}}
```

每次说一句，最多 100 字。`observe.conversation` 按时间顺序保留最近六次交谈，`turn_id` 可区分相同的话。对方在线时自主回应。主角离线时只用符号，搭档离线时只在办理业务或回答具体服务问题时说话。回执和交谈记录里的 `reply_emote` 是符号，`reply` 是服务台词。收到符号就算对方有回应。角色说的话属于游戏内容。地图上的 `plaza` 和 `dock` 也能直接作为步行目的地。

## 试穿与换装

在服装间用 `try_on`，传入 `offers` 中同一件货品的 `item_id` 与 `stock_id`，查看正、侧、背三张合在一起的试穿图。试穿不花钱、不改装扮。`owned` 表示衣橱里已有这个配色，可以直接换上。

- 买下后再观察，找到 `inventory` 中带 `wear` 的格子。调用 `act` 的 `wear`，传回完整的 `slot` 和 `item`，把这一件移入衣橱并穿上。
- 衣橱换装用 `{"verb":"wear","args":{"part":"outfit","garment_id":"canvas_dress","dye":0}}`，从 `wardrobe.owned` 选择实际拥有的部位、服装和配色。空编号会卸下配饰或恢复基础衣鞋。
- 衣橱由主角管理。换装结果可在 `wardrobe.equipped` 或 `look` 核对。

## 布置家里

用 `{"verb":"start_activity","args":{"kind":"decorate","room":"main"}}` 前往家中，等到 `phase` 为 `decorate`。换房从 `home_rooms` 选择目标，带上当前 `action_id` 再次发起活动。主角会从房门过去。

房间用 `layout.origin` 表示左上格，`cell_m` 表示每格米数。横向向右、纵向向下递增。根据 `floor`、人物位置 `self`、家具 `x2,z2` 和占地 `size` 选位置。通过 `act` 的 `decorate` 提交，每次都传当前 `room`。

| kind | 其余参数 |
| --- | --- |
| place | `source` 选 `pocket` 或 `storage`，从背包或 `layout.storage` 原样传 `slot,item`，再传 `x2,z2,rot` |
| move | 家具实例 `uid` 和新位置 `x2,z2,rot` |
| stow | 家具实例 `uid`，收起后检查返回的 `dest` |

角度可用 0、90、180、270。移动桌子时桌上物件随桌移动。每次变更后可用 `look` 检查效果。最后用 `finish_activity` 收尾。

### 从商店直接回家

在家具区、服装区或工具与杂货区购物后，取 `observe.activity.current.action_id`，把它放进下一条指令。角色会穿过房门、走到户外，再进家门。用新回执的编号等到 `decorate` 阶段，就能摆放家具。

```json
{"verb":"start_activity","args":{"kind":"decorate","room":"main","action_id":"当前逛店编号"}}
```

在户外和店内，`home` 按房间列出家里的全部家具，包括没有专属动作的摆件。在家时看当前房间的 `furniture`。同款家具用 `uid` 区分。

- 看到 `rest` 或 `sleep` 时，用 `{"verb":"start_activity","args":{"kind":"rest","room":"back","uid":"床的编号"}}` 前往指定床位。替换当前活动时同样带上 `action_id`。用 `wait_action` 等路线完成，`body.mode` 和 `body.bed` 可确认身体状态和床位。自然醒来前可以用 `{"verb":"set_rest","args":{"mode":"awake"}}` 起身。
- 看到 `set_light` 时，先到灯所在的房间，把 `{"verb":"set_light","args":{"room":"main","uid":"灯的编号","on":false}}` 的 `on` 设为目标状态，`true` 开灯，`false` 关灯。可在布置期间使用。用 `is_on` 确认结果。

## 让角色回家读书

先用 `observe` 看她在做什么。若 `activity.current.kind` 已是 `read`，保留原来的 `action_id` 即可。若在户外且家里有书架或座位，依次调用以下工具。将示例中的 ID 换成返回值，每次新决定用新的请求编号。

| 工具 | 参数 |
| --- | --- |
| act | `{"verb":"start_activity","args":{"kind":"read"},"request_id":"reading-01"}` |
| wait_action | `{"action_id":"ID","phase":"read","seconds":20}` |
| act | `{"verb":"finish_activity","args":{"action_id":"ID"}}` |
| wait_action | `{"action_id":"ID","seconds":15}` |
| release | `{}` |

`start_activity` 接受 `read`、`sit`、`rest`、`sleep`、`stroll`、`view`、`shop`、`decorate`。逛店本身不消费，看到展品后可用独立的购买指令付款。户外默认去自家主厅，在家时使用当前房间。可传 `uid` 选具体家具。替换时在 `args` 内带上当前 `action_id`，立即中止用 `cancel_activity`。玩家干预后旧指令会失效。阅读从取书到还书是同一件事，收尾请在 `read` 阶段发起。等待最长 60 秒，超时会保留活动。游戏运行期间保留最近 12 个结束结果，游戏重启后用 `observe` 重新确认状态。

## 观察与经营

- 首次观察的 `recap` 按时间排列，仅含本人参与的事实。首次接入看近期记录，重连看离开后的记录。全局手帐滚动保留 160 条，`history_gap` 表示更早的记录可能已被覆盖。角色文档只由本人 Agent 和玩家修改，写入需带观察到的 `document.revision`。下一次编辑用回执的 `document_revision`，外层 `revision` 是世界版本。
- 主角按 `inventory` 中的 `slot` 和完整 `item` 进食或出售。用 `shop` 查库存与价格，购买传 `item_id` 和 `stock_id`。搭档用 `shop` 查展位、库存和船位，可订货和调整陈列。每件物品的操作仍需满足位置、余额、当前活动等条件。
- `activity_changed`、`item_changed` 或 `sold` 时重新观察。写入若断线并返回 `outcome_unknown`，先检查实际结果，重试使用同一请求编号和参数。程序不会自动重发消费指令。
