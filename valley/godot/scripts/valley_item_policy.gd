extends RefCounted
## Mai Valley · 物品归属、权限、借用、赠予与跨岛召回策略（面向 preload 使用）
## 严格落实基础玩法第三节：私有/家庭共有/全岛公共权限、离线主人不可请求/不可唤醒、
## 给予(give)/借用(borrow)/展示(show)流转，以及离岛自动归还（含嵌套容器内借用物）。

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")

const VALID_OFFER_MODES: PackedStringArray = ["give", "borrow", "show"]
const PRIVATE_CONTENT_KINDS: PackedStringArray = ["diary", "letter", "private_note", "journal_note"]
const CASUAL_USE_VERBS: PackedStringArray = ["use", "sit", "play", "listen", "warm", "move_local", "read"]
const PASSIVE_VIEW_VERBS: PackedStringArray = ["inspect", "look", "observe", "view"]
const RESTRICTED_TAKE_VERBS: PackedStringArray = [
	"take", "pickup", "take_away", "stow", "consume", "eat", "drink",
	"cook_ingredient", "sell", "give", "destroy", "remove", "redecorate",
]
const MODIFY_VERBS: PackedStringArray = ["modify", "continue_wip", "edit", "cook_continue", "craft_continue"]

var pending_offers: Dictionary = {} # offer_id -> offer dict
var next_offer_seq: int = 1


static func _norm(s: String) -> String:
	return s.strip_edges().to_lower()


static func _is_private_content(it: Dictionary) -> bool:
	var kind := _norm(String(it.get("kind", "")))
	if kind in PRIVATE_CONTENT_KINDS:
		return true
	if bool(it.get("private_content", false)):
		return true
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary and bool((st_v as Dictionary).get("private_content", false)):
		return true
	return false


static func _is_hospitality_item(it: Dictionary) -> bool:
	if bool(it.get("hospitality", false)):
		return true
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary:
		var st: Dictionary = st_v
		if bool(st.get("hospitality", false)) or bool(st.get("shared_for_guests", false)):
			return true
	return false


static func _is_wip_item(it: Dictionary) -> bool:
	var st_v: Variant = it.get("state", null)
	if not (st_v is Dictionary):
		return false
	var st: Dictionary = st_v
	if bool(st.get("in_progress", false)) or bool(st.get("semi_finished", false)):
		return true
	if _norm(String(st.get("work_state", ""))) == "in_progress":
		return true
	for prog_k in ["cooking_progress", "craft_progress"]:
		if st.has(prog_k):
			var p := float(st.get(prog_k, 0.0))
			if p > 0.0 and p < 0.9999:
				return true
	return false


static func _has_explicit_consent(it: Dictionary, actor_l: String, context: Dictionary) -> bool:
	if bool(context.get("consented", false)):
		return true
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary:
		var consented_v: Variant = (st_v as Dictionary).get("consented_actors", null)
		if consented_v is Array:
			for ca in (consented_v as Array):
				if _norm(String(ca)) == actor_l:
					return true
	return false


static func _is_household_member(it: Dictionary, actor_l: String, context: Dictionary) -> bool:
	if context.has("is_household_member"):
		return bool(context.get("is_household_member", false))
	if context.has("household_members") and context["household_members"] is Array:
		for m in (context["household_members"] as Array):
			if _norm(String(m)) == actor_l:
				return true
		return false
	var top_hm: Variant = it.get("household_members", null)
	if top_hm is Array:
		for m1 in (top_hm as Array):
			if _norm(String(m1)) == actor_l:
				return true
		return false
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary and (st_v as Dictionary).has("household_members"):
		var hm: Variant = (st_v as Dictionary)["household_members"]
		if hm is Array:
			for m2 in (hm as Array):
				if _norm(String(m2)) == actor_l:
					return true
			return false
	return false


static func _deny_or_request(owner_online: bool, reason_online: String = "owner_consent_required") -> Dictionary:
	if not owner_online:
		return {
			"ok": false,
			"allowed": false,
			"needs_consent": true,
			"can_request": false,
			"wake_owner": false,
			"reason": "owner_offline",
		}
	return {
		"ok": false,
		"allowed": false,
		"needs_consent": true,
		"can_request": true,
		"wake_owner": true,
		"reason": reason_online,
	}


static func _allow(reason: String = "") -> Dictionary:
	return {
		"ok": true,
		"allowed": true,
		"needs_consent": false,
		"can_request": false,
		"wake_owner": false,
		"reason": reason,
	}


