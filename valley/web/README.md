# MaiValley 网页版（Godot 4.7.2 WebGL2 · Cloudflare Pages）

在 HTTPS 或本机回环地址上，用支持 Web Locks 的浏览器打开 3 槽选档台。选档可操作后，海湾或湖畔实景继续分阶段加载。同一浏览器配置、同一来源的三个槽共用一份存档目录，同时只能有一个页面打开游戏。换页前请在原页面保存并关闭，再在新页面点重试。

- **新建家园**：进度会同步至浏览器本地 `IndexedDB`。手动保存请等到「家园进度已保存」再关闭标签页；同步失败时请留在当前页面重试或导出存档。
- **玩自己的桌面存档**：在选档页点「导入存档」选择，或直接将桌面端导出的 `.mvsave.json` 存档包拖入浏览器窗口，角色外观、衣柜、自制 3D 家具蓝图与海港 RSA-2048 身份指纹 `fp_id` 均 100% 无损继承。
- **随时导出带走**：选档页或游戏内随时点「导出」下载 `.mvsave.json`，桌面端与网页端可双向流转。

## 本地一键构建

```bash
python3 valley/tools/build_web_pages.py
```

构建脚本会自动：
1. **定制精简模板自动优先发现 + 官方回退**：默认先以 `8s` 短超时探测定制精简 Web 导出模板（支持 `--custom-template-url`、`MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL` / `MAIVALLEY_CUSTOM_TEMPLATE_URL`，或 `--custom-template-repo` 默认 `Majowaveon/MaiValley` 的 `godot-templates-<godot_version>/web_nothreads_release.zip`）；若遇到 404/403/超时/校验失败或传入 `--official-template-only`，自动打印日志并无缝回退至 Godot `4.7.2-stable` 官方模板（HTTP 206 Range 仅拉取约 `~20 MiB` 的 Web 单线程导出模板到 `.web-build-cache/`），绝不阻断 Cloudflare Pages 或本地构建；
2. 临时生成单线程无 COOP/COEP 依赖的 Web 导出配置，构建完成后自动清理 `valley/godot/export_presets.cfg`；
3. **v3 确定性 gzip-9 预压缩载荷 + 流式解压**：默认对 `>= 1 MiB` 的 `index.wasm` 与 `index.pck` 执行确定性 `gzip` level 9 压缩（`mtime=0`，保证同字节输入生成 100% 一致指纹），消除 Cloudflare Pages 不对 `application/octet-stream` 自动压缩导致的约 `~59 MiB` 裸传问题，将首次下载量压缩至约 **`~25 MiB`**（`index.wasm` gzip-9 约 `~9.1 MiB`、`index.pck` gzip-9 约 `~16.5 MiB`）。压缩后 `<= 18 MiB` 时直接产出单文件 `chunks/<filename>.00.<sha12>.gzp`（刻意使用 `.gzp` 而非 `.gz`，避免静态服务误加双重 `Content-Encoding`）；超过 `18 MiB` 时自动切分为多片 `.gzp`（硬断言全目录单文件 `< 24 MiB`），同时支持 `--no-precompress` 回退未压缩 `.part` 分片；
4. 在 `shell.html` 中采用与游戏内 `IsleMillenniumTheme` 1:1 同源的千禧像素硬件加载台与 `.mvsave.json` 拖拽导入卡（由 `valley/tools/bake_brand_ui_assets.py` 从 `fusion-pixel-12px-zh_hans.ttf` 子集化内嵌 `MaiValleyPixel` WOFF1 像素字体、阶梯像素外壳、四色铭牌、散热格栅、方形像素 LED、下沉点阵液晶屏、原生 `<progress>` 分段格进度条及立体珊瑚机械键帽），通过浏览器原生 `DecompressionStream('gzip')` + 字节计数 `TransformStream` 完成零拷贝流式解压与解压总长度校验，直接构造 `Content-Type: application/wasm` 与精确 `Content-Length` 的 `Response` 喂给 `WebAssembly.instantiateStreaming()` 边下边解边编译，并等待 `main_valley_v3.gd` 首帧真正渲染完成（`window._mvNotifyFirstFrame()`）后再平滑揭开遮罩，全程零闪屏；
5. 生成 `maivalley-config.js` 与差异化 Cloudflare Pages `_headers`。

## 内容指纹预压缩分片、长期缓存与跨版本平滑切换

