# MaiBot.Godot

MaiBot 桌宠的 Godot 实现。

## 构建

1. 需要 Godot 4.7.2 .NET 和 .NET 10 SDK
2. 用 Rider 打开 `MaiBot.Godot.sln`，或运行 `dotnet build MaiBot.Godot.sln`。
3. 发布 Windows 版时，安装对应的 .NET 导出模板，使用 `Windows x64` 预设。默认输出为 `dist/windows-x64/MaiBot.Godot.exe`。

## 运行

1. 在 MaiBot WebUI 启用桌宠，将模式设为 `remote`，并启动目标 Bot。
2. 启动桌宠，在「设置」中填写 WebUI 地址并登录，选择 Bot 后点击「连接」。

> 从 Godot 编辑器运行时，先关闭游戏窗口嵌入。

## 功能

- 与麦麦聊天，同步聊天记录并显示思考状态。
- 透明窗口，支持拖动、调整大小和始终最前。
- 可切换「内置麦麦」和「橙芽与小鱼」，并调节角色大小。
- Windows 支持记住 WebUI 登录。开启 WebUI 的「允许读取桌面」和客户端的「允许读取主屏」后，可以单次截图。
- 支持 MaiBot 的「应用打开」待办，可匹配进程名。Windows 上也可匹配主窗口标题。

## Mai Valley (`valley/`)

`valley/` 目录存放 **Mai Valley** —— 基于 Godot 4.7.2 Forward+ 打造的 **AI-Native HD-2D 像素轻休闲原创角色（OC）海岛共居生活世界**。以《集合啦！动物森友会》完整核心生活玩法回环作为坚实玩法地基，融合 MaiValley 原生暖羊皮纸 HD-2D 美学、类 RimWorld 自由镜头与智能点击交互、唯一初始角色「麦麦」与 28 键「角色自定义」实时穿搭手绘管线、自然斜滩涌浪与四季庆典（跨年与春节迎春灯会），以及外部 AI Agent 接入（含 AI 程序化创造 3D 家具）+ 离线自治双模系统。

详见 [valley/README.md](valley/README.md)、[valley/docs/README.md](valley/docs/README.md) 与 [valley/docs/acnh_master_design.md](valley/docs/acnh_master_design.md)。
