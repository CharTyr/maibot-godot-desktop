# Homestead wire v1

Install the Worker with /blobs/missing before upgrading hosts. HTTP 404 or 405
on this endpoint stops publication and prompts the host to update the service.
New guests can read legacy design blobs. Guests running older clients must
upgrade to visit homes with grouped designs.

Before opening or publishing, POST /blobs/missing {hashes:[...]} with 1–60
distinct SHA-256 hashes per request (4096 UTF-8 bytes maximum). The lobby checks
its SQLite store directly and returns {ok:true,missing:[...]} in request order.
This read consumes no write tokens. PUT /blob/<hash> only for absent entries.
Each new blob costs one token. A duplicate costs none. HTTP 429 includes
retry_after_ms, the minimum delay before the next write attempt.

The host shares one 45 s deadline across the snapshot upload, including
preflight and rate-limit waits. At most four blob PUTs run concurrently.
During eviction the lobby counts successful probes as recent accesses for
45 s in memory. Probe the store again even for locally confirmed hashes.

POST /host_open {host_fp,snapshot_manifest_hash,...sign_harbor_auth("host_open:"+snapshot_manifest_hash,ts_ms,nonce)}; POST /match {mode:"home",passcode,fp_id}.
Standard match + host_fp, snapshot_manifest_hash, passcode. Standard hello; welcome adds
room_kind:"homestead", host_fp, snapshot_manifest_hash, tier, host_online, npc.
The signed hello, not the HTTP request, establishes identity.

Root HomeSnapshotManifest (JSON, <2048 UTF-8 bytes), example (hashes shortened):
{"v":1,"home_rooms":{"main":{"w":10.4,"d":8.0}},"cafe_shop":false,"terrain_chunk":"sha256","outdoor_world_chunk":"sha256","interiors_and_shop_chunk":"sha256","assets":"sha256"}
home_rooms keys are unlocked IDs without home: prefix. Cabin rooms are fixed.
Each section hash addresses a JSON index {parts:[hash,...]} of ordered payloads.
Each part is {band,seq,data}; concatenate base64-decoded bytes by seq in each band, parse UTF-8 JSON.
assets uses band 0; includes references, not editor sources. Interior index adds
tables:[{zone,furn_uid,manifest_hash}], bulletin:boolean, notes:[{note_id,author_fp}].
The assets.patterns map associates each visible design ID with a blob hash.
A blob holds one legacy {id,kind,name,px,rev} design or {patterns:[design,...]}
packed to at most 24,576 UTF-8 bytes. Resolve each unique hash once. Every ID
must occur exactly once in its referenced blob. Both the lobby and the guest
validate the ID and 256 (s16) or 1024 (p32) hexadecimal palette indices.
For a placed play_only box, manifest_hash identifies only the renderable view with
edit_source_stripped=true. The owner sends home_table_rules {manifest_hash,manifest}
privately to RoomDO on welcome and after a confirmed snapshot change. Never PUT
the executable manifest in public CAS. A furniture table_open omits the bundle
lists for this view; RoomDO resolves them from its validated private manifest.
Missing rules fail closed (rules_unavailable); they are never sent to spectators.
For either resident's or visitor's play_only pocket box, table_open carries the
executable private_rules only to RoomDO, never in public blobs or table views.
Both hashes identify the stripped view. The board assets must match this view.
For home play_only gifts, item_drop also carries private_rules separately from
the public item. The room holds them until claim, then includes them only in
the winner's private drop_claimed receipt (also on recovery). The winner seals
them locally for play, without edit/copy/remix permission. Never expose the
original hash or rules in public blobs, the ground item or bystander messages.
Optional root doors:{home:{cx,cz},cabin:{cx,cz},cafe_shop:{cx,cz}}.
Indoor seat_uid = zone + ":" + local_seat_uid. Outdoor unchanged; no stage:.
hello.recover_only retrieves only own receipts. welcome.home_receipts and
home_closed {reason,returned_drop_ids,gift_receipts,home_receipts,home_pending_ids} carry terminal ACKs.
Recovery hello.home_probes lists up to 24 {tx_id} or {req_id} for this room,
then {client_drop_id} probes (48 total). The authenticated owner's gift_status
distinguishes ground / claimed / returned / unknown / never_received. The last
requires a durable ID fence before inclusion in returned_drop_ids. Never infer
refunds from an empty local drop_uid or inbox. Only gift_inbox_complete permits
releasing this room's stale reservations and acknowledged deliveries. Keep
downloads, outstanding receipts and the route until a later clean inbox.
The server replays even previously delivered results for these IDs. It seals
missing IDs with never_received; no refund follows from an empty inbox alone.
Only host_finalized=true (closed room, no outstanding decisions) permits the
owner to discard that room's compact terminal ledger. Never persist a layout
patch in that ledger. On Web, wait for the matching or newer IDBFS pass before
any reserve request, owner decision, receipt ACK or retry leaves its session.
After durable delivery send home_receipt_ack {tx_id / req_id}. Host on recovery:true
replays persisted ACK or rejects without executing. home_block {target_fp,blocked}
is host-only. Bulletin forwarding adds guest_name,guest_home,args.note with
note_id,author_fp,author_name,author_home,utc_ms,text; host sets game_date_label.

set_guest_tier {target_fp,tier} → guest_tier {target_fp,tier}; kick_peer {target_fp},
close_home → home_closed; home_snapshot {snapshot_manifest_hash} broadcasts the new root.
Only a server echo or welcome confirms the root. On rejection, timeout or
reconnect, reconcile with that root and retry dirty state with capped backoff.
welcome and home_snapshot carry sold_units for stale stock still in that root.
Apply sold IDs before installing inventory and retain sales through the visit.
peer_npc_move/state mirror move/state at ≤4 Hz each, state adds name, appearance_hash and bubble. peer_npc_left removes the previous-zone mirror. Interior payload table_world includes weather, time_phase, tide and wind.

home_op_req {req_id,op,zone,args}; shop_buy_req {tx_id,unit_id,price_g,zone}.
Forward with guest_fp,tier,cx,cz. Only host replies home_op_ack/shop_buy_ack
{guest_fp,req_id/tx_id,ok,code?,items?,item?,patch?}; unicast + home_world_patch {patch}.
Replay the same id for a lost reply. Shop item is {id,qty:1,variant}.
Default outdoor: water, toggle, bulletin_post, bulletin_delete.
Assist outdoor: shake_tree, harvest, chop_wood, hit_rock.
RoomDO supplies held_tool from the authenticated state, not args. Both ends check
the prop for water, chop_wood and hit_rock. Indoor surface items carry host_uid;
check the entire moving group for locks, seats and active tables.
Full outdoor: place, move, rotate, stow, move_flower.
Full home:*: place, move, rotate, stow. Never allow these in shops.
args fields: pid, cx, cz, rot, item_id, text or note_id. Bulletin author metadata
comes from the authenticated peer, never args. Host may post through the same rate gate.
