# MaiValley 自定义精简 Godot 4.7.2 导出模板

Web 单线程模板在 Godot `4.7.2-stable` 上通过 `profile=` 应用 [`custom.py`](./custom.py) 模块裁剪，通过 `build_profile=` 应用 [`web_build_profile.gdbuild`](./web_build_profile.gdbuild) Web 类级裁剪（剔除 335 个运行期零引用的 2D 游戏节点、骨骼/IK/动画状态机、3D 刚体/载具/GI/粒子、闲置高级控件及 WebGL2 端未使用的 `RenderingDevice` / `RD*` 绑定），并叠加 [依赖解析与内存优化补丁](./web-compiled-dependencies.patch)。在非编辑器构建中，`GDScriptCache::get_parser()` 仅提供浅层类声明与依赖视图并零拷贝复用已缓存的 `binary_tokens`，跳过 `.gdc` 依赖视图中有显式返回类型的顶层多行函数体（允许内部匿名函数，遇到 `await`、`class`、推断返回类型、嵌套类、单行函数或边界不明时走完整解析）；`GDScript::reload()` 对同类顶层函数体启用**逐函数流式编译**——首遍仅建类头与签名 AST，编译期在可复用 64 KiB Scratch Arena 中逐个恢复词法位置、解析、分析（含嵌套捕获 lambda 队列）并生成字节码后立即重置回收，随后在 `_static_init()` 前作用域释放全部解析器与常驻 `binary_tokens` 缓冲（保留哈希及按需回读）；同时将 `GDScriptParser::DataType::enum_values` 改为 4 字节懒分配写时拷贝包装、紧缩 `Node`/`ExpressionNode` 对齐布局、为 AST 节点启用渐进式（4→8→16→32→64 KiB）Bump Arena 块池、将仅调试器读取的 `GDScriptFunction::constant_map` / `stack_debug` 收进 `DEBUG_ENABLED`，并在 Web 链接阶段将 Emscripten 堆扩容设为固定 4 MiB 线性步长（`-sMEMORY_GROWTH_LINEAR_STEP=4194304`）以消除大堆 `+20%` 几何过量预留；渲染侧针对 `WEB_ENABLED` 在 `ShaderGLES3::_initialize_version()` 启用变体按需懒编译（跳过未绘制的默认变体预编译，消除 90+ 闲置 WebGL2 着色器与 ANGLE Metal 管线），修复 `RenderSceneBuffersGLES3::check_backbuffer()` 在 FBO 与附件已就绪后仍每帧触发同步 GPU 往返 `glCheckFramebufferStatus()` 的缺陷，并在单线程 Web 构建下关闭 `explicitSwapControl` 与 `-sOFFSCREEN_FRAMEBUFFER=1`（配合 `godot/project.godot` 的 `window/per_pixel_transparency/allowed.web=false` 与 `rendering/driver/depth_prepass/enable.web=false`），同时在 `WEB_ENABLED` 下对非覆写 `RenderTarget` 启用延迟深度/模板纹理分配（`TextureStorage::render_target_ensure_depth()` 仅在 3D 实际渲染或拷贝深度到该目标时再创建并挂载 `GL_DEPTH24_STENCIL8`，且 2D 清屏跳过无深度目标的深度/模板清除），消除纯 2D 视口（主 2D 画布与 UI `SubViewport`）约 `~5.2–6.2 MiB` 闲置深度显存、额外离屏 FBO、`preserveDrawingBuffer`、冗余不透明深度预通道与每帧全屏拷贝。

补丁还将语法节点类型中的方法签名副本限定在编辑器构建中，供代码补全使用。Web 导出保留编译后的方法参数、默认值和信号定义。下方浏览器回归会调用带默认参数的方法、连接并触发信号，并通过 `get_method_list()` 和 `get_signal_list()` 检查运行时签名。

读取二进制脚本时，词法缓冲区每项只保存编码和行号，共 8 字节。解析器读到该项时再还原完整词法单元，跳过已编译的函数体时无需构造其中的字面量。导出格式保持不变。浏览器回归覆盖大于 255 的标识符和常量索引、中文、`StringName`、`NodePath`、64 位整数、浮点值，以及裁剪后保留的全部核心能力（中文 `FontFile`/`FontVariation`、`TextEdit` 换行、RSA-2048 `Crypto`、`RegEx`、`WebSocketPeer`/`TLSOptions`、Ogg Vorbis、WebP `.ctex`、Zstd、`Geometry2D` 与 3D 物理）。

