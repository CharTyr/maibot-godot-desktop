import { describe, expect, it } from "vitest";
import worker from "../../src/index";
import { handleBlobGet, handleBlobPut } from "../../src/blobs";
import { sha256Hex } from "../../src/crypto";
import { homeFixture } from "../helpers/home_fixture";
import { LobbyDO } from "../../src/lobby_do";
import type { Env } from "../../src/protocol";
import { FakeDurableObjectState, createFakeNamespace } from "../helpers/fake_do";

function makeLobbyHarness(opts?: {
  nowFn?: () => number;
  staleShardTtlMs?: number;
  maxBlobs?: number;
  maxBlobTotalBytes?: number;
  blobWriteCapacity?: number;
  hardCap?: number;
  softCap?: number;
  envOverrides?: Partial<Env>;
}) {
  let now = 1_766_600_000_000;
  const state = new FakeDurableObjectState();
  const baseEnv: Partial<Env> = { ...opts?.envOverrides };
  const lobby = new LobbyDO(state.asDurableObjectState(), baseEnv as Env, {
    nowFn: opts?.nowFn ?? (() => now),
    staleShardTtlMs: opts?.staleShardTtlMs,
    maxBlobs: opts?.maxBlobs,
    maxBlobTotalBytes: opts?.maxBlobTotalBytes,
    blobWriteCapacity: opts?.blobWriteCapacity,
    hardCap: opts?.hardCap,
    softCap: opts?.softCap,
  });

  const env: Env = {
    LOBBY: createFakeNamespace(() => lobby),
    ROOM: createFakeNamespace(() => {
      throw new Error("ROOM unused in lobby test");
    }),
    ...opts?.envOverrides,
  };

  async function report(payload: Record<string, unknown>) {
    const res = await lobby.fetch(
      new Request("https://lobby.internal/internal/report", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      }),
    );
    expect(res.status).toBe(200);
  }

  async function match(body: Record<string, unknown>) {
    const res = await lobby.fetch(
      new Request("https://lobby.internal/match", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
      }),
    );
    return { status: res.status, data: (await res.json()) as Record<string, unknown> };
  }

  async function channels() {
    const res = await lobby.fetch(new Request("https://lobby.internal/channels"));
    return {
      status: res.status,
      data: (await res.json()) as {
        ok: boolean;
        cap: number;
        soft_cap: number;
        channels: Array<Record<string, unknown>>;
      },
    };
  }

  return {
    state,
    lobby,
    env,
    report,
    match,
    channels,
    advanceMs(ms: number) {
      now += ms;
    },
    getNow: () => now,
  };
}

