#!/usr/bin/env python3
"""Unit tests for MaiValley Web fingerprinted chunking, long-term caching & cross-version rollout."""

from __future__ import annotations

import contextlib
import gzip
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
import urllib.error
import zipfile
from pathlib import Path
from typing import Dict, List
from unittest import mock

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parent
SHELL_HTML_PATH = REPO_ROOT / "web" / "shell.html"

if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import build_web_pages as bwp  # noqa: E402


def _deterministic_bytes(seed_tag: bytes, size: int) -> bytes:
    """Generates fast deterministic pseudo-random bytes of exact length `size`."""
    block = hashlib.sha256(seed_tag).digest()
    # Expand into a 64 KiB patterned block with per-slice salt so different chunks hash differently.
    out = bytearray()
    chunk_idx = 0
    while len(out) < size:
        need = min(65536, size - len(out))
        h = hashlib.sha256(block + chunk_idx.to_bytes(4, "little")).digest()
        rep = (need + len(h) - 1) // len(h)
        out.extend((h * rep)[:need])
        chunk_idx += 1
    return bytes(out)


def _parse_cf_headers(headers_text: str) -> Dict[str, Dict[str, str]]:
    """Parses Cloudflare Pages `_headers` into `{pattern: {Header-Name: value}}`."""
    rules: Dict[str, Dict[str, str]] = {}
    current_pat: str = ""
    for raw_line in headers_text.splitlines():
        if not raw_line.strip() or raw_line.lstrip().startswith("#"):
            continue
        if not raw_line.startswith((" ", "\t")):
            current_pat = raw_line.strip()
            rules.setdefault(current_pat, {})
        elif current_pat and ":" in raw_line:
            k, v = raw_line.split(":", 1)
            rules[current_pat][k.strip()] = v.strip()
    return rules


def _high_entropy_bytes(seed_tag: bytes, size: int) -> bytes:
    """Generates deterministic incompressible pseudo-random bytes (unique 32-byte SHA-256 blocks)."""
    out = bytearray()
    idx = 0
    while len(out) < size:
        out.extend(hashlib.sha256(seed_tag + idx.to_bytes(4, "little")).digest())
        idx += 1
    return bytes(out[:size])


def _compressible_bytes(seed_tag: bytes, size: int) -> bytes:
    """Generates deterministic structured bytes that compress well under gzip-9 (like real WASM/PCK)."""
    pattern = hashlib.sha256(seed_tag).digest() * 16  # 512 B repeating base
    out = bytearray()
    block_idx = 0
    while len(out) < size:
        need = min(65536, size - len(out))
        # Mix mostly structured repeating patterns with small per-block markers.
        marker = hashlib.sha256(seed_tag + block_idx.to_bytes(4, "little")).digest()
        chunk = (marker + pattern * 128)[:need]
        out.extend(chunk)
        block_idx += 1
    return bytes(out)


def _make_valid_zip_bytes(entries: Dict[str, bytes]) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for name, data in entries.items():
            zf.writestr(name, data)
    return buf.getvalue()


class _FakeHttpResponse(io.BytesIO):
    def __init__(self, data: bytes, status: int = 200) -> None:
        super().__init__(data)
        self.status = status
        self.headers = {"Content-Length": str(len(data))}
        self.bytes_read = 0

    def geturl(self) -> str:
        return "https://cdn.example/templates.tpz"

    def read(self, size=-1):
        data = super().read(size)
        self.bytes_read += len(data)
        return data

    def __enter__(self) -> "_FakeHttpResponse":
        return self

    def __exit__(self, exc_type, exc, tb) -> None:
        self.close()


# Minimal valid WebAssembly module exporting `add(i32, i32) -> i32`.
MINIMAL_ADD_WASM = bytes(
    [
        0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00,  # magic + version
        0x01, 0x07, 0x01, 0x60, 0x02, 0x7F, 0x7F, 0x01, 0x7F,  # type section: (i32, i32) -> i32
        0x03, 0x02, 0x01, 0x00,  # function section: func 0 has type 0
        0x07, 0x07, 0x01, 0x03, 0x61, 0x64, 0x64, 0x00, 0x00,  # export "add" -> func 0
        0x0A, 0x09, 0x01, 0x07, 0x00, 0x20, 0x00, 0x20, 0x01, 0x6A, 0x0B,  # code: local.get 0, local.get 1, i32.add
    ]
)


def _write_mock_export(out_dir: Path, wasm_bytes: bytes, pck_bytes: bytes) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "index.html").write_text("<!doctype html><html><body>mock</body></html>\n", encoding="utf-8")
    (out_dir / "index.js").write_text('var Module={};Module["initFS"]=GodotFS.init;\n', encoding="utf-8")
    (out_dir / "index.wasm").write_bytes(wasm_bytes)
    (out_dir / "index.pck").write_bytes(pck_bytes)