func can_use(
	item_ledger,
	actor_id: String,
	item_id: String,
	verb: String,
	owner_online: bool = true,
	context: Dictionary = {}
) -> Dictionary:
	if item_ledger == null or not item_ledger.items.has(item_id):
		return {"ok": false, "allowed": false, "needs_consent": false, "can_request": false, "wake_owner": false, "reason": "item_not_found"}
	var actor_l := _norm(actor_id)
	if actor_l.is_empty():
		return {"ok": false, "allowed": false, "needs_consent": false, "can_request": false, "wake_owner": false, "reason": "invalid_actor"}
	var v := _norm(verb)
	if v.is_empty():
		v = "use"

	var it: Dictionary = item_ledger.items[item_id]
	var scope := _norm(String(it.get("owner_scope", "private")))
	var owner_l := _norm(String(it.get("owner_id", "")))
	var creator_l := _norm(String(it.get("creator_id", "")))
	var loan_v: Variant = it.get("loan", null)
	var loan_d: Dictionary = loan_v if loan_v is Dictionary else {}
	var borrower_l := _norm(String(loan_d.get("borrower_id", "")))
	var is_loaned := not borrower_l.is_empty() and not _norm(String(loan_d.get("lender_id", ""))).is_empty()

	var is_owner := (not owner_l.is_empty()) and (owner_l == actor_l)
	var is_borrower := is_loaned and borrower_l == actor_l
	var is_private_content := _is_private_content(it)
	var is_hospitality := _is_hospitality_item(it)
	var is_wip := _is_wip_item(it)
	var consented := _has_explicit_consent(it, actor_l, context)
	var in_household := _is_household_member(it, actor_l, context)
	var st: Dictionary = it.get("state", {}) if it.get("state", null) is Dictionary else {}
	var is_consumable := bool(st.get("consumable", false)) or (_norm(String(it.get("kind", ""))) in ["food", "drink", "ingredient", "seed"])

	# Returning a loan is ALWAYS allowed for the borrower (even if owner is offline).
	if v == "return" or v == "return_loan":
		if is_borrower or is_owner:
			return _allow("loan_return")
		return {"ok": false, "allowed": false, "needs_consent": false, "can_request": false, "wake_owner": false, "reason": "not_borrower"}

	# Private diaries, letters, and personal notes require owner identity or explicit consent for any read/view/open/use.
	if is_private_content:
		if is_owner or consented:
			return _allow("owner_or_consented")
		return _deny_or_request(owner_online, "owner_consent_required")

	# Modifying or continuing someone else's semi-finished work (WIP) always requires creator/owner consent.
	if is_wip and (v in MODIFY_VERBS):
		var wip_owner := creator_l if not creator_l.is_empty() else owner_l
		if wip_owner.is_empty() or wip_owner == actor_l or consented:
			return _allow("wip_owner_or_consented")
		return _deny_or_request(owner_online, "owner_consent_required")

	# Passive observation of non-private items is always allowed.
	if v in PASSIVE_VIEW_VERBS:
		return _allow("passive_view")

	# Owner has full authority (except if currently loaned to someone else and trying to sell/consume directly).
	if is_owner:
		if is_loaned and (v in ["sell", "destroy", "give"]):
			return {"ok": false, "allowed": false, "needs_consent": false, "can_request": false, "wake_owner": false, "reason": "item_currently_loaned"}
		return _allow("owner")

	# Active borrower can use, read (non-private), carry/stow, but cannot sell/give/modify/consume someone else's loaned item without consent.
	if is_borrower:
		if v in CASUAL_USE_VERBS or v in ["stow", "hold", "carry", "equip"]:
			return _allow("borrower")
		if consented:
			return _allow("borrower_consented")
		if v in ["sell", "give", "destroy"]:
			return {"ok": false, "allowed": false, "needs_consent": false, "can_request": false, "wake_owner": false, "reason": "borrower_cannot_transfer"}
		return _deny_or_request(owner_online, "owner_consent_required")

	# Unowned items (owner_id == "") have no ownership; strictly block sell/destroy/give.
	if owner_l.is_empty() and (v in ["sell", "destroy", "give"]):
		return {
			"ok": false,
			"allowed": false,
			"needs_consent": false,
			"can_request": false,
			"wake_owner": false,
			"reason": "public_item_not_transferable" if scope == "public" else "unowned_item",
		}

	# Public scope: open to island residents for daily use and public hospitality/consumables (never sell/destroy someone else's public facility).
	if scope == "public":
		if v in ["sell", "destroy", "give"]:
			return {"ok": false, "allowed": false, "needs_consent": false, "can_request": false, "wake_owner": false, "reason": "public_item_not_transferable"}
		if v in MODIFY_VERBS and is_wip and not consented:
			return _deny_or_request(owner_online, "owner_consent_required")
		return _allow("public")

	# Household scope: household members can directly use, take, and consume shared items even when owner is offline!
	if scope == "household":
		if in_household:
			if v in ["sell", "destroy", "give"]:
				if consented:
					return _allow("household_consented")
				return _deny_or_request(owner_online, "owner_consent_required")
			if v in MODIFY_VERBS and not consented:
				return _deny_or_request(owner_online, "owner_consent_required")
			return _allow("household_shared")
		# Visitor / non-household member
		if is_hospitality and (v in CASUAL_USE_VERBS or v in ["take", "consume", "eat", "drink"]):
			return _allow("hospitality")
		if (v in CASUAL_USE_VERBS) and not is_consumable and not bool(st.get("locked", false)):
			return _allow("casual_non_consumable")
		if consented:
			return _allow("consented")
		return _deny_or_request(owner_online, "owner_consent_required")

	# Private scope (non-owner, non-borrower):
	if is_hospitality and (v in CASUAL_USE_VERBS or v in ["take", "consume", "eat", "drink"]):
		return _allow("hospitality")

	# Casual non-consumable, non-private daily use & local moving allowed unless locked/wip.
	if (v in CASUAL_USE_VERBS) and not is_consumable and not is_wip and not bool(st.get("locked", false)):
		return _allow("casual_non_consumable")

	if consented:
		return _allow("consented")

	if v in RESTRICTED_TAKE_VERBS or v in MODIFY_VERBS or is_consumable:
		return _deny_or_request(owner_online, "owner_consent_required")

	return _deny_or_request(owner_online, "owner_consent_required")


