#!/usr/bin/env python3
"""Exercise the real daemon across process restarts in an isolated Godot project."""
from __future__ import annotations

from contextlib import contextmanager
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time

from mai_valley_acp_sdk import MaiValleyClient


ROOT = Path(__file__).resolve().parents[1] / "godot"
GODOT = os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4") or "/Applications/Godot.app/Contents/MacOS/Godot"
LAMP = "floor_lamp_11"
HEARTH = "hearth_grand_03"
CURTAIN = "window_curtain_01"
DOOR = "door_oak_entry_01"


@contextmanager
def engine(project: Path, slot: str = "integration"):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    with tempfile.TemporaryFile("w+") as log:
        proc = subprocess.Popen(
            [GODOT, "--path", str(project), "--headless", "--audio-driver", "Dummy",
             "--", f"--world-slot={slot}", f"--rpc-port={port}"],
            stdout=log, stderr=subprocess.STDOUT)
        client = MaiValleyClient(port=port, timeout=12)
        try:
            client.connect(retries=60, retry_delay=0.2)
            client.call("autonomy.set_enabled", {"enabled": False})
            yield client
        finally:
            client.close()
            proc.terminate()
            proc.wait(timeout=10)
            log.seek(0)
            output = log.read()
            if "ERROR:" in output:
                raise AssertionError(output[-3000:])


def asset(c, uid):
    return next(x for x in c.world_get_snapshot()["assets"] if x["inst_uid"] == uid)


def invoke(c, uid, action, key=None):
    params = {"target_uid": uid, "action": action}
    if key is not None:
        params["request_id"] = key
    return c.call("asset.invoke_action", params)


