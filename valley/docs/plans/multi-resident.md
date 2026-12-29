# 多角色与独立操控改造方案

> **状态：Phase 1–5 已全量合入 `valley` 主线**（`IsleSave v9` / `34` 持久化模块，`isle_multi_resident_phase1..5_check.gd` 已接入 `valley/tools/build_all.sh`）。本文保留作为设计与分步实施记录，现行规则见 [原创玩法决定](../maivalley-gameplay.md) 与 [实现进度账本](../acnh_phase_progress.md)。

原基于 `valley` 分支 `4c8beebd` 起草的设计提案；以下保留当时的代码入口分析与分步验收方案。

**第一个可玩目标**是让玩家指挥麦麦走向码头，同时让搭档的 Agent 指挥她走向广场。途中玩家接管搭档，麦麦继续走。玩家放手后两位居民继续生活，镜头可以留在原地。先用现有两人验证这条路径，再放开角色创建。

## 已确定的玩法

- 玩家在屏幕外，可以随时接管一位本地居民，也可以谁都不操控。查看档案、聊天、移动镜头和跟随角色都不抢控制权。
- 麦麦默认第一个创建。所有常驻居民具有同等的生活能力，各自可绑定 Agent。搭档经营小屋属于工作职责。没有可用的 Agent 时，本地日程接续。
- 居民可自行协商合住、分居和搬家，玩家也可直接调整。游戏处理实际入住和物品归属，居民自行沟通，不增加家庭表决流程。
- 钱包独立。个人背包、衣物、赠给个人的物品和私人收藏随人走。家庭家具、材料、食材和公共收纳随住宅保留，住户共同使用。搬家前可整理分配，最后一人搬走仍保留房屋与物品。
- 大额项目可独资或自愿合资，资金到位后按工程条件施工，取消时按实际出资退回各自账户。

## 当前代码为什么会限制多人

