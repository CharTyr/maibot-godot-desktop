extends RefCounted
## Mai Valley · 采集活动服务（preload 安全，不依赖全局 class_name）
## 区分：
##   - 树上/灌木上果实（on_tree）：仅居民可采摘，玩家直接点击不直接拾取
##   - 地面落果（world_ground）：玩家可左键直接拾取，居民也可采集
## 保证按 (tree_id + fruit_slot + generation) 唯一键确定性每日刷果与范围分工采摘，绝不重复产出；
## 严格经由 item_ledger.create_item 落账，满包时干净拒绝且果树/落果零损失。

const DEFAULT_PLANTS_PATH: String = "res://assets/gameplay/plants.json"

var plant_defs: Dictionary = {}
var trees: Dictionary = {} # tree_id -> tree dict
var fruits: Dictionary = {} # fruit_uid -> fruit dict
var spawned_keys: Dictionary = {} # "tree_id::slot::gen" -> fruit_uid
var _loaded: bool = false


func _init(auto_load: bool = true) -> void:
	if auto_load:
		load_plant_defs(DEFAULT_PLANTS_PATH)


func clear() -> void:
	trees.clear()
	fruits.clear()
	spawned_keys.clear()


func clear_scene_trees_and_fruits(scene_path: String) -> void:
	var target: String = scene_path.strip_edges()
	if target.is_empty():
		return
	for tid in trees.keys():
		if String((trees[tid] as Dictionary).get("scene_path", "")) == target:
			trees.erase(tid)
	for fid in fruits.keys():
		if String((fruits[fid] as Dictionary).get("scene_path", "")) == target:
			var f: Dictionary = fruits[fid]
			spawned_keys.erase(String(f.get("fruit_key", "")))
			fruits.erase(fid)


func load_plant_defs(path: String = DEFAULT_PLANTS_PATH) -> Dictionary:
	plant_defs.clear()
	_loaded = false
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "plants_file_missing"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return {"ok": false, "reason": "plants_json_invalid"}
	var root_d: Dictionary = parsed
	var raw_arr: Variant = root_d.get("plants", [])
	if raw_arr is Array:
		for pv in (raw_arr as Array):
			if pv is Dictionary:
				var pd: Dictionary = (pv as Dictionary).duplicate(true)
				var pid: String = String(pd.get("id", "")).strip_edges()
				if not pid.is_empty():
					plant_defs[pid] = pd
	_loaded = not plant_defs.is_empty()
	return {"ok": _loaded, "count": plant_defs.size()}


func ensure_loaded() -> void:
	if not _loaded:
		load_plant_defs(DEFAULT_PLANTS_PATH)


static func _make_fruit_key(tree_id: String, fruit_slot: int, generation: int) -> String:
	return "%s::slot%d::gen%d" % [tree_id, fruit_slot, generation]


static func _stable_hash(tag: String, base_seed: int) -> int:
	var h: int = 2166136261
	h = int((h ^ (base_seed & 0x7FFFFFFF)) * 16777619) & 0x7FFFFFFF
	for i in range(tag.length()):
		h = int((h ^ tag.unicode_at(i)) * 16777619) & 0x7FFFFFFF
	if h == 0:
		h = 987654321
	return h


static func _is_windy_or_rainy(weather_entry: Variant) -> bool:
	if weather_entry is String:
		var ws: String = String(weather_entry).strip_edges().to_lower()
		return ws in ["rain", "rain_shower", "storm", "windy", "rain_heavy"]
	if weather_entry is Dictionary:
		var wd: Dictionary = weather_entry
		if float(wd.get("rain", 0.0)) > 0.15 or float(wd.get("wind", 0.0)) > 0.55:
			return true
		var wid: String = String(wd.get("weather_id", "")).to_lower()
		return "rain" in wid or "storm" in wid or "wind" in wid
	return false


func register_tree(
	tree_id: String,
	species_id: String,
	scene_path: String,
	pos: Vector3,
	max_slots: int = 3,
	regrow_days: int = -1
) -> Dictionary:
	ensure_loaded()
	var tid: String = tree_id.strip_edges()
	var sid: String = species_id.strip_edges()
	if tid.is_empty() or sid.is_empty():
		return {"ok": false, "reason": "invalid_tree_params"}
	var pdef: Dictionary = plant_defs.get(sid, {}) if plant_defs.has(sid) else {}
	var eff_regrow: int = regrow_days if regrow_days > 0 else maxi(1, int(pdef.get("regrow_days", 3)))
	var entry: Dictionary = {
		"tree_id": tid,
		"species_id": sid,
		"scene_path": scene_path.strip_edges(),
		"pos": pos,
		"max_slots": clampi(max_slots, 1, 6),
		"regrow_days": eff_regrow,
		"generation": 0,
		"last_spawn_day": -999,
	}
	trees[tid] = entry
	return {"ok": true, "tree": entry.duplicate(true)}


