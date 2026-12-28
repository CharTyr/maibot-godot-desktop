extends RefCounted
## Resident facts and physical state are part of the same save transaction as the action.
const HERO := "clover"
const MANAGER := "starter_uchi"
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleResidentBodyScript = preload("res://scripts/isle/core/isle_resident_body.gd")
const HISTORY := 160
const HUNGRY := 36.0
const TIRED := 28.0
const SLEEP_RATE := 1.5

var _hero_body: IsleResidentBodyScript = IsleResidentBodyScript.new()
var _body_external: bool = false

var fullness: float:
	get:
		return _hero_body.fullness
	set(v):
		_hero_body.fullness = v

var energy: float:
	get:
		return _hero_body.energy
	set(v):
		_hero_body.energy = v

var mode: String:
	get:
		return _hero_body.mode
	set(v):
		_hero_body.mode = v

var sleep_at: int:
	get:
		return _hero_body.sleep_at
	set(v):
		_hero_body.sleep_at = v

var home_rest: bool:
	get:
		return _hero_body.home_rest
	set(v):
		_hero_body.home_rest = v

var bed: Dictionary:
	get:
		return _hero_body.bed
	set(v):
		_hero_body.bed = v

var serial := 0
var entries: Array = []
var food_ecology: Variant = null # Runtime-only binding for G6 effort multiplier (never persisted)


func bind_hero_body(p_body: IsleResidentBodyScript) -> void:
	if p_body != null:
		_hero_body = p_body
		_body_external = true
		if food_ecology != null:
			_hero_body.bind_food_ecology(food_ecology)
	else:
		_hero_body = IsleResidentBodyScript.new()
		_body_external = false
		if food_ecology != null:
			_hero_body.bind_food_ecology(food_ecology)


func bind_food_ecology(p_food_ecology: Variant) -> void:
	food_ecology = p_food_ecology
	if _hero_body != null:
		_hero_body.bind_food_ecology(p_food_ecology)


func _bind_eco_from_kernel(k: Node) -> void:
	if food_ecology == null and k != null and k.get("food_ecology") != null:
		bind_food_ecology(k.get("food_ecology"))


func body() -> Dictionary:
	return _hero_body.body()


func recent(cid: String, limit := HISTORY) -> Array:
	var out := []
	for i in range(entries.size() - 1, -1, -1):
		if cid.is_empty() or cid in entries[i].participants:
			out.append(entries[i].duplicate(true))
			if out.size() >= limit:
				break
	return out


func record(k: Node, kind: String, summary: String, details := {}, participants := [HERO]) -> void:
	_bind_eco_from_kernel(k)
	if not k.villagers.manager_only:
		return
	var clean_parts: Array = []
	for p_v in participants:
		var ps := String(p_v)
		if ps in [HERO, MANAGER] and not clean_parts.has(ps):
			clean_parts.append(ps)
	if clean_parts.is_empty():
		clean_parts.append(HERO)
	serial += 1
	var dt: Dictionary = k.clock.get_datetime()
	entries.append({"id": serial, "time": k.clock.get_effective_utc_sec(),
		"stamp": "%02d/%02d  %02d:%02d" % [dt.month, dt.day, dt.hour, dt.minute],
		"participants": clean_parts, "kind": kind, "summary": summary, "details": details.duplicate(true)})
	if entries.size() > HISTORY:
		entries.pop_front()


func effort(cost: float, food_eco_override: Variant = null) -> void:
	_hero_body.effort(cost, food_eco_override if food_eco_override != null else food_ecology)


func change_rest(k: Node, next: String, at_home := false, bed_location := {}, actor_cid := HERO) -> Dictionary:
	_bind_eco_from_kernel(k)
	return _hero_body.change_rest(k, next, at_home, bed_location, actor_cid)


func advance(k: Node, seconds: float, loading := false, actor_cid := HERO) -> Dictionary:
	_bind_eco_from_kernel(k)
	return _hero_body.advance(k, seconds, loading, actor_cid)


static func protected(item: Dictionary) -> bool:
	var meta: Dictionary = item.get("meta", {})
	return meta.get("protected", false) or meta.has("gift_from") or meta.get("locked", false) or meta.get("keepsake", false)


static func _normalize_eat_snapshot(d: Dictionary) -> Dictionary:
	if d.is_empty():
		return {}
	var norm: Dictionary = JSON.parse_string(JSON.stringify(d)) as Dictionary
	if norm == null:
		norm = d.duplicate(true)
	var m_v: Variant = norm.get("meta", {})
	if m_v is Dictionary:
		var clean_m := IsleFoodEcologyScript.strip_freshness_meta(m_v as Dictionary)
		norm["meta"] = clean_m
	return norm


