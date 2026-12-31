extends RefCounted
class_name IsleReservations
## Pure-runtime unified reservation & occupancy hub (zero IsleSave v9 persistence).
## Consolidates outdoor seats, indoor 4-tuple seats, long-term duty targets, and
## fish shadow claims behind one monotonic-token, owner-checked interface.

const PREFIX_OUTDOOR_SEAT := "outdoor_seat:"
const PREFIX_INDOOR_SEAT := "indoor_seat:"
const PREFIX_DUTY := "duty:"
const PREFIX_FISH_SHADOW := "fish_shadow:"

var _seq: int = 0
# key -> {"owner": String, "until_ms": int, "token": int}
# until_ms == 0 means non-expiring (released explicitly); until_ms > 0 expires by ticks_msec.
var _entries: Dictionary = {}


static func _norm_owner(owner_id: String) -> String:
	return owner_id.strip_edges().to_lower()


static func _resolve_now_ms(now_ms: int) -> int:
	return Time.get_ticks_msec() if now_ms < 0 else now_ms


func _is_entry_expired(rec: Dictionary, t_now: int) -> bool:
	var until_ms: int = int(rec.get("until_ms", 0))
	return until_ms > 0 and until_ms <= t_now


func purge_expired(now_ms: int = -1) -> void:
	var t_now: int = _resolve_now_ms(now_ms)
	var dead: Array[String] = []
	for k_v in _entries.keys():
		var rec: Dictionary = _entries[k_v] as Dictionary
		if _is_entry_expired(rec, t_now):
			dead.append(String(k_v))
	for dk in dead:
		_entries.erase(dk)


func claim(key: String, owner_id: String, ttl_ms: int = 0, now_ms: int = -1) -> int:
	var k_clean := key.strip_edges()
	var who := _norm_owner(owner_id)
	if k_clean.is_empty() or who.is_empty():
		return 0
	var t_now: int = _resolve_now_ms(now_ms)
	if _entries.has(k_clean):
		var cur: Dictionary = _entries[k_clean] as Dictionary
		if _is_entry_expired(cur, t_now):
			_entries.erase(k_clean)
		else:
			var cur_owner := String(cur.get("owner", ""))
			if cur_owner != who:
				return 0
	_seq += 1
	var until_v: int = (t_now + maxi(1000, ttl_ms)) if ttl_ms > 0 else 0
	_entries[k_clean] = {"owner": who, "until_ms": until_v, "token": _seq}
	return _seq


func is_claimed(key: String, ignore_owner: String = "", now_ms: int = -1) -> bool:
	var owner := get_owner(key, now_ms)
	if owner.is_empty():
		return false
	var ign := _norm_owner(ignore_owner)
	return ign.is_empty() or owner != ign


func get_owner(key: String, now_ms: int = -1) -> String:
	var k_clean := key.strip_edges()
	if k_clean.is_empty() or not _entries.has(k_clean):
		return ""
	var rec: Dictionary = _entries[k_clean] as Dictionary
	if _is_entry_expired(rec, _resolve_now_ms(now_ms)):
		_entries.erase(k_clean)
		return ""
	return String(rec.get("owner", ""))


func get_token(key: String, owner_id: String = "", now_ms: int = -1) -> int:
	var k_clean := key.strip_edges()
	if k_clean.is_empty() or not _entries.has(k_clean):
		return 0
	var rec: Dictionary = _entries[k_clean] as Dictionary
	if _is_entry_expired(rec, _resolve_now_ms(now_ms)):
		_entries.erase(k_clean)
		return 0
	var who := _norm_owner(owner_id)
	if not who.is_empty() and String(rec.get("owner", "")) != who:
		return 0
	return int(rec.get("token", 0))


func owns(key: String, owner_id: String, token: int = 0, now_ms: int = -1) -> bool:
	var k_clean := key.strip_edges()
	var who := _norm_owner(owner_id)
	if k_clean.is_empty() or who.is_empty() or not _entries.has(k_clean):
		return false
	var rec: Dictionary = _entries[k_clean] as Dictionary
	if _is_entry_expired(rec, _resolve_now_ms(now_ms)):
		_entries.erase(k_clean)
		return false
	if String(rec.get("owner", "")) != who:
		return false
	if token > 0 and int(rec.get("token", 0)) != token:
		return false
	return true


func release(key: String, owner_id: String = "", token: int = 0) -> bool:
	var k_clean := key.strip_edges()
	if k_clean.is_empty() or not _entries.has(k_clean):
		return false
	var rec: Dictionary = _entries[k_clean] as Dictionary
	var who := _norm_owner(owner_id)
	if not who.is_empty() and String(rec.get("owner", "")) != who:
		return false
	if token > 0 and int(rec.get("token", 0)) != token:
		return false
	_entries.erase(k_clean)
	return true


func release_owner(owner_id: String, key_prefix: String = "") -> int:
	var who := _norm_owner(owner_id)
	if who.is_empty():
		return 0
	var rm: Array[String] = []
	for k_v in _entries.keys():
		var ks := String(k_v)
		if not key_prefix.is_empty() and not ks.begins_with(key_prefix):
			continue
		var rec: Dictionary = _entries[k_v] as Dictionary
		if String(rec.get("owner", "")) == who:
			rm.append(ks)
	for dk in rm:
		_entries.erase(dk)
	return rm.size()


func clear_prefix(key_prefix: String) -> int:
	if key_prefix.is_empty():
		var n := _entries.size()
		_entries.clear()
		return n
	var rm: Array[String] = []
	for k_v in _entries.keys():
		var ks := String(k_v)
		if ks.begins_with(key_prefix):
			rm.append(ks)
	for dk in rm:
		_entries.erase(dk)
	return rm.size()


func list_by_prefix(key_prefix: String, now_ms: int = -1) -> Dictionary:
	purge_expired(now_ms)
	var out: Dictionary = {}
	for k_v in _entries.keys():
		var ks := String(k_v)
		if not key_prefix.is_empty() and not ks.begins_with(key_prefix):
			continue
		var bare := ks.trim_prefix(key_prefix) if not key_prefix.is_empty() else ks
		out[bare] = String((_entries[k_v] as Dictionary).get("owner", ""))
	return out


func clear() -> void:
	_entries.clear()
	_seq = 0
