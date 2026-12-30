# Mai Valley 美学与像素视觉规范

> 状态：**1.0 视觉与交互基础规范** · 2026-12-30  
> 适用基线：`valley` 1.0 主线（Godot 4.7.2 桌面 `Forward+` 与 WebGL2 `gl_compatibility`、`442×278` 世界视口、`IsleUiPixelViewport` 整数像素 UI、`MODAL_DEFS <= 34`、`APPS == 16`、`lint_valley_contracts.py` M1–M8 机械门禁）  
> 关联文档：[工程准则与门禁红线](../AGENTS.md) · [文档总索引](README.md) · [原创玩法决定](maivalley-gameplay.md) · [实现进度与规格账本](phase_progress.md) · [网页版构建说明](../web/README.md)

---

## 1. 视觉总纲：晴空微缩箱庭与温润千禧掌机

Mai Valley 1.0 的视觉体验建立在三项互相咬合的美学支柱上，所有新增场景、控件、图标、着色器与网页壳层均以此为唯一准绳：

1. **高留白静息世界（克制微缩视野）**：常规漫游态保持 **>95% 无遮挡世界画面**。`IsleHud` 严格收敛为四角独立硬件浮岛（左上功能键排、右上状态胶囊、左下时钟日历卡、右下小地图与口袋/工具键），画面中央与底边严禁常驻操作说明横幅、跑马灯或未换肤调试框。
2. **晴空整数像素微缩箱庭（明亮通透 HD-2D 质感）**：3D 正交世界锁定 `442×278` 低分渲染（裁剪四周 `1px` 描边保护边后有效画面 `440×276`，对应 `16.0 px/m` 像素密度），经深度/法线重建 `#422A2D` 暖褐墨线选择性描边、天光染色暗部底色与暖高光柔晕后，整数对齐放大至窗口；全画面任意帧严格满足 **`pure_black_px == 0`**（`M1`）。
3. **温润千禧掌机触感（模压暖奶油硬件拟物）**：UI 与 `valley/web/shell.html` 共享统一的暖亚麻与模压奶油塑胶硬件语言（三材质层级、可按压物理裙边键帽、点阵墨水液晶屏与清脆机械微动音效），彻底清零暗黑科幻 HUD、毛玻璃 SaaS 悬浮卡片、常规业务界面的黑底绿字调试终端及引擎/浏览器原生未换肤控件。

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
   - **UI 像素视口（`IsleUiPixelViewport`）与逻辑 `uipx` 断点红线**：按 `ui_pixel_scale = clampi(mini(floor(W / 540), floor(H / 360)), 1, 6)` 动态计算整数倍率（在 `1320×828` 标准桌面窗口下为 `2×`，逻辑画布 `Control.size` 为 **`660×414 uipx`**；`1×` 基准为 `540×360 uipx`，超紧凑视口为 `440×276 uipx`）。所有 `Control` 与 `_draw()` 坐标、图标锚点与文字基线必须经 `roundf` / `floorf` 对齐整数 `uipx`；一切响应式断点与图标显隐判断**必须**基于逻辑 `uipx`（紧凑态 `<= 560 uipx`、桌面宽态 `>= 600 uipx`）或键帽自身 `rect.size.x`，**严禁**拿物理窗口像素宽度（如 `740..860`）与 `Control.size.x` 比较（会导致 `1320×828` 桌面端误判为窄屏并剥离工具图标）。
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

## 4. 像素字体排印、结构做减法与反 Slop 铁律

### 4.1 点阵排印硬约束

