# MaiValley 网页端全链路性能优化 — 会话交接单（HANDOFF）

> 本轮会话：[网页端全链路性能优化（续 6 · 个人 Astra）](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/mcp:launch:47a9172ffad342d2a711362a617f72b3015a3254eedbd6c5e6eff11353b91120)
> 上一轮会话：[网页端全链路性能优化（续 5 · 个人 Astra）](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/mcp:launch:a9869e4895b8b13028f3e4d3505e92616ad1bae15b787712132a07d7b8b0ac12)
> 前序会话：[网页端全链路性能优化（续 4）](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/mcp:launch:58a84fc145b93aaa676e5775eeaddae2efd70728ef56c222b9fc79314a34a33b) / [续 3](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/mcp:launch:6d6d46354885022ac0169d4b857028299b45a82008b6eda832ec3e2ea21a0c9e) / [原主线](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/0854e8cd-25db-4f38-b66a-e0aa9701f706)（已并入 [Windows 网页端千禧终端卡死](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/9c776494-4bcc-4925-ba5c-724e806fe9e7)）
> 总控线程：[MaiValley 总控](t3-thread://v2/823da0d7-236e-4d78-9576-08c8a88f4660/0b6a5036-e449-45c9-833b-809f311e4beb)
> 从 `ceef4d75` 开始，`f599fad0` 与 `f1c931a0` 两笔单变量引擎模板优化已在本地 `main` 提交并通过总控源码级复审与独立验证，未推送、未发布。对比 `3ee4c913` 起点，标题 / 户外 WASM 堆再降至 **238.50 / 286.25 MiB**（较最初 494.75 MiB 累计直降 **51.8% / 42.1%**），Chrome 159 冷 / 暖标题 Renderer RSS 降至 **830.8–832.7 / 765.2–766.2 MiB**、冷停稳提速至 **13.64–13.67 秒**、4× 户外持续移镜 60 秒降至 **928.2 MiB**（`59.95 FPS`）。第 3.6–3.7 节是最新基线，第 4 节是接手顺序。
>
> **线上生效条件**：先通过 `.github/workflows/build-custom-godot-templates.yml` 构建并发布含最新 `tools/godot_templates/web-compiled-dependencies.patch` 的 `4.7.2-stable` Web 模板，再重新导出并部署网页包。核对发布清单的 `dependency_patch_sha256` 和模板 SHA-256。远端 URL 缓存可能保留旧模板，重新构建时选用干净的模板缓存目录，并核对导出 WASM 与目标模板一致。官方回退模板不含补丁。

---

## 1. 当前总目标与验收标准

- **总目标**：在游戏全部内容、功能、画面效果、分辨率、光影质量、动画帧率、音效品质、可见加载进度、不可点击跳过的千禧终端开场以及角色自主行为**完全无损**的前提下，全链路极致降低 MaiValley 网页端（启动、编译、着色器、运行期 CPU/GPU、内存与显存、跨场景卡顿、长期挂机负载）的硬件开销，让低配置电脑（含 Windows 集显 / Edge & Chrome）也能流畅运行且长挂低负担。
- **验收标准**：
  1. 每轮优化均以真实 Godot 4.7.2 release Web 导出做同场景前后对照。区分官方模板与自编模板，自编对照固定工具链、资源包和未参与实验的编译选项。记录启动阶段耗时、最长主线程阻塞、WebGL 提交 FPS / `1% Low` / `p95` / `p99` / `max`、Renderer & GPU 进程 CPU 与 RSS、WASM 堆容量、每帧 draw call，并明确区分 Mac 模拟限速与 Windows 实机。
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

9. **`7ce18f4c`** — 复用码头与入档间的水面、旗帜和地标着色程序，分测首帧链接开销
   - `godot/scripts/isle/world/isle_terrain_chunks.gd` 预载 `WaterShader` 和 `MistShader`。`setup()` 仍为每个世界创建独立材质、水纹状态和地图贴图。
   - `godot/scripts/isle/world/isle_world_props.gd` 跨场景复用 `_island_flag_shader` 和 `_shared_merged_std_mats` 的受光、无光照两种只读材质。旗帜纹理由各自材质绑定，地标颜色保存在顶点上。
   - `godot/tools/isle_staged_startup_check.gd` 用实例 ID 检查真实切档后的程序复用与地形材质隔离，避免测试持有旧资源干扰释放。
   - `tools/benchmark_web.py` 的 `title_timing()` 和 `tools/test_benchmark_web.py` 分测标题及回车至首帧的 `LINK_STATUS` 查询次数、累计等待和单次最长等待。

10. **`71efb18a` — 减少 Web 启动内存占用，单次消费 WASM 并复用下载的 PCK 缓冲**
    - `tools/build_web_pages.py` 的 `_patch_exported_index_js()` 调用 `_patch_boot_buffers()`。Godot 启用 `unloadAfterInit` 时直接消费 WASM 响应流，保留 MIME 修正。复用引擎响应时仍克隆。
    - 仅当导出大小和响应长度相符时，将 `index.pck` 流式读入定长缓冲，逐块更新进度并校验最终长度。只允许下载器持有的资源包把缓冲交给 MEMFS。用户传入的缓冲、拖放、公共文件复制和 IDBFS 保持原行为。未知模板保留原有加载路径。
    - `tools/test_web_pages_chunk_cache.py` 新增 `test_boot_buffers_are_single_use_only_for_owned_downloads`，覆盖流复用、分块拼接、缓冲归属、超长、截断、断流和回退。

11. **`3ee4c913` — 减少 Web 加载脚本时重复构建的语法树**
    - `tools/godot_templates/web-compiled-dependencies.patch` 在 `GDScriptParserRef::raise_status()` 确认已编译脚本有效且二进制内容与当前依赖完全一致。仅在该依赖视图中，`GDScriptParser::parse_binary()` / `parse_function()` 保留签名、参数、默认值和函数体位置记录，`GDScriptTokenizerBuffer::skip_compiled_body()` 按括号深度和缩进跳过带显式返回类型的顶层多行函数体。遇到 `await`、匿名函数、推断返回类型、嵌套类、单行函数或边界不明时走完整解析。`GDScript::reload()` 始终完整解析并编译可执行代码。
    - `.github/workflows/build-custom-godot-templates.yml` 在 Web 构建中为 `4.7.2-stable` 应用补丁，保留默认引擎模块，单线程 ThinLTO，上传前跑浏览器回归，清单记录补丁哈希。`tools/godot_templates/README.md` 记录本地构建与验证命令。`.gitattributes` 处理补丁文件的上下文空白。
    - `tools/godot_templates/check_web_dependencies.py` 隔离导出、比对实际 WASM 并在 Chromium 中加载游戏脚本和执行边界用例。`tools/build_web_pages.py` 的 `ensure_web_templates()` 每次重读 `file://` 本机模板，`tools/test_web_pages_chunk_cache.py` 验证同路径重建。`tools/benchmark_web.py` 的 `ProcessProbe.metrics()` 新增户外 GPU 进程 RSS，`tools/test_benchmark_web.py` 按进程 ID 验证归属。

12. **`f599fad0` — 缩减 Web 脚本解析节点，保留运行时方法和信号签名**
    - `tools/godot_templates/web-compiled-dependencies.patch` 将 `GDScriptParser::DataType::method_info` 的声明、拷贝与 `gdscript_analyzer.cpp` 填充限定在 `#ifdef TOOLS_ENABLED` 内（经全仓源码核验，该字段仅在 `gdscript_editor.cpp` 代码补全中读取；运行时 `GDScriptFunction::method_info`、`SignalNode::method_info` 与 `FunctionNode::info` 原样保留）。
    - `tools/godot_templates/check_web_dependencies.py` 新增 `check_signatures()`，在真实 Web 导出中验证带默认参数的 `Callable` 调用、`Signal` 连接与触发，以及 `get_method_list()` / `get_signal_list()` 反射一致性；同步更新 `tools/godot_templates/README.md`。

13. **`f1c931a0` — 按需解码 Web 脚本词法单元，缩减启动缓冲**
    - `tools/godot_templates/web-compiled-dependencies.patch` 将 `GDScriptTokenizerBuffer::tokens` 从 `Vector<Token>`（含完整 `Variant`）改为 8 字节紧凑项 `BinaryToken { uint32_t encoded; uint32_t line; }`；在 `set_code_buffer()` 中补全 `total_len < 5` 前检与 5/8 字节安全读入，在 `scan()` 实际消费时按需调用 `_binary_to_token()` 还原 `Variant`，跳过已编译依赖函数体时全程不构造内部字面量。导出 `.gdc` 格式完全不变。
    - `tools/godot_templates/check_web_dependencies.py` 扩展 257 个中文常量（覆盖 >255 标识符与常量表索引）、`StringName`、`NodePath`、64 位整数、负浮点与 `is_nan(NAN)` 真机浏览器解码回归；同步更新 `tools/godot_templates/README.md`。

### 2.2 证据与复现脚本归档

- **最新两批实测目录** [tokens 实测目录](renders/web-perf-handoff-20261231/tokens/)（`f1c931a0`）与 [method 实测目录](renders/web-perf-handoff-20261231/method/)（`f599fad0`）均由 Git 忽略。最新基线模板为 [tokens/web_nothreads_release.zip](renders/web-perf-handoff-20261231/tokens/web_nothreads_release.zip)（其中 `tokens/control.zip` 逐字节等同 `method/web_nothreads_release.zip`）。进入对应目录执行 `shasum -a 256 -c template-checksums.txt` 可核对补丁与模板；`results.json`、`fixed.log`、`cross.log`、`compare.log`、`gl-diff.log` 保存完整计时、分配器采样、固定种子着色器集合与 PCM 哈希证据。临时编译环境 `/tmp/mv-types.aihiBE/compact` 与 `/tmp/mv-peak.sZ1KJA` 可能随系统清理消失。
- **前序** [peak 实测目录](renders/web-perf-handoff-20261231/peak/) 由 Git 忽略。先看 [results.json](renders/web-perf-handoff-20261231/peak/results.json)。[web_nothreads_release.zip](renders/web-perf-handoff-20261231/peak/web_nothreads_release.zip) 是已编好的候选模板，[control.zip](renders/web-perf-handoff-20261231/peak/control.zip) 是同工具链未打补丁的对照。进入该目录执行 `shasum -a 256 -c template-checksums.txt` 可核对两包。临时编译目录 `/tmp/mv-peak.sZ1KJA` 可能随系统清理消失。
- `C0.txt` 至 `C3.txt`、`E0.txt` / `E1.txt`、`Cplay.txt` / `Cplay1.txt` 分别记录 Chrome、Edge 启动与 Chrome 户外。`tracingnogc.json` 记录官方模板的脚本读取，`controlnogc.json` / `candidatenogc.json` 记录自编模板的分配器采样。`compare.log` 与两组 PNG 保存挂载、进度、开场点击和画面证据。`gl-diff.log`、两侧 `*-capture/gl.json.gz` 与 `zones.json` 保存着色程序及音色样本哈希。`release.log`、`semcandidate.log`、`regress.log`、`contracts.log` 可复核构建与回归。
- 上轮 [内存实测目录](renders/web-perf-handoff-20261231/mem/) 和 [开源及引擎调研](renders/web-perf-handoff-20261231/oss-research.md) 在本机，均由 Git 忽略。调研中的模板裁剪、代码缓存和堆增长策略仍是候选。复查该轮时选用第 3.4 节列出的同包数据，文件名对应目录内同名 `.txt` 的首行 JSON。独立冷导出有 102 个导入场景的字节不同，`CF1` 和 `CF2` 不计入对照。
- `mem/benchmark-manifest.json` 记录共用的原始包。`bench`、`read.py`、`probe.py`、`heap.js` 和 `A2nogc.json/.log` 等可复查启动及分配器采样。`build-final.log`、`unit.log`、`contracts.log` 和各 `*_check.log` 保存验证记录。临时目录 `/tmp/mv-mem.LNngtY` 中 `base/web-dist` 与 `same/web-dist` 仅 `index.js` 不同。重建时用同一个官方导出，保留其清单、分片和 HTML，只替换经新构建流程处理的同版本引擎脚本。

- 上轮本机归档 `renders/web-perf-handoff-20261231/slot/` 由 Git 忽略。先看 `results.json`。Chrome 对照为 `cap.txt` 与 `cap-reuse2.txt`，Edge 为 `EdgeA.txt` 与 `EdgeB.txt`。Chrome 捕获在 `base/gl.json.gz` 和 `reuse2/gl.json.gz`，复核时按原目录解压到临时目录，令环境变量 `D` 指向临时目录，运行 `python3 diff.py base reuse2`。`A.txt`、`A4.txt` 是拆分实验基线，`B.txt`、`B4.txt` 是已放弃的原型。验证见 `contracts.log`、`run.log` 和 `unit.log`。

- `renders/web-perf-handoff-20261231/chain/`：保存前序实测 JSON/日志（`smoke.txt`、`profile.txt`、`profile2.txt`、`move1.txt`、`move2.txt`、`bootC.txt`、`bootE.txt`、`bootC4.txt`、`orderC.txt`、`budgetC.txt`、`traceA.log`、`traceAudio.log`、`pcm.log`、`ab.log`、`contracts.log`、`rail-isle_resident_rail_check.log`、`rail-midi_sequencer_check.log`、`rail-isle_staged_startup_check.log`）、辅助脚本（`report.py`、`startup.py`、`checkpcm.py`、`instrument.py`、`ab.gd`、`audio_ab`、`build`、`title`、`go`、`trace`、`check`）及 `pending.patch`。
- `renders/web-perf-handoff-20261231/startup/`：已并入本线的 Windows 启动线交接单 `README.md`、旧探针 `probes/` 及已证伪的 `loader-order-250ms.patch`。
- 本机当前临时环境（位于 `/tmp`，系统重启后会清空）：`/tmp/mv-chain.ASLebI/py/bin/python`（含 Playwright + Pillow）、`/tmp/mv-chain.ASLebI/edge/MicrosoftEdge-159.0.4402.72.pkg`。

---

## 3. 已运行验证与真实结果

### 3.1 契约门禁与原生无头/实机回归（`8c24f35c` 全部通过）

- `python3 tools/lint_valley_contracts.py --with-godot` 通过 7/7，错误数为 0。
- `/tmp/mv-chain.ASLebI/py/bin/python -m unittest tools/test_benchmark_web.py`：**PASS** — `Ran 16 tests ... OK`（需带 Pillow 的 Python 环境）。
- 18 套针对性 Godot 无头回归（`6a7ab480` 全过，共计 2,369+ 断言 0 失败，并在 `8c24f35c` 复跑 9 套直接关联回归 1,044 断言全绿）：含 `character_maker_check`、`isle_voxel_wardrobe_check`、`isle_critter_pixel_clean_check`、`isle_desktop_pet_mode_check`、`isle_flora_and_save_cache_check`、`isle_tree_grounding_check`、`isle_boundary_streaming_check`、`isle_lake_horizon_culling_check`、`isle_m7_genetics_farm_check`、`isle_mv03_camera_follow_check`、`isle_resident_rail_check`（86/86）、`isle_web_runtime_check`、`isle_boot_warmup_check`、`isle_pickup_interaction_anim_check`、`mc_skin_import_check`、`isle_staged_startup_check`（串行 43/43）、`isle_hud_phone_dblclick_r34_check`（85/85）、`isle_perf_smoke_check`、`isle_tabletop_ui_and_harbor_check`（124/124）、`midi_sequencer_check`（28/28）。
- **角色图集合批真实渲染逐像素对比**（`gl_compatibility`）：默认麦麦、全裙配饰、换装刷新 3 组画面 **99.988% 逐像素一致**（16,384 像素中仅 2 个边角绘制序差异），树后剪影正常。
- 移动等价与微基准（`chain/ab.log`）：`EQUAL cells=33516 moves=15000`（含 808 次脱困纠偏完全一致），原生耗时 ~2.2× 提速，Web 4× 整局无稳定 FPS 收益。

### 3.2 前序 Web 导出实测对比（M4 Mac、ANGLE Metal、Chrome / Edge 159、1320×828 DPR 1、50 Mbps / 40 ms 下测得；未接 Windows 实机）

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

### 3.3 入档首帧验收（`024319eb` → `7ce18f4c`）

官方 Godot 4.7.2 release Web，M4 Mac、ANGLE Metal、1320×828、DPR 1、50 Mbps / 40 ms、CPU 1×。Chrome 159 和 Edge 159 各一组前后对照，默认千禧终端冷启动、同一临时配置二访，标题停稳后按回车新建家园。耗时单位为毫秒。

| 指标 | Chrome 前 → 后 | Edge 前 → 后 |
| --- | ---: | ---: |
| 冷启动 / 二访标题停稳 | 15886 / 10538 → 16061 / 10696 | 16406 / 10807 → 16262 / 11041 |
| 冷启动链接累计等待 | 248.7 → 248.9 | 337.3 → 264.5 |
| 回车到存档就绪 | 710 → 711 | 725 → 735 |
| 回车到首帧绘制完成 | 1694 → 1475 | 1826 → 1605 |
| 入档最长主线程任务 | 1674 → 1457 | 1805 → 1583 |
| 入档链接状态查询次数 | 87 → 70 | 87 → 70 |
| 入档链接累计等待 | 217.6 → 203.8 | 231.8 → 222.5 |
| 二访标题 Renderer / GPU 进程 RSS（MiB） | 1087.0 / 220.5 → 1078.9 / 220.0 | 1081.3 / 208.6 → 1081.2 / 205.8 |

- 回车到首帧分别缩短 219 / 221 ms。两端 WASM 堆容量均为 494.75 MiB，未观察到稳定的开场提速或显著内存下降。GPU 进程 RSS 与显存分开统计。此次 Mac Edge 未复现历史冷启动约 7 秒的链接等待，仍缺 Windows 集显实机数据。
- Chrome 逐项比较实际链接的顶点、片元 GLSL 源码、属性绑定与变换反馈参数。标题、入档首帧、户外三个阶段的去重集合完全相同，分别为 84、154、182 种。累计链接次数分别为 84 → 84、171 → 154、205 → 188。入档首帧前的 17 次重复链接降至 0。该对照覆盖程序集合，未做逐像素对照。
- `python3 tools/lint_valley_contracts.py --with-godot` 通过 7/7，`/tmp/mv-chain.ASLebI/py/bin/python -m unittest tools/test_benchmark_web.py` 通过 16/16。隔离用户目录串行执行 Godot 无头检查 `isle_staged_startup_check`（46 项）、`isle_boot_warmup_check`（32 项）、`isle_web_runtime_check`（120 项）、`isle_weather_tide_culinary_check`（85 项）、`isle_lake_horizon_culling_check` 和 `isle_title_screen_check`（379 项），全部通过，零 `SCRIPT ERROR`。

### 3.4 启动缓冲与分配器实测（`954cdec3` → `71efb18a`）

官方 Godot 4.7.2 release Web，M4 Mac、ANGLE Metal、1320×828、DPR 1，模拟网络 50 Mbps / 40 ms。各组 PCK 和 WASM 内容哈希相同。下表为默认千禧终端开场，CPU 1×。每个新浏览器配置内先冷启动再二访，二访标题停稳后按回车。斜线分隔冷启动和二访。RSS 单位为 MiB，耗时单位为 ms。GPU 进程 RSS 与显存用量分开看。

| 浏览器与样本 | 版本 | Renderer RSS | GPU 进程 RSS | 标题停稳 | 最长主线程任务 | 二访回车到首帧 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Chrome 159 CA | 基线 | 1163.8 / 1086.5 | 211.6 / 217.8 | 15805 / 10465 | 1055 / 1055 | 1476 |
| Chrome 159 CS1 | 优化后 | 1078.5 / 1016.4 | 205.9 / 218.9 | 16008 / 10579 | 1075 / 1074 | 1506 |
| Chrome 159 CS2 | 优化后 | 1079.0 / 1001.9 | 210.1 / 222.1 | 15957 / 10659 | 1074 / 1084 | 1523 |
| Chrome 159 CA2 | 基线 | 1162.1 / 1075.2 | 207.7 / 220.3 | 15957 / 10562 | 1072 / 1071 | 1500 |
| Edge 159 EA | 基线 | 1160.6 / 1076.2 | 192.9 / 207.8 | 16226 / 10800 | 1101 / 1107 | 1588 |
| Edge 159 ES | 优化后 | 1080.1 / 1017.9 | 192.0 / 203.8 | 16207 / 11106 | 1108 / 1135 | 1622 |

Chrome 两次配对冷启动分别少 85.3、83.1 MiB，二访少 70.1、73.3 MiB。Edge 冷启动少 80.5 MiB，二访少 58.3 MiB。标题和回车入档没有稳定提速，Edge 二访标题多用 306 ms。每组堆容量均为 494.75 MiB。

**Chrome 159 户外**。启动后从入住开始模拟 CPU 4× 限速，固定种子 `20261223`、北半球和 UTC 秒 `1798257600`。下表各列均按 `CAplay`（基线）/ `CSplay`（优化后）/ `CAplay2`（基线复测）排列。帧率统计 WebGL 主画布提交，户外记录 GPU 进程 CPU，未采集其 RSS。

| 场景 | Renderer RSS（MiB） | FPS | 1% Low（FPS） | p95（ms） | p99（ms） | 最慢帧（ms） |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 静止 | 1177.5 / 1108.9 / 1194.6 | 57.65 / 57.75 / 57.68 | 11.52 / 11.49 / 11.89 | 20.2 / 20.3 / 19.8 | 22.8 / 24.4 / 22.1 | 150.8 / 149.7 / 146.1 |
| 平移 | 1188.0 / 1120.4 / 1205.8 | 54.2 / 55.72 / 58.66 | 14.95 / 17.07 / 18.3 | 22.6 / 21.5 / 20.6 | 32.7 / 27.6 / 27.3 | 98 / 99.8 / 91.3 |
| 重走 | 1163.3 / 958.8 / 1180.5 | 59.92 / 58.39 / 60.01 | 43.59 / 39.37 / 40.72 | 19.6 / 20.1 / 19.2 | 21.7 / 23.3 / 22.6 | 26.0 / 30.5 / 28.9 |
| 缩放 | 1164.8 / 960.4 / 1181.8 | 60.14 / 60.13 / 60.13 | 36.7 / 38.99 / 36.9 | 19.8 / 19.6 / 19.1 | 25.8 / 24.1 / 26.7 | 28.7 / 27.2 / 27.5 |
| 持续移镜 60 秒 | 1201.1 / 1000.8 / 1222.3 | 57.05 / 59.8 / 59.94 | 31.94 / 37.61 / 41.41 | 20.6 / 19.4 / 19.2 | 23.6 / 21.1 / 21.1 | 175.7 / 102.8 / 44.8 |

- 静止时少 68.6–85.7 MiB，三次均约 519 次绘制/帧。优化样本在重走时出现明显内存回落，60 秒移镜结束少 200.3–221.5 MiB。优化版只有一次户外样本，回落时机及长期收益需复测。同期 Renderer CPU 为 101.80 / 97.66 / 96.99%，GPU 进程 CPU 为 15.96 / 13.21 / 12.91%，每帧约 527 / 520 / 528 次绘制。入住最长阻塞 959 / 1032 / 981 ms。未确认稳定帧率或 CPU 收益。
- **WASM 堆**。独立探针 `A2nogc` 在标题停稳后约 1.5 秒遍历单线程 wasm32 的 dlmalloc 块链。494.75 MiB 线性内存容量中，在用块合计约 97.1 MiB，空闲块约 340.5 MiB。块大小含分配器开销，空闲块可供后续分配复用。容量、分配器统计与进程 RSS 是不同口径。最后一次大幅扩容发生在 `leaves_loaded → kernel_loaded`，容量由 238.50 增到 494.75 MiB，标题停稳时保持不变。现有采样不能把全部空闲块归因于这一阶段。
- **回归**。隔离快照执行 `python3 tools/lint_valley_contracts.py --with-godot` 通过 7/7。`node tools/web_shell_check.cjs` 通过，`python3 -m unittest tools/test_web_pages_chunk_cache.py tools/test_benchmark_web.py` 通过 33/33，总控复审后复跑同样通过。Godot 串行检查 `isle_staged_startup_check` 46、`isle_boot_warmup_check` 32、`isle_web_runtime_check` 120、`isle_title_screen_check` 379 项全部通过，无 `SCRIPT ERROR`。
- **总控补测**。`/tmp/mv-mem.LNngtY` 中 `base` 与 `same` 共用官方导出，仅替换 `index.js`。实挂 `index.pck` 的 SHA-256 完全一致。`canOwn / clones / slices` 从 `false / 1 / 1` 变为 `true / 0 / 0`。下载和脚本阶段分别观察到 293、30 次可见进度变化，点击无法跳过千禧终端，控制台错误与 WebGL 上下文丢失均为 0。冷标题 Renderer RSS 从 1166.9 降至 1082.8 MiB，选档入档首帧从 1106.1 降至 1035.4 MiB。`crt` 与 `selector` 截图差异仅在光标闪烁区，占 0.004%–0.005%，标题与入住实拍正常。

### 3.5 已编译依赖的重复解析（`3ee4c913`）

**实验口径**。Apple M4，macOS 27.2.1，ANGLE Metal，1320×828，DPR 1，网络模拟 50 Mbps / 40 ms。A 与 B 都从 Godot 4.7.2 源码构建，使用 Emscripten 4.0.9、`threads=no lto=thin`、默认模块和 `71efb18a` 加载路径，B 额外应用依赖解析补丁。实测统一挂载上一轮官方导出的同一 PCK，避免独立导出时 102 个 `.scn` 文件的字节差异。引擎 JS 与音频工作线程文件相同。A / B 的 WASM 原始大小为 39,646,612 / 39,647,689 字节，压缩后为 10,067,232 / 10,068,128 字节。官方模板单列在 `official-manifest.json`，不混入 A/B 计时。

**峰值定位**。官方模板在 `leaves_loaded → kernel_loaded` 期间读取 120 个不同脚本，含内核和 119 个依赖。末次扩容前在用块约 401.3 MiB，空闲仅 0.2 MiB，其中 224、232、240 字节三档在用块合计约 236 MiB。内核加载完成后在用块降至 73.5 MiB。自编 A / B 独立插桩复核了块链起点、终点与总量，内核期间最后一次扩容前在用块为 401.3 / 227.6 MiB，内核加载后为 73.5 / 73.3 MiB，标题停稳时为 97.0 / 96.8 MiB，空闲块为 340.5 / 160.0 MiB。扩容前采样不等同于绝对峰值，诊断数据与正常计时分开。

**默认开场**。CPU 1×。Chrome 159 按 A/B/B/A 顺序，Edge 159 按 A/B 顺序，每次使用独立浏览器配置，冷启动后在同一配置二访并按回车。斜线表示冷 / 暖，RSS 单位 MiB，耗时单位 ms。内核耗时取 `leaves_loaded → kernel_loaded`，最长任务统计开场主线程。

| 样本 | Renderer RSS | GPU 进程 RSS | 内核耗时 | 预览就绪 | 标题停稳 | 最长任务 | 二访回车至存档就绪 / 首帧 / 最长任务 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| C0 A | 1077.3 / 1015.6 | 212.4 / 220.3 | 1057 / 1057 | 14095 / 8730 | 15862 / 10482 | 1059 / 1058 | 740 / 1515 / 1478 |
| C1 B | 893.4 / 831.1 | 207.8 / 223.1 | 847 / 845 | 12545 / 7157 | 14295 / 8923 | 848 / 846 | 685 / 1460 / 1431 |
| C2 B | 893.4 / 828.1 | 206.1 / 222.8 | 844 / 840 | 12501 / 7128 | 14267 / 8859 | 846 / 842 | 670 / 1430 / 1412 |
| C3 A | 1078.5 / 1017.7 | 209.0 / 220.1 | 1073 / 1100 | 14144 / 8902 | 15912 / 10636 | 1075 / 1101 | 736 / 1496 / 1465 |
| E0 A | 1078.5 / 1016.2 | 194.3 / 208.1 | 1098 / 1101 | 14422 / 9060 | 16189 / 10810 | 1100 / 1103 | 732 / 1562 / 1545 |
| E1 B | 894.0 / 830.9 | 192.5 / 204.3 | 874 / 875 | 12750 / 7400 | 14517 / 9148 | 876 / 877 | 684 / 1513 / 1494 |

Chrome 两组冷标题分别少用 183.9、185.1 MiB，提前 1567、1645 ms 停稳。Edge 冷标题少用 184.5 MiB，提前 1672 ms。三组二访回车至首帧分别缩短 55、66、49 ms。

**分阶段堆容量**。A 各阶段均为 494.75 MiB。B 默认冷暖标题均为 286.25 MiB，默认标题回车首帧的独立采样仍为 286.25 MiB。单独从选档页新建家园后测得 343.5 MiB，固定种子户外全程也是 343.5 MiB。选档入档诊断在首帧标记后等 450 ms 并截图采样，Renderer RSS 为 1068.3 → 887.1 MiB，GPU 进程 RSS 为 258.8 → 259.3 MiB。

**Chrome 户外**。`Cplay`（A）与 `Cplay1`（B）各一次，固定种子 `20261223`、北半球、UTC 秒 `1798257600`。启动 CPU 1×，从入住到户外模拟 4× 限速。选档页 Renderer RSS 为 682.4 → 622.1 MiB，固定种子直入加载最长任务为 5266 → 4807 ms，入住最长任务为 994 → 914 ms。下表按 WebGL 主画布提交统计，所有列为 A → B。GPU 进程 RSS 不等于显存。

| 场景 | Renderer RSS (MiB) | GPU 进程 RSS (MiB) | Renderer CPU (%) | GPU 进程 CPU (%) | FPS | 1% Low | p95 (ms) | p99 (ms) | 最慢帧 (ms) | 绘制次数/帧 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 静止 | 1106.1 → 980.8 | 277.0 → 276.5 | 94.36 → 94.24 | 12.01 → 12.12 | 57.64 → 57.7 | 12.08 → 12.03 | 19.8 → 20.1 | 22.5 → 23.2 | 143.0 → 143.1 | 519.0 → 519.0 |
| 平移 | 1113.8 → 992.3 | 287.4 → 287.0 | 99.87 → 99.16 | 13.78 → 13.74 | 58.09 → 58.61 | 17.42 → 18.15 | 21.1 → 21.2 | 28.6 → 27.5 | 91.5 → 92.5 | 512.7 → 514.0 |
| 重走 | 1088.4 → 962.3 | 288.8 → 288.4 | 98.29 → 98.02 | 12.72 → 12.74 | 60.01 → 59.99 | 42.74 → 41.15 | 19.3 → 19.6 | 21.8 → 22.2 | 28.1 → 31.1 | 518.0 → 521.5 |
| 缩放 | 1089.8 → 963.6 | 288.9 → 288.5 | 92.05 → 92.25 | 11.4 → 11.48 | 60.2 → 60.06 | 38.61 → 36.83 | 20.1 → 19.9 | 25.9 → 26.5 | 25.9 → 27.8 | 425.7 → 429.9 |
| 持续移镜 60 秒 | 1131.5 → 1007.6 | 290.4 → 292.0 | 96.99 → 97.19 | 12.7 → 12.82 | 59.91 → 59.95 | 41.87 → 42.09 | 19.2 → 18.9 | 20.9 → 20.6 | 44.1 → 42.8 | 523.3 → 525.6 |

户外各阶段 Renderer RSS 少用 121.5–126.2 MiB，60 秒移镜结束时少用 123.9 MiB。单组样本中的 CPU、帧率和绘制次数有小幅双向波动，尚无稳定改善证据。

**等价和回归**

- 两侧挂载 PCK 的 SHA-256 一致，均为 `canOwn=true, clones=0, slices=0`。千禧终端下载 / 脚本阶段可见进度值分别为 A 291 / 30、B 295 / 28，点击未跳过开场。无控制台错误或 WebGL 上下文丢失。标题按钮区和入住表单区逐像素一致，进度、动画与雪景时相不同，整帧截图存在差异。
- 官方、A 与 B 的真实 Web 导出均已加载全部 283 份游戏脚本，并逐一通过 `can_instantiate()` 检查。专门用例实际执行了默认参数、跨行数组、嵌套类、单行函数、推断返回类型、闭包、跨帧协程和文件末尾函数。正式构建脚本导出的 WASM 与候选模板字节一致。
- 两侧 35 组音色 PCM 共 2,676,132 字节，逐组长度和 SHA-256 全部相同。比较实际链接的顶点与片元 GLSL、属性绑定和变换反馈参数，标题 / 入档首帧 / 户外分别有 84 / 154 / 187 种程序，两侧集合差异均为 0，累计链接 84 / 154 / 194 次。
- `node tools/web_shell_check.cjs` 通过，`python3 -m unittest tools/test_web_pages_chunk_cache.py tools/test_benchmark_web.py` 通过 34/34。隔离串行 Godot 检查 `isle_staged_startup_check` 46、`isle_boot_warmup_check` 32、`isle_web_runtime_check` 120、`isle_title_screen_check` 379 项全过，无 `SCRIPT ERROR`。`python3 tools/lint_valley_contracts.py --with-godot` 通过 7/7。总控对照引擎源码复审，并独立复跑 Python、Web 壳层及契约门禁，全部通过。

### 3.6 语法节点方法签名减脂（`3ee4c913` → `f599fad0`）

**实验口径**。同 M4 Mac / macOS 27.2.1 / ANGLE Metal / 1320×828 DPR 1 / 50 Mbps 40 ms，Godot 4.7.2 + Emscripten 4.0.9 单线程 ThinLTO 默认模块，对照 A 为 `3ee4c913` 带补丁模板（`method/control.zip`），候选 B 仅叠加 `DataType::method_info` 限定 `TOOLS_ENABLED`（`method/web_nothreads_release.zip`），挂载同一 PCK/JS/音频工作线程。

| 样本（1× 默认开场，冷 / 暖） | Renderer RSS (MiB) | GPU 进程 RSS (MiB) | 内核耗时 (ms) | 标题停稳 (ms) | 最长任务 (ms) | 二访回车至首帧 / 最长任务 (ms) | WASM 堆 (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| C0 A | 889.6 / 831.4 | 208.1 / 218.0 | 845 / 845 | 14398 / 8949 | 847 / 847 | 1441 / 1412 | 286.25 |
| C1 B | 853.3 / 791.1 | 207.6 / 222.4 | 812 / 825 | 14109 / 8731 | 814 / 826 | 1407 / 1378 | **238.50** |
| C2 B | 854.7 / 787.3 | 206.6 / 222.2 | 815 / 822 | 14102 / 8809 | 817 / 823 | 1421 / 1403 | **238.50** |
| C3 A | 892.4 / 827.4 | 208.8 / 220.0 | 844 / 844 | 14344 / 8997 | 845 / 846 | 1420 / 1402 | 286.25 |
| E0 A | 895.6 / 845.1 | 190.8 / 200.9 | 884 / 875 | 14638 / 9151 | 885 / 878 | 1495 / 1476 | 286.25 |
| E1 B | 852.9 / 789.2 | 192.5 / 203.1 | 846 / 850 | 14429 / 9043 | 848 / 852 | 1478 / 1456 | **238.50** |

- Chrome 冷 / 暖标题 Renderer RSS 分别再降 36–39 MiB / 40 MiB，冷停稳快 242–289 ms；Edge 冷 / 暖降 42.7 / 55.9 MiB，冷停稳快 209 ms。标题停稳堆在用块持平（~96.5 MiB），空闲块由 160.3 降至 119.4 MiB。
- **Chrome 固定种子 4× 户外**（`seed 20261223`，`Cplay` A → `Cplay1` B）：户外 WASM 堆由 **343.5 → 286.25 MiB**，选档 RSS `614.2 → 595.5 MiB`，入住最长阻塞 `902 → 885 ms`；五场景 Renderer RSS 全线低 51–57 MiB：静止 `990.7 → 933.7`、平移 `998.6 → 945.9`、重走 `969.8 → 918.7`、缩放 `971.1 → 916.4`、60 秒连续移镜 `1013.1 → 958.0 MiB`（双侧 `59.95 FPS`，GPU 进程 RSS `298.5 → 294.2 MiB`）。独立 CDP `gpu/angle/metal` 显存分配采样标题 `75.08 → 76.70 MiB`、固定户外 `109.44 → 113.58 MiB`，无显存下降证据。

### 3.7 二进制词法缓冲按需解码（`f599fad0` → `f1c931a0`）

**实验口径**。同 M4 Mac / macOS 27.2.1 / ANGLE Metal / 1320×828 DPR 1 / 50 Mbps 40 ms，同工具链同默认模块同 PCK，对照 A（`tokens/control.zip`）逐字节等同 `f599fad0` 模板，候选 B（`tokens/web_nothreads_release.zip`）仅叠加 8 字节紧凑 `BinaryToken` 与按需解码。实际 283 份游戏脚本共 3,227,440 个词法项（内核占 288,758 项）。

| 样本（1× 默认开场，冷 / 暖） | Renderer RSS (MiB) | GPU 进程 RSS (MiB) | 内核耗时 (ms) | 标题停稳 (ms) | 最长任务 (ms) | 二访回车至首帧 / 最长任务 (ms) | WASM 堆 (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| C0 A | 851.4 / 787.4 | 207.8 / 224.3 | 813 / 812 | 14169 / 8741 | 814 / 814 | 1457 / 1426 | 238.50 |
| C1 B | **832.7 / 765.2** | 207.8 / 220.2 | **762 / 773** | **13669 / 8356** | **764 / 775** | 1435 / 1412 | 238.50 |
| C2 B | **830.8 / 766.2** | 207.7 / 221.6 | **746 / 747** | **13639 / 8164** | **748 / 750** | 1408 / 1378 | 238.50 |
| C3 A | 854.4 / 787.0 | 208.7 / 219.4 | 817 / 817 | 14113 / 8754 | 818 / 818 | 1409 / 1384 | 238.50 |
| E0 A | 852.2 / 789.8 | 192.4 / 203.7 | 846 / 846 | 14388 / 8997 | 847 / 848 | 1484 / 1465 | 238.50 |
| E1 B | **836.9 / 775.2** | 196.8 / 203.3 | **777 / 779** | **13814 / 8454** | **779 / 781** | 1468 / 1437 | 238.50 |

- Chrome 冷 / 暖标题 Renderer RSS 再降 19–24 MiB / 21–22 MiB，冷停稳再快 444–530 ms，暖停稳快 385–590 ms；Edge 冷标题降 15.3 MiB、冷停稳快 574 ms。标题停稳堆上限保持 238.50 MiB，空闲块由 119.4 进一步压低至 **99.5 MiB**（在用块仍约 96.5 MiB）。
- **Chrome 固定种子 4× 户外**（`seed 20261223`，`Cplay` A → `Cplay1` B，户外 WASM 堆保持 286.25 MiB）：选档 RSS `596.1 → 582.9 MiB`，入住最长阻塞 `896 → 867 ms`；五场景 Renderer RSS 再降 11.3–21.5 MiB：静止 `918.2 → 906.0`、平移 `929.4 → 918.1`、重走 `905.7 → 885.7`、缩放 `906.4 → 886.8`、60 秒连续移镜 `949.7 → 928.2 MiB`（双侧 `59.95 FPS`，1% Low `41.55 → 41.63`，GPU 进程 RSS `293.6 → 289.8 MiB`）。独立 CDP ANGLE/Metal 固定户外分配 `115.69 → 115.47 MiB`，无稳定显存收益。
- **两批全套无损验收与总控独立复审**：
  - 全部 283 份游戏脚本加载与 `can_instantiate()` 通过，新增 `Callable`/默认参数/`Signal`/反射及 257 项大索引、中文、`StringName`、`NodePath`、64 位整数、负浮点与 `NAN` 真实 Web 解码回归全过；
  - 固定同种子四次捕获的标题 / 入档首帧 / 户外着色程序集合均为 **84 / 154 / 169** 零差异，35 组 PCM 共 2,676,132 字节 SHA-256 全同，挂载 PCK 哈希一致、进度可见、千禧终端不可点击跳过、按钮与入住表单逐像素一致；
  - 34/34 Python 单测、`web_shell_check.cjs`、5 套串行 Godot 回归（含 `isle_staged_startup_check` 46/46）及 `python3 tools/lint_valley_contracts.py --with-godot` 7/7 全部通过（总控已对照 Godot 4.7.2 原版源码逐行复审并独立复跑全部门禁与单测）。

---

## 4. 未完成事项与下一步第一条指令

**下一轮先以 `f1c931a0` 带补丁模板作为新基线（`renders/web-perf-handoff-20261231/tokens/web_nothreads_release.zip`），只改变模块配置。** 从项目根目录执行 `git status -sb && git log -3 --oneline && (cd renders/web-perf-handoff-20261231/tokens && shasum -a 256 -c template-checksums.txt)`，核对第 3.6–3.7 节与 [本机调研](renders/web-perf-handoff-20261231/oss-research.md)。

1. 审核 `tools/godot_templates/custom.py` 的模块引用和运行期能力，先用 `profile=` 显式加载配置，核实编译日志和实际启用模块。再把 `.gdbuild` 类裁剪作为独立变量。以原始 WASM 小于 24 MiB 为探索目标。逐项核对文字排版、字体、导入资源、联机、音频与光影，复跑真实 Web 依赖检查、同包冷暖启动、回车首帧、入住和固定种子户外。不能证明无损的裁剪不合入。
2. 在体积允许时，单独测带内容指纹的原生 WASM 响应、V8 代码缓存命中和壳层流式解压成本，保留逐块进度与异常回退。另做一组收紧 Emscripten 堆增长步长或上限的实验，记录扩容次数、触发阶段、在用块、空闲块、RSS 和最长任务（当前标题空闲块已压到 99.5 MiB，继续缩减堆增长余量或户外 286.25 MiB 触发峰值有望再降一档线性内存）。
3. 继续拆分户外约 513–527 次/帧绘制的来源，复查 `isle_kernel._process`、`commit_op` 和首次移镜尖峰。补齐多轮长挂、切档、室内外、菜单、自动保存和多居民回归，最后在 Windows 集显实机的 Chrome / Edge 复测启动、着色器等待、入住及持续移镜。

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

4. **31,803 行内核多层继承拆分已证伪**。隔离原型将内核和场景物件脚本分层继承，按依赖分帧加载。Chrome 1× 冷 / 暖最长停顿 1056 / 1045 → 747 / 752 ms，但开场停稳 15878 / 10319 → 20203 / 14803 ms，多等 4325 / 4484 ms。4× 冷 / 暖停稳也从 39591 / 34552 增至 57547 / 56381 ms。原型未合入，不要以缩短单次停顿为由重复该方案。

5. **保留 WASM 流式编译**。同一隔离原型只切换编译方式（`mem/CB.txt` 流式 → `mem/Carray.txt` 整包），Chrome 冷 / 暖标题 Renderer RSS 从 1086.2 / 1041.3 增至 1124.6 / 1069.8 MiB，标题停稳从 15919 / 10486 增至 15939 / 10564 ms。整包方案未合入。去掉未消费的克隆也不会自动恢复 V8 原生代码缓存，壳层和 Godot 仍会构造新的 Response。

6. **Godot 4.7.2 编译配置**。旧工作流的 `custom_py=` 未被 SCons 读取。要启用模块裁剪，使用 `profile=` 指向配置文件，或将 `custom.py` 放到引擎源码根目录。不要把本轮结果归因于模块裁剪。模板变更后重新核对分配器起点对齐、相邻块占用标志、块链终点与总长度，旧官方模板探针不能直接套用。

7. **依赖解析位置记录**。首版跳过函数体时漏掉 `complete_extents(body)`，实机冷启动报 `Parser bug: Mismatch in extents tracking stack.`。已在 `3ee4c913` 补齐父函数、位置初始化与收尾，失败样本剔除。后续改动要检查浏览器控制台并执行完整开场。

### 5.3 会话交接与多 Agent 硬守则（`pirten/gpt-6.3-astra` 必守）

- **严禁上下文压缩（本站不支持，触发会直接 HTTP 400 中断）**，严禁中途换模型，严禁在任何输出、日志、测试或交接文件中写入密钥、Token、私钥或隐私信息。
- **提前在 75% 交接**：持续自估调用次数、助手轮数和输入上下文，任一项接近 **75%** 或收到 `X-Pirten-Handoff-Status: warn` 时立刻停止开启新实验，把最小改动收尾到可编译状态，覆盖更新项目根目录 `HANDOFF.md`（完整填写本 5 节），随后直接停下并通过 `t3_thread_send` 通知总控 `0b6a5036-e449-45c9-833b-809f311e4beb`（附下一轮可直接复制的开场白）。
