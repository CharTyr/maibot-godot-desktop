extends RefCounted
class_name IsleStarlight
## Meteor Shower Wishing & Next-Morning Star Fragment Beach Settlement (Opus M5 §3.3).
## - 19:00-04:59 meteor wish window (`[t, t + 2.5s]`), strictly bare-handed, max 20 wishes per night.
## - Anti-rollback: requires `cur_dk == hw_dk`; tracks `epoch_at_first_wish` so same-night rollback voids extra wishes.
## - Next-day 05:00 rollover settles ANY unpaid `night_dk < dk`:
##   85% `star_fragment` / 10% `zodiac_star_fragment` / 5% `large_star_fragment`
##   placed on BEACH as `kind: "star_shard"` (NEVER `"shell"`!), overflowing cleanly into mailbox for exact conservation!

const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const MAX_WISHES_PER_NIGHT: int = 20
const MAX_SHARD_MAIL_STACK: int = 10

var night_dk: int = -1
var wished: Array[int] = [] # unique meteor indices wished on `night_dk`
var epoch_at_first_wish: int = -1
var paid_night_dk: int = -1
var _import_errors: Array[String] = []


func reset_fresh(_seed: int = 0) -> void:
	night_dk = -1
	wished.clear()
	epoch_at_first_wish = -1
	paid_night_dk = -1
	_import_errors.clear()


func make_wish(
	meteor_idx: int,
	cur_dk: int,
	hw_dk: int,
	rollback_epoch: int,
	sec_from_1900: float,
	world_seed: int,
	hemisphere: String = "north",
	bare_handed: bool = true,
	nook_miles: IsleNookMilesScript = null
) -> Dictionary:
	if not bare_handed:
		return {"ok": false, "reason": "must_be_bare_handed"}
	if cur_dk < hw_dk:
		return {"ok": false, "reason": "clock_rolled_back"}
	if sec_from_1900 < 0.0:
		return {"ok": false, "reason": "not_night_window"}
	var list := IsleWeatherScript.meteors(world_seed, cur_dk, hemisphere)
	if meteor_idx < 0 or meteor_idx >= list.size():
		return {"ok": false, "reason": "invalid_meteor_idx"}
	var t0 := list[meteor_idx]
	if sec_from_1900 < t0 or sec_from_1900 > t0 + IsleWeatherScript.DEFAULT_WISH_WINDOW_SEC:
		return {"ok": false, "reason": "outside_meteor_window"}

	# Reset for a fresh meteor night ONLY if no unsettled previous night has pending wishes!
	if night_dk != cur_dk:
		if cur_dk <= paid_night_dk:
			return {"ok": false, "reason": "night_already_settled"}
		if night_dk >= 0 and night_dk > paid_night_dk and not wished.is_empty():
			return {"ok": false, "reason": "previous_night_unsettled"}
		night_dk = cur_dk
		wished.clear()
		epoch_at_first_wish = rollback_epoch

	# Strict same-night rollback protection: rollback epoch changed -> void further wishes tonight!
	if epoch_at_first_wish >= 0 and rollback_epoch != epoch_at_first_wish:
		return {"ok": false, "reason": "rollback_epoch_changed"}
	if wished.has(meteor_idx):
		return {"ok": false, "reason": "already_wished_meteor"}
	if wished.size() >= MAX_WISHES_PER_NIGHT:
		return {"ok": false, "reason": "max_wishes_reached"}

	wished.append(meteor_idx)
	if nook_miles != null:
		nook_miles.record_stat("wishes_made", 1)
	return {
		"ok": true,
		"night_dk": night_dk,
		"meteor_idx": meteor_idx,
		"wish_count": wished.size(),
	}


static func collect_washup_shore_cells(tile_map: IsleTileMapScript) -> Array[Vector2i]:
	## Collects empty shore washup cells (ROCK_SHORE on Lakes, BEACH on Islands; NEVER placed as "shell"!).
	var shore_cells: Array[Vector2i] = []
	if tile_map == null:
		return shore_cells
	var want_ground: int = IsleTileMapScript.Ground.ROCK_SHORE if tile_map.is_lake() else IsleTileMapScript.Ground.BEACH
	for cz in range(4, IsleTileMapScript.HEIGHT - 4):
		for cx in range(4, IsleTileMapScript.WIDTH - 4):
			if tile_map.get_ground(cx, cz) != want_ground:
				continue
			if tile_map.is_boundary_ridge(cx, cz) or tile_map.is_bridge_cell(cx, cz) or tile_map.is_gatehouse_cell(cx, cz):
				continue
			if tile_map.is_building_doorway_or_apron_cell(cx, cz):
				continue
			if not tile_map.get_ramp_at(cx, cz).is_empty():
				continue
			if tile_map.get_any_placement_at(cx, cz).is_empty():
				shore_cells.append(Vector2i(cx, cz))
	return shore_cells


