# Mai Valley 美学与像素视觉规范

> 状态：**1.0 视觉与交互基础规范** · 2026-12-30  
> 适用基线：`valley` 1.0 主线（Godot 4.7.2 桌面 `Forward+` 与 WebGL2 `gl_compatibility`、`442×278` 世界视口、`IsleUiPixelViewport` 整数像素 UI、`MODAL_DEFS <= 34`、`APPS == 16`、`lint_valley_contracts.py` M1–M8 机械门禁）  
> 关联文档：[工程准则与门禁红线](../AGENTS.md) · [文档总索引](README.md) · [原创玩法决定](maivalley-gameplay.md) · [家园营造规格](island-building-spec.md) · [网页版构建说明](../web/README.md)

---

## 1. 视觉总纲：晴空微缩箱庭与温润千禧掌机

Mai Valley 1.0 的视觉体验建立在三项互相咬合的美学支柱上，所有新增场景、控件、图标、着色器与网页壳层均以此为唯一准绳：

1. **高留白静息世界（*Animal Crossing* 视野克制）**：常规漫游态保持 **>95% 无遮挡世界画面**。`IsleHud` 严格收敛为四角独立硬件浮岛（左上功能键排、右上状态胶囊、左下时钟日历卡、右下小地图与口袋/工具键），画面中央与底边严禁常驻操作说明横幅、跑马灯或未换肤调试框。
2. **晴空整数像素微缩箱庭（*Eastward* 级 HD-2D 通透感）**：3D 正交世界锁定 `442×278` 低分渲染（裁剪四周 `1px` 描边保护边后有效画面 `440×276`，对应 `16.0 px/m` 像素密度），经深度/法线重建 `#422A2D` 暖褐墨线选择性描边、天光染色暗部底色与暖高光柔晕后，整数对齐放大至窗口；全画面任意帧严格满足 **`pure_black_px == 0`**（`M1`）。
3. **温润千禧掌机触感（*Teenage Engineering / Game Boy Pocket / Nintendo DS* 硬件拟物）**：UI 与 `valley/web/shell.html` 共享统一的暖亚麻与模压奶油塑胶硬件语言（三材质层级、可按压物理裙边键帽、点阵墨水液晶屏与清脆机械微动音效），彻底清零暗黑科幻 HUD、毛玻璃 SaaS 悬浮卡片、黑底绿字终端及引擎/浏览器原生未换肤控件。

---

## 2. 标准色彩与语义材质令牌

严禁在业务弹窗中随意硬编码散落的近似色值；跨 GDScript（`IsleMillenniumTheme` / `ValleyPocketUiTheme`）、GLSL 着色器与 Web 壳层（`valley/web/shell.html`）统一对齐以下语义令牌：

### 2.1 世界画布与渲染底色层

| 语义令牌 | 标准色值 | 代码 / 着色器锚点 | 约束与用途 |
|---|---|---|---|
| `canvas/linen` | `#EDE4D3` | `project.godot` 启动底色 · `shell.html` `--mv-linen` | 启动帧、Web 加载台与浅色画布基准，冷启动零黑闪 |
| `ink/outline` | `#422A2D` | `outline_post.gdshader` (`vec3(0.2588, 0.1647, 0.1765)`) | 3D 世界 `1px` 深度/法线选择性外轮廓暖褐墨色，禁用纯黑描边 |
| `void/indoor` | `#221A17` | `main_valley_v3.gd` `background_color` · `outline_post.gdshader` `indoorRoomMask` | 室内微缩箱庭外围暖深咖啡底色；修改时**必须**同步 `indoorRoomMask` 基准向量 |
| `floor/min-rgb` | `vec3(0.045, 0.035, 0.032)` | `subpixel_upscale.gdshader` 暖色暗部托底 | 全画面最低亮度底线，机械门禁 `M1` 强制校验不透明 `#000000` 像素数为 `0` |

### 2.2 千禧掌机三材质层级（3-Material System）