## 1. 模块裁剪配置

[`custom.py`](./custom.py) 定义实际启用的模块裁剪配置。Godot 4.7.2 通过 SCons 的 `profile=` 参数或源码根目录的 `custom.py` 读取配置，`custom_py=` 不会加载该文件（CI 与本地命令已统一改为 `profile=`）。

基于全仓 `godot/` 283 份运行期 `.gd` 脚本与 402 份 `.import` 资源的真实符号扫描：

| 类别 | 模块 / 选项 | 状态 | 依据 |
| --- | --- | --- | --- |
| 3D 与物理 | `disable_3d="no"`, `module_godot_physics_3d_enabled="yes"` | 保留 | 海岛/湖区 3D 体素世界与 `StaticBody3D`/`Area3D`/`CollisionShape3D` 拾取碰撞 |
| 兼容接口与几何 | `deprecated="yes"`, `builtin_clipper2`（默认启用） | 保留 | 兼容运行期脚本中 `Image.create()` 等既有调用及 `Geometry2D.intersect_polygons()` |
| 脚本与字体 | `module_gdscript_enabled="yes"`, `module_freetype_enabled="yes"`, `module_text_server_fb_enabled="yes"` | 保留 | 以轻量 fallback text server 替代约 `~10 MiB` 的 ICU/HarfBuzz `text_server_adv`，简中/英文/像素字体不受影响 |
| 鉴权与联机 | `module_mbedtls_enabled="yes"`, `module_websocket_enabled="yes"`, `module_regex_enabled="yes"` | 保留 | 海港 RSA-2048 `Crypto`/`CryptoKey` 身份签名、HTTPS/WSS 通信与 `WebSocketPeer` 中继 |
| 音频与纹理 | `module_ogg_enabled="yes"`, `module_vorbis_enabled="yes"`, `module_webp_enabled="yes"` | 保留 | 35 条零接缝 `.ogg` 自然音景循环，以及 Godot 4 `.ctex` 无损纹理所需的 WebP 解码器 |
| 顶层子系统与文本 | `disable_physics_2d="yes"`, `disable_navigation_2d/3d="yes"`, `disable_xr="yes"`, `brotli="no"`, `minizip="no"`, `text_server_adv`, `openxr`, `webxr`, `mobile_vr`, `navigation_2d/3d`, `csg`, `gridmap`, `godot_physics_2d`, `jolt_physics` | 裁剪 | 全仓 0 引用（寻路为自研 `IsleTileNav`，无 WOFF2/Brotli） |
| 多人/音视频/导入器 | `jsonrpc`, `enet`, `multiplayer`, `webrtc`, `upnp`, `theora`, `mp3`, `interactive_music`, `camera`, `noise`, `gltf`, `fbx`, `zip`, `msdfgen`, `visual_shader`, `objectdb_profiler` | 裁剪 | 全仓 0 引用（网关为自研 NDJSON；`.glb` 在导出期已转为 `.scn`；像素字无 MSDF） |
| 冗余图像/烘焙 | `astcenc`, `hdr`, `dds`, `ktx`, `tga`, `bmp`, `tinyexr`, `jpg`, `svg`, `basis_universal`, `bcdec`, `betsy`, `cvtt`, `etcpak`, `vhacd`, `xatlas_unwrap`, `meshoptimizer`, `lightmapper_rd`, `raycast` | 裁剪 | 运行期仅需 PNG/WebP `.ctex` 与内置着色器 |

> `lto` 不在 `custom.py` 中硬编码，而是由 CI 按平台显式传入（Web 开启 `lto=thin`，macOS 开启 `lto=full`，Windows MinGW-w64 交叉编译设为 `lto=none` 以规避跨平台 LTO 链接内存与兼容性问题）。

## 2. 通过 GitHub Actions 按需构建与发布

升级 Godot 版本或调整 `custom.py` 时，在 GitHub Actions 中手动触发 **Build Custom Godot Export Templates**（[`.github/workflows/build-custom-godot-templates.yml`](../../.github/workflows/build-custom-godot-templates.yml)）：

- `godot_version`：默认 `4.7.2-stable`
- `platforms`：`all`（默认）/ `web` / `desktop`
- `emsdk_version`：默认 `4.0.9`（Godot 4.7 Web 编译要求 Emscripten `4.0.0+`）

工作流完成后会自动发布/覆盖同仓库 Release `godot-templates-<godot_version>`（`prerelease: false`），包含：

