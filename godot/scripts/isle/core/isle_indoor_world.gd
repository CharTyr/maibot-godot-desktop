extends RefCounted
class_name IsleIndoorWorld
## Authoritative multi-home indoor presence, off-stage room walk/layout simulation,
## and 4-tuple `(home_id, room_id, furn_uid, seat_slot)` seat/bed occupancy manager (Phase 4B).
##
## Invariants:
##   - Only the single room currently viewed by the player builds the full 3D `IsleInteriorStage`.
##   - Every resident indoors in any `(home_id, room_id)` advances independently against that room's
##     pure-data layout, walkability, and 4-tuple occupancy — whether on-stage or off-stage.
##   - Player entering, exiting, or switching rooms NEVER evicts, stands up, or interrupts another
##     resident's ongoing indoor activity (reading, sitting, sleeping, walking).
##   - Two different homes with identical `room_id` and identical `furn_uid` NEVER collide in occupancy.

const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleInteriorWalkScript = preload("res://scripts/isle/world/isle_interior_walk.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleSeatingScript = preload("res://scripts/isle/world/isle_seating.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleReservationsScript = preload("res://scripts/isle/agents/isle_reservations.gd")

const INDOOR_FURN_SCALE: float = 1.14
const DEFAULT_WALK_SPEED_MPS: float = 2.9

# Fallback 2-seat item IDs when ValleyCatalog is unavailable in minimal headless environments.
const MULTI_SLOT_ITEMS_FALLBACK := {
	"furn_plush_sofa": 2,
	"camp_cot": 2,
	"furn_bed_wide": 2,
	"furn_mermaid_bed": 2,
	"furn_window_daybed_bench": 2,
	"furn_garden_bench": 2,
	"furn_driftwood_bench": 2,
	"furn_piano_bench_velvet": 2,
	"furn_south_wood_gazebo": 2,
	"furn_plaza_stone_fountain": 2,
}

# cid -> {cid, site_id, home_id, room_id, local_pos, stand_pos, facing_xz, activity, book_source, seat, waypoints, wp_idx, speed_mps, pending_arrival, outdoor_return_pos}
var _presence: Dictionary = {}
# "home_id|room_id|furn_uid|slot" -> cid
var _occupancy: Dictionary = {}
# Unified pure-runtime reservation hub (shares IsleKernel.reservations when bound).
var _reservations: IsleReservationsScript = IsleReservationsScript.new()
# "home_id|room_id" -> {"sig": String, "walk": IsleInteriorWalkScript, "spec": Dictionary, "mask": Dictionary}
var _walk_cache: Dictionary = {}


func bind_reservations(res_hub: IsleReservationsScript) -> void:
	if res_hub == null or res_hub == _reservations:
		return
	for ok_v in _occupancy.keys():
		var oks := String(ok_v)
		var who := String(_occupancy[ok_v])
		if not oks.is_empty() and not who.is_empty():
			res_hub.claim(IsleReservationsScript.PREFIX_INDOOR_SEAT + oks, who, 0)
	_reservations = res_hub


# =============================================================================
# Canonical Site ID & 4-Tuple Occupancy Key Helpers
# =============================================================================
static func canonical_home_site_id(home_id: String) -> String:
	return IsleInteriorSpecsScript.canonical_home_site_id(home_id)


static func is_player_home_site(site_id: String) -> bool:
	return IsleInteriorSpecsScript.is_player_home_site(site_id)


static func home_id_from_site_id(site_id: String) -> String:
	return IsleInteriorSpecsScript.home_id_from_site_id(site_id)


static func occupancy_key(home_id: String, room_id: String, furn_uid: String, slot: int) -> String:
	return "%s|%s|%s|%d" % [home_id.strip_edges(), room_id.strip_edges(), furn_uid.strip_edges(), maxi(0, slot)]


static func _room_cache_key(home_id: String, room_id: String) -> String:
	return "%s|%s" % [home_id.strip_edges(), room_id.strip_edges()]


func reset_runtime() -> void:
	_presence.clear()
	_occupancy.clear()
	if _reservations != null:
		_reservations.clear_prefix(IsleReservationsScript.PREFIX_INDOOR_SEAT)
	_walk_cache.clear()


func invalidate_room_walk(home_id: String = "", room_id: String = "") -> void:
	if home_id.is_empty():
		_walk_cache.clear()
		return
	if room_id.is_empty():
		var pref := home_id.strip_edges() + "|"
		for ck in _walk_cache.keys():
			if String(ck).begins_with(pref):
				_walk_cache.erase(ck)
	else:
		_walk_cache.erase(_room_cache_key(home_id, room_id))


# =============================================================================
# Presence Queries
# =============================================================================
func is_indoors(cid: String) -> bool:
	var key := cid.strip_edges().to_lower()
	return _presence.has(key)


func is_in_home(cid: String, home_id: String) -> bool:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return false
	return String((_presence[key] as Dictionary).get("home_id", "")) == home_id.strip_edges()


func is_in_room(cid: String, home_id: String, room_id: String) -> bool:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return false
	var rec := _presence[key] as Dictionary
	return String(rec.get("home_id", "")) == home_id.strip_edges() and String(rec.get("room_id", "")) == room_id.strip_edges()


func get_presence(cid: String) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return {}
	return (_presence[key] as Dictionary).duplicate(true)


func get_home_id(cid: String) -> String:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return ""
	return String((_presence[key] as Dictionary).get("home_id", ""))


func get_room_id(cid: String) -> String:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return ""
	return String((_presence[key] as Dictionary).get("room_id", ""))


func get_site_id(cid: String) -> String:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return ""
	return String((_presence[key] as Dictionary).get("site_id", ""))


func list_residents_in_room(home_id: String, room_id: String) -> Array[String]:
	var hid := home_id.strip_edges()
	var rid := room_id.strip_edges()
	var out: Array[String] = []
	var keys: Array = _presence.keys()
	keys.sort()
	for ck in keys:
		var rec := _presence[ck] as Dictionary
		if String(rec.get("home_id", "")) == hid and String(rec.get("room_id", "")) == rid:
			out.append(String(ck))
	return out


func list_residents_in_home(home_id: String) -> Array[String]:
	var hid := home_id.strip_edges()
	var out: Array[String] = []
	var keys: Array = _presence.keys()
	keys.sort()
	for ck in keys:
		var rec := _presence[ck] as Dictionary
		if String(rec.get("home_id", "")) == hid:
			out.append(String(ck))
	return out


func list_all_indoor_residents() -> Array[String]:
	var out: Array[String] = []
	var keys: Array = _presence.keys()
	keys.sort()
	for ck in keys:
		out.append(String(ck))
	return out


func is_resident_walking_indoors(cid: String) -> bool:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return false
	var rec := _presence[key] as Dictionary
	var wps: Array = rec.get("waypoints", []) as Array
	return not wps.is_empty() and int(rec.get("wp_idx", 0)) < wps.size()


# =============================================================================
# 4-Tuple Seat & Bed Occupancy: (home_id, room_id, furn_uid, seat_slot)
# =============================================================================
func get_slot_occupant(home_id: String, room_id: String, furn_uid: String, slot: int) -> String:
	var k := occupancy_key(home_id, room_id, furn_uid, slot)
	var cur := String(_occupancy.get(k, ""))
	if not cur.is_empty():
		return cur
	if _reservations != null:
		return _reservations.get_owner(IsleReservationsScript.PREFIX_INDOOR_SEAT + k)
	return ""


func get_furniture_occupants(home_id: String, room_id: String, furn_uid: String) -> Dictionary:
	var prefix := "%s|%s|%s|" % [home_id.strip_edges(), room_id.strip_edges(), furn_uid.strip_edges()]
	var out: Dictionary = {}
	for ok_v in _occupancy.keys():
		var ok_s := String(ok_v)
		if ok_s.begins_with(prefix):
			var slot_i := int(ok_s.trim_prefix(prefix))
			out[slot_i] = String(_occupancy[ok_v])
	return out


func get_occupied_uids_in_room(home_id: String, room_id: String) -> Array[String]:
	var prefix := "%s|%s|" % [home_id.strip_edges(), room_id.strip_edges()]
	var out: Array[String] = []
	for ok_v in _occupancy.keys():
		var ok_s := String(ok_v)
		if not ok_s.begins_with(prefix):
			continue
		var rest := ok_s.trim_prefix(prefix)
		var sep := rest.rfind("|")
		if sep <= 0:
			continue
		var fuid := rest.substr(0, sep)
		if not fuid.is_empty() and not out.has(fuid):
			out.append(fuid)
	return out


func is_furniture_occupied(home_id: String, room_id: String, furn_uid: String, exclude_cid: String = "") -> bool:
	var excl := exclude_cid.strip_edges().to_lower()
	var occ := get_furniture_occupants(home_id, room_id, furn_uid)
	for sl in occ.keys():
		var who := String(occ[sl])
		if not who.is_empty() and who != excl:
			return true
	return false


func claim_slot(k: Node, cid: String, home_id: String, room_id: String, furn_uid: String, slot: int) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	var hid := home_id.strip_edges()
	var rid := room_id.strip_edges()
	var fuid := furn_uid.strip_edges()
	var sl := maxi(0, slot)
	if key.is_empty() or hid.is_empty() or rid.is_empty() or fuid.is_empty():
		return {"ok": false, "reason": "invalid_seat"}
	var occ_k := occupancy_key(hid, rid, fuid, sl)
	var cur := get_slot_occupant(hid, rid, fuid, sl)
	if not cur.is_empty() and cur != key:
		return {"ok": false, "reason": "seat_occupied", "occupant": cur}
	if _reservations != null and _reservations.is_claimed(IsleReservationsScript.PREFIX_INDOOR_SEAT + occ_k, key):
		return {"ok": false, "reason": "seat_occupied", "occupant": _reservations.get_owner(IsleReservationsScript.PREFIX_INDOOR_SEAT + occ_k)}
	# Release any OTHER slot held by this resident before claiming the new one
	var old_keys: Array[String] = []
	for ek_v in _occupancy.keys():
		var ek := String(ek_v)
		if String(_occupancy[ek_v]) == key and ek != occ_k:
			old_keys.append(ek)
	var touched_rooms: Dictionary = {}
	for ok_rm in old_keys:
		_occupancy.erase(ok_rm)
		if _reservations != null:
			_reservations.release(IsleReservationsScript.PREFIX_INDOOR_SEAT + ok_rm, key)
		var parts := ok_rm.split("|")
		if parts.size() >= 3:
			touched_rooms["%s|%s" % [parts[0], parts[1]]] = [parts[0], parts[1]]
	if _reservations != null and _reservations.claim(IsleReservationsScript.PREFIX_INDOOR_SEAT + occ_k, key, 0) <= 0:
		return {"ok": false, "reason": "seat_occupied", "occupant": _reservations.get_owner(IsleReservationsScript.PREFIX_INDOOR_SEAT + occ_k)}
	_occupancy[occ_k] = key
	if k != null and k.has_method("get_home_by_id"):
		var target_h := k.call("get_home_by_id", hid) as IsleHomeScript
		if target_h != null:
			target_h.set_runtime_occupied_uid(rid, fuid, true)
	for tr_v in touched_rooms.values():
		var pair := tr_v as Array
		sync_home_room_occupied_uids(k, String(pair[0]), String(pair[1]))
	return {"ok": true, "key": occ_k, "home_id": hid, "room_id": rid, "uid": fuid, "slot": sl}


func release_slots_for(k: Node, cid: String) -> void:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		return
	var to_erase: Array[String] = []
	var touched: Dictionary = {}
	for ok_v in _occupancy.keys():
		if String(_occupancy[ok_v]) == key:
			var oks := String(ok_v)
			to_erase.append(oks)
			var parts := oks.split("|")
			if parts.size() >= 3:
				touched["%s|%s" % [parts[0], parts[1]]] = [parts[0], parts[1]]
	for ek in to_erase:
		_occupancy.erase(ek)
		if _reservations != null:
			_reservations.release(IsleReservationsScript.PREFIX_INDOOR_SEAT + ek, key)
	for pair_v in touched.values():
		var pair := pair_v as Array
		sync_home_room_occupied_uids(k, String(pair[0]), String(pair[1]))


func claim_seat_for_visitor(k: Node, home_id: String, room_id: String, furn_uid: String, slot: int, visitor_id: String) -> Dictionary:
	## Public 4-tuple indoor seat claim API for ephemeral dock tourists (no direct `_occupancy` mutation).
	var vid := visitor_id.strip_edges().to_lower()
	var hid := home_id.strip_edges()
	var rid := room_id.strip_edges()
	var fuid := furn_uid.strip_edges()
	var sl := maxi(0, slot)
	if vid.is_empty() or hid.is_empty() or rid.is_empty() or fuid.is_empty():
		return {"ok": false, "reason": "invalid_seat"}
	var occ_k := occupancy_key(hid, rid, fuid, sl)
	var cur := String(_occupancy.get(occ_k, ""))
	if not cur.is_empty() and cur != vid:
		return {"ok": false, "reason": "occupied"}
	if _reservations != null and _reservations.is_claimed(IsleReservationsScript.PREFIX_INDOOR_SEAT + occ_k, vid):
		return {"ok": false, "reason": "occupied"}
	_occupancy[occ_k] = vid
	if _reservations != null:
		_reservations.claim(IsleReservationsScript.PREFIX_INDOOR_SEAT + occ_k, vid, 0)
	if k != null and k.get("homes") != null:
		var home_obj: IsleHomeScript = k.homes.get_home(hid)
		if home_obj != null:
			home_obj.set_runtime_occupied_uid(rid, fuid, true)
	return {"ok": true, "occ_key": occ_k}


func release_seat_for_visitor(k: Node, home_id: String, room_id: String, furn_uid: String, slot: int, visitor_id: String, occ_key_override: String = "") -> void:
	## Public 4-tuple indoor seat release API for ephemeral dock tourists (ownership-checked).
	var vid := visitor_id.strip_edges().to_lower()
	var hid := home_id.strip_edges()
	var rid := room_id.strip_edges()
	if rid.is_empty():
		rid = "main"
	var fuid := furn_uid.strip_edges()
	var occ_k := occ_key_override.strip_edges()
	if occ_k.is_empty() and not hid.is_empty() and not fuid.is_empty() and slot >= 0:
		occ_k = occupancy_key(hid, rid, fuid, slot)
	if not occ_k.is_empty() and not vid.is_empty():
		if String(_occupancy.get(occ_k, "")) == vid:
			_occupancy.erase(occ_k)
		if _reservations != null:
			_reservations.release(IsleReservationsScript.PREFIX_INDOOR_SEAT + occ_k, vid)
	if k == null or fuid.is_empty() or hid.is_empty() or k.get("homes") == null:
		return
	if not is_furniture_occupied(hid, rid, fuid):
		var home_obj: IsleHomeScript = k.homes.get_home(hid)
		if home_obj != null:
			home_obj.set_runtime_occupied_uid(rid, fuid, false)


func sync_home_room_occupied_uids(k: Node, home_id: String, room_id: String) -> void:
	if k == null or home_id.is_empty() or room_id.is_empty():
		return
	if k.has_method("_sync_runtime_occupied_uids_for_room"):
		k.call("_sync_runtime_occupied_uids_for_room", room_id, home_id)
	elif k.has_method("get_home_by_id"):
		var h := k.call("get_home_by_id", home_id) as IsleHomeScript
		if h != null:
			h.clear_runtime_occupied_uids(room_id)
			for fuid in get_occupied_uids_in_room(home_id, room_id):
				h.set_runtime_occupied_uid(room_id, fuid, true)
	# Preserve temporary dock tourist 4-tuple seat claims (`tourist_*`) in `_occupancy`.
	if k.has_method("get_home_by_id"):
		var h_t := k.call("get_home_by_id", home_id) as IsleHomeScript
		if h_t != null:
			var prefix := "%s|%s|" % [home_id.strip_edges(), room_id.strip_edges()]
			for ok_v in _occupancy.keys():
				var occ_id := String(_occupancy[ok_v])
				if not occ_id.begins_with("tourist_"):
					continue
				var ok_s := String(ok_v)
				if not ok_s.begins_with(prefix):
					continue
				var rest := ok_s.trim_prefix(prefix)
				var sep := rest.rfind("|")
				if sep > 0:
					var fuid_t := rest.substr(0, sep)
					if not fuid_t.is_empty():
						h_t.set_runtime_occupied_uid(room_id, fuid_t, true)


func sync_all_homes_runtime_occupancy(k: Node) -> void:
	if k == null or k.get("homes") == null:
		return
	for hid in k.homes.list_player_home_ids():
		var h := k.homes.get_home(hid) as IsleHomeScript
		if h == null:
			continue
		for rid_v in h.rooms.keys():
			sync_home_room_occupied_uids(k, hid, String(rid_v))
	# Explicitly preserve all temporary tourist (`tourist_*`) 4-tuple claims in `_occupancy`
	# and ensure their corresponding room furniture remains marked runtime-occupied.
	for ok_v in _occupancy.keys():
		var occ_id := String(_occupancy[ok_v])
		if not occ_id.begins_with("tourist_"):
			continue
		var parts := String(ok_v).split("|")
		if parts.size() < 4:
			continue
		var t_hid := parts[0]
		var t_rid := parts[1]
		var t_fuid := parts[2]
		if t_hid.is_empty() or t_rid.is_empty() or t_fuid.is_empty():
			continue
		var h_occ := k.homes.get_home(t_hid) as IsleHomeScript
		if h_occ != null and h_occ.rooms.has(t_rid):
			h_occ.set_runtime_occupied_uid(t_rid, t_fuid, true)


# =============================================================================
# Pure-Data Room Walk & Furniture Seat Geometry (Zero 3D Stage Required!)
# =============================================================================
func get_or_build_room_walk_bundle(k: Node, home_id: String, room_id: String) -> Dictionary:
	var hid := home_id.strip_edges()
	var rid := room_id.strip_edges()
	if k == null or not k.has_method("get_home_by_id"):
		return {}
	var h := k.call("get_home_by_id", hid) as IsleHomeScript
	if h == null or not h.get_unlocked_rooms().has(rid):
		return {}
	var items: Array = (h.rooms.get(rid, {}) as Dictionary).get("items", []) as Array
	var rev_i := int(h.renovation.blueprint_rev) if h.renovation != null else 0
	var sig := "%d|%d|%s|%d|%s" % [h.stage, rev_i, rid, items.size(), JSON.stringify(items)]
	var ck := _room_cache_key(hid, rid)
	if _walk_cache.has(ck):
		var cached := _walk_cache[ck] as Dictionary
		if String(cached.get("sig", "")) == sig:
			return cached
	var spec: Dictionary = h.get_room_spec(rid)
	var mask: Dictionary = IsleInteriorSpecsScript.build_mask_info(spec)
	var walk_obj := IsleInteriorWalkScript.new()
	walk_obj.rebuild(mask, items, k.get("db"))
	var bundle := {"sig": sig, "walk": walk_obj, "spec": spec, "mask": mask}
	_walk_cache[ck] = bundle
	return bundle


func get_or_build_room_walk(k: Node, home_id: String, room_id: String) -> IsleInteriorWalkScript:
	var b := get_or_build_room_walk_bundle(k, home_id, room_id)
	return b.get("walk", null) as IsleInteriorWalkScript


static func _resolve_catalog(k: Node) -> ValleyCatalog:
	if k == null:
		return null
	if k.get("_interior_stage") != null and k._interior_stage.get("catalog") != null:
		return k._interior_stage.catalog as ValleyCatalog
	if k.get("game") != null and k.game.get("catalog") != null:
		return k.game.get("catalog") as ValleyCatalog
	if k.get("world_props") != null and k.world_props.get("catalog") != null:
		return k.world_props.catalog as ValleyCatalog
	return null


static func compute_item_local_pos(
	item: Dictionary,
	db: Variant,
	spec: Dictionary,
	all_items: Array = [],
	catalog: ValleyCatalog = null
) -> Vector3:
	var iid := String(item.get("id", ""))
	var rot := int(item.get("rot", 0))
	var x2 := int(item.get("x2", 0))
	var z2 := int(item.get("z2", 0))
	var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
	var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
	var pos := IsleRoomLayoutScript.cell_to_world_center(x2, z2, fp)
	if layer == "rug":
		pos.y = 0.015
	elif layer == "wall" and not spec.is_empty():
		pos = IsleRoomLayoutScript.compute_wall_world_pos(x2, z2, fp, spec, rot)
	elif layer == "surface" and not all_items.is_empty():
		var uid := String(item.get("uid", ""))
		var cand_r := Rect2i(x2, z2, fp.x, fp.y)
		var fallback_y := -1.0
		for host_v in all_items:
			if not (host_v is Dictionary):
				continue
			var hd := host_v as Dictionary
			if String(hd.get("uid", "")) == uid:
				continue
			var hid_s := String(hd.get("id", ""))
			if not IsleRoomLayoutScript.item_is_table_host(hid_s, db):
				continue
			var hfp := IsleRoomLayoutScript.get_item_footprint(hid_s, db, int(hd.get("rot", 0)))
			var hrect := Rect2i(int(hd.get("x2", 0)), int(hd.get("z2", 0)), hfp.x, hfp.y)
			var hsy := IsleRoomLayoutScript.get_table_surface_y(hid_s, db, catalog) * INDOOR_FURN_SCALE
			if hrect.encloses(cand_r):
				pos.y = hsy
				fallback_y = -1.0
				break
			if fallback_y < 0.0 and hrect.intersects(cand_r):
				fallback_y = hsy
		if pos.y <= 0.0 and fallback_y > 0.0:
			pos.y = fallback_y
	return pos


static func get_item_slot_indices(db: Variant, catalog: ValleyCatalog, item: Dictionary) -> Array[int]:
	var iid := String(item.get("id", ""))
	var out: Array[int] = []
	if catalog != null and db != null:
		var bid := String(db.get_item(iid).get("block_id", ""))
		if bid.is_empty() or not catalog.has_block(bid):
			var upg: Dictionary = IsleSeatingScript.Forge.CURATED_CATALOG_UPGRADES.get(iid, {})
			bid = String(upg.get("bid", ""))
		if not bid.is_empty() and catalog.has_block(bid):
			var block: Dictionary = catalog.get_block(bid)
			var sockets: Array = IsleSeatingScript.effective_sockets(String(block.get("id", bid)), iid, block.get("sockets", []))
			for i in range(sockets.size()):
				var sk := sockets[i] as Dictionary
				if String(sk.get("type", "")) in ["seat", "sleep"]:
					out.append(i)
	if out.is_empty():
		var cnt := int(MULTI_SLOT_ITEMS_FALLBACK.get(iid, 1))
		for i in range(maxi(1, cnt)):
			out.append(i)
	return out


static func resolve_furniture_seat_pure(
	db: Variant,
	catalog: ValleyCatalog,
	home_id: String,
	room_id: String,
	item: Dictionary,
	hint: Vector3,
	preferred_slot: int = -1,
	is_bed: bool = false,
	spec: Dictionary = {},
	all_items: Array = []
) -> Dictionary:
	var iid := String(item.get("id", ""))
	var uid := String(item.get("uid", ""))
	var rot := float(item.get("rot", 0))
	var world_pos := item.get("world_pos", Vector3.INF) as Vector3
	if not world_pos.is_finite():
		world_pos = compute_item_local_pos(item, db, spec, all_items, catalog)
	var seat: Dictionary = IsleSeatingScript.resolve(db, catalog, iid, uid, world_pos, rot, hint, preferred_slot, INDOOR_FURN_SCALE)
	if preferred_slot >= 0 and int(seat.get("slot", -1)) != preferred_slot:
		# Headless / fallback multi-slot handling when catalog sockets were absent
		var valid_slots := get_item_slot_indices(db, catalog, item)
		if valid_slots.has(preferred_slot):
			seat["slot"] = preferred_slot
			seat["socket_uid"] = "%s:%d" % [uid, preferred_slot]
	if is_bed:
		var center := world_pos
		center.y = (seat.get("anchor_pos", world_pos) as Vector3).y
		seat["anchor_pos"] = center
		if iid == "camp_cot":
			seat["facing_deg"] = rot + (90.0 if int(seat.get("slot", 0)) == 0 else -90.0)
	seat["uid"] = uid
	seat["home_id"] = home_id
	seat["room_id"] = room_id
	seat["is_bed"] = is_bed
	return seat


func _is_slot_occupied_externally(k: Node, cid: String, home_id: String, room_id: String, furn_uid: String, slot: int) -> bool:
	var key := cid.strip_edges().to_lower()
	# 1. Check authoritative 4-tuple occupancy table
	var occ := get_slot_occupant(home_id, room_id, furn_uid, slot)
	if not occ.is_empty() and occ != key:
		return true
	# 2. Check persisted bed occupancy on any other resident
	if k != null and k.get("residents") != null:
		for other_cid in k.residents.list_resident_ids():
			var oc := String(other_cid).strip_edges().to_lower()
			if oc == key:
				continue
			var ost: Variant = k.residents.get_resident(oc)
			if ost == null or ost.body == null or ost.body.mode == "awake" or ost.body.bed.is_empty():
				continue
			var b: Dictionary = ost.body.bed
			var b_hid := String(b.get("home_id", ost.home_id)).strip_edges()
			if b_hid == home_id and String(b.get("room", "")) == room_id and String(b.get("uid", "")) == furn_uid and int(b.get("slot", 0)) == slot:
				return true
	# 3. Check on-stage legacy Clover / NPC / Harbor peer occupancy if this room is currently mounted
	if k != null and k.has_method("is_interior_active") and bool(k.call("is_interior_active")):
		var stg: Variant = k.get("_interior_stage")
		if stg != null and is_instance_valid(stg) and home_id_from_site_id(String(stg.site_id)) == home_id and String(stg.room_id) == room_id:
			var sock_uid := "%s:%d" % [furn_uid, slot]
			if key != "clover" and k.get("player_actor") != null and is_instance_valid(k.player_actor) and k.player_actor.visible and String(k.player_actor.occupied_socket_uid) == sock_uid:
				return true
			if k.has_method("_is_indoor_socket_occupied_by_harbor_peer") and bool(k.call("_is_indoor_socket_occupied_by_harbor_peer", furn_uid, slot)):
				return true
			if stg._indoor_npc_actors is Dictionary:
				for nid_v in stg._indoor_npc_actors.keys():
					if String(nid_v).strip_edges().to_lower() == key:
						continue
					var na := stg._indoor_npc_actors[nid_v] as ValleyResidentActor
					if na != null and is_instance_valid(na) and na.visible and String(na.occupied_socket_uid) == sock_uid:
						return true
	return false


func resolve_free_seat_in_home(
	k: Node,
	cid: String,
	home_id: String,
	room_id: String,
	item: Dictionary,
	hint: Vector3,
	preferred_slot: int = -1,
	is_bed: bool = false
) -> Dictionary:
	var hid := home_id.strip_edges()
	var rid := room_id.strip_edges()
	var fuid := String(item.get("uid", ""))
	if fuid.is_empty():
		return {"ok": false, "reason": "missing_furniture"}
	var cat := _resolve_catalog(k)
	var db: Variant = k.get("db") if k != null else null
	var bundle := get_or_build_room_walk_bundle(k, hid, rid)
	var spec: Dictionary = bundle.get("spec", {}) as Dictionary
	var h := k.call("get_home_by_id", hid) as IsleHomeScript if (k != null and k.has_method("get_home_by_id")) else null
	var all_items: Array = (h.rooms.get(rid, {}) as Dictionary).get("items", []) as Array if (h != null and h.rooms.has(rid)) else []
	var valid_slots := get_item_slot_indices(db, cat, item)
	var fail_reason := "bed_occupied" if is_bed else "seat_occupied"

	if preferred_slot >= 0:
		if not valid_slots.has(preferred_slot):
			return {"ok": false, "reason": "invalid_slot"}
		if _is_slot_occupied_externally(k, cid, hid, rid, fuid, preferred_slot):
			return {"ok": false, "reason": fail_reason}
		var s_pref := resolve_furniture_seat_pure(db, cat, hid, rid, item, hint, preferred_slot, is_bed, spec, all_items)
		return {"ok": true, "seat": s_pref}

	# First try natural nearest slot from Seating.resolve
	var nat := resolve_furniture_seat_pure(db, cat, hid, rid, item, hint, -1, is_bed, spec, all_items)
	var nat_slot := int(nat.get("slot", 0))
	if not _is_slot_occupied_externally(k, cid, hid, rid, fuid, nat_slot):
		return {"ok": true, "seat": nat}

	# Otherwise scan all remaining slots on this furniture piece
	var best_s: Dictionary = {}
	var best_d := INF
	for sl in valid_slots:
		if sl == nat_slot:
			continue
		if _is_slot_occupied_externally(k, cid, hid, rid, fuid, sl):
			continue
		var cand := resolve_furniture_seat_pure(db, cat, hid, rid, item, hint, sl, is_bed, spec, all_items)
		var ap: Vector3 = cand.get("anchor_pos", Vector3.ZERO) as Vector3
		var d2 := Vector2(ap.x - hint.x, ap.z - hint.z).length_squared()
		if d2 < best_d:
			best_d = d2
			best_s = cand
	if best_s.is_empty():
		return {"ok": false, "reason": fail_reason}
	return {"ok": true, "seat": best_s}


# =============================================================================
# Clover Stage Sync Helpers
# =============================================================================
func register_clover_in_stage(
	k: Node,
	home_id: String,
	room_id: String,
	local_pos: Vector3,
	facing_xz: Vector2 = Vector2(0.0, -1.0),
	outdoor_return: Vector3 = Vector3.INF
) -> void:
	var hid := home_id.strip_edges()
	var rid := room_id.strip_edges()
	var prev: Dictionary = _presence.get("clover", {}) as Dictionary
	var ret_pos := outdoor_return
	if not ret_pos.is_finite():
		ret_pos = prev.get("outdoor_return_pos", Vector3.INF) as Vector3
	var entry_dc := Vector2i(-1, -1)
	if String(prev.get("home_id", "")) == hid and prev.get("entry_door_cell") is Vector2i and (prev["entry_door_cell"] as Vector2i).x >= 0:
		entry_dc = prev["entry_door_cell"] as Vector2i
	elif k != null and k.has_method("get_home_door_cell"):
		entry_dc = k.call("get_home_door_cell", hid) as Vector2i
	var same_room := String(prev.get("home_id", "")) == hid and String(prev.get("room_id", "")) == rid
	_presence["clover"] = {
		"cid": "clover",
		"site_id": canonical_home_site_id(hid),
		"home_id": hid,
		"room_id": rid,
		"local_pos": local_pos,
		"stand_pos": local_pos,
		"facing_xz": facing_xz.normalized() if facing_xz.length_squared() > 0.001 else Vector2(0.0, -1.0),
		"activity": String(prev.get("activity", "")) if same_room else "",
		"book_source": String(prev.get("book_source", "")) if same_room else "",
		"seat": (prev.get("seat", {}) as Dictionary).duplicate(true) if same_room else {},
		"waypoints": [],
		"wp_idx": 0,
		"speed_mps": DEFAULT_WALK_SPEED_MPS,
		"pending_arrival": {},
		"outdoor_return_pos": ret_pos,
		"entry_door_cell": entry_dc,
	}
	if k != null and k.has_method("_ensure_resident_runtime"):
		k.call("_ensure_resident_runtime", "clover")["location"] = "indoors"


func unregister_clover(k: Node) -> void:
	release_slots_for(k, "clover")
	_presence.erase("clover")
	if k != null and k.has_method("_ensure_resident_runtime"):
		k.call("_ensure_resident_runtime", "clover")["location"] = "outdoors"


func sync_clover_from_stage(k: Node) -> void:
	if k == null or not k.has_method("is_interior_active") or not bool(k.call("is_interior_active")):
		return
	var stg: Variant = k.get("_interior_stage")
	if stg == null or not is_instance_valid(stg) or not is_player_home_site(String(stg.site_id)):
		return
	var stage_hid := home_id_from_site_id(String(stg.site_id))
	var stage_rid := String(stg.room_id)
	if not is_in_room("clover", stage_hid, stage_rid):
		return
	if k.player_actor == null or not is_instance_valid(k.player_actor) or not k.player_actor.visible:
		return
	var rec := _presence["clover"] as Dictionary
	if bool(k.get("_indoor_seated")) and (rec.get("seat", {}) as Dictionary).has("anchor_pos"):
		rec["local_pos"] = (rec["seat"] as Dictionary).get("anchor_pos", k.player_actor.current_anchor_pos) as Vector3
	else:
		rec["local_pos"] = k.player_actor.current_anchor_pos
	if k.player_controller != null and k.player_controller.get("motor") != null:
		var fxz: Vector2 = k.player_controller.motor.facing_xz
		if fxz.length_squared() > 0.001:
			rec["facing_xz"] = fxz.normalized()
	if bool(k.get("_indoor_seated")):
		rec["stand_pos"] = k.get("_indoor_stand_pos") as Vector3
		var seat_uid := String(k.get("_indoor_seat_uid"))
		if not seat_uid.is_empty() and (rec["seat"] as Dictionary).is_empty():
			var sock := String(k.player_actor.occupied_socket_uid)
			var sl := int(sock.get_slice(":", 1)) if sock.contains(":") else 0
			rec["seat"] = {
				"home_id": stage_hid,
				"room_id": stage_rid,
				"uid": seat_uid,
				"slot": sl,
				"socket_uid": "%s:%d" % [seat_uid, sl],
				"anchor_pos": k.player_actor.current_anchor_pos,
				"facing_deg": float(k.player_actor.seat_facing_deg),
				"stand_front_pos": k.get("_indoor_stand_pos") as Vector3,
				"is_bed": bool(k.player_actor.get_meta("resting_on_bed", false)),
			}
			claim_slot(k, "clover", stage_hid, stage_rid, seat_uid, sl)
	else:
		if not (rec["seat"] as Dictionary).is_empty():
			rec["seat"] = {}
			release_slots_for(k, "clover")
		rec["stand_pos"] = k.player_actor.current_anchor_pos
	if k.get("hero_life") != null and not String(k.hero_life.activity).is_empty():
		rec["activity"] = String(k.hero_life.activity)
		rec["book_source"] = String(k.hero_life.book_source)
	elif k.get("villagers") != null and k.villagers.life != null and String(k.villagers.life.mode) != "awake":
		rec["activity"] = String(k.villagers.life.mode)
	elif not bool(k.get("_indoor_seated")):
		if String(rec.get("activity", "")) in ["sit", "sleep", "rest", "take_book", "put_book"]:
			rec["activity"] = ""
			if k.get("hero_life") == null or String(k.hero_life.book_source).is_empty():
				rec["book_source"] = ""
		elif String(rec.get("activity", "")) == "read" and k.get("player_controller") != null and bool(k.player_controller.is_moving()) and (k.get("hero_life") == null or (String(k.hero_life.activity).is_empty() and String(k.hero_life.book_source).is_empty())):
			rec["activity"] = ""
			rec["book_source"] = ""
			if k.player_actor.active_activity_posture == "reading":
				k.player_actor.clear_activity_posture()
			if String(k.player_actor.active_bubble_info.get("emote", "")) == "book":
				k.player_actor.clear_pixel_bubble()
			if String(k.player_actor.equipped_prop_id) == "book":
				k.player_actor.unequip_handheld_prop(false)
			if k.has_method("_sync_player_handheld_prop"):
				k.call("_sync_player_handheld_prop")
		elif String(rec.get("activity", "")) != "read" and not String(rec.get("book_source", "")).is_empty() and (k.get("hero_life") == null or String(k.hero_life.book_source).is_empty()):
			rec["book_source"] = ""
	_presence["clover"] = rec


func _find_non_overlapping_indoor_spawn(walk_obj: IsleInteriorWalkScript, home_id: String, room_id: String, base_pos: Vector3, exclude_cid: String) -> Vector3:
	var base := walk_obj.clamp_to_nearest_walkable(base_pos) if walk_obj != null else base_pos
	var others: Array[Vector3] = []
	for oc in list_residents_in_room(home_id, room_id):
		if oc == exclude_cid:
			continue
		var op := (_presence[oc] as Dictionary).get("local_pos", Vector3.ZERO) as Vector3
		others.append(op)
	if others.is_empty():
		return base
	var offsets: Array[Vector3] = [
		Vector3.ZERO,
		Vector3(0.95, 0.0, 0.0), Vector3(-0.95, 0.0, 0.0),
		Vector3(0.0, 0.0, -0.95), Vector3(0.0, 0.0, 0.95),
		Vector3(0.95, 0.0, -0.95), Vector3(-0.95, 0.0, -0.95),
		Vector3(1.5, 0.0, 0.0), Vector3(-1.5, 0.0, 0.0),
	]
	for off in offsets:
		var cand := base + off
		if walk_obj != null and not walk_obj.is_point_walkable(cand.x, cand.z, 0.22):
			continue
		var clear := true
		for op in others:
			if Vector2(cand.x - op.x, cand.z - op.z).length() < 0.72:
				clear = false
				break
		if clear:
			return cand
	return base


# =============================================================================
# Indoor Lifecycle Operations (All Playable Residents, On-Stage & Off-Stage)
# =============================================================================
static func _is_travel_away(k: Node) -> bool:
	if k == null:
		return false
	return (k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))) or (k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")))


static func _is_stay_behind(k: Node, cid: String) -> bool:
	if not _is_travel_away(k):
		return false
	if k.has_method("is_traveling_resident"):
		return not bool(k.call("is_traveling_resident", cid))
	return cid.strip_edges().to_lower() != "clover"


static func _main_tile_map(k: Node) -> Variant:
	if k == null:
		return null
	if k.has_method("get_main_tile_map"):
		return k.call("get_main_tile_map")
	return k.get("tile_map")


static func _main_session(k: Node) -> Variant:
	if k == null:
		return null
	if k.has_method("get_main_session"):
		return k.call("get_main_session")
	return k.get("session")


static func _stage_follows_resident(k: Node, cid: String) -> bool:
	## R3-P0-2 / R3-P1-1 / Phase 5B: Single symmetric stage-following rule for ALL residents (including `"clover"`).
	## NEVER mounts or unmounts the travel scene's stage while Harbor / Home Visit is active!
	if k == null or _is_travel_away(k):
		return false
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		return false
	var ctl := String(k.get("controlled_cid")).strip_edges().to_lower()
	var view := String(k.get("view_cid")).strip_edges().to_lower()
	var explicit_ctl := (not ctl.is_empty()) and (
		ctl != "clover"
		or (k.has_method("has_explicit_player_control") and bool(k.call("has_explicit_player_control", ctl)))
	)
	if explicit_ctl:
		if ctl == key:
			return view.is_empty() or view == key or (
				k.has_method("is_resident_on_active_stage") and bool(k.call("is_resident_on_active_stage", ctl))
			)
		# Another resident moving while player explicitly controls `ctl`:
		# follow `view == key` when outdoors (`not is_interior_active()`) so spectating an outdoor
		# resident follows them indoors seamlessly (R4-P1-1), OR when the active stage already
		# shows `key` (and NOT `ctl`).
		if view == key:
			var stg_active := k.has_method("is_interior_active") and bool(k.call("is_interior_active"))
			if not stg_active:
				return true
			var key_on_stg := k.has_method("is_resident_on_active_stage") and bool(k.call("is_resident_on_active_stage", key))
			var ctl_on_stg := k.has_method("is_resident_on_active_stage") and bool(k.call("is_resident_on_active_stage", ctl))
			if key_on_stg and not ctl_on_stg:
				return true
		return false
	# Hands-off (`controlled_cid == ""`) or boot-default non-held click target:
	# stage strictly follows `view_cid` (and NEVER hijacks free camera `view_cid == ""`).
	return view == key


static func stage_follows_resident(k: Node, cid: String) -> bool:
	return _stage_follows_resident(k, cid)


func enter_home_for(
	k: Node,
	cid: String,
	home_id: String,
	room_id: String = "main",
	entry: String = "front",
	skip_stage_mount: bool = false
) -> Dictionary:
	if k == null or k.get("homes") == null:
		return {"ok": false, "reason": "not_ready"}
	var key := cid.strip_edges().to_lower()
	if not bool(k.call("is_playable_resident", key)):
		return {"ok": false, "reason": "unknown_resident"}
	var hid := home_id.strip_edges()
	if hid.is_empty():
		hid = String(k.call("get_resident_home_id", key)).strip_edges()
	if hid.is_empty():
		hid = IsleHomesStoreScript.HERO_HOME_ID
	if not k.homes.has_home(hid):
		return {"ok": false, "reason": "unknown_home"}
	var hent: Dictionary = k.homes.get_home_entry(hid)
	if String(hent.get("kind", "")) != "player_home":
		return {"ok": false, "reason": "not_player_home"}
	var target_h := k.homes.get_home(hid) as IsleHomeScript
	if target_h == null:
		return {"ok": false, "reason": "unknown_home"}
	var door_c: Vector2i = k.call("get_home_door_cell", hid) as Vector2i
	if door_c.x < 0:
		return {"ok": false, "reason": "home_not_built"}
	var rid := room_id.strip_edges()
	if rid.is_empty():
		rid = "main"
	if not target_h.get_unlocked_rooms().has(rid):
		return {"ok": false, "reason": "room_locked"}

	# Already indoors?
	if _presence.has(key):
		var cur := _presence[key] as Dictionary
		if String(cur.get("home_id", "")) == hid:
			if String(cur.get("room_id", "")) == rid:
				return {
					"ok": true,
					"already_here": true,
					"char_id": key,
					"home_id": hid,
					"site_id": canonical_home_site_id(hid),
					"room_id": rid,
					"local_pos": cur.get("local_pos", Vector3.ZERO),
				}
			return switch_room_for(k, key, rid, entry)
		# Switching directly from one house to another
		exit_home_for(k, key, true)

	var decor_open: bool = k.get("ui_root") != null and bool(k.ui_root.is_modal_open("decor_ui"))
	var away_island: bool = k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island"))
	var follow_stage: bool = (not skip_stage_mount) and (not decor_open) and (not away_island) and _stage_follows_resident(k, key)

	# Clover enters through the primary stage entrypoint ONLY when stage follows Clover
	if key == "clover" and follow_stage:
		return k.enter_player_home(rid, hid)

	# Cancel any outdoor movement / swim / fishing / cabin / legacy visit state for this resident
	if k.player_controller != null:
		k.player_controller.cancel_resident_walk(key, true, "enter_home")
	if k.has_method("_force_land_resident_swim_for"):
		k.call("_force_land_resident_swim_for", key)
	if k.get("fishing") != null and k.fishing.has_method("is_resident_casting") and bool(k.fishing.call("is_resident_casting", key)):
		k.call("cancel_resident_cast", key)
	if k.get("autonomy") != null:
		if k.autonomy.has_method("_release_seat_booking_for"):
			k.autonomy.call("_release_seat_booking_for", key, true, k.world_props, k.tile_map)
		if key == IsleVillagersScript.MANAGER_ID:
			if k.autonomy.is_partner_in_cabin(key):
				k.autonomy.emerge_partner_from_cabin(key, k.world_props, 0.0)
			if k.autonomy.has_method("set_partner_visiting_home") and bool(k.autonomy.is_partner_visiting_home(key)):
				k.autonomy.set_partner_visiting_home(key, false, k.world_props)

	var stay_behind := _is_stay_behind(k, key)
	var main_tm: Variant = _main_tile_map(k)
	var out_return: Vector3 = main_tm.cell_center_world(door_c.x, door_c.y) if main_tm != null else Vector3.ZERO
	if stay_behind:
		var sb_act: Variant = k.call("get_stay_behind_actor", key) if k.has_method("get_stay_behind_actor") else null
		if sb_act != null and is_instance_valid(sb_act):
			out_return = sb_act.current_anchor_pos
	elif key == "clover":
		if k.player_actor != null and is_instance_valid(k.player_actor):
			out_return = k.player_actor.current_anchor_pos
			if not (k.is_interior_active() and is_player_home_site(String(k._interior_stage.site_id)) and home_id_from_site_id(String(k._interior_stage.site_id)) == hid and String(k._interior_stage.room_id) == rid):
				k.player_actor.visible = false
	else:
		var out_act: Variant = k._outdoor_resident_actor(key) if k.has_method("_outdoor_resident_actor") else null
		if out_act != null and is_instance_valid(out_act):
			out_return = out_act.current_anchor_pos
			out_act.visible = false
			out_act.clear_pixel_bubble()

	var bundle := get_or_build_room_walk_bundle(k, hid, rid)
	var spec: Dictionary = bundle.get("spec", target_h.get_room_spec(rid)) as Dictionary
	var mask: Dictionary = bundle.get("mask", IsleInteriorSpecsScript.build_mask_info(spec)) as Dictionary
	var walk_obj := bundle.get("walk", null) as IsleInteriorWalkScript
	var sp := IsleInteriorSpecsScript.get_spawn_pos(spec, mask, entry)
	sp = _find_non_overlapping_indoor_spawn(walk_obj, hid, rid, sp, key)
	var face := Vector2(0.0, -1.0) if entry == "front" else Vector2(0.0, 1.0)
	var site_s := canonical_home_site_id(hid)

	_presence[key] = {
		"cid": key,
		"site_id": site_s,
		"home_id": hid,
		"room_id": rid,
		"local_pos": sp,
		"stand_pos": sp,
		"facing_xz": face,
		"activity": "",
		"book_source": "",
		"seat": {},
		"waypoints": [],
		"wp_idx": 0,
		"speed_mps": DEFAULT_WALK_SPEED_MPS,
		"pending_arrival": {},
		"outdoor_return_pos": out_return,
		"entry_door_cell": door_c,
	}
	if k.has_method("_ensure_resident_runtime"):
		k.call("_ensure_resident_runtime", key)["location"] = "indoors"
	if key == "clover" and not stay_behind:
		if k.get("hero_life") != null and not String(k.hero_life.book_source).is_empty():
			k.hero_life.book_source = ""
		if k.player_actor != null and is_instance_valid(k.player_actor) and String(k.player_actor.equipped_prop_id) == "book":
			k.player_actor.unequip_handheld_prop(false)
		if k.has_method("_sync_player_handheld_prop"):
			k.call("_sync_player_handheld_prop")

	# Materialize / follow stage symmetrically for ALL residents when stage follows `key`!
	var stg_after: Variant = k.get("_interior_stage")
	var stage_is_target := k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg_after != null and is_instance_valid(stg_after) and String(stg_after.site_id) == site_s and String(stg_after.room_id) == rid
	if follow_stage and not stage_is_target and k.has_method("_mount_stage_for_view"):
		k.call("_mount_stage_for_view", hid, rid)
	elif stage_is_target:
		sync_stage_residents(k)
		if k.has_method("_sync_resident_bindings_after_actor_change"):
			k.call("_sync_resident_bindings_after_actor_change", true)
	elif not skip_stage_mount and String(k.get("view_cid")).strip_edges().to_lower() == key:
		var ctl_stay_en := String(k.get("controlled_cid")).strip_edges().to_lower()
		if not ctl_stay_en.is_empty() and ctl_stay_en != key and k.has_method("_is_resident_viewable") and bool(k.call("_is_resident_viewable", ctl_stay_en)):
			k.set("view_cid", ctl_stay_en)
		else:
			k.set("view_cid", "")
		if k.has_method("_sync_resident_bindings_after_actor_change"):
			k.call("_sync_resident_bindings_after_actor_change", true)
	if k.get("_resident_team") != null and String(k._resident_team.leader) == key and String(k._resident_team.helper) != key:
		k._resident_team.on_leader_enter_home(k, key, hid, rid)
	return {
		"ok": true,
		"char_id": key,
		"home_id": hid,
		"site_id": site_s,
		"room_id": rid,
		"local_pos": sp,
	}


func switch_room_for(k: Node, cid: String, new_room_id: String, entry: String = "") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return {"ok": false, "reason": "not_indoors"}
	var rec := _presence[key] as Dictionary
	var hid := String(rec.get("home_id", ""))
	var old_rid := String(rec.get("room_id", "main"))
	var rid := new_room_id.strip_edges()
	if rid.is_empty():
		return {"ok": false, "reason": "invalid_params"}
	var target_h := k.call("get_home_by_id", hid) as IsleHomeScript if (k != null and k.has_method("get_home_by_id")) else null
	if target_h == null:
		return {"ok": false, "reason": "unknown_home"}
	if not target_h.get_unlocked_rooms().has(rid):
		return {"ok": false, "reason": "room_locked"}
	if old_rid == rid:
		return {
			"ok": true,
			"char_id": key,
			"home_id": hid,
			"site_id": canonical_home_site_id(hid),
			"room_id": rid,
			"local_pos": rec.get("local_pos", Vector3.ZERO),
		}
	var path: Array[String] = target_h.find_room_path(old_rid, rid)
	if path.size() < 2:
		return {"ok": false, "reason": "not_connected"}

	# Refuse room switch while actively sleeping/resting unless woken first
	var bd: Variant = k.call("get_resident_body", key) if (k != null and k.has_method("get_resident_body")) else null
	if bd != null and String(bd.mode) != "awake":
		return {"ok": false, "reason": "resting"}

	# Resolve entry direction from the connecting doorway link in the previous step
	var eff_entry := entry.strip_edges()
	if eff_entry.is_empty():
		var prev_room := path[path.size() - 2]
		var prev_spec: Dictionary = target_h.get_room_spec(prev_room)
		for lk_v in (prev_spec.get("links", []) as Array):
			if lk_v is Dictionary and String((lk_v as Dictionary).get("target_room", "")) == rid:
				eff_entry = String((lk_v as Dictionary).get("entry", "front"))
				break
		if eff_entry.is_empty():
			eff_entry = "front"

	# Release any seat/bed held in old room
	stand_up_for(k, key, true)

	# If Clover is on stage in old_rid AND stage follows Clover, delegate room transition to kernel
	var stg: Variant = k.get("_interior_stage")
	var stage_on_old := k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_instance_valid(stg) and String(stg.site_id) == canonical_home_site_id(hid) and String(stg.room_id) == old_rid
	var follow_stage := _stage_follows_resident(k, key)
	if key == "clover" and stage_on_old and follow_stage:
		return k.switch_interior_room(rid, eff_entry)

	var bundle := get_or_build_room_walk_bundle(k, hid, rid)
	var spec: Dictionary = bundle.get("spec", target_h.get_room_spec(rid)) as Dictionary
	var mask: Dictionary = bundle.get("mask", IsleInteriorSpecsScript.build_mask_info(spec)) as Dictionary
	var walk_obj := bundle.get("walk", null) as IsleInteriorWalkScript
	var sp := IsleInteriorSpecsScript.get_spawn_pos(spec, mask, eff_entry)
	sp = _find_non_overlapping_indoor_spawn(walk_obj, hid, rid, sp, key)

	rec = _presence[key] as Dictionary
	rec["room_id"] = rid
	rec["local_pos"] = sp
	rec["stand_pos"] = sp
	rec["facing_xz"] = Vector2(0.0, -1.0) if eff_entry == "front" else Vector2(0.0, 1.0)
	rec["activity"] = ""
	rec["book_source"] = ""
	rec["seat"] = {}
	rec["waypoints"] = []
	rec["wp_idx"] = 0
	rec["pending_arrival"] = {}
	_presence[key] = rec

	if key == "clover" and stage_on_old and not follow_stage:
		k._indoor_seated = false
		k._indoor_seat_room = ""
		k._indoor_seat_uid = ""
		if stg != null and bool(stg.get("player_actor_placed")):
			stg.player_actor_placed = false
			if k.player_controller != null and k.player_controller.has_method("set_interior_walk"):
				k.player_controller.call("set_interior_walk", null)

	# Symmetrically follow `key` into the new room ONLY when stage follows `key`!
	var away_sw := k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island"))
	if follow_stage and not away_sw and (stage_on_old or not (k.has_method("is_interior_active") and bool(k.call("is_interior_active"))) or (stg != null and String(stg.site_id) == canonical_home_site_id(hid))) and k.has_method("_mount_stage_for_view"):
		var cur_v_sw := String(k.get("view_cid")).strip_edges().to_lower()
		if not cur_v_sw.is_empty() and not is_in_room(cur_v_sw, hid, rid):
			k.set("view_cid", key)
		k.call("_mount_stage_for_view", hid, rid)
	elif k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_player_home_site(String(stg.site_id)):
		sync_stage_residents(k)
		if stage_on_old and String(k.get("view_cid")).strip_edges().to_lower() == key:
			var ctl_stay_sw := String(k.get("controlled_cid")).strip_edges().to_lower()
			if not ctl_stay_sw.is_empty() and k.has_method("is_resident_on_active_stage") and bool(k.call("is_resident_on_active_stage", ctl_stay_sw)):
				k.set("view_cid", ctl_stay_sw)
			else:
				k.set("view_cid", "")
		if k.has_method("_sync_resident_bindings_after_actor_change"):
			k.call("_sync_resident_bindings_after_actor_change", true)
	if k.get("_resident_team") != null and String(k._resident_team.leader) == key and String(k._resident_team.helper) != key:
		k._resident_team.on_leader_switch_room(k, key, hid, rid, eff_entry)
	return {
		"ok": true,
		"char_id": key,
		"home_id": hid,
		"site_id": canonical_home_site_id(hid),
		"room_id": rid,
		"local_pos": sp,
	}


func exit_home_for(k: Node, cid: String, skip_stage_exit: bool = false) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return {"ok": false, "reason": "not_indoors"}
	var rec := (_presence[key] as Dictionary).duplicate(true)
	var hid := String(rec.get("home_id", ""))
	var rid := String(rec.get("room_id", "main"))
	var site_s := canonical_home_site_id(hid)

	# If Clover is on stage in this room AND stage follows Clover, use kernel.exit_interior()
	var stg: Variant = k.get("_interior_stage") if k != null else null
	var stage_showing_this := k != null and k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_instance_valid(stg) and String(stg.site_id) == site_s and String(stg.room_id) == rid
	var follow_stage := (not skip_stage_exit) and _stage_follows_resident(k, key)
	if key == "clover" and stage_showing_this and follow_stage:
		return k.exit_interior()

	# Release 4-tuple seat/bed occupancy for ONLY this resident
	release_slots_for(k, key)
	_presence.erase(key)
	if k != null and k.has_method("_ensure_resident_runtime"):
		k.call("_ensure_resident_runtime", key)["location"] = "outdoors"

	# Resolve outdoor landing spot at THIS specific home's front porch (with stagger so residents never stack!)
	var stay_behind_ex := _is_stay_behind(k, key)
	var main_tm_ex: Variant = _main_tile_map(k)
	var door_c: Vector2i = k.call("get_home_door_cell", hid) as Vector2i if (k != null and k.has_method("get_home_door_cell")) else Vector2i(-1, -1)
	var exit_w: Vector3 = rec.get("outdoor_return_pos", Vector3.ZERO) as Vector3
	if door_c.x >= 0 and main_tm_ex != null:
		exit_w = main_tm_ex.cell_center_world(door_c.x, door_c.y)
	if not stay_behind_ex and k != null and k.has_method("_resolve_non_overlapping_outdoor_exit_pos"):
		var avoid: Array[Vector3] = []
		if key != "clover" and k.player_actor != null and is_instance_valid(k.player_actor) and not is_indoors("clover"):
			avoid.append(k.player_actor.current_anchor_pos)
		if k.world_props != null and k.world_props._npc_actors is Dictionary:
			for nid_k in k.world_props._npc_actors.keys():
				var ns := String(nid_k).strip_edges().to_lower()
				if ns == key or is_indoors(ns):
					continue
				var na := k.world_props._npc_actors[nid_k] as ValleyResidentActor
				if na != null and is_instance_valid(na) and na.visible:
					avoid.append(na.current_anchor_pos)
		var safe_w: Vector3 = k.call("_resolve_non_overlapping_outdoor_exit_pos", exit_w, avoid, key) as Vector3
		if safe_w.is_finite():
			exit_w = safe_w

	if stay_behind_ex:
		var sb_ex: Variant = k.call("get_stay_behind_actor", key) if (k != null and k.has_method("get_stay_behind_actor")) else null
		if sb_ex != null and is_instance_valid(sb_ex):
			sb_ex.current_anchor_pos = exit_w
			sb_ex.position = exit_w
			sb_ex.clear_activity_posture()
			sb_ex.clear_pixel_bubble()
			sb_ex.occupied_socket_uid = ""
			sb_ex.set_meta("resting_on_bed", false)
		return {
			"ok": true,
			"char_id": key,
			"home_id": hid,
			"room_id": rid,
			"return_pos": exit_w,
		}

	if key == "clover":
		if k != null and k.get("hero_life") != null:
			if k.hero_life.indoors or not String(k.hero_life.activity).is_empty() or not String(k.hero_life.book_source).is_empty():
				k.hero_life.interrupt(k, false)
				k.hero_life.leave_home = false
			if not String(k.hero_life.book_source).is_empty():
				k.hero_life.book_source = ""
		if k != null and stage_showing_this:
			k._indoor_seated = false
			k._indoor_seat_room = ""
			k._indoor_seat_uid = ""
			if stg != null and bool(stg.get("player_actor_placed")):
				stg.player_actor_placed = false
				if k.player_controller != null and k.player_controller.has_method("set_interior_walk"):
					k.player_controller.call("set_interior_walk", null)
		if k != null and k.player_actor != null and is_instance_valid(k.player_actor):
			if k.player_actor.is_seated_or_seating() or k.player_actor.is_getting_up():
				k.player_actor.stand_up_to(exit_w, true)
			k.player_actor.end_driven_control()
			k.player_actor.occupied_socket_uid = ""
			k.player_actor.set_meta("resting_on_bed", false)
			k.player_actor.current_anchor_pos = exit_w
			k.player_actor.position = exit_w
			k.player_actor.clear_activity_posture()
			k.player_actor.clear_pixel_bubble()
			if String(k.player_actor.equipped_prop_id) == "book":
				k.player_actor.unequip_handheld_prop(false)
			k.player_actor.visible = not (k.has_method("is_interior_active") and bool(k.call("is_interior_active")))
			if k.has_method("_sync_player_handheld_prop"):
				k.call("_sync_player_handheld_prop")
		if k != null and stage_showing_this:
			sync_stage_residents(k)
			if not skip_stage_exit and String(k.get("view_cid")).strip_edges().to_lower() == "clover":
				var ctl_stay_c := String(k.get("controlled_cid")).strip_edges().to_lower()
				if not ctl_stay_c.is_empty() and k.has_method("is_resident_on_active_stage") and bool(k.call("is_resident_on_active_stage", ctl_stay_c)):
					k.set("view_cid", ctl_stay_c)
				else:
					k.set("view_cid", "")
			if k.has_method("_sync_resident_bindings_after_actor_change"):
				k.call("_sync_resident_bindings_after_actor_change", true)
	else:
		if stage_showing_this and stg != null and stg.has_method("remove_indoor_npc"):
			stg.call("remove_indoor_npc", key)
		var out_act: Variant = k._outdoor_resident_actor(key) if (k != null and k.has_method("_outdoor_resident_actor")) else null
		if out_act != null and is_instance_valid(out_act):
			out_act.end_driven_control()
			out_act.clear_activity_posture()
			out_act.clear_pixel_bubble()
			out_act.unequip_handheld_prop(false)
			out_act.current_anchor_pos = exit_w
			out_act.position = exit_w
			out_act.visible = true
		if k != null and stage_showing_this and follow_stage:
			var cur_v_ex := String(k.get("view_cid")).strip_edges().to_lower()
			if not cur_v_ex.is_empty() and is_indoors(cur_v_ex):
				k.set("view_cid", key)
			if k.has_method("_unmount_stage_for_outdoor_view"):
				k.call("_unmount_stage_for_outdoor_view")
		elif k != null and not skip_stage_exit and stage_showing_this and String(k.get("view_cid")).strip_edges().to_lower() == key:
			var ctl_stay_nh := String(k.get("controlled_cid")).strip_edges().to_lower()
			if not ctl_stay_nh.is_empty() and k.has_method("is_resident_on_active_stage") and bool(k.call("is_resident_on_active_stage", ctl_stay_nh)):
				k.set("view_cid", ctl_stay_nh)
			else:
				k.set("view_cid", "")
		if k != null and k.has_method("_sync_resident_bindings_after_actor_change"):
			k.call("_sync_resident_bindings_after_actor_change", true)

	if k != null and k.get("_resident_team") != null and String(k._resident_team.leader) == key and String(k._resident_team.helper) != key:
		k._resident_team.on_leader_exit_home(k, key, hid)
	return {
		"ok": true,
		"char_id": key,
		"home_id": hid,
		"room_id": rid,
		"return_pos": exit_w,
	}


func walk_to_for(k: Node, cid: String, goal_pos: Vector3, pending_arrival: Dictionary = {}) -> Dictionary:
	return walk_in_room_for(k, cid, goal_pos, pending_arrival)


func rest_for(k: Node, cid: String, mode: String = "rest", furn_uid: String = "", slot: int = -1, actor_tag: String = "player") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return {"ok": false, "reason": "not_indoors"}
	var mode_req := mode if mode in ["sleep", "rest"] else "rest"
	var bd: Variant = k.call("get_resident_body", key) if (k != null and k.has_method("get_resident_body")) else null
	if bd == null:
		return {"ok": false, "reason": "not_resident"}
	var sit_r := sit_for(k, key, furn_uid, slot, mode_req, "", true)
	if not bool(sit_r.get("ok", false)):
		return sit_r
	var bed_loc := {
		"home_id": String(sit_r.get("home_id", "")),
		"room": String(sit_r.get("room_id", "main")),
		"uid": String(sit_r.get("uid", "")),
		"slot": int(sit_r.get("slot", 0)),
	}
	var commit_r: Dictionary = {}
	var main_sess: Variant = _main_session(k)
	if main_sess != null and not bool(main_sess.get("read_only")) and not bool(main_sess.get("commit_unknown_locked")):
		commit_r = main_sess.commit_op(actor_tag if not actor_tag.is_empty() else key, "rest", func() -> Dictionary:
			return bd.change_rest(k, mode_req, true, bed_loc, key)
		)
	else:
		commit_r = bd.change_rest(k, mode_req, true, bed_loc, key)
	if not bool(commit_r.get("ok", false)):
		stand_up_for(k, key, true)
		return commit_r
	if not _is_travel_away(k):
		var stg: Variant = k.get("_interior_stage")
		if k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_instance_valid(stg) and String(stg.site_id) == canonical_home_site_id(String(bed_loc["home_id"])) and String(stg.room_id) == String(bed_loc["room"]):
			sync_stage_residents(k)
	commit_r["bed"] = bed_loc
	return commit_r


func walk_in_room_for(k: Node, cid: String, goal_pos: Vector3, pending_arrival: Dictionary = {}) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return {"ok": false, "reason": "not_indoors"}
	var rec := _presence[key] as Dictionary
	var hid := String(rec.get("home_id", ""))
	var rid := String(rec.get("room_id", "main"))
	var walk_obj := get_or_build_room_walk(k, hid, rid)
	if walk_obj == null:
		return {"ok": false, "reason": "room_unavailable"}
	if not (rec.get("seat", {}) as Dictionary).is_empty() or String(rec.get("activity", "")) in ["sit", "read", "sleep", "rest"] or not String(rec.get("book_source", "")).is_empty():
		stand_up_for(k, key, true)
		rec = _presence[key] as Dictionary
	var start_p := rec.get("local_pos", Vector3.ZERO) as Vector3
	var pr := walk_obj.find_path_world(start_p, goal_pos, true)
	if not bool(pr.get("ok", false)):
		return {"ok": false, "reason": "unreachable"}
	var wps: Array[Vector3] = []
	for wp_v in (pr.get("waypoints", []) as Array):
		wps.append(wp_v as Vector3)
	rec["waypoints"] = wps
	rec["wp_idx"] = 0
	rec["activity"] = "walk"
	rec["pending_arrival"] = pending_arrival.duplicate(true)
	_presence[key] = rec
	return {"ok": true, "char_id": key, "waypoints": wps.size()}


func _apply_actor_indoor_visuals(k: Node, act: ValleyResidentActor, rec: Dictionary) -> void:
	if act == null or not is_instance_valid(act):
		return
	var seat: Dictionary = rec.get("seat", {}) as Dictionary
	var act_kind := String(rec.get("activity", ""))
	var cat := _resolve_catalog(k)
	var cid := String(rec.get("cid", ""))
	var bd: Variant = k.call("get_resident_body", cid) if (k != null and k.has_method("get_resident_body")) else null
	var resting_mode := (bd != null and String(bd.mode) != "awake") or (act_kind in ["sleep", "rest"])

	if not seat.is_empty():
		act.sit_at_socket(seat, true)
		act.occupied_socket_uid = String(seat.get("socket_uid", "%s:%d" % [String(seat.get("uid", "")), int(seat.get("slot", 0))]))
		if act_kind == "read":
			act.set_meta("resting_on_bed", false)
			act.set_activity_posture("reading")
			if cat != null:
				act.equip_handheld_prop(cat, "book")
			act.show_pixel_bubble("book", "", 6.0)
		elif resting_mode:
			act.set_meta("resting_on_bed", true)
			act.set_activity_posture("napping")
			act.unequip_handheld_prop(false)
			act.show_pixel_bubble("sleep", "", 8.6)
		else:
			act.set_meta("resting_on_bed", false)
			act.set_activity_posture("sitting")
			var seat_prop := String(rec.get("prop", ""))
			if not seat_prop.is_empty() and cat != null:
				if String(act.equipped_prop_id) != seat_prop:
					act.equip_handheld_prop(cat, seat_prop)
			else:
				act.unequip_handheld_prop(false)
			act.show_pixel_bubble("tea", "", 4.0)
	else:
		var pos := rec.get("local_pos", Vector3.ZERO) as Vector3
		var face := rec.get("facing_xz", Vector2(0.0, 1.0)) as Vector2
		if act.is_seated_or_seating():
			act.stand_up_to(pos, true)
			act.begin_driven_control()
		act.occupied_socket_uid = ""
		act.set_meta("resting_on_bed", false)
		act.current_anchor_pos = pos
		act.position = pos
		act.apply_driven_motion(pos, face.normalized() if face.length_squared() > 0.001 else Vector2(0.0, 1.0), 0.0, 0.0)
		var stand_prop := String(rec.get("prop", ""))
		if act_kind == "read":
			act.set_activity_posture("reading")
			if cat != null:
				act.equip_handheld_prop(cat, "book")
			act.show_pixel_bubble("book", "", 6.0)
		elif resting_mode:
			act.set_activity_posture("napping")
			act.unequip_handheld_prop(false)
			act.show_pixel_bubble("sleep", "", 8.6)
		else:
			if String(act.active_activity_posture) in ["sitting", "reading", "napping"]:
				act.clear_activity_posture()
			if String(act.active_bubble_info.get("emote", "")) in ["book", "tea", "sleep"]:
				act.clear_pixel_bubble()
			if not stand_prop.is_empty() and cat != null:
				if String(act.equipped_prop_id) != stand_prop:
					act.equip_handheld_prop(cat, stand_prop)
			elif String(act.equipped_prop_id) in ["book", "paintbrush", "tea_cup", "coffee_cup", "croissant"]:
				act.unequip_handheld_prop(false)


func clear_indoor_prop_for(k: Node, cid: String) -> void:
	set_indoor_prop_for(k, cid, "")


func set_indoor_prop_for(k: Node, cid: String, prop_id: String, face_xz: Vector2 = Vector2.ZERO) -> void:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return
	var rec := _presence[key] as Dictionary
	var prev_prop := String(rec.get("prop", ""))
	var next_prop := prop_id.strip_edges()
	rec["prop"] = next_prop
	if face_xz.length_squared() > 0.001:
		rec["facing_xz"] = face_xz.normalized()
	_presence[key] = rec
	if k != null and k.has_method("is_interior_active") and bool(k.call("is_interior_active")):
		var stg: Variant = k.get("_interior_stage")
		if stg != null and is_instance_valid(stg) and String(stg.site_id) == canonical_home_site_id(String(rec.get("home_id", ""))) and String(stg.room_id) == String(rec.get("room_id", "")):
			var act: ValleyResidentActor = (k.player_actor if key == "clover" else (stg._indoor_npc_actors.get(key, null) as ValleyResidentActor))
			if act != null and is_instance_valid(act):
				var cat := _resolve_catalog(k)
				if next_prop.is_empty():
					if not prev_prop.is_empty() and String(rec.get("activity", "")) != "read" and String(act.equipped_prop_id) == prev_prop:
						act.unequip_handheld_prop(false)
				elif cat != null and String(act.equipped_prop_id) != next_prop:
					act.equip_handheld_prop(cat, next_prop)


func sit_for(
	k: Node,
	cid: String,
	furn_uid: String = "",
	slot: int = -1,
	activity_kind: String = "sit",
	book_uid: String = "",
	is_bed: bool = false
) -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return {"ok": false, "reason": "not_indoors"}
	var rec := _presence[key] as Dictionary
	var hid := String(rec.get("home_id", ""))
	var rid := String(rec.get("room_id", "main"))
	var target_h := k.call("get_home_by_id", hid) as IsleHomeScript if (k != null and k.has_method("get_home_by_id")) else null
	if target_h == null or not target_h.rooms.has(rid):
		return {"ok": false, "reason": "room_unavailable"}
	var db: Variant = k.get("db")
	var items: Array = (target_h.rooms[rid] as Dictionary).get("items", []) as Array
	var cur_pos := rec.get("local_pos", Vector3.ZERO) as Vector3
	var bundle := get_or_build_room_walk_bundle(k, hid, rid)
	var spec: Dictionary = bundle.get("spec", {}) as Dictionary
	var walk_obj := bundle.get("walk", null) as IsleInteriorWalkScript
	var cat := _resolve_catalog(k)

	var need_tag := "bed" if is_bed else "seat"
	var chosen_item: Dictionary = {}
	var resolved_seat: Dictionary = {}
	var last_fail := "missing_furniture"

	if not furn_uid.strip_edges().is_empty():
		var fuid_req := furn_uid.strip_edges()
		for it_v in items:
			if it_v is Dictionary and String((it_v as Dictionary).get("uid", "")) == fuid_req:
				chosen_item = it_v as Dictionary
				break
		if chosen_item.is_empty():
			return {"ok": false, "reason": "missing_furniture"}
		var iid_chk := String(chosen_item.get("id", ""))
		if db != null and not db.item_has_tag(iid_chk, need_tag):
			return {"ok": false, "reason": "not_bed" if is_bed else "not_seat"}
		var sr := resolve_free_seat_in_home(k, key, hid, rid, chosen_item, cur_pos, slot, is_bed)
		if not bool(sr.get("ok", false)):
			return sr
		resolved_seat = sr["seat"] as Dictionary
	else:
		# Find nearest seat/bed in this room with a free slot
		var cands: Array[Dictionary] = []
		for it_v in items:
			if not (it_v is Dictionary):
				continue
			var it := it_v as Dictionary
			var iid_c := String(it.get("id", ""))
			if db != null and not db.item_has_tag(iid_c, need_tag):
				continue
			var wp := compute_item_local_pos(it, db, spec, items, cat)
			cands.append({"item": it, "d2": Vector2(wp.x - cur_pos.x, wp.z - cur_pos.z).length_squared()})
		cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))
		if cands.is_empty():
			return {"ok": false, "reason": "missing_bed" if is_bed else "missing_furniture"}
		for cd in cands:
			var it_c := cd["item"] as Dictionary
			var sr_c := resolve_free_seat_in_home(k, key, hid, rid, it_c, cur_pos, slot, is_bed)
			if bool(sr_c.get("ok", false)):
				chosen_item = it_c
				resolved_seat = sr_c["seat"] as Dictionary
				break
			last_fail = String(sr_c.get("reason", last_fail))
		if resolved_seat.is_empty():
			return {"ok": false, "reason": last_fail}

	var fuid := String(chosen_item.get("uid", ""))
	var sl_idx := int(resolved_seat.get("slot", 0))
	var cl_r := claim_slot(k, key, hid, rid, fuid, sl_idx)
	if not bool(cl_r.get("ok", false)):
		return {"ok": false, "reason": "bed_occupied" if is_bed else String(cl_r.get("reason", "seat_occupied"))}

	var stand_p: Vector3 = resolved_seat.get("stand_front_pos", cur_pos) as Vector3
	if walk_obj != null:
		stand_p = walk_obj.clamp_to_nearest_walkable(stand_p, cur_pos)
	var anchor_p: Vector3 = resolved_seat.get("anchor_pos", cur_pos) as Vector3
	var fdeg := float(resolved_seat.get("facing_deg", 0.0))
	var face_xz := Vector2(sin(deg_to_rad(fdeg)), cos(deg_to_rad(fdeg)))

	rec["stand_pos"] = stand_p
	rec["local_pos"] = anchor_p
	rec["facing_xz"] = face_xz
	rec["activity"] = activity_kind
	rec["book_source"] = book_uid
	rec["seat"] = resolved_seat.duplicate(true)
	rec["waypoints"] = []
	rec["wp_idx"] = 0
	rec["pending_arrival"] = {}
	_presence[key] = rec

	# Sync live 3D actor if (hid, rid) is currently mounted on interior_stage!
	var stg: Variant = k.get("_interior_stage")
	var on_stage := k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_instance_valid(stg) and String(stg.site_id) == canonical_home_site_id(hid) and String(stg.room_id) == rid
	if on_stage:
		if key == "clover" and k.player_actor != null and is_instance_valid(k.player_actor) and k.player_actor.visible:
			k._indoor_stand_pos = stand_p
			k._indoor_seated = true
			k._indoor_seat_room = rid
			k._indoor_seat_uid = fuid
			_apply_actor_indoor_visuals(k, k.player_actor, rec)
		else:
			sync_stage_residents(k)

	if k.get("_resident_team") != null and String(k._resident_team.leader) == key and String(k._resident_team.helper) != key and not is_bed:
		k._resident_team.on_leader_sit(k, key, resolved_seat, true)
	return {
		"ok": true,
		"char_id": key,
		"home_id": hid,
		"site_id": canonical_home_site_id(hid),
		"room_id": rid,
		"uid": fuid,
		"slot": sl_idx,
		"activity": activity_kind,
		"book_source": book_uid,
		"local_pos": anchor_p,
	}


