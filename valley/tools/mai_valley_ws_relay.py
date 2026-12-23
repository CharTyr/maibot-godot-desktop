#!/usr/bin/env python3
"""Mai Valley v3 · Zero-Dependency Cross-Platform WebSocket <-> TCP NDJSON Relay Hub.

Enables Mai Valley running in WebGL 2 Desktop Browsers, Mobile Browsers, or remote
machines (where Godot cannot open a listening TCPServer) to connect outbound via
`WebSocketPeer` (`--resident-ws=ws://127.0.0.1:19781/game`) while exposing the exact
same local loopback TCP NDJSON endpoint (`127.0.0.1:19780`) to:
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
import hashlib
import json
import struct
from typing import Any, Dict, Optional

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


async def _ws_handshake(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> bool:
    raw_hdr = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=10.0)
    lines = raw_hdr.decode("latin-1").split("\r\n")
    headers: Dict[str, str] = {}
    for ln in lines[1:]:
        if ":" in ln:
            k, v = ln.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    ws_key = headers.get("sec-websocket-key", "")
    if not ws_key:
        writer.write(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n")
        await writer.drain()
        return False
    accept = base64.b64encode(hashlib.sha1((ws_key + WS_GUID).encode("ascii")).digest()).decode("ascii")
    resp = (
        "HTTP/1.1 101 Switching Protocols\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
    )
    writer.write(resp.encode("ascii"))
    await writer.drain()
    return True


class _WsFrameAssembler:
    """Preserves RFC 6455 fragmented message state across interleaved Ping/Pong/Close control frames."""

    def __init__(self) -> None:
        self.frag_opcode: Optional[int] = None
        self.chunks = bytearray()

    async def read_frame(self, reader: asyncio.StreamReader) -> Optional[tuple[int, bytes]]:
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
            if length > 8 * 1024 * 1024:
                return None
            mask_key = await reader.readexactly(4) if masked else b""
            payload = bytearray(await reader.readexactly(length)) if length > 0 else bytearray()
            if masked and payload:
                for i in range(len(payload)):
                    payload[i] ^= mask_key[i & 3]
            if opcode in (0x8, 0x9, 0xA):
                return (opcode, bytes(payload))
            if opcode != 0x0:
                self.frag_opcode = opcode
                self.chunks.clear()
            elif self.frag_opcode is None:
                return None
            self.chunks.extend(payload)
            if len(self.chunks) > 8 * 1024 * 1024:
                return None
            if fin:
                done_op = self.frag_opcode or 0x1
                done_bytes = bytes(self.chunks)
                self.frag_opcode = None
                self.chunks.clear()
                return (done_op, done_bytes)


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


class MaiValleyWsRelayHub:
    """Bridges 1 outbound game WebSocketPeer <-> N local TCP NDJSON Agent clients."""

    def __init__(self, ws_host: str = "127.0.0.1", ws_port: int = 19781,
                 tcp_host: str = "127.0.0.1", tcp_port: int = 19780) -> None:
        self.ws_host = ws_host
        self.ws_port = int(ws_port)
        self.tcp_host = tcp_host
        self.tcp_port = int(tcp_port)
        self._game_writer: Optional[asyncio.StreamWriter] = None
        self._game_lock = asyncio.Lock()
        self._tcp_clients: Dict[str, asyncio.StreamWriter] = {}
        self._opened_streams: set[str] = set()
        self._seq = 0
        self._ws_server: Optional[asyncio.AbstractServer] = None
        self._tcp_server: Optional[asyncio.AbstractServer] = None

    async def start(self) -> None:
        self._ws_server = await asyncio.start_server(self._on_ws_conn, self.ws_host, self.ws_port)
        self._tcp_server = await asyncio.start_server(self._on_tcp_conn, self.tcp_host, self.tcp_port)
        ws_sock = self._ws_server.sockets[0].getsockname()
        tcp_sock = self._tcp_server.sockets[0].getsockname()
        self.ws_port = int(ws_sock[1])
        self.tcp_port = int(tcp_sock[1])

    async def close(self) -> None:
        for w in list(self._tcp_clients.values()):
            w.close()
        self._tcp_clients.clear()
        self._opened_streams.clear()
        if self._game_writer is not None:
            self._game_writer.close()
            self._game_writer = None
        for srv in (self._tcp_server, self._ws_server):
            if srv is not None:
                srv.close()
                await srv.wait_closed()
        await asyncio.sleep(0.05)

    async def _send_ws_json(self, obj: Dict[str, Any]) -> bool:
        async with self._game_lock:
            if self._game_writer is None or self._game_writer.is_closing():
                return False
            raw = json.dumps(obj, ensure_ascii=False).encode("utf-8")
            self._game_writer.write(_ws_encode_frame(0x1, raw))
            await self._game_writer.drain()
            return True

    async def _on_ws_conn(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        try:
            ok = await _ws_handshake(reader, writer)
            if not ok:
                writer.close()
                return
        except Exception:
            writer.close()
            return

        async with self._game_lock:
            if self._game_writer is not None and not self._game_writer.is_closing():
                self._game_writer.close()
            self._game_writer = writer
            self._opened_streams.clear()
            for sid in list(self._tcp_clients.keys()):
                raw_open = json.dumps({"_ws_mux": "open", "stream_id": sid}, ensure_ascii=False).encode("utf-8")
                writer.write(_ws_encode_frame(0x1, raw_open))
                self._opened_streams.add(sid)
            if self._opened_streams:
                await writer.drain()

        assembler = _WsFrameAssembler()
        try:
            while True:
                frame = await assembler.read_frame(reader)
                if frame is None:
                    break
                opcode, payload = frame
                if opcode == 0x8:  # Close
                    async with self._game_lock:
                        if not writer.is_closing():
                            writer.write(_ws_encode_frame(0x8, b""))
                            await writer.drain()
                    break
                if opcode == 0x9:  # Ping -> Pong
                    async with self._game_lock:
                        if not writer.is_closing():
                            writer.write(_ws_encode_frame(0xA, payload))
                            await writer.drain()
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
                            and transport.get_write_buffer_size() > 2 * 1024 * 1024
                        ):
                            self._tcp_clients.pop(sid, None)
                            self._opened_streams.discard(sid)
                            tw.close()
                            await self._send_ws_json({"_ws_mux": "close", "stream_id": sid})
                            continue
                        tw.write(line)
                        try:
                            await asyncio.wait_for(tw.drain(), timeout=1.5)
                        except (asyncio.TimeoutError, ConnectionError, OSError):
                            self._tcp_clients.pop(sid, None)
                            self._opened_streams.discard(sid)
                            tw.close()
                            await self._send_ws_json({"_ws_mux": "close", "stream_id": sid})
        except (asyncio.IncompleteReadError, ConnectionError, ValueError, OSError):
            pass
        finally:
            async with self._game_lock:
                if self._game_writer is writer:
                    self._game_writer = None
                self._opened_streams.clear()
            writer.close()
            # Drop TCP clients cleanly so SDK/MCP reconnects with fresh auth when game returns
            for sid, tw in list(self._tcp_clients.items()):
                self._tcp_clients.pop(sid, None)
                tw.close()

    async def _on_tcp_conn(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        self._seq += 1
        sid = f"s{self._seq}"
        async with self._game_lock:
            if self._game_writer is None or self._game_writer.is_closing():
                writer.close()
                return
            self._tcp_clients[sid] = writer
            if sid not in self._opened_streams:
                raw_open = json.dumps({"_ws_mux": "open", "stream_id": sid}, ensure_ascii=False).encode("utf-8")
                self._game_writer.write(_ws_encode_frame(0x1, raw_open))
                await self._game_writer.drain()
                self._opened_streams.add(sid)
        try:
            while True:
                raw_line = await reader.readline()
                if not raw_line:
                    break
                if len(raw_line) > 1024 * 1024:
                    break
                line = raw_line.decode("utf-8", errors="replace").strip()
                if not line:
                    continue
                try:
                    parsed = json.loads(line)
                except ValueError:
                    err = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
                    writer.write((json.dumps(err) + "\n").encode("utf-8"))
                    await writer.drain()
                    continue
                sent = await self._send_ws_json({"_ws_mux": "rpc", "stream_id": sid, "payload": parsed})
                if not sent:
                    break
        except (ConnectionError, OSError):
            pass
        finally:
            self._tcp_clients.pop(sid, None)
            self._opened_streams.discard(sid)
            await self._send_ws_json({"_ws_mux": "close", "stream_id": sid})
            writer.close()


async def _run_cli(args: argparse.Namespace) -> None:
    hub = MaiValleyWsRelayHub(args.ws_host, args.ws_port, args.tcp_host, args.tcp_port)
    await hub.start()
    print(
        f"[MaiValley WS Relay] Game WebSocket: ws://{args.ws_host}:{hub.ws_port}/game  "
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
    args = parser.parse_args()
    try:
        asyncio.run(_run_cli(args))
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
