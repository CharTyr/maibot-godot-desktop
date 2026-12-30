import { describe, expect, it } from "vitest";
import worker from "../../src/index";
import { LobbyDO } from "../../src/lobby_do";
import { RoomDO } from "../../src/room_do";
import type { Env } from "../../src/protocol";
import type { Frame } from "../../src/home_snapshot";
import { sha256Hex } from "../../src/crypto";
import { buildHelloMessage, generateTestIdentity, type TestIdentity } from "../helpers/crypto_client";
import { FakeDurableObjectState, createFakeNamespace, createFakeWebSocketPair, type FakeWebSocket } from "../helpers/fake_do";
import { homeFixture } from "../helpers/home_fixture";

async function setup() {
  let now = 1800000000000;
  const state = new FakeDurableObjectState();
  const lobbyState = new FakeDurableObjectState();
  let room: RoomDO, lobby: LobbyDO;
  let sockets: [FakeWebSocket, FakeWebSocket];
  const env: Env = {
    ROOM: createFakeNamespace(() => room), LOBBY: createFakeNamespace(() => lobby),
    ALLOW_LOCAL_MULTI_CLIENT: "1", HARBOR_HARD_CAP: "2",
  };
  const wake = () => {
    room = new RoomDO(state.asDurableObjectState(), env, {
      nowFn: () => now, createUpgradeResponse: () => new Response("ok"),
      createWebSocketPair: () => (sockets = createFakeWebSocketPair()) as unknown as [WebSocket, WebSocket],
    });
  };
  wake();
  lobby = new LobbyDO(lobbyState.asDurableObjectState(), env, { nowFn: () => now });
  const http = (path: string, init?: RequestInit) =>
    worker.fetch(new Request("https://worker.test" + path, init), env, { waitUntil() {} } as unknown as ExecutionContext);
  const post = (path: string, data: Frame) => http(path, { method: "POST", body: JSON.stringify(data) });
  const put = async (hash: string, body: string) => {
    expect((await http("/blob/" + hash, { method: "PUT", body })).status).toBe(200);
  };
  const host = await generateTestIdentity();
  const manifest = JSON.stringify({ schema_version: 1, box_id: "box_chess", title: "棋盘", license: "play_only",
    original_author_fp: host.fp_id, original_author_name: "麦麦", appearance_bp_hash: "b".repeat(64),
    games: [{ id: "race", title: "走格", min_players: 2, max_players: 4, default_play_mode: "rules",
      stops: [{ id: "a", label: "起点", next: ["b"] }, { id: "b", label: "终点", next: [] }],
      piece_templates: [], card_templates: [], dice_templates: [], rules: [] }] });
  const rules = JSON.parse(manifest);
  const view = JSON.stringify({ ...rules, edit_source_stripped: true,
    games: rules.games.map(({ id, title }: {id: string; title: string}) => ({ id, title })) });
  const tableHash = await sha256Hex(new TextEncoder().encode(view));
  await put(tableHash, view);
  const { hash } = await homeFixture(put, { tableHash });
  const open = async (snapshot_manifest_hash: string) => ({
    ...await buildHelloMessage(host, "host_open:" + snapshot_manifest_hash, { ts_ms: now }),
    host_fp: host.fp_id, snapshot_manifest_hash,
  });
  const signed = await open(hash);
  const result = await post("/host_open", signed);
  const meta = await result.json<Frame>();
  expect(meta).toMatchObject({ ok: true, room_kind: "homestead", host_fp: host.fp_id, cap: 9 });
  const join = async (identity: TestIdentity, extra: Frame = {}) => {
    const res = await http(String(meta.ws_path), { headers: { Upgrade: "websocket" } });
    expect(res.status).toBe(200);
    const [client, server] = sockets;
    const ws = server as unknown as WebSocket;
    const send = (msg: Frame) => room.webSocketMessage(ws, JSON.stringify(msg));
    await send({ ...await buildHelloMessage(identity, String(meta.room_id), { ts_ms: now, cx: 31, cz: 45 }),
      gift_receipts: true, ...extra });
    const frames = client.drainJson();
    return { client, send, frames, fp: identity.fp_id, welcome: frames.find(m => m.t === "welcome"),
      drain: () => client.drainJson(), disconnect: () => room.webSocketClose(ws, 1006, "gone", false) };
  };
  const match = (fp: string) => post("/match", { mode: "home", passcode: meta.passcode, fp_id: fp });
  return { host, signed, open, match, http, post, put, meta, hash, tableHash, rules, join, wake, state,
    advance: (ms: number) => { now += ms; }, alarm: () => room.alarm() };
}

const op = (req_id: string, name: string, args: Frame = {}, zone = "outdoors") =>
  ({ t: "home_op_req", op: name, req_id, zone, args });
const buy = (tx_id: string) =>
  ({ t: "shop_buy_req", tx_id, zone: "cabin:left", unit_id: "cabin_1", price_g: 500 });

