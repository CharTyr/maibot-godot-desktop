#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

FULL_SUITE=0
for arg in "$@"; do
  case "$arg" in
    --full)
      FULL_SUITE=1
      ;;
    *)
      echo "ERROR: Unknown argument: $arg (supported: --full)" >&2
      exit 2
      ;;
  esac
done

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

resolve_python() {
  if [ -n "${PYTHON_BIN:-}" ]; then
    echo "$PYTHON_BIN"
    return
  fi
  local cands=()
  local cand
  while IFS= read -r cand; do
    [ -n "$cand" ] && cands+=("$cand")
  done < <(type -aP python3 2>/dev/null || true)
  for cand in /opt/zerobrew/bin/python3 /opt/homebrew/bin/python3 /usr/local/bin/python3 "$HOME/.local/bin/python3" /usr/bin/python3; do
    [ -x "$cand" ] && cands+=("$cand")
  done
  for cand in "${cands[@]}"; do
    if [ -x "$cand" ] && "$cand" -c "import PIL" >/dev/null 2>&1; then
      echo "$cand"
      return
    fi
  done
  for cand in "${cands[@]}"; do
    if [ -x "$cand" ]; then
      echo "$cand"
      return
    fi
  done
  echo "ERROR: python3 binary not found. Set PYTHON_BIN=/path/to/python3" >&2
  exit 1
}

resolve_blender() {
  if [ "${SKIP_BLENDER:-0}" = "1" ]; then
    echo ""
    return
  fi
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
    "$PYTHON_BIN" - "$secs" "$@" <<'PY'
import subprocess, sys
timeout_s = float(sys.argv[1])
cmd = sys.argv[2:]
proc = subprocess.Popen(cmd)
try:
    rc = proc.wait(timeout=timeout_s)
except subprocess.TimeoutExpired:
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()
    sys.exit(124)
sys.exit(rc)
PY
  fi
}

PYTHON_BIN="$(resolve_python)"
GODOT_BIN="$(resolve_godot)"
BLENDER_BIN="$(resolve_blender)"
WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/mai_valley_build.XXXXXX")"
LAST_LOG=""

on_error() {
  local rc=$?
  if [ -n "$LAST_LOG" ] && [ -f "$LAST_LOG" ]; then
    echo "=== [FAIL] Tail of $LAST_LOG ===" >&2
    tail -n 60 "$LAST_LOG" >&2 || true
  fi
  exit "$rc"
}
cleanup() {
  rm -rf "$WORK_TMP"
}
trap on_error ERR
trap cleanup EXIT

if [ "$(uname -s)" = "Linux" ] && [ -z "${XDG_RUNTIME_DIR:-}" ]; then
  export XDG_RUNTIME_DIR="$WORK_TMP/xdg_run"
  mkdir -p "$XDG_RUNTIME_DIR"
  chmod 700 "$XDG_RUNTIME_DIR"
fi

# Run any Godot or Python verification subprocess inside a fresh isolated HOME/XDG sandbox
# so host developer credentials, resident_gateway_port.json, CAS cache, and user:// saves are never touched.
run_isolated() {
  local label="$1"
  local secs="$2"
  shift 2
  local iso_home
  iso_home="$(mktemp -d "$WORK_TMP/iso_${label}.XXXXXX")"
  mkdir -p "$iso_home/data" "$iso_home/cfg" "$iso_home/cache" "$iso_home/appdata" "$iso_home/localappdata"
  local rc=0
  env \
    -u MAIVALLEY_RELAY_TOKEN \
    HOME="$iso_home" \
    XDG_DATA_HOME="$iso_home/data" \
    XDG_CONFIG_HOME="$iso_home/cfg" \
    XDG_CACHE_HOME="$iso_home/cache" \
    APPDATA="$iso_home/appdata" \
    LOCALAPPDATA="$iso_home/localappdata" \
    GODOT_BIN="$GODOT_BIN" \
    PYTHON_BIN="$PYTHON_BIN" \
    bash -c '
      secs="$1"; shift
      if command -v timeout >/dev/null 2>&1; then
        timeout -k 5s "${secs}s" "$@"
      elif command -v gtimeout >/dev/null 2>&1; then
        gtimeout -k 5s "${secs}s" "$@"
      else
        "$PYTHON_BIN" - "$secs" "$@" <<'\''PY'\''
import subprocess, sys
timeout_s = float(sys.argv[1])
proc = subprocess.Popen(sys.argv[2:])
try:
    sys.exit(proc.wait(timeout=timeout_s))
except subprocess.TimeoutExpired:
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()
    sys.exit(124)
PY
      fi
    ' _ "$secs" "$@" || rc=$?
  rm -rf "$iso_home"
  return "$rc"
}

echo "=== [1/7] Compiling 39x5 Palette Texture, Fonts & Verifying 46px Residents ==="
"$PYTHON_BIN" "$ROOT_DIR/tools/01_compile_palette_and_sync.py"

echo "=== [2/7] Compiling 6,898-Glyph 12px 1-Bit Pixel Speech Bubble Atlas (Full GB2312 L1+L2) ==="
"$PYTHON_BIN" "$ROOT_DIR/tools/04_build_pixel_bubble_atlas.py"

