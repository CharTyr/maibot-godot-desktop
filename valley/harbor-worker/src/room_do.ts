import { AUTH_CLOCK_SKEW_MS, verifyAuthHandshake } from "./crypto";
import {
  DEFAULT_HARBOR_SPAWN,
  EARSHOT_RADIUS_SQ,
  checkFurniturePlacementBounds,
  getFootprintTiles,
  isBannedDropItem,
  isValidFishCastPos,
  isValidGridPos,
} from "./harbor_map_bounds";
import {
  type CompactProfileMap,
  DEFAULT_ACTIVE_WINDOW_MS,
  DEFAULT_GRACE_TTL_MS,
  DEFAULT_MAX_CONNS_PER_IP,
  type DropItemPayload,
  type Env,
  FP_ID_RE,
  type GroundDrop,
  HARBOR_HARD_CAP,
  HARBOR_UTC_OFFSET_SEC,
  HARBOR_WEATHER_SEED,
  type LobbyReportBody,
  MAX_ATTACHMENT_BYTES,
  MAX_DROPS_PER_PLAYER,
  MAX_FURN_PER_PLAYER,
  MAX_ITEM_JSON_BYTES,
  MAX_SAY_LENGTH,
  PING_REQUEST_FRAME,
  PONG_RESPONSE_FRAME,
  type ParsedRoomMeta,
  type PeerWireState,
  type PlacedFurniture,
  SHA256_HEX_RE,
  type WsAttachment,
  attachmentToPeerWire,
  jsonResponse,
  parseRoomId,
} from "./protocol";

const LOBBY_SINGLETON_NAME = "global-lobby";
const MAX_WS_FRAME_BYTES = 32_768;
const MAX_WAYPOINTS = 32;
const MAX_NONCE_CACHE_SIZE = 2048;

const SAY_BUCKET_CAPACITY = 4;
const SAY_BUCKET_REFILL_PER_SEC = 0.5; // 1 msg / 2.0s

const ACTION_BUCKET_CAPACITY = 8;
const ACTION_BUCKET_REFILL_PER_SEC = 8; // <= 8 events/sec

const WORLD_BUCKET_CAPACITY = 6;
const WORLD_BUCKET_REFILL_PER_SEC = 2;

const FISH_PHASES = new Set(["cast", "hook", "catch", "cancel"]);

interface TokenBucket {
  tokens: number;
  lastRefillMs: number;
}

interface GraceSessionRow {
  fp_id: string;
  name: string;
  home: string;
  title: string;
  is_lake: number;
  appearance_hash: string;
  profile_json: string;
  cx: number;
  cz: number;
  seat_uid: string;
  umbrella_id: string;
  held_tool: string;
  grace_until_ms: number;
}

interface FurnRow {
  uid: string;
  owner_fp: string;
  owner_name: string;
  item_id: string;
  bp_hash: string;
  variant: string;
  fp_w: number;
  fp_d: number;
  gx: number;
  gz: number;
  rot: number;
  placed_ms: number;
}

interface DropRow {
  drop_uid: string;
  client_drop_id: string;
  owner_fp: string;
  owner_name: string;
  owner_home: string;
  item_json: string;
  gx: number;
  gz: number;
  dropped_ms: number;
}

export interface RoomDOOptions {
  nowFn?: () => number;
  createWebSocketPair?: () => [WebSocket, WebSocket];
  createUpgradeResponse?: (client: WebSocket) => Response;
}

function roundCoord(v: number): number {
  return Math.round(v * 100) / 100;
}

function sanitizeLabel(value: unknown, maxLen: number, fallback: string): string {
  if (typeof value !== "string") {
    return fallback;
  }
  const cleaned = value.replace(/[\x00-\x1f\x7f]/g, " ").trim();
  if (cleaned.length === 0) {
    return fallback;
  }
  return cleaned.slice(0, maxLen);
}

function sanitizeIdToken(value: unknown, maxLen: number): string {
  if (typeof value !== "string") {
    return "";
  }
  return value.replace(/[\x00-\x1f\x7f]/g, "").trim().slice(0, maxLen);
}

function sanitizeCompactProfile(raw: unknown): CompactProfileMap {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return {};
  }
  const src = raw as Record<string, unknown>;
  const out: CompactProfileMap = {};
  const excludedKeys = new Set([
    "name",
    "nm",
    "home",
    "hm",
    "title",
    "tl",
    "is_lake",
    "lk",
    "appearance_hash",
    "ah",
    "fp_id",
    "pub_spki_b64",
    "sig_b64",
  ]);
  let count = 0;
  for (const [k, v] of Object.entries(src)) {
    if (count >= 12) {
      break;
    }
    if (excludedKeys.has(k) || k.length === 0 || k.length > 24) {
      continue;
    }
    if (typeof v === "string") {
      out[k] = v.replace(/[\x00-\x1f\x7f]/g, "").slice(0, 32);
      count++;
    } else if (typeof v === "number" && Number.isFinite(v)) {
      out[k] = roundCoord(v);
      count++;
    } else if (typeof v === "boolean") {
      out[k] = v;
      count++;
    }
  }
  return out;
}

export function serializeAttachmentChecked(ws: WebSocket, att: WsAttachment): number {
  const encoder = new TextEncoder();
  let bytes = encoder.encode(JSON.stringify(att)).byteLength;
  if (bytes > MAX_ATTACHMENT_BYTES) {
    att.pf = {};
    bytes = encoder.encode(JSON.stringify(att)).byteLength;
  }
  if (bytes > MAX_ATTACHMENT_BYTES) {
    att.tl = att.tl.slice(0, 12);
    att.nm = att.nm.slice(0, 12);
    att.hm = att.hm.slice(0, 12);
    bytes = encoder.encode(JSON.stringify(att)).byteLength;
  }
  if (bytes > MAX_ATTACHMENT_BYTES) {
    throw new Error(`WsAttachment exceeded ${MAX_ATTACHMENT_BYTES} bytes (${bytes})`);
  }
  ws.serializeAttachment(att);
  return bytes;
}

