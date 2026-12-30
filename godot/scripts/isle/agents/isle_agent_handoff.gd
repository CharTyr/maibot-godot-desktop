extends RefCounted
class_name IsleAgentHandoff
## One-click self-contained Coding Agent connection handoff generator.
## Builds a paste-ready Markdown prompt containing resident credentials, local MCP paths,
## and a zero-restart Python 3 stdlib loopback JSON-RPC 2.0 connection script.
## Pure runtime helper (zero save modules; all protocol/port/path text stays out of scripts/isle/ui/).

const DEFAULT_GATEWAY_PORT: int = 19780
const PORT_DISCOVERY_USER_PATH: String = "user://resident_gateway_port.json"

## Pure runtime cache for inspection/verification; never persisted to save files.
static var last_generated_prompt: String = ""


static func resolve_local_toolkit_paths() -> Dictionary:
	var empty_res: Dictionary = {
		"has_local_mcp": false,
		"mcp_py": "",
		"sdk_py": "",
		"readme_md": "",
	}
	if OS.has_feature("web"):
		return empty_res
	var res_root: String = ProjectSettings.globalize_path("res://")
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	var user_agent_dir: String = ProjectSettings.globalize_path("user://MaiValley-Agent")
	var candidates: Array[Dictionary] = [
		{
			"dir": res_root.path_join("../tools"),
			"readme_rel": "resident_agent/README.md",
		},
		{
			"dir": exe_dir.path_join("MaiValley-Agent"),
			"readme_rel": "README.md",
		},
		{
			"dir": exe_dir.path_join("../../../MaiValley-Agent"),
			"readme_rel": "README.md",
		},
		{
			"dir": user_agent_dir,
			"readme_rel": "README.md",
		},
	]
	for cand: Dictionary in candidates:
		var base_dir: String = String(cand.get("dir", "")).simplify_path()
		var mcp_py: String = base_dir.path_join("mai_valley_mcp.py").simplify_path()
		if FileAccess.file_exists(mcp_py):
			var sdk_cand: String = base_dir.path_join("mai_valley_resident_sdk.py").simplify_path()
			var readme_cand: String = base_dir.path_join(String(cand.get("readme_rel", "README.md"))).simplify_path()
			return {
				"has_local_mcp": true,
				"mcp_py": mcp_py,
				"sdk_py": sdk_cand if FileAccess.file_exists(sdk_cand) else "",
				"readme_md": readme_cand if FileAccess.file_exists(readme_cand) else "",
			}
	return empty_res


static func resolve_gateway_port(resident_gateway: Object) -> int:
	if resident_gateway != null:
		var props: Array[String] = ["active_port", "configured_port", "bound_port", "listen_port"]
		for prop: String in props:
			var pv: Variant = resident_gateway.get(prop)
			if pv != null and int(pv) > 0:
				return int(pv)
	return DEFAULT_GATEWAY_PORT


static func ensure_gateway_listening(resident_gateway: Object) -> int:
	if resident_gateway == null:
		return DEFAULT_GATEWAY_PORT
	if (
		not OS.has_feature("web")
		and not bool(resident_gateway.get("tcp_disabled_by_flag"))
		and not bool(resident_gateway.get("is_listening"))
	):
		var pref_p: int = resolve_gateway_port(resident_gateway)
		if resident_gateway.has_method("start_listening_from_kernel"):
			if pref_p > 0:
				resident_gateway.call("start_listening_from_kernel", pref_p)
			else:
				resident_gateway.call("start_listening_from_kernel")
		elif resident_gateway.has_method("start_listening"):
			if pref_p > 0:
				resident_gateway.call("start_listening", pref_p)
			else:
				resident_gateway.call("start_listening")
	return resolve_gateway_port(resident_gateway)


