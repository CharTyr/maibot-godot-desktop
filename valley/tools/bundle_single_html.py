#!/usr/bin/env python3
"""
Mai Valley · 将模块化源码 src/*.js 与 dev.html 重新内联打包为单文件零依赖 index.html。
用法：
  python3 valley/tools/bundle_single_html.py
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOD_ORDER = [
    "src/config.js",
    "src/palette.js",
    "src/audio.js",
    "src/shaders.js",
    "src/sprites-trees.js",
    "src/sprites-characters.js",
    "src/character-registry.js",
    "src/sprites-houses.js",
    "src/sprites-furniture.js",
    "src/sprites-items.js",
    "src/grid-inventory.js",
    "src/world-data.js",
    "src/save-system.js",
    "src/agent-brain.js",
    "src/gameplay.js",
    "src/indoor-renderer.js",
    "src/char-customizer.js",
    "src/ui-hud.js",
    "src/main.js",
]

IMPORT_RE = re.compile(
    r"^\s*import\s+(?:[\s\S]*?\s+from\s+)?['\"][^'\"]+['\"];?\s*$",
    re.MULTILINE,
)
EXPORT_RE = re.compile(
    r"^(\s*)export\s+(?:default\s+)?(const|let|var|async\s+function|function|class)\s+",
    re.MULTILINE,
)
RESIDUAL_EXPORT_RE = re.compile(r"^\s*export\b", re.MULTILINE)


def bundle():
    chunks = []
    for rel in MOD_ORDER:
        full_path = os.path.join(ROOT, rel)
        if not os.path.exists(full_path):
            raise FileNotFoundError(f"缺少待打包模块: {full_path}")
        code = open(full_path, "r", encoding="utf-8").read()
        code = IMPORT_RE.sub("", code)
        code = EXPORT_RE.sub(r"\1\2 ", code)
        leftover = RESIDUAL_EXPORT_RE.findall(code)
        if leftover:
            raise SyntaxError(f"模块 {rel} 剥离后仍残留 export 语法: {leftover}")
        chunks.append(f"      // --- Module: {rel} ---\n" + code.strip())

    dev_html = open(os.path.join(ROOT, "dev.html"), "r", encoding="utf-8").read()
    inline_script = (
        "  <script>\n    (function () {\n      'use strict';\n\n"
        + "\n\n".join(chunks)
        + "\n    })();\n  </script>"
    )
    marker = '  <script type="module" src="./src/main.js"></script>'
    if marker not in dev_html:
        raise ValueError("dev.html 中未找到模块脚本入口标记")
    out_html = dev_html.replace(marker, inline_script)

    out_path = os.path.join(ROOT, "index.html")
    with open(out_path, "w", encoding="utf-8") as f:
        f.write(out_html)
    print(f"[OK] 已从 {len(MOD_ORDER)} 个 src/ 模块重新打包生成单文件可运行版: {out_path} ({len(out_html)} bytes)")
    return out_path


if __name__ == "__main__":
    bundle()
