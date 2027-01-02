#!/usr/bin/env python3
"""Unit tests for tools/verify.py (routing, anti-false-green, parsing, JSON/timing, dry-run)."""

from __future__ import annotations

import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import verify  # noqa: E402


REPO_ROOT = TOOLS_DIR.parent


class TestAntiFalseGreenLogScanner(unittest.TestCase):
    def test_clean_log_passes(self) -> None:
        se, pe, matched = verify.scan_godot_log("Godot Engine v4.7.2\nALL CHECKS PASSED\n")
        self.assertEqual(se, 0)
        self.assertEqual(pe, 0)
        self.assertEqual(matched, [])

    def test_script_error_detected(self) -> None:
        log = "init ok\nSCRIPT ERROR: Invalid get index 'foo' on base Nil\ndone\n"
        se, pe, matched = verify.scan_godot_log(log)
        self.assertEqual(se, 1)
        self.assertEqual(pe, 0)
        self.assertTrue(any("SCRIPT ERROR:" in ln for ln in matched))

    def test_parse_error_detected(self) -> None:
        log = "PARSE ERROR: Unexpected token\nSCRIPT ERROR: Failed to load script\n"
        se, pe, matched = verify.scan_godot_log(log)
        self.assertEqual(se, 1)
        self.assertEqual(pe, 1)
        self.assertEqual(len(matched), 2)

    def test_rc_zero_with_script_error_fails_check(self) -> None:
        with mock.patch.object(
            verify,
            "run_subprocess_isolated",
            return_value=(0, "ok\nSCRIPT ERROR: boom even with exit 0\n", 0.25),
        ):
            res = verify.run_godot_check(REPO_ROOT, "isle_pasture_check", godot_bin="/usr/bin/true")
        self.assertFalse(res.ok)
        self.assertEqual(res.rc, 0)
        self.assertEqual(res.script_error_count, 1)
        self.assertTrue(any("anti-false-green" in e for e in res.errors))

    def test_rc_zero_with_parse_error_fails_check(self) -> None:
        with mock.patch.object(
            verify,
            "run_subprocess_isolated",
            return_value=(0, "PARSE ERROR: bad syntax\n", 0.12),
        ):
            res = verify.run_godot_check(REPO_ROOT, "isle_pasture_check", godot_bin="/usr/bin/true")
        self.assertFalse(res.ok)
        self.assertEqual(res.parse_error_count, 1)


class TestDiffRouting(unittest.TestCase):
    def setUp(self) -> None:
        self.avail_godot = verify.available_godot_checks(REPO_ROOT)
        self.avail_py = verify.available_python_tests(REPO_ROOT)

    def test_pasture_routes_to_pasture_check_and_godot_lint(self) -> None:
        plan = verify.route_changed_files(
            ["godot/scripts/isle/pasture/herd.gd"],
            avail_godot=self.avail_godot,
            avail_py_tests=self.avail_py,
        )
        self.assertEqual(plan.lint_mode, "godot")
        self.assertIn("isle_pasture_check", plan.godot_checks)

    def test_agents_and_tabletop_and_social_routing(self) -> None:
        plan = verify.route_changed_files(
            [
                "godot/scripts/isle/agents/isle_resident_gateway.gd",
                "godot/scripts/isle/social/isle_home_visit.gd",
                "godot/scripts/isle/tabletop/isle_tabletop_engine.gd",
            ],
            avail_godot=self.avail_godot,
            avail_py_tests=self.avail_py,
        )
        self.assertEqual(plan.lint_mode, "godot")
        self.assertIn("isle_gateway_backpressure_check", plan.godot_checks)
        self.assertIn("isle_home_visit_session_check", plan.godot_checks)
        self.assertIn("isle_tabletop_core_check", plan.godot_checks)

    def test_world_facilities_ui_routing(self) -> None:
        plan = verify.route_changed_files(
            [
                "godot/scripts/isle/world/isle_voxel_blocks.gd",
                "godot/scripts/isle/facilities/isle_player_commerce.gd",
                "godot/scripts/isle/ui/isle_hud.gd",
            ],
            avail_godot=self.avail_godot,
            avail_py_tests=self.avail_py,
        )
        self.assertIn("isle_voxel_blocks_check", plan.godot_checks)
        self.assertIn("isle_player_commerce_engine_check", plan.godot_checks)
        self.assertIn("isle_ui_text_truncation_check", plan.godot_checks)

    def test_non_godot_routes_use_static_lint_and_extras(self) -> None:
        plan = verify.route_changed_files(
            [
                "harbor-worker/src/index.ts",
                "web/shell.html",
                "tools/maibot_plugin/maivalley_companion/plugin.py",
                "tools/mai_valley_ws_relay.py",
                "tools/pack_footsteps_zstd.py",
            ],
            avail_godot=self.avail_godot,
            avail_py_tests=self.avail_py,
        )
        self.assertEqual(plan.lint_mode, "static")
        self.assertTrue(plan.run_harbor_worker)
        self.assertTrue(plan.run_web_shell_check)
        self.assertTrue(plan.run_maibot_plugin_tests)
        self.assertTrue(plan.run_footsteps_verify)
        self.assertIn("test_ws_relay_and_sdk.py", plan.python_tests)
        self.assertIn("test_resident_context_and_wait.py", plan.python_tests)

    def test_godot_check_cap_applied(self) -> None:
        plan = verify.route_changed_files(
            [
                "godot/scripts/isle/agents/isle_resident_gateway.gd",
                "godot/scripts/isle/social/isle_home_visit.gd",
                "godot/scripts/isle/tabletop/isle_tabletop_engine.gd",
                "godot/scripts/isle/world/isle_voxel_blocks.gd",
                "godot/scripts/isle/facilities/isle_player_commerce.gd",
                "godot/scripts/isle/ui/isle_hud.gd",
            ],
            avail_godot=self.avail_godot,
            avail_py_tests=self.avail_py,
            max_godot_checks=5,
        )
        self.assertLessEqual(len(plan.godot_checks), 5)
        self.assertTrue(any("Capped" in n for n in plan.notes))


