#!/usr/bin/env python3
"""Unit tests for tools/verify_qa_visual.py (zero-GUI deterministic tests)."""

from __future__ import annotations

import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify_qa_visual as qa  # noqa: E402


def _make_png_bytes(width: int, height: int, rgba_rows: list[bytes]) -> bytes:
    """Write a valid 8-bit RGBA PNG using Python stdlib only."""
    def _chunk(ctype: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

    raw = b"".join(b"\x00" + row for row in rgba_rows)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _chunk(b"IHDR", ihdr)
        + _chunk(b"IDAT", zlib.compress(raw, level=6))
        + _chunk(b"IEND", b"")
    )


def _write_textured_png(
    path: Path,
    *,
    width: int = 16,
    height: int = 16,
    low_rgb: tuple[int, int, int] = (90, 120, 100),
    high_rgb: tuple[int, int, int] = (150, 180, 140),
    override_pixels: dict[tuple[int, int], tuple[int, int, int, int]] | None = None,
) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    overrides = override_pixels or {}
    rows: list[bytes] = []
    for y in range(height):
        buf = bytearray()
        for x in range(width):
            if (x, y) in overrides:
                r, g, b, a = overrides[(x, y)]
            else:
                r, g, b = low_rgb if (x + y) % 2 == 0 else high_rgb
                a = 255
            buf.extend((r, g, b, a))
        rows.append(bytes(buf))
    path.write_bytes(_make_png_bytes(width, height, rows))


def _write_solid_png(path: Path, rgb: tuple[int, int, int], width: int = 16, height: int = 16) -> None:
    _write_textured_png(path, width=width, height=height, low_rgb=rgb, high_rgb=rgb)


