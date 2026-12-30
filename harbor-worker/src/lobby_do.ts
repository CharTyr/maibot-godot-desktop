import { AUTH_CLOCK_SKEW_MS, verifyAuthHandshake } from "./crypto";
import { inspectSnapshot } from "./home_snapshot";
import {
  HOME_ROOM_RE,
  type ChannelInfo,
  type Env,
  FP_ID_RE,
  HARBOR_MAX_CHANNEL_ID,
  HARBOR_MIN_CHANNEL_ID,
  type LobbyReportBody,
  MAX_BLOB_BYTES,
  MAX_HARBOR_HARD_CAP,
  MAX_MATCH_BODY_BYTES,
  MIN_HARBOR_HARD_CAP,
  type MatchRequestBody,
  type MatchResponseBody,
  PASSCODE_RE,
  SHA256_HEX_RE,
  defaultSoftCapForHardCap,
  jsonResponse,
  parseRoomId,
  readBodyWithLimit,
  resolveHarborCaps,
} from "./protocol";

const DEFAULT_STALE_SHARD_TTL_MS = 15 * 60 * 1000; // 15 minutes
const DEFAULT_MAX_BLOBS = 2000;
const DEFAULT_MAX_BLOB_TOTAL_BYTES = 32 * 1024 * 1024; // 32 MB
const DEFAULT_BLOB_WRITE_CAPACITY = 48;
const LOCAL_MULTI_BLOB_WRITE_CAPACITY = 256;
const SNAPSHOT_UPLOAD_WINDOW_MS = 45_000;
const BLOB_ACCESS_TOUCH_INTERVAL_MS = 10 * 60 * 1000; // 10 min lazy LRU touch

interface TokenBucket {
  tokens: number;
  lastRefillMs: number;
}

export interface LobbyOptions {
  nowFn?: () => number;
  staleShardTtlMs?: number;
  maxBlobs?: number;
  maxBlobTotalBytes?: number;
  blobWriteCapacity?: number;
  blobWriteRefillPerSec?: number;
  hardCap?: number;
  softCap?: number;
}

interface ShardRow {
  room_id: string;
  channel_id: number | null;
  is_private: number;
  display_label: string;
  count: number;
  active_count: number;
  updated_ms: number;
}

interface GraceIndexRow {
  fp_id: string;
  room_id: string;
  grace_until_ms: number;
}

export class LobbyDO implements DurableObject {
  private readonly ctx: DurableObjectState;
  private readonly env: Env;
  private readonly nowFn: () => number;
  private readonly staleShardTtlMs: number;
  private readonly maxBlobs: number;
  private readonly maxBlobTotalBytes: number;
  private readonly blobWriteCapacityOverride?: number;
  private readonly blobWriteRefillPerSecOverride?: number;
  private readonly hardCap: number;
  private readonly softCap: number;

  // Per-IP in-memory token bucket for NEW blob writes (0 SQLite write cost)
  private readonly blobWriteBuckets = new Map<string, TokenBucket>();
  // A preflight is a read. Track its access time in memory so repairing one part
  // of a full store does not evict a sibling the host just confirmed.
  private readonly snapshotReads = new Map<string, number>();

