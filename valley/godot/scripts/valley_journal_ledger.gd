extends RefCounted
## Persistent factual journal ledger shared by both the island journal and each resident's card.
## Records ONLY real executed actions & outcomes (resident, item, location, time, source, outcome),
## merges continuous reading progress within a single reading session via `merge_key`,
## and never fabricates unexecuted actions or pre-assumed outcomes.

const MAX_ENTRIES: int = 160

const VALID_SOURCES: Array[String] = [
	"live",
	"autonomous",
	"player",
	"agent",
	"background_sim",
	"offline_catchup",
]

var entries: Array[Dictionary] = []
var _seq: int = 0


func clear() -> void:
	entries.clear()


func export_entries() -> Array:
	var out: Array = []
	for e in entries:
		out.append(e.duplicate(true))
	return out


func import_entries(raw: Array) -> void:
	entries.clear()
	for v in raw:
		if v is Dictionary:
			entries.append((v as Dictionary).duplicate(true))
	if entries.size() > MAX_ENTRIES:
		entries = entries.slice(entries.size() - MAX_ENTRIES)


static func validate_entries(raw: Variant) -> Dictionary:
	if not (raw is Array):
		return {"ok": false, "reason": "invalid_journal"}
	var arr: Array = raw
	if arr.size() > MAX_ENTRIES * 2:
		return {"ok": false, "reason": "invalid_journal_size"}
	for v in arr:
		if not (v is Dictionary):
			return {"ok": false, "reason": "invalid_journal_entry"}
		var d: Dictionary = v
		for req_s in ["entry_id", "kind", "char_id", "summary", "source", "outcome"]:
			if typeof(d.get(req_s, null)) != TYPE_STRING or String(d[req_s]).strip_edges().is_empty():
				return {"ok": false, "reason": "invalid_journal_entry"}
		if not (String(d["source"]) in VALID_SOURCES):
			return {"ok": false, "reason": "invalid_journal_source"}
		var parts: Variant = d.get("participants", [])
		if not (parts is Array):
			return {"ok": false, "reason": "invalid_journal_participants"}
		for pv in (parts as Array):
			if typeof(pv) != TYPE_STRING or String(pv).strip_edges().is_empty():
				return {"ok": false, "reason": "invalid_journal_participants"}
		var ts_v: Variant = d.get("timestamp_unix", 0)
		if not (ts_v is int or ts_v is float) or not is_finite(float(ts_v)) or float(ts_v) < 0.0:
			return {"ok": false, "reason": "invalid_journal_time"}
		var hr_v: Variant = d.get("solar_hour", 10.5)
		if not (hr_v is int or hr_v is float) or not is_finite(float(hr_v)) or float(hr_v) < 0.0 or float(hr_v) > 24.0:
			return {"ok": false, "reason": "invalid_journal_hour"}
		if d.has("detail") and not (d["detail"] is Dictionary):
			return {"ok": false, "reason": "invalid_journal_detail"}
	return {"ok": true, "reason": ""}


static func scene_display_name(scene_path: String) -> String:
	var p := scene_path.strip_edges()
	if p.is_empty():
		return "岛上"
	for fs in ValleyWorldTopology.FORMAL_SCENES:
		if String(fs.get("path", "")) == p:
			return String(fs.get("title", "晴风小岛"))
	if p.begins_with("interior://"):
		var hk := p.trim_prefix("interior://").split("#")[0]
		if ValleyWorldTopology.FORMAL_HOMES.has(hk):
			return String(ValleyWorldTopology.FORMAL_HOMES[hk].get("title", "小屋"))
		if ValleyWorldTopology.HOMES.has(hk):
			return String(ValleyWorldTopology.HOMES[hk].get("title", "屋里"))
		return "屋里"
	for bs in ValleyWorldTopology.BUILTIN_SCENES:
		if String(bs.get("path", "")) == p:
			var t := String(bs.get("title", ""))
			if not t.is_empty():
				return t
	return "屋里" if ("indoor" in p or "cottage" in p) else "岛上"


static func _normalize_source(raw: String) -> String:
	var s := raw.strip_edges().to_lower()
	if s in VALID_SOURCES:
		return s
	return "autonomous"


static func _format_reading_summary(
	place_s: String,
	title_s: String,
	start_prog: float,
	end_prog: float,
	outcome: String,
	returned_to: String
) -> String:
	var pct := int(roundf(clampf(end_prog, 0.0, 1.0) * 100.0))
	var loc_prefix := "在%s" % place_s if not place_s.is_empty() else ""
	if outcome == "completed":
		if end_prog >= 0.995:
			return "%s读完了《%s》" % [loc_prefix, title_s]
		if returned_to == "world_surface":
			return "%s读了一段《%s》（读至%d%%），放回了桌面" % [loc_prefix, title_s, pct]
		return "%s读了一段《%s》（读至%d%%），收进了口袋" % [loc_prefix, title_s, pct]
	if outcome == "interrupted":
		if end_prog > start_prog + 0.005:
			return "%s读了一段《%s》（读至%d%%）" % [loc_prefix, title_s, pct]
		return "%s翻看了几页《%s》" % [loc_prefix, title_s]
	if end_prog > start_prog + 0.015:
		return "%s读着《%s》（已读至%d%%）" % [loc_prefix, title_s, pct]
	return "%s翻开了《%s》" % [loc_prefix, title_s]