func eat(k: Node, slot: int, expected: Dictionary, automatic: bool) -> Dictionary:
	_bind_eco_from_kernel(k)
	var item: Dictionary = k.pockets.get_slot(slot)
	if item.is_empty() or _normalize_eat_snapshot(item) != _normalize_eat_snapshot(expected):
		return {"ok": false, "reason": "item_changed"}
	var id: String = item.id
	var is_takeout_coffee := (id == "cafe_takeout_coffee")
	if automatic and (protected(item) or (slot == k.pockets.equipped_slot and not is_takeout_coffee)):
		return {"ok": false, "reason": "protected"}
	var points: int = k.db.get_edible_stamina(id)
	if points <= 0 or mode != "awake":
		return {"ok": false, "reason": "cannot_eat"}
	# Daily meals must never arm the player's rock-smashing power.
	var res: Dictionary
	if automatic:
		if is_takeout_coffee:
			res = k.trees.eat_from_pocket(slot, true)
		else:
			if fullness >= 100 or k.db.get_item(id).get("max_sips", 0) > 1:
				return {"ok": false, "reason": "not_meal"}
			res = k.pockets.remove_slot(slot, 1)
	else:
		res = k.trees.eat_from_pocket(slot, fullness < 100)
	if res.ok:
		if automatic and not is_takeout_coffee and k.nook_miles != null:
			k.nook_miles.record_stat("fruit_eaten", 1)
		if food_ecology != null and food_ecology.has_method("apply_eat_buff"):
			var is_rain := bool(k.call("is_currently_raining")) if k.has_method("is_currently_raining") else false
			var w_id := String(k.call("_resolve_live_weather_id")) if k.has_method("_resolve_live_weather_id") else ""
			food_ecology.call("apply_eat_buff", id, item, k.db, w_id, is_rain)
		fullness = minf(100, fullness + 24 + 8 * points)
		energy = minf(100, energy + 3 * points)
		var verb := "喝了一口" if k.db.get_item(id).get("max_sips", 0) > 1 else "吃了"
		record(k, "eat", verb + k.db.get_item_name(id), {"item_id": id})
		res["item_id"] = id
		if is_takeout_coffee and k.has_method("_sync_player_handheld_prop"):
			k.call("_sync_player_handheld_prop")
	return res


func to_journal_dict() -> Dictionary:
	return {"serial": serial, "entries": entries.duplicate(true)}


func to_dict() -> Dictionary:
	var data := body()
	data.merge({"bed": bed.duplicate(), "serial": serial, "sleep_at": sleep_at, "entries": entries.duplicate(true)})
	return data


static func _whole(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v)) and float(v) >= 0.0 and float(v) == floor(float(v))


func restore(data: Variant) -> bool:
	if not (data is Dictionary):
		return false
	var d := data as Dictionary
	if not _whole(d.get("serial")):
		return false
	if not (d.get("entries") is Array) or (d["entries"] as Array).size() > HISTORY:
		return false
	var previous := 0
	for e in (d["entries"] as Array):
		if not (e is Dictionary) or not _whole((e as Dictionary).get("id")) or int((e as Dictionary)["id"]) <= previous or int((e as Dictionary)["id"]) > int(d["serial"]) or not _whole((e as Dictionary).get("time")):
			return false
		var ed := e as Dictionary
		if not (ed.get("participants") is Array) or (ed["participants"] as Array).is_empty() or not (ed.get("details") is Dictionary):
			return false
		for cid in (ed["participants"] as Array):
			if cid not in [HERO, MANAGER]:
				return false
		for key in ["summary", "stamp", "kind"]:
			if not (ed.get(key) is String) or String(ed[key]).is_empty():
				return false
		previous = int(ed["id"])

	var has_body := d.has("fullness") or d.has("energy") or d.has("mode") or d.has("sleep_at") or d.has("home_rest") or d.has("bed")
	if has_body:
		if _body_external:
			# In v9 (bound to IsleResidentsStore), hero body belongs strictly to residents.clover.body;
			# NEVER overwrite _hero_body from legacy villagers.life fields — fail validation cleanly!
			return false
		var candidate := IsleResidentBodyScript.new()
		if not candidate.restore(d):
			return false
		_hero_body.restore(d)
	else:
		# Journal-only payloads must contain strictly {"serial", "entries"}.
		for k_in in d.keys():
			if String(k_in) not in ["serial", "entries"]:
				return false

	serial = int(d["serial"])
	entries = []
	for e_v in (d["entries"] as Array):
		var ec := (e_v as Dictionary).duplicate(true)
		ec["id"] = int(ec["id"])
		ec["time"] = int(ec["time"])
		entries.append(ec)
	return true
