extends RefCounted
class_name ValleyCasStore
## Mai Valley v3 · HomeBundle v2 内容寻址资产存储 (Content-Addressable Storage)
## 核心职责:
##   1. 确定性规范化 SHA-256 指纹计算 (剥离可变本地 ID/缓存字段，根除跨玩家同名家具冲突与缓存投毒)。
##   2. 单包体积与压缩炸弹双重门禁 (单包压缩 <= 128 KB、解压前预校验 raw_size <= 512 KB、整房总负载 <= 2 MB)。
##   3. 内存热表 + user://cache/cas/ 128 MB LRU 磁盘持久化缓存，切房与熟人串门 0 字节秒命中。

const CACHE_ROOT_DIR: String = "user://cache/cas"
const MAX_DISK_BYTES: int = 134217728           # 128 MB
const MAX_MEM_UNPACKED_BYTES: int = 33554432    # 32 MB
const MAX_MEM_ENVELOPE_BYTES: int = 16777216    # 16 MB
const MAX_SINGLE_COMPRESSED_BYTES: int = 131072 # 128 KB
const MAX_SINGLE_UNCOMPRESSED_BYTES: int = 524288 # 512 KB
const MAX_BUNDLE_TOTAL_BLOB_BYTES: int = 2097152  # 2 MB
const CANONICAL_ENVELOPE_KEYS: PackedStringArray = [
	"cas_hash",
	"kind",
	"encoding",
	"raw_size",
	"compressed_size",
	"data",
]

const BLUEPRINT_STRIP_KEYS: Dictionary = {
	"id": true,
	"origin_id": true,
	"cas_hash": true,
	"cas_alias": true,
	"aabb": true,
	"used_ramps": true,
	"_bp_rev": true,
	"source": true,
	"is_guest_proxy": true,
	"hidden_in_drawer": true
}

const CHARACTER_SPEC_STRIP_KEYS: Dictionary = {
	"id": true,
	"origin_id": true,
	"cas_hash": true,
	"source": true,
	"is_guest_proxy": true
}

static var _shared_instance: ValleyCasStore = null

var root_dir: String = CACHE_ROOT_DIR
var max_disk_bytes: int = MAX_DISK_BYTES
var max_mem_unpacked_bytes: int = MAX_MEM_UNPACKED_BYTES
var max_mem_envelope_bytes: int = MAX_MEM_ENVELOPE_BYTES
var _mem_envelopes: Dictionary = {}
var _mem_unpacked: Dictionary = {}
var _mem_envelope_meta: Dictionary = {} # norm_hash -> {"bytes": int, "seq": int}
var _mem_unpacked_meta: Dictionary = {} # norm_hash -> {"bytes": int, "seq": int}
var _mem_envelope_bytes: int = 0
var _mem_unpacked_bytes: int = 0
var _disk_index: Dictionary = {} # hex64 -> {"size": int, "seq": int, "kind": String}
var _access_seq: int = 0
var _disk_total_bytes: int = 0
var _index_dirty: bool = false

var hits: int = 0
var misses: int = 0
var rejected_blobs: int = 0
var evicted_blobs: int = 0


static func get_shared() -> ValleyCasStore:
	if _shared_instance == null:
		_shared_instance = ValleyCasStore.new(CACHE_ROOT_DIR, MAX_DISK_BYTES)
	return _shared_instance


func _init(p_root_dir: String = CACHE_ROOT_DIR, p_max_disk_bytes: int = MAX_DISK_BYTES) -> void:
	root_dir = p_root_dir
	max_disk_bytes = maxi(p_max_disk_bytes, 65536)
	_load_disk_index()


func reset_session_counters() -> void:
	hits = 0
	misses = 0
	rejected_blobs = 0
	evicted_blobs = 0


static func is_valid_cas_hash(cas_hash: String) -> bool:
	if not cas_hash.begins_with("sha256:") or cas_hash.length() != 71:
		return false
	var hex_part: String = cas_hash.substr(7)
	for i in range(64):
		var c: int = hex_part.unicode_at(i)
		var is_digit: bool = (c >= 48 and c <= 57)
		var is_hex_lo: bool = (c >= 97 and c <= 102)
		if not (is_digit or is_hex_lo):
			return false
	return true


