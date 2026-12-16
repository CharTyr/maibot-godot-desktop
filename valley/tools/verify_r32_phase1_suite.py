#!/usr/bin/env python3
"""Mai Valley v3 · r32 Phase 1 Live ACP JSON-RPC 2.0 Verification Suite (75 methods).
Verifies:
  1. 75-method RPC discovery (64 baseline + 10 item.* + journal.list) & MaiValleyClient SDK parity.
  2. resident.list_catalog (4 official v2 single-track characters, strict_height_px == 46).
  3. resident.validate_pack (rejects 48px wrong height & #000000 pure black; accepts valid 46px pack).
  4. resident.register_custom + resident.spawn + resident.equip_prop + resident.navigate_to
     using `target_pos` with real arrival verification (snapshot pos + navigation_completed event).
  5. home.export_bundle (owner metadata & embedded_residents) -> home.visit_bundle roundtrip ->
     guest-only OC / unknown-OC proxy / guest-only blueprint isolation & purge on scene.switch,
     with isolated user data directory & ephemeral RPC port.
"""

from __future__ import annotations

import base64
import copy
import math
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path
from typing import Any, Dict, List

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

from mai_valley_acp_sdk import MaiValleyClient  # noqa: E402
from verify_sdk_contract import (  # noqa: E402
    EXPECTED_64_METHODS,
    EXPECTED_75_METHODS,
    EXPECTED_ITEM_JOURNAL_11_METHODS,
)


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


