import { type ChildProcess, spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { sha256Hex } from "../../src/crypto";
import { HARBOR_UTC_OFFSET_SEC, HARBOR_WEATHER_SEED } from "../../src/protocol";
import { buildHelloMessage, generateTestIdentity } from "../helpers/crypto_client";

const WORKER_ROOT = fileURLToPath(new URL("../..", import.meta.url).href);

function getFreePort(): Promise<number> {
  return new Promise((resolve, reject) => {
    const srv = createServer();
    srv.unref();
    srv.on("error", reject);
    srv.listen(0, "127.0.0.1", () => {
      const addr = srv.address();
      if (!addr || typeof addr === "string") {
        srv.close(() => reject(new Error("Could not allocate TCP port")));
        return;
      }
      const port = addr.port;
      srv.close(() => resolve(port));
    });
  });
}

class LiveWsClient {
  readonly ws: WebSocket;
  private readonly queue: Array<{ raw: string; json: Record<string, unknown> }> = [];
  private readonly waiters: Array<{
    pred: (msg: Record<string, unknown>) => boolean;
    resolve: (entry: { raw: string; json: Record<string, unknown> }) => void;
    reject: (err: Error) => void;
    timer: ReturnType<typeof setTimeout>;
  }> = [];

  private constructor(ws: WebSocket) {
    this.ws = ws;
    ws.addEventListener("message", (ev) => {
      const raw = typeof ev.data === "string" ? ev.data : new TextDecoder().decode(ev.data as ArrayBuffer);
      let json: Record<string, unknown>;
      try {
        json = JSON.parse(raw) as Record<string, unknown>;
      } catch {
        json = { _raw: raw };
      }
      const idx = this.waiters.findIndex((w) => w.pred(json));
      if (idx >= 0) {
        const waiter = this.waiters.splice(idx, 1)[0]!;
        clearTimeout(waiter.timer);
        waiter.resolve({ raw, json });
      } else {
        this.queue.push({ raw, json });
      }
    });
  }

  static connect(url: string): Promise<LiveWsClient> {
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(url);
      const timer = setTimeout(() => {
        ws.close();
        reject(new Error(`WebSocket connect timeout: ${url}`));
      }, 10_000);
      ws.addEventListener("open", () => {
        clearTimeout(timer);
        resolve(new LiveWsClient(ws));
      });
      ws.addEventListener("error", () => {
        clearTimeout(timer);
        reject(new Error(`WebSocket connect error: ${url}`));
      });
    });
  }

  send(payload: Record<string, unknown> | string): void {
    this.ws.send(typeof payload === "string" ? payload : JSON.stringify(payload));
  }

  waitFor(
    pred: (msg: Record<string, unknown>) => boolean,
    label = "message",
    timeoutMs = 8000,
  ): Promise<{ raw: string; json: Record<string, unknown> }> {
    const idx = this.queue.findIndex((entry) => pred(entry.json));
    if (idx >= 0) {
      return Promise.resolve(this.queue.splice(idx, 1)[0]!);
    }
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        const wIdx = this.waiters.findIndex((w) => w.timer === timer);
        if (wIdx >= 0) this.waiters.splice(wIdx, 1);
        reject(new Error(`Timeout waiting for ${label}; queued=${JSON.stringify(this.queue.map((q) => q.json))}`));
      }, timeoutMs);
      this.waiters.push({ pred, resolve, reject, timer });
    });
  }

  close(): void {
    if (this.ws.readyState === WebSocket.OPEN || this.ws.readyState === WebSocket.CONNECTING) {
      this.ws.close();
    }
  }
}

