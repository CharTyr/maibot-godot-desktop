#!/usr/bin/env python3
"""
Mai Valley v3 (r20) · 外部独立 Python Agent JSON-RPC 2.0 端到端实测客户端
覆盖验证:
  1. 全部 37 项 JSON-RPC 2.0 方法发现 (rpc.describe)
  2. X-Ray 2x2 Bayer 像素透视控制 (editor.set_xray)、情境浮动胶囊目标锚定 (editor.inspect_target)、32x32 缩略图统计 (editor.get_thumbnails_stats)
  3. 跨玩家家园包自包含导出 (home.export_bundle) 与含未知第三方资产 + 自制原语家具的无污染沙箱串门热挂载 (home.visit_bundle)
  4. MultiMesh 硬件批渲染与休眠光源性能遥测查询 (perf.get_metrics)
"""
import json
import os
import shutil
import socket
import tempfile
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
def _resolve_godot_bin() -> Path:
    env_bin = os.environ.get("GODOT_BIN")
    if env_bin:
        return Path(env_bin)
    for cand in ("godot", "godot4"):
        found = shutil.which(cand)
        if found:
            return Path(found)
    mac_app = Path("/Applications/Godot.app/Contents/MacOS/Godot")
    if mac_app.is_file():
        return mac_app
    return Path("godot")

GODOT_BIN = _resolve_godot_bin()


def rpc_call(sock_file, sock: socket.socket, req_id: int, method: str, params: dict) -> tuple[dict, list]:
    payload = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params}) + "\n"
    sock.sendall(payload.encode("utf-8"))
    events = []
    while True:
        line = sock_file.readline()
        if not line:
            raise RuntimeError(f"Socket closed waiting for req_id={req_id} ({method})")
        msg = json.loads(line)
        if "method" in msg and "id" not in msg:
            events.append(msg)
        elif msg.get("id") == req_id:
            if "error" in msg:
                raise RuntimeError(f"RPC error on {method}: {msg['error']}")
            return msg["result"], events