class VerifyQaVisualTests(unittest.TestCase):
    def test_pass_noon_and_night_reports_json_and_html(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            # Noon: |dLuma| = 2.0 <= 3.0
            _write_textured_png(root / "forward_plus" / "noon.png", low_rgb=(100, 100, 100), high_rgb=(160, 160, 160))
            _write_textured_png(root / "gl_compatibility" / "noon.png", low_rgb=(102, 102, 102), high_rgb=(162, 162, 162))
            # Night: |dLuma| = 5.0 <= 6.0 (passes night threshold even though > 3.0)
            _write_textured_png(root / "forward_plus" / "night.png", low_rgb=(20, 24, 34), high_rgb=(50, 56, 72))
            _write_textured_png(root / "gl_compatibility" / "night.png", low_rgb=(25, 29, 39), high_rgb=(55, 61, 77))
            # Clean logs
            (root / "forward_plus" / "noon.log").write_text("QA_DONE:ok shots=1\n", encoding="utf-8")
            (root / "gl_compatibility" / "noon.log").write_text("QA_DONE:ok shots=1\n", encoding="utf-8")

            report = qa.analyze_directory(root, ["noon", "night"])
            self.assertTrue(report["passed"], report["failures"])
            self.assertEqual(report["failures"], [])
            noon_entry = report["scenes"][0]
            night_entry = report["scenes"][1]
            self.assertAlmostEqual(noon_entry["delta_luma"], 2.0, places=2)
            self.assertAlmostEqual(night_entry["delta_luma"], 5.0, places=2)

            with patch.object(qa, "_PILImage", None), patch.object(qa, "_PILImageDraw", None):
                artifacts = qa.write_reports(report, root, write_gallery=True)

            json_path = Path(artifacts["json"])
            html_path = Path(artifacts["html"])
            self.assertTrue(json_path.is_file())
            self.assertTrue(html_path.is_file())
            self.assertIsNone(artifacts["contact_sheet"])

            parsed = json.loads(json_path.read_text(encoding="utf-8"))
            self.assertTrue(parsed["passed"])
            self.assertEqual(parsed["artifacts"]["contact_sheet_mode"], "html_fallback")

            html_text = html_path.read_text(encoding="utf-8")
            self.assertIn("forward_plus/noon.png", html_text)
            self.assertIn("gl_compatibility/noon.png", html_text)
            self.assertIn("forward_plus/night.png", html_text)
            self.assertIn("PASS", html_text)

    def test_pure_black_pixel_fails(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _write_textured_png(
                root / "forward_plus" / "noon.png",
                override_pixels={(3, 4): (0, 0, 0, 255)},
            )
            _write_textured_png(root / "gl_compatibility" / "noon.png")
            report = qa.analyze_directory(root, ["noon"])
            self.assertFalse(report["passed"])
            self.assertTrue(any("pure_black_px=1" in f for f in report["failures"]), report["failures"])

    def test_transparent_pure_black_pixel_is_ignored(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _write_textured_png(
                root / "forward_plus" / "noon.png",
                override_pixels={(3, 4): (0, 0, 0, 0)},
            )
            _write_textured_png(root / "gl_compatibility" / "noon.png")
            report = qa.analyze_directory(root, ["noon"])
            self.assertTrue(report["passed"], report["failures"])

    def test_blank_and_flat_frames_fail(self) -> None:
        for label, rgb in [
            ("solid_dark", (2, 2, 2)),
            ("solid_mid_gray", (128, 128, 128)),
            ("solid_near_white", (245, 245, 245)),
        ]:
            with self.subTest(label=label), tempfile.TemporaryDirectory() as td:
                root = Path(td)
                _write_solid_png(root / "forward_plus" / "noon.png", rgb)
                _write_solid_png(root / "gl_compatibility" / "noon.png", rgb)
                report = qa.analyze_directory(root, ["noon"])
                self.assertFalse(report["passed"])
                self.assertTrue(any("blank/flat" in f for f in report["failures"]), report["failures"])

    def test_delta_luma_thresholds(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            # Noon: |dLuma| = 4.0 > 3.0 -> fail
            _write_textured_png(root / "forward_plus" / "noon.png", low_rgb=(100, 100, 100), high_rgb=(140, 140, 140))
            _write_textured_png(root / "gl_compatibility" / "noon.png", low_rgb=(104, 104, 104), high_rgb=(144, 144, 144))
            # Night: |dLuma| = 7.0 > 6.0 -> fail
            _write_textured_png(root / "forward_plus" / "night.png", low_rgb=(30, 30, 30), high_rgb=(60, 60, 60))
            _write_textured_png(root / "gl_compatibility" / "night.png", low_rgb=(37, 37, 37), high_rgb=(67, 67, 67))
            report = qa.analyze_directory(root, ["noon", "night"])
            self.assertFalse(report["passed"])
            self.assertTrue(any("[noon] |dLuma|=4.00 exceeds threshold 3.00" in f for f in report["failures"]), report["failures"])
            self.assertTrue(any("[night] |dLuma|=7.00 exceeds threshold 6.00" in f for f in report["failures"]), report["failures"])

    def test_clip250_threshold_fails_when_exceeded(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            # 16x16 = 256 px -> 2 clipped pixels = 0.78125% > 0.5%
            _write_textured_png(
                root / "forward_plus" / "noon.png",
                override_pixels={(0, 0): (250, 251, 252, 255), (1, 0): (255, 255, 255, 255)},
            )
            _write_textured_png(root / "gl_compatibility" / "noon.png")
            report = qa.analyze_directory(root, ["noon"], max_clip250_pct=0.5)
            self.assertFalse(report["passed"])
            self.assertTrue(any("clip250=" in f and "exceeds 0.500%" in f for f in report["failures"]), report["failures"])

    def test_script_and_parse_errors_in_logs_fail(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _write_textured_png(root / "forward_plus" / "noon.png")
            _write_textured_png(root / "gl_compatibility" / "noon.png")
            (root / "forward_plus" / "noon.log").write_text(
                "Boot ok\nSCRIPT ERROR: Invalid access to property\n",
                encoding="utf-8",
            )
            (root / "gl_compatibility" / "noon.log").write_text(
                "PARSE ERROR: Unexpected identifier\n",
                encoding="utf-8",
            )
            report = qa.analyze_directory(root, ["noon"])
            self.assertFalse(report["passed"])
            self.assertTrue(any("forward_plus log has 1 SCRIPT ERROR" in f for f in report["failures"]), report["failures"])
            self.assertTrue(any("gl_compatibility log has 1 PARSE ERROR" in f for f in report["failures"]), report["failures"])

    def test_missing_image_and_resolution_mismatch_fail(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _write_textured_png(root / "forward_plus" / "noon.png", width=16, height=16)
            report_missing = qa.analyze_directory(root, ["noon"])
            self.assertFalse(report_missing["passed"])
            self.assertTrue(any("Missing screenshot" in f for f in report_missing["failures"]))

            _write_textured_png(root / "gl_compatibility" / "noon.png", width=20, height=16)
            report_mismatch = qa.analyze_directory(root, ["noon"])
            self.assertFalse(report_mismatch["passed"])
            self.assertTrue(any("Resolution mismatch" in f for f in report_mismatch["failures"]))

    def test_nonzero_exit_code_fails(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _write_textured_png(root / "forward_plus" / "noon.png")
            _write_textured_png(root / "gl_compatibility" / "noon.png")
            report = qa.analyze_directory(root, ["noon"], exit_codes={"forward_plus:noon": 124, "gl_compatibility:noon": 0})
            self.assertFalse(report["passed"])
            self.assertTrue(any("rc=124" in f for f in report["failures"]))

    def test_cli_dry_run_and_analyze_dir(self) -> None:
        rc = qa.main(["--dry-run", "--scenes", "noon,night", "--resolution", "1320x828", "--json-only"])
        self.assertEqual(rc, 0)

        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _write_textured_png(root / "forward_plus" / "noon.png")
            _write_textured_png(root / "gl_compatibility" / "noon.png")
            rc_ok = qa.main(["--analyze-dir", str(root), "--scenes", "noon"])
            self.assertEqual(rc_ok, 0)
            self.assertTrue((root / "qa_report.json").is_file())
            self.assertTrue((root / "qa_report.html").is_file())

            _write_textured_png(root / "gl_compatibility" / "noon.png", override_pixels={(0, 0): (0, 0, 0, 255)})
            rc_fail = qa.main(["--analyze-dir", str(root), "--scenes", "noon"])
            self.assertEqual(rc_fail, 1)

    def test_build_command_never_uses_headless(self) -> None:
        cmd = qa.build_godot_command(
            godot_bin="/usr/bin/godot",
            godot_project_dir=Path("/repo/godot"),
            renderer="forward_plus",
            scene="noon",
            utc_sec=1798257600,
            seed=20261223,
            resolution="1320x828",
            out_dir=Path("/tmp/qa/forward_plus"),
        )
        self.assertNotIn("--headless", cmd)
        self.assertIn("--windowed", cmd)
        self.assertIn("--rendering-method", cmd)
        self.assertIn("forward_plus", cmd)
        self.assertIn("--volatile-world", cmd)
        self.assertIn("--isle-skip-onboarding", cmd)
        self.assertIn("--no-resident-gateway", cmd)
        self.assertIn("--harbor-offline", cmd)
        self.assertIn("--isle-seed=20261223", cmd)
        self.assertIn("--isle-sim-utc=1798257600", cmd)


if __name__ == "__main__":
    unittest.main()
