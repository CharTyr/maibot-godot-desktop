# Mai Valley · 起步 Demo (`valley/`)

`valley/` 是 **Mai Valley** 项目的纯净起步工程底座，采用 **WebGL2 GLSL ES 3.00 全屏程序化着色器 + 2D 离屏像素缓冲混合渲染** 架构。

本工程源自前期「原野小筑」原型底座，已完成实验性 UI 控件（顶部资源栏、番茄钟、建造工具栏与调参面板）剥离，保持 **100% 纯净视口**，完整沉淀了风吹草海、模数化 3D 房块建筑、切面木屋室内、双 1.5 头身 Q 版伙伴同居 AI、10 关节弹簧动作、2.5D 防卡死座椅碰撞、程序化 WebAudio 环境声场以及无损像素资产工具链，可直接作为 Mai Valley 后续玩法、AI 伴侣生活生态与客户端集成的起点。

---

## 目录结构

```text
valley/
├── index.html                                 # 零依赖单文件可运行版（由 tools/bundle_single_html.py 生成）
├── dev.html                                   # 模块化开发入口（配合本地静态服务器加载 src/ ES Modules）
├── src/                                       # 按职责拆分的 ES Module 引擎源码
│   ├── config.js                              # 全局默认参数 DEFAULTS / CONFIG、128×128 瓦片与房块常量、运行期 state
│   ├── audio.js                               # WebAudio 粉噪/白噪环境声场（风/雨/篝火）与脚步/木门/挥舞拟音合成
│   ├── shaders.js                             # WebGL2 GLSL ES 3.00 全屏三角形与程序化草海/石板/木板/雨涟漪/暖光着色器
│   ├── sprites-trees.js                       # 橡树、苹果树、雪松无损调色板与 Base64 5 字节风摆分段数据
│   ├── sprites-characters.js                  # 由 sync_characters.py 从 manifest.json 自动编译生成的纯数据模块
│   ├── character-registry.js                  # 声明式角色注册中心、调色板自动配特效与运行期 PNG 实时解码框架
│   └── main.js                                # 混合渲染管线、3D 房块与室内外切换、2.5D A* 寻路、同居 AI 与自检钩子
├── assets/                                    # 1:1 原始透明 PNG 像素资产（可直接导入 Aseprite 编辑）
│   ├── characters/
│   │   ├── manifest.json                      # 角色唯一事实源清单（ID/名称/初始站位/动画相位/VFX/PNG 映射）
│   │   └── *.png                              # 伙伴正/背/坐/闭眼 1:1 透明 PNG 与 4x 全览图
│   ├── trees/                                 # 橡树 (107×135)、苹果树 (76×88)、雪松 (60×86) 1:1 透明 PNG
│   └── sprites_rle_data.json                  # 全部角色与树木原始调色板及 RLE 结构化 JSON
├── tools/                                     # 自动化像素资产注册、无损提取与单文件打包工具链
│   ├── sync_characters.py                     # 声明式角色增/删/改名与 RLE/全览图/index.html 一键同步编译器
│   ├── extract_chibi_sprite.py                # 1024×1024 生图 -> 网格中值采样 + 外围保白抠底 + 10 关节切分 + 眨眼合成
│   └── bundle_single_html.py                  # 将 dev.html + src/*.js 一键合并生成零依赖单文件 index.html
└── docs/                                      # Mai Valley 起步 Demo 研发规范与架构文档体系
    ├── README.md                              # 研发文档导览、按场景阅读路径与底层铁律速查
    ├── 01-项目定位与架构演进基线.md           # Mai Valley 起步定位、三大体验锚点与四大核心痛点攻克复盘
    ├── 02-混合渲染管线与室内外场景架构.md     # WebGL2+2D 混合管线、Alpha 深度遮挡、3D 房块堆叠与切面木屋室内
    ├── 03-角色操控与程序化动作物理系统.md     # 双轨操控、无翻转朝向机、10 关节弹簧动画、防卡死碰撞与程序化音频
    ├── 04-角色生图与无损像素资产管线.md       # 1.5 头身 Q 版规格、三姿态生图 Prompt、声明式注册与热加载框架
    └── 05-开源参考规范与GLSL着色器溯源.md     # gokayfem/glsl-studies 核心溯源与后续扩展清单、opengame 手感门禁
```

---

## 快速运行与日常开发工作流

### 1. 直接预览（零环境依赖）
用支持 WebGL2 的现代浏览器（Chrome / Edge / Safari / Firefox）直接打开 [index.html](index.html) 即可全屏运行（支持 `?char=<id>` 参数指定初始主控伙伴）。

### 2. 模块化源码开发（推荐二次开发使用）
在仓库根目录或 `valley/` 目录启动静态文件服务器并访问 `dev.html`，直接编辑 `src/` 下的独立 ES Module：

```bash
python3 -m http.server 8080 --directory valley
# 浏览器打开 http://localhost:8080/dev.html?char=marina
```

### 3. 声明式管理角色与一键重编（零硬编码）
所有内置角色定义在 [assets/characters/manifest.json](assets/characters/manifest.json) 中，使用 [tools/sync_characters.py](tools/sync_characters.py) 即可一键增删改名并同步重编单文件 `index.html`（详见 [04-角色生图与无损像素资产管线.md](docs/04-角色生图与无损像素资产管线.md)）：

