extends RefCounted
## Mai Valley · 烹饪与泡茶活动服务（preload 安全，不依赖全局 class_name）
## 核心契约（G5 账本闭环）：
##   - start_cooking 从真实 item_ledger 校验并持有食材，通过 update_item_state 预留（不提前扣除）
##   - cancel_cooking 完整释放所有原料预留，绝不丢失食材
##   - finish_cooking / advance_cooking 完成前先验产出摆放/入包空位，再 consume_item 扣除预留原料并 create_item 生成成品菜肴
##   - 严格拦截受保护鱼（protected == true）、观赏鱼、他人未授权私人物品与已被占用的预留原料
##   - 绝不在完成前向手帐写入成菜记录；所有物品变更严禁直写 item_ledger.items

const DEFAULT_RECIPES_PATH: String = "res://assets/gameplay/recipes.json"
const AMBIENT_TEMP_C: float = 22.0
const COOLING_RATE_PER_SEC: float = 0.0022

var recipes_by_id: Dictionary = {}
var recipe_order: Array[String] = []
var active_dishes: Dictionary = {} # dish_id -> semi-finished dict
var station_reservations: Dictionary = {} # station_uid -> dish_id
var completed_dishes: Dictionary = {} # item_id -> finished item dict
var recent_dishes: Array[Dictionary] = []
var saved_recipes: Dictionary = {} # recipe_id -> {name_zh, creator_id, recipe_id, saved_at_unix}
var _dish_seq: int = 0
var _loaded: bool = false


func _init(auto_load: bool = true) -> void:
	if auto_load:
		load_recipes(DEFAULT_RECIPES_PATH)


func clear() -> void:
	active_dishes.clear()
	station_reservations.clear()
	completed_dishes.clear()
	recent_dishes.clear()
	saved_recipes.clear()
	_dish_seq = 0


func load_recipes(path: String = DEFAULT_RECIPES_PATH) -> Dictionary:
	recipes_by_id.clear()
	recipe_order.clear()
	_loaded = false
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "recipes_file_missing"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {"ok": false, "reason": "recipes_json_invalid"}
	var root_d: Dictionary = parsed
	var raw_arr: Variant = root_d.get("recipes", [])
	if raw_arr is Array:
		for rv in (raw_arr as Array):
			if rv is Dictionary:
				var rd: Dictionary = (rv as Dictionary).duplicate(true)
				var rid: String = String(rd.get("id", "")).strip_edges()
				if not rid.is_empty():
					recipes_by_id[rid] = rd
					recipe_order.append(rid)
	_loaded = not recipes_by_id.is_empty()
	return {"ok": _loaded, "count": recipe_order.size()}


func ensure_loaded() -> void:
	if not _loaded:
		load_recipes(DEFAULT_RECIPES_PATH)


func get_recipe(recipe_id: String) -> Dictionary:
	ensure_loaded()
	if recipes_by_id.has(recipe_id):
		return (recipes_by_id[recipe_id] as Dictionary).duplicate(true)
	return {}


func list_recipes() -> Array[Dictionary]:
	ensure_loaded()
	var out: Array[Dictionary] = []
	for rid in recipe_order:
		out.append((recipes_by_id[rid] as Dictionary).duplicate(true))
	return out


static func _is_item_authorized_for_cooking(item: Dictionary, actor_id: String) -> bool:
	var scope: String = String(item.get("owner_scope", "private")).strip_edges().to_lower()
	if scope in ["household", "public"]:
		return true
	var owner_id: String = String(item.get("owner_id", "")).strip_edges().to_lower()
	if owner_id.is_empty():
		return false
	return owner_id == actor_id.strip_edges().to_lower()


