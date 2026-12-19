extends RefCounted
## Persistent factual journal ledger shared by both the island journal and each resident's card.
## Records ONLY real executed actions & outcomes (resident, item, location, time, source, outcome),
## merges continuous reading progress within a single reading session via `merge_key`,
## supports multi-participant participation windows so late joiners never inherit pre-join actions,
## and never fabricates unexecuted actions or pre-assumed outcomes.

const MAX_ENTRIES: int = 160

const VALID_SOURCES: Array[String] = [
	"live",
	"autonomous",
	"player",
	"agent",
	"background_sim",
	"offline_catchup",
	"guest_sim",
]

var entries: Array[Dictionary] = []
var archive_days: Array[int] = []
var _seq: int = 0


func clear() -> void:
	entries.clear()
	archive_days.clear()


func export_entries() -> Array:
	var out: Array = []
	for e in entries:
		out.append(e.duplicate(true))
	return out


func import_entries(raw: Array) -> void:
	entries.clear()
	archive_days.clear()
	for v in raw:
		if v is Dictionary:
			var d: Dictionary = (v as Dictionary).duplicate(true)
			_backfill_display_fields(d)
			entries.append(d)
	if entries.size() > MAX_ENTRIES:
		entries = entries.slice(entries.size() - MAX_ENTRIES)
	_rebuild_archive_days()


static func _backfill_display_fields(d: Dictionary) -> void:
	var sc_name := String(d.get("scene_name", "")).strip_edges()
	if not d.has("place_name") or String(d.get("place_name", "")).strip_edges().is_empty():
		d["place_name"] = sc_name if not sc_name.is_empty() else scene_display_name(String(d.get("scene_path", "")))
	if not d.has("item_title"):
		d["item_title"] = ""
	if not d.has("actors_names") or not (d.get("actors_names") is Array):
		var names_out: Array[String] = []
		var raw_p: Variant = d.get("participants", [])
		if raw_p is Array:
			for pv in (raw_p as Array):
				var ps := String(pv).strip_edges()
				if not ps.is_empty() and not names_out.has(ps):
					names_out.append(ps)
		if names_out.is_empty():
			var c_s := String(d.get("char_id", "")).strip_edges()
			if not c_s.is_empty():
				names_out.append(c_s)
		d["actors_names"] = names_out
	var src_s := String(d.get("source", "autonomous")).strip_edges().to_lower()
	if not d.has("is_offline_catchup"):
		d["is_offline_catchup"] = (src_s == "offline_catchup")
	if not d.has("is_guest_sim"):
		d["is_guest_sim"] = (src_s == "guest_sim")
	if not d.has("favorite"):
		d["favorite"] = false
	if not d.has("day_serial"):
		d["day_serial"] = 1
	if not d.has("photo_path"):
		d["photo_path"] = ""
	if not d.has("archived"):
		d["archived"] = false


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
		if d.has("detail"):
			if not (d["detail"] is Dictionary):
				return {"ok": false, "reason": "invalid_journal_detail"}
			var det: Dictionary = d["detail"]
			if det.has("participation"):
				var part_map: Variant = det["participation"]
				if not (part_map is Dictionary):
					return {"ok": false, "reason": "invalid_journal_participation"}
				for pk in (part_map as Dictionary).keys():
					var wins: Variant = (part_map as Dictionary)[pk]
					if not (wins is Array):
						return {"ok": false, "reason": "invalid_journal_participation"}
					for wv in (wins as Array):
						if not (wv is Dictionary):
							return {"ok": false, "reason": "invalid_journal_participation"}
						var wd: Dictionary = wv
						var st_v: Variant = wd.get("start_t", null)
						if not (st_v is int or st_v is float) or not is_finite(float(st_v)):
							return {"ok": false, "reason": "invalid_journal_participation"}
						if wd.has("end_t"):
							var et_v: Variant = wd["end_t"]
							if not (et_v is int or et_v is float) or not is_finite(float(et_v)):
								return {"ok": false, "reason": "invalid_journal_participation"}
		if d.has("favorite") and not (d["favorite"] is bool):
			return {"ok": false, "reason": "invalid_journal_entry"}
		if d.has("archived") and not (d["archived"] is bool):
			return {"ok": false, "reason": "invalid_journal_entry"}
		if d.has("is_offline_catchup") and not (d["is_offline_catchup"] is bool):
			return {"ok": false, "reason": "invalid_journal_entry"}
		if d.has("is_guest_sim") and not (d["is_guest_sim"] is bool):
			return {"ok": false, "reason": "invalid_journal_entry"}
		if d.has("day_serial"):
			var ds_v: Variant = d["day_serial"]
			if not (ds_v is int or ds_v is float) or not is_finite(float(ds_v)) or float(ds_v) < 0.0:
				return {"ok": false, "reason": "invalid_journal_day"}
		if d.has("photo_path") and typeof(d["photo_path"]) != TYPE_STRING:
			return {"ok": false, "reason": "invalid_journal_entry"}
		if d.has("place_name") and typeof(d["place_name"]) != TYPE_STRING:
			return {"ok": false, "reason": "invalid_journal_entry"}
		if d.has("actors_names"):
			if not (d["actors_names"] is Array):
				return {"ok": false, "reason": "invalid_journal_entry"}
			for nv in (d["actors_names"] as Array):
				if typeof(nv) != TYPE_STRING:
					return {"ok": false, "reason": "invalid_journal_entry"}
	return {"ok": true, "reason": ""}


