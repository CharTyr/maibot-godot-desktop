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

echo "=== [1/7] Compiling 39x5 Palette Texture, Fonts & Verifying 46px Residents ==="
python3 "$ROOT_DIR/tools/01_compile_palette_and_sync.py"

echo "=== [2/7] Compiling 6,898-Glyph 12px 1-Bit Pixel Speech Bubble Atlas (Full GB2312 L1+L2) ==="
python3 "$ROOT_DIR/tools/04_build_pixel_bubble_atlas.py"

if [ -n "$BLENDER_BIN" ]; then
  echo "=== [3/7] Building Built-in Sculpted Blocks & Auto-Catalog via Blender ==="
  "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/02_blender_build_kit.py" > "$WORK_TMP/blender_kit.log" 2>&1
  grep "\[OK\]" "$WORK_TMP/blender_kit.log"

  echo "=== [4/7] Auto-Quantizing External Raw RGB .glb/.obj Models (OKLab -> 39x5 Palette) ==="
  if [ ! -f "$ROOT_DIR/assets_raw/ext_vintage_radio.glb" ]; then
    "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/02b_seed_sample_external_glbs.py" > "$WORK_TMP/seed_raw.log" 2>&1
  fi
  "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/03_ingest_external_glb.py" > "$WORK_TMP/blender_ingest.log" 2>&1
  grep "\[OK\]" "$WORK_TMP/blender_ingest.log"
else
  echo "=== [3-4/7] Blender CLI not installed; using pre-built godot/assets/blocks/*.glb ==="
fi

echo "=== [5/7] Importing Godot Project & Auditing All Mesh Triangles (0 Degenerate / 0 Inverted) ==="
run_with_timeout 60 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" --import > "$WORK_TMP/godot_import.log" 2>&1 || true
run_with_timeout 45 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" --script res://tools/audit_r21_meshes.gd

FULL_SUITE=0
for arg in "$@"; do
  if [ "$arg" = "--full" ]; then
    FULL_SUITE=1
  fi
done

echo "=== [6/7] Running 6-Gate Mechanical Contract Linter (with Godot --check-only) ==="
GODOT_BIN="$GODOT_BIN" python3 "$ROOT_DIR/tools/lint_valley_contracts.py" --with-godot

echo "=== [7/7] Running Mai Valley Isle Headless Verification Suite & Agent Bundle ==="
CORE_ISLE_CHECKS=(
  isle_m0_foundation_check
  isle_m1_arrival_check
  isle_m2_activities_check
  isle_m3_economy_check
  isle_m4_community_check
  isle_m5_couture_check
  isle_m5_ocean_check
  isle_m5_visitors_check
  isle_m6_rating_check
  isle_m6_hha_concert_check
  isle_m7_terraforming_check
  isle_m7_genetics_farm_check
  isle_m7_gyroids_cafe_check
  isle_m8_soak_events_check
  isle_m9_heritage_polish_check
  isle_household_check
  isle_nintendo_pathfinding_check
  isle_nintendo_autonomy_check
  isle_ambient_soundscape_check
  isle_woodcraft_studio_check
  isle_save_system_check
)
EXTRA_ISLE_CHECKS=(
  isle_daily_life_check
  isle_gathering_check
  isle_seating_check
  isle_home_routine_check
  isle_resident_edges_check
  isle_agent_handoff_check
  isle_voxel_wardrobe_check
  isle_collision_overlap_check
  isle_pickup_interaction_anim_check
  isle_house_renovation_check
  isle_passport_booklet_check
  isle_boundary_streaming_check
  isle_ecology_check
  isle_tree_grounding_check
)

run_isle_check() {
  local script_name="$1"
  echo "  -> $script_name"
  run_with_timeout 120 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s "tools/${script_name}.gd" -- --no-resident-gateway
}

for t in "${CORE_ISLE_CHECKS[@]}"; do
  run_isle_check "$t"
done
run_with_timeout 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/umbrella_check.gd
run_with_timeout 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/desktop_pet_check.gd

if [ "$FULL_SUITE" -eq 1 ]; then
  for t in "${EXTRA_ISLE_CHECKS[@]}"; do
    run_isle_check "$t"
  done
  run_with_timeout 120 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/isle_full_day_check.gd
  run_with_timeout 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/character_maker_check.gd
  run_with_timeout 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/midi_sequencer_check.gd
  GODOT_BIN="$GODOT_BIN" python3 "$ROOT_DIR/tools/verify_isle_agent.py"
  GODOT_BIN="$GODOT_BIN" python3 "$ROOT_DIR/tools/verify_isle_m4_sdk.py"
  GODOT_BIN="$GODOT_BIN" python3 "$ROOT_DIR/tools/verify_resident_protocol.py"
fi

python3 "$ROOT_DIR/tools/build_resident_agent.py"
echo "=== [DONE] Mai Valley Build, Contract Gate & Isle Verification Pipeline Passed! ==="
