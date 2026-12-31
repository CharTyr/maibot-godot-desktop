extends RefCounted
class_name IsleResidentState
## Complete persistent personal state for one resident (Clover, Partner, or future resident).
## Owns independent wallet, pockets, stamina, closet, tool_ring, physical body, and profile document.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleResidentBodyScript = preload("res://scripts/isle/core/isle_resident_body.gd")
const IsleResidentTraitsScript = preload("res://scripts/isle/core/isle_resident_traits.gd")
const ValleyCharacterMakerScript = preload("res://scripts/valley_character_maker.gd")

const VALID_ROLES := ["hero", "manager", "resident"]
const RESERVED_RESIDENT_IDS := ["clover", "starter_uchi", "all", "both"]
const MAX_CHAR_ID_LEN := 64
const DOCUMENT_LIMIT := 8192
const MAX_DISPLAY_NAME_LEN := 24
const MAX_PRESET_LEN := 64

var char_id: String = ""
var role: String = "resident"
var home_id: String = ""
## Single source of truth for created residents (role == "resident").
## NEVER persisted for hero/manager (zero dual-write: clover lives in onboarding, starter_uchi in villagers).
var display_name: String = ""
var preset: String = ""
var recipe: Dictionary = {}

var wallet: IsleWalletScript
var pockets: IslePocketsScript
var stamina: IsleStaminaScript
var closet: IsleClosetScript
var tool_ring: IsleToolRingScript
var body: IsleResidentBodyScript
var document: Dictionary = {}
var traits: Array = []
var hobbies: Array = []
var duties: Array = []
var chronotype: String = IsleResidentTraitsScript.DEFAULT_CHRONOTYPE
var learned_habits: Array = []
var habit_counts: Dictionary = {}
var last_auto_shop_day: int = -1
var last_auto_decor_day: int = -1

var _db: IsleContentDBScript
var _import_errors: Array[String] = []


func _init() -> void:
	wallet = IsleWalletScript.new()
	pockets = IslePocketsScript.new()
	stamina = IsleStaminaScript.new()
	closet = IsleClosetScript.new()
	tool_ring = IsleToolRingScript.new()
	body = IsleResidentBodyScript.new()


func setup(
	p_db: IsleContentDBScript,
	p_char_id: String,
	p_role: String = "resident",
	p_home_id: String = ""
) -> void:
	_db = p_db
	char_id = p_char_id.strip_edges()
	role = p_role if (p_role in VALID_ROLES) else "resident"
	home_id = p_home_id.strip_edges()
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	display_name = ""
	preset = ""
	recipe = {}
	wallet.reset_fresh(0)
	pockets.setup(_db, 20)
	stamina.reset_fresh(0)
	closet.reset_fresh(0)
	tool_ring.reset_fresh(0)
	body.reset_fresh(0)
	document = {}
	traits = []
	hobbies = []
	duties = []
	chronotype = IsleResidentTraitsScript.DEFAULT_CHRONOTYPE
	learned_habits = []
	habit_counts = {}
	last_auto_shop_day = -1
	last_auto_decor_day = -1
	_import_errors.clear()


func record_learned_habit(period: String, activity: String, source: String) -> Dictionary:
	var r := IsleResidentTraitsScript.record_habit_observation(learned_habits, habit_counts, period, activity, source)
	if not bool(r.get("ok", false)):
		return r
	learned_habits = r["habits"] as Array
	habit_counts = r["counts"] as Dictionary
	return r


func set_learned_habits(p_habits: Array, p_counts: Variant = null) -> Dictionary:
	var h_errs := IsleResidentTraitsScript.validate_learned_habits(p_habits)
	if not h_errs.is_empty():
		return {"ok": false, "reason": h_errs[0], "errors": h_errs}
	if p_counts != null:
		var c_errs := IsleResidentTraitsScript.validate_habit_counts(p_counts)
		if not c_errs.is_empty():
			return {"ok": false, "reason": c_errs[0], "errors": c_errs}
		habit_counts = IsleResidentTraitsScript.copy_clean_habit_counts(p_counts as Dictionary)
	learned_habits = IsleResidentTraitsScript.copy_clean_strings(p_habits)
	return {"ok": true, "learned_habits": learned_habits.duplicate(), "habit_counts": habit_counts.duplicate()}