static func scene_display_name(scene_path: String) -> String:
	var p := scene_path.strip_edges()
	if p.is_empty():
		return "岛上"
	if p == ValleyWorldTopology.FORMAL_STARTER_TENT_PATH:
		return "露营帐篷"
	for fs in ValleyWorldTopology.FORMAL_SCENES:
		if String(fs.get("path", "")) == p:
			return String(fs.get("title", "MaiValley"))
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
	if "tent" in p:
		return "露营帐篷"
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


static func _find_dict_key_ci(d: Dictionary, want_lower: String) -> String:
	if d.has(want_lower):
		return want_lower
	for k in d.keys():
		if String(k).strip_edges().to_lower() == want_lower:
			return String(k)
	return ""


static func _normalize_participation_map(raw_map: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw_map is Dictionary):
		return out
	for rk in (raw_map as Dictionary).keys():
		var cid_s := String(rk).strip_edges()
		if cid_s.is_empty():
			continue
		var wins_v: Variant = (raw_map as Dictionary)[rk]
		if not (wins_v is Array):
			continue
		var clean_wins: Array = []
		for wv in (wins_v as Array):
			if not (wv is Dictionary):
				continue
			var wd: Dictionary = (wv as Dictionary).duplicate(true)
			var st := float(wd.get("start_t", 0.0))
			if not is_finite(st):
				continue
			wd["start_t"] = st
			if wd.has("end_t") and (wd["end_t"] is int or wd["end_t"] is float) and is_finite(float(wd["end_t"])):
				wd["end_t"] = float(wd["end_t"])
			else:
				wd["end_t"] = st
			clean_wins.append(wd)
		if not clean_wins.is_empty():
			out[cid_s] = clean_wins
	return out


static func _merge_participation_maps(base_map: Dictionary, add_map: Dictionary) -> Dictionary:
	var merged: Dictionary = base_map.duplicate(true)
	for add_k in add_map.keys():
		var cid_s := String(add_k).strip_edges()
		if cid_s.is_empty():
			continue
		var existing_k := _find_dict_key_ci(merged, cid_s.to_lower())
		var target_k := existing_k if not existing_k.is_empty() else cid_s
		var cur_arr: Array = (merged.get(target_k, []) as Array).duplicate(true) if merged.get(target_k, null) is Array else []
		var add_arr: Array = add_map[add_k] if add_map[add_k] is Array else []
		for wv in add_arr:
			if not (wv is Dictionary):
				continue
			var nw: Dictionary = (wv as Dictionary).duplicate(true)
			var n_st := float(nw.get("start_t", 0.0))
			var n_et := float(nw.get("end_t", n_st))
			var updated := false
			for i in range(cur_arr.size()):
				var cw: Dictionary = cur_arr[i]
				var c_st := float(cw.get("start_t", 0.0))
				var c_et := float(cw.get("end_t", c_st))
				if absf(c_st - n_st) < 0.001:
					cw["end_t"] = maxf(c_et, n_et)
					for ek in nw.keys():
						if ek != "start_t" and ek != "end_t":
							cw[ek] = nw[ek]
					cur_arr[i] = cw
					updated = true
					break
			if not updated:
				cur_arr.append(nw)
		merged[target_k] = cur_arr
	return merged


