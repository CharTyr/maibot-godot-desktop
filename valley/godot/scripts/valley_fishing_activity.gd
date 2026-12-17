extends RefCounted
## Mai Valley · 垂钓活动状态机与放养鱼塘管理（preload 安全，不依赖全局 class_name）
## 支持：
##   - 完整抛竿状态机：walking_to_shore -> casting -> waiting -> nibbling -> biting -> reeling -> landed / escaped
##   - 居民自主垂钓与玩家随时接管（take_over_cast 略微提高稀有/变异鱼概率），
##     离开窗口或释放控制后居民无缝接回同一 cast_id！
##   - 0.9s + 0.3s 咬钩宽限窗；错过或过早提竿仅跑鱼并回到 waiting，不丢失已钓鱼获。
##   - 真实鱼篓容器集成（统一容量 CREEL_CAPACITY = 8，经 item_ledger.get_container_children 实查），
##     所有物品写入严格走 create_item / put_in_container / update_item_state / consume_item，满包/满篓干净失败零丢鱼。
##   - 野鱼与放养鱼严格隔离：放养鱼绝不会被鱼竿钓起，仅可主动捞回，并支持地形改造迁移/收回与撤销无损恢复。

const FishGeneratorScript = preload("res://scripts/valley_fish_generator.gd")

const BITE_WINDOW_SEC: float = 0.9
const BITE_GRACE_SEC: float = 0.3
const TOTAL_BITE_WINDOW_SEC: float = BITE_WINDOW_SEC + BITE_GRACE_SEC
const CAST_ANIM_SEC: float = 0.6
const ESCAPE_RECOVER_SEC: float = 0.5
const LANDED_HOLD_SEC: float = 0.6
const CREEL_CAPACITY: int = 8
const DEFAULT_CREEL_CAPACITY: int = CREEL_CAPACITY
const DEFAULT_PLAYER_IDLE_HANDOFF_SEC: float = 10.0

var generator = null
var casts: Dictionary = {} # cast_id -> cast dict
var actor_active_cast: Dictionary = {} # actor_id_lower -> cast_id
var stocked_fish: Dictionary = {} # item_id -> stocked entry dict
var recalled_stocked_storage: Dictionary = {} # item_id -> recalled record dict
var _cast_seq: int = 0
var _fish_seed_seq: int = 1000
var island_pier_bonus: float = 0.0


func _init(p_generator = null) -> void:
	generator = p_generator if p_generator != null else FishGeneratorScript.new(true)


func clear() -> void:
	casts.clear()
	actor_active_cast.clear()
	stocked_fish.clear()
	recalled_stocked_storage.clear()
	_cast_seq = 0
	_fish_seed_seq = 1000


static func _vec2i_key(c: Vector2i) -> String:
	return "%d,%d" % [c.x, c.y]


static func _parse_vec2i(v: Variant) -> Vector2i:
	if v is Vector2i:
		return v
	if v is Array and (v as Array).size() >= 2:
		return Vector2i(int((v as Array)[0]), int((v as Array)[1]))
	if v is Dictionary:
		var d: Dictionary = v
		return Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))
	return Vector2i.ZERO


static func _parse_vec3(v: Variant) -> Vector3:
	if v is Vector3:
		return v
	if v is Array and (v as Array).size() >= 3:
		return Vector3(float((v as Array)[0]), float((v as Array)[1]), float((v as Array)[2]))
	return Vector3.ZERO


static func find_shore_for_water(terrain_grid, water_cell: Vector2i) -> Dictionary:
	if terrain_grid == null:
		return {"ok": false, "reason": "no_terrain_grid"}
	if not terrain_grid.is_in_bounds(water_cell.x, water_cell.y):
		return {"ok": false, "reason": "water_out_of_bounds"}
	if not terrain_grid.is_water(water_cell.x, water_cell.y):
		return {"ok": false, "reason": "not_water_cell"}
	var water_lv: int = int(terrain_grid.get_level(water_cell.x, water_cell.y))
	var offsets: Array[Vector2i] = [
		Vector2i(0, 1),
		Vector2i(-1, 0),
		Vector2i(1, 0),
		Vector2i(0, -1),
	]
	for off in offsets:
		var sx: int = water_cell.x + off.x
		var sz: int = water_cell.y + off.y
		if not terrain_grid.is_in_bounds(sx, sz):
			continue
		if terrain_grid.is_water(sx, sz):
			continue
		if int(terrain_grid.get_level(sx, sz)) == water_lv:
			return {
				"ok": true,
				"shore_cell": Vector2i(sx, sz),
				"shore_pos": terrain_grid.cell_center_world(sx, sz),
				"water_pos": terrain_grid.cell_center_world(water_cell.x, water_cell.y),
			}
	return {"ok": false, "reason": "no_accessible_shore"}


func get_cast(cast_id: String) -> Dictionary:
	if casts.has(cast_id):
		return (casts[cast_id] as Dictionary).duplicate(true)
	return {}


func get_active_cast_for(actor_id: String) -> Dictionary:
	var key: String = actor_id.strip_edges().to_lower()
	if not actor_active_cast.has(key):
		return {}
	return get_cast(String(actor_active_cast[key]))


