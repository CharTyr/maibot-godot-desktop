extends RefCounted
## Per-world-slot, per-resident isolated private chat persistence.
## Stores each resident's private chat strictly in:
##   user://worlds/<slot>/private_chat/<resident_key>.json
## (or volatile in-memory only when `slot` is empty).
## Isolation guarantees:
##   - Resident A can NEVER read or list Resident B's chat.
##   - Never writes into journal_ledger, public bubbles, or home_bundles.
## Unread count direction:
##   - `unread_for_player` (`unread_count`, viewer="player"): messages sent by resident/agent
##     that the player has not read yet (for HUD avatar badge).
##   - `unread_for_resident` (viewer="resident"): messages sent by player that the resident/agent
##     has not read yet (for self.observe / offline_summary / chat.history).

const MAX_MESSAGES_PER_RESIDENT: int = 300
const SCHEMA_VERSION: int = 2

var _slot: String = ""
# resident_key -> {"messages": Array[Dictionary], "unread_for_player": int, "unread_for_resident": int, "next_seq": int}
var _buckets: Dictionary = {}


static func sanitize_resident_key(cid: String) -> String:
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or key.length() > 48:
		return ""
	for i in range(key.length()):
		var ch := key.unicode_at(i)
		var is_lower := (ch >= 97 and ch <= 122)
		var is_digit := (ch >= 48 and ch <= 57)
		var is_under := (ch == 95)
		if not (is_lower or is_digit or is_under):
			return ""
	return key


static func sanitize_slot(raw_slot: String) -> String:
	var s := raw_slot.strip_edges()
	if s.is_empty():
		return ""
	if not s.is_valid_ascii_identifier() or s.length() > 64:
		return ""
	return s


func set_slot(slot: String) -> void:
	var clean := sanitize_slot(slot)
	if clean != _slot:
		_slot = clean
		_buckets.clear()


func reset_cache() -> void:
	_buckets.clear()


func get_slot() -> String:
	return _slot


func get_storage_path(cid: String) -> String:
	if _slot.is_empty():
		return ""
	var rkey := sanitize_resident_key(cid)
	if rkey.is_empty():
		return ""
	return "user://worlds/%s/private_chat/%s.json" % [_slot, rkey]


func _ensure_bucket(rkey: String) -> Dictionary:
	if _buckets.has(rkey):
		return _buckets[rkey]
	var bucket := {
		"messages": [],
		"unread_for_player": 0,
		"unread_for_resident": 0,
		"next_seq": 1,
	}
	var path := get_storage_path(rkey)
	if not path.is_empty() and FileAccess.file_exists(path):
		var raw_txt := FileAccess.get_file_as_string(path)
		var parsed: Variant = JSON.parse_string(raw_txt)
		if parsed is Dictionary:
			var pd: Dictionary = parsed
			if String(pd.get("resident_key", rkey)) == rkey:
				var raw_msgs: Variant = pd.get("messages", [])
				var inferred_res_unread := 0
				if raw_msgs is Array:
					var loaded_msgs: Array = []
					var max_seq := 0
					for mv in (raw_msgs as Array):
						if mv is Dictionary:
							var md: Dictionary = (mv as Dictionary).duplicate(true)
							max_seq = maxi(max_seq, int(md.get("seq", 0)))
							if String(md.get("sender", "")) == "player" and not bool(md.get("read_by_resident", false)):
								inferred_res_unread += 1
							loaded_msgs.append(md)
					if loaded_msgs.size() > MAX_MESSAGES_PER_RESIDENT:
						loaded_msgs = loaded_msgs.slice(loaded_msgs.size() - MAX_MESSAGES_PER_RESIDENT)
					bucket["messages"] = loaded_msgs
					bucket["next_seq"] = maxi(int(pd.get("next_seq", max_seq + 1)), max_seq + 1)
				bucket["unread_for_player"] = maxi(0, int(pd.get("unread_for_player", pd.get("unread_count", 0))))
				if pd.has("unread_for_resident"):
					bucket["unread_for_resident"] = maxi(0, int(pd.get("unread_for_resident", 0)))
				else:
					bucket["unread_for_resident"] = inferred_res_unread
	_buckets[rkey] = bucket
	return bucket


