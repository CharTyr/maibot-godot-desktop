#!/usr/bin/env python3
"""Mai Valley v3 · Zero-Dependency Python 3 ACP / JSON-RPC 2.0 Client SDK.

Connects to Mai Valley v3's local TCP NDJSON JSON-RPC 2.0 daemon (default 127.0.0.1:19770)
and exposes typed convenience wrappers for all 61 RPC methods plus asynchronous event polling.

Usage:
    from mai_valley_acp_sdk import MaiValleyClient

    with MaiValleyClient(port=19770) as mv:
        print(mv.ping())
        snap = mv.world_get_snapshot()
        mv.scene_switch(2)
        mv.room_mount_window("back", -3.0, width_m=2.2)
"""

from __future__ import annotations

import json
import socket
import time
from typing import Any, Dict, List, Optional


class MaiValleyRpcError(RuntimeError):
    """Raised when the Mai Valley JSON-RPC daemon returns an error object."""

    def __init__(self, code: int, message: str, data: Any = None) -> None:
        super().__init__(f"JSON-RPC error {code}: {message}")
        self.code = code
        self.message = message
        self.data = data


class MaiValleyClient:
    """Zero-dependency TCP NDJSON JSON-RPC 2.0 client for Mai Valley v3 (61 methods)."""

    ALL_METHODS: tuple[str, ...] = (
        "rpc.ping",
        "rpc.describe",
        "events.subscribe",
        "events.unsubscribe",
        "world.get_snapshot",
        "perf.get_metrics",
        "home.export_bundle",
        "home.visit_bundle",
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

    def __init__(
        self,
        host: str = "127.0.0.1",
        port: int = 19770,
        timeout: float = 10.0,
    ) -> None:
        self.host = host
        self.port = int(port)
        self.timeout = float(timeout)
        self._sock: Optional[socket.socket] = None
        self._buf = bytearray()
        self._req_id = 0
        self.pending_events: List[Dict[str, Any]] = []

    def connect(self, retries: int = 1, retry_delay: float = 0.25) -> "MaiValleyClient":
        last_err: Optional[Exception] = None
        for _ in range(max(1, retries)):
            try:
                sock = socket.create_connection((self.host, self.port), timeout=self.timeout)
                sock.settimeout(self.timeout)
                self._sock = sock
                self._buf.clear()
                return self
            except OSError as exc:
                last_err = exc
                time.sleep(retry_delay)
        raise ConnectionError(f"Failed to connect to Mai Valley RPC at {self.host}:{self.port}: {last_err}")

    def close(self) -> None:
        if self._sock is not None:
            try:
                self._sock.close()
            except OSError:
                pass
            self._sock = None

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
            while True:
                nl = self._buf.find(b"\n")
                if nl != -1:
                    raw = bytes(self._buf[:nl])
                    del self._buf[: nl + 1]
                    return raw.decode("utf-8", errors="replace").strip()
                chunk = self._sock.recv(65536)
                if not chunk:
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
        line = (json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8")
        self._sock.sendall(line)

        deadline = time.monotonic() + self.timeout
        while True:
            rem = max(0.05, deadline - time.monotonic())
            raw_line = self._read_line(timeout=rem)
            if raw_line is None:
                raise TimeoutError(f"Timed out waiting for RPC response to {method} (id={req_id})")
            if not raw_line:
                continue
            msg = json.loads(raw_line)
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
            while time.monotonic() < deadline:
                rem = max(0.005, deadline - time.monotonic())
                raw_line = self._read_line(timeout=rem)
                if raw_line is None:
                    break
                if not raw_line:
                    continue
                msg = json.loads(raw_line)
                if "id" not in msg or msg.get("id") is None:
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
    def world_get_snapshot(self, include_assets: bool = True) -> Dict[str, Any]:
        return self.call("world.get_snapshot", {"include_assets": include_assets})

    def world_query_spatial(self, x: float, z: float, radius: float = 5.0) -> Dict[str, Any]:
        return self.call("world.query_spatial", {"x": x, "z": z, "radius": radius})

    def world_emit_custom_event(self, topic: str, payload: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
        return self.call("world.emit_custom_event", {"topic": topic, "payload": payload or {}})

    def perf_get_metrics(self) -> Dict[str, Any]:
        return self.call("perf.get_metrics")

    def home_export_bundle(self, owner_name: str = "MaiBot", title: str = "Mai Valley Home") -> Dict[str, Any]:
        return self.call("home.export_bundle", {"owner_name": owner_name, "title": title})

    def home_visit_bundle(self, bundle: Dict[str, Any]) -> Dict[str, Any]:
        return self.call("home.visit_bundle", {"bundle": bundle})

    # ---- Scene & Indoor Architecture (r23 16-Window + Unlimited R8 Floor Zones) ----
    def scene_switch(self, scene_index: int) -> Dict[str, Any]:
        return self.call("scene.switch", {"scene_idx": int(scene_index)})

    def scene_set_solar_hour(self, hour: float) -> Dict[str, Any]:
        return self.call("scene.set_solar_hour", {"hour": float(hour)})

    def scene_set_environment(self, biome: Optional[str] = None, weather: Optional[str] = None) -> Dict[str, Any]:
        params: Dict[str, Any] = {}
        if biome is not None:
            params["biome"] = biome
        if weather is not None:
            params["weather"] = weather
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
    ) -> Dict[str, Any]:
        payload: Dict[str, Any] = {
            "id": block_id,
            "block_id": block_id,
            "pos": pos,
            "rot_y": rot_y,
            "variant": variant,
            "mirror_x": mirror_x,
            "record_undo": record_undo,
        }
        if ugc_seed is not None:
            payload["ugc_seed"] = int(ugc_seed)
        if ugc_params is not None:
            payload["ugc_params"] = dict(ugc_params)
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

    def asset_list_surface_planes(self, host_uid: str) -> Dict[str, Any]:
        return self.call("asset.list_surface_planes", {"host_uid": host_uid})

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
    ) -> Dict[str, Any]:
        payload: Dict[str, Any] = {
            "host_uid": host_uid,
            "block_id": block_id,
            "rot_y_rel": float(rot_y_rel),
            "variant": variant,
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
    ) -> Dict[str, Any]:
        payload: Dict[str, Any] = {
            "ugc_seed": int(ugc_seed),
            "ugc_params": ugc_params or {},
            "yaw_deg": float(yaw_deg),
        }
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
                "pos": pos,
                "rot_y": rot_y,
                "mirror_x": mirror_x,
                "record_undo": record_undo,
            },
        )

    def asset_remove(self, inst_uid: str, record_undo: bool = True) -> Dict[str, Any]:
        return self.call("asset.remove", {"inst_uid": inst_uid, "record_undo": record_undo})

    def asset_invoke_action(self, inst_uid: str, action: str = "") -> Dict[str, Any]:
        return self.call("asset.invoke_action", {"inst_uid": inst_uid, "action": action})

    def editor_undo(self) -> Dict[str, Any]:
        return self.call("editor.undo")

    def editor_redo(self) -> Dict[str, Any]:
        return self.call("editor.redo")

    def editor_set_xray(self, mode: str) -> Dict[str, Any]:
        return self.call("editor.set_xray", {"mode": mode})

    def editor_inspect_target(self, kind: str, target_id: str = "") -> Dict[str, Any]:
        return self.call("editor.inspect_target", {"kind": kind, "target_id": target_id})

    def editor_get_thumbnails_stats(self) -> Dict[str, Any]:
        return self.call("editor.get_thumbnails_stats")

    # ---- Navigation, Residents & Autonomy ----
    def nav_get_stats(self) -> Dict[str, Any]:
        return self.call("nav.get_stats")

    def nav_rebake(self) -> Dict[str, Any]:
        return self.call("nav.rebake")

    def nav_find_path(self, start: List[float], goal: List[float]) -> Dict[str, Any]:
        return self.call("nav.find_path", {"from": start, "to": goal})

    def resident_emote(
        self,
        char_id: str,
        emote: str = "sparkle",
        text: str = "",
        duration_s: float = 5.0,
    ) -> Dict[str, Any]:
        return self.call(
            "resident.emote",
            {"char_id": char_id, "emote": emote, "text": text, "duration_s": duration_s},
        )

    def resident_navigate_to(self, char_id: str, target: List[float]) -> Dict[str, Any]:
        return self.call("resident.navigate_to", {"char_id": char_id, "target": target})

    def autonomy_get_status(self) -> Dict[str, Any]:
        return self.call("autonomy.get_status")

    def autonomy_set_enabled(self, enabled: bool) -> Dict[str, Any]:
        return self.call("autonomy.set_enabled", {"enabled": bool(enabled)})

    def autonomy_list_affordances(self) -> Dict[str, Any]:
        return self.call("autonomy.list_affordances")

    def autonomy_step_now(self) -> Dict[str, Any]:
        return self.call("autonomy.step_now")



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
            "pos": [float(pos[0]), float(pos[1]), float(pos[2])],
        }
        if replace_char_id:
            params["replace_char_id"] = replace_char_id
        if seat_uid:
            params["seat_uid"] = seat_uid
        return self.call("resident.spawn", params)


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Ping a running Mai Valley v3 JSON-RPC daemon.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=19770)
    args = parser.parse_args()
    with MaiValleyClient(host=args.host, port=args.port) as client:
        print(json.dumps(client.ping(), ensure_ascii=False, indent=2))
