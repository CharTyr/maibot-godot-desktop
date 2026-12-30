extends RefCounted
class_name IsleResidentsStore
## Save module "residents": authoritative registry of per-resident persistent states.
## Single source of truth for wallet, pockets, stamina, closet, tool_ring, physical body,
## and resident profile document. Clover ("clover") always exists; Partner ("starter_uchi")
## is provisioned independently with its own 0 G wallet and 20-slot pockets.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleResidentBodyScript = preload("res://scripts/isle/core/isle_resident_body.gd")

const HERO_ID := "clover"
const PARTNER_ID := "starter_uchi"
const HERO_HOME_ID := "home_clover"
const PARTNER_HOME_ID := "home_partner_cabin"
const MAX_PLAYABLE_RESIDENTS := 8

var db: IsleContentDBScript
var order: Array[String] = []
var by_id: Dictionary = {} # cid: String -> IsleResidentState
var _import_errors: Array[String] = []


func setup(p_db: IsleContentDBScript) -> void:
	db = p_db
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	_import_errors.clear()
	var hero_existing: IsleResidentStateScript = by_id.get(HERO_ID, null) as IsleResidentStateScript
	order.clear()
	by_id.clear()
	if hero_existing != null:
		hero_existing.setup(db, HERO_ID, "hero", HERO_HOME_ID)
		by_id[HERO_ID] = hero_existing
		order.append(HERO_ID)
	else:
		ensure_resident(HERO_ID, "hero", HERO_HOME_ID)


func has_resident(cid: String) -> bool:
	return by_id.has(cid)


func get_resident(cid: String) -> IsleResidentStateScript:
	return by_id.get(cid, null) as IsleResidentStateScript


func ensure_resident(
	cid: String,
	role: String = "resident",
	home_id: String = ""
) -> IsleResidentStateScript:
	var clean_id := cid.strip_edges()
	if clean_id.is_empty():
		return null
	if by_id.has(clean_id):
		var existing := by_id[clean_id] as IsleResidentStateScript
		if not home_id.is_empty() and existing.home_id.is_empty():
			existing.home_id = home_id
		if existing.role == "resident" and role != "resident":
			existing.role = role
		return existing
	var st := IsleResidentStateScript.new()
	var eff_role := role
	if clean_id == HERO_ID and eff_role == "resident":
		eff_role = "hero"
	elif clean_id == PARTNER_ID and eff_role == "resident":
		eff_role = "manager"
	var eff_home := home_id
	if eff_home.is_empty():
		if clean_id == HERO_ID:
			eff_home = HERO_HOME_ID
		elif clean_id == PARTNER_ID:
			eff_home = PARTNER_HOME_ID
	st.setup(db, clean_id, eff_role, eff_home)
	by_id[clean_id] = st
	if not order.has(clean_id):
		order.append(clean_id)
	return st


func create_resident(
	cid: String,
	p_display_name: String,
	p_recipe: Dictionary,
	p_preset: String = "",
	p_home_id: String = HERO_HOME_ID
) -> IsleResidentStateScript:
	## Creates a new playable resident (role == "resident") with profile fields stored strictly inside
	## IsleResidentState and closet bootstrapped so wardrobe / buy_display(to_closet=true) work immediately.
	var clean_id := cid.strip_edges().to_lower()
	if not IsleResidentStateScript.is_valid_char_id(clean_id) or IsleResidentStateScript.is_reserved_resident_id(clean_id):
		return null
	if by_id.has(clean_id) or order.size() >= MAX_PLAYABLE_RESIDENTS:
		return null
	if not IsleResidentStateScript.is_valid_display_name(p_display_name):
		return null
	if not IsleResidentStateScript.is_valid_preset_id(p_preset):
		return null
	var clean_rec := IsleResidentStateScript.ValleyCharacterMakerScript.read_recipe(p_recipe)
	if clean_rec.is_empty():
		return null
	var clean_home := p_home_id.strip_edges()
	if clean_home.is_empty():
		return null
	var st := IsleResidentStateScript.new()
	st.setup(db, clean_id, "resident", clean_home)
	st.display_name = p_display_name.strip_edges()
	st.preset = p_preset.strip_edges()
	st.recipe = clean_rec.duplicate(true)
	st.closet.bootstrap_from_recipe(clean_rec, true)
	st.closet.ensure_equipped_owned()
	by_id[clean_id] = st
	if not order.has(clean_id):
		order.append(clean_id)
	return st


func get_wallet(cid: String) -> IsleWalletScript:
	var st := get_resident(cid)
	return st.wallet if st != null else null


func get_pockets(cid: String) -> IslePocketsScript:
	var st := get_resident(cid)
	return st.pockets if st != null else null


func get_stamina(cid: String) -> IsleStaminaScript:
	var st := get_resident(cid)
	return st.stamina if st != null else null


func get_closet(cid: String) -> IsleClosetScript:
	var st := get_resident(cid)
	return st.closet if st != null else null


func get_tool_ring(cid: String) -> IsleToolRingScript:
	var st := get_resident(cid)
	return st.tool_ring if st != null else null


func get_body(cid: String) -> IsleResidentBodyScript:
	var st := get_resident(cid)
	return st.body if st != null else null


