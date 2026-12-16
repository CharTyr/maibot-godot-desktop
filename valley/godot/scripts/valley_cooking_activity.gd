extends RefCounted
## Mai Valley · 烹饪与泡茶活动服务（preload 安全，不依赖全局 class_name）
## 核心契约：
##   - 校验已授权食材与炉灶/料理台占用，自动跳过或拒绝受保护（protected == true）的鱼
##   - 烹饪中生成保留进度的半成品（cooking_progress: 0..1），中断后保留进度；他人续作需在线主人同意
##   - 绝不在完成前向手帐写入成菜记录；仅在真正完成时生成实物菜肴/热茶并落账
##   - 支持多份料理取食（servings_left）与热茶温和变凉/重新加热（无腐坏销毁）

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
		return true
	return owner_id == actor_id.strip_edges().to_lower()


static func _is_item_protected_fish(item: Dictionary) -> bool:
	if String(item.get("kind", "")).strip_edges().to_lower() != "fish":
		return false
	var st: Dictionary = item.get("state", {}) if item.get("state", null) is Dictionary else {}
	return bool(st.get("protected", false))


static func _matches_ingredient_rule(item: Dictionary, rule: Dictionary) -> Dictionary:
	var st: Dictionary = item.get("state", {}) if item.get("state", null) is Dictionary else {}
	var it_kind: String = String(item.get("kind", "")).strip_edges().to_lower()
	var it_cat: String = String(item.get("category", st.get("category", ""))).strip_edges().to_lower()
	var it_def: String = String(item.get("definition_id", "")).strip_edges().to_lower()
	var it_species: String = String(st.get("species_id", "")).strip_edges().to_lower()

	if rule.has("kind") and it_kind != String(rule["kind"]).to_lower():
		return {"ok": false, "reason": "kind_mismatch"}
	if rule.has("category") and it_cat != String(rule["category"]).to_lower() and it_kind != String(rule["category"]).to_lower():
		return {"ok": false, "reason": "category_mismatch"}
	if rule.has("def_id"):
		var want_def: String = String(rule["def_id"]).to_lower()
		if it_def != want_def and it_def != ("pantry_" + want_def) and it_species != want_def:
			return {"ok": false, "reason": "def_mismatch"}
	if rule.has("species_id") and it_species != String(rule["species_id"]).to_lower():
		return {"ok": false, "reason": "species_mismatch"}

	if it_kind == "fish":
		if bool(st.get("protected", false)):
			return {"ok": false, "reason": "protected_fish"}
		if bool(rule.get("edible_only", true)) and not bool(st.get("edible", true)):
			return {"ok": false, "reason": "inedible_fish"}
	return {"ok": true, "reason": ""}


func validate_ingredients(recipe_id: String, actor_id: String, candidate_items: Array[Dictionary]) -> Dictionary:
	ensure_loaded()
	if not recipes_by_id.has(recipe_id):
		return {"ok": false, "reason": "unknown_recipe", "selected_items": []}
	var rec: Dictionary = recipes_by_id[recipe_id]
	var rules: Array = rec.get("ingredients", []) if rec.get("ingredients", null) is Array else []

	var used_indices: Dictionary = {}
	var selected: Array[Dictionary] = []
	var rejected_protected: bool = false
	var rejected_unauthorized: bool = false
	var rejected_inedible: bool = false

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

	var raw_cands: Variant = params.get("ingredients", [])
	var cand_items: Array[Dictionary] = []
	if raw_cands is Array:
		for cv in (raw_cands as Array):
			if cv is Dictionary:
				cand_items.append(cv as Dictionary)
	elif item_ledger != null:
		cand_items = item_ledger.get_backpack_items_for(actor_id)

	var val_res: Dictionary = validate_ingredients(recipe_id, actor_id, cand_items)
	if not bool(val_res.get("ok", false)):
		return val_res

	var selected: Array[Dictionary] = val_res["selected_items"]
	var used_ids: Array[String] = []
	var used_titles: Array[String] = []
	for it in selected:
		var iid: String = String(it.get("item_id", "")).strip_edges()
		if not iid.is_empty():
			used_ids.append(iid)
			if item_ledger != null and item_ledger.items.has(iid):
				item_ledger.items.erase(iid)
		used_titles.append(String(it.get("title", iid)))

	var rec: Dictionary = recipes_by_id[recipe_id]
	_dish_seq += 1
	var dish_id: String = String(params.get("dish_id", "dish_wip_%s_%03d" % [recipe_id, _dish_seq]))
	var cook_s: float = maxf(0.5, float(params.get("cook_time_s", rec.get("cook_time_s", 10.0))))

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
		"day_serial": int(params.get("day_serial", 1)),
		"solar_hour": float(params.get("solar_hour", 12.0)),
	}
	active_dishes[dish_id] = dish_d
	station_reservations[station_uid] = dish_id
	# 绝不在开火/半成品阶段写入完成手帐！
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
	# 保留精确的 cooking_progress 在半成品上，绝不写手帐完成记录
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


func cancel_cooking(dish_id: String) -> Dictionary:
	if not active_dishes.has(dish_id):
		return {"ok": false, "reason": "dish_not_found"}
	var d: Dictionary = active_dishes[dish_id]
	var suid: String = String(d.get("station_uid", ""))
	if station_reservations.get(suid, "") == dish_id:
		station_reservations.erase(suid)
	active_dishes.erase(dish_id)
	# 中途取消绝不产生成品，也绝不写入成菜手帐
	return {"ok": true, "dish_id": dish_id, "cancelled": true}


static func describe_temp_label(temp_c: float) -> String:
	if temp_c >= 65.0:
		return "滚烫"
	if temp_c >= 48.0:
		return "温热"
	if temp_c >= 32.0:
		return "微温"
	return "放凉"