```bash
# 从 3 张 1024×1024 生图新增角色（自动抠底 + 合成眨眼 + 提炼调色板特效 + 更新 manifest + 打包 index.html）
python3 valley/tools/sync_characters.py --add hero --name "Hero" --front f.png --back b.png --sit s.png

# 一键重命名角色 ID 或显示名称
python3 valley/tools/sync_characters.py --rename hero --to-id momo --name "桃桃"

# 编辑 manifest.json 或 1:1 PNG 后一键同步编译（或单独执行 bundle_single_html.py）
python3 valley/tools/sync_characters.py
```

---

## 内置基础交互与操控速查

| 操作方式 | 对应底层行为 |
| :--- | :--- |
| `W` `A` `S` `D` / 方向键 | 八向平滑移动（带对向键即时抵消与星露谷式家具转角顺滑辅助） |
| 按住 `Shift` + 移动 | 疾跑加速（`82 -> 132 px/s`）并扬起草叶微粒 |
| 鼠标左键点击草地 / 地板 | 自动 A* + 视线拉直寻路行走（跨房屋、篝火、茶桌与椅背均可平滑绕行） |
| 左键点击 1F 房门 / 向上推门 / 按 `E` | 触发木门插销音效与黑场过渡，进入或离开木屋切面室内场景 |
| 左键点击花园长椅 / 篝火坐凳 / 室内扶手椅 | 自动绕过靠背乖巧落座（花园长椅支持双人并排同坐）；再次点击所坐原椅或按 `WASD` 向前轻跳下椅 |
| 按 `Tab` 键 | 在 `manifest.json` 已注册及运行期动态加载的所有伙伴之间轮换主控权，其余伙伴自动运行同居生活 AI |
| `Space` / `F` / `J` / 鼠标右键 | 跃起挥舞像素魔杖，向周围草海注入环形风压波纹并惊起蝴蝶与落叶 |
| 左键点击树冠 / 室内壁炉 / 铜茶壶 / 伙伴 | 摇落树叶、拨旺/压灭壁炉柴火、煮沸花茶蒸汽、触发伙伴开心轻跳与专属气泡 |
| 鼠标滚轮上下滚动 | 在 `1x`、`2x`、`3x`、`4x` 严格整数像素颗粒倍率之间无损切换 |
| 按 `M` 键 | 开启或静音程序化 WebAudio 环境声与动作拟音 |

---

## 运行时调试、角色热加载与自动化自检接口

### 1. 控制台与宿主 API（`window.MeadowDemo`）
在浏览器控制台或 WebView 宿主中可直接调用 `window.MeadowDemo` 控制环境、寻路与动态角色生命周期：

```javascript
MeadowDemo.setLighting(-1); // -1: 跟随本地时钟实时昼夜, 0: 晴昼, 1: 斜阳金辉, 2: 月夜萤火
MeadowDemo.setRain(0.65);   // 0.0 ~ 1.0：开启细雨滤波白噪、湿润石板反光与池塘式雨滴扩散涟漪
MeadowDemo.setPixelScale(3);// 1 ~ 4：切换整数逻辑像素缩放倍率
MeadowDemo.selectCharacter('asya'); // 按角色 ID 或索引直接切换主控伙伴
MeadowDemo.updateCharacter('marina', { name: '玛丽娜' }); // 运行期实时更新角色名称/配色并触发 UI 同步
await MeadowDemo.registerCharacterFromUrls({ id: 'guest', name: '新访客', urls: { front: '...' } }, { select: true });
MeadowDemo.enterHouse();
MeadowDemo.exitHouse();
```

### 2. 无头自动化自检契约（`window.__gameSelfTest`）
供 Playwright / WebView 宿主在自动化测试中校验着色器链接状态、`gl.getError() === 0`、角色与生灵坐标有限性及场景元数据：

```javascript
const report = window.__gameSelfTest();
// { ok: true, glError: 0, lowRes: [...], structures: 9, blockCols: 13, sceneMode: 'outdoor', doorsCount: 2, critterCount: 6, ... }
```

---

## 研发文档导航

完整的架构设计、美术规范与算法溯源请查阅 [docs/README.md](docs/README.md)：

| 文档 | 核心主题 | 适用开发场景 |
| :--- | :--- | :--- |
| [01-项目定位与架构演进基线.md](docs/01-项目定位与架构演进基线.md) | 起步 Demo 边界、体验锚点、四大图形与物理痛点复盘 | 初次接手 Mai Valley、评估新功能与底层架构耦合关系 |
| [02-混合渲染管线与室内外场景架构.md](docs/02-混合渲染管线与室内外场景架构.md) | 三纹理 GPU 协议、Screen-Y Alpha 遮挡、3D 房块与木屋室内 | 新增地表/天气着色器、扩建建筑房块类型、扩展室内房间 |
| [03-角色操控与程序化动作物理系统.md](docs/03-角色操控与程序化动作物理系统.md) | 3C 输入卫生、无翻转朝向机、10 关节弹簧、防卡死碰撞与拟音 | 扩展伙伴动作/同居 AI 行为、接入 MaiBot 状态驱动、摆放新家具 |
| [04-角色生图与无损像素资产管线.md](docs/04-角色生图与无损像素资产管线.md) | 1.5 头身像素规格、三姿态生图 Prompt、无损提图与打包脚本 | 制作新角色/NPC、调整像素树木风摆、导出单文件构建 |
| [05-开源参考规范与GLSL着色器溯源.md](docs/05-开源参考规范与GLSL着色器溯源.md) | `glsl-studies` 算法溯源与扩展选型、`opengame` 操控与质检规范 | 移植溪流/四季/体积光着色器、执行静态与无头质量门禁 |