def exercise(project: Path, user_dir: Path):
    with engine(project) as c:
        assert c.scene_switch(1)["ok"]
        assert invoke(c, LAMP, "turn_off")["ok"]
        assert invoke(c, CURTAIN, "close_curtains")["ok"]
        hearth_off = invoke(c, HEARTH, "deactivate_heat")
        assert hearth_off["ok"] and not hearth_off["state"]["active_heat"]
        assert c.world_get_snapshot()["editor_history"]["undo_count"] == 0
        assert c.scene_switch(6)["ok"] and c.scene_switch(1)["ok"]
        assert not asset(c, LAMP)["state"]["powered"]
        assert not asset(c, HEARTH)["state"]["active_heat"]
        assert not asset(c, CURTAIN)["state"]["open"]
        assert c.call("asset.spawn", {"id": "in_floor_lamp", "pos": [4, 0, 3]})["ok"]
        assert not c.call("scene.switch", {"scene_path": "res://scenes_data/missing.json"})["ok"]
        assert not c.scene_switch(-1)["ok"]
        assert c.world_get_snapshot()["editor_history"]["undo_count"] == 1
        assert not c.scene_set_environment(room_finishes={"motif": "missing"})["ok"]
        finishes = c.scene_set_environment(room_finishes={"seed": 42, "laying": "check"})["room_finishes"]
        assert finishes["laying"] == "check" and finishes["seed"] == 42
        assert not c.call("home.export_bundle", {"summary_only": True,
                          "save_path": str(project / "absent" / "missing.json")})["ok"]
        assert c.call("asset.add_link", {"source_uid": LAMP, "when_signal": "on_power_on",
                      "target_uid": "gramophone_12", "do_action": "toggle_play"})["ok"]
        c.call("events.subscribe", {"topics": ["action_settled", "linkage_fired"]})
        c.scene_set_solar_hour(17.25)
        # Block the actual temporary file, then retry the very same request.
        blocked = user_dir / "worlds/integration/world.json.tmp"
        blocked.mkdir(parents=True)
        assert not invoke(c, LAMP, "turn_on", "test-01")["ok"]
        assert not asset(c, LAMP)["state"]["powered"]
        assert not asset(c, "gramophone_12")["state"].get("playing", False)
        assert c.world_get_snapshot()["world"]["settlement_count"] == 0
        assert not c.poll_events(0.1)
        blocked.rmdir()
        result = invoke(c, LAMP, "turn_on", "test-01")
        assert result["ok"] and result["durable"], result
        assert invoke(c, LAMP, "turn_on", "test-01")["replayed"]
        assert invoke(c, LAMP, "turn_off", "test-01")["reason"] == "request_id_conflict"
        assert asset(c, "gramophone_12")["state"]["playing"]
        events = [e["method"] for e in c.poll_events(0.1)]
        assert events.count("event.linkage_fired") == events.count("event.action_settled") == 1, events
        assert invoke(c, LAMP, "toggle_power", "test-02")["ok"]
        print("PASS room retention, failed operations, single link and settlement")

    with engine(project) as c:
        assert c.ping()["scene_path"].endswith("02_indoor_parlor_kitchen.json")
        assert c.ping()["solar_hour"] == 17.25
        assert invoke(c, LAMP, "toggle_power", "test-02")["replayed"]
        assert not asset(c, LAMP)["state"]["powered"]
        assert not asset(c, HEARTH)["state"]["active_heat"]
        assert not asset(c, CURTAIN)["state"]["open"]
        assert c.world_get_snapshot()["room_finishes"] == finishes
        assert c.world_get_snapshot()["asset_count"] == 23
        assert c.world_get_snapshot()["editor_history"]["undo_count"] == 0
        assert c.scene_switch(6)["ok"]
        door = asset(c, DOOR)
        nav = {"char_id": "asya", "target_scene": door["portal_to"],
               "target_pos": [2.15, 0, -1.25], "speed_m_s": 8.0}
        assert invoke(c, DOOR, "toggle_lock")["state"]["locked"]
        assert not c.call("resident.navigate_to", nav)["ok"]
        assert not c.call("resident.navigate_and_interact", {"char_id": "asya",
                          "target_uid": DOOR, "action": "enter_portal"})["ok"]
        assert not invoke(c, DOOR, "toggle_lock")["state"]["locked"]
        c.events_subscribe(["resident_portal_failed", "resident_crossed_portal"])
        origin = c.ping()["scene_path"]
        assert c.call("resident.navigate_to", nav)["ok"]
        assert invoke(c, DOOR, "toggle_lock")["state"]["locked"]
        for _ in range(60):
            events = c.poll_events(0.1)
            assert not any(e["method"] == "event.resident_crossed_portal" for e in events)
            if any(e["method"] == "event.resident_portal_failed" and
                   e["params"]["reason"] == "portal_unavailable" for e in events):
                break
        else:
            raise AssertionError("door locked in transit did not reject arrival")
        assert c.ping()["scene_path"] == origin
        assert not invoke(c, DOOR, "toggle_lock")["state"]["locked"]
        assert c.call("resident.navigate_to", nav)["ok"]
        for _ in range(100):
            time.sleep(0.06)
            if c.ping()["scene_path"] == door["portal_to"]:
                people = c.world_get_snapshot()["residents"]
                if any(x["char_id"] == "asya" and abs(x["pos"][2]+1.25) < 0.2 for x in people):
                    break
        else:
            raise AssertionError("resident did not finish portal navigation")
        assert sum(e["method"] == "event.resident_crossed_portal" for e in c.poll_events(0.15)) == 1
        assert c.scene_switch(6)["ok"]
        assert "asya" not in [r["char_id"] for r in c.world_get_snapshot()["residents"]]
        receipt = invoke(c, DOOR, "toggle_lock", "test-03")
        assert receipt["ok"], receipt
        print("PASS restart, request replay, locked and unlocked portals")

    with engine(project) as c:
        assert asset(c, DOOR)["state"]["locked"]
        assert "asya" not in [r["char_id"] for r in c.world_get_snapshot()["residents"]]
        assert door["portal_to"] == "interior://bldg_cliff_cottage"
        assert c.scene_switch(scene_path=door["portal_to"])["ok"]
        assert [r["char_id"] for r in c.world_get_snapshot()["residents"]].count("asya") == 1
        assert c.scene_switch(1)["ok"]
        assert "asya" not in [r["char_id"] for r in c.world_get_snapshot()["residents"]]
        assert not asset(c, LAMP)["state"]["powered"]
        assert not asset(c, HEARTH)["state"]["active_heat"]
        assert not asset(c, CURTAIN)["state"]["open"]
        assert c.world_get_snapshot()["room_finishes"] == finishes
        print("PASS transferred resident and multiple room states after second restart")