class TestSuiteParsingAndOutput(unittest.TestCase):
    def test_parse_build_all_suites_single_source_of_truth(self) -> None:
        cfg = verify.parse_build_all_suites(REPO_ROOT / "tools" / "build_all.sh")
        self.assertIn("core", cfg.suites)
        self.assertIn("extra", cfg.suites)
        self.assertIn("extended", cfg.suites)
        self.assertIn("swarm", cfg.suites)
        self.assertIn("isle_pasture_check", cfg.suites["extra"])
        self.assertIn("isle_diy_turntable_check", cfg.suites["extra"])
        self.assertIn("isle_swarm_stateful_models_check", cfg.suites["swarm"])
        self.assertIn("isle_perf_smoke_check", cfg.serial_checks)
        self.assertEqual(cfg.timeouts.get("isle_swarm_10k_chaos_bots_check"), 240)

    def test_stateful_models_routing_and_qa_dry_run(self) -> None:
        plan = verify.route_changed_files(
            [
                "godot/scripts/valley_resident_gateway.gd",
                "godot/scripts/isle/facilities/isle_homestead_storage.gd",
                "godot/scripts/isle/social/isle_home_ops.gd",
            ],
            avail_godot=verify.available_godot_checks(REPO_ROOT),
            avail_py_tests=verify.available_python_tests(REPO_ROOT),
        )
        self.assertIn("isle_swarm_stateful_models_check", plan.godot_checks)
        buf = io.StringIO()
        with mock.patch("sys.stdout", buf):
            rc = verify.main(["--qa", "--dry-run", "--json", "--scenes", "noon"])
        self.assertEqual(rc, 0)
        data = json.loads(buf.getvalue())
        self.assertTrue(data["ok"])
        self.assertTrue(data["dry_run"])
        self.assertTrue(any("verify_qa_visual.py" in str(x) for x in data["command"]))
        self.assertIn("--scenes", data["command"])
        self.assertIn("noon", data["command"])

    def test_timing_sorts_slowest_first(self) -> None:
        results = [
            verify.CheckResult(name="fast", kind="godot", ok=True, rc=0, elapsed_s=0.2),
            verify.CheckResult(name="slow", kind="godot", ok=True, rc=0, elapsed_s=3.5),
            verify.CheckResult(name="mid", kind="godot", ok=True, rc=0, elapsed_s=1.1),
        ]
        out = verify.format_report("check", results, total_elapsed_s=4.8, audio_errors=[], show_timing=True)
        self.assertLess(out.index("slow"), out.index("mid"))
        self.assertLess(out.index("mid"), out.index("fast"))
        self.assertIn("VERIFY_PASS", out)

    def test_dry_run_json_output_does_not_execute_checks(self) -> None:
        buf = io.StringIO()
        with mock.patch.object(verify, "run_godot_check") as m_godot, mock.patch.object(
            verify, "run_lint_check"
        ) as m_lint, mock.patch("sys.stdout", buf):
            rc = verify.main(["--check", "isle_pasture_check", "--dry-run", "--json"])
        self.assertEqual(rc, 0)
        m_godot.assert_not_called()
        m_lint.assert_not_called()
        data = json.loads(buf.getvalue())
        self.assertTrue(data["ok"])
        self.assertTrue(data["dry_run"])
        self.assertEqual(data["plan"]["godot_checks"], ["isle_pasture_check"])

    def test_audio_settings_immutability_detects_mutation(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "Library" / "Application Support" / "Godot" / "app_userdata" / "Mai Valley" / "audio_settings.json"
            p.parent.mkdir(parents=True)
            p.write_text('{"vol": 1.0}', encoding="utf-8")
            snap = verify.snapshot_host_audio_settings({"HOME": td})
            self.assertEqual(verify.verify_audio_settings_snapshot(snap), [])
            p.write_text('{"vol": 0.5}', encoding="utf-8")
            errs = verify.verify_audio_settings_snapshot(snap)
            self.assertEqual(len(errs), 1)
            self.assertIn("mutated", errs[0])

    def test_normalize_check_name(self) -> None:
        self.assertEqual(verify.normalize_check_name("isle_pasture_check"), "isle_pasture_check")
        self.assertEqual(verify.normalize_check_name("isle_pasture_check.gd"), "isle_pasture_check")
        self.assertEqual(verify.normalize_check_name("godot/tools/isle_pasture_check.gd"), "isle_pasture_check")

    def test_qa_missing_script_prints_clear_message(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            buf = io.StringIO()
            with mock.patch("sys.stdout", buf):
                rc = verify.main(["--qa", "--repo-root", td, "--json"])
            self.assertEqual(rc, 2)
            data = json.loads(buf.getvalue())
            self.assertFalse(data["ok"])
            self.assertIn("verify_qa_visual.py", data["error"])


class TestBootstrapAndPrerequisites(unittest.TestCase):
    def test_ensure_godot_class_cache_skips_when_present(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            (root / "godot" / ".godot").mkdir(parents=True)
            (root / "godot" / "project.godot").write_text("; proj\n", encoding="utf-8")
            (root / "godot" / ".godot" / "global_script_class_cache.cfg").write_text("list=[]\n", encoding="utf-8")
            with mock.patch.object(verify, "run_subprocess_isolated") as m_sub:
                ok, msg = verify.ensure_godot_class_cache(root, "/usr/bin/true")
            self.assertTrue(ok)
            self.assertEqual(msg, "")
            m_sub.assert_not_called()

    def test_ensure_godot_class_cache_auto_imports_when_missing(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            (root / "godot").mkdir(parents=True)
            (root / "godot" / "project.godot").write_text("; proj\n", encoding="utf-8")
            cache_cfg = root / "godot" / ".godot" / "global_script_class_cache.cfg"

            def _fake_import(cmd, **_kwargs):
                self.assertIn("--import", cmd)
                self.assertIn("--quit", cmd)
                cache_cfg.parent.mkdir(parents=True, exist_ok=True)
                cache_cfg.write_text("list=[]\n", encoding="utf-8")
                return (0, "imported ok", 0.5)

            with mock.patch.object(verify, "run_subprocess_isolated", side_effect=_fake_import) as m_sub:
                ok, msg = verify.ensure_godot_class_cache(root, "/usr/bin/true")
            self.assertTrue(ok)
            self.assertIn("bootstrapped", msg)
            m_sub.assert_called_once()

    def test_parse_node_version_and_old_node_fails_clearly(self) -> None:
        self.assertEqual(verify.parse_node_version("v20.11.1\n"), (20, 11, 1))
        self.assertEqual(verify.parse_node_version("v26.11.0"), (26, 11, 0))
        with mock.patch("shutil.which", side_effect=lambda name: f"/usr/bin/{name}" if name in ("npm", "node") else None):
            with mock.patch.object(
                verify,
                "check_node_min_version",
                return_value=(False, "Node >= 20.12.0 is required for harbor-worker (wrangler uses util.styleText), found v20.11.1"),
            ):
                res = verify.run_harbor_worker_checks(REPO_ROOT)
        self.assertFalse(res.ok)
        self.assertTrue(any("20.12.0" in e and "styleText" in e for e in res.errors))

    def test_missing_zstd_produces_actionable_diagnostic(self) -> None:
        with mock.patch("shutil.which", return_value=None):
            with mock.patch.object(verify, "run_subprocess_isolated", return_value=(1, "ModuleNotFoundError", 0.01)):
                res = verify.run_footsteps_verify(REPO_ROOT)
        self.assertFalse(res.ok)
        self.assertEqual(res.rc, 127)
        self.assertTrue(any("zstd" in e for e in res.errors))


if __name__ == "__main__":
    unittest.main()