  constructor(ctx: DurableObjectState, env: Env, options?: LobbyOptions) {
    this.ctx = ctx;
    this.env = env;
    this.nowFn = options?.nowFn ?? (() => Date.now());
    this.staleShardTtlMs = options?.staleShardTtlMs ?? DEFAULT_STALE_SHARD_TTL_MS;
    this.maxBlobs = options?.maxBlobs ?? DEFAULT_MAX_BLOBS;
    this.maxBlobTotalBytes = options?.maxBlobTotalBytes ?? DEFAULT_MAX_BLOB_TOTAL_BYTES;
    this.blobWriteCapacityOverride = options?.blobWriteCapacity;
    this.blobWriteRefillPerSecOverride = options?.blobWriteRefillPerSec;

    const resolvedCaps = resolveHarborCaps(env);
    const hardOverride =
      typeof options?.hardCap === "number" && Number.isFinite(options.hardCap)
        ? Math.max(MIN_HARBOR_HARD_CAP, Math.min(MAX_HARBOR_HARD_CAP, Math.trunc(options.hardCap)))
        : undefined;
    this.hardCap = hardOverride ?? resolvedCaps.hardCap;
    const softOverride =
      typeof options?.softCap === "number" && Number.isFinite(options.softCap)
        ? Math.max(1, Math.min(this.hardCap, Math.trunc(options.softCap)))
        : undefined;
    if (softOverride !== undefined) {
      this.softCap = softOverride;
    } else if (hardOverride !== undefined) {
      this.softCap = defaultSoftCapForHardCap(this.hardCap);
    } else {
      this.softCap = Math.max(1, Math.min(this.hardCap, resolvedCaps.softCap));
    }

    this.initSchema();
  }

  private initSchema(): void {
    const sql = this.ctx.storage.sql;
    sql.exec(`
      CREATE TABLE IF NOT EXISTS home_open_nonces (
        nonce TEXT PRIMARY KEY, expires_ms INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS shards (
        room_id TEXT PRIMARY KEY,
        channel_id INTEGER,
        is_private INTEGER NOT NULL DEFAULT 0,
        display_label TEXT NOT NULL,
        count INTEGER NOT NULL DEFAULT 0,
        active_count INTEGER NOT NULL DEFAULT 0,
        updated_ms INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS grace_index (
        fp_id TEXT PRIMARY KEY,
        room_id TEXT NOT NULL,
        grace_until_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_grace_until ON grace_index(grace_until_ms);
      CREATE TABLE IF NOT EXISTS blobs (
        hash TEXT PRIMARY KEY,
        body TEXT NOT NULL,
        byte_len INTEGER NOT NULL,
        created_ms INTEGER NOT NULL,
        last_access_ms INTEGER NOT NULL DEFAULT 0
      );
    `);

    // Backfill column for any pre-existing local dev SQLite DB created before last_access_ms
    try {
      sql.exec("ALTER TABLE blobs ADD COLUMN last_access_ms INTEGER NOT NULL DEFAULT 0");
    } catch {
      // Column already exists
    }
    sql.exec("CREATE INDEX IF NOT EXISTS idx_blobs_lru ON blobs(last_access_ms, created_ms)");
  }

  private getBlobWriteCapacity(): number {
    if (this.blobWriteCapacityOverride !== undefined) {
      return this.blobWriteCapacityOverride;
    }
    const scaledCap = Math.max(DEFAULT_BLOB_WRITE_CAPACITY, this.hardCap * 2);
    const localMulti =
      this.env?.ALLOW_LOCAL_MULTI_CLIENT === "1" ||
      this.env?.ALLOW_LOCAL_MULTI_CLIENT === "true";
    return localMulti ? Math.max(LOCAL_MULTI_BLOB_WRITE_CAPACITY, scaledCap) : scaledCap;
  }

  private consumeBlobWriteQuota(
    clientIp: string,
    now: number,
  ): { allowed: true } | { allowed: false; retryAfterMs: number } {
    const capacity = this.getBlobWriteCapacity();
    const refillPerSec =
      this.blobWriteRefillPerSecOverride ?? Math.max(1 / 120, capacity / 120);
    let bucket = this.blobWriteBuckets.get(clientIp);
    if (!bucket) {
      // Bound map growth under distributed scans
      if (this.blobWriteBuckets.size >= 4096) {
        const firstKey = this.blobWriteBuckets.keys().next().value;
        if (firstKey !== undefined) {
          this.blobWriteBuckets.delete(firstKey);
        }
      }
      bucket = { tokens: capacity, lastRefillMs: now };
      this.blobWriteBuckets.set(clientIp, bucket);
    } else {
      const elapsedSec = Math.max(0, (now - bucket.lastRefillMs) / 1000);
      bucket.tokens = Math.min(capacity, bucket.tokens + elapsedSec * refillPerSec);
      bucket.lastRefillMs = now;
    }

    if (bucket.tokens >= 1) {
      bucket.tokens -= 1;
      return { allowed: true };
    }

    const deficit = 1 - bucket.tokens;
    const retryAfterMs = Math.max(200, Math.ceil((deficit / refillPerSec) * 1000));
    return { allowed: false, retryAfterMs };
  }

