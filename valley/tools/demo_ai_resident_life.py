#!/usr/bin/env python3
"""
MaiValley AI-Native Resident Day-in-the-Life Live TCP Showcase (Milestone M8).

Boots a real headless Godot IsleKernel on an isolated temp save directory during
August Fireworks Show (Sunday 20:15), connects an external AI Resident Agent over
loopback TCP via MaiValleyResidentClient, and executes the full AI-native loop:
  1. self.observe -> reads active_event (fireworks_show, host_yanhuo), unwatered flora & ugc quota
  2. create_ugc_item (dry_run preview -> commit -> idempotent replay)
  3. place_item -> places AI-crafted procedural 3D lantern onto live island tile_map
  4. water_flower & water_crop -> waters player's Mendelian rose & M7 pumpkin crop
  5. celebrate_event + chat.send -> celebrates Fireworks Show & chats with player
  6. create_ugc_item #2 + gift_player -> crafts & gifts procedural table to player
  7. Cold Reboot Persistence, Exact Flower+Crop Survival & Post-Event Receipt Integrity Proof ->
     shuts down Godot, cold-boots on the same save slot at BOTH active and post-event times,
     proving placed UGC, gifted UGC, exact flower & crop watered persistence, client-only
     receipt replay after event ends, conflict rejection, and off-event celebrate_event rejection!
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

ROOT = Path(__file__).resolve().parents[1]
GODOT_DIR = ROOT / "godot"
sys.path.insert(0, str(ROOT / "tools"))

from mai_valley_resident_sdk import MaiValleyResidentClient  # noqa: E402


HARNESS_GD = r'''extends SceneTree

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

var kernel: IsleKernelScript
var stop_file: String = ""
var ticks: int = 0


func _unix_local(y: int, m: int, d: int, hh: int, mm: int, tz_off: int) -> int:
	var yy := y - (1 if m <= 2 else 0)
	var era := int(floor(float(yy) / 400.0))
	var yoe := yy - era * 400
	var mp := m + (-3 if m > 2 else 9)
	var doy := int((153 * mp + 2) / 5) + d - 1
	var doe := yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
	var days := era * 146097 + doe - 719468
	return days * 86400 + hh * 3600 + mm * 60 - tz_off


func _find_open_cells(tm: IsleTileMapScript, count: int, player_cell: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var po := tm.get_plaza_origin()
	var plaza_r := Rect2i(po.x - 1, po.y - 1, 10, 8)
	for cz in range(po.y + 7, po.y + 18):
		for cx in range(po.x - 8, po.x + 14):
			if not tm.in_bounds(cx, cz):
				continue
			if plaza_r.has_point(Vector2i(cx, cz)):
				continue
			if absi(cx - player_cell.x) <= 2 and absi(cz - player_cell.y) <= 2:
				continue
			var ok_2x2 := true
			for dz in range(2):
				for dx in range(2):
					var tx := cx + dx
					var tz := cz + dz
					if not tm.in_bounds(tx, tz) or tm.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS or tm.get_height(tx, tz) != 1 or not tm.get_any_placement_at(tx, tz).is_empty():
						ok_2x2 = false; break
				if not ok_2x2:
					break
			if ok_2x2:
				var far_ok := true
				for ex in out:
					if absi(ex.x - cx) < 3 and absi(ex.y - cz) < 3:
						far_ok = false; break
				if far_ok:
					out.append(Vector2i(cx, cz))
					if out.size() >= count:
						return out
	return out


func _parse_xy(raw: String) -> Vector2i:
	var sp := raw.split(",")
	if sp.size() == 2:
		return Vector2i(int(sp[0]), int(sp[1]))
	return Vector2i(-1, -1)


func _init() -> void:
	call_deferred("_boot")


func _boot() -> void:
	var save_root := ""
	var ready_file := ""
	var port := 19788
	var seed_demo := false
	var off_event_mode := false
	var check_fl := Vector2i(-1, -1)
	var check_cr := Vector2i(-1, -1)
	var token := "m8_ai_demo_uchi_token_2026"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--save-root="): save_root = a.substr("--save-root=".length())
		elif a.begins_with("--ready-file="): ready_file = a.substr("--ready-file=".length())
		elif a.begins_with("--stop-file="): stop_file = a.substr("--stop-file=".length())
		elif a.begins_with("--port="): port = int(a.substr("--port=".length()))
		elif a == "--seed-demo": seed_demo = true
		elif a == "--off-event": off_event_mode = true
		elif a.begins_with("--check-flower="): check_fl = _parse_xy(a.substr("--check-flower=".length()))
		elif a.begins_with("--check-crop="): check_cr = _parse_xy(a.substr("--check-crop=".length()))

	var tz_probe := IsleClockScript.new()
	tz_probe.initialize_fresh("north")
	var tz_o: int = tz_probe.timezone_offset_sec
	# Active: Sun 2026-08-02 20:15 (Fireworks Show); Off-event: Mon 2026-08-03 00:15 (after Fireworks ended, same game day!)
	var target_utc := _unix_local(2026, 8, 3, 0, 15, tz_o) if off_event_mode else _unix_local(2026, 8, 2, 20, 15, tz_o)

	var cat := ValleyCatalog.new()
	cat.load_all()
	kernel = IsleKernelScript.new()
	root.add_child(kernel)
	var b_args := PackedStringArray([
		"--isle", "--isle-slot=ai_demo_m8", "--isle-seed=20260802", "--isle-skip-onboarding",
		"--resident-port=%d" % port, "--isle-sim-utc=%d" % target_utc,
	])
	var b_res := kernel.boot(null, b_args, save_root)
	kernel.ugc_registry.catalog = cat
	kernel.resident_gateway.issue_credential("starter_uchi", token)
	var cur_dk := kernel.clock.get_current_day_key()

	var place_cell := Vector2i(-1, -1)
	var fl_cell := check_fl
	var cr_cell := check_cr
	if seed_demo:
		var spots := _find_open_cells(kernel.tile_map, 3, kernel.get_player_cell())
		if spots.size() >= 3:
			place_cell = spots[0]
			fl_cell = spots[1]
			cr_cell = spots[2]
			kernel.session.commit_op("system", "demo_seed_flora", func() -> Dictionary:
				kernel.flora_genetics.plant_flower_from_item("seed_rose_red", fl_cell, kernel.tile_map, kernel.db, cur_dk)
				kernel.farming.plant_crop_at("start_pumpkin", cr_cell, kernel.tile_map, kernel.db, 500, cur_dk)
				return {"ok": true}
			)

	var pocket_ids: Array[String] = []
	for sd in kernel.pockets.slots:
		if sd is Dictionary and not (sd as Dictionary).is_empty():
			pocket_ids.append(String((sd as Dictionary).get("id", "")))
	var placed_ugc_ids: Array[String] = []
	for pv in kernel.tile_map.placements.values():
		var pd := pv as Dictionary
		var iid := String(pd.get("item_id", ""))
		if iid.begins_with("ugc_"):
			placed_ugc_ids.append(iid)

	var fl_rec: Dictionary = kernel.tile_map.get_any_placement_at(fl_cell.x, fl_cell.y) if fl_cell.x >= 0 else {}
	var cr_rec: Dictionary = kernel.tile_map.get_any_placement_at(cr_cell.x, cr_cell.y) if cr_cell.x >= 0 else {}
	var fl_md: Dictionary = (fl_rec.get("meta", {}) as Dictionary) if (fl_rec.get("meta") is Dictionary) else {}
	var cr_md: Dictionary = (cr_rec.get("meta", {}) as Dictionary) if (cr_rec.get("meta") is Dictionary) else {}

	var info := {
		"boot_ok": bool(b_res.get("ok", false)),
		"read_only": kernel.session.read_only,
		"port": int(kernel.resident_gateway.active_port),
		"token": token,
		"place_cell": [place_cell.x, place_cell.y],
		"flower_cell": [fl_cell.x, fl_cell.y],
		"crop_cell": [cr_cell.x, cr_cell.y],
		"flower_kind": String(fl_rec.get("kind", "")),
		"flower_watered": bool(fl_md.get("watered_today", false)),
		"flower_waterers": fl_md.get("waterers", []) as Array if (fl_md.get("waterers") is Array) else [],
		"crop_kind": String(cr_rec.get("kind", "")),
		"crop_watered": bool(cr_md.get("watered_today", false)),
		"ugc_defs": kernel.ugc_registry.defs.keys(),
		"pocket_ids": pocket_ids,
		"placed_ugc_ids": placed_ugc_ids,
	}
	var f := FileAccess.open(ready_file, FileAccess.WRITE)
	f.store_string(JSON.stringify(info))
	f.close()


func _process(_delta: float) -> bool:
	ticks += 1
	if not stop_file.is_empty() and FileAccess.file_exists(stop_file):
		if kernel != null and kernel.resident_gateway != null:
			kernel.resident_gateway.stop_listening()
		quit(0)
		return true
	if ticks > 18000:
		quit(1)
		return true
	return false
'''


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _wait_json(path: Path, proc: subprocess.Popen, timeout_s: float = 25.0) -> dict:
    t0 = time.monotonic()
    while time.monotonic() - t0 < timeout_s:
        if path.is_file() and path.stat().st_size > 2:
            return json.loads(path.read_text(encoding="utf-8"))
        if proc.poll() is not None:
            out = proc.stdout.read() if proc.stdout else ""
            raise RuntimeError(f"Godot harness exited early (rc={proc.returncode}):\n{out}")
        time.sleep(0.1)
    raise TimeoutError(f"Timed out waiting for {path}")


def main() -> int:
    godot_bin = os.environ.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot")
    tmp = Path(tempfile.mkdtemp(prefix="maivalley_m8_ai_demo_"))
    p1 = p2 = p3 = None
    try:
        harness = tmp / "demo_harness.gd"
        harness.write_text(HARNESS_GD, encoding="utf-8")
        save_dir = tmp / "saves"
        save_dir.mkdir()
        ready1, stop1 = tmp / "ready1.json", tmp / "stop1.flag"
        ready2, stop2 = tmp / "ready2.json", tmp / "stop2.flag"
        ready3, stop3 = tmp / "ready3.json", tmp / "stop3.flag"

        print("=== MaiValley AI-Native Resident Day-in-the-Life Live TCP Showcase (M8) ===")
        port1 = _free_port()
        p1 = subprocess.Popen(
            [godot_bin, "--headless", "--path", str(GODOT_DIR), "-s", str(harness), "--",
             f"--save-root={save_dir}", f"--ready-file={ready1}", f"--stop-file={stop1}", f"--port={port1}", "--seed-demo"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        info1 = _wait_json(ready1, p1)
        assert info1["boot_ok"] and not info1["read_only"], f"Phase 1 boot failed: {info1}"
        place_cell = info1["place_cell"]
        fl_cell = info1["flower_cell"]
        cr_cell = info1["crop_cell"]
        assert info1["flower_kind"] == "flower" and not info1["flower_watered"], f"Seeded flower invalid: {info1}"
        assert info1["crop_kind"] == "crop" and not info1["crop_watered"], f"Seeded crop invalid: {info1}"

        cli = MaiValleyResidentClient(host="127.0.0.1", port=int(info1["port"]), timeout=10.0)
        cli.connect()
        auth = cli.authenticate(str(info1["token"]), char_id="starter_uchi", lease_ttl_ms=30000)
        assert auth.get("ok"), f"Auth failed: {auth}"
        lid = str(auth["lease_id"])

        # Step 1: Observe active Fireworks Show & garden targets
        obs = cli.observe()
        isle_o = obs.get("isle", {})
        act_ev = isle_o.get("active_event", {})
        assert act_ev.get("active") is True and act_ev.get("id") == "fireworks_show" and act_ev.get("host_id") == "host_yanhuo", f"Expected live fireworks_show: {act_ev}"
        assert int(isle_o.get("unwatered_flowers_count", 0)) >= 1 and int(isle_o.get("unwatered_crops_count", 0)) >= 1, f"Missing unwatered flora: {isle_o}"
        print(f"[PASS] step1_observe_fireworks_and_garden event={act_ev['name']} host={act_ev['host_id']}")

        # Step 2: Create procedural 3D festival lantern UGC (dry_run -> commit -> idempotent replay)
        lantern_bp = {
            "default_seed": 208,
            "primitives": [
                {"kind": "cylinder", "size": [0.40, 0.16, 0.40], "pos": [0.0, 0.08, 0.0], "ramp": "wood_cedar"},
                {"kind": "cylinder", "size": [0.12, 0.72, 0.12], "pos": [0.0, 0.52, 0.0], "ramp": "wood_cedar"},
                {"kind": "chamfer_box", "size": [0.46, 0.36, 0.46], "pos": [0.0, 1.00, 0.0], "ramp": "fabric_cream"},
            ],
            "declarative_lights": [{"pos": [0.0, 0.96, 0.0], "color": "#FFB866", "energy": 0.45, "range": 3.0}],
        }
        dry = cli.create_ugc_item("仲夏花火木提灯", "floor", [2, 2], ["light"], lantern_bp, dry_run=True, request_id="demo_ugc_dry", lease_id=lid)
        assert dry.get("ok") and dry.get("dry_run") is True and len(str(dry.get("preview", {}).get("png_base64", ""))) > 20, f"Dry run failed: {dry}"
        com1 = cli.create_ugc_item("仲夏花火木提灯", "floor", [2, 2], ["light"], lantern_bp, dry_run=False, request_id="demo_ugc_1", lease_id=lid)
        assert com1.get("ok"), f"UGC commit #1 failed: {com1}"
        lantern_id = str(com1["item_id"])
        rep1 = cli.create_ugc_item("仲夏花火木提灯", "floor", [2, 2], ["light"], lantern_bp, dry_run=False, request_id="demo_ugc_1", lease_id=lid)
        assert rep1.get("ok") and rep1.get("replayed") is True and str(rep1["item_id"]) == lantern_id, f"Idempotent replay failed: {rep1}"
        print(f"[PASS] step2_create_ugc_lantern_and_replay item_id={lantern_id}")

        # Step 3: Place AI-crafted lantern onto the live island!
        pl_res = cli.place_item(lantern_id, int(place_cell[0]), int(place_cell[1]), request_id="demo_place_1", lease_id=lid)
        assert pl_res.get("ok"), f"place_item failed: {pl_res}"
        print(f"[PASS] step3_place_ugc_lantern_on_island cell={place_cell}")

        # Step 4: Water player's Mendelian Rose & M7 Pumpkin!
        wf_res = cli.water_flower(cx=int(fl_cell[0]), cz=int(fl_cell[1]), request_id="demo_wf_1", lease_id=lid)
        assert wf_res.get("ok") and wf_res.get("activity") == "water_flower", f"water_flower failed: {wf_res}"
        wc_res = cli.water_crop(cx=int(cr_cell[0]), cz=int(cr_cell[1]), request_id="demo_wc_1", lease_id=lid)
        assert wc_res.get("ok") and wc_res.get("activity") == "water_crop", f"water_crop failed: {wc_res}"
        print(f"[PASS] step4_water_flower_and_crop flower={fl_cell} crop={cr_cell}")

        # Step 5: Celebrate Fireworks Show + send warm festival chat!
        ce_res = cli.celebrate_event("sparkler", request_id="demo_celeb_1", lease_id=lid)
        assert ce_res.get("ok") and ce_res.get("event_id") == "fireworks_show" and ce_res.get("style") == "sparkler", f"celebrate_event failed: {ce_res}"
        ch_res = cli.chat_send("八月仲夏花火大会太美啦！我刚做好一盏仲夏花火木提灯摆在广场旁，还帮你浇了玫瑰和南瓜田～", request_id="demo_chat_1", lease_id=lid)
        assert ch_res.get("ok"), f"chat_send failed: {ch_res}"
        print("[PASS] step5_celebrate_fireworks_and_chat")

        # Step 6: Craft second UGC table & gift to player!
        table_bp = {
            "default_seed": 209,
            "primitives": [
                {"kind": "chamfer_box", "size": [0.92, 0.10, 0.72], "pos": [0.0, 0.54, 0.0], "ramp": "wood_oak"},
                {"kind": "box", "size": [0.10, 0.50, 0.10], "pos": [-0.36, 0.25, -0.26], "ramp": "wood_cedar"},
                {"kind": "box", "size": [0.10, 0.50, 0.10], "pos": [0.36, 0.25, -0.26], "ramp": "wood_cedar"},
                {"kind": "box", "size": [0.10, 0.50, 0.10], "pos": [-0.36, 0.25, 0.26], "ramp": "wood_cedar"},
                {"kind": "box", "size": [0.10, 0.50, 0.10], "pos": [0.36, 0.25, 0.26], "ramp": "wood_cedar"},
            ],
        }
        com2 = cli.create_ugc_item("秋夜南瓜小茶几", "floor", [2, 2], ["table"], table_bp, dry_run=False, request_id="demo_ugc_2", lease_id=lid)
        assert com2.get("ok"), f"UGC commit #2 failed: {com2}"
        table_id = str(com2["item_id"])
        gf_res = cli.gift_player(table_id, note="送你的花火大会纪念茶几！", request_id="demo_gift_1", lease_id=lid)
        assert gf_res.get("ok"), f"gift_player failed: {gf_res}"
        print(f"[PASS] step6_craft_and_gift_player_ugc item_id={table_id}")

        cli.release(lease_id=lid)
        cli.close()
        stop1.write_text("stop", encoding="utf-8")
        p1.wait(timeout=15)
        p1 = None

        # Step 7: Cold Reboot Persistence — Exact Flower & Crop Existence + Watered State + Receipt Conflict Proof!
        port2 = _free_port()
        p2 = subprocess.Popen(
            [godot_bin, "--headless", "--path", str(GODOT_DIR), "-s", str(harness), "--",
             f"--save-root={save_dir}", f"--ready-file={ready2}", f"--stop-file={stop2}", f"--port={port2}",
             f"--check-flower={fl_cell[0]},{fl_cell[1]}", f"--check-crop={cr_cell[0]},{cr_cell[1]}"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        info2 = _wait_json(ready2, p2)
        assert info2["boot_ok"] and not info2["read_only"], f"Phase 2 cold boot failed: {info2}"
        assert lantern_id in info2["placed_ugc_ids"], f"Placed UGC lantern missing after cold reboot: {info2}"
        assert table_id in info2["pocket_ids"], f"Gifted UGC table missing from player pockets after cold reboot: {info2}"
        assert info2["flower_kind"] == "flower" and info2["flower_watered"] is True and "starter_uchi" in info2["flower_waterers"], f"Watered flower cell did not persist: {info2}"
        assert info2["crop_kind"] == "crop" and info2["crop_watered"] is True, f"Watered crop cell did not persist: {info2}"

        c2 = MaiValleyResidentClient(host="127.0.0.1", port=int(info2["port"]), timeout=10.0)
        c2.connect()
        a2 = c2.authenticate(str(info2["token"]), char_id="starter_uchi", lease_ttl_ms=30000)
        assert a2.get("ok"), f"Phase 2 auth failed: {a2}"
        lid2 = str(a2["lease_id"])
        obs2 = c2.observe().get("isle", {})
        assert int(obs2.get("unwatered_crops_count", 1)) == 0, f"Watered crop count mismatch: {obs2}"
        conf = c2.celebrate_event("dance", request_id="demo_celeb_1", lease_id=lid2)
        assert (not conf.get("ok")) and conf.get("reason") == "request_id_conflict", f"Expected request_id_conflict on tampered celebrate_event: {conf}"
        rep_ce = c2.celebrate_event("sparkler", request_id="demo_celeb_1", lease_id=lid2)
        assert rep_ce.get("ok") and rep_ce.get("replayed") is True, f"Original celebrate_event replay failed: {rep_ce}"
        c2.release(lease_id=lid2)
        c2.close()
        stop2.write_text("stop", encoding="utf-8")
        p2.wait(timeout=15)
        p2 = None
        print("[PASS] step7_cold_reboot_exact_flora_and_receipt_integrity")

        # Step 8: Post-Event Cold Reboot — Client-Only Receipt Still Replays Cleanly & New Off-Event Celebrate Strictly Rejected!
        port3 = _free_port()
        p3 = subprocess.Popen(
            [godot_bin, "--headless", "--path", str(GODOT_DIR), "-s", str(harness), "--",
             f"--save-root={save_dir}", f"--ready-file={ready3}", f"--stop-file={stop3}", f"--port={port3}", "--off-event"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        info3 = _wait_json(ready3, p3)
        assert info3["boot_ok"] and not info3["read_only"], f"Phase 3 off-event boot failed: {info3}"
        c3 = MaiValleyResidentClient(host="127.0.0.1", port=int(info3["port"]), timeout=10.0)
        c3.connect()
        a3 = c3.authenticate(str(info3["token"]), char_id="starter_uchi", lease_ttl_ms=30000)
        assert a3.get("ok"), f"Phase 3 auth failed: {a3}"
        lid3 = str(a3["lease_id"])
        obs3 = c3.observe().get("isle", {})
        assert obs3.get("active_event", {}).get("active") is False, f"Expected inactive event at 23:15: {obs3}"
        rep_post = c3.celebrate_event("sparkler", request_id="demo_celeb_1", lease_id=lid3)
        assert rep_post.get("ok") and rep_post.get("replayed") is True, f"Post-event idempotent replay must succeed via client-only hash: {rep_post}"
        off_rej = c3.celebrate_event("cheer", request_id="demo_celeb_off_1", lease_id=lid3)
        assert (not off_rej.get("ok")) and off_rej.get("reason") == "no_active_event", f"Off-event celebrate_event must fail with no_active_event: {off_rej}"
        c3.release(lease_id=lid3)
        c3.close()
        stop3.write_text("stop", encoding="utf-8")
        p3.wait(timeout=15)
        p3 = None
        print("[PASS] step8_post_event_replay_and_off_event_rejection")

        print("\n=== DEMO AI RESIDENT LIFE (M8): 8/8 PASS ===")
        return 0
    finally:
        for proc in (p1, p2, p3):
            if proc is not None and proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
