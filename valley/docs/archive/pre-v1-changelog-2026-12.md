# MaiValley 1.0 前中期审查流水、性能演进与关键提交归档（2026-12-20 至 2026-12-29）

> **归档说明**：本文保存 `valley` 主线在 2026-12-20 至 2026-12-29 期间的分轮审查退回修复记录、两阶段性能/分发优化过程表与逐提交演进流水（文中提及的 `58/64/67 套` 专项数、`6/6` 过渡门禁及后续已退役的化石等条目均为当时历史快照）。现行 1.0 系统规格与最新配表/测试基线见 [../phase_progress.md](../phase_progress.md) 与 [../../../.agents/skills/project-goals/SKILL.md](../../../.agents/skills/project-goals/SKILL.md)。

---

## 实时串门 V1–V4

客户端以 IsleHomeVisit 协调家园会话，IsleHomeSnapshot 发布白名单分片，IsleGuestScene 隔离临时地图，IsleHomeOps 负责主客事务。权限记忆、未决和回执复用 nook_miles；公告留言在 mailbox 内。协议和专项入口分别见 [wire](../../harbor-worker/README.md#homestead-wire-v1) 与 [验收矩阵](../../AGENTS.md#targeted-verification-matrix)。本地联调、三轮退回修复与源码审计收口均已通过，线上房间服 `/blobs/missing` 已就绪。

房主只比较可公开字段，复用未变的户外分区和资源。图案按 UTF-8 字节打包，每包最多 24,576 字节。发布前通过 `POST /blobs/missing` 每批核验最多 60 个哈希，只补传缺失内容，并发上限 4。上传与限流等待共用 45 秒期限。访客校验后按变化分区更新，单独刷新留言时保留场景。

2026-12-26 / 2026-12-27 · Godot 4.7.2 / 本地 Wrangler：

- 房间服 `npm run typecheck`、`npm test`（8 文件、79 项）通过。家园专项按会话、隐私、权限、交易与留言顺序分别通过 47、177、250、134 项。
- 2026-12-27 独立审查四轮闭环补验：首轮 8 项退回修复：① 分离潜海生态刷新日（房主临时时钟 `spawn_dk`）与访客个人结算日（`scene.original.clock` `personal_dk`），异地捕捞键加 `visit:<host_fp|room_id>:` 作用域前缀，杜绝跨时区提前清空或污染访客本岛 `diving.day_key`/`caught`/`otter_spawn_dk`；② `IsleHomeSnapshot.placement` 对海港赠礼派生公开 `meta.protected = true`（继续剥离 `harbor_gift`/`gift_from_*` 隐私字段），`IsleHomeOps._blocked` 与口袋放置前置统一拦截赠礼家具挪动/旋转/收起；③ 房间服 `home_snapshot.ts`/`room_do.ts` 与房主端 `isle_home_ops.gd` 全面补齐室内 `host_uid` 与户外 `host_pid` 向上反查整组锁定/占用/桌游/`dining_active` 校验，覆盖来源组与目标承载桌的 `place`/`move`/`rotate`/`stow`；④ 保持访客临时与原主岛 `write_fence == true` 不放开，向 `完全` 档开放 `IsleOutdoorDecorUi` 只读幽灵预览（含 `<=3.5` 格距离与桌组保护校验）并经 `home_visit.ops.request` 提交；⑤ 做客期房主跨 `05:00` 时仅推进临时场景 `clock.high_water_day_key` 并清理过期阴影，不动访客原档时钟；⑥ `IsleGuestScene.PERSONAL` 纳入 `otter_trade` 按个人时钟结算，进出串门统一 `diving.reset_runtime()` 并在返航后按主岛地貌恢复/隐藏海獭；⑦ 搭档小屋买衣、试衣间结账、单件与批量出售改为仅在 `commit_op` 成功且非 `rolled_back` 后记录 `facts["购物"]`；⑧ 潜海满包捕捞回滚补充明确 Toast 与拒绝音效并保留阴影。二轮实测 3 项边界修复：① `HomeView.footprints` 记录室内外家具占地，`RoomDO` 在 `home_op_req(place/move)` 转发前直接按目标坐标查承载桌组并拦截锁定或跨区活跃桌游，切区存在活跃桌局时即时推送 `table_list` 并刷新 `IsleOutdoorDecorUi` 预览；② `isle_kernel.gd` 严格限定仅在临时访客时钟安装后推进临时 `high_water_day_key`，`IsleHomeVisit.finish()` 在连接中未换图取消时补调本岛日结；③ 室内外装修幽灵节点释放前显式解绑全部覆写材质，消除 headless `Parameter "material" is null.` 报错。三轮复核 4 项收口：① `RoomDO` 向在线房主同步全房各区轻量 `home_active_tables`（仅含 `furn_uid`，零暗牌外泄）并在转发 `home_op_req` 时附带目标区权威 `active_table_uids`，同时 `RoomDO` 与房主端 `isle_home_ops.gd` 均升级为完整旋转占位矩形相交校验，阻断跨区用 `4×3` 大家具偏移锚点反向承托覆盖地面 `2×2` 活跃桌游盒；② `HOST_HOME` 迎客期间房主本地室内外装修（`place`/`move`/`rotate`/`stow`、上下文菜单与预览）统一复用整组活跃桌游与远端访客占座拦截，返回 `occupied`；③ `IsleInteriorDecorUi` 访客协同模式旋转步进锁定为 `90°`（并将选中既有件角度对齐至 `90°` 整数倍），与网络协议 1:1 对齐；④ `IsleInteriorDecorUi` 访客异步操作改为按 `req_id` 跟踪待处理态，彻底消除提交瞬间的本地同步误判失败，待终态 `home_op_ack` 到达后再清理选中/幽灵或反馈拒绝。四轮全链路旁路与体验收口（6 项）：① 室内整组与反向承托占用校验下沉至 `IsleHome.apply_interior_op`，`home_active_tables` / 桌局变动实时同步至 `home._runtime_occupied_uids`，`accept_room_draft` 与户外个人庭院草案 `Yards.review` 统一接入整组及目标矩形占用守卫（全冲突保留草案待用）；② `HOST_HOME` 迎客期房主外接 Agent 室内 `decorate`（`isle_agent_living.gd`）、户外庭院 `decorate`（`isle_yard_actions.gd`，含远端访客占格保护与 `upstairs` 校验）及室内 `serve` 全面接入整组与目标矩形保护；③ 快照与补丁导出未旋转基础宽高 `bw`/`bh`，`RoomDO` 对斜向 `45°` 长方家具转正为 `90°` 按精确 `(bw,bh)` 计算候选矩形（不再误用旧 `4×4` 包围盒），并改为仅清理新快照中已移除的 `home_table_rules` 消除快照滚动竞态；④ `IsleInteriorDecorUi` 访客在途请求期间冻结换选/拖拽/旋转/再提交并引入 `_guest_selection_gen` 防迟到回执误清或误抖后续新选家具；⑤ 室内右键菜单对使用中/受保护/无权限家具隐藏「收回」；⑥ `RoomDO.seatMatchesFurniture()` 补齐客户端真实户外家具座位前缀 `hb:<pid>:` 匹配。复验：`harbor-worker` `8/8`（`79/79`）、契约门禁 `7/7`、`isle_home_visit_{session,snapshot_privacy,permissions,commerce_bulletin}_check`（`47 / 177 / 250 / 134`）、`isle_personal_yard_co_build_check`（`32/32`）、`isle_agent_handoff_check`（`79/79`）、`isle_household_check`（`240/240`）、`isle_outdoor_landscaping_craft_check`（`65/65`）、`isle_ui_text_truncation_check`（`143/143`）、`isle_m3_economy_check`（`69/69`）、`isle_m5_ocean_check`（`118/118`）、`isle_save_system_check`（`102/102`）、`isle_house_renovation_check`（`123/123`）、`isle_nintendo_autonomy_check`（`162/162`）、`isle_maibot_companion_check`（`160/160`）、`isle_tabletop_ui_and_harbor_check`（`124/124`）、`isle_harbor_wave2b/phase5/phase6`（`177 / 256 / 150`）及三进程 `verify_home_visit_multiplayer_e2e.py`（21/21）全绿且 0 `SCRIPT ERROR` / 0 `ERROR:`。
- 2026-12-27 源码审计收口补验：协助/完全档访客持铁斧或金斧 `chop_wood` 统一以非砍伐斧头结算，连砍 4 下仅取满 3 份木材且绝不伐倒房主树木；补通 `VISIT_HOME` 海岛潜海的深海生物刷新、水面 `dive_bubble_count` 气泡着色器与非外岛潜水服提示（湖区家园继续禁潜），潜海捕获直入访客原档图鉴并记入 `home_visit.facts["潜海"]`；修复无名返航手帐末尾悬空标点；访客在搭档小屋买衣、试衣间结账及前厅出售均同步记录 `facts["购物"]` 且不污染临时 `villagers`；前厅收银台/对话与账本对访客隐藏仅限房主的「订购目录 / 进货簿」页签，单页签模式通过 `1320×828`、`540×360`、`440×276` 零截断与零越界检查（`isle_ui_text_truncation_check` `143/143`、`isle_m5_ocean_check` `118/118`、`isle_household_check` `240/240`、`test_ws_relay_and_sdk.py` `30/30`、契约门禁 `7/7` 及三进程 `verify_home_visit_multiplayer_e2e.py` 全通过）；重打 `MaiValley-Agent.zip` 并核验包内 `mai_valley_resident_sdk.py` 与 `mai_valley_mcp.py` 均含 `bulletin_notes` / `home_visit`。
- 第二轮退回补验：真实 Godot Web 导出与隔离 Chrome IndexedDB，注入同步延迟及失败，关页重开检查预扣、入包、扣架和重放。Web 探针只记录待发网络帧，真实房间服另跑多人联机。主客限玩盒赠礼覆盖领取、收回、旁观隔离、关岛退还及公开源哈希 404。两房 80 次留言加 1 笔交易验证只保存终态、读档可重放、已结房间单独回收。
- 第三轮退回补验：送方托管、领方预留各自在原档提交后、发包前强杀；闭岛后两次重启，已领不退、未送达只退一次，预留、未确认账和路由归零。房服按认证身份封存未到服 ID 并拒绝迟到包；重载先注册已验证桌游盒，再导入口袋。Web 在写入 IndexedDB 后截停发包回调并关页，重开核账。
- 一个房主与两个访客实测：公开分块、场上与主客口袋限玩盒的规则隔离（原哈希 HTTP 404）、旁观、私室降权、整桌联动锁、采收与留言、同件孤品只扣一笔且只入包一次、丢回执重连、快照回显丢失和晚到开桌、买衣卖货、房主续接、关岛对账、原图恢复、新房权限记忆与请离。
- 独立审查退回后的补验：赠礼和零售价材料在口袋、仓库读回后不可用于可返材施工；整桌操作逐件检查锁、保护、座位和对局；房间服与房主按同步的手持物复核工具。清单以房间服回显为准，限流或超时后退避重试，已售编号覆盖滞后的库存快照。另用两位房主和一个买家，首房交易悬挂、次房批准但未核销时强杀隔离买家进程；两次从原存档启动，首房预扣保留，次房只发一件。
- 岛建 A–D 与 432 组地图矩阵、海港五专项、桌游三专项通过。另跑海港联机 65 项（含 Wave 2B 在线 156 项）及桌游联机 37 项。契约门禁 7/7、`build_all.sh --full` 通过并重打角色接入包；联机脚本不包含在构建脚本中。
- Metal Forward+ 三实例视频检查航站、做客、护照、进屋、公告、商店与返航。航站和公告栏另在 Forward+、GL Compatibility 下检查 1320×828、540×360、440×276；最窄档保留目的地和按钮，避免航线标签覆盖暗号栏。


---

## 2026-12-26 两轮运行性能、内存与网页预压缩分片基线记录

### 2026-12-26 早期性能与分片缓存基线

继 2026-12-20 跨端渲染与显存压缩后，2026-12-26 落地两轮运行性能、内存与网页缓存优化。下表保留当时的实现与测量结果。

| 优化项 | 核心实现 | 实测结果与回归 |
| --- | --- | --- |
| **1. 切档会话内存泄漏修复** | `IsleKernel.shutdown_kernel()` 在最终刷盘后解绑 `nook_miles.bind_session(null)` 断开 `IsleSession` 强引用环 | 6 轮家园→选档→读档残留旧会话/旧地图 **`12 → 0`**，静态内存增量 `+12.09 → +0.022 MiB`（`isle_save_system_check.gd` `6.2d` `77/77`） |
| **2. 地形前瞻预生成** | `IsleTerrainChunks.step_predictive_pregen()` 按镜头移动方向前看 `15m` 每帧最多预建 1 块，带重块冷却、瞬移/换季/跨图失效并完整保留离屏碰撞与 Agent `look` 取景 | 6 次跨区同步补块 **`33 → 0`**，420 帧固定路线最慢帧 `279/300 ms → 66/64 ms`（`isle_terrain_pregen_check.gd` `43/43`） |
| **3. 桌游布局增量打包 + 只读就绪** | `IsleTabletopSchema.pack_box_to_bundles()` 逐项累加紧凑 JSON 字节消除 $O(n^2)$ 序列化；`IsleTabletopStarter.is_tidebridge_starter_ready()` 消除 `observe()` 重复深拷贝 | 《潮桥湾》198 件冷打包 **`~200 → 12.09 ms`**，热就绪检查 **`0.0002 ms`**，逐字节等价（`isle_tabletop_core_check.gd` `106/106`） |
| **4. 按最终季节一次性初始化物件** | `IsleKernel._resolve_visual_season_state()` + `IsleWorldProps.set_season_state()` 覆盖南北半球、樱花期、选档/新建预览与海港外岛返航 | 冬季冷启首帧 **`148.0 → 81.1 ms`（-45.2%，`rebuilds=0`）**，热切换 **`84.7 → 7.7 ms`（-90.9%）**（`isle_season_init_and_tree_prewarm_check.gd` `33/33`） |
| **5. 椰树/树根共享预算分帧预热** | `IsleWorldProps.step_predictive_tree_mesh_prewarm()` 复用 `IsleTree3D`/`IslePlant3D._mesh_cache`，与地形前瞻 0 同帧叠加、重块冷却让路、湖区零椰树预热 | Metal `Forward+` 420 帧 ABBA：**`>50 ms` 帧数 `1 → 0`（清零）**，最慢帧 **`58.25 → 36.63 ms`**，跨区 5/5 命中（`isle_season_init_and_tree_prewarm_check.gd` `33/33`） |
| **6. 植被候选格提前筛选** | `IsleWorldProps.collect_acre_ambient_flora()` 在读取地形/占用前前置确定性哈希筛选 | 42 区块采集耗时海岛 **`-58.2%`**、湖区 **`-58.3%`**，1,344 区块清除前后 100% 等价（`isle_flora_and_save_cache_check.gd` `35/35`） |
| **7. 选档页单次打开摘要复用** | `IsleSaveManagerModal` 接收启动预读摘要并按打开代次缓存，关窗/保存/新建/切槽/删档/恢复/导入导出/刷新立即失效 | 启动进选档磁盘校验 **`2 轮 → 1 轮`**，0 脏缓存（`isle_flora_and_save_cache_check.gd` `35/35`） |
| **8. Web 内容指纹分片、v3 gzip-9 预压缩与定制模板回退** | `build_web_pages.py`（补齐 `include_filter="*.mid,*.fstep"`）+ `shell.html` 输出确定性 gzip-9 `.gzp` 载荷（`DecompressionStream('gzip')` 直喂 `WebAssembly.instantiateStreaming`，`/chunks/*` 1 年 `immutable`，清单 `no-cache`，两代保留，兼容 v1/v2），自动优先复用定制精简模板并优雅回退官方 4.7.2 | 根治 Cloudflare 不对 `application/octet-stream` 自动压缩导致的裸传：首次下载预计 **`~59 → ~25 MiB`（-57%）**、仅改 `.pck` 时 `.wasm` 100% 复用（`test_web_pages_chunk_cache.py` + `isle_web_runtime_check.gd` `110/110`） |
| **9. 湖区与海港边界林木三区分区合批** | `IsleWorldProps._build_boundary_horizon_framing()` 按 `west`/`north`/`east` 三区拆分边界树与树根并写入紧密 `custom_aabb`，严格复用原有 `ArrayMesh` 与材质（`instance uniform == 0`） | Metal `Forward+` 湖区默认机位图元 **`303.4 万 → 7.97 万（-97.4%）`** / DC `-60`，海港广场 **`-96.7%`**，1,789 实例 100% 守恒（`isle_lake_horizon_culling_check.gd` `393/393`） |
| **10. 启动脚本预热收敛（157 → 10 → 7 模块）与冷启排查** | `IsleBootWarmup.LEAF_POST_ORDER` 于 12-26 收敛至 10 个模块、12-27 进一步收敛至 **7** 个核心架构模块（Web `WEB_FRAME_ORDER` 分帧检查 `13` 个独立候选）；三向隔离实测定位首次安装 14s 冷启 99% 来自 Apple Metal 首次生成系统 GPU 缓存（二次启动降至 `100.8 ms`） | Metal `Forward+` `prewarm+kernel` **`-801 ms`（-18.1%）**、`FIRST_DRAW` **`-707 ms`（-11.1%）**、峰值物理内存 **`-46.8 MiB`**（`isle_boot_warmup_check.gd` `21/21`） |
| **11. 15 组脚步声无损 `.fstep` 压缩与懒解码** | `pack_footsteps_zstd.py` + `ValleyToyboxSfx`：按片段独立 16-bit 差分 + 高低字节平面分离 + Zstd-19 压缩，按单步懒解码 + 有界缓存（Web 零线程） | 15 银行 224 片段 **`4.179 → 2.234 MiB`（-46.54%，省 `1.945 MiB`）**，15/15 SHA-256 逐字节无损，Web 单线程冷首步 **`0.31–0.74 ms`**（`isle_ambient_soundscape_check.gd` `160/160`） |
| **12. 定制精简 Godot 模板与 GitHub Releases 桌面多架构发版** | `valley/tools/godot_templates/custom.py` + `.github/workflows/build-custom-godot-templates.yml`（裁剪全仓 0 引用模块）+ `build_macos_app.py`（`lipo -thin arm64` `162 → 79 MiB`）+ `build_desktop_release.py` + `.github/workflows/release-desktop.yml`（含独立 `.pck` 增量包与 `release-manifest.json`，直发 GitHub Releases，不用 R2） | macOS `arm64` 执行体瘦身 **-51%**，定制模板与 `.pck` 独立更新通道就绪（`test_build_macos_app.py` + `test_build_desktop_release.py` 全绿） |
| **13. 开档 3D 舞台复用、右下角小地图等比修复与小修收口** | `IsleOnboardingUi` Step 0/1/4 复用 `IsleVoxelFittingStage` 实时 3D 舞台与双人同台；`IsleHud` 右下角小地图严格保持 `112:96` 纵横比；移除搭档残留「操作指南」；修复 `isle_perf_smoke_check.gd` 昆虫数断言（30→38） | Metal `Forward+` 6 幕截屏 0 纯黑 0 溢出，`isle_onboarding_3d_preview_check` `62/62`、`isle_hud_phone_dblclick_r34_check` `42/42`、`isle_mv03_camera_follow_check` `76/76`、`isle_perf_smoke_check` `22/22` |
| **14. 网页加载器、引擎启动铭牌/图标与全仓千禧像素 UI 统一** | 新增 `valley/tools/bake_brand_ui_assets.py` 烘焙 `assets/ui/maivalley_icon.png`、根目录 `icon.svg`、`assets/ui/maivalley_boot_splash.png` 及内嵌于 `valley/web/shell.html` 的 `MaiValleyPixel` WOFF1 像素字体子集；`project.godot` 绑定像素图标与 `#EDE4D3` 启动页/默认清屏色；`shell.html` 重制为千禧像素硬件加载台 + 原生 `<progress>` 分段格进度条 + `.mvsave.json` 硬件拖拽卡 + `main_valley_v3.gd` 双帧后 `window._mvNotifyFirstFrame()` 无缝交接；`main_valley_v3.gd` 顶层提示窗升级 `_MillenniumNoticeOverlay`；清零 `isle_tabletop_modal.gd` / `isle_harbor_overlay.gd` / `isle_design_modal.gd` 残留 `StyleBoxFlat` 并补齐桌游室顶栏凹槽/散热格栅与单一珊瑚主按钮规范 | `ego-browser` Chromium 实机验证 `MaiValleyPixel` 加载成功、零截断零报错，Metal `Forward+` 全幕截屏 `pure_black_px == 0`、`StyleBoxFlat.new() == 0`（`test_web_pages_chunk_cache.py` + `lint_valley_contracts.py --with-godot` 7/7 全绿） |

## 性能与跨端渲染基准摘要（2026-12-20 实测）

完整过程与方法见归档 [maivalley-v1-roadmap-and-architecture.md](maivalley-v1-roadmap-and-architecture.md)：

| 指标 | 优化前 | 优化后 |
| --- | --- | --- |
| `gl_compatibility` vs `forward_plus` 逐像素误差 | 双重伽马过曝 + UBO 溢出 | `MAE = 2.38 / 255`（P95 `3.00`），`instance uniform = 0` |
| 跨图 51 格 A* 寻路 / 不可达剪枝 | `36.30 ms` / `~420 ms` | `0.31 ms`（116.8×）/ `15.7 µs` |
| 空闲帧 HUD 重绘（200 帧） | 200 次 | 0 次 |
| 3D 体素角色 `MeshInstance3D` | 378 | 86（4.40×） |
| 稳态户外净显存（GLES3） | `+100.7 MB` | `+7.2 MB`（14.0×） |
| 主场景加载 / 稳态户外净静态内存 | `+180.9 MB` / `+292.2 MB` | `+16.5 MB`（11.0×）/ `+93.0 MB`（3.14×） |
| 启动期离屏烘焙节点 / 预挂载模态树 | `4,427` / `34` | `0` / `0`（全按需懒加载） |

## 近期关键提交（`c65c4e6`–2026-12-26）

| 提交 | 变更摘要 |
| --- | --- |
| `c65c4e6` | 清零 2026-12-20 TODO 审计：总灯 commit-first、3 槽满返回 `slots_full` 与 `homestead_*` 迁移、Web 照片导出守卫、删除 4 个废弃弹窗与 `character_validator.gd`、移除 `M3` 门禁（`lint` 变为 `6/6`）、清理弹弓残余定义与测试。 |
| `591dc28` | 住民护照重做为双生态皮面册 + 实时 3D 体素证件照 + 双列称号直选，新增 `isle_passport_booklet_check.gd`。 |
| `0e249c0` | 离线微剧场（11 套微动作、好奇视线、雨伞/夜灯自动切换、多房间爱好发现）与双人共居（长椅共坐、挥手、门廊茶歇、店内微动作），新增 `isle_nintendo_autonomy_check.gd`。 |
| `d3ce23c` | 触控板双指纵向滚动支持（继 `aa4a081` 捏合缩放后覆盖相机与 6 个弹窗）。 |
| `be29ebc` | 统一左上角 HUD 按钮与体力条高度，消除跨尺寸垂直错位。 |
| `d9ea560` | 铺路无缝贴合石堤、广场、码头、海滩与引道。 |
| `37f1acb` | 扩展离线生活：`isle_personality_quirks.gd` 只读气质衍生、看镜头第四面墙互动、登门拜访与双人小游戏。 |
| `e2920d2` | 35 个互质零接缝空间自然音景（`bake_nature_audio.py`）、室内窗帘/炉火声学与失焦白噪音伴随模式，新增 `isle_ambient_soundscape_check.gd`。 |
| `7cbc0bf` | 重建 DIY 工作台 3D 模型（木工台钳、洞洞板工具与蓝图）。 |
| `45bd2b7` | 开启角色间碰撞、强制手持对应工具、新增铲子直接挖除岩石（`break_rock`）、下线工作台改色页签。 |
| `4831129` | 修复改建弹窗解析错误、收束帐篷信箱与花盆、新增自定义 ABD 存取款并精简掌机提示。 |
| `6eab947` | 所有储物家具开启储物（帐篷 40 格）并实行搭档单身唯一存在 24h 作息。 |
| `dabf8ad` | 仓库与冰箱容量改为按占用格数而非堆叠数量计数。 |
| `5c491d0` | 新增 `ValleyMidiSequencer` 与 `sunlight_through_the_pines.mid`，按稀疏节奏播放 `SWAR` 背景音乐。 |
| `6a45263` | 统一 `4px` 基准间距系统（`SP_4`–`SP_48`）与 EPD 界面布局节奏。 |
| `ed75af9` | 13 材质相位锁定左右脚脚步声、雨天水膜与花丛拂叶叠加。 |
| `9045cba` | 优化无 Agent 常驻自主生活、接地气日常目标与静候期微动作。 |
| `0fa19df` | 五层语义寻路、室内外拉绳平滑、Pure-Pursuit 与窄桥礼让，新增 `isle_nintendo_pathfinding_check.gd`。 |
| `54aa2f3` | 全栈无损修复与加固：WebGL2 着色器 NaN/LUT、触屏防误触、双视口焦点守卫、撤销栈、空闲重绘节流及 WS 中继/SDK/MCP/网关安全上限。 |
| `26a8252` | 搭档小屋扩至 `186` SKU（`160` 仓容、`24` 色花种、12 张黑胶四声部 `.mid` 与 `step_16_pulsed`/2800Hz 过门低通）、湖区漂流瓶南岸回退、搭档辨认化石与 24 化石 3D 摆放、`IsleDialogueBox` 可滚动窗口。 |
| `a8b650b`–`d991c74` | 自由木雕演进：`a8b650b` 参数化初版 → `ef15570` 三工位草案 → `f2b7208` 重建为全屏 3D 体素自由木雕工坊（5 种形状、3D DDA、4 种功能魂核、72 图元、`IsleUgcRegistry`）→ `d991c74` 修复 `KeycapState` 点击响应。 |
| `a3c6bc1` / `7e03f84` | 穿搭三端分工（衣柜 `IsleTailorModal` + `IsleVoxelFittingStage`、梳妆台 `ValleyCharacterStudio`、图案工坊 `IsleDesignModal`），开档赠送衣柜/梳妆台配方（`recipes_diy` 55），拆分双件套裙装（`clothing_m5` 89/63，小屋 `191` SKU）并重建 `clothes` 区 14 实体 3D 展位。 |
| `1ff0997` | 生活印记存折 v3（`6/25/19`、3 笺/日、+100 尾章、14 项专属兑换与 `里数`/`里程+`/`里程兑换` 禁用门禁）、纯单页 ABD 终端（`0.05%`）与 1 键番茄专注（`15/25/45`m）。 |
| `fc14179` | 住宅改建「外观」页新增屋顶镶边色（`exterior.roof_alt_color`，7 色块），覆及全部 7 种屋顶与侧翼屋脊。 |
| `1d1964c` | 环境 BGM 调度重做并移除 `starlight_over_quiet_water.mid`（留 3 首环境 `.mid`）、15 个 CC0 WAV 脚步/游泳音色库、字体与许可证更新、提交 `is_boundary_ridge` 与未自动加载的 `dev_presets/`。 |
| `0d65dda` | 下线住宅评鉴与 1–5★ 评分（保留存档兼容壳与自然解锁条件），落地蓝图 v2 宽敞微缩房间（`fp_3x3`–`fp_5x4`，统一 `camera_zoom: 1.0`）。 |
| `bf8a557` | 新增 `ValleyPetState`/`ValleyPetPresenter`/`ValleyResidentActor` 陪伴姿态与泪滴（已接 `ValleyPocketHud`）、`ValleyDesktopCaps` 及 `desktop_pet_check.gd`。 |
| `874c616`–`477e7956` | PR #3 Legacy V2 291 文件清理与 `7/7` 契约门禁（`M1..M8`）、官方同局桌宠模式与 MaiBot 伴随、r33 17 项修复含 `MV-03`、公共海港 Phase 1–6 全量落地、31 新服饰 + 23 新发型 + 开发选项「全服饰选搭（开发）」及 Godot 4.7.2 WebGL2 / Cloudflare Pages 自动分片构建闭环。 |
| `eafbc62e` | 重制 35 个环境 Ogg 音景与平滑阵风包络、新增 41 条 PCM16 WAV 世界拟音与 UI 音效（`assets/interactions/`）；回调定稿版 `IsleMotion` 动效体系（保留掌机翻盖、工具轮盘、表情轮盘、施工工具栏鲜明动效与虹膜切房，其余像素锁整克制、`Tween.EASE_IN == 0`、零空闲重绘、`reduced_motion` 降级）。 |
| `1a479916` / `e0ba0a66` / `de1b7931` / `8704ac42` / `d2e0fd7d` / `13f5d10d` | r34 15 项体验/性能/生态改造与视觉收口：轻快模式静止 60 FPS 与后台 30 FPS / 桌宠 `Engine.max_fps` 卫生、全量按钮零截断、左上 HUD 重构与 16 应用掌机（专注移入第 2 页、纯心形状态键+顶层浮签、同宽近身胶囊重绘修复、底栏居中聊天）、快速双击（400ms/24px）、生活印记文案与日任务标题精简（删「心仪兑换签」）、`IsleScrollbarDrag` 接入 5 处列表、未接 Agent 静默、删「设为观赏」与收紧自动农耕、口袋拖出面板丢弃/海港赠礼、持铲先清采集草花再挖坑、干/湿土视觉与雨天自动浇水、退役梯子；新增 3 套 r34 回归检查（全仓 `isle_*_check.gd` 达 58 套）。 |
| `38a17bcc` | 同步现行项目文档至 `13f5d10d`（r34、音频/动效与海港 Phase 1–6）。 |
| `1fa159d2`–`4d50864d`（合流 `e672f8d9`） | **UGC 棋牌桌游系统全栈实现与独立顾问终审放行 + 两轮共 8 项性能/内存/Web 指纹分片缓存优化**：新增 `scripts/isle/tabletop/` 5 模块、独立懒加载 `IsleTabletopModal`、内置《潮桥湾》双玩法示范盒、Harbor Worker `tabletop_engine.ts` + SQLite `harbor_tables` 与跨端 6 组黄金回放一致性、Agent 共享动词 `tabletop`（16 `op` + 1.2s 优先唤醒 + MCP 通知保留）、持久待恢复赠礼与二创直系父版 Blob 全生命周期、`verify_tabletop_harbor_e2e.py`（37/37）；同步合入切档会话泄漏修复（`4f74289b`）、地形前瞻预生成（`85ed8681`）、植被前置筛与选档单次缓存（`b906952c`）、Web 内容指纹分片与两代缓存（`6b9b6fab`）、桌游增量打包与只读就绪（`4bb41362`）及最终季节初载 + 椰树/树根共享预算预热（`1a0b025f`），全仓 `isle_*_check.gd` 扩至 64 套。 |
| `1a4f7a53`–`98dfec0e` | **第一/二梯队分发优化 + 后续性能与体验收口**：移除搭档残留「操作指南」、修复 `isle_perf_smoke_check`（22/22）、新增 `build_macos_app.py`（`arm64`/`universal` 拆包）；湖区与海港边界林木三区分区合批（图元 `-97.4%` / `-96.7%`）；启动预热收敛至 10 模块（`FIRST_DRAW` `-707 ms`、峰值 `-46.8 MiB`）与首次冷启 Metal 缓存定位；15 组脚步声无损压缩为 `.fstep`（`4.179 → 2.234 MiB`，冷首步 `< 0.75 ms`）；Web v3 预压缩 gzip-9 `.gzp` + `DecompressionStream('gzip')` + `include_filter="*.mid,*.fstep"` + 定制精简 Godot 4.7.2 模板与 GitHub Releases 多架构/`.pck` 发版流水线；开档选人界面 Step 0/1/4 复用 `IsleVoxelFittingStage` 3D 舞台并修复右下角小地图 `112:96` 等比显示；全仓 `isle_*_check.gd` 达 **67 套**。 |