static func _is_ordinary_gift(it: Dictionary) -> bool:
	if _is_private_content(it):
		return false
	var st_v: Variant = it.get("state", null)
	if st_v is Dictionary and bool((st_v as Dictionary).get("requires_explicit_acceptance", false)):
		return false
	return true


static func _append_provenance(it: Dictionary, entry: Dictionary) -> void:
	var prov: Array = []
	if it.get("provenance", null) is Array:
		prov = (it["provenance"] as Array).duplicate(true)
	prov.append(entry)
	it["provenance"] = prov


static func _deposit_to_holder(
	item_ledger,
	it: Dictionary,
	holder_id: String,
	prefer_held: bool = false,
	require_backpack: bool = false
) -> Dictionary:
	var clean_h := holder_id.strip_edges()
	var iid := String(it.get("item_id", ""))
	if not iid.is_empty() and not item_ledger.get_surface_carried_items(iid).is_empty():
		return {"ok": false, "reason": "surface_not_empty"}
	if prefer_held and item_ledger.get_held_item_for(clean_h).is_empty():
		it["location"] = {"kind": "held", "holder_id": clean_h}
		return {"ok": true, "location_kind": "held"}
	var sub_depth: int = item_ledger.get_subtree_depth(iid) if not iid.is_empty() else 0
	if 1 + sub_depth > ItemLedger.MAX_CONTAINER_DEPTH:
		return {"ok": false, "reason": "container_depth_exceeded"}
	var slot_i: int = item_ledger.find_free_backpack_slot(clean_h)
	if slot_i >= 0:
		it["location"] = {
			"kind": "backpack",
			"holder_id": clean_h,
			"slot_idx": slot_i,
		}
		return {"ok": true, "location_kind": "backpack", "slot_idx": slot_i}
	if require_backpack:
		return {"ok": false, "reason": "recipient_backpack_full"}
	it["location"] = {
		"kind": "storage",
		"owner_id": clean_h,
	}
	return {"ok": true, "location_kind": "storage"}


