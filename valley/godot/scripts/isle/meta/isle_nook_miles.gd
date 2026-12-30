extends RefCounted
class_name IsleNookMiles
## MaiValley Life Marks & Pomodoro Focus Passbook (生活印记 · 游园集章与静心专注手帐):
## - Sequential Day-1 Arrival Excursion Guide (6 gentle homestead steps for two-resident mode)
## - 3 daily seasonal/weather-weighted excursion notes (200 印记 each, claim-in-place without refill, +100 full-clear tail bonus)
## - Quiet sleep & 05:00 day-rollover auto-archiving so unclaimed marks never nag or expire
## - Zero-interaction 1-click Pomodoro Focus Companion (15 / 25 / 45 min, monotonic wall-clock safe)
## - Multi-tier rubber-stamp milestones w/ smart claimable-first sorting & passport title unlocks.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleResidentStateScript = preload("res://scripts/isle/core/isle_resident_state.gd")

const DAILY_PLUS_CARD_COUNT: int = 3
const PLUS_FULL_CLEAR_BONUS: int = 100
const MAX_DAILY_REROLLS: int = 1
const FOCUS_DIRTY_INTERVAL_SEC: float = 15.0
const FOCUS_PRESET_ORDER: Array[int] = [15, 25, 45]
const FOCUS_PRESETS: Dictionary = {
	15: 150,
	25: 300,
	45: 550,
}
const MAX_PENDING_TABLETOP_GIFTS: int = 32
const MAX_DELIVERED_TABLETOP_DROP_UIDS: int = 128

var db: IsleContentDBScript
var stats: Dictionary = {} # stat_key -> int lifetime count
var claimed_tiers: Dictionary = {} # milestone_id -> Array[Dictionary {tier, date}]
var active_plus_cards: Array = [] # 3 dicts: {slot, id, title, place, stat, start_val, target, reward, mult, claimed, icon, pip_icon, pips_max, ready_notified}
var plus_day_key: int = -1
var plus_deal_seq: int = 0
var plus_bonus_claimed: bool = false
var unlocked_prefixes: Array[String] = []
var unlocked_suffixes: Array[String] = []
var equipped_prefix: String = "初来乍到的"
var equipped_suffix: String = "岛民"

var claimed_arrival_steps: Array[String] = []
var reroll_day_key: int = -1
var reroll_high_water_dk: int = -1
var rerolls_used_today: int = 0
var pinned_offer_id: String = "be_a_chef_recipes"

# Pomodoro Focus Companion state (persisted inside nook_miles module, monotonic runtime tick)
var preferred_focus_minutes: int = 25
var focus_active: bool = false
var focus_co_presence: bool = true
var focus_minutes: int = 25
var focus_target_sec: int = 1500
var focus_elapsed_sec: float = 0.0
var focus_today_day_key: int = -1
var focus_today_count: int = 0
var focus_today_minutes: int = 0
var _focus_last_tick_ms: int = 0
var _focus_anchor_ms: int = 0
var _focus_base_elapsed_sec: float = 0.0
var _focus_last_dirty_sec: float = 0.0
var focus_progress_dirty: bool = false
var focus_dirty_callback: Callable = Callable()
var _bound_session = null

var runtime_context: Dictionary = {} # Non-persisted live world context (is_lake, is_raining, manager_only, tools, cooking, crops)
var harbor_identity: IsleHarborIdentityScript = IsleHarborIdentityScript.new()
var harbor_escrow: Array[Dictionary] = [] # Crash-safe Harbor placed furniture & unclaimed ground drops (omitted from save when empty!)
# Room-scoped claims survive loss of either the claim broadcast or the acknowledgement.
var trusted_guest_tiers: Dictionary = {}
var home_recovery: Dictionary = {}
var home_pending: Dictionary = {}
var home_receipts: Dictionary = {}
var gift_reservations: Dictionary = {}
var unsettled_deliveries: Dictionary = {}
var gift_owner_cids: Dictionary = {} # drop_uid -> owner_cid for Harbor/Visit gift claims (omitted when empty!)
var pending_tabletop_gifts: Dictionary = {} # drop_uid -> Dictionary persisted recipient tabletop gift recovery queue (omitted when empty!)
var delivered_tabletop_drop_uids: Array[String] = [] # Bounded delivered drop_uid log preventing duplicate delivery on reconnect/reboot (omitted when empty!)
var _miles_plus_by_id: Dictionary = {} # Cached template lookup by id
var _import_errors: Array[String] = []


func setup(p_db: IsleContentDBScript) -> void:
	db = p_db
	_import_errors.clear()
	_rebuild_plus_pool_index()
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
	_refresh_active_plus_card_labels()


func reset_fresh(_seed: int = 0) -> void:
	stats.clear()
	claimed_tiers.clear()
	active_plus_cards.clear()
	plus_day_key = -1
	plus_deal_seq = 0
	plus_bonus_claimed = false
	claimed_arrival_steps.clear()
	reroll_day_key = -1
	reroll_high_water_dk = -1
	rerolls_used_today = 0
	pinned_offer_id = "be_a_chef_recipes"
	preferred_focus_minutes = 25
	focus_active = false
	focus_co_presence = true
	focus_minutes = 25
	focus_target_sec = 1500
	focus_elapsed_sec = 0.0
	focus_today_day_key = -1
	focus_today_count = 0
	focus_today_minutes = 0
	_focus_last_tick_ms = 0
	_focus_anchor_ms = 0
	_focus_base_elapsed_sec = 0.0
	_focus_last_dirty_sec = 0.0
	focus_progress_dirty = false
	runtime_context.clear()
	if harbor_identity == null:
		harbor_identity = IsleHarborIdentityScript.new()
	harbor_identity.reset_fresh()
	harbor_escrow.clear()
	trusted_guest_tiers.clear()
	home_pending.clear()
	home_recovery.clear()
	home_receipts.clear()
	gift_reservations.clear()
	unsettled_deliveries.clear()
	gift_owner_cids.clear()
	pending_tabletop_gifts.clear()
	delivered_tabletop_drop_uids.clear()
	_import_errors.clear()
	setup(db)


func _rebuild_plus_pool_index() -> void:
	_miles_plus_by_id.clear()
	if db == null:
		return
	for tmpl_v in db.miles_plus_pool:
		if tmpl_v is Dictionary:
			var tid := String((tmpl_v as Dictionary).get("id", ""))
			if not tid.is_empty():
				_miles_plus_by_id[tid] = tmpl_v


func _get_plus_pool_by_id() -> Dictionary:
	if db == null:
		return {}
	if _miles_plus_by_id.is_empty() and not db.miles_plus_pool.is_empty():
		_rebuild_plus_pool_index()
	return _miles_plus_by_id


func _refresh_active_plus_card_labels() -> void:
	if db == null or active_plus_cards.is_empty():
		return
	var pool_by_id := _get_plus_pool_by_id()
	if pool_by_id.is_empty():
		return
	for i in range(active_plus_cards.size()):
		if not (active_plus_cards[i] is Dictionary):
			continue
		var card := (active_plus_cards[i] as Dictionary).duplicate(true)
		var cid := String(card.get("id", ""))
		if pool_by_id.has(cid):
			var tmpl: Dictionary = pool_by_id[cid] as Dictionary
			card["title"] = String(tmpl.get("title", card.get("title", "")))
			card["place"] = String(tmpl.get("place", card.get("place", "")))
			active_plus_cards[i] = card


