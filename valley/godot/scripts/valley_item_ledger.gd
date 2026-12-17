extends RefCounted
## Mai Valley · 独立物品账本（面向 preload 使用，不依赖全局 class_name 缓存）
## 单一真源：稳定 item_id、归属、唯一位置与选择性模拟进度。
## 每件物品在任意时刻只能处于单一合法位置（world_surface / world_ground / placed / held / backpack / container / storage / listed），杜绝多处并存或重启复制。

const BACKPACK_COLS: int = 5
const BACKPACK_ROWS: int = 4
const BACKPACK_CAPACITY: int = BACKPACK_COLS * BACKPACK_ROWS
const MAX_CONTAINER_DEPTH: int = 3
const DEFAULT_CONTAINER_CAPACITY: int = 6
const DEFAULT_TRAY_CAPACITY: int = 4
const VALID_LOCATION_KINDS: PackedStringArray = [
	"world_surface",
	"world_ground",
	"placed",
	"held",
	"backpack",
	"container",
	"storage",
	"listed",
]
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


func serialize_items() -> Dictionary:
	return export_items()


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


static func _item_container_capacity(it: Dictionary) -> int:
	if it.has("container_capacity"):
		return maxi(1, int(it.get("container_capacity", DEFAULT_CONTAINER_CAPACITY)))
	if it.has("tray_capacity"):
		return maxi(1, int(it.get("tray_capacity", DEFAULT_TRAY_CAPACITY)))
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary:
		var st: Dictionary = st_v
		if st.has("container_capacity"):
			return maxi(1, int(st.get("container_capacity", DEFAULT_CONTAINER_CAPACITY)))
		if st.has("tray_capacity"):
			return maxi(1, int(st.get("tray_capacity", DEFAULT_TRAY_CAPACITY)))
	if _is_tray_item(it):
		return DEFAULT_TRAY_CAPACITY
	return DEFAULT_CONTAINER_CAPACITY


static func _is_tray_item(it: Dictionary) -> bool:
	if bool(it.get("is_tray", false)):
		return true
	if String(it.get("kind", "")).strip_edges().to_lower() == "tray":
		return true
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary and bool((st_v as Dictionary).get("is_tray", false)):
		return true
	return false


static func _is_container_item(it: Dictionary) -> bool:
	if bool(it.get("is_container", false)) or _is_tray_item(it):
		return true
	var k := String(it.get("kind", "")).strip_edges().to_lower()
	if k in ["container", "basket", "creel", "chest", "trunk", "tray", "box"]:
		return true
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary:
		var st: Dictionary = st_v
		if bool(st.get("is_container", false)) or st.has("container_capacity") or st.has("tray_capacity"):
			return true
	return false


static func _is_valid_vec3_array(raw: Variant) -> bool:
	if not (raw is Array):
		return false
	var arr: Array = raw
	if arr.size() != 3:
		return false
	for v in arr:
		if not (v is int or v is float) or not is_finite(float(v)):
			return false
	return true


static func _compute_enclosing_depth_in_dict(d: Dictionary, item_id: String) -> Dictionary:
	var visited: Dictionary = {item_id: true}
	var cur_id := item_id
	var depth: int = 0
	while true:
		if not d.has(cur_id):
			return {"ok": false, "reason": "missing_container", "depth": depth}
		var cur_it: Dictionary = d[cur_id]
		var loc_v: Variant = cur_it.get("location", null)
		if not (loc_v is Dictionary):
			return {"ok": false, "reason": "invalid_item_location", "depth": depth}
		var loc: Dictionary = loc_v
		var lkind := String(loc.get("kind", ""))
		if lkind == "container":
			var parent_id := String(loc.get("container_id", "")).strip_edges()
			if parent_id.is_empty() or not d.has(parent_id):
				return {"ok": false, "reason": "missing_container", "depth": depth}
			if visited.has(parent_id):
				return {"ok": false, "reason": "container_cycle", "depth": depth}
			visited[parent_id] = true
			depth += 1
			cur_id = parent_id
			continue
		if lkind == "backpack" or lkind == "storage":
			depth += 1
		break
	return {"ok": true, "reason": "", "depth": depth}


static func validate_items_dict(raw_items: Variant) -> Dictionary:
	if not (raw_items is Dictionary):
		return {"ok": false, "reason": "invalid_items"}
	var d: Dictionary = raw_items
	var held_by_holder: Dictionary = {}
	var bag_slots: Dictionary = {}
	var scene_uids: Dictionary = {}
	var container_counts: Dictionary = {}
	var container_slots: Dictionary = {}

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

		if it.has("loan"):
			var loan_v: Variant = it["loan"]
			if not (loan_v is Dictionary):
				return {"ok": false, "reason": "invalid_loan"}
			var loan_d: Dictionary = loan_v
			if not loan_d.is_empty():
				if String(loan_d.get("lender_id", "")).strip_edges().is_empty() or String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
					return {"ok": false, "reason": "invalid_loan"}
		if it.has("origin") and not (it["origin"] is Dictionary):
			return {"ok": false, "reason": "invalid_origin"}
		if it.has("provenance"):
			var prov_v: Variant = it["provenance"]
			if not (prov_v is Array):
				return {"ok": false, "reason": "invalid_provenance"}
			for pv in (prov_v as Array):
				if not (pv is Dictionary):
					return {"ok": false, "reason": "invalid_provenance"}
		if it.has("reorderable") and not (it["reorderable"] is bool):
			return {"ok": false, "reason": "invalid_reorderable"}
		if it.has("revision"):
			var rev_v: Variant = it["revision"]
			if not (rev_v is int or rev_v is float):
				return {"ok": false, "reason": "invalid_revision"}
			var rev_f := float(rev_v)
			if not is_finite(rev_f) or floorf(rev_f) != rev_f or int(rev_f) < 0:
				return {"ok": false, "reason": "invalid_revision"}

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
				if scene_uids.has(skey):
					return {"ok": false, "reason": "duplicate_surface_item"}
				scene_uids[skey] = item_id
			"world_ground":
				var gsp := String(loc.get("scene_path", "")).strip_edges()
				var guid := String(loc.get("inst_uid", item_id)).strip_edges()
				if gsp.is_empty() or guid.is_empty():
					return {"ok": false, "reason": "invalid_ground_location"}
				if not _is_valid_vec3_array(loc.get("pos", null)):
					return {"ok": false, "reason": "invalid_ground_location"}
				var grot: Variant = loc.get("rot_y", 0.0)
				if not (grot is int or grot is float) or not is_finite(float(grot)):
					return {"ok": false, "reason": "invalid_ground_location"}
				var gkey := gsp + "::" + guid
				if scene_uids.has(gkey):
					return {"ok": false, "reason": "duplicate_scene_item"}
				scene_uids[gkey] = item_id
			"placed":
				var psp := String(loc.get("scene_path", "")).strip_edges()
				var puid := String(loc.get("inst_uid", "")).strip_edges()
				if psp.is_empty() or puid.is_empty():
					return {"ok": false, "reason": "invalid_placed_location"}
				if not _is_valid_vec3_array(loc.get("pos", null)):
					return {"ok": false, "reason": "invalid_placed_location"}
				var prot: Variant = loc.get("rot_y", 0.0)
				if not (prot is int or prot is float) or not is_finite(float(prot)):
					return {"ok": false, "reason": "invalid_placed_location"}
				var pkey := psp + "::" + puid
				if scene_uids.has(pkey):
					return {"ok": false, "reason": "duplicate_placed_item"}
				scene_uids[pkey] = item_id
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
			"container":
				var cid := String(loc.get("container_id", "")).strip_edges()
				if cid.is_empty() or cid == item_id:
					return {"ok": false, "reason": "container_cycle" if cid == item_id else "invalid_container_location"}
				if not d.has(cid):
					return {"ok": false, "reason": "missing_container"}
				container_counts[cid] = int(container_counts.get(cid, 0)) + 1
				if loc.has("slot_idx"):
					var cs_v: Variant = loc.get("slot_idx", 0)
					if not (cs_v is int or cs_v is float) or not is_finite(float(cs_v)) or floorf(float(cs_v)) != float(cs_v) or int(cs_v) < 0:
						return {"ok": false, "reason": "invalid_container_slot"}
					var cs_key := "%s::%d" % [cid, int(cs_v)]
					if container_slots.has(cs_key):
						return {"ok": false, "reason": "duplicate_container_slot"}
					container_slots[cs_key] = item_id
			"storage":
				var sid := String(loc.get("owner_id", it.get("owner_id", ""))).strip_edges()
				if sid.is_empty():
					return {"ok": false, "reason": "invalid_storage_location"}
			"listed":
				var stall_u := String(loc.get("stall_uid", "")).strip_edges()
				var seller := String(loc.get("seller_id", "")).strip_edges()
				var price_v: Variant = loc.get("price", 0)
				if stall_u.is_empty() or seller.is_empty():
					return {"ok": false, "reason": "invalid_listed_location"}
				if not (price_v is int or price_v is float):
					return {"ok": false, "reason": "invalid_listed_price"}
				var price_f := float(price_v)
				if not is_finite(price_f) or floorf(price_f) != price_f or int(price_f) <= 0:
					return {"ok": false, "reason": "invalid_listed_price"}

		var st_v: Variant = it.get("state", {})
		if not (st_v is Dictionary):
			return {"ok": false, "reason": "invalid_item_state"}
		var st: Dictionary = st_v
		if st.has("reading_progress"):
			var rp: Variant = st["reading_progress"]
			if not (rp is float or rp is int) or not is_finite(float(rp)) or float(rp) < 0.0 or float(rp) > 1.0:
				return {"ok": false, "reason": "invalid_reading_progress"}

	# Validate container capacity, cycles, and nesting depth <= MAX_CONTAINER_DEPTH
	for c_id_v in container_counts.keys():
		var c_id := String(c_id_v)
		var parent_it: Dictionary = d[c_id]
		var cap := _item_container_capacity(parent_it)
		if int(container_counts[c_id]) > cap:
			return {"ok": false, "reason": "container_over_capacity"}

	for key2 in d.keys():
		var iid2 := String(key2)
		var loc2: Dictionary = (d[iid2] as Dictionary).get("location", {})
		if String(loc2.get("kind", "")) == "container":
			var depth_res := _compute_enclosing_depth_in_dict(d, iid2)
			if not bool(depth_res.get("ok", false)):
				return {"ok": false, "reason": String(depth_res.get("reason", "container_cycle"))}
			if int(depth_res.get("depth", 0)) > MAX_CONTAINER_DEPTH:
				return {"ok": false, "reason": "container_depth_exceeded"}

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