func clear_learned_habit(hkey: String = "") -> Dictionary:
	if hkey.strip_edges().is_empty():
		var had := not learned_habits.is_empty() or not habit_counts.is_empty()
		learned_habits = []
		habit_counts = {}
		return {"ok": true, "changed": had, "learned_habits": [], "habit_counts": {}}
	var r := IsleResidentTraitsScript.remove_learned_habit(learned_habits, habit_counts, hkey.strip_edges())
	learned_habits = r["habits"] as Array
	habit_counts = r["counts"] as Dictionary
	return {"ok": true, "changed": bool(r.get("changed", false)), "learned_habits": learned_habits.duplicate(), "habit_counts": habit_counts.duplicate()}


func set_personality_profile(p_traits: Array, p_hobbies: Array, p_chronotype: String, p_duties: Variant = null) -> Dictionary:
	var errs := IsleResidentTraitsScript.validate_all(p_traits, p_hobbies, p_chronotype, p_duties)
	if not errs.is_empty():
		return {"ok": false, "reason": errs[0], "errors": errs}
	traits = IsleResidentTraitsScript.copy_clean_strings(p_traits)
	hobbies = IsleResidentTraitsScript.copy_clean_strings(p_hobbies)
	chronotype = p_chronotype
	if p_duties != null:
		duties = IsleResidentTraitsScript.copy_clean_strings(p_duties as Array)
	return {
		"ok": true,
		"traits": traits.duplicate(),
		"hobbies": hobbies.duplicate(),
		"duties": duties.duplicate(),
		"chronotype": chronotype,
	}


