import { HomeRoom } from "./home_room";
import { canEnter, homePosition, homeSeat, record, type Frame, type HomeView } from "./home_snapshot";
import { AUTH_CLOCK_SKEW_MS, verifyAuthHandshake } from "./crypto";
import {
  CAFE_DOOR_OUTDOOR_POS,
  CAFE_EARSHOT_RADIUS_SQ,
  DEFAULT_CAFE_SPAWN,
  DEFAULT_HARBOR_SPAWN,
  EARSHOT_RADIUS_SQ,
  MAX_DROP_INTERACT_DIST_TILES,
  STAGE_SEAT_UID_RE,
  checkDropTileAllowed,
  checkFurniturePlacementBounds,
  getFootprintTiles,
  isValidFishCastPos,
  isValidSeatForZone,
  isValidZonePos,
  isWithinDropInteractDistance,
  roundHarborCoord,
  sanitizeDropItemPayload,
  sanitizeDropMeta,
} from "./harbor_map_bounds";
import {
  AUTH_HANDSHAKE_TIMEOUT_MS,
  type CompactProfileMap,
  DEFAULT_ACTIVE_WINDOW_MS,
  DEFAULT_GRACE_TTL_MS,
  DEFAULT_LOBBY_ACTIVE_THROTTLE_MS,
  DEFAULT_LOBBY_HEARTBEAT_MS,
  DEFAULT_MAX_CONNS_PER_IP,
  DEFAULT_PHOTO_CUE_COOLDOWN_MS,
  type DropItemPayload,
  type Env,
  FP_ID_RE,
  type GroundDrop,
  HOME_CAP,
  HARBOR_UTC_OFFSET_SEC,
  HARBOR_WEATHER_SEED,
  type HarborZone,
  type LobbyReportBody,
  MAX_ATTACHMENT_BYTES,
  MAX_BLOB_BYTES,
  MAX_DROPS_PER_PLAYER,
  MAX_FURN_PER_PLAYER,
  MAX_HARBOR_HARD_CAP,
  MAX_ITEM_JSON_BYTES,
  MAX_ROOM_GROUND_DROPS,
  MAX_SAY_LENGTH,
  MAX_TABLES_PER_HOST,
  MAX_TABLES_PER_ROOM,
  MAX_TABLE_BUNDLE_HASHES,
  MAX_TABLE_SPECTATORS,
  MIN_HARBOR_HARD_CAP,
  PHOTO_COUNTDOWN_LEAD_MS,
  PING_REQUEST_FRAME,
  PONG_RESPONSE_FRAME,
  type ParsedRoomMeta,
  type PeerWireState,
  type PlacedFurniture,
  SHA256_HEX_RE,
  type TabletopPublicSummary,
  type TabletopSourceKind,
  type WsAttachment,
  attachmentToPeerWire,
  defaultSoftCapForHardCap,
  extractClientIp,
  jsonResponse,
  normalizeHarborZone,
  normalizeTabletopPlayMode,
  normalizeTabletopSourceKind,
  parseRoomId,
  resolveHarborCaps,
  safeDecodeURIComponent,
} from "./protocol";
import {
  MAX_INSTANCES,
  type TabletopActionInput,
  type TabletopSessionState,
  type TabletopWorldEvent,
  applyTabletopAction,
  applyTabletopWorldEvent,
  buildPublicSummary,
  buildViewFor,
  computeHarborWorldSnapshot,
  createTabletopSession,
  isWhitelistedWorldEvent,
  restoreTabletopCardZones,
  startTabletopSession,
  validateRemixAgainstParent,
  validateTabletopBoxManifest,
} from "./tabletop_engine";

const LOBBY_SINGLETON_NAME = "global-lobby";
const MAX_WS_FRAME_BYTES = 32_768;
const MAX_WAYPOINTS = 32;

const SAY_BUCKET_CAPACITY = 4;
const SAY_BUCKET_REFILL_PER_SEC = 0.5; // 1 msg / 2.0s

const ACTION_BUCKET_CAPACITY = 8;
const ACTION_BUCKET_REFILL_PER_SEC = 8; // <= 8 events/sec

const WORLD_BUCKET_CAPACITY = 6;
const WORLD_BUCKET_REFILL_PER_SEC = 2;

const DEFAULT_HELLO_IP_BUCKET_CAPACITY = 12;
const LOCAL_MULTI_HELLO_IP_BUCKET_CAPACITY = 256;

const DEFAULT_HELLO_FP_BUCKET_CAPACITY = 6;
const DEFAULT_HELLO_FP_REFILL_PER_SEC = 6 / 60; // 6 handshakes / minute per fp_id

const DEFAULT_MAX_USED_NONCES = 4096;
const NONCE_EXPIRY_SAFETY_MARGIN_MS = 10_000;
const MAX_HELLO_BUCKET_ENTRIES = 4096;

const ROOM_FULL_REPORT_THROTTLE_MS = 10_000;

const FISH_PHASES = new Set(["cast", "hook", "catch", "cancel"]);
const PHOTO_CUE_ID_RE = /^[A-Za-z0-9][A-Za-z0-9_.:-]{0,31}$/;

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
  zone: string;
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
  tracked: number;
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

interface HarborTableRow {
  table_id: string;
  host_fp: string;
  zone: string;
  source_kind: string;
  furn_uid: string;
  box_version_hash: string;
  manifest_hash: string;
  bundle_hashes_json: string;
  game_id: string;
  play_mode: string;
  license: string;
  status: string;
  state_json: string;
  updated_ms: number;
}

const TABLE_INVITE_TTL_MS = 120_000;
const TABLE_SAFE_ID_RE = /^[A-Za-z0-9_.:-]{1,64}$/;

export interface RoomDOOptions {
  nowFn?: () => number;
  createWebSocketPair?: () => [WebSocket, WebSocket];
  createUpgradeResponse?: (client: WebSocket) => Response;
  verifyAuthFn?: typeof verifyAuthHandshake;
  lobbyHeartbeatIntervalMs?: number;
  lobbyActiveThrottleMs?: number;
  helloIpBucketCapacity?: number;
  helloFpBucketCapacity?: number;
  maxUsedNonces?: number;
  hardCap?: number;
  softCap?: number;
  photoCueCooldownMs?: number;
}

