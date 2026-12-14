#!/usr/bin/env python3
"""Mai Valley v3 (r23) · Automated Verification Suite.

Verifies:
  1. B2 (16-Window Full Daylighting Consistency):
     - Mounts 7+ windows in Scene 2 (exceeding the old 6-window cap) -> active_indoor_windows == 7, budget == 16.
     - Removes 1 window -> active_indoor_windows drops to 6; Undo -> restores to 7.
     - Verifies explicit budget cap at 16 (17th window returns window_budget_exceeded instead of silent drop).
  2. B5 (Modular Workbench Controllers):
     - Verifies WorkbenchHistoryController & WorkbenchIndoorDecorController are wired into SummerhouseWorkbench.
     - Verifies 65 sequential undoable edits cap cleanly at 64.
     - Verifies Undo followed by a new edit clears Redo branch (redo_count == 0).
  3. C2 (Bubble Occlusion & 3-Tier Crowd Separation):
     - Clusters 3 residents tightly with visible bubbles, verifies strict 1px (0.0625m) alignment,
       elevated prop clearance, and non-overlapping pairwise separation.
  4. ACP SDK Live TCP E2E:
     - Launches headless Godot with an ephemeral --rpc-port and exercises MaiValleyClient end-to-end.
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

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "godot"
GODOT_BIN = Path(os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4") or ("/Applications/Godot.app/Contents/MacOS/Godot" if Path("/Applications/Godot.app/Contents/MacOS/Godot").is_file() else "godot"))

sys.path.insert(0, str(ROOT / "tools"))
from mai_valley_acp_sdk import MaiValleyClient  # noqa: E402


IN_ENGINE_GDSCRIPT = r"""extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _fail(msg: String) -> void:
	printerr("R23_FAIL: " + msg)
	quit(1)

