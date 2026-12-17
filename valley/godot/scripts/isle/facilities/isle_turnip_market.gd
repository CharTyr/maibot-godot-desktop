extends RefCounted
class_name IsleTurnipMarket
## Exact ACNH Turnip Stalk Market (大头菜股市 · 菜芽) — Faithful to Ninji's reverse-engineered model!
##   - 4 Exact Patterns: 0=Fluctuating, 1=Large Spike, 2=Decreasing, 3=Small Spike
##   - Exact Markov transition table from previous week's pattern (First week guaranteed Small Spike = 3)
##   - 12 half-day prices (Mon AM..Sat PM), Sunday buy price 90..110 Bells (multiples of 10)
##   - Per-batch purchase metadata (turnip_week_id + turnip_rollback_id + unit_price) across
##     Pockets, Home Storage, Indoor Rooms, AND Ground Drops!
##   - Zero bell overflow loss via wallet.credit_bells() (overflows cleanly to ABD!).

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const PATTERN_FLUCTUATING: int = 0
const PATTERN_LARGE_SPIKE: int = 1
const PATTERN_DECREASING: int = 2
const PATTERN_SMALL_SPIKE: int = 3

const PATTERN_NAMES_ZH := {
	0: "波浪波动型",
	1: "三期大跳型",
	2: "持续递减型",
	3: "四期小跳型",
}

## Exact ACNH Markov transition probabilities from prev_pattern -> [P(0), P(1), P(2), P(3)]
const MARKOV_MATRIX := {
	0: [0.20, 0.30, 0.15, 0.35],
	1: [0.50, 0.05, 0.20, 0.25],
	2: [0.25, 0.45, 0.05, 0.25],
	3: [0.45, 0.25, 0.15, 0.15],
}

var week_id: int = -1 # Mon-Sat share same week_id as Sunday (05:00 game-day anchored!)
var prev_pattern: int = -1
var current_pattern: int = PATTERN_SMALL_SPIKE
var sunday_buy_price: int = 100
var halfday_prices: Array[int] = [] # 12 entries: [MonAM, MonPM, TueAM, ..., SatPM]
var purchased_week_id: int = -1
var purchased_rollback_id: int = 0
var last_purchase_unit_price: int = 100
var total_profit_bells: int = 0


func _init() -> void:
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	week_id = -1
	prev_pattern = -1
	current_pattern = PATTERN_SMALL_SPIKE
	sunday_buy_price = 100
	halfday_prices.clear()
	for _i in range(12):
		halfday_prices.append(100)
	purchased_week_id = -1
	purchased_rollback_id = 0
	last_purchase_unit_price = 100
	total_profit_bells = 0


static func week_id_for_day(day_key: int, weekday_sun0: int) -> int:
	return day_key - posmod(weekday_sun0, 7)


static func next_pattern_from_rng(p_prev: int, rng: Variant) -> int:
	if p_prev < 0 or not MARKOV_MATRIX.has(p_prev):
		return PATTERN_SMALL_SPIKE # First week ever is guaranteed Small Spike (authentic ACNH!)
	var probs: Array = MARKOV_MATRIX[p_prev] as Array
	var r: float = float(rng.randf())
	var acc := 0.0
	for pat in range(4):
		acc += float(probs[pat])
		if r < acc:
			return pat
	return PATTERN_SMALL_SPIKE


