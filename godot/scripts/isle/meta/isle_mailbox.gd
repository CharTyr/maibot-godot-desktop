extends RefCounted
class_name IsleMailbox
## Authoritative ACNH Island Mailbox with atomic attachment claim, wallet overflow->ABD safety,
## strict unread vs unclaimed separation, and zero duplication.

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

const MAX_LETTERS: int = 80

var bulletin_notes: Array[Dictionary] = []
var letters: Array[Dictionary] = [] # [{id, sender, title, body, day_key, read, attachment: {item_id, qty, variant, meta, bells}, claimed}]
var _mail_seq: int = 0
var _import_corrupt_reasons: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	bulletin_notes.clear()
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
	var clean_att := _sanitize_delivery_attachment(attachment)
	var has_att := not clean_att.is_empty()
	var letter := {
		"id": mid,
		"sender": sender,
		"title": title,
		"body": body,
		"day_key": day_key,
		"read": false,
		"attachment": clean_att,
		"claimed": not has_att,
	}
	letters.push_front(letter)
	# Trim oldest already-claimed letters first if over cap (never drops unclaimed packages!).
	# If all >MAX_LETTERS are unclaimed, consolidate Bells / identical system stacks to bound backlog.
	while letters.size() > MAX_LETTERS:
		var drop_i := -1
		for i in range(letters.size() - 1, -1, -1):
			if bool(letters[i].get("claimed", true)):
				drop_i = i
				break
		if drop_i >= 0:
			letters.remove_at(drop_i)
		elif not _consolidate_unclaimed_backlog():
			break
	return letter


static func _sanitize_delivery_attachment(attachment: Dictionary) -> Dictionary:
	if attachment.is_empty():
		return {}
	var out: Dictionary = {}
	var raw_iid: Variant = attachment.get("item_id", "")
	var item_id := String(raw_iid).strip_edges() if (raw_iid is String) else ""
	if not item_id.is_empty():
		var qty_raw: Variant = attachment.get("qty", 1)
		var qty := int(qty_raw) if (qty_raw is int or qty_raw is float) else 0
		if qty > 0:
			out["item_id"] = item_id
			out["qty"] = qty
			var var_v: Variant = attachment.get("variant", "")
			if var_v is String and not (var_v as String).is_empty():
				out["variant"] = String(var_v)
			var meta_v: Variant = attachment.get("meta", {})
			if meta_v is Dictionary and not (meta_v as Dictionary).is_empty():
				out["meta"] = (meta_v as Dictionary).duplicate(true)
	var bells_raw: Variant = attachment.get("bells", 0)
	var bells := int(bells_raw) if (bells_raw is int or bells_raw is float) else 0
	if bells > 0:
		out["bells"] = bells
	return out


