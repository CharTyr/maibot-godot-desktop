# Mai Valley v3 · r32 Phase 2 官方四角色六向非对称像素立绘、竖直三维深度与全链路完美像素

本版基于 `mai-valley-v3-r32-phase1-source.zip`（SHA-256 `772ffc322638b8f815c507aa848eab987777e168299c260ac3cb089ff14d4475`）。遵循精简角色视觉路线（不做视线跟随），为官方四位居民补齐 `90°` 纯正侧与 `45°` 3/4 微侧两档共 32 张 `46px` 左右非对称像素立绘，实现横走、斜走转弯与面对面停步对谈的自然全身朝向切换，并修复正交后仰立绘在木桥上的三维围杆穿模及全管线非整数像素失真。

## 1. 官方四角色双档侧向像素立绘（32 张 `46px` PNG）

围绕 `clover`、`whale`、`asya`、`marina` 原版正面圆润二头身头身比与固有色板，新增两档严格符合 10 项校验门禁的 `46px` 侧向贴图槽位（`pure_black_px == 0`、`0` 半透明杂边、眨眼剪影 `silhouette_diff_px == 0`、底行 `y = 45` 严格接地）：

| 朝向档位 | 贴图槽位（每角色 8 张，四角色共 32 张） | 触发条件与非对称特征 |
| --- | --- | --- |
| **方案 A · `90°` 纯正侧** | `side`、`side_blink`、`side_left`、`side_left_blink` | 镜头相对水平移向 `\|view.x\| > 0.78` 的正横走及同排正横停步对谈（`\|dz\| <= \|dx\| * 0.28`）；单侧眼眸与饱满后脑弧度，保留单侧四叶草帽徽、单侧蝴蝶结、单侧斜挎包带等左右独立细节 |
| **方案 B · `45°` 3/4 微侧** | `diag`、`diag_blink`、`diag_left`、`diag_left_blink` | 镜头相对移向 `0.30 < \|view.x\| <= 0.78` 且 `view.y >= -0.35` 的斜向行走/转弯过渡，以及前后错位停步对谈；保留远近透视双眸与双眉眨眼帧 |

`ValleyCharacterRegistry`、`ValleyCharacterValidator` 与 `manifest.json`（`mai_valley_character_v2`）同步支持可选 `diag` / `diag_blink` / `diag_left` / `diag_left_blink` 槽位（未提供 `diag_left` 时自动由 `diag` 水平镜像回退；未提供 `diag` 的 Tier 0/1 自定义角色无感保持原有四向/正侧行为）。

## 2. 步态滞回切换与面对面停步全身转向（不做视线跟随）

- **位移驱动斜侧/正侧滞回切换（`resident_stride.gd`）**：在既有位移步距 `STEP_M` 驱动不滑步的基础上，引入 `diag`（切入阈值 `0.30` / 保持阈值 `0.22`）与 `side`（切入阈值 `0.78` / 保持阈值 `0.68`）双档滞回判定，消除 `45°` 斜线转 `90°` 横线时的帧间抖动。
- **停步寒暄全身朝向（`valley_resident_actor.gd` + `valley_autonomous_life.gd`）**：自主微生活触发双人社交偶遇时，双方通过 `face_towards_world_pos()` 按相机空间相对方位整体切换站姿朝向（同排正横切 `90°` 纯正侧 `side`，前后错位切 `45°` 3/4 微侧 `diag`，大幅背向切 `back`），对谈结束后自然回落正面待机，全程不做局部眼球视线跟随。

## 3. 正交后仰面片竖直三维深度校正（消除木桥后排围杆穿脸与前栏杆黄斑）

- **根因**：`46px` 角色面片为对齐正交镜头成像面整体后仰 `cam_pitch_deg`（约 `-28.5°`）。两人在木桥错身礼让时，北侧车道角色脚底虽在后围杆前方（`z_foot > z_back_rail`），但后仰的头部面片在三维深度缓冲中斜插至后围杆后方，导致后围杆立柱与铜球穿出角色脸部。
- **修复（`resident_sprite3d.gdshader` + `resident_occlusion.gdshader`）**：在主相机通道按 `world_up_vs.z / world_up_vs.y`（`tan(|pitch|)`）将片元视图空间深度校正回脚底锚点正上方的真实竖直平面（高度上限 `2.05m` 以保留高屋檐与摊棚顶遮挡），并在遮挡剪影着色器中过滤低于脚底 `+1.25m` 的前排齐腰矮栏杆，使后排围杆不再穿脸、前排矮栏杆保持干净实体遮挡且零闪烁黄斑。

## 4. 全链路整数完美像素管线（消除吃行、奇偶列抖动与点阵汉字笔画不均）

- **精确 `3×` 整数窗口与物理像素步进亚像素量化（`project.godot` + `main_valley_v3.gd`）**：默认视口由非整数倍的 `1280×800`（`2.909×`）升级为精确 `3×` 整数放大的 `1320×828`（对应 `440×276` 有效像素画布每颗纹素恒为 `3×3` 物理像素）；相机 `subpixel_offset_uv` 按物理屏幕像素步进量化，杜绝采样点落入整数纹素边界。室外场景 `05`、`06`、`07` 正交高度统一对齐 `17.375m`（`278 / 16.0` 原生 `1:1` 比例）。
- **顶点级子视口整数像素格点吸附（`resident_sprite3d.gdshader` + `resident_occlusion.gdshader` + `resident_bubble3d.gdshader` + `bubble_layout.gd`）**：在正交相机主通道将站姿/坐姿角色面片（含 `35px` 等奇数宽贴图）及 `12px` Fusion Pixel 对话气泡四角精确吸附至 `SubViewport` 整数像素格点，气泡纵向排版改沿相机屏幕轴 `camera.global_basis.y` 整数像素步进，确保所有纹素采样中心严格命中 `(i + 0.5)`。
- **UI 像素字体二值化（`fusion-pixel-12px-zh_hans.ttf.import` + `summerhouse_workbench.gd` + `valley_nature.gd`）**：显式关闭 `FontFile` 灰阶抗锯齿、Hinting 与亚像素定位。

## 5. 本地复测命令

```sh
godot --headless --audio-driver Dummy --path godot --import
godot --headless --audio-driver Dummy --path godot -s tools/character_validator.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase2_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase1_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/occlusion_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/outline_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/bubble_probe.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/umbrella_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/seat_check.gd
godot --audio-driver Dummy --path godot --rendering-method forward_plus --fixed-fps 30 -s tools/r31_environment_check.gd
```
