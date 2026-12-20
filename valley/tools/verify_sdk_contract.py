#!/usr/bin/env python3
"""Mai Valley v3 · Phase 1 ACP SDK Parameter Contract & Live Behavior Verification Suite.

Verifies:
  1. Static/wire-payload contract for all 75 RPC methods in MaiValleyClient:
     - Historical baseline EXPECTED_64_METHODS remain present and intact.
     - Exact 75 method names preserved in MaiValleyClient.ALL_METHODS (64 baseline + 10 item.* + journal.list).
     - 1-to-1 typed wrapper coverage for all 75 RPC methods.
     - Corrected parameter schemas for world_query_spatial, home_export_bundle,
       world_emit_custom_event, asset_invoke_action (with optional request_id),
       resident_navigate_to (target_pos), world_get_snapshot (include_assets),
       and newly added wrappers.
  2. Live Godot 4.7.2 headless E2E verification with isolated user data & ephemeral port:
     - world.get_snapshot(include_assets=True vs False).
     - world.query_spatial (ground_height, los_check with smoke respect_smoke toggle,
       sphere_query, and invalid op error -32602).
     - world.emit_custom_event (response event_name + subscribed event.custom delivery).
     - home.export_bundle (author_id/home_title, owner_name/title compat, summary_only,
       save_path -> home.visit_bundle(bundle_path=...), and res:// write guard).
     - asset.invoke_action (target_uid, args, standard path + optional request_id
       idempotent replay, conflict rejection, invalid_request_id, action_settled event).
     - resident.navigate_to (target_pos real arrival), resident.move_to, equip/unequip_prop,
       hop, emote, asset.add_link, asset.patch_capabilities, vfx.spawn_transient,
       and scene.switch(scene_path=...).
"""

from __future__ import annotations

import math
import os
import shutil
import socket
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "godot"
GODOT_BIN = Path(
    os.environ.get("GODOT_BIN")
    or shutil.which("godot")
    or shutil.which("godot4")
    or (
        "/Applications/Godot.app/Contents/MacOS/Godot"
        if Path("/Applications/Godot.app/Contents/MacOS/Godot").is_file()
        else "godot"
    )
)
sys.path.insert(0, str(ROOT / "tools"))

from mai_valley_acp_sdk import MaiValleyClient, MaiValleyRpcError  # noqa: E402


EXPECTED_64_METHODS: Tuple[str, ...] = (
    "rpc.ping",
    "rpc.describe",
    "events.subscribe",
    "events.unsubscribe",
    "world.get_snapshot",
    "perf.get_metrics",
    "home.export_bundle",
    "home.visit_bundle",
    "cas.has_blobs",
    "cas.put_blobs",
    "cas.stats",
    "nav.get_stats",
    "nav.rebake",
    "nav.find_path",
    "world.query_spatial",
    "asset.invoke_action",
    "asset.patch_capabilities",
    "asset.add_link",
    "asset.spawn",
    "asset.transform",
    "asset.remove",
    "asset.mutate_ugc",
    "asset.list_surface_planes",
    "asset.place_on_surface",
    "building.spawn",
    "building.update_spec",
    "blueprint.list",
    "blueprint.get",
    "blueprint.lint",
    "blueprint.register",
    "blueprint.preview_thumbnail",
    "editor.undo",
    "editor.redo",
    "editor.set_xray",
    "editor.inspect_target",
    "editor.get_thumbnails_stats",
    "resident.move_to",
    "resident.navigate_to",
    "resident.navigate_and_interact",
    "resident.emote",
    "resident.equip_prop",
    "resident.unequip_prop",
    "resident.sit",
    "resident.stand",
    "resident.hop",
    "resident.list_catalog",
    "resident.validate_pack",
    "resident.register_custom",
    "resident.spawn",
    "vfx.spawn_transient",
    "scene.switch",
    "scene.set_solar_hour",
    "scene.set_environment",
    "room.paint_floor_zone",
    "room.paint_wall_zone",
    "room.clear_zones",
    "room.mount_window",
    "autonomy.get_status",
    "autonomy.set_enabled",
    "autonomy.list_affordances",
    "autonomy.step_now",
    "nature.get_status",
    "nature.set_mode",
    "world.emit_custom_event",
)