func offer_item(
	item_ledger,
	from_id: String,
	to_id: String,
	item_id: String,
	mode: String,
	note: String = ""
) -> Dictionary:
	if item_ledger == null or not item_ledger.items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var clean_from := from_id.strip_edges()
	var clean_to := to_id.strip_edges()
	var clean_mode := _norm(mode)
	if clean_from.is_empty() or clean_to.is_empty():
		return {"ok": false, "reason": "invalid_actor"}
	if _norm(clean_from) == _norm(clean_to):
		return {"ok": false, "reason": "cannot_offer_self"}
	if not (clean_mode in VALID_OFFER_MODES):
		return {"ok": false, "reason": "invalid_mode"}

	var it: Dictionary = item_ledger.items[item_id]
	var loc: Dictionary = it.get("location", {})
	if String(loc.get("kind", "")) == "listed":
		return {"ok": false, "reason": "item_listed"}
	var from_l := _norm(clean_from)
	var owner_l := _norm(String(it.get("owner_id", "")))
	var root_holder_l := _norm(item_ledger.get_root_holder_id(item_id))
	var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
	var is_loaned := not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty()

	if clean_mode == "give":
		if is_loaned:
			return {"ok": false, "reason": "cannot_give_loaned_item"}
		if not owner_l.is_empty() and owner_l != from_l:
			return {"ok": false, "reason": "not_owner"}
		if root_holder_l != from_l:
			return {"ok": false, "reason": "not_possessed"}
		if not item_ledger.get_surface_carried_items(item_id).is_empty():
			return {"ok": false, "reason": "surface_not_empty"}
	elif clean_mode == "borrow":
		if is_loaned:
			return {"ok": false, "reason": "already_loaned"}
		if not owner_l.is_empty() and owner_l != from_l:
			return {"ok": false, "reason": "not_owner"}
		if root_holder_l != from_l:
			return {"ok": false, "reason": "not_possessed"}
		if not item_ledger.get_surface_carried_items(item_id).is_empty():
			return {"ok": false, "reason": "surface_not_empty"}
	elif clean_mode == "show":
		var can_show := (owner_l == from_l) or (root_holder_l == from_l) or (is_loaned and _norm(String(loan_d.get("borrower_id", ""))) == from_l)
		if not can_show:
			return {"ok": false, "reason": "not_possessed"}

	var offer_id := "offer_%04d_%s" % [next_offer_seq, item_id]
	next_offer_seq += 1
	var offer := {
		"offer_id": offer_id,
		"from_id": clean_from,
		"to_id": clean_to,
		"item_id": item_id,
		"mode": clean_mode,
		"note": note,
		"status": "pending",
		"ordinary_gift": _is_ordinary_gift(it),
		"created_at_unix": int(Time.get_unix_time_from_system()),
	}
	pending_offers[offer_id] = offer.duplicate(true)
	return {
		"ok": true,
		"offer": offer,
		"requires_response": clean_mode != "show",
		"reason": "",
	}


