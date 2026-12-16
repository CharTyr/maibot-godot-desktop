extends RefCounted
## Mai Valley · 独立物品账本（面向 preload 使用，不依赖全局 class_name 缓存）
## 单一真源：稳定 item_id、归属、唯一位置与选择性模拟进度。
## 每件物品在任意时刻只能处于 world_surface / held / backpack 三者之一，杜绝多处并存或重启复制。

const BACKPACK_COLS: int = 5
const BACKPACK_ROWS: int = 4
const BACKPACK_CAPACITY: int = BACKPACK_COLS * BACKPACK_ROWS
const VALID_LOCATION_KINDS: PackedStringArray = ["world_surface", "held", "backpack"]
const VALID_OWNER_SCOPES: PackedStringArray = ["private", "household", "public"]

var items: Dictionary = {} # item_id -> item dict
var next_seq: int = 1
var bootstrapped_formal: bool = false


func clear() -> void:
	items.clear()
	next_seq = 1
	bootstrapped_formal = false


func export_items() -> Dictionary:
	return items.duplicate(true)


func import_items(raw_items: Dictionary, is_bootstrapped: bool = true) -> void:
	items = raw_items.duplicate(true)
	bootstrapped_formal = is_bootstrapped
	var max_n: int = 0
	var need_slot_ids: Array[String] = []
	for k in items.keys():
		var ks := String(k)
		var parts := ks.split("_")
		if not parts.is_empty():
			var tail := parts[parts.size() - 1]
			if tail.is_valid_int():
				max_n = maxi(max_n, tail.to_int())
		var it: Dictionary = items[ks]
		it.erase("grid_size")
		var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
		if String(loc.get("kind", "")) == "backpack":
			if loc.has("slot_idx"):
				var si := int(loc.get("slot_idx", 0))
				if si >= 0 and si < BACKPACK_CAPACITY:
					it["location"] = {"kind": "backpack", "holder_id": String(loc.get("holder_id", "")), "slot_idx": si}
				else:
					need_slot_ids.append(ks)
			else:
				need_slot_ids.append(ks)
	next_seq = maxi(next_seq, max_n + 1)
	if not need_slot_ids.is_empty():
		need_slot_ids.sort()
		for nid in need_slot_ids:
			var it_n: Dictionary = items[nid]
			var hid := String((it_n.get("location", {}) as Dictionary).get("holder_id", ""))
			var free_s := find_free_backpack_slot(hid)
			if free_s >= 0:
				it_n["location"] = {"kind": "backpack", "holder_id": hid, "slot_idx": free_s}


func allocate_item_id(kind: String, requested: String = "") -> String:
	var clean_req := requested.strip_edges()
	if not clean_req.is_empty() and not items.has(clean_req):
		return clean_req
	var clean_kind := kind.strip_edges().to_lower()
	if clean_kind.is_empty():
		clean_kind = "item"
	while true:
		var cand := "item_%s_%02d" % [clean_kind, next_seq]
		next_seq += 1
		if not items.has(cand):
			return cand
	return "item_%s_%d" % [clean_kind, Time.get_ticks_usec()]


static func validate_items_dict(raw_items: Variant) -> Dictionary:
	if not (raw_items is Dictionary):
		return {"ok": false, "reason": "invalid_items"}
	var d: Dictionary = raw_items
	var held_by_holder: Dictionary = {}
	var bag_slots: Dictionary = {}
	var surface_uids: Dictionary = {}

	for key in d.keys():
		if typeof(key) != TYPE_STRING or String(key).strip_edges().is_empty():
			return {"ok": false, "reason": "invalid_item_id"}
		var item_id: String = String(key)
		var entry: Variant = d[key]
		if not (entry is Dictionary):
			return {"ok": false, "reason": "invalid_item_entry"}
		var it: Dictionary = entry
		if String(it.get("item_id", "")) != item_id:
			return {"ok": false, "reason": "invalid_item_id"}
		if String(it.get("kind", "")).strip_edges().is_empty():
			return {"ok": false, "reason": "invalid_item_kind"}
		if String(it.get("block_id", "")).strip_edges().is_empty():
			return {"ok": false, "reason": "invalid_item_block"}
		var scope := String(it.get("owner_scope", "private"))
		if not (scope in VALID_OWNER_SCOPES):
			return {"ok": false, "reason": "invalid_owner_scope"}

		var loc_v: Variant = it.get("location", null)
		if not (loc_v is Dictionary):
			return {"ok": false, "reason": "invalid_item_location"}
		var loc: Dictionary = loc_v
		var lkind := String(loc.get("kind", ""))
		if not (lkind in VALID_LOCATION_KINDS):
			return {"ok": false, "reason": "invalid_item_location"}
		match lkind:
			"world_surface":
				var sp := String(loc.get("scene_path", "")).strip_edges()
				var uid := String(loc.get("inst_uid", "")).strip_edges()
				var host := String(loc.get("host_uid", "")).strip_edges()
				var pid := String(loc.get("plane_id", "")).strip_edges()
				if sp.is_empty() or uid.is_empty() or host.is_empty() or pid.is_empty():
					return {"ok": false, "reason": "invalid_surface_location"}
				for num_k in ["local_x", "local_z", "rot_y_rel"]:
					var nv: Variant = loc.get(num_k, 0.0)
					if not (nv is float or nv is int) or not is_finite(float(nv)):
						return {"ok": false, "reason": "invalid_surface_location"}
				var skey := sp + "::" + uid
				if surface_uids.has(skey):
					return {"ok": false, "reason": "duplicate_surface_item"}
				surface_uids[skey] = item_id
			"held":
				var hid := String(loc.get("holder_id", "")).strip_edges()
				if hid.is_empty():
					return {"ok": false, "reason": "invalid_held_location"}
				if held_by_holder.has(hid):
					return {"ok": false, "reason": "duplicate_held_item"}
				held_by_holder[hid] = item_id
			"backpack":
				var bid := String(loc.get("holder_id", "")).strip_edges()
				if bid.is_empty():
					return {"ok": false, "reason": "invalid_backpack_location"}
				var raw_slot: Variant = loc.get("slot_idx", -1)
				if not (raw_slot is int or raw_slot is float):
					return {"ok": false, "reason": "invalid_backpack_slot"}
				var sf := float(raw_slot)
				if not is_finite(sf) or floorf(sf) != sf:
					return {"ok": false, "reason": "invalid_backpack_slot"}
				var si := int(sf)
				if si < 0 or si >= BACKPACK_CAPACITY:
					return {"ok": false, "reason": "invalid_backpack_slot"}
				var bkey := "%s::%d" % [bid.to_lower(), si]
				if bag_slots.has(bkey):
					return {"ok": false, "reason": "duplicate_backpack_slot"}
				bag_slots[bkey] = item_id

		var st_v: Variant = it.get("state", {})
		if not (st_v is Dictionary):
			return {"ok": false, "reason": "invalid_item_state"}
		var st: Dictionary = st_v
		if st.has("reading_progress"):
			var rp: Variant = st["reading_progress"]
			if not (rp is float or rp is int) or not is_finite(float(rp)) or float(rp) < 0.0 or float(rp) > 1.0:
				return {"ok": false, "reason": "invalid_reading_progress"}

	return {"ok": true, "reason": ""}


