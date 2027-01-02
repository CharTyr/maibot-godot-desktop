#!/usr/bin/env python3
"""Measure local Web release startup and outdoor motion (Windows also needs psutil).

Build with build_web_pages.py first. Requires Playwright, Chromium and Pillow.
Cold and warm loads use the same empty selector. By default, check in on the
warm page. For repeatable routes, --seed 20261223 starts a third page directly
at check-in with fixed Godot user arguments. All pages use a disposable profile.
--startup-only ends after these loads. --title-only times the default launch through the
settled title on both visits and presses Enter on the second visit to verify a real slot opens.
--profile adds renderer/GPU-process CPU time and RSS, plus WebGL work counters.
On macOS it also reports the renderer's physical footprint and lifetime peak.
With --profile --minute it samples footprint after each camera leg as well.
--check-pan inspects Chrome composited images in a separate run from frame timing.
Frame series measure rAF callbacks and WebGL2 canvas submissions, not presentation.
"""
import argparse
from base64 import b64decode
from functools import partial
import gzip
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
import json
from math import ceil
from pathlib import Path
import platform
from statistics import median
import subprocess
import sys
from threading import Thread
from time import monotonic

DIST = Path(__file__).resolve().parents[1] / "web-dist"
PROBE = Path(__file__).with_suffix(".js")
VIEWPORT = {"width": 1320, "height": 828}


class ReleaseHandler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm"}
    _wasm_gzip_cache = {}

    def do_GET(self):
        # Mirror Cloudflare Pages automatic wire compression for `application/wasm`
        # while keeping `.part`/`.pck` (`application/octet-stream`) strictly raw.
        raw_path = self.path.split("?", 1)[0]
        if raw_path.endswith(".wasm") and "gzip" in self.headers.get("Accept-Encoding", ""):
            fs_path = Path(self.translate_path(self.path))
            if fs_path.is_file():
                st = fs_path.stat()
                key = (str(fs_path), st.st_mtime_ns, st.st_size)
                payload = self._wasm_gzip_cache.get(key)
                if payload is None:
                    payload = gzip.compress(fs_path.read_bytes(), compresslevel=6, mtime=0)
                    self._wasm_gzip_cache[key] = payload
                cache = "public, max-age=31536000, immutable" if raw_path.startswith("/chunks/") else "no-cache"
                self.send_response(200)
                self.send_header("Content-Type", "application/wasm")
                self.send_header("Content-Encoding", "gzip")
                self.send_header("Vary", "Accept-Encoding")
                self.send_header("Content-Length", str(len(payload)))
                self.send_header("Cache-Control", cache)
                self.end_headers()
                self.wfile.write(payload)
                return
        range_hdr = self.headers.get("Range", "")
        if range_hdr.startswith("bytes="):
            fs_path = Path(self.translate_path(self.path))
            if fs_path.is_file():
                size = fs_path.stat().st_size
                spec = range_hdr[len("bytes="):].split(",", 1)[0].strip()
                parts = spec.split("-", 1)
                if len(parts) == 2 and (parts[0].isdigit() or parts[1].isdigit()):
                    if parts[0]:
                        start = int(parts[0])
                        end = int(parts[1]) if parts[1] else size - 1
                    else:
                        suffix = int(parts[1])
                        start = max(0, size - suffix)
                        end = size - 1
                    if 0 <= start <= end < size:
                        length = end - start + 1
                        with fs_path.open("rb") as fh:
                            fh.seek(start)
                            chunk = fh.read(length)
                        self.send_response(206)
                        self.send_header("Content-Type", self.guess_type(str(fs_path)))
                        self.send_header("Accept-Ranges", "bytes")
                        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
                        self.send_header("Content-Length", str(len(chunk)))
                        self.end_headers()
                        self.wfile.write(chunk)
                        return
                    self.send_response(416)
                    self.send_header("Content-Range", f"bytes */{size}")
                    self.end_headers()
                    return
        super().do_GET()

    def end_headers(self):
        cache = "public, max-age=31536000, immutable" if self.path.startswith("/chunks/") else "no-cache"
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Cache-Control", cache)
        super().end_headers()

    def log_message(self, *args):
        pass


