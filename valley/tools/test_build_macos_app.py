#!/usr/bin/env python3
"""Offline unit tests for `valley/tools/build_macos_app.py`."""

from __future__ import annotations

import contextlib
import io
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_macos_app as bma  # noqa: E402


class TestBuildMacOSApp(unittest.TestCase):
    def test_export_presets_cfg_contains_mid_fstep_and_exclude_tools(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            app_path = root / "MaiValley.app"
            tpl_zip = root / "macos.zip"
            cfg = bma._build_macos_export_presets_cfg(
                app_path,
                tpl_zip,
                bundle_id="com.maivalley.game",
                short_version="33.0",
                app_version="r33.0-nintendo",
            )
            self.assertIn('platform="macOS"', cfg)
            self.assertIn('include_filter="*.mid,*.fstep"', cfg)
            self.assertIn('exclude_filter="tools/*"', cfg)
            self.assertIn('binary_format/architecture="universal"', cfg)
            self.assertIn(f'export_path="{bma._cfg_escape(str(app_path.resolve()))}"', cfg)
            self.assertIn(f'custom_template/release="{bma._cfg_escape(str(tpl_zip.resolve()))}"', cfg)
            self.assertIn(f'custom_template/debug="{bma._cfg_escape(str(tpl_zip.resolve()))}"', cfg)
            self.assertIn('application/bundle_identifier="com.maivalley.game"', cfg)

    def test_temporary_export_presets_deletes_new_file_on_success_and_error(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            proj = Path(td)
            presets_path = proj / "export_presets.cfg"
            self.assertFalse(presets_path.exists())

            with bma.temporary_export_presets(proj, 'include_filter="*.mid,*.fstep"\n') as p:
                self.assertEqual(p, presets_path)
                self.assertTrue(presets_path.is_file())
                self.assertIn("*.mid,*.fstep", presets_path.read_text(encoding="utf-8"))
            self.assertFalse(presets_path.exists())

            with self.assertRaises(RuntimeError):
                with bma.temporary_export_presets(proj, "temp-content"):
                    self.assertTrue(presets_path.is_file())
                    raise RuntimeError("simulated export failure")
            self.assertFalse(presets_path.exists())

    def test_temporary_export_presets_restores_existing_file_on_error(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            proj = Path(td)
            presets_path = proj / "export_presets.cfg"
            original = b"[preset.0]\nname=\"Original\"\n"
            presets_path.write_bytes(original)

            with self.assertRaises(RuntimeError):
                with bma.temporary_export_presets(proj, "[preset.0]\nname=\"Temporary\"\n"):
                    self.assertIn("Temporary", presets_path.read_text(encoding="utf-8"))
                    raise RuntimeError("boom")

            self.assertTrue(presets_path.is_file())
            self.assertEqual(presets_path.read_bytes(), original)

    def test_build_lipo_thin_cmd_arm64_x86_64_and_universal_skip(self) -> None:
        src = Path("/tmp/MaiValley.app/Contents/MacOS/MaiValley")
        dst = Path("/tmp/MaiValley.app/Contents/MacOS/.MaiValley.thin.tmp")

        cmd_arm64 = bma.build_lipo_thin_cmd(src, "arm64", dst)
        self.assertEqual(cmd_arm64, ["lipo", "-thin", "arm64", str(src), "-output", str(dst)])

        cmd_x86 = bma.build_lipo_thin_cmd(src, "x86_64", dst)
        self.assertEqual(cmd_x86, ["lipo", "-thin", "x86_64", str(src), "-output", str(dst)])

        cmd_uni = bma.build_lipo_thin_cmd(src, "universal", dst)
        self.assertIsNone(cmd_uni)

        with self.assertRaises(ValueError):
            bma.build_lipo_thin_cmd(src, "ppc64", dst)

    def test_thin_app_bundle_arm64_replaces_binary_and_reports_savings(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            app = Path(td) / "MaiValley.app"
            exe = app / "Contents" / "MacOS" / "MaiValley"
            res_pck = app / "Contents" / "Resources" / "MaiValley.pck"
            exe.parent.mkdir(parents=True)
            res_pck.parent.mkdir(parents=True)

            exe.write_bytes(b"U" * 1600)
            exe.chmod(0o755)
            res_pck.write_bytes(b"P" * 400)

            recorded_cmds = []

            def fake_run(cmd, **kwargs):
                recorded_cmds.append(cmd)
                out_idx = cmd.index("-output") + 1
                Path(cmd[out_idx]).write_bytes(b"A" * 780)
                return SimpleNamespace(returncode=0, stdout="", stderr="")

            summary = bma.thin_app_bundle(app, "arm64", run_cmd=fake_run)
            self.assertEqual(len(recorded_cmds), 1)
            self.assertEqual(recorded_cmds[0][:3], ["lipo", "-thin", "arm64"])
            self.assertFalse(summary["lipo_skipped"])
            self.assertEqual(summary["exec_bytes_before"], 1600)
            self.assertEqual(summary["exec_bytes_after"], 780)
            self.assertEqual(summary["app_bytes_before"], 2000)
            self.assertEqual(summary["app_bytes_after"], 1180)
            self.assertEqual(exe.read_bytes(), b"A" * 780)
            self.assertTrue(bool(exe.stat().st_mode & stat.S_IXUSR))
            # No leftover temp files in Contents/MacOS
            self.assertEqual([p.name for p in exe.parent.iterdir()], ["MaiValley"])

            rendered = bma.format_size_summary(summary)
            self.assertIn("arm64", rendered)
            self.assertIn("lipo -thin", rendered)

    def test_thin_app_bundle_universal_skips_lipo(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            app = Path(td) / "MaiValley.app"
            exe = app / "Contents" / "MacOS" / "MaiValley"
            exe.parent.mkdir(parents=True)
            exe.write_bytes(b"U" * 1600)

            def fail_if_called(*args, **kwargs):
                raise AssertionError("lipo must not be invoked for universal arch")

            summary = bma.thin_app_bundle(app, "universal", run_cmd=fail_if_called)
            self.assertTrue(summary["lipo_skipped"])
            self.assertEqual(summary["exec_bytes_before"], 1600)
            self.assertEqual(summary["exec_bytes_after"], 1600)
            self.assertEqual(exe.read_bytes(), b"U" * 1600)

    def test_dry_run_does_not_touch_repo_or_out_dir(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            out_dir = root / "macos-dist"
            cache_dir = root / "cache"
            presets_path = bma.GODOT_PROJECT / "export_presets.cfg"
            existed_before = presets_path.exists()

            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                rc = bma.main(
                    [
                        "--arch",
                        "arm64",
                        "--out-dir",
                        str(out_dir),
                        "--cache-dir",
                        str(cache_dir),
                        "--dry-run",
                    ]
                )
            output = buf.getvalue()
            self.assertEqual(rc, 0)
            self.assertIn("DRY RUN", output)
            self.assertIn("*.mid,*.fstep", output)
            self.assertIn("tools/*", output)
            self.assertIn("lipo -thin arm64", output)
            self.assertFalse(out_dir.exists())
            self.assertFalse(cache_dir.exists())
            self.assertEqual(presets_path.exists(), existed_before)

    def test_dry_run_universal_and_no_zip(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out_dir = Path(td) / "out"
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                rc = bma.main(["--arch", "universal", "--out-dir", str(out_dir), "--no-zip", "--dry-run"])
            output = buf.getvalue()
            self.assertEqual(rc, 0)
            self.assertIn("skipped for universal", output)
            self.assertIn("disabled by --no-zip", output)

    def test_safety_validations(self) -> None:
        with self.assertRaises(ValueError):
            bma.validate_arch("invalid")
        with self.assertRaises(ValueError):
            bma.validate_app_name("../evil")
        with self.assertRaises(ValueError):
            bma.validate_app_name("a/b")
        with self.assertRaises(ValueError):
            bma.validate_out_dir(bma.REPO_ROOT)
        with self.assertRaises(ValueError):
            bma.validate_out_dir(bma.GODOT_PROJECT)
        with self.assertRaises(ValueError):
            bma.validate_out_dir(Path("/"))

        self.assertEqual(bma._template_version_dir("4.7.2-stable"), "4.7.2.stable")


if __name__ == "__main__":
    unittest.main()