func get_storage_items_for(owner_id: String) -> Array[Dictionary]:
	var want := owner_id.strip_edges().to_lower()
	if want.is_empty():
		return []
	var out: Array[Dictionary] = []
	var sorted_ids: Array = items.keys()
	sorted_ids.sort()
	for iid in sorted_ids:
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) != "storage":
			continue
		var loc_owner := String(loc.get("owner_id", it.get("owner_id", ""))).strip_edges().to_lower()
		if loc_owner == want:
			out.append(it.duplicate(true))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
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
	return out


static func _canonical_json(value: Variant) -> String:
	match typeof(value):
		TYPE_DICTIONARY:
			var d: Dictionary = value
			var keys: Array = d.keys()
			keys.sort()
			var parts: PackedStringArray = []
			for k in keys:
				parts.append(JSON.stringify(String(k)) + ":" + _canonical_json(d[k]))
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			var arr: Array = value
			var parts_a: PackedStringArray = []
			for elem in arr:
				parts_a.append(_canonical_json(elem))
			return "[" + ",".join(parts_a) + "]"
		_:
			return JSON.stringify(value)


static func get_grouped_view(items_list: Array) -> Array[Dictionary]:
	var groups_by_key: Dictionary = {}
	var ordered_keys: Array[String] = []
	for raw_it in items_list:
		if not (raw_it is Dictionary):
			continue
		var it: Dictionary = raw_it
		var iid := String(it.get("item_id", ""))
		var def_id := String(it.get("definition_id", ""))
		var block_id := String(it.get("block_id", ""))
		var variant := String(it.get("variant", "default"))
		var kind := String(it.get("kind", ""))
		var title := String(it.get("title", ""))
		var owner_scope := String(it.get("owner_scope", "private")).strip_edges().to_lower()
		var owner_id := String(it.get("owner_id", "")).strip_edges().to_lower()
		var creator_id := String(it.get("creator_id", "")).strip_edges().to_lower()
		var blueprint_id := String(it.get("blueprint_id", "")).strip_edges()
		var loan_v: Variant = it.get("loan", {})
		var loan_d: Dictionary = loan_v if loan_v is Dictionary else {}
		var is_loaned := not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty()
		var loan_sig := "%s->%s" % [
			String(loan_d.get("lender_id", "")).strip_edges().to_lower(),
			String(loan_d.get("borrower_id", "")).strip_edges().to_lower(),
		] if is_loaned else ""
		var origin_v: Variant = it.get("origin", {})
		var origin_d: Dictionary = origin_v if origin_v is Dictionary else {}
		var origin_sig := ""
		if not origin_d.is_empty():
			var okind := String(origin_d.get("kind", "")).strip_edges().to_lower()
			if not (okind in ["", "shop", "reorder"]):
				origin_sig = _canonical_json(origin_d)
			elif not String(origin_d.get("message", "")).strip_edges().is_empty():
				origin_sig = _canonical_json(origin_d)
		var state_v: Variant = it.get("state", {})
		var state_sig := _canonical_json(state_v if state_v is Dictionary else {})
		var gkey := _canonical_json({
			"definition_id": def_id,
			"block_id": block_id,
			"variant": variant,
			"kind": kind,
			"title": title,
			"owner_scope": owner_scope,
			"owner_id": owner_id,
			"creator_id": creator_id,
			"blueprint_id": blueprint_id,
			"loan": loan_sig,
			"origin": origin_sig,
			"state": state_sig,
		})
		if not groups_by_key.has(gkey):
			ordered_keys.append(gkey)
			var ids: Array[String] = []
			if not iid.is_empty():
				ids.append(iid)
			groups_by_key[gkey] = {
				"group_key": gkey,
				"representative": it.duplicate(true),
				"item_ids": ids,
				"count": 1,
				"is_loaned": is_loaned,
				"owner_id": String(it.get("owner_id", "")),
				"owner_scope": owner_scope,
			}
		else:
			var grp: Dictionary = groups_by_key[gkey]
			var ids_existing: Array[String] = grp["item_ids"]
			if not iid.is_empty():
				ids_existing.append(iid)
			grp["count"] = int(grp["count"]) + 1
	var out: Array[Dictionary] = []
	for k in ordered_keys:
		out.append(groups_by_key[k] as Dictionary)
	return out


static func _bump_revision(it: Dictionary) -> void:
	it["revision"] = int(it.get("revision", 1)) + 1


