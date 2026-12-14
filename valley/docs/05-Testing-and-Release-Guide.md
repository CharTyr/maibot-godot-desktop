# 05 · 自动化验收体系、回归测试矩阵与发布规范

**Mai Valley v3 (`r32.0-p2`)** 采用「无头逻辑确定性测试 + Vulkan Forward+ 像素级实机渲染审计 + 外部独立进程 TCP JSON-RPC 2.0 端到端联调」三层自动化质量门禁。任何修改角色、着色器、寻路或工作台逻辑的提交均应通过对应回归脚本。

## 1. 环境准备与运行约定

- **Godot 版本**：Godot `4.7.2`（无音频服务器或 CI 容器内建议统一附加 `--audio-driver Dummy`）。
- **固定模拟步长**：涉及寻路、礼让、湿润度演进或帧间图像差分的测试，必须附加 `--fixed-fps 30`（或 `30 / 60 / 120` 多帧率循环），防止软件光栅化（如 `llvmpipe`）帧耗时波动带动云影漂移造成误报。
- **Forward+ 图形测试**：验证描边（`outline_post.gdshader`）、遮挡点阵（`resident_occlusion.gdshader`）、气泡排版、踏草拨开、晨雾与 `pure_black_px == 0` 的脚本须启用 `--rendering-method forward_plus`（无显示器 Linux 环境配合 `xvfb-run -a`）。

### 世界存档与交互回归

在 `valley/` 下运行。存储测试使用独立目录，会话测试使用内存，跨进程测试复制工程并创建临时用户目录。

```bash
godot --headless --audio-driver Dummy --path godot --import
godot --headless --audio-driver Dummy --path godot -s tools/world_store_check.gd
godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/world_session_check.gd
godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/world_rules_check.gd
python3 tools/verify_world_session.py
python3 tools/verify_sdk_contract.py
```

跨进程测试在已收到成功回执后终止游戏，重新启动并用相同编号重试。验收时核对家具终态、联动与结算事件次数、跨门居民所在地、上次存档时间、备份恢复、未来版本写保护及源场景文件内容。SDK 契约测试同时检查发出的参数和真实引擎的返回结果。角色包测试 `verify_r32_phase1_suite.py` 还需要 Pillow，可运行 `uv run --no-project --with pillow python tools/verify_r32_phase1_suite.py`。

## 2. 引擎内 GDScript 专项测试矩阵（`godot/tools/`）

### 2.1 角色规范、步态、让路与交互套件

| 脚本路径 | 渲染模式 | 覆盖范围与通过判据 |
| --- | --- | --- |
| `tools/character_validator.gd` | `--headless` | CLI 扫描全部内置与本地自定义角色包，校验 `46px` 身高、底行接地、`pure_black_px == 0`、眨眼剪影零漂移与 12 相位步态接地（`failures=0`） |
| `tools/r32_phase2_check.gd` | `forward_plus` | 验收官方四角色新增 32 张双档非对称侧向贴图（`90° side*` + `45° diag*`）、`45°/90°` 步态切向、同排/错位寒暄全身转向、`1320×828` `3×` 整数输出与零纯黑（`52/52 PASS`） |
| `tools/r32_phase1_check.gd` | `--headless` & `forward_plus` | 验收单轨 `ValleyCharacterRegistry`、10 项异常贴图拦截、Tier 0/1/2 注册与 `replace_char_id` 原位替换、目录沙箱、串门内嵌 OC 与旅人斗篷代理（`53/53 PASS`） |
| `tools/r31_2_check.gd` | `--headless` (`30/60/120` FPS) | 验收迎面、南北、斜向交叉、同向跟随、绕开静止/落座居民、等候双脚落地、超时 `resident_blocked`、跨层不误让及窄木桥错身（`55/55 PASS`） |
| `tools/r31_1_check.gd` | `--headless` (`30/60/120` FPS) | 验收多航点寻路、座位预留锁、移动或删除目标椅即时失效与边界恢复（`39/39 PASS`） |
| `tools/stride_check.gd` | `--headless` | 验收四角色多方向 12 相位步态完整性、多帧率一致性、零滚转与脚底零垂直漂移（`259/259 PASS`） |
| `tools/idle_check.gd` | `--headless` | 模拟每个站姿/坐姿 360 帧待机眨眼，断言立绘与手持雨伞 `Transform3D` 零漂移（`8/8 PASS`） |
| `tools/umbrella_check.gd` | `--headless` | 验收四角色独立色带 `3.4m` 宽雨伞网格、左右换手镜像复位、伞杆在发后/伞盖在景前深度关系及场景 `08` 夏雨自动撑收伞（`174/174 PASS`） |
| `tools/seat_check.gd` | `--headless` | 验收多座软垫长椅旋转/镜像/平移/伸缩、占用保护拒绝缩窄、撤销重做与 JSON 往返一致性（`12/12 PASS`） |

### 2.2 像素管线、光影、环境生态与工作台套件

