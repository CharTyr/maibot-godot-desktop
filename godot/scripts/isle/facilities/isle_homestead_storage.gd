extends RefCounted
class_name IsleHomesteadStorage
## Shared Homestead Warehouse & Fridge Aggregator (Phase 2A & 2B).
##
## Operates purely over the existing per-house IsleHome storage_items & fridge_items
## arrays inside IsleHomesStore (zero IsleSave v9 schema changes, zero extra save modules).
##   - Preserves per-depositor provenance via `meta["deposited_by"]` inside storage/fridge
##     while stripping `deposited_by` upon withdrawal into personal pockets so pocket stacks merge cleanly.
##   - Legacy or unlabelled stock has depositor == "" ("untagged"), never silently attributed to "clover".
##   - Aggregates compatible stacks cleanly for UI viewing while keeping exact ref-level FIFO freshness
##     and 0 G harbor_gift conservation on withdrawal.

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")


static func normalize_depositor_cid(raw: Variant) -> String:
	if not (raw is String):
		return ""
	var s := String(raw).strip_edges().to_lower()
	if IslePocketsScript.is_valid_depositor_cid(s):
		return s
	return ""


static func get_entry_depositor(slot: Dictionary) -> String:
	if slot.is_empty():
		return ""
	var m_v: Variant = slot.get("meta", null)
	if m_v is Dictionary:
		return normalize_depositor_cid((m_v as Dictionary).get("deposited_by", ""))
	return ""


static func tag_meta_with_depositor(meta: Dictionary, depositor_cid: String) -> Dictionary:
	var out := meta.duplicate(true)
	var clean_cid := normalize_depositor_cid(depositor_cid)
	if not clean_cid.is_empty():
		out["deposited_by"] = clean_cid
	return out


static func _is_home_like(obj: Variant) -> bool:
	return obj != null and (obj is IsleHomeScript)


static func collect_player_homes(homes_store: Variant, preferred_first_home: Variant = null) -> Array:
	## Resolves all deduplicated player_home IsleHome instances, with preferred_first_home placed first
	## when it belongs to homes_store; falls back gracefully to [preferred_first_home] when homes_store is null.
	var out: Array = []
	if homes_store != null and homes_store.has_method("list_player_home_ids") and homes_store.has_method("get_home"):
		var store_homes: Array = []
		var ids: Array = homes_store.call("list_player_home_ids") as Array
		for hid_v in ids:
			var h_v: Variant = homes_store.call("get_home", String(hid_v))
			if _is_home_like(h_v) and not store_homes.has(h_v):
				store_homes.append(h_v)
		if _is_home_like(preferred_first_home) and store_homes.has(preferred_first_home):
			out.append(preferred_first_home)
		for h_el in store_homes:
			if not out.has(h_el):
				out.append(h_el)
		return out
	if preferred_first_home is Array:
		for item in (preferred_first_home as Array):
			if _is_home_like(item) and not out.has(item):
				out.append(item)
		return out
	if _is_home_like(preferred_first_home):
		out.append(preferred_first_home)
	return out


static func normalize_homes_arg(home_or_homes: Variant) -> Array:
	if home_or_homes == null:
		return []
	if home_or_homes is Array:
		var out: Array = []
		for el in (home_or_homes as Array):
			if _is_home_like(el) and not out.has(el):
				out.append(el)
		return out
	if _is_home_like(home_or_homes):
		return [home_or_homes]
	if home_or_homes.has_method("list_player_home_ids"):
		return collect_player_homes(home_or_homes, null)
	return []


static func _eligible_storage_deposit_homes(homes: Array) -> Array:
	## New deposits go strictly into stage >= 1 houses when any built house exists;
	## for a Day-1 single-tent homestead (isolated stage == 0 tent with tent chest capacity),
	## falls back to that lone tent.
	var built: Array = []
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h != null and h.stage >= 1 and h.get_storage_capacity() > 0:
			built.append(h)
	if not built.is_empty():
		return built
	if homes.size() == 1:
		var lone := homes[0] as IsleHomeScript
		if lone != null and lone.get_storage_capacity() > 0:
			return [lone]
	return []


static func _eligible_fridge_deposit_homes(homes: Array) -> Array:
	var built: Array = []
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h != null and h.stage >= 1:
			built.append(h)
	if not built.is_empty():
		return built
	if homes.size() == 1:
		var lone := homes[0] as IsleHomeScript
		if lone != null:
			return [lone]
	return []