static func _matches_ingredient_rule(item: Dictionary, rule: Dictionary) -> Dictionary:
	var st: Dictionary = item.get("state", {}) if item.get("state", null) is Dictionary else {}
	var it_kind: String = String(item.get("kind", "")).strip_edges().to_lower()
	var it_cat: String = String(item.get("category", st.get("category", ""))).strip_edges().to_lower()
	var it_ing_cat: String = String(st.get("ingredient_category", "")).strip_edges().to_lower()
	var it_def: String = String(item.get("definition_id", "")).strip_edges().to_lower()
	var it_species: String = String(st.get("species_id", it_ing_cat)).strip_edges().to_lower()
	var is_pantry_staple: bool = (it_cat == "pantry" or it_ing_cat in ["flour", "tea", "bread"])

	if rule.has("kind"):
		var want_k: String = String(rule["kind"]).to_lower()
		if it_kind != want_k:
			return {"ok": false, "reason": "kind_mismatch"}
		if want_k == "ingredient" and not rule.has("category") and not rule.has("def_id") and is_pantry_staple:
			return {"ok": false, "reason": "pantry_not_fresh_produce"}
	if rule.has("category"):
		var want_c: String = String(rule["category"]).to_lower()
		if it_cat != want_c and it_kind != want_c and not (want_c == "pantry" and is_pantry_staple):
			return {"ok": false, "reason": "category_mismatch"}
	if rule.has("def_id"):
		var want_def: String = String(rule["def_id"]).to_lower()
		if it_def != want_def and it_def != ("pantry_" + want_def) and not it_def.begins_with(want_def + "_") and it_species != want_def and it_ing_cat != want_def:
			return {"ok": false, "reason": "def_mismatch"}
	if rule.has("species_id") and it_species != String(rule["species_id"]).to_lower():
		return {"ok": false, "reason": "species_mismatch"}

	if not String(st.get("reserved_by_dish", "")).strip_edges().is_empty():
		return {"ok": false, "reason": "ingredient_reserved"}
	var loc: Dictionary = item.get("location", {}) if item.get("location", null) is Dictionary else {}
	if String(loc.get("kind", "")) == "listed":
		return {"ok": false, "reason": "item_listed"}
	var loan_d: Dictionary = item.get("loan", {}) if item.get("loan", null) is Dictionary else {}
	if not loan_d.is_empty() and not String(loan_d.get("borrower_id", "")).strip_edges().is_empty():
		return {"ok": false, "reason": "item_loaned"}

	if it_kind == "fish":
		if bool(st.get("protected", false)):
			return {"ok": false, "reason": "protected_fish"}
		if bool(rule.get("edible_only", true)) and not bool(st.get("edible", true)):
			return {"ok": false, "reason": "inedible_fish"}
	return {"ok": true, "reason": ""}


func validate_ingredients(recipe_id: String, actor_id: String, candidate_items: Array[Dictionary], item_ledger = null) -> Dictionary:
	ensure_loaded()
	if not recipes_by_id.has(recipe_id):
		return {"ok": false, "reason": "unknown_recipe", "selected_items": []}
	var rec: Dictionary = recipes_by_id[recipe_id]
	var rules: Array = rec.get("ingredients", []) if rec.get("ingredients", null) is Array else []
	var actor_l: String = actor_id.strip_edges().to_lower()

	var used_indices: Dictionary = {}
	var selected: Array[Dictionary] = []
	var rejected_protected: bool = false
	var rejected_unauthorized: bool = false
	var rejected_inedible: bool = false
	var rejected_reserved: bool = false
	var rejected_not_possessed: bool = false

	for rule_v in rules:
		if not (rule_v is Dictionary):
			continue
		var rule: Dictionary = rule_v
		var need_cnt: int = maxi(1, int(rule.get("count", 1)))
		var found_cnt: int = 0
		for idx in range(candidate_items.size()):
			if found_cnt >= need_cnt:
				break
			if used_indices.has(idx):
				continue
			var it: Dictionary = candidate_items[idx]
			var m_res: Dictionary = _matches_ingredient_rule(it, rule)
			if not bool(m_res.get("ok", false)):
				var mr: String = String(m_res.get("reason", ""))
				if mr == "protected_fish":
					rejected_protected = true
				elif mr == "inedible_fish":
					rejected_inedible = true
				elif mr == "ingredient_reserved":
					rejected_reserved = true
				continue
			if item_ledger != null:
				var iid_chk: String = String(it.get("item_id", "")).strip_edges()
				var root_h: String = String(item_ledger.get_root_holder_id(iid_chk)).strip_edges().to_lower()
				if not root_h.is_empty() and root_h != actor_l:
					rejected_not_possessed = true
					continue
			if not _is_item_authorized_for_cooking(it, actor_id):
				rejected_unauthorized = true
				continue
			used_indices[idx] = true
			selected.append(it.duplicate(true))
			found_cnt += 1

		if found_cnt < need_cnt:
			var fail_reason: String = "missing_ingredients"
			if rejected_protected:
				fail_reason = "protected_fish"
			elif rejected_reserved:
				fail_reason = "ingredient_reserved"
			elif rejected_not_possessed:
				fail_reason = "not_possessed"
			elif rejected_unauthorized:
				fail_reason = "owner_permission_required"
			elif rejected_inedible:
				fail_reason = "inedible_fish"
			return {"ok": false, "reason": fail_reason, "selected_items": []}

	return {"ok": true, "reason": "", "selected_items": selected}


func is_station_occupied(station_uid: String) -> bool:
	var suid: String = station_uid.strip_edges()
	if suid.is_empty() or not station_reservations.has(suid):
		return false
	var did: String = String(station_reservations[suid])
	return active_dishes.has(did) and String((active_dishes[did] as Dictionary).get("status", "")) in ["cooking", "paused"]


func get_semi_finished_dish(dish_id: String) -> Dictionary:
	if active_dishes.has(dish_id):
		return (active_dishes[dish_id] as Dictionary).duplicate(true)
	return {}