| 材质层级 | 语义令牌 | 标准色值 | `IsleMillenniumTheme` / CSS 映射 | 视觉职责与禁令 |
|---|---|---|---|---|
| **1. 模压奶油机壳**<br>*(Molded Chassis)* | `surface/chassis` | `#F5EFE0` | `COL_CHASSIS_CREAM` (`draw_chassis` 默认) · `--mv-shell` | 弹窗主机壳、翻盖掌机上盖、HUD 浮岛外框 |
| | `surface/panel` | `#EBE4D2` | `COL_PANEL` · `ValleyPocketUiTheme.COL_LIGHT_SHELL` | 次级内嵌面板、掌机下盖、分组托盘底面 |
| | `surface/well` | `#DDD4BF` | `COL_SHELL` | 卡带插槽凹井、分段滑轨底槽、深嵌收纳槽 |
| | `bevel/highlight` | `#FFFDF8` | 机壳与键帽顶/左 `1–2px` 受光高光边 | 塑造模压塑料厚度，按压态自动减弱或反转 |
| | `bevel/skirt` | `#CFC5B0` | 机壳与常规键帽底部物理裙边 | 承载键帽下沉行程，禁止用模糊高斯阴影替代 |
| | `border/chassis` | `#4A443A` | `COL_BORDER` · `--mv-border` | 机壳与键帽 `1 uipx` 阶梯封闭外轮廓 |
| **2. 暖纸墨水液晶**<br>*(Warm Paper LCD)* | `surface/lcd` | `#FCF9F1` | `COL_SCREEN` · `--mv-lcd` | 核心内容阅读区、列表视窗、表单输入底面 |
| | `surface/lcd-grid` | `#EFE8D6` | `COL_SCREEN_GRID`（`6×6 uipx` 点阵暗格） | 液晶屏底纹，保持低对比温润纸感，不抢正文 |
| | `ink/primary` | `#2F2B25` | `COL_INK_DEEP` / `COL_SCREEN_INK` | 正文、主标题、主操作键文字 |
| | `ink/secondary` | `#686054` | `COL_SCREEN_DIM` | 辅助元数据、时间戳、字段标签 |
| | `ink/muted` | `#8A8173` | 禁用态文字、空槽次级状态 | 保证在 `#FCF9F1` 底面可读，不低于暖灰中调 |
| | `rule/hairline` | `#D8D0BE` | `COL_RULE` / `draw_hairline` | 液晶屏内部 `1 uipx` 水平分割细线 |
| **3. 暖炭状态视窗**<br>*(Charcoal Scope)* | `surface/scope` | `#403C37` | `COL_SCOPE` | **仅限**掌机顶部状态栏、局部数值视窗或微型悬停铭牌；**严禁**用作整张弹窗底色 |
| | `ink/scope` | `#F5EFE0` | `COL_SCOPE_INK` | 暖炭视窗内的浅奶油像素字 |

### 2.3 机械键帽强调色与语义状态胶囊

| 类别 | 语义令牌 | 主面 / 背景 (`bg`) | 裙边 / 边框 (`border`) | 文字 / 图标 (`fg`) | 适用场景 |
|---|---|---|---|---|---|
| **主行动键 (`hot`)** | `accent/coral` | `#F2885A`（悬停 `#F89B70`） | `#B85A32` | `#2A1810` | 每张界面唯一主确认/出发/重试键（如「继续家园」「开始新生活」） |
| **激活/选中 (`mint`)** | `accent/mint` | `#86D69D`（指示灯 `#4FD07A`） | `#4D9E68` | `#1A3322` | 当前激活页签、已选中卡片、在线/就绪硬件开关 |
| **状态胶囊：就绪** | `status/ok` | `#EAF6ED` | `#98C9A4` | `#246E44` | 可盖章、已同步、专注进行中、夏季/常青状态标签 |
| **状态胶囊：提醒** | `status/warn` | `#FFF2DE` | `#E2B678` | `#8C4D16` | 待同步保存、备份只读预览、材料不足温和提示 |
| **状态胶囊：异常** | `status/danger` | `#FCE8E4` | `#DF9E92` | `#9B2E1E` | 存档损坏、破坏性删除确认（不弹恐吓式感叹号弹窗） |
| **状态胶囊：信息** | `status/info` | `#EAF2FA` | `#ACC8E2` | `#2E5C84` | 湖区/冬季标签、登记中状态、只读观察提示 |

---

## 3. 像素网格、间距节律与同心阶梯圆角

