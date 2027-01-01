"""Exercise cached dependency analysis against an actual single-threaded Web export."""
import argparse
import json
import shutil
import subprocess
import sys
import tempfile
import zipfile
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_web_pages as web

LIBRARY = """extends RefCounted
signal delivered(amount: int)

const VALUE = 7
var received := 0

func receive(amount: int = VALUE) -> void:
    received = amount

class Nested:
    func value() -> int:
        return VALUE

static func typed(x: int = VALUE) -> int:
    var values := [
        x,
        2,
]
    return values[0] * values[1]

static func compact() -> int: return 3

static func inferred():
    return 5

static func closure() -> int:
    var f := func(n: int) -> int:
        return n + VALUE
    return f.call(2)

static func delayed(tree: SceneTree) -> int:
    await tree.process_frame
    return 11

{labels}

static func literals() -> Array:
    return [LABEL_0, LABEL_256, &"海港", ^"pier/seat", 0x100000001, -3.125, is_nan(NAN)]

static func final_member() -> int:
    return 13
""".format(
    # Exercise both identifier and constant table indices above one byte.
    labels="\n".join(f'const LABEL_{i} = "岛屿{i}"' for i in range(257))
)

CALLER = """extends RefCounted
const Lib = preload("res://dep.gd")

static func check_signatures() -> bool:
    var receiver := Lib.new()
    var callback: Callable = receiver.receive
    var event: Signal = receiver.delivered
    callback.call()
    if receiver.received != Lib.VALUE or event.connect(callback) != OK:
        return false
    event.emit(42)
    if receiver.received != 42:
        return false
    var method_ok := false
    for method in receiver.get_method_list():
        if method.name == &"receive":
            method_ok = method.args.size() == 1 and method.args[0].type == TYPE_INT and method.default_args == [Lib.VALUE]
    for info in receiver.get_signal_list():
        if info.name == &"delivered":
            return method_ok and info.args.size() == 1 and info.args[0].type == TYPE_INT
    return false

static func run(tree: SceneTree) -> Array:
    var result: int = Lib.typed()
    var nested := Lib.Nested.new()
    var delayed: int = await Lib.delayed(tree)
    return [result, Lib.typed(4), nested.value(), Lib.compact(), Lib.inferred(), Lib.closure(), delayed, Lib.final_member()]
"""

MAIN = """extends Node

func _ready() -> void:
    var pin = load("res://dep.gd")
    var caller = load("res://caller.gd")
    if not pin.can_instantiate() or not caller.can_instantiate():
        push_error("Dependency or caller failed to compile")
        return
    if not caller.check_signatures():
        push_error("Callable, signal or reflection mismatch")
        return
    var literals = pin.literals()
    var expected := ["岛屿0", "岛屿256", &"海港", ^"pier/seat", 4294967297, -3.125, true]
    if literals != expected or typeof(literals[2]) != TYPE_STRING_NAME or typeof(literals[3]) != TYPE_NODE_PATH:
        push_error("Binary token mismatch")
        return
    var values = await caller.run(get_tree())
    if values != [14, 8, 7, 3, 5, 9, 11, 13]:
        push_error("Unexpected function results %s" % [values])
        return
    var pins := []
    for path in SCRIPT_PATHS:
        var script = load(path)
        if script == null or not script.can_instantiate():
            push_error("Cannot instantiate " + path)
            return
        pins.append(script)
    print("MV_DEPENDENCIES_OK ", pins.size())
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--template", type=Path, required=True)
    parser.add_argument("--chromium")
    args = parser.parse_args()
    if not args.template.is_file():
        parser.error("Expected a Web template zip")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        project, dist = root / "project", root / "dist"
        dist.mkdir()
        shutil.copytree(web.GODOT_PROJECT, project, ignore=shutil.ignore_patterns(".godot", "tools"))
        paths = sorted("res://" + p.relative_to(project).as_posix() for p in (project / "scripts").rglob("*.gd"))
        config = project / "project.godot"
        original = 'run/main_scene.web="res://scenes/web_boot.tscn"'
        if not paths or original not in config.read_text():
            raise RuntimeError("Expected game scripts and the Web boot scene")
        config.write_text(config.read_text().replace(original, 'run/main_scene.web="res://probe.tscn"'))
        (project / "probe.tscn").write_text(
            '[gd_scene format=3]\n[ext_resource type="Script" path="res://probe.gd" id="1"]\n'
            '[node name="Probe" type="Node"]\nscript = ExtResource("1")\n')
        for name, src in [("dep", LIBRARY), ("caller", CALLER), ("probe", MAIN.replace("SCRIPT_PATHS", json.dumps(paths)))]:
            (project / (name + ".gd")).write_text(src)
        target = dist / "index.html"
        templates = web.ensure_web_templates(
            "4.7.2-stable", root / "cache", custom_template_url=args.template.resolve().as_uri())
        (project / "export_presets.cfg").write_text(web._build_export_presets_cfg(
            target, web.DEFAULT_SHELL_HTML, templates / "web_nothreads_release.zip"))
        env = web._prepare_isolated_export_env(templates, "4.7.2.stable", root)
        for step in (["--import", "--quit"], ["--export-release", "Web", str(target)]):
            run = subprocess.run([args.godot, "--headless", "--path", str(project), *step],
                                 env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            if run.returncode or "SCRIPT ERROR" in run.stdout:
                raise RuntimeError(run.stdout[-2000:])
        with zipfile.ZipFile(args.template) as template:
            if template.read("godot.wasm") != (dist / "index.wasm").read_bytes():
                raise RuntimeError("Export used a different Web template")
        web.finalize_web_dist(dist)
        handler = partial(SimpleHTTPRequestHandler, directory=str(dist))
        with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
            Thread(target=server.serve_forever, daemon=True).start()
            with pw.chromium.launch(executable_path=args.chromium, args=["--enable-gpu"]) as browser:
                page = browser.new_page()
                errors = []
                page.on("pageerror", lambda err: errors.append(str(err)))
                page.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
                try:
                    with page.expect_console_message(
                        predicate=lambda m: "MV_DEPENDENCIES_OK" in m.text or m.type == "error",
                        timeout=90000,
                    ) as msg:
                        page.goto(f"http://127.0.0.1:{server.server_port}/")
                    if errors or msg.value.text.strip() != f"MV_DEPENDENCIES_OK {len(paths)}":
                        raise RuntimeError((errors[:5], msg.value.text))
                    print(msg.value.text)
                finally:
                    server.shutdown()


if __name__ == "__main__":
    main()
