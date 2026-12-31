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
  for cand in "${cands[@]+"${cands[@]}"}"; do
    if [ -x "$cand" ] && "$cand" -c "import PIL" >/dev/null 2>&1; then
      echo "$cand"
      return
    fi
  done
  for cand in "${cands[@]+"${cands[@]}"}"; do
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
"$PYTHON_BIN" -m unittest discover -s "$ROOT_DIR/tools" -p "test_resident_context_and_wait.py"

echo "=== [7/7] Running Mai Valley Isle Headless Verification Suite & Agent Bundle ==="
CORE_ISLE_CHECKS=(
  isle_m0_foundation_check
  isle_m1_arrival_check
  isle_partner_stroll_check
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
  isle_resident_standby_check
  isle_resident_traits_check
  isle_resident_team_check
  isle_team_materials_check
  isle_phase2c_and_phase3_life_check
  isle_shared_storage_check
  isle_resident_rail_check
  isle_multi_resident_phase4_check
  isle_multi_resident_phase5_check
  isle_venue_foundation_check
  isle_venue_renovation_and_world_check
  isle_player_commerce_engine_check
  isle_phase4_and_phase5_e2e_check
  isle_offline_resident_life_check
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
EXTENDED_ISLE_CHECKS=(
  # Startup, perf & rendering gates
  isle_boot_warmup_check
  isle_staged_startup_check
  isle_terrain_pregen_check
  isle_flora_and_save_cache_check
  isle_season_init_and_tree_prewarm_check
  isle_lake_horizon_culling_check
  # P0 save integrity, security & gateway backpressure
  isle_p0_save_corruption_check
  isle_p0_security_and_ugc_check
  isle_gateway_backpressure_check
  # Harbor & Tabletop offline suites
  isle_harbor_phase1_check
  isle_harbor_wave2a_social_econ_check
  isle_harbor_wave2b_multiplayer_check
  isle_harbor_phase5_buildings_check
  isle_harbor_phase6_nye_photo_check
  isle_tabletop_core_check
  isle_tabletop_ui_and_harbor_check
  isle_tabletop_agent_check
  # UI, Companion, Web runtime, ecology & acoustics
  isle_onboarding_3d_preview_check
  isle_free_wardrobe_dev_check
  isle_hud_phone_dblclick_r34_check
  isle_miles_and_scrollbar_ux_check
  isle_mv03_camera_follow_check
  isle_r34_gameplay_ecology_check
  isle_desktop_pet_mode_check
  isle_maibot_companion_check
  isle_web_runtime_check
  nature_check
)
SWARM_ISLE_CHECKS=(
  isle_swarm_property_invariants_check
  isle_craft_six_pillars_check
  isle_swarm_10k_chaos_bots_check
  isle_swarm_1000_rat_matches_check
  isle_swarm_loot_visit_invariants_check
  isle_plaza_200_firework_carts_bench
)

BUILD_ALL_JOBS="${BUILD_ALL_JOBS:-4}"
if ! [[ "$BUILD_ALL_JOBS" =~ ^[0-9]+$ ]] || [ "$BUILD_ALL_JOBS" -lt 1 ]; then
  BUILD_ALL_JOBS=1
fi

is_serial_isle_check() {
  case "$1" in
    isle_perf_smoke_check|isle_nintendo_pathfinding_check|isle_hud_phone_dblclick_r34_check|isle_staged_startup_check|isle_plaza_200_firework_carts_bench|isle_craft_six_pillars_check)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

check_timeout_secs() {
  case "$1" in
    isle_swarm_10k_chaos_bots_check|isle_swarm_1000_rat_matches_check|isle_swarm_loot_visit_invariants_check|isle_plaza_200_firework_carts_bench)
      echo 240
      ;;
    *)
      echo 120
      ;;
  esac
}

run_isle_check() {
  local script_name="$1"
  local log_file="$WORK_TMP/${script_name}.log"
  local secs
  secs="$(check_timeout_secs "$script_name")"
  LAST_LOG="$log_file"
  echo "  -> $script_name"
  run_isolated "$script_name" "$secs" "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s "tools/${script_name}.gd" -- --no-resident-gateway > "$log_file" 2>&1
  LAST_LOG=""
  echo "  [PASS] $script_name"
}

