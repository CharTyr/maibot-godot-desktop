extends RefCounted
## Mai Valley · 岛屿合住与家庭居住服务（preload 安全，不依赖全局 class_name）
## 管理：
##   - residents_on_island: Array[String]（岛上常住居民列表，邀请第 2..N 位居民绝不覆盖或删除既有居民）
##   - follow_resident_id: String（默认主角 / 镜头跟随目标）
##   - 房间归属与门锁权限（private / household / public），进门权限与屋内物品使用权限严格分离
##   - 邀请/移除居民支持通过 world_session.commit_gameplay_op 事务回调原子落盘，
##     移除成员时同步清理座位占用、归还借出物、迁转归属物品并结算钱包余额。

const ItemPolicyScript = preload("res://scripts/valley_item_policy.gd")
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


func replace_resident_id(old_cid: String, new_cid: String, scene_path: String = "") -> void:
	var o_clean := old_cid.strip_edges()
	var n_clean := new_cid.strip_edges()
	if n_clean.is_empty() or o_clean == n_clean:
		return
	var replaced := false
	for idx in range(residents_on_island.size()):
		if residents_on_island[idx].to_lower() == o_clean.to_lower():
			residents_on_island[idx] = n_clean
			replaced = true
			break
	if not replaced and not has_resident(n_clean):
		residents_on_island.append(n_clean)
	if follow_resident_id.to_lower() == o_clean.to_lower() or follow_resident_id.is_empty():
		follow_resident_id = n_clean
	var prev_home: Dictionary = {}
	for hk in resident_homes.keys():
		if String(hk).to_lower() == o_clean.to_lower():
			prev_home = (resident_homes[hk] as Dictionary).duplicate(true)
			resident_homes.erase(hk)
			break
	prev_home["char_id"] = n_clean
	if not scene_path.is_empty():
		prev_home["current_scene"] = scene_path
		if not prev_home.has("home_scene"):
			prev_home["home_scene"] = scene_path
	resident_homes[n_clean] = prev_home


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
	world_session = null,
	scene_loader = null,
	solar_hour: float = 10.5,
	economy = null,
	character_registry = null
) -> Dictionary:
	var clean_id: String = cid.strip_edges()
	if clean_id.is_empty():
		return {"ok": false, "reason": "invalid_resident_id"}
	var reg = character_registry
	if reg == null and scene_loader != null and scene_loader.get("character_registry") != null:
		reg = scene_loader.get("character_registry")
	if reg != null and reg.has_method("has_character") and not bool(reg.call("has_character", clean_id)):
		return {"ok": false, "reason": "unknown_character"}
	if has_resident(clean_id):
		return {
			"ok": false,
			"reason": "already_on_island",
			"residents_on_island": residents_on_island.duplicate(),
		}

	var clean_scene: String = target_scene.strip_edges()
	if clean_scene.is_empty():
		clean_scene = "res://starter_world/01_starter_island.json"

	var do_invite := func() -> Dictionary:
		# 仅追加新居民，绝不删除、覆盖或替换第 1 位或任何已有居民！
		residents_on_island.append(clean_id)
		if follow_resident_id.is_empty():
			follow_resident_id = clean_id
		resident_homes[clean_id] = {
			"char_id": clean_id,
			"home_scene": clean_scene,
			"current_scene": clean_scene,
			"joined_day": day_serial,
			"invited_by": invited_by.strip_edges(),
		}
		if world_session != null and not world_session.residents.has(clean_id):
			world_session.residents[clean_id] = {
				"scene_path": clean_scene,
				"transferred": true,
			}
		if economy != null:
			economy.ensure_wallet(clean_id)
		return {
			"ok": true,
			"char_id": clean_id,
			"target_scene": clean_scene,
			"resident_count": residents_on_island.size(),
			"follow_resident_id": follow_resident_id,
			"residents_on_island": residents_on_island.duplicate(),
		}

	if world_session != null and world_session.has_method("commit_gameplay_op"):
		var hh_snap: Dictionary = export_state()
		var econ_snap: Dictionary = economy.export_state() if economy != null else {}
		var tx_res: Dictionary = world_session.commit_gameplay_op(scene_loader, solar_hour, do_invite)
		if not bool(tx_res.get("ok", false)):
			import_state(hh_snap)
			if economy != null:
				economy.import_state(econ_snap)
		return tx_res

	return do_invite.call()


