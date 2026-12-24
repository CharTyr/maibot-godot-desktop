extends RefCounted
class_name IsleCritterpedia
## Unified ACNH Critterpedia log covering Fish, Bugs, and Sea Creatures.
## Tracks first capture date, total caught, max length (cm), museum donation stamp, and color variants.

const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const VARIANT_IDS: Array[String] = [
	"classic",
	"normal",
	"amber_sheen",
	"albino",
	"sakura_tint",
	"gold",
	"midnight_gleam",
	"melanistic",
	"spotted",
]

var entries: Dictionary = {} # critter_id -> {category, count, first_date, max_cm, donated, variants: Array[String]}
var daily_fish_spawn_day_key: int = -1
var daily_fish_spawn_count: int = 0
var _caught_counts: Dictionary = {"fish": 0, "bug": 0, "sea": 0}
var _donated_counts: Dictionary = {"fish": 0, "bug": 0, "sea": 0}
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	entries.clear()
	daily_fish_spawn_day_key = -1
	daily_fish_spawn_count = 0
	_caught_counts = {"fish": 0, "bug": 0, "sea": 0}
	_donated_counts = {"fish": 0, "bug": 0, "sea": 0}
	_import_errors.clear()


func _rebuild_category_counts() -> void:
	_caught_counts = {"fish": 0, "bug": 0, "sea": 0}
	_donated_counts = {"fish": 0, "bug": 0, "sea": 0}
	for ev in entries.values():
		if not (ev is Dictionary):
			continue
		var ed := ev as Dictionary
		var cat := String(ed.get("category", ""))
		if cat.is_empty():
			continue
		if int(ed.get("count", 0)) > 0:
			_caught_counts[cat] = int(_caught_counts.get(cat, 0)) + 1
		if bool(ed.get("donated", false)):
			_donated_counts[cat] = int(_donated_counts.get(cat, 0)) + 1


func has_caught(critter_id: String) -> bool:
	return entries.has(critter_id) and int((entries[critter_id] as Dictionary).get("count", 0)) > 0


func is_donated(critter_id: String) -> bool:
	return entries.has(critter_id) and bool((entries[critter_id] as Dictionary).get("donated", false))


func peek_entry(critter_id: String) -> Dictionary:
	return entries.get(critter_id, {}) as Dictionary


func get_entry(critter_id: String) -> Dictionary:
	return (entries.get(critter_id, {}) as Dictionary).duplicate(true)


func count_caught_in_category(category: String) -> int:
	return int(_caught_counts.get(category, 0))