  private pruneStale(now: number): void {
    const sql = this.ctx.storage.sql;
    const cutoff = now - this.staleShardTtlMs;
    sql.exec("DELETE FROM shards WHERE updated_ms < ? OR count <= 0", cutoff);
    sql.exec("DELETE FROM grace_index WHERE grace_until_ms <= ?", now);
  }

  private getShard(roomId: string): ShardRow | null {
    const rows = this.ctx.storage.sql
      .exec(
        "SELECT room_id, channel_id, is_private, display_label, count, active_count, updated_ms FROM shards WHERE room_id = ?",
        roomId,
      )
      .toArray() as unknown as ShardRow[];
    return rows[0] ?? null;
  }

  private getActiveGraceForFp(fpId: string, now: number): GraceIndexRow | null {
    const rows = this.ctx.storage.sql
      .exec(
        "SELECT fp_id, room_id, grace_until_ms FROM grace_index WHERE fp_id = ? AND grace_until_ms > ?",
        fpId,
        now,
      )
      .toArray() as unknown as GraceIndexRow[];
    return rows[0] ?? null;
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname;

    if (request.method === "POST" && path === "/blobs/missing") {
      return this.missingBlobs(request);
    }
    if (request.method === "POST" && path === "/host_open") {
      return this.openHome(request);
    }
    if (request.method === "GET" && path.startsWith("/internal/snapshot/")) {
      return this.snapshot(path.slice("/internal/snapshot/".length));
    }
    if (request.method === "POST" && path === "/match") {
      return this.handleMatch(request);
    }
    if (request.method === "GET" && path === "/channels") {
      return this.handleChannels();
    }
    if (request.method === "POST" && path === "/internal/report") {
      return this.handleReport(request);
    }
    if (path.startsWith("/internal/blobs/")) {
      const hash = path.slice("/internal/blobs/".length);
      if (!SHA256_HEX_RE.test(hash)) {
        return jsonResponse({ ok: false, error: "invalid_hash" }, 400);
      }
      if (request.method === "PUT") {
        return this.handlePutBlob(hash, request);
      }
      if (request.method === "GET") {
        return this.handleGetBlob(hash);
      }
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  }

  // Resolve the whole immutable graph locally, not one DO subrequest per chunk.
  private snapshot(hash: string): Response {
    try {
      const view = inspectSnapshot(hash, (key) => {
        const row = this.ctx.storage.sql.exec("SELECT body FROM blobs WHERE hash = ?", key).toArray()[0];
        return row ? String(row.body) : null;
      });
      return jsonResponse(view);
    } catch {
      return jsonResponse({ ok: false, error: "invalid_snapshot" }, 400);
    }
  }

  private async openHome(request: Request): Promise<Response> {
    const raw = await readBodyWithLimit(request, MAX_MATCH_BODY_BYTES);
    if (!raw.ok) return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
    let body: Record<string, unknown>;
    try {
      body = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(raw.bytes));
    } catch {
      return jsonResponse({ ok: false, error: "invalid_json" }, 400);
    }
    const hash = body?.snapshot_manifest_hash;
    if (typeof hash !== "string" || !SHA256_HEX_RE.test(hash) || body.host_fp !== body.fp_id) {
      return jsonResponse({ ok: false, error: "invalid_home" }, 400);
    }
    const now = this.nowFn();
    const auth = await verifyAuthHandshake({
      fp_id: body.host_fp, pub_spki_b64: body.pub_spki_b64, room_code: `host_open:${hash}`,
      ts_ms: body.ts_ms, nonce: body.nonce, sig_b64: body.sig_b64,
    }, now);
    if (!auth.ok) return jsonResponse({ ok: false, error: auth.code }, 403);
    const sql = this.ctx.storage.sql;
    sql.exec("DELETE FROM home_open_nonces WHERE expires_ms < ?", now);
    const nonce = `${auth.fp_id}:${body.nonce}`;
    if (sql.exec("SELECT 1 FROM home_open_nonces WHERE nonce = ?", nonce).toArray().length) {
      return jsonResponse({ ok: false, error: "nonce_replayed" }, 409);
    }
    const snapshot = this.snapshot(hash);
    if (!snapshot.ok) return snapshot;
    sql.exec("INSERT INTO home_open_nonces VALUES (?, ?)", nonce,
      Math.max(Number(body.ts_ms), now) + AUTH_CLOCK_SKEW_MS + 10000);
    const view = await snapshot.json();
    for (let i = 0; i < 3; i++) {
      const code = Array.from(crypto.getRandomValues(new Uint8Array(8)),
        (n) => "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"[n % 32]).join("");
      const id = `home-${code}`;
      const room = this.env.ROOM.get(this.env.ROOM.idFromName(id));
      const result = await room.fetch("https://room.internal/internal/open", {
        method: "POST", body: JSON.stringify({ room_id: id, host_fp: auth.fp_id, snapshot_manifest_hash: hash, view }),
      });
      if (result.status !== 409) return result;
    }
    return jsonResponse({ ok: false, error: "room_busy" }, 503);
  }