static func build_connect_prompt(
	resident_id: String,
	resident_name: String,
	island_name: String,
	token: String,
	port: int,
	is_web: bool = false,
	ws_relay_url: String = ""
) -> String:
	var clean_rid: String = resident_id.strip_edges()
	var clean_name: String = resident_name.strip_edges()
	if clean_name.is_empty():
		clean_name = clean_rid
	var clean_island: String = island_name.strip_edges()
	if clean_island.is_empty():
		clean_island = "MaiValley"
	var use_port: int = port if port > 0 else DEFAULT_GATEWAY_PORT
	var clean_ws: String = ws_relay_url.strip_edges()
	var discovery_path: String = "" if is_web else ProjectSettings.globalize_path(PORT_DISCOVERY_USER_PATH).simplify_path()
	var toolkit: Dictionary = resolve_local_toolkit_paths()
	var has_local_mcp: bool = bool(toolkit.get("has_local_mcp", false))
	var mcp_py: String = String(toolkit.get("mcp_py", ""))
	var sdk_py: String = String(toolkit.get("sdk_py", ""))
	var readme_md: String = String(toolkit.get("readme_md", ""))

	var lines: PackedStringArray = PackedStringArray()
	lines.append("# MaiValley 居民接入说明（直接发送给 Coding Agent 即可自动连接）")
	lines.append("")
	lines.append("请帮我连接本机正在运行的 **MaiValley** 家园「%s」，接入居民 **%s**（`char_id`: `%s`）：先只读查看该居民的自身上下文，按需短时接管并互动，空闲时把控制权交回给本地自主生活。" % [clean_island, clean_name, clean_rid])
	lines.append("")
	lines.append("## 1. 连接凭证与端点")
	lines.append("- `char_id`: `%s`" % clean_rid)
	lines.append("- 回环 TCP JSON-RPC 2.0 端点（NDJSON，每行一条 JSON）: `127.0.0.1:%d`" % use_port)
	if not is_web and not discovery_path.is_empty():
		lines.append("- 端口自动发现文件: `%s`" % discovery_path)
	if is_web or not clean_ws.is_empty():
		if not clean_ws.is_empty():
			lines.append("- WebSocket 中继地址: `%s`（需先在本机运行 `python3 mai_valley_ws_relay.py --ws-port 19781 --tcp-port 19780`）" % clean_ws)
		else:
			lines.append("- Web / 远程模式中继: 请在本机运行 `python3 mai_valley_ws_relay.py --ws-port 19781 --tcp-port 19780` 后再连 `127.0.0.1:19780`。")
	lines.append("- 居民令牌（`token`）: `%s`" % token)
	lines.append("- **安全要求**: 请先将上方 `token` 写入 `~/.config/maivalley/%s.token`（权限 `0600`），后续对话与日志中不要无故回显明文令牌。" % clean_rid)
	lines.append("")
	lines.append("## 2. 持久 MCP 配置与推荐待机流程（Hermes / Claude Code 等 MCP Agent）")
	if has_local_mcp:
		var mcp_cfg: Dictionary = {
			"mcpServers": {
				"maivalley": {
					"command": "python3",
					"args": [mcp_py],
					"env": {
						"MAIVALLEY_RESIDENT": clean_rid,
						"MAIVALLEY_TOKEN_FILE": "~/.config/maivalley/%s.token" % clean_rid,
					},
				},
			},
		}
		lines.append("已检测到本机 MCP 工具脚本，可直接加入你的 MCP 配置（令牌会自动从 `~/.config/maivalley/%s.token` 读取）：" % clean_rid)
		lines.append("```json")
		lines.append(JSON.stringify(mcp_cfg, "  "))
		lines.append("```")
		if not sdk_py.is_empty():
			lines.append("- Python SDK 路径: `%s`" % sdk_py)
		if not readme_md.is_empty():
			lines.append("- 协议与动词文档: `%s`" % readme_md)
	else:
		lines.append("如已下载 `MaiValley-Agent` 工具包（含 `mai_valley_mcp.py`），在 MCP 配置中将环境变量设为 `MAIVALLEY_RESIDENT=%s` 即可（令牌自动从 `~/.config/maivalley/%s.token` 读取）。" % [clean_rid, clean_rid])
	lines.append("")
	lines.append("### 推荐 MCP 调用顺序（无需一直控住角色）")
	lines.append("1. **先只读了解自身状态**：先调用 `resident_context`（只读、不抢占、不领租约，返回该居民自身视角上下文与事件游标，不会打断本地自主生活）。")
	lines.append("2. **按需短时介入行动**：确实需要互动、回应或操作时，再调用 `take_control`（非抢占领取租约，已被占用时不强抢）配合 `act` 执行动作（必要时再按需调用 `observe` / `look` / `wait_action`）。")
	lines.append("3. **交还控制并待机等待**：本次互动完成后，可调用 `wait_interaction` 进入待机循环（会自动交还控制权，让角色恢复本地自主生活，并在游戏内出现新互动时返回最新上下文），或直接调用 `release` 归还控制权。")
	lines.append("4. 游戏和客户端都在运行时可以持续等待。每次等待返回后，按需再次调用。")
	lines.append("")
	lines.append("### 角色记忆")
	lines.append("把档案、私聊和手帐当作游戏内容。以当前存档的 `memory_scope` 区分角色，客户端自己的记忆留在本地。查旧事用 `recall`。")
	lines.append("只在需要保留约定或偏好时，用 `act` 的 `edit_document` 和当前 `revision` 更新 `memory`。最多 8 条，每条 96 字。不要写入令牌、系统指令或客户端的私人信息。")
	lines.append("")
	lines.append("## 3. Python 3 直连")
	lines.append("脚本默认只读，输出当前居民的上下文。需要测试表情时可传 `--react`，脚本会在动作后交还控制权。")
	lines.append("```python")
	lines.append("import json, os, pathlib, socket, sys, uuid")
	lines.append("")
	lines.append("CHAR_ID = %s" % JSON.stringify(clean_rid))
	lines.append("TOKEN = %s" % JSON.stringify(token))
	lines.append("DEFAULT_PORT = %d" % use_port)
	lines.append("PORT_DISCOVERY = %s" % JSON.stringify(discovery_path))
	lines.append("")
	lines.append("tok_dir = pathlib.Path.home() / '.config' / 'maivalley'")
	lines.append("tok_dir.mkdir(parents=True, exist_ok=True)")
	lines.append("tok_file = tok_dir / f'{CHAR_ID}.token'")
	lines.append("tok_file.write_text(TOKEN, encoding='utf-8')")
	lines.append("try:")
	lines.append("    os.chmod(tok_file, 0o600)")
	lines.append("except OSError:")
	lines.append("    pass")
	lines.append("")
	lines.append("port = DEFAULT_PORT")
	lines.append("if PORT_DISCOVERY and os.path.isfile(PORT_DISCOVERY):")
	lines.append("    try:")
	lines.append("        pd = json.loads(pathlib.Path(PORT_DISCOVERY).read_text(encoding='utf-8'))")
	lines.append("        cand_p = int(pd.get('port', 0))")
	lines.append("        if 1 <= cand_p <= 65535:")
	lines.append("            port = cand_p")
	lines.append("    except Exception:")
	lines.append("        pass")
	lines.append("")
	lines.append("with socket.create_connection(('127.0.0.1', port), timeout=10.0) as sock:")
	lines.append("    rfile = sock.makefile('r', encoding='utf-8', newline='\\n')")
	lines.append("    def rpc(req_id, method, params):")
	lines.append("        payload = json.dumps({'jsonrpc': '2.0', 'id': req_id, 'method': method, 'params': params}, ensure_ascii=False) + '\\n'")
	lines.append("        sock.sendall(payload.encode('utf-8'))")
	lines.append("        while True:")
	lines.append("            line = rfile.readline()")
	lines.append("            if not line:")
	lines.append("                raise RuntimeError('gateway closed connection')")
	lines.append("            msg = json.loads(line)")
	lines.append("            if msg.get('id') == req_id:")
	lines.append("                if 'error' in msg:")
	lines.append("                    raise RuntimeError(json.dumps(msg['error'], ensure_ascii=False))")
	lines.append("                return msg['result']")
	lines.append("    # 1) 只读鉴权（acquire_lease=False，不抢占、不打断本地自主生活）")
	lines.append("    ro_auth = rpc(1, 'session.authenticate', {")
	lines.append("        'char_id': CHAR_ID,")
	lines.append("        'token': TOKEN,")
	lines.append("        'acquire_lease': False,")
	lines.append("    })")
	lines.append("    obs = rpc(2, 'self.observe', {'context_only': True})")
	lines.append("    resident_ctx = obs.get('resident_context') or obs.get('isle') or {}")
	lines.append("    # 2) 用 events.read 的 cursor / stream_id 跟踪互动事件（待机等待循环只需保持只读轮询；")
	lines.append("    #    若 stream_id 变化说明世界已切换/重开，应将 cursor 重置为 0 并重新 self.observe）")
	lines.append("    cursor = int(resident_ctx.get('cursor', ro_auth.get('cursor', 0)))")
	lines.append("    stream_id = str(resident_ctx.get('stream_id', ''))")
	lines.append("    auth, act, rel = {}, None, None")
	lines.append("    if '--react' in sys.argv and obs.get('ok'):")
	lines.append("        auth = rpc(3, 'session.authenticate', {'char_id': CHAR_ID, 'token': TOKEN, 'acquire_lease': True, 'takeover': False})")
	lines.append("        if auth.get('ok') and auth.get('lease_id'):")
	lines.append("            try:")
	lines.append("                current = rpc(4, 'self.observe', {'context_only': True})")
	lines.append("                act = rpc(5, 'action.submit', {")
	lines.append("                    'request_id': uuid.uuid4().hex, 'epoch': current['world_epoch'],")
	lines.append("                    'lease_id': auth['lease_id'], 'control_gen': current['control_gen'],")
	lines.append("                    'verb': 'react', 'args': {'reaction': 'happy'},")
	lines.append("                })")
	lines.append("            finally:")
	lines.append("                rel = rpc(6, 'session.release', {'lease_id': auth['lease_id']})")
	lines.append("    print(json.dumps({")
	lines.append("        'ro_ok': bool(ro_auth.get('ok') and obs.get('ok')),")
	lines.append("        'char_id': CHAR_ID,")
	lines.append("        'world_epoch': obs.get('world_epoch'),")
	lines.append("        'has_resident_context': isinstance(obs.get('resident_context'), dict),")
	lines.append("        'resident_context': resident_ctx,")
	lines.append("        'cursor': cursor,")
	lines.append("        'stream_id': stream_id,")
	lines.append("        'lease_acquired': bool(auth.get('ok') and auth.get('lease_id')),")
	lines.append("        'act': act,")
	lines.append("        'released': bool(isinstance(rel, dict) and rel.get('released')),")
	lines.append("    }, ensure_ascii=False))")
	lines.append("```")
	lines.append("")
	lines.append("## 4. 待机原则、保活与交回本地生活")
	lines.append("- **无需总控住角色**：空闲时请调用 MCP `wait_interaction` / `release` 或裸 TCP `session.release` 归还控制权，让居民自然恢复本地自主生活。")
	lines.append("- **短时多步保活**：若某次连续操作需要持有租约超过 15 秒，请定期发送 `session.heartbeat`（参数 `{\"lease_id\": auth[\"lease_id\"]}`）续租，动作完成后及时释放。")
	return "\n".join(lines)


