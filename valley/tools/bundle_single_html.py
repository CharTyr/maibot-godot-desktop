#!/usr/bin/env python3
"""
Mai Valley · 将模块化源码 src/*.js 与 dev.html 重新内联打包为单文件零依赖 index.html。
用法：
  python3 valley/tools/bundle_single_html.py
"""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOD_ORDER = [
    "src/config.js",
    "src/audio.js",
    "src/shaders.js",
    "src/sprites-trees.js",
    "src/sprites-characters.js",
    "src/character-registry.js",
    "src/main.js",
]

IMPORT_RE = re.compile(r"^\s*import\s+\{[\s\S]*?\}\s+from\s+['\"][^'\"]+['\"];\s*", re.MULTILINE)
EXPORT_RE = re.compile(r"^(\s*)export\s+(const|let|var|function)\s+", re.MULTILINE)

chunks = []
for rel in MOD_ORDER:
    code = open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()
    code = IMPORT_RE.sub("", code)
    code = EXPORT_RE.sub(r"\1\2 ", code)
    chunks.append(f"      // --- Module: {rel} ---\n" + code.strip())

dev_html = open(os.path.join(ROOT, "dev.html"), "r", encoding="utf-8").read()
inline_script = "  <script>\n    (function () {\n      'use strict';\n\n" + "\n\n".join(chunks) + "\n    })();\n  </script>"
out_html = dev_html.replace('  <script type="module" src="./src/main.js"></script>', inline_script)

out_path = os.path.join(ROOT, "index.html")
with open(out_path, "w", encoding="utf-8") as f:
    f.write(out_html)
print(f"[OK] 已从 src/ 重新打包生成单文件可运行版: {out_path} ({len(out_html)} bytes)")