func _resolve_candidate_ingredients(params: Dictionary, actor_id: String, item_ledger) -> Dictionary:
	var out: Array[Dictionary] = []
	var seen_ids: Dictionary = {}

	if item_ledger != null:
		var has_explicit: bool = false
		if params.has("ingredient_ids") and params["ingredient_ids"] is Array:
			has_explicit = true
			for raw_id in (params["ingredient_ids"] as Array):
				var iid: String = String(raw_id).strip_edges()
				if iid.is_empty() or seen_ids.has(iid):
					continue
				var real_it: Dictionary = item_ledger.get_item(iid)
				if real_it.is_empty():
					return {"ok": false, "reason": "item_not_found", "items": []}
				seen_ids[iid] = true
				out.append(real_it)
		elif params.has("ingredients") and params["ingredients"] is Array:
			has_explicit = true
			for cv in (params["ingredients"] as Array):
				if not (cv is Dictionary):
					continue
				var iid2: String = String((cv as Dictionary).get("item_id", "")).strip_edges()
				if iid2.is_empty():
					return {"ok": false, "reason": "item_not_found", "items": []}
				if seen_ids.has(iid2):
					continue
				var real_it2: Dictionary = item_ledger.get_item(iid2)
				if real_it2.is_empty():
					return {"ok": false, "reason": "item_not_found", "items": []}
				seen_ids[iid2] = true
				out.append(real_it2)

		if not has_explicit:
			var held_it: Dictionary = item_ledger.get_held_item_for(actor_id)
			if not held_it.is_empty():
				var hid: String = String(held_it.get("item_id", ""))
				seen_ids[hid] = true
				out.append(held_it)
			for bp_it in item_ledger.get_backpack_items_for(actor_id):
				var bid: String = String(bp_it.get("item_id", ""))
				if not seen_ids.has(bid):
					seen_ids[bid] = true
					out.append(bp_it)
		return {"ok": true, "reason": "", "items": out}

	# 无账本独立模拟回退
	var raw_cands: Variant = params.get("ingredients", [])
	if raw_cands is Array:
		for cv2 in (raw_cands as Array):
			if cv2 is Dictionary:
				out.append((cv2 as Dictionary).duplicate(true))
	return {"ok": true, "reason": "", "items": out}


func _release_ingredient_reservations(ingredient_ids: Array, dish_id: String, actor_id: String, item_ledger) -> void:
	if item_ledger == null:
		return
	for raw_id in ingredient_ids:
		var iid: String = String(raw_id).strip_edges()
		if iid.is_empty():
			continue
		var cur_it: Dictionary = item_ledger.get_item(iid)
		if cur_it.is_empty():
			continue
		var st: Dictionary = cur_it.get("state", {}) if cur_it.get("state", null) is Dictionary else {}
		if String(st.get("reserved_by_dish", "")) != dish_id:
			continue
		var rel_res: Dictionary = item_ledger.update_item_state(iid, {
			"reserved_by_dish": "",
			"reserved_by_actor": "",
		}, actor_id)
		if not bool(rel_res.get("ok", false)):
			item_ledger.update_item_state(iid, {
				"reserved_by_dish": "",
				"reserved_by_actor": "",
			}, "")


