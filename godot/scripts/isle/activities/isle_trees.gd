extends RefCounted
class_name IsleTrees
## World gathering & item interactions on IsleTileMap:
## - Shake trees (up to 3 shakes/tree/day; 3 ripe fruits w/ 3-day regrow, daily 2 furniture, daily 5 wasps, daily 10 coins, branches/lake forage)
## - Pick up ground items (fruits, branches, shells, furniture leaves, Bell bags) & pull weeds
## - Drop / Place items from pockets & eat fruit for stamina.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IslePlayerCommerceScript = preload("res://scripts/isle/facilities/isle_player_commerce.gd")

const MAX_SHAKES_PER_TREE_PER_DAY: int = 3

var db: IsleContentDBScript
var tile_map: IsleTileMapScript
var pockets: IslePocketsScript
var wallet: IsleWalletScript
var stamina: IsleStaminaScript
var nook_miles: IsleNookMilesScript

const Ranch = preload("res://scripts/isle/pasture/ranch.gd")
var ranch
var native_fruit: String = "fruit_apple"
var daily_secret_day: int = -1
var daily_furniture_trees: Dictionary = {} # tree_pid -> item_id (2 per day)
var daily_wasp_trees: Dictionary = {} # tree_pid -> true (5 per day)
var daily_coin_trees: Dictionary = {} # tree_pid -> true (10 per day)
var tree_shake_counts: Dictionary = {} # tree_pid -> shakes today
var ground_seq: int = 1


func setup(p_db: IsleContentDBScript, p_map: IsleTileMapScript, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_stamina: IsleStaminaScript, p_miles: IsleNookMilesScript) -> void:
	db = p_db
	tile_map = p_map
	pockets = p_pockets
	wallet = p_wallet
	stamina = p_stamina
	nook_miles = p_miles


static func is_tree_kind(k: String) -> bool:
	return k == "tree" or k == "fruit_tree" or k == "hardwood_tree" or k == "cedar_tree" or k == "palm_tree"


static func is_fruit_tree(p: Dictionary) -> bool:
	var k := String(p.get("kind", ""))
	return k == "fruit_tree" or k == "palm_tree" or (k == "tree" and String(p.get("subtype", "")) == "fruit")


func roll_daily_tree_secrets(day_key: int, world_seed: int, force: bool = false) -> void:
	if tile_map == null or tile_map.write_fence or (not force and daily_secret_day == day_key):
		return
	daily_secret_day = day_key
	daily_furniture_trees.clear()
	daily_wasp_trees.clear()
	daily_coin_trees.clear()
	tree_shake_counts.clear()

	var non_fruit_trees: Array[String] = []
	for pid_k in tile_map.placements.keys():
		var p: Dictionary = tile_map.placements[pid_k] as Dictionary
		if int(p.get("growth_stage", 4)) < 4 or not is_tree_kind(String(p.get("kind", ""))):
			continue
		if is_fruit_tree(p):
			# Regrow fruit after 3 days!
			var regrow := int(p.get("fruit_regrow_day", 0))
			if int(p.get("fruit_count", 3)) < 3 and day_key >= regrow:
				var upd_f := p.duplicate(true)
				upd_f["fruit_count"] = 3
				tile_map.update_placement(String(pid_k), upd_f)
		else:
			non_fruit_trees.append(String(pid_k))

	non_fruit_trees.sort()
	var rng := IsleRngScript.for_stream(world_seed, "daily_tree_secrets", day_key)
	rng.shuffle(non_fruit_trees)
	var furn_pool := db.get_furniture_drop_pool() if db != null else []
	var idx_t := 0
	for _i in range(mini(2, non_fruit_trees.size() - idx_t)):
		var tid := non_fruit_trees[idx_t]
		idx_t += 1
		var fid := furn_pool[rng.randi_range(0, furn_pool.size() - 1)] if not furn_pool.is_empty() else "furn_wooden_chair"
		daily_furniture_trees[tid] = fid
	for _i in range(mini(5, non_fruit_trees.size() - idx_t)):
		daily_wasp_trees[non_fruit_trees[idx_t]] = true
		idx_t += 1
	for _i in range(mini(10, non_fruit_trees.size() - idx_t)):
		daily_coin_trees[non_fruit_trees[idx_t]] = true
		idx_t += 1


func _can_drop_at(cx: int, cz: int) -> bool:
	if tile_map == null or not tile_map.in_bounds(cx, cz):
		return false
	if not tile_map.get_walkable_land(cx, cz):
		return false
	if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty():
		return false
	return tile_map.get_any_placement_at(cx, cz).is_empty()


func find_free_drop_cells(cx: int, cz: int, count: int) -> Array[Vector2i]:
	if tile_map == null:
		return []
	var offsets := [
		Vector2i(0, 1), Vector2i(-1, 1), Vector2i(1, 1),
		Vector2i(-1, 0), Vector2i(1, 0),
		Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1),
		Vector2i(0, 2), Vector2i(-2, 0), Vector2i(2, 0), Vector2i(0, -2),
	]
	var out: Array[Vector2i] = []
	var base_lv := tile_map.get_height(cx, cz)
	for off_v in offsets:
		var off: Vector2i = off_v as Vector2i
		var tx: int = cx + off.x
		var tz: int = cz + off.y
		if not _can_drop_at(tx, tz):
			continue
		if tile_map.get_height(tx, tz) != base_lv:
			continue
		out.append(Vector2i(tx, tz))
		if out.size() >= count:
			break
	return out


