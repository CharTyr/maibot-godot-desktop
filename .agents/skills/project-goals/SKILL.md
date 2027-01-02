---
name: project-goals
description: >-
  Authoritative quantitative scorecard of MaiValley project-level and 9-subsystem metrics—with exact current baselines, enforced mechanical ceilings, 0-defect error budgets, and verification commands. Use when prioritizing optimizations, benchmarking changes, setting acceptance criteria, or pairing with empirical-research and design-principles.
---

# MaiValley 项目与子系统量化指标账本（当前值 / 目标值与硬红线）

本技能汇总 `MaiValley` 1.0 主线（`main` 主分支，2026-12-31 基线）在 `lint_valley_contracts.py`、`116` 套 `*_check.gd`、实机 GPU 双渲染器与多轮 ACP 试玩验收中锁定的真实量化指标。配合 [empirical-research](../empirical-research/SKILL.md) 评估任何新想法或优化时，以本账本作为 `Before → After` 裁决准绳；演进记录见 [phase_progress.md](../../../docs/phase_progress.md) 与 [TODO.md](../../../docs/TODO.md)。

---

## 1. 全局架构定容与零缺陷门禁（Project-Wide North Stars）

| 指标项 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| 机械契约门禁（`M1, M2, M4+M4b, M5+A/B, M6, M7, M8`） | **`7 / 7 PASS`**（`0` errors，静态 `~1 s` / 含 Godot 1-shot 全编译 `~11–13 s`） | **`7 / 7 PASS`**（`0` errors / `0` GDScript `WARNING:` / `0` `Variant :=` 解析错，`< 15 s`） | `python3 tools/lint_valley_contracts.py --with-godot` |
| Godot 专项回归全集与反假绿防线 | **`116 / 116 PASS`**（`100%`，`BUILD_ALL_JOBS=4` 隔离并行 + 串行套，无 `--fixed-fps 60` 依赖） | **`100% PASS`**（日志 `SCRIPT ERROR == 0` / `0` 静默跳过 / 测试前后 `audio_settings.json` 字节 `1:1`） | `SKIP_BLENDER=1 ./tools/build_all.sh --full` |
| 存档顶层模块 / 弹窗活性 / 掌机定容 | **`IsleSave v9 = 34` 持久 + `5` 临时 · `MODAL_DEFS = 34`（`34/34` 解析与按钮点击活性全通）· `APPS = 16`（`8+8`）** | **持久模块恒 `== 34`（`M5 Gate A`）· `MODAL_DEFS <= 34`（`0` 动作拼写哑火）· `APPS == 16`（`M8`）** | `lint_valley_contracts.py` · `isle_save_system_check.gd` |
| 3D 资产网格精度、全 SKU 辨识度与色板定容 | **`169` 资产 / `230` 网格 / `105,753` 三角面 `0` 缺陷；`palette_lookup` `39` 色带 × `5` 阶；工具/服饰/商品/节庆物全独立造型** | **退化面（`area2<=1e-7`）`= 0` · 反法线（`dot<-0.15`）`= 0` · 多偏航角共面 Z-fighting `= 0` · 不同 SKU 同模复刻 `= 0%`** | `godot/tools/audit_r21_meshes.gd` · `isle_voxel_wardrobe_check.gd` · `M4` |
| 惰性舞台/引用零泄漏、分发包与文档单一真相 | **HA-8 清零 `116` 处惰性 `interior_stage` 泄漏；6 轮切档 `WeakRef` 旧会话/地图残留 `0`；`25` 份 `.md` `0/328` 断链、`0` 外部作品比附词** | **停机懒舞台 `= 0` · 退出 `ObjectDB`/离树子道具残留 `= 0` · `MaiValley-Agent.zip` 字节漂移 `= 0` · 活文档计数偏差与外部 IP 比附词 `= 0`** | `isle_v1_ha_cozy_polish_check.gd` · `isle_save_system_check.gd` · 文档审计脚本 |

---