def check_recovery(project: Path, user_dir: Path):
    primary = user_dir / "worlds/integration/world.json"
    backup = primary.with_suffix(".json.bak")
    last_good = backup.read_bytes()
    primary.write_bytes(b'{"truncated":')
    with engine(project) as c:
        state = c.world_get_snapshot()
        assert state["world"]["recovered"]
        assert state["scene_path"].endswith("02_indoor_parlor_kitchen.json")
        assert invoke(c, LAMP, "toggle_power", "test-02")["replayed"]
        assert not asset(c, LAMP)["state"]["powered"]
        assert not asset(c, HEARTH)["state"]["active_heat"]
        assert not asset(c, CURTAIN)["state"]["open"]
        assert state["room_finishes"]["laying"] == "check" and state["room_finishes"]["seed"] == 42
    assert backup.read_bytes() == last_good
    future = json.loads(last_good)
    future["version"] += 1
    primary.write_text(json.dumps(future), encoding="utf-8")
    before = primary.read_bytes()
    with engine(project) as c:
        assert c.world_get_snapshot()["world"]["load_error"] == "future_version"
        assert invoke(c, DOOR, "toggle_lock", "new-key")["reason"] == "future_version"
    assert primary.read_bytes() == before and backup.read_bytes() == last_good
    print("PASS backup recovery and future-slot write protection")


def check_independent_interiors(project: Path, user_dir: Path):
    primary = user_dir / "worlds/integration/world.json"
    backup = primary.with_suffix(".json.bak")
    # Reconstruct the old shared parlor after the player last entered from 07.
    envelope = json.loads(backup.read_bytes())
    world = envelope["world"]
    world.pop("interior_version", None)
    old = world["active_scene"]
    cottage = "interior://bldg_cliff_cottage"
    valley = next(path for path in world["scenes"] if "07_outdoor" in path)
    world["scenes"][old]["room_spec"]["exit_portal_to"] = valley
    world["scenes"][old].pop("interior_key", None)
    outside = world["scenes"][valley]
    for entry in outside["buildings"] + outside["blocks"]:
        if entry.get("portal_to") == cottage:
            entry["portal_to"] = old
    primary.write_text(json.dumps(envelope), encoding="utf-8")
    with engine(project) as c:
        assert c.ping()["scene_path"] == cottage
        assert c.world_get_snapshot()["asset_count"] == 23
        assert not asset(c, HEARTH)["state"]["active_heat"]
        assert not asset(c, CURTAIN)["state"]["open"]
        assert invoke(c, LAMP, "toggle_power", "test-02")["replayed"]
        assert c.scene_switch(6)["ok"] and asset(c, DOOR)["portal_to"] == cottage
        assert c.scene_switch(1)["ok"] and c.world_get_snapshot()["asset_count"] == 22
        assert invoke(c, LAMP, "toggle_power", "test-02")["reason"] == "request_id_conflict"
        assert invoke(c, LAMP, "turn_on", "split")["ok"]
    with engine(project) as c:
        assert c.scene_switch(scene_path=cottage)["ok"]
        assert invoke(c, LAMP, "toggle_power", "test-02")["replayed"]
        assert not asset(c, HEARTH)["state"]["active_heat"]
        assert not asset(c, CURTAIN)["state"]["open"]
    print("PASS legacy furniture, exits and settlement receipts migrate to a single house")

    # Clear only this test's disposable slot, then exercise ten clean instances.
    primary.unlink()
    backup.unlink()
    with engine(project) as c:
        homes = {s["interior_key"]: s["path"] for s in c.call("rpc.describe")["scenes"] if "interior_key" in s}
        assert len(homes) == len(set(homes.values())) == 10
        for i, (key, path) in enumerate(homes.items()):
            assert c.scene_switch(scene_path=path)["ok"]
            snap = c.world_get_snapshot()
            assert snap["interior_key"] == key
            assert not any(a["inst_uid"] == "test_marker" for a in snap["assets"])
            assert c.call("asset.spawn", {"id": "in_floor_lamp", "inst_uid": "test_marker",
                                          "pos": [i * 0.25, 0, 3.8], "pop_tween": False})["ok"]
            assert invoke(c, "test_marker", "turn_on" if i % 2 else "turn_off", key)["durable"]
    with engine(project) as c:
        for i, (key, path) in reversed(list(enumerate(homes.items()))):
            assert c.scene_switch(scene_path=path)["ok"]
            marker = asset(c, "test_marker")
            assert abs(marker["pos"][0] - i * 0.25) < 0.001 and marker["state"]["powered"] == bool(i % 2)
            assert invoke(c, "test_marker", "turn_on" if i % 2 else "turn_off", key)["replayed"]
    print("PASS ten homes retain independent positions, lamp states and receipts across restart")