def _encode_rgba_png(w: int, h: int, rows: List[bytearray]) -> bytes:
    def _chunk(chunk_type: bytes, data: bytes) -> bytes:
        return (
            struct.pack("!I", len(data))
            + chunk_type
            + data
            + struct.pack("!I", zlib.crc32(chunk_type + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack("!IIBBBBB", w, h, 8, 6, 0, 0, 0)
    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    return b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", ihdr) + _chunk(b"IDAT", zlib.compress(raw)) + _chunk(b"IEND", b"")


def _build_png_b64(
    w: int,
    h: int,
    body_rgb=(110, 178, 138),
    outline_rgb=(66, 42, 45),
    grounded: bool = True,
) -> str:
    rows = [bytearray(w * 4) for _ in range(h)]

    def _set_px(x: int, y: int, rgba: tuple[int, int, int, int]) -> None:
        off = x * 4
        rows[y][off : off + 4] = bytes(rgba)

    cx = w // 2
    for y in range(2, min(h - 6, 39)):
        hw = 7 if y < 22 else 6
        for x in range(cx - hw, cx + hw + 1):
            edge = x in (cx - hw, cx + hw) or y in (2, min(h - 6, 39) - 1)
            _set_px(x, y, (*outline_rgb, 255) if edge else (*body_rgb, 255))
    boot_bot = (h - 1) if grounded else (h - 3)
    for x0, x1 in ((cx - 5, cx - 2), (cx + 2, cx + 5)):
        for y in range(max(2, boot_bot - 4), boot_bot + 1):
            for x in range(x0, x1 + 1):
                edge = x in (x0, x1) or y == boot_bot
                _set_px(x, y, (*outline_rgb, 255) if edge else (92, 62, 54, 255))
    return base64.b64encode(_encode_rgba_png(w, h, rows)).decode("ascii")


def _xz_dist(a: List[float], b: List[float]) -> float:
    return math.hypot(float(a[0]) - float(b[0]), float(a[2]) - float(b[2]))


def _find_resident(snap: Dict[str, Any], char_id: str) -> Dict[str, Any]:
    for r in snap.get("residents", []):
        if r.get("char_id") == char_id:
            return r
    raise AssertionError(f"Resident '{char_id}' not found in snapshot: {snap.get('residents', [])}")


def _catalog_by_id(cat_res: Dict[str, Any]) -> Dict[str, Dict[str, Any]]:
    return {str(ch["id"]): ch for ch in cat_res.get("characters", []) if isinstance(ch, dict) and "id" in ch}


def _find_persisted_character_dirs(user_root: Path) -> List[Path]:
    found: List[Path] = []
    for p in user_root.rglob("characters"):
        if p.is_dir():
            for child in p.iterdir():
                found.append(child)
    return found


def run_suite() -> None:
    port = _pick_free_port()
    with tempfile.TemporaryDirectory(prefix="mai_valley_r32_userdata_") as tmp_dir:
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
                assert ping.get("pong") is True and int(ping.get("port", -1)) == port, f"Unexpected ping: {ping}"

                desc = mv.describe()
                methods = desc.get("methods", [])
                method_set = set(methods)
                assert len(methods) == 75, f"Expected 75 RPC methods, got {len(methods)}"
                assert set(EXPECTED_64_METHODS).issubset(method_set), (
                    f"Missing baseline 64 RPC methods: {set(EXPECTED_64_METHODS) - method_set}"
                )
                assert set(EXPECTED_ITEM_JOURNAL_11_METHODS).issubset(method_set), (
                    f"Missing 11 item/journal RPC methods: {set(EXPECTED_ITEM_JOURNAL_11_METHODS) - method_set}"
                )
                assert method_set == set(EXPECTED_75_METHODS), (
                    f"Expected 75 RPC methods mismatch: {method_set ^ set(EXPECTED_75_METHODS)}"
                )
                assert set(MaiValleyClient.ALL_METHODS) == method_set, (
                    f"SDK mismatch: {set(MaiValleyClient.ALL_METHODS) ^ method_set}"
                )

                mv.events_subscribe(["*"])

                cat_res = mv.resident_list_catalog()
                assert cat_res["ok"] is True and cat_res["strict_height_px"] == 46 and cat_res["count"] >= 4

                # Path traversal & invalid spawn position guards over RPC
                trav_val = mv.resident_validate_pack(dir_path="user://characters/../escape")
                assert trav_val["ok"] is False and trav_val.get("reason") == "unsafe_dir_path"
                trav_reg = mv.resident_register_custom(dir_path="/etc")
                assert trav_reg["ok"] is False and trav_reg.get("reason") == "unsafe_dir_path"
                bad_sp = mv.resident_spawn("marina", [999.0, 0.0, 0.0])
                assert bad_sp["ok"] is False and bad_sp.get("reason") == "invalid_position"

                # Negative validation over RPC: 48px height rejected
                bad_48_b64 = _build_png_b64(36, 48)
                val_bad = mv.resident_validate_pack(
                    spec={"id": "rpc_tall_48"},
                    textures_b64={"front": bad_48_b64},
                )
                assert val_bad["ok"] is False and val_bad["checks"]["02_height_locked_46px"] is False

                # Valid 46px OC with #000000 outline: rejected in strict validate, accepted & sanitized in register_custom
                raw_black_b64 = _build_png_b64(36, 46, outline_rgb=(0, 0, 0))
                val_strict_blk = mv.resident_validate_pack(
                    spec={"id": "rpc_herb_oc"},
                    textures_b64={"front": raw_black_b64},
                    strict_pure_black=True,
                )
                assert val_strict_blk["ok"] is False and val_strict_blk["pure_black_px"] > 0

                reg_ok = mv.resident_register_custom(
                    spec={
                        "id": "rpc_herb_oc",
                        "name": "草药学徒OC",
                        "umbrella_ramp": "fabric_teal",
                        "hand_side": 1,
                        "persona": {"fav_roles": ["study_craft", "rest_seat"], "drink": "tea_cup"},
                    },
                    textures_b64={"front": raw_black_b64},
                    persist=False,
                    auto_sanitize_black=True,
                )
                assert reg_ok["ok"] is True and reg_ok["pure_black_sanitized"] > 0, f"Register failed: {reg_ok}"

                # Spawn into Scene 07, disable autonomy to avoid interference, equip umbrella, navigate with target_pos
                sw_home = mv.scene_switch(6)
                assert sw_home["ok"] is True, f"scene.switch(6) failed: {sw_home}"
                home_scene_path = str(sw_home["scene_path"])
                mv.autonomy_set_enabled(False)

                spawn_pos = [5.2, 0.0, 5.4]
                sp_ok = mv.resident_spawn("rpc_herb_oc", spawn_pos)
                assert sp_ok["ok"] is True and sp_ok["char_id"] == "rpc_herb_oc", f"Spawn failed: {sp_ok}"

                eq_ok = mv.resident_equip_prop("rpc_herb_oc", "umbrella")
                assert eq_ok["ok"] is True and eq_ok["equipped_prop"] == "umbrella", f"Equip failed: {eq_ok}"

                mv.poll_events(0.05)  # drain prior notifications
                nav_target = [3.8, 0.0, 5.1]
                nav_ok = mv.resident_navigate_to("rpc_herb_oc", target_pos=nav_target, instant=True)
                assert nav_ok["ok"] is True and nav_ok.get("cross_scene") is False, f"Navigate failed: {nav_ok}"
                waypoints = nav_ok.get("waypoints", [])
                assert len(waypoints) >= 1, f"Missing waypoints: {nav_ok}"
                assert _xz_dist(waypoints[-1], nav_target) <= 0.65, (
                    f"Path end {waypoints[-1]} did not target {nav_target} (possible target vs target_pos bug)"
                )

                nav_events = mv.poll_events(0.25)
                nav_completed = [
                    ev.get("params", {})
                    for ev in nav_events
                    if ev.get("method") == "event.resident_navigation_completed"
                    and ev.get("params", {}).get("char_id") == "rpc_herb_oc"
                ]
                assert nav_completed, f"Missing resident_navigation_completed event; got: {nav_events}"
                assert nav_completed[-1].get("arrived") is True, f"Navigation did not arrive: {nav_completed[-1]}"
                assert _xz_dist(nav_completed[-1]["pos"], nav_target) <= 0.65, (
                    f"Event arrival pos {nav_completed[-1]['pos']} too far from target_pos {nav_target}"
                )

                snap_after_nav = mv.world_get_snapshot(include_assets=False)
                herb_after_nav = _find_resident(snap_after_nav, "rpc_herb_oc")
                arrived_pos = herb_after_nav["pos"]
                assert _xz_dist(arrived_pos, nav_target) <= 0.65, (
                    f"Snapshot pos {arrived_pos} did not reach target_pos {nav_target}"
                )
                assert _xz_dist(arrived_pos, spawn_pos) >= 0.8, (
                    f"Resident did not meaningfully move from spawn {spawn_pos}: {arrived_pos}"
                )
                assert _xz_dist(arrived_pos, [0.0, 0.0, 0.0]) > 2.0, (
                    f"Resident fell back near origin {arrived_pos} instead of {nav_target}"
                )
                assert herb_after_nav.get("walking") is False, f"Resident still walking after instant arrival: {herb_after_nav}"
                assert herb_after_nav.get("equipped_prop") == "umbrella", f"Lost prop after nav: {herb_after_nav}"

                # 5A. Export portable home bundle via fixed SDK wrapper & verify roundtrip visit
                exported_v2 = mv.home_export_bundle(author_id="rpc_agent", home_title="OC串门测试")
                assert exported_v2.get("schema") == "mai_valley_home_bundle_v2", f"Bad v2 schema: {exported_v2.keys()}"
                assert len(exported_v2.get("resident_manifest", {})) >= 1, "Expected CAS resident_manifest in v2"
                exported = mv.home_export_bundle(author_id="rpc_agent", home_title="OC串门测试", version=1)
                assert exported.get("schema") == "mai_valley_home_bundle_v1", f"Bad schema: {exported.keys()}"
                assert exported.get("owner") == {
                    "author_id": "rpc_agent",
                    "home_title": "OC串门测试",
                }, f"Owner metadata not propagated: {exported.get('owner')}"
                assert "rpc_herb_oc" in exported.get("embedded_residents", {}), (
                    "Exported bundle missing embedded_residents['rpc_herb_oc']"
                )

                visit_self = mv.home_visit_bundle(exported, persist_custom_blueprints=False)
                assert visit_self.get("ok") is True, f"home.visit_bundle roundtrip failed: {visit_self}"
                assert visit_self.get("zero_dropped") is True, f"Roundtrip dropped blocks: {visit_self}"
                snap_visit_self = mv.world_get_snapshot(include_assets=False)
                assert str(snap_visit_self.get("scene_path", "")).startswith("guest://rpc_agent/"), (
                    f"Expected guest:// scene path, got: {snap_visit_self.get('scene_path')}"
                )
                herb_in_guest = _find_resident(snap_visit_self, "rpc_herb_oc")
                assert _xz_dist(herb_in_guest["pos"], arrived_pos) <= 0.65, (
                    f"Roundtrip guest resident pos mismatch: {herb_in_guest['pos']} vs {arrived_pos}"
                )

                # 5B. Construct remote friend bundle with guest-only OC, unknown remote OC proxy, & guest-only blueprint
                remote_bundle = copy.deepcopy(exported)
                remote_bundle["owner"] = {"author_id": "remote_friend", "home_title": "远端访客隔离测试"}
                guest_oc_pack = copy.deepcopy(exported["embedded_residents"]["rpc_herb_oc"])
                guest_oc_pack["spec"]["id"] = "rpc_guest_only_oc"
                guest_oc_pack["spec"]["name"] = "访客专属OC"
                remote_bundle["embedded_residents"] = {"rpc_guest_only_oc": guest_oc_pack}

                guest_bp_id = "ugc_guest_only_lantern_r32"
                remote_bundle.setdefault("embedded_blueprints", {})[guest_bp_id] = {
                    "id": guest_bp_id,
                    "label": "访客临时石灯",
                    "category": "ugc_procedural",
                    "archetype": "ugc_primitive_assembly",
                    "mount": "ground",
                    "primitives": [
                        {"kind": "chamfer_box", "size": [0.45, 0.90, 0.45], "pos": [0.0, 0.45, 0.0], "ramp": "stone_warm"}
                    ],
                }
                remote_bundle["scene"].setdefault("blocks", []).append(
                    {
                        "id": guest_bp_id,
                        "inst_uid": "guest_lantern_01",
                        "pos": [2.2, 0.0, 4.6],
                        "rot_y": 0.0,
                    }
                )
                remote_refs: List[Dict[str, Any]] = []
                for ref in remote_bundle["scene"].get("residents_ref", []):
                    rc = copy.deepcopy(ref)
                    if rc.get("char_id") == "rpc_herb_oc" or str(rc.get("sprite", "")).startswith("rpc_herb_oc"):
                        rc["char_id"] = "rpc_guest_only_oc"
                        rc["sprite"] = "rpc_guest_only_oc_front.png"
                    remote_refs.append(rc)
                remote_refs.append(
                    {
                        "char_id": "rpc_unknown_remote_oc",
                        "name": "未携带贴图远端旅人",
                        "pos": [4.5, 0.0, 4.6],
                        "sprite": "rpc_unknown_remote_oc_front.png",
                    }
                )
                remote_bundle["scene"]["residents_ref"] = remote_refs

                visit_remote = mv.home_visit_bundle(remote_bundle, persist_custom_blueprints=False)
                assert visit_remote.get("ok") is True, f"Remote guest visit failed: {visit_remote}"
                assert visit_remote.get("zero_dropped") is True, f"Remote guest visit dropped blocks: {visit_remote}"
                assert "rpc_guest_only_oc" in visit_remote.get("registered_residents", []), (
                    f"Guest-only OC not registered during visit: {visit_remote}"
                )
                assert "rpc_unknown_remote_oc" in visit_remote.get("synthesized_resident_proxies", []), (
                    f"Missing remote OC proxy not synthesized: {visit_remote}"
                )
                assert guest_bp_id in visit_remote.get("registered_blueprints", []), (
                    f"Guest-only blueprint not registered during visit: {visit_remote}"
                )

                cat_during = mv.resident_list_catalog()
                chars_during = _catalog_by_id(cat_during)
                assert "rpc_guest_only_oc" in chars_during and chars_during["rpc_guest_only_oc"].get("source") == "guest", (
                    f"Expected guest source for rpc_guest_only_oc: {chars_during.get('rpc_guest_only_oc')}"
                )
                assert "rpc_unknown_remote_oc" in chars_during, "Missing synthesized proxy in catalog during visit"
                assert chars_during["rpc_unknown_remote_oc"].get("source") == "guest"
                assert chars_during["rpc_unknown_remote_oc"].get("is_guest_proxy") is True
                assert "rpc_guest_only_oc" in cat_during.get("active_scene_residents", [])
                assert "rpc_unknown_remote_oc" in cat_during.get("active_scene_residents", [])
                assert mv.blueprint_get(guest_bp_id).get("ok") is True, "Guest blueprint unavailable during visit"

                # Must NOT write guest characters into isolated user://characters/
                persisted_during = _find_persisted_character_dirs(user_root)
                assert not persisted_during, f"Guest visit polluted user://characters/: {persisted_during}"

                # 5C. Leave guest home via scene.switch -> verify full guest purge & local home restoration
                sw_back = mv.scene_switch(6)
                assert sw_back.get("ok") is True and sw_back.get("scene_path") == home_scene_path, (
                    f"Return to local Scene 07 failed: {sw_back}"
                )

                cat_after = mv.resident_list_catalog(rescan_user_dir=True)
                chars_after = _catalog_by_id(cat_after)
                assert "rpc_guest_only_oc" not in chars_after, (
                    f"Guest OC leaked into catalog after leaving guest home: {chars_after.get('rpc_guest_only_oc')}"
                )
                assert "rpc_unknown_remote_oc" not in chars_after, (
                    f"Guest proxy leaked into catalog after leaving guest home: {chars_after.get('rpc_unknown_remote_oc')}"
                )
                assert "rpc_guest_only_oc" not in cat_after.get("active_scene_residents", [])
                assert "rpc_unknown_remote_oc" not in cat_after.get("active_scene_residents", [])
                assert "rpc_herb_oc" in chars_after and chars_after["rpc_herb_oc"].get("source") == "user", (
                    f"Local user OC damaged after guest visit: {chars_after.get('rpc_herb_oc')}"
                )

                spawn_purged = mv.resident_spawn("rpc_guest_only_oc", [5.0, 0.0, 5.0])
                assert spawn_purged.get("ok") is False and spawn_purged.get("reason") == "unknown_character", (
                    f"Purged guest OC should not be spawnable: {spawn_purged}"
                )
                bp_purged = mv.blueprint_get(guest_bp_id)
                assert bp_purged.get("ok") is False, f"Guest blueprint leaked after leaving guest home: {bp_purged}"

                snap_back = mv.world_get_snapshot(include_assets=False)
                assert snap_back.get("scene_path") == home_scene_path
                herb_restored = _find_resident(snap_back, "rpc_herb_oc")
                assert _xz_dist(herb_restored["pos"], arrived_pos) <= 0.65, (
                    f"Local home resident state was not preserved across guest visit: {herb_restored['pos']} vs {arrived_pos}"
                )
                assert herb_restored.get("equipped_prop") == "umbrella", (
                    f"Local home resident prop not preserved across guest visit: {herb_restored}"
                )
                assert not _find_persisted_character_dirs(user_root), (
                    f"Unexpected persisted character dirs: {_find_persisted_character_dirs(user_root)}"
                )

                print(
                    f"R32_PHASE1_RPC_PASS port={port} methods={len(methods)} "
                    f"arrived_pos={arrived_pos} "
                    f"embedded_residents={list(exported['embedded_residents'].keys())} "
                    f"guest_registered={visit_remote['registered_residents']} "
                    f"guest_proxies={visit_remote['synthesized_resident_proxies']}"
                )
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


if __name__ == "__main__":
    run_suite()