- **单一共享点阵字库**：全局复用唯一 `Unifont` CJK `FontVariation`（`embolden = 0.0`、`spacing_glyph = 1`，`1×` 字形图集显存），严禁回退系统矢量无衬线字体或叠加水平偏移伪粗体（避免双影糊字）。
- **严格整数字号阶梯**：所有 UI 字号经 `snap_font_size` 锁定为 **`12 / 24 / 36`**（`12px` 的正整数倍）；在 `IsleUiPixelViewport` 逻辑层以 `12 uipx` 为标准正文与键帽字号。
- **中文行首避头点（CJK Kinsoku）统一折行**：多行对话气泡、桌游手牌说明卡与列表摘要统一经 `IsleMillenniumTheme.wrap_text_px` 按像素宽度折行，严禁句逗点、顿号、冒号、右括号及后引号（`、。，！？；：）》」』】…`）落于行首；桌面常规视口（如 `1320×828`）下双行卡片说明区必须完整折行展示，严禁在下方留有余高时单行硬截断为 `..`。
- **营造与工坊材料统一计量格式（`已有 / 需用`）**：岛屿施工底栏（`IsleTerraformingBar`）、手作料理（`IsleDiyModal`）与木工坊（`IsleWoodcraftStudioModal`）统一采用完整中文词组与 **`已有 / 需用`** 数值顺序（如 `口袋+仓库  石头 0 / 1`），严禁反向写成 `×需用 / 已有`（如 `×1 / 0`）或截断成残词（如 `口袋+仓`）；价格数字与货币单位 `G` 之间固定保留单空格（如 `1,200 G`）。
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

### 4.3 结构性控件做减法四项铁律（Structural UI Subtraction Law）

除字面文案外，所有 HUD、浮层与业务弹窗必须从控件结构层面执行减法，杜绝「每个字都合规、拼在一起满屏冗余控件」的结构性 Slop：

1. **常规界面零暗黑调试终端，完整保留标题页千禧显示器冷启动仪式**：游戏内所有 HUD、浮层、设置页与业务弹窗全程保持 `#EDE4D3` 暖亚麻与奶油塑胶质感，**严禁**塞入暗黑开发后台框、黑底绿字 CLI 调试终端或 `// ... OS` 伪系统铭牌；**唯一标志性硬件开场例外**为 `IsleTitleScreen` 的**千禧显示器冷启动开机唤醒序列**（`千禧显示器开机唤醒 → 3D 港湾主界面`，含显示器通电显像与按键/点击跳过衔接），作为玩家进入晴空港湾前的专属千禧硬件仪式完整保留。
2. **零静息 / 离线 / 默认态占位胶囊**：当系统处于常规、单人、离线或零欠款稳态时，**严禁**渲染播报「当前无事发生」的状态胶囊或横幅（如 `海港 · 单人漫步`、`未连接`、`无房贷`、`当前无待还房贷`、`暂无存档`、`当前停靠：…`、`未选物品`）；状态徽章仅在联机在线、异常告警或存在可点击待办时按需出现。
3. **世界优先的按需展开与收敛控件**：
   - 覆盖 3D 视口的输入控件（如海港发言栏）静息态必须折叠为单颗紧凑触发键（`[发言]` 或按 `Enter` 展开），提交、空按 `Enter`、`Esc` 或点击 3D 世界即刻收起并归还镜头焦点；无问答规则的桌游对局严禁常驻作答输入框。
   - 单一维度的多档选项或预设（如对称模式、3D 镜头视角、专注时长、堆叠拆分、规则/自由模式）必须收敛为**单键循环切换（Toggle）**或**可长按拖动的整数滑条（Slider）**，严禁平铺成 3–8 颗独立文字按钮排，也不在未修改默认态时常驻激活「恢复默认 / 重置」按钮；设置页聚焦高频视听偏好，严禁塞入原始端口号或细碎权限开关矩阵。