describe("LobbyDO sharding, matchmaking, grace routing & stale cleanup", () => {
  it("prioritizes active_count DESC under soft cap 18, opens pub-(K+1) when all >= 18, and allows manual join up to hard cap 24", async () => {
    const h = makeLobbyHarness();

    // Empty lobby -> opens pub-1
    const first = await h.match({ mode: "auto" });
    expect(first.status).toBe(200);
    expect(first.data.room_id).toBe("pub-1");
    expect(first.data.display_label).toBe("公共 1 线");

    // Seed two shards under soft cap 18: pub-1 has more total count (10) but fewer active (2) than pub-2 (6 total, 5 active)
    await h.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 10, active_count: 2 });
    await h.report({ room_id: "pub-2", channel_id: 2, is_private: false, display_label: "公共 2 线", count: 6, active_count: 5 });

    const lively = await h.match({ mode: "auto" });
    expect(lively.data.room_id).toBe("pub-2");

    // Push pub-1 and pub-2 to >= 18 (18 and 21) -> auto mode opens pub-3!
    await h.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 18, active_count: 15 });
    await h.report({ room_id: "pub-2", channel_id: 2, is_private: false, display_label: "公共 2 线", count: 21, active_count: 20 });

    const overflow = await h.match({ mode: "auto" });
    expect(overflow.status).toBe(200);
    expect(overflow.data.room_id).toBe("pub-3");

    // Manual channel join to pub-2 at count=21 succeeds (friends can join 18..23!)
    const join2 = await h.match({ mode: "channel", channel_id: 2 });
    expect(join2.status).toBe(200);
    expect(join2.data.room_id).toBe("pub-2");
    expect(join2.data.count).toBe(21);

    // At hard cap 24, manual channel join is rejected with 409 room_full
    await h.report({ room_id: "pub-2", channel_id: 2, is_private: false, display_label: "公共 2 线", count: 24, active_count: 24 });
    const full2 = await h.match({ mode: "channel", channel_id: 2 });
    expect(full2.status).toBe(409);
    expect(full2.data.error).toBe("room_full");

    // GET /channels returns public shards ordered by channel_id with cap=24 & soft_cap=18
    const list = await h.channels();
    expect(list.status).toBe(200);
    expect(list.data.cap).toBe(24);
    expect(list.data.soft_cap).toBe(18);
    expect(list.data.channels).toEqual([
      { channel_id: 1, room_id: "pub-1", display_label: "公共 1 线", count: 18, active_count: 15, cap: 24, soft_cap: 18 },
      { channel_id: 2, room_id: "pub-2", display_label: "公共 2 线", count: 24, active_count: 24, cap: 24, soft_cap: 18 },
    ]);
  });

  it("honors runtime HARBOR_HARD_CAP / HARBOR_AUTO_SOFT_CAP env vars and LobbyOptions overrides across /match, /channels & /internal/report", async () => {
    // 1. Small cap via env (HARBOR_HARD_CAP=4 -> auto-scaled softCap=3)
    const hSmall = makeLobbyHarness({ envOverrides: { HARBOR_HARD_CAP: "4" } });
    const emptySmall = await hSmall.match({ mode: "auto" });
    expect(emptySmall.status).toBe(200);
    expect(emptySmall.data).toMatchObject({ room_id: "pub-1", cap: 4, soft_cap: 3 });

    // Report pub-1 at count=2 (< softCap 3) -> auto stays on pub-1
    await hSmall.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 2, active_count: 2 });
    expect((await hSmall.match({ mode: "auto" })).data).toMatchObject({ room_id: "pub-1", cap: 4, soft_cap: 3 });

    // Report pub-1 at count=3 (== softCap 3) -> auto opens pub-2, while manual channel join to pub-1 still succeeds (< 4)
    await hSmall.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 3, active_count: 3 });
    expect((await hSmall.match({ mode: "auto" })).data).toMatchObject({ room_id: "pub-2", cap: 4, soft_cap: 3 });
    expect((await hSmall.match({ mode: "channel", channel_id: 1 })).status).toBe(200);

    // Report pub-1 & passcode room at count=4 -> rejected with 409 room_full & cap=4
    await hSmall.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 4, active_count: 4 });
    const fullChannel = await hSmall.match({ mode: "channel", channel_id: 1 });
    expect(fullChannel.status).toBe(409);
    expect(fullChannel.data).toMatchObject({ error: "room_full", cap: 4, count: 4 });

    await hSmall.report({ room_id: "code-NYE", channel_id: null, is_private: true, display_label: "暗号 NYE", count: 4, active_count: 4 });
    const fullPasscode = await hSmall.match({ mode: "passcode", passcode: "NYE" });
    expect(fullPasscode.status).toBe(409);
    expect(fullPasscode.data).toMatchObject({ error: "room_full", cap: 4, count: 4 });

    const smallChannels = await hSmall.channels();
    expect(smallChannels.data).toEqual({
      ok: true,
      cap: 4,
      soft_cap: 3,
      channels: [
        { channel_id: 1, room_id: "pub-1", display_label: "公共 1 线", count: 4, active_count: 4, cap: 4, soft_cap: 3 },
      ],
    });

    // Fill all 99 channels to count=4 -> auto returns 503 all_rooms_full with cap=4
    for (let ch = 1; ch <= 99; ch++) {
      await hSmall.report({ room_id: `pub-${ch}`, channel_id: ch, is_private: false, display_label: `公共 ${ch} 线`, count: 4, active_count: 4 });
    }
    const allFull = await hSmall.match({ mode: "auto" });
    expect(allFull.status).toBe(503);
    expect(allFull.data).toEqual({ ok: false, error: "all_rooms_full", cap: 4 });

    // Drop pub-42 to count=3 (< hardCap 4) while all 99 >= softCap 3 -> fallback picks pub-42
    await hSmall.report({ room_id: "pub-42", channel_id: 42, is_private: false, display_label: "公共 42 线", count: 3, active_count: 3 });
    expect((await hSmall.match({ mode: "auto" })).data).toMatchObject({
      room_id: "pub-42",
      count: 3,
      cap: 4,
      soft_cap: 3,
    });

    // 2. Large cap via env (HARBOR_HARD_CAP=60 -> auto-scaled softCap=45), supporting >24 reports!
    const hLarge = makeLobbyHarness({ envOverrides: { HARBOR_HARD_CAP: "60" } });
    await hLarge.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 44, active_count: 40 });
    expect((await hLarge.match({ mode: "auto" })).data).toMatchObject({
      room_id: "pub-1",
      count: 44,
      cap: 60,
      soft_cap: 45,
    });

    await hLarge.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 45, active_count: 42 });
    expect((await hLarge.match({ mode: "auto" })).data).toMatchObject({
      room_id: "pub-2",
      count: 0,
      cap: 60,
      soft_cap: 45,
    });

    await hLarge.report({ room_id: "pub-1", channel_id: 1, is_private: false, display_label: "公共 1 线", count: 59, active_count: 55 });
    expect((await hLarge.match({ mode: "channel", channel_id: 1 })).data).toMatchObject({
      room_id: "pub-1",
      count: 59,
      cap: 60,
      soft_cap: 45,
    });
    expect((await hLarge.channels()).data).toEqual({
      ok: true,
      cap: 60,
      soft_cap: 45,
      channels: [
        { channel_id: 1, room_id: "pub-1", display_label: "公共 1 线", count: 59, active_count: 55, cap: 60, soft_cap: 45 },
      ],
    });

    // 3. LobbyOptions explicit override takes precedence over env
    const hOverride = makeLobbyHarness({
      envOverrides: { HARBOR_HARD_CAP: "24", HARBOR_AUTO_SOFT_CAP: "18" },
      hardCap: 40,
      softCap: 32,
    });
    expect((await hOverride.match({ mode: "auto" })).data).toMatchObject({ cap: 40, soft_cap: 32 });
    expect((await hOverride.channels()).data).toMatchObject({ cap: 40, soft_cap: 32 });
  });

  it("routes a player with an active grace seat straight back to their existing shard even when >= 18 or at 24", async () => {
    const h = makeLobbyHarness();
    const fp = "hb_0123456789abcdef";

    await h.report({
      room_id: "pub-1",
      channel_id: 1,
      is_private: false,
      display_label: "公共 1 线",
      count: 24,
      active_count: 20,
      grace_updates: {
        upsert: [{ fp_id: fp, grace_until_ms: h.getNow() + 50_000 }],
      },
    });
    await h.report({
      room_id: "pub-2",
      channel_id: 2,
      is_private: false,
      display_label: "公共 2 线",
      count: 5,
      active_count: 5,
    });

    // Auto match routes fp straight back to pub-1 with resumed_hint
    const autoBack = await h.match({ mode: "auto", fp_id: fp });
    expect(autoBack.status).toBe(200);
    expect(autoBack.data.room_id).toBe("pub-1");
    expect(autoBack.data.resumed_hint).toBe(true);

    // Channel match to full pub-1 also allows fp because of their reserved grace seat
    const chBack = await h.match({ mode: "channel", channel_id: 1, fp_id: fp });
    expect(chBack.status).toBe(200);
    expect(chBack.data.resumed_hint).toBe(true);

    // After grace expires, fp is no longer routed to full pub-1
    h.advanceMs(51_000);
    const afterExpiry = await h.match({ mode: "auto", fp_id: fp });
    expect(afterExpiry.data.room_id).toBe("pub-2");
    expect(afterExpiry.data.resumed_hint).toBeUndefined();
  });

  it("handles passcode rooms privately (never auto-filled, never in /channels) and cleans stale shards", async () => {
    const h = makeLobbyHarness({ staleShardTtlMs: 60_000 });

    const priv = await h.match({ mode: "passcode", passcode: "  cozy_tea-9 " });
    expect(priv.status).toBe(200);
    expect(priv.data.room_id).toBe("code-COZY_TEA-9");
    expect(priv.data.display_label).toBe("暗号 COZY_TEA-9");
    expect(priv.data.is_private).toBe(true);

    // Invalid passcodes rejected
    for (const bad of ["ab", "with space", "bad!code", "A".repeat(21)]) {
      const r = await h.match({ mode: "passcode", passcode: bad });
      expect(r.status).toBe(400);
      expect(r.data.error).toBe("invalid_passcode");
    }

    // Report private room active -> MUST NOT appear in /channels or auto match!
    await h.report({
      room_id: "code-COZY_TEA-9",
      channel_id: null,
      is_private: true,
      display_label: "暗号 COZY_TEA-9",
      count: 6,
      active_count: 6,
    });
    expect((await h.channels()).data.channels).toEqual([]);
    expect((await h.match({ mode: "auto" })).data.room_id).toBe("pub-1");

    // Stale shard cleanup after TTL (and GET /channels performs 0 SQLite writes!)
    await h.report({ room_id: "pub-4", channel_id: 4, is_private: false, display_label: "公共 4 线", count: 3, active_count: 3 });
    const writesBeforeChannels = h.state.sql.writeStatements;
    expect((await h.channels()).data.channels).toHaveLength(1);
    expect(h.state.sql.writeStatements).toBe(writesBeforeChannels);
    h.advanceMs(61_000);
    expect((await h.channels()).data.channels).toEqual([]);
    expect(h.state.sql.writeStatements).toBe(writesBeforeChannels);

    // P3-3: POST /match rejects payloads > 4096 bytes with 413
    const oversizedMatch = await h.lobby.fetch(
      new Request("https://lobby.internal/match", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ mode: "auto", pad: "x".repeat(4200) }),
      }),
    );
    expect(oversizedMatch.status).toBe(413);
    expect(((await oversizedMatch.json()) as Record<string, unknown>).error).toBe("payload_too_large");
  });
});

