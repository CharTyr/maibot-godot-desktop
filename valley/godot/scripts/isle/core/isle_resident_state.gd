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

const VALID_ROLES := ["hero", "manager", "resident"]
const DOCUMENT_LIMIT := 8192

var char_id: String = ""
var role: String = "resident"
var home_id: String = ""

var wallet: IsleWalletScript
var pockets: IslePocketsScript
var stamina: IsleStaminaScript
var closet: IsleClosetScript
var tool_ring: IsleToolRingScript
var body: IsleResidentBodyScript
var document: Dictionary = {}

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
	wallet.reset_fresh(0)
	pockets.setup(_db, 20)
	stamina.reset_fresh(0)
	closet.reset_fresh(0)
	tool_ring.reset_fresh(0)
	body.reset_fresh(0)
	document = {}
	_import_errors.clear()


func export_state() -> Dictionary:
	return {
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
	elif not (d["char_id"] is String) or String(d["char_id"]).strip_edges().is_empty():
		_import_errors.append("invalid_char_id")
	else:
		char_id = String(d["char_id"]).strip_edges()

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


func from_dict(d: Dictionary) -> void:
	import_state(d)


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	var prefix := char_id if not char_id.is_empty() else "unknown"
	for ie in _import_errors:
		errs.append("%s:%s" % [prefix, ie])
	if char_id.is_empty():
		errs.append("empty_resident_char_id")
	if not (role in VALID_ROLES):
		errs.append("%s:invalid_role" % prefix)
	if not document.is_empty():
		var txt_v: Variant = document.get("text")
		var rev_i := _parse_strict_positive_int(document.get("revision"))
		if not (txt_v is String) or String(txt_v).length() > DOCUMENT_LIMIT or rev_i < 1:
			errs.append("%s:invalid_document" % prefix)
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
