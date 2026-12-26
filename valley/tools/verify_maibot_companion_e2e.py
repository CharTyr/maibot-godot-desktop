#!/usr/bin/env python3
"""End-to-end local verification for MaiValley MaiBot Companion (Stages 1-3).

Runs strictly on 127.0.0.1 loopback with:
1. Pure-stdlib mock MaiBot Host HTTP + Remote Desktop Pet WebSocket v1 server:
   - Verifies real GET /api/webui/auth/check, POST /api/webui/auth/verify (Cookie), GET /api/host/bots
   - Verifies real WS /api/host/bots/{id}/proxy/api/webui/desktop-pet/remote/ws with Cookie header
   - Verifies v1 hello/ready handshake, history sync, ping/pong, POST /chat/{request_id} with
     X-Desktop-Pet-Connection & [山谷实况] island facts, thinking/reply + ack, clicked,
     capture_screen & applications denied->authorized(synthetic)->revoked, drop reconnect & 4001 expiry.
2. Real headless Godot IsleKernel + live IsleResidentGateway TCP server:
   - Exercises MaiValleyCompanionBridge (read-only zero-lease, permission gate, short-lived actions
     go_fishing / go_home_rest / visit_partner / do_activity, other-Agent lease_held respect, revocation)
   - Exercises mai_valley_mcp.py in MAIVALLEY_COMPANION_MODE=1 over real stdio JSON-RPC.

NEVER touches external networks, external accounts, real user saves, real screen, or real apps.
"""

from __future__ import annotations

import base64
import hashlib
import json
import os
import select
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parents[2]
GODOT_PROJECT = REPO_ROOT / "valley" / "godot"
TOOLS_DIR = REPO_ROOT / "valley" / "tools"
sys.path.insert(0, str(TOOLS_DIR))
sys.path.insert(0, str(TOOLS_DIR / "maibot_plugin"))

from mai_valley_resident_sdk import MaiValleyResidentClient  # noqa: E402
from maivalley_companion.bridge import BridgeConfig, MaiValleyCompanionBridge  # noqa: E402

BOT_ID = "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4"
SESSION_COOKIE = "maibot_host_session_mock=tok_mock_session_12345"
WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def _find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _find_godot_bin() -> str:
    env_b = os.environ.get("GODOT_BIN", "").strip()
    if env_b and Path(env_b).is_file():
        return env_b
    mac_b = "/Applications/Godot.app/Contents/MacOS/Godot"
    if Path(mac_b).is_file():
        return mac_b
    return "godot"


def _ws_encode_frame(opcode: int, payload: bytes) -> bytes:
    header = bytearray([0x80 | (opcode & 0x0F)])
    n = len(payload)
    if n < 126:
        header.append(n)
    elif n < 65536:
        header.append(126)
        header.extend(struct.pack("!H", n))
    else:
        header.append(127)
        header.extend(struct.pack("!Q", n))
    return bytes(header) + payload


def _ws_read_frame(sock: socket.socket, timeout_s: float = 0.2) -> Optional[Tuple[int, bytes]]:
    sock.settimeout(timeout_s)
    try:
        hdr = sock.recv(2)
    except socket.timeout:
        return None
    if len(hdr) < 2:
        return (8, b"")
    b0, b1 = hdr[0], hdr[1]
    opcode = b0 & 0x0F
    masked = (b1 & 0x80) != 0
    length = b1 & 0x7F
    sock.settimeout(2.0)
    if length == 126:
        length = struct.unpack("!H", _recv_exact(sock, 2))[0]
    elif length == 127:
        length = struct.unpack("!Q", _recv_exact(sock, 8))[0]
    mask_key = _recv_exact(sock, 4) if masked else b""
    data = bytearray(_recv_exact(sock, length))
    if masked:
        for i in range(length):
            data[i] ^= mask_key[i % 4]
    return (opcode, bytes(data))


def _recv_exact(sock: socket.socket, n: int) -> bytes:
    out = bytearray()
    while len(out) < n:
        chunk = sock.recv(n - len(out))
        if not chunk:
            raise ConnectionError("EOF")
        out.extend(chunk)
    return bytes(out)