func _inspect_creel_in_ledger(creel_id: String, actor_id: String, item_ledger, allow_player_creel: bool = false) -> Dictionary:
	if item_ledger == null:
		return {"ok": false, "reason": "no_item_ledger"}
	var cid: String = creel_id.strip_edges()
	if cid.is_empty():
		return {"ok": false, "reason": "missing_creel_id"}
	var creel_it: Dictionary = item_ledger.get_item(cid)
	if creel_it.is_empty():
		return {"ok": false, "reason": "creel_not_found"}

	var st: Dictionary = creel_it.get("state", {}) if creel_it.get("state", null) is Dictionary else {}
	var k: String = String(creel_it.get("kind", "")).strip_edges().to_lower()
	var is_cont: bool = bool(creel_it.get("is_container", false)) or bool(st.get("is_container", false)) or (k in ["container", "creel", "basket"])
	if not is_cont:
		return {"ok": false, "reason": "invalid_creel_container"}

	var loc: Dictionary = creel_it.get("location", {}) if creel_it.get("location", null) is Dictionary else {}
	if String(loc.get("kind", "")) == "listed":
		return {"ok": false, "reason": "creel_listed"}

	var actor_l: String = actor_id.strip_edges().to_lower()
	if not actor_l.is_empty():
		var root_h: String = String(item_ledger.get_root_holder_id(cid)).strip_edges().to_lower()
		var player_ok: bool = allow_player_creel and root_h == "player"
		if not root_h.is_empty() and root_h != actor_l and not player_ok:
			return {"ok": false, "reason": "creel_not_possessed"}
		if root_h.is_empty():
			var owner_l: String = String(creel_it.get("owner_id", "")).strip_edges().to_lower()
			var scope: String = String(creel_it.get("owner_scope", "private")).strip_edges().to_lower()
			if scope == "private" and not owner_l.is_empty() and owner_l != actor_l and not (allow_player_creel and owner_l == "player"):
				return {"ok": false, "reason": "creel_not_accessible"}

	var raw_cap: int = int(creel_it.get("container_capacity", st.get("container_capacity", CREEL_CAPACITY)))
	var cap: int = mini(CREEL_CAPACITY, maxi(1, raw_cap))
	var children: Array[Dictionary] = item_ledger.get_container_children(cid)
	var cur_count: int = children.size()
	return {
		"ok": true,
		"reason": "",
		"creel_id": cid,
		"count": cur_count,
		"capacity": cap,
		"free": maxi(0, cap - cur_count),
	}


func _has_storage_room(cast_d: Dictionary, item_ledger) -> Dictionary:
	var creel_id: String = String(cast_d.get("creel_item_id", "")).strip_edges()
	var actor_id: String = String(cast_d.get("actor_id", "")).strip_edges()
	var allow_player_cr: bool = String(cast_d.get("controller", "resident")).strip_edges().to_lower() == "player" or bool(cast_d.get("player_participated", false))

	if item_ledger != null:
		if not creel_id.is_empty():
			var cr_info: Dictionary = _inspect_creel_in_ledger(creel_id, actor_id, item_ledger, allow_player_cr)
			if not bool(cr_info.get("ok", false)):
				return {"ok": false, "reason": String(cr_info.get("reason", "creel_not_found")), "target": "creel"}
			var cnt: int = int(cr_info["count"])
			var cap: int = int(cr_info["capacity"])
			if cnt >= cap:
				return {"ok": false, "reason": "creel_full", "target": "creel", "count": cnt, "capacity": cap}
			return {"ok": true, "reason": "", "target": "creel", "count": cnt, "capacity": cap}
		var free_slot: int = int(item_ledger.find_free_backpack_slot(actor_id))
		if free_slot < 0:
			return {"ok": false, "reason": "backpack_full", "target": "backpack"}
		return {"ok": true, "reason": "", "target": "backpack", "slot_idx": free_slot}

	# 无账本独立模拟回退（仍统一上限 CREEL_CAPACITY = 8）
	var creel_cap: int = mini(CREEL_CAPACITY, maxi(1, int(cast_d.get("creel_capacity", CREEL_CAPACITY))))
	var creel_cnt: int = maxi(0, int(cast_d.get("creel_count", 0)))
	if not creel_id.is_empty():
		if creel_cnt >= creel_cap:
			return {"ok": false, "reason": "creel_full", "target": "creel", "count": creel_cnt, "capacity": creel_cap}
		return {"ok": true, "reason": "", "target": "creel", "count": creel_cnt, "capacity": creel_cap}
	if creel_cap > 0 and creel_cnt >= creel_cap:
		return {"ok": false, "reason": "creel_full", "target": "creel", "count": creel_cnt, "capacity": creel_cap}
	return {"ok": true, "reason": "", "target": "backpack"}


