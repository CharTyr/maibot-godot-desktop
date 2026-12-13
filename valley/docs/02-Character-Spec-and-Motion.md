# 02 · 角色视觉规范、六向步态与自定义 OC 接入手册

本文档说明 **Mai Valley v3 (`r32.0-p2`)** 的单轨角色数据驱动架构（`mai_valley_character_v2`）、官方四位居民的六向非对称 `46px` 立绘体系、10 项自动化像素校验门禁、玩家自定义角色（OC）三档渐进式接入流程，以及步态、窄桥让路与面对面停步转向规则。

## 1. 单轨角色注册表与设计原则

- **官方角色即标准角色包**：官方四位居民（`clover`、`whale`、`asya`、`marina`）与玩家本地自定义角色、跨玩家串门访客角色共用同一套 `ValleyCharacterRegistry` 与 `ValleyResidentActor` 运行时管线，代码中零角色名硬编码。
- **三层优先级隔离**：注册表按 `guest`（串门会话内存沙箱）> `user`（本地 `user://characters/<id>/`）> `builtin`（`res://assets/characters/manifest.json`）顺序解析。退出串门切回本地场景时自动卸载 `guest` 层，绝不污染本地角色库。
- **克制的像素表演边界（不做局部眼球视线跟随）**：在 `46px` 二头身像素尺度下，强行偏移 1–2px 瞳孔容易破坏五官神态稳定。所有移动、转弯与社交寒暄统一通过**全身朝向立绘切换**与轻盈抛物线微跳（`trigger_greet_hop`）表达。

## 2. 官方四角色六向非对称立绘体系

在原有正面（`front`）、背面（`back`）、坐姿（`sit`）基础上，`r32.0-p2` 为四位官方居民补齐了 **`90°` 纯正侧**与 **`45°` 3/4 微侧**两档共 **32 张 `46px` 左右非对称立绘**：

| 朝向分类 | 贴图槽位 | 触发场景与视觉规范 |
| --- | --- | --- |
| **正面 / 背面 / 坐姿** | `front`、`front_blink`、`back`、`sit`、`sit_blink` | 朝南正面行走与默认待机、朝北背向行走（`view.y < -0.35`）、座椅 16 段折腰防穿模落座 |
| **`90°` 纯正侧（方案 A）** | `side`、`side_blink`、`side_left`、`side_left_blink` | 相机相对水平移向 `\|view.x\| > 0.78`（保持阈值 `0.68`）的正横走与木桥错身，以及同排正横停步对谈（`\|dz\| <= \|dx\| * 0.28`）；饱满圆润二头身单眼正侧轮廓 |
| **`45°` 3/4 微侧（方案 B）** | `diag`、`diag_blink`、`diag_left`、`diag_left_blink` | 相机相对移向 `0.30 < \|view.x\| <= 0.78`（保持阈值 `0.22`）且 `view.y >= -0.35` 的斜线行走、转角过渡，以及前后微错位停步对谈；保留远近透视双眸与独立闭眼睫毛 |

### 官方四角色左右非对称细节对照

| 角色 ID | 尺寸（正 / 3/4侧 / 纯侧） | 朝右（`+X`：`side` / `diag`）细节 | 朝左（`-X`：`side_left` / `diag_left`）细节 | 专属雨伞色带 |
| --- | --- | --- | --- | --- |
| `clover` | `36×46` / `35×46` / `32×46` | 棕色贝雷帽右侧四叶草徽章 | 左侧脸颊贴纸与披肩格纹领结 | `fabric_teal` |
| `whale` | `42×46` / `42×46` / `36×46` | 白色女仆发箍右侧缎带与右耳鳍 | 左侧浅蓝蝴蝶结发饰与拖尾长发 | `roof_lavender` |
| `asya` | `36×46` / `38×46` / `34×46` | 米白围巾结头与右肩斜挎皮带 | 左侧腰间棕色邮差斜挎包袋本体 | `fabric_coral` |
| `marina` | `34×46` / `38×46` / `32×46` | 右侧斜分刘海垂落覆盖眉梢 | 左侧高分缝露额角与紫罗兰围巾垂端 | `fabric_ochre` |

## 3. 10 项自动化像素与物理门禁（`ValleyCharacterValidator`）

所有内置角色与外部接入 OC 均须通过 `ValleyCharacterValidator`（命令行可执行 `godot --headless --path godot -s tools/character_validator.gd`）的 10 项校验：