## 2. 跨端渲染、体素/生物像素锁与几何安全（Rendering, Voxel & Visual Parity）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| 纯黑清零、正方形像素比与移镜零撕裂（`M1, M2`） | **不透明 `#000000` `0 px`（`48/48` Metal + `13/13` Chrome WebGL2 帧）；`442×278`（有效 `440×276` → `16.0 px/m`）；`1280×720`（`width % 3 == 2`）等 4 比例 `ratio = 1.0, rt_err = 0.0`** | **全帧/全 PNG/短 `.mp4` 抽帧 `pure_black_px == 0`；任意窗口/全屏恒锁 `16.0 px/m`、零拉伸、零 `2px/4px` 裁边撕裂、零混像素 Mixel** | `lint_valley_contracts.py --only M1,M2` · `check_fullscreen_aspect.gd` |
| 主世界与嵌入式 `own_world_3d` 双渲染器等价 | **主世界昼/暮/海港 `\|ΔLuma\| = 1.01..2.63`（夜雨 `5.70`），WebGL2 冬雪 `>=250` 削波 `0.0%`；木雕 `-0.04%` · 试衣 `0.35%` · 料理亮奶油 `#F2ECE0` `-1.01%` · 桌游3D `-0.48%` · 透视屋顶 `-2.18`** | **日间与嵌入式 3D 舞台 `\|ΔLuma\| <= 3.0`、`MAE_RGB <= 8.0`、雪景削波 `<= 0.5%`；`100%` 绑 `RenderingServer` 实际后端（`0.05×/0.08×/1.08×`），亮暖/石板底（`0` 暗黑炉龛 `#463E39` / `0` 冷灰 `#E5EEF2`），独立 `_preview_mat_pool` `0` 主世界夜色/X-Ray 污染** | 双渲染器 `1320×828` 同种子 AB 抓帧 · `isle_house_renovation_check.gd` |
| 3D 体素角色分层防闪与外部方块皮肤导入 | **`UNIT_M = 0.125 m`（`2.0 px/voxel, 1.0 px/texel`）；6 档头身比 `1:1.00..1:1.25`（整落 `1 px`）；八向锁角 `{0°, ±36°, ±68°, ±135°, ±180°}`（正侧头回转 `-14°`）；发底壳偏移 `0.10 u`（`< CrownCap 8.14 u`）；外裙法向外扩 `>= 0.32 u`；4 槽发 `22+18+19+21` / 衣 `31+21+17+25+13`；皮肤 PNG `<= 96 KiB`（外观包 `<= 24 KiB`）** | **发壳/帽顶共面闪烁 `== 0` · 外裙被里裙刀削 `== 0` · 浅色纯白爆块与双重 sRGB 洗白 `== 0` · 迈步断颈漏缝 `== 0` · 皮肤炸弹放行 `== 0` · 卸载贴花 `overlays` 残影 `== 0`** | `character_maker_check.gd` · `isle_voxel_wardrobe_check.gd` · `` `mc_skin_import_check.gd` `` |
| 双卡通着色器同步、生物抗杂讯与室内外隔离 | **室外 `29/29` 生物表面 `toon_palette_opaque` ↔ `toon_palette` `RenderingServer` 活跃 uniform `100%` 对齐；`outline_post` 含 `is_thin_1px` 保色与 `crease_has_support` 门控；`instance uniform = 0` · 有符号裸 `pow() = 0` · `!IN_SHADOW_PASS` 吸附 · 卡通舞台平行光 `== 1` · 点光桌面 `<= 28` / Web `<= 6`（室内 `<= 7`）** | **亚像素微移关节分裂/色阶闪烁 `== 0` · 目录共享材质污染 `== 0` · 室内态室外风摆/雨雪萤火虫粒子 `== 0` · 无窗房日光渗漏 `== 0` · 关灯/熄火 `OmniLight3D`+`emission`+粒子残留 `== 0` · 屏内远端同伴遮挡剪影 `100%`** | `isle_critter_pixel_clean_check.gd` · `lint_valley_contracts.py --with-godot --only M2` |

---

