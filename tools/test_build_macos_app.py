#!/usr/bin/env python3
"""Offline unit tests for `tools/build_macos_app.py`."""

from __future__ import annotations

import contextlib
import io
import os
import stat
import sys
import tempfile
import unittest
import urllib.error
import zipfile
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_macos_app as bma  # noqa: E402


class TestBuildMacOSApp(unittest.TestCase):
    @mock.patch.dict(os.environ, {}, clear=True)
    def test_local_release_template_is_arch_specific_and_refreshed(self):
        with tempfile.TemporaryDirectory() as td:
            cache = Path(td)
            local = cache / "local/4.7.2.stable/macos_arm64_release.zip"
            local.parent.mkdir(parents=True)
            for data in (b"original", b"rebuilt"):
                with zipfile.ZipFile(local, "w") as zf:
                    zf.writestr("macos_template.app/Contents/MacOS/godot_macos_release.universal", data)
                installed = bma.ensure_macos_templates("4.7.2-stable", cache, arch="arm64")
                self.assertEqual((installed / "macos.zip").read_bytes(), local.read_bytes())
            choose = bma.resolve_custom_macos_template_urls
            self.assertEqual(choose("4.7.2-stable", local_template=local, official_template_only=True), [])
            self.assertIn("/other/repo/", choose("4.7.2-stable", local_template=local,
                                                 custom_template_repo="other/repo")[0])
            with mock.patch.object(bma, "_download_custom_template_zip", side_effect=RuntimeError("remote")) as get:
                with self.assertRaisesRegex(RuntimeError, "remote"):
                    bma.ensure_macos_templates("4.7.2-stable", cache, arch="x86_64")
                self.assertTrue(get.call_args.args[0].endswith("/macos_x86_64_release.zip"))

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
            self.assertIn('exclude_filter="tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"', cfg)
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

    def test_custom_macos_template_url_resolution_and_env_priority(self) -> None:
        with mock.patch.dict(os.environ, {}, clear=False):
            for k in (
                "MAIVALLEY_CUSTOM_MACOS_TEMPLATE_URL",
                "MAIVALLEY_CUSTOM_TEMPLATE_URL",
                "MAIVALLEY_CUSTOM_TEMPLATE_REPO",
                "MAIVALLEY_OFFICIAL_TEMPLATE_ONLY",
            ):
                os.environ.pop(k, None)

            self.assertEqual(
                bma.resolve_custom_macos_template_urls("4.7.2-stable", arch="arm64"),
                [
                    "https://github.com/Majowaveon/MaiValley/releases/download/godot-templates-4.7.2-stable/macos_arm64_release.zip",
                    "https://github.com/Majowaveon/MaiValley/releases/download/godot-templates-4.7.2-stable/macos.zip",
                ],
            )
            self.assertEqual(
                bma.resolve_custom_macos_template_urls("4.7.2-stable", arch="x86_64", custom_template_repo="acme/repo"),
                [
                    "https://github.com/acme/repo/releases/download/godot-templates-4.7.2-stable/macos_x86_64_release.zip",
                    "https://github.com/acme/repo/releases/download/godot-templates-4.7.2-stable/macos.zip",
                ],
            )
            self.assertEqual(
                bma.resolve_custom_macos_template_urls("4.7.2-stable", arch="arm64", official_template_only=True),
                [],
            )
            os.environ["MAIVALLEY_CUSTOM_TEMPLATE_URL"] = "https://cdn.example/common-macos.zip"
            self.assertEqual(
                bma.resolve_custom_macos_template_urls("4.7.2-stable", arch="arm64"),
                ["https://cdn.example/common-macos.zip"],
            )
            os.environ["MAIVALLEY_CUSTOM_MACOS_TEMPLATE_URL"] = "https://cdn.example/macos-specific.zip"
            self.assertEqual(
                bma.resolve_custom_macos_template_urls("4.7.2-stable", arch="arm64"),
                ["https://cdn.example/macos-specific.zip"],
            )
            self.assertEqual(
                bma.resolve_custom_macos_template_urls(
                    "4.7.2-stable",
                    arch="arm64",
                    custom_template_url="https://cdn.example/cli-macos.zip",
                ),
                ["https://cdn.example/cli-macos.zip"],
            )

    def test_custom_macos_template_priority_and_404_fallback_offline(self) -> None:
        def make_zip(payload: bytes) -> bytes:
            buf = io.BytesIO()
            with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
                zf.writestr("macos_template.app/Contents/MacOS/godot_macos_release", payload)
            return buf.getvalue()

        class FakeResp(io.BytesIO):
            def __init__(self, data: bytes, status: int = 200) -> None:
                super().__init__(data)
                self.status = status

            def __enter__(self) -> "FakeResp":
                return self

            def __exit__(self, exc_type, exc, tb) -> None:
                self.close()

        custom_arm64_zip = make_zip(b"CUSTOM_SLIM_ARM64")
        custom_uni_zip = make_zip(b"CUSTOM_SLIM_MACOS_ZIP")
        official_zip = make_zip(b"OFFICIAL_UNIVERSAL_MACOS")

        with tempfile.TemporaryDirectory(prefix="mv_macos_tpl_") as td:
            cache_dir = Path(td) / "cache"
            official_dir = cache_dir / "templates" / "4.7.2.stable"
            official_dir.mkdir(parents=True)
            (official_dir / "version.txt").write_text("4.7.2.stable\n", encoding="utf-8")
            (official_dir / "macos.zip").write_bytes(official_zip)

            # 1) First candidate (macos_arm64_release.zip) succeeds -> preferred over official!
            seen_urls = []

            def urlopen_arm64_ok(req, timeout=None):
                seen_urls.append((req.full_url, timeout))
                if req.full_url.endswith("/macos_arm64_release.zip"):
                    return FakeResp(custom_arm64_zip, status=200)
                raise urllib.error.HTTPError(req.full_url, 404, "Not Found", hdrs=None, fp=None)

            with mock.patch.object(bma, "_native_godot_template_dirs", return_value=[]):
                tpl_dir = bma.ensure_macos_templates(
                    "4.7.2-stable",
                    cache_dir,
                    arch="arm64",
                    custom_template_repo="Majowaveon/MaiValley",
                    urlopen_fn=urlopen_arm64_ok,
                )
            self.assertEqual(len(seen_urls), 1)
            self.assertTrue(seen_urls[0][0].endswith("/macos_arm64_release.zip"))
            self.assertLessEqual(seen_urls[0][1], bma.CUSTOM_TEMPLATE_PROBE_TIMEOUT_S)
            self.assertNotEqual(tpl_dir, official_dir)
            self.assertEqual((tpl_dir / "macos.zip").read_bytes(), custom_arm64_zip)

            # 2) First candidate 404 -> seamlessly tries second candidate (macos.zip) in same release!
            seen_second = []

            def urlopen_second_ok(req, timeout=None):
                seen_second.append(req.full_url)
                if req.full_url.endswith("/macos.zip"):
                    return FakeResp(custom_uni_zip, status=200)
                raise urllib.error.HTTPError(req.full_url, 404, "Not Found", hdrs=None, fp=None)

            with mock.patch.object(bma, "_native_godot_template_dirs", return_value=[]):
                tpl_dir_2 = bma.ensure_macos_templates(
                    "4.7.2-stable",
                    cache_dir,
                    arch="x86_64",
                    custom_template_repo="Majowaveon/MaiValley",
                    urlopen_fn=urlopen_second_ok,
                )
            self.assertEqual(len(seen_second), 2)
            self.assertTrue(seen_second[0].endswith("/macos_x86_64_release.zip"))
            self.assertTrue(seen_second[1].endswith("/macos.zip"))
            self.assertEqual((tpl_dir_2 / "macos.zip").read_bytes(), custom_uni_zip)

            # 3) All custom candidates 404 -> prints exact fallback line & returns official 4.7.2 dir!
            def urlopen_all_404(req, timeout=None):
                raise urllib.error.HTTPError(req.full_url, 404, "Not Found", hdrs=None, fp=None)

            buf = io.StringIO()
            with mock.patch.object(bma, "_native_godot_template_dirs", return_value=[]):
                with contextlib.redirect_stdout(buf):
                    fallback_dir = bma.ensure_macos_templates(
                        "4.7.2-stable",
                        cache_dir,
                        arch="arm64",
                        custom_template_repo="other/nonexistent",
                        urlopen_fn=urlopen_all_404,
                    )
            self.assertEqual(fallback_dir, official_dir)
            self.assertEqual((fallback_dir / "macos.zip").read_bytes(), official_zip)
            self.assertIn("[Template] Custom template unavailable (", buf.getvalue())
            self.assertIn("falling back to official Godot 4.7.2-stable template", buf.getvalue())

            # 4) --official-template-only skips probing custom URLs entirely.
            with mock.patch.object(bma, "_native_godot_template_dirs", return_value=[]):
                official_only = bma.ensure_macos_templates(
                    "4.7.2-stable",
                    cache_dir,
                    arch="arm64",
                    custom_template_url="https://cdn.example/unused.zip",
                    official_template_only=True,
                    urlopen_fn=lambda *a, **kw: (_ for _ in ()).throw(AssertionError("must not probe custom")),
                )
            self.assertEqual(official_only, official_dir)

    def test_thin_app_bundle_already_single_arch_skips_gracefully(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            app = Path(td) / "MaiValley.app"
            exe = app / "Contents" / "MacOS" / "MaiValley"
            exe.parent.mkdir(parents=True)
            exe.write_bytes(b"THIN_ARM64_BINARY")

            def fake_run(cmd, **kwargs):
                if "-thin" in cmd:
                    return SimpleNamespace(
                        returncode=1,
                        stdout="",
                        stderr="fatal error: lipo: input file must be a fat file when the -thin option is specified",
                    )
                if "-archs" in cmd:
                    return SimpleNamespace(returncode=0, stdout="arm64\n", stderr="")
                raise AssertionError(f"unexpected cmd: {cmd}")

            summary = bma.thin_app_bundle(app, "arm64", run_cmd=fake_run)
            self.assertTrue(summary["lipo_skipped"])
            self.assertEqual(exe.read_bytes(), b"THIN_ARM64_BINARY")

    def test_configure_macos_allocator_plist_injects_and_preserves_ls_environment(self) -> None:
        import plistlib

        with tempfile.TemporaryDirectory() as td:
            app = Path(td) / "MaiValley.app"
            plist_path = app / "Contents" / "Info.plist"
            plist_path.parent.mkdir(parents=True)
            with plist_path.open("wb") as f:
                plistlib.dump(
                    {
                        "CFBundleIdentifier": "com.maivalley.game",
                        "LSEnvironment": {"EXISTING_KEY": "keep"},
                    },
                    f,
                )
            self.assertTrue(bma.configure_macos_allocator_plist(app))
            with plist_path.open("rb") as f:
                updated = plistlib.load(f)
            self.assertEqual(updated["CFBundleIdentifier"], "com.maivalley.game")
            self.assertEqual(updated["LSEnvironment"]["EXISTING_KEY"], "keep")
            self.assertEqual(updated["LSEnvironment"]["MallocNanoZone"], "1")
            self.assertEqual(updated["LSEnvironment"]["MallocSpaceEfficient"], "1")

            # Missing Info.plist returns False gracefully.
            self.assertFalse(bma.configure_macos_allocator_plist(Path(td) / "Missing.app"))


if __name__ == "__main__":
    unittest.main()