static func _canonical_plus_stat(card_id: String, raw_stat: String) -> String:
	# Bind mp_place_1 to monotonic decor_placed_actions while keeping decor_placed_peak anti-farm for ms_decor.
	if card_id == "mp_place_1" and (raw_stat.is_empty() or raw_stat == "decor_placed_peak"):
		return "decor_placed_actions"
	return raw_stat


func _merge_runtime_context(ctx: Dictionary) -> void:
	if ctx.is_empty():
		return
	for k in ctx.keys():
		var v: Variant = ctx[k]
		if v is Dictionary:
			runtime_context[k] = (v as Dictionary).duplicate(true)
		elif v is Array:
			runtime_context[k] = (v as Array).duplicate(true)
		else:
			runtime_context[k] = v


func _effective_context(ctx: Dictionary = {}) -> Dictionary:
	if ctx.is_empty():
		return runtime_context
	if runtime_context.is_empty():
		return ctx
	var merged: Dictionary = runtime_context.duplicate(false)
	for k in ctx.keys():
		merged[k] = ctx[k]
	return merged


func set_runtime_context(ctx: Dictionary, world_seed: int = 0, allow_mutate_cards: bool = false) -> void:
	_merge_runtime_context(ctx)
	if allow_mutate_cards and plus_day_key >= 0 and not active_plus_cards.is_empty():
		sanitize_active_cards_for_context(world_seed, runtime_context)