func read_book_for(k: Node, cid: String, bookshelf_uid: String = "", seat_uid: String = "") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if not _presence.has(key):
		return {"ok": false, "reason": "not_indoors"}
	var rec := _presence[key] as Dictionary
	var hid := String(rec.get("home_id", ""))
	var rid := String(rec.get("room_id", "main"))
	var target_h := k.call("get_home_by_id", hid) as IsleHomeScript if (k != null and k.has_method("get_home_by_id")) else null
	if target_h == null or not target_h.rooms.has(rid):
		return {"ok": false, "reason": "room_unavailable"}
	var db: Variant = k.get("db")
	var items: Array = (target_h.rooms[rid] as Dictionary).get("items", []) as Array

	var shelf_uid := bookshelf_uid.strip_edges()
	var found_shelf: Dictionary = {}
	if not shelf_uid.is_empty():
		for it_v in items:
			if it_v is Dictionary and String((it_v as Dictionary).get("uid", "")) == shelf_uid and String((it_v as Dictionary).get("id", "")) == "furn_bookshelf":
				found_shelf = it_v as Dictionary
				break
		if found_shelf.is_empty():
			return {"ok": false, "reason": "missing_bookshelf"}
	else:
		for it_v in items:
			if it_v is Dictionary and String((it_v as Dictionary).get("id", "")) == "furn_bookshelf":
				found_shelf = it_v as Dictionary
				shelf_uid = String(found_shelf.get("uid", ""))
				break

	var req_seat := seat_uid.strip_edges()
	var has_any_seat := false
	for it_v in items:
		if it_v is Dictionary and db != null and db.item_has_tag(String((it_v as Dictionary).get("id", "")), "seat"):
			has_any_seat = true
			break
	if found_shelf.is_empty() and not has_any_seat:
		return {"ok": false, "reason": "missing_furniture"}

	if not req_seat.is_empty() or has_any_seat:
		var sr := sit_for(k, key, req_seat, -1, "read", shelf_uid, false)
		if bool(sr.get("ok", false)):
			return sr
		# Explicit seat requested and failed (e.g. seat_occupied) -> report error directly!
		if not req_seat.is_empty() or found_shelf.is_empty():
			return sr

	# Fallback: read standing beside bookshelf if all seats occupied & no specific seat requested
	var bundle := get_or_build_room_walk_bundle(k, hid, rid)
	var spec: Dictionary = bundle.get("spec", {}) as Dictionary
	var walk_obj := bundle.get("walk", null) as IsleInteriorWalkScript
	var shelf_pos := compute_item_local_pos(found_shelf, db, spec, items, _resolve_catalog(k))
	var stand_p := shelf_pos + Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, deg_to_rad(float(found_shelf.get("rot", 0))))
	if walk_obj != null:
		stand_p = walk_obj.clamp_to_nearest_walkable(stand_p, rec.get("local_pos", Vector3.ZERO) as Vector3)
	var stg_rd: Variant = k.get("_interior_stage")
	var on_stage_rd := k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg_rd != null and is_instance_valid(stg_rd) and String(stg_rd.site_id) == canonical_home_site_id(hid) and String(stg_rd.room_id) == rid
	if key == "clover" and on_stage_rd and bool(k.get("_indoor_seated")):
		k._stand_up_if_seated(true)
	release_slots_for(k, key)
	rec["local_pos"] = stand_p
	rec["stand_pos"] = stand_p
	rec["activity"] = "read"
	rec["book_source"] = shelf_uid
	rec["seat"] = {}
	rec["waypoints"] = []
	rec["wp_idx"] = 0
	_presence[key] = rec
	if on_stage_rd:
		sync_stage_residents(k, key == "clover")
	return {
		"ok": true,
		"char_id": key,
		"home_id": hid,
		"site_id": canonical_home_site_id(hid),
		"room_id": rid,
		"uid": shelf_uid,
		"slot": -1,
		"activity": "read",
		"book_source": shelf_uid,
		"local_pos": stand_p,
	}