func start_cast(params: Dictionary, terrain_grid = null, item_ledger = null) -> Dictionary:
	var actor_id: String = String(params.get("actor_id", "")).strip_edges()
	if actor_id.is_empty():
		return {"ok": false, "reason": "missing_actor_id"}
	var actor_key: String = actor_id.to_lower()
	if actor_active_cast.has(actor_key):
		var old_id: String = String(actor_active_cast[actor_key])
		if casts.has(old_id) and String((casts[old_id] as Dictionary).get("phase", "")) != "ended":
			return {"ok": false, "reason": "already_fishing", "cast_id": old_id}

	var water_cell: Vector2i = _parse_vec2i(params.get("water_cell", Vector2i.ZERO))
	var shore_pos: Vector3 = _parse_vec3(params.get("shore_pos", Vector3.ZERO))
	if terrain_grid != null:
		var shore_chk: Dictionary = find_shore_for_water(terrain_grid, water_cell)
		if not bool(shore_chk.get("ok", false)):
			return shore_chk
		if shore_pos == Vector3.ZERO:
			shore_pos = shore_chk["shore_pos"]

	var creel_item_id: String = String(params.get("creel_item_id", "")).strip_edges()
	var creel_capacity: int = mini(CREEL_CAPACITY, maxi(1, int(params.get("creel_capacity", CREEL_CAPACITY))))
	var creel_count: int = maxi(0, int(params.get("creel_count", 0)))
	var probe_d: Dictionary = {
		"actor_id": actor_id,
		"controller": String(params.get("controller", "resident")).strip_edges().to_lower(),
		"creel_item_id": creel_item_id,
		"creel_capacity": creel_capacity,
		"creel_count": creel_count,
	}
	var room_chk: Dictionary = _has_storage_room(probe_d, item_ledger)
	if not bool(room_chk.get("ok", false)):
		return {"ok": false, "reason": String(room_chk.get("reason", "creel_full"))}
	if item_ledger != null and not creel_item_id.is_empty():
		# 以账本真实容器容量与真实子物品数为唯一真源
		creel_capacity = int(room_chk.get("capacity", CREEL_CAPACITY))
		creel_count = int(room_chk.get("count", 0))

	_cast_seq += 1
	var cast_id: String = String(params.get("cast_id", "cast_%s_%03d" % [actor_key, _cast_seq]))
	var already_at_shore: bool = bool(params.get("already_at_shore", false))
	var controller: String = String(params.get("controller", "resident")).strip_edges().to_lower()
	if controller != "player":
		controller = "resident"

	var bait_used: bool = bool(params.get("bait_used", false))
	var wait_sec: float = maxf(0.2, float(params.get("wait_sec", 1.2 if bait_used else 2.2)))
	var nibble_sec: float = maxf(0.15, float(params.get("nibble_sec", 0.55)))
	var nibbles_target: int = clampi(int(params.get("nibbles_target", 2)), 1, 4)
	var base_seed: int = int(params.get("seed", _fish_seed_seq))
	_fish_seed_seq += 17

	var cast_d: Dictionary = {
		"cast_id": cast_id,
		"actor_id": actor_id,
		"scene_path": String(params.get("scene_path", "res://starter_world/01_starter_island.json")),
		"water_cell": water_cell,
		"shore_pos": shore_pos,
		"phase": "casting" if already_at_shore else "walking_to_shore",
		"controller": controller,
		"phase_elapsed": 0.0,
		"wait_sec": wait_sec,
		"nibble_sec": nibble_sec,
		"nibbles_done": 0,
		"nibbles_target": nibbles_target,
		"bite_elapsed": 0.0,
		"bite_window": float(params.get("bite_window", BITE_WINDOW_SEC)),
		"bite_grace": float(params.get("bite_grace", BITE_GRACE_SEC)),
		"resident_react_sec": clampf(float(params.get("resident_react_sec", 0.45)), 0.15, BITE_WINDOW_SEC - 0.05),
		"reel_duration": 0.8,
		"bait_used": bait_used,
		"terrain": String(params.get("terrain", "pond")).to_lower(),
		"weather": String(params.get("weather", "clear")).to_lower(),
		"time": String(params.get("time", "day")).to_lower(),
		"season": String(params.get("season", "spring")).to_lower(),
		"creel_item_id": creel_item_id,
		"creel_capacity": creel_capacity,
		"creel_count": creel_count,
		"auto_continue": bool(params.get("auto_continue", true)),
		"player_participated": controller == "player",
		"player_idle_sec": 0.0,
		"player_idle_handoff_sec": float(params.get("player_idle_handoff_sec", DEFAULT_PLAYER_IDLE_HANDOFF_SEC)),
		"rng_seed": base_seed,
		"attempt_index": 0,
		"pending_specimen": {},
		"last_escape_reason": "",
		"end_reason": "",
		"day_serial": int(params.get("day_serial", 1)),
		"catches": [],
	}
	casts[cast_id] = cast_d
	actor_active_cast[actor_key] = cast_id
	return {"ok": true, "cast_id": cast_id, "cast": cast_d.duplicate(true)}


func arrive_at_shore(cast_id: String) -> Dictionary:
	if not casts.has(cast_id):
		return {"ok": false, "reason": "cast_not_found"}
	var c: Dictionary = casts[cast_id]
	if String(c["phase"]) != "walking_to_shore":
		return {"ok": false, "reason": "not_walking_to_shore", "phase": String(c["phase"])}
	c["phase"] = "casting"
	c["phase_elapsed"] = 0.0
	return {"ok": true, "cast": c.duplicate(true)}


func take_over_cast(cast_id: String) -> Dictionary:
	if not casts.has(cast_id):
		return {"ok": false, "reason": "cast_not_found"}
	var c: Dictionary = casts[cast_id]
	if String(c["phase"]) == "ended":
		return {"ok": false, "reason": "cast_ended"}
	c["controller"] = "player"
	c["player_participated"] = true
	c["player_idle_sec"] = 0.0
	return {"ok": true, "cast_id": cast_id, "cast": c.duplicate(true)}


func release_control(cast_id: String, _reason: String = "player_released") -> Dictionary:
	if not casts.has(cast_id):
		return {"ok": false, "reason": "cast_not_found"}
	var c: Dictionary = casts[cast_id]
	if String(c["phase"]) == "ended":
		return {"ok": false, "reason": "cast_ended"}
	c["controller"] = "resident"
	c["player_idle_sec"] = 0.0
	return {"ok": true, "cast_id": cast_id, "cast": c.duplicate(true)}


func notify_window_blur(cast_id: String = "") -> Array[String]:
	var resumed: Array[String] = []
	if not cast_id.is_empty():
		if casts.has(cast_id):
			var c: Dictionary = casts[cast_id]
			if String(c["phase"]) != "ended" and String(c["controller"]) == "player":
				c["controller"] = "resident"
				c["player_idle_sec"] = 0.0
				resumed.append(cast_id)
		return resumed
	for cid in casts.keys():
		var cd: Dictionary = casts[cid]
		if String(cd["phase"]) != "ended" and String(cd["controller"]) == "player":
			cd["controller"] = "resident"
			cd["player_idle_sec"] = 0.0
			resumed.append(String(cid))
	return resumed