func bootstrap_from_formal_templates() -> void:
	if bootstrapped_formal:
		return
	for sc_meta in ValleyWorldTopology.FORMAL_SCENES:
		var sc_path := String(sc_meta.get("path", ""))
		if sc_path.is_empty() or not FileAccess.file_exists(sc_path):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(sc_path))
		if not (parsed is Dictionary):
			continue
		var sc_d: Dictionary = parsed
		for blk_v in sc_d.get("blocks", []):
			if not (blk_v is Dictionary):
				continue
			var blk: Dictionary = blk_v
			var iid := String(blk.get("item_id", "")).strip_edges()
			if iid.is_empty() or items.has(iid):
				continue
			var sb: Dictionary = blk.get("surface_binding", {}) if blk.get("surface_binding", null) is Dictionary else {}
			if sb.is_empty():
				continue
			var meta: Dictionary = blk.get("item_meta", {}) if blk.get("item_meta", null) is Dictionary else {}
			var kind := String(meta.get("kind", "book"))
			var total_pages := maxi(1, int(meta.get("total_pages", 120)))
			var progress := clampf(float(meta.get("reading_progress", 0.0)), 0.0, 1.0)
			items[iid] = {
				"item_id": iid,
				"kind": kind,
				"title": String(meta.get("title", "未命名书籍")),
				"block_id": String(blk.get("id", "prop_book_stack")),
				"variant": String(blk.get("variant", "default")),
				"handheld_prop": String(meta.get("handheld_prop", "book")),
				"owner_scope": String(meta.get("owner_scope", "private")),
				"owner_id": String(meta.get("owner_id", "")),
				"location": {
					"kind": "world_surface",
					"scene_path": sc_path,
					"inst_uid": String(blk.get("inst_uid", iid)),
					"host_uid": String(sb.get("host_uid", "")),
					"plane_id": String(sb.get("plane_id", "tier_0")),
					"local_x": snappedf(float(sb.get("local_x", 0.0)), 0.001),
					"local_z": snappedf(float(sb.get("local_z", 0.0)), 0.001),
					"rot_y_rel": snappedf(float(sb.get("rot_y_rel", 0.0)), 0.1),
					"mirror_rel": bool(sb.get("mirror_rel", false)),
				},
				"state": {
					"reading_progress": snappedf(progress, 0.0001),
					"pages_read": clampi(int(roundf(progress * float(total_pages))), 0, total_pages),
					"total_pages": total_pages,
					"last_reader_id": String(meta.get("last_reader_id", "")),
				},
			}
	bootstrapped_formal = true


func get_item(item_id: String) -> Dictionary:
	if items.has(item_id):
		return (items[item_id] as Dictionary).duplicate(true)
	return {}


func list_items(filters: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var want_holder := String(filters.get("holder_id", "")).strip_edges().to_lower()
	var want_scene := String(filters.get("scene_path", "")).strip_edges()
	var want_loc := String(filters.get("location_kind", "")).strip_edges().to_lower()
	var want_kind := String(filters.get("kind", "")).strip_edges().to_lower()
	var want_owner := String(filters.get("owner_id", "")).strip_edges().to_lower()
	var want_host := String(filters.get("host_uid", "")).strip_edges()

	var sorted_ids: Array = items.keys()
	sorted_ids.sort()
	for iid in sorted_ids:
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if not want_kind.is_empty() and String(it.get("kind", "")).to_lower() != want_kind:
			continue
		if not want_owner.is_empty() and String(it.get("owner_id", "")).to_lower() != want_owner:
			continue
		if not want_loc.is_empty() and String(loc.get("kind", "")).to_lower() != want_loc:
			continue
		if not want_holder.is_empty() and String(loc.get("holder_id", "")).to_lower() != want_holder:
			continue
		if not want_scene.is_empty() and String(loc.get("scene_path", "")) != want_scene:
			continue
		if not want_host.is_empty() and String(loc.get("host_uid", "")) != want_host:
			continue
		out.append(it.duplicate(true))
	return out


func get_held_item_for(holder_id: String) -> Dictionary:
	var want := holder_id.strip_edges().to_lower()
	if want.is_empty():
		return {}
	for it_v in items.values():
		var it: Dictionary = it_v
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) == "held" and String(loc.get("holder_id", "")).to_lower() == want:
			return it.duplicate(true)
	return {}


func get_backpack_items_for(holder_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = list_items({"holder_id": holder_id, "location_kind": "backpack"})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int((a.get("location", {}) as Dictionary).get("slot_idx", 0))
		var sb := int((b.get("location", {}) as Dictionary).get("slot_idx", 0))
		if sa != sb:
			return sa < sb
		return String(a.get("item_id", "")) < String(b.get("item_id", ""))
	)
	return out


func get_surface_items_in_scene(scene_path: String) -> Array[Dictionary]:
	return list_items({"scene_path": scene_path, "location_kind": "world_surface"})


static func can_resident_use_item(it: Dictionary, holder_id: String) -> bool:
	var scope := String(it.get("owner_scope", "private")).strip_edges().to_lower()
	if scope in ["public", "household"]:
		return true
	var owner_id := String(it.get("owner_id", "")).strip_edges().to_lower()
	if owner_id.is_empty():
		return true
	return owner_id == holder_id.strip_edges().to_lower()


func is_book_accessible_for(
	item_id: String,
	holder_id: String,
	scene_path: String,
	live_loader: ValleySceneLoader = null
) -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "location_kind": "", "item": {}, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	if String(it.get("kind", "")).to_lower() != "book":
		return {"ok": false, "location_kind": "", "item": {}, "reason": "not_a_book"}
	var loc: Dictionary = it.get("location", {})
	var lkind := String(loc.get("kind", ""))
	var want_h := holder_id.strip_edges().to_lower()
	if lkind == "held":
		if String(loc.get("holder_id", "")).to_lower() != want_h:
			return {"ok": false, "location_kind": lkind, "item": {}, "reason": "held_by_other"}
		return {"ok": true, "location_kind": "held", "item": it.duplicate(true), "reason": ""}
	if lkind == "backpack":
		if String(loc.get("holder_id", "")).to_lower() != want_h:
			return {"ok": false, "location_kind": lkind, "item": {}, "reason": "in_other_backpack"}
		return {"ok": true, "location_kind": "backpack", "item": it.duplicate(true), "reason": ""}
	if lkind == "world_surface":
		if String(loc.get("scene_path", "")) != scene_path:
			return {"ok": false, "location_kind": lkind, "item": {}, "reason": "in_other_scene"}
		if not can_resident_use_item(it, holder_id):
			return {"ok": false, "location_kind": lkind, "item": {}, "reason": "owner_permission_required"}
		if live_loader != null and live_loader.current_scene_path == scene_path:
			var rec: Dictionary = live_loader.find_record_by_item_id(item_id)
			if rec.is_empty():
				rec = live_loader.find_record_by_uid(String(loc.get("inst_uid", "")))
			if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
				return {"ok": false, "location_kind": lkind, "item": {}, "reason": "surface_block_missing"}
		return {"ok": true, "location_kind": "world_surface", "item": it.duplicate(true), "reason": ""}
	return {"ok": false, "location_kind": lkind, "item": {}, "reason": "unavailable"}


