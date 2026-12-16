extends RefCounted
## Mai Valley · 岛屿合住与家庭居住服务（preload 安全，不依赖全局 class_name）
## 管理：
##   - residents_on_island: Array[String]（岛上常住居民列表，邀请第 2..N 位居民绝不覆盖或删除既有居民）
##   - follow_resident_id: String（默认主角 / 镜头跟随目标）
##   - 房间归属与门锁权限（private / household / public），进门权限与屋内物品使用权限严格分离

const VALID_ROOM_SCOPES: PackedStringArray = ["private", "household", "public"]

var residents_on_island: Array[String] = []
var follow_resident_id: String = ""
var resident_homes: Dictionary = {} # cid -> {char_id, home_scene, current_scene, joined_day, invited_by}
var rooms: Dictionary = {} # room_id -> room dict


func clear() -> void:
	residents_on_island.clear()
	follow_resident_id = ""
	resident_homes.clear()
	rooms.clear()


func has_resident(cid: String) -> bool:
	var want: String = cid.strip_edges().to_lower()
	for r in residents_on_island:
		if r.to_lower() == want:
			return true
	return false


func get_residents_on_island() -> Array[String]:
	return residents_on_island.duplicate()


func initialize_protagonist(
	cid: String,
	home_scene: String = "res://starter_world/02_starter_cottage.json",
	day_serial: int = 1
) -> Dictionary:
	var clean_id: String = cid.strip_edges()
	if clean_id.is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	if not has_resident(clean_id):
		residents_on_island.append(clean_id)
	if follow_resident_id.is_empty():
		follow_resident_id = clean_id
	if not resident_homes.has(clean_id):
		resident_homes[clean_id] = {
			"char_id": clean_id,
			"home_scene": home_scene.strip_edges(),
			"current_scene": home_scene.strip_edges(),
			"joined_day": day_serial,
			"invited_by": "protagonist",
		}
	return {
		"ok": true,
		"char_id": clean_id,
		"follow_resident_id": follow_resident_id,
		"residents_on_island": residents_on_island.duplicate(),
	}


func invite_resident(
	cid: String,
	target_scene: String = "res://starter_world/01_starter_island.json",
	day_serial: int = 1,
	invited_by: String = "player",
	world_session = null
) -> Dictionary:
	var clean_id: String = cid.strip_edges()
	if clean_id.is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	if has_resident(clean_id):
		return {
			"ok": false,
			"reason": "already_on_island",
			"residents_on_island": residents_on_island.duplicate(),
		}

	var clean_scene: String = target_scene.strip_edges()
	if clean_scene.is_empty():
		clean_scene = "res://starter_world/01_starter_island.json"

	# 仅追加新居民，绝不删除、覆盖或替换第 1 位或任何已有居民！
	residents_on_island.append(clean_id)
	if follow_resident_id.is_empty():
		follow_resident_id = clean_id

	var home_rec: Dictionary = {
		"char_id": clean_id,
		"home_scene": clean_scene,
		"current_scene": clean_scene,
		"joined_day": day_serial,
		"invited_by": invited_by.strip_edges(),
	}
	resident_homes[clean_id] = home_rec

	# 若传入 world_session，只追加新居民记录，严禁改动已有居民位置
	if world_session != null:
		if not world_session.residents.has(clean_id):
			world_session.residents[clean_id] = {
				"scene_path": clean_scene,
				"transferred": true,
			}

	return {
		"ok": true,
		"char_id": clean_id,
		"target_scene": clean_scene,
		"resident_count": residents_on_island.size(),
		"follow_resident_id": follow_resident_id,
		"residents_on_island": residents_on_island.duplicate(),
	}


func remove_resident(cid: String, allow_empty: bool = false) -> Dictionary:
	var clean_id: String = cid.strip_edges()
	if not has_resident(clean_id):
		return {"ok": false, "reason": "resident_not_on_island"}
	if residents_on_island.size() <= 1 and not allow_empty:
		return {"ok": false, "reason": "cannot_remove_last_resident"}
	for i in range(residents_on_island.size() - 1, -1, -1):
		if residents_on_island[i].to_lower() == clean_id.to_lower():
			residents_on_island.remove_at(i)
	resident_homes.erase(clean_id)
	if follow_resident_id.to_lower() == clean_id.to_lower():
		follow_resident_id = residents_on_island[0] if not residents_on_island.is_empty() else ""
	return {
		"ok": true,
		"removed": clean_id,
		"follow_resident_id": follow_resident_id,
		"residents_on_island": residents_on_island.duplicate(),
	}


