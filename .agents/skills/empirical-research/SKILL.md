---
name: empirical-research
description: >-
  Evaluates and tests new gameplay, UI/UX, rendering, 3D/voxel craft, performance, AI Agent, or multiplayer ideas in MaiValley by cross-checking design-principles and project-goals first, then running the smallest possible isolated empirical probe (<1s-15s) before full implementation. Use whenever proposing, prototyping, or validating any new idea, refactor, shader tweak, or optimization hypothesis.
---

# MaiValley 实证检验工作流（双技能过筛 + 最小规模测试先行）

本技能用于检验 `MaiValley` 中的任何**新想法、重构方案或性能优化假设**，根治历史上「一口气铺开改多文件，结果因漏查双着色器、三态混淆、子网格越界、脱离基础闭环或假绿测试而在复审/实玩时连返 4–11 轮甚至整套推翻」的沉疴。核心铁律只有两条：

1. **未做代码考古与双技能过筛，不动业务代码**：先查既有模块、远端真实协议与 `git log`，再用 [design-principles](../design-principles/SKILL.md) 和 [project-goals](../project-goals/SKILL.md) 筛掉错方向。
2. **最小可证伪探针先行（Smallest Falsifiable Probe First）**：在写复杂 UI 或铺开改多文件前，先用 **`0.2 – 15 秒`、隔离 `TMP_HOME`、单个实体 / 单块 `16×16` acre / 单张接触表 / 单幕双渲染器** 跑出真实的 `Before → After` 数据、拼图或短 `.mp4`。

---

## 第一步：代码考古 + 双技能「10 问防返工预检」

动手前先读取 [design-principles/SKILL.md](../design-principles/SKILL.md) 与 [project-goals/SKILL.md](../project-goals/SKILL.md)，写出 **4 行假设卡**（`可证伪假设` · `对齐原则` · `主观测指标 + 2 项防退化护栏` · `最小探针命令`），并逐条核对历史上退回率最高的 **10 问预检**：