if [ -n "$BLENDER_BIN" ]; then
  echo "=== [3/7] Building Built-in Sculpted Blocks & Auto-Catalog via Blender ==="
  LAST_LOG="$WORK_TMP/blender_kit.log"
  "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/02_blender_build_kit.py" > "$LAST_LOG" 2>&1
  grep "\[OK\]" "$LAST_LOG"

  echo "=== [4/7] Auto-Quantizing External Raw RGB .glb/.obj Models (OKLab -> 39x5 Palette) ==="
  if [ ! -f "$ROOT_DIR/assets_raw/ext_vintage_radio.glb" ]; then
    LAST_LOG="$WORK_TMP/seed_raw.log"
    "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/02b_seed_sample_external_glbs.py" > "$LAST_LOG" 2>&1
  fi
  LAST_LOG="$WORK_TMP/blender_ingest.log"
  "$BLENDER_BIN" --background --python "$ROOT_DIR/tools/03_ingest_external_glb.py" > "$LAST_LOG" 2>&1
  grep "\[OK\]" "$LAST_LOG"
  LAST_LOG=""
elif [ "${SKIP_BLENDER:-0}" = "1" ]; then
  echo "=== [3-4/7] SKIP_BLENDER=1 set; using pre-built godot/assets/blocks/*.glb ==="
else
  echo "=== [3-4/7] Blender CLI not installed; using pre-built godot/assets/blocks/*.glb ==="
fi

echo "=== [5/7] Importing Godot Project & Auditing All Mesh Triangles (0 Degenerate / 0 Inverted) ==="
LAST_LOG="$WORK_TMP/godot_import.log"
run_isolated "godot_import" 60 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" --import > "$LAST_LOG" 2>&1 || true
LAST_LOG=""
if [ -f "$ROOT_DIR/godot/tools/audit_r21_meshes.gd" ]; then
  run_isolated "audit_r21_meshes" 45 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" --script res://tools/audit_r21_meshes.gd
fi

echo "=== [6/7] Running 7-Gate Mechanical Contract Linter & Pure-Python Tool Unit Tests ==="
GODOT_BIN="$GODOT_BIN" "$PYTHON_BIN" "$ROOT_DIR/tools/lint_valley_contracts.py" --with-godot
"$PYTHON_BIN" -m unittest discover -s "$ROOT_DIR/tools" -p "test_ws_relay_and_sdk.py"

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
  isle_terraform_stock_check
  isle_archipelago_reclamation_check
  isle_craftable_bridge_incline_check
  isle_outdoor_landscaping_craft_check
  isle_personal_yard_co_build_check
  isle_home_visit_session_check
  isle_home_visit_snapshot_privacy_check
  isle_home_visit_permissions_check
  isle_home_visit_commerce_bulletin_check
  isle_m7_genetics_farm_check
  isle_m7_gyroids_cafe_check
  isle_m8_soak_events_check
  isle_m9_heritage_polish_check
  isle_household_check
  isle_multi_resident_phase1_check
  isle_multi_resident_phase2_check
  isle_multi_resident_phase3_check
  isle_multi_resident_phase4_check
  isle_multi_resident_phase5_check
  isle_contiguous_buildings_check
  isle_voxel_blocks_check
  isle_nintendo_pathfinding_check
  isle_nintendo_autonomy_check
  isle_autonomy_pacing_check
  isle_critter_pixel_clean_check
  isle_ambient_soundscape_check
  isle_woodcraft_studio_check
  isle_save_system_check
  isle_title_screen_check
  isle_keepsake_photo_check
  isle_habitat_ecology_check
  isle_weather_tide_culinary_check
  isle_procedural_cooking_check
  isle_biome_expedition_check
  isle_cabin_theme_exhibition_check
  isle_creative_cocreation_check
  isle_v1_ha_cozy_polish_check
  isle_ui_text_truncation_check
  isle_thumb_cache_check
  isle_perf_smoke_check
)
EXTRA_ISLE_CHECKS=(
  isle_daily_life_check
  isle_gathering_check
  isle_seating_check
  isle_home_routine_check
  isle_resident_edges_check
  isle_agent_handoff_check
  isle_voxel_wardrobe_check
  mc_skin_import_check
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
  run_isolated "$script_name" 120 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s "tools/${script_name}.gd" -- --no-resident-gateway
}

for t in "${CORE_ISLE_CHECKS[@]}"; do
  run_isle_check "$t"
done
run_isolated "umbrella_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/umbrella_check.gd -- --no-resident-gateway
run_isolated "desktop_pet_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/desktop_pet_check.gd -- --no-resident-gateway

if [ "$FULL_SUITE" -eq 1 ]; then
  for t in "${EXTRA_ISLE_CHECKS[@]}"; do
    run_isle_check "$t"
  done
  run_isolated "isle_full_day_check" 120 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/isle_full_day_check.gd -- --no-resident-gateway
  run_isolated "character_maker_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/character_maker_check.gd -- --no-resident-gateway
  run_isolated "midi_sequencer_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/midi_sequencer_check.gd -- --no-resident-gateway
  run_isolated "verify_isle_agent" 180 "$PYTHON_BIN" "$ROOT_DIR/tools/verify_isle_agent.py"
  run_isolated "verify_isle_m4_sdk" 180 "$PYTHON_BIN" "$ROOT_DIR/tools/verify_isle_m4_sdk.py"
  run_isolated "verify_agent_overhaul_e2e" 180 "$PYTHON_BIN" "$ROOT_DIR/tools/verify_agent_overhaul_e2e.py"
fi

"$PYTHON_BIN" "$ROOT_DIR/tools/build_resident_agent.py"
echo "=== [DONE] Mai Valley Build, Contract Gate & Isle Verification Pipeline Passed! ==="
