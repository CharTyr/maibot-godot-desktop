import { describe, expect, it } from "vitest";
import { handleBlobPut } from "../../src/blobs";
import { sha256Hex } from "../../src/crypto";
import {
  sanitizeDropItemPayload,
  sanitizeDropMeta,
  sanitizeTabletopBoxRef,
} from "../../src/harbor_map_bounds";
import { LobbyDO } from "../../src/lobby_do";
import {
  type Env,
  MAX_TABLES_PER_HOST,
  MAX_TABLES_PER_ROOM,
  MAX_TABLE_BUNDLE_HASHES,
  MAX_TABLE_SPECTATORS,
} from "../../src/protocol";
import { RoomDO, type RoomDOOptions } from "../../src/room_do";
import {
  MAX_STEPS_PER_ACTION,
  SCHEMA_VERSION,
  type TabletopBoxManifest,
  type TabletopView,
  applyTabletopAction,
  applyTabletopWorldEvent,
  buildDerivedAttributionChain,
  buildPublicSummary,
  buildViewFor,
  canCopyTabletopBox,
  canRemixTabletopBox,
  computeEffectiveDiceDistribution,
  createTabletopRng,
  createTabletopSession,
  fisherYatesShuffle,
  sampleEffectiveDie,
  startTabletopSession,
  validateRemixAgainstParent,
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

const HASH_A = "a".repeat(64);
const HASH_B = "b".repeat(64);
const HASH_C = "c".repeat(64);
const AUTHOR_FP = "hb_1111222233334444";

function makeCliffAndCardsManifest(opts?: {
  sketchHashes?: string[];
  layoutHashes?: string[];
  license?: "play_only" | "allow_copy" | "allow_remix";
  extraRules?: Array<Record<string, unknown>>;
}): Record<string, unknown> {
  return {
    schema_version: SCHEMA_VERSION,
    box_id: "box_harbor_duo_v1",
    title: "海港双游礼盒",
    license: opts?.license ?? "allow_remix",
    original_author_fp: AUTHOR_FP,
    original_author_name: "麦麦工坊",
    appearance_bp_hash: HASH_A,
    sketch_bundle_hashes: opts?.sketchHashes ?? [],
    layout_bundle_hashes: opts?.layoutHashes ?? [],
    games: [
      {
        id: "cliff_race",
        title: "潮汐立体走格",
        min_players: 2,
        max_players: 4,
        default_play_mode: "rules",
        initial_phase: "main",
        initial_hand_size: 0,
        allow_submit_answer: true,
        stops: [
          { id: "s0", label: "南码头", x: 0, y: 0, z: 0, next: ["s1"], tags: ["start"] },
          { id: "s1", label: "石阶一", x: 1, y: 1, z: 0, next: ["s2"], tags: ["boost"] },
          { id: "s2", label: "木栈桥", x: 2, y: 2, z: 0, next: ["s3"], tags: ["bridge"] },
          { id: "s3", label: "灯塔顶", x: 3, y: 3, z: 0, next: [], tags: ["goal"] },
        ],
        piece_templates: [
          {
            id: "walker",
            label: "小帆船棋子",
            attrs: { ap: 2, morale: 1 },
            skills: [{ id: "dash", label: "乘风冲刺", cost_attr: "ap", cost_amount: 1 }],
            tags: ["pawn"],
          },
        ],
        card_templates: [
          { id: "c_wind", label: "顺风券", tags: ["wind"], text: "加分" },
        ],
        dice_templates: [
          {
            id: "d_tide",
            label: "潮汐骰",
            faces: [
              { id: "f1", label: "微浪 1", value: 1, weight: 2, tags: ["low"] },
              { id: "f2", label: "中浪 2", value: 2, weight: 3, tags: ["mid"] },
              { id: "f3", label: "大浪 3", value: 3, weight: 5, tags: ["high", "lucky"] },
            ],
          },
        ],
        initial_pieces: [
          { id: "p", template_id: "walker", owner_seat: "each_player", stop_id: "s0" },
        ],
        initial_decks: [
          { id: "main", cards: ["c_wind", "c_wind"], shuffle: false },
        ],
        initial_vars: {
          riddle_secret: "lighthouse",
          rain_bonus: 0,
          emote_cheers: 0,
          loop_counter: 0,
        },
        rules: [
          {
            id: "r_dice_advance",
            on: "dice_roll",
            filter: { die_id: "d_tide" },
            when: [{ op: "phase_is", phase: "main" }],
            do: [
              { op: "move_piece", piece: "actor_first_piece", steps: "last_dice_value" },
            ],
          },
          {
            id: "r_boost_stop",
            on: "stop_enter",
            when: [{ op: "stop_has_tag", stop: "event_to_stop", tag: "boost" }],
            do: [
              { op: "add_score", seat: "actor", delta: 2 },
              { op: "emit_private_notice", seat: "actor", code: "boost_secret", text: "秘密顺风奖励+2" },
            ],
          },
          {
            id: "r_skill_dash",
            on: "piece_skill",
            filter: { skill_id: "dash" },
            when: [{ op: "piece_attr_cmp", piece: "event_piece", attr: "ap", cmp: ">=", value: 0 }],
            do: [
              { op: "move_piece", piece: "event_piece", steps: 1 },
              { op: "add_piece_attr", piece: "event_piece", attr: "morale", delta: 1 },
            ],
          },
          {
            id: "r_riddle_answer",
            on: "table_answer_submitted",
            when: [{ op: "answer_equals", var: "riddle_secret", case_insensitive: true }],
            do: [
              { op: "add_score", seat: "actor", delta: 5 },
              { op: "emit_public_notice", code: "riddle_solved", text: "谜题答对！" },
            ],
          },
          {
            id: "r_rain_buff",
            on: "world_weather_changed",
            when: [{ op: "world_weather_is", weather: "rain" }],
            do: [
              { op: "set_var", var: "rain_bonus", value: 1 },
              { op: "set_dice_mod", mod_id: "rain_lucky", die_id: "d_tide", face_id: "f3", delta: 5 },
            ],
          },
          {
            id: "r_emote_cheer",
            on: "world_actor_emote",
            filter: { emote: "wave" },
            do: [
              { op: "add_var", var: "emote_cheers", delta: 1 },
            ],
          },
          {
            id: "r_goal_win",
            on: "stop_enter",
            when: [{ op: "stop_has_tag", stop: "event_to_stop", tag: "goal" }],
            do: [
              { op: "add_score", seat: "actor", delta: 10 },
              { op: "declare_winner", seat: "actor", reason: "reached_lighthouse" },
            ],
          },
          ...(opts?.extraRules ?? []),
        ],
      },
      {
        id: "secret_cards",
        title: "海港暗牌对决",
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
          { id: "secret_ace_gold", label: "SECRET_ACE_GOLD", tags: ["trump", "gold"], text: "底牌金A" },
          { id: "secret_storm_king", label: "SECRET_STORM_KING", tags: ["storm"], text: "底牌风暴K" },
          { id: "secret_pearl_queen", label: "SECRET_PEARL_QUEEN", tags: ["pearl"], text: "底牌珍珠Q" },
          { id: "secret_coral_jack", label: "SECRET_CORAL_JACK", tags: ["coral"], text: "底牌珊瑚J" },
          { id: "secret_shell_ten", label: "SECRET_SHELL_TEN", tags: ["shell"], text: "底牌贝壳10" },
          { id: "secret_kelp_nine", label: "SECRET_KELP_NINE", tags: ["kelp"], text: "底牌海带9" },
        ],
        dice_templates: [
          {
            id: "d_coin",
            label: "海贝币",
            faces: [
              { id: "heads", label: "正面", value: 1, weight: 1, tags: ["sun"] },
              { id: "tails", label: "反面", value: 0, weight: 1, tags: ["moon"] },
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
              { op: "emit_private_notice", seat: "actor", code: "trump_hit", text: "秘密王牌生效！" },
            ],
          },
        ],
      },
    ],
  };
}

function createRoomHarness(opts?: {
  roomId?: string;
  envOverrides?: Partial<Env>;
  roomOptions?: Partial<RoomDOOptions>;
}) {
  let now = 1_766_700_000_000;
  const roomId = opts?.roomId ?? "pub-1";

  const lobbyState = new FakeDurableObjectState();
  const lobby = new LobbyDO(lobbyState.asDurableObjectState(), (opts?.envOverrides ?? {}) as Env, {
    nowFn: () => now,
  });

  const roomState = new FakeDurableObjectState();
  let activeRoom!: RoomDO;
  const env: Env = {
    LOBBY: createFakeNamespace(() => lobby),
    ROOM: createFakeNamespace(() => activeRoom),
    MAX_CONNS_PER_IP: "16",
    ALLOW_LOCAL_MULTI_CLIENT: "1",
    ...opts?.envOverrides,
  };

  let lastClientWs: FakeWebSocket | null = null;
  let lastServerWs: FakeWebSocket | null = null;

  const makeRoom = (overrideOpts?: Partial<RoomDOOptions>) =>
    new RoomDO(roomState.asDurableObjectState(), env, {
      nowFn: () => now,
      createWebSocketPair: () => {
        const [c, s] = createFakeWebSocketPair();
        lastClientWs = c;
        lastServerWs = s;
        return [c as unknown as WebSocket, s as unknown as WebSocket];
      },
      createUpgradeResponse: () => new Response("upgraded", { status: 200 }),
      ...opts?.roomOptions,
      ...overrideOpts,
    });

  activeRoom = makeRoom();

  async function uploadBlobJson(obj: unknown): Promise<string> {
    const text = JSON.stringify(obj);
    const bytes = new TextEncoder().encode(text);
    const hash = await sha256Hex(bytes);
    const req = new Request(`https://harbor.test/blob/${hash}`, {
      method: "PUT",
      headers: {
        "Content-Type": "application/json",
        "CF-Connecting-IP": "127.0.0.1",
      },
      body: bytes,
    });
    const res = await handleBlobPut(hash, req, env);
    expect(res.status).toBe(200);
    return hash;
  }

  async function openSocket(ip = "127.0.0.1") {
    lastClientWs = null;
    lastServerWs = null;
    const req = new Request(`https://harbor.test/ws/${roomId}`, {
      headers: {
        Upgrade: "websocket",
        "CF-Connecting-IP": ip,
        "x-harbor-room-id": roomId,
      },
    });
    const res = await activeRoom.fetch(req);
    return { status: res.status, client: lastClientWs!, server: lastServerWs! };
  }

  async function sendFrom(server: FakeWebSocket, payload: Record<string, unknown>) {
    await activeRoom.webSocketMessage(server as unknown as WebSocket, JSON.stringify(payload));
  }

  async function connectPeer(
    identity: TestIdentity,
    peerOpts?: { name?: string; home?: string; zone?: string; cx?: number; cz?: number },
  ) {
    const { status, client, server } = await openSocket();
    expect(status).toBe(200);
    const hello = await buildHelloMessage(identity, roomId, {
      ts_ms: now,
      name: peerOpts?.name ?? "旅人",
      home: peerOpts?.home ?? "青草岛",
      zone: peerOpts?.zone,
      cx: peerOpts?.cx,
      cz: peerOpts?.cz,
    });
    await sendFrom(server, hello);
    await roomState.flushWaitUntil();
    const msgs = client.drainJson();
    const welcome = msgs.find((m) => m.t === "welcome")!;
    expect(welcome).toBeDefined();
    return { id: identity, client, server, welcome, initialMsgs: msgs };
  }

  return {
    get room() {
      return activeRoom;
    },
    env,
    roomState,
    lobby,
    uploadBlobJson,
    sendFrom,
    connectPeer,
    simulateHibernationWakeup() {
      activeRoom = makeRoom();
      return activeRoom;
    },
    advanceMs(ms: number) {
      now += ms;
    },
    getNow: () => now,
  };
}

