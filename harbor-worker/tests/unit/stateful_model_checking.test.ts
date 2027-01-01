import { describe, expect, it } from "vitest";
import { HomeRoom } from "../../src/home_room";
import type { Frame, HomeView } from "../../src/home_snapshot";
import type { WsAttachment } from "../../src/protocol";
import {
  SCHEMA_VERSION,
  applyTabletopAction,
  buildViewFor,
  createTabletopSession,
  startTabletopSession,
  validateTabletopBoxManifest,
  type TabletopSessionState,
} from "../../src/tabletop_engine";
import { FakeDurableObjectState } from "../helpers/fake_do";

// =============================================================================
// Reusable Generic BFS Bounded State-Graph Model Checker (TLA+/TLC style)
// =============================================================================
export interface StateGraphAction<S> {
  name: string;
  enabled?: (state: S) => boolean;
  execute: (state: S, path: readonly string[]) => S | S[];
}

export interface StateGraphInvariant<S> {
  name: string;
  check: (state: S, prev: S | null, action: string | null) => string | null;
}

export interface StateGraphResult<S> {
  ok: boolean;
  statesExplored: number;
  transitionsExplored: number;
  duplicatesSkipped: number;
  maxDepthReached: number;
  truncatedByCap: boolean;
  violation?: {
    invariant: string;
    detail: string;
    path: string[];
    state: S;
  };
}

export function exploreStateGraph<S>(opts: {
  initialState: S;
  canonicalKey: (state: S) => string;
  actions: readonly StateGraphAction<S>[];
  invariants: readonly StateGraphInvariant<S>[];
  maxDepth: number;
  maxStates: number;
}): StateGraphResult<S> {
  interface QueueNode {
    state: S;
    depth: number;
    path: string[];
  }

  const visited = new Set<string>();
  const queue: QueueNode[] = [];
  let head = 0;
  let transitionsExplored = 0;
  let duplicatesSkipped = 0;
  let maxDepthReached = 0;
  let truncatedByCap = false;

  const checkAll = (state: S, prev: S | null, action: string | null, path: string[]) => {
    for (const inv of opts.invariants) {
      const err = inv.check(state, prev, action);
      if (err !== null) {
        return {
          invariant: inv.name,
          detail: err,
          path,
          state,
        };
      }
    }
    return null;
  };

  const initKey = opts.canonicalKey(opts.initialState);
  visited.add(initKey);
  const initErr = checkAll(opts.initialState, null, null, []);
  if (initErr) {
    return {
      ok: false,
      statesExplored: 1,
      transitionsExplored: 0,
      duplicatesSkipped: 0,
      maxDepthReached: 0,
      truncatedByCap: false,
      violation: initErr,
    };
  }
  queue.push({ state: opts.initialState, depth: 0, path: [] });

  while (head < queue.length) {
    const cur = queue[head++]!;
    if (cur.depth > maxDepthReached) {
      maxDepthReached = cur.depth;
    }
    if (cur.depth >= opts.maxDepth) {
      continue;
    }

    for (const act of opts.actions) {
      if (act.enabled && !act.enabled(cur.state)) {
        continue;
      }
      const rawNext = act.execute(cur.state, cur.path);
      const nextList = Array.isArray(rawNext) ? rawNext : [rawNext];
      for (const nextState of nextList) {
        transitionsExplored += 1;
        const nextPath = cur.path.concat(act.name);
        const err = checkAll(nextState, cur.state, act.name, nextPath);
        if (err) {
          return {
            ok: false,
            statesExplored: visited.size + (visited.has(opts.canonicalKey(nextState)) ? 0 : 1),
            transitionsExplored,
            duplicatesSkipped,
            maxDepthReached: Math.max(maxDepthReached, cur.depth + 1),
            truncatedByCap: false,
            violation: err,
          };
        }
        const key = opts.canonicalKey(nextState);
        if (visited.has(key)) {
          duplicatesSkipped += 1;
          continue;
        }
        if (visited.size >= opts.maxStates) {
          truncatedByCap = true;
          continue;
        }
        visited.add(key);
        queue.push({ state: nextState, depth: cur.depth + 1, path: nextPath });
      }
    }
  }

  return {
    ok: true,
    statesExplored: visited.size,
    transitionsExplored,
    duplicatesSkipped,
    maxDepthReached,
    truncatedByCap,
  };
}

// =============================================================================
// State Graph A: HomeRoom Small-Scope Concurrency (Host + 2 Guests)
// =============================================================================
const HOST_FP = "hb_1000000000000001";
const G1_FP = "hb_2000000000000002";
const G2_FP = "hb_3000000000000003";
const SCARCE_UNIT = "cabin_scarce_1";

type GuestConnState = "connected" | "grace" | "disconnected";
type GuestTier = "default" | "assist" | "full";

interface HomeStep {
  op:
    | "g1_buy"
    | "g2_buy"
    | "g1_retry_recovery"
    | "g2_retry_recovery"
    | "g1_settle_ok"
    | "g1_settle_fail"
    | "g2_settle_ok"
    | "g2_settle_fail"
    | "g1_settle_flip_attempt"
    | "g1_deliver"
    | "g2_deliver"
    | "g1_downgrade_default"
    | "g2_downgrade_default"
    | "g1_place_attempt"
    | "host_toggle_online"
    | "g1_grace_toggle"
    | "g2_grace_toggle"
    | "g1_probe_missing";
}

