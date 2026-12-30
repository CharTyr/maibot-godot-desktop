# MaiValley Harbor Worker

Cloudflare Workers + SQLite Durable Objects (`LobbyDO`, `RoomDO`) multiplayer backend for **MaiValley Harbor (海港) and real-time homestead visits (家园串门)**, tuned for `Workers Free` budgets with zero runtime dependencies.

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
    - Cross-engine 1:1 parity with Godot `IsleTabletopSchema` / `IsleTabletopEngine` verified by `tests/unit/tabletop.test.ts` and `tests/unit/tabletop_parity.test.ts` against `valley/tools/tabletop_parity_fixtures.json` & `starter_tidebridge.json`.

## Homestead wire v1

> Canonical wire contract for real-time homestead visits (`IsleHomeVisit` ↔ `LobbyDO` / `RoomDO`).

**Preflight & Blob Dedup (`/blobs/missing`).** Install the Worker with `/blobs/missing` before upgrading hosts (`HTTP 404` or `405` stops publication and prompts service upgrade; new guests read legacy design blobs while older guests must upgrade for grouped designs). Before opening or publishing a snapshot, `POST /blobs/missing` `{hashes:[...]}` with `1–60` distinct SHA-256 hashes per request (`4,096` UTF-8 bytes max). `LobbyDO` checks SQLite directly and returns `{ok:true, missing:[...]}` in request order (`0` write tokens consumed). `PUT /blob/<hash>` only for absent entries (`1` write token per new blob, `0` for duplicates; `HTTP 429` includes `retry_after_ms`). The host shares one **`45 s` deadline** across preflight, rate-limit waits, and uploads with at most **`4` concurrent `PUT`s**; successful probes count as recent accesses for `45 s` during eviction, and hosts re-probe even locally confirmed hashes.

**Admission.** Use the same base URL and identity as Harbor. Upload all missing dependencies with
`PUT /blob/:sha256` and wait for HTTP 200. Sign `host_open:<snapshot_manifest_hash>` in place
of the room code using the existing Harbor signature format. POST `/host_open` with
`host_fp`, `snapshot_manifest_hash`, `fp_id` (= host_fp), `pub_spki_b64`, `sig_b64`, `nonce`,
`ts_ms` at the top level. Use a fresh nonce for the normal signed WebSocket hello
against the resulting `home-<CODE>`. Share the passcode only after welcome.
Guests POST `/match` with `{"mode":"home","passcode":"…","fp_id":"hb_…"}`; match is
a routing hint, never identity proof. No public shard or auto-match grace index is written.
Welcome adds `room_kind:"homestead"`, `host_fp`, `host_online`, `snapshot_manifest_hash`,
`tier`, same-zone `npc`, and the caller's settlement data. The nine seats include
the host and all grace seats, not the NPC. A host disconnect pauses host writes;
host bye, `close_home` or expiry of the 50 s grace closes the island.

**Manifest.** Root UTF-8 JSON is strictly under 2,048 bytes:
`{v:1,home_rooms:{main:{w:10.4,d:8}},cafe_shop:false,doors:{home:{cx,cz},cabin:{cx,cz}},terrain_chunk,outdoor_world_chunk,interiors_and_shop_chunk,assets}`.
The last four values are SHA-256 references to indices with ordered `parts` hashes.
Each part is `{band,seq,data}` with base64-encoded UTF-8 fragments: concatenate **bytes**
before decoding JSON, six Acre row bands outdoors, band 0 elsewhere. Terrain uses
[value,count] pairs flattened into each of four 10,752-cell arrays. The interiors
index carries `tables:[{zone,furn_uid,manifest_hash}]`, `bulletin:boolean`, and `notes:[{note_id,author_fp}]`.
The `assets.patterns` map associates each visible design ID with a blob hash: each blob holds either one legacy `{id,kind,name,px,rev}` design or `{patterns:[design,...]}` packed to `<= 24,576` UTF-8 bytes (resolve each unique hash once; every ID occurs once in its referenced blob, validated by both lobby and guest for `256` `s16` or `1024` `p32` hex palette indices). Optional root `doors:{home:{cx,cz},cabin:{cx,cz},cafe_shop:{cx,cz}}` and secondary player houses export only the 4 public exterior keys (`house_stage`, `roof_color`, `siding_style`, `door_style`).
The cabin stock, prices, physical bulletin, tile mask, private room dimensions,
weather and optional `table_world` are derived from the uploaded public projection.
Do not upload private save data or play-only editor sources; the generic blob cache
is public, not a privacy filter. Only the owner publishes `home_snapshot {snapshot_manifest_hash}`.
The lobby checks the graph before the room changes its late-join pointer.

