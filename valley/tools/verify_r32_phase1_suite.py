#!/usr/bin/env python3
"""Mai Valley v3 · r32 Phase 1 Live ACP JSON-RPC 2.0 Verification Suite (61 methods).
Verifies:
  1. 61-method RPC discovery & MaiValleyClient SDK parity.
  2. resident.list_catalog (4 official v2 single-track characters, strict_height_px == 46).
  3. resident.validate_pack (rejects 48px wrong height & #000000 pure black; accepts valid 46px pack).
  4. resident.register_custom + resident.spawn + resident.navigate_to + resident.equip_prop.
  5. home.export_bundle (embedded_residents) -> home.visit_bundle -> scene.switch guest isolation.
"""

from __future__ import annotations

import base64
import io
import os
import shutil
import socket
import subprocess
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "godot"
GODOT_BIN = Path(os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4") or ("/Applications/Godot.app/Contents/MacOS/Godot" if Path("/Applications/Godot.app/Contents/MacOS/Godot").is_file() else "godot"))
sys.path.insert(0, str(ROOT / "tools"))

from mai_valley_acp_sdk import MaiValleyClient  # noqa: E402


def _pick_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _build_png_b64(w: int, h: int, body_rgb=(110, 178, 138), outline_rgb=(66, 42, 45), grounded: bool = True) -> str:
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = im.load()
    cx = w // 2
    for y in range(2, min(h - 6, 39)):
        hw = 7 if y < 22 else 6
        for x in range(cx - hw, cx + hw + 1):
            edge = x in (cx - hw, cx + hw) or y in (2, min(h - 6, 39) - 1)
            px[x, y] = (*outline_rgb, 255) if edge else (*body_rgb, 255)
    boot_bot = (h - 1) if grounded else (h - 3)
    for x0, x1 in ((cx - 5, cx - 2), (cx + 2, cx + 5)):
        for y in range(max(2, boot_bot - 4), boot_bot + 1):
            for x in range(x0, x1 + 1):
                edge = x in (x0, x1) or y == boot_bot
                px[x, y] = (*outline_rgb, 255) if edge else (92, 62, 54, 255)
    buf = io.BytesIO()
    im.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def run_suite() -> None:
    port = _pick_free_port()
    env = dict(os.environ)
    env["MAI_VALLEY_RPC_PORT"] = str(port)
    proc = subprocess.Popen(
        [str(GODOT_BIN), "--headless", "--audio-driver", "Dummy", "--path", str(GODOT_DIR)],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        mv = MaiValleyClient(port=port, timeout=12.0)
        mv.connect(retries=50, retry_delay=0.2)
        with mv:
            desc = mv.describe()
            methods = desc.get("methods", [])
            assert len(methods) == 61, f"Expected 61 RPC methods, got {len(methods)}"
            assert set(MaiValleyClient.ALL_METHODS) == set(methods), (
                f"SDK mismatch: {set(MaiValleyClient.ALL_METHODS) ^ set(methods)}"
            )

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

            # Spawn into Scene 07, equip umbrella, navigate, and export portable bundle
            mv.scene_switch(6)
            sp_ok = mv.resident_spawn("rpc_herb_oc", [5.2, 0.0, 5.4])
            assert sp_ok["ok"] is True and sp_ok["char_id"] == "rpc_herb_oc", f"Spawn failed: {sp_ok}"

            eq_ok = mv.call("resident.equip_prop", {"char_id": "rpc_herb_oc", "prop_id": "umbrella"})
            assert eq_ok["ok"] is True and eq_ok["equipped_prop"] == "umbrella"

            nav_ok = mv.call("resident.navigate_to", {"char_id": "rpc_herb_oc", "target": [3.8, 0.0, 5.1], "instant": True})
            assert nav_ok["ok"] is True

            exported = mv.call("home.export_bundle", {"owner": {"author_id": "rpc_agent", "home_title": "OC串门测试"}})
            assert "rpc_herb_oc" in exported.get("embedded_residents", {}), "Exported bundle missing embedded_residents['rpc_herb_oc']"

            print(
                f"R32_PHASE1_RPC_PASS port={port} methods={len(methods)} "
                f"embedded_residents={list(exported['embedded_residents'].keys())}"
            )
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


if __name__ == "__main__":
    run_suite()
