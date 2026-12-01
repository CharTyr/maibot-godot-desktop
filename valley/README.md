# Mai Valley · 原野小筑 (`valley/`)

`valley/` 是 **Mai Valley（原野小筑）v1** 的完整网页运行工程，采用 **WebGL2 GLSL ES 3.00 两通道 HD-2D 后期着色器 + 2D 离屏像素缓冲混合渲染** 架构，融合动森式慢节奏陪伴、星露谷式细腻手感、晴天绘本统一主调色板，以及可切换 **RuleBrain / MaiBot / Hermes Agent** 的岛屿居民世界接口。

- **画面与氛围**：保留繁密动态草海、四阶弹簧风浪、晴日浅湾水波（`tile == 4`）、移轴景深（焦点带 100% 锐利零糊）、暖色泛光、16 盏动态点光源、树冠斑驳光影与前景剪影（支持 `高 / 低 / 关` 三档）。
- **整栋建筑与多房型室内**：主屋 3 级外观与客厅 + **6 种特色居民房型**（木屋、石砌书屋、蘑菇屋、树屋、风车塔、旅行篷车）× **3 套配色方案（18 种外观）** + 4 大岛屿公共地标（岛上小摊、邮筒布告栏、橡木码头与摇曳小船、星盘观星台），每种房型均配有独立切面室内结构（含圆形蘑菇室、两层阁楼树屋与爬梯、窄高风车塔螺旋梯、拱顶串灯篷车）。
- **内容与陪伴循环**：**44 件高密度像素家具**（11 大类，含沙漏/蜡烛钟/番茄钟/星星罐等场景化专注计时物件）+ **12 种墙纸/地板** + **46 件物品**（15 采集物、6 种 4 阶段作物、10 款茶点配方、12 件小礼物、3 件信件/纪念物）；**90% 静谧陪伴模式**、像素纸娃娃捏人与 AI 三姿态实验导入器、本地存档与离线温情补算。
- **灵魂与身体解耦**：支持零配置离线 `RuleBrain`，以及通过标准化世界接口接入 **MaiBot 远端桌宠协议** 或 **Hermes Agent（OpenAI 兼容 API / 本地零依赖 MCP 桥）**。

---

## 目录结构