class TestWebPagesChunkCache(unittest.TestCase):
    def test_boot_buffers_are_single_use_only_for_owned_downloads(self) -> None:
        # Small executable slice of the 4.7 template, including both preload sources.
        loader = """
function wasm(response, me) {
    const cloned = new Response(response.clone().body, {headers: {'content-type':'application/wasm'}});
    return cloned;
}
function load(response, file, fileSize, tracker, raw = false) {
    tracker[file] = {loaded: 0, done: false};
    const tr = getTrackedResponse(response, tracker[file]);
    return raw ? tr : tr.arrayBuffer();
}
const GodotFS = {copy_to_fs:function(path,buffer){FS.writeFile(path,new Uint8Array(buffer))}};
function mount(pathOrBuffer, destPath, buf) {
    const file = typeof pathOrBuffer === 'string'
        ? {path: destPath || pathOrBuffer, buffer: buf}
        : {path: destPath, buffer: pathOrBuffer};
    const me = {rtenv: {copyToFS: GodotFS.copy_to_fs}};
    me.rtenv['copyToFS'](file.path, file.buffer);
}
"""
        patched = bwp._patch_boot_buffers(loader)
        self.assertEqual(bwp._patch_boot_buffers(patched), patched)
        unknown = loader.replace("copy_to_fs:function", "other:function")
        self.assertNotIn("canOwn", bwp._patch_boot_buffers(unknown))
        script = patched + """
const assert = require('node:assert/strict');
const FS = {writeFile(path, bytes, options) {
    this.bytes = options.canOwn ? bytes : bytes.slice();
}};
let fallback = 0;
function getTrackedResponse(response) { fallback++; return response; }
function pack(parts, size = 5) {
    return new Response(new ReadableStream({start(c) {
        for (const part of parts) c.enqueue(Uint8Array.from(part));
        c.close();
    }}), {headers: {'content-length': String(size)}});
}
(async () => {
    for (const unloadAfterInit of [true, false]) {
        const source = new Response('wasm');
        const result = wasm(source, {config: {unloadAfterInit}});
        assert.equal(result.headers.get('content-type'), 'application/wasm');
        assert.equal(await result.text(), 'wasm');
        assert.equal(source.bodyUsed, unloadAfterInit);
        if (!unloadAfterInit) assert.equal(await source.text(), 'wasm');
    }
    // Genuine network application/wasm Response passes through untouched (preserving response.url for V8 code cache).
    const netWasm = new Response('wasm', {headers: {'content-type': 'application/wasm'}});
    Object.defineProperty(netWasm, 'url', {value: 'https://example.com/chunks/index.wasm.00.abcdef123456.wasm'});
    assert.equal(wasm(netWasm, {config: {unloadAfterInit: true}}), netWasm);
    const wasmTracker = {};
    assert.equal(await load(netWasm, 'index.wasm', 4, wasmTracker, true), netWasm);
    assert.equal(wasmTracker['index.wasm'].done, true);
    assert.equal(fallback, 0);
    const clonedMulti = wasm(netWasm, {config: {unloadAfterInit: false}});
    assert.notEqual(clonedMulti, netWasm);
    assert.equal(await clonedMulti.text(), 'wasm');
    assert.equal(await netWasm.text(), 'wasm');
    const key = 'index.pck', tracker = {};
    const buf = await load(pack([[1], [], [2,3], [4,5]]), key, 5, tracker);
    assert.deepEqual(tracker[key], {loaded: 5, done: true});
    assert.equal(fallback, 0);
    mount(key, key, buf);
    assert.equal(FS.bytes.buffer, buf);
    assert.deepEqual([...FS.bytes], [1,2,3,4,5]);
    mount(buf, key);
    assert.notEqual(FS.bytes.buffer, buf);
    mount('other.pck', key, buf);
    assert.notEqual(FS.bytes.buffer, buf);
    GodotFS.copy_to_fs(key, buf);
    assert.notEqual(FS.bytes.buffer, buf);
    await assert.rejects(load(pack([[1,2]]), key, 5, tracker), /Incomplete/);
    await assert.rejects(load(pack([[1,2,3], [4,5,6]]), key, 5, tracker), /Oversized/);
    const broken = pack([[1]]);
    broken.body.getReader = () => ({read: async () => { throw Error('offline'); }, releaseLock() {}});
    await assert.rejects(load(broken, key, 5, tracker), /offline/);
    assert.equal((await load(pack([[9]], 1), key, 5, tracker)).byteLength, 1);
    await load(pack([[7]], 1), 'other.pck', 1, tracker);
    assert.equal(fallback, 2);
})().catch(err => { console.error(err); process.exitCode = 1; });
"""
        subprocess.run(["node", "-e", script], check=True, timeout=10)

    def test_shell_startup(self) -> None:
        subprocess.run(["node", str(TOOLS_DIR / "web_shell_check.cjs")], check=True, timeout=15)

    def test_config_identifies_exactly_the_removed_assets(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out = Path(td)
            for threshold, required in [(1024, []), (10, ["index.wasm"]), (1, ["index.pck", "index.wasm"])]:
                _write_mock_export(out, MINIMAL_ADD_WASM, b"pck")
                bwp.finalize_web_dist(out, precompress_threshold_bytes=threshold)
                config = (out / "maivalley-config.js").read_text(encoding="utf-8")
                self.assertEqual(json.loads(config[config.rindex("{"):config.rindex("}") + 1])["requiredChunkFiles"], required)

    def test_exported_sync_shares_unstarted_pass_with_engine(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out = Path(td)
            _write_mock_export(out, MINIMAL_ADD_WASM, b"pck")
            self.assertTrue(bwp._patch_exported_index_js(out / "index.js"))
            patched = (out / "index.js").read_text(encoding="utf-8")
        script = """
const assert = require('node:assert/strict');
const calls = [], GodotOS = {};
const GodotFS = {sync: () => new Promise(resolve => calls.push(resolve))};
""" + patched + """
const tick = () => new Promise(resolve => setImmediate(resolve));
(async () => {
    const first = GodotFS.sync();
    assert.equal(first, Module.syncFS());
    await tick();
    assert.equal(calls.length, 1);
    const next = Module.syncFS();
    assert.notEqual(first, next);
    assert.equal(GodotFS.sync(), next);
    assert.equal(GodotOS._fs_sync_promise, next);
    assert.equal(calls.length, 1);
    calls.shift()('injected error');
    assert.equal(await first, 'injected error');
    await tick();
    assert.equal(calls.length, 1);
    calls.shift()(null);
    assert.equal(await next, null);
    await tick();
    assert.equal(calls.length, 0);
})().catch(err => { console.error(err); process.exitCode = 1; });
"""
        subprocess.run(["node", "-e", script], check=True, timeout=15)

    def test_browser_save_waits_for_latest_pass_and_reports_failure(self) -> None:
        shell = SHELL_HTML_PATH.read_text(encoding="utf-8")
        bridge = shell[shell.index("let saveSerial"):shell.index("async function startGame()")]
        script = """
const assert = require('node:assert/strict');
const calls = [], replies = [];
const engine = {rtenv: {syncFS: () => new Promise(resolve => calls.push(resolve))}};
const listeners = {};
const window = {addEventListener(name, cb) { listeners[name] = cb; }, _mvKernelLifecycleOwner: 1, _mvKernelLifecycleCb: tag => replies.push(tag)};
""" + bridge + """
const tick = () => new Promise(resolve => setImmediate(resolve));
(async () => {
    window._mvPersistSave('save_slot');
    window._mvPersistSave('manual_save');
    assert.equal(window._mvSaveSerial, 2);
    assert.equal(calls.length, 0);
    await tick();
    assert.equal(calls.length, 1);
    assert.equal(window._mvDurableSerial, 0);
    assert.deepEqual(replies, []);
    calls.shift()(null);
    await tick();
    assert.equal(window._mvDurableSerial, 2);
    assert.equal(window._mvSavePending, false);
    assert.deepEqual(replies, ['save_synced']);

    window._mvPersistSave('save_slot');
    window._mvPersistSave('complete_checkin');
    await tick();
    assert.equal(calls.length, 1);
    window._mvPersistSave('save_slot');
    window._mvPersistSave('gift_escrow');
    window._mvPersistSave('gift_claim');
    const waiter = window._mvSyncIdbfsAsync('probe');
    await tick();
    assert.equal(calls.length, 1);
    calls.shift()(null);
    await tick();
    assert.equal(window._mvDurableSerial, 4);
    assert.equal(window._mvSaveSerial, 7);
    assert.equal(calls.length, 1);
    assert.equal(window._mvSavePending, true);
    assert.deepEqual(replies, ['save_synced']);
    calls.shift()('QuotaExceededError');
    await tick();
    assert.deepEqual(await waiter, {ok:false, error:'QuotaExceededError'});
    assert.deepEqual(replies, ['save_synced', 'save_sync_failed']);
    assert.equal(window._mvDurableSerial, 4);
    assert.equal(window._mvSavePending, true);
    window._mvPersistSave('manual_save');
    await tick();
    calls.shift()(null);
    await tick();
    assert.equal(window._mvSavePending, false);
    assert.equal(window._mvDurableSerial, 8);
    assert.deepEqual(replies, ['save_synced', 'save_sync_failed', 'save_synced']);

    for (const reason of ['visibility_hidden', 'pagehide', 'flush_quit', 'shutdown']) {
        window._mvPersistSave('save_slot');
        window._mvPersistSave(reason);
        assert.equal(calls.length, 1, reason);
        calls.shift()(null);
        await tick();
        assert.equal(window._mvDurableSerial, window._mvSaveSerial);
        assert.equal(calls.length, 0);
        assert.equal(replies.at(-1), 'storage_synced');
    }
    window._mvDeferredDirty = true;
    let warned = false;
    listeners.beforeunload({preventDefault() { warned = true; }});
    assert.equal(warned, true);
    engine.rtenv.isPersistent = () => false;
    window._mvPersistSave('manual_save');
    await tick();
    assert.equal(replies.at(-1), 'save_sync_failed');
})().catch(err => { console.error(err); process.exitCode = 1; });
"""
        subprocess.run(["node", "-e", script], check=True, timeout=15)

    def test_output_never_claims_source_or_unmarked_directory(self) -> None:
        with tempfile.TemporaryDirectory() as root:
            path = Path(root)
            cache = path / "cache"
            out = path / "dist"
            out.mkdir()
            self.assertEqual(bwp._validate_output(out, cache), out.resolve())
            (out / "work.txt").write_text("keep", encoding="utf-8")
            for unsafe in (path, REPO_ROOT, bwp.GODOT_PROJECT, out, cache):
                with self.assertRaises(ValueError):
                    bwp._validate_output(unsafe, cache)
            self.assertTrue((out / "work.txt").is_file())

    def test_01_v3_precompress_deterministic_single_part_and_headers(self) -> None:
        """Default v3 build deterministically gzip-9 precompresses >=24 MiB wasm and highly-compressible pck into single .gzp files."""
        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t1_") as td:
            root = Path(td)
            out_dir_a = root / "dist_v1_a"
            out_dir_b = root / "dist_v1_b"
            # >=24 MiB wasm exercises the official-template gzip-9 .gzp fallback; compressible pck (>=20% savings) also uses .gzp.
            wasm_bytes = _compressible_bytes(b"wasm-v1", 25 * 1024 * 1024 + 123)
            pck_bytes = _compressible_bytes(b"pck-v1", 20 * 1024 * 1024 + 456)
            _write_mock_export(out_dir_a, wasm_bytes, pck_bytes)
            _write_mock_export(out_dir_b, wasm_bytes, pck_bytes)

            manifest_a, (max_file, max_bytes, total_bytes) = bwp.finalize_web_dist(out_dir_a)
            manifest_b, _ = bwp.finalize_web_dist(out_dir_b)

            # Originals removed, compressed output far smaller than raw, hard cap strictly < 24 MiB.
            self.assertFalse((out_dir_a / "index.wasm").exists())
            self.assertFalse((out_dir_a / "index.pck").exists())
            self.assertLess(total_bytes, (len(wasm_bytes) + len(pck_bytes)) // 4)
            self.assertLess(max_bytes, bwp.HARD_MAX_FILE_BYTES)
            self.assertTrue(max_file.startswith("chunks/"))
            for fp in out_dir_a.rglob("*"):
                if fp.is_file():
                    self.assertLess(fp.stat().st_size, bwp.HARD_MAX_FILE_BYTES, f"File exceeds 24 MiB: {fp}")

            # Manifest v3 schema & deterministic content integrity.
            self.assertEqual(manifest_a["version"], 3)
            self.assertEqual(manifest_a["chunksDir"], "chunks")
            self.assertEqual(manifest_a["retainedParts"], [])
            self.assertEqual(set(manifest_a["files"].keys()), {"index.wasm", "index.pck"})

            for name, raw_bytes, expected_mime in (
                ("index.wasm", wasm_bytes, "application/wasm"),
                ("index.pck", pck_bytes, "application/octet-stream"),
            ):
                entry_a = manifest_a["files"][name]
                entry_b = manifest_b["files"][name]
                self.assertEqual(entry_a["encoding"], "gzip")
                self.assertEqual(entry_a["mime"], expected_mime)
                self.assertEqual(entry_a["size"], len(raw_bytes))
                self.assertEqual(entry_a["totalBytes"], len(raw_bytes))
                self.assertGreater(entry_a["compressedBytes"], 0)
                self.assertLess(entry_a["compressedBytes"], bwp.CHUNK_SIZE_BYTES)
                self.assertEqual(entry_a["sha256"], hashlib.sha256(raw_bytes).hexdigest())
                # Compressed <= 18 MiB -> single .gzp file without splitting!
                self.assertEqual(len(entry_a["parts"]), 1)

                part_a = entry_a["parts"][0]
                part_b = entry_b["parts"][0]
                self.assertTrue(part_a["path"].endswith(".gzp"))
                self.assertFalse(part_a["path"].endswith(".gz"))
                # Deterministic mtime=0 gzip-9 guarantees 100% identical fingerprint and bytes across builds.
                self.assertEqual(part_a, part_b)

                gzp_bytes_a = (out_dir_a / part_a["path"]).read_bytes()
                gzp_bytes_b = (out_dir_b / part_b["path"]).read_bytes()
                self.assertEqual(gzp_bytes_a, gzp_bytes_b)
                self.assertEqual(gzp_bytes_a[4:8], b"\x00\x00\x00\x00", "gzip header mtime must be 0")
                self.assertEqual(part_a["size"], len(gzp_bytes_a))
                self.assertEqual(entry_a["compressedBytes"], len(gzp_bytes_a))
                part_sha = hashlib.sha256(gzp_bytes_a).hexdigest()
                self.assertEqual(part_a["sha256"], part_sha)
                self.assertEqual(part_a["path"], f"chunks/{name}.00.{part_sha[:12]}.gzp")
                self.assertEqual(gzip.decompress(gzp_bytes_a), raw_bytes)

            # Differentiated _headers assertions.
            headers_text = (out_dir_a / "_headers").read_text(encoding="utf-8")
            self.assertNotIn("Cross-Origin-Opener-Policy", headers_text)
            self.assertNotIn("Cross-Origin-Embedder-Policy", headers_text)
            self.assertNotIn("/*.part*", headers_text)
            rules = _parse_cf_headers(headers_text)

            for chunk_pat in ("/chunks/*", "/chunks/*.gzp"):
                self.assertIn(chunk_pat, rules)
                self.assertEqual(rules[chunk_pat]["Cache-Control"], "public, max-age=31536000, immutable")
                self.assertEqual(rules[chunk_pat]["Content-Type"], "application/octet-stream")

            for entry_pat in ("/", "/index.html", "/chunks-manifest.json", "/maivalley-config.js", "/*.js"):
                self.assertIn(entry_pat, rules)
                cc = rules[entry_pat]["Cache-Control"]
                self.assertTrue(
                    ("no-cache" in cc or "max-age=0" in cc) and "must-revalidate" in cc,
                    f"Entry rule {entry_pat} must revalidate immediately, got: {cc}",
                )
                self.assertNotIn("immutable", cc)

    def test_01b_v3_precompress_multipart_and_no_precompress_identity_mode(self) -> None:
        """Compressed streams > chunk_size auto-split into multi-part .gzp; --no-precompress uses identity .part + wasm Content-Type."""
        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t1b_") as td:
            root = Path(td)

            # A) Multi-part compressed stream (> chunk_size_bytes even after gzip-9).
            out_multi = root / "dist_multi_gzp"
            chunk_sz = 48 * 1024
            # High-entropy bytes won't shrink much, forcing >= 3 .gzp parts.
            wasm_small = _compressible_bytes(b"small-wasm", 100 * 1024)
            pck_incompressible = _high_entropy_bytes(b"incompressible-pck", 130 * 1024)
            _write_mock_export(out_multi, wasm_small, pck_incompressible)
            m_multi, _ = bwp.finalize_web_dist(
                out_multi,
                precompress=True,
                precompress_threshold_bytes=16 * 1024,
                split_threshold_bytes=64 * 1024,
                chunk_size_bytes=chunk_sz,
            )
            self.assertEqual(m_multi["version"], 3)
            self.assertEqual(len(m_multi["files"]["index.wasm"]["parts"]), 1)
            pck_entry = m_multi["files"]["index.pck"]
            self.assertEqual(pck_entry["encoding"], "gzip")
            self.assertGreaterEqual(len(pck_entry["parts"]), 2)
            gz_concat = bytearray()
            for idx, part in enumerate(pck_entry["parts"]):
                self.assertTrue(part["path"].endswith(".gzp"))
                self.assertLessEqual(part["size"], chunk_sz)
                p_bytes = (out_multi / part["path"]).read_bytes()
                self.assertEqual(len(p_bytes), part["size"])
                self.assertEqual(part["path"], f"chunks/index.pck.{idx:02d}.{part['sha256'][:12]}.gzp")
                gz_concat.extend(p_bytes)
            self.assertEqual(len(gz_concat), pck_entry["compressedBytes"])
            self.assertEqual(gzip.decompress(bytes(gz_concat)), pck_incompressible)

            # B) --no-precompress identity mode (> 20 MiB) sets encoding="identity" and wasm .part Content-Type rule.
            out_raw = root / "dist_identity"
            wasm_big = _deterministic_bytes(b"wasm-raw", 21 * 1024 * 1024 + 123)
            pck_big = _deterministic_bytes(b"pck-raw", 20 * 1024 * 1024 + 456)
            _write_mock_export(out_raw, wasm_big, pck_big)
            m_raw, (_, max_bytes, _) = bwp.finalize_web_dist(out_raw, precompress=False)
            self.assertEqual(m_raw["version"], 3)
            self.assertLess(max_bytes, bwp.HARD_MAX_FILE_BYTES)
            for name, raw_bytes, expected_mime in (
                ("index.wasm", wasm_big, "application/wasm"),
                ("index.pck", pck_big, "application/octet-stream"),
            ):
                entry = m_raw["files"][name]
                self.assertEqual(entry["encoding"], "identity")
                self.assertEqual(entry["mime"], expected_mime)
                self.assertEqual(entry["size"], len(raw_bytes))
                self.assertEqual(entry["compressedBytes"], len(raw_bytes))
                self.assertEqual(len(entry["parts"]), 2)
                reassembled = bytearray()
                for idx, part in enumerate(entry["parts"]):
                    self.assertTrue(part["path"].endswith(".part"))
                    chunk_data = (out_raw / part["path"]).read_bytes()
                    part_sha = hashlib.sha256(chunk_data).hexdigest()
                    self.assertEqual(part["path"], f"chunks/{name}.{idx:02d}.{part_sha[:12]}.part")
                    reassembled.extend(chunk_data)
                self.assertEqual(bytes(reassembled), raw_bytes)

            headers_raw = (out_raw / "_headers").read_text(encoding="utf-8")
            rules_raw = _parse_cf_headers(headers_raw)
            self.assertIn("/chunks/index.wasm.*.part", rules_raw)
            self.assertEqual(rules_raw["/chunks/index.wasm.*.part"]["Content-Type"], "application/wasm")
            self.assertEqual(
                rules_raw["/chunks/index.wasm.*.part"]["Cache-Control"],
                "public, max-age=31536000, immutable",
            )
            self.assertIn("! Content-Type", headers_raw)

    def test_01c_v3_direct_single_wasm_code_cache_and_low_gain_pck(self) -> None:
        """Slim <24 MiB .wasm emits direct fingerprinted .wasm for V8 code cache; low-gain <24 MiB .pck skips DecompressionStream."""
        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t1c_") as td:
            out_dir = Path(td) / "dist_direct"
            wasm_slim = _compressible_bytes(b"slim-wasm", 2 * 1024 * 1024 + 17)
            pck_already_comp = _high_entropy_bytes(b"zstd-vorbis-pck", 2 * 1024 * 1024 + 31)
            _write_mock_export(out_dir, wasm_slim, pck_already_comp)

            manifest, (_, max_bytes, _) = bwp.finalize_web_dist(out_dir)
            self.assertLess(max_bytes, bwp.HARD_MAX_FILE_BYTES)

            w_entry = manifest["files"]["index.wasm"]
            self.assertEqual(w_entry["encoding"], "identity")
            self.assertEqual(w_entry["mime"], "application/wasm")
            self.assertEqual(len(w_entry["parts"]), 1)
            w_part = w_entry["parts"][0]
            self.assertTrue(w_part["path"].endswith(".wasm"))
            self.assertEqual((out_dir / w_part["path"]).read_bytes(), wasm_slim)

            p_entry = manifest["files"]["index.pck"]
            self.assertEqual(p_entry["encoding"], "identity")
            self.assertEqual(p_entry["mime"], "application/octet-stream")
            self.assertEqual(len(p_entry["parts"]), 1)
            p_part = p_entry["parts"][0]
            self.assertTrue(p_part["path"].endswith(".part"))
            self.assertEqual((out_dir / p_part["path"]).read_bytes(), pck_already_comp)

            rules = _parse_cf_headers((out_dir / "_headers").read_text(encoding="utf-8"))
            self.assertIn("/chunks/*.wasm", rules)
            self.assertEqual(rules["/chunks/*.wasm"]["Content-Type"], "application/wasm")
            self.assertEqual(rules["/chunks/*.wasm"]["Cache-Control"], "public, max-age=31536000, immutable")

    def test_02_incremental_rollout_retains_prev_and_evicts_gen_minus_2(self) -> None:
        """Build 1 -> Build 2 (pck-only change) -> Build 3 verifies WASM reuse, prev retention & gen-2 eviction for both gzip and identity modes."""
        split_th = 64 * 1024  # 64 KiB
        chunk_sz = 48 * 1024  # 48 KiB

        # 1) Default v3 gzip-9 precompressed two-generation rollout
        wasm_g = _compressible_bytes(b"wasm-gz-stable", 180 * 1024)
        pck_g1 = _compressible_bytes(b"pck-gz-v1", 180 * 1024)
        pck_g2 = _compressible_bytes(b"pck-gz-v2", 180 * 1024)
        pck_g3 = _compressible_bytes(b"pck-gz-v3", 180 * 1024)

        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t2_gz_") as td:
            root = Path(td)
            d1, d2, d3 = root / "g1", root / "g2", root / "g3"
            _write_mock_export(d1, wasm_g, pck_g1)
            m1, _ = bwp.finalize_web_dist(d1, precompress_threshold_bytes=16 * 1024, split_threshold_bytes=split_th, chunk_size_bytes=chunk_sz)
            wasm_p1 = [(p["path"], p["sha256"]) for p in m1["files"]["index.wasm"]["parts"]]
            pck_p1 = [(p["path"], p["sha256"]) for p in m1["files"]["index.pck"]["parts"]]
            self.assertTrue(all(p[0].endswith(".gzp") for p in wasm_p1 + pck_p1))

            _write_mock_export(d2, wasm_g, pck_g2)
            m2, _ = bwp.finalize_web_dist(
                d2,
                prev_chunks_dir=d1,
                retain_prev_chunks=True,
                precompress_threshold_bytes=16 * 1024,
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            wasm_p2 = [(p["path"], p["sha256"]) for p in m2["files"]["index.wasm"]["parts"]]
            pck_p2 = [(p["path"], p["sha256"]) for p in m2["files"]["index.pck"]["parts"]]
            self.assertEqual(wasm_p2, wasm_p1)
            self.assertNotEqual(pck_p2, pck_p1)
            self.assertEqual({p["path"] for p in m2["retainedParts"]}, {p[0] for p in pck_p1})
            for rel_p, _ in pck_p1:
                self.assertTrue((d2 / rel_p).is_file())

            _write_mock_export(d3, wasm_g, pck_g3)
            m3, _ = bwp.finalize_web_dist(
                d3,
                prev_chunks_dir=d2,
                retain_prev_chunks=True,
                precompress_threshold_bytes=16 * 1024,
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            self.assertEqual([(p["path"], p["sha256"]) for p in m3["files"]["index.wasm"]["parts"]], wasm_p1)
            self.assertEqual({p["path"] for p in m3["retainedParts"]}, {p[0] for p in pck_p2})
            for rel_p, _ in pck_p2:
                self.assertTrue((d3 / rel_p).is_file())
            for rel_p, _ in pck_p1:
                self.assertFalse((d3 / rel_p).exists(), f"Gen N-2 .gzp chunk must be evicted: {rel_p}")

        # 2) Identity (--no-precompress) partial-chunk reuse & two-generation rollout
        wasm_v1 = _deterministic_bytes(b"wasm-engine-stable", 120 * 1024)
        pck_v1 = _deterministic_bytes(b"pck-content-v1", 120 * 1024)
        # In v2, keep first 48 KiB identical to v1 and mutate later parts so we verify both unchanged & changed parts.
        pck_v2 = pck_v1[:chunk_sz] + _deterministic_bytes(b"pck-content-v2-tail", 120 * 1024 - chunk_sz)
        # In v3, mutate the entire pck so all 3 parts change relative to v2.
        pck_v3 = _deterministic_bytes(b"pck-content-v3-all", 120 * 1024)

        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t2_") as td:
            root = Path(td)
            dist_v1 = root / "dist_v1"
            dist_v2 = root / "dist_v2"
            dist_v3 = root / "dist_v3"

            # --- Build 1 ---
            _write_mock_export(dist_v1, wasm_v1, pck_v1)
            m1, _ = bwp.finalize_web_dist(
                dist_v1,
                precompress=False,
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            wasm_parts_v1 = [(p["path"], p["sha256"]) for p in m1["files"]["index.wasm"]["parts"]]
            pck_parts_v1 = [(p["path"], p["sha256"]) for p in m1["files"]["index.pck"]["parts"]]
            self.assertEqual(len(wasm_parts_v1), 3)
            self.assertEqual(len(pck_parts_v1), 3)

            # --- Build 2 (only .pck changed, --retain-prev-chunks dist_v1) ---
            _write_mock_export(dist_v2, wasm_v1, pck_v2)
            m2, _ = bwp.finalize_web_dist(
                dist_v2,
                prev_chunks_dir=dist_v1,
                retain_prev_chunks=True,
                precompress=False,
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            wasm_parts_v2 = [(p["path"], p["sha256"]) for p in m2["files"]["index.wasm"]["parts"]]
            pck_parts_v2 = [(p["path"], p["sha256"]) for p in m2["files"]["index.pck"]["parts"]]

            # All WASM chunk filenames & hashes 100% unchanged!
            self.assertEqual(wasm_parts_v2, wasm_parts_v1)
            for rel_p, _ in wasm_parts_v2:
                self.assertEqual((dist_v2 / rel_p).read_bytes(), (dist_v1 / rel_p).read_bytes())

            # PCK part 0 unchanged -> reused; parts 1 & 2 changed -> new fingerprinted names!
            self.assertEqual(pck_parts_v2[0], pck_parts_v1[0])
            self.assertNotEqual(pck_parts_v2[1][0], pck_parts_v1[1][0])
            self.assertNotEqual(pck_parts_v2[2][0], pck_parts_v1[2][0])

            # v1's changed PCK parts (1 & 2) are retained on disk & readable with exact v1 bytes!
            retained_v2_paths = {p["path"] for p in m2["retainedParts"]}
            self.assertEqual(retained_v2_paths, {pck_parts_v1[1][0], pck_parts_v1[2][0]})
            for old_rel, _ in pck_parts_v1:
                self.assertTrue((dist_v2 / old_rel).is_file(), f"Previous v1 chunk should remain readable: {old_rel}")
                self.assertEqual((dist_v2 / old_rel).read_bytes(), (dist_v1 / old_rel).read_bytes())

            # --- Build 3 (only .pck changed again, --retain-prev-chunks dist_v2) ---
            _write_mock_export(dist_v3, wasm_v1, pck_v3)
            m3, _ = bwp.finalize_web_dist(
                dist_v3,
                prev_chunks_dir=dist_v2,
                retain_prev_chunks=True,
                precompress=False,
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            wasm_parts_v3 = [(p["path"], p["sha256"]) for p in m3["files"]["index.wasm"]["parts"]]
            pck_parts_v3 = [(p["path"], p["sha256"]) for p in m3["files"]["index.pck"]["parts"]]

            # WASM still 100% identical across v1 -> v2 -> v3!
            self.assertEqual(wasm_parts_v3, wasm_parts_v1)
            # v2's PCK parts are retained on disk!
            retained_v3_paths = {p["path"] for p in m3["retainedParts"]}
            self.assertEqual(retained_v3_paths, {p[0] for p in pck_parts_v2})
            for v2_rel, _ in pck_parts_v2:
                self.assertTrue((dist_v3 / v2_rel).is_file(), f"Previous v2 chunk should be retained: {v2_rel}")
                self.assertEqual((dist_v3 / v2_rel).read_bytes(), (dist_v2 / v2_rel).read_bytes())
            # v1's obsolete PCK parts (1 & 2) are automatically evicted!
            self.assertFalse((dist_v3 / pck_parts_v1[1][0]).exists())
            self.assertFalse((dist_v3 / pck_parts_v1[2][0]).exists())
            # Every single file in dist_v3 strictly < 24 MiB.
            for fp in dist_v3.rglob("*"):
                if fp.is_file():
                    self.assertLess(fp.stat().st_size, bwp.HARD_MAX_FILE_BYTES)

    def test_03_inplace_rebuild_auto_retains_and_prunes_old_generations(self) -> None:
        """Rebuilding into the same out_dir automatically keeps 1 previous generation and prunes older ones."""
        split_th = 64 * 1024
        chunk_sz = 48 * 1024
        wasm = _deterministic_bytes(b"inplace-wasm", 110 * 1024)
        pck1 = _deterministic_bytes(b"inplace-pck-1", 110 * 1024)
        pck2 = _deterministic_bytes(b"inplace-pck-2", 110 * 1024)
        pck3 = _deterministic_bytes(b"inplace-pck-3", 110 * 1024)

        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t3_") as td:
            out_dir = Path(td) / "web-dist"

            _write_mock_export(out_dir, wasm, pck1)
            m1, _ = bwp.finalize_web_dist(out_dir, split_threshold_bytes=split_th, chunk_size_bytes=chunk_sz)
            pck1_paths = [p["path"] for p in m1["files"]["index.pck"]["parts"]]
            wasm_paths = [p["path"] for p in m1["files"]["index.wasm"]["parts"]]

            # Build 2 in-place (simulating staging + wipe + export OR direct in-place post-process)
            _write_mock_export(out_dir, wasm, pck2)
            m2, _ = bwp.finalize_web_dist(out_dir, split_threshold_bytes=split_th, chunk_size_bytes=chunk_sz)
            pck2_paths = [p["path"] for p in m2["files"]["index.pck"]["parts"]]
            self.assertEqual([p["path"] for p in m2["files"]["index.wasm"]["parts"]], wasm_paths)
            for p in pck1_paths:
                self.assertTrue((out_dir / p).is_file())

            # Build 3 in-place -> pck1 pruned, pck2 retained!
            _write_mock_export(out_dir, wasm, pck3)
            m3, _ = bwp.finalize_web_dist(out_dir, split_threshold_bytes=split_th, chunk_size_bytes=chunk_sz)
            self.assertEqual([p["path"] for p in m3["files"]["index.wasm"]["parts"]], wasm_paths)
            for p in pck2_paths:
                self.assertTrue((out_dir / p).is_file())
            for p in pck1_paths:
                self.assertFalse((out_dir / p).exists(), f"Generation N-2 chunk should be pruned: {p}")

            # Opt-out (`retain_prev_chunks=False`) leaves zero retained chunks.
            _write_mock_export(out_dir, wasm, pck1)
            m4, _ = bwp.finalize_web_dist(
                out_dir,
                retain_prev_chunks=False,
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            self.assertEqual(m4["retainedParts"], [])
            for p in pck2_paths:
                self.assertFalse((out_dir / p).exists())

    def test_04_security_corruption_legacy_v1_and_size_budget_guards(self) -> None:
        """Rejects traversal/corrupted prev chunks, migrates legacy v1 `.partNN`, and enforces <24 MiB budget."""
        split_th = 64 * 1024
        chunk_sz = 48 * 1024
        wasm = _deterministic_bytes(b"guard-wasm", 100 * 1024)
        pck = _deterministic_bytes(b"guard-pck", 100 * 1024)

        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t4_") as td:
            root = Path(td)
            prev_legacy = root / "prev_v1_legacy"
            prev_legacy.mkdir()
            legacy_part = _deterministic_bytes(b"legacy-pck-part00", 50 * 1024)
            (prev_legacy / "index.pck.part00").write_bytes(legacy_part)
            (prev_legacy / "chunks-manifest.json").write_text(
                json.dumps(
                    {
                        "version": 1,
                        "chunkSizeBytes": chunk_sz,
                        "files": {
                            "index.pck": {
                                "mime": "application/octet-stream",
                                "totalBytes": len(legacy_part),
                                "sha256": hashlib.sha256(legacy_part).hexdigest(),
                                "parts": ["index.pck.part00"],
                            },
                            "evil.bin": {
                                "mime": "application/octet-stream",
                                "totalBytes": 10,
                                "parts": ["../escape.part"],
                            },
                        },
                    }
                ),
                encoding="utf-8",
            )

            # Stage + finalize into v2: legacy part retained, traversal entry ignored.
            stage_dir = root / "stage"
            staged = bwp._stage_previous_chunks(prev_legacy, stage_dir)
            self.assertIsNotNone(staged)
            out_v2 = root / "out_v2"
            _write_mock_export(out_v2, wasm, pck)
            m2, _ = bwp.finalize_web_dist(
                out_v2,
                prev_chunks_dir=staged,
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            self.assertEqual([p["path"] for p in m2["retainedParts"]], ["index.pck.part00"])
            self.assertEqual((out_v2 / "index.pck.part00").read_bytes(), legacy_part)

            # Corrupted SHA-256 in prev dir is skipped safely.
            bad_prev = root / "bad_prev"
            bad_prev.mkdir()
            (bad_prev / "chunks").mkdir()
            (bad_prev / "chunks" / "index.pck.00.deadbeef1234.part").write_bytes(b"tampered")
            (bad_prev / "chunks-manifest.json").write_text(
                json.dumps(
                    {
                        "version": 2,
                        "files": {
                            "index.pck": {
                                "parts": [
                                    {
                                        "path": "chunks/index.pck.00.deadbeef1234.part",
                                        "size": 8,
                                        "sha256": "0" * 64,
                                    }
                                ]
                            }
                        },
                    }
                ),
                encoding="utf-8",
            )
            self.assertIsNone(bwp._stage_previous_chunks(bad_prev, root / "bad_stage"))

            # Budget assertion catches >= 24 MiB file.
            oversized_dir = root / "oversized"
            oversized_dir.mkdir()
            (oversized_dir / "huge.bin").write_bytes(b"\0" * bwp.HARD_MAX_FILE_BYTES)
            with self.assertRaises(AssertionError):
                bwp._assert_pages_size_budget(oversized_dir)

            # Retention cap skips oversized groups atomically without leaving partial files,
            # and non-chunk files containing ".part" in their stem (e.g. index.particle.js) are untouched.
            cap_v1 = root / "cap_v1"
            cap_v2 = root / "cap_v2"
            _write_mock_export(cap_v1, wasm, pck)
            bwp.finalize_web_dist(cap_v1, precompress=False, split_threshold_bytes=split_th, chunk_size_bytes=chunk_sz)
            _write_mock_export(cap_v2, wasm, _deterministic_bytes(b"guard-pck-v2", 100 * 1024))
            (cap_v2 / "index.particle.js").write_text("// keep me\n", encoding="utf-8")
            m_cap, _ = bwp.finalize_web_dist(
                cap_v2,
                prev_chunks_dir=cap_v1,
                retain_prev_chunks=True,
                precompress=False,
                max_retained_chunks=1,  # pck needs 3 parts -> skipped atomically
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            self.assertEqual(m_cap["retainedParts"], [])
            self.assertTrue((cap_v2 / "index.particle.js").is_file())

    def test_05_shell_html_manifest_parser_and_streaming_reassembler_via_node(self) -> None:
        """Executes the real chunk runtime extracted from web/shell.html under Node.js, including gzip-9 + WebAssembly.instantiateStreaming."""
        shell_src = SHELL_HTML_PATH.read_text(encoding="utf-8")
        # Confirm shell.html explicitly fetches chunks-manifest.json with cache: 'no-cache'.
        self.assertRegex(
            shell_src,
            r"nativeFetch\(\s*manifestUrl\s*,\s*\{\s*cache\s*:\s*['\"]no-cache['\"]\s*\}\s*\)",
            "shell.html must explicitly fetch chunks-manifest.json with cache: 'no-cache'",
        )

        m = re.search(
            r"// <mv-chunk-runtime:start>(.*?)// <mv-chunk-runtime:end>",
            shell_src,
            flags=re.DOTALL,
        )
        self.assertIsNotNone(m, "shell.html must contain // <mv-chunk-runtime:start>..end markers")
        runtime_js = m.group(1)

        wasm_gz_bytes = bwp.gzip_compress_deterministic_bytes(MINIMAL_ADD_WASM)
        pck_raw = _compressible_bytes(b"node-pck-multi", 128 * 1024)
        pck_gz = bwp.gzip_compress_deterministic_bytes(pck_raw)
        # Split pck_gz into 3 uneven parts to exercise multi-part gzip streaming concatenation.
        cut1 = len(pck_gz) // 3
        cut2 = (len(pck_gz) * 2) // 3
        pck_gz_parts = [pck_gz[:cut1], pck_gz[cut1:cut2], pck_gz[cut2:]]
        # Corrupt gzip payload of the exact same length as wasm_gz_bytes (flip payload bytes inside deflate body).
        corrupt_gz = bytearray(wasm_gz_bytes)
        corrupt_gz[len(corrupt_gz) // 2] ^= 0xFF
        corrupt_gz[-1] ^= 0x55
        corrupt_gz_bytes = bytes(corrupt_gz)

        payload_json = json.dumps(
            {
                "wasmRaw": list(MINIMAL_ADD_WASM),
                "wasmGz": list(wasm_gz_bytes),
                "corruptGz": list(corrupt_gz_bytes),
                "pckRawSha": hashlib.sha256(pck_raw).hexdigest(),
                "pckRawLen": len(pck_raw),
                "pckGzLen": len(pck_gz),
                "pckGzParts": [list(p) for p in pck_gz_parts],
            }
        )

        node_script = f"""
'use strict';
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const FIXTURE = {payload_json};
const pageBaseUrl = new URL('https://maivalley.example/');
let nativeFetch = async () => {{ throw new Error('unused'); }};

{runtime_js}

async function run() {{
  const partA = new Uint8Array([0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]); // wasm magic + version
  const partB = new Uint8Array([0xaa, 0xbb, 0xcc, 0xdd, 0xee]);
  const expectedAll = new Uint8Array([...partA, ...partB]);

  const wasmGz = new Uint8Array(FIXTURE.wasmGz);
  const corruptGz = new Uint8Array(FIXTURE.corruptGz);
  const pckGzParts = FIXTURE.pckGzParts.map((arr) => new Uint8Array(arr));

  function makeChunkedBody(bytes) {{
    // Split into 2 tiny stream reads to exercise ReadableStream multi-pull streaming.
    const mid = Math.max(1, Math.floor(bytes.length / 2));
    let step = 0;
    return new ReadableStream({{
      pull(controller) {{
        if (step === 0) {{
          step = 1;
          controller.enqueue(bytes.slice(0, mid));
        }} else if (step === 1) {{
          step = 2;
          if (mid < bytes.length) {{
            controller.enqueue(bytes.slice(mid));
          }}
        }} else {{
          controller.close();
        }}
      }},
    }});
  }}

  const mockStore = {{
    'https://maivalley.example/chunks/index.wasm.00.111111111111.part': partA,
    'https://maivalley.example/chunks/index.wasm.01.222222222222.part': partB,
    'https://maivalley.example/index.wasm.part00': partA,
    'https://maivalley.example/index.wasm.part01': partB,
    'https://maivalley.example/chunks/truncated.part': partB.slice(0, 2),
    'https://maivalley.example/chunks/index.wasm.00.aaaaaaaaaaaa.gzp': wasmGz,
    'https://maivalley.example/chunks/index.wasm.00.corrupt000000.gzp': corruptGz,
    'https://maivalley.example/chunks/index.wasm.00.short0000000.gzp': wasmGz.slice(0, Math.max(1, wasmGz.length - 5)),
    'https://maivalley.example/chunks/index.pck.00.p00000000000.gzp': pckGzParts[0],
    'https://maivalley.example/chunks/index.pck.01.p11111111111.gzp': pckGzParts[1],
    'https://maivalley.example/chunks/index.pck.02.p22222222222.gzp': pckGzParts[2],
  }};

  async function mockFetch(url) {{
    if (Object.prototype.hasOwnProperty.call(mockStore, url)) {{
      return new Response(makeChunkedBody(mockStore[url]), {{
        status: 200,
        headers: {{ 'Content-Type': 'application/octet-stream' }},
      }});
    }}
    return new Response('Not Found', {{ status: 404 }});
  }}

  // 1) v3 gzip-9 real minimal .wasm -> createChunkedResponse -> WebAssembly.instantiateStreaming()!
  const v3Manifest = {{
    version: 3,
    files: {{
      'index.wasm': {{
        encoding: 'gzip',
        mime: 'application/wasm',
        size: FIXTURE.wasmRaw.length,
        totalBytes: FIXTURE.wasmRaw.length,
        compressedBytes: wasmGz.byteLength,
        sha256: 'wasm-sha',
        parts: [
          {{ path: 'chunks/index.wasm.00.aaaaaaaaaaaa.gzp', size: wasmGz.byteLength, sha256: 'aaa' }},
        ],
      }},
      'index.pck': {{
        encoding: 'gzip',
        mime: 'application/octet-stream',
        size: FIXTURE.pckRawLen,
        totalBytes: FIXTURE.pckRawLen,
        compressedBytes: FIXTURE.pckGzLen,
        sha256: FIXTURE.pckRawSha,
        parts: [
          {{ path: 'chunks/index.pck.00.p00000000000.gzp', size: pckGzParts[0].byteLength, sha256: 'p0' }},
          {{ path: 'chunks/index.pck.01.p11111111111.gzp', size: pckGzParts[1].byteLength, sha256: 'p1' }},
          {{ path: 'chunks/index.pck.02.p22222222222.gzp', size: pckGzParts[2].byteLength, sha256: 'p2' }},
        ],
      }},
    }},
  }};
  const parsedV3 = parseChunksManifest(v3Manifest);
  assert.equal(parsedV3.version, 3);
  assert.equal(parsedV3.totalBytes, FIXTURE.wasmRaw.length + FIXTURE.pckRawLen);
  assert.equal(parsedV3.totalCompressedBytes, wasmGz.byteLength + FIXTURE.pckGzLen);

  const wasmProgress = [];
  const respWasmGz = createChunkedResponse('index.wasm', parsedV3.files['index.wasm'], {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
    onProgress: (loaded, total) => wasmProgress.push([loaded, total]),
  }});
  assert.equal(respWasmGz.headers.get('content-type'), 'application/wasm');
  assert.equal(respWasmGz.headers.get('content-length'), String(FIXTURE.wasmRaw.length));
  const wasmResult = await WebAssembly.instantiateStreaming(Promise.resolve(respWasmGz));
  assert.equal(wasmResult.instance.exports.add(2, 3), 5);
  assert.equal(wasmResult.instance.exports.add(19, 23), 42);
  assert.ok(wasmProgress.length >= 1);
  assert.equal(wasmProgress[wasmProgress.length - 1][0], wasmGz.byteLength);
  assert.equal(wasmProgress[wasmProgress.length - 1][1], wasmGz.byteLength);

  // 2) v3 multi-part gzip-9 .pck -> exact byte-for-byte decompression + wire progress tracking
  const pckProgress = [];
  const respPckGz = createChunkedResponse('index.pck', parsedV3.files['index.pck'], {{}}, 'index.pck', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
    onProgress: (loaded, total) => pckProgress.push([loaded, total]),
  }});
  assert.equal(respPckGz.headers.get('content-type'), 'application/octet-stream');
  assert.equal(respPckGz.headers.get('content-length'), String(FIXTURE.pckRawLen));
  const gotPck = new Uint8Array(await respPckGz.arrayBuffer());
  assert.equal(gotPck.byteLength, FIXTURE.pckRawLen);
  const gotPckSha = crypto.createHash('sha256').update(gotPck).digest('hex');
  assert.equal(gotPckSha, FIXTURE.pckRawSha);
  assert.equal(pckProgress[pckProgress.length - 1][0], FIXTURE.pckGzLen);
  assert.equal(pckProgress[pckProgress.length - 1][1], FIXTURE.pckGzLen);
  for (let i = 1; i < pckProgress.length; i++) {{
    assert.ok(pckProgress[i][0] >= pckProgress[i - 1][0], 'wire progress must be monotonic');
  }}

  // 3) Gzip error cases: truncated wire stream, corrupted gzip bytes, and decompressed length mismatch
  let errCaptured = null;
  const respGzTruncated = createChunkedResponse('index.wasm', {{
    encoding: 'gzip',
    mime: 'application/wasm',
    size: FIXTURE.wasmRaw.length,
    compressedBytes: wasmGz.byteLength,
    parts: [{{ path: 'chunks/index.wasm.00.short0000000.gzp', size: wasmGz.byteLength }}],
  }}, {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
    onChunkError: (e) => {{ errCaptured = e; }},
  }});
  await assert.rejects(respGzTruncated.arrayBuffer(), (err) => {{
    assert.match(err.message, /校验失败/);
    assert.match(err.message, /重新加载/);
    return true;
  }});
  assert.ok(errCaptured && /重新加载/.test(errCaptured.message));

  errCaptured = null;
  const respGzCorrupt = createChunkedResponse('index.wasm', {{
    encoding: 'gzip',
    mime: 'application/wasm',
    size: FIXTURE.wasmRaw.length,
    compressedBytes: corruptGz.byteLength,
    parts: [{{ path: 'chunks/index.wasm.00.corrupt000000.gzp', size: corruptGz.byteLength }}],
  }}, {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
    onChunkError: (e) => {{ errCaptured = e; }},
  }});
  await assert.rejects(respGzCorrupt.arrayBuffer(), (err) => {{
    assert.match(err.message, /流式解压失败/);
    assert.match(err.message, /重新加载/);
    return true;
  }});
  assert.ok(errCaptured && /流式解压失败/.test(errCaptured.message));

  // Valid gzip stream, but manifest claims a larger uncompressed size -> flush verifier rejects.
  errCaptured = null;
  const respDecompShort = createChunkedResponse('index.wasm', {{
    encoding: 'gzip',
    mime: 'application/wasm',
    size: FIXTURE.wasmRaw.length + 10,
    compressedBytes: wasmGz.byteLength,
    parts: [{{ path: 'chunks/index.wasm.00.aaaaaaaaaaaa.gzp', size: wasmGz.byteLength }}],
  }}, {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
    onChunkError: (e) => {{ errCaptured = e; }},
  }});
  await assert.rejects(respDecompShort.arrayBuffer(), (err) => {{
    assert.match(err.message, /解压后字节数校验失败/);
    assert.match(err.message, /重新加载/);
    return true;
  }});
  assert.ok(errCaptured && /解压后字节数校验失败/.test(errCaptured.message));

  // Valid gzip stream, but manifest claims a smaller uncompressed size -> transform overflow verifier rejects.
  const respDecompOverflow = createChunkedResponse('index.wasm', {{
    encoding: 'gzip',
    mime: 'application/wasm',
    size: Math.max(1, FIXTURE.wasmRaw.length - 5),
    compressedBytes: wasmGz.byteLength,
    parts: [{{ path: 'chunks/index.wasm.00.aaaaaaaaaaaa.gzp', size: wasmGz.byteLength }}],
  }}, {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  await assert.rejects(respDecompOverflow.arrayBuffer(), (err) => {{
    assert.match(err.message, /解压后字节数超出清单声明/);
    assert.match(err.message, /重新加载/);
    return true;
  }});

  // Missing DecompressionStream -> clear Chinese browser upgrade prompt
  const savedDS = globalThis.DecompressionStream;
  try {{
    globalThis.DecompressionStream = undefined;
    assert.throws(() => {{
      createChunkedResponse('index.wasm', parsedV3.files['index.wasm'], {{}}, 'index.wasm', {{
        fetchFn: mockFetch,
        baseUrl: pageBaseUrl,
      }});
    }}, (err) => {{
      assert.match(err.message, /DecompressionStream/);
      assert.match(err.message, /升级/);
      return true;
    }});
  }} finally {{
    globalThis.DecompressionStream = savedDS;
  }}

  // 4) Backward compatibility: v2 manifest format (object parts with path, size, sha256, no encoding)
  const v2Manifest = {{
    version: 2,
    files: {{
      'index.wasm': {{
        mime: 'application/wasm',
        size: expectedAll.byteLength,
        totalBytes: expectedAll.byteLength,
        sha256: 'abc',
        parts: [
          {{ path: 'chunks/index.wasm.00.111111111111.part', size: partA.byteLength, sha256: '111' }},
          {{ path: 'chunks/index.wasm.01.222222222222.part', size: partB.byteLength, sha256: '222' }},
        ],
      }},
    }},
  }};
  const parsedV2 = parseChunksManifest(v2Manifest);
  assert.equal(parsedV2.totalBytes, expectedAll.byteLength);
  assert.equal(parsedV2.totalCompressedBytes, expectedAll.byteLength);
  assert.equal(parsedV2.files['index.wasm'].encoding, 'identity');
  const respV2 = createChunkedResponse('index.wasm', parsedV2.files['index.wasm'], {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  assert.equal(respV2.headers.get('content-type'), 'application/wasm');
  assert.equal(respV2.headers.get('content-length'), String(expectedAll.byteLength));
  const gotV2 = new Uint8Array(await respV2.arrayBuffer());
  assert.deepEqual(gotV2, expectedAll);

  // 5) v2 alternate object format using `file` property
  const v2Alt = parseChunksManifest({{
    version: 2,
    files: {{
      'index.wasm': {{
        parts: [
          {{ file: 'chunks/index.wasm.00.111111111111.part', size: partA.byteLength }},
          {{ file: 'chunks/index.wasm.01.222222222222.part', size: partB.byteLength }},
        ],
      }},
    }},
  }});
  assert.equal(v2Alt.totalBytes, expectedAll.byteLength);
  const respV2Alt = createChunkedResponse('index.wasm', v2Alt.files['index.wasm'], {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  assert.equal(respV2Alt.headers.get('content-type'), 'application/wasm');
  assert.deepEqual(new Uint8Array(await respV2Alt.arrayBuffer()), expectedAll);

  // 6) Legacy v1 manifest format (string array `.partNN` + totalBytes)
  const v1Parsed = parseChunksManifest({{
    version: 1,
    files: {{
      'index.wasm': {{
        mime: 'application/wasm',
        totalBytes: expectedAll.byteLength,
        parts: ['index.wasm.part00', 'index.wasm.part01'],
      }},
    }},
  }});
  assert.equal(v1Parsed.files['index.wasm'].encoding, 'identity');
  const respV1 = createChunkedResponse('index.wasm', v1Parsed.files['index.wasm'], {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  assert.equal(respV1.headers.get('content-type'), 'application/wasm');
  assert.deepEqual(new Uint8Array(await respV1.arrayBuffer()), expectedAll);

  // 7) 404 version-drift error -> clear Chinese retry prompt
  let capturedErr = null;
  const resp404 = createChunkedResponse('index.wasm', {{
    mime: 'application/wasm',
    size: expectedAll.byteLength,
    parts: [{{ path: 'chunks/index.wasm.00.missing000000.part', size: partA.byteLength }}],
  }}, {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
    onChunkError: (e) => {{ capturedErr = e; }},
  }});
  await assert.rejects(resp404.arrayBuffer(), (err) => {{
    assert.match(err.message, /404/);
    assert.match(err.message, /重新加载/);
    assert.match(err.message, /版本/);
    return true;
  }});
  assert.ok(capturedErr && /重新加载/.test(capturedErr.message));

  // 8) Per-part size mismatch error -> clear Chinese retry prompt
  const respPartMismatch = createChunkedResponse('index.wasm', {{
    mime: 'application/wasm',
    size: expectedAll.byteLength,
    parts: [
      {{ path: 'chunks/index.wasm.00.111111111111.part', size: partA.byteLength }},
      {{ path: 'chunks/truncated.part', size: partB.byteLength }},
    ],
  }}, {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  await assert.rejects(respPartMismatch.arrayBuffer(), (err) => {{
    assert.match(err.message, /校验失败/);
    assert.match(err.message, /重新加载/);
    return true;
  }});

  // 9) Total bytes mismatch error (legacy v1 without per-part sizes) -> clear Chinese retry prompt
  const respTotalMismatch = createChunkedResponse('index.wasm', {{
    mime: 'application/wasm',
    totalBytes: expectedAll.byteLength + 100,
    parts: ['index.wasm.part00', 'index.wasm.part01'],
  }}, {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  await assert.rejects(respTotalMismatch.arrayBuffer(), (err) => {{
    assert.match(err.message, /总字节数校验失败/);
    assert.match(err.message, /重新加载/);
    return true;
  }});

  console.log('SHELL_HTML_NODE_CHECKS_OK');
}}

run().catch((err) => {{
  console.error(err);
  process.exit(1);
}});
"""
        proc = subprocess.run(
            ["node", "-e", node_script],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(
            proc.returncode,
            0,
            f"Node shell.html check failed:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}",
        )
        self.assertIn("SHELL_HTML_NODE_CHECKS_OK", proc.stdout)

    def test_06_export_presets_include_filter_and_runtime_audio_assets(self) -> None:
        """Web export_presets.cfg includes *.mid & *.fstep, and all 15 .mid + 15 .fstep assets exist."""
        with tempfile.TemporaryDirectory(prefix="mv_web_preset_t6_") as td:
            root = Path(td)
            cfg_text = bwp._build_export_presets_cfg(
                export_html_path=root / "index.html",
                shell_html_path=SHELL_HTML_PATH,
                release_template_zip=root / "web_release.zip",
            )
            m = re.search(r'^include_filter="([^"]*)"$', cfg_text, flags=re.MULTILINE)
            self.assertIsNotNone(m, "export_presets.cfg must declare include_filter")
            filters = [tok.strip() for tok in m.group(1).split(",") if tok.strip()]
            self.assertIn("*.mid", filters, f"include_filter missing *.mid: {filters}")
            self.assertIn("*.fstep", filters, f"include_filter missing *.fstep: {filters}")

        music_dir = REPO_ROOT / "godot" / "assets" / "music"
        expected_midis = {
            "harbor_morning_breeze.mid",
            "raindrops_on_the_eaves.mid",
            "sunlight_through_the_pines.mid",
            *(f"records/song_{i:02d}.mid" for i in range(1, 13)),
        }
        actual_midis = {p.relative_to(music_dir).as_posix() for p in music_dir.rglob("*.mid")}
        self.assertEqual(len(actual_midis), 15, f"Expected 15 .mid files, found {sorted(actual_midis)}")
        self.assertEqual(actual_midis, expected_midis)
        for rel in sorted(expected_midis):
            fp = music_dir / rel
            self.assertTrue(fp.is_file() and fp.stat().st_size > 0, f"Missing or empty MIDI: {fp}")
            self.assertEqual(fp.read_bytes()[:4], b"MThd", f"Invalid SMF header in {fp}")

        footsteps_dir = REPO_ROOT / "godot" / "assets" / "footsteps"
        expected_fsteps = {
            "grass.fstep",
            "dirt.fstep",
            "sand.fstep",
            "wet_sand.fstep",
            "stone.fstep",
            "brick.fstep",
            "wood.fstep",
            "dock_wood.fstep",
            "rug.fstep",
            "mat.fstep",
            "tile.fstep",
            "snow.fstep",
            "swim.fstep",
            "water_film.fstep",
            "foliage.fstep",
        }
        actual_fsteps = {p.name for p in footsteps_dir.glob("*.fstep")}
        self.assertEqual(len(actual_fsteps), 15, f"Expected 15 .fstep files, found {sorted(actual_fsteps)}")
        self.assertEqual(actual_fsteps, expected_fsteps)
        stale_wavs = list(footsteps_dir.glob("*.wav")) + list(footsteps_dir.glob("*.wav.import"))
        self.assertEqual(stale_wavs, [], f"Stale WAV / .wav.import files remain: {stale_wavs}")
        for name in sorted(expected_fsteps):
            fp = footsteps_dir / name
            self.assertTrue(fp.is_file() and fp.stat().st_size > 20, f"Missing or tiny .fstep: {fp}")
            self.assertEqual(fp.read_bytes()[:4], b"MVFS", f"Invalid MVFS magic in {fp}")

    def test_range_rejects_unexpected_response_before_reading_body(self) -> None:
        for status, interval, length, expected, consumed in [
            (200, "", 1000000000, "HTTP 200", 0),
            (206, "bytes 2-5/9", 4, "Content-Range", 0),
            (206, "bytes 3-6/9", 8, "Content-Length", 0),
            (206, "bytes 3-6/9", 4, "truncated", 2),
        ]:
            with self.subTest(status=status, interval=interval, length=length):
                response = _FakeHttpResponse(b"ab", status)
                response.headers.update({"Content-Length": str(length), "Content-Range": interval})
                with mock.patch.object(bwp.urllib.request, "urlopen", return_value=response):
                    with self.assertRaisesRegex(RuntimeError, expected):
                        bwp._http_range_get(response.geturl(), 3, 6)
                self.assertEqual(response.bytes_read, consumed)

    def test_official_tpz_range_opt_in_and_integrity(self) -> None:
        entries = {"templates/version.txt": b"4.7.2.stable",
                   "templates/web_nothreads_release.zip": b"release",
                   "templates/web_nothreads_debug.zip": b"debug"}
        archive = _make_valid_zip_bytes(entries)
        responses = []
        requests = []

        def serve(req, timeout):
            interval = req.get_header("Range")
            requests.append(interval)
            if mode == "offline":
                raise urllib.error.URLError("injected disconnect")
            if not interval or mode in ("unsupported", "short_full") or (mode == "ignored" and len(requests) > 1):
                response = _FakeHttpResponse(archive)
                if mode == "short_full" and not interval:
                    response.truncate(len(archive) - 3)
            else:
                start, end = map(int, interval[6:].split("-"))
                data = bytearray(archive[start:end + 1])
                if mode == "crc" and data.startswith(b"PK\x01\x02"):
                    data[16] ^= 1
                response = _FakeHttpResponse(bytes(data), 206)
                response.headers["Content-Range"] = f"bytes {start}-{end}/{len(archive)}"
            responses.append(response)
            return response

        for mode, allow, failure in [
            ("unsupported", False, "--allow-full-template-download"),
            ("ignored", False, "--allow-full-template-download"),
            ("offline", True, "injected disconnect"),
            ("crc", True, "CRC mismatch"),
            ("supported", False, ""),
            ("unsupported", True, ""),
            ("short_full", True, "Full TPZ truncated"),
        ]:
            with self.subTest(mode=mode, allow=allow), tempfile.TemporaryDirectory() as td, \
                    mock.patch.object(bwp, "_native_godot_template_dirs", return_value=[]):
                responses.clear()
                requests.clear()
                output = io.StringIO()
                with contextlib.redirect_stdout(output):
                    kwargs = dict(official_template_only=True, urlopen_fn=serve, allow_full_template_download=allow)
                    if failure:
                        with self.assertRaisesRegex(RuntimeError, failure):
                            bwp.ensure_web_templates("4.7.2-stable", Path(td), **kwargs)
                        if mode == "short_full":
                            self.assertEqual(requests, ["bytes=0-0", None])
                            self.assertEqual(sum(r.bytes_read for r in responses), len(archive) - 3)
                        else:
                            self.assertNotIn(None, requests)
                        self.assertFalse(any(p.is_file() for p in Path(td).rglob("*")))
                    else:
                        result = bwp.ensure_web_templates("4.7.2-stable", Path(td), **kwargs)
                        for name, data in entries.items():
                            self.assertEqual((result / Path(name).name).read_bytes(), data)
                if mode in ("unsupported", "ignored"):
                    self.assertEqual(sum(r.bytes_read for r in responses),
                                     len(archive) if allow else (1 if mode == "ignored" else 0))
                    if allow:
                        self.assertEqual(requests, ["bytes=0-0", None])
                        self.assertIn(f"{len(archive)} bytes", output.getvalue())
                elif mode == "supported":
                    self.assertNotIn(None, requests)

    @mock.patch.dict(os.environ, {}, clear=True)
    def test_local_release_template_preserves_explicit_overrides(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            cache = Path(td)
            local = cache / "local/4.7.2.stable/web_nothreads_release.zip"
            local.parent.mkdir(parents=True)
            local.write_bytes(_make_valid_zip_bytes({"godot.wasm": b"local"}))
            installed = bwp.ensure_web_templates("4.7.2-stable", cache)
            self.assertEqual((installed / local.name).read_bytes(), local.read_bytes())
            choose = bwp.resolve_custom_web_template_url
            self.assertEqual(choose("4.7.2-stable", local_template=local, official_template_only=True), "")
            self.assertIn("/other/repo/", choose("4.7.2-stable", local_template=local,
                                                custom_template_repo="other/repo"))
            os.environ["MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL"] = "https://example.org/custom.zip"
            self.assertEqual(choose("4.7.2-stable", local_template=local), "https://example.org/custom.zip")

    def test_rebuilt_local_web_template_is_read_again_at_the_same_url(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            template = Path(td) / "godot.web.zip"
            for version in (b"control", b"candidate"):
                payload = _make_valid_zip_bytes({"godot.wasm": version, "godot.js": b"// engine"})
                template.write_bytes(payload)
                installed = bwp.ensure_web_templates(
                    "4.7.2-stable", Path(td) / "cache", custom_template_url=template.as_uri())
                self.assertEqual((installed / "web_nothreads_release.zip").read_bytes(), payload)

    def test_07_custom_web_template_priority_and_404_fallback_offline(self) -> None:
        """Offline verification of slim custom Web template priority, caching, and safe 404/corrupt fallback to official 4.7.2."""
        # URL resolution precedence & --official-template-only
        with mock.patch.dict(os.environ, {}, clear=False):
            for k in (
                "MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL",
                "MAIVALLEY_CUSTOM_TEMPLATE_URL",
                "MAIVALLEY_CUSTOM_TEMPLATE_REPO",
                "MAIVALLEY_OFFICIAL_TEMPLATE_ONLY",
            ):
                os.environ.pop(k, None)
            self.assertEqual(
                bwp.resolve_custom_web_template_url("4.7.2-stable"),
                "https://github.com/CharTyr/MaiValley/releases/download/godot-templates-4.7.2-stable/web_nothreads_release.zip",
            )
            self.assertEqual(
                bwp.resolve_custom_web_template_url("4.7.2-stable", custom_template_repo="acme/custom-repo"),
                "https://github.com/acme/custom-repo/releases/download/godot-templates-4.7.2-stable/web_nothreads_release.zip",
            )
            self.assertEqual(
                bwp.resolve_custom_web_template_url("4.7.2-stable", official_template_only=True),
                "",
            )
            os.environ["MAIVALLEY_CUSTOM_TEMPLATE_URL"] = "https://cdn.example/common.zip"
            self.assertEqual(bwp.resolve_custom_web_template_url("4.7.2-stable"), "https://cdn.example/common.zip")
            os.environ["MAIVALLEY_CUSTOM_WEB_TEMPLATE_URL"] = "https://cdn.example/web-specific.zip"
            self.assertEqual(
                bwp.resolve_custom_web_template_url("4.7.2-stable"),
                "https://cdn.example/web-specific.zip",
            )
            self.assertEqual(
                bwp.resolve_custom_web_template_url("4.7.2-stable", custom_template_url="https://cdn.example/cli.zip"),
                "https://cdn.example/cli.zip",
            )

        custom_zip_bytes = _make_valid_zip_bytes({"godot.wasm": MINIMAL_ADD_WASM, "godot.js": b"// slim web"})
        official_rel_bytes = _make_valid_zip_bytes({"godot.wasm": b"OFFICIAL_RELEASE"})
        official_dbg_bytes = _make_valid_zip_bytes({"godot.wasm": b"OFFICIAL_DEBUG"})

        with tempfile.TemporaryDirectory(prefix="mv_web_tpl_t7_") as td:
            cache_dir = Path(td) / "cache"
            # Pre-seed official cache to verify offline fallback never touches the network.
            official_dir = cache_dir / "templates" / "4.7.2.stable"
            official_dir.mkdir(parents=True)
            (official_dir / "version.txt").write_text("4.7.2.stable\n", encoding="utf-8")
            (official_dir / "web_nothreads_release.zip").write_bytes(official_rel_bytes)
            (official_dir / "web_nothreads_debug.zip").write_bytes(official_dbg_bytes)

            # 1) Custom template available -> downloaded with short timeout and preferred over official!
            calls: List[tuple] = []

            def fake_urlopen_ok(req, timeout=None):
                calls.append((req.full_url, timeout))
                return _FakeHttpResponse(custom_zip_bytes, status=200)

            with mock.patch.object(bwp, "_native_godot_template_dirs", return_value=[]):
                tpl_dir = bwp.ensure_web_templates(
                    "4.7.2-stable",
                    cache_dir,
                    custom_template_url="https://cdn.example/slim/web_nothreads_release.zip",
                    urlopen_fn=fake_urlopen_ok,
                )
            self.assertEqual(len(calls), 1)
            self.assertEqual(calls[0][0], "https://cdn.example/slim/web_nothreads_release.zip")
            self.assertLessEqual(calls[0][1], bwp.CUSTOM_TEMPLATE_PROBE_TIMEOUT_S)
            self.assertNotEqual(tpl_dir, official_dir)
            self.assertEqual((tpl_dir / "web_nothreads_release.zip").read_bytes(), custom_zip_bytes)
            self.assertTrue((tpl_dir / "web_nothreads_debug.zip").is_file())
            self.assertEqual((tpl_dir / "version.txt").read_text(encoding="utf-8").strip(), "4.7.2.stable")

            # Second call reuses cached custom template without re-downloading.
            with mock.patch.object(bwp, "_native_godot_template_dirs", return_value=[]):
                tpl_dir_2 = bwp.ensure_web_templates(
                    "4.7.2-stable",
                    cache_dir,
                    custom_template_url="https://cdn.example/slim/web_nothreads_release.zip",
                    urlopen_fn=lambda *a, **kw: (_ for _ in ()).throw(AssertionError("should reuse cache")),
                )
            self.assertEqual(tpl_dir_2, tpl_dir)

            # 2) HTTP 404 on custom template -> prints exact fallback line & seamlessly returns official 4.7.2 dir!
            def fake_urlopen_404(req, timeout=None):
                raise urllib.error.HTTPError(req.full_url, 404, "Not Found", hdrs=None, fp=None)

            buf = io.StringIO()
            with mock.patch.object(bwp, "_native_godot_template_dirs", return_value=[]):
                with contextlib.redirect_stdout(buf):
                    fallback_dir = bwp.ensure_web_templates(
                        "4.7.2-stable",
                        cache_dir,
                        custom_template_url="https://cdn.example/missing/web_nothreads_release.zip",
                        urlopen_fn=fake_urlopen_404,
                    )
            self.assertEqual(fallback_dir, official_dir)
            self.assertEqual((fallback_dir / "web_nothreads_release.zip").read_bytes(), official_rel_bytes)
            self.assertIn(
                "[Template] Custom template unavailable (HTTP 404), falling back to official Godot 4.7.2-stable template",
                buf.getvalue(),
            )

            # 3) Corrupt non-zip payload -> cleanly discarded & falls back to official template!
            buf_corrupt = io.StringIO()
            with mock.patch.object(bwp, "_native_godot_template_dirs", return_value=[]):
                with contextlib.redirect_stdout(buf_corrupt):
                    fallback_corrupt = bwp.ensure_web_templates(
                        "4.7.2-stable",
                        cache_dir,
                        custom_template_url="https://cdn.example/corrupt/web_nothreads_release.zip",
                        urlopen_fn=lambda req, timeout=None: _FakeHttpResponse(b"not-a-zip", status=200),
                    )
            self.assertEqual(fallback_corrupt, official_dir)
            self.assertIn("falling back to official Godot 4.7.2-stable template", buf_corrupt.getvalue())

            # 4) --official-template-only skips probing custom template altogether.
            with mock.patch.object(bwp, "_native_godot_template_dirs", return_value=[]):
                official_only_dir = bwp.ensure_web_templates(
                    "4.7.2-stable",
                    cache_dir,
                    custom_template_url="https://cdn.example/unused.zip",
                    official_template_only=True,
                    urlopen_fn=lambda *a, **kw: (_ for _ in ()).throw(AssertionError("must not probe custom")),
                )
            self.assertEqual(official_only_dir, official_dir)

    def test_08_millennium_web_shell_brand_assets_and_ui_style_parity(self) -> None:
        """Verifies Millennium pixel Web loader, WOFF1 subset, boot splash/icon config, and 0 StyleBoxFlat UI drift."""
        shell_src = SHELL_HTML_PATH.read_text(encoding="utf-8")
        self.assertIn("<title>MaiValley</title>", shell_src)
        self.assertIn('font-family: "MaiValleyPixel"', shell_src)
        self.assertIn("data:font/woff;base64,", shell_src)
        self.assertIn('<progress id="mv-progress"', shell_src)
        self.assertIn("window._mvNotifyFirstFrame", shell_src)
        self.assertNotIn("__MV_PIXEL_FONT_WOFF_B64__", shell_src)

        proj_txt = (REPO_ROOT / "godot" / "project.godot").read_text(encoding="utf-8")
        self.assertIn('config/icon="res://assets/ui/maivalley_icon.png"', proj_txt)
        self.assertIn('boot_splash/image="res://assets/ui/maivalley_boot_splash.png"', proj_txt)
        self.assertIn("boot_splash/use_filter=false", proj_txt)
        self.assertIn("environment/defaults/default_clear_color=Color(0.929412, 0.894118, 0.827451, 1)", proj_txt)

        root_svg = (REPO_ROOT / "icon.svg").read_text(encoding="utf-8")
        self.assertNotIn("#478cbf", root_svg, "Default blue Godot robot icon must not remain in root icon.svg")

        # Zero active StyleBoxFlat instantiations across scripts/isle/ui/*.gd
        ui_dir = REPO_ROOT / "godot" / "scripts" / "isle" / "ui"
        for gd_path in sorted(ui_dir.glob("*.gd")):
            for lineno, line in enumerate(gd_path.read_text(encoding="utf-8").splitlines(), 1):
                code = line.split("#", 1)[0]
                self.assertNotIn(
                    "StyleBoxFlat.new()",
                    code,
                    f"{gd_path.name}:{lineno} must use M.make_pixel_input_style / stepped pixel boxes instead of StyleBoxFlat",
                )


    def test_09_tpz_chunked_range_fetch_and_retry_recovery(self) -> None:
        """Large TPZ members fetch in bounded Range chunks and recover from transient connection resets."""
        import random
        payload = random.Random(20261223).randbytes(200_000)
        archive = _make_valid_zip_bytes({"templates/web_nothreads_release.zip": payload})
        seen_ranges: List[str] = []
        fail_once = {"done": False}
        sleeps: List[float] = []

        def fake_urlopen(req, timeout=None):
            rng = req.get_header("Range") or ""
            seen_ranges.append(rng)
            if not rng.startswith("bytes="):
                raise AssertionError(f"Expected Range header, got {rng!r}")
            s_s, e_s = rng[6:].split("-", 1)
            start, end = int(s_s), int(e_s)
            # Simulate a transient network reset on the first large data chunk
            if (end - start + 1) >= 65536 and not fail_once["done"]:
                fail_once["done"] = True
                raise ConnectionResetError("simulated CDN reset mid-chunk")
            chunk = archive[start:end + 1]
            resp = _FakeHttpResponse(chunk, status=206)
            resp.headers["Content-Range"] = f"bytes {start}-{end}/{len(archive)}"
            return resp

        with tempfile.TemporaryDirectory(prefix="mv_tpz_chunk_") as td:
            dst = Path(td) / "web_nothreads_release.zip"
            bwp._extract_tpz_members_via_range(
                "https://example.invalid/godot.tpz",
                {"templates/web_nothreads_release.zip": dst},
                urlopen_fn=fake_urlopen,
                chunk_bytes=65536,
                max_retries=3,
                sleep_fn=sleeps.append,
            )
            self.assertEqual(dst.read_bytes(), payload)
        self.assertTrue(fail_once["done"])
        self.assertEqual(len(sleeps), 1)
        # Multiple Range chunks were requested for the 200 KB member (> 64 KB chunk cap)
        self.assertGreaterEqual(len(seen_ranges), 6)

    def test_10_paged_pckfs_directmap_eviction_transfer_and_refill(self) -> None:
        """Verifies PagedPCKFS holds bootBytes on title/selector, detaches via transfer(0) after island ready, handles XHR/200/Content-Range/mmap errors cleanly, and cancels non-206 probe streams."""
        loader = """
function load(response, file, fileSize, tracker, raw = false) {
    tracker[file] = {loaded: 0, done: false};
    const tr = getTrackedResponse(response, tracker[file]);
    return raw ? tr : tr.arrayBuffer();
}
const GodotFS = {copy_to_fs:function(path,buffer){FS.writeFile(path,new Uint8Array(buffer))}};
function mount(pathOrBuffer, destPath, buf) {
    const file = typeof pathOrBuffer === 'string'
        ? {path: destPath || pathOrBuffer, buffer: buf}
        : {path: destPath, buffer: pathOrBuffer};
    const me = {rtenv: {copyToFS: GodotFS.copy_to_fs}};
    me.rtenv['copyToFS'](file.path, file.buffer);
}
"""
        patched = bwp._patch_boot_buffers(loader)
        script = patched + """
const assert = require('node:assert/strict');
function getTrackedResponse(r) { return r; }
// Deterministic 200 KiB fake PCK starting with GDPC magic
const pckLen = 200 * 1024;
const pckRef = new Uint8Array(pckLen);
pckRef[0] = 0x47; pckRef[1] = 0x44; pckRef[2] = 0x50; pckRef[3] = 0x43;
for (let i = 4; i < pckLen; i++) pckRef[i] = (i * 31 + 17) & 0xff;

let fakeNow = 1000;
global.performance = { now: () => fakeNow };
let rangeReqCount = 0;
let intervalCb = null;
let xhrMode = 'ok';
let failOnce = false;
global.setTimeout = (fn) => { fn(); return 1; };
global.setInterval = (fn) => { intervalCb = fn; return 2; };
global.XMLHttpRequest = class {
    open(method, url, asyncFlag) { this.url = url; this.asyncFlag = asyncFlag; this.headers = {}; this.respHeaders = {}; }
    setRequestHeader(k, v) { this.headers[k.toLowerCase()] = v; }
    getResponseHeader(k) { return this.respHeaders[k.toLowerCase()] || null; }
    overrideMimeType() {}
    send() {
        rangeReqCount++;
        const m = /^bytes=(\\d+)-(\\d+)$/.exec(this.headers['range'] || '');
        const s = Number(m[1]), e = Number(m[2]);
        if (xhrMode === 'network_error') {
            throw new Error('NetworkError: offline');
        }
        if (xhrMode === 'flaky_once' && !failOnce) {
            failOnce = true;
            throw new Error('Transient NetworkError');
        }
        if (xhrMode === 'truncated_200') {
            this.status = 200;
            this.respHeaders['content-range'] = '';
            this.responseText = 'x'.repeat(e - s + 1);
            return;
        }
        if (xhrMode === 'bad_content_range') {
            this.status = 206;
            this.respHeaders['content-range'] = 'bytes 0-' + (e - s) + '/' + pckLen;
            let out = '';
            for (let i = s; i <= e; i++) out += String.fromCharCode(pckRef[i]);
            this.responseText = out;
            return;
        }
        if (xhrMode === 'short_206') {
            this.status = 206;
            this.respHeaders['content-range'] = 'bytes ' + s + '-' + e + '/' + pckLen;
            this.responseText = 'short';
            return;
        }
        this.status = 206;
        this.respHeaders['content-range'] = 'bytes ' + s + '-' + e + '/' + pckLen;
        let out = '';
        for (let i = s; i <= e; i++) out += String.fromCharCode(pckRef[i]);
        this.responseText = out;
    }
};
let probeStatus = 206;
let probeBodyCancelled = false;
global.window = {
    _mvPckRangeUrl: '/chunks/index.pck.00.test.part',
    _mvLoaderRemoved: true,
    _mvIslandReady: false,
    _mvNativeFetch: async (url, opts) => {
        const hdr = (opts && opts.headers && opts.headers.Range) || '';
        assert.equal(hdr, 'bytes=0-3');
        return {
            status: probeStatus,
            headers: { get: (k) => k.toLowerCase() === 'content-range' ? (probeStatus === 206 ? ('bytes 0-3/' + pckLen) : '') : '' },
            body: { cancel: async () => { probeBodyCancelled = true; } },
            arrayBuffer: async () => pckRef.slice(0, 4).buffer,
        };
    },
};
const nodes = {};
const FS = {
    ErrnoError: class extends Error { constructor(c) { super('E' + c); this.name = 'ErrnoError'; this.errno = c; } },
    writeFile(path, bytes) { nodes[path] = { usedBytes: bytes.byteLength, contents: bytes, stream_ops: {} }; },
    lookupPath(path) { return { node: nodes[path] }; },
};

(async () => {
    // Part A: Title/selector stay (>10s after _mvLoaderRemoved) MUST NOT evict bootBytes!
    const bootAb = pckRef.slice().buffer;
    mount('index.pck', 'index.pck', bootAb);
    await new Promise(r => setImmediate(r));
    fakeNow += 15000;
    const stTitle = window._mvPagedPckStats();
    assert.equal(stTitle.islandReady, false);
    assert.equal(stTitle.rangeReady, false);
    assert.equal(stTitle.bootAlive, true);
    assert.equal(intervalCb, null);

    // mmap must fail cleanly with ENODEV (19) instead of touching node.contents === null
    assert.throws(() => nodes['index.pck'].stream_ops.mmap(), (err) => err.name === 'ErrnoError' && err.errno === 19);

    // Enter island -> fires _mvOnIslandReady -> 4-byte Range probe resolves
    window._mvIslandReady = true;
    window._mvOnIslandReady();
    await new Promise(r => setImmediate(r));
    await new Promise(r => setImmediate(r));
    const st0 = window._mvPagedPckStats();
    assert.equal(st0.islandReady, true);
    assert.equal(st0.rangeReady, true);
    assert.equal(st0.bootAlive, true);
    assert.equal(st0.missCount, 0);

    // Boot-phase read comes directly from DirectMap with 0 XHR misses
    const out1 = new Uint8Array(64);
    const n1 = nodes['index.pck'].stream_ops.read(null, out1, 0, 64, 130000);
    assert.equal(n1, 64);
    assert.deepEqual([...out1], [...pckRef.subarray(130000, 130064)]);
    assert.equal(rangeReqCount, 0);

    // Advance quiet window past 2500ms -> bootBytes evicted AND detached via transfer(0)
    fakeNow += 2600;
    intervalCb();
    const st1 = window._mvPagedPckStats();
    assert.equal(st1.bootAlive, false);
    if (typeof ArrayBuffer.prototype.transfer === 'function') {
        assert.equal(bootAb.byteLength, 0);
    }

    // Header page (page 0) stays pinned in RAM -> 0 XHR miss
    const hdrOut = new Uint8Array(16);
    nodes['index.pck'].stream_ops.read(null, hdrOut, 0, 16, 0);
    assert.deepEqual([...hdrOut], [...pckRef.subarray(0, 16)]);
    assert.equal(rangeReqCount, 0);

    // XHR NetworkError -> must catch DOMException/Error, retry once, and throw FS.ErrnoError(5)
    xhrMode = 'network_error';
    const beforeNet = rangeReqCount;
    assert.throws(
        () => nodes['index.pck'].stream_ops.read(null, new Uint8Array(64), 0, 64, 130000),
        (err) => err.name === 'ErrnoError' && err.errno === 5
    );
    assert.equal(rangeReqCount - beforeNet, 2);

    // Truncated HTTP 200 -> must reject with FS.ErrnoError(5), zero silent zero-fill
    xhrMode = 'truncated_200';
    assert.throws(
        () => nodes['index.pck'].stream_ops.read(null, new Uint8Array(64), 0, 64, 130000),
        (err) => err.name === 'ErrnoError' && err.errno === 5
    );

    // Mismatched Content-Range -> must reject with FS.ErrnoError(5)
    xhrMode = 'bad_content_range';
    assert.throws(
        () => nodes['index.pck'].stream_ops.read(null, new Uint8Array(64), 0, 64, 130000),
        (err) => err.name === 'ErrnoError' && err.errno === 5
    );

    // Short 206 body -> must reject with FS.ErrnoError(5)
    xhrMode = 'short_206';
    assert.throws(
        () => nodes['index.pck'].stream_ops.read(null, new Uint8Array(64), 0, 64, 130000),
        (err) => err.name === 'ErrnoError' && err.errno === 5
    );

    // Transient failure once -> retries once and returns exact bytes
    xhrMode = 'flaky_once';
    const out2 = new Uint8Array(128);
    const n2 = nodes['index.pck'].stream_ops.read(null, out2, 0, 128, 130000);
    assert.equal(n2, 128);
    assert.deepEqual([...out2], [...pckRef.subarray(130000, 130128)]);
    assert.equal(window._mvPagedPckStats().missCount, 1);

    // Idle > 4000ms clears LRU pages too
    fakeNow += 4200;
    intervalCb();
    assert.equal(window._mvPagedPckStats().lruPages, 0);

    // Part B: Non-206 Range probe MUST cancel response body and keep bootBytes alive!
    probeStatus = 200;
    probeBodyCancelled = false;
    intervalCb = null;
    window._mvIslandReady = true;
    const bootAb2 = pckRef.slice().buffer;
    mount('index.pck', 'index.pck', bootAb2);
    await new Promise(r => setImmediate(r));
    await new Promise(r => setImmediate(r));
    assert.equal(probeBodyCancelled, true);
    assert.equal(window._mvPagedPckStats().rangeReady, false);
    assert.equal(window._mvPagedPckStats().bootAlive, true);
})().catch(err => { console.error(err); process.exitCode = 1; });
"""
        subprocess.run(["node", "-e", script], check=True, timeout=10)


if __name__ == "__main__":
    unittest.main()