func start_cooking(params: Dictionary, item_ledger = null) -> Dictionary:
	ensure_loaded()
	var actor_id: String = String(params.get("actor_id", "")).strip_edges()
	var recipe_id: String = String(params.get("recipe_id", "")).strip_edges()
	var station_uid: String = String(params.get("station_uid", "stove_01")).strip_edges()
	var scene_path: String = String(params.get("scene_path", "res://starter_world/02_starter_cottage.json")).strip_edges()

	if actor_id.is_empty():
		return {"ok": false, "reason": "missing_actor_id"}
	if not recipes_by_id.has(recipe_id):
		return {"ok": false, "reason": "unknown_recipe"}
	if is_station_occupied(station_uid):
		return {"ok": false, "reason": "station_occupied", "occupying_dish_id": String(station_reservations[station_uid])}

	var resolved: Dictionary = _resolve_candidate_ingredients(params, actor_id, item_ledger)
	if not bool(resolved.get("ok", false)):
		return {"ok": false, "reason": String(resolved.get("reason", "item_not_found"))}
	var cand_items: Array[Dictionary] = resolved["items"]

	var val_res: Dictionary = validate_ingredients(recipe_id, actor_id, cand_items, item_ledger)
	if not bool(val_res.get("ok", false)):
		return val_res

	var selected: Array[Dictionary] = val_res["selected_items"]
	var rec: Dictionary = recipes_by_id[recipe_id]
	var next_seq: int = _dish_seq + 1
	var dish_id: String = String(params.get("dish_id", "dish_wip_%s_%03d" % [recipe_id, next_seq]))
	var cook_s: float = maxf(0.5, float(params.get("cook_time_s", rec.get("cook_time_s", 10.0))))

	var used_ids: Array[String] = []
	var used_titles: Array[String] = []
	var reserved_so_far: Array[String] = []

	# G5-3: 仅预留食材，不在开火阶段 consume_item；任一预留失败即整步回滚！
	for it in selected:
		var iid: String = String(it.get("item_id", "")).strip_edges()
		if item_ledger != null:
			if iid.is_empty():
				_release_ingredient_reservations(reserved_so_far, dish_id, actor_id, item_ledger)
				return {"ok": false, "reason": "invalid_item_id"}
			var r_res: Dictionary = item_ledger.update_item_state(iid, {
				"reserved_by_dish": dish_id,
				"reserved_by_actor": actor_id,
			}, actor_id)
			if not bool(r_res.get("ok", false)):
				_release_ingredient_reservations(reserved_so_far, dish_id, actor_id, item_ledger)
				return {"ok": false, "reason": String(r_res.get("reason", "reserve_ingredient_failed"))}
			reserved_so_far.append(iid)
		if not iid.is_empty():
			used_ids.append(iid)
		used_titles.append(String(it.get("title", iid)))

	_dish_seq = next_seq
	var out_loc: Dictionary = {}
	if params.get("output_location", null) is Dictionary:
		out_loc = (params["output_location"] as Dictionary).duplicate(true)

	var dish_d: Dictionary = {
		"dish_id": dish_id,
		"recipe_id": recipe_id,
		"recipe_name": String(rec.get("name_zh", recipe_id)),
		"creator_id": actor_id,
		"owner_id": actor_id,
		"active_chef_id": actor_id,
		"co_creators": [],
		"station_uid": station_uid,
		"scene_path": scene_path,
		"cooking_progress": 0.0,
		"total_cook_s": cook_s,
		"status": "cooking",
		"is_drink": bool(rec.get("is_drink", false)),
		"ingredient_ids": used_ids,
		"ingredient_titles": used_titles,
		"ingredients_reserved": item_ledger != null,
		"output_location": out_loc,
		"day_serial": int(params.get("day_serial", 1)),
		"solar_hour": float(params.get("solar_hour", 12.0)),
	}
	active_dishes[dish_id] = dish_d
	station_reservations[station_uid] = dish_id
	return {"ok": true, "dish_id": dish_id, "dish": dish_d.duplicate(true)}


func interrupt_cooking(dish_id: String, reason: String = "interrupted") -> Dictionary:
	if not active_dishes.has(dish_id):
		return {"ok": false, "reason": "dish_not_found"}
	var d: Dictionary = active_dishes[dish_id]
	if String(d.get("status", "")) == "completed":
		return {"ok": false, "reason": "already_completed"}
	d["status"] = "paused"
	d["active_chef_id"] = ""
	d["pause_reason"] = reason
	return {"ok": true, "dish_id": dish_id, "cooking_progress": float(d["cooking_progress"]), "dish": d.duplicate(true)}


func resume_cooking(
	dish_id: String,
	actor_id: String,
	owner_consent: bool = false,
	owner_online: bool = true
) -> Dictionary:
	if not active_dishes.has(dish_id):
		return {"ok": false, "reason": "dish_not_found"}
	var d: Dictionary = active_dishes[dish_id]
	if String(d.get("status", "")) == "completed":
		return {"ok": false, "reason": "already_completed"}

	var clean_actor: String = actor_id.strip_edges()
	var owner_id: String = String(d.get("owner_id", d.get("creator_id", ""))).strip_edges()
	var is_owner: bool = clean_actor.to_lower() == owner_id.to_lower()
	if not is_owner:
		if not owner_online:
			return {"ok": false, "reason": "owner_offline"}
		if not owner_consent:
			return {"ok": false, "reason": "owner_consent_required"}
		var co: Array = d.get("co_creators", []) if d.get("co_creators", null) is Array else []
		if not co.has(clean_actor):
			co.append(clean_actor)
		d["co_creators"] = co

	d["status"] = "cooking"
	d["active_chef_id"] = clean_actor
	d.erase("pause_reason")
	return {"ok": true, "dish_id": dish_id, "cooking_progress": float(d["cooking_progress"]), "dish": d.duplicate(true)}


