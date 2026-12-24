export interface Env {
  LOBBY: DurableObjectNamespace;
  ROOM: DurableObjectNamespace;
  MAX_CONNS_PER_IP?: string;
  ALLOW_LOCAL_MULTI_CLIENT?: string;
  GRACE_TTL_MS?: string;
  ACTIVE_WINDOW_MS?: string;
}

export const HARBOR_HARD_CAP = 24;
export const HARBOR_AUTO_SOFT_CAP = 18;
export const HARBOR_MIN_CHANNEL_ID = 1;
export const HARBOR_MAX_CHANNEL_ID = 99;

export const HARBOR_UTC_OFFSET_SEC = 28_800; // UTC+8
export const HARBOR_WEATHER_SEED = 20261225;

export const DEFAULT_GRACE_TTL_MS = 50_000;
export const DEFAULT_ACTIVE_WINDOW_MS = 300_000; // 5 min
export const DEFAULT_MAX_CONNS_PER_IP = 4;

export const MAX_ATTACHMENT_BYTES = 1800; // Strictly below 2048-byte Hibernation limit
export const MAX_SAY_LENGTH = 100;
export const MAX_FURN_PER_PLAYER = 2;
export const MAX_DROPS_PER_PLAYER = 5;
export const MAX_ITEM_JSON_BYTES = 4096;
export const MAX_BLOB_BYTES = 24_576; // 24 KB

export const SHA256_HEX_RE = /^[0-9a-f]{64}$/;
export const FP_ID_RE = /^hb_[0-9a-f]{16}$/;
export const PASSCODE_RE = /^[A-Z0-9_-]{3,20}$/;
export const PUBLIC_ROOM_ID_RE = /^pub-([1-9][0-9]?)$/;
export const PRIVATE_ROOM_ID_RE = /^code-([A-Z0-9_-]{3,20})$/;

export const PING_REQUEST_FRAME = '{"t":"ping"}';
export const PONG_RESPONSE_FRAME = '{"t":"pong"}';

export interface ParsedRoomMeta {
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

/**
 * Compact WebSocket hibernation attachment (strictly < 1800 UTF-8 bytes).
 */
export interface WsAttachment {
  fp: string;
  nm: string;
  hm: string;
  tl: string;
  lk: boolean;
  ah: string;
  pf: CompactProfileMap;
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

export interface DropItemPayload {
  id: string;
  qty?: number;
  category?: string;
  meta?: Record<string, unknown>;
  [key: string]: unknown;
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
}

export interface MatchRequestBody {
  mode?: "auto" | "channel" | "passcode";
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
