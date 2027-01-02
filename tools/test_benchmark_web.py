"""Regression checks without a Web export or browser."""
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import benchmark_web as bench  # noqa: E402


class BenchmarkTests(unittest.TestCase):
    def test_pan_tracks_each_axis_and_flags_a_reversed_step(self):
        from PIL import Image, ImageChops
        source = Image.new("L", (196, 158))
        source.putpixel((90, 66), 255)
        for key, (x, y) in zip("wdsa", [(0, 1), (-1, 0), (0, -1), (1, 0)]):
            frames = [(ms, ImageChops.offset(source, x * n, y * n))
                      for ms, n in [(0, 0), (250, -3), (300, 2), (310, 1), (320, 1), (1790, 2)]]
            with self.subTest(key=key):
                result = bench.pan_motion(frames, key)
                self.assertEqual((result["pairs"], result["max_step_px"], result["still"]), (3, 5, 1))
                self.assertEqual(result["reverse_candidates"],
                                 [{"frame": 3, "at_ms": 310, "gap_ms": 10, "px": -1, "error": 0}])

    def test_pan_rejects_incomplete_static_or_reordered_samples(self):
        from PIL import Image
        image = Image.new("L", (196, 158))
        for times in [[], [0, 1200], [0, 500, 1700], [0, 600, 500, 1700]]:
            with self.subTest(times=times), self.assertRaises(RuntimeError):
                bench.pan_motion([(t, image) for t in times], "d")

    def test_nearest_rank_and_strict_thresholds(self):
        stamps = [0]
        for gap in [8] * 95 + [25, 26, 50, 51, 72]:
            stamps.append(stamps[-1] + gap)
        result = bench.summarize(stamps, 900)
        self.assertEqual(result["intervals"], 100)
        self.assertEqual(result["fps"], round(100000 / stamps[-1], 2))
        self.assertEqual(result["low_1pct_fps"], round(1000 / 72, 2))
        self.assertEqual([result[k] for k in ("p50_ms", "p95_ms", "p99_ms", "max_ms")],
                         [8, 8, 51, 72])
        self.assertEqual((result["over_25ms"], result["over_50ms"]), (4, 2))
        self.assertEqual(result["slowest"]["nearby_ms"], [50, 51, 72])

    def test_reject_incomplete_or_reversed_time(self):
        for stamps in ([], [0], [0, 8], [0, 8, 7, 900]):
            with self.subTest(stamps=stamps), self.assertRaises(RuntimeError):
                bench.summarize(stamps, 900)

    def test_low_uses_mean_of_slowest_one_percent_rounded_up(self):
        stamps = list(range(0, 1000, 10)) + [1040, 1190]
        self.assertEqual(bench.summarize(stamps, 900)["low_1pct_fps"], 10)

    @unittest.skipUnless(sys.platform == "darwin", "macOS task accounting")
    def test_footprint_of_current_process(self):
        import os
        usage = bench.physical_footprint(os.getpid())
        self.assertGreater(usage["renderer_footprint_mib"], 0)
        self.assertGreaterEqual(usage["renderer_peak_footprint_mib"], usage["renderer_footprint_mib"])

    def test_process_accounting_is_per_pid_and_rejects_restarts(self):
        page = Mock()
        with patch.object(bench, "renderer_pid", return_value=3):
            probe = bench.ProcessProbe(page)
        probe.cdp.send.return_value = {"processInfo": [
            {"id": 2, "type": "renderer", "cpuTime": 80},
            {"id": 3, "type": "renderer", "cpuTime": 1.5},
            {"id": 5, "type": "GPU", "cpuTime": 0.2}]}
        with patch.object(bench, "rss_mib", side_effect={3: 100, 5: 42.5}.__getitem__), \
                patch.object(bench, "physical_footprint", return_value={"renderer_footprint_mib": 70}) as mem:
            self.assertEqual(probe.metrics({3: 1, 5: 0.1}, 2000), {
                "renderer_cpu_pct": 25, "gpu_process_cpu_pct": 5, "rss_mib": 100,
                "gpu_process_rss_mib": 42.5, "renderer_footprint_mib": 70})
            mem.assert_called_once_with(3)
            with self.assertRaises(RuntimeError):
                probe.metrics({3: 1, 6: 0.1}, 2000)

    def test_title_does_not_replace_default_engine_arguments(self):
        context = Mock()
        args = SimpleNamespace(dpr=1, seed=None, startup_only=True, title_only=True)
        with patch.object(bench, "load", return_value=({"ms": 10}, {"dpr": 1})), \
                patch.object(bench, "check_selector") as check, \
                patch.object(bench, "title_timing", return_value={"renderer_rss_mib": 30}) as timing:
            row = bench.sample(context, "local", args)
        self.assertEqual(row["cold_title"]["renderer_rss_mib"], 30)
        self.assertEqual([call.args[1] for call in timing.call_args_list], [False, True])
        context.new_page.return_value.add_init_script.assert_not_called()
        check.assert_not_called()

    def test_title_includes_post_mount_block_and_separates_slot_opening(self):
        page = Mock()
        page.evaluate.side_effect = [None, None, None, {
            "marks": {"title_mounted": 500, "preview_ready": 8000, "title_settled": 9300,
                      "enter": 9350, "slot_ready": 11500, "slot_frame_ready": 12450},
            "links": [[1800, 50], [9350, 1], [9500, 700], [11520, 23], [12460, 900]], "lost": False,
            "tasks": [[0, 120], [3000, 1800], [9400, 2100], [11520, 930]]}]
        with patch.object(bench, "ProcessProbe") as probe, patch.object(bench, "rss_mib", return_value=20), \
                patch.object(bench, "physical_footprint", return_value={}):
            probe.return_value.pid = 2
            probe.return_value.snapshot.return_value = {2: 0, 3: 0}
            row = bench.title_timing(page, True)
        page.keyboard.press.assert_called_once_with("Enter")
        self.assertIn("slot_frame_ready", page.wait_for_function.call_args.args[0])
        self.assertEqual((row["max_task_ms"], row["link_status_ms"]), (1800, 50))
        self.assertEqual((row["link_status_queries"], row["enter_link_status_queries"]), (1, 3))
        self.assertEqual((row["enter_link_status_ms"], row["enter_max_link_status_ms"]), (724, 700))
        self.assertEqual((row["enter_to_slot_ms"], row["enter_to_frame_ms"], row["enter_max_task_ms"]),
                         (2150, 3100, 2100))

    def test_both_startups_precede_checkin(self):
        events = []
        context = SimpleNamespace(add_init_script=lambda **kw: None,
                                  new_cdp_session=lambda page: SimpleNamespace(send=lambda *args: None),
                                  new_page=lambda: SimpleNamespace(add_init_script=lambda script: None, on=lambda *args: None,
                                                                  close=lambda: events.append("close")))

        def load(page, url, warm):
            events.append("warm" if warm else "cold")
            return {"ms": 42}, {"dpr": 2}

        with patch.object(bench, "load", side_effect=load), \
                patch.object(bench, "check_selector", side_effect=lambda page: events.append("empty")), \
                patch.object(bench, "renderer_rss", return_value=12), \
                patch.object(bench, "outdoors", side_effect=lambda *args: events.append("checkin") or {}):
            bench.sample(context, "local", SimpleNamespace(dpr=2, play_cpu_rate=1, seed=None, minute=False, startup_only=False, check_pan=False))
        self.assertEqual(events, ["cold", "empty", "close", "warm", "empty", "checkin", "close"])

    def test_startup_only_separates_direct_load_and_skips_interaction(self):
        context = Mock()
        page = context.new_page.return_value
        page.evaluate.return_value = True
        args = SimpleNamespace(dpr=1, seed=42, sim_utc=123, startup_only=True)
        times = [({"ms": ms}, {"dpr": 1}) for ms in (5000, 1200, 3000)]
        with patch.object(bench, "load", side_effect=times), patch.object(bench, "check_selector"), \
                patch.object(bench, "renderer_rss", return_value=12), patch.object(bench, "outdoors") as play:
            row = bench.sample(context, "local", args)
        self.assertEqual([row[k] for k in ("cold_ms", "warm_ms", "direct_ms")], [5000, 1200, 3000])
        self.assertEqual(page.close.call_count, 3)
        play.assert_not_called()

    def test_cache_partial_hit_or_missing_chunk_is_invalid(self):
        page = Mock()
        for chunks in [[["a", 21, 0]], [["a", 21, 0], ["b", 24, 12]]]:
            page.evaluate.return_value = [{"ms": 80}, chunks, ["a", "b"], {}]
            with self.subTest(chunks=chunks), self.assertRaises(RuntimeError):
                bench.load(page, "local", True)

    def test_only_marked_renderer_contributes_to_rss(self):
        page = Mock()
        cdp = page.context.new_cdp_session.return_value
        handlers = {}
        cdp.on.side_effect = handlers.__setitem__

        def send(command, *args):
            if command == "Tracing.end":
                handlers["Tracing.dataCollected"]({"value": [
                    {"pid": 33, "name": "mv-renderer"}, {"pid": 44, "name": "unrelated"}]})
                handlers["Tracing.tracingComplete"]({})

        cdp.send.side_effect = send
        with patch.object(sys, "platform", "darwin"), patch.object(subprocess, "check_output", return_value="4096") as ps:
            self.assertEqual(bench.renderer_rss(page), 4)
        ps.assert_called_once_with(["ps", "-o", "rss=", "-p", "33"], text=True)

    def test_dialogue_clicks_stop_as_soon_as_hud_appears(self):
        page = Mock()
        with patch.object(bench, "stroll_choice_visible", side_effect=[False, False, True]), \
                patch.object(bench, "hud_visible", side_effect=[False, False, False, True]), \
                patch.object(bench, "measure", return_value={}):
            bench.outdoors(page, True)
        self.assertEqual(page.mouse.click.call_count, 5 + 3)
        self.assertEqual(page.mouse.click.call_args.args, (1040, 516))

    def test_wait_for_staged_slot_before_checkin(self):
        page = Mock()
        events = []
        page.mouse.click.side_effect = lambda x, y: events.append(x)
        page.wait_for_function.side_effect = lambda expr, timeout: events.append(expr)
        with patch.object(bench, "hud_visible", return_value=True), \
                patch.object(bench, "measure", return_value={}):
            bench.outdoors(page, False)
        self.assertEqual(events[0], 200)
        self.assertIn("mv:slot_ready", events[1])
        self.assertEqual(events[2:], [1090] * 5)

    def test_minute_repeats_same_route_and_releases_final_key(self):
        page = Mock()
        page.evaluate.return_value = {"focused": True, "webgl": [0, 60000], "raf": [0, 60000]}
        with patch.object(bench, "hud_visible", return_value=True):
            bench.measure(page, "sustained")
        self.assertEqual(sum(call.args[0] for call in page.wait_for_timeout.call_args_list), 60000)
        self.assertEqual(page.keyboard.down.call_args_list, page.keyboard.up.call_args_list)
        self.assertEqual("".join(call.args[0] for call in page.keyboard.down.call_args_list), "wdsa" * 8 + "wd")

    def test_minute_samples_footprint_separately_from_lifetime_peak(self):
        page = Mock()
        page.evaluate.return_value = {"focused": True, "webgl": [0, 60000], "raf": [0, 60000], "resources": {}}
        probe = Mock(pid=23)
        probe.metrics.return_value = {"renderer_peak_footprint_mib": 455}
        with patch.object(bench, "hud_visible", return_value=True), patch.object(bench, "physical_footprint") as mem:
            mem.side_effect = [{"renderer_footprint_mib": n} for n in reversed(range(100, 134))]
            row = bench.measure(page, "sustained", probe)["resources"]
            self.assertEqual(row, {"renderer_peak_footprint_mib": 455, "renderer_footprint_samples": 34,
                                   "renderer_footprint_median_mib": 116.5, "renderer_footprint_p95_mib": 132})
            self.assertTrue(all(call.args == (23,) for call in mem.call_args_list))
            mem.side_effect = None
            mem.return_value = {}
            self.assertEqual(bench.measure(page, "sustained", probe)["resources"], probe.metrics.return_value)

    def test_distinguish_browser_ticks_and_canvas_draws(self):
        script = """
        const assert = require('node:assert/strict');
        global.window = global;
        global.addEventListener = () => {};
        global.PerformanceObserver = class { observe() {} };
        let tick, now = 0;
        global.performance = {now: () => now};
        global.requestAnimationFrame = cb => { tick = cb; };
        const gl = {
            READ_FRAMEBUFFER: 1, DRAW_FRAMEBUFFER: 2, COLOR_BUFFER_BIT: 4,
            getParameter: () => null, bindFramebuffer() {}, deleteFramebuffer() {},
            drawArrays() {}, drawElements() {}, blitFramebuffer() {}
        };
        global.document = {hasFocus: () => true, querySelector: () => ({getContext: () => gl}),
                           addEventListener: () => {}};
        require(process.argv[1]);
        mvBench.observeCanvas(true);
        mvBench.start();
        tick(0);
        gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, {});
        gl.drawArrays();
        tick(16);
        gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, null);
        gl.bindFramebuffer(gl.READ_FRAMEBUFFER, {});
        now = 19; gl.drawArrays();
        now = 24; gl.drawElements();
        tick(32);
        now = 39; gl.blitFramebuffer(0,0,0,0,0,0,0,0,0,0);
        tick(48);
        now = 58; gl.blitFramebuffer(0,0,0,0,0,0,0,0,gl.COLOR_BUFFER_BIT,0);
        const result = mvBench.stop();
        assert.deepEqual(result.raf, [0,16,32,48]);
        assert.deepEqual(result.webgl, [24,58]);
        assert.deepEqual(result.resources, {draws: 3, blits: 2});
        """
        subprocess.run(["node", "-e", script, str(bench.PROBE.resolve())], check=True, timeout=10)

    def test_release_handler_serves_http_206_range_and_416(self):
        from functools import partial
        from http.server import ThreadingHTTPServer
        from threading import Thread
        import tempfile
        import urllib.error
        import urllib.request

        payload = b"GDPC" + bytes(range(256))
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "index.pck.00.test.part"
            p.write_bytes(payload)
            srv = ThreadingHTTPServer(("127.0.0.1", 0), partial(bench.ReleaseHandler, directory=td))
            t = Thread(target=srv.serve_forever, daemon=True)
            t.start()
            try:
                url = f"http://127.0.0.1:{srv.server_address[1]}/{p.name}"
                req = urllib.request.Request(url, headers={"Range": "bytes=0-3"})
                with urllib.request.urlopen(req, timeout=5) as resp:
                    self.assertEqual(resp.status, 206)
                    self.assertEqual(resp.headers.get("Accept-Ranges"), "bytes")
                    self.assertEqual(resp.headers.get("Content-Range"), f"bytes 0-3/{len(payload)}")
                    self.assertEqual(resp.read(), b"GDPC")
                req2 = urllib.request.Request(url, headers={"Range": "bytes=10-19"})
                with urllib.request.urlopen(req2, timeout=5) as resp2:
                    self.assertEqual(resp2.status, 206)
                    self.assertEqual(resp2.read(), payload[10:20])
                req_bad = urllib.request.Request(url, headers={"Range": f"bytes={len(payload) + 10}-"})
                with self.assertRaises(urllib.error.HTTPError) as ctx:
                    urllib.request.urlopen(req_bad, timeout=5)
                self.assertEqual(ctx.exception.code, 416)
            finally:
                srv.shutdown()
                srv.server_close()


if __name__ == "__main__":
    unittest.main()
