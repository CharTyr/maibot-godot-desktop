"""Exercise cached dependency analysis in a Web export or macOS release template."""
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

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_web_pages as web

LIBRARY = """extends RefCounted
signal delivered(amount: int)

enum Mode {{ CALM = 3, BREEZE = 9 }}
const VALUE = 7
var received := 0

func receive(amount: int = VALUE) -> void:
    received = amount

func accumulate(value: Variant, step: int = VALUE) -> int:
    # Mix member, stack and constant addresses. The dynamic operator caches its
    # specialization in the expanded instruction stream after the first call.
    for i in range(3):
        if i != 1:
            received += int(value + step)
    return received

static func wide_jump(take_branch: bool) -> int:
    var result := 1
    if take_branch:
{wide_body}
    return result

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

static func stream_nested_lambda(base: int) -> int:
    const LOCAL_STEP := 4
    var acc := base + LOCAL_STEP
    var outer := func(x: int) -> int:
        var inner := func(y: int) -> int:
            return acc + x + y
        return inner.call(2)
    return outer.call(3) + _forward_deferred(1)

static func _forward_deferred(v: int) -> int:
    var res := 0
    match v:
        1:
            res = VALUE + 1
        _:
            res = 0
    return res

static func delayed(tree: SceneTree) -> int:
    await tree.process_frame
    return 11

{labels}

static func literals() -> Array:
    return [LABEL_0, LABEL_256, &"海港", ^"pier/seat", 0x100000001, -3.125, is_nan(NAN)]

static func final_member() -> int:
    return 13
""".format(
    # A jump beyond 14 index bits must stay in the full-width representation.
    wide_body="\n".join(["        result += 1"] * 4096),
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
    var enum_sum: int = Lib.Mode.CALM + Lib.Mode.BREEZE + int(HORIZONTAL_ALIGNMENT_CENTER) + int(OK)
    return [result, Lib.typed(4), nested.value(), Lib.compact(), Lib.inferred(), Lib.closure(), delayed, Lib.final_member(), enum_sum, Lib.stream_nested_lambda(10)]
"""

UNCOMPILED_DEP = """extends RefCounted
enum Tag { A = 2, B = 5 }
static func with_lambda(base: int) -> int:
    var f := func(x: int) -> int:
        return x + Tag.B
    return f.call(base)
static func untyped_dep():
    return Tag.A * 4
"""

UNCOMPILED_CALLER = """extends RefCounted
const UDep = preload("res://uncompiled_dep.gd")
static func check() -> Array:
    return [UDep.with_lambda(10), UDep.untyped_dep(), UDep.Tag.B]
"""

CYC_A = """extends RefCounted
class_name ProbeCycA
static func val(peer: ProbeCycB = null) -> int:
    return (1 + ProbeCycB.leaf()) if peer == null else 0
static func leaf() -> int:
    return 10
"""

CYC_B = """extends RefCounted
class_name ProbeCycB
static func val(peer: ProbeCycC = null) -> int:
    return (2 + ProbeCycC.leaf()) if peer == null else 0
static func leaf() -> int:
    return 20
"""

CYC_C = """extends RefCounted
class_name ProbeCycC
static func val(peer: ProbeCycA = null) -> int:
    return (3 + ProbeCycA.leaf()) if peer == null else 0
static func leaf() -> int:
    return 30
"""

MAIN = """extends Node

func _check_trimmed_modules() -> bool:
    # 1. Preserve the editor's mixed-script text shaping in release builds.
    var ts := TextServerManager.get_primary_interface()
    if ts == null or not ts.has_feature(TextServer.FEATURE_SHAPING) or ts.get_class() != "TextServerAdvanced":
        push_error("Missing TextServerAdvanced shaping support: %s" % [ts.get_class() if ts != null else "null"])
        return false
    const OTF_FONT := "res://assets/fonts/fusion-pixel-12px-zh_hans.otf"
    var font := load(OTF_FONT if ResourceLoader.exists(OTF_FONT) else "res://assets/fonts/fusion-pixel-12px-zh_hans.ttf") as FontFile
    if font == null:
        push_error("Failed to load FontFile")
        return false
    var fvar := FontVariation.new()
    fvar.base_font = font
    var sz := fvar.get_string_size("海湾岛屿 MaiValley 123!", HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
    if sz.x <= 40.0 or sz.y <= 8.0:
        push_error("FontFile string metrics invalid: %s" % [sz])
        return false
    var te := TextEdit.new()
    te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
    te.add_theme_font_override("font", fvar)
    te.add_theme_font_size_override("font_size", 12)
    te.size = Vector2(96, 64)
    te.text = "海湾晨风吹过木质栈桥与绿色草坪，居民正在码头发呆。"
    add_child(te)
    te.queue_free()

    # 2. mbedTLS Crypto / CryptoKey (RSA-2048 harbor identity)
    var crypto := Crypto.new()
    var key := crypto.generate_rsa(2048)
    if key == null:
        push_error("Crypto RSA-2048 generation failed")
        return false
    var digest := "maivalley-web-probe".sha256_buffer()
    var sig := crypto.sign(HashingContext.HASH_SHA256, digest, key)
    if sig.is_empty() or not crypto.verify(HashingContext.HASH_SHA256, digest, sig, key):
        push_error("Crypto RSA-2048 sign/verify failed")
        return false

    # 3. Pure-GDScript validators (RegEx/PCRE2 is pruned from slim Web templates)
    if ValleyCatalog.sanitize_block_id("wood_chair_01") != "wood_chair_01" or ValleyCatalog.sanitize_block_id("bad-id!") != "":
        push_error("ValleyCatalog.sanitize_block_id mismatch")
        return false

    # 4. WebSocketPeer + TLSOptions
    var ws := WebSocketPeer.new()
    var tls := TLSOptions.client()
    if ws == null or tls == null:
        push_error("WebSocketPeer or TLSOptions failed")
        return false

    # 5. Ogg Vorbis audio stream + WebP .ctex texture + pre-imported .scn + Zstd + Geometry2D + 3D physics
    var ogg := load("res://assets/ambience/ocean_surf.ogg") as AudioStreamOggVorbis
    if ogg == null or ogg.get_length() <= 1.0:
        push_error("AudioStreamOggVorbis load failed")
        return false
    var tex := load("res://assets/ui/maivalley_icon.png") as Texture2D
    if tex == null or tex.get_width() <= 0 or tex.get_image() == null:
        push_error("WebP .ctex Texture2D load failed")
        return false
    var img := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
    if img == null or img.get_width() != 8:
        push_error("Image.create failed")
        return false
    var raw := "maivalley-zstd-check".repeat(32).to_utf8_buffer()
    var zcomp := raw.compress(FileAccess.COMPRESSION_ZSTD)
    if zcomp.is_empty() or zcomp.decompress(raw.size(), FileAccess.COMPRESSION_ZSTD) != raw:
        push_error("Zstd compress/decompress failed")
        return false
    var p1 := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
    var p2 := PackedVector2Array([Vector2(2, 2), Vector2(6, 2), Vector2(6, 6), Vector2(2, 6)])
    var inter := Geometry2D.intersect_polygons(p1, p2)
    if inter.is_empty():
        push_error("Geometry2D.intersect_polygons failed")
        return false
    var body := StaticBody3D.new()
    var shape := CollisionShape3D.new()
    shape.shape = BoxShape3D.new()
    body.add_child(shape)
    add_child(body)
    body.queue_free()

    # 6. Retained UI / 3D / Audio classes (guard against accidental .gdbuild pruning)
    # LineEdit & TextEdit depend on PopupMenu for context menus; verify get_menu() + layout sizing do not trap.
    var le := LineEdit.new()
    add_child(le)
    var le_menu := le.get_menu()
    if le_menu == null or le_menu.get_contents_minimum_size().x <= 0.0:
        le.queue_free()
        push_error("LineEdit PopupMenu context menu failed")
        return false
    var te_menu_host := TextEdit.new()
    add_child(te_menu_host)
    var te_menu := te_menu_host.get_menu()
    if te_menu == null or te_menu.get_contents_minimum_size().x <= 0.0:
        le.queue_free()
        te_menu_host.queue_free()
        push_error("TextEdit PopupMenu context menu failed")
        return false
    le.queue_free()
    te_menu_host.queue_free()
    var kept_nodes: Array[Node] = [
        ScrollContainer.new(),
        Sprite3D.new(), Label3D.new(), AudioStreamPlayer3D.new(),
    ]
    if not OS.has_feature("web") and ClassDB.class_exists(&"FileDialog"):
        kept_nodes.append(ClassDB.instantiate(&"FileDialog") as Node)
    for node in kept_nodes:
        if node == null:
            push_error("Failed to instantiate retained class")
            return false
        node.free()
    var fx_list: Array[AudioEffect] = [
        AudioEffectCompressor.new(), AudioEffectEQ6.new(),
        AudioEffectLowPassFilter.new(), AudioEffectPanner.new(), AudioEffectReverb.new(),
    ]
    if fx_list.size() != 5:
        push_error("AudioEffect instantiation failed")
        return false
    var tw := create_tween()
    tw.kill()
    return true

func _ready() -> void:
    var pin = load("res://dep.gd")
    var caller = load("res://caller.gd")
    if not pin.can_instantiate() or not caller.can_instantiate():
        push_error("Dependency or caller failed to compile")
        return
    if not caller.check_signatures():
        push_error("Callable, signal or reflection mismatch")
        return
    var counter = pin.new()
    if counter.accumulate(2) != 18 or counter.accumulate(3.5, 1) != 26:
        push_error("Repeated bytecode execution mismatch")
        return
    if pin.wide_jump(false) != 1 or pin.wide_jump(true) != 4097:
        push_error("Wide bytecode jump mismatch")
        return
    if not _check_trimmed_modules():
        return
    var literals = pin.literals()
    var expected := ["岛屿0", "岛屿256", &"海港", ^"pier/seat", 4294967297, -3.125, true]
    if literals != expected or typeof(literals[2]) != TYPE_STRING_NAME or typeof(literals[3]) != TYPE_NODE_PATH:
        push_error("Binary token mismatch")
        return
    var values = await caller.run(get_tree())
    if values != [14, 8, 7, 3, 5, 9, 11, 13, 13, 27]:
        push_error("Unexpected function results %s" % [values])
        return
    # Exercise uncompiled .gdc dependency view (caller loaded before dep) + lambda/enum/untyped mix.
    var ucaller = load("res://uncompiled_caller.gd")
    if ucaller == null or not ucaller.can_instantiate() or ucaller.check() != [15, 8, 5]:
        push_error("Uncompiled dependency view mismatch")
        return
    # Exercise 3-node cyclic dependency chain loaded in non-topological order + reload (ReloadParserGuard safety).
    var cyc_a = load("res://cyc_a.gd")
    var cyc_b = load("res://cyc_b.gd")
    var cyc_c = load("res://cyc_c.gd")
    if cyc_a == null or cyc_b == null or cyc_c == null:
        push_error("Cyclic scripts failed to load")
        return
    if [cyc_a.val(), cyc_b.val(), cyc_c.val()] != [21, 32, 13]:
        push_error("Cyclic script results mismatch")
        return
    if cyc_a.reload(true) != OK or cyc_b.reload(true) != OK or cyc_c.reload(true) != OK:
        push_error("Cyclic script reload failed")
        return
    if [cyc_a.val(), cyc_b.val(), cyc_c.val()] != [21, 32, 13]:
        push_error("Cyclic script post-reload results mismatch")
        return
    # Let Lib.delayed()'s synchronous completed.emit() frame unwind before reloading dep.gd.
    await get_tree().process_frame
    # Exercise reload() fallback after release binary_tokens.clear().
    if pin.reload(true) != OK or pin.typed(3) != 6:
        push_error("Post-clear reload fallback failed")
        return
    var pins := []
    for path in SCRIPT_PATHS:
        var script = load(path)
        if script == null or not script.can_instantiate():
            push_error("Cannot instantiate " + path)
            return
        pins.append(script)
    print("MV_DEPENDENCIES_OK ", pins.size())
    if not OS.has_feature("web"):
        get_tree().quit()
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--template", type=Path)
    mode.add_argument("--macos-binary", type=Path, help="Run the same probes on a native template executable")
    parser.add_argument("--chromium")
    args = parser.parse_args()
    if not (args.template or args.macos_binary).is_file():
        parser.error("Expected a Web template zip or a native macOS executable")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        project, dist = root / "project", root / "dist"
        dist.mkdir()
        shutil.copytree(web.GODOT_PROJECT, project, ignore=shutil.ignore_patterns(".godot", "tools"))
        paths = sorted("res://" + p.relative_to(project).as_posix() for p in (project / "scripts").rglob("*.gd"))
        config = project / "project.godot"
        setting = "run/main_scene" if args.macos_binary else "run/main_scene.web"
        original = next((line for line in config.read_text().splitlines() if line.startswith(setting + "=")), "")
        if not paths or not original:
            raise RuntimeError("Expected game scripts and a boot scene")
        config.write_text(config.read_text().replace(original, setting + '="res://probe.tscn"'))
        (project / "probe.tscn").write_text(
            '[gd_scene format=3]\n[ext_resource type="Script" path="res://probe.gd" id="1"]\n'
            '[node name="Probe" type="Node"]\nscript = ExtResource("1")\n')
        for name, src in [
            ("dep", LIBRARY),
            ("caller", CALLER),
            ("uncompiled_dep", UNCOMPILED_DEP),
            ("uncompiled_caller", UNCOMPILED_CALLER),
            ("cyc_a", CYC_A),
            ("cyc_b", CYC_B),
            ("cyc_c", CYC_C),
            ("probe", MAIN.replace("SCRIPT_PATHS", json.dumps(paths))),
        ]:
            (project / (name + ".gd")).write_text(src)
        if args.macos_binary:
            import build_macos_app as mac
            templates = root / "templates"
            templates.mkdir()
            target = dist / "probe.pck"
            preset = mac._build_macos_export_presets_cfg(dist / "probe.app", templates / "macos.zip")
            export = ["--export-pack", "macOS", str(target)]
        else:
            target = dist / "index.html"
            templates = web.ensure_web_templates(
                "4.7.2-stable", root / "cache", custom_template_url=args.template.resolve().as_uri())
            preset = web._build_export_presets_cfg(target, web.DEFAULT_SHELL_HTML, templates / "web_nothreads_release.zip")
            export = ["--export-release", "Web", str(target)]
        (project / "export_presets.cfg").write_text(preset)
        env = web._prepare_isolated_export_env(templates, "4.7.2.stable", root)
        for step in (["--import", "--quit"], export):
            run = subprocess.run([args.godot, "--headless", "--path", str(project), *step],
                                 env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            if run.returncode or "SCRIPT ERROR" in run.stdout:
                raise RuntimeError(run.stdout[-2000:])
        if args.macos_binary:
            # Release templates discover the sibling pack by executable name.
            executable = dist / "probe"
            shutil.copy2(args.macos_binary, executable)
            result = subprocess.run(
                [str(executable), "--headless", "--quit-after", "120", "--", "--no-resident-gateway"],
                cwd=dist, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=90)
            expected = f"MV_DEPENDENCIES_OK {len(paths)}"
            if result.returncode or "ERROR:" in result.stdout or expected not in result.stdout.splitlines():
                raise RuntimeError(result.stdout[-3000:])
            print(expected)
            return

        from playwright.sync_api import sync_playwright
        with zipfile.ZipFile(args.template) as template:
            if template.read("godot.wasm") != (dist / "index.wasm").read_bytes():
                raise RuntimeError("Export used a different Web template")
        web.finalize_web_dist(dist)
        handler = partial(SimpleHTTPRequestHandler, directory=str(dist))
        with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
            Thread(target=server.serve_forever, daemon=True).start()
            with pw.chromium.launch(executable_path=args.chromium, args=["--enable-gpu"]) as browser:
                page = browser.new_page()
                page.add_init_script("""(() => {
                    const gl = WebGL2RenderingContext.prototype;
                    const link = gl.linkProgram;
                    window.linkedPrograms = [];
                    gl.linkProgram = function(program) {
                        link.call(this, program);
                        window.linkedPrograms.push([this, program]);
                    };
                })()""")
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
                    # Inspect live programs after the engine finishes the frame.
                    page.wait_for_function("linkedPrograms.length > 0", timeout=10000)
                    page.evaluate("() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(() => done())))")
                    if errors:
                        raise RuntimeError(f"Runtime error after script checks: {errors[:5]}")
                    attached = page.evaluate("""() => linkedPrograms
                        .filter(([gl, p]) => gl.isProgram(p) && gl.getProgramParameter(p, gl.LINK_STATUS))
                        .map(([gl, p]) => gl.getAttachedShaders(p).length)""")
                    if errors or not attached or any(attached):
                        raise RuntimeError(f"WebGL shader cleanup failed: {attached}, {errors[:5]}")
                    print(msg.value.text)
                finally:
                    server.shutdown()


if __name__ == "__main__":
    main()