func resolve_offer(
	item_ledger,
	offer: Dictionary,
	accept: bool,
	target_holder: String = "",
	options: Dictionary = {}
) -> Dictionary:
	if item_ledger == null:
		return {"ok": false, "reason": "invalid_ledger"}
	var item_id := String(offer.get("item_id", "")).strip_edges()
	if item_id.is_empty() or not item_ledger.items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var mode := _norm(String(offer.get("mode", "")))
	if not (mode in VALID_OFFER_MODES):
		return {"ok": false, "reason": "invalid_mode"}
	var from_id := String(offer.get("from_id", "")).strip_edges()
	var recipient := target_holder.strip_edges()
	if recipient.is_empty():
		recipient = String(offer.get("to_id", "")).strip_edges()
	if recipient.is_empty():
		return {"ok": false, "reason": "invalid_recipient"}

	var offer_id := String(offer.get("offer_id", "")).strip_edges()
	if _norm(String(offer.get("status", "pending"))) != "pending":
		return {"ok": false, "reason": "offer_not_pending"}
	if not offer_id.is_empty():
		if not pending_offers.has(offer_id):
			return {"ok": false, "reason": "offer_not_pending"}
		var stored_offer: Dictionary = pending_offers[offer_id]
		if _norm(String(stored_offer.get("status", "pending"))) != "pending":
			return {"ok": false, "reason": "offer_not_pending"}

	var it: Dictionary = item_ledger.items[item_id]
	var resolved_offer := offer.duplicate(true)

	# "show": recipient views the item, altering NEITHER holder NOR ownership.
	if mode == "show":
		if not offer_id.is_empty():
			pending_offers.erase(offer_id)
		resolved_offer["status"] = "viewed" if accept else "dismissed"
		return {
			"ok": true,
			"accepted": accept,
			"mode": "show",
			"item": it.duplicate(true),
			"offer": resolved_offer,
			"reason": "",
		}

	if not accept:
		if not offer_id.is_empty():
			pending_offers.erase(offer_id)
		resolved_offer["status"] = "declined"
		return {
			"ok": true,
			"accepted": false,
			"mode": mode,
			"item": it.duplicate(true),
			"offer": resolved_offer,
			"reason": "declined",
		}

	var now_unix := int(Time.get_unix_time_from_system())
	var day_serial := int(options.get("day_serial", 0))
	var recipient_online := bool(options.get("recipient_online", true))
	var note := String(offer.get("note", ""))
	var from_l := _norm(from_id)
	var cur_loc: Dictionary = it.get("location", {})
	if String(cur_loc.get("kind", "")) == "listed":
		return {"ok": false, "reason": "item_listed"}
	var cur_root_h := _norm(item_ledger.get_root_holder_id(item_id))
	if cur_root_h.is_empty() or cur_root_h != from_l:
		return {"ok": false, "reason": "giver_not_possessing"}
	var require_bag := not bool(options.get("allow_storage_fallback", false))

	if mode == "give":
		var loan_d: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
		if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
			return {"ok": false, "reason": "cannot_give_loaned_item"}
		var owner_l := _norm(String(it.get("owner_id", "")))
		if not owner_l.is_empty() and owner_l != from_l:
			return {"ok": false, "reason": "owner_changed"}
		if not recipient_online and not _is_ordinary_gift(it):
			return {"ok": false, "reason": "recipient_offline_special_gift"}

		var dep := _deposit_to_holder(item_ledger, it, recipient, bool(options.get("prefer_held", false)), require_bag)
		if not bool(dep.get("ok", false)):
			return dep
		if not offer_id.is_empty():
			pending_offers.erase(offer_id)
		it["owner_id"] = recipient
		it["owner_scope"] = "private"
		it.erase("loan")
		var existing_origin: Dictionary = it.get("origin", {}) if it.get("origin", null) is Dictionary else {}
		if existing_origin.is_empty():
			it["origin"] = {
				"kind": "gift",
				"actor_id": recipient,
				"from_id": from_id,
				"message": note,
				"day_serial": day_serial,
				"timestamp_unix": now_unix,
			}
		_append_provenance(it, {
			"action": "give",
			"from_id": from_id,
			"to_id": recipient,
			"message": note,
			"accepted_by": "agent" if recipient_online else "local_sim",
			"day_serial": day_serial,
			"timestamp_unix": now_unix,
		})
		ItemLedger._bump_revision(it)
		resolved_offer["status"] = "accepted"
		return {
			"ok": true,
			"accepted": true,
			"mode": "give",
			"accepted_by": "agent" if recipient_online else "local_sim",
			"item": it.duplicate(true),
			"offer": resolved_offer,
			"reason": "",
		}

	if mode == "borrow":
		var cur_loan: Dictionary = it.get("loan", {}) if it.get("loan", null) is Dictionary else {}
		if not cur_loan.is_empty() and not String(cur_loan.get("borrower_id", "")).strip_edges().is_empty():
			return {"ok": false, "reason": "already_loaned"}
		var lender_id := String(it.get("owner_id", "")).strip_edges()
		if lender_id.is_empty():
			lender_id = from_id
			it["owner_id"] = lender_id
		elif _norm(lender_id) != from_l:
			return {"ok": false, "reason": "owner_changed"}

		var dep_b := _deposit_to_holder(item_ledger, it, recipient, bool(options.get("prefer_held", false)), require_bag)
		if not bool(dep_b.get("ok", false)):
			return dep_b
		if not offer_id.is_empty():
			pending_offers.erase(offer_id)
		# Keep owner_id unchanged; record active loan metadata.
		it["loan"] = {
			"lender_id": lender_id,
			"borrower_id": recipient,
			"loaned_at_unix": now_unix,
		}
		_append_provenance(it, {
			"action": "borrow",
			"from_id": lender_id,
			"to_id": recipient,
			"message": note,
			"day_serial": day_serial,
			"timestamp_unix": now_unix,
		})
		ItemLedger._bump_revision(it)
		resolved_offer["status"] = "accepted"
		return {
			"ok": true,
			"accepted": true,
			"mode": "borrow",
			"item": it.duplicate(true),
			"offer": resolved_offer,
			"reason": "",
		}

	return {"ok": false, "reason": "invalid_mode"}


