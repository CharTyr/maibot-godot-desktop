# 04 · MaiBot ACP Agent 接入与 64 项 JSON-RPC 2.0 协议手册

**Mai Valley v3 (`r32.0-p2`)** 内置异步非阻塞 TCP 守护服务（`valley_agent_rpc_daemon.gd`），通过 **NDJSON（换行分隔 JSON-RPC 2.0）** 暴露完整的世界感知、三维寻路、居民行为编排、自定义 OC 热挂载、室内外建造与自然气候控制能力，使外部 **MaiBot** 或任意 AI Coding Agent 能够像本地玩家一样与世界协同交互。

## 1. 传输层规范与 Python SDK 快速接入

- **监听地址与端口**：默认 `127.0.0.1:19770`（支持多客户端并发连接与实时事件广播）。
- **帧格式**：每条请求、响应或异步事件通知均为单行 UTF-8 JSON 字符串，以 `\n` 结尾（NDJSON）。
- **自主微生活无感让权（`external_override_active`）**：当居民处于自主微生活巡航或小憩状态时，一旦收到来自玩家点击或外部 Agent 的显式指令（如 `resident.navigate_to`、`resident.emote`、`resident.equip_prop`、`resident.sit`），`ValleyAutonomousLifeDirector` 立即对该居民激活礼让窗口，取消冲突自治任务且绝不抢夺控制权。
- **零依赖 Python SDK（`tools/mai_valley_acp_sdk.py`）**：仅依赖 Python 标准库 `socket` 与 `json`，开箱即用。

```python
from tools.mai_valley_acp_sdk import MaiValleyClient

with MaiValleyClient(host="127.0.0.1", port=19770) as client:
    info = client.call("rpc.describe")
    print("Engine:", info["engine"], "Methods:", len(info["methods"]))

    # 订阅实时世界与居民事件
    client.call("events.subscribe", {"topics": ["*"]})

    # 指挥居民三维寻路、发表点阵对话气泡并手持道具
    client.call("resident.equip_prop", {"char_id": "clover", "prop_id": "coffee_cup"})
    client.call("resident.emote", {"char_id": "clover", "emote": "happy", "text": "木桥风景真好", "duration_s": 6.0})
    client.call("resident.navigate_to", {"char_id": "clover", "target_pos": [-3.15, 0.4, 3.0], "speed_m_s": 2.4})
```

## 2. 全部 64 项 JSON-RPC 2.0 方法分类速查

### 2.1 协议自省、事件流与性能监控（8 项）

| 方法名 | 核心用途与关键参数 |
| --- | --- |
| `rpc.ping` | 心跳探测，返回引擎版本、当前场景路径、太阳时刻与运行毫秒数 |
| `rpc.describe` | 自省协议元数据，返回全部 64 项方法名、物理层定义、支持表情/道具列表与场景目录 |
| `events.subscribe` | 订阅实时事件通知（`topics`: `["*"]` 或指定前缀，如 `event.resident_*`） |
| `events.unsubscribe` | 取消当前 TCP 连接的事件订阅 |
| `world.get_snapshot` | 导出全量结构化世界快照（全部建筑/家具 `inst_uid`、座位状态、居民状态、寻路统计、自然气候与历史步数） |
| `world.query_spatial` | 按 `op` 查询视线、球形范围内实体或地面高度 |
| `world.emit_custom_event` | 向所有已订阅客户端广播自定义语义事件 |
| `perf.get_metrics` | 查询 `MultiMesh` 合批率、视口 Draw Calls、复合地形刚体数、缩略图缓存与寻路耗时 |

### 2.2 三维多层寻路（3 项）

| 方法名 | 核心用途与关键参数 |
| --- | --- |
| `nav.get_stats` | 查询当前三维导航图有效格数、分层统计与最近一次烘焙耗时 |
| `nav.rebake` | 强制执行全图或指定包围盒脏矩形增量寻路重烘（场景刚切换时自动等待首个 `physics_frame`） |
| `nav.find_path` | 计算 `from: [x,y,z]` 至 `to: [x,y,z]` 的多层 A* 路点序列，明确标记 `ok` 与 `partial` 截断状态 |

