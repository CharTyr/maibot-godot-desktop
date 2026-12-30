# MaiValley 伴随桥接（MaiBot 1.x 插件与 MCP 配置说明）

本目录提供 MaiBot 与正式版 MaiValley（`valley/godot`）联动执行家园行动、读取实时生活实况与接收被动经历事件的配套实现。

> **为什么需要桥接？**
> MaiBot 原生 Remote Desktop Pet WebSocket 协议仅承载聊天、思考态、点击与桌面感知指令，并不向游戏下发自定义游戏动作事件；同时游戏端严禁把聊天自然语言文本直接当作任意命令执行。
> 因此，所有只读查询与岛上行动统一通过 MaiValley 原生 `IsleResidentGateway`（本机回环 NDJSON JSON-RPC 2.0，按居民身份签发独立令牌）以结构化工具执行。

## 安全与自主生活边界

1. **聊天与只读感知绝不占用居民租约**：`maivalley_status`、`maivalley_harvest` 以及 `MAIVALLEY_COMPANION_MODE=1` 下的 MCP `observe`/`shop` 均使用 `session.authenticate(acquire_lease=false, client_kind="maibot_companion")`，不会触发 `lease_acquired`，不会暂停主角 `hero_life` 或搭档自主生活，也不会与其他 Agent 冲突。
2. **行动需显式授权且短时介入**：所有行动工具均使用 `acquire_lease=true, takeover=false, client_kind="maibot_companion", lease_ttl_ms<=15000`；游戏内默认关闭「允许 MaiBot 执行岛上行动」，需在 **掌机 → 系统设置 → 麦麦接入** 开启后方可执行，并在完成后立即 `session.release`，交还本地自主生活继续执行动作。
3. **尊重玩家与他方 Agent**：若玩家正在操作（`player_priority_active`）或另一位居民 Agent 正持有租约（`lease_held`），桥接会如实回报而非强行抢占；在游戏内关闭授权会立即吊销正在进行的伴随租约。

---

## 方式 A：作为 MaiBot 1.x 扩展插件安装（推荐）

1. 在游戏中打开 **掌机 → 系统设置**：
   - 在「麦麦接入 → 伴侣令牌」为选定的绑定居民（支持主角 `clover`、搭档或任意已创建的常驻居民；切换绑定居民自动隔离聊天记录并即时撤销旧居民的桌面读屏/应用授权）签发伴侣专用令牌（`mvc_...`，严格受「麦麦接入」页签的实况/行动授权开关约束，不会覆盖「常规」页签的独立 Agent `mvr_...` 令牌；亦可随时点右侧「吊销」单独撤回）。图形界面会复制令牌，请将它保存到 `~/.config/maivalley/<cid>.companion.token`（默认 `clover.companion.token`，权限建议 `600`）；若无剪贴板，游戏会自动写入 `issued_companion_token_<cid>.txt` 并由插件优先发现。
   - 在「麦麦接入」页签登录 MaiBot WebUI、选择运行中的 Bot 并连接；按需开启「允许 MaiBot 执行岛上行动」。
2. 将本目录 `maivalley_companion/` 复制到 MaiBot 宿主的 `plugins/maivalley_companion/`。
3. 复制 `config.example.toml` 为 `plugins/maivalley_companion/config.toml` 并配置 `token_file`（或设置环境变量 `MAIVALLEY_TOKEN_FILE`）。
4. 插件默认只接受 `internal:private:owner` 的工具请求。若宿主使用不同的桌宠私聊身份，将 `tool_stream` 改为对应的 `平台:private:用户ID`。主动分享需另行开启 `proactive.enabled` 并填写 `proactive.target_stream`。MCP 模式的会话访问范围由宿主配置。
5. 重载或启动 MaiBot 后，主脑可以调用下列工具。
   - `maivalley_status`（只读，免租约）：查询当前位置、正在做什么、余额与近期经历。
   - `maivalley_harvest`（只读，免租约）：查看口袋收获、花草作物与近期收获记录。
   - `maivalley_go_fishing`（短时介入）：前往水边并甩竿钓鱼。
   - `maivalley_go_home_rest`（短时介入）：回家小憩、睡觉或起床活动。
   - `maivalley_visit_partner`（短时介入）：去找岛上搭档打招呼或当面说话。
   - `maivalley_do_activity`（短时介入）：执行安全白名单日常活动（`read`/`sit`/`stroll`/`view`/`shop`/`rest`/`sleep`）。
   - `maivalley_cancel_action`（延迟展开）：按 `action_id` 取消活动。

---

## 方式 B：接入 MaiBot 原生 MCP 服务（`MAIVALLEY_COMPANION_MODE=1`）

若已在 MaiBot WebUI 启用内置 MCP 客户端，可直接复用仓库中的 [`valley/tools/mai_valley_mcp.py`](../../mai_valley_mcp.py)，并设置 `MAIVALLEY_COMPANION_MODE=1` 开启伴随短时介入模式（只读不占租约、行动用完即放）：

```json
{
  "name": "maivalley-companion",
  "transport": "stdio",
  "command": "python3",
  "args": ["/path/to/MaiValley/valley/tools/mai_valley_mcp.py"],
  "env": {
    "MAIVALLEY_RESIDENT": "clover",
    "MAIVALLEY_COMPANION_MODE": "1",
    "MAIVALLEY_TOKEN_FILE": "~/.config/maivalley/clover.token"
  }
}
```

## 单元测试

```bash
python3 -m unittest discover -s valley/tools/maibot_plugin/maivalley_companion/tests -v
```

当前覆盖 7 项契约与隔离单测（只读免租约、行动权限门禁与短租约释放、交接后 `control_gen` 绑定、三路配置合并与伴侣令牌自动发现）。