func count_donated_in_category(category: String) -> int:
	return int(_donated_counts.get(category, 0))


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
	var prev_cat := String(ed.get("category", ""))
	var prev_cnt := int(ed.get("count", 0))
	var prev_max := float(ed.get("max_cm", 0.0))
	var snapped_cm := snappedf(maxf(0.0, cm_val), 0.1) if is_finite(cm_val) else 0.0
	var is_record := (not is_new) and (snapped_cm > prev_max + 0.001)
	ed["category"] = category
	ed["count"] = prev_cnt + 1
	if String(ed.get("first_date", "")).is_empty():
		ed["first_date"] = date_str
	ed["max_cm"] = maxf(prev_max, snapped_cm)
	var vars_v: Variant = ed.get("variants", [])
	var vars: Array = (vars_v as Array).duplicate() if (vars_v is Array) else []
	var clean_vid := variant_id.strip_edges().to_lower()
	var vid := clean_vid if VARIANT_IDS.has(clean_vid) else "classic"
	if not vars.has(vid):
		vars.append(vid)
	ed["variants"] = vars
	entries[critter_id] = ed
	if prev_cnt <= 0:
		_caught_counts[category] = int(_caught_counts.get(category, 0)) + 1
	elif prev_cat != category:
		_rebuild_category_counts()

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
	var had_entry := entries.has(critter_id)
	var ed: Dictionary = (entries.get(critter_id, {
		"category": category,
		"count": 1,
		"first_date": "",
		"max_cm": 0.0,
		"donated": true,
		"variants": ["classic"],
	}) as Dictionary).duplicate(true)
	var was_donated := had_entry and bool(ed.get("donated", false))
	ed["donated"] = true
	if not category.is_empty():
		ed["category"] = category
	entries[critter_id] = ed
	if not was_donated or not had_entry:
		_rebuild_category_counts()


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_label: String = "") -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv):
			_import_errors.append("non_integer_%s" % (err_label if not err_label.is_empty() else key))
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % (err_label if not err_label.is_empty() else key))
	return default_val


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"entries": entries.duplicate(true),
		"daily_fish_spawn_day_key": daily_fish_spawn_day_key,
		"daily_fish_spawn_count": daily_fish_spawn_count,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	daily_fish_spawn_day_key = _read_strict_int(d, "daily_fish_spawn_day_key", -1)
	if daily_fish_spawn_day_key < -1:
		_import_errors.append("invalid_daily_fish_spawn_day_key")
	var raw_spawn_cnt := _read_strict_int(d, "daily_fish_spawn_count", 0)
	if raw_spawn_cnt < 0:
		_import_errors.append("negative_daily_fish_spawn_count")
	daily_fish_spawn_count = maxi(0, raw_spawn_cnt)
	if d.has("entries"):
		var raw_v: Variant = d["entries"]
		if not (raw_v is Dictionary):
			_import_errors.append("invalid_entries_type")
			return
		var raw := raw_v as Dictionary
		for k in raw.keys():
			var ks := String(k)
			if not (raw[k] is Dictionary):
				_import_errors.append("invalid_entry_%s" % ks)
				continue
			var ed := (raw[k] as Dictionary).duplicate(true)
			var cnt := _read_strict_int(ed, "count", 0, "count_%s" % ks)
			if cnt < 0:
				_import_errors.append("negative_count_%s" % ks)
			ed["count"] = maxi(0, cnt)
			var cm_v: Variant = ed.get("max_cm", 0.0)
			if cm_v is float or cm_v is int:
				var cm_f := float(cm_v)
				if not is_finite(cm_f) or cm_f < 0.0:
					_import_errors.append("invalid_max_cm_%s" % ks)
					ed["max_cm"] = 0.0
			else:
				_import_errors.append("invalid_max_cm_type_%s" % ks)
				ed["max_cm"] = 0.0
			var vv: Variant = ed.get("variants", [])
			if not (vv is Array):
				_import_errors.append("invalid_variants_type_%s" % ks)
				ed["variants"] = []
			else:
				var clean_vars: Array[String] = []
				for mv in (vv as Array):
					if not (mv is String):
						_import_errors.append("invalid_variant_entry_%s" % ks)
						continue
					var ms := String(mv).strip_edges().to_lower()
					if VARIANT_IDS.has(ms) and not clean_vars.has(ms):
						clean_vars.append(ms)
				ed["variants"] = clean_vars
			entries[ks] = ed
	_rebuild_category_counts()


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if daily_fish_spawn_day_key < -1:
		errs.append("invalid_daily_fish_spawn_day_key")
	if daily_fish_spawn_count < 0:
		errs.append("negative_daily_fish_spawn_count")
	for k in entries.keys():
		var ev: Variant = entries[k]
		if not (ev is Dictionary):
			errs.append("invalid_entry_%s" % String(k))
			continue
		var ed := ev as Dictionary
		if int(ed.get("count", 0)) < 0:
			errs.append("negative_count_%s" % String(k))
		var cm_v: Variant = ed.get("max_cm", 0.0)
		if not (cm_v is float or cm_v is int) or not is_finite(float(cm_v)) or float(cm_v) < 0.0:
			errs.append("invalid_max_cm_%s" % String(k))
		if not (ed.get("variants", []) is Array):
			errs.append("invalid_variants_type_%s" % String(k))
	return errs