func cancel_cooking(dish_id: String, item_ledger = null) -> Dictionary:
	if not active_dishes.has(dish_id):
		return {"ok": false, "reason": "dish_not_found"}
	var d: Dictionary = active_dishes[dish_id]
	if String(d.get("status", "")) == "completed":
		return {"ok": false, "reason": "already_completed"}
	# G5-3: 取消烹饪完整释放所有预留食材，绝不丢原料、绝不写手帐！
	var ing_ids: Array = d.get("ingredient_ids", []) if d.get("ingredient_ids", null) is Array else []
	_release_ingredient_reservations(ing_ids, dish_id, String(d.get("owner_id", "")), item_ledger)
	var suid: String = String(d.get("station_uid", ""))
	if station_reservations.get(suid, "") == dish_id:
		station_reservations.erase(suid)
	active_dishes.erase(dish_id)
	return {"ok": true, "dish_id": dish_id, "cancelled": true, "released_ingredient_ids": ing_ids.duplicate()}


static func describe_temp_label(temp_c: float) -> String:
	if temp_c >= 65.0:
		return "滚烫"
	if temp_c >= 48.0:
		return "温热"
	if temp_c >= 32.0:
		return "微温"
	return "放凉"


func finish_cooking(
	dish_id: String,
	item_ledger = null,
	journal_ledger = null,
	timestamp_unix: int = 0,
	output_location: Dictionary = {}
) -> Dictionary:
	if not active_dishes.has(dish_id):
		return {"ok": false, "reason": "dish_not_found"}
	var d: Dictionary = active_dishes[dish_id]
	if String(d.get("status", "")) == "completed":
		return {"ok": false, "reason": "already_completed"}
	if float(d.get("cooking_progress", 0.0)) < 0.9999:
		return {"ok": false, "reason": "cooking_not_ready", "cooking_progress": float(d.get("cooking_progress", 0.0))}

	var rid: String = String(d["recipe_id"])
	var rec: Dictionary = recipes_by_id.get(rid, {})
	var is_drink: bool = bool(rec.get("is_drink", false))
	var servings: int = maxi(1, int(rec.get("servings", 1)))
	var init_temp: float = float(rec.get("initial_temp_c", 76.0 if is_drink else 58.0))
	var ts: int = timestamp_unix if timestamp_unix > 0 else int(Time.get_unix_time_from_system())
	var creator_id: String = String(d["creator_id"])
	var owner_id: String = String(d["owner_id"])
	var sc_path: String = String(d["scene_path"])
	var kind_s: String = "tea" if is_drink else "food"
	var ing_ids: Array = d.get("ingredient_ids", []) if d.get("ingredient_ids", null) is Array else []

	var chosen_loc: Dictionary = output_location.duplicate(true)
	if chosen_loc.is_empty() and d.get("output_location", null) is Dictionary:
		chosen_loc = (d["output_location"] as Dictionary).duplicate(true)

	# G5-2 & G5-3: 先验产出摆放/入包空位，再验预留原料完整性，最后再扣原料并 create_item！
	if item_ledger != null:
		if chosen_loc.is_empty():
			var free_s: int = int(item_ledger.find_free_backpack_slot(owner_id))
			if free_s < 0:
				return {
					"ok": false,
					"completed": false,
					"reason": "backpack_full",
					"cooking_progress": float(d["cooking_progress"]),
					"dish": d.duplicate(true),
				}
			chosen_loc = {
				"kind": "backpack",
				"holder_id": owner_id,
				"slot_idx": free_s,
			}

		# 确认所有预留原料均仍在账本中且归属当前半成品
		if bool(d.get("ingredients_reserved", false)):
			for raw_id in ing_ids:
				var iid: String = String(raw_id).strip_edges()
				var cur_it: Dictionary = item_ledger.get_item(iid)
				if cur_it.is_empty():
					return {"ok": false, "completed": false, "reason": "reserved_ingredient_missing", "item_id": iid}
				var st_i: Dictionary = cur_it.get("state", {}) if cur_it.get("state", null) is Dictionary else {}
				if String(st_i.get("reserved_by_dish", "")) != dish_id:
					return {"ok": false, "completed": false, "reason": "ingredient_reservation_lost", "item_id": iid}

	var finished_spec: Dictionary = {
		"kind": kind_s,
		"definition_id": "dish_" + rid,
		"title": String(rec.get("name_zh", rid)),
		"block_id": String(rec.get("block_id", "prop_teapot_cups" if is_drink else "prop_bread_basket")),
		"variant": "default",
		"handheld_prop": String(rec.get("handheld_prop", "tea_cup" if is_drink else "croissant")),
		"owner_scope": "household" if servings > 1 else "private",
		"owner_id": owner_id,
		"creator_id": creator_id,
		"reorderable": false,
		"origin": {
			"kind": "cooking",
			"actor_id": creator_id,
			"recipe_id": rid,
			"scene_path": sc_path,
			"day_serial": int(d.get("day_serial", 1)),
			"timestamp_unix": ts,
		},
		"state": {
			"recipe_id": rid,
			"servings_total": servings,
			"servings_left": servings,
			"brewed_at_unix": ts,
			"temp_c": snappedf(init_temp, 0.1),
			"temp_label": describe_temp_label(init_temp),
			"flavor_zh": String(rec.get("flavor_zh", "")),
			"warmth_boost": float(rec.get("warmth_boost", 0.2)),
			"fullness_boost": float(rec.get("fullness_boost", 0.3)),
			"is_drink": is_drink,
			"sell_price": int(rec.get("sell_price", 30)),
			"co_creators": (d.get("co_creators", []) as Array).duplicate(true),
			"finished": true,
		},
	}

	var item_id: String = ""
	var finished_item: Dictionary = finished_spec
	if item_ledger != null:
		# 先扣除预留原料（记录备份以便 create_item 失败时整步回滚）
		var consumed_backups: Array[Dictionary] = []
		if bool(d.get("ingredients_reserved", false)):
			for raw_id2 in ing_ids:
				var iid2: String = String(raw_id2).strip_edges()
				var cons_res: Dictionary = item_ledger.consume_item(iid2, owner_id)
				if not bool(cons_res.get("ok", false)):
					for bk in consumed_backups:
						item_ledger.create_item(bk)
					return {"ok": false, "completed": false, "reason": String(cons_res.get("reason", "consume_ingredient_failed"))}
				consumed_backups.append((cons_res["item"] as Dictionary).duplicate(true))

		finished_spec["location"] = chosen_loc
		var cr_res: Dictionary = item_ledger.create_item(finished_spec)
		if not bool(cr_res.get("ok", false)):
			for bk2 in consumed_backups:
				item_ledger.create_item(bk2)
			return {"ok": false, "completed": false, "reason": String(cr_res.get("reason", "create_dish_failed"))}
		item_id = String(cr_res["item_id"])
		finished_item = (cr_res["item"] as Dictionary).duplicate(true)
	else:
		item_id = "item_%s_%s_%d" % [kind_s, rid, _dish_seq]
		finished_item["item_id"] = item_id
	finished_item["co_creators"] = (d.get("co_creators", []) as Array).duplicate(true)

	completed_dishes[item_id] = finished_item.duplicate(true)
	recent_dishes.append({
		"item_id": item_id,
		"recipe_id": rid,
		"recipe_name": String(rec.get("name_zh", rid)),
		"creator_id": creator_id,
		"timestamp_unix": ts,
	})
	while recent_dishes.size() > 24:
		recent_dishes.pop_front()

	d["status"] = "completed"
	d["finished_item_id"] = item_id
	d["ingredients_reserved"] = false
	var suid: String = String(d.get("station_uid", ""))
	if station_reservations.get(suid, "") == dish_id:
		station_reservations.erase(suid)

	var journal_entry: Dictionary = {}
	if journal_ledger != null:
		var participants_arr: Array[String] = [creator_id]
		for cc in (d.get("co_creators", []) as Array):
			var ccs: String = String(cc)
			if not ccs.is_empty() and not participants_arr.has(ccs):
				participants_arr.append(ccs)
		var verb_zh: String = "泡好了" if is_drink else "做好了"
		journal_entry = journal_ledger.record_fact({
			"kind": "cooking",
			"icon": "tea" if is_drink else "food",
			"char_id": creator_id,
			"participants": participants_arr,
			"item_id": item_id,
			"item_title": String(rec.get("name_zh", rid)),
			"target_uid": suid,
			"scene_path": sc_path,
			"solar_hour": float(d.get("solar_hour", 12.0)),
			"timestamp_unix": ts,
			"source": "live",
			"outcome": "completed",
			"summary": "%s%s（%d人份）" % [verb_zh, String(rec.get("name_zh", rid)), servings],
			"detail": {
				"recipe_id": rid,
				"servings": servings,
				"is_drink": is_drink,
			},
		})

	return {
		"ok": true,
		"completed": true,
		"cooking_progress": 1.0,
		"dish": d.duplicate(true),
		"item": finished_item,
		"journal_entry": journal_entry,
	}