static func generate_week_prices(buy_price: int, pattern: int, rng: Variant) -> Array[int]:
	var prices: Array[int] = []
	for _i in range(12):
		prices.append(buy_price)
	var bp := float(buy_price)

	match pattern:
		PATTERN_FLUCTUATING:
			var dec1 := int(rng.randi_range(2, 3))
			var dec2 := 5 - dec1
			var hi1 := int(rng.randi_range(0, 6))
			var hi2 := int(rng.randi_range(1, 7 - hi1))
			var hi3 := 7 - hi1 - hi2
			var idx := 0
			for _a in range(hi1):
				if idx < 12: prices[idx] = int(ceil(bp * float(rng.randf_range(0.90, 1.40)))); idx += 1
			var rate := float(rng.randf_range(0.60, 0.80))
			for _b in range(dec1):
				if idx < 12: prices[idx] = int(ceil(bp * rate)); idx += 1; rate -= float(rng.randf_range(0.04, 0.10))
			for _c in range(hi2):
				if idx < 12: prices[idx] = int(ceil(bp * float(rng.randf_range(0.90, 1.40)))); idx += 1
			rate = float(rng.randf_range(0.60, 0.80))
			for _d in range(dec2):
				if idx < 12: prices[idx] = int(ceil(bp * rate)); idx += 1; rate -= float(rng.randf_range(0.04, 0.10))
			for _e in range(hi3):
				if idx < 12: prices[idx] = int(ceil(bp * float(rng.randf_range(0.90, 1.40)))); idx += 1

		PATTERN_LARGE_SPIKE:
			var peak_start := int(rng.randi_range(1, 7))
			var rate := float(rng.randf_range(0.85, 0.90))
			for i in range(peak_start):
				prices[i] = int(ceil(bp * rate))
				rate -= float(rng.randf_range(0.03, 0.05))
			if peak_start < 12: prices[peak_start] = int(ceil(bp * float(rng.randf_range(0.90, 1.40))))
			if peak_start + 1 < 12: prices[peak_start + 1] = int(ceil(bp * float(rng.randf_range(1.40, 2.00))))
			if peak_start + 2 < 12: prices[peak_start + 2] = int(ceil(bp * float(rng.randf_range(2.00, 6.00))))
			if peak_start + 3 < 12: prices[peak_start + 3] = int(ceil(bp * float(rng.randf_range(1.40, 2.00))))
			if peak_start + 4 < 12: prices[peak_start + 4] = int(ceil(bp * float(rng.randf_range(0.90, 1.40))))
			for j in range(peak_start + 5, 12):
				prices[j] = int(ceil(bp * float(rng.randf_range(0.40, 0.90))))

		PATTERN_DECREASING:
			var rate := float(rng.randf_range(0.85, 0.90))
			for i in range(12):
				prices[i] = int(ceil(bp * rate))
				rate -= float(rng.randf_range(0.03, 0.05))

		PATTERN_SMALL_SPIKE:
			var peak_start := int(rng.randi_range(0, 7))
			var rate := float(rng.randf_range(0.40, 0.90))
			for i in range(peak_start):
				prices[i] = int(ceil(bp * rate))
				rate -= float(rng.randf_range(0.03, 0.05))
			var peak_rate := float(rng.randf_range(1.40, 2.00))
			if peak_start < 12: prices[peak_start] = int(ceil(bp * float(rng.randf_range(0.90, 1.40))))
			if peak_start + 1 < 12: prices[peak_start + 1] = int(ceil(bp * float(rng.randf_range(0.90, 1.40))))
			if peak_start + 2 < 12: prices[peak_start + 2] = int(ceil(bp * float(rng.randf_range(1.40, peak_rate)) - 1.0))
			if peak_start + 3 < 12: prices[peak_start + 3] = int(ceil(bp * peak_rate))
			if peak_start + 4 < 12: prices[peak_start + 4] = int(ceil(bp * float(rng.randf_range(1.40, peak_rate)) - 1.0))
			rate = float(rng.randf_range(0.40, 0.90))
			for j in range(peak_start + 5, 12):
				prices[j] = int(ceil(bp * rate))
				rate -= float(rng.randf_range(0.03, 0.05))

	for i in range(12):
		prices[i] = clampi(prices[i], 15, 660)
	return prices


func ensure_week_generated(cur_week_id: int, world_seed: int) -> void:
	if week_id == cur_week_id and halfday_prices.size() == 12:
		return
	var rng := IsleRngScript.for_stream(world_seed, "turnip_week", cur_week_id)
	var next_pat := next_pattern_from_rng(current_pattern if week_id >= 0 else -1, rng)
	prev_pattern = current_pattern if week_id >= 0 else -1
	current_pattern = next_pat
	week_id = cur_week_id
	sunday_buy_price = int(rng.randi_range(90, 110))
	halfday_prices = generate_week_prices(sunday_buy_price, current_pattern, rng)