describe("Signed homestead rooms", () => {
  it("verifies allocation, uploaded graphs, isolation, grace capacity and stale sockets", async () => {
    const h = await setup();
    expect(h.meta.room_id).toMatch(/^home-[A-Z0-9]{8}$/);
    expect((await h.post("/host_open", h.signed)).status).toBe(409);
    expect((await h.post("/host_open", { ...h.signed, snapshot_manifest_hash: "a".repeat(64) })).status).toBe(403);
    expect((await h.match(h.host.fp_id)).status).toBe(409);
    const ids = await Promise.all(Array.from({ length: 9 }, () => generateTestIdentity()));
    expect((await h.join(ids[0]!)).frames[0]).toMatchObject({ code: "host_offline" });
    const owner = await h.join(h.host);
    expect(owner.welcome).toMatchObject({ cap: 9, tier: "full", snapshot_manifest_hash: h.hash });
    expect(await (await h.match(ids[0]!.fp_id)).json()).toMatchObject({ count: 1, cap: 9 });
    expect(await (await h.http("/channels")).json()).toMatchObject({ channels: [] });
    expect(await (await h.post("/match", { mode: "auto", fp_id: h.host.fp_id })).json()).toMatchObject({ room_id: "pub-1" });
    for (const opts of [{ missing: true }, { gridLength: 10751 }]) {
      const bad = await homeFixture(h.put, opts);
      await owner.send({ t: "home_snapshot", snapshot_manifest_hash: bad.hash });
      expect(owner.drain()[0]).toMatchObject({ code: "invalid_snapshot" });
    }
    await owner.send({ t: "peer_npc_move", zone: "outdoors", cx: 31, cz: 46, waypoints: [[32, 46]] });
    const first = await h.join(ids[0]!);
    expect(first.welcome?.npc).toMatchObject({ fp_id: "starter_uchi" });
    await first.disconnect();
    for (const id of ids.slice(1, 8)) expect((await h.join(id)).welcome).toBeDefined();
    expect((await h.match(ids[8]!.fp_id)).status).toBe(409);
    expect((await h.join(ids[8]!)).frames[0]).toMatchObject({ code: "room_full" });
    h.wake();
    const resumed = await h.join(ids[0]!);
    expect(resumed.welcome?.resumed).toBe(true);
    const next = await h.join(h.host);
    await owner.send({ t: "close_home" });
    expect(next.client.closed).toBe(false);
    await next.send({ t: "kick_peer", target_fp: resumed.fp });
    expect(resumed.drain()).toContainEqual(expect.objectContaining({ t: "home_closed", reason: "kicked" }));
    expect((await h.join(ids[0]!)).frames[0]).toMatchObject({ code: "home_closed" });
  });

  it("checks declared zones, indoor hearing, NPC authority, seats and revocation including grace", async () => {
    const h = await setup();
    const owner = await h.join(h.host);
    const id = await generateTestIdentity();
    expect((await h.join(id, { zone: "home:main" })).frames[0]).toMatchObject({ code: "invalid_zone" });
    const a = await h.join(id);
    const b = await h.join(await generateTestIdentity());
    a.drain(); owner.drain();
    for (const zone of ["home:main", "cabin:upstairs", "cafe", "cafe_shop"]) {
      await a.send({ t: "state", zone });
      expect(a.drain()[0]).toMatchObject({ code: "invalid_zone" });
    }
    await a.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    await a.send({ t: "peer_npc_state", zone: "outdoors", cx: 10, cz: 10 });
    expect(a.drain().map(m => m.code)).toEqual(["host_only", "host_only"]);
    await a.send({ t: "move", zone: "cabin:left", cx: -8, cz: 0 });
    await b.send({ t: "state", zone: "cabin:left", cx: 0, cz: 0 });
    owner.drain(); b.drain();
    await a.send({ t: "say", text: "secret" });
    expect(b.drain()).toEqual([expect.objectContaining({ t: "murmur" })]);
    expect(owner.drain()).toEqual([]);
    await owner.send({ t: "peer_npc_state", zone: "cabin:left", cx: 0, cz: 1, bubble: "hello" });
    expect(b.drain()[0]).toMatchObject({ bubble: "hello" });
    expect(a.drain().at(-1)).toMatchObject({ bubble: "" });
    h.advance(2000);
    const updated = await homeFixture(h.put, { cafe: true });
    await owner.send({ t: "home_snapshot", snapshot_manifest_hash: updated.hash });
    await owner.send({ t: "set_guest_tier", target_fp: a.fp, tier: "assist" });
    a.drain();
    await a.send({ t: "move", zone: "home:left" });
    await a.send({ t: "move", zone: "home:main", cx: 5.21, cz: 0 });
    await a.send({ t: "state", zone: "home:main", seat_uid: "cabin:left:seat" });
    expect(a.drain().map(m => m.code)).toEqual(["invalid_zone", "invalid_coords", "invalid_seat_zone"]);
    await a.send({ t: "state", zone: "home:main", seat_uid: "home:main:seat" });
    expect(a.drain()[0]).toMatchObject({ t: "state_ack", seat_uid: "home:main:seat" });
    await owner.send({ t: "set_guest_tier", target_fp: a.fp, tier: "default" });
    expect(a.drain()).toContainEqual(expect.objectContaining({ forced_exit: true, cx: 17, cz: 18, seat_uid: "" }));
    await owner.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    await a.send({ t: "move", zone: "cabin:upstairs" });
    await a.disconnect();
    await owner.send({ t: "set_guest_tier", target_fp: a.fp, tier: "default" });
    h.wake();
    expect((await h.join(id)).welcome?.self_state).toMatchObject({ zone: "outdoors", cx: 55, cz: 52 });
    expect((await h.join(await generateTestIdentity(), { zone: "cafe_shop", cx: 1, cz: 1 })).welcome)
      .toMatchObject({ snapshot_manifest_hash: updated.hash });
  });

  it("retains the confirmed root through rejected and throttled publishes", async () => {
    const h = await setup();
    const owner = await h.join(h.host);
    const updated = await homeFixture(h.put, {cafe: true});
    const invalid = {t: "home_snapshot", snapshot_manifest_hash: "9".repeat(64)};
    for (let i = 0; i < 11; ++i) await owner.send(invalid);
    expect(owner.drain()[0]).toMatchObject({action: "home_snapshot", code: "invalid_snapshot"});
    const publish = {t: "home_snapshot", snapshot_manifest_hash: updated.hash};
    await owner.send(publish);
    expect(owner.drain()[0]).toMatchObject({...publish, t: "error", code: "rate_limited"});
    await owner.disconnect();
    h.advance(5000);
    const resumed = await h.join(h.host);
    expect(resumed.welcome).toMatchObject({snapshot_manifest_hash: h.hash});
    await resumed.send(publish);
    expect(resumed.drain()).toContainEqual(expect.objectContaining(publish));
    expect((await h.join(await generateTestIdentity())).welcome).toMatchObject({snapshot_manifest_hash: updated.hash});
  });

  it.each([["water", "watering_can"], ["chop_wood", "camp_axe_iron"], ["hit_rock", "shovel"]])(
    "checks synchronized held props for %s, never request fields", async (action, prop) => {
      const h = await setup();
      const host = await h.join(h.host);
      const a = await h.join(await generateTestIdentity());
      await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "assist" });
      for (const [i, held_tool] of ["", "fishing_rod", prop].entries()) {
        h.advance(500);
        await a.send({t: "state", held_tool});
        host.drain(); a.drain();
        await a.send({...op("tool" + i, action, {pid: "tree"}), held_tool: prop});
        if (i < 2) {
          expect(a.drain()[0]).toMatchObject({code: "need_tool"});
          expect(host.drain()).toEqual([]);
        } else expect(host.drain()[0]).toMatchObject({op: action, held_tool: prop});
      }
    });

  it("binds mutations and bulletin authors to authenticated peers and preserves single delivery", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const a = await h.join(await generateTestIdentity());
    const b = await h.join(await generateTestIdentity());
    host.drain(); a.drain();
    await a.send(op("1", "harvest"));
    await a.send(op("2", "fell_tree"));
    await a.send(op("3", "water", {}, "home:main"));
    await a.send({ ...op("4", "water"), guest_fp: b.fp });
    await a.send({ t: "home_op_ack", guest_fp: a.fp, req_id: "1", ok: true });
    expect(a.drain().map(m => m.code)).toEqual(["forbidden", "forbidden", "wrong_zone", "identity_mismatch", "host_only"]);
    expect(host.drain()).toEqual([]);
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    host.drain(); a.drain(); b.drain();
    await a.send(op("5", "stow", { pid: "board" }));
    expect(a.drain()[0]).toMatchObject({ ok: false });
    await a.send(op("6", "harvest", { pid: "plot", guest_fp: b.fp, wallet: 999 }));
    expect(host.drain()[0]).toMatchObject({ guest_fp: a.fp, tier: "full", args: { pid: "plot" } });
    const ack = { t: "home_op_ack", guest_fp: a.fp, req_id: "6", ok: true, items: [{ id: "apple", qty: 1 }],
      patch: { pid: "plot", harvested: true } };
    await host.send(ack);
    expect(b.drain()).toEqual([{ t: "home_world_patch", patch: ack.patch }]);
    expect(a.drain()[0]).toMatchObject({ items: ack.items });
    await host.send(ack);
    expect(host.drain().at(-1)).toMatchObject({ code: "invalid_receipt" });
    expect(b.drain()).toEqual([]);
    h.advance(3000);
    await a.send(op("7", "bulletin_post", { text: "嗨\u0000呀", author_fp: b.fp }));
    const req = host.drain()[0]!;
    const note = (req.args as Frame).note as Frame;
    expect(note).toMatchObject({ text: "嗨呀", author_fp: a.fp, author_name: "麦麦" });
    await host.send({ t: "home_op_ack", guest_fp: a.fp, req_id: "7", ok: true });
    b.drain();
    await b.send(op("8", "bulletin_delete", { note_id: note.note_id }));
    expect(b.drain()[0]).toMatchObject({ ok: false });
    await a.send(op("9", "bulletin_delete", { note_id: note.note_id }));
    expect(host.drain().at(-1)).toMatchObject({ op: "bulletin_delete" });
    await host.send({ t: "home_block", target_fp: a.fp, blocked: true });
    await a.send(op("10", "bulletin_post", { text: "blocked" }));
    expect(host.drain().some(m => m.req_id === "10")).toBe(false);
  });

  it("serializes competing purchases, recovers a committed sale and never refunds an uncertain outcome", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const buyer = await generateTestIdentity();
    const a = await h.join(buyer);
    const b = await h.join(await generateTestIdentity());
    await a.send(buy("bad"));
    expect(a.drain().at(-1)).toMatchObject({ code: "wrong_zone" });
    for (const peer of [a, b]) await peer.send({ t: "move", zone: "cabin:left", cx: 1, cz: 1 });
    a.drain(); b.drain(); host.drain();
    await a.send({ ...buy("price"), price_g: 1 });
    await a.send({ ...buy("wrong"), unit_id: "cabin_2", price_g: 300 });
    expect(a.drain().map(m => m.code)).toEqual(["stock_changed", "stock_changed"]);
    await Promise.all([a.send(buy("tx")), b.send(buy("tx"))]);
    expect(host.drain()).toEqual([expect.objectContaining({ guest_fp: a.fp, unit_id: "cabin_1" })]);
    expect(b.drain()[0]).toMatchObject({ t: "shop_buy_ack", tx_id: "tx", ok: false });
    await host.disconnect();
    await a.send(buy("tx"));
    expect(a.drain().at(-1)).toMatchObject({ t: "home_pending" });
    await b.send(buy("offline"));
    expect(b.drain().at(-1)).toMatchObject({ code: "host_offline" });
    h.advance(49000);
    h.wake();
    const back = await h.join(h.host);
    expect(back.frames.at(-1)).toMatchObject({ recovery: true, tx_id: "tx", guest_fp: a.fp });
    await a.disconnect();
    const ack = { t: "shop_buy_ack", guest_fp: a.fp, tx_id: "tx", ok: true, item: { id: "furn_stool", qty: 1 } };
    await back.send(ack);
    expect(b.drain().at(-1)).toMatchObject({ t: "home_world_patch", patch: { sold_out: true, unit_id: "cabin_1" } });
    h.wake();
    const again = await h.join(buyer);
    expect(again.welcome?.home_receipts).toContainEqual(expect.objectContaining(ack));
    await again.send(buy("tx"));
    expect(again.drain()).toEqual([expect.objectContaining(ack)]);
    await again.send({ t: "home_receipt_ack", tx_id: "tx" });
    await back.send({t: "home_snapshot", snapshot_manifest_hash: h.hash});
    expect(again.drain()).toContainEqual(expect.objectContaining({t: "home_snapshot", sold_units: ["cabin_1"]}));
    expect((await h.join(await generateTestIdentity())).welcome?.sold_units).toEqual(["cabin_1"]);
    await b.send(buy("tx2"));
    expect(b.drain().at(-1)).toMatchObject({ ok: false, code: "unit_unavailable" });
    await back.send({ t: "close_home" });
    expect(again.drain().at(-1)).toMatchObject({ t: "home_closed" });
    const recovery = await h.join(buyer, { recover_only: true });
    expect(recovery.welcome?.home_receipts).not.toContainEqual(expect.objectContaining(ack));
    const stale = await h.join(buyer, { recover_only: true, home_probes: [{tx_id: "tx"}, {tx_id: "absent"}] });
    expect(stale.welcome?.home_receipts).toContainEqual(expect.objectContaining(ack));
    expect(stale.welcome?.home_receipts).toContainEqual(expect.objectContaining({tx_id:"absent", code:"never_received"}));
    await recovery.send(buy("closed"));
    expect(recovery.drain()[0]).toMatchObject({ code: "recovery_only" });
  });

  it("reconciles a lost host decision after closure without reopening the island", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const id = await generateTestIdentity();
    const a = await h.join(id);
    await a.send({ t: "move", zone: "cabin:left" });
    await a.send(buy("lost"));
    expect(host.drain().at(-1)).toMatchObject({ item_id: "furn_stool", tx_id: "lost" });
    await host.disconnect();
    h.advance(50001);
    await h.alarm();
    expect(a.drain().at(-1)).toMatchObject({ home_pending_ids: ["lost"], home_receipts: [] });
    h.wake();
    const owner = await h.join(h.host, { recover_only: true });
    expect(owner.welcome?.host_finalized).toBe(false);
    expect(owner.frames.at(-1)).toMatchObject({ recovery: true, guest_fp: a.fp, tx_id: "lost" });
    await owner.send({ t: "shop_buy_ack", tx_id: "lost", guest_fp: a.fp, ok: true,
      item: { id: "furn_stool", qty: 1 } });
    const guest = await h.join(id, { recover_only: true });
    expect(guest.welcome).toMatchObject({ home_pending_ids: [], home_receipts: [{ ok: true, tx_id: "lost" }] });
    expect((await h.join(h.host, {recover_only:true})).welcome?.host_finalized).toBe(true);
    h.advance(10001);
    await guest.send({ t: "home_receipt_ack", tx_id: "lost" });
    expect(guest.client.closed).toBe(true);
    expect((await h.join(id, { recover_only: true })).welcome?.home_receipts).toHaveLength(1);
  });

  it("keeps private gift rules only for the winner, including closed-room recovery", async () => {
    const h = await setup();
    const giver = await h.join(h.host);
    const id = await generateTestIdentity();
    const winner = await h.join(id);
    const observer = await h.join(await generateTestIdentity());
    const ref = {box_id: h.rules.box_id, manifest_hash: h.tableHash, box_version_hash: h.tableHash,
      title: h.rules.title, license: "play_only", original_author_fp: h.host.fp_id, original_author_name: "麦麦"};
    const drop = {t: "item_drop", client_drop_id: "private", gx:31, gz:45,
      item: {id:"furn_chess", qty:1, meta:{tabletop_box_ref:ref}}};
    giver.drain(); winner.drain();
    await giver.send(drop);
    expect(giver.drain()[0]).toMatchObject({code:"invalid_tabletop_box_ref"});
    await giver.send({...drop, private_rules:h.rules});
    const spawned = observer.drain().at(-1);
    expect(JSON.stringify(spawned)).not.toContain("private_rules");
    const uid = (spawned?.drop as Frame).drop_uid;
    h.wake();
    await winner.send({t:"item_claim",drop_uid:uid});
    expect(winner.drain().at(-1)).toMatchObject({private_rules:h.rules});
    expect(observer.drain().at(-1)).not.toHaveProperty("private_rules");
    expect(giver.drain().at(-1)).not.toHaveProperty("private_rules");
    expect(h.state.sql.exec("SELECT * FROM home_gift_rules").toArray()).toEqual([]);
    await giver.send({t:"close_home"});
    const replay = await h.join(id,{recover_only:true});
    expect(replay.welcome?.gift_receipts).toMatchObject([{drop_uid:uid,private_rules:h.rules}]);
    await replay.send({t:"gift_ack",drop_uid:uid});
    expect((await h.join(id,{recover_only:true})).welcome?.gift_receipts).toEqual([]);
  });

  it("seals missing gift IDs per authenticated owner before refund and rejects delayed sends", async () => {
    const h = await setup();
    await h.join(h.host);
    const owner = await generateTestIdentity();
    const a = await h.join(owner);
    const probe = {recover_only:true, home_probes:[{client_drop_id:"hd_late"},{client_drop_id:"hd_live"}]};
    const drop = {t:"item_drop", item:{id:"fruit_apple",qty:1},client_drop_id:"hd_late",gx:31,gz:45};
    await a.send({...drop,client_drop_id:"hd_live"});
    expect((await h.join(owner,probe)).welcome?.gift_status).toEqual({hd_late:"unknown",hd_live:"ground"});
    await a.disconnect();
    const recovered = await h.join(owner,probe);
    expect(recovered.welcome?.gift_status).toMatchObject({hd_late:"never_received"});
    expect(recovered.welcome?.returned_drop_ids).toContain("hd_late");
    h.wake();
    expect((await h.join(owner,probe)).welcome?.gift_status).toMatchObject({hd_late:"returned"});
    const back = await h.join(owner);
    await back.send(drop);
    expect(back.drain().at(-1)).toMatchObject({code:"invalid_drop_id"});
    const other = await h.join(await generateTestIdentity());
    await other.send(drop);
    expect(other.drain().at(-1)).toHaveProperty("drop");
  });

  it("returns only unclaimed personal escrow at host expiry and accepts only settlement after closure", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const id = await generateTestIdentity();
    const a = await h.join(id);
    const b = await h.join(await generateTestIdentity());
    const drop = { t: "item_drop", item: { id: "fruit_apple", qty: 1 }, client_drop_id: "d1", gx: 31, gz: 45 };
    await a.send({ ...drop, gx: 30 });
    expect(a.drain().at(-1)).toMatchObject({ code: "no_place_zone" });
    await a.send(drop);
    const uid = (a.drain()[0]?.drop as Frame).drop_uid;
    await b.send({ t: "item_claim", drop_uid: uid });
    expect(b.drain().at(-1)).toMatchObject({ granted_item: { meta: { harbor_gift: true, sell_price_override: 0 } } });
    await a.send(drop);
    expect(a.drain().at(-1)).toMatchObject({ code: "invalid_drop_id" });
    await a.send({ ...drop, client_drop_id: "d2" });
    await host.disconnect();
    h.advance(50001);
    h.wake();
    await h.alarm();
    expect(a.drain().at(-1)).toMatchObject({ t: "home_closed", reason: "host_timeout", returned_drop_ids: ["d2"] });
    expect(b.drain().at(-1)).toMatchObject({ returned_drop_ids: [] });
    expect((await h.match(id.fp_id)).status).toBe(404);
    expect((await h.join(h.host)).frames[0]).toMatchObject({ code: "home_closed" });
    const recovered = await h.join(id, { recover_only: true });
    expect(recovered.welcome?.gift_receipts).toMatchObject([{ drop_uid: uid }]);
    expect(recovered.welcome).not.toHaveProperty("peers");
  });

  it("opens only same-zone manifest-bound furniture tables and releases the seat on demotion", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const a = await h.join(await generateTestIdentity());
    const table = { t: "table_open", game_id: "race", play_mode: "rules", source_kind: "furniture",
      furn_uid: "chess", manifest_hash: h.tableHash, box_version_hash: h.tableHash };
    await a.send(table);
    expect(a.drain()[0]).toMatchObject({ code: "furn_not_found" });
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "assist" });
    await a.send({ t: "move", zone: "home:main" });
    a.drain(); host.drain();
    const rules = { t: "home_table_rules", manifest_hash: h.tableHash, manifest: h.rules };
    await a.send(rules);
    expect(a.drain()[0]).toMatchObject({ code: "host_only" });
    await a.send(table);
    expect(a.drain()[0]).toMatchObject({ code: "rules_unavailable" });
    await host.send(rules);
    expect(a.drain()).toEqual([]);
    h.wake();
    await a.send(table);
    const frames = a.drain();
    expect(frames).toContainEqual(expect.objectContaining({ t: "table_opened" }));
    expect(host.drain()).toEqual([{ t: "home_active_tables", tables_by_zone: { "home:main": ["chess"] } }]);
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    host.drain(); a.drain();
    await a.send(op("occupied_surface", "stow", {pid: "desk"}, "home:main"));
    expect(a.drain()[0]).toMatchObject({ok: false, code: "occupied"});
    expect(host.drain()).toEqual([]);
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "default" });
    expect(h.state.sql.exec("SELECT * FROM harbor_tables").toArray()).toEqual([]);
  });

  it("blocks upward/sibling surface group ops indoors and host_pid groups outdoors", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const a = await h.join(await generateTestIdentity());
    const updated = await homeFixture(h.put, {
      tableHash: h.tableHash,
      indoorItems: [
        { uid: "desk" },
        { uid: "chess", host_uid: "desk" },
        { uid: "desk_lamp", host_uid: "desk" },
        { uid: "locked_desk", meta: { locked: true } },
        { uid: "locked_desk_lamp", host_uid: "locked_desk" },
        { uid: "gift_desk" },
        { uid: "gift_vase", host_uid: "gift_desk", meta: { protected: true } },
        { uid: "gift_sibling", host_uid: "gift_desk" },
      ],
      outdoorExtra: {
        out_locked_tbl: { id: "out_locked_tbl", cx: 32, cz: 45, w: 2, h: 1, def_id: "furn_wooden_table", meta: { locked: true } },
        out_locked_lamp: { id: "out_locked_lamp", cx: 32, cz: 45, def_id: "furn_desk_lamp", meta: { host_pid: "out_locked_tbl" } },
        out_gift_tbl: { id: "out_gift_tbl", cx: 34, cz: 45, w: 2, h: 1, def_id: "furn_wooden_table", meta: { protected: true } },
        out_gift_lamp: { id: "out_gift_lamp", cx: 34, cz: 45, def_id: "furn_desk_lamp", meta: { host_pid: "out_gift_tbl" } },
        out_game_tbl: { id: "out_game_tbl", cx: 36, cz: 45, w: 2, h: 1, def_id: "furn_wooden_table", meta: {} },
        out_game_box: { id: "out_game_box", cx: 36, cz: 45, def_id: "furn_desk_lamp", meta: { host_pid: "out_game_tbl" } },
        out_game_lamp: { id: "out_game_lamp", cx: 36, cz: 45, def_id: "furn_desk_lamp", meta: { host_pid: "out_game_tbl" } },
      },
      extraTables: [{ zone: "outdoors", furn_uid: "out_game_box", manifest_hash: h.tableHash }],
    });
    await host.send({ t: "home_snapshot", snapshot_manifest_hash: updated.hash });
    await host.send({ t: "home_table_rules", manifest_hash: h.tableHash, manifest: h.rules });
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    host.drain(); a.drain();

    // Outdoors: open active tabletop game on out_game_box, then try child/parent ops
    await a.send({
      t: "table_open", game_id: "race", play_mode: "rules", source_kind: "furniture",
      furn_uid: "out_game_box", manifest_hash: h.tableHash, box_version_hash: h.tableHash,
    });
    expect(a.drain()).toContainEqual(expect.objectContaining({ t: "table_opened" }));
    host.drain();
    for (const [idx, pid] of ["out_locked_lamp", "out_gift_tbl", "out_gift_lamp", "out_game_lamp", "out_game_tbl"].entries()) {
      for (const action of ["stow", "move", "rotate"]) {
        h.advance(1000);
        await a.send(op(`out_${idx}_${action}`, action, { pid, cx: 32, cz: 46 }, "outdoors"));
        expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
        expect(host.drain()).toEqual([]);
      }
    }

    // Indoors: open active tabletop game on chess (child of desk), test upward + sibling lookup
    await a.send({ t: "move", zone: "home:main", cx: 0, cz: 0 });
    a.drain(); host.drain();
    await a.send({
      t: "table_open", game_id: "race", play_mode: "rules", source_kind: "furniture",
      furn_uid: "chess", manifest_hash: h.tableHash, box_version_hash: h.tableHash,
    });
    expect(a.drain()).toContainEqual(expect.objectContaining({ t: "table_opened" }));
    host.drain();
    for (const [idx, pid] of ["desk_lamp", "locked_desk_lamp", "gift_sibling", "gift_desk"].entries()) {
      for (const action of ["stow", "move", "rotate"]) {
        h.advance(1000);
        await a.send(op(`in_${idx}_${action}`, action, { pid, cx: 0, cz: 0 }, "home:main"));
        expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
        expect(host.drain()).toEqual([]);
      }
    }
  });

  it("blocks place/move onto locked or active-tabletop carrying surfaces across zones and pushes table_list on zone change", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const a = await h.join(await generateTestIdentity());
    const b = await h.join(await generateTestIdentity());
    const updated = await homeFixture(h.put, {
      tableHash: h.tableHash,
      indoorItems: [
        { uid: "desk", x2: 2, z2: 0, w: 4, h: 3 },
        { uid: "chess", x2: 2, z2: 0, w: 1, h: 1, host_uid: "desk" },
        { uid: "locked_desk", x2: -3, z2: 0, w: 4, h: 3, meta: { locked: true } },
        { uid: "free_lamp", x2: -4, z2: -2, w: 1, h: 1 },
      ],
      outdoorExtra: {
        out_locked_tbl: { id: "out_locked_tbl", kind: "furniture", cx: 32, cz: 45, w: 2, h: 2, def_id: "furn_wooden_table", meta: { locked: true } },
        out_game_tbl: { id: "out_game_tbl", kind: "furniture", cx: 36, cz: 45, w: 2, h: 2, def_id: "furn_wooden_table", meta: {} },
        out_game_box: { id: "out_game_box", kind: "furniture", cx: 36, cz: 45, w: 1, h: 1, def_id: "furn_desk_lamp", meta: { host_pid: "out_game_tbl" } },
        out_free_lamp: { id: "out_free_lamp", kind: "furniture", cx: 39, cz: 45, w: 1, h: 1, def_id: "furn_desk_lamp", meta: {} },
      },
      extraTables: [{ zone: "outdoors", furn_uid: "out_game_box", manifest_hash: h.tableHash }],
    });
    await host.send({ t: "home_snapshot", snapshot_manifest_hash: updated.hash });
    await host.send({ t: "home_table_rules", manifest_hash: h.tableHash, manifest: h.rules });
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    await host.send({ t: "set_guest_tier", target_fp: b.fp, tier: "assist" });

    // Host and guest A enter home:main while guest B stays outdoors and opens tabletop on out_game_box
    await host.send({ t: "move", zone: "home:main", cx: 0, cz: 0 });
    await a.send({ t: "move", zone: "home:main", cx: 0, cz: 0 });
    host.drain(); a.drain(); b.drain();
    await b.send({
      t: "table_open", game_id: "race", play_mode: "rules", source_kind: "furniture",
      furn_uid: "out_game_box", manifest_hash: h.tableHash, box_version_hash: h.tableHash,
    });
    expect(b.drain()).toContainEqual(expect.objectContaining({ t: "table_opened" }));
    expect(host.drain()).toEqual([{ t: "home_active_tables", tables_by_zone: { outdoors: ["out_game_box"] } }]);
    expect(a.drain()).toEqual([]);

    // Guest A leaves home:main -> outdoors via move: MUST receive table_list with active outdoor table!
    await a.send({ t: "move", zone: "outdoors", cx: 37, cz: 46 });
    expect(a.drain()).toContainEqual(expect.objectContaining({
      t: "table_list",
      zone: "outdoors",
      tables: [expect.objectContaining({ furn_uid: "out_game_box" })],
    }));
    host.drain();

    // Outdoor place/move onto empty slot (37, 45) of out_game_tbl (active tabletop) and (33, 46) of out_locked_tbl
    // MUST be rejected directly by RoomDO with "occupied" and NEVER forwarded to host in home:main!
    for (const [id, action, args] of [
      ["out_place_game", "place", { item_id: "furn_desk_lamp", cx: 37, cz: 45, rot: 0 }],
      ["out_move_game", "move", { pid: "out_free_lamp", cx: 37, cz: 45, rot: 0 }],
      ["out_place_lock", "place", { item_id: "furn_desk_lamp", cx: 33, cz: 46, rot: 0 }],
      ["out_move_lock", "move", { pid: "out_free_lamp", cx: 33, cz: 46, rot: 0 }],
    ] as const) {
      h.advance(1000);
      await a.send(op(id, action, { ...args }, "outdoors"));
      expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
      expect(host.drain()).toEqual([]);
    }

    // Guest A re-enters home:main via state: MUST receive empty table_list for home:main!
    h.advance(1000);
    await a.send({ t: "state", zone: "home:main", cx: 0, cz: 0 });
    expect(a.drain()).toContainEqual(expect.objectContaining({ t: "table_list", zone: "home:main", tables: [] }));

    // Host exits to outdoors while guest B enters home:main and opens tabletop on indoor chess (child of desk)
    await host.send({ t: "move", zone: "outdoors", cx: 17, cz: 18 });
    await b.send({ t: "move", zone: "home:main", cx: 1, cz: 0 });
    host.drain(); a.drain(); b.drain();
    await b.send({
      t: "table_open", game_id: "race", play_mode: "rules", source_kind: "furniture",
      furn_uid: "chess", manifest_hash: h.tableHash, box_version_hash: h.tableHash,
    });
    expect(b.drain()).toContainEqual(expect.objectContaining({ t: "table_opened" }));
    host.drain(); a.drain();

    // Indoor place/move onto empty slot of locked_desk (-0.5, 0.5 -> x2=-1,z2=1) and active tabletop desk (2.0, 0.5 -> x2=4,z2=1)
    // MUST be rejected directly by RoomDO with "occupied" and NEVER forwarded to host in outdoors!
    for (const [id, action, args] of [
      ["in_place_lock", "place", { item_id: "furn_desk_lamp", cx: -0.5, cz: 0.5, rot: 0 }],
      ["in_move_lock", "move", { pid: "free_lamp", cx: -0.5, cz: 0.5, rot: 0 }],
      ["in_place_game", "place", { item_id: "furn_desk_lamp", cx: 2.0, cz: 0.5, rot: 0 }],
      ["in_move_game", "move", { pid: "free_lamp", cx: 2.0, cz: 0.5, rot: 0 }],
    ] as const) {
      h.advance(1000);
      await a.send(op(id, action, { ...args }, "home:main"));
      expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
      expect(host.drain()).toEqual([]);
    }
  });

  it("blocks full rotated footprint reverse-hosting over active tabletop boxes and syncs all-zone active tables to host", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const a = await h.join(await generateTestIdentity());
    const b = await h.join(await generateTestIdentity());
    const updated = await homeFixture(h.put, {
      indoorItems: [
        { uid: "floor_box", x2: 0, z2: 0, w: 2, h: 2, rot: 0 },
        { uid: "free_table", x2: -5, z2: -3, w: 4, h: 3, rot: 0 },
        { uid: "rot_table", x2: -1, z2: -2, w: 3, h: 2, rot: 0 },
      ],
      extraTables: [{ zone: "home:main", furn_uid: "floor_box", manifest_hash: h.tableHash }],
    });
    await host.send({ t: "home_snapshot", snapshot_manifest_hash: updated.hash });
    await host.send({ t: "home_table_rules", manifest_hash: h.tableHash, manifest: h.rules });
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    await host.send({ t: "set_guest_tier", target_fp: b.fp, tier: "assist" });
    // Host stays outdoors; guests A and B enter home:main
    await a.send({ t: "move", zone: "home:main", cx: 0, cz: 0 });
    await b.send({ t: "move", zone: "home:main", cx: 0, cz: 0 });
    host.drain(); a.drain(); b.drain();

    // Guest B opens tabletop game on 2x2 floor_box in home:main
    await b.send({
      t: "table_open", game_id: "race", play_mode: "rules", source_kind: "furniture",
      furn_uid: "floor_box", manifest_hash: h.tableHash, box_version_hash: h.tableHash,
    });
    const bFrames = b.drain();
    expect(bFrames).toContainEqual(expect.objectContaining({ t: "table_opened" }));
    const openTbl = bFrames.find((m) => m.t === "table_opened") as Frame;
    const tableId = String((openTbl.table as Frame).table_id);

    // Host (still outdoors!) receives ONLY public zone->furn_uid occupancy map (zero table_view / private hands)
    expect(host.drain()).toEqual([{ t: "home_active_tables", tables_by_zone: { "home:main": ["floor_box"] } }]);

    // Host reconnect welcome also includes home_active_tables across all zones
    await host.disconnect();
    h.advance(1000);
    const resumedHost = await h.join(h.host);
    expect(resumedHost.welcome?.home_active_tables).toEqual({ "home:main": ["floor_box"] });
    resumedHost.drain(); a.drain();

    // 1. Place 4x3 table at (-0.5, -0.5) -> x2=-1,z2=-1 (anchor outside 0..2,0..2, full 4x3 rect covers floor_box!)
    h.advance(1000);
    await a.send(op("rev_place", "place", { item_id: "furn_wooden_table", cx: -0.5, cz: -0.5, rot: 0, w: 4, h: 3 }, "home:main"));
    expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
    expect(resumedHost.drain()).toEqual([]);

    // 2. Move 4x3 free_table to (-0.5, -0.5) even WITHOUT client w/h (server uses stored footprint!)
    h.advance(1000);
    await a.send(op("rev_move", "move", { pid: "free_table", cx: -0.5, cz: -0.5, rot: 0 }, "home:main"));
    expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
    expect(resumedHost.drain()).toEqual([]);

    // 3. Rotate 3x2 rot_table at (-1, -2) -> post-rotation 2x3 spans z2=-2..0 intersecting floor_box!
    h.advance(1000);
    await a.send(op("rev_rot", "rotate", { pid: "rot_table" }, "home:main"));
    expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
    expect(resumedHost.drain()).toEqual([]);

    // 4. Forged place omitting w/h: forwarded frame to host MUST include active_table_uids for host authority check!
    h.advance(1000);
    await a.send(op("forged_place", "place", { item_id: "furn_wooden_table", cx: -0.5, cz: -0.5, rot: 0 }, "home:main"));
    expect(resumedHost.drain()[0]).toMatchObject({
      t: "home_op_req",
      req_id: "forged_place",
      active_table_uids: ["floor_box"],
    });

    // 5. Guest B closes table -> host receives updated empty tables_by_zone
    await b.send({ t: "table_leave", table_id: tableId });
    expect(resumedHost.drain()).toEqual([{ t: "home_active_tables", tables_by_zone: {} }]);
  });

  it("uses exact base bw/bh when straightening a 45-degree 4x3 indoor table to 90 deg adjacent to an active tabletop", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const a = await h.join(await generateTestIdentity());
    const b = await h.join(await generateTestIdentity());
    const updated = await homeFixture(h.put, {
      indoorItems: [
        // 4x3 table at 45 deg has 4x4 AABB in snapshot, plus exact unrotated base bw=4, bh=3 (starts non-overlapping at x2=-5)
        { uid: "diag_tbl", x2: -5, z2: -2, w: 4, h: 4, bw: 4, bh: 3, rot: 45 },
        // Active 2x2 tabletop box sits immediately to the right of target x2=-2..1 at x2=1..3 (column 4 of old 4x4 AABB!)
        { uid: "adj_box", x2: 1, z2: -2, w: 2, h: 2, bw: 2, bh: 2, rot: 0 },
      ],
      extraTables: [{ zone: "home:main", furn_uid: "adj_box", manifest_hash: h.tableHash }],
    });
    await host.send({ t: "home_snapshot", snapshot_manifest_hash: updated.hash });
    await host.send({ t: "home_table_rules", manifest_hash: h.tableHash, manifest: h.rules });
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    await host.send({ t: "set_guest_tier", target_fp: b.fp, tier: "assist" });
    await a.send({ t: "move", zone: "home:main", cx: -1, cz: -1 });
    await b.send({ t: "move", zone: "home:main", cx: 1, cz: -1 });
    await b.send({
      t: "table_open", game_id: "race", play_mode: "rules", source_kind: "furniture",
      furn_uid: "adj_box", manifest_hash: h.tableHash, box_version_hash: h.tableHash,
    });
    host.drain(); a.drain(); b.drain();

    // Straightening diag_tbl to 90 deg (rot=1 -> exact 3x4 = x2 -2..1) does NOT intersect adj_box (x2 1..3) -> forwarded to host!
    h.advance(1000);
    await a.send(op("straighten_90", "move", { pid: "diag_tbl", cx: -1.0, cz: -1.0, rot: 1, w: 3, h: 4 }, "home:main"));
    expect(a.drain()).toEqual([]);
    expect(host.drain()[0]).toMatchObject({ t: "home_op_req", req_id: "straighten_90", op: "move" });

    // Moving diag_tbl to 0 deg (rot=0 -> exact 4x3 = x2 -2..2) DOES intersect adj_box (even with spoofed w=1,h=1!) -> blocked by RoomDO!
    h.advance(1000);
    await a.send(op("overlap_0_spoofed", "move", { pid: "diag_tbl", cx: -1.0, cz: -1.0, rot: 0, w: 1, h: 1 }, "home:main"));
    expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
    expect(host.drain()).toEqual([]);
  });

  it("blocks outdoor ops targeting furniture occupied via real hb:<pid>:<slot> seat prefix", async () => {
    const h = await setup();
    const host = await h.join(h.host);
    const a = await h.join(await generateTestIdentity());
    const b = await h.join(await generateTestIdentity());
    const updated = await homeFixture(h.put, {
      outdoorExtra: {
        out_bench: { id: "out_bench", cx: 32, cz: 45, w: 2, h: 1, bw: 2, bh: 1, rot: 0, def_id: "furn_garden_bench", meta: {} },
      },
    });
    await host.send({ t: "home_snapshot", snapshot_manifest_hash: updated.hash });
    await host.send({ t: "set_guest_tier", target_fp: a.fp, tier: "full" });
    await b.send({ t: "state", zone: "outdoors", cx: 32, cz: 45, seat_uid: "hb:out_bench:0" });
    host.drain(); a.drain(); b.drain();

    for (const [id, action, args] of [
      ["hb_move", "move", { pid: "out_bench", cx: 32, cz: 46, rot: 0 }],
      ["hb_rot", "rotate", { pid: "out_bench" }],
      ["hb_stow", "stow", { pid: "out_bench" }],
      ["hb_place_over", "place", { item_id: "furn_desk_lamp", cx: 32, cz: 45, rot: 0, w: 1, h: 1 }],
    ] as const) {
      h.advance(1000);
      await a.send(op(id, action, { ...args }, "outdoors"));
      expect(a.drain()[0]).toMatchObject({ ok: false, code: "occupied" });
      expect(host.drain()).toEqual([]);
    }
  });
});
