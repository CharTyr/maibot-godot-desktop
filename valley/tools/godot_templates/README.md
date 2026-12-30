# MaiValley 自定义精简 Godot 4.7.2 导出模板

本目录维护 MaiValley 专用的 Godot `4.7.2-stable` 裁剪编译配置 [`custom.py`](./custom.py)，用于显著缩减 Web WASM（对比官方 `37.68 MiB` 未压缩单线程模板）及 macOS / Windows 桌面端可执行文件体积，并完全通过同仓库 **GitHub Releases** 分发与复用（不依赖 Cloudflare R2）。

## 1. 模块审计与裁剪依据

基于全仓 `valley/godot/` 379 份 `.gd` 脚本与 402 份 `.import` 资源的真实符号扫描：

| 类别 | 模块 / 选项 | 状态 | 依据 |
| --- | --- | --- | --- |
| 3D 与物理 | `disable_3d="no"`, `module_godot_physics_3d_enabled="yes"` | 保留 | 海岛/湖区 3D 体素世界与 `StaticBody3D`/`Area3D`/`CollisionShape3D` 拾取碰撞 |
| 脚本与字体 | `module_gdscript_enabled="yes"`, `module_freetype_enabled="yes"`, `module_text_server_fb_enabled="yes"` | 保留 | 以轻量 fallback text server 替代约 `~10 MiB` 的 ICU/HarfBuzz `text_server_adv`，简中/英文/像素字体不受影响 |
| 鉴权与联机 | `module_mbedtls_enabled="yes"`, `module_websocket_enabled="yes"`, `module_regex_enabled="yes"` | 保留 | 海港 RSA-2048 `Crypto`/`CryptoKey` 身份签名、HTTPS/WSS 通信与 `WebSocketPeer` 中继 |
| 音频与纹理 | `module_ogg_enabled="yes"`, `module_vorbis_enabled="yes"`, `module_webp_enabled="yes"` | 保留 | 35 条零接缝 `.ogg` 自然音景循环，以及 Godot 4 `.ctex` 无损纹理所需的 WebP 解码器 |
| 文本/XR/导航/2D物理/Jolt | `text_server_adv`, `openxr`, `webxr`, `mobile_vr`, `navigation_2d/3d`, `csg`, `gridmap`, `godot_physics_2d`, `jolt_physics` | 裁剪 | 全仓 0 引用（寻路为自研 `IsleTileNav`） |
| 多人/音视频/导入器 | `jsonrpc`, `enet`, `multiplayer`, `webrtc`, `upnp`, `theora`, `minimp3`, `camera`, `noise`, `gltf`, `zip`, `msdfgen` | 裁剪 | 全仓 0 引用（网关为自研 NDJSON；`.glb` 在导出期已转为 `.scn`；像素字无 MSDF） |
| 冗余图像/烘焙 | `hdr`, `dds`, `ktx`, `tga`, `bmp`, `tinyexr`, `jpg`, `svg`, `basis_universal`, `bcdec`, `betsy`, `cvtt`, `etcpak`, `vhacd`, `xatlas_unwrap`, `meshoptimizer`, `lightmapper_rd`, `raycast` | 裁剪 | 运行期仅需 PNG/WebP `.ctex` 与内置着色器 |

> `lto` 不在 `custom.py` 中硬编码，而是由 CI 按平台显式传入（Web 与 macOS 开启 `lto=full`，Windows MinGW-w64 交叉编译设为 `lto=none` 以规避跨平台 LTO 链接内存与兼容性问题）。

## 2. 通过 GitHub Actions 按需构建与发布

升级 Godot 版本或调整 `custom.py` 时，在 GitHub Actions 中手动触发 **Build Custom Godot Export Templates**（[`.github/workflows/build-custom-godot-templates.yml`](../../../.github/workflows/build-custom-godot-templates.yml)）：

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

先检出 `godotengine/godot` 对应 tag（如 `4.7.2-stable`），再执行：

```bash
# Web 单线程（需先激活 Emscripten 4.0.0+）
scons platform=web target=template_release threads=no lto=full \
  custom_py="$(pwd)/../MaiValley/valley/tools/godot_templates/custom.py" -j"$(nproc)"

# macOS arm64 / x86_64
scons platform=macos target=template_release arch=arm64 lto=full \
  custom_py="$(pwd)/../MaiValley/valley/tools/godot_templates/custom.py" -j"$(sysctl -n hw.ncpu)"
scons platform=macos target=template_release arch=x86_64 lto=full \
  custom_py="$(pwd)/../MaiValley/valley/tools/godot_templates/custom.py" -j"$(sysctl -n hw.ncpu)"

# Windows x86_64（Linux MinGW-w64 POSIX 线程交叉编译）
scons platform=windows target=template_release arch=x86_64 use_mingw=yes lto=none \
  custom_py="$(pwd)/../MaiValley/valley/tools/godot_templates/custom.py" -j"$(nproc)"
```

## 4. 桌面端发版与 `.pck` 轻量增量更新复用方式

- [`valley/tools/build_desktop_release.py`](../build_desktop_release.py) 与 [`.github/workflows/release-desktop.yml`](../../../.github/workflows/release-desktop.yml) 会自动调用 `resolve-template` 优先探测同仓库 `godot-templates-4.7.2-stable` 精简模板；若尚未构建该 Release，则自动无感回退至官方 Godot `4.7.2-stable` 模板。
- Windows 导出固定使用 `binary_format/embed_pck=false`，使可执行文件 `MaiValley.exe` 与资源包 `MaiValley.pck` 保持分离；同时产出跨平台独立资源包 `MaiValley-data-<version>.pck`（约 `~19 MiB`）并写入 `release-manifest.json` 的 `pck_only_update` 字段，供同引擎版本桌面玩家直接替换本地 `.pck` 完成增量更新。