static func hex_from_cas_hash(cas_hash: String) -> String:
	var norm: String = cas_hash.strip_edges().to_lower()
	if not is_valid_cas_hash(norm):
		return ""
	return norm.substr(7)


static func alias_for_hash(cas_hash: String, prefix: String = "cas_") -> String:
	var hx: String = hex_from_cas_hash(cas_hash)
	if hx.is_empty():
		return ""
	return prefix + hx.substr(0, 12)


static func sha256_bytes(raw: PackedByteArray) -> String:
	var hc: HashingContext = HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	if not raw.is_empty():
		hc.update(raw)
	var digest: PackedByteArray = hc.finish()
	return "sha256:" + digest.hex_encode().to_lower()


static func sha256_string(s: String) -> String:
	return sha256_bytes(s.to_utf8_buffer())


static func canonicalize_variant(v: Variant, strip_keys: Dictionary = {}) -> String:
	if v == null:
		return "null"
	elif v is bool:
		return "true" if (v as bool) else "false"
	elif v is int:
		return str(v)
	elif v is float:
		var fv: float = v
		if is_nan(fv) or is_inf(fv):
			fv = 0.0
		var snapped: float = snappedf(fv, 0.0001)
		if absf(snapped) < 1e-9:
			snapped = 0.0
		if absf(snapped - roundf(snapped)) < 1e-9:
			return str(int(roundf(snapped)))
		return String.num(snapped, 4)
	elif v is String or v is StringName:
		return JSON.stringify(String(v))
	elif v is Array:
		var arr: Array = v
		var parts: PackedStringArray = PackedStringArray()
		for item in arr:
			parts.append(canonicalize_variant(item, {}))
		return "[" + ",".join(parts) + "]"
	elif v is Dictionary:
		var d: Dictionary = v
		var keys: Array[String] = []
		for k in d.keys():
			var ks: String = String(k)
			if strip_keys.has(ks):
				continue
			keys.append(ks)
		keys.sort()
		var kv_parts: PackedStringArray = PackedStringArray()
		for ks in keys:
			kv_parts.append(JSON.stringify(ks) + ":" + canonicalize_variant(d[ks], {}))
		return "{" + ",".join(kv_parts) + "}"
	return JSON.stringify(str(v))