function consumeBucket(
  map: Map<string, TokenBucket>,
  key: string,
  capacity: number,
  refillPerSec: number,
  now: number,
): { allowed: true } | { allowed: false; retryAfterMs: number } {
  let bucket = map.get(key);
  if (!bucket) {
    bucket = { tokens: capacity, lastRefillMs: now };
    map.set(key, bucket);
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
  const retryAfterMs = Math.max(50, Math.ceil((deficit / refillPerSec) * 1000));
  return { allowed: false, retryAfterMs };
}

function parseEnvInt(raw: string | undefined, fallback: number, min: number, max: number): number {
  if (!raw) {
    return fallback;
  }
  const parsed = Number.parseInt(raw, 10);
  if (!Number.isFinite(parsed)) {
    return fallback;
  }
  return Math.max(min, Math.min(max, parsed));
}

function extractClientIp(request: Request): string {
  const cfIp = request.headers.get("CF-Connecting-IP")?.trim();
  if (cfIp) {
    return cfIp.slice(0, 45);
  }
  const xff = request.headers.get("X-Forwarded-For");
  if (xff) {
    const first = xff.split(",")[0]?.trim();
    if (first) {
      return first.slice(0, 45);
    }
  }
  const realIp = request.headers.get("X-Real-IP")?.trim();
  if (realIp) {
    return realIp.slice(0, 45);
  }
  return "127.0.0.1";
}

function isLoopbackIp(ip: string): boolean {
  return ip === "127.0.0.1" || ip === "::1" || ip === "localhost" || ip === "::ffff:127.0.0.1";
}

function rowToFurniture(row: FurnRow): PlacedFurniture {
  return {
    uid: row.uid,
    owner_fp: row.owner_fp,
    owner_name: row.owner_name,
    item_id: row.item_id,
    bp_hash: row.bp_hash,
    variant: row.variant,
    fp_w: Number(row.fp_w),
    fp_d: Number(row.fp_d),
    gx: Number(row.gx),
    gz: Number(row.gz),
    rot: Number(row.rot),
    placed_ms: Number(row.placed_ms),
  };
}

function rowToDrop(row: DropRow): GroundDrop {
  let item: DropItemPayload;
  try {
    item = JSON.parse(row.item_json) as DropItemPayload;
  } catch {
    item = { id: "unknown" };
  }
  return {
    drop_uid: row.drop_uid,
    client_drop_id: row.client_drop_id,
    owner_fp: row.owner_fp,
    owner_name: row.owner_name,
    owner_home: row.owner_home,
    item,
    gx: Number(row.gx),
    gz: Number(row.gz),
    dropped_ms: Number(row.dropped_ms),
  };
}

function graceRowToPeer(row: GraceSessionRow): PeerWireState {
  let profile: CompactProfileMap = {};
  try {
    const parsed = JSON.parse(row.profile_json);
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      profile = parsed as CompactProfileMap;
    }
  } catch {
    profile = {};
  }
  return {
    fp_id: row.fp_id,
    name: row.name,
    home: row.home,
    title: row.title,
    is_lake: Boolean(row.is_lake),
    appearance_hash: row.appearance_hash,
    profile,
    cx: Number(row.cx),
    cz: Number(row.cz),
    tx: Number(row.cx),
    tz: Number(row.cz),
    seat_uid: row.seat_uid,
    umbrella_id: row.umbrella_id,
    held_tool: row.held_tool,
    active_ms: 0,
    in_grace: true,
    grace_until_ms: Number(row.grace_until_ms),
  };
}

function seatMatchesFurniture(seatUid: string, furnUid: string): boolean {
  if (!seatUid) {
    return false;
  }
  return (
    seatUid === furnUid ||
    seatUid === `furn:${furnUid}` ||
    seatUid.startsWith(`furn:${furnUid}:`) ||
    seatUid.startsWith(`${furnUid}:`)
  );
}

export class RoomDO implements DurableObject {
  private readonly ctx: DurableObjectState;
  private readonly env: Env;
  private readonly nowFn: () => number;
  private readonly createWebSocketPair: () => [WebSocket, WebSocket];
  private readonly createUpgradeResponse: (client: WebSocket) => Response;

  // Pure in-memory state (zero SQLite write cost, rebuilt cleanly after hibernation)
  private cachedRoomMeta: ParsedRoomMeta | null = null;
  private readonly sayBuckets = new Map<string, TokenBucket>();
  private readonly actionBuckets = new Map<string, TokenBucket>();
  private readonly worldBuckets = new Map<string, TokenBucket>();
  private readonly usedNonces = new Map<string, number>();
  private readonly closedSockets = new WeakSet<WebSocket>();
  private readonly unauthStrikes = new WeakMap<WebSocket, number>();
  private msgSeq = 0;

  constructor(ctx: DurableObjectState, env: Env, options?: RoomDOOptions) {
    this.ctx = ctx;
    this.env = env;
    this.nowFn = options?.nowFn ?? (() => Date.now());
    this.createWebSocketPair =
      options?.createWebSocketPair ??
      (() => {
        const pair = new WebSocketPair();
        return [pair[0], pair[1]];
      });
    this.createUpgradeResponse =
      options?.createUpgradeResponse ??
      ((client: WebSocket) => new Response(null, { status: 101, webSocket: client }));

    this.initSchema();

    // Zero-wakeup heartbeat auto-response
    if (typeof WebSocketRequestResponsePair !== "undefined") {
      this.ctx.setWebSocketAutoResponse(
        new WebSocketRequestResponsePair(PING_REQUEST_FRAME, PONG_RESPONSE_FRAME),
      );
    }
  }

  private initSchema(): void {
    this.ctx.storage.sql.exec(`
      CREATE TABLE IF NOT EXISTS room_meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS grace_sessions (
        fp_id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        home TEXT NOT NULL,
        title TEXT NOT NULL,
        is_lake INTEGER NOT NULL DEFAULT 0,
        appearance_hash TEXT NOT NULL DEFAULT '',
        profile_json TEXT NOT NULL DEFAULT '{}',
        cx REAL NOT NULL,
        cz REAL NOT NULL,
        seat_uid TEXT NOT NULL DEFAULT '',
        umbrella_id TEXT NOT NULL DEFAULT '',
        held_tool TEXT NOT NULL DEFAULT '',
        grace_until_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_grace_sessions_until ON grace_sessions(grace_until_ms);
      CREATE TABLE IF NOT EXISTS placed_furniture (
        uid TEXT PRIMARY KEY,
        owner_fp TEXT NOT NULL,
        owner_name TEXT NOT NULL,
        item_id TEXT NOT NULL,
        bp_hash TEXT NOT NULL DEFAULT '',
        variant TEXT NOT NULL DEFAULT '',
        fp_w INTEGER NOT NULL DEFAULT 1,
        fp_d INTEGER NOT NULL DEFAULT 1,
        gx INTEGER NOT NULL,
        gz INTEGER NOT NULL,
        rot INTEGER NOT NULL DEFAULT 0,
        placed_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_furn_owner ON placed_furniture(owner_fp);
      CREATE TABLE IF NOT EXISTS ground_drops (
        drop_uid TEXT PRIMARY KEY,
        client_drop_id TEXT NOT NULL DEFAULT '',
        owner_fp TEXT NOT NULL,
        owner_name TEXT NOT NULL,
        owner_home TEXT NOT NULL,
        item_json TEXT NOT NULL,
        gx REAL NOT NULL,
        gz REAL NOT NULL,
        dropped_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_drop_owner ON ground_drops(owner_fp);
    `);
  }

  private getGraceTtlMs(): number {
    return parseEnvInt(this.env.GRACE_TTL_MS, DEFAULT_GRACE_TTL_MS, 50, 120_000);
  }

  private getActiveWindowMs(): number {
    return parseEnvInt(this.env.ACTIVE_WINDOW_MS, DEFAULT_ACTIVE_WINDOW_MS, 1000, 3_600_000);
  }

  private getMaxConnsPerIp(): number {
    return parseEnvInt(this.env.MAX_CONNS_PER_IP, DEFAULT_MAX_CONNS_PER_IP, 1, 64);
  }

  private isLocalMultiClientEnabled(): boolean {
    return this.env.ALLOW_LOCAL_MULTI_CLIENT === "1" || this.env.ALLOW_LOCAL_MULTI_CLIENT === "true";
  }

