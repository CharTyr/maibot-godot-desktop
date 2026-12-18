extends RefCounted
class_name IsleNookMiles
## ACNH Nook Miles 5-tier stamp milestones + 5 daily Nook Miles+ golden cards
## with x5 / x2 daily bonus multipliers, instant replacement on claim, and passport titles.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

var db: IsleContentDBScript
var stats: Dictionary = {} # stat_key -> int lifetime count
var claimed_tiers: Dictionary = {} # milestone_id -> Array[Dictionary {tier, date}]
var active_plus_cards: Array = [] # 5 dicts: {slot, id, title, stat, start_val, target, reward, mult, icon, claimed_ready}
var plus_day_key: int = -1
var plus_deal_seq: int = 0
var unlocked_prefixes: Array[String] = []
var unlocked_suffixes: Array[String] = []
var equipped_prefix: String = "初来乍到的"
var equipped_suffix: String = "岛民"


func setup(p_db: IsleContentDBScript) -> void:
	db = p_db
	unlocked_prefixes.clear()
	unlocked_suffixes.clear()
	if db != null:
		for p in (db.l10n.get("title_prefixes_default", ["初来乍到的"]) as Array):
			unlocked_prefixes.append(String(p))
		for s in (db.l10n.get("title_suffixes_default", ["岛民"]) as Array):
			unlocked_suffixes.append(String(s))
	if unlocked_prefixes.is_empty():
		unlocked_prefixes.append("初来乍到的")
	if unlocked_suffixes.is_empty():
		unlocked_suffixes.append("岛民")
	equipped_prefix = unlocked_prefixes[0]
	equipped_suffix = unlocked_suffixes[0]


func set_stat_max(stat_key: String, target_val: int) -> Array:
	var prev := int(stats.get(stat_key, 0))
	if target_val <= prev:
		return []
	return record_stat(stat_key, target_val - prev)


func record_stat(stat_key: String, delta: int = 1) -> Array:
	## Increments stat and returns any newly completed (unclaimed) card/milestone notifications.
	if delta <= 0 or stat_key.is_empty():
		return []
	var prev := int(stats.get(stat_key, 0))
	var cur := prev + delta
	stats[stat_key] = cur
	var newly_ready: Array = []
	for i in range(active_plus_cards.size()):
		var card: Dictionary = active_plus_cards[i] as Dictionary
		if String(card.get("stat", "")) == stat_key:
			var prog := cur - int(card.get("start_val", 0))
			var tgt := int(card.get("target", 1))
			if prog >= tgt and not bool(card.get("ready_notified", false)):
				card["ready_notified"] = true
				active_plus_cards[i] = card
				newly_ready.append({"kind": "miles_plus", "title": String(card.get("title", "")), "slot": i})
	if db != null:
		for m in db.milestones:
			var md := m as Dictionary
			if String(md.get("stat", "")) != stat_key:
				continue
			var mid := String(md.get("id", ""))
			var tiers: Array = md.get("tiers", []) as Array
			for ti in range(tiers.size()):
				var td := tiers[ti] as Dictionary
				var tgt := int(td.get("target", 1))
				if prev < tgt and cur >= tgt and not is_tier_claimed(mid, ti):
					newly_ready.append({"kind": "milestone", "id": mid, "tier": ti, "name": String(md.get("name", ""))})
	return newly_ready


func get_stat(stat_key: String) -> int:
	return int(stats.get(stat_key, 0))


func is_tier_claimed(mid: String, tier_idx: int) -> bool:
	var arr: Array = claimed_tiers.get(mid, []) as Array
	for e in arr:
		if e is Dictionary and int((e as Dictionary).get("tier", -1)) == tier_idx:
			return true
	return false


func get_tier_claim_date(mid: String, tier_idx: int) -> String:
	var arr: Array = claimed_tiers.get(mid, []) as Array
	for e in arr:
		if e is Dictionary and int((e as Dictionary).get("tier", -1)) == tier_idx:
			return String((e as Dictionary).get("date", ""))
	return ""


func can_claim_tier(mid: String, tier_idx: int) -> bool:
	if db == null or is_tier_claimed(mid, tier_idx):
		return false
	var md := db.get_milestone(mid)
	if md.is_empty():
		return false
	var tiers: Array = md.get("tiers", []) as Array
	if tier_idx < 0 or tier_idx >= tiers.size():
		return false
	var tgt := int((tiers[tier_idx] as Dictionary).get("target", 1))
	return get_stat(String(md.get("stat", ""))) >= tgt


