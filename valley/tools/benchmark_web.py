#!/usr/bin/env python3
"""Measure local Web release startup and outdoor camera motion (macOS/Linux).

Build with build_web_pages.py first. Requires Playwright, Chromium and Pillow.
Each run uses a fresh browser; no personal save or external service is needed.
"""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
import json
from math import ceil
from pathlib import Path
from statistics import median
import subprocess
from threading import Thread

from PIL import Image
from playwright.sync_api import sync_playwright

DIST = Path(__file__).resolve().parents[1] / "web-dist"


class ReleaseHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        # Mirror the release's long-lived fingerprinted chunks, not http.server defaults.
        cache = "public, max-age=31536000, immutable" if self.path.startswith("/chunks/") else "no-cache"
        self.send_header("Cache-Control", cache)
        super().end_headers()

    def log_message(self, *args):
        pass


def renderer_rss(browser_cdp):
    processes = browser_cdp.send("SystemInfo.getProcessInfo")["processInfo"]
    pids = [str(p["id"]) for p in processes if p["type"] == "renderer"]
    rss = subprocess.check_output(["ps", "-o", "rss=", "-p", ",".join(pids)], text=True)
    return round(max(map(int, rss.split())) / 1024, 1)


def load(page, url, warm):
    page.goto(url, wait_until="domcontentloaded")
    page.wait_for_function("window.benchFrame > 0", timeout=90000)
    page.wait_for_selector("#mv-loader", state="detached")
    first, chunks = page.evaluate("""() => [window.benchFrame,
        performance.getEntriesByType('resource').filter(e => e.name.includes('/chunks/'))
            .map(e => [e.responseEnd, e.transferSize])]""")
    if not chunks or any((size == 0) != warm for _, size in chunks):
        raise RuntimeError(f"Unexpected chunk cache state: {chunks}")
    return round(first), round(max(end for end, _ in chunks)), sum(size for _, size in chunks)


def check_hud(page, following):
    # The heart proves the dialogue is gone; the green follow key clears on manual pan.
    hud = Image.open(BytesIO(page.screenshot(clip={"x": 0, "y": 0, "width": 250, "height": 70})))
    r, g, b = hud.getpixel((152, 40))[:3]
    fr, fg, fb = hud.getpixel((210, 28))[:3]
    if r - g < 60 or (fg - fr > 40) != following:
        raise RuntimeError(f"Unexpected HUD or camera state: heart={r,g,b}, follow={fr,fg,fb}")


def outdoors(page):
    page.evaluate("""() => {
        window.stalls = [];
        new PerformanceObserver(list => {
            for (const task of list.getEntries()) stalls.push(task.duration);
        }).observe({entryTypes: ['longtask']});
    }""")
    page.mouse.click(200, 726)  # New homestead, then all five default check-in pages.
    page.wait_for_timeout(1000)
    for _ in range(5):
        page.evaluate("() => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(() => r())))")
        page.mouse.click(1090, 728)
        page.wait_for_timeout(600)
    page.wait_for_timeout(1600)
    for _ in range(2):
        page.mouse.click(800, 700)
        page.wait_for_timeout(1800)
    check_hud(page, True)
    checkin_stall = page.evaluate("Math.max(0, ...stalls)")
    page.evaluate("""() => {
        window.framesMs = [];
        function frame(t) {
            framesMs.push(t);
            window.frameId = requestAnimationFrame(frame);
        }
        window.frameId = requestAnimationFrame(frame);
    }""")
    for key in "wdsa":
        page.keyboard.down(key)
        page.wait_for_timeout(1800)
        page.keyboard.up(key)
    stamps = page.evaluate("() => { cancelAnimationFrame(frameId); return framesMs; }")
    check_hud(page, False)
    gaps = sorted(b - a for a, b in zip(stamps, stamps[1:]))
    if not gaps or stamps[-1] - stamps[0] < 7000:
        raise RuntimeError("Incomplete camera sample")
    return {"checkin_max_task_ms": checkin_stall,
            "pan_p95_ms": round(gaps[ceil(len(gaps) * .95) - 1], 1),
            "pan_max_ms": round(gaps[-1], 1), "pan_over_25ms": sum(g > 25 for g in gaps),
            "pan_intervals": len(gaps)}


def sample(context, url):
    context.add_init_script("""requestAnimationFrame(function ready() {
        if (window._mvFirstFrameReady) window.benchFrame = performance.now();
        else requestAnimationFrame(ready);
    })""")
    browser_cdp = context.browser.new_browser_cdp_session()
    errors = []
    row = {}
    for warm in (False, True):
        page = context.new_page()
        page.on("pageerror", lambda error: errors.append(str(error)))
        session = context.new_cdp_session(page)
        session.send("Network.enable")
        session.send("Network.emulateNetworkConditions", {
            "offline": False, "latency": 40, "downloadThroughput": 6250000, "uploadThroughput": 1250000,
        })
        first, end, wire = load(page, url, warm)
        if warm:
            row.update(warm_ms=first, warm_chunk_bytes=wire)
        else:
            row.update(cold_ms=first, cold_chunk_end_ms=end, cold_chunk_bytes=wire,
                       cold_tail_ms=first - end, selector_rss_mib=renderer_rss(browser_cdp))
            row.update(outdoors(page))
            row["outdoor_rss_mib"] = renderer_rss(browser_cdp)
        page.close()
    if errors:
        raise RuntimeError(errors)
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--chromium", help="Path to a full Chromium executable")
    args = parser.parse_args()
    if args.runs < 1 or not (DIST / "chunks-manifest.json").is_file():
        parser.error("Require --runs >= 1 and a built valley/web-dist")
    rows = []
    handler = partial(ReleaseHandler, directory=str(DIST))
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            for i in range(args.runs):
                # Use a temporary disk profile: incognito may not retain large .gzp entries.
                with pw.chromium.launch_persistent_context(
                    "", channel="chromium", executable_path=args.chromium, args=["--enable-gpu"],
                    viewport={"width": 1320, "height": 828}, device_scale_factor=1,
                ) as context:
                    row = sample(context, f"http://127.0.0.1:{server.server_port}/")
                    rows.append(row)
                    print(json.dumps({"run": i + 1, "chrome": context.browser.version, **row}), flush=True)
        finally:
            server.shutdown()
    for key in rows[0]:
        values = [row[key] for row in rows]
        print(f"{key}: {median(values)} [{min(values)}, {max(values)}]")


if __name__ == "__main__":
    main()