static func sanitize_blueprint_for_cas(bp: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in bp.keys():
		var ks: String = String(k)
		if BLUEPRINT_STRIP_KEYS.has(ks):
			continue
		out[ks] = (bp[k] as Dictionary).duplicate(true) if (bp[k] is Dictionary) else ((bp[k] as Array).duplicate(true) if (bp[k] is Array) else bp[k])
	return out


static func compute_blueprint_cas_hash(bp: Dictionary) -> String:
	var canon: String = canonicalize_variant(bp, BLUEPRINT_STRIP_KEYS)
	return sha256_string("mv_bp_v2:" + canon)


static func sanitize_character_for_cas(char_bundle: Dictionary) -> Dictionary:
	var spec_in: Dictionary = char_bundle.get("spec", {}) if char_bundle.get("spec", null) is Dictionary else {}
	var spec_clean: Dictionary = {}
	for k in spec_in.keys():
		var ks: String = String(k)
		if CHARACTER_SPEC_STRIP_KEYS.has(ks):
			continue
		spec_clean[ks] = spec_in[k]
	var tex_in: Dictionary = char_bundle.get("textures_b64", {}) if char_bundle.get("textures_b64", null) is Dictionary else {}
	var tex_clean: Dictionary = {}
	var t_keys: Array = tex_in.keys()
	t_keys.sort()
	for tk in t_keys:
		tex_clean[String(tk)] = String(tex_in[tk]).strip_edges()
	return {
		"spec": spec_clean,
		"textures_b64": tex_clean
	}


static func compute_character_cas_hash(char_bundle: Dictionary) -> String:
	var clean_cb: Dictionary = sanitize_character_for_cas(char_bundle)
	var canon: String = canonicalize_variant(clean_cb, {})
	return sha256_string("mv_char_v2:" + canon)


static func compute_palette_mesh_cas_hash(raw_mvpm: PackedByteArray) -> String:
	var hc: HashingContext = HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update("mv_pm_v1:".to_utf8_buffer())
	if not raw_mvpm.is_empty():
		hc.update(raw_mvpm)
	return "sha256:" + hc.finish().hex_encode().to_lower()


static func pack_blueprint_envelope(bp: Dictionary) -> Dictionary:
	var clean_bp: Dictionary = sanitize_blueprint_for_cas(bp)
	var cas_hash: String = compute_blueprint_cas_hash(clean_bp)
	var raw_bytes: PackedByteArray = JSON.stringify(clean_bp).to_utf8_buffer()
	var comp: PackedByteArray = raw_bytes.compress(FileAccess.COMPRESSION_ZSTD)
	return {
		"cas_hash": cas_hash,
		"kind": "ugc_blueprint",
		"encoding": "json_zstd_b64",
		"raw_size": raw_bytes.size(),
		"compressed_size": comp.size(),
		"data": Marshalls.raw_to_base64(comp)
	}


static func pack_palette_mesh_envelope(raw_mvpm: PackedByteArray) -> Dictionary:
	var cas_hash: String = compute_palette_mesh_cas_hash(raw_mvpm)
	var comp: PackedByteArray = raw_mvpm.compress(FileAccess.COMPRESSION_ZSTD)
	return {
		"cas_hash": cas_hash,
		"kind": "palette_mesh",
		"encoding": "mvpm_zstd_b64",
		"raw_size": raw_mvpm.size(),
		"compressed_size": comp.size(),
		"data": Marshalls.raw_to_base64(comp)
	}


static func pack_character_envelope(char_bundle: Dictionary) -> Dictionary:
	var clean_cb: Dictionary = sanitize_character_for_cas(char_bundle)
	var cas_hash: String = compute_character_cas_hash(clean_cb)
	var raw_bytes: PackedByteArray = JSON.stringify(clean_cb).to_utf8_buffer()
	var comp: PackedByteArray = raw_bytes.compress(FileAccess.COMPRESSION_ZSTD)
	return {
		"cas_hash": cas_hash,
		"kind": "character_v2",
		"encoding": "char_zstd_b64",
		"raw_size": raw_bytes.size(),
		"compressed_size": comp.size(),
		"data": Marshalls.raw_to_base64(comp)
	}


static func _sanitize_envelope(norm_hash: String, envelope: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in CANONICAL_ENVELOPE_KEYS:
		if envelope.has(k):
			var v: Variant = envelope[k]
			if v is Dictionary:
				out[k] = (v as Dictionary).duplicate(true)
			elif v is Array:
				out[k] = (v as Array).duplicate(true)
			else:
				out[k] = v
	out["cas_hash"] = norm_hash
	return out


static func _estimate_envelope_wire_bytes(envelope: Dictionary) -> int:
	var total: int = 0
	var d_v: Variant = envelope.get("data", "")
	if d_v is String:
		total = int(((d_v as String).length() * 3) / 4)
	elif d_v is Dictionary:
		total = JSON.stringify(d_v).to_utf8_buffer().size()
	# Account for smuggled extra keys so raw wire budget cannot be bypassed
	for k in envelope.keys():
		if not CANONICAL_ENVELOPE_KEYS.has(String(k)):
			total += JSON.stringify(envelope[k]).to_utf8_buffer().size() + String(k).length() + 4
	return total


static func _decompress_safe(b64_str: String, raw_size: int, mode: int) -> Dictionary:
	if raw_size <= 0 or raw_size > MAX_SINGLE_UNCOMPRESSED_BYTES:
		return {"ok": false, "reason": "uncompressed_size_out_of_bounds"}
	if b64_str.is_empty():
		return {"ok": false, "reason": "empty_payload"}
	var est_comp: int = int((b64_str.length() * 3) / 4)
	if est_comp > MAX_SINGLE_COMPRESSED_BYTES:
		return {"ok": false, "reason": "compressed_size_exceeded"}
	var comp_bytes: PackedByteArray = Marshalls.base64_to_raw(b64_str)
	if comp_bytes.is_empty() or comp_bytes.size() > MAX_SINGLE_COMPRESSED_BYTES:
		return {"ok": false, "reason": "invalid_or_oversized_compressed_bytes"}
	var raw_bytes: PackedByteArray = comp_bytes.decompress(raw_size, mode)
	if raw_bytes.size() != raw_size:
		return {"ok": false, "reason": "decompression_size_mismatch"}
	return {"ok": true, "bytes": raw_bytes, "compressed_size": comp_bytes.size()}


static func unpack_and_verify_envelope(expected_cas_hash: String, envelope: Dictionary) -> Dictionary:
	var norm_hash: String = expected_cas_hash.strip_edges().to_lower()
	if not is_valid_cas_hash(norm_hash):
		return {"ok": false, "reason": "invalid_cas_hash_format"}
	var clean_env: Dictionary = _sanitize_envelope(norm_hash, envelope)
	var kind: String = String(clean_env.get("kind", ""))
	var encoding: String = String(clean_env.get("encoding", ""))
	var raw_size: int = int(clean_env.get("raw_size", 0))

	if kind == "ugc_blueprint":
		var bp_dict: Dictionary = {}
		var comp_sz: int = 0
		if encoding == "json" and clean_env.get("data", null) is Dictionary:
			var raw_s: String = JSON.stringify(clean_env["data"])
			if raw_s.to_utf8_buffer().size() > MAX_SINGLE_UNCOMPRESSED_BYTES:
				return {"ok": false, "reason": "uncompressed_size_out_of_bounds"}
			bp_dict = sanitize_blueprint_for_cas(clean_env["data"] as Dictionary)
			comp_sz = raw_s.to_utf8_buffer().size()
		elif encoding in ["json_zstd_b64", "json_deflate_b64"]:
			var mode_b: int = FileAccess.COMPRESSION_ZSTD if encoding == "json_zstd_b64" else FileAccess.COMPRESSION_DEFLATE
			var dec_b: Dictionary = _decompress_safe(String(clean_env.get("data", "")), raw_size, mode_b)
			if not bool(dec_b.get("ok", false)):
				return dec_b
			var parsed_b: Variant = JSON.parse_string((dec_b["bytes"] as PackedByteArray).get_string_from_utf8())
			if not (parsed_b is Dictionary):
				return {"ok": false, "reason": "invalid_blueprint_json"}
			bp_dict = sanitize_blueprint_for_cas(parsed_b as Dictionary)
			comp_sz = int(dec_b["compressed_size"])
		else:
			return {"ok": false, "reason": "unsupported_blueprint_encoding"}

		var actual_bp_hash: String = compute_blueprint_cas_hash(bp_dict)
		if actual_bp_hash != norm_hash:
			return {"ok": false, "reason": "cas_hash_mismatch", "expected": norm_hash, "actual": actual_bp_hash}
		return {"ok": true, "kind": kind, "cas_hash": norm_hash, "blueprint": bp_dict, "wire_bytes": comp_sz, "raw_bytes": maxi(raw_size, comp_sz)}

	elif kind == "palette_mesh":
		var mvpm_bytes: PackedByteArray = PackedByteArray()
		var comp_sz_m: int = 0
		if encoding in ["mvpm_zstd_b64", "mvpm_deflate_b64"]:
			var mode_m: int = FileAccess.COMPRESSION_ZSTD if encoding == "mvpm_zstd_b64" else FileAccess.COMPRESSION_DEFLATE
			var dec_m: Dictionary = _decompress_safe(String(clean_env.get("data", "")), raw_size, mode_m)
			if not bool(dec_m.get("ok", false)):
				return dec_m
			mvpm_bytes = dec_m["bytes"]
			comp_sz_m = int(dec_m["compressed_size"])
		elif encoding == "mvpm_raw_b64":
			var b64_m: String = String(clean_env.get("data", ""))
			if int((b64_m.length() * 3) / 4) > MAX_SINGLE_COMPRESSED_BYTES:
				return {"ok": false, "reason": "compressed_size_exceeded"}
			mvpm_bytes = Marshalls.base64_to_raw(b64_m)
			if mvpm_bytes.is_empty() or mvpm_bytes.size() > MAX_SINGLE_UNCOMPRESSED_BYTES:
				return {"ok": false, "reason": "uncompressed_size_out_of_bounds"}
			comp_sz_m = mvpm_bytes.size()
		else:
			return {"ok": false, "reason": "unsupported_palette_mesh_encoding"}

		var actual_pm_hash: String = compute_palette_mesh_cas_hash(mvpm_bytes)
		if actual_pm_hash != norm_hash:
			return {"ok": false, "reason": "cas_hash_mismatch", "expected": norm_hash, "actual": actual_pm_hash}
		return {"ok": true, "kind": kind, "cas_hash": norm_hash, "mvpm_bytes": mvpm_bytes, "wire_bytes": comp_sz_m, "raw_bytes": mvpm_bytes.size()}

	elif kind == "character_v2":
		var char_dict: Dictionary = {}
		var comp_sz_c: int = 0
		if encoding == "json" and clean_env.get("data", null) is Dictionary:
			var raw_cs: String = JSON.stringify(clean_env["data"])
			if raw_cs.to_utf8_buffer().size() > MAX_SINGLE_UNCOMPRESSED_BYTES:
				return {"ok": false, "reason": "uncompressed_size_out_of_bounds"}
			char_dict = sanitize_character_for_cas(clean_env["data"] as Dictionary)
			comp_sz_c = raw_cs.to_utf8_buffer().size()
		elif encoding in ["char_zstd_b64", "char_deflate_b64"]:
			var mode_c: int = FileAccess.COMPRESSION_ZSTD if encoding == "char_zstd_b64" else FileAccess.COMPRESSION_DEFLATE
			var dec_c: Dictionary = _decompress_safe(String(clean_env.get("data", "")), raw_size, mode_c)
			if not bool(dec_c.get("ok", false)):
				return dec_c
			var parsed_c: Variant = JSON.parse_string((dec_c["bytes"] as PackedByteArray).get_string_from_utf8())
			if not (parsed_c is Dictionary):
				return {"ok": false, "reason": "invalid_character_json"}
			char_dict = sanitize_character_for_cas(parsed_c as Dictionary)
			comp_sz_c = int(dec_c["compressed_size"])
		else:
			return {"ok": false, "reason": "unsupported_character_encoding"}

		var actual_char_hash: String = compute_character_cas_hash(char_dict)
		if actual_char_hash != norm_hash:
			return {"ok": false, "reason": "cas_hash_mismatch", "expected": norm_hash, "actual": actual_char_hash}
		return {"ok": true, "kind": kind, "cas_hash": norm_hash, "character": char_dict, "wire_bytes": comp_sz_c, "raw_bytes": maxi(raw_size, comp_sz_c)}

	return {"ok": false, "reason": "unknown_cas_kind"}


func _blob_disk_path(hex64: String) -> String:
	return root_dir.path_join(hex64.substr(0, 2)).path_join(hex64 + ".json")


func _index_disk_path() -> String:
	return root_dir.path_join("index.json")


func _load_disk_index() -> void:
	_disk_index.clear()
	_disk_total_bytes = 0
	_access_seq = 0
	var idx_p: String = _index_disk_path()
	if not FileAccess.file_exists(idx_p):
		return
	var raw_txt: String = FileAccess.get_file_as_string(idx_p)
	var jp := JSON.new()
	if jp.parse(raw_txt) != OK or not (jp.data is Dictionary):
		push_error("[ValleyCasStore] Corrupt CAS index at %s: %s" % [idx_p, jp.get_error_message()])
		return
	var parsed: Dictionary = jp.data as Dictionary
	var entries: Dictionary = parsed.get("entries", {}) if parsed.get("entries", null) is Dictionary else {}
	for hx_v in entries.keys():
		var hx: String = String(hx_v).to_lower()
		if hx.length() != 64 or not (entries[hx_v] is Dictionary):
			continue
		var p: String = _blob_disk_path(hx)
		if not FileAccess.file_exists(p):
			continue
		var ed: Dictionary = entries[hx_v]
		var sz: int = maxi(int(ed.get("size", 0)), 1)
		var seq: int = maxi(int(ed.get("seq", 0)), 0)
		_disk_index[hx] = {"size": sz, "seq": seq, "kind": String(ed.get("kind", ""))}
		_disk_total_bytes += sz
		_access_seq = maxi(_access_seq, seq)


func _save_disk_index_if_dirty() -> void:
	if not _index_dirty:
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root_dir))
	var f: FileAccess = FileAccess.open(_index_disk_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"version": 1, "total_bytes": _disk_total_bytes, "entries": _disk_index}) + "\n")
		f.close()
	_index_dirty = false