func create_item(spec: Dictionary) -> Dictionary:
	var kind := String(spec.get("kind", "item")).strip_edges().to_lower()
	if kind.is_empty():
		return {"ok": false, "reason": "invalid_item_kind"}
	var block_id := String(spec.get("block_id", "prop_book_stack")).strip_edges()
	if block_id.is_empty():
		return {"ok": false, "reason": "invalid_item_block"}
	var req_id := String(spec.get("item_id", "")).strip_edges()
	if not req_id.is_empty() and items.has(req_id):
		return {"ok": false, "reason": "duplicate_item_id"}
	var owner_scope := String(spec.get("owner_scope", "private")).strip_edges().to_lower()
	if not (owner_scope in VALID_OWNER_SCOPES):
		owner_scope = "private"
	var loc_v: Variant = spec.get("location", null)
	if not (loc_v is Dictionary):
		return {"ok": false, "reason": "invalid_item_location"}
	var item_id := allocate_item_id(kind, req_id)
	var rec: Dictionary = {
		"item_id": item_id,
		"kind": kind,
		"title": String(spec.get("title", "未命名物品")).strip_edges(),
		"block_id": block_id,
		"variant": String(spec.get("variant", "default")).strip_edges(),
		"handheld_prop": String(spec.get("handheld_prop", "")).strip_edges().to_lower(),
		"owner_scope": owner_scope,
		"owner_id": String(spec.get("owner_id", "")).strip_edges(),
		"location": (loc_v as Dictionary).duplicate(true),
		"state": (spec.get("state", {}) as Dictionary).duplicate(true) if spec.get("state", null) is Dictionary else {},
	}
	if spec.has("definition_id"):
		rec["definition_id"] = String(spec.get("definition_id", "")).strip_edges()
	if spec.has("loan") and spec["loan"] is Dictionary:
		rec["loan"] = (spec["loan"] as Dictionary).duplicate(true)
	if spec.has("origin") and spec["origin"] is Dictionary:
		rec["origin"] = (spec["origin"] as Dictionary).duplicate(true)
	if spec.has("provenance") and spec["provenance"] is Array:
		rec["provenance"] = (spec["provenance"] as Array).duplicate(true)
	if spec.has("creator_id"):
		rec["creator_id"] = String(spec.get("creator_id", "")).strip_edges()
	if spec.has("blueprint_id"):
		rec["blueprint_id"] = String(spec.get("blueprint_id", "")).strip_edges()
	if spec.has("reorderable"):
		rec["reorderable"] = bool(spec.get("reorderable", false))
	rec["revision"] = maxi(1, int(spec.get("revision", 1)))
	if spec.has("is_container"):
		rec["is_container"] = bool(spec["is_container"])
	if spec.has("container_capacity"):
		rec["container_capacity"] = maxi(1, int(spec["container_capacity"]))
	if spec.has("is_tray"):
		rec["is_tray"] = bool(spec["is_tray"])
	if spec.has("tray_capacity"):
		rec["tray_capacity"] = maxi(1, int(spec["tray_capacity"]))

	var trial := items.duplicate(true)
	trial[item_id] = rec
	var chk := validate_items_dict(trial)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "reason": String(chk.get("reason", "invalid_item"))}
	items[item_id] = rec
	return {"ok": true, "item": rec.duplicate(true), "item_id": item_id}


func consume_item(item_id: String, actor_id: String = "") -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var lkind := String(loc.get("kind", ""))
	if lkind == "listed":
		return {"ok": false, "reason": "item_listed"}
	var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
	if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
		return {"ok": false, "reason": "item_loaned"}
	if not get_container_children(item_id).is_empty():
		return {"ok": false, "reason": "container_not_empty"}
	if not get_surface_carried_items(item_id).is_empty():
		return {"ok": false, "reason": "surface_not_empty"}

	var actor_l := actor_id.strip_edges().to_lower()
	if not actor_l.is_empty():
		var root_h := get_root_holder_id(item_id).strip_edges().to_lower()
		if not root_h.is_empty() and root_h != actor_l:
			return {"ok": false, "reason": "not_possessed"}
		var owner_l := String(it.get("owner_id", "")).strip_edges().to_lower()
		var scope := String(it.get("owner_scope", "private")).strip_edges().to_lower()
		var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
		var is_hosp := bool(st.get("hospitality", false)) or bool(st.get("shared_for_guests", false)) or bool(it.get("hospitality", false))
		var consented := false
		var ca_v: Variant = st.get("consented_actors", null)
		if ca_v is Array:
			for ca in (ca_v as Array):
				if String(ca).strip_edges().to_lower() == actor_l:
					consented = true
					break
		if scope == "private" and not owner_l.is_empty() and owner_l != actor_l and not is_hosp and not consented:
			return {"ok": false, "reason": "not_owner"}

	var removed := it.duplicate(true)
	items.erase(item_id)
	return {"ok": true, "item_id": item_id, "item": removed, "reason": ""}


func update_item_state(item_id: String, patch: Dictionary, actor_id: String = "") -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var lkind := String(loc.get("kind", ""))
	var actor_l := actor_id.strip_edges().to_lower()
	if not actor_l.is_empty():
		if lkind == "listed":
			var seller_l := String(loc.get("seller_id", "")).strip_edges().to_lower()
			if seller_l != actor_l:
				return {"ok": false, "reason": "item_listed"}
		var root_h := get_root_holder_id(item_id).strip_edges().to_lower()
		if not root_h.is_empty() and root_h != actor_l:
			return {"ok": false, "reason": "not_possessed"}
		var owner_l := String(it.get("owner_id", "")).strip_edges().to_lower()
		var scope := String(it.get("owner_scope", "private")).strip_edges().to_lower()
		var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
		var borrower_l := String(loan_d.get("borrower_id", "")).strip_edges().to_lower()
		var cur_st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
		var consented := false
		var ca_v: Variant = cur_st.get("consented_actors", null)
		if ca_v is Array:
			for ca in (ca_v as Array):
				if String(ca).strip_edges().to_lower() == actor_l:
					consented = true
					break
		if scope == "private" and not owner_l.is_empty() and owner_l != actor_l and borrower_l != actor_l and not consented:
			return {"ok": false, "reason": "not_owner"}

	var next_st: Dictionary = (it.get("state", {}) as Dictionary).duplicate(true) if it.get("state", null) is Dictionary else {}
	for pk in patch.keys():
		next_st[String(pk)] = patch[pk]
	var trial := items.duplicate(true)
	(trial[item_id] as Dictionary)["state"] = next_st
	var chk := validate_items_dict(trial)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "reason": String(chk.get("reason", "invalid_item_state"))}
	it["state"] = next_st
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true), "reason": ""}


func move_item_location(item_id: String, dest_location: Dictionary, actor_id: String = "") -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	if dest_location.is_empty():
		return {"ok": false, "reason": "invalid_location"}
	var it: Dictionary = items[item_id]
	var actor_l := actor_id.strip_edges().to_lower()
	if not actor_l.is_empty():
		var cur_loc: Dictionary = it.get("location", {}) as Dictionary if it.get("location", null) is Dictionary else {}
		if String(cur_loc.get("kind", "")) == "listed":
			return {"ok": false, "reason": "item_listed"}
		var loan_d: Dictionary = it.get("loan", {}) as Dictionary if it.get("loan", null) is Dictionary else {}
		if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
			return {"ok": false, "reason": "cannot_give_loaned_item"}
		var root_h := get_root_holder_id(item_id).strip_edges().to_lower()
		var owner_l := String(it.get("owner_id", "")).strip_edges().to_lower()
		if owner_l.is_empty():
			return {"ok": false, "reason": "unowned_item"}
		if owner_l != actor_l:
			return {"ok": false, "reason": "not_owner"}
		if root_h != actor_l:
			return {"ok": false, "reason": "not_possessed"}
		if not get_surface_carried_items(item_id).is_empty():
			return {"ok": false, "reason": "surface_not_empty"}
		if not get_container_children(item_id).is_empty():
			return {"ok": false, "reason": "container_not_empty"}
	var trial := items.duplicate(true)
	(trial[item_id] as Dictionary)["location"] = dest_location.duplicate(true)
	var chk := validate_items_dict(trial)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "reason": String(chk.get("reason", "invalid_location"))}
	it["location"] = dest_location.duplicate(true)
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true), "reason": ""}


