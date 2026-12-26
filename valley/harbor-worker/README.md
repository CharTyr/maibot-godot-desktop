# MaiValley Harbor Worker

Cloudflare Workers + SQLite Durable Objects (`LobbyDO`, `RoomDO`) multiplayer backend for **MaiValley Harbor (海港)**, tuned for `Workers Free` budgets with zero runtime dependencies.

## Features

- **RSA-2048 SPKI Identity (`src/crypto.ts`, `src/room_do.ts`)**: Godot 4.x `Crypto` / `CryptoKey.save_to_string(true)` interoperable handshake (`maivalley-harbor-v1|<fp_id>|<room_code>|<ts_ms>|<nonce>`), derived `hb_<16hex>` fingerprint, ±5 min clock-skew guard, hibernation-safe SQLite-persisted `used_nonces` (capped at `MAX_USED_NONCES = 4096` with `+10s` expiry cushion), and per-IP + per-`fp_id` handshake rate limiting.
- **Matchmaking & Sharding (`src/lobby_do.ts`, `wrangler.jsonc`)**: Runtime-configurable `HARBOR_HARD_CAP` (default `24`, clamped `2..99`) and `HARBOR_AUTO_SOFT_CAP` (default `"auto"` in `wrangler.jsonc`, deriving `18` at `hardCap = 24` and `round(hardCap * 0.75)` otherwise; or an explicit integer string clamped `1..hardCap`) resolved via `resolveHarborCaps(env)`; `active_count` descending priority, grace-seat return routing, manual channel joins `1..99` up to `hardCap`, private passcode rooms (`code-<PASSCODE>`), pure read-only `GET /channels` (exposing runtime `cap` & `soft_cap`), `<= 4 KB` `POST /match`, and stale shard cleanup paired with coalesced 5-minute occupied-room heartbeats.
- **Content-Addressed Blob Cache (`src/blobs.ts`)**: `PUT/GET /blob/:hash` (streaming `<= 24 KB` cutoff, strict SHA-256 + BOM-safe UTF-8 JSON verification, same-origin Cloudflare Cache API + per-IP write-throttled SQLite LRU backing store scaling automatically with `max(48, hardCap * 2)`).
- **Elastic Hibernating Room (`src/room_do.ts`, `src/harbor_map_bounds.ts`)**:
  - WebSocket Hibernation API + zero-wakeup `{"t":"ping"}` → `{"t":"pong"}` auto-response + `< 1800`-byte attachments + unified `alarm()` scheduler (`deleteAlarm()` when idle).
  - Runtime capacity enforcement (`HARBOR_HARD_CAP` / `HARBOR_AUTO_SOFT_CAP`) across proportional raw socket flood guard (`hardCap + max(8, ceil(hardCap * 0.25))`), room admission (`room_full` with dynamic cap message), `welcome` (`cap` & `soft_cap` fields, with broken-socket cleanup on send failure), and room-wide ground-drop cap (`MAX_ROOM_GROUND_DROPS = 96`).
  - Pure in-memory per-IP connection cap (`CF-Connecting-IP` only, `MAX_CONNS_PER_IP` default `4`, clamped `1..99`, loopback bypass only when `ALLOW_LOCAL_MULTI_CLIENT=1`), 10-second unauthenticated zombie socket sweep, and token-bucket rate limiters (`hello` per-IP capacity auto-scaling via `max(12, MAX_CONNS_PER_IP * 3)` / min, `say`, `move`/`state`/`fish`/`photo_cue`, world edits).
  - Deterministic `UTC+8` (`utc_offset_sec: 28800`) and `weather_seed: 20261225` handshake.
  - `50s` in-place grace reconnect (`GRACE_TTL_MS`) with DO `alarm()` cleanup and immediate explicit `bye` return (persists `zone`, coordinates, seat, umbrella, and held prop; safely migrates pre-Phase-5 `grace_sessions` tables lacking `zone`).
  - **Phase 5 Zone Isolation (`zone: "outdoors" | "cafe"`)**:
    - Compact `WsAttachment.zn` + `PeerWireState.zone` carried on `welcome`, `peer_joined`, `peer_resumed`, `peer_move`, `state_ack`, `peer_state`, `chat`, and `murmur` with **0 SQLite writes** on live transitions, indoor movement, indoor seating, and `say`.
    - Dual bounds: outdoors `[0..111, 0..95]` (`DEFAULT_HARBOR_SPAWN = (56, 73)`, `CAFE_DOOR_OUTDOOR_POS = (56.0, 55.2)`, `14.0`-tile earshot) vs. 潮音咖啡馆 `"cafe"` `26.0m × 20.0m` `[-14.5..14.5, -11.5..11.5]` (`DEFAULT_CAFE_SPAWN = (0.0, 8.6)`, `7.2m` earshot separating West Booths / Center Bar & Communal Table / East Hearth).
    - Strict cross-zone chat isolation (peers in different zones receive neither `chat` nor `murmur`), seat prefix isolation (`"cafe:*"` indoor-only, `"stage:<w|e>:<0..2>:<0..7>"` & other non-`"cafe:*"` outdoor-only, auto-cleared on zone change), and indoor redlines (`furn_place` / `item_drop` → `indoor_no_place`, `item_claim` → `indoor_no_claim`, `fish` → `indoor_no_fish`, while owners may still `furn_stow` outdoor furniture).
  - **Phase 6 New Year Group Photo Stage & Synchronized Shutter (`photo_cue` → `photo_countdown`)**:
    - 16 no-place zones (11 terrain/road/pier zones + 4 Phase 5 architectural footprints + 16th `harbor_photo_stage` rectangle `[50..62, 55..58]`, `reason: "photo_stage"`), 1:1 aligned with Godot `IsleHarborGen.NO_PLACE_RECTS`, plus deterministic east/south tidal ocean bay filter.
    - 48 synchronized outdoor stage spots validated by `STAGE_SEAT_UID_RE = /^stage:[we]:[0-2]:[0-7]$/` (west/east wings × 3 tiers × 8 seats) with mutual exclusion, movement/zone auto-clear, and 50s grace-seat reservation.
    - Synchronized "3-2-1" shutter broadcast: authenticated `"outdoors"` players standing on a valid `stage:*` spot may send `{"t":"photo_cue","cue_id?":"..."}` (rejected off-stage/indoors with `not_on_photo_stage`). Subject to a pure in-memory room-wide `8000ms` cooldown (`photo_cue_cooldown` with `retry_after_ms`) and **0 SQLite reads/writes**, `RoomDO` broadcasts `{"t":"photo_countdown","cue_id","from_fp","from_name","server_utc_ms","capture_utc_ms":server_utc_ms+3200}` to all authenticated `"outdoors"` sockets (including sender, excluding `"cafe"`).
  - Gift settlement: clients advertise `gift_receipts: true` in `hello`, `item_drop` and `item_claim`. The room stores each participating party's receipt in the claim transaction. Rejoining the same room replays unsettled `drop_claimed` records in `welcome.gift_receipts`; only send `gift_ack {drop_uid}` after local persistence. At 32 outstanding receipts per player the claim is rejected without removing the drop. Deploy the Worker first; older peers retain legacy behavior.
  - Shared placed furniture (`<= 2`/player, up to `6×6` footprints incl. `5×2` `camp_cot`, co-sitting, owner-only stow) and transactional SQLite `item_claim` (`<= 5.0`-tile interaction radius, `<= 5`/player & `<= 96`/room ground drops, strict whitelisted payload incl. `tabletop_box_ref` with optional `source_manifest_hash`, `0 G` signed keepsake gift metadata, banned currency/voucher/pass/ticket/kit enforcement incl. `tailor_kit`).
  - **Authoritative UGC Tabletop Board & Card Game Sessions (`src/tabletop_engine.ts`, `src/room_do.ts`, `src/harbor_map_bounds.ts`)**:
    - Pure event-driven SQLite tables `harbor_tables` and `harbor_table_invites` (zero tick loop, WebSocket Hibernation safe, zero SQLite overhead on normal Harbor frames when no tables are active; `MAX_TABLES_PER_ROOM = 8`, `MAX_TABLES_PER_HOST = 1`, `MAX_TABLE_PLAYERS = 8`, `MAX_TABLE_SPECTATORS = 16`, `MAX_TABLE_BUNDLE_HASHES = 4`).
    - Supports both `free` and `rules` play modes independently per game, Cafe pocket table opening (`zone: "cafe"` with strict indoor/outdoor isolation), LobbyDO `/internal/blobs/:hash` completeness check & single-hop trusted remix parent verification (`validateRemixAgainstParent`), per-seat private view clipping (`buildViewFor` strips opponent private hands and deck order from seats, spectators, logs, errors, and reconnect snapshots), exact effective dice weights (rejecting zero total weight `invalid_dice_zero_weight`), `64`-step per-action atomic rollback, `req_id` idempotency + `expected_rev` + `control_gen` human takeover preemption, `welcome.tables` + `50s` grace reconnect restore, and whitelisted world events (fishing/emotes/photo countdown—zero earshot chat leakage).
    - Cross-engine 1:1 parity with Godot `IsleTabletopSchema` / `IsleTabletopEngine` verified by `tests/unit/tabletop.test.ts` and `tests/unit/tabletop_parity.test.ts` against `valley/tools/tabletop_parity_fixtures.json` & `starter_tidebridge.json` (total 7 test files / 55 tests).

