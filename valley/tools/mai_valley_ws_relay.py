#!/usr/bin/env python3
"""Mai Valley v3 · Zero-Dependency Cross-Platform WebSocket <-> TCP NDJSON Relay Hub.

Enables Mai Valley running in WebGL 2 Desktop Browsers, Mobile Browsers, or remote
machines (where Godot cannot open a listening TCPServer) to connect outbound via
`WebSocketPeer` (`--resident-ws=ws://127.0.0.1:19781/game?token=...`) while exposing
the exact same local loopback TCP NDJSON endpoint (`127.0.0.1:19780`) to:
  - `mai_valley_mcp.py` (Claude Code / Cursor / Codex MCP stdio servers)
  - `mai_valley_resident_sdk.py`
  - MaiBot / ACP multi-resident companion processes (supports concurrent `clover` +
    `starter_uchi` TCP sessions multiplexed over a single game WebSocket!)

Zero third-party dependencies (pure Python 3.9+ stdlib `asyncio` RFC 6455).
"""
from __future__ import annotations

import argparse
import asyncio
import base64
from dataclasses import dataclass, field
import hashlib
import hmac
import json
import os
import secrets
import struct
from typing import Any, Dict, Iterable, List, Optional, Sequence
from urllib.parse import parse_qs, urlsplit

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
WS_GAME_PATH = "/game"
WS_TOKEN_SUBPROTOCOL_PREFIX = "maivalley-token."
MAX_HANDSHAKE_BYTES = 16 * 1024
MAX_WS_PAYLOAD_BYTES = 8 * 1024 * 1024
MAX_WS_FRAGMENTS = 64
MAX_WS_CONTROL_PAYLOAD = 125
MAX_TCP_LINE_BYTES = 1024 * 1024
TCP_READER_LIMIT = MAX_TCP_LINE_BYTES + 4096
MAX_TCP_CLIENTS = 32
WS_DRAIN_TIMEOUT_S = 2.0
TCP_DRAIN_TIMEOUT_S = 1.5
TCP_WRITE_BUFFER_CAP = 2 * 1024 * 1024
UNMASK_BLOCK_BYTES = 65536


@dataclass
class _WsFragState:
    opcode: Optional[int] = None
    chunks: bytearray = field(default_factory=bytearray)
    frag_count: int = 0

    def reset(self) -> None:
        self.opcode = None
        self.chunks.clear()
        self.frag_count = 0


def _normalize_origin(origin: str) -> str:
    s = origin.strip()
    if not s:
        return ""
    parsed = urlsplit(s)
    if not parsed.scheme or not parsed.netloc:
        return s.lower()
    return f"{parsed.scheme.lower()}://{parsed.netloc.lower()}"


