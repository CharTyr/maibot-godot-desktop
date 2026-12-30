#!/usr/bin/env python3
"""Offline unit tests for the MaiBot 1.x MaiValley Companion plugin & bridge."""

from __future__ import annotations

import asyncio
import json
import re
import socket
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from typing import Any, Dict, List

PLUGIN_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PLUGIN_ROOT.parent))

from maivalley_companion.bridge import (  # noqa: E402
    BridgeConfig,
    MaiValleyCompanionBridge,
)
from maivalley_companion.plugin import (  # noqa: E402
    DEFAULT_CONFIG,
    create_plugin,
    parse_stream_spec,
    three_way_merge,
)


class _MockGatewayServer:
    """In-process NDJSON JSON-RPC 2.0 loopback mock implementing IsleResidentGateway rules."""

    def __init__(self) -> None:
        self.token = "mvr_test_token_clover"
        self.allow_observe = True
        self.allow_actions = False
        self.external_lease_held = False
        self.player_priority = False
        self.fishing_spots = [{"x": 18, "z": 22}]
        self.can_talk = True
        self.scene_override: Dict[str, Any] = {}
        self.calls: List[Dict[str, Any]] = []
        self.active_leases: Dict[str, str] = {}
        self.proactive_events: List[Dict[str, Any]] = []

        self._srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self._srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self._srv.bind(("127.0.0.1", 0))
        self.port = self._srv.getsockname()[1]
        self._srv.listen(8)
        self._srv.settimeout(0.2)
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._serve, daemon=True)
        self._thread.start()

    def close(self) -> None:
        self._stop.set()
        try:
            self._srv.close()
        except OSError:
            pass
        self._thread.join(timeout=2.0)

    def _serve(self) -> None:
        while not self._stop.is_set():
            try:
                conn, _ = self._srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle_conn, args=(conn,), daemon=True).start()

    def _handle_conn(self, conn: socket.socket) -> None:
        buf = bytearray()
        conn_state: Dict[str, Any] = {"authed": False, "lease_id": "", "client_kind": "agent"}
        try:
            conn.settimeout(0.5)
            while not self._stop.is_set():
                try:
                    chunk = conn.recv(65536)
                except socket.timeout:
                    continue
                if not chunk:
                    break
                buf.extend(chunk)
                while True:
                    nl = buf.find(b"\n")
                    if nl == -1:
                        break
                    line = bytes(buf[:nl]).decode("utf-8").strip()
                    del buf[: nl + 1]
                    if not line:
                        continue
                    req = json.loads(line)
                    resp = self._dispatch(req, conn_state)
                    conn.sendall((json.dumps(resp, ensure_ascii=False) + "\n").encode("utf-8"))
        finally:
            if conn_state.get("lease_id"):
                self.active_leases.pop(conn_state["lease_id"], None)
            try:
                conn.close()
            except OSError:
                pass

    def _ok(self, rid: Any, result: Any) -> Dict[str, Any]:
        return {"jsonrpc": "2.0", "id": rid, "result": result}

    def _err(self, rid: Any, code: int, msg: str, reason: str) -> Dict[str, Any]:
        return {"jsonrpc": "2.0", "id": rid, "error": {"code": code, "message": msg, "data": {"reason": reason}}}

    def _dispatch(self, req: Dict[str, Any], st: Dict[str, Any]) -> Dict[str, Any]:
        rid = req.get("id")
        method = str(req.get("method", ""))
        params = req.get("params", {}) or {}
        self.calls.append({"method": method, "params": params})

        if method == "session.authenticate":
            if params.get("token") != self.token:
                return self._err(rid, -32001, "Invalid token", "invalid_token")
            acq = bool(params.get("acquire_lease", True))
            ck = str(params.get("client_kind", "agent"))
            st["authed"] = True
            st["client_kind"] = ck
            if not acq:
                if ck == "maibot_companion" and not self.allow_observe:
                    return self._err(rid, -32011, "Observe disabled", "companion_observe_not_authorized")
                return self._ok(rid, {"ok": True, "char_id": "clover", "lease_id": "", "read_only": True, "world_epoch": 3})
            if ck == "maibot_companion" and not self.allow_actions:
                return self._err(rid, -32012, "Actions disabled", "companion_action_not_authorized")
            if self.external_lease_held:
                return self._err(rid, -32004, "Lease held", "lease_held")
            lid = f"lease_{len(self.calls)}"
            st["lease_id"] = lid
            self.active_leases[lid] = ck
            return self._ok(rid, {"ok": True, "char_id": "clover", "lease_id": lid, "read_only": False, "world_epoch": 3})

        if method == "session.release":
            lid = str(params.get("lease_id", ""))
            self.active_leases.pop(lid, None)
            if st.get("lease_id") == lid:
                st["lease_id"] = ""
            return self._ok(rid, {"ok": True, "released": True})

        if method == "self.observe":
            if st.get("client_kind") == "maibot_companion" and not self.allow_observe:
                return self._err(rid, -32011, "Observe disabled", "companion_observe_not_authorized")
            st["observed_gen"] = int(getattr(self, "control_gen", 0))
            return self._ok(
                rid,
                {
                    "ok": True,
                    "isle": {
                        "name": "麦麦",
                        "day_key": 7,
                        "region": "island",
                        "in_cabin": False,
                        "cell": [16, 20],
                        "control_gen": int(getattr(self, "control_gen", 0)),
                        "scene": self.scene_override or {"place": "海滩南岸", "activity": "漫步", "can_talk": self.can_talk},
                        "fishing_state": "idle",
                        "fishing_spots": list(self.fishing_spots),
                        "wallet": {"pocket_bells": 1200, "miles": 450},
                        "inventory": [{"id": "fish_sea_bass", "qty": 2}, {}, None], "names": {"fish_sea_bass": "鲈鱼"},
                        "unwatered_flowers_count": 3,
                        "unwatered_crops_count": 1,
                        "mailbox": {"unread": 1},
                        "companion_permissions": {
                            "allow_observe": self.allow_observe,
                            "allow_game_actions": self.allow_actions,
                        },
                        "journal": [{"id": 9, "stamp": "09:15", "kind": "fish", "summary": "钓到一条大鲈鱼"}],
                    },
                },
            )

        if method == "self.activity":
            return self._ok(
                rid,
                {
                    "ok": True,
                    "isle_activity": {
                        "current": {},
                        "recent": [{"action_id": "act_1", "state": "done", "phase": "done"}],
                    },
                },
            )

        if method == "events.read":
            cursor = int(params.get("cursor", 0))
            evs = [e for e in self.proactive_events if int(e["cursor"]) > cursor]
            nxt = max([cursor] + [int(e["cursor"]) for e in evs])
            return self._ok(rid, {"ok": True, "events": evs, "cursor": nxt,
                                  "stream_id": getattr(self, "stream_id", "first"),
                                  "latest_cursor": max((e["cursor"] for e in self.proactive_events), default=0)})

        if method == "action.submit":
            if not st.get("lease_id"):
                return self._err(rid, -32005, "Lease required", "lease_required")
            if self.player_priority:
                return self._ok(rid, {"ok": False, "reason": "player_priority_active"})
            if getattr(self, "require_post_handoff_observe", False):
                live_gen = int(getattr(self, "control_gen", 0))
                if st.get("observed_gen", -1) != live_gen or params.get("control_gen") != live_gen:
                    return self._ok(
                        rid,
                        {"ok": False, "reason": "stale_control_gen", "require_observe": True, "control_gen": live_gen},
                    )
            return self._ok(rid, {"ok": True, "action_id": "act_1", "verb": params.get("verb")})

        return self._err(rid, -32601, "Method not found", "method_not_found")