## Environment Variables (`wrangler.jsonc`)

- `HARBOR_HARD_CAP` (default `"24"`, valid integer clamped `2..99`): per-room maximum occupant cap (connected + grace sessions).
- `HARBOR_AUTO_SOFT_CAP` (default `"auto"` in `wrangler.jsonc`): auto-matchmaking soft split threshold. Set to `"auto"` (or omit/leave empty) to derive automatically from `HARBOR_HARD_CAP` (`18` when `HARBOR_HARD_CAP="24"`, otherwise `round(hardCap * 0.75)` clamped `1..hardCap` — e.g. changing only `HARBOR_HARD_CAP="60"` automatically yields `softCap = 45`). Set to an explicit integer string (e.g. `"18"`, `"45"`) to override, clamped `1..hardCap`.
- `MAX_CONNS_PER_IP` (default `"4"`, clamped `1..99`): per-IP concurrent WebSocket cap (also scales non-local per-IP `hello` handshake burst limit to `max(12, MAX_CONNS_PER_IP * 3)` / min for shared office/NAT networks).
- `ALLOW_LOCAL_MULTI_CLIENT` (`"1"` for local dev only): bypasses per-IP connection cap on loopback addresses.
- `GRACE_TTL_MS` (default `"50000"`): disconnect grace-reconnect window in milliseconds.
- `ACTIVE_WINDOW_MS` (default `"300000"`): recency window for `active_count` matchmaking priority.

## Commands

```bash
npm install
npm run typecheck      # tsc --noEmit (src + tests)
npm test               # unit/DO/tabletop parity tests + live wrangler dev --local E2E (7 files / 55 tests)
npm run dev            # local single-IP mode (strict 4 conns/IP)
npm run dev:multi      # local multi-client mode (loopback bypass enabled)
```