def _xor_unmask_inplace(payload: bytearray, mask_key: bytes) -> None:
    """Fast zero-dependency 64 KiB block XOR unmasking (~82x faster than byte loop)."""
    n = len(payload)
    if n == 0 or len(mask_key) != 4:
        return
    if n <= UNMASK_BLOCK_BYTES:
        full_mask = (mask_key * ((n + 3) // 4))[:n]
        unmasked = int.from_bytes(payload, "little") ^ int.from_bytes(full_mask, "little")
        payload[:] = unmasked.to_bytes(n, "little")
        return

    mask_block_int = int.from_bytes(mask_key * (UNMASK_BLOCK_BYTES // 4), "little")
    off = 0
    limit = n - UNMASK_BLOCK_BYTES
    while off <= limit:
        end = off + UNMASK_BLOCK_BYTES
        chunk_int = int.from_bytes(payload[off:end], "little") ^ mask_block_int
        payload[off:end] = chunk_int.to_bytes(UNMASK_BLOCK_BYTES, "little")
        off = end
    rem = n - off
    if rem > 0:
        tail_mask = (mask_key * ((rem + 3) // 4))[:rem]
        tail_int = int.from_bytes(payload[off:], "little") ^ int.from_bytes(tail_mask, "little")
        payload[off:] = tail_int.to_bytes(rem, "little")


async def _send_http_error(writer: asyncio.StreamWriter, status: str) -> None:
    resp = f"HTTP/1.1 {status}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
    writer.write(resp.encode("ascii"))
    try:
        await asyncio.wait_for(writer.drain(), timeout=WS_DRAIN_TIMEOUT_S)
    except (asyncio.TimeoutError, ConnectionError, OSError):
        pass


def _extract_ws_token(query: str, headers: Dict[str, str]) -> tuple[str, Optional[str]]:
    """Return (candidate_token, matched_subprotocol_if_any)."""
    if query:
        qvals = parse_qs(query, keep_blank_values=False).get("token")
        if qvals:
            return qvals[0].strip(), None

    hdr_tok = headers.get("x-maivalley-relay-token", "").strip()
    if hdr_tok:
        return hdr_tok, None

    auth_hdr = headers.get("authorization", "").strip()
    if auth_hdr.lower().startswith("bearer "):
        return auth_hdr[7:].strip(), None

    proto_hdr = headers.get("sec-websocket-protocol", "")
    if proto_hdr:
        for proto in (p.strip() for p in proto_hdr.split(",")):
            if proto.startswith(WS_TOKEN_SUBPROTOCOL_PREFIX):
                return proto[len(WS_TOKEN_SUBPROTOCOL_PREFIX) :].strip(), proto

    return "", None


async def _ws_handshake(
    reader: asyncio.StreamReader,
    writer: asyncio.StreamWriter,
    *,
    expected_token: str = "",
    allowed_origins: Optional[Iterable[str]] = None,
    expected_path: str = WS_GAME_PATH,
) -> bool:
    try:
        raw_hdr = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=10.0)
    except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, ValueError):
        await _send_http_error(writer, "400 Bad Request")
        return False

    if len(raw_hdr) > MAX_HANDSHAKE_BYTES:
        await _send_http_error(writer, "431 Request Header Fields Too Large")
        return False

    lines = raw_hdr.decode("latin-1").split("\r\n")
    if not lines or not lines[0]:
        await _send_http_error(writer, "400 Bad Request")
        return False

    req_parts = lines[0].split(" ")
    if len(req_parts) != 3:
        await _send_http_error(writer, "400 Bad Request")
        return False
    method, target, version = req_parts
    if method != "GET" or version != "HTTP/1.1":
        await _send_http_error(writer, "405 Method Not Allowed" if method != "GET" else "400 Bad Request")
        return False

    parsed_target = urlsplit(target)
    if parsed_target.path != expected_path:
        await _send_http_error(writer, "404 Not Found")
        return False

    headers: Dict[str, str] = {}
    for ln in lines[1:]:
        if ":" in ln:
            k, v = ln.split(":", 1)
            headers[k.strip().lower()] = v.strip()

    upgrade_hdr = headers.get("upgrade", "").lower()
    conn_tokens = {tok.strip().lower() for tok in headers.get("connection", "").split(",") if tok.strip()}
    ws_key = headers.get("sec-websocket-key", "")
    ws_ver = headers.get("sec-websocket-version", "")
    if upgrade_hdr != "websocket" or "upgrade" not in conn_tokens or not ws_key or (ws_ver and ws_ver != "13"):
        await _send_http_error(writer, "400 Bad Request")
        return False

    # Strict CSWSH Origin allowlist: browsers always send Origin on cross-site WS upgrades.
    # Reject ANY request bearing an Origin header unless explicitly allowlisted.
    if "origin" in headers:
        norm_allowed = {_normalize_origin(o) for o in (allowed_origins or ()) if _normalize_origin(o)}
        req_origin = _normalize_origin(headers.get("origin", ""))
        if not req_origin or req_origin not in norm_allowed:
            await _send_http_error(writer, "403 Forbidden")
            return False

    selected_subprotocol: Optional[str] = None
    if expected_token:
        provided_tok, proto_match = _extract_ws_token(parsed_target.query, headers)
        if not provided_tok or not hmac.compare_digest(
            provided_tok.encode("utf-8"), expected_token.encode("utf-8")
        ):
            await _send_http_error(writer, "403 Forbidden")
            return False
        selected_subprotocol = proto_match

    accept = base64.b64encode(hashlib.sha1((ws_key + WS_GUID).encode("ascii")).digest()).decode("ascii")
    resp_lines = [
        "HTTP/1.1 101 Switching Protocols",
        "Upgrade: websocket",
        "Connection: Upgrade",
        f"Sec-WebSocket-Accept: {accept}",
    ]
    if selected_subprotocol:
        resp_lines.append(f"Sec-WebSocket-Protocol: {selected_subprotocol}")
    resp = "\r\n".join(resp_lines) + "\r\n\r\n"
    writer.write(resp.encode("ascii"))
    await asyncio.wait_for(writer.drain(), timeout=WS_DRAIN_TIMEOUT_S)
    return True


async def _ws_read_frame(
    reader: asyncio.StreamReader,
    frag_state: Optional[_WsFragState] = None,
) -> Optional[tuple[int, bytes]]:
    """Read one RFC 6455 message or control frame.

    Preserves in-flight fragmented message state in `frag_state` across interleaved
    control frames (Close/Ping/Pong) per RFC 6455 §5.4.
    """
    state = frag_state if frag_state is not None else _WsFragState()
    while True:
        b2 = await reader.readexactly(2)
        fin = (b2[0] & 0x80) != 0
        opcode = b2[0] & 0x0F
        masked = (b2[1] & 0x80) != 0
        length = b2[1] & 0x7F
        if length == 126:
            length = struct.unpack("!H", await reader.readexactly(2))[0]
        elif length == 127:
            length = struct.unpack("!Q", await reader.readexactly(8))[0]

        is_control = opcode in (0x8, 0x9, 0xA)
        if is_control:
            # RFC 6455 §5.5: control frames MUST NOT be fragmented and MUST have payload <= 125 B.
            if not fin or length > MAX_WS_CONTROL_PAYLOAD:
                return None
        elif opcode in (0x1, 0x2):
            if state.opcode is not None:
                return None  # New data frame while fragmented message is still in progress
            if length > MAX_WS_PAYLOAD_BYTES:
                return None
        elif opcode == 0x0:
            if state.opcode is None:
                return None  # Unexpected continuation frame
            if state.frag_count + 1 > MAX_WS_FRAGMENTS:
                return None
            if len(state.chunks) + length > MAX_WS_PAYLOAD_BYTES:
                return None
        else:
            return None  # Unsupported/reserved opcode

        mask_key = await reader.readexactly(4) if masked else b""
        payload = bytearray(await reader.readexactly(length)) if length > 0 else bytearray()
        if masked and payload:
            _xor_unmask_inplace(payload, mask_key)

        if is_control:
            # Return control frame immediately WITHOUT wiping `state.chunks` / `state.opcode`.
            return (opcode, bytes(payload))

        if opcode in (0x1, 0x2):
            if fin:
                return (opcode, bytes(payload))
            state.opcode = opcode
            state.chunks = payload
            state.frag_count = 1
            continue

        # Continuation frame (opcode == 0x0)
        state.frag_count += 1
        state.chunks.extend(payload)
        if fin:
            final_opcode = state.opcode or 0x1
            final_data = bytes(state.chunks)
            state.reset()
            return (final_opcode, final_data)


def _ws_encode_frame(opcode: int, payload: bytes) -> bytes:
    n = len(payload)
    head = bytearray([0x80 | (opcode & 0x0F)])
    if n < 126:
        head.append(n)
    elif n <= 0xFFFF:
        head.append(126)
        head.extend(struct.pack("!H", n))
    else:
        head.append(127)
        head.extend(struct.pack("!Q", n))
    return bytes(head) + payload


async def _safe_close_writer(writer: asyncio.StreamWriter, timeout: float = 0.5) -> None:
    if not writer.is_closing():
        writer.close()
    try:
        await asyncio.wait_for(writer.wait_closed(), timeout=timeout)
    except Exception:
        pass


class MaiValleyWsRelayHub:
    """Bridges 1 outbound game WebSocketPeer <-> N local TCP NDJSON Agent clients."""

    def __init__(
        self,
        ws_host: str = "127.0.0.1",
        ws_port: int = 19781,
        tcp_host: str = "127.0.0.1",
        tcp_port: int = 19780,
        *,
        ws_token: Optional[str] = None,
        allowed_origins: Optional[Sequence[str]] = None,
        require_token: Optional[bool] = None,
        max_tcp_clients: int = MAX_TCP_CLIENTS,
        idle_ping_s: float = 20.0,
    ) -> None:
        self.ws_host = ws_host
        self.ws_port = int(ws_port)
        self.tcp_host = tcp_host
        self.tcp_port = int(tcp_port)

        if ws_token is not None:
            resolved_token = ws_token.strip()
        else:
            resolved_token = os.environ.get("MAIVALLEY_RELAY_TOKEN", "").strip()
        if require_token is True and not resolved_token:
            resolved_token = secrets.token_urlsafe(32)
        self.ws_token: str = resolved_token

        if allowed_origins is not None:
            raw_origins: Iterable[str] = allowed_origins
        else:
            env_origins = os.environ.get("MAIVALLEY_RELAY_ALLOW_ORIGINS", "")
            raw_origins = [o.strip() for o in env_origins.split(",") if o.strip()]
        self.allowed_origins: tuple[str, ...] = tuple(
            norm for norm in (_normalize_origin(o) for o in raw_origins) if norm
        )

        self.max_tcp_clients = max(1, int(max_tcp_clients))
        self.idle_ping_s = max(0.0, float(idle_ping_s))

        self._game_writer: Optional[asyncio.StreamWriter] = None
        self._game_lock: Optional[asyncio.Lock] = None
        self._tcp_clients: Dict[str, asyncio.StreamWriter] = {}
        self._opened_streams: set[str] = set()
        self._seq = 0
        self._ws_server: Optional[asyncio.AbstractServer] = None
        self._tcp_server: Optional[asyncio.AbstractServer] = None

    def _lock(self) -> asyncio.Lock:
        if self._game_lock is None:
            self._game_lock = asyncio.Lock()
        return self._game_lock

    async def start(self) -> None:
        self._game_lock = asyncio.Lock()
        self._ws_server = await asyncio.start_server(
            self._on_ws_conn,
            self.ws_host,
            self.ws_port,
            limit=65536,
        )
        self._tcp_server = await asyncio.start_server(
            self._on_tcp_conn,
            self.tcp_host,
            self.tcp_port,
            limit=TCP_READER_LIMIT,
        )
        ws_sock = self._ws_server.sockets[0].getsockname()
        tcp_sock = self._tcp_server.sockets[0].getsockname()
        self.ws_port = int(ws_sock[1])
        self.tcp_port = int(tcp_sock[1])

    async def close(self) -> None:
        writers_to_close: List[asyncio.StreamWriter] = []
        async with self._lock():
            writers_to_close.extend(self._tcp_clients.values())
            self._tcp_clients.clear()
            self._opened_streams.clear()
            if self._game_writer is not None:
                writers_to_close.append(self._game_writer)
                self._game_writer = None

        for w in writers_to_close:
            if not w.is_closing():
                w.close()

        for srv in (self._tcp_server, self._ws_server):
            if srv is not None:
                srv.close()
                await srv.wait_closed()

        if writers_to_close:
            await asyncio.gather(
                *(_safe_close_writer(w, timeout=0.5) for w in writers_to_close),
                return_exceptions=True,
            )

    async def _send_ws_frame(
        self,
        opcode: int,
        payload: bytes,
        *,
        target_writer: Optional[asyncio.StreamWriter] = None,
    ) -> bool:
        async with self._lock():
            w = self._game_writer if target_writer is None else target_writer
            if w is None or w is not self._game_writer or w.is_closing():
                return False
            w.write(_ws_encode_frame(opcode, payload))
            try:
                await asyncio.wait_for(w.drain(), timeout=WS_DRAIN_TIMEOUT_S)
            except (asyncio.TimeoutError, ConnectionError, OSError):
                w.close()
                return False
            return True

    async def _send_ws_json(self, obj: Dict[str, Any]) -> bool:
        raw = json.dumps(obj, ensure_ascii=False, allow_nan=False).encode("utf-8")
        return await self._send_ws_frame(0x1, raw)

    async def _on_ws_conn(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        # Authenticate & validate GET /game + Origin BEFORE evicting any existing `_game_writer`.
        try:
            ok = await _ws_handshake(
                reader,
                writer,
                expected_token=self.ws_token,
                allowed_origins=self.allowed_origins,
                expected_path=WS_GAME_PATH,
            )
            if not ok:
                await _safe_close_writer(writer)
                return
        except Exception:
            await _safe_close_writer(writer)
            return

        stale_writers: List[asyncio.StreamWriter] = []
        async with self._lock():
            if self._game_writer is not None and not self._game_writer.is_closing():
                stale_writers.append(self._game_writer)
                self._game_writer.close()
            # Drop any pre-existing TCP clients from the replaced game connection so stale
            # sessions never leak onto the newly connected game instance.
            for sid, tw in list(self._tcp_clients.items()):
                self._tcp_clients.pop(sid, None)
                stale_writers.append(tw)
            self._opened_streams.clear()
            self._game_writer = writer

        for sw in stale_writers:
            if not sw.is_closing():
                sw.close()

        frag_state = _WsFragState()
        awaiting_pong = False
        try:
            while True:
                if self.idle_ping_s > 0.0:
                    try:
                        frame = await asyncio.wait_for(_ws_read_frame(reader, frag_state), timeout=self.idle_ping_s)
                    except asyncio.TimeoutError:
                        if awaiting_pong:
                            break
                        ping_ok = await self._send_ws_frame(0x9, b"mv-keepalive", target_writer=writer)
                        if not ping_ok:
                            break
                        awaiting_pong = True
                        continue
                else:
                    frame = await _ws_read_frame(reader, frag_state)

                if frame is None:
                    break
                awaiting_pong = False
                opcode, payload = frame
                if opcode == 0x8:  # Close
                    await self._send_ws_frame(0x8, b"", target_writer=writer)
                    break
                if opcode == 0x9:  # Ping -> Pong (locked + timed drain)
                    if not await self._send_ws_frame(0xA, payload, target_writer=writer):
                        break
                    continue
                if opcode == 0xA:  # Pong
                    continue
                if opcode != 0x1:
                    continue
                msg = json.loads(payload.decode("utf-8", errors="replace"))
                if isinstance(msg, dict) and "_ws_mux" in msg:
                    op = msg.get("_ws_mux")
                    sid = str(msg.get("stream_id", ""))
                    tw = self._tcp_clients.get(sid)
                    if op == "close" and tw is not None:
                        self._tcp_clients.pop(sid, None)
                        self._opened_streams.discard(sid)
                        tw.close()
                    elif op == "rpc" and tw is not None and not tw.is_closing():
                        inner = msg.get("payload")
                        line = (json.dumps(inner, ensure_ascii=False) + "\n").encode("utf-8")
                        transport = tw.transport
                        if (
                            transport is not None
                            and hasattr(transport, "get_write_buffer_size")
                            and transport.get_write_buffer_size() > TCP_WRITE_BUFFER_CAP
                        ):
                            self._tcp_clients.pop(sid, None)
                            self._opened_streams.discard(sid)
                            tw.close()
                            await self._send_ws_json({"_ws_mux": "close", "stream_id": sid})
                            continue
                        tw.write(line)
                        try:
                            await asyncio.wait_for(tw.drain(), timeout=TCP_DRAIN_TIMEOUT_S)
                        except (asyncio.TimeoutError, ConnectionError, OSError):
                            self._tcp_clients.pop(sid, None)
                            self._opened_streams.discard(sid)
                            tw.close()
                            await self._send_ws_json({"_ws_mux": "close", "stream_id": sid})
        except (asyncio.IncompleteReadError, ConnectionError, ValueError, OSError):
            pass
        finally:
            to_close_tcp: List[asyncio.StreamWriter] = []
            async with self._lock():
                # Gate ALL shared-hub cleanup strictly on ownership so an evicted connection's
                # finally block can NEVER wipe the replacement connection's active streams/clients.
                if self._game_writer is writer:
                    self._game_writer = None
                    self._opened_streams.clear()
                    for sid, tw in list(self._tcp_clients.items()):
                        self._tcp_clients.pop(sid, None)
                        to_close_tcp.append(tw)
            for tw in to_close_tcp:
                if not tw.is_closing():
                    tw.close()
            await _safe_close_writer(writer)

    async def _on_tcp_conn(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        self._seq += 1
        sid = f"s{self._seq}"
        accepted = False
        async with self._lock():
            if (
                self._game_writer is not None
                and not self._game_writer.is_closing()
                and len(self._tcp_clients) < self.max_tcp_clients
            ):
                self._tcp_clients[sid] = writer
                if sid not in self._opened_streams:
                    raw_open = json.dumps({"_ws_mux": "open", "stream_id": sid}, ensure_ascii=False).encode("utf-8")
                    self._game_writer.write(_ws_encode_frame(0x1, raw_open))
                    try:
                        await asyncio.wait_for(self._game_writer.drain(), timeout=WS_DRAIN_TIMEOUT_S)
                    except (asyncio.TimeoutError, ConnectionError, OSError):
                        self._tcp_clients.pop(sid, None)
                        self._game_writer.close()
                    else:
                        self._opened_streams.add(sid)
                        accepted = True
                else:
                    accepted = True
        if not accepted:
            await _safe_close_writer(writer)
            return
        try:
            while True:
                try:
                    raw_line = await reader.readline()
                except (ValueError, asyncio.LimitOverrunError):
                    err = {
                        "jsonrpc": "2.0",
                        "id": None,
                        "error": {"code": -32600, "message": "Request line exceeded 1 MiB limit"},
                    }
                    writer.write((json.dumps(err) + "\n").encode("utf-8"))
                    try:
                        await asyncio.wait_for(writer.drain(), timeout=TCP_DRAIN_TIMEOUT_S)
                    except (asyncio.TimeoutError, ConnectionError, OSError):
                        pass
                    break
                if not raw_line:
                    break
                if len(raw_line) > MAX_TCP_LINE_BYTES:
                    err = {
                        "jsonrpc": "2.0",
                        "id": None,
                        "error": {"code": -32600, "message": "Request line exceeded 1 MiB limit"},
                    }
                    writer.write((json.dumps(err) + "\n").encode("utf-8"))
                    try:
                        await asyncio.wait_for(writer.drain(), timeout=TCP_DRAIN_TIMEOUT_S)
                    except (asyncio.TimeoutError, ConnectionError, OSError):
                        pass
                    break
                line = raw_line.decode("utf-8", errors="replace").strip()
                if not line:
                    continue
                try:
                    parsed = json.loads(line)
                except ValueError:
                    err = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
                    writer.write((json.dumps(err) + "\n").encode("utf-8"))
                    await asyncio.wait_for(writer.drain(), timeout=TCP_DRAIN_TIMEOUT_S)
                    continue
                sent = await self._send_ws_json({"_ws_mux": "rpc", "stream_id": sid, "payload": parsed})
                if not sent:
                    break
        except (asyncio.TimeoutError, ConnectionError, OSError):
            pass
        finally:
            removed = False
            async with self._lock():
                if self._tcp_clients.get(sid) is writer:
                    self._tcp_clients.pop(sid, None)
                    self._opened_streams.discard(sid)
                    removed = True
            if removed:
                await self._send_ws_json({"_ws_mux": "close", "stream_id": sid})
            await _safe_close_writer(writer)


def _build_hub_from_args(args: argparse.Namespace) -> MaiValleyWsRelayHub:
    allow_origins: List[str] = []
    for raw in args.allow_origin or []:
        for item in raw.split(","):
            if item.strip():
                allow_origins.append(item.strip())
    if not allow_origins:
        env_origins = os.environ.get("MAIVALLEY_RELAY_ALLOW_ORIGINS", "")
        allow_origins = [o.strip() for o in env_origins.split(",") if o.strip()]

    cli_token = (args.ws_token or os.environ.get("MAIVALLEY_RELAY_TOKEN", "")).strip()
    require_token = not bool(getattr(args, "allow_insecure_no_token", False))
    return MaiValleyWsRelayHub(
        args.ws_host,
        args.ws_port,
        args.tcp_host,
        args.tcp_port,
        ws_token=cli_token,
        allowed_origins=allow_origins,
        require_token=require_token,
    )


async def _run_cli(args: argparse.Namespace) -> None:
    hub = _build_hub_from_args(args)
    await hub.start()
    qs = f"?token={hub.ws_token}" if hub.ws_token else ""
    print(
        f"[MaiValley WS Relay] Game WebSocket: ws://{args.ws_host}:{hub.ws_port}{WS_GAME_PATH}{qs}  "
        f"<->  Agent TCP NDJSON: {args.tcp_host}:{hub.tcp_port}",
        flush=True,
    )
    stop_ev = asyncio.Event()
    try:
        await stop_ev.wait()
    except asyncio.CancelledError:
        pass
    finally:
        await hub.close()


def main() -> int:
    parser = argparse.ArgumentParser(description="Mai Valley WebSocket <-> TCP NDJSON Resident Agent Relay.")
    parser.add_argument("--ws-host", default="127.0.0.1", help="Bind host for game WebSocketPeer connections")
    parser.add_argument("--ws-port", type=int, default=19781, help="Bind port for game --resident-ws=ws://host:port/game")
    parser.add_argument("--tcp-host", default="127.0.0.1", help="Bind host for Agent SDK / MCP TCP connections")
    parser.add_argument("--tcp-port", type=int, default=19780, help="Bind port for Agent SDK / MCP (MAIVALLEY_PORT)")
    parser.add_argument(
        "--ws-token",
        default="",
        help="Shared secret token for WebSocket /game auth (defaults to MAIVALLEY_RELAY_TOKEN or auto-generated 256-bit token)",
    )
    parser.add_argument(
        "--allow-origin",
        action="append",
        default=[],
        help="Allowed browser Origin (repeatable or comma-separated; empty rejects all browser Origins)",
    )
    parser.add_argument(
        "--allow-insecure-no-token",
        action="store_true",
        help="Disable WS token check (NOT recommended; Origin allowlist still applies)",
    )
    args = parser.parse_args()
    try:
        asyncio.run(_run_cli(args))
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
