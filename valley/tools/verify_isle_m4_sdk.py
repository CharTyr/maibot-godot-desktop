#!/usr/bin/env python3
"""End-to-End Real Loopback TCP SDK Verification for MaiValley ACNH M4 AI-Native Gateway.

Spawns headless Godot running IsleKernel on an isolated temporary save slot & ephemeral loopback port,
drives the real `MaiValleyResidentClient` over TCP 127.0.0.1:
  1. Authenticates `starter_uchi` + acquires lease
  2. Calls `observe` -> verifies `isle.ugc_remaining_today == 3`
  3. Calls `create_ugc_item(..., dry_run=True)` -> verifies lint + 32x32 preview PNG base64
  4. Calls `create_ugc_item(..., dry_run=False)` -> creates real 3D UGC lamp
  5. Replays exact same request_id -> verifies idempotent dedupe replay
  6. Calls `gift_player` -> transfers UGC lamp to player pockets
  7. Shuts down Godot cleanly, restarts Godot on the SAME save slot, and asserts the UGC lamp
     persists in player pockets & IsleUgcRegistry after reload!
"""
from __future__ import annotations

import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VALLEY_DIR = ROOT / "valley"
GODOT_DIR = VALLEY_DIR / "godot"
sys.path.insert(0, str(VALLEY_DIR / "tools"))

from mai_valley_resident_sdk import MaiValleyResidentClient  # noqa: E402


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _wait_ready_json(ready_file: Path, timeout_s: float = 25.0) -> dict:
    t0 = time.time()
    while time.time() - t0 < timeout_s:
        if ready_file.is_file():
            try:
                return json.loads(ready_file.read_text(encoding="utf-8"))
            except Exception:
                pass
        time.sleep(0.15)
    raise RuntimeError(f"Timed out waiting for Godot harness ready file: {ready_file}")