func advance_cooking(
	dish_id: String,
	dt: float,
	item_ledger = null,
	journal_ledger = null,
	timestamp_unix: int = 0,
	output_location: Dictionary = {}
) -> Dictionary:
	if not active_dishes.has(dish_id):
		return {"ok": false, "reason": "dish_not_found"}
	var d: Dictionary = active_dishes[dish_id]
	if String(d.get("status", "")) != "cooking":
		return {"ok": false, "reason": "dish_not_cooking", "status": String(d.get("status", ""))}
	if dt < 0.0:
		return {"ok": false, "reason": "invalid_dt"}

	var total_s: float = maxf(0.1, float(d.get("total_cook_s", 10.0)))
	var next_p: float = clampf(float(d.get("cooking_progress", 0.0)) + dt / total_s, 0.0, 1.0)
	d["cooking_progress"] = snappedf(next_p, 0.0001)

	if next_p < 0.9999:
		return {
			"ok": true,
			"completed": false,
			"cooking_progress": float(d["cooking_progress"]),
			"dish": d.duplicate(true),
		}

	return finish_cooking(dish_id, item_ledger, journal_ledger, timestamp_unix, output_location)


func take_serving(dish_item: Dictionary, eater_id: String, item_ledger = null) -> Dictionary:
	var iid: String = String(dish_item.get("item_id", "")).strip_edges()
	var source_item: Dictionary = dish_item
	if item_ledger != null:
		if iid.is_empty():
			return {"ok": false, "reason": "missing_item_id"}
		var ledger_it: Dictionary = item_ledger.get_item(iid)
		if ledger_it.is_empty():
			return {"ok": false, "reason": "item_not_found"}
		source_item = ledger_it
	if source_item.is_empty():
		return {"ok": false, "reason": "missing_dish_item"}

	var st: Dictionary = (source_item.get("state", {}) as Dictionary).duplicate(true) if source_item.get("state", null) is Dictionary else {}
	var left: int = int(st.get("servings_left", 0))
	if left <= 0:
		return {"ok": false, "reason": "no_servings_left"}

	left -= 1
	var eaten_by: Array = (st.get("eaten_by", []) as Array).duplicate() if st.get("eaten_by", null) is Array else []
	eaten_by.append(eater_id.strip_edges())

	var updated_item: Dictionary = source_item.duplicate(true)
	if item_ledger != null:
		var actor_for_update: String = eater_id.strip_edges()
		var root_h: String = String(item_ledger.get_root_holder_id(iid)).strip_edges().to_lower()
		var scope_s: String = String(source_item.get("owner_scope", "private")).strip_edges().to_lower()
		# 家庭/公共共享料理允许同住者在餐桌或主人分食时扣减份数
		if scope_s in ["household", "public"] and not root_h.is_empty() and root_h != actor_for_update.to_lower():
			actor_for_update = ""
		var up_res: Dictionary = item_ledger.update_item_state(iid, {
			"servings_left": left,
			"eaten_by": eaten_by,
		}, actor_for_update)
		if not bool(up_res.get("ok", false)):
			return {"ok": false, "reason": String(up_res.get("reason", "update_serving_failed"))}
		updated_item = (up_res["item"] as Dictionary).duplicate(true)
	else:
		st["servings_left"] = left
		st["eaten_by"] = eaten_by
		updated_item["state"] = st

	# 同步写回调用方传入字典的 state，保持向后兼容
	dish_item["state"] = (updated_item.get("state", {}) as Dictionary).duplicate(true)
	if not iid.is_empty() and completed_dishes.has(iid):
		completed_dishes[iid] = updated_item.duplicate(true)

	var final_st: Dictionary = updated_item.get("state", {})
	var temp_c: float = float(final_st.get("temp_c", 50.0))
	var warmth_base: float = float(final_st.get("warmth_boost", 0.2))
	var temp_factor: float = clampf((temp_c - AMBIENT_TEMP_C) / 50.0, 0.25, 1.15)
	return {
		"ok": true,
		"eater_id": eater_id.strip_edges(),
		"servings_left": left,
		"warmth_boost": snappedf(warmth_base * temp_factor, 0.01),
		"fullness_boost": float(final_st.get("fullness_boost", 0.3)),
		"flavor_zh": String(final_st.get("flavor_zh", "")),
		"temp_c": temp_c,
		"item": updated_item,
	}