4. **单一关闭出口、去文字图标键与唯一 `MaiValley` 品牌标识**：
   - 已具备右上 `[×]`、`Esc` 与点外部即关（Light-Dismiss）的弹窗、选色浮层、说明书与确认卡，**严禁**再放重复的底部 `[取消]`、`[关闭]`、`[< 返回]` 或图标文字双叠的 `[× 收起]`。
   - 图标语义明确的操作键（`close`、`rotate`、`undo`、`redo`、`chevron_left/right`、`camera`）直接采用无字紧凑图标键帽 + 悬停短提示，去掉冗余文字标签以缩减浮层占地。
   - 原生窗口标题、网页壳层与游戏内品牌名全局唯一锁定 **`MaiValley`**（严禁双语叠印 `麦麦谷 · MaiValley` 或带空格 `Mai Valley`）；自明界面标题直取核心对象名（家园名、伙伴名、当前步骤名），严禁拼接 `「%s · 地图」`、`「%s · 对话」`、`「新建家园 · …」` 复合标题或重复内层分栏小标题。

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

### 6.1 交互层级与曲线预算

| 交互层级 | 触发场景 | 时长与曲线规格 | 位移与缩放约束 |
|---|---|---|---|
| **高频快捷键开关** | `Tab` / `I` / `M` / `B`（营造底栏）/ `U`（屋顶剖切）/ `R`（旋转）/ `Ctrl+Z` 与 `Ctrl+Y`、`Shift+Ctrl+Z`（全工坊对称撤销重做）/ `Esc` 键盘直达 | **`0ms` 瞬时切换**（`V` 俯视镜头在 `reduced_motion` 下同步置 `immediate = true`） | `scale = Vector2.ONE`，按键当帧立即生效，不播入场/退场滑行，绝不拖慢连续操作 |
| **机械键帽微动** | `IsleMillenniumButton`、`PocketKeyButton`、`draw_keycap` | 按下 `45ms`（轻点保底可见 `75ms`），回弹 `95ms` `TRANS_QUINT` + `EASE_OUT` | **`scale` 恒锁定 `Vector2.ONE`**（零 Hover 放大）；仅驱动整数 `+1..2 uipx` 键面下沉吃进裙边 + 顶缘高光反转 + 硬件微动音效 |
| **常规弹窗进出** | 标准业务 Modal 打开 / 关闭 | 打开 `135–160ms`；关闭 `95–115ms`（非对称快收；跳转新弹窗或 `Esc` `close_all_modals(true)` 时同步瞬关） | `scale = Vector2.ONE`，仅做 `<= 10 uipx` `roundf` 整数位移 + 透明度过渡 |
| **页签内容切换** | 弹窗内部 Tab 切换 | `110–130ms` `ease_out_ui` | 仅在弹窗已稳态打开后做 `4 uipx` 整数微落定，严禁与弹窗打开动画叠加双倍位移 |
| **源点感知浮层** | `IsleContextMenu` 胶囊与侧挂票据、色盘弹出层、货架托盘 | 打开 `140–165ms` `ease_out_gentle_back`；Esc/点外部关闭 `90–110ms` | 沿触发锚点 `_anchor_pos` 指向浮层中心的单位向量整数偏移 `6–8 uipx` 涌现，严禁侧挂时仍死板垂直上下滑 |
| **悬停提示接力** | HUD 顶栏与图标键 `_hover_chip_layer` / `_hint_layer` | 冷启动延迟 **`200ms`**；`150ms` 热窗口内相邻键切换 **`0ms` 瞬时接力** | 扫过一排图标键不频闪；鼠标移出窗口（`NOTIFICATION_WM_MOUSE_EXIT`）立即复位悬停态；全面禁用引擎原生 `tooltip_text` 与 `StyleBoxFlat.new()`（`M6`） |
| **四大保留玩具面 + 光圈转场** | ① `IsleNookPhone` 翻盖（`380ms` 铰链展开 + 双扫描线唤醒 + 对角波浪 + `4px` 跳格）<br>② `IsleToolRingUi` 工具环（`165ms` 星芒弹出 + `+6px` 悬停外推）<br>③ `IsleReactionsUi` 表情轮（`170ms` 星芒弹出）<br>④ `IsleTerraformingBar` 营造底栏（鼠标触发 `175ms` 进 / `130ms` 收；键盘 `B`/`Esc` 走 `0ms`）<br>⑤ `IsleUiRoot` 像素光圈切房（`150ms` 收拢 + `25ms` 换景 + `220ms` 展开） | 各自保留标志性物理玩具曲线；**全局严禁 `Tween.EASE_IN`**（`M6` 强制 `== 0`） | 开启 `IsleMotion.is_reduced_motion()` 时统一降级为 `<= 160ms` 纯透明度过渡；动画结束当帧必须 `set_process(false)` 零后台空转 |