func set_item_owner(item_id: String, new_owner_id: String, new_scope: String = "private") -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var clean_scope := new_scope.strip_edges().to_lower()
	if not (clean_scope in ["private", "household", "public"]):
		clean_scope = "private"
	it["owner_id"] = new_owner_id.strip_edges()
	it["owner_scope"] = clean_scope
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true), "reason": ""}


func get_container_depth(item_id: String) -> int:
	if not items.has(item_id):
		return -1
	var res := _compute_enclosing_depth_in_dict(items, item_id)
	if not bool(res.get("ok", false)):
		return -1
	return int(res.get("depth", 0))


func get_container_children(container_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sorted_ids: Array = items.keys()
	sorted_ids.sort()
	for iid in sorted_ids:
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) == "container" and String(loc.get("container_id", "")) == container_id:
			out.append(it.duplicate(true))
	return out


func get_surface_carried_items(carrier_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not items.has(carrier_id):
		return out
	var carrier_loc: Dictionary = (items[carrier_id] as Dictionary).get("location", {})
	var carrier_uid := String(carrier_loc.get("inst_uid", carrier_id))
	var sorted_ids: Array = items.keys()
	sorted_ids.sort()
	for iid in sorted_ids:
		if iid == carrier_id:
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("kind", "")) == "world_surface":
			var h_uid := String(loc.get("host_uid", ""))
			if h_uid == carrier_id or (not carrier_uid.is_empty() and h_uid == carrier_uid):
				out.append(it.duplicate(true))
	return out


func get_all_descendants(container_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var visited: Dictionary = {container_id: true}
	var queue: Array[String] = [container_id]
	while not queue.is_empty():
		var cur := String(queue.pop_front())
		for child in get_container_children(cur):
			var cid := String(child.get("item_id", ""))
			if not cid.is_empty() and not visited.has(cid):
				visited[cid] = true
				out.append(child)
				queue.append(cid)
		for surf_child in get_surface_carried_items(cur):
			var scid := String(surf_child.get("item_id", ""))
			if not scid.is_empty() and not visited.has(scid):
				visited[scid] = true
				out.append(surf_child)
				queue.append(scid)
	return out


func get_subtree_depth(item_id: String) -> int:
	if not items.has(item_id):
		return 0
	var visited: Dictionary = {item_id: true}
	var max_d := 0
	var queue: Array = [{"id": item_id, "d": 0}]
	while not queue.is_empty():
		var cur: Dictionary = queue.pop_front()
		var cid := String(cur["id"])
		var cd := int(cur["d"])
		max_d = maxi(max_d, cd)
		for child in get_container_children(cid):
			var ch_id := String(child.get("item_id", ""))
			if not ch_id.is_empty() and not visited.has(ch_id):
				visited[ch_id] = true
				queue.append({"id": ch_id, "d": cd + 1})
		for schild in get_surface_carried_items(cid):
			var sch_id := String(schild.get("item_id", ""))
			if not sch_id.is_empty() and not visited.has(sch_id):
				visited[sch_id] = true
				queue.append({"id": sch_id, "d": cd + 1})
	return max_d


func get_root_holder_id(item_id: String) -> String:
	var visited: Dictionary = {}
	var cur := item_id
	while items.has(cur) and not visited.has(cur):
		visited[cur] = true
		var it: Dictionary = items[cur]
		var loc: Dictionary = it.get("location", {})
		var lkind := String(loc.get("kind", ""))
		match lkind:
			"held", "backpack":
				return String(loc.get("holder_id", ""))
			"storage":
				return String(loc.get("owner_id", it.get("owner_id", "")))
			"listed":
				return String(loc.get("seller_id", ""))
			"container":
				cur = String(loc.get("container_id", ""))
			_:
				return ""
	return ""


func can_carry_or_stow_carrier(carrier_id: String, actor_id: String) -> Dictionary:
	if not items.has(carrier_id):
		return {"ok": false, "reason": "item_not_found", "blocking_item_id": ""}
	var actor_l := actor_id.strip_edges().to_lower()
	var descendants := get_all_descendants(carrier_id)
	for child in descendants:
		var ch_id := String(child.get("item_id", ""))
		var st: Dictionary = child.get("state", {}) if child.get("state", null) is Dictionary else {}
		var in_use_by := String(st.get("in_use_by", "")).strip_edges().to_lower()
		if not in_use_by.is_empty() and in_use_by != actor_l:
			return {"ok": false, "reason": "carried_item_in_use", "blocking_item_id": ch_id}
		var scope := String(child.get("owner_scope", "private")).strip_edges().to_lower()
		if scope == "private":
			var owner_l := String(child.get("owner_id", "")).strip_edges().to_lower()
			if not owner_l.is_empty() and owner_l != actor_l:
				var loan_d: Dictionary = child.get("loan", {}) if child.get("loan", null) is Dictionary else {}
				var borrowed_by_actor := String(loan_d.get("borrower_id", "")).strip_edges().to_lower() == actor_l
				var consented_arr: Array = st.get("consented_actors", []) if st.get("consented_actors", null) is Array else []
				var has_consent := false
				for ca in consented_arr:
					if String(ca).strip_edges().to_lower() == actor_l:
						has_consent = true
						break
				if not borrowed_by_actor and not has_consent:
					return {"ok": false, "reason": "carried_private_item_unconsented", "blocking_item_id": ch_id}
	return {"ok": true, "reason": "", "blocking_item_id": ""}


func _get_root_location_kind(item_id: String) -> String:
	var visited: Dictionary = {}
	var cur := item_id
	while items.has(cur) and not visited.has(cur):
		visited[cur] = true
		var loc: Dictionary = (items[cur] as Dictionary).get("location", {})
		var lkind := String(loc.get("kind", ""))
		if lkind == "container":
			cur = String(loc.get("container_id", ""))
			continue
		return lkind
	return ""


func _is_item_accessible_to_actor_for_container(item_id: String, actor_l: String, is_target_container: bool) -> Dictionary:
	var it: Dictionary = items[item_id]
	var root_kind := _get_root_location_kind(item_id)
	if root_kind == "listed":
		return {"ok": false, "reason": "container_listed" if is_target_container else "item_listed"}
	if actor_l.is_empty():
		return {"ok": true, "reason": ""}
	var root_h := get_root_holder_id(item_id).strip_edges().to_lower()
	if not root_h.is_empty():
		if root_h != actor_l:
			return {"ok": false, "reason": "container_not_possessed_by_actor" if is_target_container else "not_possessed_by_actor"}
		return {"ok": true, "reason": ""}
	# Item or container sits in world (world_surface / placed / world_ground)
	var owner_l := String(it.get("owner_id", "")).strip_edges().to_lower()
	var scope := String(it.get("owner_scope", "private")).strip_edges().to_lower()
	var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
	var borrower_l := String(loan_d.get("borrower_id", "")).strip_edges().to_lower()
	if borrower_l == actor_l:
		return {"ok": true, "reason": ""}
	if not owner_l.is_empty() and owner_l == actor_l:
		if not borrower_l.is_empty() and borrower_l != actor_l:
			return {"ok": false, "reason": "item_loaned"}
		return {"ok": true, "reason": ""}
	if scope == "public":
		return {"ok": true, "reason": ""}
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var ca_v: Variant = st.get("consented_actors", null)
	if ca_v is Array:
		for ca in (ca_v as Array):
			if String(ca).strip_edges().to_lower() == actor_l:
				return {"ok": true, "reason": ""}
	return {"ok": false, "reason": "container_not_accessible" if is_target_container else "not_owner"}


func put_in_container(item_id: String, container_id: String, actor_id: String = "", slot_idx: int = -1) -> Dictionary:
	if not items.has(item_id) or not items.has(container_id):
		return {"ok": false, "reason": "item_not_found"}
	if item_id == container_id:
		return {"ok": false, "reason": "container_cycle"}
	var parent_it: Dictionary = items[container_id]
	if not _is_container_item(parent_it):
		return {"ok": false, "reason": "not_a_container"}
	# Never allow listed items/containers to be manipulated via container ops
	if _get_root_location_kind(item_id) == "listed":
		return {"ok": false, "reason": "item_listed"}
	if _get_root_location_kind(container_id) == "listed":
		return {"ok": false, "reason": "container_listed"}
	# Prevent dangling world_surface children on trays or surface-host items
	if not get_surface_carried_items(item_id).is_empty():
		return {"ok": false, "reason": "surface_not_empty"}
	# Check cycle: container_id must not be a descendant of item_id
	for desc in get_all_descendants(item_id):
		if String(desc.get("item_id", "")) == container_id:
			return {"ok": false, "reason": "container_cycle"}
	# Actor possession/ownership isolation & carrier rules
	var actor_l := actor_id.strip_edges().to_lower()
	if not actor_l.is_empty():
		var item_acc := _is_item_accessible_to_actor_for_container(item_id, actor_l, false)
		if not bool(item_acc.get("ok", false)):
			return item_acc
		var cont_acc := _is_item_accessible_to_actor_for_container(container_id, actor_l, true)
		if not bool(cont_acc.get("ok", false)):
			return cont_acc
		var carry_chk := can_carry_or_stow_carrier(item_id, actor_id)
		if not bool(carry_chk.get("ok", false)):
			return carry_chk
	var cur_children := get_container_children(container_id)
	var cap := _item_container_capacity(parent_it)
	var already_inside := false
	var used_slots: Dictionary = {}
	for ch in cur_children:
		var ch_id := String(ch.get("item_id", ""))
		if ch_id == item_id:
			already_inside = true
			continue
		var ch_loc: Dictionary = ch.get("location", {})
		if ch_loc.has("slot_idx"):
			used_slots[int(ch_loc.get("slot_idx", 0))] = true
	if not already_inside and cur_children.size() >= cap:
		return {"ok": false, "reason": "container_over_capacity"}
	# Check depth: enclosing depth of container_id + 1 (for container_id itself) + subtree_depth(item_id) <= MAX_CONTAINER_DEPTH
	var parent_depth := get_container_depth(container_id)
	if parent_depth < 0:
		return {"ok": false, "reason": "container_cycle"}
	var sub_depth := get_subtree_depth(item_id)
	if parent_depth + 1 + sub_depth > MAX_CONTAINER_DEPTH:
		return {"ok": false, "reason": "container_depth_exceeded"}

	var dst_slot := slot_idx
	if dst_slot >= 0:
		if dst_slot >= cap:
			return {"ok": false, "reason": "invalid_container_slot"}
		if used_slots.has(dst_slot):
			return {"ok": false, "reason": "container_slot_occupied"}
	else:
		dst_slot = 0
		while used_slots.has(dst_slot):
			dst_slot += 1

	var it: Dictionary = items[item_id]
	var new_loc: Dictionary = {
		"kind": "container",
		"container_id": container_id,
		"slot_idx": dst_slot,
	}
	if _is_tray_item(parent_it):
		new_loc["carrier_mode"] = "tray"
	it["location"] = new_loc
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true), "container_id": container_id, "slot_idx": dst_slot}


