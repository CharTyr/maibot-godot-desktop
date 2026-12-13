#!/usr/bin/env python3
"""
Mai Valley v3 (r18) · 外部独立 AI Agent 进程 TCP Socket (NDJSON JSON-RPC 2.0) 实测客户端
演示能力:
  1. 自动连接运行中的 Godot 4.3 守护进程 (默认 127.0.0.1:19770) 并订阅实时事件流 (events.subscribe)
  2. 查询 3D 多层自动寻路网格统计 (nav.get_stats) 与跨三层坡道 A* 路径规划 (nav.find_path)
  3. 驱动二头身角色挂载 3D 像素手持微缩道具 (resident.equip_prop)、弹出 1:1 原生 12px 像素汉字气泡 (resident.emote)
  4. 下发高阶语义交互指令 (resident.navigate_and_interact)，自动绕障、穿双门/拱洞并触发目标资产能力!
"""
import json
import os
import socket
import sys
import time
from pathlib import Path


def send_rpc(sock_file_w, sock_file_r, events_out: list, req_id: int, method: str, params: dict) -> dict:
    payload = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}, ensure_ascii=False) + "\n"
    sock_file_w.write(payload)
    sock_file_w.flush()
    while True:
        line = sock_file_r.readline()
        if not line:
            raise RuntimeError(f"Socket closed while waiting for id={req_id} ({method})")
        msg = json.loads(line)
        if "method" in msg and "id" not in msg:
            events_out.append(msg)
        elif msg.get("id") == req_id:
            if "error" in msg:
                raise RuntimeError(f"RPC error on {method}: {msg['error']}")
            return msg.get("result", {})


def main() -> None:
    port = int(os.environ.get("MAI_VALLEY_RPC_PORT", "19770"))
    out_json = Path(sys.argv[1]) if len(sys.argv) > 1 else None

    sock = socket.create_connection(("127.0.0.1", port), timeout=6.0)
    rf = sock.makefile("r", encoding="utf-8")
    wf = sock.makefile("w", encoding="utf-8")
    events: list[dict] = []

    ping = send_rpc(wf, rf, events, 1, "rpc.ping", {})
    desc = send_rpc(wf, rf, events, 2, "rpc.describe", {})
    sub = send_rpc(wf, rf, events, 3, "events.subscribe", {"topics": ["*"]})
    nav_stats = send_rpc(wf, rf, events, 4, "nav.get_stats", {})
    path_l1_l3 = send_rpc(wf, rf, events, 5, "nav.find_path", {
        "from": [1.5, 0.0, -10.2],
        "to": [9.2, 1.92, -7.2],
        "smooth": True,
    })
    equip_res = send_rpc(wf, rf, events, 6, "resident.equip_prop", {
        "char_id": "marina",
        "prop_id": "coffee_cup",
    })
    emote_res = send_rpc(wf, rf, events, 7, "resident.emote", {
        "char_id": "marina",
        "emote": "coffee",
        "text": "收到指令!",
        "duration_s": 12.0,
    })
    nav_act = send_rpc(wf, rf, events, 8, "resident.navigate_and_interact", {
        "char_id": "clover",
        "target_uid": "beacon_a_01",
        "action": "plant_beacon",
        "speed_m_s": 12.0,
        "pre_equip_prop": "tactical_c4",
        "arrival_emote": "tactical",
        "arrival_text": "A点就位!",
    })

    time.sleep(0.85)
    snap = send_rpc(wf, rf, events, 9, "world.get_snapshot", {"persist_file": False})

    report = {
        "ping": ping,
        "method_count": len(desc.get("methods", [])),
        "supported_emotes": desc.get("supported_emotes", []),
        "supported_props": desc.get("supported_props", []),
        "subscribed": sub,
        "nav_stats": nav_stats,
        "multilayer_path_l1_to_l3": path_l1_l3,
        "equip_prop": equip_res,
        "emote_bubble": emote_res,
        "navigate_and_interact": nav_act,
        "residents_snapshot": snap.get("residents", []),
        "events_received_count": len(events),
        "events_received": events,
    }
    if out_json:
        out_json.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"[EXT_AGENT_R18_OK] methods={report['method_count']} nav_nodes={nav_stats.get('walkable_nodes')} "
        f"l1_l3_wps={len(path_l1_l3.get('waypoints', []))} events={len(events)}"
    )
    sock.close()


if __name__ == "__main__":
    main()
