import { FP_ID_RE } from "./protocol";

export const AUTH_PROTOCOL_PREFIX = "maivalley-harbor-v1";
export const AUTH_CLOCK_SKEW_MS = 300_000; // 5 minutes
export const AUTH_NONCE_MIN_LEN = 8;
export const AUTH_NONCE_MAX_LEN = 64;
export const SPKI_MIN_BYTES = 250;
export const SPKI_MAX_BYTES = 600;
export const SIG_MIN_BYTES = 128;
export const SIG_MAX_BYTES = 512;

const BASE64_STRICT_RE = /^[A-Za-z0-9+/]+={0,2}$/;
const NONCE_SAFE_RE = /^[A-Za-z0-9._~:/?#[\]@!$&'()*+,;=-]{8,64}$/;

export function toArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(bytes.byteLength);
  copy.set(bytes);
  return copy.buffer;
}

export function bytesToHex(bytes: Uint8Array): string {
  let out = "";
  for (let i = 0; i < bytes.length; i++) {
    out += (bytes[i] as number).toString(16).padStart(2, "0");
  }
  return out;
}

export async function sha256Hex(data: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", toArrayBuffer(data));
  return bytesToHex(new Uint8Array(digest));
}

export function stripPemToSpkiB64(pemOrB64: string): string {
  let s = pemOrB64.trim();
  if (s.includes("-----BEGIN PUBLIC KEY-----")) {
    s = s
      .replace(/-----BEGIN PUBLIC KEY-----/g, "")
      .replace(/-----END PUBLIC KEY-----/g, "");
  }
  return s.replace(/[\r\n\t ]+/g, "");
}

export function decodeBase64Strict(input: string): Uint8Array | null {
  const cleaned = input.replace(/[\r\n\t ]+/g, "");
  if (cleaned.length === 0 || cleaned.length % 4 !== 0) {
    return null;
  }
  if (!BASE64_STRICT_RE.test(cleaned)) {
    return null;
  }
  try {
    const bin = atob(cleaned);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) {
      out[i] = bin.charCodeAt(i);
    }
    return out;
  } catch {
    return null;
  }
}

export function encodeBase64(bytes: Uint8Array): string {
  let bin = "";
  for (let i = 0; i < bytes.length; i++) {
    bin += String.fromCharCode(bytes[i] as number);
  }
  return btoa(bin);
}

export async function deriveFingerprintFromSpki(spkiDerBytes: Uint8Array): Promise<string> {
  const hex = await sha256Hex(spkiDerBytes);
  return `hb_${hex.slice(0, 16)}`;
}

export function buildCanonicalAuthPayload(
  fpId: string,
  roomCode: string,
  tsMs: number,
  nonce: string,
): string {
  return `${AUTH_PROTOCOL_PREFIX}|${fpId}|${roomCode}|${tsMs}|${nonce}`;
}

export interface AuthHandshakeInput {
  fp_id: unknown;
  pub_spki_b64: unknown;
  room_code: string;
  ts_ms: unknown;
  nonce: unknown;
  sig_b64: unknown;
}

export type AuthVerifyResult =
  | { ok: true; fp_id: string }
  | { ok: false; code: string; message: string };

export async function verifyAuthHandshake(
  input: AuthHandshakeInput,
  nowMs: number = Date.now(),
): Promise<AuthVerifyResult> {
  if (typeof input.fp_id !== "string" || !FP_ID_RE.test(input.fp_id)) {
    return { ok: false, code: "invalid_fp_id", message: "Malformed fp_id" };
  }

  if (typeof input.pub_spki_b64 !== "string" || input.pub_spki_b64.length === 0 || input.pub_spki_b64.length > 2048) {
    return { ok: false, code: "invalid_public_key", message: "Missing or oversized pub_spki_b64" };
  }

  if (typeof input.sig_b64 !== "string" || input.sig_b64.length === 0 || input.sig_b64.length > 2048) {
    return { ok: false, code: "invalid_signature", message: "Missing or oversized sig_b64" };
  }

  if (typeof input.ts_ms !== "number" || !Number.isFinite(input.ts_ms) || !Number.isInteger(input.ts_ms)) {
    return { ok: false, code: "invalid_timestamp", message: "ts_ms must be a finite integer" };
  }

  if (Math.abs(nowMs - input.ts_ms) > AUTH_CLOCK_SKEW_MS) {
    return { ok: false, code: "clock_skew", message: "Authentication timestamp outside ±5 min window" };
  }

  if (
    typeof input.nonce !== "string" ||
    input.nonce.length < AUTH_NONCE_MIN_LEN ||
    input.nonce.length > AUTH_NONCE_MAX_LEN ||
    !NONCE_SAFE_RE.test(input.nonce)
  ) {
    return { ok: false, code: "invalid_nonce", message: "Nonce must be 8..64 safe ASCII characters without '|'" };
  }

  const spkiB64 = stripPemToSpkiB64(input.pub_spki_b64);
  const spkiDerBytes = decodeBase64Strict(spkiB64);
  if (!spkiDerBytes) {
    return { ok: false, code: "invalid_public_key", message: "pub_spki_b64 is not valid base64" };
  }

  if (spkiDerBytes.byteLength < SPKI_MIN_BYTES || spkiDerBytes.byteLength > SPKI_MAX_BYTES) {
    return {
      ok: false,
      code: "invalid_public_key_length",
      message: `SPKI DER length must be ${SPKI_MIN_BYTES}..${SPKI_MAX_BYTES} bytes`,
    };
  }

  const derivedFpId = await deriveFingerprintFromSpki(spkiDerBytes);
  if (input.fp_id !== derivedFpId) {
    return {
      ok: false,
      code: "fingerprint_mismatch",
      message: "Claimed fp_id does not match derived SPKI SHA-256 fingerprint",
    };
  }

  const sigBytes = decodeBase64Strict(input.sig_b64);
  if (!sigBytes || sigBytes.byteLength < SIG_MIN_BYTES || sigBytes.byteLength > SIG_MAX_BYTES) {
    return { ok: false, code: "invalid_signature_format", message: "Invalid signature encoding or length" };
  }

  let cryptoKey: CryptoKey;
  try {
    cryptoKey = await crypto.subtle.importKey(
      "spki",
      toArrayBuffer(spkiDerBytes),
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
  } catch {
    return { ok: false, code: "invalid_public_key", message: "Unable to import RSA SPKI public key" };
  }

  const alg = cryptoKey.algorithm as { modulusLength?: number };
  if (typeof alg.modulusLength === "number" && alg.modulusLength < 2048) {
    return { ok: false, code: "weak_public_key", message: "RSA modulus must be at least 2048 bits" };
  }

  const canonical = buildCanonicalAuthPayload(input.fp_id, input.room_code, input.ts_ms, input.nonce);
  const payloadBytes = new TextEncoder().encode(canonical);

  let verified = false;
  try {
    verified = await crypto.subtle.verify(
      "RSASSA-PKCS1-v1_5",
      cryptoKey,
      toArrayBuffer(sigBytes),
      toArrayBuffer(payloadBytes),
    );
  } catch {
    verified = false;
  }

  if (!verified) {
    return { ok: false, code: "invalid_signature", message: "RSA signature verification failed" };
  }

  return { ok: true, fp_id: derivedFpId };
}
