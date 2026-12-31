extends RefCounted
class_name IsleLifePicker
## Pure-runtime unified weighted top-K activity picker, boredom/fatigue tracker,
## and ambient bubble rate-limiter (zero IsleSave v9 persistence; resets on reload).

# owner_id -> {category -> fatigue_float [0.0..1.0]}
var _fatigue: Dictionary = {}
# "owner_id|channel" -> last_bubble_sim_s
var _bubble_last_s: Dictionary = {}


static func _rng_float(rng: Variant) -> float:
	if rng != null and rng.has_method("randf"):
		return float(rng.call("randf"))
	return randf()


static func _rng_index(rng: Variant, count: int) -> int:
	if count <= 1:
		return 0
	if rng != null and rng.has_method("randi_range"):
		return clampi(int(rng.call("randi_range", 0, count - 1)), 0, count - 1)
	return randi_range(0, count - 1)


static func pick_top_k(candidates: Array[Dictionary], rng: Variant, score_key: String = "score", top_k: int = 3) -> Dictionary:
	## Sorts candidates descending by `score_key` and picks weighted-randomly from the top K,
	## avoiding deterministic A-B-A-B ping-pong while staying true to personality weights.
	if candidates.is_empty():
		return {}
	if candidates.size() == 1:
		return candidates[0]
	var ordered: Array[Dictionary] = candidates.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get(score_key, 0.0)) > float(b.get(score_key, 0.0))
	)
	var k_cnt := mini(maxi(1, top_k), ordered.size())
	var total_w := 0.0
	for i in range(k_cnt):
		total_w += maxf(0.1, float(ordered[i].get(score_key, 0.1)))
	var roll := _rng_float(rng) * total_w
	var acc := 0.0
	for i in range(k_cnt):
		acc += maxf(0.1, float(ordered[i].get(score_key, 0.1)))
		if roll <= acc:
			return ordered[i]
	return ordered[0]


static func pick_grouped(
	candidates: Array[Dictionary],
	kind_key: String,
	recent_kinds: Array,
	weight_fn: Callable,
	rng: Variant,
	top_k: int = 3,
	normalize_fn: Callable = Callable()
) -> Dictionary:
	## Groups candidates by category so multiple copies of one furniture/item never drown out
	## distinct activities, suppresses the immediate previous category, discounts the 2nd-recent,
	## applies caller `weight_fn(kind, base_weight)`, and picks weighted-randomly from top K groups.
	if candidates.is_empty():
		return {}
	var groups: Dictionary = {}
	for cand in candidates:
		var raw_kind := String(cand.get(kind_key, ""))
		var kind := String(normalize_fn.call(raw_kind)) if normalize_fn.is_valid() else raw_kind
		var base_w := float(cand.get("weight", 1.0))
		if not groups.has(kind):
			groups[kind] = {"kind": kind, "weight": base_w, "options": []}
		else:
			var g_ex: Dictionary = groups[kind] as Dictionary
			g_ex["weight"] = maxf(float(g_ex["weight"]), base_w)
			groups[kind] = g_ex
		(groups[kind]["options"] as Array).append(cand)
	if groups.size() > 1 and not recent_kinds.is_empty():
		groups.erase(String(recent_kinds[0]))
	if recent_kinds.size() >= 2 and groups.has(String(recent_kinds[1])):
		var g2: Dictionary = groups[String(recent_kinds[1])] as Dictionary
		g2["weight"] = float(g2["weight"]) * 0.35
		groups[String(recent_kinds[1])] = g2
	var scored_groups: Array[Dictionary] = []
	for gk_v in groups.keys():
		var gk := String(gk_v)
		var g: Dictionary = groups[gk_v] as Dictionary
		var w := float(g["weight"])
		if weight_fn.is_valid():
			w = float(weight_fn.call(gk, w))
		scored_groups.append({"kind": gk, "weight": maxf(0.1, w), "options": g["options"]})
	if scored_groups.is_empty():
		return candidates[0]
	var chosen_group := pick_top_k(scored_groups, rng, "weight", top_k)
	var opts: Array = chosen_group.get("options", []) as Array
	if opts.is_empty():
		return candidates[0]
	return opts[_rng_index(rng, opts.size())] as Dictionary


func record_activity(owner_id: String, category: String, amount: float = 0.35) -> void:
	var who := owner_id.strip_edges().to_lower()
	var cat := category.strip_edges().to_lower()
	if who.is_empty() or cat.is_empty() or amount <= 0.0:
		return
	var per_owner: Dictionary = _fatigue.get(who, {}) as Dictionary
	per_owner[cat] = clampf(float(per_owner.get(cat, 0.0)) + amount, 0.0, 1.0)
	_fatigue[who] = per_owner


func decay(delta_s: float, decay_per_sec: float = 0.00025) -> void:
	if delta_s <= 0.0 or decay_per_sec <= 0.0 or _fatigue.is_empty():
		return
	var drop := delta_s * decay_per_sec
	var empty_owners: Array[String] = []
	for ow_v in _fatigue.keys():
		var per_owner: Dictionary = _fatigue[ow_v] as Dictionary
		var dead_cats: Array[String] = []
		for cat_v in per_owner.keys():
			var next_v := float(per_owner[cat_v]) - drop
			if next_v <= 0.001:
				dead_cats.append(String(cat_v))
			else:
				per_owner[cat_v] = next_v
		for dc in dead_cats:
			per_owner.erase(dc)
		if per_owner.is_empty():
			empty_owners.append(String(ow_v))
		else:
			_fatigue[ow_v] = per_owner
	for eo in empty_owners:
		_fatigue.erase(eo)


func get_fatigue(owner_id: String, category: String) -> float:
	var who := owner_id.strip_edges().to_lower()
	var cat := category.strip_edges().to_lower()
	if who.is_empty() or cat.is_empty() or not _fatigue.has(who):
		return 0.0
	var per_owner: Dictionary = _fatigue[who] as Dictionary
	return float(per_owner.get(cat, 0.0))


func fatigue_multiplier(owner_id: String, category: String) -> float:
	var f := get_fatigue(owner_id, category)
	if f >= 0.5:
		return 0.15
	if f > 0.3:
		return lerpf(1.0, 0.35, (f - 0.3) / 0.2)
	return 1.0


func allow_ambient_bubble(owner_id: String, channel: String, now_s: float, min_gap_s: float) -> bool:
	var who := owner_id.strip_edges().to_lower()
	var ch := channel.strip_edges().to_lower()
	if who.is_empty() or ch.is_empty():
		return true
	var bkey := "%s|%s" % [who, ch]
	if _bubble_last_s.has(bkey):
		var prev := float(_bubble_last_s[bkey])
		if now_s >= prev and (now_s - prev) < min_gap_s:
			return false
	_bubble_last_s[bkey] = now_s
	return true


func clear_owner(owner_id: String) -> void:
	var who := owner_id.strip_edges().to_lower()
	if who.is_empty():
		return
	_fatigue.erase(who)
	var prefix := who + "|"
	var dead_b: Array[String] = []
	for bk_v in _bubble_last_s.keys():
		var bks := String(bk_v)
		if bks.begins_with(prefix):
			dead_b.append(bks)
	for dbk in dead_b:
		_bubble_last_s.erase(dbk)


func reset() -> void:
	_fatigue.clear()
	_bubble_last_s.clear()