def main() -> int:
    godot_bin = os.environ.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot")
    tmp_dir = Path(tempfile.mkdtemp(prefix="maivalley_m4_sdk_"))
    save_dir = tmp_dir / "saves"
    save_dir.mkdir(parents=True, exist_ok=True)
    harness_gd = tmp_dir / "sdk_harness.gd"
    ready1 = tmp_dir / "ready1.json"
    ready2 = tmp_dir / "ready2.json"
    stop1 = tmp_dir / "stop1.flag"
    stop2 = tmp_dir / "stop2.flag"

    harness_src = """extends SceneTree
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
var k: Node = null
var _stop_path: String = ""
func _init() -> void:
\tcall_deferred("_boot")
func _boot() -> void:
\tvar save_root := ""
\tvar ready_path := ""
\tvar port := 19780
\tvar token := "uchi_secret_token_2026_m4_e2e"
\tfor a in OS.get_cmdline_user_args():
\t\tif a.begins_with("--save-root="): save_root = a.substr("--save-root=".length())
\t\telif a.begins_with("--ready-file="): ready_path = a.substr("--ready-file=".length())
\t\telif a.begins_with("--stop-file="): _stop_path = a.substr("--stop-file=".length())
\t\telif a.begins_with("--port="): port = int(a.substr("--port=".length()))
\tvar cat := ValleyCatalog.new()
\tcat.load_all()
\tk = IsleKernelScript.new()
\troot.add_child(k)
\tvar br: Dictionary = k.call("boot", null, PackedStringArray(["--isle-slot=sdk_e2e", "--isle-seed=20260404", "--isle-skip-onboarding", "--resident-port=%d" % port]), save_root)
\tk.ugc_registry.catalog = cat
\tk.resident_gateway.issue_credential("starter_uchi", token)
\tvar pockets_ids: Array = []
\tfor sl in k.pockets.slots:
\t\tif sl is Dictionary and not (sl as Dictionary).is_empty():
\t\t\tpockets_ids.append(String((sl as Dictionary).get("id", "")))
\tvar info := {
\t\t"boot_ok": bool(br.get("ok", false)),
\t\t"port": int(k.resident_gateway.active_port),
\t\t"token": token,
\t\t"ugc_defs": k.ugc_registry.defs.keys(),
\t\t"pocket_ids": pockets_ids,
\t\t"read_only": bool(k.session.read_only),
\t}
\tvar f := FileAccess.open(ready_path, FileAccess.WRITE)
\tf.store_string(JSON.stringify(info))
\tf.close()
func _process(_delta: float) -> bool:
\tif not _stop_path.is_empty() and FileAccess.file_exists(_stop_path):
\t\tif k != null and k.resident_gateway != null:
\t\t\tk.resident_gateway.stop_listening()
\t\tquit(0)
\t\treturn true
\treturn false
"""
    harness_gd.write_text(harness_src, encoding="utf-8")

    p1 = None
    p2 = None
    passed_checks = 0
    try:
        port1 = _free_port()
        cmd1 = [
            godot_bin, "--headless", "--path", str(GODOT_DIR),
            "-s", str(harness_gd), "--",
            f"--save-root={save_dir}",
            f"--ready-file={ready1}",
            f"--stop-file={stop1}",
            f"--port={port1}",
        ]
        p1 = subprocess.Popen(cmd1, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        info1 = _wait_ready_json(ready1)
        assert info1["boot_ok"] and not info1["read_only"], f"Phase 1 boot failed: {info1}"
        live_port = int(info1["port"])
        token = str(info1["token"])
        passed_checks += 1
        print(f"[PASS] sdk_phase1_boot port={live_port}")

        client = MaiValleyResidentClient(host="127.0.0.1", port=live_port, timeout=10.0)
        client.connect()
        auth_r = client.authenticate(token, char_id="starter_uchi", lease_ttl_ms=30000)
        assert auth_r.get("ok"), f"authenticate failed: {auth_r}"
        lease_id = str(auth_r["lease_id"])
        passed_checks += 1
        print(f"[PASS] sdk_auth_and_lease lease_id={lease_id}")

        obs_r = client.observe()
        assert obs_r.get("ok") and int(obs_r.get("isle", {}).get("ugc_remaining_today", 0)) == 3, f"observe failed: {obs_r}"
        passed_checks += 1
        print("[PASS] sdk_observe_isle_quota_3")

        lamp_bp = {
            "default_seed": 202,
            "primitives": [
                {"kind": "cylinder", "ramp": "wood_oak", "pos": [0.0, 0.08, 0.0], "size": [0.40, 0.16, 0.40]},
                {"kind": "cylinder", "ramp": "wood_cedar", "pos": [0.0, 0.52, 0.0], "size": [0.12, 0.74, 0.12]},
                {"kind": "chamfer_box", "ramp": "fabric_cream", "pos": [0.0, 1.02, 0.0], "size": [0.48, 0.36, 0.48]},
            ],
            "declarative_lights": [
                {"pos": [0.0, 0.96, 0.0], "color": "#FFB866", "energy": 0.45, "range": 3.0}
            ],
        }
        dry_r = client.create_ugc_item(
            "海风松木灯", "floor", [2, 2], ["light"], lamp_bp,
            dry_run=True, request_id="sdk_dry_1", lease_id=lease_id,
        )
        assert dry_r.get("ok") and dry_r.get("dry_run") and dry_r.get("preview", {}).get("png_base64"), f"dry_run failed: {dry_r}"
        passed_checks += 1
        print("[PASS] sdk_create_ugc_dry_run_preview_ok")

        cr_r = client.create_ugc_item(
            "海风松木灯", "floor", [2, 2], ["light"], lamp_bp,
            dry_run=False, request_id="sdk_commit_1", lease_id=lease_id,
        )
        assert cr_r.get("ok") and str(cr_r.get("item_id", "")).startswith("ugc_"), f"commit failed: {cr_r}"
        item_id = str(cr_r["item_id"])
        obs_after_1 = client.observe()
        q_after_1 = int(obs_after_1.get("isle", {}).get("ugc_remaining_today", -1))
        inv_after_1 = len(obs_after_1.get("isle", {}).get("inventory", []))
        assert q_after_1 == 2 and inv_after_1 == 1, f"Expected quota=2 inv=1 after 1st commit, got {obs_after_1.get('isle')}"
        passed_checks += 1
        print(f"[PASS] sdk_create_ugc_committed item_id={item_id} quota={q_after_1} inv={inv_after_1}")

        # Idempotent replay on same request_id MUST return replayed=True & leave quota/inventory unchanged!
        rep_r = client.create_ugc_item(
            "海风松木灯", "floor", [2, 2], ["light"], lamp_bp,
            dry_run=False, request_id="sdk_commit_1", lease_id=lease_id,
        )
        obs_after_rep = client.observe()
        assert rep_r.get("ok") and rep_r.get("replayed") is True and str(rep_r.get("item_id", "")) == item_id, f"replay failed: {rep_r}"
        assert int(obs_after_rep.get("isle", {}).get("ugc_remaining_today", -1)) == 2 and len(obs_after_rep.get("isle", {}).get("inventory", [])) == 1, f"replay mutated state: {obs_after_rep.get('isle')}"
        passed_checks += 1
        print("[PASS] sdk_create_ugc_idempotent_replay_verified")

        # Gift crafted UGC item to player pockets, AND exhaust remaining 2/3 daily UGC quota (testing post-reboot replay even at 0 quota!)
        gift_r = client.gift_player(item_id, note="来自远方 AI 伙伴的手作台灯！", request_id="sdk_gift_1", lease_id=lease_id)
        assert gift_r.get("ok") and gift_r.get("delivered_to") == "pockets", f"gift_player failed: {gift_r}"
        passed_checks += 1
        print("[PASS] sdk_gift_player_delivered_to_pockets")

        c_q2 = client.create_ugc_item("海风松木灯二号", "floor", [2, 2], ["light"], lamp_bp, dry_run=False, request_id="sdk_commit_2", lease_id=lease_id)
        c_q3 = client.create_ugc_item("海风松木灯三号", "floor", [2, 2], ["light"], lamp_bp, dry_run=False, request_id="sdk_commit_3", lease_id=lease_id)
        assert c_q2.get("ok") and c_q3.get("ok"), f"quota fill failed: {c_q2} {c_q3}"
        item_id_3 = str(c_q3["item_id"])
        obs_q0 = client.observe()
        assert int(obs_q0.get("isle", {}).get("ugc_remaining_today", -1)) == 0, f"expected 0 quota, got {obs_q0.get('isle')}"
        passed_checks += 1
        print(f"[PASS] sdk_quota_exhausted_at_3 item_id_3={item_id_3}")

        client.release(lease_id=lease_id)
        client.close()
        stop1.write_text("stop", encoding="utf-8")
        p1.wait(timeout=15)
        p1 = None

        # Phase 2: Restart Godot on the SAME save slot & verify:
        #   (a) UGC item survived in pockets & registry
        #   (b) SAME-args retry of quota-exhausted 3rd UGC request STILL replays cleanly with replayed=True!
        #   (c) DIFFERENT-args retry of gift request_id is rejected with request_id_conflict!
        port2 = _free_port()
        cmd2 = [
            godot_bin, "--headless", "--path", str(GODOT_DIR),
            "-s", str(harness_gd), "--",
            f"--save-root={save_dir}",
            f"--ready-file={ready2}",
            f"--stop-file={stop2}",
            f"--port={port2}",
        ]
        p2 = subprocess.Popen(cmd2, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        info2 = _wait_ready_json(ready2)
        assert info2["boot_ok"] and not info2["read_only"], f"Phase 2 boot failed: {info2}"
        assert item_id in info2["ugc_defs"], f"UGC missing from registry after reload: {info2}"
        assert info2["pocket_ids"].count(item_id) == 1, f"UGC count mismatch in pockets after reload: {info2}"
        c2 = MaiValleyResidentClient(host="127.0.0.1", port=int(info2["port"]), timeout=10.0)
        c2.connect()
        a2 = c2.authenticate(str(info2["token"]), char_id="starter_uchi", lease_ttl_ms=30000)
        assert a2.get("ok"), f"Phase 2 auth failed: {a2}"
        lid2 = str(a2["lease_id"])
        # (b) P1-06: On the EXACT SAME request_id "sdk_commit_3" after reboot:
        #     FIRST send dry_run=True -> MUST return request_id_conflict WITHOUT writing a gateway receipt;
        #     SECOND send tampered args -> MUST return request_id_conflict WITHOUT polluting gateway receipts;
        #     THIRD retry ORIGINAL args -> MUST STILL replay cleanly with ok=True, replayed=True!
        conflict_dry = c2.create_ugc_item("海风松木灯三号", "floor", [2, 2], ["light"], lamp_bp, dry_run=True, request_id="sdk_commit_3", lease_id=lid2)
        assert (not conflict_dry.get("ok")) and conflict_dry.get("reason") == "request_id_conflict", f"Expected conflict on dry_run=True sdk_commit_3, got: {conflict_dry}"
        conflict_same = c2.create_ugc_item("篡改名字的松木灯", "floor", [2, 2], ["light"], lamp_bp, dry_run=False, request_id="sdk_commit_3", lease_id=lid2)
        assert (not conflict_same.get("ok")) and conflict_same.get("reason") == "request_id_conflict", f"Expected conflict on tampered sdk_commit_3, got: {conflict_same}"
        rep_post = c2.create_ugc_item("海风松木灯三号", "floor", [2, 2], ["light"], lamp_bp, dry_run=False, request_id="sdk_commit_3", lease_id=lid2)
        assert rep_post.get("ok") and rep_post.get("replayed") is True and str(rep_post.get("item_id", "")) == item_id_3, f"Post-conflict original-args replay failed (receipt polluted!): {rep_post}"
        passed_checks += 1
        print(f"[PASS] sdk_phase2_dryrun_and_conflict_then_original_replay_unpolluted item_id={item_id_3}")
        # (c) Post-reboot DIFFERENT-args retry on gift MUST also return request_id_conflict!
        conflict_r = c2.gift_player(item_id, note="篡改后的参数！", request_id="sdk_gift_1", lease_id=lid2)
        assert (not conflict_r.get("ok")) and conflict_r.get("reason") == "request_id_conflict", f"Expected request_id_conflict after reboot, got: {conflict_r}"
        c2.release(lease_id=lid2)
        c2.close()
        passed_checks += 1
        print(f"[PASS] sdk_phase2_reload_survived_and_receipt_conflict_enforced item_id={item_id}")

        stop2.write_text("stop", encoding="utf-8")
        p2.wait(timeout=15)
        p2 = None

        print(f"\n=== VERIFY ISLE M4 SDK E2E: {passed_checks}/{passed_checks} PASS ===")
        return 0
    finally:
        for p in (p1, p2):
            if p is not None and p.poll() is None:
                p.kill()
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