interface HomeModelState {
  steps: HomeStep["op"][];
  hostOnline: boolean;
  g1Conn: GuestConnState;
  g2Conn: GuestConnState;
  g1Tier: GuestTier;
  g2Tier: GuestTier;
  // Last decision metrics observed on the replayed transition (never mocked!)
  lastCode: string;
  lastActionName: string;
  lastForwarded: boolean;
  lastSettleResult: "none" | "accepted" | "rejected";
  // Real HomeRoom SQLite summary snapshot computed from live HomeRoom
  soldCount: number;
  activeUnitHolders: number;
  okRowsCount: number;
  pendingCount: number;
  finalized: boolean;
  g1RowState: string;
  g2RowState: string;
  g1Delivered: boolean;
  g2Delivered: boolean;
  g1ProbeSealed: boolean;
  g1HasTerminalDecision: "none" | "ok" | "fail";
  g2HasTerminalDecision: "none" | "ok" | "fail";
  g1PrevTerminalDecision: "none" | "ok" | "fail";
  g2PrevTerminalDecision: "none" | "ok" | "fail";
}

function makeHomeView(): HomeView {
  return {
    rooms: { main: { w: 12, d: 10 } },
    blockedTiles: "",
    weatherSeed: 0,
    offset: 0,
    world: {} as HomeView["world"],
    units: {
      [SCARCE_UNIT]: { zone: "cabin:left", id: "furn_lamp", price_g: 500 },
    },
    protectedIds: [],
    surfaces: [],
    doors: {},
    tables: [],
    bulletin: true,
    notes: [],
  };
}

function makeGuestAtt(fp: string, zone: string, name: string): WsAttachment {
  return {
    fp,
    nm: name,
    hm: "TestIsland",
    zn: zone,
    cx: 0,
    cz: 0,
    tl_id: "",
  } as unknown as WsAttachment;
}