static func get_total_storage_capacity(homes_arg: Variant) -> int:
	var homes := normalize_homes_arg(homes_arg)
	var built_cap := 0
	var built_cnt := 0
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h != null and h.stage >= 1:
			built_cap += h.get_storage_capacity()
			built_cnt += 1
	if built_cnt > 0:
		return built_cap
	if homes.size() == 1:
		var lone := homes[0] as IsleHomeScript
		if lone != null:
			return lone.get_storage_capacity()
	return 0


static func get_total_storage_used(homes_arg: Variant) -> int:
	var homes := normalize_homes_arg(homes_arg)
	var used := 0
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h != null:
			used += h.storage_items.size()
	return used


static func get_total_fridge_capacity(homes_arg: Variant) -> int:
	var homes := normalize_homes_arg(homes_arg)
	var built_cnt := 0
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h != null and h.stage >= 1:
			built_cnt += 1
	if built_cnt > 0:
		return built_cnt * IsleHomeScript.FRIDGE_CAPACITY
	if homes.size() == 1 and (homes[0] as IsleHomeScript) != null:
		return IsleHomeScript.FRIDGE_CAPACITY
	return 0


static func get_total_fridge_used(homes_arg: Variant) -> int:
	var homes := normalize_homes_arg(homes_arg)
	var used := 0
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h != null:
			used += h.fridge_items.size()
	return used


static func has_any_placed_fridge(homes_arg: Variant, db: IsleContentDBScript, tile_map: Variant = null) -> bool:
	var homes := normalize_homes_arg(homes_arg)
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h != null and h.has_placed_fridge(db, tile_map):
			return true
	return false


static func _item_matches_category(iid: String, category_filter: String, db: IsleContentDBScript) -> bool:
	if category_filter == "all" or category_filter.is_empty() or db == null:
		return true
	var cat := db.get_item_category(iid)
	if category_filter == "critter":
		return cat in ["fish", "bug"]
	if category_filter == "material":
		return cat in ["material", "fruit", "seed", "consumable"]
	return cat == category_filter


static func _depositor_matches_filter(dep_cid: String, depositor_filter: String) -> bool:
	var filt := depositor_filter.strip_edges().to_lower()
	if filt.is_empty() or filt == "all":
		return true
	if filt == "untagged":
		return dep_cid.is_empty()
	return dep_cid == filt


static func _is_entry_locked(slot: Dictionary) -> bool:
	return bool(slot.get("locked", false)) or IslePocketsScript.is_slot_dict_locked(slot)


static func _canonical_json(v: Variant) -> String:
	if v is Dictionary:
		var d := v as Dictionary
		var ks: Array = d.keys()
		ks.sort_custom(func(a, b) -> bool: return String(a) < String(b))
		var parts: PackedStringArray = PackedStringArray()
		for k in ks:
			parts.append("%s:%s" % [JSON.stringify(String(k)), _canonical_json(d[k])])
		return "{" + ",".join(parts) + "}"
	if v is Array:
		var parts_a: PackedStringArray = PackedStringArray()
		for el in (v as Array):
			parts_a.append(_canonical_json(el))
		return "[" + ",".join(parts_a) + "]"
	return JSON.stringify(v)


static func _can_aggregate_stack(iid: String, slot: Dictionary, db: IsleContentDBScript) -> bool:
	var lim := db.get_stack_limit(iid) if db != null else 1
	if lim <= 1:
		return false
	var md_v: Variant = slot.get("meta", {})
	if md_v is Dictionary:
		var md := md_v as Dictionary
		# Never merge personal/owned/gifted/custom-authored unique metadata across separate entries
		for u_key in ["personal_owner", "owner_cid", "gift_to", "gift_from", "custom_recipe", "photo_id", "design_id", "habitat_kind", "dish_name", "dish_note", "author"]:
			if md.has(u_key) and not String(md[u_key]).strip_edges().is_empty():
				return false
	return true


static func extract_slot_dish_dna(slot: Dictionary) -> String:
	if slot.is_empty():
		return ""
	var var_s := String(slot.get("variant", "")).strip_edges()
	if var_s.begins_with("pc1|"):
		return var_s
	var m_v: Variant = slot.get("meta", null)
	if m_v is Dictionary:
		var md := m_v as Dictionary
		var md_dna := String(md.get("dish_dna", md.get("cook_dna", ""))).strip_edges()
		if md_dna.begins_with("pc1|"):
			return md_dna
		if String(slot.get("id", "")) == "dish_custom" and not md_dna.is_empty():
			return md_dna
	return ""


