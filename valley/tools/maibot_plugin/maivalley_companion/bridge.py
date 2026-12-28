"""Zero-dependency NDJSON JSON-RPC 2.0 companion bridge to MaiValley IsleResidentGateway.

Design invariants:
1. Read-only inspection (`get_status`, `get_harvest`, `poll_proactive_moments`) ALWAYS connects with
   `acquire_lease=False, client_kind="maibot_companion"`. It NEVER acquires a resident lease, NEVER
   stops `hero_life` autonomous life, and NEVER conflicts with another Resident Agent.
2. Island actions (`go_fishing`, `go_home_rest`, `visit_partner`, `do_activity`, `cancel_action`)
   ALWAYS use `acquire_lease=True, takeover=False, client_kind="maibot_companion", lease_ttl_ms<=15000`,
   validate explicit game-side companion permission (`allow_game_actions`), respect other Agents
   (`lease_held`) and player priority (`player_priority_active`), and ALWAYS release the lease in
   `finally:` so local autonomous life seamlessly continues.
3. Only allowlisted structured island intents are exposed; chat text is NEVER evaluated as arbitrary
   commands.
"""

from __future__ import annotations

import errno
import json
import os
import socket
import time
import uuid
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 19780
MAX_LINE_BYTES = 8 * 1024 * 1024
COMPANION_CLIENT_KIND = "maibot_companion"
COMPANION_LEASE_TTL_MS = 15000

SAFE_ACTIVITY_KINDS = ("read", "sit", "stroll", "view", "shop", "rest", "sleep")
SAFE_SHOP_ROOMS = ("", "main", "left", "clothes", "right", "upstairs")
SAFE_REACTIONS = ("wave", "happy", "heart", "music", "sparkle", "greeting", "joy", "pride", "bashful")

ERROR_MESSAGES: Dict[str, str] = {
    "need_rod": "背包里没有钓竿，先准备一根钓竿再去钓鱼吧。",
    "no_bite": "等了一会儿，没有鱼咬钩。",
    "escaped": "鱼跑掉了。",
    "missing_token": "尚未配置 MaiValley 伴侣令牌。请在游戏「掌机 → 系统设置 → 麦麦接入 → 伴侣令牌」生成伴侣令牌并填入插件配置或 MAIVALLEY_TOKEN_FILE。",
    "invalid_token": "伴侣网关令牌无效或已被吊销，请在游戏中重新生成令牌并更新配置。",
    "companion_token_scope_mismatch": "伴侣令牌仅可用于麦麦伴侣连接，无法以独立 Agent 身份登录。",
    "connection_refused": "当前无法连接到麦麦岛游戏客户端，请确认 MaiValley 正在运行且未禁用本地居民网关。",
    "companion_observe_not_authorized": "游戏内已关闭「共享岛上实况」授权，当前无法读取麦麦岛状态。",
    "companion_action_not_authorized": "游戏内尚未开启「允许 MaiBot 执行岛上行动」授权，请先在「系统设置 → 麦麦接入」中打开后再试。",
    "lease_held": "当前有另一位居民 Agent 正在控制该角色，已尊重对方租约，未强行打断。",
    "player_priority_active": "玩家当前正在直接操作角色，已尊重玩家优先权，未强行介入。",
    "wrong_role": "当前绑定的居民角色不支持该项行动。",
    "isle_not_ready": "麦麦岛仍在登岛引导或加载中，暂不可查询或行动。",
    "unreachable": "目标位置当前不可达。",
    "busy": "角色正在忙碌或处于无法切换动作的状态。",
    "wrong_location": "当前所在位置或设施尚不满足该活动条件（例如尚未搭起小屋或缺少对应家具）。",
    "activity_in_progress": "角色正在进行另一项活动，需要先结束或取消后再切换。",
    "activity_changed": "角色活动状态刚刚变化，请重新确认后再试。",
    "invalid_fishing_spot": "当前位置离鱼影太远，需要先走到岸边再甩竿。",
    "no_fish_nearby": "水边暂时没有鱼影，角色已先走到岸边，稍后可再试。",
}


class GatewayRpcError(RuntimeError):
    """Structured error from MaiValley Resident Gateway."""

    def __init__(self, code: int, message: str, data: Any = None) -> None:
        super().__init__(f"Gateway RPC error {code}: {message}")
        self.code = code
        self.message = message
        self.data = data

    @property
    def reason(self) -> str:
        if isinstance(self.data, dict) and self.data.get("reason"):
            return str(self.data["reason"])
        return self.message or f"rpc_error_{self.code}"


