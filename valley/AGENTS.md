# Mai Valley (`valley/`) Project Rules

## 1. Current Branch Status & Archive Reference
- **v2 Single Source of Truth**: All `v2` art, scene, character, gameplay, UI, and agent design decisions are governed by `valley/docs/v2/00-风格与产品手册.md`. Whenever it conflicts with archived `v1` documentation (`valley/docs/01–07`), `valley/docs/v2/00-风格与产品手册.md` takes precedence.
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
- **v2 Character Spec**: Redraw existing residents (`marina`, `asya`, `clover`, `whale`, preserving identity hair/palette/outfit anchors) on the shared `16×16` tile grid at `2.5–3` head proportions (`40–44px` tall in `32×48` cells); verify `marina` first. The legacy `46px` `1.5`-head chibi spec is deprecated.
- **Visible Interactables = Agent Affordances**: Every visible interactable world object must be perceivable and operable by resident agents (`WorldInterface` + affordance verbs); do not build user-only floating action buttons or UI-only abstract states.
- **v2 UI & Text Hard Budget**: Keep `>=97%` of the default viewport unobstructed (`<=3%` HUD footprint, `<=2` persistent UI elements); at most `1` speech bubble on screen (`<=2` during two-resident dialogue), single-line `<=14` Chinese chars, `<=4s` duration; no stat bars, no action-grid menus, no currency/star counters, no red notification badges, no `#000000` pure black (`#422A2D` warm dark brown only), and no system emojis.
- **Typography**: Use only **Fusion Pixel 12px** (Simplified Chinese, TakWolf, OFL-1.1) rendered at integer multiples (`24px` at `pixelScale = 2`) with font smoothing disabled; never introduce a second Chinese font.
- **Diegetic Progression, Layout & Social**: Focus-driven unlocks and social features must happen diegetically inside the world (letters, new objects, house expansions, visitors) with no progress bars, countdown numbers, unlock popups, leaderboards, likes, or visitor counters. User layout changes enter Layout Mode through a world-anchored entry point (the only time a tile grid overlay may appear); residents react to changes but never revert user placements. Focus unlock pool is limited to new objects and new functional house types (snapped onto predefined foundation lots); no new residents for now. Social scope covers both user-level interactions (letters, read-only visits, co-focus) and resident guest visits, user-level first (`G6a` then `G6b`); a separate social technical design doc is required before implementation.

## 3. Build, Bundler & Verification Discipline
- Single-file bundler (`python3 valley/tools/bundle_single_html.py`) concatenates `MOD_ORDER` into one strict-mode IIFE in `valley/index.html`: use only `export const` / `export function` and keep per-module private prefixes (`gi*`, `gp*`, `ss*`, `ir*`, `sf*`, `si*`, `ui*`) collision-free.
- Run `/opt/zerobrew/bin/node` for JS syntax/unit tests (`tools/test_gameplay.mjs`, `tools/test_agent_brain.mjs`, `tools/hermes_mcp_bridge.mjs --self-test`).
- For headless Chrome WebGL2 E2E on macOS, use native GPU acceleration (never pass `--use-angle=swiftshader`), and never copy external copyrighted reference images into the repository.
