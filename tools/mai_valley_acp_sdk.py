#!/usr/bin/env python3
"""Mai Valley v3 · Zero-Dependency Python 3 Director/Dev ACP / JSON-RPC 2.0 Client SDK.

Connects to Mai Valley v3's local Director/Dev TCP NDJSON JSON-RPC 2.0 daemon (default 127.0.0.1:19770,
enabled explicitly via --rpc-port, MAI_VALLEY_RPC_PORT, --rpc-daemon-test, or --dev-scene)
and exposes typed convenience wrappers for all 75 Director RPC methods plus asynchronous event polling.
For identity-scoped consumer Resident AI agents, use `mai_valley_resident_sdk.MaiValleyResidentClient` (default port 19780).

Usage:
    from mai_valley_acp_sdk import MaiValleyClient

    with MaiValleyClient(port=19770) as mv:
        print(mv.ping())
        snap = mv.world_get_snapshot()
        mv.scene_switch(2)
        mv.room_mount_window("back", -3.0, width_m=2.2)
"""

from __future__ import annotations

from collections import deque
import json
import socket
import time
from typing import Any, Deque, Dict, List, Optional

import math

MAX_LINE_BYTES = 8 * 1024 * 1024
DEFAULT_MAX_PENDING_EVENTS = 1024


def _require_finite_number(val: Any, name: str) -> float:
    if isinstance(val, bool) or not isinstance(val, (int, float)) or not math.isfinite(float(val)):
        raise ValueError(f"{name} must be a finite int or float, got {val!r}")
    return float(val)


class MaiValleyRpcError(RuntimeError):
    """Raised when the Mai Valley JSON-RPC daemon returns an error object."""

    def __init__(self, code: int, message: str, data: Any = None) -> None:
        super().__init__(f"JSON-RPC error {code}: {message}")
        self.code = code
        self.message = message
        self.data = data


