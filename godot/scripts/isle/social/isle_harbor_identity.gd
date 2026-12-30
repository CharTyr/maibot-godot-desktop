extends RefCounted
class_name IsleHarborIdentity
## Save-Bound WebCrypto-Compatible RSA-2048 Harbor Identity & Blocklist.
## - Lazily generates a 2048-bit RSA keypair via Godot Crypto.generate_rsa(2048)
## - Computes stable public-key short fingerprint:
##     fp_id = "hb_" + SHA-256(base64_decode(pub_spki_b64)).hex_encode().substr(0, 16)
## - Signs & verifies Harbor room auth payloads:
##     "maivalley-harbor-v1|%s|%s|%d|%s" % [fp_id, room_code, ts_ms, nonce]
##   with RSASSA-PKCS1-v1_5 SHA-256 (compatible with Cloudflare Workers WebCrypto RSASSA-PKCS1-v1_5!).
## - Persisted cleanly inside an existing v8 save module (IsleNookMiles) so `.mvsave.json`
##   portable exports carry the identity & blocked_fps automatically with ZERO save schema bump!

const AUTH_PAYLOAD_PREFIX: String = "maivalley-harbor-v1"
const RSA_KEY_BITS: int = 2048
const FP_PREFIX: String = "hb_"
const FP_HEX_LEN: int = 16
const MAX_BLOCKED_FPS: int = 256

var priv_pem: String = ""
var pub_pem: String = ""
var pub_spki_b64: String = ""
var fp_id: String = ""
var blocked_fps: Array[String] = []
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	priv_pem = ""
	pub_pem = ""
	pub_spki_b64 = ""
	fp_id = ""
	blocked_fps.clear()
	_import_errors.clear()


func has_identity() -> bool:
	return (not priv_pem.is_empty()) and (not pub_pem.is_empty()) and (not pub_spki_b64.is_empty()) and is_valid_fp_id(fp_id)


func is_empty_state() -> bool:
	return priv_pem.is_empty() and pub_pem.is_empty() and pub_spki_b64.is_empty() and fp_id.is_empty() and blocked_fps.is_empty()


static func is_valid_fp_id(candidate: String) -> bool:
	if candidate.length() != FP_PREFIX.length() + FP_HEX_LEN:
		return false
	if not candidate.begins_with(FP_PREFIX):
		return false
	var hex_part := candidate.substr(FP_PREFIX.length())
	for i in range(hex_part.length()):
		var ch := hex_part.unicode_at(i)
		var is_digit := (ch >= 48 and ch <= 57)
		var is_lower_hex := (ch >= 97 and ch <= 102)
		if not (is_digit or is_lower_hex):
			return false
	return true


static func strip_pem_body(pem_text: String) -> String:
	var out_lines: PackedStringArray = PackedStringArray()
	for raw_ln in pem_text.replace("\r", "").split("\n"):
		var s := raw_ln.strip_edges()
		if s.is_empty() or s.begins_with("-----"):
			continue
		out_lines.append(s)
	return "".join(out_lines)


static func wrap_spki_pem(spki_b64: String) -> String:
	var clean := strip_pem_body(spki_b64)
	if clean.is_empty():
		return ""
	var lines: PackedStringArray = PackedStringArray(["-----BEGIN PUBLIC KEY-----"])
	var pos := 0
	while pos < clean.length():
		lines.append(clean.substr(pos, mini(64, clean.length() - pos)))
		pos += 64
	lines.append("-----END PUBLIC KEY-----")
	return "\n".join(lines) + "\n"


static func sha256_bytes(raw_bytes: PackedByteArray) -> PackedByteArray:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	if not raw_bytes.is_empty():
		hc.update(raw_bytes)
	return hc.finish()


static func sha256_utf8(text: String) -> PackedByteArray:
	return sha256_bytes(text.to_utf8_buffer())


static func compute_fingerprint_from_spki_b64(p_spki_b64: String) -> String:
	var clean := strip_pem_body(p_spki_b64)
	if clean.is_empty():
		return ""
	var raw_der: PackedByteArray = Marshalls.base64_to_raw(clean)
	if raw_der.is_empty():
		return ""
	var digest: PackedByteArray = sha256_bytes(raw_der)
	if digest.size() != 32:
		return ""
	return FP_PREFIX + digest.hex_encode().substr(0, FP_HEX_LEN)


