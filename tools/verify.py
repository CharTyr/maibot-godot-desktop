#!/usr/bin/env python3
"""Mai Valley unified diff-aware, anti-false-green verification CLI.

Modes:
  --fast (default)  Inspect git diff (staged+unstaged+untracked vs HEAD, or
                    HEAD~1..HEAD when clean, or --base <ref>) and run only
                    affected contract gates, Godot *_check.gd scripts, Python
                    tests, web shell check, harbor-worker, and MaiBot plugin
                    tests.
  --tier0           Run all fast non-Godot-heavy checks (static lint, all
                    tools/test_*.py, web_shell_check.cjs,
                    pack_footsteps_zstd.py --verify, harbor-worker
                    typecheck+vitest, MaiBot plugin tests).
  --check <name...> Run explicit Godot check script(s) inside an isolated
                    HOME/XDG sandbox with strict anti-false-green checks
                    (SCRIPT ERROR == 0, PARSE ERROR == 0, timeout, host
                    audio_settings.json SHA-256 immutability).
  --suite <name>    Run suite(s) parsed directly from tools/build_all.sh
                    (core|extra|extended|swarm|all) with serial pin enforcement
                    and parallel worker execution.
  --qa [args...]    Delegate to tools/verify_qa_visual.py if present.
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import asdict, dataclass, field
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Set, Tuple

SCRIPT_ERROR_RE = re.compile(r"SCRIPT ERROR:")
PARSE_ERROR_RE = re.compile(r"PARSE ERROR:")

# Checks that require special user args to enter their main verification body.
# Note: isle_pasture_live_check and isle_pasture_ecology_check still require a
# graphical renderer for texture readback / viewport input checks.
CHECK_EXTRA_USER_ARGS: Dict[str, List[str]] = {
    "isle_pasture_live_check": ["--volatile-world", "--isle-layout=0", "--isle-skip-onboarding"],
    "isle_pasture_ecology_check": ["--volatile-world", "--isle-layout=0", "--isle-skip-onboarding"],
}

MAX_AUTO_GODOT_CHECKS = 12
DEFAULT_TIMEOUT_S = 120
DEFAULT_JOBS = 4
TIER0_PY_TESTS: Tuple[str, ...] = (
    "test_ws_relay_and_sdk.py",
    "test_resident_context_and_wait.py",
    "test_web_pages_chunk_cache.py",
    "test_benchmark_web.py",
    "test_build_macos_app.py",
    "test_build_desktop_release.py",
)

# Subsystem routing table: (path_prefix, [candidate_godot_checks])
SUBSYSTEM_GODOT_ROUTES: Tuple[Tuple[str, Tuple[str, ...]], ...] = (
    (
        "godot/scripts/isle/pasture/",
        ("isle_pasture_check",),
    ),
    (
        "godot/scripts/isle/agents/",
        (
            "isle_gateway_backpressure_check",
            "isle_maibot_companion_check",
            "isle_agent_handoff_check",
            "isle_nintendo_autonomy_check",
        ),
    ),
    (
        "godot/scripts/isle/social/",
        (
            "isle_home_visit_session_check",
            "isle_home_visit_snapshot_privacy_check",
            "isle_home_visit_permissions_check",
            "isle_home_visit_commerce_bulletin_check",
            "isle_daily_life_check",
        ),
    ),
    (
        "godot/scripts/isle/tabletop/",
        (
            "isle_tabletop_core_check",
            "isle_tabletop_ui_and_harbor_check",
            "isle_tabletop_agent_check",
        ),
    ),
    (
        "godot/scripts/isle/world/",
        (
            "isle_voxel_blocks_check",
            "isle_nintendo_pathfinding_check",
            "isle_contiguous_buildings_check",
            "isle_terrain_pregen_check",
        ),
    ),
    (
        "godot/scripts/isle/facilities/",
        (
            "isle_shared_storage_check",
            "isle_player_commerce_engine_check",
            "isle_venue_renovation_and_world_check",
            "isle_house_renovation_check",
        ),
    ),
    (
        "godot/scripts/isle/ui/",
        (
            "isle_ui_text_truncation_check",
            "isle_hud_phone_dblclick_r34_check",
            "isle_miles_and_scrollbar_ux_check",
        ),
    ),
    (
        "godot/scripts/isle/activities/",
        (
            "isle_m2_activities_check",
            "isle_gathering_check",
            "isle_m7_genetics_farm_check",
            "isle_procedural_cooking_check",
            "isle_diy_turntable_check",
        ),
    ),
    (
        "godot/scripts/isle/player/",
        (
            "isle_voxel_wardrobe_check",
            "isle_mv03_camera_follow_check",
            "isle_collision_overlap_check",
        ),
    ),
    (
        "godot/scripts/isle/core/",
        (
            "isle_save_system_check",
            "isle_m0_foundation_check",
            "isle_p0_save_corruption_check",
        ),
    ),
    (
        "godot/scripts/isle/meta/",
        (
            "isle_m6_rating_check",
            "isle_m8_soak_events_check",
            "isle_m9_heritage_polish_check",
        ),
    ),
    (
        "godot/scripts/voxel_character/",
        (
            "mc_skin_import_check",
            "isle_voxel_wardrobe_check",
            "character_maker_check",
        ),
    ),
    (
        "godot/shaders/",
        (
            "isle_ui_text_truncation_check",
            "isle_desktop_pet_mode_check",
        ),
    ),
)

# Filename-level extra targeted Godot checks for high-signal files.
FILE_KEYWORD_GODOT_ROUTES: Tuple[Tuple[str, Tuple[str, ...]], ...] = (
    ("diy_turntable", ("isle_diy_turntable_check",)),
    ("desktop_pet", ("isle_desktop_pet_mode_check", "desktop_pet_check")),
    ("maibot", ("isle_maibot_companion_check", "isle_swarm_stateful_models_check")),
    ("gateway", ("isle_gateway_backpressure_check", "isle_swarm_stateful_models_check")),
    ("resident_rail", ("isle_resident_rail_check",)),
    ("resident_team", ("isle_resident_team_check", "isle_team_materials_check")),
    ("homestead_storage", ("isle_shared_storage_check", "isle_swarm_stateful_models_check")),
    ("shared_storage", ("isle_shared_storage_check", "isle_swarm_stateful_models_check")),
    ("commerce", ("isle_player_commerce_engine_check", "isle_swarm_stateful_models_check")),
    ("home_ops", ("isle_home_visit_permissions_check", "isle_swarm_stateful_models_check")),
    ("home_visit", ("isle_home_visit_session_check", "isle_swarm_stateful_models_check")),
    ("mc_skin", ("mc_skin_import_check",)),
    ("wardrobe", ("isle_voxel_wardrobe_check", "isle_free_wardrobe_dev_check")),
    ("tailor", ("isle_voxel_wardrobe_check",)),
    ("voxel_blocks", ("isle_voxel_blocks_check", "isle_swarm_stateful_models_check")),
    ("camera_rig", ("isle_mv03_camera_follow_check",)),
    ("nook_phone", ("isle_hud_phone_dblclick_r34_check",)),
    ("nook_miles", ("isle_miles_and_scrollbar_ux_check",)),
    ("scrollbar", ("isle_miles_and_scrollbar_ux_check",)),
    ("umbrella", ("umbrella_check",)),
    ("partner_stroll", ("isle_partner_stroll_check",)),
    ("save", ("isle_save_system_check", "isle_p0_save_corruption_check")),
    ("harbor", ("isle_harbor_phase1_check", "isle_harbor_wave2b_multiplayer_check")),
    ("tabletop", ("isle_tabletop_core_check", "isle_tabletop_ui_and_harbor_check")),
    ("pasture", ("isle_pasture_check",)),
    ("wildlife", ("isle_pasture_check",)),
    ("bird_", ("isle_pasture_check",)),
    ("ranch", ("isle_pasture_check",)),
    ("herd", ("isle_pasture_check",)),
    ("title_screen", ("isle_title_screen_check",)),
    ("onboarding", ("isle_onboarding_3d_preview_check",)),
    ("sound", ("isle_ambient_soundscape_check", "midi_sequencer_check")),
    ("midi", ("midi_sequencer_check",)),
    ("cooking", ("isle_procedural_cooking_check",)),
    ("woodcraft", ("isle_woodcraft_studio_check",)),
    ("photo", ("isle_keepsake_photo_check",)),
    ("yard", ("isle_personal_yard_co_build_check",)),
    ("bridge", ("isle_craftable_bridge_incline_check",)),
    ("terraform", ("isle_m7_terraforming_check", "isle_terraform_stock_check")),
    ("renovation", ("isle_house_renovation_check", "isle_venue_renovation_and_world_check")),
    ("venue", ("isle_venue_foundation_check", "isle_venue_renovation_and_world_check")),
    ("traits", ("isle_resident_traits_check",)),
    ("standby", ("isle_resident_standby_check",)),
    ("web_runtime", ("isle_web_runtime_check",)),
)


@dataclass
class CheckResult:
    name: str
    kind: str
    ok: bool
    rc: int
    elapsed_s: float
    script_error_count: int = 0
    parse_error_count: int = 0
    command: List[str] = field(default_factory=list)
    errors: List[str] = field(default_factory=list)
    skipped: bool = False
    log_tail: str = ""


@dataclass
class SuiteConfig:
    suites: Dict[str, List[str]]
    serial_checks: Set[str]
    timeouts: Dict[str, int]


@dataclass
class VerificationPlan:
    mode: str
    changed_files: List[str] = field(default_factory=list)
    lint_mode: Optional[str] = None  # "static" | "godot" | None
    godot_checks: List[str] = field(default_factory=list)
    python_tests: List[str] = field(default_factory=list)
    run_web_shell_check: bool = False
    run_footsteps_verify: bool = False
    run_harbor_worker: bool = False
    run_maibot_plugin_tests: bool = False
    notes: List[str] = field(default_factory=list)


# =============================================================================
# Environment & Log Scanning Helpers
# =============================================================================
def resolve_repo_root(explicit: Optional[Path] = None) -> Path:
    if explicit is not None:
        return explicit.resolve()
    return Path(__file__).resolve().parent.parent


def resolve_godot_bin() -> Optional[str]:
    env_bin = os.environ.get("GODOT_BIN")
    if env_bin:
        return env_bin
    for cand in ("godot", "godot4"):
        found = shutil.which(cand)
        if found:
            return found
    mac_godot = "/Applications/Godot.app/Contents/MacOS/Godot"
    if os.path.isfile(mac_godot) and os.access(mac_godot, os.X_OK):
        return mac_godot
    return None


def resolve_python_bin() -> str:
    env_py = os.environ.get("PYTHON_BIN")
    if env_py and os.access(env_py, os.X_OK):
        return env_py
    return sys.executable or "python3"


def parse_node_version(raw: str) -> Optional[Tuple[int, int, int]]:
    m = re.search(r"v?(\d+)\.(\d+)\.(\d+)", raw.strip())
    if not m:
        return None
    return (int(m.group(1)), int(m.group(2)), int(m.group(3)))


def check_node_min_version(node_bin: str, min_ver: Tuple[int, int, int] = (20, 12, 0)) -> Tuple[bool, str]:
    try:
        proc = subprocess.run(
            [node_bin, "-v"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=10,
        )
    except Exception as exc:
        return False, f"Failed to probe node version ({node_bin}): {exc}"
    ver = parse_node_version(proc.stdout or "")
    if ver is None:
        return False, f"Could not parse node version from output: {(proc.stdout or '').strip()!r}"
    if ver < min_ver:
        want = ".".join(str(x) for x in min_ver)
        got = ".".join(str(x) for x in ver)
        return (
            False,
            f"Node >= {want} is required for harbor-worker (wrangler uses util.styleText), found v{got}",
        )
    return True, f"v{ver[0]}.{ver[1]}.{ver[2]}"


def ensure_godot_class_cache(repo_root: Path, godot_bin: Optional[str]) -> Tuple[bool, str]:
    """Auto-bootstrap godot/.godot/global_script_class_cache.cfg on fresh clones/worktrees."""
    godot_dir = repo_root / "godot"
    if not (godot_dir / "project.godot").is_file():
        return True, ""
    cache_cfg = godot_dir / ".godot" / "global_script_class_cache.cfg"
    if cache_cfg.is_file() and cache_cfg.stat().st_size > 0:
        return True, ""
    if not godot_bin:
        return False, "Missing godot/.godot/global_script_class_cache.cfg and Godot binary not found"
    cmd = [
        godot_bin,
        "--headless",
        "--audio-driver",
        "Dummy",
        "--path",
        str(godot_dir),
        "--import",
        "--quit",
    ]
    rc, out, _dt = run_subprocess_isolated(
        cmd,
        cwd=repo_root,
        timeout_s=180,
        label="godot_import_bootstrap",
        isolate_home=True,
    )
    if cache_cfg.is_file() and cache_cfg.stat().st_size > 0:
        return True, "bootstrapped godot/.godot/global_script_class_cache.cfg"
    return (
        False,
        f"Auto-bootstrap failed (rc={rc}): godot/.godot/global_script_class_cache.cfg still missing. Tail: {_tail_text(out, 6)}",
    )


def scan_godot_log(log_text: str) -> Tuple[int, int, List[str]]:
    """Scan Godot stdout/stderr for anti-false-green violations.

    Returns (script_error_count, parse_error_count, matched_lines).
    """
    script_errors = 0
    parse_errors = 0
    matched: List[str] = []
    for raw_ln in log_text.splitlines():
        has_se = SCRIPT_ERROR_RE.search(raw_ln) is not None
        has_pe = PARSE_ERROR_RE.search(raw_ln) is not None
        if has_se:
            script_errors += 1
        if has_pe:
            parse_errors += 1
        if (has_se or has_pe) and len(matched) < 12:
            matched.append(raw_ln.strip())
    return script_errors, parse_errors, matched


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def snapshot_host_audio_settings(env: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    """Snapshot SHA-256 of any host Godot audio_settings.json files."""
    e = env if env is not None else os.environ
    home = e.get("HOME", "")
    roots: List[Path] = []
    if home:
        roots.append(Path(home) / "Library" / "Application Support" / "Godot" / "app_userdata")
        roots.append(Path(home) / ".local" / "share" / "godot" / "app_userdata")
    xdg_data = e.get("XDG_DATA_HOME", "")
    if xdg_data:
        roots.append(Path(xdg_data) / "godot" / "app_userdata")
    snap: Dict[str, str] = {}
    for root in roots:
        if not root.is_dir():
            continue
        for cand in sorted(root.glob("**/audio_settings.json")):
            if cand.is_file():
                key = str(cand.resolve())
                if key not in snap:
                    snap[key] = sha256_file(cand)
    return snap


def verify_audio_settings_snapshot(snapshot: Dict[str, str]) -> List[str]:
    """Compare current host audio_settings.json SHA-256 hashes against snapshot."""
    errs: List[str] = []
    for path_str, expected in sorted(snapshot.items()):
        p = Path(path_str)
        if not p.is_file():
            errs.append(f"Host audio_settings.json disappeared: {path_str}")
            continue
        actual = sha256_file(p)
        if actual != expected:
            errs.append(f"Host audio_settings.json mutated: {path_str} ({expected} -> {actual})")
    return errs


def normalize_check_name(raw: str) -> str:
    """Normalize 'godot/tools/foo_check.gd', 'foo_check.gd', or 'foo_check' -> 'foo_check'."""
    name = raw.strip().replace("\\", "/")
    if "/" in name:
        name = name.rsplit("/", 1)[1]
    if name.endswith(".gd"):
        name = name[:-3]
    return name


def build_isolated_env(iso_home: Path, base_env: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    env = dict(base_env if base_env is not None else os.environ)
    env.pop("MAIVALLEY_RELAY_TOKEN", None)
    data_d = iso_home / "data"
    cfg_d = iso_home / "cfg"
    cache_d = iso_home / "cache"
    app_d = iso_home / "appdata"
    local_d = iso_home / "localappdata"
    for d in (data_d, cfg_d, cache_d, app_d, local_d):
        d.mkdir(parents=True, exist_ok=True)
    env["HOME"] = str(iso_home)
    env["XDG_DATA_HOME"] = str(data_d)
    env["XDG_CONFIG_HOME"] = str(cfg_d)
    env["XDG_CACHE_HOME"] = str(cache_d)
    env["APPDATA"] = str(app_d)
    env["LOCALAPPDATA"] = str(local_d)
    return env


def run_subprocess_isolated(
    cmd: Sequence[str],
    *,
    cwd: Path,
    timeout_s: int,
    label: str,
    isolate_home: bool = True,
) -> Tuple[int, str, float]:
    t0 = time.perf_counter()
    if isolate_home:
        with tempfile.TemporaryDirectory(prefix=f"mv_verify_{label}_") as tmp:
            env = build_isolated_env(Path(tmp))
            return _run_cmd_capture(cmd, cwd=cwd, env=env, timeout_s=timeout_s, t0=t0)
    return _run_cmd_capture(cmd, cwd=cwd, env=dict(os.environ), timeout_s=timeout_s, t0=t0)


def _run_cmd_capture(
    cmd: Sequence[str],
    *,
    cwd: Path,
    env: Dict[str, str],
    timeout_s: int,
    t0: float,
) -> Tuple[int, str, float]:
    try:
        proc = subprocess.run(
            list(cmd),
            cwd=str(cwd),
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout_s,
        )
        return proc.returncode, proc.stdout or "", time.perf_counter() - t0
    except subprocess.TimeoutExpired as exc:
        out_raw = exc.stdout or ""
        if isinstance(out_raw, bytes):
            out_raw = out_raw.decode("utf-8", errors="replace")
        return 124, f"{out_raw}\nTIMEOUT after {timeout_s}s", time.perf_counter() - t0


def _tail_text(txt: str, max_lines: int = 25) -> str:
    lines = txt.splitlines()
    if len(lines) <= max_lines:
        return "\n".join(lines)
    return "\n".join(lines[-max_lines:])


# =============================================================================
# Single-Source-of-Truth Parser for tools/build_all.sh
# =============================================================================
def parse_build_all_suites(build_all_path: Path) -> SuiteConfig:
    """Parse suite arrays, serial pins, and timeout overrides from tools/build_all.sh."""
    txt = build_all_path.read_text(encoding="utf-8")
    array_map = {
        "core": "CORE_ISLE_CHECKS",
        "extra": "EXTRA_ISLE_CHECKS",
        "extended": "EXTENDED_ISLE_CHECKS",
        "swarm": "SWARM_ISLE_CHECKS",
    }
    suites: Dict[str, List[str]] = {}
    for suite_key, bash_var in array_map.items():
        m = re.search(rf"^{bash_var}=\((.*?)\n\)", txt, re.M | re.S)
        if not m:
            raise ValueError(f"Could not locate {bash_var}=(...) in {build_all_path}")
        items: List[str] = []
        for raw_ln in m.group(1).splitlines():
            clean = raw_ln.split("#", 1)[0].strip()
            if clean:
                items.append(clean)
        suites[suite_key] = items

    serial_checks: Set[str] = set()
    m_ser = re.search(r"is_serial_isle_check\s*\(\)\s*\{(.*?)\n\}", txt, re.S)
    if m_ser:
        for pat_m in re.finditer(r"^\s*([a-z0-9_|]+)\)", m_ser.group(1), re.M):
            for part in pat_m.group(1).split("|"):
                if part and part != "*":
                    serial_checks.add(part)

    timeouts: Dict[str, int] = {}
    m_to = re.search(r"check_timeout_secs\s*\(\)\s*\{(.*?)\n\}", txt, re.S)
    if m_to:
        for blk_m in re.finditer(r"^\s*([a-z0-9_|]+)\)\s*\n\s*echo\s+(\d+)", m_to.group(1), re.M):
            secs = int(blk_m.group(2))
            for part in blk_m.group(1).split("|"):
                if part and part != "*":
                    timeouts[part] = secs

    return SuiteConfig(suites=suites, serial_checks=serial_checks, timeouts=timeouts)


# =============================================================================
# Git Diff Detection & Check Routing
# =============================================================================
def detect_changed_files(repo_root: Path, base_ref: Optional[str] = None) -> List[str]:
    """Return sorted unique repo-relative POSIX paths changed in working tree or commit."""
    changed: Set[str] = set()

    def _git_lines(*args: str) -> List[str]:
        proc = subprocess.run(
            ["git", *args],
            cwd=str(repo_root),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        if proc.returncode != 0:
            return []
        return [ln.strip().replace("\\", "/") for ln in proc.stdout.splitlines() if ln.strip()]

    if base_ref:
        changed.update(_git_lines("diff", "--name-only", f"{base_ref}...HEAD"))
        changed.update(_git_lines("diff", "--name-only", "HEAD"))
        changed.update(_git_lines("ls-files", "--others", "--exclude-standard"))
    else:
        # Staged + unstaged vs HEAD + untracked files
        changed.update(_git_lines("diff", "--name-only", "HEAD"))
        changed.update(_git_lines("ls-files", "--others", "--exclude-standard"))
        if not changed:
            # Clean working tree: inspect last commit
            changed.update(_git_lines("diff", "--name-only", "HEAD~1..HEAD"))
    return sorted(changed)


def available_godot_checks(repo_root: Path) -> Set[str]:
    tools_dir = repo_root / "godot" / "tools"
    if not tools_dir.is_dir():
        return set()
    return {p.stem for p in tools_dir.glob("*.gd") if p.stem.endswith("_check") or p.stem.endswith("_bench")}


def available_python_tests(repo_root: Path) -> List[str]:
    tools_dir = repo_root / "tools"
    if not tools_dir.is_dir():
        return []
    return sorted(p.name for p in tools_dir.glob("test_*.py"))


def route_changed_files(
    changed_files: Sequence[str],
    *,
    avail_godot: Set[str],
    avail_py_tests: Sequence[str],
    max_godot_checks: int = MAX_AUTO_GODOT_CHECKS,
) -> VerificationPlan:
    """Map changed repo-relative paths to a minimal, high-signal VerificationPlan."""
    plan = VerificationPlan(mode="fast", changed_files=list(changed_files))
    if not changed_files:
        plan.lint_mode = "static"
        plan.notes.append("No changed files detected; defaulting to static contract lint.")
        return plan

    godot_set: List[str] = []
    godot_seen: Set[str] = set()
    py_tests_set: Set[str] = set()

    def _add_godot(name: str) -> None:
        if name in avail_godot and name not in godot_seen:
            godot_seen.add(name)
            godot_set.append(name)

    need_godot_lint = False
    need_static_lint = False
    avail_py_set = set(avail_py_tests)

    for raw_path in changed_files:
        path = raw_path.replace("\\", "/")
        low = path.lower()
        name = path.rsplit("/", 1)[-1]

        # Direct Godot check script edit -> run that check directly
        if path.startswith("godot/tools/") and path.endswith(".gd"):
            need_godot_lint = True
            stem = Path(name).stem
            if stem in avail_godot:
                _add_godot(stem)
            continue

        # Godot source/scene/shader files
        if path.endswith((".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc")):
            need_godot_lint = True
        elif path.startswith("godot/assets/") or path == "godot/project.godot" or path.startswith("assets_raw/"):
            need_static_lint = True
        elif path.startswith("tools/lint_valley_contracts.py"):
            need_static_lint = True

        # Keyword-level targeted Godot checks
        if path.startswith("godot/"):
            for kw, targets in FILE_KEYWORD_GODOT_ROUTES:
                if kw in low:
                    for t in targets:
                        _add_godot(t)
            for prefix, targets in SUBSYSTEM_GODOT_ROUTES:
                if path.startswith(prefix):
                    for t in targets:
                        _add_godot(t)

        # Isle data JSONs -> M8 + save/data smoke
        if path.startswith("godot/assets/isle_data/"):
            need_static_lint = True
            _add_godot("isle_m0_foundation_check")

        # Direct Python test edits
        if path.startswith("tools/test_") and path.endswith(".py") and name in avail_py_set:
            py_tests_set.add(name)

        # Mapping Python tools -> tests
        if path in ("tools/mai_valley_ws_relay.py", "tools/mai_valley_resident_sdk.py", "tools/mai_valley_mcp.py", "tools/mai_valley_acp_sdk.py"):
            need_static_lint = True
            if "test_ws_relay_and_sdk.py" in avail_py_set:
                py_tests_set.add("test_ws_relay_and_sdk.py")
            if "test_resident_context_and_wait.py" in avail_py_set:
                py_tests_set.add("test_resident_context_and_wait.py")
        elif path == "tools/build_web_pages.py":
            if "test_web_pages_chunk_cache.py" in avail_py_set:
                py_tests_set.add("test_web_pages_chunk_cache.py")
            plan.run_web_shell_check = True
        elif path in ("tools/benchmark_web.py", "tools/benchmark_web.js"):
            if "test_benchmark_web.py" in avail_py_set:
                py_tests_set.add("test_benchmark_web.py")
        elif path == "tools/build_macos_app.py":
            if "test_build_macos_app.py" in avail_py_set:
                py_tests_set.add("test_build_macos_app.py")
        elif path == "tools/build_desktop_release.py":
            if "test_build_desktop_release.py" in avail_py_set:
                py_tests_set.add("test_build_desktop_release.py")
        elif path == "tools/verify.py":
            if "test_verify_runner.py" in avail_py_set:
                py_tests_set.add("test_verify_runner.py")
        elif path == "tools/pack_footsteps_zstd.py":
            plan.run_footsteps_verify = True

        # Web shell & assets
        if path.startswith("web/") or path == "tools/web_shell_check.cjs":
            need_static_lint = True
            plan.run_web_shell_check = True

        # Harbor worker
        if path.startswith("harbor-worker/"):
            plan.run_harbor_worker = True

        # MaiBot companion plugin
        if path.startswith("tools/maibot_plugin/"):
            plan.run_maibot_plugin_tests = True

    if need_godot_lint:
        plan.lint_mode = "godot"
    elif need_static_lint:
        plan.lint_mode = "static"

    if len(godot_set) > max_godot_checks:
        plan.notes.append(
            f"Capped auto-selected Godot checks from {len(godot_set)} to {max_godot_checks}."
        )
        godot_set = godot_set[:max_godot_checks]

    plan.godot_checks = godot_set
    plan.python_tests = sorted(py_tests_set)
    return plan


def build_tier0_plan(repo_root: Path) -> VerificationPlan:
    avail_py = available_python_tests(repo_root)
    return VerificationPlan(
        mode="tier0",
        lint_mode="static",
        python_tests=avail_py,
        run_web_shell_check=True,
        run_footsteps_verify=True,
        run_harbor_worker=True,
        run_maibot_plugin_tests=(repo_root / "tools" / "maibot_plugin" / "maivalley_companion" / "tests").is_dir(),
    )


# =============================================================================
# Check Executors
# =============================================================================
def run_lint_check(repo_root: Path, mode: str) -> CheckResult:
    if mode == "godot":
        gbin = resolve_godot_bin()
        ok_boot, boot_msg = ensure_godot_class_cache(repo_root, gbin)
        if not ok_boot:
            return CheckResult(
                name="lint_valley_contracts (--with-godot)",
                kind="lint",
                ok=False,
                rc=2,
                elapsed_s=0.0,
                errors=[boot_msg],
            )
    py_bin = resolve_python_bin()
    flag = "--with-godot" if mode == "godot" else "--no-godot"
    cmd = [py_bin, str(repo_root / "tools" / "lint_valley_contracts.py"), flag]
    rc, out, dt = run_subprocess_isolated(
        cmd,
        cwd=repo_root,
        timeout_s=120,
        label=f"lint_{mode}",
        isolate_home=(mode == "godot"),
    )
    se, pe, matched = scan_godot_log(out)
    errs: List[str] = []
    if rc != 0:
        errs.append(f"exit rc={rc}")
    if se or pe:
        errs.append(f"anti-false-green: SCRIPT ERROR={se}, PARSE ERROR={pe}")
        errs.extend(matched[:5])
    return CheckResult(
        name=f"lint_valley_contracts ({flag})",
        kind="lint",
        ok=(rc == 0 and se == 0 and pe == 0),
        rc=rc,
        elapsed_s=round(dt, 4),
        script_error_count=se,
        parse_error_count=pe,
        command=cmd,
        errors=errs,
        log_tail=_tail_text(out) if not (rc == 0 and se == 0 and pe == 0) else "",
    )


def run_godot_check(
    repo_root: Path,
    check_name: str,
    *,
    godot_bin: Optional[str] = None,
    timeout_s: int = DEFAULT_TIMEOUT_S,
    extra_user_args: Optional[Sequence[str]] = None,
) -> CheckResult:
    norm = normalize_check_name(check_name)
    script_path = repo_root / "godot" / "tools" / f"{norm}.gd"
    if not script_path.is_file():
        return CheckResult(
            name=norm,
            kind="godot",
            ok=False,
            rc=2,
            elapsed_s=0.0,
            errors=[f"Missing Godot check script: {script_path.relative_to(repo_root)}"],
        )
    gbin = godot_bin or resolve_godot_bin()
    if not gbin:
        return CheckResult(
            name=norm,
            kind="godot",
            ok=False,
            rc=127,
            elapsed_s=0.0,
            errors=["Godot binary not found (set GODOT_BIN)"],
        )
    user_args: List[str] = list(CHECK_EXTRA_USER_ARGS.get(norm, []))
    if extra_user_args:
        for ua in extra_user_args:
            if ua not in user_args:
                user_args.append(ua)
    if "--no-resident-gateway" not in user_args:
        user_args.append("--no-resident-gateway")

    cmd = [
        gbin,
        "--headless",
        "--audio-driver",
        "Dummy",
        "--path",
        str(repo_root / "godot"),
        "-s",
        f"tools/{norm}.gd",
        "--",
        *user_args,
    ]
    rc, out, dt = run_subprocess_isolated(
        cmd,
        cwd=repo_root,
        timeout_s=timeout_s,
        label=norm,
        isolate_home=True,
    )
    se, pe, matched = scan_godot_log(out)
    errs: List[str] = []
    if rc != 0:
        errs.append(f"exit rc={rc}")
    if se or pe:
        errs.append(f"anti-false-green: SCRIPT ERROR={se}, PARSE ERROR={pe}")
        errs.extend(matched[:5])
    ok = rc == 0 and se == 0 and pe == 0
    return CheckResult(
        name=norm,
        kind="godot",
        ok=ok,
        rc=rc,
        elapsed_s=round(dt, 4),
        script_error_count=se,
        parse_error_count=pe,
        command=cmd,
        errors=errs,
        log_tail=_tail_text(out) if not ok else "",
    )


def run_python_unittest(repo_root: Path, filename: str) -> CheckResult:
    py_bin = resolve_python_bin()
    cmd = [py_bin, "-m", "unittest", "discover", "-s", str(repo_root / "tools"), "-p", filename]
    rc, out, dt = run_subprocess_isolated(
        cmd, cwd=repo_root, timeout_s=120, label=Path(filename).stem, isolate_home=False
    )
    return CheckResult(
        name=filename,
        kind="python_test",
        ok=(rc == 0),
        rc=rc,
        elapsed_s=round(dt, 4),
        command=cmd,
        errors=[f"exit rc={rc}"] if rc != 0 else [],
        log_tail=_tail_text(out) if rc != 0 else "",
    )


def run_web_shell_check(repo_root: Path) -> CheckResult:
    node_bin = shutil.which("node")
    if not node_bin:
        return CheckResult(
            name="web_shell_check.cjs",
            kind="node",
            ok=True,
            rc=0,
            elapsed_s=0.0,
            skipped=True,
            errors=["node not installed; skipped"],
        )
    cmd = [node_bin, str(repo_root / "tools" / "web_shell_check.cjs")]
    rc, out, dt = run_subprocess_isolated(cmd, cwd=repo_root, timeout_s=60, label="web_shell_check", isolate_home=False)
    return CheckResult(
        name="web_shell_check.cjs",
        kind="node",
        ok=(rc == 0),
        rc=rc,
        elapsed_s=round(dt, 4),
        command=cmd,
        errors=[f"exit rc={rc}"] if rc != 0 else [],
        log_tail=_tail_text(out) if rc != 0 else "",
    )


def run_footsteps_verify(repo_root: Path) -> CheckResult:
    py_bin = resolve_python_bin()
    has_zstd_cli = shutil.which("zstd") is not None
    has_py_zstd = False
    if not has_zstd_cli:
        rc_z, _out_z, _dt_z = run_subprocess_isolated(
            [py_bin, "-c", "import zstandard"],
            cwd=repo_root,
            timeout_s=15,
            label="check_py_zstd",
            isolate_home=False,
        )
        has_py_zstd = rc_z == 0
    if not has_zstd_cli and not has_py_zstd:
        return CheckResult(
            name="pack_footsteps_zstd.py --verify",
            kind="python_tool",
            ok=False,
            rc=127,
            elapsed_s=0.0,
            errors=[
                "Missing zstd dependency: install `zstd` CLI (e.g. `brew install zstd` / `apt install zstd`) "
                "or Python `zstandard` package to verify .fstep footstep banks."
            ],
        )
    cmd = [py_bin, str(repo_root / "tools" / "pack_footsteps_zstd.py"), "--verify"]
    rc, out, dt = run_subprocess_isolated(cmd, cwd=repo_root, timeout_s=60, label="footsteps_verify", isolate_home=False)
    return CheckResult(
        name="pack_footsteps_zstd.py --verify",
        kind="python_tool",
        ok=(rc == 0),
        rc=rc,
        elapsed_s=round(dt, 4),
        command=cmd,
        errors=[f"exit rc={rc}"] if rc != 0 else [],
        log_tail=_tail_text(out) if rc != 0 else "",
    )


def run_maibot_plugin_tests(repo_root: Path) -> CheckResult:
    test_dir = repo_root / "tools" / "maibot_plugin" / "maivalley_companion" / "tests"
    if not test_dir.is_dir():
        return CheckResult(
            name="maibot_plugin_tests",
            kind="python_test",
            ok=True,
            rc=0,
            elapsed_s=0.0,
            skipped=True,
            errors=["plugin tests directory not found"],
        )
    pytest_bin = shutil.which("pytest")
    if pytest_bin:
        cmd = [pytest_bin, "-q", str(test_dir)]
    else:
        cmd = [resolve_python_bin(), "-m", "unittest", "discover", "-s", str(test_dir), "-p", "test_*.py"]
    rc, out, dt = run_subprocess_isolated(cmd, cwd=repo_root, timeout_s=60, label="maibot_plugin_tests", isolate_home=False)
    return CheckResult(
        name="maibot_plugin_tests",
        kind="python_test",
        ok=(rc == 0),
        rc=rc,
        elapsed_s=round(dt, 4),
        command=cmd,
        errors=[f"exit rc={rc}"] if rc != 0 else [],
        log_tail=_tail_text(out) if rc != 0 else "",
    )


def run_harbor_worker_checks(repo_root: Path) -> CheckResult:
    hw_dir = repo_root / "harbor-worker"
    if not hw_dir.is_dir():
        return CheckResult(
            name="harbor-worker (typecheck+test)",
            kind="harbor",
            ok=True,
            rc=0,
            elapsed_s=0.0,
            skipped=True,
            errors=["harbor-worker directory not found"],
        )
    npm_bin = shutil.which("npm")
    if not npm_bin:
        return CheckResult(
            name="harbor-worker (typecheck+test)",
            kind="harbor",
            ok=True,
            rc=0,
            elapsed_s=0.0,
            skipped=True,
            errors=["npm not installed; skipped"],
        )
    node_bin = shutil.which("node")
    if node_bin:
        ok_node, node_msg = check_node_min_version(node_bin, (20, 12, 0))
        if not ok_node:
            return CheckResult(
                name="harbor-worker (typecheck+test)",
                kind="harbor",
                ok=False,
                rc=2,
                elapsed_s=0.0,
                errors=[node_msg],
            )

    t0 = time.perf_counter()
    if (hw_dir / "node_modules").is_dir():
        rc1, out1, _ = run_subprocess_isolated([npm_bin, "run", "typecheck"], cwd=hw_dir, timeout_s=120, label="hw_tc", isolate_home=False)
        if rc1 != 0:
            return CheckResult(
                name="harbor-worker (typecheck+test)",
                kind="harbor",
                ok=False,
                rc=rc1,
                elapsed_s=round(time.perf_counter() - t0, 4),
                command=[npm_bin, "run", "typecheck"],
                errors=[f"typecheck failed rc={rc1}"],
                log_tail=_tail_text(out1),
            )
        rc2, out2, _ = run_subprocess_isolated([npm_bin, "test"], cwd=hw_dir, timeout_s=180, label="hw_test", isolate_home=False)
        return CheckResult(
            name="harbor-worker (typecheck+test)",
            kind="harbor",
            ok=(rc2 == 0),
            rc=rc2,
            elapsed_s=round(time.perf_counter() - t0, 4),
            command=[npm_bin, "test"],
            errors=[f"vitest failed rc={rc2}"] if rc2 != 0 else [],
            log_tail=_tail_text(out2) if rc2 != 0 else "",
        )

    # Keep repo free of node_modules by running in an isolated /tmp copy.
    with tempfile.TemporaryDirectory(prefix="mv_harbor_worker_") as tmp:
        dst = Path(tmp) / "harbor-worker"
        shutil.copytree(
            hw_dir,
            dst,
            ignore=shutil.ignore_patterns("node_modules", ".wrangler", "dist"),
        )
        for rel_fixture in (
            "tools/tabletop_parity_fixtures.json",
            "godot/assets/tabletop/starter_tidebridge.json",
        ):
            src_fix = repo_root / rel_fixture
            if src_fix.is_file():
                dst_fix = Path(tmp) / rel_fixture
                dst_fix.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src_fix, dst_fix)
        rc_i, out_i, _ = run_subprocess_isolated(
            [npm_bin, "ci", "--prefer-offline", "--no-audit", "--no-fund"],
            cwd=dst,
            timeout_s=180,
            label="hw_ci",
            isolate_home=False,
        )
        if rc_i != 0:
            return CheckResult(
                name="harbor-worker (typecheck+test)",
                kind="harbor",
                ok=False,
                rc=rc_i,
                elapsed_s=round(time.perf_counter() - t0, 4),
                command=[npm_bin, "ci", "--prefer-offline", "--no-audit", "--no-fund"],
                errors=[f"isolated npm ci failed rc={rc_i}"],
                log_tail=_tail_text(out_i),
            )
        rc1, out1, _ = run_subprocess_isolated(
            [npm_bin, "run", "typecheck"], cwd=dst, timeout_s=120, label="hw_tc", isolate_home=False
        )
        if rc1 != 0:
            return CheckResult(
                name="harbor-worker (typecheck+test)",
                kind="harbor",
                ok=False,
                rc=rc1,
                elapsed_s=round(time.perf_counter() - t0, 4),
                command=[npm_bin, "run", "typecheck"],
                errors=[f"typecheck failed rc={rc1}"],
                log_tail=_tail_text(out1),
            )
        rc2, out2, _ = run_subprocess_isolated(
            [npm_bin, "test"], cwd=dst, timeout_s=180, label="hw_test", isolate_home=False
        )
        return CheckResult(
            name="harbor-worker (typecheck+test)",
            kind="harbor",
            ok=(rc2 == 0),
            rc=rc2,
            elapsed_s=round(time.perf_counter() - t0, 4),
            command=[npm_bin, "test"],
            errors=[f"vitest failed rc={rc2}"] if rc2 != 0 else [],
            log_tail=_tail_text(out2) if rc2 != 0 else "",
        )


def run_godot_batch(
    repo_root: Path,
    checks: Sequence[str],
    *,
    jobs: int = DEFAULT_JOBS,
    serial_checks: Optional[Set[str]] = None,
    timeouts: Optional[Dict[str, int]] = None,
    extra_user_args: Optional[Sequence[str]] = None,
) -> List[CheckResult]:
    if not checks:
        return []
    gbin = resolve_godot_bin()
    ok_boot, boot_msg = ensure_godot_class_cache(repo_root, gbin)
    if not ok_boot:
        return [
            CheckResult(
                name="godot_class_cache_bootstrap",
                kind="godot",
                ok=False,
                rc=2,
                elapsed_s=0.0,
                errors=[boot_msg],
            )
        ]
    ser = serial_checks or set()
    to_map = timeouts or {}
    norm_checks = [normalize_check_name(c) for c in checks]
    parallel_list = [c for c in norm_checks if c not in ser]
    serial_list = [c for c in norm_checks if c in ser]
    results: List[CheckResult] = []

    def _run_one(nm: str) -> CheckResult:
        return run_godot_check(
            repo_root,
            nm,
            godot_bin=gbin,
            timeout_s=to_map.get(nm, DEFAULT_TIMEOUT_S),
            extra_user_args=extra_user_args,
        )

    eff_jobs = max(1, int(jobs))
    if eff_jobs <= 1 or len(parallel_list) <= 1:
        for nm in parallel_list:
            results.append(_run_one(nm))
    else:
        with ThreadPoolExecutor(max_workers=eff_jobs) as pool:
            futs = {pool.submit(_run_one, nm): nm for nm in parallel_list}
            for fut in as_completed(futs):
                results.append(fut.result())

    for nm in serial_list:
        results.append(_run_one(nm))

    return results


# =============================================================================
# Formatting & CLI
# =============================================================================
def format_report(
    mode: str,
    results: Sequence[CheckResult],
    *,
    total_elapsed_s: float,
    audio_errors: Sequence[str],
    show_timing: bool,
    plan: Optional[VerificationPlan] = None,
) -> str:
    lines: List[str] = [f"=== Mai Valley Verify ({mode}) ==="]
    if plan and plan.notes:
        for note in plan.notes:
            lines.append(f"  [NOTE] {note}")
    display = sorted(results, key=lambda r: r.elapsed_s, reverse=True) if show_timing else list(results)
    for r in display:
        tag = "SKIP" if r.skipped else ("PASS" if r.ok else "FAIL")
        extra = ""
        if r.script_error_count or r.parse_error_count:
            extra = f" (SCRIPT_ERR={r.script_error_count}, PARSE_ERR={r.parse_error_count})"
        lines.append(f"  [{tag}] {r.name:<42s} {r.elapsed_s:6.2f}s{extra}")
        for err in r.errors:
            lines.append(f"         - {err}")
        if not r.ok and r.log_tail:
            for tl in r.log_tail.splitlines()[-8:]:
                lines.append(f"           | {tl}")
    for ae in audio_errors:
        lines.append(f"  [FAIL] audio_settings_immutability: {ae}")
    passed = sum(1 for r in results if r.ok and not r.skipped)
    skipped = sum(1 for r in results if r.skipped)
    failed = sum(1 for r in results if not r.ok) + len(audio_errors)
    status = "PASS" if failed == 0 else "FAIL"
    lines.append(
        f"VERIFY_{status} mode={mode} passed={passed} skipped={skipped} failed={failed} elapsed={total_elapsed_s:.2f}s"
    )
    return "\n".join(lines)


def _format_dry_run_text(plan: VerificationPlan) -> str:
    lines = [f"=== Mai Valley Verify Dry Run ({plan.mode}) ==="]
    if plan.changed_files:
        lines.append(f"  Changed files ({len(plan.changed_files)}):")
        for f in plan.changed_files[:40]:
            lines.append(f"    - {f}")
        if len(plan.changed_files) > 40:
            lines.append(f"    ... (+{len(plan.changed_files) - 40} more)")
    if plan.lint_mode:
        flag = "--with-godot" if plan.lint_mode == "godot" else "--no-godot"
        lines.append(f"  Lint: tools/lint_valley_contracts.py {flag}")
    if plan.godot_checks:
        lines.append(f"  Godot checks ({len(plan.godot_checks)}): {', '.join(plan.godot_checks)}")
    if plan.python_tests:
        lines.append(f"  Python tests ({len(plan.python_tests)}): {', '.join(plan.python_tests)}")
    extras: List[str] = []
    if plan.run_web_shell_check:
        extras.append("web_shell_check.cjs")
    if plan.run_footsteps_verify:
        extras.append("pack_footsteps_zstd.py --verify")
    if plan.run_harbor_worker:
        extras.append("harbor-worker (typecheck+test)")
    if plan.run_maibot_plugin_tests:
        extras.append("maibot_plugin_tests")
    if extras:
        lines.append(f"  Extra checks: {', '.join(extras)}")
    for n in plan.notes:
        lines.append(f"  [NOTE] {n}")
    return "\n".join(lines)


def _build_json_payload(
    mode: str,
    results: Sequence[CheckResult],
    *,
    total_elapsed_s: float,
    audio_errors: Sequence[str],
    dry_run: bool = False,
    plan: Optional[VerificationPlan] = None,
) -> Dict[str, Any]:
    failed = sum(1 for r in results if not r.ok) + len(audio_errors)
    payload: Dict[str, Any] = {
        "ok": failed == 0,
        "mode": mode,
        "dry_run": dry_run,
        "elapsed_s": round(total_elapsed_s, 4),
        "audio_settings_ok": len(audio_errors) == 0,
        "audio_settings_errors": list(audio_errors),
        "results": [asdict(r) for r in results],
    }
    if plan is not None:
        payload["plan"] = asdict(plan)
    return payload


def _parse_args(argv: Optional[Sequence[str]] = None) -> Tuple[argparse.Namespace, List[str]]:
    parser = argparse.ArgumentParser(description="Mai Valley unified verification runner.")
    mode_grp = parser.add_mutually_exclusive_group()
    mode_grp.add_argument("--fast", action="store_true", help="Diff-aware fast verification (default).")
    mode_grp.add_argument("--tier0", action="store_true", help="Run all fast non-Godot-heavy checks.")
    mode_grp.add_argument("--check", nargs="+", metavar="NAME", help="Run explicit Godot check script(s).")
    mode_grp.add_argument(
        "--suite",
        choices=("core", "extra", "extended", "swarm", "all"),
        help="Run Godot suite(s) parsed from tools/build_all.sh.",
    )
    mode_grp.add_argument("--qa", action="store_true", help="Delegate to tools/verify_qa_visual.py.")
    parser.add_argument("--base", default=None, help="Git base ref for --fast diff detection.")
    parser.add_argument(
        "--jobs",
        type=int,
        default=int(os.environ.get("BUILD_ALL_JOBS", str(DEFAULT_JOBS)) or DEFAULT_JOBS),
        help="Parallel worker count for Godot checks.",
    )
    parser.add_argument("--timing", action="store_true", help="Sort results slowest-first.")
    parser.add_argument("--json", action="store_true", help="Emit structured JSON report.")
    parser.add_argument("--dry-run", action="store_true", help="Show selected checks without executing.")
    parser.add_argument("--repo-root", type=Path, default=None, help="Override repository root path.")
    parser.add_argument("--godot-user-arg", action="append", default=[], help="Extra user arg after '--' for Godot checks.")
    args, unknown = parser.parse_known_args(argv)
    if unknown and not args.qa:
        parser.error(f"Unrecognized arguments: {' '.join(unknown)}")
    return args, unknown


def main(argv: Optional[Sequence[str]] = None) -> int:
    args, qa_passthrough = _parse_args(argv)
    repo_root = resolve_repo_root(args.repo_root)

    if args.qa:
        qa_script = repo_root / "tools" / "verify_qa_visual.py"
        if not qa_script.is_file():
            msg = f"tools/verify_qa_visual.py is not yet present at {qa_script}"
            if args.json:
                print(json.dumps({"ok": False, "mode": "qa", "error": msg}, ensure_ascii=False, indent=2))
            else:
                print(f"[SKIP/MISSING] {msg}", file=sys.stderr)
            return 2
        if args.dry_run:
            cmd = [resolve_python_bin(), str(qa_script), *qa_passthrough]
            if args.json:
                print(json.dumps({"ok": True, "mode": "qa", "dry_run": True, "command": cmd}, ensure_ascii=False, indent=2))
            else:
                print(f"DRY RUN: {' '.join(cmd)}")
            return 0
        proc = subprocess.run([resolve_python_bin(), str(qa_script), *qa_passthrough], cwd=str(repo_root))
        return proc.returncode

    t0 = time.perf_counter()
    audio_snap = snapshot_host_audio_settings()
    mode = "fast"
    results: List[CheckResult] = []
    plan: Optional[VerificationPlan] = None

    if args.check:
        mode = "check"
        norm_list = [normalize_check_name(c) for c in args.check]
        plan = VerificationPlan(mode="check", godot_checks=norm_list)
        if args.dry_run:
            if args.json:
                print(json.dumps(_build_json_payload(mode, [], total_elapsed_s=0.0, audio_errors=[], dry_run=True, plan=plan), ensure_ascii=False, indent=2))
            else:
                print(_format_dry_run_text(plan))
            return 0
        suite_cfg = parse_build_all_suites(repo_root / "tools" / "build_all.sh")
        results = run_godot_batch(
            repo_root,
            norm_list,
            jobs=args.jobs,
            serial_checks=suite_cfg.serial_checks,
            timeouts=suite_cfg.timeouts,
            extra_user_args=args.godot_user_arg,
        )
    elif args.suite:
        mode = f"suite:{args.suite}"
        suite_cfg = parse_build_all_suites(repo_root / "tools" / "build_all.sh")
        if args.suite == "all":
            selected: List[str] = []
            for key in ("core", "extra", "extended", "swarm"):
                selected.extend(suite_cfg.suites[key])
        else:
            selected = list(suite_cfg.suites[args.suite])
        plan = VerificationPlan(mode=mode, godot_checks=selected)
        if args.dry_run:
            if args.json:
                print(json.dumps(_build_json_payload(mode, [], total_elapsed_s=0.0, audio_errors=[], dry_run=True, plan=plan), ensure_ascii=False, indent=2))
            else:
                print(_format_dry_run_text(plan))
            return 0
        results = run_godot_batch(
            repo_root,
            selected,
            jobs=args.jobs,
            serial_checks=suite_cfg.serial_checks,
            timeouts=suite_cfg.timeouts,
            extra_user_args=args.godot_user_arg,
        )
    elif args.tier0:
        mode = "tier0"
        plan = build_tier0_plan(repo_root)
        if args.dry_run:
            if args.json:
                print(json.dumps(_build_json_payload(mode, [], total_elapsed_s=0.0, audio_errors=[], dry_run=True, plan=plan), ensure_ascii=False, indent=2))
            else:
                print(_format_dry_run_text(plan))
            return 0
        if plan.lint_mode:
            results.append(run_lint_check(repo_root, plan.lint_mode))
        for py_t in plan.python_tests:
            results.append(run_python_unittest(repo_root, py_t))
        if plan.run_web_shell_check:
            results.append(run_web_shell_check(repo_root))
        if plan.run_footsteps_verify:
            results.append(run_footsteps_verify(repo_root))
        if plan.run_maibot_plugin_tests:
            results.append(run_maibot_plugin_tests(repo_root))
        if plan.run_harbor_worker:
            results.append(run_harbor_worker_checks(repo_root))
    else:
        mode = "fast"
        changed = detect_changed_files(repo_root, base_ref=args.base)
        plan = route_changed_files(
            changed,
            avail_godot=available_godot_checks(repo_root),
            avail_py_tests=available_python_tests(repo_root),
        )
        if args.dry_run:
            if args.json:
                print(json.dumps(_build_json_payload(mode, [], total_elapsed_s=0.0, audio_errors=[], dry_run=True, plan=plan), ensure_ascii=False, indent=2))
            else:
                print(_format_dry_run_text(plan))
            return 0
        suite_cfg = parse_build_all_suites(repo_root / "tools" / "build_all.sh")
        if plan.lint_mode:
            results.append(run_lint_check(repo_root, plan.lint_mode))
        if plan.godot_checks:
            results.extend(
                run_godot_batch(
                    repo_root,
                    plan.godot_checks,
                    jobs=args.jobs,
                    serial_checks=suite_cfg.serial_checks,
                    timeouts=suite_cfg.timeouts,
                    extra_user_args=args.godot_user_arg,
                )
            )
        for py_t in plan.python_tests:
            results.append(run_python_unittest(repo_root, py_t))
        if plan.run_web_shell_check:
            results.append(run_web_shell_check(repo_root))
        if plan.run_footsteps_verify:
            results.append(run_footsteps_verify(repo_root))
        if plan.run_maibot_plugin_tests:
            results.append(run_maibot_plugin_tests(repo_root))
        if plan.run_harbor_worker:
            results.append(run_harbor_worker_checks(repo_root))

    total_elapsed = time.perf_counter() - t0
    audio_errors = verify_audio_settings_snapshot(audio_snap)
    ok = all(r.ok for r in results) and len(audio_errors) == 0

    if args.json:
        print(
            json.dumps(
                _build_json_payload(
                    mode,
                    results,
                    total_elapsed_s=total_elapsed,
                    audio_errors=audio_errors,
                    plan=plan,
                ),
                ensure_ascii=False,
                indent=2,
            )
        )
    else:
        print(
            format_report(
                mode,
                results,
                total_elapsed_s=total_elapsed,
                audio_errors=audio_errors,
                show_timing=args.timing,
                plan=plan,
            )
        )

    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