class MaiValleyClient:
    """Zero-dependency TCP NDJSON JSON-RPC 2.0 client for Mai Valley v3 Director/Dev RPC (75 methods)."""

    ALL_METHODS: tuple[str, ...] = (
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

    def __init__(
        self,
        host: str = "127.0.0.1",
        port: int = 19770,
        timeout: float = 10.0,
        *,
        max_pending_events: int = DEFAULT_MAX_PENDING_EVENTS,
    ) -> None:
        self.host = host
        self.port = int(port)
        self.timeout = float(timeout)
        self._sock: Optional[socket.socket] = None
        self._buf = bytearray()
        self._req_id = 0
        self.pending_events: Deque[Dict[str, Any]] = deque(maxlen=max(1, int(max_pending_events)))

    def connect(self, retries: int = 1, retry_delay: float = 0.25) -> "MaiValleyClient":
        self.close()
        last_err: Optional[Exception] = None
        attempts = max(1, retries)
        for attempt in range(attempts):
            try:
                sock = socket.create_connection((self.host, self.port), timeout=self.timeout)
                sock.settimeout(self.timeout)
                self._sock = sock
                self._buf.clear()
                return self
            except OSError as exc:
                last_err = exc
                if attempt + 1 < attempts:
                    time.sleep(retry_delay)
        raise ConnectionError(f"Failed to connect to Mai Valley RPC at {self.host}:{self.port}: {last_err}")

    def close(self) -> None:
        if self._sock is not None:
            try:
                self._sock.close()
            except OSError:
                pass
            self._sock = None
        self._buf.clear()

    def __enter__(self) -> "MaiValleyClient":
        if self._sock is None:
            self.connect()
        return self

    def __exit__(self, exc_type: Any, exc: Any, tb: Any) -> None:
        self.close()

    def _read_line(self, timeout: Optional[float] = None) -> Optional[str]:
        assert self._sock is not None, "Client is not connected"
        prev_timeout = self._sock.gettimeout()
        if timeout is not None:
            self._sock.settimeout(timeout)
        try:
            scan_from = 0
            while True:
                nl = self._buf.find(b"\n", scan_from)
                if nl != -1:
                    if nl > MAX_LINE_BYTES:
                        self._buf.clear()
                        self.close()
                        raise MaiValleyRpcError(-32700, "RPC frame exceeded 8 MiB limit")
                    raw = bytes(self._buf[:nl])
                    del self._buf[: nl + 1]
                    return raw.decode("utf-8", errors="replace").strip()
                if len(self._buf) > MAX_LINE_BYTES:
                    self._buf.clear()
                    self.close()
                    raise MaiValleyRpcError(-32700, "RPC frame exceeded 8 MiB limit")
                scan_from = len(self._buf)
                chunk = self._sock.recv(65536)
                if not chunk:
                    self.close()
                    raise ConnectionError("Mai Valley RPC server closed the connection")
                self._buf.extend(chunk)
        except socket.timeout:
            return None
        finally:
            if timeout is not None and self._sock is not None:
                self._sock.settimeout(prev_timeout)

    def call(self, method: str, params: Optional[Dict[str, Any]] = None) -> Any:
        """Send a JSON-RPC 2.0 request and wait for the matching response."""
        if self._sock is None:
            self.connect()
        assert self._sock is not None
        self._req_id += 1
        req_id = self._req_id
        payload = {
            "jsonrpc": "2.0",
            "id": req_id,
            "method": method,
            "params": params or {},
        }
        line = (json.dumps(payload, ensure_ascii=False, allow_nan=False) + "\n").encode("utf-8")
        try:
            self._sock.sendall(line)
        except OSError:
            self.close()
            raise

        deadline = time.monotonic() + self.timeout
        while True:
            rem = deadline - time.monotonic()
            if rem <= 0.0:
                self.close()
                raise TimeoutError(f"Timed out waiting for RPC response to {method} (id={req_id})")
            try:
                raw_line = self._read_line(timeout=rem)
            except OSError:
                self.close()
                raise
            if raw_line is None:
                self.close()
                raise TimeoutError(f"Timed out waiting for RPC response to {method} (id={req_id})")
            if not raw_line:
                continue
            try:
                msg = json.loads(raw_line)
            except json.JSONDecodeError as exc:
                self.close()
                raise MaiValleyRpcError(-32700, f"Malformed JSON-RPC response from daemon: {exc}") from exc
            if not isinstance(msg, dict):
                continue
            if msg.get("id") is None and msg.get("error") is not None:
                err = msg["error"]
                if isinstance(err, dict):
                    raise MaiValleyRpcError(
                        int(err.get("code", -32000)),
                        str(err.get("message", "Unknown RPC error")),
                        err.get("data"),
                    )
                raise MaiValleyRpcError(-32000, str(err))
            if "id" not in msg or msg.get("id") is None:
                self.pending_events.append(msg)
                continue
            if msg.get("id") == req_id:
                if "error" in msg and msg["error"] is not None:
                    err = msg["error"]
                    raise MaiValleyRpcError(
                        int(err.get("code", -32000)),
                        str(err.get("message", "Unknown RPC error")),
                        err.get("data"),
                    )
                return msg.get("result")

    def poll_events(self, wait_s: float = 0.05) -> List[Dict[str, Any]]:
        """Drain buffered + freshly arriving server-pushed JSON-RPC notifications."""
        if self._sock is not None and wait_s > 0.0:
            deadline = time.monotonic() + wait_s
            while True:
                rem = deadline - time.monotonic()
                if rem <= 0.0:
                    break
                raw_line = self._read_line(timeout=rem)
                if raw_line is None:
                    break
                if not raw_line:
                    continue
                try:
                    msg = json.loads(raw_line)
                except json.JSONDecodeError:
                    continue
                if isinstance(msg, dict) and ("id" not in msg or msg.get("id") is None):
                    self.pending_events.append(msg)
        out = list(self.pending_events)
        self.pending_events.clear()
        return out

    # ---- RPC & Events ----
    def ping(self) -> Dict[str, Any]:
        return self.call("rpc.ping")

    def describe(self) -> Dict[str, Any]:
        return self.call("rpc.describe")

    def events_subscribe(self, topics: Optional[List[str]] = None) -> Dict[str, Any]:
        return self.call("events.subscribe", {"topics": topics or ["*"]})

    def events_unsubscribe(self) -> Dict[str, Any]:
        return self.call("events.unsubscribe")

    # ---- World, Perf & Cross-Player Home Packages ----
    def world_get_snapshot(
        self,
        include_assets: bool = True,
        persist_file: bool = False,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"include_assets": bool(include_assets)}
        if persist_file:
            params["persist_file"] = True
        return self.call("world.get_snapshot", params)

    def world_query_spatial(
        self,
        op: str | float = "sphere_query",
        z: Optional[float] = None,
        radius: Optional[float] = None,
        *,
        center: Optional[List[float]] = None,
        radius_m: Optional[float] = None,
        from_pos: Optional[List[float]] = None,
        to_pos: Optional[List[float]] = None,
        respect_smoke: bool = True,
        x: Optional[float] = None,
        ref_y: float = 2.0,
    ) -> Dict[str, Any]:
        """Accept the original (x, z, radius) as well as named spatial operations."""
        if not isinstance(op, str):
            x, op = float(op), "sphere_query"
        if radius_m is None:
            radius_m = radius if radius is not None else (5.0 if x is not None else 3.5)
        params: Dict[str, Any] = {"op": op}
        if op == "los_check":
            params["from"] = [float(v) for v in (from_pos if from_pos is not None else [0.0, 1.5, 0.0])]
            params["to"] = [float(v) for v in (to_pos if to_pos is not None else [0.0, 1.5, 5.0])]
            params["respect_smoke"] = bool(respect_smoke)
        elif op == "sphere_query":
            if center is not None:
                ctr = [float(v) for v in center]
            elif x is not None or z is not None:
                ctr = [float(x if x is not None else 0.0), 0.5, float(z if z is not None else 0.0)]
            else:
                ctr = [0.0, 0.5, 0.0]
            params["center"] = ctr
            params["radius_m"] = float(radius_m)
        elif op == "ground_height":
            params["x"] = float(x if x is not None else (center[0] if center is not None else 0.0))
            params["z"] = float(z if z is not None else (center[2] if center is not None else 0.0))
            params["ref_y"] = float(ref_y)
        return self.call("world.query_spatial", params)

    def world_emit_custom_event(
        self,
        event_name: Optional[str] = None,
        payload: Optional[Dict[str, Any]] = None,
        *,
        topic: Optional[str] = None,
    ) -> Dict[str, Any]:
        resolved_name = event_name if event_name is not None else (topic if topic is not None else "custom")
        return self.call(
            "world.emit_custom_event",
            {"event_name": str(resolved_name), "payload": payload or {}},
        )

    def perf_get_metrics(self, multimesh_batching: Optional[bool] = None) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if multimesh_batching is not None:
            params["multimesh_batching"] = bool(multimesh_batching)
        return self.call("perf.get_metrics", params)

    def home_export_bundle(
        self,
        author_id: Optional[str] = None,
        home_title: Optional[str] = None,
        *,
        owner: Optional[Dict[str, Any]] = None,
        save_path: str = "",
        summary_only: bool = False,
        owner_name: Optional[str] = None,
        title: Optional[str] = None,
        version: Optional[int] = None,
        include_blobs: Optional[bool] = None,
    ) -> Dict[str, Any]:
        owner_meta: Dict[str, Any] = dict(owner) if owner is not None else {}
        resolved_author = author_id if author_id is not None else owner_name
        resolved_title = home_title if home_title is not None else title
        if resolved_author is not None:
            owner_meta["author_id"] = str(resolved_author)
        elif "author_id" not in owner_meta:
            owner_meta["author_id"] = "MaiBot"
        if resolved_title is not None:
            owner_meta["home_title"] = str(resolved_title)
        elif "home_title" not in owner_meta:
            owner_meta["home_title"] = "Mai Valley Home"
        params: Dict[str, Any] = {"owner": owner_meta}
        if save_path:
            params["save_path"] = str(save_path)
        if summary_only:
            params["summary_only"] = True
        if version is not None:
            params["version"] = int(version)
        if include_blobs is not None:
            params["include_blobs"] = bool(include_blobs)
        return self.call("home.export_bundle", params)

    def home_visit_bundle(
        self,
        bundle: Optional[Dict[str, Any]] = None,
        *,
        bundle_path: Optional[str] = None,
        persist_custom_blueprints: bool = False,
        bake_new_thumbnails: bool = False,
        progressive_hydration: Optional[bool] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "persist_custom_blueprints": bool(persist_custom_blueprints),
            "bake_new_thumbnails": bool(bake_new_thumbnails),
        }
        if progressive_hydration is not None:
            params["progressive_hydration"] = bool(progressive_hydration)
        if bundle is not None:
            params["bundle"] = bundle
        elif bundle_path is not None:
            params["bundle_path"] = str(bundle_path)
        return self.call("home.visit_bundle", params)

    def cas_has_blobs(self, cas_hashes: List[str]) -> Dict[str, Any]:
        return self.call("cas.has_blobs", {"cas_hashes": [str(h) for h in cas_hashes]})

    def cas_put_blobs(
        self,
        blobs: Dict[str, Any],
        *,
        persist_disk: bool = True,
        defer_hydration: bool = True,
    ) -> Dict[str, Any]:
        return self.call(
            "cas.put_blobs",
            {
                "blobs": dict(blobs),
                "persist_disk": bool(persist_disk),
                "defer_hydration": bool(defer_hydration),
            },
        )

    def cas_stats(self) -> Dict[str, Any]:
        return self.call("cas.stats", {})

    # ---- Scene & Indoor Architecture (r23 16-Window + Unlimited R8 Floor Zones) ----
    def scene_switch(
        self,
        scene_index: Optional[int] = None,
        *,
        scene_path: Optional[str] = None,
    ) -> Dict[str, Any]:
        if scene_path is not None:
            return self.call("scene.switch", {"scene_path": str(scene_path)})
        return self.call("scene.switch", {"scene_idx": int(0 if scene_index is None else scene_index)})

    def scene_set_solar_hour(self, hour: float) -> Dict[str, Any]:
        return self.call("scene.set_solar_hour", {"hour": float(hour)})

    def scene_set_environment(
        self,
        biome: Optional[str] = None,
        weather: Optional[str] = None,
        *,
        solar_hour: Optional[float] = None,
        time_preset: Optional[int] = None,
        auto_weather: Optional[bool] = None,
        preview_shower: Optional[bool] = None,
        ambience_muted: Optional[bool] = None,
        room_finishes: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if biome is not None:
            params["biome"] = biome
        if weather is not None:
            params["weather"] = weather
        if solar_hour is not None:
            params["solar_hour"] = float(solar_hour)
        if time_preset is not None:
            params["time_preset"] = int(time_preset)
        if auto_weather is not None:
            params["auto_weather"] = bool(auto_weather)
        if preview_shower is not None:
            params["preview_shower"] = bool(preview_shower)
        if ambience_muted is not None:
            params["ambience_muted"] = bool(ambience_muted)
        if room_finishes is not None:
            params["room_finishes"] = room_finishes
        return self.call("scene.set_environment", params)

    def room_paint_floor_zone(
        self,
        min_x: float,
        max_x: float,
        min_z: float,
        max_z: float,
        theme_id: str,
        record_undo: bool = True,
    ) -> Dict[str, Any]:
        return self.call(
            "room.paint_floor_zone",
            {
                "min_x": min_x,
                "max_x": max_x,
                "min_z": min_z,
                "max_z": max_z,
                "theme": theme_id,
                "record_undo": record_undo,
            },
        )

    def room_paint_wall_zone(self, zone_key: str, theme_id: str, record_undo: bool = True) -> Dict[str, Any]:
        return self.call(
            "room.paint_wall_zone",
            {"zone_key": zone_key, "theme": theme_id, "record_undo": record_undo},
        )

    def room_clear_zones(self, record_undo: bool = True) -> Dict[str, Any]:
        return self.call("room.clear_zones", {"record_undo": record_undo})

    def room_mount_window(
        self,
        wall_face: str,
        offset_along_wall: float,
        height_y: float = 2.85,
        window_block_id: str = "ugc_indoor_daylight_window",
        width_m: float = 2.20,
        variant: str = "default",
        record_undo: bool = True,
    ) -> Dict[str, Any]:
        return self.call(
            "room.mount_window",
            {
                "wall_face": wall_face,
                "offset": offset_along_wall,
                "height_y": height_y,
                "window_id": window_block_id,
                "width_m": width_m,
                "variant": variant,
                "record_undo": record_undo,
            },
        )

    # ---- Assets & Workbench Editor ----
    def asset_spawn(
        self,
        block_id: str,
        pos: List[float],
        rot_y: float = 0.0,
        variant: str = "default",
        mirror_x: bool = False,
        ugc_seed: Optional[int] = None,
        ugc_params: Optional[Dict[str, Any]] = None,
        record_undo: bool = True,
        *,
        inst_uid: Optional[str] = None,
        item_id: Optional[str] = None,
        pop_tween: Optional[bool] = None,
    ) -> Dict[str, Any]:
        payload: Dict[str, Any] = {
            "id": block_id,
            "block_id": block_id,
            "pos": [float(v) for v in pos],
            "rot_y": rot_y,
            "variant": variant,
            "mirror_x": mirror_x,
            "record_undo": record_undo,
        }
        if ugc_seed is not None:
            payload["ugc_seed"] = int(ugc_seed)
        if ugc_params is not None:
            payload["ugc_params"] = dict(ugc_params)
        if inst_uid is not None:
            payload["inst_uid"] = str(inst_uid)
        if item_id is not None:
            payload["item_id"] = str(item_id)
        if pop_tween is not None:
            payload["pop_tween"] = bool(pop_tween)
        return self.call("asset.spawn", payload)

    def asset_mutate_ugc(
        self,
        inst_uid: str,
        ugc_seed: Optional[int] = None,
        ugc_params: Optional[Dict[str, Any]] = None,
        width_delta: Optional[float] = None,
        replace_params: bool = False,
        record_undo: bool = True,
    ) -> Dict[str, Any]:
        payload: Dict[str, Any] = {
            "inst_uid": inst_uid,
            "replace_params": bool(replace_params),
            "record_undo": bool(record_undo),
        }
        if ugc_seed is not None:
            payload["ugc_seed"] = int(ugc_seed)
        if ugc_params is not None:
            payload["ugc_params"] = dict(ugc_params)
        if width_delta is not None:
            payload["width_delta"] = float(width_delta)
        return self.call("asset.mutate_ugc", payload)

    def asset_list_surface_planes(
        self,
        host_uid: str = "",
        *,
        inst_uid: Optional[str] = None,
    ) -> Dict[str, Any]:
        resolved_uid = host_uid if host_uid else (inst_uid or "")
        payload: Dict[str, Any] = {"host_uid": str(resolved_uid)}
        if inst_uid is not None:
            payload["inst_uid"] = str(inst_uid)
        return self.call("asset.list_surface_planes", payload)

    def asset_place_on_surface(
        self,
        host_uid: str,
        block_id: str,
        plane_index: Optional[int] = None,
        plane_id: Optional[str] = None,
        local_x: Optional[float] = None,
        local_z: Optional[float] = None,
        rot_y_rel: float = 0.0,
        variant: str = "default",
        ugc_seed: Optional[int] = None,
        ugc_params: Optional[Dict[str, Any]] = None,
        record_undo: bool = True,
        *,
        mirror_x: bool = False,
        inst_uid: Optional[str] = None,
        pop_tween: Optional[bool] = None,
    ) -> Dict[str, Any]:
        payload: Dict[str, Any] = {
            "host_uid": host_uid,
            "block_id": block_id,
            "rot_y_rel": float(rot_y_rel),
            "variant": variant,
            "mirror_x": bool(mirror_x),
            "record_undo": bool(record_undo),
        }
        if plane_index is not None:
            payload["plane_index"] = int(plane_index)
        if plane_id is not None:
            payload["plane_id"] = str(plane_id)
        if local_x is not None:
            payload["local_x"] = float(local_x)
        if local_z is not None:
            payload["local_z"] = float(local_z)
        if ugc_seed is not None:
            payload["ugc_seed"] = int(ugc_seed)
        if ugc_params is not None:
            payload["ugc_params"] = dict(ugc_params)
        if inst_uid is not None:
            payload["inst_uid"] = str(inst_uid)
        if pop_tween is not None:
            payload["pop_tween"] = bool(pop_tween)
        return self.call("asset.place_on_surface", payload)

    def building_spawn(self, spec: Dict[str, Any], record_undo: bool = True) -> Dict[str, Any]:
        payload = dict(spec)
        payload["record_undo"] = bool(record_undo)
        return self.call("building.spawn", payload)

    def building_update_spec(
        self,
        building_id: str,
        spec_patch: Dict[str, Any],
        record_undo: bool = True,
    ) -> Dict[str, Any]:
        return self.call(
            "building.update_spec",
            {"id": building_id, "spec": dict(spec_patch), "record_undo": bool(record_undo)},
        )

    # ---- Procedural Blueprints v2 (r27 Real-Time Agent Authoring & 32x32 Preview) ----
    def blueprint_list(
        self,
        category: str = "",
        archetype: str = "",
        only_declarative: bool = False,
    ) -> Dict[str, Any]:
        return self.call(
            "blueprint.list",
            {
                "category": category,
                "archetype": archetype,
                "only_declarative": bool(only_declarative),
            },
        )

    def blueprint_get(self, block_id: str) -> Dict[str, Any]:
        return self.call("blueprint.get", {"block_id": block_id})

    def blueprint_lint(
        self,
        blueprint: Dict[str, Any],
        ugc_seed: int = -1,
        ugc_params: Optional[Dict[str, Any]] = None,
    ) -> Dict[str, Any]:
        return self.call(
            "blueprint.lint",
            {
                "blueprint": blueprint,
                "ugc_seed": int(ugc_seed),
                "ugc_params": ugc_params or {},
            },
        )

    def blueprint_register(
        self,
        blueprint: Dict[str, Any],
        persist: bool = False,
        enforce_pixel_guard: bool = False,
        hot_reload_placed: bool = True,
        include_preview: bool = True,
    ) -> Dict[str, Any]:
        return self.call(
            "blueprint.register",
            {
                "blueprint": blueprint,
                "persist": bool(persist),
                "enforce_pixel_guard": bool(enforce_pixel_guard),
                "hot_reload_placed": bool(hot_reload_placed),
                "include_preview": bool(include_preview),
            },
        )

    def blueprint_preview_thumbnail(
        self,
        block_id: str = "",
        blueprint: Optional[Dict[str, Any]] = None,
        ugc_seed: int = -1,
        ugc_params: Optional[Dict[str, Any]] = None,
        yaw_deg: float = 0.0,
        *,
        variant: str = "default",
        custom_remap: Optional[Dict[str, str]] = None,
    ) -> Dict[str, Any]:
        payload: Dict[str, Any] = {
            "ugc_seed": int(ugc_seed),
            "ugc_params": ugc_params or {},
            "yaw_deg": float(yaw_deg),
            "variant": str(variant),
        }
        if custom_remap is not None:
            payload["custom_remap"] = dict(custom_remap)
        if blueprint is not None:
            payload["blueprint"] = blueprint
        else:
            payload["block_id"] = block_id
        return self.call("blueprint.preview_thumbnail", payload)

    def asset_transform(
        self,
        inst_uid: str,
        pos: List[float],
        rot_y: float = 0.0,
        mirror_x: bool = False,
        record_undo: bool = True,
    ) -> Dict[str, Any]:
        return self.call(
            "asset.transform",
            {
                "inst_uid": inst_uid,
                "pos": [float(v) for v in pos],
                "rot_y": rot_y,
                "mirror_x": mirror_x,
                "record_undo": record_undo,
            },
        )

    def asset_remove(self, inst_uid: str, record_undo: bool = True) -> Dict[str, Any]:
        return self.call("asset.remove", {"inst_uid": inst_uid, "record_undo": record_undo})

    def asset_invoke_action(
        self,
        target_uid: str = "",
        action: str = "interact",
        args: Optional[Dict[str, Any]] = None,
        request_id: Optional[str] = None,
        *,
        inst_uid: Optional[str] = None,
    ) -> Dict[str, Any]:
        uid = target_uid if target_uid else (inst_uid or "")
        payload: Dict[str, Any] = {
            "target_uid": str(uid),
            "action": str(action),
        }
        if args is not None:
            payload["args"] = dict(args)
        if request_id is not None:
            payload["request_id"] = request_id
        return self.call("asset.invoke_action", payload)

    def asset_patch_capabilities(
        self,
        *,
        define_catalog_capabilities: Optional[Dict[str, Any]] = None,
        define_instance_capabilities: Optional[Dict[str, Any]] = None,
        add_links: Optional[List[Dict[str, Any]]] = None,
        invoke_actions: Optional[List[Dict[str, Any]]] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if define_catalog_capabilities is not None:
            params["define_catalog_capabilities"] = dict(define_catalog_capabilities)
        if define_instance_capabilities is not None:
            params["define_instance_capabilities"] = dict(define_instance_capabilities)
        if add_links is not None:
            params["add_links"] = list(add_links)
        if invoke_actions is not None:
            params["invoke_actions"] = list(invoke_actions)
        return self.call("asset.patch_capabilities", params)

    def asset_add_link(
        self,
        source_uid: str,
        target_uid: str,
        *,
        when_signal: Optional[str] = None,
        do_action: Optional[str] = None,
        condition: Optional[Dict[str, Any]] = None,
        link_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "source_uid": str(source_uid),
            "target_uid": str(target_uid),
        }
        if when_signal is not None:
            params["when_signal"] = str(when_signal)
        if do_action is not None:
            params["do_action"] = str(do_action)
        if condition is not None:
            params["condition"] = dict(condition)
        if link_id is not None:
            params["id"] = str(link_id)
        return self.call("asset.add_link", params)

    def editor_undo(self) -> Dict[str, Any]:
        return self.call("editor.undo")

    def editor_redo(self) -> Dict[str, Any]:
        return self.call("editor.redo")

    def editor_set_xray(
        self,
        mode: str,
        *,
        focus_world: Optional[List[float]] = None,
        radius_m: Optional[float] = None,
        open_workbench: Optional[bool] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"mode": str(mode)}
        if focus_world is not None:
            params["focus_world"] = [float(v) for v in focus_world]
        if radius_m is not None:
            params["radius_m"] = float(radius_m)
        if open_workbench is not None:
            params["open_workbench"] = bool(open_workbench)
        return self.call("editor.set_xray", params)

    def editor_inspect_target(
        self,
        kind: str,
        target_id: str = "",
        *,
        open_workbench: bool = True,
    ) -> Dict[str, Any]:
        return self.call(
            "editor.inspect_target",
            {"kind": kind, "target_id": target_id, "open_workbench": bool(open_workbench)},
        )

    def editor_get_thumbnails_stats(self) -> Dict[str, Any]:
        return self.call("editor.get_thumbnails_stats")

    # ---- Navigation, Residents & Autonomy ----
    def nav_get_stats(self) -> Dict[str, Any]:
        return self.call("nav.get_stats")

    def nav_rebake(self, step_m: Optional[float] = None) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if step_m is not None:
            params["step_m"] = float(step_m)
        return self.call("nav.rebake", params)

    def nav_find_path(
        self,
        start: List[float],
        goal: List[float],
        smooth: bool = True,
    ) -> Dict[str, Any]:
        return self.call("nav.find_path", {"from": start, "to": goal, "smooth": bool(smooth)})

    def resident_move_to(
        self,
        char_id: str,
        target_pos: List[float],
        *,
        speed_m_s: Optional[float] = None,
        instant: bool = False,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "target_pos": [float(v) for v in target_pos],
            "instant": bool(instant),
        }
        if speed_m_s is not None:
            params["speed_m_s"] = float(speed_m_s)
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.move_to", params)

    def resident_emote(
        self,
        char_id: str,
        emote: str = "sparkle",
        text: str = "",
        duration_s: float = 5.0,
        *,
        style: Optional[str] = None,
        hop: bool = False,
        clear: bool = False,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": char_id,
            "emote": emote,
            "text": text,
            "duration_s": _require_finite_number(duration_s, "duration_s"),
        }
        if style is not None:
            params["style"] = str(style)
        if hop:
            params["hop"] = True
        if clear:
            params["clear"] = True
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.emote", params)

    def resident_navigate_to(
        self,
        char_id: str,
        target_pos: Optional[List[float]] = None,
        *,
        speed_m_s: Optional[float] = None,
        instant: bool = False,
        smooth: bool = True,
        target_scene: Optional[str] = None,
        pre_equip_prop: Optional[str] = None,
        equip_prop: Optional[str] = None,
        departure_emote: Optional[str] = None,
        departure_text: Optional[str] = None,
        arrival_emote: Optional[str] = None,
        arrival_text: Optional[str] = None,
        bubble_duration_s: Optional[float] = None,
        bubble_style: Optional[str] = None,
        override_hold_s: Optional[float] = None,
        target: Optional[List[float]] = None,
    ) -> Dict[str, Any]:
        pos = target_pos if target_pos is not None else target
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "instant": bool(instant),
            "smooth": bool(smooth),
        }
        if pos is not None:
            params["target_pos"] = [float(v) for v in pos]
        if speed_m_s is not None:
            params["speed_m_s"] = float(speed_m_s)
        if target_scene is not None:
            params["target_scene"] = str(target_scene)
        if pre_equip_prop is not None:
            params["pre_equip_prop"] = str(pre_equip_prop)
        if equip_prop is not None:
            params["equip_prop"] = str(equip_prop)
        if departure_emote is not None:
            params["departure_emote"] = str(departure_emote)
        if departure_text is not None:
            params["departure_text"] = str(departure_text)
        if arrival_emote is not None:
            params["arrival_emote"] = str(arrival_emote)
        if arrival_text is not None:
            params["arrival_text"] = str(arrival_text)
        if bubble_duration_s is not None:
            params["bubble_duration_s"] = float(bubble_duration_s)
        if bubble_style is not None:
            params["bubble_style"] = str(bubble_style)
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.navigate_to", params)

    def resident_navigate_and_interact(
        self,
        char_id: str,
        target_uid: str,
        *,
        action: str = "auto",
        args: Optional[Dict[str, Any]] = None,
        target_scene: Optional[str] = None,
        speed_m_s: Optional[float] = None,
        instant: bool = False,
        instant_interact: bool = False,
        pre_equip_prop: Optional[str] = None,
        equip_prop: Optional[str] = None,
        departure_emote: Optional[str] = None,
        departure_text: Optional[str] = None,
        arrival_emote: Optional[str] = None,
        arrival_text: Optional[str] = None,
        bubble_duration_s: Optional[float] = None,
        bubble_style: Optional[str] = None,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "target_uid": str(target_uid),
            "action": str(action),
            "instant": bool(instant),
            "instant_interact": bool(instant_interact),
        }
        if args is not None:
            params["args"] = dict(args)
        if target_scene is not None:
            params["target_scene"] = str(target_scene)
        if speed_m_s is not None:
            params["speed_m_s"] = float(speed_m_s)
        if pre_equip_prop is not None:
            params["pre_equip_prop"] = str(pre_equip_prop)
        if equip_prop is not None:
            params["equip_prop"] = str(equip_prop)
        if departure_emote is not None:
            params["departure_emote"] = str(departure_emote)
        if departure_text is not None:
            params["departure_text"] = str(departure_text)
        if arrival_emote is not None:
            params["arrival_emote"] = str(arrival_emote)
        if arrival_text is not None:
            params["arrival_text"] = str(arrival_text)
        if bubble_duration_s is not None:
            params["bubble_duration_s"] = float(bubble_duration_s)
        if bubble_style is not None:
            params["bubble_style"] = str(bubble_style)
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.navigate_and_interact", params)

    def resident_equip_prop(
        self,
        char_id: str,
        prop_id: str,
        hand_side: int = 0,
        *,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "prop_id": str(prop_id),
            "hand_side": int(hand_side),
        }
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.equip_prop", params)

    def resident_unequip_prop(
        self,
        char_id: str,
        *,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"char_id": str(char_id)}
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.unequip_prop", params)

    def resident_sit(
        self,
        char_id: str,
        *,
        instant: bool = False,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"char_id": str(char_id), "instant": bool(instant)}
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.sit", params)

    def resident_stand(
        self,
        char_id: str,
        *,
        instant: bool = False,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"char_id": str(char_id), "instant": bool(instant)}
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.stand", params)

    def resident_hop(
        self,
        char_id: str,
        *,
        override_hold_s: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"char_id": str(char_id)}
        if override_hold_s is not None:
            params["override_hold_s"] = float(override_hold_s)
        return self.call("resident.hop", params)

    def vfx_spawn_transient(
        self,
        kind: str = "smoke_screen",
        pos: Optional[List[float]] = None,
        radius_m: float = 2.5,
        duration_s: float = 10.0,
        *,
        vfx_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "kind": str(kind),
            "pos": [float(v) for v in (pos if pos is not None else [0.0, 0.0, 0.0])],
            "radius_m": float(radius_m),
            "duration_s": _require_finite_number(duration_s, "duration_s"),
        }
        if vfx_id is not None:
            params["id"] = str(vfx_id)
        return self.call("vfx.spawn_transient", params)

    def autonomy_get_status(self) -> Dict[str, Any]:
        return self.call("autonomy.get_status")

    def autonomy_set_enabled(self, enabled: bool) -> Dict[str, Any]:
        return self.call("autonomy.set_enabled", {"enabled": bool(enabled)})

    def autonomy_list_affordances(self) -> Dict[str, Any]:
        return self.call("autonomy.list_affordances")

    def autonomy_step_now(
        self,
        *,
        char_id: str = "",
        preferred_role: str = "",
        instant: bool = False,
        social_encounter: bool = False,
        partner_id: str = "",
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if char_id:
            params["char_id"] = str(char_id)
        if preferred_role:
            params["preferred_role"] = str(preferred_role)
        if instant:
            params["instant"] = True
        if social_encounter:
            params["social_encounter"] = True
        if partner_id:
            params["partner_id"] = str(partner_id)
        return self.call("autonomy.step_now", params)



    # ---- Dynamic Nature, Climate & Ambience (r25 / r26) ----
    def nature_get_status(self) -> Dict[str, Any]:
        return self.call("nature.get_status")

    def nature_set_mode(
        self,
        automatic: Optional[bool] = None,
        preview_shower: Optional[bool] = None,
        ambience_muted: Optional[bool] = None,
        phase: Optional[float] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if automatic is not None:
            params["automatic"] = bool(automatic)
        if preview_shower is not None:
            params["preview_shower"] = bool(preview_shower)
        if ambience_muted is not None:
            params["ambience_muted"] = bool(ambience_muted)
        if phase is not None:
            params["phase"] = float(phase)
        return self.call("nature.set_mode", params)


    def resident_list_catalog(self, rescan_user_dir: bool = False) -> Dict[str, Any]:
        return self.call("resident.list_catalog", {"rescan_user_dir": bool(rescan_user_dir)})

    def resident_validate_pack(
        self,
        *,
        dir_path: Optional[str] = None,
        spec: Optional[Dict[str, Any]] = None,
        textures_b64: Optional[Dict[str, str]] = None,
        strict_pure_black: bool = True,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"strict_pure_black": bool(strict_pure_black)}
        if dir_path is not None:
            params["dir_path"] = dir_path
        if spec is not None:
            params["spec"] = spec
        if textures_b64 is not None:
            params["textures_b64"] = textures_b64
        return self.call("resident.validate_pack", params)

    def resident_register_custom(
        self,
        *,
        dir_path: Optional[str] = None,
        spec: Optional[Dict[str, Any]] = None,
        textures_b64: Optional[Dict[str, str]] = None,
        char_id: Optional[str] = None,
        persist: bool = False,
        auto_sanitize_black: bool = True,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "persist": bool(persist),
            "auto_sanitize_black": bool(auto_sanitize_black),
        }
        if dir_path is not None:
            params["dir_path"] = dir_path
        if spec is not None:
            params["spec"] = spec
        if textures_b64 is not None:
            params["textures_b64"] = textures_b64
        if char_id is not None:
            params["char_id"] = str(char_id)
        return self.call("resident.register_custom", params)

    def resident_spawn(
        self,
        char_id: str,
        pos: Any = (0.0, 0.0, 1.5),
        *,
        replace_char_id: str = "",
        seat_uid: str = "",
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": char_id,
            "pos": [float(v) for v in pos],
        }
        if replace_char_id:
            params["replace_char_id"] = replace_char_id
        if seat_uid:
            params["seat_uid"] = seat_uid
        return self.call("resident.spawn", params)

    # ---- Tracked World Items (Identity, Backpack, Surface Placement & Progress) ----
    def item_list(
        self,
        *,
        holder_id: Optional[str] = None,
        scene_path: Optional[str] = None,
        location_kind: Optional[str] = None,
        kind: Optional[str] = None,
        owner_id: Optional[str] = None,
        host_uid: Optional[str] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if holder_id is not None:
            params["holder_id"] = str(holder_id)
        if scene_path is not None:
            params["scene_path"] = str(scene_path)
        if location_kind is not None:
            params["location_kind"] = str(location_kind)
        if kind is not None:
            params["kind"] = str(kind)
        if owner_id is not None:
            params["owner_id"] = str(owner_id)
        if host_uid is not None:
            params["host_uid"] = str(host_uid)
        return self.call("item.list", params)

    def item_get(self, item_id: str) -> Dict[str, Any]:
        return self.call("item.get", {"item_id": str(item_id)})

    def item_spawn_on_surface(
        self,
        host_uid: str,
        *,
        kind: str = "book",
        title: str = "未命名书籍",
        block_id: str = "prop_book_stack",
        variant: str = "default",
        handheld_prop: str = "book",
        owner_scope: str = "private",
        owner_id: str = "",
        item_id: Optional[str] = None,
        plane_id: Optional[str] = None,
        plane_index: Optional[int] = None,
        local_x: float = 0.0,
        local_z: float = 0.0,
        rot_y_rel: float = 0.0,
        mirror_x: bool = False,
        total_pages: int = 120,
        reading_progress: float = 0.0,
        pop_tween: bool = False,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "host_uid": str(host_uid),
            "kind": str(kind),
            "title": str(title),
            "block_id": str(block_id),
            "variant": str(variant),
            "handheld_prop": str(handheld_prop),
            "owner_scope": str(owner_scope),
            "owner_id": str(owner_id),
            "local_x": float(local_x),
            "local_z": float(local_z),
            "rot_y_rel": float(rot_y_rel),
            "mirror_x": bool(mirror_x),
            "total_pages": int(total_pages),
            "reading_progress": float(reading_progress),
            "pop_tween": bool(pop_tween),
        }
        if item_id is not None:
            params["item_id"] = str(item_id)
        if plane_id is not None:
            params["plane_id"] = str(plane_id)
        if plane_index is not None:
            params["plane_index"] = int(plane_index)
        return self.call("item.spawn_on_surface", params)

    def item_pickup(
        self,
        char_id: str,
        item_id: str,
        *,
        to_hand: bool = True,
        holder_id: Optional[str] = None,
        slot_idx: Optional[int] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "item_id": str(item_id),
            "to_hand": bool(to_hand),
        }
        if holder_id is not None:
            params["holder_id"] = str(holder_id)
        if slot_idx is not None:
            params["slot_idx"] = int(slot_idx)
        return self.call("item.pickup", params)

    def item_stow(
        self,
        char_id: str,
        item_id: str = "",
        *,
        holder_id: Optional[str] = None,
        slot_idx: Optional[int] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "item_id": str(item_id),
        }
        if holder_id is not None:
            params["holder_id"] = str(holder_id)
        if slot_idx is not None:
            params["slot_idx"] = int(slot_idx)
        return self.call("item.stow", params)

    def item_take_from_backpack(
        self,
        char_id: str,
        item_id: str,
        *,
        holder_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "item_id": str(item_id),
        }
        if holder_id is not None:
            params["holder_id"] = str(holder_id)
        return self.call("item.take_from_backpack", params)

    def item_place_on_surface(
        self,
        char_id: str,
        item_id: str,
        host_uid: str,
        *,
        holder_id: Optional[str] = None,
        plane_id: Optional[str] = None,
        plane_index: Optional[int] = None,
        local_x: float = 0.0,
        local_z: float = 0.0,
        rot_y_rel: float = 0.0,
        mirror_x: bool = False,
        pop_tween: bool = False,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "item_id": str(item_id),
            "host_uid": str(host_uid),
            "local_x": float(local_x),
            "local_z": float(local_z),
            "rot_y_rel": float(rot_y_rel),
            "mirror_x": bool(mirror_x),
            "pop_tween": bool(pop_tween),
        }
        if holder_id is not None:
            params["holder_id"] = str(holder_id)
        if plane_id is not None:
            params["plane_id"] = str(plane_id)
        if plane_index is not None:
            params["plane_index"] = int(plane_index)
        return self.call("item.place_on_surface", params)

    def item_set_reading_progress(
        self,
        item_id: str,
        progress: float,
        *,
        reader_id: str = "",
        char_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "item_id": str(item_id),
            "progress": float(progress),
            "reader_id": str(reader_id),
        }
        if char_id is not None:
            params["char_id"] = str(char_id)
        return self.call("item.set_reading_progress", params)

    def item_move_in_backpack(
        self,
        char_id: str,
        item_id: str,
        slot_idx: int,
        *,
        holder_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {
            "char_id": str(char_id),
            "item_id": str(item_id),
            "slot_idx": int(slot_idx),
        }
        if holder_id is not None:
            params["holder_id"] = str(holder_id)
        return self.call("item.move_in_backpack", params)

    def item_sort_backpack(
        self,
        char_id: str,
        *,
        holder_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"char_id": str(char_id)}
        if holder_id is not None:
            params["holder_id"] = str(holder_id)
        return self.call("item.sort_backpack", params)

    def journal_list(
        self,
        *,
        char_id: str = "",
        limit: int = 48,
        kind: str = "",
    ) -> Dict[str, Any]:
        params: Dict[str, Any] = {"limit": int(limit)}
        if char_id:
            params["char_id"] = str(char_id)
        if kind:
            params["kind"] = str(kind)
        return self.call("journal.list", params)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Ping a running Mai Valley v3 JSON-RPC daemon.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=19770)
    args = parser.parse_args()
    with MaiValleyClient(host=args.host, port=args.port) as client:
        print(json.dumps(client.ping(), ensure_ascii=False, indent=2))
