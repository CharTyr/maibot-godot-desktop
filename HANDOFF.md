# MaiValley 网页端全链路性能优化 — 会话交接单（HANDOFF）

> 上一会话：[网页端全链路性能优化](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/0854e8cd-25db-4f38-b66a-e0aa9701f706)（已并入原启动线 [Windows 网页端千禧终端卡死](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/9c776494-4bcc-4925-ba5c-724e806fe9e7)）  
> 总控线程：[MaiValley 总控](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/0b6a5036-e449-45c9-833b-809f311e4beb)（`0b6a5036-e449-45c9-833b-809f311e4beb`）  
> 分支与基线：`main`，最新代码提交至 `8c24f35c`（已通过总控复审与真实 Web 导出验收，并与 `origin` / `upstream` 同步，工作区干净）

---

## 1. 当前总目标与验收标准

- **总目标**：在游戏全部内容、功能、画面效果、分辨率、光影质量、动画帧率、音效品质、可见加载进度、不可点击跳过的千禧终端开场以及角色自主行为**完全无损**的前提下，全链路极致降低 MaiValley 网页端（启动、编译、着色器、运行期 CPU/GPU、内存与显存、跨场景卡顿、长期挂机负载）的硬件开销，让低配置电脑（含 Windows 集显 / Edge & Chrome）也能流畅运行且长挂低负担。
- **验收标准**：
  1. 每轮优化均以真实官方 Godot 4.7.2 release Web 导出做同场景前后对照，记录启动阶段耗时、最长主线程阻塞、WebGL 提交 FPS / `1% Low` / `p95` / `p99` / `max`、Renderer & GPU 进程 CPU 与 RSS、WASM 堆容量、每帧 draw call，并明确区分 Mac 模拟限速与 Windows 实机。
  2. 画面、音频与玩法 100% 无损等价（逐字节 PCM / 贴图 / 行为回归验证），不通过降质、删功能、锁低帧率或把启动开销转嫁到首次操作来美化数据。
  3. 每次本地提交前必须通过 `python3 tools/lint_valley_contracts.py --with-godot`（7/7 PASS）及对应专项回归，只提交本线文件，绝不 `git push`，阶段性通过 `t3_thread_send` 向总控 `0b6a5036-e449-45c9-833b-809f311e4beb` 回报。

---

## 2. 已完成改动清单

### 2.1 已落盘提交（`main`）

1. **`3741c642`** — `修复 Web 入住基准并分测默认开场、选档、1% Low 和进程负载`
   - `tools/benchmark_web.js`：分离 rAF 与默认帧缓冲 WebGL2 提交时间线，统计 `1% Low` 与绘制次数。
   - `tools/benchmark_web.py`：新增 `renderer_pid`、`rss_mib`、`renderer_rss`、`ProcessProbe`、`stroll_choice_visible`、`measure`、`outdoors`；修复新版入住流程和搭档散步邀请弹窗适配，支持 `--play-cpu-rate`、`--profile`、`--seed`、`--title-only`。
   - `tools/test_benchmark_web.py`：补充对应单元测试。
2. **`e0d417ca`** — `复用通行格查询，直行畅通时跳过脱困探测`
   - `godot/scripts/isle/player/isle_motor.gd`：`_resolve_tile_safe_move` 先走目标格畅通直行快路径，畅通时跳过起点脱困探测；`_is_point_walkable_from` 复用中心格，跳过落在同格的半径探针。
   - `godot/scripts/isle/world/isle_tile_map.gd`：`is_plaza_landmark_cell`、`is_boundary_ridge` 提前短路；`get_walkable_land` 单次计算格索引复用桥梁/阻塞/屋顶/体素层查询。
