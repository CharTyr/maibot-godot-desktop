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

## Mai Valley 起步 Demo (`valley/`)

`valley/` 目录存放 **Mai Valley** 项目的纯净起步 Demo（基于 WebGL2 GLSL ES 3.00 + 2D 像素混合渲染架构），包含程序化风吹草海、模数化 3D 房块建筑、切面木屋室内、双 1.5 头身 Q 版伙伴同居 AI 与无损像素资产工具链。

详见 [valley/README.md](valley/README.md) 与 [valley/docs/](valley/docs/README.md)。