describe("Tabletop Box Schema v1, Dice Weights, Dual-Mode Engine & Privacy Projection", () => {
  it("validates Schema v1 bounds, rejects bad licenses/zero-weight dice/oversized bundles, and tracks attribution chains", () => {
    const validRaw = makeCliffAndCardsManifest({
      sketchHashes: [HASH_A],
      layoutHashes: [HASH_B],
      license: "allow_remix",
    });
    const res = validateTabletopBoxManifest(validRaw);
    expect(res.ok).toBe(true);
    if (!res.ok) return;

    expect(canCopyTabletopBox(res.manifest)).toBe(true);
    expect(canRemixTabletopBox(res.manifest)).toBe(true);

    const copyOnly = validateTabletopBoxManifest(makeCliffAndCardsManifest({ license: "allow_copy" }));
    expect(copyOnly.ok).toBe(true);
    if (copyOnly.ok) {
      expect(canCopyTabletopBox(copyOnly.manifest)).toBe(true);
      expect(canRemixTabletopBox(copyOnly.manifest)).toBe(false);
    }

    const playOnly = validateTabletopBoxManifest(makeCliffAndCardsManifest({ license: "play_only" }));
    expect(playOnly.ok).toBe(true);
    if (playOnly.ok) {
      expect(canCopyTabletopBox(playOnly.manifest)).toBe(false);
      expect(canRemixTabletopBox(playOnly.manifest)).toBe(false);
    }

    const remixedChain = buildDerivedAttributionChain(
      res.manifest,
      "hb_aaaa1111bbbb2222",
      "二次创作师",
    );
    expect(remixedChain).toHaveLength(2);
    expect(remixedChain[0]?.author_fp).toBe(AUTHOR_FP);
    expect(remixedChain[1]?.author_fp).toBe("hb_aaaa1111bbbb2222");

    // Rejects wrong schema_version
    expect(validateTabletopBoxManifest({ ...validRaw, schema_version: 2 }).ok).toBe(false);

    // Rejects > 4 bundle hashes
    expect(
      validateTabletopBoxManifest({
        ...validRaw,
        sketch_bundle_hashes: [HASH_A, HASH_A, HASH_A, HASH_A, HASH_A],
      }).ok,
    ).toBe(false);

    // Rejects invalid license
    expect(validateTabletopBoxManifest({ ...validRaw, license: "public_domain" }).ok).toBe(false);

    // Rejects zero-weight die in schema
    const zeroWeightRaw = makeCliffAndCardsManifest();
    ((zeroWeightRaw.games as Array<Record<string, unknown>>)[0]!.dice_templates as Array<Record<string, unknown>>)[0]!.faces = [
      { id: "z1", label: "零面", value: 1, weight: 0 },
      { id: "z2", label: "零面2", value: 2, weight: 0 },
    ];
    const zeroRes = validateTabletopBoxManifest(zeroWeightRaw);
    expect(zeroRes.ok).toBe(false);
    if (!zeroRes.ok) {
      expect(zeroRes.error).toBe("invalid_dice_zero_weight");
    }

    // Rejects > 8 nested conditions inside `and`
    const deepCondRaw = makeCliffAndCardsManifest({
      extraRules: [
        {
          id: "r_too_many_conds",
          on: "turn_start",
          when: [
            {
              op: "and",
              conds: Array.from({ length: 8 }, () => ({ op: "phase_is", phase: "main" })),
            },
          ],
          do: [],
        },
      ],
    });
    expect(validateTabletopBoxManifest(deepCondRaw).ok).toBe(false);
  });

  it("computes effective dice weights, matches displayed odds with sampling CDF, rejects zero total weight, and runs deterministic Fisher-Yates", () => {
    const die = {
      id: "d_test",
      label: "测试骰",
      faces: [
        { id: "f1", label: "1", value: 1, weight: 2, tags: [] },
        { id: "f2", label: "2", value: 2, weight: 3, tags: [] },
        { id: "f3", label: "3", value: 3, weight: 5, tags: ["high"] },
      ],
    };

    // Modifier clamps f1 to max(0, 2 - 5) = 0, boosts f2 to 3 + 2 = 5 -> effective [0, 5, 5], total = 10, probs [0, 0.5, 0.5]
    const mods = [
      { mod_id: "m1", die_id: "d_test", face_id: "f1", delta: -5, remaining_turns: null },
      { mod_id: "m2", die_id: "d_test", face_id: "f2", delta: 2, remaining_turns: null },
    ];
    const dist = computeEffectiveDiceDistribution(die, mods);
    expect(dist.valid).toBe(true);
    expect(dist.total_weight).toBe(10);
    expect(dist.faces.map((f) => f.effective_weight)).toEqual([0, 5, 5]);
    expect(dist.faces.map((f) => f.prob)).toEqual([0, 0.5, 0.5]);

    // u = 0 never selects 0-weight f1 -> selects f2; u = 0.4999 -> f2; u = 0.5 -> f3; u = 0.999999999999 -> last positive f3
    const r0 = sampleEffectiveDie(die, mods, createTabletopRng([0.0]));
    const r1 = sampleEffectiveDie(die, mods, createTabletopRng([0.4999]));
    const r2 = sampleEffectiveDie(die, mods, createTabletopRng([0.5]));
    const r3 = sampleEffectiveDie(die, mods, createTabletopRng([0.999999999999]));
    expect(r0.ok && r0.face.id).toBe("f2");
    expect(r1.ok && r1.face.id).toBe("f2");
    expect(r2.ok && r2.face.id).toBe("f3");
    expect(r3.ok && r3.face.id).toBe("f3");

    // Modifiers reducing all faces to <= 0 -> invalid_dice_zero_weight!
    const zeroMods = [
      { mod_id: "z1", die_id: "d_test", face_id: "f1", delta: -10, remaining_turns: null },
      { mod_id: "z2", die_id: "d_test", face_id: "f2", delta: -10, remaining_turns: null },
      { mod_id: "z3", die_id: "d_test", face_id: "f3", delta: -10, remaining_turns: null },
    ];
    expect(computeEffectiveDiceDistribution(die, zeroMods).valid).toBe(false);
    expect(sampleEffectiveDie(die, zeroMods, createTabletopRng([0.2]))).toEqual({
      ok: false,
      error: "invalid_dice_zero_weight",
    });

    // Deterministic Fisher-Yates: [A, B, C, D] with u = [0.0, 0.5, 0.0]:
    // i=3: j=floor(0.0*4)=0 -> swap(3,0) -> [D, B, C, A]
    // i=2: j=floor(0.5*3)=1 -> swap(2,1) -> [D, C, B, A]
    // i=1: j=floor(0.0*2)=0 -> swap(1,0) -> [C, D, B, A]
    const shuffled = fisherYatesShuffle(["A", "B", "C", "D"], createTabletopRng([0.0, 0.5, 0.0]));
    expect(shuffled).toEqual(["C", "D", "B", "A"]);
  });

  it("runs Cliff Race in rules mode & free mode, enforces atomic 64-step rollback, idempotent req_id, expected_rev & control_gen", () => {
    const validated = validateTabletopBoxManifest(makeCliffAndCardsManifest());
    expect(validated.ok).toBe(true);
    const manifest = (validated as { ok: true; manifest: TabletopBoxManifest }).manifest;

    const fpA = "hb_aaaa000000000001";
    const fpB = "hb_bbbb000000000002";

    const session = createTabletopSession({
      table_id: "tbl_cliff_1",
      host_fp: fpA,
      host_name: "麦麦",
      zone: "outdoors",
      source_kind: "pocket",
      furn_uid: "",
      box_version_hash: HASH_A,
      manifest_hash: HASH_B,
      sketch_bundle_hashes: [],
      layout_bundle_hashes: [],
      manifest,
      game_id: "cliff_race",
      play_mode: "rules",
      now_ms: 1000,
    });

    // Cannot start 2-player rules game with 1 player
    expect(startTabletopSession(session, { nowMs: 1001 }).ok).toBe(false);

    // Seat B joins
    session.seats.push({
      seat_id: 1,
      fp_id: fpB,
      name: "阿树",
      connected: true,
      in_grace: false,
      score: 0,
      hand: [],
      private_notices: [],
      skip_next_turn: false,
      last_control_gen: 0,
    });

    const startRes = startTabletopSession(session, { nowMs: 1002 });
    expect(startRes.ok).toBe(true);
    expect(session.pieces).toHaveLength(2);

    // B cannot act on A's turn
    const wrongTurn = applyTabletopAction(session, fpB, {
      op: "roll_dice",
      die_id: "d_tide",
      req_id: "b_early",
      expected_rev: session.rev,
    });
    expect(wrongTurn).toMatchObject({ ok: false, error: "not_your_turn" });

    // Expected rev mismatch rejected without mutating state
    const badRev = applyTabletopAction(session, fpA, {
      op: "roll_dice",
      die_id: "d_tide",
      req_id: "bad_rev_req",
      expected_rev: session.rev + 99,
    });
    expect(badRev).toMatchObject({ ok: false, error: "rev_conflict" });

    // A rolls d_tide with u = 0.05 -> weight 2/10 = 0.2 -> face f1 (value=1) -> rule moves p_s0 s0 -> s1 (boost!) -> score +2 & private notice!
    const revBeforeRoll = session.rev;
    const rollRes = applyTabletopAction(
      session,
      fpA,
      {
        op: "roll_dice",
        die_id: "d_tide",
        req_id: "roll_1",
        expected_rev: revBeforeRoll,
        control_gen: 5,
      },
      { rngFloats: [0.05], nowMs: 1010 },
    );
    expect(rollRes).toMatchObject({ ok: true, rev: revBeforeRoll + 1 });
    expect(session.pieces.find((p) => p.id === "p_s0")?.stop_id).toBe("s1");
    expect(session.seats[0]?.score).toBe(2);

    // Verify private notice is ONLY visible to A, never to B or spectator!
    const viewA = buildViewFor(session, fpA);
    const viewB = buildViewFor(session, fpB);
    const viewObs = buildViewFor(session, null);
    expect(viewA.private_notices.some((n) => n.text.includes("秘密顺风奖励"))).toBe(true);
    expect(JSON.stringify(viewB)).not.toContain("秘密顺风奖励");
    expect(JSON.stringify(viewObs)).not.toContain("秘密顺风奖励");

    // Idempotent retry of roll_1 with OLD expected_rev succeeds without re-rolling or re-moving!
    const replayRes = applyTabletopAction(session, fpA, {
      op: "roll_dice",
      die_id: "d_tide",
      req_id: "roll_1",
      expected_rev: revBeforeRoll,
    });
    expect(replayRes).toMatchObject({ ok: true, idempotent_replay: true, rev: revBeforeRoll + 1 });
    expect(session.pieces.find((p) => p.id === "p_s0")?.stop_id).toBe("s1");

    // Stale control_gen (< 5) is rejected
    const staleGen = applyTabletopAction(session, fpA, {
      op: "end_turn",
      req_id: "stale_gen_1",
      expected_rev: session.rev,
      control_gen: 4,
    });
    expect(staleGen).toMatchObject({ ok: false, error: "preempted_by_player" });

    // Weather world event boosts f3 weight by +5 -> effective [2, 3, 10], total 15
    const weatherRes = applyTabletopWorldEvent(
      session,
      "world_weather_changed",
      { weather: "rain" },
      { nowMs: 1020 },
    );
    expect(weatherRes.ok && weatherRes.changed).toBe(true);
    expect(session.vars.rain_bonus).toBe(1);
    const updatedViewA = buildViewFor(session, fpA);
    expect(updatedViewA.dice_odds.d_tide?.total_weight).toBe(15);
    expect(updatedViewA.dice_odds.d_tide?.faces[2]?.prob).toBeCloseTo(10 / 15, 6);

    // Active riddle submission (`submit_answer`) awards +5 score (independent of earshot chat!)
    const ansRes = applyTabletopAction(session, fpB, {
      op: "submit_answer",
      answer: "Lighthouse",
      req_id: "ans_1",
      expected_rev: session.rev,
    });
    expect(ansRes.ok).toBe(true);
    expect(session.seats[1]?.score).toBe(5);

    // Use skill `dash` moves p_s0 s1 -> s2 (ap 2 -> 1, morale 1 -> 2), then dash again s2 -> s3 (goal!) -> winner declared!
    const dash1 = applyTabletopAction(session, fpA, {
      op: "use_skill",
      piece_id: "p_s0",
      skill_id: "dash",
      req_id: "dash_1",
      expected_rev: session.rev,
    });
    expect(dash1.ok).toBe(true);
    expect(session.pieces.find((p) => p.id === "p_s0")?.stop_id).toBe("s2");
    expect(session.pieces.find((p) => p.id === "p_s0")?.attrs.ap).toBe(1);

    const dash2 = applyTabletopAction(session, fpA, {
      op: "use_skill",
      piece_id: "p_s0",
      skill_id: "dash",
      req_id: "dash_2",
      expected_rev: session.rev,
    });
    expect(dash2.ok).toBe(true);
    expect(session.status).toBe("ended");
    expect(session.winner_seat_id).toBe(0);
    expect(session.winner_fp).toBe(fpA);
    expect(session.win_reason).toBe("reached_lighthouse");
    expect(session.seats[0]?.score).toBe(12);

    // Atomic 64-step budget rollback test: runaway self-triggering var_change loop!
    const runawayManifest = validateTabletopBoxManifest(
      makeCliffAndCardsManifest({
        extraRules: [
          {
            id: "r_trigger_loop",
            on: "piece_move",
            do: [
              { op: "add_score", seat: "actor", delta: 99 },
              { op: "add_var", var: "loop_counter", delta: 1 },
            ],
          },
          {
            id: "r_infinite_cascade",
            on: "var_change",
            filter: { var: "loop_counter" },
            do: [{ op: "add_var", var: "loop_counter", delta: 1 }],
          },
        ],
      }),
    );
    expect(runawayManifest.ok).toBe(true);
    const runawaySession = createTabletopSession({
      table_id: "tbl_budget",
      host_fp: fpA,
      host_name: "麦麦",
      zone: "outdoors",
      source_kind: "pocket",
      furn_uid: "",
      box_version_hash: HASH_A,
      manifest_hash: HASH_B,
      sketch_bundle_hashes: [],
      layout_bundle_hashes: [],
      manifest: (runawayManifest as { ok: true; manifest: TabletopBoxManifest }).manifest,
      game_id: "cliff_race",
      play_mode: "rules",
      now_ms: 2000,
    });
    runawaySession.seats.push({
      seat_id: 1,
      fp_id: fpB,
      name: "阿树",
      connected: true,
      in_grace: false,
      score: 0,
      hand: [],
      private_notices: [],
      skip_next_turn: false,
      last_control_gen: 0,
    });
    expect(startTabletopSession(runawaySession, { nowMs: 2001 }).ok).toBe(true);
    const snapBeforeOverflow = JSON.stringify(runawaySession);

    const overflowRes = applyTabletopAction(runawaySession, fpA, {
      op: "move_piece",
      piece_id: "p_s0",
      to_stop_id: "s1",
      req_id: "overflow_1",
      expected_rev: runawaySession.rev,
    });
    expect(overflowRes).toMatchObject({ ok: false, error: "rule_budget_exceeded" });
    expect(MAX_STEPS_PER_ACTION).toBe(64);
    // 100% atomic rollback: piece, score, vars, rev, public_log untouched!
    expect(JSON.stringify(runawaySession)).toBe(snapBeforeOverflow);

    // Free mode test: all 14 free_* ops work without turn lock or rules cascade
    const freeSession = createTabletopSession({
      table_id: "tbl_free",
      host_fp: fpA,
      host_name: "麦麦",
      zone: "cafe",
      source_kind: "pocket",
      furn_uid: "",
      box_version_hash: HASH_A,
      manifest_hash: HASH_B,
      sketch_bundle_hashes: [],
      layout_bundle_hashes: [],
      manifest,
      game_id: "cliff_race",
      play_mode: "free",
      now_ms: 3000,
    });
    expect(startTabletopSession(freeSession, { nowMs: 3001 }).ok).toBe(true);
    const freeSteps: Array<Record<string, unknown>> = [
      { op: "free_spawn_piece", template_id: "walker", stop_id: "s0" },
      { op: "free_move_piece", piece_id: "p_s0", to_stop_id: "s3" },
      { op: "free_set_piece_attr", piece_id: "p_s0", attr: "ap", value: 9 },
      { op: "free_toggle_stop_tag", stop_id: "s0", tag: "custom_mark" },
      { op: "free_add_score", delta: 7 },
      { op: "free_set_var", var: "sandbox_note", value: "cozy" },
      { op: "free_shuffle_deck", deck_id: "main" },
      { op: "free_draw_card", deck_id: "main", count: 2 },
      { op: "free_roll_dice", die_id: "d_tide" },
      { op: "free_next_turn" },
    ];
    for (let i = 0; i < freeSteps.length; i++) {
      const r = applyTabletopAction(freeSession, fpA, {
        ...(freeSteps[i] as { op: string }),
        req_id: `free_${i}`,
        expected_rev: freeSession.rev,
      });
      expect(r.ok, `free op ${freeSteps[i]?.op}`).toBe(true);
    }
    // Free play face-down, reveal, discard, remove piece
    const drawnCards = buildViewFor(freeSession, fpA).my_hand;
    expect(drawnCards).toHaveLength(2);
    expect(
      applyTabletopAction(freeSession, fpA, {
        op: "free_play_card",
        card_uid: drawnCards[0]!.card_uid,
        reveal: false,
        req_id: "free_play_hidden",
        expected_rev: freeSession.rev,
      }).ok,
    ).toBe(true);
    expect(
      applyTabletopAction(freeSession, fpA, {
        op: "free_reveal_card",
        card_uid: drawnCards[0]!.card_uid,
        req_id: "free_reveal",
        expected_rev: freeSession.rev,
      }).ok,
    ).toBe(true);
    expect(
      applyTabletopAction(freeSession, fpA, {
        op: "free_discard_card",
        card_uid: drawnCards[1]!.card_uid,
        req_id: "free_discard",
        expected_rev: freeSession.rev,
      }).ok,
    ).toBe(true);
    expect(
      applyTabletopAction(freeSession, fpA, {
        op: "free_remove_piece",
        piece_id: "p_s0",
        req_id: "free_remove",
        expected_rev: freeSession.rev,
      }).ok,
    ).toBe(true);
    // Free mode never triggers rules auto-winner even though p_s0 moved to s3 (goal)
    expect(freeSession.status).toBe("playing");
  });

  it("enforces zero private hand / deck order leakage across Player A, Player B, and Spectator C in Secret Cards", () => {
    const validated = validateTabletopBoxManifest(makeCliffAndCardsManifest());
    expect(validated.ok).toBe(true);
    const manifest = (validated as { ok: true; manifest: TabletopBoxManifest }).manifest;

    const fpA = "hb_aaaa000000000011";
    const fpB = "hb_bbbb000000000022";
    const fpC = "hb_cccc000000000033";

    const session = createTabletopSession({
      table_id: "tbl_cards_1",
      host_fp: fpA,
      host_name: "麦麦",
      zone: "cafe",
      source_kind: "pocket",
      furn_uid: "",
      box_version_hash: HASH_A,
      manifest_hash: HASH_B,
      sketch_bundle_hashes: [],
      layout_bundle_hashes: [],
      manifest,
      game_id: "secret_cards",
      play_mode: "rules",
      now_ms: 4000,
    });
    session.seats.push({
      seat_id: 1,
      fp_id: fpB,
      name: "阿树",
      connected: true,
      in_grace: false,
      score: 0,
      hand: [],
      private_notices: [],
      skip_next_turn: false,
      last_control_gen: 0,
    });
    session.spectators.push({ fp_id: fpC, name: "小风" });

    // Deterministic shuffle so every card's location is known in test
    const startRes = startTabletopSession(session, {
      rngFloats: [0.1, 0.2, 0.3, 0.4, 0.5],
      nowMs: 4001,
    });
    expect(startRes.ok).toBe(true);

    const viewA = buildViewFor(session, fpA);
    const viewB = buildViewFor(session, fpB);
    const viewC = buildViewFor(session, fpC);
    const summary = buildPublicSummary(session);

    expect(viewA.my_seat_id).toBe(0);
    expect(viewA.my_hand).toHaveLength(2);
    expect(viewB.my_seat_id).toBe(1);
    expect(viewB.my_hand).toHaveLength(2);
    expect(viewC.viewer_role).toBe("spectator");
    expect(viewC.my_seat_id).toBeNull();
    expect(viewC.my_hand).toEqual([]);
    expect(viewC.legal_actions).toEqual([]);

    const rawA = JSON.stringify(viewA);
    const rawB = JSON.stringify(viewB);
    const rawC = JSON.stringify(viewC);
    const rawSummary = JSON.stringify(summary);

    // Neither B nor C nor public summary contains ANY of A's secret card labels/uids/templates
    for (const cardA of viewA.my_hand) {
      expect(rawB).not.toContain(cardA.card_uid);
      expect(rawB).not.toContain(cardA.label);
      expect(rawB).not.toContain(cardA.template_id);
      expect(rawC).not.toContain(cardA.card_uid);
      expect(rawC).not.toContain(cardA.label);
      expect(rawSummary).not.toContain(cardA.card_uid);
      expect(rawSummary).not.toContain(cardA.label);
    }

    // Neither A nor C contains ANY of B's secret card labels/uids/templates
    for (const cardB of viewB.my_hand) {
      expect(rawA).not.toContain(cardB.card_uid);
      expect(rawA).not.toContain(cardB.label);
      expect(rawA).not.toContain(cardB.template_id);
      expect(rawC).not.toContain(cardB.card_uid);
      expect(rawC).not.toContain(cardB.label);
    }

    // Remaining deck order is NEVER exposed to anyone (only draw_count = 2)
    expect(viewA.decks.main?.draw_count).toBe(2);
    for (const deckCard of session.decks.main!.draw_pile) {
      expect(rawA).not.toContain(deckCard.card_uid);
      expect(rawA).not.toContain(deckCard.template_id);
      expect(rawB).not.toContain(deckCard.card_uid);
      expect(rawC).not.toContain(deckCard.card_uid);
    }

    // A playing B's card_uid fails with identical "card_not_in_hand" error (zero oracle)
    const stealAttempt = applyTabletopAction(session, fpA, {
      op: "play_card",
      card_uid: viewB.my_hand[0]!.card_uid,
      req_id: "steal_1",
      expected_rev: session.rev,
    });
    const bogusAttempt = applyTabletopAction(session, fpA, {
      op: "play_card",
      card_uid: "c_nonexistent",
      req_id: "bogus_1",
      expected_rev: session.rev,
    });
    expect(stealAttempt).toEqual(bogusAttempt);
    expect(stealAttempt).toMatchObject({ ok: false, error: "card_not_in_hand" });

    // A plays a card face-down -> B and C still cannot see its template/label!
    const hiddenCard = viewA.my_hand[0]!;
    const playHidden = applyTabletopAction(session, fpA, {
      op: "play_card",
      card_uid: hiddenCard.card_uid,
      reveal: false,
      req_id: "play_hidden_1",
      expected_rev: session.rev,
    });
    expect(playHidden.ok).toBe(true);

    const viewAAfter = buildViewFor(session, fpA);
    const viewBAfter = buildViewFor(session, fpB);
    const viewCAfter = buildViewFor(session, fpC);
    // Owner still knows what their own face-down card is (with revealed: false)
    expect(viewAAfter.table_cards[0]).toMatchObject({
      card_uid: hiddenCard.card_uid,
      template_id: hiddenCard.template_id,
      revealed: false,
    });
    // Opponent & spectator ONLY see card_uid + revealed: false (zero template/label!)
    expect(viewBAfter.table_cards[0]).toEqual({
      card_uid: hiddenCard.card_uid,
      owner_seat_id: 0,
      revealed: false,
      stop_id: "",
    });
    expect(viewCAfter.table_cards[0]).toEqual({
      card_uid: hiddenCard.card_uid,
      owner_seat_id: 0,
      revealed: false,
      stop_id: "",
    });
    expect(JSON.stringify(viewBAfter)).not.toContain(hiddenCard.label);
    expect(JSON.stringify(viewCAfter)).not.toContain(hiddenCard.label);
  });
});