  private ensureRoomMeta(roomIdHint?: string): ParsedRoomMeta {
    if (this.cachedRoomMeta) {
      return this.cachedRoomMeta;
    }

    const rows = this.ctx.storage.sql
      .exec("SELECT value FROM room_meta WHERE key = 'room_id'")
      .toArray() as unknown as Array<{ value: string }>;

    if (rows[0]?.value) {
      const parsed = parseRoomId(rows[0].value);
      if (parsed) {
        this.cachedRoomMeta = parsed;
        return parsed;
      }
    }

    const candidate = roomIdHint ?? "pub-1";
    const parsed = parseRoomId(candidate) ?? {
      room_id: "pub-1",
      display_label: "公共 1 线",
      is_private: false,
      channel_id: 1,
      passcode: null,
    };

    this.ctx.storage.sql.exec(
      "INSERT OR REPLACE INTO room_meta (key, value) VALUES ('room_id', ?)",
      parsed.room_id,
    );
    this.cachedRoomMeta = parsed;
    return parsed;
  }

  private readAttachment(ws: WebSocket): WsAttachment | null {
    try {
      const att = ws.deserializeAttachment() as WsAttachment | null | undefined;
      if (att && typeof att === "object" && typeof att.ip === "string") {
        return att;
      }
      return null;
    } catch {
      return null;
    }
  }

  private sendJson(ws: WebSocket, payload: unknown): void {
    try {
      ws.send(JSON.stringify(payload));
    } catch {
      // Socket already closing/closed
    }
  }

  private broadcastAuthenticated(payload: unknown, excludeWs?: WebSocket): void {
    const encoded = JSON.stringify(payload);
    for (const sock of this.ctx.getWebSockets()) {
      if (sock === excludeWs) {
        continue;
      }
      const att = this.readAttachment(sock);
      if (!att || !att.fp) {
        continue;
      }
      try {
        sock.send(encoded);
      } catch {
        // Ignore broken sockets; close handler cleans up
      }
    }
  }

  private getAuthenticatedSockets(): Array<{ ws: WebSocket; att: WsAttachment }> {
    const out: Array<{ ws: WebSocket; att: WsAttachment }> = [];
    for (const sock of this.ctx.getWebSockets()) {
      const att = this.readAttachment(sock);
      if (att && att.fp) {
        out.push({ ws: sock, att });
      }
    }
    return out;
  }

  private getValidGraceRows(now: number): GraceSessionRow[] {
    return this.ctx.storage.sql
      .exec("SELECT * FROM grace_sessions WHERE grace_until_ms > ?", now)
      .toArray() as unknown as GraceSessionRow[];
  }

  private computeRoomCounts(now: number): { count: number; activeCount: number } {
    const activeWindow = this.getActiveWindowMs();
    const connectedFps = new Set<string>();
    let activeCount = 0;

    for (const { att } of this.getAuthenticatedSockets()) {
      if (!connectedFps.has(att.fp)) {
        connectedFps.add(att.fp);
        if (now - att.act_ms <= activeWindow) {
          activeCount += 1;
        }
      }
    }

    const graceRows = this.getValidGraceRows(now);
    let graceOnlyCount = 0;
    for (const row of graceRows) {
      if (!connectedFps.has(row.fp_id)) {
        graceOnlyCount += 1;
      }
    }

    return {
      count: connectedFps.size + graceOnlyCount,
      activeCount,
    };
  }

  private scheduleReportToLobby(
    graceUpdates?: LobbyReportBody["grace_updates"],
  ): void {
    const promise = this.reportToLobby(graceUpdates).catch(() => {});
    this.ctx.waitUntil(promise);
  }

  private async reportToLobby(
    graceUpdates?: LobbyReportBody["grace_updates"],
  ): Promise<void> {
    if (!this.env.LOBBY) {
      return;
    }
    const meta = this.ensureRoomMeta();
    const now = this.nowFn();
    const { count, activeCount } = this.computeRoomCounts(now);

    const payload: LobbyReportBody = {
      room_id: meta.room_id,
      channel_id: meta.channel_id,
      is_private: meta.is_private,
      display_label: meta.display_label,
      count,
      active_count: activeCount,
      ...(graceUpdates ? { grace_updates: graceUpdates } : {}),
    };

    const lobby = this.env.LOBBY.get(this.env.LOBBY.idFromName(LOBBY_SINGLETON_NAME));
    await lobby.fetch("https://lobby.internal/internal/report", {
      method: "POST",
      headers: { "Content-Type": "application/json; charset=utf-8" },
      body: JSON.stringify(payload),
    });
  }

  private async syncNextGraceAlarm(): Promise<void> {
    const rows = this.ctx.storage.sql
      .exec("SELECT MIN(grace_until_ms) AS next_ms FROM grace_sessions")
      .toArray() as unknown as Array<{ next_ms: number | null }>;
    const nextMs = rows[0]?.next_ms;
    if (typeof nextMs === "number" && Number.isFinite(nextMs)) {
      await this.ctx.storage.setAlarm(nextMs);
    }
  }

  private clearSeatsOnFurniture(furnUids: string[]): void {
    if (furnUids.length === 0) {
      return;
    }
    for (const { ws, att } of this.getAuthenticatedSockets()) {
      if (att.st && furnUids.some((uid) => seatMatchesFurniture(att.st, uid))) {
        att.st = "";
        serializeAttachmentChecked(ws, att);
        this.sendJson(ws, {
          t: "state_ack",
          seat_uid: "",
          umbrella_id: att.um,
          held_tool: att.tl_id,
          reaction: "",
          appearance_hash: att.ah,
        });
        this.broadcastAuthenticated(
          {
            t: "peer_state",
            fp_id: att.fp,
            seat_uid: "",
            umbrella_id: att.um,
            held_tool: att.tl_id,
            reaction: "",
            appearance_hash: att.ah,
          },
          ws,
        );
      }
    }
    // Also clear grace sessions seated on removed furniture
    const graceRows = this.ctx.storage.sql
      .exec("SELECT fp_id, seat_uid FROM grace_sessions WHERE seat_uid != ''")
      .toArray() as unknown as Array<{ fp_id: string; seat_uid: string }>;
    for (const row of graceRows) {
      if (furnUids.some((uid) => seatMatchesFurniture(row.seat_uid, uid))) {
        this.ctx.storage.sql.exec(
          "UPDATE grace_sessions SET seat_uid = '' WHERE fp_id = ?",
          row.fp_id,
        );
      }
    }
  }

  private purgeOwnerAssets(fpId: string): {
    removedFurnUids: string[];
    removedDropUids: string[];
    returnedDropIds: string[];
  } {
    const sql = this.ctx.storage.sql;

    const furnRows = sql
      .exec("DELETE FROM placed_furniture WHERE owner_fp = ? RETURNING uid", fpId)
      .toArray() as unknown as Array<{ uid: string }>;
    const removedFurnUids = furnRows.map((r) => r.uid);
    if (removedFurnUids.length > 0) {
      this.clearSeatsOnFurniture(removedFurnUids);
    }

    const dropRows = sql
      .exec(
        "DELETE FROM ground_drops WHERE owner_fp = ? RETURNING drop_uid, client_drop_id",
        fpId,
      )
      .toArray() as unknown as Array<{ drop_uid: string; client_drop_id: string }>;
    const removedDropUids = dropRows.map((r) => r.drop_uid);
    const returnedDropIds = dropRows.map((r) =>
      r.client_drop_id && r.client_drop_id.length > 0 ? r.client_drop_id : r.drop_uid,
    );

    return { removedFurnUids, removedDropUids, returnedDropIds };
  }