class MockMaiBotHostServer:
    """Minimal RFC 6455 + HTTP/1.1 mock of MaiBot Host + Remote Desktop Pet v1 protocol."""

    def __init__(self) -> None:
        self.port = _find_free_port()
        self._srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self._srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self._srv.bind(("127.0.0.1", self.port))
        self._srv.listen(16)
        self._srv.settimeout(0.2)
        self._stop = threading.Event()
        self._lock = threading.Lock()

        self.active_ws: Optional[socket.socket] = None
        self.active_conn_id: str = ""
        self.ws_connect_count: int = 0
        self.hello_capabilities: List[bool] = []
        self.received_clicks: int = 0
        self.received_chats: List[Dict[str, Any]] = []
        self.acks: Dict[str, Dict[str, Any]] = {}
        self.ack_events: Dict[str, threading.Event] = {}
        self.probe_phase: int = 0  # 0=unauth probe, 1=auth probe, 2=revoked probe

        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def close(self) -> None:
        self._stop.set()
        with self._lock:
            if self.active_ws is not None:
                try:
                    self.active_ws.close()
                except OSError:
                    pass
        try:
            self._srv.close()
        except OSError:
            pass
        self._thread.join(timeout=2.0)

    def send_ws_json(self, obj: Dict[str, Any]) -> None:
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        with self._lock:
            ws = self.active_ws
            if ws is not None:
                ws.sendall(_ws_encode_frame(1, data))

    def send_command(self, cmd_id: str, cmd_type: str, **extra: Any) -> Dict[str, Any]:
        ev = threading.Event()
        with self._lock:
            self.ack_events[cmd_id] = ev
        payload = {"id": cmd_id, "type": cmd_type, **extra}
        self.send_ws_json(payload)
        ev.wait(timeout=3.0)
        return self.acks.get(cmd_id, {})

    def force_drop_ws(self) -> None:
        with self._lock:
            if self.active_ws is not None:
                try:
                    self.active_ws.close()
                except OSError:
                    pass
                self.active_ws = None

    def close_ws_with_code(self, code: int, reason: str = "") -> None:
        payload = struct.pack("!H", code) + reason.encode("utf-8")
        with self._lock:
            ws = self.active_ws
            if ws is not None:
                try:
                    ws.sendall(_ws_encode_frame(8, payload))
                    ws.close()
                except OSError:
                    pass
                self.active_ws = None

    def _serve(self) -> None:
        while not self._stop.is_set():
            try:
                conn, _ = self._srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle_client, args=(conn,), daemon=True).start()

    def _read_http(self, conn: socket.socket) -> Optional[Tuple[str, str, Dict[str, str], bytes]]:
        conn.settimeout(3.0)
        buf = bytearray()
        while b"\r\n\r\n" not in buf:
            chunk = conn.recv(65536)
            if not chunk:
                return None
            buf.extend(chunk)
        hdr_end = buf.index(b"\r\n\r\n")
        head_lines = bytes(buf[:hdr_end]).decode("utf-8", errors="replace").split("\r\n")
        req_parts = head_lines[0].split(" ")
        method, path = req_parts[0], req_parts[1]
        headers: Dict[str, str] = {}
        for ln in head_lines[1:]:
            if ":" in ln:
                k, v = ln.split(":", 1)
                headers[k.strip().lower()] = v.strip()
        body = bytearray(buf[hdr_end + 4 :])
        clen = int(headers.get("content-length", "0") or "0")
        while len(body) < clen:
            chunk = conn.recv(65536)
            if not chunk:
                break
            body.extend(chunk)
        return method, path, headers, bytes(body[:clen])

    def _send_http(self, conn: socket.socket, status: int, body_obj: Any, extra_headers: Optional[List[str]] = None) -> None:
        raw = json.dumps(body_obj, ensure_ascii=False).encode("utf-8")
        lines = [
            f"HTTP/1.1 {status} OK",
            "Content-Type: application/json; charset=utf-8",
            f"Content-Length: {len(raw)}",
            "Connection: close",
        ]
        if extra_headers:
            lines.extend(extra_headers)
        conn.sendall(("\r\n".join(lines) + "\r\n\r\n").encode("utf-8") + raw)

    def _handle_client(self, conn: socket.socket) -> None:
        try:
            parsed = self._read_http(conn)
            if parsed is None:
                conn.close()
                return
            method, path, headers, body = parsed
            if headers.get("upgrade", "").lower() == "websocket":
                self._handle_ws(conn, path, headers)
                return

            if method == "GET" and path == "/api/webui/auth/check":
                self._send_http(conn, 200, {"authenticated": False, "requires_custom_token": False})
            elif method == "POST" and path == "/api/webui/auth/verify":
                d = json.loads(body.decode("utf-8"))
                if d.get("token") == "mock-secret-pass":
                    self._send_http(
                        conn,
                        200,
                        {"valid": True, "requires_custom_token": False},
                        [f"Set-Cookie: {SESSION_COOKIE}; Path=/; HttpOnly"],
                    )
                else:
                    self._send_http(conn, 401, {"valid": False, "message": "密码错误"})
            elif method == "GET" and path == "/api/host/bots":
                if SESSION_COOKIE not in headers.get("cookie", ""):
                    self._send_http(conn, 401, {"detail": "unauthorized"})
                else:
                    self._send_http(
                        conn,
                        200,
                        {"bots": [{"bot_id": BOT_ID, "name": "麦麦 MockBot", "status": "running"}]},
                    )
            elif method == "POST" and f"/api/host/bots/{BOT_ID}/proxy/api/webui/desktop-pet/remote/chat/" in path:
                req_id = path.rsplit("/", 1)[-1]
                conn_hdr = headers.get("x-desktop-pet-connection", "")
                if SESSION_COOKIE not in headers.get("cookie", "") or conn_hdr != self.active_conn_id:
                    self._send_http(conn, 401, {"detail": "invalid_session_or_connection"})
                else:
                    d = json.loads(body.decode("utf-8"))
                    txt = str(d.get("text", ""))
                    self.received_chats.append({"request_id": req_id, "text": txt, "connection": conn_hdr})
                    self._send_http(
                        conn,
                        200,
                        {"accepted": True, "request_id": req_id, "message_id": f"msg_{req_id[:8]}", "timestamp": int(time.time())},
                    )
                    # Push thinking -> thinking_caption -> reply asynchronously over WS
                    reply_seq = len(self.received_chats)
                    threading.Thread(target=self._push_reply_flow, args=(txt, reply_seq), daemon=True).start()
            else:
                self._send_http(conn, 404, {"detail": "not_found"})
            conn.close()
        except Exception:
            try:
                conn.close()
            except OSError:
                pass

    def _push_reply_flow(self, user_wire_text: str, reply_seq: int = 1) -> None:
        time.sleep(0.05)
        self.send_ws_json({"id": f"cmd_think_{reply_seq}", "type": "thinking"})
        time.sleep(0.05)
        self.send_ws_json({"id": f"cmd_cap_{reply_seq}", "type": "thinking_caption", "text": "正在看看小岛近况"})
        time.sleep(0.05)
        has_apps = "[桌面应用]" in user_wire_text
        has_facts = "[山谷实况]" in user_wire_text
        if has_apps:
            reply_txt = "看到你在用这些应用啦！"
        elif has_facts:
            reply_txt = "收到实况啦，我现在在岛上散步呢！"
        else:
            reply_txt = "你好呀！"
        self.send_ws_json({
            "id": f"cmd_reply_{reply_seq}",
            "type": "reply",
            "message_id": f"bot_reply_{reply_seq:03d}",
            "parts": [{"kind": "text", "text": reply_txt}],
        })

    def _handle_ws(self, conn: socket.socket, path: str, headers: Dict[str, str]) -> None:
        if SESSION_COOKIE not in headers.get("cookie", ""):
            self._send_http(conn, 401, {"detail": "unauthorized"})
            conn.close()
            return
        ws_key = headers.get("sec-websocket-key", "")
        accept = base64.b64encode(hashlib.sha1((ws_key + WS_GUID).encode("ascii")).digest()).decode("ascii")
        resp = (
            "HTTP/1.1 101 Switching Protocols\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
        )
        conn.sendall(resp.encode("ascii"))

        conn_id = f"conn_{self.ws_connect_count + 1}"
        with self._lock:
            self.active_ws = conn
            self.active_conn_id = conn_id
            self.ws_connect_count += 1
            wc = self.ws_connect_count

        try:
            while not self._stop.is_set():
                frame = _ws_read_frame(conn, timeout_s=0.15)
                if frame is None:
                    continue
                opcode, payload = frame
                if opcode == 8:
                    break
                if opcode == 9:
                    conn.sendall(_ws_encode_frame(10, payload))
                    continue
                if opcode != 1:
                    continue
                msg = json.loads(payload.decode("utf-8"))
                mtype = str(msg.get("type", ""))
                if mtype == "hello":
                    sr_cap = bool((msg.get("capabilities") or {}).get("screen_read", False))
                    self.hello_capabilities.append(sr_cap)
                    conn.sendall(
                        _ws_encode_frame(
                            1,
                            json.dumps(
                                {
                                    "type": "hello",
                                    "version": 1,
                                    "connection_id": conn_id,
                                    "heartbeat_interval": 3,
                                    "heartbeat_timeout": 10,
                                },
                                ensure_ascii=False,
                            ).encode("utf-8"),
                        )
                    )
                elif mtype == "ready":
                    conn.sendall(
                        _ws_encode_frame(
                            1,
                            json.dumps({"type": "ready", "version": 1}, ensure_ascii=False).encode("utf-8"),
                        )
                    )
                    sr_cur = self.hello_capabilities[-1] if self.hello_capabilities else False
                    # Trigger probe commands right after ready according to connection count
                    threading.Thread(target=self._run_ws_probes, args=(wc, sr_cur), daemon=True).start()
                elif mtype == "ping":
                    conn.sendall(_ws_encode_frame(1, json.dumps({"type": "pong"}).encode("utf-8")))
                elif mtype == "history":
                    conn.sendall(
                        _ws_encode_frame(
                            1,
                            json.dumps(
                                {
                                    "id": f"cmd_hist_{wc}",
                                    "type": "history",
                                    "items": [
                                        {
                                            "id": "hist_1",
                                            "who": "me",
                                            "parts": [{"kind": "text", "text": "[山谷实况] 晴天｜海滩\n早安麦麦"}],
                                            "timestamp": int(time.time()) - 60,
                                        }
                                    ],
                                },
                                ensure_ascii=False,
                            ).encode("utf-8"),
                        )
                    )
                elif mtype == "clicked":
                    self.received_clicks += 1
                elif mtype == "ack":
                    cid = str(msg.get("id", ""))
                    with self._lock:
                        self.acks[cid] = msg
                        ev = self.ack_events.get(cid)
                        if ev is not None:
                            ev.set()
        except Exception:
            pass
        finally:
            with self._lock:
                if self.active_ws is conn:
                    self.active_ws = None
            try:
                conn.close()
            except OSError:
                pass

    def _run_ws_probes(self, wc: int, sr_cap: bool) -> None:
        time.sleep(0.18)
        if wc == 1:
            # First connection (desktop perception OFF): both capture_screen & applications MUST be denied!
            self.send_ws_json({"id": "probe_unauth_scr", "type": "capture_screen"})
            self.send_ws_json({"id": "probe_unauth_app", "type": "applications"})
        elif wc == 2 and sr_cap:
            # Second connection (authorized synthetic providers):
            # 1) probe_auth_scr waits for user approval -> returns PNG base64
            # 2) probe_auth_app returns synthetic apps immediately
            # 3) probe_reject_scr waits for user rejection -> returns cancel error
            self.send_ws_json({"id": "probe_auth_scr", "type": "capture_screen"})
            self.send_ws_json({"id": "probe_auth_app", "type": "applications"})
            ev = threading.Event()
            with self._lock:
                if "probe_auth_scr" in self.acks:
                    ev.set()
                else:
                    self.ack_events["probe_auth_scr"] = ev
            ev.wait(5.0)
            self.send_ws_json({"id": "probe_reject_scr", "type": "capture_screen"})
        elif wc == 3 and not sr_cap:
            # Third connection (revoked): capture_screen MUST be denied again!
            self.send_ws_json({"id": "probe_revoked_scr", "type": "capture_screen"})


