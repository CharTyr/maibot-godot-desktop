extends RefCounted
class_name IsleHouseRenovation
## Authoritative House Renovation & Exterior Customization Transaction Engine.
## Embedded inside IsleHome (_v=3) so v1/v2 saves load losslessly without schema breakage.
## Enforces:
##   - Multiple free drafts from Player or connected AI Agent ("clover"); offline sim NEVER drafts/contributes.
##   - Pure cosmetic changes (player-only, instant, preserves footprint/rooms/furniture).
##   - Max 1 active structural project per house ("preparing" -> "under_construction" -> delivered).
##   - Project-isolated reserve G & reserve materials, mixed self-supply + daily boat procurement
##     (dedicated building material stash, NEVER occupying personal storage).
##   - Preparing-stage revision & cancellation: refunds unused G & unshipped procurement deposits;
##     already-delivered materials stay hero-owned (ZERO double-refund!).
##   - Optional no-interest, no-deadline, no-forced-deduction loan (>=30% fee down payment,
##     all materials ready, max 1 unpaid house loan; full-payment projects allowed while loan unpaid).
##   - Stale-quote reconfirmation guard (quote_hash check).
##   - Offline-elapsed real UTC construction timer, rollback guard, idempotent delivery,
##     original house stays 100% live during construction, displaced furniture enters free temp escrow.

const BlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")

const MAX_DRAFTS: int = 16
const MAX_CRITIQUE_PINS_PER_DRAFT: int = 8
const MAX_ROOM_DRAFTS: int = 8
const MAX_ROOM_DRAFT_OPS: int = 32
const MAX_SETTLED_HISTORY: int = 64
const MAX_PROCUREMENT_ORDERS: int = 64
const MAX_PROCUREMENT_QTY_PER_ORDER: int = 500
const VALID_DRAFT_AUTHORS: Array[String] = ["player", "clover"]
const VALID_CRITIQUE_PIN_AUTHORS: Array[String] = ["player", "clover", "starter_uchi"]
const VALID_REVIEW_DECISIONS: Array[String] = ["request_revision", "park", "reject"]
const VALID_ROOM_DRAFT_STATUSES: Array[String] = ["draft", "applied", "dismissed"]
const VALID_ROOM_DRAFT_OP_KINDS: Array[String] = ["move", "place", "stow", "ghost_sketch"]

var blueprint_rev: int = 0
var current_blueprint: Dictionary = {}
var drafts: Array[Dictionary] = []
var room_drafts: Array[Dictionary] = [] # Zero-mutation interior room staging drafts until player accepts!
var active_project: Dictionary = {}
var owned_building_materials: Dictionary = {} # item_id -> qty (dedicated stash, NOT personal storage!)
var temp_escrow_items: Array[Dictionary] = [] # [{id, qty, durability, variant, meta, from_room, reason}]
var settled_project_ids: Array[String] = []
var last_boat_settled_day: int = -1
var _seq: int = 0
var _import_errors: Array[String] = []
var last_import_migrated_blueprint: bool = false
var _cached_eff_key: String = ""
var _cached_eff_bp: Dictionary = {}


func _init() -> void:
	reset_fresh(0, "terracotta")


func invalidate_cache() -> void:
	_cached_eff_key = ""
	_cached_eff_bp = {}


func reset_fresh(stage: int = 0, roof_color: String = "terracotta") -> void:
	blueprint_rev = 0
	current_blueprint = BlueprintScript.default_blueprint_for_stage(stage, roof_color)
	drafts.clear()
	room_drafts.clear()
	active_project = {}
	owned_building_materials.clear()
	temp_escrow_items.clear()
	settled_project_ids.clear()
	last_boat_settled_day = -1
	_seq = 0
	_import_errors.clear()
	last_import_migrated_blueprint = false
	invalidate_cache()


func _next_id(prefix: String) -> String:
	_seq += 1
	return "%s_%04d" % [prefix, _seq]


func get_effective_blueprint_readonly(home_stage: int, home_roof_color: String) -> Dictionary:
	## Cached normalized blueprint for read-only callers (room lists, connections, height, specs).
	var key := "%d|%d|%s" % [blueprint_rev, home_stage, home_roof_color]
	if key == _cached_eff_key and not _cached_eff_bp.is_empty():
		return _cached_eff_bp
	if blueprint_rev <= 0 or current_blueprint.is_empty():
		_cached_eff_bp = BlueprintScript.default_blueprint_for_stage(home_stage, home_roof_color)
	else:
		_cached_eff_bp = BlueprintScript.normalize_blueprint(current_blueprint)
	_cached_eff_key = key
	return _cached_eff_bp


func get_effective_blueprint(home_stage: int, home_roof_color: String) -> Dictionary:
	## Before the first custom blueprint change (blueprint_rev == 0), stay synced with legacy home.stage
	## so legacy upgrade paths and tests mutating stage directly remain 100% consistent!
	return get_effective_blueprint_readonly(home_stage, home_roof_color).duplicate(true)


func sync_from_legacy_stage(home_stage: int, home_roof_color: String) -> void:
	if blueprint_rev > 0:
		return
	current_blueprint = BlueprintScript.default_blueprint_for_stage(home_stage, home_roof_color)
	invalidate_cache()


func has_active_project() -> bool:
	return not active_project.is_empty() and String(active_project.get("status", "")) in ["preparing", "under_construction"]


func is_preparing() -> bool:
	return not active_project.is_empty() and String(active_project.get("status", "")) == "preparing"


func is_under_construction() -> bool:
	return not active_project.is_empty() and String(active_project.get("status", "")) == "under_construction"


func get_remaining_construction_sec(clock: IsleClockScript) -> int:
	if not is_under_construction():
		return 0
	var now_utc := clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())
	return maxi(0, int(active_project.get("finish_utc", 0)) - now_utc)


static func normalize_actor_cid(actor: String) -> String:
	var s := actor.strip_edges().to_lower()
	if s == "player":
		return "clover"
	if IsleResidentStateScript.is_valid_char_id(s):
		return s
	return ""


static func is_valid_contributor_actor(actor: String) -> bool:
	var s := actor.strip_edges().to_lower()
	return s == "player" or IsleResidentStateScript.is_valid_char_id(s)


static func _is_strict_nonneg_int(raw: Variant) -> bool:
	if raw is int:
		return int(raw) >= 0
	if raw is float:
		var fv := float(raw)
		return is_finite(fv) and fv >= 0.0 and fv == floor(fv)
	return false


static func _home_bound_id(home: Variant) -> String:
	if home == null:
		return "home_clover"
	var hid_v: Variant = home.get("bound_home_id")
	var hid := String(hid_v).strip_edges() if hid_v != null else ""
	return hid if not hid.is_empty() else "home_clover"


static func _is_hero_home(home: Variant) -> bool:
	return _home_bound_id(home) == "home_clover"


static func _house_placement_bounds(tile_map: IsleTileMapScript, onboarding: IsleOnboardingScript, home: Variant = null) -> Dictionary:
	var origin := Vector2i(-1, -1)
	var pw := 3
	var ph := 3
	var pk_found := ""
	if tile_map != null:
		if home != null and home.has_method("find_own_placement_key"):
			var own_pk := String(home.call("find_own_placement_key", tile_map))
			if not own_pk.is_empty() and tile_map.placements.has(own_pk):
				var p_own := tile_map.placements[own_pk] as Dictionary
				origin = Vector2i(int(p_own.get("cx", -1)), int(p_own.get("cz", -1)))
				pw = maxi(3, int(p_own.get("w", 3)))
				ph = maxi(3, int(p_own.get("h", 3)))
				pk_found = own_pk
		else:
			for pk in tile_map.placements.keys():
				var p := tile_map.placements[pk] as Dictionary
				var k := String(p.get("kind", ""))
				if k == "player_house" or k == "player_tent":
					origin = Vector2i(int(p.get("cx", -1)), int(p.get("cz", -1)))
					pw = maxi(3, int(p.get("w", 3)))
					ph = maxi(3, int(p.get("h", 3)))
					pk_found = String(pk)
					break
	if origin.x < 0 and _is_hero_home(home) and onboarding != null and onboarding.player_tent_cell.x >= 0:
		origin = onboarding.player_tent_cell
	return {"origin": origin, "w": pw, "h": ph, "placement_id": pk_found}


func relocation_site(home, tile_map: IsleTileMapScript, onboarding: IsleOnboardingScript, site: Vector2i, homes_store: Variant = null) -> Dictionary:
	var bounds := _house_placement_bounds(tile_map, onboarding, home)
	if bounds.placement_id.is_empty() or is_under_construction() or tile_map.is_harbor_bay():
		return {"ok": false, "reason": "请在搭帐篷或扩建完工后迁移"}
	var bp := get_effective_blueprint_readonly(home.stage, home.roof_color)
	var chk := BlueprintScript.check_outdoor_footprint_site(tile_map, site.x, site.y, bounds.origin.x, bounds.origin.y,
		bounds.w, bounds.h, bounds.w, bounds.h, true, bp, String(bounds.placement_id), homes_store)
	if not chk.ok:
		chk.reason = chk.conflicts[0].label
	chk.bounds = bounds
	return chk


func relocate_home(home, tile_map: IsleTileMapScript, onboarding: IsleOnboardingScript, site: Vector2i, move_yard := true, homes_store: Variant = null) -> Dictionary:
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var chk := relocation_site(home, tile_map, onboarding, site, homes_store)
	if not chk.ok:
		return chk
	var pid := String(chk.bounds.placement_id)
	var hid := _home_bound_id(home)
	var yard_key := "hero" if hid == "home_clover" else hid
	const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
	var before := Yard.capture(tile_map, yard_key, move_yard, homes_store)
	var entry: Dictionary = tile_map.placements[pid].duplicate(true)
	entry.cx = site.x
	entry.cz = site.y
	if hid != "home_clover" or entry.has("home_id"):
		entry["home_id"] = hid
	var cleared := []
	for c in chk.wild_clear_cells:
		cleared.append(tile_map.remove_placement(tile_map.get_any_placement_at(c.x, c.y).id))
	if not tile_map.update_placement(pid, entry):
		for old in cleared:
			tile_map.add_placement(old)
		return {"ok": false, "reason": "住宅位置已被占用"}
	if hid == "home_clover" and onboarding != null:
		onboarding.player_tent_cell = site
	if is_preparing():
		active_project.target_origin = [site.x, site.y]
	return {"ok": true, "entry": entry, "site": site, "yard": Yard.finish(tile_map, home, before, null, homes_store)}


static func _room_items_snapshot(home: Variant) -> Dictionary:
	var out: Dictionary = {}
	if home == null:
		return out
	var rooms_v: Variant = home.get("rooms")
	if not (rooms_v is Dictionary):
		return out
	var rooms_d := rooms_v as Dictionary
	for rid_k in rooms_d.keys():
		var rd_v: Variant = rooms_d[rid_k]
		if rd_v is Dictionary:
			out[String(rid_k)] = ((rd_v as Dictionary).get("items", []) as Array).duplicate(true)
	return out


func quote_blueprint(
	target_bp_raw: Dictionary,
	home: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	preferred_origin: Vector2i = Vector2i(-999, -999),
	homes_store: Variant = null
) -> Dictionary:
	var h_stage := int(home.get("stage")) if home != null else 0
	var h_roof := String(home.get("roof_color")) if home != null else "terracotta"
	var cur_bp := get_effective_blueprint(h_stage, h_roof)
	var bounds := _house_placement_bounds(tile_map, onboarding, home)
	var cur_origin: Vector2i = bounds["origin"] as Vector2i
	var cur_w := int(bounds["w"])
	var cur_h := int(bounds["h"])
	var items_snap := _room_items_snapshot(home)
	return BlueprintScript.validate_and_quote(
		cur_bp, target_bp_raw, blueprint_rev, items_snap,
		tile_map, cur_origin, cur_w, cur_h, db, preferred_origin, String(bounds.get("placement_id", "")), homes_store
	)


# =============================================================================
# 1. Free Drafts (Player & Connected AI Hero Agent ONLY)
# =============================================================================
func save_draft(
	author: String,
	draft_id: String,
	title: String,
	note: String,
	target_bp_raw: Dictionary,
	home: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	clock: IsleClockScript,
	preferred_origin: Vector2i = Vector2i(-999, -999),
	homes_store: Variant = null
) -> Dictionary:
	if not is_valid_contributor_actor(author):
		return {"ok": false, "reason": "unauthorized_author"}
	if _is_hero_home(home) and onboarding != null and onboarding.tent_pending:
		return {"ok": false, "reason": "home_site_missing"}
	var quote := quote_blueprint(target_bp_raw, home, tile_map, onboarding, db, preferred_origin, homes_store)
	var now_utc := clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())
	var clean_title := title.strip_edges().left(32)
	if clean_title.is_empty():
		clean_title = "改建草案" if author == "player" else "居民改建提案"
	var clean_note := note.strip_edges().left(180)
	var pref_arr: Array = [preferred_origin.x, preferred_origin.y] if preferred_origin.x >= 0 else []
	var norm_author := normalize_actor_cid(author)

	# Update existing draft if draft_id matches
	if not draft_id.is_empty():
		for i in range(drafts.size()):
			var d := drafts[i]
			if String(d.get("id", "")) == draft_id:
				if author != "player":
					if normalize_actor_cid(String(d.get("author", ""))) != norm_author:
						return {"ok": false, "reason": "cannot_edit_other_draft"}
					if String(d.get("status", "")) == "approved":
						return {"ok": false, "reason": "draft_already_approved"}
				d["title"] = clean_title
				d["note"] = clean_note
				d["blueprint"] = (quote["normalized_blueprint"] as Dictionary).duplicate(true)
				d["preferred_origin"] = pref_arr
				d["base_revision"] = blueprint_rev
				d["quote"] = _compact_quote_snapshot(quote)
				d["status"] = "draft"
				d["updated_utc"] = now_utc
				drafts[i] = d
				return {"ok": true, "draft": d.duplicate(true), "quote": quote}

	if drafts.size() >= MAX_DRAFTS:
		# Evict oldest rejected/parked draft first
		var evict_idx := -1
		for i in range(drafts.size() - 1, -1, -1):
			if String(drafts[i].get("status", "")) in ["rejected", "parked", "approved"]:
				evict_idx = i
				break
		if evict_idx >= 0:
			drafts.remove_at(evict_idx)
		else:
			return {"ok": false, "reason": "draft_limit_reached"}

	var new_id := _next_id("draft")
	var rec := {
		"id": new_id,
		"author": author,
		"title": clean_title,
		"note": clean_note,
		"status": "draft",
		"review_comment": "",
		"critique_pins": [],
		"blueprint": (quote["normalized_blueprint"] as Dictionary).duplicate(true),
		"preferred_origin": pref_arr,
		"base_revision": blueprint_rev,
		"quote": _compact_quote_snapshot(quote),
		"created_utc": now_utc,
		"updated_utc": now_utc,
	}
	drafts.push_front(rec)
	return {"ok": true, "draft": rec.duplicate(true), "quote": quote}