func _consolidate_unclaimed_backlog() -> bool:
	## Auto-merges oldest unclaimed system backlog letters past MAX_LETTERS without losing items or Bells.
	# 1. Merge two oldest unclaimed Bells-only letters.
	var bell_only_indices: Array[int] = []
	for i in range(letters.size() - 1, -1, -1):
		var ld := letters[i] as Dictionary
		if bool(ld.get("claimed", true)):
			continue
		var att_v: Variant = ld.get("attachment", {})
		if not (att_v is Dictionary):
			continue
		var att := att_v as Dictionary
		if String(att.get("item_id", "")).is_empty() and int(att.get("bells", 0)) > 0:
			bell_only_indices.append(i)
			if bell_only_indices.size() >= 2:
				var older_i := bell_only_indices[0]
				var newer_i := bell_only_indices[1]
				var old_att := (letters[older_i] as Dictionary).get("attachment", {}) as Dictionary
				var new_att := (letters[newer_i] as Dictionary).get("attachment", {}) as Dictionary
				var sum_b := int(old_att.get("bells", 0)) + int(new_att.get("bells", 0))
				if sum_b <= IsleWalletScript.ABD_CAP:
					new_att["bells"] = sum_b
					(letters[newer_i] as Dictionary)["attachment"] = new_att
					letters.remove_at(older_i)
					return true
				bell_only_indices.pop_front()
	# 2. Merge two oldest unclaimed identical stackable item-only letters (no custom meta, combined qty <= 10).
	for i in range(letters.size() - 1, 0, -1):
		var la := letters[i] as Dictionary
		if bool(la.get("claimed", true)):
			continue
		var atta_v: Variant = la.get("attachment", {})
		if not (atta_v is Dictionary):
			continue
		var atta := atta_v as Dictionary
		var iid_a := String(atta.get("item_id", ""))
		var qa := int(atta.get("qty", 0))
		if iid_a.is_empty() or qa <= 0 or int(atta.get("bells", 0)) > 0:
			continue
		var ma_v: Variant = atta.get("meta", {})
		if ma_v is Dictionary and not (ma_v as Dictionary).is_empty():
			continue
		var va := String(atta.get("variant", ""))
		for j in range(i - 1, -1, -1):
			var lb := letters[j] as Dictionary
			if bool(lb.get("claimed", true)):
				continue
			var attb_v: Variant = lb.get("attachment", {})
			if not (attb_v is Dictionary):
				continue
			var attb := attb_v as Dictionary
			if String(attb.get("item_id", "")) != iid_a or String(attb.get("variant", "")) != va or int(attb.get("bells", 0)) > 0:
				continue
			var mb_v: Variant = attb.get("meta", {})
			if mb_v is Dictionary and not (mb_v as Dictionary).is_empty():
				continue
			var qb := int(attb.get("qty", 0))
			if qb > 0 and qa + qb <= 10:
				attb["qty"] = qa + qb
				lb["attachment"] = attb
				letters[j] = lb
				letters.remove_at(i)
				return true
	# 3. Fold an oldest Bells-only letter's Bells into another oldest unclaimed letter.
	if not bell_only_indices.is_empty():
		var src_i := bell_only_indices[0]
		var src_att := (letters[src_i] as Dictionary).get("attachment", {}) as Dictionary
		var src_b := int(src_att.get("bells", 0))
		for j in range(letters.size() - 1, -1, -1):
			if j == src_i:
				continue
			var dst_l := letters[j] as Dictionary
			if bool(dst_l.get("claimed", true)):
				continue
			var dst_att_v: Variant = dst_l.get("attachment", {})
			if not (dst_att_v is Dictionary):
				continue
			var dst_att := dst_att_v as Dictionary
			var dst_b := int(dst_att.get("bells", 0))
			if src_b > 0 and dst_b + src_b <= IsleWalletScript.ABD_CAP:
				dst_att["bells"] = dst_b + src_b
				dst_l["attachment"] = dst_att
				letters[j] = dst_l
				letters.remove_at(src_i)
				return true
	return false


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
	var meta_d: Dictionary = (meta_v as Dictionary) if (meta_v is Dictionary) else {}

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


func claim_all_attachments(
	pockets: IslePocketsScript,
	wallet: IsleWalletScript,
	_home: Variant = null
) -> Dictionary:
	## Single-transaction batch claim over all unclaimed letters.
	## Skips full-pocket item letters instead of head-of-line blocking later Bells / stackable letters!
	var pending_ids: Array[String] = []
	for l in letters:
		if not bool(l.get("claimed", true)):
			var att_v: Variant = l.get("attachment", {})
			if att_v is Dictionary and not (att_v as Dictionary).is_empty():
				pending_ids.append(String(l.get("id", "")))
	if pending_ids.is_empty():
		return {
			"ok": false,
			"claimed_count": 0,
			"claimed": 0,
			"skipped_count": 0,
			"skipped": 0,
			"claimed_ids": [],
			"items_claimed": 0,
			"bells_claimed": 0,
			"to_pocket": 0,
			"to_abd": 0,
			"reason": "nothing_to_claim",
			"skip_reason": "",
		}
	var claimed_ids: Array[String] = []
	var skipped_count := 0
	var first_skip_reason := ""
	var items_claimed := 0
	var bells_claimed := 0
	var total_to_pocket := 0
	var total_to_abd := 0
	for mid in pending_ids:
		var cr := claim_attachment(mid, pockets, wallet)
		if bool(cr.get("ok", false)):
			claimed_ids.append(mid)
			items_claimed += int(cr.get("qty", 0))
			bells_claimed += int(cr.get("bells", 0))
			total_to_pocket += int(cr.get("to_pocket", 0))
			total_to_abd += int(cr.get("to_abd", 0))
		else:
			skipped_count += 1
			if first_skip_reason.is_empty():
				first_skip_reason = String(cr.get("reason", "claim_failed"))
	var claimed_count := claimed_ids.size()
	return {
		"ok": claimed_count > 0,
		"claimed_count": claimed_count,
		"claimed": claimed_count,
		"skipped_count": skipped_count,
		"skipped": skipped_count,
		"claimed_ids": claimed_ids,
		"items_claimed": items_claimed,
		"bells_claimed": bells_claimed,
		"to_pocket": total_to_pocket,
		"to_abd": total_to_abd,
		"reason": "" if claimed_count > 0 else first_skip_reason,
		"skip_reason": first_skip_reason,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_label: String = "") -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv):
			_import_corrupt_reasons.append("non_integer_%s" % (err_label if not err_label.is_empty() else key))
			return default_val
		return int(fv)
	_import_corrupt_reasons.append("invalid_type_%s" % (err_label if not err_label.is_empty() else key))
	return default_val


