extends Node
class_name IsleHarborSharedItems
## Phase 4 Crash-Safe Harbor Shared Furniture & Atomic Ground Gift Drops Manager.
## - Crash-safe escrow persisted inside existing v8 module `IsleNookMiles.harbor_escrow`
##   (omitted from save when empty for 0 diff; reconciled automatically on boot, return home, & room switch).
## - Shared Furniture (`harbor_place` / `harbor_stow`):
##   * <= 2 furniture per player, strictly enforces `IsleHarborGen.is_harbor_no_place_cell`
##   * Uploads custom `ugc_*` blueprints (<= 8 KB) via `/blob/:hash`
##   * Re-validates every remote blueprint locally via `IsleUgcValidator` (S0-S7) & caps remote blueprints at <= 256
##   * Invalid/over-cap remote blueprints safely fall back to plain wooden stool (`furn_camp_stool`)
##   * Co-sit via `"furn:<uid>:<slot>"`, owner-only stow (non-owners never see stow).
## - Ground Gift Drops (`harbor_drop` / `item_claim` -> `drop_claimed`):
##   * Strictly bans currency, vouchers, tickets, harbor_pass, kits, unsellable/key_item, equipped & locked items
##   * Atomic server-authoritative claim reconciles owner escrow & delivers signed 0 G `harbor_gift` to winner.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleTabletopSchemaScript = preload("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
const HomeSnapshot = preload("res://scripts/isle/social/isle_home_snapshot.gd")

const DROP_MODELS_PER_FRAME := 8
const MAX_FURN_PER_PLAYER: int = 2
const MAX_DROPS_PER_PLAYER: int = 5
const MAX_REMOTE_HARBOR_BLUEPRINTS: int = 256
const MAX_INTERACT_DIST_TILES: float = 5.0
const FALLBACK_FURN_ITEM_ID: String = "furn_camp_stool"

const BANNED_DROP_EXACT_IDS: PackedStringArray = [
	"bell_bag",
	"bells_bag",
	"bell_voucher",
	"coins_voucher",
	"nook_miles_ticket",
	"harbor_pass",
	"camp_tent_kit",
	"partner_cabin_kit",
	"tailor_kit",
]
const BANNED_DROP_CATEGORIES: PackedStringArray = [
	"bell_bag",
	"bells_bag",
	"currency",
	"voucher",
	"pass",
	"ticket",
	"kit",
]
const BANNED_PLACE_IDS: PackedStringArray = [
	"camp_tent_kit",
	"partner_cabin_kit",
	"tailor_kit",
	"harbor_pass",
	"nook_miles_ticket",
	"bell_voucher",
	"coins_voucher",
]

var kernel: Node = null
var net_client: Variant = null
var harbor_identity: IsleHarborIdentityScript = null
var harbor_excursion: Variant = null
var db: Variant = null
var catalog: ValleyCatalog = null
var ugc_registry: Variant = null
var pockets: Variant = null
var home: Variant = null
var nook_miles: Variant = null
var session: Variant = null

var drops_root: Node3D = null
var _placed_furniture: Dictionary = {} # furn_uid -> Dictionary (wire furn + pid + render_item_id)
var _ground_drops: Dictionary = {} # drop_uid -> Dictionary (wire drop + visual_node)
var _pending_mutations: Array[Dictionary] = [] # Unified FIFO: [{op: "furn_place"|"item_drop", escrow_id, item_id, gx, gz, client_drop_id}]
var _seq: int = 0
var _scene_epoch := 0
var _furniture_acres := {}
var _pending_drop_visuals: Array[String] = []
var _reserved_claims: Dictionary = {}
var _uploading_drops: Dictionary = {}
var _web_gift_acks: Dictionary = {}
var _web_drop_sends: Dictionary = {}

# Ephemeral Harbor remote blueprint cache (capped at 256, purged cleanly on Harbor exit)
var _remote_bp_item_ids: Dictionary = {} # bp_hash -> ephemeral item_id
var _remote_bp_rejected: Dictionary = {} # bp_hash -> reject_reason
var _pending_furn_bp_uids: Dictionary = {} # bp_hash -> Array[String furn_uid]
var _pending_gift_bp_claims: Dictionary = {} # bp_hash -> Array[Dictionary claim_ctx]
var _pending_tabletop_gift_downloads: Dictionary = {} # recovery_id -> Dictionary {recovery_id, box_ref, required_hashes, collected_blobs, missing_hashes, granted_item, meta, status}


func setup(
	p_kernel: Node,
	p_net: Variant,
	p_identity: IsleHarborIdentityScript,
	p_excursion: Variant,
	p_db: Variant,
	p_catalog: ValleyCatalog,
	p_ugc: Variant,
	p_pockets: Variant,
	p_home: Variant,
	p_nook_miles: Variant,
	p_session: Variant
) -> void:
	set_process(false)
	kernel = p_kernel
	net_client = p_net
	harbor_identity = p_identity
	harbor_excursion = p_excursion
	db = p_db
	catalog = p_catalog
	ugc_registry = p_ugc
	pockets = p_pockets
	home = p_home
	nook_miles = p_nook_miles
	session = p_session
	if ugc_registry != null and ugc_registry.has_method("has_free_tabletop_slot"):
		ugc_registry.reserved_gift_slots = _reserved_gift_slots
	if net_client != null and net_client is Object and net_client.has_signal("welcome_received"):
		var cb := Callable(self, "_on_net_welcome_retry_tabletop_gifts")
		if not net_client.is_connected("welcome_received", cb):
			net_client.connect("welcome_received", cb)
	call_deferred("_auto_retry_pending_tabletop_gifts_after_boot")


func _on_net_welcome_retry_tabletop_gifts(_msg: Dictionary) -> void:
	_hydrate_pending_tabletop_gifts_from_save()
	if not _pending_tabletop_gift_downloads.is_empty():
		retry_pending_tabletop_gift_downloads()


func _auto_retry_pending_tabletop_gifts_after_boot() -> void:
	if session != null and (bool(session.get("read_only")) or bool(session.get("commit_unknown_locked"))):
		return
	_hydrate_pending_tabletop_gifts_from_save()
	if not _pending_tabletop_gift_downloads.is_empty():
		retry_pending_tabletop_gift_downloads()


func ensure_drops_root(parent_node: Node3D) -> Node3D:
	if drops_root != null and is_instance_valid(drops_root):
		if parent_node != null and drops_root.get_parent() != parent_node:
			if drops_root.get_parent() != null:
				drops_root.get_parent().remove_child(drops_root)
			parent_node.add_child(drops_root)
		return drops_root
	drops_root = Node3D.new()
	drops_root.name = "HarborDropsRoot"
	if parent_node != null:
		parent_node.add_child(drops_root)
	else:
		add_child(drops_root)
	return drops_root


static func _safe_node3d(v: Variant) -> Node3D:
	if v != null and is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func flush_pending_gift_bp_claims() -> int:
	## P0-5: Commits any already server-confirmed won UGC gifts whose blueprint download hasn't finished yet,
	## so returning home or switching rooms NEVER silently discards a won gift!
	if _pending_gift_bp_claims.is_empty():
		return 0
	var count := 0
	var pending_copy := _pending_gift_bp_claims.duplicate(true)
	_pending_gift_bp_claims.clear()
	for h_k in pending_copy.keys():
		var claims_v: Variant = pending_copy[h_k]
		if not (claims_v is Array):
			continue
		for cl_v in (claims_v as Array):
			if not (cl_v is Dictionary):
				continue
			var cl := cl_v as Dictionary
			if cl.get("tracked", false):
				continue # The room replays this receipt on reconnect.
			var meta_d: Dictionary = (cl.get("meta", {}) as Dictionary).duplicate(true) if (cl.get("meta") is Dictionary) else {}
			meta_d["harbor_gift"] = true
			meta_d["sell_price_override"] = 0
			var duid_fl := String(cl.get("drop_uid", ""))
			var ocid_fl := String(cl.get("owner_cid", ""))
			if ocid_fl.is_empty() and nook_miles != null:
				ocid_fl = String(nook_miles.gift_owner_cids.get(duid_fl, ""))
			_commit_received_harbor_gift(FALLBACK_FURN_ITEM_ID, clampi(int(cl.get("qty", 1)), 1, 99), String(cl.get("variant", "")), meta_d, duid_fl, ocid_fl)
			count += 1
	return count


func clear_runtime_scene(purge_ephemeral_bps: bool = true, replacing := false) -> void:
	_scene_epoch += 1
	for uid in _uploading_drops:
		_refund_single_escrow_id(uid)
	_uploading_drops.clear()
	for uid in _web_drop_sends:
		if nook_miles != null and nook_miles.gift_reservations.has(uid):
			_release_claim(uid)
	_web_drop_sends.clear()
	_reserved_claims.clear()
	# Flush pending won UGC gifts BEFORE clearing runtime queues!
	flush_pending_gift_bp_claims()
	var hmap := _get_harbor_map()
	for uid_k in _placed_furniture.keys():
		var rec := _placed_furniture[uid_k] as Dictionary
		var pid := String(rec.get("pid", ""))
		if hmap != null and not pid.is_empty() and hmap.placements.has(pid):
			_track_footprint(hmap.remove_placement(pid))
	_placed_furniture.clear()
	if not replacing:
		_flush_furniture()
	_pending_drop_visuals.clear()
	set_process(false)

	for d_k in _ground_drops.keys():
		var drec := _ground_drops[d_k] as Dictionary
		var vn := _safe_node3d(drec.get("visual_node", null))
		if vn != null:
			vn.queue_free()
	_ground_drops.clear()
	_pending_mutations.clear()
	_pending_furn_bp_uids.clear()
	if purge_ephemeral_bps:
		_purge_ephemeral_remote_blueprints()


func _purge_ephemeral_remote_blueprints() -> void:
	for h_k in _remote_bp_item_ids.keys():
		var iid := String(_remote_bp_item_ids[h_k])
		# Only unregister ephemeral harbor remote IDs (never remove permanent island UGC items!)
		if ugc_registry != null and ugc_registry.defs.has(iid):
			continue
		if db != null and db.has_method("unregister_runtime_item"):
			db.call("unregister_runtime_item", iid)
		if catalog != null and catalog.blocks.has(iid) and not catalog.is_builtin_block(iid):
			catalog.blocks.erase(iid)
	_remote_bp_item_ids.clear()
	_remote_bp_rejected.clear()


func get_remote_blueprint_count() -> int:
	return _remote_bp_item_ids.size()


func get_remote_blueprint_reject_reason(bp_hash: String) -> String:
	return String(_remote_bp_rejected.get(bp_hash.strip_edges().to_lower(), ""))


func get_placed_furniture_count() -> int:
	return _placed_furniture.size()


func _count_pending_mutations(op_name: String) -> int:
	var n := 0
	for m in _pending_mutations:
		if String(m.get("op", "")) == op_name:
			n += 1
	return n


func get_my_placed_count() -> int:
	var my_fp := _my_fp_id()
	var n := 0
	for rec_v in _placed_furniture.values():
		if String((rec_v as Dictionary).get("owner_fp", "")) == my_fp:
			n += 1
	return n + _count_pending_mutations("furn_place")


func get_ground_drops_copy() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d_v in _ground_drops.values():
		var d := d_v as Dictionary
		var clean := d.duplicate(true)
		clean.erase("visual_node")
		out.append(clean)
	return out


func get_placed_furniture_by_uid(furn_uid: String) -> Dictionary:
	if _placed_furniture.has(furn_uid):
		return (_placed_furniture[furn_uid] as Dictionary).duplicate(true)
	return {}


func _my_fp_id() -> String:
	return harbor_identity.fp_id if (harbor_identity != null and harbor_identity.has_identity()) else "local_solo"


func _get_harbor_map() -> IsleTileMapScript:
	if kernel != null and kernel.has_method("is_home_multiplayer") and kernel.is_home_multiplayer():
		return kernel.tile_map
	if harbor_excursion != null:
		return harbor_excursion.get("harbor_map") as IsleTileMapScript
	return null


func _get_harbor_nav() -> RefCounted:
	if kernel != null and kernel.has_method("is_home_multiplayer") and kernel.is_home_multiplayer():
		return kernel.tile_nav
	if harbor_excursion != null:
		return harbor_excursion.get("harbor_nav") as RefCounted
	return null