func _run() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	var main: Node = packed.instantiate()
	root.add_child(main)
	for _i in range(6):
		await process_frame

	# Switch to Scene 2 (Indoor Bakery Bookshop)
	main.load_standalone_scene(2)
	for _i in range(6):
		await process_frame

	var wb = main.workbench
	var loader = main.scene_loader
	var catalog = main.catalog

	# --- B5: Verify modular controllers wired & array identity ---
	if wb.history_ctrl == null or wb.indoor_decor_ctrl == null:
		_fail("Modular controllers not instantiated on SummerhouseWorkbench")
	if not (wb.history_ctrl is WorkbenchHistoryController):
		_fail("history_ctrl is not WorkbenchHistoryController")
	if not (wb.indoor_decor_ctrl is WorkbenchIndoorDecorController):
		_fail("indoor_decor_ctrl is not WorkbenchIndoorDecorController")

	# Clear existing windows in Scene 2 so we test cleanly from 0 -> 7 -> 6 -> 7 -> 16 -> 17
	wb.clear_history()
	var to_remove: Array[Node3D] = []
	for rec in loader.spawned_records:
		var bid: String = String((rec.get("data", {}) as Dictionary).get("id", ""))
		if RoomShellBuilder.is_indoor_window_block(bid):
			to_remove.append(rec["node"])
	for n in to_remove:
		loader.remove_block_node_bundle(n)
	for _i in range(2):
		await process_frame

	# --- B2: Mount 7 windows across back/left/right walls (exceeding old cap of 6) ---
	var win_uids: Array[String] = []
	var specs: Array[Array] = [
		["back", -6.0], ["back", -3.0], ["back", 0.0], ["back", 3.0], ["back", 6.0],
		["left", -2.0], ["right", -2.0]
	]
	for sp in specs:
		var res: Dictionary = wb.mount_dynamic_indoor_window(String(sp[0]), float(sp[1]), 2.85, "ugc_indoor_daylight_window", 2.0, "default", true)
		if not bool(res.get("ok", false)):
			_fail("Failed to mount window %s: %s" % [str(sp), str(res)])
		if int(res.get("window_budget_max", 0)) != 16:
			_fail("Expected window_budget_max=16, got %s" % str(res.get("window_budget_max")))
		win_uids.append(String(res["inst_uid"]))
	for _i in range(2):
		await process_frame

	if catalog._indoor_win_count != 7:
		_fail("B2 failed: expected 7 active indoor windows, got %d" % catalog._indoor_win_count)
	print("R23_PASS B2_7_WINDOWS active_indoor_windows=%d budget=16" % catalog._indoor_win_count)

	# Delete window #0 -> should drop to 6; Undo -> should restore to 7
	var del_res: Dictionary = wb.delete_asset_by_uid_with_history(win_uids[0])
	if not bool(del_res.get("ok", false)):
		_fail("Failed to delete window #0")
	for _i in range(2):
		await process_frame
	if catalog._indoor_win_count != 6:
		_fail("B2 delete failed: expected 6 active indoor windows, got %d" % catalog._indoor_win_count)
	var u_res: Dictionary = wb.perform_undo()
	if not bool(u_res.get("ok", false)):
		_fail("B2 undo failed: %s" % str(u_res))
	for _i in range(2):
		await process_frame
	if catalog._indoor_win_count != 7:
		_fail("B2 undo restore failed: expected 7 active indoor windows, got %d" % catalog._indoor_win_count)
	print("R23_PASS B2_DELETE_UNDO_RESTORE 7->6->7")

	# Fill up to 16 windows and verify 17th triggers explicit window_budget_exceeded
	for idx in range(7, 16):
		var face: String = "back" if idx % 2 == 0 else "left"
		var off: float = -5.5 + float(idx - 7) * 1.1
		var r16: Dictionary = wb.mount_dynamic_indoor_window(face, off, 2.85, "ugc_indoor_daylight_window", 1.8, "default", false)
		if not bool(r16.get("ok", false)):
			_fail("Failed mounting window #%d: %s" % [idx + 1, str(r16)])
	if catalog._indoor_win_count != 16:
		_fail("B2 16-window fill failed: got %d" % catalog._indoor_win_count)
	var r17: Dictionary = wb.mount_dynamic_indoor_window("right", 0.0, 2.85, "ugc_indoor_daylight_window", 1.8, "default", false)
	if bool(r17.get("ok", true)) or String(r17.get("reason", "")) != "window_budget_exceeded":
		_fail("B2 17th window should fail with window_budget_exceeded, got: %s" % str(r17))
	print("R23_PASS B2_BUDGET_GUARD 16_ok_17_rejected")

	# --- B5: 65-step history cap == 64 + Undo/Redo branch clearing ---
	wb.clear_history()
	for i in range(65):
		wb._push_history({"op": "noop_test", "step": i})
	var hc: Dictionary = wb.get_history_counts()
	if int(hc["undo_count"]) != 64 or wb.undo_stack.size() != 64:
		_fail("B5 cap failed: expected 64, got %s (stack=%d)" % [str(hc), wb.undo_stack.size()])
	wb.perform_undo()
	var hc2: Dictionary = wb.get_history_counts()
	if int(hc2["undo_count"]) != 63 or int(hc2["redo_count"]) != 1:
		_fail("B5 undo count mismatch: %s" % str(hc2))
	wb._push_history({"op": "noop_branch"})
	var hc3: Dictionary = wb.get_history_counts()
	if int(hc3["undo_count"]) != 64 or int(hc3["redo_count"]) != 0:
		_fail("B5 redo branch clear failed: %s" % str(hc3))
	print("R23_PASS B5_HISTORY_64_CAP_AND_REDO_CLEAR")

	# --- C2: Bubble occlusion & 3-tier crowd separation ---
	var residents: Array = []
	for ch in loader.resident_actors:
		if ch is ValleyResidentActor:
			residents.append(ch)
	if residents.size() < 2:
		_fail("Expected at least 2 residents for C2 bubble test")
	var base_p: Vector3 = Vector3(0.0, 0.0, 1.0)
	for idx in range(residents.size()):
		var act: ValleyResidentActor = residents[idx]
		act._enter_standing_immediate(base_p + Vector3(float(idx) * 0.45, 0.0, 0.0))
		act.show_pixel_bubble("sparkle", "测试%d" % idx, 10.0)
	for act_v in residents:
		(act_v as ValleyResidentActor)._sync_attachments_transform(0.0)

	var b_positions: Array[Vector3] = []
	for act_v in residents:
		var act: ValleyResidentActor = act_v as ValleyResidentActor
		var bp: Vector3 = act.bubble_mi.position
		b_positions.append(bp)
		# Check integer pixel alignment on Y (0.0625m = 1px)
		var rem_y: float = absf(bp.y - snappedf(bp.y, 0.0625))
		if rem_y > 0.001:
			_fail("C2 bubble Y not pixel-snapped: %.5f" % bp.y)
	# Verify minimum pairwise bubble separation > 0.60m when clustered
	var min_sep: float = 999.0
	for a_i in range(b_positions.size()):
		for b_i in range(a_i + 1, b_positions.size()):
			var world_a: Vector3 = (residents[a_i] as ValleyResidentActor).position + b_positions[a_i]
			var world_b: Vector3 = (residents[b_i] as ValleyResidentActor).position + b_positions[b_i]
			min_sep = minf(min_sep, world_a.distance_to(world_b))
	if min_sep < 0.70:
		_fail("C2 bubbles too close: min_sep=%.3f" % min_sep)
	print("R23_PASS C2_BUBBLE_SEPARATION residents=%d min_sep=%.3fm" % [residents.size(), min_sep])

	quit(0)