func _prepare_wild_specimen(c: Dictionary) -> Dictionary:
	var att: int = int(c.get("attempt_index", 0)) + 1
	c["attempt_index"] = att
	var attempt_seed: int = int(c.get("rng_seed", 1000)) + att * 97
	var ctx: Dictionary = {
		"terrain": String(c.get("terrain", "pond")),
		"weather": String(c.get("weather", "clear")),
		"time": String(c.get("time", "day")),
		"season": String(c.get("season", "spring")),
	}
	var p_ctrl: bool = (String(c.get("controller", "resident")) == "player") or bool(c.get("player_participated", false))
	var bait_b: float = (0.25 if bool(c.get("bait_used", false)) else 0.0) + island_pier_bonus
	var sid: String = generator.roll_species_id(ctx, attempt_seed, p_ctrl, bait_b)
	var spec: Dictionary = generator.generate_fish(sid, attempt_seed + 31, p_ctrl)
	spec["is_wild"] = true
	return spec


func player_reel(cast_id: String) -> Dictionary:
	if not casts.has(cast_id):
		return {"ok": false, "reason": "cast_not_found"}
	var c: Dictionary = casts[cast_id]
	var ph: String = String(c["phase"])
	if ph == "ended":
		return {"ok": false, "reason": "cast_ended"}
	c["player_idle_sec"] = 0.0

	if ph == "biting":
		var b_el: float = float(c.get("bite_elapsed", 0.0))
		var b_win: float = float(c.get("bite_window", BITE_WINDOW_SEC))
		var b_grace: float = float(c.get("bite_grace", BITE_GRACE_SEC))
		if b_el <= b_win + b_grace + 0.0001:
			var within_grace: bool = b_el > b_win
			var spec: Dictionary = c.get("pending_specimen", {}) if c.get("pending_specimen", null) is Dictionary else {}
			if spec.is_empty():
				spec = _prepare_wild_specimen(c)
				c["pending_specimen"] = spec
			var fight_tier: int = clampi(int(spec.get("fight_tier", 1)), 1, 3)
			c["phase"] = "reeling"
			c["phase_elapsed"] = 0.0
			c["reel_duration"] = 0.55 + float(fight_tier) * 0.28
			return {
				"ok": true,
				"result": "hooked",
				"within_grace": within_grace,
				"cast_id": cast_id,
				"cast": c.duplicate(true),
			}
		c["phase"] = "escaped"
		c["phase_elapsed"] = 0.0
		c["last_escape_reason"] = "missed_bite_window"
		c["pending_specimen"] = {}
		return {
			"ok": false,
			"result": "escaped",
			"reason": "missed_bite_window",
			"cast_id": cast_id,
			"cast": c.duplicate(true),
		}

	if ph in ["waiting", "nibbling"]:
		c["phase"] = "escaped"
		c["phase_elapsed"] = 0.0
		c["last_escape_reason"] = "early_reel"
		c["pending_specimen"] = {}
		return {
			"ok": false,
			"result": "escaped",
			"reason": "early_reel",
			"cast_id": cast_id,
			"cast": c.duplicate(true),
		}

	return {"ok": false, "result": "ignored", "reason": "invalid_phase_" + ph, "cast_id": cast_id}


func cancel_cast(cast_id: String, reason: String = "cancelled") -> Dictionary:
	if not casts.has(cast_id):
		return {"ok": false, "reason": "cast_not_found"}
	var c: Dictionary = casts[cast_id]
	c["phase"] = "ended"
	c["end_reason"] = reason
	c["pending_specimen"] = {}
	var actor_key: String = String(c.get("actor_id", "")).to_lower()
	if actor_active_cast.get(actor_key, "") == cast_id:
		actor_active_cast.erase(actor_key)
	return {"ok": true, "cast_id": cast_id, "cast": c.duplicate(true)}


