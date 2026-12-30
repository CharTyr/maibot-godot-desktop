extends RefCounted
## Local choices only. All mutations run inside the caller's world transaction.
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const ProceduralCooking = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const HomesteadStorage = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")
const IndoorWorld = preload("res://scripts/isle/core/isle_indoor_world.gd")
const CASH_BUFFER := 2400
const FREE_SLOTS := 5
const AUTO_GARDEN_OFFSETS: Array[Vector2i] = [
	Vector2i(5, 1), Vector2i(6, 1), Vector2i(5, 2), Vector2i(6, 2),
	Vector2i(-2, 1), Vector2i(-3, 1), Vector2i(-2, 2), Vector2i(-3, 2),
	Vector2i(5, 0), Vector2i(6, 0), Vector2i(5, -1), Vector2i(6, -1),
	Vector2i(0, -2), Vector2i(1, -2), Vector2i(2, -2), Vector2i(3, -2),
]


static func funds(k: Node) -> int:
	return k.wallet.pocket_bells + k.wallet.abd_bells


static func excluded(k: Node, cid: String = "clover") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var pk: Variant = k.call("get_resident_pockets", key) if k.has_method("get_resident_pockets") else (k.pockets if key == "clover" else null)
	if pk == null:
		return {}
	var result := {}
	for i in pk.capacity:
		var item: Dictionary = pk.slots[i]
		if i == pk.equipped_slot or Life.protected(item) or item.get("meta", {}).get("is_rare_variant", false):
			result[i] = true
	return result


static func reserve(k: Node, id: String) -> int:
	if id == "tree_branch":
		return 5
	if k.db.get_item_category(id) == "crop":
		if not k.diy.cooking_unlocked:
			return 2
		return 5 if id in ["crop_wheat", "crop_sugarcane"] else 3
	if k.db.get_item_category(id) == "fruit" and funds(k) >= CASH_BUFFER:
		return 3
	return 1


static func food_count(k: Node) -> int:
	var total := 0
	for item in k.pockets.slots:
		if item.is_empty() or Life.protected(item):
			continue
		var iid := String(item.get("id", ""))
		if iid == "spoiled_food":
			continue
		var meta_d: Dictionary = item.get("meta", {}) if item.get("meta") is Dictionary else {}
		if meta_d.get("fresh_u") is Array and not (meta_d["fresh_u"] as Array).is_empty():
			if int((meta_d["fresh_u"] as Array)[0]) <= 0:
				continue
		var ed_pts := int(k.db.get_slot_edible_stamina(item)) if k.db.has_method("get_slot_edible_stamina") else int(k.db.get_edible_stamina(iid))
		if ed_pts > 0 and k.db.get_item(iid).get("max_sips", 0) <= 1:
			total += int(item.qty)
	return total


static func _shared_homes(k: Node, cid: String = "clover") -> Array:
	if k != null and k.has_method("get_shared_homes_for_materials"):
		return k.call("get_shared_homes_for_materials", cid) as Array
	return HomesteadStorage.collect_player_homes(k.get("homes") if k != null else null, k.get("home") if k != null else null)


# Sell repeat catches first. A tent has no storage, so common fish may also
# be sold individually under pressure. Never dispose of unrelated possessions.
static func sorting_plan(k: Node) -> Dictionary:
	var space: int = k.pockets.count_free_slots()
	var homes := _shared_homes(k, "clover")
	var has_built_home := false
	for h_v in homes:
		if h_v != null and int(h_v.get("stage")) > 0:
			has_built_home = true
			break
	var can_store_home: bool = k.onboarding.player_tent_cell.x >= 0 and has_built_home
	var capacity: int = maxi(0, HomesteadStorage.get_total_storage_capacity(homes) - HomesteadStorage.get_total_storage_used(homes)) if can_store_home else 0
	var skip := excluded(k)
	var fish := {}
	for h_v in homes:
		if h_v == null or not (h_v.get("storage_items") is Array):
			continue
		for item in (h_v.get("storage_items") as Array):
			if item is Dictionary and k.db.get_item_category(String((item as Dictionary).get("id", ""))) == "fish":
				fish[String((item as Dictionary).get("id", ""))] = -1
	var sell := []
	var store := []
	var prices := {}
	var materials := []
	for i in k.pockets.capacity:
		var item: Dictionary = k.pockets.slots[i]
		if item.is_empty() or skip.has(i):
			continue
		var category: String = k.db.get_item_category(item.id)
		if category == "fish":
			# Keep the best specimen of each species, independent of pocket order.
			prices[i] = Cabin.Shop.quote_single_unit_sell(item, k.db, k.onboarding.native_fruit)
			if not fish.has(item.id):
				fish[item.id] = i
			else:
				var kept: int = fish[item.id]
				if kept >= 0 and prices[i] > prices[kept]:
					sell.append(kept)
					fish[item.id] = i
				else:
					sell.append(i)
		elif (category == "material" or category == "shell") and item.get("meta", {}).is_empty() and not k.db.item_has_tag(item.id, "unsellable"):
			materials.append(i)
	if space > 3 and funds(k) >= CASH_BUFFER and sell.size() < 3:
		return {}
	# When space is tight in a tent, let the lowest-value single catches go first.
	var common := fish.values().filter(func(slot): return slot >= 0)
	common.sort_custom(func(a, b): return prices[a] < prices[b])
	if space > 3:
		if sell.is_empty() and funds(k) < 400 and common.size() >= 2:
			sell.append(common.front())
		return {"sell": sell, "store": []} if not sell.is_empty() else {}
	var primary_h: Variant = homes[0] if not homes.is_empty() else k.home
	for i in common + materials:
		if space + sell.size() + store.size() >= FREE_SLOTS:
			break
		var item_s: Dictionary = k.pockets.slots[i]
		var need_slots: int = primary_h.calc_storage_slots_needed(String(item_s.id), int(item_s.qty), String(item_s.get("variant", "")), item_s.get("meta", {}) as Dictionary, k.db) if primary_h != null else 1
		if can_store_home and capacity >= need_slots:
			store.append(i)
			capacity -= need_slots
		elif i in common:
			sell.append(i)
	if sell.is_empty() and store.is_empty():
		return {}
	return {"sell": sell, "store": store}


