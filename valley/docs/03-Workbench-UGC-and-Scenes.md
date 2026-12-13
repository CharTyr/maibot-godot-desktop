# 03 · SUMMERHOUSE 建造工作台、声明式 UGC 蓝图与 11 大场景手册

本文档介绍 **Mai Valley v3 (`r32.0-p2`)** 内置的 11 张数据驱动场景、SUMMERHOUSE 建造工作台交互体系、多层台面级联吸附、参数化建筑与室内装修工坊，以及声明式 UGC 原语蓝图（Declarative UGC v2）。

## 1. 11 张内置场景速查表

所有内置场景均存放在 `godot/scenes_data/` 下，采用纯 JSON 描述地形、房壳、参数化建筑、积木实例（确定性 `inst_uid`）、拓扑连线与初始居民位置：

| 快捷键 | 场景编号与文件 | 类型 | 默认地貌 / 主题 | 空间特色与主要测试用途 |
| --- | --- | --- | --- | --- |
| `1` | `01_outdoor_village.json` | 户外 | `meadow_summer` | 经典村落庭院、高台挡土石墙、传送门与基础多居民起居 |
| `2` | `02_indoor_parlor_kitchen.json` | 室内 | `oak_warm` | 壁炉余烬客厅与开放式餐厨、多材质地板混刷与餐桌通道 |
| `3` | `03_indoor_study_bedroom.json` | 室内 | `sage_teal` | 双窗席纹书斋与卧室分区、银行家台灯写字台与阅读角 |
| `4` | `04_indoor_atelier_workshop.json` | 室内 | `butter_moss` | 百草园艺工作间、亮墙窗下育苗台、九斗药柜与红陶砖工位 |
| `5` | `05_outdoor_town_street.json` | 户外 | `meadow_summer` | 街巷立面、路灯夜光池与微偏角街道构图（`17.375m` 原生像素高度） |
| `6` | `06_outdoor_autumn_pond_garden.json` | 户外 | `autumn_ochre` | 秋林落叶池塘、睡莲鱼影、雨天同心扩散水纹与园景步道 |
| `7` | `07_outdoor_acnh_waterfall_valley.json` | 户外 | `meadow_summer` | **默认启动场景**：双层悬崖 3D 像素瀑布、跨溪木桥礼让错身与草坪踏草回弹 |
| `8` | `08_outdoor_patisserie_plaza.json` | 户外 | `meadow_summer` | 法式烘焙甜品广场、赤陶砖雨后微返光、条纹遮阳篷与雨天自动收撑伞 |
| `9` | `09_indoor_conservatory_cafe.json` | 室内 | `lavender_conservatory` | 紫藤采光温室咖啡馆、无缝拼接甜品展柜吧台与玫瑰窗三角钢琴舞台 |
| `0` | `10_outdoor_ugc_creator_fair.json` | 户外 | `meadow_summer` | UGC 创作者市集、L 翼商会二层外梯平台、户外遮挡剪影与多层陈列摊位 |
| `F1` | `11_outdoor_cs_dust2_tactical.json` | 户外 | `arid_sandstone` | 干旱砂岩地貌（低盆地雾抑制）、战术拱门街巷与跨风格 UGC 造景演示 |

## 2. SUMMERHOUSE 建造工作台核心机制

按 `Tab` 键即可开关建造工作台（`summerhouse_workbench.gd`），主要编辑子系统已模块化拆分为独立控制器：