### 2.3 居民行为编排与自定义 OC 管理（14 项）

| 方法名 | 核心用途与关键参数 |
| --- | --- |
| `resident.move_to` | 直线步进或瞬移至目标点（`instant: true` 时执行地面高程与胶囊体净空安全校验） |
| `resident.navigate_to` | 自动求解三维 A* 路点并驱动居民沿路行走（支持窄桥礼让、转角减速，受阻 >2.4s 回调 `resident_blocked`） |
| `resident.navigate_and_interact` | 寻路至目标家具并在到达后执行距离二次核验与授权动作（拒绝隔墙 `partial` 路径误触发） |
| `resident.emote` | 在居民头顶弹出 `12px` 点阵图标与中英文本气泡（`emote`, `text`, `duration`, `style`） |
| `resident.equip_prop` | 装备手持 3D 像素道具（`coffee_cup`, `tea_cup`, `croissant`, `book`, `hand_lantern`, `umbrella`, `watering_can`, `paintbrush`, `flower_bouquet`, `wrench_tool` 等） |
| `resident.unequip_prop` | 卸下当前手持道具并复位插槽变换 |
| `resident.sit` | 指定 `socket_uid` 或自动检索附近空闲座椅沿抛物线落座 |
| `resident.stand` | 从当前座椅跃起回落至椅前安全地面并释放占用 |
| `resident.hop` | 原地触发开心打招呼轻跃与灵动眨眼 |
| `resident.list_catalog` | 列出已注册的全部 `builtin` / `user` / `guest` 角色规范摘要及当前场上活跃居民 |
| `resident.validate_pack` | 对沙箱内目录（`user://characters/...`）或 Base64 贴图包执行 10 项 `46px` 合规校验 |
| `resident.register_custom` | 校验并热注册 Tier 0/1/2 自定义角色（`persist: true` 时落盘至 `user://characters/<id>/`） |
| `resident.spawn` | 在合法世界坐标投放已注册角色，或传 `replace_char_id` 原位热替换场上角色（自动同步座位与序列化槽位） |
| `vfx.spawn_transient` | 在指定世界坐标触发音符、爱心、星光或热气等瞬态像素粒子特效 |

### 2.4 自主微生活调度（4 项）

| 方法名 | 核心用途与关键参数 |
| --- | --- |
| `autonomy.get_status` | 纯只读查询自主微生活开关状态、各居民当前任务、冷却计时与让权锁状态 |
| `autonomy.set_enabled` | 开启或暂停全局自主微生活调度器（不在首帧物理未同步时误触发残缺寻路烘焙） |
| `autonomy.list_affordances` | 列出当前场景经 `capabilities.actions` 严格核验的全部可达生活可供性候选点（毫秒级缓存） |
| `autonomy.step_now` | 立即驱动空闲居民执行一轮效用打分决策或指定测试行为 |

### 2.5 家具积木、台面吸附、建筑与室内装修（18 项）