run_isle_batch() {
  local batch_label="$1"
  shift
  local scripts=("$@")
  local total="${#scripts[@]}"
  local jobs="$BUILD_ALL_JOBS"
  if [ "$total" -eq 0 ]; then
    return 0
  fi
  if [ "$jobs" -le 1 ] || [ "$total" -le 1 ]; then
    local t_seq
    for t_seq in "${scripts[@]}"; do
      run_isle_check "$t_seq"
    done
    return 0
  fi

  echo "  [batch:${batch_label}] running ${total} isolated checks (jobs=${jobs})"
  local log_dir="$WORK_TMP/batch_${batch_label}"
  mkdir -p "$log_dir"
  local active_pids=()
  local active_names=()
  local active_logs=()
  local failed_name=""
  local failed_rc=0
  local failed_log=""

  _reap_batch_workers() {
    local drain_all="${1:-0}"
    while [ "${#active_pids[@]}" -gt 0 ]; do
      local next_pids=()
      local next_names=()
      local next_logs=()
      local reaped=0
      local idx
      for idx in "${!active_pids[@]}"; do
        local pid="${active_pids[$idx]}"
        local nm="${active_names[$idx]}"
        local lg="${active_logs[$idx]}"
        if [ "$drain_all" -eq 1 ] || ! kill -0 "$pid" 2>/dev/null; then
          local rc=0
          wait "$pid" || rc=$?
          reaped=1
          if [ "$rc" -ne 0 ]; then
            echo "  [FAIL] $nm (rc=$rc)" >&2
            if [ "$failed_rc" -eq 0 ]; then
              failed_name="$nm"
              failed_rc="$rc"
              failed_log="$lg"
            fi
          else
            echo "  [PASS] $nm"
          fi
        else
          next_pids+=("$pid")
          next_names+=("$nm")
          next_logs+=("$lg")
        fi
      done
      active_pids=("${next_pids[@]+"${next_pids[@]}"}")
      active_names=("${next_names[@]+"${next_names[@]}"}")
      active_logs=("${next_logs[@]+"${next_logs[@]}"}")
      if [ "$drain_all" -eq 1 ]; then
        break
      fi
      if [ "$reaped" -eq 1 ] || [ "${#active_pids[@]}" -lt "$jobs" ]; then
        break
      fi
      sleep 0.1
    done
  }

  local t
  for t in "${scripts[@]}"; do
    if [ "$failed_rc" -ne 0 ]; then
      break
    fi
    if is_serial_isle_check "$t"; then
      _reap_batch_workers 1
      if [ "$failed_rc" -ne 0 ]; then
        break
      fi
      local slg="$log_dir/${t}.log"
      LAST_LOG="$slg"
      echo "  -> $t (serial)"
      local src=0
      local t_secs
      t_secs="$(check_timeout_secs "$t")"
      run_isolated "$t" "$t_secs" "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s "tools/${t}.gd" -- --no-resident-gateway > "$slg" 2>&1 || src=$?
      if [ "$src" -ne 0 ]; then
        echo "  [FAIL] $t (rc=$src)" >&2
        failed_name="$t"
        failed_rc="$src"
        failed_log="$slg"
        break
      fi
      LAST_LOG=""
      echo "  [PASS] $t"
      continue
    fi
    while [ "${#active_pids[@]}" -ge "$jobs" ]; do
      _reap_batch_workers 0
    done
    if [ "$failed_rc" -ne 0 ]; then
      break
    fi
    local lg="$log_dir/${t}.log"
    echo "  -> $t"
    local p_secs
    p_secs="$(check_timeout_secs "$t")"
    (
      run_isolated "$t" "$p_secs" "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s "tools/${t}.gd" -- --no-resident-gateway
    ) > "$lg" 2>&1 &
    active_pids+=("$!")
    active_names+=("$t")
    active_logs+=("$lg")
  done

  _reap_batch_workers 1
  if [ "$failed_rc" -ne 0 ]; then
    LAST_LOG="$failed_log"
    echo "=== [FAIL] Check '${failed_name}' exited with rc=${failed_rc} ===" >&2
    return "$failed_rc"
  fi
  LAST_LOG=""
  return 0
}

run_isle_batch "core" "${CORE_ISLE_CHECKS[@]}"
run_isolated "umbrella_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/umbrella_check.gd -- --no-resident-gateway
run_isolated "desktop_pet_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/desktop_pet_check.gd -- --no-resident-gateway

if [ "$FULL_SUITE" -eq 1 ]; then
  run_isle_batch "extra" "${EXTRA_ISLE_CHECKS[@]}"
  run_isle_batch "extended" "${EXTENDED_ISLE_CHECKS[@]}"
  run_isle_batch "swarm" "${SWARM_ISLE_CHECKS[@]}"
  run_isolated "isle_full_day_check" 120 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/isle_full_day_check.gd -- --no-resident-gateway
  run_isolated "character_maker_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/character_maker_check.gd -- --no-resident-gateway
  run_isolated "midi_sequencer_check" 90 "$GODOT_BIN" --headless --audio-driver Dummy --path "$ROOT_DIR/godot" -s tools/midi_sequencer_check.gd -- --no-resident-gateway
  run_isolated "verify_isle_agent" 180 "$PYTHON_BIN" "$ROOT_DIR/tools/verify_isle_agent.py"
  run_isolated "verify_isle_m4_sdk" 180 "$PYTHON_BIN" "$ROOT_DIR/tools/verify_isle_m4_sdk.py"
  run_isolated "verify_agent_overhaul_e2e" 180 "$PYTHON_BIN" "$ROOT_DIR/tools/verify_agent_overhaul_e2e.py"
fi

"$PYTHON_BIN" "$ROOT_DIR/tools/build_resident_agent.py"
echo "=== [DONE] Mai Valley Build, Contract Gate & Isle Verification Pipeline Passed! ==="
