export interface Env {
  LOBBY: DurableObjectNamespace;
  ROOM: DurableObjectNamespace;
  MAX_CONNS_PER_IP?: string;
  ALLOW_LOCAL_MULTI_CLIENT?: string;
  GRACE_TTL_MS?: string;
  ACTIVE_WINDOW_MS?: string;
  HARBOR_HARD_CAP?: string;
  HARBOR_AUTO_SOFT_CAP?: string;
}

export const DEFAULT_HARBOR_HARD_CAP = 24;
export const DEFAULT_HARBOR_AUTO_SOFT_CAP = 18;
export const MIN_HARBOR_HARD_CAP = 2;
export const MAX_HARBOR_HARD_CAP = 99;
// Kept as default-value exports for compatibility; LobbyDO & RoomDO resolve runtime caps via resolveHarborCaps(env).
export const HARBOR_HARD_CAP = DEFAULT_HARBOR_HARD_CAP;
export const HARBOR_AUTO_SOFT_CAP = DEFAULT_HARBOR_AUTO_SOFT_CAP;
export const HARBOR_MIN_CHANNEL_ID = 1;
export const HARBOR_MAX_CHANNEL_ID = 99;

export const DEFAULT_PHOTO_CUE_COOLDOWN_MS = 8_000;
export const PHOTO_COUNTDOWN_LEAD_MS = 3_200;

function parseOptionalEnvInt(raw: string | undefined): number | null {
  if (typeof raw !== "string") {
    return null;
  }
  const trimmed = raw.trim();
  if (!/^[+-]?\d+$/.test(trimmed)) {
    return null;
  }
  const parsed = Number.parseInt(trimmed, 10);
  return Number.isFinite(parsed) ? parsed : null;
}

export function defaultSoftCapForHardCap(hardCap: number): number {
  if (hardCap === DEFAULT_HARBOR_HARD_CAP) {
    return DEFAULT_HARBOR_AUTO_SOFT_CAP;
  }
  return Math.max(1, Math.min(hardCap, Math.round(hardCap * 0.75)));
}

export function resolveHarborCaps(env?: Partial<Env>): { hardCap: number; softCap: number } {
  const rawHard = parseOptionalEnvInt(env?.HARBOR_HARD_CAP);
  const hardCap =
    rawHard === null
      ? DEFAULT_HARBOR_HARD_CAP
      : Math.max(MIN_HARBOR_HARD_CAP, Math.min(MAX_HARBOR_HARD_CAP, rawHard));

  const rawSoftEnv =
    typeof env?.HARBOR_AUTO_SOFT_CAP === "string" ? env.HARBOR_AUTO_SOFT_CAP.trim() : "";
  const isAutoSoft = rawSoftEnv === "" || rawSoftEnv.toLowerCase() === "auto";
  const rawSoft = isAutoSoft ? null : parseOptionalEnvInt(rawSoftEnv);
  const softCap =
    rawSoft === null
      ? defaultSoftCapForHardCap(hardCap)
      : Math.max(1, Math.min(hardCap, rawSoft));

  return { hardCap, softCap };
}

export const HARBOR_UTC_OFFSET_SEC = 28_800; // UTC+8
export const HARBOR_WEATHER_SEED = 20261225;

export const DEFAULT_GRACE_TTL_MS = 50_000;
export const DEFAULT_ACTIVE_WINDOW_MS = 300_000; // 5 min
export const DEFAULT_MAX_CONNS_PER_IP = 4;

export const MAX_ATTACHMENT_BYTES = 1800; // Strictly below 2048-byte Hibernation limit
export const MAX_SAY_LENGTH = 100;
export const MAX_FURN_PER_PLAYER = 2;
export const MAX_DROPS_PER_PLAYER = 5;
export const MAX_ROOM_GROUND_DROPS = 96;
export const MAX_ITEM_JSON_BYTES = 4096;
export const MAX_BLOB_BYTES = 24_576; // 24 KB
export const MAX_MATCH_BODY_BYTES = 4096;
export const MAX_TABLES_PER_ROOM = 8;
export const MAX_TABLES_PER_HOST = 1;
export const MAX_TABLE_SPECTATORS = 16;
export const MAX_TABLE_BUNDLE_HASHES = 4;
export const MAX_TABLE_PLAYERS = 8;
export const AUTH_HANDSHAKE_TIMEOUT_MS = 10_000;
export const DEFAULT_LOBBY_HEARTBEAT_MS = 5 * 60 * 1000; // 5 minutes
export const DEFAULT_LOBBY_ACTIVE_THROTTLE_MS = 3 * 60 * 1000; // 3 minutes

export const SHA256_HEX_RE = /^[0-9a-f]{64}$/;
export const FP_ID_RE = /^hb_[0-9a-f]{16}$/;
export const PASSCODE_RE = /^[A-Z0-9_-]{3,20}$/;
export const PUBLIC_ROOM_ID_RE = /^pub-([1-9][0-9]?)$/;
export const PRIVATE_ROOM_ID_RE = /^code-([A-Z0-9_-]{3,20})$/;

