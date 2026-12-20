# 2026-12-18 原型对照与复用实验归档

> 合并自原 `maivalley-baseline-review.md` 与 `maivalley-prototype-reuse.md`（均基于 `2026-12-18` / `5a92550` 快照，仅作历史对照；现行规则见 [maivalley-gameplay.md](../maivalley-gameplay.md)，现行实现见 [acnh_phase_progress.md](../acnh_phase_progress.md)）。

---

## 角色成长从哪里开始

2026-12-18 · 对照 `valley` 分支 `5a92550` 和[原创玩法决定](../maivalley-gameplay.md)。下文保留改动前的行为和基线行号。新建存档的差异见[当前进度](../acnh_phase_progress.md#双人居住地的第一天)。

## 先看一条鱼的去向

设想主角上午自己去钓鱼，玩家帮她收竿。下午 Agent 接手，把这条鱼送给管理者。第二天玩家在管理小屋里看见它，仍能知道是谁钓的、谁送的。这个例子说明了个人成长、家园布置和对外交流都需要知道行动归谁、东西去了哪里、谁亲历了这件事。

**当时的主线在第一步就分叉了。** 主角由玩家控制，本地日程只遍历岛民，Agent 的钓鱼动作要求执行者在岛民名单里。三条路径对“钓到一条鱼”的定义不同。

| 实测路径 | 观察结果 | 代码依据 |
|---|---|---|
| 主场景启动后，进入帐篷再出来 | 角色为 `clover`，自主计划只有 `starter_uchi`、`starter_jock`。三个阶段各推进 5 秒，岛民自主活动计时分别增加 5、0、5 秒。 | [主角生成](../../godot/scripts/isle/core/isle_kernel.gd#L878)、[室内外更新](../../godot/scripts/isle/core/isle_kernel.gd#L2155)、[遍历名册](../../godot/scripts/isle/agents/isle_villager_autonomy.gd#L589) |
| 同一天、同一居民，只改性格和爱好 | 从 `big_sister/music` 改为 `lazy/education`，24 个整点的初始活动逐项相同，其中有 2 次 `fish_bank`。该计划按种子、身份和时间抽取活动，在广场附近选可走的地块。垂钓标签本身不抛竿、不产生鱼获。 | [整点计划](../../godot/scripts/isle/agents/isle_villager_autonomy.gd#L445)、[下一目的地](../../godot/scripts/isle/agents/isle_villager_autonomy.gd#L494) |
| 调用岛屿网关的 `fish` 执行函数 | `clover` 返回 `not_resident`。改为 `starter_uchi`，岛民库存增加 1 条鲤鱼，无个体数据，图鉴仍为空。代码直接从全鱼种表选取，不经过水域、时令、鱼竿和咬钩判定。 | [网关钓鱼](../../godot/scripts/isle/agents/isle_resident_gateway.gd#L298)、[岛民库存](../../godot/scripts/isle/social/isle_villagers.gd#L537) |
| 岛民送出鲤鱼，再走玩家收竿路径取得同种鱼 | 第一条进主角背包。第二条记录了 497 毫米、花纹和 292 G 的个体价格。此时背包有两条，图鉴只记录一次亲自捕获。接受礼物无需算成自己钓到，缺的是赠送者自己的捕获记录。 | [转交](../../godot/scripts/isle/agents/isle_resident_gateway.gd#L774)、[玩家收竿](../../godot/scripts/isle/activities/isle_fishing.gd#L618)、[图鉴](../../godot/scripts/isle/meta/isle_critterpedia.gd#L47) |
| 出售收到的礼物，保存再读档 | 直接出售成功，获得 300 G。重开后钱包从 2,500 变为 2,800 G，背包剩 1 条。礼物进入背包后的元数据为空。这里走的是玩家手动出售路径，后续自主出售需要能识别礼物来源。 | [商品计价和整格出售](../../godot/scripts/isle/facilities/isle_shop.gd#L400) |
| 反向赠送剩下的鲤鱼 | 满足原有送礼门槛后，主角失去这条鱼，岛民好感从 50 到 52，主角获得回礼。**收礼者库存仍为空**，无法再养起这条鱼。 | [玩家赠礼](../../godot/scripts/isle/social/isle_villagers.gd#L389) |

这也解释了为什么给所有动作加上经验值会遇到问题。活动标签会把散步记为练习，网关指令可以跳过实际劳动，赠礼结算又可能把这条鱼从世界里移除。持久记录应当跟随**完成事情的角色**，同时区分是谁安排、谁动手、谁收到成果。

## 两套运行路径与可复用部分

仓库根目录是 [MaiBot.Godot 桌宠](../../../README.md)。MaiValley 的 [Godot 项目](../../godot/project.godot) 独立启动。[主入口](../../godot/scripts/main_valley_v3.gd#L221) 默认加载 Isle，明确传入旧世界等参数时才走原型路径。[挂载场景](../../godot/scripts/isle/core/isle_kernel.gd#L696) 会停用旧版运行时、自主行为和网关。主场景实测也看到两项旧节点均为禁用状态。

| 关心的问题 | 默认游戏已有的基础 | 同一仓库里值得取用的早期实现 |
|---|---|---|
| 谁在行动 | [控制权](../../godot/scripts/isle/agents/isle_villager_autonomy.gd#L146) 能处理接管与过期，交还给本地后按当前小时重排。打开送礼窗口也会[临时占用岛民控制权](../../godot/scripts/isle/core/isle_kernel.gd#L4729)。占用交互对象和指挥她做事需要区分。 | [动作调度](../../godot/scripts/valley_action_scheduler.gd#L81) 按角色分队列，[钓鱼过程](../../godot/scripts/valley_fishing_activity.gd#L286) 有抵达、接手和交还。可参考其如何保留同一次活动。 |
| 为什么做这件事 | 岛民记录有性格、爱好和住所。场景已有寻路、座位占用、天气道具和社交表现。 | [旧自主行为](../../godot/scripts/valley_autonomous_life.gd#L2228) 先找实际可做的事，再按习惯选择。可提取选目标的办法，保留主线导航和表现。[旧需求模型](../../godot/scripts/valley_resident_needs.gd) 同时考虑多种体感，新设计只取饱腹与精力。 |
| 什么能跨天保留 | [存档事务](../../godot/scripts/isle/core/isle_session.gd#L239) 支持去重、回滚、校验和持久化。[模块注册](../../godot/scripts/isle/core/isle_kernel.gd#L308) 只有一套主角背包、钱包、住宅、DIY 和图鉴。岛民另有简化库存。[创作登记](../../godot/scripts/isle/agents/isle_ugc_registry.gd#L25) 已保留作者。 | [物品账本](../../godot/scripts/valley_item_ledger.gd#L535) 分开记录单件身份与分组展示，[旧鱼类图鉴](../../godot/scripts/valley_fish_encyclopedia.gd#L70) 保留首获者、最大个体和捕获者，[钓鱼结算](../../godot/scripts/valley_fishing_activity.gd#L428) 关联实物。 |
| 哪些是她自己的经历 | [配方和制作次数](../../godot/scripts/isle/activities/isle_diy.gd#L184) 已落盘，按配方统计，未区分两位角色。[里程统计](../../godot/scripts/isle/meta/isle_nook_miles.gd#L46) 面向整个进度。作品、学会的做法、实际练习和个人偏好是不同信息。 | [事实手帐](../../godot/scripts/valley_journal_ledger.gd#L322) 合并连续事件，保留参与者与批注。晚到的人只看到参与后的部分。这对拜访和共同活动很有用。 |

建议把需要的能力接入当前 [v8 存档](../../godot/scripts/isle/core/isle_save.gd#L11) 的后续迁移和事务，避免让两套世界同时结算。旧档知道某个配方已解锁，并不能说明管理者亲手做过。迁移可以保留使用权，无须编造个人经历。

## 新规则改变了哪些前提

| 已定方向 | 当前实现与影响 |
|---|---|
| 拿到免费物资后可先探索 | [开局校验](../../godot/scripts/isle/facilities/isle_onboarding.gd#L405) 和[读档一致性检查](../../godot/scripts/isle/core/isle_kernel.gd#L476) 将自由活动与已搭帐篷、手机解锁绑定。模拟自由活动但未搭帐篷，校验返回 `corrupt_missing_player_tent_placement`。[首次建房](../../godot/scripts/isle/facilities/isle_home.gd#L175) 仍要求先付移居款，实测返回 `relocation_unpaid`。必须允许拿着帐篷逛一天后正常存取。 |
| 两位常驻，关系留白 | [初始名册](../../godot/scripts/isle/social/isle_villagers.gd#L57) 会补两位岛民和露营地。[管理设施](../../godot/scripts/isle/facilities/isle_town_hall.gd#L138) 要求 3 名岛民和一级商店，[三星](../../godot/scripts/isle/meta/isle_island_eval.gd#L286) 要求至少 7 名。[换日](../../godot/scripts/isle/world/isle_day_rollover.gd#L373) 将演出、咖啡角连到三星，[首演](../../godot/scripts/isle/facilities/isle_concert.gd#L210) 再解锁地形改造。仅减少人数会锁死后续内容。保留的能力需要逐项解除人口依赖。 |
| 海岛和湖区、四档大小 | [地图](../../godot/scripts/isle/world/isle_tile_map.gd#L7) 固定为 112 × 96 格，原点、分块和序列化使用同一尺寸。[生成器](../../godot/scripts/isle/world/isle_island_gen.gd#L22) 有海岸、机场和广场假设。[鱼种筛选](../../godot/scripts/isle/activities/isle_fishing.gd#L103) 用海水判断码头与入海口。单侧湖岸需要淡水生态和独立的可达边界，不能只换远景。 |
| 管理小屋出售实物，目录与仓库共享库存 | [现货](../../godot/scripts/isle/facilities/isle_shop.gd#L338) 按商品编号入包并标为售罄。[网购](../../godot/scripts/isle/facilities/isle_nook_stop.gd#L224) 扣款后记次日信件。现有营业时间、热卖、条例和收购箱折价会影响交易。应能回答最后一件商品在哪，现场买走后目录能否立即提取，重开后包裹是否只到一次。 |
| 房间、庭院与物品锁定 | [室内摆放](../../godot/scripts/isle/facilities/isle_home.gd#L423) 保留变体与元数据，另分配房间内编号。[岛民屋](../../godot/scripts/isle/social/isle_villager_houses.gd#L34) 根据主题和物品清单生成。跨背包、陈列、搬家和桌面联动的保护要跟着物品走。管理者的私人家具与出售品也要分开。 |
| 运行时放置，关闭时只推进确定变化 | [时钟](../../godot/scripts/isle/world/isle_clock.gd#L167) 按游戏日计算，最多逐日回放最近 30 天。[换日](../../godot/scripts/isle/world/isle_day_rollover.gd#L180) 同时涉及作物、订单、访客、商店等。[体力](../../godot/scripts/isle/player/isle_stamina.gd) 是挖树碎石的力量点。作物和订单可以看日历，进食、劳动和保鲜看运行时长，已开始的睡眠单独结算。 |
| 对外交流 | [机场入口](../../godot/scripts/isle/ui/isle_airport_modal.gd#L101) 和[素材离岛](../../godot/scripts/isle/facilities/isle_mystery_tour.gd#L55) 处理本地出行。居民网关能让外部程序操作角色，不能据此认定不同玩家已经能见面。拜访要能区分本人携带的物品、拜访期间看到的事情和对方的私人记录。 |

## 怎样检验角色档案与生活能否延续

按[已确认的角色档案规则](../maivalley-gameplay.md#7-角色档案与成长)，让主角照料菜园、把收成做成晚餐，再送一份给管理者。中途让玩家参与、Agent 断开，次日重开游戏，检查以下结果。

1. **发生过什么**。收成、食材消耗和交付各记一次。主角做了饭，管理者收到了食物。收到一份菜不会获得制作纪录或自动学会配方。
2. **谁能解释这顿饭**。两位角色各有自己的档案。手帐不会替管理者写“喜欢这道菜”，送礼也不会增加好感值。
3. **离线期间留下什么**。本地模拟连续做了几天饭，档案保持原样。Agent 回来能查到亲历事实，可自行决定以后少买菜，也可以不改档案。
4. **下次能否用到经验**。玩家或 Agent 写入“买菜前先看冰箱”，下次 Agent 能读到这条经验并查实际库存。修改这段话不会增减食材或改变已学配方。

## 复核记录

- [项目契约检查](../../tools/lint_valley_contracts.py) 启用 Godot 后 7/7 通过。
- Godot 4.7.2，在项目副本和临时存档中，以无头方式运行 M0–M9 的 15 套检查，1,663 项通过。角色校验另有 4 项通过。M5 的窗口尺寸检查产生 8 条锚点警告，断言均通过。命令见[验证矩阵](../README.md)。
- [居民 SDK](../../tools/verify_isle_m4_sdk.py) 11/11，[Agent 生活演示](../../tools/demo_ai_resident_life.py) 8/8。演示以岛民身份完成浇水、创作、摆放、赠送和重启验证。
- 早期路径使用 `--legacy-world --volatile-world --no-resident-gateway`。[钓鱼](../../godot/tools/fishing_check.gd) 112/112，[书与物品](../../godot/tools/book_item_check.gd) 68/68，[事实手帐](../../godot/tools/journal_facts_check.gd) 67/67。结果只适用于各自的运行路径。
- 对照实验使用临时脚本。主场景以 `--volatile-world --isle-skip-onboarding --no-resident-gateway` 启动，室外、帐篷内、返回室外各调用内核更新 50 次，每次 0.1 秒。物品实验使用独立目录、种子 `20260404`、模拟 UTC 秒 `1781488800`，直接调用网关执行函数。为对照同种鱼，玩家路径从已咬钩状态调用收竿逻辑。反向赠礼前将测试好感设为 50。无帐篷测试只在内存中移除帐篷后调用一致性校验。

---

## 早期原型复用实验（对比 `306f9b1` 与 `5a92550`）

2026-12-18 · 对比归档 `306f9b1` 和当前基线 `5a92550`。以下为复用实验与建议，正式版本仍使用 v8 存档。[已确认玩法](../maivalley-gameplay.md)和[主线现状](2026-12-18-prototype-audit.md)分别记录。

**最值得接回的是能保留生活经历的部分。** 同一件实物可以换主人、换位置，同一项活动可以换操作者。世界知道谁做了什么，玩家和 Agent 决定角色如何看待这件事。角色做了七天饭，可以积累制作经历，但本地模拟不能因此把她的兴趣改成烹饪。

原型顶层的 79 个 `valley_*.gd` 脚本在当前分支全部保留，65 个内容未变。其余 14 个涉及角色、物件、美术、网关等，其中部分已由当前版本继续发展。优先使用当前分支的实现，避免恢复整套旧场景和旧存档。

## 在当前游戏副本中验证过的部分

### 一把椅子从管理小屋到主角家

早期有两种购物方式。[普通商店](../../godot/scripts/valley_trade_service.gd#L97)付款后生成一件新品。[居民摊位](../../godot/scripts/valley_trade_service.gd#L397)交付陈列的原件，保留制作者和流转记录。后者更贴合现在的管理小屋。复购资格可参考[按购买者解锁的目录](../../godot/scripts/valley_shop_catalog.gd#L216)，从仓库取货和运输时间仍需按新设计实现。

在隔离的 Isle 工程副本中，将旧[物品账本](../../godot/scripts/valley_item_ledger.gd#L614)用于未售库存，以测试适配器把摊位扣款接到现有钱包，单独记录经营收款。成交后移除库存原件，将实例编号、作者、现任所有者和流转记录转入当前背包的元数据。全程使用 [IsleSession 的提交与回滚](../../godot/scripts/isle/core/isle_session.gd#L239)。

| 操作 | 实测结果 |
|---|---|
| 在当前版本生成 v8 测试档，直接注册新模块后读档 | 返回 `corrupt_missing_module` 并进入只读。现有存档对[模块完整性](../../godot/scripts/isle/core/isle_session.gd#L82)有要求。 |
| 仅在副本中加入 v8 → v9 实验迁移 | 原有 2,500 G 和背包保留，新增手帐为空。 |
| 购买一把 180 G 的椅子，在写盘前注入失败 | 金额、库存、背包、手帐一起回滚。原件仍在售，经营收款为零。 |
| 重试成功，再换请求编号购买同一把椅子 | 余额 2,320 G，经营收款 180 G。第二次购买被拒绝，未重复扣款。 |
| 用主线[室内摆放](../../godot/scripts/isle/facilities/isle_home.gd#L423)把椅子摆进帐篷，重开后重放原订单，再收回并重开 | 原订单返回已有结果。椅子仍是 `test_chair_01`，保留作者、胡桃木变体和制作、上架、成交三条记录。房间摆件编号与实物编号各自独立。 |

这条路径验证的是交易、室内摆放和持久化。购买由测试函数触发，尚需接入可点击的实际陈列、仓库与目录并发取货、库存上限、补货、运输和无空位时的交付。实验给单件家具附加元数据；[现有背包](../../godot/scripts/isle/player/isle_pockets.gd#L38)按完整元数据判断能否叠放，若给每个苹果都附上不同编号就无法成组。批量物品应采用[独立实例与分组展示](../../godot/scripts/valley_item_ledger.gd#L535)分离的思路。

### 一次钓获能留下哪些事实

将[主线收竿](../../godot/scripts/isle/activities/isle_fishing.gd#L618)返回的个体数据补入鱼种和实例编号，交给[旧图鉴](../../godot/scripts/valley_fish_encyclopedia.gd#L70)，同时写入[事实手帐](../../godot/scripts/valley_journal_ledger.gd#L322)，并调用[活动消耗](../../godot/scripts/valley_resident_needs.gd#L249)。从已咬钩状态开始，获得一条 497 毫米的鲤鱼。重开后，现有图鉴与旧图鉴各记一次，旧图鉴代表鱼编号与背包一致，主角能查到购买和钓获两条事实，未参与的岛民查不到，精力变化也保留了。

**正式接入建议保留一份捕获结果。** 让玩家、Agent、本地模拟都提交同一类完成事件，从中更新主线图鉴、角色个人纪录和手帐。保留主线的水域、时令、鱼影与咬钩判定，参考旧版的[交接](../../godot/scripts/valley_fishing_activity.gd#L297)和[实物关联](../../godot/scripts/valley_fishing_activity.gd#L428)。两套图鉴同时记数只用于核对。旧图鉴是全岛共享的，仍需区分个人首获与全岛纪录。

## 发现的冲突

| 实测或代码证据 | 接入要求 |
|---|---|
| [旧心愿判定](../../godot/scripts/valley_gameplay_runtime.gd#L3272)发现桌上已有热菜就完成心愿，[完成逻辑](../../godot/scripts/valley_gameplay_runtime.gd#L3212)先写手帐再尝试开餐。只提供菜品编号，旧模块就返回“在桌边开心地享用了刚端上的热菜”。 | 环境变化只能说明桌上有菜。实际取用成功后才记吃了什么。是否开心、喜欢这道菜或感谢对方，由玩家或 Agent 表达。 |
| 单独调用旧身体模块的 `cook` 效果 5 秒，饱腹度从 0.2 上升到 0.6，没有消耗任何食物。 | 只取饱腹、精力及按角色保存的方式。做饭不能代替吃饭。关闭期间仅结算已开始的睡眠恢复。 |
| 旧[直接出售](../../godot/scripts/valley_trade_service.gd#L289)检查保护标记。实测[摊位上架](../../godot/scripts/valley_trade_service.gd#L314)仍接受标有 `protected` 的鱼。 | 上架、出售、赠予、烹饪、收纳等入口按各自动作统一检查保护与玩家锁定，不能只在按钮上判断。 |
| [旧手帐](../../godot/scripts/valley_journal_ledger.gd#L467)第 161 条会挤掉首条，首条已收藏也一样。同秒读档并新增事实可产生重复编号。共同参与者的查询结果含另一人的批注字段。 | 长期成果与收藏独立于近期流水。使用可持久化的唯一编号。公开事实与私有想法分开，按参与范围提供给 Agent。不要直接把旧查询结果当作个人记忆。 |
| [旧换日](../../godot/scripts/valley_daily_cycle.gd#L217)有津贴与生活费，[旧运行时](../../godot/scripts/valley_gameplay_runtime.gd#L593)还会补发离线礼物。 | 沿用主线时钟和换日，不恢复关机经营、离线送礼或固定生活费。 |

## 其他原型能力如何取舍

下表依据代码和旧路径测试。只有上文两条路径在主线副本里做了组合实验。

| 方向 | 值得复用的行为 | 需要衔接的当前规则 |
|---|---|---|
| 本地自主生活 | [从现实条件中找候选活动](../../godot/scripts/valley_autonomous_life.gd#L2206)，读取已设定的习惯；[动作队列](../../godot/scripts/valley_action_scheduler.gd#L278)支持排队、插入和跳过依赖失败的动作。 | 保留 Isle 的控制权和寻路。玩家、Agent、本地只改变同一个角色的行动来源。管理者不接受玩家直控。角色更新与镜头所在房间分开。 |
| 阅读与创作 | [拿书、找座位、阅读、归还](../../godot/scripts/valley_autonomous_life.gd#L711)的连续动作可作为跨场景样例。进度跟着具体那本书，作品保留创作者。 | 取用当前场景的家具、座位和真实库存。主线已具备的程序化创作与外观工具继续使用。 |
| 烹饪与共餐 | [食材预留、暂停、续做](../../godot/scripts/valley_cooking_activity.gd#L296)和[按份取餐、座位与中途加入](../../godot/scripts/valley_shared_activity.gd#L133)。 | 接到主线配方与厨房，避免开始时预留、主线合成和完成时各扣一次。按实际吃到的份数改变身体状态。旧饮品温度不等同于新鲜度。 |
| 园艺与采集 | [自主播种前核对真实种子与权限](../../godot/scripts/valley_garden_service.gd#L347)、[范围采集计划](../../godot/scripts/valley_foraging_activity.gd#L402)。 | 主线地图、作物和花卉遗传继续负责生长。旧代码只帮助决定做什么，避免出现两份种植数据。 |
| 管理小屋、赠礼与借用 | [房间准入和物品使用分开](../../godot/scripts/valley_household_service.gd#L469)，[送出、借用、展示与归还](../../godot/scripts/valley_item_policy.gd#L316)。 | 能逛店不等于可以取走管理者私人物品。两人互赠都要转交实物，不能只结算好感和回礼。 |
| Agent 重连与拜访 | 主线网关已继承[居民事件游标](../../godot/scripts/valley_resident_gateway.gd#L544)。[家园包](../../godot/scripts/valley_home_package.gd#L320)可以参考资产去重、访客只读和缺失资源占位。 | 事件流只用于补看近期变化，个人纪录另存。家园包能展示他人住所，实时拜访还要处理身份、行动、携带物品和归还。 |

## 建议先验证的一段生活

让主角自己钓鱼，玩家帮忙收竿，Agent 接手后把这条鱼送给管理者。管理者可以把它留在鱼缸里。切换房间、断开 Agent，再重开游戏，应当仍能找到同一条鱼。主角拥有捕获纪录，管理者拥有收礼纪录，双方都不会被系统指定喜好或关系。这一段同时检验行动交接、单件身份、赠礼、个人手帐和[角色档案](../maivalley-gameplay.md#7-角色档案与成长)之间的分工。

## 验证范围

Godot 4.7.2，无头运行，使用工程副本和独立存档目录。旧路径使用 `--legacy-world --volatile-world --no-resident-gateway`。共 15 套、1,123 项断言通过，包含上次已跑的钓鱼、书和手帐。旧装修测试的虚拟渲染器打印了一次 `Parameter "material" is null.`，84 项逻辑断言通过，画面未据此验收。手帐测试中的 `invalid_journal` 是损坏存档拒载用例的预期警告。

| 旧路径测试 | 通过项 |
|---|---|
| 动作队列、阅读过程、书、事实手帐、居民心愿 | 85、60、68、67、26 |
| 物品归属、交易、装修、合住、家园包 | 94、74、84、60、21 |
| 钓鱼、烹饪、种植、世界时钟、世界规则 | 112、64、65、152、91 |

另做的主线副本实验共 18 项断言通过。初始种子为 `20260404`，模拟 UTC 秒为 `1781488800`。适配器、实验迁移和故障注入只在临时副本中运行，未变更正式存档协议。
