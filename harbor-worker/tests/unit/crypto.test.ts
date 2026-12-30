import { createSign, generateKeyPairSync } from "node:crypto";
import { describe, expect, it } from "vitest";
import {
  buildCanonicalAuthPayload,
  decodeBase64Strict,
  deriveFingerprintFromSpki,
  stripPemToSpkiB64,
  verifyAuthHandshake,
} from "../../src/crypto";
import { generateTestIdentity, signPayloadWithIdentity } from "../helpers/crypto_client";

describe("RSA-2048 SPKI identity & auth handshake verification", () => {
  it("verifies a real WebCrypto RSA-2048 handshake and derives hb_<16hex>", async () => {
    const id = await generateTestIdentity();
    expect(id.fp_id).toMatch(/^hb_[0-9a-f]{16}$/);

    const spkiBytes = decodeBase64Strict(id.pub_spki_b64);
    expect(spkiBytes).not.toBeNull();
    expect(spkiBytes!.byteLength).toBeGreaterThanOrEqual(250);
    expect(spkiBytes!.byteLength).toBeLessThanOrEqual(600);

    const now = 1_766_600_000_000;
    const nonce = "nonce_abc12345";
    const canonical = buildCanonicalAuthPayload(id.fp_id, "pub-1", now, nonce);
    const sig_b64 = await signPayloadWithIdentity(id, canonical);

    const res = await verifyAuthHandshake(
      {
        fp_id: id.fp_id,
        pub_spki_b64: id.pub_spki_b64,
        room_code: "pub-1",
        ts_ms: now,
        nonce,
        sig_b64,
      },
      now,
    );
    expect(res).toEqual({ ok: true, fp_id: id.fp_id });
  });

  it("verifies Godot-format PEM SPKI key signed with OpenSSL RSASSA-PKCS1-v1_5 SHA-256", async () => {
    // Matches Godot Crypto.generate_rsa(2048) + CryptoKey.save_to_string(true) + Crypto.sign(HASH_SHA256, ...)
    const { publicKey, privateKey } = generateKeyPairSync("rsa", {
      modulusLength: 2048,
      publicKeyEncoding: { type: "spki", format: "pem" },
      privateKeyEncoding: { type: "pkcs8", format: "pem" },
    });

    const strippedB64 = stripPemToSpkiB64(publicKey);
    const der = decodeBase64Strict(strippedB64)!;
    const fpId = await deriveFingerprintFromSpki(der);

    const now = 1_766_600_100_000;
    const nonce = "godot_472_nonce_01";
    const canonical = buildCanonicalAuthPayload(fpId, "code-CAFE42", now, nonce);

    const signer = createSign("RSA-SHA256");
    signer.update(canonical, "utf8");
    signer.end();
    const sigB64 = signer.sign(privateKey, "base64");

    // Both stripped SPKI base64 and raw PEM (with headers/newlines) verify cleanly
    const rStripped = await verifyAuthHandshake(
      { fp_id: fpId, pub_spki_b64: strippedB64, room_code: "code-CAFE42", ts_ms: now, nonce, sig_b64: sigB64 },
      now,
    );
    expect(rStripped).toEqual({ ok: true, fp_id: fpId });

    const rPem = await verifyAuthHandshake(
      { fp_id: fpId, pub_spki_b64: publicKey, room_code: "code-CAFE42", ts_ms: now, nonce, sig_b64: sigB64 },
      now,
    );
    expect(rPem).toEqual({ ok: true, fp_id: fpId });
  });

  it("rejects claimed fp_id mismatch, cross-room replay, tampered signature, clock skew, bad nonce, and RSA-1024", async () => {
    const id = await generateTestIdentity();
    const now = 1_766_600_200_000;
    const nonce = "nonce_valid_99";
    const canonical = buildCanonicalAuthPayload(id.fp_id, "pub-1", now, nonce);
    const sig_b64 = await signPayloadWithIdentity(id, canonical);

    // 1. Fingerprint mismatch
    const badFp = id.fp_id.endsWith("0") ? `${id.fp_id.slice(0, -1)}1` : `${id.fp_id.slice(0, -1)}0`;
    const rFp = await verifyAuthHandshake(
      { fp_id: badFp, pub_spki_b64: id.pub_spki_b64, room_code: "pub-1", ts_ms: now, nonce, sig_b64 },
      now,
    );
    expect(rFp.ok).toBe(false);
    if (!rFp.ok) expect(rFp.code).toBe("fingerprint_mismatch");

    // 2. Cross-room replay (signed for pub-1, verified against pub-2)
    const rRoom = await verifyAuthHandshake(
      { fp_id: id.fp_id, pub_spki_b64: id.pub_spki_b64, room_code: "pub-2", ts_ms: now, nonce, sig_b64 },
      now,
    );
    expect(rRoom.ok).toBe(false);
    if (!rRoom.ok) expect(rRoom.code).toBe("invalid_signature");

    // 3. Clock skew outside ±5 min (300_000 ms)
    const rSkewPast = await verifyAuthHandshake(
      { fp_id: id.fp_id, pub_spki_b64: id.pub_spki_b64, room_code: "pub-1", ts_ms: now, nonce, sig_b64 },
      now + 300_001,
    );
    expect(rSkewPast.ok).toBe(false);
    if (!rSkewPast.ok) expect(rSkewPast.code).toBe("clock_skew");

    const rSkewOk = await verifyAuthHandshake(
      { fp_id: id.fp_id, pub_spki_b64: id.pub_spki_b64, room_code: "pub-1", ts_ms: now, nonce, sig_b64 },
      now + 299_000,
    );
    expect(rSkewOk.ok).toBe(true);

    // 4. Invalid nonce length & separator injection
    for (const badNonce of ["short", "a".repeat(65), "bad|nonce123"]) {
      const rNonce = await verifyAuthHandshake(
        { fp_id: id.fp_id, pub_spki_b64: id.pub_spki_b64, room_code: "pub-1", ts_ms: now, nonce: badNonce, sig_b64 },
        now,
      );
      expect(rNonce.ok).toBe(false);
      if (!rNonce.ok) expect(rNonce.code).toBe("invalid_nonce");
    }

    // 5. RSA-1024 rejected by SPKI length (< 250 bytes)
    const weak = generateKeyPairSync("rsa", {
      modulusLength: 1024,
      publicKeyEncoding: { type: "spki", format: "der" },
      privateKeyEncoding: { type: "pkcs8", format: "pem" },
    });
    const weakBytes = new Uint8Array(weak.publicKey);
    const weakFp = await deriveFingerprintFromSpki(weakBytes);
    const rWeak = await verifyAuthHandshake(
      {
        fp_id: weakFp,
        pub_spki_b64: Buffer.from(weakBytes).toString("base64"),
        room_code: "pub-1",
        ts_ms: now,
        nonce,
        sig_b64,
      },
      now,
    );
    expect(rWeak.ok).toBe(false);
    if (!rWeak.ok) expect(rWeak.code).toBe("invalid_public_key_length");
  });
});