function roundCoord(v: number): number {
  return roundHarborCoord(v);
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
  maxEntries?: number,
): { allowed: true } | { allowed: false; retryAfterMs: number } {
  let bucket = map.get(key);
  if (!bucket) {
    if (maxEntries !== undefined && map.size >= maxEntries) {
      const oldestKey = map.keys().next().value;
      if (oldestKey !== undefined) {
        map.delete(oldestKey);
      }
    }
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

function buildWhitelistedDropItem(parsed: Partial<DropItemPayload>, meta?: Record<string, unknown>): DropItemPayload {
  const base: DropItemPayload = {
    id: typeof parsed.id === "string" ? parsed.id : "unknown",
    qty: typeof parsed.qty === "number" && Number.isInteger(parsed.qty) && parsed.qty >= 1 ? parsed.qty : 1,
    ...(typeof parsed.name === "string" && parsed.name.length > 0 ? { name: parsed.name } : {}),
    ...(typeof parsed.category === "string" && parsed.category.length > 0 ? { category: parsed.category } : {}),
    ...(typeof parsed.bp_hash === "string" && parsed.bp_hash.length > 0 ? { bp_hash: parsed.bp_hash } : {}),
    ...(typeof parsed.variant === "string" && parsed.variant.length > 0 ? { variant: parsed.variant } : {}),
  };
  if (meta && Object.keys(meta).length > 0) {
    base.meta = meta;
  }
  return base;
}

function arraysEqual(a: string[], b: unknown): boolean {
  return Array.isArray(b) && a.length === b.length && a.every((v, i) => v === b[i]);
}

function rowToDrop(row: DropRow): GroundDrop {
  let parsed: Partial<DropItemPayload>;
  try {
    parsed = JSON.parse(row.item_json) as Partial<DropItemPayload>;
  } catch {
    parsed = { id: "unknown", qty: 1 };
  }
  const cleanMeta = parsed.meta ? sanitizeDropMeta(parsed.meta) : undefined;
  return {
    drop_uid: row.drop_uid,
    client_drop_id: row.client_drop_id,
    owner_fp: row.owner_fp,
    owner_name: row.owner_name,
    owner_home: row.owner_home,
    item: buildWhitelistedDropItem(parsed, cleanMeta),
    gx: Number(row.gx),
    gz: Number(row.gz),
    dropped_ms: Number(row.dropped_ms),
  };
}

function graceRowToPeer(row: GraceSessionRow, home: HomeRoom | null): PeerWireState {
  let profile: CompactProfileMap = {};
  try {
    const parsed = JSON.parse(row.profile_json);
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      profile = parsed as CompactProfileMap;
    }
  } catch {
    profile = {};
  }
  const zone: HarborZone = normalizeHarborZone(row.zone) ?? "outdoors";
  const fallback = zone === "cafe" ? DEFAULT_CAFE_SPAWN : DEFAULT_HARBOR_SPAWN;
  const rawCx = Number(row.cx);
  const rawCz = Number(row.cz);
  const posOk = home ? homePosition(home.data.view, zone, rawCx, rawCz) : isValidZonePos(zone, rawCx, rawCz);
  const cx = posOk ? roundCoord(rawCx) : fallback.cx;
  const cz = posOk ? roundCoord(rawCz) : fallback.cz;
  const rawSeat = sanitizeIdToken(row.seat_uid, 48);
  const seatUid = (home ? homeSeat(zone, rawSeat) : isValidSeatForZone(zone, rawSeat)) ? rawSeat : "";
  return {
    fp_id: row.fp_id,
    name: row.name,
    home: row.home,
    title: row.title,
    is_lake: Boolean(row.is_lake),
    appearance_hash: row.appearance_hash,
    profile,
    zone,
    cx,
    cz,
    tx: cx,
    tz: cz,
    seat_uid: seatUid,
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
    seatUid === `hb:${furnUid}` ||
    seatUid.startsWith(`hb:${furnUid}:`) ||
    seatUid.startsWith(`${furnUid}:`)
  );
}

export class RoomDO implements DurableObject {
  private readonly ctx: DurableObjectState;
  private readonly env: Env;
  private readonly nowFn: () => number;
  private readonly createWebSocketPair: () => [WebSocket, WebSocket];
  private readonly createUpgradeResponse: (client: WebSocket) => Response;
  private readonly verifyAuthFn: typeof verifyAuthHandshake;
  private readonly lobbyHeartbeatIntervalMs: number;
  private readonly lobbyActiveThrottleMs: number;
  private readonly helloIpBucketCapacityOverride?: number;
  private readonly helloFpBucketCapacity: number;
  private readonly maxUsedNonces: number;
  private readonly hardCap: number;
  private readonly softCap: number;
  private readonly photoCueCooldownMs: number;

  // Pure in-memory state (zero SQLite write cost, rebuilt cleanly after hibernation)
  private home: HomeRoom | null = null;
  private snapshotRevision = 0;
  private readonly npcBucket = new Map<string, TokenBucket>();
  private cachedRoomMeta: ParsedRoomMeta | null = null;
  private lastPhotoCueMs = 0;
  private activeTableCount = 0;
  private readonly pendingTableOpens = new Set<string>();
  private readonly sayBuckets = new Map<string, TokenBucket>();
  private readonly actionBuckets = new Map<string, TokenBucket>();
  private readonly worldBuckets = new Map<string, TokenBucket>();
  private readonly helloIpBuckets = new Map<string, TokenBucket>();
  private readonly helloFpBuckets = new Map<string, TokenBucket>();
  private readonly closedSockets = new WeakSet<WebSocket>();
  private readonly pendingAuthSockets = new WeakSet<WebSocket>();
  private readonly unauthStrikes = new WeakMap<WebSocket, number>();
  private msgSeq = 0;

  // Coalesced serialized LobbyDO reporter (eliminates out-of-order upsert/remove races)
  private lobbyReportChain: Promise<void> = Promise.resolve();
  private pendingReportDirty = false;
  private readonly pendingGraceUpserts = new Map<string, number>();
  private readonly pendingGraceRemovals = new Set<string>();
  private reportFlushScheduled = false;
  private lastLobbyReportMs = 0;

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
    this.verifyAuthFn = options?.verifyAuthFn ?? verifyAuthHandshake;
    this.lobbyHeartbeatIntervalMs =
      options?.lobbyHeartbeatIntervalMs ?? DEFAULT_LOBBY_HEARTBEAT_MS;
    this.lobbyActiveThrottleMs =
      options?.lobbyActiveThrottleMs ?? DEFAULT_LOBBY_ACTIVE_THROTTLE_MS;
    this.helloIpBucketCapacityOverride = options?.helloIpBucketCapacity;
    this.helloFpBucketCapacity =
      options?.helloFpBucketCapacity ?? DEFAULT_HELLO_FP_BUCKET_CAPACITY;
    this.maxUsedNonces = options?.maxUsedNonces ?? DEFAULT_MAX_USED_NONCES;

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

    this.photoCueCooldownMs =
      typeof options?.photoCueCooldownMs === "number" && Number.isFinite(options.photoCueCooldownMs)
        ? Math.max(0, Math.trunc(options.photoCueCooldownMs))
        : DEFAULT_PHOTO_CUE_COOLDOWN_MS;

    this.initSchema();
    this.home = HomeRoom.load(this.ctx.storage);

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
        zone TEXT NOT NULL DEFAULT 'outdoors',
        cx REAL NOT NULL,
        cz REAL NOT NULL,
        seat_uid TEXT NOT NULL DEFAULT '',
        umbrella_id TEXT NOT NULL DEFAULT '',
        held_tool TEXT NOT NULL DEFAULT '',
        grace_until_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_grace_sessions_until ON grace_sessions(grace_until_ms);
      CREATE TABLE IF NOT EXISTS used_nonces (
        nonce TEXT PRIMARY KEY,
        expires_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_used_nonces_exp ON used_nonces(expires_ms);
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
      CREATE TABLE IF NOT EXISTS gift_receipts (
        fp TEXT NOT NULL, drop_uid TEXT NOT NULL, payload TEXT NOT NULL,
        PRIMARY KEY (fp, drop_uid)
      );
      CREATE TABLE IF NOT EXISTS home_gift_rules (
        drop_uid TEXT PRIMARY KEY, manifest TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS home_table_rules (
        view_hash TEXT PRIMARY KEY, manifest TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS harbor_tables (
        table_id TEXT PRIMARY KEY,
        host_fp TEXT NOT NULL,
        zone TEXT NOT NULL DEFAULT 'outdoors',
        source_kind TEXT NOT NULL DEFAULT 'pocket',
        furn_uid TEXT NOT NULL DEFAULT '',
        box_version_hash TEXT NOT NULL,
        manifest_hash TEXT NOT NULL,
        bundle_hashes_json TEXT NOT NULL DEFAULT '{}',
        game_id TEXT NOT NULL,
        play_mode TEXT NOT NULL DEFAULT 'rules',
        license TEXT NOT NULL DEFAULT 'play_only',
        status TEXT NOT NULL DEFAULT 'lobby',
        state_json TEXT NOT NULL,
        updated_ms INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_harbor_tables_zone ON harbor_tables(zone);
      CREATE INDEX IF NOT EXISTS idx_harbor_tables_host ON harbor_tables(host_fp);
      CREATE TABLE IF NOT EXISTS harbor_table_invites (
        table_id TEXT NOT NULL,
        target_fp TEXT NOT NULL,
        from_fp TEXT NOT NULL,
        created_ms INTEGER NOT NULL,
        expires_ms INTEGER NOT NULL,
        PRIMARY KEY (table_id, target_fp)
      );
      CREATE INDEX IF NOT EXISTS idx_harbor_table_invites_exp ON harbor_table_invites(expires_ms);
    `);

    // Safe idempotent schema migration for pre-Phase-5 local DO SQLite databases
    const graceCols = this.ctx.storage.sql
      .exec("SELECT name FROM pragma_table_info('grace_sessions')")
      .toArray() as unknown as Array<{ name: string }>;
    if (!graceCols.some((c) => c.name === "zone")) {
      this.ctx.storage.sql.exec(
        "ALTER TABLE grace_sessions ADD COLUMN zone TEXT NOT NULL DEFAULT 'outdoors'",
      );
    }

    const dropCols = this.ctx.storage.sql.exec("SELECT name FROM pragma_table_info('ground_drops')").toArray();
    if (!dropCols.some((col) => col.name === "tracked")) {
      this.ctx.storage.sql.exec("ALTER TABLE ground_drops ADD COLUMN tracked INTEGER NOT NULL DEFAULT 0");
    }
    const tableCntRows = this.ctx.storage.sql
      .exec("SELECT COUNT(*) AS cnt FROM harbor_tables")
      .toArray() as unknown as Array<{ cnt: number }>;
    this.activeTableCount = Number(tableCntRows[0]?.cnt ?? 0);
  }

  private getGraceTtlMs(): number {
    return parseEnvInt(this.env.GRACE_TTL_MS, DEFAULT_GRACE_TTL_MS, 50, 120_000);
  }

  private getActiveWindowMs(): number {
    return parseEnvInt(this.env.ACTIVE_WINDOW_MS, DEFAULT_ACTIVE_WINDOW_MS, 1000, 3_600_000);
  }

  private getMaxConnsPerIp(): number {
    return parseEnvInt(
      this.env.MAX_CONNS_PER_IP,
      DEFAULT_MAX_CONNS_PER_IP,
      1,
      MAX_HARBOR_HARD_CAP,
    );
  }

  private getRawSocketFloodLimit(): number {
    const cap = this.home ? HOME_CAP : this.hardCap;
    return cap + Math.max(8, Math.ceil(cap * 0.25));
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
      const raw = ws.deserializeAttachment() as Partial<WsAttachment> | null | undefined;
      if (raw && typeof raw === "object" && typeof raw.ip === "string") {
        const zn = normalizeHarborZone(raw.zn) ?? "outdoors";
        if (raw.zn !== zn) {
          raw.zn = zn;
        }
        return raw as WsAttachment;
      }
      return null;
    } catch {
      return null;
    }
  }

  private sendJson(ws: WebSocket, payload: unknown): boolean {
    try {
      ws.send(JSON.stringify(payload));
      return true;
    } catch {
      // Socket already closing/closed
      return false;
    }
  }

  private getOpenWebSockets(): WebSocket[] {
    return this.ctx.getWebSockets().filter((sock) => !this.closedSockets.has(sock));
  }

  private broadcastAuthenticated(payload: unknown, excludeWs?: WebSocket): void {
    const encoded = JSON.stringify(payload);
    for (const sock of this.getOpenWebSockets()) {
      if (sock === excludeWs) {
        continue;
      }
      const att = this.readAttachment(sock);
      if (!att || !att.fp || att.recovery) {
        continue;
      }
      try {
        sock.send(encoded);
      } catch {
        // Ignore broken sockets; close handler cleans up
      }
    }
  }

  private broadcastToZone(zone: HarborZone, payload: unknown, excludeWs?: WebSocket): void {
    const encoded = JSON.stringify(payload);
    for (const sock of this.getOpenWebSockets()) {
      if (sock === excludeWs) {
        continue;
      }
      const att = this.readAttachment(sock);
      if (!att || !att.fp || att.recovery) {
        continue;
      }
      if ((normalizeHarborZone(att.zn) ?? "outdoors") !== zone) {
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
    for (const sock of this.getOpenWebSockets()) {
      const att = this.readAttachment(sock);
      if (att && att.fp && !att.recovery) {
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

  private getHelloIpBucketCapacity(clientIp: string): number {
    if (this.helloIpBucketCapacityOverride !== undefined) {
      return this.helloIpBucketCapacityOverride;
    }
    const scaledPublicCap = Math.max(
      DEFAULT_HELLO_IP_BUCKET_CAPACITY,
      this.getMaxConnsPerIp() * 3,
    );
    if (isLoopbackIp(clientIp) && this.isLocalMultiClientEnabled()) {
      return Math.max(LOCAL_MULTI_HELLO_IP_BUCKET_CAPACITY, scaledPublicCap);
    }
    return scaledPublicCap;
  }

  private async rejectAndCloseUnauth(
    ws: WebSocket,
    closeCode: number,
    closeReason: string,
    errorPayload?: Record<string, unknown>,
  ): Promise<void> {
    if (errorPayload) {
      this.sendJson(ws, errorPayload);
    }
    this.closedSockets.add(ws);
    try {
      ws.close(closeCode, closeReason);
    } catch {
      // Ignore close error
    }
    await this.syncNextAlarm();
  }

  private clearRateBucketsForFp(fpId: string): void {
    this.sayBuckets.delete(fpId);
    this.actionBuckets.delete(fpId);
    this.worldBuckets.delete(fpId);
  }

  /**
   * Sweeps zombie unauthenticated sockets whose 10s handshake window has elapsed.
   */
  private sweepExpiredUnauthSockets(now: number): number {
    let closedCount = 0;
    for (const sock of this.getOpenWebSockets()) {
      const att = this.readAttachment(sock);
      if (att && (!att.fp || att.recovery) && now - att.act_ms >= AUTH_HANDSHAKE_TIMEOUT_MS) {
        this.closedSockets.add(sock);
        try {
          sock.close(4002, "auth_timeout");
        } catch {
          // Ignore close error
        }
        closedCount += 1;
      }
    }
    return closedCount;
  }

  /**
   * Coalesced, strictly serialized reporting queue to LobbyDO.
   * Always computes fresh room counts right before sending so older upserts
   * can never arrive after newer removals.
   */
  private scheduleReportToLobby(
    graceUpdates?: LobbyReportBody["grace_updates"],
  ): Promise<void> {
    if (this.home || !this.env.LOBBY) {
      return Promise.resolve();
    }

    if (graceUpdates?.upsert) {
      for (const entry of graceUpdates.upsert) {
        this.pendingGraceRemovals.delete(entry.fp_id);
        this.pendingGraceUpserts.set(entry.fp_id, entry.grace_until_ms);
      }
    }
    if (graceUpdates?.remove) {
      for (const fpId of graceUpdates.remove) {
        this.pendingGraceUpserts.delete(fpId);
        this.pendingGraceRemovals.add(fpId);
      }
    }

    this.pendingReportDirty = true;
    if (!this.reportFlushScheduled) {
      this.reportFlushScheduled = true;
      this.lobbyReportChain = this.lobbyReportChain
        .then(() => this.drainLobbyReports())
        .catch(() => {});
    }
    this.ctx.waitUntil(this.lobbyReportChain);
    return this.lobbyReportChain;
  }

  private async drainLobbyReports(): Promise<void> {
    try {
      while (this.pendingReportDirty) {
        this.pendingReportDirty = false;

        const upserts = Array.from(this.pendingGraceUpserts.entries()).map(
          ([fp_id, grace_until_ms]) => ({ fp_id, grace_until_ms }),
        );
        const removals = Array.from(this.pendingGraceRemovals.values());
        this.pendingGraceUpserts.clear();
        this.pendingGraceRemovals.clear();

        const graceUpdates: LobbyReportBody["grace_updates"] =
          upserts.length > 0 || removals.length > 0
            ? {
                ...(upserts.length > 0 ? { upsert: upserts } : {}),
                ...(removals.length > 0 ? { remove: removals } : {}),
              }
            : undefined;

        await this.sendLobbyReportSnapshot(graceUpdates);
      }
    } finally {
      this.reportFlushScheduled = false;
      if (this.pendingReportDirty) {
        this.scheduleReportToLobby();
      }
    }
  }

  private async sendLobbyReportSnapshot(
    graceUpdates?: LobbyReportBody["grace_updates"],
  ): Promise<void> {
    if (!this.env.LOBBY) {
      return;
    }
    const meta = this.ensureRoomMeta();
    const now = this.nowFn();
    const { count, activeCount } = this.computeRoomCounts(now);
    this.lastLobbyReportMs = now;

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

  private maybeScheduleThrottledLobbyReport(
    now: number,
    minIntervalMs: number = this.lobbyActiveThrottleMs,
  ): void {
    if (this.lastLobbyReportMs === 0 || now - this.lastLobbyReportMs >= minIntervalMs) {
      this.scheduleReportToLobby();
    }
  }

  /**
   * Unified DO alarm scheduler:
   *  - Earliest grace_sessions expiry
   *  - Earliest unauthenticated socket 10s handshake timeout
   *  - 5-minute LobbyDO keepalive heartbeat ONLY while occupied (count > 0)
   * Calls deleteAlarm() when completely empty/idle to preserve zero wakeups.
   */
  private async syncNextAlarm(): Promise<void> {
    const now = this.nowFn();
    let earliest: number | null = null;
    const consider = (ts: number) => {
      if (!Number.isFinite(ts)) {
        return;
      }
      if (earliest === null || ts < earliest) {
        earliest = ts;
      }
    };

    const graceRows = this.ctx.storage.sql
      .exec("SELECT MIN(grace_until_ms) AS next_ms FROM grace_sessions")
      .toArray() as unknown as Array<{ next_ms: number | null }>;
    const nextGrace = graceRows[0]?.next_ms;
    if (typeof nextGrace === "number" && Number.isFinite(nextGrace)) {
      consider(nextGrace);
    }

    for (const sock of this.getOpenWebSockets()) {
      const att = this.readAttachment(sock);
      if (att && (!att.fp || att.recovery)) {
        consider(att.act_ms + AUTH_HANDSHAKE_TIMEOUT_MS);
      }
    }

    const { count } = this.computeRoomCounts(now);
    if (this.home?.data.expires && !this.home.data.closed) consider(this.home.data.expires);
    if (!this.home && count > 0) {
      const base = this.lastLobbyReportMs > 0 ? this.lastLobbyReportMs : now;
      consider(Math.max(now + 1000, base + this.lobbyHeartbeatIntervalMs));
    }

    if (earliest !== null) {
      await this.ctx.storage.setAlarm(earliest);
    } else {
      await this.ctx.storage.deleteAlarm();
    }
  }

  private clearSeatsOnFurniture(furnUids: string[]): void {
    if (furnUids.length === 0) {
      return;
    }
    for (const { ws, att } of this.getAuthenticatedSockets()) {
      if (att.st && furnUids.some((uid) => seatMatchesFurniture(att.st, uid))) {
        att.st = "";
        try {
          serializeAttachmentChecked(ws, att);
        } catch {
          // Socket may be closing
        }
        this.sendJson(ws, {
          t: "state_ack",
          zone: att.zn,
          cx: att.cx,
          cz: att.cz,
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
            zone: att.zn,
            cx: att.cx,
            cz: att.cz,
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

    if (this.home) this.markReturned(fpId);
    const dropRows = sql
      .exec(
        "DELETE FROM ground_drops WHERE owner_fp = ? RETURNING drop_uid, client_drop_id",
        fpId,
      )
      .toArray() as unknown as Array<{ drop_uid: string; client_drop_id: string }>;
    const removedDropUids = dropRows.map((r) => r.drop_uid);
    if (this.home) for (const uid of removedDropUids) sql.exec("DELETE FROM home_gift_rules WHERE drop_uid=?", uid);
    const returnedDropIds = dropRows.map((r) =>
      r.client_drop_id && r.client_drop_id.length > 0 ? r.client_drop_id : r.drop_uid,
    );

    return { removedFurnUids, removedDropUids, returnedDropIds };
  }

  async fetch(request: Request): Promise<Response> {
    const internal = new URL(request.url);
    if (internal.pathname === "/internal/open" && request.method === "POST") {
      const data = await request.json<{room_id: string; host_fp: string; snapshot_manifest_hash: string; view: HomeView}>();
      if (this.home || !parseRoomId(data.room_id)?.room_kind) return jsonResponse({ ok: false }, 409);
      const meta = this.ensureRoomMeta(data.room_id);
      if (meta.room_id !== data.room_id) return jsonResponse({ ok: false }, 409);
      this.home = HomeRoom.create(this.ctx.storage, data.host_fp, data.snapshot_manifest_hash, data.view, this.nowFn());
      await this.syncNextAlarm();
      return this.home.match(meta, 0, 0);
    }
    if (internal.pathname === "/internal/home") {
      const fp = internal.searchParams.get("fp") ?? "";
      const home = this.home;
      const now = this.nowFn();
      if (!home || home.data.closed || home.denied(fp) || this.homeExpired(now)) {
        return jsonResponse({ ok: false, error: "home_closed" }, 404);
      }
      const present = this.getAuthenticatedSockets().some(p => p.att.fp === fp)
        || this.getValidGraceRows(now).some(r => r.fp_id === fp);
      if (!this.hostSocket() && !present) return jsonResponse({ ok: false, error: "host_offline" }, 409);
      const { count, activeCount } = this.computeRoomCounts(now);
      if (!present && count >= HOME_CAP) return jsonResponse({ ok: false, error: "room_full", cap: HOME_CAP }, 409);
      return home.match(this.ensureRoomMeta(), count, activeCount);
    }
    const upgradeHeader = request.headers.get("Upgrade");
    if (!upgradeHeader || upgradeHeader.toLowerCase() !== "websocket") {
      return jsonResponse({ ok: false, error: "expected_websocket" }, 426);
    }

    const url = new URL(request.url);
    const headerRoomId = request.headers.get("x-harbor-room-id");
    let roomIdHint = headerRoomId ?? undefined;
    if (!roomIdHint && url.pathname.startsWith("/ws/")) {
      const decoded = safeDecodeURIComponent(url.pathname.slice("/ws/".length));
      if (decoded === null) {
        return jsonResponse({ ok: false, error: "invalid_room_id" }, 400);
      }
      roomIdHint = decoded;
    }
    if (roomIdHint && !parseRoomId(roomIdHint)) {
      return jsonResponse({ ok: false, error: "invalid_room_id" }, 400);
    }

    if (roomIdHint && parseRoomId(roomIdHint)?.room_kind && !this.home) {
      return jsonResponse({ ok: false, error: "home_closed" }, 404);
    }
    if (this.ensureRoomMeta(roomIdHint).room_id !== roomIdHint && roomIdHint) {
      return jsonResponse({ ok: false, error: "room_mismatch" }, 400);
    }

    const now = this.nowFn();
    // Sweep expired zombie unauthenticated sockets BEFORE enforcing per-IP & raw socket caps
    this.sweepExpiredUnauthSockets(now);

    const clientIp = extractClientIp(request);
    const maxPerIp = this.getMaxConnsPerIp();
    const bypassIpCap = isLoopbackIp(clientIp) && this.isLocalMultiClientEnabled();

    const allSockets = this.getOpenWebSockets();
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
    if (allSockets.length >= this.getRawSocketFloodLimit()) {
      return jsonResponse({ ok: false, error: "room_busy" }, 503);
    }

    const [client, server] = this.createWebSocketPair();
    this.ctx.acceptWebSocket(server);

    const initialAtt: WsAttachment = {
      fp: "",
      nm: "",
      hm: "",
      tl: "",
      lk: false,
      ah: "",
      pf: {},
      zn: "outdoors",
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
    await this.syncNextAlarm();

    return this.createUpgradeResponse(client);
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): Promise<void> {
    if (this.closedSockets.has(ws) || (this.home && !this.ctx.getWebSockets().includes(ws))) return;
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
      // Prevent pipelined duplicate hello or pre-auth actions while verifyAuthHandshake is in flight
      if (this.pendingAuthSockets.has(ws)) {
        const strikes = (this.unauthStrikes.get(ws) ?? 0) + 1;
        this.unauthStrikes.set(ws, strikes);
        if (strikes >= 5) {
          await this.rejectAndCloseUnauth(ws, 4003, "auth_in_progress", {
            t: "error",
            code: "auth_in_progress",
          });
        } else {
          this.sendJson(ws, { t: "error", code: "auth_in_progress" });
        }
        return;
      }

      if (msgType !== "hello") {
        const strikes = (this.unauthStrikes.get(ws) ?? 0) + 1;
        this.unauthStrikes.set(ws, strikes);
        if (strikes >= 5) {
          await this.rejectAndCloseUnauth(ws, 4003, "auth_required", {
            t: "error",
            code: "auth_required",
          });
        } else {
          this.sendJson(ws, { t: "error", code: "auth_required" });
        }
        return;
      }

      await this.handleHello(ws, att, msg);
      return;
    }

    if (this.home) {
      if (this.homeExpired(this.nowFn())) await this.closeHome("host_timeout");
      if (this.closedSockets.has(ws)) return;
      if (att.recovery && this.nowFn() - att.act_ms >= AUTH_HANDSHAKE_TIMEOUT_MS) {
        return this.rejectAndCloseUnauth(ws, 4002, "auth_timeout");
      }
      if (att.recovery && !["home_receipt_ack", "gift_ack", "home_op_ack", "shop_buy_ack", "bye"].includes(msgType)) {
        this.sendJson(ws, { t: "error", code: "recovery_only" });
        return;
      }
      if (att.recovery && msgType === "bye") {
        await this.rejectAndCloseUnauth(ws, 1000, "bye");
        return;
      }
      const handled = this.dispatchHome(ws, att, msg, msgType);
      if (handled !== false) {
        if (handled !== true) await handled;
        return;
      }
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
      case "gift_ack": {
        const uid = sanitizeIdToken(msg.drop_uid, 64);
        if (uid) this.ctx.storage.sql.exec("DELETE FROM gift_receipts WHERE fp = ? AND drop_uid = ?", att.fp, uid);
        return;
      }
      case "item_claim":
        this.handleItemClaim(ws, att, msg);
        return;
      case "photo_cue":
        this.handlePhotoCue(ws, att, msg);
        return;
      case "table_open":
        await this.handleTableOpen(ws, att, msg);
        return;
      case "table_join":
        this.handleTableJoin(ws, att, msg);
        return;
      case "table_start":
        this.handleTableStart(ws, att, msg);
        return;
      case "table_leave":
        this.handleTableLeave(ws, att, msg);
        return;
      case "table_invite":
        this.handleTableInvite(ws, att, msg);
        return;
      case "table_action":
        this.handleTableAction(ws, att, msg);
        return;
      case "table_world_evt":
        this.handleTableWorldEvt(ws, att, msg);
        return;
      case "table_sync":
        this.handleTableSync(ws, att, msg);
        return;
      case "bye":
        await this.handleBye(ws, att);
        return;
      default:
        this.sendJson(ws, { t: "error", code: "unknown_message_type", type: msgType });
    }
  }

  private hostSocket(): WebSocket | undefined {
    return this.getAuthenticatedSockets().find(p => p.att.fp === this.home?.data.host_fp)?.ws;
  }

  private homeExpired(now: number): boolean {
    const data = this.home?.data;
    return !!data && !data.closed && data.expires > 0 && data.expires <= now;
  }

  private parseZone(raw: unknown, fp: string): HarborZone | null {
    const zone = normalizeHarborZone(raw);
    if (!zone) return null;
    if (!this.home) return zone === "outdoors" || zone === "cafe" ? zone : null;
    return canEnter(this.home.data.view, this.home.tier(fp), zone) ? zone : null;
  }

  private validPos(zone: HarborZone, x: number, z: number): boolean {
    return this.home ? homePosition(this.home.data.view, zone, x, z) : isValidZonePos(zone, x, z);
  }

  private validSeat(zone: HarborZone, seat: string): boolean {
    return this.home ? homeSeat(zone, seat) : isValidSeatForZone(zone, seat);
  }

  private exitPoint(zone: HarborZone) {
    return this.home?.data.view.doors[zone.split(":")[0]!] ?? DEFAULT_HARBOR_SPAWN;
  }

  private enforceZones(): void {
    const home = this.home!;
    const npc = home.data.npc;
    if (npc && !homePosition(home.data.view, npc.zone as HarborZone, Number(npc.cx), Number(npc.cz))) {
      this.broadcastToZone(npc.zone as HarborZone, { t: "peer_npc_left", fp_id: "starter_uchi" });
      home.data.npc = null;
      home.save("npc");
    }
    for (const { ws, att } of this.getAuthenticatedSockets()) {
      if (this.parseZone(att.zn, att.fp) && this.validPos(att.zn, att.cx, att.cz)
        && this.validPos(att.zn, att.tx, att.tz)) continue;
      const hadActiveTables = this.activeTableCount > 0;
      if (hadActiveTables) this.purgePlayerTables(att.fp, att.zn, "zone_left");
      const { cx, cz } = this.exitPoint(att.zn);
      Object.assign(att, { zn: "outdoors", cx, cz, tx: cx, tz: cz, st: "" });
      serializeAttachmentChecked(ws, att);
      const state = { zone: "outdoors", cx, cz, seat_uid: "", held_tool: att.tl_id, umbrella_id: att.um };
      this.sendJson(ws, { t: "state_ack", ...state, forced_exit: true });
      if (hadActiveTables || this.activeTableCount > 0) this.sendZoneTableList(ws, "outdoors");
      this.broadcastAuthenticated({ t: "peer_state", fp_id: att.fp, ...state }, ws);
    }
    for (const row of this.getValidGraceRows(this.nowFn())) {
      const zone = normalizeHarborZone(row.zone) ?? "outdoors";
      if (this.parseZone(zone, row.fp_id) && this.validPos(zone, row.cx, row.cz)) continue;
      const { cx, cz } = this.exitPoint(zone);
      this.ctx.storage.sql.exec(
        "UPDATE grace_sessions SET zone='outdoors',cx=?,cz=?,seat_uid='' WHERE fp_id=?", cx, cz, row.fp_id);
      this.purgePlayerTables(row.fp_id, zone, "zone_left");
      this.broadcastAuthenticated({ t: "peer_state", fp_id: row.fp_id, zone: "outdoors", cx, cz, seat_uid: "" });
    }
  }

  private markReturned(fp?: string): void {
    this.ctx.storage.sql.exec(`UPDATE home_drops SET returned=1 WHERE (fp,id) IN
      (SELECT owner_fp,client_drop_id FROM ground_drops WHERE (? IS NULL OR owner_fp=?))`, fp ?? null, fp ?? null);
  }

  private recoverDrops(fp: string, probes: unknown, active: boolean) {
    // A missing ID is refundable only once the tombstone also fences late item_drop.
    const sql = this.ctx.storage.sql;
    const results: Record<string, string> = {};
    if (!Array.isArray(probes)) return results;
    for (const probe of probes.slice(0, 48)) {
      const id = sanitizeIdToken(probe?.client_drop_id, 64);
      if (!id || id !== probe.client_drop_id || !id.startsWith("hd_")) continue;
      const row = sql.exec("SELECT returned FROM home_drops WHERE fp=? AND id=?", fp, id).toArray()[0];
      if (!row && !active) {
        sql.exec("INSERT INTO home_drops(fp,id,returned) VALUES (?,?,1)", fp, id);
        results[id] = "never_received";
      } else if (row?.returned) results[id] = "returned";
      else if (!row) results[id] = "unknown";
      else if (sql.exec("SELECT 1 FROM ground_drops WHERE owner_fp=? AND client_drop_id=?", fp, id).toArray().length)
        results[id] = "ground";
      else results[id] = "claimed";
    }
    return results;
  }

  private settlement(fp: string) {
    const sql = this.ctx.storage.sql;
    return {
      home_receipts: this.home!.receipts(fp),
      home_pending_ids: this.home!.pendingIds(fp),
      gift_receipts: sql.exec("SELECT payload FROM gift_receipts WHERE fp=? ORDER BY rowid", fp)
        .toArray().map(row => JSON.parse(String(row.payload))),
      returned_drop_ids: sql.exec("SELECT id FROM home_drops WHERE fp=? AND returned=1", fp)
        .toArray().map(row => row.id),
    };
  }

  private evict(fp: string, reason: string): void {
    this.markReturned(fp);
    const guest = this.getAuthenticatedSockets().find(p => p.att.fp === fp);
    if (guest) {
      this.sendJson(guest.ws, { t: "home_closed", reason, ...this.settlement(fp) });
      this.closedSockets.add(guest.ws);
      try { guest.ws.close(4003, reason); } catch { /* already closing */ }
    }
    this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id=?", fp);
    const purged = this.purgeOwnerAssets(fp);
    this.purgePlayerTables(fp, undefined, reason);
    this.broadcastAuthenticated({ t: "peer_left", fp_id: fp, removed_drop_uids: purged.removedDropUids,
      removed_furn_uids: purged.removedFurnUids });
  }

  private async closeHome(reason: string, excludeWs?: WebSocket): Promise<void> {
    const home = this.home!;
    if (home.data.closed) return;
    home.data.closed = true;
    home.save("closed");
    this.ctx.storage.sql.exec("DELETE FROM home_table_rules");
    this.markReturned();
    for (const ws of this.getOpenWebSockets()) {
      if (ws === excludeWs) continue;
      const att = this.readAttachment(ws);
      if (att?.fp) this.sendJson(ws, { t: "home_closed", reason, ...this.settlement(att.fp) });
      this.closedSockets.add(ws);
      try { ws.close(1000, "home_closed"); } catch { /* already closing */ }
    }
    this.ctx.storage.sql.exec(`
      DELETE FROM grace_sessions; DELETE FROM ground_drops;
      DELETE FROM home_gift_rules;
      DELETE FROM harbor_tables; DELETE FROM harbor_table_invites;
    `);
    this.activeTableCount = 0;
    await this.syncNextAlarm();
  }

  private async publishSnapshot(ws: WebSocket, hash: unknown): Promise<void> {
    const home = this.home!;
    const revision = ++this.snapshotRevision;
    if (typeof hash === "string" && SHA256_HEX_RE.test(hash)) {
      const lobby = this.env.LOBBY.get(this.env.LOBBY.idFromName(LOBBY_SINGLETON_NAME));
      const res = await lobby.fetch("https://lobby.internal/internal/snapshot/" + hash);
      if (res.status === 200) {
        const view = await res.json<HomeView>();
        if (this.closedSockets.has(ws) || this.hostSocket() !== ws || home.data.closed
          || revision !== this.snapshotRevision) return;
        home.data.snapshot_manifest_hash = hash;
        const validRuleHashes = new Set(view.tables.map((t) => t.manifest_hash));
        for (const row of this.ctx.storage.sql.exec<{ view_hash: string }>("SELECT view_hash FROM home_table_rules").toArray()) {
          if (!validRuleHashes.has(row.view_hash)) {
            this.ctx.storage.sql.exec("DELETE FROM home_table_rules WHERE view_hash = ?", row.view_hash);
          }
        }
        home.data.view = view;
        home.save("snapshot_manifest_hash", "view");
        this.enforceZones();
        this.broadcastAuthenticated({ t: "home_snapshot", snapshot_manifest_hash: hash, sold_units: home.soldUnits() });
        return;
      }
    }
    this.sendJson(ws, { t: "error", action: "home_snapshot", snapshot_manifest_hash: hash, code: "invalid_snapshot" });
  }

  private npc(ws: WebSocket, msg: Frame): void {
    const home = this.home!;
    const now = this.nowFn();
    const fail = (code: string) => { this.sendJson(ws, { t: "error", code }); };
    if (!consumeBucket(this.npcBucket, String(msg.t), 4, 4, now).allowed) return fail("rate_limited");
    const prev = home.data.npc;
    const zone = this.parseZone(msg.zone ?? prev?.zone ?? "outdoors", home.data.host_fp);
    if (!zone) return fail("invalid_zone");
    const cx = msg.cx ?? prev?.cx, cz = msg.cz ?? prev?.cz;
    const tx = msg.tx ?? cx, tz = msg.tz ?? cz;
    if (typeof cx !== "number" || typeof cz !== "number" || typeof tx !== "number" || typeof tz !== "number"
      || !this.validPos(zone, cx, cz) || !this.validPos(zone, tx, tz)) return fail("invalid_coords");
    const waypoints = msg.waypoints ?? [];
    if (!Array.isArray(waypoints) || waypoints.length > MAX_WAYPOINTS || !waypoints.every(w =>
      Array.isArray(w) && w.length === 2 && typeof w[0] === "number" && typeof w[1] === "number"
      && this.validPos(zone, w[0], w[1]))) return fail("invalid_waypoints");
    const moved = prev?.zone !== zone || prev.cx !== cx || prev.cz !== cz;
    const seat = sanitizeIdToken(msg.seat_uid ?? (moved ? "" : prev?.seat_uid), 48);
    if (!homeSeat(zone, seat)) return fail("invalid_seat_zone");
    if (seat && this.isSeatOccupiedByOther(seat, "starter_uchi", now)) return fail("seat_occupied");
    const hash = msg.appearance_hash ?? prev?.appearance_hash;
    const state = { t: msg.t, fp_id: "starter_uchi", npc_id: "starter_uchi", zone, cx, cz, tx, tz, waypoints,
      seat_uid: seat, held_tool: sanitizeIdToken(msg.held_tool ?? prev?.held_tool, 32),
      name: sanitizeLabel(msg.name ?? prev?.name, 24, "搭档"),
      appearance_hash: typeof hash === "string" && SHA256_HEX_RE.test(hash) ? hash : "" };
    home.data.npc = state;
    home.save("npc");
    if (prev && prev.zone !== zone) this.broadcastToZone(prev.zone as HarborZone, { t: "peer_npc_left", fp_id: "starter_uchi" }, ws);
    const bubble = sanitizeLabel(msg.bubble, MAX_SAY_LENGTH, "");
    for (const peer of this.getAuthenticatedSockets()) {
      if (peer.ws === ws || peer.att.zn !== zone) continue;
      const near = (peer.att.cx - cx) ** 2 + (peer.att.cz - cz) ** 2 <=
        (zone === "outdoors" ? EARSHOT_RADIUS_SQ : CAFE_EARSHOT_RADIUS_SQ);
      this.sendJson(peer.ws, { ...state, bubble: near ? bubble : "" });
    }
  }

  private homeTargetOccupied(zone: HarborZone, pid: string, now: number): boolean {
    const seated = (seat: string) => seatMatchesFurniture(seat.startsWith(zone + ":") ? seat.slice(zone.length + 1) : seat, pid);
    const npc = this.home?.data.npc;
    return (npc?.zone === zone && seated(String(npc.seat_uid ?? "")))
      || this.getAuthenticatedSockets().some(p => p.att.zn === zone && seated(p.att.st))
      || this.getValidGraceRows(now).some(p => p.zone === zone && seated(p.seat_uid))
      || (this.activeTableCount > 0 && this.loadZoneTableSessions(zone).some(s => s.furn_uid === pid));
  }

  private collectAllHomeActiveTables(): Record<string, string[]> {
    const out: Record<string, string[]> = {};
    if (!this.home || this.activeTableCount <= 0) return out;
    for (const s of this.loadAllTableSessions()) {
      if (!s.furn_uid) continue;
      const list = out[s.zone] ?? (out[s.zone] = []);
      if (!list.includes(s.furn_uid)) list.push(s.furn_uid);
    }
    return out;
  }

  private pushHostActiveTables(): void {
    if (!this.home) return;
    const owner = this.hostSocket();
    if (!owner) return;
    this.sendJson(owner, {
      t: "home_active_tables",
      tables_by_zone: this.collectAllHomeActiveTables(),
    });
  }

  private homeFootprintTargetsRect(zone: HarborZone, tx: number, tz: number, cw: number, ch: number): string[] {
    const footprints = this.home?.data.view.footprints;
    if (!footprints || footprints.length === 0) return [];
    const rw = Math.max(1, Math.min(24, Math.floor(cw)));
    const rh = Math.max(1, Math.min(24, Math.floor(ch)));
    const out: string[] = [];
    for (const fp of footprints) {
      if (fp.zone !== zone) continue;
      if (tx < fp.x + fp.w && tx + rw > fp.x && tz < fp.z + fp.h && tz + rh > fp.z) {
        out.push(fp.uid);
      }
    }
    return out;
  }

  private homeCandidateRectTargets(zone: HarborZone, op: string, pid: string, args: Frame): string[] {
    const footprints = this.home?.data.view.footprints;
    if (!footprints || footprints.length === 0) return [];
    const roundHalfAway = (v: number): number => Math.sign(v) * Math.floor(Math.abs(v) + 0.5);
    const dimArg = (v: unknown): number =>
      typeof v === "number" && Number.isInteger(v) && v >= 1 && v <= 24 ? v : 1;
    const srcFp = pid ? footprints.find((fp) => fp.zone === zone && fp.uid === pid) : undefined;
    if (op === "rotate") {
      if (!srcFp) return [];
      const isOrtho = srcFp.rotDeg === undefined || (srcFp.rotDeg % 90) === 0;
      let rw: number;
      let rh: number;
      if (isOrtho && srcFp.bw !== undefined && srcFp.bh !== undefined) {
        const nextRot = ((srcFp.rot ?? 0) + 1) & 3;
        rw = (nextRot & 1) === 1 ? srcFp.bh : srcFp.bw;
        rh = (nextRot & 1) === 1 ? srcFp.bw : srcFp.bh;
      } else {
        rw = Math.max(srcFp.h, dimArg(args.w));
        rh = Math.max(srcFp.w, dimArg(args.h));
      }
      return this.homeFootprintTargetsRect(zone, srcFp.x, srcFp.z, rw, rh).filter((uid) => uid !== pid);
    }
    const acx = args.cx;
    const acz = args.cz;
    if (typeof acx !== "number" || typeof acz !== "number" || !Number.isFinite(acx) || !Number.isFinite(acz)) {
      return [];
    }
    const tx = zone === "outdoors" ? Math.floor(acx) : roundHalfAway(acx * 2);
    const tz = zone === "outdoors" ? Math.floor(acz) : roundHalfAway(acz * 2);
    let rw = dimArg(args.w);
    let rh = dimArg(args.h);
    if (op === "move" && srcFp) {
      const targetRot = typeof args.rot === "number" && Number.isInteger(args.rot) ? (((args.rot % 4) + 4) % 4) : 0;
      if (srcFp.bw !== undefined && srcFp.bh !== undefined) {
        rw = (targetRot & 1) === 1 ? srcFp.bh : srcFp.bw;
        rh = (targetRot & 1) === 1 ? srcFp.bw : srcFp.bh;
      } else {
        const swap = ((targetRot - (srcFp.rot ?? 0)) & 1) === 1;
        const baseW = swap ? srcFp.h : srcFp.w;
        const baseH = swap ? srcFp.w : srcFp.h;
        rw = Math.max(rw, baseW);
        rh = Math.max(rh, baseH);
      }
    }
    return this.homeFootprintTargetsRect(zone, tx, tz, rw, rh).filter((uid) => uid !== pid);
  }

  private sendZoneTableList(ws: WebSocket, zone: HarborZone): void {
    const zoneSessions = this.activeTableCount > 0 ? this.loadZoneTableSessions(zone) : [];
    this.sendJson(ws, {
      t: "table_list",
      zone,
      tables: zoneSessions.map((s) => buildPublicSummary(s)),
    });
  }

  private homeGroupBlocked(zone: HarborZone, pid: string, now: number): boolean {
    if (!pid) return false;
    const zoneSurfaces = (this.home?.data.view.surfaces ?? []).filter(item => item.zone === zone);
    let root = pid;
    const seenUp = new Set<string>([root]);
    while (true) {
      const self = zoneSurfaces.find(item => item.uid === root);
      if (!self?.parent || seenUp.has(self.parent)) break;
      root = self.parent;
      seenUp.add(root);
    }
    const members = new Set<string>([root]);
    let grew = true;
    while (grew) {
      grew = false;
      for (const item of zoneSurfaces) {
        if (item.parent && members.has(item.parent) && !members.has(item.uid)) {
          members.add(item.uid);
          grew = true;
        }
      }
    }
    for (const uid of members) {
      if (this.homeTargetOccupied(zone, uid, now)) return true;
      if (zone === "outdoors" && this.home?.data.view.protectedIds.includes(uid)) return true;
    }
    return zoneSurfaces.some(item => members.has(item.uid) && item.locked);
  }

  private dispatchHome(ws: WebSocket, att: WsAttachment, msg: Frame, type: string): boolean | Promise<void> {
    const home = this.home!;
    const data = home.data;
    const host = data.host_fp === att.fp;
    const now = this.nowFn();
    const reject = (code: string) => {
      this.sendJson(ws, { t: "error", action: type, code, req_id: msg.req_id, tx_id: msg.tx_id,
        snapshot_manifest_hash: type === "home_snapshot" ? msg.snapshot_manifest_hash : undefined });
      return true;
    };
    if (msg.fp_id !== undefined && msg.fp_id !== att.fp &&
      !(host && type.startsWith("peer_npc_") && msg.fp_id === "starter_uchi")) return reject("identity_mismatch");
    if (host && (type === "bye" || type === "close_home")) return this.closeHome("host_closed");
    if (type === "furn_place" || type === "furn_stow") return reject("use_home_op");
    if (type === "home_table_rules") {
      if (!host || data.closed || this.hostSocket() !== ws) return reject("host_only");
      const hash = msg.manifest_hash;
      if (typeof hash !== "string" || !data.view.tables.some(t => t.manifest_hash === hash)) {
        return reject("furn_not_found");
      }
      const checked = validateTabletopBoxManifest(msg.manifest);
      if (!checked.ok || checked.manifest.license !== "play_only" || !record(msg.manifest)) return reject("invalid_manifest");
      const storedRules: Frame = { ...msg.manifest };
      delete storedRules.editor_notes;
      delete storedRules.author_draft;
      this.ctx.storage.sql.exec("INSERT OR REPLACE INTO home_table_rules VALUES (?, ?)", hash, JSON.stringify(storedRules));
      return true;
    }
    if (type === "home_receipt_ack") {
      home.delivered(att.fp, msg);
      return true;
    }
    if (type === "home_op_req" || type === "shop_buy_req") {
      if (msg.guest_fp !== undefined && msg.guest_fp !== att.fp) return reject("identity_mismatch");
      const bulletin = msg.op === "bulletin_post" || msg.op === "bulletin_delete";
      if (!consumeBucket(this.worldBuckets, att.fp, WORLD_BUCKET_CAPACITY, WORLD_BUCKET_REFILL_PER_SEC, now).allowed
        || (bulletin && !consumeBucket(this.sayBuckets, att.fp, SAY_BUCKET_CAPACITY, SAY_BUCKET_REFILL_PER_SEC, now).allowed)) {
        return reject("rate_limited");
      }
      const owner = this.hostSocket();
      const pid = record(msg.args)
        ? (typeof msg.args.pid === "string" ? msg.args.pid : (Number.isSafeInteger(msg.args.pid) ? String(msg.args.pid) : ""))
        : "";
      let occupied = this.homeGroupBlocked(att.zn, pid, now);
      if (!occupied && type === "home_op_req" && (msg.op === "place" || msg.op === "move" || msg.op === "rotate") && record(msg.args)) {
        for (const targetUid of this.homeCandidateRectTargets(att.zn, msg.op, pid, msg.args)) {
          if (this.homeGroupBlocked(att.zn, targetUid, now)) {
            occupied = true;
            break;
          }
        }
      }
      const decision = home.request(att, msg, now, !!owner, occupied);
      if ("reply" in decision) this.sendJson(ws, decision.reply);
      else {
        const forwardFrame: Frame = type === "home_op_req"
          ? {
            ...decision.forward,
            active_table_uids: this.activeTableCount > 0
              ? this.loadZoneTableSessions(att.zn).map((s) => s.furn_uid).filter((u) => u.length > 0)
              : [],
          }
          : decision.forward;
        if (!owner || !this.sendJson(owner, forwardFrame)) {
          const req = decision.forward;
          if (req.recovery) return reject("home_pending");
          const failed = home.settle({ t: type === "shop_buy_req" ? "shop_buy_ack" : "home_op_ack",
            guest_fp: att.fp, tx_id: req.tx_id, req_id: req.req_id, ok: false, code: "host_offline" });
          if (failed) this.sendJson(ws, failed.reply);
        }
      }
      return true;
    }
    if (type === "home_op_ack" || type === "shop_buy_ack") {
      if (!host || (att.recovery && this.hostSocket())) return reject("host_only");
      const result = home.settle(msg);
      if (!result) return reject("invalid_receipt");
      const guest = this.getAuthenticatedSockets().find(p => p.att.fp === msg.guest_fp);
      if (guest) this.sendJson(guest.ws, result.reply);
      if (result.patch && !data.closed) this.broadcastAuthenticated({ t: "home_world_patch", patch: result.patch });
      return true;
    }
    if (["home_snapshot", "home_world_patch", "close_home", "set_guest_tier", "kick_peer", "home_block",
      "peer_npc_move", "peer_npc_state"].includes(type)) {
      if (!host) return reject("host_only");
      if (type === "peer_npc_move" || type === "peer_npc_state") {
        this.npc(ws, msg);
        return true;
      }
      if (!consumeBucket(this.worldBuckets, att.fp, HOME_CAP + 2, WORLD_BUCKET_REFILL_PER_SEC, now).allowed) {
        return reject("rate_limited");
      }
      if (type === "home_snapshot") return this.publishSnapshot(ws, msg.snapshot_manifest_hash);
      if (type === "home_world_patch") {
        if (!record(msg.patch)) return reject("invalid_patch");
        this.broadcastAuthenticated({ t: type, patch: msg.patch }, ws);
        return true;
      }
      const fp = msg.target_fp;
      if (typeof fp !== "string" || !FP_ID_RE.test(fp) || fp === att.fp) return reject("invalid_guest");
      if (type === "home_block") {
        if (typeof msg.blocked !== "boolean" || (msg.blocked && data.blocked.length >= 512
          && !data.blocked.includes(fp))) return reject("invalid_block");
        data.blocked = data.blocked.filter(v => v !== fp);
        if (msg.blocked) {
          data.blocked.push(fp);
          this.evict(fp, "blocked");
        }
        home.save("blocked");
        return this.syncNextAlarm();
      }
      if (!this.getAuthenticatedSockets().some(p => p.att.fp === fp)
        && !this.getValidGraceRows(now).some(r => r.fp_id === fp)) return reject("guest_not_present");
      if (type === "kick_peer") {
        if (!data.kicked.includes(fp)) data.kicked.push(fp);
        delete data.guest_tiers[fp];
        home.save("kicked", "guest_tiers");
        this.evict(fp, "kicked");
        return this.syncNextAlarm();
      }
      if (msg.tier === "default") delete data.guest_tiers[fp];
      else if (msg.tier === "assist" || msg.tier === "full") data.guest_tiers[fp] = msg.tier;
      else return reject("invalid_tier");
      home.save("guest_tiers");
      this.enforceZones();
      this.broadcastAuthenticated({ t: "guest_tier", target_fp: fp, tier: msg.tier });
      return true;
    }
    if (type !== "move" && type !== "state" && msg.zone !== undefined && msg.zone !== att.zn) {
      return reject("wrong_zone");
    }
    if (type === "table_world_evt" && !host && !["world_actor_action", "world_actor_emote"].includes(String(msg.evt_type))) {
      return reject("host_only");
    }
    if (type === "item_drop" && record(msg.item)) {
      const meta = msg.item.meta;
      if (record(meta) && (meta.locked || meta.protected || meta.keepsake || meta.harbor_gift || meta.sell_price_override === 0)) {
        return reject("protected_item");
      }
    }
    return false;
  }

  private async handleHello(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): Promise<void> {
    this.pendingAuthSockets.add(ws);
    try {
      const startNow = this.nowFn();
      const meta = this.ensureRoomMeta();

      if (msg.room_code !== undefined && msg.room_code !== meta.room_id) {
        await this.rejectAndCloseUnauth(ws, 4003, "room_mismatch", {
          t: "error",
          code: "room_mismatch",
        });
        return;
      }

      // P2-1: Per-IP handshake token bucket BEFORE RSA signature verification (protects CPU & SQLite)
      const clientIp = att.ip || "127.0.0.1";
      const ipHelloCapacity = this.getHelloIpBucketCapacity(clientIp);
      const ipHelloRefillPerSec = Math.max(1 / 60, ipHelloCapacity / 60);
      const ipHelloLimit = consumeBucket(
        this.helloIpBuckets,
        clientIp,
        ipHelloCapacity,
        ipHelloRefillPerSec,
        startNow,
        MAX_HELLO_BUCKET_ENTRIES,
      );
      if (!ipHelloLimit.allowed) {
        await this.rejectAndCloseUnauth(ws, 4003, "rate_limited", {
          t: "error",
          code: "rate_limited",
          action: "hello",
          retry_after_ms: ipHelloLimit.retryAfterMs,
        });
        return;
      }

      const auth = await this.verifyAuthFn(
        {
          fp_id: msg.fp_id,
          pub_spki_b64: msg.pub_spki_b64,
          room_code: meta.room_id,
          ts_ms: msg.ts_ms,
          nonce: msg.nonce,
          sig_b64: msg.sig_b64,
        },
        startNow,
      );

      // Re-check socket liveness & auth state after async WebCrypto verification!
      if (this.closedSockets.has(ws)) {
        await this.syncNextAlarm();
        return;
      }
      const postAuthAtt = this.readAttachment(ws);
      if (!postAuthAtt || postAuthAtt.fp) {
        return;
      }

      if (!auth.ok) {
        await this.rejectAndCloseUnauth(ws, 4003, auth.code, {
          t: "error",
          code: auth.code,
          message: auth.message,
        });
        return;
      }

      const now = this.nowFn();
      const fpId = auth.fp_id;
      const home = this.home;
      const cap = home ? HOME_CAP : this.hardCap;
      if (now - postAuthAtt.act_ms >= AUTH_HANDSHAKE_TIMEOUT_MS) {
        return this.rejectAndCloseUnauth(ws, 4002, "auth_timeout");
      }
      if (home && this.homeExpired(now)) {
        // Close expired home before admitting ws, keeping ws open for explicit error or immediate recover_only welcome.
        await this.closeHome("host_timeout", ws);
      }
      if (home && msg.recover_only !== true) {
        const denied = home.denied(fpId) || home.data.closed;
        const absent = fpId !== home.data.host_fp && !this.hostSocket()
          && !this.getValidGraceRows(now).some(r => r.fp_id === fpId)
          && !this.getAuthenticatedSockets().some(p => p.att.fp === fpId);
        if (denied || absent) {
          const code = denied ? "home_closed" : "host_offline";
          return this.rejectAndCloseUnauth(ws, 4003, code, { t: "error", code });
        }
      }
      const nonceKey = `${fpId}:${String(msg.nonce)}`;

      // P2-2 + P3-1: Hibernation-safe SQLite nonce replay check aligned to startNow
      const existingNonce = this.ctx.storage.sql
        .exec(
          "SELECT expires_ms FROM used_nonces WHERE nonce = ? AND expires_ms >= ?",
          nonceKey,
          startNow,
        )
        .toArray();
      if (existingNonce.length > 0) {
        await this.rejectAndCloseUnauth(ws, 4003, "nonce_replayed", {
          t: "error",
          code: "nonce_replayed",
        });
        return;
      }

      // P2-1: Per-fp_id handshake token bucket AFTER auth (blocks single-key self-takeover nonce spam)
      const fpHelloLimit = consumeBucket(
        this.helloFpBuckets,
        fpId,
        this.helloFpBucketCapacity,
        DEFAULT_HELLO_FP_REFILL_PER_SEC,
        now,
        MAX_HELLO_BUCKET_ENTRIES,
      );
      if (!fpHelloLimit.allowed) {
        await this.rejectAndCloseUnauth(ws, 4003, "rate_limited", {
          t: "error",
          code: "rate_limited",
          action: "hello",
          retry_after_ms: fpHelloLimit.retryAfterMs,
        });
        return;
      }

      const recovering = home && msg.recover_only === true;
      const rawProfileObj =
        msg.profile && typeof msg.profile === "object" && !Array.isArray(msg.profile)
          ? (msg.profile as Record<string, unknown>)
          : {};

      const nm = sanitizeLabel(
        msg.name ?? msg.nm ?? rawProfileObj.name ?? rawProfileObj.nm,
        24,
        "旅人",
      );
      const hm = sanitizeLabel(
        msg.home ?? msg.hm ?? rawProfileObj.home ?? rawProfileObj.hm,
        24,
        "麦谷",
      );
      const tl = sanitizeLabel(
        msg.title ?? msg.tl ?? rawProfileObj.title ?? rawProfileObj.tl,
        32,
        "",
      );
      const lk = Boolean(
        msg.is_lake ?? msg.lk ?? rawProfileObj.is_lake ?? rawProfileObj.lk ?? false,
      );
      const rawAh =
        msg.appearance_hash ?? msg.ah ?? rawProfileObj.appearance_hash ?? rawProfileObj.ah;
      const ah = typeof rawAh === "string" && SHA256_HEX_RE.test(rawAh) ? rawAh : "";
      const pf = sanitizeCompactProfile(msg.profile ?? msg.pf);

      // Check grace_sessions for this fp_id
      const graceRows = this.ctx.storage.sql
        .exec("SELECT * FROM grace_sessions WHERE fp_id = ?", fpId)
        .toArray() as unknown as GraceSessionRow[];
      let graceRow: GraceSessionRow | null = graceRows[0] ?? null;

      // P1-3: If grace already expired before alarm() ran, purge FIRST so player falls through
      // to fresh-join branch and strictly obeys the room's runtime hardCap!
      if (!recovering && graceRow && Number(graceRow.grace_until_ms) <= now) {
        this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id = ?", fpId);
        const purged = this.purgeOwnerAssets(fpId);
        this.purgePlayerTables(fpId, undefined, "grace_expired");
        this.clearRateBucketsForFp(fpId);
        this.broadcastAuthenticated({
          t: "peer_left",
          fp_id: fpId,
          removed_furn_uids: purged.removedFurnUids,
          removed_drop_uids: purged.removedDropUids,
        });
        this.scheduleReportToLobby({ remove: [fpId] });
        graceRow = null;
      }

      // Inspect existing live sockets for same fp_id (do NOT close them until admission succeeds)
      const takeoverSockets: Array<{ sock: WebSocket; att: WsAttachment }> = [];
      for (const sock of this.getOpenWebSockets()) {
        if (sock === ws) {
          continue;
        }
        const otherAtt = this.readAttachment(sock);
        if (otherAtt && !otherAtt.recovery && otherAtt.fp === fpId) {
          takeoverSockets.push({ sock, att: otherAtt });
        }
      }
      const replacedAtt: WsAttachment | null =
        takeoverSockets.length > 0 ? { ...takeoverSockets[0]!.att } : null;

      let resumed = false;
      let zn: HarborZone = "outdoors";
      let cx: number = DEFAULT_HARBOR_SPAWN.cx;
      let cz: number = DEFAULT_HARBOR_SPAWN.cz;
      let st = "";
      let um = "";
      let tlId = "";

      if (recovering) {
        // Settlement sockets never consume a seat or replace the live session.
      } else if (graceRow) {
        resumed = true;
        zn = normalizeHarborZone(graceRow.zone) ?? "outdoors";
        const fallback = zn === "cafe" ? DEFAULT_CAFE_SPAWN : DEFAULT_HARBOR_SPAWN;
        const rawCx = Number(graceRow.cx);
        const rawCz = Number(graceRow.cz);
        if (this.validPos(zn, rawCx, rawCz)) {
          cx = roundCoord(rawCx);
          cz = roundCoord(rawCz);
        } else {
          cx = fallback.cx;
          cz = fallback.cz;
        }
        const candidateSeat = sanitizeIdToken(graceRow.seat_uid, 48);
        if (
          candidateSeat.length > 0 &&
          this.validSeat(zn, candidateSeat) &&
          !this.isSeatOccupiedByOther(candidateSeat, fpId, now)
        ) {
          st = candidateSeat;
        } else {
          st = "";
        }
        um = graceRow.umbrella_id;
        tlId = graceRow.held_tool;
      } else if (replacedAtt) {
        resumed = true;
        zn = normalizeHarborZone(replacedAtt.zn) ?? "outdoors";
        const fallback = zn === "cafe" ? DEFAULT_CAFE_SPAWN : DEFAULT_HARBOR_SPAWN;
        const rawCx = Number(replacedAtt.cx);
        const rawCz = Number(replacedAtt.cz);
        if (this.validPos(zn, rawCx, rawCz)) {
          cx = roundCoord(rawCx);
          cz = roundCoord(rawCz);
        } else {
          cx = fallback.cx;
          cz = fallback.cz;
        }
        const candidateSeat = sanitizeIdToken(replacedAtt.st, 48);
        st =
          candidateSeat.length > 0 && this.validSeat(zn, candidateSeat)
            ? candidateSeat
            : "";
        um = replacedAtt.um;
        tlId = replacedAtt.tl_id;
      } else {
        // Fresh join: strictly enforce runtime hardCap (connected + valid grace sessions)
        const { count } = this.computeRoomCounts(now);
        if (count >= cap) {
          // Refresh LobbyDO so a previously expired full shard never becomes a match black hole
          this.maybeScheduleThrottledLobbyReport(
            now,
            Math.min(this.lobbyActiveThrottleMs, ROOM_FULL_REPORT_THROTTLE_MS),
          );
          await this.rejectAndCloseUnauth(ws, 4008, "room_full", {
            t: "error",
            code: "room_full",
            cap,
            message: `Room is at maximum capacity (${cap})`,
          });
          return;
        }

        if (msg.zone !== undefined) {
          const parsedZone = this.parseZone(msg.zone, fpId);
          if (!parsedZone) {
            await this.rejectAndCloseUnauth(ws, 4003, "invalid_zone", {
              t: "error",
              code: "invalid_zone",
            });
            return;
          }
          zn = parsedZone;
        }

        if (home && zn !== "outdoors") {
          cx = cz = 0;
        } else if (zn === "cafe") {
          cx = DEFAULT_CAFE_SPAWN.cx;
          cz = DEFAULT_CAFE_SPAWN.cz;
        } else {
          cx = DEFAULT_HARBOR_SPAWN.cx;
          cz = DEFAULT_HARBOR_SPAWN.cz;
        }

        if (
          typeof msg.cx === "number" &&
          typeof msg.cz === "number" &&
          this.validPos(zn, msg.cx, msg.cz)
        ) {
          cx = roundCoord(msg.cx);
          cz = roundCoord(msg.cz);
        } else if (home && (msg.cx !== undefined || msg.cz !== undefined)) {
          return this.rejectAndCloseUnauth(ws, 4003, "invalid_coords", { t: "error", code: "invalid_coords" });
        }
      }
      if (home && (!this.parseZone(zn, fpId) || !this.validPos(zn, cx, cz))) {
        ({ cx, cz } = this.exitPoint(zn));
        zn = "outdoors";
        st = "";
      }

      // P2-1 + P3-1: Prune expired nonces aligned to startNow, enforce hard MAX_USED_NONCES cap
      // without evicting anyone else's unexpired nonce, and add +10s safety cushion to expiry!
      this.ctx.storage.sql.exec("DELETE FROM used_nonces WHERE expires_ms < ?", startNow);
      const nonceCountRows = this.ctx.storage.sql
        .exec("SELECT COUNT(*) AS cnt FROM used_nonces")
        .toArray() as unknown as Array<{ cnt: number }>;
      if (Number(nonceCountRows[0]?.cnt ?? 0) >= this.maxUsedNonces) {
        await this.rejectAndCloseUnauth(ws, 4003, "room_busy", {
          t: "error",
          code: "room_busy",
          action: "hello",
        });
        return;
      }

      const nonceExpiresMs =
        Math.max(now, startNow, Number(msg.ts_ms)) +
        AUTH_CLOCK_SKEW_MS +
        NONCE_EXPIRY_SAFETY_MARGIN_MS;
      try {
        this.ctx.storage.sql.exec(
          "INSERT INTO used_nonces (nonce, expires_ms) VALUES (?, ?)",
          nonceKey,
          nonceExpiresMs,
        );
      } catch {
        await this.rejectAndCloseUnauth(ws, 4003, "nonce_replayed", {
          t: "error",
          code: "nonce_replayed",
        });
        return;
      }

      const nextAtt: WsAttachment = {
        fp: fpId,
        nm,
        hm,
        tl,
        lk,
        ah,
        pf,
        zn,
        cx,
        cz,
        tx: cx,
        tz: cz,
        st,
        um,
        tl_id: tlId,
        ip: postAuthAtt.ip || att.ip,
        act_ms: now,
      };

      if (home && recovering) {
        nextAtt.recovery = true;
        serializeAttachmentChecked(ws, nextAtt);
        this.sendJson(ws, { t: "welcome", recover_only: true, room_id: meta.room_id, room_kind: "homestead",
          gift_status: this.recoverDrops(fpId, msg.home_probes, takeoverSockets.length > 0),
          gift_inbox_complete: home.data.closed || takeoverSockets.length === 0,
          host_fp: home.data.host_fp, ...this.settlement(fpId),
          home_receipts: home.recoveryReceipts(fpId, msg.home_probes),
          host_finalized: fpId === home.data.host_fp && home.finalized() });
        if (fpId === home.data.host_fp && !this.hostSocket()) {
          for (const req of home.pending()) this.sendJson(ws, req);
        }
        await this.syncNextAlarm();
        return;
      }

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
          peers.push(graceRowToPeer(gRow, this.home));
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

      const zoneSessions =
        this.activeTableCount > 0 ? this.loadZoneTableSessions(zn) : [];
      const zoneTables: TabletopPublicSummary[] = zoneSessions.map((s) => {
        const summary = buildPublicSummary(s);
        return {
          ...summary,
          seats: summary.seats.map((seat) =>
            seat.fp_id === fpId
              ? { ...seat, connected: true, in_grace: false, name: nm }
              : seat,
          ),
        };
      });

      const welcomeMsg = {
        t: "welcome",
        room_id: meta.room_id,
        display_label: meta.display_label,
        is_private: meta.is_private,
        cap,
        soft_cap: home ? HOME_CAP : this.softCap,
        ...(home ? {
          room_kind: "homestead", host_fp: home.data.host_fp, snapshot_manifest_hash: home.data.snapshot_manifest_hash,
          sold_units: home.soldUnits(),
          host_online: fpId === home.data.host_fp || !!this.hostSocket(), tier: home.tier(fpId),
          npc: home.data.npc?.zone === zn ? home.data.npc : null,
          home_receipts: home.receipts(fpId), home_pending_ids: home.pendingIds(fpId),
          ...(fpId === home.data.host_fp ? { home_active_tables: this.collectAllHomeActiveTables() } : {}),
        } : {}),
        server_utc_ms: now,
        utc_offset_sec: home?.data.view.offset ?? HARBOR_UTC_OFFSET_SEC,
        weather_seed: home?.data.view.weatherSeed ?? HARBOR_WEATHER_SEED,
        resumed,
        self_state: selfState,
        peers,
        placed_furniture: placedFurniture,
        ground_drops: groundDrops,
        ...(msg.gift_receipts === true ? {
          gift_receipts: this.ctx.storage.sql
            .exec("SELECT payload FROM gift_receipts WHERE fp = ? ORDER BY rowid", fpId)
            .toArray().map((r) => JSON.parse(String(r.payload))),
        } : {}),
        tables: zoneTables,
      };

      try {
        serializeAttachmentChecked(ws, nextAtt);
      } catch {
        this.closedSockets.add(ws);
        try {
          ws.close(1011, "session_attach_failed");
        } catch {
          // Ignore close error
        }
        await this.syncNextAlarm();
        return;
      }

      if (!this.sendJson(ws, welcomeMsg)) {
        nextAtt.fp = "";
        try {
          serializeAttachmentChecked(ws, nextAtt);
        } catch {
          // Ignore if broken socket cannot re-serialize
        }
        this.closedSockets.add(ws);
        try {
          ws.close(1011, "welcome_send_failed");
        } catch {
          // Ignore close error
        }
        await this.syncNextAlarm();
        return;
      }

      // Admission & welcome delivery confirmed: consume grace session & take over previous sockets
      if (graceRow) {
        this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id = ?", fpId);
      }
      for (const { sock, att: otherAtt } of takeoverSockets) {
        otherAtt.fp = "";
        try {
          serializeAttachmentChecked(sock, otherAtt);
        } catch {
          // Half-closed socket may throw on serializeAttachment; never abort takeover
        }
        this.closedSockets.add(sock);
        try {
          sock.close(4001, "replaced_by_new_session");
        } catch {
          // Ignore close error
        }
      }

      if (home && fpId === home.data.host_fp) {
        home.data.expires = 0;
        home.save("expires");
        if (Array.isArray(msg.blocked_fps)) {
          home.data.blocked = msg.blocked_fps.filter((v): v is string =>
            typeof v === "string" && FP_ID_RE.test(v) && v !== fpId).slice(0, 512);
          home.save("blocked");
          for (const guest of this.getAuthenticatedSockets()) {
            if (home.denied(guest.att.fp)) this.evict(guest.att.fp, "blocked");
          }
          for (const row of this.getValidGraceRows(now)) {
            if (home.denied(row.fp_id)) this.evict(row.fp_id, "blocked");
          }
        }
        for (const req of home.pending()) this.sendJson(ws, req);
      }
      if (resumed) {
        this.broadcastAuthenticated({ t: "peer_resumed", peer: selfState }, ws);
      } else {
        this.broadcastAuthenticated({ t: "peer_joined", peer: selfState }, ws);
      }

      // Restore any tabletop seat/spectator view in the player's zone (preserving seat & private hand!)
      if (zoneSessions.length > 0) {
        for (const session of zoneSessions) {
          const seat = session.seats.find((s) => s.fp_id === fpId);
          const isSpec = !seat && session.spectators.some((s) => s.fp_id === fpId);
          if (seat) {
            const presenceChanged = !seat.connected || seat.in_grace;
            seat.connected = true;
            seat.in_grace = false;
            seat.name = nm;
            if (session.host_fp === fpId) {
              session.host_name = nm;
            }
            if (presenceChanged) {
              session.updated_ms = now;
              this.saveTableSession(session);
              this.broadcastToZone(session.zone, {
                t: "table_updated",
                table: buildPublicSummary(session),
              });
              this.pushTableViewsToMembers(session, fpId);
            }
            this.sendJson(ws, { t: "table_view", view: buildViewFor(session, fpId) });
          } else if (isSpec) {
            this.sendJson(ws, { t: "table_view", view: buildViewFor(session, fpId) });
          }
        }
      }

      this.scheduleReportToLobby(resumed ? { remove: [fpId] } : undefined);
      await this.syncNextAlarm();
    } finally {
      this.pendingAuthSockets.delete(ws);
    }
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

    const curZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    let nextZone: HarborZone = curZone;
    if (msg.zone !== undefined) {
      const parsedZone = this.parseZone(msg.zone, att.fp);
      if (!parsedZone) {
        this.sendJson(ws, { t: "error", code: "invalid_zone" });
        return;
      }
      nextZone = parsedZone;
    }
    const zoneChanged = nextZone !== curZone;

    let cx: number;
    let cz: number;
    if (zoneChanged) {
      if (msg.cx !== undefined || msg.cz !== undefined) {
        if (typeof msg.cx !== "number" || typeof msg.cz !== "number") {
          this.sendJson(ws, { t: "error", code: "invalid_coords" });
          return;
        }
        cx = msg.cx;
        cz = msg.cz;
      } else {
        const fallback = this.home ? (nextZone === "outdoors" ? this.exitPoint(curZone) : { cx: 0, cz: 0 })
          : nextZone === "cafe" ? DEFAULT_CAFE_SPAWN : CAFE_DOOR_OUTDOOR_POS;
        cx = fallback.cx;
        cz = fallback.cz;
      }
    } else {
      cx = typeof msg.cx === "number" ? msg.cx : att.cx;
      cz = typeof msg.cz === "number" ? msg.cz : att.cz;
    }

    const tx = typeof msg.tx === "number" ? msg.tx : cx;
    const tz = typeof msg.tz === "number" ? msg.tz : cz;

    if (!this.validPos(nextZone, cx, cz) || !this.validPos(nextZone, tx, tz)) {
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
        if (
          Array.isArray(wp) &&
          wp.length >= 2 &&
          typeof wp[0] === "number" &&
          typeof wp[1] === "number"
        ) {
          wx = wp[0];
          wz = wp[1];
        } else if (wp && typeof wp === "object") {
          const rec = wp as Record<string, unknown>;
          if (typeof rec.x === "number" && typeof rec.z === "number") {
            wx = rec.x;
            wz = rec.z;
          }
        }
        if (wx === null || wz === null || !this.validPos(nextZone, wx, wz)) {
          this.sendJson(ws, { t: "error", code: "invalid_waypoints" });
          return;
        }
        waypoints.push([roundCoord(wx), roundCoord(wz)]);
      }
    }

    const prevCx = att.cx;
    const prevCz = att.cz;
    const hadSeat = att.st.length > 0;
    let seatCleared = false;

    att.zn = nextZone;
    att.cx = roundCoord(cx);
    att.cz = roundCoord(cz);
    att.tx = roundCoord(tx);
    att.tz = roundCoord(tz);
    att.act_ms = now;

    // Zone transition or moving away from seat releases seat occupancy automatically
    if (zoneChanged) {
      if (hadSeat) {
        att.st = "";
        seatCleared = true;
      }
    } else if (hadSeat) {
      const standUpDist = nextZone !== "outdoors" ? 0.35 : 0.5;
      if (
        Math.hypot(att.cx - prevCx, att.cz - prevCz) > standUpDist ||
        Math.hypot(att.tx - prevCx, att.tz - prevCz) > standUpDist
      ) {
        att.st = "";
        seatCleared = true;
      }
    }

    serializeAttachmentChecked(ws, att);

    if (zoneChanged && this.home?.data.npc?.zone === att.zn) this.sendJson(ws, this.home.data.npc);
    const hadActiveTables = this.activeTableCount > 0;
    if (zoneChanged && hadActiveTables) {
      this.purgePlayerTables(att.fp, curZone, "zone_left");
    }
    if (zoneChanged && (hadActiveTables || this.activeTableCount > 0)) {
      this.sendZoneTableList(ws, att.zn);
    }

    this.broadcastAuthenticated(
      {
        t: "peer_move",
        fp_id: att.fp,
        zone: att.zn,
        cx: att.cx,
        cz: att.cz,
        tx: att.tx,
        tz: att.tz,
        waypoints,
        ...(seatCleared ? { seat_uid: "" } : {}),
      },
      ws,
    );
    this.maybeScheduleThrottledLobbyReport(now);
  }

  private isSeatOccupiedByOther(seatUid: string, selfFp: string, now: number): boolean {
    if (this.home?.data.npc?.seat_uid === seatUid && selfFp !== "starter_uchi") return true;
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

    const curZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    let nextZone: HarborZone = curZone;
    if (msg.zone !== undefined) {
      const parsedZone = this.parseZone(msg.zone, att.fp);
      if (!parsedZone) {
        this.sendJson(ws, { t: "error", code: "invalid_zone" });
        return;
      }
      nextZone = parsedZone;
    }
    const zoneChanged = nextZone !== curZone;

    let nextCx = att.cx;
    let nextCz = att.cz;
    let nextTx = att.tx;
    let nextTz = att.tz;

    if (msg.cx !== undefined || msg.cz !== undefined) {
      if (
        typeof msg.cx !== "number" ||
        typeof msg.cz !== "number" ||
        !this.validPos(nextZone, msg.cx, msg.cz)
      ) {
        this.sendJson(ws, { t: "error", code: "invalid_coords" });
        return;
      }
      nextCx = roundCoord(msg.cx);
      nextCz = roundCoord(msg.cz);
      nextTx = nextCx;
      nextTz = nextCz;
    } else if (zoneChanged) {
      const fallback = this.home ? (nextZone === "outdoors" ? this.exitPoint(curZone) : { cx: 0, cz: 0 })
          : nextZone === "cafe" ? DEFAULT_CAFE_SPAWN : CAFE_DOOR_OUTDOOR_POS;
      nextCx = fallback.cx;
      nextCz = fallback.cz;
      nextTx = nextCx;
      nextTz = nextCz;
    }

    let nextSeat = zoneChanged && msg.seat_uid === undefined ? "" : att.st;
    if (msg.seat_uid !== undefined) {
      nextSeat = msg.seat_uid === null ? "" : sanitizeIdToken(msg.seat_uid, 48);
    }

    if (!this.validSeat(nextZone, nextSeat)) {
      this.sendJson(ws, {
        t: "error",
        code: "invalid_seat_zone",
        zone: nextZone,
        seat_uid: nextSeat,
      });
      return;
    }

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

    att.zn = nextZone;
    att.cx = nextCx;
    att.cz = nextCz;
    att.tx = nextTx;
    att.tz = nextTz;
    att.st = nextSeat;
    att.um = nextUmbrella;
    att.tl_id = nextHeldTool;
    att.ah = nextAh;
    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const statePayload = {
      t: "peer_state",
      fp_id: att.fp,
      zone: att.zn,
      cx: att.cx,
      cz: att.cz,
      seat_uid: att.st,
      umbrella_id: att.um,
      held_tool: att.tl_id,
      reaction,
      appearance_hash: att.ah,
    };

    this.sendJson(ws, {
      t: "state_ack",
      zone: att.zn,
      cx: att.cx,
      cz: att.cz,
      seat_uid: att.st,
      umbrella_id: att.um,
      held_tool: att.tl_id,
      reaction,
      appearance_hash: att.ah,
    });
    this.broadcastAuthenticated(statePayload, ws);

    if (zoneChanged && this.home?.data.npc?.zone === att.zn) this.sendJson(ws, this.home.data.npc);
    const hadActiveTables = this.activeTableCount > 0;
    if (zoneChanged && hadActiveTables) {
      this.purgePlayerTables(att.fp, curZone, "zone_left");
    }
    if (zoneChanged && (hadActiveTables || this.activeTableCount > 0)) {
      this.sendZoneTableList(ws, att.zn);
    }
    if (reaction.length > 0 && this.activeTableCount > 0) {
      this.dispatchAutoWorldEvent(
        att.zn,
        "world_actor_emote",
        { actor_fp: att.fp, emote: reaction },
        now,
      );
    }

    this.maybeScheduleThrottledLobbyReport(now);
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

    const curZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    if (curZone !== "outdoors") {
      this.sendJson(ws, {
        t: "error",
        code: "indoor_no_fish",
        action: "fish",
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
    const rawSize =
      typeof msg.size_cm === "number" && Number.isFinite(msg.size_cm) ? msg.size_cm : 0;
    const sizeCm = Math.max(0, Math.min(5000, roundCoord(rawSize)));

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const fishFrame = JSON.stringify({
      t: "peer_fish",
      fp_id: att.fp,
      zone: "outdoors",
      phase,
      wx: roundCoord(wx),
      wz: roundCoord(wz),
      fish_id: fishId,
      size_cm: sizeCm,
    });
    for (const { ws: peerWs, att: peerAtt } of this.getAuthenticatedSockets()) {
      if (peerWs === ws) {
        continue;
      }
      if ((normalizeHarborZone(peerAtt.zn) ?? "outdoors") !== "outdoors") {
        continue;
      }
      try {
        peerWs.send(fishFrame);
      } catch {
        // Ignore broken sockets
      }
    }
    if (this.activeTableCount > 0) {
      this.dispatchAutoWorldEvent(
        "outdoors",
        "world_actor_action",
        { actor_fp: att.fp, action: `fish_${phase}`, fish_id: fishId, size_cm: sizeCm },
        now,
      );
    }
    this.maybeScheduleThrottledLobbyReport(now);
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

    const speakerZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    const radiusSq =
      speakerZone !== "outdoors" ? CAFE_EARSHOT_RADIUS_SQ : EARSHOT_RADIUS_SQ;

    const chatFrame = JSON.stringify({
      t: "chat",
      msg_id: msgId,
      from_fp: att.fp,
      from_name: att.nm,
      zone: speakerZone,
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
      zone: speakerZone,
      cx: att.cx,
      cz: att.cz,
      ts_ms: now,
    });

    for (const { ws: peerWs, att: peerAtt } of this.getAuthenticatedSockets()) {
      const peerZone: HarborZone = normalizeHarborZone(peerAtt.zn) ?? "outdoors";
      if (peerZone !== speakerZone) {
        continue;
      }
      const dx = peerAtt.cx - att.cx;
      const dz = peerAtt.cz - att.cz;
      const inEarshot = peerWs === ws || dx * dx + dz * dz <= radiusSq + 1e-9;
      try {
        peerWs.send(inEarshot ? chatFrame : murmurFrame);
      } catch {
        // Ignore broken sockets
      }
    }
    this.maybeScheduleThrottledLobbyReport(now);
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

    if ((normalizeHarborZone(att.zn) ?? "outdoors") !== "outdoors") {
      this.sendJson(ws, {
        t: "error",
        code: "indoor_no_place",
        action: "furn_place",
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
    this.maybeScheduleThrottledLobbyReport(now);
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
    this.maybeScheduleThrottledLobbyReport(now);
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

    if ((normalizeHarborZone(att.zn) ?? "outdoors") !== "outdoors") {
      this.sendJson(ws, {
        t: "error",
        code: "indoor_no_place",
        action: "item_drop",
      });
      return;
    }

    const sanitized = sanitizeDropItemPayload(msg.item);
    if (!sanitized.ok) {
      this.sendJson(ws, {
        t: "error",
        code: sanitized.code,
        ...(sanitized.item_id !== undefined ? { item_id: sanitized.item_id } : {}),
      });
      return;
    }

    const rawGx = typeof msg.gx === "number" ? msg.gx : att.cx;
    const rawGz = typeof msg.gz === "number" ? msg.gz : att.cz;
    if (!Number.isFinite(rawGx) || !Number.isFinite(rawGz)) {
      this.sendJson(ws, { t: "error", code: "invalid_coords" });
      return;
    }
    const rGx = roundCoord(rawGx);
    const rGz = roundCoord(rawGz);
    const tileCheck = this.home
      ? { ok: this.validPos("outdoors", rGx, rGz) &&
          this.home.data.view.blockedTiles[Math.floor(rGz) * 112 + Math.floor(rGx)] === "0",
          code: "no_place_zone", zone: undefined }
      : checkDropTileAllowed(rGx, rGz);
    if (!tileCheck.ok) {
      this.sendJson(ws, {
        t: "error",
        code: tileCheck.code,
        ...(tileCheck.zone ? { zone: tileCheck.zone } : {}),
      });
      return;
    }

    if (!isWithinDropInteractDistance(att.cx, att.cz, rGx, rGz)) {
      this.sendJson(ws, {
        t: "error",
        code: "too_far",
        max_dist: MAX_DROP_INTERACT_DIST_TILES,
      });
      return;
    }

    const itemJson = JSON.stringify(sanitized.item);
    const box = sanitized.item.meta?.tabletop_box_ref;
    let privateManifest: string | undefined;
    if (this.home && record(box) && box.license === "play_only") {
      const rules = msg.private_rules;
      const validated = validateTabletopBoxManifest(rules);
      if (!validated.ok || !record(rules) || validated.manifest.license !== "play_only"
        || validated.manifest.box_id !== box.box_id || box.source_manifest_hash !== undefined
        || box.manifest_hash !== box.box_version_hash
        || !arraysEqual(validated.manifest.sketch_bundle_hashes, box.sketch_bundle_hashes)
        || !arraysEqual(validated.manifest.layout_bundle_hashes, box.layout_bundle_hashes)) {
        this.sendJson(ws, { t: "error", action: "item_drop", code: "invalid_tabletop_box_ref", client_drop_id: msg.client_drop_id });
        return;
      }
      delete rules.editor_notes;
      delete rules.author_draft;
      privateManifest = JSON.stringify(rules);
    }
    if (new TextEncoder().encode(itemJson).byteLength > MAX_ITEM_JSON_BYTES) {
      this.sendJson(ws, { t: "error", code: "item_too_large", max_bytes: MAX_ITEM_JSON_BYTES });
      return;
    }

    const countRows = this.ctx.storage.sql
      .exec(
        "SELECT COUNT(*) AS total_cnt, COALESCE(SUM(CASE WHEN owner_fp = ? THEN 1 ELSE 0 END), 0) AS owner_cnt FROM ground_drops",
        att.fp,
      )
      .toArray() as unknown as Array<{ total_cnt: number; owner_cnt: number }>;
    const activeDrops = Number(countRows[0]?.owner_cnt ?? 0);
    if (activeDrops >= MAX_DROPS_PER_PLAYER) {
      this.sendJson(ws, {
        t: "error",
        code: "drop_limit_reached",
        max: MAX_DROPS_PER_PLAYER,
      });
      return;
    }
    const totalRoomDrops = Number(countRows[0]?.total_cnt ?? 0);
    if (totalRoomDrops >= MAX_ROOM_GROUND_DROPS) {
      this.sendJson(ws, {
        t: "error",
        code: "room_drop_limit",
        message: "Too many items on the harbor ground",
      });
      return;
    }

    const clientDropId = sanitizeIdToken(msg.client_drop_id, 64);
    if (this.home) {
      if (!clientDropId || typeof msg.client_drop_id !== "string" || clientDropId !== msg.client_drop_id
        || this.ctx.storage.sql.exec("SELECT 1 FROM home_drops WHERE fp=? AND id=?",
          att.fp, clientDropId).toArray().length) {
        this.sendJson(ws, { t: "error", code: "invalid_drop_id", client_drop_id: clientDropId });
        return;
      }
    }
    const dropUid = `d_${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
    const sql = this.ctx.storage.sql;
    this.ctx.storage.transactionSync(() => {
      if (this.home) sql.exec("INSERT INTO home_drops(fp,id) VALUES (?,?)", att.fp, clientDropId);
      if (privateManifest) sql.exec("INSERT INTO home_gift_rules VALUES (?,?)", dropUid, privateManifest);
      sql.exec(
        `INSERT INTO ground_drops
          (drop_uid, client_drop_id, owner_fp, owner_name, owner_home, item_json, gx, gz, dropped_ms, tracked)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        dropUid,
        clientDropId,
        att.fp,
        att.nm,
        att.hm,
        itemJson,
        rGx,
        rGz,
        now,
        this.home || msg.gift_receipts === true ? 1 : 0,
      );
    });

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const drop: GroundDrop = {
      drop_uid: dropUid,
      client_drop_id: clientDropId,
      owner_fp: att.fp,
      owner_name: att.nm,
      owner_home: att.hm,
      item: sanitized.item,
      gx: rGx,
      gz: rGz,
      dropped_ms: now,
    };

    this.broadcastAuthenticated({ t: "drop_spawned", drop });
    this.maybeScheduleThrottledLobbyReport(now);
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
        drop_uid: sanitizeIdToken(msg.drop_uid, 64),
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    if ((normalizeHarborZone(att.zn) ?? "outdoors") !== "outdoors") {
      this.sendJson(ws, {
        t: "error",
        code: "indoor_no_claim",
        drop_uid: sanitizeIdToken(msg.drop_uid, 64),
        action: "item_claim",
      });
      return;
    }

    const dropUid = sanitizeIdToken(msg.drop_uid, 64);
    if (!dropUid) {
      this.sendJson(ws, { t: "error", code: "invalid_drop_uid" });
      return;
    }

    // Synchronous proximity check BEFORE atomic delete so out-of-range snipers cannot delete drops
    const peekRows = this.ctx.storage.sql
      .exec("SELECT * FROM ground_drops WHERE drop_uid = ?", dropUid)
      .toArray() as unknown as DropRow[];
    const peek = peekRows[0];
    if (!peek) {
      this.sendJson(ws, { t: "error", code: "already_claimed", drop_uid: dropUid });
      return;
    }
    if (!isWithinDropInteractDistance(att.cx, att.cz, Number(peek.gx), Number(peek.gz))) {
      this.sendJson(ws, {
        t: "error",
        code: "too_far",
        drop_uid: dropUid,
        max_dist: MAX_DROP_INTERACT_DIST_TILES,
      });
      return;
    }

    const row = peek;
    const parsedItem = JSON.parse(row.item_json) as Partial<DropItemPayload>;
    const cleanMeta = sanitizeDropMeta(parsedItem.meta);
    const reclaimed = row.owner_fp === att.fp;

    // Never spread ...parsedItem: rebuild strictly from whitelisted fields!
    const grantedItem: DropItemPayload = reclaimed
      ? buildWhitelistedDropItem(parsedItem, Object.keys(cleanMeta).length > 0 ? cleanMeta : undefined)
      : buildWhitelistedDropItem(parsedItem, {
          ...cleanMeta,
          harbor_gift: true,
          gift_from_fp: row.owner_fp,
          gift_from_name: row.owner_name,
          gift_from_home: row.owner_home,
          sell_price_override: 0,
        });

    const receipt = {
      t: "drop_claimed",
      drop_uid: row.drop_uid,
      client_drop_id: row.client_drop_id,
      owner_fp: row.owner_fp,
      claimer_fp: att.fp,
      reclaimed,
      granted_item: grantedItem,
    };
    const recipients = new Set<string>();
    const privateRow = this.home ? this.ctx.storage.sql.exec<{manifest:string}>(
      "SELECT manifest FROM home_gift_rules WHERE drop_uid=?", dropUid).toArray()[0] : null;
    const winnerReceipt = privateRow && !reclaimed
      ? {...receipt, private_rules: JSON.parse(privateRow.manifest)} : receipt;
    if (row.tracked) recipients.add(row.owner_fp);
    if (this.home || msg.gift_receipts === true) recipients.add(att.fp);
    const sql = this.ctx.storage.sql;
    // Bound welcome payloads. Never evict unacknowledged transfers to make space.
    for (const fp of recipients) {
      const count = sql.exec("SELECT COUNT(*) AS n FROM gift_receipts WHERE fp = ?", fp).toArray()[0];
      if (Number(count?.n) >= 32) {
        this.sendJson(ws, { t: "error", action: "item_claim", code: "gift_inbox_full", drop_uid: dropUid });
        return;
      }
    }
    // No awaits between the proximity check and commit. Persist both sides before broadcasting.
    this.ctx.storage.transactionSync(() => {
      sql.exec("DELETE FROM ground_drops WHERE drop_uid = ?", dropUid);
      if (privateRow) sql.exec("DELETE FROM home_gift_rules WHERE drop_uid=?", dropUid);
      for (const fp of recipients) {
        sql.exec("INSERT INTO gift_receipts (fp, drop_uid, payload) VALUES (?, ?, ?)",
          fp, dropUid, JSON.stringify(fp === att.fp ? winnerReceipt : receipt));
      }
    });
    att.act_ms = now;
    serializeAttachmentChecked(ws, att);
    this.broadcastAuthenticated(receipt, ws);
    this.sendJson(ws, winnerReceipt);
    this.maybeScheduleThrottledLobbyReport(now);
  }

  /**
   * Phase 6 synchronized "3-2-1" group photo shutter cue.
   * Pure in-memory validation & cooldown (strictly zero SQLite reads or writes).
   */
  private handlePhotoCue(ws: WebSocket, att: WsAttachment, msg: Record<string, unknown>): void {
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
        action: "photo_cue",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const curZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    if (curZone !== "outdoors" || !STAGE_SEAT_UID_RE.test(att.st)) {
      this.sendJson(ws, {
        t: "error",
        code: "not_on_photo_stage",
        message: "Stand on the photo stage to start a group photo countdown",
      });
      return;
    }

    if (
      this.lastPhotoCueMs > 0 &&
      now >= this.lastPhotoCueMs &&
      now - this.lastPhotoCueMs < this.photoCueCooldownMs
    ) {
      const elapsed = now - this.lastPhotoCueMs;
      this.sendJson(ws, {
        t: "error",
        code: "photo_cue_cooldown",
        retry_after_ms: Math.max(1, this.photoCueCooldownMs - elapsed),
        message: "Photo countdown is on cooldown",
      });
      return;
    }

    this.lastPhotoCueMs = now;
    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    const rawCueId = sanitizeIdToken(msg.cue_id, 32);
    const cueId =
      rawCueId.length > 0 && PHOTO_CUE_ID_RE.test(rawCueId)
        ? rawCueId
        : `cue_${now.toString(36)}`;

    const countdownFrame = JSON.stringify({
      t: "photo_countdown",
      cue_id: cueId,
      from_fp: att.fp,
      from_name: att.nm,
      server_utc_ms: now,
      capture_utc_ms: now + PHOTO_COUNTDOWN_LEAD_MS,
    });

    for (const { ws: peerWs, att: peerAtt } of this.getAuthenticatedSockets()) {
      if ((normalizeHarborZone(peerAtt.zn) ?? "outdoors") !== "outdoors") {
        continue;
      }
      try {
        peerWs.send(countdownFrame);
      } catch {
        // Ignore broken sockets
      }
    }
    if (this.activeTableCount > 0) {
      this.dispatchAutoWorldEvent(
        "outdoors",
        "world_actor_action",
        { actor_fp: att.fp, action: "photo_countdown", cue_id: cueId },
        now,
      );
    }
  }

  // ==========================================================================
  // UGC Tabletop Sessions (Pure Event-Driven SQLite, Hibernation-Safe)
  // ==========================================================================

  private parseHarborTableRow(row: HarborTableRow): TabletopSessionState | null {
    let parsed: TabletopSessionState;
    try {
      parsed = JSON.parse(row.state_json) as TabletopSessionState;
    } catch {
      console.error("tabletop_invalid_session_json", row.table_id);
      return null;
    }
    if (!parsed || parsed.table_id !== row.table_id) {
      console.error("tabletop_invalid_session_id", row.table_id);
      return null;
    }
    restoreTabletopCardZones(parsed);
    return parsed;
  }

  private loadTableSession(tableId: string): TabletopSessionState | null {
    const rows = this.ctx.storage.sql
      .exec("SELECT * FROM harbor_tables WHERE table_id = ?", tableId)
      .toArray() as unknown as HarborTableRow[];
    const row = rows[0];
    return row ? this.parseHarborTableRow(row) : null;
  }

  private loadZoneTableSessions(zone: HarborZone): TabletopSessionState[] {
    const rows = this.ctx.storage.sql
      .exec("SELECT * FROM harbor_tables WHERE zone = ? ORDER BY updated_ms ASC", zone)
      .toArray() as unknown as HarborTableRow[];
    const out: TabletopSessionState[] = [];
    for (const row of rows) {
      const parsed = this.parseHarborTableRow(row);
      if (parsed) {
        out.push(parsed);
      }
    }
    return out;
  }

  private loadAllTableSessions(): TabletopSessionState[] {
    const rows = this.ctx.storage.sql
      .exec("SELECT * FROM harbor_tables ORDER BY updated_ms ASC")
      .toArray() as unknown as HarborTableRow[];
    const out: TabletopSessionState[] = [];
    for (const row of rows) {
      const parsed = this.parseHarborTableRow(row);
      if (parsed) {
        out.push(parsed);
      }
    }
    return out;
  }

  private saveTableSession(session: TabletopSessionState): void {
    this.ctx.storage.sql.exec(
      `UPDATE harbor_tables
       SET host_fp = ?, status = ?, state_json = ?, updated_ms = ?
       WHERE table_id = ?`,
      session.host_fp,
      session.status,
      JSON.stringify(session),
      session.updated_ms,
      session.table_id,
    );
  }

  private deleteTableSession(tableId: string): void {
    this.ctx.storage.sql.exec("DELETE FROM harbor_table_invites WHERE table_id = ?", tableId);
    const deleted = this.ctx.storage.sql
      .exec("DELETE FROM harbor_tables WHERE table_id = ? RETURNING table_id", tableId)
      .toArray();
    if (deleted.length > 0) {
      this.activeTableCount = Math.max(0, this.activeTableCount - deleted.length);
      this.pushHostActiveTables();
    }
  }

  private pushTableViewsToMembers(session: TabletopSessionState, excludeFp?: string): void {
    const memberFps = new Set<string>();
    for (const s of session.seats) {
      memberFps.add(s.fp_id);
    }
    for (const sp of session.spectators) {
      memberFps.add(sp.fp_id);
    }
    if (memberFps.size === 0) {
      return;
    }

    for (const { ws: peerWs, att: peerAtt } of this.getAuthenticatedSockets()) {
      if ((normalizeHarborZone(peerAtt.zn) ?? "outdoors") !== session.zone) {
        continue;
      }
      if (!memberFps.has(peerAtt.fp) || peerAtt.fp === excludeFp) {
        continue;
      }
      // Strictly per-viewer pruned projection (never share serialized payload across viewers!)
      this.sendJson(peerWs, {
        t: "table_view",
        view: buildViewFor(session, peerAtt.fp),
      });
    }
  }

  private removePlayerFromTable(
    session: TabletopSessionState,
    fpId: string,
    now: number,
    closeReason: string,
  ): { closed: boolean; changed: boolean } {
    const seatIdx = session.seats.findIndex((s) => s.fp_id === fpId);
    if (seatIdx >= 0) {
      const wasTurn = session.turn_seat_idx === seatIdx;
      session.seats.splice(seatIdx, 1);

      if (session.seats.length === 0) {
        this.deleteTableSession(session.table_id);
        this.broadcastToZone(session.zone, {
          t: "table_closed",
          table_id: session.table_id,
          reason: closeReason,
        });
        return { closed: true, changed: true };
      }

      if (seatIdx < session.turn_seat_idx) {
        session.turn_seat_idx = Math.max(0, session.turn_seat_idx - 1);
      } else if (wasTurn || session.turn_seat_idx >= session.seats.length) {
        session.turn_seat_idx = session.turn_seat_idx % session.seats.length;
      }

      if (session.host_fp === fpId) {
        const nextHost = session.seats.find((s) => s.connected) ?? session.seats[0]!;
        session.host_fp = nextHost.fp_id;
        session.host_name = nextHost.name;
      }

      session.rev += 1;
      session.updated_ms = now;
      this.saveTableSession(session);
      this.broadcastToZone(session.zone, {
        t: "table_updated",
        table: buildPublicSummary(session),
      });
      this.pushTableViewsToMembers(session);
      return { closed: false, changed: true };
    }

    const specIdx = session.spectators.findIndex((s) => s.fp_id === fpId);
    if (specIdx >= 0) {
      session.spectators.splice(specIdx, 1);
      session.updated_ms = now;
      this.saveTableSession(session);
      this.broadcastToZone(session.zone, {
        t: "table_updated",
        table: buildPublicSummary(session),
      });
      this.pushTableViewsToMembers(session);
      return { closed: false, changed: true };
    }

    return { closed: false, changed: false };
  }

  private purgePlayerTables(
    fpId: string,
    zoneFilter?: HarborZone,
    closeReason = "player_left",
  ): void {
    if (this.activeTableCount === 0) {
      return;
    }
    const now = this.nowFn();
    if (!zoneFilter) {
      this.ctx.storage.sql.exec(
        "DELETE FROM harbor_table_invites WHERE from_fp = ? OR target_fp = ?",
        fpId,
        fpId,
      );
    }
    const sessions = zoneFilter
      ? this.loadZoneTableSessions(zoneFilter)
      : this.loadAllTableSessions();
    for (const session of sessions) {
      const inTable =
        session.seats.some((s) => s.fp_id === fpId) ||
        session.spectators.some((s) => s.fp_id === fpId);
      if (inTable) {
        this.removePlayerFromTable(session, fpId, now, closeReason);
      }
    }
  }

  private markPlayerTablesGrace(fpId: string, inGrace: boolean, now: number): void {
    if (this.activeTableCount === 0) {
      return;
    }
    const sessions = this.loadAllTableSessions();
    for (const session of sessions) {
      const seat = session.seats.find((s) => s.fp_id === fpId);
      if (!seat) {
        continue;
      }
      if (seat.in_grace === inGrace && seat.connected === !inGrace) {
        continue;
      }
      seat.connected = !inGrace;
      seat.in_grace = inGrace;
      session.updated_ms = now;
      this.saveTableSession(session);
      this.broadcastToZone(session.zone, {
        t: "table_updated",
        table: buildPublicSummary(session),
      });
      this.pushTableViewsToMembers(session, fpId);
    }
  }

  private dispatchAutoWorldEvent(
    zone: HarborZone,
    evtType: TabletopWorldEvent,
    payload: Record<string, unknown>,
    now: number,
  ): void {
    if (this.activeTableCount === 0) {
      return;
    }
    const sessions = this.loadZoneTableSessions(zone);
    for (const session of sessions) {
      if (session.status !== "playing" || session.play_mode !== "rules") {
        continue;
      }
      if (!session.game.rules.some((r) => r.on === evtType)) {
        continue;
      }
      const res = applyTabletopWorldEvent(session, evtType, payload, { nowMs: now });
      if (res.ok && res.changed) {
        this.saveTableSession(session);
        this.broadcastToZone(session.zone, {
          t: "table_updated",
          table: buildPublicSummary(session),
        });
        this.pushTableViewsToMembers(session);
      }
    }
  }

  private async fetchLobbyBlobText(
    hash: string,
  ): Promise<{ ok: true; text: string } | { ok: false; code: "not_found" | "read_failed" }> {
    if (!this.env.LOBBY) {
      return { ok: false, code: "read_failed" };
    }
    try {
      const lobby = this.env.LOBBY.get(this.env.LOBBY.idFromName(LOBBY_SINGLETON_NAME));
      const resp = await lobby.fetch(`https://lobby.internal/internal/blobs/${hash}`, {
        method: "GET",
      });
      if (resp.status === 404) {
        return { ok: false, code: "not_found" };
      }
      if (!resp.ok) {
        return { ok: false, code: "read_failed" };
      }
      const text = await resp.text();
      if (new TextEncoder().encode(text).byteLength > MAX_BLOB_BYTES) {
        return { ok: false, code: "read_failed" };
      }
      return { ok: true, text };
    } catch {
      return { ok: false, code: "read_failed" };
    }
  }

  private parseBundleHashListInput(
    raw: unknown,
  ): { ok: true; provided: boolean; hashes: string[] } | { ok: false } {
    if (raw === undefined) {
      return { ok: true, provided: false, hashes: [] };
    }
    if (!Array.isArray(raw) || raw.length > MAX_TABLE_BUNDLE_HASHES) {
      return { ok: false };
    }
    const hashes: string[] = [];
    for (const item of raw) {
      if (typeof item !== "string" || !SHA256_HEX_RE.test(item)) {
        return { ok: false };
      }
      hashes.push(item);
    }
    return { ok: true, provided: true, hashes };
  }

  private async handleTableOpen(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): Promise<void> {
    const startNow = this.nowFn();
    const limit = consumeBucket(
      this.worldBuckets,
      att.fp,
      WORLD_BUCKET_CAPACITY,
      WORLD_BUCKET_REFILL_PER_SEC,
      startNow,
    );
    if (!limit.allowed) {
      this.sendJson(ws, {
        t: "error",
        code: "rate_limited",
        action: "table_open",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    if (this.pendingTableOpens.has(att.fp)) {
      this.sendJson(ws, { t: "error", code: "table_open_in_progress" });
      return;
    }

    const boxVersionHash = typeof msg.box_version_hash === "string" ? msg.box_version_hash : "";
    const manifestHash = typeof msg.manifest_hash === "string" ? msg.manifest_hash : "";
    if (!SHA256_HEX_RE.test(boxVersionHash) || !SHA256_HEX_RE.test(manifestHash)) {
      this.sendJson(ws, { t: "error", code: "invalid_table_hashes" });
      return;
    }

    const gameId = typeof msg.game_id === "string" ? msg.game_id.trim() : "";
    if (!TABLE_SAFE_ID_RE.test(gameId)) {
      this.sendJson(ws, { t: "error", code: "invalid_game_id" });
      return;
    }

    const playMode = normalizeTabletopPlayMode(msg.play_mode);
    if (!playMode) {
      this.sendJson(ws, { t: "error", code: "invalid_play_mode" });
      return;
    }

    const sourceKind: TabletopSourceKind | null =
      msg.source_kind === undefined ? "pocket" : normalizeTabletopSourceKind(msg.source_kind);
    if (!sourceKind) {
      this.sendJson(ws, { t: "error", code: "invalid_source_kind" });
      return;
    }

    const zone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    let furnUid = "";
    if (sourceKind === "furniture") {
      if (!this.home && zone !== "outdoors") {
        this.sendJson(ws, { t: "error", code: "indoor_no_furniture_table" });
        return;
      }
      furnUid = sanitizeIdToken(msg.furn_uid, 64);
      if (!furnUid) {
        this.sendJson(ws, { t: "error", code: "invalid_furn_uid" });
        return;
      }
      const furnRows = this.home ? this.home.data.view.tables.filter(t => t.zone === zone
        && t.furn_uid === furnUid && t.manifest_hash === manifestHash) : this.ctx.storage.sql
        .exec("SELECT uid FROM placed_furniture WHERE uid = ?", furnUid)
        .toArray();
      if (furnRows.length === 0) {
        this.sendJson(ws, { t: "error", code: "furn_not_found", uid: furnUid });
        return;
      }
    }

    const reqSketch = this.parseBundleHashListInput(msg.sketch_bundle_hashes);
    const reqLayout = this.parseBundleHashListInput(msg.layout_bundle_hashes);
    if (!reqSketch.ok || !reqLayout.ok) {
      this.sendJson(ws, { t: "error", code: "invalid_bundle_hashes" });
      return;
    }

    const maxPlayersReq =
      msg.max_players !== undefined && typeof msg.max_players === "number" && Number.isInteger(msg.max_players)
        ? msg.max_players
        : undefined;

    const checkCaps = (fpId: string): string | null => {
      const all = this.loadAllTableSessions();
      if (all.length >= MAX_TABLES_PER_ROOM) {
        return "table_limit_reached";
      }
      const hosted = all.filter((s) => s.host_fp === fpId).length;
      if (hosted >= MAX_TABLES_PER_HOST) {
        return "host_table_limit_reached";
      }
      if (all.some((s) => s.seats.some((seat) => seat.fp_id === fpId))) {
        return "already_in_table";
      }
      return null;
    };

    const preCapErr = checkCaps(att.fp);
    if (preCapErr) {
      this.sendJson(ws, { t: "error", code: preCapErr });
      return;
    }

    this.pendingTableOpens.add(att.fp);
    try {
      // 1. Fetch & validate manifest blob via LobbyDO internal store
      const manifestBlob = await this.fetchLobbyBlobText(manifestHash);
      if (!manifestBlob.ok) {
        this.sendJson(ws, {
          t: "error",
          code: manifestBlob.code === "not_found" ? "manifest_not_found" : "blob_read_failed",
          hash: manifestHash,
        });
        return;
      }

      let rawManifest: unknown;
      try {
        rawManifest = JSON.parse(manifestBlob.text);
      } catch {
        this.sendJson(ws, { t: "error", code: "invalid_manifest" });
        return;
      }

      if (this.home && record(rawManifest) && rawManifest.license === "play_only") {
        // The public hash names only a renderable, redacted view. Never serve the rules via /blob.
        const rules = sourceKind === "furniture" ? this.ctx.storage.sql.exec<{manifest: string}>(
          "SELECT manifest FROM home_table_rules WHERE view_hash = ?", manifestHash).toArray()[0] : null;
        const executable: unknown = rules ? JSON.parse(rules.manifest) :
          sourceKind === "pocket" ? msg.private_rules : null;
        if (!record(executable) || rawManifest.edit_source_stripped !== true) {
          this.sendJson(ws, { t: "error", code: "rules_unavailable" });
          return;
        }
        if (executable.box_id !== rawManifest.box_id || executable.license !== "play_only"
          || JSON.stringify(executable.board) !== JSON.stringify(rawManifest.board)) {
          this.sendJson(ws, { t: "error", code: "invalid_manifest" });
          return;
        }
        rawManifest = executable;
      }
      const validated = validateTabletopBoxManifest(rawManifest);
      if (!validated.ok) {
        this.sendJson(ws, {
          t: "error",
          code: validated.error,
          ...(validated.detail ? { message: validated.detail } : {}),
        });
        return;
      }

      const manifest = validated.manifest;
      if (!manifest.games.some((g) => g.id === gameId)) {
        this.sendJson(ws, { t: "error", code: "game_not_found", game_id: gameId });
        return;
      }

      // 1b. Trusted server-side parent remix lineage & license inheritance verification
      const forkedFromHash = manifest.lineage?.forked_from_hash?.trim().toLowerCase() ?? "";
      if (forkedFromHash.length > 0) {
        const parentBlob = await this.fetchLobbyBlobText(forkedFromHash);
        if (!parentBlob.ok) {
          this.sendJson(ws, {
            t: "error",
            code: "remix_parent_not_found",
            hash: forkedFromHash,
          });
          return;
        }
        let rawParent: unknown;
        try {
          rawParent = JSON.parse(parentBlob.text);
        } catch {
          this.sendJson(ws, {
            t: "error",
            code: "remix_parent_not_found",
            hash: forkedFromHash,
          });
          return;
        }
        const parentValidated = validateTabletopBoxManifest(rawParent);
        if (!parentValidated.ok) {
          this.sendJson(ws, {
            t: "error",
            code: "invalid_remix_lineage",
            detail: parentValidated.error,
            message: parentValidated.detail ?? parentValidated.error,
          });
          return;
        }
        const remixCheck = validateRemixAgainstParent(parentValidated.manifest, manifest, forkedFromHash);
        if (!remixCheck.ok) {
          this.sendJson(ws, {
            t: "error",
            code: "invalid_remix_lineage",
            detail: remixCheck.error,
            message: remixCheck.detail ?? remixCheck.error,
          });
          return;
        }
      } else if (manifest.lineage && manifest.lineage.ancestors.length > 0) {
        this.sendJson(ws, {
          t: "error",
          code: "invalid_remix_lineage",
          detail: "ancestors_without_forked_from_hash",
        });
        return;
      }

      // 2. Reconcile & verify every sketch & layout bundle exists in /blob/:hash
      if (
        reqSketch.provided &&
        manifest.sketch_bundle_hashes.length > 0 &&
        !arraysEqual(reqSketch.hashes, manifest.sketch_bundle_hashes)
      ) {
        this.sendJson(ws, { t: "error", code: "bundle_hash_mismatch" });
        return;
      }
      if (
        reqLayout.provided &&
        manifest.layout_bundle_hashes.length > 0 &&
        !arraysEqual(reqLayout.hashes, manifest.layout_bundle_hashes)
      ) {
        this.sendJson(ws, { t: "error", code: "bundle_hash_mismatch" });
        return;
      }

      const sketchHashes = reqSketch.provided ? reqSketch.hashes : manifest.sketch_bundle_hashes;
      const layoutHashes = reqLayout.provided ? reqLayout.hashes : manifest.layout_bundle_hashes;

      if (
        sketchHashes.length > MAX_TABLE_BUNDLE_HASHES ||
        layoutHashes.length > MAX_TABLE_BUNDLE_HASHES
      ) {
        this.sendJson(ws, { t: "error", code: "invalid_bundle_hashes" });
        return;
      }

      for (const h of sketchHashes) {
        const res = await this.fetchLobbyBlobText(h);
        if (!res.ok) {
          this.sendJson(ws, {
            t: "error",
            code: res.code === "not_found" ? "bundle_not_found" : "blob_read_failed",
            hash: h,
          });
          return;
        }
        try {
          JSON.parse(res.text);
        } catch {
          this.sendJson(ws, { t: "error", code: "invalid_bundle", hash: h });
          return;
        }
      }

      let totalInstances = 0;
      for (const h of layoutHashes) {
        const res = await this.fetchLobbyBlobText(h);
        if (!res.ok) {
          this.sendJson(ws, {
            t: "error",
            code: res.code === "not_found" ? "bundle_not_found" : "blob_read_failed",
            hash: h,
          });
          return;
        }
        try {
          const parsedLayout = JSON.parse(res.text) as Record<string, unknown>;
          if (parsedLayout && Array.isArray(parsedLayout.instances)) {
            totalInstances += parsedLayout.instances.length;
            if (totalInstances > MAX_INSTANCES) {
              this.sendJson(ws, { t: "error", code: "instance_limit_reached", max: MAX_INSTANCES });
              return;
            }
          }
        } catch {
          this.sendJson(ws, { t: "error", code: "invalid_bundle", hash: h });
          return;
        }
      }

      // 3. Re-check socket liveness, zone consistency & caps after async blob verification
      if (this.closedSockets.has(ws)) {
        return;
      }
      const liveAtt = this.readAttachment(ws);
      if (!liveAtt || liveAtt.fp !== att.fp) {
        return;
      }
      const liveZone: HarborZone = normalizeHarborZone(liveAtt.zn) ?? "outdoors";
      if (liveZone !== zone) {
        this.sendJson(ws, { t: "error", code: "wrong_zone" });
        return;
      }
      if (this.home && sourceKind === "furniture" && !this.home.data.view.tables.some(t =>
        t.zone === zone && t.furn_uid === furnUid && t.manifest_hash === manifestHash)) {
        this.sendJson(ws, { t: "error", code: "furn_not_found" });
        return;
      }
      const postCapErr = checkCaps(liveAtt.fp);
      if (postCapErr) {
        this.sendJson(ws, { t: "error", code: postCapErr });
        return;
      }

      const now = this.nowFn();
      const tableId = `tbl_${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
      const session = createTabletopSession({
        table_id: tableId,
        host_fp: liveAtt.fp,
        host_name: liveAtt.nm,
        zone: liveZone,
        source_kind: sourceKind,
        furn_uid: furnUid,
        box_version_hash: boxVersionHash,
        manifest_hash: manifestHash,
        sketch_bundle_hashes: sketchHashes,
        layout_bundle_hashes: layoutHashes,
        manifest,
        game_id: gameId,
        play_mode: playMode,
        max_players: maxPlayersReq,
        now_ms: now,
        world: this.home?.data.view.world ?? computeHarborWorldSnapshot(now),
      });

      this.ctx.storage.sql.exec(
        `INSERT INTO harbor_tables
          (table_id, host_fp, zone, source_kind, furn_uid, box_version_hash, manifest_hash, bundle_hashes_json, game_id, play_mode, license, status, state_json, updated_ms)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        session.table_id,
        session.host_fp,
        session.zone,
        session.source_kind,
        session.furn_uid,
        session.box_version_hash,
        session.manifest_hash,
        JSON.stringify({
          sketch_bundle_hashes: sketchHashes,
          layout_bundle_hashes: layoutHashes,
        }),
        session.game.id,
        session.play_mode,
        session.license,
        session.status,
        JSON.stringify(session),
        now,
      );
      this.activeTableCount += 1;

      liveAtt.act_ms = now;
      serializeAttachmentChecked(ws, liveAtt);

      const summary = buildPublicSummary(session);
      this.broadcastToZone(session.zone, { t: "table_opened", table: summary });
      this.pushHostActiveTables();
      this.sendJson(ws, { t: "table_view", view: buildViewFor(session, liveAtt.fp) });
      this.maybeScheduleThrottledLobbyReport(now);
    } finally {
      this.pendingTableOpens.delete(att.fp);
    }
  }

  private handleTableJoin(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): void {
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
        action: "table_join",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const tableId = sanitizeIdToken(msg.table_id, 64);
    if (!tableId) {
      this.sendJson(ws, { t: "error", code: "invalid_table_id" });
      return;
    }
    const role = msg.role === undefined ? "player" : msg.role;
    if (role !== "player" && role !== "spectator") {
      this.sendJson(ws, { t: "error", code: "invalid_role" });
      return;
    }

    const session = this.loadTableSession(tableId);
    if (!session) {
      this.sendJson(ws, { t: "error", code: "table_not_found", table_id: tableId });
      return;
    }

    const playerZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    if (session.zone !== playerZone) {
      this.sendJson(ws, { t: "error", code: "wrong_zone", table_id: tableId });
      return;
    }

    if (role === "player") {
      const existingSeat = session.seats.find((s) => s.fp_id === att.fp);
      if (existingSeat) {
        existingSeat.connected = true;
        existingSeat.in_grace = false;
        existingSeat.name = att.nm;
        session.updated_ms = now;
        this.saveTableSession(session);
        this.sendJson(ws, { t: "table_view", view: buildViewFor(session, att.fp) });
        return;
      }

      const otherSeated = this.loadAllTableSessions().some(
        (t) => t.table_id !== tableId && t.seats.some((s) => s.fp_id === att.fp),
      );
      if (otherSeated) {
        this.sendJson(ws, { t: "error", code: "already_in_table", table_id: tableId });
        return;
      }

      if (session.status === "ended") {
        this.sendJson(ws, { t: "error", code: "game_ended", table_id: tableId });
        return;
      }
      if (session.status !== "lobby" && session.play_mode === "rules") {
        this.sendJson(ws, { t: "error", code: "table_already_started", table_id: tableId });
        return;
      }
      if (session.seats.length >= session.max_players) {
        this.sendJson(ws, { t: "error", code: "table_full", table_id: tableId });
        return;
      }

      const specIdx = session.spectators.findIndex((sp) => sp.fp_id === att.fp);
      if (specIdx >= 0) {
        session.spectators.splice(specIdx, 1);
      }

      const usedIds = new Set(session.seats.map((s) => s.seat_id));
      let nextSeatId = 0;
      while (usedIds.has(nextSeatId)) {
        nextSeatId += 1;
      }

      session.seats.push({
        seat_id: nextSeatId,
        fp_id: att.fp,
        name: att.nm,
        connected: true,
        in_grace: false,
        score: 0,
        hand: [],
        private_notices: [],
        skip_next_turn: false,
        last_control_gen: 0,
      });
      session.rev += 1;
      session.updated_ms = now;
      this.saveTableSession(session);

      att.act_ms = now;
      serializeAttachmentChecked(ws, att);

      this.broadcastToZone(session.zone, {
        t: "table_updated",
        table: buildPublicSummary(session),
      });
      this.pushTableViewsToMembers(session);
      this.maybeScheduleThrottledLobbyReport(now);
      return;
    }

    // Spectator join
    if (session.seats.some((s) => s.fp_id === att.fp)) {
      this.sendJson(ws, { t: "error", code: "already_seated", table_id: tableId });
      return;
    }
    const existingSpec = session.spectators.find((sp) => sp.fp_id === att.fp);
    if (existingSpec) {
      this.sendJson(ws, { t: "table_view", view: buildViewFor(session, att.fp) });
      return;
    }
    if (session.spectators.length >= MAX_TABLE_SPECTATORS) {
      this.sendJson(ws, {
        t: "error",
        code: "spectator_limit_reached",
        max: MAX_TABLE_SPECTATORS,
      });
      return;
    }

    session.spectators.push({ fp_id: att.fp, name: att.nm });
    session.updated_ms = now;
    this.saveTableSession(session);

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.broadcastToZone(session.zone, {
      t: "table_updated",
      table: buildPublicSummary(session),
    });
    this.pushTableViewsToMembers(session);
    this.maybeScheduleThrottledLobbyReport(now);
  }

  private handleTableStart(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): void {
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
        action: "table_start",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const tableId = sanitizeIdToken(msg.table_id, 64);
    if (!tableId) {
      this.sendJson(ws, { t: "error", code: "invalid_table_id" });
      return;
    }
    const session = this.loadTableSession(tableId);
    if (!session) {
      this.sendJson(ws, { t: "error", code: "table_not_found", table_id: tableId });
      return;
    }

    const playerZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    if (session.zone !== playerZone) {
      this.sendJson(ws, { t: "error", code: "wrong_zone", table_id: tableId });
      return;
    }
    if (session.host_fp !== att.fp) {
      this.sendJson(ws, { t: "error", code: "not_table_host", table_id: tableId });
      return;
    }

    const res = startTabletopSession(session, { nowMs: now });
    if (!res.ok) {
      this.sendJson(ws, {
        t: "error",
        code: res.error,
        table_id: tableId,
        ...(res.detail ? { message: res.detail } : {}),
      });
      return;
    }

    this.saveTableSession(session);
    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.broadcastToZone(session.zone, {
      t: "table_updated",
      table: buildPublicSummary(session),
    });
    this.pushTableViewsToMembers(session);
    this.maybeScheduleThrottledLobbyReport(now);
  }

  private handleTableLeave(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): void {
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
        action: "table_leave",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const tableId = sanitizeIdToken(msg.table_id, 64);
    if (!tableId) {
      this.sendJson(ws, { t: "error", code: "invalid_table_id" });
      return;
    }
    const session = this.loadTableSession(tableId);
    if (!session) {
      this.sendJson(ws, { t: "error", code: "table_not_found", table_id: tableId });
      return;
    }

    if (session.zone !== att.zn) {
      this.sendJson(ws, { t: "error", code: "wrong_zone", table_id: tableId });
      return;
    }
    const inTable =
      session.seats.some((s) => s.fp_id === att.fp) ||
      session.spectators.some((sp) => sp.fp_id === att.fp);
    if (!inTable) {
      this.sendJson(ws, { t: "error", code: "not_in_table", table_id: tableId });
      return;
    }

    this.removePlayerFromTable(session, att.fp, now, "empty");
    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.sendJson(ws, { t: "table_left", table_id: tableId });
    this.maybeScheduleThrottledLobbyReport(now);
  }

  private handleTableInvite(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): void {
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
        action: "table_invite",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const tableId = sanitizeIdToken(msg.table_id, 64);
    const targetFp = typeof msg.target_fp === "string" ? msg.target_fp : "";
    if (!tableId || !FP_ID_RE.test(targetFp)) {
      this.sendJson(ws, { t: "error", code: "invalid_invite_params" });
      return;
    }
    if (targetFp === att.fp) {
      this.sendJson(ws, { t: "error", code: "cannot_invite_self" });
      return;
    }

    const session = this.loadTableSession(tableId);
    if (!session) {
      this.sendJson(ws, { t: "error", code: "table_not_found", table_id: tableId });
      return;
    }

    const senderZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    if (session.zone !== senderZone) {
      this.sendJson(ws, { t: "error", code: "wrong_zone", table_id: tableId });
      return;
    }
    if (!session.seats.some((s) => s.fp_id === att.fp)) {
      this.sendJson(ws, { t: "error", code: "not_seated", table_id: tableId });
      return;
    }

    const targetPeer = this.getAuthenticatedSockets().find(
      (p) =>
        p.att.fp === targetFp &&
        (normalizeHarborZone(p.att.zn) ?? "outdoors") === session.zone,
    );
    if (!targetPeer) {
      this.sendJson(ws, { t: "error", code: "target_not_in_zone", target_fp: targetFp });
      return;
    }

    this.ctx.storage.sql.exec("DELETE FROM harbor_table_invites WHERE expires_ms <= ?", now);
    this.ctx.storage.sql.exec(
      `INSERT INTO harbor_table_invites (table_id, target_fp, from_fp, created_ms, expires_ms)
       VALUES (?, ?, ?, ?, ?)
       ON CONFLICT(table_id, target_fp) DO UPDATE SET
         from_fp = excluded.from_fp,
         created_ms = excluded.created_ms,
         expires_ms = excluded.expires_ms`,
      session.table_id,
      targetFp,
      att.fp,
      now,
      now + TABLE_INVITE_TTL_MS,
    );

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.sendJson(ws, {
      t: "table_invite_ack",
      table_id: session.table_id,
      target_fp: targetFp,
    });
    this.sendJson(targetPeer.ws, {
      t: "table_invited",
      table_id: session.table_id,
      from_fp: att.fp,
      from_name: att.nm,
      table: buildPublicSummary(session),
    });
    this.maybeScheduleThrottledLobbyReport(now);
  }

  private handleTableAction(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): void {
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
        action: "table_action",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const tableId = sanitizeIdToken(msg.table_id, 64);
    const reqId = typeof msg.req_id === "string" ? msg.req_id : "";
    if (!tableId) {
      this.sendJson(ws, { t: "error", code: "invalid_table_id" });
      return;
    }

    const session = this.loadTableSession(tableId);
    if (!session) {
      this.sendJson(ws, { t: "error", code: "table_not_found", table_id: tableId });
      return;
    }

    const playerZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    if (session.zone !== playerZone) {
      this.sendJson(ws, {
        t: "table_action_ack",
        table_id: tableId,
        req_id: reqId,
        ok: false,
        error: "wrong_zone",
        rev: session.rev,
      });
      return;
    }

    if (!session.seats.some((s) => s.fp_id === att.fp)) {
      const isSpec = session.spectators.some((sp) => sp.fp_id === att.fp);
      this.sendJson(ws, {
        t: "table_action_ack",
        table_id: tableId,
        req_id: reqId,
        ok: false,
        error: isSpec ? "spectator_cannot_act" : "not_seated",
        rev: session.rev,
      });
      return;
    }

    const actionInput: TabletopActionInput = {
      op: typeof msg.op === "string" ? msg.op : "",
      req_id: reqId,
      expected_rev: typeof msg.expected_rev === "number" ? msg.expected_rev : -1,
      ...(typeof msg.control_gen === "number" ? { control_gen: msg.control_gen } : {}),
      ...(typeof msg.piece_id === "string" ? { piece_id: msg.piece_id } : {}),
      ...(typeof msg.piece_uid === "string" ? { piece_uid: msg.piece_uid } : {}),
      ...(typeof msg.template_id === "string" ? { template_id: msg.template_id } : {}),
      ...(typeof msg.to_stop_id === "string" ? { to_stop_id: msg.to_stop_id } : {}),
      ...(typeof msg.to_stop === "string" ? { to_stop: msg.to_stop } : {}),
      ...(typeof msg.stop_id === "string" ? { stop_id: msg.stop_id } : {}),
      ...(typeof msg.skill_id === "string" ? { skill_id: msg.skill_id } : {}),
      ...(typeof msg.target_id === "string" ? { target_id: msg.target_id } : {}),
      ...(typeof msg.target_piece_id === "string" ? { target_piece_id: msg.target_piece_id } : {}),
      ...(typeof msg.target_stop_id === "string" ? { target_stop_id: msg.target_stop_id } : {}),
      ...(typeof msg.target_seat_id === "number" ? { target_seat_id: msg.target_seat_id } : {}),
      ...(typeof msg.target_seat === "string" || typeof msg.target_seat === "number"
        ? { target_seat: msg.target_seat }
        : {}),
      ...(typeof msg.card_uid === "string" ? { card_uid: msg.card_uid } : {}),
      ...(typeof msg.deck_id === "string" ? { deck_id: msg.deck_id } : {}),
      ...(typeof msg.count === "number" ? { count: msg.count } : {}),
      ...(typeof msg.die_id === "string" ? { die_id: msg.die_id } : {}),
      ...(typeof msg.answer === "string" ? { answer: msg.answer } : {}),
      ...(typeof msg.text === "string" ? { text: msg.text } : {}),
      ...(typeof msg.reveal === "boolean" ? { reveal: msg.reveal } : {}),
      ...(typeof msg.face_up === "boolean" ? { face_up: msg.face_up } : {}),
      ...(typeof msg.include_discard === "boolean" ? { include_discard: msg.include_discard } : {}),
      ...(typeof msg.tag === "string" ? { tag: msg.tag } : {}),
      ...(typeof msg.attr === "string" ? { attr: msg.attr } : {}),
      ...(typeof msg.var === "string" ? { var: msg.var } : {}),
      ...(typeof msg.key === "string" ? { key: msg.key } : {}),
      ...(typeof msg.value === "number" ||
      typeof msg.value === "string" ||
      typeof msg.value === "boolean"
        ? { value: msg.value }
        : {}),
      ...(typeof msg.delta === "number" ? { delta: msg.delta } : {}),
      ...(typeof msg.seat_id === "number" || typeof msg.seat_id === "string"
        ? { seat_id: msg.seat_id }
        : {}),
      ...(msg.owner_seat_id === null || typeof msg.owner_seat_id === "number"
        ? { owner_seat_id: msg.owner_seat_id }
        : {}),
      ...(typeof msg.owner_seat === "string" || typeof msg.owner_seat === "number"
        ? { owner_seat: msg.owner_seat }
        : {}),
      ...(typeof msg.x === "number" ? { x: msg.x } : {}),
      ...(typeof msg.y === "number" ? { y: msg.y } : {}),
      ...(typeof msg.z === "number" ? { z: msg.z } : {}),
      ...(msg.attrs && typeof msg.attrs === "object" && !Array.isArray(msg.attrs)
        ? { attrs: msg.attrs as Record<string, number | string | boolean> }
        : {}),
      ...(msg.attrs_override &&
      typeof msg.attrs_override === "object" &&
      !Array.isArray(msg.attrs_override)
        ? { attrs_override: msg.attrs_override as Record<string, number | string | boolean> }
        : {}),
    };

    const res = applyTabletopAction(session, att.fp, actionInput, { nowMs: now });
    if (!res.ok) {
      this.sendJson(ws, {
        t: "table_action_ack",
        table_id: tableId,
        req_id: reqId,
        ok: false,
        error: res.error,
        rev: res.rev,
        state_rev: res.state_rev,
        ...(res.message ? { message: res.message } : {}),
      });
      return;
    }

    if (!res.idempotent_replay) {
      this.saveTableSession(session);
    }

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);

    this.sendJson(ws, {
      t: "table_action_ack",
      table_id: tableId,
      req_id: reqId,
      ok: true,
      rev: res.rev,
      state_rev: res.state_rev,
      replayed: Boolean(res.replayed),
      idempotent_replay: Boolean(res.idempotent_replay),
      ...(res.result_summary ? { result_summary: res.result_summary } : {}),
    });

    if (res.idempotent_replay) {
      this.sendJson(ws, { t: "table_view", view: buildViewFor(session, att.fp) });
    } else {
      this.broadcastToZone(session.zone, {
        t: "table_updated",
        table: buildPublicSummary(session),
      });
      this.pushTableViewsToMembers(session);
    }
    this.maybeScheduleThrottledLobbyReport(now);
  }

  private handleTableWorldEvt(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): void {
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
        action: "table_world_evt",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    if (!isWhitelistedWorldEvent(msg.evt_type)) {
      this.sendJson(ws, { t: "error", code: "invalid_world_event" });
      return;
    }
    const evtType = msg.evt_type;

    // Strictly whitelist world payload keys; NEVER accept or forward earshot chat text!
    const rawPayload =
      msg.payload && typeof msg.payload === "object" && !Array.isArray(msg.payload)
        ? (msg.payload as Record<string, unknown>)
        : {};
    const cleanPayload: Record<string, unknown> = {
      actor_fp: att.fp,
    };
    if (typeof rawPayload.weather === "string") cleanPayload.weather = rawPayload.weather;
    if (typeof rawPayload.time_phase === "string") cleanPayload.time_phase = rawPayload.time_phase;
    if (typeof rawPayload.phase === "string") cleanPayload.phase = rawPayload.phase;
    if (typeof rawPayload.tide === "string") cleanPayload.tide = rawPayload.tide;
    if (typeof rawPayload.wind === "number") cleanPayload.wind = rawPayload.wind;
    if (typeof rawPayload.emote === "string") cleanPayload.emote = rawPayload.emote;
    if (typeof rawPayload.action === "string") cleanPayload.action = rawPayload.action;
    if (typeof rawPayload.value === "string" || typeof rawPayload.value === "number") {
      cleanPayload.value = rawPayload.value;
    }

    const playerZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    const reqTableId = typeof msg.table_id === "string" ? sanitizeIdToken(msg.table_id, 64) : "";

    let targets: TabletopSessionState[];
    if (reqTableId) {
      const s = this.loadTableSession(reqTableId);
      if (!s) {
        this.sendJson(ws, { t: "error", code: "table_not_found", table_id: reqTableId });
        return;
      }
      if (s.zone !== playerZone) {
        this.sendJson(ws, { t: "error", code: "wrong_zone", table_id: reqTableId });
        return;
      }
      if (!s.seats.some((seat) => seat.fp_id === att.fp)) {
        this.sendJson(ws, { t: "error", code: "not_seated", table_id: reqTableId });
        return;
      }
      targets = [s];
    } else {
      targets = this.loadZoneTableSessions(playerZone).filter(
        (s) => s.status === "playing" && s.seats.some((seat) => seat.fp_id === att.fp),
      );
    }

    for (const session of targets) {
      const res = applyTabletopWorldEvent(session, evtType, cleanPayload, { nowMs: now });
      if (!res.ok) {
        this.sendJson(ws, { t: "error", code: res.error, table_id: session.table_id });
        continue;
      }
      if (res.changed) {
        this.saveTableSession(session);
        this.broadcastToZone(session.zone, {
          t: "table_updated",
          table: buildPublicSummary(session),
        });
        this.pushTableViewsToMembers(session);
      }
    }

    att.act_ms = now;
    serializeAttachmentChecked(ws, att);
    this.maybeScheduleThrottledLobbyReport(now);
  }

  private handleTableSync(
    ws: WebSocket,
    att: WsAttachment,
    msg: Record<string, unknown>,
  ): void {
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
        action: "table_sync",
        retry_after_ms: limit.retryAfterMs,
      });
      return;
    }

    const playerZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";
    const zoneSessions = this.loadZoneTableSessions(playerZone);
    this.sendJson(ws, {
      t: "table_list",
      zone: playerZone,
      tables: zoneSessions.map((s) => buildPublicSummary(s)),
    });

    const reqTableId = typeof msg.table_id === "string" ? sanitizeIdToken(msg.table_id, 64) : "";
    if (reqTableId) {
      const target = zoneSessions.find((s) => s.table_id === reqTableId);
      if (!target) {
        this.sendJson(ws, { t: "error", code: "table_not_found", table_id: reqTableId });
        return;
      }
      this.sendJson(ws, { t: "table_view", view: buildViewFor(target, att.fp) });
      return;
    }

    for (const session of zoneSessions) {
      const inTable =
        session.seats.some((s) => s.fp_id === att.fp) ||
        session.spectators.some((sp) => sp.fp_id === att.fp);
      if (inTable) {
        this.sendJson(ws, { t: "table_view", view: buildViewFor(session, att.fp) });
      }
    }
  }

  private async handleBye(ws: WebSocket, att: WsAttachment): Promise<void> {
    const fpId = att.fp;
    this.closedSockets.add(ws);

    // Clear attachment fp before closing so webSocketClose does NOT create a grace session
    att.fp = "";
    try {
      serializeAttachmentChecked(ws, att);
    } catch {
      // Ignore if socket already closing
    }

    this.ctx.storage.sql.exec("DELETE FROM grace_sessions WHERE fp_id = ?", fpId);
    const purged = this.purgeOwnerAssets(fpId);
    this.purgePlayerTables(fpId, undefined, "player_left");
    this.clearRateBucketsForFp(fpId);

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
    await this.syncNextAlarm();
  }

  private async handleUnexpectedDisconnect(ws: WebSocket): Promise<void> {
    if (this.closedSockets.has(ws)) {
      return;
    }
    this.closedSockets.add(ws);

    const att = this.readAttachment(ws);
    if (!att || !att.fp || att.recovery || this.home?.data.closed) {
      await this.syncNextAlarm();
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
    if (this.getAuthenticatedSockets().some((s) => s.ws !== ws && s.att.fp === fpId)) {
      await this.syncNextAlarm();
      return;
    }

    const now = this.nowFn();
    const graceUntil = now + this.getGraceTtlMs();
    if (this.home && fpId === this.home.data.host_fp) {
      this.home.data.expires = graceUntil;
      this.home.save("expires");
    }

    const graceZone: HarborZone = normalizeHarborZone(att.zn) ?? "outdoors";

    this.ctx.storage.sql.exec(
      `INSERT INTO grace_sessions
        (fp_id, name, home, title, is_lake, appearance_hash, profile_json, zone, cx, cz, seat_uid, umbrella_id, held_tool, grace_until_ms)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(fp_id) DO UPDATE SET
         name = excluded.name,
         home = excluded.home,
         title = excluded.title,
         is_lake = excluded.is_lake,
         appearance_hash = excluded.appearance_hash,
         profile_json = excluded.profile_json,
         zone = excluded.zone,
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
      graceZone,
      att.cx,
      att.cz,
      att.st,
      att.um,
      att.tl_id,
      graceUntil,
    );

    // P3-3: Broadcast peer_grace & enqueue LobbyDO report synchronously BEFORE awaiting syncNextAlarm()
    // so there is zero await race window between DB write, broadcast, and coalesced lobby state.
    if (this.activeTableCount > 0) {
      this.markPlayerTablesGrace(fpId, true, now);
    }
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

    await this.syncNextAlarm();
  }

  async webSocketClose(
    ws: WebSocket,
    _code: number,
    _reason: string,
    _wasClean: boolean,
  ): Promise<void> {
    await this.handleUnexpectedDisconnect(ws);
  }

  async webSocketError(ws: WebSocket, _error: unknown): Promise<void> {
    await this.handleUnexpectedDisconnect(ws);
  }

  async alarm(): Promise<void> {
    const now = this.nowFn();

    // 1. Sweep expired zombie unauthenticated sockets
    this.sweepExpiredUnauthSockets(now);

    // 2. Clean expired SQLite used_nonces
    this.ctx.storage.sql.exec("DELETE FROM used_nonces WHERE expires_ms < ?", now);

    if (this.homeExpired(now)) return this.closeHome("host_timeout");

    // 3. Expire overdue grace sessions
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
      this.purgePlayerTables(fpId, undefined, "grace_expired");
      this.clearRateBucketsForFp(fpId);
      this.broadcastAuthenticated({
        t: "peer_left",
        fp_id: fpId,
        removed_furn_uids: purged.removedFurnUids,
        removed_drop_uids: purged.removedDropUids,
      });
    }

    if (this.activeTableCount > 0) {
      this.ctx.storage.sql.exec("DELETE FROM harbor_table_invites WHERE expires_ms <= ?", now);
    }

    // 4. Refresh LobbyDO on grace expiry OR periodic 5-min occupied room keepalive heartbeat
    const { count } = this.computeRoomCounts(now);
    const heartbeatDue =
      count > 0 &&
      (this.lastLobbyReportMs === 0 ||
        now - this.lastLobbyReportMs >= this.lobbyHeartbeatIntervalMs - 1000);

    if (expiredFpIds.length > 0 || heartbeatDue) {
      await this.scheduleReportToLobby(
        expiredFpIds.length > 0 ? { remove: expiredFpIds } : undefined,
      ).catch(() => {});
    }

    // 5. Reschedule next earliest alarm (or deleteAlarm() when completely idle!)
    await this.syncNextAlarm();
  }
}