func set_follow_resident(cid: String) -> Dictionary:
	var clean_id: String = cid.strip_edges()
	if not has_resident(clean_id):
		return {"ok": false, "reason": "resident_not_on_island"}
	for r in residents_on_island:
		if r.to_lower() == clean_id.to_lower():
			follow_resident_id = r
			break
	return {"ok": true, "follow_resident_id": follow_resident_id}


func are_housemates(cid_a: String, cid_b: String) -> bool:
	var a: String = cid_a.strip_edges()
	var b: String = cid_b.strip_edges()
	if a.is_empty() or b.is_empty() or a.to_lower() == b.to_lower():
		return false
	return has_resident(a) and has_resident(b)


func configure_room(
	room_id: String,
	scene_path: String,
	owner_scope: String = "household",
	owner_ids: Array[String] = [],
	locked: bool = false,
	title: String = ""
) -> Dictionary:
	var rid: String = room_id.strip_edges()
	if rid.is_empty():
		return {"ok": false, "reason": "invalid_room_id"}
	var scope: String = owner_scope.strip_edges().to_lower()
	if not (scope in VALID_ROOM_SCOPES):
		return {"ok": false, "reason": "invalid_room_scope"}

	var clean_owners: Array[String] = []
	for oid in owner_ids:
		var co: String = oid.strip_edges()
		if not co.is_empty() and not clean_owners.has(co):
			clean_owners.append(co)

	var room_d: Dictionary = {
		"room_id": rid,
		"scene_path": scene_path.strip_edges(),
		"title": title.strip_edges() if not title.strip_edges().is_empty() else rid,
		"owner_scope": scope,
		"owner_ids": clean_owners,
		"locked": locked,
		"allowed_visitors": [],
	}
	rooms[rid] = room_d
	return {"ok": true, "room": room_d.duplicate(true)}


func get_room(room_id: String) -> Dictionary:
	if rooms.has(room_id):
		return (rooms[room_id] as Dictionary).duplicate(true)
	return {}


static func _id_in_array(arr: Array, target: String) -> bool:
	var want: String = target.strip_edges().to_lower()
	for v in arr:
		if String(v).strip_edges().to_lower() == want:
			return true
	return false


func set_room_ownership(room_id: String, owner_scope: String, owner_ids: Array[String]) -> Dictionary:
	if not rooms.has(room_id):
		return {"ok": false, "reason": "room_not_found"}
	var scope: String = owner_scope.strip_edges().to_lower()
	if not (scope in VALID_ROOM_SCOPES):
		return {"ok": false, "reason": "invalid_room_scope"}
	var r: Dictionary = rooms[room_id]
	var clean_owners: Array[String] = []
	for oid in owner_ids:
		var co: String = oid.strip_edges()
		if not co.is_empty() and not clean_owners.has(co):
			clean_owners.append(co)
	r["owner_scope"] = scope
	r["owner_ids"] = clean_owners
	return {"ok": true, "room": r.duplicate(true)}


func set_room_lock(room_id: String, actor_id: String, locked: bool) -> Dictionary:
	if not rooms.has(room_id):
		return {"ok": false, "reason": "room_not_found"}
	var r: Dictionary = rooms[room_id]
	var clean_actor: String = actor_id.strip_edges()
	var is_player: bool = clean_actor.to_lower() == "player"
	var scope: String = String(r.get("owner_scope", "household"))
	var owners: Array = r.get("owner_ids", [])

	var can_lock: bool = is_player
	if not can_lock:
		if _id_in_array(owners, clean_actor):
			can_lock = true
		elif scope == "household" and has_resident(clean_actor):
			can_lock = true
	if not can_lock:
		return {"ok": false, "reason": "room_owner_required"}

	r["locked"] = locked
	return {"ok": true, "room_id": room_id, "locked": locked, "room": r.duplicate(true)}