  private async handleMatch(request: Request): Promise<Response> {
    const readRes = await readBodyWithLimit(request, MAX_MATCH_BODY_BYTES);
    if (!readRes.ok) {
      return jsonResponse(
        { ok: false, error: "payload_too_large", max_bytes: MAX_MATCH_BODY_BYTES },
        413,
      );
    }

    let body: MatchRequestBody = {};
    if (readRes.bytes.byteLength > 0) {
      let rawText: string;
      try {
        rawText = new TextDecoder("utf-8", { fatal: true }).decode(readRes.bytes);
      } catch {
        return jsonResponse({ ok: false, error: "invalid_json" }, 400);
      }
      if (rawText.trim().length > 0) {
        try {
          const parsed = JSON.parse(rawText);
          if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
            body = parsed as MatchRequestBody;
          } else {
            return jsonResponse({ ok: false, error: "invalid_json" }, 400);
          }
        } catch {
          return jsonResponse({ ok: false, error: "invalid_json" }, 400);
        }
      }
    }

    const now = this.nowFn();
    this.pruneStale(now);

    const mode = body.mode ?? "auto";
    const fpId = typeof body.fp_id === "string" && FP_ID_RE.test(body.fp_id) ? body.fp_id : null;

    if (mode === "home") {
      const id = "home-" + (typeof body.passcode === "string" ? body.passcode.trim().toUpperCase() : "");
      if (!HOME_ROOM_RE.test(id)) return jsonResponse({ ok: false, error: "invalid_passcode" }, 400);
      const room = this.env.ROOM.get(this.env.ROOM.idFromName(id));
      return room.fetch(`https://room.internal/internal/home?fp=${fpId ?? ""}`);
    }
    if (mode === "channel") {
      const ch = body.channel_id;
      if (
        typeof ch !== "number" ||
        !Number.isInteger(ch) ||
        ch < HARBOR_MIN_CHANNEL_ID ||
        ch > HARBOR_MAX_CHANNEL_ID
      ) {
        return jsonResponse(
          {
            ok: false,
            error: "invalid_channel_id",
            min: HARBOR_MIN_CHANNEL_ID,
            max: HARBOR_MAX_CHANNEL_ID,
          },
          400,
        );
      }

      const roomId = `pub-${ch}`;
      const shard = this.getShard(roomId);
      const count = shard ? shard.count : 0;
      const activeCount = shard ? shard.active_count : 0;
      const grace = fpId ? this.getActiveGraceForFp(fpId, now) : null;
      const hasGraceSeat = grace?.room_id === roomId;

      if (count >= this.hardCap && !hasGraceSeat) {
        return jsonResponse(
          {
            ok: false,
            error: "room_full",
            room_id: roomId,
            count,
            cap: this.hardCap,
          },
          409,
        );
      }

      const resp: MatchResponseBody = {
        ok: true,
        room_id: roomId,
        display_label: `公共 ${ch} 线`,
        is_private: false,
        channel_id: ch,
        count,
        active_count: activeCount,
        cap: this.hardCap,
        soft_cap: this.softCap,
        ...(hasGraceSeat ? { resumed_hint: true } : {}),
        ws_path: `/ws/${roomId}`,
      };
      return jsonResponse(resp, 200);
    }