func has_biome_illegal_active_card(ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = _effective_context(ctx)
	if not bool(eff.get("is_lake", false)) or db == null or active_plus_cards.is_empty():
		return false
	var pool_by_id := _get_plus_pool_by_id()
	for cd_v in active_plus_cards:
		if cd_v is Dictionary:
			var cd := cd_v as Dictionary
			if bool(cd.get("claimed", false)):
				continue
			var cid := String(cd.get("id", ""))
			var tmpl: Dictionary = pool_by_id.get(cid, cd) as Dictionary
			if String(tmpl.get("biome", "any")) == "island":
				return true
	return false


func record_decor_placed(delta: int = 1) -> Array:
	return record_stat("decor_placed_actions", delta)


func set_stat_max(stat_key: String, target_val: int) -> Array:
	var prev := int(stats.get(stat_key, 0))
	var notes: Array = []
	if target_val > prev:
		notes = record_stat(stat_key, target_val - prev)
	if stat_key == "decor_placed_peak" and target_val > 0:
		# Advance monotonic decor_placed_actions so mp_place_1 remains completable even after stowing items,
		# while decor_placed_peak stays strictly anti-farm for ms_decor milestones.
		var act_notes := record_stat("decor_placed_actions", 1)
		if not act_notes.is_empty():
			notes.append_array(act_notes)
	return notes


func record_stat(stat_key: String, delta: int = 1) -> Array:
	## Increments stat and returns any newly completed (unclaimed) note/arrival/milestone notifications.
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
		if bool(card.get("claimed", false)):
			continue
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
	var eff: Dictionary = _effective_context(ctx)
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
	var eff: Dictionary = _effective_context(ctx)
	var mid := String(md.get("id", ""))
	if bool(md.get("legacy_only", false)) and bool(eff.get("manager_only", false)):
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
# 3 Daily Seasonal Excursion Notes (今日风物笺): Claim-in-Place + +100 Tail Bonus
# =============================================================================
func is_plus_template_eligible(tmpl: Dictionary, ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = _effective_context(ctx)
	if eff.is_empty():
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


func _template_weather_weight(tmpl: Dictionary, is_raining: bool) -> int:
	var pref := String(tmpl.get("weather_pref", "any"))
	if is_raining:
		if pref == "rain":
			return 4
		if pref == "any":
			return 2
		return 1
	if pref == "clear":
		return 3
	if pref == "any":
		return 2
	return 1


func _pick_weighted_unique_templates(pool: Array[Dictionary], count: int, rng: Variant, is_raining: bool) -> Array[Dictionary]:
	var remaining: Array[Dictionary] = pool.duplicate()
	var picked: Array[Dictionary] = []
	while picked.size() < count and not remaining.is_empty():
		var total_w := 0
		for td in remaining:
			total_w += _template_weather_weight(td, is_raining)
		var roll := int(rng.call("randi_range", 0, maxi(0, total_w - 1)))
		var acc := 0
		var chosen_idx := 0
		for i in range(remaining.size()):
			acc += _template_weather_weight(remaining[i], is_raining)
			if roll < acc:
				chosen_idx = i
				break
		picked.append(remaining[chosen_idx])
		remaining.remove_at(chosen_idx)
	return picked


func refresh_daily_plus_cards(day_key: int, world_seed: int, ctx: Dictionary = {}) -> void:
	if db == null or db.miles_plus_pool.is_empty():
		return
	if not ctx.is_empty():
		_merge_runtime_context(ctx)
	# Strictly monotonic forward-only refresh: backward clock rollback can NEVER re-deal daily notes!
	if day_key <= plus_day_key and active_plus_cards.size() == DAILY_PLUS_CARD_COUNT:
		sanitize_active_cards_for_context(world_seed, runtime_context)
		return
	plus_day_key = day_key
	plus_bonus_claimed = false
	active_plus_cards.clear()
	var rng := IsleRngScript.for_stream(world_seed, "miles_plus_daily", day_key)
	var pool := _eligible_plus_pool(runtime_context)
	rng.shuffle(pool)
	var is_raining := bool(runtime_context.get("is_raining", false))
	var chosen := _pick_weighted_unique_templates(pool, DAILY_PLUS_CARD_COUNT, rng, is_raining)
	for slot in range(DAILY_PLUS_CARD_COUNT):
		var tmpl: Dictionary = chosen[slot % maxi(1, chosen.size())] if not chosen.is_empty() else (pool[slot % pool.size()] as Dictionary)
		active_plus_cards.append(_build_plus_card(slot, tmpl, false))


func sanitize_active_cards_for_context(world_seed: int, ctx: Dictionary = {}) -> bool:
	var eff: Dictionary = _effective_context(ctx)
	if db == null or active_plus_cards.is_empty():
		return false
	if eff.is_empty():
		_refresh_active_plus_card_labels()
		return false
	var pool_by_id := _get_plus_pool_by_id()
	var used_ids: Dictionary = {}
	for c_v in active_plus_cards:
		if c_v is Dictionary:
			used_ids[String((c_v as Dictionary).get("id", ""))] = true
	var changed := false
	var elig_pool := _eligible_plus_pool(eff)
	for slot in range(active_plus_cards.size()):
		var cd := active_plus_cards[slot] as Dictionary
		if bool(cd.get("claimed", false)):
			continue
		var cid := String(cd.get("id", ""))
		var tmpl: Dictionary = pool_by_id.get(cid, cd) as Dictionary
		if is_plus_template_eligible(tmpl, eff):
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
		active_plus_cards[slot] = _build_plus_card(slot, picked, false)
		changed = true
	_refresh_active_plus_card_labels()
	return changed


func _build_plus_card(slot: int, tmpl: Dictionary, is_claimed: bool = false) -> Dictionary:
	var cid := String(tmpl.get("id", ""))
	var sk := _canonical_plus_stat(cid, String(tmpl.get("stat", "")))
	var tgt := maxi(1, int(tmpl.get("target", 1)))
	var ic := String(tmpl.get("icon", "nook_stamp"))
	return {
		"slot": slot,
		"id": cid,
		"title": String(tmpl.get("title", "")),
		"place": String(tmpl.get("place", "日常")),
		"stat": sk,
		"start_val": get_stat(sk),
		"target": tgt,
		"reward": maxi(50, int(tmpl.get("reward", 200))),
		"mult": 1,
		"claimed": is_claimed,
		"icon": ic,
		"pip_icon": String(tmpl.get("pip_icon", ic)),
		"pips_max": clampi(int(tmpl.get("pips_max", mini(5, tgt))), 1, 5),
		"ready_notified": is_claimed,
	}


func is_plus_card_claimed(slot: int) -> bool:
	if slot < 0 or slot >= active_plus_cards.size():
		return false
	return bool((active_plus_cards[slot] as Dictionary).get("claimed", false))


func count_claimed_plus_cards() -> int:
	var n := 0
	for c_v in active_plus_cards:
		if c_v is Dictionary and bool((c_v as Dictionary).get("claimed", false)):
			n += 1
	return n


func is_all_plus_cards_claimed() -> bool:
	return active_plus_cards.size() == DAILY_PLUS_CARD_COUNT and count_claimed_plus_cards() >= DAILY_PLUS_CARD_COUNT


func get_plus_card_progress(slot: int) -> int:
	if slot < 0 or slot >= active_plus_cards.size():
		return 0
	var c := active_plus_cards[slot] as Dictionary
	if bool(c.get("claimed", false)):
		return maxi(1, int(c.get("target", 1)))
	return maxi(0, get_stat(String(c.get("stat", ""))) - int(c.get("start_val", 0)))


func can_claim_plus_card(slot: int) -> bool:
	if slot < 0 or slot >= active_plus_cards.size():
		return false
	var c := active_plus_cards[slot] as Dictionary
	if bool(c.get("claimed", false)):
		return false
	return get_plus_card_progress(slot) >= int(c.get("target", 1))


func claim_plus_card(slot: int, wallet: IsleWalletScript, _world_seed: int = 0, ctx: Dictionary = {}) -> Dictionary:
	if not can_claim_plus_card(slot) or wallet == null or db == null:
		return {"ok": false, "reason": "not_complete"}
	if not ctx.is_empty():
		_merge_runtime_context(ctx)
	var c := (active_plus_cards[slot] as Dictionary).duplicate(true)
	var card_reward := int(c.get("reward", 200))
	if not wallet.add_miles(card_reward):
		return {"ok": false, "reason": "miles_cap"}
	c["claimed"] = true
	c["mult"] = 1
	c["ready_notified"] = true
	active_plus_cards[slot] = c

	var bonus_granted := 0
	if is_all_plus_cards_claimed() and not plus_bonus_claimed:
		var room := maxi(0, IsleWalletScript.MILES_CAP - wallet.miles)
		if room >= PLUS_FULL_CLEAR_BONUS and wallet.add_miles(PLUS_FULL_CLEAR_BONUS):
			bonus_granted = PLUS_FULL_CLEAR_BONUS
			plus_bonus_claimed = true

	return {
		"ok": true,
		"slot": slot,
		"reward": card_reward + bonus_granted,
		"card_reward": card_reward,
		"bonus_reward": bonus_granted,
		"all_cleared": is_all_plus_cards_claimed(),
		"card": c,
	}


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
	if is_plus_card_claimed(slot):
		return {"ok": false, "reason": "already_claimed"}
	if can_claim_plus_card(slot):
		return {"ok": false, "reason": "already_complete"}
	if get_rerolls_remaining(cur_day_key, high_water_dk) <= 0:
		return {"ok": false, "reason": "no_rerolls_left"}
	if not ctx.is_empty():
		_merge_runtime_context(ctx)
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
	var is_raining := bool(runtime_context.get("is_raining", false))
	var picked_arr := _pick_weighted_unique_templates(candidates, 1, rng, is_raining)
	var picked: Dictionary = picked_arr[0] if not picked_arr.is_empty() else candidates[rng.randi_range(0, candidates.size() - 1)]
	active_plus_cards[slot] = _build_plus_card(slot, picked, false)
	if cur_day_key > reroll_day_key:
		rerolls_used_today = 1
	else:
		rerolls_used_today += 1
	reroll_day_key = cur_day_key
	reroll_high_water_dk = maxi(reroll_high_water_dk, maxi(cur_day_key, high_water_dk))
	return {"ok": true, "slot": slot, "new_card": active_plus_cards[slot], "remaining": get_rerolls_remaining(cur_day_key, high_water_dk)}


# =============================================================================
# Sleep & 05:00 Rollover Quiet Auto-Archive
# =============================================================================
func auto_archive_unclaimed(wallet: IsleWalletScript, date_short: String, ctx: Dictionary = {}) -> Dictionary:
	## Quietly settles any completed-but-unclaimed arrival steps, daily notes (+100 bonus), and stamp tiers into wallet.miles.
	if wallet == null or db == null:
		return {"ok": false, "archived_count": 0, "total_reward": 0}
	if not ctx.is_empty():
		_merge_runtime_context(ctx)
	var eff: Dictionary = _effective_context(ctx)
	var total_gain := 0
	var arr_claimed := 0
	var plus_claimed := 0
	var bonus_gain := 0
	var stamps_claimed := 0
	var titles_unlocked: Array[String] = []

	if is_arrival_guide_active(eff):
		for ag_v in db.arrival_guide_steps:
			if not (ag_v is Dictionary):
				continue
			var sid := String((ag_v as Dictionary).get("id", ""))
			if can_claim_arrival_step(sid):
				var ar := claim_arrival_step(sid, wallet)
				if bool(ar.get("ok", false)):
					total_gain += int(ar.get("reward", 0))
					arr_claimed += 1
	else:
		for i in range(active_plus_cards.size()):
			if can_claim_plus_card(i):
				var cr := claim_plus_card(i, wallet, 0, eff)
				if bool(cr.get("ok", false)):
					total_gain += int(cr.get("reward", 0))
					bonus_gain += int(cr.get("bonus_reward", 0))
					plus_claimed += 1

		if is_all_plus_cards_claimed() and not plus_bonus_claimed:
			var room_b := maxi(0, IsleWalletScript.MILES_CAP - wallet.miles)
			if room_b >= PLUS_FULL_CLEAR_BONUS and wallet.add_miles(PLUS_FULL_CLEAR_BONUS):
				total_gain += PLUS_FULL_CLEAR_BONUS
				bonus_gain += PLUS_FULL_CLEAR_BONUS
				plus_bonus_claimed = true

	for m in db.milestones:
		if not (m is Dictionary):
			continue
		var md := m as Dictionary
		if not is_milestone_visible(md, eff):
			continue
		var mid := String(md.get("id", ""))
		var tiers: Array = md.get("tiers", []) as Array
		for ti in range(tiers.size()):
			if can_claim_tier(mid, ti):
				var mr := claim_milestone_tier(mid, ti, wallet, date_short)
				if bool(mr.get("ok", false)):
					total_gain += int(mr.get("reward", 0))
					stamps_claimed += 1
					var pf := String(mr.get("prefix", ""))
					var sf := String(mr.get("suffix", ""))
					if not pf.is_empty():
						titles_unlocked.append(pf)
					if not sf.is_empty():
						titles_unlocked.append(sf)

	var total_cnt := arr_claimed + plus_claimed + stamps_claimed
	return {
		"ok": true,
		"archived_count": total_cnt,
		"total_reward": total_gain,
		"arrival_claimed": arr_claimed,
		"plus_claimed": plus_claimed,
		"bonus_reward": bonus_gain,
		"stamps_claimed": stamps_claimed,
		"titles_unlocked": titles_unlocked,
	}


# =============================================================================
# 1-Click Pomodoro Focus Companion (番茄专注陪伴)
# =============================================================================
static func sanitize_focus_minutes(mins: int) -> int:
	if FOCUS_PRESETS.has(mins):
		return mins
	if mins <= 18:
		return 15
	if mins >= 36:
		return 45
	return 25


func get_focus_reward_for_minutes(mins: int) -> int:
	var clean := sanitize_focus_minutes(mins)
	return int(FOCUS_PRESETS.get(clean, 300))


func set_preferred_focus_minutes(mins: int) -> bool:
	if not FOCUS_PRESETS.has(mins):
		return false
	preferred_focus_minutes = mins
	if not focus_active:
		focus_minutes = mins
		focus_target_sec = mins * 60
	return true


func set_focus_co_presence(enabled: bool) -> bool:
	if focus_co_presence == enabled:
		return false
	focus_co_presence = enabled
	_mark_focus_dirty()
	return true


func toggle_focus_co_presence() -> bool:
	focus_co_presence = not focus_co_presence
	_mark_focus_dirty()
	return focus_co_presence


func is_co_focus_active() -> bool:
	return focus_active and focus_co_presence


func bind_session(session) -> void:
	_bound_session = session


func consume_focus_dirty() -> bool:
	var was := focus_progress_dirty
	focus_progress_dirty = false
	return was


func _mark_focus_dirty() -> void:
	focus_progress_dirty = true
	if focus_dirty_callback.is_valid():
		focus_dirty_callback.call()
	if _bound_session != null and _bound_session.has_method("mark_dirty"):
		_bound_session.call("mark_dirty")


func start_focus(mins: int = -1) -> Dictionary:
	if focus_active:
		return {"ok": false, "reason": "already_active", "remaining_sec": get_focus_remaining_sec()}
	var use_mins := sanitize_focus_minutes(preferred_focus_minutes if mins <= 0 else mins)
	preferred_focus_minutes = use_mins
	focus_minutes = use_mins
	focus_target_sec = use_mins * 60
	focus_elapsed_sec = 0.0
	focus_active = true
	var now_ms := Time.get_ticks_msec()
	_focus_anchor_ms = now_ms
	_focus_base_elapsed_sec = 0.0
	_focus_last_tick_ms = now_ms
	_focus_last_dirty_sec = 0.0
	_mark_focus_dirty()
	return {
		"ok": true,
		"minutes": focus_minutes,
		"target_sec": focus_target_sec,
		"reward": get_focus_reward_for_minutes(focus_minutes),
	}


func cancel_focus() -> Dictionary:
	if not focus_active:
		return {"ok": false, "reason": "not_active"}
	var prev_m := focus_minutes
	focus_active = false
	focus_elapsed_sec = 0.0
	_focus_last_tick_ms = 0
	_focus_anchor_ms = 0
	_focus_base_elapsed_sec = 0.0
	_focus_last_dirty_sec = 0.0
	_mark_focus_dirty()
	return {"ok": true, "cancelled_minutes": prev_m}


func tick_focus(delta: float, allow_wall_catchup: bool = true) -> bool:
	## Advances active Pomodoro countdown using an anchored monotonic wall clock so unfocused/minimized
	## sessions progress with zero cumulative drift while remaining 100% immune to system-date time-travel.
	if not focus_active:
		_focus_last_tick_ms = 0
		_focus_anchor_ms = 0
		return false
	var clamped_delta := maxf(0.0, delta)
	if allow_wall_catchup:
		var now_ms := Time.get_ticks_msec()
		if _focus_anchor_ms <= 0 or now_ms < _focus_anchor_ms:
			_focus_anchor_ms = now_ms
			_focus_base_elapsed_sec = minf(float(focus_target_sec), focus_elapsed_sec + clamped_delta)
			focus_elapsed_sec = _focus_base_elapsed_sec
		else:
			var wall_elapsed := float(now_ms - _focus_anchor_ms) / 1000.0
			var wall_total := minf(float(focus_target_sec), _focus_base_elapsed_sec + wall_elapsed)
			if clamped_delta > 1.0:
				# Explicit coarse/synthetic step (e.g. headless harness fast-forward): advance base and re-anchor.
				_focus_base_elapsed_sec = minf(float(focus_target_sec), maxf(wall_total, focus_elapsed_sec + clamped_delta))
				_focus_anchor_ms = now_ms
				focus_elapsed_sec = _focus_base_elapsed_sec
			else:
				focus_elapsed_sec = wall_total
		_focus_last_tick_ms = now_ms
	else:
		focus_elapsed_sec = minf(float(focus_target_sec), focus_elapsed_sec + clamped_delta)
		_focus_base_elapsed_sec = focus_elapsed_sec
		_focus_anchor_ms = 0
	var ready := is_focus_ready_to_complete()
	if ready or (focus_elapsed_sec - _focus_last_dirty_sec >= FOCUS_DIRTY_INTERVAL_SEC):
		_focus_last_dirty_sec = focus_elapsed_sec
		_mark_focus_dirty()
	return ready


func is_focus_ready_to_complete() -> bool:
	return focus_active and focus_target_sec > 0 and (focus_elapsed_sec + 0.0005 >= float(focus_target_sec))


func get_focus_remaining_sec() -> int:
	if not focus_active or focus_target_sec <= 0:
		return 0
	return maxi(0, int(ceil(maxf(0.0, float(focus_target_sec) - focus_elapsed_sec))))


func get_focus_progress_ratio() -> float:
	if not focus_active or focus_target_sec <= 0:
		return 0.0
	return clampf(focus_elapsed_sec / float(focus_target_sec), 0.0, 1.0)


func format_focus_mm_ss() -> String:
	var rem := get_focus_remaining_sec()
	return "%02d:%02d" % [rem / 60, rem % 60]


func complete_focus(wallet: IsleWalletScript, cur_day_key: int = -1) -> Dictionary:
	if not is_focus_ready_to_complete() or wallet == null:
		return {"ok": false, "reason": "focus_not_complete"}
	var mins := sanitize_focus_minutes(focus_minutes)
	var base_rew := get_focus_reward_for_minutes(mins)
	var room := maxi(0, IsleWalletScript.MILES_CAP - wallet.miles)
	var actual_rew := mini(base_rew, room)
	if actual_rew > 0:
		wallet.add_miles(actual_rew)
	focus_active = false
	focus_elapsed_sec = 0.0
	_focus_last_tick_ms = 0
	_focus_anchor_ms = 0
	_focus_base_elapsed_sec = 0.0
	_focus_last_dirty_sec = 0.0
	_mark_focus_dirty()
	if cur_day_key >= 0:
		if cur_day_key != focus_today_day_key:
			focus_today_day_key = cur_day_key
			focus_today_count = 0
			focus_today_minutes = 0
		focus_today_count += 1
		focus_today_minutes += mins
	else:
		focus_today_count += 1
		focus_today_minutes += mins
	record_stat("focus_sessions_completed", 1)
	record_stat("focus_minutes_total", mins)
	return {
		"ok": true,
		"minutes": mins,
		"reward": actual_rew,
		"base_reward": base_rew,
		"sessions_today": focus_today_count,
		"minutes_today": focus_today_minutes,
		"sessions_total": get_stat("focus_sessions_completed"),
		"minutes_total": get_stat("focus_minutes_total"),
	}


func get_focus_sessions_today(cur_day_key: int) -> int:
	if cur_day_key >= 0 and cur_day_key != focus_today_day_key:
		return 0
	return maxi(0, focus_today_count)


func get_focus_minutes_today(cur_day_key: int) -> int:
	if cur_day_key >= 0 and cur_day_key != focus_today_day_key:
		return 0
	return maxi(0, focus_today_minutes)


func build_public_observation(wallet: IsleWalletScript = null, cur_day_key: int = -1, ctx: Dictionary = {}) -> Dictionary:
	var eff: Dictionary = _effective_context(ctx)
	var notes_out: Array[Dictionary] = []
	for i in range(active_plus_cards.size()):
		var cd := active_plus_cards[i] as Dictionary
		notes_out.append({
			"slot": i,
			"id": String(cd.get("id", "")),
			"title": String(cd.get("title", "")),
			"place": String(cd.get("place", "")),
			"progress": mini(get_plus_card_progress(i), maxi(1, int(cd.get("target", 1)))),
			"target": maxi(1, int(cd.get("target", 1))),
			"reward": int(cd.get("reward", 200)),
			"claimed": bool(cd.get("claimed", false)),
			"claimable": can_claim_plus_card(i),
		})
	return {
		"balance": wallet.miles if wallet != null else 0,
		"title": get_full_title(),
		"arrival_guide_active": is_arrival_guide_active(eff),
		"daily_notes": notes_out,
		"daily_claimed_count": count_claimed_plus_cards(),
		"daily_bonus_claimed": plus_bonus_claimed,
		"claimable_today": count_claimable_today(eff),
		"claimable_stamps": count_claimable_stamps(eff),
		"pinned_offer_id": pinned_offer_id,
		"focus": {
			"active": focus_active,
			"co_presence": focus_co_presence,
			"minutes": focus_minutes,
			"remaining_sec": get_focus_remaining_sec(),
			"preferred_minutes": preferred_focus_minutes,
			"sessions_today": get_focus_sessions_today(cur_day_key),
			"minutes_today": get_focus_minutes_today(cur_day_key),
			"sessions_total": get_stat("focus_sessions_completed"),
			"minutes_total": get_stat("focus_minutes_total"),
		},
	}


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
	var out := {
		"stats": stats.duplicate(true),
		"claimed_tiers": claimed_tiers.duplicate(true),
		"active_plus_cards": active_plus_cards.duplicate(true),
		"plus_day_key": plus_day_key,
		"plus_deal_seq": plus_deal_seq,
		"plus_bonus_claimed": plus_bonus_claimed,
		"unlocked_prefixes": unlocked_prefixes.duplicate(),
		"unlocked_suffixes": unlocked_suffixes.duplicate(),
		"equipped_prefix": equipped_prefix,
		"equipped_suffix": equipped_suffix,
		"claimed_arrival_steps": claimed_arrival_steps.duplicate(),
		"reroll_day_key": reroll_day_key,
		"reroll_high_water_dk": reroll_high_water_dk,
		"rerolls_used_today": rerolls_used_today,
		"pinned_offer_id": pinned_offer_id,
		"preferred_focus_minutes": preferred_focus_minutes,
		"focus_active": focus_active,
		"focus_co_presence": focus_co_presence,
		"focus_minutes": focus_minutes,
		"focus_target_sec": focus_target_sec,
		"focus_elapsed_sec": focus_elapsed_sec,
		"focus_today_day_key": focus_today_day_key,
		"focus_today_count": focus_today_count,
		"focus_today_minutes": focus_today_minutes,
	}
	if harbor_identity != null and not harbor_identity.is_empty_state():
		out["harbor_identity"] = harbor_identity.export_state()
	if not harbor_escrow.is_empty():
		out["harbor_escrow"] = harbor_escrow.duplicate(true)
	for field in ["trusted_guest_tiers","home_pending","home_receipts","home_recovery"]:
		if not get(field).is_empty():
			out[field] = get(field).duplicate(true)
	if not gift_reservations.is_empty():
		out["gift_reservations"] = gift_reservations.duplicate()
	if not unsettled_deliveries.is_empty():
		out["unsettled_deliveries"] = unsettled_deliveries.duplicate()
	if not gift_owner_cids.is_empty():
		out["gift_owner_cids"] = gift_owner_cids.duplicate()
	if not pending_tabletop_gifts.is_empty():
		out["pending_tabletop_gifts"] = pending_tabletop_gifts.duplicate(true)
	if not delivered_tabletop_drop_uids.is_empty():
		out["delivered_tabletop_drop_uids"] = delivered_tabletop_drop_uids.duplicate()
	return out


func add_harbor_escrow(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	var eid := String(entry.get("escrow_id", "")).strip_edges()
	if eid.is_empty():
		return
	var copy := entry.duplicate(true)
	for i in range(harbor_escrow.size()):
		if String(harbor_escrow[i].get("escrow_id", "")) == eid:
			harbor_escrow[i] = copy
			return
	harbor_escrow.append(copy)


func update_harbor_escrow(escrow_id: String, patch: Dictionary) -> bool:
	var eid := escrow_id.strip_edges()
	if eid.is_empty():
		return false
	for i in range(harbor_escrow.size()):
		if String(harbor_escrow[i].get("escrow_id", "")) == eid:
			var cur := (harbor_escrow[i] as Dictionary).duplicate(true)
			for pk in patch.keys():
				cur[pk] = patch[pk]
			harbor_escrow[i] = cur
			return true
	return false


func remove_harbor_escrow(escrow_id: String) -> Dictionary:
	var eid := escrow_id.strip_edges()
	if eid.is_empty():
		return {}
	for i in range(harbor_escrow.size()):
		if String(harbor_escrow[i].get("escrow_id", "")) == eid:
			var out := (harbor_escrow[i] as Dictionary).duplicate(true)
			harbor_escrow.remove_at(i)
			return out
	return {}


func remove_harbor_escrow_by_furn(furn_uid: String) -> Dictionary:
	var uid := furn_uid.strip_edges()
	if uid.is_empty():
		return {}
	for i in range(harbor_escrow.size()):
		var e := harbor_escrow[i] as Dictionary
		if String(e.get("kind", "")) == "placed" and (String(e.get("furn_uid", "")) == uid or String(e.get("escrow_id", "")) == uid):
			var out := e.duplicate(true)
			harbor_escrow.remove_at(i)
			return out
	return {}


func remove_harbor_escrow_by_drop(client_drop_id: String, drop_uid: String = "") -> Dictionary:
	var cid := client_drop_id.strip_edges()
	var duid := drop_uid.strip_edges()
	for i in range(harbor_escrow.size()):
		var e := harbor_escrow[i] as Dictionary
		if String(e.get("kind", "")) != "drop":
			continue
		var match_c := (not cid.is_empty()) and (String(e.get("client_drop_id", "")) == cid or String(e.get("escrow_id", "")) == cid)
		var match_d := (not duid.is_empty()) and String(e.get("drop_uid", "")) == duid
		if match_c or match_d:
			var out := e.duplicate(true)
			harbor_escrow.remove_at(i)
			return out
	return {}


func pop_all_harbor_escrow() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in harbor_escrow:
		out.append(e.duplicate(true))
	harbor_escrow.clear()
	return out


func count_harbor_escrow(kind_filter: String = "") -> int:
	if kind_filter.is_empty():
		return harbor_escrow.size()
	var n := 0
	for e in harbor_escrow:
		if String(e.get("kind", "")) == kind_filter:
			n += 1
	return n


func upsert_pending_tabletop_gift(drop_uid: String, record: Dictionary) -> void:
	var uid := drop_uid.strip_edges()
	if uid.is_empty() or record.is_empty():
		return
	if not pending_tabletop_gifts.has(uid) and pending_tabletop_gifts.size() >= MAX_PENDING_TABLETOP_GIFTS:
		return
	var copy := record.duplicate(true)
	copy["drop_uid"] = uid
	pending_tabletop_gifts[uid] = copy


func get_pending_tabletop_gift(drop_uid: String) -> Dictionary:
	var uid := drop_uid.strip_edges()
	if uid.is_empty() or not pending_tabletop_gifts.has(uid):
		return {}
	return (pending_tabletop_gifts[uid] as Dictionary).duplicate(true)


func remove_pending_tabletop_gift(drop_uid: String) -> Dictionary:
	var uid := drop_uid.strip_edges()
	if uid.is_empty() or not pending_tabletop_gifts.has(uid):
		return {}
	var out := (pending_tabletop_gifts[uid] as Dictionary).duplicate(true)
	pending_tabletop_gifts.erase(uid)
	return out


func list_pending_tabletop_gifts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ks := pending_tabletop_gifts.keys()
	ks.sort()
	for k in ks:
		if pending_tabletop_gifts[k] is Dictionary:
			out.append((pending_tabletop_gifts[k] as Dictionary).duplicate(true))
	return out


func has_delivered_tabletop_drop_uid(drop_uid: String) -> bool:
	var uid := drop_uid.strip_edges()
	if uid.is_empty():
		return false
	return unsettled_deliveries.has(uid) or delivered_tabletop_drop_uids.has(uid)


func mark_tabletop_drop_uid_delivered(drop_uid: String, room: String = "") -> void:
	var uid := drop_uid.strip_edges()
	if uid.is_empty():
		return
	var origin := String(gift_reservations.get(uid, room))
	gift_reservations.erase(uid)
	gift_owner_cids.erase(uid)
	if not origin.is_empty():
		unsettled_deliveries[uid] = origin
	if not delivered_tabletop_drop_uids.has(uid):
		delivered_tabletop_drop_uids.append(uid)
	while delivered_tabletop_drop_uids.size() > MAX_DELIVERED_TABLETOP_DROP_UIDS:
		var evicted_uid := delivered_tabletop_drop_uids[0]
		delivered_tabletop_drop_uids.remove_at(0)
		gift_owner_cids.erase(evicted_uid)


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_tag: String) -> int:
	if not d.has(key):
		return default_val
	var v: Variant = d[key]
	if v is int:
		return int(v)
	if v is float:
		var fv := float(v)
		if is_finite(fv) and is_equal_approx(fv, floor(fv)):
			return int(fv)
	_import_errors.append(err_tag)
	return default_val


func import_save_dict(d: Dictionary) -> void:
	from_dict(d)


func remember_guest(fp: String, tier: String) -> void:
	trusted_guest_tiers.erase(fp)
	if tier in ["assist","full"] and IsleHarborIdentityScript.is_valid_fp_id(fp):
		trusted_guest_tiers[fp] = tier
	while trusted_guest_tiers.size() > 128:
		trusted_guest_tiers.erase(trusted_guest_tiers.keys()[0])


func from_dict(d: Dictionary) -> void:
	_import_errors.clear()
	stats.clear()
	var raw_stats: Variant = d.get("stats", {})
	if raw_stats is Dictionary:
		for sk in (raw_stats as Dictionary).keys():
			var rv: Variant = (raw_stats as Dictionary)[sk]
			if rv is int or (rv is float and is_finite(float(rv)) and is_equal_approx(float(rv), floor(float(rv)))):
				var iv := int(rv)
				if iv < 0:
					_import_errors.append("negative_stat:%s" % String(sk))
				stats[String(sk)] = maxi(0, iv)
			else:
				_import_errors.append("invalid_stat_type:%s" % String(sk))
	elif d.has("stats"):
		_import_errors.append("invalid_stats_type")

	# Lossless stat migration from legacy save keys
	if int(stats.get("partner_chats", 0)) <= 0:
		var leg_talked := int(stats.get("villagers_talked", 0))
		var leg_greeted := mini(120, int(stats.get("villagers_greeted", 0)))
		var mig_chat := maxi(leg_talked, leg_greeted)
		if mig_chat > 0:
			stats["partner_chats"] = mig_chat
	if int(stats.get("decor_placed_peak", 0)) <= 0 and int(stats.get("items_placed", 0)) > 0:
		stats["decor_placed_peak"] = mini(50, int(stats.get("items_placed", 0)))
	if int(stats.get("decor_placed_actions", 0)) <= 0 and int(stats.get("decor_placed_peak", 0)) > 0:
		stats["decor_placed_actions"] = int(stats.get("decor_placed_peak", 0))
	if int(stats.get("homestead_projects_built", 0)) <= 0 and int(stats.get("public_works_funded", 0)) > 0:
		stats["homestead_projects_built"] = int(stats.get("public_works_funded", 0))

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
	elif d.has("claimed_arrival_steps"):
		_import_errors.append("invalid_claimed_arrival_steps_type")

	reroll_day_key = _read_strict_int(d, "reroll_day_key", -1, "invalid_reroll_day_key")
	reroll_high_water_dk = maxi(reroll_day_key, _read_strict_int(d, "reroll_high_water_dk", -1, "invalid_reroll_high_water_dk"))
	rerolls_used_today = clampi(_read_strict_int(d, "rerolls_used_today", 0, "invalid_rerolls_used_today"), 0, MAX_DAILY_REROLLS)
	var raw_pin := String(d.get("pinned_offer_id", "be_a_chef_recipes")).strip_edges()
	if raw_pin in ["", "bell_voucher", "pretty_good_tools"]:
		raw_pin = "be_a_chef_recipes"
	elif raw_pin in ["permit_path_dirt", "permit_path_dark_dirt", "permit_path_sand"]:
		raw_pin = "permit_pack_natural_paths"
	elif raw_pin in ["permit_path_arched_tile", "permit_path_brick", "permit_path_wood", "permit_path_terracotta", "permit_path_custom"]:
		raw_pin = "permit_pack_paved_paths"
	pinned_offer_id = raw_pin

	# Restore Pomodoro Focus Companion state cleanly (backward-compatible focus_co_presence default true)
	preferred_focus_minutes = sanitize_focus_minutes(_read_strict_int(d, "preferred_focus_minutes", 25, "invalid_preferred_focus_minutes"))
	focus_active = bool(d.get("focus_active", false))
	var raw_cp: Variant = d.get("focus_co_presence", true)
	if raw_cp is bool:
		focus_co_presence = bool(raw_cp)
	else:
		_import_errors.append("invalid_focus_co_presence_type")
		focus_co_presence = true
	focus_minutes = sanitize_focus_minutes(_read_strict_int(d, "focus_minutes", preferred_focus_minutes, "invalid_focus_minutes"))
	focus_target_sec = focus_minutes * 60
	var raw_el: Variant = d.get("focus_elapsed_sec", 0.0)
	var el_f := 0.0
	if raw_el is float or raw_el is int:
		el_f = float(raw_el)
		if not is_finite(el_f) or el_f < 0.0:
			_import_errors.append("invalid_focus_elapsed_value")
			el_f = 0.0
	elif d.has("focus_elapsed_sec"):
		_import_errors.append("invalid_focus_elapsed_type")
	focus_elapsed_sec = clampf(el_f, 0.0, float(focus_target_sec)) if focus_active else 0.0
	focus_today_day_key = _read_strict_int(d, "focus_today_day_key", -1, "invalid_focus_today_day_key")
	focus_today_count = maxi(0, _read_strict_int(d, "focus_today_count", 0, "invalid_focus_today_count"))
	focus_today_minutes = maxi(0, _read_strict_int(d, "focus_today_minutes", 0, "invalid_focus_today_minutes"))
	_focus_last_tick_ms = 0
	_focus_anchor_ms = 0
	_focus_base_elapsed_sec = focus_elapsed_sec
	_focus_last_dirty_sec = focus_elapsed_sec
	focus_progress_dirty = false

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
					var tks := String(tk).strip_edges()
					if not tks.is_valid_int():
						_import_errors.append("invalid_legacy_tier_key:%s" % tks)
						continue
					var ti := tks.to_int()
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
	elif d.has("claimed_tiers"):
		_import_errors.append("invalid_claimed_tiers_type")

	# Re-bind active daily excursion notes strictly against authoritative db.miles_plus_pool (3 unique cards, mult=1!)
	active_plus_cards.clear()
	_rebuild_plus_pool_index()
	var pool_by_id := _get_plus_pool_by_id()
	var pool_ids: Array[String] = []
	if db != null:
		for tmpl in db.miles_plus_pool:
			if tmpl is Dictionary:
				var tid := String((tmpl as Dictionary).get("id", ""))
				if not tid.is_empty():
					pool_ids.append(tid)
	plus_day_key = _read_strict_int(d, "plus_day_key", -1, "invalid_plus_day_key")
	plus_deal_seq = maxi(0, _read_strict_int(d, "plus_deal_seq", 0, "invalid_plus_deal_seq"))
	plus_bonus_claimed = bool(d.get("plus_bonus_claimed", false))
	var seen_ids: Dictionary = {}
	var raw_cards: Variant = d.get("active_plus_cards", [])
	if raw_cards is Array:
		for i in range((raw_cards as Array).size()):
			if active_plus_cards.size() >= DAILY_PLUS_CARD_COUNT:
				break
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
			var tgt_a := maxi(1, int(auth.get("target", 1)))
			var ic_a := String(auth.get("icon", "nook_stamp"))
			var is_cl := bool(rcd.get("claimed", false))
			active_plus_cards.append({
				"slot": slot_i,
				"id": cid,
				"title": String(auth.get("title", "")),
				"place": String(auth.get("place", "日常")),
				"stat": _canonical_plus_stat(cid, String(auth.get("stat", ""))),
				"start_val": maxi(0, int(rcd.get("start_val", 0))),
				"target": tgt_a,
				"reward": maxi(50, int(auth.get("reward", 200))),
				"mult": 1,
				"claimed": is_cl,
				"icon": ic_a,
				"pip_icon": String(auth.get("pip_icon", ic_a)),
				"pips_max": clampi(int(auth.get("pips_max", mini(5, tgt_a))), 1, 5),
				"ready_notified": is_cl or bool(rcd.get("ready_notified", false)),
			})
	elif d.has("active_plus_cards"):
		_import_errors.append("invalid_active_plus_cards_type")
	# Backfill missing cards cleanly to 3 unique cards if daily deck was already dealt
	if plus_day_key >= 0 and active_plus_cards.size() < DAILY_PLUS_CARD_COUNT and not pool_ids.is_empty():
		for pid in pool_ids:
			if active_plus_cards.size() >= DAILY_PLUS_CARD_COUNT:
				break
			if seen_ids.has(pid):
				continue
			var auth: Dictionary = pool_by_id[pid] as Dictionary
			if not is_plus_template_eligible(auth):
				continue
			seen_ids[pid] = true
			active_plus_cards.append(_build_plus_card(active_plus_cards.size(), auth, false))
		for pid2 in pool_ids:
			if active_plus_cards.size() >= DAILY_PLUS_CARD_COUNT:
				break
			if seen_ids.has(pid2):
				continue
			seen_ids[pid2] = true
			active_plus_cards.append(_build_plus_card(active_plus_cards.size(), pool_by_id[pid2] as Dictionary, false))

	if plus_bonus_claimed and not is_all_plus_cards_claimed():
		plus_bonus_claimed = false

	# Keep from_dict() pure and deterministic for Export -> Import -> Export and IsleSession rollback;
	# live biome/context sanitization runs transactionally via _sync_nook_miles_context() / refresh_daily_plus_cards().

	# Re-derive unlocked title words strictly from starter set + claimed milestones!
	unlocked_prefixes.clear()
	for pk in valid_prefixes.keys():
		unlocked_prefixes.append(String(pk))
	if unlocked_prefixes.is_empty():
		unlocked_prefixes.append("初来乍到的")
	unlocked_suffixes.clear()
	for sk2 in valid_suffixes.keys():
		unlocked_suffixes.append(String(sk2))
	if unlocked_suffixes.is_empty():
		unlocked_suffixes.append("岛民")
	var req_pref := String(d.get("equipped_prefix", ""))
	if req_pref.ends_with("叮当的"):
		req_pref = "腰缠万贯的"
	var req_suff := String(d.get("equipped_suffix", ""))
	equipped_prefix = req_pref if unlocked_prefixes.has(req_pref) else unlocked_prefixes[0]
	equipped_suffix = req_suff if unlocked_suffixes.has(req_suff) else unlocked_suffixes[0]

	if harbor_identity == null:
		harbor_identity = IsleHarborIdentityScript.new()
	harbor_identity.reset_fresh()
	if d.has("harbor_identity"):
		var raw_hi: Variant = d.get("harbor_identity")
		if raw_hi is Dictionary:
			harbor_identity.import_state(raw_hi as Dictionary)
		else:
			_import_errors.append("invalid_harbor_identity_type")

	harbor_escrow.clear()
	if d.has("harbor_escrow"):
		var raw_he: Variant = d.get("harbor_escrow")
		if raw_he is Array:
			var seen_eids: Dictionary = {}
			for ev in (raw_he as Array):
				if not (ev is Dictionary):
					_import_errors.append("invalid_harbor_escrow_entry")
					continue
				var ed := ev as Dictionary
				var eid := String(ed.get("escrow_id", "")).strip_edges()
				var ekind := String(ed.get("kind", "")).strip_edges()
				var snap_v: Variant = ed.get("slot_snapshot", null)
				if eid.is_empty() or seen_eids.has(eid) or not (ekind in ["placed", "drop"]) or not (snap_v is Dictionary):
					_import_errors.append("invalid_harbor_escrow_fields")
					continue
				var snap_d := (snap_v as Dictionary).duplicate(true)
				if String(snap_d.get("id", "")).strip_edges().is_empty() or int(snap_d.get("qty", 0)) < 1:
					_import_errors.append("invalid_harbor_escrow_snapshot")
					continue
				seen_eids[eid] = true
				var he_entry := {
					"escrow_id": eid,
					"kind": ekind,
					"furn_uid": String(ed.get("furn_uid", "")).strip_edges(),
					"drop_uid": String(ed.get("drop_uid", "")).strip_edges(),
					"client_drop_id": String(ed.get("client_drop_id", "")).strip_edges(),
					"gift_room": String(ed.get("gift_room", "")),
					"slot_snapshot": snap_d,
				}
				if ed.has("owner_cid"):
					var raw_he_o: Variant = ed.get("owner_cid")
					if not (raw_he_o is String):
						_import_errors.append("invalid_harbor_escrow_owner_cid_type")
						continue
					var ocid := raw_he_o as String
					if not IsleResidentStateScript.is_valid_char_id(ocid):
						_import_errors.append("invalid_harbor_escrow_owner_cid")
						continue
					he_entry["owner_cid"] = ocid
				harbor_escrow.append(he_entry)
		else:
			_import_errors.append("invalid_harbor_escrow_type")

	gift_reservations.clear()
	unsettled_deliveries.clear()
	gift_owner_cids.clear()
	trusted_guest_tiers.clear()
	if d.get("trusted_guest_tiers") is Dictionary:
		for fp in d.trusted_guest_tiers:
			remember_guest(String(fp), String(d.trusted_guest_tiers[fp]))
	for key in ["home_pending","home_receipts","home_recovery"]:
		set(key, d[key].duplicate(true) if d.get(key) is Dictionary else {})
	for hp_k in home_pending.keys():
		var hp_v: Variant = home_pending[hp_k]
		if hp_v is Dictionary and (hp_v as Dictionary).has("owner_cid"):
			var raw_hp_o: Variant = (hp_v as Dictionary).get("owner_cid")
			if not (raw_hp_o is String):
				_import_errors.append("invalid_home_pending_owner_cid_type")
				home_pending.erase(hp_k)
				continue
			var hp_ocid := raw_hp_o as String
			if not IsleResidentStateScript.is_valid_char_id(hp_ocid):
				_import_errors.append("invalid_home_pending_owner_cid")
				home_pending.erase(hp_k)
				continue
			(hp_v as Dictionary)["owner_cid"] = hp_ocid
	for field in ["gift_reservations", "unsettled_deliveries"]:
		var values: Variant = d.get(field, {})
		if not values is Dictionary:
			_import_errors.append("invalid_" + field)
			continue
		var target := gift_reservations if field == "gift_reservations" else unsettled_deliveries
		for uid in values:
			if uid is String and not uid.is_empty() and values[uid] is String and not values[uid].is_empty():
				target[uid] = values[uid]
			else:
				_import_errors.append("invalid_" + field)
	if d.has("gift_owner_cids"):
		var raw_goc: Variant = d.get("gift_owner_cids")
		if raw_goc is Dictionary:
			for du_k in (raw_goc as Dictionary).keys():
				if not (du_k is String):
					_import_errors.append("invalid_gift_owner_cids")
					continue
				var du_s := (du_k as String).strip_edges()
				var oc_v: Variant = (raw_goc as Dictionary)[du_k]
				if not (oc_v is String):
					_import_errors.append("invalid_gift_owner_cids")
					continue
				var oc_s := oc_v as String
				if du_s.is_empty() or not IsleResidentStateScript.is_valid_char_id(oc_s):
					_import_errors.append("invalid_gift_owner_cids")
				else:
					gift_owner_cids[du_s] = oc_s
		else:
			_import_errors.append("invalid_gift_owner_cids")
	pending_tabletop_gifts.clear()
	if d.has("pending_tabletop_gifts"):
		var raw_ptg: Variant = d.get("pending_tabletop_gifts")
		if raw_ptg is Dictionary:
			for du_k in (raw_ptg as Dictionary).keys():
				if pending_tabletop_gifts.size() >= MAX_PENDING_TABLETOP_GIFTS:
					break
				var duid := String(du_k).strip_edges()
				var rec_v: Variant = (raw_ptg as Dictionary)[du_k]
				if duid.is_empty() or not (rec_v is Dictionary):
					_import_errors.append("invalid_pending_tabletop_gift_entry")
					continue
				var rd := (rec_v as Dictionary).duplicate(true)
				var bref_v: Variant = rd.get("box_ref", null)
				if not (bref_v is Dictionary) or String((bref_v as Dictionary).get("manifest_hash", "")).strip_edges().length() != 64:
					_import_errors.append("invalid_pending_tabletop_gift_ref")
					continue
				rd["drop_uid"] = duid
				rd["qty"] = clampi(int(rd.get("qty", 1)), 1, 99)
				rd["variant"] = String(rd.get("variant", "")).strip_edges()
				rd["claimed_ms"] = maxi(0, int(rd.get("claimed_ms", 0)))
				rd["status"] = String(rd.get("status", "retry_needed")).strip_edges()
				rd["last_error"] = String(rd.get("last_error", "")).strip_edges()
				if rd.has("owner_cid"):
					var raw_ptg_o: Variant = rd.get("owner_cid")
					if not (raw_ptg_o is String):
						_import_errors.append("invalid_pending_tabletop_gift_owner_cid_type")
						continue
					var ptg_ocid := raw_ptg_o as String
					if not IsleResidentStateScript.is_valid_char_id(ptg_ocid):
						_import_errors.append("invalid_pending_tabletop_gift_owner_cid")
						continue
					rd["owner_cid"] = ptg_ocid
				if not (rd.get("meta") is Dictionary):
					rd["meta"] = {}
				if not (rd.get("granted_item") is Dictionary):
					rd["granted_item"] = {}
				pending_tabletop_gifts[duid] = rd
		else:
			_import_errors.append("invalid_pending_tabletop_gifts_type")

	delivered_tabletop_drop_uids.clear()
	if d.has("delivered_tabletop_drop_uids"):
		var raw_dtd: Variant = d.get("delivered_tabletop_drop_uids")
		if raw_dtd is Array:
			var seen_dtd: Dictionary = {}
			for dv in (raw_dtd as Array):
				var ds := String(dv).strip_edges()
				if not ds.is_empty() and not seen_dtd.has(ds):
					seen_dtd[ds] = true
					delivered_tabletop_drop_uids.append(ds)
			while delivered_tabletop_drop_uids.size() > MAX_DELIVERED_TABLETOP_DROP_UIDS:
				delivered_tabletop_drop_uids.remove_at(0)
		else:
			_import_errors.append("invalid_delivered_tabletop_drop_uids_type")
	_refresh_active_plus_card_labels()


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	for ie in _import_errors:
		errs.append(ie)
	if harbor_identity != null:
		for hi_e in harbor_identity.validate_state():
			errs.append("harbor_identity:%s" % hi_e)
	if plus_day_key >= 0 and active_plus_cards.size() != DAILY_PLUS_CARD_COUNT:
		errs.append("invalid_plus_deck_size")
	var seen: Dictionary = {}
	var pool_ids := _get_plus_pool_by_id()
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
		if int(cd.get("mult", 1)) != 1:
			errs.append("invalid_plus_slot_mult")
			break
	if not FOCUS_PRESETS.has(preferred_focus_minutes) or not FOCUS_PRESETS.has(focus_minutes):
		errs.append("invalid_focus_preset")
	if focus_elapsed_sec < 0.0 or focus_elapsed_sec > float(focus_target_sec) + 1.0:
		errs.append("invalid_focus_elapsed")
	if not unlocked_prefixes.has(equipped_prefix) or not unlocked_suffixes.has(equipped_suffix):
		errs.append("unowned_equipped_title")
	if pending_tabletop_gifts.size() > MAX_PENDING_TABLETOP_GIFTS:
		errs.append("pending_tabletop_gifts_exceed_cap")
	if delivered_tabletop_drop_uids.size() > MAX_DELIVERED_TABLETOP_DROP_UIDS:
		errs.append("delivered_tabletop_drop_uids_exceed_cap")
	return errs
