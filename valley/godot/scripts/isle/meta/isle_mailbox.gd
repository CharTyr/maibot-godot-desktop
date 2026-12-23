extends RefCounted
class_name IsleMailbox
## Authoritative ACNH Island Mailbox with atomic attachment claim, wallet overflow->ABD safety,
## strict unread vs unclaimed separation, and zero duplication.

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

const MAX_LETTERS: int = 80

var letters: Array[Dictionary] = [] # [{id, sender, title, body, day_key, read, attachment: {item_id, qty, variant, meta, bells}, claimed}]
var _mail_seq: int = 0
var _import_corrupt_reasons: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	letters.clear()
	_mail_seq = 0
	_import_corrupt_reasons.clear()


func deliver_letter(
	sender: String,
	title: String,
	body: String,
	day_key: int,
	attachment: Dictionary = {}
) -> Dictionary:
	_mail_seq += 1
	var mid := "mail_%05d" % _mail_seq
	var clean_att := attachment.duplicate(true)
	var has_att := not clean_att.is_empty() and (not String(clean_att.get("item_id", "")).is_empty() or int(clean_att.get("bells", 0)) > 0)
	var letter := {
		"id": mid,
		"sender": sender,
		"title": title,
		"body": body,
		"day_key": day_key,
		"read": false,
		"attachment": clean_att if has_att else {},
		"claimed": not has_att,
	}
	letters.push_front(letter)
	# Trim oldest already-claimed letters first if over cap (never drops unclaimed packages!)
	while letters.size() > MAX_LETTERS:
		var drop_i := -1
		for i in range(letters.size() - 1, -1, -1):
			if bool(letters[i].get("claimed", true)):
				drop_i = i
				break
		if drop_i >= 0:
			letters.remove_at(drop_i)
		else:
			break
	return letter


func unread_count() -> int:
	## Strictly counts letters not yet read.
	var n := 0
	for l in letters:
		if not bool(l.get("read", false)):
			n += 1
	return n


func unclaimed_count() -> int:
	## Strictly counts letters with unclaimed attachments.
	var n := 0
	for l in letters:
		if not bool(l.get("claimed", true)):
			n += 1
	return n


func badge_count() -> int:
	## Drives mailbox red-flag & UI notification badge: either unread OR unclaimed attachment.
	var n := 0
	for l in letters:
		if not bool(l.get("read", false)) or not bool(l.get("claimed", true)):
			n += 1
	return n


func mark_read(mail_id: String) -> bool:
	for i in range(letters.size()):
		if String(letters[i].get("id", "")) == mail_id:
			if not bool(letters[i].get("read", false)):
				letters[i]["read"] = true
				return true
			return false
	return false


func claim_attachment(mail_id: String, pockets: IslePocketsScript, wallet: IsleWalletScript) -> Dictionary:
	var idx := -1
	for i in range(letters.size()):
		if String(letters[i].get("id", "")) == mail_id:
			idx = i
			break
	if idx < 0:
		return {"ok": false, "reason": "not_found"}
	var l := letters[idx]
	if bool(l.get("claimed", true)):
		return {"ok": false, "reason": "already_claimed"}
	var att_v: Variant = l.get("attachment", {})
	if not (att_v is Dictionary):
		return {"ok": false, "reason": "corrupt_attachment"}
	var att := att_v as Dictionary
	var item_id := String(att.get("item_id", ""))
	var qty := int(att.get("qty", 1)) if not item_id.is_empty() else 0
	var bells := int(att.get("bells", 0))
	if (not item_id.is_empty() and qty <= 0) or qty < 0 or bells < 0:
		return {"ok": false, "reason": "corrupt_attachment"}
	var var_s := String(att.get("variant", ""))
	var meta_v: Variant = att.get("meta", {})
	var meta_d: Dictionary = meta_v as Dictionary if meta_v is Dictionary else {}

	# Pre-check BOTH item space AND full Bell credit capacity BEFORE mutating anything!
	if not item_id.is_empty():
		if pockets == null or not pockets.can_add(item_id, qty, var_s, meta_d):
			return {"ok": false, "reason": "pocket_full"}
	if bells > 0:
		if wallet == null or not wallet.can_credit_bells(bells):
			return {"ok": false, "reason": "wallet_and_abd_full"}

	if not item_id.is_empty():
		pockets.add_item(item_id, qty, -1, var_s, meta_d)
	var to_pocket := 0
	var to_abd := 0
	if bells > 0:
		var cr := wallet.credit_bells(bells, true)
		to_pocket = int(cr.get("to_pocket", 0))
		to_abd = int(cr.get("to_abd", 0))

	l["claimed"] = true
	l["read"] = true
	letters[idx] = l
	return {
		"ok": true,
		"mail_id": mail_id,
		"item_id": item_id,
		"qty": qty,
		"bells": bells,
		"to_pocket": to_pocket,
		"to_abd": to_abd,
	}


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"mail_seq": _mail_seq,
		"letters": letters.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var raw_seq := int(d.get("mail_seq", 0))
	if raw_seq < 0:
		_import_corrupt_reasons.append("negative_mail_seq")
	_mail_seq = maxi(0, raw_seq)
	var seen_ids: Dictionary = {}
	var letters_v: Variant = d.get("letters", [])
	for lv in (letters_v as Array if letters_v is Array else []):
		if lv is Dictionary:
			var ld := (lv as Dictionary).duplicate(true)
			var lid := String(ld.get("id", ""))
			if lid.is_empty() or seen_ids.has(lid):
				_import_corrupt_reasons.append("invalid_or_duplicate_mail_id")
			seen_ids[lid] = true
			var att_lv: Variant = ld.get("attachment", {})
			if not (att_lv is Dictionary):
				_import_corrupt_reasons.append("corrupt_mail_attachment")
			var att: Dictionary = att_lv as Dictionary if att_lv is Dictionary else {}
			if not att.is_empty():
				var aiid := String(att.get("item_id", ""))
				if (not aiid.is_empty() and int(att.get("qty", 1)) <= 0) or int(att.get("qty", 0)) < 0 or int(att.get("bells", 0)) < 0:
					_import_corrupt_reasons.append("negative_mail_attachment")
			letters.append(ld)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_corrupt_reasons.duplicate()
	var seen: Dictionary = {}
	for l in letters:
		var lid := String(l.get("id", ""))
		if lid.is_empty() or seen.has(lid):
			errs.append("invalid_or_duplicate_mail_id")
		seen[lid] = true
		var att := l.get("attachment", {}) as Dictionary
		if not att.is_empty():
			var aiid := String(att.get("item_id", ""))
			if (not aiid.is_empty() and int(att.get("qty", 1)) <= 0) or int(att.get("qty", 0)) < 0 or int(att.get("bells", 0)) < 0:
				errs.append("negative_mail_attachment")
	return errs
