#!/usr/bin/env python3
"""
Mai Valley v3 (r17) · External AI Agent Async JSON-RPC 2.0 TCP Socket Client SDK & Tactical Demo
Usage:
    python3 tools/agent_rpc_client_demo.py --host 127.0.0.1 --port 19770
"""
import argparse
import json
import socket
import time
from typing import Any, Dict, List, Tuple


class MaiValleyRpcClient:
    def __init__(self, host: str = "127.0.0.1", port: int = 19770, timeout: float = 5.0):
        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.sock.settimeout(timeout)
        self._buf = b""
        self._next_id = 1
        self.events: List[Dict[str, Any]] = []

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass

    def _read_line(self) -> Dict[str, Any]:
        while b"\n" not in self._buf:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise ConnectionError("Socket closed by Mai Valley RPC daemon")
            self._buf += chunk
        line, self._buf = self._buf.split(b"\n", 1)
        return json.loads(line.decode("utf-8"))

    def call(self, method: str, params: Dict[str, Any] | None = None) -> Dict[str, Any]:
        req_id = self._next_id
        self._next_id += 1
        payload = {
            "jsonrpc": "2.0",
            "id": req_id,
            "method": method,
            "params": params or {},
        }
        self.sock.sendall((json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8"))
        while True:
            msg = self._read_line()
            if "method" in msg and "id" not in msg:
                self.events.append(msg)
                continue
            if msg.get("id") == req_id:
                if "error" in msg:
                    raise RuntimeError(f"RPC Error on {method}: {msg['error']}")
                return msg.get("result", {})

    def drain_events(self, wait_s: float = 0.15) -> List[Dict[str, Any]]:
        self.sock.settimeout(wait_s)
        try:
            while True:
                msg = self._read_line()
                if "method" in msg:
                    self.events.append(msg)
        except (socket.timeout, BlockingIOError):
            pass
        finally:
            self.sock.settimeout(5.0)
        out = list(self.events)
        self.events.clear()
        return out


def run_demo(host: str, port: int) -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    client = MaiValleyRpcClient(host, port)
    try:
        ping = client.call("rpc.ping")
        desc = client.call("rpc.describe")
        sub = client.call("events.subscribe", {"topics": ["*"]})
        client.call("scene.switch", {"scene_path": "res://scenes_data/11_outdoor_cs_dust2_tactical.json"})
        snap = client.call("world.get_snapshot")

        # 1. Pre-smoke Mid Double Doors sniper crack LOS check (clear == True!)
        los_mid_open = client.call(
            "world.query_spatial",
            {"op": "los_check", "from": [-0.8, 2.31, 2.2], "to": [-0.8, 2.31, -8.8], "respect_smoke": True},
        )
        # 2. Hollow Upper B Tunnels walkthrough archway LOS check (clear == True!)
        los_b_tunnel_open = client.call(
            "world.query_spatial",
            {"op": "los_check", "from": [-9.8, 2.31, 5.4], "to": [-9.8, 2.31, -2.6], "respect_smoke": True},
        )
        # 3. Trigger T-Spawn Tactical Radio -> cascades lnk_radio_mid_smoke -> smoke_xbox_01.deploy_smoke!
        radio_act = client.call("asset.invoke_action", {"target_uid": "radio_t_cmd_01", "action": "interact"})
        # 4. Re-check Mid Double Doors sniper crack LOS after Layer 512 3D pixel smoke screen!
        los_mid_smoked = client.call(
            "world.query_spatial",
            {"op": "los_check", "from": [-0.8, 2.31, 2.2], "to": [-0.8, 2.31, -8.8], "respect_smoke": True},
        )
        # 5. Arm Bombsite A Tactical Beacon & command Clover along L2 Short-A Catwalk!
        beacon_act = client.call("asset.invoke_action", {"target_uid": "beacon_a_01", "action": "plant_beacon"})
        move_act = client.call(
            "resident.move_to",
            {"char_id": "clover", "target_pos": [7.2, 1.92, -7.2], "speed_m_s": 8.0},
        )
        client.call(
            "world.emit_custom_event",
            {"event_name": "round_tactical_execute", "payload": {"map": "de_dust2", "site": "A", "mid_smoked": True}},
        )
        time.sleep(0.35)
        evts = client.drain_events(0.15)
        summary = {
            "ping": ping,
            "subscribed": sub,
            "catalog_block_count": desc.get("catalog_block_count"),
            "physics_layer_count": len(desc.get("physics_layers", {})),
            "dust2_asset_count": snap.get("asset_count"),
            "los_mid_doors_before_smoke": los_mid_open,
            "los_b_tunnels_hollow_arch": los_b_tunnel_open,
            "los_mid_doors_after_smoke": los_mid_smoked,
            "radio_smoke_trigger": radio_act,
            "beacon_a_trigger": beacon_act,
            "clover_catwalk_move": move_act,
            "streamed_event_count": len(evts),
        }
        return summary, evts
    finally:
        client.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=19770)
    args = parser.parse_args()
    summary, received_events = run_demo(args.host, args.port)
    print(json.dumps({"summary": summary, "events": received_events}, ensure_ascii=False, indent=2))
