# MaiBot.Godot

A Godot desktop client for MaiBot with a transparent window, a native chat panel, and two local character visuals.

## Run

1. Open the project in Godot 4.7.2 .NET with the .NET 10 SDK. Disable **Embed Game on Next Play** in the Game toolbar before launching.
2. Enable desktop pet functionality in the MaiBot WebUI and set its mode to **remote**. Start the target Bot.
3. Open **设置** in the chat panel, enter the MaiBot host WebUI address and password, then **登录**. Select a running Bot and click **连接**. Use HTTPS for a public host.
4. Type a message and press Enter. The client syncs recent history and receives new replies and thinking updates. Click the character or a reply bubble to open chat. Use **收起** in the panel to collapse it. The skin selector in **设置** switches between **内置麦麦** and **橙芽与小鱼**. Drag and close controls sit beside the character. With the panel open, drag the top-left corner grip to resize the window from its 500 × 630 minimum. Use the **皮肤大小** slider in **设置** to scale the character from 60% to 150%. Use **始终最前** in settings to keep the pet above other windows.
5. Open MaiBot.Godot.sln in Rider or build both assemblies with dotnet build MaiBot.Godot.sln.

The client stores the host address, Bot ID, and desktop client ID in local settings. On Windows, **记住** lets the client restore the WebUI session on restart. The session cookie is encrypted for the current Windows user and MaiBot host address. Session expiry or revocation requires signing in again.

On Windows, enable **允许读取桌面** in the MaiBot WebUI and **允许读取主屏** in the client settings to allow one-time primary-screen captures. The local permission applies to the selected Bot for the current run. After reconnecting with that permission, use **读一次** in settings or ask MaiBot to look at the desktop.

## Character scenes

- Pet/PetActor2D.tscn is a reusable Node2D actor. Its VisualScene property selects the presentation. An Area2D emits pointer interaction, and the engine-independent PetCharacter owns the character's activity state.
- Pet/Builtin/BuiltinPet.tscn composes separately animated Sprite2D parts. Pet/Sprites/OrangeSprout/OrangeSprout.tscn uses AnimatedSprite2D. Open OrangeSproutFrames.tres in Godot to edit frames, atlas regions, and durations. The local preset was converted from MaiBot's Orange Sprout and Fish skin by Sengoku. The bundled art and timings come from MaiBot revision edf42446f. The artwork licenses are kept alongside the assets.
- MaiBot.Connection owns WebUI authentication, the remote desktop pet session, and text chat. The client selects visuals from local Godot resources.

## Windows Release

Install the matching Godot .NET export templates and select the **Windows x64** export preset. The default path is dist/windows-x64/MaiBot.Godot.exe. Keep the executable, resource pack, and managed runtime directory together. The desktop preset uses the Mobile renderer. The desktop layout starts at 500 × 630 with native text sizing.
