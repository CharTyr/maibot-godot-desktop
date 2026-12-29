extends RefCounted
class_name IsleHomesStore
## Save module "homes": authoritative registry of resident homes on the island.
## Owns "home_clover" (wrapping the live IsleHome instance referenced by IsleKernel.home)
## and "home_partner_cabin" (tracking Partner Cabin placement_id & cabin_pending without
## duplicating shop stock/orders/supply owned by villagers.cabin).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleResidentsStoreScript = preload("res://scripts/isle/core/isle_residents_store.gd")

const HERO_HOME_ID := "home_clover"
const PARTNER_CABIN_ID := "home_partner_cabin"
const VALID_KINDS := ["player_home", "partner_cabin"]

var db: IsleContentDBScript
var order: Array[String] = []
var by_id: Dictionary = {} # home_id -> {id, kind, placement_id, home?: IsleHome, cabin_pending?: bool}
var _hero_home_ref: IsleHomeScript
var _import_errors: Array[String] = []


func _init() -> void:
	_hero_home_ref = IsleHomeScript.new()


func setup(p_db: IsleContentDBScript) -> void:
	db = p_db
	if _hero_home_ref == null:
		_hero_home_ref = IsleHomeScript.new()
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	_import_errors.clear()
	if _hero_home_ref == null:
		_hero_home_ref = IsleHomeScript.new()
	_hero_home_ref.reset_fresh(0)
	order = [HERO_HOME_ID]
	by_id = {
		HERO_HOME_ID: {
			"id": HERO_HOME_ID,
			"kind": "player_home",
			"placement_id": "",
			"home": _hero_home_ref,
		},
	}


func has_home(home_id: String) -> bool:
	return by_id.has(home_id)


func get_hero_home() -> IsleHomeScript:
	if _hero_home_ref == null:
		_hero_home_ref = IsleHomeScript.new()
	return _hero_home_ref


func get_home(home_id: String) -> IsleHomeScript:
	if not by_id.has(home_id):
		return null
	var entry := by_id[home_id] as Dictionary
	var h_v: Variant = entry.get("home", null)
	return h_v as IsleHomeScript if (h_v is IsleHomeScript) else null


func get_home_entry(home_id: String) -> Dictionary:
	if not by_id.has(home_id):
		return {}
	var entry := by_id[home_id] as Dictionary
	var out := {
		"id": String(entry.get("id", home_id)),
		"kind": String(entry.get("kind", "")),
		"placement_id": String(entry.get("placement_id", "")),
	}
	if entry.has("cabin_pending"):
		out["cabin_pending"] = bool(entry.get("cabin_pending", false))
	return out


func ensure_home(
	home_id: String,
	kind: String,
	placement_id: String = "",
	cabin_pending: bool = false
) -> Dictionary:
	var clean_id := home_id.strip_edges()
	if clean_id.is_empty() or not (kind in VALID_KINDS):
		return {}
	if by_id.has(clean_id):
		var cur := by_id[clean_id] as Dictionary
		if not placement_id.is_empty():
			cur["placement_id"] = placement_id
		if kind == "partner_cabin":
			cur["cabin_pending"] = cabin_pending
		by_id[clean_id] = cur
		return cur
	var entry := {
		"id": clean_id,
		"kind": kind,
		"placement_id": placement_id,
	}
	if kind == "player_home":
		if clean_id == HERO_HOME_ID:
			entry["home"] = get_hero_home()
		else:
			entry["home"] = IsleHomeScript.new()
	elif kind == "partner_cabin":
		entry["cabin_pending"] = cabin_pending
	by_id[clean_id] = entry
	if not order.has(clean_id):
		order.append(clean_id)
	return entry


func ensure_partner_cabin(placement_id: String = "", cabin_pending: bool = false) -> Dictionary:
	return ensure_home(PARTNER_CABIN_ID, "partner_cabin", placement_id, cabin_pending)


func set_home_placement(home_id: String, placement_id: String, cabin_pending_override: Variant = null) -> void:
	if not by_id.has(home_id):
		return
	var entry := by_id[home_id] as Dictionary
	entry["placement_id"] = placement_id.strip_edges()
	if cabin_pending_override != null and String(entry.get("kind", "")) == "partner_cabin":
		entry["cabin_pending"] = bool(cabin_pending_override)
	by_id[home_id] = entry


