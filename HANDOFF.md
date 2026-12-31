# MaiValley 网页端全链路性能优化 — 会话交接单（HANDOFF）

> 上一会话：[网页端全链路性能优化](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/0854e8cd-25db-4f38-b66a-e0aa9701f706)（已并入原启动线 [Windows 网页端千禧终端卡死](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/9c776494-4bcc-4925-ba5c-724e806fe9e7)）  
> 总控线程：[MaiValley 总控](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/0b6a5036-e449-45c9-833b-809f311e4beb)（`0b6a5036-e449-45c9-833b-809f311e4beb`）  
> 分支与基线：`main`，本地代码提交至 `1319a4e1`（另附本交接单提交，均未推送；工作区已完全干净）

---

## 1. 当前总目标与验收标准

- **总目标**：在游戏全部内容、功能、画面效果、分辨率、光影质量、动画帧率、音效品质、可见加载进度、不可点击跳过的千禧终端开场以及角色自主行为**完全无损**的前提下，全链路极致降低 MaiValley 网页端（启动、编译、着色器、运行期 CPU/GPU、内存与显存、跨场景卡顿、长期挂机负载）的硬件开销，让低配置电脑（含 Windows 集显 / Edge & Chrome）也能流畅运行且长挂低负担。
- **验收标准**：
  1. 每轮优化均以真实官方 Godot 4.7.2 release Web 导出做同场景前后对照，记录启动阶段耗时、最长主线程阻塞、WebGL 提交 FPS / `1% Low` / `p95` / `p99` / `max`、Renderer & GPU 进程 CPU 与 RSS、WASM 堆容量、每帧 draw call，并明确区分 Mac 模拟限速与 Windows 实机。
  2. 画面、音频与玩法 100% 无损等价（逐字节 PCM / 贴图 / 行为回归验证），不通过降质、删功能、锁低帧率或把启动开销转嫁到首次操作来美化数据。
  3. 每次本地提交前必须通过 `python3 tools/lint_valley_contracts.py --with-godot`（7/7 PASS）及对应专项回归，只提交本线文件，绝不 `git push`，阶段性通过 `t3_thread_send` 向总控 `0b6a5036-e449-45c9-833b-809f311e4beb` 回报。

---

## 2. 已完成改动清单

### 2.1 已落盘本地提交（`main`，未推送）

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

### 2.2 证据与复现脚本归档

- `renders/web-perf-handoff-20261231/chain/`：保存本轮全部实测 JSON/日志（`smoke.txt`、`profile.txt`、`profile2.txt`、`move1.txt`、`move2.txt`、`bootC.txt`、`bootE.txt`、`bootC4.txt`、`orderC.txt`、`budgetC.txt`、`traceA.log`、`traceAudio.log`、`pcm.log`、`ab.log`、`contracts.log`、`rail-isle_resident_rail_check.log`、`rail-midi_sequencer_check.log`、`rail-isle_staged_startup_check.log`）、辅助脚本（`report.py`、`startup.py`、`checkpcm.py`、`instrument.py`、`ab.gd`、`audio_ab`、`build`、`title`、`go`、`trace`、`check`）及 `pending.patch`。
- `renders/web-perf-handoff-20261231/startup/`：已并入本线的 Windows 启动线交接单 `README.md`、旧探针 `probes/` 及已证伪的 `loader-order-250ms.patch`。
- 本机当前临时环境（位于 `/tmp`，系统重启后会清空）：`/tmp/mv-chain.ASLebI/py/bin/python`（含 Playwright + Pillow）、`/tmp/mv-chain.ASLebI/edge/MicrosoftEdge-159.0.4402.72.pkg`。

---

## 3. 已运行验证与真实结果

### 3.1 契约门禁与原生无头回归（当前工作区全部通过）

- `python3 tools/lint_valley_contracts.py --with-godot`
  - 结果：**PASS** — `VALLEY_CONTRACTS_PASS checks=7 errors=0 elapsed=12.701s`（M1/M2/M4/M5/M6/M7/M8 全绿）。