3. **`bd96c78f`** — `扩展 Web 默认开场启动基准：补齐停稳打点、着色器链接耗时与全程限速`
   - `godot/scripts/main_valley_v3.gd`：`_start_with_selector` 监听 `title_screen.boot_settled`（若已 `STAGE_SETTLED` 则立即打点），补出 `mv:title_settled` 标记。
   - `tools/benchmark_web.js`：记录带时间戳的 `tasks`（longtask）、无额外 flush 拦截 `WebGL2RenderingContext.prototype.getProgramParameter(..., LINK_STATUS)` 的 `linkWait`，以及 `webglcontextlost` 状态 `contextLost`。
   - `tools/benchmark_web.py`：新增 `title_timing(page, enter)`（等待 `mv:preview_ready` + `mv:title_settled`，采集 Renderer/GPU 进程 RSS、WASM 堆容量、前 10 长任务、着色器链接同步等待，并在暖启动后按 `Enter` 测 `enter_to_slot_ms` 与 `enter_max_task_ms`）；新增 `--cpu-rate` 全程限速参数（与 `--play-cpu-rate` 互斥）。
   - `tools/test_benchmark_web.py`：新增 `test_title_includes_post_mount_block_and_separates_slot_opening` 等用例（共 16 项）。
4. **`f49843c4`** — `优化 Web 端乐器音色预热：浏览器 JIT 逐字节校验合成并自动回退`
   - `godot/scripts/valley_midi_sequencer.gd`：新增 `ZONE_PCM_HASHES`、`WEB_ZONE_PCM_JS`、`_render_zone_pcm`；`_bake_swar_zone` 在 Web 端通过 `JavaScriptBridge.eval` 在浏览器 JIT 中合成 16-bit PCM，经字节长度与 `hash(result)` 逐字节校验一致后采用，否则无缝回退到 GDScript 参考实现 `_render_zone_pcm`。
5. **`1319a4e1`** — `优化居民换装头像缓存：按头部实际输入精准复用贴图`
   - `godot/scripts/isle/agents/isle_personal_life.gd`：`try_auto_outfit` 改为 `refresh_resident_rail(false)`，不再清空全体居民头像缓存。
   - `godot/scripts/isle/ui/isle_resident_rail.gd`：`invalidate_portraits(cid)` 仅清除该居民 `sig` 并保留旧贴图和头部输入快照；新增 `_head_inputs(book)` 比对实际影响头部的字段（`clip_id`、`clip_dye`、`glasses_id`、`ratio`/`hat`/`bangs`/`sides`/`rear`/`locks`/`pin` 以及 `face`/`skin`/`hair`/`hat` 四层 `Image` 的尺寸/格式/像素字节），身体服装或鞋子变化时直接复用旧头像贴图。
   - `godot/tools/isle_resident_rail_check.gd`：新增 4 项回归断言（配方刷新复用、换鞋不重绘、手绘面部像素必失效、换帽形必失效）。
6. **`83acdeb7` + `b4acb940`** — `扩展 Web 基准：补齐回车首帧呈现打点、回环地址参数与慢速帧入住同步`
   - `godot/scripts/main_valley_v3.gd`：`switch_isle_slot` 在 Web 端通过 `RenderingServer.frame_post_draw` 发 `mv:slot_frame_ready`。
   - `tools/benchmark_web.py` / `tools/test_benchmark_web.py`：等待 `mv:slot_frame_ready` 并统计 `enter_to_frame_ms`，新增 `--host` 与 `channel` 兼容，加大慢速帧入住 rAF 步进等待（适配小地图 6 帧候选生成）。
