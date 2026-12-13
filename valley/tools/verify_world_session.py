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
DOOR = "door_oak_entry_01"


@contextmanager
def engine(project: Path):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    with tempfile.TemporaryFile("w+") as log:
        proc = subprocess.Popen(
            [GODOT, "--path", str(project), "--headless", "--audio-driver", "Dummy",
             "--", "--world-slot=integration", f"--rpc-port={port}"],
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
        hearth_off = invoke(c, HEARTH, "deactivate_heat")
        assert hearth_off["ok"] and not hearth_off["state"]["active_heat"]
        assert c.world_get_snapshot()["editor_history"]["undo_count"] == 0
        assert c.scene_switch(6)["ok"] and c.scene_switch(1)["ok"]
        assert not asset(c, LAMP)["state"]["powered"]
        assert not asset(c, HEARTH)["state"]["active_heat"]
        assert c.call("asset.spawn", {"id": "in_floor_lamp", "pos": [4, 0, 3]})["ok"]
        assert not c.call("scene.switch", {"scene_path": "res://scenes_data/missing.json"})["ok"]
        assert not c.scene_switch(-1)["ok"]
        assert c.world_get_snapshot()["editor_history"]["undo_count"] == 1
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
        assert invoke(c, DOOR, "toggle_lock", "test-03")["ok"]
        print("PASS restart, request replay, locked and unlocked portals")

    with engine(project) as c:
        assert asset(c, DOOR)["state"]["locked"]
        assert "asya" not in [r["char_id"] for r in c.world_get_snapshot()["residents"]]
        assert c.scene_switch(1)["ok"]
        assert [r["char_id"] for r in c.world_get_snapshot()["residents"]].count("asya") == 1
        assert not asset(c, LAMP)["state"]["powered"]
        assert not asset(c, HEARTH)["state"]["active_heat"]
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
        for src in (ROOT / "scenes_data").glob("*.json"):
            assert src.read_bytes() == (project / "scenes_data" / src.name).read_bytes(), src
        print("PASS source templates unchanged")


if __name__ == "__main__":
    main()