```text
valley/
├── index.html                                 # 零依赖单文件可运行版（由 tools/bundle_single_html.py 生成）
├── dev.html                                   # 模块化开发入口（配合本地静态服务器加载 src/ ES Modules）
├── src/                                       # 18 个按职责拆分的 ES Module 引擎与玩法模块
│   ├── config.js                              # 全局默认参数 DEFAULTS / CONFIG、128×128 瓦片常量与运行期 state
│   ├── palette.js                             # P1 晴日绘本主调色板（39 组 5 阶色、21 套房屋配色与色彩吸附）
│   ├── audio.js                               # 零依赖程序化 WebAudio 环境声场（风/雨/篝火）与 19 项温馨拟音
│   ├── shaders.js                             # P2 HD-2D 两通道着色器（草海/浅湾水/移轴景深/暖光泛光/16 点光源/彩虹）
│   ├── sprites-trees.js                       # 橡树、苹果树、雪松无损调色板与 Base64 5 字节风摆分段数据
│   ├── sprites-houses.js                      # 13 栋整栋建筑与地标精灵、夜晚窗光遮罩、旋转风车翼与柔边椭圆树影
│   ├── sprites-furniture.js                   # 44 件高密度像素家具（含动态火焰/沙漏/星星罐/游鱼）与 12 套墙地主题
│   ├── sprites-items.js                       # 46 件像素物品图标、6×4 作物生长阶段精灵与 10 款茶点合成配方
│   ├── sprites-characters.js                  # 已吸附主调色板的内置角色（marina/asya/clover/whale）RLE 关节数据
│   ├── character-registry.js                  # 声明式角色注册中心、调色板自动配特效与运行期 PNG 实时解码框架
│   ├── char-customizer.js                     # P7 分层像素纸娃娃捏人工坊 + P8 浏览器端 AI 三姿态提图与部位画笔
│   ├── world-data.js                          # 8 种性格标签、7 类房屋室内外布局与防卡死碰撞、预设居民与岛屿地块
│   ├── indoor-renderer.js                     # 7 类切面室内渲染器（圆室/双层树屋/风车塔/篷车）、实时窗景与命中检测
│   ├── save-system.js                         # 现实时钟与调试快进、localStorage 存档、JSON 导入导出与离线温情补算
│   ├── agent-brain.js                         # WorldInterface、ActionValidator、LineCache、Rule/MaiBot/Hermes 大脑与调度器
│   ├── gameplay.js                            # 专注陪伴、星星罐、自主小摊、装修舒适度、6 块菜园、12+13 社交与日程引擎
│   ├── ui-hud.js                              # 标题页、8 步可跳过引导、90% 静谧角标、居民手账、设置与世界接口调试抽屉
│   └── main.js                                # 混合渲染主循环、户外岛屿与多房型室内切换、交互事件与 MeadowDemo 钩子
├── assets/                                    # 1:1 原始透明 PNG 像素资产（无损归档，可直接用 Aseprite 编辑）
│   ├── palette.png / palette.json             # P1 主调色板色卡图与机器可读色组定义
│   ├── houses/                                # 14 张 1:1 建筑/地标/小船 PNG + 12 张 *_glow.png 夜晚窗光遮罩
│   ├── characters/                            # manifest.json、4 位预设伙伴 1:1 PNG 与 4x 全览图
│   ├── trees/                                 # 橡树 (107×135)、苹果树 (76×88)、雪松 (60×86) 1:1 透明 PNG
│   └── sprites_rle_data.json                  # 角色与树木原始调色板及 RLE 结构化备份
├── tools/                                     # 像素提图、打包、自动化测试与 Hermes MCP 桥接工具链
│   ├── bundle_single_html.py                  # 将 dev.html + 全部 src/*.js 合并打包为零依赖单文件 index.html
│   ├── sync_characters.py                     # 声明式角色增/删/改名与 RLE/全览图/index.html 一键同步编译器
│   ├── extract_chibi_sprite.py                # 角色 1024->48 无损提图（新增 --snap-palette 主调色板吸附）
│   ├── extract_sprite_asset.py                # 建筑/家具/道具通用提图（24/48/96/128、调色板吸附、夜窗发光与分区 RLE）
│   ├── hermes_mcp_bridge.mjs                  # 零依赖本地 WebSocket <-> HTTP/stdio MCP 桥接服务（16 个标准工具）
│   ├── mai-valley-resident/SKILL.md           # 符合 agentskills.io 规范的 Hermes 岛屿居民角色技能说明
│   ├── test_agent_brain.mjs                   # Agent 世界接口、Rule/Hermes/MaiBot 协议与限流回退自动化测试（12 项）
│   └── test_gameplay.mjs                      # 核心玩法全循环、经济、专注、菜园、社交与离线补算测试（10 项）
└── docs/                                      # Mai Valley 研发规范、美术速查与 Agent 接入文档体系
    ├── README.md                              # 文档导览、任务索引与不可破坏的底层铁律
    ├── 01-项目定位与架构演进基线.md           # 项目愿景演进、体验锚点与底层核心痛点复盘
    ├── 02-混合渲染管线与室内外场景架构.md     # WebGL2+2D 混合管线、Screen-Y Alpha 遮挡与场景渲染协议
    ├── 03-角色操控与程序化动作物理系统.md     # 双轨操控、无翻转朝向机、10 关节弹簧动画、防卡死碰撞与音频
    ├── 04-角色生图与无损像素资产管线.md       # 1.5 头身 Q 版规格、三姿态生图 Prompt、声明式注册与热加载
    ├── 05-开源参考规范与GLSL着色器溯源.md     # glsl-studies 渲染算法溯源与 opengame 手感门禁
    ├── 06-主调色板与像素语言速查表.md         # P1 主调色板 39 组色阶、晴日冷暖规则与房屋换色区协议
    └── 07-初版玩法架构与Agent世界接口指南.md  # 玩法循环、多房型切面室内、WorldInterface 与 MaiBot/Hermes 接入指南
```

---

## 快速运行与日常开发工作流

### 1. 直接游玩（零依赖单文件）
用支持 WebGL2 的现代浏览器打开 [index.html](index.html) 即可运行。首次进入将展示草坪标题画面，可选择：
- **新的小岛**：体验 8 步可跳过的初遇引导（捏第一位居民 → 码头提箱登岛 → 接管/放手 → 摆第一把椅子 → 3 分钟专注体验 → 小摊开张 → 第一晚日记）。
- **双人可玩切片（P5.5）** / **满员四姐妹岛**：立即体验多位居民同居、串门互动与多房型小屋。
- **继续陪伴 / 导入存档**：读取 `localStorage` 存档并触发「你不在岛上的时候…」温情离线补算。

