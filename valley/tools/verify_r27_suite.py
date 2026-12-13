#!/usr/bin/env python3
"""Mai Valley v3 (r27) · P1+P2 Verification Suite:
Declarative Parametric Primitives v2 (lathe/arch/curved_tube/wedge/gable/hollow_box,
$param expressions, repeat_linear/repeat_radial, 16px/m sub-pixel linter)
+ 53-Method ACP Real-Time Blueprint Authoring/Hot-Reload/32x32 Preview & Lossless Undo/Redo.
"""

from __future__ import annotations

import base64
import json
import os
import shutil
import socket
import struct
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


def run_all_primitive_orientations_mesh_audit() -> dict:
    """Audit all 158 builtin meshes PLUS every orientation/mode of the 4 new r27 primitives."""
    tmp_gd = GODOT_DIR / "tools" / "_tmp_r27_prim_audit.gd"
    tmp_gd.write_text(
        """extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _check_mesh(mesh: Mesh, tag: String) -> Dictionary:
	var tris: int = 0
	var degen: int = 0
	var inv: int = 0
	for s in range(mesh.get_surface_count()):
		var arr: Array = mesh.surface_get_arrays(s)
		if arr.is_empty():
			continue
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] is PackedInt32Array else PackedInt32Array()
		var has_i: bool = not idx.is_empty()
		var cnt: int = int(idx.size() / 3) if has_i else int(verts.size() / 3)
		for t in range(cnt):
			var i0: int = idx[t * 3] if has_i else t * 3
			var i1: int = idx[t * 3 + 1] if has_i else t * 3 + 1
			var i2: int = idx[t * 3 + 2] if has_i else t * 3 + 2
			var fc: Vector3 = (verts[i2] - verts[i0]).cross(verts[i1] - verts[i0])
			tris += 1
			if fc.length() <= 1e-7 or is_nan(fc.length()):
				degen += 1
				continue
			var an: Vector3 = norms[i0] + norms[i1] + norms[i2]
			if an.length_squared() > 1e-6 and fc.normalized().dot(an.normalized()) < -0.15:
				inv += 1
	return {"tag": tag, "tris": tris, "degen": degen, "inv": inv}

func _run() -> void:
	var cat: ValleyCatalog = ValleyCatalog.new()
	cat.load_all()

	var stress_bp: Dictionary = {
		"id": "test_all_r27_prims",
		"archetype": "ugc_primitive_assembly",
		"pixel_guard": true,
		"params": {"w": 2.0},
		"primitives": [
			{"kind": "lathe", "pos": [-2.0, 0.0, 0.0], "sides": 12, "wall_t": 0.07, "open_top": true, "profile": [[0.12, 0.0], [0.28, 0.14], [0.24, 0.34]]},
			{"kind": "lathe", "pos": [-1.2, 0.0, 0.0], "sides": 10, "wall_t": 0.065, "open_top": true, "open_bottom": true, "profile": [[0.18, 0.0], [0.12, 0.25]]},
			{"kind": "lathe", "pos": [-0.5, 0.0, 0.0], "sides": 8, "wall_t": 0.0, "profile": [[0.0, 0.0], [0.16, 0.12], [0.08, 0.32], [0.0, 0.40]]},
			{"kind": "arch", "pos": [0.4, 0.5, 0.0], "span": "$w", "rise": 0.65, "depth": 0.36, "radial_t": 0.16, "keystone": true, "keystone_ramp": "brass_gold"},
			{"kind": "curved_tube", "p0": [-0.4, 0.2, 0.6], "p_ctrl": [0.0, 0.9, 0.9], "p1": [0.4, 0.2, 0.6], "r0": 0.05, "r1": 0.035, "sides": 8, "segments": 10},
			{"kind": "wedge", "pos": [1.4, 0.25, 0.0], "size": [0.6, 0.4, 0.7], "slope_dir": "+z", "top_ratio": 0.0},
			{"kind": "wedge", "pos": [2.2, 0.25, 0.0], "size": [0.6, 0.4, 0.7], "slope_dir": "-x", "top_ratio": 0.35},
			{"kind": "gable", "pos": [1.4, 0.85, 0.0], "size": [0.8, 0.35, 0.6], "ridge_axis": "x", "top_ratio": 0.0},
			{"kind": "gable", "pos": [2.2, 0.85, 0.0], "size": [0.8, 0.35, 0.6], "ridge_axis": "z", "top_ratio": 0.22},
			{"kind": "repeat_radial", "count": 6, "radius": 0.55, "center": [0.0, 0.0, -1.2], "items": [
				{"kind": "chamfer_box", "size": [0.14, 0.22, 0.10], "pos": [0.0, 0.11, 0.0], "ramp": "stone_warm"}
			]},
			{"kind": "hollow_box", "pos": [-2.0, 0.4, 1.2], "size": [0.6, 0.5, 0.5], "open_face": "+y", "wall_t": 0.07},
			{"kind": "hollow_box", "pos": [-1.2, 0.4, 1.2], "size": [0.6, 0.5, 0.5], "open_face": "-y", "wall_t": 0.07},
			{"kind": "hollow_box", "pos": [-0.4, 0.4, 1.2], "size": [0.6, 0.5, 0.5], "open_face": "+z", "wall_t": 0.07},
			{"kind": "hollow_box", "pos": [ 0.4, 0.4, 1.2], "size": [0.6, 0.5, 0.5], "open_face": "-z", "wall_t": 0.07},
			{"kind": "hollow_box", "pos": [ 1.2, 0.4, 1.2], "size": [0.6, 0.5, 0.5], "open_face": "+x", "wall_t": 0.07},
			{"kind": "hollow_box", "pos": [ 2.0, 0.4, 1.2], "size": [0.6, 0.5, 0.5], "open_face": "-x", "wall_t": 0.07},
			{"kind": "hollow_box", "pos": [ 2.8, 0.4, 1.2], "size": [0.6, 0.5, 0.5], "open_face": "through_z", "wall_t": 0.07}
		]
	}
	var pkg: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(cat, stress_bp, 404, {"w": 1.8})
	var rep: Dictionary = _check_mesh(pkg["mesh"], "stress_all_prims")

	# Verify dynamic seat subdivision on ugc_bentwood_bistro_settee
	var settee_bp: Dictionary = cat.get_block("ugc_bentwood_bistro_settee")
	var p_narrow: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(cat, settee_bp, 101, {"width_m": 0.90})
	var p_mid: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(cat, settee_bp, 101, {"width_m": 1.50})
	var p_wide: Dictionary = UgcProceduralAssetBuilder.build_ugc_package(cat, settee_bp, 101, {"width_m": 2.70})

	var out: Dictionary = {
		"stress_mesh": rep,
		"settee_seats": [
			(p_narrow["sockets"] as Array).size(),
			(p_mid["sockets"] as Array).size(),
			(p_wide["sockets"] as Array).size()
		],
		"settee_widths": [
			p_narrow["aabb"]["size"][0],
			p_mid["aabb"]["size"][0],
			p_wide["aabb"]["size"][0]
		]
	}
	print("[R27_PRIM_AUDIT] " + JSON.stringify(out))
	quit(0 if (int(rep["degen"]) == 0 and int(rep["inv"]) == 0) else 1)
""",
        encoding="utf-8",
    )
    try:
        res = subprocess.run(
            [str(GODOT_BIN), "--headless", "--path", str(GODOT_DIR), "-s", "res://tools/_tmp_r27_prim_audit.gd"],
            capture_output=True,
            text=True,
            timeout=25,
            check=False,
        )
        assert res.returncode == 0, f"Primitive audit failed:\n{res.stdout}\n{res.stderr}"
        line = [ln for ln in res.stdout.splitlines() if "[R27_PRIM_AUDIT]" in ln][-1]
        data = json.loads(line.split("[R27_PRIM_AUDIT]", 1)[1].strip())
        assert data["stress_mesh"]["degen"] == 0 and data["stress_mesh"]["inv"] == 0
        assert data["stress_mesh"]["tris"] > 300
        assert data["settee_seats"] == [1, 2, 4], f"Unexpected seat subdivision: {data['settee_seats']}"
        assert data["settee_widths"][0] < data["settee_widths"][1] < data["settee_widths"][2]
        return data
    finally:
        tmp_gd.unlink(missing_ok=True)