EXPECTED_ITEM_JOURNAL_11_METHODS: Tuple[str, ...] = (
    "item.list",
    "item.get",
    "item.spawn_on_surface",
    "item.pickup",
    "item.stow",
    "item.take_from_backpack",
    "item.place_on_surface",
    "item.set_reading_progress",
    "item.move_in_backpack",
    "item.sort_backpack",
    "journal.list",
)

EXPECTED_75_METHODS: Tuple[str, ...] = (
    "rpc.ping",
    "rpc.describe",
    "events.subscribe",
    "events.unsubscribe",
    "world.get_snapshot",
    "perf.get_metrics",
    "home.export_bundle",
    "home.visit_bundle",
    "cas.has_blobs",
    "cas.put_blobs",
    "cas.stats",
    "nav.get_stats",
    "nav.rebake",
    "nav.find_path",
    "world.query_spatial",
    "asset.invoke_action",
    "asset.patch_capabilities",
    "asset.add_link",
    "asset.spawn",
    "asset.transform",
    "asset.remove",
    "asset.mutate_ugc",
    "asset.list_surface_planes",
    "asset.place_on_surface",
    "building.spawn",
    "building.update_spec",
    "blueprint.list",
    "blueprint.get",
    "blueprint.lint",
    "blueprint.register",
    "blueprint.preview_thumbnail",
    "editor.undo",
    "editor.redo",
    "editor.set_xray",
    "editor.inspect_target",
    "editor.get_thumbnails_stats",
    "resident.move_to",
    "resident.navigate_to",
    "resident.navigate_and_interact",
    "resident.emote",
    "resident.equip_prop",
    "resident.unequip_prop",
    "resident.sit",
    "resident.stand",
    "resident.hop",
    "resident.list_catalog",
    "resident.validate_pack",
    "resident.register_custom",
    "resident.spawn",
    "item.list",
    "item.get",
    "item.spawn_on_surface",
    "item.pickup",
    "item.stow",
    "item.take_from_backpack",
    "item.place_on_surface",
    "item.set_reading_progress",
    "item.move_in_backpack",
    "item.sort_backpack",
    "journal.list",
    "vfx.spawn_transient",
    "scene.switch",
    "scene.set_solar_hour",
    "scene.set_environment",
    "room.paint_floor_zone",
    "room.paint_wall_zone",
    "room.clear_zones",
    "room.mount_window",
    "autonomy.get_status",
    "autonomy.set_enabled",
    "autonomy.list_affordances",
    "autonomy.step_now",
    "nature.get_status",
    "nature.set_mode",
    "world.emit_custom_event",
)


class _RecordingClient(MaiValleyClient):
    """Offline MaiValleyClient stub that records (method, params) without opening a socket."""

    def __init__(self) -> None:
        super().__init__(host="127.0.0.1", port=0)
        self.calls: List[Tuple[str, Dict[str, Any]]] = []

    def call(self, method: str, params: Optional[Dict[str, Any]] = None) -> Any:
        rec = (method, dict(params) if params is not None else {})
        self.calls.append(rec)
        return {"ok": True, "recorded": rec}

    def last(self) -> Tuple[str, Dict[str, Any]]:
        assert self.calls, "No recorded calls"
        return self.calls[-1]


def _pick_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _build_isolated_env(port: int, user_root: Path) -> Dict[str, str]:
    env = dict(os.environ)
    env["MAI_VALLEY_RPC_PORT"] = str(port)
    env["HOME"] = str(user_root)
    env["XDG_DATA_HOME"] = str(user_root / "xdg_data")
    env["XDG_CONFIG_HOME"] = str(user_root / "xdg_config")
    env["XDG_CACHE_HOME"] = str(user_root / "xdg_cache")
    env["APPDATA"] = str(user_root / "appdata")
    env["LOCALAPPDATA"] = str(user_root / "localappdata")
    return env


def _xz_dist(a: List[float], b: List[float]) -> float:
    return math.hypot(float(a[0]) - float(b[0]), float(a[2]) - float(b[2]))


