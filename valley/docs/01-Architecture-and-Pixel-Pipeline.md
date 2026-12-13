# 01 · 引擎架构与 3D 完美像素渲染管线

本文档定义 **Mai Valley v3 (`r32.0-p2`)** 的核心运行时模块拓扑、全链路整数完美像素（Pixel-Perfect）渲染管线、正交立绘竖直三维深度校正、动态气候生态层以及大规模异构 UGC 场景的性能架构。

## 1. 运行时核心模块拓扑

主场景 `godot/scenes/main.tscn` 挂载根控制器 `main_valley_v3.gd`，统一编排九大解耦子系统：

| 子系统脚本 | 职责边界 |
| --- | --- |
| `main_valley_v3.gd` | 维护 `442×278` 离屏 `SubViewport`、正交相机纹素网格吸附、物理像素步进亚像素偏移量化、太阳轨迹与昼夜大气同步 |
| `valley_catalog.gd` | 加载 `39×5` 阶梯调色板（`palette_lookup.json`）、材质表面共享池、内置积木目录（`block_catalog.json`）与默认可供性规则 |
| `valley_scene_loader.gd` | 解析并序列化纯 JSON 场景与跨玩家串门包、`MultiMesh` 动态硬件合批、台面级联绑定（`surface_binding`）、雨天檐下遮蔽判定及 `frame_pre_draw` 气泡统一排版 |
| `valley_character_registry.gd` + `valley_character_validator.gd` | 单轨 `mai_valley_character_v2` 角色注册表（`guest > user > builtin`）与 10 项 `46px` 像素/物理合规校验器 |
| `valley_resident_actor.gd` + `resident_stride.gd` + `resident_passing.gd` | 居民微生命状态机（站立、落座、行走、寒暄全身转向、道具挂点、气泡）、真实位移驱动六向步态与窄桥局部礼让避让 |
| `valley_nav_graph_3d.gd` + `valley_physics_contract.gd` | 8 层物理碰撞契约、RLE 复合地形刚体、增量脏矩形多层 3D 寻路网格及场景加载首物理帧自动重烘保护 |
| `valley_autonomous_life.gd` + `valley_capability_bus.gd` | 零硬编码家具可供性扫描（6 类生活角色）、多维效用打分、视线校验双人偶遇对谈及玩家/Agent 指令无感让权锁 |
| `valley_nature.gd` + `valley_weather_system.gd` + `meadow_flora_scatter.gd` | 自动晴雨气候状态机、100% GPU 天气粒子、水面扩散雨纹、多居民实时踏草拨开与欠阻尼回弹、蝴蝶/鱼影/飞鸟/萤火虫生态及 6 轨环境音 |
| `summerhouse_workbench.gd` + `valley_agent_rpc_daemon.gd` | SUMMERHOUSE 建造工作台（64 步历史栈、室内装修控制器、声明式 UGC 蓝图 v2）与端口 `19770` 上的 61 方法 TCP JSON-RPC 2.0 守护服务 |

## 2. 全链路整数完美像素管线（Zero-Mixel Pipeline）

为彻底消除 3D 像素化管线常见的「吃行、双倍像素行、奇数宽贴图列抖动、点阵汉字笔画粗细不一」，引擎从世界单位到最终窗口建立了严格的四级整数对齐链路：

### 2.1 世界比例与精确 `3×` 整数视口
- **原生比例锁死**：全局定义 `PIXELS_PER_METER = 16.0`（`1` 纹素 `= 0.0625m`）。离屏 `SubViewport` 固定为 `442×278`（四周各预留 `1px` 亚像素平移出血边，有效显示画布为 **`440×276`**），对应原生正交相机高度 `base_ortho_size = 278.0 / 16.0 = 17.375m`。
- **精确 `3×` 物理窗口**：`godot/project.godot` 默认窗口分辨率设为 **`1320×828`**（`440 × 3 = 1320`，`276 × 3 = 828`），彻底取代早期非整数倍的 `1280×800`（`2.909×` 会导致每 11 列压窄 1 列、每 10 行压扁 1 行）。
- **物理像素步进亚像素量化**：`_snap_camera_to_texel_grid()` 将 3D 正交相机锚定在世界纹素格点上，同时将传给 `subpixel_upscale.gdshader` 的余数偏移按屏幕放大倍率 `scale_x / scale_y` 量化（在 `3×` 下仅取 `{0, 1/3, 2/3}` 纹素步进），确保屏幕像素采样点恒落在纹素内部 `{1/6, 3/6, 5/6}` 处，永不踩中整数纹素边界。