static func build_auth_payload(p_fp_id: String, room_code: String, ts_ms: int, nonce: String) -> String:
	return "%s|%s|%s|%d|%s" % [AUTH_PAYLOAD_PREFIX, p_fp_id, room_code, ts_ms, nonce]


func ensure_identity() -> Dictionary:
	## Lazily generates and caches an RSA-2048 keypair if absent.
	if has_identity():
		return {
			"ok": true,
			"generated": false,
			"fp_id": fp_id,
			"pub_spki_b64": pub_spki_b64,
		}
	var crypto := Crypto.new()
	var key: CryptoKey = crypto.generate_rsa(RSA_KEY_BITS)
	if key == null:
		return {"ok": false, "reason": "rsa_keygen_failed"}
	var new_priv := key.save_to_string(false)
	var new_pub := key.save_to_string(true)
	var new_spki := strip_pem_body(new_pub)
	var new_fp := compute_fingerprint_from_spki_b64(new_spki)
	if new_priv.is_empty() or new_pub.is_empty() or new_spki.is_empty() or not is_valid_fp_id(new_fp):
		return {"ok": false, "reason": "rsa_export_failed"}
	priv_pem = new_priv
	pub_pem = new_pub
	pub_spki_b64 = new_spki
	fp_id = new_fp
	_import_errors.clear()
	return {
		"ok": true,
		"generated": true,
		"fp_id": fp_id,
		"pub_spki_b64": pub_spki_b64,
	}


func get_fp_id(auto_generate: bool = false) -> String:
	if auto_generate and not has_identity():
		ensure_identity()
	return fp_id


func sign_harbor_auth(room_code: String, ts_ms: int, nonce: String) -> Dictionary:
	var ens := ensure_identity()
	if not bool(ens.get("ok", false)):
		return ens
	var priv_key := CryptoKey.new()
	var err := priv_key.load_from_string(priv_pem, false)
	if err != OK:
		return {"ok": false, "reason": "invalid_private_key"}
	var payload := build_auth_payload(fp_id, room_code, ts_ms, nonce)
	var digest_bytes := sha256_utf8(payload)
	var crypto := Crypto.new()
	var sig_raw: PackedByteArray = crypto.sign(HashingContext.HASH_SHA256, digest_bytes, priv_key)
	if sig_raw.is_empty():
		return {"ok": false, "reason": "sign_failed"}
	return {
		"ok": true,
		"fp_id": fp_id,
		"pub_spki_b64": pub_spki_b64,
		"room_code": room_code,
		"ts_ms": ts_ms,
		"nonce": nonce,
		"payload": payload,
		"sig_b64": Marshalls.raw_to_base64(sig_raw),
	}


static func verify_harbor_auth(
	pub_pem_or_spki_b64: String,
	p_fp_id: String,
	room_code: String,
	ts_ms: int,
	nonce: String,
	sig_b64: String
) -> bool:
	if pub_pem_or_spki_b64.strip_edges().is_empty() or sig_b64.strip_edges().is_empty():
		return false
	if not is_valid_fp_id(p_fp_id):
		return false
	var spki := strip_pem_body(pub_pem_or_spki_b64)
	if compute_fingerprint_from_spki_b64(spki) != p_fp_id:
		return false
	var pem := pub_pem_or_spki_b64 if ("-----BEGIN PUBLIC KEY-----" in pub_pem_or_spki_b64) else wrap_spki_pem(spki)
	if pem.is_empty():
		return false
	var pub_key := CryptoKey.new()
	if pub_key.load_from_string(pem, true) != OK:
		return false
	var sig_raw := Marshalls.base64_to_raw(sig_b64.strip_edges())
	if sig_raw.is_empty():
		return false
	var payload := build_auth_payload(p_fp_id, room_code, ts_ms, nonce)
	var digest_bytes := sha256_utf8(payload)
	var crypto := Crypto.new()
	return crypto.verify(HashingContext.HASH_SHA256, digest_bytes, sig_raw, pub_key)


func verify_own_auth(room_code: String, ts_ms: int, nonce: String, sig_b64: String) -> bool:
	if not has_identity():
		return false
	return verify_harbor_auth(pub_pem, fp_id, room_code, ts_ms, nonce, sig_b64)


