import {
  buildCanonicalAuthPayload,
  deriveFingerprintFromSpki,
  encodeBase64,
  toArrayBuffer,
} from "../../src/crypto";

export interface TestIdentity {
  fp_id: string;
  pub_spki_b64: string;
  pub_pem: string;
  privateKey: CryptoKey;
  publicKey: CryptoKey;
}

export async function generateTestIdentity(): Promise<TestIdentity> {
  const pair = (await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  )) as CryptoKeyPair;

  const spkiBuf = (await crypto.subtle.exportKey("spki", pair.publicKey)) as ArrayBuffer;
  const spkiBytes = new Uint8Array(spkiBuf);
  const pub_spki_b64 = encodeBase64(spkiBytes);
  const fp_id = await deriveFingerprintFromSpki(spkiBytes);

  const wrappedLines = pub_spki_b64.match(/.{1,64}/g)?.join("\n") ?? pub_spki_b64;
  const pub_pem = `-----BEGIN PUBLIC KEY-----\n${wrappedLines}\n-----END PUBLIC KEY-----`;

  return {
    fp_id,
    pub_spki_b64,
    pub_pem,
    privateKey: pair.privateKey,
    publicKey: pair.publicKey,
  };
}

export async function signPayloadWithIdentity(
  identity: TestIdentity,
  canonicalPayload: string,
): Promise<string> {
  const sigBuf = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    identity.privateKey,
    toArrayBuffer(new TextEncoder().encode(canonicalPayload)),
  );
  return encodeBase64(new Uint8Array(sigBuf));
}

export async function buildHelloMessage(
  identity: TestIdentity,
  roomCode: string,
  opts?: {
    ts_ms?: number;
    nonce?: string;
    name?: string;
    home?: string;
    title?: string;
    is_lake?: boolean;
    appearance_hash?: string;
    profile?: Record<string, unknown>;
    zone?: string;
    cx?: number;
    cz?: number;
    usePem?: boolean;
    overrideFpId?: string;
    overrideRoomCode?: string;
  },
): Promise<Record<string, unknown>> {
  const ts_ms = opts?.ts_ms ?? Date.now();
  const nonce = opts?.nonce ?? `n_${crypto.randomUUID().replace(/-/g, "").slice(0, 16)}`;
  const fpId = opts?.overrideFpId ?? identity.fp_id;
  const signRoom = opts?.overrideRoomCode ?? roomCode;
  const canonical = buildCanonicalAuthPayload(fpId, signRoom, ts_ms, nonce);
  const sig_b64 = await signPayloadWithIdentity(identity, canonical);

  return {
    t: "hello",
    fp_id: fpId,
    pub_spki_b64: opts?.usePem ? identity.pub_pem : identity.pub_spki_b64,
    room_code: roomCode,
    ts_ms,
    nonce,
    sig_b64,
    name: opts?.name ?? "麦麦",
    home: opts?.home ?? "青草岛",
    title: opts?.title ?? "海港旅人",
    is_lake: opts?.is_lake ?? false,
    appearance_hash: opts?.appearance_hash ?? "",
    ...(opts?.profile ? { profile: opts.profile } : {}),
    ...(opts?.zone !== undefined ? { zone: opts.zone } : {}),
    ...(opts?.cx !== undefined ? { cx: opts.cx } : {}),
    ...(opts?.cz !== undefined ? { cz: opts.cz } : {}),
  };
}