describe("Content-addressed /blob/:hash cache & SQLite backing store", () => {
  it("stores valid JSON matching SHA-256, serves immutable headers, rejects bad hashes/oversize/invalid JSON, and prunes LRU", async () => {
    const h = makeLobbyHarness({ maxBlobs: 2 });

    const payload = JSON.stringify({ kind: "voxel_paint_book", version: 1, palette: ["#422A2D", "#F4EAD5"] });
    const bytes = new TextEncoder().encode(payload);
    const hash = await sha256Hex(bytes);

    // PUT valid blob
    const putRes = await handleBlobPut(
      hash,
      new Request(`https://harbor.test/blob/${hash}`, {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: bytes,
      }),
      h.env,
    );
    expect(putRes.status).toBe(200);
    expect(putRes.headers.get("Cache-Control")).toBe("public, max-age=604800, immutable");
    expect(putRes.headers.get("ETag")).toBe(`"${hash}"`);

    // GET blob returns exact JSON
    const getRes = await handleBlobGet(
      hash,
      new Request(`https://harbor.test/blob/${hash}`, { method: "GET" }),
      h.env,
    );
    expect(getRes.status).toBe(200);
    expect(await getRes.text()).toBe(payload);
    expect(getRes.headers.get("Cache-Control")).toBe("public, max-age=604800, immutable");

    // If-None-Match returns 304
    const notMod = await handleBlobGet(
      hash,
      new Request(`https://harbor.test/blob/${hash}`, {
        method: "GET",
        headers: { "If-None-Match": `"${hash}"` },
      }),
      h.env,
    );
    expect(notMod.status).toBe(304);

    // Reject hash mismatch
    const wrongHash = "0".repeat(64);
    const mismatchRes = await handleBlobPut(
      wrongHash,
      new Request(`https://harbor.test/blob/${wrongHash}`, { method: "PUT", body: bytes }),
      h.env,
    );
    expect(mismatchRes.status).toBe(400);
    expect(((await mismatchRes.json()) as Record<string, unknown>).error).toBe("hash_mismatch");

    // Reject invalid JSON (even with matching SHA-256!)
    const badJsonBytes = new TextEncoder().encode("{not valid json");
    const badJsonHash = await sha256Hex(badJsonBytes);
    const badJsonRes = await handleBlobPut(
      badJsonHash,
      new Request(`https://harbor.test/blob/${badJsonHash}`, { method: "PUT", body: badJsonBytes }),
      h.env,
    );
    expect(badJsonRes.status).toBe(400);
    expect(((await badJsonRes.json()) as Record<string, unknown>).error).toBe("invalid_json");

    // Reject > 24,576 bytes
    const bigBody = JSON.stringify({ pad: "x".repeat(25_000) });
    const bigBytes = new TextEncoder().encode(bigBody);
    const bigHash = await sha256Hex(bigBytes);
    const bigRes = await handleBlobPut(
      bigHash,
      new Request(`https://harbor.test/blob/${bigHash}`, { method: "PUT", body: bigBytes }),
      h.env,
    );
    expect(bigRes.status).toBe(413);

    // LRU pruning (maxBlobs = 2): inserting 2 more blobs evicts the oldest first blob
    h.advanceMs(1000);
    const b2 = new TextEncoder().encode(JSON.stringify({ id: 2 }));
    const h2 = await sha256Hex(b2);
    expect((await handleBlobPut(h2, new Request(`https://harbor.test/blob/${h2}`, { method: "PUT", body: b2 }), h.env)).status).toBe(200);

    h.advanceMs(1000);
    const b3 = new TextEncoder().encode(JSON.stringify({ id: 3 }));
    const h3 = await sha256Hex(b3);
    expect((await handleBlobPut(h3, new Request(`https://harbor.test/blob/${h3}`, { method: "PUT", body: b3 }), h.env)).status).toBe(200);

    const evicted = await handleBlobGet(hash, new Request(`https://harbor.test/blob/${hash}`), h.env);
    expect(evicted.status).toBe(404);
    const kept = await handleBlobGet(h3, new Request(`https://harbor.test/blob/${h3}`), h.env);
    expect(kept.status).toBe(200);
  });

  it("rejects UTF-8 BOM blobs, enforces streaming size cap, applies per-IP new-blob rate limit (0 cost on dedup), and refreshes last_access_ms lazily", async () => {
    const h = makeLobbyHarness({ maxBlobs: 2, blobWriteCapacity: 2 });

    // 1. UTF-8 BOM prefixed JSON: must NOT silently strip BOM and store hash-mismatched bytes!
    const rawJson = new TextEncoder().encode('{"ok":true}');
    const bomBytes = new Uint8Array(3 + rawJson.byteLength);
    bomBytes.set([0xef, 0xbb, 0xbf], 0);
    bomBytes.set(rawJson, 3);
    const bomHash = await sha256Hex(bomBytes);
    const bomRes = await handleBlobPut(
      bomHash,
      new Request(`https://harbor.test/blob/${bomHash}`, {
        method: "PUT",
        body: bomBytes,
      }),
      h.env,
    );
    expect(bomRes.status).toBe(400);
    expect(((await bomRes.json()) as Record<string, unknown>).error).toBe("invalid_json");

    // 2. Streaming oversize body (no Content-Length header) aborted at > 24,576 bytes -> 413
    const stream = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(new Uint8Array(16_000).fill(0x61));
        controller.enqueue(new Uint8Array(10_000).fill(0x62));
        controller.close();
      },
    });
    const streamHash = "a".repeat(64);
    const streamReq = new Request(`https://harbor.test/blob/${streamHash}`, {
      method: "PUT",
      body: stream,
      duplex: "half",
    } as RequestInit);
    const streamRes = await handleBlobPut(streamHash, streamReq, h.env);
    expect(streamRes.status).toBe(413);

    // 3. Per-IP new-blob rate limit (capacity=2), while duplicate PUT consumes 0 quota & 0 SQLite writes
    const p1 = new TextEncoder().encode(JSON.stringify({ slot: 1 }));
    const h1 = await sha256Hex(p1);
    const p2 = new TextEncoder().encode(JSON.stringify({ slot: 2 }));
    const h2 = await sha256Hex(p2);
    const p3 = new TextEncoder().encode(JSON.stringify({ slot: 3 }));
    const h3 = await sha256Hex(p3);

    const putBlob = (hash: string, body: Uint8Array, ip: string) =>
      handleBlobPut(
        hash,
        new Request(`https://harbor.test/blob/${hash}`, {
          method: "PUT",
          headers: { "CF-Connecting-IP": ip },
          body,
        }),
        h.env,
      );

    expect((await putBlob(h1, p1, "198.51.100.1")).status).toBe(200);
    h.advanceMs(1000);
    expect((await putBlob(h2, p2, "198.51.100.1")).status).toBe(200);

    // Duplicate upload of h1 costs 0 quota & 0 SQLite writes even though bucket is empty!
    const writesBeforeDedup = h.state.sql.writeStatements;
    expect((await putBlob(h1, p1, "198.51.100.1")).status).toBe(200);
    expect(h.state.sql.writeStatements).toBe(writesBeforeDedup);

    // 3rd NEW blob from same IP is rate limited with 429
    const limited = await putBlob(h3, p3, "198.51.100.1");
    expect(limited.status).toBe(429);
    expect(((await limited.json()) as Record<string, unknown>).error).toBe("blob_rate_limited");

    // 4. Lazy last_access_ms refresh (>10 min): accessing h1 keeps h1 alive over h2 when h3 arrives from another IP
    h.advanceMs(11 * 60 * 1000);
    expect((await handleBlobGet(h1, new Request(`https://harbor.test/blob/${h1}`), h.env)).status).toBe(200);
    // Repeated GET within 10 min performs 0 SQLite writes!
    const writesAfterTouch = h.state.sql.writeStatements;
    expect((await handleBlobGet(h1, new Request(`https://harbor.test/blob/${h1}`), h.env)).status).toBe(200);
    expect(h.state.sql.writeStatements).toBe(writesAfterTouch);

    // Inserting h3 from another IP evicts h2 (oldest last_access_ms), preserving recently accessed h1!
    expect((await putBlob(h3, p3, "198.51.100.2")).status).toBe(200);
    expect((await handleBlobGet(h1, new Request(`https://harbor.test/blob/${h1}`), h.env)).status).toBe(200);
    expect((await handleBlobGet(h2, new Request(`https://harbor.test/blob/${h2}`), h.env)).status).toBe(404);
  });

  it("scales non-local per-IP blob write capacity & refill with hardCap (max(48, hardCap * 2), refill cap/120) and supports HARBOR_AUTO_SOFT_CAP='auto'", async () => {
    // 1. High-capacity room (HARBOR_HARD_CAP=60, HARBOR_AUTO_SOFT_CAP="auto") -> cap=60, soft_cap=45, blobWriteCapacity=120, refill=1/s
    const hHigh = makeLobbyHarness({
      envOverrides: {
        ALLOW_LOCAL_MULTI_CLIENT: "0",
        HARBOR_HARD_CAP: "60",
        HARBOR_AUTO_SOFT_CAP: "auto",
      },
    });
    expect((await hHigh.match({ mode: "auto" })).data).toMatchObject({
      room_id: "pub-1",
      cap: 60,
      soft_cap: 45,
    });

    const natIp = "203.0.113.55";
    for (let i = 0; i < 120; i++) {
      const body = new TextEncoder().encode(JSON.stringify({ nat_blob: i }));
      const hash = await sha256Hex(body);
      const res = await handleBlobPut(
        hash,
        new Request(`https://harbor.test/blob/${hash}`, {
          method: "PUT",
          headers: { "CF-Connecting-IP": natIp },
          body,
        }),
        hHigh.env,
      );
      expect(res.status, `blob #${i} should succeed under scaled capacity 120`).toBe(200);
    }

    // 121st unique blob from same NAT IP hits 429 blob_rate_limited
    const overflowBody = new TextEncoder().encode(JSON.stringify({ nat_blob: 120 }));
    const overflowHash = await sha256Hex(overflowBody);
    const overflowRes = await handleBlobPut(
      overflowHash,
      new Request(`https://harbor.test/blob/${overflowHash}`, {
        method: "PUT",
        headers: { "CF-Connecting-IP": natIp },
        body: overflowBody,
      }),
      hHigh.env,
    );
    expect(overflowRes.status).toBe(429);
    expect(((await overflowRes.json()) as Record<string, unknown>).error).toBe("blob_rate_limited");

    // Refill scales to cap / 120 = 120 / 120 = 1 token/sec -> advancing 1000ms unlocks 1 more write
    hHigh.advanceMs(1000);
    const refilledRes = await handleBlobPut(
      overflowHash,
      new Request(`https://harbor.test/blob/${overflowHash}`, {
        method: "PUT",
        headers: { "CF-Connecting-IP": natIp },
        body: overflowBody,
      }),
      hHigh.env,
    );
    expect(refilledRes.status).toBe(200);

    // 2. Default hardCap=24 keeps legacy capacity=48 and refill=48/120 (0.4/s -> 2500ms per token)
    const hDefault = makeLobbyHarness({
      envOverrides: {
        ALLOW_LOCAL_MULTI_CLIENT: "0",
        HARBOR_HARD_CAP: "24",
        HARBOR_AUTO_SOFT_CAP: "auto",
      },
    });
    expect((await hDefault.match({ mode: "auto" })).data).toMatchObject({ cap: 24, soft_cap: 18 });
    for (let i = 0; i < 48; i++) {
      const body = new TextEncoder().encode(JSON.stringify({ def_blob: i }));
      const hash = await sha256Hex(body);
      const res = await handleBlobPut(
        hash,
        new Request(`https://harbor.test/blob/${hash}`, {
          method: "PUT",
          headers: { "CF-Connecting-IP": natIp },
          body,
        }),
        hDefault.env,
      );
      expect(res.status).toBe(200);
    }
    const defOver = new TextEncoder().encode(JSON.stringify({ def_blob: 48 }));
    const defOverHash = await sha256Hex(defOver);
    expect(
      (
        await handleBlobPut(
          defOverHash,
          new Request(`https://harbor.test/blob/${defOverHash}`, {
            method: "PUT",
            headers: { "CF-Connecting-IP": natIp },
            body: defOver,
          }),
          hDefault.env,
        )
      ).status,
    ).toBe(429);

    // 3. Explicit LobbyOptions.blobWriteCapacity still overrides hardCap scaling
    const hOverride = makeLobbyHarness({
      envOverrides: { ALLOW_LOCAL_MULTI_CLIENT: "0", HARBOR_HARD_CAP: "60" },
      blobWriteCapacity: 2,
    });
    for (let i = 0; i < 2; i++) {
      const body = new TextEncoder().encode(JSON.stringify({ ov_blob: i }));
      const hash = await sha256Hex(body);
      expect(
        (
          await handleBlobPut(
            hash,
            new Request(`https://harbor.test/blob/${hash}`, {
              method: "PUT",
              headers: { "CF-Connecting-IP": natIp },
              body,
            }),
            hOverride.env,
          )
        ).status,
      ).toBe(200);
    }
    const ov3 = new TextEncoder().encode(JSON.stringify({ ov_blob: 2 }));
    const ov3Hash = await sha256Hex(ov3);
    expect(
      (
        await handleBlobPut(
          ov3Hash,
          new Request(`https://harbor.test/blob/${ov3Hash}`, {
            method: "PUT",
            headers: { "CF-Connecting-IP": natIp },
            body: ov3,
          }),
          hOverride.env,
        )
      ).status,
    ).toBe(429);
  });
});

