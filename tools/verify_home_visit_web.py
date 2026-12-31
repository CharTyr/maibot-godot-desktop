"""Run with uv run --with playwright; exports a temporary Web project, never the user's saves."""
import argparse
import functools
import http.server
import os
import shutil
import subprocess
import tempfile
import threading
from pathlib import Path

from playwright.sync_api import sync_playwright

import build_web_pages as web


def export(root, godot, templates):
    project = root / "project"
    out = root / "site"
    out.mkdir()
    web._write_runtime_config(out, "", False, required_chunk_files=[])
    shutil.copytree(web.GODOT_PROJECT, project, ignore=shutil.ignore_patterns(".godot", "export_presets.cfg"))
    shutil.copyfile(project / "tools/home_visit_web_probe.gd", project / "probe.gd")
    (project / "probe.tscn").write_text('[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://probe.gd" id="1"]\n[node name="Probe" type="Node"]\nscript = ExtResource("1")\n')
    cfg = project / "project.godot"
    cfg.write_text(cfg.read_text().replace('run/main_scene="uid://maivalleyv3main"', 'run/main_scene="res://probe.tscn"')
                   .replace('run/main_scene.web="res://scenes/web_boot.tscn"\n', ''))
    preset = web._build_export_presets_cfg(out / "index.html", web.DEFAULT_SHELL_HTML,
                                           templates / "web_nothreads_release.zip", templates / "web_nothreads_debug.zip")
    (project / "export_presets.cfg").write_text(preset)
    env = web._prepare_isolated_export_env(templates, templates.name, root / "env")
    for args in [["--import"], ["--export-release", "Web", str(out / "index.html")]]:
        subprocess.run([godot, "--headless", "--audio-driver", "Dummy", "--path", str(project), *args],
                       env=env, stdout=subprocess.DEVNULL, timeout=120, check=True)
    js = out / "index.js"
    assert web._patch_exported_index_js(js)
    # Delay the real IDBFS pass, including engine autosync, not just its notification.
    source = js.read_text()
    anchor = "return origSync.call(GodotFS);"
    assert source.count(anchor) == 1
    js.write_text(source.replace(anchor, """
      if(window.testSync==='fail') return 'injected failure';
      if(window.testSync==='delay') return new Promise(resolve=>{
        window.releaseSync=async ()=>{
          window.testSync='';
          const start=performance.now();
          const error=await origSync.call(GodotFS);
          window.syncElapsed=performance.now()-start;
          resolve(error);
        };
      });
      return origSync.call(GodotFS);
    """))
    return out


def check(browser, url):
    ctx = browser.new_context()
    errors = []

    def boot():
        nonlocal page
        page = ctx.new_page()
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.on("console", lambda m: print("WEB", m.text[:400]) if m.type in ["error","warning"] else None)
        page.goto(url)
        page.wait_for_function("window.probeState || window.probeError", timeout=60000)
        assert not page.evaluate("window.probeError")
        page.wait_for_function("!window._mvSavePending")
        return state()

    def state():
        return page.evaluate("JSON.parse(window.probeState)")

    def cmd(name):
        page.evaluate("name=>window.probeCommand=name", name)
        page.wait_for_function("window.probeCommand === ''")
        return state()

    def hold(kind):
        page.evaluate("kind=>window.testSync=kind", kind)

    def release():
        page.wait_for_function("!!window.releaseSync")
        page.evaluate("window.releaseSync()")
        page.wait_for_function("!window._mvSavePending")
        print("IDBFS sync ms", round(page.evaluate("window.syncElapsed"), 2))

    page = None
    initial = boot()
    second = ctx.new_page()
    second.goto(url)
    second.wait_for_function("window._mvBootError || window.probeState")
    assert second.evaluate("""() => window._mvBootError.includes('另一个标签页') &&
        !window._mvEngine && !window._mvReady && !window._mvSaveDropEnabled""")
    second.close()
    print("PASS second tab blocked before IDBFS initialization")
    hold("delay")
    assert cmd("reserve")["pending"] == ["order"]
    assert not cmd("retry")["frames"]
    release()
    page.wait_for_function("JSON.parse(probeState).frames.includes('shop_buy_req')")
    assert state()["money"] == initial["money"] - 500
    hold("fail")
    cmd("settle")
    page.wait_for_function("window._mvSaveFailed")
    assert "home_receipt_ack" not in cmd("settle")["frames"]
    page.close()
    recovered = boot()
    assert recovered["pending"] == ["order"] and recovered["items"] == initial["items"], recovered
    print("PASS real IndexedDB: reservation durable before send, failed delivery retained on tab close")
    hold("delay")
    assert not cmd("settle")["frames"]
    release()
    page.wait_for_function("JSON.parse(probeState).frames.includes('home_receipt_ack')")
    page.close()
    delivered = boot()
    assert delivered["items"] == initial["items"] + 1 and not delivered["pending"], delivered
    assert cmd("settle")["items"] == delivered["items"]
    print("PASS approved delivery survives reopen, no duplicated item")
    hold("delay")
    sale = cmd("host")
    assert sale["stock"] == delivered["stock"] - 1 and "shop_buy_ack" not in sale["frames"], sale
    assert "shop_buy_ack" not in cmd("replay")["frames"]
    page.close()
    restored = boot()
    assert restored["stock"] == delivered["stock"] and not restored["ledger"], restored
    hold("delay")
    approved = cmd("host")
    assert not approved["frames"]
    sold = set(restored["units"]) - set(approved["units"])
    assert len(sold) == 1
    release()
    page.wait_for_function("JSON.parse(probeState).frames.includes('shop_buy_ack')")
    page.close()
    committed = boot()
    assert committed["ledger"] == 1 and sold.isdisjoint(committed["units"]), (committed, sold)
    assert cmd("replay")["stock"] == committed["stock"]
    print("PASS host close before durability cannot approve; committed replay does not debit twice")
    hold("delay")
    prior = state()["frames"]
    cmd("reserve")
    cmd("switch")
    release()
    assert state()["frames"] == prior
    print("PASS room switch drops stale send")
    page.close()
    before = boot()
    hold("delay")
    page.evaluate("window._mvKernelLifecycleCb=null")
    staged = cmd("gifts")
    assert not page.evaluate("window.probeError"), page.evaluate("window.probeError")
    assert len(staged["escrow"]) == 1 and staged["reserved"] == ["d_web"], staged
    release()
    assert not {"item_drop","item_claim"}.intersection(state()["frames"])
    page.close()
    after = boot()
    assert after["escrow"] == staged["escrow"] and after["reserved"] == ["d_web"], after
    refunded = cmd("recover_gifts")
    assert not refunded["escrow"] and not refunded["reserved"] and refunded["apples"] == before["apples"]+1, refunded
    page.wait_for_function("!window._mvSavePending")
    page.close()
    again = boot()
    assert not again["escrow"] and not again["reserved"] and again["apples"] == refunded["apples"], again
    print("PASS Web close after gift escrow and claim reservation before send, two boots")
    ctx.close()
    assert not errors, errors


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default=os.getenv("GODOT_BIN", "godot"))
    parser.add_argument("--templates", type=Path, required=True)
    parser.add_argument("--chrome")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="mv-home-idb-") as tmp:
        out = export(Path(tmp), args.godot, args.templates.resolve())
        handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(out))
        with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            browser = pw.chromium.launch(executable_path=args.chrome, args=["--enable-unsafe-swiftshader"])
            try:
                check(browser, f"http://127.0.0.1:{server.server_port}/index.html")
            finally:
                browser.close()
                server.shutdown()


if __name__ == "__main__":
    main()
