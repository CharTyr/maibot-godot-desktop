#!/usr/bin/env python3
"""Unit tests for MaiValley custom Godot templates, desktop release builder & GitHub workflows."""

from __future__ import annotations

import ast
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from typing import Any, Dict, List, Tuple

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parent
CUSTOM_PY_PATH = TOOLS_DIR / "godot_templates" / "custom.py"
CUSTOM_README_PATH = TOOLS_DIR / "godot_templates" / "README.md"
BUILD_TEMPLATES_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "build-custom-godot-templates.yml"
RELEASE_DESKTOP_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "release-desktop.yml"

if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_desktop_release as bdr  # noqa: E402


def _load_yaml_document(path: Path) -> Dict[str, Any]:
    """Parses a YAML file using PyYAML if available, else Ruby stdlib YAML (macOS/Linux)."""
    raw = path.read_text(encoding="utf-8")
    try:
        import yaml  # type: ignore

        loaded = yaml.safe_load(raw)
        assert isinstance(loaded, dict), f"Expected YAML mapping in {path}"
        return loaded
    except ImportError:
        pass

    ruby = shutil.which("ruby")
    if ruby:
        proc = subprocess.run(
            [
                ruby,
                "-ryaml",
                "-rjson",
                "-e",
                "doc = YAML.load(STDIN.read); puts JSON.generate(doc)",
            ],
            input=raw,
            capture_output=True,
            text=True,
            timeout=15,
        )
        if proc.returncode != 0:
            raise AssertionError(f"YAML syntax error in {path}:\n{proc.stderr}")
        loaded = json.loads(proc.stdout)
        assert isinstance(loaded, dict), f"Expected YAML mapping in {path}"
        return loaded

    raise RuntimeError("Neither PyYAML nor ruby is available to parse YAML")


class TestCustomGodotTemplateConfig(unittest.TestCase):
    def test_custom_py_ast_parse_and_required_vs_stripped_flags(self) -> None:
        self.assertTrue(CUSTOM_PY_PATH.is_file(), f"Missing {CUSTOM_PY_PATH}")
        self.assertTrue(CUSTOM_README_PATH.is_file(), f"Missing {CUSTOM_README_PATH}")

        src = CUSTOM_PY_PATH.read_text(encoding="utf-8")
        tree = ast.parse(src, filename=str(CUSTOM_PY_PATH))
        self.assertIsInstance(tree, ast.Module)

        ns: Dict[str, Any] = {}
        exec(compile(tree, str(CUSTOM_PY_PATH), "exec"), {"__builtins__": {}}, ns)

        # Must-keep runtime dependencies
        must_keep = {
            "disable_3d": "no",
            "module_godot_physics_3d_enabled": "yes",
            "module_gdscript_enabled": "yes",
            "module_freetype_enabled": "yes",
            "module_text_server_adv_enabled": "yes",
            "module_mbedtls_enabled": "yes",
            "module_websocket_enabled": "yes",
            "module_ogg_enabled": "yes",
            "module_vorbis_enabled": "yes",
            "module_webp_enabled": "yes",
        }
        for key, expected in must_keep.items():
            self.assertEqual(ns.get(key), expected, f"Required option {key} must be {expected!r}")

        # Safely stripped 0-reference modules
        must_disable = [
            "deprecated",
            "module_regex_enabled",
            "module_jsonrpc_enabled",
            "module_text_server_fb_enabled",
            "module_openxr_enabled",
            "module_webxr_enabled",
            "module_mobile_vr_enabled",
            "module_navigation_2d_enabled",
            "module_navigation_3d_enabled",
            "module_csg_enabled",
            "module_gridmap_enabled",
            "module_godot_physics_2d_enabled",
            "module_jolt_physics_enabled",
            "module_enet_enabled",
            "module_multiplayer_enabled",
            "module_webrtc_enabled",
            "module_upnp_enabled",
            "module_theora_enabled",
            "module_mp3_enabled",
            "module_camera_enabled",
            "module_noise_enabled",
            "module_gltf_enabled",
            "module_zip_enabled",
            "module_msdfgen_enabled",
            "module_hdr_enabled",
            "module_dds_enabled",
            "module_ktx_enabled",
            "module_tga_enabled",
            "module_bmp_enabled",
            "module_tinyexr_enabled",
            "module_jpg_enabled",
            "module_svg_enabled",
            "module_basis_universal_enabled",
            "module_bcdec_enabled",
            "module_betsy_enabled",
            "module_cvtt_enabled",
            "module_etcpak_enabled",
            "module_vhacd_enabled",
            "module_xatlas_unwrap_enabled",
            "module_meshoptimizer_enabled",
            "module_lightmapper_rd_enabled",
            "module_raycast_enabled",
        ]
        for key in must_disable:
            self.assertEqual(ns.get(key), "no", f"Stripped module {key} must be 'no'")

        # General size optimization flags; `lto` stays workflow-controlled per platform.
        # Runtime GDScript migrated off Image.create()/Color8() and RegEx.
        self.assertEqual(ns.get("optimize"), "size")
        self.assertEqual(ns.get("deprecated"), "no")
        self.assertEqual(ns.get("minizip"), "no")
        self.assertEqual(ns.get("debug_symbols"), "no")
        self.assertNotIn("lto", ns, "lto should be passed per-platform in CI workflow, not hardcoded in custom.py")


