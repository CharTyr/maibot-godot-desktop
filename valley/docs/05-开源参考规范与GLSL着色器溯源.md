# 05 · 开源参考规范与 GLSL 着色器溯源

在构建 Mai Valley 起步 Demo（`valley/`）的程序化材质与风场着色器、实时 2D 操控手感、音频合成及视觉排版纪律时，项目核心参考了开源着色器研究库 **[gokayfem/glsl-studies](https://github.com/gokayfem/glsl-studies)**（第一核心参考源）与 Web 游戏工程体系 **[nexu-io/opengame](https://github.com/nexu-io/opengame/blob/main/README.zh-CN.md)**，并融合了 `artideck` 与 `open-design` 视觉规范。本文档记录完整的上游溯源、GLSL 编译避坑准则与面向 Mai Valley 后续迭代的可复用模块选型表。

---

## 一、第一核心参考源：[gokayfem/glsl-studies](https://github.com/gokayfem/glsl-studies)（MIT License）

`glsl-studies` 包含 454+ 份面向 WebGL2 / GLSL ES 3.00 的纯程序化图形学研究。`valley/src/shaders.js` 的户外物理风场与地表光影直接改编并像素化自其中 5 个核心模块：

### 1. 已集成进 `src/shaders.js` 的 5 个着色器模块对照

| 上游模块路径 | 核心数学与物理模型 | 在 `valley/src/shaders.js` 中的落点与呈现效果 |
| :--- | :--- | :--- |
| `common/wind.glsl` | 四阶阻尼受迫谐振子傅里叶级数合成阵风弯曲曲线，配合 `windTrait` 整数哈希注入每簇草的微相位滞后与叶尖高频颤动 | `windSpringHarmonic()`、`windResponse()`、`sampleMeadowWind()`：草海呈现真实麦浪传播波前与阵风回弹，而非机械同步摇摆 |
| `construction/lib/14_cobblestones.glsl` | 错缝行网格 + 圆角矩形有向距离场（SDF）刻画灰泥石缝 + 凸冠受光面与雨天水膜高光 | `shadeCobblestone()`：暖褐与青灰交错的斑岩鹅卵石小径，降雨时凸起石面浮现湿润冷调反光 |
| `construction/lib/04_tongue_and_groove_boards.glsl` | 交错企口木板接缝 + 各向异性噪声模拟早材/晚材木纹纤维 + 倒角高光与暗色铁钉眼 | `shadeWoodPlank()`：花园遮阳茶座脚下温润细腻的户外橡木栈道甲板 |
| `liquids/lib/14_rain_rings_on_a_pond.glsl` | `3×3` 邻域随机时间戳事件核 + 指数衰减扩散圆环波包 $\exp(-\lvert r - vt \rvert \cdot 22)(1 - t)$ | `sampleRainRipples()`：调高 `rainMix` 时，石板与草甸上随机绽开一圈圈真实的雨滴扩散涟漪 |
| `volumes/lib/17_embedded_lantern.glsl` | 柔和有理分式平方反比距离衰减场 + 双频正弦火光呼吸闪烁，在夜间局部抵消月夜冷蓝压暗 | `rebuildHomesteadTexture()` + 片元着色器暖光叠加阶段：篝火、街灯与木屋窗光在夜晚撑开温暖明亮的橙金安全圈 |

### 2. GLSL ES 3.00 / WebGL2 开发与移植避坑准则（源自 `glsl-studies/prompt.md`）

后续向 `valley/src/shaders.js` 扩展新着色器效果时，必须遵守以下经实测验证的 WebGL2 / SwiftShader 铁律：

1. **严禁对负数调用 `pow(x, 2.0)`**：在 GLSL ES 3.00 标准下，当 `x < 0.0` 时 `pow(x, y)` 结果未定义（即使指数为 `2.0` 也会在 SwiftShader/ANGLE 下产生黑色 `NaN` 坏点环）。平方一律手写 `float d = expr; d * d;`，任意幂次一律加下界保护 `pow(max(x, 1e-6), y)`。
2. **杜绝大尺寸局部数组（防 GPU 寄存器溢出）**：避免在片元着色器内声明 `vec3 arr[64]` 等大数组，只保留最优前 `K` 个候选标量并在需要时重算廉价哈希。
3. **先做精确保守下界剪枝（Conservative Lower-Bound Pruning）**：在 `3×3` / `5×5` 邻域搜索（如草叶、雨滴核、Voronoi 裂纹）中，优先访问中心格并在外圈循环前用平方距离下界提前 `continue`（注意平方比较前必须保证阈值 `thr > 0.0`）。
4. **静态编译与无头自检双门禁**：每次修改 `VERT_SRC` / `FRAG_SRC` 后，先通过 `glslangValidator -S vert` 与 `glslangValidator -S frag` 确认零编译警告/错误，再在浏览器或无头 Chromium 中校验 `window.__gameSelfTest().glError === 0`。

### 3. 面向 Mai Valley 后续版本的高契合 `glsl-studies` 候选模块清单

当 Mai Valley 扩展山谷水系、四季天气、更多建筑材质或魔法交互时，可优先从 `glsl-studies` 下述目录移植并适配到逻辑像素网格：

- **山谷溪流、池塘与钓鱼涟漪（`liquids/`）**：
  - `liquids/lib/15_river_riffle_over_cobbles.glsl`（鹅卵石浅滩溪流折光）
  - `liquids/lib/08_shoreline_swash_and_retreat.glsl`（湖岸轻浪拍岸与退潮湿痕）
  - `liquids/lib/02_expanding_capillary_wave_packet.glsl`（浮标/落水毛细波包扩散）
- **新建筑墙体、屋瓦与彩窗材质（`construction/`）**：
  - `construction/lib/12_dry_stone_wall.glsl`（干垒山石围墙）
  - `construction/lib/10_overlapping_slate_shingles.glsl` & `13_clay_roof_tiles.glsl`（青石板瓦与陶土瓦）
  - `construction/lib/11_lead_strips_joining_stained_glass.glsl`（温室/礼拜堂彩色镶嵌玻璃）
- **晨雾、雨后彩虹、余烬与冬日积雪脚印（`volumes/`、`thermal/`、`ice/`）**：
  - `volumes/lib/18_mist_against_backdrop.glsl`（山谷林间晨雾层次）
  - `volumes/lib/06_slatted_window.glsl`（室内百叶/格栅丁达尔体积光束增强）
  - `volumes/lib/34_fogbow_to_rainbow.glsl`（雨过天晴彩虹）
  - `thermal/lib/06_cooling_blackbody_ember_cracks.glsl`（壁炉与篝火暗红呼吸余烬）
  - `ice/lib/10_compressed_footprint_with_displaced_snow.glsl`（冬季雪地踩踏凹陷脚印，可直接复用 `uInteractTex` 的 `trample` 通道）
- **植被叶片与治愈系魔法特效（`leaves/`、`vfx_stylized/`）**：
  - `leaves/lib/01_ginkgo.glsl` & `02_japanese_maple.glsl`（秋季银杏与红枫落叶形态）
  - `vfx_stylized/lib/07_sakura_pink_healing_blossom.glsl` & `09_jade_wind_tornado_ribbons.glsl`（伙伴互动花瓣绽放与青翠风旋丝带）

---

## 二、Web 游戏工程与 3C 手感参考：[nexu-io/opengame](https://github.com/nexu-io/opengame/blob/main/README.zh-CN.md)

在角色控制、程序化反馈与可玩性自检契约上，项目参考了 `nexu-io/opengame`（`openmotion-game` 工程手册体系）的核心规范：

1. **锁定 `realtime-2d` 3C 剖面与 `CONFIG` 驱动架构**：
   - 移动速度、像素倍率、风力周期、三路环境混音比等可调参数全部收敛在 [src/config.js](../src/config.js) 的顶层 `DEFAULTS / CONFIG` 中，业务函数内不散落魔法数字。
   - 物理步进强制钳制帧间隔上限（`dt = Math.min(0.05, rawDt)`），杜绝切后台或帧率波动导致的穿墙隧穿与弹簧发散。
2. **宽容碰撞体（Forgiving Collider）与输入卫生**：
   - 角色物理碰撞圆半径（常规 `6.8px`，座椅处 `5.0px`）显著小于视觉立绘尺寸（`34×46px`），保证树冠背后可自然穿行、擦过桌椅边缘顺畅无阻。
   - 方向键反向即时抵消（`OPPOSITES`），窗口失焦自动清空按键状态。
3. **成比例多通道反馈（Proportional Juice）与自动化自检钩子**：
   - 音频严格延迟至首次交互解锁，使用滤波粉噪/白噪与包络振荡器合成温润音效，拒绝刺耳单频方波。
   - 暴露 `window.__gameSelfTest()` 无头自检契约，自动校验着色器编译链接状态、`gl.getError() === 0`、全体伙伴与生灵坐标有限性（`Number.isFinite`）以及场景门点完整性。

---

## 三、视觉方向与界面动效纪律（`artideck` & `open-design`）

1. **五维视觉方向锚定（Five Direction Lines）**：
   - **Product**：零压力沉浸式像素山谷草甸与木屋同居空间。
   - **Character**：手作像素颗粒感、温润木石触感、安静呼吸感。
   - **World**：风吹三叶草甸、斑岩卵石小径、暖橘壁炉火光与原木榫卯小屋。
   - **Moments**：阵风掠过草海掀起的四阶波浪高光，以及推门进入木屋时壁炉暖火与窗外天色的冷暖对比。
   - **Signature**：草叶沿鹅卵石边缘自然分开并轻掩伙伴鞋尖的逐像素深度融合。
2. **森林暖调色板与反模板化铁律**：
   - 背景底色禁用纯黑 `#000000`，采用深暖墨绿 `#0c110d` 与木屋暗褐底调；单一暖金强调色 `#dfc04d` 仅用于门灯与交互焦点。
   - 严禁廉价蓝紫霓虹发光、严禁外部占位图链接、严禁使用系统 Emoji 充当场景或 UI 图标。
3. **中文排版与物理动效纪律**：
   - 中文文本统一采用 `line-height: 1.5` 与 `letter-spacing: 0`（不套用西文负字距）。
   - 场景进出门帘使用透明度平滑过渡，而伙伴跳跃、落地挤压与树冠风摆全部采用速度/弹簧阻尼物理模型。
