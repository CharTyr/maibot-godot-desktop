# Mai Valley

基于 Godot 4.7.2 Forward+ 的 HD-2D 像素轻休闲原创角色（OC）同居生活世界。玩家可将其常驻桌面一角陪伴日常，也可随时与伙伴互动、垂钓、种菜、做饭、布置家园，并为每位居民接入独立 AI Agent。

## 启动方式

用 Godot 4.7.2 打开 `valley/godot/project.godot`，或在仓库根目录运行：

```sh
# 正式游玩（新档从登岛登记与荒岛露营开始，自动持久化到独立存档槽）
godot --path valley/godot

# 临时试玩（不写入正式存档，退出前可复制造型码带走角色）
godot --path valley/godot -- --volatile-world

# 强制体验完整新玩家登岛流程（配合临时存档）
godot --path valley/godot -- --volatile-world --force-onboarding

# 开发测试模式（解锁内置开发/预览场景与固定太阳时，不污染正式开局）
godot --path valley/godot -- --dev-mode --dev-scene=0
```

## 核心玩法与日常闭环

- **登岛与营地成长**：新档通过 4 步登岛登记证选择 4 套荒岛地形、南北半球与外观，随后在空地扎下可进出的露营帐篷与篝火、摇果树拾取岛果并正式命名小岛，解锁 220 风铃币与 10 项轻量「岛上小事」里程碑；攒足 800 风铃币即可在杂货摊原地将帐篷升级为晴窗小屋（自动继承屋内物品与阅读进度，并配齐菜地与双椅户外茶桌餐角）。
- **垂钓、放养与全岛图鉴**：拥有鱼竿后点击水面鱼影即可甩竿（柔和跟焦），经历等待、轻啄、咬钩 `!` 提竿（窗口未聚焦或静默挂机时居民自动收竿）、高举渔获与收获卡；可选择「入包」、将鱼「放养」进岛上池塘长期游动，或「放生」，并同步收录全岛共享鱼类图鉴与最大尺寸纪录。
- **采集与园艺**：左键摇晃苹果树前向落果并直接拾取；花圃/菜地支持播种、洒水壶浇水（严格工具前置，雨水自动浇灌）与按游戏日自然生长收获，不设枯死惩罚。
- **烹饪、餐桌共餐与复热**：点击篝火或灶台打开烹饪面板制作料理与热茶；将热菜端上桌或带菜直接点击餐桌即可招呼同住伙伴围坐共餐，菜品随时间自然降温，放凉后靠近篝火/灶台点击或右键即可「端去复热」。
- **自主阅读与真实经历手帐**：居民围绕真实账本中的书本自主取书、窗边寻座、持续阅读与收书，切镜头离场或关机重开均按温和上限无缝接续；「伙伴卡 · 手帐」支持按本角色 / 全岛 / 收藏回看持久化客观事实记录（同次阅读自动合并，零虚构台词）。
- **杂货摊与自有物品装修台**：杂货摊按「工具 / 农产 / 家具 / 出售 / 再购」5 页分类，已持有的鱼竿与洒水壶自动标记「已拥有」防误购，帐篷阶段置顶带像素进度条的建屋计划。装修台采用暖浅色画室界面，仅允许摆放玩家真实拥有的家具与摆件，支持旋转、防占座校验与按原 `item_id` 完整收回，以及纯视觉晨/昼/昏/夜光线预览。
- **同居与赠礼**：支持非破坏性邀请多位居民同住；拖拽「小岛行囊」物品到伙伴身上即可送礼或展示，伙伴主动赠礼时点击头顶交互气泡「收下 / 婉拒」。

## 交互、小窗陪伴与声画设置