static func slot_identity_fingerprint(slot: Dictionary, _db: IsleContentDBScript = null) -> String:
	if slot.is_empty():
		return ""
	var iid := String(slot.get("id", ""))
	var var_s := String(slot.get("variant", ""))
	var is_locked := _is_entry_locked(slot)
	var is_gift := IslePocketsScript.is_harbor_gift_slot(slot)
	var dna := extract_slot_dish_dna(slot)
	var raw_m: Dictionary = slot.get("meta", {}) as Dictionary if (slot.get("meta") is Dictionary) else {}
	var norm_m := IslePocketsScript.normalize_item_meta(iid, raw_m)
	var stripped := IslePocketsScript.strip_depositor_meta(norm_m)
	# Ignore the continuously ticking `fresh_u` seconds, but keep the discrete freshness bucket
	# (fresh / aging / stale) so a fresh stack never re-matches an aging one after it moves.
	var fresh_state := ""
	if IsleFoodEcologyScript.is_perishable(iid, _db, stripped, var_s):
		fresh_state = String(stripped.get("fresh_state", IsleFoodEcologyScript.STATE_FRESH))
	stripped = IsleFoodEcologyScript.strip_freshness_meta(stripped)
	return "%s|%s|%s|%s|%s|%s|%s" % [
		iid,
		var_s,
		"1" if is_locked else "0",
		"1" if is_gift else "0",
		dna,
		fresh_state,
		_canonical_json(stripped),
	]


static func _group_key_for_slot(iid: String, slot: Dictionary, db: IsleContentDBScript, unique_fallback: String) -> String:
	if not _can_aggregate_stack(iid, slot, db):
		return "single|%s|%s" % [slot_identity_fingerprint(slot, db), unique_fallback]
	var var_s := String(slot.get("variant", ""))
	var is_locked := _is_entry_locked(slot)
	var raw_m: Dictionary = slot.get("meta", {}) as Dictionary if (slot.get("meta") is Dictionary) else {}
	var norm_m := IslePocketsScript.normalize_item_meta(iid, raw_m)
	var stripped := IslePocketsScript.strip_depositor_meta(norm_m)
	var fresh_state := ""
	if IsleFoodEcologyScript.is_perishable(iid, db, stripped, var_s):
		fresh_state = String(stripped.get("fresh_state", IsleFoodEcologyScript.STATE_FRESH))
		stripped = IsleFoodEcologyScript.strip_freshness_meta(stripped)
	return "grp|%s|%s|%s|%s|%s" % [iid, var_s, "1" if is_locked else "0", fresh_state, _canonical_json(stripped)]


