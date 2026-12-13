# Mai Valley v3 · r32 Phase 1 角色规范架构与 UGC 自定义角色接入（自审加固版）

本版基于 `mai-valley-v3-r31.2-source.zip`（SHA-256 `9caeec02074e75067b450a11527b6d5da69faff8235b77b6296c7d884c35710e`）。在不增加工作台 UI 负担、不触碰既有步距驱动步态与让路/座位契约的前提下，消除了散落在 5 处脚本中的四角色硬编码，确立了「官方角色即第一批标准 UGC 角色包」的单轨数据驱动管线（`mai_valley_character_v2`），并完成了针对序列化、路径越界、3/4 侧面双靴擦除、空贴图门禁与自定义锚点持久化的首轮对抗自审加固。

## 1. 像素与物理硬性规范（10 项自动化门禁）

所有官方与玩家自定义角色（OC）统一经过 `ValleyCharacterValidator`（及 CLI `tools/character_validator.gd`）的 10 项门禁校验：

1. **ID、Schema 与目录沙箱校验**：小写 `snake_case` 标识符（最长 36 字符）；`dir_path` 严格限定于 `user://characters/...` 或 `res://assets/characters/...` 且拒绝一切 `..` 路径穿越，`assets` 文件名严格限制为包内单层文件名。
2. **身高严格锁定 `46px` 与非空贴图门禁**：在 `1.0m = 16.0px` 世界比例下严格锁定 `46px`（`2.875m` 标准成像面高度），非 `46px` 贴图一律拦截拒绝，且所有提交贴图槽位（含 `sit.png`）须满足 `opaque_px >= 32`，杜绝全透明空图绕过坐姿回退。
3. **单帧宽度边界与 Tier 2 逐帧切片校验**：基础帧宽度限定 `24px..48px`；Tier 2 序列帧条带宽度须为 `单帧宽 × {4, 6, 8, 12}`，且校验器逐帧切分审计每帧非空（`>= 32px`）并要求至少半数步态帧在底行 `y = 45` 实打实接地。
4. **底行严格接地**：所有站立方向帧（`front`、`back`、`side`、`side_left`）在最底行 `y = 45` 必须存在 `>= 2` 个不透明脚底支撑像素，拦截悬空立绘。
5. **零纯黑守则（`pure_black_px == 0`）**：严格审计 `#000000` 像素；运行时导入或访客沙箱热挂载会自动将 `#000000` 抬升至 `#1E1417` 暖墨深色，杜绝第三方贴图破坏 Forward+ 全局零纯黑契约。
6. **Nearest 二值边缘审计**：检测 `0.15 < alpha < 0.85` 的半透明抗锯齿杂边并给出诊断警告，运行时严格按 `0.5` 二值裁切并清除透明区脏 RGB。
7. **眨眼剪影零漂移**：`*_blink` 必须与对应睁眼母版尺寸相同且二值不透明剪影 100% 重合（`silhouette_diff_px == 0`），严守 `idle_check.gd` 静止纹素与手持插槽零位移铁律。
8. **脚底重心平衡**：审计底行支撑像素重心相对画布中轴的偏移。
9. **靴位骨骼探测（含 3/4 侧面双靴擦除）与 12 相位接地模拟**：支持在 `character.json` 显式声明 `rig`，也可由 `auto_detect_boot_rig()` 从底行靴子连通簇自动反推（官方 4 角色的自动反推靴位 X 与手调值像素级完全一致；侧向兼容单靴重合与 3/4 侧面双靴错位干净擦除，且后腿阴影仅作用于靴体纹素不污染大衣下摆），并对正背及专用侧向帧执行 12 相位步态合成接地模拟。
10. **39×5 色板与挂点持久化校验**：`umbrella_ramp` 必须归属 `ValleyCatalog` 合法色带，`hand_side` 为 `1` 或 `-1`；自定义 `anchors`（手持三维坐标、`head_top_row`、`sit_hip_from_bottom_px`）在落盘持久化与串门包导出导入中无损往返。

## 2. 三档渐进式角色包与左右非对称侧向