static func _sanitize_single_line_text(raw: String, max_len: int) -> String:
	var s := raw.strip_edges()
	var out := ""
	for i in range(s.length()):
		var code := s.unicode_at(i)
		if code < 32 or code == 127:
			continue
		if (code >= 0x202A and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069):
			continue
		out += s.substr(i, 1)
		if out.length() >= max_len:
			break
	return out.strip_edges()


static func _normalize_critique_target(raw_target: String) -> String:
	var t := raw_target.strip_edges().to_lower()
	if t in ["exterior", "site"]:
		return t
	if t.begins_with("room:"):
		var rid := t.substr(5)
		if BlueprintScript.ROOM_SLOTS.has(rid):
			return "room:%s" % rid
	elif BlueprintScript.ROOM_SLOTS.has(t):
		return "room:%s" % t
	return "exterior"


static func _sanitize_critique_pins(raw_v: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (raw_v is Array):
		return out
	for pv in (raw_v as Array):
		if not (pv is Dictionary):
			continue
		var pd := pv as Dictionary
		var auth := String(pd.get("author", "player")).strip_edges()
		if not is_valid_contributor_actor(auth):
			continue
		var txt := _sanitize_single_line_text(String(pd.get("note", "")), 120)
		if txt.is_empty():
			continue
		var locks_clean: Array[String] = []
		if pd.get("keep_locks") is Array:
			for lv in (pd["keep_locks"] as Array):
				var ls := _sanitize_single_line_text(String(lv), 24)
				if not ls.is_empty() and not locks_clean.has(ls) and locks_clean.size() < 8:
					locks_clean.append(ls)
		out.append({
			"id": _sanitize_single_line_text(String(pd.get("id", "pin_%d" % (out.size() + 1))), 32),
			"author": auth,
			"target": _normalize_critique_target(String(pd.get("target", "exterior"))),
			"keep_locks": locks_clean,
			"note": txt,
			"utc": maxi(0, int(pd.get("utc", 0))),
		})
	while out.size() > MAX_CRITIQUE_PINS_PER_DRAFT:
		out.remove_at(0)
	return out


func add_draft_critique_pin(
	actor: String,
	draft_id: String,
	target: String,
	note: String,
	keep_locks: Array = [],
	clock: IsleClockScript = null
) -> Dictionary:
	## Advisory spatial critique pin on a renovation draft (<= 8 pins FIFO).
	## Partner ("starter_uchi") may post advisory comments here, NEVER approve/modify blueprints/spend G!
	if not is_valid_contributor_actor(actor):
		return {"ok": false, "reason": "unauthorized_actor"}
	var clean_note := _sanitize_single_line_text(note, 120)
	if clean_note.is_empty():
		return {"ok": false, "reason": "empty_critique_note"}
	var idx := _find_draft_idx(draft_id)
	if idx < 0:
		return {"ok": false, "reason": "draft_not_found"}
	var d := drafts[idx]
	if String(d.get("status", "")) == "approved":
		return {"ok": false, "reason": "draft_already_approved"}
	var locks_clean: Array[String] = []
	for lv in keep_locks:
		var ls := _sanitize_single_line_text(String(lv), 24)
		if not ls.is_empty() and not locks_clean.has(ls) and locks_clean.size() < 8:
			locks_clean.append(ls)
	var now_utc := clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())
	var pins: Array[Dictionary] = _sanitize_critique_pins(d.get("critique_pins", []))
	var pin_rec := {
		"id": _next_id("pin"),
		"author": actor,
		"target": _normalize_critique_target(target),
		"keep_locks": locks_clean,
		"note": clean_note,
		"utc": now_utc,
	}
	pins.append(pin_rec)
	while pins.size() > MAX_CRITIQUE_PINS_PER_DRAFT:
		pins.remove_at(0)
	d["critique_pins"] = pins
	d["updated_utc"] = now_utc
	drafts[idx] = d
	return {"ok": true, "draft_id": draft_id, "pin": pin_rec.duplicate(true), "pins_count": pins.size()}


func get_draft_critique_pins(draft_id: String) -> Array[Dictionary]:
	var idx := _find_draft_idx(draft_id)
	if idx < 0:
		return []
	return _sanitize_critique_pins(drafts[idx].get("critique_pins", []))


# =============================================================================
# 1B. Zero-Mutation Interior Room Layout Staging Drafts (`room_drafts`)
# =============================================================================
func _find_room_draft_idx(draft_id: String) -> int:
	for i in range(room_drafts.size()):
		if String(room_drafts[i].get("id", "")) == draft_id:
			return i
	return -1


func add_room_draft(
	author: String,
	room_id: String,
	title: String,
	note: String,
	ops: Array,
	home: Variant,
	db: IsleContentDBScript,
	finishes_preview: Dictionary = {},
	clock: IsleClockScript = null,
	draft_id: String = ""
) -> Dictionary:
	## Saves a zero-mutation room layout draft (NEVER mutates live `home.rooms` until explicit player acceptance!).
	## Validates unlocked room, rejects any op targeting protected/locked/keepsake/gift furniture, and dry-runs coordinates.
	if not VALID_DRAFT_AUTHORS.has(author):
		return {"ok": false, "reason": "unauthorized_author"}
	var rid := room_id.strip_edges()
	if not BlueprintScript.ROOM_SLOTS.has(rid):
		return {"ok": false, "reason": "invalid_room_id"}
	if home != null and home.has_method("get_unlocked_rooms"):
		var unlocked: Array = home.call("get_unlocked_rooms") as Array
		if not unlocked.has(rid):
			return {"ok": false, "reason": "room_locked"}
	if ops.is_empty() and finishes_preview.is_empty():
		return {"ok": false, "reason": "empty_room_draft"}
	if ops.size() > MAX_ROOM_DRAFT_OPS:
		return {"ok": false, "reason": "too_many_room_draft_ops"}

	var sim_items: Array = []
	var live_by_uid: Dictionary = {}
	if home != null and home.get("rooms") is Dictionary:
		var h_rooms := home.get("rooms") as Dictionary
		if h_rooms.has(rid) and h_rooms[rid] is Dictionary:
			var raw_items: Array = (h_rooms[rid] as Dictionary).get("items", []) as Array
			for it_v in raw_items:
				if it_v is Dictionary:
					var itd := (it_v as Dictionary).duplicate(true)
					sim_items.append(itd)
					var u := String(itd.get("uid", ""))
					if not u.is_empty():
						live_by_uid[u] = itd

	var mask_info: Dictionary = {}
	if home != null and home.has_method("get_room_mask_info"):
		mask_info = home.call("get_room_mask_info", rid) as Dictionary

	var clean_ops: Array[Dictionary] = []
	for op_v in ops:
		if not (op_v is Dictionary):
			return {"ok": false, "reason": "invalid_room_draft_op"}
		var op := op_v as Dictionary
		var kind := String(op.get("kind", "")).strip_edges().to_lower()
		if not VALID_ROOM_DRAFT_OP_KINDS.has(kind):
			return {"ok": false, "reason": "invalid_room_draft_op_kind"}
		if kind == "move":
			var uid := String(op.get("uid", "")).strip_edges()
			if uid.is_empty():
				return {"ok": false, "reason": "missing_uid"}
			if live_by_uid.has(uid):
				var cur_it := live_by_uid[uid] as Dictionary
				if _is_protected_item_entry(cur_it):
					return {"ok": false, "reason": "protected_item_in_draft", "uid": uid}
				var nx2 := int(op.get("x2", cur_it.get("x2", 0)))
				var nz2 := int(op.get("z2", cur_it.get("z2", 0)))
				var nrot := posmod(int(op.get("rot", cur_it.get("rot", 0))), 360)
				if not mask_info.is_empty() and db != null:
					var chk := IsleRoomLayoutScript.can_place(sim_items, mask_info, String(cur_it.get("id", "")), nx2, nz2, nrot, db, uid)
					if not bool(chk.get("ok", false)):
						return {"ok": false, "reason": String(chk.get("reason", "placement_invalid")), "uid": uid}
				for si in range(sim_items.size()):
					if String((sim_items[si] as Dictionary).get("uid", "")) == uid:
						var s_it := (sim_items[si] as Dictionary).duplicate(true)
						s_it["x2"] = nx2
						s_it["z2"] = nz2
						s_it["rot"] = nrot
						sim_items[si] = s_it
						break
				clean_ops.append({"kind": "move", "uid": uid, "x2": nx2, "z2": nz2, "rot": nrot})
			else:
				if home != null:
					return {"ok": false, "reason": "item_not_found", "uid": uid}
				clean_ops.append({
					"kind": "move",
					"uid": uid,
					"x2": int(op.get("x2", 0)),
					"z2": int(op.get("z2", 0)),
					"rot": posmod(int(op.get("rot", 0)), 360),
				})
		elif kind == "stow":
			var uid_s := String(op.get("uid", "")).strip_edges()
			if uid_s.is_empty():
				return {"ok": false, "reason": "missing_uid"}
			if live_by_uid.has(uid_s):
				if _is_protected_item_entry(live_by_uid[uid_s] as Dictionary):
					return {"ok": false, "reason": "protected_item_in_draft", "uid": uid_s}
				for si2 in range(sim_items.size() - 1, -1, -1):
					if String((sim_items[si2] as Dictionary).get("uid", "")) == uid_s:
						sim_items.remove_at(si2)
						break
			elif home != null:
				return {"ok": false, "reason": "item_not_found", "uid": uid_s}
			clean_ops.append({"kind": "stow", "uid": uid_s})
		elif kind == "place":
			var iid := String(op.get("item_id", "")).strip_edges()
			var src := String(op.get("source", "storage")).strip_edges()
			if not (src in ["storage", "pocket"]):
				src = "storage"
			if iid.is_empty():
				return {"ok": false, "reason": "missing_item_id"}
			var px2 := int(op.get("x2", 0))
			var pz2 := int(op.get("z2", 0))
			var prot := posmod(int(op.get("rot", 0)), 360)
			if not mask_info.is_empty() and db != null:
				if not db.has_item(iid):
					return {"ok": false, "reason": "unknown_item", "item_id": iid}
				var chk_p := IsleRoomLayoutScript.can_place(sim_items, mask_info, iid, px2, pz2, prot, db, "")
				if not bool(chk_p.get("ok", false)):
					return {"ok": false, "reason": String(chk_p.get("reason", "placement_invalid")), "item_id": iid}
				sim_items.append({"uid": "__draft_sim_%d" % clean_ops.size(), "id": iid, "x2": px2, "z2": pz2, "rot": prot})
			clean_ops.append({"kind": "place", "source": src, "item_id": iid, "x2": px2, "z2": pz2, "rot": prot})
		elif kind == "ghost_sketch":
			var sk_id := _sanitize_single_line_text(String(op.get("sketch_id", "")), 32)
			if sk_id.is_empty():
				return {"ok": false, "reason": "missing_sketch_id"}
			clean_ops.append({
				"kind": "ghost_sketch",
				"sketch_id": sk_id,
				"x2": int(op.get("x2", 0)),
				"z2": int(op.get("z2", 0)),
				"rot": posmod(int(op.get("rot", 0)), 360),
			})

	var clean_finishes: Dictionary = {}
	if finishes_preview.has("theme"):
		clean_finishes["theme"] = _sanitize_single_line_text(String(finishes_preview["theme"]), 32)
	if finishes_preview.has("floor_pattern"):
		clean_finishes["floor_pattern"] = int(finishes_preview["floor_pattern"])

	var clean_title := _sanitize_single_line_text(title, 32)
	if clean_title.is_empty():
		clean_title = "房间布置草案"
	var clean_note := _sanitize_single_line_text(note, 140)
	var now_utc := clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())

	if not draft_id.is_empty():
		var eidx := _find_room_draft_idx(draft_id)
		if eidx >= 0:
			var existing := room_drafts[eidx]
			if author == "clover" and String(existing.get("author", "")) != "clover":
				return {"ok": false, "reason": "cannot_edit_other_draft"}
			if String(existing.get("status", "")) == "applied":
				return {"ok": false, "reason": "draft_already_applied"}
			existing["room_id"] = rid
			existing["title"] = clean_title
			existing["note"] = clean_note
			existing["status"] = "draft"
			existing["base_blueprint_rev"] = blueprint_rev
			existing["ops"] = clean_ops
			existing["finishes_preview"] = clean_finishes
			existing["updated_utc"] = now_utc
			room_drafts[eidx] = existing
			return {"ok": true, "room_draft": existing.duplicate(true)}

	if room_drafts.size() >= MAX_ROOM_DRAFTS:
		var evict_i := -1
		for i in range(room_drafts.size() - 1, -1, -1):
			if String(room_drafts[i].get("status", "")) in ["applied", "dismissed"]:
				evict_i = i
				break
		if evict_i >= 0:
			room_drafts.remove_at(evict_i)
		else:
			return {"ok": false, "reason": "room_draft_limit_reached"}

	var new_id := _next_id("rdraft")
	var rec := {
		"id": new_id,
		"room_id": rid,
		"author": author,
		"title": clean_title,
		"note": clean_note,
		"status": "draft",
		"base_blueprint_rev": blueprint_rev,
		"ops": clean_ops,
		"finishes_preview": clean_finishes,
		"created_utc": now_utc,
		"updated_utc": now_utc,
	}
	room_drafts.push_front(rec)
	return {"ok": true, "room_draft": rec.duplicate(true)}


