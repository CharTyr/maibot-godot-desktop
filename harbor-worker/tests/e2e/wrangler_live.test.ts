import { type ChildProcess, spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { sha256Hex } from "../../src/crypto";
import { HARBOR_UTC_OFFSET_SEC, HARBOR_WEATHER_SEED } from "../../src/protocol";
import { homeFixture } from "../helpers/home_fixture";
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
  let xdgConfigDir = "";
  let proc: ChildProcess | null = null;
  const serverLogs: string[] = [];

  beforeAll(async () => {
    port = await getFreePort();
    baseUrl = `http://127.0.0.1:${port}`;
    wsBaseUrl = `ws://127.0.0.1:${port}`;
    persistDir = mkdtempSync(join(tmpdir(), "harbor-worker-e2e-"));
    xdgConfigDir = mkdtempSync(join(tmpdir(), "harbor-worker-xdg-"));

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
          XDG_CONFIG_HOME: xdgConfigDir,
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
    if (xdgConfigDir) {
      rmSync(xdgConfigDir, { recursive: true, force: true });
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
      expect(aliceWelcome.cap).toBe(24);
      expect(aliceWelcome.soft_cap).toBe(18);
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

      // Verify /channels reflects live count=3, cap=24, soft_cap=18
      await new Promise((r) => setTimeout(r, 120));
      const chRes = await fetch(`${baseUrl}/channels`);
      const chData = (await chRes.json()) as {
        ok: boolean;
        cap: number;
        soft_cap: number;
        channels: Array<Record<string, unknown>>;
      };
      expect(chData.cap).toBe(24);
      expect(chData.soft_cap).toBe(18);
      expect(chData.channels).toContainEqual({
        channel_id: 1,
        room_id: "pub-1",
        display_label: "公共 1 线",
        count: 3,
        active_count: 3,
        cap: 24,
        soft_cap: 18,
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

  it("Phase 5 live E2E: zone transitions, strict cross-zone earshot isolation, 7.2m cafe circles, fixed cafe seats, indoor redlines, cafe grace reconnect & 4 new no-place zones", async () => {
    const [idA, idB, idC, idD] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    const roomPath = "/ws/code-CAFE_P5_E2E";
    const alice = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);
    const bob = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);
    const carol = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);
    const dave = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);

    try {
      // Alice, Bob, Carol join outdoors; Dave joins directly in cafe
      alice.send(await buildHelloMessage(idA, "code-CAFE_P5_E2E", { name: "麦麦", cx: 56, cz: 55.2 }));
      const wA = (await alice.waitFor((m) => m.t === "welcome", "alice welcome")).json;
      expect((wA.self_state as Record<string, unknown>).zone).toBe("outdoors");

      bob.send(await buildHelloMessage(idB, "code-CAFE_P5_E2E", { name: "阿树", cx: 50, cz: 54 }));
      await bob.waitFor((m) => m.t === "welcome", "bob welcome");

      carol.send(await buildHelloMessage(idC, "code-CAFE_P5_E2E", { name: "小风", cx: 50, cz: 54 }));
      await carol.waitFor((m) => m.t === "welcome", "carol welcome");

      dave.send(await buildHelloMessage(idD, "code-CAFE_P5_E2E", { name: "焙友", zone: "cafe" }));
      const wD = (await dave.waitFor((m) => m.t === "welcome", "dave welcome")).json;
      expect(wD.self_state).toMatchObject({ zone: "cafe", cx: 0, cz: 8.6 });

      // Outdoor Bob drops an item so we can verify indoor item_claim rejection
      bob.send({ t: "item_drop", item: { id: "apple", qty: 1 }, gx: 50, gz: 54 });
      const dropUid = ((await bob.waitFor((m) => m.t === "drop_spawned", "bob drop")).json
        .drop as Record<string, unknown>).drop_uid as string;

      // 1. Alice enters cafe at West Booth (-7.0, 0.5) via move -> outdoor Bob receives zone: "cafe"
      alice.send({ t: "move", zone: "cafe", cx: -7.0, cz: 0.5, tx: -7.0, tz: 0.5 });
      const bobSeesAliceCafe = (
        await bob.waitFor((m) => m.t === "peer_move" && m.fp_id === idA.fp_id && m.zone === "cafe", "bob sees alice cafe")
      ).json;
      expect(bobSeesAliceCafe).toMatchObject({ zone: "cafe", cx: -7, cz: 0.5 });

      // Dave moves to Center Bar (-1.5, 0.5) (5.5m <= 7.2m from Alice)
      dave.send({ t: "move", cx: -1.5, cz: 0.5, tx: -1.5, tz: 0.5 });
      await alice.waitFor((m) => m.t === "peer_move" && m.fp_id === idD.fp_id, "alice sees dave bar");

      // Carol enters cafe at East Hearth (+6.8, -1.0) via state (13.9m > 7.2m from Alice)
      carol.send({ t: "state", zone: "cafe", cx: 6.8, cz: -1.0, seat_uid: "cafe:cf_sofa_e:1" });
      expect((await carol.waitFor((m) => m.t === "state_ack", "carol cafe state_ack")).json).toMatchObject({
        zone: "cafe",
        cx: 6.8,
        cz: -1,
        seat_uid: "cafe:cf_sofa_e:1",
      });
      await bob.waitFor(
        (m) => m.t === "peer_state" && m.fp_id === idC.fp_id && m.zone === "cafe",
        "bob sees carol cafe",
      );

      // 2. Fixed cafe seat occupancy & cross-zone seat rejection
      dave.send({ t: "state", seat_uid: "cafe:cf_stool1:0" });
      expect((await dave.waitFor((m) => m.t === "state_ack", "dave stool1")).json.seat_uid).toBe("cafe:cf_stool1:0");

      alice.send({ t: "state", seat_uid: "cafe:cf_stool1:0" });
      expect((await alice.waitFor((m) => m.t === "error", "alice stool1 occupied")).json.code).toBe("seat_occupied");

      alice.send({ t: "state", seat_uid: "furn:f_fake:0" });
      expect((await alice.waitFor((m) => m.t === "error", "alice invalid indoor seat")).json).toMatchObject({
        code: "invalid_seat_zone",
        zone: "cafe",
      });

      bob.send({ t: "state", seat_uid: "cafe:cf_stool1:0" });
      expect((await bob.waitFor((m) => m.t === "error", "bob invalid outdoor seat")).json).toMatchObject({
        code: "invalid_seat_zone",
        zone: "outdoors",
      });

      // 3. Strict zone earshot isolation & indoor 7.2m circles
      alice.send({ t: "say", text: "潮音咖啡馆热拿铁超好喝", target_fp: idD.fp_id, gen: 1 });
      const aliceChat = (await alice.waitFor((m) => m.t === "chat", "alice cafe chat")).json;
      const daveChat = (await dave.waitFor((m) => m.t === "chat", "dave cafe chat")).json;
      const carolMurmur = await carol.waitFor((m) => m.t === "murmur", "carol cafe murmur");

      expect(aliceChat).toMatchObject({ zone: "cafe", text: "潮音咖啡馆热拿铁超好喝" });
      expect(daveChat).toMatchObject({ zone: "cafe", text: "潮音咖啡馆热拿铁超好喝" });
      expect(carolMurmur.raw).not.toContain("拿铁");
      expect(carolMurmur.json).toMatchObject({ t: "murmur", from_fp: idA.fp_id, zone: "cafe" });
      expect("text" in carolMurmur.json).toBe(false);

      // Verify outdoor Bob received ZERO chat/murmur from Alice's cafe say!
      bob.send('{"t":"ping"}');
      await bob.waitFor((m) => m.t === "pong", "bob pong after cafe say");
      await expect(
        bob.waitFor((m) => m.t === "chat" || m.t === "murmur", "no cafe leak to outdoors", 200),
      ).rejects.toThrow(/Timeout/);

      // Also verify Bob speaking outdoors does NOT reach cafe Alice
      bob.send({ t: "say", text: "海港户外阳光正好" });
      expect((await bob.waitFor((m) => m.t === "chat", "bob outdoor chat")).json).toMatchObject({
        zone: "outdoors",
        text: "海港户外阳光正好",
      });
      await expect(
        alice.waitFor((m) => m.t === "chat" || m.t === "murmur", "no outdoor leak to cafe", 300),
      ).rejects.toThrow(/Timeout/);

      // 4. Indoor redlines: furn_place, item_drop, item_claim, fish
      alice.send({ t: "furn_place", item_id: "camp_stool", gx: 50, gz: 54 });
      expect((await alice.waitFor((m) => m.t === "error", "indoor furn_place")).json).toMatchObject({
        code: "indoor_no_place",
        action: "furn_place",
      });
      alice.send({ t: "item_drop", item: { id: "peach", qty: 1 }, gx: 50, gz: 54 });
      expect((await alice.waitFor((m) => m.t === "error", "indoor item_drop")).json).toMatchObject({
        code: "indoor_no_place",
        action: "item_drop",
      });
      alice.send({ t: "item_claim", drop_uid: dropUid });
      expect((await alice.waitFor((m) => m.t === "error", "indoor item_claim")).json).toMatchObject({
        code: "indoor_no_claim",
        action: "item_claim",
      });
      alice.send({ t: "fish", phase: "cast", wx: 0, wz: 0 });
      expect((await alice.waitFor((m) => m.t === "error", "indoor fish")).json).toMatchObject({
        code: "indoor_no_fish",
        action: "fish",
      });

      // 5. Grace reconnect while seated inside cafe holding cafe_takeout_oat
      alice.send({
        t: "state",
        cx: -2.0,
        cz: -1.5,
        seat_uid: "cafe:cf_stool2:0",
        held_tool: "cafe_takeout_oat",
      });
      await alice.waitFor((m) => m.t === "state_ack" && m.seat_uid === "cafe:cf_stool2:0", "alice stool2");
      alice.close();
      await bob.waitFor((m) => m.t === "peer_grace" && m.fp_id === idA.fp_id, "bob sees alice grace");

      const alice2 = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);
      try {
        alice2.send(await buildHelloMessage(idA, "code-CAFE_P5_E2E", { name: "麦麦", cx: 56, cz: 73 }));
        const resumedWelcome = (await alice2.waitFor((m) => m.t === "welcome", "alice2 cafe resume")).json;
        expect(resumedWelcome.resumed).toBe(true);
        expect(resumedWelcome.self_state).toMatchObject({
          zone: "cafe",
          cx: -2,
          cz: -1.5,
          seat_uid: "cafe:cf_stool2:0",
          held_tool: "cafe_takeout_oat",
        });

        // Exit cafe -> outdoors via move (default CAFE_DOOR_OUTDOOR_POS)
        alice2.send({ t: "move", zone: "outdoors" });
        const bobSeesExit = (
          await bob.waitFor(
            (m) => m.t === "peer_move" && m.fp_id === idA.fp_id && m.zone === "outdoors",
            "bob sees alice exit cafe",
          )
        ).json;
        expect(bobSeesExit).toMatchObject({ zone: "outdoors", cx: 56, cz: 55.2, seat_uid: "" });

        // 6. All 4 new Phase 5 architectural no-place zones reject furn_place & item_drop on live Worker
        const phase5Blocks: Array<[number, number, string, number, number]> = [
          [56, 52, "harbor_cafe_plaza", 55, 56],
          [51, 69, "harbor_port_arch", 50, 69],
          [70, 30, "harbor_hill_pavilion", 70, 34],
          [76, 56, "harbor_grand_lighthouse", 74, 56],
        ];
        for (const [gx, gz, expectedZone, standX, standZ] of phase5Blocks) {
          bob.send({ t: "move", cx: standX, cz: standZ, tx: standX, tz: standZ });
          await alice2.waitFor((m) => m.t === "peer_move" && m.fp_id === idB.fp_id, `bob moved near ${expectedZone}`);

          bob.send({ t: "furn_place", item_id: "stool", gx, gz });
          expect((await bob.waitFor((m) => m.t === "error", `furn ${expectedZone}`)).json).toMatchObject({
            code: "no_place_zone",
            zone: expectedZone,
          });
          bob.send({ t: "item_drop", item: { id: "peach", qty: 1 }, gx, gz });
          expect((await bob.waitFor((m) => m.t === "error", `drop ${expectedZone}`)).json).toMatchObject({
            code: "no_place_zone",
            zone: expectedZone,
          });
          await new Promise((r) => setTimeout(r, 550));
        }

        // Adjacent valid tile (74, 56) next to grand lighthouse succeeds!
        bob.send({ t: "furn_place", item_id: "stool", gx: 74, gz: 56 });
        await bob.waitFor((m) => m.t === "furn_placed", "adjacent tile near lighthouse succeeds");

        // Clean bye for all peers
        alice2.send({ t: "bye" });
        bob.send({ t: "bye" });
        carol.send({ t: "bye" });
        dave.send({ t: "bye" });
        await Promise.all([
          alice2.waitFor((m) => m.t === "bye_ack", "alice2 bye"),
          bob.waitFor((m) => m.t === "bye_ack", "bob bye"),
          carol.waitFor((m) => m.t === "bye_ack", "carol bye"),
          dave.waitFor((m) => m.t === "bye_ack", "dave bye"),
        ]);
      } finally {
        alice2.close();
      }
    } finally {
      alice.close();
      bob.close();
      carol.close();
      dave.close();
    }
  });

  it("Phase 6 live E2E: 16th harbor_photo_stage no-place zone, 48 stage seats & grace resume, and outdoor-only photo_cue -> photo_countdown with 8s cooldown", async () => {
    const [idA, idB, idC] = await Promise.all([
      generateTestIdentity(),
      generateTestIdentity(),
      generateTestIdentity(),
    ]);

    const roomPath = "/ws/code-NYE_P6_E2E";
    const alice = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);
    const bob = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);
    const carol = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);

    try {
      alice.send(await buildHelloMessage(idA, "code-NYE_P6_E2E", { name: "麦麦", cx: 52, cz: 57 }));
      const wA = (await alice.waitFor((m) => m.t === "welcome", "alice p6 welcome")).json;
      expect(wA.cap).toBe(24);
      expect(wA.soft_cap).toBe(18);

      bob.send(await buildHelloMessage(idB, "code-NYE_P6_E2E", { name: "阿树", cx: 60, cz: 57 }));
      await bob.waitFor((m) => m.t === "welcome", "bob p6 welcome");

      carol.send(await buildHelloMessage(idC, "code-NYE_P6_E2E", { name: "焙友", zone: "cafe" }));
      await carol.waitFor((m) => m.t === "welcome", "carol p6 welcome");

      // 1. 16th no-place zone harbor_photo_stage blocks furn_place & item_drop, while adjacent (49, 58) passes
      alice.send({ t: "furn_place", item_id: "stool", gx: 52, gz: 57 });
      expect((await alice.waitFor((m) => m.t === "error", "stage furn blocked")).json).toMatchObject({
        code: "no_place_zone",
        zone: "harbor_photo_stage",
      });
      alice.send({ t: "item_drop", item: { id: "apple", qty: 1 }, gx: 50, gz: 56 });
      expect((await alice.waitFor((m) => m.t === "error", "stage drop blocked")).json).toMatchObject({
        code: "no_place_zone",
        zone: "harbor_photo_stage",
      });
      alice.send({ t: "furn_place", item_id: "stool", gx: 49, gz: 58 });
      const placedOk = (await alice.waitFor((m) => m.t === "furn_placed", "adjacent (49,58) ok")).json;
      alice.send({ t: "furn_stow", uid: (placedOk.furn as Record<string, unknown>).uid });
      await alice.waitFor((m) => m.t === "furn_stowed", "adjacent stow");

      // 2. Stage seat validation, mutual exclusion, cafe rejection & grace preservation
      alice.send({ t: "state", seat_uid: "stage:w:3:0" });
      expect((await alice.waitFor((m) => m.t === "error", "invalid stage seat")).json).toMatchObject({
        code: "invalid_seat_zone",
        zone: "outdoors",
      });
      carol.send({ t: "state", seat_uid: "stage:w:0:0" });
      expect((await carol.waitFor((m) => m.t === "error", "cafe stage seat")).json).toMatchObject({
        code: "invalid_seat_zone",
        zone: "cafe",
      });

      alice.send({ t: "state", seat_uid: "stage:w:0:0" });
      expect((await alice.waitFor((m) => m.t === "state_ack", "alice stage:w:0:0")).json.seat_uid).toBe("stage:w:0:0");

      bob.send({ t: "state", seat_uid: "stage:w:0:0" });
      expect((await bob.waitFor((m) => m.t === "error", "bob seat_occupied")).json.code).toBe("seat_occupied");

      // Off-stage Bob & indoor Carol rejected by not_on_photo_stage
      bob.send({ t: "photo_cue" });
      expect((await bob.waitFor((m) => m.t === "error", "bob not_on_photo_stage")).json.code).toBe("not_on_photo_stage");
      carol.send({ t: "photo_cue" });
      expect((await carol.waitFor((m) => m.t === "error", "carol not_on_photo_stage")).json.code).toBe("not_on_photo_stage");

      // Bob steps onto stage:e:2:7, Alice triggers photo_cue -> outdoor Alice & Bob receive photo_countdown, indoor Carol does NOT!
      bob.send({ t: "state", seat_uid: "stage:e:2:7" });
      await bob.waitFor((m) => m.t === "state_ack" && m.seat_uid === "stage:e:2:7", "bob stage:e:2:7");

      alice.send({ t: "photo_cue", cue_id: "nye_live_01" });
      const aliceCue = (await alice.waitFor((m) => m.t === "photo_countdown", "alice photo_countdown")).json;
      const bobCue = (await bob.waitFor((m) => m.t === "photo_countdown", "bob photo_countdown")).json;
      expect(aliceCue).toMatchObject({
        t: "photo_countdown",
        cue_id: "nye_live_01",
        from_fp: idA.fp_id,
        from_name: "麦麦",
      });
      expect(Number(aliceCue.capture_utc_ms) - Number(aliceCue.server_utc_ms)).toBe(3200);
      expect(bobCue).toEqual(aliceCue);

      // Verify indoor Carol received ZERO photo_countdown frames
      carol.send('{"t":"ping"}');
      await carol.waitFor((m) => m.t === "pong", "carol pong");
      await expect(
        carol.waitFor((m) => m.t === "photo_countdown", "no photo_countdown in cafe", 200),
      ).rejects.toThrow(/Timeout/);

      // Immediate second photo_cue from Bob hits 8s room-wide cooldown
      bob.send({ t: "photo_cue" });
      const cooldownErr = (await bob.waitFor((m) => m.t === "error", "bob photo_cue_cooldown")).json;
      expect(cooldownErr.code).toBe("photo_cue_cooldown");
      expect(Number(cooldownErr.retry_after_ms)).toBeGreaterThan(0);

      // Grace reconnect preserves Alice's stage:w:0:0 seat
      alice.close();
      await bob.waitFor((m) => m.t === "peer_grace" && m.fp_id === idA.fp_id, "bob sees alice grace");
      const alice2 = await LiveWsClient.connect(`${wsBaseUrl}${roomPath}`);
      try {
        alice2.send(await buildHelloMessage(idA, "code-NYE_P6_E2E", { name: "麦麦", cx: 56, cz: 73 }));
        const resumed = (await alice2.waitFor((m) => m.t === "welcome", "alice2 stage resume")).json;
        expect(resumed.resumed).toBe(true);
        expect(resumed.self_state).toMatchObject({
          zone: "outdoors",
          seat_uid: "stage:w:0:0",
        });

        alice2.send({ t: "bye" });
        bob.send({ t: "bye" });
        carol.send({ t: "bye" });
        await Promise.all([
          alice2.waitFor((m) => m.t === "bye_ack", "alice2 p6 bye"),
          bob.waitFor((m) => m.t === "bye_ack", "bob p6 bye"),
          carol.waitFor((m) => m.t === "bye_ack", "carol p6 bye"),
        ]);
      } finally {
        alice2.close();
      }
    } finally {
      alice.close();
      bob.close();
      carol.close();
    }
  });

  it("runs signed home allocation, permission gating and recovery with three live sockets", async () => {
    const { hash } = await homeFixture(async (key, body) => {
      expect((await fetch(baseUrl + "/blob/" + key, { method: "PUT", body })).status).toBe(200);
    });
    const [owner, guest, other] = await Promise.all([generateTestIdentity(), generateTestIdentity(), generateTestIdentity()]);
    const post = (path: string, obj: Record<string, unknown>) =>
      fetch(baseUrl + path, { method: "POST", body: JSON.stringify(obj) });
    const opened = await post("/host_open", { ...await buildHelloMessage(owner, "host_open:" + hash),
      host_fp: owner.fp_id, snapshot_manifest_hash: hash });
    expect(opened.status).toBe(200);
    const info = await opened.json() as { room_id: string; ws_path: string; passcode: string };
    const clients: LiveWsClient[] = [];
    async function join(id: typeof owner) {
      const client = await LiveWsClient.connect(wsBaseUrl + info.ws_path);
      clients.push(client);
      client.send(await buildHelloMessage(id, info.room_id, { cx: 31, cz: 45 }));
      const welcome = await client.waitFor(m => m.t === "welcome");
      expect(welcome.json).toMatchObject({ room_kind: "homestead", cap: 9, snapshot_manifest_hash: hash });
      return client;
    }
    try {
      const host = await join(owner);
      expect((await post("/match", { mode: "home", passcode: info.passcode, fp_id: guest.fp_id })).status).toBe(200);
      const a = await join(guest), b = await join(other);
      a.send({ t: "state", zone: "home:main" });
      await a.waitFor(m => m.code === "invalid_zone");
      host.send({ t: "set_guest_tier", target_fp: guest.fp_id, tier: "assist" });
      await a.waitFor(m => m.t === "guest_tier");
      a.send({ t: "home_op_req", zone: "outdoors", op: "harvest", req_id: "fruit", args: { pid: "plot" } });
      const request = await host.waitFor(m => m.t === "home_op_req");
      expect(request.json.guest_fp).toBe(guest.fp_id);
      host.send({ t: "home_op_ack", req_id: "fruit", guest_fp: guest.fp_id, ok: true,
        items: [{ id: "fruit_apple", qty: 1 }], patch: { harvested: true } });
      await a.waitFor(m => m.t === "home_op_ack");
      await b.waitFor(m => m.t === "home_world_patch");
      host.close();
      await a.waitFor(m => m.t === "peer_grace");
      const back = await join(owner);
      back.send({ t: "close_home" });
      expect((await a.waitFor(m => m.t === "home_closed")).json.home_receipts).toMatchObject([{ req_id: "fruit" }]);
      expect((await b.waitFor(m => m.t === "home_closed")).json.home_receipts).toEqual([]);
    } finally {
      clients.forEach(client => client.close());
    }
  });
});