func stand_up_for(k: Node, cid: String, clear_actor_visuals: bool = true) -> void:
	var key := cid.strip_edges().to_lower()
	release_slots_for(k, key)
	if not _presence.has(key):
		return
	var rec := _presence[key] as Dictionary
	var hid := String(rec.get("home_id", ""))
	var rid := String(rec.get("room_id", "main"))
	var stand_p: Vector3 = rec.get("stand_pos", rec.get("local_pos", Vector3.ZERO)) as Vector3
	var walk_obj := get_or_build_room_walk(k, hid, rid)
	if walk_obj != null:
		stand_p = walk_obj.clamp_to_nearest_walkable(stand_p)
	rec["local_pos"] = stand_p
	rec["stand_pos"] = stand_p
	rec["seat"] = {}
	if String(rec.get("activity", "")) in ["sit", "read", "sleep", "rest", "take_book", "put_book"]:
		rec["activity"] = ""
	rec["book_source"] = ""
	rec["prop"] = ""
	_presence[key] = rec

	if not clear_actor_visuals or k == null or _is_stay_behind(k, key):
		return
	var stg: Variant = k.get("_interior_stage")
	var on_stage := k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_instance_valid(stg) and String(stg.site_id) == canonical_home_site_id(hid) and String(stg.room_id) == rid
	if not on_stage:
		if key == "clover" and k.player_actor != null and is_instance_valid(k.player_actor):
			if k.get("hero_life") != null:
				if not String(k.hero_life.activity).is_empty() or not String(k.hero_life.book_source).is_empty() or bool(k.hero_life.indoors) or bool(k.hero_life.walking_to_bed):
					k.hero_life.interrupt(k, false)
					k.hero_life.leave_home = false
				if not String(k.hero_life.book_source).is_empty():
					k.hero_life.book_source = ""
			if k.player_actor.is_seated_or_seating() or k.player_actor.is_getting_up():
				k.player_actor.stand_up_to(stand_p, true)
			if k.player_actor.active_activity_posture in ["sitting", "reading", "napping"]:
				k.player_actor.clear_activity_posture()
			if String(k.player_actor.active_bubble_info.get("emote", "")) in ["book", "tea", "sleep"]:
				k.player_actor.clear_pixel_bubble()
			if String(k.player_actor.equipped_prop_id) in ["book", "paintbrush", "tea_cup", "coffee_cup", "croissant"]:
				k.player_actor.unequip_handheld_prop(false)
			k.player_actor.occupied_socket_uid = ""
			k.player_actor.set_meta("resting_on_bed", false)
			if k.has_method("_sync_player_handheld_prop"):
				k.call("_sync_player_handheld_prop")
		return
	if key == "clover":
		if k.get("hero_life") != null:
			if not String(k.hero_life.activity).is_empty() or not String(k.hero_life.book_source).is_empty() or bool(k.hero_life.indoors) or bool(k.hero_life.walking_to_bed):
				k.hero_life.interrupt(k, false)
				k.hero_life.leave_home = false
			if not String(k.hero_life.book_source).is_empty():
				k.hero_life.book_source = ""
		if bool(k.get("_indoor_seated")) or (k.player_actor != null and (k.player_actor.is_seated_or_seating() or k.player_actor.is_getting_up())):
			k._stand_up_if_seated(true)
		if k.player_actor != null and is_instance_valid(k.player_actor):
			if k.player_actor.active_activity_posture in ["sitting", "reading", "napping"]:
				k.player_actor.clear_activity_posture()
			if String(k.player_actor.active_bubble_info.get("emote", "")) in ["book", "tea", "sleep"]:
				k.player_actor.clear_pixel_bubble()
			if String(k.player_actor.equipped_prop_id) in ["book", "paintbrush", "tea_cup", "coffee_cup", "croissant"]:
				k.player_actor.unequip_handheld_prop(false)
		if k.has_method("_sync_player_handheld_prop"):
			k.call("_sync_player_handheld_prop")
	else:
		var na := stg._indoor_npc_actors.get(key, null) as ValleyResidentActor
		if na != null and is_instance_valid(na):
			_apply_actor_indoor_visuals(k, na, rec)
	if k != null and k.get("_resident_team") != null and String(k._resident_team.leader) == key and String(k._resident_team.helper) != key:
		k._resident_team.on_leader_stand(k, key)