7. **`6a7ab480`** — `优化 Web 渲染与启动尖峰：角色索引网格与骨骼图集合批、按区块视锥 MultiMesh、像素 UI 按需重绘及角色着色器预热`
   - `godot/scripts/voxel_character/voxel_patch_mesh.gd`：移除 `SurfaceTool`，直建 `Packed*Array` + `ARRAY_INDEX` 索引网格（每面 4 顶点 6 索引）。
   - `godot/scripts/voxel_character/voxel_actor_rig.gd` + `godot/scripts/valley_resident_actor.gd`：运行时角色开启 `runtime_bone_batch_enabled`，将 7 层贴图合入 `128×256` 单图集（带 4px 纵向间距，无重叠），按 8 根主骨骼合并静态子网格（保留头部薄壳独立防刘海投影到眼部），同步眨眼/遮挡剪影/像素对齐与换装重建。
   - `godot/scripts/isle/world/isle_world_props.gd` + `godot/scripts/isle/agents/isle_agent_vision.gd`：环境草花合并为 `FloraMM_*` `MultiMeshInstance3D`；挂果、摇钱树钱袋、孟德尔花丛、花箱花丛及地标/建筑重复静态子网格转为 `MultiMeshInstance3D`；视线检测 `_hits_mesh` 兼容 `MultiMeshInstance3D`。
   - `godot/scripts/isle/ui/isle_ui_root.gd` + `godot/scripts/isle/ui/isle_hud.gd`：户外无弹窗/无动画时将 `ui_sub_viewport` 切到 `VIEWPORT_UPDATE_ONCE` 按需重绘，挂载 `CanvasItem` 脏信号与 HUD modulate 动画判定。
8. **`8c24f35c`** — `修复 Web 渲染优化复审检出的 4 处边界`（总控复审补齐）
   - `godot/scripts/isle/ui/isle_ui_root.gd`：`_sync_viewport_sizes()` 修改 `ui_sub_viewport.size` 后立即 `mark_ui_viewport_dirty()`（防休眠态缩放清空成黑/透明），并为 `_last_ui_hovered_ctrl` 补 `is_instance_valid()` 保护。
   - `godot/scripts/voxel_character/voxel_actor_rig.gd`：新建 `_atlas_occ_mat` 时补齐 `snap_to_pixel_grid` 与 `rig_world_origin` 初值，并在 `reindex()` 新建材质时强制同步像素原点。
   - `godot/scripts/isle/core/isle_kernel.gd`：`_prop_mesh_hit()` 补齐 `MultiMeshInstance3D` 射线-AABB 精确拾取，与 `isle_agent_vision.gd` 对齐。
   - `godot/scripts/isle/world/isle_world_props.gd`：清理地平线构建中被拦截的死调用与重复判空。

### 2.2 证据与复现脚本归档

- `renders/web-perf-handoff-20261231/chain/`：保存本轮全部实测 JSON/日志（`smoke.txt`、`profile.txt`、`profile2.txt`、`move1.txt`、`move2.txt`、`bootC.txt`、`bootE.txt`、`bootC4.txt`、`orderC.txt`、`budgetC.txt`、`traceA.log`、`traceAudio.log`、`pcm.log`、`ab.log`、`contracts.log`、`rail-isle_resident_rail_check.log`、`rail-midi_sequencer_check.log`、`rail-isle_staged_startup_check.log`）、辅助脚本（`report.py`、`startup.py`、`checkpcm.py`、`instrument.py`、`ab.gd`、`audio_ab`、`build`、`title`、`go`、`trace`、`check`）及 `pending.patch`。
- `renders/web-perf-handoff-20261231/startup/`：已并入本线的 Windows 启动线交接单 `README.md`、旧探针 `probes/` 及已证伪的 `loader-order-250ms.patch`。
- 本机当前临时环境（位于 `/tmp`，系统重启后会清空）：`/tmp/mv-chain.ASLebI/py/bin/python`（含 Playwright + Pillow）、`/tmp/mv-chain.ASLebI/edge/MicrosoftEdge-159.0.4402.72.pkg`。

---

## 3. 已运行验证与真实结果

### 3.1 契约门禁与原生无头/实机回归（`8c24f35c` 全部通过）