def verify_offline_wire_contract() -> None:
    assert len(EXPECTED_64_METHODS) == 64, f"Baseline tuple drift: {len(EXPECTED_64_METHODS)}"
    assert len(EXPECTED_ITEM_JOURNAL_11_METHODS) == 11, (
        f"Expected 11 new item/journal methods, got {len(EXPECTED_ITEM_JOURNAL_11_METHODS)}"
    )
    assert len(EXPECTED_75_METHODS) == 75, f"Expected 75 methods in EXPECTED_75_METHODS, got {len(EXPECTED_75_METHODS)}"
    assert set(EXPECTED_64_METHODS) | set(EXPECTED_ITEM_JOURNAL_11_METHODS) == set(EXPECTED_75_METHODS), (
        "EXPECTED_75_METHODS must equal EXPECTED_64_METHODS union EXPECTED_ITEM_JOURNAL_11_METHODS"
    )

    all_methods = MaiValleyClient.ALL_METHODS
    all_methods_set = set(all_methods)
    assert set(EXPECTED_64_METHODS).issubset(all_methods_set), (
        f"Missing historical 64 baseline methods: {set(EXPECTED_64_METHODS) - all_methods_set}"
    )
    assert [m for m in all_methods if m in EXPECTED_64_METHODS] == list(EXPECTED_64_METHODS), (
        "Historical 64 baseline method ordering changed in MaiValleyClient.ALL_METHODS"
    )
    assert len(all_methods) == 75, f"Expected 75 methods, got {len(all_methods)}"
    assert all_methods_set == set(EXPECTED_75_METHODS), (
        f"ALL_METHODS set mismatch: {all_methods_set ^ set(EXPECTED_75_METHODS)}"
    )
    assert all_methods == EXPECTED_75_METHODS, (
        f"ALL_METHODS changed: {all_methods_set ^ set(EXPECTED_75_METHODS)}"
    )

    for method in EXPECTED_75_METHODS:
        if method == "rpc.ping":
            attr = "ping"
        elif method == "rpc.describe":
            attr = "describe"
        else:
            attr = method.replace(".", "_")
        assert callable(getattr(MaiValleyClient, attr, None)), f"Missing SDK wrapper '{attr}' for RPC '{method}'"

    rc = _RecordingClient()

    # world_get_snapshot
    rc.world_get_snapshot()
    assert rc.last() == ("world.get_snapshot", {"include_assets": True})
    rc.world_get_snapshot(include_assets=False)
    assert rc.last() == ("world.get_snapshot", {"include_assets": False})
    rc.world_get_snapshot(include_assets=False, persist_file=True)
    assert rc.last() == ("world.get_snapshot", {"include_assets": False, "persist_file": True})

    # world_query_spatial
    rc.world_query_spatial(1, 2, 4.25)
    assert rc.last() == ("world.query_spatial", {"op": "sphere_query", "center": [1, 0.5, 2], "radius_m": 4.25})
    rc.world_query_spatial(x=1, z=2)
    assert rc.last()[1]["radius_m"] == 5.0
    rc.world_query_spatial("los_check", from_pos=[0, 1.2, -1], to_pos=[0, 1.2, 2], respect_smoke=False)
    assert rc.last() == (
        "world.query_spatial",
        {"op": "los_check", "from": [0.0, 1.2, -1.0], "to": [0.0, 1.2, 2.0], "respect_smoke": False},
    )
    rc.world_query_spatial("sphere_query", center=[1, 0.5, 2], radius_m=4.25)
    assert rc.last() == (
        "world.query_spatial",
        {"op": "sphere_query", "center": [1.0, 0.5, 2.0], "radius_m": 4.25},
    )
    rc.world_query_spatial("ground_height", x=2.5, z=-1.5, ref_y=3.0)
    assert rc.last() == (
        "world.query_spatial",
        {"op": "ground_height", "x": 2.5, "z": -1.5, "ref_y": 3.0},
    )

    # home_export_bundle
    rc.home_export_bundle("alice", "Alice Villa")
    assert rc.last() == ("home.export_bundle", {"owner": {"author_id": "alice", "home_title": "Alice Villa"}})
    rc.home_export_bundle(owner_name="MaiBot", title="Compat Title")
    assert rc.last() == ("home.export_bundle", {"owner": {"author_id": "MaiBot", "home_title": "Compat Title"}})
    rc.home_export_bundle(
        owner={"author_id": "bob", "home_title": "Bob Loft"},
        save_path="user://bob.home.json",
        summary_only=True,
    )
    assert rc.last() == (
        "home.export_bundle",
        {
            "owner": {"author_id": "bob", "home_title": "Bob Loft"},
            "save_path": "user://bob.home.json",
            "summary_only": True,
        },
    )

    # world_emit_custom_event
    rc.world_emit_custom_event("quest_cleared", {"stars": 3})
    assert rc.last() == ("world.emit_custom_event", {"event_name": "quest_cleared", "payload": {"stars": 3}})
    rc.world_emit_custom_event(topic="legacy_topic", payload={"ok": True})
    assert rc.last() == ("world.emit_custom_event", {"event_name": "legacy_topic", "payload": {"ok": True}})

    # asset_invoke_action (target_uid, args, optional request_id)
    rc.asset_invoke_action("lamp_01", "toggle_power")
    assert rc.last() == ("asset.invoke_action", {"target_uid": "lamp_01", "action": "toggle_power"})
    rc.asset_invoke_action("lamp_01", "set_state", {"powered": True}, request_id="req-settle-01")
    assert rc.last() == (
        "asset.invoke_action",
        {
            "target_uid": "lamp_01",
            "action": "set_state",
            "args": {"powered": True},
            "request_id": "req-settle-01",
        },
    )
    rc.asset_invoke_action(inst_uid="lamp_compat_01", action="interact")
    assert rc.last() == ("asset.invoke_action", {"target_uid": "lamp_compat_01", "action": "interact"})

    # resident_navigate_to (target_pos + compat target)
    rc.resident_navigate_to("asya", [3.8, 0.0, 5.1], instant=True, speed_m_s=4.5)
    assert rc.last() == (
        "resident.navigate_to",
        {
            "char_id": "asya",
            "target_pos": [3.8, 0.0, 5.1],
            "instant": True,
            "smooth": True,
            "speed_m_s": 4.5,
        },
    )
    rc.resident_navigate_to("asya", target=[1.0, 0.0, 2.0])
    assert rc.last() == (
        "resident.navigate_to",
        {"char_id": "asya", "target_pos": [1.0, 0.0, 2.0], "instant": False, "smooth": True},
    )

    # Newly wrapped methods
    rc.resident_move_to("asya", [1.0, 0.0, 2.0], instant=True)
    assert rc.last() == (
        "resident.move_to",
        {"char_id": "asya", "target_pos": [1.0, 0.0, 2.0], "instant": True},
    )
    rc.resident_navigate_and_interact("asya", "chair_01", action="sit", instant=True, instant_interact=True)
    assert rc.last() == (
        "resident.navigate_and_interact",
        {
            "char_id": "asya",
            "target_uid": "chair_01",
            "action": "sit",
            "instant": True,
            "instant_interact": True,
        },
    )
    rc.resident_equip_prop("asya", "umbrella", hand_side=1)
    assert rc.last() == ("resident.equip_prop", {"char_id": "asya", "prop_id": "umbrella", "hand_side": 1})
    rc.resident_unequip_prop("asya")
    assert rc.last() == ("resident.unequip_prop", {"char_id": "asya"})
    rc.resident_sit("asya", instant=True)
    assert rc.last() == ("resident.sit", {"char_id": "asya", "instant": True})
    rc.resident_stand("asya", instant=True)
    assert rc.last() == ("resident.stand", {"char_id": "asya", "instant": True})
    rc.resident_hop("asya")
    assert rc.last() == ("resident.hop", {"char_id": "asya"})
    rc.vfx_spawn_transient("smoke_screen", [1, 0, 2], radius_m=2.0, duration_s=8.0, vfx_id="smk_1")
    assert rc.last() == (
        "vfx.spawn_transient",
        {"kind": "smoke_screen", "pos": [1.0, 0.0, 2.0], "radius_m": 2.0, "duration_s": 8.0, "id": "smk_1"},
    )
    rc.asset_add_link("a_01", "b_01", when_signal="on_interacted", do_action="toggle_power", link_id="lnk_1")
    assert rc.last() == (
        "asset.add_link",
        {
            "source_uid": "a_01",
            "target_uid": "b_01",
            "when_signal": "on_interacted",
            "do_action": "toggle_power",
            "id": "lnk_1",
        },
    )
    rc.asset_patch_capabilities(define_instance_capabilities={"a_01": {"tags": ["lighting"]}})
    assert rc.last() == (
        "asset.patch_capabilities",
        {"define_instance_capabilities": {"a_01": {"tags": ["lighting"]}}},
    )
    rc.scene_switch(scene_path="res://scenes_data/02_indoor_cozy_living_room.json")
    assert rc.last() == ("scene.switch", {"scene_path": "res://scenes_data/02_indoor_cozy_living_room.json"})

    # Tracked items & journal wrappers
    rc.item_list(holder_id="asya", kind="book")
    assert rc.last() == ("item.list", {"holder_id": "asya", "kind": "book"})
    rc.item_get("book_01")
    assert rc.last() == ("item.get", {"item_id": "book_01"})
    rc.item_pickup("asya", "book_01")
    assert rc.last() == ("item.pickup", {"char_id": "asya", "item_id": "book_01", "to_hand": True})
    rc.item_stow("asya", "book_01")
    assert rc.last() == ("item.stow", {"char_id": "asya", "item_id": "book_01"})
    rc.item_take_from_backpack("asya", "book_01")
    assert rc.last() == ("item.take_from_backpack", {"char_id": "asya", "item_id": "book_01"})
    rc.item_set_reading_progress("book_01", 0.5, reader_id="asya")
    assert rc.last() == ("item.set_reading_progress", {"item_id": "book_01", "progress": 0.5, "reader_id": "asya"})
    rc.item_move_in_backpack("asya", "book_01", 2)
    assert rc.last() == ("item.move_in_backpack", {"char_id": "asya", "item_id": "book_01", "slot_idx": 2})
    rc.item_sort_backpack("asya")
    assert rc.last() == ("item.sort_backpack", {"char_id": "asya"})
    rc.journal_list(char_id="asya", limit=10, kind="reading")
    assert rc.last() == ("journal.list", {"limit": 10, "char_id": "asya", "kind": "reading"})


