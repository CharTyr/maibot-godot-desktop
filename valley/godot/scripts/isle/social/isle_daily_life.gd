extends RefCounted
## Resident facts and physical state are part of the same save transaction as the action.
const HERO := "clover"
const MANAGER := "starter_uchi"
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const HISTORY := 160
const HUNGRY := 36.0
const TIRED := 28.0
const SLEEP_RATE := 1.5
var fullness := 75.0
var energy := 90.0
var mode := "awake"
var sleep_at := 0
var home_rest := false
var bed := {}
var serial := 0
var entries: Array = []
var food_ecology: Variant = null # Runtime-only binding for G6 effort multiplier (never persisted)


func bind_food_ecology(p_food_ecology: Variant) -> void:
	food_ecology = p_food_ecology


func _bind_eco_from_kernel(k: Node) -> void:
	if food_ecology == null and k != null and k.get("food_ecology") != null:
		food_ecology = k.get("food_ecology")


func body() -> Dictionary:
	return {"fullness": fullness, "energy": energy, "mode": mode, "home_rest": home_rest}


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
	var eco: Variant = food_eco_override if food_eco_override != null else food_ecology
	var mult := 1.0
	if eco != null and eco.has_method("get_effort_multiplier"):
		mult = clampf(float(eco.call("get_effort_multiplier")), 0.5, 1.0)
	var eff_cost := maxf(0.0, cost) * mult
	energy = maxf(0.0, energy - eff_cost)
	fullness = maxf(0.0, fullness - eff_cost * 0.15)


func change_rest(k: Node, next: String, at_home := false, bed_location := {}) -> Dictionary:
	_bind_eco_from_kernel(k)
	if next not in ["sleep", "rest", "awake"] or next == mode:
		return {"ok": false, "reason": "invalid_rest"}
	var label := "醒来了" if mode == "sleep" else "结束休息"
	if next != "awake":
		label = ("回家" if at_home else "") + ("睡觉" if next == "sleep" else "休息")
	mode = next
	home_rest = next != "awake" and at_home
	if not home_rest:
		bed = {}
	elif not bed_location.is_empty():
		bed = bed_location.duplicate()
	sleep_at = k.clock.get_effective_utc_sec() if mode == "sleep" else 0
	record(k, mode, label)
	if mode == "sleep" and k != null:
		if k.has_method("auto_archive_life_marks_in_tx"):
			k.call("auto_archive_life_marks_in_tx", "sleep")
		elif k.get("nook_miles") != null and k.get("wallet") != null:
			var dt_s: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {"month": 1, "day": 1}
			var dshort_s := "%d/%d" % [int(dt_s.get("month", 1)), int(dt_s.get("day", 1))]
			var arch_s: Dictionary = k.nook_miles.auto_archive_unclaimed(k.wallet, dshort_s)
			if int(arch_s.get("archived_count", 0)) > 0:
				record(k, "life_marks", "睡前顺手收好了 %d 处生活印记（+%d 印记）" % [int(arch_s["archived_count"]), int(arch_s["total_reward"])], {"count": int(arch_s["archived_count"]), "reward": int(arch_s["total_reward"])})
	return {"ok": true, "mode": mode}


func advance(k: Node, seconds: float, loading := false) -> Dictionary:
	_bind_eco_from_kernel(k)
	if mode == "sleep":
		var now: int = k.clock.get_effective_utc_sec()
		var elapsed := maxf(0.0, now - sleep_at) if loading else seconds
		sleep_at = maxi(sleep_at, now)
		energy = minf(100, energy + elapsed * SLEEP_RATE)
		if energy >= 100:
			return change_rest(k, "awake")
	elif not loading:
		fullness = maxf(0, fullness - seconds / 540.0)
		if mode == "rest":
			energy = minf(100, energy + seconds * (0.75 if home_rest else 0.50))
			if energy >= 88 or fullness < 12:
				return change_rest(k, "awake")
		else:
			energy = maxf(0, energy - seconds / 480.0)
	return {"ok": true, "mode": mode}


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


func to_dict() -> Dictionary:
	var data := body()
	data.merge({"bed": bed.duplicate(), "serial": serial, "sleep_at": sleep_at, "entries": entries.duplicate(true)})
	return data


static func _whole(v: Variant) -> bool:
	return (v is int or v is float) and v >= 0 and v == int(v)


func restore(data: Variant) -> bool:
	if not data is Dictionary or not _whole(data.get("serial")) or not _whole(data.get("sleep_at")):
		return false
	if data.get("mode") not in ["awake", "sleep", "rest"] or not data.get("home_rest") is bool:
		return false
	if (data.mode == "sleep") != (data.sleep_at > 0) or (data.mode == "awake" and data.home_rest):
		return false
	var location: Variant = data.get("bed", {})
	if not location is Dictionary:
		return false
	if not location.is_empty():
		if not data.home_rest or not _whole(location.get("slot")):
			return false
		for key in ["room", "uid"]:
			if not location.get(key) is String or location[key].is_empty():
				return false
	for key in ["fullness", "energy"]:
		var v: Variant = data.get(key)
		if not (v is float or v is int) or not is_finite(v) or v < 0 or v > 100:
			return false
	if not data.get("entries") is Array or data.entries.size() > HISTORY:
		return false
	var previous := 0
	for e in data.entries:
		if not e is Dictionary or not _whole(e.get("id")) or e.id <= previous or e.id > data.serial or not _whole(e.get("time")):
			return false
		if not e.get("participants") is Array or e.participants.is_empty() or not e.get("details") is Dictionary:
			return false
		for cid in e.participants:
			if cid not in [HERO, MANAGER]:
				return false
		for key in ["summary", "stamp", "kind"]:
			if not e.get(key) is String or e[key].is_empty():
				return false
		previous = int(e.id)
	mode = data.mode
	sleep_at = int(data.sleep_at)
	home_rest = data.home_rest
	bed = location.duplicate()
	if not bed.is_empty():
		bed.slot = int(bed.slot)
	fullness = float(data.fullness)
	energy = float(data.energy)
	serial = int(data.serial)
	entries = []
	for e_v in (data.entries as Array):
		var ec := (e_v as Dictionary).duplicate(true)
		ec["id"] = int(ec["id"])
		ec["time"] = int(ec["time"])
		entries.append(ec)
	return true