describe("Home pattern dependencies", () => {
  it("accepts grouped and legacy patterns at the default quota and rejects missing or mismatched artwork", async () => {
    const h = makeLobbyHarness({ envOverrides: { HARBOR_HARD_CAP: "24" } });
    const put = async (hash: string, body: string) => {
      const req = new Request("https://worker.test/blob/" + hash, {
        method: "PUT", body, headers: { "CF-Connecting-IP": "127.0.0.1" },
      });
      expect((await handleBlobPut(hash, req, h.env)).status).toBe(200);
    };
    async function upload(value: unknown) {
      const body = JSON.stringify(value);
      const hash = await sha256Hex(new TextEncoder().encode(body));
      await put(hash, body);
      return hash;
    }
    async function inspect(patterns: Record<string, string>) {
      const { hash } = await homeFixture(put, { patterns });
      return (await h.lobby.fetch(new Request("https://lobby.internal/internal/snapshot/" + hash))).status;
    }
    const patterns = Array.from({ length: 50 }, (_, i) => ({
      id: "des_s16_" + i, kind: "s16", name: "图案" + i, px: i.toString(16).padStart(256, "0"), rev: 1,
    }));
    const hash = await upload({ patterns });
    const refs = Object.fromEntries(patterns.map(art => [art.id, hash]));
    expect(await inspect(refs)).toBe(200);
    expect(await inspect(refs)).toBe(200);
    const art = patterns[0]!;
    expect(await inspect({ [art.id]: await upload(art) })).toBe(200);
    expect(await inspect({ [art.id]: hash })).toBe(400);
    expect(await inspect({ [art.id]: await upload({ patterns: [art, art] }) })).toBe(400);
    expect(await inspect({ [art.id]: await upload({ ...art, px: "x".repeat(256) }) })).toBe(400);
    h.state.sql.exec("DELETE FROM blobs WHERE hash = ?", hash);
    expect(await inspect(refs)).toBe(400);
  });
});