static func _merge_timeline_arrays(base_arr: Array, add_arr: Array) -> Array:
	var out: Array = base_arr.duplicate(true)
	for item_v in add_arr:
		if not (item_v is Dictionary):
			continue
		var item: Dictionary = item_v
		var sig := "%s|%s|%s|%s" % [
			str(item.get("t", item.get("start_t", ""))),
			String(item.get("actor_id", "")),
			String(item.get("kind", "")),
			String(item.get("summary", item.get("label", ""))),
		]
		var dup := false
		for ex_v in out:
			if not (ex_v is Dictionary):
				continue
			var ex: Dictionary = ex_v
			var ex_sig := "%s|%s|%s|%s" % [
				str(ex.get("t", ex.get("start_t", ""))),
				String(ex.get("actor_id", "")),
				String(ex.get("kind", "")),
				String(ex.get("summary", ex.get("label", ""))),
			]
			if ex_sig == sig:
				dup = true
				break
		if not dup:
			out.append(item.duplicate(true))
	return out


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
	var place_name := String(fact.get("place_name", "")).strip_edges()
	if place_name.is_empty():
		place_name = scene_name
	var day_serial := maxi(1, int(fact.get("day_serial", 1)))
	var photo_path := String(fact.get("photo_path", "")).strip_edges()
	var favorite := bool(fact.get("favorite", false))
	var is_offline_catchup := bool(fact.get("is_offline_catchup", src == "offline_catchup"))
	var is_guest_sim := bool(fact.get("is_guest_sim", src == "guest_sim"))

	var detail_in: Dictionary = (fact.get("detail", {}) as Dictionary).duplicate(true) if fact.get("detail", null) is Dictionary else {}
	if detail_in.has("participation"):
		detail_in["participation"] = _normalize_participation_map(detail_in["participation"])

	var parts: Array = []
	var raw_parts: Variant = fact.get("participants", [])
	if raw_parts is Array:
		for pv in (raw_parts as Array):
			var ps := String(pv).strip_edges()
			if not ps.is_empty() and not parts.has(ps):
				parts.append(ps)
	if detail_in.get("participation", null) is Dictionary:
		for pk in (detail_in["participation"] as Dictionary).keys():
			var pks := String(pk).strip_edges()
			if not pks.is_empty() and not parts.has(pks):
				parts.append(pks)
	if not parts.has(cid):
		parts.push_front(cid)

	var actors_names: Array[String] = []
	var raw_names: Variant = fact.get("actors_names", [])
	if raw_names is Array:
		for nv in (raw_names as Array):
			var ns := String(nv).strip_edges()
			if not ns.is_empty() and not actors_names.has(ns):
				actors_names.append(ns)
	if actors_names.is_empty():
		for pv2 in parts:
			actors_names.append(String(pv2))

	if not merge_key.is_empty():
		for i in range(entries.size() - 1, -1, -1):
			var existing: Dictionary = entries[i]
			if String(existing.get("merge_key", "")) == merge_key:
				existing["timestamp_unix"] = maxi(int(existing.get("timestamp_unix", 0)), ts)
				existing["solar_hour"] = snappedf(hr, 0.01)
				existing["outcome"] = outcome
				existing["summary"] = summary
				existing["icon"] = icon
				existing["place_name"] = place_name
				existing["day_serial"] = maxi(int(existing.get("day_serial", 1)), day_serial)
				if not photo_path.is_empty():
					existing["photo_path"] = photo_path
				if favorite:
					existing["favorite"] = true
				if src in ["offline_catchup", "background_sim", "player", "agent", "guest_sim"]:
					existing["source"] = src
				existing["is_offline_catchup"] = bool(existing.get("is_offline_catchup", false)) or is_offline_catchup
				existing["is_guest_sim"] = bool(existing.get("is_guest_sim", false)) or is_guest_sim
				var ex_parts: Array = existing.get("participants", []) if existing.get("participants", null) is Array else []
				for p_add in parts:
					if not ex_parts.has(p_add):
						ex_parts.append(p_add)
				existing["participants"] = ex_parts
				var ex_names: Array = existing.get("actors_names", []) if existing.get("actors_names", null) is Array else []
				for n_add in actors_names:
					if not ex_names.has(n_add):
						ex_names.append(n_add)
				existing["actors_names"] = ex_names
				var ex_det: Dictionary = existing.get("detail", {}) if existing.get("detail", null) is Dictionary else {}
				if ex_det.has("start_progress") and detail_in.has("start_progress"):
					detail_in["start_progress"] = minf(float(ex_det["start_progress"]), float(detail_in["start_progress"]))
				if ex_det.has("end_progress") and detail_in.has("end_progress"):
					detail_in["end_progress"] = maxf(float(ex_det["end_progress"]), float(detail_in["end_progress"]))
				if ex_det.has("elapsed_s") and detail_in.has("elapsed_s"):
					detail_in["elapsed_s"] = maxf(float(ex_det["elapsed_s"]), float(detail_in["elapsed_s"]))
				if ex_det.get("participation", null) is Dictionary or detail_in.get("participation", null) is Dictionary:
					var base_p: Dictionary = ex_det.get("participation", {}) if ex_det.get("participation", null) is Dictionary else {}
					var add_p: Dictionary = detail_in.get("participation", {}) if detail_in.get("participation", null) is Dictionary else {}
					detail_in["participation"] = _merge_participation_maps(base_p, add_p)
				if ex_det.get("timeline", null) is Array and detail_in.get("timeline", null) is Array:
					detail_in["timeline"] = _merge_timeline_arrays(ex_det["timeline"] as Array, detail_in["timeline"] as Array)
				if ex_det.get("phases", null) is Array and detail_in.get("phases", null) is Array:
					detail_in["phases"] = _merge_timeline_arrays(ex_det["phases"] as Array, detail_in["phases"] as Array)
				if ex_det.get("resident_summaries", null) is Dictionary and detail_in.get("resident_summaries", null) is Dictionary:
					var merged_rs: Dictionary = (ex_det["resident_summaries"] as Dictionary).duplicate(true)
					for rsk in (detail_in["resident_summaries"] as Dictionary).keys():
						merged_rs[rsk] = (detail_in["resident_summaries"] as Dictionary)[rsk]
					detail_in["resident_summaries"] = merged_rs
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
		"actors_names": actors_names,
		"item_id": String(fact.get("item_id", "")),
		"item_title": String(fact.get("item_title", "")),
		"target_uid": String(fact.get("target_uid", "")),
		"target_label": String(fact.get("target_label", "")),
		"scene_path": scene_path,
		"scene_name": scene_name,
		"place_name": place_name,
		"solar_hour": snappedf(hr, 0.01),
		"day_serial": day_serial,
		"timestamp_unix": ts,
		"source": src,
		"is_offline_catchup": is_offline_catchup,
		"is_guest_sim": is_guest_sim,
		"favorite": favorite,
		"archived": bool(fact.get("archived", false)),
		"photo_path": photo_path,
		"outcome": outcome,
		"detail": detail_in,
		"summary": summary,
	}
	entries.append(entry)
	while entries.size() > MAX_ENTRIES:
		entries.pop_front()
	_rebuild_archive_days()
	return entry.duplicate(true)


