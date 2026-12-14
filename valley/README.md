# Mai Valley v3 (`r32.0-p2`)

**Mai Valley v3** 是基于 **Godot 4.7.2 (Forward+)** 构建的 3D 完美像素生活沙盒、SUMMERHOUSE 模块化建造工作台与 **MaiBot ACP Agent** 协同世界引擎。项目将三维实时光影、物理碰撞、多层寻路、动态气候生态与严格的二维整数像素栅格（`1.0m = 16.0px`）结合，使官方居民、玩家自定义角色（OC）与外部 AI Agent 共享同一套确定性物理与交互世界。

## 核心技术规格

| 维度 | 当前基线 (`r32.0-p2`) |
| --- | --- |
| **引擎与渲染器** | Godot `4.7.2` · **Forward+**（Windows/Linux 走 Vulkan，macOS 走 Metal；启用法线/粗糙度缓冲驱动 `1px` 后处理墨线与三维景深晨雾） |
| **完美像素栅格** | 世界比例 `1.0m = 16.0px`；离屏 `SubViewport` `442×278`（有效画布 `440×276`，原生正交高度 `17.375m`）精确 **`3×` 整数放大**至默认窗口 `1320×828` |
| **色彩与轮廓契约** | `39×5` 阶梯色板 + `#422A2D` `1px` 自适应暖墨描边 + Reinhard 柔肩夜光；全局严守 **`pure_black_px == 0`**（无 `#000000` 死黑像素） |
| **角色与步态系统** | 单轨 `mai_valley_character_v2` 注册表；官方 4 居民配备 **6 向左右非对称 `46px` 立绘**（正面、背面、坐姿、`90°` 纯正侧、`45°` 3/4 微侧及眨眼帧）；支持 Tier 0/1/2 自定义 OC 与串门内嵌沙箱；位移驱动零滑步、窄桥礼让错身、停步全身转向对谈（不做眼球视线跟随） |
| **建造与室内外系统** | 11 张内置场景；动森式 `45°` 八向摆放、多层台面级联吸附（`surface_binding`）、参数化多翼楼宇与外梯、室内无上限 `R8` 榫卯拼花地板分区、5 段墙面混刷、16 窗全向采光与 `2×2` Bayer 镂空透视、64 步 Undo/Redo |
| **外部 Agent 协议** | 本地 TCP NDJSON **JSON-RPC 2.0**（默认端口 `19770`），共 **64 项 RPC 方法** + 实时事件流 + 零依赖 Python SDK（`tools/mai_valley_acp_sdk.py`） |

## 快速启动

需要 **Godot 4.7.2**（标准版即可，本工程不含 C#）。以下命令均在 `valley/` 目录下执行；macOS 上 `godot` 不在 `PATH` 时，可先设置别名：

```bash
alias godot=/Applications/Godot.app/Contents/MacOS/Godot
```

```bash
# 1. 首次克隆、切换分支或拉取更新后，先导入资源（生成 godot/.godot/ 缓存）
godot --headless --audio-driver Dummy --path godot --import

# 2. 以 Forward+ 启动主程序（新世界进入 07 号瀑布山谷，1320×828 精确 3× 像素窗口）
#    启动后 ACP 守护进程监听 127.0.0.1:19770
godot --path godot --rendering-method forward_plus

# 3. 用零依赖 SDK 对正在运行的主程序做一次 rpc.ping（另开终端）
python3 tools/mai_valley_acp_sdk.py

# 4. ACP 端到端演示（自行拉起一个独立 Godot 实例，端口 19783，无需先启动主程序）
python3 tools/agent_r21_autonomy_multizone_demo.py
```

> [!IMPORTANT]
> 主场景通过 `uid://maivalleyv3main` 引用，依赖 `godot/.godot/uid_cache.bin`。**跳过第 1 步直接启动**时，Godot 会弹出 `Main scene's path could not be resolved from UID` 模态框并停在启动画面，补跑一次 `--import` 即可。

## 从建筑进入室内

10 栋建筑共有 31 个独立空间。每次只显示当前房间。把鼠标移到门洞或楼梯上可以预览目的地，点击即可进入。房间内的家具、地板、灯光和联动分别保存。

