extends RefCounted
## Mai Valley · 全岛共享鱼类图鉴账本（preload 安全，不依赖全局 class_name）
## 记录每种鱼的首次钓获者、时间、地点、默认代表个体与独立保留的最大体长纪录，
## 自动为首次钓获、新纪录、罕见变异及指定代表鱼加挂 state.protected = true，防止误烹。

var records: Dictionary = {} # species_id -> record dict


func clear() -> void:
	records.clear()


func has_species_record(species_id: String) -> bool:
	return records.has(species_id)


func get_entry(species_id: String) -> Dictionary:
	if records.has(species_id):
		return (records[species_id] as Dictionary).duplicate(true)
	return {}


func list_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys: Array = records.keys()
	keys.sort()
	for k in keys:
		out.append((records[k] as Dictionary).duplicate(true))
	return out


func _apply_protection_to_item(
	item_id: String,
	actor_id: String,
	reasons: Array[String],
	item_ref: Dictionary,
	item_ledger
) -> void:
	if reasons.is_empty():
		return
	if item_ledger != null and not item_id.strip_edges().is_empty():
		var cur_it: Dictionary = item_ledger.get_item(item_id)
		if not cur_it.is_empty():
			var cur_st: Dictionary = cur_it.get("state", {}) if cur_it.get("state", null) is Dictionary else {}
			var merged_r: Array = (cur_st.get("protection_reasons", []) as Array).duplicate() if cur_st.get("protection_reasons", null) is Array else []
			for r in reasons:
				if not merged_r.has(r):
					merged_r.append(r)
			var up_res: Dictionary = item_ledger.update_item_state(item_id, {
				"protected": true,
				"protection_reasons": merged_r,
			}, actor_id)
			if not bool(up_res.get("ok", false)):
				# 回退无 actor 内部路径，确保代表鱼/新纪录保护标记落账
				item_ledger.update_item_state(item_id, {
					"protected": true,
					"protection_reasons": merged_r,
				}, "")
	if not item_ref.is_empty():
		var st: Dictionary = item_ref.get("state", {}) if item_ref.get("state", null) is Dictionary else {}
		st["protected"] = true
		var existing_reasons: Array = st.get("protection_reasons", []) if st.get("protection_reasons", null) is Array else []
		for r in reasons:
			if not existing_reasons.has(r):
				existing_reasons.append(r)
		st["protection_reasons"] = existing_reasons
		item_ref["state"] = st


func record_catch(
	specimen: Dictionary,
	actor_id: String,
	scene_path: String,
	item_id: String = "",
	timestamp_unix: int = 0,
	item_ref: Dictionary = {},
	item_ledger = null
) -> Dictionary:
	var sid: String = String(specimen.get("species_id", "")).strip_edges()
	if sid.is_empty():
		return {"ok": false, "reason": "missing_species_id"}
	var clean_actor: String = actor_id.strip_edges()
	var ts: int = timestamp_unix if timestamp_unix > 0 else int(Time.get_unix_time_from_system())
	var length_mm: int = maxi(1, int(specimen.get("length_mm", 100)))
	var variant: String = String(specimen.get("pattern_variant", "normal")).strip_edges().to_lower()
	if variant.is_empty():
		variant = "normal"

	var is_first_catch: bool = not records.has(sid)
	var is_new_record: bool = false
	var is_rare_variant: bool = (variant != "normal")

	if is_first_catch:
		is_new_record = true
		var spec_copy: Dictionary = specimen.duplicate(true)
		var max_snap: Dictionary = specimen.duplicate(true)
		max_snap["actor_id"] = clean_actor
		max_snap["scene_path"] = scene_path
		max_snap["timestamp_unix"] = ts
		max_snap["item_id"] = item_id
		records[sid] = {
			"species_id": sid,
			"species_name": String(specimen.get("species_name", sid)),
			"first_actor_id": clean_actor,
			"first_timestamp": ts,
			"first_scene": scene_path,
			"first_specimen": spec_copy,
			"representative_item_id": item_id,
			"representative_specimen": spec_copy.duplicate(true),
			"max_length_mm": length_mm,
			"max_length_actor_id": clean_actor,
			"max_length_timestamp": ts,
			"max_length_snapshot": max_snap,
			"catch_count": 1,
			"variants_seen": [variant],
		}
	else:
		var rec: Dictionary = records[sid]
		rec["catch_count"] = int(rec.get("catch_count", 0)) + 1
		var seen: Array = rec.get("variants_seen", []) if rec.get("variants_seen", null) is Array else []
		if not seen.has(variant):
			seen.append(variant)
		rec["variants_seen"] = seen
		if length_mm > int(rec.get("max_length_mm", 0)):
			is_new_record = true
			var new_snap: Dictionary = specimen.duplicate(true)
			new_snap["actor_id"] = clean_actor
			new_snap["scene_path"] = scene_path
			new_snap["timestamp_unix"] = ts
			new_snap["item_id"] = item_id
			rec["max_length_mm"] = length_mm
			rec["max_length_actor_id"] = clean_actor
			rec["max_length_timestamp"] = ts
			rec["max_length_snapshot"] = new_snap

	var reasons: Array[String] = []
	if is_first_catch:
		reasons.append("first_catch")
	if is_new_record:
		reasons.append("new_record")
	if is_rare_variant:
		reasons.append("rare_variant")

	var should_protect: bool = not reasons.is_empty()
	if should_protect:
		_apply_protection_to_item(item_id, clean_actor, reasons, item_ref, item_ledger)

	return {
		"ok": true,
		"species_id": sid,
		"is_first_catch": is_first_catch,
		"is_new_record": is_new_record,
		"is_rare_variant": is_rare_variant,
		"should_protect": should_protect,
		"protection_reasons": reasons,
		"record": (records[sid] as Dictionary).duplicate(true),
	}


