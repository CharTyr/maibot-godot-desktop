extends RefCounted
class_name IsleUgcRegistry
## Persistent island-scoped registry of AI-agent & player procedural 3D items & furniture (module "ugc_registry").
## Opus M4 Invariants:
##   - Registered FIRST in IsleSession before tile_map/pockets/home so UGC defs exist before items import (G4!)
##   - Hard caps: 256 defs per island, 3 creations per creator per day (player DIY bypasses daily quota)
##   - Blueprint bodies live in content-addressed side files `user://isles/<slot>/ugc/<bp_hash>.json` (volatile keeps in RAM)
##   - Never calls catalog.register_ugc_blueprint(..., persist_to_user=true) (prevents cross-slot bleed G6!)
##   - Missing/corrupt side files quarantine cleanly into a neutral crate stand-in via synthesize_guest_proxy_blueprint (ZERO item loss!)
##   - Optional `sketches` array persists up to 24 compact RLE voxel blueprints for the player's 3D Woodcraft Sketchbook.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
static func _home_pkg(): return load("res://scripts/valley_home_package.gd")

const MAX_DEFS_PER_ISLAND: int = 256
const MAX_CREATIONS_PER_DAY: int = 3
const MAX_SKETCHES_PER_ISLAND: int = 24

var db: IsleContentDBScript = null
var catalog: ValleyCatalog = null
var save_store: IsleSaveScript = null
var slot_name: String = "default"
var is_volatile: bool = true

var defs: Dictionary = {} # item_id -> {id, name, creator, created_day, place, fp, tags, color, bp_hash, status}
var daily_counts: Dictionary = {} # creator_id -> {by_day: {str(day_key): count}, day_key: int, count: int}
var sketches: Array[Dictionary] = [] # [{id, name, dim, mount_mode, rle, flower_id, updated_day}]
var _mem_blobs: Dictionary = {} # bp_hash -> Dictionary (used in volatile mode & RAM cache)
var _registered_in_catalog: Dictionary = {} # item_id -> true
var _registered_bp_hashes: Dictionary = {} # item_id -> bp_hash (or "__quarantined__")
var _read_only_guard: bool = false


func set_read_only_guard(ro: bool) -> void:
	_read_only_guard = ro


func setup(p_db: IsleContentDBScript, p_catalog: ValleyCatalog, p_save: IsleSaveScript = null, p_slot: String = "default", p_volatile: bool = true) -> void:
	db = p_db
	catalog = p_catalog
	save_store = p_save
	slot_name = p_slot
	is_volatile = p_volatile


func reset_fresh(_seed: int = 0) -> void:
	_revoke_stale_runtime_items({})
	defs.clear()
	daily_counts.clear()
	sketches.clear()
	_mem_blobs.clear()
	_registered_in_catalog.clear()
	_registered_bp_hashes.clear()


func list_woodcraft_sketches() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sk in sketches:
		out.append(sk.duplicate(true))
	return out


func save_woodcraft_sketch(entry: Dictionary) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	var rle_s := String(entry.get("rle", "")).strip_edges()
	if rle_s.is_empty() or rle_s.length() > 3600:
		return {"ok": false, "reason": "invalid_sketch_rle"}
	var dim_v := 12 if int(entry.get("dim", 8)) == 12 else 8
	var mount_s := "wall" if String(entry.get("mount_mode", "ground")) == "wall" else "ground"
	var nm_s := String(entry.get("name", "木工图纸")).strip_edges().substr(0, 16)
	if nm_s.is_empty():
		nm_s = "木工图纸"
	var flw_s := String(entry.get("flower_id", "")).strip_edges().substr(0, 40)
	var day_v := maxi(0, int(entry.get("updated_day", 0)))
	var sid := String(entry.get("id", "")).strip_edges().substr(0, 32)
	if sid.is_empty():
		var h := IsleSaveScript.canonical_checksum({"n": nm_s, "r": rle_s, "t": Time.get_ticks_usec(), "c": sketches.size()})
		sid = "sk_%s" % h.substr(0, 10)
	var clean_rec := {
		"id": sid,
		"name": nm_s,
		"dim": dim_v,
		"mount_mode": mount_s,
		"rle": rle_s,
		"flower_id": flw_s,
		"updated_day": day_v,
	}
	for i in range(sketches.size()):
		if String(sketches[i].get("id", "")) == sid:
			sketches[i] = clean_rec
			return {"ok": true, "id": sid, "updated": true}
	if sketches.size() >= MAX_SKETCHES_PER_ISLAND:
		return {"ok": false, "reason": "sketchbook_full"}
	sketches.insert(0, clean_rec)
	return {"ok": true, "id": sid, "updated": false}