1. **双层整数像素视口对齐**：
   - **3D 世界视口**：固定 `442×278` `SubViewport`（`screen_space_aa`、`use_taa`、`use_debanding` 全关），由 `subpixel_upscale.gdshader` 裁除四周 `1px` 保护边后将 `440×276` 有效区无损映射至主窗口（`M2`）。
   - **UI 像素视口（`IsleUiPixelViewport`）**：按 `ui_pixel_scale = clampi(mini(floor(W / 540), floor(H / 360)), 1, 6)` 动态计算整数倍率（如 `1320×828` 下为 `2×`，逻辑画布 `660×414 uipx`）。所有 `Control` 与 `_draw()` 矩形坐标、图标锚点、文字基线必须经 `roundf` / `floorf` 对齐整数 `uipx`，严禁亚像素浮点漂移。
2. **`4px` 基准间距与刻线呼吸留白**：
   - 间距阶梯采用 `4 uipx` 模数：`SP_4 = 4`、`SP_8 = 8`、`SP_12 = 12`、`SP_16 = 16`、`SP_24 = 24`。
   - **凹槽刻线留白铁律**：模块头部双色凹槽刻线（`draw_engraved_groove`）下方至首个 LCD 视窗、页签排或正文的垂直净距，桌面端必须 **`>= 8 uipx`**（超紧凑视口 **`>= 5 uipx`**），严禁内容顶边紧贴刻线。
3. **同心阶梯像素圆角定律（`r_inner = max(1, r_outer - padding_step)`）**：
   - 嵌套容器圆角必须随内边距逐层递减，保持转角塑胶壁厚均匀，禁止内外框共用同一圆角半径：
     - 外层主机壳（`draw_chassis`）：**`4 uipx`** 像素阶梯切角
     - 内嵌液晶屏与大卡片（`draw_lcd_screen` / `draw_cozy_card`）：**`3 uipx`**
     - 常规机械键帽与输入栏（`draw_keycap`）：**`2 uipx`**
     - 微型状态胶囊、页码点与 `6×6` LED 指示灯：**`1 uipx`**

---

## 4. 像素字体排印与文案反 Slop 铁律

### 4.1 点阵排印硬约束

- **单一共享点阵字库**：全局复用唯一 `Unifont` CJK `FontVariation`（`embolden = 0.0`、`spacing_glyph = 1`，`1×` 字形图集显存），严禁回退系统矢量无衬线字体或叠加水平偏移伪粗体（避免双影糊字）。
- **严格整数字号阶梯**：所有 UI 字号经 `snap_font_size` 锁定为 **`12 / 24 / 36`**（`12px` 的正整数倍）；在 `IsleUiPixelViewport` 逻辑层以 `12 uipx` 为标准正文与键帽字号。
- **零常规态省略截断**：所有按钮、页签、卡带贴纸与状态栏宽度须为完整中文词组留足余量，常规分辨率与 `320px` 窄屏壳层下均不得出现 `..` / `…` 截断（由 `isle_ui_text_truncation_check.gd` 与 `web_shell_check.cjs` 自动巡检）。

### 4.2 产品文案反 Slop 禁令与机械门禁映射

| 禁止模式（Slop 形态） | 违规反例 | 1.0 合规写法 | 机械门禁 |
|---|---|---|---|
| **保姆式「点击…即可」教学句** | `点击右侧口袋物品即可收纳`<br>`点击下方按钮开启新家园` | 直接留空 `""`（双栏结构已自明）或只写客观状态 `暂无家园存档` | `lint_valley_contracts.py` `M6` |
| **括号内塞操作说明书** | `选择搭档外形（点击切换）`<br>`外观装扮（左侧码头实时预览）` | `搭档外形`<br>`外观装扮` | `lint_valley_contracts.py` `M6` |
| **画布常驻键鼠教学横幅** | `左键绘制 · 右键吸色 · 拖拽3D人偶可自由旋转` | 移除常驻说明条；工具图标与光标态本身表达当前工具职责 | `lint_valley_contracts.py` `M6` |
| **冗余双层同名标题** | 顶部已选中 `[仓库]` 页签，下方框内再印一行 `仓库` | 有明确选中页签或图标时去掉重复内标题；多档切换用单键 Toggle 或滑条 | 视觉走查 & `M6` |
| **伪系统黑话与文艺鸡汤** | `// MAI_OS v1.0`、`[SYS] READY`、抒情副标题 | 直白自然的日常中文名称（如 `选择家园存档`、`生活印记`） | `lint_valley_contracts.py` `M6` |
| **未接 AI 时硬拼假台词/假未读** | 离线模板拼凑口语寒暄、空槽塞假默认角色 | 未接入外部 Agent / MaiBot 时保持安静与客观状态展示 | `AGENTS.md` & `M6` |
| **开发开关挤占主导航底栏** | 新建家园每步底栏居中常驻 `[全服饰关]` | 开发快捷开关仅在服饰相关区域以低调局部胶囊呈现，主底栏保持纯粹 `[上一步] [下一步]` | 视觉走查 |
| **废弃货币词与超限弹窗** | `铃钱`、`里数`、`里程+`；新增顶层弹窗突破上限 | 货币严格锁定 **`G`** 与 **`印记`**；`MODAL_DEFS <= 34`，`APPS == 16` | `M5` & `M8` |