func set_representative(
	species_id: String,
	item_id: String,
	specimen: Dictionary = {},
	item_ref: Dictionary = {},
	item_ledger = null,
	actor_id: String = ""
) -> Dictionary:
	var sid: String = species_id.strip_edges()
	if not records.has(sid):
		return {"ok": false, "reason": "species_not_discovered"}
	if item_id.strip_edges().is_empty():
		return {"ok": false, "reason": "invalid_item_id"}
	if not specimen.is_empty() and String(specimen.get("species_id", sid)) != sid:
		return {"ok": false, "reason": "species_mismatch"}

	var rec: Dictionary = records[sid]
	# 更换代表鱼时，严禁覆盖 first_* 与 max_length_* 纪录！
	rec["representative_item_id"] = item_id
	if not specimen.is_empty():
		rec["representative_specimen"] = specimen.duplicate(true)

	var rep_reasons: Array[String] = ["encyclopedia_representative"]
	_apply_protection_to_item(item_id, actor_id.strip_edges(), rep_reasons, item_ref, item_ledger)

	return {"ok": true, "species_id": sid, "record": rec.duplicate(true)}


func get_completion_stats(total_species_count: int) -> Dictionary:
	var discovered: int = records.size()
	var total_catches: int = 0
	var rare_species_count: int = 0
	for rec_v in records.values():
		var rec: Dictionary = rec_v
		total_catches += int(rec.get("catch_count", 0))
		var seen: Array = rec.get("variants_seen", []) if rec.get("variants_seen", null) is Array else []
		for v in seen:
			if String(v) != "normal":
				rare_species_count += 1
				break
	var denom: int = maxi(1, total_species_count)
	return {
		"discovered": discovered,
		"total_species": total_species_count,
		"completion_ratio": snappedf(float(discovered) / float(denom), 0.001),
		"total_catches": total_catches,
		"species_with_rare_variants": rare_species_count,
	}


func export_state() -> Dictionary:
	return {
		"schema": "mai_valley_fish_encyclopedia_v1",
		"records": records.duplicate(true),
	}


func import_state(raw: Dictionary) -> void:
	records.clear()
	if raw.is_empty():
		return
	var raw_recs: Variant = raw.get("records", raw)
	if not (raw_recs is Dictionary):
		return
	for k in (raw_recs as Dictionary).keys():
		var rv: Variant = (raw_recs as Dictionary)[k]
		if rv is Dictionary:
			var rd: Dictionary = (rv as Dictionary).duplicate(true)
			var sid: String = String(rd.get("species_id", String(k))).strip_edges()
			if not sid.is_empty():
				rd["species_id"] = sid
				records[sid] = rd