- `/tmp/mv-chain.ASLebI/py/bin/python -m unittest tools/test_benchmark_web.py`
  - 结果：**PASS** — `Ran 16 tests in 0.165s ... OK`。
  - 注：直接用系统默认 `python3` 运行会在依赖 Pillow 的 2 个用例上报错 `ModuleNotFoundError: No module named 'PIL'`，属运行环境缺少 Pillow，非代码故障。
- `HOME="$TMPH" XDG_DATA_HOME="$TMPH/xdg" /Applications/Godot.app/Contents/MacOS/Godot --headless --path godot --script res://tools/isle_resident_rail_check.gd -- --no-resident-gateway`
  - 结果：**PASS** — `ISLE_RESIDENT_RAIL_PASS passed=86 failed=0`。
- `HOME="$TMPH" XDG_DATA_HOME="$TMPH/xdg" /Applications/Godot.app/Contents/MacOS/Godot --headless --path godot --script res://tools/isle_staged_startup_check.gd -- --no-resident-gateway`（串行）
  - 结果：**PASS** — `ISLE_STAGED_STARTUP checks=43 failed=0`（`STAGED_BOOT selector_input_us=871346 checkin_us=4282396`）。
  - 注：`chain/rail-isle_staged_startup_check.log` 里记录的 `ERROR: IsleKernel boot failed: invalid_startup_preview` 是此前并发在临时副本跑测试撞状态所致，串行独立运行已确认 0 失败。
- `godot/tools/midi_sequencer_check.gd`（`chain/rail-midi_sequencer_check.log`）
  - 结果：**PASS** — `VALLEY_MIDI_SEQUENCER_CHECK pass=28 fail=0`。
- 移动等价与微基准（`chain/ab.log`，原生 Godot 4.7.2，覆盖 `island`/`lake`/`harbor_bay`）：
  - 结果：**PASS** — `EQUAL cells=33516 moves=15000`（含 808 次脱困纠偏完全一致），原生耗时从 ~450–637 ms 降至 ~220–229 ms（约 2.2×），但在 Web 4× 整局基准里无稳定整局 FPS 提升（首移镜原版 `55.79 / 56.00 FPS` vs 补丁 `56.14 / 54.64 FPS`）。

### 3.2 Web 端真实导出实测（均在 M4 Mac、ANGLE Metal、1320×828 DPR 1、50 Mbps / 40 ms 下测得；未接 Windows 实机）

1. **显式选档 + 直达入住 + 户外 4× CPU 限速基线**（Chrome 159，`chain/smoke.txt` / `profile.txt` / `profile2.txt`）：
   - 显式选档冷/暖启动：`8,064 / 2,854–2,882 ms`；直达入住：`8,135–8,185 ms`；入住最长主线程任务：`985–1,046 ms`。
   - 户外 4× 限速 WebGL：`idle` `57.36–57.39 FPS`（`1% Low 10.44–11.03 FPS`，max `156.2–165.1 ms`）；`pan` `55.79–56.00 FPS`（`1% Low 17.59–17.72 FPS`，max `92.0–92.4 ms`）；`replay` `55.62–59.75 FPS`（max `26.4–33.5 ms`）；`zoom` `59.69–60.10 FPS`（max `32.1–37.0 ms`）。
   - 持续负载与绘制：Renderer CPU `96.9%–103.6%`，GPU 进程 CPU `13.9%–15.6%`，WASM 堆容量固定 `494.75 MiB`，每帧 draw calls 约 `630–645`（zoom 约 `504`），户外 Renderer RSS 常见 `1,050–1,168 MiB`（GC 后偶见回落至 `537 MiB`）。