function replayHomeRoom(
  steps: readonly HomeStep["op"][],
  prevTerminalG1: "none" | "ok" | "fail",
  prevTerminalG2: "none" | "ok" | "fail",
): HomeModelState {
  const doState = new FakeDurableObjectState();
  const storage = doState.asDurableObjectState().storage;
  storage.sql.exec("CREATE TABLE IF NOT EXISTS room_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
  let now = 1_800_500_000_000;
  const room = HomeRoom.create(storage, HOST_FP, "a".repeat(64), makeHomeView(), now);
  room.data.guest_tiers[G1_FP] = "full";
  room.data.guest_tiers[G2_FP] = "full";
  room.save("guest_tiers");

  let hostOnline = true;
  let g1Conn: GuestConnState = "connected";
  let g2Conn: GuestConnState = "connected";
  let lastCode = "";
  let lastForwarded = false;
  let lastSettleResult: "none" | "accepted" | "rejected" = "none";
  let g1ProbeSealed = false;

  for (const op of steps) {
    lastCode = "";
    lastForwarded = false;
    lastSettleResult = "none";
    now += 250;

    switch (op) {
      case "g1_buy": {
        const d = room.request(
          makeGuestAtt(G1_FP, "cabin:left", "甲"),
          { t: "shop_buy_req", tx_id: "tx_g1", zone: "cabin:left", unit_id: SCARCE_UNIT, price_g: 500 },
          now,
          hostOnline,
          false,
        );
        lastForwarded = "forward" in d;
        lastCode = "reply" in d ? String(d.reply.code ?? "") : "";
        break;
      }
      case "g2_buy": {
        const d = room.request(
          makeGuestAtt(G2_FP, "cabin:left", "乙"),
          { t: "shop_buy_req", tx_id: "tx_g2", zone: "cabin:left", unit_id: SCARCE_UNIT, price_g: 500 },
          now,
          hostOnline,
          false,
        );
        lastForwarded = "forward" in d;
        lastCode = "reply" in d ? String(d.reply.code ?? "") : "";
        break;
      }
      case "g1_retry_recovery": {
        now += 2500;
        const d = room.request(
          makeGuestAtt(G1_FP, "cabin:left", "甲"),
          { t: "shop_buy_req", tx_id: "tx_g1", zone: "cabin:left", unit_id: SCARCE_UNIT, price_g: 500 },
          now,
          hostOnline,
          false,
        );
        lastForwarded = "forward" in d;
        lastCode = "reply" in d ? String(d.reply.code ?? "") : "";
        break;
      }
      case "g2_retry_recovery": {
        now += 2500;
        const d = room.request(
          makeGuestAtt(G2_FP, "cabin:left", "乙"),
          { t: "shop_buy_req", tx_id: "tx_g2", zone: "cabin:left", unit_id: SCARCE_UNIT, price_g: 500 },
          now,
          hostOnline,
          false,
        );
        lastForwarded = "forward" in d;
        lastCode = "reply" in d ? String(d.reply.code ?? "") : "";
        break;
      }
      case "g1_settle_ok": {
        const s = room.settle({
          t: "shop_buy_ack",
          guest_fp: G1_FP,
          tx_id: "tx_g1",
          ok: true,
          item: { id: "furn_lamp", qty: 1 },
        });
        lastSettleResult = s ? "accepted" : "rejected";
        break;
      }
      case "g1_settle_fail": {
        const s = room.settle({
          t: "shop_buy_ack",
          guest_fp: G1_FP,
          tx_id: "tx_g1",
          ok: false,
          code: "sold_out",
        });
        lastSettleResult = s ? "accepted" : "rejected";
        break;
      }
      case "g2_settle_ok": {
        const s = room.settle({
          t: "shop_buy_ack",
          guest_fp: G2_FP,
          tx_id: "tx_g2",
          ok: true,
          item: { id: "furn_lamp", qty: 1 },
        });
        lastSettleResult = s ? "accepted" : "rejected";
        break;
      }
      case "g2_settle_fail": {
        const s = room.settle({
          t: "shop_buy_ack",
          guest_fp: G2_FP,
          tx_id: "tx_g2",
          ok: false,
          code: "sold_out",
        });
        lastSettleResult = s ? "accepted" : "rejected";
        break;
      }
      case "g1_settle_flip_attempt": {
        const row = storage.sql
          .exec("SELECT reply FROM home_requests WHERE fp=? AND id='buy:tx_g1'", G1_FP)
          .toArray()[0];
        if (row?.reply) {
          const prevOk = Boolean((JSON.parse(String(row.reply)) as Frame).ok);
          const s = room.settle({
            t: "shop_buy_ack",
            guest_fp: G1_FP,
            tx_id: "tx_g1",
            ok: !prevOk,
            ...(!prevOk ? { item: { id: "furn_lamp", qty: 1 } } : { code: "flip" }),
          });
          lastSettleResult = s ? "accepted" : "rejected";
        }
        break;
      }
      case "g1_deliver": {
        room.delivered(G1_FP, { t: "home_receipt_ack", tx_id: "tx_g1" });
        break;
      }
      case "g2_deliver": {
        room.delivered(G2_FP, { t: "home_receipt_ack", tx_id: "tx_g2" });
        break;
      }
      case "g1_downgrade_default": {
        room.data.guest_tiers[G1_FP] = "default";
        room.save("guest_tiers");
        break;
      }
      case "g2_downgrade_default": {
        room.data.guest_tiers[G2_FP] = "default";
        room.save("guest_tiers");
        break;
      }
      case "g1_place_attempt": {
        const d = room.request(
          makeGuestAtt(G1_FP, "outdoors", "甲"),
          { t: "home_op_req", req_id: "op_g1_place", op: "place", zone: "outdoors", args: { item_id: "furn_chair", cx: 3, cz: 3 } },
          now,
          hostOnline,
          false,
        );
        lastForwarded = "forward" in d;
        lastCode = "reply" in d ? String(d.reply.code ?? "") : "";
        break;
      }
      case "host_toggle_online": {
        hostOnline = !hostOnline;
        break;
      }
      case "g1_grace_toggle": {
        g1Conn = g1Conn === "connected" ? "grace" : "connected";
        break;
      }
      case "g2_grace_toggle": {
        g2Conn = g2Conn === "connected" ? "grace" : "connected";
        break;
      }
      case "g1_probe_missing": {
        const rr = room.recoveryReceipts(G1_FP, [{ tx_id: "tx_g1_never" }]);
        g1ProbeSealed = rr.some((f) => f.tx_id === "tx_g1_never" && f.ok === false && f.code === "never_received");
        break;
      }
    }
  }

  const allRows = storage.sql
    .exec("SELECT fp, id, unit, reply, delivered FROM home_requests")
    .toArray();
  const describeRow = (fp: string, id: string): { state: string; delivered: boolean; term: "none" | "ok" | "fail" } => {
    const r = allRows.find((row) => row.fp === fp && row.id === id);
    if (!r) return { state: "absent", delivered: false, term: "none" };
    if (!r.reply) return { state: "pending", delivered: false, term: "none" };
    const parsed = JSON.parse(String(r.reply)) as Frame;
    const term = parsed.ok ? "ok" : "fail";
    return { state: `${term}:${r.unit ?? "null"}`, delivered: Number(r.delivered) === 1, term };
  };

  const g1Row = describeRow(G1_FP, "buy:tx_g1");
  const g2Row = describeRow(G2_FP, "buy:tx_g2");
  const okRowsCount = allRows.filter(
    (r) => r.unit === SCARCE_UNIT && r.reply !== null && Boolean((JSON.parse(String(r.reply)) as Frame).ok),
  ).length;
  const activeUnitHolders = allRows.filter((r) => r.unit === SCARCE_UNIT).length;

  const out: HomeModelState = {
    steps: steps.slice(),
    hostOnline,
    g1Conn,
    g2Conn,
    g1Tier: room.tier(G1_FP),
    g2Tier: room.tier(G2_FP),
    lastCode,
    lastActionName: steps[steps.length - 1] ?? "",
    lastForwarded,
    lastSettleResult,
    soldCount: room.soldUnits().filter((u) => u === SCARCE_UNIT).length,
    activeUnitHolders,
    okRowsCount,
    pendingCount: room.pending().length,
    finalized: room.finalized(),
    g1RowState: g1Row.state,
    g2RowState: g2Row.state,
    g1Delivered: g1Row.delivered,
    g2Delivered: g2Row.delivered,
    g1ProbeSealed,
    g1HasTerminalDecision: g1Row.term,
    g2HasTerminalDecision: g2Row.term,
    g1PrevTerminalDecision: prevTerminalG1,
    g2PrevTerminalDecision: prevTerminalG2,
  };
  doState.sql.close();
  return out;
}

// =============================================================================
// State Graph B: tabletop_engine Small-Scope Multi-Seat Protocol (2 Seats + Spectator)
// =============================================================================
const TT_P1 = "hb_aa00000000000001";
const TT_P2 = "hb_bb00000000000002";
const TT_SPEC = "hb_cc00000000000003";

function makeBfsTabletopManifest() {
  const raw = {
    schema_version: SCHEMA_VERSION,
    box_id: "box_bfs_model",
    title: "BFS状态图测试",
    license: "allow_copy",
    original_author_fp: TT_P1,
    original_author_name: "甲",
    appearance_bp_hash: "a".repeat(64),
    sketch_bundle_hashes: [],
    layout_bundle_hashes: [],
    games: [
      {
        id: "duel_bfs",
        title: "双人对局",
        min_players: 2,
        max_players: 4,
        default_play_mode: "rules",
        initial_phase: "play",
        initial_hand_size: 1,
        initial_hand_deck_id: "main",
        reshuffle_discard_on_empty: false,
        play_to_discard: false,
        stops: [{ id: "center", label: "中央", x: 0, y: 0, z: 0, next: [], tags: [] }],
        piece_templates: [],
        card_templates: [
          { id: "c_ace", label: "SECRET_ACE", tags: ["a"], text: "A" },
          { id: "c_king", label: "SECRET_KING", tags: ["k"], text: "K" },
          { id: "c_queen", label: "SECRET_QUEEN", tags: ["q"], text: "Q" },
          { id: "c_jack", label: "SECRET_JACK", tags: ["j"], text: "J" },
          { id: "c_ten", label: "SECRET_TEN", tags: ["t"], text: "10" },
        ],
        dice_templates: [],
        initial_pieces: [],
        initial_decks: [
          {
            id: "main",
            cards: ["c_ace", "c_king", "c_queen", "c_jack", "c_ten"],
            shuffle: false,
          },
        ],
        initial_vars: {},
        rules: [],
      },
    ],
  };
  const val = validateTabletopBoxManifest(raw);
  expect(val.ok).toBe(true);
  return (val as { ok: true; manifest: any }).manifest;
}

interface TabletopModelState {
  session: TabletopSessionState;
  lastReqId: string;
  lastActor: string;
  lastOpOk: boolean | null;
  lastOpReplayed: boolean;
  lastExpectedRevDelta: number;
  allCardUids: string[];
}

function buildInitialTabletopState(): TabletopModelState {
  const session = createTabletopSession({
    table_id: "tbl_bfs_1",
    host_fp: TT_P1,
    host_name: "甲",
    zone: "cafe",
    source_kind: "pocket",
    furn_uid: "",
    box_version_hash: "a".repeat(64),
    manifest_hash: "b".repeat(64),
    sketch_bundle_hashes: [],
    layout_bundle_hashes: [],
    manifest: makeBfsTabletopManifest(),
    game_id: "duel_bfs",
    play_mode: "rules",
    now_ms: 10_000,
  });
  session.seats.push({
    seat_id: 1,
    fp_id: TT_P2,
    name: "乙",
    connected: true,
    in_grace: false,
    score: 0,
    hand: [],
    private_notices: [],
    skip_next_turn: false,
    last_control_gen: 0,
  });
  session.spectators.push({ fp_id: TT_SPEC, name: "观战者" });
  const started = startTabletopSession(session, { nowMs: 10_050 });
  expect(started.ok).toBe(true);

  const allCardUids: string[] = [];
  for (const s of session.seats) {
    for (const c of s.hand) allCardUids.push(c.card_uid);
  }
  for (const d of Object.values(session.decks)) {
    for (const c of d.draw_pile) allCardUids.push(c.card_uid);
    for (const c of d.discard_pile) allCardUids.push(c.card_uid);
  }
  for (const c of session.table_cards) allCardUids.push(c.card_uid);

  return {
    session,
    lastReqId: "",
    lastActor: "",
    lastOpOk: null,
    lastOpReplayed: false,
    lastExpectedRevDelta: 0,
    allCardUids,
  };
}

function cloneTabletopState(st: TabletopModelState): TabletopModelState {
  return {
    session: structuredClone(st.session),
    lastReqId: st.lastReqId,
    lastActor: st.lastActor,
    lastOpOk: st.lastOpOk,
    lastOpReplayed: st.lastOpReplayed,
    lastExpectedRevDelta: st.lastExpectedRevDelta,
    allCardUids: st.allCardUids,
  };
}

function tabletopCanonicalKey(st: TabletopModelState): string {
  const s = st.session;
  const hands = s.seats.map((seat) => seat.hand.map((c) => c.card_uid).join(",")).join("|");
  const deck = Object.values(s.decks)
    .map((d) => `${d.draw_pile.map((c) => c.card_uid).join(",")}/${d.discard_pile.map((c) => c.card_uid).join(",")}`)
    .join("|");
  const tbl = s.table_cards.map((c) => `${c.card_uid}:${c.revealed ? 1 : 0}:${c.owner_seat_id ?? -1}`).join(",");
  return `t=${s.turn_seat_idx};st=${s.status};h=${hands};d=${deck};tb=${tbl};lr=${st.lastReqId ? 1 : 0}`;
}

describe("P2 BFS Bounded State-Graph Model Checking (TLC philosophy)", () => {
  it("Meta-check: exploreStateGraph finds exact shortest BFS counterexample path", () => {
    const res = exploreStateGraph<number>({
      initialState: 0,
      canonicalKey: (n) => String(n),
      actions: [
        { name: "+1", execute: (n) => n + 1 },
        { name: "+3", execute: (n) => n + 3 },
      ],
      invariants: [
        { name: "below_6", check: (n) => (n >= 6 ? `reached ${n}` : null) },
      ],
      maxDepth: 10,
      maxStates: 200,
    });
    expect(res.ok).toBe(false);
    expect(res.violation?.invariant).toBe("below_6");
    expect(res.violation?.path).toEqual(["+3", "+3"]);
    expect(res.violation?.state).toBe(6);
  });

  it("State Graph A: HomeRoom small-scope concurrency (scarce buy, recovery, tier downgrade, grace)", () => {
    const initial = replayHomeRoom([], "none", "none");

    const actions: StateGraphAction<HomeModelState>[] = [
      {
        name: "g1_buy",
        enabled: (s) => s.g1RowState === "absent",
        execute: (s) => replayHomeRoom(s.steps.concat("g1_buy"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g2_buy",
        enabled: (s) => s.g2RowState === "absent",
        execute: (s) => replayHomeRoom(s.steps.concat("g2_buy"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_retry_recovery",
        enabled: (s) => s.g1RowState !== "absent",
        execute: (s) => replayHomeRoom(s.steps.concat("g1_retry_recovery"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g2_retry_recovery",
        enabled: (s) => s.g2RowState !== "absent",
        execute: (s) => replayHomeRoom(s.steps.concat("g2_retry_recovery"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_settle_ok",
        enabled: (s) => s.g1RowState.startsWith("pending"),
        execute: (s) => replayHomeRoom(s.steps.concat("g1_settle_ok"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_settle_fail",
        enabled: (s) => s.g1RowState.startsWith("pending"),
        execute: (s) => replayHomeRoom(s.steps.concat("g1_settle_fail"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g2_settle_ok",
        enabled: (s) => s.g2RowState.startsWith("pending"),
        execute: (s) => replayHomeRoom(s.steps.concat("g2_settle_ok"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g2_settle_fail",
        enabled: (s) => s.g2RowState.startsWith("pending"),
        execute: (s) => replayHomeRoom(s.steps.concat("g2_settle_fail"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_settle_flip_attempt",
        enabled: (s) => s.g1HasTerminalDecision !== "none",
        execute: (s) => replayHomeRoom(s.steps.concat("g1_settle_flip_attempt"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_deliver",
        enabled: (s) => s.g1HasTerminalDecision !== "none" && !s.g1Delivered,
        execute: (s) => replayHomeRoom(s.steps.concat("g1_deliver"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g2_deliver",
        enabled: (s) => s.g2HasTerminalDecision !== "none" && !s.g2Delivered,
        execute: (s) => replayHomeRoom(s.steps.concat("g2_deliver"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_downgrade_default",
        enabled: (s) => s.g1Tier !== "default",
        execute: (s) => replayHomeRoom(s.steps.concat("g1_downgrade_default"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_place_attempt",
        enabled: (s) => s.g1Tier === "default",
        execute: (s) => replayHomeRoom(s.steps.concat("g1_place_attempt"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "host_toggle_online",
        execute: (s) => replayHomeRoom(s.steps.concat("host_toggle_online"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_grace_toggle",
        execute: (s) => replayHomeRoom(s.steps.concat("g1_grace_toggle"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g2_grace_toggle",
        execute: (s) => replayHomeRoom(s.steps.concat("g2_grace_toggle"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
      {
        name: "g1_probe_missing",
        enabled: (s) => !s.g1ProbeSealed,
        execute: (s) => replayHomeRoom(s.steps.concat("g1_probe_missing"), s.g1HasTerminalDecision, s.g2HasTerminalDecision),
      },
    ];

    const invariants: StateGraphInvariant<HomeModelState>[] = [
      {
        name: "scarce_unit_at_most_one_winner",
        check: (s) => {
          if (s.soldCount > 1) return `soldCount=${s.soldCount}`;
          if (s.okRowsCount > 1) return `okRowsCount=${s.okRowsCount}`;
          if (s.activeUnitHolders > 1) return `activeUnitHolders=${s.activeUnitHolders}`;
          return null;
        },
      },
      {
        name: "failed_settle_releases_unit",
        check: (s) => {
          if (s.g1RowState.startsWith("fail:") && s.g1RowState !== "fail:null") {
            return `g1 failed row kept unit: ${s.g1RowState}`;
          }
          if (s.g2RowState.startsWith("fail:") && s.g2RowState !== "fail:null") {
            return `g2 failed row kept unit: ${s.g2RowState}`;
          }
          return null;
        },
      },
      {
        name: "terminal_decision_immutable",
        check: (s) => {
          if (s.g1PrevTerminalDecision !== "none" && s.g1HasTerminalDecision !== s.g1PrevTerminalDecision) {
            return `g1 decision flipped ${s.g1PrevTerminalDecision} -> ${s.g1HasTerminalDecision}`;
          }
          if (s.g2PrevTerminalDecision !== "none" && s.g2HasTerminalDecision !== s.g2PrevTerminalDecision) {
            return `g2 decision flipped ${s.g2PrevTerminalDecision} -> ${s.g2HasTerminalDecision}`;
          }
          if (s.lastActionName === "g1_settle_flip_attempt" && s.lastSettleResult === "accepted") {
            return "g1 settle flip attempt was accepted";
          }
          return null;
        },
      },
      {
        name: "downgraded_guest_cannot_place",
        check: (s) => {
          if (s.lastActionName === "g1_place_attempt" && s.g1Tier === "default") {
            if (s.lastForwarded) return "downgraded guest place_attempt was forwarded to host";
            if (!["forbidden", "host_offline"].includes(s.lastCode)) {
              return `unexpected rejection code: ${s.lastCode}`;
            }
          }
          return null;
        },
      },
      {
        name: "finalized_implies_zero_pending",
        check: (s) => (s.finalized && s.pendingCount > 0 ? `finalized with pending=${s.pendingCount}` : null),
      },
    ];

    const result = exploreStateGraph<HomeModelState>({
      initialState: initial,
      canonicalKey: (s) =>
        [
          s.hostOnline ? 1 : 0,
          s.g1Conn,
          s.g2Conn,
          s.g1Tier,
          s.g2Tier,
          s.g1RowState,
          s.g2RowState,
          s.g1Delivered ? 1 : 0,
          s.g2Delivered ? 1 : 0,
          s.g1ProbeSealed ? 1 : 0,
          s.lastActionName === "g1_place_attempt" ? "p" : "",
        ].join("|"),
      actions,
      invariants,
      maxDepth: 5,
      maxStates: 2000,
    });

    console.info(
      `[BFS State Graph A - HomeRoom] ok=${result.ok} states=${result.statesExplored} transitions=${result.transitionsExplored} deduped=${result.duplicatesSkipped} maxDepth=${result.maxDepthReached} truncated=${result.truncatedByCap}`,
    );
    expect(result.statesExplored).toBeGreaterThanOrEqual(200);
    expect(result.ok, JSON.stringify(result.violation)).toBe(true);
  });

  it("State Graph B: tabletop_engine small-scope multi-seat protocol (2 seats + spectator)", () => {
    const initial = buildInitialTabletopState();
    const totalCards = initial.allCardUids.length;
    expect(totalCards).toBe(5);

    const actions: StateGraphAction<TabletopModelState>[] = [
      {
        name: "draw_card",
        enabled: (s) => s.session.status === "playing" && (s.session.decks.main?.draw_pile.length ?? 0) > 0,
        execute: (s, path) => {
          const next = cloneTabletopState(s);
          const actor = next.session.seats[next.session.turn_seat_idx]!.fp_id;
          const reqId = `draw_d${path.length}`;
          const prevRev = next.session.rev;
          const r = applyTabletopAction(next.session, actor, {
            op: "draw_card",
            deck_id: "main",
            req_id: reqId,
            expected_rev: prevRev,
          });
          next.lastReqId = r.ok ? reqId : s.lastReqId;
          next.lastActor = r.ok ? actor : s.lastActor;
          next.lastOpOk = r.ok;
          next.lastOpReplayed = Boolean((r as { replayed?: boolean }).replayed);
          next.lastExpectedRevDelta = r.ok && !next.lastOpReplayed ? 1 : 0;
          return next;
        },
      },
      {
        name: "play_card_face_up",
        enabled: (s) => s.session.status === "playing" && s.session.seats[s.session.turn_seat_idx]!.hand.length > 0,
        execute: (s, path) => {
          const next = cloneTabletopState(s);
          const seat = next.session.seats[next.session.turn_seat_idx]!;
          const reqId = `play_u_d${path.length}`;
          const prevRev = next.session.rev;
          const r = applyTabletopAction(next.session, seat.fp_id, {
            op: "play_card",
            card_uid: seat.hand[0]!.card_uid,
            face_up: true,
            req_id: reqId,
            expected_rev: prevRev,
          });
          next.lastReqId = r.ok ? reqId : s.lastReqId;
          next.lastActor = r.ok ? seat.fp_id : s.lastActor;
          next.lastOpOk = r.ok;
          next.lastOpReplayed = Boolean((r as { replayed?: boolean }).replayed);
          next.lastExpectedRevDelta = r.ok && !next.lastOpReplayed ? 1 : 0;
          return next;
        },
      },
      {
        name: "play_card_face_down",
        enabled: (s) => s.session.status === "playing" && s.session.seats[s.session.turn_seat_idx]!.hand.length > 0,
        execute: (s, path) => {
          const next = cloneTabletopState(s);
          const seat = next.session.seats[next.session.turn_seat_idx]!;
          const reqId = `play_d_d${path.length}`;
          const prevRev = next.session.rev;
          const r = applyTabletopAction(next.session, seat.fp_id, {
            op: "play_card",
            card_uid: seat.hand[0]!.card_uid,
            face_up: false,
            req_id: reqId,
            expected_rev: prevRev,
          });
          next.lastReqId = r.ok ? reqId : s.lastReqId;
          next.lastActor = r.ok ? seat.fp_id : s.lastActor;
          next.lastOpOk = r.ok;
          next.lastOpReplayed = Boolean((r as { replayed?: boolean }).replayed);
          next.lastExpectedRevDelta = r.ok && !next.lastOpReplayed ? 1 : 0;
          return next;
        },
      },
      {
        name: "end_turn",
        enabled: (s) => s.session.status === "playing",
        execute: (s, path) => {
          const next = cloneTabletopState(s);
          const actor = next.session.seats[next.session.turn_seat_idx]!.fp_id;
          const reqId = `end_d${path.length}`;
          const prevRev = next.session.rev;
          const r = applyTabletopAction(next.session, actor, {
            op: "end_turn",
            req_id: reqId,
            expected_rev: prevRev,
          });
          next.lastReqId = r.ok ? reqId : s.lastReqId;
          next.lastActor = r.ok ? actor : s.lastActor;
          next.lastOpOk = r.ok;
          next.lastOpReplayed = Boolean((r as { replayed?: boolean }).replayed);
          next.lastExpectedRevDelta = r.ok && !next.lastOpReplayed ? 1 : 0;
          return next;
        },
      },
      {
        name: "replay_last_req",
        enabled: (s) => s.lastReqId.length > 0 && s.lastActor.length > 0,
        execute: (s) => {
          const next = cloneTabletopState(s);
          const r = applyTabletopAction(next.session, next.lastActor, {
            op: "end_turn",
            req_id: next.lastReqId,
            expected_rev: Math.max(0, next.session.rev - 1),
          });
          next.lastOpOk = r.ok;
          next.lastOpReplayed = Boolean((r as { replayed?: boolean }).replayed);
          next.lastExpectedRevDelta = 0;
          return next;
        },
      },
      {
        name: "stale_expected_rev",
        enabled: (s) => s.session.rev > 0,
        execute: (s, path) => {
          const next = cloneTabletopState(s);
          const actor = next.session.seats[next.session.turn_seat_idx]!.fp_id;
          const r = applyTabletopAction(next.session, actor, {
            op: "end_turn",
            req_id: `stale_d${path.length}`,
            expected_rev: next.session.rev - 1,
          });
          next.lastOpOk = r.ok;
          next.lastOpReplayed = false;
          next.lastExpectedRevDelta = 0;
          return next;
        },
      },
      {
        name: "out_of_turn_draw",
        enabled: (s) => s.session.status === "playing",
        execute: (s, path) => {
          const next = cloneTabletopState(s);
          const otherIdx = (next.session.turn_seat_idx + 1) % next.session.seats.length;
          const actor = next.session.seats[otherIdx]!.fp_id;
          const r = applyTabletopAction(next.session, actor, {
            op: "draw_card",
            deck_id: "main",
            req_id: `oot_d${path.length}`,
            expected_rev: next.session.rev,
          });
          next.lastOpOk = r.ok;
          next.lastOpReplayed = false;
          next.lastExpectedRevDelta = 0;
          return next;
        },
      },
      {
        name: "invalid_play_card_rollback",
        enabled: (s) => {
          const otherIdx = (s.session.turn_seat_idx + 1) % s.session.seats.length;
          return s.session.status === "playing" && s.session.seats[otherIdx]!.hand.length > 0;
        },
        execute: (s, path) => {
          const next = cloneTabletopState(s);
          const actor = next.session.seats[next.session.turn_seat_idx]!.fp_id;
          const otherIdx = (next.session.turn_seat_idx + 1) % next.session.seats.length;
          const stolenUid = next.session.seats[otherIdx]!.hand[0]!.card_uid;
          const r = applyTabletopAction(next.session, actor, {
            op: "play_card",
            card_uid: stolenUid,
            face_up: true,
            req_id: `bad_play_d${path.length}`,
            expected_rev: next.session.rev,
          });
          next.lastOpOk = r.ok;
          next.lastOpReplayed = false;
          next.lastExpectedRevDelta = 0;
          return next;
        },
      },
    ];

    const invariants: StateGraphInvariant<TabletopModelState>[] = [
      {
        name: "card_conservation_and_uniqueness",
        check: (s) => {
          const seen = new Set<string>();
          const pushCard = (uid: string) => {
            if (seen.has(uid)) return `duplicate card_uid=${uid}`;
            seen.add(uid);
            return null;
          };
          for (const seat of s.session.seats) {
            for (const c of seat.hand) {
              const e = pushCard(c.card_uid);
              if (e) return e;
            }
          }
          for (const d of Object.values(s.session.decks)) {
            for (const c of d.draw_pile) {
              const e = pushCard(c.card_uid);
              if (e) return e;
            }
            for (const c of d.discard_pile) {
              const e = pushCard(c.card_uid);
              if (e) return e;
            }
          }
          for (const c of s.session.table_cards) {
            const e = pushCard(c.card_uid);
            if (e) return e;
          }
          if (seen.size !== totalCards) {
            return `card count drifted: got ${seen.size}, expected ${totalCards}`;
          }
          return null;
        },
      },
      {
        name: "rev_monotonic_and_idempotent",
        check: (s, prev, action) => {
          if (!prev) return null;
          const delta = s.session.rev - prev.session.rev;
          if (delta !== s.lastExpectedRevDelta) {
            return `action=${action} expected rev delta=${s.lastExpectedRevDelta}, got ${delta} (ok=${String(s.lastOpOk)} replayed=${String(s.lastOpReplayed)})`;
          }
          if (action === "replay_last_req" && (!s.lastOpOk || !s.lastOpReplayed)) {
            return `replay_last_req did not replay cleanly: ok=${String(s.lastOpOk)} replayed=${String(s.lastOpReplayed)}`;
          }
          if ((action === "stale_expected_rev" || action === "out_of_turn_draw" || action === "invalid_play_card_rollback") && s.lastOpOk) {
            return `${action} unexpectedly succeeded!`;
          }
          return null;
        },
      },
      {
        name: "spectator_and_cross_seat_privacy",
        check: (s) => {
          const vs = buildViewFor(s.session, TT_SPEC);
          const v0 = buildViewFor(s.session, TT_P1);
          const v1 = buildViewFor(s.session, TT_P2);
          const deckDrawUids = s.session.decks.main?.draw_pile.map((c) => c.card_uid) ?? [];
          const hiddenTableCards = s.session.table_cards.filter((c) => !c.revealed);

          const vsJson = JSON.stringify(vs);
          const v0NoHand = JSON.stringify({ ...v0, my_hand: [] });
          const v1NoHand = JSON.stringify({ ...v1, my_hand: [] });

          // No deck card order or unrevealed deck card UIDs anywhere
          if (Array.isArray((vs.decks.main as Record<string, unknown> | undefined)?.cards)) {
            return "spectator deck view exposed raw cards array";
          }
          for (const uid of deckDrawUids) {
            if (vsJson.includes(uid)) return `spectator saw deck card ${uid}`;
            if (v0NoHand.includes(uid)) return `seat 0 saw deck card ${uid}`;
            if (v1NoHand.includes(uid)) return `seat 1 saw deck card ${uid}`;
          }

          // No cross-seat or spectator hand leaks
          for (const c of s.session.seats[0]!.hand) {
            if (vsJson.includes(c.card_uid)) return `spectator saw seat 0 hand card ${c.card_uid}`;
            if (v1NoHand.includes(c.card_uid)) return `seat 1 saw seat 0 hand card ${c.card_uid}`;
          }
          for (const c of s.session.seats[1]!.hand) {
            if (vsJson.includes(c.card_uid)) return `spectator saw seat 1 hand card ${c.card_uid}`;
            if (v0NoHand.includes(c.card_uid)) return `seat 0 saw seat 1 hand card ${c.card_uid}`;
          }

          // No hidden face-down table card template/label leak to spectator or non-owner
          for (const tc of hiddenTableCards) {
            const specCard = vs.table_cards.find((c) => c.card_uid === tc.card_uid) as Record<string, unknown> | undefined;
            if (!specCard || specCard.revealed !== false || "template_id" in specCard || "label" in specCard) {
              return `spectator saw hidden table card ${tc.card_uid}: ${JSON.stringify(specCard)}`;
            }
            const otherView = tc.owner_seat_id === 0 ? v1 : v0;
            const otherCard = otherView.table_cards.find((c) => c.card_uid === tc.card_uid) as Record<string, unknown> | undefined;
            if (!otherCard || otherCard.revealed !== false || "template_id" in otherCard || "label" in otherCard) {
              return `other seat saw hidden table card ${tc.card_uid}: ${JSON.stringify(otherCard)}`;
            }
          }

          // Deck count matches live draw pile
          if (vs.deck_counts.main !== deckDrawUids.length) {
            return `spectator deck_counts mismatch: ${vs.deck_counts.main} != ${deckDrawUids.length}`;
          }
          return null;
        },
      },
    ];

    const result = exploreStateGraph<TabletopModelState>({
      initialState: initial,
      canonicalKey: tabletopCanonicalKey,
      actions,
      invariants,
      maxDepth: 7,
      maxStates: 1500,
    });

    console.info(
      `[BFS State Graph B - tabletop_engine] ok=${result.ok} states=${result.statesExplored} transitions=${result.transitionsExplored} deduped=${result.duplicatesSkipped} maxDepth=${result.maxDepthReached} truncated=${result.truncatedByCap}`,
    );
    expect(result.statesExplored).toBeGreaterThanOrEqual(80);
    expect(result.ok, JSON.stringify(result.violation)).toBe(true);
  });
});