describe("RoomDO Tabletop Integration: Blobs, Cafe Pocket Isolation, 3-Peer Wire Audit, 50s Grace, Host Transfer & Gift Whitelist", () => {
  it("blocks table_open when manifest or sketch/layout bundles are missing, and opens cleanly once uploaded to /blob/:hash", async () => {
    const h = createRoomHarness();
    const idA = await generateTestIdentity();
    const alice = await h.connectPeer(idA, { name: "麦麦", zone: "outdoors", cx: 40, cz: 45 });
    alice.client.drainJson();

    const sketchBundle = { schema_version: 1, sketches: [{ id: "sk_pawn", voxels: [] }] };
    const layoutBundle = { schema_version: 1, instances: [{ id: "i1", sketch_id: "sk_pawn", x: 0, y: 0, z: 0 }] };
    const sketchHash = await sha256Hex(new TextEncoder().encode(JSON.stringify(sketchBundle)));
    const layoutHash = await sha256Hex(new TextEncoder().encode(JSON.stringify(layoutBundle)));

    const manifestObj = makeCliffAndCardsManifest({
      sketchHashes: [sketchHash],
      layoutHashes: [layoutHash],
    });
    const manifestHashOnly = await sha256Hex(new TextEncoder().encode(JSON.stringify(manifestObj)));

    // 1. Manifest not uploaded yet -> rejected with manifest_not_found
    await h.sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: HASH_C,
      manifest_hash: manifestHashOnly,
      sketch_bundle_hashes: [sketchHash],
      layout_bundle_hashes: [layoutHash],
      game_id: "cliff_race",
      play_mode: "rules",
    });
    expect(alice.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "manifest_not_found",
    });

    // 2. Upload manifest ONLY (sketch & layout bundles still missing!) -> rejected with bundle_not_found!
    const uploadedManifestHash = await h.uploadBlobJson(manifestObj);
    expect(uploadedManifestHash).toBe(manifestHashOnly);

    await h.sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: HASH_C,
      manifest_hash: uploadedManifestHash,
      sketch_bundle_hashes: [sketchHash],
      layout_bundle_hashes: [layoutHash],
      game_id: "cliff_race",
      play_mode: "rules",
    });
    expect(alice.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "bundle_not_found",
      hash: sketchHash,
    });

    // 3. Upload sketch bundle only (layout bundle still missing!) -> rejected with bundle_not_found for layoutHash!
    await h.uploadBlobJson(sketchBundle);
    await h.sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: HASH_C,
      manifest_hash: uploadedManifestHash,
      sketch_bundle_hashes: [sketchHash],
      layout_bundle_hashes: [layoutHash],
      game_id: "cliff_race",
      play_mode: "rules",
    });
    expect(alice.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "bundle_not_found",
      hash: layoutHash,
    });

    // 4. Upload layout bundle -> table_open succeeds!
    await h.uploadBlobJson(layoutBundle);
    await h.sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: HASH_C,
      manifest_hash: uploadedManifestHash,
      sketch_bundle_hashes: [sketchHash],
      layout_bundle_hashes: [layoutHash],
      game_id: "cliff_race",
      play_mode: "rules",
    });
    const msgs = alice.client.drainJson();
    expect(msgs.find((m) => m.t === "table_opened")).toBeDefined();
    expect(msgs.find((m) => m.t === "table_view")).toBeDefined();

    // Host cap = 1 prevents opening a second table simultaneously
    expect(MAX_TABLES_PER_HOST).toBe(1);
    expect(MAX_TABLES_PER_ROOM).toBe(8);
    expect(MAX_TABLE_SPECTATORS).toBe(16);
    await h.sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: HASH_C,
      manifest_hash: uploadedManifestHash,
      game_id: "secret_cards",
      play_mode: "free",
    });
    expect(alice.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "host_table_limit_reached",
    });
  });

  it("supports Cafe zone pocket table_open with strict outdoor/cafe zone isolation, and keeps furniture tables independent of stowing", async () => {
    const h = createRoomHarness();
    const [idCafeA, idCafeB, idOutC] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    const manifestHash = await h.uploadBlobJson(makeCliffAndCardsManifest());

    const cafeAlice = await h.connectPeer(idCafeA, { name: "麦麦", zone: "cafe", cx: 0, cz: 8 });
    const cafeBob = await h.connectPeer(idCafeB, { name: "阿树", zone: "cafe", cx: 1, cz: 8 });
    const outdoorCarol = await h.connectPeer(idOutC, { name: "小风", zone: "outdoors", cx: 56, cz: 62 });
    cafeAlice.client.drainJson();
    cafeBob.client.drainJson();
    outdoorCarol.client.drainJson();

    // Indoor cafe rejects source_kind: "furniture"
    await h.sendFrom(cafeAlice.server, {
      t: "table_open",
      box_version_hash: HASH_A,
      manifest_hash: manifestHash,
      game_id: "cliff_race",
      play_mode: "rules",
      source_kind: "furniture",
      furn_uid: "f_fake",
    });
    expect(cafeAlice.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "indoor_no_furniture_table",
    });

    // Indoor cafe ALLOWS pocket table_open (no furniture needed!)
    await h.sendFrom(cafeAlice.server, {
      t: "table_open",
      box_version_hash: HASH_A,
      manifest_hash: manifestHash,
      game_id: "cliff_race",
      play_mode: "rules",
      source_kind: "pocket",
    });

    const aliceMsgs = cafeAlice.client.drainJson();
    const bobMsgs = cafeBob.client.drainJson();
    const carolMsgs = outdoorCarol.client.drainJson();

    const opened = aliceMsgs.find((m) => m.t === "table_opened")!;
    const tableId = (opened.table as Record<string, unknown>).table_id as string;
    expect((opened.table as Record<string, unknown>).zone).toBe("cafe");
    expect((opened.table as Record<string, unknown>).source_kind).toBe("pocket");
    // Same-zone Bob sees table_opened; outdoor Carol sees NOTHING!
    expect(bobMsgs.find((m) => m.t === "table_opened")).toBeDefined();
    expect(carolMsgs).toEqual([]);

    // Cross-zone invite & join rejected!
    await h.sendFrom(cafeAlice.server, { t: "table_invite", table_id: tableId, target_fp: idOutC.fp_id });
    expect(cafeAlice.client.drainJson()[0]).toMatchObject({ t: "error", code: "target_not_in_zone" });

    await h.sendFrom(outdoorCarol.server, { t: "table_join", table_id: tableId, role: "player" });
    expect(outdoorCarol.client.drainJson()[0]).toMatchObject({ t: "error", code: "wrong_zone" });

    // Same-zone invite succeeds!
    await h.sendFrom(cafeAlice.server, { t: "table_invite", table_id: tableId, target_fp: idCafeB.fp_id });
    expect(cafeAlice.client.drainJson()[0]).toMatchObject({ t: "table_invite_ack", target_fp: idCafeB.fp_id });
    expect(cafeBob.client.drainJson()[0]).toMatchObject({ t: "table_invited", table_id: tableId });
    expect(outdoorCarol.client.drainJson()).toEqual([]);

    // Outdoor table opened on placed furniture survives furniture stow (Advisor Red Line #7)
    await h.sendFrom(outdoorCarol.server, {
      t: "furn_place",
      item_id: "camp_table",
      fp_w: 1,
      fp_d: 1,
      gx: 30,
      gz: 50,
      rot: 0,
    });
    const furnPlaced = outdoorCarol.client.drainJson().find((m) => m.t === "furn_placed")!;
    const furnUid = (furnPlaced.furn as Record<string, unknown>).uid as string;

    await h.sendFrom(outdoorCarol.server, {
      t: "table_open",
      box_version_hash: HASH_A,
      manifest_hash: manifestHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "furniture",
      furn_uid: furnUid,
    });
    const outOpened = outdoorCarol.client.drainJson().find((m) => m.t === "table_opened")!;
    const outTableId = (outOpened.table as Record<string, unknown>).table_id as string;
    // Cafe peers see ZERO outdoor table broadcasts (drain prior room-wide furn_placed separately)
    const cafeAliceFrames = cafeAlice.client.drainJson();
    expect(cafeAliceFrames.some((m) => String(m.t).startsWith("table_"))).toBe(false);

    // Stowing the furniture does NOT close the tabletop session!
    await h.sendFrom(outdoorCarol.server, { t: "furn_stow", uid: furnUid });
    const afterStow = outdoorCarol.client.drainJson();
    expect(afterStow.some((m) => m.t === "furn_stowed")).toBe(true);
    expect(afterStow.some((m) => m.t === "table_closed")).toBe(false);

    await h.sendFrom(outdoorCarol.server, { t: "table_sync", table_id: outTableId });
    const syncMsgs = outdoorCarol.client.drainJson();
    expect(syncMsgs.find((m) => m.t === "table_view")).toBeDefined();
  });

  it("audits 3-peer WS wire frames (A + B + Spectator C) for zero private card leakage, enforces chat isolation, 50s grace reconnect across hibernation & host transfer", async () => {
    const h = createRoomHarness();
    const [idA, idB, idC] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    const manifestHash = await h.uploadBlobJson(makeCliffAndCardsManifest());

    const alice = await h.connectPeer(idA, { name: "麦麦", zone: "cafe", cx: 0, cz: 6 });
    const bob = await h.connectPeer(idB, { name: "阿树", zone: "cafe", cx: 1, cz: 6 });
    const carol = await h.connectPeer(idC, { name: "小风", zone: "cafe", cx: 2, cz: 6 });
    alice.client.drainJson();
    bob.client.drainJson();
    carol.client.drainJson();

    // Open Secret Cards table, Bob joins as player, Carol joins as spectator
    await h.sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: HASH_A,
      manifest_hash: manifestHash,
      game_id: "secret_cards",
      play_mode: "rules",
      source_kind: "pocket",
    });
    const tableId = (
      alice.client.drainJson().find((m) => m.t === "table_opened")!.table as Record<string, unknown>
    ).table_id as string;
    bob.client.drainJson();
    carol.client.drainJson();

    await h.sendFrom(bob.server, { t: "table_join", table_id: tableId, role: "player" });
    await h.sendFrom(carol.server, { t: "table_join", table_id: tableId, role: "spectator" });
    alice.client.drainJson();
    bob.client.drainJson();
    carol.client.drainJson();

    // Non-host Bob cannot start
    await h.sendFrom(bob.server, { t: "table_start", table_id: tableId });
    expect(bob.client.drainJson()[0]).toMatchObject({ t: "error", code: "not_table_host" });

    // Host Alice starts -> capture ALL raw WS frames sent to A, B, and C!
    await h.sendFrom(alice.server, { t: "table_start", table_id: tableId });
    const startRawA = alice.client.drainRaw();
    const startRawB = bob.client.drainRaw();
    const startRawC = carol.client.drainRaw();

    const viewA = startRawA
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_view")!.view as TabletopView;
    const viewB = startRawB
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_view")!.view as TabletopView;
    const viewC = startRawC
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_view")!.view as TabletopView;

    expect(viewA.my_hand).toHaveLength(2);
    expect(viewB.my_hand).toHaveLength(2);
    expect(viewC.my_hand).toEqual([]);
    expect(viewC.viewer_role).toBe("spectator");

    const joinedRawA = startRawA.join("\n");
    const joinedRawB = startRawB.join("\n");
    const joinedRawC = startRawC.join("\n");

    // Wire audit: ZERO leakage of A's hand in B/C frames, ZERO leakage of B's hand in A/C frames!
    for (const cA of viewA.my_hand) {
      expect(joinedRawB).not.toContain(cA.card_uid);
      expect(joinedRawB).not.toContain(cA.label);
      expect(joinedRawB).not.toContain(cA.template_id);
      expect(joinedRawC).not.toContain(cA.card_uid);
      expect(joinedRawC).not.toContain(cA.label);
    }
    for (const cB of viewB.my_hand) {
      expect(joinedRawA).not.toContain(cB.card_uid);
      expect(joinedRawA).not.toContain(cB.label);
      expect(joinedRawA).not.toContain(cB.template_id);
      expect(joinedRawC).not.toContain(cB.card_uid);
      expect(joinedRawC).not.toContain(cB.label);
    }

    // Spectator C cannot act
    await h.sendFrom(carol.server, {
      t: "table_action",
      table_id: tableId,
      op: "draw_card",
      req_id: "spec_act",
      expected_rev: viewC.rev,
    });
    expect(carol.client.drainJson()[0]).toMatchObject({
      t: "table_action_ack",
      ok: false,
      error: "spectator_cannot_act",
    });

    // Alice draws 1 card -> B and C STILL see ZERO new card secret in raw frames!
    const revBeforeDraw = viewA.rev;
    await h.sendFrom(alice.server, {
      t: "table_action",
      table_id: tableId,
      op: "draw_card",
      req_id: "alice_draw_1",
      expected_rev: revBeforeDraw,
    });
    const drawRawA = alice.client.drainRaw();
    const drawRawB = bob.client.drainRaw();
    const drawRawC = carol.client.drainRaw();

    const drawAck = drawRawA
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_action_ack");
    expect(drawAck).toMatchObject({ ok: true, req_id: "alice_draw_1", idempotent_replay: false });

    const viewAAfterDraw = drawRawA
      .map((s) => JSON.parse(s) as Record<string, unknown>)
      .find((m) => m.t === "table_view")!.view as TabletopView;
    expect(viewAAfterDraw.my_hand).toHaveLength(3);
    const newlyDrawn = viewAAfterDraw.my_hand[2]!;
    expect(drawRawB.join("\n")).not.toContain(newlyDrawn.card_uid);
    expect(drawRawB.join("\n")).not.toContain(newlyDrawn.label);
    expect(drawRawC.join("\n")).not.toContain(newlyDrawn.card_uid);
    expect(drawRawC.join("\n")).not.toContain(newlyDrawn.label);

    // Reject non-whitelisted world events (e.g. chat/say injection)
    await h.sendFrom(alice.server, {
      t: "table_world_evt",
      table_id: tableId,
      evt_type: "world_chat_say",
      payload: { text: "secret chat" },
    });
    expect(alice.client.drainJson()[0]).toMatchObject({ t: "error", code: "invalid_world_event" });

    // Unexpected disconnect of Alice -> 50s grace + DO Hibernation wakeup -> reconnect restores exact seat, hand & idempotency!
    alice.server.close(1006, "net_drop");
    await h.room.webSocketClose(alice.server as unknown as WebSocket, 1006, "net_drop", false);
    await h.roomState.flushWaitUntil();

    // Simulate DO Hibernation eviction & cold restart over SQLite!
    h.simulateHibernationWakeup();
    h.advanceMs(25_000);
    bob.client.drainJson();
    carol.client.drainJson();

    const aliceReconnected = await h.connectPeer(idA, { name: "麦麦" });
    expect(aliceReconnected.welcome.resumed).toBe(true);
    expect((aliceReconnected.welcome.tables as Array<Record<string, unknown>>)).toHaveLength(1);
    const restoredView = aliceReconnected.initialMsgs.find((m) => m.t === "table_view")!
      .view as TabletopView;
    expect(restoredView.my_seat_id).toBe(0);
    expect(restoredView.my_hand.map((c) => c.card_uid)).toEqual(
      viewAAfterDraw.my_hand.map((c) => c.card_uid),
    );
    expect(restoredView.rev).toBe(viewAAfterDraw.rev);

    // Replaying pre-disconnect req_id ("alice_draw_1") is still idempotent after hibernation!
    await h.sendFrom(aliceReconnected.server, {
      t: "table_action",
      table_id: tableId,
      op: "draw_card",
      req_id: "alice_draw_1",
      expected_rev: revBeforeDraw,
    });
    const replayAck = aliceReconnected.client
      .drainJson()
      .find((m) => m.t === "table_action_ack");
    expect(replayAck).toMatchObject({ ok: true, idempotent_replay: true, rev: viewAAfterDraw.rev });

    // Host Alice leaves via bye -> host transfers cleanly to Bob!
    bob.client.drainJson();
    carol.client.drainJson();
    await h.sendFrom(aliceReconnected.server, { t: "bye" });
    await h.roomState.flushWaitUntil();

    const bobMsgsAfterHostBye = bob.client.drainJson();
    const updatedAfterTransfer = bobMsgsAfterHostBye.find((m) => m.t === "table_updated")!;
    expect((updatedAfterTransfer.table as Record<string, unknown>).host_fp).toBe(idB.fp_id);

    // Last seated player Bob leaves -> table closes gracefully and broadcasts table_closed!
    carol.client.drainJson();
    await h.sendFrom(bob.server, { t: "table_leave", table_id: tableId });
    expect(bob.client.drainJson().some((m) => m.t === "table_closed")).toBe(true);
    expect(carol.client.drainJson().some((m) => m.t === "table_closed")).toBe(true);
  });

  it("whitelists and validates tabletop_box_ref in item_drop/item_claim while keeping 0 G anti-laundering & banning currency", async () => {
    const validBoxRef = {
      box_id: "box_cozy_chess_1",
      box_version_hash: HASH_A,
      manifest_hash: HASH_B,
      sketch_bundle_hashes: [HASH_C],
      layout_bundle_hashes: [HASH_A, HASH_B],
      title: "潮音木棋盒",
      license: "allow_copy" as const,
      original_author_fp: AUTHOR_FP,
      original_author_name: "麦麦工坊",
      appearance_bp_hash: HASH_C,
    };

    // Unit check sanitizeTabletopBoxRef strips extra attacker keys
    const refRes = sanitizeTabletopBoxRef({
      ...validBoxRef,
      sell_price: 999_999,
      harbor_gift: false,
    });
    expect(refRes.ok).toBe(true);
    if (refRes.ok) {
      expect(refRes.value).toEqual(validBoxRef);
      expect("sell_price" in (refRes.value as unknown as Record<string, unknown>)).toBe(false);
    }

    // Rejects > 4 bundle hashes, bad SHA-256, invalid license, bad original_author_fp
    expect(
      sanitizeTabletopBoxRef({
        ...validBoxRef,
        sketch_bundle_hashes: Array(MAX_TABLE_BUNDLE_HASHES + 1).fill(HASH_A),
      }).ok,
    ).toBe(false);
    expect(sanitizeTabletopBoxRef({ ...validBoxRef, manifest_hash: "not-a-hash" }).ok).toBe(false);
    expect(sanitizeTabletopBoxRef({ ...validBoxRef, license: "free_for_all" }).ok).toBe(false);
    expect(sanitizeTabletopBoxRef({ ...validBoxRef, original_author_fp: "bad_fp" }).ok).toBe(false);

    // Optional source_manifest_hash (remix parent hash): valid SHA-256 passes, invalid rejected
    const remixRefRes = sanitizeTabletopBoxRef({
      ...validBoxRef,
      license: "allow_remix",
      source_manifest_hash: HASH_A,
    });
    expect(remixRefRes.ok).toBe(true);
    if (remixRefRes.ok) {
      expect(remixRefRes.value.source_manifest_hash).toBe(HASH_A);
    }
    expect(sanitizeTabletopBoxRef({ ...validBoxRef, source_manifest_hash: "bad-parent-hash" }).ok).toBe(false);
    expect(
      sanitizeTabletopBoxRef({ ...validBoxRef, source_manifest_hash: HASH_A.toUpperCase() }).ok,
    ).toBe(false);
    expect(
      sanitizeDropItemPayload({
        id: "tabletop_box",
        qty: 1,
        meta: { tabletop_box_ref: { ...validBoxRef, source_manifest_hash: "not_sha256" } },
      }),
    ).toEqual({ ok: false, code: "invalid_item_meta" });

    // sanitizeDropItemPayload preserves valid tabletop_box_ref & rejects malformed one
    const okDrop = sanitizeDropItemPayload({
      id: "tabletop_box",
      qty: 1,
      name: "潮音木棋盒",
      category: "tabletop",
      meta: {
        tabletop_box_ref: { ...validBoxRef, bells_value: 50000 },
        sell_price_override: 9999,
      },
    });
    expect(okDrop.ok).toBe(true);
    if (okDrop.ok) {
      expect(okDrop.item.meta).toEqual({ tabletop_box_ref: validBoxRef });
    }

    const badDrop = sanitizeDropItemPayload({
      id: "tabletop_box",
      qty: 1,
      meta: { tabletop_box_ref: { ...validBoxRef, manifest_hash: "bad" } },
    });
    expect(badDrop).toEqual({ ok: false, code: "invalid_item_meta" });

    // Banned currency/passes remain blocked even with valid tabletop_box_ref!
    for (const bannedId of ["bell_bag", "bells_bag", "harbor_pass", "nook_miles_ticket", "camp_tent_kit"]) {
      const bannedRes = sanitizeDropItemPayload({
        id: bannedId,
        qty: 1,
        meta: { tabletop_box_ref: validBoxRef },
      });
      expect(bannedRes.ok, bannedId).toBe(false);
      if (!bannedRes.ok) {
        expect(bannedRes.code).toBe("banned_drop_item");
      }
    }

    // sanitizeDropMeta drops corrupted tabletop_box_ref safely
    expect(sanitizeDropMeta({ tabletop_box_ref: { bad: true }, note: "hi" })).toEqual({ note: "hi" });

    // End-to-end RoomDO drop -> claim by another peer preserves tabletop_box_ref & enforces 0 G anti-laundering!
    const h = createRoomHarness();
    const [idA, idB] = await Promise.all([generateTestIdentity(), generateTestIdentity()]);
    const alice = await h.connectPeer(idA, { name: "麦麦", home: "青草岛", cx: 30, cz: 45 });
    const bob = await h.connectPeer(idB, { name: "阿树", home: "松岚湖", cx: 31, cz: 45 });
    alice.client.drainJson();
    bob.client.drainJson();

    await h.sendFrom(alice.server, {
      t: "item_drop",
      client_drop_id: "gift_box_1",
      item: {
        id: "tabletop_box",
        qty: 1,
        name: "潮音木棋盒",
        category: "tabletop",
        meta: { tabletop_box_ref: validBoxRef, sell_price: 88888 },
      },
      gx: 30,
      gz: 46,
    });
    const spawned = alice.client.drainJson().find((m) => m.t === "drop_spawned")!;
    const dropUid = (spawned.drop as Record<string, unknown>).drop_uid as string;
    bob.client.drainJson();

    await h.sendFrom(bob.server, { t: "item_claim", drop_uid: dropUid });
    const claimed = bob.client.drainJson().find((m) => m.t === "drop_claimed")!;
    const granted = claimed.granted_item as Record<string, unknown>;
    expect(granted.meta).toEqual({
      tabletop_box_ref: validBoxRef,
      harbor_gift: true,
      gift_from_fp: idA.fp_id,
      gift_from_name: "麦麦",
      gift_from_home: "青草岛",
      sell_price_override: 0,
    });
  });

  it("auto-injects same-zone actor emotes into listening tabletop rules without leaking earshot chat", async () => {
    const h = createRoomHarness();
    const [idA, idB] = await Promise.all([generateTestIdentity(), generateTestIdentity()]);
    const manifestHash = await h.uploadBlobJson(makeCliffAndCardsManifest());

    const alice = await h.connectPeer(idA, { name: "麦麦", zone: "outdoors", cx: 40, cz: 45 });
    const bob = await h.connectPeer(idB, { name: "阿树", zone: "outdoors", cx: 41, cz: 45 });
    alice.client.drainJson();
    bob.client.drainJson();

    await h.sendFrom(alice.server, {
      t: "table_open",
      box_version_hash: HASH_A,
      manifest_hash: manifestHash,
      game_id: "cliff_race",
      play_mode: "rules",
    });
    const tableId = (
      alice.client.drainJson().find((m) => m.t === "table_opened")!.table as Record<string, unknown>
    ).table_id as string;
    await h.sendFrom(bob.server, { t: "table_join", table_id: tableId, role: "player" });
    await h.sendFrom(alice.server, { t: "table_start", table_id: tableId });
    alice.client.drainJson();
    bob.client.drainJson();

    // Saying the riddle answer ("lighthouse") via earshot chat MUST NOT trigger tabletop riddle rules!
    await h.sendFrom(alice.server, { t: "say", text: "lighthouse" });
    const afterSay = alice.client.drainJson();
    expect(afterSay.some((m) => m.t === "table_view")).toBe(false);
    expect(afterSay.some((m) => m.t === "table_updated")).toBe(false);

    // Performing a whitelisted reaction ("wave") auto-injects world_actor_emote into listening rule!
    await h.sendFrom(alice.server, { t: "state", reaction: "wave" });
    const afterWave = alice.client.drainJson();
    const viewAfterWave = afterWave.find((m) => m.t === "table_view")!.view as TabletopView;
    expect(viewAfterWave.vars.emote_cheers).toBe(1);
    expect(viewAfterWave.seats[0]?.score).toBe(0); // Chat did NOT award riddle score!
  });

  it("covers all remaining condition ops, action primitives, zero-weight rollback, zone-switch departure, 50s alarm expiry & 8-table room cap", async () => {
    // 1. Engine coverage: remaining conditions & primitives + runtime zero-weight dice rollback
    const richManifestRaw = makeCliffAndCardsManifest({
      extraRules: [
        {
          id: "r_rich_game_start",
          on: "game_start",
          when: [
            {
              op: "and",
              conds: [
                { op: "turn_is", seat: "actor" },
                { op: "player_count_cmp", cmp: ">=", value: 2 },
                {
                  op: "or",
                  conds: [
                    { op: "world_wind_cmp", cmp: ">=", value: 0 },
                    { op: "world_tide_is", tide: "high" },
                  ],
                },
                { op: "not", cond: { op: "world_time_is", time_phase: "eclipse" } },
              ],
            },
          ],
          do: [
            { op: "add_stop_tag", stop: "s2", tag: "lit" },
            { op: "remove_stop_tag", stop: "s2", tag: "bridge" },
            { op: "set_phase", phase: "active" },
            { op: "spawn_piece", template_id: "walker", stop: "s0", owner: "actor", piece_id: "bonus_pawn" },
            { op: "set_piece_attr", piece: "bonus_pawn", attr: "ap", value: 5 },
          ],
        },
        {
          id: "r_zero_out_die",
          on: "var_change",
          filter: { var: "curse_die" },
          when: [{ op: "var_cmp", var: "curse_die", cmp: "==", value: 1 }],
          do: [
            { op: "set_dice_mod", mod_id: "c1", die_id: "d_tide", face_id: "f1", delta: -10 },
            { op: "set_dice_mod", mod_id: "c2", die_id: "d_tide", face_id: "f2", delta: -10 },
            { op: "set_dice_mod", mod_id: "c3", die_id: "d_tide", face_id: "f3", delta: -10 },
          ],
        },
        {
          id: "r_skip_and_cleanup",
          on: "card_draw",
          when: [
            { op: "hand_count_cmp", seat: "actor", cmp: ">=", value: 1 },
            { op: "piece_at", piece: "bonus_pawn", stop_id: "s0" },
          ],
          do: [
            { op: "reveal_card", seat: "actor", visibility: "seat", target_seat: "actor" },
            { op: "discard_card", seat: "actor", index: 0 },
            { op: "shuffle_deck", deck_id: "main", include_discard: true },
            { op: "remove_piece", piece: "bonus_pawn" },
            { op: "skip_next_turn", seat: 1 },
            { op: "next_turn" },
          ],
        },
        {
          id: "r_fish_action",
          on: "world_actor_action",
          filter: { action: "fish_catch" },
          when: [{ op: "score_cmp", seat: 0, cmp: ">=", value: 0 }],
          do: [{ op: "add_var", var: "fish_seen", delta: 1 }],
        },
      ],
    });
    const validated = validateTabletopBoxManifest(richManifestRaw);
    expect(validated.ok).toBe(true);
    const manifest = (validated as { ok: true; manifest: TabletopBoxManifest }).manifest;

    const fpA = "hb_1000000000000001";
    const fpB = "hb_1000000000000002";
    const session = createTabletopSession({
      table_id: "tbl_rich",
      host_fp: fpA,
      host_name: "麦麦",
      zone: "outdoors",
      source_kind: "pocket",
      furn_uid: "",
      box_version_hash: HASH_A,
      manifest_hash: HASH_B,
      sketch_bundle_hashes: [],
      layout_bundle_hashes: [],
      manifest,
      game_id: "cliff_race",
      play_mode: "rules",
      now_ms: 5000,
    });
    session.seats.push({
      seat_id: 1,
      fp_id: fpB,
      name: "阿树",
      connected: true,
      in_grace: false,
      score: 0,
      hand: [],
      private_notices: [],
      skip_next_turn: false,
      last_control_gen: 0,
    });

    expect(startTabletopSession(session, { nowMs: 5001 }).ok).toBe(true);
    expect(session.phase).toBe("active");
    expect(session.stop_tags.s2).toContain("lit");
    expect(session.stop_tags.s2).not.toContain("bridge");
    expect(session.pieces.find((p) => p.id === "bonus_pawn")?.attrs.ap).toBe(5);

    // Trigger card_draw -> reveal_card(seat), discard_card, shuffle_deck, remove_piece, skip_next_turn(seat 1), next_turn -> wraps right back to seat 0!
    const drawRes = applyTabletopAction(session, fpA, {
      op: "draw_card",
      deck_id: "main",
      req_id: "rich_draw",
      expected_rev: session.rev,
    });
    expect(drawRes.ok).toBe(true);
    expect(session.pieces.some((p) => p.id === "bonus_pawn")).toBe(false);
    expect(session.turn_seat_idx).toBe(0); // Seat 1 skipped!
    expect(session.round).toBe(2);
    expect(session.decks.main?.draw_pile.length).toBe(2);

    // Curse dice to 0 total weight via mods -> roll_dice rejects with invalid_dice_zero_weight & rolls back atomically!
    session.dice_mods.push(
      { mod_id: "z1", die_id: "d_tide", face_id: "f1", delta: -10, remaining_turns: null },
      { mod_id: "z2", die_id: "d_tide", face_id: "f2", delta: -10, remaining_turns: null },
      { mod_id: "z3", die_id: "d_tide", face_id: "f3", delta: -10, remaining_turns: null },
    );
    const snapZero = JSON.stringify(session);
    const zeroRoll = applyTabletopAction(session, fpA, {
      op: "roll_dice",
      die_id: "d_tide",
      req_id: "zero_roll_1",
      expected_rev: session.rev,
    });
    expect(zeroRoll).toMatchObject({ ok: false, error: "invalid_dice_zero_weight" });
    expect(JSON.stringify(session)).toBe(snapZero);

    // 2. RoomDO: fish catch auto-injects world_actor_action, zone switch leaves table & transfers host, 50s grace alarm closes empty table, and 8-table cap enforced!
    const h = createRoomHarness();
    const manifestHash = await h.uploadBlobJson(richManifestRaw);
    const ids = await Promise.all(Array.from({ length: 9 }, () => generateTestIdentity()));

    const p0 = await h.connectPeer(ids[0]!, { name: "麦麦", zone: "outdoors", cx: 40, cz: 45 });
    const p1 = await h.connectPeer(ids[1]!, { name: "阿树", zone: "outdoors", cx: 41, cz: 45 });
    p0.client.drainJson();
    p1.client.drainJson();

    await h.sendFrom(p0.server, {
      t: "table_open",
      box_version_hash: HASH_A,
      manifest_hash: manifestHash,
      game_id: "cliff_race",
      play_mode: "rules",
    });
    const t0Id = (
      p0.client.drainJson().find((m) => m.t === "table_opened")!.table as Record<string, unknown>
    ).table_id as string;
    await h.sendFrom(p1.server, { t: "table_join", table_id: t0Id, role: "player" });
    await h.sendFrom(p0.server, { t: "table_start", table_id: t0Id });
    p0.client.drainJson();
    p1.client.drainJson();

    // Outdoor fish catch auto-triggers listening tabletop rule!
    await h.sendFrom(p0.server, {
      t: "fish",
      phase: "catch",
      wx: 42,
      wz: 80,
      fish_id: "sea_bass",
      size_cm: 92,
    });
    const viewAfterFish = p0.client.drainJson().find((m) => m.t === "table_view")!.view as TabletopView;
    expect(viewAfterFish.vars.fish_seen).toBe(1);

    // Host p0 switches zone outdoors -> cafe: leaves table & transfers host to p1!
    p1.client.drainJson();
    await h.sendFrom(p0.server, { t: "move", zone: "cafe" });
    const p1AfterZoneLeave = p1.client.drainJson().find((m) => m.t === "table_updated")!;
    expect((p1AfterZoneLeave.table as Record<string, unknown>).host_fp).toBe(ids[1]!.fp_id);

    // Remaining host p1 disconnects unexpectedly and 50s grace alarm expires -> table auto-closes!
    p1.server.close(1006, "drop");
    await h.room.webSocketClose(p1.server as unknown as WebSocket, 1006, "drop", false);
    await h.roomState.flushWaitUntil();
    h.advanceMs(50_001);
    await h.room.alarm();
    await h.roomState.flushWaitUntil();
    expect(h.roomState.sql.exec("SELECT * FROM harbor_tables").toArray()).toHaveLength(0);

    // Room-wide MAX_TABLES_PER_ROOM = 8 cap: 8 hosts open 8 tables cleanly, 9th host rejected!
    const peers = [p0];
    for (let i = 1; i < 9; i++) {
      const peer = await h.connectPeer(ids[i]!, { name: `旅人${i}`, zone: "cafe", cx: 0, cz: 6 });
      peers.push(peer);
    }
    for (let i = 0; i < MAX_TABLES_PER_ROOM; i++) {
      peers[i]!.client.drainJson();
      await h.sendFrom(peers[i]!.server, {
        t: "table_open",
        box_version_hash: HASH_A,
        manifest_hash: manifestHash,
        game_id: "cliff_race",
        play_mode: "free",
        source_kind: "pocket",
      });
      expect(peers[i]!.client.drainJson().some((m) => m.t === "table_opened"), `table #${i}`).toBe(true);
    }
    peers[8]!.client.drainJson();
    await h.sendFrom(peers[8]!.server, {
      t: "table_open",
      box_version_hash: HASH_A,
      manifest_hash: manifestHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "pocket",
    });
    expect(peers[8]!.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "table_limit_reached",
    });
  });

  it("verifies remix lineage and license inheritance against trusted parent blob in RoomDO handleTableOpen", async () => {
    const h = createRoomHarness();
    const idHost = await generateTestIdentity();
    const host = await h.connectPeer(idHost, { name: "二创旅人", zone: "cafe", cx: 0, cz: 5 });

    const makeLineageBox = (opts: {
      boxId: string;
      title: string;
      license: "play_only" | "allow_copy" | "allow_remix";
      boxVersion?: number;
      lineage: Record<string, unknown>;
    }): Record<string, unknown> => {
      const base = makeCliffAndCardsManifest({ license: opts.license });
      delete base.original_author_fp;
      delete base.original_author_name;
      return {
        ...base,
        box_id: opts.boxId,
        title: opts.title,
        box_version: opts.boxVersion ?? 1,
        license: opts.license,
        lineage: opts.lineage,
      };
    };

    const parentAllowRemix = makeLineageBox({
      boxId: "box_parent_rmx",
      title: "原作潮桥",
      license: "allow_remix",
      boxVersion: 2,
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: "",
        current_author_fp: AUTHOR_FP,
        current_author_name: "麦麦工坊",
        forked_from_hash: "",
        ancestors: [],
      },
    });
    const parentRemixHash = await h.uploadBlobJson(parentAllowRemix);

    const parentPlayOnly = makeLineageBox({
      boxId: "box_parent_po",
      title: "只读原作",
      license: "play_only",
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: "",
        current_author_fp: AUTHOR_FP,
        current_author_name: "麦麦工坊",
        forked_from_hash: "",
        ancestors: [],
      },
    });
    const parentPlayOnlyHash = await h.uploadBlobJson(parentPlayOnly);

    const parentAllowCopy = makeLineageBox({
      boxId: "box_parent_cp",
      title: "仅复制原作",
      license: "allow_copy",
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: "",
        current_author_fp: AUTHOR_FP,
        current_author_name: "麦麦工坊",
        forked_from_hash: "",
        ancestors: [],
      },
    });
    const parentAllowCopyHash = await h.uploadBlobJson(parentAllowCopy);

    const validChild = makeLineageBox({
      boxId: "box_child_valid",
      title: "原作潮桥·改",
      license: "allow_remix",
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: parentRemixHash,
        current_author_fp: idHost.fp_id,
        current_author_name: "二创旅人",
        forked_from_hash: parentRemixHash,
        ancestors: [
          {
            author_fp: AUTHOR_FP,
            author_name: "麦麦工坊",
            box_hash: parentRemixHash,
            title: "原作潮桥",
            box_version: 2,
          },
        ],
      },
    });
    const validChildHash = await h.uploadBlobJson(validChild);

    // Direct unit check for validateRemixAgainstParent
    const pv = validateTabletopBoxManifest(parentAllowRemix);
    const cv = validateTabletopBoxManifest(validChild);
    expect(pv.ok && cv.ok).toBe(true);
    if (pv.ok && cv.ok) {
      expect(validateRemixAgainstParent(pv.manifest, cv.manifest, parentRemixHash)).toMatchObject({
        ok: true,
        parent_hash: parentRemixHash,
        ancestor_depth: 1,
      });
    }

    // 1) Missing parent blob -> remix_parent_not_found
    const missingParentHash = "d".repeat(64);
    const orphanChild = makeLineageBox({
      boxId: "box_child_missing_parent",
      title: "断链二创",
      license: "allow_remix",
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: missingParentHash,
        current_author_fp: idHost.fp_id,
        current_author_name: "二创旅人",
        forked_from_hash: missingParentHash,
        ancestors: [
          { author_fp: AUTHOR_FP, author_name: "麦麦工坊", box_hash: missingParentHash },
        ],
      },
    });
    const orphanChildHash = await h.uploadBlobJson(orphanChild);
    host.client.drainJson();
    await h.sendFrom(host.server, {
      t: "table_open",
      box_version_hash: orphanChildHash,
      manifest_hash: orphanChildHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "pocket",
    });
    expect(host.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "remix_parent_not_found",
    });

    // 2) Parent is play_only -> invalid_remix_lineage
    const badFromPlayOnly = makeLineageBox({
      boxId: "box_child_from_po",
      title: "违规二创1",
      license: "allow_remix",
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: parentPlayOnlyHash,
        current_author_fp: idHost.fp_id,
        current_author_name: "二创旅人",
        forked_from_hash: parentPlayOnlyHash,
        ancestors: [
          { author_fp: AUTHOR_FP, author_name: "麦麦工坊", box_hash: parentPlayOnlyHash, title: "只读原作", box_version: 1 },
        ],
      },
    });
    const badPoHash = await h.uploadBlobJson(badFromPlayOnly);
    host.client.drainJson();
    await h.sendFrom(host.server, {
      t: "table_open",
      box_version_hash: badPoHash,
      manifest_hash: badPoHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "pocket",
    });
    expect(host.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "invalid_remix_lineage",
      detail: "parent_license_forbids_remix",
    });

    // 3) Parent is allow_copy -> invalid_remix_lineage
    const badFromAllowCopy = makeLineageBox({
      boxId: "box_child_from_cp",
      title: "违规二创2",
      license: "allow_remix",
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: parentAllowCopyHash,
        current_author_fp: idHost.fp_id,
        current_author_name: "二创旅人",
        forked_from_hash: parentAllowCopyHash,
        ancestors: [
          { author_fp: AUTHOR_FP, author_name: "麦麦工坊", box_hash: parentAllowCopyHash, title: "仅复制原作", box_version: 1 },
        ],
      },
    });
    const badCpHash = await h.uploadBlobJson(badFromAllowCopy);
    host.client.drainJson();
    await h.sendFrom(host.server, {
      t: "table_open",
      box_version_hash: badCpHash,
      manifest_hash: badCpHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "pocket",
    });
    expect(host.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "invalid_remix_lineage",
      detail: "parent_license_forbids_remix",
    });

    // 4) Tampered original_author_fp -> invalid_remix_lineage
    const tamperedAuthor = makeLineageBox({
      boxId: "box_child_tamper_author",
      title: "篡改署名",
      license: "allow_remix",
      lineage: {
        original_author_fp: idHost.fp_id,
        original_author_name: "二创旅人",
        original_box_hash: parentRemixHash,
        current_author_fp: idHost.fp_id,
        current_author_name: "二创旅人",
        forked_from_hash: parentRemixHash,
        ancestors: [
          { author_fp: AUTHOR_FP, author_name: "麦麦工坊", box_hash: parentRemixHash, title: "原作潮桥", box_version: 2 },
        ],
      },
    });
    const tamperAuthorHash = await h.uploadBlobJson(tamperedAuthor);
    host.client.drainJson();
    await h.sendFrom(host.server, {
      t: "table_open",
      box_version_hash: tamperAuthorHash,
      manifest_hash: tamperAuthorHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "pocket",
    });
    expect(host.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "invalid_remix_lineage",
      detail: "lineage_original_author_fp_tampered",
    });

    // 5) Broken/empty ancestors -> invalid_remix_lineage
    const brokenAncestors = makeLineageBox({
      boxId: "box_child_broken_anc",
      title: "断链祖先",
      license: "allow_remix",
      lineage: {
        original_author_fp: AUTHOR_FP,
        original_author_name: "麦麦工坊",
        original_box_hash: parentRemixHash,
        current_author_fp: idHost.fp_id,
        current_author_name: "二创旅人",
        forked_from_hash: parentRemixHash,
        ancestors: [],
      },
    });
    const brokenAncHash = await h.uploadBlobJson(brokenAncestors);
    host.client.drainJson();
    await h.sendFrom(host.server, {
      t: "table_open",
      box_version_hash: brokenAncHash,
      manifest_hash: brokenAncHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "pocket",
    });
    expect(host.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "invalid_remix_lineage",
      detail: "lineage_ancestors_tampered",
    });

    // 6) Valid allow_remix child against uploaded allow_remix parent -> table_open SUCCEEDS!
    host.client.drainJson();
    await h.sendFrom(host.server, {
      t: "table_open",
      box_version_hash: validChildHash,
      manifest_hash: validChildHash,
      game_id: "cliff_race",
      play_mode: "free",
      source_kind: "pocket",
    });
    const okMsgs = host.client.drainJson();
    expect(okMsgs.some((m) => m.t === "table_opened")).toBe(true);
  });
});