def check_stair_transfer(project: Path):
    lower = "interior://bldg_bakery_2f"
    with engine(project) as c:
        assert c.scene_switch(scene_path=lower)["ok"]
        ground = c.world_get_snapshot()
        upper = ground["stairs"]["target"]
        assert ground["floor_number"] == 1 and not ground["stairs"]["down"]
        assert c.resident_spawn("asya", [0, 0, 0])["ok"]
        assert c.resident_equip_prop("asya", "umbrella")["ok"]
        crossing = c.resident_navigate_to("asya", target_pos=[0, 0, 0], target_scene=upper, speed_m_s=10)
        assert crossing.get("via_portal") == "floor_stairs", crossing
        wait_for_arrival(c, upper)
        up = c.world_get_snapshot()
        assert up["floor_number"] == 2 and len(up["room_doors"]) == 2
        assert up["stairs"]["target"] == lower and up["stairs"]["down"]
        assert up["interior_key"] == ground["interior_key"]
        assert c.call("asset.spawn", {"id": "in_floor_lamp", "inst_uid": "test_marker",
                                      "pos": [0.5, 0, 1.5], "pop_tween": False})["ok"]
        assert invoke(c, "test_marker", "turn_on", "upstairs-on")["durable"]
    with engine(project) as c:
        assert c.ping()["scene_path"] == upper
        assert asset(c, "test_marker")["state"]["powered"]
        assert invoke(c, "test_marker", "turn_on", "upstairs-on")["replayed"]
        door = next(d for d in c.world_get_snapshot()["room_doors"] if d["side"] == "left")
        bedroom = door["target"]
        assert c.resident_navigate_to("asya", [0, 0, 0], target_scene=bedroom,
                                      speed_m_s=10).get("via_portal") == "room_door_left"
        wait_for_arrival(c, bedroom)
        inside = c.world_get_snapshot()
        assert inside["floor_number"] == 2 and inside["interior_key"] == ground["interior_key"]
        assert not inside["stairs"]
        assert [(d["side"], d["target"]) for d in inside["room_doors"]] == [("right", upper)]
        assert not any(a["inst_uid"] == "test_marker" for a in inside["assets"])
        assert invoke(c, "floor_lamp_01", "turn_on", "bedroom-on")["durable"]
    with engine(project) as c:
        assert c.ping()["scene_path"] == bedroom
        assert asset(c, "floor_lamp_01")["state"]["powered"]
        assert c.resident_navigate_to("asya", [0, 0, 0], target_scene=upper,
                                      speed_m_s=10).get("via_portal") == "room_door_right"
        wait_for_arrival(c, upper)
        assert asset(c, "test_marker")["state"]["powered"]
        assert c.resident_navigate_to("asya", target_pos=[0, 0, 0], target_scene=lower,
                                      speed_m_s=10).get("via_portal") == "floor_stairs"
        wait_for_arrival(c, lower)
        assert abs(asset(c, "test_marker")["pos"][2] - 3.8) < 0.001
        assert c.scene_switch(scene_path=upper)["ok"]
        assert "asya" not in [r["char_id"] for r in c.world_get_snapshot()["residents"]]
    print("PASS stairs and side doors, carried prop, independent floors and restart in bedroom")


def wait_for_arrival(c, path):
    for _ in range(100):
        time.sleep(0.06)
        snap = c.world_get_snapshot(include_assets=False)
        if snap["scene_path"] == path:
            people = [r for r in snap["residents"] if r["char_id"] == "asya"]
            if len(people) == 1 and max(map(abs, people[0]["pos"])) < 0.3:
                assert people[0]["equipped_prop"] == "umbrella"
                return
    raise AssertionError(f"stair transfer did not finish in {path}: {snap['residents']}")