func list_room_drafts(room_id: String = "", pending_only: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rid_f := room_id.strip_edges()
	for rd in room_drafts:
		if not rid_f.is_empty() and String(rd.get("room_id", "")) != rid_f:
			continue
		if pending_only and String(rd.get("status", "")) != "draft":
			continue
		out.append(rd.duplicate(true))
	return out


func get_room_draft(draft_id: String) -> Dictionary:
	var idx := _find_room_draft_idx(draft_id.strip_edges())
	if idx < 0:
		return {}
	return room_drafts[idx].duplicate(true)


func discard_room_draft(actor: String, draft_id: String) -> Dictionary:
	## Discards a room layout draft with ZERO mutation to live rooms.
	var idx := _find_room_draft_idx(draft_id.strip_edges())
	if idx < 0:
		return {"ok": false, "reason": "room_draft_not_found"}
	var rd := room_drafts[idx]
	if actor != "player":
		if actor != "clover" or String(rd.get("author", "")) != "clover" or String(rd.get("status", "")) == "applied":
			return {"ok": false, "reason": "player_only"}
	room_drafts.remove_at(idx)
	return {"ok": true, "discarded_id": draft_id.strip_edges()}


func accept_room_draft(
	actor: String,
	draft_id: String,
	home: Variant,
	pockets: IslePocketsScript,
	db: IsleContentDBScript,
	clock: IsleClockScript = null,
	op_guard: Callable = Callable()
) -> Dictionary:
	## PLAYER ONLY: Applies a pending room layout draft to live `home.rooms` (skipping stale/protected/occupied items cleanly;
	## `ghost_sketch` entries remain non-binding guides).
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	if home == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var idx := _find_room_draft_idx(draft_id.strip_edges())
	if idx < 0:
		return {"ok": false, "reason": "room_draft_not_found"}
	var rd := room_drafts[idx]
	if String(rd.get("status", "")) != "draft":
		return {"ok": false, "reason": "room_draft_not_pending"}
	var rid := String(rd.get("room_id", "main"))
	if home.has_method("get_unlocked_rooms") and not (home.call("get_unlocked_rooms") as Array).has(rid):
		return {"ok": false, "reason": "room_locked"}

	var applied_ops := 0
	var skipped_ops: Array[Dictionary] = []
	var ghost_sketches: Array[Dictionary] = []
	for op_v in (rd.get("ops", []) as Array):
		if not (op_v is Dictionary):
			continue
		var op := op_v as Dictionary
		var kind := String(op.get("kind", ""))
		if kind == "ghost_sketch":
			ghost_sketches.append(op.duplicate(true))
			continue
		if kind == "move" or kind == "stow":
			var uid := String(op.get("uid", ""))
			var h_rooms := home.get("rooms") as Dictionary
			var cur_it: Dictionary = {}
			if h_rooms.has(rid) and h_rooms[rid] is Dictionary:
				for it_v in ((h_rooms[rid] as Dictionary).get("items", []) as Array):
					if it_v is Dictionary and String((it_v as Dictionary).get("uid", "")) == uid:
						cur_it = it_v as Dictionary
						break
			if cur_it.is_empty() or _is_protected_item_entry(cur_it):
				skipped_ops.append({"op": op.duplicate(true), "reason": "missing_or_protected"})
				continue
			var op_payload := {
				"kind": kind,
				"room_id": rid,
				"uid": uid,
				"x2": int(op.get("x2", 0)),
				"z2": int(op.get("z2", 0)),
				"rot": posmod(int(op.get("rot", 0)), 360),
			}
			if op_guard.is_valid():
				var g_res: Variant = op_guard.call(op_payload, rid, cur_it, String(cur_it.get("id", "")))
				if g_res is Dictionary and not bool((g_res as Dictionary).get("ok", true)):
					skipped_ops.append({"op": op.duplicate(true), "reason": String((g_res as Dictionary).get("reason", "occupied"))})
					continue
			var res_op: Dictionary = home.call("apply_interior_op", op_payload, pockets, db) as Dictionary
			if bool(res_op.get("ok", false)):
				applied_ops += 1
			else:
				skipped_ops.append({"op": op.duplicate(true), "reason": String(res_op.get("reason", "failed"))})
		elif kind == "place":
			var iid := String(op.get("item_id", ""))
			var src := String(op.get("source", "storage"))
			var src_idx := -1
			if src == "storage" and home.get("storage_items") is Array:
				var st_arr := home.get("storage_items") as Array
				for si in range(st_arr.size()):
					if st_arr[si] is Dictionary and String((st_arr[si] as Dictionary).get("id", "")) == iid:
						src_idx = si
						break
			elif src == "pocket" and pockets != null:
				for pi in range(pockets.slots.size()):
					var ps := pockets.slots[pi] as Dictionary
					if not ps.is_empty() and String(ps.get("id", "")) == iid:
						src_idx = pi
						break
			if src_idx < 0:
				skipped_ops.append({"op": op.duplicate(true), "reason": "source_item_missing"})
				continue
			var pl_payload := {
				"kind": "place",
				"room_id": rid,
				"source": src,
				"source_idx": src_idx,
				"x2": int(op.get("x2", 0)),
				"z2": int(op.get("z2", 0)),
				"rot": posmod(int(op.get("rot", 0)), 360),
			}
			if op_guard.is_valid():
				var gp_res: Variant = op_guard.call(pl_payload, rid, {}, iid)
				if gp_res is Dictionary and not bool((gp_res as Dictionary).get("ok", true)):
					skipped_ops.append({"op": op.duplicate(true), "reason": String((gp_res as Dictionary).get("reason", "occupied"))})
					continue
			var res_p: Dictionary = home.call("apply_interior_op", pl_payload, pockets, db) as Dictionary
			if bool(res_p.get("ok", false)):
				applied_ops += 1
			else:
				skipped_ops.append({"op": op.duplicate(true), "reason": String(res_p.get("reason", "failed"))})

	var any_occupied := skipped_ops.any(func(s): return String((s as Dictionary).get("reason", "")) == "occupied")
	if applied_ops == 0 and any_occupied:
		return {
			"ok": false,
			"reason": "occupied",
			"draft_id": draft_id.strip_edges(),
			"room_id": rid,
			"applied_ops": 0,
			"skipped_ops": skipped_ops,
			"ghost_sketches": ghost_sketches,
		}

	rd["status"] = "applied"
	rd["updated_utc"] = clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())
	room_drafts[idx] = rd
	return {
		"ok": true,
		"draft_id": draft_id.strip_edges(),
		"room_id": rid,
		"applied_ops": applied_ops,
		"skipped_ops": skipped_ops,
		"ghost_sketches": ghost_sketches,
	}


func review_draft(actor: String, draft_id: String, decision: String, comment: String = "", clock: IsleClockScript = null) -> Dictionary:
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	if not VALID_REVIEW_DECISIONS.has(decision):
		return {"ok": false, "reason": "invalid_decision"}
	var idx := _find_draft_idx(draft_id)
	if idx < 0:
		return {"ok": false, "reason": "draft_not_found"}
	var d := drafts[idx]
	if String(d.get("status", "")) == "approved":
		return {"ok": false, "reason": "draft_already_approved"}
	match decision:
		"request_revision": d["status"] = "revision_requested"
		"park": d["status"] = "parked"
		"reject": d["status"] = "rejected"
	d["review_comment"] = comment.strip_edges().left(120)
	d["updated_utc"] = clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())
	drafts[idx] = d
	return {"ok": true, "draft": d.duplicate(true)}


func delete_draft(actor: String, draft_id: String) -> Dictionary:
	var idx := _find_draft_idx(draft_id)
	if idx < 0:
		return {"ok": false, "reason": "draft_not_found"}
	var d := drafts[idx]
	if actor != "player":
		if actor != "clover" or String(d.get("author", "")) != "clover" or String(d.get("status", "")) == "approved":
			return {"ok": false, "reason": "player_only"}
	drafts.remove_at(idx)
	return {"ok": true, "deleted_id": draft_id}


func _find_draft_idx(draft_id: String) -> int:
	for i in range(drafts.size()):
		if String(drafts[i].get("id", "")) == draft_id:
			return i
	return -1


static func _compact_quote_snapshot(q: Dictionary) -> Dictionary:
	return {
		"ok": bool(q.get("ok", false)),
		"errors": (q.get("errors", []) as Array).duplicate(true),
		"change_kind": String(q.get("change_kind", "none")),
		"fee_bells": int(q.get("fee_bells", 0)),
		"min_loan_down_payment": int(q.get("min_loan_down_payment", 0)),
		"materials": (q.get("materials", {}) as Dictionary).duplicate(true),
		"duration_sec": int(q.get("duration_sec", 0)),
		"quote_hash": String(q.get("quote_hash", "")),
		"target_origin": (q.get("target_origin", []) as Array).duplicate(true),
		"suggested_origin": (q.get("suggested_origin", []) as Array).duplicate(true),
		"site_conflicts_count": (q.get("site_conflicts", []) as Array).size(),
		"displaced_count": (q.get("displaced_furniture", []) as Array).size(),
	}


# =============================================================================
# 2. Pure Cosmetic Remodel (Player Only — Preserves Footprint, Rooms & Furniture!)
# =============================================================================
func apply_cosmetic(
	actor: String,
	target_bp_raw: Dictionary,
	home: Variant,
	wallet: IsleWalletScript,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	homes_store: Variant = null
) -> Dictionary:
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	if home == null or wallet == null:
		return {"ok": false, "reason": "missing_dep"}
	if int(home.get("stage")) <= 0:
		return {"ok": false, "reason": "need_house_for_cosmetic"}
	if is_under_construction():
		return {"ok": false, "reason": "project_under_construction"}

	var quote := quote_blueprint(target_bp_raw, home, tile_map, onboarding, db, Vector2i(-999, -999), homes_store)
	var ch_kind := String(quote.get("change_kind", "none"))
	if ch_kind == "none":
		return {"ok": false, "reason": "no_changes"}
	if ch_kind != "cosmetic":
		return {"ok": false, "reason": "structural_change_requires_project", "quote": quote}
	if not bool(quote.get("ok", false)):
		return {"ok": false, "reason": "blueprint_invalid", "quote": quote}

	var fee := int(quote.get("fee_bells", 0))
	if fee > 0 and not wallet.spend_any(fee):
		return {"ok": false, "reason": "insufficient_bells", "fee_bells": fee}

	var norm := (quote["normalized_blueprint"] as Dictionary).duplicate(true)
	current_blueprint = norm
	blueprint_rev += 1
	invalidate_cache()

	# Sync roof color & any room theme/floor_pattern updates without disturbing furniture
	var new_roof := String((norm["exterior"] as Dictionary).get("roof_color", "terracotta"))
	home.set("roof_color", new_roof)
	var bp_rooms := norm["rooms"] as Dictionary
	var home_rooms: Dictionary = home.get("rooms") as Dictionary
	for rid_k in bp_rooms.keys():
		var rid := String(rid_k)
		if home_rooms.has(rid):
			var rd := (home_rooms[rid] as Dictionary).duplicate(true)
			var rbp := bp_rooms[rid] as Dictionary
			rd["theme"] = String(rbp.get("theme", rd.get("theme", "oak_warm")))
			rd["floor_pattern"] = int(rbp.get("floor_pattern", rd.get("floor_pattern", -1)))
			home_rooms[rid] = rd
	home.set("rooms", home_rooms)
	sync_tile_map_house_meta(tile_map, int(home.get("stage")), new_roof, home)
	return {"ok": true, "fee_bells": fee, "blueprint_rev": blueprint_rev, "blueprint": current_blueprint.duplicate(true)}


# =============================================================================
# 3. Project Approval, Reserves, Procurement, Revision & Cancellation
# =============================================================================
func approve_draft_to_project(
	actor: String,
	draft_id: String,
	home: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	clock: IsleClockScript,
	homes_store: Variant = null
) -> Dictionary:
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	var idx := _find_draft_idx(draft_id)
	if idx < 0:
		return {"ok": false, "reason": "draft_not_found"}
	var d := drafts[idx]
	var pref_arr: Array = d.get("preferred_origin", []) as Array if d.get("preferred_origin") is Array else []
	var pref_v := Vector2i(int(pref_arr[0]), int(pref_arr[1])) if pref_arr.size() >= 2 else Vector2i(-999, -999)
	var res := create_project_from_blueprint(
		actor, String(d.get("title", "住宅改建")), d.get("blueprint", {}) as Dictionary,
		home, tile_map, onboarding, db, clock, pref_v, draft_id, String(d.get("author", "player")), homes_store
	)
	if bool(res.get("ok", false)):
		d["status"] = "approved"
		d["updated_utc"] = clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())
		drafts[idx] = d
	return res


func _ensure_project_ledgers() -> void:
	if active_project.is_empty():
		return
	if not active_project.has("refundable_bells_by_cid") or not (active_project["refundable_bells_by_cid"] is Dictionary):
		var rb := maxi(0, int(active_project.get("reserve_bells", 0)))
		active_project["refundable_bells_by_cid"] = {"clover": rb} if rb > 0 else {}
	var orders_v: Variant = active_project.get("procurement_orders", [])
	if orders_v is Array:
		var orders_arr := orders_v as Array
		for i in range(orders_arr.size()):
			if orders_arr[i] is Dictionary:
				var od := orders_arr[i] as Dictionary
				if not od.has("payer_cid") or String(od.get("payer_cid", "")).strip_edges().is_empty():
					od["payer_cid"] = "clover"
					orders_arr[i] = od
		active_project["procurement_orders"] = orders_arr


static func _resolve_wallet_for_cid(wallet_or_resolver: Variant, cid: String) -> IsleWalletScript:
	var key := normalize_actor_cid(cid)
	if key.is_empty():
		return null
	if wallet_or_resolver is IsleWalletScript:
		return (wallet_or_resolver as IsleWalletScript) if key == "clover" else null
	if wallet_or_resolver is Dictionary:
		var wd := wallet_or_resolver as Dictionary
		var wv: Variant = wd.get(key, null)
		return wv as IsleWalletScript if (wv is IsleWalletScript) else null
	if wallet_or_resolver is Callable:
		var cb := wallet_or_resolver as Callable
		if cb.is_valid():
			var wv2: Variant = cb.call(key)
			return wv2 as IsleWalletScript if (wv2 is IsleWalletScript) else null
	return null


static func _allocate_excess_proportionally(balances: Dictionary, excess: int) -> Dictionary:
	## Deterministic largest-remainder proportional allocation over sorted char_ids.
	## Guarantees 0 <= alloc[cid] <= balances[cid] and sum(alloc.values()) == min(excess, total).
	var alloc: Dictionary = {}
	if excess <= 0 or balances.is_empty():
		return alloc
	var cids: Array = []
	var total := 0
	for k in balances.keys():
		var cid := String(k)
		var bal := maxi(0, int(balances[k]))
		if bal > 0:
			cids.append(cid)
			total += bal
	cids.sort()
	if total <= 0:
		return alloc
	if excess >= total:
		for cid_v in cids:
			alloc[String(cid_v)] = int(balances[cid_v])
		return alloc
	var assigned := 0
	var cands: Array[Dictionary] = []
	for cid_v in cids:
		var cid := String(cid_v)
		var bal := int(balances[cid])
		var prod := bal * excess
		var share := mini(bal, int(prod / total))
		var rem := prod % total
		if share > 0:
			alloc[cid] = share
		assigned += share
		cands.append({"cid": cid, "rem": rem, "cap_left": bal - share})
	var leftover := excess - assigned
	if leftover > 0:
		cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ra := int(a["rem"])
			var rb := int(b["rem"])
			if ra != rb:
				return ra > rb
			return String(a["cid"]) < String(b["cid"])
		)
		while leftover > 0:
			var progressed := false
			for ci in range(cands.size()):
				if leftover <= 0:
					break
				if int(cands[ci]["cap_left"]) > 0:
					var cid := String(cands[ci]["cid"])
					alloc[cid] = int(alloc.get(cid, 0)) + 1
					cands[ci]["cap_left"] = int(cands[ci]["cap_left"]) - 1
					leftover -= 1
					progressed = true
			if not progressed:
				break
	return alloc