func _count_active_on_tree(tree_id: String) -> int:
	var cnt: int = 0
	for fv in fruits.values():
		var f: Dictionary = fv
		if String(f.get("tree_id", "")) == tree_id and String(f.get("state", "")) == "on_tree":
			cnt += 1
	return cnt


func _slot_occupied_on_tree(tree_id: String, slot_idx: int) -> bool:
	for fv in fruits.values():
		var f: Dictionary = fv
		if String(f.get("tree_id", "")) == tree_id and int(f.get("fruit_slot", -1)) == slot_idx and String(f.get("state", "")) == "on_tree":
			return true
	return false


func spawn_daily_fruits(day_serial: int, world_seed: int = 101, weather_by_day: Dictionary = {}) -> Dictionary:
	ensure_loaded()
	var newly_spawned: Array[Dictionary] = []
	var newly_dropped: Array[String] = []

	var tree_ids: Array = trees.keys()
	tree_ids.sort()
	for tid_v in tree_ids:
		var tid: String = String(tid_v)
		var tr: Dictionary = trees[tid]
		var last_d: int = int(tr.get("last_spawn_day", -999))
		var regrow_d: int = maxi(1, int(tr.get("regrow_days", 3)))

		if last_d == day_serial:
			continue
		if last_d > -999 and (day_serial - last_d) < regrow_d:
			continue

		var max_slots: int = int(tr.get("max_slots", 3))
		var active_cnt: int = _count_active_on_tree(tid)
		var next_gen: int = int(tr.get("generation", 0)) + 1
		var spawned_this_tree: bool = false
		var sid: String = String(tr.get("species_id", "apple"))
		var pdef: Dictionary = plant_defs.get(sid, {}) if plant_defs.has(sid) else {}
		var base_pos: Vector3 = tr["pos"] if tr.get("pos", null) is Vector3 else Vector3.ZERO

		if active_cnt < max_slots:
			for slot_i in range(max_slots):
				if _slot_occupied_on_tree(tid, slot_i):
					continue
				var fkey: String = _make_fruit_key(tid, slot_i, next_gen)
				if spawned_keys.has(fkey):
					continue
				var angle: float = float(slot_i) * (TAU / float(maxi(1, max_slots)))
				var fruit_pos: Vector3 = base_pos + Vector3(cos(angle) * 0.48, 1.45, sin(angle) * 0.48)
				var fuid: String = "fruit_%s_s%d_g%d" % [tid, slot_i, next_gen]
				var fruit_d: Dictionary = {
					"fruit_uid": fuid,
					"fruit_key": fkey,
					"tree_id": tid,
					"fruit_slot": slot_i,
					"generation": next_gen,
					"species_id": sid,
					"title": String(pdef.get("harvest_title_zh", sid)),
					"item_kind": String(pdef.get("harvest_item_kind", "fruit")),
					"scene_path": String(tr.get("scene_path", "")),
					"state": "on_tree",
					"pos": fruit_pos,
					"spawned_day": day_serial,
					"sell_price": int(pdef.get("sell_price", 16)),
				}
				fruits[fuid] = fruit_d
				spawned_keys[fkey] = fuid
				newly_spawned.append(fruit_d.duplicate(true))
				spawned_this_tree = true

		if spawned_this_tree:
			tr["generation"] = next_gen
			tr["last_spawn_day"] = day_serial

		var w_entry: Variant = weather_by_day.get(day_serial, weather_by_day.get(String.num_int64(day_serial), ""))
		if bool(pdef.get("can_drop_fruit", false)) and _is_windy_or_rainy(w_entry):
			var rng: RandomNumberGenerator = RandomNumberGenerator.new()
			rng.seed = _stable_hash("drop:%s:%d" % [tid, day_serial], world_seed)
			var on_tree_uids: Array[String] = []
			for fuid_k in fruits.keys():
				var fd: Dictionary = fruits[fuid_k]
				if String(fd.get("tree_id", "")) == tid and String(fd.get("state", "")) == "on_tree":
					on_tree_uids.append(String(fuid_k))
			on_tree_uids.sort()
			if not on_tree_uids.is_empty():
				var pick_idx: int = rng.randi_range(0, on_tree_uids.size() - 1)
				var drop_uid: String = on_tree_uids[pick_idx]
				var drop_res: Dictionary = drop_fruit_to_ground(drop_uid)
				if bool(drop_res.get("ok", false)):
					newly_dropped.append(drop_uid)

	return {
		"ok": true,
		"day_serial": day_serial,
		"spawned_count": newly_spawned.size(),
		"spawned": newly_spawned,
		"dropped": newly_dropped,
	}


