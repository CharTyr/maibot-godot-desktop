"""MaiBot 1.x Extension Plugin entrypoint for MaiValley Companion.

Conforms to MaiBot 1.x / maibot_sdk 2.x host contracts:
- Top-level `create_plugin()` returning a `MaiBotPlugin` subclass.
- Async `on_load()`, `on_unload()` (with `asyncio.wait_for(..., timeout=2.5)`), and 3-way merged
  `on_config_update(scope, config_data, version)` distinguishing internal saves (`type(version) is int
  and version == 0`) from host `config.toml` file updates (`version == ""`).
- Zero runtime writes inside the plugin directory (persisted cursor state lives under `ctx.paths.data_dir`).
- All blocking socket I/O runs inside `asyncio.to_thread(...)` so the shared third-party runner event
  loop is never blocked.
- All `@Tool` failures return `{"success": False, "error": ..., "message": ...}`.
"""

from __future__ import annotations

import asyncio
import copy
import json
from pathlib import Path
from typing import Any, Dict, Optional, Tuple

try:
    from maibot_sdk import MaiBotPlugin, Tool
except ModuleNotFoundError as exc:  # Only the standalone bridge may run without the SDK.
    if exc.name != "maibot_sdk":
        raise
    class MaiBotPlugin:  # type: ignore[no-redef]
        ctx: Any = None

    def Tool(name: str, **meta: Any):  # type: ignore[no-redef]
        def _wrap(fn):
            fn._maibot_tool_meta = {"name": name, **meta}
            return fn
        return _wrap

from .bridge import BridgeConfig, MaiValleyCompanionBridge, SAFE_ACTIVITY_KINDS, SAFE_REACTIONS

DEFAULT_CONFIG: Dict[str, Any] = {
    "enabled": True,
    "tool_stream": "internal:private:owner",
    "gateway": {
        "host": "127.0.0.1",
        "port": 0,
        "resident_id": "clover",
        "token": "",
        "token_file": "",
        "timeout_s": 8.0,
        "lease_ttl_ms": 15000,
    },
    "proactive": {
        "enabled": False,
        "target_stream": "",  # Format: <platform>:<group|private>:<id>
        "poll_interval_s": 25.0,
    },
}