# =============================================================================
# Frame Tick (Drives Off-Stage & On-Stage Indoor Walkers)
# =============================================================================
func tick(k: Node, delta: float) -> void:
	if k == null or delta <= 0.0:
		return
	var away_tick := _is_travel_away(k)
	if not away_tick:
		sync_clover_from_stage(k)
	var stg: Variant = k.get("_interior_stage")
	var stage_active := (not away_tick) and k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_instance_valid(stg) and is_player_home_site(String(stg.site_id))
	var stage_hid := home_id_from_site_id(String(stg.site_id)) if stage_active else ""
	var stage_rid := String(stg.room_id) if stage_active else ""

	for ck in _presence.keys():
		var key := String(ck)
		var rec := _presence[key] as Dictionary
		var wps: Array = rec.get("waypoints", []) as Array
		if wps.is_empty():
			continue
		var wp_idx := int(rec.get("wp_idx", 0))
		if wp_idx >= wps.size():
			rec["waypoints"] = []
			rec["wp_idx"] = 0
			if String(rec.get("activity", "")) == "walk":
				rec["activity"] = ""
			_presence[key] = rec
			continue
		var pos := rec.get("local_pos", Vector3.ZERO) as Vector3
		var speed := maxf(0.5, float(rec.get("speed_mps", DEFAULT_WALK_SPEED_MPS)))
		var step_rem := speed * delta
		var moved_dir := rec.get("facing_xz", Vector2(0.0, 1.0)) as Vector2
		while step_rem > 0.0001 and wp_idx < wps.size():
			var tgt := wps[wp_idx] as Vector3
			var dv := Vector2(tgt.x - pos.x, tgt.z - pos.z)
			var dist := dv.length()
			if dist <= step_rem + 0.02:
				pos = Vector3(tgt.x, 0.0, tgt.z)
				step_rem -= dist
				if dist > 0.001:
					moved_dir = dv / dist
				wp_idx += 1
			else:
				var dir := dv / dist
				pos = Vector3(pos.x + dir.x * step_rem, 0.0, pos.z + dir.y * step_rem)
				moved_dir = dir
				step_rem = 0.0
		rec["local_pos"] = pos
		rec["stand_pos"] = pos
		rec["facing_xz"] = moved_dir
		rec["wp_idx"] = wp_idx
		var arrived := wp_idx >= wps.size()
		var pend: Dictionary = {}
		if arrived:
			rec["waypoints"] = []
			rec["wp_idx"] = 0
			if String(rec.get("activity", "")) == "walk":
				rec["activity"] = ""
			pend = (rec.get("pending_arrival", {}) as Dictionary).duplicate(true)
			rec["pending_arrival"] = {}
		_presence[key] = rec

		# Mirror onto live stage actor if this resident's room is currently mounted!
		if stage_active and String(rec.get("home_id", "")) == stage_hid and String(rec.get("room_id", "")) == stage_rid:
			var act: ValleyResidentActor = (k.player_actor if key == "clover" else (stg._indoor_npc_actors.get(key, null) as ValleyResidentActor))
			if act != null and is_instance_valid(act) and act.visible:
				act.current_anchor_pos = pos
				act.position = pos
				act.apply_driven_motion(pos, moved_dir, 0.0 if arrived else speed, delta)
		if arrived and not pend.is_empty():
			var pkind := String(pend.get("kind", ""))
			if pkind == "sit":
				sit_for(k, key, String(pend.get("uid", "")), int(pend.get("slot", -1)), "sit", "", false)
			elif pkind == "read":
				read_book_for(k, key, String(pend.get("bookshelf_uid", "")), String(pend.get("seat_uid", "")))
			elif pkind == "rest":
				rest_for(k, key, String(pend.get("mode", "rest")), String(pend.get("uid", "")), int(pend.get("slot", -1)), String(pend.get("actor_tag", "player")))
			elif pkind == "personal_indoor_vignette" and k.get("personal_life") != null and k.personal_life.has_method("on_indoor_vignette_arrived"):
				k.personal_life.call("on_indoor_vignette_arrived", k, key, pend)
			elif pkind == "partner_indoor_action" and k.has_method("_execute_partner_indoor_action"):
				k.call("_execute_partner_indoor_action", key, pend.get("act", {}) as Dictionary)


