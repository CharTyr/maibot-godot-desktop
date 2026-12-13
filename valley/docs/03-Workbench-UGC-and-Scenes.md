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

### 室内轮廓与入口

10 栋建筑共 31 个独立空间，包含 10 间一楼主厅、3 间二楼主厅、18 间相邻房间。外门通往一楼主厅，左右门和后门连接独立房间。从左门进入的房间通过右门返回，从右门进入的房间通过左门返回。从后门进入的房间通过下方门垫返回。一楼主厅的门垫通往室外。工作台的「房间」菜单可以按建筑直接选择目的地。

| 建筑 | 一楼主厅通往 | 二楼主厅 | 二楼通往 |
| --- | --- | --- | --- |
| 村庄主屋 | 左侧画室、后方音乐室、右侧茶书房 | — | — |
| 瀑布谷小屋 | 左侧画室、右侧卧室 | — | — |
| 小镇面包店 | 紫藤茶室 | 家庭起居室 | 卧室、梳洗间 |
| 薰衣草甜品店 | 画室 | 钢琴沙龙 | 紫藤茶室、花窗休息室 |
| 海港商会 | 茶书房 | 会长办公室 | 档案室 |

`ValleyWorldTopology` 按建筑登记房间和门的连接关系。`valley_room_generator.gd` 按房间用途、父房间尺寸和种子生成陈设，给入口和楼梯预留通行区域。新建自定义室内会配一间侧室，双层建筑还会生成二楼起居室和卧室。

### 建筑标识

| 室外地图 | 室内 | 稳定标识 |
| --- | --- | --- |
| 01 村庄 | 东翼厨房、主屋、育苗温室 | `bldg_east_wing`、`bldg_main_gable`、`greenhouse_base_3m` |
| 05 小镇 | 面包店、药草铺、石屋书房 | `bldg_bakery_2f`、`bldg_herbalist_mansard`、`bldg_stone_annex` |
| 06 秋池 | 山坡茶屋 | `bldg_hillside_teahouse` |
| 07 瀑布谷 | 山间小屋 | `bldg_cliff_cottage` |
| 08 甜品街 | 薰衣草甜品店 | `bldg_lavender_patisserie` |
| 10 创作市集 | 海港商会 | `bldg_harbor_guildhall` |

首次进入时，`ValleyWorldTopology.fit_entrance` 将门位换算到建筑局部坐标系，优先参考外墙副翼，再根据屋顶、宽深、楼层和凹廊确定前厅。陈设生成器使用建筑标识与固定版本生成种子，组合家具和装饰。再次进入时优先读取本世界中的布局。家具移动、联动、分区和撤销历史都按房间隔离，撤销历史只保留到本次运行结束。

旧存档中同一份装修按 `room_spec.exit_portal_to` 分配给最后对应的建筑。若没有记录可区分来处，则保留在原快捷键房间。旧档中自行改绑的门若已指向其他房间，将保持原绑定。

- `room_spec.width_m` 和 `depth_m` 描述主厅。可选的 `front_wing` 从主厅正面向 +Z 延伸，`min_x`、`max_x` 是两侧边界，`depth_m` 是延伸深度。所有长度单位为米。没有前厅的自定义房间仍可用矩形布局。
- `partition` 从后墙的 `x` 位置延伸到 `end_z`，再沿 X 轴转折 `return_m`，负值向左。矮墙会阻挡通行。

## 2. SUMMERHOUSE 建造工作台核心机制

按 `Tab` 键可在任意子模式下开关建造工作台（`summerhouse_workbench.gd`），也可按 `Esc` 逐级退回并关闭，或点击顶栏右侧「退出」按钮；主要编辑子系统已模块化拆分为独立控制器：

