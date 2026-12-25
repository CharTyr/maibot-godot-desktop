# MaiValley Harbor Worker

Cloudflare Workers + SQLite Durable Objects (`LobbyDO`, `RoomDO`) multiplayer backend for **MaiValley Harbor (海港)**, tuned for `Workers Free` budgets with zero runtime dependencies.

## Features

- **RSA-2048 SPKI Identity (`src/crypto.ts`, `src/room_do.ts`)**: Godot 4.x `Crypto` / `CryptoKey.save_to_string(true)` interoperable handshake (`maivalley-harbor-v1|<fp_id>|<room_code>|<ts_ms>|<nonce>`), derived `hb_<16hex>` fingerprint, ±5 min clock-skew guard, hibernation-safe SQLite-persisted `used_nonces` (capped at `MAX_USED_NONCES = 4096` with `+10s` expiry cushion), and per-IP + per-`fp_id` handshake rate limiting.
- **Matchmaking & Sharding (`src/lobby_do.ts`)**: `HARD_CAP = 24`, `AUTO_SOFT_CAP = 18`, `active_count` descending priority, grace-seat return routing, manual channel joins `1..99` up to 24, private passcode rooms (`code-<PASSCODE>`), pure read-only `GET /channels`, `<= 4 KB` `POST /match`, and stale shard cleanup paired with coalesced 5-minute occupied-room heartbeats.
- **Content-Addressed Blob Cache (`src/blobs.ts`)**: `PUT/GET /blob/:hash` (streaming `<= 24 KB` cutoff, strict SHA-256 + BOM-safe UTF-8 JSON verification, same-origin Cloudflare Cache API + per-IP write-throttled SQLite LRU backing store).
- **24-Player Hibernating Room (`src/room_do.ts`, `src/harbor_map_bounds.ts`)**:
  - WebSocket Hibernation API + zero-wakeup `{"t":"ping"}` → `{"t":"pong"}` auto-response + `< 1800`-byte attachments + unified `alarm()` scheduler (`deleteAlarm()` when idle).
  - Pure in-memory per-IP connection cap (`CF-Connecting-IP` only, `MAX_CONNS_PER_IP = 4`, loopback bypass only when `ALLOW_LOCAL_MULTI_CLIENT=1`), 10-second unauthenticated zombie socket sweep, and token-bucket rate limiters (`hello`, `say`, `move`/`state`/`fish`, world edits).
  - Deterministic `UTC+8` (`utc_offset_sec: 28800`) and `weather_seed: 20261225` handshake.
  - `50s` in-place grace reconnect (`GRACE_TTL_MS`) with DO `alarm()` cleanup and immediate explicit `bye` return (persists `zone`, coordinates, seat, umbrella, and held prop; safely migrates pre-Phase-5 `grace_sessions` tables lacking `zone`).
  - **Phase 5 Zone Isolation (`zone: "outdoors" | "cafe"`)**:
    - Compact `WsAttachment.zn` + `PeerWireState.zone` carried on `welcome`, `peer_joined`, `peer_resumed`, `peer_move`, `state_ack`, `peer_state`, `chat`, and `murmur` with **0 SQLite writes** on live transitions, indoor movement, indoor seating, and `say`.
    - Dual bounds: outdoors `[0..111, 0..95]` (`DEFAULT_HARBOR_SPAWN = (56, 73)`, `CAFE_DOOR_OUTDOOR_POS = (56.0, 55.2)`, `14.0`-tile earshot) vs. 潮音咖啡馆 `"cafe"` `26.0m × 20.0m` `[-14.5..14.5, -11.5..11.5]` (`DEFAULT_CAFE_SPAWN = (0.0, 8.6)`, `7.2m` earshot separating West Booths / Center Bar & Communal Table / East Hearth).
    - Strict cross-zone chat isolation (peers in different zones receive neither `chat` nor `murmur`), seat prefix isolation (`"cafe:*"` indoor-only, non-`"cafe:*"` outdoor-only, auto-cleared on zone change), and indoor redlines (`furn_place` / `item_drop` → `indoor_no_place`, `item_claim` → `indoor_no_claim`, `fish` → `indoor_no_fish`, while owners may still `furn_stow` outdoor furniture).
  - 1:1 Godot `IsleHarborGen` spawn (`(56, 73)`), 15 no-place zones (11 terrain/road/pier zones + 4 Phase 5 architectural footprints: `harbor_cafe_plaza`, `harbor_port_arch`, `harbor_hill_pavilion`, `harbor_grand_lighthouse`), and deterministic east/south tidal ocean bay filter.
  - Shared placed furniture (`<= 2`/player, up to `6×6` footprints incl. `5×2` `camp_cot`, co-sitting, owner-only stow) and atomic single-statement SQLite `item_claim` (`<= 5.0`-tile interaction radius, strict whitelisted payload, `0 G` signed keepsake gift metadata, banned currency/voucher/pass/ticket/kit enforcement incl. `tailor_kit`).

## Commands

```bash
npm install
npm run typecheck      # tsc --noEmit (src + tests)
npm test               # unit/DO tests + live wrangler dev --local E2E
npm run dev            # local single-IP mode (strict 4 conns/IP)
npm run dev:multi      # local multi-client mode (loopback bypass enabled)
```