def verify_live_godot_contract() -> None:
    port = _pick_free_port()
    with tempfile.TemporaryDirectory(prefix="mai_valley_sdk_contract_") as tmp_dir:
        user_root = Path(tmp_dir)
        env = _build_isolated_env(port, user_root)
        proc = subprocess.Popen(
            [
                str(GODOT_BIN),
                "--headless",
                "--audio-driver",
                "Dummy",
                "--path",
                str(GODOT_DIR),
                "--",
                "--rpc-daemon-test",
                f"--rpc-port={port}",
            ],
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            mv = MaiValleyClient(port=port, timeout=15.0)
            mv.connect(retries=60, retry_delay=0.25)
            with mv:
                ping = mv.ping()
                assert ping.get("pong") is True and int(ping.get("port", -1)) == port, f"Bad ping: {ping}"

                desc = mv.describe()
                methods = desc.get("methods", [])
                methods_set = set(methods)
                assert len(methods) == 75, f"Expected 75 RPC methods, got {len(methods)}"
                assert set(EXPECTED_64_METHODS).issubset(methods_set), (
                    f"Missing historical 64 baseline methods: {set(EXPECTED_64_METHODS) - methods_set}"
                )
                assert methods_set == set(EXPECTED_75_METHODS) and methods_set == set(MaiValleyClient.ALL_METHODS), (
                    f"Method mismatch: {methods_set ^ set(MaiValleyClient.ALL_METHODS)}"
                )

                mv.events_subscribe(["*"])

                # Switch to Scene 2 (indoor room, flat walkable floor & interactive lamps)
                sw2 = mv.scene_switch(2)
                assert sw2.get("ok") is True, f"scene_switch(2) failed: {sw2}"
                scene2_path = str(sw2["scene_path"])
                mv.autonomy_set_enabled(False)

                # 1. world_get_snapshot(include_assets=True vs False)
                snap_full = mv.world_get_snapshot(include_assets=True)
                assert isinstance(snap_full.get("assets"), list) and len(snap_full["assets"]) > 0
                snap_lite = mv.world_get_snapshot(include_assets=False)
                assert "assets" not in snap_lite, (
                    f"Expected server to omit 'assets' when include_assets=False, got keys={list(snap_lite.keys())}"
                )
                assert int(snap_lite.get("asset_count", 0)) == len(snap_full["assets"])

                # 2. world_emit_custom_event (verify real event_name propagation + subscribed notification)
                mv.poll_events(0.05)
                ev_res = mv.world_emit_custom_event("sdk_contract_ping", {"seq": 42, "tag": "phase1"})
                assert ev_res.get("ok") is True and ev_res.get("event_name") == "sdk_contract_ping", (
                    f"world_emit_custom_event mismatch: {ev_res}"
                )
                pushed = mv.poll_events(0.25)
                custom_notifs = [
                    e.get("params", {})
                    for e in pushed
                    if e.get("method") == "event.custom"
                    and e.get("params", {}).get("event_name") == "sdk_contract_ping"
                ]
                assert custom_notifs and custom_notifs[-1].get("payload") == {"seq": 42, "tag": "phase1"}, (
                    f"Did not receive event.custom with sdk_contract_ping; pushed={pushed}"
                )

                # 3. world_query_spatial (ground_height, sphere_query, los_check + smoke, unknown op error)
                gh = mv.world_query_spatial("ground_height", x=0.0, z=1.0, ref_y=2.0)
                assert gh.get("valid") is True and abs(float(gh.get("y", 99.0))) < 0.25, f"ground_height failed: {gh}"

                sp_q = mv.world_query_spatial("sphere_query", center=[0.0, 0.5, 0.0], radius_m=8.0)
                assert isinstance(sp_q.get("entities"), list) and len(sp_q["entities"]) > 0, (
                    f"sphere_query returned no entities in populated room: {sp_q}"
                )

                los_clear = mv.world_query_spatial(
                    "los_check", from_pos=[-1.5, 1.1, 1.8], to_pos=[1.5, 1.1, 1.8], respect_smoke=True
                )
                assert los_clear.get("clear") is True, f"Expected clear indoor LOS: {los_clear}"

                smoke = mv.vfx_spawn_transient(
                    "smoke_screen", pos=[0.0, 0.0, 1.8], radius_m=1.6, duration_s=15.0, vfx_id="sdk_smoke_01"
                )
                assert smoke.get("ok") is True and smoke.get("vfx_id") == "sdk_smoke_01", f"Smoke VFX failed: {smoke}"

                # Wait a beat for physics shape registration then verify respect_smoke=True vs False
                mv.poll_events(0.15)
                los_smoked = mv.world_query_spatial(
                    "los_check", from_pos=[-1.5, 1.1, 1.8], to_pos=[1.5, 1.1, 1.8], respect_smoke=True
                )
                los_ignore_smoke = mv.world_query_spatial(
                    "los_check", from_pos=[-1.5, 1.1, 1.8], to_pos=[1.5, 1.1, 1.8], respect_smoke=False
                )
                assert los_smoked.get("clear") is False and los_smoked.get("blocked_by_kind") == "vision_occluder", (
                    f"Expected smoke to block LOS when respect_smoke=True: {los_smoked}"
                )
                assert los_ignore_smoke.get("clear") is True, (
                    f"Expected LOS clear when respect_smoke=False: {los_ignore_smoke}"
                )

                bad_op_err: Optional[MaiValleyRpcError] = None
                try:
                    mv.world_query_spatial("nonexistent_op")
                except MaiValleyRpcError as exc:
                    bad_op_err = exc
                assert bad_op_err is not None and bad_op_err.code == -32602, (
                    f"Expected -32602 error for unknown spatial op, got: {bad_op_err}"
                )

                # 4. home_export_bundle (author_id/home_title, owner_name/title compat, summary_only, save_path)
                bundle = mv.home_export_bundle(author_id="sdk_tester", home_title="SDK Contract Home")
                assert bundle.get("schema") == "mai_valley_home_bundle_v2"
                v1_bundle = mv.home_export_bundle(author_id="sdk_v1", home_title="V1 Compat", version=1)
                assert v1_bundle.get("schema") == "mai_valley_home_bundle_v1"
                assert mv.cas_stats().get("ok") is True
                assert mv.cas_has_blobs([]).get("missing_count") == 0
                assert bundle.get("owner") == {"author_id": "sdk_tester", "home_title": "SDK Contract Home"}, (
                    f"home_export_bundle owner mismatch: {bundle.get('owner')}"
                )

                compat_summary = mv.home_export_bundle(
                    owner_name="LegacyBot",
                    title="Legacy Compat Home",
                    save_path="user://sdk_contract_export.home.json",
                    summary_only=True,
                )
                assert compat_summary.get("ok") is True and "scene" not in compat_summary
                assert compat_summary.get("owner") == {
                    "author_id": "LegacyBot",
                    "home_title": "Legacy Compat Home",
                }, f"Compat owner mismatch: {compat_summary.get('owner')}"
                assert compat_summary.get("saved_to") == "user://sdk_contract_export.home.json"

                bad_save = mv.home_export_bundle(save_path="res://should_not_write.json", summary_only=True)
                assert bad_save.get("ok") is False and bad_save.get("reason") == "export_failed", (
                    f"Expected res:// save_path rejection: {bad_save}"
                )

                # Verify bundle_path visit works, guest_world rejects request_id settlement, & switch back via scene_path
                visit_from_file = mv.home_visit_bundle(bundle_path="user://sdk_contract_export.home.json")
                assert visit_from_file.get("ok") is True, f"home_visit_bundle(bundle_path=...) failed: {visit_from_file}"
                guest_snap = mv.world_get_snapshot(include_assets=True)
                guest_uid = str(guest_snap["assets"][0]["inst_uid"])
                guest_settle = mv.asset_invoke_action(guest_uid, "interact", request_id="sdk-guest-reject-01")
                assert guest_settle.get("ok") is False and guest_settle.get("reason") == "guest_world", (
                    f"Expected guest_world rejection for request_id in guest scene: {guest_settle}"
                )

                bad_sw = mv.scene_switch(-1)
                assert bad_sw.get("ok") is False and bad_sw.get("reason") == "scene_load_failed", (
                    f"Expected scene_load_failed for invalid scene_idx: {bad_sw}"
                )

                sw_back = mv.scene_switch(scene_path=scene2_path)
                assert sw_back.get("ok") is True and sw_back.get("scene_path") == scene2_path, (
                    f"scene_switch(scene_path=...) failed: {sw_back}"
                )
                mv.autonomy_set_enabled(False)

                # 5. asset_invoke_action (target_uid, args, and optional request_id retryable settlement)
                sp_lamp = mv.asset_spawn("prop_table_lamp", pos=[0.2, 0.0, 1.4], rot_y=0.0)
                assert sp_lamp.get("ok") is True, f"Spawn lamp failed: {sp_lamp}"
                lamp_uid = str(sp_lamp["inst_uid"])

                sp_lamp2 = mv.asset_spawn("prop_table_lamp", pos=[1.0, 0.0, 1.4], rot_y=0.0)
                assert sp_lamp2.get("ok") is True, f"Spawn second lamp failed: {sp_lamp2}"
                lamp2_uid = str(sp_lamp2["inst_uid"])

                patch_res = mv.asset_patch_capabilities(
                    define_instance_capabilities={lamp2_uid: {"tags": ["lighting", "sdk_patched"]}}
                )
                assert patch_res.get("ok") is True and any(lamp2_uid in step for step in patch_res.get("applied", [])), (
                    f"asset_patch_capabilities failed: {patch_res}"
                )

                link_res = mv.asset_add_link(
                    lamp_uid,
                    lamp2_uid,
                    when_signal="on_power_on",
                    do_action="turn_on",
                    link_id="lnk_sdk_contract_01",
                )
                assert link_res.get("ok") is True and link_res.get("link", {}).get("id") == "lnk_sdk_contract_01", (
                    f"asset_add_link failed: {link_res}"
                )

                # Standard invoke without request_id
                set_off = mv.asset_invoke_action(lamp_uid, "set_state", {"powered": False})
                assert set_off.get("ok") is True and set_off.get("target_uid") == lamp_uid
                assert set_off.get("state", {}).get("powered") is False, f"set_state failed: {set_off}"
                set_off2 = mv.asset_invoke_action(lamp2_uid, "set_state", {"powered": False})
                assert set_off2.get("ok") is True and set_off2.get("state", {}).get("powered") is False

                # Settled invoke with request_id (should also trigger linked lamp2)
                mv.poll_events(0.05)
                req_id = "sdk-settle-lamp-001"
                first_settle = mv.asset_invoke_action(lamp_uid, "toggle_power", request_id=req_id)
                assert first_settle.get("ok") is True, f"First settled invoke failed: {first_settle}"
                assert first_settle.get("request_id") == req_id
                assert first_settle.get("replayed", False) is False
                assert first_settle.get("state", {}).get("powered") is True, f"Expected powered=True: {first_settle}"

                settled_evs = mv.poll_events(0.25)
                assert any(
                    e.get("method") == "event.action_settled" and e.get("params", {}).get("request_id") == req_id
                    for e in settled_evs
                ), f"Expected event.action_settled for {req_id}; got: {settled_evs}"
                assert any(
                    e.get("method") == "event.linkage_fired" and e.get("params", {}).get("request_id") == req_id
                    for e in settled_evs
                ), f"Expected event.linkage_fired with request_id {req_id}; got: {settled_evs}"

                # Retry identical request_id -> must replay without toggling powered back to False or re-firing events
                replay_settle = mv.asset_invoke_action(lamp_uid, "toggle_power", request_id=req_id)
                assert replay_settle.get("ok") is True and replay_settle.get("replayed") is True, (
                    f"Expected idempotent replay: {replay_settle}"
                )
                assert replay_settle.get("state", {}).get("powered") is True, (
                    f"Replay mutated state unexpectedly: {replay_settle}"
                )
                replay_evs = mv.poll_events(0.15)
                assert not any(e.get("method") == "event.action_settled" for e in replay_evs), (
                    f"Replay should not re-emit action_settled: {replay_evs}"
                )

                # Conflicting action on same request_id -> request_id_conflict
                conflict_settle = mv.asset_invoke_action(
                    lamp_uid, "set_state", {"powered": False}, request_id=req_id
                )
                assert conflict_settle.get("ok") is False and conflict_settle.get("reason") == "request_id_conflict", (
                    f"Expected request_id_conflict: {conflict_settle}"
                )

                # Empty request_id -> invalid_request_id
                empty_req = mv.asset_invoke_action(lamp_uid, "toggle_power", request_id="")
                assert empty_req.get("ok") is False and empty_req.get("reason") == "invalid_request_id", (
                    f"Expected invalid_request_id: {empty_req}"
                )

                # 6. resident_navigate_to (target_pos real arrival) + resident_move_to + prop/emote/hop wrappers
                snap_res = mv.world_get_snapshot(include_assets=False)
                residents = snap_res.get("residents", [])
                assert residents, f"No residents in Scene 2: {snap_res}"
                cid = str(residents[0]["char_id"])

                target_pt = [1.4, 0.0, 2.2]
                nav_res = mv.resident_navigate_to(cid, target_pos=target_pt, instant=True)
                assert nav_res.get("ok") is True, f"resident_navigate_to failed: {nav_res}"
                snap_post_nav = mv.world_get_snapshot(include_assets=False)
                res_after = next(r for r in snap_post_nav["residents"] if r["char_id"] == cid)
                assert _xz_dist(res_after["pos"], target_pt) <= 0.65, (
                    f"Resident {cid} did not reach {target_pt}; actual={res_after['pos']}"
                )

                move_pt = [0.6, 0.0, 2.4]
                mv_res = mv.resident_move_to(cid, move_pt, instant=True)
                assert mv_res.get("ok") is True, f"resident_move_to failed: {mv_res}"
                snap_post_move = mv.world_get_snapshot(include_assets=False)
                res_moved = next(r for r in snap_post_move["residents"] if r["char_id"] == cid)
                assert _xz_dist(res_moved["pos"], move_pt) <= 0.65, (
                    f"Resident {cid} did not move to {move_pt}; actual={res_moved['pos']}"
                )

                em_r = mv.resident_emote(cid, emote="happy", text="SDK OK", duration_s=4.0)
                assert em_r.get("ok") is True
                eq_r = mv.resident_equip_prop(cid, "tea_cup")
                assert eq_r.get("ok") is True and eq_r.get("equipped_prop") == "tea_cup"
                un_r = mv.resident_unequip_prop(cid)
                assert un_r.get("ok") is True and un_r.get("equipped_prop") == ""
                hop_r = mv.resident_hop(cid)
                assert hop_r.get("ok") is True

                mv.asset_remove(lamp2_uid, record_undo=False)
                mv.asset_remove(lamp_uid, record_undo=False)

                print(
                    f"SDK_CONTRACT_PASS port={port} methods={len(methods)} "
                    f"include_assets_false=ok spatial_ops=3 custom_event=ok "
                    f"home_export_owner=ok invoke_action_settle_replay=ok "
                    f"resident_nav_pos={res_after['pos']}"
                )
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


def main() -> int:
    verify_offline_wire_contract()
    print("SDK_OFFLINE_WIRE_CONTRACT_PASS methods=75")
    verify_live_godot_contract()
    print("SDK_CONTRACT_ALL_PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