支持通过 URL 参数直达指定模式：
`?mode=slice`（双人切片）、`?mode=full`（四姐妹满员岛）、`?mode=new`（新岛）、`?skipTitle=1`（跳过标题画面）、`?char=marina`（指定初始选中居民）。

### 2. 模块化源码开发与验证命令
```bash
# 启动本地开发服务器
python3 -m http.server 8080 --directory valley
# 访问 http://localhost:8080/dev.html?mode=full&skipTitle=1

# 修改 src/ 后重新打包零依赖单文件 index.html
python3 valley/tools/bundle_single_html.py

# 运行零依赖自动化自测套件（Agent 世界接口 12 项 + 核心玩法 10 项 + MCP 桥自检）
node valley/tools/test_agent_brain.mjs
node valley/tools/test_gameplay.mjs
node valley/tools/hermes_mcp_bridge.mjs --self-test
```

### 3. 像素资产提取与调色板吸附工具链
```bash
# 角色 1024x1024 无损提图 + 吸附 P1 主调色板（消除色漂与纯黑）
python3 valley/tools/extract_chibi_sprite.py raw_front.png \
  --out-dir valley/assets/characters --name hero_front --pose stand \
  --snap-palette valley/assets/palette.json

# 建筑 / 家具通用提图（支持 24/48/96/128 网格 + 自动提取夜窗发光遮罩与分区 RLE）
python3 valley/tools/extract_sprite_asset.py raw_house_1024.png \
  --grid 96 --snap-palette valley/assets/palette.json --extract-glow \
  --out-dir valley/assets/houses --name cottage_custom

# 声明式角色增删改名并同步重编
python3 valley/tools/sync_characters.py --add hero --name "Hero" --front f.png --back b.png --sit s.png
```

---

## 核心玩法与交互操控速查

| 交互 / 快捷键 | 功能说明 |
| :--- | :--- |
| `W` `A` `S` `D` / 方向键（接管模式） | 八向平滑移动；按住 `Shift` 疾跑并扬起草叶微粒 |
| 放手陪伴模式 + 右键/中键拖拽或方向键 | 自由平移镜头漫游整座小岛，看女儿们自主生活；点击左上角居民头像平滑回焦 |
| 左键点击草地 / 地板 / 家具 / 座椅 | A* 寻路行走、落座（花园长椅支持双人并排）、拨旺壁炉、煮茶、摇树摘果、打理 6 块小菜园 |
| 点击任意房门 / 向上推门 / 按 `E` | 进入对应主屋或居民专属小屋的切面室内；在树屋点击木梯可上下睡眠阁楼；点击门口 `EXIT` 地垫返回户外 |
| 左上角居民角标 / 点击居民 | 打开**居民手账**：全部 12 项看护者互动、实时对话、背包与 10 款茶点制作、4 级伙伴关系、夜晚日记与照片墙 |
| 右上角 **专注陪伴** 按钮 | 选定 15/25/45 分钟（或 3 分钟体验）与沙漏/蜡烛钟/番茄钟，外围 UI 自动收起进入 90% 静谧陪伴；结束时星星落入 `star_jar`（每日上限 8 颗，提前结束无惩罚） |
| **岛上小摊** / **布置装修** | 星星由居民按性格自主花销，你可贴上「心愿签」建议；支持室内外网格摆放 44 件家具、切换 12 套墙地与升级主屋 |
| **+ 迎接新居民** / 换装按钮 | 打开**像素捏人工坊**（分层纸娃娃实时 60fps 弹簧预览）或切换至**实验性 AI 三姿态浏览器导入器**（带 0–9 关节画笔） |
| `Tab` / `Space` / 滚轮 / `M` | 切换关注居民 / 挥舞微风魔杖 / 切换 `1x–4x` 整数缩放 / 静音环境声与拟音 |

---

## MaiBot 与 Hermes Agent 接入速览

点击右上角 **岛屿设置 → Agent 灵魂配置**，可为每位居民独立选择大脑后端（断网或超时 20 秒自动无缝回退到 `RuleBrain`，绝不卡死）：