func get_current_sell_price(weekday_sun0: int, hour: int) -> int:
	## Sunday (weekday == 0): store NEVER buys turnips (returns 0!).
	if weekday_sun0 == 0 or halfday_prices.size() < 12:
		return 0
	var day_idx := clampi(weekday_sun0 - 1, 0, 5) # Mon=0 .. Sat=5
	var slot_idx := day_idx * 2 + (1 if hour >= 12 else 0)
	return halfday_prices[clampi(slot_idx, 0, 11)]


func is_caiya_selling(weekday_sun0: int, hour: int) -> bool:
	return weekday_sun0 == 0 and hour >= 5 and hour < 12


func is_batch_spoiled(meta: Dictionary, cur_week_id: int, cur_rollback_id: int) -> bool:
	var pw := int(meta.get("turnip_week_id", purchased_week_id))
	var pr := int(meta.get("turnip_rollback_id", purchased_rollback_id))
	if pw >= 0 and cur_week_id > pw:
		return true
	if cur_rollback_id > pr:
		return true
	return false


func buy_turnips(
	qty: int,
	cur_week_id: int,
	weekday_sun0: int,
	hour: int,
	rollback_id: int,
	pockets: IslePocketsScript,
	wallet: IsleWalletScript,
	world_seed: int,
	home: IsleHomeScript = null,
	tile_map: Variant = null
) -> Dictionary:
	# Spoil any leftover previous-week or pre-rollback batches FIRST so buying never rescues old turnips!
	var pre_spoiled := check_and_spoil_turnips(cur_week_id, rollback_id, pockets, home, tile_map)
	ensure_week_generated(cur_week_id, world_seed)
	if not is_caiya_selling(weekday_sun0, hour):
		return {"ok": false, "reason": "caiya_only_sunday_morning", "pre_spoiled": pre_spoiled}
	if qty < 10 or qty % 10 != 0:
		return {"ok": false, "reason": "must_buy_multiples_of_10"}
	var total_cost := qty * sunday_buy_price
	if wallet.pocket_bells < total_cost:
		return {"ok": false, "reason": "insufficient_bells"}
	var batch_meta := {
		"turnip_week_id": cur_week_id,
		"turnip_rollback_id": rollback_id,
		"unit_price": sunday_buy_price,
	}
	if not pockets.can_add("turnip", qty, "", batch_meta):
		return {"ok": false, "reason": "pocket_full"}
	wallet.spend_pocket_bells(total_cost)
	pockets.add_item("turnip", qty, -1, "", batch_meta)
	purchased_week_id = cur_week_id
	purchased_rollback_id = rollback_id
	last_purchase_unit_price = sunday_buy_price
	return {"ok": true, "qty": qty, "unit_price": sunday_buy_price, "total_cost": total_cost, "pre_spoiled": pre_spoiled}


func sell_all_turnips(
	weekday_sun0: int,
	hour: int,
	pockets: IslePocketsScript,
	wallet: IsleWalletScript,
	nook_miles: IsleNookMilesScript = null,
	cur_week_id: int = -1,
	cur_rollback_id: int = -1,
	home: IsleHomeScript = null,
	tile_map: Variant = null
) -> Dictionary:
	var spoiled_now := 0
	if cur_week_id >= 0 and cur_rollback_id >= 0:
		spoiled_now = check_and_spoil_turnips(cur_week_id, cur_rollback_id, pockets, home, tile_map)
	var unit_p := get_current_sell_price(weekday_sun0, hour)
	if unit_p <= 0:
		return {"ok": false, "reason": "sunday_no_turnip_sales", "spoiled": spoiled_now}
	var qty := 0
	var cost_basis := 0
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if String(sd.get("id", "")) == "turnip":
			var q := maxi(1, int(sd.get("qty", 1)))
			var m := sd.get("meta", {}) as Dictionary
			var buy_u := int(m.get("unit_price", last_purchase_unit_price))
			qty += q
			cost_basis += q * buy_u
	if qty <= 0:
		return {"ok": false, "reason": "turnips_spoiled" if spoiled_now > 0 else "no_turnips", "spoiled": spoiled_now}
	var revenue := qty * unit_p
	if not wallet.can_credit_bells(revenue):
		return {"ok": false, "reason": "wallet_and_abd_full"}
	pockets.consume_items({"turnip": qty})
	var cr := wallet.credit_bells(revenue, true)
	if not bool(cr.get("ok", false)):
		return {"ok": false, "reason": "credit_failed"}
	var profit := maxi(0, revenue - cost_basis)
	total_profit_bells += profit
	if nook_miles != null and profit > 0:
		nook_miles.record_stat("turnip_profit", profit)
	return {
		"ok": true,
		"qty": qty,
		"unit_price": unit_p,
		"revenue": revenue,
		"to_pocket": int(cr.get("to_pocket", 0)),
		"to_abd": int(cr.get("to_abd", 0)),
		"profit": profit,
		"spoiled": spoiled_now,
	}