func delete_woodcraft_sketch(sketch_id: String) -> bool:
	if _read_only_guard or sketch_id.is_empty():
		return false
	for i in range(sketches.size()):
		if String(sketches[i].get("id", "")) == sketch_id:
			sketches.remove_at(i)
			return true
	return false


func commit_sketch_save(session: Variant, entry: Dictionary, defer_disk_write: bool = true) -> Dictionary:
	## Transaction-safe sketchbook save wrapper (allocates deterministic ID via session.alloc_id and commits via session.commit_op).
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	var prepared := entry.duplicate(true)
	if session == null or not session.has_method("commit_op"):
		return save_woodcraft_sketch(prepared)
	return session.call("commit_op", "player", "woodcraft_sketch_save", func() -> Dictionary:
		if String(prepared.get("id", "")).strip_edges().is_empty() and session.has_method("alloc_id"):
			prepared["id"] = String(session.call("alloc_id", "sk"))
		return save_woodcraft_sketch(prepared)
	, "", {}, defer_disk_write) as Dictionary


func commit_sketch_delete(session: Variant, sketch_id: String, defer_disk_write: bool = true) -> Dictionary:
	## Transaction-safe sketchbook delete wrapper via session.commit_op.
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	if sketch_id.is_empty():
		return {"ok": false, "reason": "invalid_sketch_id"}
	if session == null or not session.has_method("commit_op"):
		var ok_d := delete_woodcraft_sketch(sketch_id)
		return {"ok": ok_d, "id": sketch_id} if ok_d else {"ok": false, "reason": "sketch_not_found"}
	return session.call("commit_op", "player", "woodcraft_sketch_delete", func() -> Dictionary:
		var ok_d := delete_woodcraft_sketch(sketch_id)
		return {"ok": ok_d, "id": sketch_id} if ok_d else {"ok": false, "reason": "sketch_not_found"}
	, "", {}, defer_disk_write) as Dictionary


func _used_on_day(creator_id: String, day_key: int) -> int:
	var dc := daily_counts.get(creator_id, {}) as Dictionary
	var min_d := int(dc.get("min_day", -1))
	if min_d >= 0 and day_key < min_d:
		return MAX_CREATIONS_PER_DAY
	var by_d: Variant = dc.get("by_day", null)
	if by_d is Dictionary:
		return maxi(0, int((by_d as Dictionary).get(str(day_key), 0)))
	return int(dc.get("count", 0)) if int(dc.get("day_key", -1)) == day_key else 0


func get_remaining_quota(creator_id: String, day_key: int) -> int:
	if defs.size() >= MAX_DEFS_PER_ISLAND:
		return 0
	var used := _used_on_day(creator_id, day_key)
	return maxi(0, mini(MAX_CREATIONS_PER_DAY - used, MAX_DEFS_PER_ISLAND - defs.size()))


func get_creator_item_ids(creator_id: String) -> Array[String]:
	var out: Array[String] = []
	for k in defs.keys():
		var d := defs[k] as Dictionary
		if String(d.get("creator", "")) == creator_id:
			out.append(String(k))
	out.sort()
	return out


func write_blueprint_side_file(bp_hash: String, bp_dict: Dictionary) -> Dictionary:
	if _read_only_guard:
		return {"ok": false, "reason": "read_only_session"}
	_mem_blobs[bp_hash] = bp_dict.duplicate(true)
	if is_volatile or save_store == null:
		return {"ok": true, "volatile": true}
	return save_store.write_blob_atomic(slot_name, bp_hash, bp_dict)


