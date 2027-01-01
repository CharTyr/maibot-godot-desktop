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
from maibot_plugin.maivalley_companion.bridge import GatewayRpcError, _GatewaySession  # noqa: E402
from mai_valley_resident_sdk import (  # noqa: E402
    MaiValleyResidentClient,
    MaiValleyResidentError,
    _parse_valid_port,
)
from mai_valley_ws_relay import (  # noqa: E402
    MAX_TCP_PENDING_LINES,
    TCP_WRITE_BUFFER_CAP,
    MaiValleyWsRelayHub,
    _TcpStream,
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

    async def test_slow_tcp_writer_does_not_block_responses_or_game_close(self) -> None:
        hub = MaiValleyWsRelayHub(ws_port=0, tcp_port=0, idle_ping_s=0.0)
        await hub.start()
        self.addAsyncCleanup(hub.close)
        _, game_reader, game = await _open_raw_ws(hub.ws_port)
        self.addCleanup(game.close)

        async def connect():
            reader, writer = await asyncio.open_connection("127.0.0.1", hub.tcp_port)
            self.addCleanup(writer.close)
            _, msg = await _read_server_ws_frame(game_reader)
            return reader, json.loads(msg)["stream_id"]

        def reply(sid, value):
            body = {"_ws_mux": "rpc", "stream_id": sid, "payload": {"result": value}}
            return _encode_client_ws_frame(1, json.dumps(body).encode())

        _, slow_id = await connect()
        fast, fast_id = await connect()
        slow = hub._tcp_clients[slow_id]
        stalled = asyncio.Event()

        async def block_drain():
            stalled.set()
            await asyncio.Event().wait()

        slow.writer.drain = block_drain
        game.write(reply(slow_id, 1))
        await asyncio.wait_for(stalled.wait(), timeout=1.0)
        close = json.dumps({"_ws_mux": "close", "stream_id": fast_id}).encode()
        game.write(reply(fast_id, 1) + reply(fast_id, 2) + _encode_client_ws_frame(1, close))
        data = await asyncio.wait_for(fast.read(), timeout=0.5)
        self.assertEqual([json.loads(line)["result"] for line in data.splitlines()], [1, 2])
        self.assertFalse(slow.writer.is_closing())

        with self.assertLogs(level="WARNING") as log:
            game.write(reply(slow_id, 2) * (MAX_TCP_PENDING_LINES + 1))
            _, msg = await _read_server_ws_frame(game_reader)
        self.assertIn("overflow", log.output[0])
        self.assertEqual(json.loads(msg), {"_ws_mux": "close", "stream_id": slow_id})
        self.assertLessEqual(slow.queue.qsize(), MAX_TCP_PENDING_LINES)
        self.assertNotIn(slow_id, hub._tcp_clients)

    async def test_stalled_sender_aborts_on_drain_timeout(self) -> None:
        writer = mock.Mock()
        writer.is_closing.return_value = False
        writer.transport.get_write_buffer_size.return_value = 0
        writer.drain = mock.AsyncMock(side_effect=asyncio.TimeoutError)
        stream = _TcpStream("s1", writer, mock.Mock())
        self.assertTrue(stream.enqueue(1))
        with self.assertLogs(level="WARNING"):
            await stream.send()
        writer.transport.abort.assert_called_once()
        writer.close.assert_called_once()

    async def test_queue_budget_counts_transport_bytes_and_keeps_large_single_replies(self) -> None:
        writer = mock.Mock()
        writer.is_closing.return_value = False
        writer.transport.get_write_buffer_size.return_value = 0
        stream = _TcpStream("s1", writer, mock.Mock())
        self.assertTrue(stream.enqueue("x" * (TCP_WRITE_BUFFER_CAP + 1)))
        with self.assertLogs(level="WARNING"):
            self.assertFalse(stream.enqueue(1))
        writer.transport.abort.assert_called_once()
        self.assertEqual(stream.queue.qsize(), 1)

        stream = _TcpStream("s2", writer, mock.Mock())
        writer.transport.get_write_buffer_size.return_value = TCP_WRITE_BUFFER_CAP - 4
        self.assertTrue(stream.enqueue(1))
        self.assertTrue(stream.enqueue(2))
        with self.assertLogs(level="WARNING"):
            self.assertFalse(stream.enqueue(3))
        self.assertEqual(stream.pending_bytes, 4)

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


class TestResidentFrames(unittest.TestCase):
    def _clients(self):
        return (
            MaiValleyResidentClient(timeout=0.08),
            _GatewaySession("127.0.0.1", 19780, timeout_s=0.08),
        )

    def test_split_utf8_interleaved_notifications_and_buffered_reply(self) -> None:
        class ScanBuffer(bytearray):
            scanned = 0

            def find(self, sub, start=0):
                pos = super().find(sub, start)
                self.scanned += (pos + 1 if pos >= 0 else len(self)) - start
                return pos

        wake = b'{"method":"wake"}\n'
        response = '{"id":1,"result":"麦麦"}\n'.encode()
        tail = wake + b'{"id":2,"result":42}\n'
        for cli in self._clients():
            with self.subTest(client=type(cli)):
                cli._buf = ScanBuffer()
                sock = cli._sock = mock.Mock()
                sock.recv.side_effect = [wake, *[bytes([b]) for b in response[:-1]], response[-1:] + tail]
                self.assertEqual(cli.call("first"), "麦麦")
                self.assertEqual(cli.call("second"), 42)
                self.assertEqual(cli._buf.scanned, len(wake + response + tail))

    def test_deadline_survives_notifications_and_dripping_fragments(self) -> None:
        for chunk in (b'{"method":"wake"}\n', b"x"):
            for cli in self._clients():
                with self.subTest(client=type(cli), chunk=chunk):
                    now = 0.0

                    def recv(size):
                        nonlocal now
                        now += 0.03
                        self.assertLessEqual(now, 0.09)
                        return chunk

                    sock = cli._sock = mock.Mock()
                    sock.recv.side_effect = recv
                    with mock.patch.object(time, "monotonic", lambda: now):
                        with self.assertRaises((TimeoutError, GatewayRpcError)) as cm:
                            cli.call("self.observe")
                    if isinstance(cm.exception, GatewayRpcError):
                        self.assertEqual(cm.exception.reason, "timeout")
                    self.assertEqual(sock.recv.call_count, 3)
                    read_timeouts = [c.args[0] for c in sock.settimeout.call_args_list if isinstance(c.args[0], float)]
                    self.assertAlmostEqual(read_timeouts[-1], 0.02)
                    self.assertIsNone(cli._sock)

    def test_frame_limit_even_when_terminator_arrives_with_excess_byte(self) -> None:
        for cli in self._clients():
            with self.subTest(client=type(cli)), mock.patch(cli.__module__ + ".MAX_LINE_BYTES", 32):
                sock = cli._sock = mock.Mock()
                sock.recv.side_effect = [b"x" * 32, b"x\n"]
                with self.assertRaises((MaiValleyResidentError, GatewayRpcError)) as cm:
                    cli.call("self.observe")
                self.assertEqual(cm.exception.code, -32700)
                self.assertIsNone(cli._sock)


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

    def test_singleplayer_tend_extended_and_legacy_wire_payloads(self) -> None:
        recorded: list[dict] = []

        def _capture(conn: socket.socket, _stop: threading.Event) -> None:
            buf = b""
            while True:
                chunk = conn.recv(4096)
                if not chunk:
                    return
                buf += chunk
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    req = json.loads(line.decode("utf-8"))
                    recorded.append(req)
                    reply = json.dumps({"jsonrpc": "2.0", "id": req["id"], "result": {"ok": True}}) + "\n"
                    conn.sendall(reply.encode("utf-8"))

        srv = _FakeTcpServer(_capture)
        try:
            with MaiValleyResidentClient(port=srv.port, timeout=2.0) as cli:
                cli.lease_id = "lease_clover_1"
                # Legacy tend backward compatibility
                self.assertTrue(cli.tend("tree_01", task="chop_tree", request_id="t_legacy")["ok"])
                # Extended tend for crop, flower, habitat (feed/clean), gyroid (tune)
                self.assertTrue(
                    cli.tend(target_kind="crop", op="water", target_uid="crop_1", request_id="t_crop")["ok"]
                )
                self.assertTrue(
                    cli.tend(target_kind="flower", op="water", target_uid="flower_1", request_id="t_flower")["ok"]
                )
                self.assertTrue(
                    cli.tend(
                        target_kind="habitat", op="feed", target_uid="rf_0010", room="main", request_id="t_hab_f"
                    )["ok"]
                )
                self.assertTrue(
                    cli.tend(
                        target_kind="habitat", op="clean", target_uid="rf_0010", room="main", request_id="t_hab_c"
                    )["ok"]
                )
                self.assertTrue(
                    cli.tend(
                        target_kind="gyroid",
                        op="tune",
                        target_uid="rf_0011",
                        pattern_idx=2,
                        pitch_semi=-3,
                        muted=False,
                        room="main",
                        request_id="t_gyr",
                    )["ok"]
                )
                # Invalid parameters rejected locally
                for bad_kwargs in (
                    {"target_kind": "tree", "op": "water", "target_uid": "x"},
                    {"target_kind": "gyroid", "op": "feed", "target_uid": "rf_1"},
                    {"target_kind": "habitat", "op": "tune", "target_uid": "rf_1"},
                    {"target_kind": "crop", "op": "clean", "target_uid": "c_1"},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": ""},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pattern_idx": -1},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pattern_idx": 4},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pattern_idx": True},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pitch_semi": 1},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pitch_semi": -2},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pitch_semi": False},
                    {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "muted": "yes"},
                ):
                    with self.assertRaises(ValueError, msg=f"expected ValueError for {bad_kwargs}"):
                        cli.tend(request_id="t_bad", **bad_kwargs)

            self.assertEqual(len(recorded), 6)
            self.assertEqual(recorded[0]["params"]["verb"], "tend")
            self.assertEqual(recorded[0]["params"]["args"], {"pid": "tree_01", "task": "chop_tree"})
            self.assertEqual(
                recorded[5]["params"]["args"],
                {
                    "target_kind": "gyroid",
                    "op": "tune",
                    "target_uid": "rf_0011",
                    "pattern_idx": 2,
                    "pitch_semi": -3,
                    "muted": False,
                    "room": "main",
                },
            )
        finally:
            srv.close()

    def test_singleplayer_new_verbs_wire_payloads_and_validation(self) -> None:
        recorded: list[dict] = []

        def _capture(conn: socket.socket, _stop: threading.Event) -> None:
            buf = b""
            while True:
                chunk = conn.recv(4096)
                if not chunk:
                    return
                buf += chunk
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    req = json.loads(line.decode("utf-8"))
                    recorded.append(req)
                    reply = json.dumps({"jsonrpc": "2.0", "id": req["id"], "result": {"ok": True}}) + "\n"
                    conn.sendall(reply.encode("utf-8"))

        srv = _FakeTcpServer(_capture)
        try:
            with MaiValleyResidentClient(port=srv.port, timeout=2.0) as cli:
                cli.lease_id = "lease_clover_2"
                # 1. share_meal
                self.assertTrue(cli.share_meal("serve", "main", "0", request_id="sm_1")["ok"])
                self.assertTrue(cli.share_meal("eat", "main", "rf_0020", request_id="sm_2")["ok"])
                self.assertTrue(cli.share_meal("invite", "main", "rf_0020", request_id="sm_3")["ok"])
                with self.assertRaises(ValueError):
                    cli.share_meal("cook", "main", "0", request_id="sm_bad1")
                with self.assertRaises(ValueError):
                    cli.share_meal("serve", "main", "", request_id="sm_bad2")
                with self.assertRaises(ValueError):
                    cli.share_meal("serve", "main", "0", x2=True, request_id="sm_bad3")

                # 2. social_cue
                self.assertTrue(cli.social_cue("show", ref_uid="rf_0001", note="刚做好的茶桌", request_id="sc_1")["ok"])
                self.assertTrue(cli.social_cue("invite", ref_uid="rf_0001", request_id="sc_2")["ok"])
                self.assertTrue(cli.social_cue("respond", ref_uid="invite_1", accept=True, request_id="sc_3")["ok"])
                self.assertTrue(
                    cli.social_cue("frame_photo", ref_uid="photo_20260401.png", wall_mount=True, request_id="sc_4")["ok"]
                )
                with self.assertRaises(ValueError):
                    cli.social_cue("respond", ref_uid="invite_1", request_id="sc_bad1")
                with self.assertRaises(ValueError):
                    cli.social_cue("frame_photo", ref_uid="", request_id="sc_bad2")
                with self.assertRaises(ValueError):
                    cli.social_cue("frame_photo", ref_uid="photo_1.png", wall_mount="yes", request_id="sc_bad3")  # type: ignore[arg-type]

                # 3. sketch_studio
                self.assertTrue(cli.sketch_studio("inspect", "sk_1", request_id="sk_1")["ok"])
                self.assertTrue(cli.sketch_studio("inspect", request_id="sk_list")["ok"])
                self.assertTrue(
                    cli.sketch_studio("comment", "sk_1", expected_rev=2, note="靠背加高一格", request_id="sk_2")["ok"]
                )
                self.assertTrue(
                    cli.sketch_studio("revise", "sk_1", expected_rev=2, delta={"set_voxels": []}, request_id="sk_3")["ok"]
                )
                self.assertTrue(cli.sketch_studio("craft", "sk_1", expected_rev=2, request_id="sk_4")["ok"])
                with self.assertRaises(ValueError):
                    cli.sketch_studio("comment", "", note="hi", request_id="sk_bad1")
                with self.assertRaises(ValueError):
                    cli.sketch_studio("revise", "sk_1", expected_rev=0, delta={}, request_id="sk_bad2")
                with self.assertRaises(ValueError):
                    cli.sketch_studio("revise", "sk_1", delta="bad", request_id="sk_bad3")  # type: ignore[arg-type]

                # 4. curate_space
                self.assertTrue(
                    cli.curate_space(
                        "curate_exhibit", {"slot_id": "exhibit_plinth_0", "source": "pocket", "slot": 0}, request_id="cs_1"
                    )["ok"]
                )
                self.assertTrue(
                    cli.curate_space("admire_exhibit", {"slot_id": "exhibit_plinth_0"}, request_id="cs_2")["ok"]
                )
                self.assertTrue(
                    cli.curate_space("propose_room_layout", {"room_id": "main", "ops": []}, request_id="cs_3")["ok"]
                )
                self.assertTrue(
                    cli.curate_space("advise_renovation", {"draft_id": "draft_1", "note": "窗景很通透"}, request_id="cs_4")["ok"]
                )
                self.assertTrue(
                    cli.curate_space("set_cabin_theme", {"theme_id": "forest_tea"}, request_id="cs_5")["ok"]
                )
                with self.assertRaises(ValueError):
                    cli.curate_space("plaza_say", {}, request_id="cs_bad1")
                with self.assertRaises(ValueError):
                    cli.curate_space("set_cabin_theme", "bad", request_id="cs_bad2")  # type: ignore[arg-type]

            verbs_sent = [r["params"]["verb"] for r in recorded]
            self.assertEqual(
                verbs_sent,
                [
                    "share_meal", "share_meal", "share_meal",
                    "social_cue", "social_cue", "social_cue", "social_cue",
                    "sketch_studio", "sketch_studio", "sketch_studio", "sketch_studio", "sketch_studio",
                    "curate_space", "curate_space", "curate_space", "curate_space", "curate_space",
                ],
            )
            self.assertEqual(recorded[6]["params"]["args"], {"op": "frame_photo", "ref_uid": "photo_20260401.png", "wall_mount": True})
            self.assertEqual(recorded[16]["params"]["args"], {"op": "set_cabin_theme", "payload": {"theme_id": "forest_tea"}})
        finally:
            srv.close()


    def test_sdk_observe_verifies_identity_and_epoch_before_caching_control_gen(self) -> None:
        """R2-V: the cached ownership generation must be keyed to the OBSERVED
        (char_id, lease_id, world_epoch) - never to a pre-observation scope."""
        cli = MaiValleyResidentClient(port=1, timeout=0.1)
        cli.char_id = "clover"
        cli.lease_id = "lease_a"
        cli.world_epoch = 7
        seen: list = []

        def _fake_call(method, params=None, **_kw):
            seen.append((method, params))
            return {"ok": True, "char_id": "clover", "world_epoch": 9, "control_gen": 42}

        cli.call = _fake_call  # type: ignore[assignment]
        res = cli.observe()
        self.assertTrue(res["ok"])
        self.assertEqual(seen[0][0], "self.observe")
        self.assertEqual(cli.world_epoch, 9, "observe must update world_epoch before caching")
        self.assertEqual(cli.control_gen, 42)
        self.assertEqual(cli.scoped_control_gen(epoch=9), 42)
        self.assertIsNone(cli.scoped_control_gen(epoch=7), "a generation may never leak across epochs")
        self.assertIsNone(cli.scoped_control_gen(lease_id="other_lease"))

        # A hidden reload bumps the epoch again: the previous generation must not survive.
        cli.call = lambda method, params=None, **_kw: {  # type: ignore[assignment]
            "ok": True, "char_id": "clover", "world_epoch": 10, "control_gen": 43,
        }
        cli.observe()
        self.assertEqual(cli.world_epoch, 10)
        self.assertEqual(cli.control_gen, 43)
        self.assertIsNone(cli.scoped_control_gen(epoch=9))

    def test_sdk_observe_identity_mismatch_refuses_and_clears_control_gen(self) -> None:
        """R2-V: an observation for ANOTHER resident must never seed this client's cache."""
        cli = MaiValleyResidentClient(port=1, timeout=0.1)
        cli.char_id = "clover"
        cli.lease_id = "lease_b"
        cli.world_epoch = 3
        cli.call = lambda method, params=None, **_kw: {  # type: ignore[assignment]
            "ok": True, "char_id": "starter_uchi", "world_epoch": 3, "control_gen": 5,
        }
        res = cli.observe()
        self.assertFalse(res["ok"])
        self.assertEqual(res["reason"], "observe_identity_mismatch")
        self.assertIsNone(cli.control_gen)
        self.assertIsNone(cli.scoped_control_gen())

    def test_sdk_reconnect_invalidates_the_cached_control_gen(self) -> None:
        """R2-V: a reconnect / re-auth drops the cached generation so it can never be replayed."""
        cli = MaiValleyResidentClient(port=1, timeout=0.1)
        cli.char_id = "clover"
        cli.lease_id = "lease_c"
        cli.world_epoch = 4
        cli.call = lambda method, params=None, **_kw: {  # type: ignore[assignment]
            "ok": True, "char_id": "clover", "world_epoch": 4, "control_gen": 11,
        }
        cli.observe()
        self.assertEqual(cli.control_gen, 11)
        cli.clear_control_gen()
        self.assertIsNone(cli.control_gen)
        self.assertIsNone(cli.scoped_control_gen())

    def test_mcp_never_silently_replays_an_explicitly_stale_control_gen(self) -> None:
        """R2-L: a stale generation the caller already held is returned verbatim."""
        cached = mock.Mock()
        cached.scoped_control_gen.return_value = 5
        cached.action_submit.return_value = {
            "ok": False, "reason": "stale_control_gen", "require_observe": True,
        }
        res = mcp._submit_with_control_gen(cached, "walk", {"cx": 1, "cz": 2}, "r_cached")
        self.assertEqual(res["reason"], "stale_control_gen")
        cached.observe.assert_not_called()
        self.assertEqual(cached.action_submit.call_count, 1)

        fresh = mock.Mock()
        fresh.scoped_control_gen.return_value = None
        fresh.action_submit.side_effect = [
            {"ok": False, "reason": "stale_control_gen", "require_observe": True},
            {"ok": True, "state": "running"},
        ]
        fresh.observe.return_value = {"ok": True}
        res2 = mcp._submit_with_control_gen(fresh, "walk", {"cx": 1, "cz": 2}, "r_fresh")
        self.assertTrue(res2["ok"])
        self.assertEqual(fresh.observe.call_count, 1, "retry at most ONCE")
        self.assertEqual(fresh.action_submit.call_count, 2)

        strict = mock.Mock()
        strict.scoped_control_gen.return_value = None
        strict.action_submit.return_value = {"ok": False, "reason": "stale_control_gen"}
        res3 = mcp._submit_with_control_gen(strict, "walk", {}, "r_strict")
        self.assertEqual(res3["reason"], "stale_control_gen")
        strict.observe.assert_not_called()

    def test_mcp_partner_wait_action_is_not_wrong_role(self) -> None:
        """R2-U.2: the Partner can wait on its own unified mover walk execution."""
        slot = mcp._SingleSlot("starter_uchi", single_mode=True)
        fake_client = mock.Mock()
        fake_client.activity.return_value = {
            "ok": True,
            "active": False,
            "activity": {},
            "walk_state": "done",
            "execution_id": 7,
            "recent_outcomes": [{"execution_id": 7, "state": "done"}],
        }
        slot.client = fake_client
        res = slot._wait_action({"seconds": 1})
        self.assertTrue(res["ok"])
        self.assertEqual(res["walk_state"], "done")
        self.assertEqual(res["execution_id"], 7)
        self.assertFalse(res["timed_out"])
        self.assertNotEqual(res.get("reason"), "wrong_role")

    def test_sdk_observe_requires_strict_char_id_and_world_epoch(self) -> None:
        """R3-15: a missing / wrong-typed / mismatched identity or a wrong-typed / regressing
        epoch must clear the cached generation and cache NOTHING."""
        def _client() -> MaiValleyResidentClient:
            cli = MaiValleyResidentClient(port=1, timeout=0.1)
            cli.char_id = "clover"
            cli.lease_id = "lease_strict"
            cli.world_epoch = 8
            cli.control_gen = 77
            cli._control_gen_scope = ("clover", "lease_strict", 8)
            return cli

        # 1. missing char_id AND missing world_epoch
        cli = _client()
        cli.call = lambda method, params=None, **_kw: {"ok": True, "control_gen": 99}  # type: ignore[assignment]
        res = cli.observe()
        self.assertFalse(res["ok"])
        self.assertIsNone(cli.control_gen, "a missing identity / epoch must never cache")
        self.assertIsNone(cli.scoped_control_gen())
        self.assertEqual(cli.world_epoch, 8, "a rejected observation must not move the epoch")

        # 2. world_epoch sent as a STRING ("8")
        cli = _client()
        cli.call = lambda method, params=None, **_kw: {  # type: ignore[assignment]
            "ok": True, "char_id": "clover", "world_epoch": "8", "control_gen": 5,
        }
        res = cli.observe()
        self.assertFalse(res["ok"])
        self.assertEqual(res["reason"], "observe_epoch_invalid")
        self.assertIsNone(cli.control_gen)
        self.assertIsNone(cli.scoped_control_gen())

        # 3. char_id as an INT (42) and a REGRESSING epoch are both refused
        cli = _client()
        cli.call = lambda method, params=None, **_kw: {  # type: ignore[assignment]
            "ok": True, "char_id": 42, "world_epoch": 9, "control_gen": 6,
        }
        res = cli.observe()
        self.assertFalse(res["ok"])
        self.assertEqual(res["reason"], "observe_identity_mismatch")
        self.assertIsNone(cli.control_gen)

        cli = _client()
        cli.call = lambda method, params=None, **_kw: {  # type: ignore[assignment]
            "ok": True, "char_id": "clover", "world_epoch": 3, "control_gen": 7,
        }
        res = cli.observe()
        self.assertFalse(res["ok"])
        self.assertEqual(res["reason"], "observe_epoch_invalid")
        self.assertIsNone(cli.control_gen)
        self.assertEqual(cli.world_epoch, 8, "a regressing epoch must never be adopted")

        # positive control: a strictly valid observation still caches
        cli = _client()
        cli.call = lambda method, params=None, **_kw: {  # type: ignore[assignment]
            "ok": True, "char_id": "clover", "world_epoch": 8, "control_gen": 13,
        }
        ok = cli.observe()
        self.assertTrue(ok["ok"])
        self.assertEqual(cli.control_gen, 13)

    def test_mcp_partner_wait_action_pins_execution_id(self) -> None:
        """R3-14: the wait pins a TARGET execution id and matches a terminal state strictly for
        that id, so an execution replaced by a newer one returns `replaced` immediately."""
        slot = mcp._SingleSlot("starter_uchi", single_mode=True)
        fake_client = mock.Mock()
        slot.client = fake_client

        fake_client.activity.return_value = {
            "ok": True, "active": True, "activity": {}, "walk_state": "running",
            "execution_id": 17, "recent_outcomes": [],
        }
        first = slot._wait_action({"seconds": 5})
        self.assertTrue(first["ok"])
        self.assertEqual(first["target_execution_id"], 17)
        self.assertFalse(first["terminal"])

        # exec 17 was replaced by exec 18: waiting for the PINNED 17 must return `replaced` NOW.
        fake_client.activity.return_value = {
            "ok": True, "active": True, "activity": {}, "walk_state": "running",
            "execution_id": 18,
            "recent_outcomes": [{"execution_id": 17, "state": "replaced"}],
        }
        second = slot._wait_action({"seconds": 5}, 17)
        self.assertTrue(second["ok"])
        self.assertEqual(second["walk_state"], "replaced")
        self.assertTrue(second["terminal"])
        self.assertEqual(second["execution_id"], 17)

        # An EXPLICIT execution_id pins the same way on the very first poll.
        explicit = slot._wait_action({"seconds": 5, "execution_id": 17})
        self.assertEqual(explicit["target_execution_id"], 17)
        self.assertEqual(explicit["walk_state"], "replaced")
        self.assertTrue(explicit["terminal"])

        # A finished pinned execution reports its own terminal state.
        fake_client.activity.return_value = {
            "ok": True, "active": False, "activity": {}, "walk_state": "done",
            "execution_id": 18,
            "recent_outcomes": [{"execution_id": 17, "state": "replaced"}, {"execution_id": 18, "state": "done"}],
        }
        third = slot._wait_action({"seconds": 5}, 18)
        self.assertEqual(third["walk_state"], "done")
        self.assertTrue(third["terminal"])

    def test_mcp_partner_wait_polls_off_lock_and_is_cancellable(self) -> None:
        """R3-14: the partner wait polls on the cancellable worker thread and holds the slot lock
        ONLY around each individual RPC - never across a sleep / loop."""
        resident = mcp.Resident.__new__(mcp.Resident)
        resident.companion_mode = False
        lock = threading.RLock()
        polls = {"n": 0}

        class _Slot:
            def __init__(self, terminal_after: int = 2) -> None:
                self.lock = lock
                self.client = object()
                self.terminal_after = terminal_after

            def call(self, name, args, target_exec_id=-1):
                with self.lock:
                    polls["n"] += 1
                    return {
                        "ok": True, "activity": {}, "walk_state": "running",
                        "execution_id": 21, "target_execution_id": 21,
                        "recent_outcomes": [], "terminal": polls["n"] >= self.terminal_after,
                        "timed_out": False,
                    }

        class _Cancel:
            def __init__(self) -> None:
                self.event = threading.Event()
                self.calls = 0
                self.lock_held_during_sleep = False

            def wait(self, timeout):
                self.calls += 1
                if not lock.acquire(blocking=False):
                    self.lock_held_during_sleep = True
                else:
                    lock.release()
                return self.event.wait(min(timeout, 0.05))

            def is_set(self):
                return self.event.is_set()

            def set(self):
                self.event.set()

        cancel = _Cancel()
        initial = {
            "ok": True, "activity": {}, "walk_state": "running", "execution_id": 21,
            "target_execution_id": 21, "recent_outcomes": [], "terminal": False, "timed_out": False,
        }
        slot = _Slot()
        result = resident.wait({"seconds": 5}, cancel, initial, slot.client, slot)
        self.assertTrue(result["ok"])
        self.assertTrue(result["terminal"])
        self.assertEqual(polls["n"], 2, "the terminal poll is the last one")
        self.assertGreaterEqual(cancel.calls, 1)
        self.assertFalse(cancel.lock_held_during_sleep, "the slot lock must never be held across a worker sleep")

        # Cancellation: the worker returns `cancelled` immediately.
        cancel2 = _Cancel()
        slot2 = _Slot(terminal_after=10 ** 9)
        polls["n"] = 0
        forever = {
            "ok": True, "activity": {}, "walk_state": "running", "execution_id": 22,
            "target_execution_id": 22, "recent_outcomes": [], "terminal": False, "timed_out": False,
        }
        threading.Timer(0.15, cancel2.set).start()
        cancelled = resident.wait({"seconds": 30}, cancel2, forever, slot2.client, slot2)
        self.assertFalse(cancelled["ok"])
        self.assertEqual(cancelled["reason"], "cancelled")

    def test_mcp_wait_action_validates_the_selected_resident(self) -> None:
        """R3-08: strict per-resident `wait_action` args - Clover needs a non-empty `action_id`
        (never a worker KeyError) and the Partner accepts an optional non-negative `execution_id`."""
        clover = mcp._SingleSlot("clover", single_mode=False)
        self.assertIsNone(clover.validate_wait_action_args({"action_id": "abc", "seconds": 5}))
        bad = clover.validate_wait_action_args({"seconds": 5})
        self.assertEqual(bad["reason"], "invalid_params")
        empty = clover.validate_wait_action_args({"action_id": "   "})
        self.assertEqual(empty["reason"], "invalid_params")
        self.assertEqual(clover.validate_wait_action_args({"action_id": 42})["reason"], "invalid_params")

        partner = mcp._SingleSlot("starter_uchi", single_mode=False)
        self.assertIsNone(partner.validate_wait_action_args({"seconds": 0}))
        self.assertIsNone(partner.validate_wait_action_args({"seconds": 5, "execution_id": 17}))
        self.assertEqual(partner.validate_wait_action_args({"execution_id": -1})["reason"], "invalid_params")
        self.assertEqual(partner.validate_wait_action_args({"execution_id": "17"})["reason"], "invalid_params")
        self.assertEqual(partner.validate_wait_action_args({"execution_id": True})["reason"], "invalid_params")

    def test_mcp_both_mode_partner_wait_action_is_not_wrong_role(self) -> None:
        """R3-08: under `MAIVALLEY_RESIDENT=both` a Partner `wait_action` never hits the legacy
        `wrong_role` fence, and a Clover wait without `action_id` returns `invalid_params`."""
        requests = "\n".join(
            [
                json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": {}}),
                json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {
                    "name": "wait_action", "arguments": {"resident": "starter_uchi", "seconds": 0}}}),
                json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {
                    "name": "wait_action", "arguments": {"resident": "clover", "seconds": 0}}}),
                json.dumps({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {
                    "name": "try_on", "arguments": {"resident": "starter_uchi", "item_id": "x", "stock_id": "y"}}}),
            ]
        ) + "\n"
        env = dict(os.environ, MAIVALLEY_RESIDENT="both")
        proc = subprocess.run(
            [sys.executable, "-B", str(TOOLS_DIR / "mai_valley_mcp.py")],
            input=requests, capture_output=True, text=True, env=env, timeout=15, check=True,
        )
        resps = [json.loads(ln) for ln in proc.stdout.strip().splitlines() if ln.strip()]
        self.assertEqual(len(resps), 4)
        tools = {t["name"] for t in resps[0]["result"]["tools"]}
        self.assertIn("wait_action", tools)
        wait_schema = next(t for t in resps[0]["result"]["tools"] if t["name"] == "wait_action")
        self.assertIn("execution_id", wait_schema["inputSchema"]["properties"])
        partner_wait = json.loads(resps[1]["result"]["content"][0]["text"])
        self.assertNotEqual(partner_wait.get("reason"), "wrong_role")
        clover_missing = json.loads(resps[2]["result"]["content"][0]["text"])
        self.assertFalse(clover_missing["ok"])
        self.assertEqual(clover_missing["reason"], "invalid_params")
        # The hero-only try_on fence still answers `wrong_role` for the partner.
        try_on = json.loads(resps[3]["result"]["content"][0]["text"])
        self.assertEqual(try_on["reason"], "wrong_role")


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

    def test_m4b_singleplayer_3way_parity_and_no_mp_verbs(self) -> None:
        vroot = TOOLS_DIR.parent
        gw_path = vroot / "godot/scripts/isle/agents/isle_resident_gateway.gd"
        gw_txt = gw_path.read_text(encoding="utf-8")

        # 1. M4b linter must pass with 0 errors on real tree
        m4_errs = linter.check_m4_catalog_capability_rpc_sdk_parity(vroot)
        self.assertEqual(m4_errs, [], f"M4b parity errors: {m4_errs}")

        # 2. All consolidated capabilities (5 singleplayer + tabletop + Phase 4A/4B multi-home/indoor/renovation) must exist with exact schema parity
        expected_verbs = {
            "tend", "share_meal", "social_cue", "sketch_studio", "curate_space", "tabletop",
            "home_invite", "home_respond", "move_home", "renovation",
            "enter_home", "leave_home", "go_room", "sit", "read_book",
        }
        self.assertEqual(set(MaiValleyResidentClient.ISLE_VERB_SCHEMAS.keys()), expected_verbs)
        self.assertEqual(set(mcp.VERB_SCHEMAS.keys()), expected_verbs)
        self.assertEqual(MaiValleyResidentClient.ISLE_VERB_SCHEMAS, mcp.VERB_SCHEMAS)
        for v in expected_verbs:
            self.assertIn(f'"{v}"', gw_txt)
            self.assertTrue(hasattr(MaiValleyResidentClient, v), f"SDK missing {v}")

        # 3. MP P1 verbs (plaza_say / plaza_walk) MUST NOT be added
        all_mcp_verbs = set(mcp._verbs_for("both"))
        for forbidden_mp in ("plaza_say", "plaza_walk"):
            self.assertNotIn(f'"{forbidden_mp}"', gw_txt)
            self.assertNotIn(forbidden_mp, all_mcp_verbs)
            self.assertFalse(hasattr(MaiValleyResidentClient, forbidden_mp))

        # 4. Verify W0-1, W0-4, and G1/G8/G11 observation hooks in gateway source
        self.assertIn('reason": "player_only_unlock"', gw_txt)
        self.assertIn("get_creator_item_ids(cid)", gw_txt)
        for obs_key in (
            '"forecast_3d"',
            '"moon_phase"',
            '"is_full_moon"',
            '"tide_level"',
            '"lake_mist_mix"',
            '"pending_invite"',
            '"active_theme"',
            '"room_drafts"',
        ):
            self.assertIn(obs_key, gw_txt, f"gateway missing observe hook {obs_key}")

    def test_mcp_singleplayer_roles_validation_and_observe_hooks(self) -> None:
        clover_verbs = mcp._verbs_for("clover")
        uchi_verbs = mcp._verbs_for("starter_uchi")
        both_verbs = mcp._verbs_for("both")

        # Hero-only vs Shared role exposure
        self.assertIn("tend", clover_verbs)
        self.assertIn("share_meal", clover_verbs)
        self.assertNotIn("tend", uchi_verbs)
        self.assertNotIn("share_meal", uchi_verbs)
        for shared_v in ("social_cue", "sketch_studio", "curate_space"):
            self.assertIn(shared_v, clover_verbs)
            self.assertIn(shared_v, uchi_verbs)
            self.assertIn(shared_v, both_verbs)

        # Strict per-op role & schema fences in MCP validate_verb_args / _SingleSlot.call
        clover_slot = mcp._SingleSlot("clover", single_mode=True)
        uchi_slot = mcp._SingleSlot("starter_uchi", single_mode=True)
        clover_cli = mock.Mock()
        clover_cli.action_submit.return_value = {"ok": True}
        uchi_cli = mock.Mock()
        uchi_cli.action_submit.return_value = {"ok": True}
        clover_slot.client = clover_cli
        uchi_slot.client = uchi_cli

        # Hero CANNOT call manager-only curate_space ops
        for mgr_op in ("set_cabin_theme", "advise_renovation"):
            r = clover_slot.call("act", {"verb": "curate_space", "args": {"op": mgr_op, "payload": {}}})
            self.assertFalse(r["ok"])
            self.assertEqual(r["reason"], "wrong_role")

        # Manager CANNOT call hero-only ops
        for verb, vargs in (
            ("share_meal", {"op": "serve", "room": "main", "slot_or_uid": "0"}),
            ("tend", {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1"}),
            ("curate_space", {"op": "propose_room_layout", "payload": {"room_id": "main", "ops": []}}),
            ("sketch_studio", {"op": "craft", "sketch_id": "sk_1"}),
            ("social_cue", {"op": "frame_photo", "ref_uid": "photo_1.png"}),
        ):
            r = uchi_slot.call("act", {"verb": verb, "args": vargs})
            self.assertFalse(r["ok"], f"expected manager rejection for {verb} {vargs}")
            self.assertEqual(r["reason"], "wrong_role")

        # Extended tend parameter validation in MCP
        bad_pitch = clover_slot.call(
            "act",
            {"verb": "tend", "args": {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pitch_semi": 3}},
        )
        self.assertEqual(bad_pitch, {"ok": False, "reason": "invalid_pitch_semi"})
        bad_pat = clover_slot.call(
            "act",
            {"verb": "tend", "args": {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "pattern_idx": 5}},
        )
        self.assertEqual(bad_pat, {"ok": False, "reason": "invalid_pattern_idx"})
        bad_muted = clover_slot.call(
            "act",
            {"verb": "tend", "args": {"target_kind": "gyroid", "op": "tune", "target_uid": "rf_1", "muted": 1}},
        )
        self.assertEqual(bad_muted, {"ok": False, "reason": "invalid_muted"})
        self.assertEqual(clover_cli.action_submit.call_count, 0)
        self.assertEqual(uchi_cli.action_submit.call_count, 0)

        # Valid role-matched calls pass through cleanly
        ok_gyr = clover_slot.call(
            "act",
            {
                "verb": "tend",
                "args": {
                    "target_kind": "gyroid",
                    "op": "tune",
                    "target_uid": "rf_1",
                    "pattern_idx": 3,
                    "pitch_semi": 7,
                    "muted": False,
                },
            },
        )
        self.assertTrue(ok_gyr["ok"])
        ok_theme = uchi_slot.call(
            "act",
            {"verb": "curate_space", "args": {"op": "set_cabin_theme", "payload": {"theme_id": "forest_tea"}}},
        )
        self.assertTrue(ok_theme["ok"])
        self.assertEqual(clover_cli.action_submit.call_count, 1)
        self.assertEqual(uchi_cli.action_submit.call_count, 1)

        # MCP observe surfaces G8 environment & G1/G11 scene hooks
        uchi_cli.observe.return_value = {
            "isle": {
                "environment": {
                    "forecast_3d": [{"day_offset": 0, "sky": "clear"}],
                    "moon_phase": 0.5,
                    "is_full_moon": True,
                    "tide_level": 0.62,
                    "lake_mist_mix": 0.0,
                },
                "scene": {
                    "site": "outdoors",
                    "pending_invite": {"invite_id": "invite_1", "kind": "dine", "ttl": 45, "ttl_sec": 45},
                    "cabin": {"active_theme": {"id": "forest_tea", "title": "林间茶席"}},
                    "room_drafts": [{"id": "rdraft_1", "room_id": "main"}],
                },
                "exhibition": {"season_key": "2026_spring", "slots": {}},
                "sketches": [{"id": "sk_1", "rev": 1}],
            }
        }
        view = uchi_slot.read("observe")
        self.assertTrue(view["ok"])
        self.assertEqual(view["environment"]["moon_phase"], 0.5)
        self.assertTrue(view["environment"]["is_full_moon"])
        self.assertEqual(view["environment"]["tide_level"], 0.62)
        self.assertEqual(view["environment"]["lake_mist_mix"], 0.0)
        self.assertEqual(len(view["environment"]["forecast_3d"]), 1)
        self.assertEqual(view["pending_invite"]["ttl"], 45)
        self.assertEqual(view["cabin"]["active_theme"]["id"], "forest_tea")
        self.assertEqual(len(view["room_drafts"]), 1)
        self.assertEqual(view["exhibition"]["season_key"], "2026_spring")
        self.assertEqual(len(view["sketches"]), 1)

    def test_sdk_tabletop_payloads_and_validation(self) -> None:
        recorded: list[dict] = []

        def _capture(conn: socket.socket, _stop: threading.Event) -> None:
            buf = b""
            while True:
                chunk = conn.recv(4096)
                if not chunk:
                    return
                buf += chunk
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    req = json.loads(line.decode("utf-8"))
                    recorded.append(req)
                    reply = json.dumps({"jsonrpc": "2.0", "id": req["id"], "result": {"ok": True}}) + "\n"
                    conn.sendall(reply.encode("utf-8"))

        srv = _FakeTcpServer(_capture)
        try:
            with MaiValleyResidentClient(port=srv.port, timeout=2.0) as cli:
                cli.lease_id = "lease_clover_tt"
                self.assertTrue(cli.tabletop("list_boxes", request_id="tt_1")["ok"])
                self.assertTrue(cli.tabletop("inspect_box", box_id="box_tidebridge_v1", request_id="tt_2")["ok"])
                self.assertTrue(
                    cli.tabletop(
                        "open_table",
                        box_id="box_tidebridge_v1",
                        game_id="tide_beacon_race",
                        play_mode="rules",
                        request_id="tt_3",
                    )["ok"]
                )
                self.assertTrue(
                    cli.tabletop("join_table", table_id="tbl_0001", role="spectator", request_id="tt_4")["ok"]
                )
                self.assertTrue(
                    cli.tabletop("respond_invite", invite_id="inv_0001", accept=True, role="seat", request_id="tt_5")[
                        "ok"
                    ]
                )
                self.assertTrue(
                    cli.tabletop(
                        "act",
                        table_id="tbl_0001",
                        req_id="move_1",
                        expected_rev=1,
                        control_gen=0,
                        action={"op": "roll_dice", "die_id": "tide_weather_die"},
                        request_id="tt_6",
                    )["ok"]
                )
                # Auto-generated request_id works when omitted
                self.assertTrue(cli.tabletop("list_tables")["ok"])

                # Local validation catches invalid ops and missing mandatory act bindings
                for bad_args in (
                    ("unknown_op", {}),
                    ("inspect_box", {}),
                    ("create_box", {"box": "not_a_dict"}),
                    ("respond_invite", {"invite_id": "inv_1", "accept": "yes"}),
                    ("join_table", {"table_id": "tbl_1", "role": "judge"}),
                    ("open_table", {"box_id": "box_1", "play_mode": "chaos"}),
                    ("act", {"table_id": "tbl_1", "expected_rev": 1, "control_gen": 0, "action": {"op": "end_turn"}}),
                    ("act", {"table_id": "tbl_1", "req_id": "r1", "control_gen": 0, "action": {"op": "end_turn"}}),
                    ("act", {"table_id": "tbl_1", "req_id": "r1", "expected_rev": 1, "action": {"op": "end_turn"}}),
                    ("act", {"table_id": "tbl_1", "req_id": "r1", "expected_rev": True, "control_gen": 0, "action": {"op": "end_turn"}}),
                ):
                    with self.assertRaises(ValueError, msg=f"expected ValueError for {bad_args}"):
                        cli.tabletop(bad_args[0], request_id="tt_bad", **bad_args[1])

            self.assertEqual(len(recorded), 7)
            self.assertTrue(all(r["params"]["verb"] == "tabletop" for r in recorded))
            self.assertEqual(
                recorded[5]["params"]["args"],
                {
                    "op": "act",
                    "table_id": "tbl_0001",
                    "req_id": "move_1",
                    "expected_rev": 1,
                    "control_gen": 0,
                    "action": {"op": "roll_dice", "die_id": "tide_weather_die"},
                },
            )
        finally:
            srv.close()

    def test_mcp_tabletop_verb_heartbeat_retains_notifications_and_observe_whitelist(self) -> None:
        # 1. Both clover & starter_uchi expose tabletop verb in MCP
        self.assertIn("tabletop", mcp._verbs_for("clover"))
        self.assertIn("tabletop", mcp._verbs_for("starter_uchi"))
        self.assertIn("tabletop", mcp._verbs_for("both"))
        tools_clover = mcp.tools_for("clover")
        self.assertIn("tabletop", tools_clover["act"]["inputSchema"]["properties"]["verb"]["enum"])
        self.assertIn("tabletop", tools_clover["act"]["description"])

        # 2. MCP validate_verb_args enforces mandatory act fields
        self.assertEqual(
            mcp.validate_verb_args("clover", "tabletop", {"op": "act", "req_id": "r1", "expected_rev": 1, "control_gen": 0, "action": {"op": "end_turn"}}),
            {"ok": False, "reason": "missing_table_id"},
        )
        self.assertEqual(
            mcp.validate_verb_args("clover", "tabletop", {"op": "act", "table_id": "t1", "expected_rev": 1, "control_gen": 0, "action": {"op": "end_turn"}}),
            {"ok": False, "reason": "missing_req_id"},
        )
        self.assertEqual(
            mcp.validate_verb_args("clover", "tabletop", {"op": "act", "table_id": "t1", "req_id": "r1", "control_gen": 0, "action": {"op": "end_turn"}}),
            {"ok": False, "reason": "missing_expected_rev"},
        )
        self.assertEqual(
            mcp.validate_verb_args("clover", "tabletop", {"op": "act", "table_id": "t1", "req_id": "r1", "expected_rev": 1, "action": {"op": "end_turn"}}),
            {"ok": False, "reason": "missing_control_gen"},
        )
        self.assertIsNone(
            mcp.validate_verb_args(
                "starter_uchi",
                "tabletop",
                {"op": "act", "table_id": "t1", "req_id": "r1", "expected_rev": 1, "control_gen": 0, "action": {"op": "end_turn"}},
            )
        )

        # 3. Heartbeat MUST retain tabletop_* and harbor_* notifications (bounded to 24) and return them in read("observe")!
        slot = mcp._SingleSlot("clover", single_mode=True)
        fake_cli = mock.Mock()
        fake_cli.lease_id = "lease_tt_1"
        fake_cli.pending_notifications = mcp.deque(maxlen=64)
        fake_cli.heartbeat.return_value = {"ok": True}
        fake_cli.observe.return_value = {
            "isle": {
                "scene": {"site": "outdoors"},
                "tabletop": {
                    "active_table_id": "tbl_0001",
                    "role": "seat",
                    "game_id": "tide_beacon_race",
                    "play_mode": "rules",
                    "phase": "action",
                    "state_rev": 4,
                    "is_my_turn": True,
                    "control_gen": 0,
                    "legal_action_count": 3,
                    "pending_invites": [{"invite_id": "inv_0009", "table_id": "tbl_0002"}],
                    "known_box_count": 2,
                    "starter_box_ready": True,
                },
            }
        }
        slot.client = fake_cli

        # Push 1 irrelevant passive notification + 26 high-value tabletop/harbor notifications across two heartbeats
        fake_cli.pending_notifications.append(
            {"jsonrpc": "2.0", "method": "resident.wake", "params": {"kind": "ambient_change", "cursor": 1}}
        )
        for i in range(20):
            fake_cli.pending_notifications.append(
                {
                    "jsonrpc": "2.0",
                    "method": "resident.wake",
                    "params": {"kind": "harbor_earshot_batch", "seq": i},
                }
            )
        slot.heartbeat_once()
        # pending_notifications drained, irrelevant dropped, 20 harbor_* retained
        self.assertEqual(len(fake_cli.pending_notifications), 0)
        self.assertEqual(len(slot._retained_notifications), 20)

        # Second heartbeat arrives with 6 more tabletop_* notifications -> bounded to latest 24!
        for j in range(4):
            fake_cli.pending_notifications.append(
                {
                    "jsonrpc": "2.0",
                    "method": "resident.wake",
                    "params": {"kind": "tabletop_turn", "table_id": "tbl_0001", "state_rev": j + 1},
                }
            )
        fake_cli.pending_notifications.append(
            {
                "jsonrpc": "2.0",
                "method": "resident.wake",
                "params": {"kind": "tabletop_invite", "table_id": "tbl_0002", "invite_id": "inv_0009"},
            }
        )
        fake_cli.pending_notifications.append(
            {
                "jsonrpc": "2.0",
                "method": "resident.wake",
                "params": {"kind": "tabletop_ended", "table_id": "tbl_0000", "winner": "seat_0"},
            }
        )
        slot.heartbeat_once()
        self.assertEqual(len(fake_cli.pending_notifications), 0)
        self.assertEqual(len(slot._retained_notifications), mcp.MAX_RETAINED_NOTIFICATIONS)

        # read("observe") surfaces BOTH retained notifications AND the tabletop summary whitelist!
        obs = slot.read("observe")
        self.assertTrue(obs["ok"])
        self.assertIn("tabletop", obs)
        self.assertEqual(obs["tabletop"]["active_table_id"], "tbl_0001")
        self.assertTrue(obs["tabletop"]["is_my_turn"])
        self.assertEqual(obs["tabletop"]["pending_invites"][0]["invite_id"], "inv_0009")
        self.assertEqual(len(obs["notifications"]), mcp.MAX_RETAINED_NOTIFICATIONS)
        kinds = [n["params"]["kind"] for n in obs["notifications"]]
        self.assertNotIn("ambient_change", kinds)
        self.assertIn("tabletop_turn", kinds)
        self.assertIn("tabletop_invite", kinds)
        self.assertIn("tabletop_ended", kinds)
        # Subsequent read("observe") drains retained queue cleanly while tabletop summary stays re-readable!
        obs2 = slot.read("observe")
        self.assertEqual(obs2["notifications"], [])
        self.assertEqual(obs2["tabletop"]["pending_invites"][0]["invite_id"], "inv_0009")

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
            (gdir / "scripts/main_valley_v3.gd").write_text(
                "const VP_W = 442\nconst VP_H = 278\nvar base_ortho_size = 17.375\n"
                "func effective_ortho_size():\n    return base_ortho_size\n"
                "func _snap_camera_to_texel_grid():\n    var texel_world = 1.0\n"
                "func actor_signature(x):\n    return x * 16.0\n",
                encoding="utf-8",
            )
            m2_errs = linter.check_m2_pixel_viewport_and_font_contract(vroot)
            self.assertTrue(any("effective_ortho_size" in e for e in m2_errs), m2_errs)
            self.assertTrue(any("camera snap" in e for e in m2_errs), m2_errs)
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
            modal_lines = [f'\t"m{i}": ["res://scripts/isle/ui/missing_{i}.gd", "M{i}"],' for i in range(35)]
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
                "exceeds cap 34",
                "exceeds cap 16",
            ):
                self.assertTrue(
                    any(expected_frag in e for e in m8_errs),
                    f"M8 missed '{expected_frag}': {m8_errs}",
                )

    def test_mcp_partner_wait_action_unknown_execution_not_fabricated_as_replaced(self) -> None:
        """R4-11: `_SingleSlot._wait_action` must return `unknown_execution` for never-issued or
        evicted execution_ids instead of fabricating `walk_state == 'replaced'`."""
        import mai_valley_mcp as mcp_mod

        slot = mcp_mod._SingleSlot(cid="starter_uchi", single_mode=False, companion_mode=False)
        fake_client = mock.Mock()
        slot.client = fake_client

        # 1. Never-issued execution_id 999999 while live execution is 1 and recent_outcomes is empty.
        fake_client.activity.return_value = {
            "ok": True,
            "active": True,
            "execution_id": 1,
            "walk_state": "running",
            "activity": {"kind": "walk", "state": "running"},
            "destination_cell": [55, 58],
            "recent_outcomes": [],
        }
        unk = slot._wait_action({"execution_id": 999999})
        self.assertFalse(unk["ok"])
        self.assertEqual(unk["reason"], "unknown_execution")
        self.assertNotEqual(unk.get("walk_state"), "replaced")
        self.assertFalse(unk.get("terminal"))

        # 2. Explicitly recorded `replaced` outcome DOES report `replaced`.
        fake_client.activity.return_value = {
            "ok": True,
            "active": True,
            "execution_id": 2,
            "walk_state": "running",
            "activity": {"kind": "walk", "state": "running"},
            "destination_cell": [56, 60],
            "recent_outcomes": [{"execution_id": 1, "state": "replaced", "reason": "replaced"}],
        }
        rep = slot._wait_action({"execution_id": 1})
        self.assertTrue(rep["ok"])
        self.assertEqual(rep["walk_state"], "replaced")
        self.assertTrue(rep["terminal"])

        # 3. Explicitly recorded `done` outcome reports `done`.
        fake_client.activity.return_value = {
            "ok": True,
            "active": False,
            "execution_id": 0,
            "walk_state": "done",
            "activity": {},
            "destination_cell": [],
            "recent_outcomes": [{"execution_id": 2, "state": "done", "reason": ""}],
        }
        done = slot._wait_action({"execution_id": 2})
        self.assertTrue(done["ok"])
        self.assertEqual(done["walk_state"], "done")
        self.assertTrue(done["terminal"])

    def test_mcp_n_resident_tools_validation_and_both_isolation(self) -> None:
        """Phase 3A: N-resident MCP accepts arbitrary safe resident IDs (e.g. res_000001),
        exposes everyday verbs + unified wait_action while excluding hero/manager-only ops,
        and keeps `both` strictly scoped to ('clover', 'starter_uchi')."""
        self.assertTrue(mcp.is_valid_resident_id("res_000001"))
        self.assertTrue(mcp.is_valid_resident_id("clover"))
        self.assertFalse(mcp.is_valid_resident_id(""))
        self.assertFalse(mcp.is_valid_resident_id("../evil"))
        self.assertFalse(mcp.is_valid_resident_id("bad id"))

        res_verbs = set(mcp._verbs_for("res_000001"))
        uchi_verbs = set(mcp._verbs_for("starter_uchi"))
        clover_verbs = set(mcp._verbs_for("clover"))
        phase3b_shared = (
            "walk", "pickup", "buy_display", "sell_pocket", "talk", "gift", "edit_document", "manage_pocket",
            "chop_tree", "hit_rock", "craft_diy", "wear", "wear_design", "clear_design",
            "eat_meal", "set_rest", "cast_line", "enter_water", "exit_water", "dive",
            "enter_home", "leave_home", "go_room", "sit", "read_book",
            "set_light", "store_item", "decorate",
            "home_invite", "home_respond", "move_home", "renovation",
        )
        for expected in phase3b_shared:
            self.assertIn(expected, res_verbs)
            self.assertIn(expected, uchi_verbs)
            self.assertIn(expected, clover_verbs)
        for forbidden in ("order_display", "arrange_display", "place_partner_cabin", "start_activity", "fish"):
            self.assertNotIn(forbidden, res_verbs)
        self.assertNotIn("fish", uchi_verbs)

        res_tools = mcp.tools_for("res_000001")
        uchi_tools = mcp.tools_for("starter_uchi")
        self.assertIn("wait_action", res_tools)
        self.assertNotIn("try_on", res_tools)
        self.assertIn("execution_id", res_tools["wait_action"]["inputSchema"]["properties"])
        self.assertEqual(res_tools["wait_action"]["inputSchema"]["required"], [])
        self.assertNotIn("fish {}", res_tools["act"]["description"])
        self.assertNotIn("fish {}", uchi_tools["act"]["description"])
        for doc_tok in ("enter_home", "leave_home", "go_room", "sit", "read_book", "set_light", "store_item", "decorate"):
            self.assertIn(doc_tok, res_tools["act"]["description"])
            self.assertIn(doc_tok, uchi_tools["act"]["description"])

        # Manager-only, hero-only, & hero_or_manager-only ops rejected locally for created resident
        self.assertEqual(
            mcp.validate_verb_args("res_000001", "curate_space", {"op": "set_cabin_theme", "payload": {}}),
            {"ok": False, "reason": "wrong_role"},
        )
        self.assertEqual(
            mcp.validate_verb_args("res_000001", "curate_space", {"op": "advise_renovation", "payload": {}}),
            {"ok": False, "reason": "wrong_role"},
        )
        self.assertEqual(
            mcp.validate_verb_args("res_000001", "curate_space", {"op": "propose_yard_layout", "payload": {"ops": []}}),
            {"ok": False, "reason": "wrong_role"},
        )
        self.assertIsNone(
            mcp.validate_verb_args("clover", "curate_space", {"op": "propose_yard_layout", "payload": {"ops": []}})
        )
        self.assertIsNone(
            mcp.validate_verb_args("starter_uchi", "curate_space", {"op": "propose_yard_layout", "payload": {"ops": []}})
        )
        self.assertEqual(
            mcp.validate_verb_args("res_000001", "social_cue", {"op": "respond", "accept": True}),
            {"ok": False, "reason": "wrong_role"},
        )
        self.assertEqual(
            mcp.validate_verb_args("clover", "social_cue", {"op": "respond", "accept": True}),
            {"ok": False, "reason": "wrong_role"},
        )
        self.assertIsNone(
            mcp.validate_verb_args("starter_uchi", "social_cue", {"op": "respond", "accept": True})
        )
        self.assertEqual(
            mcp.validate_verb_args("res_000001", "sketch_studio", {"op": "craft", "sketch_id": "sk_1"}),
            {"ok": False, "reason": "wrong_role"},
        )

        # `both` mode MUST stay strictly ('clover', 'starter_uchi')
        both_tools = mcp.tools_for("both")
        self.assertEqual(
            both_tools["observe"]["inputSchema"]["properties"]["resident"]["enum"],
            ["clover", "starter_uchi"],
        )
        with mock.patch.dict(os.environ, {"MAIVALLEY_RESIDENT": "both"}, clear=False):
            r_both = mcp.Resident()
            try:
                self.assertEqual(tuple(r_both.slots.keys()), ("clover", "starter_uchi"))
            finally:
                r_both.stop.set()
                r_both.worker.join(timeout=2)

        with mock.patch.dict(os.environ, {"MAIVALLEY_RESIDENT": "res_000001"}, clear=False):
            r_third = mcp.Resident()
            try:
                self.assertEqual(tuple(r_third.slots.keys()), ("res_000001",))
                slot3 = r_third.slots["res_000001"]
                self.assertIsNone(slot3.validate_wait_action_args({"execution_id": 7}))
                self.assertEqual(slot3.validate_wait_action_args({"execution_id": -1})["reason"], "invalid_params")
                self.assertEqual(slot3.call("try_on", {"item_id": "x", "stock_id": "y"})["reason"], "wrong_role")
                self.assertEqual(slot3.call("act", {"verb": "order_display", "args": {}})["reason"], "wrong_role")
            finally:
                r_third.stop.set()
                r_third.worker.join(timeout=2)

    def test_sdk_talk_and_gift_explicit_target_payloads(self) -> None:
        """Phase 3A: SDK `talk(..., target=...)`, `gift(..., target=...)`, and `gift_player(...)`
        emit exact wire arguments and keep parallel client instances completely isolated."""
        c1 = MaiValleyResidentClient(port=19780)
        c2 = MaiValleyResidentClient(port=19780)
        c1.char_id, c1.lease_id = "starter_uchi", "lease_b"
        c2.char_id, c2.lease_id = "res_000001", "lease_c"
        sent: list[tuple[str, str, dict]] = []

        def _capture(tag: str):
            def _fn(verb: str, args=None, **kw):
                sent.append((tag, verb, dict(args or {})))
                return {"ok": True}
            return _fn

        c1.action_submit = _capture("b")  # type: ignore[method-assign]
        c2.action_submit = _capture("c")  # type: ignore[method-assign]

        c1.talk("你好呀", target="res_000001", request_id="t1")
        c2.gift("fruit_apple", target="clover", note="送你苹果", request_id="g1")
        c2.gift_player("fruit_apple", request_id="g2")
        c1.chop_tree(pid="tree_1", request_id="ct1")
        c2.hit_rock(cx=12, cz=14, request_id="hr1")
        c2.enter_water(cx=5, cz=90, request_id="ew1")
        c2.dive(request_id="dv1")
        c2.exit_water(cx=5, cz=89, request_id="ex1")

        self.assertEqual(
            sent,
            [
                ("b", "talk", {"text": "你好呀", "target": "res_000001"}),
                ("c", "gift", {"item_id": "fruit_apple", "target": "clover", "note": "送你苹果"}),
                ("c", "gift_player", {"item_id": "fruit_apple"}),
                ("b", "chop_tree", {"pid": "tree_1"}),
                ("c", "hit_rock", {"cx": 12, "cz": 14}),
                ("c", "enter_water", {"cx": 5, "cz": 90}),
                ("c", "dive", {}),
                ("c", "exit_water", {"cx": 5, "cz": 89}),
            ],
        )

    def test_phase4a_housing_and_renovation_mcp_and_sdk_parity(self) -> None:
        """Phase 4A/4B + P2-7: Verify housing, indoor life, set_light/store_item/decorate, and renovation
        parity + validation across clover, starter_uchi, res_*, and both."""
        all_p4_verbs = (
            "home_invite", "home_respond", "move_home", "renovation",
            "enter_home", "leave_home", "go_room", "sit", "read_book",
            "set_light", "store_item", "decorate",
        )
        for cid in ("clover", "starter_uchi", "res_000001", "both"):
            verbs = set(mcp._verbs_for(cid))
            for v in all_p4_verbs:
                self.assertIn(v, verbs, f"{v} missing from MCP verbs for {cid}")
            desc = mcp.tools_for(cid)["act"]["description"]
            for doc_tok in ("enter_home", "leave_home", "go_room", "sit", "read_book", "home_invite", "home_respond", "move_home", "renovation", "set_light", "store_item", "decorate"):
                self.assertIn(doc_tok, desc, f"{doc_tok} missing from tools_for({cid}) description")

        self.assertIsNone(mcp.validate_verb_args("res_000001", "home_invite", {"target": "clover", "home_id": "home_000001"}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "home_invite", {"target": ""})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "home_respond", {"invite_id": "hinv_0001", "accept": True}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "home_respond", {"invite_id": "hinv_0001", "accept": "yes"})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "move_home", {"home_id": "home_000001"}))
        self.assertIsNone(mcp.validate_verb_args("res_000001", "enter_home", {"home_id": "home_000001", "room_id": "main"}))
        self.assertIsNone(mcp.validate_verb_args("res_000001", "leave_home", {}))
        self.assertIsNone(mcp.validate_verb_args("res_000001", "go_room", {"room_id": "back"}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "go_room", {"room_id": ""})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "sit", {"uid": "chair_1", "slot": 0}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "sit", {"uid": "chair_1", "slot": -1})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "read_book", {"bookshelf_uid": "bs_1", "seat_uid": "chair_1"}))
        # P2-7: renovation argument validation across all ops
        self.assertIsNone(mcp.validate_verb_args("res_000001", "renovation", {"op": "observe_renovation", "home_id": "home_clover"}))
        self.assertIsNone(mcp.validate_verb_args("res_000001", "renovation", {"op": "preview_renovation", "style_family": "cottage", "seed": 42, "count": 2}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "preview_renovation", "blueprint": "bad"})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "renovation", {"op": "propose_renovation", "blueprint": {"rooms": {"main": {}}}, "move_yard": False}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "propose_renovation", "blueprint": {}})["reason"], "invalid_params")
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "revise_project", "blueprint": {"rooms": {}}, "move_yard": "yes"})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 500}))
        self.assertIsNone(mcp.validate_verb_args("res_000001", "renovation", {"op": "deposit_funds", "home_id": "home_clover", "bells": 500}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "deposit_funds", "amount": 0})["reason"], "invalid_params")
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "deposit_funds", "amount": True})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "renovation", {"op": "deposit_materials", "item_id": "wood_hard", "qty": 3}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "deposit_materials", "item_id": "", "qty": 3})["reason"], "invalid_params")
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "commission_procurement", "item_id": "wood_hard", "qty": 0})["reason"], "invalid_params")
        self.assertIsNone(mcp.validate_verb_args("res_000001", "renovation", {"op": "start_construction", "use_loan": True, "expected_quote_hash": "abc"}))
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "start_construction", "use_loan": "yes"})["reason"], "invalid_params")
        self.assertEqual(mcp.validate_verb_args("res_000001", "renovation", {"op": "bogus_op"})["reason"], "invalid_params")

        c = MaiValleyResidentClient(port=19780)
        c.char_id, c.lease_id = "res_000001", "lease_c"
        captured: list[tuple[str, dict]] = []
        c.action_submit = lambda verb, args=None, **kw: (captured.append((verb, dict(args or {}))) or {"ok": True})  # type: ignore[method-assign]
        c.home_invite("starter_uchi", home_id="home_000001", request_id="hi1")
        c.home_respond("hinv_0001", True, request_id="hr1")
        c.move_home("home_000001", request_id="mh1")
        c.renovation("deposit_funds", home_id="home_clover", amount=1200, request_id="rn1")
        c.renovation("commission_procurement", home_id="home_clover", item_id="wood_hard", qty=4, request_id="rn2")
        c.store_item("deposit", 0, qty=2, home_id="home_000001", request_id="st1")
        c.set_light("main", "lamp_1", True, request_id="sl1")
        c.decorate("main", "stow", uid="chair_1", request_id="dc1")
        self.assertEqual(
            captured,
            [
                ("home_invite", {"target": "starter_uchi", "home_id": "home_000001"}),
                ("home_respond", {"invite_id": "hinv_0001", "accept": True}),
                ("move_home", {"home_id": "home_000001"}),
                ("renovation", {"op": "deposit_funds", "home_id": "home_clover", "amount": 1200}),
                ("renovation", {"op": "commission_procurement", "home_id": "home_clover", "item_id": "wood_hard", "qty": 4}),
                ("store_item", {"mode": "deposit", "slot": 0, "qty": 2, "home_id": "home_000001"}),
                ("set_light", {"room": "main", "uid": "lamp_1", "on": True}),
                ("decorate", {"room": "main", "kind": "stow", "uid": "chair_1"}),
            ],
        )

    def test_mcp_distinguishes_timeout_and_refused_and_honors_timeout_env(self) -> None:
        """B-03: MCP read-only/connect transport failures must distinguish gateway_timeout vs
        connection_refused vs connection_lost instead of collapsing everything into
        check_game_port_and_token_file, and must honor MAIVALLEY_TIMEOUT."""
        slot = mcp._SingleSlot("clover", single_mode=True)
        with mock.patch.dict(os.environ, {"MAIVALLEY_TIMEOUT": "25.5"}, clear=False):
            self.assertAlmostEqual(slot._resolve_timeout(), 25.5)
        with mock.patch.dict(os.environ, {"MAIVALLEY_TIMEOUT": "bad"}, clear=False):
            self.assertAlmostEqual(slot._resolve_timeout(), mcp.DEFAULT_RPC_TIMEOUT_S)

        with mock.patch.object(slot, "_open_readonly_client", side_effect=TimeoutError("rpc timed out")):
            with mock.patch.object(slot, "_resolve_port", return_value=19780):
                res_to = slot.resident_context()
        self.assertFalse(res_to.get("ok"))
        self.assertEqual(res_to.get("reason"), "gateway_timeout")
        self.assertEqual(res_to.get("port"), 19780)
        self.assertIn("MAIVALLEY_TIMEOUT", str(res_to.get("hint", "")))

        with mock.patch.object(slot, "_open_readonly_client", side_effect=ConnectionRefusedError("refused")):
            with mock.patch.object(slot, "_resolve_port", return_value=19781):
                res_ref = slot.resident_context()
        self.assertFalse(res_ref.get("ok"))
        self.assertEqual(res_ref.get("reason"), "connection_refused")
        self.assertEqual(res_ref.get("port"), 19781)

        with mock.patch.object(slot, "_open_readonly_client", side_effect=ConnectionResetError("reset")):
            with mock.patch.object(slot, "_resolve_port", return_value=19782):
                res_rst = slot.resident_context()
        self.assertFalse(res_rst.get("ok"))
        self.assertEqual(res_rst.get("reason"), "connection_lost")
        self.assertEqual(res_rst.get("port"), 19782)


if __name__ == "__main__":
    unittest.main()