# =============================================================================
# Stage Materialization (Only Currently Viewed Room Builds Full 3D Stage!)
# =============================================================================
func sync_stage_residents(k: Node, force_apply_clover_pos: bool = false) -> void:
	if k == null or not k.has_method("is_interior_active") or not bool(k.call("is_interior_active")):
		return
	var stg: Variant = k.get("_interior_stage")
	if stg == null or not is_instance_valid(stg) or not is_player_home_site(String(stg.site_id)):
		return
	var stage_hid := home_id_from_site_id(String(stg.site_id))
	var stage_rid := String(stg.room_id)

	# 1. Clover (`player_actor`): ONLY visible on stage when Clover is ACTUALLY inside (stage_hid, stage_rid)!
	var clover_here := is_in_room("clover", stage_hid, stage_rid)
	if k.player_actor != null and is_instance_valid(k.player_actor):
		if clover_here:
			var was_placed := bool(stg.get("player_actor_placed"))
			k.player_actor.visible = true
			stg.player_actor_placed = true
			if k.get("player_controller") != null and stg.get("walk") != null and k.player_controller.get("interior_walk") != stg.walk:
				k.player_controller.call("set_interior_walk", stg.walk)
			var crec := _presence["clover"] as Dictionary
			if not was_placed:
				var c_out_ret: Vector3 = crec.get("outdoor_return_pos", Vector3.INF) as Vector3
				if c_out_ret.is_finite():
					stg._outdoor_return_pos = c_out_ret
			var cseat: Dictionary = crec.get("seat", {}) as Dictionary
			if not cseat.is_empty():
				k._indoor_stand_pos = crec.get("stand_pos", crec.get("local_pos", Vector3.ZERO)) as Vector3
				k._indoor_seated = true
				k._indoor_seat_room = stage_rid
				k._indoor_seat_uid = String(cseat.get("uid", ""))
				_apply_actor_indoor_visuals(k, k.player_actor, crec)
			elif not force_apply_clover_pos and was_placed and not is_resident_walking_indoors("clover") and not k.player_actor.is_seated_or_seating() and not k.player_actor.is_getting_up():
				# R6-P2-3: Clover is already live on stage (e.g. mid-walk via player_controller before indoor_world.tick);
				# sync live coordinates forward instead of snapping Clover back to stale crec["local_pos"]!
				sync_clover_from_stage(k)
				if not (k.get("player_controller") != null and bool(k.player_controller.is_moving())):
					_apply_actor_indoor_visuals(k, k.player_actor, _presence["clover"] as Dictionary)
			else:
				var cpos := crec.get("local_pos", k.player_actor.current_anchor_pos) as Vector3
				var cface := crec.get("facing_xz", Vector2(0.0, -1.0)) as Vector2
				k.player_actor.current_anchor_pos = cpos
				k.player_actor.position = cpos
				k.player_actor.apply_driven_motion(cpos, cface, 0.0, 0.0)
				_apply_actor_indoor_visuals(k, k.player_actor, crec)
		else:
			# Clover is outdoors or in ANOTHER room/house — NEVER teleport Clover into stage_hid!
			k.player_actor.visible = false
			if bool(stg.get("player_actor_placed")):
				stg.player_actor_placed = false
				if k.get("player_controller") != null and k.player_controller.get("interior_walk") != null:
					k.player_controller.call("set_interior_walk", null)

	# 2. All non-hero residents currently located in (stage_hid, stage_rid)
	var keep_ids: Array[String] = []
	# Preserve legacy Partner home_visit cameo in home_clover/main if active and Partner isn't separately in indoor_world
	if stage_hid == IsleHomesStoreScript.HERO_HOME_ID and stage_rid == "main":
		var mgr_id := IsleVillagersScript.MANAGER_ID
		if k.get("autonomy") != null and k.autonomy.has_method("is_partner_visiting_home") and bool(k.autonomy.call("is_partner_visiting_home", mgr_id)) and not is_indoors(mgr_id):
			keep_ids.append(mgr_id)

	var cat := _resolve_catalog(k)
	var loader: ValleySceneLoader = k.game.get("scene_loader") as ValleySceneLoader if (k.get("game") != null) else null
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else (ValleyCharacterRegistry.get_shared(cat) if cat != null else null)

	for cid in list_residents_in_room(stage_hid, stage_rid):
		if cid == "clover":
			continue
		keep_ids.append(cid)
		var rec := _presence[cid] as Dictionary
		var act: ValleyResidentActor = stg._indoor_npc_actors.get(cid, null) as ValleyResidentActor
		if act == null or not is_instance_valid(act):
			var disp: String = String(k.call("get_resident_display_name", cid)) if k.has_method("get_resident_display_name") else cid
			var char_rec: Dictionary = {}
			if k.has_method("_bake_resident_indoor_record"):
				char_rec = k.call("_bake_resident_indoor_record", cid, reg) as Dictionary
			elif k.has_method("_bake_partner_indoor_record"):
				char_rec = k.call("_bake_partner_indoor_record", cid, reg) as Dictionary
			if char_rec.is_empty():
				char_rec = {"id": cid, "name": disp}
			var pos0 := rec.get("local_pos", Vector3.ZERO) as Vector3
			var face0 := rec.get("facing_xz", Vector2(0.0, 1.0)) as Vector2
			act = stg.spawn_indoor_npc(cid, pos0, face0, char_rec, disp)
		if act != null and is_instance_valid(act):
			act.visible = true
			_apply_actor_indoor_visuals(k, act, rec)

	stg.remove_indoor_npcs_except(keep_ids)