func payout_if_due(
	dk: int,
	tile_map: IsleTileMapScript,
	mailbox: IsleMailboxScript,
	world_seed: int,
	hw_dk: int = -1
) -> Dictionary:
	## Settles unpaid wishes from `night_dk < dk` exactly once; total placed + mailed == `min(20, wished.size())`.
	var shore_kind := "rock_shore" if (tile_map != null and tile_map.is_lake()) else "beach"
	var out := {"ok": true, "settled": false, "total": 0, "beach_placed": 0, "shore_placed": 0, "shore_ground": shore_kind, "mailed": 0}
	if hw_dk >= 0 and dk < hw_dk:
		return out
	if tile_map != null and tile_map.write_fence:
		return out
	if night_dk < 0 or night_dk >= dk or night_dk <= paid_night_dk or wished.is_empty():
		return out
	var total_n := mini(MAX_WISHES_PER_NIGHT, wished.size())
	var rng := IsleRngScript.for_stream(world_seed, "star_shards", night_dk)

	# Collect empty shore washup cells (BEACH on islands, ROCK_SHORE on lakes -> 0% mailbox overflow on Lakes!)
	var shore_cells := collect_washup_shore_cells(tile_map)
	rng.shuffle(shore_cells)

	var overflow_counts: Dictionary = {} # item_id -> qty
	var placed_pids: Array[String] = []
	var beach_placed := 0
	var mailed := 0
	for i in range(total_n):
		var roll := rng.randi_range(0, 99)
		var shard_id := "star_fragment"
		if roll >= 95:
			shard_id = "large_star_fragment"
		elif roll >= 85:
			shard_id = "zodiac_star_fragment"
		if tile_map != null and i < shore_cells.size():
			var c := shore_cells[i]
			var pid := "star_shard_%d_%d_%d" % [night_dk, c.x, c.y]
			if tile_map.add_placement({
				"id": pid,
				"kind": "star_shard",
				"item_id": shard_id,
				"qty": 1,
				"cx": c.x,
				"cz": c.y,
				"w": 1,
				"h": 1,
				"blocking": false,
			}):
				placed_pids.append(pid)
				beach_placed += 1
				continue
		overflow_counts[shard_id] = int(overflow_counts.get(shard_id, 0)) + 1

	# Fail closed before clearing wishes if overflow shards have no mailbox sink!
	if not overflow_counts.is_empty() and mailbox == null:
		if tile_map != null:
			for pid in placed_pids:
				tile_map.remove_placement(pid)
		return {
			"ok": false,
			"reason": "mailbox_required_for_overflow",
			"settled": false,
			"total": 0,
			"beach_placed": 0,
			"shore_placed": 0,
			"shore_ground": shore_kind,
			"mailed": 0,
		}

	# Mail any shards that couldn't fit on a full shore, chunked by stack_limit=10 (exact conservation!)
	if mailbox != null and not overflow_counts.is_empty():
		var sorted_sids := overflow_counts.keys()
		sorted_sids.sort()
		for sid_v in sorted_sids:
			var sid := String(sid_v)
			var rem := int(overflow_counts[sid_v])
			while rem > 0:
				var chunk := mini(rem, MAX_SHARD_MAIL_STACK)
				mailbox.deliver_letter(
					"海风邮差",
					"岸畔落星碎片代收通知",
					"昨夜许愿化作的星辰碎片太丰盛啦，岸边放不下的部分已为你小心收好寄到信箱！",
					dk,
					{"item_id": sid, "qty": chunk}
				)
				mailed += chunk
				rem -= chunk

	paid_night_dk = night_dk
	wished.clear()
	epoch_at_first_wish = -1
	out["settled"] = true
	out["total"] = total_n
	out["beach_placed"] = beach_placed
	out["shore_placed"] = beach_placed
	out["mailed"] = mailed
	return out


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if wished.size() > MAX_WISHES_PER_NIGHT:
		errs.append("wished_cap_exceeded")
	if night_dk < -1 or night_dk > 55000:
		errs.append("invalid_night_dk")
	if paid_night_dk < -1 or paid_night_dk > 55000:
		errs.append("invalid_paid_night_dk")
	if not wished.is_empty() and (night_dk < 0 or night_dk <= paid_night_dk):
		errs.append("wished_inconsistent_with_night_dk")
	return errs


func to_dict() -> Dictionary:
	return {
		"night_dk": night_dk,
		"wished": wished.duplicate(),
		"epoch_at_first_wish": epoch_at_first_wish,
		"paid_night_dk": paid_night_dk,
	}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	night_dk = _read_strict_int(d, "night_dk", -1)
	epoch_at_first_wish = _read_strict_int(d, "epoch_at_first_wish", -1)
	paid_night_dk = _read_strict_int(d, "paid_night_dk", -1)
	if d.has("wished"):
		var w_v: Variant = d["wished"]
		if not (w_v is Array):
			_import_errors.append("invalid_wished_type")
		else:
			var arr := w_v as Array
			if arr.size() > MAX_WISHES_PER_NIGHT:
				_import_errors.append("wished_cap_exceeded")
			for mv in arr:
				var mi := -1
				if mv is int:
					mi = int(mv)
				elif mv is float:
					var fv := float(mv)
					if is_nan(fv) or is_inf(fv) or fv != floor(fv):
						_import_errors.append("invalid_wished_entry")
						continue
					mi = int(fv)
				else:
					_import_errors.append("invalid_wished_entry")
					continue
				if mi < 0 or wished.has(mi):
					_import_errors.append("invalid_or_duplicate_wished_idx")
					continue
				if wished.size() < MAX_WISHES_PER_NIGHT:
					wished.append(mi)