static func tidy(k: Node) -> Dictionary:
	var plan := sorting_plan(k)
	if plan.is_empty():
		return {"ok": false, "reason": "nothing_to_sort"}
	var earned := 0
	var stored := 0
	var contents := []
	var catches := []
	if not plan.store.is_empty() and (not k.is_interior_active() or not IndoorWorld.is_player_home_site(String(k._interior_stage.site_id))):
		return {"ok": false, "reason": "not_home"}
	var homes := _shared_homes(k, "clover")
	for i in plan.store:
		var moved: Dictionary = HomesteadStorage.deposit_to_shared_storage(i, k.pockets, homes, k.db, "clover")
		if not moved.ok:
			return moved
		stored += int(moved.qty)
		contents.append({"item_id": moved.item_id, "qty": moved.qty})
	if stored > 0:
		k.villagers.life.record(k, "store", "收进家里 ×%d" % stored, {"items": contents, "qty": stored})
	for i in plan.sell:
		var item: Dictionary = k.pockets.get_slot(i)
		var sold := Cabin.sell(k, i, item, true, true)
		if not sold.ok:
			return sold
		earned += int(sold.price)
		catches.append({"item_id": item.id, "price": sold.price})
	if earned > 0:
		k.villagers.life.record(k, "sell", "卖出渔获 ×%d  +%d G" % [plan.sell.size(), earned], {"earned": earned, "qty": plan.sell.size(), "items": catches})
	return {"ok": true, "earned": earned, "stored": stored}


static func _improvise_freeform_dna(k: Node, skip: Dictionary) -> String:
	var pocket_counts: Dictionary = {}
	for i in k.pockets.capacity:
		if skip.has(i):
			continue
		var sd: Dictionary = k.pockets.slots[i]
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if ProceduralCooking.is_culinary_ingredient(iid, k.db):
			pocket_counts[iid] = int(pocket_counts.get(iid, 0)) + int(sd.get("qty", 1))
	var counts: Dictionary = {}
	for pid_k in pocket_counts.keys():
		var pid_s := String(pid_k)
		var surplus := maxi(0, int(pocket_counts[pid_s]) - 2)
		if surplus > 0:
			counts[pid_s] = surplus
	var shared_homes := _shared_homes(k, "clover")
	for h_v in shared_homes:
		if h_v != null and h_v.get("fridge_items") is Array:
			for fst in (h_v.get("fridge_items") as Array):
				if fst is Dictionary and not (fst as Dictionary).is_empty() and not Life.protected(fst as Dictionary):
					var fiid := String((fst as Dictionary).get("id", ""))
					if ProceduralCooking.is_culinary_ingredient(fiid, k.db):
						counts[fiid] = int(counts.get(fiid, 0)) + int((fst as Dictionary).get("qty", 1))
	if counts.is_empty():
		return ""
	var cands: Array[String] = []
	for ik in counts.keys():
		var iks := String(ik)
		if int(counts[iks]) > 0 and not (iks in ["food_sugar", "food_brown_sugar", "weed_clump"]):
			cands.append(iks)
	if cands.is_empty():
		return ""
	cands.sort_custom(func(a: String, b: String) -> bool:
		var qa := int(counts[a])
		var qb := int(counts[b])
		if qa != qb:
			return qa > qb
		return a < b
	)
	var pick_ing: Dictionary = {}
	var total_pick_qty: int = 0
	for ci in range(mini(2, cands.size())):
		var cid_i := cands[ci]
		var q_i := mini(2, int(counts[cid_i]))
		pick_ing[cid_i] = q_i
		total_pick_qty += q_i
	if total_pick_qty < 2:
		return ""
	var raining := bool(k.is_currently_raining()) if k.has_method("is_currently_raining") else false
	var method_id := "stew" if raining else "sear"
	var glaze_id := "terra" if raining else "cream"
	var dna := ProceduralCooking.encode_dna(method_id, glaze_id, 0, pick_ing, k.db)
	if dna.is_empty():
		return ""
	if not bool(k.diy.can_cook_freeform({"variant": dna}, k.pockets, 1, skip, {}, shared_homes).get("ok", false)):
		return ""
	return "freeform:" + dna


