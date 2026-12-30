extends RefCounted
class_name IsleHomesStore
## Save module "homes": authoritative registry of resident homes on the island.
## Owns "home_clover" (wrapping the live IsleHome instance referenced by IsleKernel.home),
## optional additional player_home entries ("home_000001", ...), and "home_partner_cabin"
## (tracking Partner Cabin placement_id & cabin_pending without duplicating shop state).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")
const IsleResidentsStoreScript = preload("res://scripts/isle/core/isle_residents_store.gd")

const HERO_HOME_ID := "home_clover"
const PARTNER_CABIN_ID := "home_partner_cabin"
const VALID_KINDS := ["player_home", "partner_cabin"]
const VALID_VENUE_SIGN_MOUNTS := ["none", "wall", "side", "stand"]
const VALID_VENUE_KEYS := ["sign_mount", "sign_design_id", "manager_cid"]
const MAX_PLAYER_HOMES := 32
const MAX_HOME_ID_LEN := 64
const MAX_HOME_DISPLAY_NAME_LEN := 24
const MAX_SIGN_DESIGN_ID_LEN := 64

var db: IsleContentDBScript
var order: Array[String] = []
var by_id: Dictionary = {} # home_id -> {id, kind, placement_id, display_name?, venue?, home?: IsleHome, cabin_pending?: bool}
var _hero_home_ref: IsleHomeScript
var _import_errors: Array[String] = []


func _init() -> void:
	_hero_home_ref = IsleHomeScript.new()
	_hero_home_ref.bound_home_id = HERO_HOME_ID
	_hero_home_ref.bound_placement_id = ""


func setup(p_db: IsleContentDBScript) -> void:
	db = p_db
	if _hero_home_ref == null:
		_hero_home_ref = IsleHomeScript.new()
	_hero_home_ref.bind_content_db(db)
	reset_fresh(0)