### 6.2 微交互连续性与触觉阻尼契约（`005` / `015` / `016` / `020`）

1. **轻提示与通知原位宽度形变（`016 Toast Continuity`）**：
   - `IsleHud` 顶部胶囊轻提示与 `_MillenniumNoticeOverlay` 通知浮层在展示或退场途中被新消息接替时，必须在既有实例上原位平滑插值整数胶囊宽度（`_toast_draw_w`）与文案，**严禁**销毁重建造成 `+12 uipx` 二次弹跳或遮罩闪烁。
   - 港湾桌游邀请胶囊与 `3-2-1` 拍照倒计时胶囊采用 `130ms` 顶缘锚点 `-4 uipx` 整数微落定；自动存档指示灯仅在状态位翻转时触发局部重绘，且 `reduced_motion` 下保持常亮静默不频闪。
2. **分段滑条与拨动开关滑轨阻尼（`020 Choice Controls`）**：
   - 设置页（`IsleSettingsModal`）与角色工坊（`ValleyCharacterStudio`）的离散档位滑条采用 **`90ms`** 整数滑块滑行，二元硬件拨动开关（`24×12 uipx`）采用 **`100ms`** 滑轨行程过渡，还原精密机械拨片阻尼；`reduced_motion` 或 `--headless` 下自动收敛为 `0ms`。
3. **口袋物品拖拽抬升卡位与归位落座（`005 Drag to Reorder`）**：
   - `IslePocketModal` 抓起物品瞬间施加 **`-3 uipx`** 垂直抬升卡位（pickup lift detent）、下方暖色接触阴影与目标槽预览落点框；松手交换或取消拖拽时，通过 **`110ms`** 整数坐标代理平滑落入目标格或原格，严禁 `0ms` 瞬移跳变。
4. **标题→选档卡带→码头登岛连续衔接（`015 UI Continuity`）**：
   - 主标题静息背景层（`_settled_layer`）在打开/关闭选档或设置浮层时执行 `130ms` 透明度交叉过渡，避免 `0ms` 硬切。
   - `IsleSaveManagerModal` 卡带槽聚焦采用 `95ms` `0 → +3 uipx` 预落位，确认读档（`begin_slot_transition`）时驱动 `110ms` `+3 → +7 uipx` 插针咬合下沉。
   - 码头登岛登记（`IsleOnboardingUi`）首帧前同步应用选定半球与月份季节预览（杜绝冬月首帧闪现夏绿），面板打开走标准 `animate_modal_open`，前后翻步驱动 LCD 阅读区 `110ms` `±6 uipx` 方向性整数落定。

---

## 7. 2.5D HD-2D 场景构建与建筑接地契约

1. **`-28.5°` 固定朝北斜俯视舞台铁律（North-Facing Stage-Set Rule）**：
   - 户外镜头俯仰角基准恒为朝北 `-28.5°`，所有带顶建筑、门廊、凉亭、摊位与联排街屋均按「面向南侧观众席的微缩舞台」建模。
   - 凡可走入或可落座的交互点，必须落在南檐自然可视带内（站立交互距南檐外缘 **`<= 1.5 m`**，落座交互 **`<= 2.9 m`**）；可穿行拱门（`pass_through_arch`）进深必须 **`<= 1.5 m`** 并采用左右双柱复合碰撞体。
   - **严禁**整栋屋顶半透明淡出或 Bayer 网格抖动溶解；局部树冠/遮挡透视严格受控于全局 4 焦点 X-Ray 预算。开启建筑与 1m 方块**「透视屋顶」**（`KEY_U` 或步入自砌封顶空间）时，7 类坡顶/穹顶与烟囱整体归入 `BuildingRoofGroup` 隐藏（保留 `flat_parapet` 可行走天台底座）并显露 **`0.18 m` 深木圈梁 + 下沉暖橡木阁楼封板**，`IsleVoxelBlocks` 对切面下的 1m 墙顶补齐 `+Y` 实心封口面；一切碗盘花盆等器物盛具须由单面水密旋转环体（`_add_hollow_ring`）构建真实凹腔壁厚，杜绝空心纸片墙筒与实心圆柱积木感。
