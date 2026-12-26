extends RefCounted
class_name IsleDiy
## ACNH DIY Recipe Book & Atomic Workbench Crafting Engine.
## Enforces Astra's atomic can_replace_items simulation so full-pocket crafting works
## cleanly whenever ingredients free up space, and supports batch crafting (1..5).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")

const PROGRESSION_LOCKED_RECIPES: Array[String] = [
	"diy_golden_watering_can",
	"diy_bridge_suspension", "diy_bridge_wooden_plank", "diy_bridge_stone", "diy_bridge_brick", "diy_incline_stone", "diy_incline_brick",
]

const RETIRED_RECIPES: Array[String] = [
	"diy_slingshot",
	"diy_golden_slingshot",
	"diy_ladder",
]

var workbench_home: Variant
var db: IsleContentDBScript
var learned_recipes: Array[String] = []
var crafted_count: int = 0
var crafted_by_recipe: Dictionary = {} # recipe_id -> int count
var cooking_unlocked: bool = false
var cooked_count: int = 0
var _import_errors: Array[String] = []


func setup(p_db: IsleContentDBScript) -> void:
	db = p_db
	ensure_starter_recipes()


func reset_fresh(_seed: int = 0) -> void:
	learned_recipes.clear()
	crafted_count = 0
	crafted_by_recipe.clear()
	cooking_unlocked = false
	cooked_count = 0
	_import_errors.clear()
	ensure_starter_recipes()