  private pruneExpiredNonces(now: number): void {
    if (this.usedNonces.size === 0) {
      return;
    }
    for (const [k, exp] of this.usedNonces) {
      if (exp <= now) {
        this.usedNonces.delete(k);
      }
    }
    if (this.usedNonces.size > MAX_NONCE_CACHE_SIZE) {
      const overflow = this.usedNonces.size - MAX_NONCE_CACHE_SIZE;
      let removed = 0;
      for (const k of this.usedNonces.keys()) {
        this.usedNonces.delete(k);
        removed++;
        if (removed >= overflow) {
          break;
        }
      }
    }
  }

  async fetch(request: Request): Promise<Response> {
    const upgradeHeader = request.headers.get("Upgrade");
    if (!upgradeHeader || upgradeHeader.toLowerCase() !== "websocket") {
      return jsonResponse({ ok: false, error: "expected_websocket" }, 426);
    }

    const url = new URL(request.url);
    const headerRoomId = request.headers.get("x-harbor-room-id");
    let roomIdHint = headerRoomId ?? undefined;
    if (!roomIdHint && url.pathname.startsWith("/ws/")) {
      roomIdHint = decodeURIComponent(url.pathname.slice("/ws/".length));
    }
    if (roomIdHint && !parseRoomId(roomIdHint)) {
      return jsonResponse({ ok: false, error: "invalid_room_id" }, 400);
    }

    this.ensureRoomMeta(roomIdHint);

    const clientIp = extractClientIp(request);
    const maxPerIp = this.getMaxConnsPerIp();
    const bypassIpCap = isLoopbackIp(clientIp) && this.isLocalMultiClientEnabled();

    const allSockets = this.ctx.getWebSockets();
    if (!bypassIpCap) {
      let sameIpCount = 0;
      for (const sock of allSockets) {
        const att = this.readAttachment(sock);
        if (att && att.ip === clientIp) {
          sameIpCount += 1;
        }
      }
      if (sameIpCount >= maxPerIp) {
        return jsonResponse(
          { ok: false, error: "ip_connection_limit", max: maxPerIp },
          429,
        );
      }
    }

    // Hard anti-flood guard on unauthenticated raw socket count
    if (allSockets.length >= HARBOR_HARD_CAP + 8) {
      return jsonResponse({ ok: false, error: "room_busy" }, 503);
    }

    const [client, server] = this.createWebSocketPair();
    this.ctx.acceptWebSocket(server);

    const now = this.nowFn();
    const initialAtt: WsAttachment = {
      fp: "",
      nm: "",
      hm: "",
      tl: "",
      lk: false,
      ah: "",
      pf: {},
      cx: DEFAULT_HARBOR_SPAWN.cx,
      cz: DEFAULT_HARBOR_SPAWN.cz,
      tx: DEFAULT_HARBOR_SPAWN.cx,
      tz: DEFAULT_HARBOR_SPAWN.cz,
      st: "",
      um: "",
      tl_id: "",
      ip: clientIp,
      act_ms: now,
    };
    serializeAttachmentChecked(server, initialAtt);

    return this.createUpgradeResponse(client);
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): Promise<void> {
    if (typeof message !== "string") {
      this.sendJson(ws, { t: "error", code: "binary_unsupported" });
      return;
    }

    if (message === PING_REQUEST_FRAME) {
      ws.send(PONG_RESPONSE_FRAME);
      return;
    }

    if (new TextEncoder().encode(message).byteLength > MAX_WS_FRAME_BYTES) {
      this.sendJson(ws, { t: "error", code: "frame_too_large" });
      return;
    }

    let msg: Record<string, unknown>;
    try {
      const parsed = JSON.parse(message);
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        this.sendJson(ws, { t: "error", code: "invalid_json" });
        return;
      }
      msg = parsed as Record<string, unknown>;
    } catch {
      this.sendJson(ws, { t: "error", code: "invalid_json" });
      return;
    }

    const msgType = typeof msg.t === "string" ? msg.t : "";
    if (msgType === "ping") {
      ws.send(PONG_RESPONSE_FRAME);
      return;
    }

    const att = this.readAttachment(ws);
    if (!att) {
      this.sendJson(ws, { t: "error", code: "missing_session" });
      ws.close(4000, "missing_session");
      return;
    }

    if (!att.fp) {
      if (msgType !== "hello") {
        const strikes = (this.unauthStrikes.get(ws) ?? 0) + 1;
        this.unauthStrikes.set(ws, strikes);
        this.sendJson(ws, { t: "error", code: "auth_required" });
        if (strikes >= 5) {
          ws.close(4003, "auth_required");
        }
        return;
      }
      await this.handleHello(ws, att, msg);
      return;
    }