func record_participation(
	entry_id_or_merge_key: String,
	cid: String,
	start_t: float,
	end_t: float = -1.0,
	extra: Dictionary = {}
) -> Dictionary:
	var target_id := entry_id_or_merge_key.strip_edges()
	var clean_cid := cid.strip_edges()
	if target_id.is_empty() or clean_cid.is_empty() or not is_finite(start_t):
		return {"ok": false, "reason": "invalid_participation"}
	var resolved_end := end_t if (end_t >= start_t and is_finite(end_t)) else start_t
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		if String(e.get("entry_id", "")) == target_id or (not target_id.is_empty() and String(e.get("merge_key", "")) == target_id):
			var parts: Array = e.get("participants", []) if e.get("participants", null) is Array else []
			var has_p := false
			for pv in parts:
				if String(pv).to_lower() == clean_cid.to_lower():
					has_p = true
					break
			if not has_p:
				parts.append(clean_cid)
				e["participants"] = parts
			var actor_name := String(extra.get("actor_name", clean_cid)).strip_edges()
			var names: Array = e.get("actors_names", []) if e.get("actors_names", null) is Array else []
			if not actor_name.is_empty() and not names.has(actor_name):
				names.append(actor_name)
				e["actors_names"] = names
			var det: Dictionary = e.get("detail", {}) if e.get("detail", null) is Dictionary else {}
			var cur_pmap: Dictionary = det.get("participation", {}) if det.get("participation", null) is Dictionary else {}
			var win: Dictionary = {"start_t": start_t, "end_t": resolved_end}
			for ek in extra.keys():
				if ek != "actor_name" and ek != "resident_summary":
					win[ek] = extra[ek]
			det["participation"] = _merge_participation_maps(cur_pmap, {clean_cid: [win]})
			if extra.has("resident_summary") and not String(extra["resident_summary"]).strip_edges().is_empty():
				var rs_map: Dictionary = det.get("resident_summaries", {}) if det.get("resident_summaries", null) is Dictionary else {}
				rs_map[clean_cid] = String(extra["resident_summary"]).strip_edges()
				det["resident_summaries"] = rs_map
			e["detail"] = det
			return {"ok": true, "entry": e.duplicate(true)}
	return {"ok": false, "reason": "entry_not_found"}