func advance_cooking(
	dish_id: String,
	dt: float,
	item_ledger = null,
	journal_ledger = null,
	timestamp_unix: int = 0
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

	# 正式完成：生成实物食品/饮品并释放灶台，此时才写入真实手帐！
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

	var item_id: String = ""
	if item_ledger != null:
		item_id = String(item_ledger.allocate_item_id(kind_s))
	else:
		item_id = "item_%s_%s_%d" % [kind_s, rid, _dish_seq]

	var finished_item: Dictionary = {
		"item_id": item_id,
		"kind": kind_s,
		"definition_id": "dish_" + rid,
		"title": String(rec.get("name_zh", rid)),
		"block_id": String(rec.get("block_id", "prop_teapot_cups" if is_drink else "prop_bread_basket")),
		"variant": "default",
		"handheld_prop": String(rec.get("handheld_prop", "tea_cup" if is_drink else "croissant")),
		"owner_scope": "household" if servings > 1 else "private",
		"owner_id": owner_id,
		"creator_id": creator_id,
		"co_creators": (d.get("co_creators", []) as Array).duplicate(true),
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
			"finished": true,
		},
	}

	if item_ledger != null:
		var free_s: int = int(item_ledger.find_free_backpack_slot(owner_id))
		if free_s >= 0:
			finished_item["location"] = {
				"kind": "backpack",
				"holder_id": owner_id,
				"slot_idx": free_s,
			}
			item_ledger.items[item_id] = finished_item.duplicate(true)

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


func take_serving(dish_item: Dictionary, eater_id: String, item_ledger = null) -> Dictionary:
	if dish_item.is_empty():
		return {"ok": false, "reason": "missing_dish_item"}
	var st: Dictionary = dish_item.get("state", {}) if dish_item.get("state", null) is Dictionary else {}
	var left: int = int(st.get("servings_left", 0))
	if left <= 0:
		return {"ok": false, "reason": "no_servings_left"}

	left -= 1
	st["servings_left"] = left
	var eaten_by: Array = st.get("eaten_by", []) if st.get("eaten_by", null) is Array else []
	eaten_by.append(eater_id.strip_edges())
	st["eaten_by"] = eaten_by
	dish_item["state"] = st

	var iid: String = String(dish_item.get("item_id", ""))
	if not iid.is_empty():
		if completed_dishes.has(iid):
			completed_dishes[iid] = dish_item.duplicate(true)
		if item_ledger != null and item_ledger.items.has(iid):
			item_ledger.items[iid] = dish_item.duplicate(true)

	var temp_c: float = float(st.get("temp_c", 50.0))
	var warmth_base: float = float(st.get("warmth_boost", 0.2))
	var temp_factor: float = clampf((temp_c - AMBIENT_TEMP_C) / 50.0, 0.25, 1.15)
	return {
		"ok": true,
		"eater_id": eater_id.strip_edges(),
		"servings_left": left,
		"warmth_boost": snappedf(warmth_base * temp_factor, 0.01),
		"fullness_boost": float(st.get("fullness_boost", 0.3)),
		"flavor_zh": String(st.get("flavor_zh", "")),
		"temp_c": temp_c,
		"item": dish_item.duplicate(true),
	}


func cool_drink(item: Dictionary, elapsed_sec: float, ambient_temp_c: float = AMBIENT_TEMP_C, item_ledger = null) -> Dictionary:
	if item.is_empty():
		return {"ok": false, "reason": "missing_item"}
	var st: Dictionary = item.get("state", {}) if item.get("state", null) is Dictionary else {}
	var cur_t: float = float(st.get("temp_c", 76.0))
	var dt_s: float = maxf(0.0, elapsed_sec)
	# 温和牛顿冷却：向室温靠近，绝不腐坏或销毁物品
	var next_t: float = ambient_temp_c + (cur_t - ambient_temp_c) * exp(-COOLING_RATE_PER_SEC * dt_s)
	next_t = maxf(ambient_temp_c, snappedf(next_t, 0.1))
	st["temp_c"] = next_t
	st["temp_label"] = describe_temp_label(next_t)
	item["state"] = st

	var iid: String = String(item.get("item_id", ""))
	if not iid.is_empty():
		if completed_dishes.has(iid):
			completed_dishes[iid] = item.duplicate(true)
		if item_ledger != null and item_ledger.items.has(iid):
			item_ledger.items[iid] = item.duplicate(true)

	return {
		"ok": true,
		"temp_c": next_t,
		"temp_label": String(st["temp_label"]),
		"needs_reheat": next_t < 42.0,
		"item": item.duplicate(true),
	}


func reheat_drink(item: Dictionary, target_temp_c: float = 76.0, now_unix: int = 0, item_ledger = null) -> Dictionary:
	if item.is_empty():
		return {"ok": false, "reason": "missing_item"}
	var st: Dictionary = item.get("state", {}) if item.get("state", null) is Dictionary else {}
	var ts: int = now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())
	var next_t: float = snappedf(clampf(target_temp_c, 45.0, 90.0), 0.1)
	st["temp_c"] = next_t
	st["temp_label"] = describe_temp_label(next_t)
	st["reheated_at_unix"] = ts
	item["state"] = st

	var iid: String = String(item.get("item_id", ""))
	if not iid.is_empty():
		if completed_dishes.has(iid):
			completed_dishes[iid] = item.duplicate(true)
		if item_ledger != null and item_ledger.items.has(iid):
			item_ledger.items[iid] = item.duplicate(true)

	return {
		"ok": true,
		"temp_c": next_t,
		"temp_label": String(st["temp_label"]),
		"item": item.duplicate(true),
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
