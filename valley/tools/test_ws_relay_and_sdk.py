#!/usr/bin/env python3
"""Fast pure-Python (<0.5s) unit tests for Mai Valley WS Relay, Python SDKs, MCP server, packager & linter."""
from __future__ import annotations

import argparse
import asyncio
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock
from zipfile import ZipFile

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_resident_agent  # noqa: E402
import lint_valley_contracts as linter  # noqa: E402
from mai_valley_acp_sdk import MaiValleyClient, MaiValleyRpcError  # noqa: E402
import mai_valley_mcp as mcp  # noqa: E402
from mai_valley_resident_sdk import (  # noqa: E402
    MaiValleyResidentClient,
    MaiValleyResidentError,
    _parse_valid_port,
)
from mai_valley_ws_relay import (  # noqa: E402
    MaiValleyWsRelayHub,
    WS_GUID,
    _build_hub_from_args,
    _ws_encode_frame,
    _xor_unmask_inplace,
)


def _encode_client_ws_frame(
    opcode: int,
    payload: bytes,
    *,
    fin: bool = True,
    mask_key: bytes = b"\x37\xfa\x21\x3d",
) -> bytes:
    head = bytearray([(0x80 if fin else 0x00) | (opcode & 0x0F)])
    n = len(payload)
    if n < 126:
        head.append(0x80 | n)
    elif n <= 0xFFFF:
        head.append(0x80 | 126)
        head.extend(struct.pack("!H", n))
    else:
        head.append(0x80 | 127)
        head.extend(struct.pack("!Q", n))
    head.extend(mask_key)
    masked = bytearray(payload)
    _xor_unmask_inplace(masked, mask_key)
    return bytes(head) + bytes(masked)


async def _read_server_ws_frame(reader: asyncio.StreamReader) -> tuple[int, bytes]:
    b2 = await asyncio.wait_for(reader.readexactly(2), timeout=2.0)
    opcode = b2[0] & 0x0F
    length = b2[1] & 0x7F
    if length == 126:
        length = struct.unpack("!H", await asyncio.wait_for(reader.readexactly(2), timeout=2.0))[0]
    elif length == 127:
        length = struct.unpack("!Q", await asyncio.wait_for(reader.readexactly(8), timeout=2.0))[0]
    payload = await asyncio.wait_for(reader.readexactly(length), timeout=2.0) if length else b""
    return opcode, payload


async def _open_raw_ws(
    port: int,
    path: str = "/game",
    *,
    method: str = "GET",
    extra_headers: dict[str, str] | None = None,
) -> tuple[str, asyncio.StreamReader, asyncio.StreamWriter]:
    reader, writer = await asyncio.open_connection("127.0.0.1", port)
    key = base64.b64encode(os.urandom(16)).decode("ascii")
    hdrs = [
        f"{method} {path} HTTP/1.1",
        f"Host: 127.0.0.1:{port}",
        "Upgrade: websocket",
        "Connection: Upgrade",
        f"Sec-WebSocket-Key: {key}",
        "Sec-WebSocket-Version: 13",
    ]
    for k, v in (extra_headers or {}).items():
        hdrs.append(f"{k}: {v}")
    writer.write(("\r\n".join(hdrs) + "\r\n\r\n").encode("ascii"))
    await writer.drain()
    raw_resp = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=2.0)
    status_line = raw_resp.decode("latin-1").split("\r\n", 1)[0]
    if " 101 " in status_line:
        expected_accept = base64.b64encode(hashlib.sha1((key + WS_GUID).encode("ascii")).digest()).decode("ascii")
        assert f"Sec-WebSocket-Accept: {expected_accept}" in raw_resp.decode("latin-1")
    return status_line, reader, writer