func take_from_container(item_id: String, dest_location: Dictionary, actor_id: String = "") -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	if String(loc.get("kind", "")) != "container":
		return {"ok": false, "reason": "item_not_in_container"}
	if _get_root_location_kind(item_id) == "listed":
		return {"ok": false, "reason": "container_listed"}
	var dst_kind := String(dest_location.get("kind", "")).strip_edges().to_lower()
	if dst_kind == "listed":
		return {"ok": false, "reason": "cannot_move_to_listed"}
	var actor_l := actor_id.strip_edges().to_lower()
	if not actor_l.is_empty():
		var parent_cid := String(loc.get("container_id", "")).strip_edges()
		var cont_acc := _is_item_accessible_to_actor_for_container(parent_cid, actor_l, true)
		if not bool(cont_acc.get("ok", false)):
			return cont_acc
		var item_acc := _is_item_accessible_to_actor_for_container(item_id, actor_l, false)
		if not bool(item_acc.get("ok", false)):
			return item_acc
		if dst_kind == "held" or dst_kind == "backpack":
			if String(dest_location.get("holder_id", "")).strip_edges().to_lower() != actor_l:
				return {"ok": false, "reason": "dest_holder_mismatch"}
		elif dst_kind == "storage":
			if String(dest_location.get("owner_id", "")).strip_edges().to_lower() != actor_l:
				return {"ok": false, "reason": "dest_owner_mismatch"}
		elif dst_kind == "container":
			var dst_cid := String(dest_location.get("container_id", "")).strip_edges()
			if not items.has(dst_cid):
				return {"ok": false, "reason": "missing_container"}
			var dst_acc := _is_item_accessible_to_actor_for_container(dst_cid, actor_l, true)
			if not bool(dst_acc.get("ok", false)):
				return dst_acc
	# Ensure moving into backpack/storage doesn't violate depth <= 3 for nested subtrees
	if dst_kind == "backpack" or dst_kind == "storage":
		if 1 + get_subtree_depth(item_id) > MAX_CONTAINER_DEPTH:
			return {"ok": false, "reason": "container_depth_exceeded"}
	var trial := items.duplicate(true)
	(trial[item_id] as Dictionary)["location"] = dest_location.duplicate(true)
	var chk := validate_items_dict(trial)
	if not bool(chk.get("ok", false)):
		return {"ok": false, "reason": String(chk.get("reason", "invalid_destination"))}
	it["location"] = dest_location.duplicate(true)
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true)}


func stow_tray_to_backpack(
	scene_loader: ValleySceneLoader,
	holder_id: String,
	tray_id: String,
	slot_idx: int = -1
) -> Dictionary:
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not items.has(tray_id):
		return {"ok": false, "reason": "item_not_found"}
	var tray: Dictionary = items[tray_id]
	if not _is_tray_item(tray):
		return {"ok": false, "reason": "not_a_tray"}
	var clean_h := holder_id.strip_edges()
	if clean_h.is_empty():
		return {"ok": false, "reason": "invalid_resident"}

	var carry_chk := can_carry_or_stow_carrier(tray_id, clean_h)
	if not bool(carry_chk.get("ok", false)):
		return carry_chk

	var surf_children := get_surface_carried_items(tray_id)
	var existing_children := get_container_children(tray_id)
	var cap := _item_container_capacity(tray)
	if surf_children.size() + existing_children.size() > cap:
		return {"ok": false, "reason": "tray_over_capacity"}

	# Backpack is level 1; tray inside backpack has enclosing depth 1; descendants have depth 1 + subtree_depth
	var sub_depth := get_subtree_depth(tray_id)
	if 1 + sub_depth > MAX_CONTAINER_DEPTH:
		return {"ok": false, "reason": "container_depth_exceeded"}

	var dst_slot := slot_idx
	if dst_slot >= 0:
		if dst_slot >= BACKPACK_CAPACITY:
			return {"ok": false, "reason": "invalid_slot"}
		if not get_backpack_item_at_slot(clean_h, dst_slot).is_empty():
			return {"ok": false, "reason": "slot_occupied"}
	else:
		dst_slot = find_free_backpack_slot(clean_h)
		if dst_slot < 0:
			return {"ok": false, "reason": "backpack_full"}

	# Convert any surface-bound items sitting on the tray into container children of the tray
	var used_cslots: Dictionary = {}
	for ech in existing_children:
		var eloc: Dictionary = ech.get("location", {})
		if eloc.has("slot_idx"):
			used_cslots[int(eloc.get("slot_idx", 0))] = true
	var next_cslot := 0
	for sc in surf_children:
		var sc_id := String(sc.get("item_id", ""))
		if items.has(sc_id):
			while used_cslots.has(next_cslot):
				next_cslot += 1
			var sc_it: Dictionary = items[sc_id]
			if scene_loader != null:
				var sc_rec: Dictionary = scene_loader.find_record_by_item_id(sc_id)
				if not sc_rec.is_empty() and is_instance_valid(sc_rec.get("node", null)):
					scene_loader.remove_block_node(sc_rec["node"] as Node3D)
			sc_it["location"] = {
				"kind": "container",
				"container_id": tray_id,
				"slot_idx": next_cslot,
				"carrier_mode": "tray",
			}
			_bump_revision(sc_it)
			used_cslots[next_cslot] = true
			next_cslot += 1

	if scene_loader != null:
		var tray_rec: Dictionary = scene_loader.find_record_by_item_id(tray_id)
		if not tray_rec.is_empty() and is_instance_valid(tray_rec.get("node", null)):
			scene_loader.remove_block_node(tray_rec["node"] as Node3D)
		var actor := _find_actor(scene_loader, clean_h)
		if actor != null and actor.held_item_id == tray_id:
			actor.unequip_handheld_prop()

	tray["location"] = {
		"kind": "backpack",
		"holder_id": clean_h,
		"slot_idx": dst_slot,
	}
	_bump_revision(tray)
	return {"ok": true, "item": tray.duplicate(true), "slot_idx": dst_slot, "carried_count": get_container_children(tray_id).size()}