describe("Backing store presence checks", () => {
  it("reports evictions without spending write tokens and respects the same-IP refill", async () => {
    const h = makeLobbyHarness({ maxBlobs: 2, envOverrides: { HARBOR_HARD_CAP: "24" } });
    const check = (hashes: unknown[]) => worker.fetch(new Request("https://worker.test/blobs/missing", {
      method: "POST", body: JSON.stringify({ hashes }),
    }), h.env, {} as ExecutionContext);
    const items = await Promise.all(Array.from({ length: 49 }, async (_, i) => {
      const body = JSON.stringify({ id: i });
      const hash = await sha256Hex(new TextEncoder().encode(body));
      return { hash, body };
    }));
    const hashes = items.map(item => item.hash);
    const put = (index: number, ip = "127.0.0.1") => {
      const { hash, body } = items[index]!;
      return handleBlobPut(hash, new Request("https://worker.test/blob/" + hash, {
        method: "PUT", body, headers: { "CF-Connecting-IP": ip },
      }), h.env);
    };
    expect((await check(["bad"])).status).toBe(400);
    expect((await check([])).status).toBe(400);
    expect((await check([...hashes, ...hashes])).status).toBe(413);
    expect(await (await check(hashes)).json()).toEqual({ ok: true, missing: hashes });
    for (let i = 0; i < 48; ++i) {
      expect((await put(i)).status).toBe(200);
      h.advanceMs(1);
    }
    const writes = h.state.sql.writeStatements;
    const probe = await check([hashes[0], hashes[46], hashes[47], hashes[48]]);
    expect(await probe.json()).toEqual({ ok: true, missing: [hashes[0], hashes[48]] });
    expect(h.state.sql.writeStatements).toBe(writes);
    expect((await put(47)).status).toBe(200);
    const limited = await put(48);
    expect(limited.status).toBe(429);
    const delay = (await limited.json<{ retry_after_ms: number }>()).retry_after_ms;
    expect(delay).toBeGreaterThan(2400);
    expect((await put(0, "127.0.0.2")).status).toBe(200);
    h.advanceMs(delay);
    expect((await put(48)).status).toBe(200);
    expect(await (await check([hashes[0], hashes[48]])).json()).toEqual({ ok: true, missing: [] });
  });
});