For placed `play_only` boxes the public hash names a redacted render view. Only
the authenticated host may send `home_table_rules {manifest_hash,manifest}`
for a listed table. RoomDO validates the executable manifest, keeps it in
room-local SQLite across hibernation, and clears it on snapshot replacement or
closure. Do not put these rules in public blobs or broadcast them. The owner
resends them on welcome and snapshot confirmation. Before that, opening the
table returns `rules_unavailable` instead of executing the redacted view.

For a home pocket `play_only` box, the authenticated opener instead supplies
`private_rules` on `table_open`. This field stays inside RoomDO; the public hash
addresses only the stripped view. Both peers and spectators hydrate that view.
The public board and the executable board must agree. Never attach this field to
furniture requests or to Harbor messages.

For home gifts the same split applies to `item_drop`: the public box reference
addresses the stripped view and never includes the source hash. Validate the
private rules against the license, box and bundle references; retain them in
`home_gift_rules` only while the drop is outstanding. On a successful claim,
only the winner's durable receipt includes the playable rules. The sender,
bystanders and late joiners see no private payload. Reclaim/expiry removes the
private record; a winning receipt remains replayable until `gift_ack`.

Only a confirmed `home_snapshot` echo or a new `welcome` advances the owner's
published hash. Both include `sold_units` to mask displays whose sales committed
after the root was prepared. Snapshot errors identify the attempted hash. Pending
receipts use independent room retry timers; a missing host is not a refund.
For resource operations the room forwards the authenticated `held_tool` prop,
not a client-supplied tool claim. Indoor `host_uid` binds each surface item to its
table for group occupancy checks; the owner rederives the group at commit.

**Presence.** Use the normal move/state/chat/table frames. Home zones are `outdoors`,
`cabin:main|left|right|clothes|upstairs`, a declared `home:main|back|left|right|upstairs|basement`,
or built `cafe_shop`. Indoor seats are `<zone>:<local_uid>`. Harbor-only `cafe`, stage
seats, photo cues and temporary shared furniture are not home editing shortcuts.
Only the owner sends `peer_npc_move` / `peer_npc_state` for starter_uchi (4 Hz per stream);
the previous zone receives `peer_npc_left`. Use `set_guest_tier {target_fp,tier}` →
`guest_tier`, `kick_peer {target_fp}`, and `home_block {target_fp,blocked}`; optional
`hello.blocked_fps` is host-only. Losing access clears seats and tabletop membership
and returns the guest to the door, even during grace.

**Authority and settlement.** Requests:
- `home_op_req {req_id,zone,op,args}`: outdoors water, toggle, bulletin_post (text),
  bulletin_delete (note_id); assist adds shake_tree, harvest, chop_wood, hit_rock;
  full adds move_flower and place/move/rotate/stow, the last four also in home rooms.
  The room supplies `args.note` with authenticated author, server time and sanitized
  text (1–120 Unicode code points); the host supplies game_date_label, applies the
  32-note window and checks proximity. Guest deletion is author-only.
- `shop_buy_req {tx_id,zone,unit_id,price_g}`: persist the buyer's debit first.
  Only left/right stock matching the published room, price and UID can reserve the
  unique unit. The worker adds `item_id`; the host rechecks shop hours and live stock.
  Clothes and front-hall resale are local, not generic inventory RPCs.