func annotate_entry(entry_id: String, char_id: String, note_text: String) -> Dictionary:
	var clean_cid := char_id.strip_edges().to_lower()
	var clean_note := note_text.strip_edges()
	if clean_cid.is_empty() or clean_note.is_empty():
		return {"ok": false, "reason": "empty_annotation"}
	if clean_note.length() > 240:
		clean_note = clean_note.substr(0, 240)
	var target_idx := -1
	if entry_id.strip_edges().is_empty():
		for idx_r in range(entries.size() - 1, -1, -1):
			if _entry_matches_resident(entries[idx_r], clean_cid):
				target_idx = idx_r
				break
	else:
		for idx in range(entries.size()):
			if String((entries[idx] as Dictionary).get("entry_id", "")) == entry_id.strip_edges():
				if _entry_matches_resident(entries[idx], clean_cid):
					target_idx = idx
				break
	if target_idx < 0:
		return {"ok": false, "reason": "entry_not_found"}
	var e: Dictionary = entries[target_idx]
	var det: Dictionary = (e.get("detail", {}) as Dictionary).duplicate(true) if e.get("detail", null) is Dictionary else {}
	var notes_map: Dictionary = (det.get("resident_notes", {}) as Dictionary).duplicate(true) if det.get("resident_notes", null) is Dictionary else {}
	notes_map[clean_cid] = {
		"text": clean_note,
		"updated_unix": int(Time.get_unix_time_from_system()),
	}
	det["resident_notes"] = notes_map
	e["detail"] = det
	entries[target_idx] = e
	return {"ok": true, "entry_id": String(e.get("entry_id", "")), "char_id": clean_cid, "note": clean_note}


func set_favorite(entry_id: String, fav: bool) -> Dictionary:
	var target_id := entry_id.strip_edges()
	if target_id.is_empty():
		return {"ok": false, "reason": "invalid_entry_id"}
	for e in entries:
		if String(e.get("entry_id", "")) == target_id:
			e["favorite"] = fav
			if fav and bool(e.get("archived", false)):
				e["archived"] = false
				_rebuild_archive_days()
			return {"ok": true, "entry_id": target_id, "favorite": fav}
	return {"ok": false, "reason": "entry_not_found"}