func spawn_ground_item(cx: int, cz: int, item_id: String, qty: int = 1, kind_override: String = "ground_item", extra: Dictionary = {}) -> Dictionary:
	if not _can_drop_at(cx, cz):
		return {}
	ground_seq += 1
	var pid := "gi_%d_%d_%d" % [cx, cz, ground_seq]
	var entry := {
		"id": pid,
		"kind": kind_override,
		"item_id": item_id,
		"qty": maxi(1, qty),
		"cx": cx,
		"cz": cz,
		"w": 1,
		"h": 1,
		"blocking": false,
	}
	for k in extra.keys():
		entry[k] = extra[k]
	if not tile_map.add_placement(entry):
		return {}
	return entry


func remaining_tree_shakes(tree_pid: String) -> int:
	if tree_pid.is_empty():
		return 0
	return maxi(0, MAX_SHAKES_PER_TREE_PER_DAY - int(tree_shake_counts.get(tree_pid, 0)))


func can_shake_tree(tree_pid: String) -> bool:
	return remaining_tree_shakes(tree_pid) > 0


func _record_tree_shake(pid: String) -> int:
	var shakes := mini(MAX_SHAKES_PER_TREE_PER_DAY, int(tree_shake_counts.get(pid, 0)) + 1)
	tree_shake_counts[pid] = shakes
	if nook_miles != null:
		nook_miles.record_stat("trees_shaken", 1)
	return shakes


static func _is_harbor_builtin_placement(p: Dictionary) -> bool:
	var md: Variant = p.get("meta", null)
	return md is Dictionary and bool((md as Dictionary).get("harbor_builtin", false))


static func preserve_harbor_gift_meta(src_meta: Dictionary, dst_meta: Dictionary) -> Dictionary:
	## Preserves Harbor gift provenance & 0 G anti-laundering override across place/move/drop/pickup cycles.
	var out := dst_meta.duplicate(true)
	if src_meta.is_empty():
		return out
	var is_gift := bool(src_meta.get("harbor_gift", false)) or (src_meta.has("sell_price_override") and int(src_meta.get("sell_price_override", -1)) == 0)
	if not is_gift:
		return out
	if bool(src_meta.get("harbor_gift", false)):
		out["harbor_gift"] = true
	for gk: String in ["gift_from_fp", "gift_from_name", "gift_from_home"]:
		if src_meta.has(gk) and not String(src_meta.get(gk, "")).is_empty():
			out[gk] = String(src_meta.get(gk, ""))
	out["sell_price_override"] = 0
	return out