func _settle_departing_resident_items(
	cid: String,
	settle_target: String,
	item_ledger
) -> Dictionary:
	var moved_ids: Array[String] = []
	var returned_loans: Array[String] = []
	if item_ledger == null:
		return {"ok": true, "moved_ids": moved_ids, "returned_loans": returned_loans}

	var cid_l: String = cid.strip_edges().to_lower()
	# 1. 先归还所有借入物（含嵌套容器内借入物）给原主人
	var policy = ItemPolicyScript.new()
	var recall_res: Dictionary = policy.recall_all_cross_island_loans(item_ledger, cid)
	if recall_res.get("returned_item_ids", null) is Array:
		for rid_v in (recall_res["returned_item_ids"] as Array):
			returned_loans.append(String(rid_v))

	# 2. 把该居民持有容器内的子物品逐层取出到个人储物，便于干净迁转
	var safety_rounds: int = 0
	while safety_rounds < 8:
		safety_rounds += 1
		var extracted_any: bool = false
		var all_items: Array[Dictionary] = item_ledger.list_items({})
		for it in all_items:
			var iid: String = String(it.get("item_id", ""))
			var loc: Dictionary = it.get("location", {}) if it.get("location", null) is Dictionary else {}
			if String(loc.get("kind", "")) != "container":
				continue
			if String(item_ledger.get_root_holder_id(iid)).strip_edges().to_lower() != cid_l:
				continue
			if not item_ledger.get_container_children(iid).is_empty():
				continue
			var tk: Dictionary = item_ledger.take_from_container(iid, {"kind": "storage", "owner_id": cid}, cid)
			if bool(tk.get("ok", false)):
				extracted_any = true
		if not extracted_any:
			break

	# 3. 迁转该居民剩余归属/持有物品（背包、手持、个人储物）至 settle_target 的 storage（走 consume_item + create_item，绝不直写 items！）
	var remaining: Array[Dictionary] = item_ledger.list_items({})
	for it2 in remaining:
		var iid2: String = String(it2.get("item_id", ""))
		var loc2: Dictionary = it2.get("location", {}) if it2.get("location", null) is Dictionary else {}
		var lkind: String = String(loc2.get("kind", ""))
		if lkind == "listed":
			continue
		var is_possessed_by_cid: bool = String(item_ledger.get_root_holder_id(iid2)).strip_edges().to_lower() == cid_l
		var is_owned_by_cid: bool = String(it2.get("owner_id", "")).strip_edges().to_lower() == cid_l
		if not is_possessed_by_cid and not (is_owned_by_cid and lkind == "storage"):
			continue
		if not item_ledger.get_container_children(iid2).is_empty() or not item_ledger.get_surface_carried_items(iid2).is_empty():
			continue

		var cons: Dictionary = item_ledger.consume_item(iid2, cid)
		if not bool(cons.get("ok", false)):
			cons = item_ledger.consume_item(iid2, "")
		if not bool(cons.get("ok", false)):
			return {"ok": false, "reason": String(cons.get("reason", "settle_consume_failed")), "item_id": iid2}

		var migrated: Dictionary = (cons["item"] as Dictionary).duplicate(true)
		migrated["owner_id"] = settle_target
		migrated["location"] = {"kind": "storage", "owner_id": settle_target}
		var prov: Array = (migrated.get("provenance", []) as Array).duplicate(true) if migrated.get("provenance", null) is Array else []
		prov.append({
			"action": "move_out_transfer",
			"from_id": cid,
			"to_id": settle_target,
			"timestamp_unix": int(Time.get_unix_time_from_system()),
		})
		migrated["provenance"] = prov
		var cr: Dictionary = item_ledger.create_item(migrated)
		if not bool(cr.get("ok", false)):
			# 恢复原物并返回失败触发事务回滚
			item_ledger.create_item(cons["item"] as Dictionary)
			return {"ok": false, "reason": String(cr.get("reason", "settle_create_failed")), "item_id": iid2}
		moved_ids.append(iid2)

	return {"ok": true, "moved_ids": moved_ids, "returned_loans": returned_loans}


