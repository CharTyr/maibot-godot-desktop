# MaiValley Harbor Worker

Cloudflare Workers + SQLite Durable Objects (`LobbyDO`, `RoomDO`) multiplayer backend for **MaiValley Harbor (海港)**, tuned for `Workers Free` budgets with zero runtime dependencies.

## Features

- **RSA-2048 SPKI Identity (`src/crypto.ts`)**: Godot 4.x `Crypto` / `CryptoKey.save_to_string(true)` interoperable handshake (`maivalley-harbor-v1|<fp_id>|<room_code>|<ts_ms>|<nonce>`), derived `hb_<16hex>` fingerprint, ±5 min clock-skew guard, and in-memory nonce replay cache.
- **Matchmaking & Sharding (`src/lobby_do.ts`)**: `HARD_CAP = 24`, `AUTO_SOFT_CAP = 18`, `active_count` descending priority, grace-seat return routing, manual channel joins `1..99` up to 24, private passcode rooms (`code-<PASSCODE>`), and stale shard cleanup.
- **Content-Addressed Blob Cache (`src/blobs.ts`)**: `PUT/GET /blob/:hash` (`<= 24 KB`, strict SHA-256 + JSON verification, immutable `Cache-Control`, Cloudflare Cache API + LRU-pruned SQLite backing store).
- **24-Player Hibernating Room (`src/room_do.ts`)**:
  - WebSocket Hibernation API + zero-wakeup `{"t":"ping"}` → `{"t":"pong"}` auto-response + `< 1800`-byte attachments.
  - Pure in-memory per-IP connection cap (`MAX_CONNS_PER_IP = 4`, loopback bypass only when `ALLOW_LOCAL_MULTI_CLIENT=1`) and token-bucket rate limiters (`say`, `move`/`state`/`fish`, world edits).
  - Deterministic `UTC+8` (`utc_offset_sec: 28800`) and `weather_seed: 20261225` handshake.
  - `50s` in-place grace reconnect (`GRACE_TTL_MS`) with DO `alarm()` cleanup and immediate explicit `bye` return.
  - Server-side `14.0`-tile spatial earshot chat culling (`chat` inside radius, zero-text `murmur` outside).
  - Shared placed furniture (`<= 2`/player, pier & arterial road no-place zones, co-sitting, owner-only stow) and atomic single-statement SQLite `item_claim` (`0 G` signed keepsake gift metadata, banned currency/voucher/pass/kit drop enforcement).

## Commands

```bash
npm install
npm run typecheck      # tsc --noEmit (src + tests)
npm test               # unit/DO tests + live wrangler dev --local E2E
npm run dev            # local single-IP mode (strict 4 conns/IP)
npm run dev:multi      # local multi-client mode (loopback bypass enabled)
```