## 3. 帧率、CPU/GPU 热点、流式与内存/CAS 预算（Performance & Memory）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| 前台连续移镜、静止帧率与多角色开销 | **前台 `turbo` 静止稳定 `60 FPS`（零 `0.16s` 跳帧；失焦 `30 FPS`）；Apple M4 420 帧移镜 `>50 ms` 尖峰 `0` 次（最慢 `36.63 ms`）；`3` 居民分房多宅单帧均 `0.230 ms` / v9 刷盘 `8.16 ms`；`8` 居民并发均 `< 50 ms`** | **基础设备连续移镜 `60 FPS`（`p95 <= 16.7 ms`, `over_25ms == 0`）；高刷设备 `120 FPS`（`p95 <= 8.3 ms`）；多宅分房单帧增幅 `< 0.5 ms`** | `benchmark_desktop.gd` · `isle_multi_resident_phase5_check.gd` |
| 相机流式预算、按季初载与全链路生成让出 | **可见地形 `2.2 ms` + 物件 `1.4 ms` + `15 m` 前瞻 `<= 1 块/帧`（与椰树/树根首次建模 `28 ms` 共享预算；冬档夏→冬冗余双建 `62 → 0 ms`；植被预筛 `-57%`）；单块重建 `< 50 ms`；`IsleGenerationBudget` 覆盖全水系/桥位后处理** | **单帧流式总预算 `<= 3.6 ms` · 跨区同步阻塞补块 `== 0` · 冬档冗余双建 `== 0 ms` · 地图生成中途 `cancel()` 残留 `== 0`** | `isle_terrain_pregen_check.gd` · `isle_season_init_and_tree_prewarm_check.gd` · `isle_archipelago_reclamation_check.gd` |
| 远景合批与不透明弹窗/静置舞台 GPU 休眠 | **湖区边界 `7.97 万` 图元（`-97.4%`，`MultiMesh 60..96`）· 海港 `-96.7%`（`MultiMesh <= 68`）；27 个不透明弹窗冻结主 3D 视口削减 `-99.18%..-99.72%` 三角面；料理/标题知更鸟静置 `0 FPS`** | **远景图元 `<= 10 万` 且实例 `100%` 守恒；不透明弹窗下主世界与静置附属 `SubViewport` 空闲重绘 `== 0 FPS`** | `isle_lake_horizon_culling_check.gd` · `isle_perf_smoke_check.gd` |
| 冒烟热路径硬时限（Apple M4，同二进制 ABBA） | **100 次平滑 A* `< 1.25 ms`（51 格 `0.31 ms`）· 200 次 O(1) 连通 `< 50 ms`（`1,268×`）· 小地图补丁 `0.18 ms` · 桌游首察打包 `200.2 → 17.7 ms`（198 件 `12.09 ms`）· 海港热返航 `2.20×` · 8 气泡 4 帧 `< 250 ms` · `5×1,500` 面 MVPM `< 250 ms` · 重复 `load_all()` `< 2.0 ms`** | **单次局部交互补丁 `< 1.0 ms` · 桌游首察打包 `<= 25 ms` · `isle_perf_smoke_check`（串行）`22 / 22 PASS`（总时 `< 2 s`）** | `isle_perf_smoke_check.gd` · `isle_nintendo_pathfinding_check.gd` |
| 冷启预热、切档泄漏与本地 CAS 六限 | **核心预热脚本 `7` 个（首绘 `-707 ms` / 内存 `-46.8 MiB`）· 户外 GLES3 净显存 `+7.2 MB` · 相框显存 `<= 0.53 MB` · 6 轮切档 `+0.022 MiB`（`0` 残留会话/地图）· 单岛序列化 `< 2 MB` · 落盘 `< 300 ms`** | **6 轮切档净增 `< 0.5 MiB`、`0` 孤儿视口；`ValleyCasStore` 磁盘 `<= 128 MB` / 内存 `<= 32 MB` / 信封 `<= 16 MB` / 压缩块 `<= 128 KB` / 解压块 `<= 512 KB` / 单包 `<= 2 MB`** | `isle_boot_warmup_check.gd` · `isle_save_system_check.gd` · `isle_keepsake_photo_check.gd` |

---