- 按 `3` 到村庄主屋，从左门进画室，后门进音乐室，右门进茶书房。画室的右门、音乐室前方的门垫和茶书房的左门都能回到主厅。
- 按 `5` 到小镇，进入面包店。点击木楼梯上二楼，从起居室左门进卧室，右门进梳洗间。点下行楼梯回到店里，再点一楼门垫出门。
- 按 `9` 到薰衣草甜品店，或按 `0` 到市集的海港商会，也能上下楼。工作台的「房间」菜单按建筑列出可直接前往的空间。

旧世界的共享陈设按保存时的出口归给对应建筑，其余房间首次进入时生成。溪流和瀑布音量降低了 8 dB。室内关闭室外风声、植物风摆和漂浮光点，雨天能听到雨落屋顶的声音。

## 房间装修与窗帘

在室内按 `Tab` 打开工作台，再按 `Y` 进入「整屋装修」。墙纸底色、花纹、护墙板、木线与踢脚线、地板配色和铺法可以分别调整。「换一套」按种子生成搭配，选「跟随主题」还原单项，点「恢复主题」还原整屋。原有局部分区保留，想给厨房单独铺砖可以切到「局部地板」。按 `Ctrl+Z` 撤销，`Ctrl+Y` 重做。

收起工作台，点击带窗帘的窗户即可拉上，再点一次拉开。每扇窗的采光会跟着变化。装修和窗帘开合随房间存档。

## 世界存档

正常启动会读取 `user://worlds/default/`。第一次进入瀑布山谷，之后从上一次保存的房间继续。打开工作台点击「存」或按 `Ctrl+S` 保存整个本地世界。正常关闭游戏窗口时也会保存，写入失败可返回游戏重试。工作台的撤销和重做历史只保留到本次运行结束。

- 换房会记住家具、灯光开关、联动、居民位置和手持物。退出时保存当前太阳时刻。临时天气、行走中的路线和对话气泡不会在读档后继续播放。
- 内置场景是起始模板。串门时，访客房间不写入本地世界。要保留访客房间的布置，可以导出明信片及场景文件。
- 使用 `godot --path godot -- --world-slot=demo` 单独开一个存档。名称使用英文字母、数字和下划线，首字符不能是数字，最长 64 个字符。同一存档请只开一个实例。
- 预览或临时演示用 `godot --path godot -- --volatile-world`。无头运行默认使用内存，显式提供 `--world-slot=名称` 可启用持久化。

11 张示例地图保留各自预设的出场居民。经门移动的居民开始按实际所在地跟踪，离开后不会在旧房间重复出现。地图快捷键和 `scene.switch` 用于直接查看房间，居民走门时会检查门锁。

## 常用快捷键速查