### 2.2 顶点级 `SubViewport` 整数像素边界吸附
角色站立/走动在连续浮点三维坐标上，且各朝向立绘存在奇数像素宽度（如 `35px`）与偶数像素宽度（如 `32px`、`36px`、`38px`、`42px`）。若仅对齐中心点，奇数宽贴图的左右边缘会落在 `.5` 半像素边界上。

`resident_sprite3d.gdshader`、`resident_occlusion.gdshader` 与 `resident_bubble3d.gdshader` 均在 `vertex()` 主相机正交通道内执行精确像素格点吸附：
1. 由当前顶点 `VERTEX` 与 `UV` 反推贴图底边中点在 `SubViewport` 像素空间中的投影坐标 `bc_px` 及每米对应的有符号像素斜率 `px_per_m_x`、`px_per_m_y`。
2. 计算整数纹素倍率 `k = max(1.0, round(abs(px_per_m_y) / 16.0))`——即使在室内特写（如 `15.2m`）或大市集远景（如 `20.8m`）场景下，`46px` 角色与 `12px` 气泡依然严格渲染为 `46` 行与 `25` 行整数子视口像素。
3. 将贴图左下角直接吸附至整数像素：`left_px = round(bc_px.x - sx * quad_px_sz.x * 0.5)`、`bot_px = round(bc_px.y)`，再线性反算回局部 `VERTEX.xy`。此举不改动 CPU 侧 `Node3D` 变换矩阵（保证 `idle_check.gd` 与挂点插槽零漂移），也不影响平行光阴影贴图通道。

### 2.3 `12px` 点阵气泡与 UI 像素字体二值化
- **气泡点阵图集（`ValleyPropForge.build_bubble_texture`）**：从预烘焙的 6,898 字 GB2312 `fusion_bubble_atlas_12px.png` 以 `alpha > 0.5` 纯二值提取字形着墨 `#422A2D`（强制偶数框宽确保底部指针居中）。
- **相机屏幕轴整数排版（`bubble_layout.gd`）**：在 `RenderingServer.frame_pre_draw` 阶段沿相机真实屏幕轴 `(camera.global_basis.x, camera.global_basis.y)` 将气泡四角锁定在整数子视口像素上，实测超过三千处汉字横竖笔画在 `1320×828` 输出中实现 **`0` 处非 `3px` 整数倍误差**。
- **UI 字体无抗锯齿**：`summerhouse_workbench.gd` 与 `valley_nature.gd` 在加载 `fusion-pixel-12px-zh_hans.ttf` 时显式设置 `FONT_ANTIALIASING_NONE`、`SUBPIXEL_POSITIONING_DISABLED` 与 `HINTING_NONE`。

## 3. 正交后仰立绘的竖直三维深度重建

为消除正交俯视镜头（`cam_pitch_deg ≈ -28.5°`）对竖直像素立绘造成的 `cos(28.5°)` 纵向抽行压缩，居民立绘网格统一平行于相机成像平面放置（向后倾斜 `-28.5°`）。但若直接写入倾斜面片的原始 `VERTEX.z`：
- 当角色在木桥北侧车道（`z_foot ≈ 2.31m`）让路时，脚底虽在北侧后围杆（`z ≈ 2.05m`）前方，向后倾斜的头部面片却会在三维空间斜插至 `z ≈ 1.75m`，导致后围杆立柱穿出角色脸部；
- 同时前排齐腰木围杆与后仰面片的虚假深度差超过 `1.20m`，误触发遮挡点阵黄斑。