func register_validated_creation(val_res: Dictionary, creator_id: String, day_key: int, bypass_daily_quota: bool = false) -> Dictionary:
	## Called INSIDE session.commit_op! Stages metadata only; runtime DB/Catalog publish happens via publish_runtime_item() AFTER commit succeeds (prevents rollback leaks!).
	var iid := String(val_res.get("item_id", ""))
	var bp_hash := String(val_res.get("bp_hash", ""))
	if iid.is_empty() or bp_hash.is_empty():
		return {"ok": false, "reason": "invalid_validation"}
	if not iid.begins_with("ugc_"):
		return {"ok": false, "reason": "invalid_ugc_id"}
	if db != null and db._static_item_ids.has(iid):
		return {"ok": false, "reason": "static_item_id_collision"}
	var used := _used_on_day(creator_id, day_key)
	if not bypass_daily_quota and used >= MAX_CREATIONS_PER_DAY:
		return {"ok": false, "reason": "daily_ugc_quota_exceeded"}
	var reused_def := false
	if defs.has(iid):
		var ex_meta := defs[iid] as Dictionary
		if String(ex_meta.get("bp_hash", "")) != bp_hash:
			return {"ok": false, "reason": "ugc_id_collision"}
		reused_def = true
	else:
		if defs.size() >= MAX_DEFS_PER_ISLAND:
			return {"ok": false, "reason": "island_ugc_cap_reached"}
		var bp_d := (val_res.get("bp", {}) as Dictionary).duplicate(true)
		_mem_blobs[bp_hash] = bp_d
		var meta_rec := {
			"id": iid,
			"name": String(val_res.get("name", iid)),
			"creator": creator_id,
			"author_name": String(val_res.get("author_name", "")),
			"created_day": day_key,
			"place": String(val_res.get("place", "floor")),
			"fp": (val_res.get("fp", [2, 2]) as Array).duplicate(true),
			"tags": (val_res.get("tags", []) as Array).duplicate(true),
			"surface_y": float(val_res.get("surface_y", 0.0)),
			"color": String(val_res.get("color", "#C99862")),
			"bp_hash": bp_hash,
			"status": "ok",
		}
		defs[iid] = meta_rec
	if not bypass_daily_quota:
		var dc := (daily_counts.get(creator_id, {}) as Dictionary).duplicate(true)
		var min_d := int(dc.get("min_day", -1))
		var by_d: Dictionary = (dc.get("by_day", {}) as Dictionary).duplicate(true)
		if by_d.is_empty() and int(dc.get("day_key", -1)) >= 0 and int(dc.get("count", 0)) > 0:
			by_d[str(int(dc["day_key"]))] = int(dc["count"])
		by_d[str(day_key)] = used + 1
		if by_d.size() > 64:
			var ks := by_d.keys()
			ks.sort_custom(func(a, b) -> bool: return int(a) < int(b))
			while by_d.size() > 64 and not ks.is_empty():
				var dropped_u := int(ks.pop_front())
				by_d.erase(str(dropped_u))
				min_d = maxi(min_d, dropped_u + 1)
		daily_counts[creator_id] = {"day_key": day_key, "count": used + 1, "min_day": min_d, "by_day": by_d}
	return {"ok": true, "item_id": iid, "deduped": reused_def}


func publish_runtime_item(iid: String) -> bool:
	if not defs.has(iid):
		return false
	return _sync_single_def_into_db_and_catalog(defs[iid] as Dictionary, false)


func _revoke_stale_runtime_items(valid_defs: Dictionary) -> void:
	var to_drop: Array[String] = []
	for k in _registered_in_catalog.keys():
		var iid := String(k)
		if not valid_defs.has(iid):
			to_drop.append(iid)
	if db != null:
		for ik in db.items.keys():
			var s_id := String(ik)
			if s_id.begins_with("ugc_") and not valid_defs.has(s_id) and not to_drop.has(s_id):
				to_drop.append(s_id)
	if catalog != null:
		for bk in catalog.blocks.keys():
			var b_id := String(bk)
			if b_id.begins_with("ugc_") and not catalog.is_builtin_block(b_id) and not valid_defs.has(b_id) and not to_drop.has(b_id):
				to_drop.append(b_id)
	for drop_id in to_drop:
		if db != null and db.has_method("unregister_runtime_item"):
			db.unregister_runtime_item(drop_id)
		if catalog != null and catalog.blocks.has(drop_id):
			catalog.blocks.erase(drop_id)
		UgcProceduralAssetBuilder.evict_block(drop_id)
		_registered_in_catalog.erase(drop_id)
		_registered_bp_hashes.erase(drop_id)


