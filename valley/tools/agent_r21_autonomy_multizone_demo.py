#!/usr/bin/env python3
"""
Mai Valley v3 (r21) · 外部独立 Python Agent JSON-RPC 2.0 端到端实测客户端
覆盖验证:
  1. 全部 45 项 JSON-RPC 2.0 方法发现 (rpc.describe)
  2. 支柱 C: 室内多房间局部地板分区混刷 (room.paint_floor_zone)、分段护墙壁纸混刷 (room.paint_wall_zone)、
     任意墙面动态开窗采光 (room.mount_window) 与拱门隔断生成 (asset.spawn)
  3. 支柱 B: OC 自主微生活可供性发现 (autonomy.list_affordances)、立即驱动效用微生活 (autonomy.step_now)、
     状态快照查询 (autonomy.get_status) 以及外部 ACP 指令抢占无感接管退让 (resident.emote -> external_override_active)
"""
import json
import os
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
        "--", "--rpc-daemon-test", "--rpc-port=19783",
    ])
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
    port = None
    try:
        t0 = time.time()
        while time.time() - t0 < 30.0:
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

        sock = socket.create_connection(("127.0.0.1", port), timeout=12.0)
        sock_f = sock.makefile("r", encoding="utf-8")

        desc, _ = rpc_call(sock_f, sock, 1, "rpc.describe", {})
        assert len(desc["methods"]) >= 45, f"Expected 45 RPC methods, got {len(desc['methods'])}"

        rpc_call(sock_f, sock, 2, "events.subscribe", {"topics": ["*"]})

        # 切换到室内客厅场景验证支柱 C: 地板分区混刷 + 分段壁纸 + 右侧墙动态开窗 + 拱门隔断
        sw_res, _ = rpc_call(sock_f, sock, 3, "scene.switch", {"scene_path": "res://scenes_data/02_indoor_parlor_kitchen.json"})
        assert sw_res["ok"] is True

        fz_res, _ = rpc_call(sock_f, sock, 4, "room.paint_floor_zone", {
            "min_x": 2.25,
            "max_x": 9.3,
            "min_z": -5.7,
            "max_z": 5.7,
            "theme": "terracotta_bakery"
        })
        assert fz_res["ok"] is True and int(fz_res.get("zone_count", 1)) >= 1

        wz_res, _ = rpc_call(sock_f, sock, 5, "room.paint_wall_zone", {
            "zone_key": "back_right",
            "theme": "terracotta_bakery"
        })
        assert wz_res["ok"] is True

        win_res, _ = rpc_call(sock_f, sock, 6, "room.mount_window", {
            "wall_face": "right",
            "offset": -1.5,
            "height_y": 2.75,
            "window_id": "ugc_indoor_daylight_window",
            "width_m": 2.40
        })
        assert win_res["ok"] is True and int(win_res.get("active_indoor_windows", 0)) >= 3

        arch_res, _ = rpc_call(sock_f, sock, 7, "asset.spawn", {
            "id": "ugc_partition_arch_doorway",
            "pos": [5.15, 0.0, -1.15],
            "rot_y": 0.0,
            "variant": "terracotta_kitchen",
            "ugc_params": {"width_m": 3.80},
            "pop_tween": False
        })
        assert arch_res["ok"] is True

        # 验证支柱 B: 智能家具可供性扫描 + 立即驱动微生活 + 外部 ACP 指令抢占退让
        aff_res, _ = rpc_call(sock_f, sock, 8, "autonomy.list_affordances", {})
        assert aff_res["ok"] is True and int(aff_res.get("count", 0)) >= 4

        step_res, _ = rpc_call(sock_f, sock, 9, "autonomy.step_now", {
            "char_id": "marina",
            "preferred_role": "rest_seat",
            "instant": True
        })
        assert step_res["ok"] is True and step_res["role"] == "rest_seat"

        # 外部 ACP 发送显式指令 resident.emote -> 验证自主微生活立即标记 external_override_active 让权
        em_res, _ = rpc_call(sock_f, sock, 10, "resident.emote", {
            "char_id": "marina",
            "emote": "music",
            "text": "收到ACP指令",
            "duration_s": 4.0,
            "override_hold_s": 20.0
        })
        assert em_res["ok"] is True

        st_res, _ = rpc_call(sock_f, sock, 11, "autonomy.get_status", {})
        assert st_res["ok"] is True
        marina_override = False
        for rs in st_res.get("residents", []):
            if str(rs.get("char_id", "")).lower() == "marina":
                marina_override = bool(rs.get("external_override_active", False))
        assert marina_override is True

        sock.close()
        print(json.dumps({
            "external_r21_rpc_e2e_ok": True,
            "methods_verified": len(desc["methods"]),
            "active_indoor_windows": win_res.get("active_indoor_windows"),
            "affordances_discovered": aff_res.get("count"),
            "autonomous_step_summary": step_res.get("summary", ""),
            "acp_override_yield_active": marina_override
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