func get_home_id(cid: String) -> String:
	var st := get_resident(cid)
	return st.home_id if st != null else ""


func list_resident_ids() -> Array[String]:
	return order.duplicate()


func export_state() -> Dictionary:
	var out_by: Dictionary = {}
	for cid in order:
		var st := get_resident(cid)
		if st != null:
			out_by[cid] = st.export_state()
	return {
		"_v": 1,
		"order": order.duplicate(),
		"by_id": out_by,
	}


func to_dict() -> Dictionary:
	return export_state()


func import_state(d: Dictionary) -> void:
	## Reuses existing IsleResidentState instances IN-PLACE for matching char_ids
	## so live kernel aliases (k.wallet, k.pockets, k.villagers.life._hero_body, etc.)
	## never go stale across reload or atomic rollback!
	_import_errors.clear()
	var ord_v: Variant = d.get("order", null)
	var by_v: Variant = d.get("by_id", null)
	if d.is_empty() or not (ord_v is Array) or not (by_v is Dictionary):
		reset_fresh(0)
		_import_errors.append("invalid_residents_structure")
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
			_import_errors.append("invalid_resident_order_entry")
			continue
		var cid := String(rv)
		if not IsleResidentStateScript.is_valid_char_id(cid):
			_import_errors.append("invalid_resident_char_id_%s" % cid)
			continue
		var cid_lc := cid.to_lower()
		if seen.has(cid) or seen_lower.has(cid_lc):
			_import_errors.append("duplicate_or_empty_resident_order_%s" % cid)
			continue
		seen[cid] = true
		seen_lower[cid_lc] = true
		if not raw_by.has(cid) or not (raw_by[cid] is Dictionary):
			_import_errors.append("missing_resident_entry_%s" % cid)
			continue
		var entry_d := (raw_by[cid] as Dictionary).duplicate(true)
		var entry_cid_v: Variant = entry_d.get("char_id", null)
		if not (entry_cid_v is String) or String(entry_cid_v) != cid:
			_import_errors.append("mismatched_resident_char_id_%s" % cid)
			continue
		var st: IsleResidentStateScript = prev_by.get(cid, null) as IsleResidentStateScript
		if st == null:
			st = IsleResidentStateScript.new()
			st._db = db
		else:
			st._db = db
		st.import_state(entry_d)
		next_order.append(cid)
		next_by[cid] = st

	for rk in raw_by.keys():
		if not (rk is String):
			_import_errors.append("invalid_resident_key")
			continue
		var rks := String(rk)
		if not IsleResidentStateScript.is_valid_char_id(rks):
			_import_errors.append("invalid_resident_char_id_%s" % rks)
			continue
		if not seen.has(rks):
			_import_errors.append("resident_missing_from_order_%s" % rks)

	if not next_by.has(HERO_ID):
		_import_errors.append("missing_hero_resident")
		var hero_fallback: IsleResidentStateScript = prev_by.get(HERO_ID, null) as IsleResidentStateScript
		if hero_fallback == null:
			hero_fallback = IsleResidentStateScript.new()
		hero_fallback.setup(db, HERO_ID, "hero", HERO_HOME_ID)
		next_by[HERO_ID] = hero_fallback
		if not next_order.has(HERO_ID):
			next_order.push_front(HERO_ID)

	order = next_order
	by_id = next_by


func from_dict(d: Dictionary) -> void:
	import_state(d)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if not by_id.has(HERO_ID) or not order.has(HERO_ID):
		errs.append("missing_hero_resident")
	if order.size() != by_id.size():
		errs.append("residents_order_size_mismatch")
	if order.size() > MAX_PLAYABLE_RESIDENTS:
		errs.append("too_many_residents")
	var seen: Dictionary = {}
	var seen_lower: Dictionary = {}
	for cid in order:
		if not IsleResidentStateScript.is_valid_char_id(cid):
			errs.append("invalid_resident_char_id_%s" % cid)
			continue
		var cid_lc := cid.to_lower()
		if seen.has(cid) or seen_lower.has(cid_lc):
			errs.append("duplicate_resident_order_%s" % cid)
			continue
		seen[cid] = true
		seen_lower[cid_lc] = true
		var st := get_resident(cid)
		if st == null:
			errs.append("null_resident_%s" % cid)
			continue
		if cid == HERO_ID:
			if st.role != "hero":
				errs.append("invalid_hero_role")
		elif cid == PARTNER_ID:
			if st.role != "manager":
				errs.append("invalid_manager_role_%s" % cid)
		else:
			if IsleResidentStateScript.is_reserved_resident_id(cid_lc):
				errs.append("reserved_resident_char_id_%s" % cid)
			if st.role == "hero":
				errs.append("duplicate_hero_role_%s" % cid)
			elif st.role == "manager":
				errs.append("invalid_manager_role_%s" % cid)
			elif st.role != "resident":
				errs.append("invalid_resident_role_%s" % cid)
		for re in st.validate_state():
			errs.append(re)
	for bk in by_id.keys():
		var bks := String(bk)
		if not IsleResidentStateScript.is_valid_char_id(bks):
			errs.append("invalid_resident_char_id_%s" % bks)
		elif not seen.has(bks):
			errs.append("resident_missing_from_order_%s" % bks)
	return errs