func find_accessible_books_for(
	holder_id: String,
	scene_path: String,
	exclude_item_ids: Dictionary = {},
	live_loader: ValleySceneLoader = null
) -> Array[Dictionary]:
	var cands: Array[Dictionary] = []
	for iid_k in items.keys():
		var iid := String(iid_k)
		if exclude_item_ids.has(iid):
			continue
		var chk := is_book_accessible_for(iid, holder_id, scene_path, live_loader)
		if bool(chk.get("ok", false)):
			cands.append(chk["item"] as Dictionary)
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := float((a.get("state", {}) as Dictionary).get("reading_progress", 0.0))
		var pb := float((b.get("state", {}) as Dictionary).get("reading_progress", 0.0))
		var a_unfin := pa < 0.9999
		var b_unfin := pb < 0.9999
		if a_unfin != b_unfin:
			return a_unfin
		# Prefer books already started (continuation!) among unfinished books
		var a_started := pa > 0.001
		var b_started := pb > 0.001
		if a_started != b_started:
			return a_started
		var la := String((a.get("location", {}) as Dictionary).get("kind", ""))
		var lb := String((b.get("location", {}) as Dictionary).get("kind", ""))
		var rank_a := 0 if la == "held" else (1 if la == "world_surface" else 2)
		var rank_b := 0 if lb == "held" else (1 if lb == "world_surface" else 2)
		if rank_a != rank_b:
			return rank_a < rank_b
		return String(a.get("item_id", "")) < String(b.get("item_id", ""))
	)
	return cands


static func _is_saved_surface_spot_occupied(
	scene_dict: Dictionary,
	catalog: ValleyCatalog,
	host_uid: String,
	plane_id: String,
	lx: float,
	lz: float,
	rot_y_rel: float,
	item_block_id: String,
	except_item_id: String = ""
) -> bool:
	var my_ext := _block_half_extents_xz(catalog, item_block_id, rot_y_rel)
	var blocks: Array = scene_dict.get("blocks", []) if scene_dict.get("blocks", null) is Array else []
	for bv in blocks:
		if not (bv is Dictionary):
			continue
		var bd: Dictionary = bv
		if not except_item_id.is_empty() and String(bd.get("item_id", "")) == except_item_id:
			continue
		var sb: Variant = bd.get("surface_binding", null)
		if not (sb is Dictionary):
			continue
		var sbd: Dictionary = sb
		if String(sbd.get("host_uid", "")) != host_uid or String(sbd.get("plane_id", "")) != plane_id:
			continue
		var other_ext := _block_half_extents_xz(catalog, String(bd.get("id", "")), float(sbd.get("rot_y_rel", 0.0)))
		var min_dx := (my_ext.x + other_ext.x) * 0.82
		var min_dz := (my_ext.y + other_ext.y) * 0.82
		if absf(float(sbd.get("local_x", 0.0)) - lx) < min_dx and absf(float(sbd.get("local_z", 0.0)) - lz) < min_dz:
			return true
	return false


static func _clear_saved_resident_hand_and_seat(scene_dict: Dictionary, holder_id: String, stand_up: bool = true) -> void:
	var want := holder_id.strip_edges().to_lower()
	var refs: Array = scene_dict.get("residents_ref", []) if scene_dict.get("residents_ref", null) is Array else []
	for rv in refs:
		if not (rv is Dictionary):
			continue
		var r: Dictionary = rv
		if String(r.get("char_id", "")).to_lower() != want:
			continue
		r.erase("held_item_id")
		if String(r.get("equipped_prop", "")) == "book":
			r.erase("equipped_prop")
		if stand_up:
			r.erase("seat_uid")
			r["sprite"] = String(r.get("char_id", holder_id)) + "_front.png"
	if stand_up:
		for bv in scene_dict.get("blocks", []):
			if not (bv is Dictionary):
				continue
			var st: Variant = (bv as Dictionary).get("state", null)
			if not (st is Dictionary):
				continue
			var st_d: Dictionary = st
			var ids: Array = st_d.get("occupant_ids", []) if st_d.get("occupant_ids", null) is Array else []
			var changed := false
			for i in range(ids.size() - 1, -1, -1):
				if String(ids[i]).to_lower() == want:
					ids.remove_at(i)
					changed = true
			if String(st_d.get("occupant_id", "")).to_lower() == want:
				changed = true
			if changed:
				st_d["occupant_ids"] = ids
				st_d["occupied"] = not ids.is_empty()
				st_d["occupant_id"] = String(ids[0]) if not ids.is_empty() else ""


func place_item_on_saved_scene_surface(
	scene_dict: Dictionary,
	scene_path: String,
	catalog: ValleyCatalog,
	holder_id: String,
	item_id: String,
	preferred_target: Dictionary = {}
) -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var want := holder_id.strip_edges().to_lower()
	if not (String(loc.get("kind", "")) in ["held", "backpack"]) or String(loc.get("holder_id", "")).to_lower() != want:
		return {"ok": false, "reason": "item_not_possessed"}
	var cid := String(loc["holder_id"])
	var block_id := String(it.get("block_id", "prop_book_stack"))
	var blocks: Array = scene_dict.get("blocks", []) if scene_dict.get("blocks", null) is Array else []

	var chosen_link := {}
	# 1. Try preferred return target first
	if not preferred_target.is_empty():
		var pref_host := String(preferred_target.get("host_uid", ""))
		var pref_plane := String(preferred_target.get("plane_id", "tier_0"))
		var host_exists := false
		for bv in blocks:
			if bv is Dictionary and String((bv as Dictionary).get("inst_uid", "")) == pref_host:
				host_exists = true
				break
		if host_exists:
			var plx := float(preferred_target.get("local_x", 0.0))
			var plz := float(preferred_target.get("local_z", 0.0))
			var prot := float(preferred_target.get("rot_y_rel", 0.0))
			if not _is_saved_surface_spot_occupied(scene_dict, catalog, pref_host, pref_plane, plx, plz, prot, block_id, item_id):
				chosen_link = {
					"host_uid": pref_host,
					"plane_id": pref_plane,
					"local_x": snappedf(plx, 0.001),
					"local_z": snappedf(plz, 0.001),
					"rot_y_rel": snappedf(prot, 0.1),
					"mirror_rel": bool(preferred_target.get("mirror_rel", false)),
				}

	# 2. Scan alternate surface spots on saved scene blocks
	if chosen_link.is_empty() and catalog != null:
		var pref_uid := String(preferred_target.get("host_uid", ""))
		var host_list: Array[Dictionary] = []
		for bv in blocks:
			if not (bv is Dictionary):
				continue
			var bd: Dictionary = bv
			var h_bid := String(bd.get("id", ""))
			if not catalog.has_block(h_bid):
				continue
			var sps: Variant = catalog.get_block(h_bid).get("surface_planes", [])
			if not (sps is Array) or (sps as Array).is_empty():
				continue
			if String(bd.get("inst_uid", "")) == pref_uid:
				host_list.push_front(bd)
			else:
				host_list.append(bd)
		for h_blk in host_list:
			var h_uid := String(h_blk.get("inst_uid", ""))
			var h_meta: Dictionary = catalog.get_block(String(h_blk.get("id", "")))
			var planes: Array = h_meta.get("surface_planes", [])
			for pv in planes:
				if not (pv is Dictionary):
					continue
				var pl: Dictionary = pv
				var pid := String(pl.get("id", "tier_0"))
				var min_x := float(pl.get("min_x", -0.3))
				var max_x := float(pl.get("max_x", 0.3))
				var min_z := float(pl.get("min_z", -0.25))
				var max_z := float(pl.get("max_z", 0.25))
				var cx := (min_x + max_x) * 0.5
				var cz := (min_z + max_z) * 0.5
				var xs: Array[float] = [cx, cx + 0.35, cx - 0.35, cx + 0.72, cx - 0.72, max_x - 0.32, min_x + 0.32]
				var zs: Array[float] = [cz, cz + 0.16, cz - 0.16]
				for xc in xs:
					if xc < min_x + 0.15 or xc > max_x - 0.15:
						continue
					for zc in zs:
						if zc < min_z + 0.12 or zc > max_z - 0.12:
							continue
						if not _is_saved_surface_spot_occupied(scene_dict, catalog, h_uid, pid, xc, zc, 8.0, block_id, item_id):
							chosen_link = {
								"host_uid": h_uid,
								"plane_id": pid,
								"local_x": snappedf(xc, 0.001),
								"local_z": snappedf(zc, 0.001),
								"rot_y_rel": 8.0,
								"mirror_rel": false,
							}
							break
					if not chosen_link.is_empty():
						break
				if not chosen_link.is_empty():
					break
			if not chosen_link.is_empty():
				break

	if not chosen_link.is_empty():
		it["location"] = {
			"kind": "world_surface",
			"scene_path": scene_path,
			"inst_uid": item_id,
			"host_uid": String(chosen_link["host_uid"]),
			"plane_id": String(chosen_link["plane_id"]),
			"local_x": float(chosen_link["local_x"]),
			"local_z": float(chosen_link["local_z"]),
			"rot_y_rel": float(chosen_link["rot_y_rel"]),
			"mirror_rel": bool(chosen_link["mirror_rel"]),
		}
		reconcile_scene_dict(scene_dict, scene_path, catalog)
		_clear_saved_resident_hand_and_seat(scene_dict, cid, true)
		return {"ok": true, "destination": "world_surface", "item": it.duplicate(true)}

	# 3. Fallback: stow cleanly in backpack if no free surface exists
	var stow_res := stow_held_item(null, cid, item_id)
	if bool(stow_res.get("ok", false)):
		_clear_saved_resident_hand_and_seat(scene_dict, cid, true)
		return {"ok": true, "destination": "backpack", "item": stow_res["item"]}
	return {"ok": false, "reason": "no_return_destination"}


