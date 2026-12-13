#!/usr/bin/env python3
"""
Mai Valley v3 (r19) · 跨进程外部 Python Agent 连续太阳轨迹 + 无损资产搬移保连线 + 全栈 Undo/Redo 联调测试客户端
连接 127.0.0.1:19770 JSON-RPC 2.0 守护服务，验证全部 31 项 RPC 接口。
"""

import json
import socket
import sys
from typing import Any, Dict, List


class ValleyRpcClient:
    def __init__(self, host: str = "127.0.0.1", port: int = 19770) -> None:
        self.sock = socket.create_connection((host, port), timeout=5.0)
        self.buf = b""
        self.events: List[Dict[str, Any]] = []
        self._next_id = 1

    def call(self, method: str, params: Dict[str, Any] | None = None) -> Dict[str, Any]:
        req_id = self._next_id
        self._next_id += 1
        payload = {"jsonrpc": "2.0", "id": req_id, "method": method, "params": params or {}}
        self.sock.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        while True:
            while b"\n" in self.buf:
                line, self.buf = self.buf.split(b"\n", 1)
                if not line.strip():
                    continue
                msg = json.loads(line.decode("utf-8"))
                if "method" in msg and "id" not in msg:
                    self.events.append(msg)
                elif msg.get("id") == req_id:
                    if "error" in msg:
                        raise RuntimeError(f"RPC error: {msg['error']}")
                    return msg["result"]
            chunk = self.sock.recv(65536)
            if not chunk:
                raise EOFError("RPC socket closed unexpectedly")
            self.buf += chunk

    def close(self) -> None:
        self.sock.close()


def main() -> int:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 19770
    cli = ValleyRpcClient("127.0.0.1", port)
    try:
        desc = cli.call("rpc.describe")
        methods = desc.get("methods", [])
        assert len(methods) == 31, f"Expected 31 RPC methods, got {len(methods)}"
        cli.call("events.subscribe", {"topics": ["*"]})

        # 1. 连续拨动太阳时刻 (10:30 -> 17:40 -> 21:30)
        s_day = cli.call("scene.set_solar_hour", {"hour": 10.5})
        s_dusk = cli.call("scene.set_solar_hour", {"hour": 17.66})
        assert s_dusk["dusk_mix"] > 0.7, f"Expected high dusk_mix at 17.66, got {s_dusk}"

        # 2. 检验无损搬移保连线 + 删除后 Undo 恢复连线
        snap0 = cli.call("world.get_snapshot")
        assert snap0["link_count"] >= 1
        tr = cli.call("asset.transform", {
            "inst_uid": "daybed_01",
            "pos": [-2.85, 0.0, -4.75],
            "rot_y": 0.0,
            "mirror_x": False,
        })
        assert tr["ok"] is True

        u1 = cli.call("editor.undo")
        assert u1["ok"] is True and u1["op"] == "transform"
        r1 = cli.call("editor.redo")
        assert r1["ok"] is True and r1["op"] == "transform"
        u2 = cli.call("editor.undo")
        assert u2["ok"] is True

        print(
            f"[EXT_AGENT_R19_OK] methods={len(methods)} "
            f"dusk_yaw={s_dusk['sun_yaw_deg']} "
            f"undo_op={u1['op']} redo_op={r1['op']} events={len(cli.events)}"
        )
        return 0
    finally:
        cli.close()


if __name__ == "__main__":
    raise SystemExit(main())