func _touch_seq(hx: String) -> void:
	_access_seq += 1
	var norm: String = "sha256:" + hx
	if _mem_envelope_meta.has(norm):
		(_mem_envelope_meta[norm] as Dictionary)["seq"] = _access_seq
	if _mem_unpacked_meta.has(norm):
		(_mem_unpacked_meta[norm] as Dictionary)["seq"] = _access_seq
	if _disk_index.has(hx):
		(_disk_index[hx] as Dictionary)["seq"] = _access_seq
		_index_dirty = true


func _erase_mem_envelope(norm: String) -> void:
	if _mem_envelope_meta.has(norm):
		_mem_envelope_bytes = maxi(0, _mem_envelope_bytes - int((_mem_envelope_meta[norm] as Dictionary).get("bytes", 0)))
		_mem_envelope_meta.erase(norm)
	_mem_envelopes.erase(norm)


func _erase_mem_unpacked(norm: String) -> void:
	if _mem_unpacked_meta.has(norm):
		_mem_unpacked_bytes = maxi(0, _mem_unpacked_bytes - int((_mem_unpacked_meta[norm] as Dictionary).get("bytes", 0)))
		_mem_unpacked_meta.erase(norm)
	_mem_unpacked.erase(norm)


func _store_mem_envelope(norm: String, clean_env: Dictionary, byte_est: int = -1) -> void:
	_erase_mem_envelope(norm)
	var b_sz: int = byte_est if byte_est > 0 else maxi(128, _estimate_envelope_wire_bytes(clean_env) + 256)
	_access_seq += 1
	_mem_envelopes[norm] = clean_env
	_mem_envelope_meta[norm] = {"bytes": b_sz, "seq": _access_seq}
	_mem_envelope_bytes += b_sz
	_evict_mem_lru_if_needed()