func archive_entries_before(before_day_serial: int) -> Dictionary:
	var archived_count := 0
	var preserved_favorites := 0
	for e in entries:
		var ds := int(e.get("day_serial", 1))
		if ds < before_day_serial:
			if bool(e.get("favorite", false)):
				preserved_favorites += 1
				continue
			if not bool(e.get("archived", false)):
				e["archived"] = true
				archived_count += 1
	_rebuild_archive_days()
	return {
		"ok": true,
		"before_day_serial": before_day_serial,
		"archived_count": archived_count,
		"preserved_favorites": preserved_favorites,
		"archive_days": archive_days.duplicate(),
	}


func _rebuild_archive_days() -> void:
	var seen: Dictionary = {}
	for e in entries:
		if bool(e.get("archived", false)):
			var ds := int(e.get("day_serial", 1))
			seen[ds] = true
	var days_arr: Array[int] = []
	for dk in seen.keys():
		days_arr.append(int(dk))
	days_arr.sort()
	archive_days = days_arr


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
	var day_ser := maxi(1, int(ev.get("day_serial", 1)))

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
		var ev_det := {
			"activity_id": act_id,
			"start_progress": snappedf(start_p, 0.0001),
			"end_progress": snappedf(end_p, 0.0001),
			"elapsed_s": snappedf(elapsed_s, 0.1),
			"returned_to": returned_to,
		}
		if ev.get("participation", null) is Dictionary:
			ev_det["participation"] = (ev["participation"] as Dictionary).duplicate(true)
		return record_fact({
			"merge_key": m_key,
			"kind": "reading",
			"icon": "book",
			"char_id": cid,
			"participants": ev.get("participants", [cid]),
			"actors_names": ev.get("actors_names", []),
			"item_id": item_id,
			"item_title": title_s,
			"target_uid": String(ev.get("seat_uid", "")),
			"target_label": title_s,
			"scene_path": sc_path,
			"scene_name": place_s,
			"place_name": place_s,
			"solar_hour": solar_hour,
			"day_serial": day_ser,
			"photo_path": String(ev.get("photo_path", "")),
			"timestamp_unix": ts,
			"source": String(ev.get("source", "autonomous")),
			"outcome": outcome_s,
			"detail": ev_det,
			"summary": sum_s,
		})

	if ev_kind == "affordance_executed" or ev_kind == "social_encounter" or ev_kind == "shared_activity":
		var fact_d := {
			"merge_key": String(ev.get("merge_key", "")),
			"kind": String(ev.get("kind", "daily")),
			"icon": String(ev.get("icon", "leaf")),
			"char_id": String(ev.get("char_id", "")),
			"participants": ev.get("participants", []),
			"actors_names": ev.get("actors_names", []),
			"item_id": String(ev.get("item_id", "")),
			"item_title": String(ev.get("item_title", "")),
			"target_uid": String(ev.get("target_uid", "")),
			"target_label": String(ev.get("target_label", "")),
			"scene_path": sc_path,
			"scene_name": place_s,
			"place_name": String(ev.get("place_name", place_s)),
			"solar_hour": solar_hour,
			"day_serial": day_ser,
			"photo_path": String(ev.get("photo_path", "")),
			"favorite": bool(ev.get("favorite", false)),
			"timestamp_unix": ts,
			"source": String(ev.get("source", "autonomous")),
			"outcome": String(ev.get("outcome", "done")),
			"detail": ev.get("detail", {}),
			"summary": String(ev.get("summary", "")),
		}
		return record_fact(fact_d)

	return {}


static func _item_overlaps_windows(item: Dictionary, windows: Array) -> bool:
	if windows.is_empty():
		return false
	var has_range := item.has("start_t") or item.has("end_t")
	var item_start := float(item.get("start_t", item.get("t", 0.0)))
	var item_end := float(item.get("end_t", item_start)) if has_range else item_start
	for wv in windows:
		if not (wv is Dictionary):
			continue
		var wd: Dictionary = wv
		var ws := float(wd.get("start_t", 0.0))
		var we := float(wd.get("end_t", ws))
		if we < ws:
			if item_end >= ws - 0.0001:
				return true
		else:
			if item_end >= ws - 0.0001 and item_start <= we + 0.0001:
				return true
	return false