## 4. 网页端流式加载、`IDBFS` 事务与多端发版（Web & Distribution）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| Web 首屏耗时与慢网/内存基线 | M4 Chrome 159 定制模板（`17.56 MiB` WASM + `21.30 MiB` PCK + `PagedPCKFS`），40 ms / 50 Mbps，冷启动选档 **5853 ms**、热启动选档 **1181 ms**，入住最长主线程 **226 ms**，启动至进岛两轮均值峰值 **307.0 MB**，连续移镜 60 秒渲染进程物理内存中位数 **239.2 MB**（34 次采样，P95 **257.2 MB**，WASM 容量 **82.75 MiB**，**60.0 FPS** / `0` 次 >50 ms） | **本机 `_mvReady <= 2,500 ms`（定制模板 `<= 1,600 ms`）；慢网入住主线程峰值 `<= 300 ms`、选档/户外 RSS `<= 900 / 1,100 MiB`、平移超 `25 ms <= 2` 次** | `benchmark_web.py` · Chrome Metal WebGL2 实测 |
| Web v3 指纹资源与单线程 WASM | 小于 24 MiB 的 WASM 单文件直传并复用 V8 缓存，小于 24 MiB 的 PCK 在 gzip 节省不足 20% 时直传，其余大文件用 `.gzp` 分片。保留上代分片，`*.mid,*.fstep` 进入导出包 | **官方模板 `<= 30 MiB` / 定制 `<= 25 MiB`、单文件 `< 24 MiB`、灰度上代清单 404 `== 0`、自定义后缀覆盖 `100%`、`M8 #9` Web 原生 API 守卫率 `100%`、异常 URL 拦截 `100%`** | `build_web_pages.py` · `test_web_pages_chunk_cache.py` · `isle_web_runtime_check.gd` |
| Web `IDBFS` 异步持久化、焦点锁存与壳层健康度 | **静态 `IsleSave` `write_token` R1–R6 + `close_modal()` `_closing_confirmed_slot_id` 全过；`320×568..1320×828` `0` 截断；触控键 `>= 44 px`；Web Locks 互斥；iOS `'interrupted'` 恢复** | **未确认槽进入率 `== 0%` · 未确认抢播完成音 `== 0` · 关窗淡出期后台确认跳档 `== 0` · IndexedDB 断流丢物/刷物 `== 0`** | `web_shell_check.cjs` · `isle_title_screen_check.gd` · `verify_home_visit_web.py` |
| 桌面端发版体积 | **macOS `arm64` 执行体 `79 MiB`（`-51%`），配套独立 `.pck` 增量包与 `release-manifest.json`** | **单架构执行体 `<= 85 MiB`，双架构与 `.pck` 校验 `100% PASS`** | `test_build_macos_app.py` · `test_build_desktop_release.py` |

---

## 5. 千禧掌机 UI、逻辑 `uipx`、双层图标与触感动效（UI, Icons & Motion）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| 视野留白、四档逻辑 `uipx`、子网格与错误带净空 | **漫游留白 `> 95%`（离线海港 `> 96%`）；`660×414` / `640×360` / `540×360` / `440×276 uipx`（含 `ScrollContainer` 子树与非空 `20–22 uipx` `_feedback_rect`）`170/170 PASS`；顶栏跨分辨率基线偏差 `0 px`；子网格总宽 `<=` 内净宽；刻线净距 `>= 8 / >= 5 uipx`；小地图 `112:96`；滚动条 `>= 16` / 滑块 `>= 18 uipx`** | **`0` 物理像素（`>660`）错比 · 四档极限长词与报错态 `0` 截断 / `0` 重叠 / `0` 边缘误触关窗 · 同心圆角 `4→3→2→1 uipx` 内填充 `0` 直角溢色 · 末字贴右框 `< 2 uipx == 0`** | `isle_ui_text_truncation_check.gd` · `isle_title_screen_check.gd` · `isle_miles_and_scrollbar_ux_check.gd` |
| 排印墨迹、3D 缩略图、反 Slop 与开场仪式（`M6`） | **字号 `100% ∈ {12, 24, 36}`（全词表字形墨迹 `100%`，`M.text_baseline_y` 光学居中，`get_ascent/descent = 0`）· `StyleBoxFlat/tooltip_text = 0` · 物品 `4× SSAA`（`128→32 uipx`, `<=2.5ms`/帧）& 发型 3D `3/4` 零裁切缩略图 & `10°–15°` 纯头正脸头像 `0` 裁切 · 标题 `2.90 s` CRT 冷启 + `222×51` 无框字标 + 3D 知更鸟 + 空槽 `0` 人/有档全员同步 `379/379 PASS`** | **反 Slop/戏精黑话/未授权岛名/暗黑业务表单/双主按钮 `== 0` · 缩略图与头像裁切/碎边 `== 0` · 字标 `1px` 边框残影 `== 0` · 空槽残留旧档居民 `== 0` · 实况天气文案偏差 `== 0`** | `lint_valley_contracts.py --only M6` · `isle_title_screen_check.gd` · `character_maker_check.gd` |
| 双层级像素图标反 Mixel 红线 | **`ICONS_20 = 84` 枚 · `ICONS_12 = 163` 枚（`100%` `#`+`+` 真双色）· `ICON_DUOTONE = 167` 项；徽章展示 `<= 2×`（`48×48 uipx`）** | **`>= 20 uipx` 槽位 `12→24` 粗块放大 `== 0` · `3×` 裸巨块 `== 0` · `.get_icon(` 回退 `== 0` · 图标语义错配 `== 0`** | `lint_valley_contracts.py --only M6` |
| 动效时长、手势安全、单步 Undo 与全属性零空闲重绘 | **主界面 `IsleMotion`（开 `200/165` / 浮层 `130` / 关 `120` / 切页 `145` / 地形栏 `175/130 ms`）· 桌宠（`135/110` · `125/90` · `155/110 ms`）· 滑条 `90`（单次拖拽 `== 1` 步 Undo）· 拨片 `100` · Toast `120` · 落格 `110 ms` · 快捷键 `0 ms` · 静止 HUD 全属性脏检重绘 `0 /s` · 非自家建筑 `1` 击直入 · 双击 `400ms/24px`（破坏项 `0` 触发）· 离屏标 `>14/>18px` & `12s` 回跟 · 双指捏合+滚动全通** | **`Tween.EASE_IN == 0` · 常规弹窗/按钮 `scale == Vector2.ONE`（高张力过冲仅限 4 玩具面）· 破坏项双击误砍 `== 0` · 触控泄漏卡死 `== 0` · 同宽胶囊旧字残留 `== 0` · 模式退出死锁 `== 0` · `prefers-reduced-motion` `0` 落盘** | `isle_hud_phone_dblclick_r34_check.gd` · `isle_mv03_camera_follow_check.gd` · `isle_free_wardrobe_dev_check.gd` |