- **基本操作**：左键点居民为轻触回应并选中（不打断阅读或小坐）；点右上角头像打开伙伴卡与私聊；右键轻点世界下达指令，按住 `Shift` + 右键追加行动队列（世界内显示 `1/2/3` 排队编号），右键拖动旋转观察视角；进露营帐篷、从地图「前往这里」进入或选中伙伴后点门时，伙伴会自然随行入内。
- **桌面小窗模式（`540×360` / `720×450`）**：保持 1× 整数像素清晰点阵，指针静默 5 秒后自动淡出非必要 UI 仅保留左上角时间与天气微胶囊，移动指针即刻唤醒；背包、地图户型图、杂货摊、烹饪、图鉴、设置与伙伴卡均严格适配 `540×360` 视口零裁切。
- **声景与性能模式**：环境自然音与交互音效分离至独立 `Ambience`（暖低通 + 轻柔空气混响白噪音底色，默认「轻柔」）与 `SFX` 总线，可在「小岛设置」中切换 4 档音量（`轻柔 / 适中 / 充盈 / 关`），也可在设置页或按 `F8` 切换 `细腻画质 / 轻快省电` 两档渲染模式。

## 居民 Agent 接入协议

正式世界内置独立隔离的居民协议网关（`valley_resident_gateway.gd`）与 Python SDK（`valley/tools/mai_valley_resident_sdk.py`），提供 14 项第一人称感知、行动队列、手帐、私聊与事件游标接口：

- 优先级严格遵守：`玩家直接操作 > 极限温和自理 > Agent 租约 > 本地自模拟`。
- 每位居民独立令牌（可在「小岛设置 · 伙伴接入令牌」生成与吊销）、支持租约心跳、世界代次 `epoch` 校验与 `request_id` 去重，且与全局导演/编辑 RPC 彻底隔离。

## 捏人小屋

1. 点击伙伴或右上角头像，在角色卡中选「捏人」。从任意内置伙伴进入，都从同一张基础脸和打底装开始。点「随机」找灵感，「撤销」可回到之前的搭配。
2. 「发型」分为后发、刘海、发束和耳角四页。点击缩略图组合 12 款后发、12 款刘海和 11 种发束。发束和耳角可以选「无」。选好副发色后，可切换发尾、半染和挑染。用预览下方的方向键转到背面，后发缩略图会显示当前染法下的发尾和分束。「面容」可以调肤色、眉形、眼型、眼位、眼距、左右瞳色、嘴型和脸颊。换发型时五官位置保持不变。点色片右侧的「调色」，拖动彩虹条选色相，在上方色板调明暗与浓淡，也可以直接输入六位 RGB 色号。左侧同步预览。「取消」恢复进入调色前的样子，「完成调色」或 Esc 保留新色，整次调色可以一步撤销。左瞳选第一格时跟随瞳色。
3. 「衣橱」试穿套装和下装。「配饰」单独摘戴帽子、发带、眼镜和发饰。套装最后一格是素色短袖和短裤，可单独叠穿百褶裙或长裤。衣橱底部的「换回打底装 · 摘下配饰」可以一次清空穿戴。
4. 「手绘」先选本体或正在穿戴的物品，再到左侧画布上画。胎记画在本体，刺绣画在套装，帽子上的图案随帽子一起摘戴。「锁定轮廓」默认开启，画笔只在所选图层的轮廓内上色，橡皮只清笔迹。关闭后可以加呆毛、修改原画轮廓，用还原笔恢复原画。整层换色只替换所选图层各朝向的同色像素。最下方六行保留脚部轮廓，可在套装层改色。
5. 底部小图可切换六个朝向和坐姿。正面和坐姿可互相同步，左右两侧可镜像同步。同步保留目标面已有的笔迹，跳过不匹配的部位，可一步撤销。离开手绘页后点「走走」检查步态。
6. 填好名字，点「创建并切换」让角色原位进入当前世界。自建角色可直接「换装」，也可回到「捏人」修改本体。「应用造型」更新当前角色，「另存并切换」保留旧角色并创建副本。

## 手绘与换装

锁定时，笔迹记录所在朝向、像素位置和部位。眼内的高光随眨眼隐藏。长发换成短发时，落在轮廓外的笔迹暂时隐藏，换回长发后恢复。换发型不会自动移动笔迹。关闭锁定后画出的笔迹和旧造型码中的自由笔迹按原坐标显示。