func create_project_from_blueprint(
	actor: String,
	title: String,
	target_bp_raw: Dictionary,
	home: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	clock: IsleClockScript,
	preferred_origin: Vector2i = Vector2i(-999, -999),
	draft_id: String = "",
	draft_author: String = "player",
	homes_store: Variant = null
) -> Dictionary:
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	if _is_hero_home(home) and onboarding != null and onboarding.tent_pending:
		return {"ok": false, "reason": "home_site_missing"}
	if not _is_hero_home(home) and tile_map != null and String(_house_placement_bounds(tile_map, onboarding, home).get("placement_id", "")).is_empty():
		return {"ok": false, "reason": "home_site_missing"}
	if has_active_project():
		return {"ok": false, "reason": "project_already_active"}

	var quote := quote_blueprint(target_bp_raw, home, tile_map, onboarding, db, preferred_origin, homes_store)
	var ch_kind := String(quote.get("change_kind", "none"))
	if ch_kind != "structural":
		return {"ok": false, "reason": "not_structural_change", "quote": quote}
	if not bool(quote.get("ok", false)):
		return {"ok": false, "reason": "blueprint_invalid", "quote": quote}

	var now_utc := clock.get_effective_utc_sec() if clock != null else int(Time.get_unix_time_from_system())
	var pid := _next_id("proj")
	active_project = {
		"id": pid,
		"draft_id": draft_id,
		"author": draft_author,
		"title": title.strip_edges().left(32) if not title.strip_edges().is_empty() else "住宅改建工程",
		"status": "preparing",
		"blueprint": (quote["normalized_blueprint"] as Dictionary).duplicate(true),
		"target_origin": (quote["target_origin"] as Array).duplicate(true),
		"base_revision": blueprint_rev,
		"quote_hash": String(quote["quote_hash"]),
		"fee_bells": int(quote["fee_bells"]),
		"min_loan_down_payment": int(quote["min_loan_down_payment"]),
		"required_materials": (quote["materials"] as Dictionary).duplicate(true),
		"duration_sec": int(quote["duration_sec"]),
		"reserve_bells": 0,
		"refundable_bells_by_cid": {},
		"reserve_materials": {},
		"procurement_orders": [],
		"contributions": [],
		"use_loan": false,
		"loan_amount": 0,
		"created_utc": now_utc,
		"started_utc": 0,
		"finish_utc": 0,
	}
	return {"ok": true, "project": active_project.duplicate(true), "quote": quote}


func deposit_funds(actor: String, amount: int, wallet: IsleWalletScript, clock: IsleClockScript = null) -> Dictionary:
	## Player OR any valid playable resident voluntarily deposits funds into an already-approved preparing project.
	if not is_valid_contributor_actor(actor):
		return {"ok": false, "reason": "unauthorized_actor"}
	if not is_preparing():
		return {"ok": false, "reason": "no_preparing_project"}
	if wallet == null or amount <= 0:
		return {"ok": false, "reason": "invalid_amount"}
	var payer := normalize_actor_cid(actor)
	if payer.is_empty():
		return {"ok": false, "reason": "unauthorized_actor"}
	_ensure_project_ledgers()
	var fee := int(active_project.get("fee_bells", 0))
	var cur_res := int(active_project.get("reserve_bells", 0))
	var need := maxi(0, fee - cur_res)
	if need <= 0:
		return {"ok": false, "reason": "already_fully_funded"}
	var take := mini(amount, need)
	if not wallet.spend_any(take):
		return {"ok": false, "reason": "insufficient_bells"}
	active_project["reserve_bells"] = cur_res + take
	var rb_map: Dictionary = (active_project.get("refundable_bells_by_cid", {}) as Dictionary).duplicate(true)
	rb_map[payer] = int(rb_map.get(payer, 0)) + take
	active_project["refundable_bells_by_cid"] = rb_map
	_record_contribution(payer, "bells", "", 0, take, clock)
	return {
		"ok": true,
		"payer_cid": payer,
		"deposited": take,
		"reserve_bells": int(active_project["reserve_bells"]),
		"remaining_bells": maxi(0, fee - int(active_project["reserve_bells"])),
	}


static func _is_protected_item_entry(entry: Dictionary) -> bool:
	var meta_v: Variant = entry.get("meta", {})
	if not (meta_v is Dictionary):
		return false
	var meta := meta_v as Dictionary
	if bool(meta.get("protected", false)) or bool(meta.get("locked", false)) or bool(meta.get("keepsake", false)) or bool(meta.get("favorite", false)):
		return true
	if not String(meta.get("gift_from", "")).is_empty():
		return true
	return false


static func _build_materials_script() -> Script:
	return load("res://scripts/isle/activities/isle_build_materials.gd") as Script


static func is_consumable_material_entry(entry: Dictionary, item_id: String) -> bool:
	## Shared deductible-material gate: reuses `IsleBuildMaterials` eligibility (locked / harbor_gift /
	## `sell_price_override == 0`) and additionally blocks Harbor peer gifts, commerce replicas and
	## protected/keepsake/gifted stacks, so 0 G gifts can never fund a renovation.
	if entry.is_empty() or String(entry.get("id", "")) != item_id:
		return false
	if not bool(_build_materials_script().call("_usable", entry, item_id)):
		return false
	if _is_protected_item_entry(entry):
		return false
	var meta: Dictionary = entry.get("meta", {}) as Dictionary if (entry.get("meta") is Dictionary) else {}
	if not String(meta.get("gift_from_fp", "")).strip_edges().is_empty():
		return false
	if bool(meta.get("commerce_replica", false)):
		return false
	return true


static func count_consumable_materials(pockets: IslePocketsScript, home: Variant, item_id: String, allow_home_sources: bool = true) -> int:
	var total := 0
	if pockets != null:
		for i in range(pockets.slots.size()):
			if i == pockets.equipped_slot:
				continue
			var sd := pockets.slots[i] as Dictionary
			if is_consumable_material_entry(sd, item_id):
				total += maxi(1, int(sd.get("qty", 1)))
	if allow_home_sources and home != null:
		var home_list: Array = (home as Array) if (home is Array) else [home]
		for h_el in home_list:
			if h_el == null or not (h_el.get("storage_items") is Array):
				continue
			for st_v in (h_el.get("storage_items") as Array):
				if st_v is Dictionary and is_consumable_material_entry(st_v as Dictionary, item_id):
					total += maxi(1, int((st_v as Dictionary).get("qty", 1)))
	return total


func deposit_materials(
	actor: String,
	item_id: String,
	qty: int,
	pockets: IslePocketsScript,
	home: Variant,
	_db: IsleContentDBScript,
	clock: IsleClockScript = null,
	allow_home_sources: bool = true
) -> Dictionary:
	## Player OR any valid playable resident supplies required materials to an already-approved preparing project.
	## Pulls from: 1) owned_building_materials (if allow_home_sources) -> 2) unprotected pockets -> 3) unprotected home storage (if allow_home_sources).
	if not is_valid_contributor_actor(actor):
		return {"ok": false, "reason": "unauthorized_actor"}
	if not is_preparing():
		return {"ok": false, "reason": "no_preparing_project"}
	if qty <= 0 or item_id.is_empty():
		return {"ok": false, "reason": "invalid_qty"}
	var payer := normalize_actor_cid(actor)

	var req_d: Dictionary = active_project.get("required_materials", {}) as Dictionary
	if not req_d.has(item_id):
		return {"ok": false, "reason": "material_not_required"}
	var req_q := int(req_d[item_id])
	var res_d: Dictionary = (active_project.get("reserve_materials", {}) as Dictionary).duplicate(true)
	var have_res := int(res_d.get(item_id, 0))
	var need := maxi(0, req_q - have_res)
	if need <= 0:
		return {"ok": false, "reason": "material_already_complete"}

	var want := mini(qty, need)
	var pulled := 0
	var from_owned := 0
	var from_pockets := 0
	var from_storage := 0

	# 1. Dedicated house-owned building materials stash first (only when resident/player draws from home sources)
	if allow_home_sources:
		var avail_owned := int(owned_building_materials.get(item_id, 0))
		if avail_owned > 0 and pulled < want:
			var take_o := mini(want - pulled, avail_owned)
			if take_o >= avail_owned:
				owned_building_materials.erase(item_id)
			else:
				owned_building_materials[item_id] = avail_owned - take_o
			pulled += take_o
			from_owned += take_o

	# 2. Unprotected pockets (never take equipped tool or locked/gift/keepsake stacks!)
	if pockets != null and pulled < want:
		for i in range(pockets.slots.size()):
			if pulled >= want:
				break
			if i == pockets.equipped_slot:
				continue
			var sd := pockets.slots[i] as Dictionary
			if not is_consumable_material_entry(sd, item_id):
				continue
			var sq := maxi(1, int(sd.get("qty", 1)))
			var take_p := mini(want - pulled, sq)
			pockets.remove_slot(i, take_p)
			pulled += take_p
			from_pockets += take_p

	# 3. Unprotected personal/shared home storage (only when resident/player draws from home sources)
	if allow_home_sources and home != null and pulled < want:
		var home_list: Array = (home as Array) if (home is Array) else [home]
		for h_el in home_list:
			if h_el == null or pulled >= want:
				continue
			if not (h_el.get("storage_items") is Array):
				continue
			var st_items: Array = h_el.get("storage_items") as Array
			var si := 0
			var pulled_this_home := 0
			while si < st_items.size() and pulled < want:
				var st := st_items[si] as Dictionary
				if not is_consumable_material_entry(st, item_id):
					si += 1
					continue
				var sq := maxi(1, int(st.get("qty", 1)))
				var take_s := mini(want - pulled, sq)
				if take_s >= sq:
					st_items.remove_at(si)
				else:
					st["qty"] = sq - take_s
					st_items[si] = st
					si += 1
				pulled += take_s
				from_storage += take_s
				pulled_this_home += take_s
			if pulled_this_home > 0:
				h_el.set("storage_items", st_items)

	if pulled <= 0:
		return {"ok": false, "reason": "insufficient_unprotected_materials"}

	res_d[item_id] = have_res + pulled
	active_project["reserve_materials"] = res_d
	_record_contribution(payer, "material", item_id, pulled, 0, clock)
	return {
		"ok": true,
		"payer_cid": payer,
		"item_id": item_id,
		"deposited": pulled,
		"from_owned": from_owned,
		"from_pockets": from_pockets,
		"from_storage": from_storage,
		"reserved": int(res_d[item_id]),
		"required": req_q,
	}


func get_pending_procurement_qty(item_id: String) -> int:
	if not has_active_project():
		return 0
	var total := 0
	for ov in (active_project.get("procurement_orders", []) as Array):
		var o := ov as Dictionary
		if String(o.get("item_id", "")) == item_id:
			total += maxi(0, int(o.get("qty_ordered", 0)) - int(o.get("qty_delivered", 0)) - int(o.get("refunded_qty", 0)))
	return total


func commission_procurement(
	actor: String,
	item_id: String,
	qty: int,
	wallet: IsleWalletScript,
	clock: IsleClockScript,
	payer_cid_override: String = ""
) -> Dictionary:
	## Commissions bulk material procurement arriving via morning boat batches, recording authoritative `payer_cid`.
	## Legacy 5-arg calls enforce `actor == "player"`; authorized multi-resident co-funding passes `payer_cid_override`.
	var clean_override := payer_cid_override.strip_edges().to_lower()
	if actor != "player":
		if clean_override.is_empty() or clean_override != normalize_actor_cid(actor):
			return {"ok": false, "reason": "player_only"}
	var payer := normalize_actor_cid(clean_override if not clean_override.is_empty() else actor)
	if payer.is_empty():
		return {"ok": false, "reason": "unauthorized_actor"}
	if not is_preparing():
		return {"ok": false, "reason": "no_preparing_project"}
	if wallet == null or qty <= 0:
		return {"ok": false, "reason": "invalid_qty"}
	if not BlueprintScript.MATERIAL_UNIT_PRICE_G.has(item_id):
		return {"ok": false, "reason": "invalid_building_material"}

	var req_d: Dictionary = active_project.get("required_materials", {}) as Dictionary
	if not req_d.has(item_id):
		return {"ok": false, "reason": "material_not_required"}
	var req_q := int(req_d[item_id])
	var have_res := int((active_project.get("reserve_materials", {}) as Dictionary).get(item_id, 0))
	var pending_q := get_pending_procurement_qty(item_id)
	var max_order := maxi(0, req_q - have_res - pending_q)
	if max_order <= 0:
		return {"ok": false, "reason": "no_material_shortfall"}
	var ord_q := mini(qty, max_order)
	var unit_p := int(BlueprintScript.MATERIAL_UNIT_PRICE_G[item_id])
	var total_cost := ord_q * unit_p
	if not wallet.spend_any(total_cost):
		return {"ok": false, "reason": "insufficient_bells", "cost": total_cost}

	_ensure_project_ledgers()
	var cur_day := clock.high_water_day_key if clock != null else 0
	var orders: Array = (active_project.get("procurement_orders", []) as Array).duplicate(true)
	var oid := _next_id("proc")
	var rec := {
		"order_id": oid,
		"item_id": item_id,
		"qty_ordered": ord_q,
		"qty_delivered": 0,
		"refunded_qty": 0,
		"unit_price": unit_p,
		"payer_cid": payer,
		"placed_day": cur_day,
		"next_due_day": cur_day + 1,
	}
	orders.append(rec)
	active_project["procurement_orders"] = orders
	return {"ok": true, "order": rec.duplicate(true), "cost": total_cost, "payer_cid": payer}


