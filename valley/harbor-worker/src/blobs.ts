import { sha256Hex } from "./crypto";
import {
  CORS_HEADERS,
  type Env,
  MAX_BLOB_BYTES,
  SHA256_HEX_RE,
  jsonResponse,
} from "./protocol";

const BLOB_CACHE_CONTROL = "public, max-age=604800, immutable";
const LOBBY_SINGLETON_NAME = "global-lobby";

function getDefaultCache(): Cache | null {
  try {
    const cacheStorage = (globalThis as unknown as { caches?: { default?: Cache } }).caches;
    return cacheStorage?.default ?? null;
  } catch {
    return null;
  }
}

function makeBlobCacheKey(hash: string): Request {
  return new Request(`https://harbor-blob-cache.internal/blob/${hash}`, {
    method: "GET",
  });
}

function getLobbyStub(env: Env): DurableObjectStub {
  return env.LOBBY.get(env.LOBBY.idFromName(LOBBY_SINGLETON_NAME));
}

function matchesIfNoneMatch(request: Request, hash: string): boolean {
  const inm = request.headers.get("If-None-Match");
  if (!inm) {
    return false;
  }
  const trimmed = inm.trim();
  return trimmed === `"${hash}"` || trimmed === hash || trimmed === `W/"${hash}"`;
}

export async function handleBlobPut(
  hash: string,
  request: Request,
  env: Env,
  ctx?: ExecutionContext,
): Promise<Response> {
  if (!SHA256_HEX_RE.test(hash)) {
    return jsonResponse({ ok: false, error: "invalid_hash" }, 400);
  }

  const contentLengthHeader = request.headers.get("Content-Length");
  if (contentLengthHeader) {
    const declaredLen = Number.parseInt(contentLengthHeader, 10);
    if (Number.isFinite(declaredLen) && declaredLen > MAX_BLOB_BYTES) {
      return jsonResponse(
        { ok: false, error: "blob_too_large", max_bytes: MAX_BLOB_BYTES },
        413,
      );
    }
  }

  const rawBuf = await request.arrayBuffer();
  const bytes = new Uint8Array(rawBuf);

  if (bytes.byteLength === 0) {
    return jsonResponse({ ok: false, error: "empty_body" }, 400);
  }
  if (bytes.byteLength > MAX_BLOB_BYTES) {
    return jsonResponse(
      { ok: false, error: "blob_too_large", max_bytes: MAX_BLOB_BYTES },
      413,
    );
  }

  const computed = await sha256Hex(bytes);
  if (computed !== hash) {
    return jsonResponse(
      { ok: false, error: "hash_mismatch", expected: hash, computed },
      400,
    );
  }

  let bodyText: string;
  try {
    bodyText = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    JSON.parse(bodyText);
  } catch {
    return jsonResponse({ ok: false, error: "invalid_json" }, 400);
  }

  const lobby = getLobbyStub(env);
  const storeResp = await lobby.fetch(`https://lobby.internal/internal/blobs/${hash}`, {
    method: "PUT",
    headers: { "Content-Type": "application/json; charset=utf-8" },
    body: bodyText,
  });

  if (!storeResp.ok) {
    return jsonResponse({ ok: false, error: "blob_store_failed" }, 500);
  }

  const cache = getDefaultCache();
  if (cache) {
    const cacheResp = new Response(bodyText, {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": BLOB_CACHE_CONTROL,
        ETag: `"${hash}"`,
        ...CORS_HEADERS,
      },
    });
    const putPromise = cache.put(makeBlobCacheKey(hash), cacheResp).catch(() => {});
    if (ctx) {
      ctx.waitUntil(putPromise);
    } else {
      await putPromise;
    }
  }

  return jsonResponse(
    { ok: true, hash, bytes: bytes.byteLength },
    200,
    {
      "Cache-Control": BLOB_CACHE_CONTROL,
      ETag: `"${hash}"`,
    },
  );
}

export async function handleBlobGet(
  hash: string,
  request: Request,
  env: Env,
  ctx?: ExecutionContext,
): Promise<Response> {
  if (!SHA256_HEX_RE.test(hash)) {
    return jsonResponse({ ok: false, error: "invalid_hash" }, 400);
  }

  const cache = getDefaultCache();
  const cacheKey = makeBlobCacheKey(hash);

  if (cache) {
    try {
      const hit = await cache.match(cacheKey);
      if (hit) {
        if (matchesIfNoneMatch(request, hash)) {
          return new Response(null, {
            status: 304,
            headers: {
              "Cache-Control": BLOB_CACHE_CONTROL,
              ETag: `"${hash}"`,
              "X-Blob-Cache": "HIT",
              ...CORS_HEADERS,
            },
          });
        }
        const body = await hit.arrayBuffer();
        return new Response(body, {
          status: 200,
          headers: {
            "Content-Type": "application/json; charset=utf-8",
            "Cache-Control": BLOB_CACHE_CONTROL,
            ETag: `"${hash}"`,
            "X-Blob-Cache": "HIT",
            ...CORS_HEADERS,
          },
        });
      }
    } catch {
      // Fall through to DO SQLite backing store
    }
  }

  const lobby = getLobbyStub(env);
  const backingResp = await lobby.fetch(`https://lobby.internal/internal/blobs/${hash}`, {
    method: "GET",
  });

  if (backingResp.status === 404) {
    return jsonResponse({ ok: false, error: "blob_not_found" }, 404);
  }
  if (!backingResp.ok) {
    return jsonResponse({ ok: false, error: "blob_read_failed" }, 500);
  }

  const bodyText = await backingResp.text();

  if (cache) {
    const cacheResp = new Response(bodyText, {
      status: 200,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": BLOB_CACHE_CONTROL,
        ETag: `"${hash}"`,
        ...CORS_HEADERS,
      },
    });
    const putPromise = cache.put(cacheKey, cacheResp).catch(() => {});
    if (ctx) {
      ctx.waitUntil(putPromise);
    } else {
      await putPromise;
    }
  }

  if (matchesIfNoneMatch(request, hash)) {
    return new Response(null, {
      status: 304,
      headers: {
        "Cache-Control": BLOB_CACHE_CONTROL,
        ETag: `"${hash}"`,
        "X-Blob-Cache": "MISS",
        ...CORS_HEADERS,
      },
    });
  }

  return new Response(bodyText, {
    status: 200,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": BLOB_CACHE_CONTROL,
      ETag: `"${hash}"`,
      "X-Blob-Cache": "MISS",
      ...CORS_HEADERS,
    },
  });
}