func find_home_id_by_placement(placement_id: String) -> String:
	var clean := placement_id.strip_edges()
	if clean.is_empty():
		return ""
	for hid in order:
		if not by_id.has(hid):
			continue
		var entry := by_id[hid] as Dictionary
		if String(entry.get("placement_id", "")) == clean:
			return hid
	return ""


func sync_placements_from_world(tile_map: Variant, villagers: Variant = null) -> void:
	## Synchronizes placement_id metadata from live tile_map placements without ever fabricating buildings.
	var hero_pid := ""
	var partner_pid := ""
	if tile_map != null and tile_map.get("placements") is Dictionary:
		for pk in (tile_map.get("placements") as Dictionary).keys():
			var pv: Variant = (tile_map.get("placements") as Dictionary)[pk]
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			var pkind := String(pd.get("kind", ""))
			if pkind in ["player_tent", "player_house"]:
				hero_pid = String(pd.get("id", pk))
			elif pkind in ["villager_house", "villager_tent"] and String(pd.get("npc_id", "")) == "starter_uchi":
				partner_pid = String(pd.get("id", pk))
	set_home_placement(HERO_HOME_ID, hero_pid)
	var is_mgr := villagers != null and bool(villagers.get("manager_only"))
	var pend := is_mgr and bool(villagers.get("cabin_pending"))
	if is_mgr:
		ensure_partner_cabin("" if pend else partner_pid, pend)
		set_home_placement(PARTNER_CABIN_ID, "" if pend else partner_pid, pend)


func get_residents_in_home(home_id: String, residents_store: IsleResidentsStoreScript) -> Array[String]:
	var out: Array[String] = []
	if residents_store == null or home_id.is_empty():
		return out
	for cid in residents_store.list_resident_ids():
		if residents_store.get_home_id(cid) == home_id:
			out.append(cid)
	return out


func export_state() -> Dictionary:
	var out_by: Dictionary = {}
	for hid in order:
		if not by_id.has(hid):
			continue
		var entry := by_id[hid] as Dictionary
		var kind := String(entry.get("kind", ""))
		var row := {
			"id": hid,
			"kind": kind,
			"placement_id": String(entry.get("placement_id", "")),
		}
		if kind == "player_home":
			var h_obj := entry.get("home", null) as IsleHomeScript
			row["home"] = h_obj.to_dict() if h_obj != null else IsleHomeScript.new().to_dict()
		elif kind == "partner_cabin":
			row["cabin_pending"] = bool(entry.get("cabin_pending", false))
		out_by[hid] = row
	return {
		"_v": 1,
		"order": order.duplicate(),
		"by_id": out_by,
	}


func to_dict() -> Dictionary:
	return export_state()


static func _is_valid_strict_int(raw: Variant) -> bool:
	if raw is int:
		return true
	if raw is float:
		var fv := float(raw)
		return is_finite(fv) and fv == floor(fv)
	return false


