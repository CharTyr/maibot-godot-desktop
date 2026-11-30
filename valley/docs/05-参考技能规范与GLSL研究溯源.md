# 05 · 参考技能规范与 GLSL 着色器研究溯源

在构建 **原野小筑** 的操控手感、视觉色调、研发期调参实验台以及底层程序化着色器的过程中，我们系统参考并落地了 **3 项开发与设计技能（`open-game`、`artideck`、`open-design`）** 与 **1 个开源着色器算法研究库（[gokayfem/glsl-studies](https://github.com/gokayfem/glsl-studies)）**。下文逐一列出各参考源的具体规范内容及其在工程代码中的落点。

---

## 一、`open-game`：Web 游戏 3C 操控、程序化手感与自检架构

### 参考的核心规范内容
1. **锁定 `realtime-2d` 3C 操控剖面与 `CONFIG` 驱动架构**：
   - 所有移动速度、像素倍率、风力周期、环境混音比等可调常量统一收敛在顶层 `CONFIG` 对象中，严禁在业务函数内散落魔法数字。
   - 物理步进必须对帧间隔做上限钳制（`dt = Math.min(0.05, rawDt)`），杜绝切后台或高刷屏导致的穿墙隧穿与物理发散。
2. **宽容碰撞体（Forgiving Hurtbox / Collider）与输入卫生**：
   - 角色物理碰撞圆半径（`6.8px`，座椅处收敛为 `5.0px`）显著小于视觉立绘尺寸（`34×46px`），保证树冠背后可自由穿行、擦过桌椅边缘不卡顿。
   - 按下方向键时立即清除反向键（`OPPOSITES`），窗口 `blur` 与 `visibilitychange` 自动清空按键集合，同时保留 `Shift` 冲刺修饰键。
3. **成比例多通道游戏反馈（Proportional Juice）与纯代码 WebAudio 声学合成**：
   - 严禁在首次用户点击/按键前强行启动音频上下文；必须在首次交互事件内执行 `AudioSys.unlock()` 唤醒 `AudioContext`。
   - 拒绝刺耳的单频方波蜂鸣声，使用粉红噪声/白噪声缓冲配合双二阶滤波器（`BiquadFilter` 带通/高低通）合成微风、细雨与篝火底噪，叠加指数包络三角波/正弦波合成草地与石板差异化脚步声、木门插销声与风杖挥舞声。
4. **自检契约钩子（`window.__gameSelfTest`）**：
   - 暴露自动化无头测试接口，实时校验 WebGL2 着色器链接状态、`gl.getError() === 0`、全体角色与生灵坐标有限性（`Number.isFinite`）以及场景门点完整性。

---

## 二、`artideck`：五维视觉方向推导与实时参数实验台工作流

### 参考的核心规范内容
1. **动笔前先锁定五条产品视觉方向线（Five Direction Lines）**：
   - **Product（核心场景）**：零压力沉浸式像素草坪与木屋漫步空间。
   - **Character（气质属性）**：手作像素感、温润木石触感、安静呼吸感。
   - **World（物理隐喻与材质）**：风吹三叶草甸、斑岩卵石小径、暖橘壁炉火光与原木榫卯小屋。
   - **Moments（视觉焦点）**：阵风掠过草海掀起的四阶波浪高光，以及推门进入木屋时壁炉与窗外天色的冷暖对比。
   - **Signature（标志性细节）**：草叶沿鹅卵石边缘自然分开并轻掩角色鞋尖的逐像素深度融合。
2. **森林暖调中性色阶与 4px 间距体系**：
   - 背景底色不采用死黑 `#000000`，而采用融入森林夜色的深暖墨绿 `#0c110d` 与木屋暗褐底调；单一暖金强调色 `#dfc04d` 仅用于门灯与交互反馈焦点。
3. **Tweaks Bench（实时参数调优台）研发范式**：
   - 在研发调优阶段，通过实时滑块对 `grassDensity = 0.72`、`flowerDensity = 0.56`、`windStrength = 0.62`、`cloudShadow = 0.42` 与三路环境音混音比进行可视化标定；待最佳视觉与听觉平衡点锁定后，将最优参数固化进 `src/config.js` 的 `DEFAULTS`，并剥离调试面板交付纯净画面。

---

## 三、`open-design`：反模板化审美、中文排版覆盖与动效纪律

### 参考的核心规范内容
1. **反 AI 模板化铁律（Anti-AI-Slop Rules）**：
   - 严禁默认蓝紫渐变色与廉价霓虹发光阴影；严禁使用外部随机占位图链接；严禁在界面或场景中使用系统 Emoji 充当图标，所有视觉元素均由手写像素矩阵与着色器真实生成。
2. **中文字体排版覆盖规则（CJK Typography Overrides）**：
   - 中文文本统一采用 `line-height: 1.5` 与 `letter-spacing: 0`（严禁将西文标题的负字距套用在中文上导致字形挤压粘连）。
3. **空间物理弹簧与无障碍动效纪律（Animation Discipline）**：
   - 区分属性过渡与空间物理运动：场景进出门帘采用平滑透明度插值，而角色跳跃、落地挤压与树冠摇晃全部采用物理速度/弹簧阻尼模型，并保留 `@media (prefers-reduced-motion: reduce)` 兼容规则。

---

## 四、外部着色器算法溯源：[gokayfem/glsl-studies](https://github.com/gokayfem/glsl-studies)

`src/shaders.js` 中的户外程序化材质与物理风场改编自开源 GLSL 着色器研究项目 **[gokayfem/glsl-studies](https://github.com/gokayfem/glsl-studies)**（MIT License），具体集成了其中 5 个核心子模块：

| 参考源模块路径 | 核心数学模型 | 在本项目 `src/shaders.js` 中的落地函数与效果 |
| :--- | :--- | :--- |
| `common/wind.glsl` | 四阶阻尼受迫谐振子傅里叶级数合成阵风弯曲曲线，配合 `windTrait` 整数哈希为每簇草注入微相位滞后与高频叶尖颤动 | `windSpringHarmonic()`、`windResponse()`、`sampleMeadowWind()`：草海呈现真实麦浪般的传播波前与阵风回弹，而非机械同步摇摆 |
| `construction/lib/14_cobblestones.glsl` | 错缝行网格 + 圆角矩形有向距离场（SDF）刻画灰泥石缝 + 凸冠受光面与雨天水膜反射 | `shadeCobblestone()`：铺设暖褐与青灰交错的斑岩鹅卵石小径，下雨时凸起石面浮现湿润冷调高光 |
| `construction/lib/04_tongue_and_groove_boards.glsl` | 交错企口木板接缝 + 各向异性噪声模拟早材/晚材木纹纤维 + 顶部倒角高光与暗色铁钉眼 | `shadeWoodPlank()`：花园茶座脚下温润细腻的户外橡木栈道甲板 |
| `liquids/lib/14_rain_rings_on_a_pond.glsl` | `3×3` 邻域随机时间戳事件核 + 指数衰减扩散圆环波包 $\exp(-|r - vt| \cdot 22)(1 - t)$ | `sampleRainRipples()`：调高 `rainMix` 时，石板与草地上随机绽开一圈圈真实的雨滴涟漪 |
| `volumes/lib/17_embedded_lantern.glsl` | 柔和有理分式平方反比距离衰减场 + 双频正弦火光呼吸闪烁，在夜间局部抵消月夜冷蓝压暗 | `rebuildHomesteadTexture()` + 片元着色器第 7 阶段暖光叠加：篝火、街灯与木屋窗光在夜晚撑开温暖明亮的橙金安全圈 |