def describe_error(reason: str, fallback: str = "") -> str:
    clean = str(reason or "").strip()
    if clean in ERROR_MESSAGES:
        return ERROR_MESSAGES[clean]
    if fallback:
        return fallback
    return f"麦麦岛操作未完成（{clean or 'unknown_error'}）。"


@dataclass
class BridgeConfig:
    host: str = DEFAULT_HOST
    port: int = 0  # 0 = auto-discover resident_gateway_port.json / MAIVALLEY_PORT / 19780
    resident_id: str = "clover"
    token: str = ""
    token_file: str = ""
    timeout_s: float = 8.0
    lease_ttl_ms: int = COMPANION_LEASE_TTL_MS

    def resolve_token(self) -> str:
        if self.token and self.token.strip():
            return self.token.strip()
        tf = self.token_file.strip() if self.token_file else ""
        if tf:
            p = Path(tf).expanduser()
            if p.is_file():
                return p.read_text(encoding="utf-8").strip()
        upper = self.resident_id.strip().upper()
        for env_key in (f"MAIVALLEY_TOKEN_FILE_{upper}", "MAIVALLEY_TOKEN_FILE"):
            ep = os.environ.get(env_key, "").strip()
            if ep:
                p = Path(ep).expanduser()
                if p.is_file():
                    return p.read_text(encoding="utf-8").strip()
        for env_key in (f"MAIVALLEY_TOKEN_{upper}", "MAIVALLEY_TOKEN"):
            tv = os.environ.get(env_key, "").strip()
            if tv:
                return tv
        cid_l = self.resident_id.strip().lower()
        comp_f = Path.home() / ".config" / "maivalley" / f"{cid_l}.companion.token"
        if comp_f.is_file():
            tok = comp_f.read_text(encoding="utf-8").strip()
            if tok:
                return tok
        default_f = Path.home() / ".config" / "maivalley" / f"{cid_l}.token"
        if default_f.is_file():
            tok = default_f.read_text(encoding="utf-8").strip()
            if tok:
                return tok
        return discover_local_token(cid_l, prefer_companion=True)

    def resolve_port(self) -> int:
        if int(self.port) > 0:
            return int(self.port)
        env_p = os.environ.get("MAIVALLEY_PORT", os.environ.get("MAI_VALLEY_RESIDENT_PORT", "")).strip()
        if env_p.isdigit() and int(env_p) > 0:
            return int(env_p)
        return discover_local_port(DEFAULT_PORT)


def _godot_userdata_roots() -> List[Path]:
    home = Path.home()
    roots: List[Path] = []
    xdg_data = os.environ.get("XDG_DATA_HOME", "").strip()
    if xdg_data:
        roots.append(Path(xdg_data) / "godot" / "app_userdata")
    roots.extend(
        [
            home / "Library" / "Application Support" / "Godot" / "app_userdata",
            home / ".local" / "share" / "godot" / "app_userdata",
        ]
    )
    appdata = os.environ.get("APPDATA", "").strip()
    if appdata:
        roots.append(Path(appdata) / "Godot" / "app_userdata")
    return roots


def discover_local_token(resident_id: str, prefer_companion: bool = True) -> str:
    """Checks Godot app_userdata fallback token files, preferring issued_companion_token_<cid>.txt."""
    safe_cid = "".join(ch for ch in resident_id.strip().lower() if ch.isalnum() or ch in ("_", "-"))
    if not safe_cid:
        return ""
    patterns = (
        (f"issued_companion_token_{safe_cid}.txt", f"issued_token_{safe_cid}.txt")
        if prefer_companion
        else (f"issued_token_{safe_cid}.txt",)
    )
    roots = _godot_userdata_roots()
    for fname in patterns:
        best_tok = ""
        best_mtime = -1.0
        for base in roots:
            if not base.is_dir():
                continue
            for p in base.glob(f"*/{fname}"):
                if not p.is_file():
                    continue
                try:
                    tok = p.read_text(encoding="utf-8").strip()
                    if not tok:
                        continue
                    mt = p.stat().st_mtime
                    if mt >= best_mtime:
                        best_mtime = mt
                        best_tok = tok
                except OSError:
                    continue
        if best_tok:
            return best_tok
    return ""