class TestWsRelay(unittest.IsolatedAsyncioTestCase):
    def test_xor_unmask_64kib_matches_reference(self) -> None:
        mask = b"\xa5\x5a\x13\x8f"
        for size in (0, 1, 2, 3, 4, 5, 17, 65535, 65536, 65537, 131075):
            src = bytes((i * 31 + 7) & 0xFF for i in range(size))
            ref = bytes(src[i] ^ mask[i & 3] for i in range(size))
            buf = bytearray(src)
            _xor_unmask_inplace(buf, mask)
            self.assertEqual(bytes(buf), ref, f"mismatch at size={size}")

    def test_cli_builder_autogenerates_strong_token(self) -> None:
        args = argparse.Namespace(
            ws_host="127.0.0.1",
            ws_port=0,
            tcp_host="127.0.0.1",
            tcp_port=0,
            ws_token="",
            allow_origin=[],
            allow_insecure_no_token=False,
        )
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop("MAIVALLEY_RELAY_TOKEN", None)
            hub = _build_hub_from_args(args)
        self.assertGreaterEqual(len(hub.ws_token), 32)

    async def test_cswsh_auth_origin_path_and_no_eviction_on_reject(self) -> None:
        hub = MaiValleyWsRelayHub(
            "127.0.0.1",
            0,
            "127.0.0.1",
            0,
            ws_token="secret-token-123",
            allowed_origins=["https://maivalley.example"],
            idle_ping_s=0.0,
        )
        await hub.start()
        writers: list[asyncio.StreamWriter] = []
        try:
            # 1. Valid native game connection (no Origin, valid ?token=)
            st, r_game, w_game = await _open_raw_ws(hub.ws_port, "/game?token=secret-token-123")
            writers.append(w_game)
            self.assertIn("101", st)

            # Attach a live TCP client to confirm rejected attackers do NOT evict `_game_writer`
            r_tcp, w_tcp = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            writers.append(w_tcp)
            op_open, open_raw = await _read_server_ws_frame(r_game)
            self.assertEqual(op_open, 0x1)
            open_msg = json.loads(open_raw.decode("utf-8"))
            self.assertEqual(open_msg["_ws_mux"], "open")
            sid = open_msg["stream_id"]

            # 2. Bad token -> 403
            st_bad_tok, _, w_tmp = await _open_raw_ws(hub.ws_port, "/game?token=wrong-token")
            writers.append(w_tmp)
            self.assertIn("403", st_bad_tok)

            # 3. Evil Origin with valid token -> 403 (CSWSH blocked)
            st_evil_org, _, w_tmp2 = await _open_raw_ws(
                hub.ws_port,
                "/game?token=secret-token-123",
                extra_headers={"Origin": "https://evil.attacker"},
            )
            writers.append(w_tmp2)
            self.assertIn("403", st_evil_org)

            # 3b. Empty Origin header with valid token -> 403 (CSWSH blocked)
            st_empty_org, _, w_tmp2b = await _open_raw_ws(
                hub.ws_port,
                "/game?token=secret-token-123",
                extra_headers={"Origin": ""},
            )
            writers.append(w_tmp2b)
            self.assertIn("403", st_empty_org)

            # 4. Wrong path -> 404
            st_path, _, w_tmp3 = await _open_raw_ws(hub.ws_port, "/wrong?token=secret-token-123")
            writers.append(w_tmp3)
            self.assertIn("404", st_path)

            # 5. Wrong HTTP method -> 405
            st_meth, _, w_tmp4 = await _open_raw_ws(hub.ws_port, "/game?token=secret-token-123", method="POST")
            writers.append(w_tmp4)
            self.assertIn("405", st_meth)

            # 6. Original legitimate game + TCP client MUST still work untouched!
            w_tcp.write(b'{"jsonrpc":"2.0","id":1,"method":"self.observe","params":{}}\n')
            await w_tcp.drain()
            op_rpc, rpc_raw = await _read_server_ws_frame(r_game)
            self.assertEqual(op_rpc, 0x1)
            rpc_msg = json.loads(rpc_raw.decode("utf-8"))
            self.assertEqual(rpc_msg["stream_id"], sid)
            self.assertEqual(rpc_msg["payload"]["method"], "self.observe")

            # 7. Allowlisted Origin + subprotocol token -> 101
            st_ok_org, _, w_ok_org = await _open_raw_ws(
                hub.ws_port,
                "/game",
                extra_headers={
                    "Origin": "https://maivalley.example",
                    "Sec-WebSocket-Protocol": "maivalley-token.secret-token-123",
                },
            )
            writers.append(w_ok_org)
            self.assertIn("101", st_ok_org)
        finally:
            for w in writers:
                if not w.is_closing():
                    w.close()
            await hub.close()

    async def test_interleaved_ping_inside_fragmented_ws_message(self) -> None:
        hub = MaiValleyWsRelayHub("127.0.0.1", 0, "127.0.0.1", 0, idle_ping_s=0.0)
        await hub.start()
        writers: list[asyncio.StreamWriter] = []
        try:
            st, r_game, w_game = await _open_raw_ws(hub.ws_port, "/game")
            writers.append(w_game)
            self.assertIn("101", st)

            r_tcp, w_tcp = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            writers.append(w_tcp)
            _, open_raw = await _read_server_ws_frame(r_game)
            sid = json.loads(open_raw.decode("utf-8"))["stream_id"]

            full_payload = json.dumps(
                {"_ws_mux": "rpc", "stream_id": sid, "payload": {"jsonrpc": "2.0", "id": 7, "result": {"ok": True}}}
            ).encode("utf-8")
            mid = len(full_payload) // 2

            # Fragment 1 (fin=0) -> Interleaved Ping (fin=1, op=0x9) -> Fragment 2 (fin=1, op=0x0)
            w_game.write(_encode_client_ws_frame(0x1, full_payload[:mid], fin=False))
            w_game.write(_encode_client_ws_frame(0x9, b"hb-42", fin=True))
            w_game.write(_encode_client_ws_frame(0x0, full_payload[mid:], fin=True))
            await w_game.drain()

            # Hub must answer Pong with exact payload AND still deliver the intact reassembled RPC
            op_pong, pong_data = await _read_server_ws_frame(r_game)
            self.assertEqual(op_pong, 0xA)
            self.assertEqual(pong_data, b"hb-42")

            tcp_line = await asyncio.wait_for(r_tcp.readline(), timeout=2.0)
            parsed = json.loads(tcp_line.decode("utf-8"))
            self.assertEqual(parsed["id"], 7)
            self.assertEqual(parsed["result"], {"ok": True})
        finally:
            for w in writers:
                if not w.is_closing():
                    w.close()
            await hub.close()

    async def test_tcp_payload_over_64kib_and_over_1mib_guard(self) -> None:
        hub = MaiValleyWsRelayHub("127.0.0.1", 0, "127.0.0.1", 0, idle_ping_s=0.0)
        await hub.start()
        writers: list[asyncio.StreamWriter] = []
        try:
            _, r_game, w_game = await _open_raw_ws(hub.ws_port, "/game")
            writers.append(w_game)

            r_tcp, w_tcp = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            writers.append(w_tcp)
            _, open_raw = await _read_server_ws_frame(r_game)
            sid = json.loads(open_raw.decode("utf-8"))["stream_id"]

            # 96 KiB (> 64 KiB stdlib StreamReader default!) must relay cleanly
            big_blob = "A" * (96 * 1024)
            req_96k = (json.dumps({"jsonrpc": "2.0", "id": 11, "method": "edit_document", "params": {"text": big_blob}}) + "\n").encode("utf-8")
            self.assertGreater(len(req_96k), 65536)
            w_tcp.write(req_96k)
            await w_tcp.drain()

            op, raw = await _read_server_ws_frame(r_game)
            self.assertEqual(op, 0x1)
            mux_msg = json.loads(raw.decode("utf-8"))
            self.assertEqual(mux_msg["stream_id"], sid)
            self.assertEqual(len(mux_msg["payload"]["params"]["text"]), 96 * 1024)

            # > 1 MiB must return JSON-RPC -32600 cleanly instead of crashing the task
            oversized = b'{"x":"' + (b"B" * (1024 * 1024 + 512)) + b'"}\n'
            w_tcp.write(oversized)
            await w_tcp.drain()
            err_line = await asyncio.wait_for(r_tcp.readline(), timeout=2.0)
            err_obj = json.loads(err_line.decode("utf-8"))
            self.assertIsNone(err_obj["id"])
            self.assertEqual(err_obj["error"]["code"], -32600)
        finally:
            for w in writers:
                if not w.is_closing():
                    w.close()
            await hub.close()

    async def test_stale_finally_does_not_kill_replacement_connection_clients(self) -> None:
        hub = MaiValleyWsRelayHub("127.0.0.1", 0, "127.0.0.1", 0, idle_ping_s=0.0)
        await hub.start()
        writers: list[asyncio.StreamWriter] = []
        try:
            _, _, w_game1 = await _open_raw_ws(hub.ws_port, "/game")
            writers.append(w_game1)
            _, r_game2, w_game2 = await _open_raw_ws(hub.ws_port, "/game")
            writers.append(w_game2)

            # Immediately attach a brand-new TCP client to replacement WS #2 while WS #1's finally runs
            r_tcp2, w_tcp2 = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            writers.append(w_tcp2)
            _, open_raw = await _read_server_ws_frame(r_game2)
            sid2 = json.loads(open_raw.decode("utf-8"))["stream_id"]

            # Force WS #1 close and yield event loop so its finally finishes
            w_game1.close()
            await asyncio.sleep(0.05)

            # TCP client on WS #2 must remain 100% alive!
            w_tcp2.write(b'{"jsonrpc":"2.0","id":99,"method":"self.observe","params":{}}\n')
            await w_tcp2.drain()
            _, rpc_raw = await _read_server_ws_frame(r_game2)
            mux = json.loads(rpc_raw.decode("utf-8"))
            self.assertEqual(mux["stream_id"], sid2)
            self.assertEqual(mux["payload"]["id"], 99)
        finally:
            for w in writers:
                if not w.is_closing():
                    w.close()
            await hub.close()

    async def test_max_tcp_clients_cap_enforced(self) -> None:
        hub = MaiValleyWsRelayHub("127.0.0.1", 0, "127.0.0.1", 0, max_tcp_clients=2, idle_ping_s=0.0)
        await hub.start()
        writers: list[asyncio.StreamWriter] = []
        try:
            _, r_game, w_game = await _open_raw_ws(hub.ws_port, "/game")
            writers.append(w_game)

            r1, w1 = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            writers.append(w1)
            await _read_server_ws_frame(r_game)
            r2, w2 = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            writers.append(w2)
            await _read_server_ws_frame(r_game)

            # 3rd TCP client exceeds max_tcp_clients=2 and must be closed immediately
            r3, w3 = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            writers.append(w3)
            eof = await asyncio.wait_for(r3.read(16), timeout=2.0)
            self.assertEqual(eof, b"")
            self.assertEqual(len(hub._tcp_clients), 2)
        finally:
            for w in writers:
                if not w.is_closing():
                    w.close()
            await hub.close()

    async def test_fragment_cap_rejects_over_64_fragments(self) -> None:
        hub = MaiValleyWsRelayHub("127.0.0.1", 0, "127.0.0.1", 0, idle_ping_s=0.0)
        await hub.start()
        writers: list[asyncio.StreamWriter] = []
        try:
            _, r_game, w_game = await _open_raw_ws(hub.ws_port, "/game")
            writers.append(w_game)
            # First fragment + 64 continuation fragments = 65 fragments (> 64 cap)
            w_game.write(_encode_client_ws_frame(0x1, b"{", fin=False))
            for _ in range(64):
                w_game.write(_encode_client_ws_frame(0x0, b" ", fin=False))
            await w_game.drain()
            eof = await asyncio.wait_for(r_game.read(16), timeout=2.0)
            self.assertEqual(eof, b"")
        finally:
            for w in writers:
                if not w.is_closing():
                    w.close()
            await hub.close()