func place_item_in_world(
	scene_loader: ValleySceneLoader,
	owner_id: String,
	item_id: String,
	pos: Array,
	rot_y: float = 0.0,
	mirror_x: bool = false,
	scene_path_override: String = ""
) -> Dictionary:
	var sc_path := scene_path_override
	if sc_path.is_empty() and scene_loader != null:
		sc_path = scene_loader.current_scene_path
	if sc_path.is_empty():
		return {"ok": false, "reason": "scene_not_ready"}
	if sc_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	if not _is_valid_vec3_array(pos):
		return {"ok": false, "reason": "invalid_coordinate"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var lkind := String(loc.get("kind", ""))
	if not (lkind in ["storage", "backpack", "held"]):
		return {"ok": false, "reason": "item_not_placeable_from_location"}
	var want := owner_id.strip_edges().to_lower()
	if want.is_empty():
		return {"ok": false, "reason": "invalid_actor"}
	var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
	if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
		return {"ok": false, "reason": "item_loaned"}
	var item_owner := String(it.get("owner_id", "")).strip_edges().to_lower()
	if item_owner.is_empty():
		return {"ok": false, "reason": "unowned_item"}
	if item_owner != want:
		return {"ok": false, "reason": "not_owner"}
	var root_h := get_root_holder_id(item_id).strip_edges().to_lower()
	if root_h != want:
		return {"ok": false, "reason": "not_possessed"}
	if not get_surface_carried_items(item_id).is_empty():
		return {"ok": false, "reason": "surface_not_empty"}
	var inst_uid := item_id
	var clean_pos := [snappedf(float(pos[0]), 0.001), snappedf(float(pos[1]), 0.001), snappedf(float(pos[2]), 0.001)]
	if scene_loader != null and scene_loader.current_scene_path == sc_path:
		var entry := {
			"id": String(it.get("block_id", "")),
			"inst_uid": inst_uid,
			"item_id": item_id,
			"pos": clean_pos,
			"rot_y": snappedf(rot_y, 0.1),
			"variant": String(it.get("variant", "default")),
			"mirror_x": mirror_x,
		}
		var inst: Node3D = scene_loader.spawn_block_from_entry(entry, false)
		if inst == null or not inst.has_meta("record_ref"):
			return {"ok": false, "reason": "spawn_failed"}
		inst_uid = String(((inst.get_meta("record_ref") as Dictionary).get("data", {}) as Dictionary).get("inst_uid", item_id))
		if lkind == "held":
			var actor := _find_actor(scene_loader, String(loc.get("holder_id", owner_id)))
			if actor != null and actor.held_item_id == item_id:
				actor.unequip_handheld_prop()
	it["location"] = {
		"kind": "placed",
		"scene_path": sc_path,
		"inst_uid": inst_uid,
		"pos": clean_pos,
		"rot_y": snappedf(rot_y, 0.1),
		"mirror_x": mirror_x,
	}
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true), "inst_uid": inst_uid}


func store_placed_item(scene_loader: ValleySceneLoader, owner_id: String, item_id: String) -> Dictionary:
	if scene_loader != null and scene_loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	if String(loc.get("kind", "")) != "placed":
		return {"ok": false, "reason": "item_not_placed"}
	var want := owner_id.strip_edges().to_lower()
	if want.is_empty():
		return {"ok": false, "reason": "invalid_actor"}
	var item_owner := String(it.get("owner_id", "")).strip_edges().to_lower()
	if item_owner.is_empty():
		return {"ok": false, "reason": "unowned_item"}
	if item_owner != want:
		return {"ok": false, "reason": "not_owner"}
	# Reject storing furniture that still has items resting on its surface (prevents floating/orphaned props)
	if not get_surface_carried_items(item_id).is_empty():
		return {"ok": false, "reason": "surface_not_empty"}
	if scene_loader != null and String(loc.get("scene_path", "")) == scene_loader.current_scene_path:
		var p_uid := String(loc.get("inst_uid", item_id))
		if not scene_loader.surface_children(p_uid).is_empty() or (p_uid != item_id and not scene_loader.surface_children(item_id).is_empty()):
			return {"ok": false, "reason": "surface_not_empty"}
	# Reject storing container whose subtree would exceed MAX_CONTAINER_DEPTH (storage counts as level 1)
	if 1 + get_subtree_depth(item_id) > MAX_CONTAINER_DEPTH:
		return {"ok": false, "reason": "container_depth_exceeded"}
	var carry_chk := can_carry_or_stow_carrier(item_id, owner_id)
	if not bool(carry_chk.get("ok", false)):
		return carry_chk
	if scene_loader != null and String(loc.get("scene_path", "")) == scene_loader.current_scene_path:
		var rec: Dictionary = scene_loader.find_record_by_item_id(item_id)
		if rec.is_empty():
			rec = scene_loader.find_record_by_uid(String(loc.get("inst_uid", "")))
		if not rec.is_empty() and is_instance_valid(rec.get("node", null)):
			scene_loader.remove_block_node(rec["node"] as Node3D)
	var final_owner := String(it.get("owner_id", "")).strip_edges()
	if final_owner.is_empty():
		final_owner = owner_id.strip_edges()
	it["location"] = {
		"kind": "storage",
		"owner_id": final_owner,
	}
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true)}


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
		if String(loc.get("owner_id", "")).to_lower() == old_l:
			loc["owner_id"] = new_s
		if String(loc.get("seller_id", "")).to_lower() == old_l:
			loc["seller_id"] = new_s
		var loan_v: Variant = it.get("loan", null)
		if loan_v is Dictionary:
			var loan_d: Dictionary = loan_v
			if String(loan_d.get("lender_id", "")).to_lower() == old_l:
				loan_d["lender_id"] = new_s
			if String(loan_d.get("borrower_id", "")).to_lower() == old_l:
				loan_d["borrower_id"] = new_s
		var st: Dictionary = it.get("state", {})
		if String(st.get("last_reader_id", "")).to_lower() == old_l:
			st["last_reader_id"] = new_s