1. **复用、工艺零降级与仪式守护**：仓库是否已有可复用的 `valley_*.gd` / `isle_*.gd` 生成器或 `1m` 基础体素原语（禁写取模假桩、5 预设伪通用器、断头大预制件或未接线孤立脚本，禁将实体展厅原地直购降级为纯 UI 商城，禁把开发 Demo/白嫖目录/测试角色带入正式新档）？若拟删简现有界面，是否已查 `git log` 与 `maivalley-gameplay.md` 确认**不是**用户确立的标志性体验（如 `IsleTitleScreen` 千禧显示器冷启动 → 无框字标 3D 知更鸟 → 实景码头卡带选档）？
2. **原语涌现、反官僚与同角色三态边界**：能否由既有物品/设施原语组合涌现而**不单建**心情分/好感分/冷战/约会状态机、家庭公账/室友投票表决/接管开关或切菜拉扯 QTE？在「Agent 在线 / 无 Agent 离线模拟（每小时 `<=2` 次、短消遣不重置主空闲计时、零反哺习惯权重、零预设台词） / 游戏关闭（零劳动/腐坏/饱腹扣减）」三态下边界是否全清？
3. **定容预算与空间/侧文件「八大接缝」**：是否严守 `IsleSave v9 == 34` 持久模块、`MODAL_DEFS <= 34`、`APPS == 16`？新空间或新资源是否对齐八大接缝（`IsleTileNav` 快路径、拆改清 X-Ray/外围/床引用、Undo 元数据、串门白名单、`validate_state` 免许可一致性、碰撞同源 + 体素只读 `voxel_terrain_datum_y`、失焦清预览、`*.mid,*.fstep` 导出过滤 & CAS 三链 GC/备份/导回）？地形/跨日改动是否验证了**成片可建宅地矩形**、全水系分帧 `cancel()` 与**受保护渡口起点 + 搁浅物（`stranded`）自动迁回**？
4. **多角色解耦、单身唯一与室内「三态分离」**：当 `controlled_cid != "clover"` 时是否零串档、跨室内外/海港零克隆分身、`sleep/rest/swim/casting` 与**手持工具唯一生效**全局互斥？是否严格区分了 `is_interior_active()`（可见舞台）、`indoor_world.is_indoors(cid)`（物理在屋）与 `view_cid`（镜头跟随），确保居民 A 寻路不强拉受控居民 B 出屋、他人进屋不冻结室外钓鱼/游泳计时？
5. **惰性 Getter、离树道具与异步持久化生命周期**：只读/户外/停机路径是否**只读 `_has_live_interior_stage()` / `_interior_stage`**（绝不碰 `k.interior_stage`）？离树 `_standby_source_actor` 子道具与附属 `SubViewport` 是否成对销毁、移除 `Variant :=` 隐患？Web `IDBFS` 完成音效与切槽是否严格等静态 `write_token` 确认且 `close_modal()` 锁存 `_closing_confirmed_slot_id`？多包联机赠礼是否在 `drop_claimed` 时先原子落盘待交付表？
6. **双卡通着色器、亮暖工坊底与室内外物理隔离**：改动不透明材质是否**同时同步 `toon_palette_opaque.gdshader` 与 `toon_palette.gdshader`** 并用 `RenderingServer` 查活跃 uniform？`gl_compatibility` 环境光是否绑 `RenderingServer.get_current_rendering_method()`、`toon` 色阶舞台 `<= 1` 盏平行光、嵌入式 3D 预览用独立 `_preview_mat_pool` + **亮暖/石板底（禁明亮弹窗内挖 `#463E39` 暗黑深龛）**？进室内是否归零风摆/天气粒子/风声、关灯/熄火是否三同步 `OmniLight3D`+`emission`+粒子？
7. **`-28.5°` 舞台、联排退台/盲窗与真实网格射线**：站/坐是否在南檐 `1.5m / 2.9m` 内、高空物在 `~17m` 纵深视域内、公共大室内 `26×20m` 一屏全览且 `100%` 座位相机射线可点、户外对话横向 `|Δx| >= 1.15m`？盛具是否有 `_add_hollow_ring` 凹腔、坡顶透视有 `0.18m` 圈梁封顶、联排满足**南北 6 档退台 + 室外封火墙 ↔ 室内盲窗暖光书龛同步 + `Preview == Built` 当帧热刷新**、坐卧挂点经真实网格射线校验 `<= 0.01m`？
8. **结构减法、载体直白文案与四档逻辑 `uipx`**：能否压为单键 Toggle/Slider、收折输入栏、固定视口边缘施工栏、去自明屋名/工坊大标题行、收低频入口进 `掌机`（保 `出售物品` 一级直达、空槽直点新建禁双主按钮、固定 `30s` 持久撤销）？卡带等拟物是否保持直白存档文案、任务/贷款明写具体目标与账目（低压力≠谜语人）、天气读实况 `_resolve_live_weather_id()`？`440×276 uipx` 下是否从底栏逆扣 `20–22 uipx` `_feedback_rect` 错误带、子网格总宽 `<=` 内净宽、全词表字形 `100%` 有墨迹、用 `M.text_baseline_y` 光学居中、3D 缩略图走 `4× SSAA` / 3D `3/4` 零裁切？
9. **手势安全、单步 Undo、全属性脏检与静夜声景**：双击首项是否永久排除破坏性/交易/离岛项（防第 4 次双击误砍树）？HUD 触控是否按 `touch_index` 闭环且不误杀小地图？滑条是否松手仅记 `1` 步 Undo 配单调音高棘轮声且零重响？零空闲重绘脏检是否覆盖文本/图标/色调全属性？风声 `< 200 Hz` 能量是否 `<= 3%` 且晴/雪夜零常驻轰鸣？
10. **底层四入口守卫、零宽容校验与跨时区安全**：跨区双向旋转承托（含大桌反向覆盖活跃小桌游盒）是否下沉封住 UI/本地/Agent/草案四入口？`harbor_gift` `0 G` 是否穿透全 8 条加工/建造链？`from_dict` 遇缺子字段/`NaN`/小数/路径遍历 ID 是否 `100%` Fail-Closed 切 `read_only`、循环活动零套利、清场用显式野生白名单？串门跨 `05:00` 是否绝不污染访客本岛日历、协助档禁伐树、`handleHello` 先检 `MAX_USED_NONCES` 再删 `grace_sessions`、外部远端协议已 `Step 0` 实证握手？