func _track_footprint(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	var first := IsleTileMapScript.cell_to_acre(entry.cx, entry.cz)
	var last := IsleTileMapScript.cell_to_acre(entry.cx + entry.w - 1, entry.cz + entry.h - 1)
	for az in range(first.y, last.y + 1):
		for ax in range(first.x, last.x + 1):
			_furniture_acres[Vector2i(ax,az)] = true


func _flush_furniture() -> void:
	if _furniture_acres.is_empty():
		return
	var acres := _furniture_acres.keys()
	_furniture_acres.clear()
	var hnav := _get_harbor_nav()
	if hnav != null:
		hnav.patch_acres(acres)
	if kernel != null and kernel.world_props != null and kernel.world_props.tile_map == _get_harbor_map():
		var center: Vector2i = kernel._get_visual_view_acre(acres.front())
		kernel.world_props.request_camera_stream(center, kernel._get_stream_radius(), true)


# =============================================================================
# Phase 5B: Per-Resident Ownership & Single-Settlement Helpers
# =============================================================================
func _resolve_active_actor_cid(explicit_cid: String = "") -> String:
	var clean := explicit_cid.strip_edges().to_lower()
	if not clean.is_empty():
		return clean
	if kernel != null and is_instance_valid(kernel):
		if (kernel.has_method("is_on_harbor") and bool(kernel.call("is_on_harbor"))) or (kernel.has_method("is_visiting_home") and bool(kernel.call("is_visiting_home"))):
			if kernel.has_method("get_traveler_cid"):
				var tr := String(kernel.call("get_traveler_cid")).strip_edges().to_lower()
				if not tr.is_empty():
					return tr
		if kernel.has_method("is_home_multiplayer") and bool(kernel.call("is_home_multiplayer")):
			var ctl := String(kernel.get("controlled_cid")).strip_edges().to_lower()
			if kernel.has_method("is_playable_resident") and bool(kernel.call("is_playable_resident", ctl)):
				return ctl
	return "clover"


func _get_main_session() -> Variant:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_main_session"):
		var ms: Variant = kernel.call("get_main_session")
		if ms != null:
			return ms
	return session


func _get_pockets_for(cid: String) -> Variant:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_pockets"):
		var pk: Variant = kernel.call("get_resident_pockets", cid)
		if pk != null:
			return pk
	return pockets


func _get_home_for(cid: String) -> Variant:
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_home"):
		var rh: Variant = kernel.call("get_resident_home", cid)
		if rh != null:
			return rh
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_home"):
		var hh: Variant = kernel.call("get_home", "home_clover")
		if hh != null:
			return hh
	return home


# =============================================================================
# Crash-Safe Escrow Reconciliation
# =============================================================================
func _deliver_snapshot_to_pockets_or_storage(snap: Dictionary, target_cid: String = "") -> Dictionary:
	var iid := String(snap.get("id", "")).strip_edges()
	var qty := maxi(1, int(snap.get("qty", 1)))
	var dur := int(snap.get("durability", -1))
	var var_s := String(snap.get("variant", ""))
	var raw_m: Variant = snap.get("meta", {})
	var meta_d: Dictionary = (raw_m as Dictionary).duplicate(true) if (raw_m is Dictionary) else {}
	meta_d = IsleTreesScript.preserve_harbor_gift_meta(meta_d, meta_d)
	if iid.is_empty():
		return {"ok": false, "reason": "empty_item"}
	if db != null and not db.has_item(iid):
		return {"ok": false, "reason": "unknown_item"}
	var eff_cid := target_cid.strip_edges().to_lower()
	if eff_cid.is_empty() or (kernel != null and is_instance_valid(kernel) and kernel.has_method("is_playable_resident") and not bool(kernel.call("is_playable_resident", eff_cid))):
		eff_cid = _resolve_active_actor_cid() if target_cid.strip_edges().is_empty() else "clover"
	var dst_pockets: Variant = _get_pockets_for(eff_cid)
	var dst_home: Variant = _get_home_for(eff_cid)
	if dst_pockets != null and dst_pockets.can_add(iid, qty, var_s, meta_d):
		var add_r: Dictionary = dst_pockets.add_item(iid, qty, dur, var_s, meta_d) as Dictionary
		if bool(add_r.get("ok", false)):
			return {"ok": true, "dest": "pockets", "item_id": iid, "qty": qty, "owner_cid": eff_cid}
	if dst_home != null and dst_home.has_method("can_store_item") and bool(dst_home.call("can_store_item", iid, qty, var_s, meta_d, db)):
		dst_home.call("_append_or_merge_storage", iid, qty, maxi(0, dur), var_s, meta_d, db)
		return {"ok": true, "dest": "storage", "item_id": iid, "qty": qty, "owner_cid": eff_cid}
	# P0-1: Both pockets and home.storage are full (or house stage == 0 tent) -> safe migration_overflow fallback (0 rollback, 0 item loss!)
	if dst_home != null and dst_home.get("migration_overflow") is Array:
		var mo: Array = dst_home.get("migration_overflow") as Array
		mo.append({
			"id": iid,
			"qty": qty,
			"durability": maxi(0, dur),
			"variant": var_s,
			"meta": meta_d.duplicate(true),
		})
		return {"ok": true, "dest": "migration_overflow", "item_id": iid, "qty": qty, "owner_cid": eff_cid}
	return {"ok": false, "reason": "no_destination"}


func reconcile_harbor_escrow(show_toast_on_overflow: bool = true) -> Dictionary:
	## Atomically restores ALL unclaimed Harbor escrow items (placed furniture + unclaimed ground drops)
	## back to each entry's recorded `owner_cid` pockets/storage/overflow!
	if nook_miles == null or nook_miles.harbor_escrow.is_empty():
		return {"ok": true, "returned_count": 0, "to_pockets": 0, "to_storage": 0, "to_overflow": 0}
	var main_sess: Variant = _get_main_session()
	if main_sess != null and (bool(main_sess.get("read_only")) or bool(main_sess.get("commit_unknown_locked"))):
		return {"ok": false, "reason": "session_read_only"}

	var do_reconcile := func() -> Dictionary:
		var entries: Array[Dictionary] = nook_miles.pop_all_harbor_escrow()
		var to_pockets := 0
		var to_storage := 0
		var to_overflow := 0
		var failed_back: Array[Dictionary] = []
		for entry in entries:
			# A tracked drop can have been claimed while offline. Only its room can settle it.
			if not String(entry.get("gift_room", "")).is_empty():
				nook_miles.add_harbor_escrow(entry)
				continue
			var snap: Dictionary = entry.get("slot_snapshot", {}) as Dictionary
			var owner_cid := String(entry.get("owner_cid", "clover"))
			var dr := _deliver_snapshot_to_pockets_or_storage(snap, owner_cid)
			if bool(dr.get("ok", false)):
				var dst := String(dr.get("dest", ""))
				if dst == "storage":
					to_storage += 1
				elif dst == "migration_overflow":
					to_overflow += 1
				else:
					to_pockets += 1
			else:
				failed_back.append(entry)
		for fb in failed_back:
			nook_miles.add_harbor_escrow(fb)
		return {
			"ok": true,
			"returned_count": to_pockets + to_storage + to_overflow,
			"to_pockets": to_pockets,
			"to_storage": to_storage,
			"to_overflow": to_overflow,
			"remaining_escrow": nook_miles.harbor_escrow.size(),
		}

	var res: Dictionary
	if main_sess != null:
		res = main_sess.commit_op("system", "reconcile_harbor_escrow", do_reconcile) as Dictionary
	else:
		res = do_reconcile.call()

	if show_toast_on_overflow and (int(res.get("to_storage", 0)) > 0 or int(res.get("to_overflow", 0)) > 0) and kernel != null:
		var uir: Variant = kernel.get("ui_root")
		if uir != null and uir.has_method("show_toast"):
			uir.call("show_toast", "口袋已满，海港携回物品已妥善存入家中储物寄存")
	return res


func reconcile_against_welcome(resumed: bool, server_furn: Array, server_drops: Array, receipts: Array = []) -> Dictionary:
	## P0-2: Authoritative escrow reconciliation against `welcome` room snapshot!
	var room_key := _gift_room()
	var main_sess: Variant = _get_main_session()
	if nook_miles != null and not room_key.is_empty() and not (main_sess != null and bool(main_sess.get("read_only"))):
		var outstanding := {}
		for receipt in receipts:
			if receipt is Dictionary:
				outstanding[receipt.get("drop_uid")] = true
		for records in [nook_miles.gift_reservations, nook_miles.unsettled_deliveries]:
			for uid in records.keys():
				if records[uid] == room_key and not outstanding.has(uid) and not nook_miles.pending_tabletop_gifts.has(uid):
					records.erase(uid)
					nook_miles.gift_owner_cids.erase(uid)
	if nook_miles == null or nook_miles.harbor_escrow.is_empty():
		return {"ok": true, "kept": 0, "refunded": 0, "consumed": 0}
	if main_sess != null and (bool(main_sess.get("read_only")) or bool(main_sess.get("commit_unknown_locked"))):
		return {"ok": false, "reason": "session_read_only"}

	var my_fp := _my_fp_id()
	var live_furn_uids: Dictionary = {}
	for fv in server_furn:
		if fv is Dictionary and String((fv as Dictionary).get("owner_fp", "")).strip_edges().to_lower() == my_fp:
			var fuid := String((fv as Dictionary).get("uid", "")).strip_edges()
			if not fuid.is_empty():
				live_furn_uids[fuid] = true
	var live_drop_uids: Dictionary = {}
	var live_client_drop_ids: Dictionary = {}
	var claimed_ids := {}
	for receipt in receipts:
		if receipt is Dictionary and receipt.get("owner_fp") == my_fp:
			claimed_ids[String(receipt.get("client_drop_id", ""))] = true
	for dv in server_drops:
		if dv is Dictionary and String((dv as Dictionary).get("owner_fp", "")).strip_edges().to_lower() == my_fp:
			var duid := String((dv as Dictionary).get("drop_uid", "")).strip_edges()
			var cdid := String((dv as Dictionary).get("client_drop_id", "")).strip_edges()
			if not duid.is_empty():
				live_drop_uids[duid] = true
			if not cdid.is_empty():
				live_client_drop_ids[cdid] = true

	var do_op := func() -> Dictionary:
		var entries: Array[Dictionary] = nook_miles.pop_all_harbor_escrow()
		var kept := 0
		var refunded := 0
		var consumed := 0
		var to_overflow := 0
		for entry in entries:
			var ekind := String(entry.get("kind", ""))
			var owner_cid := String(entry.get("owner_cid", "clover"))
			if ekind == "placed":
				var fuid := String(entry.get("furn_uid", "")).strip_edges()
				if not fuid.is_empty() and live_furn_uids.has(fuid):
					nook_miles.add_harbor_escrow(entry)
					kept += 1
				else:
					var dr := _deliver_snapshot_to_pockets_or_storage(entry.get("slot_snapshot", {}) as Dictionary, owner_cid)
					if bool(dr.get("ok", false)):
						refunded += 1
						if String(dr.get("dest", "")) in ["storage", "migration_overflow"]:
							to_overflow += 1
					else:
						nook_miles.add_harbor_escrow(entry)
						kept += 1
			elif ekind == "drop":
				var duid := String(entry.get("drop_uid", "")).strip_edges()
				var cdid := String(entry.get("client_drop_id", "")).strip_edges()
				var still_live := (not duid.is_empty() and live_drop_uids.has(duid)) or (not cdid.is_empty() and live_client_drop_ids.has(cdid))
				var room := String(entry.get("gift_room", ""))
				if still_live or (not room.is_empty() and (room != _gift_room() or claimed_ids.has(cdid))):
					nook_miles.add_harbor_escrow(entry)
					kept += 1
				elif room.is_empty() and resumed and not duid.is_empty():
					# Claimed by someone else during <50s grace window -> consume permanently (ZERO dupe!)
					consumed += 1
				else:
					var dr2 := _deliver_snapshot_to_pockets_or_storage(entry.get("slot_snapshot", {}) as Dictionary, owner_cid)
					if bool(dr2.get("ok", false)):
						refunded += 1
						if String(dr2.get("dest", "")) in ["storage", "migration_overflow"]:
							to_overflow += 1
					else:
						nook_miles.add_harbor_escrow(entry)
						kept += 1
		return {"ok": true, "kept": kept, "refunded": refunded, "consumed": consumed, "to_overflow": to_overflow}

	var res: Dictionary = main_sess.commit_op("system", "reconcile_harbor_welcome", do_op) as Dictionary if main_sess != null else do_op.call()
	if (int(res.get("refunded", 0)) > 0 or int(res.get("consumed", 0)) > 0) and kernel != null and kernel.get("ui_root") != null:
		kernel.get("ui_root").call("refresh_all_views")
	_hydrate_pending_tabletop_gifts_from_save()
	if not _pending_tabletop_gift_downloads.is_empty():
		retry_pending_tabletop_gift_downloads()
	return res


func reconcile_against_bye_ack(msg: Dictionary) -> Dictionary:
	## P0-3: Strictly reconciles escrow against authoritative `bye_ack.returned_drop_ids` on room switch!
	if nook_miles == null or nook_miles.harbor_escrow.is_empty():
		return {"ok": true, "refunded": 0, "consumed": 0}
	var main_sess: Variant = _get_main_session()
	if main_sess != null and (bool(main_sess.get("read_only")) or bool(main_sess.get("commit_unknown_locked"))):
		return {"ok": false, "reason": "session_read_only"}

	var has_ret_list := msg.has("returned_drop_ids") and msg["returned_drop_ids"] is Array
	var ret_set: Dictionary = {}
	if has_ret_list:
		for rid_v in (msg["returned_drop_ids"] as Array):
			var s := String(rid_v).strip_edges()
			if not s.is_empty():
				ret_set[s] = true

	var do_op := func() -> Dictionary:
		var entries: Array[Dictionary] = nook_miles.pop_all_harbor_escrow()
		var refunded := 0
		var consumed := 0
		var to_overflow := 0
		for entry in entries:
			var ekind := String(entry.get("kind", ""))
			var owner_cid := String(entry.get("owner_cid", "clover"))
			if ekind == "placed":
				var dr := _deliver_snapshot_to_pockets_or_storage(entry.get("slot_snapshot", {}) as Dictionary, owner_cid)
				if bool(dr.get("ok", false)):
					refunded += 1
					if String(dr.get("dest", "")) in ["storage", "migration_overflow"]:
						to_overflow += 1
				else:
					nook_miles.add_harbor_escrow(entry)
			elif ekind == "drop":
				var duid := String(entry.get("drop_uid", "")).strip_edges()
				var cdid := String(entry.get("client_drop_id", "")).strip_edges()
				var should_refund := false
				var room := String(entry.get("gift_room", ""))
				if not room.is_empty() and (room != _gift_room() or not ret_set.has(cdid)):
					nook_miles.add_harbor_escrow(entry)
					continue
				if duid.is_empty():
					# Never confirmed landed on server
					should_refund = true
				elif has_ret_list:
					should_refund = ret_set.has(cdid)
				else:
					should_refund = _ground_drops.has(duid)
				if should_refund:
					var dr2 := _deliver_snapshot_to_pockets_or_storage(entry.get("slot_snapshot", {}) as Dictionary, owner_cid)
					if bool(dr2.get("ok", false)):
						refunded += 1
						if String(dr2.get("dest", "")) in ["storage", "migration_overflow"]:
							to_overflow += 1
					else:
						nook_miles.add_harbor_escrow(entry)
				else:
					consumed += 1
		return {"ok": true, "refunded": refunded, "consumed": consumed, "to_overflow": to_overflow}

	var res: Dictionary = main_sess.commit_op("system", "reconcile_harbor_bye_ack", do_op) as Dictionary if main_sess != null else do_op.call()
	if int(res.get("to_overflow", 0)) > 0 and kernel != null and kernel.get("ui_root") != null:
		kernel.get("ui_root").call("show_toast", "口袋已满，海港携回物品已妥善存入家中储物寄存")
	if kernel != null and kernel.get("ui_root") != null:
		kernel.get("ui_root").call("refresh_all_views")
	return res


# =============================================================================
# Eligibility Rules (Shared by IslePocketModal & Runtime Execution)
# =============================================================================
static func can_place_in_harbor(slot_dict: Dictionary, p_db: Variant) -> Dictionary:
	if slot_dict.is_empty() or p_db == null:
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(slot_dict.get("id", "")).strip_edges()
	if iid.is_empty() or BANNED_PLACE_IDS.has(iid):
		return {"ok": false, "reason": "banned_item"}
	var raw_meta: Variant = slot_dict.get("meta", {})
	var meta_d: Dictionary = raw_meta as Dictionary if (raw_meta is Dictionary) else {}
	if bool(meta_d.get("locked", false)) or bool(meta_d.get("protected", false)) or bool(meta_d.get("keepsake", false)):
		return {"ok": false, "reason": "locked"}
	var cat := String(p_db.call("get_item_category", iid))
	if cat != "furniture":
		return {"ok": false, "reason": "not_furniture"}
	var idef: Dictionary = p_db.call("get_item", iid) as Dictionary
	var place_s := String(idef.get("place", "floor")).strip_edges().to_lower()
	if place_s in ["wall", "rug"]:
		return {"ok": false, "reason": "wall_or_rug_unsupported"}
	var tags: Array = idef.get("tags", []) as Array if (idef.get("tags") is Array) else []
	if tags.has("rug") or tags.has("mat") or tags.has("key_item"):
		return {"ok": false, "reason": "non_placeable_tag"}
	if IsleHabitatsScript.is_enclosure_item(iid, p_db) and IsleHabitatsScript.is_habitat_non_empty(meta_d):
		return {"ok": false, "reason": "habitat_not_empty"}
	return {"ok": true}


static func can_drop_in_harbor(slot_dict: Dictionary, slot_idx: int, p_pockets: Variant, p_db: Variant) -> Dictionary:
	if slot_dict.is_empty() or p_db == null:
		return {"ok": false, "reason": "empty_slot"}
	if p_pockets != null and int(p_pockets.get("equipped_slot")) == slot_idx:
		return {"ok": false, "reason": "equipped_slot"}
	var raw_meta: Variant = slot_dict.get("meta", {})
	var meta_d: Dictionary = raw_meta as Dictionary if (raw_meta is Dictionary) else {}
	if bool(meta_d.get("locked", false)) or bool(meta_d.get("protected", false)) or bool(meta_d.get("keepsake", false)):
		return {"ok": false, "reason": "locked"}
	var iid := String(slot_dict.get("id", "")).strip_edges()
	var lower_id := iid.to_lower()
	if lower_id.is_empty() or BANNED_DROP_EXACT_IDS.has(lower_id) or lower_id.begins_with("bell_") or lower_id.begins_with("bells_"):
		return {"ok": false, "reason": "banned_drop_item"}
	var cat := String(p_db.call("get_item_category", iid)).to_lower()
	if BANNED_DROP_CATEGORIES.has(cat):
		return {"ok": false, "reason": "banned_drop_category"}
	if bool(p_db.call("item_has_tag", iid, "unsellable")) or bool(p_db.call("item_has_tag", iid, "key_item")):
		return {"ok": false, "reason": "key_or_unsellable"}
	if IsleHabitatsScript.is_enclosure_item(iid, p_db) and IsleHabitatsScript.is_habitat_non_empty(meta_d):
		return {"ok": false, "reason": "habitat_not_empty"}
	return {"ok": true}


# =============================================================================
# Harbor Tile Search & Validation
# =============================================================================
func _can_place_harbor_footprint(hmap: Variant, gx: int, gz: int, fp_w: int, fp_d: int, rot_idx: int, player_cell: Vector2i) -> Dictionary:
	if hmap == null:
		return {"ok": false, "reason": "no_map"}
	var r := posmod(rot_idx, 4)
	var eff_w := fp_d if (r % 2 == 1) else fp_w
	var eff_d := fp_w if (r % 2 == 1) else fp_d
	var base_h := -1
	for dz in range(eff_d):
		for dx in range(eff_w):
			var tx := gx + dx
			var tz := gz + dz
			if not IsleTileMapScript.in_bounds(tx, tz):
				return {"ok": false, "reason": "out_of_bounds"}
			if IsleHarborGenScript.is_harbor_no_place_cell(tx, tz):
				return {"ok": false, "reason": "no_place_zone"}
			if not bool(hmap.call("get_walkable_land", tx, tz)):
				return {"ok": false, "reason": "not_walkable_land"}
			if bool(hmap.call("is_bridge_cell", tx, tz)) or not (hmap.call("get_ramp_at", tx, tz) as Dictionary).is_empty():
				return {"ok": false, "reason": "no_place_zone"}
			if tx == player_cell.x and tz == player_cell.y:
				return {"ok": false, "reason": "overlaps_player"}
			if not (hmap.call("get_any_placement_at", tx, tz) as Dictionary).is_empty():
				return {"ok": false, "reason": "tile_occupied"}
			var th := int(hmap.call("get_height", tx, tz))
			if base_h < 0:
				base_h = th
			elif th != base_h:
				return {"ok": false, "reason": "uneven_terrain"}
	return {"ok": true, "eff_w": eff_w, "eff_d": eff_d}


func _find_nearby_place_cell(hmap: Variant, player_cell: Vector2i, facing_dir: Vector2i, fp_w: int, fp_d: int, rot_idx: int) -> Vector2i:
	var cands: Array[Vector2i] = []
	if facing_dir != Vector2i.ZERO:
		cands.append(player_cell + facing_dir)
		cands.append(player_cell + facing_dir * 2)
	for rad in range(1, 5):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				if float(dx * dx + dz * dz) > MAX_INTERACT_DIST_TILES * MAX_INTERACT_DIST_TILES:
					continue
				cands.append(Vector2i(player_cell.x + dx, player_cell.y + dz))
	var seen: Dictionary = {}
	for c in cands:
		if seen.has(c):
			continue
		seen[c] = true
		var chk := _can_place_harbor_footprint(hmap, c.x, c.y, fp_w, fp_d, rot_idx, player_cell)
		if bool(chk.get("ok", false)):
			return c
	return Vector2i(-1, -1)


func _can_drop_at_harbor_cell(hmap: Variant, gx: int, gz: int) -> bool:
	if hmap == null or not IsleTileMapScript.in_bounds(gx, gz):
		return false
	if hmap.is_harbor_bay() and IsleHarborGenScript.is_harbor_no_place_cell(gx, gz):
		return false
	if not bool(hmap.call("get_walkable_land", gx, gz)):
		return false
	if bool(hmap.call("is_bridge_cell", gx, gz)) or not (hmap.call("get_ramp_at", gx, gz) as Dictionary).is_empty():
		return false
	if not (hmap.call("get_any_placement_at", gx, gz) as Dictionary).is_empty():
		return false
	for d_v in _ground_drops.values():
		var dd := d_v as Dictionary
		if int(round(float(dd.get("gx", -99)))) == gx and int(round(float(dd.get("gz", -99)))) == gz:
			return false
	return true


func _find_nearby_drop_cell(hmap: Variant, player_cell: Vector2i, facing_dir: Vector2i) -> Vector2i:
	var cands: Array[Vector2i] = []
	if facing_dir != Vector2i.ZERO:
		cands.append(player_cell + facing_dir)
	cands.append(player_cell)
	for rad in range(1, 5):
		for dz in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if absi(dx) != rad and absi(dz) != rad:
					continue
				if float(dx * dx + dz * dz) > MAX_INTERACT_DIST_TILES * MAX_INTERACT_DIST_TILES:
					continue
				cands.append(Vector2i(player_cell.x + dx, player_cell.y + dz))
	for c in cands:
		if _can_drop_at_harbor_cell(hmap, c.x, c.y):
			return c
	return Vector2i(-1, -1)


# =============================================================================
# Branch 1: Shared Furniture Place & Stow
# =============================================================================
func _prepare_ugc_blueprint_blob_hash(iid: String, required_blobs: Variant = null) -> String:
	if not iid.begins_with("ugc_") or ugc_registry == null or net_client == null:
		return ""
	if not ugc_registry.defs.has(iid):
		return ""
	var rec: Dictionary = ugc_registry.defs[iid] as Dictionary
	var local_hash := String(rec.get("bp_hash", ""))
	if local_hash.is_empty():
		return ""
	var bp_raw: Dictionary = {}
	if ugc_registry._mem_blobs.has(local_hash):
		bp_raw = (ugc_registry._mem_blobs[local_hash] as Dictionary).duplicate(true)
	elif not ugc_registry.is_volatile and ugc_registry.save_store != null:
		var r_blob: Dictionary = ugc_registry.save_store.read_blob_verified(ugc_registry.slot_name, local_hash) as Dictionary
		if bool(r_blob.get("ok", false)):
			bp_raw = (r_blob["data"] as Dictionary).duplicate(true)
	if bp_raw.is_empty():
		return ""
	# Build portable validator-compatible wrapper payload (<= 8 KB) for remote IsleUgcValidator.validate()
	var portable: Dictionary = {
		"name": String(rec.get("name", iid)),
		"place": String(rec.get("place", "floor")),
		"fp": (rec.get("fp", [2, 2]) as Array).duplicate(true),
		"tags": (rec.get("tags", []) as Array).duplicate(true),
		"blueprint": bp_raw,
	}
	if required_blobs is Dictionary:
		var packed: Dictionary = net_client.call("compute_blob_hash_and_bytes", portable, 8192)
		if not packed.ok:
			return ""
		required_blobs[packed.hash] = portable
		return String(packed.hash)
	var up_r: Dictionary = net_client.call("upload_blob_dict", portable, 8192) as Dictionary
	if bool(up_r.get("ok", false)):
		return String(up_r.get("hash", ""))
	return ""


func is_in_harbor_interior() -> bool:
	if kernel != null and kernel.has_method("is_in_harbor_cafe") and bool(kernel.call("is_in_harbor_cafe")):
		return true
	if kernel != null and is_instance_valid(kernel):
		var ist: Variant = kernel.get("_interior_stage")
		if ist != null and is_instance_valid(ist) and bool(ist.get("is_active")):
			return true
	return false


static func convert_to_claimed_gift(slot_dict: Dictionary, owner_fp: String = "", owner_name: String = "", owner_home: String = "") -> Dictionary:
	var out := slot_dict.duplicate(true)
	var raw_m: Variant = out.get("meta", {})
	var meta_d: Dictionary = (raw_m as Dictionary).duplicate(true) if (raw_m is Dictionary) else {}
	meta_d["harbor_gift"] = true
	meta_d["sell_price_override"] = 0
	meta_d.erase("locked")
	if not owner_fp.strip_edges().is_empty():
		meta_d["gift_from_fp"] = owner_fp.strip_edges().to_lower()
	if not owner_name.strip_edges().is_empty():
		meta_d["gift_from_name"] = owner_name.strip_edges()
	if not owner_home.strip_edges().is_empty():
		meta_d["gift_from_home"] = owner_home.strip_edges()
	out["meta"] = meta_d
	return out


func request_place_from_pocket(slot_idx: int, player_cell: Vector2i, facing_dir: Vector2i, explicit_cell: Vector2i = Vector2i(-99999, -99999), rot_idx: int = 0, actor_cid: String = "") -> Dictionary:
	return place_furniture_from_pocket(slot_idx, player_cell, facing_dir, explicit_cell, rot_idx, actor_cid)


func place_furniture_from_pocket(slot_idx: int, player_cell: Vector2i, facing_dir: Vector2i, explicit_cell: Vector2i = Vector2i(-99999, -99999), rot_idx: int = 0, actor_cid: String = "") -> Dictionary:
	if harbor_excursion == null or not bool(harbor_excursion.get("is_active")):
		return {"ok": false, "reason": "not_at_harbor"}
	if is_in_harbor_interior():
		return {"ok": false, "reason": "indoor_no_place", "toast": "请到户外空地赠礼"}
	var owner_cid := _resolve_active_actor_cid(actor_cid)
	var act_pk: Variant = _get_pockets_for(owner_cid)
	if act_pk == null or nook_miles == null or db == null:
		return {"ok": false, "reason": "not_ready"}
	var sd: Dictionary = act_pk.get_slot(slot_idx) as Dictionary
	var elig := can_place_in_harbor(sd, db)
	if not bool(elig.get("ok", false)):
		return elig
	if get_my_placed_count() >= MAX_FURN_PER_PLAYER:
		return {"ok": false, "reason": "furn_limit_reached", "toast": "海港每人最多同时摆放 2 件家具"}

	var hmap := _get_harbor_map()
	var iid := String(sd.get("id", ""))
	var var_s := String(sd.get("variant", ""))
	var fp_base := IsleTreesScript.compute_outdoor_tile_footprint(iid, db, 0)
	var fp_w := clampi(fp_base.x, 1, 6)
	var fp_d := clampi(fp_base.y, 1, 6)
	var norm_rot := posmod(rot_idx, 4)

	var target_cell := explicit_cell
	if target_cell.x < -90000:
		target_cell = _find_nearby_place_cell(hmap, player_cell, facing_dir, fp_w, fp_d, norm_rot)
		if target_cell.x < 0:
			return {"ok": false, "reason": "no_place_zone", "toast": "附近无可用空地（栈桥、主干道与海面禁摆）"}
	else:
		var chk := _can_place_harbor_footprint(hmap, target_cell.x, target_cell.y, fp_w, fp_d, norm_rot, player_cell)
		if not bool(chk.get("ok", false)):
			var r_s := String(chk.get("reason", "no_place_zone"))
			return {"ok": false, "reason": r_s, "toast": "此处不可摆放（栈桥、主干道与海面禁摆）"}

	var bp_hash := _prepare_ugc_blueprint_blob_hash(iid)
	_seq += 1
	var escrow_id := "hp_%d_%d" % [Time.get_ticks_usec(), _seq]
	var snap := sd.duplicate(true)
	snap["qty"] = 1

	var escrow_op := func() -> Dictionary:
		var rm: Dictionary = act_pk.remove_slot(slot_idx, 1) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		nook_miles.add_harbor_escrow({
			"escrow_id": escrow_id,
			"kind": "placed",
			"furn_uid": "",
			"drop_uid": "",
			"client_drop_id": "",
			"owner_cid": owner_cid,
			"slot_snapshot": snap,
		})
		return {"ok": true}

	var main_sess: Variant = _get_main_session()
	var commit_actor := "player" if owner_cid == "clover" else owner_cid
	var tx_r: Dictionary = main_sess.commit_op(commit_actor, "harbor_furn_place_escrow", escrow_op) as Dictionary if main_sess != null else escrow_op.call()
	if not bool(tx_r.get("ok", false)):
		return tx_r

	if net_client != null and bool(net_client.call("is_connected_online")):
		var p_cx := float(player_cell.x)
		var p_cz := float(player_cell.y)
		if String(net_client.get("last_sent_zone")) != "outdoors" or Vector2(p_cx - float(net_client.get("last_sent_cx")), p_cz - float(net_client.get("last_sent_cz"))).length() > 0.25:
			net_client.call("send_move", p_cx, p_cz, p_cx, p_cz, [], "outdoors")
		_pending_mutations.append({
			"op": "furn_place",
			"escrow_id": escrow_id,
			"item_id": iid,
			"gx": target_cell.x,
			"gz": target_cell.y,
			"client_drop_id": "",
		})
		net_client.call("send_furn_place", iid, bp_hash, var_s, fp_w, fp_d, target_cell.x, target_cell.y, norm_rot)
		return {"ok": true, "pending": true, "escrow_id": escrow_id, "cell": target_cell, "owner_cid": owner_cid}

	# Offline solo stroll: directly render locally with temporary UID (still backed by harbor_escrow!)
	var offline_uid := "offline_f_%d" % _seq
	nook_miles.update_harbor_escrow(escrow_id, {"furn_uid": offline_uid})
	var owner_nm := "旅人"
	if kernel != null and kernel.has_method("get_resident_display_name"):
		owner_nm = String(kernel.call("get_resident_display_name", owner_cid))
	elif kernel != null and kernel.get("onboarding") != null:
		owner_nm = String(kernel.get("onboarding").get("player_name"))
	on_furn_placed({
		"uid": offline_uid,
		"owner_fp": _my_fp_id(),
		"owner_name": owner_nm,
		"item_id": iid,
		"bp_hash": bp_hash,
		"variant": var_s,
		"fp_w": fp_w,
		"fp_d": fp_d,
		"gx": target_cell.x,
		"gz": target_cell.y,
		"rot": norm_rot,
		"placed_ms": int(Time.get_unix_time_from_system() * 1000.0),
	})
	return {"ok": true, "offline": true, "uid": offline_uid, "escrow_id": escrow_id, "cell": target_cell, "owner_cid": owner_cid}


func sync_initial_placed_furniture(list: Array) -> void:
	for fv in list:
		if fv is Dictionary:
			_register_furniture(fv)
	_flush_furniture()


func on_furn_placed(furn: Dictionary) -> void:
	_register_furniture(furn)
	_flush_furniture()


func _register_furniture(furn: Dictionary) -> void:
	var uid := String(furn.get("uid", "")).strip_edges()
	var hmap := _get_harbor_map()
	if uid.is_empty() or hmap == null:
		return
	var owner_fp := String(furn.get("owner_fp", "")).strip_edges().to_lower()
	var owner_name := String(furn.get("owner_name", "旅人")).strip_edges()
	var orig_iid := String(furn.get("item_id", "")).strip_edges()
	var bp_hash := String(furn.get("bp_hash", "")).strip_edges().to_lower()
	var variant := String(furn.get("variant", "")).strip_edges()
	var fp_w := clampi(int(furn.get("fp_w", 1)), 1, 6)
	var fp_d := clampi(int(furn.get("fp_d", 1)), 1, 6)
	var gx := int(furn.get("gx", 56))
	var gz := int(furn.get("gz", 60))
	var rot_idx := posmod(int(furn.get("rot", 0)), 4)
	var rot_deg := rot_idx * 90
	var eff_w := fp_d if (rot_idx % 2 == 1) else fp_w
	var eff_d := fp_w if (rot_idx % 2 == 1) else fp_d

	# Link server-assigned UID back to our pending harbor_escrow entry
	if owner_fp == _my_fp_id():
		for i in range(_pending_mutations.size()):
			var pe := _pending_mutations[i] as Dictionary
			if String(pe.get("op", "")) == "furn_place" and String(pe.get("item_id", "")) == orig_iid and int(pe.get("gx", -1)) == gx and int(pe.get("gz", -1)) == gz:
				var eid := String(pe["escrow_id"])
				_pending_mutations.remove_at(i)
				if nook_miles != null:
					nook_miles.update_harbor_escrow(eid, {"furn_uid": uid})
				break

	var render_iid := _resolve_render_item_id(orig_iid, bp_hash, uid)
	var pid := "hb_sh_%s" % uid
	if hmap.placements.has(pid):
		_track_footprint(hmap.remove_placement(pid))

	var entry := {
		"id": pid,
		"kind": "furniture",
		"item_id": render_iid,
		"def_id": render_iid,
		"cx": gx,
		"cz": gz,
		"w": eff_w,
		"h": eff_d,
		"rot": rot_deg,
		"variant": variant,
		"blocking": true,
		"meta": {
			"harbor_shared_furn": true,
			"harbor_furn_uid": uid,
			"owner_fp": owner_fp,
			"owner_name": owner_name,
			"orig_item_id": orig_iid,
			"bp_hash": bp_hash,
		},
	}
	if not hmap.add_placement(entry):
		push_error("Harbor furniture placement rejected uid=%s cell=(%d,%d) size=(%d,%d)" % [uid,gx,gz,eff_w,eff_d])
		_placed_furniture.erase(uid)
		return
	_track_footprint(entry)
	var rec := furn.duplicate(true)
	rec["pid"] = pid
	rec["render_item_id"] = render_iid
	rec["rot_deg"] = rot_deg
	rec["eff_w"] = eff_w
	rec["eff_d"] = eff_d
	_placed_furniture[uid] = rec


func _resolve_render_item_id(orig_iid: String, bp_hash: String, furn_uid: String) -> String:
	if db != null and bool(db.call("has_item", orig_iid)):
		return orig_iid
	if bp_hash.length() == 64:
		if _remote_bp_item_ids.has(bp_hash):
			return String(_remote_bp_item_ids[bp_hash])
		if _remote_bp_rejected.has(bp_hash):
			return FALLBACK_FURN_ITEM_ID
		if net_client != null and bool(net_client.call("has_cached_blob", bp_hash)):
			var cached_d: Dictionary = net_client.call("get_cached_blob", bp_hash) as Dictionary
			var vr := validate_and_register_remote_blueprint(bp_hash, cached_d)
			if bool(vr.get("ok", false)):
				return String(vr["item_id"])
			return FALLBACK_FURN_ITEM_ID
		var waiting: Array = _pending_furn_bp_uids.get(bp_hash, []) as Array
		if not waiting.has(furn_uid):
			waiting.append(furn_uid)
		_pending_furn_bp_uids[bp_hash] = waiting
		if net_client != null and net_client.has_method("fetch_blob"):
			net_client.call("fetch_blob", bp_hash)
	return FALLBACK_FURN_ITEM_ID


func validate_and_register_remote_blueprint(bp_hash: String, blob_dict: Dictionary) -> Dictionary:
	## Runs local IsleUgcValidator (S0-S7) on untrusted remote Harbor furniture blueprint
	## AND strictly enforces MAX_REMOTE_HARBOR_BLUEPRINTS (256)!
	var h := bp_hash.strip_edges().to_lower()
	if _remote_bp_item_ids.has(h):
		return {"ok": true, "item_id": String(_remote_bp_item_ids[h]), "cached": true}
	if _remote_bp_rejected.has(h):
		return {"ok": false, "reason": String(_remote_bp_rejected[h])}
	if _remote_bp_item_ids.size() >= MAX_REMOTE_HARBOR_BLUEPRINTS:
		_remote_bp_rejected[h] = "remote_bp_cap_256"
		return {"ok": false, "reason": "remote_bp_cap_256"}
	if catalog == null:
		_remote_bp_rejected[h] = "catalog_missing"
		return {"ok": false, "reason": "catalog_missing"}

	# Normalize incoming blueprint JSON into IsleUgcValidator.validate(catalog, args) shape
	var v_args: Dictionary
	if blob_dict.has("blueprint") and blob_dict["blueprint"] is Dictionary:
		v_args = blob_dict.duplicate(true)
	else:
		v_args = {
			"name": String(blob_dict.get("name", "海港摆件")).substr(0, 16),
			"place": String(blob_dict.get("place", "floor")),
			"fp": blob_dict.get("fp", [2, 2]),
			"tags": blob_dict.get("tags", []),
			"blueprint": blob_dict.duplicate(true),
		}

	var val_res: Dictionary = IsleUgcValidatorScript.validate(catalog, v_args)
	if not bool(val_res.get("ok", false)):
		var bad_r := String(val_res.get("reason", "ugc_validation_failed"))
		_remote_bp_rejected[h] = bad_r
		return {"ok": false, "reason": bad_r, "detail": val_res}

	var iid := String(val_res["item_id"])
	var clean_bp := (val_res["bp"] as Dictionary).duplicate(true)
	if db != null and not bool(db.call("has_item", iid)):
		var item_def := {
			"name": String(val_res.get("name", iid)),
			"category": "furniture",
			"stack_limit": 1,
			"sell_price": 0,
			"buy_price": 0,
			"block_id": iid,
			"fp": (val_res.get("fp", [2, 2]) as Array).duplicate(true),
			"place": String(val_res.get("place", "floor")),
			"icon": "leaf_item",
			"color": String(val_res.get("color", "#C99862")),
			"tags": (val_res.get("tags", []) as Array).duplicate(true),
		}
		db.call("register_runtime_item", iid, item_def)
	if catalog != null and not catalog.blocks.has(iid):
		clean_bp["id"] = iid
		catalog.register_ugc_blueprint(clean_bp, false)
	_remote_bp_item_ids[h] = iid
	return {"ok": true, "item_id": iid, "val_res": val_res}


func stow_furniture(furn_uid: String) -> Dictionary:
	var uid := furn_uid.strip_edges()
	if not _placed_furniture.has(uid):
		return {"ok": false, "reason": "furn_not_found"}
	var rec := _placed_furniture[uid] as Dictionary
	if String(rec.get("owner_fp", "")) != _my_fp_id():
		return {"ok": false, "reason": "not_owner", "toast": "这是其他旅人摆放的家具，只能欣赏或一起坐下哦"}
	if net_client != null and bool(net_client.call("is_connected_online")):
		net_client.call("send_furn_stow", uid)
		return {"ok": true, "pending": true, "uid": uid}
	on_furn_stowed(uid, _my_fp_id())
	return {"ok": true, "offline": true, "uid": uid}


func on_furn_stowed(furn_uid: String, owner_fp: String) -> void:
	var uid := furn_uid.strip_edges()
	var hmap := _get_harbor_map()
	if _placed_furniture.has(uid):
		var rec := _placed_furniture[uid] as Dictionary
		var pid := String(rec.get("pid", ""))
		if hmap != null and not pid.is_empty() and hmap.placements.has(pid):
			_track_footprint(hmap.remove_placement(pid))
		_placed_furniture.erase(uid)
		_flush_furniture()

	# Stand up local player if seated on this furniture
	if kernel != null and kernel.has_method("_on_harbor_furniture_removed"):
		kernel.call("_on_harbor_furniture_removed", uid)

	# Restore owner's item from harbor_escrow back to the recorded owner_cid!
	if owner_fp.strip_edges().to_lower() == _my_fp_id() and nook_miles != null:
		var restore_op := func() -> Dictionary:
			var entry: Dictionary = nook_miles.remove_harbor_escrow_by_furn(uid)
			if entry.is_empty():
				return {"ok": false, "reason": "escrow_not_found"}
			var owner_cid := String(entry.get("owner_cid", "clover"))
			var dr := _deliver_snapshot_to_pockets_or_storage(entry.get("slot_snapshot", {}) as Dictionary, owner_cid)
			if not bool(dr.get("ok", false)):
				nook_miles.add_harbor_escrow(entry)
				return dr
			return dr
		var main_sess_st: Variant = _get_main_session()
		var r_st: Dictionary = main_sess_st.commit_op("player", "harbor_furn_stow_restore", restore_op) as Dictionary if main_sess_st != null else restore_op.call()
		if bool(r_st.get("ok", false)) and kernel != null and kernel.get("ui_root") != null:
			var uir: Variant = kernel.get("ui_root")
			if String(r_st.get("dest", "")) in ["storage", "migration_overflow"]:
				uir.call("show_toast", "口袋已满，收回的家具已存入家中收纳箱")
			else:
				uir.call("show_toast", "已将家具收回口袋")
			uir.call("refresh_all_views")


func on_peer_left_cleanup(removed_furn_uids: Array, removed_drop_uids: Array) -> void:
	for f_v in removed_furn_uids:
		on_furn_stowed(String(f_v), "")
	for d_v in removed_drop_uids:
		_remove_ground_drop_visual(String(d_v))


# =============================================================================
# Branch 2: Ground Gift Drops & Server-Authoritative Atomic Claim
# =============================================================================
static func _sanitize_drop_meta_for_wire(raw_meta: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k_v in raw_meta.keys():
		var k := String(k_v)
		var kl := k.to_lower()
		if kl in ["sell_price", "bells_value", "sell_price_override", "harbor_gift", "locked", "__proto__", "constructor", "prototype"] or kl.begins_with("gift_from_"):
			continue
		if k == "tabletop_box_ref" and raw_meta[k_v] is Dictionary:
			out[k] = (raw_meta[k_v] as Dictionary).duplicate(true)
			continue
		var v: Variant = raw_meta[k_v]
		if v is bool or v is int or v is String:
			out[k] = v
		elif v is float and is_finite(float(v)):
			out[k] = float(v)
	return out


func _resolve_tabletop_box_id_for_slot(slot_dict: Dictionary) -> String:
	var raw_m: Variant = slot_dict.get("meta", {})
	if raw_m is Dictionary:
		var bid := String((raw_m as Dictionary).get("tabletop_box_id", "")).strip_edges()
		if not bid.is_empty():
			return bid
		var ref_v: Variant = (raw_m as Dictionary).get("tabletop_box_ref", null)
		if ref_v is Dictionary:
			var bid2 := String((ref_v as Dictionary).get("box_id", "")).strip_edges()
			if not bid2.is_empty():
				return bid2
	var iid := String(slot_dict.get("id", "")).strip_edges()
	if ugc_registry != null and ugc_registry.has_method("find_tabletop_box_id_by_item_id"):
		return String(ugc_registry.call("find_tabletop_box_id_by_item_id", iid))
	return ""


static func _build_tabletop_box_ref_from_bundle_set(bundle_set: Dictionary) -> Dictionary:
	var manifest: Dictionary = bundle_set.get("manifest", {}) as Dictionary
	var meta: Dictionary = bundle_set.get("meta", {}) as Dictionary
	var board: Dictionary = manifest.get("board", {}) as Dictionary
	var lin: Dictionary = manifest.get("lineage", {}) as Dictionary
	var m_hash := String(bundle_set.get("manifest_hash", meta.get("manifest_hash", ""))).strip_edges().to_lower()
	var sk_out: Array[String] = []
	for sh in (board.get("sketch_bundle_hashes", []) as Array):
		var s := String(sh).strip_edges().to_lower()
		if IsleSaveScript._is_sha256_hex(s):
			sk_out.append(s)
	var ly_out: Array[String] = []
	for lh in (board.get("layout_bundle_hashes", []) as Array):
		var l := String(lh).strip_edges().to_lower()
		if IsleSaveScript._is_sha256_hex(l):
			ly_out.append(l)
	var app_h := String(manifest.get("appearance_bp_hash", meta.get("appearance_bp_hash", ""))).strip_edges().to_lower()
	var blobs_d: Dictionary = bundle_set.get("blobs", {}) as Dictionary if bundle_set.get("blobs") is Dictionary else {}
	if not IsleSaveScript._is_sha256_hex(app_h) or (not blobs_d.is_empty() and not blobs_d.has(app_h)):
		app_h = ""
	var orig_fp := String(lin.get("original_author_fp", "")).strip_edges().to_lower()
	if not IsleHarborIdentityScript.is_valid_fp_id(orig_fp):
		orig_fp = "hb_7469646562726964"
	var orig_name := String(lin.get("original_author_name", "工坊")).strip_edges().substr(0, 32)
	if orig_name.is_empty():
		orig_name = "工坊"
	var src_h := String(bundle_set.get("source_manifest_hash", meta.get("source_manifest_hash", lin.get("forked_from_hash", "")))).strip_edges().to_lower()
	var out_ref := {
		"box_id": String(manifest.get("box_id", meta.get("box_id", ""))).strip_edges().substr(0, 64),
		"box_version_hash": m_hash,
		"manifest_hash": m_hash,
		"sketch_bundle_hashes": sk_out,
		"layout_bundle_hashes": ly_out,
		"title": String(manifest.get("title", "桌游盒")).strip_edges().substr(0, 48),
		"license": String(manifest.get("license", "play_only")).strip_edges(),
		"original_author_fp": orig_fp,
		"original_author_name": orig_name,
		"appearance_bp_hash": app_h,
	}
	if IsleSaveScript._is_sha256_hex(src_h):
		out_ref["source_manifest_hash"] = src_h
	return out_ref


func _gift_room() -> String:
	return String(net_client.call("gift_room_key")) if net_client != null and net_client.has_method("gift_room_key") else ""


func _ack_gift(uid: String) -> void:
	if uid.is_empty() or _gift_room().is_empty():
		return
	if nook_miles != null and nook_miles.unsettled_deliveries.get(uid, _gift_room()) != _gift_room():
		return
	if OS.has_feature("web"):
		_web_gift_acks[uid] = _gift_room()
		IsleSaveScript.sync_web_idbfs("gift_ack")
	else:
		net_client.acknowledge_gift(uid)


func flush_web_gift_acks() -> void:
	for uid in _web_gift_acks:
		if _web_gift_acks[uid] == _gift_room():
			net_client.acknowledge_gift(uid)
	_web_gift_acks.clear()


func _is_net_online_for_drop() -> bool:
	if net_client == null:
		return false
	if bool(net_client.call("is_connected_online")):
		return true
	return bool(net_client.get("record_sent_for_test")) and String(net_client.get("net_state")) == "connected"


func request_drop_from_pocket(slot_idx: int, player_cell: Vector2i, facing_dir: Vector2i, explicit_cell: Vector2i = Vector2i(-99999, -99999)) -> Dictionary:
	return drop_gift_from_pocket(slot_idx, player_cell, facing_dir, explicit_cell)


func drop_gift_from_pocket(slot_idx: int, player_cell: Vector2i, facing_dir: Vector2i, explicit_cell: Vector2i = Vector2i(-99999, -99999), actor_cid: String = "") -> Dictionary:
	if (harbor_excursion == null or not bool(harbor_excursion.get("is_active"))) and not (kernel != null and kernel.has_method("is_home_multiplayer") and kernel.is_home_multiplayer()):
		return {"ok": false, "reason": "not_at_harbor"}
	if is_in_harbor_interior():
		return {"ok": false, "reason": "indoor_no_place", "toast": "咖啡馆室内不能摆放或丢放私人物品，请到户外空地操作"}
	if not _is_net_online_for_drop():
		return {"ok": false, "reason": "offline_no_drop", "toast": "连入海港在线航线后，才可将礼物放在地上赠予其他旅人"}
	var owner_cid := _resolve_active_actor_cid(actor_cid)
	var act_pk: Variant = _get_pockets_for(owner_cid)
	if act_pk == null or nook_miles == null or db == null:
		return {"ok": false, "reason": "not_ready"}
	var sd: Dictionary = act_pk.get_slot(slot_idx) as Dictionary
	var elig := can_drop_in_harbor(sd, slot_idx, act_pk, db)
	if not bool(elig.get("ok", false)):
		return {"ok": false, "reason": String(elig.get("reason", "banned_drop_item")), "toast": "该物品不可放在海港地面赠人"}

	var my_drop_cnt := 0
	for d_v in _ground_drops.values():
		if String((d_v as Dictionary).get("owner_fp", "")) == _my_fp_id():
			my_drop_cnt += 1
	if my_drop_cnt + _count_pending_mutations("item_drop") + _uploading_drops.size() >= MAX_DROPS_PER_PLAYER:
		return {"ok": false, "reason": "drop_limit_reached", "toast": "海港同时放置的地面礼物已达上限"}

	var hmap := _get_harbor_map()
	var target_cell := explicit_cell
	if target_cell.x < -90000:
		target_cell = _find_nearby_drop_cell(hmap, player_cell, facing_dir)
		if target_cell.x < 0:
			return {"ok": false, "reason": "no_place_zone", "toast": "附近无可用空地放下礼物"}
	elif not _can_drop_at_harbor_cell(hmap, target_cell.x, target_cell.y):
		return {"ok": false, "reason": "no_place_zone", "toast": "此处不可放下礼物（栈桥、主干道与海面禁摆）"}

	var iid := String(sd.get("id", ""))
	var raw_drop_qty := int(sd.get("qty", 0))
	if raw_drop_qty <= 0:
		return {"ok": false, "reason": "invalid_qty"}
	var drop_qty := clampi(raw_drop_qty, 1, 99)
	var var_s := String(sd.get("variant", ""))
	var raw_meta: Variant = sd.get("meta", {})
	var wire_meta := _sanitize_drop_meta_for_wire(raw_meta as Dictionary if (raw_meta is Dictionary) else {})
	var tabletop_box_id := _resolve_tabletop_box_id_for_slot(sd)
	var tabletop_blobs: Dictionary = {}
	var tabletop_ref: Dictionary = {}
	var private_rules := {}
	if not tabletop_box_id.is_empty():
		if ugc_registry == null or not ugc_registry.has_method("get_tabletop_box_bundle_set"):
			return {"ok": false, "reason": "tabletop_box_unavailable", "toast": "桌游盒素材尚未就绪，暂无法赠出"}
		var bset: Dictionary = ugc_registry.call("get_tabletop_box_bundle_set", tabletop_box_id) as Dictionary
		if not bool(bset.get("ok", false)):
			return {"ok": false, "reason": "tabletop_bundle_missing", "toast": "桌游盒数据包不完整，暂无法赠出"}
		tabletop_ref = _build_tabletop_box_ref_from_bundle_set(bset)
		if net_client.current_room_id.begins_with("home-") and tabletop_ref.license == "play_only":
			var view_hash := HomeSnapshot.add_play_view(bset,tabletop_blobs)
			if view_hash.is_empty():
				return {"ok":false,"reason":"invalid_play_view"}
			tabletop_ref.manifest_hash = view_hash
			tabletop_ref.box_version_hash = view_hash
			tabletop_ref.erase("source_manifest_hash")
			var appearance: String = tabletop_ref.appearance_bp_hash
			if not appearance.is_empty() and bset.blobs.has(appearance):
				tabletop_blobs[appearance] = bset.blobs[appearance]
			private_rules = bset.manifest.duplicate(true)
			private_rules.erase("editor_notes")
			private_rules.erase("author_draft")
		else:
			tabletop_blobs = (bset.get("blobs", {}) as Dictionary).duplicate(true)
		wire_meta["tabletop_box_ref"] = tabletop_ref
		wire_meta.erase("tabletop_box_id")
	var bp_hash := "" if not tabletop_box_id.is_empty() else _prepare_ugc_blueprint_blob_hash(iid, tabletop_blobs)
	if iid.begins_with("ugc_") and tabletop_box_id.is_empty() and bp_hash.is_empty():
		return {"ok": false, "reason": "blueprint_unavailable", "toast": "暂时无法读取礼物蓝图"}

	var client_drop_id := "hd_" + Crypto.new().generate_random_bytes(16).hex_encode()
	var snap := sd.duplicate(true)
	snap["qty"] = drop_qty

	var escrow_op := func() -> Dictionary:
		var rm: Dictionary = act_pk.remove_slot(slot_idx, drop_qty) as Dictionary
		if not bool(rm.get("ok", false)):
			return rm
		nook_miles.add_harbor_escrow({
			"escrow_id": client_drop_id,
			"kind": "drop",
			"furn_uid": "",
			"drop_uid": "",
			"client_drop_id": client_drop_id,
			"gift_room": _gift_room(),
			"owner_cid": owner_cid,
			"slot_snapshot": snap,
		})
		return {"ok": true}

	var main_sess_dr: Variant = _get_main_session()
	var commit_actor_dr := "player" if owner_cid == "clover" else owner_cid
	var tx_r: Dictionary = main_sess_dr.commit_op(commit_actor_dr, "harbor_drop_escrow", escrow_op) as Dictionary if main_sess_dr != null else escrow_op.call()
	if not bool(tx_r.get("ok", false)):
		return tx_r

	# Ensure server knows our exact current grid coords before checking <= 5.0 tile proximity
	var pcx := float(player_cell.x)
	var pcz := float(player_cell.y)
	if String(net_client.get("last_sent_zone")) != "outdoors" or Vector2(pcx - float(net_client.get("last_sent_cx")), pcz - float(net_client.get("last_sent_cz"))).length() > 0.25:
		net_client.call("send_move", pcx, pcz, pcx, pcz, [], "outdoors")

	var wire_item: Dictionary = {
		"id": iid.to_lower(),
		"qty": drop_qty,
		"name": String(db.call("get_item_name", iid)),
		"category": String(db.call("get_item_category", iid)).to_lower(),
	}
	if not bp_hash.is_empty():
		wire_item["bp_hash"] = bp_hash
	if not var_s.is_empty():
		wire_item["variant"] = var_s
	if not wire_meta.is_empty():
		wire_item["meta"] = wire_meta

	# A browser crash before escrow reaches IndexedDB must not leave a live server drop.
	var result := {"ok": true, "pending": true, "client_drop_id": client_drop_id, "cell": target_cell, "owner_cid": owner_cid}
	var epoch := _scene_epoch
	_uploading_drops[client_drop_id] = true
	var publish := func(res: Dictionary) -> void:
		if epoch != _scene_epoch or not _uploading_drops.erase(client_drop_id):
			return
		if not nook_miles.harbor_escrow.any(func(e: Dictionary) -> bool: return e.get("escrow_id") == client_drop_id):
			return
		result.erase("awaiting_blob_upload")
		if res.get("ok", false) and _is_net_online_for_drop():
			_pending_mutations.append({
				"op": "item_drop", "escrow_id": client_drop_id, "item_id": iid,
				"gx": target_cell.x, "gz": target_cell.y, "client_drop_id": client_drop_id,
			})
			if net_client.call("send_item_drop", client_drop_id, wire_item, float(target_cell.x), float(target_cell.y), private_rules):
				return
			_pending_mutations.pop_back()
		_refund_single_escrow_id(client_drop_id)
		result["ok"] = false
		result["pending"] = false
		result["reason"] = String(res.get("reason", "send_failed"))
		if kernel != null and kernel.get("ui_root") != null:
			kernel.ui_root.show_toast("赠礼未发出，请检查存档和网络后重试")
			kernel.ui_root.refresh_all_views()
	var start := func(saved: bool) -> void:
		if not saved:
			publish.call({"ok": false, "reason": "save_sync_failed"})
		elif tabletop_blobs.is_empty():
			publish.call({"ok": true})
		else:
			result["awaiting_blob_upload"] = true
			net_client.call("ensure_blobs_uploaded", tabletop_blobs, publish)
	if OS.has_feature("web") and main_sess_dr != null and not bool(main_sess_dr.get("volatile_mode")):
		_web_drop_sends[client_drop_id] = start
		IsleSaveScript.sync_web_idbfs("gift_escrow")
	else:
		start.call(true)
	return result


func settle_web_drops(saved: bool) -> void:
	var pending := _web_drop_sends.values()
	_web_drop_sends.clear()
	for start in pending:
		start.call(saved)


func sync_initial_ground_drops(list: Array) -> void:
	for dv in list:
		if dv is Dictionary:
			_register_drop(dv,true)
	set_process(not _pending_drop_visuals.is_empty())


func _process(_delta: float) -> void:
	var deadline := Time.get_ticks_usec() + 1000
	for i in mini(DROP_MODELS_PER_FRAME, _pending_drop_visuals.size()):
		var uid: String = _pending_drop_visuals.pop_back()
		var rec: Dictionary = _ground_drops[uid]
		rec.visual_node = _spawn_ground_drop_visual(uid, rec)
		if Time.get_ticks_usec() >= deadline:
			break
	set_process(not _pending_drop_visuals.is_empty())


func on_drop_spawned(drop: Dictionary) -> void:
	_register_drop(drop,false)


func _register_drop(drop: Dictionary, batch: bool) -> void:
	var drop_uid := String(drop.get("drop_uid", "")).strip_edges()
	if drop_uid.is_empty():
		return
	var owner_fp := String(drop.get("owner_fp", "")).strip_edges().to_lower()
	var client_drop_id := String(drop.get("client_drop_id", "")).strip_edges()
	if owner_fp == _my_fp_id() and not client_drop_id.is_empty():
		for i in range(_pending_mutations.size()):
			var dm := _pending_mutations[i] as Dictionary
			if String(dm.get("op", "")) == "item_drop" and String(dm.get("client_drop_id", "")) == client_drop_id:
				_pending_mutations.remove_at(i)
				break
		if nook_miles != null:
			nook_miles.update_harbor_escrow(client_drop_id, {"drop_uid": drop_uid})

	_remove_ground_drop_visual(drop_uid)
	var rec := drop.duplicate(true)
	if batch:
		rec.visual_node = null
		_pending_drop_visuals.append(drop_uid)
	else:
		rec.visual_node = _spawn_ground_drop_visual(drop_uid, rec)
	_ground_drops[drop_uid] = rec


func _spawn_ground_drop_visual(drop_uid: String, drop_rec: Dictionary) -> Node3D:
	var hmap := _get_harbor_map()
	var gx := float(drop_rec.get("gx", 56.0))
	var gz := float(drop_rec.get("gz", 60.0))
	var wx := IsleTileMapScript.ORIGIN_X + (gx + 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + (gz + 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wy := float(hmap.call("world_surface_y", wx, wz)) if (hmap != null and hmap.has_method("world_surface_y")) else 0.0

	var root_n := Node3D.new()
	root_n.name = "HarborDrop_%s" % drop_uid
	root_n.position = Vector3(wx, wy, wz)

	# Cozy wrapped gift box parcel (warm cream box + coral ribbon cross, zero pure black)
	var box_mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.56, 0.44, 0.56)
	box_mi.mesh = bm
	box_mi.position = Vector3(0.0, 0.22, 0.0)
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color("#FAF0D6")
	box_mat.roughness = 0.85
	box_mi.material_override = box_mat
	root_n.add_child(box_mi)

	var rib_mat := StandardMaterial3D.new()
	rib_mat.albedo_color = Color("#E06E54")
	rib_mat.roughness = 0.65
	for r_sz: Vector3 in [Vector3(0.60, 0.46, 0.12), Vector3(0.12, 0.46, 0.60)]:
		var r_mi := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = r_sz
		r_mi.mesh = rm
		r_mi.position = Vector3(0.0, 0.23, 0.0)
		r_mi.material_override = rib_mat
		root_n.add_child(r_mi)

	var parent_r: Node = drops_root if (drops_root != null and is_instance_valid(drops_root)) else self
	parent_r.add_child(root_n)
	return root_n


func _remove_ground_drop_visual(drop_uid: String) -> void:
	if not _ground_drops.has(drop_uid):
		return
	_pending_drop_visuals.erase(drop_uid)
	var rec := _ground_drops[drop_uid] as Dictionary
	var vn := _safe_node3d(rec.get("visual_node", null))
	if vn != null:
		vn.queue_free()
	_ground_drops.erase(drop_uid)


func pick_ground_drop_near(world_pos: Vector3, max_radius_m: float = 1.6) -> Dictionary:
	var best_uid := ""
	var best_d := max_radius_m
	for d_k in _ground_drops.keys():
		var rec := _ground_drops[d_k] as Dictionary
		var vn := _safe_node3d(rec.get("visual_node", null))
		var dp: Vector3
		if vn != null:
			dp = vn.global_position
		else:
			var gx := float(rec.get("gx", 56.0))
			var gz := float(rec.get("gz", 60.0))
			dp = Vector3(IsleTileMapScript.ORIGIN_X + (gx + 0.5) * IsleTileMapScript.TILE_SIZE_M, 0.0, IsleTileMapScript.ORIGIN_Z + (gz + 0.5) * IsleTileMapScript.TILE_SIZE_M)
		var dist := Vector2(dp.x - world_pos.x, dp.z - world_pos.z).length()
		if dist < best_d:
			best_d = dist
			best_uid = String(d_k)
	if best_uid.is_empty():
		return {}
	var hit := (_ground_drops[best_uid] as Dictionary).duplicate(true)
	hit.erase("visual_node")
	return hit


func _reserved_gift_slots() -> int:
	var reserved := _reserved_claims.duplicate()
	if nook_miles != null:
		reserved.merge(nook_miles.gift_reservations)
		reserved.merge(nook_miles.pending_tabletop_gifts)
	return reserved.size()


func _release_claim(uid: String) -> void:
	_reserved_claims.erase(uid)
	if nook_miles == null:
		return
	var had_res: bool = nook_miles.gift_reservations.has(uid)
	var had_own: bool = nook_miles.gift_owner_cids.has(uid)
	if not had_res and not had_own:
		return
	if not had_res:
		nook_miles.gift_owner_cids.erase(uid)
		return
	var release := func() -> Dictionary:
		nook_miles.gift_reservations.erase(uid)
		nook_miles.gift_owner_cids.erase(uid)
		return {"ok": true}
	var main_sess_rc: Variant = _get_main_session()
	if main_sess_rc == null:
		release.call()
	else:
		main_sess_rc.commit_op("system", "release_tabletop_claim", release)


func claim_ground_drop(drop_uid: String, player_cell: Vector2i, actor_cid: String = "") -> Dictionary:
	var uid := drop_uid.strip_edges()
	if not _ground_drops.has(uid):
		return {"ok": false, "reason": "already_claimed"}
	if not _is_net_online_for_drop():
		return {"ok": false, "reason": "offline"}
	var rec := _ground_drops[uid] as Dictionary
	var gx := float(rec.get("gx", 0.0))
	var gz := float(rec.get("gz", 0.0))
	var dist_tiles := Vector2(float(player_cell.x) - gx, float(player_cell.y) - gz).length()
	if dist_tiles > MAX_INTERACT_DIST_TILES:
		return {"ok": false, "reason": "too_far", "toast": "请走近一点再拾取礼物"}

	# Pre-check local pocket space BEFORE sending item_claim!
	if _reserved_claims.has(uid) or (nook_miles != null and nook_miles.gift_reservations.has(uid)):
		return {"ok": false, "reason": "claim_pending"}
	var owner_cid := _resolve_active_actor_cid(actor_cid)
	var act_pk: Variant = _get_pockets_for(owner_cid)
	var item: Variant = rec.get("item")
	var meta: Variant = item.get("meta") if item is Dictionary else null
	var box_claim: bool = rec.get("owner_fp") != _my_fp_id() and meta is Dictionary and meta.get("tabletop_box_ref") is Dictionary
	if not box_claim and item is Dictionary and rec.get("owner_fp") != _my_fp_id() and String(item.get("id", "")).begins_with("ugc_"):
		if not IsleSaveScript._is_sha256_hex(String(item.get("bp_hash", ""))) and (ugc_registry == null or not ugc_registry.defs.has(item.id)):
			return {"ok": false, "reason": "blueprint_unavailable", "toast": "这份礼物缺少可用的蓝图"}
		if ugc_registry == null or (not ugc_registry.defs.has(item.id) and ugc_registry.defs.size() >= ugc_registry.MAX_DEFS_PER_ISLAND):
			return {"ok": false, "reason": "island_ugc_cap_reached", "toast": "自制家具收藏已满"}
	if box_claim:
		if ugc_registry == null or nook_miles == null:
			return {"ok": false, "reason": "not_ready"}
		if not ugc_registry.has_free_tabletop_slot() or _reserved_gift_slots() >= nook_miles.MAX_PENDING_TABLETOP_GIFTS:
			return {"ok": false, "reason": "tabletop_box_cap_reached", "toast": "桌游盒收藏已满"}
	if act_pk != null and int(act_pk.call("count_free_slots")) <= 0:
		var item_d: Dictionary = rec.get("item", {}) as Dictionary
		var iid := String(item_d.get("id", ""))
		var qty := maxi(1, int(item_d.get("qty", 1)))
		var var_s := String(item_d.get("variant", ""))
		var pre_meta: Dictionary = {"harbor_gift": true, "sell_price_override": 0} if rec.get("owner_fp") != _my_fp_id() else {}
		if db == null or not bool(db.call("has_item", iid)) or not bool(act_pk.call("can_add", iid, qty, var_s, pre_meta)):
			return {"ok": false, "reason": "pocket_full", "toast": "口袋已满，请先腾出空位再拾取海港礼物"}

	# Flush live position before item_claim so server proximity check agrees
	var pcx := float(player_cell.x)
	var pcz := float(player_cell.y)
	if String(net_client.get("last_sent_zone")) != "outdoors" or Vector2(pcx - float(net_client.get("last_sent_cx")), pcz - float(net_client.get("last_sent_cz"))).length() > 0.25:
		net_client.call("send_move", pcx, pcz, pcx, pcz, [], "outdoors")

	var room := _gift_room()
	var main_sess_cl: Variant = _get_main_session()
	var commit_actor_cl := "player" if owner_cid == "clover" else owner_cid
	if nook_miles != null and rec.get("owner_fp") != _my_fp_id():
		nook_miles.gift_owner_cids[uid] = owner_cid
	if box_claim and not room.is_empty() and main_sess_cl != null:
		var reserved: Dictionary = main_sess_cl.commit_op(commit_actor_cl, "reserve_tabletop_claim", func() -> Dictionary:
			nook_miles.gift_reservations[uid] = room
			nook_miles.gift_owner_cids[uid] = owner_cid
			return {"ok": true}
		)
		if not reserved.ok:
			if nook_miles != null:
				nook_miles.gift_owner_cids.erase(uid)
			return reserved
		if OS.has_feature("web") and not bool(main_sess_cl.get("volatile_mode")):
			_web_drop_sends[uid] = func(saved: bool) -> void:
				if not saved or room != _gift_room() or not _ground_drops.has(uid) or not net_client.call("send_item_claim", uid):
					_release_claim(uid)
			IsleSaveScript.sync_web_idbfs("gift_claim")
			return {"ok": true, "pending": true, "drop_uid": uid, "owner_cid": owner_cid}
	if box_claim:
		_reserved_claims[uid] = true
	if not net_client.call("send_item_claim", uid):
		_release_claim(uid)
		return {"ok": false, "reason": "send_failed"}
	return {"ok": true, "pending": true, "drop_uid": uid, "owner_cid": owner_cid}


func on_drop_claimed(msg: Dictionary) -> void:
	var drop_uid := String(msg.get("drop_uid", "")).strip_edges()
	_reserved_claims.erase(drop_uid)
	var client_drop_id := String(msg.get("client_drop_id", "")).strip_edges()
	var owner_fp := String(msg.get("owner_fp", "")).strip_edges().to_lower()
	var claimer_fp := String(msg.get("claimer_fp", "")).strip_edges().to_lower()
	var reclaimed := bool(msg.get("reclaimed", owner_fp == claimer_fp))
	var granted_v: Variant = msg.get("granted_item", {})
	var granted_item: Dictionary = (granted_v as Dictionary).duplicate(true) if (granted_v is Dictionary) else {}

	_remove_ground_drop_visual(drop_uid)
	var my_fp := _my_fp_id()
	if claimer_fp != my_fp:
		_release_claim(drop_uid)

	# Case 1: My drop was claimed by SOMEONE ELSE -> permanently clear from harbor_escrow!
	var main_sess_dc: Variant = _get_main_session()
	if owner_fp == my_fp and claimer_fp != my_fp:
		if nook_miles != null:
			var clear_op := func() -> Dictionary:
				var removed_e: Dictionary = nook_miles.remove_harbor_escrow_by_drop(client_drop_id, drop_uid)
				if not removed_e.is_empty() and ugc_registry != null and ugc_registry.has_method("mark_tabletop_box_gifted_out"):
					var snap_v: Variant = removed_e.get("slot_snapshot", {})
					if snap_v is Dictionary:
						var gifted_bid := _resolve_tabletop_box_id_for_slot(snap_v as Dictionary)
						if not gifted_bid.is_empty():
							ugc_registry.call("mark_tabletop_box_gifted_out", gifted_bid)
				return {"ok": true}
			if main_sess_dc != null:
				if main_sess_dc.commit_op("player", "harbor_gift_given_settled", clear_op).get("ok", false):
					_ack_gift(drop_uid)
			else:
				clear_op.call()
		if kernel != null and kernel.get("ui_root") != null:
			kernel.get("ui_root").call("show_toast", "你放下的海港礼物已被旅人收下")
			kernel.get("ui_root").call("refresh_all_views")
		return

	# Case 2: I reclaimed my OWN unclaimed drop -> restore exact original slot_snapshot to recorded owner_cid!
	if owner_fp == my_fp and claimer_fp == my_fp and reclaimed:
		if nook_miles != null:
			var reclaim_op := func() -> Dictionary:
				var entry: Dictionary = nook_miles.remove_harbor_escrow_by_drop(client_drop_id, drop_uid)
				if entry.is_empty():
					return {"ok": false, "reason": "escrow_missing"}
				var owner_cid := String(entry.get("owner_cid", "clover"))
				var dr := _deliver_snapshot_to_pockets_or_storage(entry.get("slot_snapshot", {}) as Dictionary, owner_cid)
				if not bool(dr.get("ok", false)):
					nook_miles.add_harbor_escrow(entry)
					return dr
				return dr
			if main_sess_dc != null:
				var result: Dictionary = main_sess_dc.commit_op("player", "harbor_gift_reclaimed", reclaim_op)
				if result.get("ok", false) or result.get("reason") == "escrow_missing":
					_ack_gift(drop_uid)
			else:
				reclaim_op.call()
		if kernel != null and kernel.get("ui_root") != null:
			kernel.get("ui_root").call("show_toast", "已收回自己的礼物")
			kernel.get("ui_root").call("refresh_all_views")
		return

	# Case 3: I won the atomic claim for SOMEONE ELSE's gift!
	if claimer_fp == my_fp and owner_fp != my_fp:
		if nook_miles != null and nook_miles.has_delivered_tabletop_drop_uid(drop_uid):
			_ack_gift(drop_uid)
			return
		var winner_cid := ""
		if nook_miles != null:
			winner_cid = String(nook_miles.gift_owner_cids.get(drop_uid, "")).strip_edges().to_lower()
		if winner_cid.is_empty():
			winner_cid = _resolve_active_actor_cid()
		if msg.has("private_rules"):
			# Only the authenticated winner gets the playable rules. Seal them locally
			# before recording the pending gift, never fetch the original from public CAS.
			var rules = msg.private_rules
			var meta_raw_pr: Variant = granted_item.get("meta", {})
			var ref: Variant = (meta_raw_pr as Dictionary).get("tabletop_box_ref") if (meta_raw_pr is Dictionary) else null
			if not rules is Dictionary or not ref is Dictionary or rules.get("box_id") != ref.get("box_id") or rules.get("license") != "play_only" or ref.get("license") != "play_only":
				return
			var checked := IsleTabletopSchemaScript.validate_box_manifest(rules,true)
			if not checked.ok or ugc_registry == null:
				return
			var sealed := IsleTabletopSchemaScript.strip_runtime_fields(rules)
			var hash_id := IsleTabletopSchemaScript.compute_hash(sealed)
			if not ugc_registry._write_tabletop_blobs({hash_id:sealed}).ok:
				return
			ref.manifest_hash = hash_id
			ref.box_version_hash = hash_id
		_accept_won_harbor_gift(granted_item, drop_uid, winner_cid)


func _accept_won_harbor_gift(granted_item: Dictionary, drop_uid: String = "", owner_cid: String = "") -> void:
	if granted_item.is_empty():
		return
	var winner_cid := owner_cid.strip_edges().to_lower()
	if winner_cid.is_empty() and nook_miles != null:
		winner_cid = String(nook_miles.gift_owner_cids.get(drop_uid, "")).strip_edges().to_lower()
	if winner_cid.is_empty():
		winner_cid = _resolve_active_actor_cid()
	var iid := String(granted_item.get("id", "")).strip_edges()
	var qty := clampi(int(granted_item.get("qty", 1)), 1, 99)
	var var_s := String(granted_item.get("variant", "")).strip_edges()
	var bp_hash := String(granted_item.get("bp_hash", "")).strip_edges().to_lower()
	var raw_m: Variant = granted_item.get("meta", {})
	var meta_d: Dictionary = (raw_m as Dictionary).duplicate(true) if (raw_m is Dictionary) else {}
	# Enforce anti-laundering gift signature unconditionally
	meta_d["harbor_gift"] = true
	meta_d["sell_price_override"] = 0

	# Dedicated recoverable tabletop box gift path (NEVER degrades to furn_camp_stool or loses gift!)
	if meta_d.get("tabletop_box_ref") is Dictionary:
		var box_ref := (meta_d["tabletop_box_ref"] as Dictionary).duplicate(true)
		var mh := String(box_ref.get("manifest_hash", "")).strip_edges().to_lower()
		if IsleSaveScript._is_sha256_hex(mh):
			_begin_tabletop_gift_recovery(granted_item, box_ref, meta_d, qty, var_s, drop_uid, winner_cid)
			return

	# If gift is a custom UGC item with bp_hash not yet registered permanently in local ugc_registry:
	if iid.begins_with("ugc_") and (ugc_registry == null or not ugc_registry.defs.has(iid)):
		if not IsleSaveScript._is_sha256_hex(bp_hash):
			return
		if net_client != null and bool(net_client.call("has_cached_blob", bp_hash)):
			var blob_d: Dictionary = net_client.call("get_cached_blob", bp_hash) as Dictionary
			iid = _register_permanent_gifted_ugc(bp_hash, blob_d, meta_d)
		elif net_client != null and net_client.has_method("fetch_blob"):
			var pending_list: Array = _pending_gift_bp_claims.get(bp_hash, []) as Array
			pending_list.append({
				"tracked": not _gift_room().is_empty(),
				"drop_uid": drop_uid,
				"owner_cid": winner_cid,
				"item_id": iid,
				"qty": qty,
				"variant": var_s,
				"meta": meta_d,
			})
			_pending_gift_bp_claims[bp_hash] = pending_list
			net_client.call("fetch_blob", bp_hash)
			return
		else:
			iid = FALLBACK_FURN_ITEM_ID

	if iid == FALLBACK_FURN_ITEM_ID and not bp_hash.is_empty() and not _gift_room().is_empty():
		return
	_commit_received_harbor_gift(iid, qty, var_s, meta_d, drop_uid, winner_cid)


func _register_permanent_gifted_ugc(bp_hash: String, blob_dict: Dictionary, gift_meta: Dictionary) -> String:
	if catalog == null or ugc_registry == null:
		return FALLBACK_FURN_ITEM_ID
	var v_args: Dictionary = blob_dict.duplicate(true) if (blob_dict.has("blueprint") and blob_dict["blueprint"] is Dictionary) else {
		"name": String(blob_dict.get("name", "海港赠礼")).substr(0, 16),
		"place": String(blob_dict.get("place", "floor")),
		"fp": blob_dict.get("fp", [2, 2]),
		"tags": blob_dict.get("tags", []),
		"blueprint": blob_dict.duplicate(true),
	}
	var val_res: Dictionary = IsleUgcValidatorScript.validate(catalog, v_args)
	if not bool(val_res.get("ok", false)):
		return FALLBACK_FURN_ITEM_ID
	val_res["author_name"] = String(gift_meta.get("gift_from_name", ""))
	var out_iid := String(val_res["item_id"])
	var clean_bp := (val_res["bp"] as Dictionary).duplicate(true)
	var clean_hash := String(val_res["bp_hash"])
	var written: Dictionary = ugc_registry.write_blueprint_side_file(clean_hash, clean_bp)
	if not written.get("ok", false):
		return FALLBACK_FURN_ITEM_ID
	var dk := int(kernel.clock.get_current_day_key()) if (kernel != null and kernel.get("clock") != null) else 0
	var reg_op := func() -> Dictionary:
		return ugc_registry.register_validated_creation(val_res, "harbor_gift", dk, true)
	var main_sess_ug: Variant = _get_main_session()
	var rr: Dictionary = main_sess_ug.commit_op("player", "harbor_gift_register_ugc", reg_op) as Dictionary if main_sess_ug != null else reg_op.call()
	if bool(rr.get("ok", false)):
		ugc_registry.publish_runtime_item(out_iid)
		return out_iid
	return FALLBACK_FURN_ITEM_ID


func _commit_received_harbor_gift(iid: String, qty: int, var_s: String, meta_d: Dictionary, drop_uid: String = "", owner_cid: String = "") -> void:
	var final_iid := iid
	if db != null and not bool(db.call("has_item", final_iid)):
		if final_iid.begins_with("ugc_") and not _gift_room().is_empty():
			return
		final_iid = FALLBACK_FURN_ITEM_ID
	var winner_cid := owner_cid.strip_edges().to_lower()
	if winner_cid.is_empty() and nook_miles != null and not drop_uid.is_empty():
		winner_cid = String(nook_miles.gift_owner_cids.get(drop_uid, "")).strip_edges().to_lower()
	if winner_cid.is_empty():
		winner_cid = _resolve_active_actor_cid()
	var snap := {
		"id": final_iid,
		"qty": qty,
		"durability": -1,
		"variant": var_s,
		"meta": meta_d,
	}
	var grant_op := func() -> Dictionary:
		if nook_miles != null and not drop_uid.is_empty():
			if nook_miles.has_delivered_tabletop_drop_uid(drop_uid):
				return {"ok": true, "already_delivered": true}
			nook_miles.mark_tabletop_drop_uid_delivered(drop_uid, _gift_room())
		return _deliver_snapshot_to_pockets_or_storage(snap, winner_cid)
	var main_sess_rg: Variant = _get_main_session()
	var commit_actor_rg := "player" if winner_cid == "clover" else winner_cid
	var res: Dictionary = main_sess_rg.commit_op(commit_actor_rg, "harbor_gift_received", grant_op) as Dictionary if main_sess_rg != null else grant_op.call()
	if bool(res.get("ok", false)):
		_ack_gift(drop_uid)
	if bool(res.get("ok", false)) and kernel != null and kernel.get("ui_root") != null:
		var uir: Variant = kernel.get("ui_root")
		var from_hm := String(meta_d.get("gift_from_home", "")).strip_edges()
		var from_nm := String(meta_d.get("gift_from_name", "旅人")).strip_edges()
		var from_lbl := ("%s · %s" % [from_hm, from_nm]) if not from_hm.is_empty() else from_nm
		if String(res.get("dest", "")) in ["storage", "migration_overflow"]:
			uir.call("show_toast", "收下来自 %s 的海港赠礼（口袋已满，已妥善存入家中储物）" % from_lbl)
		else:
			uir.call("show_toast", "收下来自 %s 的海港赠礼" % from_lbl)
		uir.call("refresh_all_views")


func on_blob_ready(blob_hash: String, data: Dictionary) -> void:
	var h := blob_hash.strip_edges().to_lower()
	if _pending_furn_bp_uids.has(h):
		var uids: Array = _pending_furn_bp_uids[h] as Array
		_pending_furn_bp_uids.erase(h)
		var vr := validate_and_register_remote_blueprint(h, data)
		if bool(vr.get("ok", false)):
			var resolved_iid := String(vr["item_id"])
			var hmap := _get_harbor_map()
			for u_v in uids:
				var fuid := String(u_v)
				if not _placed_furniture.has(fuid):
					continue
				var rec := _placed_furniture[fuid] as Dictionary
				var pid := String(rec.get("pid", ""))
				rec["render_item_id"] = resolved_iid
				if hmap != null and hmap.placements.has(pid):
					var upd := (hmap.placements[pid] as Dictionary).duplicate(true)
					upd["item_id"] = resolved_iid
					upd["def_id"] = resolved_iid
					if not hmap.update_placement(pid, upd):
						push_error("Harbor blueprint placement update rejected uid=%s" % fuid)
						continue
					_track_footprint(upd)
			_flush_furniture()
	if _pending_gift_bp_claims.has(h):
		var claims: Array = _pending_gift_bp_claims[h] as Array
		_pending_gift_bp_claims.erase(h)
		for cl_v in claims:
			var cl := cl_v as Dictionary
			var perm_iid := _register_permanent_gifted_ugc(h, data, cl.get("meta", {}) as Dictionary)
			if perm_iid == FALLBACK_FURN_ITEM_ID and cl.get("tracked", false):
				continue
			_commit_received_harbor_gift(perm_iid, int(cl.get("qty", 1)), String(cl.get("variant", "")), cl.get("meta", {}) as Dictionary, String(cl.get("drop_uid", "")), String(cl.get("owner_cid", "")))
	_on_tabletop_gift_blob_ready(h, data)


func on_blob_failed(blob_hash: String, reason: String) -> void:
	var h := blob_hash.strip_edges().to_lower()
	_pending_furn_bp_uids.erase(h)
	_remote_bp_rejected[h] = reason
	if _pending_gift_bp_claims.has(h):
		var claims: Array = _pending_gift_bp_claims[h] as Array
		_pending_gift_bp_claims.erase(h)
		for cl_v in claims:
			var cl := cl_v as Dictionary
			if cl.get("tracked", false):
				continue
			_commit_received_harbor_gift(FALLBACK_FURN_ITEM_ID, int(cl.get("qty", 1)), String(cl.get("variant", "")), cl.get("meta", {}) as Dictionary, String(cl.get("drop_uid", "")), String(cl.get("owner_cid", "")))
	_on_tabletop_gift_blob_failed(h, reason)


# ==============================================================================
# Recoverable Tabletop Box Gift Restoration (P0 Crash-Safe Persistent Queue)
# Persists pending recipient deliveries by drop_uid inside v8 nook_miles
# (`pending_tabletop_gifts` + bounded `delivered_tabletop_drop_uids`) BEFORE
# downloading blobs, and ONLY clears once all required blobs verify & commit!
# Preserves real original_author + lineage + license, can_edit=false, 0G unsellable,
# and retries across reboots/reconnects WITHOUT ever degrading to furn_camp_stool!
# ==============================================================================
static func _build_tabletop_gift_required_hashes(box_ref: Dictionary) -> Array[String]:
	var req_hashes: Array[String] = []
	var mh := String(box_ref.get("manifest_hash", "")).strip_edges().to_lower()
	if IsleSaveScript._is_sha256_hex(mh):
		req_hashes.append(mh)
	var src_h := String(box_ref.get("source_manifest_hash", "")).strip_edges().to_lower()
	if IsleSaveScript._is_sha256_hex(src_h) and not req_hashes.has(src_h):
		req_hashes.append(src_h)
	for list_k in ["sketch_bundle_hashes", "layout_bundle_hashes"]:
		var arr_v: Variant = box_ref.get(list_k, [])
		if arr_v is Array:
			for hv in (arr_v as Array):
				var hs := String(hv).strip_edges().to_lower()
				if IsleSaveScript._is_sha256_hex(hs) and not req_hashes.has(hs):
					req_hashes.append(hs)
	var app_h := String(box_ref.get("appearance_bp_hash", "")).strip_edges().to_lower()
	if IsleSaveScript._is_sha256_hex(app_h) and not req_hashes.has(app_h):
		req_hashes.append(app_h)
	return req_hashes


func _build_runtime_tabletop_gift_rec(drop_uid: String, persisted: Dictionary) -> Dictionary:
	var box_ref: Dictionary = (persisted.get("box_ref", {}) as Dictionary).duplicate(true) if persisted.get("box_ref") is Dictionary else {}
	var mh := String(box_ref.get("manifest_hash", "")).strip_edges().to_lower()
	var req_hashes := _build_tabletop_gift_required_hashes(box_ref)
	var app_h := String(box_ref.get("appearance_bp_hash", "")).strip_edges().to_lower()
	if not IsleSaveScript._is_sha256_hex(app_h):
		app_h = ""
	var meta_d: Dictionary = (persisted.get("meta", {}) as Dictionary).duplicate(true) if persisted.get("meta") is Dictionary else {}
	meta_d["harbor_gift"] = true
	meta_d["sell_price_override"] = 0
	return {
		"recovery_id": drop_uid,
		"drop_uid": drop_uid,
		"owner_cid": String(persisted.get("owner_cid", "clover")).strip_edges().to_lower(),
		"box_ref": box_ref,
		"manifest_hash": mh,
		"required_hashes": req_hashes,
		"optional_app_hash": app_h,
		"collected_blobs": {},
		"missing_hashes": req_hashes.duplicate(),
		"granted_item": (persisted.get("granted_item", {}) as Dictionary).duplicate(true) if persisted.get("granted_item") is Dictionary else {},
		"meta": meta_d,
		"qty": clampi(int(persisted.get("qty", 1)), 1, 99),
		"variant": String(persisted.get("variant", "")).strip_edges(),
		"claimed_ms": maxi(0, int(persisted.get("claimed_ms", 0))),
		"status": String(persisted.get("status", "downloading")).strip_edges(),
		"last_error": String(persisted.get("last_error", "")).strip_edges(),
	}


func _hydrate_pending_tabletop_gifts_from_save() -> void:
	if nook_miles == null or not (nook_miles.get("pending_tabletop_gifts") is Dictionary):
		return
	var saved_map: Dictionary = nook_miles.pending_tabletop_gifts
	for du_k in saved_map.keys():
		var duid := String(du_k).strip_edges()
		if duid.is_empty():
			continue
		if nook_miles.has_delivered_tabletop_drop_uid(duid):
			_pending_tabletop_gift_downloads.erase(duid)
			continue
		var persisted_v: Variant = saved_map[du_k]
		if not (persisted_v is Dictionary):
			continue
		if not _pending_tabletop_gift_downloads.has(duid):
			_pending_tabletop_gift_downloads[duid] = _build_runtime_tabletop_gift_rec(duid, persisted_v as Dictionary)


func _persist_pending_tabletop_gift_status(drop_uid: String, status_s: String, err_s: String) -> void:
	if nook_miles == null or not nook_miles.pending_tabletop_gifts.has(drop_uid):
		return
	var cur: Dictionary = nook_miles.get_pending_tabletop_gift(drop_uid)
	if String(cur.get("status", "")) == status_s and String(cur.get("last_error", "")) == err_s:
		return
	cur["status"] = status_s
	cur["last_error"] = err_s
	nook_miles.upsert_pending_tabletop_gift(drop_uid, cur)


func _begin_tabletop_gift_recovery(granted_item: Dictionary, box_ref: Dictionary, meta_d: Dictionary, qty: int, var_s: String, drop_uid: String = "", owner_cid: String = "") -> void:
	var mh := String(box_ref.get("manifest_hash", "")).strip_edges().to_lower()
	var clean_uid := drop_uid.strip_edges()
	if clean_uid.is_empty():
		clean_uid = String(meta_d.get("drop_uid", "")).strip_edges()
	if clean_uid.is_empty():
		var g_fp := String(meta_d.get("gift_from_fp", "peer")).strip_edges().to_lower()
		clean_uid = "ttg_%s_%s" % [mh.substr(0, 12), g_fp.substr(0, 12)]

	# Idempotency guard: never deliver the same drop_uid twice across reconnects/restarts!
	if nook_miles != null and nook_miles.has_delivered_tabletop_drop_uid(clean_uid):
		_pending_tabletop_gift_downloads.erase(clean_uid)
		return

	var winner_cid := owner_cid.strip_edges().to_lower()
	if winner_cid.is_empty() and nook_miles != null:
		winner_cid = String(nook_miles.gift_owner_cids.get(clean_uid, "")).strip_edges().to_lower()
	if winner_cid.is_empty():
		winner_cid = _resolve_active_actor_cid()

	var persist_rec := {
		"drop_uid": clean_uid,
		"owner_cid": winner_cid,
		"box_ref": box_ref.duplicate(true),
		"granted_item": granted_item.duplicate(true),
		"meta": meta_d.duplicate(true),
		"qty": clampi(qty, 1, 99),
		"variant": var_s.strip_edges(),
		"claimed_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"status": "downloading",
		"last_error": "",
	}
	# Crash-safe persistence FIRST: commit pending recovery entry to save BEFORE downloading blobs!
	if nook_miles != null:
		var persist_op := func() -> Dictionary:
			if nook_miles.has_delivered_tabletop_drop_uid(clean_uid):
				return {"ok": true, "already_delivered": true}
			nook_miles.upsert_pending_tabletop_gift(clean_uid, persist_rec)
			return {"ok": true, "drop_uid": clean_uid}
		var main_sess_bg: Variant = _get_main_session()
		var commit_actor_bg := "player" if winner_cid == "clover" else winner_cid
		if main_sess_bg != null and not bool(main_sess_bg.get("read_only")) and not bool(main_sess_bg.get("commit_unknown_locked")):
			main_sess_bg.commit_op(commit_actor_bg, "harbor_gift_tabletop_pending", persist_op)
		else:
			persist_op.call()

	if not _pending_tabletop_gift_downloads.has(clean_uid):
		_pending_tabletop_gift_downloads[clean_uid] = _build_runtime_tabletop_gift_rec(clean_uid, persist_rec)
	_pump_tabletop_gift_recovery(clean_uid)


func _try_collect_cached_blob_for_hash(h: String) -> Dictionary:
	if net_client != null and bool(net_client.call("has_cached_blob", h)):
		var d_net: Dictionary = net_client.call("get_cached_blob", h) as Dictionary
		if IsleTabletopSchemaScript.compute_hash(d_net) == h:
			return d_net
	if ugc_registry != null and ugc_registry.has_method("_read_blob_local"):
		var loc: Dictionary = ugc_registry.call("_read_blob_local", h) as Dictionary
		if bool(loc.get("ok", false)) and loc.get("data") is Dictionary:
			var d_loc := loc["data"] as Dictionary
			if IsleTabletopSchemaScript.compute_hash(d_loc) == h:
				return d_loc
	return {}


func _pump_tabletop_gift_recovery(rec_id: String) -> Dictionary:
	_hydrate_pending_tabletop_gifts_from_save()
	if not _pending_tabletop_gift_downloads.has(rec_id):
		return {"ok": false, "reason": "unknown_recovery"}
	if nook_miles != null and nook_miles.has_delivered_tabletop_drop_uid(rec_id):
		_pending_tabletop_gift_downloads.erase(rec_id)
		if nook_miles.pending_tabletop_gifts.has(rec_id):
			var clean_dup := func() -> Dictionary:
				nook_miles.remove_pending_tabletop_gift(rec_id)
				return {"ok": true}
			if session != null and not bool(session.get("read_only")) and not bool(session.get("commit_unknown_locked")):
				session.commit_op("system", "harbor_gift_tabletop_dedupe_clean", clean_dup)
			else:
				clean_dup.call()
		return {"ok": true, "already_delivered": true}

	var rec := _pending_tabletop_gift_downloads[rec_id] as Dictionary
	var collected: Dictionary = rec["collected_blobs"] as Dictionary
	var req_hashes: Array = rec["required_hashes"] as Array
	var missing: Array[String] = []
	for hv in req_hashes:
		var h := String(hv)
		if collected.has(h):
			continue
		var cached := _try_collect_cached_blob_for_hash(h)
		if not cached.is_empty():
			collected[h] = cached
		else:
			missing.append(h)

	rec["missing_hashes"] = missing
	if missing.is_empty():
		return _finalize_tabletop_gift_recovery(rec_id)

	rec["status"] = "downloading"
	if net_client != null and net_client.has_method("fetch_blob"):
		for mh_fetch in missing:
			net_client.call("fetch_blob", mh_fetch)
	else:
		rec["status"] = "retry_needed"
		rec["last_error"] = "offline"
		_persist_pending_tabletop_gift_status(rec_id, "retry_needed", "offline")
	return {"ok": true, "pending": true, "missing": missing.duplicate()}


func _finalize_tabletop_gift_recovery(rec_id: String) -> Dictionary:
	if not _pending_tabletop_gift_downloads.has(rec_id):
		return {"ok": false, "reason": "unknown_recovery"}
	var rec := _pending_tabletop_gift_downloads[rec_id] as Dictionary
	var mh := String(rec["manifest_hash"])
	var collected: Dictionary = rec["collected_blobs"] as Dictionary
	for req_hv in (rec.get("required_hashes", []) as Array):
		var rh := String(req_hv)
		if not collected.has(rh) or not (collected[rh] is Dictionary) or IsleTabletopSchemaScript.compute_hash(collected[rh]) != rh:
			rec["status"] = "retry_needed"
			rec["last_error"] = "missing_or_corrupt_blob"
			_persist_pending_tabletop_gift_status(rec_id, "retry_needed", "missing_or_corrupt_blob")
			return {"ok": false, "reason": "missing_or_corrupt_blob", "hash": rh}
	if ugc_registry == null:
		rec["status"] = "retry_needed"
		rec["last_error"] = "ugc_registry_missing"
		_persist_pending_tabletop_gift_status(rec_id, "retry_needed", "ugc_registry_missing")
		return {"ok": false, "reason": "ugc_registry_missing"}

	var manifest_in := (collected[mh] as Dictionary).duplicate(true)
	var meta_d := (rec["meta"] as Dictionary).duplicate(true)
	var giver_fp := String(meta_d.get("gift_from_fp", "")).strip_edges().to_lower()
	var giver_nm := String(meta_d.get("gift_from_name", "旅人")).strip_edges()
	var dk := int(kernel.clock.get_current_day_key()) if (kernel != null and kernel.get("clock") != null) else 0
	var qty_i := clampi(int(rec.get("qty", 1)), 1, 99)
	var var_s := String(rec.get("variant", ""))
	var winner_cid := String(rec.get("owner_cid", "")).strip_edges().to_lower()
	if winner_cid.is_empty() and nook_miles != null:
		winner_cid = String(nook_miles.gift_owner_cids.get(rec_id, "")).strip_edges().to_lower()
	if winner_cid.is_empty():
		winner_cid = "clover"

	# Atomic delivery commit: register gifted box + deliver item to recorded owner_cid + remove pending + record delivered drop_uid!
	var deliver_op := func() -> Dictionary:
		if nook_miles != null and nook_miles.has_delivered_tabletop_drop_uid(rec_id):
			nook_miles.remove_pending_tabletop_gift(rec_id)
			return {"ok": true, "already_delivered": true}
		var rr: Dictionary = ugc_registry.receive_gifted_tabletop_box(manifest_in, collected, giver_fp, giver_nm, "", dk)
		if not bool(rr.get("ok", false)):
			return rr
		var local_box_id := String(rr.get("box_id", ""))
		var item_id: String = ugc_registry.call("ensure_tabletop_box_runtime_item", local_box_id)
		if item_id.is_empty():
			return {"ok": false, "reason": "runtime_item_failed"}
		var final_meta := meta_d.duplicate(true)
		final_meta["harbor_gift"] = true
		final_meta["sell_price_override"] = 0
		final_meta["tabletop_box_id"] = local_box_id
		var snap := {
			"id": item_id,
			"qty": qty_i,
			"durability": -1,
			"variant": var_s,
			"meta": final_meta,
		}
		var dr := _deliver_snapshot_to_pockets_or_storage(snap, winner_cid)
		if not bool(dr.get("ok", false)):
			return dr
		if nook_miles != null:
			nook_miles.remove_pending_tabletop_gift(rec_id)
			nook_miles.mark_tabletop_drop_uid_delivered(rec_id, _gift_room())
		return {
			"ok": true,
			"box_id": local_box_id,
			"item_id": item_id,
			"can_edit": false,
			"owner_cid": winner_cid,
			"dest": String(dr.get("dest", "pockets")),
			"meta": final_meta,
		}

	var main_sess_ft: Variant = _get_main_session()
	var commit_actor_ft := "player" if winner_cid == "clover" else winner_cid
	var res: Dictionary = main_sess_ft.commit_op(commit_actor_ft, "harbor_gift_deliver_tabletop", deliver_op) as Dictionary if main_sess_ft != null else deliver_op.call()
	if not bool(res.get("ok", false)):
		var rsn := String(res.get("reason", "deliver_failed"))
		rec["status"] = "retry_needed"
		rec["last_error"] = rsn
		_persist_pending_tabletop_gift_status(rec_id, "retry_needed", rsn)
		return res

	_pending_tabletop_gift_downloads.erase(rec_id)
	_ack_gift(rec_id)
	if not bool(res.get("already_delivered", false)) and kernel != null and kernel.get("ui_root") != null:
		var uir: Variant = kernel.get("ui_root")
		var from_hm := String(meta_d.get("gift_from_home", "")).strip_edges()
		var from_nm := String(meta_d.get("gift_from_name", "旅人")).strip_edges()
		var from_lbl := ("%s · %s" % [from_hm, from_nm]) if not from_hm.is_empty() else from_nm
		if String(res.get("dest", "")) in ["storage", "migration_overflow"]:
			uir.call("show_toast", "收下来自 %s 的海港桌游盒赠礼（口袋已满，已妥善存入家中储物）" % from_lbl)
		else:
			uir.call("show_toast", "收下来自 %s 的海港桌游盒赠礼" % from_lbl)
		uir.call("refresh_all_views")
	return res


func _on_tabletop_gift_blob_ready(blob_hash: String, data: Dictionary) -> void:
	_hydrate_pending_tabletop_gifts_from_save()
	if _pending_tabletop_gift_downloads.is_empty():
		return
	var h := blob_hash.strip_edges().to_lower()
	var ids := _pending_tabletop_gift_downloads.keys()
	for id_v in ids:
		var rec_id := String(id_v)
		if not _pending_tabletop_gift_downloads.has(rec_id):
			continue
		var rec := _pending_tabletop_gift_downloads[rec_id] as Dictionary
		var req_h: Array = rec["required_hashes"] as Array
		if req_h.has(h):
			if IsleTabletopSchemaScript.compute_hash(data) == h:
				(rec["collected_blobs"] as Dictionary)[h] = data.duplicate(true)
				_pump_tabletop_gift_recovery(rec_id)


func _on_tabletop_gift_blob_failed(blob_hash: String, reason: String) -> void:
	_hydrate_pending_tabletop_gifts_from_save()
	if _pending_tabletop_gift_downloads.is_empty():
		return
	var h := blob_hash.strip_edges().to_lower()
	var affected := false
	for rec_id in _pending_tabletop_gift_downloads.keys():
		var rec := _pending_tabletop_gift_downloads[rec_id] as Dictionary
		var req_h: Array = rec["required_hashes"] as Array
		if req_h.has(h):
			rec["status"] = "retry_needed"
			rec["last_error"] = reason
			_persist_pending_tabletop_gift_status(String(rec_id), "retry_needed", reason)
			affected = true
	if affected and kernel != null and kernel.get("ui_root") != null:
		kernel.get("ui_root").call("show_toast", "桌游盒赠礼素材待补齐，已持久化保存，重连后自动恢复")


func get_pending_tabletop_gift_downloads() -> Array[Dictionary]:
	_hydrate_pending_tabletop_gifts_from_save()
	var out: Array[Dictionary] = []
	var ks := _pending_tabletop_gift_downloads.keys()
	ks.sort()
	for k in ks:
		var rec := (_pending_tabletop_gift_downloads[k] as Dictionary).duplicate(true)
		rec.erase("collected_blobs")
		out.append(rec)
	return out


func retry_pending_tabletop_gift_downloads() -> Dictionary:
	_hydrate_pending_tabletop_gifts_from_save()
	var retried := 0
	var completed := 0
	var still_pending := 0
	var ids := _pending_tabletop_gift_downloads.keys()
	for id_v in ids:
		var rec_id := String(id_v)
		retried += 1
		var r := _pump_tabletop_gift_recovery(rec_id)
		if bool(r.get("ok", false)) and not bool(r.get("pending", false)):
			completed += 1
		else:
			still_pending += 1
	return {
		"ok": true,
		"retried": retried,
		"completed": completed,
		"still_pending": still_pending,
	}


func _pop_pending_mutation(preferred_op: String = "") -> Dictionary:
	if _pending_mutations.is_empty():
		return {}
	if not preferred_op.is_empty():
		for i in range(_pending_mutations.size()):
			if String((_pending_mutations[i] as Dictionary).get("op", "")) == preferred_op:
				var hit := _pending_mutations[i] as Dictionary
				_pending_mutations.remove_at(i)
				return hit
		return {}
	var head := _pending_mutations[0] as Dictionary
	_pending_mutations.remove_at(0)
	return head


func on_server_error(msg: Dictionary) -> void:
	var code := String(msg.get("code", "")).strip_edges()
	var action := String(msg.get("action", "")).strip_edges()

	# P0-4: Explicit item_claim errors carry `drop_uid` (or action == "item_claim") -> NEVER refund any drop/place escrow!
	if msg.has("drop_uid") or action == "item_claim" or code in ["already_claimed", "drop_not_found"]:
		if msg.has("drop_uid"):
			_release_claim(String(msg["drop_uid"]))
		if kernel != null and kernel.get("ui_root") != null:
			if code == "gift_inbox_full":
				kernel.get("ui_root").call("show_toast", "仍有赠礼待结算，请双方重新连接原房间后再试")
			elif code == "already_claimed" or code == "drop_not_found":
				kernel.get("ui_root").call("show_toast", "这份礼物刚刚已被其他旅人抢先领走啦")
			elif code == "too_far":
				kernel.get("ui_root").call("show_toast", "请走近一点再拾取海港礼物")
		return

	# P1-4 / P2-8: Seat rejection (`seat_occupied` / `invalid_seat_zone`) or rate-limited state while seat ack pending -> stand up local hero cleanly from optimistic sit!
	if code in ["seat_occupied", "invalid_seat_zone"] or (code == "rate_limited" and action == "state"):
		if kernel != null and kernel.has_method("_on_harbor_seat_rejected"):
			if code in ["seat_occupied", "invalid_seat_zone"] or bool(kernel.get("_harbor_seat_pending_ack")):
				kernel.call("_on_harbor_seat_rejected")
		if code == "seat_occupied" and kernel != null and kernel.get("ui_root") != null:
			kernel.get("ui_root").call("show_toast", "这个座位已经有人坐着啦")
		elif code == "invalid_seat_zone" and kernel != null and kernel.get("ui_root") != null:
			kernel.get("ui_root").call("show_toast", "当前区域无法坐在这个座位上")
		return

	# P2-4: Photo countdown errors are handled by IsleKernel._on_harbor_server_error (never refund escrow!).
	if code in ["photo_cue_cooldown", "not_on_photo_stage"]:
		return

	# P0-4: Errors explicitly attributed to non-mutation actions (say/move/state/fish/furn_stow/hello) MUST NEVER refund escrow!
	if not action.is_empty() and action not in ["furn_place", "item_drop"]:
		return

	# P0-4: Unified FIFO attribution for furn_place & item_drop rejections (idempotent by escrow_id!)
	var furn_only_codes := ["furn_limit_reached", "tile_occupied", "invalid_item_id", "invalid_rotation"]
	var drop_only_codes := ["banned_drop_item", "invalid_item", "invalid_item_qty", "invalid_item_meta", "item_too_large", "drop_limit_reached"]
	var shared_mut_codes := ["no_place_zone", "out_of_bounds", "too_far", "invalid_bp_hash"]

	var mut: Dictionary = {}
	if action == "furn_place" or code in furn_only_codes:
		mut = _pop_pending_mutation("furn_place")
	elif action == "item_drop" or code in drop_only_codes:
		mut = _pop_pending_mutation("item_drop")
	elif action.is_empty() and code in shared_mut_codes and not _pending_mutations.is_empty():
		mut = _pop_pending_mutation("")

	if not mut.is_empty():
		var eid := String(mut.get("escrow_id", ""))
		var op_kind := String(mut.get("op", ""))
		_refund_single_escrow_id(eid)
		if kernel != null and kernel.get("ui_root") != null:
			var toast_msg := "此处无法摆放家具，已退回随身口袋"
			if op_kind == "item_drop":
				toast_msg = "此处无法放下礼物，已退回随身口袋"
			elif code == "furn_limit_reached":
				toast_msg = "海港每人最多同时摆放 2 件家具"
			kernel.get("ui_root").call("show_toast", toast_msg)
			kernel.get("ui_root").call("refresh_all_views")


func _refund_single_escrow_id(escrow_id: String) -> void:
	if escrow_id.is_empty() or nook_miles == null:
		return
	var refund_op := func() -> Dictionary:
		var entry: Dictionary = nook_miles.remove_harbor_escrow(escrow_id)
		if entry.is_empty():
			return {"ok": false, "reason": "escrow_not_found"}
		var owner_cid := String(entry.get("owner_cid", "clover"))
		return _deliver_snapshot_to_pockets_or_storage(entry.get("slot_snapshot", {}) as Dictionary, owner_cid)
	var main_sess_rf: Variant = _get_main_session()
	if main_sess_rf != null:
		main_sess_rf.commit_op("player", "harbor_escrow_refund", refund_op)
	else:
		refund_op.call()