---

## 6. 世界营造、地貌保底、建筑剖面与实物守恒（World, Architecture, Cooking & Economy）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| 地貌矩阵、成片可建宅地与长档 `60` 天刷新 | **`432` 配置（`1,296/1,296` 首日可达）；内框 `8,400` 格陆地占比 `mini 24..30%` / `small 38..45%` / `medium 56..64%` / `large 72..78%`；湖区西/东 `L2+ >= 65`、北 `L2+ >= 95`、非群岛保底 `>= 2` 块 `8×8` 临水宅地 + `1` 块 `16×12` 谷地草甸；广场摆灯连续 `60` 天跨日漂流瓶与 `13` 配额山货/贝壳搁浅饿死 `0` 次** | **首日可达与扎营原地升房兼容率 `100%` · 「有点无面」零成片宅地 `== 0%` · 南外框陆地/环山护城河/`>=2` 层断崖/`<6` 格碎池塘 `== 0` · 长档不可达物锁死配额 `== 0`** | `isle_archipelago_reclamation_check.gd -- --matrix` · `isle_day_rollover.gd` |
| `-28.5°` 剖面、联排 `6` 档退台、共墙与坐面射线 | **1m 体素 `<= 24,576` 块 + `3×216` 印章 + `64` 步撤销（水墩 `-0.48 m`、门净高 `>= 3.0 m`、俯视 `-75.0°`）；南北退台 `dlv=0(3/4)` · `dlv=1(2/3)` · `dlv=2(1/2)` 格，共墙抵接 `±half_plot`（`<=0.02m`）配室内盲窗拱龛；南檐站 `<=1.5m` / 坐 `<=2.9m` / 拱 `<=1.5m`；7 类坡顶 `0.18m` 圈梁阁楼封顶 + 1m 墙顶 `+Y` 封口；坐卧网格射线误差 `< 0.001 m`；户外对话 `\|Δx\| >= 1.15 m`** | **前后排门脸遮挡 `== 0` · 室外共墙室内漏外窗 `== 0` · 迁屋/刷路 `Preview != Built` 帧延迟 `== 0` · 体素高程递归自举 `== 0` · 盛具无凹腔与透视空心墙筒 `== 0` · 坐卧陷垫/探出床外 `== 0` · 侧室门洞方向不对称 `== 0`** | `isle_contiguous_buildings_check.gd` · `isle_voxel_blocks_check.gd` · `isle_seating_check.gd` |
| 零压力生态、2D/3D 生物与程序化自由创菜 | **工具 `durability_max == 0`（`18` 件 / 总 `201` 物 / `81` DIY / 展厅 `26×20m` `236` SKU 原地直购）；鱼 2D `24..56px` · 虫 `38` + 海产 `32` + 鸟 `3` 全 3D `ArrayMesh`（同屏虫 `<=4`）· `14` 树种根入地 `<=-0.04m`；自由创菜 `5` 手法 × `4` 釉 × `4` 摆盘 × `1..4` 料（`10` 构型 / `17` 母题 / `pc1| <= 128` 字符 / `<= 48` 私房谱 / 耐储 `100h` `0` 腐坏）；敲石 `15s` · 草案固定 `30s` 持久撤销 · 延迟刷盘 `10s`（`256` 收据）** | **生物 `BoxMesh`/顶视昆虫贴片/活体摆件僵死 `== 0` · 树根悬空与干草拖尾脚印 `== 0` · 工程储备金误花 `== 0%`（贷款首付 `>= 30%`，在途 `<= 1` 笔）· 首次记忆跨 `>160` 条手帐重复触发或非玩家摆件冒领 `== 0`** | `lint_valley_contracts.py --only M8` · `isle_tree_grounding_check.gd` · `isle_procedural_cooking_check.gd` · `isle_household_check.gd` |
| 双币隔离、零宽容坏档拦截、`0 G` 传染与 UGC `S0–S7` | **钱包 `<= 99,999 G` / 银行 `<= 9.99e8 G` · 每日风物笺 `<= 700` 印记 · `MILES_CATALOG`（`21` 项）`sell_price == 0` · `harbor_gift` 全 8 条链路（含自由创菜）恒 `0 G` · UGC 蓝图 `<= 8,192 B` / `<= 72` 图元 / `<= 1,500` 面 / 访问 `<= 2,048`（DoS `< 5 ms` 拒）** | **实物复制/蒸发 `== 0` · 循环活动套利净赚 `<= 0 G` · 施工清场误删玩家掉落物 `== 0` · 嵌套子字段缺失/`NaN`/小数/路径遍历 ID 放行率 `== 0%`（Fail-Closed `read_only`）** | `isle_harbor_wave2a_social_econ_check.gd` · `isle_p0_save_corruption_check.gd` · `isle_p0_security_and_ugc_check.gd` |