func shake_tree_at(cx: int, cz: int, day_key: int, world_seed: int) -> Dictionary:
	if tile_map == null:
		return {"ok": false, "reason": "no_map"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_protected"}
	var p := tile_map.get_placement_at(cx, cz)
	if p.is_empty() or int(p.get("growth_stage", 4)) < 4 or not is_tree_kind(String(p.get("kind", ""))):
		return {"ok": false, "reason": "no_tree"}
	if _is_harbor_builtin_placement(p):
		return {"ok": false, "reason": "harbor_protected"}
	var pid := String(p.get("id", ""))
	var prev_shakes := int(tree_shake_counts.get(pid, 0))
	if prev_shakes >= MAX_SHAKES_PER_TREE_PER_DAY:
		return {"ok": false, "reason": "tree_shake_exhausted", "tree_id": pid, "shakes": prev_shakes, "remaining_shakes": 0, "spawned": []}

	var spawned: Array = []

	# 1. Ripe fruit tree drops 3 fruits (sets 3-day regrow whenever ANY fruit falls!)
	if is_fruit_tree(p):
		var fc := int(p.get("fruit_count", 3))
		if fc > 0:
			var fruit_id := String(p.get("fruit_id", native_fruit))
			var spots := find_free_drop_cells(cx, cz, fc)
			if spots.is_empty():
				return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
			for sp in spots:
				var g := spawn_ground_item(sp.x, sp.y, fruit_id, 1)
				if not g.is_empty():
					spawned.append(g)
			if spawned.is_empty():
				return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
			var upd_p := p.duplicate(true)
			upd_p["fruit_count"] = maxi(0, fc - spawned.size())
			upd_p["fruit_regrow_day"] = day_key + 3
			if not tile_map.update_placement(pid, upd_p):
				for sg in spawned:
					tile_map.remove_placement(String((sg as Dictionary).get("id", "")))
				return {"ok": false, "reason": "map_write_fenced"}
			var shakes_f := _record_tree_shake(pid)
			return {"ok": true, "outcome": "fruit", "tree_id": pid, "spawned": spawned, "fruit_id": fruit_id, "shakes": shakes_f, "remaining_shakes": remaining_tree_shakes(pid)}

	# 2. Daily secret hidden furniture (2/day on non-fruit trees) - check free drop space BEFORE consuming eligibility!
	if daily_furniture_trees.has(pid):
		var spots := find_free_drop_cells(cx, cz, 1)
		if spots.is_empty():
			return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
		var fid := String(daily_furniture_trees[pid])
		var g := spawn_ground_item(spots[0].x, spots[0].y, fid, 1)
		if g.is_empty():
			return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
		daily_furniture_trees.erase(pid)
		spawned.append(g)
		var shakes_fn := _record_tree_shake(pid)
		if nook_miles != null:
			nook_miles.record_stat("furniture_shaken", 1)
		return {"ok": true, "outcome": "furniture", "tree_id": pid, "spawned": spawned, "item_id": fid, "shakes": shakes_fn, "remaining_shakes": remaining_tree_shakes(pid)}

	# 3. Daily wasp nest (5/day on non-fruit trees) - check free drop space BEFORE consuming eligibility!
	if daily_wasp_trees.has(pid):
		var spots := find_free_drop_cells(cx, cz, 1)
		if spots.is_empty():
			return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
		var g := spawn_ground_item(spots[0].x, spots[0].y, "wasp_nest", 1)
		if g.is_empty():
			return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
		daily_wasp_trees.erase(pid)
		spawned.append(g)
		var shakes_w := _record_tree_shake(pid)
		return {"ok": true, "outcome": "wasp", "tree_id": pid, "spawned": spawned, "shakes": shakes_w, "remaining_shakes": remaining_tree_shakes(pid)}

	# 4. Daily 100-Bell coin drop (10/day) - conserve full 100 Bells across pocket+ABD before consuming eligibility!
	if daily_coin_trees.has(pid):
		if wallet != null:
			if not wallet.can_credit_bells(100):
				return {"ok": true, "outcome": "wallet_full", "tree_id": pid, "spawned": []}
			var cr_c := wallet.credit_bells(100, true)
			if not bool(cr_c.get("ok", false)):
				return {"ok": true, "outcome": "wallet_full", "tree_id": pid, "spawned": []}
		daily_coin_trees.erase(pid)
		var shakes_b := _record_tree_shake(pid)
		if nook_miles != null:
			nook_miles.record_stat("bells_earned", 100)
		return {"ok": true, "outcome": "bells", "tree_id": pid, "bells": 100, "spawned": [], "shakes": shakes_b, "remaining_shakes": remaining_tree_shakes(pid)}

	# 5. Daily branch / lake tree-drop (pinecone & acorn) harvest within per-tree daily shake cap
	var br_spots := find_free_drop_cells(cx, cz, 1)
	if br_spots.is_empty():
		return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
	var next_shake := prev_shakes + 1
	var rng := IsleRngScript.for_stream(world_seed, "tree_branch_shake", day_key, "%s:%d" % [pid, next_shake])
	var drop_iid := "tree_branch"
	if tile_map.is_lake() and rng.randf() < 0.30:
		var pk_sh := String(p.get("kind", ""))
		if pk_sh == "cedar_tree" or String(p.get("subtype", "")) == "cedar":
			drop_iid = "forage_pinecone"
		elif pk_sh == "hardwood_tree" or pk_sh == "tree":
			drop_iid = "forage_acorn"
	var br_g := spawn_ground_item(br_spots[0].x, br_spots[0].y, drop_iid, 1)
	if br_g.is_empty():
		return {"ok": true, "outcome": "blocked_drop", "tree_id": pid, "spawned": []}
	spawned.append(br_g)
	var shakes_br := _record_tree_shake(pid)
	return {"ok": true, "outcome": "branch" if drop_iid == "tree_branch" else "forage", "tree_id": pid, "item_id": drop_iid, "spawned": spawned, "shakes": shakes_br, "remaining_shakes": remaining_tree_shakes(pid)}


func pickup_at(
	cx: int,
	cz: int,
	actor_pockets: IslePocketsScript = null,
	actor_wallet: IsleWalletScript = null,
	actor_cid: String = "clover",
	expected_pid: String = ""
) -> Dictionary:
	var pk := actor_pockets if actor_pockets != null else pockets
	var wl := actor_wallet if actor_wallet != null else wallet
	if tile_map == null or pk == null:
		return {"ok": false, "reason": "not_ready"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	var gp := tile_map.get_ground_placement_at(cx, cz)
	if gp.is_empty():
		return {"ok": false, "reason": "nothing_here"}
	if tile_map.is_harbor_bay() or _is_harbor_builtin_placement(gp):
		return {"ok": false, "reason": "harbor_protected"}
	var kind := String(gp.get("kind", ""))
	var pid := String(gp.get("id", ""))
	if not expected_pid.is_empty() and pid != expected_pid:
		return {"ok": false, "reason": "target_changed"}
	var item_id := ""
	var qty := 1
	if kind == "weed":
		item_id = "weed_clump"
	elif kind == "ground_item" or kind == "shell" or kind == "lake_forage" or kind == "star_shard":
		item_id = String(gp.get("item_id", ""))
		qty = maxi(1, int(gp.get("qty", 1)))
	else:
		return {"ok": false, "reason": "not_pickable"}

	if item_id.is_empty():
		return {"ok": false, "reason": "invalid_item"}
	var gp_var := String(gp.get("variant", ""))
	# World weeds carry visual growth-stage metadata ("stage": 1|2); never leak it into inventory stacks!
	var raw_gp_meta: Variant = gp.get("meta", {})
	var gp_meta: Dictionary = {} if (kind == "weed" or not (raw_gp_meta is Dictionary)) else preserve_harbor_gift_meta(raw_gp_meta as Dictionary, IslePlayerCommerceScript.strip_sale_meta_for_pocket(raw_gp_meta as Dictionary))
	if gp.has("bells_amount") and wl != null:
		var bamt := int(gp.get("bells_amount", 0))
		if bamt > 0:
			if not wl.can_credit_bells(bamt):
				return {"ok": false, "reason": "wallet_and_abd_full"}
			var removed_b := tile_map.remove_placement(pid)
			if removed_b.is_empty():
				return {"ok": false, "reason": "map_write_fenced"}
			var cr := wl.credit_bells(bamt, true)
			if not bool(cr.get("ok", false)):
				tile_map.add_placement(removed_b)
				return {"ok": false, "reason": "wallet_and_abd_full"}
			if actor_cid == "clover" and nook_miles != null and not bool(gp.get("player_dropped", false)):
				nook_miles.record_stat("bells_earned", bamt)
			return {"ok": true, "item_id": item_id, "qty": 1, "bells": bamt, "removed_pid": pid}
	if not pk.can_add(item_id, qty, gp_var, gp_meta):
		return {"ok": false, "reason": "pocket_full"}
	var removed := tile_map.remove_placement(pid)
	if removed.is_empty():
		return {"ok": false, "reason": "map_write_fenced"}
	var added := pk.add_item(item_id, qty, int(gp.get("durability", -1)), gp_var, gp_meta)
	if not bool(added.get("ok", false)):
		tile_map.add_placement(removed)
		return added
	IslePlayerCommerceScript.clear_pins_at_outdoor_spot(tile_map, cx, cz)

	# Only credit gathering Miles stats for Clover's natural world items (prevent drop->pickup farming exploit!)
	if actor_cid == "clover" and nook_miles != null and not bool(gp.get("player_dropped", false)):
		if item_id == "weed_clump":
			nook_miles.record_stat("weeds_picked", qty)
		elif item_id == "tree_branch":
			nook_miles.record_stat("branches_picked", qty)
		elif db != null and db.get_item_category(item_id) == "fruit":
			nook_miles.record_stat("fruit_picked", qty)
		elif db != null and (db.get_item_category(item_id) == "shell" or db.get_item_category(item_id) == "forage"):
			nook_miles.record_stat("shells_picked", qty)
	return {"ok": true, "item_id": item_id, "qty": qty, "removed_pid": pid}


func eat_from_pocket(
	slot_idx: int,
	hungry := false,
	actor_pockets: IslePocketsScript = null,
	actor_stamina: IsleStaminaScript = null,
	actor_cid: String = "clover"
) -> Dictionary:
	var pk := actor_pockets if actor_pockets != null else pockets
	var st := actor_stamina if actor_stamina != null else stamina
	var key := actor_cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var miles: IsleNookMilesScript = nook_miles if key == "clover" else null
	if pk == null or st == null or db == null:
		return {"ok": false, "reason": "not_ready"}
	var sd := pk.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	var pts := db.get_slot_edible_stamina(sd) if db.has_method("get_slot_edible_stamina") else db.get_edible_stamina(iid)
	if pts <= 0:
		return {"ok": false, "reason": "not_edible"}
	if not hungry and st.current >= IsleStaminaScript.MAX_STAMINA:
		return {"ok": false, "reason": "stamina_full"}

	# M7 Takeout Coffee 3-sip mechanic: decrements meta.sips_left (3 -> 2 -> 1 -> remove cup)
	var idef := db.get_item(iid)
	var max_sips := int(idef.get("max_sips", 0))
	if max_sips > 1:
		var md: Dictionary = (sd.get("meta", {}) as Dictionary).duplicate(true) if (sd.get("meta") is Dictionary) else {}
		var left := clampi(int(md.get("sips_left", max_sips)), 1, max_sips)
		var gained_sip := st.eat(pts)
		if left > 1:
			md["sips_left"] = left - 1
			sd["meta"] = md
			pk.edit_slots()[slot_idx] = sd
			if miles != null:
				miles.record_stat("coffee_sipped", 1)
			return {"ok": true, "item_id": iid, "gained": gained_sip, "stamina": st.current, "sips_left": left - 1}
		var rm_c := pk.remove_slot(slot_idx, 1)
		if not bool(rm_c.get("ok", false)):
			return rm_c
		if miles != null:
			miles.record_stat("coffee_sipped", 1)
		return {"ok": true, "item_id": iid, "gained": gained_sip, "stamina": st.current, "sips_left": 0}

	var rm := pk.remove_slot(slot_idx, 1)
	if not bool(rm.get("ok", false)):
		return rm
	var gained := st.eat(pts)
	if miles != null:
		miles.record_stat("fruit_eaten", 1)
	return {"ok": true, "item_id": iid, "gained": gained, "stamina": st.current}


func drop_from_pocket(slot_idx: int, player_cell: Vector2i, facing_dir: Vector2i, actor_pockets: IslePocketsScript = null) -> Dictionary:
	var pk := actor_pockets if actor_pockets != null else pockets
	if pk == null or tile_map == null:
		return {"ok": false, "reason": "not_ready"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_drop_disabled"}
	var sd := pk.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	if String(sd.get("id", "")) in ["camp_tent_kit", "partner_cabin_kit", "harbor_pass"]:
		return {"ok": false, "reason": "item_undroppable"}
	if pk.is_slot_locked(slot_idx):
		return {"ok": false, "reason": "item_protected"}
	var target := player_cell + facing_dir
	var drop_cell := Vector2i(-1, -1)
	if _can_drop_at(target.x, target.y) and tile_map.get_height(target.x, target.y) == tile_map.get_height(player_cell.x, player_cell.y):
		drop_cell = target
	else:
		var alt := find_free_drop_cells(player_cell.x, player_cell.y, 1)
		if not alt.is_empty():
			drop_cell = alt[0]
	if drop_cell.x < 0:
		return {"ok": false, "reason": "no_space_around"}
	var raw_sd_meta: Variant = sd.get("meta", {})
	var sd_meta: Dictionary = preserve_harbor_gift_meta(raw_sd_meta as Dictionary, (raw_sd_meta as Dictionary).duplicate(true)) if raw_sd_meta is Dictionary else {}
	var entry := spawn_ground_item(drop_cell.x, drop_cell.y, String(sd.get("id", "")), int(sd.get("qty", 1)), "ground_item", {
		"durability": int(sd.get("durability", -1)),
		"variant": String(sd.get("variant", "")),
		"meta": sd_meta,
		"player_dropped": true,
	})
	if entry.is_empty():
		return {"ok": false, "reason": "drop_placement_failed"}
	var rm := pk.remove_slot(slot_idx, int(sd.get("qty", 1)))
	if not bool(rm.get("ok", false)):
		tile_map.remove_placement(String(entry.get("id", "")))
		return rm
	return {"ok": true, "entry": entry, "cell": drop_cell}


const VALID_FURN_ROTS: Array[int] = [0, 45, 90, 135, 180, 225, 270, 315]


static func get_tile_footprint_for_rot(raw_w: int, raw_h: int, norm_rot: int) -> Vector2i:
	var r := posmod(norm_rot, 360)
	if r == 90 or r == 270:
		return Vector2i(raw_h, raw_w)
	if r == 45 or r == 135 or r == 225 or r == 315:
		var diag := maxi(raw_w, raw_h)
		return Vector2i(diag, diag)
	return Vector2i(raw_w, raw_h)


static func compute_outdoor_tile_footprint(iid: String, cdb: IsleContentDBScript, rot_deg: int) -> Vector2i:
	var raw_w := 1
	var raw_h := 1
	if cdb != null and cdb.has_item(iid):
		var idef := cdb.get_item(iid)
		var fp_a: Array = idef.get("fp", [2, 2]) as Array
		raw_w = maxi(1, int(ceil(float(int(fp_a[0]) if fp_a.size() >= 1 else 2) * 0.5)))
		raw_h = maxi(1, int(ceil(float(int(fp_a[1]) if fp_a.size() >= 2 else 2) * 0.5)))
	return get_tile_footprint_for_rot(raw_w, raw_h, posmod(rot_deg, 360))


static func _explain_outdoor_block_reason(tm: IsleTileMapScript, cx: int, cz: int, w_t: int, h_t: int, ignore_pid: String = "") -> Dictionary:
	if tm == null:
		return {"reason": "not_ready", "label": "不可摆放"}
	var base_lv := tm.get_height(cx, cz)
	var base_sy := tm.cell_surface_y(cx, cz) if tm.in_bounds(cx, cz) else 0.0
	for dz in range(h_t):
		for dx in range(w_t):
			var tx := cx + dx
			var tz := cz + dz
			if not tm.in_bounds(tx, tz):
				return {"reason": "out_of_bounds", "label": "超出家园范围"}
			if tm.is_boundary_ridge(tx, tz) or tm.is_gatehouse_cell(tx, tz) or tm.is_plaza_landmark_cell(tx, tz):
				return {"reason": "boundary", "label": "不可摆在此区域"}
			if tm.is_plaza_curb_clearance_cell(tx, tz):
				return {"reason": "plaza_curb", "label": "广场边缘不可摆放"}
			var is_vox_deck := tm.has_voxel_deck(tx, tz)
			var is_rooftop := tm.has_rooftop_surface(tx, tz)
			var g := tm.get_ground(tx, tz)
			if g == IsleTileMapScript.Ground.WATERFALL or (not is_vox_deck and not is_rooftop and (g == IsleTileMapScript.Ground.SEA or g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND)):
				return {"reason": "water", "label": "不能摆在水面"}
			if g == IsleTileMapScript.Ground.AIRPORT_DOCK:
				return {"reason": "dock", "label": "码头栈桥不可摆放"}
			if (not is_vox_deck and not is_rooftop and tm.get_height(tx, tz) != base_lv) or absf(tm.cell_surface_y(tx, tz) - base_sy) > 0.04:
				return {"reason": "uneven", "label": "地面高低不平"}
			if not tm.get_ramp_at(tx, tz).is_empty() or tm.is_bridge_cell(tx, tz) or tm.is_voxel_stair(tx, tz):
				return {"reason": "infra", "label": "不可挡住桥坡通道"}
			if is_rooftop:
				if tm.is_rooftop_hatch_cell(tx, tz):
					return {"reason": "rooftop_hatch", "label": "不可挡住天台出入舱口"}
				if tm.is_runtime_blocked_cell(tx, tz):
					return {"reason": "has_voxel_blocks", "label": "此处已有砌块"}
				var rocc := tm.get_rooftop_placement_at(tx, tz)
				if not rocc.is_empty() and (ignore_pid.is_empty() or String(rocc.get("id", "")) != ignore_pid):
					return {"reason": "blocked", "label": "此处已有物件或障碍"}
			else:
				if not is_vox_deck and tm.has_low_voxel_block_in_cell(tx, tz):
					return {"reason": "has_voxel_blocks", "label": "此处已有砌块"}
				if tm.is_building_doorway_or_apron_cell(tx, tz, ignore_pid):
					return {"reason": "building_apron", "label": "不可挡住房屋门口"}
				var occ := tm.get_any_placement_at(tx, tz)
				if not occ.is_empty() and (ignore_pid.is_empty() or String(occ.get("id", "")) != ignore_pid):
					return {"reason": "blocked", "label": "此处已有物件或障碍"}
	return {"reason": "blocked", "label": "此处无法摆放"}


const Layout = preload("res://scripts/isle/activities/isle_outdoor_layout.gd")

func place_furniture_from_pocket(
	slot_idx: int,
	player_cell: Vector2i,
	facing_dir: Vector2i,
	rot_deg: int = 0,
	target_cell: Vector2i = Vector2i(-99999, -99999),
	occupied_npc_cells: Array = [],
	home = null, catalog = null,
	placed_by: String = "player",
	placed_by_fp: String = ""
) -> Dictionary:
	if pockets == null or tile_map == null or db == null:
		return {"ok": false, "reason": "not_ready"}
	if tile_map.write_fence:
		return {"ok": false, "reason": "map_write_fenced"}
	if tile_map.is_harbor_bay():
		return {"ok": false, "reason": "harbor_place_disabled"}
	var sd := Layout.source(pockets, home, slot_idx)
	if IslePocketsScript.is_slot_dict_locked(sd):
		return {"ok": false, "reason": "locked"}
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	var cat := db.get_item_category(iid)
	if db.get_item(iid).has("infra_kind"):
		return {"ok": false, "reason": "requires_outdoor_workbench"}
	var use_explicit_target := target_cell.x > -90000
	if cat != "furniture" and cat != "fence" and db.get_item(iid).get("place") != "surface":
		if use_explicit_target:
			return {"ok": false, "reason": "not_furniture"}
		return drop_from_pocket(slot_idx, player_cell, facing_dir)
	var norm_rot := posmod(rot_deg, 360)
	if not (norm_rot in VALID_FURN_ROTS):
		norm_rot = 0
	var idef := db.get_item(iid)
	var fp_rot := compute_outdoor_tile_footprint(iid, db, norm_rot)
	var w_t := fp_rot.x
	var h_t := fp_rot.y
	var target := target_cell if use_explicit_target else (player_cell + facing_dir)
	if not use_explicit_target:
		if facing_dir.x < 0 and w_t > 1:
			target.x -= (w_t - 1)
		if facing_dir.y < 0 and h_t > 1:
			target.y -= (h_t - 1)
	var snap := Layout.snap(tile_map, db, catalog, iid, target)
	var is_blocking := snap.is_empty() and Layout.blocks(iid, idef, sd.get("meta", {}))
	if is_blocking and player_cell.x > -900 and Rect2i(target.x, target.y, w_t, h_t).has_point(player_cell):
		return {"ok": false, "reason": "overlaps_player", "label": "不能压在角色位置"}
	if is_blocking and not occupied_npc_cells.is_empty():
		var f_rect := Rect2i(target.x, target.y, w_t, h_t)
		for nc_v in occupied_npc_cells:
			if nc_v is Vector2i and f_rect.has_point(nc_v as Vector2i):
				return {"ok": false, "reason": "overlaps_npc", "label": "不能压在居民位置"}
	if snap.is_empty() and not tile_map.can_place_footprint(target.x, target.y, w_t, h_t, true, false, "", true):
		var br := _explain_outdoor_block_reason(tile_map, target.x, target.y, w_t, h_t)
		return {"ok": false, "reason": String(br["reason"]), "label": String(br["label"])}
	var site = Ranch.valid_site(tile_map,iid,target,w_t,h_t,norm_rot)
	if not site.ok:
		return {"ok":false,"reason":"blocked","label":site.reason}
	ground_seq += 1
	var pid := "pf_%d_%d_%d" % [target.x, target.y, ground_seq]
	var raw_fm_meta: Variant = sd.get("meta", {})
	var fm_meta: Dictionary = preserve_harbor_gift_meta(raw_fm_meta as Dictionary, (raw_fm_meta as Dictionary).duplicate(true)) if raw_fm_meta is Dictionary else {}
	Layout.clear_surface(fm_meta)
	fm_meta.merge(snap)
	# Positive provenance marker: never inherit a stale one from the pocket item's meta.
	var clean_by := placed_by.strip_edges().to_lower()
	var valid_by := clean_by in ["player", "partner", "guest", "world"] or (clean_by.begins_with("resident:") and clean_by.length() > 9)
	fm_meta["placed_by"] = clean_by if valid_by else "unknown"
	fm_meta.erase("placed_by_fp")
	if not placed_by_fp.is_empty():
		fm_meta["placed_by_fp"] = placed_by_fp
	var entry := {
		"id": pid,
		"kind": "fence" if cat == "fence" else "furniture",
		"item_id": iid,
		"cx": target.x,
		"cz": target.y,
		"w": w_t,
		"h": h_t,
		"rot": norm_rot,
		"blocking": is_blocking,
		"variant": String(sd.get("variant", "")),
		"meta": fm_meta,
	}
	if not tile_map.add_placement(entry):
		return {"ok": false, "reason": "placement_failed"}
	var rm := Layout.consume(pockets, home, slot_idx)
	if not bool(rm.get("ok", false)):
		tile_map.remove_placement(pid)
		return rm
	if nook_miles != null:
		nook_miles.set_stat_max("decor_placed_peak", count_outdoor_placed_decor(tile_map))
	var touched_acres := _collect_touched_acres(target.x, target.y, w_t, h_t)
	return {"ok": true, "entry": entry, "cell": target, "rot": norm_rot, "touched_acres": touched_acres}


func count_outdoor_placed_decor(p_tile_map: IsleTileMapScript = null) -> int:
	var tm := p_tile_map if p_tile_map != null else tile_map
	if tm == null or tm.is_harbor_bay():
		return 0
	var n := 0
	for pv in tm.placements.values():
		if pv is Dictionary and String((pv as Dictionary).get("kind", "")) in ["furniture", "fence"]:
			if _is_harbor_builtin_placement(pv as Dictionary):
				continue
			n += 1
	return n


func pickup_placed_furniture(
	pid: String,
	p_tile_map: IsleTileMapScript = null,
	p_pockets: IslePocketsScript = null,
	p_db: IsleContentDBScript = null,
	home = null
) -> Dictionary:
	var tm := p_tile_map if p_tile_map != null else tile_map
	var pk := p_pockets if p_pockets != null else pockets
	var _cdb := p_db if p_db != null else db
	if tm == null or pk == null or pid.is_empty():
		return {"ok": false, "reason": "not_ready"}
	if tm.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	if not tm.placements.has(pid):
		return {"ok": false, "reason": "not_found"}
	var entry := (tm.placements[pid] as Dictionary).duplicate(true)
	var kind := String(entry.get("kind", ""))
	if not (kind in ["furniture", "fence"]):
		return {"ok": false, "reason": "not_furniture"}
	var iid := String(entry.get("item_id", ""))
	var var_s := String(entry.get("variant", ""))
	var raw_em: Variant = entry.get("meta", {})
	var meta_d: Dictionary = preserve_harbor_gift_meta(raw_em as Dictionary, IslePlayerCommerceScript.strip_sale_meta_for_pocket(raw_em as Dictionary)) if raw_em is Dictionary else {}
	if iid.is_empty():
		return {"ok": false, "reason": "invalid_item"}
	if ranch!=null and ranch.busy(pid):
		return {"ok":false,"reason":"occupied","label":"先安置动物并取走余料和羽毛"}
	var stowed_group: Array = Layout.children(tm, pid)
	stowed_group.append(entry)
	var result := Layout.stow(tm, pk, home, _cdb, entry)
	if not result.ok:
		return result
	for sp_v in stowed_group:
		if sp_v is Dictionary:
			var sp_d := sp_v as Dictionary
			var sp_m: Dictionary = sp_d.get("meta", {}) as Dictionary if (sp_d.get("meta") is Dictionary) else {}
			IslePlayerCommerceScript.clear_pins_at_outdoor_spot(
				tm,
				int(sp_d.get("cx", 0)),
				int(sp_d.get("cz", 0)),
				String(sp_m.get("host_pid", "")),
				int(sp_m.get("surface_slot", -1))
			)
			IslePlayerCommerceScript.clear_pins_for_outdoor_host(tm, String(sp_d.get("id", "")))
	var cx := int(entry.get("cx", 0))
	var cz := int(entry.get("cz", 0))
	var w_t := maxi(1, int(entry.get("w", 1)))
	var h_t := maxi(1, int(entry.get("h", 1)))
	return {
		"ok": true,
		"pid": pid,
		"item_id": iid,
		"variant": var_s,
		"meta": meta_d,
		"cell": Vector2i(cx, cz),
		"touched_acres": _collect_touched_acres(cx, cz, w_t, h_t),
	}


func move_placed_furniture(
	pid: String,
	new_cell: Vector2i,
	new_rot: int,
	p_tile_map: IsleTileMapScript = null,
	p_db: IsleContentDBScript = null,
	player_cell: Vector2i = Vector2i(-999, -999),
	occupied_npc_cells: Array = [], catalog = null
) -> Dictionary:
	var tm := p_tile_map if p_tile_map != null else tile_map
	var cdb := p_db if p_db != null else db
	if tm == null or pid.is_empty():
		return {"ok": false, "reason": "not_ready"}
	if tm.write_fence:
		return {"ok": false, "reason": "write_fenced"}
	if not tm.placements.has(pid):
		return {"ok": false, "reason": "not_found"}
	var old_entry := (tm.placements[pid] as Dictionary).duplicate(true)
	var kind := String(old_entry.get("kind", ""))
	if not (kind in ["furniture", "fence"]):
		return {"ok": false, "reason": "not_furniture"}
	var iid := String(old_entry.get("item_id", ""))
	var norm_rot := posmod(new_rot, 360)
	if not (norm_rot in VALID_FURN_ROTS):
		norm_rot = posmod(int(old_entry.get("rot", 0)), 360)
	var old_cx := int(old_entry.get("cx", 0))
	var old_cz := int(old_entry.get("cz", 0))
	var old_w := maxi(1, int(old_entry.get("w", 1)))
	var old_h := maxi(1, int(old_entry.get("h", 1)))
	var w_t := old_w
	var h_t := old_h
	if cdb != null and cdb.has_item(iid):
		var fp_rot := compute_outdoor_tile_footprint(iid, cdb, norm_rot)
		w_t = fp_rot.x
		h_t = fp_rot.y
	var site = Ranch.valid_site(tm,iid,new_cell,w_t,h_t,norm_rot,pid)
	if not site.ok:
		return {"ok":false,"reason":"blocked","label":site.reason}
	var children := Layout.children(tm, pid)
	for member in children + [old_entry]:
		if Layout.locked(member):
			return {"ok": false, "reason": "locked", "label": "请先解锁物件"}
	var snap := Layout.snap(tm, cdb, catalog, iid, new_cell, pid)
	var is_blocking: bool = (bool(old_entry.get("blocking", true)) or old_entry.get("meta", {}).has("host_pid")) and snap.is_empty()
	if is_blocking and player_cell.x > -900 and Rect2i(new_cell.x, new_cell.y, w_t, h_t).has_point(player_cell):
		return {"ok": false, "reason": "overlaps_player", "label": "不能压在角色位置"}
	if is_blocking and not occupied_npc_cells.is_empty():
		var mf_rect := Rect2i(new_cell.x, new_cell.y, w_t, h_t)
		for nc_v in occupied_npc_cells:
			if nc_v is Vector2i and mf_rect.has_point(nc_v as Vector2i):
				return {"ok": false, "reason": "overlaps_npc", "label": "不能压在岛民位置"}

	# Validate destination footprint (ignoring self `pid`) BEFORE detaching so rejected moves cause zero nav_revision churn!
	if snap.is_empty() and not tm.can_place_footprint(new_cell.x, new_cell.y, w_t, h_t, true, false, pid, true):
		var br_m := _explain_outdoor_block_reason(tm, new_cell.x, new_cell.y, w_t, h_t, pid)
		return {"ok": false, "reason": String(br_m["reason"]), "label": String(br_m["label"])}
	var removed := tm.remove_placement(pid)
	if removed.is_empty():
		return {"ok": false, "reason": "remove_failed"}
	var moved_entry := old_entry.duplicate(true)
	moved_entry["cx"] = new_cell.x
	moved_entry["cz"] = new_cell.y
	moved_entry["w"] = w_t
	moved_entry["h"] = h_t
	moved_entry["rot"] = norm_rot
	moved_entry.blocking = is_blocking
	var moved_meta: Dictionary = moved_entry.get("meta", {})
	Layout.clear_surface(moved_meta)
	moved_meta.merge(snap)
	moved_entry.meta = moved_meta
	if not tm.add_placement(moved_entry):
		tm.add_placement(old_entry)
		return {"ok": false, "reason": "placement_failed"}

	for child in children:
		var linked: Dictionary = tm.remove_placement(child.id)
		linked.cx = new_cell.x
		linked.cz = new_cell.y
		linked.rot = posmod(int(linked.get("rot", 0)) + norm_rot - int(old_entry.get("rot", 0)), 360)
		tm.add_placement(linked)
	IslePlayerCommerceScript.relocate_pins_for_outdoor_host(
		tm,
		pid,
		new_cell.x,
		new_cell.y,
		norm_rot - int(old_entry.get("rot", 0)),
		not snap.is_empty()
	)
	var touched_acres := _collect_touched_acres(old_cx, old_cz, old_w, old_h)
	for ac in _collect_touched_acres(new_cell.x, new_cell.y, w_t, h_t):
		if not touched_acres.has(ac):
			touched_acres.append(ac)
	return {
		"ok": true,
		"pid": pid,
		"entry": moved_entry,
		"old_cell": Vector2i(old_cx, old_cz),
		"cell": new_cell,
		"rot": norm_rot,
		"touched_acres": touched_acres,
	}


static func _collect_touched_acres(cx: int, cz: int, w_t: int, h_t: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dz in range(h_t):
		for dx in range(w_t):
			var ac := IsleTileMapScript.cell_to_acre(cx + dx, cz + dz)
			if not out.has(ac):
				out.append(ac)
	return out


func to_dict() -> Dictionary:
	return {
		"native_fruit": native_fruit,
		"daily_secret_day": daily_secret_day,
		"daily_furniture_trees": daily_furniture_trees.duplicate(true),
		"daily_wasp_trees": daily_wasp_trees.duplicate(true),
		"daily_coin_trees": daily_coin_trees.duplicate(true),
		"tree_shake_counts": tree_shake_counts.duplicate(true),
		"ground_seq": ground_seq,
	}


func from_dict(d: Dictionary) -> void:
	native_fruit = String(d.get("native_fruit", "fruit_apple"))
	daily_secret_day = int(d.get("daily_secret_day", -1))
	daily_furniture_trees = (d.get("daily_furniture_trees", {}) as Dictionary).duplicate(true)
	daily_wasp_trees = (d.get("daily_wasp_trees", {}) as Dictionary).duplicate(true)
	daily_coin_trees = (d.get("daily_coin_trees", {}) as Dictionary).duplicate(true)
	tree_shake_counts.clear()
	var raw_shakes: Dictionary = d.get("tree_shake_counts", {}) as Dictionary if (d.get("tree_shake_counts") is Dictionary) else {}
	for k in raw_shakes.keys():
		var ks := String(k).strip_edges()
		if ks.is_empty():
			continue
		var sv := clampi(int(raw_shakes[k]), 0, MAX_SHAKES_PER_TREE_PER_DAY)
		if sv > 0:
			tree_shake_counts[ks] = sv
	ground_seq = maxi(1, int(d.get("ground_seq", 1)))