2. **三维接地与全高程防漂浮法则**：
   - **模型局部高度接触 AO（`v_local_y`）**：`toon_palette.gdshader` 与 `toon_palette_opaque.gdshader` 对非发光落地建筑、栅栏与家具按模型局部高度 `v_local_y ∈ [-0.02, 0.16]` m 施加底部接触压暗（`1–2px` 扎实接缝），确保无论摆在 `L1` 平地、`L2`（`+1.32m/+1.8m`）与 `L3` 高台还是桥坡底座上均稳固生根，绝不因世界坐标 `v_world_y > 0` 而悬空发飘。
   - **严禁前立面椭圆假阴影**：正交斜俯视下，朝南建筑正面与笔直墙根严禁在 `+Z`（屏幕下方）铺设半透明灰黑椭圆贴片（会产生墙体悬空错觉）；树干草地接触阴影（`meadow_grass.gdshader`）统一向 `-Z` 背光侧微偏 `0.06 * r_sc`。
   - **户外点光源白昼衰减与色阶量化**：篝火、灯笼与路灯的 `OmniLight3D` 能量随白昼照度平滑衰减（杜绝正午草地刺眼荧光黄绿光斑），且 `meadow_grass.gdshader` 与 `toon_palette*.gdshader` 保持一致的 Bayer 像素抖动量化暖光池。
   - **角色像素对齐与贴地影碟**：`voxel_character.gdshader` 在主相机渲染通道开启正交像素网格对齐（阴影通道关闭防抖动）；脚底由 `resident_shadow_disc.gdshader` 绘制暖冷交融柔边椭圆并随离地高度自适应收缩。
3. **`442×278` 融合后处理管线（`outline_post.gdshader`）**：
   - 在低分原图空间一次性完成：深度与法线不连续处的 `1px` `#422A2D` 选择性外描边与内凹腔体 AO、高亮暖光柔晕（Halation）、远岸天际空气透视（昼/雨/暮/夜四态插值）以及天光染色丝绒暗部托底（`shadowFloor`），保证树荫与夜景暗部清澈透气、绝不死黑结块。

---

## 8. 桌面端（`Forward+`）与网页端（`gl_compatibility` / `shell.html`）一致性门禁

### 8.1 世界环境光与嵌入式 3D 工坊视口（`own_world_3d` `SubViewport`）跨端等价契约

主世界与所有独立 `own_world_3d` 嵌入式 3D 舞台（`IsleVoxelFittingStage` 试衣转盘、`IsleCulinaryStage` 料理台、`IsleWoodcraftStudioModal` 木工坊、`IsleTabletopBoard3D` 桌游 3D 棋盘、`ValleyCharacterStudio` 角色工坊）必须严格遵守以下四条跨渲染器等价铁律，确保桌面 `Forward+` 与桌面/网页 `gl_compatibility`（WebGL2）色相与明度零偏差：