class TestTemplateResolutionAndFallback(unittest.TestCase):
    def test_custom_github_release_preferred_and_official_fallback(self) -> None:
        calls: List[str] = []

        def fake_prober_hit(url: str) -> Tuple[bool, int, str]:
            calls.append(url)
            if "/releases/download/godot-templates-4.7.2-stable/" in url:
                return True, 18_500_000, url
            return False, 0, url

        for plat, expected_asset in (
            ("web", "web_nothreads_release.zip"),
            ("macos_arm64", "macos_arm64_release.zip"),
            ("macos_x86_64", "macos_x86_64_release.zip"),
            ("windows_x86_64", "windows_release_x86_64.exe"),
        ):
            res = bdr.resolve_template(
                plat,
                "4.7.2-stable",
                repo="Majowaveon/MaiValley",
                url_prober=fake_prober_hit,
            )
            self.assertEqual(res["source"], "custom_github_release")
            self.assertTrue(res["is_custom"])
            self.assertFalse(res["fallback"])
            self.assertEqual(
                res["url"],
                f"https://github.com/Majowaveon/MaiValley/releases/download/godot-templates-4.7.2-stable/{expected_asset}",
            )

        # Fallback when custom templates release does not exist (404)
        def fake_prober_miss(url: str) -> Tuple[bool, int, str]:
            return False, 0, url

        fb = bdr.resolve_template(
            "windows_x86_64",
            "4.7.2-stable",
            repo="Majowaveon/MaiValley",
            url_prober=fake_prober_miss,
        )
        self.assertEqual(fb["source"], "official_tpz")
        self.assertFalse(fb["is_custom"])
        self.assertTrue(fb["fallback"])
        self.assertEqual(
            fb["url"],
            "https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz",
        )
        self.assertEqual(fb["tpz_member"], "templates/windows_release_x86_64.exe")

    def test_custom_url_override_and_env_fallback(self) -> None:
        override = "https://example.invalid/custom/windows_release_x86_64.exe"
        res_ok = bdr.resolve_template(
            "windows_x86_64",
            "4.7.2-stable",
            custom_template_url=override,
            url_prober=lambda u: (u == override, 12345, u),
        )
        self.assertEqual(res_ok["source"], "custom_override")
        self.assertTrue(res_ok["is_custom"])
        self.assertEqual(res_ok["url"], override)

        # Unreachable override gracefully falls through to GitHub Release, then official TPZ
        res_fallthrough = bdr.resolve_template(
            "windows_x86_64",
            "4.7.2-stable",
            custom_template_url=override,
            url_prober=lambda u: (False, 0, u),
        )
        self.assertEqual(res_fallthrough["source"], "official_tpz")
        self.assertTrue(res_fallthrough["fallback"])

        # official_only skips probing completely
        probed: List[str] = []
        res_off = bdr.resolve_template(
            "web",
            "4.7.2-stable",
            custom_template_url=override,
            official_only=True,
            url_prober=lambda u: (probed.append(u) or True, 1, u),
        )
        self.assertEqual(probed, [])
        self.assertEqual(res_off["source"], "official_tpz")
        self.assertFalse(res_off["fallback"])

    def test_prepare_macos_custom_template_merge_and_fallback(self) -> None:
        with tempfile.TemporaryDirectory(prefix="mv_macos_tpl_test_") as td:
            root = Path(td)
            cache_dir = root / "cache"

            def _make_tpl_zip(dest: Path, payload: bytes) -> Path:
                dest.parent.mkdir(parents=True, exist_ok=True)
                with zipfile.ZipFile(dest, "w") as zf:
                    zf.writestr("macos_template.app/Contents/Info.plist", "<plist/>")
                    zf.writestr("macos_template.app/Contents/MacOS/godot_macos_release.universal", payload)
                return dest

            def fake_dl(url: str, dst: Path) -> Path:
                if "arm64" in url:
                    return _make_tpl_zip(dst, b"ARM64_SLICE")
                return _make_tpl_zip(dst, b"X86_64_SLICE")

            def fake_lipo(cmd: List[str], **_kwargs: Any) -> subprocess.CompletedProcess[str]:
                out_idx = cmd.index("-output") + 1
                Path(cmd[out_idx]).write_bytes(b"FAT_ARM64_X86_64")
                return subprocess.CompletedProcess(cmd, 0, "", "")

            res = bdr.prepare_macos_custom_template_cache(
                cache_dir,
                "4.7.2-stable",
                repo="Majowaveon/MaiValley",
                url_prober=lambda u: (True, 1000, u),
                downloader=fake_dl,
                run_cmd=fake_lipo,
            )
            self.assertTrue(res["is_custom"])
            macos_zip = Path(res["macos_zip"])
            self.assertTrue(macos_zip.is_file())
            self.assertEqual((macos_zip.parent / "version.txt").read_text(encoding="utf-8").strip(), "4.7.2.stable")
            with zipfile.ZipFile(macos_zip) as zf:
                self.assertEqual(
                    zf.read("macos_template.app/Contents/MacOS/godot_macos_release.universal"),
                    b"FAT_ARM64_X86_64",
                )

            # Fallback case when one arch is missing
            fb = bdr.prepare_macos_custom_template_cache(
                root / "cache_fb",
                "4.7.2-stable",
                repo="Majowaveon/MaiValley",
                url_prober=lambda u: ("arm64" in u, 1000, u),
            )
            self.assertFalse(fb["is_custom"])
            self.assertEqual(fb["source"], "official_fallback")


