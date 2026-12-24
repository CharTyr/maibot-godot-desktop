import {
  type ChannelInfo,
  type Env,
  FP_ID_RE,
  HARBOR_AUTO_SOFT_CAP,
  HARBOR_HARD_CAP,
  HARBOR_MAX_CHANNEL_ID,
  HARBOR_MIN_CHANNEL_ID,
  type LobbyReportBody,
  MAX_BLOB_BYTES,
  type MatchRequestBody,
  type MatchResponseBody,
  PASSCODE_RE,
  SHA256_HEX_RE,
  jsonResponse,
  parseRoomId,
} from "./protocol";

const DEFAULT_STALE_SHARD_TTL_MS = 15 * 60 * 1000; // 15 minutes
const DEFAULT_MAX_BLOBS = 2000;
const DEFAULT_MAX_BLOB_TOTAL_BYTES = 32 * 1024 * 1024; // 32 MB

export interface LobbyOptions {
  nowFn?: () => number;
  staleShardTtlMs?: number;
  maxBlobs?: number;
  maxBlobTotalBytes?: number;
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
  private readonly nowFn: () => number;
  private readonly staleShardTtlMs: number;
  private readonly maxBlobs: number;
  private readonly maxBlobTotalBytes: number;

  constructor(ctx: DurableObjectState, _env: Env, options?: LobbyOptions) {
    this.ctx = ctx;
    this.nowFn = options?.nowFn ?? (() => Date.now());
    this.staleShardTtlMs = options?.staleShardTtlMs ?? DEFAULT_STALE_SHARD_TTL_MS;
    this.maxBlobs = options?.maxBlobs ?? DEFAULT_MAX_BLOBS;
    this.maxBlobTotalBytes = options?.maxBlobTotalBytes ?? DEFAULT_MAX_BLOB_TOTAL_BYTES;
    this.initSchema();
  }

  private initSchema(): void {
    const sql = this.ctx.storage.sql;
    sql.exec(`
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
        created_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_blobs_created ON blobs(created_ms);
    `);
  }

  private pruneStale(now: number): void {
    const sql = this.ctx.storage.sql;
    const cutoff = now - this.staleShardTtlMs;
    sql.exec("DELETE FROM shards WHERE updated_ms < ? OR count <= 0", cutoff);
    sql.exec("DELETE FROM grace_index WHERE grace_until_ms <= ?", now);
  }

  private getShard(roomId: string): ShardRow | null {
    const rows = this.ctx.storage.sql
      .exec("SELECT room_id, channel_id, is_private, display_label, count, active_count, updated_ms FROM shards WHERE room_id = ?", roomId)
      .toArray() as unknown as ShardRow[];
    return rows[0] ?? null;
  }

  private getActiveGraceForFp(fpId: string, now: number): GraceIndexRow | null {
    const rows = this.ctx.storage.sql
      .exec("SELECT fp_id, room_id, grace_until_ms FROM grace_index WHERE fp_id = ? AND grace_until_ms > ?", fpId, now)
      .toArray() as unknown as GraceIndexRow[];
    return rows[0] ?? null;
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname;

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

  private async handleMatch(request: Request): Promise<Response> {
    const now = this.nowFn();
    this.pruneStale(now);

    let body: MatchRequestBody = {};
    const rawText = await request.text();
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

    const mode = body.mode ?? "auto";
    const fpId = typeof body.fp_id === "string" && FP_ID_RE.test(body.fp_id) ? body.fp_id : null;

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

      if (count >= HARBOR_HARD_CAP && !hasGraceSeat) {
        return jsonResponse(
          {
            ok: false,
            error: "room_full",
            room_id: roomId,
            count,
            cap: HARBOR_HARD_CAP,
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
        cap: HARBOR_HARD_CAP,
        soft_cap: HARBOR_AUTO_SOFT_CAP,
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

      if (count >= HARBOR_HARD_CAP && !hasGraceSeat) {
        return jsonResponse(
          {
            ok: false,
            error: "room_full",
            room_id: roomId,
            count,
            cap: HARBOR_HARD_CAP,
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
        cap: HARBOR_HARD_CAP,
        soft_cap: HARBOR_AUTO_SOFT_CAP,
        ...(hasGraceSeat ? { resumed_hint: true } : {}),
        ws_path: `/ws/${roomId}`,
      };
      return jsonResponse(resp, 200);
    }

    if (mode !== "auto") {
      return jsonResponse({ ok: false, error: "invalid_mode" }, 400);
    }

    // 1. If fp_id already holds a grace-period seat in an existing shard, route right back!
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
            cap: HARBOR_HARD_CAP,
            soft_cap: HARBOR_AUTO_SOFT_CAP,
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

    const underSoftCap = publicShards.filter((s) => s.count < HARBOR_AUTO_SOFT_CAP);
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
        cap: HARBOR_HARD_CAP,
        soft_cap: HARBOR_AUTO_SOFT_CAP,
        ws_path: `/ws/${chosen.room_id}`,
      };
      return jsonResponse(resp, 200);
    }

    // 3. All existing public shards have count >= 18 (or none exist yet): open smallest unused pub-N.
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
          cap: HARBOR_HARD_CAP,
          soft_cap: HARBOR_AUTO_SOFT_CAP,
          ws_path: `/ws/${roomId}`,
        };
        return jsonResponse(resp, 200);
      }
    }

    // 4. All 99 channels are >= 18; fallback to least-full channel under HARD_CAP.
    const underHardCap = publicShards.filter((s) => s.count < HARBOR_HARD_CAP);
    if (underHardCap.length > 0) {
      underHardCap.sort((a, b) => a.count - b.count || (a.channel_id ?? 999) - (b.channel_id ?? 999));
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
        cap: HARBOR_HARD_CAP,
        soft_cap: HARBOR_AUTO_SOFT_CAP,
        ws_path: `/ws/${chosen.room_id}`,
      };
      return jsonResponse(resp, 200);
    }