    if (mode === "passcode") {
      const normCode = typeof body.passcode === "string" ? body.passcode.trim().toUpperCase() : "";
      if (!PASSCODE_RE.test(normCode)) {
        return jsonResponse(
          {
            ok: false,
            error: "invalid_passcode",
            pattern: PASSCODE_RE.source,
          },
          400,
        );
      }

      const roomId = `code-${normCode}`;
      const shard = this.getShard(roomId);
      const count = shard ? shard.count : 0;
      const activeCount = shard ? shard.active_count : 0;
      const grace = fpId ? this.getActiveGraceForFp(fpId, now) : null;
      const hasGraceSeat = grace?.room_id === roomId;

      if (count >= this.hardCap && !hasGraceSeat) {
        return jsonResponse(
          {
            ok: false,
            error: "room_full",
            room_id: roomId,
            count,
            cap: this.hardCap,
          },
          409,
        );
      }

      const resp: MatchResponseBody = {
        ok: true,
        room_id: roomId,
        display_label: `暗号 ${normCode}`,
        is_private: true,
        passcode: normCode,
        count,
        active_count: activeCount,
        cap: this.hardCap,
        soft_cap: this.softCap,
        ...(hasGraceSeat ? { resumed_hint: true } : {}),
        ws_path: `/ws/${roomId}`,
      };
      return jsonResponse(resp, 200);
    }

    if (mode !== "auto") {
      return jsonResponse({ ok: false, error: "invalid_mode" }, 400);
    }

    // 1. If fp_id already holds a grace-period seat in an existing public shard, route right back!
    if (fpId) {
      const grace = this.getActiveGraceForFp(fpId, now);
      if (grace) {
        const parsed = parseRoomId(grace.room_id);
        if (parsed && !parsed.is_private && parsed.channel_id !== null) {
          const shard = this.getShard(grace.room_id);
          const resp: MatchResponseBody = {
            ok: true,
            room_id: parsed.room_id,
            display_label: parsed.display_label,
            is_private: false,
            channel_id: parsed.channel_id,
            count: shard ? shard.count : 1,
            active_count: shard ? shard.active_count : 0,
            cap: this.hardCap,
            soft_cap: this.softCap,
            resumed_hint: true,
            ws_path: `/ws/${parsed.room_id}`,
          };
          return jsonResponse(resp, 200);
        }
      }
    }

    // 2. Inspect active public shards (never private passcode rooms!).
    const publicShards = this.ctx.storage.sql
      .exec(
        "SELECT room_id, channel_id, is_private, display_label, count, active_count, updated_ms FROM shards WHERE is_private = 0 AND channel_id IS NOT NULL",
      )
      .toArray() as unknown as ShardRow[];

    const underSoftCap = publicShards.filter((s) => s.count < this.softCap);
    if (underSoftCap.length > 0) {
      underSoftCap.sort((a, b) => {
        if (b.active_count !== a.active_count) {
          return b.active_count - a.active_count;
        }
        if (b.count !== a.count) {
          return b.count - a.count;
        }
        return (a.channel_id ?? 999) - (b.channel_id ?? 999);
      });
      const chosen = underSoftCap[0] as ShardRow;
      const chId = chosen.channel_id as number;
      const resp: MatchResponseBody = {
        ok: true,
        room_id: chosen.room_id,
        display_label: chosen.display_label,
        is_private: false,
        channel_id: chId,
        count: chosen.count,
        active_count: chosen.active_count,
        cap: this.hardCap,
        soft_cap: this.softCap,
        ws_path: `/ws/${chosen.room_id}`,
      };
      return jsonResponse(resp, 200);
    }