The room adds `guest_fp,guest_name,guest_home,tier,cx,cz`. The owner must validate live
state, locks, distance, tool and occupancy, then atomically persist both the change
and decision keyed by room, fingerprint, request kind and ID. Reply with
`home_op_ack {guest_fp,req_id,ok,code?,items?,patch?}` or
`shop_buy_ack {guest_fp,tx_id,ok,code?,item?,patch?}`. Only the caller receives
the receipt; approved patches use `home_world_patch {patch}`. Refresh dirty blobs
and publish the new root. Repeating an ID replays the terminal decision, never
another sale. After durable local settlement send `home_receipt_ack {req_id}` or
`{tx_id}`. Max 32 unacknowledged requests per caller; throttle errors are not refunds.

On reconnect or delayed retry the owner can receive `recovery:true`: **look up the
persisted decision, do not execute**. Reject as not_committed only if absent from the
authoritative journal. An unanswered forwarded request is ambiguous, not a refund.
Recovery hello accepts up to 24 transaction probes (`{tx_id}` or `{req_id}`),
followed by `{client_drop_id}` in `home_probes` (48 total). `gift_status` is
scoped by verified owner. Missing gifts are sealed in `home_drops` before
refund, never while the owner still has a live socket. `gift_inbox_complete`
means there is no live claim stream for this identity. A claimant retains the
route until a complete inbox confirms ACK and all pending downloads settle.
Query only the authenticated fingerprint's ledger. Even delivered decisions
are replayed on an explicit probe. A truly missing ID is sealed with a negative
receipt before refund. An empty inbox alone is never proof of a failed order.
Return `host_finalized: true` only to the owner of a closed room whose requests
all have terminal decisions. The owner can then retire that room's private
replay records without affecting outstanding guest delivery.
`home_closed` includes personal `returned_drop_ids`, `gift_receipts`, `home_receipts`
and `home_pending_ids`. After closure, connect directly to the known WS path with
a fresh signed `hello` and `recover_only:true` to reconcile; this 10 s connection
cannot join, mutate, or replace a live player. Use `gift_ack` for durable gift delivery.

## Environment Variables (`wrangler.jsonc`)

- `HARBOR_HARD_CAP` (default `"24"`, valid integer clamped `2..99`): per-room maximum occupant cap (connected + grace sessions).
- `HARBOR_AUTO_SOFT_CAP` (default `"auto"` in `wrangler.jsonc`): auto-matchmaking soft split threshold. Set to `"auto"` (or omit/leave empty) to derive automatically from `HARBOR_HARD_CAP` (`18` when `HARBOR_HARD_CAP="24"`, otherwise `round(hardCap * 0.75)` clamped `1..hardCap` — e.g. changing only `HARBOR_HARD_CAP="60"` automatically yields `softCap = 45`). Set to an explicit integer string (e.g. `"18"`, `"45"`) to override, clamped `1..hardCap`.
- `MAX_CONNS_PER_IP` (default `"4"`, clamped `1..99`): per-IP concurrent WebSocket cap (also scales non-local per-IP `hello` handshake burst limit to `max(12, MAX_CONNS_PER_IP * 3)` / min for shared office/NAT networks).
- `ALLOW_LOCAL_MULTI_CLIENT` (`"1"` for local dev only): bypasses per-IP connection cap on loopback addresses.
- `GRACE_TTL_MS` (default `"50000"`): disconnect grace-reconnect window in milliseconds.
- `ACTIVE_WINDOW_MS` (default `"300000"`): recency window for `active_count` matchmaking priority.

## Commands

```bash
npm ci
npm run typecheck      # tsc --noEmit (src + tests)
npm test               # 8 test files / 79 tests: unit/DO/tabletop parity + live wrangler dev --local E2E
npm run dev            # local single-IP mode (strict 4 conns/IP)
npm run dev:multi      # local multi-client mode (loopback bypass enabled)
```

> Keep the repository free of `node_modules` and `.wrangler`: copy `valley/harbor-worker` to a temporary directory alongside sibling `tools/tabletop_parity_fixtures.json` and `godot/assets/tabletop/starter_tidebridge.json` under the same temp parent before running `npm ci && npm run typecheck && npm test`.