---

## 7. 多角色共居、离线三态、Agent 网关与桌宠/MaiBot（Residents, Autonomy & Gateway）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| 多角色五向解耦、共享仓储、场所经营与单身物理唯一 | **单档 `1..8` 居民 + `1..32` 建筑（含空置场所 3D 店招/主理人小灯、全家园共享仓/冰箱指纹防漂移、双联结伴头像栏、6 项分工、三模商业 `0 G` 复制品守恒与避私宅码头游客），`(home_id, room_id, uid, slot)` 占座，`refundable_bells_by_cid` 合资退还，全套对抗审修全绿** | **非 `"clover"` 操控/出行跨人账务/增益/舞台串漏 `== 0` · 跨室内外/海港同人分身 `== 0` · 寻路强拉受控同伴出屋 `== 0` · 他人进屋冻结室外钓鱼/游泳计时 `== 0` · 游客入已住私宅 `== 0` · 复制品回收套利 `== 0 G`** | `isle_multi_resident_phase1..5_check.gd` · `isle_phase4_and_phase5_e2e_check.gd` |
| 离线非 Agent 自主节律与三态停机纪律 | **全员自主夜间在家睡眠保持至天亮（玩家/Agent 随时可叫醒），24h 进食 `3–4` 次、`hunger == 0` 时长 `0`；主角短消遣 `18–28s`/`24–38s`（`360s` 内 `>= 3` 类不重复、`299..360s` 准点启首日程），全员户外小动作 `10–20s`（`~40%` 留白）/ 停留 `20–45s` / 坐 `40–90s` / 发呆泡 `70–140s`、室内主爱好 `45–120s`、可选外出 `3.5–7m` 呼吸窗且每小时软上限 `<= 6` 次、近镜轻抬头分钟级冷却；手帐与档案变动 `0`** | **7d 离线零擅自建房/贷款/动储备金/挪删原陈设/改档案/反哺习惯权重 · 离线主角预设台词输出 `== 0`（含气泡底层拦截）· 迟到 `aborted` 回调误睡 `== 0` · 关机期间劳动/收支/饱腹扣减/腐坏 `== 0` · 角色逻辑按物品 ID 子串 `.find(` 匹配 `== 0`** | `isle_autonomy_pacing_check.gd` · `isle_daily_life_check.gd` · `isle_offline_resident_life_check.gd` |
| `IsleResidentGateway` / WS 中继 / SDK / MCP | **三端动词 `100%` 对齐（`M4b`）· 每 Tick `64` 行 / `2.0 ms` · TCP 单行 `<= 1 MiB`（并发 `<= 32`，未认证 `15s`）vs WS/SDK `<= 8 MiB` · 租约 `0.4..180s`（伴随 `<= 30s`）· 队列 `<= 8`/人 · `look` `576×360`（`700ms` 冷却，`4s` 票据）** | **主线程网关 `<= 2.0 ms/tick` · 非法/`dry_run` 收据污染 `== 0` · 玩家交接后短租约同连接先 `observe` 续控成功率 `100%`（旧代 `stale_control_gen` 拒 `100%`）· 真 MCP 带 `look` 自由试住跨场断链 `== 0`** | `isle_gateway_backpressure_check.gd` · `verify_isle_m4_sdk.py` · `verify_agent_overhaul_e2e.py` · `verify_isle_agent.py` |
| 桌宠 6 档整数像素镜像与 MaiBot 异步感知 | **6 档 `180×204 @ 16px/m×2 .. 520×660 @ 32px/m×5`（穿透多边形 `0.28s`），主/UI 视口缩 `2×2` + 静置 `1.8s` 降 `12 FPS`；MaiBot `WorkerThreadPool` 异步截屏、历史 `<= 160`、发信看门狗 `25s`、读屏确认默认 `ON`（`20s` / 总 `30s`）** | **隐藏栏混合半透明/纯黑/边沿裁切 `== 0` · 全屏往返尺寸偏差 `== 0 px` · 退出 `100%` 还原 `max_fps` · 截屏主线程阻塞 `== 0 ms` · 断连 `sending` 死锁与撤权后旧代发图 `== 0` · 密码/Cookie 落盘 `== 0`** | `isle_desktop_pet_mode_check.gd` · `desktop_pet_check.gd` · `isle_maibot_companion_check.gd` · `verify_maibot_companion_e2e.py` |