def renderer_pid(page):
    # Trace one page-local mark outside the timed samples. Chromium can keep
    # spare renderers and a previous tab alive in the same browser process.
    cdp = page.context.new_cdp_session(page)
    pids = set()
    complete = []
    cdp.on("Tracing.dataCollected", lambda event: pids.update(
        item["pid"] for item in event["value"] if item.get("name") == "mv-renderer"))
    cdp.on("Tracing.tracingComplete", lambda event: complete.append(event))
    cdp.send("Tracing.start", {"traceConfig": {
        "includedCategories": ["blink.user_timing"], "excludedCategories": ["*"]}})
    page.evaluate("() => { performance.mark('mv-renderer'); }")
    cdp.send("Tracing.end")
    deadline = monotonic() + 5
    while not complete and monotonic() < deadline:
        page.wait_for_timeout(10)
    cdp.detach()
    if not complete or complete[0].get("dataLossOccurred") or len(pids) != 1:
        raise RuntimeError(f"Cannot identify this page's renderer: {pids}, trace={complete}")
    pid, = pids
    return pid


def rss_mib(pid):
    if sys.platform == "win32":
        import psutil
        return round(psutil.Process(pid).memory_info().rss / 1048576, 1)
    rss = subprocess.check_output(["ps", "-o", "rss=", "-p", str(pid)], text=True)
    return round(int(rss) / 1024, 1)


def renderer_rss(page):
    return rss_mib(renderer_pid(page))


def physical_footprint(pid):
    """macOS process charge, excluding clean shared pages counted in RSS."""
    if sys.platform != "darwin":
        return {}
    import ctypes

    # sys/resource.h, rusage_info_v4. The initial UUID spans two uint64 slots.
    class Usage(ctypes.Structure):
        _fields_ = [("prefix", ctypes.c_uint64 * 9),
                    ("ri_phys_footprint", ctypes.c_uint64),
                    ("counters", ctypes.c_uint64 * 20),
                    ("ri_lifetime_max_phys_footprint", ctypes.c_uint64),
                    ("tail", ctypes.c_uint64 * 6)]

    info = Usage()
    if ctypes.CDLL(None, use_errno=True).proc_pid_rusage(pid, 4, ctypes.byref(info)):
        raise OSError(ctypes.get_errno(), f"Cannot read physical footprint for PID {pid}")
    return {"renderer_footprint_mib": round(info.ri_phys_footprint / 1048576, 1),
            "renderer_peak_footprint_mib": round(info.ri_lifetime_max_phys_footprint / 1048576, 1)}


class ProcessProbe:
    """CPU seconds for this renderer and the disposable browser's GPU process, not GPU time."""

    def __init__(self, page):
        self.pid = renderer_pid(page)
        self.cdp = page.context.browser.new_browser_cdp_session()

    def snapshot(self):
        procs = self.cdp.send("SystemInfo.getProcessInfo")["processInfo"]
        return {p["id"]: p["cpuTime"] for p in procs if p["id"] == self.pid or p["type"] == "GPU"}

    def metrics(self, before, duration):
        after = self.snapshot()
        if before.keys() != after.keys() or self.pid not in after:
            raise RuntimeError("Browser process changed during measurement")
        cpu = {pid: (after[pid] - before[pid]) * 100000 / duration for pid in after}
        row = {"renderer_cpu_pct": round(cpu.pop(self.pid), 2), "rss_mib": rss_mib(self.pid),
               **physical_footprint(self.pid)}
        if cpu:
            row["gpu_process_cpu_pct"] = round(sum(cpu.values()), 2)
            row["gpu_process_rss_mib"] = round(sum(rss_mib(pid) for pid in cpu), 1)
        return row


