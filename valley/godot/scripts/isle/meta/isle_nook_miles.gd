extends RefCounted
class_name IsleNookMiles
## MaiValley Life Marks & Excursion Stamp Passbook (生活印记 · 游园集章手帐):
## - Sequential Day-1 Arrival Excursion Guide (6 gentle homestead steps for two-resident mode)
## - 5 daily excursion tickets w/ x5 / x2 bonus multipliers, biome/tool filtering, 1/day free swap & instant refill
## - Multi-tier rubber-stamp milestones w/ smart claimable-first sorting & passport title unlocks
## - Pinned wish reward tracking for direct 3rd-tab redemption.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

const MAX_DAILY_REROLLS: int = 1

var db: IsleContentDBScript
var stats: Dictionary = {} # stat_key -> int lifetime count
var claimed_tiers: Dictionary = {} # milestone_id -> Array[Dictionary {tier, date}]
var active_plus_cards: Array = [] # 5 dicts: {slot, id, title, place, stat, start_val, target, reward, mult, icon, pip_icon, pips_max, ready_notified}
var plus_day_key: int = -1
var plus_deal_seq: int = 0
var unlocked_prefixes: Array[String] = []
var unlocked_suffixes: Array[String] = []
var equipped_prefix: String = "初来乍到的"
var equipped_suffix: String = "岛民"

var claimed_arrival_steps: Array[String] = []
var reroll_day_key: int = -1
var reroll_high_water_dk: int = -1
var rerolls_used_today: int = 0
var pinned_offer_id: String = "be_a_chef_recipes"
var runtime_context: Dictionary = {} # Non-persisted live world context (is_lake, manager_only, tools, cooking, crops)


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


func set_runtime_context(ctx: Dictionary, world_seed: int = 0, allow_mutate_cards: bool = false) -> void:
	runtime_context = ctx.duplicate(true)
	if allow_mutate_cards and plus_day_key >= 0 and not active_plus_cards.is_empty():
		sanitize_active_cards_for_context(world_seed, runtime_context)