export const PING_REQUEST_FRAME = '{"t":"ping"}';
export const PONG_RESPONSE_FRAME = '{"t":"pong"}';

export const HOME_CAP = 9;
export const HOME_ROOM_RE = /^home-([A-Z0-9]{6,8})$/;

export interface ParsedRoomMeta {
  room_kind?: "homestead";
  room_id: string;
  display_label: string;
  is_private: boolean;
  channel_id: number | null;
  passcode: string | null;
}

export function parseRoomId(rawRoomId: string): ParsedRoomMeta | null {
  const pubMatch = PUBLIC_ROOM_ID_RE.exec(rawRoomId);
  if (pubMatch && pubMatch[1]) {
    const channelId = Number.parseInt(pubMatch[1], 10);
    if (channelId >= HARBOR_MIN_CHANNEL_ID && channelId <= HARBOR_MAX_CHANNEL_ID) {
      return {
        room_id: `pub-${channelId}`,
        display_label: `公共 ${channelId} 线`,
        is_private: false,
        channel_id: channelId,
        passcode: null,
      };
    }
    return null;
  }

  const code = HOME_ROOM_RE.exec(rawRoomId)?.[1];
  if (code) {
    return { room_kind: "homestead", room_id: rawRoomId, display_label: `家园 ${code}`,
      is_private: true, channel_id: null, passcode: code };
  }

  const privMatch = PRIVATE_ROOM_ID_RE.exec(rawRoomId);
  if (privMatch && privMatch[1]) {
    const code = privMatch[1];
    return {
      room_id: `code-${code}`,
      display_label: `暗号 ${code}`,
      is_private: true,
      channel_id: null,
      passcode: code,
    };
  }

  return null;
}

export type CompactProfileMap = Record<string, string | number | boolean>;

export type HarborZone = "outdoors" | "cafe" | "cafe_shop"
  | `home:${"main" | "left" | "right" | "back" | "upstairs" | "basement"}`
  | `cabin:${"main" | "left" | "clothes" | "right" | "upstairs"}`;

export function normalizeHarborZone(raw: unknown): HarborZone | null {
  if (typeof raw === "string" && /^(?:cafe_shop|home:(?:main|left|right|back|upstairs|basement)|cabin:(?:main|left|right|clothes|upstairs))$/.test(raw)) {
    return raw as HarborZone;
  }
  if (raw === "outdoors" || raw === "cafe") {
    return raw;
  }
  return null;
}

/**
 * Compact WebSocket hibernation attachment (strictly < 1800 UTF-8 bytes).
 */
export interface WsAttachment {
  recovery?: boolean;
  fp: string;
  nm: string;
  hm: string;
  tl: string;
  lk: boolean;
  ah: string;
  pf: CompactProfileMap;
  zn: HarborZone;
  cx: number;
  cz: number;
  tx: number;
  tz: number;
  st: string;
  um: string;
  tl_id: string;
  ip: string;
  act_ms: number;
}

export interface PeerWireState {
  fp_id: string;
  name: string;
  home: string;
  title: string;
  is_lake: boolean;
  appearance_hash: string;
  profile: CompactProfileMap;
  zone: HarborZone;
  cx: number;
  cz: number;
  tx: number;
  tz: number;
  seat_uid: string;
  umbrella_id: string;
  held_tool: string;
  active_ms: number;
  in_grace?: boolean;
  grace_until_ms?: number;
}

export interface PlacedFurniture {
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

export function safeDecodeURIComponent(raw: string): string | null {
  try {
    return decodeURIComponent(raw);
  } catch {
    return null;
  }
}

/**
 * Only trust Cloudflare's authoritative CF-Connecting-IP header.
 * Never trust spoofable X-Forwarded-For / X-Real-IP headers.
 */
export function extractClientIp(request: Request): string {
  const cfIp = request.headers.get("CF-Connecting-IP")?.trim();
  if (cfIp) {
    return cfIp.slice(0, 45);
  }
  return "127.0.0.1";
}

export async function readBodyWithLimit(
  request: Request,
  maxBytes: number,
): Promise<{ ok: true; bytes: Uint8Array } | { ok: false; code: "too_large" }> {
  const contentLengthHeader = request.headers.get("Content-Length");
  if (contentLengthHeader) {
    const declaredLen = Number.parseInt(contentLengthHeader, 10);
    if (Number.isFinite(declaredLen) && declaredLen > maxBytes) {
      return { ok: false, code: "too_large" };
    }
  }

  if (!request.body) {
    return { ok: true, bytes: new Uint8Array(0) };
  }

  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;

  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) {
        break;
      }
      if (!value || value.byteLength === 0) {
        continue;
      }
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => {});
        return { ok: false, code: "too_large" };
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }

  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return { ok: true, bytes: out };
}

