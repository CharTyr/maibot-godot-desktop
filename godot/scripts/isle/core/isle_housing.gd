extends RefCounted
class_name IsleHousingService
## Runtime invite registry & atomic resident relocation / co-living service (Phase 4A).
##
## Design boundaries:
##   - Invites are runtime-only (residents negotiate freely via chat/gateway; zero household voting).
##   - Only `invite.target_cid` may accept/decline a home invite (`unauthorized_actor` otherwise).
##   - Moving is strictly atomic inside IsleSession.commit_op:
##       * Wallet, pockets, closet, tool_ring, and personal keepsakes live on IsleResidentState and move automatically.
##       * Household furniture, building materials, food ingredients, public storage & fridge STAY with the old house
##         (even when 0 residents remain!).
##       * Items explicitly owned by target_cid (`personal_owner` / `owner_cid` / `gift_to`) placed/stored in the old house
##         are pre-checked for destination space BEFORE ANY mutation; insufficient space aborts cleanly with
##         `personal_items_need_space` and zero item loss.

const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHomesStoreScript = preload("res://scripts/isle/core/isle_homes_store.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
static func _commerce() -> Script: return load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script

var _invites: Dictionary = {} # invite_id -> {invite_id, inviter_cid, target_cid, target_home_id, created_ms}
var _invite_seq: int = 0


func reset_runtime() -> void:
	_invites.clear()
	_invite_seq = 0


static func is_item_personal_to(entry: Dictionary, cid: String) -> bool:
	var key := cid.strip_edges().to_lower()
	if key.is_empty() or entry.is_empty():
		return false
	var meta_v: Variant = entry.get("meta", null)
	if not (meta_v is Dictionary):
		return false
	var md := meta_v as Dictionary
	if String(md.get("personal_owner", "")).strip_edges().to_lower() == key:
		return true
	if String(md.get("owner_cid", "")).strip_edges().to_lower() == key:
		return true
	if String(md.get("gift_to", "")).strip_edges().to_lower() == key:
		return true
	return false


static func is_personal_belonging(entry: Dictionary) -> bool:
	## True when the entry is explicitly owned by any resident (`personal_owner` / `owner_cid` / `gift_to`);
	## such items move with their owner and must never be sold or consumed as shared stock.
	if entry.is_empty():
		return false
	var meta_v: Variant = entry.get("meta", null)
	if not (meta_v is Dictionary):
		return false
	var md := meta_v as Dictionary
	for k in ["personal_owner", "owner_cid", "gift_to"]:
		if not String(md.get(k, "")).strip_edges().is_empty():
			return true
	return false


func invite_to_home(
	k: Node,
	inviter_cid: String,
	target_cid: String,
	target_home_id: String = ""
) -> Dictionary:
	if k == null or k.get("homes") == null or k.get("residents") == null:
		return {"ok": false, "reason": "not_ready"}
	var inv := inviter_cid.strip_edges().to_lower()
	var tgt := target_cid.strip_edges().to_lower()
	if inv.is_empty() or tgt.is_empty() or inv == tgt:
		return {"ok": false, "reason": "invalid_target"}
	if not bool(k.call("is_playable_resident", inv)) or not bool(k.call("is_playable_resident", tgt)):
		return {"ok": false, "reason": "unknown_resident"}

	var hid := target_home_id.strip_edges()
	if hid.is_empty():
		hid = String(k.call("get_resident_home_id", inv)).strip_edges()
	if hid.is_empty() or not bool(k.homes.has_home(hid)):
		return {"ok": false, "reason": "unknown_home"}

	var hent: Dictionary = k.homes.get_home_entry(hid)
	var hkind := String(hent.get("kind", ""))
	var hpid := String(hent.get("placement_id", "")).strip_edges()
	if hkind == "partner_cabin":
		if tgt != IsleVillagersScript.MANAGER_ID:
			return {"ok": false, "reason": "partner_cabin_manager_only"}
		if bool(hent.get("cabin_pending", false)) or hpid.is_empty() or not k.tile_map.placements.has(hpid):
			return {"ok": false, "reason": "home_not_built"}
	elif hkind == "player_home":
		if hpid.is_empty() or not k.tile_map.placements.has(hpid):
			return {"ok": false, "reason": "home_not_built"}
	else:
		return {"ok": false, "reason": "invalid_home_kind"}

	var inv_home := String(k.call("get_resident_home_id", inv)).strip_edges()
	if inv_home != hid and inv != "clover":
		return {"ok": false, "reason": "not_home_resident"}
	if String(k.call("get_resident_home_id", tgt)).strip_edges() == hid:
		return {"ok": false, "reason": "already_in_home"}

	# Deduplicate any identical pending invite from same inviter -> target -> home
	for ex_id in _invites.keys():
		var ex: Dictionary = _invites[ex_id] as Dictionary
		if String(ex.get("inviter_cid", "")) == inv \
			and String(ex.get("target_cid", "")) == tgt \
			and String(ex.get("target_home_id", "")) == hid:
			return {
				"ok": true,
				"invite_id": String(ex_id),
				"inviter_cid": inv,
				"target_cid": tgt,
				"target_home_id": hid,
			}

	_invite_seq += 1
	var invite_id := "hinv_%04d" % _invite_seq
	_invites[invite_id] = {
		"invite_id": invite_id,
		"inviter_cid": inv,
		"target_cid": tgt,
		"target_home_id": hid,
		"created_ms": Time.get_ticks_msec(),
	}
	return {
		"ok": true,
		"invite_id": invite_id,
		"inviter_cid": inv,
		"target_cid": tgt,
		"target_home_id": hid,
	}


func respond_home_invite(
	k: Node,
	actor_cid: String,
	invite_id: String,
	accept: bool,
	req_id: String = "",
	req_payload: Dictionary = {}
) -> Dictionary:
	var actor := actor_cid.strip_edges().to_lower()
	var iid := invite_id.strip_edges()
	if iid.is_empty() or not _invites.has(iid):
		return {"ok": false, "reason": "invite_not_found"}
	var inv := (_invites[iid] as Dictionary).duplicate(true)
	# STRICT RULE: ONLY target_cid may answer an invite on their own behalf!
	if actor != String(inv.get("target_cid", "")):
		return {"ok": false, "reason": "unauthorized_actor"}
	var target_hid := String(inv.get("target_home_id", ""))
	if not accept:
		_invites.erase(iid)
		return {
			"ok": true,
			"accepted": false,
			"invite_id": iid,
			"target_home_id": target_hid,
		}
	var mv := move_resident_home(k, actor, actor, target_hid, false, req_id, req_payload)
	if bool(mv.get("ok", false)):
		_invites.erase(iid)
		var out := mv.duplicate(true)
		out["accepted"] = true
		out["invite_id"] = iid
		return out
	# Keep invite intact when move fails (e.g. personal_items_need_space) so resident can tidy and retry!
	var err_out := mv.duplicate(true)
	err_out["accepted"] = false
	err_out["invite_id"] = iid
	return err_out


func cancel_home_invite(_k: Node, actor_cid: String, invite_id: String) -> Dictionary:
	var actor := actor_cid.strip_edges().to_lower()
	var iid := invite_id.strip_edges()
	if iid.is_empty() or not _invites.has(iid):
		return {"ok": false, "reason": "invite_not_found"}
	var inv: Dictionary = _invites[iid] as Dictionary
	if actor != "player" and actor != String(inv.get("inviter_cid", "")) and actor != String(inv.get("target_cid", "")):
		return {"ok": false, "reason": "unauthorized_actor"}
	_invites.erase(iid)
	return {"ok": true, "cancelled": true, "invite_id": iid}


func list_invites_for(cid: String) -> Array[Dictionary]:
	## Strictly scoped to inviter and target ONLY (zero privacy leak to third parties!).
	var key := cid.strip_edges().to_lower()
	var out: Array[Dictionary] = []
	if key.is_empty():
		return out
	var keys: Array = _invites.keys()
	keys.sort()
	for iid_v in keys:
		var inv: Dictionary = _invites[iid_v] as Dictionary
		var inviter := String(inv.get("inviter_cid", ""))
		var target := String(inv.get("target_cid", ""))
		if inviter != key and target != key:
			continue
		out.append({
			"invite_id": String(inv.get("invite_id", iid_v)),
			"inviter_cid": inviter,
			"target_cid": target,
			"target_home_id": String(inv.get("target_home_id", "")),
			"direction": "incoming" if target == key else "outgoing",
		})
	return out


func _is_item_occupied_by_other(
	k: Node,
	src_home: IsleHomeScript,
	src_hid: String,
	rid: String,
	r_items: Array,
	idx: int,
	moving_cid: String
) -> bool:
	var item := r_items[idx] as Dictionary
	var uid := String(item.get("uid", ""))
	if uid.is_empty():
		return false
	if k.get("indoor_world") != null and bool(k.indoor_world.is_furniture_occupied(src_hid, rid, uid, moving_cid)):
		return true
	# 1. Check any OTHER resident's persisted bed occupancy in src_hid
	if k.residents != null:
		for other_cid in k.residents.list_resident_ids():
			if other_cid == moving_cid:
				continue
			var ost: Variant = k.residents.get_resident(other_cid)
			if ost == null or ost.home_id != src_hid:
				continue
			if not ost.body.bed.is_empty() \
				and String(ost.body.bed.get("room", "")) == rid \
				and String(ost.body.bed.get("uid", "")) == uid:
				return true
	# 2. Check runtime seat / dining / dish occupancy on the item or stacked group
	var group_indices := src_home.room_item_group_indices(r_items, idx, k.db)
	var self_bed_uid := ""
	var self_bed_room := ""
	var moving_st: Variant = k.residents.get_resident(moving_cid) if k.residents != null else null
	if moving_st != null and not moving_st.body.bed.is_empty():
		self_bed_room = String(moving_st.body.bed.get("room", ""))
		self_bed_uid = String(moving_st.body.bed.get("uid", ""))
	for gi in group_indices:
		var git := r_items[gi] as Dictionary
		var guid := String(git.get("uid", ""))
		var md_v: Variant = git.get("meta", null)
		if md_v is Dictionary:
			var md := md_v as Dictionary
			if int(md.get("served_portions", 0)) > 0 or bool(md.get("dining_active", false)):
				return true
			var occ_by := String(md.get("occupied_by", "")).strip_edges().to_lower()
			if not occ_by.is_empty() and occ_by != moving_cid:
				return true
			if bool(md.get("occupied", false)) and not (rid == self_bed_room and guid == self_bed_uid):
				return true
		if src_home.is_room_item_occupied(rid, git):
			# Allow moving if the ONLY occupant on this item is moving_cid's own sleeping bed or own seat!
			var is_own_bed_only := (rid == self_bed_room and guid == self_bed_uid)
			var is_own_seat_only := false
			if k.get("indoor_world") != null:
				var furn_occ: Dictionary = k.indoor_world.get_furniture_occupants(src_hid, rid, guid) as Dictionary
				if not furn_occ.is_empty():
					is_own_seat_only = true
					for sl_k in furn_occ.keys():
						var who_sl := String(furn_occ[sl_k]).strip_edges().to_lower()
						if not who_sl.is_empty() and who_sl != moving_cid:
							is_own_seat_only = false
							break
			if is_own_bed_only or is_own_seat_only:
				var player_seated_same := (
					moving_cid != "clover"
					and bool(k.get("_indoor_seated"))
					and String(k.get("_indoor_seat_uid")) == guid
					and k.has_method("get_active_stage_home_id")
					and String(k.call("get_active_stage_home_id")) == src_hid
				)
				if player_seated_same:
					return true
			else:
				return true
	return false


func _plan_personal_item_transfer(
	k: Node,
	src_home: IsleHomeScript,
	src_hid: String,
	dst_home: IsleHomeScript,
	tgt_pockets: IslePocketsScript,
	tgt_cid: String
) -> Dictionary:
	## Scans src_home for ALL items explicitly owned by tgt_cid (rooms + storage + fridge),
	## checks occupancy/surface constraints, and simulates exact placement into dst_home storage
	## (falling back to tgt_pockets) BEFORE mutating any live state!
	var items_to_move: Array[Dictionary] = []
	if src_home == null:
		return {"ok": true, "plan": items_to_move}

	if src_hid == IsleHomesStoreScript.HERO_HOME_ID and k.has_method("_sync_all_home_runtime_occupied_uids"):
		k.call("_sync_all_home_runtime_occupied_uids")

	# 1. Placed items across all rooms (sorted room_ids for determinism)
	var r_keys: Array = src_home.rooms.keys()
	r_keys.sort()
	for rid_v in r_keys:
		var rid := String(rid_v)
		var rd_v: Variant = src_home.rooms.get(rid, null)
		if not (rd_v is Dictionary):
			continue
		var rd := rd_v as Dictionary
		var r_items: Array = rd.get("items", []) as Array
		for idx in range(r_items.size()):
			var it_v: Variant = r_items[idx]
			if not (it_v is Dictionary):
				continue
			var it := it_v as Dictionary
			if not is_item_personal_to(it, tgt_cid):
				continue
			if _is_item_occupied_by_other(k, src_home, src_hid, rid, r_items, idx, tgt_cid):
				return {"ok": false, "reason": "item_occupied", "uid": String(it.get("uid", "")), "room_id": rid}
			# Prevent orphaning non-personal surface items atop a personal table host
			if k.db != null:
				for sj in IsleHomeScript.surface_indices(r_items, idx, k.db):
					var sit := r_items[sj] as Dictionary
					if not is_item_personal_to(sit, tgt_cid):
						return {"ok": false, "reason": "table_has_surface_items", "uid": String(it.get("uid", "")), "room_id": rid}
			var packed_meta := IsleHomeScript._packed_meta(rd, it)
			items_to_move.append({
				"source": "room",
				"room_id": rid,
				"uid": String(it.get("uid", "")),
				"item": {
					"id": String(it.get("id", "")),
					"qty": 1,
					"durability": int(it.get("durability", 0)),
					"variant": String(it.get("variant", "")),
					"meta": packed_meta,
				},
			})

	# 2. Storage items owned by tgt_cid
	for si in range(src_home.storage_items.size()):
		var st_it := src_home.storage_items[si] as Dictionary
		if is_item_personal_to(st_it, tgt_cid):
			items_to_move.append({
				"source": "storage",
				"idx": si,
				"item": st_it.duplicate(true),
			})

	# 3. Fridge items owned by tgt_cid
	for fi in range(src_home.fridge_items.size()):
		var fr_it := src_home.fridge_items[fi] as Dictionary
		if is_item_personal_to(fr_it, tgt_cid):
			items_to_move.append({
				"source": "fridge",
				"idx": fi,
				"item": fr_it.duplicate(true),
			})

	if items_to_move.is_empty():
		return {"ok": true, "plan": items_to_move}

	# Simulate EXACT destination placement using real cloned IsleHome storage & IslePockets!
	var sim_home: IsleHomeScript = null
	if dst_home != null and dst_home.get_storage_capacity() > 0:
		sim_home = IsleHomeScript.new()
		sim_home.stage = dst_home.stage
		sim_home.storage_upgrade_tier = dst_home.storage_upgrade_tier
		sim_home.independent_storage_capacity = dst_home.independent_storage_capacity
		sim_home.storage_items = dst_home.storage_items.duplicate(true)
		sim_home.bind_content_db(k.db)
	var sim_pockets: IslePocketsScript = null
	if tgt_pockets != null:
		sim_pockets = IslePocketsScript.new()
		sim_pockets.setup(k.db, tgt_pockets.capacity)
		sim_pockets.from_dict(tgt_pockets.to_dict())

	var summaries: Array[Dictionary] = []
	for i in range(items_to_move.size()):
		var entry := items_to_move[i]
		var it := entry["item"] as Dictionary
		var iid := String(it.get("id", ""))
		var qty := maxi(1, int(it.get("qty", 1)))
		var dur := int(it.get("durability", 0))
		var var_s := String(it.get("variant", ""))
		var meta: Dictionary = (it.get("meta", {}) as Dictionary).duplicate(true) if it.get("meta") is Dictionary else {}
		summaries.append({"id": iid, "qty": qty, "source": String(entry["source"])})
		if sim_home != null and sim_home.can_store_item(iid, qty, var_s, meta, k.db):
			sim_home._append_or_merge_storage(iid, qty, dur, var_s, meta, k.db)
			entry["dest"] = "storage"
			items_to_move[i] = entry
		elif sim_pockets != null and sim_pockets.can_add(iid, qty, var_s, meta):
			var ar := sim_pockets.add_item(iid, qty, dur if dur > 0 else -1, var_s, meta)
			if not bool(ar.get("ok", false)):
				return {
					"ok": false,
					"reason": "personal_items_need_space",
					"count": items_to_move.size(),
					"items": summaries,
				}
			entry["dest"] = "pockets"
			items_to_move[i] = entry
		else:
			return {
				"ok": false,
				"reason": "personal_items_need_space",
				"count": items_to_move.size(),
				"items": summaries,
			}

	return {"ok": true, "plan": items_to_move}


func move_resident_home(
	k: Node,
	actor_cid: String,
	target_cid: String,
	target_home_id: String,
	player_override: bool = false,
	req_id: String = "",
	req_payload: Dictionary = {}
) -> Dictionary:
	if k == null or k.get("session") == null or k.get("residents") == null or k.get("homes") == null:
		return {"ok": false, "reason": "not_ready"}
	var actor_key := "player" if player_override else actor_cid.strip_edges().to_lower()
	var tgt := target_cid.strip_edges().to_lower()
	var dst_hid := target_home_id.strip_edges()

	# Check persisted receipt BEFORE any mutable prechecks so retries replay idempotently!
	if not req_id.is_empty() and k.session.has_method("lookup_receipt"):
		var prior: Dictionary = k.session.call("lookup_receipt", actor_key, "move_resident_home", req_id, req_payload) as Dictionary
		if bool(prior.get("found", false)):
			return prior.get("result", {"ok": false, "reason": "request_id_conflict"}) as Dictionary

	if not player_override and actor_key != tgt:
		return {"ok": false, "reason": "unauthorized_actor"}
	if k.session.read_only or k.session.commit_unknown_locked:
		return {"ok": false, "reason": "read_only_session"}
	if k.onboarding == null or k.onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE:
		return {"ok": false, "reason": "onboarding_not_active"}
	if k.has_method("is_away_from_main_island") and bool(k.call("is_away_from_main_island")):
		return {"ok": false, "reason": "away_from_island"}
	if k.has_method("is_home_multiplayer") and bool(k.call("is_home_multiplayer")):
		return {"ok": false, "reason": "home_visit_active"}
	if not bool(k.call("is_playable_resident", tgt)):
		return {"ok": false, "reason": "unknown_resident"}
	if k.has_method("is_resident_swimming") and bool(k.call("is_resident_swimming", tgt)):
		return {"ok": false, "reason": "in_water"}
	if k.get("fishing") != null and k.fishing.has_method("is_resident_casting") and bool(k.fishing.call("is_resident_casting", tgt)):
		return {"ok": false, "reason": "fishing_active"}

	var st: Variant = k.residents.get_resident(tgt)
	if st == null:
		return {"ok": false, "reason": "unknown_resident"}
	# Sleeping/resting guard:
	# - Non-override (agent-initiated) moves ALWAYS reject sleeping/resting residents.
	# - Player-override moves wake a resident sleeping in their old home bed (`home_rest == true`),
	#   but still cleanly reject outdoor sleeping (`home_rest == false`).
	if st.body != null and String(st.body.mode) != "awake":
		if (not player_override) or (not bool(st.body.home_rest)):
			return {"ok": false, "reason": "sleeping" if String(st.body.mode) == "sleep" else "resting"}
	if dst_hid.is_empty() or not k.homes.has_home(dst_hid):
		return {"ok": false, "reason": "unknown_home"}
	var src_hid: String = String(st.home_id)
	if src_hid == dst_hid:
		return {"ok": false, "reason": "already_in_home"}

	var dst_ent: Dictionary = k.homes.get_home_entry(dst_hid)
	var dst_kind := String(dst_ent.get("kind", ""))
	var dst_pid := String(dst_ent.get("placement_id", "")).strip_edges()
	if dst_kind == "partner_cabin":
		if st.role != "manager":
			return {"ok": false, "reason": "partner_cabin_manager_only"}
		if bool(dst_ent.get("cabin_pending", false)) or dst_pid.is_empty() or not k.tile_map.placements.has(dst_pid):
			return {"ok": false, "reason": "home_not_built"}
	elif dst_kind == "player_home":
		if dst_pid.is_empty() or not k.tile_map.placements.has(dst_pid):
			return {"ok": false, "reason": "home_not_built"}
	else:
		return {"ok": false, "reason": "invalid_home_kind"}

	var src_home: IsleHomeScript = k.homes.get_home(src_hid) as IsleHomeScript
	var dst_home: IsleHomeScript = k.homes.get_home(dst_hid) as IsleHomeScript
	var tgt_pockets: IslePocketsScript = k.get_resident_pockets(tgt) as IslePocketsScript

	# Pre-check personal item transfer capacity & occupancy BEFORE entering commit_op!
	var plan_res := _plan_personal_item_transfer(k, src_home, src_hid, dst_home, tgt_pockets, tgt)
	if not bool(plan_res.get("ok", false)):
		return plan_res
	var plan: Array = plan_res.get("plan", []) as Array

	var released_bed_room := ""
	var released_bed_uid := ""
	var tx_res: Dictionary = k.session.commit_op(actor_key, "move_resident_home", func() -> Dictionary:
		var live_st: Variant = k.residents.get_resident(tgt)
		if live_st == null:
			return {"ok": false, "reason": "unknown_resident"}
		if String(live_st.home_id) == dst_hid:
			return {"ok": false, "reason": "already_in_home"}
		var live_src: IsleHomeScript = k.homes.get_home(src_hid) as IsleHomeScript
		var live_dst: IsleHomeScript = k.homes.get_home(dst_hid) as IsleHomeScript
		var live_pk: IslePocketsScript = k.get_resident_pockets(tgt) as IslePocketsScript

		# 1. Atomically transfer personal items from old house -> destination storage/pockets
		if live_src != null and not plan.is_empty():
			var rm_room_uids: Dictionary = {} # room_id -> {uid: true}
			var rm_storage_idxs: Array[int] = []
			var rm_fridge_idxs: Array[int] = []
			for pe_v in plan:
				var pe := pe_v as Dictionary
				var src_k := String(pe.get("source", ""))
				if src_k == "room":
					var r_id := String(pe.get("room_id", ""))
					if not rm_room_uids.has(r_id):
						rm_room_uids[r_id] = {}
					(rm_room_uids[r_id] as Dictionary)[String(pe.get("uid", ""))] = true
				elif src_k == "storage":
					rm_storage_idxs.append(int(pe.get("idx", -1)))
				elif src_k == "fridge":
					rm_fridge_idxs.append(int(pe.get("idx", -1)))

			for r_id_k in rm_room_uids.keys():
				var r_id := String(r_id_k)
				if not live_src.rooms.has(r_id):
					continue
				var rd := (live_src.rooms[r_id] as Dictionary).duplicate(true)
				var r_items: Array = (rd.get("items", []) as Array).duplicate(true)
				var uid_set := rm_room_uids[r_id] as Dictionary
				var kept: Array = []
				var live_tm: Variant = k.get("tile_map")
				for it_v in r_items:
					var u := String((it_v as Dictionary).get("uid", ""))
					if uid_set.has(u):
						for sw_k in IsleHomeScript.SWITCHES:
							if rd.get(sw_k) is Dictionary:
								(rd[sw_k] as Dictionary).erase(u)
						# Drop sold-out pins anchored to the furniture that leaves (move commit snapshots every module incl. tile_map).
						if live_tm != null:
							_commerce().call("clear_pins_for_indoor_item_or_host", live_tm, src_hid, r_id, it_v as Dictionary, k.db)
					else:
						kept.append(it_v)
				rd["items"] = kept
				live_src.rooms[r_id] = rd

			if not rm_storage_idxs.is_empty():
				rm_storage_idxs.sort()
				var st_arr := live_src.edit_storage()
				for ri in range(rm_storage_idxs.size() - 1, -1, -1):
					var si := rm_storage_idxs[ri]
					if si >= 0 and si < st_arr.size():
						st_arr.remove_at(si)

			if not rm_fridge_idxs.is_empty():
				rm_fridge_idxs.sort()
				for fi in range(rm_fridge_idxs.size() - 1, -1, -1):
					var fidx := rm_fridge_idxs[fi]
					if fidx >= 0 and fidx < live_src.fridge_items.size():
						live_src.fridge_items.remove_at(fidx)

			for pe_v in plan:
				var pe := pe_v as Dictionary
				var it := pe["item"] as Dictionary
				var iid := String(it.get("id", ""))
				var qty := maxi(1, int(it.get("qty", 1)))
				var dur := int(it.get("durability", 0))
				var var_s := String(it.get("variant", ""))
				var meta: Dictionary = (it.get("meta", {}) as Dictionary).duplicate(true) if it.get("meta") is Dictionary else {}
				if String(pe.get("dest", "")) == "storage" and live_dst != null:
					live_dst._append_or_merge_storage(iid, qty, dur, var_s, meta, k.db)
				elif live_pk != null:
					var add_r := live_pk.add_item(iid, qty, dur if dur > 0 else -1, var_s, meta)
					if not bool(add_r.get("ok", false)):
						return {"ok": false, "reason": "personal_items_need_space"}
				else:
					return {"ok": false, "reason": "personal_items_need_space"}

		# 2. Wake / release old bed occupancy cleanly if resting/sleeping in old home
		var woke_bed := false
		if live_st.body != null:
			var had_home_bed: bool = bool(live_st.body.home_rest) or not (live_st.body.bed as Dictionary).is_empty()
			if had_home_bed:
				released_bed_room = String(live_st.body.bed.get("room", ""))
				released_bed_uid = String(live_st.body.bed.get("uid", ""))
				live_st.body.home_rest = false
				live_st.body.bed = {}
				if live_st.body.mode != "awake":
					live_st.body.mode = "awake"
					live_st.body.sleep_at = 0
					woke_bed = true

		# 3. Update resident's authoritative home_id
		live_st.home_id = dst_hid

		# 4. Record factual journal entry
		if k.villagers != null and k.villagers.life != null:
			var r_nm := String(k.call("get_resident_display_name", tgt))
			var h_nm := String(k.homes.get_home_display_name(dst_hid, k.residents, k.onboarding, k.db))
			k.villagers.life.record(
				k,
				"move_home",
				"%s搬进了%s" % [r_nm, h_nm],
				{
					"char_id": tgt,
					"from_home_id": src_hid,
					"to_home_id": dst_hid,
					"moved_personal_items": plan.size(),
				},
				[tgt]
			)

		return {
			"ok": true,
			"char_id": tgt,
			"from_home_id": src_hid,
			"to_home_id": dst_hid,
			"moved_personal_items": plan.size(),
			"woke_old_bed": woke_bed,
		}
	, req_id, req_payload)

	if bool(tx_res.get("ok", false)) and not bool(tx_res.get("replayed", false)):
		if not released_bed_room.is_empty() and not released_bed_uid.is_empty() and src_home != null:
			src_home.set_runtime_occupied_uid(released_bed_room, released_bed_uid, false)
		var was_on_src_stage: bool = k.has_method("is_resident_on_active_stage") and bool(k.call("is_resident_on_active_stage", tgt))
		var vacated_src_indoor := false
		if k.get("indoor_world") != null:
			k.indoor_world.stand_up_for(k, tgt, true)
			if bool(k.indoor_world.is_in_home(tgt, src_hid)):
				var ex_mv: Dictionary = k.indoor_world.exit_home_for(k, tgt, true) as Dictionary
				vacated_src_indoor = bool(ex_mv.get("ok", false))
		if bool(tx_res.get("woke_old_bed", false)):
			if k.has_method("clear_resident_rest_visuals"):
				k.call("clear_resident_rest_visuals", tgt)
			if tgt == "clover" and k.get("hero_life") != null:
				k.hero_life.resume_after_rest = false
		# Prune any pending invites for tgt -> dst_hid now that they reside there
		var stale_invs: Array[String] = []
		for iid_k in _invites.keys():
			var inv_d: Dictionary = _invites[iid_k] as Dictionary
			if String(inv_d.get("target_cid", "")) == tgt and String(inv_d.get("target_home_id", "")) == dst_hid:
				stale_invs.append(String(iid_k))
		for sid in stale_invs:
			_invites.erase(sid)
		if k.has_method("reconcile_stage_after_resident_vacated_home"):
			k.call("reconcile_stage_after_resident_vacated_home", tgt, src_hid, vacated_src_indoor or int(tx_res.get("moved_personal_items", 0)) > 0, was_on_src_stage)
		else:
			var src_site := "home:player" if src_hid == IsleHomesStoreScript.HERO_HOME_ID else ("home:" + src_hid)
			if (int(tx_res.get("moved_personal_items", 0)) > 0 or vacated_src_indoor) \
				and k.has_method("is_interior_active") and bool(k.call("is_interior_active")) \
				and k.get("_interior_stage") != null and is_instance_valid(k.get("_interior_stage")) and String(k._interior_stage.site_id) == src_site:
				k._interior_stage.reconcile(true)
				if k.get("indoor_world") != null:
					k.indoor_world.sync_stage_residents(k)
		if k.get("indoor_world") != null:
			k.indoor_world.invalidate_room_walk(src_hid)
			k.indoor_world.sync_all_homes_runtime_occupancy(k)
		if k.get("ui_root") != null:
			k.ui_root.refresh_all_views()
	return tx_res