static func clean_note(raw: String) -> String:
	var clean := ""
	for i in raw.length():
		var c := raw.unicode_at(i)
		if c >= 32 and (c < 127 or c >= 160):
			clean += char(c)
		if clean.length() == 120:
			break
	return clean.strip_edges()


func append_note(note: Dictionary) -> bool:
	var clean := clean_note(String(note.get("text", "")))
	if clean.is_empty() or String(note.get("note_id", "")).is_empty():
		return false
	for old in bulletin_notes:
		if old.note_id == note.note_id:
			return false
	bulletin_notes.append({"note_id":String(note.note_id), "text":clean, "author_fp":String(note.get("author_fp","")),
		"author_home":String(note.get("author_home","")), "author_name":String(note.get("author_name","")),
		"utc_ms":int(note.get("utc_ms",0)), "game_date_label":String(note.get("game_date_label",""))})
	while bulletin_notes.size() > 32:
		bulletin_notes.pop_front()
	return true


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"mail_seq": _mail_seq,
		"bulletin_notes": bulletin_notes.duplicate(true),
		"letters": letters.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	if d.get("bulletin_notes") is Array:
		for note in d.bulletin_notes.slice(-32):
			if note is Dictionary and note.get("text") is String:
				append_note(note)
	var raw_seq := _read_strict_int(d, "mail_seq", 0, "mail_seq")
	if raw_seq < 0:
		_import_corrupt_reasons.append("negative_mail_seq")
	var raw_letters: Variant = d.get("letters", [])
	if not (raw_letters is Array):
		_import_corrupt_reasons.append("invalid_letters_type")
		_mail_seq = maxi(0, raw_seq)
		return
	var max_id_seq := 0
	for lv in (raw_letters as Array):
		if not (lv is Dictionary):
			_import_corrupt_reasons.append("invalid_letter_entry")
			continue
		var ld := (lv as Dictionary).duplicate(true)
		var lid_v: Variant = ld.get("id", "")
		var lid := String(lid_v) if (lid_v is String) else ""
		if not (lid_v is String):
			ld["id"] = ""
		elif lid.begins_with("mail_"):
			var suf := lid.substr(5)
			if suf.is_valid_int():
				max_id_seq = maxi(max_id_seq, int(suf))
		if ld.has("attachment"):
			var att_v: Variant = ld["attachment"]
			if not (att_v is Dictionary):
				_import_corrupt_reasons.append("invalid_attachment_type")
				ld["attachment"] = {}
			else:
				var att := att_v as Dictionary
				if att.has("qty"):
					_read_strict_int(att, "qty", 0, "mail_attachment_qty")
				if att.has("bells"):
					_read_strict_int(att, "bells", 0, "mail_attachment_bells")
				if att.has("meta") and not (att["meta"] is Dictionary):
					_import_corrupt_reasons.append("invalid_attachment_meta_type")
					att["meta"] = {}
		letters.append(ld)
	if d.has("mail_seq") and raw_seq >= 0 and max_id_seq > raw_seq:
		_import_corrupt_reasons.append("mail_seq_behind_letters")
	_mail_seq = maxi(maxi(0, raw_seq), max_id_seq)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_corrupt_reasons.duplicate()
	var seen: Dictionary = {}
	var max_id_seq := 0
	for l in letters:
		var lid := String(l.get("id", ""))
		if lid.is_empty() or seen.has(lid):
			errs.append("invalid_or_duplicate_mail_id")
		seen[lid] = true
		if lid.begins_with("mail_"):
			var suf := lid.substr(5)
			if suf.is_valid_int():
				max_id_seq = maxi(max_id_seq, int(suf))
		var att_v: Variant = l.get("attachment", {})
		if not (att_v is Dictionary):
			errs.append("invalid_attachment_type")
			continue
		var att := att_v as Dictionary
		if not att.is_empty():
			var aiid := String(att.get("item_id", ""))
			if (not aiid.is_empty() and int(att.get("qty", 1)) <= 0) or int(att.get("qty", 0)) < 0 or int(att.get("bells", 0)) < 0:
				errs.append("negative_mail_attachment")
	if _mail_seq < max_id_seq:
		errs.append("mail_seq_behind_letters")
	return errs
