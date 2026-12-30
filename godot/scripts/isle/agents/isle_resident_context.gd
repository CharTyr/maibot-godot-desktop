extends RefCounted
## Portable, resident-owned context. No dependency on a particular Agent's private store.
## The existing editable document is the sole persistent copy of long-term notes.

const HEADER := "## 长期记忆"
const MAX_NOTES := 8
const MAX_NOTE_CHARS := 96


static func _section(lines: PackedStringArray) -> Dictionary:
	var start := -1
	var stop := lines.size()
	var notes: Array[String] = []
	var indexes: Array[int] = []
	for i in lines.size():
		var line := lines[i].strip_edges()
		if line == HEADER:
			if start >= 0:
				return {"ok": false, "reason": "ambiguous_memory_section"}
			start = i
		elif start >= 0 and stop == lines.size():
			if line.begins_with("## ") or line.begins_with("# "):
				stop = i
			elif line.begins_with("- "):
				notes.append(line.substr(2).strip_edges())
				indexes.append(i)
	return {"ok": true, "start": start, "stop": stop, "notes": notes, "indexes": indexes}


static func _valid_note(value: Variant) -> bool:
	if not value is String or value.strip_edges().is_empty() or value.length() > MAX_NOTE_CHARS:
		return false
	for c in value:
		if c.unicode_at(0) < 32 or c in ["\u007f", "\u2028", "\u2029"]:
			return false
	return true


static func update_memory(villagers: Variant, cid: String, args: Dictionary) -> Dictionary:
	if not args.get("memory") is Dictionary or args.has("text"):
		return {"ok": false, "reason": "invalid_params"}
	var doc: Dictionary = villagers.document(cid)
	if int(args.revision) != int(doc.revision):
		return {"ok": false, "reason": "document_changed"}
	var change: Dictionary = args.memory
	var op: Variant = change.get("op")
	var old: Variant = change.get("old_text")
	var new_note: Variant = change.get("text")
	if op not in ["add", "replace", "remove"] or (op != "add" and not _valid_note(old)) or (op != "remove" and not _valid_note(new_note)):
		return {"ok": false, "reason": "invalid_memory"}
	var raw := String(doc.text)
	var lines := raw.split("\n")
	var section := _section(lines)
	if not section.ok:
		return section
	var notes: Array = section.notes
	var index := -1
	if op != "add":
		if notes.count(old.strip_edges()) != 1:
			return {"ok": false, "reason": "memory_not_unique"}
		index = notes.find(old.strip_edges())
	if op != "remove":
		new_note = new_note.strip_edges()
		if notes.has(new_note):
			if op == "add" or notes[index] == new_note:
				return {"ok": true, "revision": doc.revision, "document_revision": doc.revision, "unchanged": true}
			return {"ok": false, "reason": "duplicate_memory"}
	match op:
		"add":
			if notes.size() >= MAX_NOTES:
				return {"ok": false, "reason": "memory_full"}
			if section.start < 0:
				if not raw.is_empty() and not raw.ends_with("\n"):
					lines.append("")
				lines.append(HEADER)
				lines.append("- " + new_note)
			else:
				lines.insert(section.start + 1, "- " + new_note)
		"replace":
			lines[section.indexes[index]] = "- " + new_note
		"remove":
			lines.remove_at(section.indexes[index])
	var written: Dictionary = villagers.write_document(cid, "\n".join(lines), int(doc.revision))
	if written.ok:
		written["document_revision"] = written.revision
	return written


static func build(cid: String, state: Variant, obs: Dictionary, base: Dictionary, page: Dictionary,
		activity: Dictionary, chat: Array) -> Dictionary:
	var result := {
		"char_id": cid, "stream_id": page.stream_id, "cursor": page.latest_cursor,
		"memory_scope": "maivalley/%s/%s" % [page.stream_id, cid],
		"activity": activity, "scene": {}, "recent": [], "private_chat": [], "memory": [],
		"unread_private_chat_count": base.get("unread_private_chat_count", 0),
		"world_epoch": base.world_epoch,
	}
	for key in ["name", "role", "home_id", "document", "body", "wallet", "region", "cell",
			"control_owner", "control_gen", "moving", "walk_state", "fishing_state", "swimming"]:
		if obs.has(key):
			result[key] = obs[key]
	if state != null and "traits" in state:
		result["traits"] = state.traits
		result["hobbies"] = state.hobbies
		result["chronotype"] = state.chronotype
	var scene: Dictionary = obs.scene
	for key in ["time", "weather", "site", "room", "home_id", "activity", "people", "can_talk", "conversation", "pending_invite"]:
		if scene.has(key):
			result.scene[key] = scene[key]
	var section := _section(String(obs.document.text).split("\n"))
	if section.ok:
		for note in section.notes:
			if _valid_note(note) and not result.memory.has(note):
				result.memory.append(note)
			if result.memory.size() >= MAX_NOTES:
				break
	for fact in obs.journal:
		if result.recent.size() >= 8:
			break
		result.recent.append({"id": fact.id, "stamp": fact.stamp, "kind": fact.kind, "summary": String(fact.summary).left(160)})
	for msg in chat:
		result.private_chat.append({"msg_id": msg.msg_id, "sender": msg.sender,
			"text": String(msg.text).left(240), "timestamp_unix": msg.timestamp_unix})
	return result.duplicate(true)