static func _build_entries_common(
	homes_arg: Variant,
	db: IsleContentDBScript,
	is_fridge: bool,
	category_filter: String = "all",
	depositor_filter: String = "all"
) -> Array[Dictionary]:
	var homes := normalize_homes_arg(homes_arg)
	var out: Array[Dictionary] = []
	var group_idx_by_key: Dictionary = {}

	for hi in range(homes.size()):
		var h := homes[hi] as IsleHomeScript
		if h == null:
			continue
		var hid := h.bound_home_id if not h.bound_home_id.is_empty() else "home_clover"
		var arr: Array[Dictionary] = h.fridge_items if is_fridge else h.storage_items
		for idx in range(arr.size()):
			var st := arr[idx]
			if st.is_empty():
				continue
			var iid := String(st.get("id", ""))
			if iid.is_empty():
				continue
			if not is_fridge and not _item_matches_category(iid, category_filter, db):
				continue
			var dep_cid := get_entry_depositor(st)
			if not _depositor_matches_filter(dep_cid, depositor_filter):
				continue
			var qty := maxi(1, int(st.get("qty", 1)))
			var var_s := String(st.get("variant", ""))
			var is_locked := _is_entry_locked(st)
			var gkey := _group_key_for_slot(iid, st, db, "%d:%d" % [hi, idx])
			var fi := IsleFoodEcologyScript.get_slot_freshness_info(st, db) if db != null else {}
			var min_rem := int(fi.get("min_rem_sec", 999999999)) if bool(fi.get("perishable", false)) else 999999999
			var ref_d := {
				"home": h,
				"home_id": hid,
				"idx": idx,
				"qty": qty,
				"deposited_by": dep_cid,
				"min_rem_sec": min_rem,
			}
			if group_idx_by_key.has(gkey):
				var gi := int(group_idx_by_key[gkey])
				var ent := out[gi]
				var prev_qty := int(ent["qty"])
				ent["qty"] = prev_qty + qty
				var refs: Array = ent["refs"] as Array
				refs.append(ref_d)
				ent["refs"] = refs
				var deps: Array[String] = ent["depositors"] as Array[String]
				if dep_cid.is_empty():
					ent["has_untagged"] = true
				elif not deps.has(dep_cid):
					deps.append(dep_cid)
					ent["depositors"] = deps
				# Keep preview slot freshness merged accurately across grouped stacks
				var prev_slot := ent["slot"] as Dictionary
				prev_slot["qty"] = prev_qty + qty
				if bool(fi.get("perishable", false)):
					var pm: Dictionary = prev_slot.get("meta", {}) as Dictionary if (prev_slot.get("meta") is Dictionary) else {}
					var am: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
					prev_slot["meta"] = IsleFoodEcologyScript.merge_fresh_meta(iid, pm, prev_qty, am, qty, db)
				ent["slot"] = prev_slot
				out[gi] = ent
			else:
				var deps_init: Array[String] = []
				var has_untagged := false
				if dep_cid.is_empty():
					has_untagged = true
				else:
					deps_init.append(dep_cid)
				var preview_slot := st.duplicate(true)
				preview_slot["qty"] = qty
				var fp_str := slot_identity_fingerprint(st, db)
				var is_gift := IslePocketsScript.is_harbor_gift_slot(st)
				var dna_s := extract_slot_dish_dna(st)
				group_idx_by_key[gkey] = out.size()
				out.append({
					"key": gkey,
					"fingerprint": fp_str,
					"id": iid,
					"qty": qty,
					"variant": var_s,
					"locked": is_locked,
					"harbor_gift": is_gift,
					"dish_dna": dna_s,
					"filter_depositor": depositor_filter.strip_edges().to_lower(),
					"homes": homes,
					"slot": preview_slot,
					"refs": [ref_d],
					"depositors": deps_init,
					"has_untagged": has_untagged,
					"home": h,
					"home_id": hid,
					"idx": idx,
				})

	# Ensure perishable aggregated entries withdraw soonest-expiring stacks first (strict FIFO).
	for ei in range(out.size()):
		var ent_s := out[ei]
		var refs_s: Array = ent_s["refs"] as Array
		if refs_s.size() > 1:
			var any_perishable := false
			for rv in refs_s:
				if int((rv as Dictionary).get("min_rem_sec", 999999999)) < 999999999:
					any_perishable = true
					break
			if any_perishable:
				refs_s.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
					return int(a.get("min_rem_sec", 999999999)) < int(b.get("min_rem_sec", 999999999))
				)
				ent_s["refs"] = refs_s
				ent_s["home"] = (refs_s[0] as Dictionary)["home"]
				ent_s["home_id"] = String((refs_s[0] as Dictionary)["home_id"])
				ent_s["idx"] = int((refs_s[0] as Dictionary)["idx"])
				out[ei] = ent_s
	return out


static func build_storage_entries(
	homes_arg: Variant,
	db: IsleContentDBScript,
	category_filter: String = "all",
	depositor_filter: String = "all"
) -> Array[Dictionary]:
	return _build_entries_common(homes_arg, db, false, category_filter, depositor_filter)


static func build_fridge_entries(
	homes_arg: Variant,
	db: IsleContentDBScript,
	depositor_filter: String = "all"
) -> Array[Dictionary]:
	return _build_entries_common(homes_arg, db, true, "all", depositor_filter)


static func collect_present_depositors(homes_arg: Variant) -> Array[String]:
	var homes := normalize_homes_arg(homes_arg)
	var out: Array[String] = []
	for h_v in homes:
		var h := h_v as IsleHomeScript
		if h == null:
			continue
		for st in h.storage_items:
			var dc := get_entry_depositor(st)
			if not dc.is_empty() and not out.has(dc):
				out.append(dc)
		for ft in h.fridge_items:
			var df := get_entry_depositor(ft)
			if not df.is_empty() and not out.has(df):
				out.append(df)
	return out