static func is_valid_char_id(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if s.is_empty() or s.length() > MAX_CHAR_ID_LEN:
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		var is_lower := cp >= 0x61 and cp <= 0x7A
		var is_digit := cp >= 0x30 and cp <= 0x39
		if not (is_lower or is_digit or cp == 0x5F or cp == 0x2D):
			return false
	return true


static func is_reserved_resident_id(raw: String) -> bool:
	return raw.strip_edges().to_lower() in RESERVED_RESIDENT_IDS


static func has_forbidden_control_chars(raw: String) -> bool:
	for i in range(raw.length()):
		var cp := raw.unicode_at(i)
		if cp < 0x20 or cp == 0x7F:
			return true
	return false


static func is_valid_display_name(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if has_forbidden_control_chars(s):
		return false
	var clean := s.strip_edges()
	return not clean.is_empty() and clean.length() <= MAX_DISPLAY_NAME_LEN


static func is_valid_preset_id(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw)
	if has_forbidden_control_chars(s):
		return false
	return s.strip_edges().length() <= MAX_PRESET_LEN


func export_state() -> Dictionary:
	var out := {
		"char_id": char_id,
		"role": role,
		"home_id": home_id,
		"wallet": wallet.to_dict(),
		"pockets": pockets.to_dict(),
		"stamina": stamina.to_dict(),
		"closet": closet.to_dict(),
		"tool_ring": tool_ring.to_dict(),
		"body": body.to_dict(),
		"document": document.duplicate(true),
	}
	if role == "resident":
		out["display_name"] = display_name
		out["preset"] = preset
		out["recipe"] = recipe.duplicate(true)
	if not traits.is_empty():
		out["traits"] = traits.duplicate()
	if not hobbies.is_empty():
		out["hobbies"] = hobbies.duplicate()
	if not duties.is_empty():
		out["duties"] = duties.duplicate()
	if chronotype != IsleResidentTraitsScript.DEFAULT_CHRONOTYPE:
		out["chronotype"] = chronotype
	if not learned_habits.is_empty():
		out["learned_habits"] = learned_habits.duplicate()
	if not habit_counts.is_empty():
		out["habit_counts"] = habit_counts.duplicate()
	if last_auto_shop_day >= 0:
		out["last_auto_shop_day"] = last_auto_shop_day
	if last_auto_decor_day >= 0:
		out["last_auto_decor_day"] = last_auto_decor_day
	return out


func to_dict() -> Dictionary:
	return export_state()


static func _is_valid_finite_number(raw: Variant) -> bool:
	if raw is int:
		return true
	if raw is float:
		return is_finite(float(raw))
	return false


static func _is_valid_strict_int(raw: Variant) -> bool:
	if raw is int:
		return true
	if raw is float:
		var fv := float(raw)
		return is_finite(fv) and fv == floor(fv)
	return false


static func _parse_strict_positive_int(raw: Variant) -> int:
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_finite(fv) and fv == floor(fv):
			return int(fv)
	return -1


func import_state(d: Dictionary) -> void:
	## Imports IN-PLACE without replacing wallet/pockets/stamina/closet/tool_ring/body instances,
	## so live kernel aliases never go stale across reload or atomic rollback!
	## Fail closed: ANY missing or malformed required v9 subfield records an import error so
	## validate_state() fails and IsleSession opens read-only (zero silent asset wipe!).
	reset_fresh(0)
	if d.is_empty():
		_import_errors.append("empty_resident_state")
		return
	if not d.has("char_id"):
		_import_errors.append("missing_char_id")
	elif not is_valid_char_id(d["char_id"]):
		_import_errors.append("invalid_char_id")
	else:
		char_id = String(d["char_id"])

	if not d.has("role"):
		_import_errors.append("missing_role")
	else:
		var r_v: Variant = d["role"]
		if r_v is String and String(r_v) in VALID_ROLES:
			role = String(r_v)
		else:
			_import_errors.append("invalid_role")

	if not d.has("home_id"):
		_import_errors.append("missing_home_id")
	elif d["home_id"] is String:
		home_id = String(d["home_id"]).strip_edges()
	else:
		_import_errors.append("invalid_home_id")

	if role == "resident":
		if not char_id.is_empty() and is_reserved_resident_id(char_id):
			_import_errors.append("reserved_resident_char_id")
		if home_id.is_empty():
			_import_errors.append("missing_resident_home_id")
		if not d.has("display_name") or not is_valid_display_name(d["display_name"]):
			_import_errors.append("invalid_display_name")
		else:
			display_name = String(d["display_name"]).strip_edges()
		if not d.has("preset") or not is_valid_preset_id(d["preset"]):
			_import_errors.append("invalid_preset")
		else:
			preset = String(d["preset"]).strip_edges()
		if not d.has("recipe") or not (d["recipe"] is Dictionary) or (d["recipe"] as Dictionary).is_empty():
			_import_errors.append("invalid_recipe")
		else:
			var clean_rec := ValleyCharacterMakerScript.read_recipe(d["recipe"] as Dictionary)
			if clean_rec.is_empty():
				_import_errors.append("invalid_recipe")
			else:
				recipe = clean_rec.duplicate(true)
	elif role in ["hero", "manager"]:
		if d.has("display_name") or d.has("preset") or d.has("recipe"):
			_import_errors.append("unexpected_profile_dual_write")

	if not d.has("wallet"):
		_import_errors.append("missing_wallet")
	elif not (d["wallet"] is Dictionary):
		_import_errors.append("invalid_wallet")
	else:
		var wl_d := d["wallet"] as Dictionary
		if wl_d.is_empty() \
			or not wl_d.has("pocket_bells") or not _is_valid_strict_int(wl_d["pocket_bells"]) \
			or not wl_d.has("abd_bells") or not _is_valid_strict_int(wl_d["abd_bells"]) \
			or not wl_d.has("miles") or not _is_valid_strict_int(wl_d["miles"]):
			_import_errors.append("invalid_wallet")
		else:
			wallet.from_dict(wl_d)

	if not d.has("pockets"):
		_import_errors.append("missing_pockets")
	elif not (d["pockets"] is Dictionary):
		_import_errors.append("invalid_pockets")
	else:
		var pk_d := d["pockets"] as Dictionary
		if pk_d.is_empty() \
			or not pk_d.has("slots") or not (pk_d["slots"] is Array) \
			or not pk_d.has("capacity") or not _is_valid_strict_int(pk_d["capacity"]):
			_import_errors.append("invalid_pockets")
		else:
			pockets.db = _db
			pockets.from_dict(pk_d)

	if not d.has("stamina"):
		_import_errors.append("missing_stamina")
	elif not (d["stamina"] is Dictionary):
		_import_errors.append("invalid_stamina")
	else:
		var st_d := d["stamina"] as Dictionary
		if st_d.is_empty() or not st_d.has("current") or not _is_valid_strict_int(st_d["current"]):
			_import_errors.append("invalid_stamina")
		else:
			stamina.from_dict(st_d)

	if not d.has("closet"):
		_import_errors.append("missing_closet")
	elif not (d["closet"] is Dictionary):
		_import_errors.append("invalid_closet")
	else:
		var cl_d := d["closet"] as Dictionary
		if cl_d.is_empty() \
			or not cl_d.has("owned") or not (cl_d["owned"] is Dictionary) \
			or not cl_d.has("equipped") or not (cl_d["equipped"] is Dictionary) \
			or not cl_d.has("bootstrapped") or not (cl_d["bootstrapped"] is bool):
			_import_errors.append("invalid_closet")
		else:
			closet.from_dict(cl_d)

	if not d.has("tool_ring"):
		_import_errors.append("missing_tool_ring")
	elif not (d["tool_ring"] is Dictionary):
		_import_errors.append("invalid_tool_ring")
	else:
		var tr_d := d["tool_ring"] as Dictionary
		if tr_d.is_empty() or not tr_d.has("ring_slots") or not (tr_d["ring_slots"] is Array):
			_import_errors.append("invalid_tool_ring")
		else:
			tool_ring.from_dict(tr_d)

	if not d.has("body"):
		_import_errors.append("missing_body")
	elif not (d["body"] is Dictionary):
		_import_errors.append("invalid_body")
	else:
		var bd_d := d["body"] as Dictionary
		var body_shape_ok := (
			not bd_d.is_empty()
			and bd_d.has("fullness") and _is_valid_finite_number(bd_d["fullness"])
			and bd_d.has("energy") and _is_valid_finite_number(bd_d["energy"])
			and bd_d.has("mode") and (bd_d["mode"] is String)
			and bd_d.has("sleep_at") and _is_valid_strict_int(bd_d["sleep_at"])
			and bd_d.has("home_rest") and (bd_d["home_rest"] is bool)
			and bd_d.has("bed") and (bd_d["bed"] is Dictionary)
		)
		if not body_shape_ok:
			_import_errors.append("invalid_body")
		else:
			body.from_dict(bd_d)

	if not d.has("document"):
		_import_errors.append("missing_document")
	elif not (d["document"] is Dictionary):
		_import_errors.append("invalid_document")
	else:
		var doc_d := d["document"] as Dictionary
		if doc_d.is_empty():
			document = {}
		else:
			var txt_v: Variant = doc_d.get("text")
			var rev_i := _parse_strict_positive_int(doc_d.get("revision"))
			if doc_d.size() != 2 or not doc_d.has("text") or not doc_d.has("revision") or not (txt_v is String) or String(txt_v).length() > DOCUMENT_LIMIT or rev_i < 1:
				_import_errors.append("invalid_document")
			else:
				document = {"text": String(txt_v), "revision": rev_i}

	if d.has("traits"):
		var tr_errs := IsleResidentTraitsScript.validate_traits(d["traits"])
		if not tr_errs.is_empty():
			for te in tr_errs:
				_import_errors.append(te)
		else:
			traits = IsleResidentTraitsScript.copy_clean_strings(d["traits"] as Array)

	if d.has("hobbies"):
		var hb_errs := IsleResidentTraitsScript.validate_hobbies(d["hobbies"])
		if not hb_errs.is_empty():
			for he in hb_errs:
				_import_errors.append(he)
		else:
			hobbies = IsleResidentTraitsScript.copy_clean_strings(d["hobbies"] as Array)

	if d.has("duties"):
		var du_errs := IsleResidentTraitsScript.validate_duties(d["duties"])
		if not du_errs.is_empty():
			for de in du_errs:
				_import_errors.append(de)
		else:
			duties = IsleResidentTraitsScript.copy_clean_strings(d["duties"] as Array)

	if d.has("chronotype"):
		var ch_errs := IsleResidentTraitsScript.validate_chronotype(d["chronotype"])
		if not ch_errs.is_empty():
			for ce in ch_errs:
				_import_errors.append(ce)
		else:
			chronotype = String(d["chronotype"])

	if d.has("learned_habits"):
		var lh_errs := IsleResidentTraitsScript.validate_learned_habits(d["learned_habits"])
		if not lh_errs.is_empty():
			for lhe in lh_errs:
				_import_errors.append(lhe)
		else:
			learned_habits = IsleResidentTraitsScript.copy_clean_strings(d["learned_habits"] as Array)

	if d.has("habit_counts"):
		var hc_errs := IsleResidentTraitsScript.validate_habit_counts(d["habit_counts"])
		if not hc_errs.is_empty():
			for hce in hc_errs:
				_import_errors.append(hce)
		else:
			habit_counts = IsleResidentTraitsScript.copy_clean_habit_counts(d["habit_counts"] as Dictionary)

	if d.has("last_auto_shop_day"):
		var s_day_v: Variant = d["last_auto_shop_day"]
		if not _is_valid_strict_int(s_day_v) or int(s_day_v) < -1:
			_import_errors.append("invalid_last_auto_shop_day")
		else:
			last_auto_shop_day = int(s_day_v)

	if d.has("last_auto_decor_day"):
		var d_day_v: Variant = d["last_auto_decor_day"]
		if not _is_valid_strict_int(d_day_v) or int(d_day_v) < -1:
			_import_errors.append("invalid_last_auto_decor_day")
		else:
			last_auto_decor_day = int(d_day_v)


func from_dict(d: Dictionary) -> void:
	import_state(d)


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	var prefix := char_id if not char_id.is_empty() else "unknown"
	for ie in _import_errors:
		errs.append("%s:%s" % [prefix, ie])
	if char_id.is_empty():
		errs.append("empty_resident_char_id")
	elif not is_valid_char_id(char_id):
		errs.append("%s:invalid_char_id" % prefix)
	if not (role in VALID_ROLES):
		errs.append("%s:invalid_role" % prefix)
	elif char_id == "clover" and role != "hero":
		errs.append("%s:invalid_hero_role" % prefix)
	elif char_id == "starter_uchi" and role != "manager":
		errs.append("%s:invalid_manager_role" % prefix)
	elif not char_id.is_empty():
		var cid_lc := char_id.to_lower()
		if role == "hero" and cid_lc != "clover":
			errs.append("%s:invalid_hero_char_id" % prefix)
		elif role == "manager" and cid_lc != "starter_uchi":
			errs.append("%s:invalid_manager_char_id" % prefix)
		elif role == "resident" and is_reserved_resident_id(cid_lc):
			errs.append("%s:reserved_resident_char_id" % prefix)
		elif cid_lc != "clover" and cid_lc != "starter_uchi" and role != "resident":
			errs.append("%s:invalid_resident_role" % prefix)
	if role == "resident":
		if not is_valid_display_name(display_name):
			errs.append("%s:invalid_display_name" % prefix)
		if not is_valid_preset_id(preset):
			errs.append("%s:invalid_preset" % prefix)
		if home_id.is_empty():
			errs.append("%s:missing_home_id" % prefix)
		if recipe.is_empty() or ValleyCharacterMakerScript.read_recipe(recipe).is_empty():
			errs.append("%s:invalid_recipe" % prefix)
	if not document.is_empty():
		var txt_v: Variant = document.get("text")
		var rev_i := _parse_strict_positive_int(document.get("revision"))
		if not (txt_v is String) or String(txt_v).length() > DOCUMENT_LIMIT or rev_i < 1:
			errs.append("%s:invalid_document" % prefix)
	for te in IsleResidentTraitsScript.validate_traits(traits):
		errs.append("%s:%s" % [prefix, te])
	for he in IsleResidentTraitsScript.validate_hobbies(hobbies):
		errs.append("%s:%s" % [prefix, he])
	for de in IsleResidentTraitsScript.validate_duties(duties):
		errs.append("%s:%s" % [prefix, de])
	for ce in IsleResidentTraitsScript.validate_chronotype(chronotype):
		errs.append("%s:%s" % [prefix, ce])
	for lhe in IsleResidentTraitsScript.validate_learned_habits(learned_habits):
		errs.append("%s:%s" % [prefix, lhe])
	for hce in IsleResidentTraitsScript.validate_habit_counts(habit_counts):
		errs.append("%s:%s" % [prefix, hce])
	if last_auto_shop_day < -1:
		errs.append("%s:invalid_last_auto_shop_day" % prefix)
	if last_auto_decor_day < -1:
		errs.append("%s:invalid_last_auto_decor_day" % prefix)
	for e in wallet.validate_state():
		errs.append("%s:wallet:%s" % [prefix, e])
	for e in pockets.validate_state():
		errs.append("%s:pockets:%s" % [prefix, e])
	for e in stamina.validate_state():
		errs.append("%s:stamina:%s" % [prefix, e])
	for e in closet.validate_state():
		errs.append("%s:closet:%s" % [prefix, e])
	for e in tool_ring.validate_state():
		errs.append("%s:tool_ring:%s" % [prefix, e])
	for e in body.validate_state():
		errs.append("%s:body:%s" % [prefix, e])
	return errs