func _sync_single_def_into_db_and_catalog(rec: Dictionary, force_rebuild: bool = false) -> bool:
	var iid := String(rec.get("id", ""))
	if iid.is_empty() or not iid.begins_with("ugc_"):
		return false
	var place := String(rec.get("place", "floor"))
	var fp_arr: Array = rec.get("fp", [2, 2]) as Array
	var tags_in: Array = rec.get("tags", []) as Array
	var item_def := {
		"name": String(rec.get("name", iid)),
		"category": "furniture",
		"stack_limit": 1,
		"sell_price": 0,
		"buy_price": 0,
		"block_id": iid,
		"fp": fp_arr.duplicate(true),
		"place": place,
		"icon": "leaf_item",
		"color": String(rec.get("color", "#C99862")),
		"tags": tags_in.duplicate(true),
		"ugc_creator": String(rec.get("creator", "")),
		"ugc_author_name": String(rec.get("author_name", "")),
	}
	if float(rec.get("surface_y", 0.0)) > 0.15:
		item_def["surface_y"] = float(rec.get("surface_y", 0.0))
	if db != null:
		if not db.register_runtime_item(iid, item_def):
			return false

	var bp_hash := String(rec.get("bp_hash", ""))
	var disk_blob_present := is_volatile or save_store == null or FileAccess.file_exists(save_store.ugc_blob_path(slot_name, bp_hash))
	if not force_rebuild and disk_blob_present and catalog != null and catalog.blocks.has(iid) and not bp_hash.is_empty() and String(_registered_bp_hashes.get(iid, "")) == bp_hash:
		rec["status"] = "ok"
		return true

	var bp_loaded: Dictionary = {}
	if _mem_blobs.has(bp_hash):
		bp_loaded = (_mem_blobs[bp_hash] as Dictionary).duplicate(true)
	elif not is_volatile and save_store != null:
		var r := save_store.read_blob_verified(slot_name, bp_hash)
		if bool(r.get("ok", false)):
			bp_loaded = (r["data"] as Dictionary).duplicate(true)
			_mem_blobs[bp_hash] = bp_loaded

	if bp_loaded.is_empty():
		# Opus Fallback: Missing/corrupt side file -> quarantine into neutral crate stand-in, NEVER drop items!
		rec["status"] = "quarantined"
	else:
		rec["status"] = "ok"

	if catalog == null:
		return true
	if bp_loaded.is_empty():
		var w2 := int(fp_arr[0]) if fp_arr.size() >= 1 else 2
		var d2 := int(fp_arr[1]) if fp_arr.size() >= 2 else 2
		var hint := {
			"size": [float(w2) * 0.45, 0.80, float(d2) * 0.45],
			"mount": "wall" if place == "wall" else ("surface" if place == "surface" else "ground"),
			"tags": tags_in,
		}
		bp_loaded = _home_pkg().synthesize_guest_proxy_blueprint(iid, hint, {}, catalog)
	bp_loaded["id"] = iid
	bp_loaded["bp_hash"] = bp_hash if rec["status"] == "ok" else "__quarantined__"
	# Opus G6: NEVER pass persist_to_user=true so UGC stays strictly scoped to this save slot!
	UgcProceduralAssetBuilder.evict_block(iid)
	catalog.register_ugc_blueprint(bp_loaded, false)
	_registered_in_catalog[iid] = true
	_registered_bp_hashes[iid] = bp_hash if rec["status"] == "ok" else "__quarantined__"
	return true


