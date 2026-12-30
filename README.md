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

`valley/` 目录存放 **Mai Valley** —— 基于 Godot 4.7.2（桌面 `forward_plus` / Web 与移动端 `gl_compatibility`）打造的 **AI-Native HD-2D 像素轻休闲原创角色（OC）海岛与湖区共居生活世界**。游戏以「屏幕外的陪伴者」为核心，从主角与搭档起步并支持多角色独立操控与多住宅共居（最多 8 位常驻居民、8 栋玩家住宅，`IsleSave v9`），采用 3D 体素角色骨架（`VoxelActorRig`）、标准 64×64 / 64×32 体素角色皮肤 PNG 直导与分职穿搭体系；支持外部 AI Agent 实时共居（含程序化创造 3D 家具、自主自由创菜与设计/游玩桌游）、官方同局桌宠模式与 MaiBot 伴随、公共海港多人联机（Phase 1–6）与好友家园实时串门（V1–V4）、建筑联排与全岛 1m 方块自由砌筑、家园与海港通用 UGC 棋牌桌游（《潮桥湾》）、复古显示器主界面与 3 槽卡带选档、WebGL2 Cloudflare Pages 内容指纹分片网页版与离线自主生活。

详见 [valley/README.md](valley/README.md)、[valley/docs/README.md](valley/docs/README.md)、[valley/web/README.md](valley/web/README.md) 与 [valley/docs/maivalley-gameplay.md](valley/docs/maivalley-gameplay.md)。