    // 3. All existing public shards have count >= softCap (or none exist yet): open smallest unused pub-N.
    const occupiedChannels = new Set<number>();
    for (const s of publicShards) {
      if (s.channel_id !== null) {
        occupiedChannels.add(s.channel_id);
      }
    }
    for (let ch = HARBOR_MIN_CHANNEL_ID; ch <= HARBOR_MAX_CHANNEL_ID; ch++) {
      if (!occupiedChannels.has(ch)) {
        const roomId = `pub-${ch}`;
        const resp: MatchResponseBody = {
          ok: true,
          room_id: roomId,
          display_label: `公共 ${ch} 线`,
          is_private: false,
          channel_id: ch,
          count: 0,
          active_count: 0,
          cap: this.hardCap,
          soft_cap: this.softCap,
          ws_path: `/ws/${roomId}`,
        };
        return jsonResponse(resp, 200);
      }
    }

    // 4. All 99 channels are >= softCap; fallback to least-full channel under hardCap.
    const underHardCap = publicShards.filter((s) => s.count < this.hardCap);
    if (underHardCap.length > 0) {
      underHardCap.sort(
        (a, b) => a.count - b.count || (a.channel_id ?? 999) - (b.channel_id ?? 999),
      );
      const chosen = underHardCap[0] as ShardRow;
      const chId = chosen.channel_id as number;
      const resp: MatchResponseBody = {
        ok: true,
        room_id: chosen.room_id,
        display_label: chosen.display_label,
        is_private: false,
        channel_id: chId,
        count: chosen.count,
        active_count: chosen.active_count,
        cap: this.hardCap,
        soft_cap: this.softCap,
        ws_path: `/ws/${chosen.room_id}`,
      };
      return jsonResponse(resp, 200);
    }