---

## 第二步：先运行最小规模的隔离测试（Tier 0 → Tier 2）

> **隔离、反假绿与进程卫生五铁律**：
> 1. **环境零污染**：一切探针必绑 `TMP_HOME="$(mktemp -d)"` 及 `XDG_*` 隔离并传 `-- --no-resident-gateway`，测试前后硬断言本机 `audio_settings.json` 字节 `1:1`（严禁污染真实存档或把测试离线假台词写入默认档），结束即删 `TMP_HOME`；
> 2. **零假绿硬判**：外层脚本必须同时断言**退出码 `== 0` 且日志 `SCRIPT ERROR` 行数 `== 0`**（防止中途异常中止仍打印 `fail=0`），默认禁靠 `--fixed-fps 60` 掩盖真实帧步缺陷；无 `.godot/` 的冷沙箱/worktree 必先跑一次 `--headless --import --quit` 预热；
> 3. **桌面窗口零堆积 & 禁无头空截图/CUA 点编辑器**：启动任何图形探针或预览窗前**必须先结束旧的测试/预览 Godot 进程**（桌面至多留 `1` 个最新预览窗）；`--headless` 下视口纹理恒为空，图形抓图必须直起命令行窗口化进程在 `await RenderingServer.frame_post_draw` 后截取，严禁用桌面 GUI 自动化去点编辑器；
> 4. **串行套件与并发快照预检**：`isle_perf_smoke_check.gd`、`isle_nintendo_pathfinding_check.gd`、`isle_hud_phone_dblclick_r34_check.gd`、`isle_staged_startup_check.gd` 4 套时间敏感探针必单独串行跑；多线并行开发提交前，先在仅含 `HEAD + 本次待提交文件` 的 `/tmp` 独立快照目录跑通门禁（改动 SDK/MCP 时 `cmp` 校验 `MaiValley-Agent.zip`）；
> 5. **探针必打复现条件**：修旋转闪烁必转镜头多角抓帧、修联机弹窗必挂真 UI 窗、修开档选档必走真实 3 槽入口（禁拿 `--isle-skip-onboarding` 或无关测试套充数）。

### Tier 0：亚秒级单门禁、协议握手、字形与双端快检（`0.1 – 3 s`）

```sh
# 1. 按改动面单点秒测机械契约（M1 纯黑 | M2 视口/字体/WebGL2 | M4 三端动词/色带 | M5 .uid/存档链/禁词 | M6 反Slop/字号/双层图标 | M8 配表/0耐久/MODAL_DEFS/Web原生API守卫）
python3 valley/tools/lint_valley_contracts.py --no-godot --only M6

# 2. Web 壳层触控/焦点/反截断 & .gzp <24MiB 分片缓存 & 脚步声 .fstep 无损核验
node valley/tools/web_shell_check.cjs
python3 -m unittest valley/tools/test_web_pages_chunk_cache.py
python3 valley/tools/pack_footsteps_zstd.py --verify

# 3. 网关 WS 中继/SDK/MaiBot 单测（对接远端服务前先做 Step 0 真实端点最小握手验证）
python3 -m unittest valley/tools/test_ws_relay_and_sdk.py
pytest valley/tools/maibot_plugin/maivalley_companion/tests

# 4. Harbor Worker / 桌游双端黄金回放 + room_busy 保宽限与弹性限流单测（/tmp 隔离，仓库零 node_modules）
TMP_W="$(mktemp -d)" && mkdir -p "$TMP_W/tools" "$TMP_W/godot/assets/tabletop" \
  && cp -R valley/harbor-worker "$TMP_W/harbor-worker" \
  && cp valley/tools/tabletop_parity_fixtures.json "$TMP_W/tools/" \
  && cp valley/godot/assets/tabletop/starter_tidebridge.json "$TMP_W/godot/assets/tabletop/" \
  && (cd "$TMP_W/harbor-worker" && npm ci --prefer-offline --silent && npx vitest run) \
  ; rm -rf "$TMP_W"
```
*(新增中文词条时加跑主点阵字库与 `12px` 气泡图集 `100%` 墨迹扫描；维护文档时直接用脚本核对代码内 `MODAL_DEFS` / `APPS` / 数据表条数，禁抄旧提交说明。)*

