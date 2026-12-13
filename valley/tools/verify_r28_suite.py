#!/usr/bin/env python3
"""Mai Valley v3 · P3+P4 Full Verification Suite:
P3: Auto-Compound Collider Decomposition (pass-through custom arch + L-desk nook walkability)
    & Multi-Height surface_planes Stacking (asset.list_surface_planes / asset.place_on_surface).
P4: 4 Distinct Silhouette-Level Market Stalls (florist/bakery/pottery/mixed), plank_grooves relief,
    & L/T-Wing + Exterior-Stair + Recessed-Porch Parametric Outdoor Buildings (57 ACP RPC methods).
"""

from __future__ import annotations

import json
import os
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "godot"
GODOT_BIN = Path(os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4") or ("/Applications/Godot.app/Contents/MacOS/Godot" if Path("/Applications/Godot.app/Contents/MacOS/Godot").is_file() else "godot"))
sys.path.insert(0, str(ROOT / "tools"))

from mai_valley_acp_sdk import MaiValleyClient  # noqa: E402


def _pick_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def run_r28_live_rpc_suite() -> dict:
    port = _pick_free_port()
    env = dict(os.environ)
    env["MAI_VALLEY_RPC_PORT"] = str(port)
    proc = subprocess.Popen(
        [str(GODOT_BIN), "--headless", "--path", str(GODOT_DIR)],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        mv = MaiValleyClient(port=port, timeout=12.0)
        mv.connect(retries=50, retry_delay=0.2)
        with mv:
            ping = mv.ping()
            project = (GODOT_DIR / "project.godot").read_text(encoding="utf-8")
            version = next(json.loads(line.split("=", 1)[1]) for line in project.splitlines()
                           if line.startswith("config/version="))
            assert ping["pong"] is True and ping["engine"] == f"Mai Valley v3 ({version})", f"Bad ping: {ping}"

            desc = mv.describe()
            methods = desc.get("methods", [])
            assert len(methods) >= 57, f"Expected >=57 RPC methods, got {len(methods)}"
            assert set(MaiValleyClient.ALL_METHODS) == set(methods), (
                f"SDK method mismatch: {set(MaiValleyClient.ALL_METHODS) ^ set(methods)}"
            )

            # ------------------------------------------------------------------
            # 1. P3 Auto-Compound Collider Test: Custom Arch Gate & Custom L-Desk
            # ------------------------------------------------------------------
            mv.scene_switch(2)  # 03 书房卧室 (spacious indoor floor around center)
            # Clear central floor area or use clean coordinates; let's check arch gate at (0.0, 0.0, 1.2)
            arch_gate_bp = {
                "id": "agent_auto_arch_gate_r28",
                "label": "Agent·无手写碰撞自动穿行石拱门",
                "category": "ugc_procedural",
                "archetype": "ugc_primitive_assembly",
                "mount": "ground",
                "pixel_guard": True,
                "params": {"span_m": 2.40},
                "primitives": [
                    {"kind": "chamfer_box", "size": [0.36, 2.05, 0.42], "pos": ["-$span_m * 0.5 + 0.18", 1.025, 0.0], "ramp": "stone_warm"},
                    {"kind": "chamfer_box", "size": [0.36, 2.05, 0.42], "pos": [" $span_m * 0.5 - 0.18", 1.025, 0.0], "ramp": "stone_warm"},
                    {
                        "kind": "arch",
                        "span": "$span_m",
                        "rise": 0.72,
                        "depth": 0.44,
                        "radial_t": 0.20,
                        "pos": [0.0, 2.02, 0.0],
                        "keystone": True,
                        "keystone_ramp": "brass_gold",
                        "ramp": "stone_warm",
                    },
                ],
            }
            reg_arch = mv.blueprint_register(arch_gate_bp, persist=False)
            assert reg_arch["ok"] is True

            sp_arch = mv.asset_spawn("agent_auto_arch_gate_r28", pos=[0.0, 0.0, 0.8], rot_y=0.0)
            assert sp_arch["ok"] is True
            arch_uid = sp_arch["inst_uid"]
            mv.nav_rebake()

            snap_in = mv.world_get_snapshot()
            arch_rec = next(a for a in snap_in["assets"] if a["inst_uid"] == arch_uid)
            assert arch_rec["collider"]["mode"] == "compound", f"Expected auto-compound collider: {arch_rec['collider']}"
            assert arch_rec["collider"]["shape_count"] >= 4

            # LOS ray through open center of arch at waist height y=1.05 must be unblocked!
            los_center = mv.call(
                "world.query_spatial",
                {"op": "los_check", "from": [0.0, 1.05, -0.4], "to": [0.0, 1.05, 2.0]},
            )
            assert los_center.get("clear") is True or los_center.get("blocked") is False, f"Arch center blocked! {los_center}"

            # LOS ray hitting the left pillar at x=-1.02, y=1.05 must be blocked!
            los_pillar = mv.call(
                "world.query_spatial",
                {"op": "los_check", "from": [-1.02, 1.05, -0.4], "to": [-1.02, 1.05, 2.0]},
            )
            assert los_pillar.get("blocked") is True or los_pillar.get("clear") is False, f"Arch pillar did not block! {los_pillar}"

            # A* path through the arch doorway must go straight through (length <= 3.0m, partial == False)!
            path_arch = mv.call(
                "nav.find_path",
                {"from": [0.0, 0.0, -0.35], "to": [0.0, 0.0, 1.95], "smooth": True},
            )
            assert path_arch.get("ok") is True and not path_arch.get("partial", False), f"Nav path failed: {path_arch}"
            assert float(path_arch["length_m"]) < 2.85, f"Path detoured around arch instead of passing through! {path_arch}"
            mv.asset_remove(arch_uid)

            # Custom L-shaped desk with plank_grooves & zero manual collider_boxes
            l_desk_bp = {
                "id": "agent_l_desk_grooved_r28",
                "label": "Agent·木纹拼缝L型转角书桌",
                "category": "kitchen_study",
                "archetype": "ugc_primitive_assembly",
                "mount": "ground",
                "is_surface_host": True,
                "pixel_guard": True,
                "primitives": [
                    {
                        "kind": "chamfer_box",
                        "size": [1.80, 0.76, 0.58],
                        "pos": [0.0, 0.38, -0.56],
                        "ramp": "wood_oak",
                        "plank_grooves": {"count": 5, "face": "+y", "axis": "x", "ramp": "wood_dark"},
                    },
                    {
                        "kind": "chamfer_box",
                        "size": [0.58, 0.76, 1.12],
                        "pos": [-0.61, 0.38, 0.29],
                        "ramp": "wood_oak",
                        "plank_grooves": {"count": 4, "face": "+y", "axis": "z", "ramp": "wood_dark"},
                    },
                ],
            }
            assert mv.blueprint_register(l_desk_bp)["ok"] is True
            sp_ldesk = mv.asset_spawn("agent_l_desk_grooved_r28", pos=[0.0, 0.0, 0.8])
            ldesk_uid = sp_ldesk["inst_uid"]
            mv.nav_rebake()

            # Inner L-nook at (+0.32, y=0.5, z=1.15) is inside the outer AABB [-0.9..+0.9, -0.85..+0.85+0.8]
            # With auto-compound colliders, a ray inside the open L-nook must be clear!
            los_nook = mv.call(
                "world.query_spatial",
                {"op": "los_check", "from": [0.35, 0.45, 0.85], "to": [0.35, 0.45, 1.55]},
            )
            assert los_nook.get("clear") is True or los_nook.get("blocked") is False, f"L-desk inner nook blocked by AABB! {los_nook}"
            mv.asset_remove(ldesk_uid)

            # ------------------------------------------------------------------
            # 2. P3 Multi-Height surface_planes Stacking Test
            # ------------------------------------------------------------------
            sp_alcove = mv.asset_spawn(
                "ugc_arched_curio_alcove",
                pos=[0.0, 0.0, 0.6],
                ugc_params={"width_m": 2.25, "tiers": 4},
            )
            alcove_uid = sp_alcove["inst_uid"]
            planes_res = mv.asset_list_surface_planes(alcove_uid)
            assert planes_res["ok"] is True and planes_res["count"] >= 4, f"Expected >=4 shelf planes: {planes_res}"
            ys = [p["world_y"] for p in planes_res["surface_planes"]]
            assert ys == sorted(ys) and (ys[-1] - ys[0]) > 1.0, f"Invalid plane heights: {ys}"

            p_low = mv.asset_place_on_surface(alcove_uid, "ugc_ceramic_tea_service", plane_index=0)
            p_mid = mv.asset_place_on_surface(alcove_uid, "ugc_ceramic_tea_service", plane_index=2)
            assert p_low["ok"] is True and p_mid["ok"] is True
            assert (p_mid["world_pos"][1] - p_low["world_pos"][1]) > 0.60, (
                f"Props did not land on distinct shelf tiers: low={p_low['world_pos']}, mid={p_mid['world_pos']}"
            )
            assert mv.editor_undo()["ok"] is True

            # ------------------------------------------------------------------
            # 3. P4 Silhouette-Level Differentiation Across 4 Market Stall Modes
            # ------------------------------------------------------------------
            stall_heights = {}
            stall_tris = {}
            stall_asciis = set()
            for gm in ["florist", "bakery", "pottery", "mixed"]:
                pv = mv.blueprint_preview_thumbnail(
                    block_id="ugc_market_stall",
                    ugc_seed=307,
                    ugc_params={"width_m": 2.60, "goods_mode": gm},
                )
                assert pv["ok"] is True and pv["pure_black_px"] == 0 and pv["solid_px"] > 120
                stall_heights[gm] = round(float(pv["aabb"]["size"][1]), 3)
                stall_tris[gm] = int(pv["triangle_count"])
                stall_asciis.add("\n".join(pv["ascii_16x16"]))

            assert len(stall_asciis) == 4, "Expected all 4 market stall modes to produce distinct 16x16 silhouettes!"
            assert len(set(stall_tris.values())) == 4, f"Expected distinct geometry across 4 modes: {stall_tris}"
            assert stall_heights["bakery"] > stall_heights["florist"] + 0.5, (
                f"Bakery chimney should rise significantly above florist trellis: {stall_heights}"
            )

            # ------------------------------------------------------------------
            # 4. P4 L/T-Wing + Exterior-Stair + Recessed-Porch Parametric Buildings
            # ------------------------------------------------------------------
            mv.scene_switch(9)  # index 9 -> 10_outdoor_ugc_creator_fair.json
            snap_10 = mv.world_get_snapshot()
            guild = next(b for b in snap_10["buildings"] if b["id"] == "bldg_harbor_guildhall")
            assert guild.get("wing_mode") == "left_l" and guild.get("has_exterior_stair") is True
            assert snap_10["nav_graph"]["climb_edges"] > 0

            mv.nav_rebake()
            for x in (-0.09, -0.20, 0.05):
                start, goal = [x, 1.32, -6.25], [x, 4.586, -9.70]
                route = mv.nav_find_path(start, goal)
                direct = mv.call("nav.find_path", {"from": start, "to": goal})
                assert route["ok"] and not route["partial"] and route["length_m"] > 4, route
                assert route["waypoints"] == direct["waypoints"] and route["length_m"] == direct["length_m"]
                assert all(abs(a - b) < 0.1 for a, b in zip(route["waypoints"][-1], goal)), route
                print("SDK = RPC", start, route["length_m"], route["waypoints"][-1])
            for bad in ({"start": start, "goal": goal}, {"from": start}, {"from": start, "to": [0, 1]},
                        {"from": [0, "x", 0], "to": goal}):
                error = mv.call("nav.find_path", bad)
                assert not error["ok"] and error["reason"] == "invalid_endpoint", error

            upd_kiosk = mv.building_update_spec(
                "bldg_stamped_tea_kiosk",
                {"wing_mode": "right_l", "has_exterior_stair": True, "recessed_porch": True},
                record_undo=True,
            )
            assert upd_kiosk["ok"] is True and upd_kiosk["building"]["wing_mode"] == "right_l"

            undo_b = mv.editor_undo()
            assert undo_b["ok"] is True and undo_b["op"] == "arch_spec"
            redo_b = mv.editor_redo()
            assert redo_b["ok"] is True and redo_b["op"] == "arch_spec"

            return {
                "rpc_methods": len(methods),
                "arch_collider": arch_rec["collider"],
                "arch_through_path_m": round(float(path_arch["length_m"]), 3),
                "alcove_shelf_ys": ys,
                "stall_heights_m": stall_heights,
                "stall_triangles": stall_tris,
                "fair_climb_edges": snap_10["nav_graph"]["climb_edges"],
            }
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


def main() -> None:
    t0 = time.monotonic()
    print("[r28] Running P3+P4 live 57-method RPC, auto-compound collider, multi-shelf stacking, 4-silhouette stalls & L-wing architecture verification...")
    report = run_r28_live_rpc_suite()
    print("  ->", json.dumps(report, ensure_ascii=False))
    print(f"[R28_VERIFY_PASS] All P3+P4 checks passed in {round(time.monotonic() - t0, 2)}s!")


if __name__ == "__main__":
    main()