    return jsonResponse({ ok: false, error: "all_rooms_full", cap: this.hardCap }, 503);
  }

  /**
   * Pure read-only channel list (0 SQLite writes on high-frequency GETs).
   * Stale rows are filtered out in SQL and lazily deleted during /match and /internal/report.
   */
  private handleChannels(): Response {
    const now = this.nowFn();
    const cutoff = now - this.staleShardTtlMs;

    const rows = this.ctx.storage.sql
      .exec(
        "SELECT room_id, channel_id, display_label, count, active_count FROM shards WHERE is_private = 0 AND channel_id IS NOT NULL AND count > 0 AND updated_ms >= ? ORDER BY channel_id ASC",
        cutoff,
      )
      .toArray() as unknown as Array<{
      room_id: string;
      channel_id: number;
      display_label: string;
      count: number;
      active_count: number;
    }>;

    const channels: ChannelInfo[] = rows.map((r) => ({
      channel_id: r.channel_id,
      room_id: r.room_id,
      display_label: r.display_label,
      count: r.count,
      active_count: r.active_count,
      cap: this.hardCap,
      soft_cap: this.softCap,
    }));

    return jsonResponse(
      { ok: true, cap: this.hardCap, soft_cap: this.softCap, channels },
      200,
    );
  }

  private async handleReport(request: Request): Promise<Response> {
    const now = this.nowFn();
    let body: LobbyReportBody;
    try {
      body = (await request.json()) as LobbyReportBody;
    } catch {
      return jsonResponse({ ok: false, error: "invalid_json" }, 400);
    }

    const parsed = parseRoomId(body.room_id);
    if (!parsed || parsed.room_kind) {
      return jsonResponse({ ok: false, error: "invalid_room_id" }, 400);
    }

    const count = Math.max(0, Math.min(this.hardCap, Math.trunc(Number(body.count) || 0)));
    const activeCount = Math.max(0, Math.min(count, Math.trunc(Number(body.active_count) || 0)));

    const sql = this.ctx.storage.sql;
    if (count === 0) {
      sql.exec("DELETE FROM shards WHERE room_id = ?", parsed.room_id);
      sql.exec("DELETE FROM grace_index WHERE room_id = ?", parsed.room_id);
    } else {
      sql.exec(
        `INSERT INTO shards (room_id, channel_id, is_private, display_label, count, active_count, updated_ms)
         VALUES (?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(room_id) DO UPDATE SET
           channel_id = excluded.channel_id,
           is_private = excluded.is_private,
           display_label = excluded.display_label,
           count = excluded.count,
           active_count = excluded.active_count,
           updated_ms = excluded.updated_ms`,
        parsed.room_id,
        parsed.channel_id,
        parsed.is_private ? 1 : 0,
        parsed.display_label,
        count,
        activeCount,
        now,
      );
    }

    if (body.grace_updates?.upsert) {
      for (const entry of body.grace_updates.upsert) {
        if (FP_ID_RE.test(entry.fp_id) && Number.isFinite(entry.grace_until_ms)) {
          sql.exec(
            `INSERT INTO grace_index (fp_id, room_id, grace_until_ms)
             VALUES (?, ?, ?)
             ON CONFLICT(fp_id) DO UPDATE SET
               room_id = excluded.room_id,
               grace_until_ms = excluded.grace_until_ms`,
            entry.fp_id,
            parsed.room_id,
            Math.trunc(entry.grace_until_ms),
          );
        }
      }
    }

    if (body.grace_updates?.remove) {
      for (const fpId of body.grace_updates.remove) {
        if (FP_ID_RE.test(fpId)) {
          sql.exec(
            "DELETE FROM grace_index WHERE fp_id = ? AND room_id = ?",
            fpId,
            parsed.room_id,
          );
        }
      }
    }

    this.pruneStale(now);
    return jsonResponse({ ok: true }, 200);
  }

  // Edge cache hits can outlive evicted SQLite rows. Check the store used by snapshot().
  private async missingBlobs(request: Request): Promise<Response> {
    const raw = await readBodyWithLimit(request, MAX_MATCH_BODY_BYTES);
    if (!raw.ok) return jsonResponse({ ok: false, error: "payload_too_large" }, 413);
    let hashes: unknown;
    try {
      hashes = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(raw.bytes))?.hashes;
    } catch {
      return jsonResponse({ ok: false, error: "invalid_json" }, 400);
    }
    if (!Array.isArray(hashes) || hashes.length === 0 || hashes.length > 60
        || !hashes.every(h => typeof h === "string" && SHA256_HEX_RE.test(h))
        || new Set(hashes).size !== hashes.length) {
      return jsonResponse({ ok: false, error: "invalid_hashes" }, 400);
    }
    const placeholders = hashes.map(() => "?").join(",");
    const rows = this.ctx.storage.sql.exec(`SELECT hash FROM blobs WHERE hash IN (${placeholders})`, ...hashes);
    const found = new Set(rows.toArray().map(row => String(row.hash)));
    const now = this.nowFn();
    for (const hash of found) {
      this.snapshotReads.delete(hash);
      this.snapshotReads.set(hash, now);
    }
    return jsonResponse({ ok: true, missing: hashes.filter(hash => !found.has(hash)) }, 200,
      { "Cache-Control": "no-store" });
  }

  private async handlePutBlob(hash: string, request: Request): Promise<Response> {
    const bodyText = await request.text();
    const byteLen = new TextEncoder().encode(bodyText).byteLength;
    if (byteLen === 0 || byteLen > MAX_BLOB_BYTES) {
      return jsonResponse({ ok: false, error: "invalid_blob_size" }, 400);
    }

    const sql = this.ctx.storage.sql;
    // Deduplication hit: 0 quota consumed and 0 SQLite writes!
    const existing = sql.exec("SELECT byte_len FROM blobs WHERE hash = ?", hash).toArray();
    if (existing.length > 0) {
      return jsonResponse({ ok: true, hash, bytes: byteLen, existed: true }, 200);
    }

    const now = this.nowFn();
    const clientIp = request.headers.get("x-harbor-client-ip")?.trim().slice(0, 45) || "127.0.0.1";
    const quota = this.consumeBlobWriteQuota(clientIp, now);
    if (!quota.allowed) {
      return jsonResponse(
        {
          ok: false,
          error: "blob_rate_limited",
          retry_after_ms: quota.retryAfterMs,
        },
        429,
      );
    }

    sql.exec(
      "INSERT OR IGNORE INTO blobs (hash, body, byte_len, created_ms, last_access_ms) VALUES (?, ?, ?, ?, ?)",
      hash,
      bodyText,
      byteLen,
      now,
      now,
    );

    this.pruneBlobsIfNeeded(now);
    return jsonResponse({ ok: true, hash, bytes: byteLen, existed: false }, 200);
  }

  private handleGetBlob(hash: string): Response {
    const sql = this.ctx.storage.sql;
    const rows = sql
      .exec("SELECT body, last_access_ms FROM blobs WHERE hash = ?", hash)
      .toArray() as unknown as Array<{ body: string; last_access_ms: number }>;
    const row = rows[0];
    if (!row) {
      return jsonResponse({ ok: false, error: "blob_not_found" }, 404);
    }

    // Lazily refresh last_access_ms only if older than 10 min (avoids SQLite write on every GET)
    const now = this.nowFn();
    if (now - Number(row.last_access_ms) > BLOB_ACCESS_TOUCH_INTERVAL_MS) {
      sql.exec("UPDATE blobs SET last_access_ms = ? WHERE hash = ?", now, hash);
    }

    return new Response(row.body, {
      status: 200,
      headers: { "Content-Type": "application/json; charset=utf-8" },
    });
  }

  private pruneBlobsIfNeeded(now: number): void {
    const sql = this.ctx.storage.sql;
    const stats = sql
      .exec("SELECT COUNT(*) AS cnt, COALESCE(SUM(byte_len), 0) AS total FROM blobs")
      .toArray() as unknown as Array<{ cnt: number; total: number }>;
    const stat = stats[0];
    if (!stat) {
      return;
    }
    let cnt = Number(stat.cnt);
    let total = Number(stat.total);

    if (cnt <= this.maxBlobs && total <= this.maxBlobTotalBytes) {
      return;
    }

    for (const [hash, at] of this.snapshotReads) {
      if (now - at <= SNAPSHOT_UPLOAD_WINDOW_MS) break;
      this.snapshotReads.delete(hash);
    }

    type Candidate = { hash: string; byte_len: number; last_access_ms: number };
    const lastUse = (row: Candidate) => Math.max(row.last_access_ms, this.snapshotReads.get(row.hash) ?? 0);
    while (cnt > this.maxBlobs || total > this.maxBlobTotalBytes) {
      // Recent probes can move at most snapshotReads.size rows out of the oldest 64.
      const candidates = sql.exec(
        "SELECT hash, byte_len, last_access_ms FROM blobs ORDER BY last_access_ms ASC, created_ms ASC LIMIT ?",
        64 + this.snapshotReads.size,
      ).toArray() as unknown as Candidate[];
      if (!candidates.length) throw new Error("blob_eviction_no_candidates");
      if (this.snapshotReads.size) candidates.sort((a, b) => lastUse(a) - lastUse(b));
      for (const row of candidates.slice(0, 64)) {
        sql.exec("DELETE FROM blobs WHERE hash = ?", row.hash);
        this.snapshotReads.delete(row.hash);
        cnt -= 1;
        total -= Number(row.byte_len);
        if (cnt <= this.maxBlobs && total <= this.maxBlobTotalBytes) return;
      }
    }
  }
}