| 档位 | 目录/内嵌贴图槽位 | 引擎行为 |
| --- | --- | --- |
| **Tier 0 · 极简入门包** | 仅 `front.png`（可选 `back.png`） | 自动探测双脚 `rig` 驱动四向步态；缺 `sit.png` 时复用 `front` 配合 16 段 3D 折腰曲面生成坐姿；缺眨眼帧自动平稳回退 |
| **Tier 1 · 标准完整包** | `front`、`front_blink`、`back`、`side`、`side_blink`、`sit`、`sit_blink`（可选 `side_left`、`side_left_blink`） | `side.png` 默认朝右（`+X`）；未提供 `side_left.png` 时自动水平翻转生成朝左视图，提供 `side_left.png` 时独立渲染单侧发饰/斜挎包；启用专用侧向立绘时自动关闭正背面顶替期的横向 `weight_offset` 补偿；不同帧宽切换按像素宽高缓存 `QuadMesh` 零分配抖动 |
| **Tier 2 · 全帧序列包** | Tier 1 + 可选 `walk_front_strip` / `walk_back_strip` / `walk_side_strip` / `walk_side_left_strip` | 序列帧严格按 `resident_stride.gd` 的真实物理位移 `STEP_M` 选帧，根绝滑步；停步或让路等候时强制落回站姿母版双脚着地 |

本地自定义角色目录约定为 `user://characters/<char_id>/character.json`（连同贴图文件；Tier 0 甚至可只放 `user://characters/<char_id>/front.png` 自动推断）。

## 3. 串门内嵌沙箱、代理合成与新增 ACP JSON-RPC 2.0 接口

- **三层隔离注册表（`ValleyCharacterRegistry`）**：按 `guest`（访客临时会话）> `user`（本地 `user://characters/`）> `builtin`（`res://assets/characters/manifest.json`）解析，独立 `new()` 实例不劫持全局共享单例；退出串门切回本地场景时自动清空 `guest` 层，零本地污染。
- **串门包角色内嵌与兜底代理（`ValleyHomePackage`）**：`home.export_bundle` 自动将当前场景登场的非内置角色（无论原位替换还是动态投放）打包进 `embedded_residents`（含完整 `anchors` 的 `spec` + PNG Base64）；`home.visit_bundle` 执行尺寸与纯黑沙箱清洗，若遇缺失或损坏的未知远端角色 ID，即时合成 `34×46` 暖色**旅人斗篷像素代理角色**（`pure_black_px == 0`），确保落座、木桥避让与气泡对话不断链。
- **新增 4 项 ACP JSON-RPC 2.0 方法（总计 61 项，同步封装至 `tools/mai_valley_acp_sdk.py`）**：
  - `resident.list_catalog`：列出当前已注册的内置/用户/访客角色规范摘要与场上活跃居民。
  - `resident.validate_pack`：对沙箱内目录或 Base64 贴图载荷执行 10 项合规校验并返回诊断报告。
  - `resident.register_custom`：校验并热注册自定义角色（可选 `persist: true` 持久化至 `user://characters/<id>/`）。
  - `resident.spawn`：校验世界坐标边界后将已注册角色投放到当前场景，或通过 `replace_char_id` 原位热替换现有角色（自动取消旧角色在途寻路、拦截场上重复 ID、同步 `CapabilityBus` 座位占用者并原位更新 `residents_ref` 杜绝幽灵重复序列化）。

## 4. 本地复测命令

在项目根目录执行：

```sh
# 1. 首次导入与命令行角色规范校验
godot --headless --audio-driver Dummy --path godot --import
godot --headless --audio-driver Dummy --path godot -s tools/character_validator.gd

# 2. r32 Phase 1 专项验收（无头逻辑 52 项 + Vulkan Forward+ 实机 53 项 + 61 方法 TCP RPC 端到端）
godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/r32_phase1_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase1_check.gd
python3 tools/verify_r32_phase1_suite.py

# 3. r31.2 让路、r31.1 寻路座位、r31 环境光影与步态/雨伞/待机全量回归
for fps in 30 60 120; do
  godot --headless --audio-driver Dummy --path godot --fixed-fps "$fps" -s tools/r31_2_check.gd
  godot --headless --audio-driver Dummy --path godot --fixed-fps "$fps" -s tools/r31_1_check.gd
  godot --headless --audio-driver Dummy --path godot --fixed-fps "$fps" -s tools/turn_reel.gd
done
godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/stride_check.gd
godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/umbrella_check.gd
godot --headless --audio-driver Dummy --path godot --fixed-fps 30 -s tools/idle_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r31_environment_check.gd
python3 tools/verify_r28_suite.py
```