| 脚本路径 | 渲染模式 | 覆盖范围与通过判据 |
| --- | --- | --- |
| `tools/bubble_probe.gd` | `forward_plus` | 在双人、四人、微转镜头、屏幕边缘与超长文本五种极端场景下校验 `12px` 像素气泡整数格点对齐、零重叠与零越界（`failures 0`） |
| `tools/occlusion_check.gd` | `forward_plus` | 对比屋顶、市集摊棚、建筑背后与开阔草地的遮挡剪影响应（`roof/stall/building >= 50`，`clear == 0`，竖直深度下矮栏杆零黄斑） |
| `tools/outline_check.gd` | `forward_plus` | 对比开关 `outline_post.gdshader` 前后多场景 `#422A2D` `1px` 轮廓线有效着墨像素（`failures 0`） |
| `tools/render_stability_check.gd` | `forward_plus` | 逐度检查侧墙亮度、外沿描边、百叶窗、三面飘窗和两种门窗的玻璃遮挡，验收落地灯开关前后的灯罩亮度 |
| `tools/r31_environment_check.gd` | `forward_plus` | 验收 `07` 首帧 `4,166` 格自动重烘、赤陶砖连续干燥、秋池雨纹、6 户外场景雨圈避水避檐、多居民踏草分层回弹、时段晨雾与零纯黑（`32/32 PASS`） |
| `tools/surface_check.gd` | `--headless` | 验收多层货架/桌面吸附（`surface_binding`）、承载物变换跟随、级联撤销重做与乱序 JSON 读档 |
| `tools/stairs_check.gd` | `--headless` / `forward_plus` | 验收场景 `10` L 翼商会楼二层外梯多测点往返寻路与平台落点 |
| `tools/room_finishes_check.gd` | `--headless` | 验证模板与种子、材质参数、分区优先级、工作台下拉选项、撤销重做、换房与还原 |
| `tools/curtain_check.gd` | `--headless` | 验证鼠标开合、独立窗光、换房恢复、程序化窗宽度和无帘变体 |
| `tools/home_bundle_v2_check.gd` | `forward_plus` | 验收 HomeBundle v2 CAS 指纹防投毒与 0 字节切房命中、`PaletteMeshBlob` (`mvpm_v1`) 量化网格审计与 `MultiMesh` 合批、同名资产零冲突、内置写保护、0ms 代理保茶杯分帧热替换及全屋 64 灯防炸房预算（`21/21 PASS`） |
| `tools/workbench_wall_exit_check.gd` | `--headless` | 验证墙挂窗饰独立分区、仅限贴墙与免手动旋转、沿墙克隆、RPC `rotatable` 元数据，以及 `Tab`/`Esc`/顶栏「退出」关闭建造模式 |
| `tools/interior_plan_check.gd` | `--headless` | 检查 10 栋建筑、31 个空间的布局生成、逐门点击、上下楼、座位寻路与编辑隔离 |
| `tools/nature_check.gd` & `tools/landscape_check.gd` | `--headless` | 验收动态水体/瀑布、花瓣/树冠生态栖息地、门廊夜灯注册及地形网格序列化 |
| `tools/foundation_check.gd` & `tools/edge.gd` | `--headless` | 验收碰撞体原始尺寸保持、工作台点选、分区主题持久化与移动灯具过期到达拒绝 |
| `tools/audit_r21_meshes.gd` | `--headless` | 扫描全目录网格表面，断言退化三角面 `degenerate_triangles == 0`、法线反转 `inverted_normals == 0` |

## 3. 外部 Python TCP JSON-RPC 2.0 端到端套件（`tools/`）

```bash
# 验证 64 项 ACP JSON-RPC 2.0 方法、自定义 OC 校验/注册/投放/替换与串门包往返
python3 tools/verify_r32_phase1_suite.py

# 验证多层台面吸附、二层外梯寻路与 SDK / 裸 RPC 参数边界一致性
python3 tools/verify_r28_suite.py

# 验证声明式 UGC v2 蓝图静态校验、热注册与缩略图烘焙
python3 tools/verify_r27_suite.py

# 验证自然气候协议、雨天檐下自动收撑伞与 16 窗室内装修历史栈
python3 tools/verify_r26_suite.py
python3 tools/verify_r23_suite.py
```

## 4. 纯净源码包发布规范

打包交付 `mai-valley-v3-<version>-source.zip` 前须遵守以下清单：
1. **更新版本号**：同步更新 `godot/project.godot` 中的 `config/version`、`README.md` 标题基线及 `docs/06-Changelog-and-Milestones.md`。
2. **严禁打入机器缓存**：压缩包顶层目录固定为 `mai-valley-v3/`，必须保留全部 `*.import` 与 `*.uid` 资源导入及脚本侧车元数据，仅剔除 `godot/.godot/`、`*.blend1`、`__pycache__/`、`*.pyc` 与 `.DS_Store`，确保包体精简（约 `4.8 MB`）且跨平台首次 `--import` 干净重建。
3. **图像与渲染红线复核**：新增任何角色或 UI 贴图后必须确认 `pure_black_px == 0`、无半透明杂边，且在 `1320×828`（`3×`）Forward+ 实机截图中气泡汉字横竖笔画宽度严格为 `3px` 整数倍。