func is_blocked(target_fp: String) -> bool:
	var clean := target_fp.strip_edges().to_lower()
	return (not clean.is_empty()) and blocked_fps.has(clean)


func set_blocked(target_fp: String, blocked: bool) -> bool:
	var clean := target_fp.strip_edges().to_lower()
	if not is_valid_fp_id(clean):
		return false
	if not fp_id.is_empty() and clean == fp_id:
		return false
	if blocked:
		if not blocked_fps.has(clean):
			if blocked_fps.size() >= MAX_BLOCKED_FPS:
				return false
			blocked_fps.append(clean)
			blocked_fps.sort()
		return true
	blocked_fps.erase(clean)
	return true


func get_blocked_fps() -> Array[String]:
	return blocked_fps.duplicate()


func export_state() -> Dictionary:
	return {
		"priv_pem": priv_pem,
		"pub_pem": pub_pem,
		"pub_spki_b64": pub_spki_b64,
		"fp_id": fp_id,
		"blocked_fps": blocked_fps.duplicate(),
	}


func to_dict() -> Dictionary:
	return export_state()


func import_state(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	var raw_priv: Variant = d.get("priv_pem", "")
	var raw_pub: Variant = d.get("pub_pem", "")
	var raw_spki: Variant = d.get("pub_spki_b64", "")
	var raw_fp: Variant = d.get("fp_id", "")
	if not (raw_priv is String) or not (raw_pub is String) or not (raw_spki is String) or not (raw_fp is String):
		_import_errors.append("invalid_harbor_identity_field_type")
		return
	priv_pem = String(raw_priv)
	pub_pem = String(raw_pub)
	pub_spki_b64 = strip_pem_body(String(raw_spki))
	if pub_spki_b64.is_empty() and not pub_pem.is_empty():
		pub_spki_b64 = strip_pem_body(pub_pem)
	if pub_pem.is_empty() and not pub_spki_b64.is_empty():
		pub_pem = wrap_spki_pem(pub_spki_b64)
	fp_id = String(raw_fp).strip_edges().to_lower()
	var has_any_key := (not priv_pem.is_empty()) or (not pub_pem.is_empty()) or (not pub_spki_b64.is_empty()) or (not fp_id.is_empty())
	if has_any_key:
		var derived_fp := compute_fingerprint_from_spki_b64(pub_spki_b64)
		if priv_pem.is_empty() or pub_pem.is_empty() or pub_spki_b64.is_empty() or not is_valid_fp_id(fp_id) or derived_fp != fp_id:
			_import_errors.append("corrupt_harbor_identity_fingerprint")
		else:
			var ck_priv := CryptoKey.new()
			var ck_pub := CryptoKey.new()
			if ck_priv.load_from_string(priv_pem, false) != OK or ck_pub.load_from_string(pub_pem, true) != OK:
				_import_errors.append("corrupt_harbor_identity_pem")

	if d.has("blocked_fps"):
		var bf_v: Variant = d.get("blocked_fps")
		if bf_v is Array:
			for entry_v in (bf_v as Array):
				if not (entry_v is String):
					_import_errors.append("invalid_blocked_fp_entry")
					continue
				var bfp := String(entry_v).strip_edges().to_lower()
				if not is_valid_fp_id(bfp):
					_import_errors.append("invalid_blocked_fp_format")
					continue
				if not blocked_fps.has(bfp) and blocked_fps.size() < MAX_BLOCKED_FPS:
					blocked_fps.append(bfp)
			blocked_fps.sort()
		else:
			_import_errors.append("invalid_blocked_fps_type")


func from_dict(d: Dictionary) -> void:
	import_state(d)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	var has_any_key := (not priv_pem.is_empty()) or (not pub_pem.is_empty()) or (not pub_spki_b64.is_empty()) or (not fp_id.is_empty())
	if has_any_key:
		if not has_identity():
			errs.append("incomplete_harbor_identity")
		elif compute_fingerprint_from_spki_b64(pub_spki_b64) != fp_id:
			errs.append("mismatched_harbor_identity_fp")
	for bfp in blocked_fps:
		if not is_valid_fp_id(bfp):
			errs.append("invalid_blocked_fp")
			break
	return errs