---

## 8. 多人联机：公共海港、实时串门与 UGC 桌游（Multiplayer & Tabletop）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| `harbor-worker` 房间服与弹性准入 | **本地 `/tmp` `8/8` 文件（`79/79 PASS`）· 容量 `24`（弹性 `HARBOR_HARD_CAP 2..99` 联动同 IP 限流与客户端同伴池，单帧 `<= 32 KiB` / 路点 `<= 32` / 发言 `0.5/s` / 动作 `8/s`）· `16` 禁摆区 `10,752/10,752` 格 1:1 · 听觉户外 `14.0` 格 / 咖啡馆 `26×20m` `7.2 m`（`28/28` 座射线可点且一屏全览）· 合影 `48` 席+`8–11m` 烟花同框 · `50s` 保位重连 · 共享家具 `<= 2`/人** | **`ping/pong` 零 DO 唤醒 · `room_busy` 误删 `grace_sessions == 0` · 非已连态换装 `404 == 0` · 跨区语音/座位泄漏 `== 0` · 修复并保持 GitHub PR Cloudflare Worker 预览构建 `100%` 绿灯** | `/tmp` `npm run typecheck && npm test` · `verify_harbor_multiplayer_e2e.py` · `isle_harbor_phase5_buildings_check.gd` |
| 实时串门（`IsleHomeVisit` V1–V4）隐私、双时钟与共装对账 | **公开根清单 `< 2,048 B`（首建 `<= 48` 分包）· CAS `POST /blobs/missing`（`<=60`/批，`<=4` 并发，`45s`）· 单客 `3` 档权限 · 协同半径 `<= 3.5` 格 · 跨区双向旋转承托 + 访客 `placed_by_fp` 归属 + 双端 `SIGKILL` 对账全绿** | **隐私审计 `177 / 177 PASS`（`0` 私钥/档案/私仓/信件/钱包外泄）· 跨时区跨 `05:00` 污染访客本岛日历/捕获记录 `== 0` · 协助档伐倒房主树 `== 0` · 反向大桌覆盖活跃桌游放行 `== 0` · 孤品唯一赢家** | `isle_home_visit_{session,snapshot_privacy,permissions,commerce_bulletin}_check.gd` · `verify_home_visit_multiplayer_e2e.py` |
| UGC 棋牌桌游双端一致性、真 UI 联调与两阶段防丢礼 | **Godot ↔ TS `6 / 6` 黄金回放逐帧一致 · 真 UI 挂载联机 E2E `31 / 31 PASS` · 每盒 `<= 8` 游戏 / `<= 4+4` 分包（`<= 24 KB`） / `<= 256` 实例 / `<= 48` 规则 / `64` 步回滚 · 3D 棋盘 `MultiMesh 198 → 17` 节点 · 两阶段持久待交付表（`128` 幂等 + GC 白名单）** | **双端回放分歧 `== 0` · 断流重启赠礼丢失与退化木凳 `== 0` · `play_only` 原哈希公开 CAS 恒 `404` · 旁观暗牌外泄 `== 0` · 离线自治抢占在线 Agent 回合 `== 0`** | `isle_tabletop_{core,ui_and_harbor,agent}_check.gd` · `verify_tabletop_harbor_e2e.py` |