func cool_drink(item: Dictionary, elapsed_sec: float, ambient_temp_c: float = AMBIENT_TEMP_C, item_ledger = null) -> Dictionary:
	var iid: String = String(item.get("item_id", "")).strip_edges()
	var source_item: Dictionary = item
	if item_ledger != null and not iid.is_empty():
		var ledger_it: Dictionary = item_ledger.get_item(iid)
		if ledger_it.is_empty():
			return {"ok": false, "reason": "item_not_found"}
		source_item = ledger_it
	if source_item.is_empty():
		return {"ok": false, "reason": "missing_item"}

	var st: Dictionary = (source_item.get("state", {}) as Dictionary).duplicate(true) if source_item.get("state", null) is Dictionary else {}
	var cur_t: float = float(st.get("temp_c", 76.0))
	var dt_s: float = maxf(0.0, elapsed_sec)
	var next_t: float = ambient_temp_c + (cur_t - ambient_temp_c) * exp(-COOLING_RATE_PER_SEC * dt_s)
	next_t = maxf(ambient_temp_c, snappedf(next_t, 0.1))
	var next_label: String = describe_temp_label(next_t)

	var updated_item: Dictionary = source_item.duplicate(true)
	if item_ledger != null and not iid.is_empty():
		var up_res: Dictionary = item_ledger.update_item_state(iid, {
			"temp_c": next_t,
			"temp_label": next_label,
		}, "")
		if not bool(up_res.get("ok", false)):
			return {"ok": false, "reason": String(up_res.get("reason", "update_temp_failed"))}
		updated_item = (up_res["item"] as Dictionary).duplicate(true)
	else:
		st["temp_c"] = next_t
		st["temp_label"] = next_label
		updated_item["state"] = st

	item["state"] = (updated_item.get("state", {}) as Dictionary).duplicate(true)
	if not iid.is_empty() and completed_dishes.has(iid):
		completed_dishes[iid] = updated_item.duplicate(true)

	return {
		"ok": true,
		"temp_c": next_t,
		"temp_label": next_label,
		"needs_reheat": next_t < 42.0,
		"item": updated_item,
	}