### Tier 1：单实体端到端与破坏性对抗微探针（`3 – 10 s`）

**搭复杂界面前，先在无头单脚本里跑通最小因果与破坏性证伪（外层校验 `SCRIPT ERROR == 0`）**：

```sh
TMP_HOME="$(mktemp -d)"
OUT_LOG="$TMP_HOME/run.log"
HOME="$TMP_HOME" XDG_DATA_HOME="$TMP_HOME/d" XDG_CONFIG_HOME="$TMP_HOME/c" XDG_CACHE_HOME="$TMP_HOME/k" \
  /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy \
  --path valley/godot -s tools/<single_target_check>.gd -- --no-resident-gateway >"$OUT_LOG" 2>&1
RC=$?; cat "$OUT_LOG"; grep -q "SCRIPT ERROR" "$OUT_LOG" && exit 1; rm -rf "$TMP_HOME"; exit $RC
```

1. **实物守恒、`0 G` 毒丸、两阶段防丢礼与零宽容坏档探针**（经济/存档/联机想法必跑）：
   - **原子回滚与无套利**：注入写盘失败断言「钱包+库存+坐标+256 收据+`facts`」全回滚；循环活动回收总价 `< 成本`；施工清场仅删显式野生白名单；手持工具唯一生效、`sleep/rest/swim/casting` 动作互斥、3 槽满导入返 `slots_full`；
   - **`0 G` 八链与反向承托四入口**：输入 `harbor_gift: true`（含自由创菜跨未锁仓直取，断言锁定格零扣、耐储果酱 `100h` 零腐坏）成品恒 `0 G`；以 `4×3` 大桌反向覆盖 `2×2` 活跃桌游盒（锚点在盒外），断言 UI/本地/Agent/草案四入口全拦；串门跨 `05:00` 访客本岛日历零变、访客共装仅可收本人 `placed_by_fp`；模拟 `drop_claimed` 后断网重启，断言待交付表留存续传零丢件；
   - **嵌套坏档篡改**：删 `residents.by_id.clover.wallet` 或注入 `NaN`/小数坐标/负代际/大小写冲突 ID，断言 `100%` `read_only == true`。
2. **多居民室内「三态分离」、离线节律与 `WeakRef` 切档零泄漏探针**（角色/AI/自主想法必跑）：
   - `clover` 户外游泳或主屋站读，切 `view_cid` 纯看次宅或设自由镜 `""`，断言游泳不中断、站读走动必清书本、他人进屋不冻结室外钓鱼/游泳计时、居民 A 寻路不拉受控居民 B 出屋、跨室内外/海港零分身、户外只读后 `k._interior_stage == null`；
   - 以 `0.1s` 真实步长跑 `360s` 离线自主（加 `24h/7d` 加速与关机 `12h` 重开）：断言 `>=3` 类短消遣、`299..360s` 准点启首日程、每小时 `<=2` 次、手帐/档案/习惯权重零变动、气泡底层零预设台词、注入旧代迟到 `aborted("blocked")` 绝不误睡；
   - 连续跑 `3..6` 轮切档 + 桌宠待机镜像后 `shutdown_kernel()`，断言旧 `IsleSession`/`IsleTileMap` `WeakRef == null` 且退出 `0` ObjectDB/RID 泄漏；Web `IDBFS` 模拟「聚焦 `slot_1` → 导入 `slot_2` → 立即 `close_modal()` 淡出 → 中途回执」，断言回执前零音效、淡出后标题仍锁 `slot_1` 不跳档、空槽预览 `0` 居民。