func record_fact(fact: Dictionary) -> Dictionary:
	var cid := String(fact.get("char_id", "")).strip_edges()
	var summary := String(fact.get("summary", "")).strip_edges()
	var kind := String(fact.get("kind", "daily")).strip_edges().to_lower()
	if cid.is_empty() or summary.is_empty() or kind.is_empty():
		return {}
	var scene_path := String(fact.get("scene_path", "")).strip_edges()
	if scene_path.begins_with("guest://"):
		return {}

	var ts := int(fact.get("timestamp_unix", int(Time.get_unix_time_from_system())))
	if ts < 0:
		ts = int(Time.get_unix_time_from_system())
	var hr := clampf(float(fact.get("solar_hour", 10.5)), 0.0, 24.0)
	var src := _normalize_source(String(fact.get("source", "autonomous")))
	var outcome := String(fact.get("outcome", "done")).strip_edges()
	if outcome.is_empty():
		outcome = "done"
	var icon := String(fact.get("icon", "leaf")).strip_edges()
	if icon.is_empty():
		icon = "leaf"
	var merge_key := String(fact.get("merge_key", "")).strip_edges()
	var scene_name := String(fact.get("scene_name", "")).strip_edges()
	if scene_name.is_empty():
		scene_name = scene_display_name(scene_path)

	var parts: Array = []
	var raw_parts: Variant = fact.get("participants", [])
	if raw_parts is Array:
		for pv in (raw_parts as Array):
			var ps := String(pv).strip_edges()
			if not ps.is_empty() and not parts.has(ps):
				parts.append(ps)
	if not parts.has(cid):
		parts.push_front(cid)

	var detail_in: Dictionary = (fact.get("detail", {}) as Dictionary).duplicate(true) if fact.get("detail", null) is Dictionary else {}

	if not merge_key.is_empty():
		for i in range(entries.size() - 1, -1, -1):
			var existing: Dictionary = entries[i]
			if String(existing.get("merge_key", "")) == merge_key:
				existing["timestamp_unix"] = maxi(int(existing.get("timestamp_unix", 0)), ts)
				existing["solar_hour"] = snappedf(hr, 0.01)
				existing["outcome"] = outcome
				existing["summary"] = summary
				existing["icon"] = icon
				if src in ["offline_catchup", "background_sim", "player", "agent"]:
					existing["source"] = src
				var ex_parts: Array = existing.get("participants", []) if existing.get("participants", null) is Array else []
				for p_add in parts:
					if not ex_parts.has(p_add):
						ex_parts.append(p_add)
				existing["participants"] = ex_parts
				var ex_det: Dictionary = existing.get("detail", {}) if existing.get("detail", null) is Dictionary else {}
				if ex_det.has("start_progress") and detail_in.has("start_progress"):
					detail_in["start_progress"] = minf(float(ex_det["start_progress"]), float(detail_in["start_progress"]))
				if ex_det.has("end_progress") and detail_in.has("end_progress"):
					detail_in["end_progress"] = maxf(float(ex_det["end_progress"]), float(detail_in["end_progress"]))
				if ex_det.has("elapsed_s") and detail_in.has("elapsed_s"):
					detail_in["elapsed_s"] = maxf(float(ex_det["elapsed_s"]), float(detail_in["elapsed_s"]))
				for dk in detail_in.keys():
					ex_det[dk] = detail_in[dk]
				existing["detail"] = ex_det
				return existing.duplicate(true)

	_seq += 1
	var entry := {
		"entry_id": "jrn_%d_%d" % [ts, _seq],
		"merge_key": merge_key,
		"kind": kind,
		"icon": icon,
		"char_id": cid,
		"participants": parts,
		"item_id": String(fact.get("item_id", "")),
		"item_title": String(fact.get("item_title", "")),
		"target_uid": String(fact.get("target_uid", "")),
		"target_label": String(fact.get("target_label", "")),
		"scene_path": scene_path,
		"scene_name": scene_name,
		"solar_hour": snappedf(hr, 0.01),
		"timestamp_unix": ts,
		"source": src,
		"outcome": outcome,
		"detail": detail_in,
		"summary": summary,
	}
	entries.append(entry)
	while entries.size() > MAX_ENTRIES:
		entries.pop_front()
	return entry.duplicate(true)