func grant_room_visitor(room_id: String, actor_id: String, visitor_id: String) -> Dictionary:
	if not rooms.has(room_id):
		return {"ok": false, "reason": "room_not_found"}
	var r: Dictionary = rooms[room_id]
	var clean_actor: String = actor_id.strip_edges()
	var owners: Array = r.get("owner_ids", [])
	if clean_actor.to_lower() != "player" and not _id_in_array(owners, clean_actor):
		return {"ok": false, "reason": "room_owner_required"}
	var vis: Array = r.get("allowed_visitors", [])
	var clean_v: String = visitor_id.strip_edges()
	if not clean_v.is_empty() and not _id_in_array(vis, clean_v):
		vis.append(clean_v)
	r["allowed_visitors"] = vis
	return {"ok": true, "room": r.duplicate(true)}


func can_enter_room(room_id: String, actor_id: String) -> Dictionary:
	if not rooms.has(room_id):
		return {"ok": false, "reason": "room_not_found"}
	var r: Dictionary = rooms[room_id]
	var clean_actor: String = actor_id.strip_edges()
	if clean_actor.to_lower() == "player":
		return {"ok": true, "reason": "player_allowed"}

	# 住宅和房间默认自由进出，仅在主人上锁时限制进入
	if not bool(r.get("locked", false)):
		return {"ok": true, "reason": "unlocked"}

	var scope: String = String(r.get("owner_scope", "household"))
	var owners: Array = r.get("owner_ids", [])
	var visitors: Array = r.get("allowed_visitors", [])

	if _id_in_array(owners, clean_actor) or _id_in_array(visitors, clean_actor):
		return {"ok": true, "reason": "authorized_keyholder"}
	if scope == "public":
		return {"ok": true, "reason": "public_room"}
	if scope == "household" and has_resident(clean_actor):
		return {"ok": true, "reason": "household_member"}
	return {"ok": false, "reason": "room_locked"}


func can_use_room_item(
	room_id: String,
	item_owner_scope: String,
	item_owner_id: String,
	actor_id: String,
	is_consumptive_or_take: bool = true,
	owner_online: bool = true
) -> Dictionary:
	# 进门权限与屋内物品使用权限分别判断（基础玩法 §7 & §13）
	var entry_chk: Dictionary = can_enter_room(room_id, actor_id)
	if not bool(entry_chk.get("ok", false)):
		return {"ok": false, "reason": String(entry_chk.get("reason", "room_locked"))}

	var clean_actor: String = actor_id.strip_edges().to_lower()
	if clean_actor == "player":
		return {"ok": true, "reason": "player_allowed"}
	var i_scope: String = item_owner_scope.strip_edges().to_lower()
	if i_scope == "public":
		return {"ok": true, "reason": "public_item"}
	if i_scope == "household":
		if has_resident(actor_id):
			return {"ok": true, "reason": "household_shared"}
		return {"ok": false, "reason": "household_member_required"}

	# private 物品
	var clean_owner: String = item_owner_id.strip_edges().to_lower()
	if clean_owner.is_empty() or clean_owner == clean_actor:
		return {"ok": true, "reason": "owner"}
	if not is_consumptive_or_take:
		return {"ok": true, "reason": "casual_non_consumptive_use"}
	if not owner_online:
		return {"ok": false, "reason": "owner_offline"}
	return {"ok": false, "reason": "owner_consent_required"}


func export_state() -> Dictionary:
	return {
		"schema": "mai_valley_household_v1",
		"residents_on_island": residents_on_island.duplicate(),
		"follow_resident_id": follow_resident_id,
		"resident_homes": resident_homes.duplicate(true),
		"rooms": rooms.duplicate(true),
	}


func import_state(raw: Dictionary) -> void:
	clear()
	if raw.is_empty():
		return
	var raw_res: Variant = raw.get("residents_on_island", [])
	if raw_res is Array:
		for rv in (raw_res as Array):
			var rs: String = String(rv).strip_edges()
			if not rs.is_empty() and not has_resident(rs):
				residents_on_island.append(rs)
	follow_resident_id = String(raw.get("follow_resident_id", "")).strip_edges()
	if not follow_resident_id.is_empty() and not has_resident(follow_resident_id):
		follow_resident_id = residents_on_island[0] if not residents_on_island.is_empty() else ""
	if raw.get("resident_homes", null) is Dictionary:
		resident_homes = (raw["resident_homes"] as Dictionary).duplicate(true)
	if raw.get("rooms", null) is Dictionary:
		rooms = (raw["rooms"] as Dictionary).duplicate(true)