static func deposit_to_shared_storage(
	slot_idx: int,
	pockets: IslePocketsScript,
	homes_arg: Variant,
	db: IsleContentDBScript,
	depositor_cid: String = ""
) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if db != null and IsleHomeScript._is_key_item(iid, db):
		return {"ok": false, "reason": "cannot_store_key_item"}
	var homes := normalize_homes_arg(homes_arg)
	var dests := _eligible_storage_deposit_homes(homes)
	if dests.is_empty():
		return {"ok": false, "reason": "need_house_for_storage"}
	var qty := maxi(1, int(sd.get("qty", 1)))
	var variant := String(sd.get("variant", ""))
	var raw_meta: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
	var dep_meta := tag_meta_with_depositor(raw_meta, depositor_cid)
	for h_v in dests:
		var h := h_v as IsleHomeScript
		if h.can_store_item(iid, qty, variant, dep_meta, db):
			var r := h.deposit_from_pocket(slot_idx, pockets, db, depositor_cid)
			if bool(r.get("ok", false)):
				r["home_id"] = h.bound_home_id
			return r
	return {"ok": false, "reason": "storage_full"}


static func deposit_to_shared_fridge(
	slot_idx: int,
	pockets: IslePocketsScript,
	homes_arg: Variant,
	db: IsleContentDBScript,
	depositor_cid: String = ""
) -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if not IsleHomeScript.is_fridge_eligible_item(iid, db):
		return {"ok": false, "reason": "not_food_for_fridge"}
	var homes := normalize_homes_arg(homes_arg)
	var dests := _eligible_fridge_deposit_homes(homes)
	if dests.is_empty():
		return {"ok": false, "reason": "fridge_full"}
	var qty := maxi(1, int(sd.get("qty", 1)))
	var variant := String(sd.get("variant", ""))
	var raw_meta: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
	var dep_meta := tag_meta_with_depositor(raw_meta, depositor_cid)
	if IsleFoodEcologyScript.is_perishable(iid, db, dep_meta, variant) and not dep_meta.has("fresh_u"):
		dep_meta = IsleFoodEcologyScript.make_fresh_meta(iid, qty, db, dep_meta)
	for h_v in dests:
		var h := h_v as IsleHomeScript
		if h.get_fridge_used_count() + h.calc_fridge_slots_needed(iid, qty, variant, dep_meta, db) <= IsleHomeScript.FRIDGE_CAPACITY:
			var r := h.deposit_to_fridge(slot_idx, pockets, db, depositor_cid)
			if bool(r.get("ok", false)):
				r["home_id"] = h.bound_home_id
			return r
	return {"ok": false, "reason": "fridge_full"}


static func _extract_refs(entry_or_refs: Variant) -> Array:
	if entry_or_refs is Array:
		return entry_or_refs as Array
	if entry_or_refs is Dictionary:
		var d := entry_or_refs as Dictionary
		if d.get("refs") is Array:
			return d["refs"] as Array
		if d.has("home") and d.has("idx"):
			return [d]
	return []


static func _extract_withdraw_expected(entry_or_refs: Variant) -> Dictionary:
	if not (entry_or_refs is Dictionary):
		return {}
	var d := entry_or_refs as Dictionary
	var exp_raw: Dictionary = d.get("expected", {}) as Dictionary if (d.get("expected") is Dictionary) else {}
	var slot_prev: Dictionary = d.get("slot", {}) as Dictionary if (d.get("slot") is Dictionary) else {}
	var target_id := String(exp_raw.get("id", d.get("id", slot_prev.get("id", "")))).strip_edges()
	if target_id.is_empty():
		return {}
	var target_var := String(exp_raw.get("variant", d.get("variant", slot_prev.get("variant", ""))))
	var target_locked := bool(exp_raw.get("locked", d.get("locked", _is_entry_locked(slot_prev))))
	var target_gift := bool(exp_raw.get("harbor_gift", d.get("harbor_gift", IslePocketsScript.is_harbor_gift_slot(slot_prev))))
	var target_dna := String(exp_raw.get("dish_dna", d.get("dish_dna", extract_slot_dish_dna(slot_prev))))
	var filt_dep := String(exp_raw.get("filter_depositor", d.get("filter_depositor", "all"))).strip_edges().to_lower()
	var target_fp := String(exp_raw.get("fingerprint", d.get("fingerprint", "")))
	return {
		"id": target_id,
		"variant": target_var,
		"locked": target_locked,
		"harbor_gift": target_gift,
		"dish_dna": target_dna,
		"filter_depositor": filt_dep,
		"fingerprint": target_fp,
	}