def _deep_merge(base: Dict[str, Any], override: Dict[str, Any]) -> Dict[str, Any]:
    out = copy.deepcopy(base)
    for k, v in (override or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _deep_merge(out[k], v)
        else:
            out[k] = copy.deepcopy(v)
    return out


def three_way_merge(
    base: Dict[str, Any],
    saved: Dict[str, Any],
    incoming: Dict[str, Any],
) -> Dict[str, Any]:
    """Three-way config merge protecting runtime-saved values while applying explicit external edits."""
    result = copy.deepcopy(saved)
    keys = set(base.keys()) | set(saved.keys()) | set(incoming.keys())
    for k in keys:
        in_base = k in base
        in_inc = k in incoming
        b_val = base.get(k)
        s_val = saved.get(k)
        i_val = incoming.get(k)
        if isinstance(b_val, dict) and isinstance(s_val, dict) and isinstance(i_val, dict):
            result[k] = three_way_merge(b_val, s_val, i_val)
        elif in_inc and (not in_base or i_val != b_val):
            result[k] = copy.deepcopy(i_val)
        elif not in_inc and in_base and s_val == b_val:
            result.pop(k, None)
    return result


def parse_stream_spec(spec: str) -> Optional[Tuple[str, str, str]]:
    """Parses `<platform>:<group|private>:<id>` preserving colons inside the 3rd segment."""
    clean = str(spec or "").strip()
    if not clean:
        return None
    parts = clean.split(":", 2)
    if len(parts) != 3:
        return None
    platform = parts[0].strip().lower()
    chat_type = parts[1].strip().lower()
    target_id = parts[2].strip()
    if not platform or chat_type not in ("group", "private") or not target_id:
        return None
    return platform, chat_type, target_id


def coerce_int(val: Any, default: int, lo: int, hi: int) -> int:
    try:
        if isinstance(val, bool):
            return default
        n = int(str(val).strip()) if isinstance(val, str) else int(val)
        return max(lo, min(hi, n))
    except Exception:
        return default


class MaiValleyCompanionPlugin(MaiBotPlugin):
    """MaiBot 1.x plugin exposing safe MaiValley observation & short-lived action tools."""

    config_reload_subscriptions = ("self",)

    def __init__(self) -> None:
        super().__init__()
        self._base_config: Dict[str, Any] = copy.deepcopy(DEFAULT_CONFIG)
        self._config: Dict[str, Any] = copy.deepcopy(DEFAULT_CONFIG)
        self._bridge: MaiValleyCompanionBridge = self._make_bridge(self._config)
        self._proactive_task: Optional[asyncio.Task[Any]] = None
        self._proactive_stop: asyncio.Event = asyncio.Event()
        self._moment_cursors: Dict[str, int] = {}

    def _make_bridge(self, cfg: Dict[str, Any]) -> MaiValleyCompanionBridge:
        gw = cfg.get("gateway", {}) if isinstance(cfg.get("gateway"), dict) else {}
        return MaiValleyCompanionBridge(
            BridgeConfig(
                host=str(gw.get("host") or "127.0.0.1").strip() or "127.0.0.1",
                port=coerce_int(gw.get("port", 0), 0, 0, 65535),
                resident_id=str(gw.get("resident_id") or "clover").strip().lower() or "clover",
                token=str(gw.get("token") or "").strip(),
                token_file=str(gw.get("token_file") or "").strip(),
                timeout_s=float(gw.get("timeout_s") or 8.0),
                lease_ttl_ms=coerce_int(gw.get("lease_ttl_ms", 15000), 15000, 3000, 30000),
            )
        )

    def _data_dir(self) -> Optional[Path]:
        ctx = getattr(self, "ctx", None)
        paths = getattr(ctx, "paths", None) if ctx is not None else None
        raw = getattr(paths, "data_dir", None) if paths is not None else None
        if not raw:
            return None
        p = Path(str(raw))
        p.mkdir(parents=True, exist_ok=True)
        return p

    def _cursor_file(self) -> Optional[Path]:
        d = self._data_dir()
        return (d / "moment_cursor.json") if d is not None else None

    def _load_cursor_sync(self) -> Dict[str, int]:
        cf = self._cursor_file()
        if cf is None or not cf.is_file():
            return {}
        try:
            data = json.loads(cf.read_text(encoding="utf-8"))
            return {k: max(0, int(v)) for k, v in data.get("streams", {}).items()}
        except Exception:
            return {}

    def _save_cursor_sync(self, cursors: Dict[str, int]) -> None:
        cf = self._cursor_file()
        if cf is None:
            return
        tmp = cf.with_suffix(".tmp")
        tmp.write_text(json.dumps({"streams": cursors}, ensure_ascii=False) + "\n", encoding="utf-8")
        tmp.replace(cf)

    async def _call_capability_safe(self, name: str, timeout_ms: int = 30000, **kwargs: Any) -> Any:
        ctx = getattr(self, "ctx", None)
        if ctx is None or not hasattr(ctx, "call_capability"):
            return None
        try:
            return await ctx.call_capability(name, timeout_ms=timeout_ms, **kwargs)
        except asyncio.CancelledError:
            raise
        except Exception:
            return None

    async def on_load(self) -> None:
        raw_cfg = await self._call_capability_safe("config.get", key="self")
        if isinstance(raw_cfg, dict):
            val = raw_cfg.get("value") if ("success" in raw_cfg and isinstance(raw_cfg.get("value"), dict)) else raw_cfg
            if isinstance(val, dict):
                merged = _deep_merge(DEFAULT_CONFIG, val)
                self._base_config = copy.deepcopy(merged)
                self._config = copy.deepcopy(merged)
                self._bridge = self._make_bridge(self._config)
        self._moment_cursors = await asyncio.to_thread(self._load_cursor_sync)
        self._sync_proactive_watcher()

    async def on_unload(self) -> None:
        await self._stop_proactive_watcher()

    async def on_config_update(self, scope: str, config_data: Dict[str, Any], version: Any = "") -> None:
        if scope != "self" or not isinstance(config_data, dict):
            return
        incoming = _deep_merge(DEFAULT_CONFIG, config_data)
        # Host file watcher passes version == ""; only internal saves pass int 0!
        if type(version) is int and version == 0:
            self._config = copy.deepcopy(incoming)
            self._base_config = copy.deepcopy(incoming)
        else:
            self._config = three_way_merge(self._base_config, self._config, incoming)
            self._base_config = copy.deepcopy(incoming)
        self._bridge = self._make_bridge(self._config)
        self._sync_proactive_watcher()

    def _sync_proactive_watcher(self) -> None:
        pro = self._config.get("proactive", {}) if isinstance(self._config.get("proactive"), dict) else {}
        want = bool(self._config.get("enabled", True)) and bool(pro.get("enabled", False)) and bool(
            parse_stream_spec(str(pro.get("target_stream", "")))
        )
        if want and (self._proactive_task is None or self._proactive_task.done()):
            self._proactive_stop = asyncio.Event()
            try:
                loop = asyncio.get_running_loop()
                self._proactive_task = loop.create_task(self._proactive_loop())
            except RuntimeError:
                self._proactive_task = None
        elif not want and self._proactive_task is not None and not self._proactive_task.done():
            self._proactive_stop.set()

    async def _stop_proactive_watcher(self) -> None:
        self._proactive_stop.set()
        task = self._proactive_task
        self._proactive_task = None
        if task is None or task.done():
            return
        task.cancel()
        try:
            await asyncio.wait_for(task, timeout=2.5)
        except (asyncio.CancelledError, asyncio.TimeoutError, Exception):
            pass

    async def _proactive_loop(self) -> None:
        while not self._proactive_stop.is_set():
            pro = self._config.get("proactive", {}) if isinstance(self._config.get("proactive"), dict) else {}
            interval = max(15.0, float(pro.get("poll_interval_s", 25.0) or 25.0))
            try:
                await asyncio.wait_for(self._proactive_stop.wait(), timeout=interval)
                break
            except asyncio.TimeoutError:
                pass
            await self.poll_and_trigger_proactive_once()

    async def poll_and_trigger_proactive_once(self) -> int:
        pro = self._config.get("proactive", {}) if isinstance(self._config.get("proactive"), dict) else {}
        parsed = parse_stream_spec(str(pro.get("target_stream", "")))
        if parsed is None or not self._config.get("enabled") or not pro.get("enabled"):
            return 0
        bridge = self._bridge
        res = await asyncio.to_thread(bridge.poll_proactive_moments, cursors=self._moment_cursors.copy())
        if bridge is not self._bridge or not res.get("ok"):
            return 0
        key = res["stream_key"]
        next_cursor = int(res["next_cursor"])
        moments = res.get("moments", [])
        if moments:
            next_cursor = int(moments[0]["event_id"])

        async def advance_cursor() -> None:
            if next_cursor != self._moment_cursors.get(key, 0):
                self._moment_cursors[key] = next_cursor
                await asyncio.to_thread(self._save_cursor_sync, self._moment_cursors.copy())

        if not moments:
            await advance_cursor()
            return 0
        platform, chat_type, target_id = parsed
        open_kwargs: Dict[str, Any] = {"platform": platform, "chat_type": chat_type}
        if chat_type == "group":
            open_kwargs["group_id"] = target_id
        else:
            open_kwargs["user_id"] = target_id
        sess_resp = await self._call_capability_safe("chat.open_session", **open_kwargs)
        stream_id = ""
        if isinstance(sess_resp, dict):
            stream_id = str(sess_resp.get("stream_id") or sess_resp.get("session_id") or "")
        elif isinstance(sess_resp, str):
            stream_id = sess_resp.strip()
        if not stream_id or bridge is not self._bridge:
            return 0
        # Trigger at most ONE low-intrusion proactive moment per poll cycle
        moment = moments[0]
        payload = moment.get("payload", {}) if isinstance(moment.get("payload"), dict) else {}
        text = str(payload.get("text") or payload.get("summary") or "").strip()
        if not text:
            await advance_cursor()
            return 0
        result = await self._call_capability_safe(
            "maisaka.proactive.trigger",
            stream_id=stream_id,
            intent="share_island_moment",
            reason=f"麦麦岛真实经历：{text}",
            priority="low",
            metadata={"source": "maivalley_companion", "event_id": moment.get("event_id", 0)},
        )
        if result is None or result is False or (isinstance(result, dict) and result.get("success") is False):
            return 0
        await advance_cursor()
        return 1

    def _format_tool_result(self, res: Dict[str, Any]) -> Dict[str, Any]:
        if res.get("ok"):
            return {"success": True, "content": json.dumps(res, ensure_ascii=False), "data": res}
        err_msg = str(res.get("message") or res.get("reason") or "操作失败")
        return {
            "success": False,
            "error": err_msg,
            "message": err_msg,
            "reason": str(res.get("reason", "failed")),
        }

    def _tool_denial(self, context: Dict[str, Any]) -> Optional[Dict[str, Any]]:
        # These fields are supplied by the host and excluded from the tool schemas.
        target = parse_stream_spec(str(self._config.get("tool_stream", "")))
        actual = (str(context.get("platform") or "").lower(), "private", str(context.get("user_id") or ""))
        if context.get("group_id") or actual != target:
            return {"success": False, "error": "只有配置的主人私聊可以使用岛上工具。"}
        if not bool(self._config.get("enabled", True)):
            return {
                "success": False,
                "error": "MaiValley 伴随插件当前已停用。",
                "message": "MaiValley 伴随插件当前已停用。",
            }
        return None

    # =========================================================================
    # MaiBot @Tool Definitions (Read-Only + Permission-Gated Short Actions)
    # =========================================================================
    @Tool(
        "maivalley_status",
        description="只读查询麦麦当前在麦麦岛上的真实状态（位置、正在做什么、近期真实经历、余额与行动授权状态）。绝不占用控制权，也不打断岛上自主生活。",
        parameters={"type": "object", "properties": {}, "additionalProperties": False},
        chat_scope="private",
        visibility="visible",
    )
    async def tool_status(self, **kwargs: Any) -> Dict[str, Any]:
        disabled = self._tool_denial(kwargs)
        if disabled:
            return disabled
        res = await asyncio.to_thread(self._bridge.get_status)
        return self._format_tool_result(res)

    @Tool(
        "maivalley_harvest",
        description="只读查看麦麦口袋里的收获物品、余额、待浇水的花草作物与近期收获记录。绝不占用居民控制权。",
        parameters={"type": "object", "properties": {}, "additionalProperties": False},
        chat_scope="private",
        visibility="visible",
    )
    async def tool_harvest(self, **kwargs: Any) -> Dict[str, Any]:
        disabled = self._tool_denial(kwargs)
        if disabled:
            return disabled
        res = await asyncio.to_thread(self._bridge.get_harvest)
        return self._format_tool_result(res)

    @Tool(
        "maivalley_go_fishing",
        description="在游戏已开启行动授权的前提下，短时引导麦麦前往水边并甩竿钓鱼；随后立即释放控制权，让岛上自主生活继续守竿与收杆。",
        parameters={
            "type": "object",
            "properties": {
                "wait_seconds": {
                    "type": "integer",
                    "minimum": 0,
                    "maximum": 12,
                    "default": 8,
                    "description": "最多等待走到水边或甩竿确认的秒数（0~12）。",
                }
            },
            "additionalProperties": False,
        },
        chat_scope="private",
        visibility="visible",
    )
    async def tool_go_fishing(self, wait_seconds: Any = 8, **kwargs: Any) -> Dict[str, Any]:
        disabled = self._tool_denial(kwargs)
        if disabled:
            return disabled
        ws = coerce_int(wait_seconds, 8, 0, 12)
        res = await asyncio.to_thread(self._bridge.go_fishing, ws)
        return self._format_tool_result(res)

    @Tool(
        "maivalley_go_home_rest",
        description="在游戏已开启行动授权的前提下，短时引导麦麦回家休息、睡觉或起床活动；完成后立即释放控制权。",
        parameters={
            "type": "object",
            "properties": {
                "mode": {
                    "type": "string",
                    "enum": ["rest", "sleep", "awake"],
                    "default": "rest",
                    "description": "rest=小憩休息，sleep=回家睡觉，awake=起身活动。",
                },
                "wait_seconds": {"type": "integer", "minimum": 0, "maximum": 10, "default": 6},
            },
            "additionalProperties": False,
        },
        chat_scope="private",
        visibility="visible",
    )
    async def tool_go_home_rest(self, mode: str = "rest", wait_seconds: Any = 6, **kwargs: Any) -> Dict[str, Any]:
        disabled = self._tool_denial(kwargs)
        if disabled:
            return disabled
        ws = coerce_int(wait_seconds, 6, 0, 10)
        res = await asyncio.to_thread(self._bridge.go_home_rest, str(mode or "rest"), ws)
        return self._format_tool_result(res)

    @Tool(
        "maivalley_visit_partner",
        description="在游戏已开启行动授权的前提下，短时引导麦麦去找岛上搭档互动（打招呼或当面说一句不超过100字的话），完成后立即释放控制权。",
        parameters={
            "type": "object",
            "properties": {
                "message": {"type": "string", "default": "", "description": "想当面对搭档说的话（可选，最多100字）。"},
                "reaction": {
                    "type": "string",
                    "enum": list(SAFE_REACTIONS),
                    "default": "wave",
                    "description": "未提供对话文本时使用的表情动作。",
                },
                "wait_seconds": {"type": "integer", "minimum": 0, "maximum": 10, "default": 8},
            },
            "additionalProperties": False,
        },
        chat_scope="private",
        visibility="visible",
    )
    async def tool_visit_partner(
        self, message: str = "", reaction: str = "wave", wait_seconds: Any = 8, **kwargs: Any
    ) -> Dict[str, Any]:
        disabled = self._tool_denial(kwargs)
        if disabled:
            return disabled
        ws = coerce_int(wait_seconds, 8, 0, 10)
        res = await asyncio.to_thread(self._bridge.visit_partner, str(message or ""), str(reaction or "wave"), ws)
        return self._format_tool_result(res)

    @Tool(
        "maivalley_do_activity",
        description="在游戏已开启行动授权的前提下，短时安排一项安全的岛上日常活动（读书、坐下、散步、观景、逛店等），随后立即交还自主生活。",
        parameters={
            "type": "object",
            "properties": {
                "kind": {
                    "type": "string",
                    "enum": list(SAFE_ACTIVITY_KINDS),
                    "description": "活动类型：read/sit/stroll/view/shop/rest/sleep。",
                },
                "room": {
                    "type": "string",
                    "enum": ["", "main", "left", "clothes", "right", "upstairs"],
                    "default": "",
                    "description": "逛店时可选指定房间。",
                },
                "wait_seconds": {"type": "integer", "minimum": 0, "maximum": 8, "default": 5},
            },
            "required": ["kind"],
            "additionalProperties": False,
        },
        chat_scope="private",
        visibility="visible",
    )
    async def tool_do_activity(
        self, kind: str = "", room: str = "", wait_seconds: Any = 5, **kwargs: Any
    ) -> Dict[str, Any]:
        disabled = self._tool_denial(kwargs)
        if disabled:
            return disabled
        ws = coerce_int(wait_seconds, 5, 0, 8)
        res = await asyncio.to_thread(self._bridge.do_activity, str(kind or ""), str(room or ""), ws)
        return self._format_tool_result(res)

    @Tool(
        "maivalley_cancel_action",
        description="在游戏已开启行动授权的前提下，取消一条进行中的岛上活动（需提供 action_id）。",
        parameters={
            "type": "object",
            "properties": {
                "action_id": {"type": "string", "minLength": 1, "description": "需要取消的活动编号。"},
            },
            "required": ["action_id"],
            "additionalProperties": False,
        },
        chat_scope="private",
    )
    async def tool_cancel_action(self, action_id: str = "", **kwargs: Any) -> Dict[str, Any]:
        disabled = self._tool_denial(kwargs)
        if disabled:
            return disabled
        res = await asyncio.to_thread(self._bridge.cancel_action, str(action_id or ""))
        return self._format_tool_result(res)


def create_plugin() -> MaiValleyCompanionPlugin:
    return MaiValleyCompanionPlugin()