    switch (msgType) {
      case "hello":
        this.sendJson(ws, { t: "error", code: "already_authenticated" });
        return;
      case "move":
        this.handleMove(ws, att, msg);
        return;
      case "state":
        this.handleState(ws, att, msg);
        return;
      case "fish":
        this.handleFish(ws, att, msg);
        return;
      case "say":
        this.handleSay(ws, att, msg);
        return;
      case "furn_place":
        this.handleFurnPlace(ws, att, msg);
        return;
      case "furn_stow":
        this.handleFurnStow(ws, att, msg);
        return;
      case "item_drop":
        this.handleItemDrop(ws, att, msg);
        return;
      case "item_claim":
        this.handleItemClaim(ws, att, msg);
        return;
      case "bye":
        this.handleBye(ws, att);
        return;
      default:
        this.sendJson(ws, { t: "error", code: "unknown_message_type", type: msgType });
    }
  }

  private async handleHello(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): Promise<void> {
    const now = this.nowFn();
    const meta = this.ensureRoomMeta();

    if (msg.room_code !== undefined && msg.room_code !== meta.room_id) {
      this.sendJson(ws, { t: "error", code: "room_mismatch" });
      ws.close(4003, "room_mismatch");
      return;
    }

    const auth = await verifyAuthHandshake(
      {
        fp_id: msg.fp_id,
        pub_spki_b64: msg.pub_spki_b64,
        room_code: meta.room_id,
        ts_ms: msg.ts_ms,
        nonce: msg.nonce,
        sig_b64: msg.sig_b64,
      },
      now,
    );

    if (!auth.ok) {
      this.sendJson(ws, { t: "error", code: auth.code, message: auth.message });
      ws.close(4003, auth.code);
      return;
    }

    this.pruneExpiredNonces(now);
    const nonceKey = `${auth.fp_id}:${String(msg.nonce)}`;
    if (this.usedNonces.has(nonceKey)) {
      this.sendJson(ws, { t: "error", code: "nonce_replayed" });
      ws.close(4003, "nonce_replayed");
      return;
    }
    this.usedNonces.set(nonceKey, now + AUTH_CLOCK_SKEW_MS);

    const fpId = auth.fp_id;
    const rawProfileObj =
      msg.profile && typeof msg.profile === "object" && !Array.isArray(msg.profile)
        ? (msg.profile as Record<string, unknown>)
        : {};

    const nm = sanitizeLabel(msg.name ?? msg.nm ?? rawProfileObj.name ?? rawProfileObj.nm, 24, "旅人");
    const hm = sanitizeLabel(msg.home ?? msg.hm ?? rawProfileObj.home ?? rawProfileObj.hm, 24, "麦谷");
    const tl = sanitizeLabel(msg.title ?? msg.tl ?? rawProfileObj.title ?? rawProfileObj.tl, 32, "");
    const lk = Boolean(msg.is_lake ?? msg.lk ?? rawProfileObj.is_lake ?? rawProfileObj.lk ?? false);
    const rawAh = msg.appearance_hash ?? msg.ah ?? rawProfileObj.appearance_hash ?? rawProfileObj.ah;
    const ah = typeof rawAh === "string" && SHA256_HEX_RE.test(rawAh) ? rawAh : "";
    const pf = sanitizeCompactProfile(msg.profile ?? msg.pf);

    // Check if an existing live socket belongs to the same fp_id (seamless takeover)
    let replacedAtt: WsAttachment | null = null;
    for (const sock of this.ctx.getWebSockets()) {
      if (sock === ws) {
        continue;
      }
      const otherAtt = this.readAttachment(sock);
      if (otherAtt && otherAtt.fp === fpId) {
        replacedAtt = { ...otherAtt };
        otherAtt.fp = "";
        serializeAttachmentChecked(sock, otherAtt);
        this.closedSockets.add(sock);
        try {
          sock.close(4001, "replaced_by_new_session");
        } catch {
          // Ignore close error
        }
      }
    }

    // Check grace_sessions for this fp_id
    const graceRows = this.ctx.storage.sql
      .exec("SELECT * FROM grace_sessions WHERE fp_id = ?", fpId)
      .toArray() as unknown as GraceSessionRow[];
    const graceRow = graceRows[0] ?? null;

    let resumed = false;
    let cx: number = DEFAULT_HARBOR_SPAWN.cx;
    let cz: number = DEFAULT_HARBOR_SPAWN.cz;
    let st = "";
    let um = "";
    let tlId = "";

    if (graceRow) {
      if (Number(graceRow.grace_until_ms) > now) {
        resumed = true;
        cx = roundCoord(Number(graceRow.cx));
        cz = roundCoord(Number(graceRow.cz));
        st = graceRow.seat_uid;
        um = graceRow.umbrella_id;
        tlId = graceRow.held_tool;
        this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id = ?", fpId);
        await this.syncNextGraceAlarm();
      } else {
        // Grace already expired before alarm fired: clean up now and treat as fresh join
        this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id = ?", fpId);
        const purged = this.purgeOwnerAssets(fpId);
        this.broadcastAuthenticated({
          t: "peer_left",
          fp_id: fpId,
          removed_furn_uids: purged.removedFurnUids,
          removed_drop_uids: purged.removedDropUids,
        });
      }
    } else if (replacedAtt) {
      resumed = true;
      cx = replacedAtt.cx;
      cz = replacedAtt.cz;
      st = replacedAtt.st;
      um = replacedAtt.um;
      tlId = replacedAtt.tl_id;
    } else {
      // Fresh join: enforce 24-player hard cap (connected + active grace sessions)
      const { count } = this.computeRoomCounts(now);
      if (count >= HARBOR_HARD_CAP) {
        this.sendJson(ws, {
          t: "error",
          code: "room_full",
          cap: HARBOR_HARD_CAP,
          message: "Room is at maximum capacity (24)",
        });
        ws.close(4008, "room_full");
        return;
      }

      if (typeof msg.cx === "number" && typeof msg.cz === "number" && isValidGridPos(msg.cx, msg.cz)) {
        cx = roundCoord(msg.cx);
        cz = roundCoord(msg.cz);
      }
    }

    const nextAtt: WsAttachment = {
      fp: fpId,
      nm,
      hm,
      tl,
      lk,
      ah,
      pf,
      cx,
      cz,
      tx: cx,
      tz: cz,
      st,
      um,
      tl_id: tlId,
      ip: att.ip,
      act_ms: now,
    };
    serializeAttachmentChecked(ws, nextAtt);

    const selfState = attachmentToPeerWire(nextAtt);
    const peers: PeerWireState[] = [];
    const seenFps = new Set<string>([fpId]);

    for (const { ws: otherWs, att: otherAtt } of this.getAuthenticatedSockets()) {
      if (otherWs === ws || seenFps.has(otherAtt.fp)) {
        continue;
      }
      seenFps.add(otherAtt.fp);
      peers.push(attachmentToPeerWire(otherAtt));
    }

    for (const gRow of this.getValidGraceRows(now)) {
      if (!seenFps.has(gRow.fp_id)) {
        seenFps.add(gRow.fp_id);
        peers.push(graceRowToPeer(gRow));
      }
    }

    const placedFurniture = (
      this.ctx.storage.sql
        .exec("SELECT * FROM placed_furniture ORDER BY placed_ms ASC")
        .toArray() as unknown as FurnRow[]
    ).map(rowToFurniture);

    const groundDrops = (
      this.ctx.storage.sql
        .exec("SELECT * FROM ground_drops ORDER BY dropped_ms ASC")
        .toArray() as unknown as DropRow[]
    ).map(rowToDrop);

    this.sendJson(ws, {
      t: "welcome",
      room_id: meta.room_id,
      display_label: meta.display_label,
      is_private: meta.is_private,
      server_utc_ms: now,
      utc_offset_sec: HARBOR_UTC_OFFSET_SEC,
      weather_seed: HARBOR_WEATHER_SEED,
      resumed,
      self_state: selfState,
      peers,
      placed_furniture: placedFurniture,
      ground_drops: groundDrops,
    });

    if (resumed) {
      this.broadcastAuthenticated({ t: "peer_resumed", peer: selfState }, ws);
    } else {
      this.broadcastAuthenticated({ t: "peer_joined", peer: selfState }, ws);
    }

    this.scheduleReportToLobby(resumed ? { remove: [fpId] } : undefined);
  }

  private handleMove(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.actionBuckets,
      att.fp,
      ACTION_BUCKET_CAPACITY,
      ACTION_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "move",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const cx = typeof msg.cx === "number" ? msg.cx : att.cx;
    const cz = typeof msg.cz === "number" ? msg.cz : att.cz;
    const tx = typeof msg.tx === "number" ? msg.tx : cx;
    const tz = typeof msg.tz === "number" ? msg.tz : cz;

    if (!isValidGridPos(cx, cz) || !isValidGridPos(tx, tz)) {
      this.sendJson(ws, { t: "error", code: "invalid_coords" });
      return;
    }

    const waypoints: Array<[number, number]> = [];
    if (Array.isArray(msg.waypoints)) {
      const cap = Math.min(msg.waypoints.length, MAX_WAYPOINTS);
      for (let i = 0; i < cap; i++) {
        const wp = msg.waypoints[i];
        let wx: number | null = null;
        let wz: number | null = null;
        if (Array.isArray(wp) && wp.length >= 2 && typeof wp[0] === "number" && typeof wp[1] === "number") {
          wx = wp[0];
          wz = wp[1];
        } else if (wp && typeof wp === "object") {
          const rec = wp as Record<string, unknown>;
          if (typeof rec.x === "number" && typeof rec.z === "number") {
            wx = rec.x;
            wz = rec.z;
          }
        }
        if (wx === null || wz === null || !isValidGridPos(wx, wz)) {
          this.sendJson(ws, { t: "error", code: "invalid_waypoints" });
          return;
        }
        waypoints.push([roundCoord(wx), roundCoord(wz)]);
      }
    }

    const prevCx = att.cx;
    const prevCz = att.cz;
    att.cx = roundCoord(cx);
    att.cz = roundCoord(cz);
    att.tx = roundCoord(tx);
    att.tz = roundCoord(tz);
    att.act_ms = now;

    // Moving away from seat releases seat occupancy automatically
    if (
      att.st &&
      (Math.hypot(att.cx - prevCx, att.cz - prevCz) > 0.5 ||
        Math.hypot(att.tx - prevCx, att.tz - prevCz) > 0.5)
    ) {
      att.st = "";
    }

    serializeAttachmentChecked(ws, att);

    this.broadcastAuthenticated(
      {
        t: "peer_move",
        fp_id: att.fp,
        cx: att.cx,
        cz: att.cz,
        tx: att.tx,
        tz: att.tz,
        waypoints,
      },
      ws,
    );
  }

  private isSeatOccupiedByOther(seatUid: string, selfFp: string, now: number): boolean {
    for (const { att: otherAtt } of this.getAuthenticatedSockets()) {
      if (otherAtt.fp !== selfFp && otherAtt.st === seatUid) {
        return true;
      }
    }
    const graceRows = this.getValidGraceRows(now);
    for (const row of graceRows) {
      if (row.fp_id !== selfFp && row.seat_uid === seatUid) {
        return true;
      }
    }
    return false;
  }

  private handleState(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.actionBuckets,
      att.fp,
      ACTION_BUCKET_CAPACITY,
      ACTION_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "state",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    let nextSeat = att.st;
    if (msg.seat_uid !== undefined) {
      nextSeat = msg.seat_uid === null ? "" : sanitizeIdToken(msg.seat_uid, 48);
      if (nextSeat.length > 0 && nextSeat !== att.st) {
        if (this.isSeatOccupiedByOther(nextSeat, att.fp, now)) {
          this.sendJson(ws, {
            t: "error",
            code: "seat_occupied",
            seat_uid: nextSeat,
          });
          return;
        }
      }
    }

    const nextUmbrella =
      msg.umbrella_id !== undefined
        ? msg.umbrella_id === null
          ? ""
          : sanitizeIdToken(msg.umbrella_id, 32)
        : att.um;
    const nextHeldTool =
      msg.held_tool !== undefined
        ? msg.held_tool === null
          ? ""
          : sanitizeIdToken(msg.held_tool, 32)
        : att.tl_id;
    const reaction =
      msg.reaction !== undefined && msg.reaction !== null
        ? sanitizeIdToken(msg.reaction, 24)
        : "";

    let nextAh = att.ah;
    if (typeof msg.appearance_hash === "string") {
      if (msg.appearance_hash === "" || SHA256_HEX_RE.test(msg.appearance_hash)) {
        nextAh = msg.appearance_hash;
      }
    }

    att.st = nextSeat;
    att.um = nextUmbrella;
    att.tl_id = nextHeldTool;
    att.ah = nextAh;
    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const statePayload = {
      t: "peer_state",
      fp_id: att.fp,
      seat_uid: att.st,
      umbrella_id: att.um,
      held_tool: att.tl_id,
      reaction,
      appearance_hash: att.ah,
    };

    this.sendJson(ws, {
      t: "state_ack",
      seat_uid: att.st,
      umbrella_id: att.um,
      held_tool: att.tl_id,
      reaction,
      appearance_hash: att.ah,
    });
    this.broadcastAuthenticated(statePayload, ws);
  }

  private handleFish(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.actionBuckets,
      att.fp,
      ACTION_BUCKET_CAPACITY,
      ACTION_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "fish",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const phase = typeof msg.phase === "string" ? msg.phase : "";
    if (!FISH_PHASES.has(phase)) {
      this.sendJson(ws, { t: "error", code: "invalid_fish_phase" });
      return;
    }

    const wx = typeof msg.wx === "number" ? msg.wx : att.cx;
    const wz = typeof msg.wz === "number" ? msg.wz : att.cz;
    if (!isValidFishCastPos(wx, wz)) {
      this.sendJson(ws, { t: "error", code: "invalid_coords" });
      return;
    }

    const fishId = sanitizeIdToken(msg.fish_id, 48);
    const rawSize = typeof msg.size_cm === "number" && Number.isFinite(msg.size_cm) ? msg.size_cm : 0;
    const sizeCm = Math.max(0, Math.min(5000, roundCoord(rawSize)));

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.broadcastAuthenticated(
      {
        t: "peer_fish",
        fp_id: att.fp,
        phase,
        wx: roundCoord(wx),
        wz: roundCoord(wz),
        fish_id: fishId,
        size_cm: sizeCm,
      },
      ws,
    );
  }

  private handleSay(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.sayBuckets,
      att.fp,
      SAY_BUCKET_CAPACITY,
      SAY_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "say",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    if (typeof msg.text !== "string") {
      this.sendJson(ws, { t: "error", code: "invalid_message" });
      return;
    }

    // Strip newlines & ASCII control characters cleanly
    const cleaned = msg.text
      .replace(/[\r\n\t]+/g, " ")
      .replace(/[\x00-\x1f\x7f]/g, "")
      .trim();

    if (cleaned.length === 0) {
      this.sendJson(ws, { t: "error", code: "empty_message" });
      return;
    }
    if (cleaned.length > MAX_SAY_LENGTH) {
      this.sendJson(ws, {
        t: "error",
        code: "message_too_long",
        max_len: MAX_SAY_LENGTH,
      });
      return;
    }

    const targetFp =
      typeof msg.target_fp === "string" && FP_ID_RE.test(msg.target_fp) ? msg.target_fp : "";
    const gen =
      typeof msg.gen === "number" && Number.isInteger(msg.gen) && msg.gen >= 0 ? msg.gen : 0;

    this.msgSeq += 1;
    const msgId = `m_${now}_${this.msgSeq}`;

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const chatFrame = JSON.stringify({
      t: "chat",
      msg_id: msgId,
      from_fp: att.fp,
      from_name: att.nm,
      text: cleaned,
      target_fp: targetFp,
      gen,
      cx: att.cx,
      cz: att.cz,
      ts_ms: now,
    });

    // Strictly zero text/msg_id/target_fp leaked to out-of-earshot recipients!
    const murmurFrame = JSON.stringify({
      t: "murmur",
      from_fp: att.fp,
      cx: att.cx,
      cz: att.cz,
      ts_ms: now,
    });

    for (const { ws: peerWs, att: peerAtt } of this.getAuthenticatedSockets()) {
      const dx = peerAtt.cx - att.cx;
      const dz = peerAtt.cz - att.cz;
      const inEarshot = peerWs === ws || dx * dx + dz * dz <= EARSHOT_RADIUS_SQ;
      try {
        peerWs.send(inEarshot ? chatFrame : murmurFrame);
      } catch {
        // Ignore broken sockets
      }
    }
  }

  private handleFurnPlace(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.worldBuckets,
      att.fp,
      WORLD_BUCKET_CAPACITY,
      WORLD_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "furn_place",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const itemId = sanitizeIdToken(msg.item_id, 64);
    if (itemId.length === 0) {
      this.sendJson(ws, { t: "error", code: "invalid_item_id" });
      return;
    }

    const bpHash = typeof msg.bp_hash === "string" ? msg.bp_hash.trim() : "";
    if (bpHash !== "" && !SHA256_HEX_RE.test(bpHash)) {
      this.sendJson(ws, { t: "error", code: "invalid_bp_hash" });
      return;
    }

    const variant = sanitizeIdToken(msg.variant, 32);
    const fpW = msg.fp_w === undefined ? 1 : Number(msg.fp_w);
    const fpD = msg.fp_d === undefined ? 1 : Number(msg.fp_d);
    const gx = Number(msg.gx);
    const gz = Number(msg.gz);
    const rot = msg.rot === undefined ? 0 : Number(msg.rot);

    if (!Number.isInteger(rot) || rot < 0 || rot > 3) {
      this.sendJson(ws, { t: "error", code: "invalid_rotation" });
      return;
    }

    // Check per-player furniture cap (<= 2)
    const countRows = this.ctx.storage.sql
      .exec("SELECT COUNT(*) AS cnt FROM placed_furniture WHERE owner_fp = ?", att.fp)
      .toArray() as unknown as Array<{ cnt: number }>;
    const ownedCount = Number(countRows[0]?.cnt ?? 0);
    if (ownedCount >= MAX_FURN_PER_PLAYER) {
      this.sendJson(ws, {
        t: "error",
        code: "furn_limit_reached",
        max: MAX_FURN_PER_PLAYER,
      });
      return;
    }

    // Check Harbor bounds & no-place zones (piers, concourse, main plaza roads)
    const bounds = checkFurniturePlacementBounds(gx, gz, fpW, fpD, rot);
    if (!bounds.ok) {
      this.sendJson(ws, {
        t: "error",
        code: bounds.code,
        ...(bounds.zone ? { zone: bounds.zone } : {}),
      });
      return;
    }

    // Check tile collision against all existing placed furniture
    const wantedTileKeys = new Set(bounds.tiles.map((t) => `${t.gx},${t.gz}`));
    const existingRows = this.ctx.storage.sql
      .exec("SELECT gx, gz, fp_w, fp_d, rot FROM placed_furniture")
      .toArray() as unknown as Array<{
      gx: number;
      gz: number;
      fp_w: number;
      fp_d: number;
      rot: number;
    }>;

    for (const row of existingRows) {
      const occTiles = getFootprintTiles(
        Number(row.gx),
        Number(row.gz),
        Number(row.fp_w),
        Number(row.fp_d),
        Number(row.rot),
      );
      for (const tile of occTiles) {
        if (wantedTileKeys.has(`${tile.gx},${tile.gz}`)) {
          this.sendJson(ws, { t: "error", code: "tile_occupied", gx: tile.gx, gz: tile.gz });
          return;
        }
      }
    }

    const uid = `f_${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
    this.ctx.storage.sql.exec(
      `INSERT INTO placed_furniture
        (uid, owner_fp, owner_name, item_id, bp_hash, variant, fp_w, fp_d, gx, gz, rot, placed_ms)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      uid,
      att.fp,
      att.nm,
      itemId,
      bpHash,
      variant,
      fpW,
      fpD,
      gx,
      gz,
      rot,
      now,
    );

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const furn: PlacedFurniture = {
      uid,
      owner_fp: att.fp,
      owner_name: att.nm,
      item_id: itemId,
      bp_hash: bpHash,
      variant,
      fp_w: fpW,
      fp_d: fpD,
      gx,
      gz,
      rot,
      placed_ms: now,
    };

    this.broadcastAuthenticated({ t: "furn_placed", furn });
  }

  private handleFurnStow(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.worldBuckets,
      att.fp,
      WORLD_BUCKET_CAPACITY,
      WORLD_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "furn_stow",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const uid = sanitizeIdToken(msg.uid, 64);
    if (!uid) {
      this.sendJson(ws, { t: "error", code: "invalid_uid" });
      return;
    }

    const rows = this.ctx.storage.sql
      .exec("SELECT uid, owner_fp FROM placed_furniture WHERE uid = ?", uid)
      .toArray() as unknown as Array<{ uid: string; owner_fp: string }>;
    const row = rows[0];
    if (!row) {
      this.sendJson(ws, { t: "error", code: "furn_not_found", uid });
      return;
    }
    if (row.owner_fp !== att.fp) {
      this.sendJson(ws, { t: "error", code: "not_owner", uid });
      return;
    }

    this.ctx.storage.sql.exec("DELETE FROM placed_furniture WHERE uid = ?", uid);
    this.clearSeatsOnFurniture([uid]);

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.broadcastAuthenticated({ t: "furn_stowed", uid, owner_fp: att.fp });
  }

  private handleItemDrop(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.worldBuckets,
      att.fp,
      WORLD_BUCKET_CAPACITY,
      WORLD_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "item_drop",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const rawItem = msg.item;
    if (!rawItem || typeof rawItem !== "object" || Array.isArray(rawItem)) {
      this.sendJson(ws, { t: "error", code: "invalid_item" });
      return;
    }
    const item = rawItem as DropItemPayload;
    if (typeof item.id !== "string" || isBannedDropItem(item)) {
      this.sendJson(ws, {
        t: "error",
        code: "banned_drop_item",
        item_id: typeof item.id === "string" ? item.id : "",
      });
      return;
    }

    const gx = typeof msg.gx === "number" ? msg.gx : att.cx;
    const gz = typeof msg.gz === "number" ? msg.gz : att.cz;
    if (!isValidGridPos(gx, gz)) {
      this.sendJson(ws, { t: "error", code: "invalid_coords" });
      return;
    }

    let itemJson: string;
    try {
      itemJson = JSON.stringify(item);
    } catch {
      this.sendJson(ws, { t: "error", code: "invalid_item" });
      return;
    }
    if (new TextEncoder().encode(itemJson).byteLength > MAX_ITEM_JSON_BYTES) {
      this.sendJson(ws, { t: "error", code: "item_too_large", max_bytes: MAX_ITEM_JSON_BYTES });
      return;
    }

    const countRows = this.ctx.storage.sql
      .exec("SELECT COUNT(*) AS cnt FROM ground_drops WHERE owner_fp = ?", att.fp)
      .toArray() as unknown as Array<{ cnt: number }>;
    const activeDrops = Number(countRows[0]?.cnt ?? 0);
    if (activeDrops >= MAX_DROPS_PER_PLAYER) {
      this.sendJson(ws, {
        t: "error",
        code: "drop_limit_reached",
        max: MAX_DROPS_PER_PLAYER,
      });
      return;
    }

    const clientDropId = sanitizeIdToken(msg.client_drop_id, 64);
    const dropUid = `d_${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
    const rGx = roundCoord(gx);
    const rGz = roundCoord(gz);

    this.ctx.storage.sql.exec(
      `INSERT INTO ground_drops
        (drop_uid, client_drop_id, owner_fp, owner_name, owner_home, item_json, gx, gz, dropped_ms)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      dropUid,
      clientDropId,
      att.fp,
      att.nm,
      att.hm,
      itemJson,
      rGx,
      rGz,
      now,
    );

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const drop: GroundDrop = {
      drop_uid: dropUid,
      client_drop_id: clientDropId,
      owner_fp: att.fp,
      owner_name: att.nm,
      owner_home: att.hm,
      item: JSON.parse(itemJson) as DropItemPayload,
      gx: rGx,
      gz: rGz,
      dropped_ms: now,
    };

    this.broadcastAuthenticated({ t: "drop_spawned", drop });
  }

  private handleItemClaim(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
    const now = this.nowFn();
    const limit = consumeBucket(
      this.worldBuckets,
      att.fp,
      WORLD_BUCKET_CAPACITY,
      WORLD_BUCKET_REFILL_PER_SEC,
      now,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "item_claim",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const dropUid = sanitizeIdToken(msg.drop_uid, 64);
    if (!dropUid) {
      this.sendJson(ws, { t: "error", code: "invalid_drop_uid" });
      return;
    }

    // Atomic single-statement delete-and-return inside single-threaded DO SQLite!
    const deleted = this.ctx.storage.sql
      .exec("DELETE FROM ground_drops WHERE drop_uid = ? RETURNING *", dropUid)
      .toArray() as unknown as DropRow[];

    const row = deleted[0];
    if (!row) {
      this.sendJson(ws, { t: "error", code: "already_claimed", drop_uid: dropUid });
      return;
    }

    const origItem = JSON.parse(row.item_json) as DropItemPayload;
    const reclaimed = row.owner_fp === att.fp;
    let grantedItem: DropItemPayload;

    if (reclaimed) {
      grantedItem = origItem;
    } else {
      const origMeta =
        origItem.meta && typeof origItem.meta === "object" && !Array.isArray(origItem.meta)
          ? origItem.meta
          : {};
      grantedItem = {
        ...origItem,
        meta: {
          ...origMeta,
          harbor_gift: true,
          gift_from_fp: row.owner_fp,
          gift_from_name: row.owner_name,
          gift_from_home: row.owner_home,
          sell_price_override: 0,
        },
      };
    }

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.broadcastAuthenticated({
      t: "drop_claimed",
      drop_uid: row.drop_uid,
      client_drop_id: row.client_drop_id,
      owner_fp: row.owner_fp,
      claimer_fp: att.fp,
      reclaimed,
      granted_item: grantedItem,
    });
  }

  private handleBye(ws: WebSocket, att: WsAttachment): void {
    const fpId = att.fp;
    this.closedSockets.add(ws);

    // Clear attachment fp before closing so webSocketClose does NOT create a grace session
    att.fp = "";
    serializeAttachmentChecked(ws, att);

    this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id = ?", fpId);
    const purged = this.purgeOwnerAssets(fpId);

    this.sendJson(ws, {
      t: "bye_ack",
      returned_drop_ids: purged.returnedDropIds,
      removed_furn_uids: purged.removedFurnUids,
      removed_drop_uids: purged.removedDropUids,
    });

    try {
      ws.close(1000, "bye");
    } catch {
      // Ignore close error
    }

    this.broadcastAuthenticated(
      {
        t: "peer_left",
        fp_id: fpId,
        removed_furn_uids: purged.removedFurnUids,
        removed_drop_uids: purged.removedDropUids,
      },
      ws,
    );

    this.scheduleReportToLobby({ remove: [fpId] });
  }

  private async handleUnexpectedDisconnect(ws: WebSocket): Promise<void> {
    if (this.closedSockets.has(ws)) {
      return;
    }
    this.closedSockets.add(ws);

    const att = this.readAttachment(ws);
    if (!att || !att.fp) {
      return;
    }

    const fpId = att.fp;
    att.fp = "";
    try {
      serializeAttachmentChecked(ws, att);
    } catch {
      // Ignore if socket already finalized
    }

    // If another active socket already took over this fp_id, skip grace
    for (const { ws: otherWs, att: otherAtt } of this.getAuthenticatedSockets()) {
      if (otherWs !== ws && otherAtt.fp === fpId) {
        return;
      }
    }

    const now = this.nowFn();
    const graceUntil = now + this.getGraceTtlMs();

    this.ctx.storage.sql.exec(
      `INSERT INTO grace_sessions
        (fp_id, name, home, title, is_lake, appearance_hash, profile_json, cx, cz, seat_uid, umbrella_id, held_tool, grace_until_ms)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(fp_id) DO UPDATE SET
         name = excluded.name,
         home = excluded.home,
         title = excluded.title,
         is_lake = excluded.is_lake,
         appearance_hash = excluded.appearance_hash,
         profile_json = excluded.profile_json,
         cx = excluded.cx,
         cz = excluded.cz,
         seat_uid = excluded.seat_uid,
         umbrella_id = excluded.umbrella_id,
         held_tool = excluded.held_tool,
         grace_until_ms = excluded.grace_until_ms`,
      fpId,
      att.nm,
      att.hm,
      att.tl,
      att.lk ? 1 : 0,
      att.ah,
      JSON.stringify(att.pf),
      att.cx,
      att.cz,
      att.st,
      att.um,
      att.tl_id,
      graceUntil,
    );

    await this.syncNextGraceAlarm();

    this.broadcastAuthenticated(
      {
        t: "peer_grace",
        fp_id: fpId,
        grace_until_ms: graceUntil,
      },
      ws,
    );

    this.scheduleReportToLobby({
      upsert: [{ fp_id: fpId, grace_until_ms: graceUntil }],
    });
  }

  async webSocketClose(ws: WebSocket, _code: number, _reason: string, _wasClean: boolean): Promise<void> {
    await this.handleUnexpectedDisconnect(ws);
  }

  async webSocketError(ws: WebSocket, _error: unknown): Promise<void> {
    await this.handleUnexpectedDisconnect(ws);
  }

  async alarm(): Promise<void> {
    const now = this.nowFn();
    const expiredRows = this.ctx.storage.sql
      .exec("SELECT fp_id FROM grace_sessions WHERE grace_until_ms <= ?", now)
      .toArray() as unknown as Array<{ fp_id: string }>;

    const expiredFpIds: string[] = [];

    for (const row of expiredRows) {
      const fpId = row.fp_id;
      this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id = ?", fpId);

      // Guard: if player already reconnected via another socket, don't purge their assets!
      const isReconnected = this.getAuthenticatedSockets().some((s) => s.att.fp === fpId);
      if (isReconnected) {
        continue;
      }

      expiredFpIds.push(fpId);
      const purged = this.purgeOwnerAssets(fpId);
      this.broadcastAuthenticated({
        t: "peer_left",
        fp_id: fpId,
        removed_furn_uids: purged.removedFurnUids,
        removed_drop_uids: purged.removedDropUids,
      });
    }

    await this.syncNextGraceAlarm();

    if (expiredFpIds.length > 0) {
      await this.reportToLobby({ remove: expiredFpIds }).catch(() => {});
    }
  }
}