| 操作 | 实际调用路径 | 改造要点 |
|---|---|---|
| 玩家点地面 | [内核分发](../../godot/scripts/isle/core/isle_kernel.gd#L4982)先中断 `hero_life`，再交给唯一的 `player_controller`。[到达回调](../../godot/scripts/isle/core/isle_kernel.gd#L5280)按内核当前状态结算 | 动作创建时记住执行人，换人后旧回调仍归原人 |
| 两个 Agent 行走 | [麦麦](../../godot/scripts/isle/agents/isle_resident_gateway.gd#L1595)走 `hero_life.walk_to`。[搭档](../../godot/scripts/isle/agents/isle_resident_gateway.gd#L1688)验路后直接改坐标 | 共同调用逐帧移动，保留角色各自的路线和目标 |
| 玩家接管 | [控制表](../../godot/scripts/isle/agents/isle_villager_autonomy.gd#L363)已按 ID 维护优先级和代次。[主角日常](../../godot/scripts/isle/agents/isle_hero_life.gd#L194)另有中断与短暂保护。接入 Agent 还可能触发起身和走出小屋 | 统一谁能发指令，单独管理正在执行的活动 |
| 拾取和购买 | [启动初始化](../../godot/scripts/isle/core/isle_kernel.gd#L783)把同一套口袋、钱包、体力传给树木系统。[拾取](../../godot/scripts/isle/activities/isle_trees.gd#L299)直接用缓存的口袋，[商店](../../godot/scripts/isle/facilities/isle_cabin.gd#L796)直接扣 `k.wallet` | 只切换屏幕上的角色仍可能扣错钱、把东西交错人 |
| 新增居民 | [正常登记](../../godot/scripts/isle/core/isle_kernel.gd#L7281)开启 `manager_only`。[名册](../../godot/scripts/isle/social/isle_villagers.gd#L1249)只允许一名搭档，旧分支另有固定初始岛民。[手帐读档](../../godot/scripts/isle/social/isle_daily_life.gd#L209)也只认两个 ID | 不能靠关闭开关恢复旧岛民模式。名册、档案、事实记录和角色生成要一起改 |
| 增加房屋 | [开档校验](../../godot/scripts/isle/core/isle_kernel.gd#L1238)拒绝第二处玩家住宅。[升级](../../godot/scripts/isle/facilities/isle_home.gd#L452)找到第一栋匹配建筑就停止。[室内舞台](../../godot/scripts/isle/world/isle_interior_stage.gd#L179)只显示一个地点和房间 | 住宅按 ID 定位，居民所在房间独立于玩家镜头 |

## 分步实施

### 1. 先让两个人同时走，随时切换操控

保留一个 `IsleKernel`、一份地图、一套时钟和一个 `IsleSession`。第一步只新增运行时状态，沿用 v8 双人存档。

1. 在 [伙伴面板](../../godot/scripts/isle/ui/isle_villager_modal.gd#L135)展示两人和「跟随 / 操控 / 放手」。用 `view_cid` 表示镜头跟随谁，`controlled_cid` 表示玩家正在控制谁，两者都允许为空。点击头像只查看。无人受控时保留自由镜头，不能把世界点击默默转给麦麦。
2. 在内核建立按 `char_id` 查找居民的入口。先把现有 `player_actor` 和 [搭档节点](../../godot/scripts/isle/world/isle_world_props.gd#L469)接进来。角色运行状态保存所在地点、路线、移动器、当前活动和占用。画面节点可以随场景重建。
3. 从 [IslePlayerController](../../godot/scripts/isle/player/isle_player_controller.gd#L1137)拆出路径推进、碰撞、到达和失败处理，每人持有一份。鼠标、相机、快捷键和 HUD 保留一份。玩家、Agent、本地日程通过相同移动入口提交目标。已经交给新入口的居民，旧日程停止直接写位置。
4. 沿用 [租约回调](../../godot/scripts/isle/core/isle_kernel.gd#L489)和 `claim/release`。玩家接管时保留 Agent 连接及观察能力，直到明确放手或切人。放手时有有效租约就交还 Agent，否则回到本地日程。移除控制权变化时自动起身、出屋或强制重排正在进行的活动等副作用。交谈或赠礼只占用这次交互。
5. 区分两种过期检查。待执行的新指令绑定执行人和 `control_gen`，在入队、出队时复核，拒绝接管前迟到的指令。已开始的活动按 `char_id + action_id` 推进，交接本身不取消。替换活动时才清理旧路线与预订。新版客户端随观察取得代次。旧客户端在发生交接后需重新观察才能继续下令，服务端同时清除过期排队指令。

**验收**：两人分向绕障，无瞬移。中途切人、放手、断开一个 Agent，另一人路线不变。只看一个正在读书的人不会使其起身。被替换的旧动作即使晚到也不能触发交互。

### 2. 让同一动作对两人产生各自的结果

先打通一次完整的「走到地面物品旁 → 拾取 → 卖出 → 记入手帐 → 重载」。这条路径同时覆盖寻路、工具条件、物品归属、钱包、交易和存档。

| 数据归属 | 保存或复用的内容 |
|---|---|
| 每位居民 | 稳定的 `char_id`、名字、外观、档案、职业、住所 ID、钱包、口袋、衣橱、工具、体力、饱食、休息位置。将 [IsleDailyLife](../../godot/scripts/isle/social/isle_daily_life.gd#L10) 的身体状态分离出来 |
| 每栋住宅 | 稳定的 `home_id`、地图建筑 ID、房间、家具、公共收纳、冰箱、改建工程。由居民的住所 ID 查询住户 |
| 全岛 | 地图、时间、地面物品、资源、商店库存、UGC 注册表。保留一份带参与者的事实手帐，按居民过滤。私人档案和聊天各自保存 |
| 仅本次运行 | 控制权、连接、待执行指令、镜头、移动器、临时预订。读档按现有规则恢复睡眠等持久状态，重新取得租约 |

在动作入口解析执行人，向业务函数明确传入该人的口袋、钱包等依赖。禁止临时替换全局 `k.pockets`、`k.wallet` 或 `player_actor`。面板打开时绑定原角色和物品快照，切人时关闭旧操作或重新绑定，延迟确认不能改扣新人。提交时重查距离、对象 ID、数量和占用。

**存档建议**：首次需要持久化第二套完整个人状态时引入 v9。采用固定的 `residents` 和 `homes` 模块，内部按 ID 存储，避免每增加一人就注册一批模块。住宅先容纳现有住宅及搭档住处。沿用 `IsleHome` 和 `IsleCabin` 的不同实现，商店货架、采购单和库存继续归商店。兼容旧调用的访问器只引用同一份数据，不做双写。

- 在 [IsleSave](../../godot/scripts/isle/core/isle_save.gd#L146) 增加 8→9 转换，与 [模块注册](../../godot/scripts/isle/core/isle_kernel.gd#L842) 同步。缺少注册模块会被 [开档检查](../../godot/scripts/isle/core/isle_session.gd#L105) 拒绝。保留原两人 ID、凭证、外观、赠礼元数据、在建项目、聊天和手帐。搭档原有[最多 8 件的库存](../../godot/scripts/isle/social/isle_villagers.gd#L17)按实物导入口袋，缺失的个人钱包按新居民规则初始化，不能复制麦麦余额。
- 逐一替换旧模块名、存档摘要和回滚恢复路径。旧版未登记、刚登岛、未放帐篷或搭档小屋、已入住和旧岛民测试档分别处理，不能凭空创建已落地建筑。先在副本验证正常读写、备份恢复及导入导出。
- 所有写入仍经 [commit_op](../../godot/scripts/isle/core/isle_session.gd#L503)。初期跨人或跨住宅交易使用完整快照，确认写入范围后再缩小 `touched_modules`。回滚后按 ID 重新绑定运行时引用。保留 [网关已有的分角色请求编号](../../godot/scripts/isle/agents/isle_resident_gateway.gd#L823)，重试不能重复扣款。

**验收**：两人抢同一件物品只成功一次，切人不改变归属。模拟保存失败后，地面、两人口袋、钱包、手帐和回执同时恢复。旧档迁移并再次加载后物品总量和资金不变。

### 3. 创建第三位居民，允许独立接入

先让第三人登记在已有住宅，验证人数和房屋数可以不同。这一步先验收同一户外场景的并行行动，跨房间活动在下一步验收。复用登记界面的捏脸和起名流程，从伙伴面板新增居民。由 `session.alloc_id` 分配稳定 ID，改名、换装、搬家不换 ID。创建、入住、个人初始物品一次提交，成功后再通过 [角色生成逻辑](../../godot/scripts/isle/world/isle_world_props.gd#L3299) 显示。玩家可选新建住宅的流程在第 4 步接入。

- [接入设置](../../godot/scripts/isle/ui/isle_settings_modal.gd#L598)、令牌签发、网关鉴权和 [MCP](../../tools/mai_valley_mcp.py#L680) 从名册读取可接入居民。每人独立凭证，服务端以已认证身份为准。保留旧配置中 `both` 对原两人的含义，不自动把新人授权给旧客户端。
- [观察](../../godot/scripts/isle/agents/isle_agent_scene.gd#L72)、行动、事件、队列和 [look](../../godot/scripts/isle/agents/isle_agent_vision.gd#L67) 均按绑定 ID 获取。取消“非麦麦一律当搭档”的分支。日常动作所有居民共用，商店订货和调陈列按经营职责校验。同步更新 MCP 工具列表、SDK 示例与打包接入测试。
- [对话](../../godot/scripts/isle/agents/isle_agent_living.gd#L103)、赠礼和邀约显式指定对方。只剩唯一可互动对象时兼容旧调用。每位 Agent 只看到本人私有数据、可用家庭物资及附近公开信息。
- 依次迁移采集、制作、换装、吃饭、休息、钓鱼和游泳。复用 [采集判定](../../godot/scripts/isle/agents/isle_resource_gathering.gd#L69)，向执行人结算。将 [鱼群和每日额度](../../godot/scripts/isle/activities/isle_fishing.gd#L101) 留在世界，鱼竿、浮标和咬钩过程归各人。替换搭档目前[直接发鱼](../../godot/scripts/isle/agents/isle_resident_gateway.gd#L1705)的路径。同一条鱼只结算一次。

**验收**：玩家操作 A，两个独立 Agent 分别操作 B 和 C。三人同时移动、各自拾取和消费。B 与 C 使用相同请求号不会串账。断开 B 后 C 继续行动。交换控制者后，相同条件下动作结果一致。新增角色重载后仍可用原凭证接入。

### 4. 多栋住宅、合住和共同出资

- **住宅定位**。用 `home_id → placement_id` 找建筑，逐项替换 [帐篷固定 ID](../../godot/scripts/isle/facilities/isle_onboarding.gd#L303)、首栋住宅查找、院落归属、门口寻路、房间及改建目标。开局物资只发一次。允许一栋房有零到多位居民。新建选址沿用现有玩家岛建权限，居民自行决定入住和搬家。
- **不同房间同时生活**。角色位置保存地点、住宅、房间及房内坐标，活动按所在房间的布局、通行和占用推进。只给玩家当前看到的房间建立完整舞台。座位和床位按住宅、房间、家具 UID、座位号区分。Agent 在另一间房读书时，玩家出门不能使其离座。按需取景复用目标房间数据，不移动玩家镜头。
- **搬家**。同住双方如何商量交给玩家和 Agent。游戏提供邀请、接受和实际迁居操作，执行人只能替自己回应。提交时重查目标住宅、个人物品与旧床位，原子更新住所和使用权。搬走后旧住宅的在途取物请求需重新校验。个人物品放在旧屋时按归属转移，空间不足时让玩家先整理。公共物资默认留在原屋。
- **共同出资**。复用 [现有改建项目](../../godot/scripts/isle/facilities/isle_house_renovation.gd#L986)。当前 [玩家入口](../../godot/scripts/isle/core/isle_kernel.gd#L11118)记作 `player`，[Agent 入口](../../godot/scripts/isle/agents/isle_resident_gateway.gd#L1422)记作 `clover`，实际使用同一钱包。迁移旧项目时归到原付款人麦麦。新项目按稳定居民 ID 记可退余额，采购单另记付款人。[最近 40 条记录](../../godot/scripts/isle/facilities/isle_house_renovation.gd#L1951)仅供展示。取消和改价时逐人预检、统一入账，搬家不改变收款人。沿用已交付材料不重复退款的规则。

**验收**：两栋房都有 `main` 房间，升级其中一栋不改另一栋。两人各在一屋活动，切换镜头后位置与占用正确。搬空住宅再入住，家具仍在。两人累计出资超过 40 次，一人搬走后取消工程，仍能精确退款。注入写盘失败及重复请求，账物守恒。

### 5. 接回桌宠、MaiBot、海港和串门

本岛先验证多人共存。相关入口在各步保留原两人的兼容行为，新身份接通前对不支持的操作明确返回不可用，不能默认为麦麦代办。

- [MaiBot 伴随会话](../../godot/scripts/isle/agents/isle_maibot_companion.gd#L259)按存档与居民隔离。桌宠显示对象、聊天对象和玩家操控对象可分别绑定。切人不继承他人的私聊、桌面感知授权或未完成请求。
- 海港与串门沿用现有联网身份，出行时固定本次出行居民，个人物品、礼物、交易回执和桌游席位跟随该居民。桌游沿用自己的席位控制代次。[做客结算](../../godot/scripts/isle/social/isle_guest_scene.gd#L18)仍回到原资产会话。[公开快照](../../godot/scripts/isle/social/isle_home_snapshot.gd#L303)按可见范围导出，不能直接发送居民名册或住宅存档。
- 当前做客会替换内核中的场景引用。要让留守居民继续生活，需把主岛模拟与出行画面分开，确保留守者永远面向主岛地图。多角色不改变玩家对远端访客的权限。

**验收**：A 出行、B 留岛，B 的动作不落到客岛。重连或切换操控后，A 的礼物和交易只结算给 A 一次。切桌宠不转移角色控制，切聊天对象不串历史。桌面和 Web 分别检查正常开局、存档迁移与跨场景恢复。

## 回归基线和交付检查

在 `4c8beebd` 用 Godot 4.7.2 无窗口运行，以下五组现有用例共 570 项通过。家庭用例退出时报告 6 个 ObjectDB 实例泄漏。新增功能按各步骤的验收场景补回归，旧测试中“搭档不能执行主角动作”等约束改为“可以操作自己，不能操作他人”。

| 现有脚本 | 通过数 | 继续保护的行为 |
|---|---:|---|
| [控制交接](../../godot/tools/isle_agent_handoff_check.gd) | 79 | 租约、过期取消、路径接续 |
| [家庭与商店](../../godot/tools/isle_household_check.gd) | 240 | 商店库存、身份、回滚 |
| [居家活动](../../godot/tools/isle_home_routine_check.gd) | 34 | 读书、睡眠及读档 |
| [住宅改建](../../godot/tools/isle_house_renovation_check.gd) | 123 | 改价、取消、物品与床位 |
| [居民边界](../../godot/tools/isle_resident_edges_check.gd) | 94 | 断线、灯具、受保护物品 |

额外的临时存档实验复现了三个现状。玩家指挥麦麦时，同一角色的 Agent 行走被拒绝，搭档仍能调整陈列，但其行走在一帧移动约 8 米。向旧名册加入第三人、只替换手帐参与者为第三人，分别触发名册和手帐校验失败。向地图复制第二个住宅条目，开档一致性检查返回 `corrupt_duplicate_player_home_placement`。

实施时每步都从正常登记存档走一遍实际界面，再跑 [项目检查矩阵](../../AGENTS.md#targeted-verification-matrix)。接入阶段增加双进程 MCP 与独立取景测试，迁移阶段用存档副本验证，跨场景阶段跑海港和串门的真实多实例测试。用同一地图对比 2 人、3 人、多人分房时的帧耗时、进程内存和存档耗时，再决定是否需要人数上限。