static func _live_slot_matches_expected(live_slot: Dictionary, exp: Dictionary, db: IsleContentDBScript) -> bool:
	if live_slot.is_empty():
		return false
	var target_id := String(exp.get("id", ""))
	if target_id.is_empty():
		return true
	if String(live_slot.get("id", "")) != target_id:
		return false
	if String(live_slot.get("variant", "")) != String(exp.get("variant", "")):
		return false
	var target_locked := bool(exp.get("locked", false))
	var live_locked := _is_entry_locked(live_slot)
	if target_locked != live_locked:
		return false
	if IslePocketsScript.is_harbor_gift_slot(live_slot) != bool(exp.get("harbor_gift", false)):
		return false
	if extract_slot_dish_dna(live_slot) != String(exp.get("dish_dna", "")):
		return false
	var filt_dep := String(exp.get("filter_depositor", "all")).strip_edges().to_lower()
	if not filt_dep.is_empty() and filt_dep != "all":
		if not _depositor_matches_filter(get_entry_depositor(live_slot), filt_dep):
			return false
	var target_fp := String(exp.get("fingerprint", ""))
	if not target_fp.is_empty():
		if slot_identity_fingerprint(live_slot, db) != target_fp:
			return false
	return true


static func _collect_withdraw_search_homes(entry_or_refs: Variant, refs: Array) -> Array:
	var out: Array = []
	if entry_or_refs is Dictionary:
		var d := entry_or_refs as Dictionary
		if d.has("homes"):
			for h_v in normalize_homes_arg(d.get("homes", null)):
				if not out.has(h_v):
					out.append(h_v)
	for rv in refs:
		if rv is Dictionary:
			var h_r: Variant = (rv as Dictionary).get("home", null)
			if _is_home_like(h_r) and not out.has(h_r):
				out.append(h_r)
	return out