---

## 5. 双层像素图标系统与反 Mixel 铁律

Mai Valley 采用两档严格对齐像素网格的功能图标体系（定义于 `IslePixelIconAtlas` 与 `IsleMillenniumTheme`）：

1. **Tier 1 — `12×12` 紧凑双色像素图标（`ICONS_12` + `ICON_DUOTONE`）**：
   - 用于常规高度键帽、页签、列表行前缀与状态胶囊。
   - 每个图标必须在 `ICON_DUOTONE` 中登记专属 `[主结构色, 语义点缀色]` 双色对，并在 `12×12` 视觉重心框内居中。**严禁**引用未在像素图集中定义的图标名，杜绝穿透至矢量 `ValleyPocketUiTheme.get_icon()` 画出抗锯齿单色圆块。
2. **Tier 2 — `20×20` 原生多色像素图标（`ICONS_20`，居中承载于 `24×24 uipx`）**：
   - 用于翻盖掌机 16 应用桌面、所有弹窗空状态徽章（`draw_empty_state(..., 24)`）、桌面四角图标键及工具环。
   - 采用分层实物构造（外轮廓深边 + 受光主面 + 语义高光点缀），在 `24 uipx` 尺寸下无需文字即可一眼认出具体器物。
3. **三条反 Mixel（混用像素粒度）红线**：
   - **禁止 `12→24` 粗块放大**：凡以 `size_px >= 20` 渲染的常驻或空状态图标（如 `package`、`chat`、`fish`、`gift`、`mail`、`envelope_open`、`status_heart`、`terminal`、`compass`、`piece`、`focus_timer` 等），必须在 `ICONS_20` 中提供原生 `20×20` 像素稿，严禁由 `12×12` 按 `scale_i = 2` 放大成 `2×2` 粗锯齿块与同屏 `1×1` 家具缩略图并排。
   - **预览徽章放大上限 `<= 2×`**：掌机上屏等大尺寸展示位放大 `24×24` 图标时，最高锁定 **`2×`（`48×48 uipx`）** 且须嵌于带内边框/暗格线的硬件徽章底座内，严禁裸放 `3×`（`72×72 uipx`，实机 `6×6` 屏幕像素巨块）与 `1×` 12px 正文混排。
   - **器物隐喻唯一与零碎缝**：每个核心功能须有独立器物轮廓（如「专注」使用沙漏/番茄钟 `focus_timer` 而非复用通用挂钟 `clock`）；相邻色块要么无缝贴合，要么留出 `>= 2 uipx` 明确间隙，不留 `1px` 视觉噪点窄缝。

---

## 6. 动效与机械触感分级

全仓动效由 `IsleMotion` 统一收口，遵循「高频操作零拖泥带水，核心掌机玩具保留清脆弹性，全链路像素对齐」的分级准则：