static func _scope_entry_for_resident(raw_entry: Dictionary, want_cid: String) -> Dictionary:
	var scoped: Dictionary = raw_entry.duplicate(true)
	if want_cid.is_empty():
		return scoped
	# Personal view MUST NEVER leak full-island summary or other residents' pre-join participation windows.
	scoped.erase("island_summary")
	var det: Dictionary = scoped.get("detail", {}) if scoped.get("detail", null) is Dictionary else {}
	var pmap: Variant = det.get("participation", null)
	if not (pmap is Dictionary) or (pmap as Dictionary).is_empty():
		det.erase("resident_summaries")
		scoped["detail"] = det
		return scoped

	var pdict: Dictionary = pmap
	var my_key := _find_dict_key_ci(pdict, want_cid)
	if my_key.is_empty():
		det.erase("participation")
		det.erase("resident_summaries")
		scoped["detail"] = det
		return scoped
	var my_wins_v: Variant = pdict.get(my_key, [])
	if not (my_wins_v is Array) or (my_wins_v as Array).is_empty():
		det.erase("participation")
		det.erase("resident_summaries")
		scoped["detail"] = det
		return scoped
	var my_wins: Array = (my_wins_v as Array).duplicate(true)

	var activity_start_t := INF
	if det.has("activity_start_t") and (det["activity_start_t"] is int or det["activity_start_t"] is float):
		activity_start_t = float(det["activity_start_t"])
	for pk in pdict.keys():
		var wins_v: Variant = pdict[pk]
		if wins_v is Array:
			for wv in (wins_v as Array):
				if wv is Dictionary:
					var st_v := float((wv as Dictionary).get("start_t", INF))
					if st_v < activity_start_t:
						activity_start_t = st_v

	var my_first_join_t := INF
	var win_summaries: Array[String] = []
	for wv in my_wins:
		if wv is Dictionary:
			var wd: Dictionary = wv
			var wst := float(wd.get("start_t", INF))
			if wst < my_first_join_t:
				my_first_join_t = wst
			var wsum := String(wd.get("summary", "")).strip_edges()
			if not wsum.is_empty() and not win_summaries.has(wsum):
				win_summaries.append(wsum)

	var joined_late := is_finite(activity_start_t) and is_finite(my_first_join_t) and (my_first_join_t > activity_start_t + 0.0001)
	scoped["scoped_for"] = want_cid
	scoped["joined_late"] = joined_late
	scoped["scoped_participation"] = my_wins.duplicate(true)

	# Strictly restrict detail.participation to ONLY this resident's windows
	det["participation"] = {my_key: my_wins.duplicate(true)}

	# Filter timeline / phases / actions strictly to the resident's participation window(s)
	var filtered_phase_summaries: Array[String] = []
	var filtered_any_sequence := false
	for seq_key in ["timeline", "phases", "actions"]:
		if det.get(seq_key, null) is Array:
			var orig_seq: Array = det[seq_key]
			var kept_seq: Array = []
			for item_v in orig_seq:
				if item_v is Dictionary and _item_overlaps_windows(item_v as Dictionary, my_wins):
					kept_seq.append((item_v as Dictionary).duplicate(true))
					var s_txt := String((item_v as Dictionary).get("summary", (item_v as Dictionary).get("label", ""))).strip_edges()
					if not s_txt.is_empty() and not filtered_phase_summaries.has(s_txt):
						filtered_phase_summaries.append(s_txt)
			det[seq_key] = kept_seq
			if kept_seq.size() < orig_seq.size():
				filtered_any_sequence = true

	# Determine scoped summary so late joiners never inherit pre-join actions or island_summary
	var explicit_res_sum := ""
	if det.get("resident_summaries", null) is Dictionary:
		var rs_map: Dictionary = det["resident_summaries"]
		var rsk := _find_dict_key_ci(rs_map, want_cid)
		if not rsk.is_empty():
			explicit_res_sum = String(rs_map[rsk]).strip_edges()
	det.erase("resident_summaries")

	if not explicit_res_sum.is_empty():
		scoped["summary"] = explicit_res_sum
	elif not win_summaries.is_empty():
		scoped["summary"] = "，".join(win_summaries)
	elif (joined_late or filtered_any_sequence) and not filtered_phase_summaries.is_empty():
		scoped["summary"] = "，".join(filtered_phase_summaries)
	elif joined_late:
		var late_s := String(det.get("late_join_summary", det.get("shared_phase_summary", ""))).strip_edges()
		if not late_s.is_empty():
			scoped["summary"] = late_s
		else:
			var shared_lbl := String(det.get("shared_activity_label", "")).strip_edges()
			var pl_s := String(scoped.get("place_name", scoped.get("scene_name", "")))
			if not shared_lbl.is_empty():
				scoped["summary"] = "在%s一起%s" % [pl_s, shared_lbl] if not pl_s.is_empty() else "一起%s" % shared_lbl
			else:
				scoped["summary"] = "在%s加入了共同活动" % pl_s if not pl_s.is_empty() else "加入了共同活动"

	if joined_late:
		det.erase("activity_start_t")
	scoped.erase("island_summary")
	scoped["detail"] = det
	return scoped