static func _withdraw_shared_common(
	entry_or_refs: Variant,
	qty: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	is_fridge: bool
) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if qty <= 0:
		return {"ok": false, "reason": "invalid_index"}
	var refs := _extract_refs(entry_or_refs)
	var expected := _extract_withdraw_expected(entry_or_refs)
	var has_expected := not expected.is_empty()
	if refs.is_empty() and not has_expected:
		return {"ok": false, "reason": "invalid_index"}

	# Validate every live ref against strict item identity; if concurrent background mutations
	# shifted indices (e.g. a resident ate an earlier slot), relocate matching live slots across homes!
	var resolved_refs: Array[Dictionary] = []
	var used_keys: Dictionary = {}
	var matched_qty := 0
	var had_stale_ref := false

	for rv in refs:
		if not (rv is Dictionary):
			continue
		var rd := rv as Dictionary
		var h := rd.get("home", null) as IsleHomeScript
		var idx := int(rd.get("idx", -1))
		if h == null:
			had_stale_ref = true
			continue
		var src_arr: Array[Dictionary] = h.fridge_items if is_fridge else h.storage_items
		if idx < 0 or idx >= src_arr.size():
			had_stale_ref = true
			continue
		var live_slot := src_arr[idx]
		if live_slot.is_empty() or (has_expected and not _live_slot_matches_expected(live_slot, expected, db)):
			had_stale_ref = true
			continue
		var uk := "%d:%d" % [h.get_instance_id(), idx]
		if used_keys.has(uk):
			continue
		used_keys[uk] = true
		resolved_refs.append({"home": h, "idx": idx})
		matched_qty += maxi(1, int(live_slot.get("qty", 1)))

	if has_expected and (had_stale_ref or matched_qty < qty or resolved_refs.is_empty()):
		var search_homes := _collect_withdraw_search_homes(entry_or_refs, refs)
		var relocated: Array[Dictionary] = []
		for sh_v in search_homes:
			var sh := sh_v as IsleHomeScript
			if sh == null:
				continue
			var s_arr: Array[Dictionary] = sh.fridge_items if is_fridge else sh.storage_items
			for s_i in range(s_arr.size()):
				var uk2 := "%d:%d" % [sh.get_instance_id(), s_i]
				if used_keys.has(uk2):
					continue
				var cand_slot := s_arr[s_i]
				if not _live_slot_matches_expected(cand_slot, expected, db):
					continue
				var fi_r := IsleFoodEcologyScript.get_slot_freshness_info(cand_slot, db) if db != null else {}
				var rem_s := int(fi_r.get("min_rem_sec", 999999999)) if bool(fi_r.get("perishable", false)) else 999999999
				relocated.append({"home": sh, "idx": s_i, "min_rem_sec": rem_s})
				used_keys[uk2] = true
		if relocated.size() > 1:
			relocated.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return int(a.get("min_rem_sec", 999999999)) < int(b.get("min_rem_sec", 999999999))
			)
		for rel_r in relocated:
			resolved_refs.append({"home": rel_r["home"], "idx": int(rel_r["idx"])})

	if resolved_refs.is_empty():
		return {"ok": false, "reason": "stock_changed" if has_expected else "invalid_index"}

	# Single-ref fast path delegates directly to IsleHome AFTER live identity verification.
	if resolved_refs.size() == 1:
		var r0 := resolved_refs[0]
		var h0 := r0.get("home", null) as IsleHomeScript
		var idx0 := int(r0.get("idx", -1))
		if h0 == null:
			return {"ok": false, "reason": "invalid_index"}
		if is_fridge:
			return h0.withdraw_from_fridge(idx0, qty, pockets, db)
		return h0.withdraw_to_pocket(idx0, qty, pockets, db)

	# Multi-ref atomic plan: simulate exact FIFO splits across verified refs BEFORE mutating any home or pocket!
	var iid := ""
	var variant := ""
	var dur := -1
	var lim := 1
	var rem := qty
	var plan: Array[Dictionary] = []
	var agg_taken_meta: Dictionary = {}
	var agg_taken_qty := 0

	for rv in resolved_refs:
		if rem <= 0:
			break
		var h := rv.get("home", null) as IsleHomeScript
		var idx := int(rv.get("idx", -1))
		if h == null:
			continue
		var src_arr: Array[Dictionary] = h.fridge_items if is_fridge else h.storage_items
		if idx < 0 or idx >= src_arr.size():
			continue
		var st := src_arr[idx]
		if st.is_empty():
			continue
		if has_expected and not _live_slot_matches_expected(st, expected, db):
			continue
		var st_iid := String(st.get("id", ""))
		var st_var := String(st.get("variant", ""))
		if iid.is_empty():
			iid = st_iid
			variant = st_var
			dur = int(st.get("durability", -1))
			lim = db.get_stack_limit(iid) if db != null else 1
			rem = mini(rem, lim)
		elif st_iid != iid or st_var != variant:
			continue
		var have := maxi(1, int(st.get("qty", 1)))
		var take := mini(rem, have)
		if take <= 0:
			continue
		var st_meta: Dictionary = st.get("meta", {}) as Dictionary if (st.get("meta") is Dictionary) else {}
		var sp := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, st_meta, have, take, db)
		var taken_m := IslePocketsScript.strip_depositor_meta(sp["taken_meta"] as Dictionary)
		var remain_m := (sp["remain_meta"] as Dictionary).duplicate(true)
		if agg_taken_qty == 0:
			agg_taken_meta = taken_m.duplicate(true)
		else:
			if not IslePocketsScript.harbor_gift_metas_stack_compatible(agg_taken_meta, taken_m) \
				or not IsleFoodEcologyScript.can_merge_fresh_meta(iid, agg_taken_meta, taken_m, db):
				break
			agg_taken_meta = IsleFoodEcologyScript.merge_fresh_meta(iid, agg_taken_meta, agg_taken_qty, taken_m, take, db)
		agg_taken_qty += take
		rem -= take
		plan.append({
			"home": h,
			"idx": idx,
			"have": have,
			"take": take,
			"remain_meta": remain_m,
		})

	if agg_taken_qty <= 0 or iid.is_empty():
		return {"ok": false, "reason": "stock_changed" if has_expected else "invalid_index"}
	if not pockets.can_add(iid, agg_taken_qty, variant, agg_taken_meta):
		return {"ok": false, "reason": "pocket_full"}
	var add_r := pockets.add_item(iid, agg_taken_qty, dur, variant, agg_taken_meta)
	if not bool(add_r.get("ok", false)):
		return add_r

	# Group removals by home and remove emptied slots in descending index order to avoid shifting.
	var removals_by_home: Dictionary = {} # home_instance_id -> {home, idxs: Array[int]}
	for pe in plan:
		var h := pe["home"] as IsleHomeScript
		var idx := int(pe["idx"])
		var have := int(pe["have"])
		var take := int(pe["take"])
		if not is_fridge:
			h.storage_revision += 1
		if take >= have:
			var hid_k := h.get_instance_id()
			if not removals_by_home.has(hid_k):
				removals_by_home[hid_k] = {"home": h, "idxs": []}
			(removals_by_home[hid_k]["idxs"] as Array).append(idx)
		else:
			var arr_m: Array[Dictionary] = h.fridge_items if is_fridge else h.storage_items
			var cur_d := arr_m[idx]
			cur_d["qty"] = have - take
			cur_d["meta"] = (pe["remain_meta"] as Dictionary).duplicate(true)
			arr_m[idx] = cur_d

	for rk in removals_by_home.keys():
		var rec := removals_by_home[rk] as Dictionary
		var h_rm := rec["home"] as IsleHomeScript
		var idxs: Array = rec["idxs"] as Array
		idxs.sort()
		var arr_rm: Array[Dictionary] = h_rm.fridge_items if is_fridge else h_rm.storage_items
		for ri in range(idxs.size() - 1, -1, -1):
			var rm_i := int(idxs[ri])
			if rm_i >= 0 and rm_i < arr_rm.size():
				arr_rm.remove_at(rm_i)

	return {"ok": true, "item_id": iid, "qty": agg_taken_qty}