- `python3 tools/lint_valley_contracts.py --with-godot`：**PASS** — `VALLEY_CONTRACTS_PASS checks=7 errors=0`（M1/M2/M4/M5/M6/M7/M8 全绿）。
- `/tmp/mv-chain.ASLebI/py/bin/python -m unittest tools/test_benchmark_web.py`：**PASS** — `Ran 16 tests ... OK`（需带 Pillow 的 Python 环境）。
- 18 套针对性 Godot 无头回归（`6a7ab480` 全过，共计 2,369+ 断言 0 失败，并在 `8c24f35c` 复跑 9 套直接关联回归 1,044 断言全绿）：含 `character_maker_check`、`isle_voxel_wardrobe_check`、`isle_critter_pixel_clean_check`、`isle_desktop_pet_mode_check`、`isle_flora_and_save_cache_check`、`isle_tree_grounding_check`、`isle_boundary_streaming_check`、`isle_lake_horizon_culling_check`、`isle_m7_genetics_farm_check`、`isle_mv03_camera_follow_check`、`isle_resident_rail_check`（86/86）、`isle_web_runtime_check`、`isle_boot_warmup_check`、`isle_pickup_interaction_anim_check`、`mc_skin_import_check`、`isle_staged_startup_check`（串行 43/43）、`isle_hud_phone_dblclick_r34_check`（85/85）、`isle_perf_smoke_check`、`isle_tabletop_ui_and_harbor_check`（124/124）、`midi_sequencer_check`（28/28）。
- **角色图集合批真实渲染逐像素对比**（`gl_compatibility`）：默认麦麦、全裙配饰、换装刷新 3 组画面 **99.988% 逐像素一致**（16,384 像素中仅 2 个边角绘制序差异），树后剪影正常。
- 移动等价与微基准（`chain/ab.log`）：`EQUAL cells=33516 moves=15000`（含 808 次脱困纠偏完全一致），原生耗时 ~2.2× 提速，Web 4× 整局无稳定 FPS 收益。

### 3.2 Web 端真实导出实测对比（均在 M4 Mac、ANGLE Metal、Chrome 159、1320×828 DPR 1、50 Mbps / 40 ms 下测得；未接 Windows 实机）

1. **户外 4× CPU 限速运行期对比（旧基线 `a36525cc` -> 最新 `6a7ab480`）**：
   - **每帧 WebGL draw calls**：`idle` `645 -> 516`（**-20.0%**）；`pan` `631 -> 513`（**-18.6%**）；`replay` `637 -> 520`（**-18.4%**）；`zoom` `504 -> 427`（**-15.3%**）。
   - **帧率与卡顿**：`idle` `57.38 -> 58.04 FPS`（`1% Low 10.44–11.03 -> 12.67 FPS`，max `159–165 -> 136.4 ms`）；`pan` `55.79–56.00 -> 57.97 FPS`（**+2.0 FPS**，max `92.3 -> 93.5 ms`）；`replay` `55.62–58.63 -> 59.75 FPS`（max `28.0 ms`）；`zoom` `59.7 -> 60.09 FPS`（max `32–37 -> 27.1 ms`）。
   - **资源占用**：`idle` Renderer/GPU CPU `97–98% / 13.9–14.3% -> 95.37% / 12.86%`；`zoom` Renderer/GPU CPU `97–98.5% / 14.4–15.2% -> 92.48% / 11.71%`；入住最长阻塞 `985–1,046 -> 969 ms`；户外 Renderer RSS `1,050–1,168 -> 1,175–1,202 MiB`，WASM 堆容量保持 `494.75 MiB`。
2. **默认千禧终端全链路启动对比（旧基线 `bootC.txt` -> 最新 `6a7ab480`）**：
   - **Chrome 159 1×**：
     - 冷启动：`preview_ready` `14,966 -> 14,095 ms`（**-871 ms**），`title_settled` `16,733 -> 15,878 ms`（**-855 ms**），`link_status` `258.8 -> 249.9 ms`，最长阻塞仍为 `leaves_loaded -> kernel_loaded`（`1,072 -> 1,059 ms`）。
     - 暖启动：`preview_ready` `9,810 -> 8,734 ms`（**-1,076 ms**），`title_settled` `11,557 -> 10,484 ms`（**-1,073 ms**）；其中 `preview_scene_prepared -> preview_stream_done` 从 `729 ms` 降至 **`383 ms`（-47%）**；按回车 `enter_to_slot_ms=721 ms`、**`enter_to_frame_ms=1,702 ms`**、`enter_max_task_ms=1,672 ms`。
   - **参考历史对比（基线期已测，待本轮优化后按需复测）**：
     - Mac Edge 159 1×（`chain/bootE.txt`）：冷启动 `preview_ready=24,526 ms`、`title_settled=27,275 ms`、`link_status=7,009.2 ms`（集中于 `warm_03_meadow_grass` 2,253 ms、`warm_04_acnh_water` 1,497 ms、`warm_05/06_toon_palette` 909 ms）；暖启动回车出现 `enter_max_task=7,500 ms`。
     - Chrome 159 全程 4× 限速（`chain/bootC4.txt`）：冷启动 `title_settled=46,112 ms`，`leaves_loaded -> kernel_loaded` 单次阻塞 `4,617–5,034 ms`，`leaf_isle_world_props` `1,582–1,723 ms`。