### 2.1 八向摆放、墙挂专用分区、台面级联吸附与上下文化学反应
- **动森式八向旋转**：落地、台面家具与组合印章支持按 `R` 或滚轮以 `45°` 步进（`0°, 45°, 90° ... 315°`）旋转；按 `Q` / `E` 每次微调高度 `0.125m`；按 `F` 水平镜像翻转。
- **墙挂窗饰专用分区（`mount == "wall"`）**：窗户、壁灯、挂画、壁钟、挂墙搁架、衣帽架、遮阳篷、阳台、爬墙藤蔓与墙挂 UGC 统一归入独立「墙挂窗饰」抽屉并以青色角标（`墙挂` / `墙·UGC`）明确区分。此类资产**仅可贴附建筑外墙或室内墙面**（未瞄准墙面时阻止落位，连同 `Alt` 也不可落地），朝向严格随墙面法线自动贴合，无需且不触发手动旋转（隐藏胶囊内 `↻45°/↻90°` 按钮，克隆时沿墙面侧移保持贴墙）。
- **多层台面与层板级联绑定（`surface_binding`）**：桌面、吧台、博古架与多层货架导出精确的局部承载平面（`surface_planes`）。摆放到层板上的茶杯、花瓶、台灯会自动记录 `{host_uid, plane_id, local_x, local_z, rot_y_rel, mirror_rel}`——平移、旋转、镜像或删除承载家具时，层板上的所有附属物品自动跟随变换并支持整组一键撤销；若缩小层板会导致上方已有物品悬空，系统自动返回 `surface_in_use` 安全拦截。
- **上下文微造景（`ugc_context_chemistry.gd`）**：相邻关联家具组合可触发语义联动与氛围加成，按 `~` 可查看可视化交互拓扑与信号连线（`ugc_topology_overlay.gd`）。

### 2.2 户外岛建地形铲与参数化多翼建筑（户外按 `Y`）
- **分层地形网格（`ValleyTerrainGrid`）**：`2.0m/格` 高程分层（每层高 `1.32m`）、河道水体开挖与自动跨层 3D 像素瀑布生成。
- **参数化户外建筑（`outdoor_building_builder.gd`）**：支持实时调节楼层数、立面宽度、屋顶形制（双坡红陶顶、石板单坡顶、荷式折线谷仓顶等）、立面配色主题、左/右 `L` 翼或 `T` 翼扩展、凹廊以及二层外置楼梯（视觉保留像素阶梯，碰撞采用与踏面中心对齐的连续斜面确保居民平滑上下楼）。

### 2.3 室内多分区装修与 16 窗全向采光工坊（室内按 `Y`）
「整屋装修」按当前房间生效。「换一套」生成搭配后仍可逐项微调。「跟随主题」取消单项覆盖，「恢复主题」移除整屋覆盖。已有的局部地板和墙面分区优先显示，右键擦掉局部分区即可看到下面的整屋材质。户型、通道、家具和联动保持原样。

**程序化生成**使用可选的 `room_spec.finishes`。例如，在房间模板的 `room_spec` 中加入以下字段，用种子 42 选配色，指定枝叶墙纸和人字拼花。

```json
{
  "finishes": { "seed": 42, "motif": "sprig", "laying": "chevron" }
}
```

| 字段 | 可选值 |
| --- | --- |
| `seed` | −2147483647 至 2147483647 的整数。独立随机流，相同种子生成相同搭配，显式字段优先 |
| `paper` 墙纸底色 | `wall_cream`、`wall_butter`、`wall_blush`、`wall_sage`、`wall_sky`、`wall_lavender` |
| `motif` 花纹 | `plain` 素面、`stripe` 细条纹、`diamond` 菱格、`sprig` 枝叶、`flower` 小花 |
| `dado` 护墙板、`trim` 木线与踢脚线 | `wood_oak`、`wood_cedar`、`wood_dark`、`wood_drift`、`wall_cream`、`fabric_teal`、`fabric_navy`、`stone_slate` |
| `floor` 地板配色 | `oak_warm`、`sage_teal`、`butter_moss`、`blush_walnut`、`slate_studio`、`terracotta_bakery`、`lavender_conservatory`、`navy_library` |
| `laying` 铺法 | `planks` 错缝木板、`chevron` 人字拼花、`basket` 席纹拼花、`stone` 倒角石砖、`check` 双色棋盘、`diamond` 菱形嵌花 |

墙纸按墙面坐标平铺，地板在房间坐标内生成。花纹随户型尺寸延展。未指定种子时，缺省字段沿用房间主题和原有色带。要复现手调后的整套方案，请复制完整的 `finishes`。

**分区与采光**

- 带帘窗户可在工作台关闭时点击开合。关闭时同步移除该窗的日光、光束和地板阳斑。程序化采光窗可用 `ugc_params.has_curtains` 控制是否配帘。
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