class _FakeTcpServer:
    """Minimal loopback TCP server for deterministic SDK transport unit tests."""

    def __init__(self, handler) -> None:
        self._handler = handler
        self._srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self._srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self._srv.bind(("127.0.0.1", 0))
        self.port = int(self._srv.getsockname()[1])
        self._srv.listen(4)
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def _serve(self) -> None:
        self._srv.settimeout(0.05)
        while not self._stop.is_set():
            try:
                conn, _ = self._srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._run_conn, args=(conn,), daemon=True).start()

    def _run_conn(self, conn: socket.socket) -> None:
        try:
            self._handler(conn, self._stop)
        except OSError:
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    def close(self) -> None:
        self._stop.set()
        try:
            self._srv.close()
        except OSError:
            pass
        self._thread.join(timeout=1.0)


class TestPythonSdks(unittest.TestCase):
    def test_nan_and_infinity_rejected_locally_in_both_sdks(self) -> None:
        def _echo(conn: socket.socket, _stop: threading.Event) -> None:
            conn.recv(4096)

        srv = _FakeTcpServer(_echo)
        try:
            with MaiValleyResidentClient(port=srv.port, timeout=1.0) as rcli:
                with self.assertRaises(ValueError):
                    rcli.call("self.observe", {"x": float("nan")})
                with self.assertRaises(ValueError):
                    rcli.call("self.observe", {"x": float("inf")})

            with MaiValleyClient(port=srv.port, timeout=1.0) as acli:
                with self.assertRaises(ValueError):
                    acli.call("rpc.ping", {"x": float("nan")})
                with self.assertRaises(ValueError):
                    acli.call("rpc.ping", {"x": float("-inf")})
        finally:
            srv.close()

    def test_id_null_error_raises_immediately_not_timeout(self) -> None:
        def _send_id_null_err(conn: socket.socket, _stop: threading.Event) -> None:
            conn.recv(4096)
            conn.sendall(b'{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}}\n')

        srv = _FakeTcpServer(_send_id_null_err)
        try:
            t0 = time.monotonic()
            with MaiValleyResidentClient(port=srv.port, timeout=5.0) as rcli:
                with self.assertRaises(MaiValleyResidentError) as cm:
                    rcli.call("self.observe")
            self.assertEqual(cm.exception.code, -32700)
            self.assertLess(time.monotonic() - t0, 1.0)

            t1 = time.monotonic()
            with MaiValleyClient(port=srv.port, timeout=5.0) as acli:
                with self.assertRaises(MaiValleyRpcError) as cm2:
                    acli.call("rpc.ping")
            self.assertEqual(cm2.exception.code, -32700)
            self.assertLess(time.monotonic() - t1, 1.0)
        finally:
            srv.close()

    def test_call_timeout_enforced_under_high_notification_rate(self) -> None:
        def _spam_notifications(conn: socket.socket, stop: threading.Event) -> None:
            conn.recv(4096)
            notif = b'{"jsonrpc":"2.0","method":"events.wake","params":{"seq":1}}\n'
            for _ in range(200):
                if stop.is_set():
                    break
                try:
                    conn.sendall(notif)
                except OSError:
                    break
                time.sleep(0.004)

        srv = _FakeTcpServer(_spam_notifications)
        try:
            t0 = time.monotonic()
            rcli = MaiValleyResidentClient(port=srv.port, timeout=0.08, max_pending_notifications=8)
            rcli.connect()
            with self.assertRaises(TimeoutError):
                rcli.call("self.observe")
            self.assertLess(time.monotonic() - t0, 0.5)
            self.assertIsNone(rcli._sock)
            self.assertLessEqual(len(rcli.pending_notifications), 8)

            t1 = time.monotonic()
            acli = MaiValleyClient(port=srv.port, timeout=0.08, max_pending_events=8)
            acli.connect()
            with self.assertRaises(TimeoutError):
                acli.call("rpc.ping")
            self.assertLess(time.monotonic() - t1, 0.5)
            self.assertIsNone(acli._sock)
            self.assertLessEqual(len(acli.pending_events), 8)
        finally:
            srv.close()

    def test_discover_local_port_validation_env_fallback_xdg_and_dead_pid(self) -> None:
        self.assertEqual(_parse_valid_port("19780"), 19780)
        self.assertIsNone(_parse_valid_port("²"))
        self.assertIsNone(_parse_valid_port("0"))
        self.assertIsNone(_parse_valid_port("65536"))
        self.assertIsNone(_parse_valid_port("-5"))

        # Empty MAIVALLEY_PORT must fall back to MAI_VALLEY_RESIDENT_PORT
        with mock.patch.dict(os.environ, {"MAIVALLEY_PORT": "", "MAI_VALLEY_RESIDENT_PORT": "19888"}, clear=False):
            self.assertEqual(MaiValleyResidentClient.discover_local_port(19780), 19888)

        # Invalid Unicode/out-of-range port falls through to XDG_DATA_HOME discovery & skips dead PID
        with tempfile.TemporaryDirectory() as tmp:
            xdg = Path(tmp) / "xdg"
            live_dir = xdg / "godot" / "app_userdata" / "MaiValleyLive"
            dead_dir = xdg / "godot" / "app_userdata" / "MaiValleyDead"
            live_dir.mkdir(parents=True)
            dead_dir.mkdir(parents=True)
            (live_dir / "resident_gateway_port.json").write_text(
                json.dumps({"port": 19901, "updated_unix": 100, "pid": os.getpid()}), encoding="utf-8"
            )
            (dead_dir / "resident_gateway_port.json").write_text(
                json.dumps({"port": 19902, "updated_unix": 999, "pid": 99999999}), encoding="utf-8"
            )
            fake_home = Path(tmp) / "empty_home"
            fake_home.mkdir()
            env_patch = {
                "MAIVALLEY_PORT": "²",
                "MAI_VALLEY_RESIDENT_PORT": "70000",
                "XDG_DATA_HOME": str(xdg),
                "APPDATA": "",
            }
            with mock.patch.dict(os.environ, env_patch, clear=False), mock.patch.object(Path, "home", return_value=fake_home):
                self.assertEqual(MaiValleyResidentClient.discover_local_port(19780), 19901)

    def test_scan_from_multichunk_and_reconnect_closes_previous_socket(self) -> None:
        def _chunked_reply(conn: socket.socket, _stop: threading.Event) -> None:
            raw = conn.recv(4096)
            if not raw:
                return
            req = json.loads(raw.decode("utf-8").strip())
            body = json.dumps({"jsonrpc": "2.0", "id": req["id"], "result": {"pad": "x" * 100000}}) + "\n"
            b = body.encode("utf-8")
            step = 4096
            for off in range(0, len(b), step):
                conn.sendall(b[off : off + step])

        srv = _FakeTcpServer(_chunked_reply)
        try:
            cli = MaiValleyResidentClient(port=srv.port, timeout=2.0)
            cli.connect()
            first_sock = cli._sock
            assert first_sock is not None
            # Reconnecting must close the previous socket FD cleanly
            cli.connect()
            self.assertEqual(first_sock.fileno(), -1)
            res = cli.call("self.observe")
            self.assertEqual(len(res["pad"]), 100000)
            cli.close()
            self.assertEqual(cli.char_id, "")
            self.assertEqual(cli.lease_id, "")
        finally:
            srv.close()

    def test_try_on_retries_camera_cooling_and_preserves_domain_rejections(self) -> None:
        calls: list[dict] = []

        def _try_on_server(conn: socket.socket, _stop: threading.Event) -> None:
            buf = b""
            while True:
                chunk = conn.recv(4096)
                if not chunk:
                    return
                buf += chunk
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    req = json.loads(line.decode("utf-8"))
                    calls.append(req)
                    idx = len(calls)
                    if idx == 1:
                        res = {"ok": False, "reason": "camera_cooling", "retry_ms": 40}
                    elif idx == 2:
                        res = {"ok": True, "slot": "outfit", "mimeType": "image/png", "data": "iVBORw0K"}
                    else:
                        res = {"ok": False, "reason": "sold"}
                    reply = json.dumps({"jsonrpc": "2.0", "id": req["id"], "result": res}) + "\n"
                    conn.sendall(reply.encode("utf-8"))

        srv = _FakeTcpServer(_try_on_server)
        try:
            with MaiValleyResidentClient(port=srv.port, timeout=2.0) as cli:
                cli.lease_id = "lease_clover_1"
                ok_res = cli.try_on("canvas_dress", "stock_1")
                self.assertTrue(ok_res["ok"])
                self.assertEqual(ok_res["slot"], "outfit")
                sold_res = cli.try_on("canvas_dress", "stock_1")
                self.assertFalse(sold_res["ok"])
                self.assertEqual(sold_res["reason"], "sold")
            self.assertEqual(len(calls), 3)
        finally:
            srv.close()