3. **空间几何、成片地貌、`60` 天搁浅与全座位射线探针**（地形/建筑/室内想法必跑，`< 6 s`）：
   - **地貌与 60 天跨日**：单跑默认 6 样本 `isle_archipelago_reclamation_check.gd`（`~5s`）核验成片宅地矩形与 `cancel()` 零残留；在广场摆 1 盏灯连续推进 `60` 个 `day_key`，断言每日漂流瓶正常且第 `21..60` 天可达山货/贝壳 `> 0`；
   - **网格射线、门洞与联排**：实例化真实家具网格向下射线断言 `|mesh_top_y - socket.y| <= 0.01 m`；侧室门洞左↔右/后↔南互补、进入室内时室外风摆/天气粒子归零、关灯三同步（`OmniLight3D`+`emission`+粒子 == `0`）；室内全座位按 `-28.5°` 相机发射射线 `100%` 命中自身；联排跑 `isle_contiguous_buildings_check.gd` 验南北 6 档退台、盲窗拱龛、`Preview == Built` 与 `voxel_terrain_datum_y`。
4. **`/break-ui` 四档视口（含滚动子树、非空错误带、子网格净宽与单步 Undo）探针**（UI 改动必跑，`< 8 s`）：
   - 全量加载 `34` 个弹窗派发核心点击并递归进 `ScrollContainer` 子树，在 `660×414..440×276 uipx` 下同时注入 **`999,999 G` + 12 字名 + 280 字长信 + 非空 `feedback_text` 错误条 + `660→440` 动态缩窗**：断言 `truncation == 0`、`overflow == 0`、`overlaps == 0`、`grid_total_w <= inner_avail_w`（点首格 `1px` 内缘不误触关窗）、`get_ascent/descent == 0`、圆角内零直角溢色；
   - 连续跨 5 档拖滑条松手断言 Undo 仅增 `1` 步且 `slider_tick_pitch` 单调递增；同一树连双击 4 次断言不触发 `fell_tree`；离屏标合成 `ScreenTouch→Drag→Release` 后点小地图与地面均正常；等宽胶囊换字触发重绘。
5. **ABBA 同二进制性能微基准 & 音频 PCM `< 200 Hz` 探针**（性能/音频想法必跑）：
   - 单进程同构建对单块 `16×16` acre 按 `A → B → B → A` 测时与 `MEMORY_STATIC` 并硬断言结果逐字节等价（全编译速查 `lint_valley_contracts.py --with-godot --only M5` `~4s`，网格零缺陷 `--script res://tools/audit_r21_meshes.gd`）；
   - 声景/拟音输出 `3–5s` `/tmp` 前后对比 WAV 实听并计算频谱：硬断言风声 `< 200 Hz` 能量 `<= 3.0%`、晴/雪夜常驻风增益 `== 0`、混音 `0` 削波（有机拟音 1 轮合成仍显电子味立即切实录样本）。

### Tier 2：单幕双渲染器、接触表拼图与短 `.mp4` 目视探针（`8 – 15 s`，视觉 / 3D / UI / 动效必跑）

先清干净旧预览进程，再用命令行窗口化图形进程对目标单幕成对抓 `forward_plus` 与 `gl_compatibility`（正午 `12:00` + 夜晚 `21:00`，雪景加验 `>=250` 削波 `<= 0.5%`，连片/砌筑同机位连抓 **`-28.5°` 与 `-75.0°`** + 联排室内，启动/选档走真实 3 槽入口）：