func settle_boat_deliveries(day_key: int, cabin: Variant = null, cabin_used_by_day: Dictionary = {}) -> Dictionary:
	## Idempotent 05:00 morning boat settlement for bulk renovation materials.
	## Strictly shares the 24-slot daily boat with IsleCabin (0 delivered when cabin fills all 24 slots!)
	## and catches up across multi-day offline absences monotonically (NEVER double-delivers on rollback/reload!).
	if day_key <= last_boat_settled_day:
		return {"settled": false, "delivered_total": 0, "by_item": {}}
	var prev_settled := last_boat_settled_day
	last_boat_settled_day = day_key
	if not is_preparing():
		return {"settled": true, "delivered_total": 0, "by_item": {}}

	var orders: Array = (active_project.get("procurement_orders", []) as Array).duplicate(true)
	if orders.is_empty():
		return {"settled": true, "delivered_total": 0, "by_item": {}}

	# Build per-day cabin boat usage map (uses caller's pre-deliver snapshot when provided,
	# else inspects cabin's pending inbound/orders directly for standalone unit calls).
	var used_map: Dictionary = {}
	for dk_k in cabin_used_by_day.keys():
		used_map[int(dk_k)] = int(cabin_used_by_day[dk_k])
	if used_map.is_empty() and cabin != null:
		var inb_v: Variant = cabin.get("inbound")
		var qty_v: Variant = cabin.get("quantities")
		if inb_v is Dictionary and qty_v is Dictionary:
			var inb_d := inb_v as Dictionary
			var qty_d := qty_v as Dictionary
			for cid_k in inb_d.keys():
				var dd := int(inb_d[cid_k])
				used_map[dd] = int(used_map.get(dd, 0)) + maxi(1, int(qty_d.get(cid_k, 1)))
		var ord_v: Variant = cabin.get("orders")
		if ord_v is Array:
			for co in (ord_v as Array):
				if co is Dictionary:
					var dd2 := int((co as Dictionary).get("due", 0))
					used_map[dd2] = int(used_map.get(dd2, 0)) + 1

	var boat_cap := 24
	if cabin != null and cabin.get("BOAT_CAPACITY") != null:
		boat_cap = maxi(1, int(cabin.get("BOAT_CAPACITY")))

	# Determine earliest morning boat day to process across multi-day offline gaps!
	var earliest_due := day_key
	for ov in orders:
		var o0 := ov as Dictionary
		var rem0 := maxi(0, int(o0.get("qty_ordered", 0)) - int(o0.get("qty_delivered", 0)) - int(o0.get("refunded_qty", 0)))
		if rem0 > 0:
			earliest_due = mini(earliest_due, int(o0.get("next_due_day", day_key)))
	var start_day := (prev_settled + 1) if prev_settled >= 0 else earliest_due
	start_day = maxi(start_day, earliest_due)
	if day_key - start_day > 120:
		start_day = day_key - 120

	var req_d: Dictionary = active_project.get("required_materials", {}) as Dictionary
	var res_d: Dictionary = (active_project.get("reserve_materials", {}) as Dictionary).duplicate(true)
	var delivered_total := 0
	var by_item: Dictionary = {}
	var delivered_by_day: Dictionary = {}

	for d in range(start_day, day_key + 1):
		var cabin_used := maxi(0, int(used_map.get(d, 0)))
		var free_slots := maxi(0, boat_cap - cabin_used)
		var boat_budget := mini(free_slots, BlueprintScript.PROCUREMENT_BOAT_MAX_PER_DAY)
		if boat_budget <= 0:
			continue
		var day_delivered := 0
		for i in range(orders.size()):
			if boat_budget <= 0:
				break
			var o := (orders[i] as Dictionary).duplicate(true)
			var due_d := int(o.get("next_due_day", 0))
			var rem_q := maxi(0, int(o.get("qty_ordered", 0)) - int(o.get("qty_delivered", 0)) - int(o.get("refunded_qty", 0)))
			if rem_q <= 0 or due_d > d:
				continue
			var take := mini(rem_q, boat_budget)
			if take <= 0:
				continue
			var iid := String(o.get("item_id", ""))
			o["qty_delivered"] = int(o.get("qty_delivered", 0)) + take
			if int(o["qty_delivered"]) + int(o.get("refunded_qty", 0)) < int(o.get("qty_ordered", 0)):
				o["next_due_day"] = d + 1
			orders[i] = o
			boat_budget -= take
			day_delivered += take
			delivered_total += take
			by_item[iid] = int(by_item.get(iid, 0)) + take

			# Route into project reserve up to requirement; any surplus lands in dedicated hero-owned stash
			var req_q := int(req_d.get(iid, 0))
			var cur_r := int(res_d.get(iid, 0))
			var to_proj := mini(take, maxi(0, req_q - cur_r))
			var to_owned := take - to_proj
			if to_proj > 0:
				res_d[iid] = cur_r + to_proj
			if to_owned > 0:
				owned_building_materials[iid] = int(owned_building_materials.get(iid, 0)) + to_owned
		if day_delivered > 0:
			delivered_by_day[d] = int(delivered_by_day.get(d, 0)) + day_delivered
			used_map[d] = cabin_used + day_delivered

	active_project["procurement_orders"] = orders
	active_project["reserve_materials"] = res_d
	return {"settled": true, "delivered_total": delivered_total, "by_item": by_item, "delivered_by_day": delivered_by_day}


func revise_active_project(
	actor: String,
	new_bp_raw: Dictionary,
	home: Variant,
	wallet_or_resolver: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	preferred_origin: Vector2i = Vector2i(-999, -999),
	homes_store: Variant = null
) -> Dictionary:
	## PLAYER ONLY (preparing stage): Revises blueprint & quote, refunds excess reserve G (proportionally
	## via deterministic largest-remainder over refundable_bells_by_cid) and trims/refunds ONLY undelivered
	## procurement units to each order's original payer_cid. Already-delivered materials stay owned!
	## Phase 1 prechecks EVERY payee's wallet+ABD capacity BEFORE mutating ANY state (all-or-nothing!).
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	if not has_active_project():
		return {"ok": false, "reason": "no_active_project"}
	if not is_preparing():
		return {"ok": false, "reason": "project_locked_under_construction"}
	if wallet_or_resolver == null:
		return {"ok": false, "reason": "missing_dep"}

	var quote := quote_blueprint(new_bp_raw, home, tile_map, onboarding, db, preferred_origin, homes_store)
	if String(quote.get("change_kind", "none")) != "structural":
		return {"ok": false, "reason": "not_structural_change", "quote": quote}
	if not bool(quote.get("ok", false)):
		return {"ok": false, "reason": "blueprint_invalid", "quote": quote}

	_ensure_project_ledgers()
	var new_fee := int(quote["fee_bells"])
	var new_req := (quote["materials"] as Dictionary).duplicate(true)

	# Pre-calculate exact per-cid refunds BEFORE mutating ANY state so wallet/ABD cap never destroys G!
	var cur_res_b := int(active_project.get("reserve_bells", 0))
	var excess_b := maxi(0, cur_res_b - new_fee)
	var rb_map: Dictionary = (active_project.get("refundable_bells_by_cid", {}) as Dictionary).duplicate(true)
	var excess_alloc := _allocate_excess_proportionally(rb_map, excess_b) if excess_b > 0 else {}

	var res_m_sim: Dictionary = (active_project.get("reserve_materials", {}) as Dictionary).duplicate(true)
	for mid_k in res_m_sim.keys():
		var mid := String(mid_k)
		var need_q := int(new_req.get(mid, 0))
		if int(res_m_sim[mid]) > need_q:
			res_m_sim[mid] = need_q

	var orders_sim: Array = (active_project.get("procurement_orders", []) as Array).duplicate(true)
	var kept_pending_by_item: Dictionary = {}
	var trim_refund_total := 0
	var refunds_by_cid: Dictionary = {}
	for cid_e in excess_alloc.keys():
		var amt_e := int(excess_alloc[cid_e])
		if amt_e > 0:
			refunds_by_cid[String(cid_e)] = amt_e
	var trim_plan: Array[Dictionary] = []
	for i in range(orders_sim.size()):
		var o := (orders_sim[i] as Dictionary).duplicate(true)
		var mid := String(o.get("item_id", ""))
		var undeliv := maxi(0, int(o.get("qty_ordered", 0)) - int(o.get("qty_delivered", 0)) - int(o.get("refunded_qty", 0)))
		if undeliv <= 0:
			continue
		var need_rem := maxi(0, int(new_req.get(mid, 0)) - int(res_m_sim.get(mid, 0)) - int(kept_pending_by_item.get(mid, 0)))
		var keep_q := mini(undeliv, need_rem)
		var trim_q := undeliv - keep_q
		kept_pending_by_item[mid] = int(kept_pending_by_item.get(mid, 0)) + keep_q
		if trim_q > 0:
			var ref_amt := trim_q * int(o.get("unit_price", 0))
			trim_refund_total += ref_amt
			var pcid := normalize_actor_cid(String(o.get("payer_cid", "clover")))
			if pcid.is_empty():
				pcid = "clover"
			refunds_by_cid[pcid] = int(refunds_by_cid.get(pcid, 0)) + ref_amt
			trim_plan.append({"idx": i, "trim_q": trim_q})

	var total_refund := excess_b + trim_refund_total
	# Phase 1: All-payee precheck BEFORE ANY mutation!
	var sorted_cids: Array = refunds_by_cid.keys()
	sorted_cids.sort()
	var resolved_wallets: Dictionary = {}
	for cid_v in sorted_cids:
		var pcid := String(cid_v)
		var amt := int(refunds_by_cid[pcid])
		if amt <= 0:
			continue
		var w := _resolve_wallet_for_cid(wallet_or_resolver, pcid)
		if w == null:
			return {"ok": false, "reason": "missing_contributor_wallet", "blocked_cid": pcid, "refund_needed": amt}
		if not w.can_credit_bells(amt):
			return {"ok": false, "reason": "wallet_and_abd_full", "blocked_cid": pcid, "refund_needed": amt}
		resolved_wallets[pcid] = w

	# Phase 2: Atomic credit ALL payees!
	for cid_v in sorted_cids:
		var pcid := String(cid_v)
		var amt := int(refunds_by_cid[pcid])
		if amt <= 0:
			continue
		var w := resolved_wallets[pcid] as IsleWalletScript
		w.credit_bells(amt, false)

	# Commit reserve_bells, refundable_bells_by_cid, returned materials, and trimmed procurement orders!
	if excess_b > 0:
		active_project["reserve_bells"] = new_fee
		for cid_e in excess_alloc.keys():
			var ck := String(cid_e)
			var rem_b := maxi(0, int(rb_map.get(ck, 0)) - int(excess_alloc[ck]))
			if rem_b <= 0:
				rb_map.erase(ck)
			else:
				rb_map[ck] = rem_b
		active_project["refundable_bells_by_cid"] = rb_map

	var returned_materials: Dictionary = {}
	var res_m: Dictionary = (active_project.get("reserve_materials", {}) as Dictionary).duplicate(true)
	for mid_k in res_m.keys():
		var mid := String(mid_k)
		var have_q := int(res_m[mid])
		var need_q := int(new_req.get(mid, 0))
		if have_q > need_q:
			var excess_m := have_q - need_q
			if need_q <= 0:
				res_m.erase(mid)
			else:
				res_m[mid] = need_q
			owned_building_materials[mid] = int(owned_building_materials.get(mid, 0)) + excess_m
			returned_materials[mid] = int(returned_materials.get(mid, 0)) + excess_m
	active_project["reserve_materials"] = res_m

	for tp in trim_plan:
		var oi := int(tp["idx"])
		var o := (orders_sim[oi] as Dictionary).duplicate(true)
		o["refunded_qty"] = int(o.get("refunded_qty", 0)) + int(tp["trim_q"])
		orders_sim[oi] = o
	active_project["procurement_orders"] = orders_sim

	active_project["blueprint"] = (quote["normalized_blueprint"] as Dictionary).duplicate(true)
	active_project["target_origin"] = (quote["target_origin"] as Array).duplicate(true)
	active_project["base_revision"] = blueprint_rev
	active_project["quote_hash"] = String(quote["quote_hash"])
	active_project["fee_bells"] = new_fee
	active_project["min_loan_down_payment"] = int(quote["min_loan_down_payment"])
	active_project["required_materials"] = new_req
	active_project["duration_sec"] = int(quote["duration_sec"])

	return {
		"ok": true,
		"project": active_project.duplicate(true),
		"quote": quote,
		"refunded_bells": total_refund,
		"refunds_by_cid": refunds_by_cid,
		"returned_materials": returned_materials,
	}


func cancel_active_project(actor: String, wallet_or_resolver: Variant) -> Dictionary:
	## PLAYER ONLY (preparing stage): Cancels project, refunds exact refundable_bells_by_cid + ONLY
	## undelivered procurement G back to each original payer_cid (even after moving or >40 deposits!).
	## Phase 1 prechecks ALL payees BEFORE ANY mutation (all-or-nothing, zero lost G!).
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	if not has_active_project():
		return {"ok": false, "reason": "no_active_project"}
	if not is_preparing():
		return {"ok": false, "reason": "project_locked_under_construction"}
	if wallet_or_resolver == null:
		return {"ok": false, "reason": "missing_dep"}

	_ensure_project_ledgers()
	var refund_reserve := maxi(0, int(active_project.get("reserve_bells", 0)))
	var refund_unshipped := 0
	var refunds_by_cid: Dictionary = {}
	var rb_map: Dictionary = active_project.get("refundable_bells_by_cid", {}) as Dictionary
	for cid_k in rb_map.keys():
		var amt_r := maxi(0, int(rb_map[cid_k]))
		if amt_r > 0:
			var pcid_r := normalize_actor_cid(String(cid_k))
			if pcid_r.is_empty():
				pcid_r = "clover"
			refunds_by_cid[pcid_r] = int(refunds_by_cid.get(pcid_r, 0)) + amt_r
	for ov in (active_project.get("procurement_orders", []) as Array):
		var o := ov as Dictionary
		var undeliv := maxi(0, int(o.get("qty_ordered", 0)) - int(o.get("qty_delivered", 0)) - int(o.get("refunded_qty", 0)))
		if undeliv > 0:
			var u_amt := undeliv * int(o.get("unit_price", 0))
			refund_unshipped += u_amt
			var pcid_o := normalize_actor_cid(String(o.get("payer_cid", "clover")))
			if pcid_o.is_empty():
				pcid_o = "clover"
			refunds_by_cid[pcid_o] = int(refunds_by_cid.get(pcid_o, 0)) + u_amt

	var total_refund := refund_reserve + refund_unshipped
	# Phase 1: All-payee precheck BEFORE ANY mutation!
	var sorted_cids: Array = refunds_by_cid.keys()
	sorted_cids.sort()
	var resolved_wallets: Dictionary = {}
	for cid_v in sorted_cids:
		var pcid := String(cid_v)
		var amt := int(refunds_by_cid[pcid])
		if amt <= 0:
			continue
		var w := _resolve_wallet_for_cid(wallet_or_resolver, pcid)
		if w == null:
			return {"ok": false, "reason": "missing_contributor_wallet", "blocked_cid": pcid, "refund_needed": amt}
		if not w.can_credit_bells(amt):
			return {"ok": false, "reason": "wallet_and_abd_full", "blocked_cid": pcid, "refund_needed": amt}
		resolved_wallets[pcid] = w

	# Phase 2: Atomic credit ALL payees!
	for cid_v in sorted_cids:
		var pcid := String(cid_v)
		var amt := int(refunds_by_cid[pcid])
		if amt <= 0:
			continue
		var w := resolved_wallets[pcid] as IsleWalletScript
		w.credit_bells(amt, false)

	var returned_mats: Dictionary = {}
	var res_m: Dictionary = active_project.get("reserve_materials", {}) as Dictionary
	for mid_k in res_m.keys():
		var mid := String(mid_k)
		var q := maxi(0, int(res_m[mid]))
		if q > 0:
			owned_building_materials[mid] = int(owned_building_materials.get(mid, 0)) + q
			returned_mats[mid] = q

	var cancelled_id := String(active_project.get("id", ""))
	var linked_draft_id := String(active_project.get("draft_id", ""))
	if not linked_draft_id.is_empty():
		var didx := _find_draft_idx(linked_draft_id)
		if didx >= 0 and String(drafts[didx].get("status", "")) == "approved":
			var d_rev := drafts[didx]
			d_rev["status"] = "draft"
			drafts[didx] = d_rev
	active_project = {}
	return {
		"ok": true,
		"cancelled_id": cancelled_id,
		"refunded_reserve_bells": refund_reserve,
		"refunded_unshipped_bells": refund_unshipped,
		"refunded_total_bells": total_refund,
		"refunds_by_cid": refunds_by_cid,
		"returned_materials": returned_mats,
	}