class TestMcpAndPackagerAndLinter(unittest.TestCase):
    def test_mcp_celebrate_event_role_and_observe_keys_and_missing_journal(self) -> None:
        clover_verbs = mcp._verbs_for("clover")
        uchi_verbs = mcp._verbs_for("starter_uchi")
        both_verbs = mcp._verbs_for("both")
        self.assertNotIn("celebrate_event", clover_verbs)
        self.assertIn("celebrate_event", uchi_verbs)
        self.assertIn("celebrate_event", both_verbs)

        slot = mcp._SingleSlot("clover", single_mode=True)
        fake_client = mock.Mock()
        fake_client.observe.return_value = {
            "isle": {
                "scene": {"room": "outdoor"},
                "life_marks": {"balance": 1200},
                "active_event": {"id": "autumn_harvest"},
                "day_key": 20810,
                "visitors_today": ["visitor_xingyu"],
                "starry_night": True,
                "player_away": False,
                "catalog": ["furn_chair"],
                # intentionally omit "journal" to verify no KeyError!
            }
        }
        slot.client = fake_client
        obs = slot.read("observe")
        self.assertTrue(obs["ok"])
        for k in ("life_marks", "active_event", "day_key", "visitors_today", "starry_night", "player_away"):
            self.assertIn(k, obs, f"missing observe key {k}")
        self.assertEqual(obs["recent"], [])

        shop = slot.read("shop")
        self.assertEqual(shop.get("catalog"), ["furn_chair"])

    def test_mcp_stdio_null_params_null_args_and_bool_id(self) -> None:
        requests = "\n".join(
            [
                json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": None}),
                json.dumps({"jsonrpc": "2.0", "id": True, "method": "ping", "params": {}}),
                json.dumps({"jsonrpc": "2.0", "id": 2, "method": "ping", "params": "bad"}),
                json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "release", "arguments": None}}),
            ]
        ) + "\n"
        env = dict(os.environ, MAIVALLEY_RESIDENT="clover")
        proc = subprocess.run(
            [sys.executable, "-B", str(TOOLS_DIR / "mai_valley_mcp.py")],
            input=requests,
            capture_output=True,
            text=True,
            env=env,
            timeout=5,
            check=True,
        )
        resps = [json.loads(ln) for ln in proc.stdout.strip().splitlines()]
        self.assertEqual(len(resps), 4)
        self.assertEqual(resps[0]["id"], 1)
        self.assertIn("tools", resps[0]["result"])
        # id: true rejected as -32600 with id: null
        self.assertIsNone(resps[1]["id"])
        self.assertEqual(resps[1]["error"]["code"], -32600)
        # invalid params preserves id: 2 with -32602 (never deadlocks client!)
        self.assertEqual(resps[2]["id"], 2)
        self.assertEqual(resps[2]["error"]["code"], -32602)
        # arguments: None defaults to {} -> release succeeds cleanly
        self.assertEqual(resps[3]["id"], 3)
        self.assertFalse(resps[3]["result"]["isError"])

    def test_build_resident_agent_atomic_and_executable_mode(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_zip = Path(tmp) / "MaiValley-Agent.zip"
            build_resident_agent.build(out_zip)
            self.assertTrue(out_zip.is_file())
            self.assertEqual([p.name for p in Path(tmp).iterdir()], ["MaiValley-Agent.zip"])
            with ZipFile(out_zip, "r") as zf:
                relay_info = zf.getinfo("MaiValley-Agent/mai_valley_ws_relay.py")
                readme_info = zf.getinfo("MaiValley-Agent/README.md")
                self.assertEqual(relay_info.external_attr >> 16, 0o100755)
                self.assertEqual(readme_info.external_attr >> 16, 0o100644)

    def test_linter_m1_m2_m6_m8_regression_guards(self) -> None:
        # M1 Pillow-C pure black pixel counting accuracy (1 opaque pure black + 1 transparent black + 1 warm dark)
        raw = bytes([0, 0, 0, 255, 0, 0, 0, 0, 20, 18, 16, 255, 255, 255, 255, 255])
        buf = linter.RgbaBuffer(2, 2, raw, None)
        self.assertEqual(linter.count_opaque_pure_black(buf), 1)

        # M1/M2/M6/M8 mini synthetic valley tree checks
        with tempfile.TemporaryDirectory() as tmp:
            vroot = Path(tmp) / "valley"
            gdir = vroot / "godot"
            (gdir / "assets/palette").mkdir(parents=True)
            (gdir / "assets/isle_data").mkdir(parents=True)
            (gdir / "shaders").mkdir(parents=True)
            (gdir / "scripts/isle/ui").mkdir(parents=True)
            (gdir / "scripts/isle/facilities").mkdir(parents=True)

            # Trigger M2 instance uniform + signed pow
            (gdir / "project.godot").write_text(
                '[display]\nwindow/size/viewport_width=1320\nwindow/size/viewport_height=828\n'
                '[rendering]\nrenderer/rendering_method="forward_plus"\n'
                'renderer/rendering_method.web="gl_compatibility"\n'
                'textures/canvas_textures/default_texture_filter=0\n',
                encoding="utf-8",
            )
            (gdir / "shaders/bad.gdshader").write_text(
                "shader_type spatial;\ninstance uniform float bad_u = 1.0;\n"
                "void fragment() { float x = pow(a - b, 2.0); }\n",
                encoding="utf-8",
            )
            m2_errs = linter.check_m2_pixel_viewport_and_font_contract(vroot)
            self.assertTrue(any("instance uniform" in e for e in m2_errs), m2_errs)
            self.assertTrue(any("potentially signed pow" in e for e in m2_errs), m2_errs)

            # Trigger M6 identifier bypass on user://, inst_uid, mvpm, 19770
            (gdir / "scripts/valley_pocket_ui_theme.gd").write_text(
                "class PocketKeyButton extends Button:\n\tfunc _get_minimum_size() -> Vector2:\n\t\treturn custom_minimum_size\n",
                encoding="utf-8",
            )
            (gdir / "scripts/isle/ui/bad_ui.gd").write_text(
                'extends Control\nconst BAD_A := "user://isle.json"\nconst BAD_B := "inst_uid"\nconst BAD_C := "mvpm"\nconst BAD_D := "19770"\n',
                encoding="utf-8",
            )
            m6_errs = linter.check_m6_consumer_ui_anti_slop_and_keycaps(vroot)
            for token in ("user://", "inst_uid", "mvpm", "19770"):
                self.assertTrue(any(token in e for e in m6_errs), f"M6 missed {token}: {m6_errs}")

            # Trigger M8 guards: tool durability_max > 0, MILES_CATALOG sell_price > 0, retired ID, recipe FK, MODAL_DEFS > 33, APPS > 16
            (gdir / "assets/isle_data/items_core.json").write_text(
                json.dumps(
                    {
                        "items": {
                            "tool_bad_axe": {"category": "tool", "durability_max": 40, "sell_price": 0},
                            "nook_miles_ticket": {"category": "ticket", "sell_price": 500},
                            "tool_slingshot": {"category": "tool", "durability_max": 0, "sell_price": 0},
                        }
                    }
                ),
                encoding="utf-8",
            )
            (gdir / "assets/isle_data/recipes_diy.json").write_text(
                json.dumps({"recipes": [{"id": "diy_bad", "output_id": "nonexistent_out", "ingredients": {"nonexistent_ing": 1}}]}),
                encoding="utf-8",
            )
            for fn_e, body_e in (
                ("nook_miles.json", {"milestones": [], "miles_plus_pool": [], "arrival_guide_steps": []}),
                ("critters_fish.json", {"fish": []}),
                ("critters_bugs.json", {"bugs": []}),
                ("critters_sea.json", {"sea_creatures": []}),
                ("clothing_m5.json", {"garments": []}),
                ("m6_eval_concert.json", {"songs": [], "items": []}),
                ("m7_flora_farm_cafe.json", {"items": {}, "cooking_recipes": []}),
                ("m8_seasonal_events.json", {"items": {}, "diy_recipes": [], "events": []}),
                ("villagers_pool.json", {"villagers": []}),
            ):
                (gdir / "assets/isle_data" / fn_e).write_text(json.dumps(body_e), encoding="utf-8")

            (gdir / "scripts/isle/facilities/isle_nook_stop.gd").write_text(
                'const MILES_CATALOG: Array[Dictionary] = [\n\t{"id": "t", "item_id": "nook_miles_ticket"},\n]\n',
                encoding="utf-8",
            )
            modal_lines = [f'\t"m{i}": ["res://scripts/isle/ui/missing_{i}.gd", "M{i}"],' for i in range(34)]
            (gdir / "scripts/isle/ui/isle_ui_root.gd").write_text(
                "const MODAL_DEFS: Dictionary = {\n" + "\n".join(modal_lines) + "\n}\n",
                encoding="utf-8",
            )
            app_lines = [f'\t{{"id": "a{i}"}},' for i in range(17)]
            (gdir / "scripts/isle/ui/isle_nook_phone.gd").write_text(
                "const APPS := [\n" + "\n".join(app_lines) + "\n]\n",
                encoding="utf-8",
            )
            m8_errs = linter.check_m8_isle_data_and_modal_registry_contract(vroot)
            for expected_frag in (
                "durability_max=40",
                "sell_price=500",
                "tool_slingshot",
                "nonexistent_out",
                "nonexistent_ing",
                "exceeds cap 33",
                "exceeds cap 16",
            ):
                self.assertTrue(
                    any(expected_frag in e for e in m8_errs),
                    f"M8 missed '{expected_frag}': {m8_errs}",
                )


if __name__ == "__main__":
    unittest.main()