```sh
TMP_HOME="$(mktemp -d)" && OUT_DIR="$TMP_HOME/shots" && mkdir -p "$OUT_DIR"
for RM in forward_plus gl_compatibility; do
  HOME="$TMP_HOME" /Applications/Godot.app/Contents/MacOS/Godot \
    --rendering-method "$RM" --audio-driver Dummy --windowed --resolution 1320x828 \
    --path valley/godot -s /tmp/mv_single_shot_probe.gd -- \
    --volatile-world --isle-skip-onboarding --no-resident-gateway --harbor-offline \
    --isle-seed=20261223 --isle-sim-utc=1798257600 --out-dir="$OUT_DIR/$RM"
done
python3 - "$OUT_DIR" <<'PY'
import sys; from pathlib import Path; sys.path.insert(0, "valley/tools")
from lint_valley_contracts import load_rgba_png, count_opaque_pure_black
root = Path(sys.argv[1])
for fp in sorted((root / "forward_plus").glob("*.png")):
    a, b = load_rgba_png(fp), load_rgba_png(root / "gl_compatibility" / fp.name)
    pb_a, pb_b = count_opaque_pure_black(a), count_opaque_pure_black(b)
    luma = lambda buf: sum(0.2126*buf.raw[i]+0.7152*buf.raw[i+1]+0.0722*buf.raw[i+2] for i in range(0, len(buf.raw), 4)) / (buf.width*buf.height)
    clip = lambda buf: sum(1 for i in range(0, len(buf.raw), 4) if buf.raw[i]>=250 and buf.raw[i+1]>=250 and buf.raw[i+2]>=250) / (buf.width*buf.height)
    dl, cl = abs(luma(a) - luma(b)), max(clip(a), clip(b))
    print(f"{fp.name}: pure_black=({pb_a},{pb_b}) |dLuma|={dl:.2f} clip250={cl*100:.2f}%")
    assert pb_a == 0 and pb_b == 0 and dl <= 3.0
PY
rm -rf "$TMP_HOME"
```

按改动类别加跑对应**单图接触表 / 动态探针**并用 `read_file` 直接肉眼完成 **6 点目视终检**：
1. **3 帧亚像素微移 & 多偏航角扫帧**（角色/生物/着色器/门窗必跑）：相机微移 `0.00 → +0.35 → +0.55 px` 输出 `4×` 放大 XOR 拼图，并用 `RenderingServer.get_shader_parameter_list` 硬断言 `toon_palette_opaque` 活跃 uniform，确认关节零分裂、`1px` 细腿保色不发黑、头顶发壳零闪；门窗/地毯按 `yaw ∈ {-18°..+18°}` 扫 5 帧零 Z-fighting；
2. **角色 `4×4` 跨款混搭 & 生态 `16 px/m` 比例接触表**（捏人/服饰/生物/植被必跑）：单图拼出 `前发 × 后发 × 帽饰` `4×4` 混搭 + 八向步态/沙发坐姿/行军床卧姿（确认无一刀竖切面、无正 M 刘海、外裙无刀削、浅色有褶线、脖子零断缝、坐卧零陷垫），或生物/树根与标准角色同比例尺侧视家族图（否决椭圆换色、顶视昆虫、蜘蛛腿蟹与悬空树根）；
3. **工坊亮底隔离、缩略图与字标/头像精度**：主世界切深夜 `23:00` + X-Ray + 室内 GI 下抓拍工坊预览，确认亮暖底色（如料理 `#F2ECE0`）温润无暗黑深龛且零夜色污染；3D 缩略图斜边无断裂、发型 `3/4` 零裁切、新物品造型 `1:1` 符名、角色头像纯头部微侧零裁切、无框字标零 `1px` 残影；
4. **`-28.5°` / `-75.0°` 透视屋顶与联排剖面**：站/坐不被南檐盖头、南墙 `+Z` 无假椭圆黑影、透视屋顶露 `0.18m` 深木圈梁阁楼封板且 1m 墙顶实心封口、联排后排门脸不被挡且室内共墙侧转为暖光盲窗拱龛；
5. **2 秒短 `.mp4` 动态审帧**（移镜/步态/坐卧/粒子/开盖动效必跑）：连采 30–60 帧压 `.mp4` 审帧，确认移镜零发糊、快捷键 `0ms`、常规弹窗 `scale == 1.0` 无整窗缩放、连续 Toast 原位扩宽、`turbo` `60 FPS` 零停更；
6. **正式开场仪式与零离线假台词**：触及启动/选档必核验「千禧显示器冷启 → 3D 知更鸟无框标题 → 空槽 `0` 人/有档全员实景码头 → 三槽卡带」完好，且全图零离线角色硬编码口语台词。