def load(page, url, warm):
    page.goto(url, wait_until="domcontentloaded")
    page.wait_for_function("""() => {
        const error = document.querySelector('#mv-notice.is-visible');
        if (error) throw Error(error.textContent);
        return mvBench.startup.ms > 0 && mvBench.startup.input_ms > 0 && !document.querySelector('#mv-loader');
    }""", timeout=90000)
    startup, chunks, expected, display = page.evaluate("""() => {
        const gl = document.querySelector('#canvas').getContext('webgl2');
        const ext = gl.getExtension('WEBGL_debug_renderer_info');
        const chunks = performance.getEntriesByType('resource').filter(e => e.name.includes('/chunks/'))
            .map(e => [new URL(e.name).pathname.slice(1), e.responseEnd, e.transferSize]);
        const expected = Object.values(_mvChunksManifest.files).flatMap(f => f.parts.map(p => p.path));
        return [{...mvBench.startup, max_task_ms: Math.max(0, ...mvBench.stalls)}, chunks, expected, {
            gpu: ext ? gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER),
            css: [innerWidth, innerHeight], canvas: [gl.drawingBufferWidth, gl.drawingBufferHeight],
            dpr: devicePixelRatio, build: MAIVALLEY_CONFIG.buildTimeUtc,
            pck: _mvChunksManifest.files['index.pck'].sha256,
            wasm: _mvChunksManifest.files['index.wasm'].sha256
        }];
    }""")
    if (not expected or sorted(name for name, _, _ in chunks) != sorted(expected)
            or any((size == 0) != warm for _, _, size in chunks)):
        raise RuntimeError(f"Unexpected chunk cache state: warm={warm}, chunks={chunks}")
    timing = {key: round(value) for key, value in startup.items()}
    timing["chunk_end_ms"] = round(max(end for _, end, _ in chunks))
    timing["chunk_bytes"] = sum(size for _, _, size in chunks)
    timing["tail_ms"] = timing["ms"] - timing["chunk_end_ms"]
    return timing, display


def clip(page, x, y, width, height):
    from PIL import Image
    return Image.open(BytesIO(page.screenshot(
        scale="css", clip={"x": x, "y": y, "width": width, "height": height})))


def check_selector(page):
    # Three horizontal cards each show the same centered empty-slot glyphs.
    screen = clip(page, 0, 0, VIEWPORT["width"], VIEWPORT["height"])
    labels = [screen.crop((x - 50, 410, x + 50, 436)).convert("L").point(
        lambda v: 255 if v < 126 else 0) for x in (296, 658, 1020)]
    r, g, b = screen.getpixel((120, 708))[:3]  # New homestead key
    if not (r - g > 60 and g - b > 25 and labels[0].getbbox()
            and all(label.tobytes() == labels[0].tobytes() for label in labels[1:])):
        raise RuntimeError("Expected three empty slots and the new homestead key")


def stroll_choice_visible(page):
    choices = clip(page, 935, 447, 1, 62)
    r, g, b = choices.getpixel((0, 0))[:3]
    cr, cg, cb = choices.getpixel((0, 61))[:3]
    return g - r > 45 and g - b > 25 and min(cr, cg, cb) > 215


def hud_visible(page, following):
    hud = clip(page, 0, 0, 250, 70)
    r, g, b = hud.getpixel((152, 40))[:3]
    fr, fg, fb = hud.getpixel((210, 28))[:3]
    if r - g < 60 or r - b < 60:
        return False
    if (fg - fr > 40) != following:
        raise RuntimeError(f"Unexpected camera follow state: expected={following}, pixel={fr,fg,fb}")
    return True