func unlock_chef_recipes(p_db: IsleContentDBScript = null, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	var use_db := p_db if p_db != null else db
	var added: Array[String] = []
	cooking_unlocked = true
	if use_db != null:
		for r in use_db.recipes:
			var rd := r as Dictionary
			if bool(rd.get("chef_pack", false)):
				var rid := String(rd.get("id", ""))
				if not rid.is_empty() and not learned_recipes.has(rid):
					learned_recipes.append(rid)
					added.append(rid)
	if nook_miles != null:
		nook_miles.set_stat_max("diy_recipes_learned", learned_recipes.size())
	return {"ok": true, "unlocked": true, "added_recipes": added}


func get_recipe_station_kind(recipe_id: String) -> String:
	if db == null:
		return "craft"
	var recipe := db.get_recipe(recipe_id)
	return String(recipe.get("workbench_kind", "craft"))


func ensure_starter_recipes() -> void:
	if db == null:
		return
	for rid in db.get_starter_recipe_ids():
		if not learned_recipes.has(rid):
			learned_recipes.append(rid)


func is_learned(recipe_id: String) -> bool:
	return learned_recipes.has(recipe_id)


func learn_recipe(recipe_id: String, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	if RETIRED_RECIPES.has(recipe_id):
		return {"ok": false, "reason": "retired_recipe"}
	if db == null or db.get_recipe(recipe_id).is_empty():
		return {"ok": false, "reason": "unknown_recipe"}
	if learned_recipes.has(recipe_id):
		return {"ok": false, "reason": "already_learned"}
	learned_recipes.append(recipe_id)
	if nook_miles != null:
		nook_miles.set_stat_max("diy_recipes_learned", learned_recipes.size())
	return {"ok": true, "recipe_id": recipe_id}


static func _read_slot_ro(pockets: IslePocketsScript, idx: int) -> Dictionary:
	if pockets == null:
		return {}
	if pockets.has_method("peek_slot"):
		return pockets.call("peek_slot", idx) as Dictionary
	return pockets.get_slot(idx)


func learn_card_from_pocket(pockets: IslePocketsScript, slot_idx: int, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "no_pockets"}
	var sd := _read_slot_ro(pockets, slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "diy_recipe_card":
		return {"ok": false, "reason": "not_recipe_card"}
	var meta: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
	var rid := String(meta.get("recipe_id", ""))
	if PROGRESSION_LOCKED_RECIPES.has(rid):
		return {"ok": false, "reason": "progression_locked_recipe"}
	var lr := learn_recipe(rid, nook_miles)
	if not bool(lr.get("ok", false)):
		return lr
	pockets.remove_slot(slot_idx, 1)
	return {"ok": true, "recipe_id": rid}


func get_unlearned_recipe_ids(include_progression_locked: bool = false, include_cooking: bool = false) -> Array[String]:
	var out: Array[String] = []
	if db == null:
		return out
	for r in db.recipes:
		var rd := r as Dictionary
		var rid := String(rd.get("id", ""))
		if not rid.is_empty() and not learned_recipes.has(rid):
			if not include_progression_locked and (PROGRESSION_LOCKED_RECIPES.has(rid) or bool(rd.get("cafe_exclusive", false)) or bool(rd.get("seasonal_locked", false))):
				continue
			if String(rd.get("workbench_kind", "craft")) == "cooking" and not (include_cooking and cooking_unlocked):
				continue
			out.append(rid)
	return out


func get_all_droppable_recipe_ids(include_cooking: bool = false) -> Array[String]:
	var out: Array[String] = []
	if db == null:
		return out
	for r in db.recipes:
		var rd := r as Dictionary
		var rid := String(rd.get("id", ""))
		if not rid.is_empty() and not PROGRESSION_LOCKED_RECIPES.has(rid) and not bool(rd.get("cafe_exclusive", false)) and not bool(rd.get("seasonal_locked", false)):
			if String(rd.get("workbench_kind", "craft")) == "cooking" and not (include_cooking and cooking_unlocked):
				continue
			out.append(rid)
	return out


func _scaled_ingredients(recipe: Dictionary, batch_qty: int) -> Dictionary:
	var raw := recipe.get("ingredients", {}) as Dictionary
	var out := {}
	for k in raw.keys():
		out[String(k)] = int(raw[k]) * batch_qty
	return out


func get_g6_regional_recipe_ids(p_db: IsleContentDBScript = null) -> Array[String]:
	var use_db := p_db if p_db != null else db
	var out: Array[String] = []
	if use_db == null:
		return out
	for r in use_db.recipes:
		if not (r is Dictionary):
			continue
		var rd := r as Dictionary
		var out_id := String(rd.get("output", ""))
		var rid := String(rd.get("id", ""))
		if not rid.is_empty() and IsleFoodEcologyScript.G6_REGIONAL_DISH_IDS.has(out_id):
			out.append(rid)
	return out


func _build_outputs(recipe: Dictionary, batch_qty: int, out_meta: Dictionary = {}) -> Array:
	var out_id := String(recipe.get("output", ""))
	var out_qty := maxi(1, int(recipe.get("qty", 1))) * batch_qty
	var lim := db.get_stack_limit(out_id) if db != null else 1
	var list: Array = []
	if lim <= 1:
		for _i in range(out_qty):
			var rec := {"id": out_id, "qty": 1, "durability": -1}
			if not out_meta.is_empty():
				rec["meta"] = out_meta.duplicate(true)
			list.append(rec)
	else:
		var rec_m := {"id": out_id, "qty": out_qty, "durability": -1}
		if not out_meta.is_empty():
			rec_m["meta"] = out_meta.duplicate(true)
		list.append(rec_m)
	return list


func _collect_harbor_gift_taint(req: Dictionary, pockets: IslePocketsScript, excluded: Dictionary) -> Dictionary:
	## Scans exact slots to be consumed (matching IslePockets.consume_items reverse order):
	## if ANY consumed ingredient carries harbor_gift, propagates 0 G harbor_gift provenance to crafted output!
	var any_gift := false
	var single_source: Dictionary = {}
	var multi_source := false
	var slot_n := pockets.slots.size()
	for k in req.keys():
		var item_id := String(k)
		var rem := int(req[k])
		if rem <= 0:
			continue
		for i in range(slot_n - 1, -1, -1):
			if rem <= 0:
				break
			if excluded.has(i):
				continue
			var sd := _read_slot_ro(pockets, i)
			if sd.is_empty() or String(sd.get("id", "")) != item_id:
				continue
			var take := mini(int(sd.get("qty", 0)), rem)
			if take <= 0:
				continue
			rem -= take
			if IslePocketsScript.is_harbor_gift_slot(sd):
				any_gift = true
				var prov := IslePocketsScript.extract_preserved_harbor_gift_meta(sd.get("meta", {}))
				if single_source.is_empty():
					single_source = prov
				elif not IslePocketsScript.harbor_gift_metas_stack_compatible(single_source, prov):
					multi_source = true
	if not any_gift:
		return {}
	if not multi_source and not single_source.is_empty():
		return single_source
	return {"harbor_gift": true, "sell_price_override": 0}


func _collect_cooking_provenance(req: Dictionary, pockets: IslePocketsScript, excluded: Dictionary, cook_ctx: Dictionary = {}) -> Dictionary:
	## Collects terroir, rare_cut, and peak_season metadata from the exact pocket slots that will be consumed.
	## Zero cooking XP or levels — strictly objective ingredient provenance!
	var terroir := ""
	var rare_cut := false
	var peak_season := false
	var season_id := String(cook_ctx.get("season", ""))
	var month_i := int(cook_ctx.get("month", 0))
	var hemi := String(cook_ctx.get("hemisphere", "north"))
	var is_lake := bool(cook_ctx.get("is_lake", false))
	var slot_n := pockets.slots.size()
	for k in req.keys():
		var item_id := String(k)
		var rem := int(req[k])
		if rem <= 0:
			continue
		for i in range(slot_n - 1, -1, -1):
			if rem <= 0:
				break
			if excluded.has(i):
				continue
			var sd := _read_slot_ro(pockets, i)
			if sd.is_empty() or String(sd.get("id", "")) != item_id:
				continue
			var take := mini(int(sd.get("qty", 0)), rem)
			if take <= 0:
				continue
			rem -= take
			var smd: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
			var st_t := String(smd.get("terroir", "")).strip_edges().to_lower()
			if terroir.is_empty():
				if not st_t.is_empty():
					terroir = st_t
				elif item_id in ["sea_wakame_kelp", "sea_sea_grapes", "manila_clam", "fruit_coconut"]:
					terroir = "ocean"
				elif item_id.find("lake") >= 0:
					terroir = "lake"
				elif db != null and db.get_item_category(item_id) in ["fish", "sea"]:
					terroir = String(IsleFoodEcologyScript.infer_critter_terroir(item_id, smd, db, is_lake).get("terroir", ""))
			if bool(smd.get("rare_cut", false)):
				rare_cut = true
			if IsleFoodEcologyScript.is_ingredient_peak_season(item_id, smd, season_id, month_i, hemi, false, db):
				peak_season = true
	var out: Dictionary = {}
	if not terroir.is_empty():
		out["terroir"] = terroir
	if rare_cut:
		out["rare_cut"] = true
	if peak_season or rare_cut:
		out["peak_season"] = true
	return out


static func add_storage_counts(home, counts: Dictionary, totals: Dictionary) -> void:
	if home == null:
		return
	for stack in home.storage_items:
		var iid := String(stack.id)
		totals[iid] = int(totals.get(iid, 0)) + int(stack.qty)
		if not IslePocketsScript.is_slot_dict_locked(stack) and not stack.get("locked", false):
			counts[iid] = int(counts.get(iid, 0)) + int(stack.qty)


func _consume_linked(req: Dictionary, pockets: IslePocketsScript, excluded: Dictionary, home) -> Dictionary:
	# consume_items walks backwards: put storage first so pocket slots are used first.
	var view := IslePocketsScript.new()
	view.db = db
	var n: int = home.storage_items.size()
	view.slots = home.storage_items.duplicate()
	for i in n:
		if req.has(view.slots[i].id):
			view.slots[i] = view.slots[i].duplicate(true)
	view.slots.append_array(pockets.slots.duplicate(true))
	view.capacity = view.slots.size()
	var skip := {}
	for i in n:
		if view.is_slot_locked(i) or view.slots[i].get("locked", false):
			skip[i] = true
	for i in excluded:
		skip[n + int(i)] = true
	var gift := _collect_harbor_gift_taint(req, view, skip)
	var result := view.consume_items(req, skip, true)
	if result.ok:
		home.edit_storage().assign(view.slots.slice(0, n).filter(func(st): return not st.is_empty()))
		pockets.edit_slots().assign(view.slots.slice(n))
		result["gift"] = gift
	return result


func can_craft_on(recipe_id: String, pockets: IslePocketsScript, station_kind: String = "craft", batch_qty: int = 1, excluded := {}, cook_ctx: Dictionary = {}, home: Variant = null) -> Dictionary:
	if db == null or pockets == null:
		return {"ok": false, "reason": "missing_dep"}
	if batch_qty < 1 or batch_qty > 5:
		return {"ok": false, "reason": "invalid_batch"}
	var recipe := db.get_recipe(recipe_id)
	if recipe.is_empty():
		return {"ok": false, "reason": "unknown_recipe"}
	if not (station_kind in ["craft", "cooking"]):
		return {"ok": false, "reason": "invalid_station"}
	var req_station := String(recipe.get("workbench_kind", "craft"))
	if req_station == "cooking" and not cooking_unlocked:
		return {"ok": false, "reason": "cooking_locked"}
	if req_station != station_kind:
		return {"ok": false, "reason": "wrong_station"}
	if not learned_recipes.has(recipe_id):
		return {"ok": false, "reason": "not_learned"}
	var req := _scaled_ingredients(recipe, batch_qty)
	var eff_excl: Dictionary = pockets.get_protected_slot_set(true)
	var has_base_excluded := excluded is Dictionary and not (excluded as Dictionary).is_empty()
	if has_base_excluded:
		for k_ex in (excluded as Dictionary).keys():
			eff_excl[int(k_ex)] = true
	var has_eff_excluded := not eff_excl.is_empty()
	var counts: Dictionary = {}
	var all_counts: Dictionary = {}
	var free_slots := 0
	var slot_n := pockets.slots.size()
	for i in range(slot_n):
		var sd := _read_slot_ro(pockets, i)
		if sd.is_empty():
			free_slots += 1
			continue
		if has_base_excluded and (excluded as Dictionary).has(i):
			continue
		var sid := String(sd.get("id", ""))
		if req.has(sid):
			var q := int(sd.get("qty", 0))
			all_counts[sid] = int(all_counts.get(sid, 0)) + q
			if not (has_eff_excluded and eff_excl.has(i)):
				counts[sid] = int(counts.get(sid, 0)) + q
	if home != null and req_station == "craft":
		add_storage_counts(home, counts, all_counts)
	var locked_short := false
	for k in req.keys():
		var need := int(req[k])
		var ks := String(k)
		if need > 0 and int(counts.get(ks, 0)) < need:
			if int(all_counts.get(ks, 0)) >= need:
				locked_short = true
			else:
				return {"ok": false, "reason": "insufficient_materials"}
	if locked_short:
		return {"ok": false, "reason": "materials_locked"}
	# Fast O(1) short-circuit avoiding full IslePockets clone when empty slots already cover all outputs!
	var out_id := String(recipe.get("output", ""))
	var out_qty := maxi(1, int(recipe.get("qty", 1))) * batch_qty
	var lim := maxi(1, db.get_stack_limit(out_id)) if db != null else 1
	var needed_slots := out_qty if lim <= 1 else int(ceil(float(out_qty) / float(lim)))
	if free_slots >= needed_slots or (home != null and req_station == "craft"):
		return {"ok": true, "station_kind": req_station}
	var sim_meta: Dictionary = {}
	var gift_taint_sim := _collect_harbor_gift_taint(req, pockets, eff_excl)
	if req_station == "cooking":
		var prov_sim := _collect_cooking_provenance(req, pockets, eff_excl, cook_ctx)
		for gk in gift_taint_sim.keys():
			prov_sim[gk] = gift_taint_sim[gk]
		if IsleFoodEcologyScript.is_perishable(out_id, db):
			sim_meta = IsleFoodEcologyScript.make_fresh_meta(out_id, out_qty, db, prov_sim)
		else:
			sim_meta = prov_sim
	elif not gift_taint_sim.is_empty():
		sim_meta = gift_taint_sim.duplicate(true)
	var outs := _build_outputs(recipe, batch_qty, sim_meta)
	if not pockets.can_replace_items(req, outs, eff_excl, true):
		return {"ok": false, "reason": "pocket_full"}
	return {"ok": true, "station_kind": req_station}


func can_craft(recipe_id: String, pockets: IslePocketsScript, batch_qty: int = 1) -> Dictionary:
	return can_craft_on(recipe_id, pockets, "craft", batch_qty)


func craft_on(recipe_id: String, pockets: IslePocketsScript, station_kind: String = "craft", nook_miles: IsleNookMilesScript = null, batch_qty: int = 1, excluded := {}, cook_ctx: Dictionary = {}, home: Variant = null) -> Dictionary:
	var chk := can_craft_on(recipe_id, pockets, station_kind, batch_qty, excluded, cook_ctx, home)
	if not bool(chk.get("ok", false)):
		return chk
	var recipe := db.get_recipe(recipe_id)
	var req := _scaled_ingredients(recipe, batch_qty)
	var eff_excl: Dictionary = pockets.get_protected_slot_set(true)
	if excluded is Dictionary:
		for k_ex in (excluded as Dictionary).keys():
			eff_excl[int(k_ex)] = true
	var is_cook := (String(recipe.get("workbench_kind", "craft")) == "cooking")
	var out_id := String(recipe.get("output", ""))
	var total_out_qty := maxi(1, int(recipe.get("qty", 1))) * batch_qty
	var linked := home != null and not is_cook
	var gift_taint := {}
	if linked:
		var consumed := _consume_linked(req, pockets, eff_excl, home)
		if not consumed.ok:
			return consumed
		gift_taint = consumed.gift
	else:
		gift_taint = _collect_harbor_gift_taint(req, pockets, eff_excl)
	var cook_prov: Dictionary = {}
	var base_meta: Dictionary = {}
	var out_meta: Dictionary = {}
	if is_cook:
		cook_prov = _collect_cooking_provenance(req, pockets, eff_excl, cook_ctx)
		base_meta = cook_prov.duplicate(true)
	for gk in gift_taint.keys():
		base_meta[gk] = gift_taint[gk]
	if is_cook and IsleFoodEcologyScript.is_perishable(out_id, db):
		out_meta = IsleFoodEcologyScript.make_fresh_meta(out_id, total_out_qty, db, base_meta)
	else:
		out_meta = base_meta.duplicate(true)
	var outs := _build_outputs(recipe, batch_qty, out_meta)
	var c_res := {"ok": true} if linked else pockets.consume_items(req, eff_excl, true)
	if not bool(c_res.get("ok", false)):
		return c_res
	for o in outs:
		var od := o as Dictionary
		var od_qty := int(od["qty"])
		var add_meta: Dictionary = {}
		if is_cook and IsleFoodEcologyScript.is_perishable(String(od["id"]), db):
			add_meta = IsleFoodEcologyScript.make_fresh_meta(String(od["id"]), od_qty, db, base_meta)
		elif not base_meta.is_empty():
			add_meta = base_meta.duplicate(true)
		if linked:
			home.deliver_workbench_item(pockets, db, String(od.id), od_qty, add_meta)
			continue
		var a_res := pockets.add_item(String(od["id"]), od_qty, int(od.get("durability", -1)), "", add_meta)
		if not bool(a_res.get("ok", false)):
			return {"ok": false, "reason": "unexpected_add_failed"}
	crafted_count += batch_qty
	if is_cook:
		cooked_count += batch_qty
	crafted_by_recipe[recipe_id] = int(crafted_by_recipe.get(recipe_id, 0)) + batch_qty
	if nook_miles != null:
		nook_miles.record_stat("diy_crafted", batch_qty)
		if is_cook:
			nook_miles.record_stat("dishes_cooked", batch_qty)
		if db.get_item_category(out_id) == "tool":
			nook_miles.record_stat("tools_crafted", batch_qty)
			nook_miles.record_stat("tools_acquired", batch_qty)
	var res_out := {"ok": true, "recipe_id": recipe_id, "output": out_id, "qty": total_out_qty, "cooked": is_cook}
	if is_cook:
		if cook_prov.has("terroir"):
			res_out["terroir"] = String(cook_prov["terroir"])
		if bool(cook_prov.get("rare_cut", false)):
			res_out["rare_cut"] = true
		if bool(cook_prov.get("peak_season", false)):
			res_out["peak_season"] = true
	return res_out


func craft(recipe_id: String, pockets: IslePocketsScript, nook_miles: IsleNookMilesScript = null, batch_qty: int = 1) -> Dictionary:
	return craft_on(recipe_id, pockets, "craft", nook_miles, batch_qty)


func to_dict() -> Dictionary:
	return {
		"_v": 2,
		"learned_recipes": learned_recipes.duplicate(),
		"crafted_count": crafted_count,
		"crafted_by_recipe": crafted_by_recipe.duplicate(true),
		"cooking_unlocked": cooking_unlocked,
		"cooked_count": cooked_count,
	}


func from_dict(d: Dictionary) -> void:
	learned_recipes.clear()
	_import_errors.clear()
	for r in (d.get("learned_recipes", []) as Array):
		var rs := String(r)
		if not rs.is_empty() and not RETIRED_RECIPES.has(rs) and not learned_recipes.has(rs):
			learned_recipes.append(rs)
	var raw_cc: Variant = d.get("crafted_count", 0)
	if (raw_cc is float and (not is_finite(float(raw_cc)) or float(raw_cc) != floor(float(raw_cc)))) or (not (raw_cc is int) and not (raw_cc is float)) or int(raw_cc) < 0:
		_import_errors.append("invalid_crafted_count")
	crafted_count = maxi(0, int(raw_cc)) if (raw_cc is int or (raw_cc is float and is_finite(float(raw_cc)))) else 0
	var raw_cook: Variant = d.get("cooked_count", 0)
	if (raw_cook is float and (not is_finite(float(raw_cook)) or float(raw_cook) != floor(float(raw_cook)))) or (not (raw_cook is int) and not (raw_cook is float)) or int(raw_cook) < 0:
		_import_errors.append("invalid_cooked_count")
	cooked_count = maxi(0, int(raw_cook)) if (raw_cook is int or (raw_cook is float and is_finite(float(raw_cook)))) else 0
	cooking_unlocked = bool(d.get("cooking_unlocked", false))
	crafted_by_recipe = {}
	var cbr_v: Variant = d.get("crafted_by_recipe", {})
	if cbr_v is Dictionary:
		var cbr := cbr_v as Dictionary
		for k in cbr.keys():
			var rv: Variant = cbr[k]
			if rv is int and int(rv) >= 0:
				crafted_by_recipe[String(k)] = int(rv)
			elif rv is float and is_finite(float(rv)) and float(rv) == floor(float(rv)) and int(rv) >= 0:
				crafted_by_recipe[String(k)] = int(rv)
			else:
				_import_errors.append("invalid_crafted_by_recipe_%s" % String(k))
	else:
		_import_errors.append("invalid_crafted_by_recipe_type")
	ensure_starter_recipes()


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if crafted_count < 0:
		errs.append("negative_crafted_count")
	if cooked_count < 0:
		errs.append("negative_cooked_count")
	return errs