def _check(cond: bool, msg: str, counters: Dict[str, int]) -> None:
    if cond:
        counters["pass"] += 1
        print(f"[PASS] {msg}")
    else:
        counters["fail"] += 1
        print(f"[FAIL] {msg}", file=sys.stderr)


def _send_control(ctrl_path: Path, seq: int, payload: Dict[str, Any], proc: subprocess.Popen[str]) -> Dict[str, Any]:
    data = {"seq": seq, **payload}
    ctrl_path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    deadline = time.monotonic() + 12.0
    assert proc.stdout is not None
    while time.monotonic() < deadline:
        r, _, _ = select.select([proc.stdout], [], [], 0.2)
        if not r:
            if proc.poll() is not None:
                break
            continue
        line = proc.stdout.readline()
        if not line:
            break
        line = line.strip()
        if line.startswith("[E2E_"):
            print("  ", line)
        if line.startswith("E2E_ACK "):
            ack = json.loads(line[len("E2E_ACK ") :])
            if int(ack.get("seq", -1)) == seq:
                return ack
    return {}


def main() -> int:
    counters = {"pass": 0, "fail": 0}
    mock = MockMaiBotHostServer()
    gw_port = _find_free_port()
    godot_bin = _find_godot_bin()

    with tempfile.TemporaryDirectory(prefix="maivalley_e2e_ctrl_") as td:
        ctrl_path = Path(td) / "control.json"
        tok_path = Path(td) / "clover.token"
        cmd = [
            godot_bin,
            "--headless",
            "--audio-driver",
            "Dummy",
            "--path",
            str(GODOT_PROJECT),
            "-s",
            "tools/isle_maibot_e2e_driver.gd",
            "--",
            f"--maibot-url=http://127.0.0.1:{mock.port}",
            f"--gateway-port={gw_port}",
            f"--control-file={ctrl_path}",
        ]
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
        )
        ready_info: Optional[Dict[str, Any]] = None
        try:
            assert proc.stdout is not None
            deadline = time.monotonic() + 30.0
            while time.monotonic() < deadline:
                r, _, _ = select.select([proc.stdout], [], [], 0.25)
                if not r:
                    if proc.poll() is not None:
                        break
                    continue
                line = proc.stdout.readline()
                if not line:
                    break
                sline = line.strip()
                if sline.startswith("[E2E_") or "ERROR" in sline or "FAIL" in sline or "SCRIPT" in sline:
                    print("  ", sline)
                elif sline.startswith("E2E_READY "):
                    ready_info = json.loads(sline[len("E2E_READY ") :])
                    break

            _check(ready_info is not None, "1.1 Godot E2E driver completed Part A & signaled E2E_READY", counters)
            assert ready_info is not None
            _check(int(ready_info.get("fail", 1)) == 0, f"1.2 Godot Part A assertions passed (fail={ready_info.get('fail')})", counters)
            gw_token = str(ready_info["token"])
            comp_token = str(ready_info.get("companion_token", gw_token))
            tok_path.write_text(comp_token, encoding="utf-8")

            # Verify Mock MaiBot Server observations from Part A
            _check(mock.ws_connect_count >= 3, f"1.3 WS negotiated initial, authorized & revoked sessions ({mock.ws_connect_count})", counters)
            _check(mock.hello_capabilities[:3] == [False, True, False], f"1.4 WS hello screen_read capabilities toggled False->True->False ({mock.hello_capabilities})", counters)
            _check(len(mock.received_chats) >= 2 and "[山谷实况]" in mock.received_chats[0]["text"], f"1.5 Live HTTP chat carried [山谷实况] island facts & X-Desktop-Pet-Connection (chats={len(mock.received_chats)})", counters)
            _check(any("[桌面应用]" in c["text"] and "SyntheticEditor" in c["text"] for c in mock.received_chats), f"1.5b Live active app share carried [桌面应用] summary header ({mock.received_chats})", counters)
            _check(mock.received_clicks >= 1, f"1.6 Live desktop pet click sent WS clicked event ({mock.received_clicks})", counters)

            unauth_scr = mock.acks.get("probe_unauth_scr", {})
            unauth_app = mock.acks.get("probe_unauth_app", {})
            auth_scr = mock.acks.get("probe_auth_scr", {})
            auth_app = mock.acks.get("probe_auth_app", {})
            reject_scr = mock.acks.get("probe_reject_scr", {})
            revoked_scr = mock.acks.get("probe_revoked_scr") or mock.send_command("probe_revoked_scr_sync", "capture_screen")
            _check(bool(unauth_scr.get("error")), f"1.7 Unauthorized capture_screen rejected ({unauth_scr})", counters)
            _check(bool(unauth_app.get("error")), f"1.8 Unauthorized applications rejected ({unauth_app})", counters)
            _check(bool((auth_scr.get("result") or {}).get("base64")), "1.9 Authorized synthetic capture_screen returned PNG base64 after confirmation", counters)
            _check(bool(reject_scr.get("error")) and "取消" in str(reject_scr.get("error", "")), f"1.9b Rejected capture_screen returned user-cancel ack error ({reject_scr})", counters)
            _check(len((auth_app.get("result") or {}).get("items", [])) == 2, f"1.10 Authorized synthetic applications returned 2 mock items ({auth_app})", counters)
            _check(bool(revoked_scr.get("error")), f"1.11 Revoked capture_screen rejected again ({revoked_scr})", counters)

            # Verify automatic WS reconnect after unexpected drop + 4001 LOGIN_REQUIRED expiry
            seq = 1
            prev_wc = mock.ws_connect_count
            prev_cid = mock.active_conn_id
            mock.force_drop_ws()
            ack_rec = _send_control(ctrl_path, seq, {"op": "wait_ready", "prev_conn_id": prev_cid}, proc)
            seq += 1
            _check(bool(ack_rec.get("ready")) and mock.ws_connect_count > prev_wc, f"1.12 WS recovered automatically after server drop ({ack_rec})", counters)

            # Record the connected event before deliberately expiring the login.
            connected = _send_control(ctrl_path, seq, {"op": "record_moment", "entry_id": 12345}, proc)
            seq += 1
            mock.close_ws_with_code(4001, "expired")
            ack_lr = _send_control(ctrl_path, seq, {"op": "wait_login_required"}, proc)
            seq += 1
            _check(bool(ack_lr.get("login_required")) and not bool(ack_lr.get("has_cookie")), "1.13 WS close 4001 transitions to LOGIN_REQUIRED and clears cookie", counters)

            # --- PART B: Real Live Godot IsleResidentGateway + Bridge + Companion MCP ---
            # Companion token (mvc_...) must NEVER escalate to regular Agent privileges over real TCP!
            with MaiValleyResidentClient(port=gw_port, timeout=5.0) as esc_cli:
                esc_def = esc_cli.authenticate(comp_token, char_id="clover", lease_ttl_ms=15000)
                esc_exp = esc_cli.authenticate(comp_token, char_id="clover", lease_ttl_ms=15000, client_kind="agent")
                _check(
                    not esc_def.get("ok") and esc_def.get("reason") == "companion_action_not_authorized"
                    and not esc_exp.get("ok") and esc_exp.get("reason") == "companion_token_scope_mismatch",
                    f"2.0 Live TCP mvc_ token blocked from Agent escalation ({esc_def}, {esc_exp})",
                    counters,
                )

            bridge = MaiValleyCompanionBridge(
                BridgeConfig(host="127.0.0.1", port=gw_port, resident_id="clover", token=comp_token)
            )
            st = bridge.get_status()
            hv = bridge.get_harvest()
            _check(st.get("ok") is True and st.get("read_only") is True and st.get("name") == "麦麦" and isinstance(st.get("activity"), str), f"2.1 Live bridge get_status read-only succeeded ({st.get('name')}, activity={st.get('activity')!r})", counters)
            _check(hv.get("ok") is True and hv.get("read_only") is True and any(i["qty"] >= 2 for i in hv.get("pocket_items", [])), "2.2 Live bridge get_harvest read-only succeeded", counters)

            st_kern = _send_control(ctrl_path, seq, {"op": "status"}, proc)
            seq += 1
            _check(bool(st_kern.get("hero_local")) and not bool(st_kern.get("clover_online")), f"2.3 Read-only bridge left hero_life autonomous & zero lease ({st_kern})", counters)

            # Exercise the real event schema, including cursor advancement and deduplication.
            offline = _send_control(ctrl_path, seq, {"op": "record_moment", "entry_id": 12346}, proc)
            seq += 1
            page = bridge.poll_proactive_moments()
            moments = page.get("moments", [])
            _check(connected.get("connected") is True and connected.get("added") == 1
                   and any(m["payload"].get("entry_id") == 12345 and m["event_id"] > 0 for m in moments),
                   "Real island moment delivered through the live gateway", counters)
            _check(offline.get("connected") is False and offline.get("added") == 0
                   and not any(m["payload"].get("entry_id") == 12346 for m in moments),
                   "Expired connection with no active Agent suppresses proactive moments", counters)
            again = bridge.poll_proactive_moments(page["next_cursor"])
            _check(again.get("moments") == [] and page["next_cursor"] > 0,
                   "Gateway cursor prevents duplicate sharing", counters)

            # Actions denied before explicit permission
            denied_fish = bridge.go_fishing(wait_seconds=1)
            _check(not denied_fish.get("ok") and denied_fish.get("reason") == "companion_action_not_authorized", f"2.4 Live gateway denied companion action before permission ({denied_fish})", counters)

            # Enable allow_game_actions inside live Godot
            _send_control(ctrl_path, seq, {"op": "set_allow_actions", "value": True}, proc)
            seq += 1

            ok_fish = bridge.go_fishing(wait_seconds=10)
            _check(ok_fish.get("ok") is True and ok_fish.get("action") in ("cast_line", "walk_and_cast"), f"2.5 Live bridge go_fishing succeeded ({ok_fish})", counters)
            st_after_fish = _send_control(ctrl_path, seq, {"op": "status"}, proc)
            seq += 1
            _check(not bool(st_after_fish.get("clover_online")), "2.6 Live gateway lease released immediately after go_fishing", counters)

            cast = _send_control(ctrl_path, seq, {"op": "wait_cast", "action_id": ok_fish.get("action_id", "")}, proc)
            seq += 1
            outcome = cast.get("result", {})
            _check(cast.get("finished") and (outcome.get("catch") or outcome.get("reason") in ("escaped", "no_bite")),
                   f"Cast reached a real outcome after the lease ended ({outcome})", counters)

            ok_rest = bridge.go_home_rest("rest", wait_seconds=1)
            _check(ok_rest.get("ok") is True, f"2.7 Live bridge go_home_rest succeeded ({ok_rest})", counters)
            ok_wake = bridge.go_home_rest("awake", wait_seconds=1)
            _check(ok_wake.get("ok") is True, f"2.8 Live bridge wake succeeded ({ok_wake})", counters)

            ok_act = bridge.do_activity("stroll", wait_seconds=1)
            _check(ok_act.get("ok") is True, f"2.9 Live bridge do_activity(stroll) succeeded ({ok_act})", counters)
            _send_control(ctrl_path, seq, {"op": "meet_partner"}, proc)
            seq += 1
            ok_visit = bridge.visit_partner("嗨，来看看你", wait_seconds=10)
            _check(ok_visit.get("ok") is True and ok_visit.get("action") == "talk_partner", f"2.10 Live bridge visit_partner succeeded ({ok_visit})", counters)

            # External regular Agent holds lease -> bridge respects lease_held while read-only get_status STILL works!
            with MaiValleyResidentClient(port=gw_port, timeout=5.0) as ext_cli:
                ext_auth = ext_cli.authenticate(gw_token, char_id="clover", lease_ttl_ms=20000)
                _check(bool(ext_auth.get("ok")), "2.11 External regular Agent acquired clover lease", counters)
                ro_ext = bridge.get_status()
                _check(ro_ext.get("ok") is True, "2.12 Read-only bridge still works while external Agent holds lease", counters)
                blocked_act = bridge.do_activity("stroll", wait_seconds=1)
                _check(not blocked_act.get("ok") and blocked_act.get("reason") == "lease_held", f"2.13 Companion bridge respected external Agent lease_held ({blocked_act})", counters)
                ext_cli.release()

            # Clear any running walk plan cleanly before MCP short-lived react check
            if ok_visit.get("action_id"):
                bridge.cancel_action(str(ok_visit["action_id"]))
            # Companion MCP stdio server with MAIVALLEY_COMPANION_MODE=1
            mcp_env = dict(os.environ)
            mcp_env["MAIVALLEY_PORT"] = str(gw_port)
            mcp_env["MAIVALLEY_RESIDENT"] = "clover"
            mcp_env["MAIVALLEY_TOKEN_FILE"] = str(tok_path)
            mcp_env["MAIVALLEY_COMPANION_MODE"] = "1"
            mcp_proc = subprocess.Popen(
                [sys.executable, str(TOOLS_DIR / "mai_valley_mcp.py")],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                env=mcp_env,
            )
            try:
                assert mcp_proc.stdin is not None and mcp_proc.stdout is not None
                mcp_proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-11-25"}}) + "\n")
                mcp_proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "observe", "arguments": {}}}) + "\n")
                mcp_proc.stdin.write(json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "act", "arguments": {"verb": "react", "args": {"reaction": "wave"}}}}) + "\n")
                mcp_proc.stdin.flush()
                mcp_proc.stdin.close()
                mcp_lines = [json.loads(ln) for ln in mcp_proc.stdout.read().splitlines() if ln.strip()]
                obs_resp = next((m for m in mcp_lines if m.get("id") == 2), {})
                act_resp = next((m for m in mcp_lines if m.get("id") == 3), {})
                obs_ok = not bool((obs_resp.get("result") or {}).get("isError", True))
                act_ok = not bool((act_resp.get("result") or {}).get("isError", True))
                _check(obs_ok and act_ok, "2.14 MAIVALLEY_COMPANION_MODE=1 MCP stdio observe & short-lived act succeeded", counters)
            finally:
                mcp_proc.wait(timeout=5.0)

            st_after_mcp = _send_control(ctrl_path, seq, {"op": "status"}, proc)
            seq += 1
            _check(not bool(st_after_mcp.get("clover_online")), "2.15 Companion MCP left zero standing lease after calls", counters)

            # Revoke allow_game_actions -> blocked again
            _send_control(ctrl_path, seq, {"op": "set_allow_actions", "value": False}, proc)
            seq += 1
            rev_act = bridge.do_activity("read", wait_seconds=1)
            _check(not rev_act.get("ok") and rev_act.get("reason") == "companion_action_not_authorized", "2.16 Revoking allow_game_actions blocks subsequent companion actions", counters)

            # Live TCP read-only companion socket immediately disconnected when allow_observe is revoked!
            with MaiValleyResidentClient(port=gw_port, timeout=3.0) as ro_tcp:
                ro_auth_tcp = ro_tcp.authenticate(comp_token, char_id="clover", acquire_lease=False)
                _check(bool(ro_auth_tcp.get("ok")) and ro_auth_tcp.get("client_kind") == "maibot_companion", "2.17 Live TCP read-only companion session opened", counters)
                _send_control(ctrl_path, seq, {"op": "set_allow_observe", "value": False}, proc)
                seq += 1
                obs_disconnected = False
                try:
                    ro_obs_after = ro_tcp.observe()
                    obs_disconnected = (not ro_obs_after.get("ok")) and ro_obs_after.get("reason") == "companion_observe_not_authorized"
                except Exception:
                    obs_disconnected = True
                _check(obs_disconnected, "2.18 Revoking allow_observe live-disconnects/blocks active TCP companion socket", counters)
            _send_control(ctrl_path, seq, {"op": "set_allow_observe", "value": True}, proc)
            seq += 1

            # Clean quit
            ctrl_path.write_text(json.dumps({"seq": seq, "op": "quit"}), encoding="utf-8")
            proc.wait(timeout=10.0)
            _check(proc.returncode == 0, f"3.1 Godot E2E driver exited cleanly (rc={proc.returncode})", counters)
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=5.0)
                except subprocess.TimeoutExpired:
                    proc.kill()
            mock.close()

    print(f"VERIFY_MAIBOT_COMPANION_E2E pass={counters['pass']} fail={counters['fail']}")
    return 0 if counters["fail"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