func drop_fruit_to_ground(fruit_uid: String, ground_y: float = 0.0) -> Dictionary:
	if not fruits.has(fruit_uid):
		return {"ok": false, "reason": "fruit_not_found"}
	var f: Dictionary = fruits[fruit_uid]
	if String(f.get("state", "")) != "on_tree":
		return {"ok": false, "reason": "fruit_not_on_tree"}
	f["state"] = "world_ground"
	var tid: String = String(f.get("tree_id", ""))
	var slot_i: int = int(f.get("fruit_slot", 0))
	var base_p: Vector3 = f["pos"] if f.get("pos", null) is Vector3 else Vector3.ZERO
	if trees.has(tid):
		var tr: Dictionary = trees[tid] as Dictionary
		if tr.get("pos", null) is Vector3:
			base_p = tr["pos"] as Vector3
	# Fan fallen apples onto open front-south grass cleanly clear of the trunk collider
	var fan_x: float = (float(slot_i % 3) - 1.0) * 0.62
	var fan_z: float = 1.25 + float(slot_i % 2) * 0.24
	f["pos"] = Vector3(base_p.x + fan_x, ground_y, base_p.z + fan_z)
	return {"ok": true, "fruit": f.duplicate(true)}


func spawn_fallen_fruit_direct(
	tree_id: String,
	fruit_slot: int,
	generation: int,
	species_id: String,
	scene_path: String,
	pos: Vector3,
	day_serial: int = 1
) -> Dictionary:
	ensure_loaded()
	var fkey: String = _make_fruit_key(tree_id, fruit_slot, generation)
	if spawned_keys.has(fkey):
		return {"ok": false, "reason": "duplicate_fruit_key", "fruit_uid": String(spawned_keys[fkey])}
	var pdef: Dictionary = plant_defs.get(species_id, {}) if plant_defs.has(species_id) else {}
	var fuid: String = "fruit_%s_s%d_g%d" % [tree_id, fruit_slot, generation]
	var fd: Dictionary = {
		"fruit_uid": fuid,
		"fruit_key": fkey,
		"tree_id": tree_id,
		"fruit_slot": fruit_slot,
		"generation": generation,
		"species_id": species_id,
		"title": String(pdef.get("harvest_title_zh", species_id)),
		"item_kind": String(pdef.get("harvest_item_kind", "fruit")),
		"scene_path": scene_path,
		"state": "world_ground",
		"pos": pos,
		"spawned_day": day_serial,
		"sell_price": int(pdef.get("sell_price", 16)),
	}
	fruits[fuid] = fd
	spawned_keys[fkey] = fuid
	return {"ok": true, "fruit_uid": fuid, "fruit": fd.duplicate(true)}


func can_actor_harvest(fruit_uid: String, actor_id: String, is_player: bool = false) -> Dictionary:
	if not fruits.has(fruit_uid):
		return {"ok": false, "reason": "fruit_not_found"}
	var f: Dictionary = fruits[fruit_uid]
	var st: String = String(f.get("state", ""))
	if st == "harvested":
		return {"ok": false, "reason": "already_harvested"}
	if st == "on_tree":
		if is_player or actor_id.strip_edges().to_lower() == "player":
			return {"ok": false, "reason": "resident_required_for_tree_fruit"}
		return {"ok": true, "reason": "", "mode": "tree_harvest"}
	if st == "world_ground":
		return {"ok": true, "reason": "", "mode": "ground_pickup"}
	return {"ok": false, "reason": "invalid_fruit_state"}


