import { describe, expect, it } from "vitest";
import worker from "../../src/index";
import { sha256Hex } from "../../src/crypto";
import {
  BANNED_DROP_CATEGORIES,
  BANNED_DROP_EXACT_IDS,
  CAFE_MAX_X,
  CAFE_MAX_Z,
  CAFE_MIN_X,
  CAFE_MIN_Z,
  DEFAULT_CAFE_SPAWN,
  DEFAULT_HARBOR_SPAWN,
  GRID_MAX_X,
  GRID_MAX_Z,
  GRID_MIN_X,
  GRID_MIN_Z,
  HARBOR_NO_PLACE_ZONES,
  checkDropTileAllowed,
  checkFurniturePlacementBounds,
  isBannedDropItemId,
  isValidSeatForZone,
  isValidZonePos,
  sanitizeDropItemPayload,
  sanitizeDropMeta,
  sanitizeTabletopBoxRef,
} from "../../src/harbor_map_bounds";
import { HomeRoom } from "../../src/home_room";
import { inspectSnapshot, type Frame } from "../../src/home_snapshot";
import { LobbyDO } from "../../src/lobby_do";
import type { Env } from "../../src/protocol";
import { RoomDO } from "../../src/room_do";
import {
  SCHEMA_VERSION,
  applyTabletopAction,
  buildViewFor,
  createTabletopSession,
  startTabletopSession,
  validateTabletopBoxManifest,
} from "../../src/tabletop_engine";
import {
  type TestIdentity,
  buildHelloMessage,
  generateTestIdentity,
} from "../helpers/crypto_client";
import {
  FakeDurableObjectState,
  type FakeWebSocket,
  createFakeNamespace,
  createFakeWebSocketPair,
} from "../helpers/fake_do";
import { homeFixture } from "../helpers/home_fixture";