1. **按实际渲染方法缩放 `gl_compatibility` 环境光（`0.05×` 基准补偿）**：
   - Godot `gl_compatibility` 管线在独立 sRGB 编码后叠加环境光，未缩放会导致场景与工坊模型产生 `+8.5..+23.0` sRGB 亮度过曝（暖粉软垫漂白成灰白、夜景暖黄窗光爆白）。
   - 主世界 `set_world_ambient_energy()` 及采用自定义卡通色阶材质的独立 `SubViewport` `Environment.ambient_light_energy`，**必须且只能**依据当前实际渲染后端（`not uses_forward_plus()` 或 `RenderingServer.get_current_rendering_method() == "gl_compatibility"`）乘以 **`0.05×`** 校准系数（料理暖汤微缩台取 `0.08×`；采用引擎内置 `diffuse_lambert` 的独立棋盘舞台须避免对 `PackedColorArray` 调色板重复做 `sRGB→Linear` 转换并按实测明度标定 `~1.08×`，确保跨渲染器 `|ΔLuma| <= 2.0`）；**严禁**以 `OS.has_feature("web")` 或 `performance_tier == "quality"` 作为判定条件（否则桌面 `gl_compatibility` 与网页 `"turbo"` 档会漏乘导致 `20×` 环境光过曝）。
2. **卡通色阶材质单主平行光铁律（最多 1 盏 `DirectionalLight3D`）**：
   - `toon_palette*.gdshader` 在每次 `LIGHT_IS_DIRECTIONAL` 通道均输出完整 `1.0 × ramp_col` 漫反射阶梯（不随辅光 `light_energy` 线性衰减）。任何世界或嵌入式 3D 工坊内**最多只允许配置 1 盏主 `DirectionalLight3D`**；背光面补光一律交由环境天光承担，严禁叠加第二盏 `fill_light` 平行光引发 `200%` 双倍曝光。
3. **按需渲染 3D 舞台全量开启完整 `OutlinePostShader`（`hd2d_enabled = false, turbo_mode = false`）**：
   - 所有 `UPDATE_ONCE` 按需刷新的嵌入式 3D 转盘与体素桌游棋盘（含 `IsleTabletopBoard3D`）必须在相机前挂载 `2×2` `OutlinePostShader` 后处理网格，并统一锁定 **`hd2d_enabled = false`**（关闭户外空气透视雾与高光柔晕，保障木漆、布料与釉色色卡精确还原）与 **`turbo_mode = false`**（`UPDATE_ONCE` 静息态 GPU 开销为 `0`，在 WebGL2 上同样完整保留 `#422A2D` `1px` 选择性墨线、内凹腔体 AO 与 `1px` 细线柔化）。
   - 当全屏不透明业务弹窗完全遮挡主世界时，可将底层主 3D `SubViewport` 置为 `UPDATE_DISABLED`（保留原始像素尺寸，窗口尺寸变更时触发单帧 `UPDATE_ONCE`），消除后台无意义 3D 重绘。
4. **温润工坊背景底色（禁用冷青灰）**：
   - 嵌入式 3D 舞台 `Environment.background_color` 统一取自暖羊皮纸或温润深石板色系（如木工/试衣/料理台 `#EDE6D6`、`#F2ECE0`，桌游深石板桌面 `#233B3F`），**严禁**使用冷青灰（如 `#E5EEF2`）造成暖调器物边缘偏冷发灰。

### 8.2 跨渲染器着色器编译与光源预算门禁

- 所有 `.gdshader` 必须同时通过桌面 Metal/Vulkan `Forward+` 与 WebGL2 `gl_compatibility` 编译校验（`M2`）：`instance uniform` 数量严格为 `0`，禁止对可能为负的值直接调用 `pow()`，且在 `#if CURRENT_RENDERER == RENDERER_COMPATIBILITY` 分支显式执行 `mv_srgb_to_lin` / `mv_lin_to_srgb` 色彩空间对齐。
- 水面着色器（`acnh_water.gdshader`）对岸线灯笼与篝火 `OmniLight3D` 倒影须与草地/卡通材质同步做 3 阶 Bayer 像素抖动量化与白昼照度衰减（`day_damp`），保持像素水体颗粒感一致。
- 室内舞台在 Web 端启用 `WEB_MAX_OMNI_LIGHTS = 7` 点光源预算裁剪，确保低功耗核显与移动端浏览器帧率稳定、色调与桌面端一致。

