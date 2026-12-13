#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

resolve_godot() {
  if [ -n "${GODOT_BIN:-}" ]; then
    echo "$GODOT_BIN"
    return
  fi
  for cand in godot godot4 "/Applications/Godot.app/Contents/MacOS/Godot"; do
    if command -v "$cand" >/dev/null 2>&1; then
      command -v "$cand"
      return
    elif [ -x "$cand" ]; then
      echo "$cand"
      return
    fi
  done
  echo "ERROR: Godot binary not found. Set GODOT_BIN=/path/to/godot" >&2
  exit 1
}

resolve_blender() {
  if [ -n "${BLENDER_BIN:-}" ]; then
    echo "$BLENDER_BIN"
    return
  fi
  for cand in blender "/Applications/Blender.app/Contents/MacOS/Blender"; do
    if command -v "$cand" >/dev/null 2>&1; then
      command -v "$cand"
      return
    elif [ -x "$cand" ]; then
      echo "$cand"
      return
    fi
  done
  echo ""
}

run_with_timeout() {
  local secs="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout -k 5s "${secs}s" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then
    gtimeout -k 5s "${secs}s" "$@"
  else
    "$@"
  fi
}

GODOT_BIN="$(resolve_godot)"
BLENDER_BIN="$(resolve_blender)"
WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/mai_valley_build.XXXXXX")"
cleanup() {
  rm -rf "$WORK_TMP"
}
trap cleanup EXIT

if [ "$(uname -s)" = "Linux" ] && [ -z "${XDG_RUNTIME_DIR:-}" ]; then
  export XDG_RUNTIME_DIR="$WORK_TMP/xdg_run"
  mkdir -p "$XDG_RUNTIME_DIR"
  chmod 700 "$XDG_RUNTIME_DIR"
fi

DISPLAY_PREFIX=()
if [ "$(uname -s)" = "Linux" ] && [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
  if command -v xvfb-run >/dev/null 2>&1; then
    DISPLAY_PREFIX=(xvfb-run -a -s "-screen 0 1320x828x24")
  fi
fi

echo "=== [1/6] Compiling 39x5 Palette Texture, Fonts & Verifying 46px Residents ==="
python3 "$ROOT_DIR/tools/01_compile_palette_and_sync.py"

echo "=== [2/6] Compiling 6,898-Glyph 12px 1-Bit Pixel Speech Bubble Atlas (Full GB2312 L1+L2) ==="
python3 "$ROOT_DIR/tools/04_build_pixel_bubble_atlas.py"

if [ -n "$BLENDER_BIN" ]; then
  echo "=== [3/6] Building Built-in Sculpted Blocks & Auto-Catalog via Blender ==="
  "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/02_blender_build_kit.py" > "$WORK_TMP/blender_kit.log" 2>&1
  grep "\[OK\]" "$WORK_TMP/blender_kit.log"

  echo "=== [4/6] Auto-Quantizing External Raw RGB .glb/.obj Models (OKLab -> 39x5 Palette) ==="
  if [ ! -f "$ROOT_DIR/assets_raw/ext_vintage_radio.glb" ]; then
    "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/02b_seed_sample_external_glbs.py" > "$WORK_TMP/seed_raw.log" 2>&1
  fi
  "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/03_ingest_external_glb.py" > "$WORK_TMP/blender_ingest.log" 2>&1
  grep "\[OK\]" "$WORK_TMP/blender_ingest.log"
else
  echo "=== [3-4/6] Blender CLI not installed; using pre-built godot/assets/blocks/*.glb ==="
fi

echo "=== [5/6] Importing Godot Project & Auditing All Mesh Triangles (0 Degenerate / 0 Inverted) ==="
run_with_timeout 60 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" --import > "$WORK_TMP/godot_import.log" 2>&1 || true
run_with_timeout 45 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" --script res://tools/audit_r21_meshes.gd
run_with_timeout 45 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/character_validator.gd

echo "=== [6/6] Running Forward+ Pixel Pipeline & ACP JSON-RPC 2.0 Verification ==="
if [ "${#DISPLAY_PREFIX[@]}" -gt 0 ]; then
  run_with_timeout 120 "${DISPLAY_PREFIX[@]}" "$GODOT_BIN" --audio-driver Dummy --path "$ROOT_DIR/godot" --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase2_check.gd
else
  run_with_timeout 120 "$GODOT_BIN" --audio-driver Dummy --path "$ROOT_DIR/godot" --rendering-method forward_plus --fixed-fps 30 -s tools/r32_phase2_check.gd
fi
GODOT_BIN="$GODOT_BIN" python3 "$ROOT_DIR/tools/verify_r32_phase1_suite.py"

echo "=== [DONE] Mai Valley v3 (r32.0-p2) Asset Build & Verification Pipeline Passed! ==="
