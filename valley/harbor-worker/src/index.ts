import { handleBlobGet, handleBlobPut } from "./blobs";
import { LobbyDO } from "./lobby_do";
import {
  CORS_HEADERS,
  type Env,
  HARBOR_UTC_OFFSET_SEC,
  HARBOR_WEATHER_SEED,
  MAX_MATCH_BODY_BYTES,
  jsonResponse,
  parseRoomId,
  readBodyWithLimit,
  safeDecodeURIComponent,
} from "./protocol";
import { RoomDO } from "./room_do";

export { LobbyDO, RoomDO };

const LOBBY_SINGLETON_NAME = "global-lobby";

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname;

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (request.method === "GET" && (path === "/health" || path === "/")) {
      return jsonResponse({
        ok: true,
        service: "maivalley-harbor",
        utc_ms: Date.now(),
        utc_offset_sec: HARBOR_UTC_OFFSET_SEC,
        weather_seed: HARBOR_WEATHER_SEED,
      });
    }

    if (request.method === "POST" && (path === "/match" || path === "/host_open" || path === "/blobs/missing")) {
      const readRes = await readBodyWithLimit(request, MAX_MATCH_BODY_BYTES);
      if (!readRes.ok) {
        return jsonResponse(
          { ok: false, error: "payload_too_large", max_bytes: MAX_MATCH_BODY_BYTES },
          413,
        );
      }
      const lobby = env.LOBBY.get(env.LOBBY.idFromName(LOBBY_SINGLETON_NAME));
      return lobby.fetch(`https://lobby.internal${path}`, {
        method: "POST",
        headers: { "Content-Type": request.headers.get("Content-Type") ?? "application/json" },
        body: readRes.bytes.byteLength > 0 ? readRes.bytes : null,
      });
    }

    if (request.method === "GET" && path === "/channels") {
      const lobby = env.LOBBY.get(env.LOBBY.idFromName(LOBBY_SINGLETON_NAME));
      return lobby.fetch("https://lobby.internal/channels", {
        method: "GET",
      });
    }

    if (path.startsWith("/blob/")) {
      const hash = path.slice("/blob/".length);
      if (request.method === "PUT") {
        return handleBlobPut(hash, request, env, ctx);
      }
      if (request.method === "GET") {
        return handleBlobGet(hash, request, env, ctx);
      }
      return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
    }

    if (path.startsWith("/ws/")) {
      const rawRoomId = safeDecodeURIComponent(path.slice("/ws/".length));
      if (rawRoomId === null) {
        return jsonResponse({ ok: false, error: "invalid_room_id" }, 400);
      }
      const parsed = parseRoomId(rawRoomId);
      if (!parsed) {
        return jsonResponse({ ok: false, error: "invalid_room_id" }, 400);
      }

      const roomStub = env.ROOM.get(env.ROOM.idFromName(parsed.room_id));
      const headers = new Headers(request.headers);
      headers.set("x-harbor-room-id", parsed.room_id);

      const forwardReq = new Request(request, { headers });
      return roomStub.fetch(forwardReq);
    }

    return jsonResponse({ ok: false, error: "not_found" }, 404);
  },
} satisfies ExportedHandler<Env>;