def summarize(stamps, minimum_ms):
    gaps = [round(b - a, 3) for a, b in zip(stamps, stamps[1:])]
    if not gaps or stamps[-1] - stamps[0] < minimum_ms or min(gaps) < 0:
        raise RuntimeError(f"Incomplete frame series: n={len(gaps)}, first={stamps[:1]}, last={stamps[-1:]}")
    ordered = sorted(gaps)
    n = len(gaps)
    peak = gaps.index(ordered[-1])
    span = stamps[-1] - stamps[0]
    slow_count = ceil(n / 100)
    return {
        "intervals": n, "duration_ms": round(span, 2), "fps": round(1000 * n / span, 2),
        "low_1pct_fps": round(1000 * slow_count / sum(ordered[-slow_count:]), 2),
        **{f"p{p}_ms": round(ordered[ceil(n * p / 100) - 1], 2) for p in (50, 95, 99)},
        "max_ms": round(ordered[-1], 2),
        "over_25ms": sum(g > 25 for g in gaps), "over_50ms": sum(g > 50 for g in gaps),
        "slowest": {"frame": peak + 1, "at_ms": round(stamps[peak + 1], 2),
                    "nearby_ms": [round(g, 2) for g in gaps[max(0, peak - 2):peak + 3]]},
    }