func claim_milestone_tier(mid: String, tier_idx: int, wallet: IsleWalletScript, date_short: String) -> Dictionary:
	if not can_claim_tier(mid, tier_idx) or wallet == null:
		return {"ok": false, "reason": "not_claimable"}
	var md := db.get_milestone(mid)
	var td: Dictionary = (md.get("tiers", []) as Array)[tier_idx] as Dictionary
	var reward := int(td.get("reward", 300))
	if not wallet.add_miles(reward):
		return {"ok": false, "reason": "miles_cap"}
	var arr: Array = claimed_tiers.get(mid, []) as Array
	arr.append({"tier": tier_idx, "date": date_short})
	claimed_tiers[mid] = arr
	var pref := String(td.get("prefix", ""))
	var suff := String(td.get("suffix", ""))
	if pref != "" and not unlocked_prefixes.has(pref):
		unlocked_prefixes.append(pref)
	if suff != "" and not unlocked_suffixes.has(suff):
		unlocked_suffixes.append(suff)
	return {"ok": true, "reward": reward, "prefix": pref, "suffix": suff}


func refresh_daily_plus_cards(day_key: int, world_seed: int) -> void:
	if db == null or db.miles_plus_pool.is_empty():
		return
	# Strictly monotonic forward-only refresh: backward clock rollback can NEVER re-deal x5/x2 bonuses!
	if day_key <= plus_day_key and active_plus_cards.size() == 5:
		return
	plus_day_key = day_key
	active_plus_cards.clear()
	var rng := IsleRngScript.for_stream(world_seed, "miles_plus_daily", day_key)
	var pool := db.miles_plus_pool.duplicate(true)
	rng.shuffle(pool)
	for slot in range(5):
		var tmpl: Dictionary = pool[slot % pool.size()] as Dictionary
		var mult := 5 if slot == 0 else (2 if slot <= 2 else 1)
		active_plus_cards.append(_build_plus_card(slot, tmpl, mult))


func _build_plus_card(slot: int, tmpl: Dictionary, mult: int) -> Dictionary:
	var sk := String(tmpl.get("stat", ""))
	return {
		"slot": slot,
		"id": String(tmpl.get("id", "")),
		"title": String(tmpl.get("title", "")),
		"stat": sk,
		"start_val": get_stat(sk),
		"target": maxi(1, int(tmpl.get("target", 1))),
		"reward": maxi(50, int(tmpl.get("reward", 100))),
		"mult": maxi(1, mult),
		"icon": String(tmpl.get("icon", "nook_stamp")),
		"ready_notified": false,
	}


func get_plus_card_progress(slot: int) -> int:
	if slot < 0 or slot >= active_plus_cards.size():
		return 0
	var c := active_plus_cards[slot] as Dictionary
	return maxi(0, get_stat(String(c.get("stat", ""))) - int(c.get("start_val", 0)))


func can_claim_plus_card(slot: int) -> bool:
	if slot < 0 or slot >= active_plus_cards.size():
		return false
	var c := active_plus_cards[slot] as Dictionary
	return get_plus_card_progress(slot) >= int(c.get("target", 1))


func claim_plus_card(slot: int, wallet: IsleWalletScript, world_seed: int) -> Dictionary:
	if not can_claim_plus_card(slot) or wallet == null or db == null:
		return {"ok": false, "reason": "not_complete"}
	var c := active_plus_cards[slot] as Dictionary
	var total := int(c.get("reward", 100)) * int(c.get("mult", 1))
	if not wallet.add_miles(total):
		return {"ok": false, "reason": "miles_cap"}
	# Deal fresh replacement card immediately (ACNH Nook Miles+ infinite loop!)
	plus_deal_seq += 1
	var rng := IsleRngScript.for_stream(world_seed, "miles_plus_refill", plus_day_key, str(plus_deal_seq))
	var used_ids: Dictionary = {}
	for i in range(active_plus_cards.size()):
		if i != slot:
			used_ids[String((active_plus_cards[i] as Dictionary).get("id", ""))] = true
	var candidates: Array = []
	for tmpl in db.miles_plus_pool:
		var tid := String((tmpl as Dictionary).get("id", ""))
		if not used_ids.has(tid):
			candidates.append(tmpl)
	if candidates.is_empty():
		candidates = db.miles_plus_pool
	var picked: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)] as Dictionary
	active_plus_cards[slot] = _build_plus_card(slot, picked, 1)
	return {"ok": true, "reward": total, "new_card": active_plus_cards[slot]}


func count_claimable_total() -> int:
	var n := 0
	for i in range(active_plus_cards.size()):
		if can_claim_plus_card(i):
			n += 1
	if db != null:
		for m in db.milestones:
			var md := m as Dictionary
			var mid := String(md.get("id", ""))
			var tiers: Array = md.get("tiers", []) as Array
			for ti in range(tiers.size()):
				if can_claim_tier(mid, ti):
					n += 1
	return n