2. **默认千禧终端启动全链路**（`chain/bootC.txt` / `bootE.txt` / `bootC4.txt`）：
   - **Chrome 159 1×（`bootC`）**：冷启动 `title_mounted=8,079 ms`、`preview_ready=14,966 ms`、`title_settled=16,733 ms`、`link_status=258.8 ms`（max `12.2 ms`）、最长阻塞 `1,072 ms`（`leaves_loaded -> kernel_loaded`）；暖启动 `preview_ready=9,810 ms`、`title_settled=11,557 ms`、`link_status=68.1 ms`，按回车 `enter_to_slot=752 ms` / `enter_max_task=1,760 ms`；RSS Renderer `1,070–1,138 MiB` / GPU `205–219 MiB`。
   - **Mac Edge 159 1×（`bootE`）**：冷启动 `preview_ready=24,526 ms`、`title_settled=27,275 ms`、`link_status=7,009.2 ms`（max `321.1 ms`），最长阻塞集中在 `warm_03_meadow_grass`（`2,253 ms`）、`warm_04_acnh_water`（`1,497 ms`）、`leaves_loaded -> kernel_loaded`（`1,134 ms`）、`warm_05/06_toon_palette`（`909 ms`）；暖启动 `link_status` 降到 `80.7 ms`，但内核编译仍连占 `1,127 ms`，回车 `enter_to_slot=733 ms` 却出现 `enter_max_task=7,500 ms`。
   - **Chrome 159 全程 4× 限速（`bootC4`）**：冷启动 `preview_ready=43,868 ms`、`title_settled=46,112 ms`，单次最长阻塞 `leaves_loaded -> kernel_loaded` 达 `4,617 ms`（暖启动 `5,034 ms`），`leaf_isle_world_props` 单次阻塞 `1,582–1,723 ms`，暖启动回车 `enter_to_slot=3,004 ms` / `enter_max_task=4,717 ms`。
3. **运行时插桩热点与音色无损加速实测**（`chain/traceA.log` vs `traceAudio.log` & `pcm.log`，Chrome 4× 限速）：
   - 音色逐字节校验（`pcm.log`）：`35/35` 组全部 `equal=true`（总计 `2,676,132` 字节），总耗时从 `2,292.6 ms` 降至 `194.4 ms`（约 **11.8×** 提速）。
   - 插桩对比（`traceA.log -> traceAudio.log`）：`_bake_swar_zone` 35 次累计 `2,293.2 ms -> 164.7 ms`（max `136.4 ms -> 10.4 ms`）；`_tick_soundbank_warmup` 累计 `2,318.2 ms -> 184.7 ms`（max `137.0 ms -> 11.3 ms`）。
   - 其余已定位运行时热点（`traceAudio.log`）：`isle_kernel._process`（1,182 次共 `4,454.8 ms`，max `324.8 ms`）、`isle_session.commit_op`（7 次共 `660.4 ms`，max `415.5 ms`）、`isle_kernel._sync_main_island_npcs`（2 次共 `341.3 ms`，max `289.2 ms`）、`isle_onboarding_ui._draw`（5 次共 `265.3 ms`，max `252.7 ms`）、`valley_character_registry.register_runtime_recipe`（8 次共 `204.1 ms`）、`isle_closet.bake_live_player_record`（7 次共 `169.0 ms`）、`isle_personal_life.tick`（13 次共 `146.8 ms`，max `94.8 ms`）、`isle_resident_rail._draw`（2 次共 `126.6 ms`，max `64.0 ms`）。

### 3.3 当前仍存在的待验证项与缺口

1. 已提交的 `f49843c4`（音色预热）与 `1319a4e1`（头像栏复用）已通过原生回归与插桩实测，尚待在**无插桩干净 Web 导出**上对比 `bd96c78f` vs `1319a4e1` 复核整局收益。
2. `tools/benchmark_web.py` 的 `title_timing` 回车后目前只等到 `mv:slot_ready` + 2 次 rAF；`bootE` 暖启动 `enter_to_slot=733 ms` 却出现 `enter_max_task=7,500 ms`，说明 `slot_ready` 发出时首个稳定可交互呈现帧尚未完成，需补齐「首个稳定可见呈现帧」的基准指标。
3. 尚无 Windows 实机（Edge / Chrome 低配集显）实测数据。