def discover_local_port(default_port: int = DEFAULT_PORT) -> int:
    roots = _godot_userdata_roots()
    best_port = default_port
    best_ts = -1
    for base in roots:
        if not base.is_dir():
            continue
        for p in base.glob("*/resident_gateway_port.json"):
            try:
                data = json.loads(p.read_text(encoding="utf-8"))
                cand_p = int(data.get("port", 0))
                ts = int(data.get("updated_unix", 0))
                pid = int(data.get("pid", 0))
                if pid > 0:
                    try:
                        os.kill(pid, 0)
                    except ProcessLookupError:
                        continue
                    except PermissionError:
                        pass
                    except OSError as exc:
                        if getattr(exc, "errno", None) == errno.ESRCH:
                            continue
                if cand_p > 0 and ts >= best_ts:
                    best_ts = ts
                    best_port = cand_p
            except Exception:
                continue
    return best_port


class _GatewaySession:
    """Single short-lived NDJSON JSON-RPC 2.0 connection."""

    def __init__(self, host: str, port: int, timeout_s: float = 8.0) -> None:
        self.host = host
        self.port = int(port)
        self.timeout_s = float(timeout_s)
        self._sock: Optional[socket.socket] = None
        self._buf = bytearray()
        self._req_id = 0
        self.char_id: str = ""
        self.lease_id: str = ""
        self.world_epoch: int = 1
        self.read_only: bool = True
        self.control_gen: Optional[int] = None
        self._observed_lease: bool = False

    def connect(self) -> "_GatewaySession":
        try:
            sock = socket.create_connection((self.host, self.port), timeout=self.timeout_s)
            sock.settimeout(self.timeout_s)
            self._sock = sock
            self._buf.clear()
            self.control_gen = None
            self._observed_lease = False
            return self
        except OSError as exc:
            raise GatewayRpcError(-32099, "connection_refused", {"reason": "connection_refused", "detail": str(exc)}) from exc

    def close(self) -> None:
        if self._sock is not None:
            try:
                self._sock.close()
            except OSError:
                pass
            self._sock = None
        self._buf.clear()
        self.control_gen = None
        self._observed_lease = False

    def _read_line(self, deadline: float) -> Optional[str]:
        assert self._sock is not None
        prev_timeout = self._sock.gettimeout()
        scan_from = 0
        try:
            while time.monotonic() < deadline:
                nl = self._buf.find(b"\n", scan_from)
                if (nl if nl >= 0 else len(self._buf)) > MAX_LINE_BYTES:
                    self.close()
                    raise GatewayRpcError(-32700, "frame_too_large", {"reason": "frame_too_large"})
                if nl >= 0:
                    raw = bytes(self._buf[:nl])
                    del self._buf[: nl + 1]
                    return raw.decode("utf-8", errors="replace").strip()
                scan_from = len(self._buf)
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return None
                self._sock.settimeout(remaining)
                chunk = self._sock.recv(min(65536, MAX_LINE_BYTES + 1 - len(self._buf)))
                if not chunk:
                    self.close()
                    raise GatewayRpcError(-32098, "connection_closed", {"reason": "connection_refused"})
                self._buf.extend(chunk)
            return None
        except socket.timeout:
            return None
        finally:
            if self._sock is not None:
                self._sock.settimeout(prev_timeout)

    def call(self, method: str, params: Optional[Dict[str, Any]] = None) -> Any:
        if self._sock is None:
            self.connect()
        self._req_id += 1
        rid = self._req_id
        payload = {"jsonrpc": "2.0", "id": rid, "method": method, "params": params or {}}
        raw = (json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8")
        assert self._sock is not None
        try:
            self._sock.sendall(raw)
        except OSError as exc:
            raise GatewayRpcError(-32098, "connection_lost", {"reason": "connection_refused", "detail": str(exc)}) from exc
        deadline = time.monotonic() + self.timeout_s
        while True:
            line = self._read_line(deadline)
            if line is None:
                self.close()
                raise GatewayRpcError(-32097, "timeout", {"reason": "timeout"})
            if not line:
                continue
            msg = json.loads(line)
            if not isinstance(msg, dict):
                continue
            if "id" not in msg or msg.get("id") is None:
                continue
            if msg.get("id") == rid:
                if msg.get("error") is not None:
                    err = msg["error"]
                    raise GatewayRpcError(
                        int(err.get("code", -32000)),
                        str(err.get("message", "gateway_error")),
                        err.get("data"),
                    )
                res_val = msg.get("result")
                if method == "self.observe" and isinstance(res_val, dict) and res_val.get("ok"):
                    self._observed_lease = True
                    isle_d = res_val.get("isle")
                    cg = isle_d.get("control_gen") if isinstance(isle_d, dict) else res_val.get("control_gen")
                    if isinstance(cg, int) and not isinstance(cg, bool) and cg >= 0:
                        self.control_gen = cg
                return res_val

    def authenticate(
        self,
        token: str,
        resident_id: str,
        *,
        acquire_lease: bool,
        lease_ttl_ms: int = COMPANION_LEASE_TTL_MS,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "token": token,
            "char_id": resident_id,
            "acquire_lease": bool(acquire_lease),
            "client_kind": COMPANION_CLIENT_KIND,
            "takeover": False,
        }
        if acquire_lease:
            params["lease_ttl_ms"] = min(max(3000, int(lease_ttl_ms)), 30000)
        res = self.call("session.authenticate", params)
        if not isinstance(res, dict) or not res.get("ok"):
            reason = str((res or {}).get("reason", "authentication_failed"))
            raise GatewayRpcError(-32002, reason, {"reason": reason})
        self.char_id = str(res.get("char_id", resident_id))
        self.lease_id = str(res.get("lease_id", ""))
        self.world_epoch = int(res.get("world_epoch", 1))
        self.read_only = bool(res.get("read_only", not acquire_lease))
        self.control_gen = None
        self._observed_lease = False
        return res

    def release_safe(self, reason: str = "companion_done") -> None:
        if self._sock is not None and self.lease_id:
            try:
                self.call("session.release", {"lease_id": self.lease_id, "reason": reason})
            except Exception:
                pass
            self.lease_id = ""


class MaiValleyCompanionBridge:
    """High-level companion adapter with strict read-only vs. short-lived action separation."""

    def __init__(self, config: BridgeConfig) -> None:
        self.config = config

    def _open_session(self, *, acquire_lease: bool) -> _GatewaySession:
        token = self.config.resolve_token()
        if not token:
            raise GatewayRpcError(-32001, "missing_token", {"reason": "missing_token"})
        port = self.config.resolve_port()
        sess = _GatewaySession(self.config.host, port, timeout_s=self.config.timeout_s)
        try:
            sess.connect()
            sess.authenticate(
                token,
                self.config.resident_id,
                acquire_lease=acquire_lease,
                lease_ttl_ms=self.config.lease_ttl_ms,
            )
            return sess
        except Exception:
            sess.close()
            raise

    def _run_readonly(self, fn) -> Dict[str, Any]:
        sess: Optional[_GatewaySession] = None
        try:
            sess = self._open_session(acquire_lease=False)
            return fn(sess)
        except GatewayRpcError as exc:
            return {"ok": False, "reason": exc.reason, "message": describe_error(exc.reason)}
        except Exception as exc:
            return {"ok": False, "reason": "bridge_error", "message": f"麦麦岛查询异常：{exc}"}
        finally:
            if sess is not None:
                sess.close()

    def _run_short_action(self, fn) -> Dict[str, Any]:
        sess: Optional[_GatewaySession] = None
        try:
            sess = self._open_session(acquire_lease=True)
            return fn(sess)
        except GatewayRpcError as exc:
            return {"ok": False, "reason": exc.reason, "message": describe_error(exc.reason)}
        except Exception as exc:
            return {"ok": False, "reason": "bridge_error", "message": f"麦麦岛行动异常：{exc}"}
        finally:
            if sess is not None:
                sess.release_safe("companion_action_complete")
                sess.close()

    def _submit_verb(self, sess: _GatewaySession, verb: str, args: Dict[str, Any]) -> Dict[str, Any]:
        # R7-P1-01: Each short-lived lease connection must observe on THIS lease and bind the
        # live `control_gen` before submitting an action so post-handoff `require_observe` passes
        # while genuine mid-call stale generations are still rejected by the gateway.
        if sess.lease_id and not sess._observed_lease:
            sess.call("self.observe", {})
        submit_params: Dict[str, Any] = {
            "request_id": f"mbc_{uuid.uuid4().hex[:16]}",
            "epoch": sess.world_epoch,
            "lease_id": sess.lease_id,
            "verb": verb,
            "args": args,
            "queue_mode": "replace",
        }
        if sess.control_gen is not None:
            submit_params["control_gen"] = sess.control_gen
        res = sess.call("action.submit", submit_params)
        return res if isinstance(res, dict) else {"ok": False, "reason": "invalid_gateway_reply"}

    def _get_running_action_id(self, sess: _GatewaySession) -> str:
        act_res = sess.call("self.activity", {})
        if not isinstance(act_res, dict):
            return ""
        isle_act = act_res.get("isle_activity", {})
        if not isinstance(isle_act, dict):
            return ""
        cur = isle_act.get("current", {})
        if isinstance(cur, dict) and str(cur.get("state", "")) == "running":
            return str(cur.get("action_id", "")).strip()
        return ""

    def _cancel_running_if_needed(self, sess: _GatewaySession) -> None:
        cur_aid = self._get_running_action_id(sess)
        if cur_aid:
            self._submit_verb(sess, "cancel_activity", {"action_id": cur_aid})

    def _start_activity_replacing(self, sess: _GatewaySession, args: Dict[str, Any]) -> Dict[str, Any]:
        payload = dict(args)
        cur_aid = self._get_running_action_id(sess)
        if cur_aid and "action_id" not in payload:
            payload["action_id"] = cur_aid
        res = self._submit_verb(sess, "start_activity", payload)
        if not res.get("ok") and str(res.get("reason", "")) == "activity_changed":
            cur = res.get("current", {})
            if isinstance(cur, dict) and cur.get("action_id"):
                payload["action_id"] = str(cur["action_id"])
                res = self._submit_verb(sess, "start_activity", payload)
        return res

    def _wait_action_briefly(
        self,
        sess: _GatewaySession,
        action_id: str,
        wait_seconds: float,
        stop_phases: Tuple[str, ...] = (),
    ) -> Dict[str, Any]:
        if not action_id or wait_seconds <= 0:
            return {}
        deadline = time.monotonic() + min(float(wait_seconds), 12.0)
        last_act: Dict[str, Any] = {}
        while time.monotonic() < deadline:
            act_res = sess.call("self.activity", {})
            isle_act = act_res.get("isle_activity", {}) if isinstance(act_res, dict) else {}
            candidates: List[Dict[str, Any]] = []
            cur = isle_act.get("current")
            if isinstance(cur, dict):
                candidates.append(cur)
            rec = isle_act.get("recent")
            if isinstance(rec, list):
                candidates.extend(x for x in rec if isinstance(x, dict))
            matched = next((a for a in candidates if a.get("action_id") == action_id), None)
            if matched is not None:
                last_act = matched
                state = str(matched.get("state", ""))
                phase = str(matched.get("phase", ""))
                if state != "running" or (stop_phases and phase in stop_phases):
                    return matched
            time.sleep(0.35)
        return last_act

    # =========================================================================
    # Read-Only Perception (NEVER acquires lease / NEVER pauses autonomy)
    # =========================================================================
    def get_status(self) -> Dict[str, Any]:
        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            obs = sess.call("self.observe", {})
            isle = obs.get("isle", {}) if isinstance(obs, dict) else {}
            if not isle:
                return {"ok": False, "reason": "isle_not_ready", "message": describe_error("isle_not_ready")}
            scene = isle.get("scene", {}) if isinstance(isle.get("scene"), dict) else {}
            journal = isle.get("journal", []) if isinstance(isle.get("journal"), list) else []
            recent = [
                {
                    "id": e.get("id"),
                    "stamp": e.get("stamp", ""),
                    "kind": e.get("kind", ""),
                    "summary": e.get("summary", ""),
                }
                for e in journal[:6]
                if isinstance(e, dict)
            ]
            return {
                "ok": True,
                "read_only": True,
                "resident_id": sess.char_id,
                "name": isle.get("name", ""),
                "day_key": isle.get("day_key", 0),
                "region": isle.get("region", ""),
                "in_cabin": bool(isle.get("in_cabin", False)),
                "cell": isle.get("cell", {}),
                "location": scene.get("place") or scene.get("site", ""),
                "activity": scene.get("activity_label") or (scene.get("activity") if isinstance(scene.get("activity"), str) else ""),
                "can_talk": bool(scene.get("can_talk", False)),
                "fishing_state": isle.get("fishing_state", ""),
                "fishing_spots_count": len(isle.get("fishing_spots", []) or []),
                "wallet": isle.get("wallet", {}),
                "companion_permissions": isle.get("companion_permissions", {}),
                "recent_events": recent,
            }

        return self._run_readonly(_do)

    def get_harvest(self) -> Dict[str, Any]:
        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            obs = sess.call("self.observe", {})
            isle = obs.get("isle", {}) if isinstance(obs, dict) else {}
            if not isle:
                return {"ok": False, "reason": "isle_not_ready", "message": describe_error("isle_not_ready")}
            inv = isle.get("inventory", []) if isinstance(isle.get("inventory"), list) else []
            grouped: Dict[str, int] = {}
            for slot in inv:
                if not isinstance(slot, dict):
                    continue
                item = str(slot.get("id") or slot.get("item") or "").strip()
                nm = str(slot.get("name") or isle.get("names", {}).get(item) or item).strip()
                qty = int(slot.get("qty", 1) or 1)
                if nm:
                    grouped[nm] = grouped.get(nm, 0) + qty
            journal = isle.get("journal", []) if isinstance(isle.get("journal"), list) else []
            harvest_events = [
                str(e.get("summary", ""))
                for e in journal[:12]
                if isinstance(e, dict) and str(e.get("kind", "")) in ("fish", "harvest", "craft", "cook", "shop", "mail")
            ]
            return {
                "ok": True,
                "read_only": True,
                "resident_id": sess.char_id,
                "wallet": isle.get("wallet", {}),
                "pocket_items": [{"name": k, "qty": v} for k, v in grouped.items()],
                "pocket_slots_used": sum(1 for slot in inv if slot),
                "unwatered_flowers": int(isle.get("unwatered_flowers_count", 0) or 0),
                "unwatered_crops": int(isle.get("unwatered_crops_count", 0) or 0),
                "mailbox": isle.get("mailbox", {}),
                "recent_harvest_events": harvest_events[:6],
            }

        return self._run_readonly(_do)

    def poll_proactive_moments(self, cursor: int = 0, *, cursors: Optional[Dict[str, int]] = None) -> Dict[str, Any]:
        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            start = int(cursor)
            res = sess.call("events.read", {"cursor": start, "limit": 25})
            stream = str(res.get("stream_id", ""))
            key = json.dumps([sess.host, sess.port, sess.char_id, stream])
            wanted = cursors.get(key, 0) if cursors is not None else start
            if int(res.get("latest_cursor", wanted)) < wanted:
                wanted = 0
            if wanted != start:
                res = sess.call("events.read", {"cursor": wanted, "limit": 25})
                if str(res.get("stream_id", "")) != stream:
                    return {"ok": False, "reason": "stream_changed"}
            events = res.get("events", []) if isinstance(res, dict) else []
            moments: List[Dict[str, Any]] = []
            next_cursor = int(res.get("cursor", wanted))
            for ev in events:
                if not isinstance(ev, dict):
                    continue
                if str(ev.get("kind", "")) == "companion_moment":
                    moments.append({
                        "event_id": int(ev.get("cursor", 0)),
                        "payload": ev.get("payload", {}),
                    })
            return {"ok": True, "moments": moments, "next_cursor": next_cursor, "stream_key": key}

        return self._run_readonly(_do)

    # =========================================================================
    # Permission-Gated Short-Lived Island Actions (auto-released in finally:)
    # =========================================================================
    @staticmethod
    def _walk_result(aid: str, act: Dict[str, Any], destination: str) -> Dict[str, Any]:
        if act.get("state") == "running":
            return {"ok": False, "reason": "still_walking", "action_id": aid, "activity": act,
                    "message": f"还在去{destination}的路上，抵达后请再次调用工具继续。"}
        reason = str(act.get("reason") or act.get("state") or "unknown_activity")
        return {"ok": False, "reason": reason, "message": describe_error(reason), "activity": act}

    def go_fishing(self, wait_seconds: int = 8) -> Dict[str, Any]:
        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            obs = sess.call("self.observe", {})
            isle = obs.get("isle", {}) if isinstance(obs, dict) else {}
            if not isle:
                return {"ok": False, "reason": "isle_not_ready", "message": describe_error("isle_not_ready")}
            spots = isle.get("fishing_spots", []) if isinstance(isle.get("fishing_spots"), list) else []
            cell = isle.get("cell")
            water = None
            walked = False
            if isinstance(cell, list) and len(cell) == 2:
                for sp in spots:
                    if not isinstance(sp, dict) or "x" not in sp or "z" not in sp:
                        continue
                    if (sp["x"] - cell[0]) ** 2 + (sp["z"] - cell[1]) ** 2 <= 9:
                        water = [sp["x"], sp["z"]]
                        break
            if water is None:
                walk = self._submit_verb(sess, "walk", {"destination": "fishing_spot"})
                if walk.get("reason") == "activity_in_progress":
                    self._cancel_running_if_needed(sess)
                    walk = self._submit_verb(sess, "walk", {"destination": "fishing_spot"})
                if not walk.get("ok"):
                    reason = str(walk.get("reason", "unreachable"))
                    return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": walk}
                aid = str(walk.get("action_id", ""))
                act = self._wait_action_briefly(sess, aid, min(wait_seconds, 10))
                if act.get("state") != "done":
                    return self._walk_result(aid, act, "水边")
                water = act.get("water") or walk.get("water")
                walked = True
            if not isinstance(water, list) or len(water) != 2:
                return {"ok": False, "reason": "invalid_fishing_spot", "message": "抵达岸边后没有找到抛竿位置。"}
            spot = {"cx": int(water[0]), "cz": int(water[1])}
            cast = self._submit_verb(sess, "cast_line", spot)
            if cast.get("reason") == "activity_in_progress":
                self._cancel_running_if_needed(sess)
                cast = self._submit_verb(sess, "cast_line", spot)
            if not cast.get("ok"):
                reason = str(cast.get("reason", "cast_failed"))
                return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": cast}
            return {"ok": True, "action": "walk_and_cast" if walked else "cast_line",
                    "action_id": cast.get("action_id", ""), "spot": spot,
                    "message": "已在水边抛竿，正在等鱼咬钩。"}

        return self._run_short_action(_do)

    def go_home_rest(self, mode: str = "rest", wait_seconds: int = 6) -> Dict[str, Any]:
        clean_mode = str(mode or "rest").strip().lower()
        if clean_mode not in ("rest", "sleep", "awake"):
            return {"ok": False, "reason": "invalid_rest_mode", "message": "mode 仅支持 rest、sleep 或 awake。"}

        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            if clean_mode == "awake":
                res = self._submit_verb(sess, "set_rest", {"mode": "awake"})
                if not res.get("ok") and str(res.get("reason", "")) == "activity_in_progress":
                    self._cancel_running_if_needed(sess)
                    res = self._submit_verb(sess, "set_rest", {"mode": "awake"})
                if not res.get("ok"):
                    reason = str(res.get("reason", "wake_failed"))
                    return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": res}
                return {"ok": True, "action": "wake", "message": "已经起身活动了。", "raw": res}
            res = self._start_activity_replacing(sess, {"kind": clean_mode})
            if not res.get("ok") and str(res.get("reason", "")) in ("wrong_location", "missing_furniture"):
                # Before home tent/bed is set up, fall back cleanly to in-place rest/sleep
                res = self._submit_verb(sess, "set_rest", {"mode": clean_mode})
                if not res.get("ok") and str(res.get("reason", "")) == "activity_in_progress":
                    self._cancel_running_if_needed(sess)
                    res = self._submit_verb(sess, "set_rest", {"mode": clean_mode})
                if res.get("ok"):
                    label = "就地睡一会儿" if clean_mode == "sleep" else "就地小憩一会儿"
                    return {
                        "ok": True,
                        "action": clean_mode,
                        "in_place": True,
                        "message": f"屋里还没摆好床铺，先{label}，之后会自主继续。",
                        "raw": res,
                    }
            if not res.get("ok"):
                reason = str(res.get("reason", "rest_failed"))
                return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": res}
            aid = str(res.get("action_id", ""))
            act = self._wait_action_briefly(sess, aid, min(wait_seconds, 5)) if aid else {}
            label = "回家睡觉" if clean_mode == "sleep" else "回家小憩休息"
            return {
                "ok": True,
                "action": clean_mode,
                "action_id": aid,
                "activity": act,
                "message": f"已开始{label}，之后会自主继续休息。",
            }

        return self._run_short_action(_do)

    def visit_partner(self, message: str = "", reaction: str = "wave", wait_seconds: int = 8) -> Dict[str, Any]:
        clean_msg = str(message or "").strip()[:100]
        clean_react = str(reaction or "wave").strip().lower()
        if clean_react not in SAFE_REACTIONS:
            clean_react = "wave"

        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            obs = sess.call("self.observe", {})
            isle = obs.get("isle", {}) if isinstance(obs, dict) else {}
            if not isle:
                return {"ok": False, "reason": "isle_not_ready", "message": describe_error("isle_not_ready")}
            scene = isle.get("scene", {}) if isinstance(isle.get("scene"), dict) else {}
            can_talk = bool(scene.get("can_talk", False))
            walk_aid = ""
            if not can_talk:
                walk_res = self._submit_verb(sess, "walk", {"destination": "manager"})
                if not walk_res.get("ok") and str(walk_res.get("reason", "")) == "activity_in_progress":
                    self._cancel_running_if_needed(sess)
                    walk_res = self._submit_verb(sess, "walk", {"destination": "manager"})
                if not walk_res.get("ok"):
                    reason = str(walk_res.get("reason", "unreachable"))
                    return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": walk_res}
                walk_aid = str(walk_res.get("action_id", ""))
                act = self._wait_action_briefly(sess, walk_aid, min(wait_seconds, 10))
                if act.get("state") != "done":
                    return self._walk_result(walk_aid, act, "搭档身边")
                obs2 = sess.call("self.observe", {})
                can_talk = bool(((obs2.get("isle", {}) or {}).get("scene", {}) or {}).get("can_talk", False))
            if can_talk and clean_msg:
                talk_res = self._submit_verb(sess, "talk", {"text": clean_msg})
                if not talk_res.get("ok") and str(talk_res.get("reason", "")) == "activity_in_progress":
                    self._cancel_running_if_needed(sess)
                    talk_res = self._submit_verb(sess, "talk", {"text": clean_msg})
                if talk_res.get("ok"):
                    return {
                        "ok": True,
                        "action": "talk_partner",
                        "spoken": clean_msg,
                        "message": f"已经找到搭档并当面说了：「{clean_msg}」。",
                    }
                reason = str(talk_res.get("reason", "talk_failed"))
                return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": talk_res}
            if can_talk:
                r_res = self._submit_verb(sess, "react", {"reaction": clean_react})
                if not r_res.get("ok") and str(r_res.get("reason", "")) == "activity_in_progress":
                    self._cancel_running_if_needed(sess)
                    r_res = self._submit_verb(sess, "react", {"reaction": clean_react})
                if r_res.get("ok"):
                    return {
                        "ok": True,
                        "action": "react_partner",
                        "reaction": clean_react,
                        "message": "已经走到搭档身边打了个招呼。",
                    }
                reason = str(r_res.get("reason", "react_failed"))
                return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": r_res}
            return {"ok": False, "reason": "manager_moved", "message": "搭档已离开交谈范围。"}

        return self._run_short_action(_do)

    def do_activity(self, kind: str, room: str = "", wait_seconds: int = 5) -> Dict[str, Any]:
        clean_kind = str(kind or "").strip().lower()
        if clean_kind not in SAFE_ACTIVITY_KINDS:
            return {
                "ok": False,
                "reason": "unsupported_activity",
                "message": f"仅支持安全岛上活动：{', '.join(SAFE_ACTIVITY_KINDS)}。",
            }
        clean_room = str(room or "").strip().lower()
        if clean_room not in SAFE_SHOP_ROOMS:
            return {"ok": False, "reason": "invalid_room", "message": "指定的房间名不受支持。"}

        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            args: Dict[str, Any] = {"kind": clean_kind}
            if clean_room:
                args["room"] = clean_room
            res = self._start_activity_replacing(sess, args)
            if not res.get("ok"):
                reason = str(res.get("reason", "activity_failed"))
                return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": res}
            aid = str(res.get("action_id", ""))
            act = self._wait_action_briefly(sess, aid, min(wait_seconds, 5)) if aid else {}
            return {
                "ok": True,
                "action": clean_kind,
                "action_id": aid,
                "activity": act,
                "message": f"已开始岛上活动（{clean_kind}），随后交还给自主生活继续进行。",
            }

        return self._run_short_action(_do)

    def cancel_action(self, action_id: str) -> Dict[str, Any]:
        clean_id = str(action_id or "").strip()
        if not clean_id:
            return {"ok": False, "reason": "missing_action_id", "message": "请提供要取消的 action_id。"}

        def _do(sess: _GatewaySession) -> Dict[str, Any]:
            res = self._submit_verb(sess, "cancel_activity", {"action_id": clean_id})
            if not res.get("ok"):
                reason = str(res.get("reason", "cancel_failed"))
                return {"ok": False, "reason": reason, "message": describe_error(reason), "raw": res}
            return {"ok": True, "action": "cancel", "action_id": clean_id, "message": "已取消当前行动。"}

        return self._run_short_action(_do)
