# MaiValley 网页版（Godot 4.7.2 WebGL2 · Cloudflare Pages）

打开浏览器即可进入 3D 海湾/湖畔实景上的 3 槽选档台：

- **新建家园**：进度自动保存在浏览器本地 `IndexedDB`（切后台、关闭标签页及关键落盘后立即同步，防止丢档）。
- **玩自己的桌面存档**：在选档页点「导入存档」选择，或直接将桌面端导出的 `.mvsave.json` 存档包拖入浏览器窗口，角色外观、衣柜、自制 3D 家具蓝图与海港 RSA-2048 身份指纹 `fp_id` 均 100% 无损继承。
- **随时导出带走**：选档页或游戏内随时点「导出」下载 `.mvsave.json`，桌面端与网页端可双向流转。

## 本地一键构建

```bash
python3 valley/tools/build_web_pages.py
```

构建脚本会自动：
1. 通过 HTTP 206 Range 仅从 Godot `4.7.2-stable` 官方导出模板包中提取约 `~20 MiB` 的 Web 单线程导出模板（`web_nothreads_release.zip` + `web_nothreads_debug.zip` + `version.txt`）到 `.web-build-cache/`；
2. 临时生成单线程无 COOP/COEP 依赖的 Web 导出配置，构建完成后自动清理 `valley/godot/export_presets.cfg`；
3. 将 `valley/web-dist/` 中大于 `20 MiB` 的 `index.wasm` / `index.pck` 切分为 `18 MiB` 的 `.part00` / `.part01` ... 并写入 `chunks-manifest.json`（硬断言所有文件 `< 24 MiB`，满足 Cloudflare Pages `25 MiB` 单文件上限），由 `shell.html` 在浏览器侧通过 `ReadableStream` 透明流式重组；
4. 生成 `maivalley-config.js` 与 Cloudflare Pages `_headers`。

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

## 运行时 URL 参数覆盖

无需重新构建，也可直接通过链接参数覆盖单次会话配置：

- `?harbor_url=https://...`（或 `?harbor=https://...`）：优先于构建期 `MAIVALLEY_HARBOR_URL`；
- `?free_wardrobe=1`（或 `true`）：仅本次会话开启 120 服饰 + 9 染色 + 23 发型自由选搭，不改写本地 `audio_settings.json`；当构建期已开启 `MAIVALLEY_FREE_WARDROBE=1` 时，也可显式传 `?free_wardrobe=0`（或 `false`）在本次会话覆盖关闭。