def main() -> int:
    env = dict(os.environ)
    tmp_xdg = None
    if sys.platform.startswith("linux") and not env.get("XDG_RUNTIME_DIR"):
        tmp_xdg = tempfile.mkdtemp(prefix="mai_xdg_")
        os.chmod(tmp_xdg, 0o700)
        env["XDG_RUNTIME_DIR"] = tmp_xdg
    cmd = []
    if sys.platform.startswith("linux") and not env.get("DISPLAY") and not env.get("WAYLAND_DISPLAY") and shutil.which("xvfb-run"):
        cmd.extend(["xvfb-run", "-a", "-s", "-screen 0 1320x828x24"])
    cmd.extend([
        str(GODOT_BIN),
        "--audio-driver", "Dummy",
        "--path", str(ROOT / "godot"),
        "--rendering-method", "forward_plus",
        "--quit-after", "600",
        "--", "--rpc-daemon-test", "--rpc-port=19782",
    ])
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
    port = None
    try:
        t0 = time.time()
        while time.time() - t0 < 25.0:
            line = proc.stdout.readline()
            if not line:
                break
            if "[RPC_READY]" in line:
                for tok in line.strip().split():
                    if tok.startswith("port="):
                        port = int(tok.split("=", 1)[1])
                break
        if not port:
            raise RuntimeError("Did not receive [RPC_READY] from Godot daemon")

        sock = socket.create_connection(("127.0.0.1", port), timeout=10.0)
        sock_f = sock.makefile("r", encoding="utf-8")

        desc, _ = rpc_call(sock_f, sock, 1, "rpc.describe", {})
        assert len(desc["methods"]) >= 37, f"Expected 37 RPC methods, got {len(desc['methods'])}"
        assert desc["home_bundle_schema"] in ("mai_valley_home_bundle_v1", "mai_valley_home_bundle_v2")

        rpc_call(sock_f, sock, 2, "events.subscribe", {"topics": ["*"]})

        thumbs, _ = rpc_call(sock_f, sock, 3, "editor.get_thumbnails_stats", {})
        assert thumbs["ready"] is True and thumbs["total_icons"] >= 120, f"Thumbnails not ready: {thumbs}"

        xray_res, ev1 = rpc_call(sock_f, sock, 4, "editor.set_xray", {
            "open_workbench": True,
            "mode": "front",
            "focus_world": [0.0, 1.0, 0.0],
            "radius_m": 2.6
        })
        assert xray_res["ok"] is True and xray_res["xray_front_cutaway"] is True

        exp_summary, _ = rpc_call(sock_f, sock, 5, "home.export_bundle", {
            "owner": {"author_id": "ext_py_agent", "home_title": "Python导出的甜品广场"},
            "summary_only": True
        })
        assert exp_summary["ok"] is True and exp_summary["stats"]["block_count"] >= 15

        # 构造带自定义原语灯座 + 未知外部第三方资产 ID 的客访家园包并通过 TCP 实时串门!
        guest_bundle = {
            "schema": "mai_valley_home_bundle_v1",
            "owner": {"author_id": "remote_friend_iris", "home_title": "鸢尾的星空小筑"},
            "embedded_blueprints": {
                "iris_custom_star_pedestal": {
                    "id": "iris_custom_star_pedestal",
                    "label": "鸢尾星辉石台",
                    "category": "ugc_procedural",
                    "is_surface_host": True,
                    "primitives": [
                        {"kind": "chamfer_box", "size": [0.9, 0.72, 0.9], "pos": [0.0, 0.36, 0.0], "ramp": "stone_warm", "bevel": 0.03},
                        {"kind": "tapered_limb", "r0": 0.22, "r1": 0.14, "p0": [0.0, 0.72, 0.0], "p1": [0.0, 1.02, 0.0], "ramp": "brass_gold", "sides": 8}
                    ]
                }
            },
            "asset_manifest": {
                "unseen_dlc_celestial_globe_v3": {
                    "label": "未知星象仪模组",
                    "size": [0.76, 0.92, 0.76],
                    "tags": ["decor"]
                }
            },
            "scene": {
                "title": "鸢尾的星空小筑",
                "type": "outdoor",
                "biome": "misty_coast",
                "weather": "clear_pollen",
                "blocks": [
                    {"id": "iris_custom_star_pedestal", "inst_uid": "star_ped_01", "pos": [-1.2, 0.0, 1.5], "rot_y": 0.0},
                    {"id": "iris_custom_star_pedestal", "inst_uid": "star_ped_02", "pos": [1.2, 0.0, 1.5], "rot_y": 90.0},
                    {"id": "iris_custom_star_pedestal", "inst_uid": "star_ped_03", "pos": [0.0, 0.0, 2.8], "rot_y": 45.0},
                    {"id": "unseen_dlc_celestial_globe_v3", "inst_uid": "globe_proxy_01", "pos": [2.6, 0.0, 1.8], "rot_y": 15.0}
                ],
                "asset_links": [
                    {"id": "lnk_iris_01", "source_uid": "star_ped_01", "when_signal": "on_interacted", "target_uid": "globe_proxy_01", "do_action": "inspect_pulse"}
                ]
            }
        }
        visit_res, _ = rpc_call(sock_f, sock, 6, "home.visit_bundle", {"bundle": guest_bundle})
        assert visit_res["ok"] is True and visit_res["zero_dropped"] is True and visit_res["spawned_blocks"] == 4
        assert "unseen_dlc_celestial_globe_v3" in visit_res["synthesized_proxies"]

        insp_res, _ = rpc_call(sock_f, sock, 7, "editor.inspect_target", {"kind": "asset", "target_id": "globe_proxy_01"})
        assert insp_res["ok"] is True and insp_res["inspected_id"] == "globe_proxy_01"

        perf_res, _ = rpc_call(sock_f, sock, 8, "perf.get_metrics", {})
        assert perf_res["batching_enabled"] is True and perf_res["multimesh_batch_nodes"] >= 1
        assert perf_res["weather_cpu_process_enabled"] is False

        sock.close()
        print(json.dumps({
            "external_rpc_e2e_ok": True,
            "methods_verified": len(desc["methods"]),
            "thumbnails_cached": thumbs["total_icons"],
            "visited_guest_blocks": visit_res["spawned_blocks"],
            "synthesized_proxies": visit_res["synthesized_proxies"],
            "multimesh_batches": perf_res["multimesh_batch_nodes"]
        }, ensure_ascii=False))
        return 0
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5.0)
        except subprocess.TimeoutExpired:
            proc.kill()


if __name__ == "__main__":
    sys.exit(main())