func sync_all_to_runtime(allow_sweep: bool = false) -> void:
	_revoke_stale_runtime_items(defs)
	for k in defs.keys():
		_sync_single_def_into_db_and_catalog(defs[k] as Dictionary, false)
	if allow_sweep and not _read_only_guard and not is_volatile and save_store != null:
		var keep: Dictionary = {}
		for k in defs.keys():
			var h := String((defs[k] as Dictionary).get("bp_hash", ""))
			if not h.is_empty():
				keep[h] = true
		save_store.sweep_orphan_ugc_blobs(slot_name, keep)


func to_dict() -> Dictionary:
	var out := {
		"_v": 1,
		"defs": defs.duplicate(true),
		"daily": daily_counts.duplicate(true),
	}
	if not sketches.is_empty():
		out["sketches"] = sketches.duplicate(true)
	return out


func from_dict(d: Dictionary) -> void:
	defs.clear()
	daily_counts.clear()
	sketches.clear()
	var d_in: Variant = d.get("defs", {})
	if d_in is Dictionary:
		for k in (d_in as Dictionary).keys():
			var v: Variant = (d_in as Dictionary)[k]
			if v is Dictionary:
				var rec := (v as Dictionary).duplicate(true)
				rec["id"] = String(k)
				defs[String(k)] = rec
	var dc_in: Variant = d.get("daily", {})
	if dc_in is Dictionary:
		for k in (dc_in as Dictionary).keys():
			var v: Variant = (dc_in as Dictionary)[k]
			if v is Dictionary:
				var vd := v as Dictionary
				var by_d: Dictionary = {}
				if vd.get("by_day") is Dictionary:
					for dk_s in (vd["by_day"] as Dictionary).keys():
						by_d[String(dk_s)] = maxi(0, int((vd["by_day"] as Dictionary)[dk_s]))
				var dk_l := int(vd.get("day_key", -1))
				var cnt_l := maxi(0, int(vd.get("count", 0)))
				if by_d.is_empty() and dk_l >= 0 and cnt_l > 0:
					by_d[str(dk_l)] = cnt_l
				var min_d_l := int(vd.get("min_day", -1))
				daily_counts[String(k)] = {"day_key": dk_l, "count": cnt_l, "min_day": min_d_l, "by_day": by_d}
	var sk_in: Variant = d.get("sketches", [])
	if sk_in is Array:
		for sv in (sk_in as Array):
			if sketches.size() >= MAX_SKETCHES_PER_ISLAND:
				break
			if sv is Dictionary:
				var sd := sv as Dictionary
				var rle_s := String(sd.get("rle", "")).strip_edges()
				if rle_s.is_empty() or rle_s.length() > 3600:
					continue
				var sid := String(sd.get("id", "")).strip_edges().substr(0, 32)
				if sid.is_empty():
					sid = "sk_%d" % sketches.size()
				sketches.append({
					"id": sid,
					"name": String(sd.get("name", "木工图纸")).strip_edges().substr(0, 16),
					"dim": 12 if int(sd.get("dim", 8)) == 12 else 8,
					"mount_mode": "wall" if String(sd.get("mount_mode", "ground")) == "wall" else "ground",
					"rle": rle_s,
					"flower_id": String(sd.get("flower_id", "")).strip_edges().substr(0, 40),
					"updated_day": maxi(0, int(sd.get("updated_day", 0))),
				})
	if not is_volatile:
		_mem_blobs.clear()
	else:
		var keep_hashes: Dictionary = {}
		for k in defs.keys():
			var h_keep := String((defs[k] as Dictionary).get("bp_hash", ""))
			if not h_keep.is_empty():
				keep_hashes[h_keep] = true
		for hk in _mem_blobs.keys():
			if not keep_hashes.has(hk):
				_mem_blobs.erase(hk)
	_revoke_stale_runtime_items(defs)
	if validate_state().is_empty():
		for k in defs.keys():
			_sync_single_def_into_db_and_catalog(defs[k] as Dictionary, false)


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if defs.size() > MAX_DEFS_PER_ISLAND:
		errs.append("ugc_defs_exceed_cap")
	for k in defs.keys():
		if not String(k).begins_with("ugc_"):
			errs.append("invalid_ugc_id")
			break
	return errs
