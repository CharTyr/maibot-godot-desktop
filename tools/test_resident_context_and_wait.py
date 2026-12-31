#!/usr/bin/env python3
"""Unit & real-stdio tests for standby resident_context, wait_interaction, take_control, recall & portable memory."""
from __future__ import annotations

import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from typing import Any, Callable, Dict, List, Optional

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import mai_valley_mcp as mcp  # noqa: E402
from mai_valley_resident_sdk import (  # noqa: E402
    MaiValleyResidentClient,
    extract_context_cursor_state,
    extract_resident_context,
    interaction_event_priority,
    is_player_sourced_companion_moment,
    match_journal_entries,
)


class _StatefulFakeGateway:
    """In-memory multi-resident loopback JSON-RPC gateway matching Valley/Isle contracts."""

    def __init__(self) -> None:
        self.lock = threading.RLock()
        self.tokens: Dict[str, tuple[str, str]] = {
            "mvr_clover": ("clover", "agent"),
            "mvr_uchi": ("starter_uchi", "agent"),
            "mvr_res1": ("res_000001", "agent"),
            "mvc_clover": ("clover", "companion"),
        }
        self.companion_observe_allowed: Dict[str, bool] = {"clover": True, "starter_uchi": True, "res_000001": True}
        self.companion_action_allowed: Dict[str, bool] = {"clover": True, "starter_uchi": True, "res_000001": True}
        self.leases: Dict[str, Dict[str, Any]] = {}
        self.lease_seq = 0
        self.world_epoch = 1
        self.control_owner: Dict[str, str] = {"clover": "autonomy", "starter_uchi": "autonomy", "res_000001": "autonomy"}
        self.control_gen: Dict[str, int] = {"clover": 1, "starter_uchi": 1, "res_000001": 1}
        self.streams: Dict[str, Dict[str, Any]] = {}
        self.documents: Dict[str, Dict[str, Any]] = {
            "clover": {"text": "# 麦麦\n\n## 长期记忆\n- 喜欢在海边看晚霞\n", "revision": 2},
            "starter_uchi": {"text": "# 搭档\n\n## 长期记忆\n- 每天早起整理展台\n", "revision": 1},
            "res_000001": {"text": "# 小林\n", "revision": 1},
        }
        self.memories: Dict[str, List[str]] = {
            "clover": ["喜欢在海边看晚霞"],
            "starter_uchi": ["每天早起整理展台"],
            "res_000001": [],
        }
        self.journals: Dict[str, List[Dict[str, Any]]] = {
            "clover": [
                {"id": "j1", "stamp": "04/01 18:10", "kind": "fish", "summary": "在南栈桥钓到海鲈鱼"},
                {"id": "j2", "stamp": "04/01 15:20", "kind": "cafe", "summary": "在潮音咖啡馆喝了燕麦拿铁"},
                {"id": "j3", "stamp": "04/01 11:00", "kind": "craft", "summary": "做了松木小板凳送给搭档"},
                {"id": "j4", "stamp": "03/31 20:05", "kind": "fish", "summary": "夜里在海港栈桥钓到鲷鱼"},
                {"id": "j5", "stamp": "03/31 09:00", "kind": "cafe", "summary": "清晨路过咖啡馆门口闻到咖啡香"},
                {"id": "j6", "stamp": "03/30 14:00", "kind": "fish", "summary": "在海边礁石边钓到竹荚鱼"},
                {"id": "j7", "stamp": "03/29 10:00", "kind": "fish", "summary": "在河口钓到锦鲤"},
                {"id": "j8", "stamp": "03/28 16:00", "kind": "fish", "summary": "在北岸钓到河鲈"},
                {"id": "j9", "stamp": "03/27 12:00", "kind": "fish", "summary": "在栈桥钓到小丑鱼"},
            ],
            "starter_uchi": [
                {"id": "u1", "stamp": "04/01 09:00", "kind": "shop", "summary": "帮货架补了新盆栽"},
            ],
            "res_000001": [
                {"id": "r1", "stamp": "04/01 12:00", "kind": "stroll", "summary": "在松林小路散步"},
            ],
        }
        self.include_top_resident_context: bool = True
        self.page_size_cap: int = 64
        self.calls: List[Dict[str, Any]] = []
        self.custom_hook: Optional[Callable[[str, Dict[str, Any], Dict[str, Any]], Optional[Dict[str, Any]]]] = None
        self.drop_next_events_read_count: int = 0
        self.spoof_next_auth_cid: Optional[str] = None
        self.spoof_next_events_cid: Optional[str] = None
        self.spoof_next_observe_cid: Optional[str] = None

        for cid in ("clover", "starter_uchi", "res_000001"):
            self.streams[cid] = {
                "stream_id": f"stream_{cid}_save1",
                "latest_cursor": 0,
                "acked_cursor": 0,
                "events": [],
                "earliest_seq": 1,
            }

        self._srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self._srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self._srv.bind(("127.0.0.1", 0))
        self.port = int(self._srv.getsockname()[1])
        self._srv.listen(16)
        self._stop = threading.Event()
        self._conns: List[socket.socket] = []
        self._thread = threading.Thread(target=self._accept_loop, daemon=True)
        self._thread.start()

    def push_event(
        self,
        cid: str,
        kind: str,
        payload: Optional[Dict[str, Any]] = None,
        *,
        priority: str = "high",
        ev_char_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        with self.lock:
            st = self.streams[cid]
            st["latest_cursor"] += 1
            cur = st["latest_cursor"]
            ev = {
                "cursor": cur,
                "char_id": ev_char_id if ev_char_id is not None else cid,
                "kind": kind,
                "priority": priority,
                "payload": dict(payload or {}),
            }
            st["events"].append(ev)
            return dict(ev)

    def switch_stream(self, cid: str, new_stream_id: str, preloaded_events: Optional[List[Dict[str, Any]]] = None) -> None:
        with self.lock:
            evs: List[Dict[str, Any]] = []
            latest = 0
            for idx, spec in enumerate(preloaded_events or [], 1):
                cur = int(spec.get("cursor", idx))
                latest = max(latest, cur)
                evs.append(
                    {
                        "cursor": cur,
                        "char_id": cid,
                        "kind": spec["kind"],
                        "priority": spec.get("priority", "high"),
                        "payload": dict(spec.get("payload", {})),
                    }
                )
            self.streams[cid] = {
                "stream_id": new_stream_id,
                "latest_cursor": latest,
                "acked_cursor": 0,
                "events": evs,
                "earliest_seq": evs[0]["cursor"] if evs else 1,
            }
            self.world_epoch += 1

    def has_lease(self, cid: str) -> bool:
        with self.lock:
            return cid in self.leases

    def _accept_loop(self) -> None:
        self._srv.settimeout(0.05)
        while not self._stop.is_set():
            try:
                conn, _ = self._srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            with self.lock:
                self._conns.append(conn)
            threading.Thread(target=self._serve_conn, args=(conn,), daemon=True).start()

    def _serve_conn(self, conn: socket.socket) -> None:
        state: Dict[str, Any] = {
            "authenticated": False,
            "char_id": "",
            "lease_id": "",
            "read_only": False,
            "client_kind": "agent",
            "scope": "agent",
        }
        buf = b""
        try:
            conn.settimeout(0.2)
            while not self._stop.is_set():
                try:
                    chunk = conn.recv(65536)
                except socket.timeout:
                    continue
                if not chunk:
                    return
                buf += chunk
                while b"\n" in buf:
                    raw, buf = buf.split(b"\n", 1)
                    line = raw.decode("utf-8").strip()
                    if not line:
                        continue
                    req = json.loads(line)
                    rid = req.get("id")
                    method = str(req.get("method", ""))
                    params = req.get("params") if isinstance(req.get("params"), dict) else {}
                    with self.lock:
                        self.calls.append({"method": method, "params": dict(params), "conn_cid": state["char_id"]})
                        if method == "events.read" and self.drop_next_events_read_count > 0:
                            self.drop_next_events_read_count -= 1
                            return
                    result = self._dispatch(method, params, state)
                    reply = json.dumps({"jsonrpc": "2.0", "id": rid, "result": result}, ensure_ascii=False) + "\n"
                    conn.sendall(reply.encode("utf-8"))
        except OSError:
            pass
        finally:
            with self.lock:
                cid = state.get("char_id", "")
                lid = state.get("lease_id", "")
                if cid and lid and self.leases.get(cid, {}).get("lease_id") == lid:
                    self.leases.pop(cid, None)
            try:
                conn.close()
            except OSError:
                pass

    def _dispatch(self, method: str, params: Dict[str, Any], state: Dict[str, Any]) -> Dict[str, Any]:
        with self.lock:
            if self.custom_hook is not None:
                override = self.custom_hook(method, params, state)
                if override is not None:
                    return override

            if method == "session.authenticate":
                tok = str(params.get("token", "")).strip()
                if tok not in self.tokens:
                    return {"ok": False, "reason": "invalid_credentials"}
                bound_cid, scope = self.tokens[tok]
                claimed = str(params.get("char_id", "") or "").strip().lower()
                if claimed and claimed != bound_cid:
                    return {"ok": False, "reason": "identity_mismatch"}
                acquire_lease = bool(params.get("acquire_lease", True))
                req_ck = str(params.get("client_kind", "") or "").strip().lower()
                if scope == "companion":
                    if req_ck == "agent":
                        return {"ok": False, "reason": "companion_token_scope_mismatch", "char_id": bound_cid}
                    ck = "maibot_companion"
                else:
                    ck = req_ck or "agent"
                if ck == "maibot_companion":
                    if not self.companion_observe_allowed.get(bound_cid, False):
                        return {"ok": False, "reason": "companion_observe_not_authorized", "char_id": bound_cid}
                    if acquire_lease and not self.companion_action_allowed.get(bound_cid, False):
                        return {"ok": False, "reason": "companion_action_not_authorized", "char_id": bound_cid}

                out_cid = self.spoof_next_auth_cid if self.spoof_next_auth_cid is not None else bound_cid
                self.spoof_next_auth_cid = None

                if not acquire_lease:
                    state.update(
                        authenticated=True,
                        char_id=bound_cid,
                        lease_id="",
                        read_only=True,
                        client_kind=ck,
                        scope=scope,
                    )
                    return {
                        "ok": True,
                        "char_id": out_cid,
                        "lease_id": "",
                        "lease_acquired": False,
                        "read_only_session": True,
                        "client_kind": ck,
                        "world_epoch": self.world_epoch,
                        "cursor": self.streams[bound_cid]["latest_cursor"],
                    }

                takeover = bool(params.get("takeover", False))
                cur_lease = self.leases.get(bound_cid)
                if cur_lease is not None and not takeover:
                    return {
                        "ok": False,
                        "reason": "lease_held",
                        "char_id": bound_cid,
                        "holder_kind": cur_lease.get("client_kind", "agent"),
                        "holder_lease_expires_in_ms": 30000,
                    }
                self.lease_seq += 1
                lid = f"lease_{bound_cid}_{self.lease_seq}"
                ttl = int(params.get("lease_ttl_ms") or (15000 if ck == "maibot_companion" else 60000))
                self.leases[bound_cid] = {"lease_id": lid, "client_kind": ck, "ttl_ms": ttl}
                state.update(
                    authenticated=True,
                    char_id=bound_cid,
                    lease_id=lid,
                    read_only=False,
                    client_kind=ck,
                    scope=scope,
                )
                return {
                    "ok": True,
                    "char_id": out_cid,
                    "lease_id": lid,
                    "lease_acquired": True,
                    "read_only_session": False,
                    "client_kind": ck,
                    "world_epoch": self.world_epoch,
                    "lease_ttl_ms": ttl,
                    "cursor": self.streams[bound_cid]["latest_cursor"],
                }

            if not state.get("authenticated"):
                return {"ok": False, "reason": "unauthenticated"}
            cid = str(state["char_id"])

            obs_methods = {"self.observe", "self.activity", "events.read", "journal.personal", "chat.history"}
            if state["client_kind"] == "maibot_companion" and method in obs_methods:
                if not self.companion_observe_allowed.get(cid, False):
                    return {"ok": False, "reason": "companion_observe_not_authorized"}
            if state["read_only"] and method not in obs_methods:
                return {"ok": False, "reason": "read_only_session"}

            if method == "session.heartbeat":
                lid = str(params.get("lease_id", ""))
                cur = self.leases.get(cid)
                if not cur or cur["lease_id"] != lid:
                    return {"ok": False, "reason": "lease_expired"}
                return {"ok": True, "char_id": cid, "lease_id": lid, "world_epoch": self.world_epoch}

            if method == "session.release":
                lid = str(params.get("lease_id", ""))
                cur = self.leases.get(cid)
                if not cur or cur["lease_id"] != lid:
                    return {"ok": False, "reason": "lease_expired"}
                self.leases.pop(cid, None)
                state["lease_id"] = ""
                return {"ok": True, "char_id": cid, "released": True, "reason": params.get("reason", "")}

            if method == "self.observe":
                st = self.streams[cid]
                owner = self.control_owner[cid]
                if owner != "player":
                    owner = "agent" if cid in self.leases else "autonomy"
                out_cid = self.spoof_next_observe_cid if self.spoof_next_observe_cid is not None else cid
                self.spoof_next_observe_cid = None
                obs: Dict[str, Any] = {
                    "ok": True,
                    "char_id": out_cid,
                    "world_epoch": self.world_epoch,
                    "control_gen": self.control_gen[cid],
                    "control_owner": owner,
                    "unread_private_chat_count": 1,
                    "isle": {
                        "name": {"clover": "麦麦", "starter_uchi": "搭档", "res_000001": "小林"}[cid],
                        "role": "hero" if cid == "clover" else ("manager" if cid == "starter_uchi" else "resident"),
                        "document": dict(self.documents[cid]),
                        "journal": list(self.journals[cid]),
                        "scene": {"site": "outdoors", "place": "中央广场", "activity_label": "散步中", "can_talk": True},
                        "control_gen": self.control_gen[cid],
                        "control_owner": owner,
                    },
                }
                if self.include_top_resident_context:
                    obs["resident_context"] = {
                        "char_id": out_cid,
                        "name": obs["isle"]["name"],
                        "role": obs["isle"]["role"],
                        "memory_scope": f"maivalley/{st['stream_id']}/{out_cid}",
                        "document": dict(self.documents[cid]),
                        "recent": list(self.journals[cid][:5]),
                        "memory": list(self.memories[cid]),
                        "private_chat": [{"sender": "player", "text": "在吗"}],
                        "unread_private_chat_count": 1,
                        "scene": dict(obs["isle"]["scene"]),
                        "activity": {"kind": "stroll", "label": "散步中"},
                        "cursor": st["latest_cursor"],
                        "stream_id": st["stream_id"],
                    }
                return obs

            if method == "events.read":
                req_cur = int(params.get("cursor", 0))
                req_lim = min(int(params.get("limit", 64)), self.page_size_cap)
                st = self.streams[cid]
                evs = st["events"]
                earliest = st["earliest_seq"]
                cursor_gap = bool(evs and earliest > 1 and req_cur < earliest - 1)
                matched = []
                has_more = False
                for ev in evs:
                    if int(ev["cursor"]) > req_cur:
                        if len(matched) < req_lim:
                            matched.append(dict(ev))
                        else:
                            has_more = True
                            break
                next_cur = matched[-1]["cursor"] if matched else (max(req_cur, st["latest_cursor"]) if cursor_gap else req_cur)
                out_cid = self.spoof_next_events_cid if self.spoof_next_events_cid is not None else cid
                self.spoof_next_events_cid = None
                return {
                    "ok": True,
                    "char_id": out_cid,
                    "cursor": next_cur,
                    "stream_id": st["stream_id"],
                    "latest_cursor": st["latest_cursor"],
                    "acked_cursor": st["acked_cursor"],
                    "cursor_gap": cursor_gap,
                    "earliest_available_seq": earliest,
                    "events": matched,
                    "has_more": has_more,
                }

            if method == "events.ack":
                st = self.streams[cid]
                st["acked_cursor"] = max(st["acked_cursor"], int(params.get("cursor", 0)))
                return {"ok": True, "char_id": cid, "acked_cursor": st["acked_cursor"]}

            if method == "journal.personal":
                req_lim = min(160, max(1, int(params.get("limit", 24))))
                kind_f = str(params.get("kind", "") or "").strip()
                entries = [e for e in self.journals[cid] if not kind_f or e.get("kind") == kind_f][:req_lim]
                return {"ok": True, "char_id": cid, "count": len(entries), "entries": entries}

            if method == "action.submit":
                lid = str(params.get("lease_id", ""))
                cur = self.leases.get(cid)
                if not cur or cur["lease_id"] != lid:
                    return {"ok": False, "reason": "lease_expired"}
                if self.control_owner[cid] == "player":
                    return {"ok": False, "reason": "preempted_by_player", "char_id": cid}
                verb = str(params.get("verb", ""))
                vargs = params.get("args") if isinstance(params.get("args"), dict) else {}
                if verb == "edit_document":
                    rev = int(vargs.get("revision", -1))
                    if rev != self.documents[cid]["revision"]:
                        return {"ok": False, "reason": "revision_mismatch"}
                    if "memory" in vargs and isinstance(vargs["memory"], dict):
                        m = vargs["memory"]
                        op = m.get("op")
                        if op == "add":
                            self.memories[cid].append(str(m["text"]))
                        elif op == "replace":
                            idx = self.memories[cid].index(str(m["old_text"]))
                            self.memories[cid][idx] = str(m["text"])
                        elif op == "remove":
                            self.memories[cid].remove(str(m.get("old_text") or m.get("text")))
                    elif "text" in vargs:
                        self.documents[cid]["text"] = str(vargs["text"])
                    self.documents[cid]["revision"] += 1
                    return {
                        "ok": True,
                        "char_id": cid,
                        "verb": verb,
                        "document_revision": self.documents[cid]["revision"],
                        "memory": list(self.memories[cid]),
                    }
                return {"ok": True, "char_id": cid, "verb": verb, "args": vargs}

            return {"ok": False, "reason": f"unsupported:{method}"}

    def close(self) -> None:
        self._stop.set()
        try:
            self._srv.close()
        except OSError:
            pass
        with self.lock:
            for c in self._conns:
                try:
                    c.close()
                except OSError:
                    pass
            self._conns.clear()
        self._thread.join(timeout=1.0)


class _McpProc:
    def __init__(self, env: Dict[str, str]) -> None:
        self.proc = subprocess.Popen(
            [sys.executable, "-B", str(TOOLS_DIR / "mai_valley_mcp.py")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            env=env,
        )
        self._seq = 0
        self._buffered: Dict[Any, Dict[str, Any]] = {}

    def send(self, method: str, params: Optional[Dict[str, Any]] = None, *, notify: bool = False) -> Optional[int]:
        assert self.proc.stdin is not None
        rid = None
        msg: Dict[str, Any] = {"jsonrpc": "2.0", "method": method, "params": params or {}}
        if not notify:
            self._seq += 1
            rid = self._seq
            msg["id"] = rid
        self.proc.stdin.write(json.dumps(msg, ensure_ascii=False) + "\n")
        self.proc.stdin.flush()
        return rid

    def read_reply(self, expected_id: int, timeout_s: float = 10.0) -> Dict[str, Any]:
        if expected_id in self._buffered:
            return self._buffered.pop(expected_id)
        assert self.proc.stdout is not None
        deadline = time.monotonic() + timeout_s
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                raise TimeoutError(f"MCP timeout waiting for id={expected_id}")
            ready, _, _ = select.select([self.proc.stdout], [], [], left)
            if not ready:
                raise TimeoutError(f"MCP timeout waiting for id={expected_id}")
            line = self.proc.stdout.readline()
            if not line:
                err = self.proc.stderr.read() if self.proc.stderr else ""
                raise EOFError(f"MCP stdout closed early: {err}")
            msg = json.loads(line)
            if msg.get("id") == expected_id:
                return msg
            self._buffered[msg.get("id")] = msg

    def call_tool(self, name: str, arguments: Optional[Dict[str, Any]] = None, timeout_s: float = 10.0) -> Dict[str, Any]:
        rid = self.send("tools/call", {"name": name, "arguments": arguments or {}})
        assert rid is not None
        msg = self.read_reply(rid, timeout_s=timeout_s)
        assert "result" in msg, msg
        return json.loads(msg["result"]["content"][0]["text"])

    def close(self) -> None:
        if self.proc.stdin and not self.proc.stdin.closed:
            try:
                self.proc.stdin.close()
            except OSError:
                pass
        if self.proc.poll() is None:
            try:
                self.proc.wait(timeout=5.0)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait()
        for stream in (self.proc.stdout, self.proc.stderr):
            if stream is not None and not stream.closed:
                try:
                    stream.close()
                except OSError:
                    pass


class TestEventPriorityAndContextHelpers(unittest.TestCase):
    def test_event_priority_and_player_sourced_companion_moment(self) -> None:
        self.assertGreater(
            interaction_event_priority({"kind": "direct_chat"}),
            interaction_event_priority({"kind": "player_interaction"}),
        )
        self.assertGreater(
            interaction_event_priority({"kind": "player_interaction"}),
            interaction_event_priority({"kind": "light_touch"}),
        )
        for kind in (
            "direct_chat",
            "player_interaction",
            "light_touch",
            "direct_speech",
            "table_turn_mine",
            "tabletop_turn",
            "table_invite",
            "tabletop_invite",
            "home_invite",
            "social_invite",
            "meal_invite",
            "gift_offer",
            "request",
            "custom_party_invite",
            "harbor_earshot_batch",
        ):
            self.assertGreater(interaction_event_priority({"kind": kind}), 0, kind)

        # Noise / system events are ignored by default
        for noise in (
            "ambient_change",
            "nearby_activity",
            "nearby_join",
            "witnessed_speech",
            "control_handoff",
            "action_failed",
            "extreme_need",
            "harbor_player_spoke",
            "ugc_created",
        ):
            self.assertEqual(interaction_event_priority({"kind": noise, "priority": "high"}), 0, noise)

        # companion_moment ONLY matches when explicitly player-sourced
        proactive_cm = {"kind": "companion_moment", "payload": {"entry_id": "e1", "text": "钓到一条鱼"}}
        autonomy_cm = {"kind": "companion_moment", "payload": {"source": "autonomy", "text": "散步"}}
        player_cm = {"kind": "companion_moment", "payload": {"source": "player", "text": "拍拍"}}
        pet_cm = {"kind": "companion_moment", "payload": {"source": "desktop_pet", "text": "点了一下"}}
        flag_cm = {"kind": "companion_moment", "payload": {"player_initiated": True}}
        self.assertFalse(is_player_sourced_companion_moment(proactive_cm))
        self.assertFalse(is_player_sourced_companion_moment(autonomy_cm))
        self.assertTrue(is_player_sourced_companion_moment(player_cm))
        self.assertTrue(is_player_sourced_companion_moment(pet_cm))
        self.assertTrue(is_player_sourced_companion_moment(flag_cm))
        self.assertEqual(interaction_event_priority(proactive_cm), 0)
        self.assertEqual(interaction_event_priority(proactive_cm, allowed_kinds=["companion_moment"]), 0)
        self.assertGreater(interaction_event_priority(player_cm), 0)
        self.assertGreater(interaction_event_priority(pet_cm, allowed_kinds=["companion_moment"]), 0)

    def test_extract_resident_context_verbatim_and_safe_fallback(self) -> None:
        # 1. Verbatim when game supplies top-level resident_context
        game_ctx = {
            "char_id": "clover",
            "memory_scope": "maivalley/s_live/clover",
            "document": {"text": "doc", "revision": 4},
            "recent": [{"id": "1", "summary": "abc"}],
            "memory": ["喜欢雨声"],
            "private_chat": [{"sender": "player", "text": "早安"}],
            "scene": {"site": "outdoors"},
            "activity": {"kind": "read"},
            "cursor": 9,
            "stream_id": "s_live",
        }
        got = extract_resident_context({"ok": True, "char_id": "clover", "resident_context": game_ctx})
        self.assertEqual(got, game_ctx)
        self.assertEqual(extract_context_cursor_state({"resident_context": game_ctx}), ("s_live", 9))

        # 2. Fallback WITHOUT reliable stream_id: memory_scope MUST be "" (never resident:clover!), private_chat MUST be []
        legacy_obs = {
            "ok": True,
            "char_id": "clover",
            "unread_private_chat_count": 3,
            "isle": {
                "name": "麦麦",
                "role": "hero",
                "document": {"text": "# 麦麦\n\n## 长期记忆\n- 喜欢喝拿铁\n- 晚上爱看海\n", "revision": 2},
                "journal": [{"id": "j1", "stamp": "04/01", "kind": "fish", "summary": "钓到鲈鱼"}],
                "scene": {"site": "outdoors"},
            },
        }
        fb_no_stream = extract_resident_context(legacy_obs)
        self.assertEqual(fb_no_stream["memory_scope"], "")
        self.assertIn("memory_scope_warning", fb_no_stream)
        self.assertEqual(fb_no_stream["private_chat"], [])
        self.assertEqual(fb_no_stream["unread_private_chat_count"], 3)
        self.assertEqual(fb_no_stream["memory"], ["喜欢喝拿铁", "晚上爱看海"])

        # 3. Fallback WITH stream_id uses maivalley/{stream_id}/{cid}
        legacy_with_stream = dict(legacy_obs, stream_id="s_abc", cursor=7)
        fb_with_stream = extract_resident_context(legacy_with_stream)
        self.assertEqual(fb_with_stream["memory_scope"], "maivalley/s_abc/clover")
        self.assertNotIn("memory_scope_warning", fb_with_stream)
        self.assertEqual(fb_with_stream["private_chat"], [])
        self.assertEqual(fb_with_stream["unread_private_chat_count"], 3)

    def test_match_journal_entries_ranks_all_terms_and_caps_at_five(self) -> None:
        entries = [
            {"id": f"j{i}", "stamp": f"04/0{i}", "kind": "fish", "summary": f"在栈桥钓到海鱼{i}"}
            for i in range(1, 8)
        ]
        entries.insert(3, {"id": "best", "stamp": "04/09", "kind": "fish", "summary": "在南栈桥钓到黄金鲈鱼"})
        matches = match_journal_entries(entries, "栈桥 黄金鲈鱼", limit=5)
        self.assertEqual(len(matches), 5)
        self.assertEqual(matches[0]["id"], "best")
        # Limit above 5 is still capped at 5
        self.assertEqual(len(match_journal_entries(entries, "栈桥", limit=99)), 5)


class TestSdkStandbyAndMemory(unittest.TestCase):
    def setUp(self) -> None:
        self.gw = _StatefulFakeGateway()

    def tearDown(self) -> None:
        self.gw.close()

    def test_context_gap_events_multipage_no_ack_and_stream_switch(self) -> None:
        self.gw.page_size_cap = 2  # force multi-page pagination
        self.gw.push_event("clover", "ambient_change", {"sky": "clear"}, priority="passive")  # cursor 1

        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            ctx = cli.resident_context(token="mvr_clover", char_id="clover")
            self.assertTrue(ctx["ok"])
            self.assertTrue(ctx["read_only"])
            self.assertFalse(ctx["has_lease"])
            self.assertFalse(self.gw.has_lease("clover"))
            self.assertEqual(ctx["cursor"], 1)
            self.assertEqual(ctx["stream_id"], "stream_clover_save1")
            self.assertEqual(ctx["resident_context"]["memory_scope"], "maivalley/stream_clover_save1/clover")

            # Interactions occur AFTER resident_context() and BEFORE wait_interaction() across 3 pages!
            self.gw.push_event("clover", "ambient_change", {"wind": 1}, priority="passive")  # 2 (ignored)
            self.gw.push_event("clover", "companion_moment", {"text": "自发气泡"}, priority="passive")  # 3 (ignored: non-player)
            self.gw.push_event("clover", "tabletop_invite", {"table_id": "t1"}, priority="high")  # 4 (matched)
            self.gw.push_event("clover", "control_handoff", {"owner": "autonomy"}, priority="high")  # 5 (ignored)
            self.gw.push_event("clover", "direct_chat", {"text": "在院子里吗？"}, priority="high")  # 6 (matched, highest prio)
            self.gw.push_event("clover", "companion_moment", {"source": "player", "text": "摸摸头"}, priority="passive")  # 7 (matched)

            w = cli.wait_interaction(timeout_s=2.0, poll_interval_s=0.05, max_poll_interval_s=0.1)
            self.assertTrue(w["ok"])
            self.assertTrue(w["triggered"])
            self.assertFalse(w["timed_out"])
            self.assertEqual(w["cursor"], 7)
            self.assertEqual([e["cursor"] for e in w["events"]], [4, 6, 7])
            self.assertEqual(w["primary_event"]["kind"], "direct_chat")
            self.assertEqual(w["ignored_count"], 3)
            self.assertFalse(self.gw.has_lease("clover"))
            # NEVER called events.ack!
            self.assertFalse(any(c["method"] == "events.ack" for c in self.gw.calls))

            # Save-slot switch to stream2 with HIGHER cursor (pre-existing events 1..15) must NOT leak old events!
            self.gw.switch_stream(
                "clover",
                "stream_clover_save2",
                preloaded_events=[
                    {"cursor": i, "kind": "direct_chat", "payload": {"text": f"old_save2_{i}"}}
                    for i in range(1, 16)
                ],
            )

            def _push_fresh_after_switch():
                time.sleep(0.15)
                self.gw.push_event("clover", "player_interaction", {"action": "wave"}, priority="high")  # cursor 16

            t = threading.Thread(target=_push_fresh_after_switch, daemon=True)
            t.start()
            w2 = cli.wait_interaction(timeout_s=2.0, poll_interval_s=0.05, max_poll_interval_s=0.08)
            t.join(timeout=2.0)
            self.assertTrue(w2["ok"])
            self.assertTrue(w2["triggered"])
            self.assertTrue(w2["stream_changed"])
            self.assertEqual(w2["previous_stream_id"], "stream_clover_save1")
            self.assertEqual(w2["stream_id"], "stream_clover_save2")
            self.assertEqual(w2["cursor"], 16)
            self.assertEqual([e["cursor"] for e in w2["events"]], [16])
            self.assertEqual(w2["events"][0]["kind"], "player_interaction")

            # Save-slot switch to stream3 with LOWER cursor (2 < 16) must re-anchor and catch cursor 3!
            self.gw.switch_stream(
                "clover",
                "stream_clover_save3",
                preloaded_events=[
                    {"cursor": 1, "kind": "direct_chat", "payload": {"text": "old3_1"}},
                    {"cursor": 2, "kind": "light_touch", "payload": {"source": "player"}},
                ],
            )
            w3_timeout = cli.wait_interaction(timeout_s=0.05, poll_interval_s=0.02, max_poll_interval_s=0.04)
            self.assertTrue(w3_timeout["ok"])
            self.assertTrue(w3_timeout["timed_out"])
            self.assertTrue(w3_timeout["stream_changed"])
            self.assertEqual(w3_timeout["stream_id"], "stream_clover_save3")
            self.assertEqual(w3_timeout["cursor"], 2)
            self.assertEqual(w3_timeout["events"], [])

            self.gw.push_event("clover", "light_touch", {"source": "desktop_pet"}, priority="passive")  # cursor 3
            w3_hit = cli.wait_interaction(timeout_s=0.5, poll_interval_s=0.02, max_poll_interval_s=0.04)
            self.assertTrue(w3_hit["ok"])
            self.assertTrue(w3_hit["triggered"])
            self.assertEqual([e["cursor"] for e in w3_hit["events"]], [3])

    def test_take_control_non_preemptive_player_priority_and_edit_memory(self) -> None:
        # 1. Another client holds lease -> take_control returns lease_held without stealing
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as holder:
            self.assertTrue(holder.authenticate("mvr_clover", char_id="clover", acquire_lease=True)["ok"])
            with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as contender:
                tc_blocked = contender.take_control("mvr_clover", char_id="clover")
                self.assertFalse(tc_blocked["ok"])
                self.assertEqual(tc_blocked["reason"], "lease_held")
                self.assertEqual(tc_blocked["holder_kind"], "agent")
            holder.release()

        # 2. Player priority -> take_control yields and releases tentative lease
        self.gw.control_owner["clover"] = "player"
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            tc_player = cli.take_control("mvr_clover", char_id="clover")
            self.assertFalse(tc_player["ok"])
            self.assertEqual(tc_player["reason"], "preempted_by_player")
            self.assertFalse(tc_player["has_lease"])
            self.assertFalse(self.gw.has_lease("clover"))
            self.assertIn("resident_context", tc_player)

        # 3. Normal take_control -> edit_memory (add/replace/remove) + classic edit_document -> wait_interaction releases lease!
        self.gw.control_owner["clover"] = "autonomy"
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            tc = cli.take_control("mvr_clover", char_id="clover")
            self.assertTrue(tc["ok"])
            self.assertTrue(tc["has_lease"])
            self.assertTrue(self.gw.has_lease("clover"))
            rev = tc["resident_context"]["document"]["revision"]

            r_add = cli.edit_memory("add", rev, text="喜欢在栈桥钓鱼", request_id="m_add")
            self.assertTrue(r_add["ok"])
            self.assertIn("喜欢在栈桥钓鱼", r_add["memory"])

            r_rep = cli.edit_memory("replace", r_add["document_revision"], old_text="喜欢在栈桥钓鱼", text="喜欢傍晚在栈桥钓鱼", request_id="m_rep")
            self.assertTrue(r_rep["ok"])
            self.assertIn("喜欢傍晚在栈桥钓鱼", r_rep["memory"])

            r_rem = cli.edit_memory("remove", r_rep["document_revision"], old_text="喜欢傍晚在栈桥钓鱼", request_id="m_rem")
            self.assertTrue(r_rem["ok"])
            self.assertNotIn("喜欢傍晚在栈桥钓鱼", r_rem["memory"])

            r_classic = cli.edit_document("# 麦麦\n更新后的档案", r_rem["document_revision"], request_id="m_doc")
            self.assertTrue(r_classic["ok"])

            # Local validation for edit_memory
            with self.assertRaises(ValueError):
                cli.edit_memory("wipe", 1, request_id="bad_op")
            with self.assertRaises(ValueError):
                cli.edit_memory("add", 1, text="  ", request_id="bad_add")
            with self.assertRaises(ValueError):
                cli.edit_memory("replace", 1, old_text="a", text="", request_id="bad_rep")

            # wait_interaction releases the active lease first and returns read-only on timeout
            w_out = cli.wait_interaction(
                timeout_s=0.05,
                token="mvr_clover",
                char_id="clover",
                poll_interval_s=0.02,
                max_poll_interval_s=0.04,
            )
            self.assertTrue(w_out["ok"])
            self.assertTrue(w_out["released_lease"])
            self.assertTrue(w_out["timed_out"])
            self.assertFalse(self.gw.has_lease("clover"))

    def test_identity_safety_on_reconnect_timeout_and_recall(self) -> None:
        # 1. Reconnect after drop verifies identity strictly
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            self.assertTrue(cli.resident_context(token="mvr_clover", char_id="clover")["ok"])
            self.gw.drop_next_events_read_count = 1
            self.gw.spoof_next_auth_cid = "starter_uchi"
            res = cli.wait_interaction(
                timeout_s=1.0,
                token="mvr_clover",
                char_id="clover",
                poll_interval_s=0.02,
                max_poll_interval_s=0.04,
            )
            self.assertFalse(res["ok"])
            self.assertEqual(res["reason"], "identity_mismatch")

        # 2. Timeout final observe identity mismatch is rejected
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            self.assertTrue(cli.resident_context(token="mvr_clover", char_id="clover")["ok"])
            self.gw.spoof_next_observe_cid = "starter_uchi"
            res = cli.wait_interaction(
                timeout_s=0.02,
                token="mvr_clover",
                char_id="clover",
                poll_interval_s=0.01,
                max_poll_interval_s=0.02,
            )
            self.assertFalse(res["ok"])
            self.assertEqual(res["reason"], "observe_identity_mismatch")

        # 3. Cross-resident event in events.read is rejected
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            self.assertTrue(cli.resident_context(token="mvr_clover", char_id="clover")["ok"])
            self.gw.spoof_next_events_cid = "starter_uchi"
            res = cli.wait_interaction(timeout_s=0.05, poll_interval_s=0.01)
            self.assertFalse(res["ok"])
            self.assertEqual(res["reason"], "identity_mismatch")

        # 4. Read-only recall searches journal.personal (up to 160) and returns <= 5 matches
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            self.assertTrue(cli.authenticate_readonly("mvr_clover", char_id="clover")["ok"])
            rec = cli.recall("钓到", limit=5)
            self.assertTrue(rec["ok"])
            self.assertTrue(rec["read_only"])
            self.assertEqual(rec["count"], 5)
            self.assertFalse(self.gw.has_lease("clover"))

    def test_legacy_observe_fallback_fills_stream_id_and_maivalley_memory_scope(self) -> None:
        self.gw.include_top_resident_context = False
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            ctx = cli.resident_context(token="mvr_clover", char_id="clover")
            self.assertTrue(ctx["ok"])
            self.assertEqual(ctx["stream_id"], "stream_clover_save1")
            self.assertEqual(ctx["resident_context"]["memory_scope"], "maivalley/stream_clover_save1/clover")
            self.assertNotIn("memory_scope_warning", ctx["resident_context"])
            self.assertEqual(ctx["resident_context"]["private_chat"], [])
            self.assertEqual(ctx["resident_context"]["unread_private_chat_count"], 1)

        # When neither observe nor events.read supplies a reliable stream_id, memory_scope MUST stay ""!
        self.gw.streams["clover"]["stream_id"] = ""
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            ctx_empty = cli.resident_context(token="mvr_clover", char_id="clover")
            self.assertTrue(ctx_empty["ok"])
            self.assertEqual(ctx_empty["resident_context"]["memory_scope"], "")
            self.assertIn("memory_scope_warning", ctx_empty["resident_context"])

    def test_non_busy_polling_cursor_gap_and_observe_stream_race(self) -> None:
        # 1. Gentle backoff polling (never busy-polls)
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            self.assertTrue(cli.resident_context(token="mvr_clover", char_id="clover")["ok"])
            before_reads = sum(1 for c in self.gw.calls if c["method"] == "events.read")
            w = cli.wait_interaction(
                timeout_s=0.35,
                token="mvr_clover",
                char_id="clover",
                poll_interval_s=0.1,
                max_poll_interval_s=0.2,
            )
            after_reads = sum(1 for c in self.gw.calls if c["method"] == "events.read")
            self.assertTrue(w["ok"])
            self.assertTrue(w["timed_out"])
            self.assertLessEqual(after_reads - before_reads, 5, "wait_interaction must not busy-poll")

        # 2. cursor_gap surfaced cleanly while still delivering available matching events
        with self.gw.lock:
            self.gw.streams["clover"]["events"] = [
                {"cursor": 50, "char_id": "clover", "kind": "direct_chat", "priority": "high", "payload": {"text": "gap后消息"}}
            ]
            self.gw.streams["clover"]["latest_cursor"] = 50
            self.gw.streams["clover"]["earliest_seq"] = 50
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            self.assertTrue(cli.authenticate_readonly("mvr_clover", char_id="clover")["ok"])
            w_gap = cli.wait_interaction(
                timeout_s=0.1,
                cursor=5,
                stream_id="stream_clover_save1",
                poll_interval_s=0.02,
            )
            self.assertTrue(w_gap["ok"])
            self.assertTrue(w_gap["cursor_gap"])
            self.assertEqual(w_gap["earliest_available_seq"], 50)
            self.assertTrue(w_gap["triggered"])
            self.assertEqual(w_gap["events"][0]["cursor"], 50)

        # 3. Save switches in the tiny window between events.read and final observe -> never pair old events with new save!
        self.gw.switch_stream("clover", "stream_clover_raceA")
        self.gw.push_event("clover", "direct_chat", {"text": "saveA_msg"}, priority="high")

        switched = {"done": False}

        def _switch_before_observe(method: str, params: Dict[str, Any], state: Dict[str, Any]) -> Optional[Dict[str, Any]]:
            if method == "self.observe" and not switched["done"]:
                switched["done"] = True
                self.gw.streams["clover"] = {
                    "stream_id": "stream_clover_raceB",
                    "latest_cursor": 0,
                    "acked_cursor": 0,
                    "events": [],
                    "earliest_seq": 1,
                }
                self.gw.world_epoch += 1
            return None

        self.gw.custom_hook = _switch_before_observe
        try:
            with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
                self.assertTrue(cli.authenticate_readonly("mvr_clover", char_id="clover")["ok"])
                w_race = cli.wait_interaction(
                    timeout_s=0.2,
                    cursor=0,
                    stream_id="stream_clover_raceA",
                    poll_interval_s=0.02,
                )
                self.assertTrue(w_race["ok"])
                self.assertTrue(w_race["stream_changed"])
                self.assertEqual(w_race["previous_stream_id"], "stream_clover_raceA")
                self.assertEqual(w_race["stream_id"], "stream_clover_raceB")
                self.assertEqual(w_race["events"], [])
                self.assertFalse(w_race["triggered"])
        finally:
            self.gw.custom_hook = None

    def test_reconnect_on_drop_succeeds_when_identity_matches(self) -> None:
        self.gw.drop_next_events_read_count = 1
        with MaiValleyResidentClient(port=self.gw.port, timeout=3.0) as cli:
            self.assertTrue(cli.resident_context(token="mvr_clover", char_id="clover")["ok"])
            self.gw.push_event("clover", "player_interaction", {"source": "player"}, priority="high")
            w = cli.wait_interaction(
                timeout_s=1.0,
                token="mvr_clover",
                char_id="clover",
                poll_interval_s=0.02,
                max_poll_interval_s=0.05,
            )
            self.assertTrue(w["ok"])
            self.assertTrue(w["triggered"])
            self.assertEqual(w["char_id"], "clover")
            self.assertEqual(w["events"][0]["kind"], "player_interaction")


class TestMcpStandbyTools(unittest.TestCase):
    def setUp(self) -> None:
        self.gw = _StatefulFakeGateway()
        self.tmp = tempfile.TemporaryDirectory()
        self.tok_clover = Path(self.tmp.name) / "clover.token"
        self.tok_uchi = Path(self.tmp.name) / "starter_uchi.token"
        self.tok_res1 = Path(self.tmp.name) / "res_000001.token"
        self.tok_comp = Path(self.tmp.name) / "clover.companion.token"
        self.tok_clover.write_text("mvr_clover", encoding="utf-8")
        self.tok_uchi.write_text("mvr_uchi", encoding="utf-8")
        self.tok_res1.write_text("mvr_res1", encoding="utf-8")
        self.tok_comp.write_text("mvc_clover", encoding="utf-8")

    def tearDown(self) -> None:
        self.gw.close()
        self.tmp.cleanup()

    def _base_env(self, extra: Dict[str, str]) -> Dict[str, str]:
        env = dict(os.environ)
        for k in list(env.keys()):
            if k.startswith("MAIVALLEY_"):
                env.pop(k, None)
        env["MAIVALLEY_PORT"] = str(self.gw.port)
        env.update(extra)
        return env

    def test_mcp_full_standby_loop_gap_event_edit_memory_recall_and_act_handoff(self) -> None:
        env = self._base_env(
            {
                "MAIVALLEY_RESIDENT": "clover",
                "MAIVALLEY_TOKEN_FILE": str(self.tok_clover),
            }
        )
        proc = _McpProc(env)
        try:
            init = proc.read_reply(proc.send("initialize", {"protocolVersion": "2025-11-25"}) or 1)
            self.assertIn("capabilities", init["result"])
            listing = proc.read_reply(proc.send("tools/list", {}) or 2)
            tool_names = {t["name"] for t in listing["result"]["tools"]}
            for req_t in ("resident_context", "wait_interaction", "take_control", "recall", "observe", "act", "release", "wait_action"):
                self.assertIn(req_t, tool_names)

            # 1. Read-only resident_context -> no lease acquired, anchors cursor
            ctx = proc.call_tool("resident_context", {})
            self.assertTrue(ctx["ok"])
            self.assertTrue(ctx["read_only"])
            self.assertFalse(ctx["has_lease"])
            self.assertFalse(self.gw.has_lease("clover"))
            self.assertEqual(ctx["cursor"], 0)

            idle = proc.call_tool("wait_interaction", {"seconds": 0})
            self.assertTrue(idle["timed_out"])
            self.assertNotIn("resident_context", idle)

            # 2. Interaction occurs AFTER resident_context and BEFORE wait_interaction
            self.gw.push_event("clover", "player_interaction", {"kind": "wave", "source": "player"}, priority="high")

            # 3. wait_interaction immediately receives the gap interaction WITHOUT explicit cursor!
            w1 = proc.call_tool("wait_interaction", {"seconds": 3})
            self.assertTrue(w1["ok"])
            self.assertTrue(w1["triggered"])
            self.assertEqual(w1["resident_context"]["char_id"], "clover")
            self.assertFalse(w1["released_lease"])
            self.assertFalse(w1["has_lease"])
            self.assertEqual(len(w1["events"]), 1)
            self.assertEqual(w1["events"][0]["kind"], "player_interaction")
            self.assertFalse(self.gw.has_lease("clover"))

            # 4. take_control acquires lease & refreshes context, then act edit_document(memory) succeeds
            tc = proc.call_tool("take_control", {})
            self.assertTrue(tc["ok"])
            self.assertTrue(tc["has_lease"])
            self.assertTrue(self.gw.has_lease("clover"))
            rev = tc["resident_context"]["document"]["revision"]

            mem_res = proc.call_tool(
                "act",
                {
                    "verb": "edit_document",
                    "args": {"revision": rev, "memory": {"op": "add", "text": "记得每天看潮汐"}},
                },
            )
            self.assertTrue(mem_res["ok"])
            self.assertIn("记得每天看潮汐", mem_res["memory"])

            # 5. wait_interaction releases lease synchronously and waits read-only for next chat
            wait_id = proc.send("tools/call", {"name": "wait_interaction", "arguments": {"seconds": 6}})
            assert wait_id is not None
            # Wait briefly for lease release on gateway
            t0 = time.monotonic()
            while self.gw.has_lease("clover") and time.monotonic() - t0 < 2.0:
                time.sleep(0.02)
            self.assertFalse(self.gw.has_lease("clover"), "wait_interaction must release held lease")

            # Non-blocking: recall & resident_context succeed IMMEDIATELY while wait_interaction is waiting!
            rec = proc.call_tool("recall", {"query": "咖啡馆"})
            self.assertTrue(rec["ok"])
            self.assertEqual(rec["count"], 2)
            ctx_mid = proc.call_tool("resident_context", {})
            self.assertTrue(ctx_mid["ok"])
            self.assertFalse(ctx_mid["has_lease"])

            # Duplicate wait_interaction on same resident is rejected cleanly
            dup_w = proc.call_tool("wait_interaction", {"seconds": 1})
            self.assertFalse(dup_w["ok"])
            self.assertEqual(dup_w["reason"], "wait_in_progress")

            # Push real player direct_chat -> wakes waiting call
            self.gw.push_event("clover", "direct_chat", {"text": "一起喝咖啡吗"}, priority="high")
            w2_msg = proc.read_reply(wait_id, timeout_s=5.0)
            w2 = json.loads(w2_msg["result"]["content"][0]["text"])
            self.assertTrue(w2["ok"])
            self.assertTrue(w2["triggered"])
            self.assertTrue(w2["released_lease"])
            self.assertEqual(w2["events"][0]["kind"], "direct_chat")
            self.assertFalse(self.gw.has_lease("clover"))

            # 6. Direct act (without take_control) still acquires lease, and release hands it back
            act_res = proc.call_tool("act", {"verb": "react", "args": {"reaction": "wave"}})
            self.assertTrue(act_res["ok"])
            self.assertTrue(self.gw.has_lease("clover"))
            rel_res = proc.call_tool("release", {})
            self.assertTrue(rel_res["ok"])
            self.assertFalse(self.gw.has_lease("clover"))
        finally:
            proc.close()

    def test_mcp_cancel_does_not_block_and_preserves_undelivered_events(self) -> None:
        env = self._base_env(
            {
                "MAIVALLEY_RESIDENT": "clover",
                "MAIVALLEY_TOKEN_FILE": str(self.tok_clover),
            }
        )
        proc = _McpProc(env)
        try:
            proc.read_reply(proc.send("initialize", {"protocolVersion": "2025-11-25"}) or 1)
            self.assertTrue(proc.call_tool("resident_context", {})["ok"])

            wait_id = proc.send("tools/call", {"name": "wait_interaction", "arguments": {"seconds": 30}})
            assert wait_id is not None
            # Confirm other tools are not blocked
            ping_id = proc.send("ping", {})
            assert ping_id is not None
            self.assertEqual(proc.read_reply(ping_id, timeout_s=2.0)["result"], {})

            # Cancel the in-flight wait
            proc.send("notifications/cancelled", {"requestId": wait_id}, notify=True)
            time.sleep(0.1)

            # Subsequent event must still be caught by next wait_interaction
            self.gw.push_event("clover", "light_touch", {"source": "player"}, priority="passive")
            w_after = proc.call_tool("wait_interaction", {"seconds": 3})
            self.assertTrue(w_after["ok"])
            self.assertTrue(w_after["triggered"])
            self.assertEqual(w_after["events"][0]["kind"], "light_touch")
        finally:
            proc.close()

    def test_mcp_both_mode_concurrent_waits_and_n_resident_support(self) -> None:
        # 1. `both` mode: clover and starter_uchi can run wait_interaction concurrently without blocking each other
        env_both = self._base_env(
            {
                "MAIVALLEY_RESIDENT": "both",
                "MAIVALLEY_TOKEN_FILE_CLOVER": str(self.tok_clover),
                "MAIVALLEY_TOKEN_FILE_STARTER_UCHI": str(self.tok_uchi),
            }
        )
        proc = _McpProc(env_both)
        try:
            proc.read_reply(proc.send("initialize", {"protocolVersion": "2025-11-25"}) or 1)
            self.assertTrue(proc.call_tool("resident_context", {"resident": "clover"})["ok"])
            self.assertTrue(proc.call_tool("resident_context", {"resident": "starter_uchi"})["ok"])

            w_clover_id = proc.send("tools/call", {"name": "wait_interaction", "arguments": {"resident": "clover", "seconds": 6}})
            w_uchi_id = proc.send("tools/call", {"name": "wait_interaction", "arguments": {"resident": "starter_uchi", "seconds": 6}})
            assert w_clover_id is not None and w_uchi_id is not None

            # Wake starter_uchi first, then clover
            self.gw.push_event("starter_uchi", "direct_chat", {"text": "搭档忙吗"}, priority="high")
            uchi_msg = proc.read_reply(w_uchi_id, timeout_s=5.0)
            uchi_res = json.loads(uchi_msg["result"]["content"][0]["text"])
            self.assertTrue(uchi_res["ok"])
            self.assertEqual(uchi_res["char_id"], "starter_uchi")
            self.assertEqual(uchi_res["events"][0]["payload"]["text"], "搭档忙吗")

            self.gw.push_event("clover", "table_invite", {"table_id": "t_9"}, priority="high")
            clover_msg = proc.read_reply(w_clover_id, timeout_s=5.0)
            clover_res = json.loads(clover_msg["result"]["content"][0]["text"])
            self.assertTrue(clover_res["ok"])
            self.assertEqual(clover_res["char_id"], "clover")
            self.assertEqual(clover_res["events"][0]["kind"], "table_invite")
        finally:
            proc.close()

        # 2. Created N-resident (`res_000001`) works end-to-end
        env_r1 = self._base_env(
            {
                "MAIVALLEY_RESIDENT": "res_000001",
                "MAIVALLEY_TOKEN_FILE": str(self.tok_res1),
            }
        )
        proc_r1 = _McpProc(env_r1)
        try:
            proc_r1.read_reply(proc_r1.send("initialize", {"protocolVersion": "2025-11-25"}) or 1)
            ctx_r1 = proc_r1.call_tool("resident_context", {})
            self.assertTrue(ctx_r1["ok"])
            self.assertEqual(ctx_r1["char_id"], "res_000001")
            rec_r1 = proc_r1.call_tool("recall", {"query": "松林"})
            self.assertTrue(rec_r1["ok"])
            self.assertEqual(rec_r1["count"], 1)
            tc_r1 = proc_r1.call_tool("take_control", {})
            self.assertTrue(tc_r1["ok"])
            self.assertTrue(self.gw.has_lease("res_000001"))
            w_r1 = proc_r1.call_tool("wait_interaction", {"seconds": 0})
            self.assertTrue(w_r1["ok"])
            self.assertTrue(w_r1["released_lease"])
            self.assertFalse(self.gw.has_lease("res_000001"))
        finally:
            proc_r1.close()

    def test_mcp_companion_mode_permissions_and_zero_standing_lease(self) -> None:
        env_comp = self._base_env(
            {
                "MAIVALLEY_RESIDENT": "clover",
                "MAIVALLEY_TOKEN_FILE": str(self.tok_comp),
                "MAIVALLEY_COMPANION_MODE": "1",
            }
        )
        self.gw.companion_observe_allowed["clover"] = True
        self.gw.companion_action_allowed["clover"] = False
        proc = _McpProc(env_comp)
        try:
            proc.read_reply(proc.send("initialize", {"protocolVersion": "2025-11-25"}) or 1)
            # Observe-only companion permissions allow resident_context, recall, wait_interaction
            ctx = proc.call_tool("resident_context", {})
            self.assertTrue(ctx["ok"])
            self.assertFalse(self.gw.has_lease("clover"))
            rec = proc.call_tool("recall", {"query": "海鲈鱼"})
            self.assertTrue(rec["ok"])
            self.assertEqual(rec["count"], 1)
            self.gw.push_event("clover", "direct_chat", {"text": "你好麦麦"}, priority="high")
            w = proc.call_tool("wait_interaction", {"seconds": 2})
            self.assertTrue(w["ok"])
            self.assertTrue(w["triggered"])
            self.assertFalse(self.gw.has_lease("clover"))

            # Action disabled -> take_control rejected with companion_action_not_authorized
            tc_denied = proc.call_tool("take_control", {})
            self.assertFalse(tc_denied["ok"])
            self.assertEqual(tc_denied["reason"], "companion_action_not_authorized")

            # Action enabled -> take_control succeeds on short lease and leaves ZERO standing lease!
            self.gw.companion_action_allowed["clover"] = True
            tc_ok = proc.call_tool("take_control", {})
            self.assertTrue(tc_ok["ok"])
            self.assertTrue(tc_ok.get("companion_short_lease"))
            self.assertFalse(tc_ok["has_lease"])
            self.assertFalse(self.gw.has_lease("clover"))

            # Observe disabled -> resident_context, wait_interaction, recall all rejected!
            self.gw.companion_observe_allowed["clover"] = False
            self.assertEqual(proc.call_tool("resident_context", {})["reason"], "companion_observe_not_authorized")
            self.assertEqual(proc.call_tool("recall", {"query": "海"})["reason"], "companion_observe_not_authorized")
            self.assertEqual(proc.call_tool("wait_interaction", {"seconds": 0})["reason"], "companion_observe_not_authorized")
        finally:
            proc.close()

    def test_mcp_schema_validation_for_new_tools_and_edit_document_memory(self) -> None:
        tools = mcp.tools_for("clover")
        self.assertTrue(mcp.valid(tools["wait_interaction"]["inputSchema"], {}))
        self.assertTrue(mcp.valid(tools["wait_interaction"]["inputSchema"], {"seconds": 30, "cursor": 0, "stream_id": "s1", "kinds": ["direct_chat"]}))
        self.assertFalse(mcp.valid(tools["wait_interaction"]["inputSchema"], {"seconds": -1}))
        self.assertFalse(mcp.valid(tools["wait_interaction"]["inputSchema"], {"seconds": 301}))
        self.assertFalse(mcp.valid(tools["wait_interaction"]["inputSchema"], {"kinds": []}))
        self.assertFalse(mcp.valid(tools["wait_interaction"]["inputSchema"], {"kinds": [""]}))
        self.assertFalse(mcp.valid(tools["wait_interaction"]["inputSchema"], {"kinds": [123]}))
        self.assertTrue(mcp.valid(tools["recall"]["inputSchema"], {"query": "鱼", "limit": 5}))
        self.assertFalse(mcp.valid(tools["recall"]["inputSchema"], {}))
        self.assertFalse(mcp.valid(tools["recall"]["inputSchema"], {"query": "鱼", "limit": 6}))

        # validate_verb_args for edit_document memory ops vs classic edit_document
        self.assertIsNone(mcp.validate_verb_args("clover", "edit_document", {"text": "hello", "revision": 1}))
        self.assertIsNone(mcp.validate_verb_args("clover", "edit_document", {"revision": 1, "memory": {"op": "add", "text": "短句"}}))
        self.assertIsNone(mcp.validate_verb_args("clover", "edit_document", {"revision": 1, "memory": {"op": "replace", "old_text": "旧", "text": "新"}}))
        self.assertIsNone(mcp.validate_verb_args("clover", "edit_document", {"revision": 1, "memory": {"op": "remove", "old_text": "旧"}}))
        self.assertEqual(
            mcp.validate_verb_args("clover", "edit_document", {"revision": 1, "memory": {"op": "bad"}})["reason"],
            "invalid_params",
        )
        self.assertEqual(
            mcp.validate_verb_args("clover", "edit_document", {"revision": 1, "memory": {"op": "add", "text": "  "}})["reason"],
            "invalid_params",
        )
        self.assertEqual(
            mcp.validate_verb_args("clover", "edit_document", {"text": "x", "revision": 1, "memory": {"op": "add", "text": "短句"}})["reason"],
            "invalid_params",
        )
        self.assertEqual(
            mcp.validate_verb_args("clover", "edit_document", {"revision": 1, "memory": {"op": "remove", "text": "旧"}})["reason"],
            "invalid_params",
        )

    def test_sdk_wait_interaction_preserves_cursor_on_cancel_or_observe_failure(self) -> None:
        token = "mvr_clover"
        cli = MaiValleyResidentClient(port=self.gw.port, timeout=3.0)
        try:
            init = cli.resident_context(token=token, char_id="clover")
            self.assertTrue(init["ok"])
            start_cursor = int(init["cursor"])
            self.gw.push_event("clover", "direct_chat", {"text": "在吗麦麦？"}, priority="high")

            # Case 1: cancel_event is already set right as wait_interaction reads events -> cursor MUST NOT advance
            cancel_ev = threading.Event()
            orig_drain = cli.drain_events

            def _drain_then_cancel(*args: Any, **kwargs: Any) -> Dict[str, Any]:
                out = orig_drain(*args, **kwargs)
                cancel_ev.set()
                return out

            cli.drain_events = _drain_then_cancel  # type: ignore[method-assign]
            res_cancel = cli.wait_interaction(timeout_s=2.0, token=token, char_id="clover", cancel_event=cancel_ev)
            cli.drain_events = orig_drain  # type: ignore[method-assign]
            self.assertFalse(res_cancel["ok"])
            self.assertEqual(res_cancel["reason"], "cancelled")
            self.assertEqual(res_cancel["cursor"], start_cursor)
            self.assertEqual(cli.event_cursor, start_cursor)

            # Case 1b: cancel_event is triggered AFTER final observe() returns inside _finalize -> cursor MUST NOT advance
            cancel_in_obs = threading.Event()
            orig_obs_cancel = cli.observe

            def _observe_then_cancel(*args: Any, **kwargs: Any) -> Dict[str, Any]:
                out_obs = orig_obs_cancel(*args, **kwargs)
                cancel_in_obs.set()
                return out_obs

            cli.observe = _observe_then_cancel  # type: ignore[method-assign]
            res_cancel_obs = cli.wait_interaction(
                timeout_s=2.0,
                token=token,
                char_id="clover",
                cancel_event=cancel_in_obs,
            )
            cli.observe = orig_obs_cancel  # type: ignore[method-assign]
            self.assertFalse(res_cancel_obs["ok"])
            self.assertEqual(res_cancel_obs["reason"], "cancelled")
            self.assertEqual(res_cancel_obs["cursor"], start_cursor)
            self.assertEqual(cli.event_cursor, start_cursor)

            # Case 2: finalize observe fails transiently (e.g. busy) -> cursor MUST NOT advance
            orig_observe = cli.observe
            cli.observe = lambda *a, **kw: {"ok": False, "reason": "busy"}  # type: ignore[method-assign]
            res_busy = cli.wait_interaction(timeout_s=2.0, token=token, char_id="clover")
            cli.observe = orig_observe  # type: ignore[method-assign]
            self.assertFalse(res_busy["ok"])
            self.assertEqual(res_busy["reason"], "busy")
            self.assertEqual(cli.event_cursor, start_cursor)

            # Next clean wait_interaction STILL delivers the direct_chat interaction!
            res_ok = cli.wait_interaction(timeout_s=2.0, token=token, char_id="clover")
            self.assertTrue(res_ok["ok"])
            self.assertTrue(res_ok["triggered"])
            self.assertEqual(res_ok["primary_event"]["kind"], "direct_chat")
            self.assertGreater(int(cli.event_cursor or 0), start_cursor)
        finally:
            cli.close()


    def test_sdk_wait_finalize_stream_switch_plus_cancel_keeps_cursor_and_next_wait_delivers(self) -> None:
        token = "mvr_clover"
        cli = MaiValleyResidentClient(port=self.gw.port, timeout=3.0)
        try:
            init = cli.resident_context(token=token, char_id="clover")
            self.assertTrue(init["ok"])
            start_cursor = int(init["cursor"])
            start_stream = str(init["stream_id"])
            self.gw.push_event("clover", "direct_chat", {"text": "切档前的消息"}, priority="high")

            # The save switches while the final observe() runs, and the caller cancels right after it returns.
            cancel_ev = threading.Event()
            switched = {"done": False}

            def _switch_during_observe(method: str, params: Dict[str, Any], state: Dict[str, Any]) -> Optional[Dict[str, Any]]:
                if method == "self.observe" and not switched["done"]:
                    switched["done"] = True
                    self.gw.streams["clover"] = {
                        "stream_id": "stream_clover_finalB",
                        "latest_cursor": 7,
                        "acked_cursor": 0,
                        "events": [],
                        "earliest_seq": 1,
                    }
                    self.gw.world_epoch += 1
                return None

            orig_obs = cli.observe
            observe_kwargs: List[Dict[str, Any]] = []

            def _observe_then_cancel(*args: Any, **kwargs: Any) -> Dict[str, Any]:
                observe_kwargs.append(dict(kwargs))
                out_obs = orig_obs(*args, **kwargs)
                cancel_ev.set()
                return out_obs

            self.gw.custom_hook = _switch_during_observe
            cli.observe = _observe_then_cancel  # type: ignore[method-assign]
            try:
                res = cli.wait_interaction(timeout_s=2.0, token=token, char_id="clover", cancel_event=cancel_ev)
            finally:
                cli.observe = orig_obs  # type: ignore[method-assign]
                self.gw.custom_hook = None
            self.assertTrue(switched["done"])
            self.assertTrue(observe_kwargs and observe_kwargs[-1].get("commit_cursor") is False)
            self.assertFalse(res["ok"])
            self.assertEqual(res["reason"], "cancelled")
            self.assertEqual(res["cursor"], start_cursor)
            self.assertEqual(res["stream_id"], start_stream)
            # Neither the new save's stream id nor its cursor leaked into the client anchor.
            self.assertEqual(cli.event_stream_id, start_stream)
            self.assertEqual(cli.event_cursor, start_cursor)

            # The next wait re-anchors on the live save without pairing old-save events with new-save context.
            res_next = cli.wait_interaction(timeout_s=0.3, token=token, char_id="clover", poll_interval_s=0.05)
            self.assertTrue(res_next["ok"])
            self.assertTrue(res_next["stream_changed"])
            self.assertEqual(res_next["stream_id"], "stream_clover_finalB")
            self.assertEqual(res_next["events"], [])
            self.assertEqual(cli.event_stream_id, "stream_clover_finalB")
            self.assertEqual(cli.event_cursor, 7)

            # Messages arriving on the live save after that are delivered, none are skipped.
            self.gw.push_event("clover", "direct_chat", {"text": "切档后的消息"}, priority="high")
            res_after = cli.wait_interaction(timeout_s=2.0, token=token, char_id="clover", poll_interval_s=0.05)
            self.assertTrue(res_after["ok"])
            self.assertTrue(res_after["triggered"])
            self.assertEqual(res_after["primary_event"]["payload"]["text"], "切档后的消息")
            self.assertEqual(cli.event_cursor, 8)
        finally:
            cli.close()

if __name__ == "__main__":
    unittest.main()