static func recipe(k: Node) -> String:
	if not k.diy.cooking_unlocked:
		return ""
	var skip := excluded(k)
	var shared_homes := _shared_homes(k, "clover")
	for crec in k.diy.get_custom_recipes():
		var crid := String(crec.get("id", ""))
		if not crid.is_empty() and k.diy.can_craft_on(crid, k.pockets, "cooking", 1, skip, {}, shared_homes).ok:
			return crid
	var prep := ""
	for rid in k.diy.learned_recipes:
		if k.diy.get_recipe_station_kind(rid) != "cooking":
			continue
		var data: Dictionary = k.db.get_recipe(rid)
		if not k.diy.can_craft_on(rid, k.pockets, "cooking", 1, skip, {}, shared_homes).ok:
			continue
		if k.db.get_edible_stamina(data.output) > 0:
			return rid
		if data.get("cook_sub") == "prep" and k.pockets.count_item(data.output) == 0:
			prep = rid
	var free_dna := _improvise_freeform_dna(k, skip)
	if not free_dna.is_empty():
		return free_dna
	return prep


static func cook(k: Node, rid: String) -> Dictionary:
	var dt_c: Dictionary = k.clock.get_datetime() if k.get("clock") != null else {"month": 6}
	var cook_ctx := {
		"season": k.clock.get_season_id() if k.get("clock") != null else "",
		"month": int(dt_c.get("month", 6)),
		"hemisphere": k.clock.hemisphere if k.get("clock") != null else "north",
		"is_lake": k.tile_map != null and k.tile_map.is_lake(),
	}
	var shared_homes := _shared_homes(k, "clover")
	var result: Dictionary
	if rid.begins_with("freeform:"):
		var dna := rid.trim_prefix("freeform:")
		result = k.diy.cook_freeform({"variant": dna}, k.pockets, k.nook_miles, 1, excluded(k), cook_ctx, shared_homes, "clover")
	else:
		result = k.diy.craft_on(rid, k.pockets, "cooking", k.nook_miles, 1, excluded(k), cook_ctx, shared_homes, null, "clover")
	if result.ok:
		var dish_nm := String(result.get("dish_name", ""))
		if dish_nm.is_empty():
			dish_nm = k.db.get_item_name(result.output)
		k.villagers.life.record(k, "cooking", "做了%s ×%d" % [dish_nm, result.qty], {"item_id": result.output, "variant": String(result.get("variant", "")), "qty": result.qty})
		k.villagers.life.effort(2)
	return result


static func choose_seed(k: Node) -> Dictionary:
	for i in k.pockets.capacity:
		var item: Dictionary = k.pockets.slots[i]
		if str(item.get("id", "")).begins_with("start_") and not Life.protected(item):
			return {"slot": i, "id": item.id, "item": item.duplicate(true)}
	if k.pockets.count_free_slots() < 2:
		return {}
	var shop: Cabin = k.villagers.cabin
	for id in ["start_potato", "start_tomato", "start_carrot", "start_wheat", "start_sugarcane", "start_pumpkin"]:
		if shop.stock.has(id) and funds(k) >= CASH_BUFFER + k.db.get_item(id).buy_price:
			return {"slot": -1, "id": id, "stock": shop.stock[id]}
	return {}


static func plot(k: Node) -> Dictionary:
	var home: Vector2i = k.onboarding.player_tent_cell
	if home.x < 0:
		return {}
	var supply := choose_seed(k)
	if supply.is_empty():
		return {}
	# A small patch beside the house, clear of the entrance and existing paths.
	var porch := Vector2i(home.x + 1, home.y + 3)
	var check_reach: bool = bool(k.tile_nav.is_walkable(porch.x, porch.y))
	for offset in AUTO_GARDEN_OFFSETS:
		var cell: Vector2i = home + offset
		if not free_plot(k, cell):
			continue
		for step in [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP]:
			var stand: Vector2i = cell + step
			if k.tile_nav.is_walkable(stand.x, stand.y) and k.tile_map.get_height(stand.x, stand.y) == k.tile_map.get_height(cell.x, cell.y):
				if not check_reach or bool(k.tile_nav.find_path_cells(porch, stand, false, false).get("ok", false)):
					return {"cell": cell, "stand": stand, "seed": supply}
	return {}