| 方法名 | 核心用途与关键参数 |
| --- | --- |
| `asset.spawn` | 按 `block_id`、三维坐标、八向旋转角（`45°` 步进）、镜像与色板变异投放家具或积木 |
| `asset.transform` | 无损平移、八向旋转或镜像已有实例（自动携带 `surface_binding` 层板附属物同步变换） |
| `asset.remove` | 删除指定 `inst_uid` 实例（若有人落座自动安全起身释放座位；级联清理层板附属物并入历史栈） |
| `asset.mutate_ugc` | 修改参数化 UGC 实例的宽度、层数、陈列样式或色带（占用冲突时安全返回 `seat_in_use` / `surface_in_use`） |
| `asset.list_surface_planes` | 查询指定承载家具导出的全部台面/层板平面 ID、高度与局部可用包围盒 `local_bounds` |
| `asset.place_on_surface` | 将物品精确吸附放置到指定家具的某层台面局部坐标上并建立持久化 `surface_binding` |
| `asset.invoke_action` | 触发家具已声明的语义动作（如开关台灯/壁炉、播放留声机；未知动作严格拒绝且零副作用） |
| `asset.patch_capabilities` | 动态热补丁更新实例的交互标签或状态字段 |
| `asset.add_link` | 在两个功能实例之间建立开关或联动拓扑边 |
| `building.spawn` | 投放参数化多翼户外建筑 |
| `building.update_spec` | 在线更新建筑层数、屋顶形制、立面配色、`L/T` 翼、外梯与门廊配置 |
| `room.paint_floor_zone` | 在室内刷绘或擦除局部地板材质分区（走 `R8` 索引贴图零房壳重建快路径） |
| `room.paint_wall_zone` | 独立更换室内五段墙面（`back_left/center/right`, `left`, `right`）护墙板与壁纸主题 |
| `room.clear_zones` | 一键清空室内自定义地板或墙面混刷分区 |
| `room.mount_window` | 在室内背墙、左墙或右墙动态开窗（最多 `16` 扇，实时更新太阳窗影与半球天光漫射） |
| `editor.undo` / `editor.redo` | 远程执行工作台 64 步撤销与重做（自动校验座位/层板占用安全） |
| `editor.set_xray` | 切换遮挡 X-Ray 模式（`auto` / `on` / `off`） |

### 2.6 声明式 UGC 蓝图、HomeBundle v2 CAS 串门同步、场景与自然气候（17 项）

| 方法名 | 核心用途与关键参数 |
| --- | --- |
| `editor.inspect_target` | 检视指定 `inst_uid` 的完整参数、包围盒、插槽与连接关系 |
| `editor.get_thumbnails_stats` | 查询 `32×32` 等轴像素缩略图烘焙池统计 |
| `blueprint.list` / `blueprint.get` | 列出或读取内置与自定义声明式 UGC 蓝图定义 |
| `blueprint.lint` | 静态校验声明式 UGC v2 JSON 语法、原语尺寸、色带合法性与插槽边界 |
| `blueprint.register` | 热注册新声明式 UGC 蓝图并即时生成网格与缩略图 |
| `blueprint.preview_thumbnail` | 烘焙并返回指定蓝图的 Base64 PNG 等轴像素缩略图 |
| `home.export_bundle` | 导出 `mai_valley_home_bundle_v2` 串门包（支持 `include_blobs: true/false` 离线全量或差量清单模式，以及 `version: 1` 旧版兼容；内嵌自制蓝图、`PaletteMeshBlob` 量化网格与自定义 OC） |
| `home.visit_bundle` | 在会话隔离沙箱内加载 `v2`/`v1` 串门包（支持 `progressive_hydration: true` 0ms 礼盒占位 + 后台每帧 2ms 热替换，以及全屋 64 点光源/96 变体防炸房预算） |
| `cas.has_blobs` | 批量查询本地 `user://cache/cas/` 是否已持有指定 `sha256:...` 资产指纹，返回 `missing` 缺失列表供差量拉取 |
| `cas.put_blobs` | 批量校验（SHA-256 防投毒 + 压缩炸弹拦截）并写入缺失的 CAS 资产包，自动触发当前访客场景内的礼盒与旅人斗篷热升级为真实模型 |
| `cas.stats` | 查询本地 128 MB LRU CAS 缓存的内存/磁盘条目数、字节占用与命中统计 |
| `scene.switch` | 按已注册索引或路径切换房间，目标无效时保留现场与撤销历史 |
| `scene.set_environment` | 用 `room_finishes` 调整当前室内装修，或切换户外季节地貌（`biome`）与天气状态（`clear_pollen`, `summer_rain`, `falling_leaves`, `soft_snow` 等） |
| `scene.set_solar_hour` | 精确设置太阳时刻（`0.0..24.0`），实时联动三维阴影角度、夜景路灯与晨雾 |
| `nature.get_status` / `nature.set_mode` | 读取生态粒子/檐下避雨状态，或远程开关自动天气循环、阵雨预览与环境音静音 |

通过 `rpc.describe` 的 `scenes` 列表读取每栋建筑的 `interior_key` 和 `path`。原有 02、03、04、09 房间保留原路径，另外六栋使用 `interior://<建筑标识>`。该路径可传给 `scene.switch` 的 `scene_path` 和居民导航的 `target_scene`。多间房可有同名家具，跨房交互时请指定目标房间。