func _store_mem_unpacked(norm: String, unpacked: Dictionary, byte_est: int = -1) -> void:
	_erase_mem_unpacked(norm)
	var b_sz: int = byte_est if byte_est > 0 else maxi(256, int(unpacked.get("raw_bytes", unpacked.get("wire_bytes", 1024))))
	_access_seq += 1
	_mem_unpacked[norm] = unpacked
	_mem_unpacked_meta[norm] = {"bytes": b_sz, "seq": _access_seq}
	_mem_unpacked_bytes += b_sz
	_evict_mem_lru_if_needed()


func _evict_mem_lru_if_needed() -> void:
	if _mem_envelope_bytes > max_mem_envelope_bytes:
		var epairs: Array = []
		for nk in _mem_envelope_meta.keys():
			var info: Dictionary = _mem_envelope_meta[nk]
			epairs.append([int(info.get("seq", 0)), String(nk)])
		epairs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
		for ep in epairs:
			if _mem_envelope_bytes <= max_mem_envelope_bytes:
				break
			_erase_mem_envelope(String(ep[1]))
	if _mem_unpacked_bytes > max_mem_unpacked_bytes:
		var upairs: Array = []
		for nk2 in _mem_unpacked_meta.keys():
			var info2: Dictionary = _mem_unpacked_meta[nk2]
			upairs.append([int(info2.get("seq", 0)), String(nk2)])
		upairs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
		for up in upairs:
			if _mem_unpacked_bytes <= max_mem_unpacked_bytes:
				break
			_erase_mem_unpacked(String(up[1]))