def measure(page, scene, probe=None, idle_seconds=3):
    footprints = []
    if probe:
        before = probe.snapshot()
        start = monotonic()
    page.evaluate("mvBench.start()")
    if scene == "idle":
        duration = idle_seconds * 1000
        page.wait_for_timeout(duration)
    elif scene in ("pan", "replay", "sustained"):
        duration = 60000 if scene == "sustained" else 7200
        for elapsed in range(0, duration, 1800):
            key = "wdsa"[(elapsed // 1800) % 4]
            page.keyboard.down(key)
            page.wait_for_timeout(min(1800, duration - elapsed))
            page.keyboard.up(key)
            if probe and scene == "sustained":
                # Read OS accounting between moves, without a browser round trip.
                sample = physical_footprint(probe.pid)
                if sample:
                    footprints.append(sample["renderer_footprint_mib"])
    elif scene == "zoom":
        duration = 2300
        for delta in (-120, -120, 120, 120):
            page.mouse.wheel(0, delta)
            page.wait_for_timeout(200)
        page.wait_for_timeout(1500)
    else:
        raise ValueError(scene)
    data = page.evaluate("mvBench.stop()")
    counters = probe.metrics(before, (monotonic() - start) * 1000) if probe else {}
    if not data["focused"] or not hud_visible(page, scene == "idle"):
        raise RuntimeError(f"{scene}: lost focus or HUD")
    result = {source: summarize(data[source], duration - 200) for source in ("raf", "webgl")}
    if probe:
        result["resources"] = {**counters, **data["resources"]}
        if footprints:
            result["resources"].update(
                renderer_footprint_samples=len(footprints),
                renderer_footprint_median_mib=round(median(footprints), 1),
                renderer_footprint_p95_mib=sorted(footprints)[ceil(len(footprints) * 0.95) - 1],
            )
    return result


def pan_motion(frames, key):
    """Match the center patch along the expected direction of scenery movement."""
    from PIL import ImageChops
    dx, dy = {"w": (0, 1), "d": (-1, 0), "s": (0, -1), "a": (1, 0)}[key]
    # Leave time for easing at the previous corner and key-up at the next.
    if len(frames) < 2 or frames[-1][0] - frames[0][0] < 1600:
        raise RuntimeError(f"Incomplete Chrome screencast during {key}")
    steps, reverse = [], []
    for i, ((before, a), (now, b)) in enumerate(zip(frames, frames[1:]), 1):
        if now <= before:
            raise RuntimeError(f"Out-of-order frame {i} during {key}: {before} -> {now}")
        elapsed = now - frames[0][0]
        if not 260 < elapsed < 1760:
            continue
        ref = a.crop((24, 24, 172, 134))

        def cost(step):
            x, y = 24 + dx * step, 24 + dy * step
            diff = ImageChops.difference(ref, b.crop((x, y, x + 148, y + 110)))
            return sum(v * count for v, count in enumerate(diff.histogram())), abs(step)

        # Prefer zero for a featureless patch. Log suspect frames for visual review.
        step = min(range(-24, 25), key=cost)
        steps.append(step)
        if step < 0:
            reverse.append({"frame": i, "at_ms": round(elapsed), "gap_ms": round(now - before, 2),
                            "px": step, "error": round(cost(step)[0] / (148 * 110), 2)})
    if not steps or max(steps) <= 0:
        raise RuntimeError(f"No forward motion detected during {key}")
    return {"frames": len(frames), "pairs": len(steps), "still": steps.count(0),
            "max_step_px": max(steps), "reverse_candidates": reverse}


def check_pan(page):
    from PIL import Image
    cdp = page.context.new_cdp_session(page)
    frames = {key: [] for key in "wdsa"}

    # A synchronous CDP call inside its own listener can reorder callbacks or
    # outlive the session. Only acknowledge frames from the driving loop.
    pending = []
    size = None
    page.evaluate("mvBench.start()")
    cdp.on("Page.screencastFrame", lambda event: pending.append(event))
    cdp.send("Page.startScreencast", {"format": "jpeg", "quality": 88,
                                      "maxWidth": 1320, "maxHeight": 828})
    try:
        for key in frames:
            page.keyboard.down(key)
            deadline = monotonic() + 1.8
            while monotonic() < deadline:
                if not pending:
                    page.wait_for_timeout(3)
                    continue
                event = pending.pop(0)
                cdp.send("Page.screencastFrameAck", {"sessionId": event["sessionId"]})
                with Image.open(BytesIO(b64decode(event["data"]))) as image:
                    # Chrome's surface can have different dimensions from the CSS viewport.
                    if size is None:
                        size = image.size
                    if image.size != size or image.width < 196 or image.height < 158:
                        raise RuntimeError(f"Screencast size {image.size}, expected {size}")
                    x, y = image.width // 2, image.height // 2
                    patch = image.crop((x - 98, y - 79, x + 98, y + 79)).convert("L")
                    frames[key].append((event["metadata"]["timestamp"] * 1000, patch))
            page.keyboard.up(key)
    finally:
        cdp.send("Page.stopScreencast")
        cdp.detach()
    if not page.evaluate("mvBench.stop().focused") or not hud_visible(page, False):
        raise RuntimeError("Lost focus or HUD during pan check")
    return {k: pan_motion(batch, k) for k, batch in frames.items()}


def outdoors(page, direct, minute=False, inspect_pan=False, profile=False, idle_seconds=3):
    page.evaluate("mvBench.stalls = []")
    result = {}
    if not direct:
        page.evaluate("() => { performance.mark('bench:click'); }")
        page.mouse.click(200, 726)
        page.wait_for_function("performance.getEntriesByName('mv:slot_ready').length > 0", timeout=60000)
        result["slot_marks_ms"] = page.evaluate("""() => {
            const start = performance.getEntriesByName('bench:click')[0].startTime;
            return Object.fromEntries(performance.getEntriesByType('mark')
                .filter(m => m.name.startsWith('mv:'))
                .map(m => [m.name.slice(3), Math.round(m.startTime - start)]));
        }""")
    for step_idx in range(5):
        raf_turns = 10 if step_idx >= 3 else 4
        page.evaluate("""turns => new Promise(r => {
            const next = n => n <= 0 ? r() : requestAnimationFrame(() => next(n - 1));
            next(turns);
        })""", raf_turns)
        page.mouse.click(1090, 728)
        page.wait_for_timeout(600)
    # Advance the dialogue, then decline the optional guided stroll before timing manual pans.
    for attempt in range(8):
        page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())))")
        page.wait_for_timeout(1600 if attempt == 0 else 500)
        if hud_visible(page, True):
            break
        if attempt == 7:
            raise RuntimeError("No outdoor HUD after check-in dialogue")
        if stroll_choice_visible(page):
            page.mouse.click(1040, 516)
        else:
            page.mouse.click(800, 700)
    result["checkin_max_task_ms"] = page.evaluate("Math.max(0, ...mvBench.stalls)")
    page.mouse.move(780, 360)
    if inspect_pan:
        result["motion"] = check_pan(page)
        return result
    page.evaluate("profile => mvBench.observeCanvas(profile)", profile)
    probe = ProcessProbe(page) if profile else None
    try:
        for scene in ["idle", "pan", "replay", "zoom"] + (["sustained"] if minute else []):
            result[scene] = measure(page, scene, probe, idle_seconds)
    finally:
        if probe:
            probe.cdp.detach()
    return result


