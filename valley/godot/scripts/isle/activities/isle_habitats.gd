extends RefCounted
class_name IsleHabitats
## Living Multi-Creature Aquariums & Terrariums Engine (G5 — IsleSave v8 Meta-Embedded):
##   - Zero new save modules, zero new modals!
##   - Operates strictly on embedded `meta` inside `home.rooms[rid].items[i].meta`
##     or outdoor `tile_map.placements[pid].meta`:
##     {
##       "habitat_kind": "aquarium" | "terrarium" | "koi_basin" | "cooler" | "cage",
##       "habitat_cap": int,
##       "occupants": [{"id": String, "variant": String, "meta": Dictionary}],
##       "scape": {"flora": String, "hardscape": String, "lighting": String},
##       "activity_pct": int,     # 25..100
##       "cleanliness_pct": int,  # 20..100
##     }
##   - Capacity-only cohabitation (ZERO salinity/predator exclusions!)
##   - Active-runtime-only gentle drift floored at activity_pct >= 25, cleanliness_pct >= 20
##     (NEVER offline decay, NEVER dies!)

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")

const VALID_HABITAT_KINDS: PackedStringArray = [
	"aquarium",
	"terrarium",
	"koi_basin",
	"cooler",
	"cage",
]

const HABITAT_SPECS: Dictionary = {
	"furn_aquarium_tabletop": {"habitat_kind": "aquarium", "habitat_cap": 3, "allowed": ["fish", "sea"]},
	"furn_aquarium_panorama": {"habitat_kind": "aquarium", "habitat_cap": 6, "allowed": ["fish", "sea"]},
	"furn_terrarium_dome": {"habitat_kind": "terrarium", "habitat_cap": 3, "allowed": ["bug"]},
	"furn_terrarium_conservatory": {"habitat_kind": "terrarium", "habitat_cap": 6, "allowed": ["bug"]},
	"furn_outdoor_koi_basin": {"habitat_kind": "koi_basin", "habitat_cap": 4, "allowed": ["fish", "sea"]},
	"furn_fish_cooler": {"habitat_kind": "cooler", "habitat_cap": 2, "allowed": ["fish", "sea"]},
	"furn_artisanal_bug_cage": {"habitat_kind": "cage", "habitat_cap": 2, "allowed": ["bug"]},
}

const ALLOWED_BY_KIND: Dictionary = {
	"aquarium": ["fish", "sea"],
	"koi_basin": ["fish", "sea"],
	"cooler": ["fish", "sea"],
	"terrarium": ["bug"],
	"cage": ["bug"],
}

const FLORA_OPTIONS: PackedStringArray = [
	"none",
	"sea_wakame_kelp",
	"sea_grapes",
	"pond_lotus",
	"fern_moss",
	"clover_tuft",
]

const HARDSCAPE_OPTIONS: PackedStringArray = [
	"none",
	"forage_driftwood",
	"forage_river_pebble",
	"coral_arch",
	"moss_stone",
	"bamboo_hollow",
]

const LIGHTING_OPTIONS: PackedStringArray = [
	"warm_amber",
	"daylight_clear",
	"moon_soft",
	"off",
]

const ACTIVITY_FLOOR: int = 25
const CLEANLINESS_FLOOR: int = 20
# Gentle active-runtime decay rates: ~4 pts/hr activity (1 pt / 900s), ~3 pts/hr cleanliness (1 pt / 1200s)
const ACTIVITY_STEP_SEC: int = 900
const CLEANLINESS_STEP_SEC: int = 1200


static func _infer_critter_category(item_id: String, db: IsleContentDBScript = null) -> String:
	if item_id.is_empty():
		return ""
	if db != null and db.has_item(item_id):
		var cat := db.get_item_category(item_id)
		if cat in ["fish", "bug", "sea"]:
			return cat
	if item_id.begins_with("fish_"):
		return "fish"
	if item_id.begins_with("bug_"):
		return "bug"
	if item_id.begins_with("sea_"):
		return "sea"
	return ""


