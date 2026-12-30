import { sha256Hex } from "./crypto";
import {
  CORS_HEADERS,
  type Env,
  MAX_BLOB_BYTES,
  SHA256_HEX_RE,
  extractClientIp,
  jsonResponse,
  readBodyWithLimit,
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

function makeBlobCacheKey(hash: string, requestUrl: string): Request {
  const url = new URL(`/blob/${hash}`, requestUrl);
  return new Request(url.toString(), {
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

  const readRes = await readBodyWithLimit(request, MAX_BLOB_BYTES);
  if (!readRes.ok) {
    return jsonResponse(
      { ok: false, error: "blob_too_large", max_bytes: MAX_BLOB_BYTES },
      413,
    );
  }
  const bytes = readRes.bytes;

  if (bytes.byteLength === 0) {
    return jsonResponse({ ok: false, error: "empty_body" }, 400);
  }

  const computed = await sha256Hex(bytes);
  if (computed !== hash) {
    return jsonResponse(
      { ok: false, error: "hash_mismatch", expected: hash, computed },
      400,
    );
  }

  // ignoreBOM: true prevents a UTF-8 BOM from being silently stripped while passing SHA-256,
  // ensuring JSON.parse rejects BOM-prefixed inputs and stored/returned bytes 100% match :hash.
  let bodyText: string;
  try {
    bodyText = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes);
    JSON.parse(bodyText);
  } catch {
    return jsonResponse({ ok: false, error: "invalid_json" }, 400);
  }

  // Final guard guaranteeing exact UTF-8 byte round-trip identity with :hash
  const reEncoded = new TextEncoder().encode(bodyText);
  if (reEncoded.byteLength !== bytes.byteLength) {
    return jsonResponse({ ok: false, error: "invalid_utf8_roundtrip" }, 400);
  }

  const clientIp = extractClientIp(request);
  const lobby = getLobbyStub(env);
  const storeResp = await lobby.fetch(`https://lobby.internal/internal/blobs/${hash}`, {
    method: "PUT",
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "x-harbor-client-ip": clientIp,
    },
    body: bodyText,
  });

  if (storeResp.status === 429) {
    const rateBody = await storeResp.text();
    return new Response(rateBody, {
      status: 429,
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        ...CORS_HEADERS,
      },
    });
  }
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
    const putPromise = cache.put(makeBlobCacheKey(hash, request.url), cacheResp).catch(() => {});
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
  const cacheKey = makeBlobCacheKey(hash, request.url);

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