| 分类 | 按键 | 功能说明 |
| --- | --- | --- |
| **场景切换** | `1` – `9`, `0`, `F1` | 依次切换 `01` 至 `10` 号内置场景（`0` 对应 `10` 创作市集，`F1` 对应 `11` 沙城战术图；默认启动为 `7` 瀑布山谷） |
| **镜头控制** | `W A S D` / 方向键 | 平移相机观察焦点（按物理像素步进量化亚像素偏移，保持 `3×3` 整数像素块） |
| **镜头微转** | 点按 `Q` / `E` 左转 / 右转 | 室外每次 5°，室内每次 4°，左右各三档，松手保持。按 `Home` 或切换场景回正。`,` / `.` 大步转向，鼠标右键拖拽临时转向 |
| **昼夜与天气** | `T` / `F2` / `F3` | `T` 切换晴昼/晚霞/星夜预设；`F2` / `F3`（或 `Shift+T`）按 `0.75h` 微调太阳时刻 |
| **气候与生态** | `U` / `Shift+U` / `F6` / `F7` / `M` | `U` 手动切换天气；`Shift+U` 开关自动气候演进；`F6` 预览阵雨起落；`F7` 环境音静音；`M` 切换户外季节地貌 |
| **居民互动** | 鼠标左键点击居民 / `H` | 触发居民就近寻座落座或起身；`P` 开关像素化管线对比；`R` 回放场景搭建动画 |
| **建造工作台** | `Tab` / `Esc` / 顶栏「退出」 | `Tab` 在任意子模式下都可一键开关工作台；`Esc` 逐级退回并关闭工作台；也可点顶栏右侧「退出」按钮 |
| **工作台操作** | `Space` / `Y` / `\` / `~` | `Space` 抓手模式；`Y` 户外岛建地形铲 / 室内整屋装修、分区混刷与开窗；`\` 切换遮挡 X-Ray 透视；`~` 开关交互拓扑连线 |
| **编辑与历史** | `Q` / `E` / `R` / `F` / `X` / `Ctrl+Z` / `Ctrl+Y` / `Ctrl+S` | `Q`/`E` 降低或升高家具，每次 0.125 米；`R` / 滚轮旋转落地与台面家具（支持 `45°` 八向）；**「墙挂窗饰」独立分区（窗户、壁灯、挂画、搁架、阳台等）仅可贴墙并自动贴合墙面朝向，无需手动旋转**；`F` 水平镜像；`X`/`Delete` 删除；`Ctrl+Z`/`Ctrl+Y` 64 步撤销重做；`Ctrl+S` 保存 |

## 仓库目录结构

```text
valley/
├── README.md                          # 项目总入口说明
├── docs/                              # 结构化工程与创作文档库
│   ├── 01-Architecture-and-Pixel-Pipeline.md
│   ├── 02-Character-Spec-and-Motion.md
│   ├── 03-Workbench-UGC-and-Scenes.md
│   ├── 04-ACP-Agent-RPC-Reference.md
│   ├── 05-Testing-and-Release-Guide.md
│   ├── 06-Changelog-and-Milestones.md
│   └── history/                       # r13–r32 各阶段原始专项记录归档
├── godot/                             # Godot 4.7.2 主工程目录 (project.godot)
│   ├── assets/                        # 39×5 调色板、官方四角色 46px 贴图、12px 点阵字库、GLB 资产与环境音
│   ├── scenes/                        # 主场景入口 (main.tscn)
│   ├── scenes_data/                   # 11 张纯数据驱动内置场景 JSON (01..11)
│   ├── scripts/                       # 核心运行时与工作台 GDScript 模块
│   ├── shaders/                       # 15 个空间、地表、水体、立绘竖直深度与后期像素着色器
│   └── tools/                         # 引擎内自动化回归测试与实机录制脚本
├── tools/                             # 离线资产构建管线、零依赖 Python ACP SDK 与 TCP E2E 测试套件
├── assets_raw/                        # 原始色板与资产配方定义
└── blender/                           # Blender 模块化低多边形资产生成脚本
```

## 文档导航

1. **[01 · 引擎架构与 3D 完美像素渲染管线](docs/01-Architecture-and-Pixel-Pipeline.md)**：离屏 `442×278 -> 1320×828` `3×` 整数像素链路、顶点级子视口像素吸附、后仰立绘竖直三维深度重建、`1px` 墨线/晨雾/湿地涟漪/踏草回弹与百倍性能架构。
2. **[02 · 角色视觉规范、六向步态与自定义 OC 接入手册](docs/02-Character-Spec-and-Motion.md)**：`mai_valley_character_v2` 单轨架构、官方四角色 `90°` 正侧 + `45°` 3/4 微侧非对称规范、10 项像素校验门禁、Tier 0/1/2 角色包制作指南、串门沙箱代理与步态/让路/对谈状态机。
3. **[03 · SUMMERHOUSE 建造工作台、声明式 UGC 蓝图与 11 大场景手册](docs/03-Workbench-UGC-and-Scenes.md)**：11 张内置场景索引、八向摆放与多层台面级联绑定、参数化建筑与外梯、室内无上限地板分区与 16 窗采光、声明式 UGC 蓝图 v2。
4. **[04 · MaiBot ACP Agent 接入与 64 项 JSON-RPC 2.0 协议手册](docs/04-ACP-Agent-RPC-Reference.md)**：TCP NDJSON 通信协议、自主微生活无感让权机制、实时事件订阅与全部 64 项 RPC 方法分类速查。
5. **[05 · 自动化验收体系、回归测试矩阵与发布规范](docs/05-Testing-and-Release-Guide.md)**：无头逻辑测试、Forward+ 像素级渲染回归、TCP E2E 联调套件与纯净源码归档标准。
6. **[06 · 版本演进里程碑与历史记录索引](docs/06-Changelog-and-Milestones.md)**：从 `r4–r13` 地基至 `r32.0-p2` 的关键架构演进脉络及 `docs/history/` 索引。

## 核心回归一键自检

```bash
godot --headless --audio-driver Dummy --path godot -s tools/character_validator.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/home_bundle_v2_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase2_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase1_check.gd
godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/r31_2_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r31_environment_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/bubble_probe.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/occlusion_check.gd
python3 tools/verify_r32_phase1_suite.py
```