static func is_enclosure_item(item_id: String, db: IsleContentDBScript = null) -> bool:
	if HABITAT_SPECS.has(item_id):
		return true
	if db != null and db.has_item(item_id):
		var def := db.get_item(item_id)
		var hk := String(def.get("habitat_kind", "")).strip_edges().to_lower()
		return VALID_HABITAT_KINDS.has(hk)
	return false


static func get_habitat_spec(item_id: String, db: IsleContentDBScript = null) -> Dictionary:
	## Resolves habitat kind, capacity, and allowed critter categories for an enclosure or single auto-wrapped critter.
	if HABITAT_SPECS.has(item_id):
		var sp: Dictionary = HABITAT_SPECS[item_id] as Dictionary
		return {
			"is_habitat": true,
			"is_auto_wrap": false,
			"habitat_kind": String(sp["habitat_kind"]),
			"habitat_cap": int(sp["habitat_cap"]),
			"allowed": (sp["allowed"] as Array).duplicate(),
		}
	if db != null and db.has_item(item_id):
		var def := db.get_item(item_id)
		var hk := String(def.get("habitat_kind", "")).strip_edges().to_lower()
		if VALID_HABITAT_KINDS.has(hk):
			var cap := clampi(int(def.get("habitat_cap", 2)), 1, 12)
			var allowed: Array = (ALLOWED_BY_KIND.get(hk, ["fish", "sea"]) as Array).duplicate()
			return {
				"is_habitat": true,
				"is_auto_wrap": false,
				"habitat_kind": hk,
				"habitat_cap": cap,
				"allowed": allowed,
			}
	var ccat := _infer_critter_category(item_id, db)
	if not ccat.is_empty():
		var auto_kind := "terrarium" if ccat == "bug" else "aquarium"
		return {
			"is_habitat": true,
			"is_auto_wrap": true,
			"habitat_kind": auto_kind,
			"habitat_cap": 1,
			"allowed": [ccat],
		}
	return {
		"is_habitat": false,
		"is_auto_wrap": false,
		"habitat_kind": "",
		"habitat_cap": 0,
		"allowed": [],
	}


static func is_habitat(item_id: String, meta: Dictionary = {}, db: IsleContentDBScript = null) -> bool:
	if not meta.is_empty():
		var mk := String(meta.get("habitat_kind", "")).strip_edges().to_lower()
		if VALID_HABITAT_KINDS.has(mk):
			return true
	var spec := get_habitat_spec(item_id, db)
	return bool(spec.get("is_habitat", false))


static func is_habitat_non_empty(meta: Dictionary) -> bool:
	if meta.is_empty():
		return false
	var occ_v: Variant = meta.get("occupants", null)
	if occ_v is Array:
		return not (occ_v as Array).is_empty()
	return false


static func _default_scape() -> Dictionary:
	return {
		"flora": "none",
		"hardscape": "none",
		"lighting": "warm_amber",
	}


static func _normalize_scape(raw_scape: Variant) -> Dictionary:
	var out := _default_scape()
	if raw_scape is Dictionary:
		var sd := raw_scape as Dictionary
		var fl := String(sd.get("flora", "none")).strip_edges()
		if not fl.is_empty():
			out["flora"] = fl
		var hs := String(sd.get("hardscape", "none")).strip_edges()
		if not hs.is_empty():
			out["hardscape"] = hs
		var lt := String(sd.get("lighting", "warm_amber")).strip_edges()
		if LIGHTING_OPTIONS.has(lt):
			out["lighting"] = lt
	return out