export type TabletopLicense = "play_only" | "allow_copy" | "allow_remix";
export type TabletopPlayMode = "free" | "rules";
export type TabletopSourceKind = "pocket" | "furniture";
export type TabletopTableStatus = "lobby" | "playing" | "ended";

export const TABLETOP_LICENSES: readonly TabletopLicense[] = [
  "play_only",
  "allow_copy",
  "allow_remix",
] as const;

export const TABLETOP_PLAY_MODES: readonly TabletopPlayMode[] = ["free", "rules"] as const;

export const TABLETOP_SOURCE_KINDS: readonly TabletopSourceKind[] = [
  "pocket",
  "furniture",
] as const;

export function normalizeTabletopLicense(raw: unknown): TabletopLicense | null {
  if (raw === "play_only" || raw === "allow_copy" || raw === "allow_remix") {
    return raw;
  }
  return null;
}

export function normalizeTabletopPlayMode(raw: unknown): TabletopPlayMode | null {
  if (raw === "free" || raw === "rules") {
    return raw;
  }
  return null;
}

export function normalizeTabletopSourceKind(raw: unknown): TabletopSourceKind | null {
  if (raw === "pocket" || raw === "furniture") {
    return raw;
  }
  return null;
}

export interface TabletopBoxRef {
  box_id: string;
  box_version_hash: string;
  manifest_hash: string;
  source_manifest_hash?: string;
  sketch_bundle_hashes: string[];
  layout_bundle_hashes: string[];
  title: string;
  license: TabletopLicense;
  original_author_fp: string;
  original_author_name: string;
  appearance_bp_hash: string;
}

export interface TabletopSeatSummary {
  seat_id: number;
  fp_id: string;
  name: string;
  connected: boolean;
  in_grace: boolean;
}

export interface TabletopPublicSummary {
  table_id: string;
  host_fp: string;
  host_name: string;
  zone: HarborZone;
  source_kind: TabletopSourceKind;
  furn_uid: string;
  box_id: string;
  box_version_hash: string;
  manifest_hash: string;
  sketch_bundle_hashes: string[];
  layout_bundle_hashes: string[];
  title: string;
  game_id: string;
  game_title: string;
  play_mode: TabletopPlayMode;
  license: TabletopLicense;
  status: TabletopTableStatus;
  rev: number;
  player_count: number;
  max_players: number;
  min_players: number;
  spectator_count: number;
  seats: TabletopSeatSummary[];
  updated_ms: number;
}

export interface DropItemPayload {
  id: string;
  qty: number;
  name?: string;
  category?: string;
  bp_hash?: string;
  variant?: string;
  meta?: Record<string, unknown>;
}

export interface GroundDrop {
  drop_uid: string;
  client_drop_id: string;
  owner_fp: string;
  owner_name: string;
  owner_home: string;
  item: DropItemPayload;
  gx: number;
  gz: number;
  dropped_ms: number;
}

export interface ChannelInfo {
  channel_id: number;
  room_id: string;
  display_label: string;
  count: number;
  active_count: number;
  cap: number;
  soft_cap: number;
}

export interface MatchRequestBody {
  mode?: "auto" | "channel" | "passcode" | "home";
  channel_id?: number;
  passcode?: string;
  fp_id?: string;
}

export interface MatchResponseBody {
  ok: true;
  room_id: string;
  display_label: string;
  is_private: boolean;
  channel_id?: number;
  passcode?: string;
  count: number;
  active_count: number;
  cap: number;
  soft_cap: number;
  resumed_hint?: boolean;
  ws_path: string;
}

export interface LobbyReportBody {
  room_id: string;
  channel_id: number | null;
  is_private: boolean;
  display_label: string;
  count: number;
  active_count: number;
  grace_updates?: {
    upsert?: Array<{ fp_id: string; grace_until_ms: number }>;
    remove?: string[];
  };
}

export const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, If-None-Match",
};

export function jsonResponse(
  body: unknown,
  status = 200,
  extraHeaders?: Record<string, string>,
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...CORS_HEADERS,
      ...(extraHeaders ?? {}),
    },
  });
}

export function attachmentToPeerWire(
  att: WsAttachment,
  extras?: { in_grace?: boolean; grace_until_ms?: number },
): PeerWireState {
  const peer: PeerWireState = {
    fp_id: att.fp,
    name: att.nm,
    home: att.hm,
    title: att.tl,
    is_lake: att.lk,
    appearance_hash: att.ah,
    profile: att.pf,
    zone: normalizeHarborZone(att.zn) ?? "outdoors",
    cx: att.cx,
    cz: att.cz,
    tx: att.tx,
    tz: att.tz,
    seat_uid: att.st,
    umbrella_id: att.um,
    held_tool: att.tl_id,
    active_ms: att.act_ms,
  };
  if (extras?.in_grace) {
    peer.in_grace = true;
    if (extras.grace_until_ms !== undefined) {
      peer.grace_until_ms = extras.grace_until_ms;
    }
  }
  return peer;
}
