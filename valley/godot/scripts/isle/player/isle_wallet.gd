extends RefCounted
class_name IsleWallet
## Authoritative ACNH player wallet: Pocket Bells (cap 99,999), ABD savings, and Miles.

const POCKET_BELLS_CAP: int = 99999
const ABD_CAP: int = 999999999
const MILES_CAP: int = 999999999

var pocket_bells: int = 0
var abd_bells: int = 0
var miles: int = 0
var total_bells_earned: int = 0
var total_miles_earned: int = 0
var total_miles_spent: int = 0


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
	if pocket_bells + amount > POCKET_BELLS_CAP:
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


func from_dict(d: Dictionary) -> void:
	pocket_bells = clampi(int(d.get("pocket_bells", 0)), 0, POCKET_BELLS_CAP)
	abd_bells = clampi(int(d.get("abd_bells", 0)), 0, ABD_CAP)
	miles = clampi(int(d.get("miles", 0)), 0, MILES_CAP)
	total_bells_earned = maxi(0, int(d.get("total_bells_earned", 0)))
	total_miles_earned = maxi(0, int(d.get("total_miles_earned", 0)))
	total_miles_spent = maxi(0, int(d.get("total_miles_spent", 0)))