func _finalize_catch(c: Dictionary, encyclopedia, item_ledger, timestamp_unix: int) -> Dictionary:
	# 前置空位检查：满篓/满包时绝不写入图鉴或丢弃渔获！
	var room_chk: Dictionary = _has_storage_room(c, item_ledger)
	if not bool(room_chk.get("ok", false)):
		return {
			"ok": false,
			"reason": String(room_chk.get("reason", "storage_full")),
		}

	var spec: Dictionary = c.get("pending_specimen", {}) if c.get("pending_specimen", null) is Dictionary else {}
	if spec.is_empty():
		spec = _prepare_wild_specimen(c)
	var actor_id: String = String(c.get("actor_id", ""))
	var sc_path: String = String(c.get("scene_path", ""))
	var day_serial: int = int(c.get("day_serial", 1))
	var ts: int = timestamp_unix if timestamp_unix > 0 else int(Time.get_unix_time_from_system())
	var creel_id: String = String(c.get("creel_item_id", "")).strip_edges()
	var dest_kind: String = "creel" if not creel_id.is_empty() else "backpack"

	var item_spec: Dictionary = generator.build_fish_item_spec(spec, actor_id, actor_id, sc_path, day_serial, ts, false)
	var item_id: String = ""
	var persisted_item: Dictionary = item_spec

	if item_ledger != null:
		if not creel_id.is_empty():
			# 经 create_item（临时落入持篓者储物暂存）-> put_in_container 严格走容器校验；失败即 consume_item 回滚
			var creel_holder: String = actor_id
			var root_cr_h: String = String(item_ledger.get_root_holder_id(creel_id)).strip_edges()
			if root_cr_h.to_lower() == "player" and (String(c.get("controller", "")) == "player" or bool(c.get("player_participated", false))):
				creel_holder = "player"
				item_spec["owner_id"] = "player"
			item_spec["location"] = {"kind": "storage", "owner_id": creel_holder}
			var cr_res: Dictionary = item_ledger.create_item(item_spec)
			if not bool(cr_res.get("ok", false)):
				return {"ok": false, "reason": String(cr_res.get("reason", "create_item_failed"))}
			item_id = String(cr_res["item_id"])
			var put_res: Dictionary = item_ledger.put_in_container(item_id, creel_id, creel_holder)
			if not bool(put_res.get("ok", false)):
				item_ledger.consume_item(item_id, creel_holder)
				return {"ok": false, "reason": String(put_res.get("reason", "put_in_creel_failed"))}
			persisted_item = (put_res.get("item", cr_res["item"]) as Dictionary).duplicate(true)
		else:
			var free_s: int = int(room_chk.get("slot_idx", item_ledger.find_free_backpack_slot(actor_id)))
			if free_s < 0:
				return {"ok": false, "reason": "backpack_full"}
			item_spec["location"] = {
				"kind": "backpack",
				"holder_id": actor_id,
				"slot_idx": free_s,
			}
			var cr_bp: Dictionary = item_ledger.create_item(item_spec)
			if not bool(cr_bp.get("ok", false)):
				return {"ok": false, "reason": String(cr_bp.get("reason", "create_item_failed"))}
			item_id = String(cr_bp["item_id"])
			persisted_item = (cr_bp["item"] as Dictionary).duplicate(true)
	else:
		item_id = "item_fish_%s_%d" % [String(spec.get("species_id", "fish")), int(spec.get("seed", 0))]
		persisted_item["item_id"] = item_id

	# 仅在物品真正落入账本（或模拟模式）后，才登记图鉴并经 update_item_state 打保护标记
	var enc_res: Dictionary = {}
	if encyclopedia != null:
		enc_res = encyclopedia.record_catch(spec, actor_id, sc_path, item_id, ts, persisted_item, item_ledger)
		if item_ledger != null:
			var fresh_it: Dictionary = item_ledger.get_item(item_id)
			if not fresh_it.is_empty():
				persisted_item = fresh_it
	elif bool(spec.get("is_rare_variant", false)):
		if item_ledger != null:
			var up_res: Dictionary = item_ledger.update_item_state(item_id, {
				"protected": true,
				"protection_reasons": ["rare_variant"],
			}, actor_id)
			if bool(up_res.get("ok", false)):
				persisted_item = (up_res["item"] as Dictionary).duplicate(true)
		else:
			var st_r: Dictionary = persisted_item["state"]
			st_r["protected"] = true
			st_r["protection_reasons"] = ["rare_variant"]

	if item_ledger != null and not creel_id.is_empty():
		c["creel_count"] = item_ledger.get_container_children(creel_id).size()
	else:
		c["creel_count"] = int(c.get("creel_count", 0)) + 1

	var catch_entry: Dictionary = {
		"ok": true,
		"item_id": item_id,
		"specimen": spec.duplicate(true),
		"item": persisted_item.duplicate(true),
		"encyclopedia": enc_res,
		"destination": dest_kind,
		"timestamp_unix": ts,
	}
	var catches_arr: Array = c.get("catches", [])
	catches_arr.append(catch_entry)
	c["catches"] = catches_arr
	c["pending_specimen"] = {}
	return catch_entry