| 交互层级 | 触发场景 | 时长与曲线规格 | 位移与缩放约束 |
|---|---|---|---|
| **高频快捷键开关** | `Tab` / `I` / `M` / `Esc` 键盘直达切换 | **`0ms` 瞬时切换**（或仅无阻塞焦点落定） | `scale = Vector2.ONE`，不播入场滑行，绝不拖慢连续操作 |
| **机械键帽微动** | `IsleMillenniumButton`、`PocketKeyButton`、`draw_keycap` | 按下 `45ms`（轻点保底可见 `75ms`），回弹 `95ms` `TRANS_QUINT` + `EASE_OUT` | **`scale` 恒锁定 `Vector2.ONE`**（零 Hover 放大）；仅驱动整数 `+1..2 uipx` 键面下沉吃进裙边 + 顶缘高光反转 + 硬件微动音效 |
| **常规弹窗进出** | 标准业务 Modal 打开 / 关闭 | 打开 `135–160ms`；关闭 `95–115ms`（非对称快收；跳转新弹窗前同步瞬关） | `scale = Vector2.ONE`，仅做 `<= 10 uipx` `roundf` 整数位移 + 透明度过渡 |
| **页签内容切换** | 弹窗内部 Tab 切换 | `110–130ms` `ease_out_ui` | 仅在弹窗已稳态打开后做 `4 uipx` 整数微落定，严禁与弹窗打开动画叠加双倍位移 |
| **源点感知浮层** | `IsleContextMenu` 胶囊与侧挂票据、色盘弹出层、货架托盘 | 打开 `140–165ms` `ease_out_gentle_back`；Esc/点外部关闭 `90–110ms` | 沿触发锚点 `_anchor_pos` 指向浮层中心的单位向量整数偏移 `6–8 uipx` 涌现，严禁侧挂时仍死板垂直上下滑 |
| **悬停提示接力** | HUD 顶栏与图标键 `_hover_chip_layer` / `_hint_layer` | 冷启动延迟 **`200ms`**；`150ms` 热窗口内相邻键切换 **`0ms` 瞬时接力** | 扫过一排图标键不频闪；全面禁用引擎原生 `tooltip_text` 与 `StyleBoxFlat.new()`（`M6`） |
| **四大保留玩具面 + 光圈转场** | ① `IsleNookPhone` 翻盖（`380ms` 铰链展开 + 双扫描线唤醒 + 对角波浪 + `4px` 跳格）<br>② `IsleToolRingUi` 工具环（`165ms` 星芒弹出 + `+6px` 悬停外推）<br>③ `IsleReactionsUi` 表情轮（`170ms` 星芒弹出）<br>④ `IsleTerraformingBar` 营造底栏（`175ms` 进 / `130ms` 收）<br>⑤ `IsleUiRoot` 像素光圈切房（`150ms` 收拢 + `25ms` 换景 + `220ms` 展开） | 各自保留标志性物理玩具曲线；**全局严禁 `Tween.EASE_IN`**（`M6` 强制 `== 0`） | 开启 `IsleMotion.is_reduced_motion()` 时统一降级为 `<= 160ms` 纯透明度过渡；动画结束当帧必须 `set_process(false)` 零后台空转 |

---

## 7. 2.5D HD-2D 场景构建与建筑接地契约

1. **`-28.5°` 固定朝北斜俯视舞台铁律（North-Facing Stage-Set Rule）**：
   - 户外镜头俯仰角基准恒为朝北 `-28.5°`，所有带顶建筑、门廊、凉亭、摊位与联排街屋均按「面向南侧观众席的微缩舞台」建模。
   - 凡可走入或可落座的交互点，必须落在南檐自然可视带内（站立交互距南檐外缘 **`<= 1.5 m`**，落座交互 **`<= 2.9 m`**）；可穿行拱门（`pass_through_arch`）进深必须 **`<= 1.5 m`** 并采用左右双柱复合碰撞体。
   - **严禁**整栋屋顶半透明淡出或 Bayer 网格抖动溶解；局部树冠/遮挡透视严格受控于全局 4 焦点 X-Ray 预算。
2. **三维接地与全高程防漂浮法则**：
   - **模型局部高度接触 AO（`v_local_y`）**：`toon_palette.gdshader` 与 `toon_palette_opaque.gdshader` 对非发光落地建筑、栅栏与家具按模型局部高度 `v_local_y ∈ [-0.02, 0.16]` m 施加底部接触压暗（`1–2px` 扎实接缝），确保无论摆在 `L1` 平地、`L2`（`+1.32m/+1.8m`）与 `L3` 高台还是桥坡底座上均稳固生根，绝不因世界坐标 `v_world_y > 0` 而悬空发飘。
   - **严禁前立面椭圆假阴影**：正交斜俯视下，朝南建筑正面与笔直墙根严禁在 `+Z`（屏幕下方）铺设半透明灰黑椭圆贴片（会产生墙体悬空错觉）；树干草地接触阴影（`meadow_grass.gdshader`）统一向 `-Z` 背光侧微偏 `0.06 * r_sc`。
   - **户外点光源白昼衰减与色阶量化**：篝火、灯笼与路灯的 `OmniLight3D` 能量随白昼照度平滑衰减（杜绝正午草地刺眼荧光黄绿光斑），且 `meadow_grass.gdshader` 与 `toon_palette*.gdshader` 保持一致的 Bayer 像素抖动量化暖光池。
   - **角色像素对齐与贴地影碟**：`voxel_character.gdshader` 在主相机渲染通道开启正交像素网格对齐（阴影通道关闭防抖动）；脚底由 `resident_shadow_disc.gdshader` 绘制暖冷交融柔边椭圆并随离地高度自适应收缩。
