# Mai Valley (`valley/`) Project Rules

## 1. Current Branch Status & Archive Reference
- The current `v1` scene in `valley/` (tagged `archive/mai-valley-v1-prototype`) is an **archived prototype**. Before starting `v2` or refactoring `valley/`, read `valley/ARCHIVE_V1_POSTMORTEM.md`.
- **Reusable `v1` modules approved for `v2` extraction**:
  1. `src/shaders.js`: Low-res integer WebGL2 pipeline, GLSL 4-harmonic wind-swept meadow grass + entity trample field, SDF multi-surface transitions, cool sky-violet shadow grading, ground bounce bleeding, and quarter-res warm bloom (**strip** `sampleCornerSilhouetteMask` / `evalForegroundSilhouette` at L1783–1895).
  2. `src/grid-inventory.js`: Pure-logic `w × h` Tarkov/Klotski spatial container engine (`pocket` / `satchel` / `storage`, `90°` rotation, swap/nudge, auto-sort).
  3. `src/agent-brain.js` & `tools/hermes_mcp_bridge.mjs`: Tri-mode (`RuleBrain` / `MaiBotBrain` / `HermesBrain`) resident soul scheduler & `WorldInterface`.
  4. `src/audio.js`: Procedural WebAudio ambience & Foley synthesizer.

## 2. Art, Scene & UI Guardrails for `v2`
- **Activate `pixel-25d-scene-craft` skill** before designing or modifying any `valley/` terrain, tileset, building, shadow, shader, or HUD.
- **No Floating Cutout Buildings or Code-Art + AI Hybrids**: Build `v2` architecture with a unified `16×16` or `24×24` modular tileset + `2–4px` ground-biting foundation curb trims. Never paste standalone text-only white-background cutouts onto procedural code-drawn floor grids/walls/stairs, and never draw `+Y` downward oval drop-shadows beneath front walls.
- **Nano Banana Reference-Anchored Pipeline**: When generating pixel assets, do **not** rely on text-only isolated `generate_image` cutouts. Establish a master tileset/scene anchor sheet first, and pass that anchor image into Nano Banana (Gemini multimodal image reference/editing) so ground tiles, retaining walls, stairs, connected building blocks, and furniture all share one exact pixel grid, palette, and lighting angle.
- **No Screen-Corner Shader Blobs & No Pixel Blur**: Never draw screen-locked corner silhouettes in `POST_FRAG_SRC`, and never reintroduce Tilt-Shift / DoF pixel blur.
- **No Paper-Doll Character Builder**: Use only consistent high-craft illustrated sprites / sprite sheets; never reintroduce procedural geometric chibi assembly.
- **Animal Crossing UI Restraint**: Keep default viewport >=95% unobstructed; no RPG stat bars, no top quest banners, no `#000000` pure black (`#422A2D` warm dark brown only), and no system emojis.

## 3. Build, Bundler & Verification Discipline
- Single-file bundler (`python3 valley/tools/bundle_single_html.py`) concatenates `MOD_ORDER` into one strict-mode IIFE in `valley/index.html`: use only `export const` / `export function` and keep per-module private prefixes (`gi*`, `gp*`, `ss*`, `ir*`, `sf*`, `si*`, `ui*`) collision-free.
- Run `/opt/zerobrew/bin/node` for JS syntax/unit tests (`tools/test_gameplay.mjs`, `tools/test_agent_brain.mjs`, `tools/hermes_mcp_bridge.mjs --self-test`).
- For headless Chrome WebGL2 E2E on macOS, use native GPU acceleration (never pass `--use-angle=swiftshader`), and never copy external copyrighted reference images into the repository.