「随机」保留手绘和整层换色。「清空本面笔迹」移除当前图层在这个朝向的笔迹，包括暂时隐藏的笔迹。整层换色独立保留。

## 分享外观

「复制造型码」包括本体和当前穿搭。衣橱里的「复制本体码」只分享本体。复制收到的整段 `MVOC2.` 开头的文字，在小屋顶部点「导入造型码」。本体码保留自己的穿搭，完整造型码会套用对方正在穿的物品及其定制图案。确认前可随时撤销，名字由接收方填写。旧的 `MVOC1.` 造型码也可以导入，头发和五官会按新版比例重绘。

## 程序化生成与换装

- `valley_character_maker.gd` 使用 48 × 46 画布。`new_recipe()` 和 `from_seed()` 提供起点。`render()` 预览单帧，`generate()` 生成 13 张 46 像素高的立绘、步态靴位与手持挂点。
- `valley_character_head.gd` 分别绘制基础脸、后发、鬓角、刘海和耳角。`valley_character_clothes.gd` 按四叶草的正面和坐姿、蓝鲸角色的侧面绘制体态，用材质编号区分衣物、手部和鞋子。换装时保持肩线、手位和脚位。
- `valley_character_wardrobe.gd` 用稳定的物品 ID 记录五个穿戴位置。`spec.appearance` 保存身体特征和本体笔迹，`spec.wardrobe.equipped` 保存当前物品，`spec.wardrobe.styles` 按物品保存染色和手绘。每个 OC 各有一份衣橱。鞋色跟随套装，空套装槽使用日常打底装。
- 在玩法代码中可用 `Maker.read_spec(record.spec)` 读取草稿，再用 `Wardrobe.equip(draft, "hat", "beret_clover")` 试戴，传空字符串摘下。`equip` 返回新草稿，非法物品或穿戴位置返回空字典。应用时以同一角色 ID 重建角色包。世界存档与串门包保留已合成的立绘，即使接收端不识别配方，仍可显示角色。
- `valley_character_ink.gd` 管理手绘层、色值校验和造型码。`valley_character_studio.gd` 管理交互与历史记录。自建角色保存在当前世界，串门时禁用本地捏人和换装。

## 验证与门禁

从仓库根目录运行，按需设置 `GODOT_BIN` 指向本机 Godot 4.7.2 可执行文件（macOS 默认 `/Applications/Godot.app/Contents/MacOS/Godot`）：

```sh
# 1. 机械契约门禁（M1-M7：零纯黑、像素字体、角色表、RPC/SDK 对齐、编译/UID、消费级文案、拓扑预算）
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/lint_valley_contracts.py --with-godot

# 2. 核心玩法与消费级 UI 回归（示例）
godot --path valley/godot --headless --audio-driver Dummy --fixed-fps 30 -s res://tools/onboarding_camping_check.gd -- --volatile-world --force-onboarding
godot --path valley/godot --headless --audio-driver Dummy --fixed-fps 30 -s res://tools/camping_upgrade_check.gd -- --volatile-world
godot --path valley/godot --headless --audio-driver Dummy --fixed-fps 30 -s res://tools/gameplay_loops_3d_check.gd -- --volatile-world
godot --path valley/godot --headless --audio-driver Dummy --fixed-fps 30 -s res://tools/formal_start_check.gd -- --volatile-world
godot --path valley/godot --headless --audio-driver Dummy --fixed-fps 30 -s res://tools/character_maker_check.gd -- --volatile-world

# 3. 跨进程存档、居民协议与玩法 E2E 回归
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_world_session.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_resident_protocol.py
GODOT_BIN=/Applications/Godot.app/Contents/MacOS/Godot python3 valley/tools/verify_gameplay_loop.py
```

更多设计总纲与模块索引见 [valley/docs/README.md](docs/README.md)。