def title_timing(page, enter):
    page.wait_for_function("""() => {
        if (mvBench.contextLost) throw Error('WebGL context lost');
        return ['preview_ready','title_settled'].every(k => performance.getEntriesByName('mv:' + k).length);
    }""", timeout=240000)
    page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())))")
    memory = ProcessProbe(page)
    try:
        pids = memory.snapshot()
        rss = {"renderer_rss_mib": rss_mib(memory.pid), **physical_footprint(memory.pid),
               "gpu_process_rss_mib": sum(rss_mib(p) for p in pids if p != memory.pid)}
    finally:
        memory.cdp.detach()
    if enter:
        page.evaluate("() => { performance.mark('mv:enter'); }")
        page.keyboard.press("Enter")
        page.wait_for_function(
            "['mv:slot_ready', 'mv:slot_frame_ready'].every(k => performance.getEntriesByName(k).length > 0)",
            timeout=120000,
        )
        page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())))")
    data = page.evaluate("""() => ({
        marks: Object.fromEntries(performance.getEntriesByType('mark').filter(e => e.name.startsWith('mv:'))
            .map(e => [e.name.slice(3), Math.round(e.startTime)])), tasks: mvBench.tasks,
        links: mvBench.linkWait, lost: mvBench.contextLost, wasm: window._mvEngine.rtenv.HEAPU8?.byteLength
    })""")
    if data["lost"]:
        raise RuntimeError("WebGL context lost")
    marks = data["marks"]
    end = marks.get("enter", float("inf"))
    tasks = sorted((t for t in data["tasks"] if t[0] < end), key=lambda t: -t[1])
    links = [ms for t, ms in data["links"] if t < end]
    result = {**rss, "marks_ms": marks, "longest_tasks_ms": tasks[:10],
              "link_status_queries": len(links), "link_status_ms": round(sum(links), 1),
              "max_link_status_ms": round(max(links, default=0), 1),
              "max_task_ms": max((dt for _, dt in tasks), default=0)}
    if data.get("wasm"):
        result["wasm_capacity_mib"] = data["wasm"] / 1048576
    if enter:
        result["enter_to_slot_ms"] = marks["slot_ready"] - marks["enter"]
        if "slot_frame_ready" in marks:
            result["enter_to_frame_ms"] = marks["slot_frame_ready"] - marks["enter"]
            # Exclude links from the two extra animation frames used to drain the observer.
            entry_links = [ms for t, ms in data["links"] if end <= t <= marks["slot_frame_ready"]]
            result["enter_link_status_queries"] = len(entry_links)
            result["enter_link_status_ms"] = round(sum(entry_links), 1)
            result["enter_max_link_status_ms"] = round(max(entry_links, default=0), 1)
        result["enter_max_task_ms"] = max((dt for t, dt in data["tasks"] if t >= end), default=0)
    return result