func find_free_backpack_slot(holder_id: String) -> int:
	var want := holder_id.strip_edges().to_lower()
	var used: Dictionary = {}
	for it_v in items.values():
		var loc: Dictionary = (it_v as Dictionary).get("location", {})
		if String(loc.get("kind", "")) == "backpack" and String(loc.get("holder_id", "")).to_lower() == want:
			used[int(loc.get("slot_idx", -1))] = true
	for slot_i in range(BACKPACK_CAPACITY):
		if not used.has(slot_i):
			return slot_i
	return -1


func get_backpack_item_at_slot(holder_id: String, slot_idx: int) -> Dictionary:
	if slot_idx < 0 or slot_idx >= BACKPACK_CAPACITY:
		return {}
	var want := holder_id.strip_edges().to_lower()
	for it_v in items.values():
		var it: Dictionary = it_v
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) == "backpack" and String(loc.get("holder_id", "")).to_lower() == want and int(loc.get("slot_idx", -1)) == slot_idx:
			return it.duplicate(true)
	return {}


func get_backpack_occupancy_stats(holder_id: String) -> Dictionary:
	var bag := get_backpack_items_for(holder_id)
	return {
		"cols": BACKPACK_COLS,
		"rows": BACKPACK_ROWS,
		"used_slots": bag.size(),
		"total_slots": BACKPACK_CAPACITY,
		"item_count": bag.size(),
	}


func move_backpack_item(holder_id: String, item_id: String, target_slot: int) -> Dictionary:
	if target_slot < 0 or target_slot >= BACKPACK_CAPACITY:
		return {"ok": false, "reason": "invalid_slot"}
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var want := holder_id.strip_edges().to_lower()
	if String(loc.get("kind", "")) != "backpack" or String(loc.get("holder_id", "")).to_lower() != want:
		return {"ok": false, "reason": "item_not_in_backpack"}
	var cid := String(loc["holder_id"])
	var orig_slot := int(loc.get("slot_idx", 0))
	if orig_slot == target_slot:
		return {"ok": true, "item": it.duplicate(true), "swapped_item_id": ""}
	var other := get_backpack_item_at_slot(cid, target_slot)
	var swapped_id := ""
	if not other.is_empty():
		swapped_id = String(other["item_id"])
		(items[swapped_id] as Dictionary)["location"] = {
			"kind": "backpack",
			"holder_id": cid,
			"slot_idx": orig_slot,
		}
	it["location"] = {
		"kind": "backpack",
		"holder_id": cid,
		"slot_idx": target_slot,
	}
	return {"ok": true, "item": it.duplicate(true), "swapped_item_id": swapped_id}


func auto_sort_backpack(holder_id: String) -> Dictionary:
	var bag := get_backpack_items_for(holder_id)
	if bag.is_empty():
		return {"ok": true, "moved": 0}
	var cid := String((bag[0].get("location", {}) as Dictionary).get("holder_id", holder_id.strip_edges()))
	bag.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ka := String(a.get("kind", ""))
		var kb := String(b.get("kind", ""))
		if ka != kb:
			return ka < kb
		var ta := String(a.get("title", ""))
		var tb := String(b.get("title", ""))
		if ta != tb:
			return ta < tb
		return String(a.get("item_id", "")) < String(b.get("item_id", ""))
	)
	var moved := 0
	for idx in range(bag.size()):
		var iid := String(bag[idx]["item_id"])
		var cur_slot := int(((items[iid] as Dictionary).get("location", {}) as Dictionary).get("slot_idx", -1))
		if cur_slot != idx:
			moved += 1
		(items[iid] as Dictionary)["location"] = {
			"kind": "backpack",
			"holder_id": cid,
			"slot_idx": idx,
		}
	return {"ok": true, "moved": moved}


func rename_holder(old_cid: String, new_cid: String) -> void:
	var old_l := old_cid.strip_edges().to_lower()
	var new_s := new_cid.strip_edges()
	if old_l.is_empty() or new_s.is_empty() or old_l == new_s.to_lower():
		return
	for iid in items.keys():
		var it: Dictionary = items[iid]
		if String(it.get("owner_id", "")).to_lower() == old_l:
			it["owner_id"] = new_s
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("holder_id", "")).to_lower() == old_l:
			loc["holder_id"] = new_s
		var st: Dictionary = it.get("state", {})
		if String(st.get("last_reader_id", "")).to_lower() == old_l:
			st["last_reader_id"] = new_s


static func _block_half_extents_xz(catalog: ValleyCatalog, block_id: String, rot_y_deg: float) -> Vector2:
	var hx := 0.24
	var hz := 0.22
	if catalog != null and catalog.has_block(block_id):
		var meta: Dictionary = catalog.get_block(block_id)
		var aabb: Dictionary = meta.get("aabb", {})
		var sz: Variant = aabb.get("size", null)
		if sz is Array and (sz as Array).size() >= 3:
			hx = maxf(0.14, float((sz as Array)[0]) * 0.5)
			hz = maxf(0.14, float((sz as Array)[2]) * 0.5)
	var r := fposmod(rot_y_deg, 180.0)
	if r > 45.0 and r < 135.0:
		return Vector2(hz, hx)
	return Vector2(hx, hz)