func _persist_bucket(rkey: String, bucket: Dictionary) -> bool:
	var path := get_storage_path(rkey)
	if path.is_empty():
		return true
	var abs_path := ProjectSettings.globalize_path(path)
	var abs_dir := abs_path.get_base_dir()
	var mk_err := DirAccess.make_dir_recursive_absolute(abs_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(abs_dir):
		return false
	var payload := {
		"schema": "mai_valley_private_chat_v2",
		"version": SCHEMA_VERSION,
		"resident_key": rkey,
		"unread_count": int(bucket.get("unread_for_player", 0)),
		"unread_for_player": int(bucket.get("unread_for_player", 0)),
		"unread_for_resident": int(bucket.get("unread_for_resident", 0)),
		"next_seq": int(bucket.get("next_seq", 1)),
		"messages": bucket.get("messages", []),
	}
	var tmp_abs := abs_path + ".tmp"
	var fa := FileAccess.open(tmp_abs, FileAccess.WRITE)
	if fa == null:
		return false
	fa.store_string(JSON.stringify(payload, "  ", false) + "\n")
	fa.close()
	var rn_err := DirAccess.rename_absolute(tmp_abs, abs_path)
	if rn_err != OK:
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)
		rn_err = DirAccess.rename_absolute(tmp_abs, abs_path)
	return rn_err == OK


func append_message(cid: String, sender: String, text: String, meta: Dictionary = {}) -> Dictionary:
	var rkey := sanitize_resident_key(cid)
	if rkey.is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	var sender_s := sender.strip_edges().to_lower()
	if sender_s.is_empty():
		return {"ok": false, "reason": "invalid_sender"}
	var text_s := text.strip_edges()
	if text_s.is_empty():
		return {"ok": false, "reason": "empty_message"}

	var bucket := _ensure_bucket(rkey)
	var seq := int(bucket.get("next_seq", 1))
	bucket["next_seq"] = seq + 1
	var ts := int(meta.get("timestamp_unix", int(Time.get_unix_time_from_system())))
	var from_player := (sender_s == "player")
	var msg := {
		"msg_id": "pchat_%s_%d" % [rkey, seq],
		"seq": seq,
		"char_id": rkey,
		"sender": sender_s,
		"text": text_s,
		"timestamp_unix": ts,
		"read": from_player,
		"read_by_player": from_player,
		"read_by_resident": not from_player,
		"meta": meta.duplicate(true),
	}
	var msgs: Array = bucket["messages"]
	msgs.append(msg)
	while msgs.size() > MAX_MESSAGES_PER_RESIDENT:
		msgs.pop_front()
	bucket["messages"] = msgs
	if from_player:
		bucket["unread_for_resident"] = int(bucket.get("unread_for_resident", 0)) + 1
	else:
		bucket["unread_for_player"] = int(bucket.get("unread_for_player", 0)) + 1
	var saved := _persist_bucket(rkey, bucket)
	var u_player := int(bucket.get("unread_for_player", 0))
	var u_res := int(bucket.get("unread_for_resident", 0))
	return {
		"ok": true,
		"persisted": (not _slot.is_empty()) and saved,
		"message": msg.duplicate(true),
		"unread_count": u_player,
		"unread_for_player": u_player,
		"unread_for_resident": u_res,
	}


func get_history(cid: String, limit: int = 50) -> Array[Dictionary]:
	var rkey := sanitize_resident_key(cid)
	if rkey.is_empty():
		return []
	var bucket := _ensure_bucket(rkey)
	var msgs: Array = bucket.get("messages", [])
	var start_idx := 0
	if limit > 0 and msgs.size() > limit:
		start_idx = msgs.size() - limit
	var out: Array[Dictionary] = []
	for i in range(start_idx, msgs.size()):
		if msgs[i] is Dictionary:
			out.append((msgs[i] as Dictionary).duplicate(true))
	return out


func get_unread_count(cid: String, viewer: String = "player") -> int:
	var rkey := sanitize_resident_key(cid)
	if rkey.is_empty():
		return 0
	var bucket := _ensure_bucket(rkey)
	var v_l := viewer.strip_edges().to_lower()
	if v_l == "resident" or v_l == "agent":
		return maxi(0, int(bucket.get("unread_for_resident", 0)))
	return maxi(0, int(bucket.get("unread_for_player", 0)))


func mark_read(cid: String, viewer: String = "player") -> void:
	var rkey := sanitize_resident_key(cid)
	if rkey.is_empty():
		return
	var bucket := _ensure_bucket(rkey)
	var v_l := viewer.strip_edges().to_lower()
	var msgs: Array = bucket.get("messages", [])
	if v_l == "resident" or v_l == "agent":
		bucket["unread_for_resident"] = 0
		for mv in msgs:
			if mv is Dictionary:
				(mv as Dictionary)["read_by_resident"] = true
	else:
		bucket["unread_for_player"] = 0
		for mv in msgs:
			if mv is Dictionary:
				var md: Dictionary = mv
				md["read"] = true
				md["read_by_player"] = true
	_persist_bucket(rkey, bucket)


func clear_resident(cid: String) -> void:
	var rkey := sanitize_resident_key(cid)
	if rkey.is_empty():
		return
	_buckets.erase(rkey)
	var path := get_storage_path(rkey)
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