/** Deterministic Mulberry32 PRNG so every failure reproduces from its exact integer seed. */
function makeRng(seed: number): () => number {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function randInt(rng: () => number, min: number, max: number): number {
  return min + Math.floor(rng() * (max - min + 1));
}

function pick<T>(rng: () => number, arr: readonly T[]): T {
  return arr[Math.floor(rng() * arr.length)]!;
}

/** Deterministic prefix/step-removal shrinker for command-sequence counterexamples. */
function shrinkSequence<T>(
  seq: readonly T[],
  fails: (candidate: readonly T[]) => boolean,
): readonly T[] {
  let best = seq.slice();
  let changed = true;
  while (changed && best.length > 1) {
    changed = false;
    // Try halving from tail first
    const half = Math.max(1, Math.floor(best.length / 2));
    if (half < best.length && fails(best.slice(0, half))) {
      best = best.slice(0, half);
      changed = true;
      continue;
    }
    // Single-element removal pass
    for (let i = best.length - 1; i >= 0; i--) {
      if (best.length <= 1) break;
      const cand = best.slice(0, i).concat(best.slice(i + 1));
      if (fails(cand)) {
        best = cand;
        changed = true;
        break;
      }
    }
  }
  return best;
}

const VALID_DROP_SPOTS: ReadonlyArray<{ gx: number; gz: number }> = [
  { gx: 20, gz: 20 },
  { gx: 22, gz: 25 },
  { gx: 25, gz: 30 },
  { gx: 30, gz: 22 },
  { gx: 35, gz: 35 },
  { gx: 28, gz: 40 },
  { gx: 40, gz: 25 },
  { gx: 18, gz: 50 },
];

async function createPublicRoomHarness(seedTag: string) {
  let now = 1_800_000_000_000;
  const roomId = `pub-1`;
  const state = new FakeDurableObjectState();
  const lobbyState = new FakeDurableObjectState();
  let room!: RoomDO;
  let lastSockets!: [FakeWebSocket, FakeWebSocket];
  const lobby = new LobbyDO(lobbyState.asDurableObjectState(), {} as Env, {
    nowFn: () => now,
  });
  const env: Env = {
    ROOM: createFakeNamespace(() => room),
    LOBBY: createFakeNamespace(() => lobby),
    ALLOW_LOCAL_MULTI_CLIENT: "1",
    MAX_CONNS_PER_IP: "16",
    HARBOR_HARD_CAP: "12",
  };
  const wake = () => {
    room = new RoomDO(state.asDurableObjectState(), env, {
      nowFn: () => now,
      createUpgradeResponse: () => new Response("ok", { status: 200 }),
      createWebSocketPair: () => {
        lastSockets = createFakeWebSocketPair();
        return lastSockets as unknown as [WebSocket, WebSocket];
      },
    });
  };
  wake();

  const connect = async (
    id: TestIdentity,
    opts?: { cx?: number; cz?: number; gift_receipts?: boolean; ip?: string },
  ) => {
    const req = new Request(`https://harbor.test/ws/${roomId}`, {
      headers: {
        Upgrade: "websocket",
        "CF-Connecting-IP": opts?.ip ?? `10.0.${seedTag}.1`,
        "x-harbor-room-id": roomId,
      },
    });
    const res = await room.fetch(req);
    expect(res.status).toBe(200);
    const [client, server] = lastSockets;
    const ws = server as unknown as WebSocket;
    const send = (msg: Frame) => room.webSocketMessage(ws, JSON.stringify(msg));
    await send({
      ...(await buildHelloMessage(id, roomId, {
        ts_ms: now,
        cx: opts?.cx ?? DEFAULT_HARBOR_SPAWN.cx,
        cz: opts?.cz ?? DEFAULT_HARBOR_SPAWN.cz,
      })),
      gift_receipts: opts?.gift_receipts ?? true,
    });
    const frames = client.drainJson();
    return {
      id,
      fp: id.fp_id,
      client,
      ws,
      send,
      welcome: frames.find((f) => f.t === "welcome") ?? null,
      frames,
      drain: () => client.drainJson(),
      disconnect: () => room.webSocketClose(ws, 1006, "chaos_drop", false),
    };
  };

  return {
    room,
    state,
    wake,
    connect,
    advance: (ms: number) => {
      now += ms;
    },
    alarm: () => room.alarm(),
  };
}

async function createHomesteadHarness(
  prebuiltHost?: TestIdentity,
  extra?: {
    protectedIds?: string[];
    extraUnits?: Record<string, { zone: string; id: string; price_g: number }>;
  },
) {
  let now = 1_800_100_000_000;
  const state = new FakeDurableObjectState();
  const lobbyState = new FakeDurableObjectState();
  let room!: RoomDO;
  let sockets!: [FakeWebSocket, FakeWebSocket];
  const env: Env = {
    ROOM: createFakeNamespace(() => room),
    LOBBY: createFakeNamespace(() => lobby),
    ALLOW_LOCAL_MULTI_CLIENT: "1",
    HARBOR_HARD_CAP: "2",
    MAX_CONNS_PER_IP: "16",
  };
  const wake = () => {
    room = new RoomDO(state.asDurableObjectState(), env, {
      nowFn: () => now,
      createUpgradeResponse: () => new Response("ok", { status: 200 }),
      createWebSocketPair: () => {
        sockets = createFakeWebSocketPair();
        return sockets as unknown as [WebSocket, WebSocket];
      },
    });
  };
  wake();
  const lobby = new LobbyDO(lobbyState.asDurableObjectState(), env, {
    nowFn: () => now,
  });
  const http = (path: string, init?: RequestInit) =>
    worker.fetch(new Request("https://worker.test" + path, init), env, {
      waitUntil() {},
    } as unknown as ExecutionContext);
  const post = (path: string, data: Frame) =>
    http(path, { method: "POST", body: JSON.stringify(data) });
  const put = async (hash: string, body: string) => {
    expect((await http("/blob/" + hash, { method: "PUT", body })).status).toBe(200);
  };

  const host = prebuiltHost ?? (await generateTestIdentity());
  const rawManifest = {
    schema_version: SCHEMA_VERSION,
    box_id: "box_prop_test",
    title: "属性测试盒",
    license: "play_only",
    original_author_fp: host.fp_id,
    original_author_name: "麦麦",
    appearance_bp_hash: "b".repeat(64),
    editor_notes: "SECRET_PROP_EDITOR_NOTE",
    author_draft: "SECRET_PROP_AUTHOR_DRAFT",
    games: [
      {
        id: "race",
        title: "走格",
        min_players: 2,
        max_players: 4,
        default_play_mode: "rules",
        stops: [
          { id: "a", label: "起点", next: ["b"] },
          { id: "b", label: "终点", next: [] },
        ],
        piece_templates: [],
        card_templates: [],
        dice_templates: [],
        rules: [],
      },
    ],
  };
  const view = JSON.stringify({
    schema_version: SCHEMA_VERSION,
    box_id: "box_prop_test",
    title: "属性测试盒",
    license: "play_only",
    original_author_fp: host.fp_id,
    original_author_name: "麦麦",
    appearance_bp_hash: "b".repeat(64),
    edit_source_stripped: true,
    games: rawManifest.games.map(({ id, title }) => ({ id, title })),
  });
  const tableHash = await sha256Hex(new TextEncoder().encode(view));
  await put(tableHash, view);
  const { hash } = await homeFixture(put, { tableHash });
  const openMsg = {
    ...(await buildHelloMessage(host, "host_open:" + hash, { ts_ms: now })),
    host_fp: host.fp_id,
    snapshot_manifest_hash: hash,
  };
  const openRes = await post("/host_open", openMsg);
  const meta = await openRes.json<Frame>();
  expect(meta.ok).toBe(true);

  if (extra?.protectedIds || extra?.extraUnits) {
    const loaded = HomeRoom.load(state.asDurableObjectState().storage)!;
    if (extra.protectedIds) loaded.data.view.protectedIds.push(...extra.protectedIds);
    if (extra.extraUnits) Object.assign(loaded.data.view.units, extra.extraUnits);
    loaded.save("view");
    wake();
  }

  const join = async (identity: TestIdentity, extraHello: Frame = {}) => {
    const res = await http(String(meta.ws_path), { headers: { Upgrade: "websocket" } });
    expect(res.status).toBe(200);
    const [client, server] = sockets;
    const ws = server as unknown as WebSocket;
    const send = (msg: Frame) => room.webSocketMessage(ws, JSON.stringify(msg));
    await send({
      ...(await buildHelloMessage(identity, String(meta.room_id), {
        ts_ms: now,
        cx: 31,
        cz: 45,
      })),
      gift_receipts: true,
      ...extraHello,
    });
    const frames = client.drainJson();
    return {
      id: identity,
      fp: identity.fp_id,
      client,
      ws,
      send,
      frames,
      welcome: frames.find((f) => f.t === "welcome") ?? null,
      drain: () => client.drainJson(),
      disconnect: () => room.webSocketClose(ws, 1006, "gone", false),
    };
  };

  return {
    host,
    meta,
    hash,
    tableHash,
    rules: rawManifest,
    state,
    join,
    wake,
    advance: (ms: number) => {
      now += ms;
    },
    alarm: () => room.alarm(),
    now: () => now,
  };
}

function makeHiddenCardManifest(): Record<string, unknown> {
  return {
    schema_version: SCHEMA_VERSION,
    box_id: "box_prop_hidden_cards",
    title: "暗牌属性测试",
    license: "allow_copy",
    original_author_fp: "hb_1111222233334444",
    original_author_name: "麦麦工坊",
    appearance_bp_hash: "a".repeat(64),
    sketch_bundle_hashes: [],
    layout_bundle_hashes: [],
    games: [
      {
        id: "secret_duel",
        title: "暗牌对决",
        min_players: 2,
        max_players: 4,
        default_play_mode: "rules",
        initial_phase: "play",
        initial_hand_size: 2,
        initial_hand_deck_id: "main",
        reshuffle_discard_on_empty: false,
        play_to_discard: false,
        stops: [{ id: "table_center", label: "牌桌中央", x: 0, y: 0, z: 0, next: [], tags: [] }],
        piece_templates: [],
        card_templates: [
          { id: "secret_ace_gold", label: "SECRET_ACE_GOLD", tags: ["trump"], text: "A" },
          { id: "secret_storm_king", label: "SECRET_STORM_KING", tags: ["storm"], text: "K" },
          { id: "secret_pearl_queen", label: "SECRET_PEARL_QUEEN", tags: ["pearl"], text: "Q" },
          { id: "secret_coral_jack", label: "SECRET_CORAL_JACK", tags: ["coral"], text: "J" },
          { id: "secret_shell_ten", label: "SECRET_SHELL_TEN", tags: ["shell"], text: "10" },
          { id: "secret_kelp_nine", label: "SECRET_KELP_NINE", tags: ["kelp"], text: "9" },
        ],
        dice_templates: [
          {
            id: "d_fair",
            label: "潮汐骰",
            faces: [
              { id: "f1", label: "一", value: 1, weight: 1, tags: [] },
              { id: "f2", label: "二", value: 2, weight: 1, tags: [] },
            ],
          },
        ],
        initial_pieces: [],
        initial_decks: [
          {
            id: "main",
            cards: [
              "secret_ace_gold",
              "secret_storm_king",
              "secret_pearl_queen",
              "secret_coral_jack",
              "secret_shell_ten",
              "secret_kelp_nine",
            ],
            shuffle: true,
          },
        ],
        initial_vars: {},
        rules: [
          {
            id: "r_trump_bonus",
            on: "card_play",
            when: [{ op: "card_has_tag", card: "event_card", tag: "trump" }],
            do: [
              { op: "add_score", seat: "actor", delta: 3 },
              { op: "emit_private_notice", seat: "actor", code: "trump_hit", text: "SECRET_NOTICE_ONLY_ACTOR" },
            ],
          },
        ],
      },
    ],
  };
}

describe("Swarm Property-Based Invariants (multi-seed randomized interleavings)", () => {
  it("Property 1: Contraband rejection & meta sanitization hold across 300 fuzzed drop payloads", () => {
    const rng = makeRng(0x5eed_c001);
    const bannedIds = Array.from(BANNED_DROP_EXACT_IDS);
    const bannedCats = Array.from(BANNED_DROP_CATEGORIES);
    const forbiddenMetaKeys = [
      "sell_price",
      "bells_value",
      "sell_price_override",
      "harbor_gift",
      "__proto__",
      "constructor",
      "prototype",
      "gift_from_evil",
      "GIFT_FROM_ADMIN",
    ];

    for (let i = 0; i < 300; i++) {
      const mode = randInt(rng, 0, 3);
      if (mode === 0) {
        const badId = pick(rng, bannedIds);
        const res = sanitizeDropItemPayload({
          id: rng() < 0.5 ? badId : badId.toUpperCase(),
          qty: randInt(rng, 1, 5),
          category: "fruit",
        });
        expect(res.ok, `seed=${i} badId=${badId} must be rejected`).toBe(false);
      } else if (mode === 1) {
        const badCat = pick(rng, bannedCats);
        const res = sanitizeDropItemPayload({
          id: `custom_item_${i}`,
          qty: randInt(rng, 1, 5),
          category: badCat,
        });
        expect(res.ok, `seed=${i} badCat=${badCat} must be rejected`).toBe(false);
      } else if (mode === 2) {
        const badQty = pick(rng, [0, -1, -999, 100, 9999, Number.NaN, Number.POSITIVE_INFINITY, 1.5]);
        const res = sanitizeDropItemPayload({
          id: "fruit_apple",
          qty: badQty,
          category: "fruit",
        });
        expect(res.ok, `seed=${i} badQty=${String(badQty)} must be rejected`).toBe(false);
      } else {
        const rawMeta: Record<string, unknown> = { benign_note: `ok_${i}` };
        const fk = pick(rng, forbiddenMetaKeys);
        rawMeta[fk] = 999999;
        const cleaned = sanitizeDropMeta(rawMeta);
        expect(Object.prototype.hasOwnProperty.call(cleaned, fk)).toBe(false);
        expect(cleaned.benign_note).toBe(`ok_${i}`);
      }
    }

    // Tabletop box ref smuggling: forbidden license / invalid hash / oversized bundles
    for (let i = 0; i < 100; i++) {
      const badRef = sanitizeTabletopBoxRef({
        box_id: "box_bad",
        title: "smuggle",
        license: rng() < 0.5 ? "steal_all" : 123,
        box_version_hash: "z".repeat(64),
        sketch_bundle_hashes: ["a".repeat(64), "b".repeat(64), "c".repeat(64), "d".repeat(64), "e".repeat(64)],
      });
      expect(badRef.ok, `bad tabletop_box_ref i=${i} must be rejected`).toBe(false);
    }
  });

  it("Property 2: Concurrent item_drop + simultaneous multi-peer item_claim + gift_ack replay preserves strict conservation across 120 interleaved seeds", async () => {
    const ids = await Promise.all(Array.from({ length: 4 }, () => generateTestIdentity()));
    const spot = VALID_DROP_SPOTS[0]!;
    let totalDropsAcrossAllSeeds = 0;
    let totalClaimsAcrossAllSeeds = 0;

    for (let seed = 0; seed < 120; seed++) {
      const rng = makeRng(0x1000 + seed);
      const h = await createPublicRoomHarness(String(seed % 250));
      const peers = [];
      for (let idx = 0; idx < ids.length; idx++) {
        peers.push(
          await h.connect(ids[idx]!, {
            cx: spot.gx,
            cz: spot.gz,
            ip: `10.9.${seed % 250}.${idx + 1}`,
          }),
        );
      }
      for (const p of peers) p.drain();

      let droppedCount = 0;
      let reclaimedCount = 0;
      let dropSeq = 0;
      const liveDrops = new Map<string, string>(); // drop_uid -> owner_fp
      const claimedByDrop = new Map<string, string>();
      const unackedByPeer = new Map<string, Set<string>>();
      const dupes: string[] = [];

      const steps = randInt(rng, 4, 7);
      for (let st = 0; st < steps; st++) {
        const action = rng();
        if (action < 0.5 && droppedCount < 4) {
          const dropper = pick(rng, peers);
          const qty = randInt(rng, 1, 3);
          dropSeq++;
          await dropper.send({
            t: "item_drop",
            gift_receipts: true,
            client_drop_id: `prop_d_${seed}_${dropSeq}`,
            gx: spot.gx,
            gz: spot.gz,
            item: { id: "fruit_apple", qty, category: "fruit", meta: { seed_tag: seed, step: st } },
          });
          for (const f of dropper.drain()) {
            if (f.t === "drop_spawned" && f.drop && typeof (f.drop as Frame).drop_uid === "string") {
              const d = f.drop as Frame;
              const duid = String(d.drop_uid);
              liveDrops.set(duid, String(d.owner_fp));
              droppedCount++;
              totalDropsAcrossAllSeeds++;
            }
          }
          for (const p of peers) p.drain();
        } else if (liveDrops.size > 0) {
          const targetDrop = pick(rng, Array.from(liveDrops.keys()));
          const ownerFp = liveDrops.get(targetDrop)!;
          // Race ALL peers simultaneously on the exact same drop_uid!
          const order = peers.slice();
          for (let k = order.length - 1; k > 0; k--) {
            const j = Math.floor(rng() * (k + 1));
            const tmp = order[k]!;
            order[k] = order[j]!;
            order[j] = tmp;
          }
          await Promise.all(
            order.map((p) => p.send({ t: "item_claim", gift_receipts: true, drop_uid: targetDrop })),
          );

          let winnersThisRace = 0;
          let winnerPeerIdx = -1;
          for (let pi = 0; pi < peers.length; pi++) {
            const p = peers[pi]!;
            for (const f of p.drain()) {
              if (f.t === "drop_claimed" && String(f.drop_uid) === targetDrop && String(f.claimer_fp) === p.fp) {
                winnersThisRace++;
                winnerPeerIdx = pi;
                if (claimedByDrop.has(targetDrop)) {
                  dupes.push(`seed=${seed} drop=${targetDrop} claimed twice: ${claimedByDrop.get(targetDrop)} & ${p.fp}`);
                } else {
                  claimedByDrop.set(targetDrop, p.fp);
                  liveDrops.delete(targetDrop);
                  totalClaimsAcrossAllSeeds++;
                  if (ownerFp === p.fp) {
                    reclaimedCount++;
                  }
                  const wSet = unackedByPeer.get(p.fp) ?? new Set<string>();
                  wSet.add(targetDrop);
                  unackedByPeer.set(p.fp, wSet);
                  const gSet = unackedByPeer.get(ownerFp) ?? new Set<string>();
                  gSet.add(targetDrop);
                  unackedByPeer.set(ownerFp, gSet);
                }
              }
            }
          }
          if (winnersThisRace !== 1) {
            dupes.push(`seed=${seed} drop=${targetDrop} expected 1 race winner, got ${winnersThisRace}`);
          }

          // Cross-peer gift_ack attack: a loser MUST NOT clear the winner's receipt!
          if (winnerPeerIdx >= 0 && rng() < 0.5) {
            const loserIdx = (winnerPeerIdx + 1) % peers.length;
            if (peers[loserIdx]!.fp !== ownerFp) {
              await peers[loserIdx]!.send({ t: "gift_ack", drop_uid: targetDrop });
              peers[loserIdx]!.drain();
            }
          }
        }
      }

      // Verify exact SQLite ground_drops conservation
      const dbDrops = Number(
        h.state.asDurableObjectState().storage.sql
          .exec("SELECT COUNT(*) AS n FROM ground_drops")
          .toArray()[0]!.n,
      );
      expect(dbDrops, `seed=${seed} SQLite ground_drops mismatch`).toBe(liveDrops.size);
      expect(liveDrops.size + claimedByDrop.size, `seed=${seed} total drop conservation`).toBe(droppedCount);
      expect(reclaimedCount).toBeLessThanOrEqual(claimedByDrop.size);

      // Disconnect + reconnect a peer with unacked receipts -> verify exact replay, then ack clears it
      const peerWithReceipts = peers.find((p) => (unackedByPeer.get(p.fp)?.size ?? 0) > 0);
      if (peerWithReceipts) {
        const expectedRids = Array.from(unackedByPeer.get(peerWithReceipts.fp)!);
        await peerWithReceipts.disconnect();
        h.advance(3_000);
        const rejoined = await h.connect(peerWithReceipts.id, {
          cx: spot.gx,
          cz: spot.gz,
          ip: `10.9.${seed % 250}.99`,
        });
        const replayedUids = new Set(
          ((rejoined.welcome?.gift_receipts as Frame[]) ?? []).map((r) => String(r.drop_uid ?? "")),
        );
        for (const rid of expectedRids) {
          expect(replayedUids.has(rid), `seed=${seed} unacked receipt ${rid} missing on reconnect`).toBe(true);
          await rejoined.send({ t: "gift_ack", drop_uid: rid });
          await rejoined.send({ t: "gift_ack", drop_uid: rid }); // idempotent duplicate ack
        }
        rejoined.drain();
        await rejoined.disconnect();
        const rejoined2 = await h.connect(peerWithReceipts.id, {
          cx: spot.gx,
          cz: spot.gz,
          ip: `10.9.${seed % 250}.98`,
        });
        expect((rejoined2.welcome?.gift_receipts as Frame[]) ?? []).toHaveLength(0);
      }

      expect(dupes, `item conservation violation at seed=${seed}`).toEqual([]);
    }
    expect(totalDropsAcrossAllSeeds).toBeGreaterThan(200);
    expect(totalClaimsAcrossAllSeeds).toBeGreaterThan(100);
  }, 30_000);

  it("Property 3: Homestead shop_buy_req + recovery:true replay & set_guest_tier isolation hold across 100 random interleavings", async () => {
    const hostId = await generateTestIdentity();
    const guestId = await generateTestIdentity();
    const bystanderId = await generateTestIdentity();

    for (let seed = 0; seed < 100; seed++) {
      const rng = makeRng(0x2000 + seed);
      const h = await createHomesteadHarness(hostId);
      const owner = await h.join(h.host);
      const guest = await h.join(guestId);
      const bystander = await h.join(bystanderId);
      const txId = `tx_prop_${seed}`;

      // Randomize tier downgrade before/during op requests
      const tierSeq: Array<"default" | "assist" | "full"> = ["default", "assist", "full"];
      const guestTier = pick(rng, tierSeq);
      await owner.send({ t: "set_guest_tier", target_fp: guest.fp, tier: guestTier });
      owner.drain();
      guest.drain();

      // Unauthorized guest attempting host-only operations must ALWAYS fail
      await guest.send({ t: "close_home" });
      await guest.send({ t: "kick_peer", target_fp: bystander.fp });
      await guest.send({ t: "set_guest_tier", target_fp: bystander.fp, tier: "full" });
      const guestAdminResp = guest.drain();
      for (const f of guestAdminResp) {
        if (f.t === "error") {
          expect(["host_only", "forbidden"]).toContain(String(f.code));
        }
        expect(f.t).not.toBe("home_closed");
      }

      // Guest attempts restricted terraform/world edit op when tier == default
      if (guestTier === "default") {
        await guest.send({
          t: "home_op_req",
          op: "terraform_paint",
          req_id: `req_forbid_${seed}`,
          zone: "outdoors",
          args: { gx: 30, gz: 45 },
        });
        const errs = guest.drain().filter((f) => f.t === "home_op_ack" || f.t === "error");
        expect(errs.length).toBeGreaterThan(0);
        for (const e of errs) {
          expect(e.ok).not.toBe(true);
        }
      }

      // Move guest into cabin:left before issuing shop_buy_req (matches home_room.ts zone guard)
      await guest.send({ t: "move", zone: "cabin:left", cx: 0, cz: 0 });
      guest.drain();

      // Submit shop_buy_req, randomly retry with identical tx_id, wake/reconnect host with recovery
      const buyFrame = {
        t: "shop_buy_req",
        tx_id: txId,
        zone: "cabin:left",
        unit_id: "cabin_1",
        price_g: 500,
      };
      await guest.send(buyFrame);
      const ownerFrames1 = owner.drain();
      const forwarded = ownerFrames1.filter((f) => f.t === "shop_buy_req" && f.tx_id === txId);
      expect(forwarded.length).toBe(1);
      const expectedItemId = String(forwarded[0]!.item_id ?? "");

      // Duplicate buyer retry while in flight must NOT emit a second fresh purchase request
      await guest.send(buyFrame);
      const dupForward = owner.drain().filter((f) => f.t === "shop_buy_req" && f.tx_id === txId && f.recovery !== true);
      expect(dupForward.length).toBe(0);

      // Host commits or rejects randomly, then replays ACK twice
      const commitDecision = rng() < 0.7;
      const ackFrame: Frame = {
        t: "shop_buy_ack",
        guest_fp: guest.fp,
        tx_id: txId,
        ok: commitDecision,
        ...(commitDecision
          ? { item: { id: expectedItemId, qty: 1 } }
          : { code: "sold_out" }),
      };
      await owner.send(ackFrame);
      await owner.send(ackFrame); // duplicate ACK must be idempotent

      const guestFramesAfter = guest.drain().filter((f) => f.t === "shop_buy_ack" && f.tx_id === txId);
      expect(guestFramesAfter.length).toBe(1);
      expect(Boolean(guestFramesAfter[0]!.ok)).toBe(commitDecision);

      // Bystander must NEVER receive guest's private shop_buy_ack decision
      const bystanderLeak = bystander.drain().filter((f) => f.t === "shop_buy_ack" && f.tx_id === txId);
      expect(bystanderLeak).toEqual([]);

      // Simulate host abrupt drop + wake recovery -> terminal decision MUST stick, never flip!
      if (rng() < 0.5) {
        await owner.disconnect();
        h.advance(2_000);
        h.wake();
        const owner2 = await h.join(h.host);
        await owner2.send({
          t: "shop_buy_ack",
          guest_fp: guest.fp,
          tx_id: txId,
          ok: !commitDecision,
          ...(!commitDecision
            ? { item: { id: expectedItemId, qty: 1 } }
            : { code: "flip_attempt" }),
        });
        const guestFlip = guest.drain().filter((f) => f.t === "shop_buy_ack" && f.tx_id === txId);
        expect(guestFlip).toEqual([]);
      }
    }
  }, 30_000);

  it("Property 4: Zone bounds, 16 harbor no-place rects & cross-zone earshot isolation hold across 500 random coordinates", () => {
    expect(HARBOR_NO_PLACE_ZONES.length).toBe(16);
    const rng = makeRng(0x3000_cafe);

    for (let i = 0; i < 500; i++) {
      // Every point inside each of the 16 no-place zones must be rejected for furniture placement
      const zone = pick(rng, HARBOR_NO_PLACE_ZONES);
      const gx = randInt(rng, zone.min_x, zone.max_x);
      const gz = randInt(rng, zone.min_z, zone.max_z);
      const res = checkFurniturePlacementBounds(gx, gz, 1, 1, 0);
      expect(res.ok, `no-place zone ${zone.name} (${gx},${gz}) allowed placement`).toBe(false);

      // Out-of-bounds outdoor coordinates must fail
      const badX = rng() < 0.5 ? GRID_MIN_X - randInt(rng, 1, 20) : GRID_MAX_X + randInt(rng, 1, 20);
      const badZ = rng() < 0.5 ? GRID_MIN_Z - randInt(rng, 1, 20) : GRID_MAX_Z + randInt(rng, 1, 20);
      expect(isValidZonePos("outdoors", badX, 40)).toBe(false);
      expect(isValidZonePos("outdoors", 40, badZ)).toBe(false);
      expect(checkDropTileAllowed(badX, 40).ok).toBe(false);

      // Out-of-bounds cafe coordinates must fail, spawn must succeed
      expect(isValidZonePos("cafe", DEFAULT_CAFE_SPAWN.cx, DEFAULT_CAFE_SPAWN.cz)).toBe(true);
      const badCx = rng() < 0.5 ? CAFE_MIN_X - 0.5 - rng() * 5 : CAFE_MAX_X + 0.5 + rng() * 5;
      const badCz = rng() < 0.5 ? CAFE_MIN_Z - 0.5 - rng() * 5 : CAFE_MAX_Z + 0.5 + rng() * 5;
      expect(isValidZonePos("cafe", badCx, 0)).toBe(false);
      expect(isValidZonePos("cafe", 0, badCz)).toBe(false);

      // Cross-zone seat prefixes must never mix
      expect(isValidSeatForZone("outdoors", `cafe:stool_${i}`)).toBe(false);
      expect(isValidSeatForZone("cafe", `furn:chair_${i}`)).toBe(false);
      expect(isValidSeatForZone("cafe", `stage:w:0:${i % 8}`)).toBe(false);
    }
  });

  it("Property 5: Tabletop hidden-card redaction, req_id idempotency, stale expected_rev rejection & bad-dice rejection hold across 150 random matches", () => {
    const manifest = makeHiddenCardManifest();
    const val = validateTabletopBoxManifest(manifest);
    expect(val.ok).toBe(true);
    const validManifest = (val as { ok: true; manifest: any }).manifest;

    for (let seed = 0; seed < 150; seed++) {
      const rng = makeRng(0x4000 + seed);
      const state = createTabletopSession({
        table_id: `tbl_prop_${seed}`,
        host_fp: "hb_0000000000000001",
        host_name: "甲",
        zone: "cafe",
        source_kind: "pocket",
        furn_uid: "",
        box_version_hash: "a".repeat(64),
        manifest_hash: "b".repeat(64),
        sketch_bundle_hashes: [],
        layout_bundle_hashes: [],
        manifest: validManifest,
        game_id: "secret_duel",
        play_mode: "rules",
        now_ms: 9000 + seed,
      });
      state.seats.push({
        seat_id: 1,
        fp_id: "hb_0000000000000002",
        name: "乙",
        connected: true,
        in_grace: false,
        score: 0,
        hand: [],
        private_notices: [],
        skip_next_turn: false,
        last_control_gen: 0,
      });
      const started = startTabletopSession(state, { nowMs: 9100 + seed });
      expect(started.ok).toBe(true);

      const p1 = "hb_0000000000000001";
      const p2 = "hb_0000000000000002";

      const checkRedaction = (tag: string) => {
        const v1 = buildViewFor(state, p1);
        const v2 = buildViewFor(state, p2);
        const vs = buildViewFor(state, "spectator_x");

        const s1Hand = new Set((v1.my_hand ?? []).map((c) => c.card_uid));
        const s2Hand = new Set((v2.my_hand ?? []).map((c) => c.card_uid));

        // Viewer p1 must NEVER see p2's secret card uids inside hands/decks/logs
        const s1Json = JSON.stringify({ ...v1, my_hand: [] });
        const s2Json = JSON.stringify({ ...v2, my_hand: [] });
        const spJson = JSON.stringify(vs);
        for (const uid of s2Hand) {
          expect(s1Json.includes(String(uid)), `seed=${seed} ${tag}: p1 saw p2 card ${uid}`).toBe(false);
          expect(spJson.includes(String(uid)), `seed=${seed} ${tag}: spectator saw p2 card ${uid}`).toBe(false);
        }
        for (const uid of s1Hand) {
          expect(s2Json.includes(String(uid)), `seed=${seed} ${tag}: p2 saw p1 card ${uid}`).toBe(false);
          expect(spJson.includes(String(uid)), `seed=${seed} ${tag}: spectator saw p1 card ${uid}`).toBe(false);
        }
        // Deck order must never be exposed in public view
        for (const d of Object.values(vs.decks ?? {})) {
          expect(Array.isArray((d as Record<string, unknown>).cards)).toBe(false);
        }
      };

      checkRedaction("init");

      const executedCmds: Array<{ actor: string; op: string; req_id: string }> = [];
      for (let turn = 0; turn < 10; turn++) {
        if (state.status !== "playing") break;
        const activeSeat = state.seats[state.turn_seat_idx]!;
        const actor = activeSeat.fp_id;
        const revBefore = state.rev;
        const snapBefore = JSON.stringify(state);

        // Probe stale expected_rev rejection
        if (revBefore > 0 && rng() < 0.35) {
          const stale = applyTabletopAction(state, actor, {
            op: "end_turn",
            req_id: `stale_${seed}_${turn}`,
            expected_rev: revBefore - 1,
          });
          expect(stale.ok).toBe(false);
          expect(state.rev).toBe(revBefore);
          expect(JSON.stringify(state)).toBe(snapBefore);
        }

        // Probe valid action + exact req_id replay idempotency
        const op = rng() < 0.5 ? "draw_card" : "end_turn";
        const reqId = `req_${seed}_${turn}`;
        executedCmds.push({ actor, op, req_id: reqId });
        const r1 = applyTabletopAction(state, actor, {
          op,
          req_id: reqId,
          expected_rev: state.rev,
        });
        const revAfter = state.rev;
        const snapAfter = JSON.stringify(state);
        const r2 = applyTabletopAction(state, actor, {
          op,
          req_id: reqId,
          expected_rev: revBefore,
        });
        if (r1.ok) {
          expect(r2.ok === false || (r2 as { replayed?: boolean }).replayed === true || state.rev === revAfter).toBe(true);
          expect(state.rev).toBe(revAfter);
          expect(JSON.stringify(state)).toBe(snapAfter);
        }
        checkRedaction(`turn_${turn}`);
      }

      // Sanity check shrinker utility compiles & shrinks deterministically
      const shrunk = shrinkSequence(executedCmds, (cand) => cand.some((c) => c.op === "end_turn" || c.op === "draw_card"));
      expect(shrunk.length).toBeLessThanOrEqual(executedCmds.length);
      expect(shrunk.length).toBeGreaterThanOrEqual(1);
    }

    // Zero-weight / negative-weight / NaN dice faces must always be rejected at manifest validation
    const badWeights: Array<unknown> = [0, -1, Number.NaN, Number.POSITIVE_INFINITY];
    for (const badW of badWeights) {
      const badManifest = JSON.parse(JSON.stringify(manifest));
      badManifest.games[0].dice_templates[0].faces[0].weight = badW;
      badManifest.games[0].dice_templates[0].faces[1].weight = badW === 0 ? 0 : 1;
      const res = validateTabletopBoxManifest(badManifest);
      expect(res.ok, `bad dice face weight ${String(badW)} must be rejected`).toBe(false);
    }

    // RAT-01 / RAT-03 / RAT-04 / RAT-06 TS parity hardening checks
    {
      const state = createTabletopSession({
        table_id: "tbl_rat_parity",
        host_fp: "hb_0000000000000001",
        host_name: "鼠甲",
        zone: "cafe",
        source_kind: "pocket",
        furn_uid: "",
        box_version_hash: "a".repeat(64),
        manifest_hash: "b".repeat(64),
        sketch_bundle_hashes: [],
        layout_bundle_hashes: [],
        manifest: validManifest,
        game_id: "secret_duel",
        play_mode: "rules",
        now_ms: 9000,
      });
      state.seats.push({
        seat_id: 1,
        fp_id: "hb_0000000000000002",
        name: "鼠乙",
        connected: true,
        in_grace: false,
        score: 0,
        hand: [],
        private_notices: [],
        skip_next_turn: false,
        last_control_gen: 0,
      });
      expect(startTabletopSession(state, { nowMs: 9100 }).ok).toBe(true);
      const p1 = "hb_0000000000000001";
      const p2 = "hb_0000000000000002";

      // RAT-04: negative/non-int expected_rev & negative/lockout control_gen rejected
      expect(applyTabletopAction(state, p1, { op: "end_turn", req_id: "r4_1", expected_rev: -1 }).ok).toBe(false);
      expect(applyTabletopAction(state, p1, { op: "end_turn", req_id: "r4_2", expected_rev: 1.5 }).ok).toBe(false);
      expect(applyTabletopAction(state, p1, { op: "end_turn", req_id: "r4_3", control_gen: -1 }).ok).toBe(false);
      expect(applyTabletopAction(state, p1, { op: "end_turn", req_id: "r4_4", control_gen: 999_999_999 }).ok).toBe(false);

      // RAT-01: roll_dice capped at 1 per turn
      const roll1 = applyTabletopAction(state, p1, { op: "roll_dice", die_id: "d_fair", req_id: "r1_1" });
      const roll2 = applyTabletopAction(state, p1, { op: "roll_dice", die_id: "d_fair", req_id: "r1_2" });
      expect(roll1.ok).toBe(true);
      expect(roll2.ok).toBe(false);

      // RAT-03: cross-seat req_id replay does not leak p1's card draw to p2
      const draw1 = applyTabletopAction(state, p1, { op: "draw_card", deck_id: "main", req_id: "r3_shared" });
      const hijack = applyTabletopAction(state, p2, { op: "draw_card", deck_id: "main", req_id: "r3_shared" });
      expect(draw1.ok).toBe(true);
      expect(hijack.ok).toBe(false);
    }
  });

  it("Property 6: Permanent regression properties for invariant-prover CE-01..CE-08 (pid bypass, settle contraband, 32-probe cap, play_only stripping, expired home_closed/recover_only, grace block eviction, atomic drop)", async () => {
    const hostId = await generateTestIdentity();
    const guestId = await generateTestIdentity();

    // CE-01: Integer pid cannot bypass string protectedIds across randomized numeric IDs
    const rng = makeRng(0xce01_ce08);
    for (let i = 0; i < 8; i++) {
      const pidNum = randInt(rng, 1, 9999);
      const h = await createHomesteadHarness(hostId, { protectedIds: [String(pidNum)] });
      const owner = await h.join(hostId);
      const guest = await h.join(guestId);
      await owner.send({ t: "set_guest_tier", target_fp: guest.fp, tier: "full" });
      owner.drain();
      guest.drain();

      await guest.send({
        t: "home_op_req",
        op: "move",
        req_id: `ce01_${i}`,
        zone: "outdoors",
        args: { pid: pidNum, cx: 31, cz: 45 },
      });
      const ack = guest.drain().find((m) => m.t === "home_op_ack");
      expect(ack).toMatchObject({ ok: false, code: "occupied", req_id: `ce01_${i}` });
      expect(owner.drain().filter((m) => m.t === "home_op_req")).toHaveLength(0);
    }

    // CE-02: HomeRoom.settle rejects ALL banned contraband IDs in shop_buy_ack & home_op_ack
    {
      const h = await createHomesteadHarness(hostId, {
        extraUnits: { evil_unit: { zone: "cabin:left", id: "bell_bag", price_g: 10 } },
      });
      const owner = await h.join(hostId);
      const guest = await h.join(guestId);
      await owner.send({ t: "set_guest_tier", target_fp: guest.fp, tier: "assist" });
      await guest.send({ t: "move", zone: "cabin:left", cx: 0, cz: 0 });
      guest.drain();
      owner.drain();

      await guest.send({ t: "shop_buy_req", tx_id: "ce02_buy", zone: "cabin:left", unit_id: "evil_unit", price_g: 10 });
      owner.drain();
      await owner.send({ t: "shop_buy_ack", tx_id: "ce02_buy", guest_fp: guest.fp, ok: true, item: { id: "bell_bag", qty: 1 } });
      expect(owner.drain()[0]).toMatchObject({ t: "error", code: "invalid_receipt" });

      await guest.send({ t: "move", zone: "outdoors", cx: 31, cz: 45 });
      await guest.send({ t: "home_op_req", op: "harvest", req_id: "ce02_yield", zone: "outdoors", args: { pid: "crop_1", cx: 31, cz: 45 } });
      owner.drain();
      for (const badId of Array.from(BANNED_DROP_EXACT_IDS)) {
        await owner.send({
          t: "home_op_ack",
          req_id: "ce02_yield",
          guest_fp: guest.fp,
          ok: true,
          items: [{ id: badId, qty: 1 }],
        });
        expect(owner.drain()[0], `CE-02 contraband ${badId} must fail settle`).toMatchObject({ t: "error", code: "invalid_receipt" });
      }
      expect(isBannedDropItemId("\x00bell_bag")).toBe(true);
    }

    // CE-03 & CE-05 & CE-08: 32-probe cap, home_table_rules secret stripping, control-char client_drop_id atomicity
    {
      const h = await createHomesteadHarness(hostId);
      const owner = await h.join(hostId);
      const guest = await h.join(guestId);
      owner.drain();
      guest.drain();

      // CE-05: home_table_rules strips editor_notes and author_draft before SQLite storage
      await owner.send({ t: "home_table_rules", manifest_hash: h.tableHash, manifest: h.rules });
      const row = h.state.asDurableObjectState().storage.sql
        .exec<{ manifest: string }>("SELECT manifest FROM home_table_rules WHERE view_hash = ?", h.tableHash)
        .toArray()[0]!;
      expect(row.manifest).not.toContain("SECRET_PROP_EDITOR_NOTE");
      expect(row.manifest).not.toContain("SECRET_PROP_AUTHOR_DRAFT");

      // CE-08: control-char client_drop_id rejected with zero phantom home_drops
      await owner.send({ t: "item_drop", client_drop_id: "hd_bad\x00id", item: { id: "fruit_apple", qty: 1 }, gx: 31, gz: 45 });
      expect(owner.drain()[0]).toMatchObject({ t: "error", code: "invalid_drop_id" });
      const hDrops = Number(h.state.asDurableObjectState().storage.sql.exec("SELECT COUNT(*) AS n FROM home_drops").toArray()[0]!.n);
      expect(hDrops).toBe(0);

      // CE-03: 32 probes all answered (not truncated at 24)
      await guest.disconnect();
      const probes = Array.from({ length: 32 }, (_, idx) => ({ tx_id: `ce03_tx_${idx}` }));
      const rec = await h.join(guestId, { recover_only: true, home_probes: probes });
      const receipts = (rec.welcome?.home_receipts as Frame[]) ?? [];
      expect(receipts).toHaveLength(32);
      expect(receipts[31]).toMatchObject({ tx_id: "ce03_tx_31", ok: false, code: "never_received" });
    }

    // CE-06: Expired homestead returns explicit home_closed error AND immediate recover_only welcome
    {
      const h = await createHomesteadHarness(hostId);
      const owner = await h.join(hostId);
      await owner.disconnect();
      h.advance(60_000);
      const normal = await h.join(guestId);
      expect(normal.frames.some((m) => m.t === "error" && m.code === "home_closed")).toBe(true);
      const recovery = await h.join(hostId, { recover_only: true, home_probes: [{ req_id: "ce06_late" }] });
      expect(recovery.welcome).toMatchObject({ t: "welcome", recover_only: true, host_finalized: true });
    }

    // CE-07: Host reconnect with blocked_fps immediately evicts blocked grace-session guest & clears drops
    {
      const h = await createHomesteadHarness(hostId);
      const owner = await h.join(hostId);
      const guest = await h.join(guestId);
      await guest.send({ t: "item_drop", client_drop_id: "ce07_drop", item: { id: "fruit_apple", qty: 1 }, gx: 31, gz: 45 });
      expect(owner.drain().some((m) => m.t === "drop_spawned")).toBe(true);
      await guest.disconnect();
      await owner.disconnect();
      const owner2 = await h.join(hostId, { blocked_fps: [guest.fp] });
      expect(owner2.frames.some((m) => m.t === "peer_left" && m.fp_id === guest.fp)).toBe(true);
      const dropsLeft = Number(h.state.asDurableObjectState().storage.sql.exec("SELECT COUNT(*) AS n FROM ground_drops").toArray()[0]!.n);
      const graceLeft = Number(h.state.asDurableObjectState().storage.sql.exec("SELECT COUNT(*) AS n FROM grace_sessions WHERE fp_id = ?", guest.fp).toArray()[0]!.n);
      expect(dropsLeft).toBe(0);
      expect(graceLeft).toBe(0);
    }

    // CE-04: home_snapshot rejects play_only boxes carrying private_rules, editor_notes, or author_draft
    for (const badField of ["private_rules", "editor_notes", "author_draft"]) {
      const blobs = new Map<string, string>();
      const makeBand = (obj: unknown) => JSON.stringify({ band: 0, seq: 0, data: btoa(JSON.stringify(obj)) });
      blobs.set("2".repeat(64), makeBand({ ground: [1, 10752], height: [0, 10752], path: [0, 10752], chamfer: [0, 10752] }));
      blobs.set("3".repeat(64), JSON.stringify({ band: 0, seq: 0, data: btoa("{}") }));
      blobs.set("4".repeat(64), makeBand({ home: { rooms: {} }, cabin: { rooms: {}, prices: {}, stock: {} } }));
      blobs.set("5".repeat(64), makeBand({ patterns: {}, boxes: { b1: { license: "play_only", [badField]: "SECRET" } } }));
      blobs.set("6".repeat(64), JSON.stringify({ parts: ["2".repeat(64)] }));
      blobs.set("7".repeat(64), JSON.stringify({ parts: Array(6).fill("3".repeat(64)) }));
      blobs.set("8".repeat(64), JSON.stringify({ parts: ["4".repeat(64)] }));
      blobs.set("9".repeat(64), JSON.stringify({ parts: ["5".repeat(64)] }));
      const rootHash = "1".repeat(64);
      blobs.set(rootHash, JSON.stringify({
        v: 1,
        cafe_shop: false,
        home_rooms: { main: { w: 12, d: 10 } },
        terrain_chunk: "6".repeat(64),
        outdoor_world_chunk: "7".repeat(64),
        interiors_and_shop_chunk: "8".repeat(64),
        assets: "9".repeat(64),
      }));
      expect(() => inspectSnapshot(rootHash, (k) => blobs.get(k) ?? null)).toThrow("invalid_snapshot");
    }
  }, 30_000);
});