```python
homes = {s["interior_key"]: s["path"] for s in client.call("rpc.describe")["scenes"] if "interior_key" in s}
assert client.scene_switch(scene_path=homes["bldg_hillside_teahouse"])["ok"]
```

房间快照还包含 `floor_number`、`room_name`、`room_doors` 和 `stairs`。通过 `room_doors` 的 `side`、`name`、`target` 选择相邻房间，楼梯使用 `stairs.target`。侧室的 `room_doors` 会列出通往主厅的反向门。独立房间的 `parent` 可在 `rpc.describe` 中查询。让居民逐段通行时，把相邻场景路径传给 `resident.navigate_to` 的 `target_scene`，等到抵达再发下一段指令。直接切换查看房间可以这样操作。

```python
assert client.scene_switch(scene_path=homes["bldg_bakery_2f"])["ok"]
stairs = client.world_get_snapshot(include_assets=False)["stairs"]
assert client.scene_switch(scene_path=stairs["target"])["ok"]
doors = client.world_get_snapshot(include_assets=False)["room_doors"]
bedroom = next(door["target"] for door in doors if door["side"] == "left")
assert client.scene_switch(scene_path=bedroom)["ok"]
```

## 房间装修与窗帘

`scene.set_environment` 接受可选的 `room_finishes`，字段见[工作台装修参数表](03-Workbench-UGC-and-Scenes.md#23-室内多分区装修与-16-窗全向采光工坊室内按-y)。在 02 客厅可试用以下操作。

```python
client.scene_set_environment(room_finishes={"seed": 42, "motif": "sprig"})
client.scene_set_environment(room_finishes={"laying": "chevron"})
print(client.world_get_snapshot()["room_finishes"])
client.asset_invoke_action("window_curtain_01", "close_curtains")
```

传入种子会重新生成整套搭配，省略种子则更新指定项。传 `{"paper": ""}` 让底色跟随主题，传 `{}` 恢复整屋主题。无效字段会整次拒绝。工作台和 RPC 共用撤销历史。窗帘动作还有 `open_curtains` 和 `toggle_curtains`，可在资产快照的 `state.open` 查看开合状态。

## 世界状态与动作重试

`world.get_snapshot` 的 `world` 字段提供存档名、持久化状态、读档错误、是否从备份恢复、跨门居民的位置与已记录的结算数。`include_assets=false` 可省略物件列表。引用物件时把场景路径与 `inst_uid` 一起保存，物件编号只在该房间内唯一。

通过 `asset.invoke_action` 请求需要重试的家具动作时，为每次意图生成一个唯一的 `request_id`，超时重发必须复用原值。以下示例在 02 客厅执行。

```python
from uuid import uuid4
from tools.mai_valley_acp_sdk import MaiValleyClient

with MaiValleyClient() as client:
    assert client.scene_switch(1)["ok"]
    params = {"request_id": uuid4().hex, "target_uid": "floor_lamp_11", "action": "toggle_power"}
    first = client.call("asset.invoke_action", params)
    assert first["ok"]
    retry = client.call("asset.invoke_action", params)
    assert retry["replayed"] and retry["state"] == first["state"]
```

- 同一世界中，重复请求返回首次结果，当前房间、目标、动作或参数不符时返回 `request_id_conflict`。重放返回的状态是首次执行后的状态，当前状态请查询快照。
- 启用存档后，动作结果、联动物件状态及请求记录一起写入。写入失败会恢复物件状态，调用方可使用原编号重试。内存模式返回 `durable=false`，重启后编号失效。访客场景不接受带编号的结算。
- 初次成功后，订阅方会收到带请求编号的状态和联动通知，以及一次 `action_settled`。重试不会再次发出这些通知。断线后用原编号重试查询结果。无编号的调用沿用即时交互方式。
- 居民到达门口时再次检查门锁。跨门成功以 `resident_crossed_portal` 为准，通行失败和后续路线失败分别发送 `resident_portal_failed` 和 `resident_continuation_failed`。