def sample(context, url, args):
    context.add_init_script(path=PROBE)
    errors = []
    title = getattr(args, "title_only", False)
    row = {"entry": "title" if title else "selector"}

    def report_error(message):
        print(message, file=sys.stderr)
        errors.append(message)

    def open_page(user_args):
        page = context.new_page()
        page.on("pageerror", lambda error: report_error(str(error)))
        page.on("console", lambda msg: report_error(msg.text[:300]) if msg.type == "error" else None)
        session = context.new_cdp_session(page)
        if getattr(args, "cpu_rate", 1) > 1:
            session.send("Emulation.setCPUThrottlingRate", {"rate": args.cpu_rate})
            row["cpu_rate"] = args.cpu_rate
        session.send("Network.enable")
        session.send("Network.emulateNetworkConditions", {
            "offline": False, "latency": 40, "downloadThroughput": 6250000, "uploadThroughput": 1250000,
        })
        if user_args is None:
            return page
        page.add_init_script("""Object.defineProperty(window, '_mvEngine', {
            configurable: true, set(engine) {
                engine.config.args = %s;
                Object.defineProperty(window, '_mvEngine', {value: engine, writable: true});
            }
        });""" % json.dumps(user_args))
        return page

    for phase in ("cold", "warm"):
        # The default launch now opens the title sequence. Keep this benchmark on the selector.
        page = open_page(None if title else ["--", "--isle-save-select"])
        timing, display = load(page, url, phase == "warm")
        if errors:
            raise RuntimeError(f"{phase}: {errors}")
        if title:
            if not page.evaluate("performance.getEntriesByName('mv:title_mounted').length > 0"):
                raise RuntimeError("Default title did not mount")
            row[phase + "_title"] = title_timing(page, phase == "warm")
        else:
            check_selector(page)
        if display["dpr"] != args.dpr or (phase == "warm" and display != row["display"]):
            raise RuntimeError(f"{phase}: unexpected display or build: {display}")
        row["display"] = display
        row.update({f"{phase}_{key}": value for key, value in timing.items()})
        if phase == "cold":
            page.close()

    if title:
        page.close()
        if errors:
            raise RuntimeError(errors)
        return row
    row["selector_rss_mib"] = renderer_rss(page)
    direct = args.seed is not None
    if direct:
        # New-slot clicks generate a fresh seed inside Main. Go directly to
        # slot_1 in a separate page to keep the startup pair unchanged.
        page.close()
        user_args = ["--", "--isle-slot=slot_1", f"--isle-seed={args.seed}",
                     f"--isle-sim-utc={args.sim_utc}", "--isle-hemi=north"]
        page = open_page(user_args)
        timing, direct_display = load(page, url, True)
        if direct_display != row["display"] or not page.evaluate(
                "args => args.every(arg => _mvEngine.config.args.includes(arg))", user_args):
            raise RuntimeError("Unexpected display, build or Godot arguments on the check-in page")
        row.update(seed=args.seed, sim_utc=args.sim_utc)
        row.update({f"direct_{key}": value for key, value in timing.items()})
    if not args.startup_only:
        if args.play_cpu_rate > 1:
            throttle = context.new_cdp_session(page)
            throttle.send("Emulation.setCPUThrottlingRate", {"rate": args.play_cpu_rate})
        row["play_cpu_rate"] = max(args.play_cpu_rate, getattr(args, "cpu_rate", 1))
        row.update(outdoors(page, direct, args.minute, args.check_pan,
                            getattr(args, "profile", False), getattr(args, "idle_seconds", 3)))
        row["outdoor_rss_mib"] = renderer_rss(page)
    page.close()
    if errors:
        raise RuntimeError(errors)
    return row