describe("Live wrangler dev --local runtime HARBOR_HARD_CAP / HARBOR_AUTO_SOFT_CAP E2E", () => {
  let port = 0;
  let baseUrl = "";
  let wsBaseUrl = "";
  let persistDir = "";
  let xdgConfigDir = "";
  let proc: ChildProcess | null = null;
  const serverLogs: string[] = [];

  beforeAll(async () => {
    port = await getFreePort();
    baseUrl = `http://127.0.0.1:${port}`;
    wsBaseUrl = `ws://127.0.0.1:${port}`;
    persistDir = mkdtempSync(join(tmpdir(), "harbor-worker-caps-e2e-"));
    xdgConfigDir = mkdtempSync(join(tmpdir(), "harbor-worker-caps-xdg-"));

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
        "HARBOR_HARD_CAP:4",
        "--var",
        "HARBOR_AUTO_SOFT_CAP:3",
        "--show-interactive-dev-session=false",
      ],
      {
        cwd: WORKER_ROOT,
        env: {
          ...process.env,
          PATH: `/opt/zerobrew/bin:${process.env.PATH ?? ""}`,
          XDG_CONFIG_HOME: xdgConfigDir,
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
    if (xdgConfigDir) {
      rmSync(xdgConfigDir, { recursive: true, force: true });
    }
  });

  it("propagates HARBOR_HARD_CAP=4 / HARBOR_AUTO_SOFT_CAP=3 through /match, /channels, welcome & 5th-client room_full rejection", async () => {
    const matchRes = await fetch(`${baseUrl}/match`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ mode: "auto" }),
    });
    expect(matchRes.status).toBe(200);
    const matchData = (await matchRes.json()) as Record<string, unknown>;
    expect(matchData).toMatchObject({ room_id: "pub-1", cap: 4, soft_cap: 3 });

    const ids = await Promise.all(Array.from({ length: 5 }, () => generateTestIdentity()));
    const clients: LiveWsClient[] = [];
    try {
      for (let i = 0; i < 4; i++) {
        const c = await LiveWsClient.connect(`${wsBaseUrl}/ws/pub-1`);
        clients.push(c);
        c.send(await buildHelloMessage(ids[i]!, "pub-1", { name: `小房${i}` }));
        const w = (await c.waitFor((m) => m.t === "welcome", `welcome ${i}`)).json;
        expect(w.cap).toBe(4);
        expect(w.soft_cap).toBe(3);
      }

      // 5th player rejected dynamically at cap=4
      const extra = await LiveWsClient.connect(`${wsBaseUrl}/ws/pub-1`);
      clients.push(extra);
      extra.send(await buildHelloMessage(ids[4]!, "pub-1", { name: "超员" }));
      const fullErr = (await extra.waitFor((m) => m.t === "error", "5th room_full")).json;
      expect(fullErr).toEqual({
        t: "error",
        code: "room_full",
        cap: 4,
        message: "Room is at maximum capacity (4)",
      });

      // /channels and auto /match reflect cap=4, soft_cap=3 and route next auto player to pub-2
      await new Promise((r) => setTimeout(r, 150));
      const chData = (await (await fetch(`${baseUrl}/channels`)).json()) as {
        ok: boolean;
        cap: number;
        soft_cap: number;
        channels: Array<Record<string, unknown>>;
      };
      expect(chData).toEqual({
        ok: true,
        cap: 4,
        soft_cap: 3,
        channels: [
          {
            channel_id: 1,
            room_id: "pub-1",
            display_label: "公共 1 线",
            count: 4,
            active_count: 4,
            cap: 4,
            soft_cap: 3,
          },
        ],
      });

      const nextMatch = (await (
        await fetch(`${baseUrl}/match`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ mode: "auto" }),
        })
      ).json()) as Record<string, unknown>;
      expect(nextMatch).toMatchObject({ room_id: "pub-2", cap: 4, soft_cap: 3 });

      // Clean bye
      for (let i = 0; i < 4; i++) {
        clients[i]!.send({ t: "bye" });
      }
      await Promise.all(
        clients.slice(0, 4).map((c, i) => c.waitFor((m) => m.t === "bye_ack", `bye ${i}`)),
      );
    } finally {
      for (const c of clients) {
        c.close();
      }
    }
  });
});