*(Tier 0–2 通过后，联机改动必跑**挂真实 UI 窗口**的 E2E：`verify_tabletop_harbor_e2e.py`、`verify_harbor_multiplayer_e2e.py`、`verify_home_visit_multiplayer_e2e.py`、`verify_home_visit_web.py`；Agent/桌宠改动跑 `verify_isle_m4_sdk.py`、`verify_agent_overhaul_e2e.py`、`verify_maibot_companion_e2e.py`，大型交互/协议里程碑解压 `MaiValley-Agent.zip` 跑 3–5 分钟**无脚本真外部 Agent 带 `look` 自由试住**。)*

---

## 第三步：对照 `project-goals` 做出三选一实证裁决

| 最小探针实测结果 | 裁决动作 | 执行要求 |
| --- | --- | --- |
| **主指标实质改善 + 8 原则零违背 + 护栏零退化** | **放行扩展（Scale Up）** | 推广至完整上下游接缝（多角色五向解耦、串门白名单、网关/SDK/MCP 三端对齐、四档逻辑 `uipx` 与 `is_reduced_motion()` 降级） |
| **方向成立，但触碰边界**（如 `440×276` 错误带重叠、`gl_compatibility` `ΔLuma > 3.0`、`toon_palette_opaque` 漏改或切面漏封口） | **原位调缝（Pivot Small）** | **停在最小探针规模**修好接缝并重跑秒级探针直至全绿，严禁带着已知缺陷扩大代码改动面 |
| **收益微弱（高复杂度仅省 `~2 MiB` 或 `< 5%` 非瓶颈耗时）、增加操作/心智负担、或违背核心原则** | **证伪放弃（Kill & Subtract）** | 立即还原试探代码并清净 `/tmp` 与临时进程，用直观产品人话（禁堆内部函数签名）汇报实测数据与放弃依据，零死代码入主线 |

---

## 第四步：机械门禁棘轮固化（防止历史错误二次返潮）

1. **转成可执行门禁**：把本次验证过的新边界直接补入对应 `valley/godot/tools/*_check.gd`（同步登记进 `valley/tools/build_all.sh`）或 `valley/tools/lint_valley_contracts.py`，严禁只写散文文档不加断言。
2. **合并前收口验证**：清理后台预览进程与临时快照，跑通 `python3 valley/tools/lint_valley_contracts.py --with-godot`（`7/7 PASS`）与受影响专项回归；前端/Web/着色器改动在真实浏览器 WebGL2 走通端到端交互。
3. **同步单一真相文档**：若刷新了性能基线或系统配额，以实测代码真值同步更新 [project-goals/SKILL.md](../project-goals/SKILL.md)、[phase_progress.md](../../../valley/docs/phase_progress.md) 与 [valley/AGENTS.md](../../../valley/AGENTS.md)（未修完的既有违背项即时记入 [TODO.md](../../../valley/docs/TODO.md)）。