func remove_resident(
	cid: String,
	allow_empty: bool = false,
	world_session = null,
	scene_loader = null,
	solar_hour: float = 10.5,
	item_ledger = null,
	economy = null,
	shared_activity = null,
	transfer_to_id: String = "player"
) -> Dictionary:
	var clean_id: String = cid.strip_edges()
	if not has_resident(clean_id):
		return {"ok": false, "reason": "resident_not_on_island"}
	if residents_on_island.size() <= 1 and not allow_empty:
		return {"ok": false, "reason": "cannot_remove_last_resident"}

	var do_remove := func() -> Dictionary:
		for i in range(residents_on_island.size() - 1, -1, -1):
			if residents_on_island[i].to_lower() == clean_id.to_lower():
				residents_on_island.remove_at(i)
		resident_homes.erase(clean_id)
		if follow_resident_id.to_lower() == clean_id.to_lower():
			follow_resident_id = residents_on_island[0] if not residents_on_island.is_empty() else ""

		var settle_target: String = transfer_to_id.strip_edges()
		if settle_target.is_empty() or settle_target.to_lower() == clean_id.to_lower():
			settle_target = follow_resident_id if not follow_resident_id.is_empty() else "player"

		# 1. 清理共享活动座位与场景居民/座椅占用
		var left_activities: Array[String] = []
		if shared_activity != null and shared_activity.has_method("leave_all_for_actor"):
			left_activities = shared_activity.leave_all_for_actor(clean_id)
		if world_session != null and world_session.has_method("remove_resident_everywhere"):
			world_session.remove_resident_everywhere(clean_id)

		# 2. 清理房间所有权，避免私人房间失去全部主人变成永久死锁
		for rk in rooms.keys():
			var rm: Dictionary = rooms[rk]
			var owners: Array = rm.get("owner_ids", []) if rm.get("owner_ids", null) is Array else []
			for oi in range(owners.size() - 1, -1, -1):
				if String(owners[oi]).strip_edges().to_lower() == clean_id.to_lower():
					owners.remove_at(oi)
			var vis: Array = rm.get("allowed_visitors", []) if rm.get("allowed_visitors", null) is Array else []
			for vi in range(vis.size() - 1, -1, -1):
				if String(vis[vi]).strip_edges().to_lower() == clean_id.to_lower():
					vis.remove_at(vi)
			rm["allowed_visitors"] = vis
			if String(rm.get("owner_scope", "household")) == "private" and owners.is_empty():
				if not follow_resident_id.is_empty():
					owners.append(follow_resident_id)
				else:
					rm["owner_scope"] = "household"
					rm["locked"] = false
			rm["owner_ids"] = owners

		# 3. 归还借入物并迁转归属物品（优先使用传入 item_ledger，回退 world_session.item_ledger）
		var eff_ledger = item_ledger if item_ledger != null else (world_session.item_ledger if world_session != null else null)
		var item_settle: Dictionary = _settle_departing_resident_items(clean_id, settle_target, eff_ledger)
		if not bool(item_settle.get("ok", false)):
			return item_settle

		# 4. 结算钱包余额
		var settled_coins: int = 0
		if economy != null and economy.has_wallet(clean_id):
			var bal: int = int(economy.get_balance(clean_id))
			if bal > 0:
				var tr_c: Dictionary = economy.transfer_coins(clean_id, settle_target, bal, "resident_move_out_settlement")
				if not bool(tr_c.get("ok", false)):
					return {"ok": false, "reason": String(tr_c.get("reason", "wallet_settlement_failed"))}
				settled_coins = bal

		return {
			"ok": true,
			"removed": clean_id,
			"follow_resident_id": follow_resident_id,
			"residents_on_island": residents_on_island.duplicate(),
			"left_activities": left_activities,
			"moved_item_ids": item_settle.get("moved_ids", []),
			"returned_loan_ids": item_settle.get("returned_loans", []),
			"settled_coins": settled_coins,
			"settled_to": settle_target,
		}

	if world_session != null and world_session.has_method("commit_gameplay_op"):
		var hh_snap: Dictionary = export_state()
		var econ_snap: Dictionary = economy.export_state() if economy != null else {}
		var sa_snap: Dictionary = shared_activity.export_state() if shared_activity != null else {}
		var tx_res: Dictionary = world_session.commit_gameplay_op(scene_loader, solar_hour, do_remove)
		if not bool(tx_res.get("ok", false)):
			import_state(hh_snap)
			if economy != null:
				economy.import_state(econ_snap)
			if shared_activity != null:
				shared_activity.import_state(sa_snap)
		return tx_res

	return do_remove.call()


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

	var clean_owner: String = item_owner_id.strip_edges().to_lower()
	if clean_owner.is_empty():
		return {"ok": false, "reason": "unowned_item"}
	if clean_owner == clean_actor:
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
