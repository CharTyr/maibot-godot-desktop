import { describe, expect, it } from "vitest";
import { handleBlobGet, handleBlobPut } from "../../src/blobs";
import { sha256Hex } from "../../src/crypto";
import { LobbyDO } from "../../src/lobby_do";
import type { Env } from "../../src/protocol";
import { FakeDurableObjectState, createFakeNamespace } from "../helpers/fake_do";

function makeLobbyHarness(opts?: {
  nowFn?: () => number;
  staleShardTtlMs?: number;
  maxBlobs?: number;
  maxBlobTotalBytes?: number;
}) {
  let now = 1_766_600_000_000;
  const state = new FakeDurableObjectState();
  const lobby = new LobbyDO(state.asDurableObjectState(), {} as Env, {
    nowFn: opts?.nowFn ?? (() => now),
    staleShardTtlMs: opts?.staleShardTtlMs,
    maxBlobs: opts?.maxBlobs,
    maxBlobTotalBytes: opts?.maxBlobTotalBytes,
  });

  const env: Env = {
    LOBBY: createFakeNamespace(() => lobby),
    ROOM: createFakeNamespace(() => {
      throw new Error("ROOM unused in lobby test");
    }),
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
    return { status: res.status, data: (await res.json()) as { ok: boolean; channels: Array<Record<string, unknown>> } };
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

    // GET /channels returns public shards ordered by channel_id with cap=24
    const list = await h.channels();
    expect(list.status).toBe(200);
    expect(list.data.channels).toEqual([
      { channel_id: 1, room_id: "pub-1", display_label: "公共 1 线", count: 18, active_count: 15, cap: 24 },
      { channel_id: 2, room_id: "pub-2", display_label: "公共 2 线", count: 24, active_count: 24, cap: 24 },
    ]);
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

    // Stale shard cleanup after TTL
    await h.report({ room_id: "pub-4", channel_id: 4, is_private: false, display_label: "公共 4 线", count: 3, active_count: 3 });
    expect((await h.channels()).data.channels).toHaveLength(1);
    h.advanceMs(61_000);
    expect((await h.channels()).data.channels).toEqual([]);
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
});
