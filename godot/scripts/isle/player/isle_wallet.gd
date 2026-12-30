extends RefCounted
class_name IsleWallet
## Authoritative ACNH player wallet: Pocket Bells (cap 99,999), ABD savings, and Miles.
## Supports atomic credit_bells() (overflows seamlessly to ABD with cap guard) and spend_any().

const POCKET_BELLS_CAP: int = 99999
const ABD_CAP: int = 999999999
const MILES_CAP: int = 999999999

var pocket_bells: int = 0
var abd_bells: int = 0
var miles: int = 0
var total_bells_earned: int = 0
var total_miles_earned: int = 0
var total_miles_spent: int = 0
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	pocket_bells = 0
	abd_bells = 0
	miles = 0
	total_bells_earned = 0
	total_miles_earned = 0
	total_miles_spent = 0
	_import_errors.clear()


func can_credit_bells(amount: int) -> bool:
	if amount < 0:
		return false
	var pocket_room := maxi(0, POCKET_BELLS_CAP - pocket_bells)
	var abd_room := maxi(0, ABD_CAP - abd_bells)
	return (pocket_room + abd_room) >= amount


func credit_bells(amount: int, count_as_earned: bool = true) -> Dictionary:
	## Atomically credits Bells: fills Pocket up to 99,999 and routes any overflow cleanly to ABD.
	## Refuses BEFORE mutating if combined Pocket+ABD capacity cannot hold the full amount!
	if amount < 0:
		return {"ok": false, "reason": "negative_amount", "to_pocket": 0, "to_abd": 0, "total": 0}
	if amount == 0:
		return {"ok": true, "to_pocket": 0, "to_abd": 0, "total": 0}
	if not can_credit_bells(amount):
		return {"ok": false, "reason": "wallet_and_abd_full", "to_pocket": 0, "to_abd": 0, "total": 0}
	var pocket_room := maxi(0, POCKET_BELLS_CAP - pocket_bells)
	var to_pocket := mini(amount, pocket_room)
	var to_abd := amount - to_pocket
	pocket_bells += to_pocket
	abd_bells += to_abd
	if count_as_earned:
		total_bells_earned += amount
	return {"ok": true, "to_pocket": to_pocket, "to_abd": to_abd, "total": amount}


func add_pocket_bells(amount: int, count_as_earned: bool = true) -> Dictionary:
	if amount < 0:
		return {"ok": false, "reason": "negative_amount", "added": 0, "overflow": 0}
	var room := maxi(0, POCKET_BELLS_CAP - pocket_bells)
	var added := mini(amount, room)
	var overflow := amount - added
	pocket_bells += added
	if count_as_earned and added > 0:
		total_bells_earned += added
	return {"ok": true, "added": added, "overflow": overflow}


func spend_pocket_bells(amount: int) -> bool:
	if amount < 0 or pocket_bells < amount:
		return false
	pocket_bells -= amount
	return true


func spend_any(amount: int) -> bool:
	## Atomically spends from Pocket Bells first, then ABD savings if needed.
	if amount < 0 or (pocket_bells + abd_bells) < amount:
		return false
	var from_p := mini(pocket_bells, amount)
	pocket_bells -= from_p
	var rem := amount - from_p
	if rem > 0:
		abd_bells -= rem
	return true


func add_abd_bells(amount: int, count_as_earned: bool = false) -> bool:
	if amount < 0 or abd_bells > ABD_CAP - amount:
		return false
	abd_bells += amount
	if count_as_earned and amount > 0:
		total_bells_earned += amount
	return true


func withdraw_abd_to_pocket(amount: int) -> Dictionary:
	if amount <= 0 or abd_bells < amount:
		return {"ok": false, "reason": "insufficient_abd"}
	if amount > POCKET_BELLS_CAP - pocket_bells:
		return {"ok": false, "reason": "pocket_bells_full"}
	abd_bells -= amount
	pocket_bells += amount
	return {"ok": true, "amount": amount}


func deposit_pocket_to_abd(amount: int) -> Dictionary:
	if amount <= 0 or pocket_bells < amount:
		return {"ok": false, "reason": "insufficient_pocket"}
	if abd_bells > ABD_CAP - amount:
		return {"ok": false, "reason": "abd_cap"}
	pocket_bells -= amount
	abd_bells += amount
	return {"ok": true, "amount": amount}


func add_miles(amount: int) -> bool:
	if amount < 0 or miles > MILES_CAP - amount:
		return false
	miles += amount
	total_miles_earned += amount
	return true


func spend_miles(amount: int) -> bool:
	if amount < 0 or miles < amount:
		return false
	miles -= amount
	total_miles_spent += amount
	return true


static func format_number(n: int) -> String:
	var neg := n < 0
	var s := str(absi(n))
	var out := ""
	var c := 0
	for i in range(s.length() - 1, -1, -1):
		if c > 0 and c % 3 == 0:
			out = "," + out
		out = s.substr(i, 1) + out
		c += 1
	return ("-" + out) if neg else out


func to_dict() -> Dictionary:
	return {
		"pocket_bells": pocket_bells,
		"abd_bells": abd_bells,
		"miles": miles,
		"total_bells_earned": total_bells_earned,
		"total_miles_earned": total_miles_earned,
		"total_miles_spent": total_miles_spent,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv) or absf(fv) > 9007199254740992.0:
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	var raw_pb := _read_strict_int(d, "pocket_bells", 0)
	var raw_ab := _read_strict_int(d, "abd_bells", 0)
	var raw_mi := _read_strict_int(d, "miles", 0)
	var raw_tbe := _read_strict_int(d, "total_bells_earned", 0)
	var raw_tme := _read_strict_int(d, "total_miles_earned", 0)
	var raw_tms := _read_strict_int(d, "total_miles_spent", 0)
	if raw_pb < 0 or raw_pb > POCKET_BELLS_CAP:
		_import_errors.append("invalid_pocket_bells")
	if raw_ab < 0 or raw_ab > ABD_CAP:
		_import_errors.append("invalid_abd_bells")
	if raw_mi < 0 or raw_mi > MILES_CAP:
		_import_errors.append("invalid_miles")
	if raw_tbe < 0 or raw_tme < 0 or raw_tms < 0:
		_import_errors.append("negative_wallet_totals")
	pocket_bells = clampi(raw_pb, 0, POCKET_BELLS_CAP)
	abd_bells = clampi(raw_ab, 0, ABD_CAP)
	miles = clampi(raw_mi, 0, MILES_CAP)
	total_bells_earned = maxi(0, raw_tbe)
	total_miles_earned = maxi(0, raw_tme)
	total_miles_spent = maxi(0, raw_tms)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if pocket_bells < 0 or pocket_bells > POCKET_BELLS_CAP:
		errs.append("invalid_pocket_bells")
	if abd_bells < 0 or abd_bells > ABD_CAP:
		errs.append("invalid_abd_bells")
	if miles < 0 or miles > MILES_CAP:
		errs.append("invalid_miles")
	if total_bells_earned < 0 or total_miles_earned < 0 or total_miles_spent < 0:
		errs.append("negative_wallet_totals")
	return errs