func _evict_lru_if_needed() -> void:
	if _disk_total_bytes <= max_disk_bytes:
		return
	var pairs: Array = []
	for hx in _disk_index.keys():
		var info: Dictionary = _disk_index[hx]
		pairs.append([int(info.get("seq", 0)), String(hx), int(info.get("size", 0))])
	pairs.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for item in pairs:
		if _disk_total_bytes <= max_disk_bytes:
			break
		var hx_ev: String = item[1]
		var sz_ev: int = int(item[2])
		var p_ev: String = _blob_disk_path(hx_ev)
		if FileAccess.file_exists(p_ev):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p_ev))
		_disk_index.erase(hx_ev)
		_erase_mem_envelope("sha256:" + hx_ev)
		_erase_mem_unpacked("sha256:" + hx_ev)
		_disk_total_bytes = maxi(0, _disk_total_bytes - sz_ev)
		evicted_blobs += 1
		_index_dirty = true


func _purge_corrupt_disk_blob(hx: String) -> void:
	var norm: String = "sha256:" + hx
	_erase_mem_envelope(norm)
	_erase_mem_unpacked(norm)
	var p: String = _blob_disk_path(hx)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	if _disk_index.has(hx):
		_disk_total_bytes = maxi(0, _disk_total_bytes - int((_disk_index[hx] as Dictionary).get("size", 0)))
		_disk_index.erase(hx)
		_index_dirty = true
		_save_disk_index_if_dirty()


