extends RefCounted
class_name IsleCritterpedia
## Unified ACNH Critterpedia log covering Fish, Bugs, and Sea Creatures.
## Tracks first capture date, total caught, max length (cm), museum donation stamp, and color variants.

const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const VARIANT_IDS: Array[String] = ["classic", "amber_sheen", "sakura_tint", "midnight_gleam"]

var entries: Dictionary = {} # critter_id -> {category, count, first_date, max_cm, donated, variants: Array[String]}
var daily_fish_spawn_day_key: int = -1
var daily_fish_spawn_count: int = 0


func reset_fresh(_seed: int = 0) -> void:
	entries.clear()
	daily_fish_spawn_day_key = -1
	daily_fish_spawn_count = 0


func has_caught(critter_id: String) -> bool:
	return entries.has(critter_id) and int((entries[critter_id] as Dictionary).get("count", 0)) > 0


func is_donated(critter_id: String) -> bool:
	return entries.has(critter_id) and bool((entries[critter_id] as Dictionary).get("donated", false))


func get_entry(critter_id: String) -> Dictionary:
	return (entries.get(critter_id, {}) as Dictionary).duplicate(true)


func count_caught_in_category(category: String) -> int:
	var n := 0
	for ev in entries.values():
		var ed := ev as Dictionary
		if String(ed.get("category", "")) == category and int(ed.get("count", 0)) > 0:
			n += 1
	return n


func count_donated_in_category(category: String) -> int:
	var n := 0
	for ev in entries.values():
		var ed := ev as Dictionary
		if String(ed.get("category", "")) == category and bool(ed.get("donated", false)):
			n += 1
	return n


func record_catch(
	critter_id: String,
	category: String,
	cm_val: float,
	date_str: String,
	variant_id: String = "classic",
	nook_miles: IsleNookMilesScript = null
) -> Dictionary:
	var is_new := not has_caught(critter_id)
	var ed: Dictionary = (entries.get(critter_id, {
		"category": category,
		"count": 0,
		"first_date": date_str,
		"max_cm": 0.0,
		"donated": false,
		"variants": [],
	}) as Dictionary).duplicate(true)
	var prev_max := float(ed.get("max_cm", 0.0))
	var is_record := (not is_new) and (cm_val > prev_max + 0.05)
	ed["category"] = category
	ed["count"] = int(ed.get("count", 0)) + 1
	if String(ed.get("first_date", "")).is_empty():
		ed["first_date"] = date_str
	ed["max_cm"] = maxf(prev_max, snappedf(cm_val, 0.1))
	var vars: Array = (ed.get("variants", []) as Array).duplicate()
	var vid := variant_id if VARIANT_IDS.has(variant_id) else "classic"
	if not vars.has(vid):
		vars.append(vid)
	ed["variants"] = vars
	entries[critter_id] = ed

	if nook_miles != null:
		if category == "fish":
			nook_miles.record_stat("fish_caught", 1)
			nook_miles.set_stat_max("critterpedia_fish", count_caught_in_category("fish"))
		elif category == "bug":
			nook_miles.record_stat("bugs_caught", 1)
			nook_miles.set_stat_max("critterpedia_bugs", count_caught_in_category("bug"))
		elif category == "sea":
			nook_miles.record_stat("sea_caught", 1)
			nook_miles.set_stat_max("critterpedia_sea", count_caught_in_category("sea"))

	return {
		"ok": true,
		"critter_id": critter_id,
		"is_new": is_new,
		"is_record": is_record,
		"max_cm": float(ed["max_cm"]),
		"count": int(ed["count"]),
		"variant": vid,
	}


func mark_donated(critter_id: String, category: String = "") -> void:
	var ed: Dictionary = (entries.get(critter_id, {
		"category": category,
		"count": 1,
		"first_date": "",
		"max_cm": 0.0,
		"donated": true,
		"variants": ["classic"],
	}) as Dictionary).duplicate(true)
	ed["donated"] = true
	if not category.is_empty():
		ed["category"] = category
	entries[critter_id] = ed


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"entries": entries.duplicate(true),
		"daily_fish_spawn_day_key": daily_fish_spawn_day_key,
		"daily_fish_spawn_count": daily_fish_spawn_count,
	}


func from_dict(d: Dictionary) -> void:
	entries.clear()
	daily_fish_spawn_day_key = int(d.get("daily_fish_spawn_day_key", -1))
	daily_fish_spawn_count = maxi(0, int(d.get("daily_fish_spawn_count", 0)))
	var raw_v: Variant = d.get("entries", {})
	var raw: Dictionary = raw_v as Dictionary if raw_v is Dictionary else {}
	for k in raw.keys():
		if raw[k] is Dictionary:
			entries[String(k)] = (raw[k] as Dictionary).duplicate(true)


func validate_state() -> Array[String]:
	return []