func tick(dt: float, encyclopedia = null, item_ledger = null, timestamp_unix: int = 0) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if dt <= 0.0:
		return events

	var ids: Array = casts.keys()
	ids.sort()
	for cid_v in ids:
		var cast_id: String = String(cid_v)
		var c: Dictionary = casts[cast_id]
		var ph: String = String(c.get("phase", "ended"))
		if ph == "ended" or ph == "walking_to_shore":
			continue

		c["phase_elapsed"] = float(c.get("phase_elapsed", 0.0)) + dt

		if String(c.get("controller", "resident")) == "player" and ph in ["waiting", "nibbling", "biting"]:
			c["player_idle_sec"] = float(c.get("player_idle_sec", 0.0)) + dt
			if float(c["player_idle_sec"]) >= float(c.get("player_idle_handoff_sec", DEFAULT_PLAYER_IDLE_HANDOFF_SEC)):
				c["controller"] = "resident"
				c["player_idle_sec"] = 0.0
				events.append({"event": "control_resumed_by_resident", "cast_id": cast_id, "actor_id": String(c["actor_id"]), "phase": ph})

		match ph:
			"casting":
				if float(c["phase_elapsed"]) >= CAST_ANIM_SEC:
					c["phase"] = "waiting"
					c["phase_elapsed"] = 0.0
					events.append({"event": "phase_changed", "cast_id": cast_id, "phase": "waiting"})
			"waiting":
				if float(c["phase_elapsed"]) >= float(c.get("wait_sec", 2.0)):
					c["phase"] = "nibbling"
					c["phase_elapsed"] = 0.0
					c["nibbles_done"] = 0
					events.append({"event": "phase_changed", "cast_id": cast_id, "phase": "nibbling"})
			"nibbling":
				var nib_s: float = float(c.get("nibble_sec", 0.55))
				if float(c["phase_elapsed"]) >= nib_s:
					c["phase_elapsed"] = 0.0
					c["nibbles_done"] = int(c.get("nibbles_done", 0)) + 1
					if int(c["nibbles_done"]) >= int(c.get("nibbles_target", 2)):
						c["pending_specimen"] = _prepare_wild_specimen(c)
						c["phase"] = "biting"
						c["bite_elapsed"] = 0.0
						events.append({"event": "bite_started", "cast_id": cast_id, "phase": "biting", "specimen": (c["pending_specimen"] as Dictionary).duplicate(true)})
					else:
						events.append({"event": "nibble", "cast_id": cast_id, "nibble_index": int(c["nibbles_done"])})
			"biting":
				c["bite_elapsed"] = float(c.get("bite_elapsed", 0.0)) + dt
				var b_el: float = float(c["bite_elapsed"])
				var b_lim: float = float(c.get("bite_window", BITE_WINDOW_SEC)) + float(c.get("bite_grace", BITE_GRACE_SEC))
				if String(c.get("controller", "resident")) == "resident":
					if b_el >= float(c.get("resident_react_sec", 0.45)):
						var spec_r: Dictionary = c.get("pending_specimen", {}) if c.get("pending_specimen", null) is Dictionary else {}
						var tier_r: int = clampi(int(spec_r.get("fight_tier", 1)), 1, 3)
						c["phase"] = "reeling"
						c["phase_elapsed"] = 0.0
						c["reel_duration"] = 0.55 + float(tier_r) * 0.28
						events.append({"event": "resident_hooked", "cast_id": cast_id, "phase": "reeling"})
				elif b_el > b_lim:
					c["phase"] = "escaped"
					c["phase_elapsed"] = 0.0
					c["last_escape_reason"] = "missed_bite_window"
					c["pending_specimen"] = {}
					events.append({"event": "escaped", "cast_id": cast_id, "reason": "missed_bite_window"})
			"reeling":
				if float(c["phase_elapsed"]) >= float(c.get("reel_duration", 0.8)):
					var catch_entry: Dictionary = _finalize_catch(c, encyclopedia, item_ledger, timestamp_unix)
					if not bool(catch_entry.get("ok", false)):
						var fail_r: String = String(catch_entry.get("reason", "storage_full"))
						c["phase"] = "ended"
						c["end_reason"] = fail_r
						c["pending_specimen"] = {}
						var akey_f: String = String(c["actor_id"]).to_lower()
						if actor_active_cast.get(akey_f, "") == cast_id:
							actor_active_cast.erase(akey_f)
						events.append({"event": "fishing_ended", "cast_id": cast_id, "reason": fail_r, "catch_blocked": true})
						continue
					c["phase"] = "landed"
					c["phase_elapsed"] = 0.0
					events.append({"event": "landed", "cast_id": cast_id, "actor_id": String(c["actor_id"]), "catch": catch_entry})
					var room_after: Dictionary = _has_storage_room(c, item_ledger)
					if not bool(room_after.get("ok", false)):
						c["phase"] = "ended"
						c["end_reason"] = String(room_after.get("reason", "creel_full"))
						var akey: String = String(c["actor_id"]).to_lower()
						if actor_active_cast.get(akey, "") == cast_id:
							actor_active_cast.erase(akey)
						events.append({"event": "fishing_ended", "cast_id": cast_id, "reason": String(c["end_reason"])})
			"landed":
				if float(c["phase_elapsed"]) >= LANDED_HOLD_SEC:
					if bool(c.get("auto_continue", true)):
						var room_next: Dictionary = _has_storage_room(c, item_ledger)
						if bool(room_next.get("ok", false)):
							c["phase"] = "waiting"
							c["phase_elapsed"] = 0.0
							events.append({"event": "phase_changed", "cast_id": cast_id, "phase": "waiting"})
						else:
							c["phase"] = "ended"
							c["end_reason"] = String(room_next.get("reason", "creel_full"))
							var akey2: String = String(c["actor_id"]).to_lower()
							if actor_active_cast.get(akey2, "") == cast_id:
								actor_active_cast.erase(akey2)
							events.append({"event": "fishing_ended", "cast_id": cast_id, "reason": String(c["end_reason"])})
					else:
						c["phase"] = "ended"
						c["end_reason"] = "single_catch_complete"
						var akey3: String = String(c["actor_id"]).to_lower()
						if actor_active_cast.get(akey3, "") == cast_id:
							actor_active_cast.erase(akey3)
						events.append({"event": "fishing_ended", "cast_id": cast_id, "reason": "single_catch_complete"})
			"escaped":
				if float(c["phase_elapsed"]) >= ESCAPE_RECOVER_SEC:
					c["phase"] = "waiting"
					c["phase_elapsed"] = 0.0
					events.append({"event": "returned_to_waiting", "cast_id": cast_id, "phase": "waiting"})
	return events


# ==============================================================================
# 放养鱼（Stocked Pond Fish）：与野鱼隔离，支持主动捞回与地形改造迁移/收回/撤销恢复
# ==============================================================================

func stock_fish(
	item_id: String,
	owner_id: String,
	scene_path: String,
	water_cell: Vector2i,
	specimen: Dictionary,
	terrain_grid = null
) -> Dictionary:
	var iid: String = item_id.strip_edges()
	if iid.is_empty():
		return {"ok": false, "reason": "invalid_item_id"}
	if stocked_fish.has(iid):
		return {"ok": false, "reason": "already_stocked"}
	if terrain_grid != null and not terrain_grid.is_water(water_cell.x, water_cell.y):
		return {"ok": false, "reason": "target_not_water"}

	recalled_stocked_storage.erase(iid)
	var entry: Dictionary = {
		"item_id": iid,
		"owner_id": owner_id.strip_edges(),
		"scene_path": scene_path.strip_edges(),
		"water_cell": water_cell,
		"original_cell": water_cell,
		"specimen": specimen.duplicate(true),
		"can_catch_by_rod": false,
	}
	stocked_fish[iid] = entry
	return {"ok": true, "stocked": entry.duplicate(true)}


func is_stocked_fish(item_id: String) -> bool:
	return stocked_fish.has(item_id)


func can_rod_catch_item(item_id: String) -> bool:
	return not stocked_fish.has(item_id)