# =============================================================================
# 4. Start Construction (Reconfirmation Guard + Optional >=30% No-Interest Loan)
# =============================================================================
func start_construction(
	actor: String,
	expected_quote_hash: String,
	use_loan: bool,
	home: Variant,
	wallet_or_resolver: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	clock: IsleClockScript,
	payer_or_homes: Variant = "clover",
	homes_store: Variant = null
) -> Dictionary:
	if actor != "player":
		return {"ok": false, "reason": "player_only"}
	if not is_preparing():
		return {"ok": false, "reason": "no_preparing_project"}
	if home == null or wallet_or_resolver == null or clock == null:
		return {"ok": false, "reason": "missing_dep"}
	if clock.is_clock_rolled_back():
		return {"ok": false, "reason": "clock_rolled_back"}

	var payer_cid := "clover"
	if payer_or_homes is String:
		payer_cid = String(payer_or_homes)
	elif payer_or_homes != null and homes_store == null:
		homes_store = payer_or_homes
	var eff_payer := normalize_actor_cid(payer_cid)
	if eff_payer.is_empty():
		eff_payer = "clover"
	_ensure_project_ledgers()

	var pref_arr: Array = active_project.get("target_origin", []) as Array if active_project.get("target_origin") is Array else []
	var pref_v := Vector2i(int(pref_arr[0]), int(pref_arr[1])) if pref_arr.size() >= 2 else Vector2i(-999, -999)
	var live_quote := quote_blueprint(active_project.get("blueprint", {}) as Dictionary, home, tile_map, onboarding, db, pref_v, homes_store)
	if String(live_quote.get("change_kind", "none")) != "structural" or not bool(live_quote.get("ok", false)):
		return {"ok": false, "reason": "site_or_blueprint_invalid", "quote": live_quote}

	var live_hash := String(live_quote["quote_hash"])
	var stored_hash := String(active_project.get("quote_hash", ""))
	var hash_ok := (expected_quote_hash == live_hash) if not expected_quote_hash.is_empty() else (live_hash == stored_hash)
	if not hash_ok:
		return {"ok": false, "reason": "reconfirmation_required", "latest_quote": live_quote}

	# Verify ALL required materials are already reserved (undelivered procurement does NOT count!)
	var req_m: Dictionary = live_quote["materials"] as Dictionary
	var res_m: Dictionary = (active_project.get("reserve_materials", {}) as Dictionary).duplicate(true)
	var missing: Dictionary = {}
	for mid_k in req_m.keys():
		var mid := String(mid_k)
		var need_q := int(req_m[mid])
		var have_q := int(res_m.get(mid, 0))
		if have_q < need_q:
			missing[mid] = need_q - have_q
	if not missing.is_empty():
		return {"ok": false, "reason": "materials_incomplete", "missing_materials": missing}

	# Pre-calculate ALL per-cid refunds & eff_payer shortfall BEFORE mutating ANY state!
	var fee := int(live_quote["fee_bells"])
	var have_res_b := int(active_project.get("reserve_bells", 0))
	var loan_amt := 0
	var refund_excess_b := maxi(0, have_res_b - fee)
	var wallet_need_spend := 0
	var rb_map: Dictionary = (active_project.get("refundable_bells_by_cid", {}) as Dictionary).duplicate(true)
	var excess_alloc := _allocate_excess_proportionally(rb_map, refund_excess_b) if refund_excess_b > 0 else {}

	var orders: Array = (active_project.get("procurement_orders", []) as Array).duplicate(true)
	var refunds_by_cid: Dictionary = {}
	for cid_e in excess_alloc.keys():
		var amt_e := int(excess_alloc[cid_e])
		if amt_e > 0:
			refunds_by_cid[String(cid_e)] = amt_e
	for ov in orders:
		var o := ov as Dictionary
		var undeliv := maxi(0, int(o.get("qty_ordered", 0)) - int(o.get("qty_delivered", 0)) - int(o.get("refunded_qty", 0)))
		if undeliv > 0:
			var u_amt := undeliv * int(o.get("unit_price", 0))
			var pcid_o := normalize_actor_cid(String(o.get("payer_cid", "clover")))
			if pcid_o.is_empty():
				pcid_o = "clover"
			refunds_by_cid[pcid_o] = int(refunds_by_cid.get(pcid_o, 0)) + u_amt

	if use_loan:
		var cur_loan := int(home.get("loan_balance"))
		if cur_loan > 0:
			return {"ok": false, "reason": "existing_loan_unpaid", "loan_balance": cur_loan}
		var min_down := int(live_quote["min_loan_down_payment"])
		var down_paid := mini(have_res_b, fee)
		if down_paid < min_down:
			wallet_need_spend = min_down - down_paid
			down_paid = min_down
		loan_amt = maxi(0, fee - down_paid)
	else:
		if have_res_b < fee:
			wallet_need_spend = fee - have_res_b

	# Phase 1: All-payee + eff_payer precheck BEFORE ANY mutation!
	var payer_refund := int(refunds_by_cid.get(eff_payer, 0))
	var net_payer_delta := payer_refund - wallet_need_spend
	var payer_wallet: IsleWalletScript = null
	if net_payer_delta != 0:
		payer_wallet = _resolve_wallet_for_cid(wallet_or_resolver, eff_payer)
		if payer_wallet == null:
			return {"ok": false, "reason": "missing_contributor_wallet", "blocked_cid": eff_payer}
		if net_payer_delta < 0:
			var need_sp := -net_payer_delta
			if (payer_wallet.pocket_bells + payer_wallet.abd_bells) < need_sp:
				if use_loan:
					return {"ok": false, "reason": "insufficient_down_payment", "min_down_payment": int(live_quote["min_loan_down_payment"]), "shortfall": need_sp}
				return {"ok": false, "reason": "insufficient_bells", "shortfall": need_sp}
		elif not payer_wallet.can_credit_bells(net_payer_delta):
			return {"ok": false, "reason": "wallet_and_abd_full", "blocked_cid": eff_payer, "refund_needed": net_payer_delta}

	var other_cids: Array = []
	for cid_k in refunds_by_cid.keys():
		var ck := String(cid_k)
		if ck != eff_payer and int(refunds_by_cid[ck]) > 0:
			other_cids.append(ck)
	other_cids.sort()
	var other_wallets: Dictionary = {}
	for cid_v in other_cids:
		var ocid := String(cid_v)
		var amt_o := int(refunds_by_cid[ocid])
		var ow := _resolve_wallet_for_cid(wallet_or_resolver, ocid)
		if ow == null:
			return {"ok": false, "reason": "missing_contributor_wallet", "blocked_cid": ocid, "refund_needed": amt_o}
		if not ow.can_credit_bells(amt_o):
			return {"ok": false, "reason": "wallet_and_abd_full", "blocked_cid": ocid, "refund_needed": amt_o}
		other_wallets[ocid] = ow

	# Phase 2: Atomic debits & credits!
	var wallet_spent := 0
	var net_refunded := 0
	if net_payer_delta < 0:
		var net_spend := -net_payer_delta
		if not payer_wallet.spend_any(net_spend):
			return {"ok": false, "reason": "insufficient_bells", "shortfall": net_spend}
		wallet_spent = net_spend
	elif net_payer_delta > 0:
		payer_wallet.credit_bells(net_payer_delta, false)
		net_refunded += net_payer_delta
	for cid_v in other_cids:
		var ocid := String(cid_v)
		var amt_o := int(refunds_by_cid[ocid])
		(other_wallets[ocid] as IsleWalletScript).credit_bells(amt_o, false)
		net_refunded += amt_o

	if use_loan and loan_amt > 0:
		home.set("loan_balance", int(home.get("loan_balance")) + loan_amt)

	# Mark undelivered procurement orders as refunded
	for i in range(orders.size()):
		var o := (orders[i] as Dictionary).duplicate(true)
		var undeliv := maxi(0, int(o.get("qty_ordered", 0)) - int(o.get("qty_delivered", 0)) - int(o.get("refunded_qty", 0)))
		if undeliv > 0:
			o["refunded_qty"] = int(o.get("refunded_qty", 0)) + undeliv
			orders[i] = o
	active_project["procurement_orders"] = orders

	# Return any excess reserved materials above live_quote requirement to owned_building_materials
	for mid_k in res_m.keys():
		var mid := String(mid_k)
		var excess_q := int(res_m[mid]) - int(req_m.get(mid, 0))
		if excess_q > 0:
			owned_building_materials[mid] = int(owned_building_materials.get(mid, 0)) + excess_q

	# Sync latest confirmed quote snapshot into the locked project
	var now_utc := clock.get_effective_utc_sec()
	var dur_s := int(live_quote["duration_sec"])
	active_project["quote_hash"] = live_hash
	active_project["base_revision"] = blueprint_rev
	active_project["fee_bells"] = fee
	active_project["min_loan_down_payment"] = int(live_quote["min_loan_down_payment"])
	active_project["required_materials"] = req_m.duplicate(true)
	active_project["duration_sec"] = dur_s
	active_project["target_origin"] = (live_quote["target_origin"] as Array).duplicate(true)
	active_project["status"] = "under_construction"
	active_project["reserve_bells"] = 0
	active_project["refundable_bells_by_cid"] = {}
	active_project["reserve_materials"] = {}
	active_project["use_loan"] = use_loan and loan_amt > 0
	active_project["loan_amount"] = loan_amt
	active_project["started_utc"] = now_utc
	active_project["finish_utc"] = now_utc + dur_s
	sync_tile_map_house_meta(tile_map, int(home.get("stage")), String(home.get("roof_color")), home)

	return {
		"ok": true,
		"project": active_project.duplicate(true),
		"loan_amount": loan_amt,
		"wallet_spent": wallet_spent,
		"refunded_bells": net_refunded,
		"refunds_by_cid": refunds_by_cid,
		"finish_utc": now_utc + dur_s,
		"duration_sec": dur_s,
	}


# =============================================================================
# 5. Idempotent Construction Delivery + Furniture Protection Escrow
# =============================================================================
func can_deliver_construction_now(
	home: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	clock: IsleClockScript,
	homes_store: Variant = null
) -> Dictionary:
	## Pure read-only precheck for construction delivery (zero mutations, zero save writes!).
	## Strictly verifies the EXACT approved target_origin and footprint; NEVER redirects to an unapproved site.
	if not is_under_construction() or home == null or clock == null:
		return {"can_deliver": false, "reason": "not_under_construction"}
	if clock.is_clock_rolled_back():
		return {"can_deliver": false, "reason": "clock_rolled_back"}
	var proj_id := String(active_project.get("id", ""))
	if settled_project_ids.has(proj_id):
		return {"can_deliver": false, "reason": "already_settled"}
	var now_utc := clock.get_effective_utc_sec()
	var finish_utc := int(active_project.get("finish_utc", 0))
	if now_utc < finish_utc:
		return {"can_deliver": false, "reason": "in_progress", "remaining_sec": finish_utc - now_utc}

	var tgt_bp := BlueprintScript.normalize_blueprint(active_project.get("blueprint", {}) as Dictionary)
	var tgt_origin_arr: Array = active_project.get("target_origin", []) as Array if active_project.get("target_origin") is Array else []
	var bounds := _house_placement_bounds(tile_map, onboarding, home)
	var cur_origin: Vector2i = bounds["origin"] as Vector2i
	var ox := int(tgt_origin_arr[0]) if tgt_origin_arr.size() >= 2 else cur_origin.x
	var oz := int(tgt_origin_arr[1]) if tgt_origin_arr.size() >= 2 else cur_origin.y
	var fw := int(tgt_bp["footprint_w"])
	var fh := int(tgt_bp["footprint_h"])

	if tile_map != null and ox >= 0:
		var chk_fin := BlueprintScript.check_outdoor_footprint_site(tile_map, ox, oz, cur_origin.x, cur_origin.y, int(bounds["w"]), int(bounds["h"]), fw, fh, true, tgt_bp, String(bounds.get("placement_id", "")), homes_store)
		if not bool(chk_fin["ok"]):
			return {
				"can_deliver": false,
				"reason": "delivery_site_blocked",
				"conflicts": chk_fin["conflicts"],
				"target_origin": [ox, oz],
				"footprint": [fw, fh],
			}
		return {
			"can_deliver": true,
			"reason": "ready",
			"target_origin": [ox, oz],
			"footprint": [fw, fh],
			"wild_clear_cells": chk_fin.get("wild_clear_cells", []),
		}
	return {"can_deliver": true, "reason": "ready", "target_origin": [ox, oz], "footprint": [fw, fh], "wild_clear_cells": []}