# =============================================================================
# Boot / Reload & Post-Renovation Reconciliation
# =============================================================================
func restore_sleeping_residents_on_boot(k: Node) -> void:
	## Restores indoor location + 4-tuple bed occupancy on boot/reload for every resident
	## with `home_rest == true` and valid persisted `bed` across ALL built player_homes!
	if k == null or k.get("residents") == null or k.get("homes") == null:
		return
	var stale_cids: Array[String] = []
	for cid in k.residents.list_resident_ids():
		var key := String(cid).strip_edges().to_lower()
		var st: Variant = k.residents.get_resident(key)
		if st == null or st.body == null:
			continue
		var bd: Variant = st.body
		if String(bd.mode) == "awake" or not bool(bd.home_rest):
			continue
		var bed_d: Dictionary = bd.bed if (bd.bed is Dictionary) else {}
		var bed_hid := String(bed_d.get("home_id", st.home_id)).strip_edges()
		if bed_hid.is_empty():
			bed_hid = IsleHomesStoreScript.HERO_HOME_ID
		var bed_rid := String(bed_d.get("room", "main")).strip_edges()
		var bed_uid := String(bed_d.get("uid", "")).strip_edges()
		var bed_slot := maxi(0, int(bed_d.get("slot", 0)))

		var target_h := k.homes.get_home(bed_hid) as IsleHomeScript
		var door_c: Vector2i = k.call("get_home_door_cell", bed_hid) as Vector2i
		if target_h == null or door_c.x < 0 or not target_h.get_unlocked_rooms().has(bed_rid):
			stale_cids.append(key)
			continue

		var found_bed: Dictionary = {}
		var r_items: Array = (target_h.rooms.get(bed_rid, {}) as Dictionary).get("items", []) as Array
		if not bed_uid.is_empty():
			for it_v in r_items:
				if it_v is Dictionary and String((it_v as Dictionary).get("uid", "")) == bed_uid and (k.db == null or k.db.item_has_tag(String((it_v as Dictionary).get("id", "")), "bed")):
					found_bed = it_v as Dictionary
					break
		elif key == "clover":
			# Legacy saves without bed uid: match first bed in room
			for it_v in r_items:
				if it_v is Dictionary and k.db != null and k.db.item_has_tag(String((it_v as Dictionary).get("id", "")), "bed"):
					found_bed = it_v as Dictionary
					bed_uid = String(found_bed.get("uid", ""))
					break

		if key == "clover":
			# Clover's stage entry & bed pose were handled by hero_life.resume(k); ensure indoor_world + 4-tuple occupancy match!
			if not found_bed.is_empty():
				if not is_in_room("clover", bed_hid, bed_rid):
					var ent_c := enter_home_for(k, "clover", bed_hid, bed_rid, "front", true)
					if not bool(ent_c.get("ok", false)):
						continue
				sit_for(k, "clover", bed_uid, bed_slot, String(bd.mode), "", true)
			continue

		if found_bed.is_empty():
			stale_cids.append(key)
			continue

		var ent_r := enter_home_for(k, key, bed_hid, bed_rid, "front", true)
		if not bool(ent_r.get("ok", false)):
			stale_cids.append(key)
			continue
		var sit_r := sit_for(k, key, bed_uid, bed_slot, String(bd.mode), "", true)
		if not bool(sit_r.get("ok", false)):
			# Bed slot conflict or invalid slot -> wake cleanly instead of leaving broken state
			exit_home_for(k, key, true)
			stale_cids.append(key)

	if not stale_cids.is_empty() and k.get("session") != null and not k.session.read_only and not k.session.commit_unknown_locked:
		k.session.commit_op("system", "clear_stale_boot_beds", func() -> Dictionary:
			for sc in stale_cids:
				var sst: Variant = k.residents.get_resident(sc)
				if sst != null and sst.body != null:
					sst.body.bed = {}
					sst.body.home_rest = false
					sst.body.mode = "awake"
					sst.body.sleep_at = 0
			return {"ok": true, "cleared": stale_cids}
		, "", {}, false, PackedStringArray(["residents"]))
	elif not stale_cids.is_empty():
		for sc in stale_cids:
			var sst: Variant = k.residents.get_resident(sc)
			if sst != null and sst.body != null:
				sst.body.bed = {}
				sst.body.home_rest = false
				sst.body.mode = "awake"
				sst.body.sleep_at = 0

	sync_all_homes_runtime_occupancy(k)
	if k.has_method("is_interior_active") and bool(k.call("is_interior_active")):
		sync_stage_residents(k)