func scoop_stocked_fish(item_id: String, actor_id: String) -> Dictionary:
	var iid: String = item_id.strip_edges()
	if not stocked_fish.has(iid):
		return {"ok": false, "reason": "stocked_fish_not_found"}
	var entry: Dictionary = stocked_fish[iid]
	var owner_id: String = String(entry.get("owner_id", "")).strip_edges().to_lower()
	var clean_actor: String = actor_id.strip_edges().to_lower()
	if not owner_id.is_empty() and clean_actor != "player" and clean_actor != owner_id:
		return {"ok": false, "reason": "owner_permission_required"}
	stocked_fish.erase(iid)
	return {"ok": true, "item_id": iid, "entry": entry.duplicate(true)}


func get_stocked_fish_in_scene(scene_path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys: Array = stocked_fish.keys()
	keys.sort()
	for k in keys:
		var entry: Dictionary = stocked_fish[k]
		if String(entry.get("scene_path", "")) == scene_path:
			out.append(entry.duplicate(true))
	return out


func get_recalled_stocked_for_owner(owner_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var want: String = owner_id.strip_edges().to_lower()
	var keys: Array = recalled_stocked_storage.keys()
	keys.sort()
	for k in keys:
		var entry: Dictionary = recalled_stocked_storage[k]
		if want.is_empty() or String(entry.get("owner_id", "")).to_lower() == want:
			out.append(entry.duplicate(true))
	return out


func capture_stocked_snapshot(scene_path: String) -> Dictionary:
	var snap_stocked: Dictionary = {}
	for k in stocked_fish.keys():
		var e: Dictionary = stocked_fish[k]
		if String(e.get("scene_path", "")) == scene_path:
			snap_stocked[k] = e.duplicate(true)
	var snap_recalled: Dictionary = {}
	for k in recalled_stocked_storage.keys():
		var r: Dictionary = recalled_stocked_storage[k]
		if String(r.get("scene_path", "")) == scene_path:
			snap_recalled[k] = r.duplicate(true)
	return {
		"scene_path": scene_path,
		"stocked_fish": snap_stocked,
		"recalled_stocked_storage": snap_recalled,
	}


func restore_stocked_snapshot(snapshot: Dictionary) -> Dictionary:
	var sc_path: String = String(snapshot.get("scene_path", "")).strip_edges()
	if sc_path.is_empty():
		return {"ok": false, "reason": "invalid_snapshot"}
	for k in stocked_fish.keys().duplicate():
		if String((stocked_fish[k] as Dictionary).get("scene_path", "")) == sc_path:
			stocked_fish.erase(k)
	for k in recalled_stocked_storage.keys().duplicate():
		if String((recalled_stocked_storage[k] as Dictionary).get("scene_path", "")) == sc_path:
			recalled_stocked_storage.erase(k)

	var snap_s: Dictionary = snapshot.get("stocked_fish", {}) if snapshot.get("stocked_fish", null) is Dictionary else {}
	for k in snap_s.keys():
		var e: Dictionary = (snap_s[k] as Dictionary).duplicate(true)
		e["water_cell"] = _parse_vec2i(e.get("water_cell", Vector2i.ZERO))
		e["original_cell"] = _parse_vec2i(e.get("original_cell", e["water_cell"]))
		stocked_fish[String(k)] = e

	var snap_r: Dictionary = snapshot.get("recalled_stocked_storage", {}) if snapshot.get("recalled_stocked_storage", null) is Dictionary else {}
	for k in snap_r.keys():
		var r: Dictionary = (snap_r[k] as Dictionary).duplicate(true)
		r["water_cell"] = _parse_vec2i(r.get("water_cell", Vector2i.ZERO))
		r["original_cell"] = _parse_vec2i(r.get("original_cell", r["water_cell"]))
		recalled_stocked_storage[String(k)] = r

	return {
		"ok": true,
		"restored_in_water": snap_s.size(),
		"restored_in_storage": snap_r.size(),
	}


static func _collect_water_cell_set(water_source) -> Dictionary:
	var cell_set: Dictionary = {}
	if water_source is Array:
		for cv in (water_source as Array):
			var c: Vector2i = _parse_vec2i(cv)
			cell_set[_vec2i_key(c)] = c
		return cell_set
	if water_source != null and water_source.has_method("is_water"):
		var cols_n: int = int(water_source.cols)
		var rows_n: int = int(water_source.rows)
		for cz in range(rows_n):
			for cx in range(cols_n):
				if water_source.is_water(cx, cz):
					var c2: Vector2i = Vector2i(cx, cz)
					cell_set[_vec2i_key(c2)] = c2
	return cell_set


func reconcile_stocked_fish_with_terrain(
	scene_path: String,
	water_source,
	previous_water_source = null,
	max_migrate_dist: int = 4
) -> Dictionary:
	var new_water: Dictionary = _collect_water_cell_set(water_source)
	var prev_water: Dictionary = _collect_water_cell_set(previous_water_source) if previous_water_source != null else {}

	var stayed: Array[String] = []
	var relocated: Array[Dictionary] = []
	var recalled: Array[Dictionary] = []

	var keys: Array = stocked_fish.keys()
	keys.sort()
	for k_v in keys:
		var iid: String = String(k_v)
		var entry: Dictionary = stocked_fish[iid]
		if String(entry.get("scene_path", "")) != scene_path:
			continue
		var cur_cell: Vector2i = _parse_vec2i(entry.get("water_cell", Vector2i.ZERO))
		if new_water.has(_vec2i_key(cur_cell)):
			stayed.append(iid)
			continue

		var target_cell: Vector2i = Vector2i(-999999, -999999)
		if not prev_water.is_empty():
			var visited: Dictionary = {_vec2i_key(cur_cell): true}
			var queue: Array[Vector2i] = [cur_cell]
			var q_idx: int = 0
			while q_idx < queue.size():
				var node_c: Vector2i = queue[q_idx]
				q_idx += 1
				if new_water.has(_vec2i_key(node_c)):
					target_cell = node_c
					break
				for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nb: Vector2i = node_c + off
					var nb_k: String = _vec2i_key(nb)
					if visited.has(nb_k):
						continue
					if prev_water.has(nb_k) or new_water.has(nb_k):
						visited[nb_k] = true
						queue.append(nb)
		else:
			var best_dist: int = max_migrate_dist + 1
			for wk in new_water.keys():
				var wc: Vector2i = new_water[wk]
				var dist: int = absi(wc.x - cur_cell.x) + absi(wc.y - cur_cell.y)
				if dist < best_dist:
					best_dist = dist
					target_cell = wc

		if target_cell.x != -999999:
			entry["water_cell"] = target_cell
			relocated.append({"item_id": iid, "from": cur_cell, "to": target_cell})
		else:
			var rec_copy: Dictionary = entry.duplicate(true)
			rec_copy["recalled_from_cell"] = cur_cell
			rec_copy["storage_owner_id"] = String(entry.get("owner_id", ""))
			recalled_stocked_storage[iid] = rec_copy
			stocked_fish.erase(iid)
			recalled.append({"item_id": iid, "owner_id": String(entry.get("owner_id", "")), "from": cur_cell})

	return {
		"ok": true,
		"stayed": stayed,
		"relocated": relocated,
		"recalled": recalled,
	}


func export_state() -> Dictionary:
	var ser_stocked: Dictionary = {}
	for k in stocked_fish.keys():
		var e: Dictionary = (stocked_fish[k] as Dictionary).duplicate(true)
		var wc: Vector2i = _parse_vec2i(e.get("water_cell", Vector2i.ZERO))
		var oc: Vector2i = _parse_vec2i(e.get("original_cell", wc))
		e["water_cell"] = [wc.x, wc.y]
		e["original_cell"] = [oc.x, oc.y]
		ser_stocked[k] = e
	var ser_recalled: Dictionary = {}
	for k in recalled_stocked_storage.keys():
		var r: Dictionary = (recalled_stocked_storage[k] as Dictionary).duplicate(true)
		var rwc: Vector2i = _parse_vec2i(r.get("water_cell", Vector2i.ZERO))
		var roc: Vector2i = _parse_vec2i(r.get("original_cell", rwc))
		r["water_cell"] = [rwc.x, rwc.y]
		r["original_cell"] = [roc.x, roc.y]
		if r.has("recalled_from_cell"):
			var rfc: Vector2i = _parse_vec2i(r["recalled_from_cell"])
			r["recalled_from_cell"] = [rfc.x, rfc.y]
		ser_recalled[k] = r
	var ser_casts: Dictionary = {}
	for cid in casts.keys():
		var cd: Dictionary = (casts[cid] as Dictionary).duplicate(true)
		var cwc: Vector2i = _parse_vec2i(cd.get("water_cell", Vector2i.ZERO))
		var csp: Vector3 = _parse_vec3(cd.get("shore_pos", Vector3.ZERO))
		cd["water_cell"] = [cwc.x, cwc.y]
		cd["shore_pos"] = [csp.x, csp.y, csp.z]
		ser_casts[cid] = cd
	return {
		"schema": "mai_valley_fishing_v1",
		"stocked_fish": ser_stocked,
		"recalled_stocked_storage": ser_recalled,
		"casts": ser_casts,
		"actor_active_cast": actor_active_cast.duplicate(true),
		"cast_seq": _cast_seq,
		"fish_seed_seq": _fish_seed_seq,
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	_cast_seq = maxi(0, int(raw.get("cast_seq", 0)))
	_fish_seed_seq = maxi(1000, int(raw.get("fish_seed_seq", 1000)))
	var raw_s: Variant = raw.get("stocked_fish", {})
	if raw_s is Dictionary:
		for k in (raw_s as Dictionary).keys():
			var ev: Variant = (raw_s as Dictionary)[k]
			if ev is Dictionary:
				var e: Dictionary = (ev as Dictionary).duplicate(true)
				e["water_cell"] = _parse_vec2i(e.get("water_cell", Vector2i.ZERO))
				e["original_cell"] = _parse_vec2i(e.get("original_cell", e["water_cell"]))
				stocked_fish[String(k)] = e
	var raw_r: Variant = raw.get("recalled_stocked_storage", {})
	if raw_r is Dictionary:
		for k in (raw_r as Dictionary).keys():
			var rv: Variant = (raw_r as Dictionary)[k]
			if rv is Dictionary:
				var r: Dictionary = (rv as Dictionary).duplicate(true)
				r["water_cell"] = _parse_vec2i(r.get("water_cell", Vector2i.ZERO))
				r["original_cell"] = _parse_vec2i(r.get("original_cell", r["water_cell"]))
				if r.has("recalled_from_cell"):
					r["recalled_from_cell"] = _parse_vec2i(r["recalled_from_cell"])
				recalled_stocked_storage[String(k)] = r
	var raw_c: Variant = raw.get("casts", {})
	if raw_c is Dictionary:
		for cid in (raw_c as Dictionary).keys():
			var cv: Variant = (raw_c as Dictionary)[cid]
			if cv is Dictionary:
				var cd: Dictionary = (cv as Dictionary).duplicate(true)
				cd["water_cell"] = _parse_vec2i(cd.get("water_cell", Vector2i.ZERO))
				cd["shore_pos"] = _parse_vec3(cd.get("shore_pos", Vector3.ZERO))
				casts[String(cid)] = cd
	var raw_ac: Variant = raw.get("actor_active_cast", {})
	if raw_ac is Dictionary:
		for ak in (raw_ac as Dictionary).keys():
			actor_active_cast[String(ak)] = String((raw_ac as Dictionary)[ak])