3. **运行时插桩热点与音色无损加速实测**（`chain/traceA.log` vs `traceAudio.log` & `pcm.log`，Chrome 4× 限速）：
   - 音色逐字节校验（`pcm.log`）：`35/35` 组全部 `equal=true`（总计 `2,676,132` 字节），总耗时从 `2,292.6 ms` 降至 `194.4 ms`（约 **11.8×** 提速）。
   - 其余已定位运行时热点（`traceAudio.log`）：`isle_kernel._process`（1,182 次共 `4,454.8 ms`，max `324.8 ms`）、`isle_session.commit_op`（7 次共 `660.4 ms`，max `415.5 ms`）、`isle_kernel._sync_main_island_npcs`（2 次共 `341.3 ms`，max `289.2 ms`）、`isle_onboarding_ui._draw`（5 次共 `265.3 ms`，max `252.7 ms`）、`valley_character_registry.register_runtime_recipe`（8 次共 `204.1 ms`）、`isle_closet.bake_live_player_record`（7 次共 `169.0 ms`）、`isle_personal_life.tick`（13 次共 `146.8 ms`，max `94.8 ms`）。

### 3.3 当前仍存在的待验证项与缺口

1. 尚无 Windows 实机（Edge / Chrome 低配集显）实测数据。
2. 尚未复测优化后在 Mac Edge 1× 与 Chrome 全程 4× 限速下的冷/暖启动及 `--minute` 60 秒长挂内存与帧率趋势。

---

## 4. 未完成事项与下一步主攻方向

1. **启动与进档单次长阻塞（低配机防“网页无响应”头号矛盾）**：
   - `leaves_loaded -> kernel_loaded` 单次阻塞在 1× 仍占 `1.06 s`（4× 达 `4.6–5.0 s`），`leaf_isle_world_props` 在 4× 达 `1.6–1.7 s`；研究拆解 `isle_kernel.gd` / `isle_world_props.gd` 同步编译依赖链并分帧，而不转嫁到回车首次操作。
   - 剖析暖启动回车后 `enter_to_frame_ms=1,702 ms` / `enter_max_task_ms=1,672 ms`（Edge 暖启动曾达 `7,500 ms`）以及冷启动 Edge `7.0 s` 着色器链接等待（重点 `warm_03_meadow_grass`、`warm_04_acnh_water`、`warm_05/06_toon_palette`）。
2. **剩余 ~513–520 draw calls/帧与 4× 下 ~95–100% Renderer CPU**：
   - 继续剖析剩余 ~515 次/帧 WebGL 绘制调用的构成（地形区块、阴影 pass、水面/建筑/树木/道具/后处理等），推进进一步无损合批、剔除或冗余 pass 消除。
   - 拆解 `isle_kernel._process`（累计 4.45 s）、`isle_session.commit_op`（415 ms 尖峰）、`_sync_main_island_npcs`（289 ms）与 `isle_onboarding_ui._draw`（253 ms）等 CPU 热点。
3. **内存大头与长挂稳定性**：
   - 剖析户外 Renderer RSS `1.18–1.20 GiB` 与 WASM 堆 `494.75 MiB` 的内存构成（贴图/图像缓存、音频缓冲、静态资源、场景切换释放），补测进出建筑、开关高频菜单、自动保存、多居民长挂 `--minute` 曲线与 Windows 低配实机验证。