func relocate_item_to_surface(
	item_id: String,
	scene_path: String,
	host_uid: String,
	plane_id: String = "tier_0",
	local_x: float = 0.0,
	local_z: float = 0.0,
	rot_y_rel: float = 0.0
) -> Dictionary:
	if not items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var clean_sc: String = scene_path.strip_edges()
	var clean_host: String = host_uid.strip_edges()
	if clean_sc.is_empty() or clean_host.is_empty():
		return {"ok": false, "reason": "invalid_surface_target"}
	var it: Dictionary = items[item_id]
	var prev_loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
	var inst_uid: String = String(prev_loc.get("inst_uid", item_id)).strip_edges()
	if inst_uid.is_empty():
		inst_uid = item_id
	it["location"] = {
		"kind": "world_surface",
		"scene_path": clean_sc,
		"inst_uid": inst_uid,
		"host_uid": clean_host,
		"plane_id": plane_id if not plane_id.strip_edges().is_empty() else "tier_0",
		"local_x": snappedf(local_x, 0.001),
		"local_z": snappedf(local_z, 0.001),
		"rot_y_rel": snappedf(rot_y_rel, 0.1),
		"mirror_rel": false,
	}
	_bump_revision(it)
	return {"ok": true, "item": it.duplicate(true)}


func migrate_scene_items(
	from_scene_path: String,
	to_scene_path: String,
	host_remap: Dictionary = {},
	fallback_host_uid: String = ""
) -> int:
	var src: String = from_scene_path.strip_edges()
	var dst: String = to_scene_path.strip_edges()
	if src.is_empty() or dst.is_empty() or src == dst:
		return 0
	var migrated: int = 0
	for iid in items.keys():
		var it: Dictionary = items[iid]
		var loc_v: Variant = it.get("location", null)
		if not (loc_v is Dictionary):
			continue
		var loc: Dictionary = loc_v
		var lkind: String = String(loc.get("kind", ""))
		if not (lkind in ["world_surface", "world_ground", "placed"]):
			continue
		if String(loc.get("scene_path", "")) != src:
			continue
		loc["scene_path"] = dst
		if lkind == "world_surface":
			var old_host: String = String(loc.get("host_uid", ""))
			if host_remap.has(old_host):
				loc["host_uid"] = String(host_remap[old_host])
			elif not fallback_host_uid.is_empty():
				loc["host_uid"] = fallback_host_uid
		it["location"] = loc
		_bump_revision(it)
		migrated += 1
	return migrated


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
	var clean_holder := holder_id.strip_edges()
	var is_player_pocket := clean_holder.to_lower() == "player"
	if is_player_pocket and to_hand:
		to_hand = false
	var actor := _find_actor(scene_loader, clean_holder)
	if actor == null and not is_player_pocket:
		return {"ok": false, "reason": "resident_not_in_scene"}
	var cid := "player" if is_player_pocket else actor.char_id
	var it: Dictionary = items[item_id]
	var loc: Dictionary = it.get("location", {})
	var lkind := String(loc.get("kind", ""))
	if not (lkind in ["world_surface", "world_ground"]):
		return {"ok": false, "reason": "item_not_on_surface"}
	if String(loc.get("scene_path", "")) != scene_loader.current_scene_path:
		return {"ok": false, "reason": "item_in_other_scene"}

	var carry_chk := can_carry_or_stow_carrier(item_id, cid)
	if not bool(carry_chk.get("ok", false)):
		return carry_chk
	if not to_hand:
		var sub_d := get_subtree_depth(item_id)
		if 1 + sub_d > MAX_CONTAINER_DEPTH:
			return {"ok": false, "reason": "container_depth_exceeded"}

	var rec: Dictionary = scene_loader.find_record_by_item_id(item_id)
	if rec.is_empty():
		rec = scene_loader.find_record_by_uid(String(loc.get("inst_uid", "")))
	if rec.is_empty() or not is_instance_valid(rec.get("node", null)):
		return {"ok": false, "reason": "surface_block_missing"}

	var prev_held := get_held_item_for(cid)
	var target_slot := -1
	if to_hand:
		if not prev_held.is_empty() and String(prev_held["item_id"]) != item_id:
			var prev_chk := can_carry_or_stow_carrier(String(prev_held["item_id"]), cid)
			if not bool(prev_chk.get("ok", false)):
				return prev_chk
			if 1 + get_subtree_depth(String(prev_held["item_id"])) > MAX_CONTAINER_DEPTH:
				return {"ok": false, "reason": "container_depth_exceeded"}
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

	# If picking up a tray carrying surface items, carry those items with the tray!
	var carried_surf := get_surface_carried_items(item_id)
	if not carried_surf.is_empty():
		var existing_ch := get_container_children(item_id)
		if carried_surf.size() + existing_ch.size() > _item_container_capacity(it):
			return {"ok": false, "reason": "tray_over_capacity"}
		var used_cs: Dictionary = {}
		for ech in existing_ch:
			var eloc: Dictionary = ech.get("location", {})
			if eloc.has("slot_idx"):
				used_cs[int(eloc.get("slot_idx", 0))] = true
		var next_cs := 0
		for sc in carried_surf:
			var sc_id := String(sc.get("item_id", ""))
			while used_cs.has(next_cs):
				next_cs += 1
			var sc_rec: Dictionary = scene_loader.find_record_by_item_id(sc_id)
			if not sc_rec.is_empty() and is_instance_valid(sc_rec.get("node", null)):
				scene_loader.remove_block_node(sc_rec["node"] as Node3D)
			if items.has(sc_id):
				(items[sc_id] as Dictionary)["location"] = {
					"kind": "container",
					"container_id": item_id,
					"slot_idx": next_cs,
					"carrier_mode": "tray",
				}
				used_cs[next_cs] = true
				next_cs += 1

	if to_hand and not prev_held.is_empty() and String(prev_held["item_id"]) != item_id:
		var prev_id := String(prev_held["item_id"])
		(items[prev_id] as Dictionary)["location"] = {
			"kind": "backpack",
			"holder_id": cid,
			"slot_idx": target_slot,
		}
	scene_loader.remove_block_node(rec["node"] as Node3D)
	if to_hand and actor != null:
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
	var carry_chk := can_carry_or_stow_carrier(target_id, cid)
	if not bool(carry_chk.get("ok", false)):
		return carry_chk
	if 1 + get_subtree_depth(target_id) > MAX_CONTAINER_DEPTH:
		return {"ok": false, "reason": "container_depth_exceeded"}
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
	var is_player_p := cid.strip_edges().to_lower() == "player"
	var actor := _find_actor(scene_loader, cid)
	if actor == null and not is_player_p:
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
	if was_held and actor != null and actor.held_item_id == item_id:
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
		if String(loc.get("scene_path", "")) != sc_path:
			continue
		var lkind := String(loc.get("kind", ""))
		if lkind == "world_surface":
			var sb: Dictionary = d.get("surface_binding", {}) if d.get("surface_binding", null) is Dictionary else {}
			if not sb.is_empty():
				loc["inst_uid"] = String(d.get("inst_uid", iid))
				loc["host_uid"] = String(sb.get("host_uid", loc.get("host_uid", "")))
				loc["plane_id"] = String(sb.get("plane_id", loc.get("plane_id", "tier_0")))
				loc["local_x"] = snappedf(float(sb.get("local_x", loc.get("local_x", 0.0))), 0.001)
				loc["local_z"] = snappedf(float(sb.get("local_z", loc.get("local_z", 0.0))), 0.001)
				loc["rot_y_rel"] = snappedf(float(sb.get("rot_y_rel", loc.get("rot_y_rel", 0.0))), 0.1)
				loc["mirror_rel"] = bool(sb.get("mirror_rel", loc.get("mirror_rel", false)))
		elif lkind == "placed" or lkind == "world_ground":
			loc["inst_uid"] = String(d.get("inst_uid", iid))
			if _is_valid_vec3_array(d.get("pos", null)):
				var p_arr: Array = d["pos"]
				loc["pos"] = [snappedf(float(p_arr[0]), 0.001), snappedf(float(p_arr[1]), 0.001), snappedf(float(p_arr[2]), 0.001)]
			loc["rot_y"] = snappedf(float(d.get("rot_y", loc.get("rot_y", 0.0))), 0.1)
			if lkind == "placed":
				loc["mirror_x"] = bool(d.get("mirror_x", loc.get("mirror_x", false)))


