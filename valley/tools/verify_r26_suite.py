#!/usr/bin/env python3
"""Mai Valley v3 (r26) · Full Engineering, Art Composition, Eave-Umbrella & Nature ACP Verification Suite."""

from __future__ import annotations

import os
import shutil
import socket
import subprocess
import sys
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
	printerr("R26_FAIL: " + msg)
	quit(1)

func _settle(frames: int = 5) -> void:
	for _i in range(frames):
		await physics_frame
		await process_frame

func _hearth_lit_colors(rec: Dictionary) -> Array[String]:
	var colors: Array[String] = []
	for entry in rec.get("light_entries", []):
		var light: OmniLight3D = entry.light
		if is_instance_valid(light) and light.is_visible_in_tree() and light.light_energy > 0.0:
			colors.append(light.light_color.to_html(false))
	return colors

func _assert_hearth_lights_off(rec: Dictionary, phase: String) -> bool:
	var entries: Array = rec.get("light_entries", [])
	if entries.size() < 2:
		_fail("Scene 02 hearth_grand_03 expected >=2 lights (%s), got %d" % [phase, entries.size()])
		return false
	for entry in entries:
		var light: OmniLight3D = entry.light
		if not is_instance_valid(light) or light.light_energy != 0.0 or light.visible or light.is_visible_in_tree():
			_fail("Scene 02 hearth_grand_03 light active (%s): energy=%.3f visible=%s" % [
				phase,
				light.light_energy if is_instance_valid(light) else -1.0,
				str(light.visible if is_instance_valid(light) else false),
			])
			return false
	return true