describe("Snapshot repair under storage pressure", () => {
  it.each([{ maxBlobs: 3 }, { maxBlobTotalBytes: 24 }])(
    "keeps the other verified dependencies when replacing a missing blob at %o", async opts => {
      const h = makeLobbyHarness(opts);
      const blobs = await Promise.all([1, 2, 3, 4].map(async id => {
        const body = JSON.stringify({ id });
        return { hash: await sha256Hex(new TextEncoder().encode(body)), body };
      }));
      const put = async (i: number) => {
        const { hash, body } = blobs[i]!;
        h.advanceMs(100);
        const request = new Request("https://worker.test/blob/" + hash, { method: "PUT", body });
        expect((await handleBlobPut(hash, request, h.env)).status).toBe(200);
      };
      const check = async () => {
        h.advanceMs(100);
        const hashes = blobs.slice(0, 3).map(b => b.hash);
        const response = await h.lobby.fetch(new Request("https://lobby.internal/blobs/missing", {
          method: "POST", body: JSON.stringify({ hashes }),
        }));
        return (await response.json<{ missing: string[] }>()).missing;
      };
      for (let i = 0; i < 4; i++) await put(i);
      expect(await check()).toEqual([blobs[0]!.hash]);
      await put(0);
      expect(await check()).toEqual([]);
      expect(h.state.sql.exec("SELECT COUNT(*) AS n FROM blobs").toArray()[0]?.n).toBe(3);
    });
});