static func _is_scene_visible_location(lkind: String) -> bool:
	return lkind == "world_surface" or lkind == "placed" or lkind == "world_ground"


func reconcile_scene_dict(scene_dict: Dictionary, scene_path: String, catalog: ValleyCatalog = null) -> void:
	if scene_path.is_empty() or scene_path.begins_with("guest://"):
		return
	var blocks: Array = scene_dict.get("blocks", []) if scene_dict.get("blocks", null) is Array else []
	var seen_ids: Dictionary = {}
	for i in range(blocks.size() - 1, -1, -1):
		var bv: Variant = blocks[i]
		if not (bv is Dictionary):
			continue
		var bd: Dictionary = bv
		var iid := String(bd.get("item_id", "")).strip_edges()
		# Static building/architecture/environment blocks without item_id stay untouched!
		if iid.is_empty():
			continue
		# Remove stale item blocks when deleted/consumed or ledger is empty
		if not items.has(iid):
			blocks.remove_at(i)
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		var lkind := String(loc.get("kind", ""))
		var belongs_here := _is_scene_visible_location(lkind) and String(loc.get("scene_path", "")) == scene_path
		if not belongs_here or seen_ids.has(iid):
			blocks.remove_at(i)
		else:
			seen_ids[iid] = true

	# Pass 1: Ensure placed furniture/decor and ground items exist BEFORE surface items that might sit on placed hosts.
	for iid in items.keys():
		if seen_ids.has(iid):
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		var lkind := String(loc.get("kind", ""))
		if String(loc.get("scene_path", "")) != scene_path:
			continue
		if lkind == "placed":
			var p_arr: Array = loc.get("pos", [0.0, 0.0, 0.0]) if _is_valid_vec3_array(loc.get("pos", null)) else [0.0, 0.0, 0.0]
			var entry_p := {
				"id": String(it.get("block_id", "prop_book_stack")),
				"inst_uid": String(loc.get("inst_uid", iid)),
				"item_id": iid,
				"pos": [snappedf(float(p_arr[0]), 0.001), snappedf(float(p_arr[1]), 0.001), snappedf(float(p_arr[2]), 0.001)],
				"rot_y": float(loc.get("rot_y", 0.0)),
				"variant": String(it.get("variant", "default")),
				"mirror_x": bool(loc.get("mirror_x", false)),
			}
			var st_p: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
			if st_p.has("ugc_params") and st_p["ugc_params"] is Dictionary:
				entry_p["ugc_params"] = (st_p["ugc_params"] as Dictionary).duplicate(true)
			blocks.append(entry_p)
			seen_ids[iid] = true
		elif lkind == "world_ground":
			var g_arr: Array = loc.get("pos", [0.0, 0.0, 0.0]) if _is_valid_vec3_array(loc.get("pos", null)) else [0.0, 0.0, 0.0]
			blocks.append({
				"id": String(it.get("block_id", "prop_potted_herb")),
				"inst_uid": String(loc.get("inst_uid", iid)),
				"item_id": iid,
				"pos": [snappedf(float(g_arr[0]), 0.001), snappedf(float(g_arr[1]), 0.001), snappedf(float(g_arr[2]), 0.001)],
				"rot_y": float(loc.get("rot_y", 0.0)),
				"variant": String(it.get("variant", "default")),
				"mirror_x": false,
				"ground_item": true,
			})
			seen_ids[iid] = true

	# Pass 2 (multi-pass): Ensure nested surface items (e.g. desk -> tray -> book) resolve in topological order.
	var progressed := true
	var pass_count := 0
	while progressed and pass_count < 6:
		progressed = false
		pass_count += 1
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
			seen_ids[iid] = true
			progressed = true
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
		# Static building/architecture/environment blocks without item_id remain untouched.
		if iid.is_empty():
			continue
		if not items.has(iid):
			if is_instance_valid(rec.get("node", null)):
				to_remove.append(rec["node"] as Node3D)
			continue
		var loc: Dictionary = (items[iid] as Dictionary).get("location", {})
		var lkind := String(loc.get("kind", ""))
		var belongs_here := _is_scene_visible_location(lkind) and String(loc.get("scene_path", "")) == sc_path
		if not belongs_here or present_ids.has(iid):
			if is_instance_valid(rec.get("node", null)):
				to_remove.append(rec["node"] as Node3D)
		else:
			present_ids[iid] = true
	for n in to_remove:
		if is_instance_valid(n):
			scene_loader.remove_block_node(n)

	# Pass 1: Spawn missing placed furniture/decor and world_ground items first.
	for iid in items.keys():
		if present_ids.has(iid):
			continue
		var it: Dictionary = items[iid]
		var loc: Dictionary = it.get("location", {})
		if String(loc.get("scene_path", "")) != sc_path:
			continue
		var lkind := String(loc.get("kind", ""))
		if lkind == "placed":
			var p_arr: Array = loc.get("pos", [0.0, 0.0, 0.0]) if _is_valid_vec3_array(loc.get("pos", null)) else [0.0, 0.0, 0.0]
			var entry_lp := {
				"id": String(it.get("block_id", "prop_book_stack")),
				"inst_uid": String(loc.get("inst_uid", iid)),
				"item_id": iid,
				"pos": [snappedf(float(p_arr[0]), 0.001), snappedf(float(p_arr[1]), 0.001), snappedf(float(p_arr[2]), 0.001)],
				"rot_y": float(loc.get("rot_y", 0.0)),
				"variant": String(it.get("variant", "default")),
				"mirror_x": bool(loc.get("mirror_x", false)),
			}
			var st_lp: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
			if st_lp.has("ugc_params") and st_lp["ugc_params"] is Dictionary:
				entry_lp["ugc_params"] = (st_lp["ugc_params"] as Dictionary).duplicate(true)
			scene_loader.spawn_block_from_entry(entry_lp, false)
			present_ids[iid] = true
		elif lkind == "world_ground":
			var g_arr: Array = loc.get("pos", [0.0, 0.0, 0.0]) if _is_valid_vec3_array(loc.get("pos", null)) else [0.0, 0.0, 0.0]
			scene_loader.spawn_block_from_entry({
				"id": String(it.get("block_id", "prop_potted_herb")),
				"inst_uid": String(loc.get("inst_uid", iid)),
				"item_id": iid,
				"pos": [snappedf(float(g_arr[0]), 0.001), snappedf(float(g_arr[1]), 0.001), snappedf(float(g_arr[2]), 0.001)],
				"rot_y": float(loc.get("rot_y", 0.0)),
				"variant": String(it.get("variant", "default")),
				"mirror_x": false,
				"ground_item": true,
			}, false)
			present_ids[iid] = true

	# Pass 2 (multi-pass): Spawn missing world_surface items including stacked surfaces (e.g. desk -> tray -> book).
	var live_progressed := true
	var live_pass := 0
	while live_progressed and live_pass < 6:
		live_progressed = false
		live_pass += 1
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
			var spawned_surf: Node3D = scene_loader.spawn_block_from_entry({
				"id": String(it.get("block_id", "prop_book_stack")),
				"inst_uid": String(loc.get("inst_uid", iid)),
				"item_id": iid,
				"pos": [snappedf(w_pos.x, 0.001), snappedf(w_pos.y, 0.001), snappedf(w_pos.z, 0.001)],
				"rot_y": float(pose["rot_y"]),
				"variant": String(it.get("variant", "default")),
				"mirror_x": bool(pose["mirror_x"]),
				"surface_binding": link,
			}, false)
			if spawned_surf != null:
				present_ids[iid] = true
				live_progressed = true


func reconcile_live_scene(scene_loader: ValleySceneLoader) -> void:
	if scene_loader == null or scene_loader.current_scene_path.is_empty() or scene_loader.current_scene_path.begins_with("guest://"):
		return
	reconcile_live_surface_items(scene_loader)
	reconcile_live_actors(scene_loader)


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
