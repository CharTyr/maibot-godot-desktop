# Mai Valley 文档索引

## 设计与拆解文档

- [基础玩法设计记录](gameplay-foundation.md)：核心定位、10 大基础能力底座、物品/需求/Agent 接入/时间天气/经济/生活玩法/创作/岛建/手帐的长期设计共识，以及对照当前工程的落地状态。
- [第一阶段开发拆解](gameplay-phase-1.md)：Tasks 1–8「桌面陪伴 + 阅读闭环 + Agent 交接」原始拆解与通过条件（已全部落地并纳入回归门禁）。
- [工程准则与门禁约定](../AGENTS.md)：面向 AI 与开发者的核心红线与契约门禁命令。

## 核心子系统速查（`valley/godot/scripts/`）

| 领域 | 关键脚本 / 资产 | 职责 |
|---|---|---|
| **世界、时间与持久化** | `valley_world_session.gd`, `valley_world_store.gd`, `valley_world_clock.gd`, `valley_weather_model.gd`, `valley_daily_cycle.gd`, `valley_lighting_preview.gd` | 原子 `commit_gameplay_op` 事务回滚、FORMAT_VERSION=2 存档校验、1:1 现实时钟与防回拨、05:00 换日、确定性天气/奇观与纯视觉光线预览 |
| **登岛、布局与成长** | `valley_island_layouts.gd`, `valley_onboarding_state.gd`, `valley_onboarding_flow.gd`, `valley_island_milestones.gd`, `starter_world/01_starter_island.json`, `02_starter_cottage.json`, `03_starter_tent.json` | 4 套荒岛格局与选址校验、4 阶段露营登岛引导、10 项「岛上小事」与 800 币帐篷原地升级晴窗小屋 |
| **动作调度与自模拟** | `valley_action_scheduler.gd`, `valley_navigation_service.gd`, `valley_autonomous_life.gd`, `valley_resident_needs.gd`, `valley_resident_actor.gd` | 4 级优先级调度、跨门寻路与桥面/坡道通行、自主阅读与舒适度世界气泡、轻触不打断与进屋随行 |
| **物品、经济与商店** | `valley_item_ledger.gd`, `valley_item_policy.gd`, `valley_economy.gd`, `valley_shop_catalog.gd`, `valley_trade_service.gd`, `valley_shop_modal.gd`, `assets/gameplay/shop_catalog.json` | 统一 `item_id` 实物账本（8 种位置与 `<=3` 层容器）、独立钱包、5 分类杂货摊、唯一工具防误购与再购目录 |
| **生活玩法循环** | `valley_gameplay_runtime.gd`, `valley_world_gameplay_visuals.gd`, `valley_fishing_activity.gd`, `valley_fish_generator.gd`, `valley_fish_encyclopedia.gd`, `valley_foraging_activity.gd`, `valley_garden_service.gd`, `valley_cooking_activity.gd`, `valley_shared_activity.gd`, `valley_household_service.gd` | 工具前置校验、6 拍垂钓/池塘放养/共享图鉴、落果采集、菜地生长、篝火/灶台烹饪、冷菜复热与餐桌围坐共餐 |
| **消费级 UI 与装修台** | `valley_pocket_hud.gd`, `valley_pocket_hud_views.gd`, `valley_pocket_ui_theme.gd`, `valley_command_input.gd`, `valley_backpack_grid_view.gd`, `valley_owned_decor.gd`, `summerhouse_workbench.gd`, `valley_cooking_modal.gd`, `valley_encyclopedia_modal.gd`, `valley_settings_modal.gd` | 1× 整数像素消费级 HUD、`540×360` 桌面小窗自动淡隐与全弹窗适配、小岛行囊 5×4 真实 3D 模型缩略图、暖浅色自有物品装修台与 Shift 队列世界标点 |
| **HD-2D 渲染与自然声景** | `shaders/outline_post.gdshader`, `shaders/meadow_grass.gdshader`, `shaders/nature.gdshaderinc`, `valley_nature.gd`, `valley_toybox_sfx.gd` | 442×278 融合 HD-2D 像素管线、256×256 风浪草海 LUT、`quality/turbo` 双画质模式、独立 `Ambience`（暖低通轻混响白噪音）与 `SFX` 总线 |
| **居民 Agent 协议与手帐** | `valley_resident_gateway.gd`, `valley_resident_events.gd`, `valley_private_chat_store.gd`, `valley_journal_ledger.gd`, `valley/tools/mai_valley_resident_sdk.py` | 14 项隔离居民协议（令牌认证、租约心跳、`epoch`/`request_id` 防重放）、私聊隔离与合并式客观事实手帐 |

## 自动化验证矩阵

- **契约门禁**：`valley/tools/lint_valley_contracts.py --with-godot`（M1 纯黑像素底线、M2 像素视口字体、M3 角色表、M4 目录/能力/RPC/SDK 对齐、M5 GDScript 编译与 `.gd.uid`、M6 消费级 UI 文案与禁键帽、M7 场景拓扑预算）
- **核心 Godot 回归**（`valley/godot/tools/`，需加 `-- --volatile-world`）：
  - 启动与交互：`formal_start_check.gd`、`onboarding_camping_check.gd`（加 `--force-onboarding`）、`camping_upgrade_check.gd`、`resident_touch_check.gd`、`pocket_hud_check.gd`、`consumer_ux_check.gd`、`action_queue_check.gd`
  - 物品与生活循环：`book_item_check.gd`、`item_ownership_check.gd`、`economy_check.gd`、`reading_cycle_check.gd`、`journal_facts_check.gd`、`fishing_check.gd`、`garden_check.gd`、`cooking_check.gd`、`cohabitation_check.gd`、`owned_decor_check.gd`、`gameplay_loops_3d_check.gd`
  - 世界、物理与视听：`world_clock_check.gd`、`world_store_check.gd`、`world_session_check.gd`、`lighting_preview_check.gd`、`nature_check.gd`（加 `--dev-scene=0`）、`r31_1_check.gd` / `r31_2_check.gd` / `r32_phase1_check.gd`（加 `--fixed-fps 60`）、`character_maker_check.gd`
  - Metal Forward+ 实机渲染：`outline_check.gd`、`occlusion_check.gd`、`render_stability_check.gd`、`r32_phase2_check.gd`
- **跨进程 Python 套件**（`valley/tools/`，设置 `GODOT_BIN`）：`verify_sdk_contract.py`、`verify_r32_phase1_suite.py`、`verify_resident_protocol.py`、`verify_world_session.py`、`verify_gameplay_loop.py`