1. **标识符与目录沙箱**：`id` 须为小写 `snake_case`（`<= 36` 字符）；路径严格限制在 `user://characters/<subdir>` 或 `res://assets/characters/<subdir>` 内，拒绝 `..` 越界与多层子路径文件名。
2. **严格 `46px` 身高与非空门禁**：所有单帧贴图高度必须精确等于 **`46px`**（对应世界 `2.875m`），且不透明像素数 `opaque_px >= 32`（拦截空透明图）。
3. **宽度边界与序列帧切片校验**：单帧宽度须在 `24px..48px` 之间；Tier 2 步态条带宽度须为 `单帧宽 × {4, 6, 8, 12}`，每帧均非空且至少半数帧接地。
4. **底行严格接地**：所有站立方向帧（`front`、`back`、`side`、`side_left`、`diag`、`diag_left`）在最底行 `y = 45` 必须包含 `>= 2` 个不透明支撑像素。
5. **零纯黑守则（`pure_black_px == 0`）**：严格检测 `#000000`；运行时注册或串门热挂载会自动将 `#000000` 净化为 `#1E1417` 暖墨色。
6. **二值边缘审计**：检测 `0.15 < alpha < 0.85` 的半透明抗锯齿杂边并发出诊断提示，渲染时严格按 `alpha >= 0.5` 二值裁切。
7. **眨眼剪影零漂移**：任意 `*_blink.png` 与对应睁眼母版的不透明二值剪影必须 100% 重合（`silhouette_diff_px == 0`），确保待机眨眼时身体与手持道具零纹素抖动。
8. **脚底支撑重心平衡**：校验底行接地像素质心相对画布中轴线的偏移量。
9. **自动靴位骨骼探测与 12 相位步态接地模拟**：未手写 `rig` 时，`auto_detect_boot_rig()` 自动从底行靴子连通簇反推左右靴列与胯部行（兼容纯侧单靴重合与 3/4 侧双靴错开擦除，后摆腿压暗仅作用于靴块不污染裙摆/大衣），并模拟全部 12 个步态相位均实打实接地。
10. **色板与三维挂点持久化**：`umbrella_ramp` 必须属于 `ValleyCatalog` 的 `39×5` 合法色带；自定义 `anchors`（手持三维坐标、头顶气泡基准行 `head_top_row`、坐姿折腰高度 `sit_hip_from_bottom_px`）在落盘与串门导出中无损保留。

## 4. 三档渐进式自定义 OC 制作指南

玩家或外部 Agent 可将角色包放入 `user://characters/<char_id>/`，支持从「单张正面图」到「完整六向序列帧」平滑渐进升级：

| 档位 | 所需贴图文件 | 自动补全行为 |
| --- | --- | --- |
| **Tier 0 · 极简入门包** | 仅需 `front.png`（可选 `back.png`） | 自动反推双靴骨骼合成步态；缺 `sit.png` 时复用 `front` 配合 16 段 3D 折腰网格生成坐姿；缺侧向/眨眼帧自动回退 |
| **Tier 1 · 标准多向包** | `front`、`front_blink`、`back`、`side`、`side_blink`、`sit`、`sit_blink`（可选 `side_left*`、`diag*`、`diag_left*`） | `side` / `diag` 默认朝右（`+X`）；未提供 `*_left` 时自动水平翻转生成朝左视图；提供 `*_left` 时独立呈现单侧配饰 |
| **Tier 2 · 步态序列包** | Tier 1 + 可选 `walk_front_strip` / `walk_back_strip` / `walk_side_strip` / `walk_side_left_strip` | 按地面真实物理位移 `STEP_M` 驱动选帧（杜绝滑步），停步或让路等候时强制回落站姿母版双脚落地 |

### `character.json` 最小示例

```json
{
  "schema": "mai_valley_character_v2",
  "id": "tea_traveler",
  "name": "茶茶",
  "hand_side": 1,
  "umbrella_ramp": "fabric_teal",
  "anim": { "blinkOffset": 0.65, "blinkPeriod": 4.0 },
  "assets": {
    "front": "front.png",
    "front_blink": "front_blink.png",
    "back": "back.png",
    "side": "side.png",
    "side_blink": "side_blink.png",
    "side_left": "side_left.png",
    "side_left_blink": "side_left_blink.png",
    "diag": "diag.png",
    "diag_blink": "diag_blink.png",
    "sit": "sit.png",
    "sit_blink": "sit_blink.png"
  }
}
```

### 跨玩家串门沙箱与兜底代理
调用 `home.export_bundle` 导出家园串门码时，场上所有非内置角色会自动连同 `spec` 与 PNG Base64 嵌入 `embedded_residents`。客访端调用 `home.visit_bundle` 时在内存沙箱完成校验与纯黑净化；若远端角色数据损坏或缺失，引擎即时合成 `34×46` 暖色**旅人斗篷像素代理角色**，保证座位占用、窄桥让路与对话气泡不断链。

## 5. 位移步态、窄桥礼让与社交对谈机制

- **位移驱动零滑步（`resident_stride.gd`）**：步态相位严格由碰撞响应后的真实水平位移推进（`STEP_M`），在转弯减速、等待他人让行或被阻挡时立即收脚回到双脚平踏地面姿态；启用专用 `side` / `diag` 立绘时自动关闭早期正背面顶替期的横向重心偏移补偿。
- **局部礼让与窄桥分道（`resident_passing.gd`）**：迎面相遇时实时探测两侧可行走地面宽度，空地保持约 `1.86m` 间距，窄木桥自动收窄至约 `1.38m` 南北分道错身；遇到静止或已落座居民时由移动方主动绕行；交叉路口按预计到达时间礼让，连续受阻超过 `2.4s` 返回 `arrived=false, reason="resident_blocked"` 并释放座位预留。
- **雨天入檐自动收撑伞**：`summer_rain` 天气下，自主活动居民步入建筑挑檐或实体摊棚内 `6cm` 自动收起雨伞，走出檐外 `14cm` 自动撑开个人配色宽雨伞（绝不覆盖玩家或 Agent 显式装备的手持道具）。
- **面对面停步寒暄**：两名空闲居民近距且视线无隔墙遮挡时触发偶遇对谈，双方调用 `face_towards_world_pos()` 按同排或错位自动切换 `90°` 纯正侧或 `45°` 3/4 微侧立绘并弹出防重叠 `12px` 点阵对话气泡。