func check_and_deliver_construction(
	home: Variant,
	tile_map: IsleTileMapScript,
	onboarding: IsleOnboardingScript,
	db: IsleContentDBScript,
	clock: IsleClockScript,
	mailbox: Variant = null,
	island_eval: Variant = null,
	homes_store: Variant = null
) -> Dictionary:
	var pre := can_deliver_construction_now(home, tile_map, onboarding, clock, homes_store)
	if not bool(pre.get("can_deliver", false)):
		var r := String(pre.get("reason", "not_ready"))
		if r == "already_settled":
			active_project = {}
			sync_tile_map_house_meta(tile_map, int(home.get("stage")), String(home.get("roof_color")), home)
		return {
			"delivered": false,
			"reason": r,
			"remaining_sec": int(pre.get("remaining_sec", 0)),
			"conflicts": pre.get("conflicts", []),
		}

	if tile_map != null and tile_map.write_fence:
		return {"delivered": false, "reason": "map_write_fenced", "conflicts": []}

	var proj_id := String(active_project.get("id", ""))
	var tgt_bp := BlueprintScript.normalize_blueprint(active_project.get("blueprint", {}) as Dictionary)
	var tgt_origin_arr: Array = pre.get("target_origin", []) as Array
	var bounds := _house_placement_bounds(tile_map, onboarding, home)
	var cur_origin: Vector2i = bounds["origin"] as Vector2i
	var ox := int(tgt_origin_arr[0]) if tgt_origin_arr.size() >= 2 else cur_origin.x
	var oz := int(tgt_origin_arr[1]) if tgt_origin_arr.size() >= 2 else cur_origin.y
	var fw := int(tgt_bp["footprint_w"])
	var fh := int(tgt_bp["footprint_h"])
	var hid := _home_bound_id(home)
	var is_hero := (hid == "home_clover")
	var yard_key := "hero" if is_hero else hid

	const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
	# Legacy footprint expansion may shift one tile specifically to spare a
	# planted flower. Only an explicit choice turns that into a yard move.
	var same_size := fw == int(bounds.w) and fh == int(bounds.h)
	var yard_before := Yard.capture(tile_map, yard_key, active_project.get("move_yard", same_size)) if tile_map != null and cur_origin != Vector2i(ox, oz) else {}
	# Update tile_map player_house placement FIRST so if anything blocks placement, ZERO state changes!
	var new_roof := String((tgt_bp["exterior"] as Dictionary).get("roof_color", "terracotta"))
	var next_stage := int(home.get("stage"))
	if next_stage <= 0 and not bool(tgt_bp["is_tent"]):
		next_stage = 1
	var next_rev := blueprint_rev + 1

	if tile_map != null and ox >= 0:
		# Clear ONLY verified wild clearable foliage inside the approved footprint, backing up for atomic rollback!
		var cleared_wild: Array[Dictionary] = []
		for wc in (pre.get("wild_clear_cells", []) as Array):
			var wcell := wc as Vector2i
			for _guard in range(4):
				var wex := tile_map.get_any_placement_at(wcell.x, wcell.y)
				if wex.is_empty() or not IsleBuildingSitesScript.is_clearable_wild(wex):
					break
				var removed_w := tile_map.remove_placement(String(wex.get("id", "")))
				if not removed_w.is_empty():
					cleared_wild.append(removed_w)
		var old_pid := String(bounds["placement_id"])
		var old_backup: Dictionary = tile_map.placements.get(old_pid, {}).duplicate(true) if not old_pid.is_empty() else {}
		if not old_pid.is_empty():
			tile_map.remove_placement(old_pid)
		var pid_use := old_pid if not old_pid.is_empty() else ("player_house" if is_hero else ("player_" + hid))
		var new_pl := {
			"id": pid_use,
			"kind": "player_tent" if bool(tgt_bp["is_tent"]) else "player_house",
			"cx": ox,
			"cz": oz,
			"w": fw,
			"h": fh,
			"blocking": true,
			"house_stage": next_stage,
			"roof_color": new_roof,
			"blueprint_rev": next_rev,
			"blueprint": tgt_bp.duplicate(true),
			"under_construction": false,
		}
		if not is_hero or old_backup.has("home_id"):
			new_pl["home_id"] = hid
		var added_ok := tile_map.add_placement(new_pl)
		if not added_ok:
			# Strictly restore untouched old placement AND cleared wild foliage (NEVER lose flora or lie!)
			if not old_backup.is_empty():
				tile_map.add_placement(old_backup)
			for cw in cleared_wild:
				tile_map.add_placement(cw)
			return {"delivered": false, "reason": "delivery_site_blocked", "conflicts": [{"kind": "placement_blocked", "cell": [ox, oz], "label": "目标占地存在障碍"}]}

	var yard_result := Yard.finish(tile_map, home, yard_before)
	# Placement verified & written — commit settlement ID, blueprint, stage & rooms atomically!
	settled_project_ids.append(proj_id)
	while settled_project_ids.size() > MAX_SETTLED_HISTORY:
		settled_project_ids.remove_at(0)

	current_blueprint = tgt_bp
	blueprint_rev = next_rev
	invalidate_cache()
	home.set("roof_color", new_roof)
	home.set("stage", next_stage)
	var pend_st := int(home.get("pending_upgrade_stage"))
	if pend_st != -1 and next_stage >= pend_st:
		home.set("pending_upgrade_stage", -1)
	if is_hero and onboarding != null and next_stage >= 1:
		onboarding.relocation_paid = true
		onboarding.relocation_debt_miles = 0
		onboarding.relocation_debt_bells = 0
		if onboarding.phone_unlocked:
			onboarding.unlock_app("designer")
			if island_eval != null:
				island_eval.set("island_designer_unlocked", true)
	if is_hero and onboarding != null and ox >= 0:
		onboarding.player_tent_cell = Vector2i(ox, oz)

	# Reconcile rooms & evacuate displaced furniture into FREE temp_escrow_items (ZERO loss!)
	var escrowed_now := _reconcile_rooms_and_escrow(home, tgt_bp, db)
	if tile_map != null:
		var comm_ren := load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script
		if comm_ren != null:
			comm_ren.call("prune_invalid_indoor_pins_for_home", tile_map, hid, home, db)
	var proj_title := String(active_project.get("title", "住宅改建工程"))
	active_project = {}

	if mailbox != null and mailbox.has_method("deliver_letter"):
		var body := "「%s」已完工交付！室外与室内均已按蓝图更新。" % proj_title
		if escrowed_now > 0:
			body += "有 %d 件家具因户型调整已免费暂存至临时收纳箱，随时可取回。" % escrowed_now
		mailbox.call("deliver_letter", "岛屿建造处", "住宅改建已完工", body, clock.get_current_day_key(), {})

	return {
		"delivered": true,
		"home_id": hid,
		"project_id": proj_id,
		"title": proj_title,
		"blueprint_rev": blueprint_rev,
		"displaced_count": escrowed_now,
		"yard": yard_result,
		"origin": [ox, oz],
		"footprint": [fw, fh],
	}


func _reconcile_rooms_and_escrow(home: Variant, tgt_bp: Dictionary, db: IsleContentDBScript) -> int:
	var tgt_rooms := tgt_bp["rooms"] as Dictionary
	var old_rooms: Dictionary = (home.get("rooms") as Dictionary).duplicate(true)
	var new_rooms: Dictionary = {}
	var escrowed_count := 0

	# 1. Evacuate ALL items from removed rooms into free temp_escrow_items
	for old_rid_k in old_rooms.keys():
		var rid := String(old_rid_k)
		if not tgt_rooms.has(rid):
			var rd := old_rooms[rid] as Dictionary
			for it_v in (rd.get("items", []) as Array):
				if it_v is Dictionary:
					_pack_to_escrow(rd, it_v as Dictionary, rid, "room_removed")
					escrowed_count += 1

	# 2. Build / reconcile kept & newly added rooms
	for rid_k in tgt_rooms.keys():
		var rid := String(rid_k)
		var rbp := tgt_rooms[rid] as Dictionary
		var rd: Dictionary
		if old_rooms.has(rid):
			rd = (old_rooms[rid] as Dictionary).duplicate(true)
		else:
			rd = home.call("_default_room_dict", rid) as Dictionary
		rd["theme"] = String(rbp.get("theme", rd.get("theme", "oak_warm")))
		rd["floor_pattern"] = int(rbp.get("floor_pattern", rd.get("floor_pattern", -1)))

		var old_items: Array = rd.get("items", []) as Array
		if old_items.is_empty():
			rd["items"] = []
			new_rooms[rid] = rd
			continue

		var t_spec := IsleInteriorSpecsScript.room_spec_from_blueprint(tgt_bp, rid, rd)
		var t_mask := IsleInteriorSpecsScript.build_mask_info(t_spec)
		var kept_items: Array = []
		var ordered_items: Array = []
		for layer_pass in ["rug", "floor", "wall", "surface"]:
			for it_v in old_items:
				if it_v is Dictionary:
					var lid := String((it_v as Dictionary).get("id", ""))
					if IsleRoomLayoutScript.get_item_place_layer(lid, db) == layer_pass:
						ordered_items.append(it_v)

		for it_v in ordered_items:
			var it := (it_v as Dictionary).duplicate(true)
			var iid := String(it.get("id", ""))
			var uid := String(it.get("uid", ""))
			var x2 := int(it.get("x2", 0))
			var z2 := int(it.get("z2", 0))
			var rot := posmod(int(it.get("rot", 0)), 360)
			if IsleRoomLayoutScript.get_item_place_layer(iid, db) == "wall":
				var re := IsleRoomLayoutScript.reanchor_detached_wall_item(it, kept_items, t_mask, t_spec, db)
				if bool(re.get("ok", false)):
					it["x2"] = int(re["x2"])
					it["z2"] = int(re["z2"])
					kept_items.append(it)
				else:
					_pack_to_escrow(rd, it, rid, "wall_conflict")
					escrowed_count += 1
			else:
				var chk := IsleRoomLayoutScript.can_place(kept_items, t_mask, iid, x2, z2, rot, db, uid)
				if bool(chk.get("ok", false)):
					kept_items.append(it)
				else:
					_pack_to_escrow(rd, it, rid, String(chk.get("reason", "conflict")))
					escrowed_count += 1

		# Prune orphaned lamp/hearth switch entries for items that were moved to escrow
		var present_uids := {}
		for ki in kept_items:
			present_uids[String((ki as Dictionary).get("uid", ""))] = true
		for sw_k in ["lamp_states", "hearth_states"]:
			if rd.get(sw_k) is Dictionary:
				var swd := (rd[sw_k] as Dictionary).duplicate(true)
				for u in swd.keys():
					if not present_uids.has(String(u)):
						swd.erase(u)
				rd[sw_k] = swd
		rd["items"] = kept_items
		new_rooms[rid] = rd

	home.set("rooms", new_rooms)
	return escrowed_count


func _pack_to_escrow(room_d: Dictionary, item: Dictionary, from_room: String, reason: String) -> void:
	var meta: Dictionary = (item.get("meta", {}) as Dictionary).duplicate(true) if item.get("meta") is Dictionary else {}
	meta.erase("sale")
	meta.erase("stall")
	meta.erase("for_sale")
	meta.erase("sale_price")
	var uid := String(item.get("uid", ""))
	if room_d.get("lamp_states") is Dictionary and (room_d["lamp_states"] as Dictionary).has(uid):
		if not bool((room_d["lamp_states"] as Dictionary)[uid]):
			meta["lamp_on"] = false
	if room_d.get("hearth_states") is Dictionary and (room_d["hearth_states"] as Dictionary).has(uid):
		if not bool((room_d["hearth_states"] as Dictionary)[uid]):
			meta["hearth_lit"] = false
	temp_escrow_items.append({
		"id": String(item.get("id", "")),
		"qty": 1,
		"durability": int(item.get("durability", 0)),
		"variant": String(item.get("variant", "")),
		"meta": meta,
		"from_room": from_room,
		"reason": reason,
	})