static func is_valid_home_id(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if s.is_empty() or s.length() > MAX_HOME_ID_LEN:
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		var is_lower := cp >= 0x61 and cp <= 0x7A
		var is_digit := cp >= 0x30 and cp <= 0x39
		if not (is_lower or is_digit or cp == 0x5F or cp == 0x2D):
			return false
	return true


static func is_valid_display_name(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if IsleResidentStateScript.has_forbidden_control_chars(s):
		return false
	return s.strip_edges().length() <= MAX_HOME_DISPLAY_NAME_LEN


static func is_valid_sign_design_id(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if s.is_empty():
		return true
	if IsleResidentStateScript.has_forbidden_control_chars(s) or s.length() > MAX_SIGN_DESIGN_ID_LEN:
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		var is_lower := cp >= 0x61 and cp <= 0x7A
		var is_digit := cp >= 0x30 and cp <= 0x39
		if not (is_lower or is_digit or cp == 0x5F or cp == 0x2D):
			return false
	return true


static func is_valid_venue_manager_cid(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if s.is_empty():
		return true
	return IsleResidentStateScript.is_valid_char_id(s)


static func default_venue() -> Dictionary:
	return {
		"sign_mount": "none",
		"sign_design_id": "",
		"manager_cid": "",
	}


static func is_default_venue(v: Dictionary) -> bool:
	return (
		String(v.get("sign_mount", "none")) == "none"
		and String(v.get("sign_design_id", "")).is_empty()
		and String(v.get("manager_cid", "")).is_empty()
	)


static func validate_venue_dict(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {"ok": false, "reason": "invalid_venue_type", "venue": default_venue()}
	var d := raw as Dictionary
	for rk in d.keys():
		if not (rk is String) or not (String(rk) in VALID_VENUE_KEYS):
			return {"ok": false, "reason": "unknown_venue_key", "venue": default_venue()}
	var sm := "none"
	if d.has("sign_mount"):
		if not (d["sign_mount"] is String):
			return {"ok": false, "reason": "invalid_venue_sign_mount", "venue": default_venue()}
		sm = String(d["sign_mount"])
		if not (sm in VALID_VENUE_SIGN_MOUNTS):
			return {"ok": false, "reason": "invalid_venue_sign_mount", "venue": default_venue()}
	var sdid := ""
	if d.has("sign_design_id"):
		if not is_valid_sign_design_id(d["sign_design_id"]):
			return {"ok": false, "reason": "invalid_venue_sign_design_id", "venue": default_venue()}
		sdid = String(d["sign_design_id"])
	var mcid := ""
	if d.has("manager_cid"):
		if not is_valid_venue_manager_cid(d["manager_cid"]):
			return {"ok": false, "reason": "invalid_venue_manager_cid", "venue": default_venue()}
		mcid = String(d["manager_cid"])
	return {
		"ok": true,
		"reason": "",
		"venue": {
			"sign_mount": sm,
			"sign_design_id": sdid,
			"manager_cid": mcid,
		},
	}


func _bind_home_instance(hid: String, entry: Dictionary) -> void:
	if String(entry.get("kind", "")) != "player_home":
		return
	var h_obj := entry.get("home", null) as IsleHomeScript
	if h_obj == null:
		return
	h_obj.bound_home_id = hid
	h_obj.bound_placement_id = String(entry.get("placement_id", "")).strip_edges()
	if db != null:
		h_obj.bind_content_db(db)


func reset_fresh(_seed: int = 0) -> void:
	_import_errors.clear()
	if _hero_home_ref == null:
		_hero_home_ref = IsleHomeScript.new()
	_hero_home_ref.reset_fresh(0)
	_hero_home_ref.bound_home_id = HERO_HOME_ID
	_hero_home_ref.bound_placement_id = ""
	if db != null:
		_hero_home_ref.bind_content_db(db)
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
		_hero_home_ref.bound_home_id = HERO_HOME_ID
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
	if entry.has("display_name") and not String(entry.get("display_name", "")).strip_edges().is_empty():
		out["display_name"] = String(entry.get("display_name", "")).strip_edges()
	if entry.has("venue") and entry["venue"] is Dictionary:
		var vn := get_home_venue(home_id)
		if not is_default_venue(vn):
			out["venue"] = vn
	if entry.has("cabin_pending"):
		out["cabin_pending"] = bool(entry.get("cabin_pending", false))
	return out


func list_player_home_ids() -> Array[String]:
	var out: Array[String] = []
	for hid in order:
		if not by_id.has(hid):
			continue
		if String((by_id[hid] as Dictionary).get("kind", "")) == "player_home":
			out.append(hid)
	return out


func find_home_id_by_placement(placement_id: String) -> String:
	var clean_pid := placement_id.strip_edges()
	if clean_pid.is_empty():
		return ""
	for hid in order:
		if not by_id.has(hid):
			continue
		if String((by_id[hid] as Dictionary).get("placement_id", "")).strip_edges() == clean_pid:
			return hid
	return ""


func get_home_placement(home_id: String, tile_map: Variant) -> Dictionary:
	if tile_map == null or not (tile_map.get("placements") is Dictionary):
		return {}
	var placements := tile_map.get("placements") as Dictionary
	var entry := get_home_entry(home_id)
	var pid := String(entry.get("placement_id", "")).strip_edges()
	if not pid.is_empty() and placements.has(pid) and placements[pid] is Dictionary:
		return (placements[pid] as Dictionary).duplicate(true)
	for pk in placements.keys():
		var pv: Variant = placements[pk]
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var pk_kind := String(pd.get("kind", ""))
		if String(entry.get("kind", "")) == "player_home" and pk_kind in ["player_tent", "player_house"]:
			var p_hid := String(pd.get("home_id", "")).strip_edges()
			if p_hid == home_id or (home_id == HERO_HOME_ID and p_hid.is_empty() and pid.is_empty()):
				return pd.duplicate(true)
		elif home_id == PARTNER_CABIN_ID and pk_kind in ["villager_house", "villager_tent"] and String(pd.get("npc_id", "")) == "starter_uchi":
			return pd.duplicate(true)
	return {}


func get_home_door_cell(home_id: String, tile_map: Variant) -> Vector2i:
	var pd := get_home_placement(home_id, tile_map)
	if pd.is_empty():
		return Vector2i(-1, -1)
	var cx := int(pd.get("cx", -1))
	var cz := int(pd.get("cz", -1))
	if cx < 0 or cz < 0:
		return Vector2i(-1, -1)
	var w := maxi(2, int(pd.get("w", 3)))
	var h := maxi(2, int(pd.get("h", 3)))
	return Vector2i(cx + int(w / 2), cz + h)


func get_home_display_name(
	home_id: String,
	residents_store: Variant = null,
	onboarding: Variant = null,
	p_db: Variant = null
) -> String:
	var clean_id := home_id.strip_edges()
	if clean_id == PARTNER_CABIN_ID:
		return "搭档小屋"
	if by_id.has(clean_id):
		var entry := by_id[clean_id] as Dictionary
		var explicit_nm := String(entry.get("display_name", "")).strip_edges()
		if not explicit_nm.is_empty():
			return explicit_nm
	if clean_id == HERO_HOME_ID:
		if onboarding != null:
			var pnm := String(onboarding.get("player_name")).strip_edges()
			if not pnm.is_empty():
				return "%s的家" % pnm
		return "主宅"
	if residents_store != null and residents_store.has_method("list_resident_ids"):
		var occ_ids := get_residents_in_home(clean_id, residents_store as IsleResidentsStoreScript)
		if not occ_ids.is_empty():
			var first_cid := occ_ids[0]
			var first_nm := ""
			if first_cid == "clover":
				first_nm = String(onboarding.get("player_name")).strip_edges() if onboarding != null else "麦麦"
			elif first_cid == "starter_uchi":
				first_nm = String(p_db.call("get_npc_name", first_cid)) if (p_db != null and p_db.has_method("get_npc_name")) else "搭档"
			else:
				var st_f: Variant = residents_store.call("get_resident", first_cid)
				if st_f != null:
					first_nm = String(st_f.get("display_name")).strip_edges()
			if not first_nm.is_empty():
				return ("%s的家" % first_nm) if occ_ids.size() == 1 else ("%s等人的家" % first_nm)
	var p_ids := list_player_home_ids()
	var idx := p_ids.find(clean_id)
	if idx >= 1:
		return "%d号住宅" % (idx + 1)
	return "新住宅"


func create_player_home(
	home_id: String,
	placement_id: String,
	initial_stage: int = 0,
	display_name: String = ""
) -> Dictionary:
	## Registers a brand-new player_home entry with its own fresh IsleHome instance.
	## NEVER grants startup supplies (camp_cot / camp_lantern / camp_tent_kit).
	var clean_id := home_id.strip_edges()
	var clean_pid := placement_id.strip_edges()
	if not is_valid_home_id(clean_id):
		return {"ok": false, "reason": "invalid_home_id"}
	if clean_id == HERO_HOME_ID or clean_id == PARTNER_CABIN_ID:
		return {"ok": false, "reason": "reserved_home_id"}
	if by_id.has(clean_id):
		return {"ok": false, "reason": "duplicate_home_id"}
	for existing_id in order:
		if existing_id.to_lower() == clean_id.to_lower():
			return {"ok": false, "reason": "duplicate_home_id"}
	if list_player_home_ids().size() >= MAX_PLAYER_HOMES:
		return {"ok": false, "reason": "max_player_homes_reached"}
	if clean_pid.is_empty():
		return {"ok": false, "reason": "missing_placement_id"}
	if not find_home_id_by_placement(clean_pid).is_empty():
		return {"ok": false, "reason": "duplicate_placement_id"}
	if not is_valid_display_name(display_name):
		return {"ok": false, "reason": "invalid_display_name"}
	if initial_stage < 0 or initial_stage > 7:
		return {"ok": false, "reason": "invalid_initial_stage"}

	var h_obj := IsleHomeScript.new()
	h_obj.reset_fresh(0)
	h_obj.bound_home_id = clean_id
	h_obj.bound_placement_id = clean_pid
	if db != null:
		h_obj.bind_content_db(db)
	if initial_stage >= 1:
		h_obj.stage = initial_stage
		if h_obj.renovation != null:
			h_obj.renovation.reset_fresh(initial_stage, h_obj.roof_color)
		for rid in h_obj.get_unlocked_rooms():
			if not h_obj.rooms.has(rid):
				h_obj.rooms[rid] = h_obj._default_room_dict(rid)

	var entry := {
		"id": clean_id,
		"kind": "player_home",
		"placement_id": clean_pid,
		"home": h_obj,
	}
	var clean_name := display_name.strip_edges()
	if not clean_name.is_empty():
		entry["display_name"] = clean_name
	by_id[clean_id] = entry
	if not order.has(clean_id):
		order.append(clean_id)
	return {
		"ok": true,
		"home_id": clean_id,
		"placement_id": clean_pid,
		"home": h_obj,
		"entry": get_home_entry(clean_id),
	}


func ensure_home(
	home_id: String,
	kind: String,
	placement_id: String = "",
	cabin_pending: bool = false
) -> Dictionary:
	var clean_id := home_id.strip_edges()
	if not is_valid_home_id(clean_id) or not (kind in VALID_KINDS):
		return {}
	if by_id.has(clean_id):
		var cur := by_id[clean_id] as Dictionary
		if not placement_id.is_empty():
			cur["placement_id"] = placement_id.strip_edges()
		if kind == "partner_cabin":
			cur["cabin_pending"] = cabin_pending
		by_id[clean_id] = cur
		_bind_home_instance(clean_id, cur)
		return cur
	var entry := {
		"id": clean_id,
		"kind": kind,
		"placement_id": placement_id.strip_edges(),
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
	_bind_home_instance(clean_id, entry)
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
	_bind_home_instance(home_id, entry)


func sync_placements_from_world(tile_map: Variant, villagers: Variant = null) -> void:
	## Synchronizes placement_id metadata from live tile_map placements without ever fabricating buildings
	## or clobbering secondary homes' placement_id bindings!
	var found_by_hid: Dictionary = {}
	var legacy_hero_pid := ""
	var partner_pid := ""
	if tile_map != null and tile_map.get("placements") is Dictionary:
		var placements := tile_map.get("placements") as Dictionary
		for pk in placements.keys():
			var pv: Variant = placements[pk]
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			var pkind := String(pd.get("kind", ""))
			var pid := String(pd.get("id", pk)).strip_edges()
			if pkind in ["player_tent", "player_house"]:
				var explicit_hid := String(pd.get("home_id", "")).strip_edges()
				if not explicit_hid.is_empty():
					if by_id.has(explicit_hid):
						found_by_hid[explicit_hid] = pid
				else:
					var owner_hid := find_home_id_by_placement(pid)
					if not owner_hid.is_empty():
						found_by_hid[owner_hid] = pid
					elif legacy_hero_pid.is_empty():
						legacy_hero_pid = pid
			elif pkind in ["villager_house", "villager_tent"] and String(pd.get("npc_id", "")) == "starter_uchi":
				partner_pid = pid

	if found_by_hid.has(HERO_HOME_ID):
		set_home_placement(HERO_HOME_ID, String(found_by_hid[HERO_HOME_ID]))
	else:
		set_home_placement(HERO_HOME_ID, legacy_hero_pid)

	for hid in order:
		if hid == HERO_HOME_ID or hid == PARTNER_CABIN_ID:
			continue
		if not by_id.has(hid):
			continue
		var entry := by_id[hid] as Dictionary
		if String(entry.get("kind", "")) != "player_home":
			continue
		if found_by_hid.has(hid):
			set_home_placement(hid, String(found_by_hid[hid]))
		else:
			_bind_home_instance(hid, entry)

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


func is_home_vacant(home_id: String, residents_store: IsleResidentsStoreScript) -> bool:
	var clean_id := home_id.strip_edges()
	if clean_id.is_empty() or residents_store == null or not by_id.has(clean_id):
		return false
	var entry := by_id[clean_id] as Dictionary
	if String(entry.get("kind", "")) != "player_home":
		return false
	return get_residents_in_home(clean_id, residents_store).is_empty()


func set_home_display_name(home_id: String, display_name: String) -> Dictionary:
	var clean_id := home_id.strip_edges()
	if not by_id.has(clean_id):
		return {"ok": false, "reason": "unknown_home"}
	var entry := by_id[clean_id] as Dictionary
	if String(entry.get("kind", "")) != "player_home":
		return {"ok": false, "reason": "not_player_home"}
	if not is_valid_display_name(display_name):
		return {"ok": false, "reason": "invalid_display_name"}
	var clean_nm := display_name.strip_edges()
	if clean_nm.is_empty():
		entry.erase("display_name")
	else:
		entry["display_name"] = clean_nm
	by_id[clean_id] = entry
	return {"ok": true, "home_id": clean_id, "display_name": clean_nm}


func get_home_venue(home_id: String) -> Dictionary:
	var clean_id := home_id.strip_edges()
	if not by_id.has(clean_id):
		return default_venue()
	var entry := by_id[clean_id] as Dictionary
	if String(entry.get("kind", "")) != "player_home" or not entry.has("venue"):
		return default_venue()
	var chk := validate_venue_dict(entry["venue"])
	if not bool(chk["ok"]):
		return default_venue()
	return (chk["venue"] as Dictionary).duplicate(true)


func set_home_venue(home_id: String, cfg: Dictionary) -> Dictionary:
	var clean_id := home_id.strip_edges()
	if not by_id.has(clean_id):
		return {"ok": false, "reason": "unknown_home"}
	var entry := by_id[clean_id] as Dictionary
	if String(entry.get("kind", "")) != "player_home":
		return {"ok": false, "reason": "not_player_home"}
	var chk := validate_venue_dict(cfg)
	if not bool(chk["ok"]):
		return {"ok": false, "reason": String(chk["reason"])}
	var vn := chk["venue"] as Dictionary
	if is_default_venue(vn):
		entry.erase("venue")
	else:
		entry["venue"] = vn.duplicate(true)
	by_id[clean_id] = entry
	return {"ok": true, "home_id": clean_id, "venue": vn.duplicate(true)}


func clear_resident_as_venue_manager(cid: String) -> void:
	var clean_cid := cid.strip_edges()
	if clean_cid.is_empty():
		return
	for hid in order:
		if not by_id.has(hid):
			continue
		var entry := by_id[hid] as Dictionary
		if String(entry.get("kind", "")) != "player_home" or not entry.has("venue"):
			continue
		if not (entry["venue"] is Dictionary):
			continue
		var vn := (entry["venue"] as Dictionary).duplicate(true)
		if String(vn.get("manager_cid", "")).strip_edges() != clean_cid:
			continue
		vn["manager_cid"] = ""
		if is_default_venue(vn):
			entry.erase("venue")
		else:
			entry["venue"] = vn
		by_id[hid] = entry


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
			if entry.has("display_name"):
				var dn := String(entry.get("display_name", "")).strip_edges()
				if not dn.is_empty():
					row["display_name"] = dn
			if entry.has("venue") and entry["venue"] is Dictionary:
				var v_chk := validate_venue_dict(entry["venue"])
				if bool(v_chk["ok"]):
					var vn := v_chk["venue"] as Dictionary
					if not is_default_venue(vn):
						row["venue"] = vn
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
	## Reuses existing IsleHome instances IN-PLACE across reload or rollback so IsleKernel.home,
	## diy.workbench_home, and interior_stage.home never hold stale pointers!
	## Fail closed: invalid/tampered/duplicate home_ids or malformed fields record import errors
	## so validate_state() fails and IsleSession opens read-only (zero silent home wipe!).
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
	var seen_lower: Dictionary = {}

	for rv in raw_order:
		if not (rv is String):
			_import_errors.append("invalid_home_order_entry")
			continue
		var hid := String(rv)
		if not is_valid_home_id(hid):
			_import_errors.append("invalid_home_id_%s" % hid)
			continue
		var hid_lc := hid.to_lower()
		if seen.has(hid) or seen_lower.has(hid_lc):
			_import_errors.append("duplicate_or_empty_home_order_%s" % hid)
			continue
		seen[hid] = true
		seen_lower[hid_lc] = true
		if not raw_by.has(hid) or not (raw_by[hid] is Dictionary):
			_import_errors.append("missing_home_entry_%s" % hid)
			continue
		var row := raw_by[hid] as Dictionary
		if not row.has("id") or not (row["id"] is String) or String(row["id"]) != hid:
			_import_errors.append("invalid_home_id_%s" % hid)
			continue
		if not row.has("kind") or not (row["kind"] is String) or not (String(row["kind"]) in VALID_KINDS):
			_import_errors.append("invalid_home_kind_%s" % hid)
			continue
		var kind := String(row["kind"])
		if hid == HERO_HOME_ID and kind != "player_home":
			_import_errors.append("invalid_hero_home_kind")
		if hid == PARTNER_CABIN_ID and kind != "partner_cabin":
			_import_errors.append("invalid_partner_cabin_kind")
		if kind == "partner_cabin" and hid != PARTNER_CABIN_ID:
			_import_errors.append("invalid_partner_cabin_kind_%s" % hid)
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
		if row.has("display_name"):
			if kind != "player_home" or not is_valid_display_name(row["display_name"]):
				_import_errors.append("invalid_home_display_name_%s" % hid)
			else:
				var dn := String(row["display_name"]).strip_edges()
				if not dn.is_empty():
					entry["display_name"] = dn
		if row.has("venue"):
			if kind != "player_home":
				_import_errors.append("invalid_home_venue_%s" % hid)
			else:
				var v_chk := validate_venue_dict(row["venue"])
				if not bool(v_chk["ok"]):
					_import_errors.append("invalid_home_venue_%s:%s" % [hid, String(v_chk["reason"])])
				else:
					var vn := v_chk["venue"] as Dictionary
					if not is_default_venue(vn):
						entry["venue"] = vn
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
			_bind_home_instance(hid, entry)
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
		if not (rk is String):
			_import_errors.append("invalid_home_key")
			continue
		var rks := String(rk)
		if not is_valid_home_id(rks):
			_import_errors.append("invalid_home_id_%s" % rks)
		elif not seen.has(rks):
			_import_errors.append("home_missing_from_order_%s" % rks)

	if not next_by.has(HERO_HOME_ID):
		_import_errors.append("missing_hero_home")
		_hero_home_ref.reset_fresh(0)
		var hero_fb := {
			"id": HERO_HOME_ID,
			"kind": "player_home",
			"placement_id": "",
			"home": _hero_home_ref,
		}
		_bind_home_instance(HERO_HOME_ID, hero_fb)
		next_by[HERO_HOME_ID] = hero_fb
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
	var seen_lower: Dictionary = {}
	var seen_pids: Dictionary = {}
	var player_home_count := 0
	for hid in order:
		if not is_valid_home_id(hid):
			errs.append("invalid_home_id_%s" % hid)
			continue
		var hid_lc := hid.to_lower()
		if seen.has(hid) or seen_lower.has(hid_lc):
			errs.append("duplicate_home_order_%s" % hid)
			continue
		seen[hid] = true
		seen_lower[hid_lc] = true
		if not by_id.has(hid) or not (by_id[hid] is Dictionary):
			errs.append("missing_home_%s" % hid)
			continue
		var entry := by_id[hid] as Dictionary
		var kind := String(entry.get("kind", ""))
		if not (kind in VALID_KINDS):
			errs.append("invalid_home_kind_%s" % hid)
			continue
		if hid == HERO_HOME_ID and kind != "player_home":
			errs.append("invalid_hero_home_kind")
		if hid == PARTNER_CABIN_ID and kind != "partner_cabin":
			errs.append("invalid_partner_cabin_kind")
		if kind == "partner_cabin" and hid != PARTNER_CABIN_ID:
			errs.append("invalid_partner_cabin_kind_%s" % hid)
		var pid := String(entry.get("placement_id", "")).strip_edges()
		if not pid.is_empty():
			if seen_pids.has(pid):
				errs.append("duplicate_home_placement_id_%s" % pid)
			else:
				seen_pids[pid] = hid
		if entry.has("display_name"):
			if kind != "player_home" or not is_valid_display_name(entry["display_name"]):
				errs.append("invalid_home_display_name_%s" % hid)
		if entry.has("venue"):
			if kind != "player_home":
				errs.append("invalid_home_venue_%s" % hid)
			else:
				var v_chk := validate_venue_dict(entry["venue"])
				if not bool(v_chk["ok"]):
					errs.append("invalid_home_venue_%s:%s" % [hid, String(v_chk["reason"])])
		if kind == "player_home":
			player_home_count += 1
			var h_obj := entry.get("home", null) as IsleHomeScript
			if h_obj == null:
				errs.append("missing_home_object_%s" % hid)
			else:
				for he in h_obj.validate_state():
					errs.append("%s:%s" % [hid, he])
		elif kind == "partner_cabin":
			if bool(entry.get("cabin_pending", false)) and not pid.is_empty():
				errs.append("partner_cabin_pending_has_placement")
	if player_home_count > MAX_PLAYER_HOMES:
		errs.append("too_many_player_homes")
	for bk in by_id.keys():
		if not (bk is String):
			errs.append("invalid_home_key")
		else:
			var bks := String(bk)
			if not is_valid_home_id(bks):
				errs.append("invalid_home_id_%s" % bks)
			elif not seen.has(bks):
				errs.append("home_missing_from_order_%s" % bks)
	return errs
