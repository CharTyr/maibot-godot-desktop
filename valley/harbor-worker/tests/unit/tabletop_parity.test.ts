import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { handleBlobPut } from "../../src/blobs";
import { sha256Hex } from "../../src/crypto";
import { LobbyDO } from "../../src/lobby_do";
import { type Env, MAX_BLOB_BYTES, type TabletopPlayMode } from "../../src/protocol";
import { RoomDO } from "../../src/room_do";
import {
  MAX_INSTANCES,
  MAX_LAYOUT_BUNDLES,
  MAX_SKETCH_BUNDLES,
  type TabletopActionInput,
  type TabletopBoxManifest,
  type TabletopView,
  type TabletopWorldEvent,
  applyTabletopAction,
  applyTabletopWorldEvent,
  buildViewFor,
  bumpSeatControlGen,
  canonicalJson,
  createTabletopSession,
  getCanonicalStateHash,
  injectTabletopRngFloats,
  packTabletopBoxToBundles,
  restoreTabletopCardZones,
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

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

function resolveFixturePath(relFromValley: string): string {
  const candidates = [
    // Repo layout: valley/harbor-worker/tests/unit -> valley/<rel>
    path.resolve(__dirname, "../../../", relFromValley),
    // Copied /tmp layout where fixtures sit under <workerRoot>/../<rel> or <workerRoot>/<rel>
    path.resolve(__dirname, "../../", relFromValley),
    path.resolve(__dirname, "../../fixtures", path.basename(relFromValley)),
    path.resolve(process.cwd(), "..", relFromValley),
    path.resolve(process.cwd(), relFromValley),
  ];
  for (const p of candidates) {
    if (fs.existsSync(p)) {
      return p;
    }
  }
  throw new Error(
    `Could not locate fixture '${relFromValley}'. Tried:\n${candidates.map((c) => `  - ${c}`).join("\n")}`,
  );
}

interface ParityFixtureStep {
  count?: number;
  target_id?: string;
  final_hand?: string[];
  kind: "recycle_cards" | "inject_rng" | "bump_control_gen" | "check_views" | "action" | "world_event";
  floats?: number[];
  seat_id?: string;
  action?: Record<string, unknown>;
  event_type?: string;
  payload?: Record<string, unknown>;
  assert_isolation?: boolean;
  expect_hand_counts?: Record<string, number>;
  expect_deck_counts?: Record<string, number>;
  expect_dice_prob?: {
    die_id: string;
    face_id: string;
    total_weight: number;
    probability: number;
  };
  spectator_id?: string;
  expect?: {
    ok?: boolean;
    error?: string;
    state_rev?: number;
    replayed?: boolean;
    control_gen?: number;
    assert_state_unchanged?: boolean;
    roll_face_id?: string;
    turn_seat?: string;
    ended?: boolean;
    winner?: string;
    scores?: Record<string, number>;
    vars?: Record<string, unknown>;
    piece_stop?: { piece_uid: string; stop_id: string };
    stop_has_tag?: { stop_id: string; tag: string };
    stop_missing_tag?: { stop_id: string; tag: string };
    dice_prob?: {
      die_id: string;
      face_id: string;
      total_weight: number;
      probability: number;
    };
  };
}

interface ParityFixtureCase {
  id: string;
  description: string;
  box_ref: string;
  game_id: string;
  play_mode: TabletopPlayMode;
  rng_seed?: number;
  seats: Array<{
    seat_id: string;
    player_id: string;
    display_name: string;
    is_agent?: boolean;
    control_gen?: number;
  }>;
  spectators?: Array<{
    viewer_id: string;
    display_name?: string;
  }>;
  steps: ParityFixtureStep[];
}

interface ParityFixtureDoc {
  schema_version: number;
  description: string;
  boxes: Record<string, Record<string, unknown>>;
  cases: ParityFixtureCase[];
}

function viewStopHasTag(view: TabletopView, stopId: string, tag: string): boolean {
  const st = view.board_stops.find((s) => s.id === stopId);
  return Boolean(st && st.terrain_tags.includes(tag));
}

function assertDiceProb(
  view: TabletopView,
  dp: { die_id: string; face_id: string; total_weight: number; probability: number },
  ctxLabel: string,
): void {
  const eff = view.dice[dp.die_id];
  expect(eff, `${ctxLabel}: missing die ${dp.die_id}`).toBeDefined();
  expect(eff!.ok, `${ctxLabel}: die ${dp.die_id} ok`).toBe(true);
  expect(eff!.total_weight, `${ctxLabel}: total_weight`).toBeCloseTo(dp.total_weight, 4);
  const face = eff!.faces.find((f) => f.id === dp.face_id);
  expect(face, `${ctxLabel}: missing face ${dp.face_id}`).toBeDefined();
  expect(face!.probability, `${ctxLabel}: probability`).toBeCloseTo(dp.probability, 4);
  expect(face!.prob, `${ctxLabel}: prob alias`).toBeCloseTo(dp.probability, 4);
}

describe("Cross-Engine Parity Alignment (Godot IsleTabletopEngine <-> Harbor Worker TS)", () => {
  const fixturePath = resolveFixturePath("tools/tabletop_parity_fixtures.json");
  const starterPath = resolveFixturePath("godot/assets/tabletop/starter_tidebridge.json");
  const fixtureDoc = JSON.parse(fs.readFileSync(fixturePath, "utf8")) as ParityFixtureDoc;
  const starterTidebridge = JSON.parse(fs.readFileSync(starterPath, "utf8")) as Record<string, unknown>;

  it("packs real starter_tidebridge.json (17 sketches, 198 instances, 16 stops) within 24KB blob budgets and passes validateTabletopBoxManifest + static safety gates", async () => {
    const packed = await packTabletopBoxToBundles(starterTidebridge);
    expect(packed.ok).toBe(true);
    if (!packed.ok) return;

    expect(packed.sketch_count).toBe(17);
    expect(packed.instance_count).toBe(198);
    expect(packed.instance_count).toBeLessThanOrEqual(MAX_INSTANCES);
    expect(packed.manifest_bytes).toBeLessThanOrEqual(MAX_BLOB_BYTES);

    const board = packed.manifest.board as Record<string, unknown>;
    const skHashes = board.sketch_bundle_hashes as string[];
    const lyHashes = board.layout_bundle_hashes as string[];
    expect(skHashes.length).toBeGreaterThanOrEqual(1);
    expect(skHashes.length).toBeLessThanOrEqual(MAX_SKETCH_BUNDLES);
    expect(lyHashes.length).toBeGreaterThanOrEqual(1);
    expect(lyHashes.length).toBeLessThanOrEqual(MAX_LAYOUT_BUNDLES);

    for (const [h, bSize] of Object.entries(packed.bundle_bytes)) {
      expect(bSize, `blob ${h} exceeds 24KB`).toBeLessThanOrEqual(MAX_BLOB_BYTES);
    }

    const validated = validateTabletopBoxManifest(packed.manifest);
    expect(validated.ok).toBe(true);
    if (!validated.ok) return;

    expect(validated.manifest.box_id).toBe("box_tidebridge_v1");
    expect(validated.manifest.original_author_fp).toBe("hb_7469646562726964");
    expect(validated.manifest.lineage?.original_author_name).toBe("潮桥工坊");
    expect(validated.manifest.sketch_bundle_hashes).toEqual(skHashes);
    expect(validated.manifest.layout_bundle_hashes).toEqual(lyHashes);
    expect(validated.manifest.games.map((g) => g.id)).toEqual([
      "tide_beacon_race",
      "harbor_secret_cards",
    ]);

    // Static safety rejections matching Godot IsleTabletopSchema
    const badBlack = structuredClone(packed.manifest);
    (((badBlack.shared_kit as Record<string, unknown>).piece_templates as Array<Record<string, unknown>>)[0]!).color_hex =
      "#00" + "0000";
    expect(validateTabletopBoxManifest(badBlack)).toMatchObject({
      ok: false,
      error: "forbidden_pure_black",
    });

    const badWord = structuredClone(packed.manifest);
    badWord.summary = `赠送${String.fromCharCode(0x94c3, 0x94b1)}`;
    expect(validateTabletopBoxManifest(badWord)).toMatchObject({
      ok: false,
      error: "forbidden_word",
    });

    const badOp = structuredClone(packed.manifest);
    (((badOp.games as Array<Record<string, unknown>>)[0]!.rules as Array<Record<string, unknown>>)).push({
      id: "bad_op",
      event: "turn_start",
      cond: [],
      actions: [{ op: "exec_shell" }],
    });
    expect(validateTabletopBoxManifest(badOp)).toMatchObject({
      ok: false,
      error: "unknown_action_op",
    });

    const zeroDie = structuredClone(packed.manifest);
    for (const f of (((zeroDie.shared_kit as Record<string, unknown>).dice_templates as Array<Record<string, unknown>>)[0]!
      .faces as Array<Record<string, unknown>>)) {
      f.weight = 0.0;
    }
    expect(validateTabletopBoxManifest(zeroDie)).toMatchObject({
      ok: false,
      error: "invalid_dice_zero_weight",
    });
  });

  it("validates all 3 fixture boxes and replays all 7 golden parity cases with 100% Godot step-by-step alignment", async () => {
    expect(fixtureDoc.cases.length).toBeGreaterThanOrEqual(7);

    for (const [boxKey, rawBox] of Object.entries(fixtureDoc.boxes)) {
      const val = validateTabletopBoxManifest(rawBox);
      expect(val.ok, `fixture box ${boxKey} failed validation: ${!val.ok ? val.error : ""}`).toBe(true);
    }

    for (const testCase of fixtureDoc.cases) {
      const rawBox = structuredClone(fixtureDoc.boxes[testCase.box_ref]!);
      const origBoxCanonical = canonicalJson(rawBox);
      const validated = validateTabletopBoxManifest(rawBox);
      expect(validated.ok, `[${testCase.id}] manifest validation`).toBe(true);
      if (!validated.ok) continue;

      const manifest: TabletopBoxManifest = validated.manifest;
      const hostSeat = testCase.seats[0]!;
      const session = createTabletopSession({
        table_id: `parity_${testCase.id}`,
        host_fp: hostSeat.player_id,
        host_name: hostSeat.display_name,
        zone: "outdoors",
        source_kind: "pocket",
        furn_uid: "",
        box_version_hash: "a".repeat(64),
        manifest_hash: "b".repeat(64),
        sketch_bundle_hashes: manifest.sketch_bundle_hashes,
        layout_bundle_hashes: manifest.layout_bundle_hashes,
        manifest,
        game_id: testCase.game_id,
        play_mode: testCase.play_mode,
        now_ms: 1_766_700_000_000,
        seats: testCase.seats,
      });

      if (testCase.spectators) {
        for (const sp of testCase.spectators) {
          session.spectators.push({
            fp_id: sp.viewer_id,
            name: sp.display_name ?? sp.viewer_id,
          });
        }
      }

      const startRes = startTabletopSession(session, {
        rngSeed: testCase.rng_seed ?? 0,
        initialRev: 1,
        resetWorldToDefault: true,
        nowMs: 1_766_700_000_001,
      });
      expect(startRes.ok, `[${testCase.id}] start_session`).toBe(true);
      if (startRes.ok) {
        expect(startRes.state_rev).toBe(1);
      }

      for (let si = 0; si < testCase.steps.length; si++) {
        const step = testCase.steps[si]!;
        const stepTag = `${testCase.id}#${si}(${step.kind})`;

        if (step.kind === "inject_rng") {
          injectTabletopRngFloats(session, step.floats ?? []);
          continue;
        }

        if (step.kind === "bump_control_gen") {
          const br = bumpSeatControlGen(session, step.seat_id ?? "seat_0");
          expect(br.ok, `${stepTag} bump_control_gen ok`).toBe(true);
          if (br.ok && step.expect?.control_gen !== undefined) {
            expect(br.control_gen, `${stepTag} control_gen`).toBe(step.expect.control_gen);
          }
          continue;
        }

        if (step.kind === "recycle_cards") {
          let baseline = 0;
          for (let i = 1; i <= step.count!; i++) {
            const uid = session.seats[0]!.hand[0]!.card_uid;
            const play = applyTabletopAction(session, "seat_0", {
              op: "play_card", card_uid: uid, target_id: step.target_id,
            });
            expect(play, `Play ${i}`).toMatchObject({ ok: true });
            const draw = applyTabletopAction(session, "seat_0", { op: "draw_card" });
            expect(draw, `Draw ${i}`).toMatchObject({ ok: true });
            if (i !== 32 && i !== step.count) continue;
            const view = buildViewFor(session, null);
            const size = Buffer.byteLength(JSON.stringify(view));
            console.log(`LONG_GAME plays=${i} cards_on_table=${view.table_cards.length} bytes=${size}`);
            const cards = [
              ...session.seats.flatMap((s) => s.hand),
              ...Object.values(session.decks).flatMap((d) => [...d.draw_pile, ...d.discard_pile]),
              ...session.table_cards,
            ];
            expect(cards.map((c) => c.card_uid).sort()).toEqual(["c_1", "c_2", "c_3", "c_4", "c_5", "c_6"]);
            expect(view.table_cards.map((c) => c.card_uid)).toEqual([step.target_id]);
            expect(view.public_log).toHaveLength(64);
            expect(view.public_log.at(-2)?.data?.label).toBe("循环卡");
            if (i === 32) baseline = size;
            else expect(size).toBeLessThanOrEqual(baseline + 256);
          }
          expect(session.seats[0]!.hand.map((c) => c.card_uid)).toEqual(step.final_hand);
          const legacy = structuredClone(session);
          delete legacy.card_zones_version;
          legacy.public_log.at(-2)!.data!.card_uid = legacy.seats[0]!.hand[0]!.card_uid;
          legacy.table_cards.unshift(
            { ...legacy.seats[0]!.hand[0]!, revealed: true },
            { ...legacy.table_cards[0]!, revealed: false },
            { ...legacy.decks.d_cycle!.discard_pile[0]! },
          );
          restoreTabletopCardZones(legacy);
          expect(legacy).toEqual(session);
          continue;
        }

        if (step.kind === "check_views") {
          const v0 = buildViewFor(session, "seat_0");
          const v1 = buildViewFor(session, "seat_1");

          if (step.expect_dice_prob) {
            assertDiceProb(v0, step.expect_dice_prob, stepTag);
          }

          if (step.expect_hand_counts) {
            expect(v0.my_hand.length, `${stepTag} seat_0 hand count`).toBe(step.expect_hand_counts.seat_0);
            expect(v1.my_hand.length, `${stepTag} seat_1 hand count`).toBe(step.expect_hand_counts.seat_1);
          }

          if (step.expect_deck_counts) {
            for (const [dk, expectedCount] of Object.entries(step.expect_deck_counts)) {
              expect(v0.deck_counts[dk], `${stepTag} deck count ${dk}`).toBe(expectedCount);
              expect(v0.decks[dk]?.draw_count, `${stepTag} decks.${dk}.draw_count`).toBe(expectedCount);
            }
          }

          if (step.assert_isolation) {
            const h0Uids = v0.my_hand.map((c) => c.card_uid);
            const h1Uids = v1.my_hand.map((c) => c.card_uid);
            const v0Json = JSON.stringify(v0);
            const v1Json = JSON.stringify(v1);

            for (const u1 of h1Uids) {
              expect(v0Json, `${stepTag} seat_0 leaked seat_1 card ${u1}`).not.toContain(`"${u1}"`);
            }
            for (const u0 of h0Uids) {
              expect(v1Json, `${stepTag} seat_1 leaked seat_0 card ${u0}`).not.toContain(`"${u0}"`);
            }

            if (step.spectator_id) {
              const vs = buildViewFor(session, step.spectator_id);
              const vsJson = JSON.stringify(vs);
              expect(vs.viewer_role, `${stepTag} spectator role`).toBe("spectator");
              expect(vs.my_seat_id, `${stepTag} spectator my_seat_id`).toBeNull();
              expect(vs.my_seat_key, `${stepTag} spectator my_seat_key`).toBe("");
              expect(vs.my_hand, `${stepTag} spectator my_hand`).toEqual([]);
              expect(vs.private_notices, `${stepTag} spectator private_notices`).toEqual([]);
              expect(vs.legal_actions, `${stepTag} spectator legal_actions`).toEqual([]);
              for (const uAny of [...h0Uids, ...h1Uids]) {
                expect(vsJson, `${stepTag} spectator leaked card ${uAny}`).not.toContain(`"${uAny}"`);
              }
            }
          }
          continue;
        }

        // action or world_event
        const hashBefore = await getCanonicalStateHash(session);
        const res =
          step.kind === "action"
            ? applyTabletopAction(
                session,
                String(step.action?.seat_id ?? step.action?.player_id ?? ""),
                step.action as unknown as TabletopActionInput,
                { nowMs: 1_766_700_000_000 + si * 1000 },
              )
            : applyTabletopWorldEvent(
                session,
                step.event_type as TabletopWorldEvent,
                step.payload ?? {},
                { nowMs: 1_766_700_000_000 + si * 1000 },
              );

        const exp = step.expect ?? {};
        expect(res.ok, `${stepTag} ok (got ${JSON.stringify(res)})`).toBe(exp.ok ?? true);
        if (exp.error !== undefined) {
          expect(!res.ok ? res.error : "", `${stepTag} error`).toBe(exp.error);
        }
        if (exp.state_rev !== undefined) {
          expect(res.state_rev, `${stepTag} state_rev`).toBe(exp.state_rev);
          expect(res.rev, `${stepTag} rev`).toBe(exp.state_rev);
        }
        if (exp.replayed !== undefined && res.ok && "replayed" in res) {
          expect(res.replayed, `${stepTag} replayed`).toBe(exp.replayed);
        }
        if (exp.assert_state_unchanged) {
          const hashAfter = await getCanonicalStateHash(session);
          expect(hashAfter, `${stepTag} state must remain 100% unchanged on rollback/replay`).toBe(hashBefore);
        }

        const v0 = buildViewFor(session, "seat_0");
        const v1 = buildViewFor(session, "seat_1");

        // Verify legal_actions consistency (ended -> empty; zero-weight die -> roll_dice omitted;
        // high-tide blocked stop omitted from move_piece targets until repaired; non-turn seat restricted)
        if (v0.ended) {
          expect(v0.legal_actions, `${stepTag} ended legal_actions empty`).toEqual([]);
          expect(v1.legal_actions, `${stepTag} ended seat_1 legal_actions empty`).toEqual([]);
        } else {
          if (testCase.id === "zero_weight_dice_rejection" && si === 0) {
            expect(
              v0.legal_actions.some((la) => la.op === "roll_dice"),
              `${stepTag} zero-weight die omitted from legal_actions`,
            ).toBe(false);
          }
          if (testCase.id === "tide_beacon_race_rules_replay") {
            if (exp.stop_has_tag?.stop_id === "stop_16" && exp.stop_has_tag.tag === "high_tide_closed") {
              const moveHint = v0.legal_actions.find((la) => la.op === "move_piece");
              expect(moveHint?.targets ?? [], `${stepTag} blocked stop_16 omitted from legal_actions`).not.toContain(
                "stop_16",
              );
              // Non-turn seat_1 should NOT have move_piece or end_turn
              expect(v1.legal_actions.map((la) => la.op), `${stepTag} non-turn seat_1 legal_actions`).toEqual([
                "submit_answer",
              ]);
            }
            if (exp.stop_missing_tag?.stop_id === "stop_16" && exp.stop_missing_tag.tag === "high_tide_closed") {
              const moveHint = v0.legal_actions.find((la) => la.op === "move_piece");
              expect(moveHint?.targets ?? [], `${stepTag} repaired stop_16 restored to legal_actions`).toContain(
                "stop_16",
              );
            }
          }
        }

        if (exp.roll_face_id !== undefined) {
          expect(v0.last_roll?.face_id, `${stepTag} roll_face_id`).toBe(exp.roll_face_id);
        }
        if (exp.turn_seat !== undefined) {
          expect(v0.turn_seat, `${stepTag} turn_seat`).toBe(exp.turn_seat);
        }
        if (exp.ended !== undefined) {
          expect(v0.ended, `${stepTag} ended`).toBe(exp.ended);
        }
        if (exp.winner !== undefined) {
          expect(v0.winner, `${stepTag} winner`).toBe(exp.winner);
        }
        if (exp.scores) {
          for (const [sk, sv] of Object.entries(exp.scores)) {
            expect(v0.scores[sk], `${stepTag} score ${sk}`).toBe(sv);
          }
        }
        if (exp.vars) {
          for (const [vk, vv] of Object.entries(exp.vars)) {
            if (typeof vv === "number") {
              expect(v0.vars[vk], `${stepTag} var ${vk}`).toBeCloseTo(vv, 5);
            } else {
              expect(v0.vars[vk], `${stepTag} var ${vk}`).toBe(vv);
            }
          }
        }
        if (exp.piece_stop) {
          const piece = v0.pieces.find((p) => p.uid === exp.piece_stop!.piece_uid || p.id === exp.piece_stop!.piece_uid);
          expect(piece?.stop_id, `${stepTag} piece_stop`).toBe(exp.piece_stop.stop_id);
        }
        if (exp.stop_has_tag) {
          expect(
            viewStopHasTag(v0, exp.stop_has_tag.stop_id, exp.stop_has_tag.tag),
            `${stepTag} stop ${exp.stop_has_tag.stop_id} should have tag ${exp.stop_has_tag.tag}`,
          ).toBe(true);
        }
        if (exp.stop_missing_tag) {
          expect(
            viewStopHasTag(v0, exp.stop_missing_tag.stop_id, exp.stop_missing_tag.tag),
            `${stepTag} stop ${exp.stop_missing_tag.stop_id} should not have tag ${exp.stop_missing_tag.tag}`,
          ).toBe(false);
        }
        if (exp.dice_prob) {
          assertDiceProb(v0, exp.dice_prob, stepTag);
        }
      }

      // Original fixture box must never be mutated
      expect(canonicalJson(rawBox), `[${testCase.id}] original box untouched`).toBe(origBoxCanonical);
    }
  });

  it("uploads real packed Tidebridge manifest + sketch_bundle + layout_bundle via PUT /blob/:hash and plays both Harbor Secret Cards & Tide Beacon Race end-to-end in RoomDO", async () => {
    const packed = await packTabletopBoxToBundles(starterTidebridge);
    expect(packed.ok).toBe(true);
    if (!packed.ok) return;

    const roomId = "pub-1";
    let now = 1_766_700_000_000;
    const lobbyState = new FakeDurableObjectState();
    const lobby = new LobbyDO(lobbyState.asDurableObjectState(), {} as Env, { nowFn: () => now });
    const roomState = new FakeDurableObjectState();

    let lastClientWs: FakeWebSocket | null = null;
    let lastServerWs: FakeWebSocket | null = null;
    let activeRoom!: RoomDO;
    const env: Env = {
      LOBBY: createFakeNamespace(() => lobby),
      ROOM: createFakeNamespace(() => activeRoom),
      MAX_CONNS_PER_IP: "16",
      ALLOW_LOCAL_MULTI_CLIENT: "1",
    };

    activeRoom = new RoomDO(roomState.asDurableObjectState(), env, {
      nowFn: () => now,
      createWebSocketPair: () => {
        const [c, s] = createFakeWebSocketPair();
        lastClientWs = c;
        lastServerWs = s;
        return [c as unknown as WebSocket, s as unknown as WebSocket];
      },
      createUpgradeResponse: () => new Response("upgraded", { status: 200 }),
    });

    // 1. Upload packed manifest + ALL sketch_bundles + ALL layout_bundles via PUT /blob/:hash
    for (const [hash, canonicalText] of Object.entries(packed.blob_texts)) {
      const bytes = new TextEncoder().encode(canonicalText);
      expect(bytes.byteLength).toBeLessThanOrEqual(MAX_BLOB_BYTES);
      expect(await sha256Hex(bytes)).toBe(hash);
      const putRes = await handleBlobPut(
        hash,
        new Request(`https://harbor.test/blob/${hash}`, {
          method: "PUT",
          headers: {
            "Content-Type": "application/json",
            "CF-Connecting-IP": "127.0.0.1",
          },
          body: bytes,
        }),
        env,
      );
      expect(putRes.status, `PUT /blob/${hash}`).toBe(200);
    }

    const board = packed.manifest.board as Record<string, unknown>;
    const sketchHashes = board.sketch_bundle_hashes as string[];
    const layoutHashes = board.layout_bundle_hashes as string[];

    async function sendFrom(server: FakeWebSocket, payload: Record<string, unknown>) {
      await activeRoom.webSocketMessage(server as unknown as WebSocket, JSON.stringify(payload));
    }

    async function connectPeer(identity: TestIdentity, name: string, zone: "cafe" | "outdoors", cx: number, cz: number) {
      lastClientWs = null;
      lastServerWs = null;
      const res = await activeRoom.fetch(
        new Request(`https://harbor.test/ws/${roomId}`, {
          headers: {
            Upgrade: "websocket",
            "CF-Connecting-IP": "127.0.0.1",
            "x-harbor-room-id": roomId,
          },
        }),
      );
      expect(res.status).toBe(200);
      const client = lastClientWs!;
      const server = lastServerWs!;
      const hello = await buildHelloMessage(identity, roomId, { ts_ms: now, name, home: "潮桥湾", zone, cx, cz });
      await sendFrom(server, hello);
      await roomState.flushWaitUntil();
      const msgs = client.drainJson();
      expect(msgs.find((m) => m.t === "welcome")).toBeDefined();
      return { id: identity, client, server };
    }

    const [idA, idB, idC] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);
    const alice = await connectPeer(idA, "小满", "cafe", 0, 6);
    const bob = await connectPeer(idB, "阿麦", "cafe", 1, 6);
    const carol = await connectPeer(idC, "茶客", "cafe", 2, 6);

    // ------------------------------------------------------------------------
    // Round A: 《海湾暗牌局》(harbor_secret_cards) in RoomDO with 3-party audit
    // ------------------------------------------------------------------------
    await sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: packed.manifest_hash,
      manifest_hash: packed.manifest_hash,
      sketch_bundle_hashes: sketchHashes,
      layout_bundle_hashes: layoutHashes,
      game_id: "harbor_secret_cards",
      play_mode: "rules",
      source_kind: "pocket",
    });
    const openedSecret = alice.client.drainJson().find((m) => m.t === "table_opened");
    expect(openedSecret).toBeDefined();
    const secretTableId = (openedSecret!.table as Record<string, unknown>).table_id as string;
    bob.client.drainJson();
    carol.client.drainJson();

    await sendFrom(bob.server, { t: "table_join", table_id: secretTableId, role: "player" });
    await sendFrom(carol.server, { t: "table_join", table_id: secretTableId, role: "spectator" });
    alice.client.drainJson();
    bob.client.drainJson();
    carol.client.drainJson();

    await sendFrom(alice.server, { t: "table_start", table_id: secretTableId });
    const rawStartA = alice.client.drainRaw();
    const rawStartB = bob.client.drainRaw();
    const rawStartC = carol.client.drainRaw();

    const secretViewA = rawStartA
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_view")!.view as TabletopView;
    const secretViewB = rawStartB
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_view")!.view as TabletopView;
    const secretViewC = rawStartC
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_view")!.view as TabletopView;

    expect(secretViewA.my_hand).toHaveLength(3);
    expect(secretViewB.my_hand).toHaveLength(3);
    expect(secretViewC.my_hand).toEqual([]);
    expect(secretViewC.viewer_role).toBe("spectator");

    // 3-party wire zero-leakage verification
    const joinedB = rawStartB.join("\n");
    const joinedC = rawStartC.join("\n");
    const joinedA = rawStartA.join("\n");
    for (const cA of secretViewA.my_hand) {
      expect(joinedB).not.toContain(`"${cA.card_uid}"`);
      expect(joinedC).not.toContain(`"${cA.card_uid}"`);
    }
    for (const cB of secretViewB.my_hand) {
      expect(joinedA).not.toContain(`"${cB.card_uid}"`);
      expect(joinedC).not.toContain(`"${cB.card_uid}"`);
    }

    // Alice plays a card from her real hand (providing valid target_id based on target_kind!) and ends turn
    const cardToPlayA = secretViewA.my_hand[0]!;
    const targetForCardA =
      cardToPlayA.target_kind === "player"
        ? "seat_1"
        : cardToPlayA.target_kind === "piece"
          ? secretViewA.pieces[0]!.id
          : cardToPlayA.target_kind === "stop"
            ? secretViewA.stops[0]!.id
            : undefined;

    await sendFrom(alice.server, {
      t: "table_action",
      table_id: secretTableId,
      op: "play_card",
      card_uid: cardToPlayA.card_uid,
      ...(targetForCardA ? { target_id: targetForCardA } : {}),
      req_id: "tb_sec_a1",
      expected_rev: secretViewA.rev,
    });
    const playAckA = alice.client.drainJson();
    expect(playAckA.find((m) => m.t === "table_action_ack")).toMatchObject({ ok: true, replayed: false });
    const viewAfterPlayA = playAckA.find((m) => m.t === "table_view")!.view as TabletopView;
    expect(viewAfterPlayA.my_hand.length).toBe(2);
    expect(viewAfterPlayA.scores.seat_0).toBeGreaterThanOrEqual(1);
    bob.client.drainJson();
    carol.client.drainJson();

    if (!viewAfterPlayA.ended) {
      await sendFrom(alice.server, {
        t: "table_action",
        table_id: secretTableId,
        op: "end_turn",
        req_id: "tb_sec_a2",
        expected_rev: viewAfterPlayA.rev,
      });
      const endA = alice.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
      expect(endA.turn_seat).toBe("seat_1");
      bob.client.drainJson();
      carol.client.drainJson();

      // Bob draws 1 card & ends turn -> completes 1 full round back to Alice
      await sendFrom(bob.server, {
        t: "table_action",
        table_id: secretTableId,
        op: "draw_card",
        deck_id: "secret_deck",
        req_id: "tb_sec_b1",
        expected_rev: endA.rev,
      });
      const bobAfterDraw = bob.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
      alice.client.drainJson();
      carol.client.drainJson();

      await sendFrom(bob.server, {
        t: "table_action",
        table_id: secretTableId,
        op: "end_turn",
        req_id: "tb_sec_b2",
        expected_rev: bobAfterDraw.rev,
      });
      const afterRoundSecret = bob.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
      expect(afterRoundSecret.turn_seat).toBe("seat_0");
      expect(afterRoundSecret.turn_number).toBe(3);
    }

    // Close Secret Cards table cleanly
    await sendFrom(alice.server, { t: "table_leave", table_id: secretTableId });
    await sendFrom(bob.server, { t: "table_leave", table_id: secretTableId });
    alice.client.drainJson();
    bob.client.drainJson();
    carol.client.drainJson();

    // ------------------------------------------------------------------------
    // Round B: 《潮汐航标赛》(tide_beacon_race) in RoomDO using SAME uploaded blobs
    // ------------------------------------------------------------------------
    now += 1000;
    await sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: packed.manifest_hash,
      manifest_hash: packed.manifest_hash,
      sketch_bundle_hashes: sketchHashes,
      layout_bundle_hashes: layoutHashes,
      game_id: "tide_beacon_race",
      play_mode: "rules",
      source_kind: "pocket",
    });
    const openedRace = alice.client.drainJson().find((m) => m.t === "table_opened");
    expect(openedRace).toBeDefined();
    const raceTableId = (openedRace!.table as Record<string, unknown>).table_id as string;
    bob.client.drainJson();
    carol.client.drainJson();

    await sendFrom(bob.server, { t: "table_join", table_id: raceTableId, role: "player" });
    alice.client.drainJson();
    bob.client.drainJson();

    await sendFrom(alice.server, { t: "table_start", table_id: raceTableId });
    const raceStartA = alice.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    bob.client.drainJson();
    expect(raceStartA.pieces).toHaveLength(2);
    expect(raceStartA.pieces[0]?.uid).toBe("p_1");
    expect(raceStartA.pieces[1]?.uid).toBe("p_2");

    // Alice activates skill `glide` on p_1 -> tailwind weight jumps from 1.5/10 to 3.5/12 and score +1!
    const skill = raceStartA.legal_actions.find((a) => a.op === "use_skill" && a.skill_id === "glide");
    expect(skill).toMatchObject({ piece_uid: "p_1", skill_id: "glide" });
    await sendFrom(alice.server, {
      t: "table_action",
      table_id: raceTableId,
      op: "use_skill",
      piece_uid: skill!.piece_uid,
      skill_id: skill!.skill_id,
      req_id: "tb_race_a1",
      expected_rev: raceStartA.rev,
    });
    const afterGlideA = alice.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    bob.client.drainJson();
    expect(afterGlideA.scores.seat_0).toBe(1);
    expect(afterGlideA.dice.tide_weather_die?.total_weight).toBeCloseTo(12.0, 4);
    expect(afterGlideA.dice.tide_weather_die?.faces.find((f) => f.id === "tailwind")?.probability).toBeCloseTo(
      3.5 / 12.0,
      4,
    );

    // High-tide world event floods boardwalk -> moving p_1 to stop_16 rejected with terrain_blocked!
    await sendFrom(alice.server, {
      t: "table_world_evt",
      table_id: raceTableId,
      evt_type: "world_tide_changed",
      payload: { tide: "high" },
    });
    const afterTideA = alice.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    bob.client.drainJson();
    expect(afterTideA.vars.tide_state).toBe("high");
    expect(viewStopHasTag(afterTideA, "stop_16", "high_tide_closed")).toBe(true);

    await sendFrom(alice.server, {
      t: "table_action",
      table_id: raceTableId,
      op: "move_piece",
      piece_uid: "p_1",
      to_stop: "stop_16",
      req_id: "tb_race_blocked",
      expected_rev: afterTideA.rev,
    });
    expect(alice.client.drainJson()[0]).toMatchObject({
      t: "table_action_ack",
      ok: false,
      error: "terrain_blocked",
      state_rev: afterTideA.rev,
    });

    // Alice moves to safe adjacent stop_02, submits beacon code answer "灯塔守望" (+1), and ends turn
    await sendFrom(alice.server, {
      t: "table_action",
      table_id: raceTableId,
      op: "move_piece",
      piece_uid: "p_1",
      to_stop: "stop_02",
      req_id: "tb_race_a2",
      expected_rev: afterTideA.rev,
    });
    const afterMoveA = alice.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    expect(afterMoveA.pieces.find((p) => p.uid === "p_1")?.stop_id).toBe("stop_02");
    bob.client.drainJson();

    await sendFrom(alice.server, {
      t: "table_action",
      table_id: raceTableId,
      op: "submit_answer",
      text: "灯塔守望",
      req_id: "tb_race_a3",
      expected_rev: afterMoveA.rev,
    });
    const afterAnsA = alice.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    expect(afterAnsA.scores.seat_0).toBe(2);
    bob.client.drainJson();

    await sendFrom(alice.server, {
      t: "table_action",
      table_id: raceTableId,
      op: "end_turn",
      req_id: "tb_race_a4",
      expected_rev: afterAnsA.rev,
    });
    const afterEndA = alice.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    expect(afterEndA.turn_seat).toBe("seat_1");
    bob.client.drainJson();

    // Bob moves p_2 from stop_12 -> stop_11 & ends turn -> full round completes back to seat_0!
    await sendFrom(bob.server, {
      t: "table_action",
      table_id: raceTableId,
      op: "move_piece",
      piece_uid: "p_2",
      to_stop: "stop_11",
      req_id: "tb_race_b1",
      expected_rev: afterEndA.rev,
    });
    const afterMoveB = bob.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    expect(afterMoveB.pieces.find((p) => p.uid === "p_2")?.stop_id).toBe("stop_11");
    alice.client.drainJson();

    await sendFrom(bob.server, {
      t: "table_action",
      table_id: raceTableId,
      op: "end_turn",
      req_id: "tb_race_b2",
      expected_rev: afterMoveB.rev,
    });
    const afterRoundRace = bob.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    expect(afterRoundRace.turn_seat).toBe("seat_0");
    expect(afterRoundRace.turn_number).toBe(3);
  });
});