def check_formal_start(project: Path, user_dir: Path):
    slot = "formal_qa"
    slot_dir = user_dir / "worlds" / slot
    island = "res://starter_world/01_starter_island.json"
    cottage = "res://starter_world/02_starter_cottage.json"

    with engine(project, slot=slot) as c:
        snap = c.world_get_snapshot()
        assert snap["scene_path"] == island, snap["scene_path"]
        assert snap["world"]["world_mode"] == "formal", snap["world"]
        assert [r["char_id"] for r in snap["residents"]] == ["clover"], snap["residents"]
        assert c.scene_switch(scene_path=cottage)["ok"]
        cottage_snap = c.world_get_snapshot()
        assert cottage_snap["scene_path"] == cottage
        assert cottage_snap["residents"] == [], cottage_snap["residents"]
        assert c.scene_switch(scene_path=island)["ok"]
        assert [r["char_id"] for r in c.world_get_snapshot()["residents"]] == ["clover"]
        nav = {"char_id": "clover", "target_scene": cottage, "target_pos": [0.0, 0.0, 0.4], "speed_m_s": 10.0}
        assert c.call("resident.navigate_to", nav)["ok"]
        for _ in range(100):
            time.sleep(0.06)
            if c.ping()["scene_path"] == cottage:
                people = c.world_get_snapshot(include_assets=False)["residents"]
                if [p["char_id"] for p in people] == ["clover"]:
                    break
        else:
            raise AssertionError("clover did not enter starter cottage")
        assert invoke(c, "cottage_floor_lamp_01", "turn_off", "formal-lamp-01")["durable"]

    with engine(project, slot=slot) as c:
        snap = c.world_get_snapshot()
        assert snap["scene_path"] == cottage, snap["scene_path"]
        assert snap["world"]["world_mode"] == "formal", snap["world"]
        assert [r["char_id"] for r in snap["residents"]] == ["clover"], snap["residents"]
        assert not asset(c, "cottage_floor_lamp_01")["state"]["powered"]
        assert c.scene_switch(scene_path=island)["ok"]
        assert c.world_get_snapshot()["residents"] == []
        assert c.scene_switch(scene_path=cottage)["ok"]
        assert [r["char_id"] for r in c.world_get_snapshot()["residents"]] == ["clover"]

    # Corrupt a fresh formal slot and confirm fallback never overwrites the damaged save.
    bad_slot = "formal_corrupt"
    bad_dir = user_dir / "worlds" / bad_slot
    bad_dir.mkdir(parents=True, exist_ok=True)
    bad_file = bad_dir / "world.json"
    bad_bytes = b'{"truncated":'
    bad_file.write_bytes(bad_bytes)
    with engine(project, slot=bad_slot) as c:
        snap = c.world_get_snapshot()
        assert snap["scene_path"] == island
        assert snap["world"]["world_mode"] == "formal"
        assert snap["world"]["load_error"] == "corrupt_json"
        assert not snap["world"]["persistent"]
    assert bad_file.read_bytes() == bad_bytes
    assert not (bad_dir / "world.json.bak").exists()
    print("PASS formal starter cross-process persistence, single resident and corrupt-save protection")


