import { describe, expect, it } from "vitest";
import { verifyAuthHandshake } from "../../src/crypto";
import {
  DEFAULT_HARBOR_SPAWN,
  checkDropTileAllowed,
  checkFurniturePlacementBounds,
  isHarborOceanTile,
} from "../../src/harbor_map_bounds";
import workerEntry from "../../src/index";
import { LobbyDO } from "../../src/lobby_do";
import {
  type Env,
  HARBOR_UTC_OFFSET_SEC,
  HARBOR_WEATHER_SEED,
  MAX_ATTACHMENT_BYTES,
  type WsAttachment,
} from "../../src/protocol";
import { RoomDO, type RoomDOOptions, serializeAttachmentChecked } from "../../src/room_do";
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

interface ConnectedPeer {
  id: TestIdentity;
  client: FakeWebSocket;
  server: FakeWebSocket;
  welcome: Record<string, unknown>;
}

function createRoomHarness(opts?: {
  roomId?: string;
  envOverrides?: Partial<Env>;
  roomOptions?: Partial<RoomDOOptions>;
  staleShardTtlMs?: number;
}) {
  let now = 1_766_600_000_000;
  const roomId = opts?.roomId ?? "pub-1";

  const lobbyState = new FakeDurableObjectState();
  const lobby = new LobbyDO(lobbyState.asDurableObjectState(), (opts?.envOverrides ?? {}) as Env, {
    nowFn: () => now,
    staleShardTtlMs: opts?.staleShardTtlMs,
  });

  const roomState = new FakeDurableObjectState();
  let activeRoom!: RoomDO;
  const env: Env = {
    LOBBY: createFakeNamespace(() => lobby),
    ROOM: createFakeNamespace(() => activeRoom),
    MAX_CONNS_PER_IP: "4",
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

  async function openSocket(ip = "127.0.0.1", extraHeaders?: Record<string, string>) {
    lastClientWs = null;
    lastServerWs = null;
    const req = new Request(`https://harbor.test/ws/${roomId}`, {
      headers: {
        Upgrade: "websocket",
        "CF-Connecting-IP": ip,
        "x-harbor-room-id": roomId,
        ...(extraHeaders ?? {}),
      },
    });
    const res = await activeRoom.fetch(req);
    return {
      status: res.status,
      res,
      client: lastClientWs as FakeWebSocket | null,
      server: lastServerWs as FakeWebSocket | null,
    };
  }

  async function sendFrom(server: FakeWebSocket, payload: Record<string, unknown>) {
    await activeRoom.webSocketMessage(server as unknown as WebSocket, JSON.stringify(payload));
  }

  async function connectPeer(
    identity: TestIdentity,
    optsPeer?: {
      ip?: string;
      name?: string;
      home?: string;
      title?: string;
      is_lake?: boolean;
      appearance_hash?: string;
      profile?: Record<string, unknown>;
      cx?: number;
      cz?: number;
    },
  ): Promise<ConnectedPeer> {
    const opened = await openSocket(optsPeer?.ip ?? "127.0.0.1");
    expect(opened.status).toBe(200);
    const client = opened.client!;
    const server = opened.server!;
    const hello = await buildHelloMessage(identity, roomId, {
      ts_ms: now,
      name: optsPeer?.name ?? "麦麦",
      home: optsPeer?.home ?? "青草岛",
      title: optsPeer?.title ?? "旅人",
      is_lake: optsPeer?.is_lake ?? false,
      appearance_hash: optsPeer?.appearance_hash ?? "",
      profile: optsPeer?.profile,
      cx: optsPeer?.cx,
      cz: optsPeer?.cz,
    });
    await sendFrom(server, hello);
    await roomState.flushWaitUntil();

    const msgs = client.drainJson();
    const welcome = msgs.find((m) => m.t === "welcome");
    expect(welcome).toBeDefined();
    return { id: identity, client, server, welcome: welcome! };
  }

  return {
    roomId,
    get room() {
      return activeRoom;
    },
    env,
    roomState,
    lobby,
    lobbyState,
    openSocket,
    sendFrom,
    connectPeer,
    /** Simulates Cloudflare DO Hibernation eviction + fresh instance wakeup over the same SQLite + sockets! */
    simulateHibernationWakeup(overrideOpts?: Partial<RoomDOOptions>) {
      activeRoom = makeRoom(overrideOpts);
      return activeRoom;
    },
    advanceMs(ms: number) {
      now += ms;
    },
    getNow: () => now,
  };
}

describe("RoomDO protocol, security, earshot culling, grace reconnect & Phase 4 atomicity", () => {
  it("enforces serializeAttachment strictly < 1800 bytes even under worst-case multi-byte UTF-8 profiles", () => {
    const [, server] = createFakeWebSocketPair();
    const worstAtt: WsAttachment = {
      fp: "hb_0123456789abcdef",
      nm: "一二三四五六七八九十一二三四五六七八九十一二三四", // 24 CJK chars = 72 bytes
      hm: "海风松林溪潭港湾家园岛屿海风松林溪潭港湾家园岛屿", // 24 CJK chars = 72 bytes
      tl: "海港垂钓大师与木作工匠称号一二三四五六七八九十一二三四五六七八九十",
      lk: true,
      ah: "a".repeat(64),
      pf: {
        hemisphere: "north",
        fruit: "orange",
        hair: "carrot_bob_long_style",
        accent: "#E65C4E",
        motto: "一二三四五六七八九十一二三四五六七八九十一二三四",
        extra1: "val".repeat(10),
        extra2: "val".repeat(10),
        extra3: "val".repeat(10),
      },
      cx: 111.99,
      cz: 95.99,
      tx: 111.99,
      tz: 95.99,
      st: "furn:f_1234567890ab:seat_0_bench_extended_id",
      um: "umbrella_sakura_parasol_deluxe",
      tl_id: "fishing_rod_bamboo_golden",
      ip: "2001:0db8:85a3:0000:0000:8a2e:0370:7334",
      act_ms: 1_766_600_000_000,
    };

    const bytes = serializeAttachmentChecked(server as unknown as WebSocket, worstAtt);
    expect(bytes).toBeLessThan(MAX_ATTACHMENT_BYTES);
    expect(server.maxAttachmentBytes).toBeLessThan(1800);
  });

  it("enforces per-IP concurrent connection cap (4) and allows loopback bypass ONLY when ALLOW_LOCAL_MULTI_CLIENT=1", async () => {
    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "0" } });

    // 4 connections from same IP succeed, 5th returns 429
    for (let i = 0; i < 4; i++) {
      const r = await h.openSocket("203.0.113.5");
      expect(r.status).toBe(200);
    }
    const fifth = await h.openSocket("203.0.113.5");
    expect(fifth.status).toBe(429);
    expect(((await fifth.res.json()) as Record<string, unknown>).error).toBe("ip_connection_limit");

    // Different IP still succeeds
    const otherIp = await h.openSocket("203.0.113.6");
    expect(otherIp.status).toBe(200);

    // With ALLOW_LOCAL_MULTI_CLIENT=1: 127.0.0.1 bypasses cap, but non-loopback STILL enforces cap of 4!
    const hLocal = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    for (let i = 0; i < 6; i++) {
      expect((await hLocal.openSocket("127.0.0.1")).status).toBe(200);
    }
    for (let i = 0; i < 4; i++) {
      expect((await hLocal.openSocket("198.51.100.42")).status).toBe(200);
    }
    expect((await hLocal.openSocket("198.51.100.42")).status).toBe(429);
  });

  it("delivers deterministic UTC+8 weather welcome, enforces spatial 14.0-tile earshot culling, and applies rate limits with 0 SQLite writes on move/say/fish", async () => {
    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    const [idA, idB, idC] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    const alice = await h.connectPeer(idA, { name: "麦麦", cx: 50, cz: 50 });
    const bob = await h.connectPeer(idB, { name: "阿树", cx: 64, cz: 50 }); // exact 14.0 tiles away (in earshot!)
    const carol = await h.connectPeer(idC, { name: "小风", cx: 64.1, cz: 50 }); // 14.1 tiles away (out of earshot!)

    // Verify deterministic UTC+8 + weather_seed handshake
    expect(alice.welcome.utc_offset_sec).toBe(HARBOR_UTC_OFFSET_SEC);
    expect(alice.welcome.weather_seed).toBe(HARBOR_WEATHER_SEED);
    expect(alice.welcome.resumed).toBe(false);

    // Drain join notifications
    alice.client.drainJson();
    bob.client.drainJson();
    carol.client.drainJson();

    const writesBeforeHotPath = h.roomState.sql.writeStatements;

    // Alice speaks with embedded newline/control chars -> stripped cleanly
    await h.sendFrom(alice.server, {
      t: "say",
      text: "你好海港！\n今天一起钓鱼吗？\x07",
      target_fp: bob.id.fp_id,
      gen: 3,
    });

    const aliceMsgs = alice.client.drainJson();
    const bobMsgs = bob.client.drainJson();
    const carolRaw = carol.client.drainRaw();

    // Sender & Bob (14.0 tiles) receive full chat
    expect(aliceMsgs).toHaveLength(1);
    expect(aliceMsgs[0]?.t).toBe("chat");
    expect(aliceMsgs[0]?.text).toBe("你好海港！ 今天一起钓鱼吗？");
    expect(aliceMsgs[0]?.target_fp).toBe(bob.id.fp_id);
    expect(aliceMsgs[0]?.gen).toBe(3);

    expect(bobMsgs).toHaveLength(1);
    expect(bobMsgs[0]?.t).toBe("chat");
    expect(bobMsgs[0]?.text).toBe("你好海港！ 今天一起钓鱼吗？");

    // Carol (14.1 tiles) receives ONLY murmur — ZERO text leaked over the wire!
    expect(carolRaw).toHaveLength(1);
    expect(carolRaw[0]).not.toContain("你好海港");
    expect(carolRaw[0]).not.toContain("钓鱼");
    const carolMsg = JSON.parse(carolRaw[0]!) as Record<string, unknown>;
    expect(carolMsg).toEqual({
      t: "murmur",
      from_fp: alice.id.fp_id,
      cx: 50,
      cz: 50,
      ts_ms: h.getNow(),
    });
    expect("text" in carolMsg).toBe(false);

    // Oversized say (> 100 chars) rejected
    await h.sendFrom(bob.server, { t: "say", text: "字".repeat(101) });
    expect(bob.client.drainJson()[0]?.code).toBe("message_too_long");

    // Say token bucket: Alice already sent 1 (remaining 3), send 3 more -> ok, 5th -> rate_limited!
    for (let i = 0; i < 3; i++) {
      await h.sendFrom(alice.server, { t: "say", text: `burst ${i}` });
    }
    alice.client.drainJson();
    await h.sendFrom(alice.server, { t: "say", text: "burst overflow" });
    const rlSay = alice.client.drainJson();
    expect(rlSay[0]?.t).toBe("error");
    expect(rlSay[0]?.code).toBe("rate_limited");

    // After 2.0s refill, 1 more say succeeds
    h.advanceMs(2000);
    await h.sendFrom(alice.server, { t: "say", text: "after refill" });
    expect(alice.client.drainJson()[0]?.t).toBe("chat");

    // Move & Fish broadcast & action rate limit (<= 8/sec)
    bob.client.drainJson();
    for (let i = 0; i < 8; i++) {
      await h.sendFrom(alice.server, { t: "move", cx: 50 + i * 0.1, cz: 50, tx: 52, tz: 50 });
    }
    expect(alice.client.drainJson()).toHaveLength(0);
    await h.sendFrom(alice.server, { t: "move", cx: 51, cz: 50, tx: 52, tz: 50 });
    expect(alice.client.drainJson()[0]?.code).toBe("rate_limited");

    // Fish event broadcast
    h.advanceMs(1000);
    bob.client.drainJson();
    await h.sendFrom(alice.server, { t: "fish", phase: "catch", wx: 52, wz: 86, fish_id: "sea_bass", size_cm: 96.5 });
    const bobFish = bob.client.drainJson().find((m) => m.t === "peer_fish");
    expect(bobFish).toMatchObject({
      t: "peer_fish",
      fp_id: alice.id.fp_id,
      phase: "catch",
      fish_id: "sea_bass",
      size_cm: 96.5,
    });

    // Zero SQLite writes during move/say/fish/rate-limiting!
    expect(h.roomState.sql.writeStatements).toBe(writesBeforeHotPath);
  });

  it("supports 50s grace reconnect preserving position, seat, furniture & drops, alarm expiry cleanup, and immediate bye cleanup", async () => {
    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    const [idA, idB] = await Promise.all([generateTestIdentity(), generateTestIdentity()]);

    const alice = await h.connectPeer(idA, { name: "麦麦", home: "青草岛", cx: 40, cz: 40 });
    const bob = await h.connectPeer(idB, { name: "阿树", home: "松岚湖", cx: 42, cz: 40 });
    alice.client.drainJson();
    bob.client.drainJson();

    // Alice places a bench at open lawn (30, 50), sits on it, and drops a peach
    await h.sendFrom(alice.server, { t: "furn_place", item_id: "wood_bench", fp_w: 2, fp_d: 1, gx: 30, gz: 50, rot: 0 });
    const placed = alice.client.drainJson().find((m) => m.t === "furn_placed")!;
    const furnUid = (placed.furn as Record<string, unknown>).uid as string;
    const seatUid = `furn:${furnUid}:0`;

    await h.sendFrom(alice.server, { t: "state", seat_uid: seatUid, umbrella_id: "leaf_umbrella" });
    await h.sendFrom(alice.server, { t: "item_drop", client_drop_id: "drop_peach_1", item: { id: "peach", qty: 1 }, gx: 40, gz: 42 });
    const dropMsg = alice.client.drainJson().find((m) => m.t === "drop_spawned")!;
    const dropUid = (dropMsg.drop as Record<string, unknown>).drop_uid as string;
    bob.client.drainJson();

    // 1. Unexpected disconnect (no bye) -> enters 50s grace
    const disconnectAt = h.getNow();
    alice.server.close(1006, "network_drop");
    await h.room.webSocketClose(alice.server as unknown as WebSocket, 1006, "network_drop", false);
    await h.roomState.flushWaitUntil();

    const graceMsg = bob.client.drainJson().find((m) => m.t === "peer_grace");
    expect(graceMsg).toEqual({
      t: "peer_grace",
      fp_id: idA.fp_id,
      grace_until_ms: disconnectAt + 50_000,
    });
    expect(h.roomState.alarmAtMs).toBe(disconnectAt + 50_000);

    // 2. Reconnect within grace window (+30s) -> resumes in-place with seat, furniture & drop intact!
    h.advanceMs(30_000);
    const aliceResumed = await h.connectPeer(idA, { name: "麦麦", home: "青草岛", cx: 10, cz: 10 });
    expect(aliceResumed.welcome.resumed).toBe(true);
    const selfState = aliceResumed.welcome.self_state as Record<string, unknown>;
    expect(selfState.cx).toBe(40);
    expect(selfState.cz).toBe(40);
    expect(selfState.seat_uid).toBe(seatUid);
    expect(selfState.umbrella_id).toBe("leaf_umbrella");
    expect((aliceResumed.welcome.placed_furniture as unknown[]).length).toBe(1);
    expect((aliceResumed.welcome.ground_drops as unknown[]).length).toBe(1);
    expect(bob.client.drainJson().find((m) => m.t === "peer_resumed")).toBeDefined();

    // 3. Disconnect again and let 50s alarm expire -> cleans up furniture & unclaimed drop!
    aliceResumed.server.close(1006, "network_drop_2");
    await h.room.webSocketClose(aliceResumed.server as unknown as WebSocket, 1006, "network_drop_2", false);
    await h.roomState.flushWaitUntil();
    bob.client.drainJson();

    h.advanceMs(50_001);
    await h.room.alarm();
    await h.roomState.flushWaitUntil();

    const leftAfterAlarm = bob.client.drainJson().find((m) => m.t === "peer_left");
    expect(leftAfterAlarm).toEqual({
      t: "peer_left",
      fp_id: idA.fp_id,
      removed_furn_uids: [furnUid],
      removed_drop_uids: [dropUid],
    });

    // 4. Explicit bye: immediately returns unclaimed drop & removes furniture without grace
    const aliceFresh = await h.connectPeer(idA, { name: "麦麦", home: "青草岛", cx: 40, cz: 40 });
    expect(aliceFresh.welcome.resumed).toBe(false);
    bob.client.drainJson();

    await h.sendFrom(aliceFresh.server, { t: "furn_place", item_id: "camp_stool", gx: 28, gz: 50 });
    const furn2Uid = ((aliceFresh.client.drainJson().find((m) => m.t === "furn_placed")!.furn) as Record<string, unknown>).uid as string;
    await h.sendFrom(aliceFresh.server, { t: "item_drop", client_drop_id: "escrow_apple_9", item: { id: "apple", qty: 1 }, gx: 41, gz: 41 });
    const drop2Uid = ((aliceFresh.client.drainJson().find((m) => m.t === "drop_spawned")!.drop) as Record<string, unknown>).drop_uid as string;
    bob.client.drainJson();

    await h.sendFrom(aliceFresh.server, { t: "bye" });
    await h.roomState.flushWaitUntil();

    const byeAck = aliceFresh.client.drainJson().find((m) => m.t === "bye_ack");
    expect(byeAck).toEqual({
      t: "bye_ack",
      returned_drop_ids: ["escrow_apple_9"],
      removed_furn_uids: [furn2Uid],
      removed_drop_uids: [drop2Uid],
    });
    expect(aliceFresh.client.closed).toBe(true);
    expect(aliceFresh.client.closeCode).toBe(1000);

    const bobLeft = bob.client.drainJson().find((m) => m.t === "peer_left");
    expect(bobLeft).toEqual({
      t: "peer_left",
      fp_id: idA.fp_id,
      removed_furn_uids: [furn2Uid],
      removed_drop_uids: [drop2Uid],
    });
  });

  it("enforces <= 2 furniture, no-place pier/road guard, co-sit ownership rules, banned drops, and concurrent atomic item_claim (0 G signed gift)", async () => {
    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    const [idA, idB, idC] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    const alice = await h.connectPeer(idA, { name: "麦麦", home: "青草岛", cx: 30, cz: 45 });
    const bob = await h.connectPeer(idB, { name: "阿树", home: "松岚湖", cx: 31, cz: 45 });
    const carol = await h.connectPeer(idC, { name: "小风", home: "暖湾岛", cx: 32, cz: 45 });
    alice.client.drainJson();
    bob.client.drainJson();
    carol.client.drainJson();

    // No-place pier berth & main plaza arterial road rejected
    await h.sendFrom(alice.server, { t: "furn_place", item_id: "chair", gx: 48, gz: 82 }); // west_pier_berth
    expect(alice.client.drainJson()[0]?.code).toBe("no_place_zone");

    await h.sendFrom(alice.server, { t: "furn_place", item_id: "chair", gx: 55, gz: 60 }); // main_plaza_arterial_ns
    expect(alice.client.drainJson()[0]?.code).toBe("no_place_zone");

    // Place 2 valid furniture items -> 3rd rejected by furn_limit_reached
    await h.sendFrom(alice.server, { t: "furn_place", item_id: "diy_bench", fp_w: 2, fp_d: 1, gx: 24, gz: 46, rot: 0 });
    const furn1Uid = ((alice.client.drainJson().find((m) => m.t === "furn_placed")!.furn) as Record<string, unknown>).uid as string;
    bob.client.drainJson();
    carol.client.drainJson();

    // Colliding placement on (25, 46) rejected by tile_occupied
    await h.sendFrom(bob.server, { t: "furn_place", item_id: "stool", fp_w: 1, fp_d: 1, gx: 25, gz: 46, rot: 0 });
    expect(bob.client.drainJson()[0]?.code).toBe("tile_occupied");

    await h.sendFrom(alice.server, { t: "furn_place", item_id: "lantern", fp_w: 1, fp_d: 1, gx: 28, gz: 46, rot: 0 });
    expect(alice.client.drainJson()[0]?.t).toBe("furn_placed");
    bob.client.drainJson();
    carol.client.drainJson();

    await h.sendFrom(alice.server, { t: "furn_place", item_id: "extra_chair", fp_w: 1, fp_d: 1, gx: 30, gz: 46, rot: 0 });
    expect(alice.client.drainJson()[0]?.code).toBe("furn_limit_reached");

    // Bob CAN sit on Alice's bench; Carol CANNOT double-sit same seat_uid; Bob CANNOT stow Alice's bench
    const seat0 = `furn:${furn1Uid}:0`;
    await h.sendFrom(bob.server, { t: "state", seat_uid: seat0 });
    expect(bob.client.drainJson().find((m) => m.t === "state_ack")?.seat_uid).toBe(seat0);
    alice.client.drainJson();
    carol.client.drainJson();

    await h.sendFrom(carol.server, { t: "state", seat_uid: seat0 });
    expect(carol.client.drainJson()[0]?.code).toBe("seat_occupied");

    await h.sendFrom(bob.server, { t: "furn_stow", uid: furn1Uid });
    expect(bob.client.drainJson()[0]?.code).toBe("not_owner");

    // When Alice stows bench, Bob is automatically unseated (receiving state_ack) and others get peer_state
    bob.client.drainJson();
    carol.client.drainJson();
    await h.sendFrom(alice.server, { t: "furn_stow", uid: furn1Uid });
    const bobStowMsgs = bob.client.drainJson();
    expect(bobStowMsgs.find((m) => m.t === "furn_stowed")).toMatchObject({ uid: furn1Uid, owner_fp: idA.fp_id });
    expect(bobStowMsgs.find((m) => m.t === "state_ack")).toMatchObject({ seat_uid: "" });
    expect(carol.client.drainJson().find((m) => m.t === "peer_state")).toMatchObject({ fp_id: idB.fp_id, seat_uid: "" });
    alice.client.drainJson();

    // Banned currency / voucher / pass / kit drops rejected
    for (const bannedId of [
      "bell_bag",
      "bell_bag_1000",
      "bells_bag_99k",
      "bell_voucher",
      "coins_voucher",
      "nook_miles_ticket",
      "harbor_pass",
      "camp_tent_kit",
      "partner_cabin_kit",
    ]) {
      h.advanceMs(1000);
      await h.sendFrom(alice.server, { t: "item_drop", item: { id: bannedId, qty: 1 }, gx: 30, gz: 45 });
      expect(alice.client.drainJson()[0]?.code).toBe("banned_drop_item");
    }

    // Valid item drop + concurrent claim race between Bob and Carol
    h.advanceMs(5000);
    bob.client.drainJson();
    carol.client.drainJson();
    await h.sendFrom(alice.server, {
      t: "item_drop",
      client_drop_id: "drop_fish_77",
      item: { id: "red_snapper", qty: 1, meta: { size_cm: 52.4 } },
      gx: 30,
      gz: 45,
    });
    const spawned = alice.client.drainJson().find((m) => m.t === "drop_spawned")!;
    const dropUid = (spawned.drop as Record<string, unknown>).drop_uid as string;
    bob.client.drainJson();
    carol.client.drainJson();

    await Promise.all([
      h.sendFrom(bob.server, { t: "item_claim", drop_uid: dropUid }),
      h.sendFrom(carol.server, { t: "item_claim", drop_uid: dropUid }),
    ]);

    const bobRes = bob.client.drainJson();
    const carolRes = carol.client.drainJson();
    const aliceRes = alice.client.drainJson();

    // Exactly 1 claimer wins and 1 gets already_claimed
    const bobErrors = bobRes.filter((m) => m.t === "error" && m.code === "already_claimed");
    const carolErrors = carolRes.filter((m) => m.t === "error" && m.code === "already_claimed");
    expect(bobErrors.length + carolErrors.length).toBe(1);

    const claimBroadcast = aliceRes.find((m) => m.t === "drop_claimed");
    expect(claimBroadcast).toBeDefined();
    expect(claimBroadcast?.drop_uid).toBe(dropUid);
    expect(claimBroadcast?.client_drop_id).toBe("drop_fish_77");
    expect(claimBroadcast?.owner_fp).toBe(idA.fp_id);
    expect(claimBroadcast?.reclaimed).toBe(false);
    expect([idB.fp_id, idC.fp_id]).toContain(claimBroadcast?.claimer_fp);

    const granted = claimBroadcast?.granted_item as Record<string, unknown>;
    expect(granted.id).toBe("red_snapper");
    expect(granted.meta).toEqual({
      size_cm: 52.4,
      harbor_gift: true,
      gift_from_fp: idA.fp_id,
      gift_from_name: "麦麦",
      gift_from_home: "青草岛",
      sell_price_override: 0,
    });

    // Owner self-reclaim returns original item unmodified (reclaimed: true)
    h.advanceMs(5000);
    await h.sendFrom(alice.server, {
      t: "item_drop",
      client_drop_id: "drop_self_1",
      item: { id: "diy_chair", qty: 1, meta: { custom: true } },
      gx: 30,
      gz: 45,
    });
    const dropSelfUid = ((alice.client.drainJson().find((m) => m.t === "drop_spawned")!.drop) as Record<string, unknown>).drop_uid as string;
    await h.sendFrom(alice.server, { t: "item_claim", drop_uid: dropSelfUid });
    const selfClaim = alice.client.drainJson().find((m) => m.t === "drop_claimed")!;
    expect(selfClaim.reclaimed).toBe(true);
    expect(selfClaim.granted_item).toEqual({ id: "diy_chair", qty: 1, meta: { custom: true } });

    // Max 5 active unclaimed drops per player; 6th rejected with drop_limit_reached
    for (let i = 0; i < 5; i++) {
      h.advanceMs(1000);
      await h.sendFrom(alice.server, { t: "item_drop", item: { id: `shell_${i}`, qty: 1 }, gx: 30 + i, gz: 45 });
      expect(alice.client.drainJson().find((m) => m.t === "drop_spawned")).toBeDefined();
    }
    h.advanceMs(1000);
    await h.sendFrom(alice.server, { t: "item_drop", item: { id: "shell_6", qty: 1 }, gx: 35, gz: 45 });
    expect(alice.client.drainJson()[0]?.code).toBe("drop_limit_reached");
  });

  it("enforces P1-4 strict drop payload whitelist, control-char/qty/category rejection, price stripping & 5-tile proximity guard", async () => {
    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    const [idA, idB] = await Promise.all([generateTestIdentity(), generateTestIdentity()]);

    const alice = await h.connectPeer(idA, { name: "麦麦", home: "青草岛", cx: 30, cz: 45 });
    const bob = await h.connectPeer(idB, { name: "阿树", home: "松岚湖", cx: 40, cz: 45 }); // 10 tiles away (> 5.0)
    alice.client.drainJson();
    bob.client.drainJson();

    // Control-char smuggling "\x00bells_bag" & whitespace rejected (never stripped!)
    for (const smuggledId of ["\x00bells_bag", "bells_bag\n", " apple", "bad item!"]) {
      h.advanceMs(1000);
      await h.sendFrom(alice.server, { t: "item_drop", item: { id: smuggledId, qty: 1 }, gx: 30, gz: 45 });
      expect(alice.client.drainJson()[0]?.code).toBe("invalid_item");
    }

    // Banned categories "ticket" & "kit" rejected
    for (const bannedCat of ["ticket", "kit", "currency"]) {
      h.advanceMs(1000);
      await h.sendFrom(alice.server, { t: "item_drop", item: { id: "harbor_item", category: bannedCat, qty: 1 }, gx: 30, gz: 45 });
      expect(alice.client.drainJson()[0]?.code).toBe("banned_drop_item");
    }

    // Invalid quantities (0, negative, float, > 99) rejected
    for (const badQty of [0, -3, 1.5, 100]) {
      h.advanceMs(1000);
      await h.sendFrom(alice.server, { t: "item_drop", item: { id: "peach", qty: badQty }, gx: 30, gz: 45 });
      expect(alice.client.drainJson()[0]?.code).toBe("invalid_item_qty");
    }

    // Invalid bp_hash rejected
    h.advanceMs(1000);
    await h.sendFrom(alice.server, { t: "item_drop", item: { id: "diy_stool", bp_hash: "not-a-sha256" }, gx: 30, gz: 45 });
    expect(alice.client.drainJson()[0]?.code).toBe("invalid_bp_hash");

    // Drop > 5.0 tiles away rejected with too_far; drop inside main road rejected with no_place_zone
    h.advanceMs(1000);
    await h.sendFrom(alice.server, { t: "item_drop", item: { id: "peach", qty: 1 }, gx: 36, gz: 45 });
    expect(alice.client.drainJson()[0]?.code).toBe("too_far");

    // Move Alice next to plaza_ns_artery (x=54..58, z=56..64) and try dropping onto road
    await h.sendFrom(alice.server, { t: "move", cx: 52, cz: 58, tx: 52, tz: 58 });
    h.advanceMs(1000);
    await h.sendFrom(alice.server, { t: "item_drop", item: { id: "peach", qty: 1 }, gx: 55, gz: 58 });
    expect(alice.client.drainJson()[0]?.code).toBe("no_place_zone");

    // Banned tailor_kit drop rejected
    h.advanceMs(1000);
    await h.sendFrom(alice.server, { t: "item_drop", item: { id: "tailor_kit", qty: 1 }, gx: 51, gz: 58 });
    expect(alice.client.drainJson()[0]?.code).toBe("banned_drop_item");

    // Move Alice back to (30, 45) and drop item with attacker-forged top-level & meta price/gift fields
    await h.sendFrom(alice.server, { t: "move", cx: 30, cz: 45, tx: 30, tz: 45 });
    h.advanceMs(1000);
    bob.client.drainJson();
    await h.sendFrom(alice.server, {
      t: "item_drop",
      client_drop_id: "forged_drop_1",
      item: {
        id: "Sea_Bass",
        qty: 2,
        sell_price: 999_999,
        bells_value: 500_000,
        sell_price_override: 88_888,
        meta: {
          size_cm: 95,
          sell_price: 999_999,
          sell_price_override: 77_777,
          harbor_gift: false,
          gift_from_name: "spoofed",
        },
      },
      gx: 31,
      gz: 45,
    });

    const spawned = alice.client.drainJson().find((m) => m.t === "drop_spawned")!;
    const dropObj = spawned.drop as Record<string, unknown>;
    const dropUid = dropObj.drop_uid as string;
    const spawnedItem = dropObj.item as Record<string, unknown>;
    expect(spawnedItem.id).toBe("sea_bass");
    expect(spawnedItem.qty).toBe(2);
    expect("sell_price" in spawnedItem).toBe(false);
    expect("bells_value" in spawnedItem).toBe(false);
    expect("sell_price_override" in spawnedItem).toBe(false);
    expect(spawnedItem.meta).toEqual({ size_cm: 95 });

    // Bob at (40, 45) is 9 tiles from (31, 45) -> remote claim REJECTED without deleting drop!
    bob.client.drainJson();
    await h.sendFrom(bob.server, { t: "item_claim", drop_uid: dropUid });
    expect(bob.client.drainJson()[0]?.code).toBe("too_far");

    // Bob walks to (34, 45) (3 tiles <= 5.0) and claims successfully with authoritative 0 G gift meta
    await h.sendFrom(bob.server, { t: "move", cx: 34, cz: 45, tx: 34, tz: 45 });
    h.advanceMs(1000);
    await h.sendFrom(bob.server, { t: "item_claim", drop_uid: dropUid });
    const claimed = bob.client.drainJson().find((m) => m.t === "drop_claimed")!;
    const granted = claimed.granted_item as Record<string, unknown>;
    expect("sell_price" in granted).toBe(false);
    expect("bells_value" in granted).toBe(false);
    expect(granted.meta).toEqual({
      size_cm: 95,
      harbor_gift: true,
      gift_from_fp: idA.fp_id,
      gift_from_name: "麦麦",
      gift_from_home: "青草岛",
      sell_price_override: 0,
    });
  });

  it("handles P1-2 concurrent hello races (double hello pipeline, disconnect mid-verify, disconnect vs reconnect alarm race) and P3-4 half-closed takeover", async () => {
    let releaseVerify!: () => void;
    let verifyEntered!: () => void;
    const gateEntered = new Promise<void>((r) => {
      verifyEntered = r;
    });
    const gateRelease = new Promise<void>((r) => {
      releaseVerify = r;
    });

    let gateEnabled = false;
    const h = createRoomHarness({
      envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" },
      roomOptions: {
        verifyAuthFn: async (input, nowMs) => {
          if (gateEnabled) {
            verifyEntered();
            await gateRelease;
          }
          return verifyAuthHandshake(input, nowMs);
        },
      },
    });
    const [idA, idB] = await Promise.all([generateTestIdentity(), generateTestIdentity()]);

    // Connect Alice online first
    const aliceOnline = await h.connectPeer(idA, { name: "麦麦", cx: 40, cz: 40 });
    const bob = await h.connectPeer(idB, { name: "阿树", cx: 42, cz: 40 });
    aliceOnline.client.drainJson();
    bob.client.drainJson();

    // 1. Pipelined double hello on same socket while verifyAuthHandshake is suspended
    gateEnabled = true;
    const sDup = await h.openSocket("127.0.0.1");
    const hello1 = await buildHelloMessage(idA, h.roomId, { ts_ms: h.getNow(), nonce: "pipe_nonce_1111" });
    const hello2 = await buildHelloMessage(idA, h.roomId, { ts_ms: h.getNow(), nonce: "pipe_nonce_2222" });

    // Disconnect during verifyAuthHandshake: must NOT kick aliceOnline or broadcast peer_joined!
    const p1 = h.sendFrom(sDup.server!, hello1);
    await gateEntered;
    // Send 2nd hello while 1st is in-flight -> immediately rejected with auth_in_progress!
    await h.sendFrom(sDup.server!, hello2);
    expect(sDup.client!.drainJson()[0]?.code).toBe("auth_in_progress");

    // Now close sDup mid-handshake BEFORE verifyAuthHandshake finishes
    sDup.server!.close(1006, "abort_mid_auth");
    await h.room.webSocketClose(sDup.server! as unknown as WebSocket, 1006, "abort_mid_auth", false);
    releaseVerify();
    await p1;

    // Online Alice was NEVER kicked and Bob got ZERO phantom peer_joined/peer_resumed!
    expect(aliceOnline.client.closed).toBe(false);
    expect(bob.client.drainJson()).toEqual([]);

    // 2. P3-4: Takeover survives half-closed old socket throwing on serializeAttachment
    gateEnabled = false;
    aliceOnline.server.throwOnSerialize = true;
    const aliceTakeover = await h.connectPeer(idA, { name: "麦麦", cx: 40, cz: 40 });
    expect(aliceTakeover.welcome.resumed).toBe(true);
    expect(aliceOnline.client.closed).toBe(true);
    expect(aliceOnline.client.closeCode).toBe(4001);

    // 3. P3-3: peer_grace & lobby upsert happen synchronously BEFORE await setAlarm() (zero race window!)
    // When Alice reconnects during setAlarm(), peer_grace is strictly ordered BEFORE peer_resumed
    // and coalesced LobbyDO report clears her grace_index entry!
    bob.client.drainJson();
    let reconnectedDuringAlarm = false;
    h.roomState.onSetAlarm = async () => {
      if (!reconnectedDuringAlarm) {
        reconnectedDuringAlarm = true;
        h.roomState.onSetAlarm = null;
        await h.connectPeer(idA, { name: "麦麦", cx: 40, cz: 40 });
      }
    };
    aliceTakeover.server.close(1006, "flake");
    await h.room.webSocketClose(aliceTakeover.server as unknown as WebSocket, 1006, "flake", false);
    await h.roomState.flushWaitUntil();

    const bobMsgs = bob.client.drainJson();
    const graceIdx = bobMsgs.findIndex((m) => m.t === "peer_grace");
    const resumedIdx = bobMsgs.findIndex((m) => m.t === "peer_resumed");
    expect(graceIdx).toBeGreaterThanOrEqual(0);
    expect(resumedIdx).toBeGreaterThan(graceIdx);
    const graceRowsInLobby = h.lobbyState.sql
      .exec("SELECT * FROM grace_index WHERE fp_id = ?", idA.fp_id)
      .toArray();
    expect(graceRowsInLobby).toEqual([]);
  });

  it("enforces P1-1 15-min Lobby keepalive heartbeat + deleteAlarm on empty, P2-2 hibernation-safe SQLite nonces & future skew, P2-3 10s unauth sweep & CF-Connecting-IP only, and P3-1 malformed URI 400", async () => {
    const h = createRoomHarness({
      envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "0" },
      staleShardTtlMs: 15 * 60 * 1000,
    });
    const [idA, idB] = await Promise.all([generateTestIdentity(), generateTestIdentity()]);

    // P3-1: Malformed URI encoding returns 400 invalid_room_id (never 500 URIError)
    const badUriWorker = await workerEntry.fetch(
      new Request("https://harbor.test/ws/%E0%A4%A", { headers: { Upgrade: "websocket" } }),
      h.env,
      { waitUntil: () => {}, passThroughOnException: () => {} } as unknown as ExecutionContext,
    );
    expect(badUriWorker.status).toBe(400);
    expect(((await badUriWorker.json()) as Record<string, unknown>).error).toBe("invalid_room_id");

    const badUriDo = await h.room.fetch(
      new Request("https://harbor.test/ws/%E0%A4%A", { headers: { Upgrade: "websocket" } }),
    );
    expect(badUriDo.status).toBe(400);

    // P2-3: X-Forwarded-For / X-Real-IP spoofing does NOT bypass per-IP cap of 4!
    const zombieSockets: FakeWebSocket[] = [];
    for (let i = 0; i < 4; i++) {
      const r = await h.openSocket("198.51.100.7", {
        "X-Forwarded-For": `10.0.0.${i + 1}`,
        "X-Real-IP": `10.0.1.${i + 1}`,
      });
      expect(r.status).toBe(200);
      zombieSockets.push(r.server!);
    }
    expect(
      (await h.openSocket("198.51.100.7", { "X-Forwarded-For": "127.0.0.1" })).status,
    ).toBe(429);

    // P2-3: After 10s, unauthenticated zombie sockets are automatically swept on next fetch()/alarm()
    expect(h.roomState.alarmAtMs).toBe(h.getNow() + 10_000);
    h.advanceMs(10_000);
    const freshAfterSweep = await h.openSocket("198.51.100.7");
    expect(freshAfterSweep.status).toBe(200);
    for (const z of zombieSockets) {
      expect(z.closed).toBe(true);
      expect(z.closeCode).toBe(4002);
    }

    // Authenticate with a future-skewed timestamp (+290s)
    const futureTs = h.getNow() + 290_000;
    const futureNonce = "future_skew_nonce_01";
    const futureHello = await buildHelloMessage(idA, h.roomId, {
      ts_ms: futureTs,
      nonce: futureNonce,
      name: "麦麦",
    });
    await h.sendFrom(freshAfterSweep.server!, futureHello);
    await h.roomState.flushWaitUntil();
    expect(freshAfterSweep.client!.drainJson().find((m) => m.t === "welcome")).toBeDefined();

    // P2-2: Simulate DO Hibernation wakeup + advance clock +310s (still inside futureTs ±300s window!)
    // SQLite used_nonces MUST still block replay after hibernation!
    h.simulateHibernationWakeup();
    h.advanceMs(310_000); // now = start + 310s, |now - futureTs| = 20s <= 300s
    const replayOpen = await h.openSocket("198.51.100.8");
    expect(replayOpen.status).toBe(200);
    await h.sendFrom(replayOpen.server!, futureHello);
    expect(replayOpen.client!.drainJson()[0]?.code).toBe("nonce_replayed");
    expect(replayOpen.client!.closed).toBe(true);

    // P1-1: Stay idle for 20 minutes across 5-minute alarm heartbeats (> 15-min LobbyDO stale TTL)
    // LobbyDO MUST keep pub-1 alive and accurately drop active_count to 0 after 5 min idle!
    for (let step = 0; step < 4; step++) {
      h.advanceMs(5 * 60 * 1000);
      await h.room.alarm();
      await h.roomState.flushWaitUntil();
    }
    const chRes = await h.lobby.fetch(new Request("https://lobby.internal/channels"));
    const chData = (await chRes.json()) as { channels: Array<Record<string, unknown>> };
    expect(chData.channels).toEqual([
      {
        channel_id: 1,
        room_id: "pub-1",
        display_label: "公共 1 线",
        count: 1,
        active_count: 0,
        cap: 24,
      },
    ]);
    expect(h.roomState.alarmAtMs).not.toBeNull();

    // When the last player leaves via bye, deleteAlarm() clears alarm completely (0 idle wakeups!)
    await h.sendFrom(freshAfterSweep.server!, { t: "bye" });
    await h.roomState.flushWaitUntil();
    expect(h.roomState.alarmAtMs).toBeNull();

    const chEmpty = (await (await h.lobby.fetch(new Request("https://lobby.internal/channels"))).json()) as {
      channels: unknown[];
    };
    expect(chEmpty.channels).toEqual([]);

    // Connect & clean up idB so linter knows idB was exercised cleanly
    const bob = await h.connectPeer(idB, { ip: "198.51.100.9" });
    await h.sendFrom(bob.server, { t: "bye" });
    await h.roomState.flushWaitUntil();
    expect(h.roomState.alarmAtMs).toBeNull();
  });

  it("enforces P1-3 expired grace reconnect before alarm() still obeys 24-player hard cap", async () => {
    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    const ids = await Promise.all(Array.from({ length: 25 }, () => generateTestIdentity()));

    const peers: ConnectedPeer[] = [];
    for (let i = 0; i < 24; i++) {
      peers.push(await h.connectPeer(ids[i]!, { name: `旅人${i}` }));
    }

    // Peer 0 enters grace (50s TTL)
    peers[0]!.server.close(1006, "drop");
    await h.room.webSocketClose(peers[0]!.server as unknown as WebSocket, 1006, "drop", false);
    await h.roomState.flushWaitUntil();

    // Advance past 50s grace WITHOUT firing alarm()!
    h.advanceMs(51_000);

    // Peer 24 joins as the 24th occupant (valid because Peer 0's grace expired)
    const peer24 = await h.connectPeer(ids[24]!, { name: "旅人24" });
    expect(peer24.welcome.resumed).toBe(false);

    // Now Peer 0 reconnects BEFORE alarm() runs: expired grace MUST be purged and Peer 0 rejected with 4008 room_full!
    // Also wipe LobbyDO shards to simulate a vanished shard and verify room_full self-heals LobbyDO so /match opens pub-2!
    h.lobbyState.sql.exec("DELETE FROM shards");
    h.advanceMs(15_000);
    const lateOpen = await h.openSocket("127.0.0.1");
    expect(lateOpen.status).toBe(200);
    const lateHello = await buildHelloMessage(ids[0]!, h.roomId, { ts_ms: h.getNow(), name: "旅人0" });
    await h.sendFrom(lateOpen.server!, lateHello);
    await h.roomState.flushWaitUntil();
    const lateMsgs = lateOpen.client!.drainJson();
    expect(lateMsgs[0]?.code).toBe("room_full");
    expect(lateOpen.client!.closed).toBe(true);
    expect(lateOpen.client!.closeCode).toBe(4008);

    const matchAfterFull = (await (
      await h.lobby.fetch(
        new Request("https://lobby.internal/match", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ mode: "auto" }),
        }),
      )
    ).json()) as Record<string, unknown>;
    expect(matchAfterFull.room_id).toBe("pub-2");
  });

  it("enforces 24-player hard cap (including grace seats) and rejects nonce replay", async () => {
    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    const ids = await Promise.all(Array.from({ length: 25 }, () => generateTestIdentity()));

    // Connect 24 peers (fills HARD_CAP = 24)
    const peers: ConnectedPeer[] = [];
    for (let i = 0; i < 24; i++) {
      peers.push(await h.connectPeer(ids[i]!, { name: `旅人${i}` }));
    }

    // 25th fresh peer rejected with room_full
    const extraOpen = await h.openSocket("127.0.0.1");
    expect(extraOpen.status).toBe(200);
    const extraHello = await buildHelloMessage(ids[24]!, h.roomId, { ts_ms: h.getNow() });
    await h.sendFrom(extraOpen.server!, extraHello);
    const extraMsgs = extraOpen.client!.drainJson();
    expect(extraMsgs[0]?.code).toBe("room_full");
    expect(extraOpen.client!.closed).toBe(true);
    expect(extraOpen.client!.closeCode).toBe(4008);

    // Put peer 0 into grace -> room still holds 24 seats (23 connected + 1 grace), so 25th is STILL rejected!
    peers[0]!.server.close(1006, "drop");
    await h.room.webSocketClose(peers[0]!.server as unknown as WebSocket, 1006, "drop", false);
    const extraOpen2 = await h.openSocket("127.0.0.1");
    const extraHello2 = await buildHelloMessage(ids[24]!, h.roomId, { ts_ms: h.getNow() });
    await h.sendFrom(extraOpen2.server!, extraHello2);
    expect(extraOpen2.client!.drainJson()[0]?.code).toBe("room_full");

    // Meanwhile peer 0 CAN resume into their reserved grace seat even at 24/24!
    const resumed0 = await h.connectPeer(ids[0]!, { name: "旅人0" });
    expect(resumed0.welcome.resumed).toBe(true);

    // Nonce replay check: re-sending exact same signed hello fails with nonce_replayed
    const fixedNonce = "replay_nonce_test_1234";
    const replayHello = await buildHelloMessage(ids[0]!, h.roomId, { ts_ms: h.getNow(), nonce: fixedNonce });
    const s1 = await h.openSocket("127.0.0.1");
    await h.sendFrom(s1.server!, replayHello);
    expect(s1.client!.drainJson().find((m) => m.t === "welcome")).toBeDefined();

    const s2 = await h.openSocket("127.0.0.1");
    await h.sendFrom(s2.server!, replayHello);
    expect(s2.client!.drainJson()[0]?.code).toBe("nonce_replayed");
    expect(s2.client!.closed).toBe(true);
  });

  it("enforces P2-1 hello IP/fp_id rate limits & MAX_USED_NONCES cap, P3-1 +10s nonce cushion, and P3-2 empty-room alarm cleanup on bad handshake", async () => {
    let verifyCalls = 0;
    const h = createRoomHarness({
      envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "0" },
      roomOptions: {
        helloIpBucketCapacity: 3,
        helloFpBucketCapacity: 2,
        maxUsedNonces: 3,
        verifyAuthFn: async (input, nowMs) => {
          verifyCalls += 1;
          return verifyAuthHandshake(input, nowMs);
        },
      },
    });
    const [idA, idB, idC, idD] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    // P3-2: Failed handshake on empty room immediately clears the 10s unauth alarm (0 orphan wakeups!)
    const badSock = await h.openSocket("198.51.100.1");
    expect(h.roomState.alarmAtMs).not.toBeNull();
    await h.sendFrom(badSock.server!, {
      t: "hello",
      room_code: "pub-99",
      fp_id: idA.fp_id,
      pub_spki_b64: idA.pub_spki_b64,
      ts_ms: h.getNow(),
      nonce: "bad_room_nonce_01",
      sig_b64: "AAAA",
    });
    expect(badSock.client!.drainJson()[0]?.code).toBe("room_mismatch");
    expect(badSock.client!.closed).toBe(true);
    expect(h.roomState.alarmAtMs).toBeNull();

    // P3-2: 5-strike unauthenticated kick on empty room also clears 10s alarm
    const strikeSock = await h.openSocket("198.51.100.1");
    expect(h.roomState.alarmAtMs).not.toBeNull();
    for (let i = 0; i < 5; i++) {
      await h.sendFrom(strikeSock.server!, { t: "move", cx: 40, cz: 40 });
    }
    expect(strikeSock.client!.closed).toBe(true);
    expect(h.roomState.alarmAtMs).toBeNull();

    // P2-1: Per-IP hello bucket (capacity = 3) rejects 4th handshake BEFORE calling verifyAuthFn (RSA CPU DoS guard!)
    verifyCalls = 0;
    for (let i = 0; i < 3; i++) {
      const s = await h.openSocket("198.51.100.2");
      await h.sendFrom(s.server!, {
        t: "hello",
        fp_id: idA.fp_id,
        pub_spki_b64: idA.pub_spki_b64,
        ts_ms: h.getNow(),
        nonce: `bad_sig_nonce_${i}_00`,
        sig_b64: "AAAA",
      });
      expect(s.client!.closed).toBe(true);
    }
    expect(verifyCalls).toBe(3);
    expect(h.roomState.alarmAtMs).toBeNull();

    const sRateIp = await h.openSocket("198.51.100.2");
    await h.sendFrom(sRateIp.server!, await buildHelloMessage(idA, h.roomId, { ts_ms: h.getNow() }));
    expect(verifyCalls).toBe(3); // Rejected BEFORE RSA verify!
    expect(sRateIp.client!.drainJson()[0]).toMatchObject({ t: "error", code: "rate_limited", action: "hello" });
    expect(sRateIp.client!.closed).toBe(true);
    expect(h.roomState.alarmAtMs).toBeNull();

    // P2-1: Per-fp_id hello bucket (capacity = 2) blocks single-key takeover loop even across fresh IPs!
    const a1 = await h.connectPeer(idA, { ip: "198.51.100.10" });
    const a2 = await h.connectPeer(idA, { ip: "198.51.100.11" });
    expect(a1.client.closed).toBe(true);
    expect(a2.welcome.resumed).toBe(true);

    const a3Open = await h.openSocket("198.51.100.12");
    await h.sendFrom(a3Open.server!, await buildHelloMessage(idA, h.roomId, { ts_ms: h.getNow() }));
    expect(a3Open.client!.drainJson()[0]).toMatchObject({ t: "error", code: "rate_limited", action: "hello" });
    expect(a3Open.client!.closed).toBe(true);

    // P2-1: MAX_USED_NONCES = 3 hard cap (idA already wrote 2 nonces; idB writes 3rd; idC rejected with room_busy without evicting!)
    const b1 = await h.connectPeer(idB, { ip: "198.51.100.13" });
    expect(b1.welcome.room_id).toBe("pub-1");

    const cOpen = await h.openSocket("198.51.100.14");
    await h.sendFrom(cOpen.server!, await buildHelloMessage(idC, h.roomId, { ts_ms: h.getNow() }));
    expect(cOpen.client!.drainJson()[0]).toMatchObject({ t: "error", code: "room_busy", action: "hello" });
    expect(cOpen.client!.closed).toBe(true);

    // P3-1: Verify stored used_nonces have +10s safety cushion (>= now + 310_000) and are NOT prematurely evicted!
    const nonceRows = h.roomState.sql
      .exec("SELECT nonce, expires_ms FROM used_nonces")
      .toArray() as Array<{ nonce: string; expires_ms: number }>;
    expect(nonceRows).toHaveLength(3);
    for (const row of nonceRows) {
      expect(Number(row.expires_ms)).toBeGreaterThanOrEqual(h.getNow() + 310_000);
    }

    // After nonces expire (> 310s), idD can connect cleanly once expired rows are pruned
    h.advanceMs(315_000);
    const d1 = await h.connectPeer(idD, { ip: "198.51.100.15" });
    expect(d1.welcome.room_id).toBe("pub-1");
  });

  it("aligns 1:1 with Godot IsleHarborGen spawn (56,73), 5 quiet corners, plaza grass, 5x2 camp_cot, pier/artery no-place rects & ocean bay coastline", async () => {
    // 1. Default spawn matches IsleHarborGen.SPAWN_CELL = (56, 73)
    expect(DEFAULT_HARBOR_SPAWN).toEqual({ cx: 56, cz: 73 });

    const h = createRoomHarness({ envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" } });
    const idA = await generateTestIdentity();
    const alice = await h.connectPeer(idA, { name: "麦麦" });
    expect((alice.welcome.self_state as Record<string, unknown>).cx).toBe(56);
    expect((alice.welcome.self_state as Record<string, unknown>).cz).toBe(73);
    alice.client.drainJson();

    // 2. All 5 quiet corners + plaza-adjacent open grass allow both furniture placement and item drops
    const allowedSpots: Array<[number, number]> = [
      [75, 60], // SE headland quiet corner
      [32, 62], // West grove quiet corner
      [31, 36], // NW pine creek quiet corner
      [70, 34], // NE highland quiet corner
      [73, 70], // SE beach cove quiet corner
      [51, 54], // Plaza NW open grass (east of arterial_nw_bridge)
      [63, 66], // Plaza SE open grass
      [48, 66], // Plaza SW open grass
    ];
    for (const [gx, gz] of allowedSpots) {
      expect(checkFurniturePlacementBounds(gx, gz, 1, 1, 0).ok, `furn (${gx},${gz})`).toBe(true);
      expect(checkDropTileAllowed(gx, gz).ok, `drop (${gx},${gz})`).toBe(true);
      expect(isHarborOceanTile(gx, gz), `land (${gx},${gz})`).toBe(false);
    }

    // 3. Pier berths, arrival promenade, plaza/bridge arteries, NE stone ramp, N/W ridges & ocean bay are blocked!
    const blockedCases: Array<[number, number, string]> = [
      [56, 76, "pier_berths"],
      [56, 70, "arrival_promenade"],
      [56, 60, "plaza_ns_artery"],
      [52, 60, "plaza_ew_artery"],
      [42, 60, "arterial_west"],
      [66, 60, "arterial_east"],
      [48, 54, "arterial_nw_bridge"],
      [65, 50, "arterial_ne_bridge"],
      [67, 37, "ne_stone_ramp"],
      [40, 4, "north_ridge_margin"],
      [4, 40, "west_ridge_margin"],
      [90, 50, "ocean_bay"],
      [56, 86, "ocean_bay"],
      [84, 68, "ocean_bay"],
      [78, 73, "ocean_bay"],
    ];
    for (const [gx, gz, expectedZone] of blockedCases) {
      const fCheck = checkFurniturePlacementBounds(gx, gz, 1, 1, 0);
      expect(fCheck.ok, `furn blocked (${gx},${gz})`).toBe(false);
      if (!fCheck.ok) {
        expect(fCheck.zone).toBe(expectedZone);
      }
      const dCheck = checkDropTileAllowed(gx, gz);
      expect(dCheck.ok, `drop blocked (${gx},${gz})`).toBe(false);
      if (!dCheck.ok) {
        expect(dCheck.zone).toBe(expectedZone);
      }
    }

    // 4. camp_cot 5x2 placement (MAX_FURN_FOOTPRINT_DIM = 6) succeeds on open grass, blocked on ocean bay
    await h.sendFrom(alice.server, {
      t: "furn_place",
      item_id: "camp_cot",
      fp_w: 5,
      fp_d: 2,
      gx: 24,
      gz: 46,
      rot: 0,
    });
    expect(alice.client.drainJson()[0]?.t).toBe("furn_placed");

    await h.sendFrom(alice.server, {
      t: "furn_place",
      item_id: "camp_stool",
      gx: 92,
      gz: 60,
    });
    expect(alice.client.drainJson()[0]).toMatchObject({
      t: "error",
      code: "no_place_zone",
      zone: "ocean_bay",
    });
  });

  it("preserves grace_sessions, furniture, drops & LobbyDO grace_index when reconnect is rejected by room_busy (MAX_USED_NONCES), supporting both subsequent resume and alarm expiry cleanup", async () => {
    const h = createRoomHarness({
      envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "1" },
      roomOptions: { maxUsedNonces: 2 },
    });
    const [idA, idB] = await Promise.all([generateTestIdentity(), generateTestIdentity()]);

    // Bob joins at t=0 (nonce #1 expires at t + 310s)
    const bob = await h.connectPeer(idB, { name: "阿树", cx: 42, cz: 40 });
    // Advance 300s so Bob's nonce will expire in 10s, then Alice joins (nonce #2 -> used_nonces full at 2/2)
    h.advanceMs(300_000);
    const alice = await h.connectPeer(idA, { name: "麦麦", cx: 40, cz: 40 });
    alice.client.drainJson();
    bob.client.drainJson();

    // Alice places furniture and drops an item, then disconnects unexpectedly into 50s grace
    await h.sendFrom(alice.server, { t: "furn_place", item_id: "wood_bench", gx: 30, gz: 50 });
    const furnUid = ((alice.client.drainJson().find((m) => m.t === "furn_placed")!.furn) as Record<string, unknown>).uid as string;
    await h.sendFrom(alice.server, { t: "item_drop", client_drop_id: "busy_drop_1", item: { id: "peach", qty: 1 }, gx: 40, gz: 41 });
    const dropUid = ((alice.client.drainJson().find((m) => m.t === "drop_spawned")!.drop) as Record<string, unknown>).drop_uid as string;
    bob.client.drainJson();

    alice.server.close(1006, "net_drop");
    await h.room.webSocketClose(alice.server as unknown as WebSocket, 1006, "net_drop", false);
    await h.roomState.flushWaitUntil();

    // 1. Reconnect while used_nonces is still full (2/2) -> rejected with room_busy, grace_sessions & assets preserved!
    const busyOpen = await h.openSocket("127.0.0.1");
    await h.sendFrom(busyOpen.server!, await buildHelloMessage(idA, h.roomId, { ts_ms: h.getNow(), name: "麦麦" }));
    expect(busyOpen.client!.drainJson()[0]).toMatchObject({ t: "error", code: "room_busy", action: "hello" });
    expect(busyOpen.client!.closed).toBe(true);

    expect(h.roomState.sql.exec("SELECT fp_id FROM grace_sessions WHERE fp_id = ?", idA.fp_id).toArray()).toHaveLength(1);
    expect(h.roomState.sql.exec("SELECT uid FROM placed_furniture WHERE uid = ?", furnUid).toArray()).toHaveLength(1);
    expect(h.roomState.sql.exec("SELECT drop_uid FROM ground_drops WHERE drop_uid = ?", dropUid).toArray()).toHaveLength(1);
    expect(h.lobbyState.sql.exec("SELECT fp_id FROM grace_index WHERE fp_id = ?", idA.fp_id).toArray()).toHaveLength(1);

    // 2. Advance 15s (Bob's old nonce expires at +10s, Alice still inside 50s grace!) -> Alice resumes cleanly!
    h.advanceMs(15_000);
    const aliceResumed = await h.connectPeer(idA, { name: "麦麦", cx: 10, cz: 10 });
    expect(aliceResumed.welcome.resumed).toBe(true);
    expect((aliceResumed.welcome.self_state as Record<string, unknown>).cx).toBe(40);
    expect((aliceResumed.welcome.placed_furniture as Array<Record<string, unknown>>).some((f) => f.uid === furnUid)).toBe(true);
    expect((aliceResumed.welcome.ground_drops as Array<Record<string, unknown>>).some((d) => d.drop_uid === dropUid)).toBe(true);

    // 3. Disconnect again while used_nonces is full (2/2: Alice's 2 nonces), hit room_busy, then let 50s alarm expire -> alarm() cleanly purges assets & broadcasts peer_left!
    aliceResumed.server.close(1006, "net_drop_2");
    await h.room.webSocketClose(aliceResumed.server as unknown as WebSocket, 1006, "net_drop_2", false);
    await h.roomState.flushWaitUntil();
    bob.client.drainJson();

    const busyOpen2 = await h.openSocket("127.0.0.1");
    await h.sendFrom(busyOpen2.server!, await buildHelloMessage(idA, h.roomId, { ts_ms: h.getNow(), name: "麦麦" }));
    expect(busyOpen2.client!.drainJson()[0]).toMatchObject({ t: "error", code: "room_busy", action: "hello" });
    expect(h.roomState.sql.exec("SELECT fp_id FROM grace_sessions WHERE fp_id = ?", idA.fp_id).toArray()).toHaveLength(1);

    h.advanceMs(51_000);
    await h.room.alarm();
    await h.roomState.flushWaitUntil();

    expect(bob.client.drainJson().find((m) => m.t === "peer_left")).toEqual({
      t: "peer_left",
      fp_id: idA.fp_id,
      removed_furn_uids: [furnUid],
      removed_drop_uids: [dropUid],
    });
    expect(h.roomState.sql.exec("SELECT uid FROM placed_furniture WHERE owner_fp = ?", idA.fp_id).toArray()).toEqual([]);
    expect(h.roomState.sql.exec("SELECT drop_uid FROM ground_drops WHERE owner_fp = ?", idA.fp_id).toArray()).toEqual([]);
    expect(h.lobbyState.sql.exec("SELECT fp_id FROM grace_index WHERE fp_id = ?", idA.fp_id).toArray()).toEqual([]);
  });
});