static func is_surface_spot_occupied(
	scene_loader: ValleySceneLoader,
	host_rec: Dictionary,
	link: Dictionary,
	item_block_id: String,
	except_uid: String = ""
) -> bool:
	if scene_loader == null or host_rec.is_empty():
		return true
	if scene_loader.surface_slot_taken(link, except_uid):
		return true
	var my_ext := _block_half_extents_xz(scene_loader.catalog, item_block_id, float(link.get("rot_y_rel", 0.0)))
	var lx := float(link.get("local_x", 0.0))
	var lz := float(link.get("local_z", 0.0))
	var pid := String(link.get("plane_id", ""))
	for child in scene_loader.surface_children(String(link.get("host_uid", ""))):
		var cd: Dictionary = child.get("data", {})
		if String(cd.get("inst_uid", "")) == except_uid:
			continue
		var sb: Dictionary = cd.get("surface_binding", {})
		if String(sb.get("plane_id", "")) != pid:
			continue
		var other_ext := _block_half_extents_xz(scene_loader.catalog, String(cd.get("id", "")), float(sb.get("rot_y_rel", 0.0)))
		var min_dx := (my_ext.x + other_ext.x) * 0.82
		var min_dz := (my_ext.y + other_ext.y) * 0.82
		if absf(float(sb.get("local_x", 0.0)) - lx) < min_dx and absf(float(sb.get("local_z", 0.0)) - lz) < min_dz:
			return true
	return false