def check_book_items(project: Path, user_dir: Path):
    slot = "book_qa"
    cottage = "res://starter_world/02_starter_cottage.json"
    book_a = "item_book_starter_01"

    # Step 1: Enter cottage with Clover, pick up starter book, update progress -> durable across hard restart
    with engine(project, slot=slot) as c:
        nav = {"char_id": "clover", "target_scene": cottage, "target_pos": [-1.2, 0.0, 0.2], "speed_m_s": 12.0}
        assert c.call("resident.navigate_to", nav)["ok"]
        for _ in range(100):
            time.sleep(0.06)
            if c.ping()["scene_path"] == cottage:
                people = c.world_get_snapshot(include_assets=False)["residents"]
                if [p["char_id"] for p in people] == ["clover"]:
                    break
        else:
            raise AssertionError("clover did not enter cottage for book test")
        assert c.item_get(book_a)["ok"]
        assert c.item_pickup("clover", book_a, to_hand=True)["durable"]
        assert c.item_set_reading_progress(book_a, 0.40, reader_id="clover")["durable"]

    # Step 2: Restart -> verify 1 copy in hand -> stow to backpack -> restart
    with engine(project, slot=slot) as c:
        assert c.ping()["scene_path"] == cottage
        a = c.item_get(book_a)["item"]
        assert a["location"] == {"kind": "held", "holder_id": "clover"}
        assert abs(a["state"]["reading_progress"] - 0.40) < 0.001
        assert sum(1 for x in c.world_get_snapshot()["assets"] if x["inst_uid"] == book_a) == 0
        assert c.item_stow("clover", book_a)["durable"]

    # Step 3: Restart -> verify 1 copy in backpack -> take out -> occupied spot fails -> place on desk -> add identical book B -> restart
    with engine(project, slot=slot) as c:
        a = c.item_get(book_a)["item"]
        assert a["location"]["kind"] == "backpack" and a["location"]["holder_id"] == "clover"
        assert c.item_take_from_backpack("clover", book_a)["durable"]
        denied = c.item_place_on_surface("clover", book_a, "cottage_reading_desk", plane_id="tier_0", local_x=-0.92, local_z=-0.17)
        assert not denied["ok"] and denied["reason"] == "surface_occupied", denied
        assert c.item_get(book_a)["item"]["location"]["kind"] == "held"
        assert c.item_place_on_surface("clover", book_a, "cottage_reading_desk", plane_id="tier_0", local_x=0.25, local_z=0.06, rot_y_rel=10.0)["durable"]
        spawn_b = c.item_spawn_on_surface(
            "cottage_reading_desk",
            title="晴风植物志",
            owner_id="clover",
            plane_id="tier_0",
            local_x=0.92,
            local_z=0.06,
            rot_y_rel=-8.0,
        )
        assert spawn_b["ok"] and spawn_b["durable"]
        book_b = spawn_b["item"]["item_id"]
        assert book_b != book_a
        assert c.item_pickup("clover", book_b, to_hand=True)["durable"]
        assert c.item_set_reading_progress(book_b, 0.75, reader_id="clover")["durable"]
        assert c.item_stow("clover", book_b)["durable"]

    # Step 4: Final restart -> verify both identical books kept distinct locations & independent progress
    with engine(project, slot=slot) as c:
        a = c.item_get(book_a)["item"]
        b = c.item_get(book_b)["item"]
        assert a["location"]["kind"] == "world_surface" and abs(a["state"]["reading_progress"] - 0.40) < 0.001
        assert b["location"]["kind"] == "backpack" and abs(b["state"]["reading_progress"] - 0.75) < 0.001
        assert sum(1 for x in c.world_get_snapshot()["assets"] if x["inst_uid"] == book_a) == 1
        assert sum(1 for x in c.world_get_snapshot()["assets"] if x["inst_uid"] == book_b) == 0
    print("PASS book item identity, backpack, occupied rejection and dual-book progress across restarts")