- **内容指纹命名（v3 清单，向后兼容 v1 / v2）**：每个载荷片按自身压缩字节的 SHA-256 前 12 位命名（`chunks/index.wasm.00.<sha12>.gzp`、`chunks/index.pck.00.<sha12>.gzp`），并在 `chunks-manifest.json`（v3）中记录 `encoding`（`"gzip"` 或 `"identity"`）、原始未压缩 `size` / `totalBytes`、传输总字节 `compressedBytes`、原始文件 `sha256` 及每片 `path` / `size` / `sha256`。仅更新游戏资源（`.pck`）而引擎（`.wasm`）不变时，`mtime=0` 确定性压缩确保 `.wasm` 的 `.gzp` 文件名与字节 100% 不变，浏览器直接命中 1 年本地长缓存；变更的 `.pck` 立即生成全新指纹名，避免新旧混读。
- **差异化 `_headers` 缓存**：
  - `/chunks/*` 与 `/chunks/*.gzp`：`Content-Type: application/octet-stream` + `Cache-Control: public, max-age=31536000, immutable`（确保 Cloudflare 原样下发预压缩字节流且支持 1 年不可变长缓存）；
  - 当使用 `--no-precompress` 输出未压缩 `.wasm` 分片时，额外为 `/chunks/index.wasm.*.part` 声明 `Content-Type: application/wasm`（配合 `! Content-Type` 避免重复头）；
  - `/`、`/index.html`、`/chunks-manifest.json`、`/maivalley-config.js` 及非指纹入口脚本/资源：`Cache-Control: no-cache, must-revalidate`（每次访问立即校验最新清单，再决定复用旧 WASM 载荷或拉取新 PCK 载荷）；`shell.html` 拉取 `chunks-manifest.json` 时同样显式携带 `cache: "no-cache"`。
- **保留上一版分片（Zero-Downtime Rollout）**：
  - 本地复用同一 `--out-dir` 增量构建时默认自动保留上一版清单引用的旧指纹分片，也可通过 `--retain-prev-chunks <prev_dir>` 显式指定上一版产物目录（传入 `--no-retain-prev-chunks` 可关闭）；
  - 仅保留「当前版 + 上一版」两代分片，并受 `--max-retained-chunks` 上限与全目录单文件 `< 24 MiB` 硬断言约束，下一次发版会自动淘汰更早世代，避免产物无限膨胀；
  - 若旧标签页跨越两代以上导致分片 404/410、压缩长度不匹配或流式解压长度校验失败，`shell.html` 会给出明确的中文提示并展示「重新加载」按钮；若极旧浏览器不支持 `DecompressionStream`，也会提示升级现代浏览器。

构建只替换空目录或带 `.maivalley-web-output` 标记的专用产物目录。旧版产物未带标记时，请用 `--out-dir` 选择新的空目录，可用 `--retain-prev-chunks` 指向旧产物。导出与尺寸检查通过后才替换原目录。

本地静态预览：

```bash
python3 -m http.server 8080 --directory valley/web-dist
# 浏览器打开 http://127.0.0.1:8080/
# 临时指定海港多人服务端或开启跨年全服饰选搭：
# http://127.0.0.1:8080/?harbor_url=https://your-harbor.workers.dev&free_wardrobe=1
```

## Cloudflare Pages 自动部署配置

| 配置项 | 值 |
| --- | --- |
| Build command | `python3 valley/tools/build_web_pages.py --install-godot-if-missing` |
| Build output directory | `valley/web-dist` |
| 环境变量 `MAIVALLEY_HARBOR_URL`（可选，兼容 `HARBOR_WORKER_URL`） | 海港 Workers 地址，如 `https://maivalley-harbor.xxx.workers.dev`（未配置时自动退回「海港 · 单人漫步」） |
| 环境变量 `MAIVALLEY_FREE_WARDROBE`（可选） | `1` 或 `true`，开启会话级全服饰选搭（不污染本地设置） |
| 环境变量 `GODOT_VERSION`（可选） | 默认 `4.7.2-stable` |
| 环境变量 `MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL` / `MAIVALLEY_CUSTOM_TEMPLATE_URL`（可选） | 自定义精简 `web_nothreads_release.zip` 直链（未设置时自动尝试 `MAIVALLEY_CUSTOM_TEMPLATE_REPO` 默认 `Majowaveon/MaiValley` 的 `godot-templates-<GODOT_VERSION>` Release，失败无缝回退官方模板） |
| 环境变量 `MAIVALLEY_OFFICIAL_TEMPLATE_ONLY`（可选） | `1` 或 `true`，强制跳过自定义模板探测、直接使用官方模板（等价于 `--official-template-only`） |

## 运行时 URL 参数覆盖

无需重新构建，也可直接通过链接参数覆盖单次会话配置：

- `?harbor_url=https://...`（或 `?harbor=https://...`）：优先于构建期 `MAIVALLEY_HARBOR_URL`；
- `?free_wardrobe=1`（或 `true`）：仅本次会话开启 120 服饰 + 9 染色 + 23 发型自由选搭，不改写本地 `audio_settings.json`；当构建期已开启 `MAIVALLEY_FREE_WARDROBE=1` 时，也可显式传 `?free_wardrobe=0`（或 `false`）在本次会话覆盖关闭。