async function waitForHealth(baseUrl: string, proc: ChildProcess, logs: string[]): Promise<void> {
  const deadline = Date.now() + 25_000;
  while (Date.now() < deadline) {
    if (proc.exitCode !== null) {
      throw new Error(`wrangler dev exited early (${proc.exitCode}):\n${logs.join("")}`);
    }
    try {
      const res = await fetch(`${baseUrl}/health`);
      if (res.ok) {
        return;
      }
    } catch {
      // Still booting
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error(`wrangler dev did not become healthy in time:\n${logs.join("")}`);
}

describe("Live wrangler dev --local HTTP + multi-client WebSocket E2E", () => {
  let port = 0;
  let baseUrl = "";
  let wsBaseUrl = "";
  let persistDir = "";
  let proc: ChildProcess | null = null;
  const serverLogs: string[] = [];

  beforeAll(async () => {
    port = await getFreePort();
    baseUrl = `http://127.0.0.1:${port}`;
    wsBaseUrl = `ws://127.0.0.1:${port}`;
    persistDir = mkdtempSync(join(tmpdir(), "harbor-worker-e2e-"));

    const wranglerBin = join(WORKER_ROOT, "node_modules", ".bin", "wrangler");
    proc = spawn(
      wranglerBin,
      [
        "dev",
        "--local",
        "--ip",
        "127.0.0.1",
        "--port",
        String(port),
        "--persist-to",
        persistDir,
        "--var",
        "ALLOW_LOCAL_MULTI_CLIENT:1",
        "--var",
        "GRACE_TTL_MS:1400",
        "--show-interactive-dev-session=false",
      ],
      {
        cwd: WORKER_ROOT,
        env: {
          ...process.env,
          PATH: `/opt/zerobrew/bin:${process.env.PATH ?? ""}`,
          CI: "1",
        },
        stdio: ["ignore", "pipe", "pipe"],
      },
    );

    proc.stdout?.on("data", (chunk) => serverLogs.push(String(chunk)));
    proc.stderr?.on("data", (chunk) => serverLogs.push(String(chunk)));

    await waitForHealth(baseUrl, proc, serverLogs);
  }, 30_000);

  afterAll(async () => {
    if (proc && proc.exitCode === null) {
      proc.kill("SIGTERM");
      await new Promise<void>((resolve) => {
        const timer = setTimeout(() => {
          proc?.kill("SIGKILL");
          resolve();
        }, 4000);
        proc?.once("exit", () => {
          clearTimeout(timer);
          resolve();
        });
      });
    }
    if (persistDir) {
      rmSync(persistDir, { recursive: true, force: true });
    }
  });

  it("runs complete Harbor protocol end-to-end across HTTP blobs, matchmaking, 3 live WS peers, earshot culling, fishing, furniture co-sit, atomic drop claim, grace reconnect, bye & alarm expiry", async () => {
    // 1. Health check
    const healthRes = await fetch(`${baseUrl}/health`);
    expect(healthRes.status).toBe(200);
    const health = (await healthRes.json()) as Record<string, unknown>;
    expect(health.ok).toBe(true);
    expect(health.utc_offset_sec).toBe(HARBOR_UTC_OFFSET_SEC);
    expect(health.weather_seed).toBe(HARBOR_WEATHER_SEED);

    // 2. Content-addressed blob upload & fetch
    const paintBook = JSON.stringify({
      schema: "voxel_paint_book_v1",
      hero: "麦麦",
      layers: { hair: "#D97736", coat: "#F4EAD5" },
    });
    const paintBytes = new TextEncoder().encode(paintBook);
    const paintHash = await sha256Hex(paintBytes);

    const putBlob = await fetch(`${baseUrl}/blob/${paintHash}`, {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: paintBytes,
    });
    expect(putBlob.status).toBe(200);
    expect(putBlob.headers.get("Cache-Control")).toBe("public, max-age=604800, immutable");

    const getBlob = await fetch(`${baseUrl}/blob/${paintHash}`);
    expect(getBlob.status).toBe(200);
    expect(await getBlob.text()).toBe(paintBook);
    expect(getBlob.headers.get("Cache-Control")).toBe("public, max-age=604800, immutable");
    expect(getBlob.headers.get("ETag")).toBe(`"${paintHash}"`);

    const notModified = await fetch(`${baseUrl}/blob/${paintHash}`, {
      headers: { "If-None-Match": `"${paintHash}"` },
    });
    expect(notModified.status).toBe(304);

    // Reject hash mismatch and oversize (> 24 KB) on live worker
    const badPut = await fetch(`${baseUrl}/blob/${"f".repeat(64)}`, {
      method: "PUT",
      body: paintBytes,
    });
    expect(badPut.status).toBe(400);

    const bigPayload = new TextEncoder().encode(JSON.stringify({ pad: "z".repeat(25_000) }));
    const bigHash = await sha256Hex(bigPayload);
    const bigPut = await fetch(`${baseUrl}/blob/${bigHash}`, {
      method: "PUT",
      body: bigPayload,
    });
    expect(bigPut.status).toBe(413);

    // P2-1: Reject UTF-8 BOM-prefixed blob (never strip BOM and corrupt content hash)
    const bomInner = new TextEncoder().encode('{"bom":true}');
    const bomBytes = new Uint8Array(3 + bomInner.byteLength);
    bomBytes.set([0xef, 0xbb, 0xbf], 0);
    bomBytes.set(bomInner, 3);
    const bomHash = await sha256Hex(bomBytes);
    const bomPut = await fetch(`${baseUrl}/blob/${bomHash}`, {
      method: "PUT",
      body: bomBytes,
    });
    expect(bomPut.status).toBe(400);

    // P3-1: Malformed URI encoding on /ws/* returns 400 invalid_room_id (not 500)
    const badUri = await fetch(`${baseUrl}/ws/%E0%A4%A`);
    expect(badUri.status).toBe(400);
    expect(((await badUri.json()) as Record<string, unknown>).error).toBe("invalid_room_id");

    // P3-3: Oversized POST /match (> 4096 bytes) returns 413
    const bigMatch = await fetch(`${baseUrl}/match`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ mode: "auto", pad: "x".repeat(4200) }),
    });
    expect(bigMatch.status).toBe(413);

    // 3. Matchmaking (auto + passcode)
    const matchRes = await fetch(`${baseUrl}/match`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ mode: "auto" }),
    });
    expect(matchRes.status).toBe(200);
    const matchData = (await matchRes.json()) as Record<string, unknown>;
    expect(matchData.room_id).toBe("pub-1");
    expect(matchData.ws_path).toBe("/ws/pub-1");

    const privMatchRes = await fetch(`${baseUrl}/match`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ mode: "passcode", passcode: "harbor_7" }),
    });
    expect(privMatchRes.status).toBe(200);
    const privData = (await privMatchRes.json()) as Record<string, unknown>;
    expect(privData.room_id).toBe("code-HARBOR_7");
    expect(privData.display_label).toBe("暗号 HARBOR_7");

    // 4. Connect 3 real RSA-2048 WebSocket clients to pub-1
    const [idAlice, idBob, idCarol] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    const alice = await LiveWsClient.connect(`${wsBaseUrl}${matchData.ws_path as string}`);
    const bob = await LiveWsClient.connect(`${wsBaseUrl}${matchData.ws_path as string}`);
    const carol = await LiveWsClient.connect(`${wsBaseUrl}${matchData.ws_path as string}`);

    try {
      alice.send(
        await buildHelloMessage(idAlice, "pub-1", {
          name: "麦麦",
          home: "青草岛",
          appearance_hash: paintHash,
          cx: 40,
          cz: 40,
        }),
      );
      const aliceWelcome = (await alice.waitFor((m) => m.t === "welcome", "alice welcome")).json;
      expect(aliceWelcome.room_id).toBe("pub-1");
      expect(aliceWelcome.utc_offset_sec).toBe(HARBOR_UTC_OFFSET_SEC);
      expect(aliceWelcome.weather_seed).toBe(HARBOR_WEATHER_SEED);
      expect(aliceWelcome.resumed).toBe(false);

      bob.send(
        await buildHelloMessage(idBob, "pub-1", {
          name: "阿树",
          home: "松岚湖",
          is_lake: true,
          cx: 46,
          cz: 40,
        }),
      );
      await bob.waitFor((m) => m.t === "welcome", "bob welcome");
      await alice.waitFor((m) => m.t === "peer_joined" && (m.peer as Record<string, unknown>)?.fp_id === idBob.fp_id, "alice sees bob");

      carol.send(
        await buildHelloMessage(idCarol, "pub-1", {
          name: "小风",
          home: "暖湾岛",
          cx: 72,
          cz: 40,
        }),
      );
      await carol.waitFor((m) => m.t === "welcome", "carol welcome");
      await alice.waitFor((m) => m.t === "peer_joined" && (m.peer as Record<string, unknown>)?.fp_id === idCarol.fp_id, "alice sees carol");

      // Verify /channels reflects live count=3
      await new Promise((r) => setTimeout(r, 120));
      const chRes = await fetch(`${baseUrl}/channels`);
      const chData = (await chRes.json()) as { ok: boolean; channels: Array<Record<string, unknown>> };
      expect(chData.channels).toContainEqual({
        channel_id: 1,
        room_id: "pub-1",
        display_label: "公共 1 线",
        count: 3,
        active_count: 3,
        cap: 24,
      });

      // 5. Zero-wakeup ping -> pong auto-response
      alice.send('{"t":"ping"}');
      const pong = await alice.waitFor((m) => m.t === "pong", "pong");
      expect(pong.raw).toBe('{"t":"pong"}');

      // 6. Move + Spatial earshot chat culling (Bob 6 tiles away hears text; Carol 32 tiles away gets ONLY murmur!)
      alice.send({ t: "move", cx: 40, cz: 40, tx: 40, tz: 40, waypoints: [[40, 40]] });
      await bob.waitFor((m) => m.t === "peer_move" && m.fp_id === idAlice.fp_id, "bob peer_move");

      alice.send({ t: "say", text: "海风吹得好舒服！", target_fp: idBob.fp_id, gen: 1 });
      const aliceChat = (await alice.waitFor((m) => m.t === "chat", "alice chat")).json;
      const bobChat = (await bob.waitFor((m) => m.t === "chat", "bob chat")).json;
      const carolMurmur = await carol.waitFor((m) => m.t === "murmur", "carol murmur");

      expect(aliceChat.text).toBe("海风吹得好舒服！");
      expect(bobChat.text).toBe("海风吹得好舒服！");
      expect(carolMurmur.raw).not.toContain("海风");
      expect("text" in carolMurmur.json).toBe(false);
      expect(carolMurmur.json.from_fp).toBe(idAlice.fp_id);

      // 7. Side-by-side fishing broadcast
      alice.send({ t: "fish", phase: "cast", wx: 42, wz: 86, fish_id: "", size_cm: 0 });
      const bobFish = (await bob.waitFor((m) => m.t === "peer_fish", "bob peer_fish")).json;
      expect(bobFish.phase).toBe("cast");

      // 8. Furniture place (5x2 camp_cot + quiet corner + pier/ocean no-place) + co-sit + seat collision + owner-only stow
      bob.send({ t: "furn_place", item_id: "pier_chair", gx: 56, gz: 76 });
      expect((await bob.waitFor((m) => m.t === "error", "pier no_place_zone")).json).toMatchObject({
        code: "no_place_zone",
        zone: "pier_berths",
      });

      bob.send({ t: "furn_place", item_id: "sea_chair", gx: 92, gz: 60 });
      expect((await bob.waitFor((m) => m.t === "error", "ocean no_place_zone")).json).toMatchObject({
        code: "no_place_zone",
        zone: "ocean_bay",
      });

      alice.send({ t: "furn_place", item_id: "camp_cot", bp_hash: paintHash, fp_w: 5, fp_d: 2, gx: 26, gz: 46, rot: 0 });
      const furnPlaced = (await alice.waitFor((m) => m.t === "furn_placed", "alice furn_placed")).json;
      const furnUid = (furnPlaced.furn as Record<string, unknown>).uid as string;
      await bob.waitFor((m) => m.t === "furn_placed", "bob furn_placed");

      // Quiet corner [75, 60] accepts placement cleanly
      carol.send({ t: "furn_place", item_id: "campfire_stool", gx: 75, gz: 60 });
      await carol.waitFor((m) => m.t === "furn_placed", "carol quiet corner furn_placed");

      const seatUid = `furn:${furnUid}:0`;
      bob.send({ t: "state", seat_uid: seatUid });
      const bobAck = (await bob.waitFor((m) => m.t === "state_ack", "bob seat ack")).json;
      expect(bobAck.seat_uid).toBe(seatUid);

      carol.send({ t: "state", seat_uid: seatUid });
      const carolSeatErr = (await carol.waitFor((m) => m.t === "error", "carol seat_occupied")).json;
      expect(carolSeatErr.code).toBe("seat_occupied");

      carol.send({ t: "furn_stow", uid: furnUid });
      const carolStowErr = (await carol.waitFor((m) => m.t === "error", "carol not_owner")).json;
      expect(carolStowErr.code).toBe("not_owner");

      // 9. Ground drop banned/smuggling/qty checks, remote >5-tile snipe guard, price stripping & concurrent atomic item_claim
      alice.send({ t: "item_drop", item: { id: "nook_miles_ticket", qty: 1 }, gx: 40, gz: 40 });
      const bannedErr = (await alice.waitFor((m) => m.t === "error", "banned_drop_item")).json;
      expect(bannedErr.code).toBe("banned_drop_item");

      bob.send({ t: "item_drop", item: { id: "tailor_kit", qty: 1 }, gx: 46, gz: 40 });
      expect((await bob.waitFor((m) => m.t === "error", "tailor_kit banned")).json.code).toBe("banned_drop_item");

      alice.send({ t: "item_drop", item: { id: "\x00bells_bag", qty: 1 }, gx: 40, gz: 40 });
      expect((await alice.waitFor((m) => m.t === "error", "control char smuggle")).json.code).toBe("invalid_item");

      alice.send({ t: "item_drop", item: { id: "peach", qty: -5 }, gx: 40, gz: 40 });
      expect((await alice.waitFor((m) => m.t === "error", "negative qty")).json.code).toBe("invalid_item_qty");

      alice.send({
        t: "item_drop",
        client_drop_id: "live_drop_1",
        item: {
          id: "horse_mackerel",
          qty: 1,
          sell_price: 999999,
          meta: { size_cm: 36.2, sell_price_override: 88888 },
        },
        gx: 41,
        gz: 40,
      });
      const dropSpawned = (await alice.waitFor((m) => m.t === "drop_spawned", "drop_spawned")).json;
      const dropUid = (dropSpawned.drop as Record<string, unknown>).drop_uid as string;
      await bob.waitFor((m) => m.t === "drop_spawned", "bob drop_spawned");
      await carol.waitFor((m) => m.t === "drop_spawned", "carol drop_spawned");

      // Carol at (72, 40) is 31 tiles away -> remote claim blocked with too_far without deleting drop!
      carol.send({ t: "item_claim", drop_uid: dropUid });
      expect((await carol.waitFor((m) => m.t === "error", "carol too_far")).json.code).toBe("too_far");

      // Carol moves within 5.0 tiles (42, 40) so Bob (46, 40 -> 5.0 tiles) and Carol (42, 40 -> 1.0 tile) race!
      carol.send({ t: "move", cx: 42, cz: 40, tx: 42, tz: 40 });
      await bob.waitFor((m) => m.t === "peer_move" && m.fp_id === idCarol.fp_id, "bob sees carol approach");

      bob.send({ t: "item_claim", drop_uid: dropUid });
      carol.send({ t: "item_claim", drop_uid: dropUid });

      const claimedEvent = (await alice.waitFor((m) => m.t === "drop_claimed", "alice drop_claimed")).json;
      expect(claimedEvent.drop_uid).toBe(dropUid);
      expect(claimedEvent.reclaimed).toBe(false);
      const grantedItem = claimedEvent.granted_item as Record<string, unknown>;
      expect("sell_price" in grantedItem).toBe(false);
      const grantedMeta = grantedItem.meta as Record<string, unknown>;
      expect(grantedMeta.harbor_gift).toBe(true);
      expect(grantedMeta.sell_price_override).toBe(0);
      expect(grantedMeta.gift_from_fp).toBe(idAlice.fp_id);
      expect(grantedMeta.gift_from_name).toBe("麦麦");
      expect(grantedMeta.gift_from_home).toBe("青草岛");

      // Loser received already_claimed
      const loserClient = claimedEvent.claimer_fp === idBob.fp_id ? carol : bob;
      const loserErr = (await loserClient.waitFor((m) => m.t === "error" && m.code === "already_claimed", "loser already_claimed")).json;
      expect(loserErr.code).toBe("already_claimed");

      // 10. Abrupt disconnect -> grace period -> reconnect in-place (resumed: true) + nonce replay blocked -> explicit bye
      alice.close();
      const peerGrace = (await bob.waitFor((m) => m.t === "peer_grace" && m.fp_id === idAlice.fp_id, "bob peer_grace")).json;
      expect(typeof peerGrace.grace_until_ms).toBe("number");

      const alice2 = await LiveWsClient.connect(`${wsBaseUrl}/ws/pub-1`);
      try {
        const alice2Hello = await buildHelloMessage(idAlice, "pub-1", { name: "麦麦", home: "青草岛", cx: 10, cz: 10 });
        alice2.send(alice2Hello);
        const resumedWelcome = (await alice2.waitFor((m) => m.t === "welcome", "alice2 resumed welcome")).json;
        expect(resumedWelcome.resumed).toBe(true);
        expect((resumedWelcome.self_state as Record<string, unknown>).cx).toBe(40);
        expect((resumedWelcome.placed_furniture as Array<Record<string, unknown>>).some((f) => f.uid === furnUid)).toBe(true);
        await bob.waitFor((m) => m.t === "peer_resumed" && (m.peer as Record<string, unknown>)?.fp_id === idAlice.fp_id, "bob peer_resumed");

        // Replaying alice2Hello's exact signed nonce on a fresh socket is rejected by SQLite used_nonces!
        const replaySock = await LiveWsClient.connect(`${wsBaseUrl}/ws/pub-1`);
        try {
          replaySock.send(alice2Hello);
          expect((await replaySock.waitFor((m) => m.t === "error", "replay err")).json.code).toBe("nonce_replayed");
        } finally {
          replaySock.close();
        }

        // Drop an unclaimed apple then send explicit bye -> returned_drop_ids + immediate peer_left
        alice2.send({ t: "item_drop", client_drop_id: "escrow_live_apple", item: { id: "apple", qty: 1 }, gx: 40, gz: 40 });
        await alice2.waitFor((m) => m.t === "drop_spawned", "alice2 apple drop");
        alice2.send({ t: "bye" });

        const byeAck = (await alice2.waitFor((m) => m.t === "bye_ack", "alice2 bye_ack")).json;
        expect(byeAck.returned_drop_ids).toEqual(["escrow_live_apple"]);
        expect(byeAck.removed_furn_uids).toEqual([furnUid]);

        const bobSeesLeft = (await bob.waitFor((m) => m.t === "peer_left" && m.fp_id === idAlice.fp_id, "bob peer_left")).json;
        expect(bobSeesLeft.removed_furn_uids).toEqual([furnUid]);
      } finally {
        alice2.close();
      }

      // 11. Real DO alarm expiry: Bob places a stool and disconnects abruptly; ~1.4s later alarm() cleans up!
      bob.send({ t: "furn_place", item_id: "camp_stool", gx: 22, gz: 46 });
      const bobFurn = (
        await bob.waitFor(
          (m) => m.t === "furn_placed" && (m.furn as Record<string, unknown>)?.owner_fp === idBob.fp_id,
          "bob furn_placed",
        )
      ).json;
      const bobFurnUid = (bobFurn.furn as Record<string, unknown>).uid as string;
      bob.close();

      await carol.waitFor((m) => m.t === "peer_grace" && m.fp_id === idBob.fp_id, "carol bob grace");
      const bobExpired = (
        await carol.waitFor(
          (m) => m.t === "peer_left" && m.fp_id === idBob.fp_id,
          "carol bob alarm peer_left",
          8000,
        )
      ).json;
      expect(bobExpired.removed_furn_uids).toEqual([bobFurnUid]);

      // Carol leaves cleanly via bye -> /channels becomes empty
      carol.send({ t: "bye" });
      await carol.waitFor((m) => m.t === "bye_ack", "carol bye_ack");
      await new Promise((r) => setTimeout(r, 150));
      const chAfterAll = (await (await fetch(`${baseUrl}/channels`)).json()) as {
        ok: boolean;
        channels: Array<Record<string, unknown>>;
      };
      expect(chAfterAll.channels).toEqual([]);
    } finally {
      alice.close();
      bob.close();
      carol.close();
    }
  });
});