- `web_nothreads_release.zip`（单线程 Web 模板，兼容 Godot 导出器，附官方 `37.68 MiB` WASM 体积对比）
- `macos_arm64_release.zip`（Apple Silicon 精简模板，含标准 `macos_template.app` 骨架）
- `macos_x86_64_release.zip`（Intel Mac 精简模板，含标准 `macos_template.app` 骨架）
- `windows_release_x86_64.exe`（Windows x86_64 精简模板）
- `templates-manifest.json`（各文件字节数、SHA-256 与 `custom.py` 指纹）

## 3. 本地 SCons 编译参考

桌面端在干净的 Godot `4.7.2-stable` 源码目录中先执行 `git apply --include='modules/gdscript/*' "$tools_dir/web-compiled-dependencies.patch"`，只复用脚本编译优化。Web 端应用完整补丁。两个平台应分别使用独立的源码目录。

本机发布构建优先使用与版本和架构匹配的本地模板，Web 放在 `.web-build-cache/local/4.7.2.stable/web_nothreads_release.zip`，Apple Silicon 放在 `.macos-build-cache/local/4.7.2.stable/macos_arm64_release.zip`。显式指定的模板地址、仓库和 `--official-template-only` 优先。替换本地文件后再次构建即可生效。构建日志会列出实际使用的模板。

先检出 `godotengine/godot` 对应 tag（如 `4.7.2-stable`），再执行：

```bash
# Web 单线程，在 Godot 4.7.2 源码根目录执行，使用 Emscripten 4.0.9
tools_dir="$(cd ../MaiValley/tools/godot_templates && pwd)"
git apply "$tools_dir/web-compiled-dependencies.patch"
scons platform=web target=template_release threads=no lto=thin \
  profile="$tools_dir/custom.py" \
  build_profile="$tools_dir/web_build_profile.gdbuild" -j"$(getconf _NPROCESSORS_ONLN)"

# 需要 Python Playwright、Godot 4.7.2 编辑器和 Chromium
python3 "$tools_dir/check_web_dependencies.py" --godot godot \
  --template bin/godot.web.template_release.wasm32.nothreads.zip --chromium /path/to/chromium

# macOS arm64 / x86_64
# 保留读屏以及 Metal、Vulkan 和 ANGLE 支持。先准备好 MoltenVK，再安装以下构建依赖。
python3 misc/scripts/install_accesskit.py
python3 misc/scripts/install_angle.py
scons platform=macos target=template_release arch=arm64 lto=full module_astcenc_enabled=yes \
  profile="$(pwd)/../MaiValley/tools/godot_templates/custom.py" -j"$(sysctl -n hw.ncpu)"
scons platform=macos target=template_release arch=x86_64 lto=full module_astcenc_enabled=yes \
  profile="$(pwd)/../MaiValley/tools/godot_templates/custom.py" -j"$(sysctl -n hw.ncpu)"
python3 "$tools_dir/check_web_dependencies.py" --godot godot \
  --macos-binary "bin/godot.macos.template_release.$(uname -m)"

# Windows x86_64（Linux MinGW-w64 POSIX 线程交叉编译）
scons platform=windows target=template_release arch=x86_64 use_mingw=yes lto=none \
  profile="$(pwd)/../MaiValley/tools/godot_templates/custom.py" -j"$(nproc)"
```

在 MaiValley 仓库运行 `python3 tools/build_web_pages.py --custom-template-url file:///绝对路径/web_nothreads_release.zip` 可使用本机模板。本机文件每次构建都会重读，远端模板仍按 URL 缓存。确认日志选用了预期模板，官方回退包不含补丁。

## 4. 桌面端发版与 `.pck` 轻量增量更新复用方式

- [`tools/build_desktop_release.py`](../build_desktop_release.py) 与 [`.github/workflows/release-desktop.yml`](../../.github/workflows/release-desktop.yml) 会自动调用 `resolve-template` 优先探测同仓库 `godot-templates-4.7.2-stable` 精简模板；若尚未构建该 Release，则自动无感回退至官方 Godot `4.7.2-stable` 模板。
- Windows 导出固定使用 `binary_format/embed_pck=false`，使可执行文件 `MaiValley.exe` 与资源包 `MaiValley.pck` 保持分离；同时产出跨平台独立资源包 `MaiValley-data-<version>.pck`（约 `~19 MiB`）并写入 `release-manifest.json` 的 `pck_only_update` 字段，供同引擎版本桌面玩家直接替换本地 `.pck` 完成增量更新。