3. **`442×278` 融合后处理管线（`outline_post.gdshader`）**：
   - 在低分原图空间一次性完成：深度与法线不连续处的 `1px` `#422A2D` 选择性外描边与内凹腔体 AO、高亮暖光柔晕（Halation）、远岸天际空气透视（昼/雨/暮/夜四态插值）以及天光染色丝绒暗部托底（`shadowFloor`），保证树荫与夜景暗部清澈透气、绝不死黑结块。

---

## 8. 桌面端（`Forward+`）与网页端（`gl_compatibility` / `shell.html`）一致性门禁

1. **跨渲染器着色器等价**：
   - 所有 `.gdshader` 必须同时通过桌面 Metal/Vulkan `Forward+` 与 WebGL2 `gl_compatibility` 编译校验（`M2`）：`instance uniform` 数量严格为 `0`，禁止对可能为负的值直接调用 `pow()`，且在 `#if CURRENT_RENDERER == RENDERER_COMPATIBILITY` 分支显式执行 `mv_srgb_to_lin` / `mv_lin_to_srgb` 色彩空间对齐。
   - 室内舞台在 Web 端启用 `WEB_MAX_OMNI_LIGHTS = 7` 点光源预算裁剪，确保低功耗核显与移动端浏览器帧率稳定、色调与桌面端一致。
2. **`valley/web/shell.html` 移动原生与掌机壳层契约**：
   - 声明 `<meta name="color-scheme" content="light">` 与 `<meta name="mobile-web-app-capable" content="yes">`，禁止在 `viewport` 中锁死 `maximum-scale=1.0` 或 `user-scalable=no`（双指缩放由 `#canvas { touch-action: none; }` 独立接管，错误诊断区 `#mv-notice` 保持 `user-select: text; touch-action: pan-y;` 可复制排障）。
   - 页面高度采用 `100dvh` 动态视口避免移动端浏览器地址栏裁切；粗指针触控设备（`@media (pointer: coarse)`）操作键最小高度 **`>= 44px`**；`<= 380px` 窄屏标题平滑阶梯回退至 `12px` 整数点阵字并允许状态行换行，零省略号截断；`prefers-reduced-motion: reduce` 下不定进度条动画降速至 `9s` 而非置 `none`（防止 Chromium 空槽断条）。
3. **视觉与 UI 改动必跑验收清单**：

```sh
# 1. 全仓 7 项机械契约门禁（含 M1 纯黑像素==0、M2 视口/字体/WebGL2 着色器、M6 反 Slop/零 EASE_IN/零 StyleBoxFlat/零原生 Tooltip、M8 弹窗<=34 & 应用==16）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 2. Web 壳层结构、响应式触控尺寸、反截断与分片缓存单元测试
node valley/tools/web_shell_check.cjs
python3 -m unittest valley/tools/test_web_pages_chunk_cache.py -v

# 3. 全弹窗点阵文本零截断、主界面卡带选档、掌机双击交互与营造底栏专项回归
for t in isle_ui_text_truncation_check isle_title_screen_check isle_hud_phone_dblclick_r34_check isle_miles_and_scrollbar_ux_check isle_m7_terraforming_check; do
  /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s "tools/${t}.gd" -- --no-resident-gateway
done
```

> **实机帧终检要求**：凡改动着色器、光照、机壳令牌、图标图集或核心弹窗排版，必须在真实 **Metal / Vulkan `Forward+`（`1320×828`）** 窗口下抓帧目视核验（严禁仅凭软件光栅化或 `--headless` 宣告完成），确认全屏 `pure_black_px == 0`、无 `2×2`/`3×` 违和 Mixel、无文字截断与保姆教学残余。