func import_state(d: Dictionary) -> void:
	## Reuses _hero_home_ref IN-PLACE so IsleKernel.home, diy.workbench_home,
	## and interior_stage.home never hold stale pointers across reload or rollback!
	## Fail closed: missing/malformed required home fields record import errors so
	## validate_state() fails and IsleSession opens read-only (zero silent home wipe!).
	_import_errors.clear()
	var ord_v: Variant = d.get("order", null)
	var by_v: Variant = d.get("by_id", null)
	if d.is_empty() or not (ord_v is Array) or not (by_v is Dictionary):
		reset_fresh(0)
		_import_errors.append("invalid_homes_structure")
		return
	var raw_order := ord_v as Array
	var raw_by := by_v as Dictionary
	var prev_by := by_id.duplicate()
	var next_order: Array[String] = []
	var next_by: Dictionary = {}
	var seen: Dictionary = {}

	for rv in raw_order:
		if not (rv is String):
			_import_errors.append("invalid_home_order_entry")
			continue
		var hid := String(rv).strip_edges()
		if hid.is_empty() or seen.has(hid):
			_import_errors.append("duplicate_or_empty_home_order_%s" % hid)
			continue
		seen[hid] = true
		if not raw_by.has(hid) or not (raw_by[hid] is Dictionary):
			_import_errors.append("missing_home_entry_%s" % hid)
			continue
		var row := raw_by[hid] as Dictionary
		if not row.has("id") or not (row["id"] is String) or String(row["id"]).strip_edges() != hid:
			_import_errors.append("invalid_home_id_%s" % hid)
			continue
		if not row.has("kind") or not (row["kind"] is String) or not (String(row["kind"]) in VALID_KINDS):
			_import_errors.append("invalid_home_kind_%s" % hid)
			continue
		var kind := String(row["kind"])
		if not row.has("placement_id"):
			_import_errors.append("missing_home_placement_id_%s" % hid)
			continue
		var pid_v: Variant = row["placement_id"]
		if not (pid_v is String):
			_import_errors.append("invalid_home_placement_id_%s" % hid)
			continue
		var entry := {
			"id": hid,
			"kind": kind,
			"placement_id": String(pid_v).strip_edges(),
		}
		if kind == "player_home":
			var h_obj: IsleHomeScript
			if hid == HERO_HOME_ID:
				h_obj = get_hero_home()
			elif prev_by.has(hid) and (prev_by[hid] as Dictionary).get("home") is IsleHomeScript:
				h_obj = (prev_by[hid] as Dictionary)["home"] as IsleHomeScript
			else:
				h_obj = IsleHomeScript.new()
			if not row.has("home"):
				h_obj.reset_fresh(0)
				_import_errors.append("missing_home_%s" % hid)
			elif not (row["home"] is Dictionary):
				h_obj.reset_fresh(0)
				_import_errors.append("invalid_home_%s" % hid)
			else:
				var hm_d := row["home"] as Dictionary
				if hm_d.is_empty() \
					or not hm_d.has("stage") or not _is_valid_strict_int(hm_d["stage"]) \
					or not hm_d.has("rooms") or not (hm_d["rooms"] is Dictionary):
					h_obj.reset_fresh(0)
					_import_errors.append("invalid_home_%s" % hid)
				else:
					h_obj.from_dict(hm_d, db)
			entry["home"] = h_obj
		elif kind == "partner_cabin":
			if not row.has("cabin_pending"):
				_import_errors.append("missing_partner_cabin_pending_%s" % hid)
				entry["cabin_pending"] = false
			elif not (row["cabin_pending"] is bool):
				_import_errors.append("invalid_partner_cabin_pending_%s" % hid)
				entry["cabin_pending"] = false
			else:
				entry["cabin_pending"] = bool(row["cabin_pending"])
		next_order.append(hid)
		next_by[hid] = entry

	for rk in raw_by.keys():
		var rks := String(rk).strip_edges()
		if not seen.has(rks):
			_import_errors.append("home_missing_from_order_%s" % rks)

	if not next_by.has(HERO_HOME_ID):
		_import_errors.append("missing_hero_home")
		_hero_home_ref.reset_fresh(0)
		next_by[HERO_HOME_ID] = {
			"id": HERO_HOME_ID,
			"kind": "player_home",
			"placement_id": "",
			"home": _hero_home_ref,
		}
		if not next_order.has(HERO_HOME_ID):
			next_order.push_front(HERO_HOME_ID)

	order = next_order
	by_id = next_by


func from_dict(d: Dictionary) -> void:
	import_state(d)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if not by_id.has(HERO_HOME_ID) or not order.has(HERO_HOME_ID):
		errs.append("missing_hero_home")
	if order.size() != by_id.size():
		errs.append("homes_order_size_mismatch")
	var seen: Dictionary = {}
	for hid in order:
		if seen.has(hid):
			errs.append("duplicate_home_order_%s" % hid)
			continue
		seen[hid] = true
		if not by_id.has(hid) or not (by_id[hid] is Dictionary):
			errs.append("missing_home_%s" % hid)
			continue
		var entry := by_id[hid] as Dictionary
		var kind := String(entry.get("kind", ""))
		if not (kind in VALID_KINDS):
			errs.append("invalid_home_kind_%s" % hid)
			continue
		if kind == "player_home":
			var h_obj := entry.get("home", null) as IsleHomeScript
			if h_obj == null:
				errs.append("missing_home_object_%s" % hid)
			else:
				for he in h_obj.validate_state():
					errs.append("%s:%s" % [hid, he])
		elif kind == "partner_cabin":
			if bool(entry.get("cabin_pending", false)) and not String(entry.get("placement_id", "")).is_empty():
				errs.append("partner_cabin_pending_has_placement")
	return errs