---

## 9. 空间音景、无损 `.fstep` 脚步与 `.mid` 配乐（Audio & Soundscape）

| 子系统指标 | 当前实测值（Current） | 目标值 / 硬红线（Target） | 测量入口 |
| --- | --- | --- | --- |
| 自然音景无缝循环与 `< 200 Hz` 风噪抑制 | **`35` 条 Ogg Vorbis（`3.12 MiB`，`19–47 s` 互质周期，接缝跳变 `< 0.001`，`>3.5 kHz` 底噪 `< 1.2%`，EQ6 `3.2 kHz <= -2 dB` & `32 Hz <= -4 dB`）；风声 `< 200 Hz` 能量占比 `~2.3%`（自 `91%` 压降），晴/雪夜 `0` 常驻风声（阵风 `4–8s` + 静默 `9–21s`）；失焦 `SFX -7.5 dB @ 2450 Hz`** | **风声 `< 200 Hz` 能量 `<= 3.0%` · 平静晴/雪夜常驻低频轰鸣 `== 0` · 室内态室外风/水声完全低通隔离 · 开机 `-14 dB` 压低退树还原误差 `< 0.02 dB` · 冷启首帧未入树音效报错 `== 0`** | `isle_ambient_soundscape_check.gd` · `nature_check.gd` · `isle_title_screen_check.gd` |
| 13 材质实录 `.fstep`、41 条 WAV 与音高滑块刻度 | **`15` 组 `.fstep` `2.234 MiB`（`-46.54%`，`15/15` SHA-256 无损，`784` 混音组合 `0` 削波，`brightness <= 0.25`，冷解码 `0.31–0.74 ms` / 热 `< 0.1 ms`，`5.4 m/s` 零漏步，`>22m` 静音）；`41` 条 WAV + `12` 前端 + `5` 开机声族 + `play_slider_tick`（`0.86..1.22` 单调递增，端界 `0.78/1.26`）** | **冷解码 `< 1.0 ms`（红线 `< 3.0 ms`）· 悬停音效刷屏 `== 0` · 滑块松手二次重响 `== 0` · 常规 UI 电机合成哔声 `== 0` · 启动自动载入用户音量 `100%`** | `pack_footsteps_zstd.py --verify` · `isle_ambient_soundscape_check.gd` · `isle_free_wardrobe_dev_check.gd` |
| 稀疏 `SWAR` `.mid` 音序器与和声质检 | **`3` 首环境 + `12` 首黑胶 `.mid`（均 `< 8 KB`，总 `48 KB`），`32 kHz` / `24` 复音，首曲等待 `90–180 s`、曲间留白 `7–14 分钟`（覆盖 `~20–25%`）、过门闷音 `2800 Hz / -8 dB`** | **内置曲目尖锐半音和声碰撞 `== 0` · 自定义 `.mid <= 512 KB` / `<= 20,000` 音符 / `<= 64` 轨安全限流；日常静谧不抢自然音景** | `midi_sequencer_check.gd` |