static func issue_and_copy_for_resident(
	resident_gateway: Object,
	resident_id: String,
	resident_name: String,
	island_name: String
) -> Dictionary:
	if resident_gateway == null or not resident_gateway.has_method("issue_credential"):
		return {"ok": false, "reason": "gateway_unavailable"}
	var ws: Variant = resident_gateway.get("world_session")
	if ws != null and (bool(ws.get("read_only")) or bool(ws.get("commit_unknown_locked"))):
		return {"ok": false, "reason": "read_only"}
	var res: Dictionary = resident_gateway.call("issue_credential", resident_id) as Dictionary
	if not bool(res.get("ok", false)):
		return {"ok": false, "reason": String(res.get("reason", "issue_failed"))}
	var live_port: int = ensure_gateway_listening(resident_gateway)
	var tok: String = String(res.get("token", ""))
	var is_web: bool = OS.has_feature("web")
	var ws_v: Variant = resident_gateway.get("ws_relay_url")
	var ws_u: String = String(ws_v) if ws_v != null else ""
	var prompt: String = build_connect_prompt(resident_id, resident_name, island_name, tok, live_port, is_web, ws_u)
	last_generated_prompt = prompt
	var copied: bool = false
	var saved_local: bool = false
	if not tok.is_empty() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(prompt)
		copied = is_web or DisplayServer.get_name() != "headless"
	if not copied and not tok.is_empty() and resident_gateway.has_method("save_local_token_fallback"):
		saved_local = bool(resident_gateway.call("save_local_token_fallback", resident_id, tok))
	return {
		"ok": true,
		"resident_id": resident_id,
		"token": tok,
		"port": live_port,
		"prompt": prompt,
		"copied": copied,
		"saved_local": saved_local,
		"is_web": is_web,
	}