static func is_in_auto_garden(k: Node, cell: Vector2i) -> bool:
	if k == null or k.onboarding == null or k.onboarding.player_tent_cell.x < 0:
		return false
	var home: Vector2i = k.onboarding.player_tent_cell
	for offset in AUTO_GARDEN_OFFSETS:
		if home + offset == cell:
			return true
	return false


static func total_available_item_count(k: Node, item_id: String) -> int:
	if k == null or item_id.is_empty():
		return 0
	var total := 0
	if k.pockets != null:
		total += int(k.pockets.count_item(item_id))
	for h_v in _shared_homes(k, "clover"):
		if h_v != null and h_v.get("fridge_items") is Array:
			for fi_v in (h_v.get("fridge_items") as Array):
				if fi_v is Dictionary and String((fi_v as Dictionary).get("id", "")) == item_id:
					total += int((fi_v as Dictionary).get("qty", 1))
	return total


static func can_auto_harvest_crop(k: Node, p: Dictionary) -> bool:
	if k == null or p.is_empty() or String(p.get("kind", "")) != "crop":
		return false
	var md: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
	if int(md.get("stage", 0)) < 3:
		return false
	var cell := Vector2i(int(p.get("cx", -1)), int(p.get("cz", -1)))
	var owns_plot := bool(md.get("auto_plot", false)) or is_in_auto_garden(k, cell)
	if not owns_plot:
		return false
	if k.villagers != null and k.villagers.life != null and float(k.villagers.life.fullness) <= Life.HUNGRY:
		return true
	var ct := String(md.get("crop_type", ""))
	var prod_id := String(md.get("produce_id", ""))
	if prod_id.is_empty() and not ct.is_empty():
		prod_id = "crop_%s" % ct
	if prod_id.is_empty():
		return false
	return total_available_item_count(k, prod_id) < maxi(4, reserve(k, prod_id))


static func free_plot(k: Node, cell: Vector2i) -> bool:
	return Map.in_bounds(cell.x, cell.y) and k.tile_map.get_ground(cell.x, cell.y) == Map.Ground.GRASS \
		and k.tile_map.get_path(cell.x, cell.y) == Map.PathKind.NONE and k.tile_map.get_any_placement_at(cell.x, cell.y).is_empty()


static func plant(k: Node, plan: Dictionary) -> Dictionary:
	var here: Vector2i = k.get_player_cell()
	var cell: Vector2i = plan.cell
	if here.distance_squared_to(cell) > 2 or not free_plot(k, cell) or k.tile_map.get_height(here.x, here.y) != k.tile_map.get_height(cell.x, cell.y):
		return {"ok": false, "reason": "plot_unavailable"}
	var supply: Dictionary = plan.seed
	var slot: int = supply.slot
	if slot < 0:
		if funds(k) < CASH_BUFFER + k.db.get_item(supply.id).buy_price:
			return {"ok": false, "reason": "low_funds"}
		var bought: Dictionary = k.villagers.cabin.buy(k, supply.id, supply.stock)
		if not bought.ok:
			return bought
		for i in k.pockets.capacity:
			if k.pockets.slots[i].get("meta", {}).get("stock_id") == supply.stock:
				slot = i
				break
	elif k.pockets.get_slot(slot) != supply.item:
		return {"ok": false, "reason": "seed_changed"}
	var item: Dictionary = k.pockets.get_slot(slot)
	if item.get("id") != supply.id or Life.protected(item):
		return {"ok": false, "reason": "seed_unavailable"}
	var result: Dictionary = k.rocks_dig.plant_from_pocket(slot, cell, k.tile_map, k.pockets, k.db, k.nook_miles, here,
		k.flora_genetics, k.farming, k.gyroids, k.session.world_seed, k.clock.get_current_day_key(), k.is_currently_raining())
	if result.ok:
		var pid := String(result.get("placement_id", ""))
		if not pid.is_empty() and k.tile_map != null and k.tile_map.placements.has(pid):
			var upd := (k.tile_map.placements[pid] as Dictionary).duplicate(true)
			var md: Dictionary = (upd.get("meta", {}) as Dictionary).duplicate(true) if (upd.get("meta") is Dictionary) else {}
			md["auto_plot"] = true
			upd["meta"] = md
			k.tile_map.update_placement(pid, upd)
		k.villagers.life.record(k, "plant", "种下" + k.db.get_item_name(item.id), {"item_id": item.id, "x": cell.x, "z": cell.y})
		k.villagers.life.effort(2)
	return result