func reheat_drink(item: Dictionary, target_temp_c: float = 76.0, now_unix: int = 0, item_ledger = null) -> Dictionary:
	var iid: String = String(item.get("item_id", "")).strip_edges()
	var source_item: Dictionary = item
	if item_ledger != null and not iid.is_empty():
		var ledger_it: Dictionary = item_ledger.get_item(iid)
		if ledger_it.is_empty():
			return {"ok": false, "reason": "item_not_found"}
		source_item = ledger_it
	if source_item.is_empty():
		return {"ok": false, "reason": "missing_item"}

	var st: Dictionary = (source_item.get("state", {}) as Dictionary).duplicate(true) if source_item.get("state", null) is Dictionary else {}
	var ts: int = now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())
	var next_t: float = snappedf(clampf(target_temp_c, 45.0, 90.0), 0.1)
	var next_label: String = describe_temp_label(next_t)

	var updated_item: Dictionary = source_item.duplicate(true)
	if item_ledger != null and not iid.is_empty():
		var up_res: Dictionary = item_ledger.update_item_state(iid, {
			"temp_c": next_t,
			"temp_label": next_label,
			"reheated_at_unix": ts,
		}, "")
		if not bool(up_res.get("ok", false)):
			return {"ok": false, "reason": String(up_res.get("reason", "reheat_failed"))}
		updated_item = (up_res["item"] as Dictionary).duplicate(true)
	else:
		st["temp_c"] = next_t
		st["temp_label"] = next_label
		st["reheated_at_unix"] = ts
		updated_item["state"] = st

	item["state"] = (updated_item.get("state", {}) as Dictionary).duplicate(true)
	if not iid.is_empty() and completed_dishes.has(iid):
		completed_dishes[iid] = updated_item.duplicate(true)

	return {
		"ok": true,
		"temp_c": next_t,
		"temp_label": next_label,
		"item": updated_item,
	}


func save_recipe_to_cookbook(recipe_id: String, custom_name: String, creator_id: String, timestamp_unix: int = 0) -> Dictionary:
	ensure_loaded()
	if not recipes_by_id.has(recipe_id):
		return {"ok": false, "reason": "unknown_recipe"}
	var rec: Dictionary = recipes_by_id[recipe_id]
	var ts: int = timestamp_unix if timestamp_unix > 0 else int(Time.get_unix_time_from_system())
	var entry: Dictionary = {
		"recipe_id": recipe_id,
		"name_zh": custom_name.strip_edges() if not custom_name.strip_edges().is_empty() else String(rec.get("name_zh", recipe_id)),
		"creator_id": creator_id.strip_edges(),
		"saved_at_unix": ts,
	}
	saved_recipes[recipe_id] = entry
	return {"ok": true, "entry": entry.duplicate(true)}


func export_state() -> Dictionary:
	return {
		"schema": "mai_valley_cooking_v1",
		"active_dishes": active_dishes.duplicate(true),
		"station_reservations": station_reservations.duplicate(true),
		"completed_dishes": completed_dishes.duplicate(true),
		"recent_dishes": recent_dishes.duplicate(true),
		"saved_recipes": saved_recipes.duplicate(true),
		"dish_seq": _dish_seq,
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	_dish_seq = maxi(0, int(raw.get("dish_seq", 0)))
	if raw.get("active_dishes", null) is Dictionary:
		active_dishes = (raw["active_dishes"] as Dictionary).duplicate(true)
	if raw.get("station_reservations", null) is Dictionary:
		station_reservations = (raw["station_reservations"] as Dictionary).duplicate(true)
	if raw.get("completed_dishes", null) is Dictionary:
		completed_dishes = (raw["completed_dishes"] as Dictionary).duplicate(true)
	if raw.get("recent_dishes", null) is Array:
		for rv in (raw["recent_dishes"] as Array):
			if rv is Dictionary:
				recent_dishes.append((rv as Dictionary).duplicate(true))
	if raw.get("saved_recipes", null) is Dictionary:
		saved_recipes = (raw["saved_recipes"] as Dictionary).duplicate(true)