func set_passport_title(pref: String, suff: String) -> bool:
	if not unlocked_prefixes.has(pref) or not unlocked_suffixes.has(suff):
		return false
	equipped_prefix = pref
	equipped_suffix = suff
	return true


func get_full_title() -> String:
	return "%s%s" % [equipped_prefix, equipped_suffix]


func to_dict() -> Dictionary:
	return {
		"stats": stats.duplicate(true),
		"claimed_tiers": claimed_tiers.duplicate(true),
		"active_plus_cards": active_plus_cards.duplicate(true),
		"plus_day_key": plus_day_key,
		"plus_deal_seq": plus_deal_seq,
		"unlocked_prefixes": unlocked_prefixes.duplicate(),
		"unlocked_suffixes": unlocked_suffixes.duplicate(),
		"equipped_prefix": equipped_prefix,
		"equipped_suffix": equipped_suffix,
	}


func from_dict(d: Dictionary) -> void:
	stats.clear()
	var raw_stats: Variant = d.get("stats", {})
	if raw_stats is Dictionary:
		for sk in (raw_stats as Dictionary).keys():
			stats[String(sk)] = maxi(0, int((raw_stats as Dictionary)[sk]))

	# Sanitize claimed_tiers strictly against authoritative db.milestones (canonical Array of {tier, date}!)
	var ms_by_id: Dictionary = {}
	var valid_prefixes: Dictionary = {}
	var valid_suffixes: Dictionary = {}
	var def_prefs: Array = db.l10n.get("title_prefixes_default", ["初来乍到的", "悠闲的", "热爱自然的", "早起的"]) as Array if db != null else ["初来乍到的", "悠闲的", "热爱自然的", "早起的"]
	var def_suffs: Array = db.l10n.get("title_suffixes_default", ["岛民", "露营客", "拾荒者", "漫步者"]) as Array if db != null else ["岛民", "露营客", "拾荒者", "漫步者"]
	for dp in def_prefs:
		valid_prefixes[String(dp)] = true
	for ds in def_suffs:
		valid_suffixes[String(ds)] = true
	if db != null:
		for m in db.milestones:
			if m is Dictionary:
				var md := m as Dictionary
				ms_by_id[String(md.get("id", ""))] = md
	claimed_tiers.clear()
	var raw_ct: Variant = d.get("claimed_tiers", {})
	if raw_ct is Dictionary:
		for mid_k in (raw_ct as Dictionary).keys():
			var mid := String(mid_k)
			if not ms_by_id.has(mid) and db != null:
				continue
			var tiers_arr: Array = ms_by_id[mid].get("tiers", []) as Array if ms_by_id.has(mid) else []
			var tiers_len := tiers_arr.size() if ms_by_id.has(mid) else 5
			var raw_sub: Variant = (raw_ct as Dictionary)[mid_k]
			var clean_arr: Array = []
			var seen_t: Dictionary = {}
			if raw_sub is Array:
				for item in (raw_sub as Array):
					if not (item is Dictionary):
						continue
					var ti := int((item as Dictionary).get("tier", -1))
					if ti >= 0 and ti < tiers_len and not seen_t.has(ti):
						seen_t[ti] = true
						clean_arr.append({"tier": ti, "date": String((item as Dictionary).get("date", ""))})
			elif raw_sub is Dictionary:
				for tk in (raw_sub as Dictionary).keys():
					var ti := int(String(tk))
					if ti >= 0 and ti < tiers_len and not seen_t.has(ti):
						seen_t[ti] = true
						clean_arr.append({"tier": ti, "date": String((raw_sub as Dictionary)[tk])})
			if not clean_arr.is_empty():
				claimed_tiers[mid] = clean_arr
				if ms_by_id.has(mid):
					for entry in clean_arr:
						var ti2 := int((entry as Dictionary)["tier"])
						var td: Dictionary = tiers_arr[ti2] as Dictionary
						var tp := String(td.get("prefix", ""))
						var ts := String(td.get("suffix", ""))
						if not tp.is_empty(): valid_prefixes[tp] = true
						if not ts.is_empty(): valid_suffixes[ts] = true

	# Re-bind active Miles+ cards strictly against authoritative db.miles_plus_pool (unique IDs + legal mults!)
	active_plus_cards.clear()
	var pool_by_id: Dictionary = {}
	var pool_ids: Array[String] = []
	if db != null:
		for tmpl in db.miles_plus_pool:
			if tmpl is Dictionary:
				var tid := String((tmpl as Dictionary).get("id", ""))
				if not tid.is_empty():
					pool_by_id[tid] = tmpl
					pool_ids.append(tid)
	plus_day_key = int(d.get("plus_day_key", -1))
	plus_deal_seq = maxi(0, int(d.get("plus_deal_seq", 0)))
	var seen_ids: Dictionary = {}
	var raw_cards: Variant = d.get("active_plus_cards", [])
	if raw_cards is Array:
		for i in range(mini(5, (raw_cards as Array).size())):
			var rc: Variant = (raw_cards as Array)[i]
			if not (rc is Dictionary):
				continue
			var rcd := rc as Dictionary
			var cid := String(rcd.get("id", ""))
			if not pool_by_id.has(cid) or seen_ids.has(cid):
				continue
			seen_ids[cid] = true
			var auth: Dictionary = pool_by_id[cid] as Dictionary
			var slot_i := active_plus_cards.size()
			var raw_m := int(rcd.get("mult", 1))
			var safe_m := 1
			if slot_i == 0 and raw_m == 5:
				safe_m = 5
			elif (slot_i == 1 or slot_i == 2) and raw_m == 2:
				safe_m = 2
			active_plus_cards.append({
				"slot": slot_i,
				"id": cid,
				"title": String(auth.get("title", "")),
				"stat": String(auth.get("stat", "")),
				"start_val": maxi(0, int(rcd.get("start_val", 0))),
				"target": maxi(1, int(auth.get("target", 1))),
				"reward": maxi(50, int(auth.get("reward", 100))),
				"mult": safe_m,
				"icon": String(auth.get("icon", "nook_stamp")),
				"ready_notified": bool(rcd.get("ready_notified", false)),
			})
	# Backfill missing cards cleanly to 5 unique cards if daily deck was already dealt
	if plus_day_key >= 0 and active_plus_cards.size() < 5 and not pool_ids.is_empty():
		for pid in pool_ids:
			if active_plus_cards.size() >= 5:
				break
			if seen_ids.has(pid):
				continue
			seen_ids[pid] = true
			var auth: Dictionary = pool_by_id[pid] as Dictionary
			var stat_k := String(auth.get("stat", ""))
			active_plus_cards.append({
				"slot": active_plus_cards.size(),
				"id": pid,
				"title": String(auth.get("title", "")),
				"stat": stat_k,
				"start_val": get_stat(stat_k),
				"target": maxi(1, int(auth.get("target", 1))),
				"reward": maxi(50, int(auth.get("reward", 100))),
				"mult": 1,
				"icon": String(auth.get("icon", "nook_stamp")),
				"ready_notified": false,
			})

	# Re-derive unlocked title words strictly from starter set + claimed milestones!
	unlocked_prefixes.clear()
	for pk in valid_prefixes.keys():
		unlocked_prefixes.append(String(pk))
	unlocked_suffixes.clear()
	for sk2 in valid_suffixes.keys():
		unlocked_suffixes.append(String(sk2))
	var req_pref := String(d.get("equipped_prefix", ""))
	if req_pref.ends_with("叮当的"):
		req_pref = "腰缠万贯的"
	var req_suff := String(d.get("equipped_suffix", ""))
	equipped_prefix = req_pref if unlocked_prefixes.has(req_pref) else unlocked_prefixes[0]
	equipped_suffix = req_suff if unlocked_suffixes.has(req_suff) else unlocked_suffixes[0]


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if plus_day_key >= 0 and active_plus_cards.size() != 5:
		errs.append("invalid_plus_deck_size")
	var seen: Dictionary = {}
	var pool_ids: Dictionary = {}
	if db != null:
		for tmpl in db.miles_plus_pool:
			if tmpl is Dictionary:
				pool_ids[String((tmpl as Dictionary).get("id", ""))] = true
	for i in range(active_plus_cards.size()):
		var c: Variant = active_plus_cards[i]
		if not (c is Dictionary):
			errs.append("invalid_plus_card")
			break
		var cd := c as Dictionary
		var cid := String(cd.get("id", ""))
		if cid.is_empty() or seen.has(cid) or (not pool_ids.is_empty() and not pool_ids.has(cid)):
			errs.append("invalid_or_duplicate_plus_id")
			break
		seen[cid] = true
		var mv := int(cd.get("mult", 1))
		var ok_m := (mv == 1) or (i == 0 and mv == 5) or ((i == 1 or i == 2) and mv == 2)
		if not ok_m:
			errs.append("invalid_plus_slot_mult")
			break
	if not unlocked_prefixes.has(equipped_prefix) or not unlocked_suffixes.has(equipped_suffix):
		errs.append("unowned_equipped_title")
	return errs