def check_reading_continuity(project: Path, user_dir: Path):
    slot = "reading_qa"
    slot_dir = user_dir / "worlds" / slot
    cottage = "res://starter_world/02_starter_cottage.json"
    book_a = "item_book_starter_01"

    # Step 1: Enter cottage, start autonomous reading, verify seated + held book, save world
    with engine(project, slot=slot) as c:
        c.call("autonomy.set_enabled", {"enabled": False})
        nav = {"char_id": "clover", "target_scene": cottage, "target_pos": [0.2, 0.0, 1.8], "speed_m_s": 12.0}
        assert c.call("resident.navigate_to", nav)["ok"]
        for _ in range(150):
            time.sleep(0.06)
            if c.ping()["scene_path"] == cottage:
                st_r = c.call("autonomy.get_status", {})
                people = st_r.get("residents", [])
                if [p["char_id"] for p in people] == ["clover"] and people[0].get("state") != "walking":
                    break
        else:
            raise AssertionError("clover did not enter cottage for reading test")
        step = c.call("autonomy.step_now", {"char_id": "clover", "preferred_role": "reading", "instant": True})
        assert step["ok"] and step.get("phase") == "reading", step
        status = c.call("autonomy.get_status", {})
        act = status["active_activities"].get("clover", {})
        assert act.get("phase") == "reading" and act.get("item_id") == book_a, act
        assert c.item_get(book_a)["item"]["location"] == {"kind": "held", "holder_id": "clover"}
        j1 = c.journal_list(char_id="clover", kind="reading")
        assert j1["ok"] and j1["count"] == 1 and j1["entries"][0]["item_id"] == book_a, j1

    # Step 2: Quick restart (< 30s) -> resumes mid-read without offline jump
    with engine(project, slot=slot) as c:
        c.call("autonomy.set_enabled", {"enabled": False})
        assert c.ping()["scene_path"] == cottage
        status = c.call("autonomy.get_status", {})
        act = status["active_activities"].get("clover", {})
        assert act.get("phase") == "reading" and act.get("item_id") == book_a, act
        assert c.item_get(book_a)["item"]["location"] == {"kind": "held", "holder_id": "clover"}
        prog_before = c.item_get(book_a)["item"]["state"]["reading_progress"]
        assert prog_before < 0.05, prog_before
        j2 = c.journal_list(char_id="clover", kind="reading")
        assert j2["ok"] and j2["count"] == 1 and j2["entries"][0]["entry_id"] == j1["entries"][0]["entry_id"], j2
        assert c.journal_list(char_id="marina", kind="reading")["count"] == 0

    # Step 3: Backdate saved_at_unix by 2h -> restart triggers gentle capped offline catch-up
    save_file = slot_dir / "world.json"
    env = json.loads(save_file.read_text(encoding="utf-8"))
    env["saved_at_unix"] = int(env.get("saved_at_unix", time.time())) - 7200
    save_file.write_text(json.dumps(env, ensure_ascii=False), encoding="utf-8")
    bak_file = slot_dir / "world.json.bak"
    if bak_file.exists():
        bak_file.unlink()

    with engine(project, slot=slot) as c:
        c.call("autonomy.set_enabled", {"enabled": False})
        assert c.ping()["scene_path"] == cottage
        status = c.call("autonomy.get_status", {})
        assert "clover" not in status.get("active_activities", {}), status
        book_after = c.item_get(book_a)["item"]
        assert book_after["location"]["kind"] == "world_surface", book_after["location"]
        prog_after = book_after["state"]["reading_progress"]
        assert 0.10 < prog_after <= 0.45, prog_after
        assert sum(1 for x in c.world_get_snapshot()["assets"] if x["inst_uid"] == book_a) == 1
        j3 = c.journal_list(char_id="clover", kind="reading")
        assert j3["ok"] and j3["count"] == 1 and j3["entries"][0]["outcome"] == "completed", j3
        assert j3["entries"][0]["source"] == "offline_catchup", j3
        assert j3["entries"][0]["entry_id"] == j1["entries"][0]["entry_id"], j3
    print("PASS autonomous reading & merged factual journal across quick restart and 2h offline catch-up")


def main():
    if sys.platform == "darwin":
        data_root = Path.home() / "Library" / "Application Support"
    elif sys.platform == "win32":
        data_root = Path(os.environ["APPDATA"])
    else:
        data_root = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    data_root.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="valley-world-") as tmp, \
            tempfile.TemporaryDirectory(dir=data_root, prefix="valley-qa-") as user_dir:
        project = Path(tmp) / "godot"
        shutil.copytree(ROOT, project, ignore=shutil.ignore_patterns(".godot", "__pycache__"))
        # Keep all test processes on the same disposable user:// directory.
        config = project / "project.godot"
        settings = ('[application]\nconfig/use_custom_user_dir=true\n'
                    f'config/custom_user_dir_name="{Path(user_dir).name}"')
        config.write_text(config.read_text(encoding="utf-8").replace("[application]", settings),
                          encoding="utf-8")
        subprocess.run([GODOT, "--headless", "--path", str(project), "--import"],
                       check=True, timeout=120, stdout=subprocess.DEVNULL)
        exercise(project, Path(user_dir))
        check_recovery(project, Path(user_dir))
        check_independent_interiors(project, Path(user_dir))
        check_stair_transfer(project)
        check_formal_start(project, Path(user_dir))
        check_book_items(project, Path(user_dir))
        check_reading_continuity(project, Path(user_dir))
        for src in list((ROOT / "scenes_data").glob("*.json")) + list((ROOT / "starter_world").glob("*.json")):
            rel = src.relative_to(ROOT)
            assert src.read_bytes() == (project / rel).read_bytes(), src
        print("PASS source templates unchanged")


if __name__ == "__main__":
    main()