class TestExportPresetsAndMockedExports(unittest.TestCase):
    def test_windows_and_pck_export_presets_cfg_contract(self) -> None:
        with tempfile.TemporaryDirectory(prefix="mv_presets_cfg_") as td:
            root = Path(td)
            exe_p = root / "MaiValley.exe"
            tpl_p = root / "windows_release_x86_64.exe"
            tpl_p.write_bytes(b"MZfake")

            cfg = bdr.build_windows_export_presets_cfg(
                exe_p,
                tpl_p,
                app_name="MaiValley",
                file_version="33.0.0.0",
                product_version="33.0.0.0",
            )
            self.assertIn('name="Windows Desktop"', cfg)
            self.assertIn('platform="Windows Desktop"', cfg)
            self.assertIn('include_filter="*.mid,*.fstep"', cfg)
            self.assertIn('exclude_filter="tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"', cfg)
            self.assertIn("script_export_mode=2", cfg)
            self.assertIn("binary_format/embed_pck=false", cfg)
            self.assertIn('binary_format/architecture="x86_64"', cfg)
            self.assertIn(f'custom_template/release="{tpl_p.resolve()}"', cfg)

            pck_cfg = bdr.build_pck_export_presets_cfg(root / "MaiValley-data-v0.9.0.pck")
            self.assertIn('include_filter="*.mid,*.fstep"', pck_cfg)
            self.assertIn('exclude_filter="tools/*,assets/fonts/fusion-pixel-12px-zh_hans.ttf"', pck_cfg)
            self.assertIn("script_export_mode=2", pck_cfg)
            self.assertIn("binary_format/embed_pck=false", pck_cfg)

    def test_temporary_export_presets_cleanup_and_restore(self) -> None:
        with tempfile.TemporaryDirectory(prefix="mv_tmp_presets_") as td:
            proj = Path(td)
            presets_file = proj / "export_presets.cfg"

            # Case 1: file did not exist -> deleted on normal exit and on exception
            with bdr.temporary_export_presets(proj, "TEMP_CFG") as p:
                self.assertEqual(p, presets_file)
                self.assertEqual(presets_file.read_text(encoding="utf-8"), "TEMP_CFG")
            self.assertFalse(presets_file.exists())

            with self.assertRaises(RuntimeError):
                with bdr.temporary_export_presets(proj, "TEMP_FAIL"):
                    self.assertTrue(presets_file.is_file())
                    raise RuntimeError("boom")
            self.assertFalse(presets_file.exists())

            # Case 2: prior file existed -> restored verbatim
            presets_file.write_text("ORIGINAL_PRESETS", encoding="utf-8")
            with self.assertRaises(ValueError):
                with bdr.temporary_export_presets(proj, "OVERWRITTEN"):
                    self.assertEqual(presets_file.read_text(encoding="utf-8"), "OVERWRITTEN")
                    raise ValueError("abort")
            self.assertEqual(presets_file.read_text(encoding="utf-8"), "ORIGINAL_PRESETS")

    def test_mocked_export_windows_and_export_pck(self) -> None:
        with tempfile.TemporaryDirectory(prefix="mv_mock_export_") as td:
            root = Path(td)
            proj = root / "godot_proj"
            (proj / ".godot").mkdir(parents=True)
            (proj / ".godot" / "global_script_class_cache.cfg").write_text("list=[]\n", encoding="utf-8")
            (proj / "project.godot").write_text('[application]\nconfig/version="r33.0-nintendo"\n', encoding="utf-8")

            fake_godot = root / "fake_godot"
            fake_godot.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            fake_godot.chmod(0o755)

            cache_dir = root / "cache"
            tpl_dir = cache_dir / "templates" / "4.7.2.stable"
            tpl_dir.mkdir(parents=True)
            (tpl_dir / "version.txt").write_text("4.7.2.stable\n", encoding="utf-8")
            (tpl_dir / "windows_release_x86_64.exe").write_bytes(b"MZ" + b"\x00" * 64)

            out_dir = root / "dist"
            observed_cmds: List[List[str]] = []

            def fake_run(cmd: List[str], **_kwargs: Any) -> subprocess.CompletedProcess[str]:
                observed_cmds.append(list(cmd))
                if "--export-release" in cmd:
                    out_exe = Path(cmd[-1])
                    out_exe.write_bytes(b"MZ_WIN_EXE_BYTES")
                    out_exe.with_suffix(".pck").write_bytes(b"GDPC_STANDALONE_PCK")
                elif "--export-pack" in cmd:
                    out_pck = Path(cmd[-1])
                    out_pck.write_bytes(b"GDPC_CROSS_PLATFORM_DATA")
                return subprocess.CompletedProcess(cmd, 0, "ok", "")

            win_res = bdr.run_export_windows(
                out_dir=out_dir,
                cache_dir=cache_dir,
                godot_bin=str(fake_godot),
                godot_version="4.7.2-stable",
                official_only=True,
                project_dir=proj,
                run_cmd=fake_run,
            )
            self.assertFalse((proj / "export_presets.cfg").exists(), "export_presets.cfg must be cleaned up")
            win_zip = Path(win_res["zip_path"])
            self.assertTrue(win_zip.is_file())
            with zipfile.ZipFile(win_zip) as zf:
                self.assertEqual(set(zf.namelist()), {"MaiValley/MaiValley.exe", "MaiValley/MaiValley.pck"})
                self.assertEqual(zf.read("MaiValley/MaiValley.pck"), b"GDPC_STANDALONE_PCK")

            pck_res = bdr.run_export_pck(
                out_dir=out_dir,
                cache_dir=cache_dir,
                godot_bin=str(fake_godot),
                godot_version="4.7.2-stable",
                version="v0.9.1",
                project_dir=proj,
                run_cmd=fake_run,
            )
            self.assertFalse((proj / "export_presets.cfg").exists(), "export_presets.cfg must be cleaned up after pck")
            pck_path = Path(pck_res["pck_path"])
            self.assertEqual(pck_path.name, "MaiValley-data-v0.9.1.pck")
            self.assertEqual(pck_path.read_bytes(), b"GDPC_CROSS_PLATFORM_DATA")
            self.assertTrue(any("--export-pack" in c for c in observed_cmds))