func has_blob(cas_hash: String, record_stat: bool = false) -> bool:
	var hx: String = hex_from_cas_hash(cas_hash)
	if hx.is_empty():
		return false
	var norm: String = "sha256:" + hx
	if _mem_unpacked.has(norm) or _mem_envelopes.has(norm):
		_touch_seq(hx)
		if record_stat:
			hits += 1
		return true
	if _disk_index.has(hx) and FileAccess.file_exists(_blob_disk_path(hx)):
		_touch_seq(hx)
		if record_stat:
			hits += 1
		return true
	if record_stat:
		misses += 1
	return false


func find_missing(cas_hashes: Array) -> Array[String]:
	var missing: Array[String] = []
	var seen: Dictionary = {}
	for hv in cas_hashes:
		var norm: String = String(hv).strip_edges().to_lower()
		if not is_valid_cas_hash(norm) or seen.has(norm):
			continue
		seen[norm] = true
		if not has_blob(norm, false):
			missing.append(norm)
	return missing


func get_unpacked(cas_hash: String, record_stat: bool = true) -> Dictionary:
	var hx: String = hex_from_cas_hash(cas_hash)
	if hx.is_empty():
		if record_stat:
			misses += 1
		return {}
	var norm: String = "sha256:" + hx
	if _mem_unpacked.has(norm):
		_touch_seq(hx)
		if record_stat:
			hits += 1
		return _mem_unpacked[norm]

	var env: Dictionary = {}
	if _mem_envelopes.has(norm):
		env = _mem_envelopes[norm]
	else:
		var p: String = _blob_disk_path(hx)
		if FileAccess.file_exists(p):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
			if parsed is Dictionary:
				env = parsed as Dictionary
	if env.is_empty():
		if record_stat:
			misses += 1
		return {}

	var unpacked: Dictionary = unpack_and_verify_envelope(norm, env)
	if not bool(unpacked.get("ok", false)):
		# 磁盘缓存若被外部篡改则自动剔除
		_purge_corrupt_disk_blob(hx)
		rejected_blobs += 1
		if record_stat:
			misses += 1
		return {}

	var clean_env: Dictionary = _sanitize_envelope(norm, env)
	_store_mem_envelope(norm, clean_env)
	_store_mem_unpacked(norm, unpacked)
	_touch_seq(hx)
	if record_stat:
		hits += 1
	return unpacked


func get_blob_envelope(cas_hash: String) -> Dictionary:
	var hx: String = hex_from_cas_hash(cas_hash)
	if hx.is_empty():
		return {}
	var norm: String = "sha256:" + hx
	if _mem_envelopes.has(norm):
		_touch_seq(hx)
		return (_mem_envelopes[norm] as Dictionary).duplicate(true)
	var p: String = _blob_disk_path(hx)
	if FileAccess.file_exists(p):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if parsed is Dictionary:
			var verified: Dictionary = unpack_and_verify_envelope(norm, parsed as Dictionary)
			if not bool(verified.get("ok", false)):
				_purge_corrupt_disk_blob(hx)
				rejected_blobs += 1
				return {}
			var clean_env: Dictionary = _sanitize_envelope(norm, parsed as Dictionary)
			_store_mem_envelope(norm, clean_env)
			_store_mem_unpacked(norm, verified)
			_touch_seq(hx)
			return clean_env.duplicate(true)
		_purge_corrupt_disk_blob(hx)
		rejected_blobs += 1
	return {}