class _FakeCtx:
    def __init__(self, data_dir: Path) -> None:
        self.paths = type("Paths", (), {"data_dir": str(data_dir)})()
        self.cap_calls: List[Dict[str, Any]] = []

    async def call_capability(self, name: str, timeout_ms: int = 30000, **kwargs: Any) -> Any:
        self.cap_calls.append({"name": name, "timeout_ms": timeout_ms, "kwargs": kwargs})
        if name == "config.get":
            return {"enabled": True}
        if name == "chat.open_session":
            return {"stream_id": "md5stream001"}
        if name == "maisaka.proactive.trigger":
            return {"success": not getattr(self, "fail_trigger", False)}
        return None


class MaiValleyCompanionPluginTests(unittest.TestCase):
    def setUp(self) -> None:
        self.srv = _MockGatewayServer()
        self.bridge = MaiValleyCompanionBridge(
            BridgeConfig(host="127.0.0.1", port=self.srv.port, resident_id="clover", token=self.srv.token)
        )

    def tearDown(self) -> None:
        self.srv.close()

    def test_manifest_v2_strict_contract(self) -> None:
        manifest = json.loads((PLUGIN_ROOT / "_manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["manifest_version"], 2)
        allowed_keys = {
            "manifest_version", "id", "version", "name", "description", "plugin_type",
            "author", "license", "display", "urls", "host_application", "sdk",
            "dependencies", "capabilities", "i18n",
        }
        self.assertTrue(set(manifest.keys()) <= allowed_keys, f"Unexpected keys: {set(manifest.keys()) - allowed_keys}")
        icon = manifest["display"]["icon"]
        self.assertEqual(icon["type"], "local")
        self.assertTrue((PLUGIN_ROOT / icon["value"]).is_file())
        self.assertRegex(icon["fallback"], r"^[A-Za-z0-9][A-Za-z0-9_-]*$")
        for cap in ("config.get", "chat.open_session", "maisaka.proactive.trigger"):
            self.assertIn(cap, manifest["capabilities"])

    def test_three_way_config_merge_and_stream_parser(self) -> None:
        base = {"enabled": True, "gateway": {"port": 0, "resident_id": "clover"}}
        saved = {"enabled": True, "gateway": {"port": 19780, "resident_id": "clover"}}
        file_edit = {"enabled": False, "gateway": {"port": 0, "resident_id": "clover"}}
        merged = three_way_merge(base, saved, file_edit)
        self.assertFalse(merged["enabled"])
        self.assertEqual(merged["gateway"]["port"], 19780)  # runtime-saved value preserved!
        self.assertEqual(
            parse_stream_spec("Telegram:group:-100123::tg-topic::mt=42"),
            ("telegram", "group", "-100123::tg-topic::mt=42"),
        )

    def test_readonly_status_and_harvest_never_acquire_lease(self) -> None:
        self.srv.external_lease_held = True  # Even with another Agent holding lease!
        st = self.bridge.get_status()
        hv = self.bridge.get_harvest()
        self.assertTrue(st["ok"])
        self.assertTrue(st["read_only"])
        self.assertEqual(st["name"], "麦麦")
        self.assertEqual(st["activity"], "漫步")
        self.assertTrue(hv["ok"])
        # Structured scene.activity dict + activity_label string (real IsleResidentGateway contract)
        self.srv.scene_override = {
            "place": "海滩南岸",
            "activity": {"current": {"action_id": "a_1", "state": "running"}, "recent": []},
            "activity_label": "正在水边钓鱼",
            "can_talk": True,
        }
        st_lbl = self.bridge.get_status()
        self.assertEqual(st_lbl["activity"], "正在水边钓鱼")
        self.srv.scene_override = {
            "place": "海滩南岸",
            "activity": {"current": {"action_id": "a_1", "state": "running"}, "recent": []},
            "can_talk": True,
        }
        st_nolbl = self.bridge.get_status()
        self.assertEqual(st_nolbl["activity"], "")
        self.srv.scene_override = {}
        self.assertEqual(hv["pocket_items"], [{"name": "鲈鱼", "qty": 2}])
        self.assertEqual(hv["pocket_slots_used"], 1)
        auth_calls = [c for c in self.srv.calls if c["method"] == "session.authenticate"]
        self.assertTrue(auth_calls)
        for c in auth_calls:
            self.assertFalse(c["params"].get("acquire_lease", True))
            self.assertEqual(c["params"].get("client_kind"), "maibot_companion")
        self.assertEqual(self.srv.active_leases, {})

    def test_action_permission_gate_and_short_lived_lease_release(self) -> None:
        # 1. Denied when game-side companion actions are OFF
        self.srv.allow_actions = False
        denied = self.bridge.go_fishing(wait_seconds=1)
        self.assertFalse(denied["ok"])
        self.assertEqual(denied["reason"], "companion_action_not_authorized")
        self.assertEqual(self.srv.active_leases, {})

        # 2. Respects external Agent lease (no takeover!)
        self.srv.allow_actions = True
        self.srv.external_lease_held = True
        held = self.bridge.go_fishing(wait_seconds=1)
        self.assertFalse(held["ok"])
        self.assertEqual(held["reason"], "lease_held")

        # 3. Respects player priority and still releases lease in finally
        self.srv.external_lease_held = False
        self.srv.player_priority = True
        prio = self.bridge.go_home_rest("sleep", wait_seconds=1)
        self.assertFalse(prio["ok"])
        self.assertEqual(prio["reason"], "player_priority_active")
        self.assertEqual(self.srv.active_leases, {})

        # 4. Authorized action succeeds and releases lease immediately
        self.srv.player_priority = False
        ok_fish = self.bridge.go_fishing(wait_seconds=1)
        self.assertTrue(ok_fish["ok"])
        self.assertEqual(ok_fish["action"], "cast_line")
        self.assertEqual(ok_fish["spot"], {"cx": 18, "cz": 22})
        self.assertEqual(self.srv.active_leases, {})

        ok_talk = self.bridge.visit_partner("早上好呀", wait_seconds=1)
        self.assertTrue(ok_talk["ok"])
        self.assertEqual(ok_talk["action"], "talk_partner")
        self.assertEqual(self.srv.active_leases, {})

        # 5. Unsafe arbitrary activity rejected client-side before touching gateway
        bad_act = self.bridge.do_activity("delete_world")
        self.assertFalse(bad_act["ok"])
        self.assertEqual(bad_act["reason"], "unsupported_activity")

    def test_post_handoff_short_actions_observe_and_bind_control_gen(self) -> None:
        # R7-P1-01: After a player takeover + release (`control_gen` bumped, `require_observe=True`),
        # each short-lived bridge action observes on its own lease and binds the live `control_gen`,
        # while a genuinely stale `control_gen` is still rejected by the gateway.
        self.srv.allow_actions = True
        self.srv.control_gen = 7
        self.srv.require_post_handoff_observe = True
        self.srv.calls.clear()

        act_res = self.bridge.do_activity("stroll", wait_seconds=1)
        self.assertTrue(act_res["ok"], act_res)
        rest_res = self.bridge.go_home_rest("sleep", wait_seconds=1)
        self.assertTrue(rest_res["ok"], rest_res)
        cancel_res = self.bridge.cancel_action("act_1")
        self.assertTrue(cancel_res["ok"], cancel_res)
        self.assertEqual(self.srv.active_leases, {})

        submits = [c for c in self.srv.calls if c["method"] == "action.submit"]
        self.assertEqual(len(submits), 3)
        for s in submits:
            self.assertEqual(s["params"].get("control_gen"), 7)

        # Genuine stale generation submitted directly without matching live gen is still rejected
        sess = self.bridge._open_session(acquire_lease=True)
        try:
            sess.call("self.observe", {})
            self.srv.control_gen = 8  # Player took over between observe and submit
            stale = self.bridge._submit_verb(sess, "walk", {"destination": "plaza"})
            self.assertFalse(stale["ok"])
            self.assertEqual(stale["reason"], "stale_control_gen")
        finally:
            sess.release_safe("test_done")
            sess.close()

    def test_plugin_lifecycle_tools_config_update_and_proactive_trigger(self) -> None:
        async def _run() -> None:
            with tempfile.TemporaryDirectory() as td:
                plugin = create_plugin()
                ctx = _FakeCtx(Path(td))
                if hasattr(plugin, "_set_context"):
                    plugin._set_context(ctx)
                    self.assertEqual(len(plugin.get_components()), 7)
                else:
                    plugin.ctx = ctx
                await plugin.on_load()

                # External config.toml update (version == "")
                cfg = {
                    "enabled": True,
                    "gateway": {
                        "host": "127.0.0.1",
                        "port": self.srv.port,
                        "resident_id": "clover",
                        "token": self.srv.token,
                    },
                    "proactive": {
                        "enabled": True,
                        "target_stream": "internal:private:owner",
                        "poll_interval_s": 25.0,
                    },
                }
                await plugin.on_config_update("self", cfg, "")

                owner = {"platform": "internal", "user_id": "owner", "stream_id": "md5stream001"}
                for other in [{}, {**owner, "group_id": "room"}, {**owner, "user_id": "other"}, {**owner, "platform": "other"}]:
                    self.assertFalse((await plugin.tool_status(**other))["success"])
                    self.assertFalse((await plugin.tool_go_fishing(**other))["success"])
                self.assertFalse(self.srv.calls)
                st_res = await plugin.tool_status(**owner)
                self.assertTrue(st_res["success"])

                # Denied action returns error + message (never bare content!)
                self.srv.allow_actions = False
                fish_denied = await plugin.tool_go_fishing(wait_seconds="1", **owner)
                self.assertFalse(fish_denied["success"])
                self.assertIn("授权", fish_denied["error"])
                self.assertIn("授权", fish_denied["message"])

                # Authorized action succeeds
                self.srv.allow_actions = True
                fish_ok = await plugin.tool_go_fishing(wait_seconds="1", **owner)
                self.assertTrue(fish_ok["success"])

                # Proactive moment poll invokes chat.open_session + maisaka.proactive.trigger without lease
                self.srv.proactive_events.append({
                    "cursor": 42,
                    "kind": "companion_moment",
                    "payload": {"text": "麦麦刚才在海边钓到一条大鲈鱼！"},
                })
                ctx.fail_trigger = True
                self.assertEqual(await plugin.poll_and_trigger_proactive_once(), 0)
                ctx.fail_trigger = False
                self.srv.proactive_events.append({"cursor": 43, "kind": "companion_moment", "payload": {"text": "又钓到一条！"}})
                triggered = await plugin.poll_and_trigger_proactive_once()
                self.assertEqual(ctx.cap_calls[-1]["kwargs"]["metadata"]["event_id"], 42)
                self.assertEqual(await plugin.poll_and_trigger_proactive_once(), 1)
                self.assertEqual(ctx.cap_calls[-1]["kwargs"]["metadata"]["event_id"], 43)
                self.srv.proactive_events.pop()
                self.srv.proactive_events[0]["cursor"] = 43
                self.assertEqual(triggered, 1)
                cap_names = [c["name"] for c in ctx.cap_calls]
                self.assertIn("chat.open_session", cap_names)
                self.assertIn("maisaka.proactive.trigger", cap_names)
                # Cursor persisted strictly inside ctx.paths.data_dir (outside plugin dir!)
                self.assertTrue((Path(td) / "moment_cursor.json").is_file())
                self.assertFalse((PLUGIN_ROOT / "moment_cursor.json").exists())

                # Second poll with same cursor emits 0 duplicates
                self.assertEqual(await plugin.poll_and_trigger_proactive_once(), 0)
                self.srv.stream_id = "second"
                self.assertEqual(await plugin.poll_and_trigger_proactive_once(), 1)
                self.srv.stream_id = "first"
                self.assertEqual(await plugin.poll_and_trigger_proactive_once(), 0)
                self.srv.proactive_events[0]["cursor"] = 1
                self.assertEqual(await plugin.poll_and_trigger_proactive_once(), 1)
                self.assertEqual(await plugin.poll_and_trigger_proactive_once(), 0)
                await plugin.on_unload()

        asyncio.run(_run())

    def test_token_discovery_prefers_companion_fallback_file(self) -> None:
        import os
        from unittest import mock

        tools_dir = PLUGIN_ROOT.parents[1]
        if str(tools_dir) not in sys.path:
            sys.path.insert(0, str(tools_dir))
        import mai_valley_mcp  # noqa: E402

        with tempfile.TemporaryDirectory() as td:
            fake_home = Path(td) / "home"
            fake_xdg = Path(td) / "xdg"
            proj_dir = fake_xdg / "godot" / "app_userdata" / "MaiValley"
            proj_dir.mkdir(parents=True, exist_ok=True)
            fake_home.mkdir(parents=True, exist_ok=True)

            agent_file = proj_dir / "issued_token_clover.txt"
            comp_file = proj_dir / "issued_companion_token_clover.txt"
            agent_file.write_text("mvr_agent_fallback_token_0001\n", encoding="utf-8")

            clean_env = {
                "HOME": str(fake_home),
                "XDG_DATA_HOME": str(fake_xdg),
            }
            with mock.patch.dict(os.environ, clean_env, clear=True):
                # Without companion file, falls back to issued_token_clover.txt
                self.assertEqual(
                    BridgeConfig(resident_id="clover").resolve_token(),
                    "mvr_agent_fallback_token_0001",
                )
                self.assertEqual(
                    mai_valley_mcp._resolve_token_for("clover", True, companion_mode=True),
                    "mvr_agent_fallback_token_0001",
                )

                # Once companion token exists, BOTH bridge and companion MCP strictly prefer issued_companion_token_clover.txt!
                comp_file.write_text("mvc_companion_fallback_token_0002\n", encoding="utf-8")
                self.assertEqual(
                    BridgeConfig(resident_id="clover").resolve_token(),
                    "mvc_companion_fallback_token_0002",
                )
                self.assertEqual(
                    mai_valley_mcp._resolve_token_for("clover", True, companion_mode=True),
                    "mvc_companion_fallback_token_0002",
                )
                # Explicit token env still wins over fallback files
                with mock.patch.dict(os.environ, {"MAIVALLEY_TOKEN": "mvc_explicit_env_0003"}):
                    self.assertEqual(
                        BridgeConfig(resident_id="clover").resolve_token(),
                        "mvc_explicit_env_0003",
                    )
                    self.assertEqual(
                        mai_valley_mcp._resolve_token_for("clover", True, companion_mode=True),
                        "mvc_explicit_env_0003",
                    )


if __name__ == "__main__":
    unittest.main()
