#!/usr/bin/env python3
"""Unit tests for MaiValley Web fingerprinted chunking, long-term caching & cross-version rollout."""

from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Dict, List

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parents[1]
SHELL_HTML_PATH = REPO_ROOT / "valley" / "web" / "shell.html"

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


def _write_mock_export(out_dir: Path, wasm_bytes: bytes, pck_bytes: bytes) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "index.html").write_text("<!doctype html><html><body>mock</body></html>\n", encoding="utf-8")
    (out_dir / "index.js").write_text('var Module={};Module["initFS"]=GodotFS.init;\n', encoding="utf-8")
    (out_dir / "index.wasm").write_bytes(wasm_bytes)
    (out_dir / "index.pck").write_bytes(pck_bytes)


class TestWebPagesChunkCache(unittest.TestCase):
    def test_01_initial_build_real_size_budget_fingerprints_and_headers(self) -> None:
        """Initial build with >20 MiB mock wasm & pck verifies fingerprints, v2 manifest, _headers, and <24 MiB cap."""
        with tempfile.TemporaryDirectory(prefix="mv_web_chunk_t1_") as td:
            out_dir = Path(td) / "dist_v1"
            wasm_bytes = _deterministic_bytes(b"wasm-v1", 21 * 1024 * 1024 + 123)  # > 20 MiB -> 2 parts (18 MiB + ~3 MiB)
            pck_bytes = _deterministic_bytes(b"pck-v1", 20 * 1024 * 1024 + 456)  # > 20 MiB -> 2 parts
            _write_mock_export(out_dir, wasm_bytes, pck_bytes)

            manifest, (max_file, max_bytes, total_bytes) = bwp.finalize_web_dist(out_dir)

            # Originals removed, hard cap strictly < 24 MiB for every file in out_dir.
            self.assertFalse((out_dir / "index.wasm").exists())
            self.assertFalse((out_dir / "index.pck").exists())
            self.assertGreater(total_bytes, len(wasm_bytes) + len(pck_bytes))
            self.assertLess(max_bytes, bwp.HARD_MAX_FILE_BYTES)
            self.assertTrue(max_file.startswith("chunks/"))
            for fp in out_dir.rglob("*"):
                if fp.is_file():
                    self.assertLess(fp.stat().st_size, bwp.HARD_MAX_FILE_BYTES, f"File exceeds 24 MiB: {fp}")

            # Manifest schema & content integrity.
            self.assertEqual(manifest["version"], 2)
            self.assertEqual(manifest["chunksDir"], "chunks")
            self.assertEqual(manifest["retainedParts"], [])
            self.assertEqual(set(manifest["files"].keys()), {"index.wasm", "index.pck"})

            for name, raw_bytes, expected_mime in (
                ("index.wasm", wasm_bytes, "application/wasm"),
                ("index.pck", pck_bytes, "application/octet-stream"),
            ):
                entry = manifest["files"][name]
                self.assertEqual(entry["mime"], expected_mime)
                self.assertEqual(entry["size"], len(raw_bytes))
                self.assertEqual(entry["totalBytes"], len(raw_bytes))
                self.assertEqual(entry["sha256"], hashlib.sha256(raw_bytes).hexdigest())
                self.assertEqual(len(entry["parts"]), 2)

                reassembled = bytearray()
                for idx, part in enumerate(entry["parts"]):
                    part_path = out_dir / part["path"]
                    self.assertTrue(part_path.is_file(), f"Missing chunk file {part_path}")
                    chunk_data = part_path.read_bytes()
                    part_sha = hashlib.sha256(chunk_data).hexdigest()
                    self.assertEqual(part["size"], len(chunk_data))
                    self.assertEqual(part["sha256"], part_sha)
                    expected_rel = f"chunks/{name}.{idx:02d}.{part_sha[:12]}.part"
                    self.assertEqual(part["path"], expected_rel)
                    self.assertLess(len(chunk_data), bwp.HARD_MAX_FILE_BYTES)
                    reassembled.extend(chunk_data)
                self.assertEqual(bytes(reassembled), raw_bytes)

            # Differentiated _headers assertions.
            headers_text = (out_dir / "_headers").read_text(encoding="utf-8")
            self.assertNotIn("Cross-Origin-Opener-Policy", headers_text)
            self.assertNotIn("Cross-Origin-Embedder-Policy", headers_text)
            self.assertNotIn("/*.part*", headers_text)
            rules = _parse_cf_headers(headers_text)

            self.assertIn("/chunks/*", rules)
            self.assertEqual(rules["/chunks/*"]["Cache-Control"], "public, max-age=31536000, immutable")
            self.assertEqual(rules["/chunks/*"]["Content-Type"], "application/octet-stream")

            for entry_pat in ("/", "/index.html", "/chunks-manifest.json", "/maivalley-config.js", "/*.js"):
                self.assertIn(entry_pat, rules)
                cc = rules[entry_pat]["Cache-Control"]
                self.assertTrue(
                    ("no-cache" in cc or "max-age=0" in cc) and "must-revalidate" in cc,
                    f"Entry rule {entry_pat} must revalidate immediately, got: {cc}",
                )
                self.assertNotIn("immutable", cc)

    def test_02_incremental_rollout_retains_prev_and_evicts_gen_minus_2(self) -> None:
        """Build 1 -> Build 2 (pck-only change) -> Build 3 verifies WASM reuse, prev retention & gen-2 eviction."""
        split_th = 64 * 1024  # 64 KiB
        chunk_sz = 48 * 1024  # 48 KiB -> 120 KiB files split into 3 parts (48 + 48 + 24 KiB)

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
            bwp.finalize_web_dist(cap_v1, split_threshold_bytes=split_th, chunk_size_bytes=chunk_sz)
            _write_mock_export(cap_v2, wasm, _deterministic_bytes(b"guard-pck-v2", 100 * 1024))
            (cap_v2 / "index.particle.js").write_text("// keep me\n", encoding="utf-8")
            m_cap, _ = bwp.finalize_web_dist(
                cap_v2,
                prev_chunks_dir=cap_v1,
                retain_prev_chunks=True,
                max_retained_chunks=1,  # pck needs 3 parts -> skipped atomically
                split_threshold_bytes=split_th,
                chunk_size_bytes=chunk_sz,
            )
            self.assertEqual(m_cap["retainedParts"], [])
            self.assertTrue((cap_v2 / "index.particle.js").is_file())

    def test_05_shell_html_manifest_parser_and_streaming_reassembler_via_node(self) -> None:
        """Executes the real chunk runtime extracted from valley/web/shell.html under Node.js."""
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

        node_script = f"""
'use strict';
const assert = require('node:assert/strict');
const pageBaseUrl = new URL('https://maivalley.example/');
let nativeFetch = async () => {{ throw new Error('unused'); }};

{runtime_js}

async function run() {{
  const partA = new Uint8Array([0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]); // wasm magic + version
  const partB = new Uint8Array([0xaa, 0xbb, 0xcc, 0xdd, 0xee]);
  const expectedAll = new Uint8Array([...partA, ...partB]);

  function makeChunkedBody(bytes) {{
    // Split into 2 tiny stream reads to exercise ReadableStream multi-pull streaming.
    const mid = Math.floor(bytes.length / 2);
    let step = 0;
    return new ReadableStream({{
      pull(controller) {{
        if (step === 0) {{
          step = 1;
          controller.enqueue(bytes.slice(0, mid));
        }} else if (step === 1) {{
          step = 2;
          controller.enqueue(bytes.slice(mid));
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
  }};

  async function mockFetch(url) {{
    if (Object.prototype.hasOwnProperty.call(mockStore, url)) {{
      return new Response(makeChunkedBody(mockStore[url]), {{ status: 200 }});
    }}
    return new Response('Not Found', {{ status: 404 }});
  }}

  // 1) New v2 manifest format (object parts with path, size, sha256)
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
  const respV2 = createChunkedResponse('index.wasm', parsedV2.files['index.wasm'], {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  assert.equal(respV2.headers.get('content-type'), 'application/wasm');
  assert.equal(respV2.headers.get('content-length'), String(expectedAll.byteLength));
  const gotV2 = new Uint8Array(await respV2.arrayBuffer());
  assert.deepEqual(gotV2, expectedAll);

  // 2) v2 alternate object format using `file` property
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

  // 3) Legacy v1 manifest format (string array `.partNN` + totalBytes)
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
  const respV1 = createChunkedResponse('index.wasm', v1Parsed.files['index.wasm'], {{}}, 'index.wasm', {{
    fetchFn: mockFetch,
    baseUrl: pageBaseUrl,
  }});
  assert.equal(respV1.headers.get('content-type'), 'application/wasm');
  assert.deepEqual(new Uint8Array(await respV1.arrayBuffer()), expectedAll);

  // 4) 404 version-drift error -> clear Chinese retry prompt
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

  // 5) Per-part size mismatch error -> clear Chinese retry prompt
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

  // 6) Total bytes mismatch error (legacy v1 without per-part sizes) -> clear Chinese retry prompt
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

        music_dir = REPO_ROOT / "valley" / "godot" / "assets" / "music"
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

        footsteps_dir = REPO_ROOT / "valley" / "godot" / "assets" / "footsteps"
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


if __name__ == "__main__":
    unittest.main()