static func _entry_matches_resident(e: Dictionary, want_cid: String) -> bool:
	if want_cid.is_empty():
		return true
	if String(e.get("char_id", "")).to_lower() == want_cid:
		return true
	var parts: Variant = e.get("participants", [])
	if parts is Array:
		for pv in (parts as Array):
			if String(pv).to_lower() == want_cid:
				return true
	var det: Variant = e.get("detail", null)
	if det is Dictionary and (det as Dictionary).get("participation", null) is Dictionary:
		if not _find_dict_key_ci((det as Dictionary)["participation"] as Dictionary, want_cid).is_empty():
			return true
	return false


func query_entries(char_id: String = "", limit: int = 24, kind_filter: String = "") -> Array[Dictionary]:
	var want_cid := char_id.strip_edges().to_lower()
	var want_kind := kind_filter.strip_edges().to_lower()
	var matched: Array[Dictionary] = []
	for e in entries:
		if not want_kind.is_empty() and String(e.get("kind", "")).to_lower() != want_kind:
			continue
		if not _entry_matches_resident(e, want_cid):
			continue
		matched.append(_scope_entry_for_resident(e, want_cid))
	if limit > 0 and matched.size() > limit:
		matched = matched.slice(matched.size() - limit)
	return matched


func query_by_day_range(
	min_day: int,
	max_day: int,
	char_id: String = "",
	kind_filter: String = "",
	include_archived: bool = true
) -> Array[Dictionary]:
	var lo := mini(min_day, max_day)
	var hi := maxi(min_day, max_day)
	var want_cid := char_id.strip_edges().to_lower()
	var want_kind := kind_filter.strip_edges().to_lower()
	var matched: Array[Dictionary] = []
	for e in entries:
		if not include_archived and bool(e.get("archived", false)):
			continue
		var ds := int(e.get("day_serial", 1))
		if ds < lo or ds > hi:
			continue
		if not want_kind.is_empty() and String(e.get("kind", "")).to_lower() != want_kind:
			continue
		if not _entry_matches_resident(e, want_cid):
			continue
		matched.append(_scope_entry_for_resident(e, want_cid))
	return matched


func query_favorites(char_id: String = "", limit: int = 48) -> Array[Dictionary]:
	var want_cid := char_id.strip_edges().to_lower()
	var matched: Array[Dictionary] = []
	for e in entries:
		if not bool(e.get("favorite", false)):
			continue
		if not _entry_matches_resident(e, want_cid):
			continue
		matched.append(_scope_entry_for_resident(e, want_cid))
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
		var det: Variant = e.get("detail", null)
		if det is Dictionary:
			var d_dict: Dictionary = det
			for map_key in ["participation", "resident_summaries"]:
				if d_dict.get(map_key, null) is Dictionary:
					var sub: Dictionary = d_dict[map_key]
					var found_k := _find_dict_key_ci(sub, old_l)
					if not found_k.is_empty():
						var val: Variant = sub[found_k]
						sub.erase(found_k)
						sub[new_s] = val