static func withdraw_from_shared_storage(
	entry_or_refs: Variant,
	qty: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript
) -> Dictionary:
	return _withdraw_shared_common(entry_or_refs, qty, pockets, db, false)


static func withdraw_from_shared_fridge(
	entry_or_refs: Variant,
	qty: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript
) -> Dictionary:
	return _withdraw_shared_common(entry_or_refs, qty, pockets, db, true)


static func deliver_workbench_item_shared(
	pockets: IslePocketsScript,
	homes_arg: Variant,
	db: IsleContentDBScript,
	iid: String,
	qty: int,
	meta: Dictionary,
	variant: String = "",
	depositor_cid: String = ""
) -> String:
	var pocket_meta := IslePocketsScript.strip_depositor_meta(meta)
	if pockets != null and pockets.can_add(iid, qty, variant, pocket_meta) and bool(pockets.add_item(iid, qty, -1, variant, pocket_meta).get("ok", false)):
		return "pockets"
	var homes := normalize_homes_arg(homes_arg)
	var store_meta := tag_meta_with_depositor(meta, depositor_cid)
	var dests := _eligible_storage_deposit_homes(homes)
	for h_v in dests:
		var h := h_v as IsleHomeScript
		if h.can_store_item(iid, qty, variant, store_meta, db):
			h._append_or_merge_storage(iid, qty, -1, variant, store_meta, db)
			return "storage"
	if not homes.is_empty():
		var fallback_h := homes[0] as IsleHomeScript
		fallback_h.migration_overflow.append({"id": iid, "qty": qty, "variant": variant, "meta": store_meta.duplicate(true), "durability": -1})
	return "overflow"


static func deliver_cooked_item_shared(
	pockets: IslePocketsScript,
	homes_arg: Variant,
	db: IsleContentDBScript,
	iid: String,
	qty: int,
	variant: String,
	meta: Dictionary,
	depositor_cid: String = ""
) -> String:
	var pocket_meta := IslePocketsScript.strip_depositor_meta(meta)
	if pockets != null and pockets.can_add(iid, qty, variant, pocket_meta) and bool(pockets.add_item(iid, qty, -1, variant, pocket_meta).get("ok", false)):
		return "pockets"
	var homes := normalize_homes_arg(homes_arg)
	var store_meta := tag_meta_with_depositor(meta, depositor_cid)
	if IsleHomeScript.is_fridge_eligible_item(iid, db):
		var f_dests := _eligible_fridge_deposit_homes(homes)
		for fh_v in f_dests:
			var fh := fh_v as IsleHomeScript
			if fh.get_fridge_used_count() + fh.calc_fridge_slots_needed(iid, qty, variant, store_meta, db) <= IsleHomeScript.FRIDGE_CAPACITY:
				fh._append_or_merge_fridge(iid, qty, -1, variant, store_meta, db)
				return "fridge"
	var s_dests := _eligible_storage_deposit_homes(homes)
	for sh_v in s_dests:
		var sh := sh_v as IsleHomeScript
		if sh.can_store_item(iid, qty, variant, store_meta, db):
			sh._append_or_merge_storage(iid, qty, -1, variant, store_meta, db)
			return "storage"
	if not homes.is_empty():
		var fallback_h := homes[0] as IsleHomeScript
		fallback_h.migration_overflow.append({"id": iid, "qty": qty, "variant": variant, "meta": store_meta.duplicate(true), "durability": -1})
	return "overflow"