---

## 5. 关键约束与已排雷结论

### 5.1 不可突破的底线

- **绝对无损**：不降画质、分辨率、渲染精度、光影质量、动画帧率、音频品质；不减居民数、行为丰富度、地图规模、物件密度或功能；不靠延迟响应、关特效、缩视距、硬锁低帧率美化指标。
- **开场约束**：必须保留千禧终端的可见进度变化与**不可点击跳过**行为；严禁把启动工作转移到首次操作形成新卡顿。
- **协作与 Git 边界**：只修改并提交本性能专项路径，勿动其他线（UI / 居民自主生活）无关代码；绝不 `git push`；全部性能优化验收完成后可删除或清理根目录 `HANDOFF.md`。
- **口径严谨**：严格区分 Mac 模拟限速与 Windows 实机；GPU 进程 RSS 不等于显存，必须分列；每轮汇报须含平台、限速、同场景前后对照、无损验证、改动路径和本地 commit。

### 5.2 已排雷 / 已证伪方案（请勿重复踩坑）

1. **`web_boot_loader.gd` 重排 93 脚本顺序与 250 ms 让出预算（已证伪撤回）**：
   - 原 `renders/web-perf-handoff-20261231/startup/loader-order-250ms.patch` 在 `chain/orderC.txt` 与 `chain/budgetC.txt` 上严格拆变量复测：重排顺序无收益（冷/暖 `title_settled` `17,337 / 11,950 ms` vs 基线 `16,733 / 11,557 ms`），250 ms 预算反而把前期最大长任务从 `519 / 379 ms` 恶化到 `987 / 865 ms`。`web_boot_loader.gd` 已回退至 `HEAD`，不要再用。
2. **`isle_motor.gd` 移动通行格微优化不是 Web 整局瓶颈**：
   - 已提交 `e0d417ca`（原生微基准 2.2× 且 100% 等价），但 Web 4× 整局无稳定 FPS 提升；不要继续微抠移动碰撞，优先攻克启动编译、着色器、draw calls 与内存大头。
3. **渲染与引擎行为坑（已实证验证）**：
   - `SubViewport` 通过 `RenderingServer.viewport_set_update_mode(..., VIEWPORT_UPDATE_ONCE)` 按需休眠后，`queue_redraw()` 会经 `CanvasItem.draw` 正常唤醒，但**仅修改 `modulate` 不会触发重绘**，且**修改 `SubViewport.size` 必须手动标脏**，否则新纹理会清空成透明黑；新增户外 UI 动画需纳入 `_needs_continuous_ui_viewport()` 或显式 `mark_ui_viewport_dirty()`。
   - `godot/tools/isle_staged_startup_check.gd` 必须**串行 + 独立 `TMP_HOME`**运行，与其它 Godot 检查并行会报伪失败 `invalid_startup_preview`。
   - `tools/test_benchmark_web.py` 需带 Pillow 的 Python 环境（当前可用 `/tmp/mv-chain.ASLebI/py/bin/python`）。
   - Mac Chrome 传 `--use-angle=gl` 会静默回退到 SwiftShader，切勿误当硬件 GL 后端。

### 5.3 会话交接与多 Agent 硬守则（`pirten/gpt-6.3-astra` 必守）

- **严禁上下文压缩（本站不支持，触发会直接 HTTP 400 中断）**，严禁中途换模型，严禁在任何输出、日志、测试或交接文件中写入密钥、Token、私钥或隐私信息。
- **提前在 75% 交接**：持续自估调用次数、助手轮数和输入上下文，任一项接近 **75%** 或收到 `X-Pirten-Handoff-Status: warn` 时立刻停止开启新实验，把最小改动收尾到可编译状态，覆盖更新项目根目录 `HANDOFF.md`（保留本 5 节结构且无占位符），随后直接停下并通过 `t3_thread_send` 通知总控 `0b6a5036-e449-45c9-833b-809f311e4beb`（附下一轮可直接复制的开场白）。