func _run() -> void:
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await _settle(6)

	var loader = game.scene_loader
	var dir = game.autonomy_director
	dir.set_enabled(false)

	# 1. Verify nature notice pixel font
	var n_font: Font = game.nature.notice.get_theme_font("font")
	if n_font == null or not (n_font is FontFile):
		_fail("valley_nature.notice does not have fusion-pixel FontFile bound")
	print("R26_PASS NATURE_PIXEL_FONT_BOUND")

	# 2. Verify Scene 02 (Parlor & Kitchen): hearth dual lights (fire + inner ember) + Asya clear of dining chairs
	game.load_standalone_scene(1)
	await _settle(6)
	var hearth_rec: Dictionary = loader.find_record_by_uid("hearth_grand_03")
	var lit_colors: Array[String] = _hearth_lit_colors(hearth_rec)
	if not lit_colors.has("ffae42") or not lit_colors.has("e85a3c"):
		_fail("Scene 02 hearth_grand_03 missing dual inner-ember + fire lights, lit colors: %s" % [lit_colors])
		return
	var asya_02 = game.rpc_daemon._find_resident("asya")
	for cuid in ["chair_wood_19", "chair_wood_20", "chair_wood_21"]:
		var crec: Dictionary = loader.find_record_by_uid(cuid)
		if crec.is_empty():
			_fail("Scene 02 missing " + cuid)
		var d_chair: float = Vector2(asya_02.position.x - crec.node.position.x, asya_02.position.z - crec.node.position.z).length()
		if d_chair < 1.65:
			_fail("Scene 02 Asya still too close to %s: %.2fm" % [cuid, d_chair])
	print("R26_PASS SCENE_02_HEARTH_EMBER_AND_CHAIR_SEPARATION")

	# 2b. Verify Scene 02 hearth active_heat toggle: both lights off, night room-switch retention, re-enable without steam
	var prev_hour: float = game.solar_hour
	var off_res: Dictionary = game.rpc_daemon._execute_method({}, "asset.invoke_action", {
		"target_uid": "hearth_grand_03",
		"action": "deactivate_heat",
	})
	if not bool(off_res.get("ok", false)) or bool((off_res.get("state", {}) as Dictionary).get("active_heat", true)):
		_fail("Scene 02 hearth_grand_03 deactivate_heat failed: %s" % [off_res])
		return
	await _settle(2)
	if not _assert_hearth_lights_off(hearth_rec, "deactivated"):
		return
	game.set_solar_hour(21.5)
	await _settle(2)
	if not _assert_hearth_lights_off(hearth_rec, "night"):
		return
	game.load_standalone_scene(2)
	await _settle(3)
	game.load_standalone_scene(1)
	await _settle(4)
	hearth_rec = loader.find_record_by_uid("hearth_grand_03")
	var hearth_state: Dictionary = (hearth_rec.get("capabilities", {}) as Dictionary).get("state", {})
	if bool(hearth_state.get("active_heat", true)):
		_fail("Scene 02 hearth_grand_03 active_heat did not stay off after night room switch")
		return
	if not _assert_hearth_lights_off(hearth_rec, "night_room_switch"):
		return
	var on_res: Dictionary = game.rpc_daemon._execute_method({}, "asset.invoke_action", {
		"target_uid": "hearth_grand_03",
		"action": "activate_heat",
	})
	if not bool(on_res.get("ok", false)) or not bool((on_res.get("state", {}) as Dictionary).get("active_heat", false)):
		_fail("Scene 02 hearth_grand_03 activate_heat failed: %s" % [on_res])
		return
	await _settle(2)
	var restored_colors: Array[String] = _hearth_lit_colors(hearth_rec)
	if not restored_colors.has("ffae42") or not restored_colors.has("e85a3c"):
		_fail("Scene 02 hearth_grand_03 dual lights did not restore after activate_heat, lit colors: %s" % [restored_colors])
		return
	var hearth_fx: Dictionary = loader.capability_bus._fx_bundles.get("hearth_grand_03", {})
	if String(hearth_fx.get("kind", "")) == "steam" or (hearth_fx.is_empty() and loader.capability_bus.fx_root.get_node_or_null("Fx_hearth_grand_03") != null):
		_fail("Scene 02 hearth_grand_03 spawned unexpected steam fx after activate_heat")
		return
	game.set_solar_hour(prev_hour)
	print("R26_PASS SCENE_02_HEARTH_ACTIVE_HEAT_REGRESSION")

	# 3. Verify Scene 03 (Study & Bedroom): duplicate planter removed, trunk tucked, desk open notes present
	game.load_standalone_scene(2)
	await _settle(6)
	if not loader.find_record_by_uid("planter_tall_18").is_empty():
		_fail("Scene 03 duplicate planter_tall_18 should be removed")
	if loader.find_record_by_uid("desk_open_notes_18").is_empty():
		_fail("Scene 03 desk_open_notes_18 missing")
	var bed_rec: Dictionary = loader.find_record_by_uid("bed_wide_13")
	var trunk_rec: Dictionary = loader.find_record_by_uid("wooden_trunk_14")
	if absf(trunk_rec.node.position.z - bed_rec.node.position.z) > 2.30:
		_fail("Scene 03 trunk not tucked near foot of bed")
	print("R26_PASS SCENE_03_STUDY_COMPOSITION")

	# 4. Verify Scene 04 (Atelier Workshop): potting bench under back window, apothecary cabinet adjacent, no sofa
	game.load_standalone_scene(3)
	await _settle(6)
	if not loader.find_record_by_uid("sofa_plush_09").is_empty():
		_fail("Scene 04 living-room sofa should be removed from workshop")
	var pb_rec: Dictionary = loader.find_record_by_uid("potting_bench_13")
	var ap_rec: Dictionary = loader.find_record_by_uid("ext_apothecary_02")
	if pb_rec.is_empty() or ap_rec.is_empty() or pb_rec.node.position.z > -3.8:
		_fail("Scene 04 potting bench not positioned under back window")
	print("R26_PASS SCENE_04_WORKSHOP_FOCAL_COMPOSITION")

	# 5. Verify Scene 09 (Conservatory Cafe): connected bakery case + island bar, conservatory greenery, no bathtub/wardrobe
	game.load_standalone_scene(8)
	await _settle(6)
	if not loader.find_record_by_uid("bathtub_01").is_empty() or not loader.find_record_by_uid("wardrobe_armoi_04").is_empty():
		_fail("Scene 09 bathtub/wardrobe clutter should be removed")
	var bk_rec: Dictionary = loader.find_record_by_uid("bakery_display_12")
	var bar_rec: Dictionary = loader.find_record_by_uid("kitchen_island_14")
	var bar_gap: float = absf((bar_rec.node.position.x - 1.68) - (bk_rec.node.position.x + 1.59))
	if bar_gap > 0.12 or absf(bar_rec.node.position.z - bk_rec.node.position.z) > 0.08:
		_fail("Scene 09 bakery case and island bar not adjoined cleanly: gap=%.3fm" % bar_gap)
	for idx_s in [1, 2, 3, 8]:
		game.load_standalone_scene(idx_s)
		await _settle(5)
		game.ensure_nav_graph_baked_now()
		var act0 = loader.resident_actors[0]
		var affs: Array[Dictionary] = dir.discover_scene_affordances(act0)
		var reach_cnt := 0
		for af in affs:
			var rt: Dictionary = game.nav_graph.find_path_world(loader.get_world_3d(), act0.current_anchor_pos, af.approach_pos, true)
			if bool(rt.get("ok", false)) and not bool(rt.get("partial", false)):
				reach_cnt += 1
		if reach_cnt < 3:
			_fail("Scene index %d has too few reachable affordances: %d" % [idx_s, reach_cnt])
	print("R26_PASS SCENE_09_CONSERVATORY_BAR_AND_ALL_4_INDOOR_NAV_AFFORDANCES")

	# 6. Verify Eave / Canopy Auto-Fold & Unfold Umbrella + Agent Override Protection
	game.load_standalone_scene(7) # 08_outdoor_patisserie_plaza.json
	await _settle(6)
	game.rpc_daemon._execute_method({}, "scene.set_environment", {"weather": "summer_rain"})
	var asya_08 = game.rpc_daemon._find_resident("asya")
	asya_08._enter_standing_immediate(Vector3(-1.25, 0.0, 0.95)) # Open plaza (in front of open pergola)
	dir.sync_rain_umbrellas_now()
	if asya_08.equipped_prop_id != "umbrella":
		_fail("Expected Asya to open umbrella in open rain plaza, got: " + asya_08.equipped_prop_id)
	# Step under market stall canopy (market_stall_34 at [1.55, 0.0, 2.35])
	asya_08._enter_standing_immediate(Vector3(1.55, 0.0, 2.35))
	dir.sync_rain_umbrellas_now()
	if asya_08.equipped_prop_id != "":
		_fail("Expected Asya to auto-fold umbrella under market stall canopy, got: " + asya_08.equipped_prop_id)
	# Step out into open plaza again -> re-opens
	asya_08._enter_standing_immediate(Vector3(-1.25, 0.0, 0.95))
	dir.sync_rain_umbrellas_now()
	if asya_08.equipped_prop_id != "umbrella":
		_fail("Expected Asya to re-open umbrella when leaving stall canopy")
	# Step under patisserie building roof eave ([-5.8, 1.32, -5.85]) -> folds
	asya_08._enter_standing_immediate(Vector3(-5.8, 1.32, -5.85))
	dir.sync_rain_umbrellas_now()
	if asya_08.equipped_prop_id != "":
		_fail("Expected Asya to auto-fold umbrella under building roof eave")
	# Explicit Agent equip_prop must NOT be auto-folded under canopy
	game.rpc_daemon._execute_method({}, "resident.equip_prop", {"char_id": "asya", "prop_id": "umbrella"})
	dir.sync_rain_umbrellas_now()
	if asya_08.equipped_prop_id != "umbrella":
		_fail("Explicit Agent equip_prop umbrella was wrongly folded by autonomy")
	print("R26_PASS EAVE_AND_STALL_AUTO_FOLD_UNFOLD_WITH_AGENT_OVERRIDE_GUARD")

	game.queue_free()
	await process_frame
	quit(0)