**解决方案（`resident_sprite3d.gdshader` + `resident_occlusion.gdshader`）**：
- 在 `vertex()` 记录距脚底（站姿）或胯部折弯锚点（坐姿）的局部高度 `v_upright_y = clamp(VERTEX.y, 0.0, 2.05)`（`2.05m` 上限对应约 `2.33m` 物理净高，既完整保护全身与头顶不被后方矮墙/围杆穿模，又允许 `>= 2.35m` 的高处屋檐与市集摊棚正常遮挡角色帽顶）。
- 在 `fragment()` 主相机通道（`quad_n_vs.z > 0.98`）由 `VIEW_MATRIX` 提取世界竖直轴斜率 `tan_pitch = max(0.0, world_up_vs.z) / max(world_up_vs.y, 0.25)`，将视图深度推进至脚底正上方的真实竖直平面 `view_z = VERTEX.z + v_upright_y * tan_pitch` 后经 `PROJECTION_MATRIX` 写入 `DEPTH`。
- `resident_occlusion.gdshader` 同步基于 `upright_vz` 计算遮挡间距，并对 `front_ws.y - MODEL_MATRIX[3].y < 1.25` 的前排齐腰矮栏杆直接 `discard`，确保前排桥栏杆保持干净实体木纹遮挡。

## 4. 光影、色彩契约与动态自然生态

1. **全局零纯黑守则（`pure_black_px == 0`）**：`toon_palette.gdshader`、`outline_post.gdshader`、`resident_bubble3d.gdshader` 与 `subpixel_upscale.gdshader` 均设有暖墨暗部托底（最低色阶不低于 `vec3(0.045, 0.035, 0.032)`），自定义角色贴图导入时亦自动将 `#000000` 抬升至 `#1E1417`。
2. **单通道后处理描边、腔体 AO 与三维薄雾（`outline_post.gdshader`）**：基于 Forward+ 深度与法线缓冲一次性合成 `#422A2D` `1px` 外轮廓线、阳角浮雕微高光、阴角腔体环境光遮蔽，以及基于反投影世界坐标 `world_c.y` 的溪谷低洼晨雾与远景空气透视（室内场景严格关闭 `mist = 0.0`），并原生识别 `2×2` Bayer X-Ray 镂空区以消除伪黑边。
3. **室内无灯半球天光 GI 与 16 窗全向采光**：`RoomShellBuilder` 与 `indoor_floor.gdshader` / `toon_palette.gdshader` 支持背墙、左墙、右墙及斜向最多 **16 扇动态采光窗**实时投射四格十字窗影、丁达尔体积光束（`window_light_shaft.gdshader`）与天光漫反射；室内地板以单张 `0.25m` `R8` 分区索引贴图实现零额外 Draw Call 的多材质榫卯拼花与胡桃木黄铜嵌条收口。
4. **气候、水面与踏草微生态**：
   - 阵雨湿润度连续插值（消除赤陶砖干透跳变），提取最多 20 组建筑挑檐/摊棚矩形保持檐下地面干爽，雨后云开浮现湿面暖阳微返光（夜间归零）；
   - `acnh_water.gdshader` 按世界坐标生成雨滴扩散涟漪（自动过滤竖直瀑布立面与睡莲浮叶），陆地雨圈自动避开水面与屋檐；
   - `meadow_flora_scatter.gd` 追踪最多 16 个居民脚底接触与尾迹节点，驱动同层草叶向外压弯并在离开后 `1.48s` 内欠阻尼回弹（跨高台分层严格隔离，瞬移不拉拖痕）。

## 5. 大规模家园性能支柱

在 `1,620` 件跨玩家异构 UGC 物件压力测试下保持流畅帧率的核心机制：
- **`MultiMesh` 动态硬件合批**：静态积木表面自动归并至共享 `MultiMeshInstance3D` 池（Draw Call 压缩 `>100×`），抓取或编辑单件物品时按需热拆解并在落定后归池。
- **RLE 复合地形刚体与 8 层物理契约**：`18×18` 分层悬崖地形经游程编码合并为 3 个复合 `StaticBody3D`（刚体精简 `>110×`）。
- **增量脏矩形 3D 寻路与首帧物理同步保护**：摆放或移动家具仅重烘受影响局部包围盒内的导航格；场景切换首帧若提前触发查询，待首个 `physics_frame` 碰撞体同步后自动重烘完整连通图（如 07 瀑布山谷完整 `4,166` 格）。
- **程序化几何缓存与 `O(1)` 可供性缓存**：相同参数组合的 UGC 原语网格全局复用；`discover_scene_affordances` 按 `(scene_epoch, nav_epoch)` 缓存扫描结果（扫描耗时 `< 0.5 ms`）。