class TestReleaseManifestBuilder(unittest.TestCase):
    def test_build_manifest_with_all_artifacts_and_checksums(self) -> None:
        with tempfile.TemporaryDirectory(prefix="mv_manifest_t_") as td:
            dist = Path(td)
            samples = {
                "MaiValley-macOS-arm64.zip": b"MAC_ARM64_ZIP_DATA",
                "MaiValley-macOS-x86_64.zip": b"MAC_X64_ZIP_DATA",
                "MaiValley-Windows-x86_64.zip": b"WIN_X64_ZIP_DATA",
                "MaiValley-data-v0.9.0.pck": b"GDPC_DELTA_PACK_19MIB_MOCK",
                "MaiValley-Agent.zip": b"RESIDENT_AGENT_ZIP_DATA",
                "README_IGNORED.txt": b"ignore me",
            }
            for fname, data in samples.items():
                (dist / fname).write_bytes(data)

            manifest, m_path, c_path = bdr.build_release_manifest(
                dist,
                version="v0.9.0",
                engine_version="4.7.2-stable",
                repo="Majowaveon/MaiValley",
                release_tag="v0.9.0",
            )
            self.assertTrue(m_path.is_file())
            self.assertTrue(c_path.is_file())

            # Re-read from disk to verify valid JSON
            disk_manifest = json.loads(m_path.read_text(encoding="utf-8"))
            self.assertEqual(disk_manifest["version"], "v0.9.0")
            self.assertEqual(disk_manifest["engine_version"], "4.7.2-stable")
            self.assertEqual(disk_manifest["distribution"], "github_releases")
            self.assertEqual(disk_manifest["github_repo"], "Majowaveon/MaiValley")
            self.assertNotIn("README_IGNORED.txt", disk_manifest["files"])
            self.assertEqual(len(disk_manifest["artifacts"]), 5)

            # Verify pck_only_update metadata
            pck_meta = disk_manifest["pck_only_update"]
            self.assertTrue(pck_meta["available"])
            self.assertEqual(pck_meta["file"], "MaiValley-data-v0.9.0.pck")
            self.assertEqual(pck_meta["size"], len(samples["MaiValley-data-v0.9.0.pck"]))
            self.assertEqual(
                pck_meta["sha256"],
                hashlib.sha256(samples["MaiValley-data-v0.9.0.pck"]).hexdigest(),
            )
            self.assertEqual(pck_meta["compatible_engine_version"], "4.7.2-stable")
            self.assertEqual(pck_meta["target_paths"]["windows"], "MaiValley/MaiValley.pck")
            self.assertEqual(pck_meta["target_paths"]["macos"], "MaiValley.app/Contents/Resources/MaiValley.pck")

            # Verify every artifact SHA-256 & SHA256SUMS.txt formatting
            checksum_map: Dict[str, str] = {}
            for line in c_path.read_text(encoding="utf-8").splitlines():
                digest, fname = line.split("  ", 1)
                checksum_map[fname] = digest
            self.assertEqual(len(checksum_map), 5)
            for fname in (
                "MaiValley-macOS-arm64.zip",
                "MaiValley-macOS-x86_64.zip",
                "MaiValley-Windows-x86_64.zip",
                "MaiValley-data-v0.9.0.pck",
                "MaiValley-Agent.zip",
            ):
                expected_sha = hashlib.sha256(samples[fname]).hexdigest()
                self.assertEqual(checksum_map[fname], expected_sha)
                self.assertEqual(disk_manifest["files"][fname]["sha256"], expected_sha)
                self.assertEqual(disk_manifest["files"][fname]["size"], len(samples[fname]))

            # Zero Cloudflare R2 leakage
            raw_json = m_path.read_text(encoding="utf-8").lower()
            self.assertNotIn("r2.cloudflarestorage", raw_json)
            self.assertNotIn("r2_bucket", raw_json)

    def test_build_manifest_without_pck_marks_unavailable(self) -> None:
        with tempfile.TemporaryDirectory(prefix="mv_manifest_nopck_") as td:
            dist = Path(td)
            (dist / "MaiValley-Windows-x86_64.zip").write_bytes(b"WIN_ONLY")
            manifest, _, _ = bdr.build_release_manifest(dist, version="v0.9.0")
            self.assertFalse(manifest["pck_only_update"]["available"])
            self.assertEqual(manifest["pck_only_update"]["compatible_engine_version"], "4.7.2-stable")