    return jsonResponse({ ok: false, error: "all_rooms_full", cap: HARBOR_HARD_CAP }, 503);
  }

  private handleChannels(): Response {
    const now = this.nowFn();
    this.pruneStale(now);

    const rows = this.ctx.storage.sql
      .exec(
        "SELECT room_id, channel_id, display_label, count, active_count FROM shards WHERE is_private = 0 AND channel_id IS NOT NULL AND count > 0 ORDER BY channel_id ASC",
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
      cap: HARBOR_HARD_CAP,
    }));

    return jsonResponse({ ok: true, channels }, 200);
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
    if (!parsed) {
      return jsonResponse({ ok: false, error: "invalid_room_id" }, 400);
    }

    const count = Math.max(0, Math.min(HARBOR_HARD_CAP, Math.trunc(Number(body.count) || 0)));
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
          sql.exec("DELETE FROM grace_index WHERE fp_id = ? AND room_id = ?", fpId, parsed.room_id);
        }
      }
    }

    this.pruneStale(now);
    return jsonResponse({ ok: true }, 200);
  }

  private async handlePutBlob(hash: string, request: Request): Promise<Response> {
    const bodyText = await request.text();
    const byteLen = new TextEncoder().encode(bodyText).byteLength;
    if (byteLen === 0 || byteLen > MAX_BLOB_BYTES) {
      return jsonResponse({ ok: false, error: "invalid_blob_size" }, 400);
    }

    const sql = this.ctx.storage.sql;
    // Zero SQLite write cost on duplicate upload of immutable content-addressed blob
    const existing = sql.exec("SELECT byte_len FROM blobs WHERE hash = ?", hash).toArray();
    if (existing.length > 0) {
      return jsonResponse({ ok: true, hash, bytes: byteLen, existed: true }, 200);
    }

    const now = this.nowFn();
    sql.exec(
      "INSERT OR IGNORE INTO blobs (hash, body, byte_len, created_ms) VALUES (?, ?, ?, ?)",
      hash,
      bodyText,
      byteLen,
      now,
    );

    this.pruneBlobsIfNeeded();
    return jsonResponse({ ok: true, hash, bytes: byteLen, existed: false }, 200);
  }

  private handleGetBlob(hash: string): Response {
    const rows = this.ctx.storage.sql
      .exec("SELECT body FROM blobs WHERE hash = ?", hash)
      .toArray() as unknown as Array<{ body: string }>;
    const row = rows[0];
    if (!row) {
      return jsonResponse({ ok: false, error: "blob_not_found" }, 404);
    }
    return new Response(row.body, {
      status: 200,
      headers: { "Content-Type": "application/json; charset=utf-8" },
    });
  }

  private pruneBlobsIfNeeded(): void {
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

    const excessRows = sql
      .exec("SELECT hash, byte_len FROM blobs ORDER BY created_ms ASC LIMIT 64")
      .toArray() as unknown as Array<{ hash: string; byte_len: number }>;

    for (const row of excessRows) {
      if (cnt <= this.maxBlobs && total <= this.maxBlobTotalBytes) {
        break;
      }
      sql.exec("DELETE FROM blobs WHERE hash = ?", row.hash);
      cnt -= 1;
      total -= Number(row.byte_len);
    }
  }
}