func harvest_fruit(
	fruit_uid: String,
	actor_id: String,
	is_player: bool = false,
	item_ledger = null,
	day_serial: int = 1,
	timestamp_unix: int = 0
) -> Dictionary:
	var chk: Dictionary = can_actor_harvest(fruit_uid, actor_id, is_player)
	if not bool(chk.get("ok", false)):
		return chk
	var f: Dictionary = fruits[fruit_uid]
	var clean_actor: String = "player" if is_player else actor_id.strip_edges()
	if clean_actor.is_empty():
		return {"ok": false, "reason": "missing_actor_id"}

	var free_s: int = -1
	if item_ledger != null:
		# 前置满包检查：绝不在背包已满时消耗果树/落果！
		free_s = int(item_ledger.find_free_backpack_slot(clean_actor))
		if free_s < 0:
			return {"ok": false, "reason": "backpack_full"}

	var ts: int = timestamp_unix if timestamp_unix > 0 else int(Time.get_unix_time_from_system())
	var sid: String = String(f.get("species_id", "apple"))
	var pdef: Dictionary = plant_defs.get(sid, {}) if plant_defs.has(sid) else {}

	var item_spec: Dictionary = {
		"kind": String(f.get("item_kind", "fruit")),
		"definition_id": "harvest_" + sid,
		"title": String(f.get("title", sid)),
		"block_id": String(pdef.get("block_id", "prop_bread_basket")),
		"variant": "default",
		"handheld_prop": String(pdef.get("handheld_prop", "croissant")),
		"owner_scope": "private",
		"owner_id": clean_actor,
		"creator_id": clean_actor,
		"reorderable": false,
		"origin": {
			"kind": "foraging",
			"actor_id": clean_actor,
			"tree_id": String(f.get("tree_id", "")),
			"fruit_key": String(f.get("fruit_key", "")),
			"scene_path": String(f.get("scene_path", "")),
			"day_serial": day_serial,
			"timestamp_unix": ts,
		},
		"state": {
			"species_id": sid,
			"fruit_slot": int(f.get("fruit_slot", 0)),
			"generation": int(f.get("generation", 1)),
			"sell_price": int(f.get("sell_price", 16)),
		},
	}

	var persisted_item: Dictionary = item_spec
	var item_id: String = ""
	if item_ledger != null:
		item_spec["location"] = {
			"kind": "backpack",
			"holder_id": clean_actor,
			"slot_idx": free_s,
		}
		var cr_res: Dictionary = item_ledger.create_item(item_spec)
		if not bool(cr_res.get("ok", false)):
			# 账本写入失败：整步回滚，果实保持未采摘状态！
			return {"ok": false, "reason": String(cr_res.get("reason", "create_item_failed"))}
		item_id = String(cr_res["item_id"])
		persisted_item = (cr_res["item"] as Dictionary).duplicate(true)
	else:
		item_id = "item_%s_%s" % [sid, fruit_uid]
		persisted_item["item_id"] = item_id

	f["state"] = "harvested"
	f["harvested_by"] = clean_actor
	f["item_id"] = item_id
	return {
		"ok": true,
		"mode": String(chk.get("mode", "")),
		"fruit": f.duplicate(true),
		"item": persisted_item,
	}


func player_click_fruit(fruit_uid: String, item_ledger = null, day_serial: int = 1, timestamp_unix: int = 0) -> Dictionary:
	return harvest_fruit(fruit_uid, "player", true, item_ledger, day_serial, timestamp_unix)