func check_and_spoil_turnips(
	cur_week_id: int,
	cur_rollback_id: int,
	pockets: IslePocketsScript,
	home: IsleHomeScript = null,
	tile_map: Variant = null
) -> int:
	## Exact ACNH Turnip Spoilage across ALL 4 locations:
	## Pockets, Home Storage, Indoor Rooms, AND Ground Drops!
	var spoiled := 0
	if pockets != null:
		for i in range(pockets.slots.size()):
			var sd := pockets.slots[i] as Dictionary
			if String(sd.get("id", "")) == "turnip":
				var m := sd.get("meta", {}) as Dictionary
				if is_batch_spoiled(m, cur_week_id, cur_rollback_id):
					spoiled += maxi(1, int(sd.get("qty", 1)))
					pockets.slots[i] = {"id": "turnip_spoiled", "qty": 1, "durability": 0, "variant": "", "meta": {}}
	if home != null:
		if home.has_method("spoil_turnips_matching"):
			spoiled += int(home.call("spoil_turnips_matching", cur_week_id, cur_rollback_id, purchased_week_id, purchased_rollback_id))
		elif (purchased_week_id >= 0 and cur_week_id > purchased_week_id) or (cur_rollback_id > purchased_rollback_id):
			spoiled += home.spoil_stored_turnips()
	if tile_map != null:
		var keys: Array = (tile_map.placements as Dictionary).keys()
		for pk in keys:
			var pd := tile_map.placements[pk] as Dictionary
			if String(pd.get("kind", "")) == "ground_item" and String(pd.get("item_id", "")) == "turnip":
				var m := pd.get("meta", {}) as Dictionary
				if is_batch_spoiled(m, cur_week_id, cur_rollback_id):
					spoiled += maxi(1, int(pd.get("qty", 1)))
					pd["item_id"] = "turnip_spoiled"
					pd["qty"] = 1
					pd["meta"] = {}
					tile_map.placements[pk] = pd
	if (purchased_week_id >= 0 and cur_week_id > purchased_week_id) or (cur_rollback_id > purchased_rollback_id):
		purchased_week_id = -1
		purchased_rollback_id = cur_rollback_id
	return spoiled


func to_dict() -> Dictionary:
	return {
		"_v": 1,
		"week_id": week_id,
		"prev_pattern": prev_pattern,
		"current_pattern": current_pattern,
		"sunday_buy_price": sunday_buy_price,
		"halfday_prices": halfday_prices.duplicate(),
		"purchased_week_id": purchased_week_id,
		"purchased_rollback_id": purchased_rollback_id,
		"last_purchase_unit_price": last_purchase_unit_price,
		"total_profit_bells": total_profit_bells,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	week_id = int(d.get("week_id", -1))
	prev_pattern = int(d.get("prev_pattern", -1))
	current_pattern = clampi(int(d.get("current_pattern", PATTERN_SMALL_SPIKE)), 0, 3)
	sunday_buy_price = clampi(int(d.get("sunday_buy_price", 100)), 90, 110)
	var hp := d.get("halfday_prices", []) as Array
	if hp.size() == 12:
		halfday_prices.clear()
		for v in hp:
			halfday_prices.append(clampi(int(v), 15, 660))
	purchased_week_id = int(d.get("purchased_week_id", -1))
	purchased_rollback_id = maxi(0, int(d.get("purchased_rollback_id", 0)))
	last_purchase_unit_price = clampi(int(d.get("last_purchase_unit_price", 100)), 90, 110)
	total_profit_bells = maxi(0, int(d.get("total_profit_bells", 0)))


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if halfday_prices.size() != 12:
		errs.append("invalid_turnip_price_table")
	return errs
