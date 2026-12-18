# 角色成长从哪里开始

2026-12-18 · 对照 `valley` 分支 `5a92550` 和[原创玩法决定](maivalley-gameplay.md)。下文保留改动前的行为和基线行号。新建存档的差异见[当前进度](acnh_phase_progress.md#双人居住地的第一天)。

## 先看一条鱼的去向

设想主角上午自己去钓鱼，玩家帮她收竿。下午 Agent 接手，把这条鱼送给管理者。第二天玩家在管理小屋里看见它，仍能知道是谁钓的、谁送的。这个例子说明了个人成长、家园布置和对外交流都需要知道行动归谁、东西去了哪里、谁亲历了这件事。

**当时的主线在第一步就分叉了。** 主角由玩家控制，本地日程只遍历岛民，Agent 的钓鱼动作要求执行者在岛民名单里。三条路径对“钓到一条鱼”的定义不同。

| 实测路径 | 观察结果 | 代码依据 |
|---|---|---|
| 主场景启动后，进入帐篷再出来 | 角色为 `clover`，自主计划只有 `starter_uchi`、`starter_jock`。三个阶段各推进 5 秒，岛民自主活动计时分别增加 5、0、5 秒。 | [主角生成](../godot/scripts/isle/core/isle_kernel.gd#L878)、[室内外更新](../godot/scripts/isle/core/isle_kernel.gd#L2155)、[遍历名册](../godot/scripts/isle/agents/isle_villager_autonomy.gd#L589) |
| 同一天、同一居民，只改性格和爱好 | 从 `big_sister/music` 改为 `lazy/education`，24 个整点的初始活动逐项相同，其中有 2 次 `fish_bank`。该计划按种子、身份和时间抽取活动，在广场附近选可走的地块。垂钓标签本身不抛竿、不产生鱼获。 | [整点计划](../godot/scripts/isle/agents/isle_villager_autonomy.gd#L445)、[下一目的地](../godot/scripts/isle/agents/isle_villager_autonomy.gd#L494) |
| 调用岛屿网关的 `fish` 执行函数 | `clover` 返回 `not_resident`。改为 `starter_uchi`，岛民库存增加 1 条鲤鱼，无个体数据，图鉴仍为空。代码直接从全鱼种表选取，不经过水域、时令、鱼竿和咬钩判定。 | [网关钓鱼](../godot/scripts/isle/agents/isle_resident_gateway.gd#L298)、[岛民库存](../godot/scripts/isle/social/isle_villagers.gd#L537) |
| 岛民送出鲤鱼，再走玩家收竿路径取得同种鱼 | 第一条进主角背包。第二条记录了 497 毫米、花纹和 292 G 的个体价格。此时背包有两条，图鉴只记录一次亲自捕获。接受礼物无需算成自己钓到，缺的是赠送者自己的捕获记录。 | [转交](../godot/scripts/isle/agents/isle_resident_gateway.gd#L774)、[玩家收竿](../godot/scripts/isle/activities/isle_fishing.gd#L618)、[图鉴](../godot/scripts/isle/meta/isle_critterpedia.gd#L47) |
| 出售收到的礼物，保存再读档 | 直接出售成功，获得 300 G。重开后钱包从 2,500 变为 2,800 G，背包剩 1 条。礼物进入背包后的元数据为空。这里走的是玩家手动出售路径，后续自主出售需要能识别礼物来源。 | [商品计价和整格出售](../godot/scripts/isle/facilities/isle_shop.gd#L400) |
| 反向赠送剩下的鲤鱼 | 满足原有送礼门槛后，主角失去这条鱼，岛民好感从 50 到 52，主角获得回礼。**收礼者库存仍为空**，无法再养起这条鱼。 | [玩家赠礼](../godot/scripts/isle/social/isle_villagers.gd#L389) |

这也解释了为什么给所有动作加上经验值会遇到问题。活动标签会把散步记为练习，网关指令可以跳过实际劳动，赠礼结算又可能把这条鱼从世界里移除。持久记录应当跟随**完成事情的角色**，同时区分是谁安排、谁动手、谁收到成果。

## 两套运行路径与可复用部分

仓库根目录是 [MaiBot.Godot 桌宠](../../README.md)。MaiValley 的 [Godot 项目](../godot/project.godot) 独立启动。[主入口](../godot/scripts/main_valley_v3.gd#L221) 默认加载 Isle，明确传入旧世界等参数时才走原型路径。[挂载场景](../godot/scripts/isle/core/isle_kernel.gd#L696) 会停用旧版运行时、自主行为和网关。主场景实测也看到两项旧节点均为禁用状态。

| 关心的问题 | 默认游戏已有的基础 | 同一仓库里值得取用的早期实现 |
|---|---|---|
| 谁在行动 | [控制权](../godot/scripts/isle/agents/isle_villager_autonomy.gd#L146) 能处理接管与过期，交还给本地后按当前小时重排。打开送礼窗口也会[临时占用岛民控制权](../godot/scripts/isle/core/isle_kernel.gd#L4729)。占用交互对象和指挥她做事需要区分。 | [动作调度](../godot/scripts/valley_action_scheduler.gd#L81) 按角色分队列，[钓鱼过程](../godot/scripts/valley_fishing_activity.gd#L286) 有抵达、接手和交还。可参考其如何保留同一次活动。 |
| 为什么做这件事 | 岛民记录有性格、爱好和住所。场景已有寻路、座位占用、天气道具和社交表现。 | [旧自主行为](../godot/scripts/valley_autonomous_life.gd#L2228) 先找实际可做的事，再按习惯选择。可提取选目标的办法，保留主线导航和表现。[旧需求模型](../godot/scripts/valley_resident_needs.gd) 同时考虑多种体感，新设计只取饱腹与精力。 |
| 什么能跨天保留 | [存档事务](../godot/scripts/isle/core/isle_session.gd#L239) 支持去重、回滚、校验和持久化。[模块注册](../godot/scripts/isle/core/isle_kernel.gd#L308) 只有一套主角背包、钱包、住宅、DIY 和图鉴。岛民另有简化库存。[创作登记](../godot/scripts/isle/agents/isle_ugc_registry.gd#L25) 已保留作者。 | [物品账本](../godot/scripts/valley_item_ledger.gd#L535) 分开记录单件身份与分组展示，[旧鱼类图鉴](../godot/scripts/valley_fish_encyclopedia.gd#L70) 保留首获者、最大个体和捕获者，[钓鱼结算](../godot/scripts/valley_fishing_activity.gd#L428) 关联实物。 |
| 哪些是她自己的经历 | [配方和制作次数](../godot/scripts/isle/activities/isle_diy.gd#L184) 已落盘，按配方统计，未区分两位角色。[里程统计](../godot/scripts/isle/meta/isle_nook_miles.gd#L46) 面向整个进度。作品、学会的做法、实际练习和个人偏好是不同信息。 | [事实手帐](../godot/scripts/valley_journal_ledger.gd#L322) 合并连续事件，保留参与者与批注。晚到的人只看到参与后的部分。这对拜访和共同活动很有用。 |

建议把需要的能力接入当前 [v8 存档](../godot/scripts/isle/core/isle_save.gd#L11) 的后续迁移和事务，避免让两套世界同时结算。旧档知道某个配方已解锁，并不能说明管理者亲手做过。迁移可以保留使用权，无须编造个人经历。

## 新规则改变了哪些前提

| 已定方向 | 当前实现与影响 |
|---|---|
| 拿到免费物资后可先探索 | [开局校验](../godot/scripts/isle/facilities/isle_onboarding.gd#L405) 和[读档一致性检查](../godot/scripts/isle/core/isle_kernel.gd#L476) 将自由活动与已搭帐篷、手机解锁绑定。模拟自由活动但未搭帐篷，校验返回 `corrupt_missing_player_tent_placement`。[首次建房](../godot/scripts/isle/facilities/isle_home.gd#L175) 仍要求先付移居款，实测返回 `relocation_unpaid`。必须允许拿着帐篷逛一天后正常存取。 |
| 两位常驻，关系留白 | [初始名册](../godot/scripts/isle/social/isle_villagers.gd#L57) 会补两位岛民和露营地。[管理设施](../godot/scripts/isle/facilities/isle_town_hall.gd#L138) 要求 3 名岛民和一级商店，[三星](../godot/scripts/isle/meta/isle_island_eval.gd#L286) 要求至少 7 名。[换日](../godot/scripts/isle/world/isle_day_rollover.gd#L373) 将演出、咖啡角连到三星，[首演](../godot/scripts/isle/facilities/isle_concert.gd#L210) 再解锁地形改造。仅减少人数会锁死后续内容。保留的能力需要逐项解除人口依赖。 |
| 海岛和湖区、四档大小 | [地图](../godot/scripts/isle/world/isle_tile_map.gd#L7) 固定为 112 × 96 格，原点、分块和序列化使用同一尺寸。[生成器](../godot/scripts/isle/world/isle_island_gen.gd#L22) 有海岸、机场和广场假设。[鱼种筛选](../godot/scripts/isle/activities/isle_fishing.gd#L103) 用海水判断码头与入海口。单侧湖岸需要淡水生态和独立的可达边界，不能只换远景。 |
| 管理小屋出售实物，目录与仓库共享库存 | [现货](../godot/scripts/isle/facilities/isle_shop.gd#L338) 按商品编号入包并标为售罄。[网购](../godot/scripts/isle/facilities/isle_nook_stop.gd#L224) 扣款后记次日信件。现有营业时间、热卖、条例和收购箱折价会影响交易。应能回答最后一件商品在哪，现场买走后目录能否立即提取，重开后包裹是否只到一次。 |
| 房间、庭院与物品锁定 | [室内摆放](../godot/scripts/isle/facilities/isle_home.gd#L423) 保留变体与元数据，另分配房间内编号。[岛民屋](../godot/scripts/isle/social/isle_villager_houses.gd#L34) 根据主题和物品清单生成。跨背包、陈列、搬家和桌面联动的保护要跟着物品走。管理者的私人家具与出售品也要分开。 |
| 运行时放置，关闭时只推进确定变化 | [时钟](../godot/scripts/isle/world/isle_clock.gd#L167) 按游戏日计算，最多逐日回放最近 30 天。[换日](../godot/scripts/isle/world/isle_day_rollover.gd#L180) 同时涉及作物、订单、访客、商店等。[体力](../godot/scripts/isle/player/isle_stamina.gd) 是挖树碎石的力量点。作物和订单可以看日历，进食、劳动和保鲜看运行时长，已开始的睡眠单独结算。 |
| 对外交流 | [机场入口](../godot/scripts/isle/ui/isle_airport_modal.gd#L101) 和[素材离岛](../godot/scripts/isle/facilities/isle_mystery_tour.gd#L55) 处理本地出行。居民网关能让外部程序操作角色，不能据此认定不同玩家已经能见面。拜访要能区分本人携带的物品、拜访期间看到的事情和对方的私人记录。 |

## 怎样检验角色档案与生活能否延续

按[已确认的角色档案规则](maivalley-gameplay.md#7-角色档案与成长)，让主角照料菜园、把收成做成晚餐，再送一份给管理者。中途让玩家参与、Agent 断开，次日重开游戏，检查以下结果。

1. **发生过什么**。收成、食材消耗和交付各记一次。主角做了饭，管理者收到了食物。收到一份菜不会获得制作纪录或自动学会配方。
2. **谁能解释这顿饭**。两位角色各有自己的档案。手帐不会替管理者写“喜欢这道菜”，送礼也不会增加好感值。
3. **离线期间留下什么**。本地模拟连续做了几天饭，档案保持原样。Agent 回来能查到亲历事实，可自行决定以后少买菜，也可以不改档案。
4. **下次能否用到经验**。玩家或 Agent 写入“买菜前先看冰箱”，下次 Agent 能读到这条经验并查实际库存。修改这段话不会增减食材或改变已学配方。

## 复核记录

- [项目契约检查](../tools/lint_valley_contracts.py) 启用 Godot 后 7/7 通过。
- Godot 4.7.2，在项目副本和临时存档中，以无头方式运行 M0–M9 的 15 套检查，1,663 项通过。角色校验另有 4 项通过。M5 的窗口尺寸检查产生 8 条锚点警告，断言均通过。命令见[验证矩阵](README.md)。
- [居民 SDK](../tools/verify_isle_m4_sdk.py) 11/11，[Agent 生活演示](../tools/demo_ai_resident_life.py) 8/8。演示以岛民身份完成浇水、创作、摆放、赠送和重启验证。
- 早期路径使用 `--legacy-world --volatile-world --no-resident-gateway`。[钓鱼](../godot/tools/fishing_check.gd) 112/112，[书与物品](../godot/tools/book_item_check.gd) 68/68，[事实手帐](../godot/tools/journal_facts_check.gd) 67/67。结果只适用于各自的运行路径。
- 对照实验使用临时脚本。主场景以 `--volatile-world --isle-skip-onboarding --no-resident-gateway` 启动，室外、帐篷内、返回室外各调用内核更新 50 次，每次 0.1 秒。物品实验使用独立目录、种子 `20260404`、模拟 UTC 秒 `1781488800`，直接调用网关执行函数。为对照同种鱼，玩家路径从已咬钩状态调用收竿逻辑。反向赠礼前将测试好感设为 50。无帐篷测试只在内存中移除帐篷后调用一致性校验。