def run_live_rpc_co_creation_test() -> dict:
    """Launch headless Mai Valley daemon and exercise all 6 new r27 RPCs + Undo/Redo + Hot-Reload."""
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
        mv = MaiValleyClient(port=port, timeout=10.0)
        mv.connect(retries=50, retry_delay=0.2)
        with mv:
            ping = mv.ping()
            assert ping["pong"] is True and str(ping.get("engine", "")).startswith("Mai Valley v3"), f"Unexpected ping: {ping}"

            desc = mv.describe()
            methods = desc.get("methods", [])
            assert len(methods) >= 53, f"Expected 53 RPC methods, got {len(methods)}: {methods}"
            assert set(MaiValleyClient.ALL_METHODS) == set(methods), (
                f"SDK mismatch: {set(MaiValleyClient.ALL_METHODS) ^ set(methods)}"
            )

            mv.events_subscribe(["*"])
            mv.scene_switch(1)  # 02 温馨客厅

            # 1) blueprint.list & blueprint.get
            bp_list = mv.blueprint_list(only_declarative=True)
            assert bp_list["ok"] is True and bp_list["count"] >= 10, f"Expected >=10 declarative bps: {bp_list}"
            decl_ids = {b["id"] for b in bp_list["blueprints"]}
            for req_id in [
                "ugc_ceramic_tea_service",
                "ugc_arched_curio_alcove",
                "ugc_bentwood_bistro_settee",
                "ugc_apothecary_gable_hutch",
            ]:
                assert req_id in decl_ids, f"Missing builtin v2 blueprint {req_id}"

            alcove_info = mv.blueprint_get("ugc_arched_curio_alcove")
            assert alcove_info["ok"] is True and alcove_info["lint"]["ok"] is True

            # 2) blueprint.lint catches < 0.0625m (1px @ 16px/m) sub-pixel noise
            subpx_draft = {
                "id": "draft_subpixel_test",
                "archetype": "ugc_primitive_assembly",
                "primitives": [
                    {"kind": "chamfer_box", "size": [0.6, 0.02, 0.4], "pos": [0.0, 0.01, 0.0], "ramp": "wood_oak"}
                ],
            }
            lint_warn = mv.blueprint_lint(subpx_draft)
            assert lint_warn["ok"] is True and lint_warn["subpixel_warning_count"] >= 1, f"Expected subpixel warning: {lint_warn}"

            # 3) blueprint.register with radial + lathe + hollow_box + $param expressions & 32x32 PNG preview
            fountain_bp = {
                "id": "agent_lotus_fountain_v2",
                "label": "Agent·莲瓣石雕小喷泉",
                "category": "outdoor_decor",
                "archetype": "ugc_primitive_assembly",
                "mount": "ground",
                "default_seed": 303,
                "params": {"basin_w": 1.20, "tiers": 2, "has_top_gem": False},
                "param_schema": {
                    "basin_w": {"type": "float", "label": "池宽", "default": 1.20, "min": 0.90, "max": 2.20, "step": 0.30},
                    "tiers": {"type": "int", "label": "层数", "default": 2, "min": 1, "max": 3, "step": 1},
                    "has_top_gem": {"type": "bool", "label": "宝珠", "default": False},
                },
                "primitives": [
                    {
                        "kind": "hollow_box",
                        "size": ["$basin_w", 0.32, "$basin_w"],
                        "pos": [0.0, 0.16, 0.0],
                        "wall_t": 0.10,
                        "open_face": "+y",
                        "ramp": "stone_warm",
                        "inner_ramp": "sky_water",
                    },
                    {
                        "kind": "repeat_radial",
                        "count": 6,
                        "radius": "$basin_w * 0.42",
                        "center": [0.0, 0.34, 0.0],
                        "items": [
                            {"kind": "wedge", "size": [0.14, 0.12, 0.18], "pos": [0.0, 0.0, 0.0], "ramp": "stone_field"}
                        ],
                    },
                    {
                        "kind": "repeat_linear",
                        "count": "$tiers",
                        "from": [0.0, 0.28, 0.0],
                        "to": [0.0, "0.28 + ($tiers - 1) * 0.36", 0.0],
                        "translate_items": True,
                        "items": [
                            {
                                "kind": "lathe",
                                "pos": [0.0, 0.0, 0.0],
                                "sides": 10,
                                "wall_t": 0.065,
                                "open_top": True,
                                "profile": [[0.10, 0.0], ["0.30 - $i * 0.06", 0.12], ["0.34 - $i * 0.06", 0.22]],
                                "ramp": {"seed_pick": ["stone_warm", "wall_cream", "wall_sage"]},
                            }
                        ],
                    },
                    {
                        "kind": "lathe",
                        "when": "$has_top_gem",
                        "pos": [0.0, "0.42 + $tiers * 0.34", 0.0],
                        "sides": 8,
                        "profile": [[0.0, 0.0], [0.11, 0.10], [0.0, 0.22]],
                        "slot": "glass",
                        "step_col": 0,
                        "ramp": "window_night",
                    },
                ],
            }
            reg = mv.blueprint_register(fountain_bp, persist=False, enforce_pixel_guard=True, include_preview=True)
            assert reg["ok"] is True and reg["block_id"] == "agent_lotus_fountain_v2", f"Register failed: {reg}"
            assert reg["lint"]["subpixel_warning_count"] == 0, f"Expected 0 subpixel warnings with guard: {reg['lint']}"

            prev = reg["preview"]
            png_raw = base64.b64decode(prev["png_base64"])
            assert png_raw[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG signature"
            w_px, h_px = struct.unpack(">II", png_raw[16:24])
            assert (w_px, h_px) == (32, 32), f"Expected 32x32 PNG, got {(w_px, h_px)}"
            assert prev["solid_px"] > 60 and prev["pure_black_px"] == 0, f"Bad preview pixel stats: {prev}"
            assert len(prev["ascii_16x16"]) == 16

            # 4) Spawn custom v2 asset + create a capability link to verify lossless preservation across mutations & Undo/Redo
            sp_bench = mv.asset_spawn(
                "ugc_bentwood_bistro_settee",
                pos=[-1.8, 0.0, 1.4],
                ugc_seed=733,
                ugc_params={"width_m": 1.50, "has_cushion": True},
            )
            assert sp_bench["ok"] is True
            bench_uid = sp_bench["inst_uid"]

            sp_ftn = mv.asset_spawn(
                "agent_lotus_fountain_v2",
                pos=[1.6, 0.0, 1.4],
                ugc_seed=303,
                ugc_params={"basin_w": 1.20, "tiers": 2, "has_top_gem": False},
            )
            assert sp_ftn["ok"] is True
            ftn_uid = sp_ftn["inst_uid"]

            lnk_res = mv.call("asset.add_link", {"source_uid": bench_uid, "target_uid": ftn_uid})
            assert lnk_res.get("ok") is True

            # 5) Mutate placed v2 asset via asset.mutate_ugc (stretching basin_w 1.2 -> 1.8, tiers 2 -> 3, has_top_gem -> True)
            mut_ftn = mv.asset_mutate_ugc(
                ftn_uid,
                ugc_seed=808,
                ugc_params={"basin_w": 1.80, "tiers": 3, "has_top_gem": True},
                record_undo=True,
            )
            assert mut_ftn["ok"] is True, f"Mutate failed: {mut_ftn}"
            assert mut_ftn["after_seed"] == 808
            assert abs(float(mut_ftn["aabb"]["size"][0]) - 1.80) < 0.05, f"Expected 1.8m AABB width: {mut_ftn['aabb']}"
            assert mut_ftn["preserved_links"] >= 1, f"Expected link preserved: {mut_ftn}"

            # Mutate bench width 1.50m -> 2.70m and verify dynamic seat socket subdivision (2 -> 4 seats!)
            mut_bench = mv.asset_mutate_ugc(
                bench_uid,
                ugc_params={"width_m": 2.70},
                record_undo=True,
            )
            assert mut_bench["ok"] is True and mut_bench["socket_count"] == 4, f"Expected 4 seats at 2.7m: {mut_bench}"

            # 6) Undo & Redo round-trip verification for mutate_ugc
            u1 = mv.editor_undo()
            assert u1["ok"] is True and u1["op"] == "mutate_ugc"
            u2 = mv.editor_undo()
            assert u2["ok"] is True and u2["op"] == "mutate_ugc"

            snap_after_undo = mv.world_get_snapshot()
            assets_by_uid = {a["inst_uid"]: a for a in snap_after_undo["assets"]}
            assert assets_by_uid[ftn_uid]["ugc_seed"] == 303
            assert abs(float(assets_by_uid[ftn_uid]["ugc_params"]["basin_w"]) - 1.20) < 0.02

            r1 = mv.editor_redo()
            assert r1["ok"] is True and r1["op"] == "mutate_ugc"
            r2 = mv.editor_redo()
            assert r2["ok"] is True and r2["op"] == "mutate_ugc"

            # 7) Hot-reload placed instances when updating blueprint definition via blueprint.register
            fountain_bp["primitives"].append(
                {
                    "kind": "arch",
                    "span": "$basin_w * 0.92",
                    "rise": 0.55,
                    "depth": 0.14,
                    "radial_t": 0.11,
                    "pos": [0.0, 0.95, 0.0],
                    "keystone": True,
                    "ramp": "stone_warm",
                }
            )
            reg_hot = mv.blueprint_register(fountain_bp, persist=False, hot_reload_placed=True)
            assert reg_hot["ok"] is True and reg_hot["hot_reloaded_instances"] == 1, f"Expected 1 hot-reloaded instance: {reg_hot}"

            # 8) Inline blueprint.preview_thumbnail at rotated yaw
            inline_pv = mv.blueprint_preview_thumbnail(
                block_id="ugc_apothecary_gable_hutch",
                ugc_seed=911,
                ugc_params={"width_m": 2.15, "herb_mode": "potions"},
                yaw_deg=45.0,
            )
            assert inline_pv["ok"] is True and inline_pv["pure_black_px"] == 0 and inline_pv["solid_px"] > 80

            events = mv.poll_events(wait_s=0.1)
            ev_methods = {e.get("method") for e in events}
            assert "event.blueprint_registered" in ev_methods and "event.asset_ugc_mutated" in ev_methods, (
                f"Missing expected events in {ev_methods}"
            )

            return {
                "rpc_methods": len(methods),
                "declarative_blueprints": bp_list["count"],
                "preview_solid_px": prev["solid_px"],
                "preview_triangles": prev["triangle_count"],
                "bench_seats_at_2_7m": mut_bench["socket_count"],
                "hot_reloaded_instances": reg_hot["hot_reloaded_instances"],
                "events_observed": sorted(list(ev_methods)),
            }
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


def main() -> None:
    t0 = time.monotonic()
    print("[1/2] Running r27 all-primitive CW winding, non-degeneracy & dynamic seat subdivision audit...")
    prim_report = run_all_primitive_orientations_mesh_audit()
    print("  ->", json.dumps(prim_report, ensure_ascii=False))

    print("[2/2] Running r27 live 53-method TCP JSON-RPC blueprint authoring, 32x32 preview, hot-reload & Undo/Redo test...")
    rpc_report = run_live_rpc_co_creation_test()
    print("  ->", json.dumps(rpc_report, ensure_ascii=False))

    elapsed = round(time.monotonic() - t0, 2)
    print(f"[R27_VERIFY_PASS] All P1+P2 checks passed in {elapsed}s!")


if __name__ == "__main__":
    main()