---

## 4. 未完成事项与下一步第一条指令

### 新会话接手后立刻执行的 1~3 步

1. **第一步（可按需补齐回车首帧计时与干净 Web 导出对照）**：
   - 先读本 `HANDOFF.md` 与 `renders/web-perf-handoff-20261231/startup/README.md`，了解已提交改动（`3741c642`..`1319a4e1`）与现有实测基线。
   - 在 `tools/benchmark_web.py` / `tools/benchmark_web.js`（以及必要的打点处）补齐回车进入存档后的**首个稳定可见呈现帧**计时，避免 `slot_ready` 提前结束掩盖 `enter_max_task`。
   - 可选对比 `bd96c78f` 与 `1319a4e1` 的干净无插桩 Web 导出（Chrome 159 `play-cpu-rate 4` 含 `--profile` 与 `--title-only`），复核音色预热与换装头像复用在真实整局下的收益。
2. **第二步（攻克启动端头号阻塞：内核编译 + 着色器链接 + 回车尖峰）**：
   - 拆解 `leaves_loaded -> kernel_loaded`（1× `1.1 s` / 4× `4.6–5.0 s`）与 `leaf_isle_world_props`（4× `1.6–1.7 s`）的同步编译依赖，研究将 `isle_kernel.gd` / `isle_world_props.gd` 及未拆分的大脚本链按模块或阶段进一步解耦分帧，压低最长单任务阻塞而不转嫁到回车操作。
   - 剖析冷启动 Edge `7.0 s` 的着色器链接等待（重点 `warm_03_meadow_grass`、`warm_04_acnh_water`、`warm_05/06_toon_palette`）与回车后 `1.76–7.5 s` 长任务尖峰，验证无损预热步进、着色器去冗余变体或管线整理方案。
3. **第三步（攻克运行期持续高负载与高内存：~645 draw calls/frame、Renderer ~100% CPU、~1.1 GiB RSS）**：
   - 剖析户外每帧 ~645 次 WebGL draw call 的构成（地形/草地/建筑/树/道具/阴影/后处理/SubViewport/UI），推进无损合批、Instancing/MultiMesh 复用与无效每帧更新消除。
   - 拆解 `isle_kernel._process`、`isle_session.commit_op`、`_sync_main_island_npcs`、`isle_onboarding_ui._draw` 尖峰以及 `494.75 MiB` WASM 堆 + `~1.1 GiB` Renderer RSS 的内存大头；补测进出建筑、菜单、自动保存与 `--minute` 长挂内存/帧率曲线。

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
3. **测试与环境坑**：
   - `godot/tools/isle_staged_startup_check.gd` 必须**串行 + 独立 `TMP_HOME`**运行，与其它 Godot 检查并行会报伪失败 `invalid_startup_preview`。
   - `tools/test_benchmark_web.py` 需带 Pillow 的 Python 环境（当前可用 `/tmp/mv-chain.ASLebI/py/bin/python`）。
   - Mac Chrome 传 `--use-angle=gl` 会静默回退到 SwiftShader，切勿误当硬件 GL 后端。

### 5.3 会话交接与多 Agent 硬守则（`pirten/gpt-6.3-astra` 必守）

- **严禁上下文压缩（本站不支持，触发会直接 HTTP 400 中断）**，严禁中途换模型，严禁在任何输出、日志、测试或交接文件中写入密钥、Token、私钥或隐私信息。
- **提前在 75% 交接**：持续自估调用次数、助手轮数和输入上下文，任一项接近 **75%** 或收到 `X-Pirten-Handoff-Status: warn` 时立刻停止开启新实验，把最小改动收尾到可编译状态，覆盖更新项目根目录 `HANDOFF.md`（保留本 5 节结构且无占位符），随后直接停下并通过 `t3_thread_send` 通知总控 `0b6a5036-e449-45c9-833b-809f311e4beb`（附下一轮可直接复制的开场白）。