1. **`RuleBrain`（默认离线）**：结合 8 种性格权重、记忆回调（提及旧礼物、提议与同行伙伴）与 `LineCache` 缓存台词自主规划日程与写日记。
2. **`MaiBotBrain`（MaiBot 远端桌宠协议）**：填入 WebUI 地址、密码登录并选择 Bot，支持 `valley_ext` 结构化世界通道与 `chat_bridge` 临时桥接双模式（网页版明确拒绝截屏与进程读取，仅传递岛内状态）。
3. **`HermesBrain`（Hermes Agent）**：
   - **OpenAI 兼容 API**：填入 `http://127.0.0.1:8642/v1`、API Key 与 `X-Hermes-Session-Id`（支持多 profile 对应多位居民）。
   - **可选本地 MCP 桥**：运行 `node valley/tools/hermes_mcp_bridge.mjs --port 8765`，在 Hermes `config.yaml` 中挂载 `http://127.0.0.1:8765/mcp` 并加载 `valley/tools/mai-valley-resident/SKILL.md`，让居民自主调用 `look_around`、`get_shop` 与 11 个白名单行动工具。

完整协议字段、事件分级与调试抽屉说明见 [docs/07-初版玩法架构与Agent世界接口指南.md](docs/07-初版玩法架构与Agent世界接口指南.md)。

---

## 运行时 API（`window.MeadowDemo`）与自动化自检

```javascript
MeadowDemo.setLighting(-1);           // -1: 现实时钟, 0: 晴昼, 1: 黄昏, 2: 月夜
MeadowDemo.setRain(0.6);              // 0.0 ~ 1.0 细雨与雨滴涟漪
MeadowDemo.setHd2dQuality('high');    // 'high' | 'low' | 'off' 切换 HD-2D 移轴景深与泛光
MeadowDemo.setPixelScale(2);          // 1 ~ 4 整数像素倍率
MeadowDemo.applyPreset('full');       // 'new' | 'slice' | 'full' 切换岛屿预设
MeadowDemo.selectCharacter('marina'); // 切换主控/关注居民
MeadowDemo.enterSpace('cottage_whale'); // 直接进入主屋或指定居民小屋切面室内
MeadowDemo.exitHouse();               // 返回户外草坪
MeadowDemo.openAtelier();             // 打开像素捏人与 AI 导入工坊

const report = window.__gameSelfTest();
// { ok: true, glError: 0, hd2dReady: true, furnitureCatalogCount: 44, itemCatalogCount: 46, ... }
```

---

## 研发文档导航

完整架构与规范体系请查阅 [docs/README.md](docs/README.md)：

| 文档 | 核心主题 | 适用开发场景 |
| :--- | :--- | :--- |
| [01-项目定位与架构演进基线.md](docs/01-项目定位与架构演进基线.md) | 架构基线、体验锚点与四大底层痛点复盘 | 初次接手项目、评估渲染与物理约束 |
| [02-混合渲染管线与室内外场景架构.md](docs/02-混合渲染管线与室内外场景架构.md) | 三纹理 GPU 协议、Screen-Y Alpha 深度遮挡与场景混合架构 | 扩展地表/天气着色器、维护深度与阴影协议 |
| [03-角色操控与程序化动作物理系统.md](docs/03-角色操控与程序化动作物理系统.md) | 双轨操控、无翻转朝向机、10 关节弹簧、防卡死碰撞与音频 | 调整移动手感、动作物理或程序化拟音 |
| [04-角色生图与无损像素资产管线.md](docs/04-角色生图与无损像素资产管线.md) | 1.5 头身像素规格、三姿态生图 Prompt、声明式注册与热加载 | 制作新角色/NPC、运行无损提图与单文件打包 |
| [05-开源参考规范与GLSL着色器溯源.md](docs/05-开源参考规范与GLSL着色器溯源.md) | `glsl-studies` 算法溯源与 `opengame` 质量门禁 | 维护 HD-2D 着色器、水体与体积光数学安全 |
| [06-主调色板与像素语言速查表.md](docs/06-主调色板与像素语言速查表.md) | P1 主调色板 39 组色阶、晴日冷暖原则、换色区与提图命令 | 绘制或验收任何新建筑、家具、物品与角色素材 |
| [07-初版玩法架构与Agent世界接口指南.md](docs/07-初版玩法架构与Agent世界接口指南.md) | 玩法闭环、7 类切面室内、WorldInterface 与 MaiBot/Hermes 接入 | 开发新玩法、扩展家具交互、调试或接入外部 Agent |