func list_fruits_in_scene(scene_path: String, state_filter: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys: Array = fruits.keys()
	keys.sort()
	for k in keys:
		var f: Dictionary = fruits[k]
		if String(f.get("scene_path", "")) != scene_path:
			continue
		if not state_filter.is_empty() and String(f.get("state", "")) != state_filter:
			continue
		out.append(f.duplicate(true))
	return out


func plan_range_harvest(
	scene_path: String,
	bounds_xz: Rect2,
	resident_ids: Array[String],
	include_ground: bool = true
) -> Dictionary:
	var valid_residents: Array[String] = []
	for rid in resident_ids:
		var clean_r: String = rid.strip_edges()
		if not clean_r.is_empty() and clean_r.to_lower() != "player" and not valid_residents.has(clean_r):
			valid_residents.append(clean_r)
	if valid_residents.is_empty():
		return {"ok": false, "reason": "no_residents", "assignments": {}, "total_targets": 0}

	var targets: Array[String] = []
	var keys: Array = fruits.keys()
	keys.sort()
	for k in keys:
		var f: Dictionary = fruits[k]
		if String(f.get("scene_path", "")) != scene_path:
			continue
		var st: String = String(f.get("state", ""))
		if st == "harvested":
			continue
		if st == "world_ground" and not include_ground:
			continue
		if not (st in ["on_tree", "world_ground"]):
			continue
		var p: Vector3 = f["pos"] if f.get("pos", null) is Vector3 else Vector3.ZERO
		if bounds_xz.has_point(Vector2(p.x, p.z)):
			targets.append(String(k))

	var assignments: Dictionary = {}
	for rid in valid_residents:
		assignments[rid] = []
	for idx in range(targets.size()):
		var assignee: String = valid_residents[idx % valid_residents.size()]
		var arr: Array = assignments[assignee]
		arr.append(targets[idx])
		assignments[assignee] = arr

	return {
		"ok": true,
		"assignments": assignments,
		"total_targets": targets.size(),
	}


func execute_range_harvest(
	scene_path: String,
	bounds_xz: Rect2,
	resident_ids: Array[String],
	item_ledger = null,
	day_serial: int = 1,
	timestamp_unix: int = 0,
	include_ground: bool = true
) -> Dictionary:
	var plan: Dictionary = plan_range_harvest(scene_path, bounds_xz, resident_ids, include_ground)
	if not bool(plan.get("ok", false)):
		return plan
	var assignments: Dictionary = plan["assignments"]
	var harvested_items: Array[Dictionary] = []
	var by_resident: Dictionary = {}
	var skipped_full: Array[String] = []
	for rid_v in assignments.keys():
		var rid: String = String(rid_v)
		by_resident[rid] = []
		var uid_list: Array = assignments[rid]
		for fuid_v in uid_list:
			var fuid: String = String(fuid_v)
			var hr: Dictionary = harvest_fruit(fuid, rid, false, item_ledger, day_serial, timestamp_unix)
			if bool(hr.get("ok", false)):
				harvested_items.append(hr["item"] as Dictionary)
				var r_arr: Array = by_resident[rid]
				r_arr.append(fuid)
				by_resident[rid] = r_arr
			elif String(hr.get("reason", "")) == "backpack_full":
				skipped_full.append(fuid)
	return {
		"ok": true,
		"harvested_count": harvested_items.size(),
		"items": harvested_items,
		"by_resident": by_resident,
		"skipped_full": skipped_full,
	}


func export_state() -> Dictionary:
	var ser_trees: Dictionary = {}
	for tid in trees.keys():
		var td: Dictionary = (trees[tid] as Dictionary).duplicate(true)
		var tp: Vector3 = td["pos"] if td.get("pos", null) is Vector3 else Vector3.ZERO
		td["pos"] = [tp.x, tp.y, tp.z]
		ser_trees[tid] = td
	var ser_fruits: Dictionary = {}
	for fid in fruits.keys():
		var fd: Dictionary = (fruits[fid] as Dictionary).duplicate(true)
		var fp: Vector3 = fd["pos"] if fd.get("pos", null) is Vector3 else Vector3.ZERO
		fd["pos"] = [fp.x, fp.y, fp.z]
		ser_fruits[fid] = fd
	return {
		"schema": "mai_valley_foraging_v1",
		"trees": ser_trees,
		"fruits": ser_fruits,
		"spawned_keys": spawned_keys.duplicate(true),
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	var raw_t: Variant = raw.get("trees", {})
	if raw_t is Dictionary:
		for tid in (raw_t as Dictionary).keys():
			var td: Dictionary = ((raw_t as Dictionary)[tid] as Dictionary).duplicate(true)
			var p_v: Variant = td.get("pos", [0.0, 0.0, 0.0])
			if p_v is Array and (p_v as Array).size() >= 3:
				td["pos"] = Vector3(float((p_v as Array)[0]), float((p_v as Array)[1]), float((p_v as Array)[2]))
			trees[String(tid)] = td
	var raw_f: Variant = raw.get("fruits", {})
	if raw_f is Dictionary:
		for fid in (raw_f as Dictionary).keys():
			var fd: Dictionary = ((raw_f as Dictionary)[fid] as Dictionary).duplicate(true)
			var p_v2: Variant = fd.get("pos", [0.0, 0.0, 0.0])
			if p_v2 is Array and (p_v2 as Array).size() >= 3:
				fd["pos"] = Vector3(float((p_v2 as Array)[0]), float((p_v2 as Array)[1]), float((p_v2 as Array)[2]))
			fruits[String(fid)] = fd
	var raw_k: Variant = raw.get("spawned_keys", {})
	if raw_k is Dictionary:
		spawned_keys = (raw_k as Dictionary).duplicate(true)