func record_activity_event(ev: Dictionary, solar_hour: float = 10.5) -> Dictionary:
	if ev.is_empty():
		return {}
	var ev_kind := String(ev.get("event_kind", "")).strip_edges().to_lower()
	var sc_path := String(ev.get("scene_path", "")).strip_edges()
	if sc_path.begins_with("guest://"):
		return {}
	var place_s := String(ev.get("scene_name", "")).strip_edges()
	if place_s.is_empty():
		place_s = scene_display_name(sc_path)
	var ts := int(ev.get("timestamp_unix", int(Time.get_unix_time_from_system())))

	if ev_kind in ["reading_cancelled", "reading_started", "reading_progress", "reading_interrupted", "reading_finished"]:
		# 还没翻开书就取消：绝不写入任何阅读经历
		if ev_kind == "reading_cancelled" or not bool(ev.get("book_opened", false)):
			return {}
		var act_id := String(ev.get("activity_id", "")).strip_edges()
		var cid := String(ev.get("char_id", "")).strip_edges()
		var item_id := String(ev.get("item_id", "")).strip_edges()
		var title_s := String(ev.get("item_title", "书籍")).strip_edges()
		if title_s.is_empty():
			title_s = "书籍"
		var start_p := clampf(float(ev.get("start_progress", 0.0)), 0.0, 1.0)
		var end_p := clampf(float(ev.get("end_progress", start_p)), 0.0, 1.0)
		var elapsed_s := maxf(0.0, float(ev.get("elapsed_s", 0.0)))
		var returned_to := String(ev.get("returned_to", ""))
		var outcome_s := "completed" if ev_kind == "reading_finished" else ("interrupted" if ev_kind == "reading_interrupted" else "in_progress")
		var m_key := "reading:%s" % act_id if not act_id.is_empty() else "reading:%s:%s" % [cid.to_lower(), item_id]
		var sum_s := _format_reading_summary(place_s, title_s, start_p, end_p, outcome_s, returned_to)
		return record_fact({
			"merge_key": m_key,
			"kind": "reading",
			"icon": "book",
			"char_id": cid,
			"participants": [cid],
			"item_id": item_id,
			"item_title": title_s,
			"target_uid": String(ev.get("seat_uid", "")),
			"target_label": title_s,
			"scene_path": sc_path,
			"scene_name": place_s,
			"solar_hour": solar_hour,
			"timestamp_unix": ts,
			"source": String(ev.get("source", "autonomous")),
			"outcome": outcome_s,
			"detail": {
				"activity_id": act_id,
				"start_progress": snappedf(start_p, 0.0001),
				"end_progress": snappedf(end_p, 0.0001),
				"elapsed_s": snappedf(elapsed_s, 0.1),
				"returned_to": returned_to,
			},
			"summary": sum_s,
		})

	if ev_kind == "affordance_executed" or ev_kind == "social_encounter":
		var fact_d := {
			"merge_key": String(ev.get("merge_key", "")),
			"kind": String(ev.get("kind", "daily")),
			"icon": String(ev.get("icon", "leaf")),
			"char_id": String(ev.get("char_id", "")),
			"participants": ev.get("participants", []),
			"item_id": String(ev.get("item_id", "")),
			"item_title": String(ev.get("item_title", "")),
			"target_uid": String(ev.get("target_uid", "")),
			"target_label": String(ev.get("target_label", "")),
			"scene_path": sc_path,
			"scene_name": place_s,
			"solar_hour": solar_hour,
			"timestamp_unix": ts,
			"source": String(ev.get("source", "autonomous")),
			"outcome": String(ev.get("outcome", "done")),
			"detail": ev.get("detail", {}),
			"summary": String(ev.get("summary", "")),
		}
		return record_fact(fact_d)

	return {}


func query_entries(char_id: String = "", limit: int = 24, kind_filter: String = "") -> Array[Dictionary]:
	var want_cid := char_id.strip_edges().to_lower()
	var want_kind := kind_filter.strip_edges().to_lower()
	var matched: Array[Dictionary] = []
	for e in entries:
		if not want_kind.is_empty() and String(e.get("kind", "")).to_lower() != want_kind:
			continue
		if not want_cid.is_empty():
			var hit := String(e.get("char_id", "")).to_lower() == want_cid
			if not hit:
				var parts: Variant = e.get("participants", [])
				if parts is Array:
					for pv in (parts as Array):
						if String(pv).to_lower() == want_cid:
							hit = true
							break
			if not hit:
				continue
		matched.append(e.duplicate(true))
	if limit > 0 and matched.size() > limit:
		matched = matched.slice(matched.size() - limit)
	return matched


func rename_resident(old_cid: String, new_cid: String) -> void:
	var old_l := old_cid.strip_edges().to_lower()
	var new_s := new_cid.strip_edges()
	if old_l.is_empty() or new_s.is_empty() or old_l == new_s.to_lower():
		return
	for e in entries:
		if String(e.get("char_id", "")).to_lower() == old_l:
			e["char_id"] = new_s
		var parts: Variant = e.get("participants", [])
		if parts is Array:
			var arr: Array = parts
			for i in range(arr.size()):
				if String(arr[i]).to_lower() == old_l:
					arr[i] = new_s