static func _resolve_surface_target(
	scene_loader: ValleySceneLoader,
	item_block_id: String,
	target: Dictionary,
	except_uid: String = ""
) -> Dictionary:
	if scene_loader == null:
		return {"ok": false, "reason": "scene_not_ready"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	var host_uid := String(target.get("host_uid", "")).strip_edges()
	var rec_host: Dictionary = scene_loader.find_record_by_uid(host_uid)
	if rec_host.is_empty() or not is_instance_valid(rec_host.get("node", null)):
		return {"ok": false, "reason": "invalid_host"}
	var planes_h: Array[Dictionary] = scene_loader.get_record_local_surface_planes(rec_host)
	if planes_h.is_empty():
		return {"ok": false, "reason": "no_surface_planes"}

	var chosen_idx := planes_h.size() - 1
	if target.has("plane_id"):
		chosen_idx = -1
		var want_pid := String(target["plane_id"])
		for pi in range(planes_h.size()):
			if String(planes_h[pi].get("id", "")) == want_pid:
				chosen_idx = pi
				break
	elif target.has("plane_index"):
		var iv: Variant = target["plane_index"]
		if not (iv is int or iv is float) or float(iv) != floorf(float(iv)):
			return {"ok": false, "reason": "invalid_plane"}
		var req_i := int(iv)
		if req_i < 0:
			req_i = planes_h.size() + req_i
		chosen_idx = req_i
	if chosen_idx < 0 or chosen_idx >= planes_h.size():
		return {"ok": false, "reason": "invalid_plane"}

	var pl_d: Dictionary = planes_h[chosen_idx]
	var min_lx := float(pl_d.get("min_x", -0.3))
	var max_lx := float(pl_d.get("max_x", 0.3))
	var min_lz := float(pl_d.get("min_z", -0.25))
	var max_lz := float(pl_d.get("max_z", 0.25))
	for key in ["local_x", "local_z", "rot_y_rel"]:
		var nv: Variant = target.get(key, 0.0)
		if not (nv is int or nv is float) or not is_finite(float(nv)):
			return {"ok": false, "reason": "invalid_coordinate"}

	var lx_use := float(target.get("local_x", (min_lx + max_lx) * 0.5))
	var lz_use := float(target.get("local_z", (min_lz + max_lz) * 0.5))
	if lx_use < min_lx - 0.001 or lx_use > max_lx + 0.001 or lz_use < min_lz - 0.001 or lz_use > max_lz + 0.001:
		return {"ok": false, "reason": "outside_surface"}
	var rot_rel := float(target.get("rot_y_rel", 0.0))
	var mirror_rel := bool(target.get("mirror_x", target.get("mirror_rel", false)))
	var link := {
		"host_uid": host_uid,
		"plane_id": String(pl_d.get("id", "tier_0")),
		"local_x": snappedf(lx_use, 0.001),
		"local_z": snappedf(lz_use, 0.001),
		"rot_y_rel": snappedf(rot_rel, 0.1),
		"mirror_rel": mirror_rel,
	}
	if is_surface_spot_occupied(scene_loader, rec_host, link, item_block_id, except_uid):
		return {"ok": false, "reason": "surface_occupied"}
	var pose: Dictionary = ValleySceneLoader.surface_pose(rec_host, link, pl_d)
	return {
		"ok": true,
		"host_rec": rec_host,
		"plane": pl_d,
		"link": link,
		"pose": pose,
	}


func find_available_surface_spot(scene_loader: ValleySceneLoader, item_block_id: String, preferred_host_uid: String = "") -> Dictionary:
	if scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
		return {}
	var hosts: Array[Dictionary] = []
	if not preferred_host_uid.is_empty():
		var pref := scene_loader.find_record_by_uid(preferred_host_uid)
		if not pref.is_empty():
			hosts.append(pref)
	for rec in scene_loader.spawned_records:
		var uid := String((rec.get("data", {}) as Dictionary).get("inst_uid", ""))
		if uid == preferred_host_uid:
			continue
		var planes := scene_loader.get_record_local_surface_planes(rec)
		if not planes.is_empty():
			hosts.append(rec)

	for host_rec in hosts:
		var host_uid := String((host_rec.get("data", {}) as Dictionary).get("inst_uid", ""))
		var planes := scene_loader.get_record_local_surface_planes(host_rec)
		for pl in planes:
			var min_x := float(pl.get("min_x", -0.3))
			var max_x := float(pl.get("max_x", 0.3))
			var min_z := float(pl.get("min_z", -0.25))
			var max_z := float(pl.get("max_z", 0.25))
			var cx := (min_x + max_x) * 0.5
			var cz := (min_z + max_z) * 0.5
			var xs: Array[float] = [cx, cx + 0.35, cx - 0.35, cx + 0.72, cx - 0.72, max_x - 0.32, min_x + 0.32]
			var zs: Array[float] = [cz, cz + 0.16, cz - 0.16]
			for x_cand in xs:
				if x_cand < min_x + 0.15 or x_cand > max_x - 0.15:
					continue
				for z_cand in zs:
					if z_cand < min_z + 0.12 or z_cand > max_z - 0.12:
						continue
					var cand_target := {
						"host_uid": host_uid,
						"plane_id": String(pl.get("id", "tier_0")),
						"local_x": snappedf(x_cand, 0.001),
						"local_z": snappedf(z_cand, 0.001),
						"rot_y_rel": 8.0,
					}
					var check := _resolve_surface_target(scene_loader, item_block_id, cand_target)
					if bool(check.get("ok", false)):
						return cand_target
	return {}


func spawn_item_on_surface(scene_loader: ValleySceneLoader, spec: Dictionary, target: Dictionary) -> Dictionary:
	if scene_loader == null:
		return {"ok": false, "reason": "scene_not_ready"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	var kind := String(spec.get("kind", "book")).strip_edges().to_lower()
	var block_id := String(spec.get("block_id", "prop_book_stack")).strip_edges()
	var variant := String(spec.get("variant", "default")).strip_edges()
	var handheld_prop := String(spec.get("handheld_prop", "book")).strip_edges().to_lower()
	var title := String(spec.get("title", "未命名书籍")).strip_edges()
	var owner_scope := String(spec.get("owner_scope", "private")).strip_edges().to_lower()
	if not (owner_scope in VALID_OWNER_SCOPES):
		owner_scope = "private"
	var owner_id := String(spec.get("owner_id", "")).strip_edges()
	var total_pages := maxi(1, int(spec.get("total_pages", 120)))
	var progress := clampf(float(spec.get("reading_progress", 0.0)), 0.0, 1.0)

	var req_id := String(spec.get("item_id", "")).strip_edges()
	if not req_id.is_empty() and items.has(req_id):
		return {"ok": false, "reason": "duplicate_item_id"}
	var resolved := _resolve_surface_target(scene_loader, block_id, target)
	if not bool(resolved.get("ok", false)):
		return {"ok": false, "reason": String(resolved.get("reason", "invalid_target"))}

	var item_id := allocate_item_id(kind, req_id)
	var link: Dictionary = resolved["link"]
	var pose: Dictionary = resolved["pose"]
	var w_pos: Vector3 = pose["pos"]
	var prop_entry := {
		"id": block_id,
		"inst_uid": item_id,
		"item_id": item_id,
		"pos": [snappedf(w_pos.x, 0.001), snappedf(w_pos.y, 0.001), snappedf(w_pos.z, 0.001)],
		"rot_y": float(pose["rot_y"]),
		"variant": variant,
		"mirror_x": bool(pose["mirror_x"]),
		"surface_binding": link.duplicate(true),
	}
	var inst: Node3D = scene_loader.spawn_block_from_entry(prop_entry, bool(target.get("pop_tween", false)))
	if inst == null or not inst.has_meta("record_ref"):
		return {"ok": false, "reason": "spawn_failed"}
	var spawned_uid := String(((inst.get_meta("record_ref") as Dictionary).get("data", {}) as Dictionary).get("inst_uid", item_id))
	var item_rec := {
		"item_id": item_id,
		"kind": kind,
		"title": title,
		"block_id": block_id,
		"variant": variant,
		"handheld_prop": handheld_prop,
		"owner_scope": owner_scope,
		"owner_id": owner_id,
		"location": {
			"kind": "world_surface",
			"scene_path": scene_loader.current_scene_path,
			"inst_uid": spawned_uid,
			"host_uid": String(link["host_uid"]),
			"plane_id": String(link["plane_id"]),
			"local_x": float(link["local_x"]),
			"local_z": float(link["local_z"]),
			"rot_y_rel": float(link["rot_y_rel"]),
			"mirror_rel": bool(link["mirror_rel"]),
		},
		"state": {
			"reading_progress": snappedf(progress, 0.0001),
			"pages_read": clampi(int(roundf(progress * float(total_pages))), 0, total_pages),
			"total_pages": total_pages,
			"last_reader_id": "",
		},
	}
	items[item_id] = item_rec
	return {
		"ok": true,
		"item": item_rec.duplicate(true),
		"inst_uid": spawned_uid,
		"world_pos": prop_entry["pos"],
	}


func _find_actor(scene_loader: ValleySceneLoader, char_id: String) -> ValleyResidentActor:
	if scene_loader == null:
		return null
	var want := char_id.strip_edges().to_lower()
	for act in scene_loader.resident_actors:
		if is_instance_valid(act) and act.char_id.to_lower() == want:
			return act
	return null


func pickup_item(
	scene_loader: ValleySceneLoader,
	holder_id: String,
	item_id: String,
	to_hand: bool = true,
	slot_idx: int = -1
) -> Dictionary:
	if scene_loader == null:
		return {"ok": false, "reason": "scene_not_ready"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var actor := _find_actor(scene_loader, holder_id)
	if actor == null:
		return {"ok": false, "reason": "resident_not_in_scene"}
	var cid := actor.char_id
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	if String(loc.get("kind", "")) != "world_surface":
		return {"ok": false, "reason": "item_not_on_surface"}
	if String(loc.get("scene_path", "")) != scene_loader.current_scene_path:
		return {"ok": false, "reason": "item_in_other_scene"}

	var rec: Dictionary = scene_loader.find_record_by_item_id(item_id)
	if rec.is_empty():
		rec = scene_loader.find_record_by_uid(String(loc.get("inst_uid", "")))
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		return {"ok": false, "reason": "surface_block_missing"}

	var prev_held := get_held_item_for(cid)
	var target_slot := -1
	if to_hand:
		if not prev_held.is_empty() and String(prev_held["item_id"]) != item_id:
			target_slot = find_free_backpack_slot(cid)
			if target_slot < 0:
				return {"ok": false, "reason": "hands_and_backpack_full"}
	else:
		if slot_idx >= 0:
			if slot_idx >= BACKPACK_CAPACITY:
				return {"ok": false, "reason": "invalid_slot"}
			if not get_backpack_item_at_slot(cid, slot_idx).is_empty():
				return {"ok": false, "reason": "slot_occupied"}
			target_slot = slot_idx
		else:
			target_slot = find_free_backpack_slot(cid)
			if target_slot < 0:
				return {"ok": false, "reason": "backpack_full"}

	if to_hand and not prev_held.is_empty() and String(prev_held["item_id"]) != item_id:
		var prev_id := String(prev_held["item_id"])
		(items[prev_id] as Dictionary)["location"] = {
			"kind": "backpack",
			"holder_id": cid,
			"slot_idx": target_slot,
		}
	scene_loader.remove_block_node(rec["node"] as Node3D)
	if to_hand:
		it["location"] = {"kind": "held", "holder_id": cid}
		actor.equip_held_item(scene_loader.catalog, item_id, String(it.get("handheld_prop", "book")))
	else:
		it["location"] = {
			"kind": "backpack",
			"holder_id": cid,
			"slot_idx": target_slot,
		}
	return {"ok": true, "item": it.duplicate(true)}


func stow_held_item(
	scene_loader: ValleySceneLoader,
	holder_id: String,
	item_id: String = "",
	slot_idx: int = -1
) -> Dictionary:
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	var clean_holder := holder_id.strip_edges()
	if clean_holder.is_empty():
		return {"ok": false, "reason": "invalid_resident"}
	var held := get_held_item_for(clean_holder)
	if held.is_empty():
		return {"ok": false, "reason": "nothing_held"}
	var target_id := String(held["item_id"])
	if not item_id.is_empty() and item_id != target_id:
		return {"ok": false, "reason": "item_not_held"}
	var cid := String((held.get("location", {}) as Dictionary).get("holder_id", clean_holder))
	var it: Dictionary = items[target_id]
	var dst_slot := -1
	if slot_idx >= 0:
		if slot_idx >= BACKPACK_CAPACITY:
			return {"ok": false, "reason": "invalid_slot"}
		if not get_backpack_item_at_slot(cid, slot_idx).is_empty():
			return {"ok": false, "reason": "slot_occupied"}
		dst_slot = slot_idx
	else:
		dst_slot = find_free_backpack_slot(cid)
		if dst_slot < 0:
			return {"ok": false, "reason": "backpack_full"}
	it["location"] = {
		"kind": "backpack",
		"holder_id": cid,
		"slot_idx": dst_slot,
	}
	var actor := _find_actor(scene_loader, cid)
	if actor != null and actor.held_item_id == target_id:
		actor.unequip_handheld_prop()
	return {"ok": true, "item": it.duplicate(true), "slot_idx": dst_slot}


func take_from_backpack(scene_loader: ValleySceneLoader, holder_id: String, item_id: String) -> Dictionary:
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var want := holder_id.strip_edges().to_lower()
	if String(loc.get("kind", "")) != "backpack" or String(loc.get("holder_id", "")).to_lower() != want:
		return {"ok": false, "reason": "item_not_in_backpack"}
	var cid := String(loc["holder_id"])
	var orig_slot := int(loc.get("slot_idx", 0))
	var prev_held := get_held_item_for(cid)
	if not prev_held.is_empty():
		var prev_id := String(prev_held["item_id"])
		(items[prev_id] as Dictionary)["location"] = {
			"kind": "backpack",
			"holder_id": cid,
			"slot_idx": orig_slot,
		}
	it["location"] = {"kind": "held", "holder_id": cid}
	var actor := _find_actor(scene_loader, cid)
	if actor != null:
		actor.equip_held_item(scene_loader.catalog, item_id, String(it.get("handheld_prop", "book")))
	return {"ok": true, "item": it.duplicate(true)}


func place_item_on_surface(scene_loader: ValleySceneLoader, holder_id: String, item_id: String, target: Dictionary) -> Dictionary:
	if scene_loader == null:
		return {"ok": false, "reason": "scene_not_ready"}
	if scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var lkind := String(loc.get("kind", ""))
	var want := holder_id.strip_edges().to_lower()
	if not (lkind in ["held", "backpack"]) or String(loc.get("holder_id", "")).to_lower() != want:
		return {"ok": false, "reason": "item_not_possessed"}
	var cid := String(loc["holder_id"])
	var actor := _find_actor(scene_loader, cid)
	if actor == null:
		return {"ok": false, "reason": "resident_not_in_scene"}

	var block_id := String(it.get("block_id", "prop_book_stack"))
	var resolved := _resolve_surface_target(scene_loader, block_id, target)
	if not bool(resolved.get("ok", false)):
		# Reject cleanly without changing held/backpack state or spawning anything.
		return {"ok": false, "reason": String(resolved.get("reason", "invalid_target"))}

	var link: Dictionary = resolved["link"]
	var pose: Dictionary = resolved["pose"]
	var w_pos: Vector3 = pose["pos"]
	var prop_entry := {
		"id": block_id,
		"inst_uid": item_id,
		"item_id": item_id,
		"pos": [snappedf(w_pos.x, 0.001), snappedf(w_pos.y, 0.001), snappedf(w_pos.z, 0.001)],
		"rot_y": float(pose["rot_y"]),
		"variant": String(it.get("variant", "default")),
		"mirror_x": bool(pose["mirror_x"]),
		"surface_binding": link.duplicate(true),
	}
	var inst: Node3D = scene_loader.spawn_block_from_entry(prop_entry, bool(target.get("pop_tween", false)))
	if inst == null or not inst.has_meta("record_ref"):
		return {"ok": false, "reason": "spawn_failed"}
	var spawned_uid := String(((inst.get_meta("record_ref") as Dictionary).get("data", {}) as Dictionary).get("inst_uid", item_id))
	var was_held := (lkind == "held")
	it["location"] = {
		"kind": "world_surface",
		"scene_path": scene_loader.current_scene_path,
		"inst_uid": spawned_uid,
		"host_uid": String(link["host_uid"]),
		"plane_id": String(link["plane_id"]),
		"local_x": float(link["local_x"]),
		"local_z": float(link["local_z"]),
		"rot_y_rel": float(link["rot_y_rel"]),
		"mirror_rel": bool(link["mirror_rel"]),
	}
	if was_held and actor.held_item_id == item_id:
		actor.unequip_handheld_prop()
	return {
		"ok": true,
		"item": it.duplicate(true),
		"inst_uid": spawned_uid,
		"world_pos": prop_entry["pos"],
	}


func set_reading_progress(item_id: String, progress: float, reader_id: String = "") -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	if not is_finite(progress):
		return {"ok": false, "reason": "invalid_progress"}
	var it: Dictionary = items[item_id]
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var total_pages := maxi(1, int(st.get("total_pages", 120)))
	var clamped := clampf(progress, 0.0, 1.0)
	st["reading_progress"] = snappedf(clamped, 0.0001)
	st["pages_read"] = clampi(int(roundf(clamped * float(total_pages))), 0, total_pages)
	st["total_pages"] = total_pages
	if not reader_id.strip_edges().is_empty():
		st["last_reader_id"] = reader_id.strip_edges()
	it["state"] = st
	return {"ok": true, "item": it.duplicate(true)}


func advance_reading_progress(item_id: String, delta_progress: float, reader_id: String = "") -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var st: Dictionary = (items[item_id] as Dictionary).get("state", {})
	var cur := float(st.get("reading_progress", 0.0))
	return set_reading_progress(item_id, cur + delta_progress, reader_id)


func sync_from_live_scene(scene_loader: ValleySceneLoader) -> void:
	if scene_loader == null or scene_loader.current_scene_path.is_empty() or scene_loader.current_scene_path.begins_with("guest://"):
		return
	var sc_path := scene_loader.current_scene_path
	for rec in scene_loader.spawned_records:
		var d: Dictionary = rec.get("data", {})
		var iid := String(d.get("item_id", "")).strip_edges()
		if iid.is_empty() or not items.has(iid):
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) != "world_surface" or String(loc.get("scene_path", "")) != sc_path:
			continue
		var sb: Dictionary = d.get("surface_binding", {}) if d.get("surface_binding", null) is Dictionary else {}
		if not sb.is_empty():
			loc["inst_uid"] = String(d.get("inst_uid", iid))
			loc["host_uid"] = String(sb.get("host_uid", loc.get("host_uid", "")))
			loc["plane_id"] = String(sb.get("plane_id", loc.get("plane_id", "tier_0")))
			loc["local_x"] = snappedf(float(sb.get("local_x", loc.get("local_x", 0.0))), 0.001)
			loc["local_z"] = snappedf(float(sb.get("local_z", loc.get("local_z", 0.0))), 0.001)
			loc["rot_y_rel"] = snappedf(float(sb.get("rot_y_rel", loc.get("rot_y_rel", 0.0))), 0.1)
			loc["mirror_rel"] = bool(sb.get("mirror_rel", loc.get("mirror_rel", false)))


func reconcile_scene_dict(scene_dict: Dictionary, scene_path: String, catalog: ValleyCatalog = null) -> void:
	if items.is_empty() or scene_path.is_empty() or scene_path.begins_with("guest://"):
		return
	var blocks: Array = scene_dict.get("blocks", []) if scene_dict.get("blocks", null) is Array else []
	var seen_ids: Dictionary = {}
	for i in range(blocks.size() - 1, -1, -1):
		var bv: Variant = blocks[i]
		if not (bv is Dictionary):
			continue
		var bd: Dictionary = bv
		var iid := String(bd.get("item_id", "")).strip_edges()
		if iid.is_empty() or not items.has(iid):
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		var belongs_here := (
			String(loc.get("kind", "")) == "world_surface"
			and String(loc.get("scene_path", "")) == scene_path
		)
		if not belongs_here or seen_ids.has(iid):
			blocks.remove_at(i)
		else:
			seen_ids[iid] = true

	# Ensure every item located on a surface in this scene has a block entry.
	for iid in items.keys():
		if seen_ids.has(iid):
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) != "world_surface" or String(loc.get("scene_path", "")) != scene_path:
			continue
		var host_uid := String(loc.get("host_uid", ""))
		var host_blk: Dictionary = {}
		for bv2 in blocks:
			if bv2 is Dictionary and String((bv2 as Dictionary).get("inst_uid", "")) == host_uid:
				host_blk = bv2
				break
		if host_blk.is_empty():
			continue
		var pose := _compute_host_surface_pose_dict(host_blk, loc, catalog)
		var w_pos: Vector3 = pose["pos"]
		blocks.append({
			"id": String(it.get("block_id", "prop_book_stack")),
			"inst_uid": String(loc.get("inst_uid", iid)),
			"item_id": iid,
			"pos": [snappedf(w_pos.x, 0.001), snappedf(w_pos.y, 0.001), snappedf(w_pos.z, 0.001)],
			"rot_y": float(pose["rot_y"]),
			"variant": String(it.get("variant", "default")),
			"mirror_x": bool(pose["mirror_x"]),
			"surface_binding": {
				"host_uid": host_uid,
				"plane_id": String(loc.get("plane_id", "tier_0")),
				"local_x": float(loc.get("local_x", 0.0)),
				"local_z": float(loc.get("local_z", 0.0)),
				"rot_y_rel": float(loc.get("rot_y_rel", 0.0)),
				"mirror_rel": bool(loc.get("mirror_rel", false)),
			},
		})
	scene_dict["blocks"] = blocks


static func _compute_host_surface_pose_dict(host_blk: Dictionary, loc: Dictionary, catalog: ValleyCatalog) -> Dictionary:
	var hp_a: Array = host_blk.get("pos", [0.0, 0.0, 0.0])
	var h_pos := Vector3(float(hp_a[0]), float(hp_a[1]), float(hp_a[2]))
	var h_rot := float(host_blk.get("rot_y", 0.0))
	var h_mir := bool(host_blk.get("mirror_x", false))
	var plane_y := 1.0
	var bid := String(host_blk.get("id", ""))
	if catalog != null and catalog.has_block(bid):
		var meta: Dictionary = catalog.get_block(bid)
		var want_pid := String(loc.get("plane_id", "tier_0"))
		var sps: Variant = meta.get("surface_planes", [])
		if sps is Array:
			for sp_v in sps:
				if sp_v is Dictionary and String((sp_v as Dictionary).get("id", "")) == want_pid:
					plane_y = float((sp_v as Dictionary).get("y", plane_y))
					break
	var xform := Transform3D(Basis(Vector3.UP, deg_to_rad(h_rot)) * Basis.from_scale(Vector3(-1.0 if h_mir else 1.0, 1.0, 1.0)), h_pos)
	var w_pos := xform * Vector3(float(loc.get("local_x", 0.0)), plane_y, float(loc.get("local_z", 0.0)))
	var w_rot := fposmod(h_rot + (-1.0 if h_mir else 1.0) * float(loc.get("rot_y_rel", 0.0)), 360.0)
	return {"pos": w_pos, "rot_y": w_rot, "mirror_x": h_mir != bool(loc.get("mirror_rel", false))}


func reconcile_live_surface_items(scene_loader: ValleySceneLoader) -> void:
	if scene_loader == null or scene_loader.current_scene_path.is_empty() or scene_loader.current_scene_path.begins_with("guest://"):
		return
	var sc_path := scene_loader.current_scene_path
	var present_ids: Dictionary = {}
	var to_remove: Array[Node3D] = []
	for rec in scene_loader.spawned_records:
		var d: Dictionary = rec.get("data", {})
		var iid := String(d.get("item_id", "")).strip_edges()
		if iid.is_empty():
			continue
		if not items.has(iid):
			if is_instance_valid(rec.get("node", null)):
				to_remove.append(rec["node"] as Node3D)
			continue
		var loc: Dictionary = (items[iid] as Dictionary).get("location", {})
		var belongs_here := (String(loc.get("kind", "")) == "world_surface" and String(loc.get("scene_path", "")) == sc_path)
		if not belongs_here or present_ids.has(iid):
			if is_instance_valid(rec.get("node", null)):
				to_remove.append(rec["node"] as Node3D)
		else:
			present_ids[iid] = true
	for n in to_remove:
		if is_instance_valid(n):
			scene_loader.remove_block_node(n)

	for iid in items.keys():
		if present_ids.has(iid):
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) != "world_surface" or String(loc.get("scene_path", "")) != sc_path:
			continue
		var host_uid := String(loc.get("host_uid", ""))
		var host_rec: Dictionary = scene_loader.find_record_by_uid(host_uid)
		if host_rec.is_empty():
			continue
		var planes: Array[Dictionary] = scene_loader.get_record_local_surface_planes(host_rec)
		var want_pid := String(loc.get("plane_id", "tier_0"))
		var pl_d: Dictionary = {}
		for pv in planes:
			if String(pv.get("id", "")) == want_pid:
				pl_d = pv
				break
		if pl_d.is_empty() and not planes.is_empty():
			pl_d = planes[0]
		if pl_d.is_empty():
			continue
		var link := {
			"host_uid": host_uid,
			"plane_id": String(pl_d.get("id", want_pid)),
			"local_x": float(loc.get("local_x", 0.0)),
			"local_z": float(loc.get("local_z", 0.0)),
			"rot_y_rel": float(loc.get("rot_y_rel", 0.0)),
			"mirror_rel": bool(loc.get("mirror_rel", false)),
		}
		var pose: Dictionary = ValleySceneLoader.surface_pose(host_rec, link, pl_d)
		var w_pos: Vector3 = pose["pos"]
		scene_loader.spawn_block_from_entry({
			"id": String(it.get("block_id", "prop_book_stack")),
			"inst_uid": String(loc.get("inst_uid", iid)),
			"item_id": iid,
			"pos": [snappedf(w_pos.x, 0.001), snappedf(w_pos.y, 0.001), snappedf(w_pos.z, 0.001)],
			"rot_y": float(pose["rot_y"]),
			"variant": String(it.get("variant", "default")),
			"mirror_x": bool(pose["mirror_x"]),
			"surface_binding": link,
		}, false)


func reconcile_live_actors(scene_loader: ValleySceneLoader) -> void:
	if scene_loader == null or scene_loader.current_scene_path.begins_with("guest://"):
		return
	for act in scene_loader.resident_actors:
		if not is_instance_valid(act):
			continue
		var held := get_held_item_for(act.char_id)
		if not held.is_empty():
			var hid := String(held["item_id"])
			var hprop := String(held.get("handheld_prop", "book"))
			if act.held_item_id != hid or act.equipped_prop_id != hprop:
				act.equip_held_item(scene_loader.catalog, hid, hprop)
		elif not act.held_item_id.is_empty():
			act.unequip_handheld_prop()