static func _normalize_occupants(raw_occ: Variant, max_cap: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (raw_occ is Array):
		return out
	for ov in (raw_occ as Array):
		if out.size() >= max_cap:
			break
		if ov is Dictionary:
			var od := ov as Dictionary
			var cid := String(od.get("id", "")).strip_edges()
			if cid.is_empty():
				continue
			var cvar := String(od.get("variant", ""))
			var cm_v: Variant = od.get("meta", {})
			var cmeta: Dictionary = (cm_v as Dictionary).duplicate(true) if (cm_v is Dictionary) else {}
			out.append({
				"id": cid,
				"variant": cvar,
				"meta": cmeta,
			})
	return out


static func init_habitat_meta(item_id: String, existing_meta: Dictionary = {}, db: IsleContentDBScript = null) -> Dictionary:
	## Initializes or normalizes embedded habitat metadata while preserving unrelated keys (keepsake/protected/etc.).
	var out: Dictionary = existing_meta.duplicate(true)
	var spec := get_habitat_spec(item_id, db)
	var kind := String(out.get("habitat_kind", "")).strip_edges().to_lower()
	if not VALID_HABITAT_KINDS.has(kind):
		kind = String(spec.get("habitat_kind", ""))
	if not VALID_HABITAT_KINDS.has(kind):
		return out
	var default_cap := maxi(1, int(spec.get("habitat_cap", 2)))
	var cap := int(out.get("habitat_cap", default_cap))
	if cap <= 0:
		cap = default_cap
	if not bool(spec.get("is_auto_wrap", false)) and int(spec.get("habitat_cap", 0)) > 0:
		cap = int(spec["habitat_cap"])

	out["habitat_kind"] = kind
	out["habitat_cap"] = cap
	out["occupants"] = _normalize_occupants(out.get("occupants", []), cap)
	out["scape"] = _normalize_scape(out.get("scape", {}))
	out["activity_pct"] = clampi(int(out.get("activity_pct", 100)), ACTIVITY_FLOOR, 100)
	out["cleanliness_pct"] = clampi(int(out.get("cleanliness_pct", 100)), CLEANLINESS_FLOOR, 100)
	return out


static func _allowed_categories_for_meta(habitat_meta: Dictionary) -> Array:
	var hk := String(habitat_meta.get("habitat_kind", "")).strip_edges().to_lower()
	if ALLOWED_BY_KIND.has(hk):
		return (ALLOWED_BY_KIND[hk] as Array).duplicate()
	return []


static func can_add_occupant(habitat_meta: Dictionary, critter_id: String, db: IsleContentDBScript = null) -> Dictionary:
	## Capacity-only + enclosure-domain check (ZERO salinity/predator exclusions!).
	if not VALID_HABITAT_KINDS.has(String(habitat_meta.get("habitat_kind", ""))):
		return {"ok": false, "reason": "not_a_habitat"}
	var ccat := _infer_critter_category(critter_id, db)
	if ccat.is_empty():
		return {"ok": false, "reason": "invalid_critter"}
	var allowed := _allowed_categories_for_meta(habitat_meta)
	if not allowed.has(ccat):
		return {"ok": false, "reason": "incompatible_critter"}
	var cap := maxi(1, int(habitat_meta.get("habitat_cap", 1)))
	var occ_v: Variant = habitat_meta.get("occupants", [])
	var cur_n := (occ_v as Array).size() if (occ_v is Array) else 0
	if cur_n >= cap:
		return {"ok": false, "reason": "habitat_full", "count": cur_n, "cap": cap}
	return {"ok": true, "count": cur_n, "cap": cap}


static func add_occupant(
	habitat_meta: Dictionary,
	critter_entry_or_id: Variant,
	variant: String = "",
	critter_meta: Dictionary = {},
	db: IsleContentDBScript = null
) -> Dictionary:
	## Adds a critter into embedded `habitat_meta["occupants"]` in place (capacity-only, zero predator/salinity rejections).
	if not VALID_HABITAT_KINDS.has(String(habitat_meta.get("habitat_kind", ""))):
		return {"ok": false, "reason": "not_a_habitat"}
	var cid := ""
	var cvar := variant
	var cmeta: Dictionary = critter_meta.duplicate(true)
	if critter_entry_or_id is Dictionary:
		var ed := critter_entry_or_id as Dictionary
		cid = String(ed.get("id", "")).strip_edges()
		if cvar.is_empty():
			cvar = String(ed.get("variant", ""))
		if cmeta.is_empty() and ed.get("meta") is Dictionary:
			cmeta = (ed["meta"] as Dictionary).duplicate(true)
	else:
		cid = String(critter_entry_or_id).strip_edges()

	var chk := can_add_occupant(habitat_meta, cid, db)
	if not bool(chk.get("ok", false)):
		return chk
	var cap := maxi(1, int(habitat_meta.get("habitat_cap", 1)))
	var occs: Array = (habitat_meta.get("occupants", []) as Array).duplicate(true) if (habitat_meta.get("occupants") is Array) else []
	var occ := {
		"id": cid,
		"variant": cvar,
		"meta": cmeta,
	}
	occs.append(occ)
	habitat_meta["occupants"] = occs
	habitat_meta["scape"] = _normalize_scape(habitat_meta.get("scape", {}))
	habitat_meta["activity_pct"] = clampi(int(habitat_meta.get("activity_pct", 100)) + 5, ACTIVITY_FLOOR, 100)
	habitat_meta["cleanliness_pct"] = clampi(int(habitat_meta.get("cleanliness_pct", 100)), CLEANLINESS_FLOOR, 100)
	return {"ok": true, "occupant": occ.duplicate(true), "count": occs.size(), "cap": cap}


static func add_occupant_from_pocket(
	habitat_meta: Dictionary,
	slot_idx: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript = null
) -> Dictionary:
	## Atomically validates habitat capacity & compatibility BEFORE removing 1 critter from pockets.
	if pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var cid := String(sd.get("id", ""))
	var chk := can_add_occupant(habitat_meta, cid, db)
	if not bool(chk.get("ok", false)):
		return chk
	var rm := pockets.remove_slot(slot_idx, 1)
	if not bool(rm.get("ok", false)):
		return rm
	var rem_d: Dictionary = rm.get("removed", sd) as Dictionary
	return add_occupant(habitat_meta, rem_d, "", {}, db)


static func remove_occupant(habitat_meta: Dictionary, index: int = -1) -> Dictionary:
	## Removes and returns an occupant from `habitat_meta["occupants"]` (index == -1 pops the most recent).
	if not (habitat_meta.get("occupants") is Array):
		return {"ok": false, "reason": "habitat_empty"}
	var occs: Array = (habitat_meta["occupants"] as Array).duplicate(true)
	if occs.is_empty():
		return {"ok": false, "reason": "habitat_empty"}
	var rm_idx := (occs.size() - 1) if index < 0 else index
	if rm_idx < 0 or rm_idx >= occs.size():
		return {"ok": false, "reason": "invalid_index"}
	var removed: Dictionary = (occs[rm_idx] as Dictionary).duplicate(true)
	occs.remove_at(rm_idx)
	habitat_meta["occupants"] = occs
	return {"ok": true, "occupant": removed, "remaining": occs.size()}


static func remove_occupant_to_pocket(
	habitat_meta: Dictionary,
	index: int,
	pockets: IslePocketsScript,
	db: IsleContentDBScript = null
) -> Dictionary:
	## Atomically verifies pocket space BEFORE removing an occupant from the habitat.
	if pockets == null:
		return {"ok": false, "reason": "missing_pockets"}
	if not (habitat_meta.get("occupants") is Array):
		return {"ok": false, "reason": "habitat_empty"}
	var occs: Array = habitat_meta["occupants"] as Array
	if occs.is_empty():
		return {"ok": false, "reason": "habitat_empty"}
	var rm_idx := (occs.size() - 1) if index < 0 else index
	if rm_idx < 0 or rm_idx >= occs.size():
		return {"ok": false, "reason": "invalid_index"}
	var peek_occ := occs[rm_idx] as Dictionary
	var cid := String(peek_occ.get("id", ""))
	var cvar := String(peek_occ.get("variant", ""))
	var cmeta: Dictionary = (peek_occ.get("meta", {}) as Dictionary).duplicate(true) if (peek_occ.get("meta") is Dictionary) else {}
	if db != null and not db.has_item(cid):
		return {"ok": false, "reason": "unknown_item"}
	if not pockets.can_add(cid, 1, cvar, cmeta):
		return {"ok": false, "reason": "pocket_full"}
	var rm := remove_occupant(habitat_meta, rm_idx)
	if not bool(rm.get("ok", false)):
		return rm
	pockets.add_item(cid, 1, -1, cvar, cmeta)
	return rm


static func feed(habitat_meta: Dictionary, boost: int = 25) -> Dictionary:
	if not VALID_HABITAT_KINDS.has(String(habitat_meta.get("habitat_kind", ""))):
		return {"ok": false, "reason": "not_a_habitat"}
	var cur := clampi(int(habitat_meta.get("activity_pct", 100)), ACTIVITY_FLOOR, 100)
	var nxt := clampi(cur + maxi(1, boost), ACTIVITY_FLOOR, 100)
	habitat_meta["activity_pct"] = nxt
	habitat_meta.erase("_act_tick_s")
	return {
		"ok": true,
		"activity_pct": nxt,
		"cleanliness_pct": clampi(int(habitat_meta.get("cleanliness_pct", 100)), CLEANLINESS_FLOOR, 100),
	}


static func clean(habitat_meta: Dictionary, boost: int = 35) -> Dictionary:
	if not VALID_HABITAT_KINDS.has(String(habitat_meta.get("habitat_kind", ""))):
		return {"ok": false, "reason": "not_a_habitat"}
	var cur_c := clampi(int(habitat_meta.get("cleanliness_pct", 100)), CLEANLINESS_FLOOR, 100)
	var nxt_c := clampi(cur_c + maxi(1, boost), CLEANLINESS_FLOOR, 100)
	var cur_a := clampi(int(habitat_meta.get("activity_pct", 100)), ACTIVITY_FLOOR, 100)
	var nxt_a := clampi(cur_a + 5, ACTIVITY_FLOOR, 100)
	habitat_meta["cleanliness_pct"] = nxt_c
	habitat_meta["activity_pct"] = nxt_a
	habitat_meta.erase("_cln_tick_s")
	return {
		"ok": true,
		"activity_pct": nxt_a,
		"cleanliness_pct": nxt_c,
	}


static func _next_cycle_option(options: PackedStringArray, cur_val: String) -> String:
	if options.is_empty():
		return cur_val
	var idx := options.find(cur_val)
	if idx < 0:
		return options[0]
	return options[(idx + 1) % options.size()]


static func set_scape(habitat_meta: Dictionary, slot_or_patch: Variant, value: String = "") -> Dictionary:
	## Updates habitat scape (`flora`, `hardscape`, `lighting`).
	## Supports either `set_scape(meta, "flora", "sea_wakame_kelp")` (empty value cycles)
	## or `set_scape(meta, {"flora": ..., "hardscape": ..., "lighting": ...})`.
	if not VALID_HABITAT_KINDS.has(String(habitat_meta.get("habitat_kind", ""))):
		return {"ok": false, "reason": "not_a_habitat"}
	var sc := _normalize_scape(habitat_meta.get("scape", {}))
	if slot_or_patch is Dictionary:
		var patch := slot_or_patch as Dictionary
		if patch.has("flora"):
			var fv := String(patch["flora"]).strip_edges()
			sc["flora"] = fv if not fv.is_empty() else "none"
		if patch.has("hardscape"):
			var hv := String(patch["hardscape"]).strip_edges()
			sc["hardscape"] = hv if not hv.is_empty() else "none"
		if patch.has("lighting"):
			var lv := String(patch["lighting"]).strip_edges()
			if not LIGHTING_OPTIONS.has(lv):
				return {"ok": false, "reason": "invalid_lighting"}
			sc["lighting"] = lv
	else:
		var slot_s := String(slot_or_patch).strip_edges().to_lower()
		var clean_v := value.strip_edges()
		match slot_s:
			"flora":
				sc["flora"] = _next_cycle_option(FLORA_OPTIONS, String(sc["flora"])) if clean_v.is_empty() else clean_v
			"hardscape":
				sc["hardscape"] = _next_cycle_option(HARDSCAPE_OPTIONS, String(sc["hardscape"])) if clean_v.is_empty() else clean_v
			"lighting":
				var target_l := _next_cycle_option(LIGHTING_OPTIONS, String(sc["lighting"])) if clean_v.is_empty() else clean_v
				if not LIGHTING_OPTIONS.has(target_l):
					return {"ok": false, "reason": "invalid_lighting"}
				sc["lighting"] = target_l
			_:
				return {"ok": false, "reason": "invalid_scape_slot"}
	habitat_meta["scape"] = sc
	return {"ok": true, "scape": sc.duplicate(true)}


static func toggle_light(habitat_meta: Dictionary) -> Dictionary:
	## Toggles habitat lighting between "off" and its last active warm lighting mood.
	if not VALID_HABITAT_KINDS.has(String(habitat_meta.get("habitat_kind", ""))):
		return {"ok": false, "reason": "not_a_habitat"}
	var sc := _normalize_scape(habitat_meta.get("scape", {}))
	var cur := String(sc["lighting"])
	if cur == "off":
		var restore := String(habitat_meta.get("_prev_lighting", "warm_amber"))
		if not LIGHTING_OPTIONS.has(restore) or restore == "off":
			restore = "warm_amber"
		sc["lighting"] = restore
		habitat_meta.erase("_prev_lighting")
	else:
		habitat_meta["_prev_lighting"] = cur
		sc["lighting"] = "off"
	habitat_meta["scape"] = sc
	return {"ok": true, "light_on": String(sc["lighting"]) != "off", "lighting": String(sc["lighting"]), "scape": sc.duplicate(true)}


static func is_light_on(habitat_meta: Dictionary) -> bool:
	var sc := _normalize_scape(habitat_meta.get("scape", {}))
	return String(sc["lighting"]) != "off"


static func tick_active_runtime(habitat_meta: Dictionary, dt_sec: float) -> Dictionary:
	## Gentle active-runtime-only drift floored at activity_pct >= 25, cleanliness_pct >= 20.
	## NEVER call with offline wall-clock elapsed time; creatures NEVER die.
	if not VALID_HABITAT_KINDS.has(String(habitat_meta.get("habitat_kind", ""))):
		return {"ok": false, "changed": false, "activity_pct": 100, "cleanliness_pct": 100}
	var act := clampi(int(habitat_meta.get("activity_pct", 100)), ACTIVITY_FLOOR, 100)
	var cln := clampi(int(habitat_meta.get("cleanliness_pct", 100)), CLEANLINESS_FLOOR, 100)
	if dt_sec <= 0.0 or not is_finite(dt_sec):
		return {"ok": true, "changed": false, "activity_pct": act, "cleanliness_pct": cln}

	var dt_i := int(floor(dt_sec))
	if dt_i <= 0:
		return {"ok": true, "changed": false, "activity_pct": act, "cleanliness_pct": cln}

	var changed := false
	if act > ACTIVITY_FLOOR:
		var acc_a := maxi(0, int(habitat_meta.get("_act_tick_s", 0))) + dt_i
		var drop_a := acc_a / ACTIVITY_STEP_SEC
		var rem_a := acc_a % ACTIVITY_STEP_SEC
		if drop_a > 0:
			var next_a := maxi(ACTIVITY_FLOOR, act - drop_a)
			if next_a != act:
				act = next_a
				habitat_meta["activity_pct"] = act
				changed = true
		if act <= ACTIVITY_FLOOR:
			habitat_meta.erase("_act_tick_s")
		elif rem_a > 0:
			habitat_meta["_act_tick_s"] = rem_a
	else:
		habitat_meta.erase("_act_tick_s")

	if cln > CLEANLINESS_FLOOR:
		var acc_c := maxi(0, int(habitat_meta.get("_cln_tick_s", 0))) + dt_i
		var drop_c := acc_c / CLEANLINESS_STEP_SEC
		var rem_c := acc_c % CLEANLINESS_STEP_SEC
		if drop_c > 0:
			var next_c := maxi(CLEANLINESS_FLOOR, cln - drop_c)
			if next_c != cln:
				cln = next_c
				habitat_meta["cleanliness_pct"] = cln
				changed = true
		if cln <= CLEANLINESS_FLOOR:
			habitat_meta.erase("_cln_tick_s")
		elif rem_c > 0:
			habitat_meta["_cln_tick_s"] = rem_c
	else:
		habitat_meta.erase("_cln_tick_s")

	return {
		"ok": true,
		"changed": changed,
		"activity_pct": act,
		"cleanliness_pct": cln,
	}