### 2.1 八向摆放、台面级联吸附与上下文化学反应
- **动森式八向旋转**：按 `Q` / `E` 支持以 `45°` 步进（`0°, 45°, 90° ... 315°`）旋转任意内置家具、自制原语积木与组合印章；按 `F` 水平镜像翻转。
- **多层台面与层板级联绑定（`surface_binding`）**：桌面、吧台、博古架与多层货架导出精确的局部承载平面（`surface_planes`）。摆放到层板上的茶杯、花瓶、台灯会自动记录 `{host_uid, plane_id, local_x, local_z, rot_y_rel, mirror_rel}`——平移、旋转、镜像或删除承载家具时，层板上的所有附属物品自动跟随变换并支持整组一键撤销；若缩小层板会导致上方已有物品悬空，系统自动返回 `surface_in_use` 安全拦截。
- **上下文微造景（`ugc_context_chemistry.gd`）**：相邻关联家具组合可触发语义联动与氛围加成，按 `~` 可查看可视化交互拓扑与信号连线（`ugc_topology_overlay.gd`）。

### 2.2 户外岛建地形铲与参数化多翼建筑（户外按 `Y`）
- **分层地形网格（`ValleyTerrainGrid`）**：`2.0m/格` 高程分层（每层高 `1.32m`）、河道水体开挖与自动跨层 3D 像素瀑布生成。
- **参数化户外建筑（`outdoor_building_builder.gd`）**：支持实时调节楼层数、立面宽度、屋顶形制（双坡红陶顶、石板单坡顶、荷式折线谷仓顶等）、立面配色主题、左/右 `L` 翼或 `T` 翼扩展、凹廊以及二层外置楼梯（视觉保留像素阶梯，碰撞采用与踏面中心对齐的连续斜面确保居民平滑上下楼）。

### 2.3 室内多分区装修与 16 窗全向采光工坊（室内按 `Y`）
由 `workbench_indoor_decor_controller.gd` 驱动：
- **无上限 `R8` 地板分区混刷**：支持在同一大平层内任意框选刷绘错缝橡木、法式人字拼花、席纹方砖与倒角暖石方砖（支持精确矩形差集擦除，纯刷地板走零房壳重建、零寻路失活快路径），不同材质交界处自动镶嵌 `2px` 胡桃木收边与 `1px` 黄铜门槛条。
- **五段独立护墙板与壁纸混刷**：背墙左/中/右及左墙、右墙五区独立换色，异色接缝处自动立起实木壁柱。
- **16 窗全向动态开窗**：可在背墙、左墙、右墙任意位置挂载可变宽度采光窗（上限 `16` 扇，超出明确提示 `window_budget_exceeded`），实时重算太阳窗影与半球天光漫反射。
- **遮挡自动镂空（`\` 键切换 X-Ray）**：默认浏览态下，当高隔断墙、屋顶或树冠遮挡后方居民时，自动以角色为中心开启 `2×2` Bayer 像素棋盘格清透镂空窥视。

### 2.4 64 步双向历史栈与跨场景草稿驻留
- `workbench_history_controller.gd` 维护 **64 步** Undo/Redo 命令栈（`Ctrl+Z` / `Ctrl+Y`），完整覆盖摆放、变换、涂装、UGC 参数变异、层板级联删除与室内墙地/开窗编辑，并在座位或层板被占用时安全阻止破坏性回退。
- 切换场景时，当前未落盘的场景草稿与历史栈按场景路径驻留内存，切回原场景时无缝恢复；窗口失焦时自动安全取消在途拖拽。

## 3. 声明式 UGC 原语蓝图（Declarative UGC v2）与组合印章

- **参数化原语蓝图（`ugc_declarative_v2.gd` + `ugc_procedural_asset_builder.gd`）**：无需外部建模软件，通过 JSON 声明倒角方盒（`chamfer_box`）、锥形肢体（`tapered_limb`）、车削旋转体、拱洞布尔开孔、色板映射、可变二级参数（如宽度伸缩、陈列样式切换、挂灯开关）及动态座位/层板插槽，引擎在毫秒级内生成零退化三角面的 3D 像素化网格并自动烘焙 `32×32` 等轴缩略图（`ugc_thumbnail_baker.gd`）。
- **组合印章（`ugc_prefab_manager.gd`）**：支持框选多件家具与装饰保存为可复用的组合印章（Prefab Stamp），并随便携家园串门包（`ValleyHomePackage`）跨玩家无损分享。
