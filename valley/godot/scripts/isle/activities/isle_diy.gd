extends RefCounted
class_name IsleDiy
## ACNH DIY Recipe Book & Atomic Workbench Crafting Engine.
## Enforces Astra's atomic can_replace_items simulation so full-pocket crafting works
## cleanly whenever ingredients free up space, and supports batch crafting (1..5).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const PROGRESSION_LOCKED_RECIPES: Array[String] = [
	"diy_golden_watering_can",
]

const RETIRED_RECIPES: Array[String] = [
	"diy_slingshot",
	"diy_golden_slingshot",
]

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


func learn_card_from_pocket(pockets: IslePocketsScript, slot_idx: int, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "no_pockets"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "diy_recipe_card":
		return {"ok": false, "reason": "not_recipe_card"}
	var meta := sd.get("meta", {}) as Dictionary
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


func _build_outputs(recipe: Dictionary, batch_qty: int) -> Array:
	var out_id := String(recipe.get("output", ""))
	var out_qty := maxi(1, int(recipe.get("qty", 1))) * batch_qty
	var lim := db.get_stack_limit(out_id) if db != null else 1
	var list: Array = []
	if lim <= 1:
		for _i in range(out_qty):
			list.append({"id": out_id, "qty": 1, "durability": -1})
	else:
		list.append({"id": out_id, "qty": out_qty, "durability": -1})
	return list


func can_craft_on(recipe_id: String, pockets: IslePocketsScript, station_kind: String = "craft", batch_qty: int = 1, excluded := {}) -> Dictionary:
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
	if not pockets.has_items(req):
		return {"ok": false, "reason": "insufficient_materials"}
	var outs := _build_outputs(recipe, batch_qty)
	if not pockets.can_replace_items(req, outs, excluded):
		return {"ok": false, "reason": "pocket_full"}
	return {"ok": true, "station_kind": req_station}


func can_craft(recipe_id: String, pockets: IslePocketsScript, batch_qty: int = 1) -> Dictionary:
	return can_craft_on(recipe_id, pockets, "craft", batch_qty)


func craft_on(recipe_id: String, pockets: IslePocketsScript, station_kind: String = "craft", nook_miles: IsleNookMilesScript = null, batch_qty: int = 1, excluded := {}) -> Dictionary:
	var chk := can_craft_on(recipe_id, pockets, station_kind, batch_qty, excluded)
	if not bool(chk.get("ok", false)):
		return chk
	var recipe := db.get_recipe(recipe_id)
	var req := _scaled_ingredients(recipe, batch_qty)
	var outs := _build_outputs(recipe, batch_qty)
	var c_res := pockets.consume_items(req, excluded)
	if not bool(c_res.get("ok", false)):
		return c_res
	for o in outs:
		var od := o as Dictionary
		var a_res := pockets.add_item(String(od["id"]), int(od["qty"]), int(od.get("durability", -1)))
		if not bool(a_res.get("ok", false)):
			return {"ok": false, "reason": "unexpected_add_failed"}
	var is_cook := (String(recipe.get("workbench_kind", "craft")) == "cooking")
	crafted_count += batch_qty
	if is_cook:
		cooked_count += batch_qty
	crafted_by_recipe[recipe_id] = int(crafted_by_recipe.get(recipe_id, 0)) + batch_qty
	var out_id := String(recipe.get("output", ""))
	if nook_miles != null:
		nook_miles.record_stat("diy_crafted", batch_qty)
		if is_cook:
			nook_miles.record_stat("dishes_cooked", batch_qty)
		if db.get_item_category(out_id) == "tool":
			nook_miles.record_stat("tools_crafted", batch_qty)
			nook_miles.record_stat("tools_acquired", batch_qty)
	return {"ok": true, "recipe_id": recipe_id, "output": out_id, "qty": maxi(1, int(recipe.get("qty", 1))) * batch_qty, "cooked": is_cook}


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
	if (raw_cc is float and raw_cc != floor(raw_cc)) or int(raw_cc) < 0:
		_import_errors.append("invalid_crafted_count")
	crafted_count = maxi(0, int(raw_cc))
	var raw_cook: Variant = d.get("cooked_count", 0)
	if (raw_cook is float and raw_cook != floor(raw_cook)) or int(raw_cook) < 0:
		_import_errors.append("invalid_cooked_count")
	cooked_count = maxi(0, int(raw_cook))
	cooking_unlocked = bool(d.get("cooking_unlocked", false))
	crafted_by_recipe = {}
	var cbr := d.get("crafted_by_recipe", {}) as Dictionary
	for k in cbr.keys():
		crafted_by_recipe[String(k)] = maxi(0, int(cbr[k]))
	ensure_starter_recipes()


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if crafted_count < 0:
		errs.append("negative_crafted_count")
	if cooked_count < 0:
		errs.append("negative_cooked_count")
	return errs