func withdraw_escrow_item(idx: int, to_storage: bool, home: Variant, pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	if idx < 0 or idx >= temp_escrow_items.size():
		return {"ok": false, "reason": "invalid_index"}
	var entry := temp_escrow_items[idx]
	var iid := String(entry.get("id", ""))
	var qty := maxi(1, int(entry.get("qty", 1)))
	var dur := int(entry.get("durability", 0))
	var var_s := String(entry.get("variant", ""))
	var meta := (entry.get("meta", {}) as Dictionary).duplicate(true) if entry.get("meta") is Dictionary else {}
	meta.erase("sale")
	meta.erase("stall")
	meta.erase("for_sale")
	meta.erase("sale_price")

	var has_storage_cap := home != null and int(home.call("get_storage_capacity")) > 0
	var dest := ""
	if to_storage and has_storage_cap and bool(home.call("can_store_item", iid, qty, var_s, meta, db)):
		home.call("_append_or_merge_storage", iid, qty, dur, var_s, meta, db)
		dest = "storage"
	elif pockets != null and pockets.can_add(iid, qty, var_s, meta):
		pockets.add_item(iid, qty, dur if dur > 0 else -1, var_s, meta)
		dest = "pocket"
	elif not to_storage and has_storage_cap and bool(home.call("can_store_item", iid, qty, var_s, meta, db)):
		home.call("_append_or_merge_storage", iid, qty, dur, var_s, meta, db)
		dest = "storage"
	else:
		return {"ok": false, "reason": "storage_and_pocket_full"}

	temp_escrow_items.remove_at(idx)
	return {"ok": true, "item_id": iid, "qty": qty, "dest": dest, "remaining_escrow": temp_escrow_items.size()}


func sync_tile_map_house_meta(tile_map: IsleTileMapScript, home_stage: int, home_roof_color: String, home: Variant = null) -> void:
	if tile_map == null:
		return
	var eff_bp := get_effective_blueprint(home_stage, home_roof_color)
	var under_c := is_under_construction()
	var tgt_rect: Array = []
	if under_c:
		var t_orig: Array = active_project.get("target_origin", []) as Array if active_project.get("target_origin") is Array else []
		var t_bp := BlueprintScript.normalize_blueprint(active_project.get("blueprint", {}) as Dictionary)
		if t_orig.size() >= 2:
			tgt_rect = [int(t_orig[0]), int(t_orig[1]), int(t_bp["footprint_w"]), int(t_bp["footprint_h"])]
	var target_pk := ""
	if home != null and home.has_method("find_own_placement_key"):
		target_pk = String(home.call("find_own_placement_key", tile_map))
	else:
		for pk in tile_map.placements.keys():
			var p0 := tile_map.placements[pk] as Dictionary
			var k0 := String(p0.get("kind", ""))
			if k0 == "player_house" or k0 == "player_tent":
				var p0_hid := String(p0.get("home_id", "")).strip_edges()
				if p0_hid.is_empty() or p0_hid == "home_clover":
					target_pk = String(pk)
					break
	if target_pk.is_empty() or not tile_map.placements.has(target_pk):
		return
	var p := (tile_map.placements[target_pk] as Dictionary).duplicate(true)
	p["roof_color"] = home_roof_color
	p["blueprint_rev"] = blueprint_rev
	p["blueprint"] = eff_bp.duplicate(true)
	p["under_construction"] = under_c
	if not tgt_rect.is_empty():
		p["construction_target_rect"] = tgt_rect
	else:
		p.erase("construction_target_rect")
	tile_map.placements[target_pk] = p
	tile_map.placement_revision += 1


func _record_contribution(actor: String, kind: String, item_id: String, qty: int, amount: int, clock: IsleClockScript) -> void:
	var arr: Array = (active_project.get("contributions", []) as Array).duplicate(true)
	arr.append({
		"actor": actor,
		"kind": kind,
		"item_id": item_id,
		"qty": qty,
		"amount": amount,
		"utc": clock.get_effective_utc_sec() if clock != null else 0,
	})
	while arr.size() > 40:
		arr.remove_at(0)
	active_project["contributions"] = arr


func build_observation_summary(home: Variant, clock: IsleClockScript, include_private: bool = true) -> Dictionary:
	var h_stage := int(home.get("stage")) if home != null else 0
	var h_roof := String(home.get("roof_color")) if home != null else "terracotta"
	var eff_bp := get_effective_blueprint(h_stage, h_roof)
	var d_list: Array[Dictionary] = []
	for d in drafts:
		d_list.append({
			"id": String(d.get("id", "")),
			"author": String(d.get("author", "player")),
			"title": String(d.get("title", "")),
			"note": String(d.get("note", "")),
			"status": String(d.get("status", "draft")),
			"review_comment": String(d.get("review_comment", "")),
			"critique_pins": _sanitize_critique_pins(d.get("critique_pins", [])),
			"quote": d.get("quote", {}),
		})
	var rd_list: Array[Dictionary] = []
	for rd in room_drafts:
		rd_list.append({
			"id": String(rd.get("id", "")),
			"room_id": String(rd.get("room_id", "main")),
			"author": String(rd.get("author", "player")),
			"title": String(rd.get("title", "")),
			"note": String(rd.get("note", "")),
			"status": String(rd.get("status", "draft")),
			"ops_count": (rd.get("ops", []) as Array).size() if rd.get("ops") is Array else 0,
		})
	var proj_sum: Dictionary = {}
	if has_active_project():
		var req_m: Dictionary = active_project.get("required_materials", {}) as Dictionary
		var res_m: Dictionary = active_project.get("reserve_materials", {}) as Dictionary
		var missing_m: Dictionary = {}
		for mk in req_m.keys():
			var need := maxi(0, int(req_m[mk]) - int(res_m.get(mk, 0)))
			if need > 0:
				missing_m[String(mk)] = need
		proj_sum = {
			"id": String(active_project.get("id", "")),
			"title": String(active_project.get("title", "")),
			"status": String(active_project.get("status", "")),
			"author": String(active_project.get("author", "player")),
			"required_materials": req_m.duplicate(true),
			"missing_materials": missing_m,
			"quote_hash": String(active_project.get("quote_hash", "")),
			"duration_sec": int(active_project.get("duration_sec", 0)),
			"remaining_sec": get_remaining_construction_sec(clock),
		}
		if include_private:
			proj_sum["fee_bells"] = int(active_project.get("fee_bells", 0))
			proj_sum["reserve_bells"] = int(active_project.get("reserve_bells", 0))
			proj_sum["remaining_bells"] = maxi(0, int(active_project.get("fee_bells", 0)) - int(active_project.get("reserve_bells", 0)))
			proj_sum["min_loan_down_payment"] = int(active_project.get("min_loan_down_payment", 0))
			proj_sum["refundable_bells_by_cid"] = (active_project.get("refundable_bells_by_cid", {}) as Dictionary).duplicate(true) if active_project.get("refundable_bells_by_cid") is Dictionary else {}
			proj_sum["reserve_materials"] = res_m.duplicate(true)
			proj_sum["procurement_orders"] = (active_project.get("procurement_orders", []) as Array).duplicate(true)
	var out := {
		"blueprint_rev": blueprint_rev,
		"current_blueprint": eff_bp,
		"drafts": d_list,
		"active_project": proj_sum,
	}
	if include_private:
		var cur_cap := int(home.call("get_storage_capacity")) if home != null else 0
		out["room_drafts"] = rd_list
		out["owned_building_materials"] = owned_building_materials.duplicate(true)
		out["temp_escrow_count"] = temp_escrow_items.size()
		out["loan_balance"] = int(home.get("loan_balance")) if home != null else 0
		out["storage_capacity"] = cur_cap
		out["storage_used"] = int(home.call("get_storage_used_count")) if home != null else 0
		out["next_storage_tier"] = BlueprintScript.get_next_storage_tier(cur_cap)
	return out


# =============================================================================
# 6. Serialization & Strict State Invariant Validation
# =============================================================================
func to_dict() -> Dictionary:
	var out := {
		"blueprint_rev": blueprint_rev,
		"current_blueprint": current_blueprint.duplicate(true),
		"drafts": drafts.duplicate(true),
		"active_project": active_project.duplicate(true),
		"owned_building_materials": owned_building_materials.duplicate(true),
		"temp_escrow_items": temp_escrow_items.duplicate(true),
		"settled_project_ids": settled_project_ids.duplicate(true),
		"last_boat_settled_day": last_boat_settled_day,
		"seq": _seq,
	}
	if not room_drafts.is_empty():
		out["room_drafts"] = room_drafts.duplicate(true)
	return out


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var v: Variant = d[key]
	if v is int:
		return int(v)
	if v is float:
		var fv := float(v)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append(err_tag)
			return default_val
		return int(fv)
	_import_errors.append(err_tag)
	return default_val


func from_dict(d: Dictionary, fallback_stage: int, fallback_roof: String) -> void:
	reset_fresh(fallback_stage, fallback_roof)
	if d.is_empty():
		return
	var raw_rev := _read_strict_int(d, "blueprint_rev", 0, "invalid_blueprint_rev_type")
	if raw_rev < 0:
		_import_errors.append("negative_blueprint_rev")
	blueprint_rev = raw_rev
	var bp_in: Variant = d.get("current_blueprint", {})
	if d.has("current_blueprint") and not (bp_in is Dictionary):
		_import_errors.append("invalid_current_blueprint_type")
	elif bp_in is Dictionary and not (bp_in as Dictionary).is_empty():
		var bp_d := bp_in as Dictionary
		if bp_d.has("version") and int(bp_d.get("version", BlueprintScript.BLUEPRINT_VERSION)) < BlueprintScript.BLUEPRINT_VERSION:
			last_import_migrated_blueprint = true
		current_blueprint = BlueprintScript.normalize_blueprint(bp_d)
	else:
		current_blueprint = BlueprintScript.default_blueprint_for_stage(fallback_stage, fallback_roof)
	drafts.clear()
	var drafts_in: Variant = d.get("drafts", [])
	if drafts_in is Array:
		for dv in (drafts_in as Array):
			if dv is Dictionary:
				var dd_c := (dv as Dictionary).duplicate(true)
				if dd_c.has("critique_pins"):
					if not (dd_c["critique_pins"] is Array):
						_import_errors.append("invalid_draft_critique_pins_type")
					elif (dd_c["critique_pins"] as Array).size() > MAX_CRITIQUE_PINS_PER_DRAFT:
						_import_errors.append("draft_critique_pins_exceeds_max")
					else:
						dd_c["critique_pins"] = _sanitize_critique_pins(dd_c["critique_pins"])
				drafts.append(dd_c)
			else:
				_import_errors.append("invalid_draft_entry")
	elif d.has("drafts"):
		_import_errors.append("invalid_drafts_type")
	room_drafts.clear()
	var rd_in: Variant = d.get("room_drafts", [])
	if rd_in is Array:
		for rdv in (rd_in as Array):
			if rdv is Dictionary:
				room_drafts.append((rdv as Dictionary).duplicate(true))
			else:
				_import_errors.append("invalid_room_draft_entry")
	elif d.has("room_drafts"):
		_import_errors.append("invalid_room_drafts_type")
	var ap_in: Variant = d.get("active_project", {})
	if ap_in is Dictionary:
		if not (ap_in as Dictionary).is_empty():
			active_project = (ap_in as Dictionary).duplicate(true)
			# Backward-compatible migration for pre-Phase-4 saves ONLY when fields are absent
			# (never overwrite tampered fields so validate_state() fails closed!).
			if not active_project.has("refundable_bells_by_cid"):
				var leg_rb := maxi(0, int(active_project.get("reserve_bells", 0)))
				active_project["refundable_bells_by_cid"] = {"clover": leg_rb} if leg_rb > 0 else {}
			if active_project.get("procurement_orders") is Array:
				var leg_orders := active_project["procurement_orders"] as Array
				for oi in range(leg_orders.size()):
					if leg_orders[oi] is Dictionary and not (leg_orders[oi] as Dictionary).has("payer_cid"):
						var lo := (leg_orders[oi] as Dictionary).duplicate(true)
						lo["payer_cid"] = "clover"
						leg_orders[oi] = lo
				active_project["procurement_orders"] = leg_orders
	elif d.has("active_project"):
		_import_errors.append("invalid_active_project_type")
	owned_building_materials.clear()
	var om_in: Variant = d.get("owned_building_materials", {})
	if om_in is Dictionary:
		for mk in (om_in as Dictionary).keys():
			var qv: Variant = (om_in as Dictionary)[mk]
			if not (qv is int or (qv is float and not is_nan(float(qv)) and not is_inf(float(qv)) and float(qv) == floor(float(qv)))):
				_import_errors.append("invalid_owned_building_material_type")
				continue
			var q := int(qv)
			if q < 0:
				_import_errors.append("negative_owned_building_material")
			elif q > 0:
				owned_building_materials[String(mk)] = q
	elif d.has("owned_building_materials"):
		_import_errors.append("invalid_owned_building_materials_type")
	temp_escrow_items.clear()
	var esc_in: Variant = d.get("temp_escrow_items", [])
	if esc_in is Array:
		for ev in (esc_in as Array):
			if ev is Dictionary:
				temp_escrow_items.append((ev as Dictionary).duplicate(true))
			else:
				_import_errors.append("invalid_temp_escrow_item")
	elif d.has("temp_escrow_items"):
		_import_errors.append("invalid_temp_escrow_items_type")
	settled_project_ids.clear()
	var sp_in: Variant = d.get("settled_project_ids", [])
	if sp_in is Array:
		for sv in (sp_in as Array):
			var s := String(sv)
			if not s.is_empty():
				settled_project_ids.append(s)
	elif d.has("settled_project_ids"):
		_import_errors.append("invalid_settled_project_ids_type")
	last_boat_settled_day = _read_strict_int(d, "last_boat_settled_day", -1, "invalid_last_boat_settled_day")
	var raw_seq := _read_strict_int(d, "seq", 0, "invalid_renovation_seq")
	if raw_seq < 0:
		_import_errors.append("negative_renovation_seq")
	_seq = maxi(0, raw_seq)
	invalidate_cache()


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for ie in _import_errors:
		errs.append(ie)
	if blueprint_rev < 0:
		errs.append("negative_blueprint_rev")
	if drafts.size() > MAX_DRAFTS:
		errs.append("drafts_exceeds_max")
	for dv in drafts:
		if dv.has("critique_pins"):
			var cp_v: Variant = dv["critique_pins"]
			if not (cp_v is Array) or (cp_v as Array).size() > MAX_CRITIQUE_PINS_PER_DRAFT:
				errs.append("draft_critique_pins_exceeds_max")
				break
	if room_drafts.size() > MAX_ROOM_DRAFTS:
		errs.append("room_drafts_exceeds_max")
	for rdv in room_drafts:
		var r_id := String(rdv.get("room_id", ""))
		var r_st := String(rdv.get("status", ""))
		var r_ops: Variant = rdv.get("ops", [])
		if not BlueprintScript.ROOM_SLOTS.has(r_id) or not VALID_ROOM_DRAFT_STATUSES.has(r_st):
			errs.append("invalid_room_draft_entry")
			break
		if not (r_ops is Array) or (r_ops as Array).size() > MAX_ROOM_DRAFT_OPS:
			errs.append("room_draft_ops_exceeds_max")
			break
	if settled_project_ids.size() > MAX_SETTLED_HISTORY:
		errs.append("settled_project_ids_exceeds_max")
	if not active_project.is_empty():
		var st := String(active_project.get("status", ""))
		if st not in ["preparing", "under_construction"]:
			errs.append("invalid_active_project_status")
		if int(active_project.get("reserve_bells", 0)) < 0:
			errs.append("negative_project_reserve_bells")
		if int(active_project.get("fee_bells", 0)) < 0:
			errs.append("negative_project_fee")
		if int(active_project.get("loan_amount", 0)) < 0:
			errs.append("negative_project_loan_amount")
		if int(active_project.get("duration_sec", 0)) < 0:
			errs.append("negative_project_duration")
		if active_project.has("refundable_bells_by_cid"):
			var rb_v: Variant = active_project["refundable_bells_by_cid"]
			if not (rb_v is Dictionary):
				errs.append("invalid_project_refundable_bells_type")
			else:
				var rb_d := rb_v as Dictionary
				var rb_sum := 0
				var rb_bad := false
				for rk in rb_d.keys():
					if not IsleResidentStateScript.is_valid_char_id(rk):
						errs.append("invalid_project_refundable_bells_cid")
						rb_bad = true
						break
					if not _is_strict_nonneg_int(rb_d[rk]):
						errs.append("invalid_project_refundable_bells_amount")
						rb_bad = true
						break
					rb_sum += int(rb_d[rk])
				if not rb_bad and rb_sum != int(active_project.get("reserve_bells", 0)):
					errs.append("corrupt_project_refundable_bells_mismatch")
		var res_m: Variant = active_project.get("reserve_materials", {})
		if res_m is Dictionary:
			for mk in (res_m as Dictionary).keys():
				if int((res_m as Dictionary)[mk]) < 0:
					errs.append("negative_project_reserve_material")
					break
		elif active_project.has("reserve_materials"):
			errs.append("invalid_project_reserve_materials_type")
		var proc_v: Variant = active_project.get("procurement_orders", [])
		if proc_v is Array:
			var proc_arr := proc_v as Array
			if proc_arr.size() > MAX_PROCUREMENT_ORDERS:
				errs.append("procurement_orders_exceeds_max")
			for ov in proc_arr:
				if not (ov is Dictionary):
					errs.append("invalid_procurement_order_entry")
					break
				var o := ov as Dictionary
				var oid := String(o.get("item_id", ""))
				if not BlueprintScript.MATERIAL_UNIT_PRICE_G.has(oid):
					errs.append("invalid_procurement_item_id")
					break
				var expected_p := int(BlueprintScript.MATERIAL_UNIT_PRICE_G[oid])
				var up := int(o.get("unit_price", -1))
				var q_ord := int(o.get("qty_ordered", 0))
				var q_del := int(o.get("qty_delivered", 0))
				var q_ref := int(o.get("refunded_qty", 0))
				if up != expected_p or q_ord < 1 or q_ord > MAX_PROCUREMENT_QTY_PER_ORDER or q_del < 0 or q_ref < 0 or (q_del + q_ref) > q_ord:
					errs.append("invalid_procurement_order_bounds")
					break
				if o.has("payer_cid") and not IsleResidentStateScript.is_valid_char_id(o["payer_cid"]):
					errs.append("invalid_procurement_payer_cid")
					break
		elif active_project.has("procurement_orders"):
			errs.append("invalid_procurement_orders_type")
		if st == "under_construction" and int(active_project.get("finish_utc", 0)) < int(active_project.get("started_utc", 0)):
			errs.append("invalid_construction_timer")
	for mk in owned_building_materials.keys():
		if int(owned_building_materials[mk]) < 0:
			errs.append("negative_owned_building_material")
			break
	for ev in temp_escrow_items:
		if String(ev.get("id", "")).is_empty() or int(ev.get("qty", 0)) < 1:
			errs.append("invalid_temp_escrow_item")
			break
	return errs