func put_blob(cas_hash: String, envelope: Dictionary, persist_disk: bool = true, flush_index: bool = true) -> Dictionary:
	var norm: String = cas_hash.strip_edges().to_lower()
	var unpacked: Dictionary = unpack_and_verify_envelope(norm, envelope)
	if not bool(unpacked.get("ok", false)):
		rejected_blobs += 1
		return unpacked

	var hx: String = norm.substr(7)
	var clean_env: Dictionary = _sanitize_envelope(norm, envelope)
	var env_txt: String = JSON.stringify(clean_env) + "\n"
	var byte_len: int = env_txt.to_utf8_buffer().size()
	_store_mem_envelope(norm, clean_env, byte_len)
	_store_mem_unpacked(norm, unpacked)

	if persist_disk:
		if byte_len <= max_disk_bytes:
			var sub_dir: String = root_dir.path_join(hx.substr(0, 2))
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(sub_dir))
			var p: String = _blob_disk_path(hx)
			var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
			if f != null:
				f.store_string(env_txt)
				f.close()
				if _disk_index.has(hx):
					_disk_total_bytes = maxi(0, _disk_total_bytes - int((_disk_index[hx] as Dictionary).get("size", 0)))
				_access_seq += 1
				_disk_index[hx] = {
					"size": byte_len,
					"seq": _access_seq,
					"kind": String(unpacked.get("kind", ""))
				}
				_disk_total_bytes += byte_len
				_index_dirty = true
				_evict_lru_if_needed()
				if flush_index:
					_save_disk_index_if_dirty()

	return {
		"ok": true,
		"cas_hash": norm,
		"kind": String(unpacked.get("kind", "")),
		"wire_bytes": int(unpacked.get("wire_bytes", 0))
	}


func put_blobs_batch(blobs_dict: Dictionary, persist_disk: bool = true) -> Dictionary:
	var total_est: int = 0
	for k in blobs_dict.keys():
		if blobs_dict[k] is Dictionary:
			total_est += _estimate_envelope_wire_bytes(blobs_dict[k] as Dictionary)
	if total_est > MAX_BUNDLE_TOTAL_BLOB_BYTES:
		rejected_blobs += blobs_dict.size()
		return {
			"ok": false,
			"reason": "bundle_total_blob_bytes_exceeded",
			"estimated_bytes": total_est,
			"max_bytes": MAX_BUNDLE_TOTAL_BLOB_BYTES
		}

	var accepted: Array[String] = []
	var rejected: Dictionary = {}
	var bytes_stored: int = 0
	for k in blobs_dict.keys():
		var h_str: String = String(k).strip_edges().to_lower()
		if not (blobs_dict[k] is Dictionary):
			rejected[h_str] = "invalid_envelope_dict"
			rejected_blobs += 1
			continue
		if _mem_unpacked.has(h_str) or not get_unpacked(h_str, false).is_empty():
			# 本地已校验持有完整无篡改的该内容指纹，直接跳过重复解包落盘
			accepted.append(h_str)
			continue
		var res: Dictionary = put_blob(h_str, blobs_dict[k] as Dictionary, persist_disk, false)
		if bool(res.get("ok", false)):
			accepted.append(h_str)
			bytes_stored += int(res.get("wire_bytes", 0))
		else:
			rejected[h_str] = String(res.get("reason", "put_failed"))

	if persist_disk:
		_save_disk_index_if_dirty()

	return {
		"ok": rejected.is_empty(),
		"accepted": accepted,
		"rejected": rejected,
		"bytes_stored": bytes_stored
	}


func clear_all(remove_disk: bool = false) -> void:
	_mem_envelopes.clear()
	_mem_unpacked.clear()
	_mem_envelope_meta.clear()
	_mem_unpacked_meta.clear()
	_mem_envelope_bytes = 0
	_mem_unpacked_bytes = 0
	if remove_disk:
		for hx in _disk_index.keys():
			var p: String = _blob_disk_path(String(hx))
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		if FileAccess.file_exists(_index_disk_path()):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(_index_disk_path()))
		_disk_index.clear()
		_disk_total_bytes = 0
		_index_dirty = false


func get_stats() -> Dictionary:
	return {
		"root_dir": root_dir,
		"mem_entries": _mem_unpacked.size(),
		"mem_unpacked_bytes": _mem_unpacked_bytes,
		"mem_envelope_bytes": _mem_envelope_bytes,
		"disk_entries": _disk_index.size(),
		"disk_bytes": _disk_total_bytes,
		"max_disk_bytes": max_disk_bytes,
		"hits": hits,
		"misses": misses,
		"rejected_blobs": rejected_blobs,
		"evicted_blobs": evicted_blobs
	}