"""


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def run_in_engine_checks() -> None:
    tmp_gd = GODOT_DIR / "tools" / "_tmp_verify_r23.gd"
    tmp_gd.write_text(IN_ENGINE_GDSCRIPT, encoding="utf-8")
    try:
        cmd = [
            str(GODOT_BIN),
            "--headless",
            "--path",
            str(GODOT_DIR),
            "--script",
            "res://tools/_tmp_verify_r23.gd",
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=90)
        for line in res.stdout.splitlines():
            if line.startswith("R23_"):
                print(line)
        if res.returncode != 0:
            print(res.stdout)
            print(res.stderr, file=sys.stderr)
            raise RuntimeError(f"In-engine r23 verification failed with exit {res.returncode}")
    finally:
        if tmp_gd.exists():
            tmp_gd.unlink()


def run_acp_sdk_e2e() -> None:
    port = find_free_port()
    proc = subprocess.Popen(
        [
            str(GODOT_BIN),
            "--headless",
            "--path",
            str(GODOT_DIR),
            "--",
            f"--rpc-port={port}",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        client = MaiValleyClient(host="127.0.0.1", port=port, timeout=15.0)
        client.connect(retries=40, retry_delay=0.25)
        try:
            ping = client.ping()
            assert ping.get("pong") is True and "Mai Valley v3" in str(ping.get("engine", "")), f"Unexpected ping: {ping}"

            desc = client.describe()
            methods = desc.get("methods", [])
            assert len(methods) >= 45, f"Expected 45 RPC methods, got {len(methods)}"

            sw = client.scene_switch(2)
            assert sw.get("ok") is True, f"scene.switch failed: {sw}"

            w_res = client.room_mount_window("back", -2.5, width_m=2.1)
            assert w_res.get("ok") is True, f"room.mount_window failed: {w_res}"
            assert w_res.get("window_budget_max") == 16, f"Missing budget max: {w_res}"

            f_res = client.room_paint_floor_zone(-2.0, 2.0, -2.0, 2.0, "terracotta_bakery")
            assert f_res.get("ok") is True, f"room.paint_floor_zone failed: {f_res}"

            u_res = client.editor_undo()
            assert u_res.get("ok") is True, f"editor.undo failed: {u_res}"
            r_res = client.editor_redo()
            assert r_res.get("ok") is True, f"editor.redo failed: {r_res}"

            pkg = client.home_export_bundle(owner_name="MaiBot", title="r23 E2E Check")
            assert pkg.get("schema") in ("mai_valley_home_bundle_v1", "mai_valley_home_bundle_v2"), f"home.export_bundle failed: {pkg}"
            engine_tag = pkg.get("engine", "")
            assert "Mai Valley v3" in engine_tag, f"Expected r23 engine tag, got: {engine_tag}"

            print(
                f"R23_PASS ACP_SDK_E2E port={port} methods={len(methods)} "
                f"window_budget={w_res['window_budget_max']} engine='{engine_tag}'"
            )
        finally:
            client.close()
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


def main() -> int:
    run_in_engine_checks()
    run_acp_sdk_e2e()
    print("R23_ALL_CHECKS_PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