func return_loan(item_ledger, item_id: String, _owner_online: bool = false) -> Dictionary:
	# Always succeeds regardless of whether lender/owner Agent is online or offline.
	if item_ledger == null or not item_ledger.items.has(item_id):
		return {"ok": false, "reason": "item_not_found"}
	var it: Dictionary = item_ledger.items[item_id]
	var loan_v: Variant = it.get("loan", null)
	if not (loan_v is Dictionary) or (loan_v as Dictionary).is_empty():
		return {"ok": false, "reason": "not_loaned"}
	var loan_d: Dictionary = loan_v
	var lender_id := String(loan_d.get("lender_id", "")).strip_edges()
	var borrower_id := String(loan_d.get("borrower_id", "")).strip_edges()
	if lender_id.is_empty() or borrower_id.is_empty():
		return {"ok": false, "reason": "not_loaned"}

	# If the borrowed item is itself a container holding the borrower's own non-loaned items,
	# evacuate those items to the borrower first so we never confiscate the borrower's belongings.
	var borrower_l := _norm(borrower_id)
	var direct_children: Array[Dictionary] = item_ledger.get_container_children(item_id)
	for ch in direct_children:
		var ch_id := String(ch.get("item_id", ""))
		if not item_ledger.items.has(ch_id):
			continue
		var ch_it: Dictionary = item_ledger.items[ch_id]
		var ch_loan: Dictionary = ch_it.get("loan", {}) if ch_it.get("loan", null) is Dictionary else {}
		var ch_lender_l := _norm(String(ch_loan.get("lender_id", "")))
		var ch_owner_l := _norm(String(ch_it.get("owner_id", "")))
		if ch_lender_l.is_empty() and (ch_owner_l == borrower_l or ch_owner_l.is_empty()):
			_deposit_to_holder(item_ledger, ch_it, borrower_id, false)
			ItemLedger._bump_revision(ch_it)

	var dep := _deposit_to_holder(item_ledger, it, lender_id, false)
	if not bool(dep.get("ok", false)):
		return dep
	it["owner_id"] = lender_id
	it.erase("loan")
	_append_provenance(it, {
		"action": "return_loan",
		"from_id": borrower_id,
		"to_id": lender_id,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})
	ItemLedger._bump_revision(it)
	return {
		"ok": true,
		"item_id": item_id,
		"lender_id": lender_id,
		"borrower_id": borrower_id,
		"item": it.duplicate(true),
		"reason": "",
	}


func recall_all_cross_island_loans(item_ledger, visitor_id: String) -> Dictionary:
	if item_ledger == null:
		return {"ok": false, "reason": "invalid_ledger", "returned_count": 0, "returned_item_ids": []}
	var visitor_l := _norm(visitor_id)
	if visitor_l.is_empty():
		return {"ok": false, "reason": "invalid_visitor", "returned_count": 0, "returned_item_ids": []}

	# Collect loaned items held/borrowed by visitor, including items deeply nested inside containers!
	# Return deepest items first so nested borrowed items inside containers detach cleanly before any outer borrowed container.
	var candidates: Array[Dictionary] = []
	for iid_k in item_ledger.items.keys():
		var iid := String(iid_k)
		var it: Dictionary = item_ledger.items[iid]
		var loan_v: Variant = it.get("loan", null)
		var has_loan := (loan_v is Dictionary) and not (loan_v as Dictionary).is_empty()
		var borrower_l := _norm(String((loan_v as Dictionary).get("borrower_id", ""))) if has_loan else ""
		var root_holder_l := _norm(item_ledger.get_root_holder_id(iid))
		var should_recall := false
		if has_loan and (borrower_l == visitor_l or root_holder_l == visitor_l):
			should_recall = true
		if should_recall:
			var depth_i: int = item_ledger.get_container_depth(iid)
			candidates.append({"item_id": iid, "depth": depth_i})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := int(a["depth"])
		var db := int(b["depth"])
		if da != db:
			return da > db
		return String(a["item_id"]) < String(b["item_id"])
	)

	var returned_ids: Array[String] = []
	var details: Array[Dictionary] = []
	for cand in candidates:
		var cid := String(cand["item_id"])
		var res := return_loan(item_ledger, cid, false)
		if bool(res.get("ok", false)):
			returned_ids.append(cid)
			details.append({
				"item_id": cid,
				"lender_id": String(res.get("lender_id", "")),
				"borrower_id": String(res.get("borrower_id", "")),
			})

	return {
		"ok": true,
		"visitor_id": visitor_id,
		"returned_count": returned_ids.size(),
		"returned_item_ids": returned_ids,
		"details": details,
		"reason": "",
	}