def main():
    from playwright.sync_api import sync_playwright
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", action="store_true", help="Sample outdoor process and rendering counters")
    parser.add_argument("--cpu-rate", type=int, default=1, help="Chromium CPU slowdown from navigation onward")
    parser.add_argument("--idle-seconds", type=int, default=3, help="Length of initial outdoor idle sample")
    parser.add_argument("--play-cpu-rate", type=int, default=1,
                        help="Chromium CPU slowdown factor after load, from check-in through outdoor play")
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--dpr", type=int, choices=(1, 2), default=1)
    parser.add_argument("--dist", type=Path, default=DIST)
    parser.add_argument("--seed", type=int, help="Open a fixed-seed check-in page after the startup pair")
    parser.add_argument("--sim-utc", type=int, help="Fixed UTC seconds with --seed (default 1798257600)")
    parser.add_argument("--chromium", help="Path to a full Chromium executable")
    parser.add_argument("--host", default="127.0.0.1", help="Loopback address for the local release HTTP server")
    parser.add_argument("--headed", action="store_true", help="Use a visible browser on the target display")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--title-only", action="store_true", help="Cold and warm default title launches only")
    mode.add_argument("--startup-only", action="store_true", help="End before check-in and camera movement")
    mode.add_argument("--minute", action="store_true", help="Continue the outdoor camera route for 60 seconds")
    mode.add_argument("--check-pan", action="store_true", help="Check composited scenery for reverse motion")
    args = parser.parse_args()
    if args.cpu_rate < 1 or (args.cpu_rate != 1 and args.play_cpu_rate != 1):
        parser.error("Use one positive CPU slowdown factor at a time")
    if args.title_only:
        if args.seed is not None:
            parser.error("--title-only uses the default launch without --seed")
        args.startup_only = True
    if args.idle_seconds < 1 or ((args.profile or args.idle_seconds != 3) and (args.startup_only or args.check_pan)):
        parser.error("--profile and --idle-seconds >= 1 require outdoor timing")
    if args.runs < 1 or not (args.dist / "chunks-manifest.json").is_file():
        parser.error("Require --runs >= 1 and a built Web release")
    if args.play_cpu_rate < 1 or (args.startup_only and args.play_cpu_rate != 1):
        parser.error("--play-cpu-rate must be positive and requires gameplay")
    if args.sim_utc is not None and (args.seed is None or args.sim_utc < 1):
        parser.error("--sim-utc requires --seed and positive UTC seconds")
    if args.sim_utc is None:
        args.sim_utc = 1798257600
    rows = []
    handler = partial(ReleaseHandler, directory=str(args.dist))
    channel = None if args.chromium else "chromium"
    with ThreadingHTTPServer((args.host, 0), handler) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            for i in range(args.runs):
                # Incognito may not retain large .gzp entries.
                with pw.chromium.launch_persistent_context(
                    "", channel=channel, executable_path=args.chromium, args=["--enable-gpu"],
                    viewport=VIEWPORT, device_scale_factor=args.dpr, headless=not args.headed,
                ) as context:
                    row = sample(context, f"http://{args.host}:{server.server_port}/", args)
                    rows.append(row)
                    print(json.dumps({"run": i + 1, "headed": args.headed, "chrome": context.browser.version,
                                      "system": platform.platform(), **row}), flush=True)
        finally:
            server.shutdown()
    for key, value in rows[0].items():
        if isinstance(value, (int, float)) and key not in ("seed", "sim_utc"):
            values = [row[key] for row in rows]
            print(f"{key}: {median(values)} [{min(values)}, {max(values)}]")
    if len(rows) > 1 and not args.startup_only and not args.check_pan:
        scenes = ["idle", "pan", "replay", "zoom"]
        if args.minute:
            scenes.append("sustained")
        for scene in scenes:
            for source in ("raf", "webgl"):
                for key in ("fps", "low_1pct_fps", "p50_ms", "p95_ms", "p99_ms", "max_ms", "over_25ms", "over_50ms"):
                    values = [row[scene][source][key] for row in rows]
                    print(f"{scene}.{source}.{key}: {median(values)} [{min(values)}, {max(values)}]")


if __name__ == "__main__":
    main()