class TestGitHubWorkflowsValidity(unittest.TestCase):
    def test_build_custom_godot_templates_workflow_schema(self) -> None:
        self.assertTrue(BUILD_TEMPLATES_WORKFLOW.is_file())
        doc = _load_yaml_document(BUILD_TEMPLATES_WORKFLOW)
        raw = BUILD_TEMPLATES_WORKFLOW.read_text(encoding="utf-8")

        # Note: YAML 1.1 parsers may decode `on` as boolean True or string "on"
        on_block = doc.get("on") if "on" in doc else (doc.get(True) if True in doc else doc.get("true"))
        self.assertIsInstance(on_block, dict)
        self.assertEqual(set(on_block.keys()), {"workflow_dispatch"})
        inputs = on_block["workflow_dispatch"]["inputs"]
        self.assertEqual(inputs["godot_version"]["default"], "4.7.2-stable")
        self.assertEqual(inputs["platforms"]["default"], "all")
        self.assertEqual(inputs["platforms"]["options"], ["all", "web", "desktop"])

        jobs = doc["jobs"]
        for req_job in ("build-web", "build-macos", "build-windows", "publish-templates"):
            self.assertIn(req_job, jobs)

        mac_steps = "\n".join(step.get("run", "") for step in jobs["build-macos"]["steps"])
        self.assertIn("install_accesskit.py", mac_steps)
        self.assertNotIn("accesskit=no", mac_steps)
        self.assertIn("install_angle.py", mac_steps)
        self.assertIn("module_astcenc_enabled=yes", mac_steps)
        self.assertIn("tools/godot_templates/custom.py", raw)
        self.assertIn("web_nothreads_release.zip", raw)
        self.assertIn("macos_${{ matrix.arch }}_release.zip", raw)
        self.assertIn("windows_release_x86_64.exe", raw)
        self.assertIn("templates-manifest.json", raw)
        self.assertIn("godot-templates-${{ inputs.godot_version }}", raw)
        self.assertIn("--prerelease=false", raw)
        self.assertIn("37.68", raw)

    def test_release_desktop_workflow_schema_and_zero_r2(self) -> None:
        self.assertTrue(RELEASE_DESKTOP_WORKFLOW.is_file())
        doc = _load_yaml_document(RELEASE_DESKTOP_WORKFLOW)
        raw = RELEASE_DESKTOP_WORKFLOW.read_text(encoding="utf-8")

        on_block = doc.get("on") if "on" in doc else (doc.get(True) if True in doc else doc.get("true"))
        self.assertIsInstance(on_block, dict)
        self.assertIn("push", on_block)
        self.assertIn("v*", on_block["push"]["tags"])
        self.assertIn("workflow_dispatch", on_block)
        wd_inputs = on_block["workflow_dispatch"]["inputs"]
        self.assertIn("release_tag", wd_inputs)
        self.assertIn("harbor_url", wd_inputs)
        self.assertEqual(wd_inputs["use_custom_templates"]["default"], True)

        jobs = doc["jobs"]
        for req_job in ("build-macos", "build-windows-and-pck", "publish-release"):
            self.assertIn(req_job, jobs)
        self.assertEqual(jobs["build-macos"]["runs-on"], "macos-15")
        self.assertEqual(jobs["build-windows-and-pck"]["runs-on"], "ubuntu-latest")

        # Key build & release commands
        self.assertIn("tools/build_macos_app.py", raw)
        self.assertIn("--arch arm64", raw)
        self.assertIn("--arch x86_64", raw)
        self.assertIn("MaiValley-macOS-arm64.zip", raw)
        self.assertIn("MaiValley-macOS-x86_64.zip", raw)
        self.assertIn("MaiValley-Windows-x86_64.zip", raw)
        self.assertIn("MaiValley-Agent.zip", raw)
        self.assertIn("build_desktop_release.py export-windows", raw)
        self.assertIn("build_desktop_release.py export-pck", raw)
        self.assertIn("build_desktop_release.py build-manifest", raw)
        self.assertIn("build_resident_agent", raw)
        self.assertIn("gh release", raw)

        # Strictly zero Cloudflare R2 references
        low = raw.lower()
        for forbidden in ("cloudflare r2", "r2.cloudflarestorage", "wrangler r2", "r2_bucket", "r2_access_key"):
            self.assertNotIn(forbidden, low, f"Forbidden Cloudflare R2 reference found: {forbidden}")


if __name__ == "__main__":
    unittest.main()