"""


def find_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def run_in_engine_checks() -> None:
    tmp_gd = GODOT_DIR / "tools" / "_tmp_verify_r26.gd"
    tmp_gd.write_text(IN_ENGINE_GDSCRIPT, encoding="utf-8")
    try:
        res = subprocess.run(
            [
                str(GODOT_BIN),
                "--headless",
                "--path",
                str(GODOT_DIR),
                "--fixed-fps",
                "30",
                "--script",
                "res://tools/_tmp_verify_r26.gd",
            ],
            capture_output=True,
            text=True,
            timeout=90,
        )
        for line in res.stdout.splitlines():
            if line.startswith("R26_"):
                print(line)
        if res.returncode != 0:
            print(res.stdout)
            print(res.stderr, file=sys.stderr)
            raise RuntimeError(f"In-engine r26 check failed with exit {res.returncode}")
    finally:
        if tmp_gd.exists():
            tmp_gd.unlink()


def run_acp_nature_sdk_e2e() -> None:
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
        mv = MaiValleyClient(host="127.0.0.1", port=port, timeout=15.0)
        mv.connect(retries=40, retry_delay=0.25)
        with mv:
            ping = mv.ping()
            assert ping.get("pong") is True and str(ping.get("engine", "")).startswith("Mai Valley v3"), f"Bad ping: {ping}"

            desc = mv.describe()
            methods = desc.get("methods", [])
            assert len(methods) >= 47, f"Expected >=47 RPC methods, got {len(methods)}"
            assert "nature.get_status" in methods and "nature.set_mode" in methods

            snap = mv.world_get_snapshot(include_assets=False)
            assert "nature" in snap and snap["nature"].get("ok") is True, f"Missing nature in snapshot: {snap.keys()}"

            ns = mv.nature_get_status()
            assert ns.get("ok") is True and "residents_shelter" in ns and ns.get("fish_lanes", 0) > 0, f"Bad nature status: {ns}"

            shower = mv.nature_set_mode(preview_shower=True, ambience_muted=True)
            assert shower.get("automatic") is True and shower.get("preview") is True and shower.get("ambience_muted") is True

            pinned = mv.nature_set_mode(automatic=False, ambience_muted=False)
            assert pinned.get("automatic") is False and pinned.get("ambience_muted") is False

            print(
                f"R26_PASS ACP_NATURE_SDK_E2E port={port} methods={len(methods)} "
                f"fish_lanes={ns['fish_lanes']} engine='{ping['engine']}'"
            )
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


def main() -> int:
    run_in_engine_checks()
    run_acp_nature_sdk_e2e()
    print("R26_ALL_CHECKS_PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