### 8.3 `valley/web/shell.html` 移动原生、焦点移交与生命周期契约

- **移动原生视口与触控热区**：声明 `<meta name="color-scheme" content="light">` 与 `<meta name="mobile-web-app-capable" content="yes">`，禁止在 `viewport` 中锁死 `maximum-scale=1.0` 或 `user-scalable=no`（双指缩放由 `#canvas { touch-action: none; }` 独立接管，错误诊断区 `#mv-notice` 保持 `user-select: text; touch-action: pan-y;` 可复制排障）。页面高度采用 `100dvh` 动态视口并固定 `#canvas { position: fixed; inset: 0; }` 配合 `visualViewport` 滚动复位，抵御移动端地址栏与软键盘顶移；粗指针触控设备（`@media (pointer: coarse)`）操作键最小高度 **`>= 44px`**；`<= 380px` 窄屏标题平滑阶梯回退至 `12px` 整数点阵字并允许状态行换行，零省略号截断；`prefers-reduced-motion: reduce` 下不定进度条动画降速至 `9s` 而非置 `none`（防止 Chromium 空槽断条），并在加载台淡出前先落定确定态 `value = 100`。
- **加载期焦点隔离与首帧无感移交（`inert → focus`）**：`#mv-loader` 遮罩挂载期间 `#canvas` 保持 `inert` 属性（阻断后台盲按与焦点泄漏），流式字节计数 `#mv-status-bytes` 标记 `aria-hidden="true"`（避免屏幕阅读器逐分片播报，仅由异常区 `#mv-notice` 承载 `role="alert"`）；当引擎首帧就绪触发 `finishBootIfReady()` 交叉淡出加载台时，同步移除 `#canvas.inert` 并调用 `canvas.focus({ preventScroll: true })`，确保玩家首帧即可直接按 `Enter` 或方向键操作标题与选档卡带，同时挂载 `webglcontextlost` 存档安全提示。
- **WebAudio 全状态恢复**：音频上下文解锁与页面回前台监听（`visibilitychange → visible`、`window focus` 及首次交互手势）须同时覆盖 `'suspended'` 与 iOS/Safari 特有的 `'interrupted'` 状态，确保移动端锁屏或切标签页返回后声音可靠恢复。

### 8.4 视觉与 UI 改动必跑验收清单

```sh
# 1. 全仓 7 项机械契约门禁（含 M1 纯黑像素==0、M2 视口/字体/WebGL2 着色器、M6 反 Slop/零 EASE_IN/零 StyleBoxFlat/零原生 Tooltip、M8 弹窗<=34 & 应用==16）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 2. Web 壳层结构、响应式触控尺寸、焦点移交、反截断与分片缓存单元测试
node valley/tools/web_shell_check.cjs
python3 -m unittest valley/tools/test_web_pages_chunk_cache.py -v

# 3. 全弹窗点阵文本零截断、主界面卡带选档、掌机双击交互与营造底栏专项回归
for t in isle_ui_text_truncation_check isle_title_screen_check isle_hud_phone_dblclick_r34_check isle_miles_and_scrollbar_ux_check isle_m7_terraforming_check; do
  /Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path valley/godot -s "tools/${t}.gd" -- --no-resident-gateway
done
```

> **双渲染器实机帧终检要求**：凡改动着色器、世界光照、`Environment`、嵌入式 3D 工坊 `SubViewport`、机壳令牌、图标图集或核心弹窗排版，必须在真实 **Metal / Vulkan `Forward+`（`1320×828`）** 窗口下抓帧目视核验（涉及光照、着色器与 3D 工坊时须同步对比 **`--rendering-method gl_compatibility`** / WebGL2 实机画面，严禁仅凭软件光栅化或 `--headless` 宣告完成），确认跨渲染器明度/色相等价、全屏 `pure_black_px == 0`、无 `2×2`/`3×` 违和 Mixel、无文字截断与保姆教学残余。
