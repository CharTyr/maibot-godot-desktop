# MaiValley 自定义精简 Godot 4.7.2 导出模板

Web 单线程模板基于 Godot `4.7.2-stable`，使用 `profile=` 加载 [模块配置](./custom.py)，用 `build_profile=` 加载 [Web 类配置](./web_build_profile.gdbuild)，再应用 [引擎补丁](./web-compiled-dependencies.patch)。桌面构建只应用补丁的 GDScript 部分。

### Web 内存与加载

- **指令存储**。单线程 Web 发布版将尚未运行的函数指令按 16 位存放。每个指令字保留低 14 位和地址类型的 2 位。只要有一个字无法完整还原，整个函数就沿用 32 位。少于 32 个字的函数也保持原样。首次调用时恢复可写的 32 位指令并释放压缩副本，后续调用沿用原解释器和动态运算缓存。
- **脚本加载**。二进制脚本格式保持不变。读取时复用每个词法单元自带的行号，用按索引访问的列号表标记逻辑行首，校验两张原始表的对应关系。关键字和标点的名称在同一个脚本解析器内复用。依赖分析只读取需要的声明，符合条件的函数逐个解析、编译并释放语法树，协程和无法判断边界的函数仍完整解析。WASM 线性内存按 4 MiB 扩展。
- **WebGL2**。着色器变体按绘制需求编译。程序链接成功后立即分离并删除顶点和片元着色器对象，保留已链接的绘制程序。单线程构建直接使用不透明画布，关闭多余的离屏拷贝和深度预通道，复用已验证的帧缓冲，纯 2D 视口延迟分配深度纹理。

### 验证

运行下方的 `check_web_dependencies.py` 检查真实导出包的脚本、超长分支、动态运算缓存、闭包、协程、反射、信号、字体排版和 WebGL2 对象释放。使用同一版本的资源包、浏览器、窗口和世界种子对照两版模板。

```bash
python3 tools/benchmark_web.py --dist web-dist --runs 1 --title-only
python3 tools/benchmark_web.py --dist web-dist --runs 1 --profile --minute --seed 20261223
```

macOS 的 `sustained.resources` 在每段移镜结束时读取一次渲染进程的物理占用，报告 34 个样本的中位数和 P95。生命周期峰值包含启动阶段。WASM 容量、进程 RSS 和独立 GPU 进程 RSS 分列记录，不能累加。MiB 换算为十进制 MB 时乘以 1.048576。

## 1. 模块裁剪配置

[`custom.py`](./custom.py) 定义实际启用的模块裁剪配置。Godot 4.7.2 通过 SCons 的 `profile=` 参数或源码根目录的 `custom.py` 读取配置，`custom_py=` 不会加载该文件（CI 与本地命令已统一改为 `profile=`）。

基于全仓 `godot/` 308 份运行期 `.gd` 脚本与 402 份 `.import` 资源的真实符号扫描：

| 类别 | 模块 / 选项 | 状态 | 依据 |
| --- | --- | --- | --- |
| 3D 与物理 | `disable_3d="no"`, `module_godot_physics_3d_enabled="yes"` | 保留 | 海岛/湖区 3D 体素世界与 `StaticBody3D`/`Area3D`/`CollisionShape3D` 拾取碰撞 |
| 兼容接口与几何 | `deprecated="yes"`, `builtin_clipper2`（默认启用） | 保留 | 兼容运行期脚本中 `Image.create()` 等既有调用及 `Geometry2D.intersect_polygons()` |
| 脚本与字体 | `module_gdscript_enabled="yes"`, `module_freetype_enabled="yes"`, `module_text_server_adv_enabled="yes"` | 保留 | 保留 ICU/HarfBuzz 排版，维持中文、拉丁字母和数字混排时的字距 |
| 鉴权与联机 | `module_mbedtls_enabled="yes"`, `module_websocket_enabled="yes"`, `module_regex_enabled="yes"` | 保留 | 海港 RSA-2048 `Crypto`/`CryptoKey` 身份签名、HTTPS/WSS 通信与 `WebSocketPeer` 中继 |
| 音频与纹理 | `module_ogg_enabled="yes"`, `module_vorbis_enabled="yes"`, `module_webp_enabled="yes"` | 保留 | 35 条零接缝 `.ogg` 自然音景循环，以及 Godot 4 `.ctex` 无损纹理所需的 WebP 解码器 |
| 顶层子系统与文本 | `disable_physics_2d="yes"`, `disable_navigation_2d/3d="yes"`, `disable_xr="yes"`, `brotli="no"`, `minizip="no"`, `text_server_fb`, `openxr`, `webxr`, `mobile_vr`, `navigation_2d/3d`, `csg`, `gridmap`, `godot_physics_2d`, `jolt_physics` | 裁剪 | 全仓 0 引用（寻路为自研 `IsleTileNav`，无 WOFF2/Brotli） |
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
