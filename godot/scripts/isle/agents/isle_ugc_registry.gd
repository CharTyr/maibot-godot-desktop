extends RefCounted
class_name IsleUgcRegistry
## Persistent island-scoped registry of AI-agent & player procedural 3D items & furniture (module "ugc_registry").
## Opus M4 Invariants:
##   - Registered FIRST in IsleSession before tile_map/pockets/home so UGC defs exist before items import (G4!)
##   - Hard caps: 256 defs per island, 3 creations per creator per day (player DIY bypasses daily quota)
##   - Blueprint bodies live in content-addressed side files `user://isles/<slot>/ugc/<bp_hash>.json` (volatile keeps in RAM)
##   - Never calls catalog.register_ugc_blueprint(..., persist_to_user=true) (prevents cross-slot bleed G6!)
##   - Missing/corrupt side files quarantine cleanly into a neutral crate stand-in via synthesize_guest_proxy_blueprint (ZERO item loss!)
##   - Optional `sketches` array persists up to `sketch_cap` (24 -> 48 with sketchbook_expand) compact RLE voxel
##     blueprints with optimistic `rev`, `co_authors`, `parent_sketch_id`, `status`, and capped `critique_notes` (<= 8).
##   - Additive `exhibition` sub-dict holds seasonal non-commercial escrow exhibition state (`exhibit_plinth_0` Hero,
##     `exhibit_plinth_1` Partner, `plaza_easel`), strictly isolated from `IsleCabin.stock` and `IsleCabin.rooms`!

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
static func _tabletop_schema(): return load("res://scripts/isle/tabletop/isle_tabletop_schema.gd")
static func _tabletop_starter(): return load("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
static func _home_pkg(): return load("res://scripts/valley_home_package.gd")

const MAX_DEFS_PER_ISLAND: int = 256
const MAX_TABLETOP_BOXES_PER_ISLAND: int = 64
const MAX_CREATIONS_PER_DAY: int = 3
const MAX_SKETCHES_PER_ISLAND: int = 24
const MAX_SKETCHES_EXPANDED: int = 48
const MAX_SKETCH_CRITIQUE_NOTES: int = 8
const MAX_CHILD_REVISIONS_PER_PARENT: int = 2
const MAX_CO_AUTHORS: int = 3
const MAX_EXHIBITION_STAMPED_SEASONS: int = 64
const EXHIBITION_SEASON_STAMP_MILES: int = 200

const VALID_SKETCH_AUTHORS: Array[String] = ["player", "clover", "starter_uchi"]
const VALID_SKETCH_STATUSES: Array[String] = ["wip", "critique_requested", "proposed_revision", "ready"]
const VALID_CRITIQUE_PIN_KINDS: Array[String] = ["general", "cell", "soul", "silhouette"]
const EXHIBITION_SLOTS: Array[String] = ["exhibit_plinth_0", "exhibit_plinth_1", "plaza_easel"]
const EXHIBITION_SLOT_OWNERS := {
	"exhibit_plinth_0": "clover",
	"exhibit_plinth_1": "starter_uchi",
	"plaza_easel": "clover",
}
const EXHIBITION_SEASON_THEMES := {
	"spring": "spring_sprout_craft",
	"summer": "summer_breeze_craft",
	"autumn": "autumn_warm_wood_light",
	"winter": "winter_hearth_glow",
}

var db: IsleContentDBScript = null
var catalog: ValleyCatalog = null
var save_store: IsleSaveScript = null
var slot_name: String = "default"
var is_volatile: bool = true

var defs: Dictionary = {} # item_id -> {id, name, creator, created_day, place, fp, tags, color, bp_hash, status}
var daily_counts: Dictionary = {} # creator_id -> {by_day: {str(day_key): count}, day_key: int, count: int}
var sketch_cap: int = MAX_SKETCHES_PER_ISLAND
var sketches: Array[Dictionary] = [] # [{id, name, dim, mount_mode, rle, flower_id, updated_day, rev, author, co_authors, parent_sketch_id, status, critique_notes}]
var exhibition: Dictionary = _default_exhibition_dict()
var reserved_gift_slots: Callable
var tabletop_boxes: Dictionary = {} # box_id -> {box_id, title, summary, box_version, manifest_hash, box_version_hash, appearance_bp_hash, appearance_blob_stored, sketch_bundle_hashes, layout_bundle_hashes, source_manifest_hash, license, lineage, ownership, can_edit, gifted_by_fp, gifted_by_name, updated_day}
var _mem_blobs: Dictionary = {} # bp_hash -> Dictionary (used in volatile mode & RAM cache)
var _retired_blobs: Dictionary = {} # Recheck only replaced versions and newly staged table bundles.
var _session_ref: WeakRef
var _miles_ref: WeakRef
var _registered_in_catalog: Dictionary = {} # item_id -> true
var _registered_bp_hashes: Dictionary = {} # item_id -> bp_hash (or "__quarantined__")
var _read_only_guard: bool = false
var _import_errors: Array[String] = []


static func _default_exhibition_dict() -> Dictionary:
	return {
		"season_key": "",
		"theme_id": "",
		"slots": {
			"exhibit_plinth_0": {},
			"exhibit_plinth_1": {},
			"plaza_easel": {},
		},
		"stamped_seasons": [],
	}


static func _sanitize_single_line(raw: String, max_len: int) -> String:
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


static func _sanitize_co_authors(raw_v: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (raw_v is Array):
		return out
	for av in (raw_v as Array):
		var nm := _sanitize_single_line(String(av), 16)
		if not nm.is_empty() and not out.has(nm):
			out.append(nm)
			if out.size() >= MAX_CO_AUTHORS:
				break
	return out


static func _sanitize_pin_ref(raw_v: Variant) -> Variant:
	if raw_v is Array:
		var arr := raw_v as Array
		if arr.size() == 3:
			return [int(arr[0]), int(arr[1]), int(arr[2])]
		return ""
	return _sanitize_single_line(String(raw_v), 24)


static func _sanitize_critique_notes(raw_v: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (raw_v is Array):
		return out
	for nv in (raw_v as Array):
		if not (nv is Dictionary):
			continue
		var nd := nv as Dictionary
		var auth := String(nd.get("author", "player")).strip_edges()
		if not VALID_SKETCH_AUTHORS.has(auth):
			auth = "player"
		var txt := _sanitize_single_line(String(nd.get("text", "")), 120)
		if txt.is_empty():
			continue
		var pk := String(nd.get("pin_kind", "general")).strip_edges()
		if not VALID_CRITIQUE_PIN_KINDS.has(pk):
			pk = "general"
		var nid := _sanitize_single_line(String(nd.get("id", "cn_%d" % (out.size() + 1))), 32)
		if nid.is_empty():
			nid = "cn_%d" % (out.size() + 1)
		out.append({
			"id": nid,
			"author": auth,
			"day": maxi(0, int(nd.get("day", 0))),
			"pin_kind": pk,
			"pin_ref": _sanitize_pin_ref(nd.get("pin_ref", "")),
			"text": txt,
		})
	while out.size() > MAX_SKETCH_CRITIQUE_NOTES:
		out.remove_at(0)
	return out


func set_read_only_guard(ro: bool) -> void:
	_read_only_guard = ro


func setup(p_db: IsleContentDBScript, p_catalog: ValleyCatalog, p_save: IsleSaveScript = null, p_slot: String = "default", p_volatile: bool = true) -> void:
	db = p_db
	catalog = p_catalog
	save_store = p_save
	slot_name = p_slot
	is_volatile = p_volatile


func reset_fresh(_seed: int = 0) -> void:
	_revoke_stale_runtime_items({})
	defs.clear()
	daily_counts.clear()
	sketch_cap = MAX_SKETCHES_PER_ISLAND
	sketches.clear()
	exhibition = _default_exhibition_dict()
	tabletop_boxes.clear()
	_mem_blobs.clear()
	_retired_blobs.clear()
	_registered_in_catalog.clear()
	_registered_bp_hashes.clear()
	_import_errors.clear()


func get_sketch_cap() -> int:
	return sketch_cap


func expand_sketchbook_capacity(target_cap: int = MAX_SKETCHES_EXPANDED) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if target_cap != MAX_SKETCHES_EXPANDED:
		return {"ok": false, "reason": "invalid_sketch_cap"}
	if sketch_cap >= target_cap:
		return {"ok": false, "reason": "already_expanded", "sketch_cap": sketch_cap}
	sketch_cap = target_cap
	return {"ok": true, "sketch_cap": sketch_cap}


func list_woodcraft_sketches() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sk in sketches:
		out.append(sk.duplicate(true))
	return out


func get_woodcraft_sketch(sketch_id: String) -> Dictionary:
	var clean_id := sketch_id.strip_edges()
	if clean_id.is_empty():
		return {}
	for sk in sketches:
		if String(sk.get("id", "")) == clean_id:
			return sk.duplicate(true)
	return {}


func count_child_revisions(parent_sketch_id: String, pending_only: bool = false) -> int:
	var pid := parent_sketch_id.strip_edges()
	if pid.is_empty():
		return 0
	var n := 0
	for sk in sketches:
		if String(sk.get("parent_sketch_id", "")) == pid:
			if not pending_only or String(sk.get("status", "")) == "proposed_revision":
				n += 1
	return n


func list_child_revisions(parent_sketch_id: String) -> Array[Dictionary]:
	var pid := parent_sketch_id.strip_edges()
	var out: Array[Dictionary] = []
	if pid.is_empty():
		return out
	for sk in sketches:
		if String(sk.get("parent_sketch_id", "")) == pid:
			out.append(sk.duplicate(true))
	return out


func _find_sketch_index(sketch_id: String) -> int:
	for i in range(sketches.size()):
		if String(sketches[i].get("id", "")) == sketch_id:
			return i
	return -1


static func _woodcraft_canvas_dim(dim: int) -> int:
	return 16 if dim == 16 else (12 if dim == 12 else 8)


func save_woodcraft_sketch(entry: Dictionary) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	var rle_s := String(entry.get("rle", "")).strip_edges()
	if rle_s.is_empty() or rle_s.length() > 3600:
		return {"ok": false, "reason": "invalid_sketch_rle"}
	var dim_v := _woodcraft_canvas_dim(int(entry.get("dim", 8)))
	var mount_s := "wall" if String(entry.get("mount_mode", "ground")) == "wall" else "ground"
	var nm_s := _sanitize_single_line(String(entry.get("name", "木工图纸")), 16)
	if nm_s.is_empty():
		nm_s = "木工图纸"
	var flw_s := _sanitize_single_line(String(entry.get("flower_id", "")), 40)
	var day_v := maxi(0, int(entry.get("updated_day", 0)))
	var sid := _sanitize_single_line(String(entry.get("id", "")), 32)
	if sid.is_empty():
		var h := IsleSaveScript.canonical_checksum({"n": nm_s, "r": rle_s, "t": Time.get_ticks_usec(), "c": sketches.size()})
		sid = "sk_%s" % h.substr(0, 10)

	var existing_idx := _find_sketch_index(sid)
	var existing: Dictionary = sketches[existing_idx] if existing_idx >= 0 else {}

	if existing_idx >= 0 and entry.has("expected_rev"):
		var cur_rev := maxi(1, int(existing.get("rev", 1)))
		if int(entry.get("expected_rev", -1)) != cur_rev:
			return {"ok": false, "reason": "sketch_changed", "current_rev": cur_rev}

	var parent_id := _sanitize_single_line(String(entry.get("parent_sketch_id", existing.get("parent_sketch_id", ""))), 32)
	if parent_id == sid:
		return {"ok": false, "reason": "invalid_parent_sketch"}
	if existing_idx < 0 and not parent_id.is_empty():
		if _find_sketch_index(parent_id) < 0:
			return {"ok": false, "reason": "parent_sketch_not_found"}
		if count_child_revisions(parent_id, false) >= MAX_CHILD_REVISIONS_PER_PARENT:
			return {"ok": false, "reason": "parent_revision_limit_reached"}

	var auth_s := String(entry.get("author", existing.get("author", "player"))).strip_edges()
	if not VALID_SKETCH_AUTHORS.has(auth_s):
		auth_s = "player"

	var status_s := String(entry.get("status", existing.get("status", "proposed_revision" if not parent_id.is_empty() else "wip"))).strip_edges()
	if not VALID_SKETCH_STATUSES.has(status_s):
		status_s = "wip"

	var co_authors := _sanitize_co_authors(entry.get("co_authors", existing.get("co_authors", [])))
	var notes := _sanitize_critique_notes(entry.get("critique_notes", existing.get("critique_notes", [])))
	var next_rev := (maxi(1, int(existing.get("rev", 1))) + 1) if existing_idx >= 0 else maxi(1, int(entry.get("rev", 1)))

	var clean_rec := {
		"id": sid,
		"name": nm_s,
		"dim": dim_v,
		"mount_mode": mount_s,
		"rle": rle_s,
		"flower_id": flw_s,
		"updated_day": day_v,
		"rev": next_rev,
		"author": auth_s,
		"co_authors": co_authors,
		"parent_sketch_id": parent_id,
		"status": status_s,
		"critique_notes": notes,
	}
	if existing_idx >= 0:
		sketches[existing_idx] = clean_rec
		return {"ok": true, "id": sid, "updated": true, "rev": next_rev}
	if sketches.size() >= sketch_cap:
		return {"ok": false, "reason": "sketchbook_full", "sketch_cap": sketch_cap}
	sketches.insert(0, clean_rec)
	return {"ok": true, "id": sid, "updated": false, "rev": next_rev}


func set_sketch_status(sketch_id: String, new_status: String, expected_rev: int = -1) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if not VALID_SKETCH_STATUSES.has(new_status):
		return {"ok": false, "reason": "invalid_sketch_status"}
	var idx := _find_sketch_index(sketch_id.strip_edges())
	if idx < 0:
		return {"ok": false, "reason": "sketch_not_found"}
	var sk := sketches[idx]
	var cur_rev := maxi(1, int(sk.get("rev", 1)))
	if expected_rev >= 0 and cur_rev != expected_rev:
		return {"ok": false, "reason": "sketch_changed", "current_rev": cur_rev}
	sk["status"] = new_status
	sk["rev"] = cur_rev + 1
	sketches[idx] = sk
	return {"ok": true, "id": String(sk["id"]), "status": new_status, "rev": int(sk["rev"])}


func add_sketch_critique_note(
	sketch_id: String,
	author: String,
	text: String,
	expected_rev: int = -1,
	day_key: int = 0,
	pin_kind: String = "general",
	pin_ref: Variant = ""
) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if not VALID_SKETCH_AUTHORS.has(author):
		return {"ok": false, "reason": "unauthorized_author"}
	var clean_text := _sanitize_single_line(text, 120)
	if clean_text.is_empty():
		return {"ok": false, "reason": "empty_critique_note"}
	var idx := _find_sketch_index(sketch_id.strip_edges())
	if idx < 0:
		return {"ok": false, "reason": "sketch_not_found"}
	var sk := sketches[idx]
	var cur_rev := maxi(1, int(sk.get("rev", 1)))
	if expected_rev >= 0 and cur_rev != expected_rev:
		return {"ok": false, "reason": "sketch_changed", "current_rev": cur_rev}
	var pk := pin_kind.strip_edges()
	if not VALID_CRITIQUE_PIN_KINDS.has(pk):
		pk = "general"
	var notes: Array[Dictionary] = _sanitize_critique_notes(sk.get("critique_notes", []))
	var next_rev := cur_rev + 1
	var note_rec := {
		"id": "cn_%d_%d" % [maxi(0, day_key), next_rev],
		"author": author,
		"day": maxi(0, day_key),
		"pin_kind": pk,
		"pin_ref": _sanitize_pin_ref(pin_ref),
		"text": clean_text,
	}
	notes.append(note_rec)
	while notes.size() > MAX_SKETCH_CRITIQUE_NOTES:
		notes.remove_at(0)
	sk["critique_notes"] = notes
	sk["rev"] = next_rev
	sketches[idx] = sk
	return {"ok": true, "id": String(sk["id"]), "rev": next_rev, "note": note_rec.duplicate(true), "notes_count": notes.size()}


func adopt_sketch_revision(child_sketch_id: String, adopter_display_name: String = "", day_key: int = 0) -> Dictionary:
	## Player adopts a non-destructive child revision into its parent sketch while preserving co_authors.
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	var c_idx := _find_sketch_index(child_sketch_id.strip_edges())
	if c_idx < 0:
		return {"ok": false, "reason": "sketch_not_found"}
	var child := sketches[c_idx].duplicate(true)
	var parent_id := String(child.get("parent_sketch_id", ""))
	if parent_id.is_empty():
		return {"ok": false, "reason": "not_a_child_revision"}
	var p_idx := _find_sketch_index(parent_id)
	if p_idx < 0:
		return {"ok": false, "reason": "parent_sketch_not_found"}
	var parent := sketches[p_idx].duplicate(true)
	var merged_co: Array[String] = _sanitize_co_authors(parent.get("co_authors", []))
	for ca in _sanitize_co_authors(child.get("co_authors", [])):
		if not merged_co.has(ca) and merged_co.size() < MAX_CO_AUTHORS:
			merged_co.append(ca)
	var clean_adopter := _sanitize_single_line(adopter_display_name, 16)
	if not clean_adopter.is_empty() and not merged_co.has(clean_adopter) and merged_co.size() < MAX_CO_AUTHORS:
		merged_co.append(clean_adopter)
	parent["dim"] = int(child.get("dim", parent.get("dim", 8)))
	parent["mount_mode"] = String(child.get("mount_mode", parent.get("mount_mode", "ground")))
	parent["rle"] = String(child.get("rle", parent.get("rle", "")))
	parent["flower_id"] = String(child.get("flower_id", parent.get("flower_id", "")))
	parent["updated_day"] = maxi(int(parent.get("updated_day", 0)), maxi(0, day_key))
	parent["co_authors"] = merged_co
	parent["status"] = "ready"
	parent["rev"] = maxi(1, int(parent.get("rev", 1))) + 1
	sketches[p_idx] = parent
	var drop_idx := _find_sketch_index(child_sketch_id.strip_edges())
	if drop_idx >= 0:
		sketches.remove_at(drop_idx)
	return {"ok": true, "parent_id": parent_id, "adopted_child_id": child_sketch_id.strip_edges(), "rev": int(parent["rev"]), "co_authors": merged_co}


# ==============================================================================
# G10 Seasonal Non-Commercial Exhibition Escrow (Strictly Outside IsleCabin!)
# ==============================================================================
static func is_valid_exhibition_slot(slot_id: String) -> bool:
	return EXHIBITION_SLOTS.has(slot_id)


static func get_exhibition_slot_owner(slot_id: String) -> String:
	return String(EXHIBITION_SLOT_OWNERS.get(slot_id, ""))


static func compute_season_key(year: int, season_id: String) -> String:
	var s_clean := season_id.strip_edges().to_lower()
	if not EXHIBITION_SEASON_THEMES.has(s_clean):
		s_clean = "spring"
	return "%d_%s" % [maxi(1970, year), s_clean]


func sync_exhibition_season(season_key: String, season_id: String = "") -> void:
	var sk := _sanitize_single_line(season_key, 24)
	if sk.is_empty():
		return
	exhibition["season_key"] = sk
	var sid := season_id.strip_edges().to_lower()
	if sid.is_empty() and "_" in sk:
		sid = sk.get_slice("_", 1)
	if EXHIBITION_SEASON_THEMES.has(sid):
		exhibition["theme_id"] = String(EXHIBITION_SEASON_THEMES[sid])


func get_exhibition_snapshot() -> Dictionary:
	return exhibition.duplicate(true)


func get_exhibition_slot(slot_id: String) -> Dictionary:
	if not is_valid_exhibition_slot(slot_id):
		return {}
	var slots_d: Dictionary = exhibition.get("slots", {}) as Dictionary
	var entry: Variant = slots_d.get(slot_id, {})
	return (entry as Dictionary).duplicate(true) if entry is Dictionary else {}


static func _can_actor_curate_slot(slot_id: String, actor: String) -> bool:
	var owner := get_exhibition_slot_owner(slot_id)
	if owner == "clover":
		return actor in ["player", "clover"]
	if owner == "starter_uchi":
		return actor == "starter_uchi"
	return false


func _is_exhibitable_item(item_id: String) -> bool:
	if item_id.is_empty():
		return false
	if db == null:
		return true
	if not db.has_item(item_id):
		return false
	var cat := db.get_item_category(item_id)
	if cat == "bells_bag":
		return false
	if db.item_has_tag(item_id, "key_item"):
		return false
	return true


func _maybe_award_season_stamp(season_key: String, wallet: Variant, nook_miles: Variant) -> Dictionary:
	## Awards max 1 commemorative stamp per season (+200 印记, ZERO G!).
	var sk := _sanitize_single_line(season_key, 24)
	if sk.is_empty():
		sk = String(exhibition.get("season_key", ""))
	if sk.is_empty():
		return {"stamp_awarded": false, "miles_awarded": 0, "bells_awarded": 0}
	sync_exhibition_season(sk)
	var stamped: Array = exhibition.get("stamped_seasons", []) as Array
	if stamped.has(sk):
		return {"stamp_awarded": false, "miles_awarded": 0, "bells_awarded": 0}
	stamped.append(sk)
	while stamped.size() > MAX_EXHIBITION_STAMPED_SEASONS:
		stamped.remove_at(0)
	exhibition["stamped_seasons"] = stamped
	if wallet != null and wallet.has_method("add_miles"):
		wallet.call("add_miles", EXHIBITION_SEASON_STAMP_MILES)
	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "seasons_exhibited", 1)
	return {"stamp_awarded": true, "miles_awarded": EXHIBITION_SEASON_STAMP_MILES, "bells_awarded": 0}


static func _is_exhibit_item_protected(item: Dictionary) -> bool:
	if item.is_empty():
		return false
	var meta_v: Variant = item.get("meta", {})
	if not (meta_v is Dictionary):
		return false
	var md := meta_v as Dictionary
	return bool(md.get("locked", false)) \
		or bool(md.get("protected", false)) \
		or bool(md.get("keepsake", false)) \
		or md.has("gift_from")


static func _is_pocket_slot_protected(pockets_obj: Variant, idx: int, slot_dict: Dictionary) -> bool:
	if _is_exhibit_item_protected(slot_dict):
		return true
	if pockets_obj != null:
		if pockets_obj.has_method("is_slot_protected") and bool(pockets_obj.call("is_slot_protected", idx)):
			return true
		var eq_v: Variant = pockets_obj.get("equipped_slot")
		if (eq_v is int or eq_v is float) and int(eq_v) == idx:
			return true
	return false


func curate_exhibit_item(
	slot_id: String,
	actor: String,
	source: String,
	source_ref: Variant,
	containers: Dictionary = {},
	placard_title: String = "",
	placard_note: String = "",
	day_key: int = 0,
	season_key: String = "",
	is_offline_partner: bool = false,
	nook_miles: Variant = null,
	wallet: Variant = null
) -> Dictionary:
	## Atomic escrow move of a physical item onto an exhibition plinth/easel (ZERO duplication, preserves full meta!).
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if not is_valid_exhibition_slot(slot_id):
		return {"ok": false, "reason": "invalid_exhibition_slot"}
	if not _can_actor_curate_slot(slot_id, actor):
		return {"ok": false, "reason": "wrong_exhibit_owner"}
	var slots_d: Dictionary = exhibition.get("slots", {}) as Dictionary
	var existing_slot: Dictionary = slots_d.get(slot_id, {}) as Dictionary if slots_d.get(slot_id) is Dictionary else {}
	if not existing_slot.is_empty():
		return {"ok": false, "reason": "slot_occupied"}

	var extracted: Dictionary = {}
	var owner := get_exhibition_slot_owner(slot_id)
	match source:
		"pocket":
			if owner != "clover":
				return {"ok": false, "reason": "wrong_exhibit_source"}
			var pockets: Variant = containers.get("pockets", null)
			if pockets == null or not pockets.has_method("remove_slot"):
				return {"ok": false, "reason": "missing_pockets"}
			var sidx := int(source_ref)
			var peek_d: Dictionary = (pockets.call("peek_slot", sidx) as Dictionary) if pockets.has_method("peek_slot") else (pockets.call("get_slot", sidx) as Dictionary)
			if peek_d.is_empty():
				return {"ok": false, "reason": "empty_slot"}
			if _is_pocket_slot_protected(pockets, sidx, peek_d):
				return {"ok": false, "reason": "protected"}
			var piid := String(peek_d.get("id", ""))
			if not _is_exhibitable_item(piid):
				return {"ok": false, "reason": "item_not_exhibitable"}
			var rm_r: Dictionary = pockets.call("remove_slot", sidx, 1) as Dictionary
			if not bool(rm_r.get("ok", false)):
				return rm_r
			extracted = (rm_r.get("removed", {}) as Dictionary).duplicate(true)
		"storage":
			if owner != "clover":
				return {"ok": false, "reason": "wrong_exhibit_source"}
			var home: Variant = containers.get("home", null)
			if home == null or not (home.get("storage_items") is Array):
				return {"ok": false, "reason": "missing_storage"}
			var st_arr: Array = home.get("storage_items") as Array
			var hidx := int(source_ref)
			if hidx < 0 or hidx >= st_arr.size() or not (st_arr[hidx] is Dictionary):
				return {"ok": false, "reason": "invalid_storage_index"}
			var st_d := (st_arr[hidx] as Dictionary).duplicate(true)
			if _is_exhibit_item_protected(st_d):
				return {"ok": false, "reason": "protected"}
			var siid := String(st_d.get("id", ""))
			if not _is_exhibitable_item(siid):
				return {"ok": false, "reason": "item_not_exhibitable"}
			var sq := maxi(1, int(st_d.get("qty", 1)))
			extracted = st_d.duplicate(true)
			extracted["qty"] = 1
			if sq <= 1:
				st_arr.remove_at(hidx)
			else:
				if st_d.get("meta") is Dictionary and (st_d["meta"] as Dictionary).get("fresh_u") is Array:
					var fu_all: Array = ((st_d["meta"] as Dictionary)["fresh_u"] as Array).duplicate()
					if fu_all.size() > 1:
						var ex_m: Dictionary = (extracted.get("meta", {}) as Dictionary).duplicate(true)
						ex_m["fresh_u"] = [fu_all[0]]
						extracted["meta"] = ex_m
						var rem_m: Dictionary = (st_d["meta"] as Dictionary).duplicate(true)
						rem_m["fresh_u"] = fu_all.slice(1)
						st_d["meta"] = rem_m
				st_d["qty"] = sq - 1
				st_arr[hidx] = st_d
			home.set("storage_items", st_arr)
		"villager_inv":
			if owner != "starter_uchi":
				return {"ok": false, "reason": "wrong_exhibit_source"}
			var villagers: Variant = containers.get("villagers", null)
			if villagers == null or not (villagers.get("roster") is Dictionary):
				return {"ok": false, "reason": "missing_villagers"}
			var partner_pk: Variant = villagers.call("get_partner_pockets") if villagers.has_method("get_partner_pockets") else null
			var vidx := int(source_ref)
			if partner_pk != null:
				var p_slot: Dictionary = partner_pk.call("get_slot", vidx) as Dictionary
				if p_slot.is_empty():
					return {"ok": false, "reason": "invalid_villager_inv_index"}
				if _is_pocket_slot_protected(partner_pk, vidx, p_slot):
					return {"ok": false, "reason": "protected"}
				var p_iid := String(p_slot.get("id", ""))
				if not _is_exhibitable_item(p_iid):
					return {"ok": false, "reason": "item_not_exhibitable"}
				var rm_p: Dictionary = partner_pk.call("remove_slot", vidx, 1) as Dictionary
				if not bool(rm_p.get("ok", false)):
					return rm_p
				extracted = (rm_p.get("removed", p_slot) as Dictionary).duplicate(true)
				extracted["qty"] = 1
			else:
				var roster_d: Dictionary = villagers.get("roster") as Dictionary
				if not roster_d.has("starter_uchi") or not (roster_d["starter_uchi"] is Dictionary):
					return {"ok": false, "reason": "missing_partner"}
				var p_rec := (roster_d["starter_uchi"] as Dictionary).duplicate(true)
				var inv_arr: Array = (p_rec.get("inventory", []) as Array).duplicate(true)
				if vidx < 0 or vidx >= inv_arr.size() or not (inv_arr[vidx] is Dictionary):
					return {"ok": false, "reason": "invalid_villager_inv_index"}
				var vi_d := (inv_arr[vidx] as Dictionary).duplicate(true)
				if _is_exhibit_item_protected(vi_d):
					return {"ok": false, "reason": "protected"}
				var viid := String(vi_d.get("id", ""))
				if not _is_exhibitable_item(viid):
					return {"ok": false, "reason": "item_not_exhibitable"}
				var vq := maxi(1, int(vi_d.get("qty", 1)))
				extracted = vi_d.duplicate(true)
				extracted["qty"] = 1
				if vq <= 1:
					inv_arr.remove_at(vidx)
				else:
					vi_d["qty"] = vq - 1
					inv_arr[vidx] = vi_d
				p_rec["inventory"] = inv_arr
				roster_d["starter_uchi"] = p_rec
		"direct_entry":
			if not (source_ref is Dictionary):
				return {"ok": false, "reason": "invalid_item_entry"}
			var di_d := (source_ref as Dictionary).duplicate(true)
			var diid := String(di_d.get("id", ""))
			if not _is_exhibitable_item(diid):
				return {"ok": false, "reason": "item_not_exhibitable"}
			extracted = {
				"id": diid,
				"qty": 1,
				"durability": int(di_d.get("durability", 0)),
				"variant": String(di_d.get("variant", "")),
				"meta": (di_d.get("meta", {}) as Dictionary).duplicate(true) if di_d.get("meta") is Dictionary else {},
			}
		_:
			return {"ok": false, "reason": "invalid_exhibit_source"}

	var item_id := String(extracted.get("id", ""))
	if item_id.is_empty():
		return {"ok": false, "reason": "invalid_item_entry"}
	var entry_snap := {
		"id": item_id,
		"qty": 1,
		"durability": int(extracted.get("durability", 0)),
		"variant": String(extracted.get("variant", "")),
		"meta": (extracted.get("meta", {}) as Dictionary).duplicate(true) if extracted.get("meta") is Dictionary else {},
	}
	var default_title := db.get_item_name(item_id) if (db != null and db.has_method("get_item_name")) else item_id
	var clean_title := _sanitize_single_line(placard_title, 24)
	if clean_title.is_empty():
		clean_title = _sanitize_single_line(default_title, 24)
	# G10 Offline Parity Fence: Offline Partner NEVER invents prose placard notes!
	var clean_note := "" if (is_offline_partner and actor == "starter_uchi") else _sanitize_single_line(placard_note, 80)

	slots_d[slot_id] = {
		"kind": "item",
		"item_entry": entry_snap,
		"owner": owner,
		"placard_title": clean_title,
		"placard_note": clean_note,
		"placed_day": maxi(0, day_key),
		"reactions_seen": [],
	}
	exhibition["slots"] = slots_d
	var stamp_r := _maybe_award_season_stamp(season_key, wallet, nook_miles)
	return {
		"ok": true,
		"slot_id": slot_id,
		"kind": "item",
		"item_id": item_id,
		"owner": owner,
		"placard_title": clean_title,
		"placard_note": clean_note,
		"stamp_awarded": bool(stamp_r["stamp_awarded"]),
		"miles_awarded": int(stamp_r["miles_awarded"]),
		"bells_awarded": 0,
	}


func curate_exhibit_design(
	slot_id: String,
	actor: String,
	design_id: String,
	designs: Variant,
	placard_title: String = "",
	placard_note: String = "",
	day_key: int = 0,
	season_key: String = "",
	is_offline_partner: bool = false,
	nook_miles: Variant = null,
	wallet: Variant = null
) -> Dictionary:
	## Exhibits an IsleDesigns canvas on `plaza_easel` (cascade-cleared by IsleDesigns.delete_slot!).
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if slot_id != "plaza_easel":
		return {"ok": false, "reason": "design_requires_plaza_easel"}
	if not _can_actor_curate_slot(slot_id, actor):
		return {"ok": false, "reason": "wrong_exhibit_owner"}
	var clean_did := design_id.strip_edges()
	if clean_did.is_empty() or designs == null or not designs.has_method("get_slot_by_id"):
		return {"ok": false, "reason": "design_not_found"}
	var d_slot: Dictionary = designs.call("get_slot_by_id", clean_did) as Dictionary
	if d_slot.is_empty():
		return {"ok": false, "reason": "design_not_found"}
	var slots_d: Dictionary = exhibition.get("slots", {}) as Dictionary
	var existing_slot: Dictionary = slots_d.get(slot_id, {}) as Dictionary if slots_d.get(slot_id) is Dictionary else {}
	if not existing_slot.is_empty() and String(existing_slot.get("kind", "")) == "item":
		return {"ok": false, "reason": "slot_occupied"}

	var clean_title := _sanitize_single_line(placard_title, 24)
	if clean_title.is_empty():
		clean_title = _sanitize_single_line(String(d_slot.get("name", "自制图案")), 24)
	var clean_note := "" if (is_offline_partner and actor == "starter_uchi") else _sanitize_single_line(placard_note, 80)
	var owner := get_exhibition_slot_owner(slot_id)
	slots_d[slot_id] = {
		"kind": "design",
		"design_id": clean_did,
		"owner": owner,
		"placard_title": clean_title,
		"placard_note": clean_note,
		"placed_day": maxi(0, day_key),
		"reactions_seen": [],
	}
	exhibition["slots"] = slots_d
	var stamp_r := _maybe_award_season_stamp(season_key, wallet, nook_miles)
	return {
		"ok": true,
		"slot_id": slot_id,
		"kind": "design",
		"design_id": clean_did,
		"owner": owner,
		"placard_title": clean_title,
		"placard_note": clean_note,
		"stamp_awarded": bool(stamp_r["stamp_awarded"]),
		"miles_awarded": int(stamp_r["miles_awarded"]),
		"bells_awarded": 0,
	}


func reclaim_exhibit(
	slot_id: String,
	actor: String,
	containers: Dictionary = {},
	prefer_storage: bool = false
) -> Dictionary:
	## Atomic escrow reclaim restoring exact item_entry (full meta intact) to owner's container before clearing slot!
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if not is_valid_exhibition_slot(slot_id):
		return {"ok": false, "reason": "invalid_exhibition_slot"}
	if not _can_actor_curate_slot(slot_id, actor):
		return {"ok": false, "reason": "wrong_exhibit_owner"}
	var slots_d: Dictionary = exhibition.get("slots", {}) as Dictionary
	var cur: Dictionary = slots_d.get(slot_id, {}) as Dictionary if slots_d.get(slot_id) is Dictionary else {}
	if cur.is_empty():
		return {"ok": false, "reason": "slot_empty"}
	var kind := String(cur.get("kind", ""))
	if kind == "design":
		var old_did := String(cur.get("design_id", ""))
		slots_d[slot_id] = {}
		exhibition["slots"] = slots_d
		return {"ok": true, "slot_id": slot_id, "kind": "design", "design_id": old_did}
	if kind != "item" or not (cur.get("item_entry") is Dictionary):
		return {"ok": false, "reason": "invalid_exhibit_slot_entry"}

	var entry := (cur["item_entry"] as Dictionary).duplicate(true)
	var iid := String(entry.get("id", ""))
	var dur := int(entry.get("durability", 0))
	var var_s := String(entry.get("variant", ""))
	var meta_d: Dictionary = (entry.get("meta", {}) as Dictionary).duplicate(true) if entry.get("meta") is Dictionary else {}
	var owner := get_exhibition_slot_owner(slot_id)
	var dest := ""

	if owner == "starter_uchi":
		var villagers: Variant = containers.get("villagers", null)
		if villagers == null or not (villagers.get("roster") is Dictionary):
			return {"ok": false, "reason": "missing_destination_container"}
		var partner_pk_r: Variant = villagers.call("get_partner_pockets") if villagers.has_method("get_partner_pockets") else null
		if partner_pk_r != null:
			if not bool(partner_pk_r.call("can_add", iid, 1, var_s, meta_d)):
				return {"ok": false, "reason": "villager_inventory_full"}
			var add_pr: Dictionary = partner_pk_r.call("add_item", iid, 1, dur if dur > 0 else -1, var_s, meta_d) as Dictionary
			if not bool(add_pr.get("ok", false)):
				return {"ok": false, "reason": "villager_inventory_full"}
			dest = "villager_inv"
		else:
			var roster_d: Dictionary = villagers.get("roster") as Dictionary
			if not roster_d.has("starter_uchi") or not (roster_d["starter_uchi"] is Dictionary):
				return {"ok": false, "reason": "missing_partner"}
			var p_rec := (roster_d["starter_uchi"] as Dictionary).duplicate(true)
			var inv_arr: Array = (p_rec.get("inventory", []) as Array).duplicate(true)
			var inv_cap := int(villagers.get("MAX_VILLAGER_INVENTORY")) if villagers.get("MAX_VILLAGER_INVENTORY") != null else 8
			if inv_arr.size() >= inv_cap:
				return {"ok": false, "reason": "villager_inventory_full"}
			inv_arr.append({
				"id": iid,
				"qty": 1,
				"durability": dur,
				"variant": var_s,
				"meta": meta_d,
			})
			p_rec["inventory"] = inv_arr
			roster_d["starter_uchi"] = p_rec
			dest = "villager_inv"
	else:
		var pockets: Variant = containers.get("pockets", null)
		var home: Variant = containers.get("home", null)
		var has_storage_cap: bool = home != null and home.has_method("get_storage_capacity") and int(home.call("get_storage_capacity")) > 0
		var can_st: bool = has_storage_cap and home.has_method("can_store_item") and bool(home.call("can_store_item", iid, 1, var_s, meta_d, db))
		var can_pk: bool = pockets != null and pockets.has_method("can_add") and bool(pockets.call("can_add", iid, 1, var_s, meta_d))
		if prefer_storage and can_st:
			home.call("_append_or_merge_storage", iid, 1, dur, var_s, meta_d, db)
			dest = "storage"
		elif can_pk:
			var add_r: Dictionary = pockets.call("add_item", iid, 1, dur if dur > 0 else -1, var_s, meta_d) as Dictionary
			if not bool(add_r.get("ok", false)):
				return add_r
			dest = "pocket"
		elif can_st:
			home.call("_append_or_merge_storage", iid, 1, dur, var_s, meta_d, db)
			dest = "storage"
		else:
			if pockets == null and home == null:
				return {"ok": false, "reason": "missing_destination_container"}
			return {"ok": false, "reason": "storage_and_pocket_full"}

	slots_d[slot_id] = {}
	exhibition["slots"] = slots_d
	return {"ok": true, "slot_id": slot_id, "kind": "item", "item_entry": entry, "dest": dest}


func clear_exhibited_design(design_id: String) -> int:
	## Cascade-clears any exhibition slot (e.g. `plaza_easel`) referencing a deleted IsleDesigns pattern.
	var clean_id := design_id.strip_edges()
	if clean_id.is_empty():
		return 0
	var slots_d: Dictionary = exhibition.get("slots", {}) as Dictionary
	var cleared := 0
	for sk in EXHIBITION_SLOTS:
		var sl: Variant = slots_d.get(sk, {})
		if sl is Dictionary:
			var sld := sl as Dictionary
			if String(sld.get("kind", "")) == "design" and String(sld.get("design_id", "")) == clean_id:
				slots_d[sk] = {}
				cleared += 1
	exhibition["slots"] = slots_d
	return cleared


func record_exhibit_admire(slot_id: String, actor: String) -> Dictionary:
	if not is_valid_exhibition_slot(slot_id):
		return {"ok": false, "reason": "invalid_exhibition_slot"}
	var slots_d: Dictionary = exhibition.get("slots", {}) as Dictionary
	var sl: Variant = slots_d.get(slot_id, {})
	if not (sl is Dictionary) or (sl as Dictionary).is_empty():
		return {"ok": false, "reason": "slot_empty"}
	var sld := (sl as Dictionary).duplicate(true)
	var seen: Array = (sld.get("reactions_seen", []) as Array).duplicate() if sld.get("reactions_seen") is Array else []
	var first_admire := not seen.has(actor)
	if first_admire:
		seen.append(actor)
		while seen.size() > 8:
			seen.remove_at(0)
		sld["reactions_seen"] = seen
		slots_d[slot_id] = sld
		exhibition["slots"] = slots_d
	return {
		"ok": true,
		"slot_id": slot_id,
		"first_admire": first_admire,
		"placard_title": String(sld.get("placard_title", "")),
		"owner": String(sld.get("owner", "")),
	}


func delete_woodcraft_sketch(sketch_id: String) -> bool:
	if _read_only_guard or sketch_id.is_empty():
		return false
	for i in range(sketches.size()):
		if String(sketches[i].get("id", "")) == sketch_id:
			sketches.remove_at(i)
			return true
	return false


func commit_sketch_save(session: Variant, entry: Dictionary, defer_disk_write: bool = true) -> Dictionary:
	## Transaction-safe sketchbook save wrapper (allocates deterministic ID via session.alloc_id and commits via session.commit_op).
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	var prepared := entry.duplicate(true)
	if session == null or not session.has_method("commit_op"):
		return save_woodcraft_sketch(prepared)
	return session.call("commit_op", "player", "woodcraft_sketch_save", func() -> Dictionary:
		if String(prepared.get("id", "")).strip_edges().is_empty() and session.has_method("alloc_id"):
			prepared["id"] = String(session.call("alloc_id", "sk"))
		return save_woodcraft_sketch(prepared)
	, "", {}, defer_disk_write) as Dictionary


func commit_sketch_delete(session: Variant, sketch_id: String, defer_disk_write: bool = true) -> Dictionary:
	## Transaction-safe sketchbook delete wrapper via session.commit_op.
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if sketch_id.is_empty():
		return {"ok": false, "reason": "invalid_sketch_id"}
	if session == null or not session.has_method("commit_op"):
		var ok_d := delete_woodcraft_sketch(sketch_id)
		return {"ok": ok_d, "id": sketch_id} if ok_d else {"ok": false, "reason": "sketch_not_found"}
	return session.call("commit_op", "player", "woodcraft_sketch_delete", func() -> Dictionary:
		var ok_d := delete_woodcraft_sketch(sketch_id)
		return {"ok": ok_d, "id": sketch_id} if ok_d else {"ok": false, "reason": "sketch_not_found"}
	, "", {}, defer_disk_write) as Dictionary


func _used_on_day(creator_id: String, day_key: int) -> int:
	var dc := daily_counts.get(creator_id, {}) as Dictionary
	var min_d := int(dc.get("min_day", -1))
	if min_d >= 0 and day_key < min_d:
		return MAX_CREATIONS_PER_DAY
	var by_d: Variant = dc.get("by_day", null)
	if by_d is Dictionary:
		return maxi(0, int((by_d as Dictionary).get(str(day_key), 0)))
	return int(dc.get("count", 0)) if int(dc.get("day_key", -1)) == day_key else 0


func get_remaining_quota(creator_id: String, day_key: int) -> int:
	if defs.size() >= MAX_DEFS_PER_ISLAND:
		return 0
	var used := _used_on_day(creator_id, day_key)
	return maxi(0, mini(MAX_CREATIONS_PER_DAY - used, MAX_DEFS_PER_ISLAND - defs.size()))


func get_creator_item_ids(creator_id: String) -> Array[String]:
	var out: Array[String] = []
	for k in defs.keys():
		var d := defs[k] as Dictionary
		if String(d.get("creator", "")) == creator_id:
			out.append(String(k))
	out.sort()
	return out


func write_blueprint_side_file(bp_hash: String, bp_dict: Dictionary) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if is_volatile or save_store == null:
		_mem_blobs[bp_hash] = bp_dict.duplicate(true)
		return {"ok": true, "volatile": true}
	# Only verified disk content enters RAM through _read_blob_local.
	return save_store.write_blob_atomic(slot_name, bp_hash, bp_dict)


func register_validated_creation(val_res: Dictionary, creator_id: String, day_key: int, bypass_daily_quota: bool = false) -> Dictionary:
	## Called INSIDE session.commit_op! Stages metadata only; runtime DB/Catalog publish happens via publish_runtime_item() AFTER commit succeeds (prevents rollback leaks!).
	var iid := String(val_res.get("item_id", ""))
	var bp_hash := String(val_res.get("bp_hash", ""))
	if iid.is_empty() or bp_hash.is_empty():
		return {"ok": false, "reason": "invalid_validation"}
	if not iid.begins_with("ugc_"):
		return {"ok": false, "reason": "invalid_ugc_id"}
	if db != null and db._static_item_ids.has(iid):
		return {"ok": false, "reason": "static_item_id_collision"}
	var used := _used_on_day(creator_id, day_key)
	if not bypass_daily_quota and used >= MAX_CREATIONS_PER_DAY:
		return {"ok": false, "reason": "daily_ugc_quota_exceeded"}
	var reused_def := false
	if defs.has(iid):
		var ex_meta := defs[iid] as Dictionary
		if String(ex_meta.get("bp_hash", "")) != bp_hash:
			return {"ok": false, "reason": "ugc_id_collision"}
		reused_def = true
	else:
		if defs.size() >= MAX_DEFS_PER_ISLAND:
			return {"ok": false, "reason": "island_ugc_cap_reached"}
		var bp_d := (val_res.get("bp", {}) as Dictionary).duplicate(true)
		_mem_blobs[bp_hash] = bp_d
		var meta_rec := {
			"id": iid,
			"name": String(val_res.get("name", iid)),
			"creator": creator_id,
			"author_name": String(val_res.get("author_name", "")),
			"co_authors": _sanitize_co_authors(val_res.get("co_authors", [])),
			"created_day": day_key,
			"place": String(val_res.get("place", "floor")),
			"fp": (val_res.get("fp", [2, 2]) as Array).duplicate(true),
			"tags": (val_res.get("tags", []) as Array).duplicate(true),
			"surface_y": float(val_res.get("surface_y", 0.0)),
			"color": String(val_res.get("color", "#C99862")),
			"bp_hash": bp_hash,
			"status": "ok",
		}
		if "arch" in meta_rec.tags or "sign" in meta_rec.tags:
			meta_rec.aabb = val_res.get("aabb", {}).duplicate(true)
		defs[iid] = meta_rec
	if not bypass_daily_quota:
		var dc := (daily_counts.get(creator_id, {}) as Dictionary).duplicate(true)
		var min_d := int(dc.get("min_day", -1))
		var by_d: Dictionary = (dc.get("by_day", {}) as Dictionary).duplicate(true)
		if by_d.is_empty() and int(dc.get("day_key", -1)) >= 0 and int(dc.get("count", 0)) > 0:
			by_d[str(int(dc["day_key"]))] = int(dc["count"])
		by_d[str(day_key)] = used + 1
		if by_d.size() > 64:
			var ks := by_d.keys()
			ks.sort_custom(func(a, b) -> bool: return int(a) < int(b))
			while by_d.size() > 64 and not ks.is_empty():
				var dropped_u := int(ks.pop_front())
				by_d.erase(str(dropped_u))
				min_d = maxi(min_d, dropped_u + 1)
		daily_counts[creator_id] = {"day_key": day_key, "count": used + 1, "min_day": min_d, "by_day": by_d}
	return {"ok": true, "item_id": iid, "deduped": reused_def}


func publish_runtime_item(iid: String) -> bool:
	if not defs.has(iid):
		return false
	return _sync_single_def_into_db_and_catalog(defs[iid] as Dictionary, false)


func _revoke_stale_runtime_items(valid_defs: Dictionary) -> void:
	var to_drop: Array[String] = []
	for k in _registered_in_catalog.keys():
		var iid := String(k)
		if not valid_defs.has(iid):
			to_drop.append(iid)
	if db != null:
		for ik in db.items.keys():
			var s_id := String(ik)
			if s_id.begins_with("ugc_") and not valid_defs.has(s_id) and not to_drop.has(s_id):
				to_drop.append(s_id)
	if catalog != null:
		for bk in catalog.blocks.keys():
			var b_id := String(bk)
			if b_id.begins_with("ugc_") and not catalog.is_builtin_block(b_id) and not valid_defs.has(b_id) and not to_drop.has(b_id):
				to_drop.append(b_id)
	for drop_id in to_drop:
		if db != null and db.has_method("unregister_runtime_item"):
			db.unregister_runtime_item(drop_id)
		if catalog != null and catalog.blocks.has(drop_id):
			catalog.blocks.erase(drop_id)
		UgcProceduralAssetBuilder.evict_block(drop_id)
		_registered_in_catalog.erase(drop_id)
		_registered_bp_hashes.erase(drop_id)


func _sync_single_def_into_db_and_catalog(rec: Dictionary, force_rebuild: bool = false) -> bool:
	var iid := String(rec.get("id", ""))
	if iid.is_empty() or not iid.begins_with("ugc_"):
		return false
	var place := String(rec.get("place", "floor"))
	var fp_arr: Array = rec.get("fp", [2, 2]) as Array
	var tags_in: Array = rec.get("tags", []) as Array
	var clean_tags: Array = []
	for tv in tags_in:
		var ts := String(tv)
		# Never attach "unsellable" (overloaded as key_item); sell_price == 0 + "ugc" guarantees zero G!
		if ts != "unsellable" and not clean_tags.has(ts):
			clean_tags.append(ts)
	if not clean_tags.has("ugc"):
		clean_tags.append("ugc")
	var item_def := {
		"name": String(rec.get("name", iid)),
		"category": "furniture",
		"stack_limit": 1,
		"sell_price": 0,
		"buy_price": 0,
		"block_id": iid,
		"fp": fp_arr.duplicate(true),
		"place": place,
		"icon": "leaf_item",
		"color": String(rec.get("color", "#C99862")),
		"tags": clean_tags,
		"ugc_creator": String(rec.get("creator", "")),
		"ugc_author_name": String(rec.get("author_name", "")),
		"ugc_co_authors": _sanitize_co_authors(rec.get("co_authors", [])),
	}
	if rec.has("aabb"):
		item_def.aabb = rec.aabb
	if float(rec.get("surface_y", 0.0)) > 0.15:
		item_def["surface_y"] = float(rec.get("surface_y", 0.0))
	if db != null:
		if not db.register_runtime_item(iid, item_def):
			return false

	var bp_hash := String(rec.get("bp_hash", ""))
	var disk_blob_present := is_volatile or save_store == null or FileAccess.file_exists(save_store.ugc_blob_path(slot_name, bp_hash))
	if not force_rebuild and disk_blob_present and catalog != null and catalog.blocks.has(iid) and not bp_hash.is_empty() and String(_registered_bp_hashes.get(iid, "")) == bp_hash:
		rec["status"] = "ok"
		return true

	var bp_loaded: Dictionary = {}
	if _mem_blobs.has(bp_hash):
		bp_loaded = (_mem_blobs[bp_hash] as Dictionary).duplicate(true)
	elif not is_volatile and save_store != null:
		var r := save_store.read_blob_verified(slot_name, bp_hash)
		if bool(r.get("ok", false)):
			bp_loaded = (r["data"] as Dictionary).duplicate(true)
			_mem_blobs[bp_hash] = bp_loaded

	if bp_loaded.is_empty():
		# Opus Fallback: Missing/corrupt side file -> quarantine into neutral crate stand-in, NEVER drop items!
		rec["status"] = "quarantined"
	else:
		rec["status"] = "ok"

	if catalog == null:
		return true
	if bp_loaded.is_empty():
		var w2 := int(fp_arr[0]) if fp_arr.size() >= 1 else 2
		var d2 := int(fp_arr[1]) if fp_arr.size() >= 2 else 2
		var hint := {
			"size": [float(w2) * 0.45, 0.80, float(d2) * 0.45],
			"mount": "wall" if place == "wall" else ("surface" if place == "surface" else "ground"),
			"tags": tags_in,
		}
		bp_loaded = _home_pkg().synthesize_guest_proxy_blueprint(iid, hint, {}, catalog)
	bp_loaded["id"] = iid
	bp_loaded["bp_hash"] = bp_hash if rec["status"] == "ok" else "__quarantined__"
	# Opus G6: NEVER pass persist_to_user=true so UGC stays strictly scoped to this save slot!
	UgcProceduralAssetBuilder.evict_block(iid)
	catalog.register_ugc_blueprint(bp_loaded, false)
	_registered_in_catalog[iid] = true
	_registered_bp_hashes[iid] = bp_hash if rec["status"] == "ok" else "__quarantined__"
	return true


func _read_blob_local(blob_hash: String) -> Dictionary:
	var clean_h := blob_hash.strip_edges().to_lower()
	if not IsleSaveScript._is_sha256_hex(clean_h):
		return {"ok": false, "reason": "bad_hash"}
	if _mem_blobs.has(clean_h):
		return {"ok": true, "data": (_mem_blobs[clean_h] as Dictionary).duplicate(true)}
	if not is_volatile and save_store != null:
		var r := save_store.read_blob_verified(slot_name, clean_h)
		if bool(r.get("ok", false)):
			var d := (r["data"] as Dictionary).duplicate(true)
			_mem_blobs[clean_h] = d
			return {"ok": true, "data": d.duplicate(true)}
		return r
	return {"ok": false, "reason": "missing"}


static func collect_referenced_blob_hashes_from_dict(ugc_m: Dictionary) -> Dictionary:
	var keep: Dictionary = {}
	IsleSaveScript._collect_ugc_registry_hashes(ugc_m, keep)
	return keep


func collect_all_referenced_blob_hashes() -> Dictionary:
	## Unified blob reference collector: covers defs[*].bp_hash AND every tabletop box's
	## manifest_hash, source_manifest_hash, sketch_bundle_hashes, layout_bundle_hashes, and stored appearance blob.
	return collect_referenced_blob_hashes_from_dict({
		"defs": defs,
		"tabletop_boxes": tabletop_boxes,
	})


func bind_blob_lifetime(session: IsleSession, miles: IsleNookMiles) -> void:
	_session_ref = weakref(session)
	_miles_ref = weakref(miles)
	session.event_bus.transaction_applied.connect(_release_retired_blobs.unbind(3))
	session.world_rolled_back.connect(_release_retired_blobs)
	session.world_imported.connect(_release_retired_blobs)


func _release_retired_blobs() -> void:
	if _retired_blobs.is_empty():
		return
	# Saved backups and exports own disk files or independent copies. Only RAM is retired here.
	var current := collect_all_referenced_blob_hashes()
	var pending: Dictionary = {}
	var miles := _miles_ref.get_ref() as IsleNookMiles if _miles_ref != null else null
	if miles != null:
		IsleSaveScript._collect_nook_miles_pending_tabletop_hashes({"pending_tabletop_gifts": miles.pending_tabletop_gifts}, pending)
	for h in _retired_blobs.keys():
		if not current.has(h):
			if pending.has(h):
				continue
			_mem_blobs.erase(h)
		_retired_blobs.erase(h)


func _publish_tabletop_meta(id: String, meta: Dictionary) -> void:
	if tabletop_boxes.has(id):
		IsleSaveScript._collect_ugc_registry_hashes({"tabletop_boxes": {id: tabletop_boxes[id]}}, _retired_blobs)
	tabletop_boxes[id] = meta
	var session := _session_ref.get_ref() as IsleSession if _session_ref != null else null
	if session == null or not session.is_in_transaction():
		_release_retired_blobs()


func _write_tabletop_blobs(blobs: Dictionary) -> Dictionary:
	for hk in blobs.keys():
		var h := String(hk).strip_edges().to_lower()
		var bv: Variant = blobs[hk]
		if not (bv is Dictionary):
			return {"ok": false, "reason": "invalid_blob_payload", "hash": h}
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	for hk in blobs.keys():
		var h := String(hk).strip_edges().to_lower()
		var wr := write_blueprint_side_file(h, blobs[hk] as Dictionary)
		if not bool(wr.get("ok", false)):
			return {"ok": false, "reason": "blob_write_failed", "hash": h, "detail": wr}
		if is_volatile or save_store == null:
			_retired_blobs[h] = true
	return {"ok": true}


func _prepare_packed_tabletop_box(box_in: Dictionary, extra_blobs: Dictionary = {}) -> Dictionary:
	var clean = _tabletop_schema().strip_runtime_fields(box_in)
	var board_v: Variant = clean.get("board", null)
	var has_inline = (board_v is Dictionary and ((board_v as Dictionary).has("inline_sketches") or (board_v as Dictionary).has("inline_instances"))) or clean.has("sketches") or clean.has("instances")
	if has_inline:
		var packed = _tabletop_schema().pack_box_to_bundles(clean)
		if not bool(packed.get("ok", false)):
			return packed
		var merged_blobs := (packed["blobs"] as Dictionary).duplicate(true)
		for ek in extra_blobs.keys():
			merged_blobs[String(ek)] = extra_blobs[ek]
		packed["blobs"] = merged_blobs
		return packed
	var val_res = _tabletop_schema().validate_box_manifest(clean, true)
	if not bool(val_res.get("ok", false)):
		return val_res
	var m_hash := String(val_res["manifest_hash"])
	var board := clean["board"] as Dictionary
	var req_blobs: Dictionary = {}
	req_blobs[m_hash] = clean.duplicate(true)
	for list_k in ["sketch_bundle_hashes", "layout_bundle_hashes"]:
		for hv in (board.get(list_k, []) as Array):
			var h := String(hv).strip_edges().to_lower()
			if extra_blobs.has(h) and extra_blobs[h] is Dictionary:
				if _tabletop_schema().byte_size(extra_blobs[h]) > _tabletop_schema().MAX_BLOB_BYTES:
					return {"ok": false, "error": "bundle_exceeds_budget", "hash": h}
				if _tabletop_schema().compute_hash(extra_blobs[h]) != h:
					return {"ok": false, "error": "bundle_hash_mismatch", "hash": h}
				req_blobs[h] = (extra_blobs[h] as Dictionary).duplicate(true)
			else:
				var loc := _read_blob_local(h)
				if not bool(loc.get("ok", false)):
					return {"ok": false, "error": "missing_bundle_blob", "hash": h}
				req_blobs[h] = loc["data"]
	return {
		"ok": true,
		"manifest": clean,
		"manifest_hash": m_hash,
		"blobs": req_blobs,
	}


static func _extract_source_manifest_hash(manifest: Dictionary, fallback_hash: String = "") -> String:
	var lin_v: Variant = manifest.get("lineage", null)
	if lin_v is Dictionary:
		var ff := String((lin_v as Dictionary).get("forked_from_hash", "")).strip_edges().to_lower()
		if IsleSaveScript._is_sha256_hex(ff):
			return ff
	var fb := fallback_hash.strip_edges().to_lower()
	if IsleSaveScript._is_sha256_hex(fb):
		return fb
	return ""


static func _strip_manifest_inline_board(manifest: Dictionary) -> Dictionary:
	var clean = _tabletop_schema().strip_runtime_fields(manifest)
	if clean.get("board") is Dictionary:
		var b := (clean["board"] as Dictionary).duplicate(true)
		b.erase("inline_sketches")
		b.erase("inline_instances")
		clean["board"] = b
	return clean


func _resolve_tabletop_parent_blob(parent_hash: String, extra_blobs: Dictionary = {}) -> Dictionary:
	var clean_h := parent_hash.strip_edges().to_lower()
	if not IsleSaveScript._is_sha256_hex(clean_h):
		return {"ok": false, "reason": "bad_hash"}
	if extra_blobs.has(clean_h) and extra_blobs[clean_h] is Dictionary:
		var d_ex := (extra_blobs[clean_h] as Dictionary).duplicate(true)
		if _tabletop_schema().compute_hash(d_ex) == clean_h:
			return {"ok": true, "data": d_ex}
	var loc := _read_blob_local(clean_h)
	if bool(loc.get("ok", false)) and loc.get("data") is Dictionary:
		return {"ok": true, "data": (loc["data"] as Dictionary).duplicate(true)}
	var st_pk = _tabletop_starter().load_tidebridge_packed()
	if bool(st_pk.get("ok", false)) and String(st_pk.get("manifest_hash", "")).strip_edges().to_lower() == clean_h:
		return {"ok": true, "data": (st_pk["manifest"] as Dictionary).duplicate(true)}
	return {"ok": false, "reason": "missing_parent_blob"}


static func _make_tabletop_box_meta(
	manifest: Dictionary,
	manifest_hash: String,
	ownership: String,
	can_edit: bool,
	day_key: int,
	source_manifest_hash: String = "",
	gifted_by_fp: String = "",
	gifted_by_name: String = "",
	appearance_blob_stored: bool = false
) -> Dictionary:
	var board := manifest["board"] as Dictionary
	var sk_arr: Array[String] = []
	for sh in (board.get("sketch_bundle_hashes", []) as Array):
		sk_arr.append(String(sh).strip_edges().to_lower())
	var ly_arr: Array[String] = []
	for lh in (board.get("layout_bundle_hashes", []) as Array):
		ly_arr.append(String(lh).strip_edges().to_lower())
	var resolved_src_h := _extract_source_manifest_hash(manifest, source_manifest_hash)
	return {
		"box_id": String(manifest["box_id"]),
		"title": String(manifest.get("title", "")),
		"summary": String(manifest.get("summary", "")),
		"box_version": maxi(1, int(manifest.get("box_version", 1))),
		"manifest_hash": manifest_hash,
		"box_version_hash": manifest_hash,
		"appearance_bp_hash": String(manifest.get("appearance_bp_hash", "")).strip_edges().to_lower(),
		"appearance_blob_stored": appearance_blob_stored,
		"sketch_bundle_hashes": sk_arr,
		"layout_bundle_hashes": ly_arr,
		"source_manifest_hash": resolved_src_h,
		"license": String(manifest.get("license", "play_only")),
		"lineage": (manifest.get("lineage", {}) as Dictionary).duplicate(true),
		"ownership": ownership,
		"can_edit": can_edit,
		"gifted_by_fp": gifted_by_fp.strip_edges(),
		"gifted_by_name": _sanitize_single_line(gifted_by_name, 24),
		"updated_day": maxi(0, day_key),
	}


func has_free_tabletop_slot() -> bool:
	var reserved := int(reserved_gift_slots.call()) if reserved_gift_slots.is_valid() else 0
	return tabletop_boxes.size() + reserved < MAX_TABLETOP_BOXES_PER_ISLAND


func register_tabletop_box(
	box_in: Dictionary,
	actor_fp: String,
	actor_name: String = "",
	day_key: int = 0,
	extra_blobs: Dictionary = {}
) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if not has_free_tabletop_slot():
		return {"ok": false, "reason": "tabletop_box_cap_reached"}
	var clean_fp := actor_fp.strip_edges()
	if clean_fp.is_empty():
		return {"ok": false, "reason": "invalid_author_fp"}

	var work = _tabletop_schema().strip_runtime_fields(box_in)
	if not (work.get("lineage") is Dictionary):
		var resolved_name := actor_name.strip_edges() if not actor_name.strip_edges().is_empty() else clean_fp
		work["lineage"] = {
			"original_author_fp": clean_fp,
			"original_author_name": resolved_name,
			"original_box_hash": "",
			"current_author_fp": clean_fp,
			"current_author_name": resolved_name,
			"forked_from_hash": "",
			"ancestors": [],
		}
	var lin := work["lineage"] as Dictionary
	if String(lin.get("current_author_fp", "")) != clean_fp:
		return {"ok": false, "reason": "author_fp_mismatch"}

	var bid := String(work.get("box_id", "")).strip_edges()
	if bid.is_empty():
		return {"ok": false, "reason": "invalid_box_id"}
	if tabletop_boxes.has(bid):
		return {"ok": false, "reason": "box_id_already_exists"}

	var prep := _prepare_packed_tabletop_box(work, extra_blobs)
	if not bool(prep.get("ok", false)):
		return {"ok": false, "reason": String(prep.get("error", "invalid_box")), "detail": prep}

	var manifest := prep["manifest"] as Dictionary
	var m_hash := String(prep["manifest_hash"])
	var blobs := prep["blobs"] as Dictionary
	var src_h := _extract_source_manifest_hash(manifest)
	if not src_h.is_empty() and not blobs.has(src_h):
		var p_res := _resolve_tabletop_parent_blob(src_h, extra_blobs)
		if bool(p_res.get("ok", false)):
			blobs[src_h] = p_res["data"]
	var app_h := String(manifest.get("appearance_bp_hash", "")).strip_edges().to_lower()
	var app_stored := IsleSaveScript._is_sha256_hex(app_h) and blobs.has(app_h)
	var wr := _write_tabletop_blobs(blobs)
	if not bool(wr.get("ok", false)):
		return wr

	_publish_tabletop_meta(bid, _make_tabletop_box_meta(manifest, m_hash, "authored", true, day_key, src_h, "", "", app_stored))
	return {"ok": true, "box_id": bid, "manifest_hash": m_hash, "blob_count": blobs.size()}


func update_tabletop_box(
	box_id: String,
	updated_box: Dictionary,
	actor_fp: String,
	day_key: int = 0,
	extra_blobs: Dictionary = {}
) -> Dictionary:
	## Strictly author-only update; non-authors CANNOT bypass copy/remix permissions!
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	var clean_id := box_id.strip_edges()
	if not tabletop_boxes.has(clean_id):
		return {"ok": false, "reason": "box_not_found"}
	var existing := tabletop_boxes[clean_id] as Dictionary
	var clean_fp := actor_fp.strip_edges()
	var ex_lin := existing.get("lineage", {}) as Dictionary
	if not bool(existing.get("can_edit", false)) or String(ex_lin.get("current_author_fp", "")) != clean_fp:
		return {"ok": false, "reason": "not_box_author"}

	var work = _tabletop_schema().strip_runtime_fields(updated_box)
	work["box_id"] = clean_id
	var next_ver := maxi(int(existing.get("box_version", 1)) + 1, int(work.get("box_version", 1)))
	work["box_version"] = next_ver
	# Preserve immutable lineage fields (original author, forked_from, ancestors)
	var new_lin := ex_lin.duplicate(true)
	if String(new_lin.get("original_box_hash", "")).is_empty():
		new_lin["original_box_hash"] = String(existing.get("manifest_hash", ""))
	work["lineage"] = new_lin
	if not String(new_lin.get("forked_from_hash", "")).is_empty():
		if String(work.get("license", "")) != "allow_remix":
			return {"ok": false, "reason": "remix_must_inherit_allow_remix"}

	var prep := _prepare_packed_tabletop_box(work, extra_blobs)
	if not bool(prep.get("ok", false)):
		return {"ok": false, "reason": String(prep.get("error", "invalid_box")), "detail": prep}

	var manifest := prep["manifest"] as Dictionary
	var m_hash := String(prep["manifest_hash"])
	var blobs := prep["blobs"] as Dictionary
	var preserved_src_h := _extract_source_manifest_hash(manifest, String(existing.get("source_manifest_hash", "")))
	if not preserved_src_h.is_empty() and not blobs.has(preserved_src_h):
		var p_res := _resolve_tabletop_parent_blob(preserved_src_h, extra_blobs)
		if bool(p_res.get("ok", false)):
			blobs[preserved_src_h] = p_res["data"]
	var app_h := String(manifest.get("appearance_bp_hash", "")).strip_edges().to_lower()
	var app_stored := bool(existing.get("appearance_blob_stored", false)) or (IsleSaveScript._is_sha256_hex(app_h) and blobs.has(app_h))
	var wr := _write_tabletop_blobs(blobs)
	if not bool(wr.get("ok", false)):
		return wr

	var updated := _make_tabletop_box_meta(
		manifest,
		m_hash,
		String(existing.get("ownership", "authored")),
		true,
		day_key,
		preserved_src_h,
		String(existing.get("gifted_by_fp", "")),
		String(existing.get("gifted_by_name", "")),
		app_stored
	)
	_publish_tabletop_meta(clean_id, updated)
	return {"ok": true, "box_id": clean_id, "box_version": next_ver, "manifest_hash": m_hash}


func copy_tabletop_box(
	src_box_id_or_manifest: Variant,
	new_box_id: String,
	actor_fp: String,
	day_key: int = 0,
	src_blobs: Dictionary = {}
) -> Dictionary:
	## Copies an `allow_copy` or `allow_remix` box while strictly preserving original lineage & license (never upgrades license!).
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if not has_free_tabletop_slot():
		return {"ok": false, "reason": "tabletop_box_cap_reached"}
	var clean_new_id := new_box_id.strip_edges()
	if clean_new_id.is_empty() or tabletop_boxes.has(clean_new_id):
		return {"ok": false, "reason": "invalid_or_existing_box_id"}

	var src_manifest: Dictionary = {}
	var src_meta: Dictionary = {}
	var pool_blobs: Dictionary = src_blobs.duplicate(true)
	if src_box_id_or_manifest is String:
		var loaded := get_tabletop_box_bundle_set(String(src_box_id_or_manifest))
		if not bool(loaded.get("ok", false)):
			return {"ok": false, "reason": "source_box_not_found", "detail": loaded}
		src_manifest = (loaded["manifest"] as Dictionary).duplicate(true)
		src_meta = (loaded.get("meta", {}) as Dictionary).duplicate(true)
		for bk in (loaded["blobs"] as Dictionary).keys():
			pool_blobs[String(bk)] = (loaded["blobs"] as Dictionary)[bk]
	elif src_box_id_or_manifest is Dictionary:
		src_manifest = (src_box_id_or_manifest as Dictionary).duplicate(true)
	else:
		return {"ok": false, "reason": "invalid_source"}

	var copy_r = _tabletop_schema().make_copy_manifest(src_manifest)
	if not bool(copy_r.get("ok", false)):
		return {"ok": false, "reason": String(copy_r.get("error", "copy_forbidden"))}

	var copy_manifest := copy_r["manifest"] as Dictionary
	var prep := _prepare_packed_tabletop_box(copy_manifest, pool_blobs)
	if not bool(prep.get("ok", false)):
		return {"ok": false, "reason": String(prep.get("error", "invalid_copy_blobs")), "detail": prep}

	var sealed := prep["manifest"] as Dictionary
	var m_hash := String(prep["manifest_hash"])
	var blobs := prep["blobs"] as Dictionary
	var preserved_src_h := _extract_source_manifest_hash(sealed, String(src_meta.get("source_manifest_hash", "")))
	if not preserved_src_h.is_empty() and not blobs.has(preserved_src_h):
		var p_res := _resolve_tabletop_parent_blob(preserved_src_h, pool_blobs)
		if bool(p_res.get("ok", false)):
			blobs[preserved_src_h] = p_res["data"]
	var app_h := String(sealed.get("appearance_bp_hash", "")).strip_edges().to_lower()
	var app_stored := IsleSaveScript._is_sha256_hex(app_h) and pool_blobs.has(app_h)
	if app_stored:
		blobs[app_h] = pool_blobs[app_h]
	var wr := _write_tabletop_blobs(blobs)
	if not bool(wr.get("ok", false)):
		return wr

	var lin := sealed["lineage"] as Dictionary
	var is_same_author := (not actor_fp.strip_edges().is_empty()) and (String(lin.get("current_author_fp", "")) == actor_fp.strip_edges())
	var meta := _make_tabletop_box_meta(sealed, m_hash, "copied", is_same_author, day_key, preserved_src_h, "", "", app_stored)
	meta["box_id"] = clean_new_id
	_publish_tabletop_meta(clean_new_id, meta)
	return {"ok": true, "box_id": clean_new_id, "manifest_hash": m_hash, "license": String(sealed["license"]), "can_edit": is_same_author}


func remix_tabletop_box(
	parent_box_id_or_manifest: Variant,
	remixed_box: Dictionary,
	remixer_fp: String,
	remixer_name: String,
	day_key: int = 0,
	parent_blobs: Dictionary = {},
	extra_blobs: Dictionary = {}
) -> Dictionary:
	## Creates a derivative remix strictly enforcing `allow_remix` inheritance and immutable ancestor attribution!
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if not has_free_tabletop_slot():
		return {"ok": false, "reason": "tabletop_box_cap_reached"}

	var parent_manifest: Dictionary = {}
	var merged_blobs: Dictionary = parent_blobs.duplicate(true)
	if parent_box_id_or_manifest is String:
		var loaded := get_tabletop_box_bundle_set(String(parent_box_id_or_manifest))
		if not bool(loaded.get("ok", false)):
			return {"ok": false, "reason": "parent_box_not_found", "detail": loaded}
		parent_manifest = (loaded["manifest"] as Dictionary).duplicate(true)
		for bk in (loaded["blobs"] as Dictionary).keys():
			merged_blobs[String(bk)] = (loaded["blobs"] as Dictionary)[bk]
	elif parent_box_id_or_manifest is Dictionary:
		parent_manifest = (parent_box_id_or_manifest as Dictionary).duplicate(true)
	else:
		return {"ok": false, "reason": "invalid_parent"}
	for ek in extra_blobs.keys():
		merged_blobs[String(ek)] = extra_blobs[ek]

	var prep := _prepare_packed_tabletop_box(remixed_box, merged_blobs)
	if not bool(prep.get("ok", false)):
		return {"ok": false, "reason": String(prep.get("error", "invalid_remix_box")), "detail": prep}

	var child_manifest := prep["manifest"] as Dictionary
	var lin_chk = _tabletop_schema().validate_remix_lineage(parent_manifest, child_manifest, remixer_fp, remixer_name)
	if not bool(lin_chk.get("ok", false)):
		return {"ok": false, "reason": String(lin_chk.get("error", "invalid_remix_lineage")), "detail": lin_chk}

	var child_id := String(child_manifest["box_id"]).strip_edges()
	if tabletop_boxes.has(child_id):
		return {"ok": false, "reason": "box_id_already_exists"}

	var m_hash := String(prep["manifest_hash"])
	var parent_hash := String(lin_chk["parent_hash"]).strip_edges().to_lower()
	var blobs := prep["blobs"] as Dictionary
	var clean_parent_manifest := _strip_manifest_inline_board(parent_manifest)
	if IsleSaveScript._is_sha256_hex(parent_hash):
		if _tabletop_schema().compute_hash(clean_parent_manifest) == parent_hash:
			blobs[parent_hash] = clean_parent_manifest
		else:
			var p_res := _resolve_tabletop_parent_blob(parent_hash, merged_blobs)
			if bool(p_res.get("ok", false)):
				blobs[parent_hash] = p_res["data"]
	var app_h := String(child_manifest.get("appearance_bp_hash", "")).strip_edges().to_lower()
	var app_stored := IsleSaveScript._is_sha256_hex(app_h) and merged_blobs.has(app_h)
	if app_stored:
		blobs[app_h] = merged_blobs[app_h]
	var wr := _write_tabletop_blobs(blobs)
	if not bool(wr.get("ok", false)):
		return wr

	_publish_tabletop_meta(child_id, _make_tabletop_box_meta(child_manifest, m_hash, "remixed", true, day_key, parent_hash, "", "", app_stored))
	return {
		"ok": true,
		"box_id": child_id,
		"manifest_hash": m_hash,
		"parent_hash": parent_hash,
		"source_manifest_hash": parent_hash,
		"ancestor_depth": int(lin_chk["ancestor_depth"]),
	}


func receive_gifted_tabletop_box(
	manifest_in: Dictionary,
	blobs_in: Dictionary,
	giver_fp: String,
	giver_name: String = "",
	local_box_id_override: String = "",
	day_key: int = 0
) -> Dictionary:
	## Receives a gifted tabletop box across saves/peers:
	## - Strictly preserves original lineage, box_version, and license.
	## - NEVER writes giver as author and NEVER grants edit permission (`can_edit: false`).
	## - Verifies & persists manifest + all sketch/layout bundles + remix parent blob atomically into this slot's ugc/ store.
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if tabletop_boxes.size() >= MAX_TABLETOP_BOXES_PER_ISLAND:
		return {"ok": false, "reason": "tabletop_box_cap_reached"}

	var clean_manifest = _tabletop_schema().strip_runtime_fields(manifest_in)
	var prep := _prepare_packed_tabletop_box(clean_manifest, blobs_in)
	if not bool(prep.get("ok", false)):
		return {"ok": false, "reason": String(prep.get("error", "invalid_gifted_box")), "detail": prep}

	var sealed := prep["manifest"] as Dictionary
	var m_hash := String(prep["manifest_hash"])
	var blobs := prep["blobs"] as Dictionary
	var preserved_src_h := _extract_source_manifest_hash(sealed)
	if not preserved_src_h.is_empty() and not blobs.has(preserved_src_h):
		var p_res := _resolve_tabletop_parent_blob(preserved_src_h, blobs_in)
		if bool(p_res.get("ok", false)):
			blobs[preserved_src_h] = p_res["data"]
	var app_h := String(sealed.get("appearance_bp_hash", "")).strip_edges().to_lower()
	var app_stored = IsleSaveScript._is_sha256_hex(app_h) and blobs_in.has(app_h) and (blobs_in[app_h] is Dictionary) and _tabletop_schema().compute_hash(blobs_in[app_h]) == app_h
	if app_stored:
		blobs[app_h] = (blobs_in[app_h] as Dictionary).duplicate(true)

	# Verify full re-assembly succeeds before committing!
	var asm_chk = _tabletop_schema().assemble_box_from_bundles(sealed, blobs)
	if not bool(asm_chk.get("ok", false)):
		return {"ok": false, "reason": String(asm_chk.get("error", "gift_assembly_failed")), "detail": asm_chk}

	var wr := _write_tabletop_blobs(blobs)
	if not bool(wr.get("ok", false)):
		return wr

	var local_id := local_box_id_override.strip_edges()
	if local_id.is_empty():
		local_id = String(sealed["box_id"])
		if tabletop_boxes.has(local_id):
			local_id = "%s_gift_%s" % [local_id, m_hash.substr(0, 6)]
	var meta := _make_tabletop_box_meta(sealed, m_hash, "gifted", false, day_key, preserved_src_h, giver_fp, giver_name, app_stored)
	meta["box_id"] = local_id
	meta["physical_transferred"] = false
	_publish_tabletop_meta(local_id, meta)
	return {
		"ok": true,
		"box_id": local_id,
		"manifest_hash": m_hash,
		"source_manifest_hash": preserved_src_h,
		"blob_count": blobs.size(),
		"license": String(sealed["license"]),
		"can_edit": false,
		"original_author_fp": String((sealed["lineage"] as Dictionary).get("original_author_fp", "")),
	}


func mark_tabletop_box_gifted_out(box_id: String) -> bool:
	var clean_id := box_id.strip_edges()
	if clean_id.is_empty() or not tabletop_boxes.has(clean_id):
		return false
	var meta := (tabletop_boxes[clean_id] as Dictionary).duplicate(true)
	meta["physical_transferred"] = true
	tabletop_boxes[clean_id] = meta
	return true


func ensure_starter_tidebridge_box(day_key: int = 0) -> Dictionary:
	## Idempotently installs the built-in 《潮桥湾》 starter tabletop box + all woodcraft bundles into this slot.
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	var packed = _tabletop_starter().load_tidebridge_packed()
	if not bool(packed.get("ok", false)):
		return {"ok": false, "reason": String(packed.get("error", "starter_load_failed"))}
	var manifest := packed["manifest"] as Dictionary
	var m_hash := String(packed["manifest_hash"])
	var bid := String(manifest["box_id"])
	var blobs := (packed["blobs"] as Dictionary).duplicate(true)
	var app_bp = _tabletop_starter().build_tidebridge_appearance_blueprint()
	var app_h = _tabletop_schema().compute_hash(app_bp)
	blobs[app_h] = app_bp

	var already := tabletop_boxes.has(bid) and String((tabletop_boxes[bid] as Dictionary).get("manifest_hash", "")) == m_hash
	var wr := _write_tabletop_blobs(blobs)
	if not bool(wr.get("ok", false)):
		return wr
	var meta := tabletop_boxes[bid] as Dictionary if already else _make_tabletop_box_meta(manifest, m_hash, "builtin", false, day_key, "", "", "", true)
	_publish_tabletop_meta(bid, meta)
	return {
		"ok": true,
		"box_id": bid,
		"manifest_hash": m_hash,
		"already_present": already,
		"blob_count": blobs.size(),
	}


func get_tabletop_box_bundle_set(box_id: String) -> Dictionary:
	var clean_id := box_id.strip_edges()
	if not tabletop_boxes.has(clean_id):
		return {"ok": false, "reason": "box_not_found"}
	var meta := (tabletop_boxes[clean_id] as Dictionary).duplicate(true)
	var m_hash := String(meta.get("manifest_hash", "")).strip_edges().to_lower()
	var m_res := _read_blob_local(m_hash)
	if not bool(m_res.get("ok", false)):
		return {"ok": false, "reason": "missing_manifest_blob", "hash": m_hash}
	var manifest := m_res["data"] as Dictionary
	var blobs: Dictionary = {}
	blobs[m_hash] = manifest.duplicate(true)

	var board := manifest.get("board", {}) as Dictionary
	for list_k in ["sketch_bundle_hashes", "layout_bundle_hashes"]:
		for hv in (board.get(list_k, []) as Array):
			var h := String(hv).strip_edges().to_lower()
			var br := _read_blob_local(h)
			if not bool(br.get("ok", false)):
				return {"ok": false, "reason": "missing_bundle_blob", "hash": h}
			blobs[h] = br["data"]
	if bool(meta.get("appearance_blob_stored", false)):
		var app_h := String(meta.get("appearance_bp_hash", "")).strip_edges().to_lower()
		if IsleSaveScript._is_sha256_hex(app_h):
			var ar := _read_blob_local(app_h)
			if bool(ar.get("ok", false)):
				blobs[app_h] = ar["data"]
	var src_h := _extract_source_manifest_hash(manifest, String(meta.get("source_manifest_hash", "")))
	if not src_h.is_empty():
		meta["source_manifest_hash"] = src_h
		var p_res := _resolve_tabletop_parent_blob(src_h)
		if bool(p_res.get("ok", false)):
			blobs[src_h] = p_res["data"]

	var asm = _tabletop_schema().assemble_box_from_bundles(manifest, blobs)
	if not bool(asm.get("ok", false)):
		return {"ok": false, "reason": String(asm.get("error", "assembly_failed")), "detail": asm}

	return {
		"ok": true,
		"box_id": clean_id,
		"meta": meta,
		"manifest": manifest,
		"manifest_hash": m_hash,
		"source_manifest_hash": src_h,
		"blobs": blobs,
		"assembled_box": asm["box"],
		"sketches": asm["sketches"],
		"instances": asm["instances"],
	}


func list_tabletop_boxes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ks := tabletop_boxes.keys()
	ks.sort()
	for k in ks:
		out.append((tabletop_boxes[k] as Dictionary).duplicate(true))
	return out


func get_tabletop_box_meta(box_id: String) -> Dictionary:
	var clean_id := box_id.strip_edges()
	if not tabletop_boxes.has(clean_id):
		return {}
	return (tabletop_boxes[clean_id] as Dictionary).duplicate(true)


func get_tabletop_box_play_view(box_id: String, viewer_fp: String = "") -> Dictionary:
	var loaded := get_tabletop_box_bundle_set(box_id)
	if not bool(loaded.get("ok", false)):
		return loaded
	var play_box = _tabletop_schema().strip_edit_source_for_play(loaded["assembled_box"] as Dictionary, viewer_fp)
	var meta := loaded["meta"] as Dictionary
	if not bool(meta.get("can_edit", false)):
		play_box["can_edit"] = false
		if play_box.get("permissions") is Dictionary:
			(play_box["permissions"] as Dictionary)["can_edit"] = false
	return {"ok": true, "box": play_box, "meta": meta}


static func tabletop_box_item_id(box_id: String) -> String:
	var raw := box_id.strip_edges().to_lower()
	var out := ""
	for i in range(raw.length()):
		var c := raw.unicode_at(i)
		var ok := (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95
		out += raw.substr(i, 1) if ok else "_"
		if out.length() >= 44:
			break
	if out.is_empty():
		out = "box"
	return "ugc_tt_" + out


func find_tabletop_box_id_by_item_id(item_id: String) -> String:
	var clean_iid := item_id.strip_edges().to_lower()
	if not clean_iid.begins_with("ugc_tt_"):
		return ""
	for bid_k in tabletop_boxes.keys():
		var bid := String(bid_k)
		if tabletop_box_item_id(bid) == clean_iid:
			return bid
	return ""


func ensure_tabletop_box_runtime_item(box_id: String) -> String:
	## Materializes a 0G placeable/giftable runtime furniture item (`ugc_tt_<box_id>`)
	## for a registered tabletop box WITHOUT mutating `defs` or legacy save format.
	var clean_id := box_id.strip_edges()
	if not tabletop_boxes.has(clean_id):
		return ""
	var meta := tabletop_boxes[clean_id] as Dictionary
	var iid := tabletop_box_item_id(clean_id)
	var title := String(meta.get("title", clean_id)).strip_edges()
	if title.is_empty():
		title = "桌游盒"
	var lin: Dictionary = meta.get("lineage", {}) as Dictionary if meta.get("lineage") is Dictionary else {}
	var item_def := {
		"name": title,
		"category": "furniture",
		"stack_limit": 1,
		"sell_price": 0,
		"buy_price": 0,
		"block_id": iid,
		"fp": [2, 2],
		"place": "surface",
		"icon": "book",
		"color": "#C99862",
		"tags": ["furniture", "tabletop_box"],
		"tabletop_box_id": clean_id,
		"ugc_author_name": String(lin.get("original_author_name", "")),
	}
	if db != null:
		db.register_runtime_item(iid, item_def)

	if catalog != null:
		var app_h := String(meta.get("appearance_bp_hash", "")).strip_edges().to_lower()
		var bp_dict: Dictionary = {}
		if IsleSaveScript._is_sha256_hex(app_h):
			var br := _read_blob_local(app_h)
			if bool(br.get("ok", false)) and br["data"] is Dictionary:
				bp_dict = (br["data"] as Dictionary).duplicate(true)
		if bp_dict.is_empty() or not bp_dict.has("primitives"):
			bp_dict = _tabletop_starter().build_tidebridge_appearance_blueprint()
		bp_dict["id"] = iid
		bp_dict["name"] = title
		if not app_h.is_empty():
			bp_dict["bp_hash"] = app_h
		UgcProceduralAssetBuilder.evict_block(iid)
		catalog.register_ugc_blueprint(bp_dict, false)
		_registered_in_catalog[iid] = true
		_registered_bp_hashes[iid] = app_h if not app_h.is_empty() else String(meta.get("manifest_hash", ""))
	return iid


func sync_all_to_runtime(allow_sweep: bool = false) -> void:
	var valid_runtime := defs.duplicate(false)
	for bid_k in tabletop_boxes.keys():
		valid_runtime[tabletop_box_item_id(String(bid_k))] = true
	_revoke_stale_runtime_items(valid_runtime)
	for k in defs.keys():
		_sync_single_def_into_db_and_catalog(defs[k] as Dictionary, false)
	for bid_k2 in tabletop_boxes.keys():
		ensure_tabletop_box_runtime_item(String(bid_k2))
	if allow_sweep and not _read_only_guard and not is_volatile and save_store != null:
		var keep := collect_all_referenced_blob_hashes()
		save_store.sweep_orphan_ugc_blobs(slot_name, keep)


func _has_nondefault_exhibition() -> bool:
	if not String(exhibition.get("season_key", "")).is_empty():
		return true
	if not (exhibition.get("stamped_seasons", []) as Array).is_empty():
		return true
	var slots_d: Dictionary = exhibition.get("slots", {}) as Dictionary
	for sk in EXHIBITION_SLOTS:
		var sv: Variant = slots_d.get(sk, {})
		if sv is Dictionary and not (sv as Dictionary).is_empty():
			return true
	return false


func to_dict() -> Dictionary:
	var out := {
		"_v": 1,
		"defs": defs.duplicate(true),
		"daily": daily_counts.duplicate(true),
	}
	if sketch_cap != MAX_SKETCHES_PER_ISLAND:
		out["sketch_cap"] = sketch_cap
	if not sketches.is_empty():
		out["sketches"] = sketches.duplicate(true)
	if _has_nondefault_exhibition():
		out["exhibition"] = exhibition.duplicate(true)
	if not tabletop_boxes.is_empty():
		out["tabletop_boxes"] = tabletop_boxes.duplicate(true)
	return out


func from_dict(d: Dictionary) -> void:
	if is_volatile or save_store == null:
		_retired_blobs.merge(collect_all_referenced_blob_hashes())
	defs.clear()
	daily_counts.clear()
	sketch_cap = MAX_SKETCHES_PER_ISLAND
	sketches.clear()
	exhibition = _default_exhibition_dict()
	tabletop_boxes.clear()
	_import_errors.clear()
	if d.has("sketch_cap"):
		var raw_cap: Variant = d["sketch_cap"]
		var cap_ok: bool = (raw_cap is int) or (raw_cap is float and is_finite(float(raw_cap)) and float(raw_cap) == floor(float(raw_cap)))
		if not cap_ok:
			_import_errors.append("invalid_sketch_cap_type")
		else:
			var cap_i := int(raw_cap)
			if cap_i in [MAX_SKETCHES_PER_ISLAND, MAX_SKETCHES_EXPANDED]:
				sketch_cap = cap_i
			else:
				_import_errors.append("invalid_sketch_cap_value")
	var d_in: Variant = d.get("defs", {})
	if d_in is Dictionary:
		for k in (d_in as Dictionary).keys():
			var v: Variant = (d_in as Dictionary)[k]
			if v is Dictionary:
				var rec := (v as Dictionary).duplicate(true)
				rec["id"] = String(k)
				defs[String(k)] = rec
	var dc_in: Variant = d.get("daily", {})
	if dc_in is Dictionary:
		for k in (dc_in as Dictionary).keys():
			var v: Variant = (dc_in as Dictionary)[k]
			if v is Dictionary:
				var vd := v as Dictionary
				var by_d: Dictionary = {}
				if vd.get("by_day") is Dictionary:
					for dk_s in (vd["by_day"] as Dictionary).keys():
						by_d[String(dk_s)] = maxi(0, int((vd["by_day"] as Dictionary)[dk_s]))
				var dk_l := int(vd.get("day_key", -1))
				var cnt_l := maxi(0, int(vd.get("count", 0)))
				if by_d.is_empty() and dk_l >= 0 and cnt_l > 0:
					by_d[str(dk_l)] = cnt_l
				var min_d_l := int(vd.get("min_day", -1))
				daily_counts[String(k)] = {"day_key": dk_l, "count": cnt_l, "min_day": min_d_l, "by_day": by_d}
	var sk_in: Variant = d.get("sketches", [])
	if sk_in is Array:
		for sv in (sk_in as Array):
			if sketches.size() >= sketch_cap:
				break
			if sv is Dictionary:
				var sd := sv as Dictionary
				var rle_s := String(sd.get("rle", "")).strip_edges()
				if rle_s.is_empty() or rle_s.length() > 3600:
					continue
				var sid := _sanitize_single_line(String(sd.get("id", "")), 32)
				if sid.is_empty():
					sid = "sk_%d" % sketches.size()
				var auth_s := String(sd.get("author", "player")).strip_edges()
				if not VALID_SKETCH_AUTHORS.has(auth_s):
					auth_s = "player"
				var parent_s := _sanitize_single_line(String(sd.get("parent_sketch_id", "")), 32)
				var status_s := String(sd.get("status", "proposed_revision" if not parent_s.is_empty() else "wip")).strip_edges()
				if not VALID_SKETCH_STATUSES.has(status_s):
					status_s = "wip"
				sketches.append({
					"id": sid,
					"name": _sanitize_single_line(String(sd.get("name", "木工图纸")), 16),
					"dim": _woodcraft_canvas_dim(int(sd.get("dim", 8))),
					"mount_mode": "wall" if String(sd.get("mount_mode", "ground")) == "wall" else "ground",
					"rle": rle_s,
					"flower_id": _sanitize_single_line(String(sd.get("flower_id", "")), 40),
					"updated_day": maxi(0, int(sd.get("updated_day", 0))),
					"rev": maxi(1, int(sd.get("rev", 1))),
					"author": auth_s,
					"co_authors": _sanitize_co_authors(sd.get("co_authors", [])),
					"parent_sketch_id": parent_s,
					"status": status_s,
					"critique_notes": _sanitize_critique_notes(sd.get("critique_notes", [])),
				})
	elif d.has("sketches"):
		_import_errors.append("invalid_sketches_type")
	if d.has("exhibition"):
		var ex_v: Variant = d["exhibition"]
		if ex_v is Dictionary:
			var ex_d := ex_v as Dictionary
			exhibition["season_key"] = _sanitize_single_line(String(ex_d.get("season_key", "")), 24)
			exhibition["theme_id"] = _sanitize_single_line(String(ex_d.get("theme_id", "")), 40)
			var st_in: Variant = ex_d.get("stamped_seasons", [])
			var st_clean: Array = []
			if st_in is Array:
				for sv2 in (st_in as Array):
					var ss := _sanitize_single_line(String(sv2), 24)
					if not ss.is_empty() and not st_clean.has(ss) and st_clean.size() < MAX_EXHIBITION_STAMPED_SEASONS:
						st_clean.append(ss)
			elif ex_d.has("stamped_seasons"):
				_import_errors.append("invalid_exhibition_stamped_seasons")
			exhibition["stamped_seasons"] = st_clean
			var slots_in: Variant = ex_d.get("slots", {})
			var slots_clean: Dictionary = {
				"exhibit_plinth_0": {},
				"exhibit_plinth_1": {},
				"plaza_easel": {},
			}
			if slots_in is Dictionary:
				var sl_dict := slots_in as Dictionary
				for sk_k in sl_dict.keys():
					var sk_s := String(sk_k)
					if not is_valid_exhibition_slot(sk_s):
						_import_errors.append("invalid_exhibition_slot_%s" % sk_s)
						continue
					var entry_v: Variant = sl_dict[sk_k]
					if entry_v is Dictionary:
						var ed := entry_v as Dictionary
						if not ed.is_empty():
							slots_clean[sk_s] = ed.duplicate(true)
					else:
						_import_errors.append("invalid_exhibition_slot_entry_%s" % sk_s)
			elif ex_d.has("slots"):
				_import_errors.append("invalid_exhibition_slots_type")
			exhibition["slots"] = slots_clean
		else:
			_import_errors.append("invalid_exhibition_type")
	if d.has("tabletop_boxes"):
		var tb_v: Variant = d["tabletop_boxes"]
		if tb_v is Dictionary:
			for tb_k in (tb_v as Dictionary).keys():
				if tabletop_boxes.size() >= MAX_TABLETOP_BOXES_PER_ISLAND:
					break
				var tb_entry_v: Variant = (tb_v as Dictionary)[tb_k]
				if tb_entry_v is Dictionary:
					var rec := (tb_entry_v as Dictionary).duplicate(true)
					rec["box_id"] = String(tb_k)
					tabletop_boxes[String(tb_k)] = rec
				else:
					_import_errors.append("invalid_tabletop_box_entry")
		else:
			_import_errors.append("invalid_tabletop_boxes_type")
	if not is_volatile and save_store != null:
		_mem_blobs.clear()
	elif _session_ref == null:
		_release_retired_blobs()
	# Bound sessions restore pending gifts after the registry. Wait for the root signal.
	# Register validated boxes before pockets sanitize unknown item IDs on load or rollback.
	if validate_state().is_empty():
		sync_all_to_runtime(false)
	else:
		_revoke_stale_runtime_items(defs)


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if defs.size() > MAX_DEFS_PER_ISLAND:
		errs.append("ugc_defs_exceed_cap")
	for k in defs.keys():
		if not String(k).begins_with("ugc_"):
			errs.append("invalid_ugc_id")
			break
	if not (sketch_cap in [MAX_SKETCHES_PER_ISLAND, MAX_SKETCHES_EXPANDED]):
		errs.append("invalid_sketch_cap")
	if sketches.size() > sketch_cap:
		errs.append("ugc_sketches_exceed_cap")
	var child_counts: Dictionary = {}
	for sk in sketches:
		if int(sk.get("rev", 0)) < 1:
			errs.append("invalid_sketch_rev")
			break
		var st_s := String(sk.get("status", "wip"))
		if not VALID_SKETCH_STATUSES.has(st_s):
			errs.append("invalid_sketch_status")
			break
		var cn_v: Variant = sk.get("critique_notes", [])
		if not (cn_v is Array) or (cn_v as Array).size() > MAX_SKETCH_CRITIQUE_NOTES:
			errs.append("sketch_critique_notes_exceed_cap")
			break
		var pid := String(sk.get("parent_sketch_id", ""))
		if not pid.is_empty():
			child_counts[pid] = int(child_counts.get(pid, 0)) + 1
			if int(child_counts[pid]) > MAX_CHILD_REVISIONS_PER_PARENT:
				errs.append("sketch_child_revisions_exceed_cap")
				break
	if exhibition is Dictionary:
		var slots_v: Variant = exhibition.get("slots", {})
		if slots_v is Dictionary:
			for sk_k in (slots_v as Dictionary).keys():
				var sk_s := String(sk_k)
				if not is_valid_exhibition_slot(sk_s):
					errs.append("invalid_exhibition_slot")
					break
				var sl_v: Variant = (slots_v as Dictionary)[sk_k]
				if not (sl_v is Dictionary):
					errs.append("invalid_exhibition_slot_entry")
					break
				var sl_d := sl_v as Dictionary
				if sl_d.is_empty():
					continue
				var ek := String(sl_d.get("kind", ""))
				if ek == "item":
					var ie_v: Variant = sl_d.get("item_entry", null)
					if not (ie_v is Dictionary) or String((ie_v as Dictionary).get("id", "")).is_empty():
						errs.append("invalid_exhibition_item_entry")
						break
				elif ek == "design":
					if String(sl_d.get("design_id", "")).is_empty():
						errs.append("invalid_exhibition_design_id")
						break
				else:
					errs.append("invalid_exhibition_kind")
					break
		else:
			errs.append("invalid_exhibition_slots")
		var st_s_v: Variant = exhibition.get("stamped_seasons", [])
		if not (st_s_v is Array) or (st_s_v as Array).size() > MAX_EXHIBITION_STAMPED_SEASONS:
			errs.append("exhibition_stamped_seasons_exceed_cap")
	else:
		errs.append("invalid_exhibition_state")
	if tabletop_boxes.size() > MAX_TABLETOP_BOXES_PER_ISLAND:
		errs.append("tabletop_boxes_exceed_cap")
	for tb_k in tabletop_boxes.keys():
		var tb_v: Variant = tabletop_boxes[tb_k]
		if not (tb_v is Dictionary):
			errs.append("invalid_tabletop_box_record")
			break
		var tbd := tb_v as Dictionary
		var mh := String(tbd.get("manifest_hash", "")).strip_edges().to_lower()
		if not IsleSaveScript._is_sha256_hex(mh):
			errs.append("invalid_tabletop_manifest_hash")
			break
		var lic := String(tbd.get("license", ""))
		if not (lic in _tabletop_schema().LICENSES):
			errs.append("invalid_tabletop_license")
			break
	return errs