func reconcile_home_after_mutation(k: Node, home_id: String) -> void:
	## Called after house renovation delivery or structural edits to `home_id`:
	## invalidates cached room walks, clears ONLY seats/beds whose room or furniture UID was displaced,
	## and clamps standing indoor residents onto walkable floor without interrupting unaffected rooms!
	var hid := home_id.strip_edges()
	invalidate_room_walk(hid)
	if k == null or not k.has_method("get_home_by_id"):
		return
	var target_h := k.call("get_home_by_id", hid) as IsleHomeScript
	if target_h == null:
		return
	var unlocked := target_h.get_unlocked_rooms()
	var clover_relocated := false
	for cid in list_residents_in_home(hid):
		var rec := _presence[cid] as Dictionary
		var rid := String(rec.get("room_id", "main"))
		if not unlocked.has(rid):
			stand_up_for(k, cid, true)
			rec = _presence[cid] as Dictionary
			rid = "main"
			rec["room_id"] = "main"
			var b_m := get_or_build_room_walk_bundle(k, hid, "main")
			var sp_m := IsleInteriorSpecsScript.get_spawn_pos(b_m.get("spec", {}) as Dictionary, b_m.get("mask", {}) as Dictionary, "front")
			var w_m := b_m.get("walk", null) as IsleInteriorWalkScript
			rec["local_pos"] = w_m.clamp_to_nearest_walkable(sp_m) if w_m != null else sp_m
			rec["stand_pos"] = rec["local_pos"]
			rec["waypoints"] = []
			rec["wp_idx"] = 0
			rec["pending_arrival"] = {}
			if String(rec.get("activity", "")) == "walk":
				rec["activity"] = ""
			_presence[cid] = rec
			if cid == "clover":
				clover_relocated = true
			continue
		var seat: Dictionary = rec.get("seat", {}) as Dictionary
		if not seat.is_empty():
			var suid := String(seat.get("uid", ""))
			if target_h.find_room_item(rid, suid).is_empty():
				stand_up_for(k, cid, true)
				rec = _presence[cid] as Dictionary
				rec["waypoints"] = []
				rec["wp_idx"] = 0
				rec["pending_arrival"] = {}
				if String(rec.get("activity", "")) == "walk":
					rec["activity"] = ""
				_presence[cid] = rec
				if cid == "clover":
					clover_relocated = true
		else:
			var w_r := get_or_build_room_walk(k, hid, rid)
			var lp := rec.get("local_pos", Vector3.ZERO) as Vector3
			var clamped_now := false
			if w_r != null and not w_r.is_point_walkable(lp.x, lp.z, 0.16):
				var cl := w_r.clamp_to_nearest_walkable(lp, Vector3.ZERO)
				rec["local_pos"] = cl
				rec["stand_pos"] = cl
				clamped_now = true
				if cid == "clover":
					clover_relocated = true
			# Clear stale waypoints / pending_arrival whenever relocated/clamped OR if any waypoint
			# is no longer walkable after the room layout resized or furniture changed.
			var wps_cur: Array = rec.get("waypoints", []) as Array
			var wps_stale := clamped_now
			if not wps_stale and not wps_cur.is_empty() and w_r != null:
				for wp_v in wps_cur:
					if wp_v is Vector3:
						var wp3 := wp_v as Vector3
						if not w_r.is_point_walkable(wp3.x, wp3.z, 0.12):
							wps_stale = true
							break
			if wps_stale:
				rec["waypoints"] = []
				rec["wp_idx"] = 0
				rec["pending_arrival"] = {}
				if String(rec.get("activity", "")) == "walk":
					rec["activity"] = ""
			if clamped_now or wps_stale:
				_presence[cid] = rec
	sync_all_homes_runtime_occupancy(k)
	var stg: Variant = k.get("_interior_stage")
	if k.has_method("is_interior_active") and bool(k.call("is_interior_active")) and stg != null and is_instance_valid(stg) and home_id_from_site_id(String(stg.site_id)) == hid:
		sync_stage_residents(k, clover_relocated)