func has_biome_illegal_active_card(ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = ctx if not ctx.is_empty() else runtime_context
	if not bool(eff.get("is_lake", false)) or db == null or active_plus_cards.is_empty():
		return false
	var pool_by_id: Dictionary = {}
	for tmpl_v in db.miles_plus_pool:
		if tmpl_v is Dictionary:
			pool_by_id[String((tmpl_v as Dictionary).get("id", ""))] = tmpl_v
	for cd_v in active_plus_cards:
		if cd_v is Dictionary:
			var cid := String((cd_v as Dictionary).get("id", ""))
			var tmpl: Dictionary = pool_by_id.get(cid, cd_v) as Dictionary
			if String(tmpl.get("biome", "any")) == "island":
				return true
	return false


func set_stat_max(stat_key: String, target_val: int) -> Array:
	var prev := int(stats.get(stat_key, 0))
	if target_val <= prev:
		return []
	return record_stat(stat_key, target_val - prev)


func record_stat(stat_key: String, delta: int = 1) -> Array:
	## Increments stat and returns any newly completed (unclaimed) ticket/arrival/milestone notifications.
	if delta <= 0 or stat_key.is_empty():
		return []
	var prev_forage := get_stat("arrival_foraged")
	var prev := int(stats.get(stat_key, 0))
	var cur := prev + delta
	stats[stat_key] = cur
	var newly_ready: Array = []

	if db != null and is_arrival_guide_active():
		var cur_forage := get_stat("arrival_foraged")
		for ag_v in db.arrival_guide_steps:
			var ag := ag_v as Dictionary
			var sid := String(ag.get("id", ""))
			if claimed_arrival_steps.has(sid):
				continue
			var ast := String(ag.get("stat", ""))
			var atgt := maxi(1, int(ag.get("target", 1)))
			if ast == stat_key and prev < atgt and cur >= atgt:
				newly_ready.append({"kind": "arrival_step", "id": sid, "title": String(ag.get("title", ""))})
			elif ast == "arrival_foraged" and (stat_key == "fruit_picked" or stat_key == "branches_picked") and prev_forage < atgt and cur_forage >= atgt:
				newly_ready.append({"kind": "arrival_step", "id": sid, "title": String(ag.get("title", ""))})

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
			if not is_milestone_visible(md):
				continue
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
	if stat_key == "arrival_foraged":
		return int(stats.get("fruit_picked", 0)) + int(stats.get("branches_picked", 0))
	return int(stats.get(stat_key, 0))


# =============================================================================
# Day-1 Sequential Arrival Excursion Guide
# =============================================================================
func is_arrival_guide_active(ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = ctx if not ctx.is_empty() else runtime_context
	if not bool(eff.get("manager_only", false)):
		return false
	if db == null or db.arrival_guide_steps.is_empty():
		return false
	return claimed_arrival_steps.size() < db.arrival_guide_steps.size()


func get_visible_arrival_steps(max_count: int = 4) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null:
		return out
	for ag_v in db.arrival_guide_steps:
		if not (ag_v is Dictionary):
			continue
		var ag := ag_v as Dictionary
		var sid := String(ag.get("id", ""))
		if sid.is_empty() or claimed_arrival_steps.has(sid):
			continue
		out.append(ag)
		if out.size() >= max_count:
			break
	return out


func get_arrival_step_progress(step_id: String) -> int:
	if db == null:
		return 0
	var sd := db.get_arrival_step(step_id)
	if sd.is_empty():
		return 0
	return maxi(0, get_stat(String(sd.get("stat", ""))))


func can_claim_arrival_step(step_id: String) -> bool:
	if db == null or claimed_arrival_steps.has(step_id):
		return false
	var sd := db.get_arrival_step(step_id)
	if sd.is_empty():
		return false
	var tgt := maxi(1, int(sd.get("target", 1)))
	return get_stat(String(sd.get("stat", ""))) >= tgt


func claim_arrival_step(step_id: String, wallet: IsleWalletScript) -> Dictionary:
	if not can_claim_arrival_step(step_id) or wallet == null or db == null:
		return {"ok": false, "reason": "not_claimable"}
	var sd := db.get_arrival_step(step_id)
	var reward := maxi(50, int(sd.get("reward", 200)))
	if not wallet.add_miles(reward):
		return {"ok": false, "reason": "miles_cap"}
	claimed_arrival_steps.append(step_id)
	var done_all := claimed_arrival_steps.size() >= db.arrival_guide_steps.size()
	return {
		"ok": true,
		"step_id": step_id,
		"title": String(sd.get("title", "")),
		"reward": reward,
		"completed_all": done_all,
	}


# =============================================================================
# Stamp Milestones & Smart Visibility / Sorting
# =============================================================================
func is_milestone_visible(md: Dictionary, ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = ctx if not ctx.is_empty() else runtime_context
	var mid := String(md.get("id", ""))
	if bool(md.get("legacy_only", false)) and bool(eff.get("manager_only", false)):
		# Hide obsolete campfire-naming milestone in two-resident homesteads unless somehow claimed
		if not claimed_tiers.has(mid):
			return false
	if String(md.get("biome", "any")) == "island" and bool(eff.get("is_lake", false)):
		if not claimed_tiers.has(mid):
			return false
	return true


func has_claimable_tier(mid: String) -> bool:
	if db == null:
		return false
	var md := db.get_milestone(mid)
	if md.is_empty():
		return false
	var tiers: Array = md.get("tiers", []) as Array
	for ti in range(tiers.size()):
		if can_claim_tier(mid, ti):
			return true
	return false


func is_all_tiers_claimed(mid: String) -> bool:
	if db == null:
		return false
	var md := db.get_milestone(mid)
	if md.is_empty():
		return false
	var tiers: Array = md.get("tiers", []) as Array
	if tiers.is_empty():
		return true
	for ti in range(tiers.size()):
		if not is_tier_claimed(mid, ti):
			return false
	return true


func get_sorted_visible_milestones(ctx: Dictionary = {}) -> Array[Dictionary]:
	var ready_list: Array[Dictionary] = []
	var active_list: Array[Dictionary] = []
	var done_list: Array[Dictionary] = []
	if db == null:
		return ready_list
	for m in db.milestones:
		if not (m is Dictionary):
			continue
		var md := m as Dictionary
		if not is_milestone_visible(md, ctx):
			continue
		var mid := String(md.get("id", ""))
		if has_claimable_tier(mid):
			ready_list.append(md)
		elif is_all_tiers_claimed(mid):
			done_list.append(md)
		else:
			active_list.append(md)
	var out: Array[Dictionary] = []
	out.append_array(ready_list)
	out.append_array(active_list)
	out.append_array(done_list)
	return out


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


# =============================================================================
# Daily Excursion Tickets (Miles+) w/ Biome/Tool Filtering & 1/Day Free Swap
# =============================================================================
func is_plus_template_eligible(tmpl: Dictionary, ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = ctx if not ctx.is_empty() else runtime_context
	if eff.is_empty():
		# Legacy / headless unit-test fallback when no live world context was provided
		if bool(tmpl.get("requires_cooking", false)) or bool(tmpl.get("requires_crops", false)):
			return false
		return true
	if String(tmpl.get("biome", "any")) == "island" and bool(eff.get("is_lake", false)):
		return false
	var req_tool := String(tmpl.get("requires_tool", ""))
	if req_tool == "rod" and not bool(eff.get("has_rod", true)):
		return false
	if req_tool == "net" and not bool(eff.get("has_net", true)):
		return false
	if req_tool == "axe" and not bool(eff.get("has_axe", true)):
		return false
	if req_tool in ["can", "watering_can"] and not bool(eff.get("has_can", true)):
		return false
	if bool(tmpl.get("requires_cooking", false)) and not bool(eff.get("cooking_unlocked", false)):
		return false
	if bool(tmpl.get("requires_crops", false)) and not bool(eff.get("has_crops", false)):
		return false
	return true


func _eligible_plus_pool(ctx: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null:
		return out
	for tmpl_v in db.miles_plus_pool:
		if tmpl_v is Dictionary:
			var td := tmpl_v as Dictionary
			if is_plus_template_eligible(td, ctx):
				out.append(td)
	if out.is_empty():
		for tmpl_v2 in db.miles_plus_pool:
			if tmpl_v2 is Dictionary and String((tmpl_v2 as Dictionary).get("biome", "any")) != "island":
				out.append(tmpl_v2 as Dictionary)
	return out


func refresh_daily_plus_cards(day_key: int, world_seed: int, ctx: Dictionary = {}) -> void:
	if db == null or db.miles_plus_pool.is_empty():
		return
	if not ctx.is_empty():
		runtime_context = ctx.duplicate(true)
	# Strictly monotonic forward-only refresh: backward clock rollback can NEVER re-deal x5/x2 bonuses!
	if day_key <= plus_day_key and active_plus_cards.size() == 5:
		sanitize_active_cards_for_context(world_seed, runtime_context)
		return
	plus_day_key = day_key
	active_plus_cards.clear()
	var rng := IsleRngScript.for_stream(world_seed, "miles_plus_daily", day_key)
	var pool: Array = _eligible_plus_pool(runtime_context)
	rng.shuffle(pool)
	for slot in range(5):
		var tmpl: Dictionary = pool[slot % pool.size()] as Dictionary
		var mult := 5 if slot == 0 else (2 if slot <= 2 else 1)
		active_plus_cards.append(_build_plus_card(slot, tmpl, mult))


func sanitize_active_cards_for_context(world_seed: int, ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = ctx if not ctx.is_empty() else runtime_context
	if eff.is_empty() or db == null or active_plus_cards.is_empty():
		return false
	var pool_by_id: Dictionary = {}
	for tmpl_v in db.miles_plus_pool:
		if tmpl_v is Dictionary:
			pool_by_id[String((tmpl_v as Dictionary).get("id", ""))] = tmpl_v
	var used_ids: Dictionary = {}
	for c_v in active_plus_cards:
		if c_v is Dictionary:
			used_ids[String((c_v as Dictionary).get("id", ""))] = true
	var changed := false
	var elig_pool := _eligible_plus_pool(eff)
	for slot in range(active_plus_cards.size()):
		var cd := active_plus_cards[slot] as Dictionary
		var cid := String(cd.get("id", ""))
		var tmpl: Dictionary = pool_by_id.get(cid, cd) as Dictionary
		# Never swap out an impossible-biome card like mp_shells_3 without replacing it;
		# for tool-gated cards, only keep if already completed or eligible, swap if impossible biome!
		var biome_illegal := (String(tmpl.get("biome", "any")) == "island" and bool(eff.get("is_lake", false)))
		if not biome_illegal:
			continue
		var candidates: Array[Dictionary] = []
		for cand in elig_pool:
			var cand_id := String(cand.get("id", ""))
			if not used_ids.has(cand_id):
				candidates.append(cand)
		if candidates.is_empty():
			continue
		var rng := IsleRngScript.for_stream(world_seed, "miles_ctx_fix", plus_day_key, str(slot))
		var picked: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
		used_ids.erase(cid)
		used_ids[String(picked.get("id", ""))] = true
		active_plus_cards[slot] = _build_plus_card(slot, picked, int(cd.get("mult", 1)))
		changed = true
	return changed


func _build_plus_card(slot: int, tmpl: Dictionary, mult: int) -> Dictionary:
	var sk := String(tmpl.get("stat", ""))
	var tgt := maxi(1, int(tmpl.get("target", 1)))
	var ic := String(tmpl.get("icon", "nook_stamp"))
	return {
		"slot": slot,
		"id": String(tmpl.get("id", "")),
		"title": String(tmpl.get("title", "")),
		"place": String(tmpl.get("place", "日常")),
		"stat": sk,
		"start_val": get_stat(sk),
		"target": tgt,
		"reward": maxi(50, int(tmpl.get("reward", 100))),
		"mult": maxi(1, mult),
		"icon": ic,
		"pip_icon": String(tmpl.get("pip_icon", ic)),
		"pips_max": clampi(int(tmpl.get("pips_max", mini(5, tgt))), 1, 5),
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


func claim_plus_card(slot: int, wallet: IsleWalletScript, world_seed: int, ctx: Dictionary = {}) -> Dictionary:
	if not can_claim_plus_card(slot) or wallet == null or db == null:
		return {"ok": false, "reason": "not_complete"}
	if not ctx.is_empty():
		runtime_context = ctx.duplicate(true)
	var c := active_plus_cards[slot] as Dictionary
	var total := int(c.get("reward", 100)) * int(c.get("mult", 1))
	if not wallet.add_miles(total):
		return {"ok": false, "reason": "miles_cap"}
	# Deal fresh replacement ticket immediately!
	plus_deal_seq += 1
	var rng := IsleRngScript.for_stream(world_seed, "miles_plus_refill", plus_day_key, str(plus_deal_seq))
	var used_ids: Dictionary = {}
	for i in range(active_plus_cards.size()):
		if i != slot:
			used_ids[String((active_plus_cards[i] as Dictionary).get("id", ""))] = true
	var elig_pool := _eligible_plus_pool(runtime_context)
	var candidates: Array = []
	for tmpl in elig_pool:
		var tid := String(tmpl.get("id", ""))
		if not used_ids.has(tid):
			candidates.append(tmpl)
	if candidates.is_empty():
		for tmpl_all in db.miles_plus_pool:
			var tid2 := String((tmpl_all as Dictionary).get("id", ""))
			if not used_ids.has(tid2) and (not bool(runtime_context.get("is_lake", false)) or String((tmpl_all as Dictionary).get("biome", "any")) != "island"):
				candidates.append(tmpl_all)
	if candidates.is_empty():
		candidates = elig_pool if not elig_pool.is_empty() else db.miles_plus_pool
	var picked: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)] as Dictionary
	active_plus_cards[slot] = _build_plus_card(slot, picked, 1)
	return {"ok": true, "reward": total, "new_card": active_plus_cards[slot]}


func get_rerolls_remaining(cur_day_key: int, high_water_dk: int = -1) -> int:
	if cur_day_key < 0:
		return 0
	if high_water_dk >= 0 and cur_day_key < high_water_dk:
		return 0
	var hw := maxi(reroll_day_key, reroll_high_water_dk)
	if cur_day_key < hw:
		return 0
	if cur_day_key > reroll_day_key:
		return MAX_DAILY_REROLLS
	return maxi(0, MAX_DAILY_REROLLS - rerolls_used_today)


func reroll_plus_card(slot: int, world_seed: int, cur_day_key: int, high_water_dk: int = -1, ctx: Dictionary = {}) -> Dictionary:
	if db == null or slot < 0 or slot >= active_plus_cards.size():
		return {"ok": false, "reason": "invalid_slot"}
	if can_claim_plus_card(slot):
		return {"ok": false, "reason": "already_complete"}
	if get_rerolls_remaining(cur_day_key, high_water_dk) <= 0:
		return {"ok": false, "reason": "no_rerolls_left"}
	if not ctx.is_empty():
		runtime_context = ctx.duplicate(true)
	var old_card := active_plus_cards[slot] as Dictionary
	var keep_mult := maxi(1, int(old_card.get("mult", 1)))
	var used_ids: Dictionary = {}
	for i in range(active_plus_cards.size()):
		used_ids[String((active_plus_cards[i] as Dictionary).get("id", ""))] = true
	var elig_pool := _eligible_plus_pool(runtime_context)
	var candidates: Array[Dictionary] = []
	for tmpl in elig_pool:
		if not used_ids.has(String(tmpl.get("id", ""))):
			candidates.append(tmpl)
	if candidates.is_empty():
		return {"ok": false, "reason": "no_candidates"}
	plus_deal_seq += 1
	var rng := IsleRngScript.for_stream(world_seed, "miles_plus_reroll", cur_day_key, str(plus_deal_seq))
	var picked: Dictionary = candidates[rng.randi_range(0, candidates.size() - 1)]
	active_plus_cards[slot] = _build_plus_card(slot, picked, keep_mult)
	if cur_day_key > reroll_day_key:
		rerolls_used_today = 1
	else:
		rerolls_used_today += 1
	reroll_day_key = cur_day_key
	reroll_high_water_dk = maxi(reroll_high_water_dk, maxi(cur_day_key, high_water_dk))
	return {"ok": true, "slot": slot, "new_card": active_plus_cards[slot], "remaining": get_rerolls_remaining(cur_day_key, high_water_dk)}


func count_claimable_today(ctx: Dictionary = {}) -> int:
	var n := 0
	if is_arrival_guide_active(ctx):
		for ag in get_visible_arrival_steps(4):
			if can_claim_arrival_step(String(ag.get("id", ""))):
				n += 1
		return n
	for i in range(active_plus_cards.size()):
		if can_claim_plus_card(i):
			n += 1
	return n


func count_claimable_stamps(ctx: Dictionary = {}) -> int:
	var n := 0
	if db != null:
		for m in db.milestones:
			var md := m as Dictionary
			if not is_milestone_visible(md, ctx):
				continue
			var mid := String(md.get("id", ""))
			var tiers: Array = md.get("tiers", []) as Array
			for ti in range(tiers.size()):
				if can_claim_tier(mid, ti):
					n += 1
	return n


func count_claimable_total(ctx: Dictionary = {}) -> int:
	return count_claimable_today(ctx) + count_claimable_stamps(ctx)


func set_pinned_offer(offer_id: String) -> bool:
	var clean := offer_id.strip_edges()
	if clean.is_empty():
		return false
	pinned_offer_id = clean
	return true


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
		"claimed_arrival_steps": claimed_arrival_steps.duplicate(),
		"reroll_day_key": reroll_day_key,
		"reroll_high_water_dk": reroll_high_water_dk,
		"rerolls_used_today": rerolls_used_today,
		"pinned_offer_id": pinned_offer_id,
	}


func from_dict(d: Dictionary) -> void:
	stats.clear()
	var raw_stats: Variant = d.get("stats", {})
	if raw_stats is Dictionary:
		for sk in (raw_stats as Dictionary).keys():
			stats[String(sk)] = maxi(0, int((raw_stats as Dictionary)[sk]))

	# Sanitize claimed_arrival_steps strictly against authoritative db.arrival_guide_steps
	claimed_arrival_steps.clear()
	var valid_ag: Dictionary = {}
	if db != null:
		for ag_v in db.arrival_guide_steps:
			if ag_v is Dictionary:
				var ag_id := String((ag_v as Dictionary).get("id", ""))
				if not ag_id.is_empty():
					valid_ag[ag_id] = true
	var raw_ag: Variant = d.get("claimed_arrival_steps", [])
	if raw_ag is Array:
		var seen_ag: Dictionary = {}
		for s_it in (raw_ag as Array):
			var sid := String(s_it)
			if not sid.is_empty() and not seen_ag.has(sid) and (valid_ag.is_empty() or valid_ag.has(sid)):
				seen_ag[sid] = true
				claimed_arrival_steps.append(sid)

	reroll_day_key = int(d.get("reroll_day_key", -1))
	reroll_high_water_dk = maxi(reroll_day_key, int(d.get("reroll_high_water_dk", -1)))
	rerolls_used_today = clampi(int(d.get("rerolls_used_today", 0)), 0, MAX_DAILY_REROLLS)
	var raw_pin := String(d.get("pinned_offer_id", "be_a_chef_recipes")).strip_edges()
	pinned_offer_id = raw_pin if not raw_pin.is_empty() else "be_a_chef_recipes"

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
			var tgt_a := maxi(1, int(auth.get("target", 1)))
			var ic_a := String(auth.get("icon", "nook_stamp"))
			active_plus_cards.append({
				"slot": slot_i,
				"id": cid,
				"title": String(auth.get("title", "")),
				"place": String(auth.get("place", "日常")),
				"stat": String(auth.get("stat", "")),
				"start_val": maxi(0, int(rcd.get("start_val", 0))),
				"target": tgt_a,
				"reward": maxi(50, int(auth.get("reward", 100))),
				"mult": safe_m,
				"icon": ic_a,
				"pip_icon": String(auth.get("pip_icon", ic_a)),
				"pips_max": clampi(int(auth.get("pips_max", mini(5, tgt_a))), 1, 5),
				"ready_notified": bool(rcd.get("ready_notified", false)),
			})
	# Backfill missing cards cleanly to 5 unique cards if daily deck was already dealt
	if plus_day_key >= 0 and active_plus_cards.size() < 5 and not pool_ids.is_empty():
		for pid in pool_ids:
			if active_plus_cards.size() >= 5:
				break
			if seen_ids.has(pid):
				continue
			var auth: Dictionary = pool_by_id[pid] as Dictionary
			if not is_plus_template_eligible(auth):
				continue
			seen_ids[pid] = true
			active_plus_cards.append(_build_plus_card(active_plus_cards.size(), auth, 1))
		for pid2 in pool_ids:
			if active_plus_cards.size() >= 5:
				break
			if seen_ids.has(pid2):
				continue
			seen_ids[pid2] = true
			active_plus_cards.append(_build_plus_card(active_plus_cards.size(), pool_by_id[pid2] as Dictionary, 1))

	if not runtime_context.is_empty():
		sanitize_active_cards_for_context(0, runtime_context)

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
